# StreamCam Studio

Aplicación multiplataforma de cámara web profesional con interfaz oscura, moderna y amigable. Convierte tu teléfono Android en una cámara web de baja latencia para Windows por **USB gratuito (ADB forward automático)** o **Wi-Fi (autodetección mDNS)**.

## Estructura del proyecto

- [`desktop-windows/`](desktop-windows/) — Aplicación de escritorio para Windows construida con **Tauri v2 + Rust + React + TypeScript**.
  - Detección automática de dispositivos Android por USB (`adb forward` automático).
  - Autodetección por red local Wi-Fi mediante **mDNS** (`_streamcam._tcp.local.`).
  - Selector de resoluciones siempre visible: **720p HD**, **1080p Full HD**, **4K** y **8K**, validado contra las capacidades reales del sensor del teléfono.
  - Aviso amigable sin interrupción de video cuando el dispositivo no soporta 4K u 8K.
  - Plan Gratuito con todas las funciones desbloqueadas (publicidad discreta y marca de agua) + Plan **Pro (USD 25/año, `streamcam_pro_yearly`)** 100 % sin publicidad y sin marca de agua.
  - Pipeline de **Cámara Virtual para Windows** (memoria compartida para driver DirectShow/MediaFoundation + puente MJPEG local listo para OBS/Zoom/Teams).
- [`mobile-app/`](mobile-app/) — Aplicación móvil Android construida con **Flutter + CameraX (Kotlin)**.
  - Consulta real del sensor mediante `Camera2CameraInfo` y `StreamConfigurationMap`.
  - Streaming en tiempo real con CameraX (`Preview` + `ImageAnalysis`) sobre servidor embebido en puerto `47470`.
  - Publicación automática en red local vía Android **NSD / mDNS** (`_streamcam._tcp.`).
  - Controles en pantalla con los mismos botones de resolución (720p, 1080p, 4K, 8K), cambio de lente, linterna, marca de agua y simulación Pro.

## Protocolo de comunicación (puerto `47470`)

| Endpoint | Método | Descripción |
|---|---|---|
| `/api/capabilities` | `GET` | Devuelve modelo, lente activa y matriz real de resoluciones soportadas (`720p`, `1080p`, `4k`, `8k`). |
| `/api/resolution` | `POST` | Cambia resolución activa sin interrumpir el video si se solicita una no soportada (`409` con explicación amigable). |
| `/api/camera/switch` | `POST` | Alterna entre cámara trasera y frontal y recalcula las capacidades del sensor. |
| `/api/camera/torch` | `POST` | Enciende o apaga el flash/linterna. |
| `/api/health` | `GET` | Telemetría en vivo (FPS, batería, resolución activa, lente). |
| `/stream.mjpeg` | `GET` | Flujo de video multipart MJPEG de baja latencia. |

## Requisitos para compilar en Windows

1. **Node.js 20+** (instalado: `v24.12.0`)
2. **Android SDK / ADB** (instalado en `%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe`)
3. **Visual Studio 2022 Build Tools (C++)** y **WebView2** (instalados)
4. **Rust (`rustup`)**:
   ```powershell
   winget install Rustlang.Rustup
   ```
5. **Flutter SDK**:
   ```powershell
   winget install Google.Flutter
   ```

## Inicio rápido

### 1. App de escritorio (`desktop-windows`)
```powershell
cd desktop-windows
npm install
npm run tauri dev
```
*(Para previsualizar solo la interfaz web sin compilar Rust todavía: `npm run dev`)*

### 2. App móvil (`mobile-app`)
```powershell
cd mobile-app
flutter pub get
flutter run
```
