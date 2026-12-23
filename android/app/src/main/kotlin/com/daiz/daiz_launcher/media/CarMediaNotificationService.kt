package com.daiz.daiz_launcher.media

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.media.MediaMetadata
import android.media.session.MediaController
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.util.Base64
import java.io.ByteArrayOutputStream

/**
 * 通过 NotificationListenerService + MediaSessionManager 获取后台酷我音乐（及其他媒体应用）播放状态与元数据。
 */
class CarMediaNotificationService : NotificationListenerService() {

    companion object {
        val KUWO_PACKAGES = listOf(
            "cn.kuwo.kwmusiccas",
            "cn.kuwo.player",
            "cn.kuwo.kwmusiccar",
            "cn.kuwo.music"
        )

        @Volatile
        private var instance: CarMediaNotificationService? = null

        private val mainHandler = Handler(Looper.getMainLooper())
        private var onStateChangedListener: ((Map<String, Any?>) -> Unit)? = null

        fun setStateListener(listener: ((Map<String, Any?>) -> Unit)?) {
            onStateChangedListener = listener
            listener?.let { it(currentSnapshot(null)) }
        }

        fun hasNotificationPermission(context: Context): Boolean {
            val enabled = Settings.Secure.getString(
                context.contentResolver,
                "enabled_notification_listeners"
            ) ?: return false
            val component = ComponentName(context, CarMediaNotificationService::class.java)
            return enabled.contains(component.flattenToString()) ||
                enabled.contains(component.flattenToShortString())
        }

        fun openNotificationPermissionSettings(context: Context) {
            val intent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
        }

        fun currentSnapshot(context: Context?): Map<String, Any?> {
            val svc = instance
            if (svc != null) {
                return svc.buildStateMap()
            }
            val permitted = context?.let { hasNotificationPermission(it) } ?: false
            return mapOf(
                "hasPermission" to permitted,
                "connected" to false,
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

        fun sendCommand(context: Context, command: String, value: Long? = null): Boolean {
            val controller = instance?.pickBestController() ?: return false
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
                "seekTo" -> {
                    if (value != null) {
                        controls.seekTo(value)
                        true
                    } else {
                        false
                    }
                }
                else -> false
            }
        }

        fun openKuwoOrActivePlayer(context: Context): Boolean {
            val activePkg = instance?.pickBestController()?.packageName
            val pm = context.packageManager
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
                    context.startActivity(launch)
                    return true
                }
            }
            return false
        }
    }

    private var sessionManager: MediaSessionManager? = null
    private var activeController: MediaController? = null
    private var lastArtworkSignature: String = ""
    private var cachedArtworkBase64: String? = null
    private var latestLyricHint: String = ""

    private val sessionsListener =
        MediaSessionManager.OnActiveSessionsChangedListener { controllers ->
            attachController(selectPreferredController(controllers ?: emptyList()))
            emitCurrentState()
        }

    private val controllerCallback = object : MediaController.Callback() {
        override fun onPlaybackStateChanged(state: PlaybackState?) {
            emitCurrentState()
        }

        override fun onMetadataChanged(metadata: MediaMetadata?) {
            emitCurrentState()
        }

        override fun onSessionDestroyed() {
            refreshActiveSessions()
        }
    }

    override fun onListenerConnected() {
        super.onListenerConnected()
        instance = this
        sessionManager = getSystemService(Context.MEDIA_SESSION_SERVICE) as? MediaSessionManager
        val component = ComponentName(this, CarMediaNotificationService::class.java)
        try {
            sessionManager?.addOnActiveSessionsChangedListener(sessionsListener, component)
        } catch (_: SecurityException) {
        }
        refreshActiveSessions()
    }

    override fun onListenerDisconnected() {
        super.onListenerDisconnected()
        detachController()
        try {
            sessionManager?.removeOnActiveSessionsChangedListener(sessionsListener)
        } catch (_: Throwable) {
        }
        if (instance === this) instance = null
        emitCurrentState()
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        if (sbn.packageName in KUWO_PACKAGES || sbn.packageName == activeController?.packageName) {
            val extras = sbn.notification?.extras ?: return
            val ticker = sbn.notification?.tickerText?.toString()?.trim().orEmpty()
            val subText = extras.getCharSequence("android.subText")?.toString()?.trim().orEmpty()
            val candidate = when {
                ticker.isNotEmpty() -> ticker
                subText.isNotEmpty() -> subText
                else -> ""
            }
            if (candidate.isNotEmpty() && candidate != latestLyricHint) {
                latestLyricHint = candidate
                emitCurrentState()
            }
        }
    }

    private fun refreshActiveSessions() {
        val component = ComponentName(this, CarMediaNotificationService::class.java)
        val controllers = try {
            sessionManager?.getActiveSessions(component) ?: emptyList()
        } catch (_: SecurityException) {
            emptyList()
        }
        attachController(selectPreferredController(controllers))
        emitCurrentState()
    }

    fun pickBestController(): MediaController? {
        val component = ComponentName(this, CarMediaNotificationService::class.java)
        val controllers = try {
            sessionManager?.getActiveSessions(component) ?: emptyList()
        } catch (_: SecurityException) {
            emptyList()
        }
        return selectPreferredController(controllers) ?: activeController
    }

    private fun selectPreferredController(controllers: List<MediaController>): MediaController? {
        if (controllers.isEmpty()) return null
        // 1. 优先匹配正在播放的酷我音乐
        val playingKuwo = controllers.firstOrNull {
            it.packageName in KUWO_PACKAGES && it.playbackState?.state == PlaybackState.STATE_PLAYING
        }
        if (playingKuwo != null) return playingKuwo

        // 2. 其次匹配已开启会话的酷我音乐
        val anyKuwo = controllers.firstOrNull { it.packageName in KUWO_PACKAGES }
        if (anyKuwo != null) return anyKuwo

        // 3. 回退到任意正在播放的媒体应用
        return controllers.firstOrNull {
            it.playbackState?.state == PlaybackState.STATE_PLAYING
        } ?: controllers.firstOrNull()
    }

    private fun attachController(next: MediaController?) {
        if (activeController?.sessionToken == next?.sessionToken) return
        detachController()
        activeController = next
        next?.registerCallback(controllerCallback, mainHandler)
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

    private fun emitCurrentState() {
        val snapshot = buildStateMap()
        mainHandler.post {
            onStateChangedListener?.invoke(snapshot)
        }
    }

    private fun buildStateMap(): Map<String, Any?> {
        val permitted = hasNotificationPermission(this)
        val controller = activeController ?: pickBestController()
        if (controller == null) {
            return mapOf(
                "hasPermission" to permitted,
                "connected" to true,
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
        val appName = try {
            val ai = packageManager.getApplicationInfo(pkg, 0)
            packageManager.getApplicationLabel(ai).toString()
        } catch (_: Throwable) {
            pkg
        }

        val metadata = controller.metadata
        val state = controller.playbackState
        val title = metadata?.getString(MediaMetadata.METADATA_KEY_TITLE)
            ?: metadata?.getString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE)
            ?: ""
        val artist = metadata?.getString(MediaMetadata.METADATA_KEY_ARTIST)
            ?: metadata?.getString(MediaMetadata.METADATA_KEY_ALBUM_ARTIST)
            ?: ""
        val album = metadata?.getString(MediaMetadata.METADATA_KEY_ALBUM) ?: ""
        val durationMs = metadata?.getLong(MediaMetadata.METADATA_KEY_DURATION) ?: 0L
        val positionMs = state?.position?.coerceAtLeast(0L) ?: 0L
        val isPlaying = state?.state == PlaybackState.STATE_PLAYING ||
            state?.state == PlaybackState.STATE_BUFFERING

        val signature = "$pkg|$title|$artist|$album"
        if (signature != lastArtworkSignature) {
            lastArtworkSignature = signature
            val rawBmp = metadata?.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART)
                ?: metadata?.getBitmap(MediaMetadata.METADATA_KEY_ART)
            cachedArtworkBase64 = rawBmp?.let { encodeCompressedArtwork(it) }
        }

        return mapOf(
            "hasPermission" to permitted,
            "connected" to true,
            "hasActiveMedia" to (title.isNotEmpty() || artist.isNotEmpty() || isPlaying),
            "isKuwo" to (pkg in KUWO_PACKAGES),
            "packageName" to pkg,
            "appName" to appName,
            "title" to title,
            "artist" to artist,
            "album" to album,
            "lyricHint" to latestLyricHint,
            "isPlaying" to isPlaying,
            "durationMs" to durationMs,
            "positionMs" to positionMs,
            "artworkBase64" to cachedArtworkBase64
        )
    }

    private fun encodeCompressedArtwork(source: Bitmap): String? {
        return try {
            val maxDim = 240
            val w = source.width
            val h = source.height
            val scale = minOf(maxDim.toFloat() / w, maxDim.toFloat() / h, 1f)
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
}
