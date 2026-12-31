package com.daiz.daiz_launcher.apps

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import com.daiz.daiz_launcher.debug.DebugLogger

/**
 * 从当前界面启动外部 Activity。优先使用前台 Activity，失败后再回退到带 NEW_TASK 的应用上下文。
 * K2001N 等车机在冷启动后，隐式 Settings Intent 或 Application Context 启动偶发失败。
 */
object ActivityLaunch {
    private const val TAG = "DaiZLaunch"

    @Volatile
    private var host: Activity? = null

    fun attach(activity: Activity) {
        host = activity
        DebugLogger.i(TAG, "attach host=${activity.javaClass.simpleName}")
    }

    fun detach(activity: Activity) {
        if (host === activity) {
            host = null
            DebugLogger.i(TAG, "detach host=${activity.javaClass.simpleName}")
        }
    }

    fun isCurrentHost(activity: Activity): Boolean = host === activity

    fun start(context: Context, intent: Intent): Boolean {
        // 桌面作为 HOME 时，外部页面必须进入各自任务栈。缺少 NEW_TASK 时，
        // WiFi 设置和其他应用会被压进桌面任务，车机上经常表现为“点了没反应”。
        val launchIntent = Intent(intent).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
        }
        val activity = host?.takeUnless { it.isFinishing || it.isDestroyedCompat() }
        DebugLogger.i(
            TAG,
            "start ${describeIntent(launchIntent)} host=${describeHost()} context=${context.javaClass.simpleName}",
        )
        if (activity != null) {
            try {
                activity.startActivity(launchIntent)
                DebugLogger.i(TAG, "activity start ok: ${describeIntent(launchIntent)}")
                return true
            } catch (error: Throwable) {
                DebugLogger.w(TAG, "activity start failed: ${describeIntent(launchIntent)}", error)
            }
        } else {
            DebugLogger.w(TAG, "no usable host activity, fallback to application context")
        }

        return try {
            context.applicationContext.startActivity(launchIntent)
            DebugLogger.i(TAG, "app context start ok: ${describeIntent(launchIntent)}")
            true
        } catch (error: Throwable) {
            DebugLogger.w(TAG, "app context start failed: ${describeIntent(launchIntent)}", error)
            false
        }
    }

    fun startFirst(context: Context, intents: List<Intent>): Boolean {
        DebugLogger.i(TAG, "startFirst count=${intents.size}")
        intents.forEachIndexed { index, intent ->
            DebugLogger.i(TAG, "startFirst[$index] ${describeIntent(intent)}")
            if (start(context, intent)) {
                DebugLogger.i(TAG, "startFirst succeeded at index=$index")
                return true
            }
        }
        DebugLogger.w(TAG, "startFirst failed after ${intents.size} intents")
        return false
    }

    fun launchPackage(context: Context, packageName: String): Boolean {
        DebugLogger.i(TAG, "launchPackage package=$packageName")
        if (packageName.isBlank()) {
            DebugLogger.w(TAG, "launchPackage skipped, blank package")
            return false
        }
        val pm = context.packageManager
        val candidates = LinkedHashSet<String>()

        try {
            pm.getLaunchIntentForPackage(packageName)?.component?.className?.let(candidates::add)
        } catch (error: Throwable) {
            DebugLogger.w(TAG, "getLaunchIntentForPackage failed: $packageName", error)
        }

        val launcherIntent = Intent(Intent.ACTION_MAIN).apply {
            addCategory(Intent.CATEGORY_LAUNCHER)
            setPackage(packageName)
        }
        val resolveInfos = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.queryIntentActivities(launcherIntent, PackageManager.ResolveInfoFlags.of(0L))
            } else {
                @Suppress("DEPRECATION")
                pm.queryIntentActivities(launcherIntent, 0)
            }
        } catch (error: Throwable) {
            DebugLogger.w(TAG, "queryIntentActivities failed: $packageName", error)
            emptyList()
        }
        for (info in resolveInfos) {
            val className = info.activityInfo?.name ?: continue
            candidates.add(className)
        }
        DebugLogger.i(TAG, "launchPackage candidates=$candidates")

        for (className in candidates) {
            val explicit = Intent(Intent.ACTION_MAIN).apply {
                addCategory(Intent.CATEGORY_LAUNCHER)
                setClassName(packageName, className)
                addFlags(Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
            }
            if (start(context, explicit)) {
                DebugLogger.i(TAG, "launchPackage ok: $packageName/$className")
                return true
            }
        }

        val fallback = try {
            pm.getLaunchIntentForPackage(packageName)
        } catch (error: Throwable) {
            DebugLogger.w(TAG, "fallback getLaunchIntentForPackage failed: $packageName", error)
            null
        }
        if (fallback == null) {
            DebugLogger.w(TAG, "launchPackage failed, no launch intent: $packageName")
            return false
        }
        fallback.addFlags(Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
        val ok = start(context, fallback)
        if (ok) {
            DebugLogger.i(TAG, "launchPackage fallback ok: $packageName")
        } else {
            DebugLogger.w(TAG, "launchPackage failed: $packageName")
        }
        return ok
    }

    private fun describeHost(): String {
        val activity = host ?: return "null"
        return "${activity.javaClass.simpleName} finishing=${activity.isFinishing} destroyed=${activity.isDestroyedCompat()}"
    }

    private fun describeIntent(intent: Intent): String {
        return "action=${intent.action} component=${intent.component} package=${intent.`package`} data=${intent.data} flags=0x${Integer.toHexString(intent.flags)}"
    }

    private fun Activity.isDestroyedCompat(): Boolean {
        return Build.VERSION.SDK_INT >= Build.VERSION_CODES.JELLY_BEAN_MR1 && isDestroyed
    }
}
