package com.daiz.daiz_launcher.media

import android.app.Notification
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import android.graphics.drawable.Icon
import android.media.AudioManager
import android.media.MediaMetadata
import android.media.session.MediaController
import android.media.session.MediaSession
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.util.Base64
import android.view.KeyEvent
import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

/**
 * 通过 NotificationListenerService + MediaSessionManager + 酷我车载广播 获取后台酷我音乐（及其他媒体应用）
 * 播放状态与元数据，并支持多通道播控与自动校验回退。
 *
 * 关键设计：
 * 1. 已授予“通知使用权”时，不强依赖 NotificationListenerService.instance 已连接即可直接通过
 *    MediaSessionManager.getActiveSessions(component) 读取活跃会话，并在未连接时主动 requestRebind。
 * 2. 针对酷我车机版（cn.kuwo.kwmusiccar / cn.kuwo.kwmusiccas 等）同步注册车载协议广播
 *    `cn.kuwo.kwmusicauto.action.PLAYER_STATUS` 与 `EXIT`，补全歌名/歌手/专辑及播放状态。
 * 3. 酷我播控优先走车载广播 `cn.kuwo.kwmusicauto.action.MEDIA_BUTTON`；播放/暂停按状态确认自动回退
 *    系统媒体键与 MediaController.transportControls 并记住有效通道；切歌每次只走一条通道避免跳两首。
 */
class CarMediaNotificationService : NotificationListenerService() {

    private data class CachedNotificationMedia(
        val key: String,
        val packageName: String,
        val title: String,
        val artist: String,
        val album: String,
        val lyricHint: String,
        val isMediaStyle: Boolean,
        val sessionToken: MediaSession.Token?,
        val artworkBase64: String?,
        val updatedAtMs: Long
    )

    companion object {
        val KUWO_PACKAGES = listOf(
            "cn.kuwo.kwmusiccas",
            "cn.kuwo.player",
            "cn.kuwo.kwmusiccar",
            "cn.kuwo.music"
        )

        const val CHANNEL_AUTO = "auto"
        const val CHANNEL_KUWO_BROADCAST = "kuwo_broadcast"
        const val CHANNEL_MEDIA_KEY = "media_key"
        const val CHANNEL_TRANSPORT = "transport_controls"

        private val VALID_CHANNELS = setOf(
            CHANNEL_AUTO,
            CHANNEL_KUWO_BROADCAST,
            CHANNEL_MEDIA_KEY,
            CHANNEL_TRANSPORT
        )
        private val KUWO_CHANNEL_ORDER = listOf(
            CHANNEL_KUWO_BROADCAST,
            CHANNEL_MEDIA_KEY,
            CHANNEL_TRANSPORT
        )

        private const val PREFS_NAME = "daiz_media_prefs"
        private const val KEY_PREFERRED_CHANNEL = "preferred_channel"
        private const val KEY_VERIFIED_KUWO_CHANNEL = "verified_kuwo_channel"

        private const val REBIND_THROTTLE_MS = 3000L
        private const val COMMAND_VERIFY_DELAY_MS = 380L
        private const val MAX_ARTWORK_DIM = 240

        @Volatile
        private var instance: CarMediaNotificationService? = null

        private var appContext: Context? = null
        private val mainHandler = Handler(Looper.getMainLooper())
        private val artworkExecutor = Executors.newSingleThreadExecutor()

        private var onStateChangedListener: ((Map<String, Any?>) -> Unit)? = null
        private var sessionManager: MediaSessionManager? = null
        private var sessionsListenerRegistered = false
        private var activeController: MediaController? = null

        private var lastRebindAttemptMs = 0L
        private var emptyRetryCount = 0

        private var lastArtworkSignature: String = ""
        private var pendingArtworkUriSignature: String = ""
        private var cachedArtworkBase64: String? = null
        private var latestLyricHint: String = ""

        private var preferredChannelCache: String? = null
        private var verifiedKuwoChannelCache: String? = null
        private var lastCommandSummary: String = ""
        private var commandAttemptSeq = 0
        private var pendingVerifyRunnable: Runnable? = null

        private val notificationMediaByPkg = LinkedHashMap<String, CachedNotificationMedia>()

        private val emptyRetryRunnable = Runnable {
            val ctx = appContext ?: return@Runnable
            refreshActiveSessionsInternal(ctx, scheduleRetryIfEmpty = true)
        }

        private val sessionsListener =
            MediaSessionManager.OnActiveSessionsChangedListener { controllers ->
                val ctx = appContext ?: instance
                val list = controllers ?: emptyList()
                val preferred = selectPreferredController(mergeWithNotificationControllers(ctx, list))
                attachController(preferred)
                if (preferred == null && ctx != null && hasNotificationPermission(ctx)) {
                    scheduleEmptySessionRetry()
                } else {
                    emptyRetryCount = 0
                    mainHandler.removeCallbacks(emptyRetryRunnable)
                }
                emitCurrentState(ctx)
            }

        private val controllerCallback = object : MediaController.Callback() {
            override fun onPlaybackStateChanged(state: PlaybackState?) {
                emitCurrentState(appContext ?: instance)
            }

            override fun onMetadataChanged(metadata: MediaMetadata?) {
                emitCurrentState(appContext ?: instance)
            }

            override fun onSessionDestroyed() {
                val ctx = appContext ?: instance ?: return
                refreshActiveSessionsInternal(ctx, scheduleRetryIfEmpty = true)
            }
        }

        private fun listenerComponent(context: Context): ComponentName =
            ComponentName(context.applicationContext, CarMediaNotificationService::class.java)

        private fun runOnMain(block: () -> Unit) {
            if (Looper.myLooper() == Looper.getMainLooper()) {
                block()
            } else {
                mainHandler.post(block)
            }
        }

        private fun ensureKuwoBridge(context: Context) {
            val appCtx = context.applicationContext
            KuwoAutoBridge.ensureRegistered(appCtx) { isExit ->
                if (isExit) {
                    handleKuwoExitBroadcast(appCtx)
                } else {
                    refreshActiveSessionsInternal(appCtx, scheduleRetryIfEmpty = false)
                }
            }
        }

        private fun handleKuwoExitBroadcast(context: Context) {
            var removedKuwoNotif = false
            for (pkg in KUWO_PACKAGES) {
                if (notificationMediaByPkg.remove(pkg) != null) {
                    removedKuwoNotif = true
                }
            }
            if (activeController?.packageName in KUWO_PACKAGES) {
                detachController()
            }
            if (removedKuwoNotif || notificationMediaByPkg.isEmpty()) {
                latestLyricHint = ""
                lastArtworkSignature = ""
                pendingArtworkUriSignature = ""
                cachedArtworkBase64 = null
            }
            refreshActiveSessionsInternal(context, scheduleRetryIfEmpty = false)
        }

        fun setStateListener(context: Context?, listener: ((Map<String, Any?>) -> Unit)?) {
            runOnMain {
                if (context != null) {
                    appContext = context.applicationContext
                    ensureKuwoBridge(appContext!!)
                    ensureSessionTracking(appContext!!)
                    refreshActiveSessionsInternal(appContext!!, scheduleRetryIfEmpty = true)
                }
                onStateChangedListener = listener
                listener?.let { it(buildStateMap(appContext ?: instance)) }
            }
        }

        fun hasNotificationPermission(context: Context): Boolean {
            val appCtx = context.applicationContext
            val component = listenerComponent(appCtx)

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                val nm = appCtx.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                if (nm != null) {
                    try {
                        if (nm.isNotificationListenerAccessGranted(component)) {
                            return true
                        }
                    } catch (_: Throwable) {
                    }
                }
            }

            val enabled = Settings.Secure.getString(
                appCtx.contentResolver,
                "enabled_notification_listeners"
            ) ?: return false

            val full = component.flattenToString()
            val short = component.flattenToShortString()
            val entries = enabled.split(':')
            return entries.any { entry ->
                val trimmed = entry.trim()
                trimmed == full ||
                    trimmed == short ||
                    ComponentName.unflattenFromString(trimmed) == component
            } || enabled.contains(full) || enabled.contains(short)
        }

