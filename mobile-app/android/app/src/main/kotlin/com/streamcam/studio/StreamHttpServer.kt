package com.streamcam.studio

import org.json.JSONObject
import java.io.BufferedOutputStream
import java.io.BufferedReader
import java.io.InputStreamReader
import java.io.OutputStream
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger

class StreamHttpServer(
    private val port: Int,
    private val engine: CameraStreamEngine,
    private val audioEngine: AudioStreamEngine
) {
    private val running = AtomicBoolean(false)
    private var serverSocket: ServerSocket? = null
    private val clientPool = Executors.newCachedThreadPool()

    // Detección real de conexiones activas por USB (loopback 127.0.0.1 vía adb forward) vs Wi-Fi (IP LAN)
    private val usbStreamClients = AtomicInteger(0)
    private val wifiStreamClients = AtomicInteger(0)

    @Volatile
    private var lastClientIp: String = ""

    @Volatile
    private var lastApiMode: String = "none"

    @Volatile
    private var lastApiSeenMs: Long = 0L

    @Volatile
    private var proActive: Boolean = false

    fun setProActive(active: Boolean) {
        proActive = active
    }

    fun isProActive(): Boolean = proActive

    fun getConnectionMode(): String {
        val usb = usbStreamClients.get() > 0
        val wifi = wifiStreamClients.get() > 0
        if (usb && wifi) return "usb+wifi"
        if (usb) return "usb"
        if (wifi) return "wifi"
        if (System.currentTimeMillis() - lastApiSeenMs < 5000L && lastApiMode != "none") {
            return lastApiMode
        }
        return "none"
    }

    fun getLastClientIp(): String = lastClientIp

    fun start() {
        if (!running.compareAndSet(false, true)) return
        clientPool.execute {
            try {
                val server = ServerSocket(port)
                server.reuseAddress = true
                serverSocket = server
                while (running.get()) {
                    val socket = server.accept()
                    clientPool.execute { handleClient(socket) }
                }
            } catch (_: Exception) {
                // Socket cerrado al detener
            }
        }
    }

    fun stop() {
        running.set(false)
        try {
            serverSocket?.close()
        } catch (_: Exception) {
        }
    }

    private fun handleClient(socket: Socket) {
        socket.use { s ->
            s.tcpNoDelay = true
            runCatching { s.sendBufferSize = 262144 }
            val isUsbLoopback = s.inetAddress?.isLoopbackAddress == true
            val remoteIp = s.inetAddress?.hostAddress ?: ""
            lastClientIp = if (isUsbLoopback) "USB (ADB)" else remoteIp
            lastApiMode = if (isUsbLoopback) "usb" else "wifi"
            lastApiSeenMs = System.currentTimeMillis()

            val reader = BufferedReader(InputStreamReader(s.getInputStream()))
            val out = BufferedOutputStream(s.getOutputStream(), 65536)

            val requestLine = reader.readLine() ?: return
            val parts = requestLine.split(" ")
            if (parts.size < 2) return
            val method = parts[0]
            val rawPath = parts[1]
            val path = rawPath.substringBefore("?")

            var contentLength = 0
            while (true) {
                val line = reader.readLine() ?: break
                if (line.isEmpty()) break
                if (line.lowercase().startsWith("content-length:")) {
                    contentLength = line.substringAfter(":").trim().toIntOrNull() ?: 0
                }
            }

            val body = if (contentLength > 0) {
                val chars = CharArray(contentLength)
                var read = 0
                while (read < contentLength) {
                    val n = reader.read(chars, read, contentLength - read)
                    if (n <= 0) break
                    read += n
                }
                String(chars, 0, read)
            } else {
                ""
            }

            when {
                method == "GET" && (path == "/" || path == "/index.html") -> {
                    writeHtml(out, buildEmbeddedWebViewerHtml())
                }

                method == "GET" && path == "/api/capabilities" -> {
                    val json = engine.getCapabilitiesJson()
                    json.put("audio", audioEngine.getAudioStatusJson())
                    json.put("proActive", proActive)
                    writeJson(out, 200, json.toString())
                }

                method == "GET" && path == "/api/health" -> {
                    val json = engine.getHealthJson()
                    json.put("connectionMode", getConnectionMode())
                    json.put("proActive", proActive)
                    json.put("audioMuted", audioEngine.muted)
                    json.put("audioGain", audioEngine.gain.toDouble())
                    json.put("audioLevel", audioEngine.currentLevel.toDouble())
                    json.put("audioAvailable", audioEngine.hasAudioPermission())
                    writeJson(out, 200, json.toString())
                }

                method == "POST" && path == "/api/resolution" -> {
                    val reqJson = runCatching { JSONObject(body) }.getOrNull()
                    val resId = reqJson?.optString("resolution") ?: "1080p"
                    val result = engine.requestResolutionChange(resId)
                    writeJson(out, 200, result.toString())
                }

                method == "POST" && path == "/api/format" -> {
                    val reqJson = runCatching { JSONObject(body) }.getOrNull()
                    val aspectRatio = reqJson?.optString("aspectRatio") ?: "auto"
                    val result = engine.setAspectRatio(aspectRatio)
                    writeJson(out, 200, result.toString())
                }

                method == "POST" && path == "/api/rotate" -> {
                    val reqJson = runCatching { JSONObject(body) }.getOrNull()
                    val result = if (reqJson != null && reqJson.has("rotation")) {
                        engine.setManualRotation(reqJson.optInt("rotation", 0))
                    } else {
                        engine.rotate90()
                    }
                    writeJson(out, 200, result.toString())
                }

                method == "POST" && path == "/api/camera/zoom" -> {
                    val reqJson = runCatching { JSONObject(body) }.getOrNull()
                    val zoom = reqJson?.optDouble("zoom", 1.0)?.toFloat() ?: 1.0f
                    val result = engine.setZoom(zoom)
                    writeJson(out, 200, result.toString())
                }

                method == "POST" && path == "/api/audio/config" -> {
                    val reqJson = runCatching { JSONObject(body) }.getOrNull()
                    if (reqJson != null) {
                        if (reqJson.has("muted")) {
                            audioEngine.setMuted(reqJson.optBoolean("muted", false))
                        }
                        if (reqJson.has("gain")) {
                            audioEngine.setGain(reqJson.optDouble("gain", 1.0).toFloat())
                        }
                    }
                    audioEngine.startIfPermitted()
                    writeJson(out, 200, audioEngine.getAudioStatusJson().toString())
                }

                method == "POST" && path == "/api/camera/switch" -> {
                    val latch = CountDownLatch(1)
                    var updated = engine.getCapabilitiesJson()
                    engine.switchLens { caps ->
                        updated = caps
                        latch.countDown()
                    }
                    latch.await(2, TimeUnit.SECONDS)
                    updated.put("audio", audioEngine.getAudioStatusJson())
                    writeJson(out, 200, updated.toString())
                }

                method == "POST" && path == "/api/camera/torch" -> {
                    val enabled = engine.toggleTorch()
                    val json = JSONObject().put("torchEnabled", enabled)
                    writeJson(out, 200, json.toString())
                }

                method == "GET" && path == "/stream.mjpeg" -> {
                    streamMjpeg(out, isUsbLoopback)
                }

                method == "GET" && (path == "/stream.wav" || path == "/stream.audio") -> {
                    streamAudio(out, includeWavHeader = true)
                }

                method == "GET" && path == "/stream.pcm" -> {
                    streamAudio(out, includeWavHeader = false)
                }

                else -> {
                    writeJson(out, 404, """{"error":"Ruta no encontrada"}""")
                }
            }
        }
    }

    private fun streamMjpeg(out: OutputStream, isUsbLoopback: Boolean) {
        if (isUsbLoopback) usbStreamClients.incrementAndGet() else wifiStreamClients.incrementAndGet()

        val header = (
            "HTTP/1.1 200 OK\r\n" +
                "Content-Type: multipart/x-mixed-replace; boundary=streamcamframe\r\n" +
                "Cache-Control: no-cache, no-store, must-revalidate\r\n" +
                "Connection: close\r\n\r\n"
            ).toByteArray()
        out.write(header)
        out.flush()

        val queue = ArrayBlockingQueue<ByteArray>(1)
        val listener: (ByteArray) -> Unit = { frame ->
            if (!queue.offer(frame)) {
                queue.poll()
                queue.offer(frame)
            }
        }
        engine.addFrameListener(listener)

        try {
            while (running.get()) {
                val jpeg = queue.poll(400, TimeUnit.MILLISECONDS) ?: continue
                val partHeader = (
                    "--streamcamframe\r\n" +
                        "Content-Type: image/jpeg\r\n" +
                        "Content-Length: ${jpeg.size}\r\n\r\n"
                    ).toByteArray()
                out.write(partHeader)
                out.write(jpeg)
                out.write("\r\n".toByteArray())
                out.flush()
            }
        } catch (_: Exception) {
            // Cliente desconectado
        } finally {
            engine.removeFrameListener(listener)
            if (isUsbLoopback) usbStreamClients.decrementAndGet() else wifiStreamClients.decrementAndGet()
        }
    }

    private fun streamAudio(out: OutputStream, includeWavHeader: Boolean) {
        if (!audioEngine.startIfPermitted()) {
            writeJson(out, 404, """{"error":"Permiso de micrófono no concedido en el teléfono"}""")
            return
        }

        val contentType = if (includeWavHeader) "audio/wav" else "application/octet-stream"
        val header = (
            "HTTP/1.1 200 OK\r\n" +
                "Content-Type: $contentType\r\n" +
                "X-Audio-Sample-Rate: ${AudioStreamEngine.SAMPLE_RATE}\r\n" +
                "X-Audio-Channels: ${AudioStreamEngine.CHANNELS}\r\n" +
                "Cache-Control: no-cache, no-store, must-revalidate\r\n" +
                "Access-Control-Allow-Origin: *\r\n" +
                "Connection: close\r\n\r\n"
            ).toByteArray()
        out.write(header)
        if (includeWavHeader) {
            out.write(audioEngine.buildStreamingWavHeader())
        }
        out.flush()

        // Cola ultra corta (3 bloques = 30 ms máx) para eliminar cualquier acumulación de retardo
        val queue = ArrayBlockingQueue<ByteArray>(3)
        val listener: (ByteArray) -> Unit = { chunk ->
            if (!queue.offer(chunk)) {
                queue.poll()
                queue.offer(chunk)
            }
        }
        audioEngine.addAudioListener(listener)

        try {
            while (running.get()) {
                val pcm = queue.poll(250, TimeUnit.MILLISECONDS) ?: continue
                out.write(pcm)
                out.flush()
            }
        } catch (_: Exception) {
            // Cliente de audio desconectado
        } finally {
            audioEngine.removeAudioListener(listener)
        }
    }

    private fun writeHtml(out: OutputStream, html: String) {
        val bytes = html.toByteArray(Charsets.UTF_8)
        val headers = (
            "HTTP/1.1 200 OK\r\n" +
                "Content-Type: text/html; charset=utf-8\r\n" +
                "Cache-Control: no-cache\r\n" +
                "Content-Length: ${bytes.size}\r\n" +
                "Connection: close\r\n\r\n"
            ).toByteArray()
        out.write(headers)
        out.write(bytes)
        out.flush()
    }

    private fun buildEmbeddedWebViewerHtml(): String = """
        <!doctype html>
        <html lang="es">
        <head>
          <meta charset="utf-8" />
          <meta name="viewport" content="width=device-width,initial-scale=1" />
          <title>StreamCam Studio — Vista rápida web</title>
          <style>
            *{box-sizing:border-box;margin:0;padding:0}
            body{background:#080b11;color:#f1f5f9;font-family:system-ui,-apple-system,Segoe UI,sans-serif;min-height:100vh;display:flex;flex-direction:column}
            header{padding:14px 20px;border-bottom:1px solid rgba(255,255,255,.08);display:flex;align-items:center;justify-content:space-between;background:#0e131e}
            .brand{font-weight:700;font-size:15px;display:flex;align-items:center;gap:10px}
            .dot{width:9px;height:9px;border-radius:50%;background:#10b981;box-shadow:0 0 8px #10b981}
            main{flex:1;display:flex;flex-direction:column;align-items:center;justify-content:center;padding:18px;gap:14px}
            .stage{position:relative;display:inline-flex;max-width:100%;max-height:70vh;border-radius:16px;overflow:hidden;border:1px solid rgba(255,255,255,.1);background:#000}
            .stage img{display:block;max-width:100%;max-height:70vh;object-fit:contain}
            .wm{position:absolute;right:12px;bottom:12px;padding:4px 10px;border-radius:8px;background:rgba(11,14,20,.45);border:1px solid rgba(255,255,255,.15);font-size:11px;color:rgba(255,255,255,.65)}
            .bar{display:flex;flex-wrap:wrap;gap:8px;justify-content:center;background:#101521;border:1px solid rgba(255,255,255,.08);padding:10px 14px;border-radius:14px}
            button{background:rgba(255,255,255,.06);color:#f1f5f9;border:1px solid rgba(255,255,255,.12);padding:7px 12px;border-radius:9px;cursor:pointer;font-weight:600;font-size:12.5px}
            button:hover{background:rgba(56,189,248,.2);border-color:#38bdf8}
            .note{font-size:12px;color:#94a3b8;text-align:center;max-width:640px;line-height:1.5}
            code{background:rgba(255,255,255,.08);padding:2px 6px;border-radius:6px;color:#7dd3fc}
          </style>
        </head>
        <body>
          <header>
            <div class="brand"><span class="dot"></span>StreamCam Studio • Vista Web Rápida</div>
            <div style="font-size:12px;color:#94a3b8">Sin instalar nada • Wi-Fi Local</div>
          </header>
          <main>
            <div class="stage">
              <img src="/stream.mjpeg" alt="StreamCam Studio en vivo" />
              <div class="wm">StreamCam Studio</div>
            </div>
            <div class="bar">
              <button onclick="setFmt('auto')">Auto</button>
              <button onclick="setFmt('9:16')">9:16 TikTok</button>
              <button onclick="setFmt('16:9')">16:9 YouTube</button>
              <button onclick="setFmt('4:5')">4:5 Instagram</button>
              <button onclick="setFmt('1:1')">1:1 Cuadrado</button>
              <button onclick="post('/api/rotate',{step:90})">Rotar 90°</button>
              <button onclick="post('/api/camera/switch',{})">Cambiar lente</button>
              <button onclick="post('/api/camera/torch',{})">Luz</button>
              <button onclick="setRes('720p')">720p HD</button>
              <button onclick="setRes('1080p')">1080p FHD</button>
            </div>
            <p class="note">
              Para usar tu teléfono como <strong>Cámara Virtual en Zoom, Meet, Discord o Teams</strong>, conectar por <strong>Cable USB gratuito</strong> y activar el micrófono en tiempo real, instala la app de escritorio <strong>StreamCam Studio</strong> para Windows o Mac.
              <br />URL directa OBS / Navegador: <code id="obsUrl"></code>
            </p>
          </main>
          <script>
            document.getElementById('obsUrl').textContent = location.origin + '/stream.mjpeg';
            async function post(url, body){
              await fetch(url,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(body)});
            }
            function setFmt(r){ post('/api/format',{aspectRatio:r}); }
            function setRes(r){ post('/api/resolution',{resolution:r}); }
          </script>
        </body>
        </html>
    """.trimIndent()

    private fun writeJson(out: OutputStream, status: Int, json: String) {
        val bytes = json.toByteArray(Charsets.UTF_8)
        val statusText = if (status == 200) "OK" else "Not Found"
        val headers = (
            "HTTP/1.1 $status $statusText\r\n" +
                "Content-Type: application/json; charset=utf-8\r\n" +
                "Access-Control-Allow-Origin: *\r\n" +
                "Content-Length: ${bytes.size}\r\n" +
                "Connection: close\r\n\r\n"
            ).toByteArray()
        out.write(headers)
        out.write(bytes)
        out.flush()
    }
}
