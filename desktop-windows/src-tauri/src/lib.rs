mod adb;
mod mdns_discovery;
mod types;
mod virtual_cam;
mod watermark;

use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::Arc;
use std::time::Duration;

use futures_util::StreamExt;
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpListener;
use tokio::sync::{Mutex, RwLock};

use crate::mdns_discovery::MdnsBrowser;
use crate::types::{
    AudioConfigResponse, ConnectionInfo, DeviceCapabilities, DeviceHealth, FormatResponse,
    ResolutionChangeResponse, ResolutionId, UsbDevice, VirtualCamStatus, WifiDevice, ZoomResponse,
    LIVE_PROXY_PORT, STREAM_PORT,
};
use crate::virtual_cam::VirtualCamController;

pub struct AppState {
    http: reqwest::Client,
    mdns: MdnsBrowser,
    pro_mode: Arc<AtomicBool>,
    virtual_cam: VirtualCamController,
    connection: Mutex<ConnectionInfo>,
    active_usb_serial: Mutex<Option<String>>,
    upstream_base_url: Arc<RwLock<Option<String>>>,
    session_counter: AtomicU64,
}

impl AppState {
    fn new() -> Self {
        let pro_mode = Arc::new(AtomicBool::new(false));
        let http = reqwest::Client::builder()
            .timeout(Duration::from_secs(4))
            .build()
            .expect("No se pudo crear cliente HTTP");
        let upstream_base_url: Arc<RwLock<Option<String>>> = Arc::new(RwLock::new(None));

        // Proxy local loopback en 127.0.0.1:47474 para video (/live.mjpeg) y micrófono (/live.wav)
        // tanto en USB como en Wi-Fi, evitando cualquier bloqueo CSP / Private Network Access.
        tauri::async_runtime::spawn(run_live_stream_proxy(Arc::clone(&upstream_base_url)));

        Self {
            http,
            mdns: MdnsBrowser::start(),
            pro_mode: Arc::clone(&pro_mode),
            virtual_cam: VirtualCamController::new(pro_mode),
            connection: Mutex::new(ConnectionInfo {
                connected: false,
                mode: "none".to_string(),
                base_url: None,
                stream_url: None,
                audio_stream_url: None,
                device_label: None,
                capabilities: None,
            }),
            active_usb_serial: Mutex::new(None),
            upstream_base_url,
            session_counter: AtomicU64::new(0),
        }
    }

    fn next_proxy_urls(&self) -> (String, String) {
        let sid = self.session_counter.fetch_add(1, Ordering::Relaxed) + 1;
        (
            format!("http://127.0.0.1:{}/live.mjpeg?sid={}", LIVE_PROXY_PORT, sid),
            format!("http://127.0.0.1:{}/live.pcm?sid={}", LIVE_PROXY_PORT, sid),
        )
    }
}

