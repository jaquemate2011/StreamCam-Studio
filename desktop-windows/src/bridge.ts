import { invoke } from "@tauri-apps/api/core";
import type {
  AspectRatioId,
  AudioConfigResponse,
  ConnectionInfo,
  DeviceCapabilities,
  DeviceHealth,
  FormatResponse,
  ResolutionChangeResponse,
  ResolutionId,
  UsbDevice,
  VirtualCamStatus,
  WifiDevice,
  ZoomResponse,
} from "./types";

export function isTauriRuntime(): boolean {
  return typeof window !== "undefined" && "__TAURI_INTERNALS__" in window;
}

export async function scanUsbDevices(): Promise<UsbDevice[]> {
  if (!isTauriRuntime()) {
    return [
      {
        serial: "AF2SVB3828013772",
        model: "HONOR 90 (REA-NX9)",
        product: "REA-NX9",
        status: "device",
        authorized: true,
        forwarded: false,
      },
    ];
  }
  return invoke<UsbDevice[]>("scan_usb_devices");
}

export async function listWifiDevices(): Promise<WifiDevice[]> {
  if (!isTauriRuntime()) {
    return [];
  }
  return invoke<WifiDevice[]>("list_wifi_devices");
}

export async function connectUsbDevice(
  serial: string,
  deviceLabel?: string
): Promise<ConnectionInfo> {
  if (!isTauriRuntime()) {
    return createDemoConnection("usb", deviceLabel || "HONOR 90 (Demo)");
  }
  return invoke<ConnectionInfo>("connect_usb_device", {
    serial,
    deviceLabel: deviceLabel ?? null,
  });
}

export async function connectWifiDevice(
  ip: string,
  port?: number,
  deviceLabel?: string
): Promise<ConnectionInfo> {
  if (!isTauriRuntime()) {
    return createDemoConnection("wifi", deviceLabel || `Android Wi-Fi (${ip})`);
  }
  return invoke<ConnectionInfo>("connect_wifi_device", {
    ip,
    port: port ?? 47470,
    deviceLabel: deviceLabel ?? null,
  });
}

export async function disconnectDevice(): Promise<ConnectionInfo> {
  if (!isTauriRuntime()) {
    return {
      connected: false,
      mode: "none",
      baseUrl: null,
      streamUrl: null,
      deviceLabel: null,
      capabilities: null,
    };
  }
  return invoke<ConnectionInfo>("disconnect_device");
}

export async function setResolution(
  resolution: ResolutionId
): Promise<ResolutionChangeResponse> {
  return invoke<ResolutionChangeResponse>("set_resolution", { resolution });
}

export async function setAspectRatio(
  aspectRatio: AspectRatioId
): Promise<FormatResponse> {
  return invoke<FormatResponse>("set_aspect_ratio", { aspectRatio });
}

export async function rotateVideo90(): Promise<FormatResponse> {
  return invoke<FormatResponse>("rotate_video_90");
}

export async function setCameraZoom(zoom: number): Promise<ZoomResponse> {
  return invoke<ZoomResponse>("set_camera_zoom", { zoom });
}

export async function setPhoneAudio(
  muted?: boolean,
  gain?: number
): Promise<AudioConfigResponse> {
  return invoke<AudioConfigResponse>("set_phone_audio", {
    muted: muted ?? null,
    gain: gain ?? null,
  });
}

export async function switchCameraLens(): Promise<DeviceCapabilities> {
  return invoke<DeviceCapabilities>("switch_camera_lens");
}

export async function toggleTorch(): Promise<boolean> {
  return invoke<boolean>("toggle_torch");
}

export async function getDeviceHealth(): Promise<DeviceHealth> {
  return invoke<DeviceHealth>("get_device_health");
}

export async function setProSimulation(
  enabled: boolean
): Promise<VirtualCamStatus> {
  if (!isTauriRuntime()) {
    return {
      active: false,
      sharedMemoryName: "Local\\StreamCamStudio_VirtualCam_FrameBuf",
      bridgeStreamUrl: "http://127.0.0.1:47475/virtual-cam.mjpeg",
      framesPushed: 0,
      outputWidth: 1920,
      outputHeight: 1080,
      watermarkEnabled: !enabled,
      driverReady: true,
      obsVcamDetected: true,
    };
  }
  return invoke<VirtualCamStatus>("set_pro_simulation", { enabled });
}

export async function toggleVirtualCamera(
  enable: boolean
): Promise<VirtualCamStatus> {
  if (!isTauriRuntime()) {
    return {
      active: enable,
      sharedMemoryName: "Local\\StreamCamStudio_VirtualCam_FrameBuf",
      bridgeStreamUrl: "http://127.0.0.1:47475/virtual-cam.mjpeg",
      framesPushed: enable ? 120 : 0,
      outputWidth: 1920,
      outputHeight: 1080,
      watermarkEnabled: true,
      driverReady: true,
      obsVcamDetected: true,
    };
  }
  return invoke<VirtualCamStatus>("toggle_virtual_camera", { enable });
}

export async function getVirtualCameraStatus(): Promise<VirtualCamStatus> {
  if (!isTauriRuntime()) {
    return {
      active: false,
      sharedMemoryName: "Local\\StreamCamStudio_VirtualCam_FrameBuf",
      bridgeStreamUrl: "http://127.0.0.1:47475/virtual-cam.mjpeg",
      framesPushed: 0,
      outputWidth: 1920,
      outputHeight: 1080,
      watermarkEnabled: true,
      driverReady: true,
      obsVcamDetected: true,
    };
  }
  return invoke<VirtualCamStatus>("get_virtual_camera_status");
}

/**
 * Crea un perfil simulado realista (tipo Honor 90 Lite: 720p y 1080p fluidos,
 * 4K y 8K no soportados) para probar la interfaz desde el navegador antes de
 * compilar con Rust/Flutter.
 */
export function createDemoConnection(
  mode: "usb" | "wifi" | "demo",
  label: string
): ConnectionInfo {
  return {
    connected: true,
    mode,
    baseUrl: null,
    streamUrl: null,
    deviceLabel: label,
    capabilities: {
      deviceModel: "HONOR 90 Lite (Perfil de prueba)",
      manufacturer: "HONOR",
      androidVersion: "15",
      activeLens: "back",
      activeResolution: "1080p",
      activeAspectRatio: "auto",
      manualRotation: 0,
      minZoom: 0.6,
      maxZoom: 8.0,
      zoomRatio: 1.0,
      maxSensorVideoResolution: "1920×1080",
      torchAvailable: true,
      torchEnabled: false,
      resolutions: [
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
          maxFps: 30,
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
            "Este dispositivo admite video continuo hasta 1080p Full HD. Para transmitir en 4K se necesita un sensor compatible y cable USB de alta velocidad (USB 3.0+).",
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
            "El sensor del teléfono no dispone de flujo de video 8K en tiempo real. Se requiere cámara compatible con 8K y cable USB de alta velocidad.",
        },
      ],
    },
  };
}
