package com.daiz.daiz_launcher.apps

import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import android.net.Uri
import android.os.Build
import android.provider.Settings
import com.daiz.daiz_launcher.debug.DebugLogger
import java.io.File
import java.io.FileOutputStream
import java.text.Collator
import java.util.Locale

/**
 * 负责应用库扫描与 96x96 图标磁盘缓存、系统设置跳转，以及本地壁纸/3D模型安全降采样拷贝。
 */
class AppLibraryManager(private val context: Context) {

    private val iconCacheDir = File(context.cacheDir, "app_icons").apply { mkdirs() }
    private val wallpaperDir = File(context.filesDir, "wallpapers").apply { mkdirs() }
    private val customModelDir = File(context.filesDir, "models").apply { mkdirs() }

    fun getInstalledApps(): List<Map<String, Any>> {
        val pm = context.packageManager
        val mainIntent = Intent(Intent.ACTION_MAIN, null).apply {
            addCategory(Intent.CATEGORY_LAUNCHER)
        }
        val resolveInfos = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.queryIntentActivities(mainIntent, PackageManager.ResolveInfoFlags.of(0L))
        } else {
            @Suppress("DEPRECATION")
            pm.queryIntentActivities(mainIntent, 0)
        }

        val selfPackage = context.packageName
        val seenPackages = HashSet<String>()
        val items = ArrayList<Map<String, Any>>(resolveInfos.size)

        for (ri in resolveInfos) {
            val pkg = ri.activityInfo?.packageName ?: continue
            if (pkg == selfPackage || !seenPackages.add(pkg)) continue

            val label = ri.loadLabel(pm)?.toString()?.trim().orEmpty().ifEmpty { pkg }
            val iconFile = ensureIconCached(pm, pkg, ri.loadIcon(pm))
            items.add(
                mapOf(
                    "packageName" to pkg,
                    "label" to label,
                    "iconPath" to (iconFile?.absolutePath ?: "")
                )
            )
        }

