package com.streamcam.studio

import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.ImageFormat
import android.graphics.Rect
import android.graphics.YuvImage
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CaptureRequest
import android.media.MediaRecorder
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Range
import android.util.Size
import android.view.OrientationEventListener
import android.view.Surface
import androidx.annotation.OptIn
import androidx.camera.camera2.interop.Camera2CameraInfo
import androidx.camera.camera2.interop.Camera2Interop
import androidx.camera.camera2.interop.ExperimentalCamera2Interop
import androidx.camera.core.Camera
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.core.resolutionselector.AspectRatioStrategy
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.core.content.ContextCompat
import androidx.lifecycle.LifecycleOwner
import io.flutter.view.TextureRegistry
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong

data class ResolutionTier(
    val id: String,
    val label: String,
    val width: Int,
    val height: Int,
    val requiresHighSpeedUsb: Boolean,
    val defaultMaxFps: Int
)

class CameraStreamEngine(
    private val context: Context,
    private val lifecycleOwner: LifecycleOwner,
    private val textureRegistry: TextureRegistry
) {
    private val mainHandler = Handler(Looper.getMainLooper())
    // Executor dedicado de alta prioridad para análisis + compresión JPEG sin bloquear el hilo UI
    private val analysisExecutor: ExecutorService = Executors.newSingleThreadExecutor { runnable ->
        Thread(runnable, "StreamCam-Analyzer").apply {
            priority = Thread.MAX_PRIORITY
        }
    }
    private val encodeExecutor: ExecutorService = Executors.newSingleThreadExecutor { runnable ->
        Thread(runnable, "StreamCam-JpegEnc").apply {
            priority = Thread.MAX_PRIORITY
        }
    }
    private val encodeBusy = AtomicBoolean(false)

    private var cameraProvider: ProcessCameraProvider? = null
    private var activeCamera: Camera? = null
    private var activeImageAnalysis: ImageAnalysis? = null
    private var textureEntry: TextureRegistry.SurfaceTextureEntry? = null
    private var previewSurface: Surface? = null
    private var orientationListener: OrientationEventListener? = null

    @Volatile
    private var currentSurfaceRotation: Int = Surface.ROTATION_0

    @Volatile
    private var lensFacing: Int = CameraSelector.LENS_FACING_BACK

    @Volatile
    private var activeResolutionId: String = "1080p"

    // Formatos soportados: "auto" | "9:16" | "16:9" | "4:5" | "1:1"
    @Volatile
    private var activeAspectRatio: String = "auto"

    // Rotación manual adicional en grados (0, 90, 180, 270)
    @Volatile
    private var manualRotationDeg: Int = 0

    @Volatile
    private var torchEnabled: Boolean = false

    @Volatile
    private var torchAvailable: Boolean = false

    @Volatile
    private var minZoomRatio: Float = 1.0f

    @Volatile
    private var maxZoomRatio: Float = 8.0f

    @Volatile
    private var currentZoomRatio: Float = 1.0f

    @Volatile
    private var latestCapabilitiesJson: JSONObject = buildFallbackCapabilities()

    private val frameListeners = CopyOnWriteArrayList<(ByteArray) -> Unit>()

    // Buffers reutilizables (cero asignaciones por frame -> 30-60 FPS reales)
    private var yBuf = ByteArray(0)
    private var uBuf = ByteArray(0)
    private var vBuf = ByteArray(0)
    private var outNv21A = ByteArray(0)
    private var outNv21B = ByteArray(0)
    private var useBufferA = true
    private val jpegOut = ByteArrayOutputStream(160 * 1024)

    // Telemetría en tiempo real
    private val frameCounter = AtomicInteger(0)
    private val bytesCounter = AtomicLong(0)
    private var lastStatsMs: Long = System.currentTimeMillis()

    @Volatile
    private var currentFps: Float = 0f

    @Volatile
    private var currentBitrateKbps: Int = 0

    @Volatile
    private var currentOutputWidth: Int = 1080

    @Volatile
    private var currentOutputHeight: Int = 1920

    companion object {
        val VALID_ASPECT_RATIOS = setOf("auto", "9:16", "16:9", "4:5", "1:1")

        val ALL_TIERS = listOf(
            ResolutionTier("720p", "720p HD", 1280, 720, false, 60),
            ResolutionTier("1080p", "1080p Full HD", 1920, 1080, false, 60),
            ResolutionTier("4k", "4K", 3840, 2160, true, 30),
            ResolutionTier("8k", "8K", 7680, 4320, true, 24)
        )
    }

    fun addFrameListener(listener: (ByteArray) -> Unit) {
        frameListeners.add(listener)
    }

    fun removeFrameListener(listener: (ByteArray) -> Unit) {
        frameListeners.remove(listener)
    }

    fun activeClientCount(): Int = frameListeners.size

    private fun startOrientationWatcher() {
        if (orientationListener != null) return
        val listener = object : OrientationEventListener(context) {
            override fun onOrientationChanged(orientation: Int) {
                if (orientation == ORIENTATION_UNKNOWN) return
                val newRotation = when {
                    orientation >= 315 || orientation < 45 -> Surface.ROTATION_0
                    orientation in 45..134 -> Surface.ROTATION_270
                    orientation in 135..224 -> Surface.ROTATION_180
                    else -> Surface.ROTATION_90
                }
                if (newRotation != currentSurfaceRotation) {
                    currentSurfaceRotation = newRotation
                    activeImageAnalysis?.targetRotation = newRotation
                }
            }
        }
        if (listener.canDetectOrientation()) {
            listener.enable()
            orientationListener = listener
        }
    }

    fun start(onReady: (Long, JSONObject) -> Unit, onError: (String) -> Unit) {
        startOrientationWatcher()
        val future = ProcessCameraProvider.getInstance(context)
        future.addListener({
            try {
                cameraProvider = future.get()
                if (textureEntry == null) {
                    textureEntry = textureRegistry.createSurfaceTexture()
                }
                bindCameraUseCases(onSuccess = {
                    val texId = textureEntry?.id() ?: -1L
                    onReady(texId, latestCapabilitiesJson)
                }, onFailure = { err ->
                    onError(err)
                })
            } catch (e: Exception) {
                onError("No se pudo inicializar CameraX: ${e.message}")
            }
        }, ContextCompat.getMainExecutor(context))
    }

    @OptIn(ExperimentalCamera2Interop::class)
    private fun bindCameraUseCases(
        onSuccess: () -> Unit = {},
        onFailure: (String) -> Unit = {}
    ) {
        val provider = cameraProvider ?: run {
            onFailure("CameraProvider no disponible")
            return
        }
        val entry = textureEntry ?: run {
            onFailure("SurfaceTexture de Flutter no inicializada")
            return
        }

        mainHandler.post {
            try {
                val selector = CameraSelector.Builder()
                    .requireLensFacing(lensFacing)
                    .build()

                val tier = ALL_TIERS.find { it.id == activeResolutionId } ?: ALL_TIERS[1]
                val targetSize = Size(tier.width, tier.height)

                val resolutionSelector = ResolutionSelector.Builder()
                    .setAspectRatioStrategy(AspectRatioStrategy.RATIO_16_9_FALLBACK_AUTO_STRATEGY)
                    .setResolutionStrategy(
                        ResolutionStrategy(
                            targetSize,
                            ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER
                        )
                    )
                    .build()

                val previewBuilder = Preview.Builder()
                    .setResolutionSelector(resolutionSelector)
                val previewExt = Camera2Interop.Extender(previewBuilder)
                previewExt.setCaptureRequestOption(
                    CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE,
                    Range(30, if (activeResolutionId == "4k") 30 else 60)
                )
                val preview = previewBuilder.build()

                preview.setSurfaceProvider { request ->
                    val res = request.resolution
                    val surfaceTexture = entry.surfaceTexture()
                    surfaceTexture.setDefaultBufferSize(res.width, res.height)
                    previewSurface?.release()
                    val surface = Surface(surfaceTexture)
                    previewSurface = surface
                    request.provideSurface(surface, ContextCompat.getMainExecutor(context)) {}
                }

                val analysisBuilder = ImageAnalysis.Builder()
                    .setResolutionSelector(resolutionSelector)
                    .setTargetRotation(currentSurfaceRotation)
                    .setOutputImageRotationEnabled(true)
                    .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                    .setImageQueueDepth(3)
                    .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_YUV_420_888)

                // Desbloquea 30–60 FPS reales en sensores Qualcomm / Android modernos
                val analysisExt = Camera2Interop.Extender(analysisBuilder)
                analysisExt.setCaptureRequestOption(
                    CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE,
                    Range(30, if (activeResolutionId == "4k") 30 else 60)
                )
                analysisExt.setCaptureRequestOption(
                    CaptureRequest.CONTROL_MODE,
                    CaptureRequest.CONTROL_MODE_AUTO
                )

                val analysis = analysisBuilder.build()
                activeImageAnalysis = analysis

                analysis.setAnalyzer(analysisExecutor) { imageProxy ->
                    processFrameFast(imageProxy)
                }

                provider.unbindAll()
                val camera = provider.bindToLifecycle(lifecycleOwner, selector, preview, analysis)
                activeCamera = camera
                torchAvailable = camera.cameraInfo.hasFlashUnit()
                torchEnabled = false

                // Lee el rango real de zoom óptico/digital del sensor (incluye gran angular < 1x si existe)
                val zState = camera.cameraInfo.zoomState.value
                minZoomRatio = (zState?.minZoomRatio ?: 1.0f).coerceAtLeast(0.5f)
                maxZoomRatio = (zState?.maxZoomRatio ?: 8.0f).coerceIn(minZoomRatio, 10.0f)
                currentZoomRatio = currentZoomRatio.coerceIn(minZoomRatio, maxZoomRatio)
                camera.cameraControl.setZoomRatio(currentZoomRatio)

                // Consulta capacidades REALES del sensor vía Camera2CameraInfo
                val camera2Info = Camera2CameraInfo.from(camera.cameraInfo)
                latestCapabilitiesJson = probeRealCapabilities(camera2Info)

                if (!isResolutionSupportedInCaps(latestCapabilitiesJson, activeResolutionId)) {
                    activeResolutionId = if (isResolutionSupportedInCaps(latestCapabilitiesJson, "1080p")) "1080p" else "720p"
                    latestCapabilitiesJson.put("activeResolution", activeResolutionId)
                }

                onSuccess()
            } catch (e: Exception) {
                onFailure("Error vinculando CameraX: ${e.message}")
            }
        }
    }

    @OptIn(ExperimentalCamera2Interop::class)
    private fun probeRealCapabilities(camera2Info: Camera2CameraInfo): JSONObject {
        val streamConfigMap =
            camera2Info.getCameraCharacteristic(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)

        val yuvSizes = streamConfigMap?.getOutputSizes(ImageFormat.YUV_420_888)?.toList() ?: emptyList()
        val videoSizes = streamConfigMap?.getOutputSizes(MediaRecorder::class.java)?.toList() ?: emptyList()
        val combined = (yuvSizes + videoSizes)

        val maxVideoSize = combined.maxByOrNull { it.width.toLong() * it.height.toLong() }
            ?: Size(1920, 1080)
        val maxResLabel = "${maxVideoSize.width}×${maxVideoSize.height}"

        val resolutionsArray = JSONArray()
        for (tier in ALL_TIERS) {
            val exactOrHigherYuv = yuvSizes.any {
                (it.width >= tier.width && it.height >= tier.height) ||
                    (it.width >= tier.height && it.height >= tier.width)
            }
            val exactOrHigherVideo = videoSizes.any {
                (it.width >= tier.width && it.height >= tier.height) ||
                    (it.width >= tier.height && it.height >= tier.width)
            }

            val supported = when (tier.id) {
                "720p" -> true
                "1080p" -> exactOrHigherYuv || exactOrHigherVideo
                "4k" -> exactOrHigherYuv && exactOrHigherVideo
                "8k" -> exactOrHigherYuv && exactOrHigherVideo
                else -> false
            }

            val unsupportedReason = if (!supported) {
                "El sensor de ${Build.MANUFACTURER} ${Build.MODEL} en esta cámara admite video continuo hasta $maxResLabel. Para ${tier.label} necesitas una cámara compatible y un cable USB de alta velocidad (USB 3.0+)."
            } else {
                JSONObject.NULL
            }

            val item = JSONObject().apply {
                put("id", tier.id)
                put("label", tier.label)
                put("width", tier.width)
                put("height", tier.height)
                put("supported", supported)
                put("maxFps", tier.defaultMaxFps)
                put("requiresHighSpeedUsb", tier.requiresHighSpeedUsb)
                put("unsupportedReason", unsupportedReason)
            }
            resolutionsArray.put(item)
        }

        return JSONObject().apply {
            put("deviceModel", Build.MODEL ?: "Android")
            put("manufacturer", Build.MANUFACTURER ?: "Android")
            put("androidVersion", Build.VERSION.RELEASE ?: "")
            put("activeLens", if (lensFacing == CameraSelector.LENS_FACING_BACK) "back" else "front")
            put("activeResolution", activeResolutionId)
            put("activeAspectRatio", activeAspectRatio)
            put("manualRotation", manualRotationDeg)
            put("maxSensorVideoResolution", maxResLabel)
            put("torchAvailable", torchAvailable)
            put("torchEnabled", torchEnabled)
            put("minZoom", minZoomRatio.toDouble())
            put("maxZoom", maxZoomRatio.toDouble())
            put("zoomRatio", currentZoomRatio.toDouble())
            put("resolutions", resolutionsArray)
        }
    }

    private fun isResolutionSupportedInCaps(caps: JSONObject, resId: String): Boolean {
        val arr = caps.optJSONArray("resolutions") ?: return false
        for (i in 0 until arr.length()) {
            val item = arr.optJSONObject(i) ?: continue
            if (item.optString("id") == resId) {
                return item.optBoolean("supported", false)
            }
        }
        return false
    }

    private fun getReasonInCaps(caps: JSONObject, resId: String): String? {
        val arr = caps.optJSONArray("resolutions") ?: return null
        for (i in 0 until arr.length()) {
            val item = arr.optJSONObject(i) ?: continue
            if (item.optString("id") == resId) {
                return if (item.isNull("unsupportedReason")) null else item.optString("unsupportedReason")
            }
        }
        return null
    }

    fun getCapabilitiesJson(): JSONObject {
        latestCapabilitiesJson.put("activeAspectRatio", activeAspectRatio)
        latestCapabilitiesJson.put("manualRotation", manualRotationDeg)
        latestCapabilitiesJson.put("minZoom", minZoomRatio.toDouble())
        latestCapabilitiesJson.put("maxZoom", maxZoomRatio.toDouble())
        latestCapabilitiesJson.put("zoomRatio", currentZoomRatio.toDouble())
        return latestCapabilitiesJson
    }

    fun setZoom(requestedZoom: Float): JSONObject {
        val clamped = requestedZoom.coerceIn(minZoomRatio, maxZoomRatio)
        currentZoomRatio = clamped
        val cam = activeCamera
        if (cam != null) {
            mainHandler.post {
                runCatching { cam.cameraControl.setZoomRatio(clamped) }
            }
        }
        latestCapabilitiesJson.put("zoomRatio", currentZoomRatio.toDouble())
        return JSONObject().apply {
            put("minZoom", minZoomRatio.toDouble())
            put("maxZoom", maxZoomRatio.toDouble())
            put("zoomRatio", currentZoomRatio.toDouble())
        }
    }

    fun setAspectRatio(format: String): JSONObject {
        val normalized = format.lowercase().trim()
        if (VALID_ASPECT_RATIOS.contains(normalized)) {
            activeAspectRatio = normalized
            latestCapabilitiesJson.put("activeAspectRatio", activeAspectRatio)
        }
        return JSONObject().apply {
            put("activeAspectRatio", activeAspectRatio)
            put("manualRotation", manualRotationDeg)
        }
    }

    fun rotate90(): JSONObject {
        manualRotationDeg = (manualRotationDeg + 90) % 360
        latestCapabilitiesJson.put("manualRotation", manualRotationDeg)
        return JSONObject().apply {
            put("activeAspectRatio", activeAspectRatio)
            put("manualRotation", manualRotationDeg)
        }
    }

    fun setManualRotation(degrees: Int): JSONObject {
        val norm = ((degrees % 360) + 360) % 360
        manualRotationDeg = when {
            norm < 45 || norm >= 315 -> 0
            norm < 135 -> 90
            norm < 225 -> 180
            else -> 270
        }
        latestCapabilitiesJson.put("manualRotation", manualRotationDeg)
        return JSONObject().apply {
            put("activeAspectRatio", activeAspectRatio)
            put("manualRotation", manualRotationDeg)
        }
    }

    fun requestResolutionChange(targetId: String): JSONObject {
        val tier = ALL_TIERS.find { it.id == targetId }
        val supported = isResolutionSupportedInCaps(latestCapabilitiesJson, targetId)

        if (tier == null || !supported) {
            val label = tier?.label ?: targetId.uppercase()
            val reqs = JSONArray().apply {
                put("Sensor de cámara compatible con video $label en tiempo real")
                put("Cable USB de alta velocidad (USB 3.0 / 5 Gbps o superior)")
                if (targetId == "8k") {
                    put("Codificador de video hardware 8K soportado por el procesador")
                }
            }
            return JSONObject().apply {
                put("applied", false)
                put("activeResolution", activeResolutionId)
                put("streamInterrupted", false)
                put("noticeTitle", "$label no está disponible en este dispositivo")
                put(
                    "noticeMessage",
                    getReasonInCaps(latestCapabilitiesJson, targetId)
                        ?: "Tu teléfono no soporta transmisión continua en $label. El video continúa fluido sin interrupciones."
                )
                put("requirements", reqs)
            }
        }

        if (activeResolutionId != targetId) {
            activeResolutionId = targetId
            latestCapabilitiesJson.put("activeResolution", activeResolutionId)
            bindCameraUseCases()
        }

        return JSONObject().apply {
            put("applied", true)
            put("activeResolution", activeResolutionId)
            put("streamInterrupted", false)
            put("noticeTitle", JSONObject.NULL)
            put("noticeMessage", JSONObject.NULL)
            put("requirements", JSONArray())
        }
    }

    fun switchLens(onUpdated: (JSONObject) -> Unit) {
        lensFacing = if (lensFacing == CameraSelector.LENS_FACING_BACK) {
            CameraSelector.LENS_FACING_FRONT
        } else {
            CameraSelector.LENS_FACING_BACK
        }
        bindCameraUseCases(
            onSuccess = { onUpdated(getCapabilitiesJson()) },
            onFailure = { onUpdated(getCapabilitiesJson()) }
        )
    }

    fun toggleTorch(): Boolean {
        val cam = activeCamera ?: return false
        if (!cam.cameraInfo.hasFlashUnit()) {
            torchEnabled = false
            return false
        }
        torchEnabled = !torchEnabled
        mainHandler.post {
            cam.cameraControl.enableTorch(torchEnabled)
        }
        latestCapabilitiesJson.put("torchEnabled", torchEnabled)
        return torchEnabled
    }

    fun getHealthJson(): JSONObject {
        val batteryIntent = context.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val level = batteryIntent?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
        val scale = batteryIntent?.getIntExtra(BatteryManager.EXTRA_SCALE, 100) ?: 100
        val pct = if (level >= 0 && scale > 0) (level * 100) / scale else 100

        return JSONObject().apply {
            put("fps", currentFps)
            put("bitrateKbps", currentBitrateKbps)
            put("batteryPct", pct)
            put("activeResolution", activeResolutionId)
            put("activeAspectRatio", activeAspectRatio)
            put("manualRotation", manualRotationDeg)
            put("outputWidth", currentOutputWidth)
            put("outputHeight", currentOutputHeight)
            put("minZoom", minZoomRatio.toDouble())
            put("maxZoom", maxZoomRatio.toDouble())
            put("zoomRatio", currentZoomRatio.toDouble())
            put("activeLens", if (lensFacing == CameraSelector.LENS_FACING_BACK) "back" else "front")
            put("latencyMs", 0)
        }
    }

    /**
     * Pipeline de ultra-baja latencia (30–60 FPS):
     * 1. Copia en bloque (3 llamadas JNI en total) de los planos Y/U/V a ByteArrays reutilizables.
     * 2. Fusiona rotación (imageInfo.rotationDegrees + manualRotationDeg) + recorte de relación de aspecto
     *    en una sola pasada sobre los píxeles visibles en un buffer NV21 doble (ping-pong).
     * 3. Libera el ImageProxy de CameraX inmediatamente y comprime JPEG con libjpeg-turbo en el executor
     *    dedicado en paralelo al siguiente frame del sensor.
     */
    private fun processFrameFast(image: ImageProxy) {
        try {
            val listenersActive = frameListeners.isNotEmpty()
            if (!listenersActive) {
                updateStats(frameSent = true, bytes = 0)
                return
            }

            // Si el compresor JPEG todavía está terminando el frame anterior, soltar frame limpio sin acumular lag
            if (!encodeBusy.compareAndSet(false, true)) {
                return
            }

            val srcW = image.width
            val srcH = image.height
            val sensorRot = image.imageInfo.rotationDegrees
            val totalRot = ((sensorRot + manualRotationDeg) % 360 + 360) % 360

            val rotW = if (totalRot == 90 || totalRot == 270) srcH else srcW
            val rotH = if (totalRot == 90 || totalRot == 270) srcW else srcH

            val (cropX, cropY, cropW, cropH) = computeCenteredCrop(rotW, rotH, activeAspectRatio)
            currentOutputWidth = cropW
            currentOutputHeight = cropH

            val yPlane = image.planes[0]
            val uPlane = image.planes[1]
            val vPlane = image.planes[2]

            val yBuffer = yPlane.buffer
            val uBuffer = uPlane.buffer
            val vBuffer = vPlane.buffer

            val yLen = yBuffer.remaining()
            val uLen = uBuffer.remaining()
            val vLen = vBuffer.remaining()

            if (yBuf.size < yLen) yBuf = ByteArray(yLen)
            if (uBuf.size < uLen) uBuf = ByteArray(uLen)
            if (vBuf.size < vLen) vBuf = ByteArray(vLen)

            yBuffer.get(yBuf, 0, yLen)
            uBuffer.get(uBuf, 0, uLen)
            vBuffer.get(vBuf, 0, vLen)

            val neededNv21 = cropW * cropH * 3 / 2
            val dstNv21 = if (useBufferA) {
                if (outNv21A.size < neededNv21) outNv21A = ByteArray(neededNv21)
                useBufferA = false
                outNv21A
            } else {
                if (outNv21B.size < neededNv21) outNv21B = ByteArray(neededNv21)
                useBufferA = true
                outNv21B
            }

            rotateAndCropToNv21(
                ySrc = yBuf,
                uSrc = uBuf,
                vSrc = vBuf,
                uLen = uLen,
                vLen = vLen,
                srcW = srcW,
                srcH = srcH,
                yRowStride = yPlane.rowStride,
                yPixelStride = yPlane.pixelStride,
                uRowStride = uPlane.rowStride,
                uPixelStride = uPlane.pixelStride,
                vRowStride = vPlane.rowStride,
                vPixelStride = vPlane.pixelStride,
                totalRot = totalRot,
                cropX = cropX,
                cropY = cropY,
                cropW = cropW,
                cropH = cropH,
                dst = dstNv21
            )

            val jpegQuality = when (activeResolutionId) {
                "4k" -> 68
                "1080p" -> 72
                else -> 76
            }

            // Compresión JPEG asíncrona en hilo dedicado para que CameraX capture el siguiente frame sin esperar
            encodeExecutor.execute {
                try {
                    jpegOut.reset()
                    val yuvImg = YuvImage(dstNv21, ImageFormat.NV21, cropW, cropH, null)
                    yuvImg.compressToJpeg(Rect(0, 0, cropW, cropH), jpegQuality, jpegOut)
                    val jpegBytes = jpegOut.toByteArray()
                    updateStats(frameSent = true, bytes = jpegBytes.size.toLong())
                    for (listener in frameListeners) {
                        listener(jpegBytes)
                    }
                } catch (_: Exception) {
                } finally {
                    encodeBusy.set(false)
                }
            }
        } catch (_: Exception) {
            encodeBusy.set(false)
        } finally {
            image.close()
        }
    }

    private fun updateStats(frameSent: Boolean, bytes: Long) {
        val now = System.currentTimeMillis()
        val frames = if (frameSent) frameCounter.incrementAndGet() else frameCounter.get()
        if (bytes > 0) bytesCounter.addAndGet(bytes)
        val elapsed = now - lastStatsMs
        if (elapsed >= 1000) {
            currentFps = (frames * 1000f) / elapsed.toFloat()
            val totalBytes = bytesCounter.getAndSet(0)
            currentBitrateKbps = ((totalBytes * 8L) / elapsed.coerceAtLeast(1L)).toInt()
            frameCounter.set(0)
            lastStatsMs = now
        }
    }

    private data class CropBox(val x: Int, val y: Int, val w: Int, val h: Int)

    private fun computeCenteredCrop(rotW: Int, rotH: Int, ratioId: String): CropBox {
        if (ratioId == "auto") {
            val w = rotW and 1.inv()
            val h = rotH and 1.inv()
            return CropBox(0, 0, w.coerceAtLeast(2), h.coerceAtLeast(2))
        }

        val (num, den) = when (ratioId) {
            "9:16" -> 9 to 16
            "16:9" -> 16 to 9
            "4:5" -> 4 to 5
            "1:1" -> 1 to 1
            else -> return CropBox(0, 0, rotW and 1.inv(), rotH and 1.inv())
        }

        val rawW: Int
        val rawH: Int
        if (rotW.toLong() * den > rotH.toLong() * num) {
            rawH = rotH
            rawW = ((rotH.toLong() * num) / den).toInt()
        } else {
            rawW = rotW
            rawH = ((rotW.toLong() * den) / num).toInt()
        }

        val cropW = rawW.coerceIn(2, rotW) and 1.inv()
        val cropH = rawH.coerceIn(2, rotH) and 1.inv()
        val cropX = ((rotW - cropW) / 2) and 1.inv()
        val cropY = ((rotH - cropH) / 2) and 1.inv()
        return CropBox(cropX, cropY, cropW, cropH)
    }

    /**
     * Rotación (0/90/180/270 CW) + recorte centrado en una sola pasada sobre arrays primitivos.
     * Solo procesa los píxeles del recorte de salida (ej. 9:16, 4:5 o 1:1).
     */
    private fun rotateAndCropToNv21(
        ySrc: ByteArray,
        uSrc: ByteArray,
        vSrc: ByteArray,
        uLen: Int,
        vLen: Int,
        srcW: Int,
        srcH: Int,
        yRowStride: Int,
        yPixelStride: Int,
        uRowStride: Int,
        uPixelStride: Int,
        vRowStride: Int,
        vPixelStride: Int,
        totalRot: Int,
        cropX: Int,
        cropY: Int,
        cropW: Int,
        cropH: Int,
        dst: ByteArray
    ) {
        val yOutSize = cropW * cropH
        var dstPos = 0

        // --- 1. PLANO Y (Luminancia) ---
        when (totalRot) {
            0 -> {
                if (yPixelStride == 1) {
                    for (dy in 0 until cropH) {
                        val srcRowOff = (cropY + dy) * yRowStride + cropX
                        System.arraycopy(ySrc, srcRowOff, dst, dstPos, cropW)
                        dstPos += cropW
                    }
                } else {
                    for (dy in 0 until cropH) {
                        val rowBase = (cropY + dy) * yRowStride
                        for (dx in 0 until cropW) {
                            dst[dstPos++] = ySrc[rowBase + (cropX + dx) * yPixelStride]
                        }
                    }
                }
            }

            90 -> {
                // sx = ry = cropY + dy ; sy = srcH - 1 - rx = srcH - 1 - (cropX + dx)
                val maxSy = srcH - 1 - cropX
                if (yPixelStride == 1) {
                    for (dy in 0 until cropH) {
                        val sx = cropY + dy
                        var srcIdx = maxSy * yRowStride + sx
                        for (dx in 0 until cropW) {
                            dst[dstPos++] = ySrc[srcIdx]
                            srcIdx -= yRowStride
                        }
                    }
                } else {
                    for (dy in 0 until cropH) {
                        val sxOff = (cropY + dy) * yPixelStride
                        var sy = maxSy
                        for (dx in 0 until cropW) {
                            dst[dstPos++] = ySrc[sy * yRowStride + sxOff]
                            sy--
                        }
                    }
                }
            }

            180 -> {
                // sx = srcW - 1 - (cropX + dx) ; sy = srcH - 1 - (cropY + dy)
                val maxSx = srcW - 1 - cropX
                val maxSy = srcH - 1 - cropY
                for (dy in 0 until cropH) {
                    val rowBase = (maxSy - dy) * yRowStride
                    var sx = maxSx
                    for (dx in 0 until cropW) {
                        dst[dstPos++] = ySrc[rowBase + sx * yPixelStride]
                        sx--
                    }
                }
            }

            270 -> {
                // sx = srcW - 1 - (cropY + dy) ; sy = cropX + dx
                val maxSx = srcW - 1 - cropY
                if (yPixelStride == 1) {
                    for (dy in 0 until cropH) {
                        val sx = maxSx - dy
                        var srcIdx = cropX * yRowStride + sx
                        for (dx in 0 until cropW) {
                            dst[dstPos++] = ySrc[srcIdx]
                            srcIdx += yRowStride
                        }
                    }
                } else {
                    for (dy in 0 until cropH) {
                        val sxOff = (maxSx - dy) * yPixelStride
                        var sy = cropX
                        for (dx in 0 until cropW) {
                            dst[dstPos++] = ySrc[sy * yRowStride + sxOff]
                            sy++
                        }
                    }
                }
            }
        }

        // --- 2. PLANO UV INTERCALADO NV21 (V, U) ---
        val uvSrcW = srcW shr 1
        val uvSrcH = srcH shr 1
        val uvCropX = cropX shr 1
        val uvCropY = cropY shr 1
        val uvCropW = cropW shr 1
        val uvCropH = cropH shr 1
        var uvDstPos = yOutSize

        when (totalRot) {
            0 -> {
                // Fast path ARM64/Qualcomm: cuando V y U ya están intercalados como NV21 (V0 U0 V1 U1...),
                // copiamos filas completas con System.arraycopy en < 0.5 ms!
                val isInterleavedNv21 = vPixelStride == 2 &&
                    uPixelStride == 2 &&
                    vLen >= 4 &&
                    uLen >= 3 &&
                    vSrc[1] == uSrc[0] &&
                    vSrc[3] == uSrc[2]

                if (isInterleavedNv21) {
                    val rowBytes = uvCropW shl 1
                    for (dy in 0 until uvCropH) {
                        val srcOff = (uvCropY + dy) * vRowStride + (uvCropX shl 1)
                        val avail = vLen - srcOff
                        if (avail >= rowBytes) {
                            System.arraycopy(vSrc, srcOff, dst, uvDstPos, rowBytes)
                        } else if (avail > 0) {
                            System.arraycopy(vSrc, srcOff, dst, uvDstPos, avail)
                            val lastUIdx = (uvCropY + dy) * uRowStride + (uvCropX + uvCropW - 1) * uPixelStride
                            if (lastUIdx < uLen) {
                                dst[uvDstPos + rowBytes - 1] = uSrc[lastUIdx]
                            }
                        }
                        uvDstPos += rowBytes
                    }
                } else {
                    for (dy in 0 until uvCropH) {
                        val vRow = (uvCropY + dy) * vRowStride
                        val uRow = (uvCropY + dy) * uRowStride
                        var vIdx = vRow + uvCropX * vPixelStride
                        var uIdx = uRow + uvCropX * uPixelStride
                        for (dx in 0 until uvCropW) {
                            dst[uvDstPos++] = vSrc[vIdx]
                            dst[uvDstPos++] = uSrc[uIdx]
                            vIdx += vPixelStride
                            uIdx += uPixelStride
                        }
                    }
                }
            }

            90 -> {
                val maxSy = uvSrcH - 1 - uvCropX
                for (dy in 0 until uvCropH) {
                    val sx = uvCropY + dy
                    var vIdx = maxSy * vRowStride + sx * vPixelStride
                    var uIdx = maxSy * uRowStride + sx * uPixelStride
                    for (dx in 0 until uvCropW) {
                        dst[uvDstPos++] = vSrc[vIdx]
                        dst[uvDstPos++] = uSrc[uIdx]
                        vIdx -= vRowStride
                        uIdx -= uRowStride
                    }
                }
            }

            180 -> {
                val maxSx = uvSrcW - 1 - uvCropX
                val maxSy = uvSrcH - 1 - uvCropY
                for (dy in 0 until uvCropH) {
                    val sy = maxSy - dy
                    var vIdx = sy * vRowStride + maxSx * vPixelStride
                    var uIdx = sy * uRowStride + maxSx * uPixelStride
                    for (dx in 0 until uvCropW) {
                        dst[uvDstPos++] = vSrc[vIdx]
                        dst[uvDstPos++] = uSrc[uIdx]
                        vIdx -= vPixelStride
                        uIdx -= uPixelStride
                    }
                }
            }

            270 -> {
                val maxSx = uvSrcW - 1 - uvCropY
                for (dy in 0 until uvCropH) {
                    val sx = maxSx - dy
                    var vIdx = uvCropX * vRowStride + sx * vPixelStride
                    var uIdx = uvCropX * uRowStride + sx * uPixelStride
                    for (dx in 0 until uvCropW) {
                        dst[uvDstPos++] = vSrc[vIdx]
                        dst[uvDstPos++] = uSrc[uIdx]
                        vIdx += vRowStride
                        uIdx += uRowStride
                    }
                }
            }
        }
    }

    private fun buildFallbackCapabilities(): JSONObject {
        val arr = JSONArray()
        for (tier in ALL_TIERS) {
            arr.put(JSONObject().apply {
                put("id", tier.id)
                put("label", tier.label)
                put("width", tier.width)
                put("height", tier.height)
                put("supported", tier.id == "720p" || tier.id == "1080p")
                put("maxFps", tier.defaultMaxFps)
                put("requiresHighSpeedUsb", tier.requiresHighSpeedUsb)
                put("unsupportedReason", JSONObject.NULL)
            })
        }
        return JSONObject().apply {
            put("deviceModel", Build.MODEL ?: "Android")
            put("manufacturer", Build.MANUFACTURER ?: "Android")
            put("androidVersion", Build.VERSION.RELEASE ?: "")
            put("activeLens", "back")
            put("activeResolution", activeResolutionId)
            put("activeAspectRatio", activeAspectRatio)
            put("manualRotation", manualRotationDeg)
            put("maxSensorVideoResolution", "1920×1080")
            put("torchAvailable", false)
            put("torchEnabled", false)
            put("minZoom", minZoomRatio.toDouble())
            put("maxZoom", maxZoomRatio.toDouble())
            put("zoomRatio", currentZoomRatio.toDouble())
            put("resolutions", arr)
        }
    }

    fun stop() {
        orientationListener?.disable()
        orientationListener = null
        mainHandler.post {
            cameraProvider?.unbindAll()
            previewSurface?.release()
            previewSurface = null
            textureEntry?.release()
            textureEntry = null
        }
        analysisExecutor.shutdownNow()
        encodeExecutor.shutdownNow()
    }
}
