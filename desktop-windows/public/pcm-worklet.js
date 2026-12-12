// Procesador AudioWorklet de ultra baja latencia (~30 ms) con recorte automático de drift
class LowLatencyPcmProcessor extends AudioWorkletProcessor {
  constructor() {
    super();
    this.capacity = 16384; // ~340 ms @ 48 kHz
    this.ring = new Float32Array(this.capacity);
    this.readPos = 0;
    this.writePos = 0;
    this.available = 0;
    this.primed = false;
    this.targetBuffer = 1440; // ~30 ms colchón mínimo contra jitter
    this.maxBuffer = 3360;    // ~70 ms tope: recorta excedente para nunca atrasarse
    this.lastSample = 0;
    this.reportCounter = 0;

    this.port.onmessage = (event) => {
      const samples = event.data;
      if (!(samples instanceof Float32Array)) return;

      for (let i = 0; i < samples.length; i++) {
        this.ring[this.writePos] = samples[i];
        this.writePos = (this.writePos + 1) % this.capacity;
        if (this.available < this.capacity) {
          this.available++;
        } else {
          this.readPos = (this.readPos + 1) % this.capacity;
        }
      }

      // Recorte anti-drift: si se acumuló audio por un pico Wi-Fi, salta al tiempo real (~30 ms)
      if (this.available > this.maxBuffer) {
        const drop = this.available - this.targetBuffer;
        this.readPos = (this.readPos + drop) % this.capacity;
        this.available -= drop;
      }
    };
  }

  process(_inputs, outputs) {
    const out = outputs[0]?.[0];
    if (!out) return true;

    if (!this.primed) {
      if (this.available >= this.targetBuffer) {
        this.primed = true;
      } else {
        out.fill(0);
        return true;
      }
    }

    if (this.available < out.length) {
      // Underrun suave sin clics
      for (let i = 0; i < out.length; i++) {
        if (this.available > 0) {
          this.lastSample = this.ring[this.readPos];
          this.readPos = (this.readPos + 1) % this.capacity;
          this.available--;
          out[i] = this.lastSample;
        } else {
          this.lastSample *= 0.92;
          out[i] = this.lastSample;
        }
      }
      this.primed = false;
    } else {
      for (let i = 0; i < out.length; i++) {
        const s = this.ring[this.readPos];
        this.readPos = (this.readPos + 1) % this.capacity;
        out[i] = s;
      }
      this.available -= out.length;
      this.lastSample = out[out.length - 1];
    }

    this.reportCounter++;
    if (this.reportCounter >= 25) {
      this.reportCounter = 0;
      const bufferedMs = Math.round((this.available / sampleRate) * 1000);
      this.port.postMessage({ bufferedMs });
    }

    return true;
  }
}

registerProcessor("low-latency-pcm-processor", LowLatencyPcmProcessor);
