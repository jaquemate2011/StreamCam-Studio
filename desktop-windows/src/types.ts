export type ResolutionId = "720p" | "1080p" | "4k" | "8k";
export type AspectRatioId = "auto" | "9:16" | "16:9" | "4:5" | "1:1";
export type MicSourceMode = "phone" | "external" | "off";

export interface AspectFormatOption {
  id: AspectRatioId;
  title: string;
  subtitle: string;
}

export const ASPECT_FORMATS: AspectFormatOption[] = [
  { id: "auto", title: "Auto", subtitle: "Teléfono" },
  { id: "9:16", title: "9:16", subtitle: "TikTok / Reels" },
  { id: "16:9", title: "16:9", subtitle: "YouTube / PC" },
  { id: "4:5", title: "4:5", subtitle: "Instagram" },
  { id: "1:1", title: "1:1", subtitle: "Cuadrado" },
];

export interface ResolutionCapability {
  id: ResolutionId;
  label: string;
  width: number;
  height: number;
  supported: boolean;
  maxFps: number;
  requiresHighSpeedUsb: boolean;
  unsupportedReason?: string | null;
}

export interface DeviceCapabilities {
  deviceModel: string;
  manufacturer: string;
  androidVersion: string;
  activeLens: "back" | "front" | string;
  activeResolution: ResolutionId;
  activeAspectRatio: AspectRatioId;
  manualRotation: number;
  minZoom: number;
  maxZoom: number;
  zoomRatio: number;
  maxSensorVideoResolution: string;
  torchAvailable: boolean;
  torchEnabled: boolean;
  resolutions: ResolutionCapability[];
}

export interface FormatResponse {
  activeAspectRatio: AspectRatioId;
  manualRotation: number;
}

export interface ZoomResponse {
  minZoom: number;
  maxZoom: number;
  zoomRatio: number;
}

export interface AudioConfigResponse {
  available: boolean;
  active: boolean;
  muted: boolean;
  gain: number;
  level: number;
}

export interface UsbDevice {
  serial: string;
  model: string;
  product: string;
  platform?: string;
  status: string;
  authorized: boolean;
  forwarded: boolean;
}

export interface WifiDevice {
  id: string;
  name: string;
  model: string;
  platform?: string;
  ip: string;
  port: number;
  lastSeenMs: number;
}

export interface ConnectionInfo {
  connected: boolean;
  mode: "usb" | "wifi" | "demo" | "none";
  baseUrl?: string | null;
  streamUrl?: string | null;
  audioStreamUrl?: string | null;
  deviceLabel?: string | null;
  capabilities?: DeviceCapabilities | null;
}

export interface ResolutionChangeResponse {
  applied: boolean;
  activeResolution: ResolutionId;
  streamInterrupted: boolean;
  noticeTitle?: string | null;
  noticeMessage?: string | null;
  requirements: string[];
}

export interface DeviceHealth {
  fps: number;
  bitrateKbps: number;
  batteryPct: number;
  activeResolution: ResolutionId;
  activeAspectRatio: AspectRatioId;
  manualRotation: number;
  outputWidth: number;
  outputHeight: number;
  minZoom: number;
  maxZoom: number;
  zoomRatio: number;
  connectionMode: string;
  audioMuted: boolean;
  audioGain: number;
  audioLevel: number;
  audioAvailable: boolean;
  proActive?: boolean;
  activeLens: string;
  latencyMs: number;
}

export interface VirtualCamStatus {
  active: boolean;
  sharedMemoryName: string;
  bridgeStreamUrl: string;
  framesPushed: number;
  outputWidth: number;
  outputHeight: number;
  watermarkEnabled: boolean;
  driverReady: boolean;
  obsVcamDetected: boolean;
}

export const DEFAULT_RESOLUTIONS: ResolutionCapability[] = [
  {
    id: "720p",
    label: "720p HD",
    width: 1280,
    height: 720,
    supported: true,
    maxFps: 60,
    requiresHighSpeedUsb: false,
    unsupportedReason: null,
  },
  {
    id: "1080p",
    label: "1080p Full HD",
    width: 1920,
    height: 1080,
    supported: true,
    maxFps: 60,
    requiresHighSpeedUsb: false,
    unsupportedReason: null,
  },
  {
    id: "4k",
    label: "4K",
    width: 3840,
    height: 2160,
    supported: false,
    maxFps: 30,
    requiresHighSpeedUsb: true,
    unsupportedReason:
      "Conecta tu teléfono para consultar si el sensor admite 4K en vivo.",
  },
  {
    id: "8k",
    label: "8K",
    width: 7680,
    height: 4320,
    supported: false,
    maxFps: 24,
    requiresHighSpeedUsb: true,
    unsupportedReason:
      "8K requiere un sensor de cámara compatible con video 8K y cable USB de alta velocidad.",
  },
];