        fun openNotificationPermissionSettings(context: Context) {
            val intent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
        }

        fun onHostResumed(context: Context) {
            val appCtx = context.applicationContext
            runOnMain {
                appContext = appCtx
                emptyRetryCount = 0
                ensureKuwoBridge(appCtx)
                ensureSessionTracking(appCtx)
                instance?.let { syncActiveNotifications(it) }
                refreshActiveSessionsInternal(appCtx, scheduleRetryIfEmpty = true)
            }
        }

        fun refreshAndSnapshot(context: Context): Map<String, Any?> {
            val appCtx = context.applicationContext
            appContext = appCtx
            if (Looper.myLooper() == Looper.getMainLooper()) {
                emptyRetryCount = 0
                ensureKuwoBridge(appCtx)
                ensureSessionTracking(appCtx)
                instance?.let { syncActiveNotifications(it) }
                refreshActiveSessionsInternal(appCtx, scheduleRetryIfEmpty = true)
                return buildStateMap(appCtx)
            }
            val current = buildStateMap(appCtx)
            mainHandler.post {
                onHostResumed(appCtx)
            }
            return current
        }

        fun currentSnapshot(context: Context?): Map<String, Any?> {
            val ctx = (context ?: appContext ?: instance)?.applicationContext
            if (ctx != null) {
                appContext = ctx
                if (Looper.myLooper() == Looper.getMainLooper()) {
                    ensureKuwoBridge(ctx)
                    ensureSessionTracking(ctx)
                    if (activeController == null && hasNotificationPermission(ctx)) {
                        refreshActiveSessionsInternal(ctx, scheduleRetryIfEmpty = false)
                    }
                }
            }
            return buildStateMap(ctx)
        }

        fun getPreferredChannel(context: Context): String {
            preferredChannelCache?.let { return it }
            val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val saved = prefs.getString(KEY_PREFERRED_CHANNEL, CHANNEL_AUTO) ?: CHANNEL_AUTO
            val normalized = if (saved in VALID_CHANNELS) saved else CHANNEL_AUTO
            preferredChannelCache = normalized
            return normalized
        }

        fun setPreferredChannel(context: Context, channel: String): Boolean {
            if (channel !in VALID_CHANNELS) return false
            preferredChannelCache = channel
            context.applicationContext
                .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .edit()
                .putString(KEY_PREFERRED_CHANNEL, channel)
                .apply()
            lastCommandSummary = "已切换控制通道为 $channel"
            emitCurrentState(context.applicationContext)
            return true
        }

        private fun getVerifiedKuwoChannel(context: Context): String {
            verifiedKuwoChannelCache?.let { return it }
            val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val saved = prefs.getString(KEY_VERIFIED_KUWO_CHANNEL, "") ?: ""
            val normalized = if (saved in KUWO_CHANNEL_ORDER) saved else ""
            verifiedKuwoChannelCache = normalized
            return normalized
        }

        private fun saveVerifiedKuwoChannel(context: Context, channel: String) {
            if (channel !in KUWO_CHANNEL_ORDER) return
            verifiedKuwoChannelCache = channel
            context.applicationContext
                .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .edit()
                .putString(KEY_VERIFIED_KUWO_CHANNEL, channel)
                .apply()
        }

        fun sendCommand(context: Context, command: String, value: Long? = null): Boolean {
            val appCtx = context.applicationContext
            appContext = appCtx
            ensureKuwoBridge(appCtx)
            ensureSessionTracking(appCtx)

            val controller = pickBestController(appCtx)

            if (command == "seekTo") {
                if (controller != null && value != null) {
                    controller.transportControls.seekTo(value)
                    lastCommandSummary = "seekTo($value) -> transport_controls"
                    return true
                }
                return false
            }

            if (command !in setOf("playPause", "play", "pause", "next", "previous")) {
                return false
            }

            val isKuwoTarget = isKuwoControlTarget(appCtx, controller)
            if (!isKuwoTarget) {
                if (controller != null) {
                    val sent = executeTransportControls(controller, command)
                    lastCommandSummary = "$command -> transport_controls (${controller.packageName})"
                    return sent
                }
                val sent = executeMediaKeyCommand(appCtx, command)
                lastCommandSummary = "$command -> media_key (无会话兜底)"
                return sent
            }

            // 酷我车机版播控：将 playPause 明确解析为 play / pause，保证回退链路幂等安全
            val wasPlaying = isCurrentlyPlaying(appCtx, controller)
            val resolvedCommand = when (command) {
                "playPause" -> if (wasPlaying) "pause" else "play"
                else -> command
            }

            val preferred = getPreferredChannel(appCtx)
            if (preferred != CHANNEL_AUTO) {
                val sent = executeKuwoChannel(appCtx, preferred, resolvedCommand, controller)
                lastCommandSummary = "$resolvedCommand -> $preferred (手动指定, sent=$sent)"
                return sent
            }

            val verified = getVerifiedKuwoChannel(appCtx)
            val orderedChannels = if (verified.isNotEmpty()) {
                listOf(verified) + KUWO_CHANNEL_ORDER.filter { it != verified }
            } else {
                KUWO_CHANNEL_ORDER
            }

            if (resolvedCommand == "next" || resolvedCommand == "previous") {
                // 切歌每次点击仅发一条通道，绝不连发，避免一次跳两首
                val channel = orderedChannels.firstOrNull {
                    it != CHANNEL_TRANSPORT || controller != null
                } ?: CHANNEL_KUWO_BROADCAST
                val beforeSignature = currentTrackSignature(controller)
                val sent = executeKuwoChannel(appCtx, channel, resolvedCommand, controller)
                lastCommandSummary = "$resolvedCommand -> $channel (单通道)"
                scheduleSkipPassiveVerification(appCtx, channel, beforeSignature)
                return sent
            }

            // play / pause：优先当前优先级通道，短暂等待后若播放状态未改变则依次回退并记住有效通道
            val expectedPlaying = resolvedCommand == "play"
            cancelPendingVerify()
            val seq = ++commandAttemptSeq
            val candidates = orderedChannels.filter { it != CHANNEL_TRANSPORT || controller != null }
            return runPlayPauseAttempt(
                context = appCtx,
                seq = seq,
                candidates = candidates.ifEmpty { listOf(CHANNEL_KUWO_BROADCAST, CHANNEL_MEDIA_KEY) },
                index = 0,
                command = resolvedCommand,
                expectedPlaying = expectedPlaying
            )
        }

