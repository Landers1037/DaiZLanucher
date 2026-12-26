package com.daiz.daiz_launcher.vehicle

import android.annotation.SuppressLint
import android.app.ActivityManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.IBinder
import android.provider.Settings
import java.io.File
import java.util.Locale
import java.util.TreeMap
import java.util.TreeSet
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import org.xmlpull.v1.XmlPullParser

/**
 * 诺威达（NWD）固件接口发现与只读诊断探测：
 * 1. 从已安装的原厂应用中只读提取广播名、Extras 键、AIDL 描述符、URI 与组件声明；
 * 2. 检查核心原厂包的 APK / odex / dex 扫描健康度与候选广播截断情况；
 * 3. 只读枚举运行中服务、系统 Binder 服务及全量过滤 `getprop`；
 * 4. 对导出的 Service / ContentProvider 执行只读连通性测试（绝不发送控制指令、绝不打开串口）。
 */
internal class NwdInterfaceProbe(private val context: Context) {

    companion object {
        private const val ANDROID_NS = "http://schemas.android.com/apk/res/android"
        private const val PREFS_NAME = "daiz_vehicle_can"
        private const val KEY_CACHE_ID = "nwd_probe_cache_id"
        private const val KEY_CACHE_ACTIONS = "nwd_probe_actions"
        private const val CACHE_VERSION = 2
        private const val MAX_ACTIONS = 600
        private const val EXPORT_DIR = "nwd_export"
        private const val GETPROP_CACHE_MS = 8000L
        private const val CONNECTIVITY_CACHE_MS = 15000L
        private const val SERVICE_BIND_TIMEOUT_MS = 500L

        private val CORE_PACKAGES = listOf(
            "com.nwd.kernel",
            "com.nwd.can.setting",
            "com.nwd.can.help",
            "com.nwd.backcar",
            "com.nwd.setting.service",
            "com.nwd.mycar",
            "com.android.launcher",
        )

        private val SKIPPED = listOf(
            ".music", ".video", ".phone", ".carad", ".carstore", ".hicar",
            ".voice", ".guidebookskin", ".filemanager", ".autotestor",
        )
        private val EXPORT_KEYWORDS = listOf(
            "com.nwd.can", "com.nwd.kernel", "com.nwd.backcar",
            "com.nwd.setting.service", "com.nwd.mycar", "com.android.launcher",
        )
        private val DOTTED = Regex("[A-Za-z]\\w*(\\.\\w+){2,}")
        private val CLASS_LIKE = Regex("[A-Z][a-z]\\w*")
        private val STATE_KEY = Regex("(extra|mcu|nwd|can|car)_\\w+", RegexOption.IGNORE_CASE)
        private val VEHICLE_WORD = Regex(
            "can(bus|_|\\.|info|data)|door|speed|gear|rpm|engine|backcar|reverse|carinfo|" +
                "car_info|vehicle|mileage|oil|fuel|voltage|temperature|mcu",
            RegexOption.IGNORE_CASE,
        )
        private val PROP_MATCH = Regex(
            "(^|[._\\-])(nwd|can|mcu|car|backcar|reverse|rzc|raise|uart|tty|launcher|zlink|serial)([._\\-]|$)|" +
                "canbus|carinfo|can_info|car_set|carsetting|backcar",
            RegexOption.IGNORE_CASE,
        )
        private val PROP_LINE = Regex("^\\[([^\\]]+)]: \\[(.*)]$")
        private val SERVICE_MATCH = Regex(
            "nwd|can|mcu|car|rzc|backcar|setting|bt|radio|launcher|serial|zlink|uart|tty|gpio",
            RegexOption.IGNORE_CASE,
        )
        private val STANDARD_BINDER_PREFIXES = listOf(
            "accessibility", "account", "activity", "alarm", "android.", "appops",
            "appwidget", "assetatlas", "audio", "autofill", "backup", "battery",
            "bluetooth_manager", "carrier_config", "clipboard", "com.android.",
            "connectivity", "consumer_ir", "content", "country_detector", "cpuinfo",
            "dbinfo", "device_policy", "deviceidle", "devicestoragemonitor", "diskstats",
            "display", "dreams", "drm.", "dropbox", "ethernet", "fingerprint", "gfxinfo",
            "graphicsstats", "hardware_properties", "imms", "input", "input_method",
            "iphonesubinfo", "isms", "isub", "jobscheduler", "launcherapps", "location",
            "lock_settings", "media.", "media_projection", "media_router", "media_session",
            "meminfo", "midi", "mount", "netpolicy", "netstats", "network_management",
            "network_score", "notification", "otadexopt", "overlay", "package",
            "permission", "persistent_data_block", "phone", "pinner", "power",
            "print", "processinfo", "procstats", "recovery", "restrictions", "rttmanager",
            "samplingprofiler", "scheduling_policy", "search", "sec_key_att_app_id_provider",
            "sensorservice", "serial", "servicediscovery", "shortcut", "simphonebook",
            "sip", "soundtrigger", "statusbar", "storagestats", "SurfaceFlinger",
            "telecom", "telephony.", "textservices", "trust", "tv_input", "uimode",
            "updatelock", "usagestats", "usb", "user", "vibrator", "voiceinteraction",
            "wallpaper", "webviewupdate", "wifi", "wifip2p", "wifiscanner", "window",
        )

        fun isVehicleRelated(text: String): Boolean = VEHICLE_WORD.containsMatchIn(text)
    }

