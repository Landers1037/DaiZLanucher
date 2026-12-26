package com.daiz.daiz_launcher.vehicle

import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.channels.FileChannel
import java.util.zip.ZipFile

/**
 * 只读提取 APK / odex / vdex 内 dex 字符串表，用于发现原厂应用实际使用的接口名。
 * 不加载、不执行任何原厂代码。
 */
internal object DexStringScanner {
    private const val HEADER_SIZE = 0x70
    private const val MAX_STRING_BYTES = 200
    private const val MAX_DEX_BYTES = 48L * 1024 * 1024

    /** 返回成功解析的 dex 数量。 */
    fun scanApk(apk: File, onString: (String) -> Unit): Int {
        var count = 0
        ZipFile(apk).use { zip ->
            for (entry in zip.entries()) {
                if (!entry.name.matches(Regex("classes\\d*\\.dex"))) continue
                if (entry.size > MAX_DEX_BYTES) continue
                val bytes = zip.getInputStream(entry).use { it.readBytes() }
                val buffer = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
                if (parseDex(buffer, 0, onString) > 0) count += 1
            }
        }
        return count
    }

    /** 系统应用常被预编译，APK 内没有 dex；此时 dex 内嵌在 odex / vdex 中。 */
    fun scanOatFile(file: File, onString: (String) -> Unit): Int {
        var count = 0
        RandomAccessFile(file, "r").use { raf ->
            if (raf.length() > Int.MAX_VALUE) return 0
            val buffer = raf.channel
                .map(FileChannel.MapMode.READ_ONLY, 0, raf.length())
                .order(ByteOrder.LITTLE_ENDIAN)
            var pos = 0
            while (pos + HEADER_SIZE <= buffer.limit()) {
                val size = if (isDexMagic(buffer, pos)) parseDex(buffer, pos, onString) else 0
                if (size > 0) {
                    count += 1
                    pos += size
                } else {
                    pos += 1
                }
            }
        }
        return count
    }

    private fun isDexMagic(b: ByteBuffer, p: Int): Boolean =
        b.get(p) == 'd'.code.toByte() && b.get(p + 1) == 'e'.code.toByte() &&
            b.get(p + 2) == 'x'.code.toByte() && b.get(p + 3) == '\n'.code.toByte() &&
            b.get(p + 4) == '0'.code.toByte() && b.get(p + 7) == 0.toByte()

    /** 返回 dex 长度；格式不合法时返回 0。 */
    private fun parseDex(b: ByteBuffer, base: Int, onString: (String) -> Unit): Int {
        val available = b.limit() - base
        if (available < HEADER_SIZE || !isDexMagic(b, base)) return 0
        val fileSize = b.getInt(base + 0x20)
        val stringCount = b.getInt(base + 0x38)
        val stringIdsOff = b.getInt(base + 0x3C)
        if (fileSize < HEADER_SIZE || fileSize > available) return 0
        if (stringCount < 0 || stringIdsOff < HEADER_SIZE ||
            stringIdsOff + stringCount.toLong() * 4 > fileSize
        ) {
            return 0
        }

        val end = base + fileSize
        val tmp = ByteArray(MAX_STRING_BYTES)
        for (i in 0 until stringCount) {
            val off = b.getInt(base + stringIdsOff + i * 4)
            if (off < HEADER_SIZE || off >= fileSize) continue
            var p = base + off
            // 跳过 uleb128 编码的字符数
            while (p < end && (b.get(p).toInt() and 0x80) != 0) p += 1
            p += 1
            var n = 0
            var terminated = false
            while (p < end && n < MAX_STRING_BYTES) {
                val c = b.get(p)
                if (c == 0.toByte()) {
                    terminated = true
                    break
                }
                tmp[n++] = c
                p += 1
            }
            if (terminated && n >= 4) onString(String(tmp, 0, n, Charsets.UTF_8))
        }
        return fileSize
    }
}
