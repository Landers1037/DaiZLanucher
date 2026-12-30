package com.daiz.daiz_launcher.update

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.Log
import androidx.core.content.FileProvider
import com.daiz.daiz_launcher.apps.ActivityLaunch
import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
import java.net.HttpURLConnection
import java.net.InetAddress
import java.net.Socket
import java.net.URL
import java.security.SecureRandom
import java.security.cert.X509Certificate
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
import java.util.concurrent.atomic.AtomicReference
import javax.net.ssl.HostnameVerifier
import javax.net.ssl.HttpsURLConnection
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLException
import javax.net.ssl.SSLSocket
import javax.net.ssl.SSLSocketFactory
import javax.net.ssl.TrustManager
import javax.net.ssl.X509TrustManager

/**
 * 从固定地址多线程下载更新 APK，并拉起系统安装界面。
 * 车机证书环境不稳定，下载时忽略 SSL 校验。
 */
class ApkUpdateManager(context: Context) {
    private val appContext = context.applicationContext
    private val launchContext = context
    private val downloading = AtomicBoolean(false)
    private val handshakeLock = Any()

    fun isDownloading(): Boolean = downloading.get()

    fun download(onProgress: (received: Long, total: Long) -> Unit): String {
        if (!downloading.compareAndSet(false, true)) {
            throw IOException("正在下载更新包")
        }
        try {
            val dir = File(appContext.cacheDir, UPDATE_DIR)
            if (!dir.exists() && !dir.mkdirs()) {
                throw IOException("无法创建下载目录")
            }
            val target = File(dir, UPDATE_FILE)
            if (target.exists()) {
                target.delete()
            }

            try {
                downloadOnce(target, onProgress, allowMultiThread = true)
            } catch (error: Exception) {
                Log.w(TAG, "multi-thread download failed, fallback to single connection", error)
                if (target.exists()) {
                    target.delete()
                }
                downloadOnce(target, onProgress, allowMultiThread = false)
            }

            if (!target.exists() || target.length() <= 0L) {
                throw IOException("更新包下载失败")
            }
            if (!looksLikeApk(target)) {
                target.delete()
                throw IOException("下载内容不是有效的安装包")
            }
            onProgress(target.length(), target.length())
            return target.absolutePath
        } catch (error: Exception) {
            Log.e(TAG, "update download failed", error)
            throw IOException(friendlyDownloadError(error), error)
        } finally {
            downloading.set(false)
        }
    }

    fun installDownloadedApk(): Boolean {
        val apk = File(File(appContext.cacheDir, UPDATE_DIR), UPDATE_FILE)
        if (!apk.exists() || apk.length() <= 0L) {
            Log.w(TAG, "install skipped, apk missing")
            return false
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !appContext.packageManager.canRequestPackageInstalls()
        ) {
            val settingsIntent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES).apply {
                data = Uri.parse("package:${appContext.packageName}")
            }
            ActivityLaunch.start(launchContext, settingsIntent)
            return false
        }

