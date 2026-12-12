package com.streamcam.studio

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import androidx.core.content.ContextCompat
import org.json.JSONObject
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.abs
import kotlin.math.sqrt

/**
 * Captura audio en vivo del micrófono del teléfono (48 kHz, Mono, PCM 16-bit)
 * con cálculo de nivel RMS en tiempo real y distribución streaming HTTP WAV/PCM.
 */
class AudioStreamEngine(private val context: Context) {
    companion object {
        const val SAMPLE_RATE = 48000
        const val CHANNELS = 1
        const val BITS_PER_SAMPLE = 16
    }

    private val running = AtomicBoolean(false)
    private var captureThread: Thread? = null
    private var audioRecord: AudioRecord? = null

    private val listeners = CopyOnWriteArrayList<(ByteArray) -> Unit>()

    @Volatile
    var muted: Boolean = false
        private set

    @Volatile
    var gain: Float = 1.0f
        private set

    @Volatile
    var currentLevel: Float = 0.0f
        private set

    @Volatile
    var permissionGranted: Boolean = false
        private set

    fun addAudioListener(listener: (ByteArray) -> Unit) {
        listeners.add(listener)
    }

    fun removeAudioListener(listener: (ByteArray) -> Unit) {
        listeners.remove(listener)
    }

    fun hasAudioPermission(): Boolean {
        val ok = ContextCompat.checkSelfPermission(context, Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED
        permissionGranted = ok
        return ok
    }

    fun startIfPermitted(): Boolean {
        if (!hasAudioPermission()) return false
        if (!running.compareAndSet(false, true)) return true

        val minBuf = AudioRecord.getMinBufferSize(
            SAMPLE_RATE,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT
        ).coerceAtLeast(1920)

        val record = try {
            AudioRecord(
                MediaRecorder.AudioSource.VOICE_COMMUNICATION,
                SAMPLE_RATE,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
                minBuf
            )
        } catch (_: SecurityException) {
            running.set(false)
            return false
        } catch (_: Exception) {
            running.set(false)
            return false
        }

        if (record.state != AudioRecord.STATE_INITIALIZED) {
            record.release()
            running.set(false)
            return false
        }

        audioRecord = record
        val thread = Thread({
            // Bloque de 10 ms (480 muestras * 2 bytes = 960 bytes a 48 kHz) para latencia ultrabaja
            val chunkBytes = 960
            val readBuf = ByteArray(chunkBytes)
            try {
                record.startRecording()
                while (running.get()) {
                    val read = record.read(readBuf, 0, readBuf.size)
                    if (read <= 0) continue

                    val outChunk = ByteArray(read)
                    if (muted) {
                        currentLevel = 0f
                    } else {
                        val g = gain
                        var sumSq = 0.0
                        val sampleCount = read / 2
                        var i = 0
                        while (i + 1 < read) {
                            val lo = readBuf[i].toInt() and 0xFF
                            val hi = readBuf[i + 1].toInt()
                            val rawSample = (hi shl 8) or lo
                            val scaled = (rawSample * g).toInt().coerceIn(-32768, 32767)
                            outChunk[i] = (scaled and 0xFF).toByte()
                            outChunk[i + 1] = ((scaled shr 8) and 0xFF).toByte()
                            val norm = abs(scaled) / 32768.0
                            sumSq += norm * norm
                            i += 2
                        }
                        val rms = if (sampleCount > 0) sqrt(sumSq / sampleCount).toFloat() else 0f
                        currentLevel = (rms * 3.2f).coerceIn(0f, 1f)
                    }

                    if (listeners.isNotEmpty()) {
                        for (listener in listeners) {
                            listener(outChunk)
                        }
                    }
                }
            } catch (_: Exception) {
            } finally {
                runCatching { record.stop() }
                runCatching { record.release() }
                currentLevel = 0f
            }
        }, "StreamCam-AudioCap").apply {
            priority = Thread.MAX_PRIORITY
            start()
        }
        captureThread = thread
        return true
    }

    fun setMuted(value: Boolean): JSONObject {
        muted = value
        if (muted) currentLevel = 0f
        return getAudioStatusJson()
    }

    fun setGain(value: Float): JSONObject {
        gain = value.coerceIn(0.0f, 2.5f)
        return getAudioStatusJson()
    }

    fun getAudioStatusJson(): JSONObject {
        return JSONObject().apply {
            put("available", hasAudioPermission())
            put("active", running.get())
            put("muted", muted)
            put("gain", gain.toDouble())
            put("level", currentLevel.toDouble())
            put("sampleRate", SAMPLE_RATE)
            put("channels", CHANNELS)
        }
    }

    /**
     * Genera encabezado WAV streaming estándar (tamaño indeterminado 0x7FFFFFFF)
     * para reproducción directa desde navegadores / WebView2 / FFmpeg / OBS.
     */
    fun buildStreamingWavHeader(): ByteArray {
        val byteRate = SAMPLE_RATE * CHANNELS * (BITS_PER_SAMPLE / 8)
        val blockAlign = CHANNELS * (BITS_PER_SAMPLE / 8)
        val dataSize = 0x7FFF0000
        val riffSize = dataSize + 36
        val buf = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
        buf.put("RIFF".toByteArray(Charsets.US_ASCII))
        buf.putInt(riffSize)
        buf.put("WAVE".toByteArray(Charsets.US_ASCII))
        buf.put("fmt ".toByteArray(Charsets.US_ASCII))
        buf.putInt(16) // PCM chunk size
        buf.putShort(1) // AudioFormat = 1 (PCM)
        buf.putShort(CHANNELS.toShort())
        buf.putInt(SAMPLE_RATE)
        buf.putInt(byteRate)
        buf.putShort(blockAlign.toShort())
        buf.putShort(BITS_PER_SAMPLE.toShort())
        buf.put("data".toByteArray(Charsets.US_ASCII))
        buf.putInt(dataSize)
        return buf.array()
    }

    fun stop() {
        running.set(false)
        captureThread?.interrupt()
        captureThread = null
        audioRecord = null
        listeners.clear()
    }
}
