export interface PcmPlayerCallbacks {
  onVuLevel?: (level: number) => void;
  onLatencyMs?: (ms: number) => void;
  onError?: (message: string) => void;
}

/**
 * Reproductor PCM 48 kHz de ultra baja latencia (~30–50 ms) basado en
 * Fetch Streaming + AudioWorklet + DelayNode para sincronización exacta A/V.
 * Elimina el buffer HTTP de 1.5–2.0 s del elemento <audio> nativo.
 */
export class LowLatencyPcmPlayer {
  private ctx: AudioContext | null = null;
  private workletNode: AudioWorkletNode | null = null;
  private delayNode: DelayNode | null = null;
  private gainNode: GainNode | null = null;
  private analyser: AnalyserNode | null = null;
  private abortCtrl: AbortController | null = null;
  private rafId = 0;
  private running = false;

  async start(
    pcmUrl: string,
    opts: {
      gain: number;
      muted: boolean;
      delayMs: number;
      sinkId?: string;
    },
    callbacks: PcmPlayerCallbacks
  ): Promise<void> {
    await this.stop();
    this.running = true;

    try {
      const ctx = new AudioContext({
        sampleRate: 48000,
        latencyHint: "interactive",
      });
      this.ctx = ctx;

      if (opts.sinkId) {
        await this.applySinkId(ctx, opts.sinkId);
      }

      await ctx.audioWorklet.addModule("/pcm-worklet.js");
      if (!this.running) {
        await ctx.close();
        return;
      }

      const worklet = new AudioWorkletNode(ctx, "low-latency-pcm-processor", {
        numberOfInputs: 0,
        numberOfOutputs: 1,
        outputChannelCount: [1],
      });
      this.workletNode = worklet;

      worklet.port.onmessage = (ev) => {
        if (ev.data && typeof ev.data.bufferedMs === "number") {
          const baseLatencyMs = Math.round((ctx.baseLatency ?? 0.01) * 1000);
          callbacks.onLatencyMs?.(ev.data.bufferedMs + baseLatencyMs);
        }
      };

      const delayNode = ctx.createDelay(0.5);
      delayNode.delayTime.value = Math.max(0, Math.min(0.4, opts.delayMs / 1000));
      this.delayNode = delayNode;

      const gainNode = ctx.createGain();
      gainNode.gain.value = opts.muted ? 0 : opts.gain;
      this.gainNode = gainNode;

      const analyser = ctx.createAnalyser();
      analyser.fftSize = 256;
      this.analyser = analyser;

      worklet.connect(delayNode);
      delayNode.connect(gainNode);
      gainNode.connect(analyser);
      analyser.connect(ctx.destination);

      if (ctx.state === "suspended") {
        await ctx.resume();
      }

      // Medidor VU fluido a 60 FPS
      const data = new Uint8Array(analyser.frequencyBinCount);
      const tickVu = () => {
        if (!this.running || !this.analyser) return;
        this.analyser.getByteTimeDomainData(data);
        let sum = 0;
        for (let i = 0; i < data.length; i++) {
          const v = (data[i] - 128) / 128;
          sum += v * v;
        }
        const rms = Math.sqrt(sum / data.length);
        callbacks.onVuLevel?.(Math.min(1, rms * 3.4));
        this.rafId = requestAnimationFrame(tickVu);
      };
      this.rafId = requestAnimationFrame(tickVu);

      // Lector HTTP streaming en tiempo real sin pre-buffer
      const abortCtrl = new AbortController();
      this.abortCtrl = abortCtrl;
      void this.pumpPcmStream(pcmUrl, abortCtrl.signal, callbacks);
    } catch (err) {
      callbacks.onError?.(`Error iniciando audio en tiempo real: ${String(err)}`);
    }
  }

  private async pumpPcmStream(
    pcmUrl: string,
    signal: AbortSignal,
    callbacks: PcmPlayerCallbacks
  ): Promise<void> {
    try {
      const resp = await fetch(pcmUrl, {
        cache: "no-store",
        signal,
      });
      if (!resp.ok || !resp.body) {
        callbacks.onError?.(
          "No se recibió audio del teléfono. Verifica el permiso de micrófono en tu celular."
        );
        return;
      }

      const reader = resp.body.getReader();
      let carryByte: number | null = null;

      while (this.running && !signal.aborted) {
        const { done, value } = await reader.read();
        if (done || !value) break;

        let bytes = value;
        if (carryByte !== null) {
          const merged = new Uint8Array(value.length + 1);
          merged[0] = carryByte;
          merged.set(value, 1);
          bytes = merged;
          carryByte = null;
        }

        const usableLen = bytes.length & ~1;
        if (bytes.length > usableLen) {
          carryByte = bytes[usableLen];
        }

        if (usableLen >= 2 && this.workletNode) {
          const sampleCount = usableLen >> 1;
          const floats = new Float32Array(sampleCount);
          const view = new DataView(bytes.buffer, bytes.byteOffset, usableLen);
          for (let i = 0; i < sampleCount; i++) {
            floats[i] = view.getInt16(i * 2, true) / 32768.0;
          }
          this.workletNode.port.postMessage(floats, [floats.buffer]);
        }
      }
    } catch (err) {
      if (!signal.aborted && this.running) {
        callbacks.onError?.(`Conexión de audio interrumpida: ${String(err)}`);
      }
    }
  }

  setGain(gain: number, muted: boolean): void {
    if (this.gainNode && this.ctx) {
      const target = muted ? 0 : Math.max(0, Math.min(2.5, gain));
      this.gainNode.gain.setTargetAtTime(target, this.ctx.currentTime, 0.015);
    }
  }

  setDelayMs(delayMs: number): void {
    if (this.delayNode && this.ctx) {
      const sec = Math.max(0, Math.min(0.4, delayMs / 1000));
      this.delayNode.delayTime.setTargetAtTime(sec, this.ctx.currentTime, 0.02);
    }
  }

  async setSinkId(sinkId: string): Promise<void> {
    if (this.ctx && sinkId) {
      await this.applySinkId(this.ctx, sinkId);
    }
  }

  private async applySinkId(ctx: AudioContext, sinkId: string): Promise<void> {
    const maybe = ctx as AudioContext & {
      setSinkId?: (id: string) => Promise<void>;
    };
    if (typeof maybe.setSinkId === "function") {
      try {
        await maybe.setSinkId(sinkId);
      } catch {
        // Ignorar si el dispositivo no está disponible
      }
    }
  }

  async stop(): Promise<void> {
    this.running = false;
    if (this.rafId) {
      cancelAnimationFrame(this.rafId);
      this.rafId = 0;
    }
    this.abortCtrl?.abort();
    this.abortCtrl = null;
    this.workletNode?.disconnect();
    this.delayNode?.disconnect();
    this.gainNode?.disconnect();
    this.analyser?.disconnect();
    this.workletNode = null;
    this.delayNode = null;
    this.gainNode = null;
    this.analyser = null;
    if (this.ctx) {
      try {
        await this.ctx.close();
      } catch {
        // Ignorar
      }
      this.ctx = null;
    }
  }
}
