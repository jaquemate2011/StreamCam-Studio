use std::io::Cursor;
use std::path::Path;
use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, Ordering};
use std::sync::Arc;
use std::time::{SystemTime, UNIX_EPOCH};

use futures_util::StreamExt;
use image::ImageFormat;
use tokio::io::AsyncWriteExt;
use tokio::net::TcpListener;
use tokio::sync::broadcast;
use tauri::async_runtime::JoinHandle;

use crate::types::{VirtualCamStatus, VIRTUAL_CAM_BRIDGE_PORT};
use crate::watermark::apply_subtle_watermark;

pub const SHARED_MEM_NAME: &str = "Local\\StreamCamStudio_VirtualCam_FrameBuf";
const SHARED_MEM_HEADER_SIZE: usize = 64;
const MAX_FRAME_WIDTH: usize = 3840;
const MAX_FRAME_HEIGHT: usize = 2160;
const SHARED_MEM_TOTAL_SIZE: usize = SHARED_MEM_HEADER_SIZE + (MAX_FRAME_WIDTH * MAX_FRAME_HEIGHT * 4);
const MAGIC_SCAM: u32 = 0x5343_414D; // 'SCAM'

#[repr(C)]
struct SharedFrameHeader {
    magic: u32,
    version: u32,
    frame_seq: u64,
    width: u32,
    height: u32,
    pixel_format: u32, // 1 = RGBA8888
    watermark_active: u32,
    timestamp_us: u64,
    payload_bytes: u32,
    _reserved: [u32; 6],
}

#[cfg(target_os = "windows")]
struct WindowsSharedFrameBuffer {
    handle: windows_sys::Win32::Foundation::HANDLE,
    ptr: *mut u8,
}

#[cfg(target_os = "windows")]
unsafe impl Send for WindowsSharedFrameBuffer {}
#[cfg(target_os = "windows")]
unsafe impl Sync for WindowsSharedFrameBuffer {}

#[cfg(target_os = "windows")]
impl WindowsSharedFrameBuffer {
    fn open_or_create() -> Option<Self> {
        use windows_sys::Win32::Foundation::INVALID_HANDLE_VALUE;
        use windows_sys::Win32::System::Memory::{
            CreateFileMappingW, MapViewOfFile, FILE_MAP_ALL_ACCESS, PAGE_READWRITE,
        };

        let wide_name: Vec<u16> = SHARED_MEM_NAME
            .encode_utf16()
            .chain(std::iter::once(0))
            .collect();

        let size_high = ((SHARED_MEM_TOTAL_SIZE as u64) >> 32) as u32;
        let size_low = (SHARED_MEM_TOTAL_SIZE as u64 & 0xFFFF_FFFF) as u32;

        unsafe {
            let handle = CreateFileMappingW(
                INVALID_HANDLE_VALUE,
                std::ptr::null(),
                PAGE_READWRITE,
                size_high,
                size_low,
                wide_name.as_ptr(),
            );
            if handle.is_null() {
                return None;
            }
            let view = MapViewOfFile(handle, FILE_MAP_ALL_ACCESS, 0, 0, SHARED_MEM_TOTAL_SIZE);
            if view.Value.is_null() {
                windows_sys::Win32::Foundation::CloseHandle(handle);
                return None;
            }
            Some(Self {
                handle,
                ptr: view.Value as *mut u8,
            })
        }
    }

    fn write_frame(&self, seq: u64, width: u32, height: u32, watermark_active: bool, rgba: &[u8]) {
        let max_payload = SHARED_MEM_TOTAL_SIZE - SHARED_MEM_HEADER_SIZE;
        if rgba.len() > max_payload {
            return;
        }
        let ts_us = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_micros() as u64)
            .unwrap_or(0);

        let header = SharedFrameHeader {
            magic: MAGIC_SCAM,
            version: 1,
            frame_seq: seq,
            width,
            height,
            pixel_format: 1,
            watermark_active: if watermark_active { 1 } else { 0 },
            timestamp_us: ts_us,
            payload_bytes: rgba.len() as u32,
            _reserved: [0; 6],
        };

        unsafe {
            std::ptr::copy_nonoverlapping(
                rgba.as_ptr(),
                self.ptr.add(SHARED_MEM_HEADER_SIZE),
                rgba.len(),
            );
            std::ptr::write_volatile(self.ptr as *mut SharedFrameHeader, header);
        }
    }
}

