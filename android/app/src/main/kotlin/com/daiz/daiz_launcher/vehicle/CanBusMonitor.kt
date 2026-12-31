package com.daiz.daiz_launcher.vehicle

import android.Manifest
import android.annotation.SuppressLint
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.provider.Settings
import com.daiz.daiz_launcher.debug.DebugLogger
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * 面向 K2001N（全志 T3）+ 睿志诚 CAN 盒的多通道车辆信息探测与解析器。
 *
 * 安全约束：通过 NWD 原厂 `CanService` AIDL 回调、系统广播、`Settings.System` /
 * `SystemProperties` 探测与可选 GPS 车速兜底采集车辆数据。允许经已绑定的 CanService
 * 发送原厂 `0x41` 查询帧，以持续获取车速、手刹和总里程。启动器自己绝不打开
 * `/dev/ttyS*` 串口，也不向 CAN 盒/MCU 发送空调、车门等控制指令。
 */
class CanBusMonitor(context: Context) {

    companion object {
        private const val PREFS_NAME = "daiz_vehicle_can"
        private const val KEY_CUSTOM_ACTIONS = "custom_can_actions"
        private const val KEY_GPS_FALLBACK = "gps_fallback_enabled"
        private const val KEY_CAR_INFO_REFRESH_INTERVAL = "car_info_refresh_interval_ms"
        private const val DEBUG_TAG = "DaiZCarInfo"

        private const val MAX_LOG_ENTRIES = 120
        private const val EMIT_THROTTLE_MS = 200L
        private const val CAN_SPEED_STALE_MS = 10000L
        private const val CAN_SPEED_STALE_EXTRA_MS = 3000L
        private const val GPS_SPEED_STALE_MS = 8000L
        private const val DEFAULT_CAR_INFO_REFRESH_INTERVAL_MS = 2000L
        private const val SYS_PROP_POLL_MS = 1200L
        private const val BATTERY_QUERY_THROTTLE_MS = 5000L

        // 已在同类 NWD 车机及反编译原厂 APK 中核实的官方广播与系统设置键
        private const val ACTION_BACKCAR_STATE = "com.android.action.ACTION_BACKCAR_STATE_CHANGE"
        private const val ACTION_STATUSBAR_STRING = "com.nwd.android.ACTION_STATUSBAR_STRING"
        private const val ACTION_CAN_BATTERY_VOLTAGE = "com.nwd.action.ACTION_CAN_BATTERY_VOLTAGE"
        private const val ACTION_QUERY_CAN_BATTERY_VOLTAGE = "com.nwd.action.ACTION_QUERY_CAN_BATTERY_VOLTAGE"
        private const val ACTION_HAND_BREAK_STATE_CHANGE = "com.nwd.action.ACTION_HAND_BREAK_STATE_CHANGE"
        private const val SETTING_BACKCAR = "mcu_backcar_state"
        private const val SETTING_HANDBRAKE = "mcu_hand_break"
        private const val PROBE_POLL_MS = 1500L

        private val STATUSBAR_TEMP_REGEX = Regex(
            """(-?\d+(?:\.\d+)?)\s*(℃|°C|℉|°F|C|F)?""",
            RegexOption.IGNORE_CASE,
        )

        private val BUILTIN_CAN_ACTIONS = listOf(
            ACTION_BACKCAR_STATE,
            ACTION_STATUSBAR_STRING,
            ACTION_CAN_BATTERY_VOLTAGE,
            ACTION_HAND_BREAK_STATE_CHANGE,
            "com.nwd.action.ACTION_MCU_STATE_CHANGE",
            "com.nwd.ACTION_ILL_STATE_CHANGE",
            // 诺威达 NWD / K2001N 常见广播
            "com.nwd.action.ACTION_MCU_TO_ARM",
            "com.nwd.action.ACTION_CAN_INFO",
            "com.nwd.action.CAN_DATA",
            "com.nwd.action.CAR_INFO",
            "com.nwd.action.DOOR_INFO",
            "com.nwd.action.RADAR_INFO",
            "com.nwd.action.AC_INFO",
            "com.nwd.action.BACKCAR_STATE",
            "com.nwd.action.KEY_BACKCAR",
            "com.nwd.carinfo.update",
            "com.nwd.canbus.DATA",
            "com.nwd.canbus.REPORT",
            "com.nwd.mcu.DATA",
            // 公版 T3 / 掌讯 / 鼎威 / 翼卡 / 方易通 / 睿志诚常见广播
            "com.car.canbus.data",
            "com.canbus.data",
            "com.canbus.action.DATA",
            "com.canbus.info",
            "com.canbus.door",
            "com.canbus.carinfo",
            "com.tw.canbus.data",
            "com.tw.car.info",
            "com.tw.carinfo",
            "com.tw.service.canbus",
            "com.xyauto.canbus.data",
            "com.xyauto.broadcast.canbus",
            "com.xyauto.broadcast.CAR_INFO",
            "com.forfan.canbus.data",
            "com.forfan.carinfo",
            "com.syu.canbus",
            "com.syu.canbus.data",
            "com.syu.ms.canbus",
            "com.ts.canbus.DATA",
            "com.ts.carinfo",
            "com.microntek.canbus",
            "com.microntek.canbusdisplay",
            "com.microntek.carstate",
            "com.microntek.reverse",
            "com.hiworld.canbus",
            "com.raise.canbus",
            "com.rzc.canbus",
            "android.intent.action.CANBUS_DATA",
            "android.intent.action.CAR_INFO",
            "android.intent.action.CAR_DOOR",
            "android.intent.action.BACKCAR",
            "android.intent.action.REVERSE",
            "com.car.reverse",
            "com.car.door",
            "com.android.car.canbus",
            "com.android.internal.car.CAN_DATA",
        )

        private val PROBE_SYS_PROPERTIES = listOf(
            "ro.board.platform",
            "ro.product.device",
            "ro.product.model",
            "ro.build.display.id",
            "ro.nwd.version",
            "sys.mcu.version",
            "persist.sys.mcu.version",
            "persist.sys.canbus.type",
            "sys.car.reverse",
            "persist.sys.backcar",
            "sys.backcar.state",
            "sys.mcu.reverse",
            "sys.nwd.backcar",
            "sys.car.speed",
            "sys.can.speed",
            "sys.car.gear",
            "sys.car.door",
        )

        private val PACKAGE_KEYWORDS = listOf(
            "canbus",
            ".can",
            "can_",
            "_can",
            "mcu",
            "carinfo",
            "carsetting",
            "carset",
            "vehicle",
            "nwd",
            "forfan",
            "xyauto",
            "syu",
            "rzc",
            "raise",
            "hiworld",
            "microntek",
        )

        private val PACKAGE_EXCLUDES = listOf(
            "com.daiz.daiz_launcher",
            "com.android.camera",
            "com.android.calendar",
            "com.android.calculator",
            "com.autonavi",
            "cn.kuwo",
        )
    }

    private data class LogEntry(
        val timestampMs: Long,
        val source: String,
        val action: String,
        val summary: String,
        val hex: String = "",
    ) {
        fun toMap(): Map<String, Any?> = mapOf(
            "timestampMs" to timestampMs,
            "source" to source,
            "action" to action,
            "summary" to summary,
            "hex" to hex,
        )
    }

    private class ActionHit(var count: Int, var lastSummary: String, var lastAtMs: Long)

    private val appContext = context.applicationContext
    private val probe = NwdInterfaceProbe(appContext)
    private val probeThread = HandlerThread("vehicle-probe").apply { start() }
    private val probeHandler = Handler(probeThread.looper)
    private val actionHits = LinkedHashMap<String, ActionHit>()

    @Volatile private var discoveredActions: Set<String> = emptySet()
    @Volatile private var running = false
    @Volatile private var probeMode = false
    private var discoveryRequested = false
    private var settingsBaseline: Map<String, String>? = null
    private var lastBackcarSetting: Int? = null
    private var lastHandbrakeSetting: Int? = null

    private val prefs = appContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val locationManager =
        appContext.getSystemService(Context.LOCATION_SERVICE) as? LocationManager

    private val lock = Any()
    private val logBuffer = ArrayDeque<LogEntry>(MAX_LOG_ENTRIES)

    private var listener: ((Map<String, Any?>) -> Unit)? = null
    private var receiverRegistered = false
    private var gpsListening = false
    private var propPollingActive = false

    private var customActions: List<String> = loadCustomActions()
    private var gpsFallbackEnabled: Boolean = prefs.getBoolean(KEY_GPS_FALLBACK, true)
    private var carInfoRefreshHold = false
    private var carInfoRefreshEnabled = false
    private var carInfoRefreshIntervalMs: Long = normalizeCarInfoRefreshIntervalMs(
        prefs.getLong(KEY_CAR_INFO_REFRESH_INTERVAL, DEFAULT_CAR_INFO_REFRESH_INTERVAL_MS),
    )
    private var lastCarInfoRequestAtMs = 0L
    private var lastCarInfoRequestError = ""
    private var carInfoRefreshPauseReason = "尚未同步页面策略"
    private var lastLoggedCarInfoRequestError = ""

