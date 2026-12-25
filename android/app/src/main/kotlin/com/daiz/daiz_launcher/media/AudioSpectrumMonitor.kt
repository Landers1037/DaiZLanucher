package com.daiz.daiz_launcher.media

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.media.audiofx.Visualizer
import android.os.Handler
import android.os.Looper
import kotlin.math.hypot
import kotlin.math.ln
import kotlin.math.min
import kotlin.math.pow

/**
 * 通过 Visualizer(session 0) 采集全局混音 FFT，聚合为固定数量的归一化频谱柱。
 * 仅在已授权且 Flutter 明确开启采集时工作；失败时静默降级，由上层改用模拟律动。
 */
class AudioSpectrumMonitor(context: Context) {
    companion object {
        const val BAND_COUNT = 28
        private const val TARGET_CAPTURE_SIZE = 512
    }

    private val appContext = context.applicationContext
    private val mainHandler = Handler(Looper.getMainLooper())

    private var visualizer: Visualizer? = null
    private var listener: ((List<Double>) -> Unit)? = null
    private var running = false
    private var lastEmitAtMs = 0L

    fun hasPermission(): Boolean {
        return try {
            appContext.checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
                PackageManager.PERMISSION_GRANTED
        } catch (_: Throwable) {
            false
        }
    }

    fun setListener(callback: ((List<Double>) -> Unit)?) {
        listener = callback
        if (callback == null) {
            stop()
        }
    }

    fun start(): Boolean {
        if (!hasPermission()) {
            stop()
            return false
        }
        if (running && visualizer != null) return true
        stop()
        return try {
            val vis = Visualizer(0)
            val range = Visualizer.getCaptureSizeRange()
            val minSize = range.getOrNull(0) ?: TARGET_CAPTURE_SIZE
            val maxSize = range.getOrNull(1) ?: TARGET_CAPTURE_SIZE
            val captureSize = TARGET_CAPTURE_SIZE.coerceIn(minSize, maxSize)
            if (vis.setCaptureSize(captureSize) != Visualizer.SUCCESS) {
                vis.release()
                return false
            }
            val maxRate = try {
                Visualizer.getMaxCaptureRate()
            } catch (_: Throwable) {
                20000
            }
            val rate = min(maxRate, 20000).coerceAtLeast(10000)
            val status = vis.setDataCaptureListener(
                object : Visualizer.OnDataCaptureListener {
                    override fun onWaveFormDataCapture(
                        visualizer: Visualizer?,
                        waveform: ByteArray?,
                        samplingRate: Int,
                    ) {
                    }

                    override fun onFftDataCapture(
                        visualizer: Visualizer?,
                        fft: ByteArray?,
                        samplingRate: Int,
                    ) {
                        if (fft == null || fft.isEmpty()) return
                        val bands = fftToBands(fft)
                        val now = System.currentTimeMillis()
                        if (now - lastEmitAtMs < 32L) return
                        lastEmitAtMs = now
                        mainHandler.post {
                            listener?.invoke(bands)
                        }
                    }
                },
                rate,
                false,
                true,
            )
            if (status != Visualizer.SUCCESS) {
                vis.release()
                return false
            }
            if (vis.setEnabled(true) != Visualizer.SUCCESS) {
                vis.release()
                return false
            }
            visualizer = vis
            running = true
            true
        } catch (_: Throwable) {
            stop()
            false
        }
    }

    fun stop() {
        running = false
        val vis = visualizer
        visualizer = null
        if (vis == null) return
        try {
            vis.setEnabled(false)
        } catch (_: Throwable) {
        }
        try {
            vis.setDataCaptureListener(null, 0, false, false)
        } catch (_: Throwable) {
        }
        try {
            vis.release()
        } catch (_: Throwable) {
        }
    }

    fun release() {
        listener = null
        stop()
    }

    private fun fftToBands(fft: ByteArray): List<Double> {
        val n = fft.size
        if (n < 4) return List(BAND_COUNT) { 0.0 }

        val magnitudes = FloatArray(n / 2 + 1)
        magnitudes[0] = kotlin.math.abs(fft[0].toInt()).toFloat()
        magnitudes[n / 2] = kotlin.math.abs(fft[1].toInt()).toFloat()
        var k = 1
        while (k < n / 2) {
            val i = k * 2
            if (i + 1 >= n) break
            magnitudes[k] = hypot(fft[i].toDouble(), fft[i + 1].toDouble()).toFloat()
            k += 1
        }

        val usable = magnitudes.size - 1
        val bands = ArrayList<Double>(BAND_COUNT)
        val minBin = 1.0
        val maxBin = usable.toDouble().coerceAtLeast(minBin + 1.0)
        val logMin = ln(minBin)
        val logMax = ln(maxBin)

        for (band in 0 until BAND_COUNT) {
            val t0 = band.toDouble() / BAND_COUNT
            val t1 = (band + 1).toDouble() / BAND_COUNT
            val start = kotlin.math.exp(logMin + (logMax - logMin) * t0).toInt()
                .coerceIn(1, usable)
            val end = kotlin.math.exp(logMin + (logMax - logMin) * t1).toInt()
                .coerceIn(start + 1, usable + 1)
            var sum = 0.0
            var count = 0
            for (i in start until end) {
                sum += magnitudes[i]
                count += 1
            }
            val avg = if (count == 0) 0.0 else sum / count
            // 8-bit FFT 幅度大约落在 0~180，做轻度压缩让柱高更跟手。
            val normalized = (avg / 92.0).coerceIn(0.0, 1.0).pow(0.72)
            bands.add(normalized)
        }

        // 低频略抬、高频略压，让车机小屏上的柱形更像常见频谱仪。
        for (i in bands.indices) {
            val tilt = 1.08 - (i.toDouble() / (BAND_COUNT - 1)) * 0.22
            bands[i] = (bands[i] * tilt).coerceIn(0.0, 1.0)
        }
        return bands
    }
}