#[cfg(target_os = "windows")]
impl Drop for WindowsSharedFrameBuffer {
    fn drop(&mut self) {
        use windows_sys::Win32::Foundation::CloseHandle;
        use windows_sys::Win32::System::Memory::{UnmapViewOfFile, MEMORY_MAPPED_VIEW_ADDRESS};
        unsafe {
            let _ = UnmapViewOfFile(MEMORY_MAPPED_VIEW_ADDRESS {
                Value: self.ptr as *mut std::ffi::c_void,
            });
            let _ = CloseHandle(self.handle);
        }
    }
}

pub struct VirtualCamController {
    active: Arc<AtomicBool>,
    pro_mode: Arc<AtomicBool>,
    frames_pushed: Arc<AtomicU64>,
    width: Arc<AtomicU32>,
    height: Arc<AtomicU32>,
    driver_ready: Arc<AtomicBool>,
    worker: tokio::sync::Mutex<Option<JoinHandle<()>>>,
    frame_tx: broadcast::Sender<Vec<u8>>,
}

impl VirtualCamController {
    pub fn new(pro_mode: Arc<AtomicBool>) -> Self {
        let (frame_tx, _) = broadcast::channel::<Vec<u8>>(8);
        let controller = Self {
            active: Arc::new(AtomicBool::new(false)),
            pro_mode,
            frames_pushed: Arc::new(AtomicU64::new(0)),
            width: Arc::new(AtomicU32::new(1280)),
            height: Arc::new(AtomicU32::new(720)),
            driver_ready: Arc::new(AtomicBool::new(false)),
            worker: tokio::sync::Mutex::new(None),
            frame_tx: frame_tx.clone(),
        };

        // Inicia servidor local de salida MJPEG procesada (con marca de agua aplicada en modo gratuito)
        // para uso inmediato en OBS Studio / fuentes de navegador / FFmpeg / Zoom.
        tauri::async_runtime::spawn(run_virtual_cam_bridge_server(frame_tx));

        controller
    }

    pub async fn start(&self, source_stream_url: String) -> Result<VirtualCamStatus, String> {
        self.stop().await;

        self.active.store(true, Ordering::SeqCst);
        self.frames_pushed.store(0, Ordering::SeqCst);

        let active = Arc::clone(&self.active);
        let pro_mode = Arc::clone(&self.pro_mode);
        let frames_pushed = Arc::clone(&self.frames_pushed);
        let width_atom = Arc::clone(&self.width);
        let height_atom = Arc::clone(&self.height);
        let driver_ready = Arc::clone(&self.driver_ready);
        let frame_tx = self.frame_tx.clone();

        let handle = tauri::async_runtime::spawn(async move {
            #[cfg(target_os = "windows")]
            let shm = WindowsSharedFrameBuffer::open_or_create();
            #[cfg(target_os = "windows")]
            driver_ready.store(shm.is_some(), Ordering::SeqCst);

            #[cfg(not(target_os = "windows"))]
            driver_ready.store(false, Ordering::SeqCst);

            let client = reqwest::Client::new();
            let mut buffer: Vec<u8> = Vec::with_capacity(256 * 1024);

            while active.load(Ordering::SeqCst) {
                let resp = match client.get(&source_stream_url).send().await {
                    Ok(r) => r,
                    Err(_) => {
                        tokio::time::sleep(std::time::Duration::from_millis(600)).await;
                        continue;
                    }
                };

                let mut byte_stream = resp.bytes_stream();
                while active.load(Ordering::SeqCst) {
                    match byte_stream.next().await {
                        Some(Ok(chunk)) => {
                            buffer.extend_from_slice(&chunk);

                            // Mantiene solo el frame JPEG más reciente si se acumulan varios para cero lag a 30-60 FPS
                            let mut latest_jpeg: Option<Vec<u8>> = None;
                            while let Some(jpeg_bytes) = extract_next_jpeg(&mut buffer) {
                                latest_jpeg = Some(jpeg_bytes);
                            }

                            if let Some(jpeg_bytes) = latest_jpeg {
                                let is_pro = pro_mode.load(Ordering::Relaxed);
                                if let Ok(dyn_img) = image::load_from_memory(&jpeg_bytes) {
                                    let mut rgba = dyn_img.to_rgba8();
                                    let (w, h) = rgba.dimensions();
                                    width_atom.store(w, Ordering::Relaxed);
                                    height_atom.store(h, Ordering::Relaxed);

                                    if !is_pro {
                                        apply_subtle_watermark(&mut rgba);
                                    }

                                    let seq = frames_pushed.fetch_add(1, Ordering::Relaxed) + 1;

                                    #[cfg(target_os = "windows")]
                                    if let Some(ref shared) = shm {
                                        shared.write_frame(seq, w, h, !is_pro, rgba.as_raw());
                                    }

                                    // Publicar también en el puente MJPEG local si hay clientes suscritos
                                    if frame_tx.receiver_count() > 0 {
                                        let out_jpeg = if is_pro {
                                            jpeg_bytes
                                        } else {
                                            let mut encoded = Cursor::new(Vec::with_capacity(jpeg_bytes.len()));
                                            if image::DynamicImage::ImageRgba8(rgba)
                                                .to_rgb8()
                                                .write_to(&mut encoded, ImageFormat::Jpeg)
                                                .is_ok()
                                            {
                                                encoded.into_inner()
                                            } else {
                                                jpeg_bytes
                                            }
                                        };
                                        let _ = frame_tx.send(out_jpeg);
                                    }
                                }
                            }

                            if buffer.len() > 8 * 1024 * 1024 {
                                buffer.clear();
                            }
                        }
                        _ => break,
                    }
                }
                tokio::time::sleep(std::time::Duration::from_millis(300)).await;
            }
        });

        *self.worker.lock().await = Some(handle);
        Ok(self.status())
    }

