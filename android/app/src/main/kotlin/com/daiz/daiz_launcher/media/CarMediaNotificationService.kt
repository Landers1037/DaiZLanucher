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
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.RemoteViews
import java.io.ByteArrayOutputStream
import java.io.File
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
        val iconArtworkBase64: String?,
        val remoteViewsArtworkBase64: String?,
        val hasLargeIcon: Boolean,
        val hasContentView: Boolean,
        val hasBigContentView: Boolean,
        val extraKeys: List<String>,
        val updatedAtMs: Long
    ) {
        val hasAnyArtwork: Boolean
            get() = iconArtworkBase64 != null || remoteViewsArtworkBase64 != null
    }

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

        const val ARTWORK_SOURCE_AUTO = "auto"
        const val ARTWORK_SOURCE_MEDIA_SESSION = "media_session"
        const val ARTWORK_SOURCE_NOTIFICATION_ICON = "notification_icon"
        const val ARTWORK_SOURCE_NOTIFICATION_REMOTE_VIEWS = "notification_remote_views"
        const val ARTWORK_SOURCE_KUWO_BROADCAST_EXTRA = "kuwo_broadcast_extra"
        const val ARTWORK_SOURCE_DEFAULT_ONLY = "default_only"

        private val VALID_CHANNELS = setOf(
            CHANNEL_AUTO,
            CHANNEL_KUWO_BROADCAST,
            CHANNEL_MEDIA_KEY,
            CHANNEL_TRANSPORT
        )
        private val VALID_ARTWORK_SOURCES = setOf(
            ARTWORK_SOURCE_AUTO,
            ARTWORK_SOURCE_MEDIA_SESSION,
            ARTWORK_SOURCE_NOTIFICATION_ICON,
            ARTWORK_SOURCE_NOTIFICATION_REMOTE_VIEWS,
            ARTWORK_SOURCE_KUWO_BROADCAST_EXTRA,
            ARTWORK_SOURCE_DEFAULT_ONLY
        )
        private val KUWO_CHANNEL_ORDER = listOf(
            CHANNEL_KUWO_BROADCAST,
            CHANNEL_MEDIA_KEY,
            CHANNEL_TRANSPORT
        )

        private const val PREFS_NAME = "daiz_media_prefs"
        private const val KEY_PREFERRED_CHANNEL = "preferred_channel"
        private const val KEY_VERIFIED_KUWO_CHANNEL = "verified_kuwo_channel"
        private const val KEY_ARTWORK_SOURCE = "artwork_fetch_source"
        private const val KEY_CUSTOM_ARTWORK_KEYS = "custom_artwork_extra_keys"

        private const val REBIND_THROTTLE_MS = 3000L
        private const val COMMAND_VERIFY_DELAY_MS = 420L
        private const val MAX_ARTWORK_DIM = 240
        private const val MAX_VALID_DURATION_MS = 12L * 60 * 60_000L
        private const val MAX_UNKNOWN_DURATION_POS_MS = 60L * 60_000L

        @Volatile
        private var instance: CarMediaNotificationService? = null

        private var appContext: Context? = null
        private val mainHandler = Handler(Looper.getMainLooper())
        private val artworkExecutor = Executors.newSingleThreadExecutor()

        private var onStateChangedListener: ((Map<String, Any?>) -> Unit)? = null
        private var sessionManager: MediaSessionManager? = null
        private var sessionsListenerRegistered = false
        private var activeController: MediaController? = null

        private var controllerTokenSignature: MediaSession.Token? = null
        private var controllerStateUpdatedAtMs: Long = 0L
        private var controllerLastPlaybackStateCode: Int = PlaybackState.STATE_NONE
        private var controllerMetadataUpdatedAtMs: Long = 0L
        private var controllerLastTrackKey: String = ""

        private var inferredPlayingState: Boolean? = null
        private var inferredStateUpdatedAtMs: Long = 0L

        private var lastRebindAttemptMs = 0L
        private var emptyRetryCount = 0

        private var lastArtworkSignature: String = ""
        private var pendingArtworkUriSignature: String = ""
        private var cachedArtworkBase64: String? = null
        private var lastArtworkOrigin: String = ""
        private var latestLyricHint: String = ""

        private var preferredChannelCache: String? = null
        private var verifiedKuwoChannelCache: String? = null
        private var artworkSourceCache: String? = null
        private var customArtworkExtraKeysCache: List<String>? = null
        private var lastCommandSummary: String = ""
        private var commandAttemptSeq = 0
        private var pendingVerifyRunnable: Runnable? = null
        private var pendingSecondaryVerifyRunnable: Runnable? = null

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
                syncControllerFreshness(activeController, fromStateCallback = true)
                emitCurrentState(appContext ?: instance)
            }

            override fun onMetadataChanged(metadata: MediaMetadata?) {
                syncControllerFreshness(activeController, fromMetadataCallback = true)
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
            inferredPlayingState = null
            inferredStateUpdatedAtMs = 0L
            if (removedKuwoNotif || notificationMediaByPkg.isEmpty()) {
                latestLyricHint = ""
                lastArtworkSignature = ""
                pendingArtworkUriSignature = ""
                cachedArtworkBase64 = null
                lastArtworkOrigin = ""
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

        fun getArtworkSource(context: Context): String {
            artworkSourceCache?.let { return it }
            val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val saved = prefs.getString(KEY_ARTWORK_SOURCE, ARTWORK_SOURCE_AUTO) ?: ARTWORK_SOURCE_AUTO
            val normalized = if (saved in VALID_ARTWORK_SOURCES) saved else ARTWORK_SOURCE_AUTO
            artworkSourceCache = normalized
            return normalized
        }

        fun getCustomArtworkExtraKeys(context: Context): List<String> {
            customArtworkExtraKeysCache?.let { return it }
            val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val raw = prefs.getString(KEY_CUSTOM_ARTWORK_KEYS, "") ?: ""
            val parsed = parseCustomExtraKeys(raw)
            customArtworkExtraKeysCache = parsed
            return parsed
        }

        private fun parseCustomExtraKeys(raw: String): List<String> =
            raw.split(',', '\n', ';', ' ')
                .map { it.trim() }
                .filter { it.isNotEmpty() }
                .distinct()

        fun setArtworkFetchConfig(
            context: Context,
            source: String,
            customExtraKeys: List<String>
        ): Boolean {
            val appCtx = context.applicationContext
            appContext = appCtx
            val normalizedSource = if (source in VALID_ARTWORK_SOURCES) source else ARTWORK_SOURCE_AUTO
            val normalizedKeys = customExtraKeys
                .map { it.trim() }
                .filter { it.isNotEmpty() }
                .distinct()

            artworkSourceCache = normalizedSource
            customArtworkExtraKeysCache = normalizedKeys

            appCtx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .edit()
                .putString(KEY_ARTWORK_SOURCE, normalizedSource)
                .putString(KEY_CUSTOM_ARTWORK_KEYS, normalizedKeys.joinToString(","))
                .apply()

            lastArtworkSignature = ""
            pendingArtworkUriSignature = ""
            cachedArtworkBase64 = null
            lastArtworkOrigin = ""

            runOnMain {
                instance?.let { syncActiveNotifications(it) }
                refreshActiveSessionsInternal(appCtx, scheduleRetryIfEmpty = false)
            }
            return true
        }

        fun encodeBitmapForBridge(bitmap: Bitmap): String? = encodeCompressedArtwork(bitmap)

        fun decodeBytesForBridge(bytes: ByteArray): String? = decodeDownsampledBytes(bytes)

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
                val sent = if (controller != null) {
                    val ok = executeTransportControls(controller, command)
                    lastCommandSummary = "$command -> transport_controls (${controller.packageName})"
                    ok
                } else {
                    val ok = executeMediaKeyCommand(appCtx, command)
                    lastCommandSummary = "$command -> media_key (无会话兜底)"
                    ok
                }
                if (sent) {
                    schedulePostCommandRefresh(appCtx)
                }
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
                val startedWallMs = System.currentTimeMillis()
                val sent = executeKuwoChannel(appCtx, preferred, resolvedCommand, controller)
                lastCommandSummary = "$resolvedCommand -> $preferred (手动指定, sent=$sent)"
                if (resolvedCommand == "next" || resolvedCommand == "previous") {
                    scheduleSkipPassiveVerification(appCtx, preferred, currentTrackSignature(controller))
                } else {
                    scheduleManualPlayPauseVerify(
                        context = appCtx,
                        channel = preferred,
                        command = resolvedCommand,
                        expectedPlaying = resolvedCommand == "play",
                        startedWallMs = startedWallMs
                    )
                }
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
            pendingSecondaryVerifyRunnable?.let { mainHandler.removeCallbacks(it) }
            pendingSecondaryVerifyRunnable = null
        }

        private fun schedulePostCommandRefresh(context: Context) {
            cancelPendingVerify()
            val seq = ++commandAttemptSeq
            val first = Runnable {
                if (seq != commandAttemptSeq) return@Runnable
                instance?.let { syncActiveNotifications(it) }
                refreshActiveSessionsInternal(context, scheduleRetryIfEmpty = false)
            }
            val second = Runnable {
                if (seq != commandAttemptSeq) return@Runnable
                instance?.let { syncActiveNotifications(it) }
                refreshActiveSessionsInternal(context, scheduleRetryIfEmpty = false)
            }
            pendingVerifyRunnable = first
            pendingSecondaryVerifyRunnable = second
            mainHandler.postDelayed(first, 360L)
            mainHandler.postDelayed(second, 950L)
        }

        private fun scheduleManualPlayPauseVerify(
            context: Context,
            channel: String,
            command: String,
            expectedPlaying: Boolean,
            startedWallMs: Long
        ) {
            cancelPendingVerify()
            val seq = ++commandAttemptSeq
            val runnable = Runnable {
                if (seq != commandAttemptSeq) return@Runnable
                instance?.let { syncActiveNotifications(it) }
                val currentCtrl = pickBestController(context)
                syncControllerFreshness(currentCtrl)
                val observed = observePlayingStateAfterAttempt(context, currentCtrl, startedWallMs)
                if (observed == expectedPlaying) {
                    inferredPlayingState = expectedPlaying
                    inferredStateUpdatedAtMs = System.currentTimeMillis()
                    lastCommandSummary = "$command -> $channel (手动指定已生效)"
                }
                refreshActiveSessionsInternal(context, scheduleRetryIfEmpty = false)
            }
            pendingVerifyRunnable = runnable
            mainHandler.postDelayed(runnable, COMMAND_VERIFY_DELAY_MS)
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
                instance?.let { syncActiveNotifications(it) }
                val currentCtrl = pickBestController(context)
                syncControllerFreshness(currentCtrl)
                val observedPlaying = observePlayingStateAfterAttempt(context, currentCtrl, startedWallMs)
                if (observedPlaying == expectedPlaying) {
                    saveVerifiedKuwoChannel(context, channel)
                    inferredPlayingState = expectedPlaying
                    inferredStateUpdatedAtMs = System.currentTimeMillis()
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
            if (kuwo.statusUpdatedAtMs >= startedWallMs &&
                kuwo.statusCode in intArrayOf(
                    KuwoAutoBridge.STATUS_PLAYING,
                    KuwoAutoBridge.STATUS_BUFFERING,
                    KuwoAutoBridge.STATUS_PAUSE,
                    KuwoAutoBridge.STATUS_STOP
                )
            ) {
                return kuwo.isPlaying
            }
            if (controller != null && controllerStateUpdatedAtMs >= startedWallMs) {
                val st = controller.playbackState?.state
                if (st != null && st != PlaybackState.STATE_NONE) {
                    return isControllerPlaying(controller)
                }
            }
            return isSystemMusicActive(context)
        }

        private fun currentTrackSignature(controller: MediaController?): String {
            val md = controller?.metadata
            val mdTitle = firstNonBlank(
                md?.getString(MediaMetadata.METADATA_KEY_TITLE),
                md?.getString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE)
            )
            val kw = KuwoAutoBridge.currentState()
            val notif = pickBestNotificationMedia(controller?.packageName)
            return "$mdTitle|${kw.title}|${kw.receivedCount}|${notif?.title.orEmpty()}|${notif?.updatedAtMs ?: 0L}"
        }

        private fun scheduleSkipPassiveVerification(
            context: Context,
            channel: String,
            beforeSignature: String
        ) {
            cancelPendingVerify()
            val seq = ++commandAttemptSeq
            val firstRefresh = Runnable {
                if (seq != commandAttemptSeq) return@Runnable
                instance?.let { syncActiveNotifications(it) }
                refreshActiveSessionsInternal(context, scheduleRetryIfEmpty = false)
                val after = currentTrackSignature(pickBestController(context))
                if (after != beforeSignature) {
                    saveVerifiedKuwoChannel(context, channel)
                    lastCommandSummary = "切歌 -> $channel (曲目已变化)"
                }
            }
            val secondRefresh = Runnable {
                if (seq != commandAttemptSeq) return@Runnable
                instance?.let { syncActiveNotifications(it) }
                refreshActiveSessionsInternal(context, scheduleRetryIfEmpty = false)
                val after = currentTrackSignature(pickBestController(context))
                if (after != beforeSignature) {
                    saveVerifiedKuwoChannel(context, channel)
                    lastCommandSummary = "切歌 -> $channel (曲目已变化)"
                }
            }
            pendingVerifyRunnable = firstRefresh
            pendingSecondaryVerifyRunnable = secondRefresh
            mainHandler.postDelayed(firstRefresh, 380L)
            mainHandler.postDelayed(secondRefresh, 950L)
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

        private fun extractControllerTrackKey(metadata: MediaMetadata?): String {
            if (metadata == null) return ""
            val title = firstNonBlank(
                metadata.getString(MediaMetadata.METADATA_KEY_TITLE),
                metadata.getString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE)
            )
            val artist = firstNonBlank(
                metadata.getString(MediaMetadata.METADATA_KEY_ARTIST),
                metadata.getString(MediaMetadata.METADATA_KEY_ALBUM_ARTIST),
                metadata.getString(MediaMetadata.METADATA_KEY_DISPLAY_SUBTITLE)
            )
            if (title.isEmpty() && artist.isEmpty()) return ""
            return "$title|$artist"
        }

        private fun syncControllerFreshness(
            controller: MediaController?,
            fromStateCallback: Boolean = false,
            fromMetadataCallback: Boolean = false
        ) {
            if (controller == null) {
                controllerTokenSignature = null
                controllerLastPlaybackStateCode = PlaybackState.STATE_NONE
                controllerStateUpdatedAtMs = 0L
                controllerLastTrackKey = ""
                controllerMetadataUpdatedAtMs = 0L
                return
            }

            val nowMs = System.currentTimeMillis()
            val kuwo = KuwoAutoBridge.currentState()
            val isKuwo = controller.packageName in KUWO_PACKAGES
            val stateCode = controller.playbackState?.state ?: PlaybackState.STATE_NONE
            val trackKey = extractControllerTrackKey(controller.metadata)

            if (controllerTokenSignature != controller.sessionToken) {
                controllerTokenSignature = controller.sessionToken
                controllerLastPlaybackStateCode = stateCode
                controllerLastTrackKey = trackKey

                controllerStateUpdatedAtMs = if (stateCode == PlaybackState.STATE_NONE) {
                    0L
                } else if (isKuwo && kuwo.statusUpdatedAtMs > 0L &&
                    kuwo.isPlaying != (stateCode == PlaybackState.STATE_PLAYING || stateCode == PlaybackState.STATE_BUFFERING)
                ) {
                    (kuwo.statusUpdatedAtMs - 1L).coerceAtLeast(1L)
                } else {
                    nowMs
                }

                controllerMetadataUpdatedAtMs = if (trackKey.isEmpty()) {
                    0L
                } else if (isKuwo && kuwo.trackUpdatedAtMs > 0L &&
                    !kuwo.title.equals(
                        firstNonBlank(
                            controller.metadata?.getString(MediaMetadata.METADATA_KEY_TITLE),
                            controller.metadata?.getString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE)
                        ),
                        ignoreCase = true
                    )
                ) {
                    (kuwo.trackUpdatedAtMs - 1L).coerceAtLeast(1L)
                } else {
                    nowMs
                }
                return
            }

            if (stateCode != controllerLastPlaybackStateCode ||
                (fromStateCallback && stateCode != PlaybackState.STATE_NONE)
            ) {
                controllerLastPlaybackStateCode = stateCode
                if (stateCode != PlaybackState.STATE_NONE) {
                    controllerStateUpdatedAtMs = nowMs
                }
            }

            if (trackKey != controllerLastTrackKey ||
                (fromMetadataCallback && trackKey.isNotEmpty())
            ) {
                controllerLastTrackKey = trackKey
                if (trackKey.isNotEmpty()) {
                    controllerMetadataUpdatedAtMs = nowMs
                }
            }
        }

        private fun resolveIsPlaying(
            context: Context?,
            controller: MediaController?,
            isKuwo: Boolean,
            kuwo: KuwoAutoBridge.KuwoBroadcastState,
            hasTrackInfo: Boolean
        ): Boolean {
            val state = controller?.playbackState
            val hasCtrlState = state != null && state.state != PlaybackState.STATE_NONE
            val ctrlPlaying = state != null &&
                (state.state == PlaybackState.STATE_PLAYING || state.state == PlaybackState.STATE_BUFFERING)

            val hasKuwoStatus = isKuwo && kuwo.statusCode in intArrayOf(
                KuwoAutoBridge.STATUS_PLAYING,
                KuwoAutoBridge.STATUS_BUFFERING,
                KuwoAutoBridge.STATUS_PAUSE,
                KuwoAutoBridge.STATUS_STOP
            )

            val latestRealTs = maxOf(
                if (hasCtrlState) controllerStateUpdatedAtMs else 0L,
                if (hasKuwoStatus) kuwo.statusUpdatedAtMs else 0L
            )
            if (latestRealTs > inferredStateUpdatedAtMs) {
                inferredPlayingState = null
            }

            var bestTs = -1L
            var bestPlaying: Boolean? = null

            if (hasCtrlState) {
                bestTs = controllerStateUpdatedAtMs
                bestPlaying = ctrlPlaying
            }
            if (hasKuwoStatus && kuwo.statusUpdatedAtMs >= bestTs) {
                if (kuwo.statusUpdatedAtMs > bestTs || !hasCtrlState) {
                    bestTs = kuwo.statusUpdatedAtMs
                    bestPlaying = kuwo.isPlaying
                }
            }
            val inferred = inferredPlayingState
            if (inferred != null && inferredStateUpdatedAtMs >= bestTs) {
                bestTs = inferredStateUpdatedAtMs
                bestPlaying = inferred
            }

            if (bestPlaying != null) {
                return bestPlaying
            }
            return isSystemMusicActive(context) && hasTrackInfo
        }

        private fun isCurrentlyPlaying(context: Context, controller: MediaController?): Boolean {
            syncControllerFreshness(controller)
            val kuwo = KuwoAutoBridge.currentState()
            val isKuwo = controller?.packageName in KUWO_PACKAGES ||
                (controller == null && kuwo.hasActivePlayback)
            return resolveIsPlaying(context, controller, isKuwo, kuwo, hasTrackInfo = true)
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
            if (activeController?.sessionToken == next?.sessionToken) {
                syncControllerFreshness(activeController)
                return
            }
            detachController()
            activeController = next
            syncControllerFreshness(next)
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
            syncControllerFreshness(null)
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

        private data class TrackSourceCandidate(
            val sourceTag: String,
            val title: String,
            val artist: String,
            val album: String,
            val updatedAtMs: Long,
            val tiePriority: Int
        )

        private data class FusedTrackInfo(
            val title: String,
            val artist: String,
            val album: String,
            val primarySourceTag: String,
            val controllerTitle: String
        )

        private fun fuseTrackInfo(
            ctrlTitle: String,
            ctrlArtist: String,
            ctrlAlbum: String,
            ctrlUpdatedAtMs: Long,
            kuwo: KuwoAutoBridge.KuwoBroadcastState?,
            notif: CachedNotificationMedia?,
            isKuwo: Boolean
        ): FusedTrackInfo {
            val candidates = ArrayList<TrackSourceCandidate>(3)
            if (ctrlTitle.isNotEmpty() || ctrlArtist.isNotEmpty()) {
                candidates.add(
                    TrackSourceCandidate(
                        sourceTag = "controller",
                        title = ctrlTitle,
                        artist = ctrlArtist,
                        album = ctrlAlbum,
                        updatedAtMs = ctrlUpdatedAtMs,
                        tiePriority = if (isKuwo) 2 else 3
                    )
                )
            }
            if (kuwo != null && (kuwo.title.isNotEmpty() || kuwo.artist.isNotEmpty())) {
                candidates.add(
                    TrackSourceCandidate(
                        sourceTag = "kuwo",
                        title = kuwo.title,
                        artist = kuwo.artist,
                        album = kuwo.album,
                        updatedAtMs = kuwo.trackUpdatedAtMs,
                        tiePriority = 3
                    )
                )
            }
            if (notif != null && (notif.title.isNotEmpty() || notif.artist.isNotEmpty())) {
                candidates.add(
                    TrackSourceCandidate(
                        sourceTag = "notification",
                        title = notif.title,
                        artist = notif.artist,
                        album = notif.album,
                        updatedAtMs = notif.updatedAtMs,
                        tiePriority = 1
                    )
                )
            }

            if (candidates.isEmpty()) {
                return FusedTrackInfo(
                    title = "",
                    artist = "",
                    album = "",
                    primarySourceTag = "none",
                    controllerTitle = ctrlTitle
                )
            }

            val sorted = candidates.sortedWith(
                compareByDescending<TrackSourceCandidate> { it.updatedAtMs }
                    .thenByDescending { it.tiePriority }
            )
            val primary = sorted.first()
            var resolvedTitle = primary.title
            var resolvedArtist = primary.artist
            var resolvedAlbum = primary.album

            // 仅在同一首歌曲（title 一致或主源缺少 title）时用其他源补全空字段，防止旧歌艺术家/专辑串歌
            for (other in sorted.drop(1)) {
                val sameTrack = resolvedTitle.isEmpty() ||
                    other.title.isEmpty() ||
                    resolvedTitle.equals(other.title, ignoreCase = true)
                if (!sameTrack) continue
                if (resolvedTitle.isEmpty() && other.title.isNotEmpty()) resolvedTitle = other.title
                if (resolvedArtist.isEmpty() && other.artist.isNotEmpty()) resolvedArtist = other.artist
                if (resolvedAlbum.isEmpty() && other.album.isNotEmpty()) resolvedAlbum = other.album
            }

            return FusedTrackInfo(
                title = resolvedTitle,
                artist = resolvedArtist,
                album = resolvedAlbum,
                primarySourceTag = primary.sourceTag,
                controllerTitle = ctrlTitle
            )
        }

        private fun sanitizePlaybackPosition(
            rawPos: Long,
            lastUpdateElapsedMs: Long,
            playbackSpeed: Float,
            isPlaying: Boolean,
            durationMs: Long
        ): Long {
            if (rawPos < 0L || rawPos == PlaybackState.PLAYBACK_POSITION_UNKNOWN) {
                return 0L
            }
            val uptimeMs = SystemClock.elapsedRealtime()
            if (durationMs > 0L) {
                if (rawPos > durationMs + 5_000L) {
                    return 0L
                }
                val estimated = if (isPlaying && lastUpdateElapsedMs > 0L) {
                    val elapsed = (uptimeMs - lastUpdateElapsedMs).coerceIn(0L, 10L * 60_000L)
                    val speed = if (playbackSpeed in 0.25f..4.0f) playbackSpeed else 1.0f
                    rawPos + (elapsed * speed).toLong()
                } else {
                    rawPos
                }
                return estimated.coerceIn(0L, durationMs)
            }

            // 无总时长时拦截系统开机时长误传（elapsedRealtime）及超过 60 分钟的异常进度值
            if (uptimeMs > 60_000L && kotlin.math.abs(rawPos - uptimeMs) <= 120_000L) {
                return 0L
            }
            if (rawPos > MAX_UNKNOWN_DURATION_POS_MS) {
                return 0L
            }
            val estimated = if (isPlaying && lastUpdateElapsedMs > 0L) {
                val elapsed = (uptimeMs - lastUpdateElapsedMs).coerceIn(0L, 10L * 60_000L)
                val speed = if (playbackSpeed in 0.25f..4.0f) playbackSpeed else 1.0f
                rawPos + (elapsed * speed).toLong()
            } else {
                rawPos
            }
            return if (estimated in 0L..MAX_UNKNOWN_DURATION_POS_MS) estimated else 0L
        }

        private fun resolveProgress(
            controller: MediaController?,
            isPlaying: Boolean,
            fusedTrack: FusedTrackInfo,
            isKuwo: Boolean,
            kuwo: KuwoAutoBridge.KuwoBroadcastState
        ): Pair<Long, Long> {
            val ctrlMatchesPrimary = controller != null && (
                fusedTrack.controllerTitle.isEmpty() ||
                    fusedTrack.title.isEmpty() ||
                    fusedTrack.controllerTitle.equals(fusedTrack.title, ignoreCase = true)
                )

            val kuwoMatchesPrimary = isKuwo && (
                kuwo.title.isEmpty() ||
                    fusedTrack.title.isEmpty() ||
                    kuwo.title.equals(fusedTrack.title, ignoreCase = true)
                )

            val kuwoDuration = if (kuwoMatchesPrimary && kuwo.durationMs in 1L..MAX_VALID_DURATION_MS) {
                kuwo.durationMs
            } else {
                0L
            }

            if (ctrlMatchesPrimary && controller != null) {
                val rawMetaDuration = controller.metadata?.getLong(MediaMetadata.METADATA_KEY_DURATION) ?: 0L
                val metaDuration = if (rawMetaDuration in 1L..MAX_VALID_DURATION_MS) rawMetaDuration else 0L
                val durationMs = if (metaDuration > 0L) metaDuration else kuwoDuration

                val pbState = controller.playbackState
                val rawPos = pbState?.position ?: PlaybackState.PLAYBACK_POSITION_UNKNOWN
                val ctrlPos = sanitizePlaybackPosition(
                    rawPos = rawPos,
                    lastUpdateElapsedMs = pbState?.lastPositionUpdateTime ?: 0L,
                    playbackSpeed = pbState?.playbackSpeed ?: 1.0f,
                    isPlaying = isPlaying,
                    durationMs = durationMs
                )
                if (ctrlPos > 0L || (rawPos == 0L && pbState != null)) {
                    return durationMs to ctrlPos
                }
                if (kuwoMatchesPrimary && kuwo.positionMs > 0L) {
                    val kuwoPos = sanitizePlaybackPosition(
                        rawPos = kuwo.positionMs,
                        lastUpdateElapsedMs = 0L,
                        playbackSpeed = 1.0f,
                        isPlaying = false,
                        durationMs = durationMs
                    )
                    return durationMs to kuwoPos
                }
                return durationMs to 0L
            }

            if (kuwoMatchesPrimary) {
                val kuwoPos = sanitizePlaybackPosition(
                    rawPos = kuwo.positionMs,
                    lastUpdateElapsedMs = 0L,
                    playbackSpeed = 1.0f,
                    isPlaying = false,
                    durationMs = kuwoDuration
                )
                return kuwoDuration to kuwoPos
            }

            return 0L to 0L
        }

        private fun buildStateMap(context: Context?): Map<String, Any?> {
            val ctx = context ?: appContext ?: instance
            val permitted = ctx?.let { hasNotificationPermission(it) } ?: false
            val serviceConnected = instance != null
            val controller = activeController ?: pickBestController(ctx)
            syncControllerFreshness(controller)
            val kuwoBroadcast = KuwoAutoBridge.currentState()

            if (controller == null) {
                // 优先合并酷我车载广播状态（即便尚未建立 MediaSession 或未拿到通知元数据）
                if (kuwoBroadcast.hasActivePlayback) {
                    val kuwoPkg = ctx?.let {
                        KuwoAutoBridge.resolvePreferredKuwoPackage(it)
                    }.orEmpty().ifEmpty { KUWO_PACKAGES.first() }
                    val kuwoNotif = notificationMediaByPkg[kuwoPkg] ?: pickBestNotificationMedia(kuwoPkg)
                    val fusedTrack = fuseTrackInfo(
                        ctrlTitle = "",
                        ctrlArtist = "",
                        ctrlAlbum = "",
                        ctrlUpdatedAtMs = 0L,
                        kuwo = kuwoBroadcast,
                        notif = kuwoNotif,
                        isKuwo = true
                    )
                    val isPlaying = resolveIsPlaying(
                        context = ctx,
                        controller = null,
                        isKuwo = true,
                        kuwo = kuwoBroadcast,
                        hasTrackInfo = fusedTrack.title.isNotEmpty() || fusedTrack.artist.isNotEmpty()
                    )
                    val (durationMs, positionMs) = resolveProgress(
                        controller = null,
                        isPlaying = isPlaying,
                        fusedTrack = fusedTrack,
                        isKuwo = true,
                        kuwo = kuwoBroadcast
                    )
                    val appName = resolveAppName(ctx, kuwoPkg).let {
                        if (it == kuwoPkg) "酷我音乐" else it
                    }
                    val lyric = firstNonBlank(kuwoNotif?.lyricHint, latestLyricHint)
                    val artwork = resolveArtworkForState(
                        ctx = ctx,
                        pkg = kuwoPkg,
                        title = fusedTrack.title,
                        artist = fusedTrack.artist,
                        album = fusedTrack.album,
                        metadata = null,
                        notif = kuwoNotif,
                        isKuwo = true
                    )
                    return mapOf(
                        "hasPermission" to permitted,
                        "connected" to (serviceConnected || permitted || KuwoAutoBridge.isRegistered()),
                        "hasActiveMedia" to (fusedTrack.title.isNotEmpty() || fusedTrack.artist.isNotEmpty() || isPlaying),
                        "isKuwo" to true,
                        "packageName" to kuwoPkg,
                        "appName" to appName,
                        "title" to fusedTrack.title,
                        "artist" to fusedTrack.artist,
                        "album" to fusedTrack.album,
                        "lyricHint" to lyric,
                        "isPlaying" to isPlaying,
                        "durationMs" to durationMs,
                        "positionMs" to positionMs,
                        "artworkBase64" to artwork
                    )
                }

                val notif = pickBestNotificationMedia()
                if (notif != null && (notif.title.isNotEmpty() || notif.artist.isNotEmpty())) {
                    val pkg = notif.packageName
                    val isKuwo = pkg in KUWO_PACKAGES
                    val appName = resolveAppName(ctx, pkg)
                    val isPlaying = resolveIsPlaying(
                        context = ctx,
                        controller = null,
                        isKuwo = isKuwo,
                        kuwo = kuwoBroadcast,
                        hasTrackInfo = true
                    )
                    val art = resolveArtworkForState(
                        ctx = ctx,
                        pkg = pkg,
                        title = notif.title,
                        artist = notif.artist,
                        album = notif.album,
                        metadata = null,
                        notif = notif,
                        isKuwo = isKuwo
                    )
                    val lyric = firstNonBlank(notif.lyricHint, latestLyricHint)
                    return mapOf(
                        "hasPermission" to permitted,
                        "connected" to serviceConnected,
                        "hasActiveMedia" to true,
                        "isKuwo" to isKuwo,
                        "packageName" to pkg,
                        "appName" to appName,
                        "title" to notif.title,
                        "artist" to notif.artist,
                        "album" to notif.album,
                        "lyricHint" to lyric,
                        "isPlaying" to isPlaying,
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
            val ctrlTitle = firstNonBlank(
                metadata?.getString(MediaMetadata.METADATA_KEY_TITLE),
                metadata?.getString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE)
            )
            val ctrlArtist = firstNonBlank(
                metadata?.getString(MediaMetadata.METADATA_KEY_ARTIST),
                metadata?.getString(MediaMetadata.METADATA_KEY_ALBUM_ARTIST),
                metadata?.getString(MediaMetadata.METADATA_KEY_DISPLAY_SUBTITLE)
            )
            val ctrlAlbum = firstNonBlank(
                metadata?.getString(MediaMetadata.METADATA_KEY_ALBUM),
                metadata?.getString(MediaMetadata.METADATA_KEY_DISPLAY_DESCRIPTION)
            )

            val fusedTrack = fuseTrackInfo(
                ctrlTitle = ctrlTitle,
                ctrlArtist = ctrlArtist,
                ctrlAlbum = ctrlAlbum,
                ctrlUpdatedAtMs = controllerMetadataUpdatedAtMs,
                kuwo = kuwoFallback,
                notif = notifFallback,
                isKuwo = isKuwo
            )

            val isPlaying = resolveIsPlaying(
                context = ctx,
                controller = controller,
                isKuwo = isKuwo,
                kuwo = kuwoBroadcast,
                hasTrackInfo = fusedTrack.title.isNotEmpty() || fusedTrack.artist.isNotEmpty()
            )
            val (durationMs, positionMs) = resolveProgress(
                controller = controller,
                isPlaying = isPlaying,
                fusedTrack = fusedTrack,
                isKuwo = isKuwo,
                kuwo = kuwoBroadcast
            )

            val artworkMetadata = if (
                fusedTrack.controllerTitle.isEmpty() ||
                fusedTrack.title.isEmpty() ||
                fusedTrack.controllerTitle.equals(fusedTrack.title, ignoreCase = true)
            ) {
                metadata
            } else {
                null
            }
            val artworkNotif = if (
                notifFallback == null ||
                notifFallback.title.isEmpty() ||
                fusedTrack.title.isEmpty() ||
                notifFallback.title.equals(fusedTrack.title, ignoreCase = true)
            ) {
                notifFallback
            } else {
                null
            }

            val artwork = resolveArtworkForState(
                ctx = ctx,
                pkg = pkg,
                title = fusedTrack.title,
                artist = fusedTrack.artist,
                album = fusedTrack.album,
                metadata = artworkMetadata,
                notif = artworkNotif,
                isKuwo = isKuwo
            )

            val lyric = firstNonBlank(artworkNotif?.lyricHint, notifFallback?.lyricHint, latestLyricHint)
            return mapOf(
                "hasPermission" to permitted,
                "connected" to (serviceConnected || permitted),
                "hasActiveMedia" to (fusedTrack.title.isNotEmpty() || fusedTrack.artist.isNotEmpty() || isPlaying),
                "isKuwo" to isKuwo,
                "packageName" to pkg,
                "appName" to appName,
                "title" to fusedTrack.title,
                "artist" to fusedTrack.artist,
                "album" to fusedTrack.album,
                "lyricHint" to lyric,
                "isPlaying" to isPlaying,
                "durationMs" to durationMs,
                "positionMs" to positionMs,
                "artworkBase64" to artwork
            )
        }

        private fun resolveArtworkForState(
            ctx: Context?,
            pkg: String,
            title: String,
            artist: String,
            album: String,
            metadata: MediaMetadata?,
            notif: CachedNotificationMedia?,
            isKuwo: Boolean
        ): String? {
            val artworkSource = ctx?.let { getArtworkSource(it) } ?: ARTWORK_SOURCE_AUTO
            val customKeys = ctx?.let { getCustomArtworkExtraKeys(it) } ?: emptyList()

            if (artworkSource == ARTWORK_SOURCE_DEFAULT_ONLY) {
                lastArtworkSignature = "default_only|$pkg|$title|$artist|$album"
                pendingArtworkUriSignature = ""
                cachedArtworkBase64 = null
                lastArtworkOrigin = "default_only"
                return null
            }

            val customMetadataBmp = if (metadata != null) {
                customKeys.firstNotNullOfOrNull { key ->
                    try {
                        metadata.getBitmap(key)
                    } catch (_: Throwable) {
                        null
                    }
                }
            } else {
                null
            }
            val rawBmp = metadata?.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART)
                ?: metadata?.getBitmap(MediaMetadata.METADATA_KEY_ART)
                ?: metadata?.getBitmap(MediaMetadata.METADATA_KEY_DISPLAY_ICON)
                ?: customMetadataBmp

            val customMetadataUri = if (metadata != null) {
                customKeys.firstNotNullOfOrNull { key ->
                    try {
                        metadata.getString(key)?.trim()?.takeIf { it.isNotEmpty() }
                    } catch (_: Throwable) {
                        null
                    }
                }
            } else {
                null
            }
            val artUri = firstNonBlank(
                metadata?.getString(MediaMetadata.METADATA_KEY_ALBUM_ART_URI),
                metadata?.getString(MediaMetadata.METADATA_KEY_ART_URI),
                metadata?.getString(MediaMetadata.METADATA_KEY_DISPLAY_ICON_URI),
                customMetadataUri
            )

            val kuwoCandidate = if (isKuwo) {
                KuwoAutoBridge.findArtworkCandidate(customKeys)
            } else {
                null
            }

            val iconArt = notif?.iconArtworkBase64
            val remoteViewsArt = notif?.remoteViewsArtworkBase64
            val notifArtSig = "${iconArt?.hashCode() ?: 0}:${remoteViewsArt?.hashCode() ?: 0}"

            val signature = buildString {
                append(artworkSource)
                append('|').append(customKeys.joinToString(","))
                append('|').append(pkg)
                append('|').append(title)
                append('|').append(artist)
                append('|').append(album)
                append('|').append(artUri)
                append('|').append(kuwoCandidate?.matchedKey.orEmpty())
                append('|').append(kuwoCandidate?.uriString.orEmpty())
                append('|').append(kuwoCandidate?.bitmapBase64?.hashCode() ?: 0)
                append('|').append(notifArtSig)
            }

            if (signature != lastArtworkSignature || cachedArtworkBase64 == null) {
                if (signature != lastArtworkSignature) {
                    lastArtworkSignature = signature
                    pendingArtworkUriSignature = ""
                    cachedArtworkBase64 = null
                    lastArtworkOrigin = ""
                }

                val syncPair: Pair<String, String>? = when (artworkSource) {
                    ARTWORK_SOURCE_MEDIA_SESSION -> {
                        rawBmp?.let { encodeCompressedArtwork(it) }?.let {
                            it to "media_session_bitmap"
                        }
                    }
                    ARTWORK_SOURCE_NOTIFICATION_ICON -> {
                        iconArt?.let { it to "notification_icon" }
                    }
                    ARTWORK_SOURCE_NOTIFICATION_REMOTE_VIEWS -> {
                        remoteViewsArt?.let { it to "notification_remote_views" }
                    }
                    ARTWORK_SOURCE_KUWO_BROADCAST_EXTRA -> {
                        kuwoCandidate?.bitmapBase64?.let {
                            it to "kuwo_broadcast_extra:${kuwoCandidate.matchedKey}"
                        }
                    }
                    else -> {
                        when {
                            rawBmp != null -> encodeCompressedArtwork(rawBmp)?.let {
                                it to "media_session_bitmap"
                            }
                            iconArt != null -> iconArt to "notification_icon"
                            remoteViewsArt != null -> remoteViewsArt to "notification_remote_views"
                            kuwoCandidate?.bitmapBase64 != null -> {
                                kuwoCandidate.bitmapBase64 to "kuwo_broadcast_extra:${kuwoCandidate.matchedKey}"
                            }
                            else -> null
                        }
                    }
                }

                if (syncPair != null) {
                    cachedArtworkBase64 = syncPair.first
                    lastArtworkOrigin = syncPair.second
                } else if (ctx != null && pendingArtworkUriSignature != signature) {
                    val asyncTarget: Pair<String, String>? = when (artworkSource) {
                        ARTWORK_SOURCE_MEDIA_SESSION -> {
                            if (artUri.isNotEmpty()) artUri to "media_session_uri" else null
                        }
                        ARTWORK_SOURCE_KUWO_BROADCAST_EXTRA -> {
                            kuwoCandidate?.uriString?.takeIf { it.isNotEmpty() }?.let {
                                it to "kuwo_broadcast_extra:${kuwoCandidate.matchedKey}"
                            }
                        }
                        ARTWORK_SOURCE_AUTO -> {
                            when {
                                artUri.isNotEmpty() -> artUri to "media_session_uri"
                                !kuwoCandidate?.uriString.isNullOrEmpty() -> {
                                    kuwoCandidate!!.uriString!! to "kuwo_broadcast_extra:${kuwoCandidate.matchedKey}"
                                }
                                else -> null
                            }
                        }
                        else -> null
                    }
                    if (asyncTarget != null) {
                        loadArtworkFromUriAsync(ctx, asyncTarget.first, signature, asyncTarget.second)
                    }
                }
            }

            return cachedArtworkBase64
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
                val hasBitmap = md?.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART) != null ||
                    md?.getBitmap(MediaMetadata.METADATA_KEY_ART) != null ||
                    md?.getBitmap(MediaMetadata.METADATA_KEY_DISPLAY_ICON) != null
                val artUri = firstNonBlank(
                    md?.getString(MediaMetadata.METADATA_KEY_ALBUM_ART_URI),
                    md?.getString(MediaMetadata.METADATA_KEY_ART_URI),
                    md?.getString(MediaMetadata.METADATA_KEY_DISPLAY_ICON_URI)
                )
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
                    "durationMs" to (md?.getLong(MediaMetadata.METADATA_KEY_DURATION) ?: 0L),
                    "hasBitmap" to hasBitmap,
                    "artUri" to artUri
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
                    "hasArtwork" to item.hasAnyArtwork,
                    "hasIconArtwork" to (item.iconArtworkBase64 != null),
                    "hasRemoteViewsArtwork" to (item.remoteViewsArtworkBase64 != null),
                    "hasLargeIcon" to item.hasLargeIcon,
                    "hasContentView" to item.hasContentView,
                    "hasBigContentView" to item.hasBigContentView,
                    "extraKeys" to item.extraKeys,
                    "updatedAtMs" to item.updatedAtMs
                )
            }

            val snapshot = buildStateMap(appCtx)
            return mapOf(
                "hasPermission" to hasNotificationPermission(appCtx),
                "serviceConnected" to (instance != null),
                "isSystemMusicActive" to isSystemMusicActive(appCtx),
                "preferredChannel" to getPreferredChannel(appCtx),
                "verifiedChannel" to getVerifiedKuwoChannel(appCtx),
                "lastCommandSummary" to lastCommandSummary,
                "artworkSource" to getArtworkSource(appCtx),
                "customArtworkExtraKeys" to getCustomArtworkExtraKeys(appCtx),
                "lastArtworkOrigin" to lastArtworkOrigin,
                "activeSessions" to sessionList,
                "notifications" to notifList,
                "kuwoBroadcast" to KuwoAutoBridge.diagnosticsMap(appCtx),
                "currentSnapshot" to snapshot.filterKeys { it != "artworkBase64" }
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
            signature: String,
            origin: String
        ) {
            pendingArtworkUriSignature = signature
            val appCtx = context.applicationContext
            artworkExecutor.execute {
                val encoded = decodeArtworkUriToBase64(appCtx, uriString)
                mainHandler.post {
                    if (lastArtworkSignature == signature && encoded != null) {
                        cachedArtworkBase64 = encoded
                        lastArtworkOrigin = origin
                        emitCurrentState(appCtx)
                    }
                }
            }
        }

        private fun decodeArtworkUriToBase64(context: Context, uriString: String): String? {
            return try {
                val trimmed = uriString.trim()
                if (trimmed.isEmpty()) return null
                val lower = trimmed.lowercase()
                if (lower.startsWith("data:image/")) {
                    val idx = trimmed.indexOf("base64,")
                    if (idx >= 0) {
                        val b64 = trimmed.substring(idx + 7)
                        val bytes = Base64.decode(b64, Base64.DEFAULT)
                        return decodeDownsampledBytes(bytes)
                    }
                }
                if (lower.startsWith("http://") || lower.startsWith("https://")) {
                    fetchHttpArtworkBytes(trimmed)?.let { return decodeDownsampledBytes(it) }
                    if (lower.startsWith("http://")) {
                        val httpsUrl = "https://" + trimmed.substring(7)
                        fetchHttpArtworkBytes(httpsUrl)?.let { return decodeDownsampledBytes(it) }
                    }
                    return null
                }
                if (lower.startsWith("file://") || trimmed.startsWith("/")) {
                    val path = if (lower.startsWith("file://")) {
                        Uri.parse(trimmed).path ?: trimmed.removePrefix("file://")
                    } else {
                        trimmed
                    }
                    val file = File(path)
                    if (file.exists() && file.canRead()) {
                        val bytes = file.inputStream().use { it.readBytes() }
                        return decodeDownsampledBytes(bytes)
                    }
                }
                val uri = Uri.parse(trimmed)
                val bytes = context.contentResolver.openInputStream(uri)?.use {
                    it.readBytes()
                } ?: return null
                decodeDownsampledBytes(bytes)
            } catch (_: Throwable) {
                null
            }
        }

        private fun fetchHttpArtworkBytes(urlString: String): ByteArray? {
            return try {
                val conn = (URL(urlString).openConnection() as? HttpURLConnection)?.apply {
                    connectTimeout = 4000
                    readTimeout = 4000
                    instanceFollowRedirects = true
                } ?: return null
                try {
                    if (conn.responseCode !in 200..299) return null
                    conn.inputStream.use { it.readBytes() }
                } finally {
                    conn.disconnect()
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
            val matchesActive = pkg == activeController?.packageName ||
                getActiveControllers(context).any { it.packageName == pkg }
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

            val hasLargeIcon = notification.getLargeIcon() != null
            @Suppress("DEPRECATION")
            val hasContentView = notification.contentView != null
            @Suppress("DEPRECATION")
            val hasBigContentView = notification.bigContentView != null
            val extraKeys = extras.keySet()?.toList()?.sorted() ?: emptyList()

            val existing = notificationMediaByPkg[pkg]
            if (!isMediaStyle && title.isEmpty()) {
                val iconArt = extractNotificationIconArtwork(context, notification, extras)
                val remoteArt = extractRemoteViewsArtwork(context, pkg, notification)
                if (existing != null) {
                    val changed = lyricCandidate.isNotEmpty() ||
                        iconArt != null ||
                        remoteArt != null ||
                        hasContentView != existing.hasContentView ||
                        hasBigContentView != existing.hasBigContentView
                    notificationMediaByPkg[pkg] = existing.copy(
                        key = sbn.key,
                        lyricHint = lyricCandidate.ifEmpty { existing.lyricHint },
                        sessionToken = sessionToken ?: existing.sessionToken,
                        iconArtworkBase64 = iconArt ?: existing.iconArtworkBase64,
                        remoteViewsArtworkBase64 = remoteArt ?: existing.remoteViewsArtworkBase64,
                        hasLargeIcon = hasLargeIcon || existing.hasLargeIcon,
                        hasContentView = hasContentView || existing.hasContentView,
                        hasBigContentView = hasBigContentView || existing.hasBigContentView,
                        extraKeys = if (extraKeys.isNotEmpty()) extraKeys else existing.extraKeys,
                        updatedAtMs = existing.updatedAtMs
                    )
                    return changed
                }
                if (iconArt != null || remoteArt != null || hasLargeIcon || hasContentView || hasBigContentView) {
                    val initialTs = if (sbn.postTime > 0L) sbn.postTime else System.currentTimeMillis()
                    notificationMediaByPkg[pkg] = CachedNotificationMedia(
                        key = sbn.key,
                        packageName = pkg,
                        title = "",
                        artist = "",
                        album = "",
                        lyricHint = lyricCandidate,
                        isMediaStyle = false,
                        sessionToken = sessionToken,
                        iconArtworkBase64 = iconArt,
                        remoteViewsArtworkBase64 = remoteArt,
                        hasLargeIcon = hasLargeIcon,
                        hasContentView = hasContentView,
                        hasBigContentView = hasBigContentView,
                        extraKeys = extraKeys,
                        updatedAtMs = initialTs
                    )
                    return true
                }
                return false
            }

            val resolvedTitle = title.ifEmpty { existing?.title ?: "" }
            val resolvedArtist = text.ifEmpty { existing?.artist ?: "" }
            val resolvedAlbum = if (subText.isNotEmpty() && subText != resolvedTitle && subText != resolvedArtist) {
                subText
            } else {
                existing?.album ?: ""
            }

            val sameTrackAsExisting = existing != null &&
                existing.title == resolvedTitle &&
                existing.artist == resolvedArtist

            val freshIconArt = extractNotificationIconArtwork(context, notification, extras)
            val freshRemoteArt = extractRemoteViewsArtwork(context, pkg, notification)

            val iconArtworkBase64 = freshIconArt ?: if (sameTrackAsExisting) existing?.iconArtworkBase64 else null
            val remoteViewsArtworkBase64 = freshRemoteArt ?: if (sameTrackAsExisting) existing?.remoteViewsArtworkBase64 else null
            val resolvedUpdatedAtMs = when {
                existing == null -> if (sbn.postTime > 0L) sbn.postTime else System.currentTimeMillis()
                !sameTrackAsExisting || resolvedAlbum != existing.album -> System.currentTimeMillis()
                else -> existing.updatedAtMs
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
                iconArtworkBase64 = iconArtworkBase64,
                remoteViewsArtworkBase64 = remoteViewsArtworkBase64,
                hasLargeIcon = hasLargeIcon,
                hasContentView = hasContentView,
                hasBigContentView = hasBigContentView,
                extraKeys = extraKeys,
                updatedAtMs = resolvedUpdatedAtMs
            )
            return true
        }

        private fun extractCharSeq(extras: Bundle, key: String): String =
            extras.getCharSequence(key)?.toString()?.trim().orEmpty()

        private fun extractNotificationIconArtwork(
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
            for (customKey in getCustomArtworkExtraKeys(context)) {
                getParcelableCompat(extras, customKey, Bitmap::class.java)?.let { bmp ->
                    encodeCompressedArtwork(bmp)?.let { return it }
                }
                getParcelableCompat(extras, customKey, Icon::class.java)?.let { icon ->
                    iconToCompressedBase64(context, icon)?.let { return it }
                }
            }
            return null
        }

        private fun extractRemoteViewsArtwork(
            context: Context,
            pkg: String,
            notification: Notification
        ): String? {
            @Suppress("DEPRECATION")
            val candidateViews = listOfNotNull(
                notification.bigContentView,
                notification.contentView,
                notification.headsUpContentView
            )
            if (candidateViews.isEmpty()) return null

            val remotePkgContext = try {
                context.createPackageContext(pkg, Context.CONTEXT_IGNORE_SECURITY)
            } catch (_: Throwable) {
                null
            }

            for (rv in candidateViews) {
                extractBitmapFromRemoteViewsApply(context, remotePkgContext, rv)?.let { return it }
                extractBitmapFromRemoteViewsReflection(rv)?.let { return it }
            }
            return null
        }

        private fun extractBitmapFromRemoteViewsApply(
            context: Context,
            remotePkgContext: Context?,
            rv: RemoteViews
        ): String? {
            return try {
                val container = FrameLayout(context)
                val root = rv.apply(context, container)
                var bestScore = -1.0
                var bestBase64: String? = null

                fun inspectView(view: View) {
                    if (view is ImageView) {
                        val drawable = view.drawable
                        if (drawable != null) {
                            val bmpDrawable = drawable as? BitmapDrawable
                            val bmp = bmpDrawable?.bitmap
                            val w = bmp?.width ?: drawable.intrinsicWidth
                            val h = bmp?.height ?: drawable.intrinsicHeight
                            if (w >= 40 && h >= 40) {
                                val aspect = maxOf(w, h).toFloat() / minOf(w, h).toFloat()
                                if (aspect <= 2.5f) {
                                    val entryName = resolveViewEntryName(context, remotePkgContext, view.id)
                                    val isControlLike = entryName.contains("play") ||
                                        entryName.contains("pause") ||
                                        entryName.contains("next") ||
                                        entryName.contains("prev") ||
                                        entryName.contains("close") ||
                                        entryName.contains("exit") ||
                                        entryName.contains("btn") ||
                                        entryName.contains("like") ||
                                        entryName.contains("fav") ||
                                        entryName.contains("lrc") ||
                                        entryName.contains("lyric") ||
                                        entryName.contains("badge")
                                    val isCoverLike = entryName.contains("cover") ||
                                        entryName.contains("album") ||
                                        entryName.contains("art") ||
                                        entryName.contains("pic") ||
                                        entryName.contains("thumb")

                                    var score = (w * h).toDouble()
                                    if (bmp != null) score *= 2.0
                                    if (isCoverLike) score *= 3.0
                                    if (isControlLike) score *= 0.05
                                    if (view.hasOnClickListeners() && !isCoverLike) score *= 0.5
                                    if (aspect <= 1.25f) score *= 1.3

                                    if (score > bestScore) {
                                        val encoded = if (bmp != null) {
                                            encodeCompressedArtwork(bmp)
                                        } else {
                                            drawableToCompressedBase64(drawable)
                                        }
                                        if (encoded != null) {
                                            bestScore = score
                                            bestBase64 = encoded
                                        }
                                    }
                                }
                            }
                        }
                    }
                    if (view is ViewGroup) {
                        for (i in 0 until view.childCount) {
                            inspectView(view.getChildAt(i))
                        }
                    }
                }

                inspectView(root)
                bestBase64
            } catch (_: Throwable) {
                null
            }
        }

        private fun resolveViewEntryName(
            context: Context,
            remotePkgContext: Context?,
            viewId: Int
        ): String {
            if (viewId == View.NO_ID || viewId == 0) return ""
            val candidates = listOfNotNull(remotePkgContext?.resources, context.resources)
            for (res in candidates) {
                try {
                    return res.getResourceEntryName(viewId).lowercase()
                } catch (_: Throwable) {
                }
            }
            return ""
        }

        private fun extractBitmapFromRemoteViewsReflection(rv: RemoteViews): String? {
            return try {
                val actionsField = RemoteViews::class.java.getDeclaredField("mActions").apply {
                    isAccessible = true
                }
                val actions = actionsField.get(rv) as? List<*> ?: return null
                var bestBmp: Bitmap? = null
                var bestArea = 0
                for (action in actions) {
                    if (action == null) continue
                    val cls = action.javaClass
                    var bmp: Bitmap? = null
                    for (field in cls.declaredFields) {
                        if (Bitmap::class.java.isAssignableFrom(field.type)) {
                            field.isAccessible = true
                            bmp = field.get(action) as? Bitmap
                            if (bmp != null) break
                        }
                    }
                    if (bmp != null && !bmp.isRecycled && bmp.width >= 40 && bmp.height >= 40) {
                        val area = bmp.width * bmp.height
                        if (area > bestArea) {
                            bestArea = area
                            bestBmp = bmp
                        }
                    }
                }
                bestBmp?.let { encodeCompressedArtwork(it) }
            } catch (_: Throwable) {
                null
            }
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
