package com.daiz.daiz_launcher.vehicle

import android.content.Context
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import java.io.File
import java.util.Locale
import java.util.TreeMap
import java.util.TreeSet
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import org.xmlpull.v1.XmlPullParser

/**
 * 诺威达（NWD）固件接口发现：从已安装的原厂应用中只读提取广播名、Extras 键、
 * AIDL 描述符与组件声明。提取结果是“候选接口”，含义须结合实车触发结果确认。
 */
internal class NwdInterfaceProbe(private val context: Context) {

    companion object {
        private const val ANDROID_NS = "http://schemas.android.com/apk/res/android"
        private const val PREFS_NAME = "daiz_vehicle_can"
        private const val KEY_CACHE_ID = "nwd_probe_cache_id"
        private const val KEY_CACHE_ACTIONS = "nwd_probe_actions"
        private const val CACHE_VERSION = 1
        private const val MAX_ACTIONS = 600
        private const val EXPORT_DIR = "nwd_export"

        private val SKIPPED = listOf(
            ".music", ".video", ".phone", ".carad", ".carstore", ".hicar",
            ".voice", ".guidebookskin", ".filemanager", ".autotestor",
        )
        private val EXPORT_KEYWORDS = listOf(
            "com.nwd.can", "com.nwd.kernel", "com.nwd.backcar",
            "com.nwd.setting.service", "com.nwd.mycar",
        )
        private val DOTTED = Regex("[A-Za-z]\\w*(\\.\\w+){2,}")
        private val CLASS_LIKE = Regex("[A-Z][a-z]\\w*")
        private val STATE_KEY = Regex("(extra|mcu|nwd|can|car)_\\w+", RegexOption.IGNORE_CASE)
        private val VEHICLE_WORD = Regex(
            "can(bus|_|\\.|info|data)|door|speed|gear|rpm|engine|backcar|reverse|carinfo|" +
                "car_info|vehicle|mileage|oil|fuel|voltage|temperature|mcu",
            RegexOption.IGNORE_CASE,
        )

        fun isVehicleRelated(text: String): Boolean = VEHICLE_WORD.containsMatchIn(text)
    }

    class PackageFindings(val packageName: String, val version: String) {
        var dexCount = 0
        val actions = TreeSet<String>()
        val keys = TreeSet<String>()
        val interfaces = TreeSet<String>()
        val uris = TreeSet<String>()
        val components = mutableListOf<String>()
        val errors = mutableListOf<String>()
    }

    private val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    private val pm = context.packageManager
    private val scanLock = Any()

    @Volatile
    var findings: List<PackageFindings>? = null
        private set

    private fun nwdPackages(): List<PackageInfo> = try {
        @Suppress("DEPRECATION")
        val all = if (Build.VERSION.SDK_INT >= 33) {
            pm.getInstalledPackages(PackageManager.PackageInfoFlags.of(0))
        } else {
            pm.getInstalledPackages(0)
        }
        val nwd = all.filter { it.packageName.startsWith("com.nwd.") }
        // NWD 的原厂桌面沿用 AOSP 包名，只在确认是 NWD 固件时才纳入
        if (nwd.isEmpty()) nwd else nwd + all.filter { it.packageName == "com.android.launcher" }
    } catch (_: Throwable) {
        emptyList()
    }

    private fun cacheId(packages: List<PackageInfo>): String =
        "$CACHE_VERSION|${Build.DISPLAY}|${packages.size}|${packages.sumOf { it.lastUpdateTime }}"

    /** 固件未变化时返回缓存的广播名；需要重新扫描时返回 null。 */
    fun cachedActions(): Set<String>? {
        val packages = nwdPackages()
        if (packages.isEmpty()) return emptySet()
        if (prefs.getString(KEY_CACHE_ID, null) != cacheId(packages)) return null
        return prefs.getStringSet(KEY_CACHE_ACTIONS, null)?.toSet()
    }