    data class ComponentDecl(
        val type: String, // service / receiver / provider
        val className: String,
        val rawName: String,
        val exportedExplicit: String?,
        val effectiveExported: Boolean,
        val permission: String?,
        val readPermission: String?,
        val authorities: String?,
        val actions: List<String>,
    )

    class PackageFindings(val packageName: String, val version: String) {
        var apkPath: String = ""
        var apkReadable: Boolean = false
        var oatCount: Int = 0
        var dexCount: Int = 0
        val actions = TreeSet<String>()
        val keys = TreeSet<String>()
        val interfaces = TreeSet<String>()
        val uris = TreeSet<String>()
        val components = mutableListOf<String>()
        val decls = mutableListOf<ComponentDecl>()
        val customPermissions = mutableListOf<String>()
        val errors = mutableListOf<String>()
    }

    private val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    private val pm = context.packageManager
    private val scanLock = Any()
    private val connectivityLock = Any()

    @Volatile
    var findings: List<PackageFindings>? = null
        private set

    @Volatile
    private var totalCandidateActionsCount: Int = 0

    @Volatile
    private var cachedGetprop: Map<String, String> = emptyMap()

    @Volatile
    private var lastGetpropAtMs: Long = 0L

    @Volatile
    private var cachedConnectivityReport: String = ""