async fn run_live_stream_proxy(upstream_base: Arc<RwLock<Option<String>>>) {
    let addr = format!("127.0.0.1:{}", LIVE_PROXY_PORT);
    let listener = match TcpListener::bind(&addr).await {
        Ok(l) => l,
        Err(err) => {
            eprintln!("[Proxy] No se pudo enlazar {}: {}", addr, err);
            return;
        }
    };

    let stream_client = reqwest::Client::builder()
        .connect_timeout(Duration::from_secs(4))
        .build()
        .expect("No se pudo crear cliente de streaming");

    loop {
        if let Ok((mut socket, _)) = listener.accept().await {
            let upstream = Arc::clone(&upstream_base);
            let client = stream_client.clone();
            tauri::async_runtime::spawn(async move {
                let _ = socket.set_nodelay(true);
                let mut req_buf = [0u8; 1024];
                let read_n = tokio::time::timeout(Duration::from_millis(500), socket.read(&mut req_buf))
                    .await
                    .ok()
                    .and_then(|r| r.ok())
                    .unwrap_or(0);

                let req_str = String::from_utf8_lossy(&req_buf[..read_n]);
                let first_line = req_str.lines().next().unwrap_or("");
                let req_path = first_line.split_whitespace().nth(1).unwrap_or("/live.mjpeg");
                let is_pcm = req_path.starts_with("/live.pcm");
                let is_wav = req_path.starts_with("/live.wav") || req_path.starts_with("/live.audio");

                let Some(base) = upstream.read().await.clone() else {
                    let _ = socket
                        .write_all(b"HTTP/1.1 503 Service Unavailable\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
                        .await;
                    return;
                };

                let target_url = if is_pcm {
                    format!("{}/stream.pcm", base)
                } else if is_wav {
                    format!("{}/stream.wav", base)
                } else {
                    format!("{}/stream.mjpeg", base)
                };

                let resp = match client.get(&target_url).send().await {
                    Ok(r) => r,
                    Err(_) => {
                        let _ = socket
                            .write_all(b"HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
                            .await;
                        return;
                    }
                };

                let default_ct = if is_pcm {
                    "application/octet-stream"
                } else if is_wav {
                    "audio/wav"
                } else {
                    "multipart/x-mixed-replace; boundary=streamcamframe"
                };

                let content_type = resp
                    .headers()
                    .get(reqwest::header::CONTENT_TYPE)
                    .and_then(|v| v.to_str().ok())
                    .unwrap_or(default_ct);

                let header = format!(
                    "HTTP/1.1 200 OK\r\nContent-Type: {}\r\nCache-Control: no-cache, no-store, must-revalidate\r\nAccess-Control-Allow-Origin: *\r\nConnection: close\r\n\r\n",
                    content_type
                );
                if socket.write_all(header.as_bytes()).await.is_err() {
                    return;
                }

                let mut byte_stream = resp.bytes_stream();
                while let Some(chunk_res) = byte_stream.next().await {
                    match chunk_res {
                        Ok(chunk) => {
                            if socket.write_all(&chunk).await.is_err() {
                                break;
                            }
                        }
                        Err(_) => break,
                    }
                }
            });
        }
    }
}

#[tauri::command]
fn scan_usb_devices() -> Result<Vec<UsbDevice>, String> {
    adb::list_usb_devices()
}

#[tauri::command]
fn list_wifi_devices(state: tauri::State<'_, AppState>) -> Vec<WifiDevice> {
    state.mdns.list_devices()
}

#[tauri::command]
async fn connect_usb_device(
    serial: String,
    device_label: Option<String>,
    state: tauri::State<'_, AppState>,
) -> Result<ConnectionInfo, String> {
    let port = adb::setup_usb_forward(&serial)?;
    let base_url = format!("http://127.0.0.1:{}", port);

    let caps: DeviceCapabilities = state
        .http
        .get(format!("{}/api/capabilities", base_url))
        .send()
        .await
        .map_err(|e| {
            format!(
                "Túnel ADB configurado en puerto {}, pero la app móvil StreamCam Studio no respondió todavía. Ábrela en tu teléfono y vuelve a intentar. ({})",
                port, e
            )
        })?
        .json()
        .await
        .map_err(|e| format!("Respuesta inválida al consultar capacidades del sensor: {}", e))?;

    let label = device_label.unwrap_or_else(|| format!("{} {}", caps.manufacturer, caps.device_model));
    *state.upstream_base_url.write().await = Some(base_url.clone());
    let (proxy_video_url, proxy_audio_url) = state.next_proxy_urls();

    let info = ConnectionInfo {
        connected: true,
        mode: "usb".to_string(),
        base_url: Some(base_url),
        stream_url: Some(proxy_video_url),
        audio_stream_url: Some(proxy_audio_url),
        device_label: Some(label),
        capabilities: Some(caps),
    };

    *state.active_usb_serial.lock().await = Some(serial);
    *state.connection.lock().await = info.clone();
    Ok(info)
}

#[tauri::command]
async fn connect_wifi_device(
    ip: String,
    port: Option<u16>,
    device_label: Option<String>,
    state: tauri::State<'_, AppState>,
) -> Result<ConnectionInfo, String> {
    let target_port = port.unwrap_or(STREAM_PORT);
    let base_url = format!("http://{}:{}", ip.trim(), target_port);

    let caps: DeviceCapabilities = state
        .http
        .get(format!("{}/api/capabilities", base_url))
        .send()
        .await
        .map_err(|e| {
            format!(
                "No se pudo conectar por Wi-Fi a {}:{}. Verifica que ambos estén en la misma red y la app móvil esté abierta. ({})",
                ip, target_port, e
            )
        })?
        .json()
        .await
        .map_err(|e| format!("Error leyendo capacidades del dispositivo: {}", e))?;

    let label = device_label.unwrap_or_else(|| format!("{} {}", caps.manufacturer, caps.device_model));
    *state.upstream_base_url.write().await = Some(base_url.clone());
    let (proxy_video_url, proxy_audio_url) = state.next_proxy_urls();

    let info = ConnectionInfo {
        connected: true,
        mode: "wifi".to_string(),
        base_url: Some(base_url),
        stream_url: Some(proxy_video_url),
        audio_stream_url: Some(proxy_audio_url),
        device_label: Some(label),
        capabilities: Some(caps),
    };

    *state.connection.lock().await = info.clone();
    Ok(info)
}

#[tauri::command]
async fn disconnect_device(state: tauri::State<'_, AppState>) -> Result<ConnectionInfo, String> {
    state.virtual_cam.stop().await;
    *state.upstream_base_url.write().await = None;
    if let Some(serial) = state.active_usb_serial.lock().await.take() {
        adb::remove_usb_forward(Some(&serial));
    }

    let empty = ConnectionInfo {
        connected: false,
        mode: "none".to_string(),
        base_url: None,
        stream_url: None,
        audio_stream_url: None,
        device_label: None,
        capabilities: None,
    };
    *state.connection.lock().await = empty.clone();
    Ok(empty)
}

#[tauri::command]
async fn set_resolution(
    resolution: ResolutionId,
    state: tauri::State<'_, AppState>,
) -> Result<ResolutionChangeResponse, String> {
    let conn = state.connection.lock().await.clone();
    let base_url = conn
        .base_url
        .ok_or_else(|| "No hay ningún teléfono conectado.".to_string())?;

    if let Some(ref caps) = conn.capabilities {
        if let Some(target_cap) = caps.resolutions.iter().find(|r| r.id == resolution) {
            if !target_cap.supported {
                let tier_label = resolution.label();
                let mut requirements = vec![
                    format!("Sensor de cámara compatible con video {} en tiempo real", tier_label),
                    "Cable USB de alta velocidad (USB 3.0 / 5 Gbps o superior) para evitar cuellos de botella".to_string(),
                ];
                if resolution == ResolutionId::Uhd8k {
                    requirements.push(
                        "Procesador móvil con codificador hardware 8K activo en CameraX".to_string(),
                    );
                }

                return Ok(ResolutionChangeResponse {
                    applied: false,
                    active_resolution: caps.active_resolution.clone(),
                    stream_interrupted: false,
                    notice_title: Some(format!("{} no está disponible en este teléfono", tier_label)),
                    notice_message: Some(target_cap.unsupported_reason.clone().unwrap_or_else(|| {
                        format!(
                            "Tu {} reporta una resolución máxima de video de {}. Tu transmisión actual continúa sin interrupciones.",
                            caps.device_model, caps.max_sensor_video_resolution
                        )
                    })),
                    requirements,
                });
            }
        }
    }

    let resp = state
        .http
        .post(format!("{}/api/resolution", base_url))
        .json(&serde_json::json!({ "resolution": resolution }))
        .send()
        .await
        .map_err(|e| format!("Error enviando cambio de resolución: {}", e))?;

    let result: ResolutionChangeResponse = resp
        .json()
        .await
        .map_err(|e| format!("Respuesta inesperada del teléfono: {}", e))?;

    if result.applied {
        let mut guard = state.connection.lock().await;
        if let Some(ref mut caps) = guard.capabilities {
            caps.active_resolution = result.active_resolution.clone();
        }
    }

    Ok(result)
}

#[tauri::command]
async fn set_aspect_ratio(
    aspect_ratio: String,
    state: tauri::State<'_, AppState>,
) -> Result<FormatResponse, String> {
    let base_url = state
        .connection
        .lock()
        .await
        .base_url
        .clone()
        .ok_or_else(|| "No hay ningún teléfono conectado.".to_string())?;

    let resp: FormatResponse = state
        .http
        .post(format!("{}/api/format", base_url))
        .json(&serde_json::json!({ "aspectRatio": aspect_ratio }))
        .send()
        .await
        .map_err(|e| format!("Error cambiando formato de salida: {}", e))?
        .json()
        .await
        .map_err(|e| format!("Respuesta inválida al cambiar formato: {}", e))?;

    if let Some(ref mut caps) = state.connection.lock().await.capabilities {
        caps.active_aspect_ratio = resp.active_aspect_ratio.clone();
        caps.manual_rotation = resp.manual_rotation;
    }

    Ok(resp)
}

#[tauri::command]
async fn rotate_video_90(state: tauri::State<'_, AppState>) -> Result<FormatResponse, String> {
    let base_url = state
        .connection
        .lock()
        .await
        .base_url
        .clone()
        .ok_or_else(|| "No hay ningún teléfono conectado.".to_string())?;

    let resp: FormatResponse = state
        .http
        .post(format!("{}/api/rotate", base_url))
        .json(&serde_json::json!({ "step": 90 }))
        .send()
        .await
        .map_err(|e| format!("Error rotando video 90°: {}", e))?
        .json()
        .await
        .map_err(|e| format!("Respuesta inválida al rotar: {}", e))?;

    if let Some(ref mut caps) = state.connection.lock().await.capabilities {
        caps.active_aspect_ratio = resp.active_aspect_ratio.clone();
        caps.manual_rotation = resp.manual_rotation;
    }

    Ok(resp)
}

#[tauri::command]
async fn set_camera_zoom(
    zoom: f32,
    state: tauri::State<'_, AppState>,
) -> Result<ZoomResponse, String> {
    let base_url = state
        .connection
        .lock()
        .await
        .base_url
        .clone()
        .ok_or_else(|| "No hay ningún teléfono conectado.".to_string())?;

    let resp: ZoomResponse = state
        .http
        .post(format!("{}/api/camera/zoom", base_url))
        .json(&serde_json::json!({ "zoom": zoom }))
        .send()
        .await
        .map_err(|e| format!("Error ajustando zoom: {}", e))?
        .json()
        .await
        .map_err(|e| format!("Respuesta inválida al ajustar zoom: {}", e))?;

    if let Some(ref mut caps) = state.connection.lock().await.capabilities {
        caps.min_zoom = resp.min_zoom;
        caps.max_zoom = resp.max_zoom;
        caps.zoom_ratio = resp.zoom_ratio;
    }

    Ok(resp)
}

#[tauri::command]
async fn set_phone_audio(
    muted: Option<bool>,
    gain: Option<f32>,
    state: tauri::State<'_, AppState>,
) -> Result<AudioConfigResponse, String> {
    let base_url = state
        .connection
        .lock()
        .await
        .base_url
        .clone()
        .ok_or_else(|| "No hay ningún teléfono conectado.".to_string())?;

    let mut payload = serde_json::Map::new();
    if let Some(m) = muted {
        payload.insert("muted".to_string(), serde_json::json!(m));
    }
    if let Some(g) = gain {
        payload.insert("gain".to_string(), serde_json::json!(g));
    }

    let resp: AudioConfigResponse = state
        .http
        .post(format!("{}/api/audio/config", base_url))
        .json(&serde_json::Value::Object(payload))
        .send()
        .await
        .map_err(|e| format!("Error configurando micrófono del teléfono: {}", e))?
        .json()
        .await
        .map_err(|e| format!("Respuesta inválida del micrófono: {}", e))?;

    Ok(resp)
}

#[tauri::command]
async fn switch_camera_lens(state: tauri::State<'_, AppState>) -> Result<DeviceCapabilities, String> {
    let base_url = state
        .connection
        .lock()
        .await
        .base_url
        .clone()
        .ok_or_else(|| "No hay ningún teléfono conectado.".to_string())?;

    let caps: DeviceCapabilities = state
        .http
        .post(format!("{}/api/camera/switch", base_url))
        .send()
        .await
        .map_err(|e| format!("Error cambiando lente: {}", e))?
        .json()
        .await
        .map_err(|e| format!("Error leyendo nuevas capacidades: {}", e))?;

    if let Some(ref mut c) = state.connection.lock().await.capabilities {
        *c = caps.clone();
    }

    Ok(caps)
}

#[tauri::command]
async fn toggle_torch(state: tauri::State<'_, AppState>) -> Result<bool, String> {
    let base_url = state
        .connection
        .lock()
        .await
        .base_url
        .clone()
        .ok_or_else(|| "No hay ningún teléfono conectado.".to_string())?;

    let val: serde_json::Value = state
        .http
        .post(format!("{}/api/camera/torch", base_url))
        .send()
        .await
        .map_err(|e| format!("Error alternando linterna: {}", e))?
        .json()
        .await
        .map_err(|e| format!("Error leyendo estado de linterna: {}", e))?;

    let enabled = val
        .get("torchEnabled")
        .and_then(|v| v.as_bool())
        .unwrap_or(false);

    if let Some(ref mut caps) = state.connection.lock().await.capabilities {
        caps.torch_enabled = enabled;
    }

    Ok(enabled)
}

#[tauri::command]
async fn get_device_health(state: tauri::State<'_, AppState>) -> Result<DeviceHealth, String> {
    let base_url = state
        .connection
        .lock()
        .await
        .base_url
        .clone()
        .ok_or_else(|| "Sin conexión activa".to_string())?;

    let started = std::time::Instant::now();
    let mut health: DeviceHealth = state
        .http
        .get(format!("{}/api/health", base_url))
        .send()
        .await
        .map_err(|e| format!("Sin telemetría: {}", e))?
        .json()
        .await
        .map_err(|e| format!("Telemetría inválida: {}", e))?;

    health.latency_ms = started.elapsed().as_millis() as u32;
    Ok(health)
}

#[tauri::command]
fn set_pro_simulation(enabled: bool, state: tauri::State<'_, AppState>) -> VirtualCamStatus {
    state.pro_mode.store(enabled, Ordering::SeqCst);
    state.virtual_cam.status()
}

#[tauri::command]
async fn toggle_virtual_camera(
    enable: bool,
    state: tauri::State<'_, AppState>,
) -> Result<VirtualCamStatus, String> {
    if enable {
        let base_url = state
            .upstream_base_url
            .read()
            .await
            .clone()
            .ok_or_else(|| "Conecta tu teléfono antes de activar la Cámara Virtual.".to_string())?;
        state
            .virtual_cam
            .start(format!("{}/stream.mjpeg", base_url))
            .await
    } else {
        state.virtual_cam.stop().await;
        Ok(state.virtual_cam.status())
    }
}

#[tauri::command]
fn get_virtual_camera_status(state: tauri::State<'_, AppState>) -> VirtualCamStatus {
    state.virtual_cam.status()
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .manage(AppState::new())
        .invoke_handler(tauri::generate_handler![
            scan_usb_devices,
            list_wifi_devices,
            connect_usb_device,
            connect_wifi_device,
            disconnect_device,
            set_resolution,
            set_aspect_ratio,
            rotate_video_90,
            set_camera_zoom,
            set_phone_audio,
            switch_camera_lens,
            toggle_torch,
            get_device_health,
            set_pro_simulation,
            toggle_virtual_camera,
            get_virtual_camera_status,
        ])
        .run(tauri::generate_context!())
        .expect("Error iniciando StreamCam Studio");
}
