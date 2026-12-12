use serde::{Deserialize, Serialize};

pub const STREAM_PORT: u16 = 47470;
pub const LIVE_PROXY_PORT: u16 = 47474;
pub const VIRTUAL_CAM_BRIDGE_PORT: u16 = 47475;

fn default_aspect_ratio() -> String {
    "auto".to_string()
}

fn default_min_zoom() -> f32 {
    1.0
}

fn default_max_zoom() -> f32 {
    8.0
}

fn default_zoom_ratio() -> f32 {
    1.0
}

fn default_connection_mode() -> String {
    "none".to_string()
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum ResolutionId {
    #[serde(rename = "720p")]
    Hd720,
    #[serde(rename = "1080p")]
    Fhd1080,
    #[serde(rename = "4k")]
    Uhd4k,
    #[serde(rename = "8k")]
    Uhd8k,
}

impl ResolutionId {
    pub fn label(&self) -> &'static str {
        match self {
            ResolutionId::Hd720 => "720p HD",
            ResolutionId::Fhd1080 => "1080p Full HD",
            ResolutionId::Uhd4k => "4K",
            ResolutionId::Uhd8k => "8K",
        }
    }

    #[allow(dead_code)]
    pub fn dimensions(&self) -> (u32, u32) {
        match self {
            ResolutionId::Hd720 => (1280, 720),
            ResolutionId::Fhd1080 => (1920, 1080),
            ResolutionId::Uhd4k => (3840, 2160),
            ResolutionId::Uhd8k => (7680, 4320),
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ResolutionCapability {
    pub id: ResolutionId,
    pub label: String,
    pub width: u32,
    pub height: u32,
    pub supported: bool,
    pub max_fps: u32,
    pub requires_high_speed_usb: bool,
    pub unsupported_reason: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DeviceCapabilities {
    pub device_model: String,
    pub manufacturer: String,
    pub android_version: String,
    pub active_lens: String,
    pub active_resolution: ResolutionId,
    #[serde(default = "default_aspect_ratio")]
    pub active_aspect_ratio: String,
    #[serde(default)]
    pub manual_rotation: u32,
    #[serde(default = "default_min_zoom")]
    pub min_zoom: f32,
    #[serde(default = "default_max_zoom")]
    pub max_zoom: f32,
    #[serde(default = "default_zoom_ratio")]
    pub zoom_ratio: f32,
    pub max_sensor_video_resolution: String,
    pub torch_available: bool,
    pub torch_enabled: bool,
    pub resolutions: Vec<ResolutionCapability>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FormatResponse {
    pub active_aspect_ratio: String,
    pub manual_rotation: u32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ZoomResponse {
    pub min_zoom: f32,
    pub max_zoom: f32,
    pub zoom_ratio: f32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AudioConfigResponse {
    pub available: bool,
    pub active: bool,
    pub muted: bool,
    pub gain: f32,
    pub level: f32,
}

fn default_platform() -> String {
    "android".to_string()
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct UsbDevice {
    pub serial: String,
    pub model: String,
    pub product: String,
    #[serde(default = "default_platform")]
    pub platform: String,
    pub status: String,
    pub authorized: bool,
    pub forwarded: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WifiDevice {
    pub id: String,
    pub name: String,
    pub model: String,
    #[serde(default = "default_platform")]
    pub platform: String,
    pub ip: String,
    pub port: u16,
    pub last_seen_ms: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ConnectionInfo {
    pub connected: bool,
    pub mode: String, // "usb" | "wifi" | "none"
    pub base_url: Option<String>,
    pub stream_url: Option<String>,
    pub audio_stream_url: Option<String>,
    pub device_label: Option<String>,
    pub capabilities: Option<DeviceCapabilities>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ResolutionChangeResponse {
    pub applied: bool,
    pub active_resolution: ResolutionId,
    pub stream_interrupted: bool,
    pub notice_title: Option<String>,
    pub notice_message: Option<String>,
    pub requirements: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DeviceHealth {
    pub fps: f32,
    pub bitrate_kbps: u32,
    pub battery_pct: i32,
    pub active_resolution: ResolutionId,
    #[serde(default = "default_aspect_ratio")]
    pub active_aspect_ratio: String,
    #[serde(default)]
    pub manual_rotation: u32,
    #[serde(default)]
    pub output_width: u32,
    #[serde(default)]
    pub output_height: u32,
    #[serde(default = "default_min_zoom")]
    pub min_zoom: f32,
    #[serde(default = "default_max_zoom")]
    pub max_zoom: f32,
    #[serde(default = "default_zoom_ratio")]
    pub zoom_ratio: f32,
    #[serde(default = "default_connection_mode")]
    pub connection_mode: String,
    #[serde(default)]
    pub audio_muted: bool,
    #[serde(default = "default_zoom_ratio")]
    pub audio_gain: f32,
    #[serde(default)]
    pub audio_level: f32,
    #[serde(default)]
    pub audio_available: bool,
    #[serde(default)]
    pub pro_active: bool,
    pub active_lens: String,
    pub latency_ms: u32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VirtualCamStatus {
    pub active: bool,
    pub shared_memory_name: String,
    pub bridge_stream_url: String,
    pub frames_pushed: u64,
    pub output_width: u32,
    pub output_height: u32,
    pub watermark_enabled: bool,
    pub driver_ready: bool,
    pub obs_vcam_detected: bool,
}
