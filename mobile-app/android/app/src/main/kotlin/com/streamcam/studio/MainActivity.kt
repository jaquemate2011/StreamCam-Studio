package com.streamcam.studio

import android.Manifest
import android.content.pm.PackageManager
import android.os.Bundle
import android.view.WindowManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.net.Inet4Address
import java.net.NetworkInterface

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.streamcam.studio/camerax"
        private const val PERMISSION_REQUEST = 9001
        private const val STREAM_PORT = 47470
    }

    private var cameraEngine: CameraStreamEngine? = null
    private var audioEngine: AudioStreamEngine? = null
    private var httpServer: StreamHttpServer? = null
    private var nsdService: NsdDiscoveryService? = null
    private var pendingInitResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val engine = CameraStreamEngine(this, this, flutterEngine.renderer)
        val audio = AudioStreamEngine(this)
        cameraEngine = engine
        audioEngine = audio
        httpServer = StreamHttpServer(STREAM_PORT, engine, audio)
        nsdService = NsdDiscoveryService(this)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "initCamera" -> {
                    val missing = mutableListOf<String>()
                    if (!hasPermission(Manifest.permission.CAMERA)) {
                        missing.add(Manifest.permission.CAMERA)
                    }
                    if (!hasPermission(Manifest.permission.RECORD_AUDIO)) {
                        missing.add(Manifest.permission.RECORD_AUDIO)
                    }
                    if (missing.isEmpty()) {
                        startEngineAndServer(result)
                    } else {
                        pendingInitResult = result
                        ActivityCompat.requestPermissions(
                            this,
                            missing.toTypedArray(),
                            PERMISSION_REQUEST
                        )
                    }
                }

                "setResolution" -> {
                    val resId = call.argument<String>("resolution") ?: "1080p"
                    val resp = engine.requestResolutionChange(resId)
                    result.success(resp.toString())
                }

                "setAspectRatio" -> {
                    val format = call.argument<String>("aspectRatio") ?: "auto"
                    val resp = engine.setAspectRatio(format)
                    result.success(resp.toString())
                }

                "rotate90" -> {
                    val resp = engine.rotate90()
                    result.success(resp.toString())
                }

                "setZoom" -> {
                    val zoom = (call.argument<Number>("zoom")?.toFloat()) ?: 1.0f
                    val resp = engine.setZoom(zoom)
                    result.success(resp.toString())
                }

                "setAudioConfig" -> {
                    val muted = call.argument<Boolean>("muted")
                    val gain = call.argument<Number>("gain")?.toFloat()
                    if (muted != null) audio.setMuted(muted)
                    if (gain != null) audio.setGain(gain)
                    audio.startIfPermitted()
                    result.success(audio.getAudioStatusJson().toString())
                }

                "switchLens" -> {
                    engine.switchLens { updatedCaps ->
                        runOnUiThread {
                            updatedCaps.put("audio", audio.getAudioStatusJson())
                            result.success(updatedCaps.toString())
                        }
                    }
                }

                "setProStatus" -> {
                    val active = call.argument<Boolean>("active") ?: false
                    httpServer?.setProActive(active)
                    result.success(active)
                }

                "toggleTorch" -> {
                    result.success(engine.toggleTorch())
                }

                "getTelemetry" -> {
                    val server = httpServer
                    val health = engine.getHealthJson().apply {
                        put("wifiIp", getLocalIpv4Address() ?: "Sin Wi-Fi")
                        put("port", STREAM_PORT)
                        put("connectedClients", engine.activeClientCount())
                        put("connectionMode", server?.getConnectionMode() ?: "none")
                        put("clientIp", server?.getLastClientIp() ?: "")
                        put("audioMuted", audio.muted)
                        put("audioGain", audio.gain.toDouble())
                        put("audioLevel", audio.currentLevel.toDouble())
                        put("audioAvailable", audio.hasAudioPermission())
                    }
                    result.success(health.toString())
                }

                else -> result.notImplemented()
            }
        }
    }

    private fun hasPermission(perm: String): Boolean {
        return ContextCompat.checkSelfPermission(this, perm) == PackageManager.PERMISSION_GRANTED
    }

    private fun startEngineAndServer(result: MethodChannel.Result) {
        val engine = cameraEngine ?: run {
            result.error("NO_ENGINE", "Motor CameraX no inicializado", null)
            return
        }

        audioEngine?.startIfPermitted()

        engine.start(
            onReady = { textureId, capsJson ->
                httpServer?.start()
                nsdService?.register(STREAM_PORT)
                audioEngine?.let { capsJson.put("audio", it.getAudioStatusJson()) }
                val payload = JSONObject().apply {
                    put("textureId", textureId)
                    put("port", STREAM_PORT)
                    put("wifiIp", getLocalIpv4Address() ?: "Sin Wi-Fi")
                    put("capabilities", capsJson)
                }
                result.success(payload.toString())
            },
            onError = { err ->
                result.error("CAMERAX_ERROR", err, null)
            }
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == PERMISSION_REQUEST) {
            val pending = pendingInitResult
            pendingInitResult = null
            if (pending != null) {
                if (hasPermission(Manifest.permission.CAMERA)) {
                    startEngineAndServer(pending)
                } else {
                    pending.error(
                        "PERMISSION_DENIED",
                        "Se necesita permiso de cámara para transmitir con StreamCam Studio.",
                        null
                    )
                }
            }
        }
    }

    private fun getLocalIpv4Address(): String? {
        return runCatching {
            val interfaces = NetworkInterface.getNetworkInterfaces()
            while (interfaces.hasMoreElements()) {
                val iface = interfaces.nextElement()
                if (!iface.isUp || iface.isLoopback) continue
                val addrs = iface.inetAddresses
                while (addrs.hasMoreElements()) {
                    val addr = addrs.nextElement()
                    if (addr is Inet4Address && !addr.isLoopbackAddress) {
                        return@runCatching addr.hostAddress
                    }
                }
            }
            null
        }.getOrNull()
    }

    override fun onDestroy() {
        nsdService?.unregister()
        httpServer?.stop()
        audioEngine?.stop()
        cameraEngine?.stop()
        super.onDestroy()
    }
}
