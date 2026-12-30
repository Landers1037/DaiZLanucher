package com.daiz.daiz_launcher.debug

import android.content.Context
import android.os.Build
import android.util.Log
import java.io.File
import java.io.FileOutputStream
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * 可开关的本地 DEBUG 日志。开启后写入应用私有目录，方便在车机上直接查看启动失败原因。
 */
object DebugLogger {
    private const val TAG = "DaiZDebug"
    private const val PREFS = "daiz_debug"
    private const val KEY_ENABLED = "enabled"
    private const val DIR_NAME = "debug"
    private const val FILE_NAME = "launch.log"
    private const val ROTATED_NAME = "launch.log.1"
    private const val MAX_BYTES = 512 * 1024

    private val lock = Any()
    private val timeFormat = SimpleDateFormat("yyyy-MM-dd HH:mm:ss.SSS", Locale.CHINA)

    @Volatile
    private var appContext: Context? = null

    @Volatile
    private var enabled = false

    fun init(context: Context) {
        val app = context.applicationContext
        appContext = app
        enabled = app.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getBoolean(KEY_ENABLED, false)
        if (enabled) {
            i(TAG, "logger ready, sdk=${Build.VERSION.SDK_INT}, release=${Build.VERSION.RELEASE}")
        }
    }

    fun isEnabled(): Boolean = enabled

    fun setEnabled(context: Context, value: Boolean) {
        val app = context.applicationContext
        appContext = app
        app.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_ENABLED, value)
            .apply()
        enabled = value
        if (value) {
            i(TAG, "DEBUG 日志已开启, sdk=${Build.VERSION.SDK_INT}, release=${Build.VERSION.RELEASE}")
        } else {
            Log.i(TAG, "DEBUG 日志已关闭")
        }
    }

    fun i(tag: String, message: String) {
        write("I", tag, message, null)
    }

    fun w(tag: String, message: String, error: Throwable? = null) {
        write("W", tag, message, error)
    }

    fun e(tag: String, message: String, error: Throwable? = null) {
        write("E", tag, message, error)
    }

    fun readLogs(): String {
        val dir = logDir() ?: return ""
        synchronized(lock) {
            val rotated = File(dir, ROTATED_NAME)
            val current = File(dir, FILE_NAME)
            val builder = StringBuilder()
            if (rotated.exists()) {
                builder.append(rotated.readText())
                if (builder.isNotEmpty() && !builder.endsWith('\n')) {
                    builder.append('\n')
                }
            }
            if (current.exists()) {
                builder.append(current.readText())
            }
            return builder.toString()
        }
    }

    fun clearLogs() {
        val dir = logDir() ?: return
        synchronized(lock) {
            File(dir, FILE_NAME).delete()
            File(dir, ROTATED_NAME).delete()
        }
        if (enabled) {
            i(TAG, "DEBUG 日志已清空")
        }
    }

    private fun write(level: String, tag: String, message: String, error: Throwable?) {
        if (!enabled) {
            if (level == "W") Log.w(tag, message, error)
            if (level == "E") Log.e(tag, message, error)
            return
        }
        when (level) {
            "E" -> Log.e(tag, message, error)
            "W" -> Log.w(tag, message, error)
            else -> Log.i(tag, message)
        }
        val dir = logDir() ?: return
        val line = buildString {
            append(timeFormat.format(Date()))
            append(" [")
            append(level)
            append("] ")
            append(tag)
            append(": ")
            append(message)
            if (error != null) {
                append('\n')
                append(Log.getStackTraceString(error).trimEnd())
            }
            append('\n')
        }
        synchronized(lock) {
            try {
                if (!dir.exists()) {
                    dir.mkdirs()
                }
                val file = File(dir, FILE_NAME)
                rotateIfNeeded(dir, file)
                FileOutputStream(file, true).use { output ->
                    output.write(line.toByteArray(Charsets.UTF_8))
                }
            } catch (writeError: Exception) {
                Log.w(TAG, "write debug log failed", writeError)
            }
        }
    }

    private fun rotateIfNeeded(dir: File, file: File) {
        if (!file.exists() || file.length() < MAX_BYTES) return
        val rotated = File(dir, ROTATED_NAME)
        if (rotated.exists()) {
            rotated.delete()
        }
        file.renameTo(rotated)
    }

    private fun logDir(): File? {
        val context = appContext ?: return null
        return File(context.filesDir, DIR_NAME)
    }
}
