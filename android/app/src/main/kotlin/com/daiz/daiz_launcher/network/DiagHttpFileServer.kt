package com.daiz.daiz_launcher.network

import android.content.Context
import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.File
import java.io.IOException
import java.net.BindException
import java.net.Inet4Address
import java.net.InetSocketAddress
import java.net.NetworkInterface
import java.net.ServerSocket
import java.net.Socket
import java.net.SocketException
import java.net.URLDecoder
import java.net.URLEncoder
import java.nio.charset.StandardCharsets
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * 只读 HTTP 文件服务：仅暴露应用外部目录下的 CAN 诊断导出包，供同一局域网浏览器下载。
 */
class DiagHttpFileServer(context: Context) {
    companion object {
        const val PORT = 8765
        const val EXPORT_DIR = "nwd_export"
        private const val MAX_HEADER_BYTES = 8 * 1024
        private const val BUFFER_SIZE = 16 * 1024
        private const val REQUEST_TIMEOUT_MS = 15_000
        private const val TRANSFER_TIMEOUT_MS = 120_000
    }

    private val appContext = context.applicationContext
    private val running = AtomicBoolean(false)
    private val lock = Any()

    @Volatile
    private var serverSocket: ServerSocket? = null

    @Volatile
    private var acceptThread: Thread? = null

    @Volatile
    private var clientExecutor = newClientExecutor()

    @Volatile
    private var lastError: String = ""

    fun start(): Map<String, Any?> {
        synchronized(lock) {
            if (running.get() && serverSocket?.isClosed == false) {
                lastError = ""
                return statusLocked()
            }
            stopLocked()
            val root = exportDir()
            if (root == null) {
                lastError = "外部存储不可用，无法启动 HTTP 传输服务"
                return statusLocked()
            }
            if (!root.isDirectory && !root.mkdirs()) {
                lastError = "无法创建诊断目录：${root.absolutePath}"
                return statusLocked()
            }
            return try {
                val socket = ServerSocket()
                socket.reuseAddress = true
                socket.bind(InetSocketAddress("0.0.0.0", PORT))
                serverSocket = socket
                clientExecutor = newClientExecutor()
                running.set(true)
                lastError = ""
                val thread = Thread({ acceptLoop(socket) }, "daiz-diag-http-accept")
                thread.isDaemon = true
                acceptThread = thread
                thread.start()
                statusLocked()
            } catch (e: BindException) {
                lastError = "端口 $PORT 已被占用，无法启动 HTTP 传输服务"
                stopLocked()
                statusLocked()
            } catch (e: Throwable) {
                lastError = e.message?.takeIf { it.isNotBlank() }
                    ?: "启动 HTTP 传输服务失败（${e.javaClass.simpleName}）"
                stopLocked()
                statusLocked()
            }
        }
    }

    fun stop(): Map<String, Any?> {
        synchronized(lock) {
            stopLocked()
            lastError = ""
            return statusLocked()
        }
    }

    fun status(): Map<String, Any?> {
        synchronized(lock) {
            return statusLocked()
        }
    }

    private fun stopLocked() {
        running.set(false)
        try {
            serverSocket?.close()
        } catch (_: Throwable) {
        }
        serverSocket = null
        try {
            acceptThread?.interrupt()
        } catch (_: Throwable) {
        }
        acceptThread = null
        try {
            clientExecutor.shutdownNow()
        } catch (_: Throwable) {
        }
    }

    private fun statusLocked(): Map<String, Any?> {
        val root = exportDir()
        val urls = lanUrls()
        return mapOf(
            "running" to running.get(),
            "port" to PORT,
            "urls" to urls,
            "rootPath" to (root?.absolutePath ?: ""),
            "error" to lastError,
        )
    }

    private fun exportDir(): File? {
        val external = appContext.getExternalFilesDir(null) ?: return null
        return File(external, EXPORT_DIR)
    }

    private fun lanUrls(): List<String> {
        return lanIpv4Addresses().map { ip -> "http://$ip:$PORT" }
    }

    private fun lanIpv4Addresses(): List<String> {
        val result = linkedSetOf<String>()
        try {
            val interfaces = NetworkInterface.getNetworkInterfaces() ?: return emptyList()
            for (nif in interfaces) {
                try {
                    if (!nif.isUp || nif.isLoopback) continue
                } catch (_: Throwable) {
                    continue
                }
                val addresses = nif.inetAddresses ?: continue
                for (addr in addresses) {
                    if (addr is Inet4Address &&
                        !addr.isLoopbackAddress &&
                        !addr.isAnyLocalAddress &&
                        !addr.isMulticastAddress
                    ) {
                        val host = addr.hostAddress ?: continue
                        if (host.isNotBlank()) result.add(host)
                    }
                }
            }
        } catch (_: Throwable) {
        }
        return result.toList()
    }