    // 车辆状态字段
    private var canConnected = false
    private var activeSource = ""
    private var lastBroadcastAction = ""
    private var lastFrameHex = ""
    private var receivedBroadcastCount = 0
    private var updatedAtMs = 0L

    private var aidlBound = false
    private var aidlAuthOk = false
    private var aidlAuthLabel = ""
    private var aidlLastError = ""
    private var lastAidlStateSignature = ""
    private var lastAidlSummarySignature = ""
    private var lastBatteryQueryAtMs = 0L

    private var canSpeedKmh: Double? = null
    private var canSpeedUpdatedAtMs = 0L
    private var gpsSpeedKmh: Double? = null
    private var gpsSpeedUpdatedAtMs = 0L

    private var gear: String? = null
    private var isReverse = false
    private var handbrakeEngaged: Boolean? = null

    private var frontLeftDoor: Boolean? = null
    private var frontRightDoor: Boolean? = null
    private var rearLeftDoor: Boolean? = null
    private var rearRightDoor: Boolean? = null
    private var trunkOpen: Boolean? = null
    private var hoodOpen: Boolean? = null

    private var rpm: Int? = null
    private var batteryVoltage: Double? = null
    private var batteryVoltageDecimalAtMs = 0L
    private var fuelConsumption: Double? = null
    private var fuelLevelPercent: Int? = null
    private var mileageKm: Double? = null
    private var outdoorTempC: Double? = null
    private var driverSeatbeltBuckled: Boolean? = null
    private var acOn: Boolean? = null
    private var acRecircOn: Boolean? = null
    private var acSyncOn: Boolean? = null
    private var acFanLevel: Int? = null
    private var acLeftTempLabel: String? = null
    private var acRightTempLabel: String? = null
    private var acAirInfoOn: Boolean? = null

    private var cachedCanPackages: List<String>? = null
    private var lastSystemProperties: Map<String, String> = emptyMap()

    private var lastEmittedAtMs = 0L
    private var lastEmittedSignature = ""
    private var pendingEmitRunnable: Runnable? = null

    private val nwdCanClient = NwdCanServiceClient(
        context = appContext,
        workerHandler = probeHandler,
        listener = object : NwdCanServiceClient.Listener {
            override fun onAidlStateChanged(
                bound: Boolean,
                authOk: Boolean,
                authLabel: String,
                descriptor: String,
                lastError: String,
            ) {
                handleAidlStateChanged(bound, authOk, authLabel, descriptor, lastError)
            }

            override fun onAidlPacket(packet: NwdCanServiceClient.DecodedPacket) {
                handleAidlPacket(packet)
            }
        },
    )

