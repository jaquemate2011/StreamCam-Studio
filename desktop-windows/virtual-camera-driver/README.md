# Salida de Cámara Virtual para Windows (StreamCam Studio)

La arquitectura de cámara virtual está lista en dos capas complementarias:

## 1. Salida inmediata (Día 1 — sin instalar drivers de kernel)
Cuando activas **Cámara Virtual** en la app de escritorio, el motor Rust publica:
- **Memoria compartida Windows**: `Local\StreamCamStudio_VirtualCam_FrameBuf` (encabezado de 64 bytes definido en [`shared_frame_header.h`](shared_frame_header.h) + buffer RGBA8888 con o sin marca de agua según el estado Pro).
- **Puente MJPEG local**: `http://127.0.0.1:47475/virtual-cam.mjpeg` — ya procesado con la marca de agua (o limpio en modo Pro). Puedes agregarlo como **Fuente de navegador / Media Source** en OBS Studio (ya detectado en tu equipo) y activar **OBS Virtual Camera** para usarlo de inmediato en Zoom, Meet, Discord o Teams.

## 2. Driver nativo Windows DirectShow / Media Foundation (Fase 2)
Para registrar **"StreamCam Studio Virtual Camera"** directamente en el selector de cámaras de Windows sin depender de OBS:
- Un filtro DirectShow en C++ (64-bit DLL registrada con `regsvr32`) o una cámara virtual Media Foundation (`MFCreateVirtualCamera` en Windows 11) abre `OpenFileMappingW(FILE_MAP_READ, FALSE, L"Local\\StreamCamStudio_VirtualCam_FrameBuf")`.
- Lee `StreamCamSharedFrameHeader`, detecta incrementos en `frame_seq` y convierte `RGBA8888 -> NV12 / YUY2` al pin de salida de video.