        fun testChannelCommand(context: Context, channel: String, command: String): Boolean {
            val appCtx = context.applicationContext
            appContext = appCtx
            ensureKuwoBridge(appCtx)
            ensureSessionTracking(appCtx)

            val controller = pickBestController(appCtx)
            val resolvedCommand = when (command) {
                "playPause" -> if (isCurrentlyPlaying(appCtx, controller)) "pause" else "play"
                "play", "pause", "next", "previous" -> command
                else -> return false
            }

            val sent = executeKuwoChannel(appCtx, channel, resolvedCommand, controller)
            lastCommandSummary = "测试 $resolvedCommand -> $channel (sent=$sent)"
            return sent
        }

        private fun isKuwoControlTarget(context: Context, controller: MediaController?): Boolean {
            if (controller != null) {
                return controller.packageName in KUWO_PACKAGES
            }
            val notifPkg = pickBestNotificationMedia()?.packageName
            if (notifPkg != null && notifPkg !in KUWO_PACKAGES) {
                return false
            }
            return KuwoAutoBridge.currentState().hasActivePlayback ||
                KuwoAutoBridge.getInstalledKuwoApps(context).isNotEmpty()
        }

        private fun executeKuwoChannel(
            context: Context,
            channel: String,
            resolvedCommand: String,
            controller: MediaController?
        ): Boolean {
            return when (channel) {
                CHANNEL_KUWO_BROADCAST -> KuwoAutoBridge.sendMediaButtonCommand(
                    context = context,
                    command = resolvedCommand,
                    preferredPackage = controller?.packageName
                )
                CHANNEL_MEDIA_KEY -> executeMediaKeyCommand(context, resolvedCommand)
                CHANNEL_TRANSPORT -> {
                    val target = controller ?: pickBestController(context) ?: return false
                    executeTransportControls(target, resolvedCommand)
                }
                else -> false
            }
        }

        private fun cancelPendingVerify() {
            pendingVerifyRunnable?.let { mainHandler.removeCallbacks(it) }
            pendingVerifyRunnable = null
        }

        private fun runPlayPauseAttempt(
            context: Context,
            seq: Int,
            candidates: List<String>,
            index: Int,
            command: String,
            expectedPlaying: Boolean
        ): Boolean {
            if (seq != commandAttemptSeq || index >= candidates.size) return false
            val channel = candidates[index]
            val controller = pickBestController(context)
            val startedWallMs = System.currentTimeMillis()
            val sent = executeKuwoChannel(context, channel, command, controller)
            lastCommandSummary = "$command -> $channel (待校验)"

            val verifyRunnable = Runnable {
                if (seq != commandAttemptSeq) return@Runnable
                val currentCtrl = pickBestController(context)
                val observedPlaying = observePlayingStateAfterAttempt(context, currentCtrl, startedWallMs)
                if (observedPlaying == expectedPlaying) {
                    saveVerifiedKuwoChannel(context, channel)
                    lastCommandSummary = "$command -> $channel (已生效)"
                    emitCurrentState(context)
                } else if (index + 1 < candidates.size) {
                    runPlayPauseAttempt(
                        context = context,
                        seq = seq,
                        candidates = candidates,
                        index = index + 1,
                        command = command,
                        expectedPlaying = expectedPlaying
                    )
                } else {
                    lastCommandSummary = "$command -> 已尝试全部通道(${candidates.joinToString(">")})，状态未变化"
                    emitCurrentState(context)
                }
            }
            pendingVerifyRunnable = verifyRunnable
            mainHandler.postDelayed(verifyRunnable, COMMAND_VERIFY_DELAY_MS)
            return sent
        }

        private fun observePlayingStateAfterAttempt(
            context: Context,
            controller: MediaController?,
            startedWallMs: Long
        ): Boolean {
            val kuwo = KuwoAutoBridge.currentState()
            if (kuwo.updatedAtMs >= startedWallMs &&
                kuwo.statusCode in intArrayOf(
                    KuwoAutoBridge.STATUS_PLAYING,
                    KuwoAutoBridge.STATUS_BUFFERING,
                    KuwoAutoBridge.STATUS_PAUSE,
                    KuwoAutoBridge.STATUS_STOP
                )
            ) {
                return kuwo.isPlaying
            }
            return isCurrentlyPlaying(context, controller)
        }