        val collator = Collator.getInstance(Locale.CHINA)
        items.sortWith { a, b ->
            collator.compare(a["label"] as String, b["label"] as String)
        }
        return items
    }

    private fun ensureIconCached(pm: PackageManager, pkg: String, drawable: Drawable?): File? {
        if (drawable == null) return null
        val safeName = pkg.replace(Regex("[^a-zA-Z0-9._-]"), "_")
        val file = File(iconCacheDir, "$safeName.png")
        val lastUpdate = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.getPackageInfo(pkg, PackageManager.PackageInfoFlags.of(0L)).lastUpdateTime
            } else {
                @Suppress("DEPRECATION")
                pm.getPackageInfo(pkg, 0).lastUpdateTime
            }
        } catch (_: Throwable) {
            0L
        }

        if (file.exists() && file.length() > 0 && file.lastModified() >= lastUpdate) {
            return file
        }

        return try {
            val size = 96
            val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            if (drawable is BitmapDrawable && drawable.bitmap != null && !drawable.bitmap.isRecycled) {
                drawable.setBounds(0, 0, size, size)
                drawable.draw(canvas)
            } else {
                drawable.setBounds(0, 0, size, size)
                drawable.draw(canvas)
            }
            FileOutputStream(file).use { out ->
                bitmap.compress(Bitmap.CompressFormat.PNG, 90, out)
            }
            bitmap.recycle()
            file
        } catch (_: Throwable) {
            null
        }
    }

    fun launchApp(packageName: String): Boolean {
        DebugLogger.i("DaiZApps", "launchApp package=$packageName")
        val ok = ActivityLaunch.launchPackage(context, packageName)
        if (ok) {
            DebugLogger.i("DaiZApps", "launchApp ok: $packageName")
        } else {
            DebugLogger.w("DaiZApps", "launchApp failed: $packageName")
        }
        return ok
    }

    fun openSystemSettings(): Boolean {
        DebugLogger.i("DaiZApps", "openSystemSettings begin")
        val intents = listOf(
            Intent(Settings.ACTION_SETTINGS),
            Intent().setClassName("com.android.settings", "com.android.settings.Settings"),
            Intent().setClassName(
                "com.android.settings",
                "com.android.settings.homepage.SettingsHomepageActivity",
            ),
            Intent().setClassName(
                "com.android.car.setting",
                "com.android.car.setting.home_horizontalActivity",
            ),
            Intent().setClassName(
                "com.android.car.setting",
                "com.android.car.setting.SettingActivity",
            ),
        )
        if (ActivityLaunch.startFirst(context, intents)) {
            DebugLogger.i("DaiZApps", "openSystemSettings ok via settings intent")
            return true
        }
        val launched = ActivityLaunch.launchPackage(context, "com.android.settings") ||
            ActivityLaunch.launchPackage(context, "com.android.car.setting")
        if (launched) {
            DebugLogger.i("DaiZApps", "openSystemSettings ok via package launch")
        } else {
            DebugLogger.w("DaiZApps", "openSystemSettings failed")
        }
        return launched
    }

    fun openHomeDefaultSettings(): Boolean {
        DebugLogger.i("DaiZApps", "openHomeDefaultSettings begin")
        val intents = listOf(
            Intent(Settings.ACTION_HOME_SETTINGS),
            Intent(Settings.ACTION_MANAGE_DEFAULT_APPS_SETTINGS),
            Intent(Settings.ACTION_SETTINGS),
        )
        val ok = ActivityLaunch.startFirst(context, intents)
        if (ok) {
            DebugLogger.i("DaiZApps", "openHomeDefaultSettings ok")
        } else {
            DebugLogger.w("DaiZApps", "openHomeDefaultSettings failed")
        }
        return ok
    }

    /**
     * 按车机目标尺寸（最大 1600x1000）降采样导入壁纸，防止 4K 原图直接解码导致 2GB 车机 OOM。
     */
    fun saveDownsampledWallpaper(uri: Uri, targetKey: String): String? {
        val safeKey = targetKey.replace(Regex("[^a-zA-Z0-9_-]"), "_")
        val outFile = File(wallpaperDir, "wallpaper_${safeKey}_${System.currentTimeMillis()}.jpg")

        // 清理旧图释放磁盘与缓存
        wallpaperDir.listFiles()?.forEach { old ->
            if (old.name.startsWith("wallpaper_${safeKey}_")) {
                old.delete()
            }
        }

        return try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            context.contentResolver.openInputStream(uri)?.use {
                BitmapFactory.decodeStream(it, null, bounds)
            }
            if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null

            var sampleSize = 1
            val maxW = 1600
            val maxH = 1000
            while ((bounds.outWidth / sampleSize) > maxW * 2 || (bounds.outHeight / sampleSize) > maxH * 2) {
                sampleSize *= 2
            }

            val decodeOpts = BitmapFactory.Options().apply {
                inSampleSize = sampleSize
                inPreferredConfig = Bitmap.Config.RGB_565
            }
            val decoded = context.contentResolver.openInputStream(uri)?.use {
                BitmapFactory.decodeStream(it, null, decodeOpts)
            } ?: return null

            val scale = minOf(maxW.toFloat() / decoded.width, maxH.toFloat() / decoded.height, 1f)
            val finalBmp = if (scale < 1f) {
                Bitmap.createScaledBitmap(
                    decoded,
                    (decoded.width * scale).toInt().coerceAtLeast(1),
                    (decoded.height * scale).toInt().coerceAtLeast(1),
                    true
                )
            } else {
                decoded
            }

            FileOutputStream(outFile).use { out ->
                finalBmp.compress(Bitmap.CompressFormat.JPEG, 88, out)
            }
            if (finalBmp !== decoded) decoded.recycle()
            decoded.recycle()
            outFile.absolutePath
        } catch (_: Throwable) {
            null
        }
    }

    fun saveCustomGlbFromUri(uri: Uri): String? {
        val outFile = File(customModelDir, "custom_car.glb")
        return try {
            context.contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(outFile).use { output ->
                    input.copyTo(output)
                }
            } ?: return null
            if (outFile.length() < 32L) {
                outFile.delete()
                null
            } else {
                outFile.absolutePath
            }
        } catch (_: Throwable) {
            null
        }
    }

    fun getMemoryInfo(): Map<String, Any> {
        val am = context.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
        val mi = ActivityManager.MemoryInfo()
        am?.getMemoryInfo(mi)
        return mapOf(
            "totalMemMb" to (mi.totalMem / (1024L * 1024L)),
            "availMemMb" to (mi.availMem / (1024L * 1024L)),
            "lowMemory" to mi.lowMemory
        )
    }
}
