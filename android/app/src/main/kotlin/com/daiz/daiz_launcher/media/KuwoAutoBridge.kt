package com.daiz.daiz_launcher.media

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageInfo
import android.os.Build
import android.os.Handler
import android.os.Looper

/**
 * 酷我音乐车机版车载广播协议桥接（参照 cn.kuwo.autosdk.api.KWAPI v1.8.4 协议）。
 *
 * 1. 接收 `cn.kuwo.kwmusicauto.action.PLAYER_STATUS` 获取播放状态（PLAYERSTATUS 0..4）及
 *    `play_music_name`、`play_music_artist`、`play_music_album`，并在 `EXIT` 时清理缓存。
 * 2. 定向向已安装的酷我包名发送 `cn.kuwo.kwmusicauto.action.MEDIA_BUTTON` 广播执行播控。
 */
object KuwoAutoBridge {

    const val ACTION_PLAYER_STATUS = "cn.kuwo.kwmusicauto.action.PLAYER_STATUS"
    const val ACTION_MEDIA_BUTTON = "cn.kuwo.kwmusicauto.action.MEDIA_BUTTON"
    const val ACTION_EXIT = "cn.kuwo.kwmusicauto.action.EXIT"
    const val ACTION_PLAY_END = "cn.kuwo.kwmusicauto.action.PLAY_END"

    const val EXTRA_PLAYER_STATUS = "PLAYERSTATUS"
    const val EXTRA_MUSIC_NAME = "play_music_name"
    const val EXTRA_MUSIC_ARTIST = "play_music_artist"
    const val EXTRA_MUSIC_ALBUM = "play_music_album"
    const val EXTRA_END_TYPE = "ENDTYPE"

    const val EXTRA_COMMAND = "EXTRA"
    const val EXTRA_KUWO_KEY = "kuwo_key"
    const val DEFAULT_KUWO_KEY = "auto"

    const val STATUS_NONE = -1
    const val STATUS_INIT = 0
    const val STATUS_PLAYING = 1
    const val STATUS_BUFFERING = 2
    const val STATUS_PAUSE = 3
    const val STATUS_STOP = 4

    const val CMD_PLAY = "MEDIA_PLAY"
    const val CMD_PAUSE = "MEDIA_PAUSE"
    const val CMD_NEXT = "MEDIA_NEXT"
    const val CMD_PRE = "MEDIA_PRE"

    val BUILTIN_ARTWORK_EXTRA_KEYS = listOf(
        "play_music_pic",
        "music_pic",
        "album_pic",
        "pic",
        "pic_url",
        "cover",
        "cover_url",
        "img",
        "image",
        "artwork",
        "album_art",
        "play_music_cover",
        "play_music_img"
    )

    private val DURATION_EXTRA_KEYS = listOf(
        "play_music_duration",
        "music_duration",
        "play_duration",
        "total_duration",
        "duration",
        "duration_ms",
        "durationMs"
    )

    private val POSITION_EXTRA_KEYS = listOf(
        "play_music_position",
        "music_position",
        "play_position",
        "current_position",
        "position",
        "position_ms",
        "positionMs"
    )

    data class ArtworkBroadcastCandidate(
        val matchedKey: String,
        val uriString: String? = null,
        val bitmapBase64: String? = null
    )