        private fun currentTrackSignature(controller: MediaController?): String {
            val md = controller?.metadata
            val mdTitle = firstNonBlank(
                md?.getString(MediaMetadata.METADATA_KEY_TITLE),
                md?.getString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE)
            )
            val kw = KuwoAutoBridge.currentState()
            return "$mdTitle|${kw.title}|${kw.receivedCount}"
        }

        private fun scheduleSkipPassiveVerification(
            context: Context,
            channel: String,
            beforeSignature: String
        ) {
            cancelPendingVerify()
            val seq = ++commandAttemptSeq
            val runnable = Runnable {
                if (seq != commandAttemptSeq) return@Runnable
                val after = currentTrackSignature(pickBestController(context))
                if (after != beforeSignature) {
                    saveVerifiedKuwoChannel(context, channel)
                    lastCommandSummary = "切歌 -> $channel (曲目已变化)"
                }
            }
            pendingVerifyRunnable = runnable
            mainHandler.postDelayed(runnable, 550L)
        }

        private fun executeTransportControls(controller: MediaController, command: String): Boolean {
            val controls = controller.transportControls
            return when (command) {
                "playPause" -> {
                    val state = controller.playbackState?.state
                    if (state == PlaybackState.STATE_PLAYING || state == PlaybackState.STATE_BUFFERING) {
                        controls.pause()
                    } else {
                        controls.play()
                    }
                    true
                }
                "play" -> {
                    controls.play()
                    true
                }
                "pause" -> {
                    controls.pause()
                    true
                }
                "next" -> {
                    controls.skipToNext()
                    true
                }
                "previous" -> {
                    controls.skipToPrevious()
                    true
                }
                else -> false
            }
        }

        private fun executeMediaKeyCommand(context: Context, command: String): Boolean {
            val keyCode = when (command) {
                "playPause" -> KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE
                "play" -> KeyEvent.KEYCODE_MEDIA_PLAY
                "pause" -> KeyEvent.KEYCODE_MEDIA_PAUSE
                "next" -> KeyEvent.KEYCODE_MEDIA_NEXT
                "previous" -> KeyEvent.KEYCODE_MEDIA_PREVIOUS
                else -> return false
            }
            return dispatchMediaKeyFallback(context, keyCode)
        }

        fun openKuwoOrActivePlayer(context: Context): Boolean {
            val appCtx = context.applicationContext
            val activePkg = pickBestController(appCtx)?.packageName
                ?: pickBestNotificationMedia()?.packageName
            val pm = appCtx.packageManager
            val candidates = buildList {
                addAll(KUWO_PACKAGES)
                if (!activePkg.isNullOrBlank() && activePkg !in KUWO_PACKAGES) {
                    add(activePkg)
                }
            }
            for (pkg in candidates) {
                val launch = pm.getLaunchIntentForPackage(pkg)
                if (launch != null) {
                    launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    appCtx.startActivity(launch)
                    return true
                }
            }
            return false
        }

        private fun dispatchMediaKeyFallback(context: Context, keyCode: Int): Boolean {
            val am = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return false
            return try {
                val now = SystemClock.uptimeMillis()
                am.dispatchMediaKeyEvent(KeyEvent(now, now, KeyEvent.ACTION_DOWN, keyCode, 0))
                am.dispatchMediaKeyEvent(KeyEvent(now, now, KeyEvent.ACTION_UP, keyCode, 0))
                true
            } catch (_: Throwable) {
                false
            }
        }

        private fun ensureSessionTracking(context: Context) {
            val appCtx = context.applicationContext
            val permitted = hasNotificationPermission(appCtx)
            if (!permitted) {
                if (sessionsListenerRegistered) {
                    try {
                        sessionManager?.removeOnActiveSessionsChangedListener(sessionsListener)
                    } catch (_: Throwable) {
                    }
                    sessionsListenerRegistered = false
                }
                detachController()
                return
            }

            if (sessionManager == null) {
                sessionManager = appCtx.getSystemService(Context.MEDIA_SESSION_SERVICE) as? MediaSessionManager
            }

            if (!sessionsListenerRegistered && sessionManager != null) {
                val component = listenerComponent(appCtx)
                try {
                    sessionManager?.addOnActiveSessionsChangedListener(
                        sessionsListener,
                        component,
                        mainHandler
                    )
                    sessionsListenerRegistered = true
                } catch (_: SecurityException) {
                    sessionsListenerRegistered = false
                } catch (_: Throwable) {
                    sessionsListenerRegistered = false
                }
            }

            if (instance == null) {
                maybeRequestRebind(appCtx)
            }
        }

        private fun maybeRequestRebind(context: Context) {
            val now = SystemClock.elapsedRealtime()
            if (now - lastRebindAttemptMs < REBIND_THROTTLE_MS) return
            lastRebindAttemptMs = now
            try {
                requestRebind(listenerComponent(context))
            } catch (_: Throwable) {
            }
        }

        private fun scheduleEmptySessionRetry() {
            if (emptyRetryCount >= 2) return
            emptyRetryCount += 1
            mainHandler.removeCallbacks(emptyRetryRunnable)
            val delayMs = if (emptyRetryCount == 1) 450L else 1200L
            mainHandler.postDelayed(emptyRetryRunnable, delayMs)
        }

        private fun getActiveControllers(context: Context): List<MediaController> {
            val appCtx = context.applicationContext
            if (!hasNotificationPermission(appCtx)) return emptyList()
            val mgr = sessionManager
                ?: (appCtx.getSystemService(Context.MEDIA_SESSION_SERVICE) as? MediaSessionManager)
                    ?.also { sessionManager = it }
                ?: return emptyList()

            val fromManager = try {
                mgr.getActiveSessions(listenerComponent(appCtx))
            } catch (_: SecurityException) {
                emptyList()
            } catch (_: Throwable) {
                emptyList()
            }
            return mergeWithNotificationControllers(appCtx, fromManager)
        }

        private fun mergeWithNotificationControllers(
            context: Context?,
            fromManager: List<MediaController>
        ): List<MediaController> {
            if (context == null || notificationMediaByPkg.isEmpty()) return fromManager
            val merged = ArrayList<MediaController>(fromManager.size + notificationMediaByPkg.size)
            merged.addAll(fromManager)
            for (entry in notificationMediaByPkg.values) {
                val token = entry.sessionToken ?: continue
                val alreadyPresent = merged.any {
                    it.sessionToken == token || it.packageName == entry.packageName
                }
                if (!alreadyPresent) {
                    try {
                        merged.add(MediaController(context.applicationContext, token))
                    } catch (_: Throwable) {
                    }
                }
            }
            return merged
        }

        private fun refreshActiveSessionsInternal(context: Context, scheduleRetryIfEmpty: Boolean) {
            val appCtx = context.applicationContext
            ensureKuwoBridge(appCtx)
            ensureSessionTracking(appCtx)
            val controllers = getActiveControllers(appCtx)
            val preferred = selectPreferredController(controllers)
            attachController(preferred)
            if (controllers.isEmpty() && scheduleRetryIfEmpty && hasNotificationPermission(appCtx)) {
                scheduleEmptySessionRetry()
            } else if (controllers.isNotEmpty()) {
                emptyRetryCount = 0
                mainHandler.removeCallbacks(emptyRetryRunnable)
            }
            emitCurrentState(appCtx)
        }

        fun pickBestController(context: Context? = appContext ?: instance): MediaController? {
            val ctx = context ?: return activeController
            val controllers = getActiveControllers(ctx)
            return selectPreferredController(controllers) ?: activeController
        }

        private fun isControllerPlaying(controller: MediaController): Boolean {
            val state = controller.playbackState?.state
            return state == PlaybackState.STATE_PLAYING || state == PlaybackState.STATE_BUFFERING
        }

        private fun isCurrentlyPlaying(context: Context, controller: MediaController?): Boolean {
            if (controller != null) {
                val state = controller.playbackState
                if (state != null && state.state != PlaybackState.STATE_NONE) {
                    return state.state == PlaybackState.STATE_PLAYING ||
                        state.state == PlaybackState.STATE_BUFFERING
                }
                if (controller.packageName in KUWO_PACKAGES) {
                    val kuwo = KuwoAutoBridge.currentState()
                    if (kuwo.statusCode != KuwoAutoBridge.STATUS_NONE) {
                        return kuwo.isPlaying
                    }
                }
                return isSystemMusicActive(context)
            }
            val kuwo = KuwoAutoBridge.currentState()
            if (kuwo.statusCode != KuwoAutoBridge.STATUS_NONE) {
                return kuwo.isPlaying
            }
            return isSystemMusicActive(context)
        }

        private fun hasControllerMetadata(controller: MediaController): Boolean {
            val md = controller.metadata ?: return false
            val title = firstNonBlank(
                md.getString(MediaMetadata.METADATA_KEY_TITLE),
                md.getString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE)
            )
            val artist = firstNonBlank(
                md.getString(MediaMetadata.METADATA_KEY_ARTIST),
                md.getString(MediaMetadata.METADATA_KEY_ALBUM_ARTIST),
                md.getString(MediaMetadata.METADATA_KEY_DISPLAY_SUBTITLE)
            )
            return title.isNotEmpty() || artist.isNotEmpty()
        }

        private fun selectPreferredController(controllers: List<MediaController>): MediaController? {
            if (controllers.isEmpty()) return null

            // 1. 优先匹配正在播放的酷我音乐
            val playingKuwo = controllers.firstOrNull {
                it.packageName in KUWO_PACKAGES && isControllerPlaying(it)
            }
            if (playingKuwo != null) return playingKuwo

            // 2. 其次匹配其他正在播放的媒体应用
            val playingAny = controllers.firstOrNull { isControllerPlaying(it) }
            if (playingAny != null) return playingAny

            // 3. 其次匹配带元数据或已开启会话的酷我音乐
            val kuwoWithMeta = controllers.firstOrNull {
                it.packageName in KUWO_PACKAGES && hasControllerMetadata(it)
            }
            if (kuwoWithMeta != null) return kuwoWithMeta

            val anyKuwo = controllers.firstOrNull { it.packageName in KUWO_PACKAGES }
            if (anyKuwo != null) return anyKuwo

            // 4. 其余带元数据的会话，最后回退到首个会话
            return controllers.firstOrNull { hasControllerMetadata(it) } ?: controllers.firstOrNull()
        }

        private fun attachController(next: MediaController?) {
            if (activeController?.sessionToken == next?.sessionToken) return
            detachController()
            activeController = next
            if (next != null) {
                try {
                    next.registerCallback(controllerCallback, mainHandler)
                } catch (_: Throwable) {
                }
            }
        }

        private fun detachController() {
            activeController?.let {
                try {
                    it.unregisterCallback(controllerCallback)
                } catch (_: Throwable) {
                }
            }
            activeController = null
        }

        private fun emitCurrentState(context: Context?) {
            val snapshot = buildStateMap(context)
            runOnMain {
                onStateChangedListener?.invoke(snapshot)
            }
        }

        private fun pickBestNotificationMedia(preferredPkg: String? = null): CachedNotificationMedia? {
            if (notificationMediaByPkg.isEmpty()) return null
            if (!preferredPkg.isNullOrBlank()) {
                notificationMediaByPkg[preferredPkg]?.let { return it }
            }
            return notificationMediaByPkg.values
                .sortedWith(
                    compareByDescending<CachedNotificationMedia> { it.isMediaStyle }
                        .thenByDescending { it.title.isNotEmpty() }
                        .thenByDescending { it.updatedAtMs }
                        .thenByDescending { it.packageName in KUWO_PACKAGES }
                )
                .firstOrNull()
        }

        private fun firstNonBlank(vararg values: String?): String {
            for (v in values) {
                val trimmed = v?.trim()
                if (!trimmed.isNullOrEmpty()) return trimmed
            }
            return ""
        }

        private fun resolveAppName(context: Context?, pkg: String): String {
            if (pkg.isEmpty() || context == null) return pkg
            return try {
                val pm = context.packageManager
                val ai = pm.getApplicationInfo(pkg, 0)
                pm.getApplicationLabel(ai).toString()
            } catch (_: Throwable) {
                pkg
            }
        }

        private fun buildStateMap(context: Context?): Map<String, Any?> {
            val ctx = context ?: appContext ?: instance
            val permitted = ctx?.let { hasNotificationPermission(it) } ?: false
            val serviceConnected = instance != null
            val controller = activeController ?: pickBestController(ctx)
            val kuwoBroadcast = KuwoAutoBridge.currentState()

            if (controller == null) {
                // 优先合并酷我车载广播状态（即便尚未建立 MediaSession 或未拿到通知元数据）
                if (kuwoBroadcast.hasActivePlayback) {
                    val kuwoPkg = ctx?.let {
                        KuwoAutoBridge.resolvePreferredKuwoPackage(it)
                    }.orEmpty().ifEmpty { KUWO_PACKAGES.first() }
                    val kuwoNotif = notificationMediaByPkg[kuwoPkg]
                    val title = firstNonBlank(kuwoBroadcast.title, kuwoNotif?.title)
                    val artist = firstNonBlank(kuwoBroadcast.artist, kuwoNotif?.artist)
                    val album = firstNonBlank(kuwoBroadcast.album, kuwoNotif?.album)
                    val isPlaying = when (kuwoBroadcast.statusCode) {
                        KuwoAutoBridge.STATUS_PLAYING, KuwoAutoBridge.STATUS_BUFFERING -> true
                        KuwoAutoBridge.STATUS_PAUSE, KuwoAutoBridge.STATUS_STOP -> false
                        else -> isSystemMusicActive(ctx)
                    }
                    val appName = resolveAppName(ctx, kuwoPkg).let {
                        if (it == kuwoPkg) "酷我音乐" else it
                    }
                    val lyric = firstNonBlank(kuwoNotif?.lyricHint, latestLyricHint)
                    return mapOf(
                        "hasPermission" to permitted,
                        "connected" to (serviceConnected || permitted || KuwoAutoBridge.isRegistered()),
                        "hasActiveMedia" to (title.isNotEmpty() || artist.isNotEmpty() || isPlaying),
                        "isKuwo" to true,
                        "packageName" to kuwoPkg,
                        "appName" to appName,
                        "title" to title,
                        "artist" to artist,
                        "album" to album,
                        "lyricHint" to lyric,
                        "isPlaying" to isPlaying,
                        "durationMs" to 0L,
                        "positionMs" to 0L,
                        "artworkBase64" to kuwoNotif?.artworkBase64
                    )
                }

                val notif = pickBestNotificationMedia()
                if (notif != null && (notif.title.isNotEmpty() || notif.artist.isNotEmpty())) {
                    val pkg = notif.packageName
                    val appName = resolveAppName(ctx, pkg)
                    val audioActive = isSystemMusicActive(ctx)
                    val art = notif.artworkBase64
                    val lyric = firstNonBlank(notif.lyricHint, latestLyricHint)
                    return mapOf(
                        "hasPermission" to permitted,
                        "connected" to serviceConnected,
                        "hasActiveMedia" to true,
                        "isKuwo" to (pkg in KUWO_PACKAGES),
                        "packageName" to pkg,
                        "appName" to appName,
                        "title" to notif.title,
                        "artist" to notif.artist,
                        "album" to notif.album,
                        "lyricHint" to lyric,
                        "isPlaying" to audioActive,
                        "durationMs" to 0L,
                        "positionMs" to 0L,
                        "artworkBase64" to art
                    )
                }

                return mapOf(
                    "hasPermission" to permitted,
                    "connected" to serviceConnected,
                    "hasActiveMedia" to false,
                    "isKuwo" to false,
                    "packageName" to "",
                    "appName" to "",
                    "title" to "",
                    "artist" to "",
                    "album" to "",
                    "lyricHint" to "",
                    "isPlaying" to false,
                    "durationMs" to 0L,
                    "positionMs" to 0L,
                    "artworkBase64" to null
                )
            }

            val pkg = controller.packageName
            val isKuwo = pkg in KUWO_PACKAGES
            val appName = resolveAppName(ctx, pkg)
            val notifFallback = notificationMediaByPkg[pkg]
            val kuwoFallback = if (isKuwo) kuwoBroadcast else null

            val metadata = controller.metadata
            val state = controller.playbackState
            val title = firstNonBlank(
                metadata?.getString(MediaMetadata.METADATA_KEY_TITLE),
                metadata?.getString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE),
                kuwoFallback?.title,
                notifFallback?.title
            )
            val artist = firstNonBlank(
                metadata?.getString(MediaMetadata.METADATA_KEY_ARTIST),
                metadata?.getString(MediaMetadata.METADATA_KEY_ALBUM_ARTIST),
                metadata?.getString(MediaMetadata.METADATA_KEY_DISPLAY_SUBTITLE),
                kuwoFallback?.artist,
                notifFallback?.artist
            )
            val album = firstNonBlank(
                metadata?.getString(MediaMetadata.METADATA_KEY_ALBUM),
                metadata?.getString(MediaMetadata.METADATA_KEY_DISPLAY_DESCRIPTION),
                kuwoFallback?.album,
                notifFallback?.album
            )
            val durationMs = (metadata?.getLong(MediaMetadata.METADATA_KEY_DURATION) ?: 0L)
                .coerceAtLeast(0L)
            val positionMs = (state?.position ?: 0L).coerceAtLeast(0L)
            val isPlaying = if (state != null && state.state != PlaybackState.STATE_NONE) {
                state.state == PlaybackState.STATE_PLAYING ||
                    state.state == PlaybackState.STATE_BUFFERING
            } else if (kuwoFallback != null && kuwoFallback.statusCode != KuwoAutoBridge.STATUS_NONE) {
                kuwoFallback.isPlaying
            } else {
                isSystemMusicActive(ctx) && (title.isNotEmpty() || artist.isNotEmpty())
            }

            val artUri = firstNonBlank(
                metadata?.getString(MediaMetadata.METADATA_KEY_ALBUM_ART_URI),
                metadata?.getString(MediaMetadata.METADATA_KEY_ART_URI),
                metadata?.getString(MediaMetadata.METADATA_KEY_DISPLAY_ICON_URI)
            )
            val rawBmp = metadata?.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART)
                ?: metadata?.getBitmap(MediaMetadata.METADATA_KEY_ART)
                ?: metadata?.getBitmap(MediaMetadata.METADATA_KEY_DISPLAY_ICON)

            val signature = "$pkg|$title|$artist|$album|$artUri"
            if (signature != lastArtworkSignature) {
                lastArtworkSignature = signature
                pendingArtworkUriSignature = ""
                cachedArtworkBase64 = when {
                    rawBmp != null -> encodeCompressedArtwork(rawBmp)
                    else -> notifFallback?.artworkBase64
                }
                if (rawBmp == null && artUri.isNotEmpty() && ctx != null) {
                    loadArtworkFromUriAsync(ctx, artUri, signature)
                }
            } else if (cachedArtworkBase64 == null) {
                if (rawBmp != null) {
                    cachedArtworkBase64 = encodeCompressedArtwork(rawBmp)
                } else if (notifFallback?.artworkBase64 != null) {
                    cachedArtworkBase64 = notifFallback.artworkBase64
                } else if (artUri.isNotEmpty() &&
                    ctx != null &&
                    pendingArtworkUriSignature != signature
                ) {
                    loadArtworkFromUriAsync(ctx, artUri, signature)
                }
            }

            val lyric = firstNonBlank(notifFallback?.lyricHint, latestLyricHint)
            return mapOf(
                "hasPermission" to permitted,
                "connected" to (serviceConnected || permitted),
                "hasActiveMedia" to (title.isNotEmpty() || artist.isNotEmpty() || isPlaying),
                "isKuwo" to isKuwo,
                "packageName" to pkg,
                "appName" to appName,
                "title" to title,
                "artist" to artist,
                "album" to album,
                "lyricHint" to lyric,
                "isPlaying" to isPlaying,
                "durationMs" to durationMs,
                "positionMs" to positionMs,
                "artworkBase64" to cachedArtworkBase64
            )
        }

        fun getDiagnostics(context: Context): Map<String, Any?> {
            val appCtx = context.applicationContext
            appContext = appCtx
            ensureKuwoBridge(appCtx)
            ensureSessionTracking(appCtx)
            instance?.let { syncActiveNotifications(it) }

            val controllers = getActiveControllers(appCtx)
            val preferredCtrl = selectPreferredController(controllers) ?: activeController

            val sessionList = controllers.map { ctrl ->
                val md = ctrl.metadata
                val st = ctrl.playbackState
                mapOf(
                    "packageName" to ctrl.packageName,
                    "appName" to resolveAppName(appCtx, ctrl.packageName),
                    "isPreferred" to (ctrl.sessionToken == preferredCtrl?.sessionToken),
                    "playbackState" to formatPlaybackState(st?.state),
                    "positionMs" to (st?.position ?: 0L),
                    "actions" to formatPlaybackActions(st?.actions ?: 0L),
                    "title" to firstNonBlank(
                        md?.getString(MediaMetadata.METADATA_KEY_TITLE),
                        md?.getString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE)
                    ),
                    "artist" to firstNonBlank(
                        md?.getString(MediaMetadata.METADATA_KEY_ARTIST),
                        md?.getString(MediaMetadata.METADATA_KEY_ALBUM_ARTIST),
                        md?.getString(MediaMetadata.METADATA_KEY_DISPLAY_SUBTITLE)
                    ),
                    "album" to firstNonBlank(
                        md?.getString(MediaMetadata.METADATA_KEY_ALBUM),
                        md?.getString(MediaMetadata.METADATA_KEY_DISPLAY_DESCRIPTION)
                    ),
                    "durationMs" to (md?.getLong(MediaMetadata.METADATA_KEY_DURATION) ?: 0L)
                )
            }

            val notifList = notificationMediaByPkg.values.map { item ->
                mapOf(
                    "packageName" to item.packageName,
                    "isMediaStyle" to item.isMediaStyle,
                    "hasSessionToken" to (item.sessionToken != null),
                    "title" to item.title,
                    "artist" to item.artist,
                    "album" to item.album,
                    "lyricHint" to item.lyricHint,
                    "hasArtwork" to (item.artworkBase64 != null),
                    "updatedAtMs" to item.updatedAtMs
                )
            }

            return mapOf(
                "hasPermission" to hasNotificationPermission(appCtx),
                "serviceConnected" to (instance != null),
                "isSystemMusicActive" to isSystemMusicActive(appCtx),
                "preferredChannel" to getPreferredChannel(appCtx),
                "verifiedChannel" to getVerifiedKuwoChannel(appCtx),
                "lastCommandSummary" to lastCommandSummary,
                "activeSessions" to sessionList,
                "notifications" to notifList,
                "kuwoBroadcast" to KuwoAutoBridge.diagnosticsMap(appCtx),
                "currentSnapshot" to buildStateMap(appCtx).filterKeys { it != "artworkBase64" }
            )
        }

        private fun formatPlaybackState(state: Int?): String = when (state) {
            null -> "null"
            PlaybackState.STATE_NONE -> "NONE(0)"
            PlaybackState.STATE_STOPPED -> "STOPPED(1)"
            PlaybackState.STATE_PAUSED -> "PAUSED(2)"
            PlaybackState.STATE_PLAYING -> "PLAYING(3)"
            PlaybackState.STATE_FAST_FORWARDING -> "FF(4)"
            PlaybackState.STATE_REWINDING -> "REW(5)"
            PlaybackState.STATE_BUFFERING -> "BUFFERING(6)"
            PlaybackState.STATE_ERROR -> "ERROR(7)"
            PlaybackState.STATE_CONNECTING -> "CONNECTING(8)"
            PlaybackState.STATE_SKIPPING_TO_PREVIOUS -> "SKIP_PREV(9)"
            PlaybackState.STATE_SKIPPING_TO_NEXT -> "SKIP_NEXT(10)"
            else -> "UNKNOWN($state)"
        }

        private fun formatPlaybackActions(actions: Long): String {
            if (actions == 0L) return "NONE"
            val flags = ArrayList<String>()
            if ((actions and PlaybackState.ACTION_PLAY) != 0L) flags.add("PLAY")
            if ((actions and PlaybackState.ACTION_PAUSE) != 0L) flags.add("PAUSE")
            if ((actions and PlaybackState.ACTION_PLAY_PAUSE) != 0L) flags.add("PLAY_PAUSE")
            if ((actions and PlaybackState.ACTION_SKIP_TO_NEXT) != 0L) flags.add("NEXT")
            if ((actions and PlaybackState.ACTION_SKIP_TO_PREVIOUS) != 0L) flags.add("PREV")
            if ((actions and PlaybackState.ACTION_SEEK_TO) != 0L) flags.add("SEEK")
            return if (flags.isEmpty()) "0x${actions.toString(16)}" else flags.joinToString("|")
        }

        private fun isSystemMusicActive(context: Context?): Boolean {
            if (context == null) return false
            return try {
                val am = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                am?.isMusicActive == true
            } catch (_: Throwable) {
                false
            }
        }

        private fun loadArtworkFromUriAsync(
            context: Context,
            uriString: String,
            signature: String
        ) {
            pendingArtworkUriSignature = signature
            val appCtx = context.applicationContext
            artworkExecutor.execute {
                val encoded = decodeArtworkUriToBase64(appCtx, uriString)
                mainHandler.post {
                    if (lastArtworkSignature == signature && encoded != null) {
                        cachedArtworkBase64 = encoded
                        emitCurrentState(appCtx)
                    }
                }
            }
        }

        private fun decodeArtworkUriToBase64(context: Context, uriString: String): String? {
            return try {
                val lower = uriString.lowercase()
                if (lower.startsWith("http://") || lower.startsWith("https://")) {
                    val conn = (URL(uriString).openConnection() as? HttpURLConnection)?.apply {
                        connectTimeout = 4000
                        readTimeout = 4000
                        instanceFollowRedirects = true
                    } ?: return null
                    try {
                        if (conn.responseCode !in 200..299) return null
                        val bytes = conn.inputStream.use { it.readBytes() }
                        decodeDownsampledBytes(bytes)
                    } finally {
                        conn.disconnect()
                    }
                } else {
                    val uri = Uri.parse(uriString)
                    val bytes = context.contentResolver.openInputStream(uri)?.use {
                        it.readBytes()
                    } ?: return null
                    decodeDownsampledBytes(bytes)
                }
            } catch (_: Throwable) {
                null
            }
        }

        private fun decodeDownsampledBytes(bytes: ByteArray): String? {
            if (bytes.isEmpty()) return null
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
            val w = bounds.outWidth
            val h = bounds.outHeight
            if (w <= 0 || h <= 0) return null

            var sampleSize = 1
            while (w / sampleSize > MAX_ARTWORK_DIM * 2 || h / sampleSize > MAX_ARTWORK_DIM * 2) {
                sampleSize *= 2
            }
            val opts = BitmapFactory.Options().apply { inSampleSize = sampleSize }
            val bmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts) ?: return null
            return try {
                encodeCompressedArtwork(bmp)
            } finally {
                if (!bmp.isRecycled) bmp.recycle()
            }
        }

        private fun encodeCompressedArtwork(source: Bitmap): String? {
            return try {
                val w = source.width
                val h = source.height
                if (w <= 0 || h <= 0) return null
                val scale = minOf(MAX_ARTWORK_DIM.toFloat() / w, MAX_ARTWORK_DIM.toFloat() / h, 1f)
                val targetBmp = if (scale < 1f) {
                    Bitmap.createScaledBitmap(
                        source,
                        (w * scale).toInt().coerceAtLeast(1),
                        (h * scale).toInt().coerceAtLeast(1),
                        true
                    )
                } else {
                    source
                }
                val out = ByteArrayOutputStream()
                targetBmp.compress(Bitmap.CompressFormat.JPEG, 82, out)
                if (targetBmp !== source) targetBmp.recycle()
                Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP)
            } catch (_: Throwable) {
                null
            }
        }

        private fun syncActiveNotifications(service: CarMediaNotificationService) {
            val active = try {
                service.activeNotifications
            } catch (_: Throwable) {
                null
            } ?: return
            var changed = false
            for (sbn in active) {
                if (ingestNotification(service, sbn)) {
                    changed = true
                }
            }
            if (changed) {
                refreshActiveSessionsInternal(service.applicationContext, scheduleRetryIfEmpty = false)
            }
        }

        private fun ingestNotification(context: Context, sbn: StatusBarNotification): Boolean {
            val pkg = sbn.packageName ?: return false
            if (pkg == context.packageName) return false
            val notification = sbn.notification ?: return false
            val extras = notification.extras ?: Bundle.EMPTY

            val template = extras.getString(Notification.EXTRA_TEMPLATE).orEmpty()
            val sessionToken = getParcelableCompat(
                extras,
                Notification.EXTRA_MEDIA_SESSION,
                MediaSession.Token::class.java
            )
            val isMediaStyle = template.contains("MediaStyle", ignoreCase = true) ||
                sessionToken != null ||
                notification.category == Notification.CATEGORY_TRANSPORT

            val isKuwo = pkg in KUWO_PACKAGES
            val matchesActive = pkg == activeController?.packageName
            if (!isKuwo && !matchesActive && !isMediaStyle) {
                return false
            }

            val title = firstNonBlank(
                extractCharSeq(extras, Notification.EXTRA_TITLE),
                extractCharSeq(extras, Notification.EXTRA_TITLE_BIG)
            )
            val text = extractCharSeq(extras, Notification.EXTRA_TEXT)
            val subText = extractCharSeq(extras, Notification.EXTRA_SUB_TEXT)
            val ticker = notification.tickerText?.toString()?.trim().orEmpty()

            val lyricCandidate = when {
                ticker.isNotEmpty() && ticker != title && ticker != text -> ticker
                subText.isNotEmpty() && subText != title && subText != text -> subText
                else -> ""
            }
            if (lyricCandidate.isNotEmpty()) {
                latestLyricHint = lyricCandidate
            }

            // 忽略非媒体通知且无有效曲目标题的普通通知（例如更新提示/下载通知），避免覆盖已有媒体缓存
            val existing = notificationMediaByPkg[pkg]
            if (!isMediaStyle && title.isEmpty()) {
                if (existing != null && lyricCandidate.isNotEmpty() && existing.lyricHint != lyricCandidate) {
                    notificationMediaByPkg[pkg] = existing.copy(
                        lyricHint = lyricCandidate,
                        updatedAtMs = sbn.postTime
                    )
                    return true
                }
                return lyricCandidate.isNotEmpty()
            }

            val resolvedTitle = title.ifEmpty { existing?.title ?: "" }
            val resolvedArtist = text.ifEmpty { existing?.artist ?: "" }
            val resolvedAlbum = if (subText.isNotEmpty() && subText != resolvedTitle && subText != resolvedArtist) {
                subText
            } else {
                existing?.album ?: ""
            }

            val artworkBase64 = if (
                existing != null &&
                existing.title == resolvedTitle &&
                existing.artist == resolvedArtist &&
                existing.artworkBase64 != null
            ) {
                existing.artworkBase64
            } else {
                extractNotificationArtwork(context, notification, extras) ?: existing?.artworkBase64
            }

            notificationMediaByPkg[pkg] = CachedNotificationMedia(
                key = sbn.key,
                packageName = pkg,
                title = resolvedTitle,
                artist = resolvedArtist,
                album = resolvedAlbum,
                lyricHint = lyricCandidate.ifEmpty { existing?.lyricHint ?: "" },
                isMediaStyle = isMediaStyle,
                sessionToken = sessionToken ?: existing?.sessionToken,
                artworkBase64 = artworkBase64,
                updatedAtMs = sbn.postTime
            )
            return true
        }

        private fun extractCharSeq(extras: Bundle, key: String): String =
            extras.getCharSequence(key)?.toString()?.trim().orEmpty()

        private fun extractNotificationArtwork(
            context: Context,
            notification: Notification,
            extras: Bundle
        ): String? {
            val largeIcon = notification.getLargeIcon()
            if (largeIcon != null) {
                iconToCompressedBase64(context, largeIcon)?.let { return it }
            }

            @Suppress("DEPRECATION")
            val candidateKeys = arrayOf(
                Notification.EXTRA_LARGE_ICON_BIG,
                Notification.EXTRA_LARGE_ICON,
                Notification.EXTRA_PICTURE
            )
            for (key in candidateKeys) {
                getParcelableCompat(extras, key, Bitmap::class.java)?.let { bmp ->
                    encodeCompressedArtwork(bmp)?.let { return it }
                }
                getParcelableCompat(extras, key, Icon::class.java)?.let { icon ->
                    iconToCompressedBase64(context, icon)?.let { return it }
                }
            }
            return null
        }

        private fun iconToCompressedBase64(context: Context, icon: Icon): String? {
            return try {
                val drawable = icon.loadDrawable(context) ?: return null
                drawableToCompressedBase64(drawable)
            } catch (_: Throwable) {
                null
            }
        }

        private fun drawableToCompressedBase64(drawable: Drawable): String? {
            if (drawable is BitmapDrawable && drawable.bitmap != null) {
                return encodeCompressedArtwork(drawable.bitmap)
            }
            val rawW = drawable.intrinsicWidth.takeIf { it > 0 } ?: MAX_ARTWORK_DIM
            val rawH = drawable.intrinsicHeight.takeIf { it > 0 } ?: MAX_ARTWORK_DIM
            val scale = minOf(MAX_ARTWORK_DIM.toFloat() / rawW, MAX_ARTWORK_DIM.toFloat() / rawH, 1f)
            val w = (rawW * scale).toInt().coerceAtLeast(1)
            val h = (rawH * scale).toInt().coerceAtLeast(1)
            val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            return try {
                val canvas = Canvas(bmp)
                drawable.setBounds(0, 0, w, h)
                drawable.draw(canvas)
                encodeCompressedArtwork(bmp)
            } finally {
                if (!bmp.isRecycled) bmp.recycle()
            }
        }

        private fun <T> getParcelableCompat(bundle: Bundle, key: String, clazz: Class<T>): T? {
            return try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    bundle.getParcelable(key, clazz)
                } else {
                    @Suppress("DEPRECATION")
                    val raw = bundle.getParcelable<android.os.Parcelable>(key)
                    if (clazz.isInstance(raw)) clazz.cast(raw) else null
                }
            } catch (_: Throwable) {
                null
            }
        }
    }

    override fun onListenerConnected() {
        super.onListenerConnected()
        runOnMain {
            instance = this
            appContext = applicationContext
            emptyRetryCount = 0
            ensureKuwoBridge(applicationContext)
            ensureSessionTracking(applicationContext)
            syncActiveNotifications(this)
            refreshActiveSessionsInternal(applicationContext, scheduleRetryIfEmpty = true)
        }
    }

    override fun onListenerDisconnected() {
        super.onListenerDisconnected()
        runOnMain {
            if (instance === this) instance = null
            emitCurrentState(appContext ?: applicationContext)
        }
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        runOnMain {
            appContext = applicationContext
            ensureKuwoBridge(applicationContext)
            if (ingestNotification(applicationContext, sbn)) {
                refreshActiveSessionsInternal(applicationContext, scheduleRetryIfEmpty = false)
            }
        }
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification?) {
        if (sbn == null) return
        runOnMain {
            val pkg = sbn.packageName ?: return@runOnMain
            val cached = notificationMediaByPkg[pkg]
            if (cached != null && cached.key == sbn.key) {
                notificationMediaByPkg.remove(pkg)
                if (notificationMediaByPkg.isEmpty()) {
                    latestLyricHint = ""
                }
                syncActiveNotifications(this)
                refreshActiveSessionsInternal(applicationContext, scheduleRetryIfEmpty = false)
            }
        }
    }
}