        val uri = FileProvider.getUriForFile(appContext, FILE_PROVIDER_AUTHORITY, apk)
        val viewIntent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, APK_MIME)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        grantUriToResolvers(viewIntent, uri)
        if (ActivityLaunch.start(launchContext, viewIntent)) {
            return true
        }

        @Suppress("DEPRECATION")
        val installIntent = Intent(Intent.ACTION_INSTALL_PACKAGE).apply {
            data = uri
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            putExtra(Intent.EXTRA_NOT_UNKNOWN_SOURCE, true)
            putExtra(Intent.EXTRA_RETURN_RESULT, false)
        }
        grantUriToResolvers(installIntent, uri)
        return ActivityLaunch.start(launchContext, installIntent)
    }

    private fun downloadOnce(
        target: File,
        onProgress: (received: Long, total: Long) -> Unit,
        allowMultiThread: Boolean,
    ) {
        val probe = retry("probe") { probe(UPDATE_URL) }
        onProgress(0L, probe.contentLength)
        if (allowMultiThread && probe.supportsRange && probe.contentLength > 0L) {
            downloadRanged(probe.finalUrl, target, probe.contentLength, onProgress)
        } else {
            retry("single") {
                if (target.exists()) {
                    target.delete()
                }
                downloadSingle(probe.finalUrl, target, probe.contentLength, onProgress)
            }
        }

        if (probe.contentLength > 0L && target.length() != probe.contentLength) {
            throw IOException("更新包大小不完整")
        }
    }

    private fun grantUriToResolvers(intent: Intent, uri: Uri) {
        val flags = PackageManager.MATCH_DEFAULT_ONLY
        val resolvers = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            appContext.packageManager.queryIntentActivities(
                intent,
                PackageManager.ResolveInfoFlags.of(flags.toLong()),
            )
        } else {
            @Suppress("DEPRECATION")
            appContext.packageManager.queryIntentActivities(intent, flags)
        }
        for (info in resolvers) {
            val packageName = info.activityInfo?.packageName ?: continue
            appContext.grantUriPermission(packageName, uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
    }

    private fun probe(url: String): ProbeResult {
        var headUrl = url
        var headLength = -1L
        var headError: Exception? = null
        try {
            openFollowingRedirects(url, "HEAD", null).useConnection { conn, finalUrl ->
                val code = conn.responseCode
                if (code in 200..299) {
                    headUrl = finalUrl
                    headLength = conn.contentLengthLongCompat()
                }
            }
        } catch (error: Exception) {
            headError = error
            Log.w(TAG, "HEAD probe failed", error)
        }

        try {
            openFollowingRedirects(headUrl, "GET", "bytes=0-0").useConnection { conn, finalUrl ->
                val code = conn.responseCode
                if (code == HttpURLConnection.HTTP_PARTIAL) {
                    drainQuietly(conn)
                    val total = parseContentRangeTotal(conn.getHeaderField("Content-Range"))
                        .takeIf { it > 0L } ?: headLength
                    return ProbeResult(finalUrl, total, total > 0L)
                }
                if (code in 200..299) {
                    drainQuietly(conn)
                    val length = conn.contentLengthLongCompat().takeIf { it > 0L } ?: headLength
                    return ProbeResult(finalUrl, length, false)
                }
                if (headLength > 0L) {
                    return ProbeResult(headUrl, headLength, false)
                }
                throw IOException("无法获取更新包信息（HTTP $code）")
            }
        } catch (error: Exception) {
            if (headLength > 0L) {
                Log.w(TAG, "Range probe failed, fallback to single download", error)
                return ProbeResult(headUrl, headLength, false)
            }
            if (headError != null) {
                error.addSuppressed(headError)
            }
            throw error
        }
    }

    private fun downloadRanged(
        url: String,
        target: File,
        total: Long,
        onProgress: (received: Long, total: Long) -> Unit,
    ) {
        RandomAccessFile(target, "rw").use { raf ->
            raf.setLength(total)
        }

        val received = AtomicLong(0L)
        val failed = AtomicBoolean(false)
        val firstError = AtomicReference<Exception?>(null)
        val lastEmitAt = AtomicLong(0L)
        val workers = THREAD_COUNT.coerceAtMost(((total + MIN_PART_SIZE - 1) / MIN_PART_SIZE).toInt().coerceAtLeast(1))
        val partSize = (total + workers - 1) / workers
        val pool = Executors.newFixedThreadPool(workers)
        try {
            val futures = (0 until workers).map { index ->
                val start = index * partSize
                val end = minOf(total - 1, start + partSize - 1)
                pool.submit {
                    if (start > end) return@submit
                    val partReceived = AtomicLong(0L)
                    try {
                        retry("part-$index") {
                            val already = partReceived.getAndSet(0L)
                            if (already > 0L) {
                                received.addAndGet(-already)
                            }
                            downloadPart(url, target, start, end, failed) { delta ->
                                partReceived.addAndGet(delta)
                                val nowReceived = received.addAndGet(delta)
                                emitProgress(nowReceived, total, lastEmitAt, onProgress)
                            }
                        }
                    } catch (error: Exception) {
                        failed.set(true)
                        firstError.compareAndSet(null, error)
                    }
                }
            }
            try {
                futures.forEach { it.get() }
            } catch (error: Exception) {
                val cause = error.cause
                if (cause is Exception) throw cause
                throw error
            }
        } finally {
            pool.shutdownNow()
        }

        firstError.get()?.let { throw it }
        if (received.get() != total) {
            throw IOException("更新包下载不完整")
        }
        onProgress(total, total)
    }

    private fun downloadPart(
        url: String,
        target: File,
        start: Long,
        end: Long,
        failed: AtomicBoolean,
        onBytes: (Long) -> Unit,
    ) {
        openFollowingRedirects(url, "GET", "bytes=$start-$end").useConnection { conn, _ ->
            val code = conn.responseCode
            if (code != HttpURLConnection.HTTP_PARTIAL) {
                throw IOException("分片下载失败（HTTP $code）")
            }
            RandomAccessFile(target, "rw").use { raf ->
                raf.seek(start)
                conn.inputStream.use { input ->
                    val buffer = ByteArray(BUFFER_SIZE)
                    var remaining = end - start + 1
                    while (remaining > 0L) {
                        if (failed.get()) {
                            throw IOException("下载已中断")
                        }
                        val read = input.read(buffer, 0, minOf(buffer.size.toLong(), remaining).toInt())
                        if (read <= 0) break
                        raf.write(buffer, 0, read)
                        remaining -= read.toLong()
                        onBytes(read.toLong())
                    }
                    if (remaining > 0L) {
                        throw IOException("分片下载不完整")
                    }
                }
            }
        }
    }

    private fun downloadSingle(
        url: String,
        target: File,
        expectedTotal: Long,
        onProgress: (received: Long, total: Long) -> Unit,
    ) {
        val lastEmitAt = AtomicLong(0L)
        openFollowingRedirects(url, "GET", null).useConnection { conn, _ ->
            val code = conn.responseCode
            if (code !in 200..299) {
                throw IOException("下载失败（HTTP $code）")
            }
            val total = conn.contentLengthLongCompat().takeIf { it > 0L } ?: expectedTotal
            var received = 0L
            target.outputStream().use { output ->
                conn.inputStream.use { input ->
                    val buffer = ByteArray(BUFFER_SIZE)
                    while (true) {
                        val read = input.read(buffer)
                        if (read <= 0) break
                        output.write(buffer, 0, read)
                        received += read.toLong()
                        emitProgress(received, total, lastEmitAt, onProgress)
                    }
                }
            }
            onProgress(received, if (total > 0L) total else received)
        }
    }

    private fun emitProgress(
        received: Long,
        total: Long,
        lastEmitAt: AtomicLong,
        onProgress: (received: Long, total: Long) -> Unit,
    ) {
        val now = System.currentTimeMillis()
        val previous = lastEmitAt.get()
        if (received < total && now - previous < PROGRESS_INTERVAL_MS) {
            return
        }
        if (lastEmitAt.compareAndSet(previous, now) || received >= total) {
            onProgress(received, total)
        }
    }

    private fun openFollowingRedirects(url: String, method: String, range: String?): OpenedConnection {
        var current = url
        repeat(MAX_REDIRECTS) {
            val conn = openRaw(current, method, range)
            val code = try {
                synchronized(handshakeLock) {
                    conn.connect()
                    conn.responseCode
                }
            } catch (error: Exception) {
                conn.disconnect()
                throw error
            }
            if (code in 300..399) {
                val location = conn.getHeaderField("Location")
                drainQuietly(conn)
                conn.disconnect()
                if (location.isNullOrBlank()) {
                    throw IOException("重定向缺少地址")
                }
                current = URL(URL(current), location).toString()
            } else {
                return OpenedConnection(conn, current)
            }
        }
        throw IOException("重定向次数过多")
    }

    private fun openRaw(url: String, method: String, range: String?): HttpURLConnection {
        val conn = URL(url).openConnection() as HttpURLConnection
        if (conn is HttpsURLConnection) {
            conn.sslSocketFactory = insecureSslSocketFactory
            conn.hostnameVerifier = TRUST_ALL_HOSTS
        }
        conn.requestMethod = method
        conn.connectTimeout = CONNECT_TIMEOUT_MS
        conn.readTimeout = READ_TIMEOUT_MS
        conn.instanceFollowRedirects = false
        conn.useCaches = false
        conn.setRequestProperty("User-Agent", USER_AGENT)
        conn.setRequestProperty("Accept", "*/*")
        conn.setRequestProperty("Accept-Encoding", "identity")
        conn.setRequestProperty("Connection", "close")
        if (!range.isNullOrBlank()) {
            conn.setRequestProperty("Range", range)
        }
        return conn
    }

    private fun looksLikeApk(file: File): Boolean {
        file.inputStream().use { input ->
            val header = ByteArray(4)
            val read = input.read(header)
            return read == 4 &&
                header[0] == 0x50.toByte() &&
                header[1] == 0x4B.toByte() &&
                header[2] == 0x03.toByte() &&
                header[3] == 0x04.toByte()
        }
    }

    private fun parseContentRangeTotal(value: String?): Long {
        if (value.isNullOrBlank()) return -1L
        val slash = value.lastIndexOf('/')
        if (slash < 0 || slash == value.lastIndex) return -1L
        return value.substring(slash + 1).trim().toLongOrNull() ?: -1L
    }

    private fun HttpURLConnection.contentLengthLongCompat(): Long {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            contentLengthLong
        } else {
            @Suppress("DEPRECATION")
            contentLength.toLong()
        }
    }

    private fun drainQuietly(conn: HttpURLConnection) {
        try {
            val stream = if (conn.responseCode >= 400) conn.errorStream else conn.inputStream
            stream?.use { input ->
                val buffer = ByteArray(1024)
                while (input.read(buffer) > 0) {
                    // Drain leftover bytes so the socket can close cleanly.
                }
            }
        } catch (_: Exception) {
        }
    }

    private inline fun <T> OpenedConnection.useConnection(block: (HttpURLConnection, String) -> T): T {
        try {
            return block(connection, finalUrl)
        } finally {
            connection.disconnect()
        }
    }

    private fun <T> retry(label: String, block: () -> T): T {
        var lastError: Exception? = null
        repeat(MAX_ATTEMPTS) { attempt ->
            try {
                return block()
            } catch (error: Exception) {
                lastError = error
                Log.w(TAG, "$label attempt ${attempt + 1} failed", error)
                if (attempt == MAX_ATTEMPTS - 1 || !isRetryable(error)) {
                    throw error
                }
                try {
                    Thread.sleep(RETRY_DELAY_MS * (attempt + 1))
                } catch (_: InterruptedException) {
                    Thread.currentThread().interrupt()
                    throw error
                }
            }
        }
        throw lastError ?: IOException("下载更新包失败")
    }

    private fun isRetryable(error: Throwable): Boolean {
        var current: Throwable? = error
        while (current != null) {
            if (current is SSLException || current is IOException) {
                val message = current.message.orEmpty()
                if (message.contains("HTTP 4") &&
                    !message.contains("HTTP 408") &&
                    !message.contains("HTTP 429")
                ) {
                    return false
                }
                if (message.contains("不是有效的安装包") || message.contains("正在下载更新包")) {
                    return false
                }
                return true
            }
            current = current.cause
        }
        return false
    }

    private fun friendlyDownloadError(error: Throwable): String {
        val raw = buildString {
            var current: Throwable? = error
            while (current != null) {
                if (!current.message.isNullOrBlank()) {
                    if (isNotEmpty()) append('\n')
                    append(current.message)
                }
                current = current.cause
            }
        }
        return when {
            raw.contains("BAD_DECRYPT", ignoreCase = true) ||
                raw.contains("BAD_RECORD_MAC", ignoreCase = true) ||
                raw.contains("SSL", ignoreCase = true) ||
                raw.contains("protocol error", ignoreCase = true) ->
                "下载更新包时网络加密连接失败，请重试"
            raw.contains("Unable to resolve host", ignoreCase = true) ||
                raw.contains("UnknownHost", ignoreCase = true) ->
                "无法连接更新服务器，请检查网络"
            raw.contains("timed out", ignoreCase = true) ||
                raw.contains("timeout", ignoreCase = true) ->
                "下载更新包超时，请重试"
            error.message?.startsWith("下载") == true ||
                error.message?.startsWith("无法") == true ||
                error.message?.startsWith("更新") == true ->
                error.message ?: "下载更新包失败"
            else -> "下载更新包失败"
        }
    }

    private data class ProbeResult(
        val finalUrl: String,
        val contentLength: Long,
        val supportsRange: Boolean,
    )

    private data class OpenedConnection(
        val connection: HttpURLConnection,
        val finalUrl: String,
    )

    private class CompatSslSocketFactory(
        private val delegate: SSLSocketFactory,
    ) : SSLSocketFactory() {
        override fun getDefaultCipherSuites(): Array<String> = delegate.defaultCipherSuites

        override fun getSupportedCipherSuites(): Array<String> = delegate.supportedCipherSuites

        override fun createSocket(s: Socket, host: String, port: Int, autoClose: Boolean): Socket {
            return patch(delegate.createSocket(s, host, port, autoClose))
        }

        override fun createSocket(host: String, port: Int): Socket {
            return patch(delegate.createSocket(host, port))
        }

        override fun createSocket(
            host: String,
            port: Int,
            localHost: InetAddress,
            localPort: Int,
        ): Socket {
            return patch(delegate.createSocket(host, port, localHost, localPort))
        }

        override fun createSocket(host: InetAddress, port: Int): Socket {
            return patch(delegate.createSocket(host, port))
        }

        override fun createSocket(
            address: InetAddress,
            port: Int,
            localAddress: InetAddress,
            localPort: Int,
        ): Socket {
            return patch(delegate.createSocket(address, port, localAddress, localPort))
        }

        private fun patch(socket: Socket): Socket {
            if (socket is SSLSocket) {
                val supported = socket.supportedProtocols.toSet()
                val enabled = listOf("TLSv1.2", "TLSv1.1", "TLSv1").filter { supported.contains(it) }
                if (enabled.isNotEmpty()) {
                    socket.enabledProtocols = enabled.toTypedArray()
                }
            }
            return socket
        }
    }

    companion object {
        const val UPDATE_URL = "https://pkg.renj.io/static/app.apk"
        const val FILE_PROVIDER_AUTHORITY = "com.daiz.daiz_launcher.fileprovider"
        private const val TAG = "DaiZUpdate"
        private const val UPDATE_DIR = "updates"
        private const val UPDATE_FILE = "app.apk"
        private const val APK_MIME = "application/vnd.android.package-archive"
        private const val USER_AGENT = "DaiZLauncher-Updater"
        private const val THREAD_COUNT = 4
        private const val MIN_PART_SIZE = 256L * 1024L
        private const val BUFFER_SIZE = 32 * 1024
        private const val CONNECT_TIMEOUT_MS = 20_000
        private const val READ_TIMEOUT_MS = 60_000
        private const val MAX_REDIRECTS = 6
        private const val PROGRESS_INTERVAL_MS = 120L
        private const val MAX_ATTEMPTS = 3
        private const val RETRY_DELAY_MS = 400L

        private val TRUST_ALL_HOSTS = HostnameVerifier { _, _ -> true }

        private val insecureSslSocketFactory by lazy {
            val trustAll = arrayOf<TrustManager>(
                object : X509TrustManager {
                    override fun checkClientTrusted(chain: Array<X509Certificate>, authType: String) {}
                    override fun checkServerTrusted(chain: Array<X509Certificate>, authType: String) {}
                    override fun getAcceptedIssuers(): Array<X509Certificate> = emptyArray()
                },
            )
            val factory = SSLContext.getInstance("TLSv1.2").apply {
                init(null, trustAll, SecureRandom())
            }.socketFactory
            CompatSslSocketFactory(factory)
        }
    }
}
