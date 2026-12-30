package com.daiz.daiz_launcher.apps

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log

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
    }

    fun detach(activity: Activity) {
        if (host === activity) {
            host = null
        }
    }

    fun start(context: Context, intent: Intent): Boolean {
        val launchIntent = Intent(intent)
        val activity = host?.takeUnless { it.isFinishing || it.isDestroyedCompat() }
        if (activity != null) {
            try {
                activity.startActivity(launchIntent)
                return true
            } catch (error: Throwable) {
                Log.w(TAG, "activity start failed: $launchIntent", error)
            }
        }

        launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        return try {
            context.applicationContext.startActivity(launchIntent)
            true
        } catch (error: Throwable) {
            Log.w(TAG, "app context start failed: $launchIntent", error)
            false
        }
    }

    fun startFirst(context: Context, intents: List<Intent>): Boolean {
        for (intent in intents) {
            if (start(context, intent)) return true
        }
        return false
    }

    fun launchPackage(context: Context, packageName: String): Boolean {
        if (packageName.isBlank()) return false
        val pm = context.packageManager
        val candidates = LinkedHashSet<String>()

        pm.getLaunchIntentForPackage(packageName)?.component?.className?.let(candidates::add)

        val launcherIntent = Intent(Intent.ACTION_MAIN).apply {
            addCategory(Intent.CATEGORY_LAUNCHER)
            setPackage(packageName)
        }
        val resolveInfos = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.queryIntentActivities(launcherIntent, PackageManager.ResolveInfoFlags.of(0L))
        } else {
            @Suppress("DEPRECATION")
            pm.queryIntentActivities(launcherIntent, 0)
        }
        for (info in resolveInfos) {
            val className = info.activityInfo?.name ?: continue
            candidates.add(className)
        }

        for (className in candidates) {
            val explicit = Intent(Intent.ACTION_MAIN).apply {
                addCategory(Intent.CATEGORY_LAUNCHER)
                setClassName(packageName, className)
                addFlags(Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
            }
            if (start(context, explicit)) return true
        }

        val fallback = pm.getLaunchIntentForPackage(packageName) ?: return false
        fallback.addFlags(Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
        return start(context, fallback)
    }

    private fun Activity.isDestroyedCompat(): Boolean {
        return Build.VERSION.SDK_INT >= Build.VERSION_CODES.JELLY_BEAN_MR1 && isDestroyed
    }
}