    /** 耗时操作，必须在后台线程调用。 */
    fun scan(): List<PackageFindings> = synchronized(scanLock) {
        findings?.let { return it }
        val packages = nwdPackages()
        val result = packages
            .filter { info -> SKIPPED.none { info.packageName.contains(it) } }
            .map { scanPackage(it) }
        findings = result
        prefs.edit()
            .putString(KEY_CACHE_ID, cacheId(packages))
            .putStringSet(KEY_CACHE_ACTIONS, collectActions(result))
            .apply()
        result
    }

    private fun collectActions(result: List<PackageFindings>): Set<String> =
        result.flatMap { it.actions }.distinct()
            .sortedByDescending { isVehicleRelated(it) }
            .take(MAX_ACTIONS)
            .toSet()

    private fun scanPackage(info: PackageInfo): PackageFindings {
        val found = PackageFindings(info.packageName, info.versionName ?: "")
        val collect: (String) -> Unit = { classify(it, found) }
        for (file in codeFiles(info)) {
            try {
                found.dexCount += if (file.extension == "apk") {
                    DexStringScanner.scanApk(file, collect)
                } else {
                    DexStringScanner.scanOatFile(file, collect)
                }
            } catch (t: Throwable) {
                found.errors.add("${file.name}: ${t.javaClass.simpleName}")
            }
        }
        try {
            readManifest(info.packageName, found)
        } catch (t: Throwable) {
            found.errors.add("manifest: ${t.javaClass.simpleName}")
        }
        return found
    }

    private fun codeFiles(info: PackageInfo): List<File> {
        val apk = File(info.applicationInfo?.sourceDir ?: return emptyList())
        val oat = listOf("arm", "arm64").flatMap { abi ->
            listOf("odex", "vdex").map { ext ->
                File(apk.parentFile, "oat/$abi/${apk.nameWithoutExtension}.$ext")
            }
        }
        return listOf(apk) + oat.filter { it.canRead() }
    }

    private fun classify(text: String, out: PackageFindings) {
        when {
            text.startsWith("content://") -> out.uris.add(text)
            // AIDL 生成类，例如 Lcom/nwd/xxx/IFoo$Stub;
            text.startsWith("Lcom/") && text.endsWith("\$Stub;") ->
                out.interfaces.add(text.substring(1, text.length - 6).replace('/', '.'))
            text.matches(STATE_KEY) -> out.keys.add(text)
            isActionCandidate(text) -> out.actions.add(text)
        }
    }

    private fun isActionCandidate(text: String): Boolean {
        if (!text.matches(DOTTED)) return false
        if (text.substringAfterLast('.').matches(CLASS_LIKE)) return false
        if (text.startsWith("com.nwd.") || text.startsWith("com.android.action.")) return true
        if (text.startsWith("android.") || text.startsWith("java")) return false
        return text.contains("action", ignoreCase = true) && isVehicleRelated(text)
    }

    /** 读取组件声明，以便判断服务能否绑定、广播是否要求签名权限。 */
    private fun readManifest(packageName: String, out: PackageFindings) {
        val assets = context.createPackageContext(packageName, 0).assets
        assets.openXmlResourceParser("AndroidManifest.xml").use { parser ->
            var current: String? = null
            val actions = mutableListOf<String>()
            while (parser.next() != XmlPullParser.END_DOCUMENT) {
                val tag = parser.name ?: continue
                val isComponent = tag == "service" || tag == "receiver" || tag == "provider"
                if (parser.eventType == XmlPullParser.START_TAG) {
                    fun attr(name: String): String? = parser.getAttributeValue(ANDROID_NS, name)
                    if (isComponent) {
                        actions.clear()
                        current = buildString {
                            append("$tag ${attr("name")} exported=${attr("exported") ?: "默认"}")
                            attr("permission")?.let { append(" permission=$it") }
                            attr("authorities")?.let { append(" authorities=$it") }
                        }
                    } else if (tag == "permission") {
                        out.components.add("permission ${attr("name")} level=${attr("protectionLevel")}")
                    } else if (tag == "action" && current != null) {
                        attr("name")?.let {
                            actions.add(it)
                            if (isActionCandidate(it)) out.actions.add(it)
                        }
                    }
                } else if (parser.eventType == XmlPullParser.END_TAG && isComponent) {
                    current?.let { out.components.add("$it actions=$actions") }
                    current = null
                }
            }
        }
    }

