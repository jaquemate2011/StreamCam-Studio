use std::collections::HashMap;
use std::sync::{Arc, Mutex};
use std::time::{SystemTime, UNIX_EPOCH};

use mdns_sd::{ServiceDaemon, ServiceEvent};

use crate::types::{WifiDevice, STREAM_PORT};

pub const MDNS_SERVICE_TYPE: &str = "_streamcam._tcp.local.";

pub struct MdnsBrowser {
    devices: Arc<Mutex<HashMap<String, WifiDevice>>>,
    _daemon: Option<ServiceDaemon>,
}

impl MdnsBrowser {
    pub fn start() -> Self {
        let devices = Arc::new(Mutex::new(HashMap::new()));
        let daemon = match ServiceDaemon::new() {
            Ok(d) => Some(d),
            Err(err) => {
                eprintln!("[mDNS] No se pudo iniciar el daemon mDNS: {}", err);
                None
            }
        };

        if let Some(ref d) = daemon {
            if let Ok(receiver) = d.browse(MDNS_SERVICE_TYPE) {
                let devices_clone = Arc::clone(&devices);
                std::thread::spawn(move || {
                    while let Ok(event) = receiver.recv() {
                        match event {
                            ServiceEvent::ServiceResolved(info) => {
                                let fullname = info.get_fullname().to_string();
                                let ip = info
                                    .get_addresses_v4()
                                    .into_iter()
                                    .next()
                                    .map(|addr| addr.to_string())
                                    .or_else(|| {
                                        info.get_addresses()
                                            .iter()
                                            .next()
                                            .map(|addr| addr.to_string())
                                    });

                                if let Some(ip_str) = ip {
                                    let model = info
                                        .get_property_val_str("model")
                                        .unwrap_or("Android StreamCam")
                                        .to_string();
                                    let friendly = info
                                        .get_property_val_str("name")
                                        .unwrap_or(&model)
                                        .to_string();
                                    let platform = info
                                        .get_property_val_str("platform")
                                        .map(|s| s.to_lowercase())
                                        .unwrap_or_else(|| {
                                            let lower = friendly.to_lowercase();
                                            if lower.contains("iphone") || lower.contains("ipad") {
                                                "ios".to_string()
                                            } else {
                                                "android".to_string()
                                            }
                                        });
                                    let port = if info.get_port() == 0 {
                                        STREAM_PORT
                                    } else {
                                        info.get_port()
                                    };
                                    let now_ms = SystemTime::now()
                                        .duration_since(UNIX_EPOCH)
                                        .map(|d| d.as_millis() as u64)
                                        .unwrap_or(0);

                                    let device = WifiDevice {
                                        id: fullname.clone(),
                                        name: friendly,
                                        model,
                                        platform,
                                        ip: ip_str,
                                        port,
                                        last_seen_ms: now_ms,
                                    };

                                    if let Ok(mut map) = devices_clone.lock() {
                                        map.insert(fullname, device);
                                    }
                                }
                            }
                            ServiceEvent::ServiceRemoved(_, fullname) => {
                                if let Ok(mut map) = devices_clone.lock() {
                                    map.remove(&fullname);
                                }
                            }
                            _ => {}
                        }
                    }
                });
            }
        }

        Self {
            devices,
            _daemon: daemon,
        }
    }

    pub fn list_devices(&self) -> Vec<WifiDevice> {
        let mut list: Vec<WifiDevice> = self
            .devices
            .lock()
            .map(|m| m.values().cloned().collect())
            .unwrap_or_default();
        list.sort_by(|a, b| b.last_seen_ms.cmp(&a.last_seen_ms));
        list
    }
}