    data class KuwoBroadcastState(
        val statusCode: Int = STATUS_NONE,
        val title: String = "",
        val artist: String = "",
        val album: String = "",
        val durationMs: Long = 0L,
        val positionMs: Long = 0L,
        val lastAction: String = "",
        val receivedCount: Int = 0,
        val updatedAtMs: Long = 0L,
        val statusUpdatedAtMs: Long = 0L,
        val trackUpdatedAtMs: Long = 0L,
        val lastSentCommand: String = "",
        val lastSentTargets: String = "",
        val lastSentAtMs: Long = 0L,
        val extraKeys: List<String> = emptyList(),
        val extraPreviews: Map<String, String> = emptyMap(),
        val extraStringValues: Map<String, String> = emptyMap(),
        val extraBitmapBase64: Map<String, String> = emptyMap()
    ) {
        val statusName: String
            get() = when (statusCode) {
                STATUS_INIT -> "INIT(0)"
                STATUS_PLAYING -> "PLAYING(1)"
                STATUS_BUFFERING -> "BUFFERING(2)"
                STATUS_PAUSE -> "PAUSE(3)"
                STATUS_STOP -> "STOP(4)"
                else -> "NONE"
            }

        val isPlaying: Boolean
            get() = statusCode == STATUS_PLAYING || statusCode == STATUS_BUFFERING

        val hasTrackInfo: Boolean
            get() = title.isNotEmpty() || artist.isNotEmpty() || album.isNotEmpty()

        val hasActivePlayback: Boolean
            get() = hasTrackInfo || isPlaying || statusCode == STATUS_PAUSE
    }

    data class InstalledKuwoApp(
        val packageName: String,
        val versionName: String,
        val versionCode: Long
    )

    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    private var receiverRegistered = false

    @Volatile
    private var cachedState = KuwoBroadcastState()