    @Volatile
    private var lastConnectivityAtMs: Long = 0L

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
        val allUnique = result.flatMap { it.actions }.distinct()
        totalCandidateActionsCount = allUnique.size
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
        val apkPath = info.applicationInfo?.sourceDir ?: ""
        found.apkPath = apkPath
        val files = codeFiles(info, found)
        val collect: (String) -> Unit = { classify(it, found) }
        for (file in files) {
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

    private fun codeFiles(info: PackageInfo, out: PackageFindings? = null): List<File> {
        val apk = File(info.applicationInfo?.sourceDir ?: return emptyList())
        val apkCanRead = apk.canRead()
        out?.apkReadable = apkCanRead
        val oat = listOf("arm", "arm64").flatMap { abi ->
            listOf("odex", "vdex").map { ext ->
                File(apk.parentFile, "oat/$abi/${apk.nameWithoutExtension}.$ext")
            }
        }.filter { it.canRead() }
        out?.oatCount = oat.size
        return (if (apkCanRead) listOf(apk) else emptyList()) + oat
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

    private fun resolveClassName(pkg: String, raw: String): String {
        val trimmed = raw.trim()
        return when {
            trimmed.startsWith(".") -> "$pkg$trimmed"
            !trimmed.contains(".") -> "$pkg.$trimmed"
            else -> trimmed
        }
    }

    private fun formatProtectionLevel(raw: String?): String {
        if (raw.isNullOrBlank()) return "normal"
        val clean = raw.trim()
        val num = if (clean.startsWith("0x", ignoreCase = true)) {
            clean.substring(2).toIntOrNull(16)
        } else {
            clean.toIntOrNull()
        } ?: return clean
        val base = when (num and 0x0F) {
            0 -> "normal"
            1 -> "dangerous"
            2 -> "signature"
            3 -> "signature|privileged"
            else -> "level($clean)"
        }
        val extra = if ((num and 0x10) != 0 && (num and 0x0F) != 3) "|privileged" else ""
        return "$base$extra"
    }

    /** 读取组件声明，以便判断服务能否绑定、广播/Provider 是否要求签名权限或未导出。 */
    private fun readManifest(packageName: String, out: PackageFindings) {
        val assets = context.createPackageContext(packageName, 0).assets
        assets.openXmlResourceParser("AndroidManifest.xml").use { parser ->
            var currentType: String? = null
            var currentName: String? = null
            var currentExported: String? = null
            var currentPerm: String? = null
            var currentReadPerm: String? = null
            var currentAuthorities: String? = null
            val actions = mutableListOf<String>()

            while (parser.next() != XmlPullParser.END_DOCUMENT) {
                val tag = parser.name ?: continue
                val isComponent = tag == "service" || tag == "receiver" || tag == "provider"
                if (parser.eventType == XmlPullParser.START_TAG) {
                    fun attr(name: String): String? = parser.getAttributeValue(ANDROID_NS, name)
                    if (isComponent) {
                        actions.clear()
                        currentType = tag
                        currentName = attr("name")
                        currentExported = attr("exported")
                        currentPerm = attr("permission")
                        currentReadPerm = attr("readPermission")
                        currentAuthorities = attr("authorities")
                    } else if (tag == "permission") {
                        val pName = attr("name")
                        val pLevel = formatProtectionLevel(attr("protectionLevel"))
                        val line = "permission $pName level=$pLevel"
                        out.components.add(line)
                        if (pName != null) out.customPermissions.add("$pName ($pLevel)")
                    } else if (tag == "action" && currentType != null) {
                        attr("name")?.let {
                            actions.add(it)
                            if (isActionCandidate(it)) out.actions.add(it)
                        }
                    }
                } else if (parser.eventType == XmlPullParser.END_TAG && isComponent) {
                    val type = currentType
                    val rawName = currentName
                    if (type != null && rawName != null) {
                        val effectiveExported = when {
                            currentExported != null -> currentExported.equals("true", ignoreCase = true)
                            else -> actions.isNotEmpty()
                        }
                        val cls = resolveClassName(packageName, rawName)
                        val decl = ComponentDecl(
                            type = type,
                            className = cls,
                            rawName = rawName,
                            exportedExplicit = currentExported,
                            effectiveExported = effectiveExported,
                            permission = currentPerm,
                            readPermission = currentReadPerm,
                            authorities = currentAuthorities,
                            actions = actions.toList(),
                        )
                        out.decls.add(decl)
                        val line = buildString {
                            append("$type $rawName exported=${currentExported ?: "默认($effectiveExported)"}")
                            currentPerm?.let {
                                val granted = hasPermission(it)
                                append(" permission=$it(${if (granted) "已授权" else "无权限"})")
                            }
                            currentReadPerm?.let {
                                val granted = hasPermission(it)
                                append(" readPerm=$it(${if (granted) "已授权" else "无权限"})")
                            }
                            currentAuthorities?.let { append(" authorities=$it") }
                            if (actions.isNotEmpty()) append(" actions=$actions")
                        }
                        out.components.add(line)
                    }
                    currentType = null
                    currentName = null
                }
            }
        }
    }

    private fun hasPermission(permission: String): Boolean {
        return try {
            pm.checkPermission(permission, context.packageName) == PackageManager.PERMISSION_GRANTED
        } catch (_: Throwable) {
            false
        }
    }

    /** 项 4：只读执行 `getprop` 并筛选 NWD / CAN / MCU / 车辆相关属性（带短缓存）。 */
    fun readFilteredGetprop(forceRefresh: Boolean = false): Map<String, String> {
        val now = System.currentTimeMillis()
        if (!forceRefresh && cachedGetprop.isNotEmpty() && (now - lastGetpropAtMs) < GETPROP_CACHE_MS) {
            return cachedGetprop
        }
        val filtered = TreeMap<String, String>()
        var process: Process? = null
        var watchdog: Thread? = null
        try {
            process = ProcessBuilder("getprop").redirectErrorStream(true).start()
            val procRef = process
            // 兼容 minSdk 24（Process.waitFor(timeout) 在 API 26 才可用）
            watchdog = Thread {
                try {
                    Thread.sleep(2500L)
                    procRef.destroy()
                } catch (_: InterruptedException) {
                } catch (_: Throwable) {
                }
            }.apply {
                isDaemon = true
                start()
            }

            process.inputStream.bufferedReader().use { reader ->
                var lines = 0
                while (lines < 2500) {
                    val line = reader.readLine() ?: break
                    lines += 1
                    val m = PROP_LINE.matchEntire(line.trim()) ?: continue
                    val key = m.groupValues[1]
                    val value = m.groupValues[2]
                    if (PROP_MATCH.containsMatchIn(key) || PROP_MATCH.containsMatchIn(value)) {
                        filtered[key] = value.take(160)
                    }
                }
            }
            process.waitFor()
        } catch (_: Throwable) {
        } finally {
            watchdog?.interrupt()
            try {
                process?.destroy()
            } catch (_: Throwable) {
            }
        }
        if (filtered.isNotEmpty() || cachedGetprop.isEmpty()) {
            cachedGetprop = filtered
            lastGetpropAtMs = System.currentTimeMillis()
        }
        return cachedGetprop
    }

    /** 项 1a：只读列出正在运行的车辆 / NWD 相关后台服务（Android 7.1 可见系统运行服务）。 */
    @Suppress("DEPRECATION")
    fun probeRunningServices(): Pair<Int, List<String>> {
        val am = context.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
            ?: return 0 to emptyList()
        return try {
            val running = am.getRunningServices(250).orEmpty()
            val matched = running.filter { info ->
                val pkg = info.service.packageName
                val cls = info.service.className
                SERVICE_MATCH.containsMatchIn(pkg) || SERVICE_MATCH.containsMatchIn(cls)
            }.map { info ->
                val shortCls = info.service.shortClassName
                "${info.service.packageName}/$shortCls " +
                    "(pid=${info.pid}, uid=${info.uid}, started=${info.started}, clients=${info.clientCount}, fg=${info.foreground})"
            }.distinct().sorted()
            running.size to matched
        } catch (t: Throwable) {
            0 to listOf("读取失败: ${t.javaClass.simpleName}")
        }
    }

    /** 项 1b：只读反射 `ServiceManager.listServices()`，列出车机/非典型 AOSP 系统 Binder 服务。 */
    @SuppressLint("PrivateApi")
    fun probeSystemBinderServices(): Pair<Int, List<String>> {
        return try {
            val clazz = Class.forName("android.os.ServiceManager")
            val method = clazz.getMethod("listServices")
            val raw = method.invoke(null) as? Array<*> ?: return 0 to emptyList()
            val all = raw.mapNotNull { it?.toString() }.distinct().sorted()
            val matched = all.filter { name ->
                val lower = name.lowercase(Locale.US)
                SERVICE_MATCH.containsMatchIn(lower) ||
                    STANDARD_BINDER_PREFIXES.none { lower.startsWith(it) }
            }.take(50)
            all.size to matched
        } catch (t: Throwable) {
            0 to listOf("ServiceManager 不可读: ${t.javaClass.simpleName}")
        }
    }

    /** 项 2：对核心原厂 Service 与 ContentProvider 执行只读连通性检测（带 15s 缓存）。 */
    fun probeConnectivity(forceRefresh: Boolean = false): String {
        val now = System.currentTimeMillis()
        synchronized(connectivityLock) {
            if (!forceRefresh && cachedConnectivityReport.isNotEmpty() &&
                (now - lastConnectivityAtMs) < CONNECTIVITY_CACHE_MS
            ) {
                return cachedConnectivityReport
            }
        }
        val list = findings ?: scan()
        val priorityPackages = list.filter { p ->
            CORE_PACKAGES.contains(p.packageName) || p.packageName.contains("can")
        }

        val sb = StringBuilder()

        // 2a. Service / AIDL 只读绑定检查（优先排布 com.nwd.can.setting 与已导出服务，不再截断）
        val serviceDecls = priorityPackages
            .flatMap { p -> p.decls.filter { it.type == "service" }.map { p.packageName to it } }
            .sortedByDescending { (pkg, decl) ->
                (if (pkg == "com.nwd.can.setting") 100 else 0) +
                    (if (decl.effectiveExported) 10 else 0)
            }
        sb.append("[Service / AIDL 只读绑定探测 (${serviceDecls.size})]\n")
        if (serviceDecls.isEmpty()) {
            sb.append("(核心包中未声明 Service)\n")
        } else {
            for ((pkg, decl) in serviceDecls) {
                sb.append("- $pkg/${decl.rawName}: ${testServiceBind(pkg, decl)}\n")
            }
        }

        // 2b. ContentProvider 只读查询检查
        val providerChecks = collectProviderTargets(priorityPackages)
        sb.append("\n[ContentProvider 只读查询探测 (${providerChecks.size})]\n")
        if (providerChecks.isEmpty()) {
            sb.append("(核心包中未发现可测 Provider URI)\n")
        } else {
            for (target in providerChecks) {
                sb.append("- ${target.uri}: ${testProviderQuery(target)}\n")
            }
        }

        val result = sb.toString()
        synchronized(connectivityLock) {
            cachedConnectivityReport = result
            lastConnectivityAtMs = System.currentTimeMillis()
        }
        return result
    }

    private fun testServiceBind(pkg: String, decl: ComponentDecl): String {
        if (!decl.effectiveExported) {
            return "跳过绑定：未导出 (exported=${decl.exportedExplicit ?: "默认false"})"
        }
        decl.permission?.let { perm ->
            if (!hasPermission(perm)) {
                return "跳过绑定：缺少权限 ($perm)"
            }
        }

        val latch = CountDownLatch(1)
        var descriptor: String? = null
        var binderAlive: Boolean? = null
        val boundFlag = AtomicBoolean(false)
        val unboundFlag = AtomicBoolean(false)

        val conn = object : ServiceConnection {
            override fun onServiceConnected(name: ComponentName?, service: IBinder?) {
                try {
                    descriptor = service?.interfaceDescriptor
                    binderAlive = service?.isBinderAlive
                } catch (t: Throwable) {
                    descriptor = "读取descriptor异常:${t.javaClass.simpleName}"
                } finally {
                    latch.countDown()
                }
            }

            override fun onServiceDisconnected(name: ComponentName?) {
                latch.countDown()
            }
        }

        return try {
            val intent = Intent().apply {
                decl.actions.firstOrNull()?.let { action = it }
                component = ComponentName(pkg, decl.className)
            }
            val bound = context.bindService(intent, conn, Context.BIND_AUTO_CREATE)
            boundFlag.set(bound)
            if (!bound) {
                "bindService 返回 false（服务不可用或无权限）"
            } else {
                val ok = latch.await(SERVICE_BIND_TIMEOUT_MS, TimeUnit.MILLISECONDS)
                if (!ok) {
                    "bind返回true但${SERVICE_BIND_TIMEOUT_MS}ms内未回调onServiceConnected"
                } else {
                    "可连接! descriptor=${descriptor ?: "(null)"}, alive=$binderAlive"
                }
            }
        } catch (se: SecurityException) {
            "权限拒绝 (${se.message ?: "SecurityException"})"
        } catch (t: Throwable) {
            "绑定异常 (${t.javaClass.simpleName}: ${t.message?.take(60)})"
        } finally {
            if (boundFlag.get() && unboundFlag.compareAndSet(false, true)) {
                try {
                    context.unbindService(conn)
                } catch (_: Throwable) {
                }
            }
        }
    }

    private data class ProviderTarget(
        val uri: String,
        val decl: ComponentDecl? = null,
    )

    private fun collectProviderTargets(priorityPackages: List<PackageFindings>): List<ProviderTarget> {
        val targets = LinkedHashMap<String, ProviderTarget>()
        for (p in priorityPackages) {
            for (decl in p.decls.filter { it.type == "provider" }) {
                val auths = decl.authorities?.split(';')?.map { it.trim() }?.filter { it.isNotEmpty() }.orEmpty()
                for (auth in auths) {
                    val uri = "content://$auth"
                    targets.putIfAbsent(uri, ProviderTarget(uri, decl))
                }
            }
            for (uri in p.uris) {
                val lower = uri.lowercase(Locale.US)
                if (lower.startsWith("content://settings") ||
                    lower.startsWith("content://media") ||
                    lower.startsWith("content://com.android.contacts") ||
                    lower.startsWith("content://downloads")
                ) {
                    continue
                }
                targets.putIfAbsent(uri, ProviderTarget(uri, null))
            }
        }
        return targets.values.take(20)
    }

    private fun testProviderQuery(target: ProviderTarget): String {
        target.decl?.let { decl ->
            if (!decl.effectiveExported) {
                return "未导出 (exported=${decl.exportedExplicit ?: "默认false"})"
            }
            val perm = decl.readPermission ?: decl.permission
            if (perm != null && !hasPermission(perm)) {
                return "缺少读权限 ($perm)"
            }
        }
        return try {
            val cursor = context.contentResolver.query(Uri.parse(target.uri), null, null, null, null)
            if (cursor == null) {
                "返回 null（可能无此Provider或需要表名）"
            } else {
                cursor.use { c ->
                    val cols = c.columnNames?.take(8)?.joinToString(",") ?: ""
                    val preview = if (c.moveToFirst()) {
                        (0 until minOf(c.columnCount, 4)).joinToString(", ") { idx ->
                            val k = c.getColumnName(idx) ?: "c$idx"
                            val v = try {
                                c.getString(idx) ?: "null"
                            } catch (_: Throwable) {
                                "(blob)"
                            }
                            "$k=${v.take(24)}"
                        }
                    } else {
                        ""
                    }
                    "可读取! rows=${c.count}, cols=[$cols]" +
                        if (preview.isNotEmpty()) ", sample={$preview}" else ""
                }
            }
        } catch (se: SecurityException) {
            "权限拒绝 (SecurityException)"
        } catch (t: Throwable) {
            val msg = t.message?.take(60)?.replace('\n', ' ') ?: ""
            "Provider可达但需子路径/参数 (${t.javaClass.simpleName}${if (msg.isNotEmpty()) ": $msg" else ""})"
        }
    }

    /** 读取系统设置表；NWD 内核会把部分 MCU 状态镜像到这里。 */
    fun readSettings(): Map<String, String> {
        val result = TreeMap<String, String>()
        readTable("system", Settings.System.CONTENT_URI, result)
        readTable("global", Settings.Global.CONTENT_URI, result)
        readTable("secure", Settings.Secure.CONTENT_URI, result)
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

    /** 项 5：生成核心包扫描健康度与候选广播截断情况。 */
    fun buildHealthSummary(listeningDiscoveredCount: Int): String {
        val list = findings ?: return "(核心包扫描尚未完成)\n"
        val byPkg = list.associateBy { it.packageName }
        val targetPkgs = (CORE_PACKAGES + list.filter { it.packageName.contains("can") }.map { it.packageName })
            .distinct()

        val sb = StringBuilder()
        val totalUnique = if (totalCandidateActionsCount > 0) {
            totalCandidateActionsCount
        } else {
            list.flatMap { it.actions }.distinct().size
        }
        val vehicleUnique = list.flatMap { it.actions }.distinct().count { isVehicleRelated(it) }
        val truncatedNote = if (totalUnique > MAX_ACTIONS) {
            "（已超上限 $MAX_ACTIONS，截断 ${totalUnique - MAX_ACTIONS} 个非优先广播）"
        } else {
            "（未截断，全部已纳入监听）"
        }
        sb.append("候选广播统计: 扫出唯一=$totalUnique, 车辆相关=$vehicleUnique, 动态监听=$listeningDiscoveredCount $truncatedNote\n")
        sb.append("核心包健康度:\n")
        for (pkg in targetPkgs) {
            val p = byPkg[pkg]
            if (p == null) {
                sb.append("- $pkg: 未安装\n")
                continue
            }
            val blockedReceivers = p.decls.count {
                it.type == "receiver" && (!it.effectiveExported || (it.permission != null && !hasPermission(it.permission)))
            }
            val blockedServices = p.decls.count {
                it.type == "service" && (!it.effectiveExported || (it.permission != null && !hasPermission(it.permission)))
            }
            sb.append("- ${p.packageName} (${p.version.ifEmpty { "?" }}): ")
            sb.append("apk=${if (p.apkReadable) "可读" else "不可读"}, oat=${p.oatCount}, dex=${p.dexCount}, ")
            sb.append("广播=${p.actions.size}/键=${p.keys.size}/AIDL=${p.interfaces.size}/URI=${p.uris.size}")
            if (blockedReceivers > 0 || blockedServices > 0) {
                sb.append(", 受限组件(收=$blockedReceivers/服=$blockedServices)")
            }
            if (p.errors.isNotEmpty()) {
                sb.append(", 错误=${p.errors.joinToString(";")}")
            }
            sb.append('\n')
        }
        return sb.toString()
    }

    fun buildRuntimeProbeSummary(listeningDiscoveredCount: Int): String {
        val sb = StringBuilder()
        sb.append("[核心原厂包扫描健康度]\n")
        sb.append(buildHealthSummary(listeningDiscoveredCount)).append('\n')

        val (totalRunning, matchedRunning) = probeRunningServices()
        sb.append("[运行中系统/车机服务 (命中 ${matchedRunning.size} / 总 $totalRunning)]\n")
        if (matchedRunning.isEmpty()) {
            sb.append("(无匹配运行服务")
            if (Build.VERSION.SDK_INT >= 26) sb.append("；Android 8+ getRunningServices 受限仅可见自身服务")
            sb.append(")\n")
        } else {
            matchedRunning.take(40).forEach { sb.append("- $it\n") }
        }

        val (totalBinder, matchedBinder) = probeSystemBinderServices()
        sb.append("\n[系统 Binder 服务 (筛选 ${matchedBinder.size} / 总 $totalBinder)]\n")
        if (matchedBinder.isEmpty()) {
            sb.append("(未发现可疑/车机 Binder 服务)\n")
        } else {
            matchedBinder.forEach { sb.append("- $it\n") }
        }

        val connSummary = synchronized(connectivityLock) { cachedConnectivityReport }
        sb.append('\n')
        if (connSummary.isEmpty()) {
            sb.append("[Service / ContentProvider 连通性]\n(后台检测尚未完成，请稍候自动刷新或点击右上角刷新)\n")
        } else {
            sb.append(connSummary)
        }
        return sb.toString()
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
        probeConnectivity(forceRefresh = true)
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
                    append("\n=== 完整过滤 getprop ===\n")
                    readFilteredGetprop(forceRefresh = true).forEach { (k, v) -> append("$k = $v\n") }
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
