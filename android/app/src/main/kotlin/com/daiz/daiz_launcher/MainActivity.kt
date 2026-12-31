package com.daiz.daiz_launcher

import android.Manifest
import android.app.Activity
import android.content.ComponentCallbacks2
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Bundle
import android.provider.Settings
import com.daiz.daiz_launcher.apps.ActivityLaunch
import com.daiz.daiz_launcher.apps.AppLibraryManager
import com.daiz.daiz_launcher.debug.DebugLogger
import com.daiz.daiz_launcher.filament.Car3dRenderer
import com.daiz.daiz_launcher.media.AudioSpectrumMonitor
import com.daiz.daiz_launcher.media.CarMediaNotificationService
import com.daiz.daiz_launcher.network.DiagHttpFileServer
import com.daiz.daiz_launcher.network.WifiStatusMonitor
import com.daiz.daiz_launcher.update.ApkUpdateManager
import com.daiz.daiz_launcher.vehicle.CanBusMonitor
import com.ryanheise.audioservice.AudioServiceActivity
import com.ryanheise.audioservice.AudioServicePlugin
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : AudioServiceActivity() {
    override fun getCachedEngineId(): String {
        AudioServicePlugin.getFlutterEngine(this)
        return AudioServicePlugin.getFlutterEngineId()
    }

    override fun shouldDestroyEngineWithHost(): Boolean = false


    companion object {
        private const val REQ_PICK_WALLPAPER = 4101
        private const val REQ_PICK_GLB = 4102
        private const val REQ_RECORD_AUDIO = 4103
        private const val REQ_LOCATION_PERMISSION = 4104
        private val liveActivities = mutableListOf<MainActivity>()

        private fun registerAndFinishDuplicates(activity: MainActivity) {
            val duplicates: List<MainActivity>
            synchronized(liveActivities) {
                duplicates = liveActivities.filter { other ->
                    other !== activity && !other.isFinishing
                }
                liveActivities.clear()
                liveActivities.add(activity)
            }
            duplicates.forEach { other ->
                DebugLogger.w(
                    "DaiZLaunch",
                    "finish duplicate MainActivity taskId=${other.taskId} currentTaskId=${activity.taskId}",
                )
                other.finish()
            }
        }

        private fun unregister(activity: MainActivity) {
            synchronized(liveActivities) {
                liveActivities.removeAll { it === activity }
            }
        }
    }

    private var car3dRenderer: Car3dRenderer? = null
    private lateinit var appLibraryManager: AppLibraryManager
    private lateinit var wifiStatusMonitor: WifiStatusMonitor
    private lateinit var audioSpectrumMonitor: AudioSpectrumMonitor
    private lateinit var canBusMonitor: CanBusMonitor
    private lateinit var diagHttpFileServer: DiagHttpFileServer
    private lateinit var apkUpdateManager: ApkUpdateManager
    private val ioExecutor = Executors.newSingleThreadExecutor()
    private var updateEventSink: EventChannel.EventSink? = null

    private var pendingWallpaperResult: MethodChannel.Result? = null
    private var pendingWallpaperTargetKey: String = "home"
    private var pendingGlbResult: MethodChannel.Result? = null
    private var pendingAudioPermissionResult: MethodChannel.Result? = null
    private var pendingLocationPermissionResult: MethodChannel.Result? = null
    private var systemChannel: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        DebugLogger.init(this)
        registerAndFinishDuplicates(this)
        ActivityLaunch.attach(this)
        appLibraryManager = AppLibraryManager(this)
        wifiStatusMonitor = WifiStatusMonitor(this)
        audioSpectrumMonitor = AudioSpectrumMonitor(applicationContext)
        canBusMonitor = CanBusMonitor(applicationContext)
        diagHttpFileServer = DiagHttpFileServer(applicationContext)
        apkUpdateManager = ApkUpdateManager(this)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ActivityLaunch.attach(this)
        if (!::appLibraryManager.isInitialized) {
            appLibraryManager = AppLibraryManager(this)
        }
        if (!::wifiStatusMonitor.isInitialized) {
            wifiStatusMonitor = WifiStatusMonitor(this)
        }
        if (!::audioSpectrumMonitor.isInitialized) {
            audioSpectrumMonitor = AudioSpectrumMonitor(applicationContext)
        }
        if (!::canBusMonitor.isInitialized) {
            canBusMonitor = CanBusMonitor(applicationContext)
        }
        if (!::diagHttpFileServer.isInitialized) {
            diagHttpFileServer = DiagHttpFileServer(applicationContext)
        }
        if (!::apkUpdateManager.isInitialized) {
            apkUpdateManager = ApkUpdateManager(this)
        }

        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val textures = flutterEngine.renderer

        // 1. 3D 渲染通道 (Filament -> Flutter Texture)
        MethodChannel(messenger, "daiz_launcher/car3d").setMethodCallHandler { call, result ->
            when (call.method) {
                "init" -> {
                    val width = call.argument<Int>("width") ?: 800
                    val height = call.argument<Int>("height") ?: 480
                    val dpr = (call.argument<Double>("dpr") ?: 1.0).toFloat()
                    val tier = call.argument<String>("tier") ?: "medium"
                    val autoRotate = call.argument<Boolean>("autoRotate") ?: false
                    val assetPath = call.argument<String>("assetPath")
                    val customPath = call.argument<String>("customModelPath")

                    if (car3dRenderer == null) {
                        val entry = textures.createSurfaceTexture()
                        car3dRenderer = Car3dRenderer(applicationContext, entry)
                    }
                    val info = car3dRenderer!!.initialize(
                        width,
                        height,
                        dpr,
                        tier,
                        autoRotate,
                        assetPath,
                        customPath
                    )
                    result.success(info)
                }
                "resize" -> {
                    val width = call.argument<Int>("width") ?: 800
                    val height = call.argument<Int>("height") ?: 480
                    val dpr = (call.argument<Double>("dpr") ?: 1.0).toFloat()
                    car3dRenderer?.resize(width, height, dpr)
                    result.success(null)
                }
                "updateSettings" -> {
                    val tier = call.argument<String>("tier")
                    val autoRotate = call.argument<Boolean>("autoRotate") ?: false
                    car3dRenderer?.updateSettings(tier, autoRotate)
                    result.success(null)
                }
                "loadModel" -> {
                    val assetPath = call.argument<String>("assetPath")
                    val customPath = call.argument<String>("customModelPath")
                    val info = car3dRenderer?.loadModel(assetPath, customPath)
                        ?: mapOf("loadedSource" to "none")
                    result.success(info)
                }
                "orbitStart" -> {
                    val x = (call.argument<Double>("x") ?: 0.5).toFloat()
                    val y = (call.argument<Double>("y") ?: 0.5).toFloat()
                    car3dRenderer?.onOrbitStart(x, y)
                    result.success(null)
                }
                "orbitUpdate" -> {
                    val x = (call.argument<Double>("x") ?: 0.5).toFloat()
                    val y = (call.argument<Double>("y") ?: 0.5).toFloat()
                    car3dRenderer?.onOrbitUpdate(x, y)
                    result.success(null)
                }
                "orbitEnd" -> {
                    car3dRenderer?.onOrbitEnd()
                    result.success(null)
                }
                "zoom" -> {
                    val delta = (call.argument<Double>("delta") ?: 0.0).toFloat()
                    car3dRenderer?.onZoom(delta)
                    result.success(null)
                }
                "resetCamera" -> {
                    car3dRenderer?.resetCamera()
                    result.success(null)
                }
                "setVisibility" -> {
                    val visible = call.argument<Boolean>("visible") ?: true
                    car3dRenderer?.onPageVisibilityChanged(visible)
                    result.success(null)
                }
                "onBackgrounded" -> {
                    car3dRenderer?.onAppBackgrounded()
                    result.success(null)
                }
                "dispose" -> {
                    car3dRenderer?.dispose()
                    car3dRenderer = null
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        // 2. MediaSession / 酷我音乐通道
        MethodChannel(messenger, "daiz_launcher/media").setMethodCallHandler { call, result ->
            when (call.method) {
                "getMediaState", "refreshMediaState" -> {
                    result.success(CarMediaNotificationService.refreshAndSnapshot(applicationContext))
                }
                "hasNotificationPermission" -> {
                    result.success(CarMediaNotificationService.hasNotificationPermission(applicationContext))
                }
                "openNotificationPermission" -> {
                    CarMediaNotificationService.openNotificationPermissionSettings(applicationContext)
                    result.success(true)
                }
                "playPause" -> {
                    result.success(CarMediaNotificationService.sendCommand(applicationContext, "playPause"))
                }
                "next" -> {
                    result.success(CarMediaNotificationService.sendCommand(applicationContext, "next"))
                }
                "previous" -> {
                    result.success(CarMediaNotificationService.sendCommand(applicationContext, "previous"))
                }
                "seekTo" -> {
                    val pos = call.argument<Number>("positionMs")?.toLong() ?: 0L
                    result.success(CarMediaNotificationService.sendCommand(applicationContext, "seekTo", pos))
                }
                "openPlayer" -> {
                    result.success(CarMediaNotificationService.openKuwoOrActivePlayer(applicationContext))
                }
                "getMediaDiagnostics" -> {
                    result.success(CarMediaNotificationService.getDiagnostics(applicationContext))
                }
                "setMediaControlChannel" -> {
                    val channel = call.argument<String>("channel") ?: CarMediaNotificationService.CHANNEL_AUTO
                    result.success(CarMediaNotificationService.setPreferredChannel(applicationContext, channel))
                }
                "setArtworkFetchConfig" -> {
                    val source = call.argument<String>("source")
                        ?: CarMediaNotificationService.ARTWORK_SOURCE_AUTO
                    val rawKeys = call.argument<List<*>>("customExtraKeys").orEmpty()
                    val customKeys = rawKeys.mapNotNull { it?.toString() }
                    result.success(
                        CarMediaNotificationService.setArtworkFetchConfig(
                            applicationContext,
                            source,
                            customKeys
                        )
                    )
                }
                "testMediaChannel" -> {
                    val channel = call.argument<String>("channel") ?: ""
                    val command = call.argument<String>("command") ?: ""
                    result.success(
                        CarMediaNotificationService.testChannelCommand(applicationContext, channel, command)
                    )
                }
                "hasAudioPermission" -> {
                    result.success(audioSpectrumMonitor.hasPermission())
                }
                "requestAudioPermission" -> {
                    if (audioSpectrumMonitor.hasPermission()) {
                        result.success(true)
                        return@setMethodCallHandler
                    }
                    if (pendingAudioPermissionResult != null) {
                        result.error("BUSY", "Audio permission request already active", null)
                        return@setMethodCallHandler
                    }
                    pendingAudioPermissionResult = result
                    requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), REQ_RECORD_AUDIO)
                }
                "startSpectrumCapture" -> {
                    result.success(audioSpectrumMonitor.start())
                }
                "stopSpectrumCapture" -> {
                    audioSpectrumMonitor.stop()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        EventChannel(messenger, "daiz_launcher/media_events").setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    CarMediaNotificationService.setStateListener(applicationContext) { snapshot ->
                        events?.success(snapshot)
                    }
                }

                override fun onCancel(arguments: Any?) {
                    CarMediaNotificationService.setStateListener(applicationContext, null)
                }
            }
        )

        EventChannel(messenger, "daiz_launcher/spectrum_events").setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    audioSpectrumMonitor.setListener { bands ->
                        events?.success(bands)
                    }
                }

                override fun onCancel(arguments: Any?) {
                    audioSpectrumMonitor.setListener(null)
                }
            }
        )

        // 3. 应用库 / 系统设置 / 本地壁纸 / 内存通道
        systemChannel = MethodChannel(messenger, "daiz_launcher/system")
        systemChannel!!.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInstalledApps" -> {
                    ioExecutor.execute {
                        val apps = appLibraryManager.getInstalledApps()
                        runOnUiThread { result.success(apps) }
                    }
                }
                "launchApp" -> {
                    val pkg = call.argument<String>("packageName") ?: ""
                    result.success(appLibraryManager.launchApp(pkg))
                }
                "openSystemSettings" -> {
                    result.success(appLibraryManager.openSystemSettings())
                }
                "openHomeSettings" -> {
                    result.success(appLibraryManager.openHomeDefaultSettings())
                }
                "getWifiConnected" -> {
                    result.success(wifiStatusMonitor.isWifiConnected())
                }
                "openWifiSettings" -> {
                    result.success(wifiStatusMonitor.openWifiSettings())
                }
                "pickWallpaper" -> {
                    val targetKey = call.argument<String>("targetKey") ?: "home"
                    if (pendingWallpaperResult != null) {
                        result.error("BUSY", "Wallpaper picker already active", null)
                        return@setMethodCallHandler
                    }
                    pendingWallpaperResult = result
                    pendingWallpaperTargetKey = targetKey
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "image/*"
                    }
                    startActivityForResult(intent, REQ_PICK_WALLPAPER)
                }
                "pickGlbModel" -> {
                    if (pendingGlbResult != null) {
                        result.error("BUSY", "Model picker already active", null)
                        return@setMethodCallHandler
                    }
                    pendingGlbResult = result
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "*/*"
                    }
                    startActivityForResult(intent, REQ_PICK_GLB)
                }
                "getMemoryInfo" -> {
                    result.success(appLibraryManager.getMemoryInfo())
                }
                "setDebugLogEnabled" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    DebugLogger.setEnabled(this, enabled)
                    result.success(true)
                }
                "getDebugLogs" -> {
                    ioExecutor.execute {
                        val logs = DebugLogger.readLogs()
                        runOnUiThread { result.success(logs) }
                    }
                }
                "clearDebugLogs" -> {
                    DebugLogger.clearLogs()
                    result.success(true)
                }
                "downloadUpdateApk" -> {
                    if (!::apkUpdateManager.isInitialized) {
                        apkUpdateManager = ApkUpdateManager(this)
                    }
                    if (apkUpdateManager.isDownloading()) {
                        result.error("BUSY", "正在下载更新包", null)
                        return@setMethodCallHandler
                    }
                    Thread({
                        try {
                            val path = apkUpdateManager.download { received, total ->
                                runOnUiThread {
                                    updateEventSink?.success(
                                        mapOf(
                                            "received" to received,
                                            "total" to total,
                                        ),
                                    )
                                }
                            }
                            runOnUiThread { result.success(path) }
                        } catch (error: Throwable) {
                            runOnUiThread {
                                result.error(
                                    "DOWNLOAD_FAILED",
                                    error.message ?: "下载更新包失败",
                                    null,
                                )
                            }
                        }
                    }, "daiz-apk-update").start()
                }
                "installUpdateApk" -> {
                    if (!::apkUpdateManager.isInitialized) {
                        apkUpdateManager = ApkUpdateManager(this)
                    }
                    result.success(apkUpdateManager.installDownloadedApk())
                }
                else -> result.notImplemented()
            }
        }

        EventChannel(messenger, "daiz_launcher/wifi_events").setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    wifiStatusMonitor.setListener { connected ->
                        events?.success(connected)
                    }
                }

                override fun onCancel(arguments: Any?) {
                    wifiStatusMonitor.setListener(null)
                }
            }
        )

        EventChannel(messenger, "daiz_launcher/update_events").setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    updateEventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    updateEventSink = null
                }
            }
        )

        // 4. K2001N / 睿志诚 CAN 车辆信息通道
        MethodChannel(messenger, "daiz_launcher/vehicle").setMethodCallHandler { call, result ->
            when (call.method) {
                "getSnapshot" -> {
                    result.success(canBusMonitor.getSnapshot())
                }
                "getDiagnostics" -> {
                    ioExecutor.execute {
                        val diag = canBusMonitor.getDiagnostics()
                        runOnUiThread { result.success(diag) }
                    }
                }
                "setProbeMode" -> {
                    result.success(canBusMonitor.setProbeMode(call.argument<Boolean>("enabled") ?: false))
                }
                "exportAnalysis" -> {
                    ioExecutor.execute {
                        val outcome = runCatching { canBusMonitor.exportAnalysis() }
                        runOnUiThread {
                            outcome.fold(
                                { result.success(it) },
                                { result.error("EXPORT_FAILED", it.message ?: it.javaClass.simpleName, null) },
                            )
                        }
                    }
                }
                "clearLogs" -> {
                    result.success(canBusMonitor.clearLogs())
                }
                "setCustomActions" -> {
                    val raw = call.argument<List<*>>("actions").orEmpty().mapNotNull { it?.toString() }
                    result.success(canBusMonitor.setCustomActions(raw))
                }
                "setGpsFallbackEnabled" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: true
                    result.success(canBusMonitor.setGpsFallbackEnabled(enabled))
                }
                "setCarInfoRefreshPolicy" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    val intervalMs = (call.argument<Number>("intervalMs") ?: 2000).toLong()
                    DebugLogger.i(
                        "DaiZCarInfo",
                        "channel setCarInfoRefreshPolicy enabled=$enabled intervalMs=$intervalMs",
                    )
                    result.success(canBusMonitor.setCarInfoRefreshPolicy(enabled, intervalMs))
                }
                "hasLocationPermission" -> {
                    result.success(canBusMonitor.hasLocationPermission())
                }
                "hasWriteSettingsPermission" -> {
                    result.success(canBusMonitor.hasWriteSettingsPermission())
                }
                "openWriteSettings" -> {
                    result.success(openWriteSettings())
                }
                "startDiagHttpServer" -> {
                    ioExecutor.execute {
                        val status = diagHttpFileServer.start()
                        runOnUiThread { result.success(status) }
                    }
                }
                "stopDiagHttpServer" -> {
                    ioExecutor.execute {
                        val status = diagHttpFileServer.stop()
                        runOnUiThread { result.success(status) }
                    }
                }
                "getDiagHttpServerStatus" -> {
                    result.success(diagHttpFileServer.status())
                }
                "requestLocationPermission" -> {
                    if (canBusMonitor.hasLocationPermission()) {
                        canBusMonitor.onLocationPermissionUpdated()
                        result.success(true)
                        return@setMethodCallHandler
                    }
                    if (pendingLocationPermissionResult != null) {
                        result.error("BUSY", "Location permission request already active", null)
                        return@setMethodCallHandler
                    }
                    pendingLocationPermissionResult = result
                    requestPermissions(
                        arrayOf(
                            Manifest.permission.ACCESS_FINE_LOCATION,
                            Manifest.permission.ACCESS_COARSE_LOCATION,
                        ),
                        REQ_LOCATION_PERMISSION
                    )
                }
                else -> result.notImplemented()
            }
        }

        EventChannel(messenger, "daiz_launcher/vehicle_stream").setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    canBusMonitor.setListener { snapshot ->
                        events?.success(snapshot)
                    }
                }

                override fun onCancel(arguments: Any?) {
                    canBusMonitor.setListener(null)
                }
            }
        )
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_PICK_WALLPAPER) {
            val res = pendingWallpaperResult
            val targetKey = pendingWallpaperTargetKey
            pendingWallpaperResult = null
            if (res != null) {
                val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
                if (uri == null) {
                    res.success(null)
                } else {
                    ioExecutor.execute {
                        val path = appLibraryManager.saveDownsampledWallpaper(uri, targetKey)
                        runOnUiThread { res.success(path) }
                    }
                }
            }
        } else if (requestCode == REQ_PICK_GLB) {
            val res = pendingGlbResult
            pendingGlbResult = null
            if (res != null) {
                val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
                if (uri == null) {
                    res.success(null)
                } else {
                    ioExecutor.execute {
                        val path = appLibraryManager.saveCustomGlbFromUri(uri)
                        runOnUiThread { res.success(path) }
                    }
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (isLauncherEntryIntent(intent)) {
            systemChannel?.invokeMethod("onHomeIntent", null)
        }
    }

    override fun onResume() {
        super.onResume()
        ActivityLaunch.attach(this)
        CarMediaNotificationService.onHostResumed(applicationContext)
        if (::canBusMonitor.isInitialized) {
            DebugLogger.i(
                "DaiZCarInfo",
                "onResume WRITE_SETTINGS canWrite=${canBusMonitor.hasWriteSettingsPermission()}",
            )
        }
    }

    private fun openWriteSettings(): Boolean {
        val pkgUri = Uri.parse("package:$packageName")
        val intents = listOf(
            Intent(Settings.ACTION_MANAGE_WRITE_SETTINGS).setData(pkgUri),
            Intent(Settings.ACTION_MANAGE_WRITE_SETTINGS),
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).setData(pkgUri),
            Intent(Settings.ACTION_SETTINGS),
        )
        val opened = ActivityLaunch.startFirst(this, intents)
        DebugLogger.i("DaiZCarInfo", "openWriteSettings opened=$opened")
        return opened
    }

    private fun isLauncherEntryIntent(intent: Intent?): Boolean {
        if (intent?.action != Intent.ACTION_MAIN) return false
        return intent.hasCategory(Intent.CATEGORY_HOME) ||
            intent.hasCategory(Intent.CATEGORY_LAUNCHER)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_RECORD_AUDIO) {
            val pending = pendingAudioPermissionResult
            pendingAudioPermissionResult = null
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            pending?.success(granted)
        } else if (requestCode == REQ_LOCATION_PERMISSION) {
            val pending = pendingLocationPermissionResult
            pendingLocationPermissionResult = null
            val granted = grantResults.any { it == PackageManager.PERMISSION_GRANTED }
            if (::canBusMonitor.isInitialized) {
                canBusMonitor.onLocationPermissionUpdated()
            }
            pending?.success(granted)
        }
    }

    override fun onStop() {
        super.onStop()
        if (::audioSpectrumMonitor.isInitialized) {
            audioSpectrumMonitor.stop()
        }
        car3dRenderer?.onAppBackgrounded()
    }

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        if (level >= ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW ||
            level == ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN
        ) {
            car3dRenderer?.onMemoryPressure(
                urgent = level >= ComponentCallbacks2.TRIM_MEMORY_RUNNING_CRITICAL
            )
        }
    }

    override fun onLowMemory() {
        super.onLowMemory()
        car3dRenderer?.onMemoryPressure(urgent = true)
    }

    override fun onDestroy() {
        // 缓存 FlutterEngine 时，旧实例的 onDestroy 可能晚于新实例注册通道。
        // 只有当前宿主销毁时才能清空共享通道，否则桌面还在，但打开应用会全部失效。
        val releasingCurrentHost = ActivityLaunch.isCurrentHost(this)
        ActivityLaunch.detach(this)
        unregister(this)
        if (releasingCurrentHost) {
            CarMediaNotificationService.setStateListener(applicationContext, null)
        }
        if (::audioSpectrumMonitor.isInitialized) {
            audioSpectrumMonitor.release()
        }
        pendingAudioPermissionResult?.success(false)
        pendingAudioPermissionResult = null
        pendingLocationPermissionResult?.success(false)
        pendingLocationPermissionResult = null
        if (::canBusMonitor.isInitialized) {
            canBusMonitor.dispose()
        }
        if (::diagHttpFileServer.isInitialized) {
            diagHttpFileServer.stop()
        }
        if (::wifiStatusMonitor.isInitialized) {
            wifiStatusMonitor.setListener(null)
            wifiStatusMonitor.stop()
        }
        if (releasingCurrentHost) {
            systemChannel?.setMethodCallHandler(null)
            updateEventSink = null
        }
        systemChannel = null
        car3dRenderer?.dispose()
        car3dRenderer = null
        ioExecutor.shutdownNow()
        super.onDestroy()
    }
}