    /** 读取系统设置表；NWD 内核会把部分 MCU 状态镜像到这里。 */
    fun readSettings(): Map<String, String> {
        val result = TreeMap<String, String>()
        readTable("system", Settings.System.CONTENT_URI, result)
        readTable("global", Settings.Global.CONTENT_URI, result)
        return result
    }

    private fun readTable(prefix: String, uri: Uri, out: MutableMap<String, String>) {
        try {
            context.contentResolver.query(uri, arrayOf("name", "value"), null, null, null)?.use { c ->
                while (c.moveToNext()) {
                    val name = c.getString(0) ?: continue
                    out["$prefix/$name"] = (c.getString(1) ?: "").take(160)
                }
            }
        } catch (_: Throwable) {
        }
    }

    fun isRelevantSetting(key: String): Boolean {
        val name = key.substringAfter('/').lowercase(Locale.US)
        return name.startsWith("mcu") || name.startsWith("nwd") || isVehicleRelated(name)
    }

    fun buildReport(full: Boolean): String {
        val list = findings ?: return "(接口扫描尚未完成，请稍后刷新)\n"
        if (list.isEmpty()) return "(未发现 com.nwd.* 原厂应用)\n"
        val sb = StringBuilder()
        for (p in list) {
            val pick: (Collection<String>) -> List<String> = { items ->
                if (full) items.toList() else items.filter { isVehicleRelated(it) }.take(40)
            }
            val sections = listOf(
                "广播" to pick(p.actions),
                "键名" to pick(p.keys),
                "AIDL" to pick(p.interfaces),
                "URI" to pick(p.uris),
                "组件" to pick(p.components),
            ).filter { it.second.isNotEmpty() }
            if (!full && sections.isEmpty() && p.errors.isEmpty()) continue
            sb.append("## ${p.packageName} (${p.version}) dex=${p.dexCount}\n")
            p.errors.forEach { sb.append("  ! $it\n") }
            for ((title, items) in sections) {
                sb.append("  [$title]\n")
                items.forEach { sb.append("    $it\n") }
            }
        }
        return sb.toString()
    }

    /** 将报告与关键原厂 APK 打包到本应用的外部目录，返回 ZIP 路径。 */
    fun export(report: String): String {
        scan()
        val root = context.getExternalFilesDir(null) ?: error("外部存储不可用")
        val dir = File(root, EXPORT_DIR)
        if (!dir.isDirectory && !dir.mkdirs()) error("无法创建导出目录")
        val target = File(dir, "nwd_can_analysis.zip")
        val partial = File(dir, "nwd_can_analysis.zip.tmp")
        try {
            ZipOutputStream(partial.outputStream().buffered()).use { zip ->
                val failures = StringBuilder()
                for (info in nwdPackages()) {
                    if (EXPORT_KEYWORDS.none { info.packageName.startsWith(it) }) continue
                    for (file in codeFiles(info)) {
                        try {
                            file.inputStream().use { input ->
                                zip.putNextEntry(ZipEntry("${info.packageName}/${file.name}"))
                                input.copyTo(zip)
                                zip.closeEntry()
                            }
                        } catch (e: java.io.FileNotFoundException) {
                            failures.append("${file.path}: ${e.message}\n")
                        }
                    }
                }
                val text = buildString {
                    append(report)
                    append("\n\n=== 完整接口清单 ===\n").append(buildReport(full = true))
                    append("\n=== 车辆相关系统设置 ===\n")
                    readSettings().filterKeys { isRelevantSetting(it) }
                        .forEach { (k, v) -> append("$k = $v\n") }
                    if (failures.isNotEmpty()) append("\n=== 未能导出 ===\n").append(failures)
                }
                zip.putNextEntry(ZipEntry("report.txt"))
                zip.write(text.toByteArray())
                zip.closeEntry()
            }
            if (target.exists() && !target.delete()) error("无法覆盖旧的导出文件")
            if (!partial.renameTo(target)) error("无法保存导出文件")
        } finally {
            partial.delete()
        }
        return target.absolutePath
    }
}