    private fun acceptLoop(socket: ServerSocket) {
        while (running.get()) {
            val client = try {
                socket.accept()
            } catch (_: SocketException) {
                break
            } catch (_: IOException) {
                if (!running.get()) break
                continue
            }
            try {
                clientExecutor.execute { handleClient(client) }
            } catch (_: Throwable) {
                closeQuietly(client)
            }
        }
    }

    private fun handleClient(client: Socket) {
        try {
            client.soTimeout = REQUEST_TIMEOUT_MS
            client.tcpNoDelay = true
            val input = BufferedInputStream(client.getInputStream())
            val output = BufferedOutputStream(client.getOutputStream())
            val request = readRequest(input) ?: run {
                writeText(output, 400, "text/plain; charset=utf-8", "Bad Request", headOnly = false)
                return
            }
            client.soTimeout = TRANSFER_TIMEOUT_MS
            dispatch(request, output)
        } catch (_: Throwable) {
        } finally {
            closeQuietly(client)
        }
    }

    private fun dispatch(request: HttpRequest, output: BufferedOutputStream) {
        val method = request.method.uppercase(Locale.US)
        if (method != "GET" && method != "HEAD") {
            writeText(output, 405, "text/plain; charset=utf-8", "Method Not Allowed", headOnly = false)
            return
        }
        val headOnly = method == "HEAD"
        val path = request.path
        when {
            path == "/" || path == "/index.html" -> writeIndex(output, headOnly)
            path.startsWith("/download/") -> {
                val rawName = path.removePrefix("/download/")
                serveDownload(rawName, output, headOnly)
            }
            else -> writeText(output, 404, "text/plain; charset=utf-8", "Not Found", headOnly)
        }
    }

    private fun writeIndex(output: BufferedOutputStream, headOnly: Boolean) {
        val root = exportDir()
        val files = listExportFiles(root)
        val html = buildIndexHtml(root, files)
        writeText(output, 200, "text/html; charset=utf-8", html, headOnly)
    }

    private fun serveDownload(rawName: String, output: BufferedOutputStream, headOnly: Boolean) {
        val decoded = try {
            URLDecoder.decode(rawName, StandardCharsets.UTF_8.name())
        } catch (_: Throwable) {
            writeText(output, 400, "text/plain; charset=utf-8", "Bad Request", headOnly)
            return
        }
        val file = resolveSafeFile(decoded)
        if (file == null) {
            writeText(output, 403, "text/plain; charset=utf-8", "Forbidden", headOnly)
            return
        }
        if (!file.isFile) {
            writeText(output, 404, "text/plain; charset=utf-8", "Not Found", headOnly)
            return
        }
        val length = file.length()
        val headers = buildString {
            append("HTTP/1.1 200 OK\r\n")
            append("Content-Type: application/octet-stream\r\n")
            append("Content-Length: $length\r\n")
            append("Content-Disposition: ${contentDisposition(file.name)}\r\n")
            append("Cache-Control: no-store\r\n")
            append("Connection: close\r\n")
            append("\r\n")
        }
        output.write(headers.toByteArray(StandardCharsets.US_ASCII))
        if (!headOnly) {
            file.inputStream().use { input ->
                val buffer = ByteArray(BUFFER_SIZE)
                while (true) {
                    val read = input.read(buffer)
                    if (read <= 0) break
                    output.write(buffer, 0, read)
                }
            }
        }
        output.flush()
    }

    private fun resolveSafeFile(name: String): File? {
        if (name.isBlank()) return null
        if (name.contains('/') || name.contains('\\') || name.contains("..")) return null
        val root = exportDir()?.canonicalFile ?: return null
        val target = File(root, name).canonicalFile
        val rootPath = root.path
        val targetPath = target.path
        if (targetPath != rootPath && !targetPath.startsWith(rootPath + File.separator)) {
            return null
        }
        return target
    }

    private fun listExportFiles(root: File?): List<File> {
        if (root == null || !root.isDirectory) return emptyList()
        return root.listFiles()
            ?.filter { it.isFile && !it.name.endsWith(".tmp") }
            ?.sortedByDescending { it.lastModified() }
            ?: emptyList()
    }

