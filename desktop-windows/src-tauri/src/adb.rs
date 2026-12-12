use std::env;
use std::path::PathBuf;
use std::process::Command;

use crate::types::{UsbDevice, STREAM_PORT};

#[cfg(target_os = "windows")]
use std::os::windows::process::CommandExt;

#[cfg(target_os = "windows")]
const CREATE_NO_WINDOW: u32 = 0x08000000;

/// Busca adb.exe en PATH y en las rutas habituales del SDK de Android en Windows.
pub fn locate_adb() -> Option<PathBuf> {
    if let Ok(path_var) = env::var("PATH") {
        let exe_name = if cfg!(target_os = "windows") {
            "adb.exe"
        } else {
            "adb"
        };
        for dir in env::split_paths(&path_var) {
            let candidate = dir.join(exe_name);
            if candidate.is_file() {
                return Some(candidate);
            }
        }
    }

    let mut fallbacks: Vec<PathBuf> = Vec::new();
    if let Ok(local_app_data) = env::var("LOCALAPPDATA") {
        fallbacks.push(
            PathBuf::from(local_app_data)
                .join("Android")
                .join("Sdk")
                .join("platform-tools")
                .join("adb.exe"),
        );
    }
    if let Ok(android_home) = env::var("ANDROID_HOME") {
        fallbacks.push(
            PathBuf::from(android_home)
                .join("platform-tools")
                .join("adb.exe"),
        );
    }
    if let Ok(android_sdk) = env::var("ANDROID_SDK_ROOT") {
        fallbacks.push(
            PathBuf::from(android_sdk)
                .join("platform-tools")
                .join("adb.exe"),
        );
    }

    fallbacks.into_iter().find(|p| p.is_file())
}

fn run_adb(args: &[&str]) -> Result<String, String> {
    let adb_path = locate_adb().ok_or_else(|| {
        "No se encontró ADB. Instala Android Platform Tools o agrega platform-tools al PATH."
            .to_string()
    })?;

    let mut cmd = Command::new(&adb_path);
    cmd.args(args);
    #[cfg(target_os = "windows")]
    {
        cmd.creation_flags(CREATE_NO_WINDOW);
    }

    let output = cmd
        .output()
        .map_err(|e| format!("Error ejecutando ADB ({}): {}", adb_path.display(), e))?;

    let stdout = String::from_utf8_lossy(&output.stdout).to_string();
    let stderr = String::from_utf8_lossy(&output.stderr).to_string();

    if !output.status.success() {
        // Si hubo conflicto temporal de versión de servidor ADB o el daemon acaba de reiniciar,
        // esperamos brevemente la re-enumeración USB y reintentamos.
        if stderr.contains("doesn't match this client")
            || stderr.contains("cannot connect to daemon")
            || stderr.contains("daemon started successfully")
        {
            std::thread::sleep(std::time::Duration::from_millis(1200));
            let mut retry_cmd = Command::new(&adb_path);
            retry_cmd.args(args);
            #[cfg(target_os = "windows")]
            {
                retry_cmd.creation_flags(CREATE_NO_WINDOW);
            }
            if let Ok(retry_out) = retry_cmd.output() {
                if retry_out.status.success() {
                    return Ok(String::from_utf8_lossy(&retry_out.stdout).to_string());
                }
            }
        }
        return Err(format!(
            "ADB retornó error: {}",
            if stderr.trim().is_empty() {
                stdout.trim()
            } else {
                stderr.trim()
            }
        ));
    }

    Ok(stdout)
}

pub fn list_usb_devices() -> Result<Vec<UsbDevice>, String> {
    let output = run_adb(&["devices", "-l"])?;
    let forwarded_serials = list_forwarded_serials().unwrap_or_default();

    let mut devices = Vec::new();
    for line in output.lines() {
        let trimmed = line.trim();
        if trimmed.is_empty()
            || trimmed.starts_with("List of devices")
            || trimmed.starts_with('*')
            || trimmed.starts_with("adb server")
        {
            continue;
        }

        let parts: Vec<&str> = trimmed.split_whitespace().collect();
        if parts.len() < 2 {
            continue;
        }

        let serial = parts[0].to_string();
        let status = parts[1].to_string();
        let authorized = status == "device";

        let mut model = String::new();
        let mut product = String::new();
        for token in &parts[2..] {
            if let Some(val) = token.strip_prefix("model:") {
                model = val.replace('_', " ");
            } else if let Some(val) = token.strip_prefix("product:") {
                product = val.to_string();
            }
        }

        if model.is_empty() {
            model = if authorized {
                "Dispositivo Android".to_string()
            } else if status == "unauthorized" {
                "Pendiente de autorizar en teléfono".to_string()
            } else {
                format!("Android ({})", status)
            };
        }

        let forwarded = forwarded_serials.contains(&serial);

        devices.push(UsbDevice {
            serial,
            model,
            product,
            platform: "android".to_string(),
            status,
            authorized,
            forwarded,
        });
    }

    Ok(devices)
}

fn list_forwarded_serials() -> Result<Vec<String>, String> {
    let output = run_adb(&["forward", "--list"])?;
    let expected = format!("tcp:{}", STREAM_PORT);
    let mut serials = Vec::new();

    for line in output.lines() {
        let parts: Vec<&str> = line.split_whitespace().collect();
        if parts.len() >= 3 && parts[1] == expected && parts[2] == expected {
            serials.push(parts[0].to_string());
        }
    }
    Ok(serials)
}

/// Configura túnel gratuito USB de baja latencia mediante `adb forward`.
pub fn setup_usb_forward(serial: &str) -> Result<u16, String> {
    let tcp_spec = format!("tcp:{}", STREAM_PORT);
    let _ = run_adb(&["-s", serial, "forward", "--remove", &tcp_spec]);
    run_adb(&["-s", serial, "forward", &tcp_spec, &tcp_spec])?;
    Ok(STREAM_PORT)
}

pub fn remove_usb_forward(serial: Option<&str>) {
    let tcp_spec = format!("tcp:{}", STREAM_PORT);
    match serial {
        Some(s) => {
            let _ = run_adb(&["-s", s, "forward", "--remove", &tcp_spec]);
        }
        None => {
            let _ = run_adb(&["forward", "--remove", &tcp_spec]);
        }
    }
}
