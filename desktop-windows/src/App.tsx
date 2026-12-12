import { type CSSProperties, useCallback, useEffect, useMemo, useRef, useState } from "react";
import {
  AlertTriangle,
  Check,
  Copy,
  Crown,
  Flashlight,
  FlipHorizontal2,
  Globe,
  Mic,
  MicOff,
  MonitorPlay,
  RefreshCw,
  RotateCw,
  Smartphone,
  Sparkles,
  SwitchCamera,
  Usb,
  Volume2,
  VolumeX,
  Wifi,
  X,
  ZoomIn,
} from "lucide-react";
import { LowLatencyPcmPlayer } from "./audioPlayer";
import {
  detectInitialLang,
  getStrings,
  LANGUAGE_OPTIONS,
  type LangCode,
} from "./i18n";
import {
  connectUsbDevice,
  connectWifiDevice,
  createDemoConnection,
  disconnectDevice,
  getDeviceHealth,
  getVirtualCameraStatus,
  isTauriRuntime,
  listWifiDevices,
  rotateVideo90,
  scanUsbDevices,
  setAspectRatio,
  setCameraZoom,
  setPhoneAudio,
  setProSimulation,
  setResolution,
  switchCameraLens,
  toggleTorch,
  toggleVirtualCamera,
} from "./bridge";
import {
  ASPECT_FORMATS,
  DEFAULT_RESOLUTIONS,
  type AspectRatioId,
  type ConnectionInfo,
  type DeviceHealth,
  type MicSourceMode,
  type ResolutionCapability,
  type ResolutionId,
  type UsbDevice,
  type VirtualCamStatus,
  type WifiDevice,
} from "./types";

interface ResolutionNotice {
  title: string;
  message: string;
  requirements: string[];
}

interface ConnectionToast {
  kind: "usb" | "wifi" | "off";
  title: string;
  subtitle: string;
}

interface MediaDeviceOption {
  deviceId: string;
  label: string;
}