    private var onStateChangedCallback: ((isExit: Boolean) -> Unit)? = null

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            val action = intent?.action ?: return
            when (action) {
                ACTION_PLAYER_STATUS -> handlePlayerStatus(intent)
                ACTION_EXIT -> handleExit()
                ACTION_PLAY_END -> handlePlayEnd(intent)
            }
        }
    }

    fun ensureRegistered(context: Context, onChanged: ((isExit: Boolean) -> Unit)? = null) {
        if (onChanged != null) {
            onStateChangedCallback = onChanged
        }
        if (receiverRegistered) return

        val appCtx = context.applicationContext
        val filter = IntentFilter().apply {
            priority = IntentFilter.SYSTEM_HIGH_PRIORITY
            addAction(ACTION_PLAYER_STATUS)
            addAction(ACTION_EXIT)
            addAction(ACTION_PLAY_END)
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                appCtx.registerReceiver(receiver, filter, Context.RECEIVER_EXPORTED)
            } else {
                @Suppress("DEPRECATION")
                appCtx.registerReceiver(receiver, filter)
            }
            receiverRegistered = true
        } catch (_: Throwable) {
            receiverRegistered = false
        }
    }

    fun isRegistered(): Boolean = receiverRegistered

    fun currentState(): KuwoBroadcastState = cachedState

    fun getInstalledKuwoApps(context: Context): List<InstalledKuwoApp> {
        val pm = context.applicationContext.packageManager
        val found = ArrayList<InstalledKuwoApp>()
        for (pkg in CarMediaNotificationService.KUWO_PACKAGES) {
            try {
                val info: PackageInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    pm.getPackageInfo(
                        pkg,
                        android.content.pm.PackageManager.PackageInfoFlags.of(0)
                    )
                } else {
                    @Suppress("DEPRECATION")
                    pm.getPackageInfo(pkg, 0)
                }
                val verCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    info.longVersionCode
                } else {
                    @Suppress("DEPRECATION")
                    info.versionCode.toLong()
                }
                found.add(
                    InstalledKuwoApp(
                        packageName = pkg,
                        versionName = info.versionName ?: "",
                        versionCode = verCode
                    )
                )
            } catch (_: Throwable) {
            }
        }
        return found
    }

    fun resolvePreferredKuwoPackage(context: Context, activePkg: String? = null): String {
        if (!activePkg.isNullOrBlank() && activePkg in CarMediaNotificationService.KUWO_PACKAGES) {
            return activePkg
        }
        return getInstalledKuwoApps(context).firstOrNull()?.packageName ?: ""
    }

    fun sendMediaButtonCommand(
        context: Context,
        command: String,
        preferredPackage: String? = null
    ): Boolean {
        val cmdExtra = when (command) {
            "play" -> CMD_PLAY
            "pause" -> CMD_PAUSE
            "next" -> CMD_NEXT
            "previous" -> CMD_PRE
            else -> return false
        }

        val appCtx = context.applicationContext
        val installed = getInstalledKuwoApps(appCtx).map { it.packageName }
        val targets = LinkedHashSet<String>()
        if (!preferredPackage.isNullOrBlank() && preferredPackage in CarMediaNotificationService.KUWO_PACKAGES) {
            targets.add(preferredPackage)
        }
        targets.addAll(installed)

        return try {
            if (targets.isNotEmpty()) {
                for (pkg in targets) {
                    val intent = Intent(ACTION_MEDIA_BUTTON).apply {
                        setPackage(pkg)
                        putExtra(EXTRA_COMMAND, cmdExtra)
                        putExtra(EXTRA_KUWO_KEY, DEFAULT_KUWO_KEY)
                    }
                    appCtx.sendBroadcast(intent)
                }
            } else {
                val intent = Intent(ACTION_MEDIA_BUTTON).apply {
                    putExtra(EXTRA_COMMAND, cmdExtra)
                    putExtra(EXTRA_KUWO_KEY, DEFAULT_KUWO_KEY)
                }
                appCtx.sendBroadcast(intent)
            }

            cachedState = cachedState.copy(
                lastSentCommand = cmdExtra,
                lastSentTargets = if (targets.isEmpty()) "(untargeted)" else targets.joinToString(","),
                lastSentAtMs = System.currentTimeMillis()
            )
            true
        } catch (_: Throwable) {
            false
        }
    }

    fun diagnosticsMap(context: Context?): Map<String, Any?> {
        val state = cachedState
        val installed = if (context != null) {
            getInstalledKuwoApps(context).map {
                mapOf(
                    "packageName" to it.packageName,
                    "versionName" to it.versionName,
                    "versionCode" to it.versionCode
                )
            }
        } else {
            emptyList()
        }
        return mapOf(
            "registered" to receiverRegistered,
            "installedApps" to installed,
            "receivedCount" to state.receivedCount,
            "lastAction" to state.lastAction,
            "statusCode" to state.statusCode,
            "statusName" to state.statusName,
            "title" to state.title,
            "artist" to state.artist,
            "album" to state.album,
            "updatedAtMs" to state.updatedAtMs,
            "statusUpdatedAtMs" to state.statusUpdatedAtMs,
            "trackUpdatedAtMs" to state.trackUpdatedAtMs,
            "durationMs" to state.durationMs,
            "positionMs" to state.positionMs,
            "lastSentCommand" to state.lastSentCommand,
            "lastSentTargets" to state.lastSentTargets,
            "lastSentAtMs" to state.lastSentAtMs,
            "extraKeys" to state.extraKeys,
            "extraPreviews" to state.extraPreviews
        )
    }

    fun findArtworkCandidate(customKeys: List<String>): ArtworkBroadcastCandidate? {
        val state = cachedState
        if (state.extraStringValues.isEmpty() && state.extraBitmapBase64.isEmpty()) {
            return null
        }
        val searchKeys = LinkedHashSet<String>()
        for (k in customKeys) {
            val trimmed = k.trim()
            if (trimmed.isNotEmpty()) searchKeys.add(trimmed)
        }
        searchKeys.addAll(BUILTIN_ARTWORK_EXTRA_KEYS)

        for (candidateKey in searchKeys) {
            val exactBmp = state.extraBitmapBase64[candidateKey]
            if (!exactBmp.isNullOrEmpty()) {
                return ArtworkBroadcastCandidate(matchedKey = candidateKey, bitmapBase64 = exactBmp)
            }
            val exactStr = state.extraStringValues[candidateKey]
            if (!exactStr.isNullOrBlank()) {
                return ArtworkBroadcastCandidate(matchedKey = candidateKey, uriString = exactStr)
            }
            val ciBmpEntry = state.extraBitmapBase64.entries.firstOrNull {
                it.key.equals(candidateKey, ignoreCase = true) && it.value.isNotEmpty()
            }
            if (ciBmpEntry != null) {
                return ArtworkBroadcastCandidate(matchedKey = ciBmpEntry.key, bitmapBase64 = ciBmpEntry.value)
            }
            val ciStrEntry = state.extraStringValues.entries.firstOrNull {
                it.key.equals(candidateKey, ignoreCase = true) && it.value.isNotBlank()
            }
            if (ciStrEntry != null) {
                return ArtworkBroadcastCandidate(matchedKey = ciStrEntry.key, uriString = ciStrEntry.value)
            }
        }
        return null
    }

    private fun handlePlayerStatus(intent: Intent) {
        val status = intent.getIntExtra(EXTRA_PLAYER_STATUS, STATUS_INIT)
        val rawTitle = intent.getStringExtra(EXTRA_MUSIC_NAME)?.trim()
        val rawArtist = intent.getStringExtra(EXTRA_MUSIC_ARTIST)?.trim()
        val rawAlbum = intent.getStringExtra(EXTRA_MUSIC_ALBUM)?.trim()

        val capturedKeys = ArrayList<String>()
        val capturedPreviews = LinkedHashMap<String, String>()
        val capturedStrings = LinkedHashMap<String, String>()
        val capturedBitmaps = LinkedHashMap<String, String>()
        val extras = intent.extras
        if (extras != null) {
            for (key in extras.keySet().sorted()) {
                capturedKeys.add(key)
                @Suppress("DEPRECATION")
                val raw = extras.get(key)
                when (raw) {
                    null -> capturedPreviews[key] = "null"
                    is String -> {
                        val trimmed = raw.trim()
                        if (trimmed.isNotEmpty()) {
                            capturedStrings[key] = trimmed
                        }
                        capturedPreviews[key] = if (trimmed.length > 120) {
                            "${trimmed.take(120)}..."
                        } else {
                            trimmed
                        }
                    }
                    is CharSequence -> {
                        val trimmed = raw.toString().trim()
                        if (trimmed.isNotEmpty()) {
                            capturedStrings[key] = trimmed
                        }
                        capturedPreviews[key] = if (trimmed.length > 120) {
                            "${trimmed.take(120)}..."
                        } else {
                            trimmed
                        }
                    }
                    is android.net.Uri -> {
                        val str = raw.toString().trim()
                        if (str.isNotEmpty()) {
                            capturedStrings[key] = str
                        }
                        capturedPreviews[key] = str
                    }
                    is android.graphics.Bitmap -> {
                        capturedPreviews[key] = "Bitmap(${raw.width}x${raw.height})"
                        CarMediaNotificationService.encodeBitmapForBridge(raw)?.let { b64 ->
                            capturedBitmaps[key] = b64
                        }
                    }
                    is ByteArray -> {
                        capturedPreviews[key] = "ByteArray(${raw.size})"
                        CarMediaNotificationService.decodeBytesForBridge(raw)?.let { b64 ->
                            capturedBitmaps[key] = b64
                        }
                    }
                    else -> {
                        val str = raw.toString()
                        capturedPreviews[key] = if (str.length > 120) "${str.take(120)}..." else str
                    }
                }
            }
        }

        val prev = cachedState
        val nowMs = System.currentTimeMillis()
        val nextTitle: String
        val nextArtist: String
        val nextAlbum: String

        if (status == STATUS_STOP && rawTitle.isNullOrEmpty()) {
            nextTitle = ""
            nextArtist = ""
            nextAlbum = ""
        } else if (!rawTitle.isNullOrEmpty()) {
            nextTitle = rawTitle
            nextArtist = rawArtist.orEmpty()
            nextAlbum = rawAlbum.orEmpty()
        } else {
            nextTitle = prev.title
            nextArtist = if (!rawArtist.isNullOrEmpty()) rawArtist else prev.artist
            nextAlbum = if (!rawAlbum.isNullOrEmpty()) rawAlbum else prev.album
        }

        val trackCleared = status == STATUS_STOP && nextTitle.isEmpty() && nextArtist.isEmpty() && nextAlbum.isEmpty()
        val trackChanged = nextTitle != prev.title || nextArtist != prev.artist || nextAlbum != prev.album
        val nextTrackUpdatedAtMs = when {
            trackCleared -> 0L
            trackChanged -> nowMs
            prev.trackUpdatedAtMs == 0L && (nextTitle.isNotEmpty() || nextArtist.isNotEmpty() || nextAlbum.isNotEmpty()) -> nowMs
            else -> prev.trackUpdatedAtMs
        }

        val statusChanged = status != prev.statusCode
        val nextStatusUpdatedAtMs = when {
            statusChanged -> nowMs
            prev.statusUpdatedAtMs == 0L && status != STATUS_NONE -> nowMs
            else -> prev.statusUpdatedAtMs
        }

        val parsedDuration = extractLongFromBundle(extras, DURATION_EXTRA_KEYS)
        val parsedPosition = extractLongFromBundle(extras, POSITION_EXTRA_KEYS)
        val nextDurationMs = when {
            trackCleared -> 0L
            parsedDuration != null && parsedDuration >= 1000L -> parsedDuration
            trackChanged -> 0L
            else -> prev.durationMs
        }
        val nextPositionMs = when {
            trackCleared -> 0L
            parsedPosition != null && parsedPosition >= 0L -> parsedPosition
            trackChanged -> 0L
            else -> prev.positionMs
        }

        cachedState = prev.copy(
            statusCode = status,
            title = nextTitle,
            artist = nextArtist,
            album = nextAlbum,
            durationMs = nextDurationMs,
            positionMs = nextPositionMs,
            lastAction = "PLAYER_STATUS",
            receivedCount = prev.receivedCount + 1,
            updatedAtMs = nowMs,
            statusUpdatedAtMs = nextStatusUpdatedAtMs,
            trackUpdatedAtMs = nextTrackUpdatedAtMs,
            extraKeys = capturedKeys,
            extraPreviews = capturedPreviews,
            extraStringValues = capturedStrings,
            extraBitmapBase64 = capturedBitmaps
        )
        notifyChanged(isExit = false)
    }

    private fun extractLongFromBundle(extras: android.os.Bundle?, candidateKeys: List<String>): Long? {
        if (extras == null) return null
        val allKeys = extras.keySet() ?: return null
        for (candidate in candidateKeys) {
            val matchedKey = if (extras.containsKey(candidate)) {
                candidate
            } else {
                allKeys.firstOrNull { it.equals(candidate, ignoreCase = true) }
            } ?: continue
            @Suppress("DEPRECATION")
            val raw = extras.get(matchedKey) ?: continue
            val value = when (raw) {
                is Number -> raw.toLong()
                is String -> raw.trim().toLongOrNull()
                is CharSequence -> raw.toString().trim().toLongOrNull()
                else -> null
            }
            if (value != null) return value
        }
        return null
    }

    private fun handleExit() {
        val prev = cachedState
        val nowMs = System.currentTimeMillis()
        cachedState = prev.copy(
            statusCode = STATUS_STOP,
            title = "",
            artist = "",
            album = "",
            durationMs = 0L,
            positionMs = 0L,
            lastAction = "EXIT",
            receivedCount = prev.receivedCount + 1,
            updatedAtMs = nowMs,
            statusUpdatedAtMs = nowMs,
            trackUpdatedAtMs = 0L,
            extraKeys = emptyList(),
            extraPreviews = emptyMap(),
            extraStringValues = emptyMap(),
            extraBitmapBase64 = emptyMap()
        )
        notifyChanged(isExit = true)
    }

    private fun handlePlayEnd(intent: Intent) {
        val endType = intent.getIntExtra(EXTRA_END_TYPE, -1)
        val prev = cachedState
        cachedState = prev.copy(
            lastAction = "PLAY_END($endType)",
            receivedCount = prev.receivedCount + 1,
            updatedAtMs = System.currentTimeMillis()
        )
        notifyChanged(isExit = false)
    }

    private fun notifyChanged(isExit: Boolean) {
        val cb = onStateChangedCallback ?: return
        if (Looper.myLooper() == Looper.getMainLooper()) {
            cb(isExit)
        } else {
            mainHandler.post { cb(isExit) }
        }
    }
}