    private val broadcastReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent == null) return
            handleBroadcastIntent(intent)
        }
    }

    private val gpsListener = object : LocationListener {
        override fun onLocationChanged(location: Location) {
            if (!location.hasSpeed()) return
            val kmh = location.speed * 3.6
            val sanitized = if (kmh < 1.0) 0.0 else (kmh * 10.0).roundToInt() / 10.0
            synchronized(lock) {
                gpsSpeedKmh = sanitized
                gpsSpeedUpdatedAtMs = System.currentTimeMillis()
                updatedAtMs = gpsSpeedUpdatedAtMs
            }
            scheduleEmit()
        }

        @Deprecated("Deprecated in Java")
        override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
        override fun onProviderEnabled(provider: String) {}
        override fun onProviderDisabled(provider: String) {}
    }

    private val sysPropPollRunnable = object : Runnable {
        override fun run() {
            if (!propPollingActive) return
            probeSystemProperties(appendToLog = false)
            mainHandler.postDelayed(this, SYS_PROP_POLL_MS)
        }
    }

    /** 在后台线程轮询：NWD 内核写入设置时不一定通知 ContentObserver。 */
    private val settingsPollRunnable = object : Runnable {
        override fun run() {
            if (!running) return
            pollBackcarSetting()
            pollHandbrakeSetting()
            if (probeMode) captureSettingChanges()
            probeHandler.postDelayed(this, if (probeMode) PROBE_POLL_MS else SYS_PROP_POLL_MS)
        }
    }

    private val carInfoRefreshRunnable = object : Runnable {
        override fun run() {
            val shouldRun: Boolean
            val interval: Long
            synchronized(lock) {
                shouldRun = running && carInfoRefreshEnabled
                interval = carInfoRefreshIntervalMs
            }
            if (!shouldRun) {
                DebugLogger.i(DEBUG_TAG, "refresh loop skipped running=$running enabled=${synchronized(lock) { carInfoRefreshEnabled }}")
                return
            }
            performCarInfoRefresh()
            probeHandler.postDelayed(this, interval)
        }
    }

    private fun pollBackcarSetting() {
        val value = try {
            Settings.System.getInt(appContext.contentResolver, SETTING_BACKCAR)
        } catch (_: Throwable) {
            return
        }
        if (value == lastBackcarSetting) return
        val hadPrior = lastBackcarSetting != null
        lastBackcarSetting = value
        val now = System.currentTimeMillis()
        synchronized(lock) {
            isReverse = value != 0
            if (isReverse) gear = "R" else if (gear == "R") gear = null
            if (value != 0 || (hadPrior && activeSource.isEmpty())) {
                activeSource = "settings:$SETTING_BACKCAR"
            }
            updatedAtMs = now
            appendLogLocked(LogEntry(now, "setting", SETTING_BACKCAR, "value=$value"))
        }
        mainHandler.post { scheduleEmit() }
    }

    private fun pollHandbrakeSetting() {
        val value = try {
            Settings.System.getInt(appContext.contentResolver, SETTING_HANDBRAKE)
        } catch (_: Throwable) {
            return
        }
        if (value == lastHandbrakeSetting) return
        lastHandbrakeSetting = value
        val now = System.currentTimeMillis()
        synchronized(lock) {
            handbrakeEngaged = value != 0
            updatedAtMs = now
            appendLogLocked(LogEntry(now, "setting", SETTING_HANDBRAKE, "value=$value"))
        }
        mainHandler.post { scheduleEmit() }
    }

    private fun captureSettingChanges() {
        val current = probe.readSettings()
        val previous = settingsBaseline
        settingsBaseline = current
        if (previous == null) return
        val now = System.currentTimeMillis()
        synchronized(lock) {
            for ((key, value) in current) {
                val old = previous[key]
                if (old == value || key == "system/$SETTING_BACKCAR") continue
                appendLogLocked(LogEntry(now, "setting", key, "${old ?: "(无)"} -> $value"))
            }
        }
    }

    /** 首次运行或固件变化时提取原厂应用的广播名，随后动态加入监听。 */
    private fun ensureDiscovery() {
        if (discoveryRequested) return
        discoveryRequested = true
        probeHandler.post {
            try {
                discoveredActions = probe.cachedActions() ?: run {
                    probe.scan()
                    probe.cachedActions().orEmpty()
                }
            } catch (_: Throwable) {
                return@post
            }
            mainHandler.post {
                if (receiverRegistered && discoveredActions.isNotEmpty()) {
                    unregisterBroadcastReceiver()
                    registerBroadcastReceiver()
                }
            }
        }
    }

    /** 诊断页打开期间启用：完整扫描接口、测试连通性，并记录系统设置表的变化。 */
    fun setProbeMode(enabled: Boolean): Boolean {
        probeMode = enabled
        if (enabled) {
            start()
            queryBatteryVoltageIfThrottled()
            probeHandler.post {
                settingsBaseline = null
                try {
                    probe.scan()
                    val latest = probe.cachedActions().orEmpty()
                    if (latest.isNotEmpty() && latest != discoveredActions) {
                        discoveredActions = latest
                        mainHandler.post {
                            if (receiverRegistered) {
                                unregisterBroadcastReceiver()
                                registerBroadcastReceiver()
                            }
                        }
                    }
                    probe.probeConnectivity(forceRefresh = true)
                } catch (_: Throwable) {
                }
            }
        } else if (!shouldKeepMonitorRunning()) {
            stop()
        }
        return true
    }

    fun exportAnalysis(): String {
        val report = getDiagnostics()["reportText"] as String
        return probe.export(report)
    }

    fun dispose() {
        probeMode = false
        synchronized(lock) {
            carInfoRefreshHold = false
            carInfoRefreshEnabled = false
            carInfoRefreshPauseReason = "监控已释放"
        }
        DebugLogger.i(DEBUG_TAG, "monitor dispose, stop CarInfo refresh")
        stopCarInfoRefreshLoop()
        setListener(null)
        probeThread.quitSafely()
    }

    private fun allActions(): List<String> = synchronized(lock) {
        (BUILTIN_CAN_ACTIONS + customActions + discoveredActions).distinct()
    }

    fun start() {
        running = true
        ensureDiscovery()
        probeHandler.removeCallbacks(settingsPollRunnable)
        probeHandler.post(settingsPollRunnable)
        registerBroadcastReceiver()
        nwdCanClient.start()
        queryBatteryVoltageIfThrottled()
        updateGpsSubscription()
        startPropPolling()
        if (synchronized(lock) { carInfoRefreshEnabled }) {
            scheduleCarInfoRefresh(immediate = true)
        }
    }

    fun stop() {
        running = false
        DebugLogger.i(DEBUG_TAG, "monitor stop, pause CarInfo refresh loop")
        stopCarInfoRefreshLoop()
        probeHandler.removeCallbacks(settingsPollRunnable)
        nwdCanClient.stop()
        stopPropPolling()
        stopGpsListening()
        unregisterBroadcastReceiver()
        pendingEmitRunnable?.let { mainHandler.removeCallbacks(it) }
        pendingEmitRunnable = null
    }

    fun setListener(callback: ((Map<String, Any?>) -> Unit)?) {
        synchronized(lock) {
            listener = callback
        }
        if (callback != null) {
            start()
            probeSystemProperties(appendToLog = false)
            emitNow(force = true)
        } else if (!shouldKeepMonitorRunning()) {
            stop()
        }
    }

    fun setCarInfoRefreshPolicy(enabled: Boolean, intervalMs: Long): Boolean {
        val normalized = normalizeCarInfoRefreshIntervalMs(intervalMs)
        val previousEnabled: Boolean
        val previousInterval: Long
        synchronized(lock) {
            previousEnabled = carInfoRefreshEnabled
            previousInterval = carInfoRefreshIntervalMs
            carInfoRefreshHold = true
            carInfoRefreshEnabled = enabled
            carInfoRefreshIntervalMs = normalized
            carInfoRefreshPauseReason = if (enabled) "" else "页面暂停"
            prefs.edit().putLong(KEY_CAR_INFO_REFRESH_INTERVAL, normalized).apply()
        }
        DebugLogger.i(
            DEBUG_TAG,
            "policy enabled=$enabled intervalMs=$normalized previousEnabled=$previousEnabled previousIntervalMs=$previousInterval pause=${if (enabled) "none" else "页面暂停"}",
        )
        start()
        if (enabled) {
            scheduleCarInfoRefresh(immediate = true)
        } else {
            stopCarInfoRefreshLoop()
        }
        return true
    }

    fun hasLocationPermission(): Boolean {
        val fine = appContext.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED
        val coarse = appContext.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED
        return fine || coarse
    }

    fun hasWriteSettingsPermission(): Boolean = nwdCanClient.hasWriteSettingsPermission()

    fun onLocationPermissionUpdated() {
        updateGpsSubscription()
        emitNow(force = true)
    }

    fun setGpsFallbackEnabled(enabled: Boolean): Boolean {
        synchronized(lock) {
            gpsFallbackEnabled = enabled
            prefs.edit().putBoolean(KEY_GPS_FALLBACK, enabled).apply()
            if (!enabled) {
                gpsSpeedKmh = null
                gpsSpeedUpdatedAtMs = 0L
            }
        }
        updateGpsSubscription()
        emitNow(force = true)
        return true
    }

    fun setCustomActions(actions: List<String>): Boolean {
        val normalized = actions
            .map { it.trim() }
            .filter { it.isNotEmpty() }
            .distinct()
        synchronized(lock) {
            customActions = normalized
            prefs.edit().putString(KEY_CUSTOM_ACTIONS, normalized.joinToString("\n")).apply()
        }
        if (receiverRegistered) {
            unregisterBroadcastReceiver()
            registerBroadcastReceiver()
        }
        return true
    }

    fun clearLogs(): Boolean {
        synchronized(lock) {
            logBuffer.clear()
            actionHits.clear()
        }
        return true
    }

    fun getSnapshot(): Map<String, Any?> {
        probeSystemProperties(appendToLog = false)
        return buildSnapshotMap()
    }

    fun getDiagnostics(): Map<String, Any?> {
        queryBatteryVoltageIfThrottled()
        val packages = scanCanPackages()
        val props = probeSystemProperties(appendToLog = false, includeFullGetprop = true)
        try {
            probe.scan()
            probe.probeConnectivity(forceRefresh = false)
        } catch (_: Throwable) {
        }
        val snap = buildSnapshotMap()
        val probeText = buildProbeSummary()
        return synchronized(lock) {
            mapOf(
                "receiverRegistered" to receiverRegistered,
                "listeningActionCount" to allActions().size,
                "customActions" to customActions,
                "gpsFallbackEnabled" to gpsFallbackEnabled,
                "hasLocationPermission" to hasLocationPermission(),
                "hasWriteSettingsPermission" to hasWriteSettingsPermission(),
                "gpsActive" to gpsListening,
                "canConnected" to canConnected,
                "activeSource" to activeSource,
                "lastBroadcastAction" to lastBroadcastAction,
                "lastFrameHex" to lastFrameHex,
                "receivedBroadcastCount" to receivedBroadcastCount,
                "aidlBound" to aidlBound,
                "aidlAuthOk" to aidlAuthOk,
                "aidlAuthLabel" to aidlAuthLabel,
                "aidlPacketCount" to nwdCanClient.receivedPacketCount,
                "aidlLastPacketType" to nwdCanClient.lastPacketType,
                "aidlLastError" to aidlLastError,
                "carInfoRefreshEnabled" to carInfoRefreshEnabled,
                "carInfoRefreshIntervalMs" to carInfoRefreshIntervalMs,
                "lastCarInfoRequestAtMs" to lastCarInfoRequestAtMs,
                "carInfoRefreshPauseReason" to carInfoRefreshPauseReason,
                "detectedCanPackages" to packages,
                "systemProperties" to props,
                "snapshot" to snap,
                "logs" to logBuffer.toList().reversed().map { it.toMap() },
                "probeText" to probeText,
                "reportText" to buildDiagnosticReportLocked(packages, props, snap, probeText),
            )
        }
    }

    private fun queryBatteryVoltageIfThrottled() {
        val now = System.currentTimeMillis()
        synchronized(lock) {
            if (now - lastBatteryQueryAtMs < BATTERY_QUERY_THROTTLE_MS) return
            lastBatteryQueryAtMs = now
        }
        try {
            appContext.sendBroadcast(Intent(ACTION_QUERY_CAN_BATTERY_VOLTAGE))
        } catch (_: Throwable) {
        }
    }

    private fun shouldKeepMonitorRunning(): Boolean {
        return probeMode || synchronized(lock) { listener != null || carInfoRefreshHold }
    }

    private fun normalizeCarInfoRefreshIntervalMs(intervalMs: Long): Long {
        return when (intervalMs) {
            5000L, 10000L -> intervalMs
            else -> DEFAULT_CAR_INFO_REFRESH_INTERVAL_MS
        }
    }

    private fun canSpeedStaleMsLocked(): Long {
        return max(CAN_SPEED_STALE_MS, carInfoRefreshIntervalMs + CAN_SPEED_STALE_EXTRA_MS)
    }

    private fun scheduleCarInfoRefresh(immediate: Boolean) {
        probeHandler.removeCallbacks(carInfoRefreshRunnable)
        val enabled = synchronized(lock) { running && carInfoRefreshEnabled }
        if (!enabled) {
            DebugLogger.i(
                DEBUG_TAG,
                "schedule skipped running=$running enabled=${synchronized(lock) { carInfoRefreshEnabled }} pause=${synchronized(lock) { carInfoRefreshPauseReason }}",
            )
            return
        }
        if (immediate) {
            DebugLogger.i(DEBUG_TAG, "schedule immediate CarInfo refresh")
            probeHandler.post(carInfoRefreshRunnable)
        } else {
            val interval = synchronized(lock) { carInfoRefreshIntervalMs }
            DebugLogger.i(DEBUG_TAG, "schedule delayed CarInfo refresh intervalMs=$interval")
            probeHandler.postDelayed(carInfoRefreshRunnable, interval)
        }
    }

    private fun stopCarInfoRefreshLoop() {
        probeHandler.removeCallbacks(carInfoRefreshRunnable)
        DebugLogger.i(
            DEBUG_TAG,
            "stop CarInfo refresh loop pause=${synchronized(lock) { carInfoRefreshPauseReason.ifEmpty { "none" } }}",
        )
    }

    private fun performCarInfoRefresh() {
        val interval = synchronized(lock) { carInfoRefreshIntervalMs }
        DebugLogger.i(
            DEBUG_TAG,
            "perform refresh bound=${nwdCanClient.isBound} auth=${nwdCanClient.isAuthOk} intervalMs=$interval",
        )
        val err = nwdCanClient.requestCarInfoQueries()
        val now = System.currentTimeMillis()
        synchronized(lock) {
            lastCarInfoRequestAtMs = now
            lastCarInfoRequestError = err ?: ""
            if (err != null && err != lastLoggedCarInfoRequestError) {
                lastLoggedCarInfoRequestError = err
                appendLogLocked(
                    LogEntry(now, "aidl_query", NwdCanServiceClient.CAN_SERVICE_CLS, "0x41 查询失败: $err"),
                )
            } else if (err == null) {
                lastLoggedCarInfoRequestError = ""
            }
        }
        if (err != null) {
            DebugLogger.w(DEBUG_TAG, "perform refresh failed: $err")
        } else {
            DebugLogger.i(DEBUG_TAG, "perform refresh sent, waiting CarInfo callback")
        }
    }

    private fun handleAidlStateChanged(
        bound: Boolean,
        authOk: Boolean,
        authLabel: String,
        descriptor: String,
        lastError: String,
    ) {
        val now = System.currentTimeMillis()
        val sig = "$bound|$authOk|$authLabel|$descriptor|$lastError"
        var shouldQueryBattery = false
        synchronized(lock) {
            aidlBound = bound
            aidlAuthOk = authOk
            aidlAuthLabel = authLabel
            aidlLastError = lastError
            if (bound && authOk) {
                canConnected = true
                if (activeSource.isEmpty() || activeSource.startsWith("settings:")) {
                    activeSource = "aidl:CanService($authLabel)"
                }
                updatedAtMs = now
                shouldQueryBattery = true
            } else if (!bound && activeSource.startsWith("aidl:CanService(")) {
                canConnected = false
                activeSource = ""
            }
            if (sig != lastAidlStateSignature) {
                lastAidlStateSignature = sig
                val summary = buildString {
                    append("bound=").append(bound)
                    append(", auth=").append(authOk)
                    if (authLabel.isNotEmpty()) append(", label=").append(authLabel)
                    if (descriptor.isNotEmpty()) append(", desc=").append(descriptor)
                    if (lastError.isNotEmpty()) append(", err=").append(lastError)
                }
                appendLogLocked(LogEntry(now, "aidl_state", NwdCanServiceClient.CAN_SERVICE_CLS, summary))
            }
        }
        if (shouldQueryBattery) {
            queryBatteryVoltageIfThrottled()
        }
        if (bound && authOk && synchronized(lock) { carInfoRefreshEnabled }) {
            DebugLogger.i(DEBUG_TAG, "AIDL ready, trigger CarInfo refresh label=$authLabel")
            scheduleCarInfoRefresh(immediate = true)
        } else if (synchronized(lock) { carInfoRefreshEnabled }) {
            DebugLogger.w(
                DEBUG_TAG,
                "AIDL not ready for refresh bound=$bound auth=$authOk err=$lastError",
            )
        }
        mainHandler.post { scheduleEmit() }
    }

    private fun handleAidlPacket(packet: NwdCanServiceClient.DecodedPacket) {
        val now = System.currentTimeMillis()
        if (packet.isRawNon6E) {
            val parsedRzc = parseRzcFrames(packet.rawBytes, "aidl:${packet.channel}")
            if (!parsedRzc) {
                val logSig = "raw|${packet.hex}"
                synchronized(lock) {
                    canConnected = true
                    if (activeSource.isEmpty() || activeSource.startsWith("aidl:CanService(")) {
                        activeSource = "aidl:${packet.channel}"
                    }
                    lastFrameHex = packet.hex
                    updatedAtMs = now
                    if (logSig != lastAidlSummarySignature) {
                        lastAidlSummarySignature = logSig
                        appendLogLocked(
                            LogEntry(
                                timestampMs = now,
                                source = "aidl_${packet.channel}",
                                action = packet.typeLabel,
                                summary = packet.summary,
                                hex = packet.hex,
                            )
                        )
                    }
                }
            }
            mainHandler.post { scheduleEmit() }
            return
        }

        packet.carInfo?.let { info ->
            DebugLogger.i(
                DEBUG_TAG,
                "CarInfo callback speed=${info.instantSpeedKmh} hb=${info.handbrakeEngaged} mile=${info.drivingMileKm ?: info.canDriverMileageKm} rpm=${info.rpm} hex=${packet.hex}",
            )
        }

        synchronized(lock) {
            canConnected = true
            activeSource = "aidl:CanService/${packet.typeLabel}"
            lastFrameHex = packet.hex
            updatedAtMs = now

            packet.carInfo?.let { info ->
                info.instantSpeedKmh?.let { spd ->
                    canSpeedKmh = (spd * 10.0).roundToInt() / 10.0
                    canSpeedUpdatedAtMs = now
                }
                info.rpm?.let { rpm = it }
                val effectiveMile = info.drivingMileKm ?: info.canDriverMileageKm
                effectiveMile?.let { mileageKm = (it * 10.0).roundToInt() / 10.0 }
                info.handbrakeEngaged?.let { handbrakeEngaged = it }
                info.oilSurplusPercent?.let { fuelLevelPercent = it }
                info.batteryVoltageInt?.let { intVolt ->
                    val existing = batteryVoltage
                    val hasRecentDecimal = existing != null &&
                        (now - batteryVoltageDecimalAtMs) <= 60_000L &&
                        floor(existing) == intVolt.toDouble()
                    if (!hasRecentDecimal) {
                        batteryVoltage = intVolt.toDouble()
                    }
                }
                val fuel = info.averageFuel ?: info.instantFuel
                fuel?.let { fuelConsumption = (it * 10.0).roundToInt() / 10.0 }
                driverSeatbeltBuckled = info.driverSeatbeltBuckled
            }

            packet.doorInfo?.let { door ->
                frontLeftDoor = door.frontLeft
                frontRightDoor = door.frontRight
                rearLeftDoor = door.rearLeft
                rearRightDoor = door.rearRight
                trunkOpen = door.trunk
                hoodOpen = door.hood
            }

            packet.acInfo?.let { ac ->
                acOn = ac.acOn
                acRecircOn = ac.recircOn
                acSyncOn = ac.syncOn
                acFanLevel = ac.fanLevel
                acLeftTempLabel = ac.leftTempLabel
                acRightTempLabel = ac.rightTempLabel
                acAirInfoOn = ac.airInfoOn
            }

            val logSig = "${packet.typeLabel}|${packet.summary}"
            if (logSig != lastAidlSummarySignature) {
                lastAidlSummarySignature = logSig
                appendLogLocked(
                    LogEntry(
                        timestampMs = now,
                        source = "aidl_${packet.channel}",
                        action = packet.typeLabel,
                        summary = packet.summary,
                        hex = packet.hex,
                    )
                )
            }
        }
        mainHandler.post { scheduleEmit() }
    }

    private fun loadCustomActions(): List<String> {
        val raw = prefs.getString(KEY_CUSTOM_ACTIONS, "") ?: ""
        return raw.split('\n', ',', ';')
            .map { it.trim() }
            .filter { it.isNotEmpty() }
            .distinct()
    }

    private fun registerBroadcastReceiver() {
        if (receiverRegistered) return
        val filter = IntentFilter()
        for (action in allActions()) {
            filter.addAction(action)
        }
        try {
            if (Build.VERSION.SDK_INT >= 33) {
                appContext.registerReceiver(broadcastReceiver, filter, Context.RECEIVER_EXPORTED)
            } else {
                @Suppress("DEPRECATION")
                appContext.registerReceiver(broadcastReceiver, filter)
            }
            receiverRegistered = true
        } catch (_: Throwable) {
            receiverRegistered = false
        }
    }

    private fun unregisterBroadcastReceiver() {
        if (!receiverRegistered) return
        try {
            appContext.unregisterReceiver(broadcastReceiver)
        } catch (_: Throwable) {
        }
        receiverRegistered = false
    }

    private fun startPropPolling() {
        if (propPollingActive) return
        propPollingActive = true
        mainHandler.removeCallbacks(sysPropPollRunnable)
        mainHandler.postDelayed(sysPropPollRunnable, SYS_PROP_POLL_MS)
    }

    private fun stopPropPolling() {
        propPollingActive = false
        mainHandler.removeCallbacks(sysPropPollRunnable)
    }

    @SuppressLint("MissingPermission")
    private fun updateGpsSubscription() {
        val shouldListen = synchronized(lock) {
            listener != null && gpsFallbackEnabled && hasLocationPermission()
        }
        if (!shouldListen) {
            stopGpsListening()
            return
        }
        if (gpsListening) return
        val lm = locationManager ?: return
        try {
            if (lm.allProviders.contains(LocationManager.GPS_PROVIDER)) {
                lm.requestLocationUpdates(
                    LocationManager.GPS_PROVIDER,
                    1000L,
                    0f,
                    gpsListener,
                    Looper.getMainLooper(),
                )
                gpsListening = true
            }
        } catch (_: Throwable) {
            gpsListening = false
        }
    }

    private fun stopGpsListening() {
        if (!gpsListening) return
        try {
            locationManager?.removeUpdates(gpsListener)
        } catch (_: Throwable) {
        }
        gpsListening = false
    }

    private fun handleBroadcastIntent(intent: Intent) {
        val action = intent.action ?: return
        val now = System.currentTimeMillis()
        val extras = intent.extras
        val extrasMap = LinkedHashMap<String, Any?>()
        var hexSummary = ""

        // 原厂广播可能携带本应用没有的 Parcelable，解包会抛异常，不能让桌面崩溃
        val extraKeys = try {
            extras?.keySet()?.toList().orEmpty()
        } catch (t: Throwable) {
            extrasMap["(无法解包)"] = t.javaClass.simpleName
            emptyList()
        }
        if (extras != null) {
            for (key in extraKeys) {
                @Suppress("DEPRECATION")
                val value = try {
                    extras.get(key)
                } catch (t: Throwable) {
                    "(无法解包 ${t.javaClass.simpleName})"
                }
                extrasMap[key] = value
                val rawBytes = extractByteArray(value)
                if (rawBytes != null && rawBytes.isNotEmpty()) {
                    val hex = bytesToHex(rawBytes)
                    if (hexSummary.isEmpty()) hexSummary = hex
                    parseRzcFrames(rawBytes, action)
                } else if (value is String) {
                    val maybeBytes = tryParseHexString(value)
                    if (maybeBytes != null && maybeBytes.isNotEmpty()) {
                        val hex = bytesToHex(maybeBytes)
                        if (hexSummary.isEmpty()) hexSummary = hex
                        parseRzcFrames(maybeBytes, action)
                    }
                }
            }
        }

        val parsedAnything = parseStructuredExtras(action, extrasMap, now)

        // 广播可能早于设置写入，立即读一次并稍后复查；Extras 含义未验证，不直接采用
        if (action == ACTION_BACKCAR_STATE) {
            probeHandler.post { pollBackcarSetting() }
            probeHandler.postDelayed({ pollBackcarSetting() }, 300L)
        }

        val preview = buildExtrasPreview(extrasMap)
        synchronized(lock) {
            val hit = actionHits[action]
            val repeated = hit != null && hit.lastSummary == preview
            if (hit == null) {
                actionHits[action] = ActionHit(1, preview, now)
            } else {
                hit.count += 1
                hit.lastSummary = preview
                hit.lastAtMs = now
            }
            receivedBroadcastCount += 1
            lastBroadcastAction = action
            if (hexSummary.isNotEmpty()) {
                lastFrameHex = hexSummary
            }
            if (parsedAnything) {
                canConnected = true
                activeSource = "broadcast:$action"
                updatedAtMs = now
            }
            // 内容重复的广播只计数，避免把有变化的记录挤出日志
            if (!repeated) appendLogLocked(
                LogEntry(
                    timestampMs = now,
                    source = "broadcast",
                    action = action,
                    summary = if (preview.isEmpty()) "(无 Extras)" else preview,
                    hex = hexSummary,
                )
            )
        }
        scheduleEmit()
    }

    private fun extractByteArray(value: Any?): ByteArray? {
        return when (value) {
            is ByteArray -> value
            is IntArray -> ByteArray(value.size) { i -> (value[i] and 0xFF).toByte() }
            else -> null
        }
    }

    private fun tryParseHexString(raw: String): ByteArray? {
        val trimmed = raw.trim()
        if (!trimmed.contains("2E", ignoreCase = true) && !trimmed.contains("2e")) return null
        val tokens = trimmed.split(Regex("[\\s,:-]+")).filter { it.isNotEmpty() }
        if (tokens.size < 4 || tokens.size > 64) return null
        val bytes = ByteArray(tokens.size)
        for (i in tokens.indices) {
            val token = tokens[i].removePrefix("0x").removePrefix("0X")
            if (token.length !in 1..2) return null
            val b = token.toIntOrNull(16) ?: return null
            bytes[i] = b.toByte()
        }
        return bytes
    }

    /**
     * 解析睿志诚（RZC / Raise）标准帧：0x2E [DataType] [Length] [Payload...] [Checksum]
     */
    private fun parseRzcFrames(data: ByteArray, action: String): Boolean {
        var idx = 0
        var parsedAny = false
        while (idx + 4 < data.size) {
            if ((data[idx].toInt() and 0xFF) != 0x2E) {
                idx += 1
                continue
            }
            val dataType = data[idx + 1].toInt() and 0xFF
            val len = data[idx + 2].toInt() and 0xFF
            val frameEnd = idx + 3 + len // checksum index
            if (len > 48 || frameEnd >= data.size) {
                idx += 1
                continue
            }

            var sum = dataType + len
            for (i in 0 until len) {
                sum += data[idx + 3 + i].toInt() and 0xFF
            }
            val expectedXor = (sum and 0xFF) xor 0xFF
            val expectedSum = sum and 0xFF
            val actualChecksum = data[frameEnd].toInt() and 0xFF

            if (actualChecksum != expectedXor && actualChecksum != expectedSum) {
                idx += 1
                continue
            }

            val payload = ByteArray(len) { i -> data[idx + 3 + i] }
            applyRzcPayload(dataType, payload, action)
            if (dataType == 0x41) {
                DebugLogger.i(
                    DEBUG_TAG,
                    "raw 0x41 frame action=$action payload=${bytesToHex(payload)}",
                )
            }
            parsedAny = true
            idx = frameEnd + 1
        }
        return parsedAny
    }

    private fun applyRzcPayload(dataType: Int, payload: ByteArray, action: String) {
        val now = System.currentTimeMillis()
        val payloadHex = bytesToHex(payload)
        var parsedDesc = ""

        when (dataType) {
            // 常见睿志诚基础车门/状态帧 (如 0x24 / 0x28)
            0x24 -> {
                if (payload.isNotEmpty()) {
                    val b0 = payload[0].toInt() and 0xFF
                    // bit0: 倒车状态（部分车型在 byte0 bit0 或 bit1；若 b0 位定义明显才写入）
                    if (payload.size >= 2) {
                        val b1 = payload[1].toInt() and 0xFF
                        // 常见睿志诚 0x24 byte1: bit0..bit5 车门位（某些车型为 byte0）
                        val fl = (b1 and 0x01) != 0
                        val fr = (b1 and 0x02) != 0
                        val rl = (b1 and 0x04) != 0
                        val rr = (b1 and 0x08) != 0
                        val trunk = (b1 and 0x10) != 0
                        val hood = (b1 and 0x20) != 0
                        synchronized(lock) {
                            frontLeftDoor = fl
                            frontRightDoor = fr
                            rearLeftDoor = rl
                            rearRightDoor = rr
                            trunkOpen = trunk
                            hoodOpen = hood
                            if ((b0 and 0x01) != 0) {
                                isReverse = true
                                if (gear == null) gear = "R"
                            }
                        }
                        parsedDesc = "doors(b1=0x${b1.toString(16)})"
                    }
                }
            }
            // 常见睿志诚大众/通用车辆信息帧 0x41
            0x41 -> {
                if (payload.size >= 2) {
                    val sub = payload[0].toInt() and 0xFF
                    if (sub == 0x01 && payload.size >= 3) {
                        val b1 = payload[1].toInt() and 0xFF
                        synchronized(lock) {
                            frontLeftDoor = (b1 and 0x01) != 0
                            frontRightDoor = (b1 and 0x02) != 0
                            rearLeftDoor = (b1 and 0x04) != 0
                            rearRightDoor = (b1 and 0x08) != 0
                            trunkOpen = (b1 and 0x10) != 0
                            hoodOpen = (b1 and 0x20) != 0
                        }
                        parsedDesc = "rzc_0x41_01_doors"
                    } else if (sub == 0x02 && payload.size >= 11) {
                        // VW RZC 0x41 0x02: rpm(1-2), speed(3-4 /100), volt(5-6 /100), temp(7-8 /10), mileage(9-11), fuel(12)
                        val rawRpm = ((payload[1].toInt() and 0xFF) shl 8) or (payload[2].toInt() and 0xFF)
                        val rawSpeed = ((payload[3].toInt() and 0xFF) shl 8) or (payload[4].toInt() and 0xFF)
                        val rawVolt = ((payload[5].toInt() and 0xFF) shl 8) or (payload[6].toInt() and 0xFF)
                        val rawTemp = ((payload[7].toInt() and 0xFF) shl 8) or (payload[8].toInt() and 0xFF)
                        val rawMile = if (payload.size >= 12) {
                            ((payload[9].toInt() and 0xFF) shl 16) or
                                ((payload[10].toInt() and 0xFF) shl 8) or
                                (payload[11].toInt() and 0xFF)
                        } else {
                            0
                        }
                        val rawFuel = if (payload.size >= 13) (payload[12].toInt() and 0xFF) else 0
                        synchronized(lock) {
                            if (rawRpm in 0..10000) rpm = rawRpm
                            val kmh = rawSpeed / 100.0
                            if (kmh in 0.0..300.0) {
                                canSpeedKmh = (kmh * 10.0).roundToInt() / 10.0
                                canSpeedUpdatedAtMs = now
                            }
                            val volt = rawVolt / 100.0
                            if (volt in 5.0..20.0) {
                                batteryVoltage = (volt * 10.0).roundToInt() / 10.0
                                batteryVoltageDecimalAtMs = now
                            }
                            if (rawTemp != 0 && rawTemp != 0xFFFF) {
                                val tempC = rawTemp.toShort().toInt() / 10.0
                                if (tempC in -39.5..70.0) {
                                    outdoorTempC = (tempC * 10.0).roundToInt() / 10.0
                                }
                            }
                            if (rawMile in 1..2000000) {
                                mileageKm = rawMile.toDouble()
                            }
                            if (rawFuel in 1..100) {
                                fuelLevelPercent = rawFuel
                            }
                        }
                        parsedDesc = "rzc_0x41_02_metrics"
                    }
                }
            }
            // 常见车速帧 0x16 (2 bytes, 0.01 或 0.1 km/h)
            0x16 -> {
                if (payload.size >= 2) {
                    val raw = ((payload[0].toInt() and 0xFF) shl 8) or (payload[1].toInt() and 0xFF)
                    val kmh = if (raw > 3200) raw / 100.0 else if (raw > 320) raw / 10.0 else raw.toDouble()
                    if (kmh in 0.0..300.0) {
                        synchronized(lock) {
                            canSpeedKmh = (kmh * 10.0).roundToInt() / 10.0
                            canSpeedUpdatedAtMs = now
                        }
                        parsedDesc = "speed=$kmh"
                    }
                }
            }
            // 室外温度帧 0x27
            0x27 -> {
                if (payload.isNotEmpty()) {
                    val raw = payload[0].toInt()
                    val temp = raw.toDouble()
                    if (temp in -39.0..65.0) {
                        synchronized(lock) { outdoorTempC = temp }
                        parsedDesc = "temp=$temp"
                    }
                }
            }
        }

        synchronized(lock) {
            canConnected = true
            activeSource = "rzc_frame:$action"
            lastFrameHex = "2E ${"%02X".format(dataType)} ${"%02X".format(payload.size)} $payloadHex"
            updatedAtMs = now
            appendLogLocked(
                LogEntry(
                    timestampMs = now,
                    source = "rzc_0x2e",
                    action = action,
                    summary = "type=0x${"%02X".format(dataType)} len=${payload.size}" +
                        if (parsedDesc.isNotEmpty()) " [$parsedDesc]" else "",
                    hex = lastFrameHex,
                )
            )
        }
    }

    private fun parseStructuredExtras(
        action: String,
        extras: Map<String, Any?>,
        now: Long,
    ): Boolean {
        if (action == ACTION_STATUSBAR_STRING) {
            val rawStr = (extras["extra_string"] as? String)?.trim() ?: return false
            if (rawStr.isEmpty() || rawStr.contains("--")) return false
            val match = STATUSBAR_TEMP_REGEX.find(rawStr) ?: return false
            val num = match.groupValues[1].toDoubleOrNull() ?: return false
            val unit = match.groupValues[2].uppercase(Locale.US)
            val tempC = if (unit.contains("F")) (num - 32.0) * 5.0 / 9.0 else num
            if (abs(tempC + 40.0) < 0.05 || tempC !in -39.5..70.0) return false
            synchronized(lock) {
                outdoorTempC = (tempC * 10.0).roundToInt() / 10.0
            }
            return true
        }

        if (action == ACTION_CAN_BATTERY_VOLTAGE) {
            val raw = asInt(extras["extra_voltage_value"]) ?: return false
            if (raw <= 0 || raw >= 255) return false
            val volt = when {
                raw in 50..250 -> raw / 10.0
                raw in 5..35 -> raw.toDouble()
                else -> return false
            }
            synchronized(lock) {
                batteryVoltage = (volt * 10.0).roundToInt() / 10.0
                batteryVoltageDecimalAtMs = now
            }
            return true
        }

        if (action == ACTION_HAND_BREAK_STATE_CHANGE) {
            val hb = asBool(extras["extra_hand_break_state"])
                ?: asBool(extras.values.firstOrNull())
            probeHandler.post { pollHandbrakeSetting() }
            if (hb != null) {
                synchronized(lock) { handbrakeEngaged = hb }
                return true
            }
            return false
        }

        if (extras.isEmpty()) {
            // 部分纯通知 Action（如 BACKCAR_ON/OFF）不带 extras
            val lowerAction = action.lowercase(Locale.US)
            if (lowerAction.contains("backcar") || lowerAction.contains("reverse")) {
                return false
            }
            return false
        }

        var matched = false
        for ((rawKey, value) in extras) {
            if (value == null) continue
            val key = rawKey.lowercase(Locale.US)

            // 1. 车速
            if (key == "speed" || key == "car_speed" || key == "carspeed" ||
                key == "vehicle_speed" || key == "vehiclespeed" ||
                key == "cur_speed" || key == "speed_kmh" || key == "kmh"
            ) {
                val num = asDouble(value)
                if (num != null && num in 0.0..320.0) {
                    synchronized(lock) {
                        canSpeedKmh = (num * 10.0).roundToInt() / 10.0
                        canSpeedUpdatedAtMs = now
                    }
                    matched = true
                }
                continue
            }

            // 2. 转速
            if (key == "rpm" || key == "engine_speed" || key == "enginespeed" ||
                key == "rev" || key == "tachometer"
            ) {
                val num = asInt(value)
                if (num != null && num in 0..12000) {
                    synchronized(lock) { rpm = num }
                    matched = true
                }
                continue
            }

            // 3. 挡位
            if (key == "gear" || key == "car_gear" || key == "shift" ||
                key == "shift_gear" || key == "gear_pos" || key == "gear_state" || key == "at_gear"
            ) {
                val parsedGear = normalizeGear(value)
                if (parsedGear != null) {
                    synchronized(lock) {
                        gear = parsedGear
                        if (parsedGear == "R") isReverse = true
                        else if (parsedGear in listOf("P", "N", "D", "S", "L")) isReverse = false
                    }
                    matched = true
                }
                continue
            }

            // 4. 倒车信号
            if (key == "reverse" || key == "backcar" || key == "is_reverse" ||
                key == "reversing" || key == "back_car" || key == "r_gear" || key == "cam_reverse"
            ) {
                val rev = asBool(value)
                if (rev != null) {
                    synchronized(lock) {
                        isReverse = rev
                        if (rev) {
                            gear = "R"
                        } else if (gear == "R") {
                            gear = null
                        }
                    }
                    matched = true
                }
                continue
            }

            // 5. 车门位掩码或单门字段
            if (key == "door" || key == "doors" || key == "door_state" ||
                key == "door_status" || key == "car_door"
            ) {
                val mask = asInt(value)
                if (mask != null && mask in 0..255) {
                    synchronized(lock) {
                        frontLeftDoor = (mask and 0x01) != 0
                        frontRightDoor = (mask and 0x02) != 0
                        rearLeftDoor = (mask and 0x04) != 0
                        rearRightDoor = (mask and 0x08) != 0
                        trunkOpen = (mask and 0x10) != 0
                        hoodOpen = (mask and 0x20) != 0
                    }
                    matched = true
                }
                continue
            }

            if (key in listOf("fl_door", "door_fl", "front_left_door", "left_front_door", "lf_door")) {
                asBool(value)?.let { v ->
                    synchronized(lock) { frontLeftDoor = v }
                    matched = true
                }
                continue
            }
            if (key in listOf("fr_door", "door_fr", "front_right_door", "right_front_door", "rf_door")) {
                asBool(value)?.let { v ->
                    synchronized(lock) { frontRightDoor = v }
                    matched = true
                }
                continue
            }
            if (key in listOf("rl_door", "door_rl", "rear_left_door", "left_rear_door", "lr_door")) {
                asBool(value)?.let { v ->
                    synchronized(lock) { rearLeftDoor = v }
                    matched = true
                }
                continue
            }
            if (key in listOf("rr_door", "door_rr", "rear_right_door", "right_rear_door")) {
                asBool(value)?.let { v ->
                    synchronized(lock) { rearRightDoor = v }
                    matched = true
                }
                continue
            }
            if (key in listOf("trunk", "trunk_door", "tailgate", "boot", "rear_cover")) {
                asBool(value)?.let { v ->
                    synchronized(lock) { trunkOpen = v }
                    matched = true
                }
                continue
            }
            if (key in listOf("hood", "bonnet", "engine_hood", "front_cover")) {
                asBool(value)?.let { v ->
                    synchronized(lock) { hoodOpen = v }
                    matched = true
                }
                continue
            }

            // 6. 电瓶电压
            if (key in listOf("voltage", "battery", "battery_voltage", "batt_volt", "volt", "car_voltage", "extra_voltage_value")) {
                val raw = asDouble(value)
                if (raw != null && raw > 0 && raw < 255) {
                    val v = when {
                        raw > 500.0 -> raw / 1000.0
                        raw > 40.0 -> raw / 10.0
                        else -> raw
                    }
                    if (v in 5.0..36.0) {
                        synchronized(lock) {
                            batteryVoltage = (v * 10.0).roundToInt() / 10.0
                            batteryVoltageDecimalAtMs = now
                        }
                        matched = true
                    }
                }
                continue
            }

            // 6.5 手刹状态
            if (key in listOf("handbrake", "hand_break", "extra_hand_break_state", "parking_brake")) {
                asBool(value)?.let { hb ->
                    synchronized(lock) { handbrakeEngaged = hb }
                    matched = true
                }
                continue
            }

            // 7. 油耗 / 油量
            if (key in listOf("fuel_consumption", "instant_fuel", "avg_fuel", "consumption", "oil_wear")) {
                val raw = asDouble(value)
                if (raw != null && raw in 0.0..99.9) {
                    synchronized(lock) { fuelConsumption = (raw * 10.0).roundToInt() / 10.0 }
                    matched = true
                }
                continue
            }
            if (key in listOf("fuel", "fuel_level", "oil", "oil_level", "fuel_percent")) {
                val raw = asInt(value)
                if (raw != null && raw in 0..100) {
                    synchronized(lock) { fuelLevelPercent = raw }
                    matched = true
                }
                continue
            }

            // 8. 里程 / 续航
            if (key in listOf("mileage", "odometer", "total_mileage", "odo", "remain_mileage", "range", "endurance")) {
                val raw = asDouble(value)
                if (raw != null && raw in 0.0..2000000.0) {
                    synchronized(lock) { mileageKm = (raw * 10.0).roundToInt() / 10.0 }
                    matched = true
                }
                continue
            }

            // 9. 室外温度
            if (key in listOf("outdoor_temp", "outside_temp", "out_temp", "env_temp", "ambient_temp", "temp_out")) {
                val raw = asDouble(value)
                if (raw != null && raw in -50.0..70.0) {
                    synchronized(lock) { outdoorTempC = (raw * 10.0).roundToInt() / 10.0 }
                    matched = true
                }
                continue
            }
        }
        return matched
    }

    private fun probeSystemProperties(
        appendToLog: Boolean,
        includeFullGetprop: Boolean = false,
    ): Map<String, String> {
        val result = LinkedHashMap<String, String>()
        for (prop in PROBE_SYS_PROPERTIES) {
            val valStr = readSystemProperty(prop)
            if (valStr.isNotEmpty()) {
                result[prop] = valStr
            }
        }

        val now = System.currentTimeMillis()
        var propMatched = false
        for ((prop, raw) in result) {
            val lower = prop.lowercase(Locale.US)
            if (lower.contains("reverse") || lower.contains("backcar")) {
                asBool(raw)?.let { rev ->
                    synchronized(lock) {
                        if (isReverse != rev) {
                            isReverse = rev
                            if (rev) gear = "R" else if (gear == "R") gear = null
                            propMatched = true
                        }
                    }
                }
            } else if (lower.endsWith(".speed")) {
                asDouble(raw)?.let { spd ->
                    if (spd in 0.0..320.0) {
                        synchronized(lock) {
                            canSpeedKmh = (spd * 10.0).roundToInt() / 10.0
                            canSpeedUpdatedAtMs = now
                            propMatched = true
                        }
                    }
                }
            } else if (lower.endsWith(".gear")) {
                normalizeGear(raw)?.let { g ->
                    synchronized(lock) {
                        if (gear != g) {
                            gear = g
                            propMatched = true
                        }
                    }
                }
            }
        }

        if (includeFullGetprop) {
            for ((k, v) in probe.readFilteredGetprop()) {
                if (!result.containsKey(k)) {
                    result[k] = v
                }
            }
        }

        synchronized(lock) {
            lastSystemProperties = result
            if (propMatched) {
                canConnected = true
                if (activeSource.isEmpty()) activeSource = "system_properties"
                updatedAtMs = now
                if (appendToLog) {
                    appendLogLocked(
                        LogEntry(
                            timestampMs = now,
                            source = "sys_prop",
                            action = "SystemProperties",
                            summary = result.entries.joinToString(", ") { "${it.key}=${it.value}" },
                        )
                    )
                }
            }
        }
        if (propMatched) {
            scheduleEmit()
        }
        return result
    }

    @SuppressLint("PrivateApi")
    private fun readSystemProperty(key: String): String {
        return try {
            val clazz = Class.forName("android.os.SystemProperties")
            val method = clazz.getMethod("get", String::class.java, String::class.java)
            (method.invoke(null, key, "") as? String)?.trim() ?: ""
        } catch (_: Throwable) {
            ""
        }
    }

    private fun scanCanPackages(): List<String> {
        cachedCanPackages?.let { return it }
        val pm = appContext.packageManager
        val matched = mutableListOf<String>()
        try {
            @Suppress("DEPRECATION")
            val packages = if (Build.VERSION.SDK_INT >= 33) {
                pm.getInstalledPackages(PackageManager.PackageInfoFlags.of(0))
            } else {
                pm.getInstalledPackages(0)
            }
            for (info in packages) {
                val pkg = info.packageName ?: continue
                val lower = pkg.lowercase(Locale.US)
                if (PACKAGE_EXCLUDES.any { lower.startsWith(it) }) continue
                if (PACKAGE_KEYWORDS.any { lower.contains(it) }) {
                    val ver = info.versionName ?: ""
                    matched.add(if (ver.isNotEmpty()) "$pkg ($ver)" else pkg)
                }
            }
        } catch (_: Throwable) {
        }
        val sorted = matched.distinct().sorted()
        cachedCanPackages = sorted
        return sorted
    }

    private fun buildSnapshotMap(): Map<String, Any?> {
        val now = System.currentTimeMillis()
        return synchronized(lock) {
            val canVal = canSpeedKmh
            val gpsVal = gpsSpeedKmh
            val hasFreshCanSpeed = canVal != null && (now - canSpeedUpdatedAtMs) <= canSpeedStaleMsLocked()
            val hasFreshGpsSpeed = gpsFallbackEnabled &&
                gpsVal != null &&
                (now - gpsSpeedUpdatedAtMs) <= GPS_SPEED_STALE_MS

            val effectiveSpeed: Double?
            val speedSource: String
            when {
                hasFreshCanSpeed && canVal!! > 0.0 -> {
                    effectiveSpeed = canVal
                    speedSource = "can"
                }
                hasFreshGpsSpeed && gpsVal!! >= 2.0 && (canVal == null || canVal == 0.0) -> {
                    effectiveSpeed = gpsVal
                    speedSource = "gps"
                }
                hasFreshCanSpeed -> {
                    effectiveSpeed = canVal
                    speedSource = "can"
                }
                hasFreshGpsSpeed -> {
                    effectiveSpeed = gpsVal
                    speedSource = "gps"
                }
                else -> {
                    effectiveSpeed = null
                    speedSource = "none"
                }
            }

            mapOf(
                "canConnected" to canConnected,
                "activeSource" to activeSource,
                "speedKmh" to effectiveSpeed,
                "speedSource" to speedSource,
                "gear" to gear,
                "isReverse" to isReverse,
                "handbrakeEngaged" to handbrakeEngaged,
                "frontLeftDoor" to frontLeftDoor,
                "frontRightDoor" to frontRightDoor,
                "rearLeftDoor" to rearLeftDoor,
                "rearRightDoor" to rearRightDoor,
                "trunkOpen" to trunkOpen,
                "hoodOpen" to hoodOpen,
                "rpm" to rpm,
                "batteryVoltage" to batteryVoltage,
                "fuelConsumption" to fuelConsumption,
                "fuelLevelPercent" to fuelLevelPercent,
                "mileageKm" to mileageKm,
                "outdoorTempC" to outdoorTempC,
                "driverSeatbeltBuckled" to driverSeatbeltBuckled,
                "acOn" to acOn,
                "acRecircOn" to acRecircOn,
                "acSyncOn" to acSyncOn,
                "acFanLevel" to acFanLevel,
                "acLeftTempLabel" to acLeftTempLabel,
                "acRightTempLabel" to acRightTempLabel,
                "acAirInfoOn" to acAirInfoOn,
                "updatedAtMs" to updatedAtMs,
            )
        }
    }

    private fun scheduleEmit() {
        val now = System.currentTimeMillis()
        val elapsed = now - lastEmittedAtMs
        if (elapsed >= EMIT_THROTTLE_MS) {
            emitNow(force = false)
            return
        }
        if (pendingEmitRunnable != null) return
        val delay = (EMIT_THROTTLE_MS - elapsed).coerceAtLeast(20L)
        val runnable = Runnable {
            pendingEmitRunnable = null
            emitNow(force = false)
        }
        pendingEmitRunnable = runnable
        mainHandler.postDelayed(runnable, delay)
    }

    private fun emitNow(force: Boolean) {
        val cb = synchronized(lock) { listener } ?: return
        val map = buildSnapshotMap()
        val sig = map.entries
            .filter { it.key != "updatedAtMs" }
            .joinToString("|") { "${it.key}=${it.value}" }
        if (!force && sig == lastEmittedSignature) return
        lastEmittedSignature = sig
        lastEmittedAtMs = System.currentTimeMillis()
        mainHandler.post {
            cb(map)
        }
    }

    private fun appendLogLocked(entry: LogEntry) {
        if (logBuffer.size >= MAX_LOG_ENTRIES) {
            logBuffer.removeFirst()
        }
        logBuffer.addLast(entry)
    }

    private fun buildProbeSummary(): String {
        val settings = probe.readSettings().filterKeys { probe.isRelevantSetting(it) }
        val sb = StringBuilder()
        sb.append(probe.buildRuntimeProbeSummary(discoveredActions.size)).append('\n')
        synchronized(lock) {
            sb.append("[已收到的广播 (${actionHits.size})]\n")
            if (actionHits.isEmpty()) sb.append("(暂无)\n")
            actionHits.entries.sortedByDescending { it.value.lastAtMs }.take(60).forEach { (action, hit) ->
                sb.append("$action ×${hit.count} ${hit.lastSummary}\n")
            }
        }
        sb.append("\n[车辆相关系统设置 (${settings.size})]\n")
        settings.forEach { (k, v) -> sb.append("$k = $v\n") }
        sb.append("\n[原厂应用候选接口，监听其中 ${discoveredActions.size} 个广播]\n")
        sb.append(probe.buildReport(full = false))
        return sb.toString()
    }

    private fun buildDiagnosticReportLocked(
        packages: List<String>,
        props: Map<String, String>,
        snap: Map<String, Any?>,
        probeText: String,
    ): String {
        val sdf = SimpleDateFormat("HH:mm:ss.SSS", Locale.US)
        val sb = StringBuilder()
        sb.append("=== K2001N / 睿志诚 CAN 诊断报告 ===\n")
        sb.append("监听状态: registered=$receiverRegistered, actions=${allActions().size}, received=$receivedBroadcastCount\n")
        sb.append(
            "AIDL直连: bound=$aidlBound, auth=$aidlAuthOk" +
                (if (aidlAuthLabel.isNotEmpty()) "($aidlAuthLabel)" else "") +
                ", packets=${nwdCanClient.receivedPacketCount}" +
                (if (nwdCanClient.lastPacketType.isNotEmpty()) ", last=${nwdCanClient.lastPacketType}" else "") +
                (if (aidlLastError.isNotEmpty()) ", err=$aidlLastError" else "") +
                "\n"
        )
        sb.append("CAN连接: $canConnected, activeSource=${activeSource.ifEmpty { "none" }}\n")
        sb.append("GPS兜底: enabled=$gpsFallbackEnabled, permission=${hasLocationPermission()}, active=$gpsListening\n")
        sb.append("WRITE_SETTINGS: canWrite=${hasWriteSettingsPermission()}\n")
        sb.append(
            "CarInfo刷新: enabled=$carInfoRefreshEnabled, intervalMs=$carInfoRefreshIntervalMs" +
                ", lastRequestAt=${if (lastCarInfoRequestAtMs > 0L) sdf.format(Date(lastCarInfoRequestAtMs)) else "none"}" +
                (if (carInfoRefreshPauseReason.isNotEmpty()) ", pause=$carInfoRefreshPauseReason" else "") +
                (if (lastCarInfoRequestError.isNotEmpty()) ", err=$lastCarInfoRequestError" else "") +
                "\n"
        )
        sb.append("当前快照: speed=${snap["speedKmh"]}(${snap["speedSource"]}), gear=${snap["gear"]}, rev=${snap["isReverse"]}, hb=${snap["handbrakeEngaged"]}, volt=${snap["batteryVoltage"]}, rpm=${snap["rpm"]}, temp=${snap["outdoorTempC"]}, mile=${snap["mileageKm"]}, belt=${snap["driverSeatbeltBuckled"]}, ac=${snap["acOn"]}, recirc=${snap["acRecircOn"]}, sync=${snap["acSyncOn"]}, air=${snap["acAirInfoOn"]}, fan=${snap["acFanLevel"]}, acTemp=${snap["acLeftTempLabel"]}/${snap["acRightTempLabel"]}\n")
        sb.append("\n[系统 CAN/MCU 包名 (${packages.size})]\n")
        if (packages.isEmpty()) {
            sb.append("(未扫描到已知包名)\n")
        } else {
            packages.forEach { sb.append("- $it\n") }
        }
        sb.append("\n[只读 SystemProperties (${props.size})]\n")
        props.forEach { (k, v) -> sb.append("$k = $v\n") }
        if (customActions.isNotEmpty()) {
            sb.append("\n[自定义监听 Actions]\n")
            customActions.forEach { sb.append("- $it\n") }
        }
        sb.append("\n[最近捕获日志 (${logBuffer.size})]\n")
        if (logBuffer.isEmpty()) {
            sb.append("(暂无捕获记录：请尝试开关车门、挂倒挡或打开原车车辆信息App)\n")
        } else {
            logBuffer.toList().reversed().take(40).forEach { entry ->
                val t = sdf.format(Date(entry.timestampMs))
                sb.append("[$t][${entry.source}] ${entry.action} -> ${entry.summary}")
                if (entry.hex.isNotEmpty()) sb.append(" | HEX: ${entry.hex}")
                sb.append('\n')
            }
        }
        sb.append("\n=== NWD 接口探测 ===\n").append(probeText)
        return sb.toString()
    }

    private fun buildExtrasPreview(extras: Map<String, Any?>): String {
        if (extras.isEmpty()) return ""
        return extras.entries.take(10).joinToString(", ") { (k, v) ->
            val str = when (v) {
                is ByteArray -> "byte[${v.size}]:${bytesToHex(v.take(16).toByteArray())}"
                is IntArray -> "int[${v.size}]:${v.take(8).joinToString(",")}"
                else -> v.toString().take(48)
            }
            "$k=$str"
        }
    }

    private fun bytesToHex(bytes: ByteArray): String {
        return bytes.joinToString(" ") { "%02X".format(it.toInt() and 0xFF) }
    }

    private fun asDouble(value: Any?): Double? {
        return when (value) {
            is Number -> value.toDouble()
            is String -> value.trim().toDoubleOrNull()
            else -> null
        }
    }

    private fun asInt(value: Any?): Int? {
        return when (value) {
            is Number -> value.toInt()
            is String -> value.trim().toIntOrNull()
            else -> null
        }
    }

    private fun asBool(value: Any?): Boolean? {
        return when (value) {
            is Boolean -> value
            is Number -> value.toInt() != 0
            is String -> {
                when (value.trim().lowercase(Locale.US)) {
                    "1", "true", "on", "open", "yes" -> true
                    "0", "false", "off", "close", "closed", "no" -> false
                    else -> null
                }
            }
            else -> null
        }
    }

    private fun normalizeGear(value: Any?): String? {
        return when (value) {
            is String -> {
                val t = value.trim().uppercase(Locale.US)
                when {
                    t.isEmpty() -> null
                    t in listOf("P", "R", "N", "D", "S", "L", "M") -> t
                    t.startsWith("D") && t.length <= 2 -> t
                    t.startsWith("M") && t.length <= 2 -> t
                    t == "0" -> "P"
                    t == "1" -> "R"
                    t == "2" -> "N"
                    t == "3" -> "D"
                    t == "4" -> "S"
                    else -> t.take(4)
                }
            }
            is Number -> {
                when (value.toInt()) {
                    0 -> "P"
                    1 -> "R"
                    2 -> "N"
                    3 -> "D"
                    4 -> "S"
                    5 -> "L"
                    'P'.code -> "P"
                    'R'.code -> "R"
                    'N'.code -> "N"
                    'D'.code -> "D"
                    'S'.code -> "S"
                    else -> null
                }
            }
            else -> null
        }
    }
}