export default function App() {
  const [lang, setLang] = useState<LangCode>(detectInitialLang);
  const t = useMemo(() => getStrings(lang), [lang]);

  const handleSelectLang = (next: LangCode) => {
    setLang(next);
    try {
      localStorage.setItem("streamcam_lang", next);
    } catch {
      // Sin localStorage
    }
  };

  const [connTab, setConnTab] = useState<"usb" | "wifi">("usb");
  const [usbDevices, setUsbDevices] = useState<UsbDevice[]>([]);
  const [wifiDevices, setWifiDevices] = useState<WifiDevice[]>([]);
  const [manualIp, setManualIp] = useState("192.168.1.100");
  const [scanningUsb, setScanningUsb] = useState(false);
  const [connecting, setConnecting] = useState(false);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);

  const [connection, setConnection] = useState<ConnectionInfo>({
    connected: false,
    mode: "none",
    baseUrl: null,
    streamUrl: null,
    audioStreamUrl: null,
    deviceLabel: null,
    capabilities: null,
  });

  const [health, setHealth] = useState<DeviceHealth | null>(null);
  const [mirrorPreview, setMirrorPreview] = useState(false);
  const [streamRetry, setStreamRetry] = useState(0);
  const [proSimulated, setProSimulated] = useState(false);
  const [notice, setNotice] = useState<ResolutionNotice | null>(null);
  const [connToast, setConnToast] = useState<ConnectionToast | null>(null);
  const [copiedUrl, setCopiedUrl] = useState(false);

  // Estado de Zoom local para respuesta instantánea al deslizar
  const [zoomLocal, setZoomLocal] = useState(1.0);
  const lastZoomSentAt = useRef(0);

  // Estado de Micrófono (Celular / Externo PC / Silencio)
  const [micMode, setMicMode] = useState<MicSourceMode>("phone");
  const [micMuted, setMicMuted] = useState(false);
  const [micGain, setMicGain] = useState(1.0);
  const [monitorAudio, setMonitorAudio] = useState(false);
  const [audioSyncDelayMs, setAudioSyncDelayMs] = useState(0);
  const [phoneAudioLatencyMs, setPhoneAudioLatencyMs] = useState<number | null>(null);
  const [phoneLiveVu, setPhoneLiveVu] = useState(0);
  const [externalMics, setExternalMics] = useState<MediaDeviceOption[]>([]);
  const [selectedExternalMic, setSelectedExternalMic] = useState<string>("");
  const [audioOutputs, setAudioOutputs] = useState<MediaDeviceOption[]>([]);
  const [selectedAudioOutput, setSelectedAudioOutput] = useState<string>("");
  const [externalVuLevel, setExternalVuLevel] = useState(0);
  const [micError, setMicError] = useState<string | null>(null);

  const pcmPlayerRef = useRef<LowLatencyPcmPlayer | null>(null);
  const viewportRef = useRef<HTMLDivElement | null>(null);
  const videoImgRef = useRef<HTMLImageElement | null>(null);
  const [viewportSize, setViewportSize] = useState({ width: 0, height: 0 });
  const [naturalVideoSize, setNaturalVideoSize] = useState({ width: 0, height: 0 });
  const extStreamRef = useRef<MediaStream | null>(null);
  const extAudioCtxRef = useRef<AudioContext | null>(null);
  const extGainNodeRef = useRef<GainNode | null>(null);
  const extMonitorGainRef = useRef<GainNode | null>(null);
  const extRafRef = useRef<number>(0);
  const toastTimerRef = useRef<number | null>(null);

  const [vcamStatus, setVcamStatus] = useState<VirtualCamStatus>({
    active: false,
    sharedMemoryName: "Local\\StreamCamStudio_VirtualCam_FrameBuf",
    bridgeStreamUrl: "http://127.0.0.1:47475/virtual-cam.mjpeg",
    framesPushed: 0,
    outputWidth: 1920,
    outputHeight: 1080,
    watermarkEnabled: true,
    driverReady: false,
    obsVcamDetected: true,
  });

  const triggerConnectionToast = useCallback(
    (kind: "usb" | "wifi" | "off", title: string, subtitle: string) => {
      if (toastTimerRef.current !== null) {
        window.clearTimeout(toastTimerRef.current);
      }
      setConnToast({ kind, title, subtitle });
      toastTimerRef.current = window.setTimeout(() => {
        setConnToast(null);
      }, 5000);
    },
    []
  );

  const refreshAudioDevices = useCallback(async () => {
    if (!navigator.mediaDevices?.enumerateDevices) return;
    try {
      const devices = await navigator.mediaDevices.enumerateDevices();
      const inputs = devices
        .filter((d) => d.kind === "audioinput")
        .map((d, idx) => ({
          deviceId: d.deviceId,
          label: d.label || `Micrófono externo ${idx + 1}`,
        }));
      const outputs = devices
        .filter((d) => d.kind === "audiooutput")
        .map((d, idx) => ({
          deviceId: d.deviceId,
          label: d.label || `Salida de audio ${idx + 1}`,
        }));
      setExternalMics(inputs);
      setAudioOutputs(outputs);
      setSelectedExternalMic((prev) => prev || inputs[0]?.deviceId || "");
      setSelectedAudioOutput((prev) => prev || outputs[0]?.deviceId || "");
    } catch {
      // Sin acceso aún
    }
  }, []);

  const refreshUsb = useCallback(async () => {
    setScanningUsb(true);
    setErrorMsg(null);
    try {
      const devices = await scanUsbDevices();
      setUsbDevices(devices);
    } catch (err) {
      setErrorMsg(String(err));
    } finally {
      setScanningUsb(false);
    }
  }, []);

  const refreshWifi = useCallback(async () => {
    try {
      const found = await listWifiDevices();
      setWifiDevices(found);
    } catch {
      // Silencioso en polling mDNS
    }
  }, []);

  useEffect(() => {
    void refreshUsb();
    void refreshWifi();
    void refreshAudioDevices();
    void getVirtualCameraStatus().then(setVcamStatus).catch(() => {});

    const wifiInterval = window.setInterval(() => {
      void refreshWifi();
    }, 3000);

    return () => window.clearInterval(wifiInterval);
  }, [refreshUsb, refreshWifi, refreshAudioDevices]);

  // Mide el contenedor del visor para encajar el sello de agua exactamente dentro del video activo
  useEffect(() => {
    const el = viewportRef.current;
    if (!el) return;
    const update = () => {
      setViewportSize({ width: el.clientWidth, height: el.clientHeight });
    };
    update();
    const ro = new ResizeObserver(update);
    ro.observe(el);
    return () => ro.disconnect();
  }, []);

  // Sincroniza dimensiones reales del stream MJPEG cuando cambia el formato o la rotación
  useEffect(() => {
    if (!connection.connected || !connection.streamUrl) {
      setNaturalVideoSize({ width: 0, height: 0 });
      return;
    }
    const poll = window.setInterval(() => {
      const img = videoImgRef.current;
      if (img && img.naturalWidth > 0 && img.naturalHeight > 0) {
        setNaturalVideoSize((prev) =>
          prev.width === img.naturalWidth && prev.height === img.naturalHeight
            ? prev
            : { width: img.naturalWidth, height: img.naturalHeight }
        );
      }
    }, 180);
    return () => window.clearInterval(poll);
  }, [connection.connected, connection.streamUrl]);

  // Telemetría en vivo desde el teléfono
  useEffect(() => {
    if (!connection.connected) {
      setHealth(null);
      return;
    }

    const timer = window.setInterval(() => {
      if (connection.mode !== "demo" && isTauriRuntime()) {
        void getDeviceHealth()
          .then((h) => {
            setHealth(h);
            setConnection((prev) =>
              prev.capabilities
                ? {
                    ...prev,
                    capabilities: {
                      ...prev.capabilities,
                      activeAspectRatio: h.activeAspectRatio,
                      manualRotation: h.manualRotation,
                      activeResolution: h.activeResolution,
                      activeLens: h.activeLens,
                      minZoom: h.minZoom,
                      maxZoom: h.maxZoom,
                      zoomRatio: h.zoomRatio,
                    },
                  }
                : prev
            );
            if (h.proActive && !proSimulated) {
              setProSimulated(true);
              void setProSimulation(true).then(setVcamStatus).catch(() => {});
            }
            if (Date.now() - lastZoomSentAt.current > 600) {
              setZoomLocal(h.zoomRatio);
            }
          })
          .catch(() => {});
      }
      void getVirtualCameraStatus().then(setVcamStatus).catch(() => {});
    }, 1000);

    return () => window.clearInterval(timer);
  }, [connection.connected, connection.mode]);

  // Gestión de micrófono externo de Windows (Web Audio API + VU Meter real)
  const stopExternalMic = useCallback(() => {
    if (extRafRef.current) {
      cancelAnimationFrame(extRafRef.current);
      extRafRef.current = 0;
    }
    extStreamRef.current?.getTracks().forEach((t) => t.stop());
    extStreamRef.current = null;
    if (extAudioCtxRef.current) {
      void extAudioCtxRef.current.close().catch(() => {});
      extAudioCtxRef.current = null;
    }
    extGainNodeRef.current = null;
    extMonitorGainRef.current = null;
    setExternalVuLevel(0);
  }, []);

  useEffect(() => {
    if (micMode !== "external") {
      stopExternalMic();
      return;
    }

    let cancelled = false;
    setMicError(null);

    const startExternal = async () => {
      try {
        const stream = await navigator.mediaDevices.getUserMedia({
          audio: selectedExternalMic
            ? {
                deviceId: { exact: selectedExternalMic },
                echoCancellation: true,
                noiseSuppression: true,
                autoGainControl: false,
              }
            : {
                echoCancellation: true,
                noiseSuppression: true,
              },
          video: false,
        });

        if (cancelled) {
          stream.getTracks().forEach((t) => t.stop());
          return;
        }

        // Tras obtener permiso, refrescar etiquetas reales de dispositivos
        void refreshAudioDevices();

        extStreamRef.current = stream;
        const ctx = new AudioContext();
        extAudioCtxRef.current = ctx;

        const source = ctx.createMediaStreamSource(stream);
        const gainNode = ctx.createGain();
        gainNode.gain.value = micMuted ? 0 : micGain;
        extGainNodeRef.current = gainNode;

        const analyser = ctx.createAnalyser();
        analyser.fftSize = 256;

        const monitorGain = ctx.createGain();
        monitorGain.gain.value = monitorAudio ? 1 : 0;
        extMonitorGainRef.current = monitorGain;

        source.connect(gainNode);
        gainNode.connect(analyser);
        gainNode.connect(monitorGain);
        monitorGain.connect(ctx.destination);

        const data = new Uint8Array(analyser.frequencyBinCount);
        const tick = () => {
          if (cancelled) return;
          analyser.getByteTimeDomainData(data);
          let sum = 0;
          for (let i = 0; i < data.length; i++) {
            const v = (data[i] - 128) / 128;
            sum += v * v;
          }
          const rms = Math.sqrt(sum / data.length);
          setExternalVuLevel(Math.min(1, rms * 3.5));
          extRafRef.current = requestAnimationFrame(tick);
        };
        extRafRef.current = requestAnimationFrame(tick);
      } catch (err) {
        if (!cancelled) {
          setMicError(
            `No se pudo abrir el micrófono externo (${String(err)}). Revisa permisos de micrófono en Windows.`
          );
        }
      }
    };

    void startExternal();
    return () => {
      cancelled = true;
      stopExternalMic();
    };
  }, [micMode, selectedExternalMic, stopExternalMic, refreshAudioDevices]);

  // Actualizar ganancia y monitoreo del micrófono externo en vivo sin reiniciarlo
  useEffect(() => {
    if (extGainNodeRef.current) {
      extGainNodeRef.current.gain.value = micMuted ? 0 : micGain;
    }
    if (extMonitorGainRef.current) {
      extMonitorGainRef.current.gain.value = monitorAudio ? 1 : 0;
    }
  }, [micMuted, micGain, monitorAudio]);

  // Gestión del audio del micrófono del teléfono en tiempo real (~35 ms) con AudioWorklet + DelayNode
  useEffect(() => {
    const shouldPlayPhoneAudio =
      connection.connected &&
      Boolean(connection.audioStreamUrl) &&
      micMode === "phone" &&
      monitorAudio;

    if (!shouldPlayPhoneAudio || !connection.audioStreamUrl) {
      if (pcmPlayerRef.current) {
        void pcmPlayerRef.current.stop();
        pcmPlayerRef.current = null;
      }
      setPhoneAudioLatencyMs(null);
      setPhoneLiveVu(0);
      return;
    }

    setMicError(null);
    const player = new LowLatencyPcmPlayer();
    pcmPlayerRef.current = player;

    void player.start(
      connection.audioStreamUrl,
      {
        gain: micGain,
        muted: micMuted,
        delayMs: audioSyncDelayMs,
        sinkId: selectedAudioOutput || undefined,
      },
      {
        onVuLevel: (lvl) => setPhoneLiveVu(lvl),
        onLatencyMs: (ms) => setPhoneAudioLatencyMs(ms),
        onError: (msg) => setMicError(msg),
      }
    );

    return () => {
      void player.stop();
      if (pcmPlayerRef.current === player) {
        pcmPlayerRef.current = null;
      }
      setPhoneAudioLatencyMs(null);
      setPhoneLiveVu(0);
    };
  }, [connection.connected, connection.audioStreamUrl, micMode, monitorAudio]);

  // Ajustes en caliente sin reiniciar el stream de audio (ganancia, mute, delay lip-sync y salida)
  useEffect(() => {
    pcmPlayerRef.current?.setGain(micGain, micMuted);
  }, [micGain, micMuted]);

  useEffect(() => {
    pcmPlayerRef.current?.setDelayMs(audioSyncDelayMs);
  }, [audioSyncDelayMs]);

  useEffect(() => {
    if (selectedAudioOutput) {
      void pcmPlayerRef.current?.setSinkId(selectedAudioOutput);
    }
  }, [selectedAudioOutput]);

  const handleConnectUsb = async (dev: UsbDevice) => {
    setConnecting(true);
    setErrorMsg(null);
    setNotice(null);
    try {
      const info = await connectUsbDevice(dev.serial, dev.model);
      setConnection(info);
      setZoomLocal(info.capabilities?.zoomRatio ?? 1.0);
      triggerConnectionToast(
        "usb",
        t.toastUsbTitle,
        `${info.deviceLabel ?? dev.model} • ${t.toastUsbSub}`
      );
    } catch (err) {
      setErrorMsg(String(err));
    } finally {
      setConnecting(false);
    }
  };

  const handleConnectWifi = async (ip: string, port = 47470, label?: string) => {
    setConnecting(true);
    setErrorMsg(null);
    setNotice(null);
    try {
      const info = await connectWifiDevice(ip, port, label);
      setConnection(info);
      setZoomLocal(info.capabilities?.zoomRatio ?? 1.0);
      triggerConnectionToast(
        "wifi",
        t.toastWifiTitle,
        `${info.deviceLabel ?? ip} • ${t.toastWifiSub} ${ip}:${port}`
      );
    } catch (err) {
      setErrorMsg(String(err));
    } finally {
      setConnecting(false);
    }
  };

  const handleStartDemo = () => {
    setErrorMsg(null);
    setNotice(null);
    const demo = createDemoConnection(
      "demo",
      "HONOR 90 Lite (Vista previa interactiva)"
    );
    setConnection(demo);
    setZoomLocal(1.0);
    setHealth({
      fps: 60,
      bitrateKbps: 8200,
      batteryPct: 86,
      activeResolution: "1080p",
      activeAspectRatio: "auto",
      manualRotation: 0,
      outputWidth: 1080,
      outputHeight: 1920,
      minZoom: 0.6,
      maxZoom: 8.0,
      zoomRatio: 1.0,
      connectionMode: "usb",
      audioMuted: false,
      audioGain: 1.0,
      audioLevel: 0.35,
      audioAvailable: true,
      activeLens: "back",
      latencyMs: 12,
    });
    triggerConnectionToast(
      "usb",
      "Modo Vista Previa activo",
      "Simulación interactiva de cámara y micrófono"
    );
  };

  const handleDisconnect = async () => {
    setNotice(null);
    const empty = await disconnectDevice();
    setConnection(empty);
    setVcamStatus((prev) => ({ ...prev, active: false }));
    triggerConnectionToast("off", t.toastOffTitle, t.toastOffSub);
  };

  const activeCapabilities = connection.capabilities;
  const resolutions: ResolutionCapability[] =
    activeCapabilities?.resolutions ?? DEFAULT_RESOLUTIONS;
  const activeResolution: ResolutionId =
    activeCapabilities?.activeResolution ?? "1080p";
  const activeAspectRatio: AspectRatioId =
    activeCapabilities?.activeAspectRatio ?? "auto";
  const manualRotation = activeCapabilities?.manualRotation ?? 0;
  const minZoom = activeCapabilities?.minZoom ?? 1.0;
  const maxZoom = activeCapabilities?.maxZoom ?? 8.0;

  const zoomPresets = [
    ...(minZoom < 0.95 ? [Number(minZoom.toFixed(1))] : []),
    1.0,
    ...(maxZoom >= 2.0 ? [2.0] : []),
    ...(maxZoom >= 3.0 ? [3.0] : []),
    ...(maxZoom >= 5.0 ? [5.0] : []),
  ];

  const handleZoomChange = async (value: number) => {
    const clamped = Math.max(minZoom, Math.min(maxZoom, Number(value.toFixed(2))));
    setZoomLocal(clamped);
    lastZoomSentAt.current = Date.now();

    if (!connection.connected) return;
    if (connection.mode === "demo" || !isTauriRuntime()) {
      setConnection((prev) =>
        prev.capabilities
          ? { ...prev, capabilities: { ...prev.capabilities, zoomRatio: clamped } }
          : prev
      );
      return;
    }

    try {
      const resp = await setCameraZoom(clamped);
      setConnection((prev) =>
        prev.capabilities
          ? {
              ...prev,
              capabilities: {
                ...prev.capabilities,
                minZoom: resp.minZoom,
                maxZoom: resp.maxZoom,
                zoomRatio: resp.zoomRatio,
              },
            }
          : prev
      );
    } catch {
      // Mantiene suavidad del slider
    }
  };

  const handleMicMuteToggle = async () => {
    const next = !micMuted;
    setMicMuted(next);
    if (micMode === "phone" && connection.connected && connection.mode !== "demo" && isTauriRuntime()) {
      try {
        await setPhoneAudio(next, micGain);
      } catch {}
    }
  };

  const handleMicGainChange = async (nextGain: number) => {
    setMicGain(nextGain);
    if (micMode === "phone" && connection.connected && connection.mode !== "demo" && isTauriRuntime()) {
      try {
        await setPhoneAudio(micMuted, nextGain);
      } catch {}
    }
  };

  const handleSelectMicMode = async (mode: MicSourceMode) => {
    setMicMode(mode);
    setMicError(null);
    if (connection.connected && connection.mode !== "demo" && isTauriRuntime()) {
      try {
        await setPhoneAudio(mode !== "phone" ? true : micMuted, micGain);
      } catch {}
    }
  };

  const handleSelectResolution = async (cap: ResolutionCapability) => {
    if (!connection.connected) {
      if (cap.id === "4k" || cap.id === "8k") {
        setNotice({
          title: `Requisitos para transmitir en ${cap.label}`,
          message:
            "Conecta tu teléfono por USB o Wi-Fi para consultar las capacidades reales del sensor.",
          requirements: [
            `Cámara móvil compatible con grabación continua en ${cap.label}`,
            "Cable USB de alta velocidad (USB 3.0 / 5 Gbps) o Wi-Fi 5/6 estable",
          ],
        });
      }
      return;
    }

    if (!cap.supported) {
      setNotice({
        title: `${cap.label} no está disponible en este teléfono`,
        message:
          cap.unsupportedReason ||
          `El sensor de ${activeCapabilities?.deviceModel ?? "este dispositivo"} soporta video continuo hasta ${
            activeCapabilities?.maxSensorVideoResolution ?? "1080p Full HD"
          }.`,
        requirements: [
          `Cámara y sensor compatibles con flujo de video ${cap.label}`,
          "Cable USB de alta velocidad (USB 3.0+ recomendado para 4K y 8K)",
        ],
      });
      return;
    }

    setNotice(null);

    if (connection.mode === "demo" || !isTauriRuntime()) {
      setConnection((prev) =>
        prev.capabilities
          ? {
              ...prev,
              capabilities: {
                ...prev.capabilities,
                activeResolution: cap.id,
              },
            }
          : prev
      );
      return;
    }

    try {
      const resp = await setResolution(cap.id);
      if (!resp.applied) {
        setNotice({
          title: resp.noticeTitle || `${cap.label} no soportado`,
          message:
            resp.noticeMessage ||
            "Este teléfono no soporta esta resolución en tiempo real.",
          requirements:
            resp.requirements.length > 0
              ? resp.requirements
              : [
                  `Cámara compatible con ${cap.label}`,
                  "Cable USB de alta velocidad (USB 3.0+)",
                ],
        });
      } else {
        setConnection((prev) =>
          prev.capabilities
            ? {
                ...prev,
                capabilities: {
                  ...prev.capabilities,
                  activeResolution: resp.activeResolution,
                },
              }
            : prev
        );
      }
    } catch (err) {
      setErrorMsg(String(err));
    }
  };

  const handleSelectAspectRatio = async (format: AspectRatioId) => {
    if (!connection.connected) return;
    setErrorMsg(null);

    if (connection.mode === "demo" || !isTauriRuntime()) {
      setConnection((prev) =>
        prev.capabilities
          ? {
              ...prev,
              capabilities: {
                ...prev.capabilities,
                activeAspectRatio: format,
              },
            }
          : prev
      );
      return;
    }

    try {
      const resp = await setAspectRatio(format);
      setConnection((prev) =>
        prev.capabilities
          ? {
              ...prev,
              capabilities: {
                ...prev.capabilities,
                activeAspectRatio: resp.activeAspectRatio,
                manualRotation: resp.manualRotation,
              },
            }
          : prev
      );
    } catch (err) {
      setErrorMsg(String(err));
    }
  };

  const handleRotate90 = async () => {
    if (!connection.connected) return;
    setErrorMsg(null);

    if (connection.mode === "demo" || !isTauriRuntime()) {
      setConnection((prev) =>
        prev.capabilities
          ? {
              ...prev,
              capabilities: {
                ...prev.capabilities,
                manualRotation: (prev.capabilities.manualRotation + 90) % 360,
              },
            }
          : prev
      );
      return;
    }

    try {
      const resp = await rotateVideo90();
      setConnection((prev) =>
        prev.capabilities
          ? {
              ...prev,
              capabilities: {
                ...prev.capabilities,
                activeAspectRatio: resp.activeAspectRatio,
                manualRotation: resp.manualRotation,
              },
            }
          : prev
      );
    } catch (err) {
      setErrorMsg(String(err));
    }
  };

  const handleTogglePro = async () => {
    const next = !proSimulated;
    setProSimulated(next);
    try {
      const updated = await setProSimulation(next);
      setVcamStatus(updated);
    } catch {}
  };

  const handleSwitchLens = async () => {
    if (!connection.connected) return;
    if (connection.mode === "demo" || !isTauriRuntime()) {
      setConnection((prev) =>
        prev.capabilities
          ? {
              ...prev,
              capabilities: {
                ...prev.capabilities,
                activeLens: prev.capabilities.activeLens === "back" ? "front" : "back",
              },
            }
          : prev
      );
      return;
    }
    try {
      const updatedCaps = await switchCameraLens();
      setConnection((prev) => ({ ...prev, capabilities: updatedCaps }));
      setZoomLocal(updatedCaps.zoomRatio);
    } catch (err) {
      setErrorMsg(String(err));
    }
  };

  const handleToggleTorch = async () => {
    if (!connection.connected) return;
    if (connection.mode === "demo" || !isTauriRuntime()) {
      setConnection((prev) =>
        prev.capabilities
          ? {
              ...prev,
              capabilities: {
                ...prev.capabilities,
                torchEnabled: !prev.capabilities.torchEnabled,
              },
            }
          : prev
      );
      return;
    }
    try {
      const enabled = await toggleTorch();
      setConnection((prev) =>
        prev.capabilities
          ? {
              ...prev,
              capabilities: { ...prev.capabilities, torchEnabled: enabled },
            }
          : prev
      );
    } catch (err) {
      setErrorMsg(String(err));
    }
  };

  const handleToggleVirtualCam = async () => {
    if (!connection.connected) {
      setErrorMsg("Conecta tu teléfono antes de encender la salida de Cámara Virtual.");
      return;
    }
    setErrorMsg(null);
    try {
      const next = !vcamStatus.active;
      const updated = await toggleVirtualCamera(next);
      setVcamStatus({ ...updated, watermarkEnabled: !proSimulated });
    } catch (err) {
      setErrorMsg(String(err));
    }
  };

  const handleCopyBridgeUrl = async () => {
    try {
      await navigator.clipboard.writeText(vcamStatus.bridgeStreamUrl);
      setCopiedUrl(true);
      window.setTimeout(() => setCopiedUrl(false), 1800);
    } catch {}
  };

  const activeResObj =
    resolutions.find((r) => r.id === activeResolution) ?? resolutions[1];

  const activeFormatObj =
    ASPECT_FORMATS.find((f) => f.id === activeAspectRatio) ?? ASPECT_FORMATS[0];

  // Calcula el rectángulo exacto que ocupa el video dentro del visor según el formato activo
  const videoW =
    naturalVideoSize.width > 0
      ? naturalVideoSize.width
      : health && health.outputWidth > 0
      ? health.outputWidth
      : activeAspectRatio === "9:16"
      ? 9
      : activeAspectRatio === "16:9"
      ? 16
      : activeAspectRatio === "4:5"
      ? 4
      : activeAspectRatio === "1:1"
      ? 1
      : 16;

  const videoH =
    naturalVideoSize.height > 0
      ? naturalVideoSize.height
      : health && health.outputHeight > 0
      ? health.outputHeight
      : activeAspectRatio === "9:16"
      ? 16
      : activeAspectRatio === "16:9"
      ? 9
      : activeAspectRatio === "4:5"
      ? 5
      : activeAspectRatio === "1:1"
      ? 1
      : 9;

  let frameBoxStyle: CSSProperties | undefined;
  if (viewportSize.width > 0 && viewportSize.height > 0 && videoW > 0 && videoH > 0) {
    const vpRatio = viewportSize.width / viewportSize.height;
    const vidRatio = videoW / videoH;
    const fitW =
      vidRatio > vpRatio ? viewportSize.width : viewportSize.height * vidRatio;
    const fitH =
      vidRatio > vpRatio ? viewportSize.width / vidRatio : viewportSize.height;
    frameBoxStyle = {
      width: Math.floor(fitW),
      height: Math.floor(fitH),
    };
  }

  const displayedVu =
    micMode === "off" || micMuted
      ? 0
      : micMode === "external"
      ? externalVuLevel
      : monitorAudio
      ? phoneLiveVu
      : health?.audioLevel ?? 0;

  return (
    <div className="studio-shell">

      {/* Barra superior */}
      <header className="topbar">
        <div className="brand">
          <div className="brand-mark">
            <img src="/app-icon.png" alt="StreamCam Studio" />
          </div>
          <div>
            <div className="brand-title">StreamCam Studio</div>
            <div className="brand-sub">{t.brandSub}</div>
          </div>
        </div>

        <div className="topbar-right">
          {/* Indicador persistente bien visible: USB vs Wi-Fi */}
          <div
            className={`status-pill ${
              connection.connected
                ? connection.mode === "wifi"
                  ? "wifi-live"
                  : "live"
                : ""
            }`}
          >
            <span className="status-dot" />
            {connection.connected ? (
              connection.mode === "usb" ? (
                <>
                  <Usb size={13} />
                  <span>
                    {t.connectedUsb} • {connection.deviceLabel ?? "Android"}
                  </span>
                </>
              ) : connection.mode === "wifi" ? (
                <>
                  <Wifi size={13} />
                  <span>
                    {t.connectedWifi} • {connection.deviceLabel ?? "Phone"}
                  </span>
                </>
              ) : (
                <span>{t.demoPreview}</span>
              )
            ) : (
              <span>{t.noConnection}</span>
            )}
          </div>

          {/* Selector de idioma ES / EN / PT / FR */}
          <div className="lang-switcher" aria-label="Idioma / Language">
            <Globe size={13} color="#38bdf8" style={{ marginLeft: 5, marginRight: 2 }} />
            {LANGUAGE_OPTIONS.map((opt) => (
              <button
                key={opt.code}
                className={`lang-btn ${lang === opt.code ? "active" : ""}`}
                onClick={() => handleSelectLang(opt.code)}
              >
                {opt.label}
              </button>
            ))}
          </div>

          <button
            className={`pro-pill-btn ${proSimulated ? "active" : ""}`}
            onClick={handleTogglePro}
            title={t.simProTitle}
          >
            <Crown size={14} />
            {proSimulated ? t.proActivePill : t.freeModePill}
          </button>
        </div>
      </header>

      {/* Área principal */}
      <main className="workspace">
        {/* Columna izquierda: Vista previa + Formatos + Zoom + Resoluciones */}
        <section className="stage-column">
          <div className="viewport-card" ref={viewportRef}>
            {/* Telemetría superior izquierda incluyendo badge claro USB / Wi-Fi */}
            {connection.connected && (
              <div className="hud-top-left">
                <span
                  className={`hud-chip ${
                    connection.mode === "wifi" ? "wifi-badge" : "usb-badge"
                  }`}
                >
                  {connection.mode === "wifi" ? (
                    <>
                      <Wifi size={12} />
                      Wi-Fi
                    </>
                  ) : (
                    <>
                      <Usb size={12} />
                      USB
                    </>
                  )}
                </span>
                <span className="hud-chip">
                  <Sparkles size={12} color="#38bdf8" />
                  {activeResObj.label}
                </span>
                <span className="hud-chip">
                  {activeFormatObj.title}
                  {health && health.outputWidth > 0
                    ? ` (${health.outputWidth}×${health.outputHeight})`
                    : ""}
                </span>
                <span className="hud-chip">{zoomLocal.toFixed(1)}x</span>
                <span className="hud-chip">
                  {health ? `${Math.round(health.fps)} FPS` : `${activeResObj.maxFps} FPS`}
                </span>
              </div>
            )}

            {/* Notificación emergente de conexión (USB / Wi-Fi / Desconectado) */}
            {connToast && (
              <div className={`connection-toast ${connToast.kind}`} role="status">
                {connToast.kind === "usb" ? (
                  <Usb size={18} />
                ) : connToast.kind === "wifi" ? (
                  <Wifi size={18} />
                ) : (
                  <Smartphone size={18} />
                )}
                <div>
                  <div className="toast-title">{connToast.title}</div>
                  <div className="toast-sub">{connToast.subtitle}</div>
                </div>
                <button
                  className="icon-close-btn"
                  onClick={() => setConnToast(null)}
                  aria-label="Cerrar notificación"
                >
                  <X size={14} />
                </button>
              </div>
            )}

            {connection.connected && connection.streamUrl ? (
              <div className="video-frame-wrap" style={frameBoxStyle}>
                <img
                  ref={videoImgRef}
                  key={`${connection.streamUrl}-${streamRetry}`}
                  src={`${connection.streamUrl}&r=${streamRetry}`}
                  alt="Video en vivo de StreamCam Studio"
                  className={`video-feed ${mirrorPreview ? "mirrored" : ""}`}
                  onLoad={(e) => {
                    const el = e.currentTarget;
                    if (el.naturalWidth > 0 && el.naturalHeight > 0) {
                      setNaturalVideoSize({
                        width: el.naturalWidth,
                        height: el.naturalHeight,
                      });
                    }
                  }}
                  onError={() => {
                    window.setTimeout(() => {
                      setStreamRetry((n) => n + 1);
                    }, 1000);
                  }}
                />
                {/* Sello de agua anclado SIEMPRE a la esquina inferior derecha del video real */}
                <div
                  className={`watermark-overlay ${proSimulated ? "hidden" : ""}`}
                  aria-hidden={proSimulated}
                >
                  <span className="watermark-dot" />
                  <span>StreamCam Studio</span>
                </div>
              </div>
            ) : connection.connected ? (
              <div className="video-frame-wrap" style={frameBoxStyle}>
                <div className="demo-canvas">
                  <div className="demo-orb" />
                  <div className="demo-badge">
                    <h3>{connection.deviceLabel}</h3>
                    <p>
                      Formato: <strong>{activeFormatObj.title}</strong> • Zoom:{" "}
                      <strong>{zoomLocal.toFixed(1)}x</strong> • Micrófono:{" "}
                      <strong>
                        {micMode === "phone"
                          ? "Celular"
                          : micMode === "external"
                          ? "Externo"
                          : "Silenciado"}
                      </strong>
                      .
                    </p>
                  </div>
                </div>
                <div
                  className={`watermark-overlay ${proSimulated ? "hidden" : ""}`}
                  aria-hidden={proSimulated}
                >
                  <span className="watermark-dot" />
                  <span>StreamCam Studio</span>
                </div>
              </div>
            ) : (
              <div className="empty-stage">
                <div className="empty-icon">
                  <Smartphone size={28} />
                </div>
                <h2>{t.emptyTitle}</h2>
                <p>{t.emptyDesc}</p>
                <div className="empty-actions">
                  <button className="btn-primary" onClick={refreshUsb}>
                    <Usb size={15} />
                    {t.detectUsb}
                  </button>
                  <button className="btn-secondary" onClick={handleStartDemo}>
                    <MonitorPlay size={15} />
                    {t.tryDemo}
                  </button>
                </div>
              </div>
            )}

            {/* Aviso amigable para 4K / 8K no soportados (NO interrumpe el video) */}
            {notice && (
              <div className="resolution-notice" role="status">
                <div className="notice-header">
                  <div className="notice-title-row">
                    <AlertTriangle size={16} />
                    <span>{notice.title}</span>
                  </div>
                  <button
                    className="icon-close-btn"
                    onClick={() => setNotice(null)}
                    aria-label="Cerrar aviso"
                  >
                    <X size={15} />
                  </button>
                </div>
                <p className="notice-body">{notice.message}</p>
                <ul className="notice-reqs">
                  {notice.requirements.map((req) => (
                    <li key={req}>
                      <Check size={13} color="#38bdf8" />
                      <span>{req}</span>
                    </li>
                  ))}
                </ul>
                <div className="notice-footer">{t.uninterruptedFooter}</div>
              </div>
            )}
          </div>

          {/* Barra inferior: Formatos + Zoom real + Resoluciones + Controles */}
          <div className="controls-dock">
            {/* Fila 1: Selector de Formato + Controles de cámara */}
            <div className="dock-row">
              <div className="format-group" aria-label={t.formatLabel}>
                <span className="dock-label">{t.formatLabel}</span>
                {ASPECT_FORMATS.map((fmt) => {
                  const isActive = activeAspectRatio === fmt.id;
                  const sub = t.formatSubs[fmt.id] ?? fmt.subtitle;
                  return (
                    <button
                      key={fmt.id}
                      className={`format-btn ${isActive ? "active" : ""}`}
                      onClick={() => void handleSelectAspectRatio(fmt.id)}
                      disabled={!connection.connected}
                      title={`${fmt.title} — ${sub}`}
                    >
                      <span className="format-title">{fmt.title}</span>
                      <span className="format-sub">{sub}</span>
                    </button>
                  );
                })}
              </div>

              <div className="cam-actions">
                <button
                  className={`tool-btn ${manualRotation !== 0 ? "active" : ""}`}
                  disabled={!connection.connected}
                  onClick={() => void handleRotate90()}
                  title={t.rotate90}
                >
                  <RotateCw size={15} />
                  {manualRotation === 0 ? t.rotate90 : `${manualRotation}°`}
                </button>

                <button
                  className="tool-btn"
                  disabled={!connection.connected}
                  onClick={handleSwitchLens}
                >
                  <SwitchCamera size={15} />
                  {t.lens}
                </button>

                <button
                  className={`tool-btn ${
                    activeCapabilities?.torchEnabled ? "active" : ""
                  }`}
                  disabled={!connection.connected || !activeCapabilities?.torchAvailable}
                  onClick={handleToggleTorch}
                >
                  <Flashlight size={15} />
                  {t.light}
                </button>

                <button
                  className={`tool-btn ${mirrorPreview ? "active" : ""}`}
                  onClick={() => setMirrorPreview((v) => !v)}
                >
                  <FlipHorizontal2 size={15} />
                  {t.mirror}
                </button>
              </div>
            </div>

            {/* Fila 2: Corrección de Zoom en tiempo real */}
            <div className="dock-row">
              <div className="zoom-strip" style={{ flex: 1 }}>
                <span className="dock-label" style={{ display: "inline-flex", alignItems: "center", gap: 4 }}>
                  <ZoomIn size={13} color="#38bdf8" />
                  Zoom
                </span>
                <div className="zoom-presets">
                  {zoomPresets.map((z) => (
                    <button
                      key={z}
                      className={`zoom-chip ${Math.abs(zoomLocal - z) < 0.16 ? "active" : ""}`}
                      disabled={!connection.connected}
                      onClick={() => void handleZoomChange(z)}
                    >
                      {Number.isInteger(z) ? `${z}x` : `${z.toFixed(1)}x`}
                    </button>
                  ))}
                </div>
                <input
                  type="range"
                  className="range-slider"
                  style={{ flex: 1, minWidth: 120 }}
                  min={minZoom}
                  max={maxZoom}
                  step={0.1}
                  value={Math.max(minZoom, Math.min(maxZoom, zoomLocal))}
                  disabled={!connection.connected}
                  onChange={(e) => void handleZoomChange(parseFloat(e.target.value))}
                  aria-label="Control de zoom de la cámara"
                />
                <span className="zoom-value">{zoomLocal.toFixed(1)}x</span>
              </div>
            </div>

            {/* Fila 3: Botones de resolución SIEMPRE VISIBLES */}
            <div className="dock-row">
              <div className="resolution-group" aria-label={t.qualityLabel}>
                <span className="dock-label">{t.qualityLabel}</span>
                {resolutions.map((res) => {
                  const isActive = connection.connected && activeResolution === res.id;
                  const isUnsupported = connection.connected && !res.supported;
                  return (
                    <button
                      key={res.id}
                      className={`res-btn ${isActive ? "active" : ""} ${
                        isUnsupported ? "unsupported" : ""
                      }`}
                      onClick={() => void handleSelectResolution(res)}
                    >
                      <div className="res-btn-top">
                        <span className="res-label">{res.label}</span>
                        {connection.connected && (
                          <span
                            className={`res-tag ${res.supported ? "ok" : "warn"}`}
                          >
                            {isActive
                              ? t.active
                              : res.supported
                              ? t.ready
                              : t.reqShort}
                          </span>
                        )}
                      </div>
                      <span className="res-meta">
                        {res.width}×{res.height}
                      </span>
                    </button>
                  );
                })}
              </div>
            </div>
          </div>
        </section>

        {/* Columna derecha: Conexión, Micrófono, Cámara Virtual y Pro */}
        <aside className="sidebar">
          {/* Panel 1: Conexión USB / Wi-Fi */}
          <div className="panel-card">
            <div className="panel-title-row">
              <div className="panel-title">
                <Smartphone size={16} color="#38bdf8" />
                <span>{t.phoneConnectionTitle}</span>
              </div>
              <span className="free-badge">{t.usbFreeBadge}</span>
            </div>

            <div className="tabs">
              <button
                className={`tab-btn ${connTab === "usb" ? "active" : ""}`}
                onClick={() => setConnTab("usb")}
              >
                <Usb size={14} />
                {t.usbTab}
              </button>
              <button
                className={`tab-btn ${connTab === "wifi" ? "active" : ""}`}
                onClick={() => setConnTab("wifi")}
              >
                <Wifi size={14} />
                {t.wifiTab}
              </button>
            </div>

            {connTab === "usb" ? (
              <>
                <div className="device-list">
                  {usbDevices.length === 0 ? (
                    <p className="helper-text">{t.noUsbDevices}</p>
                  ) : (
                    usbDevices.map((dev) => (
                      <div key={dev.serial} className="device-item">
                        <div>
                          <div className="device-name">
                            {dev.model}
                            <span className="platform-chip">
                              {dev.platform === "ios" ? "iPhone" : "Android"}
                            </span>
                          </div>
                          <div className="device-sub">
                            {dev.authorized
                              ? `ADB • ${dev.serial}`
                              : "USB Debugging"}
                          </div>
                        </div>
                        <button
                          className="btn-primary"
                          disabled={!dev.authorized || connecting}
                          onClick={() => void handleConnectUsb(dev)}
                        >
                          {connecting ? "..." : t.connect}
                        </button>
                      </div>
                    ))
                  )}
                </div>

                <div style={{ display: "flex", gap: 8 }}>
                  <button
                    className="btn-secondary"
                    style={{ flex: 1 }}
                    onClick={() => void refreshUsb()}
                    disabled={scanningUsb}
                  >
                    <RefreshCw size={14} />
                    {scanningUsb ? t.searching : t.refreshUsb}
                  </button>
                  {connection.connected && (
                    <button className="btn-danger" onClick={handleDisconnect}>
                      {t.disconnect}
                    </button>
                  )}
                </div>
              </>
            ) : (
              <>
                <div className="device-list">
                  {wifiDevices.length === 0 ? (
                    <p className="helper-text">{t.listeningWifi}</p>
                  ) : (
                    wifiDevices.map((dev) => (
                      <div key={dev.id} className="device-item">
                        <div>
                          <div className="device-name">
                            {dev.name}
                            <span className="platform-chip">
                              {dev.platform === "ios" ? "iPhone" : "Android"}
                            </span>
                          </div>
                          <div className="device-sub">
                            {dev.ip}:{dev.port}
                          </div>
                        </div>
                        <button
                          className="btn-primary"
                          disabled={connecting}
                          onClick={() =>
                            void handleConnectWifi(dev.ip, dev.port, dev.name)
                          }
                        >
                          {t.connect}
                        </button>
                      </div>
                    ))
                  )}
                </div>

                <div className="input-row">
                  <input
                    className="text-input"
                    value={manualIp}
                    onChange={(e) => setManualIp(e.target.value)}
                    placeholder={t.manualIpPlaceholder}
                  />
                  <button
                    className="btn-secondary"
                    disabled={connecting || !manualIp.trim()}
                    onClick={() => void handleConnectWifi(manualIp)}
                  >
                    {t.join}
                  </button>
                </div>
                {connection.connected && (
                  <button className="btn-danger" onClick={handleDisconnect}>
                    {t.disconnectWifi}
                  </button>
                )}
              </>
            )}

            {errorMsg && <div className="error-box">{errorMsg}</div>}
          </div>

          {/* Panel 2: Micrófono (Celular o Externo en PC) */}
          <div className="panel-card">
            <div className="panel-title-row">
              <div className="panel-title">
                {micMode === "off" || micMuted ? (
                  <MicOff size={16} color="#f43f5e" />
                ) : (
                  <Mic size={16} color="#10b981" />
                )}
                <span>{t.micTitle}</span>
              </div>
              <span
                className="res-tag"
                style={{
                  background:
                    micMode === "off" || micMuted
                      ? "rgba(244, 63, 94, 0.16)"
                      : "rgba(16, 185, 129, 0.16)",
                  color: micMode === "off" || micMuted ? "#fda4af" : "#6ee7b7",
                }}
              >
                {micMode === "off"
                  ? t.micOffTag
                  : micMuted
                  ? t.micMutedTag
                  : micMode === "phone"
                  ? t.micPhone
                  : t.micExternal}
              </span>
            </div>

            {/* Selector 3 modos: Celular / Externo / Silencio */}
            <div className="tabs-3">
              <button
                className={`tab-btn ${micMode === "phone" ? "active" : ""}`}
                onClick={() => void handleSelectMicMode("phone")}
              >
                <Smartphone size={13} />
                {t.micPhone}
              </button>
              <button
                className={`tab-btn ${micMode === "external" ? "active" : ""}`}
                onClick={() => void handleSelectMicMode("external")}
              >
                <Mic size={13} />
                {t.micExternal}
              </button>
              <button
                className={`tab-btn ${micMode === "off" ? "active" : ""}`}
                onClick={() => void handleSelectMicMode("off")}
              >
                <MicOff size={13} />
                {t.micOff}
              </button>
            </div>

            {micMode === "external" && (
              <div style={{ display: "flex", gap: 6 }}>
                <select
                  className="select-input"
                  value={selectedExternalMic}
                  onChange={(e) => setSelectedExternalMic(e.target.value)}
                >
                  {externalMics.length === 0 ? (
                    <option value="">Buscando micrófonos de Windows...</option>
                  ) : (
                    externalMics.map((m) => (
                      <option key={m.deviceId} value={m.deviceId}>
                        {m.label}
                      </option>
                    ))
                  )}
                </select>
                <button
                  className="btn-secondary"
                  onClick={() => void refreshAudioDevices()}
                  title="Actualizar lista de micrófonos"
                >
                  <RefreshCw size={13} />
                </button>
              </div>
            )}

            {micMode !== "off" && (
              <>
                {/* Medidor VU en tiempo real */}
                <div className="vu-wrap">
                  <button
                    className={`tool-btn ${micMuted ? "" : "active"}`}
                    style={{ padding: "6px 10px" }}
                    onClick={() => void handleMicMuteToggle()}
                    title={micMuted ? "Activar micrófono" : "Silenciar micrófono"}
                  >
                    {micMuted ? <MicOff size={14} /> : <Mic size={14} />}
                  </button>
                  <div className="vu-track" aria-label="Nivel de micrófono">
                    <div
                      className="vu-fill"
                      style={{ width: `${Math.round(displayedVu * 100)}%` }}
                    />
                  </div>
                </div>

                {/* Ganancia / Volumen */}
                <div className="slider-row">
                  <span className="kv-label">{t.gain}</span>
                  <input
                    type="range"
                    className="range-slider"
                    min={0}
                    max={2}
                    step={0.05}
                    value={micGain}
                    onChange={(e) =>
                      void handleMicGainChange(parseFloat(e.target.value))
                    }
                  />
                  <span className="kv-label" style={{ minWidth: 34, textAlign: "right" }}>
                    {Math.round(micGain * 100)}%
                  </span>
                </div>

                {/* Monitoreo / Enrutamiento a salida Windows o Cable Virtual */}
                <div className="switch-row" style={{ padding: "8px 10px" }}>
                  <div style={{ display: "flex", alignItems: "center", gap: 7 }}>
                    {monitorAudio ? (
                      <Volume2 size={15} color="#38bdf8" />
                    ) : (
                      <VolumeX size={15} color="#64748b" />
                    )}
                    <div>
                      <div className="device-name" style={{ fontSize: 12 }}>
                        {t.listenRoute}
                      </div>
                      <div className="device-sub">
                        {micMode === "phone"
                          ? t.listenRoutePhoneSub
                          : t.listenRouteExtSub}
                      </div>
                    </div>
                  </div>
                  <button
                    role="switch"
                    aria-checked={monitorAudio}
                    className={`switch-track ${monitorAudio ? "on" : ""}`}
                    onClick={() => setMonitorAudio((v) => !v)}
                  >
                    <span className="switch-thumb" />
                  </button>
                </div>

                {micMode === "phone" && monitorAudio && (
                  <>
                    {/* Ajuste fino de sincronización Lip-Sync A/V en tiempo real */}
                    <div className="slider-row">
                      <span className="kv-label">{t.syncAv}</span>
                      <input
                        type="range"
                        className="range-slider"
                        min={0}
                        max={300}
                        step={5}
                        value={audioSyncDelayMs}
                        onChange={(e) =>
                          setAudioSyncDelayMs(parseInt(e.target.value, 10))
                        }
                      />
                      <span
                        className="kv-label"
                        style={{ minWidth: 52, textAlign: "right", color: "#6ee7b7" }}
                      >
                        {audioSyncDelayMs} ms
                      </span>
                    </div>

                    {phoneAudioLatencyMs !== null && (
                      <div className="helper-text" style={{ color: "#6ee7b7" }}>
                        {t.realtimeAudioBuffer}{" "}
                        <strong>~{phoneAudioLatencyMs} ms</strong>
                        {audioSyncDelayMs > 0 ? ` (+${audioSyncDelayMs} ms)` : ""}
                      </div>
                    )}

                    {audioOutputs.length > 0 && (
                      <select
                        className="select-input"
                        value={selectedAudioOutput}
                        onChange={(e) => setSelectedAudioOutput(e.target.value)}
                      >
                        {audioOutputs.map((out) => (
                          <option key={out.deviceId} value={out.deviceId}>
                            {t.outputPrefix} {out.label}
                          </option>
                        ))}
                      </select>
                    )}
                  </>
                )}

                {micMode === "phone" && connection.audioStreamUrl && (
                  <div className="code-chip">
                    <span>{connection.audioStreamUrl}</span>
                  </div>
                )}
              </>
            )}

            {micError && <div className="error-box">{micError}</div>}
          </div>

          {/* Panel 3: Cámara Virtual para Windows */}
          <div className="panel-card">
            <div className="panel-title-row">
              <div className="panel-title">
                <MonitorPlay size={16} color="#10b981" />
                <span>{t.vcamTitle}</span>
              </div>
              <span
                className="res-tag"
                style={{
                  background: vcamStatus.active
                    ? "rgba(16, 185, 129, 0.16)"
                    : "rgba(148, 163, 184, 0.14)",
                  color: vcamStatus.active ? "#6ee7b7" : "#94a3b8",
                }}
              >
                {vcamStatus.active ? t.vcamLive : t.vcamIdle}
              </span>
            </div>

            <button
              className={vcamStatus.active ? "btn-danger" : "btn-primary"}
              onClick={handleToggleVirtualCam}
              disabled={!connection.connected}
            >
              <MonitorPlay size={15} />
              {vcamStatus.active ? t.vcamStop : t.vcamStart}
            </button>

            <div className="kv-grid">
              <div className="kv-box">
                <div className="kv-label">{t.croppedOutput}</div>
                <div className="kv-value">
                  {vcamStatus.outputWidth}×{vcamStatus.outputHeight}
                </div>
              </div>
              <div className="kv-box">
                <div className="kv-label">{t.framesSent}</div>
                <div className="kv-value">{vcamStatus.framesPushed}</div>
              </div>
            </div>

            <div className="code-chip">
              <span>{vcamStatus.bridgeStreamUrl}</span>
              <button
                onClick={handleCopyBridgeUrl}
                style={{ color: "#38bdf8", display: "grid", placeItems: "center" }}
              >
                {copiedUrl ? <Check size={14} /> : <Copy size={14} />}
              </button>
            </div>
          </div>

          {/* Panel 4: Marca de agua y Plan Pro */}
          <div className="panel-card">
            <div className="panel-title-row">
              <div className="panel-title">
                <Crown size={16} color="#a855f7" />
                <span>{t.watermarkTitle}</span>
              </div>
            </div>

            <div className="switch-row">
              <div>
                <div className="device-name">{t.simProTitle}</div>
                <div className="device-sub">
                  {proSimulated ? t.simProOnSub : t.simProOffSub}
                </div>
              </div>
              <button
                role="switch"
                aria-checked={proSimulated}
                className={`switch-track ${proSimulated ? "on" : ""}`}
                onClick={handleTogglePro}
              >
                <span className="switch-thumb" />
              </button>
            </div>
          </div>

          {/* Bloque discreto de espacio publicitario (solo visible en Plan Gratis; desaparece al instante en Pro) */}
          {!proSimulated && (
            <div className="ad-slot-card" role="complementary" aria-label={t.adSpaceTag}>
              <div className="ad-slot-badge">{t.adSpaceTag}</div>
              <div className="ad-slot-title">{t.adSpaceTitle}</div>
              <p className="ad-slot-desc">{t.adSpaceDesc}</p>
              <button className="ad-slot-btn" onClick={handleTogglePro}>
                <Crown size={13} />
                {t.adSpaceCta}
              </button>
            </div>
          )}
        </aside>
      </main>
    </div>
  );
}