    pub async fn stop(&self) {
        self.active.store(false, Ordering::SeqCst);
        if let Some(handle) = self.worker.lock().await.take() {
            handle.abort();
        }
    }

    pub fn status(&self) -> VirtualCamStatus {
        let obs_detected = Path::new("C:\\Program Files\\obs-studio").exists();
        VirtualCamStatus {
            active: self.active.load(Ordering::Relaxed),
            shared_memory_name: SHARED_MEM_NAME.to_string(),
            bridge_stream_url: format!(
                "http://127.0.0.1:{}/virtual-cam.mjpeg",
                VIRTUAL_CAM_BRIDGE_PORT
            ),
            frames_pushed: self.frames_pushed.load(Ordering::Relaxed),
            output_width: self.width.load(Ordering::Relaxed),
            output_height: self.height.load(Ordering::Relaxed),
            watermark_enabled: !self.pro_mode.load(Ordering::Relaxed),
            driver_ready: self.driver_ready.load(Ordering::Relaxed),
            obs_vcam_detected: obs_detected,
        }
    }
}

/// Extrae el siguiente frame JPEG completo (`0xFF 0xD8` .. `0xFF 0xD9`) desde un stream MJPEG.
fn extract_next_jpeg(buf: &mut Vec<u8>) -> Option<Vec<u8>> {
    let start = buf.windows(2).position(|w| w == [0xFF, 0xD8])?;
    if start > 0 {
        buf.drain(..start);
    }
    let end_rel = buf[2..].windows(2).position(|w| w == [0xFF, 0xD9])?;
    let end_idx = 2 + end_rel + 2;
    let frame = buf[..end_idx].to_vec();
    buf.drain(..end_idx);
    Some(frame)
}

async fn run_virtual_cam_bridge_server(tx: broadcast::Sender<Vec<u8>>) {
    let addr = format!("127.0.0.1:{}", VIRTUAL_CAM_BRIDGE_PORT);
    let listener = match TcpListener::bind(&addr).await {
        Ok(l) => l,
        Err(_) => return,
    };

    loop {
        if let Ok((mut socket, _)) = listener.accept().await {
            let mut rx = tx.subscribe();
            tauri::async_runtime::spawn(async move {
                let header = concat!(
                    "HTTP/1.1 200 OK\r\n",
                    "Content-Type: multipart/x-mixed-replace; boundary=streamcamvcam\r\n",
                    "Cache-Control: no-cache, no-store, must-revalidate\r\n",
                    "Connection: close\r\n\r\n"
                );
                if socket.write_all(header.as_bytes()).await.is_err() {
                    return;
                }

                while let Ok(frame) = rx.recv().await {
                    let part_header = format!(
                        "--streamcamvcam\r\nContent-Type: image/jpeg\r\nContent-Length: {}\r\n\r\n",
                        frame.len()
                    );
                    if socket.write_all(part_header.as_bytes()).await.is_err() {
                        break;
                    }
                    if socket.write_all(&frame).await.is_err() {
                        break;
                    }
                    if socket.write_all(b"\r\n").await.is_err() {
                        break;
                    }
                }
            });
        }
    }
}