    private fun buildIndexHtml(root: File?, files: List<File>): String {
        val formatter = SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.CHINA)
        val rows = if (files.isEmpty()) {
            """<p class="hint">当前目录还没有诊断数据包。请先在车机设置中打开「CAN 诊断详情」，点击「导出分析包」后再刷新本页。</p>"""
        } else {
            buildString {
                append("<table><thead><tr><th>文件名</th><th>大小</th><th>修改时间</th><th></th></tr></thead><tbody>")
                for (file in files) {
                    val encoded = urlEncode(file.name)
                    append("<tr>")
                    append("<td>").append(escapeHtml(file.name)).append("</td>")
                    append("<td>").append(formatSize(file.length())).append("</td>")
                    append("<td>").append(escapeHtml(formatter.format(Date(file.lastModified())))).append("</td>")
                    append("<td><a href=\"/download/").append(encoded).append("\">下载</a></td>")
                    append("</tr>")
                }
                append("</tbody></table>")
            }
        }
        val pathText = escapeHtml(root?.absolutePath ?: "诊断目录不可用")
        return """
            <!DOCTYPE html>
            <html lang="zh-CN">
            <head>
              <meta charset="utf-8"/>
              <meta name="viewport" content="width=device-width, initial-scale=1"/>
              <title>DaiZ CAN 诊断文件</title>
              <style>
                body { font-family: sans-serif; background:#0b1220; color:#e5eefc; margin:24px; }
                h1 { font-size:22px; margin:0 0 8px; }
                .meta, .hint { color:#9fb0c9; font-size:14px; line-height:1.5; }
                table { width:100%; border-collapse:collapse; margin-top:16px; }
                th, td { text-align:left; padding:10px 8px; border-bottom:1px solid #243044; }
                a { color:#38bdf8; text-decoration:none; }
              </style>
            </head>
            <body>
              <h1>CAN 诊断数据包</h1>
              <p class="meta">只读目录：$pathText</p>
              $rows
            </body>
            </html>
        """.trimIndent()
    }

    private fun readRequest(input: BufferedInputStream): HttpRequest? {
        val headerBytes = ByteArray(MAX_HEADER_BYTES)
        var count = 0
        var matched = 0
        val delimiter = byteArrayOf(0x0d, 0x0a, 0x0d, 0x0a)
        while (count < MAX_HEADER_BYTES) {
            val next = input.read()
            if (next < 0) return null
            headerBytes[count] = next.toByte()
            count++
            matched = if (next.toByte() == delimiter[matched]) matched + 1 else if (next == 0x0d) 1 else 0
            if (matched == 4) break
        }
        if (matched != 4) return null
        val headerText = String(headerBytes, 0, count, StandardCharsets.ISO_8859_1)
        val requestLine = headerText.lineSequence().firstOrNull()?.trim().orEmpty()
        val parts = requestLine.split(' ')
        if (parts.size < 2) return null
        val method = parts[0]
        val rawTarget = parts[1]
        val path = normalizePath(rawTarget) ?: return null
        return HttpRequest(method, path)
    }

    private fun normalizePath(rawTarget: String): String? {
        var target = rawTarget.trim()
        if (target.startsWith("http://") || target.startsWith("https://")) {
            val schemeIdx = target.indexOf("://")
            val slashIdx = target.indexOf('/', schemeIdx + 3)
            target = if (slashIdx >= 0) target.substring(slashIdx) else "/"
        }
        val queryIdx = target.indexOf('?')
        if (queryIdx >= 0) target = target.substring(0, queryIdx)
        if (!target.startsWith("/")) return null
        if (target.contains("..")) return null
        return target
    }

    private fun writeText(
        output: BufferedOutputStream,
        status: Int,
        contentType: String,
        body: String,
        headOnly: Boolean,
    ) {
        val bytes = body.toByteArray(StandardCharsets.UTF_8)
        val reason = when (status) {
            200 -> "OK"
            400 -> "Bad Request"
            403 -> "Forbidden"
            404 -> "Not Found"
            405 -> "Method Not Allowed"
            else -> "Error"
        }
        val headers = buildString {
            append("HTTP/1.1 $status $reason\r\n")
            append("Content-Type: $contentType\r\n")
            append("Content-Length: ${bytes.size}\r\n")
            append("Cache-Control: no-store\r\n")
            append("Connection: close\r\n")
            append("\r\n")
        }
        output.write(headers.toByteArray(StandardCharsets.US_ASCII))
        if (!headOnly) {
            output.write(bytes)
        }
        output.flush()
    }

    private fun contentDisposition(fileName: String): String {
        val ascii = fileName.map { ch ->
            if (ch.code in 32..126 && ch != '"' && ch != '\\') ch else '_'
        }.joinToString("")
        val encoded = urlEncode(fileName)
        return "attachment; filename=\"$ascii\"; filename*=UTF-8''$encoded"
    }

    private fun urlEncode(value: String): String {
        return URLEncoder.encode(value, StandardCharsets.UTF_8.name()).replace("+", "%20")
    }

    private fun escapeHtml(value: String): String {
        return value
            .replace("&", "&amp;")
            .replace("<", "&lt;")
            .replace(">", "&gt;")
            .replace("\"", "&quot;")
    }

    private fun formatSize(bytes: Long): String {
        if (bytes < 1024) return "$bytes B"
        val kb = bytes / 1024.0
        if (kb < 1024) return String.format(Locale.US, "%.1f KB", kb)
        val mb = kb / 1024.0
        if (mb < 1024) return String.format(Locale.US, "%.1f MB", mb)
        return String.format(Locale.US, "%.2f GB", mb / 1024.0)
    }

    private fun closeQuietly(socket: Socket) {
        try {
            socket.close()
        } catch (_: Throwable) {
        }
    }

    private fun newClientExecutor() = Executors.newFixedThreadPool(2) { runnable ->
        Thread(runnable, "daiz-diag-http-client").apply { isDaemon = true }
    }

    private data class HttpRequest(
        val method: String,
        val path: String,
    )
}
