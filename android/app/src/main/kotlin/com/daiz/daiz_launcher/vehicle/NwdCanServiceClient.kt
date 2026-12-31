package com.daiz.daiz_launcher.vehicle

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Binder
import android.os.Handler
import android.os.IBinder
import android.os.Parcel
import android.provider.Settings
import com.daiz.daiz_launcher.debug.DebugLogger
import java.util.Locale
import kotlin.math.roundToInt

/**
 * 诺威达（NWD）`com.nwd.can.setting/.service.CanService` AIDL 直连客户端与 `0x6E` 报文解码器。
 *
 * 严格对标原厂 `CanAppRemoteManager` / `CanRemote4AppFeature` / `RemoteProtocalParse`：
 * 1. 使用官方回调注册、`initSdkCfg` 初始化，以及与原厂车辆信息页相同的 `0x90/0x41` 查询帧；
 *    查询经已绑定的 CanService 发出。若服务端功能对象尚未挂上协议，则按冷却间隔重试重建绑定，
 *    协议就绪后再发 `0x41`。启动器自己绝不打开 `/dev/ttyS*` 串口，也不发送空调、车门等控制帧；
 * 2. 先注册回调再调用 `initSdkCfg`；
 * 3. `CanRemote4AppFeature.onTransact` 在原厂服务端中固定返回 `false`，因此客户端必须忽略
 *    `IBinder.transact()` 的布尔返回值，仅依靠 `reply.readException()` 判断调用是否成功。
 */
internal class NwdCanServiceClient(
    private val context: Context,
    private val workerHandler: Handler,
    private val listener: Listener,
) {

    interface Listener {
        fun onAidlStateChanged(
            bound: Boolean,
            authOk: Boolean,
            authLabel: String,
            descriptor: String,
            lastError: String,
        )

        fun onAidlPacket(packet: DecodedPacket)
    }

    data class CarInfoData(
        val instantSpeedKmh: Double?,
        val rpm: Int?,
        val drivingMileKm: Double?,
        val canDriverMileageKm: Double?,
        val handbrakeEngaged: Boolean?,
        val oilSurplusPercent: Int?,
        val batteryVoltageInt: Int?,
        val instantFuel: Double?,
        val averageFuel: Double?,
        val driverSeatbeltBuckled: Boolean?,
    )

    data class AcInfoData(
        val acOn: Boolean?,
        val recircOn: Boolean?,
        val syncOn: Boolean?,
        val fanLevel: Int?,
        val leftTempLabel: String?,
        val rightTempLabel: String?,
        val faceBlowOn: Boolean?,
        val footBlowOn: Boolean?,
        val seatHeatOn: Boolean?,
        val airInfoOn: Boolean?,
    )

    data class DoorInfoData(
        val frontLeft: Boolean,
        val frontRight: Boolean,
        val rearLeft: Boolean,
        val rearRight: Boolean,
        val trunk: Boolean,
        val hood: Boolean,
    )

    data class DecodedPacket(
        val channel: String,
        val isRawNon6E: Boolean,
        val dataType: Int,
        val typeLabel: String,
        val summary: String,
        val hex: String,
        val rawBytes: ByteArray,
        val carInfo: CarInfoData? = null,
        val doorInfo: DoorInfoData? = null,
        val acInfo: AcInfoData? = null,
    )

    companion object {
        const val CAN_PKG = "com.nwd.can.setting"
        const val CAN_SERVICE_CLS = "com.nwd.can.service.CanService"
        const val ACTION_CAN_SERVICE_PRIMARY = "com.nwd.can.service.impl.carcase.ACTION_CAN_SERVICE"
        const val ACTION_CAN_SERVICE_FALLBACK = "com.nwd.can.service.ACTION_CAN_SERVICE"

        const val SETTING_PARAM_JOIN = "can_app_apram_join_key"
        private const val DEBUG_TAG = "DaiZCarInfo"

        const val FEATURE_DESCRIPTOR = "com.nwd.can.sdk.outer.adil.ICanRemote4OuterFeature"
        const val OUTER_CALLBACK_DESCRIPTOR = "com.nwd.can.sdk.outer.adil.ICanRemote4OuterCallback"
        const val MODEL_CALLBACK_DESCRIPTOR = "com.nwd.can.sdk.outer.adil.ICanRemoteModelCallback"

        private const val TX_INIT_SDK_CFG = 2
        private const val TX_ADD_OUTERFACE_CB = 3
        private const val TX_REMOVE_OUTERFACE_CB = 4
        private const val TX_SEND_QUERY = 5
        private const val TX_GENERATE_NULL_PROTOCAL = 6
        private const val TX_GET_PROTOCAL_START_OFFSET = 7
        private const val TX_GET_DATA_TYPE = 8
        private const val TX_ADD_AIR_CB = 9
        private const val TX_REMOVE_AIR_CB = 10
        private const val TX_ADD_DOOR_CB = 11
        private const val TX_REMOVE_DOOR_CB = 12
        private const val TX_ADD_SWC_ANGLE_CB = 13
        private const val TX_REMOVE_SWC_ANGLE_CB = 14
        private const val TX_ADD_RADAR_CB = 15
        private const val TX_REMOVE_RADAR_CB = 16
        private const val TX_ADD_CAR_INFO_CB = 17
        private const val TX_REMOVE_CAR_INFO_CB = 18
        private const val TX_ADD_CAN_DATA_CB = 23
        private const val TX_REMOVE_CAN_DATA_CB = 24

        private const val CB_OUTER_ON_RAW_DATA = 1
        private const val CB_OUTER_ON_CAN_DATA = 2
        private const val CB_MODEL_ON_CAN_DATA = 1

        private const val DATA_TYPE_AC = 1
        private const val DATA_TYPE_CAR_INFO = 2
        private const val DATA_TYPE_DOOR = 3
        private const val DATA_TYPE_RADAR = 4
        private const val DATA_TYPE_SWC_ANGLE = 6

        private const val QUERY_FRAME_LEN: Byte = 2
        private val QUERY_DATA_TYPE: Byte = 0x90.toByte()
        private val QUERY_CAR_INFO: Byte = 0x41.toByte()
        private const val RAISE_2E_HEAD: Byte = 0x2E
        private const val DEFAULT_PROTOCAL_START_OFFSET = 3
        private const val FEATURE_REFRESH_IDLE = 0
        private const val FEATURE_REFRESH_FLIPPED = 1
        private const val FEATURE_REFRESH_RESTORED = 2
        private val CAR_INFO_QUERY_SUBTYPES = intArrayOf(1, 2, 3)

        private const val RECONNECT_BASE_MS = 2000L
        private const val RECONNECT_MAX_MS = 30000L
        private const val FEATURE_REFRESH_COOLDOWN_MS = 8000L

        /**
         * 解析来自 `CanService` AIDL 回调的字节包（`0x6E` 打包帧或原始 `0x2E` 帧）。
         */
        fun decodeIncomingBytes(channel: String, bytes: ByteArray): DecodedPacket {
            val hex = bytes.joinToString(" ") { "%02X".format(it.toInt() and 0xFF) }
            if (bytes.isEmpty() || (bytes[0].toInt() and 0xFF) != 0x6E) {
                return DecodedPacket(
                    channel = channel,
                    isRawNon6E = true,
                    dataType = -1,
                    typeLabel = "Raw",
                    summary = "raw[${bytes.size}]",
                    hex = hex,
                    rawBytes = bytes,
                )
            }
            if (bytes.size <= 3) {
                return DecodedPacket(
                    channel = channel,
                    isRawNon6E = false,
                    dataType = -1,
                    typeLabel = "Short6E",
                    summary = "short_6e[${bytes.size}]",
                    hex = hex,
                    rawBytes = bytes,
                )
            }
            val dataType = bytes[1].toInt() and 0xFF
            val offset = 3
            return when (dataType) {
                DATA_TYPE_CAR_INFO -> {
                    val carInfo = decodeCarInfo(bytes, offset)
                    val parts = mutableListOf<String>()
                    carInfo.instantSpeedKmh?.let { parts.add("spd=${it.roundToInt()}") }
                    carInfo.rpm?.let { parts.add("rpm=$it") }
                    carInfo.batteryVoltageInt?.let { parts.add("volt=${it}V") }
                    carInfo.oilSurplusPercent?.let { parts.add("oil=${it}%") }
                    carInfo.drivingMileKm?.let { parts.add("mile=${it.roundToInt()}km") }
                    carInfo.handbrakeEngaged?.let { parts.add("hb=$it") }
                    carInfo.averageFuel?.let { parts.add("avgOil=$it") }
                    carInfo.driverSeatbeltBuckled?.let { parts.add("belt=${if (it) "on" else "off"}") }
                    DecodedPacket(
                        channel = channel,
                        isRawNon6E = false,
                        dataType = dataType,
                        typeLabel = "CarInfo",
                        summary = if (parts.isEmpty()) "CarInfo(empty)" else parts.joinToString(", "),
                        hex = hex,
                        rawBytes = bytes,
                        carInfo = carInfo,
                    )
                }

                DATA_TYPE_DOOR -> {
                    val b = bytes[offset].toInt() and 0xFF
                    val door = DoorInfoData(
                        frontLeft = ((b ushr 7) and 1) == 1,
                        frontRight = ((b ushr 6) and 1) == 1,
                        rearLeft = ((b ushr 5) and 1) == 1,
                        rearRight = ((b ushr 4) and 1) == 1,
                        trunk = ((b ushr 3) and 1) == 1,
                        hood = ((b ushr 2) and 1) == 1,
                    )
                    DecodedPacket(
                        channel = channel,
                        isRawNon6E = false,
                        dataType = dataType,
                        typeLabel = "DoorInfo",
                        summary = "FL=${door.frontLeft},FR=${door.frontRight},RL=${door.rearLeft},RR=${door.rearRight},Trunk=${door.trunk},Hood=${door.hood}",
                        hex = hex,
                        rawBytes = bytes,
                        doorInfo = door,
                    )
                }

                DATA_TYPE_AC -> {
                    val acInfo = decodeAcInfo(bytes, offset)
                    val wind = acInfo.fanLevel ?: -1
                    val leftTemp = acInfo.leftTempLabel ?: "--"
                    val rightTemp = acInfo.rightTempLabel ?: "--"
                    DecodedPacket(
                        channel = channel,
                        isRawNon6E = false,
                        dataType = dataType,
                        typeLabel = "AirCondition",
                        summary = "acOn=${acInfo.acOn},recirc=${acInfo.recircOn},sync=${acInfo.syncOn},wind=$wind,L=$leftTemp,R=$rightTemp,face=${acInfo.faceBlowOn},foot=${acInfo.footBlowOn},seatHeat=${acInfo.seatHeatOn}",
                        hex = hex,
                        rawBytes = bytes,
                        acInfo = acInfo,
                    )
                }

                DATA_TYPE_RADAR -> {
                    val levels = if (bytes.size >= offset + 8) {
                        (0 until 8).joinToString(",") { i -> (bytes[offset + i].toInt() and 0xFF).toString() }
                    } else {
                        "len=${bytes.size - offset}"
                    }
                    DecodedPacket(
                        channel = channel,
                        isRawNon6E = false,
                        dataType = dataType,
                        typeLabel = "Radar",
                        summary = "radar[$levels]",
                        hex = hex,
                        rawBytes = bytes,
                    )
                }

                DATA_TYPE_SWC_ANGLE -> {
                    val angle = if (bytes.size >= offset + 2) {
                        val lo = bytes[offset].toInt() and 0xFF
                        val hi = bytes[offset + 1].toInt() and 0xFF
                        val mag = lo + ((hi and 0x7F) shl 8)
                        if (((hi ushr 7) and 1) == 1) -mag else mag
                    } else {
                        0
                    }
                    DecodedPacket(
                        channel = channel,
                        isRawNon6E = false,
                        dataType = dataType,
                        typeLabel = "SWCAngle",
                        summary = "angle=$angle",
                        hex = hex,
                        rawBytes = bytes,
                    )
                }

                else -> DecodedPacket(
                    channel = channel,
                    isRawNon6E = false,
                    dataType = dataType,
                    typeLabel = "Type$dataType",
                    summary = "type=$dataType,len=${bytes.size}",
                    hex = hex,
                    rawBytes = bytes,
                )
            }
        }

        private fun decodeCarInfo(bytes: ByteArray, offset: Int): CarInfoData {
            fun u8(rel: Int): Int? {
                val idx = offset + rel
                if (idx >= bytes.size) return null
                return bytes[idx].toInt() and 0xFF
            }

            fun s8(rel: Int): Int? {
                val idx = offset + rel
                if (idx >= bytes.size) return null
                return bytes[idx].toInt()
            }

            fun u16Be(rel: Int): Int? {
                val idx = offset + rel
                if (idx + 1 >= bytes.size) return null
                return ((bytes[idx].toInt() and 0xFF) shl 8) or (bytes[idx + 1].toInt() and 0xFF)
            }

            fun u24Be(rel: Int): Int? {
                val idx = offset + rel
                if (idx + 2 >= bytes.size) return null
                return ((bytes[idx].toInt() and 0xFF) shl 16) or
                    ((bytes[idx + 1].toInt() and 0xFF) shl 8) or
                    (bytes[idx + 2].toInt() and 0xFF)
            }

            val rawSpeed = u16Be(0)
            val speedKmh = if (rawSpeed != null && rawSpeed != 0xFFFF && rawSpeed in 0..320) {
                rawSpeed.toDouble()
            } else {
                null
            }

            val rawRpm = u16Be(2)
            val rpm = if (rawRpm != null && rawRpm != 0xFFFF && rawRpm in 0..12000) rawRpm else null

            val rawMile = u24Be(4)
            val drivingMile = if (rawMile != null && rawMile != 0xFFFFFF && rawMile in 0..2000000) {
                rawMile.toDouble()
            } else {
                null
            }

            val rawCanMile = u16Be(7)
            val canMile = if (rawCanMile != null && rawCanMile != 0xFFFF && rawCanMile in 0..65534) {
                rawCanMile.toDouble()
            } else {
                null
            }

            val rawHb = s8(13)
            val handbrake = when (rawHb) {
                0 -> false
                1 -> true
                else -> null
            }

            val rawOil = u8(14)
            val oilSurplus = if (rawOil != null && rawOil != 0xFF && rawOil in 0..100) rawOil else null

            val rawVolt = u8(15)
            val volt = if (rawVolt != null && rawVolt != 0xFF && rawVolt in 5..35) rawVolt else null

            val rawInstOil = u8(41)
            val instOil = if (rawInstOil != null && rawInstOil != 0xFF && rawInstOil in 0..99) {
                rawInstOil.toDouble()
            } else {
                null
            }

            val rawAvgOil = u8(42)
            val avgOil = if (rawAvgOil != null && rawAvgOil != 0xFF && rawAvgOil in 0..99) {
                rawAvgOil.toDouble()
            } else {
                null
            }

            // payload[10] = mSafetyBelt。原厂 UI 在值为 1 时点亮未系安全带警告。
            val driverSeatbeltBuckled = when (u8(10)) {
                0 -> true
                1 -> false
                else -> null
            }

            return CarInfoData(
                instantSpeedKmh = speedKmh,
                rpm = rpm,
                drivingMileKm = drivingMile,
                canDriverMileageKm = canMile,
                handbrakeEngaged = handbrake,
                oilSurplusPercent = oilSurplus,
                batteryVoltageInt = volt,
                instantFuel = instOil,
                averageFuel = avgOil,
                driverSeatbeltBuckled = driverSeatbeltBuckled,
            )
        }

        private fun decodeAcInfo(bytes: ByteArray, offset: Int): AcInfoData {
            fun u8(rel: Int): Int? {
                val idx = offset + rel
                if (idx >= bytes.size) return null
                return bytes[idx].toInt() and 0xFF
            }

            val b0 = u8(0)
            // bit6 = mACMode，原厂空调浮层用它显示 A/C ON/OFF。
            val acOn = b0?.let { ((it ushr 6) and 1) == 1 }
            // bit4 = mInsideOrOutSideRoot，true 为内循环。
            val recircOn = b0?.let { ((it ushr 4) and 1) == 1 }
            // bit1 = mSync，左右温度同步。
            val syncOn = b0?.let { ((it ushr 1) and 1) == 1 }
            val b2 = u8(2)
            val fanLevel = b2?.and(0x0F)
            // bit6 = mAirMode_Parallel 吹面，bit5 = mAirMode_Down 吹脚。
            val faceBlowOn = b2?.let { ((it ushr 6) and 1) == 1 }
            val footBlowOn = b2?.let { ((it ushr 5) and 1) == 1 }
            // payload[6] 高 4 位左座加热、低 4 位右座加热，0 为关。
            val seatHeatByte = u8(6)
            val leftSeatHeat = seatHeatByte?.ushr(4)?.and(0x0F)
            val rightSeatHeat = seatHeatByte?.and(0x0F)
            val seatHeatOn = if (leftSeatHeat != null && rightSeatHeat != null) {
                leftSeatHeat > 0 || rightSeatHeat > 0
            } else {
                null
            }
            val airInfoOn = when {
                faceBlowOn == true || footBlowOn == true || seatHeatOn == true -> true
                faceBlowOn == false && footBlowOn == false && seatHeatOn == false -> false
                else -> null
            }
            val leftTempLabel = if (offset + 7 < bytes.size) decodeAcTemp(bytes[offset + 7]) else null
            val rightTempLabel = if (offset + 8 < bytes.size) decodeAcTemp(bytes[offset + 8]) else null
            return AcInfoData(
                acOn = acOn,
                recircOn = recircOn,
                syncOn = syncOn,
                fanLevel = fanLevel,
                leftTempLabel = leftTempLabel,
                rightTempLabel = rightTempLabel,
                faceBlowOn = faceBlowOn,
                footBlowOn = footBlowOn,
                seatHeatOn = seatHeatOn,
                airInfoOn = airInfoOn,
            )
        }

        private fun decodeAcTemp(rawByte: Byte): String {
            val u = rawByte.toInt() and 0xFF
            return when (u) {
                0 -> "Low"
                255 -> "High"
                254 -> "-.--"
                else -> String.format(Locale.US, "%.1f", u / 2.0)
            }
        }
    }

    @Volatile var isBound: Boolean = false
        private set

    @Volatile var isAuthOk: Boolean = false
        private set

    @Volatile var authLabel: String = ""
        private set

    @Volatile var serviceDescriptor: String = ""
        private set

    @Volatile var lastError: String = ""
        private set

    @Volatile var receivedPacketCount: Int = 0
        private set

    @Volatile var lastPacketType: String = ""
        private set

    @Volatile var lastPacketHex: String = ""
        private set

    @Volatile var lastPacketAtMs: Long = 0L
        private set

    private val appContext = context.applicationContext
    private val stateLock = Any()

    private var started = false
    private var bindRequested = false
    private var remoteBinder: IBinder? = null
    private var callbacksRegistered = false
    private var reconnectDelayMs = RECONNECT_BASE_MS
    private var serviceMissing = false
    private var featureRefreshPhase = FEATURE_REFRESH_IDLE
    private var savedJoinKey = 0
    private var lastFeatureRefreshAtMs = 0L
    private var lastKnownCanWrite: Boolean? = null

    private val outerCallbackBinder = object : Binder() {
        init {
            attachInterface(null, OUTER_CALLBACK_DESCRIPTOR)
        }

        override fun onTransact(code: Int, data: Parcel, reply: Parcel?, flags: Int): Boolean {
            return when (code) {
                CB_OUTER_ON_RAW_DATA -> {
                    data.enforceInterface(OUTER_CALLBACK_DESCRIPTOR)
                    val bytes = data.createByteArray()
                    reply?.writeNoException()
                    if (bytes != null && bytes.isNotEmpty()) {
                        dispatchIncoming("outer_raw", bytes)
                    }
                    true
                }

                CB_OUTER_ON_CAN_DATA -> {
                    data.enforceInterface(OUTER_CALLBACK_DESCRIPTOR)
                    val bytes = data.createByteArray()
                    reply?.writeNoException()
                    if (bytes != null && bytes.isNotEmpty()) {
                        dispatchIncoming("outer_can", bytes)
                    }
                    true
                }

                else -> super.onTransact(code, data, reply, flags)
            }
        }
    }

    private val modelCallbackBinder = object : Binder() {
        init {
            attachInterface(null, MODEL_CALLBACK_DESCRIPTOR)
        }

        override fun onTransact(code: Int, data: Parcel, reply: Parcel?, flags: Int): Boolean {
            return when (code) {
                CB_MODEL_ON_CAN_DATA -> {
                    data.enforceInterface(MODEL_CALLBACK_DESCRIPTOR)
                    val bytes = data.createByteArray()
                    reply?.writeNoException()
                    if (bytes != null && bytes.isNotEmpty()) {
                        dispatchIncoming("model_can", bytes)
                    }
                    true
                }

                else -> super.onTransact(code, data, reply, flags)
            }
        }
    }

    private val deathRecipient = IBinder.DeathRecipient {
        workerHandler.post {
            handleRemoteGone("CanService Binder 死亡 (binderDied)")
        }
    }

    private val reconnectRunnable = Runnable {
        bindInternal()
    }

    private val serviceConnection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, service: IBinder?) {
            if (service == null) {
                handleRemoteGone("onServiceConnected 返回空 IBinder")
                return
            }
            workerHandler.post {
                onBinderConnected(service)
            }
        }

        override fun onServiceDisconnected(name: ComponentName?) {
            workerHandler.post {
                handleRemoteGone("CanService 连接已断开 (onServiceDisconnected)")
            }
        }
    }

    fun start() {
        synchronized(stateLock) {
            if (started) return
            started = true
            serviceMissing = false
            reconnectDelayMs = RECONNECT_BASE_MS
        }
        workerHandler.removeCallbacks(reconnectRunnable)
        workerHandler.post { bindInternal() }
    }

    /**
     * 复用原厂 `requestHostSetting(0x41, subtype)`：生成 `0x90` 空帧，填入 `0x41 + subtype`，
     * 再经 CanService 的 checksum 写回通道发出。仅在已绑定且鉴权成功时发送。
     */
    fun requestCarInfoQueries(): String? {
        val remote: IBinder
        synchronized(stateLock) {
            if (!started || !isBound || !isAuthOk) {
                val reason = "未绑定或鉴权失败 started=$started bound=$isBound auth=$isAuthOk"
                DebugLogger.w(DEBUG_TAG, "skip 0x41 query: $reason")
                return "未绑定或鉴权失败"
            }
            remote = remoteBinder ?: run {
                DebugLogger.w(DEBUG_TAG, "skip 0x41 query: remoteBinder=null")
                return "未绑定或鉴权失败"
            }
        }
        val rawOffset = getProtocalStartOffset(remote)
        if (rawOffset <= 0) {
            val dataType = probeProtocolDataType(remote)
            val canWrite = canWriteJoinKey()
            val join = readParamJoinKey()
            val phase = synchronized(stateLock) { featureRefreshPhase }
            val reason =
                "CanService协议未就绪 offset=$rawOffset dataType=$dataType canWrite=$canWrite join=$join phase=$phase"
            DebugLogger.w(DEBUG_TAG, reason)
            maybeRefreshFeatureBinding()
            return reason
        }
        val offset = rawOffset
        DebugLogger.i(DEBUG_TAG, "begin 0x41 query round offset=$offset subtypes=1,2,3")
        for (subtype in CAR_INFO_QUERY_SUBTYPES) {
            val err = sendCarInfoQuery(remote, offset, subtype)
            if (err != null) {
                DebugLogger.w(DEBUG_TAG, "0x41 query failed subtype=$subtype err=$err")
                return err
            }
            DebugLogger.i(DEBUG_TAG, "0x41 query sent subtype=$subtype")
        }
        DebugLogger.i(DEBUG_TAG, "0x41 query round ok")
        return null
    }

    fun hasWriteSettingsPermission(): Boolean = canWriteJoinKey()

    fun stop() {
        val binderToCleanup: IBinder?
        val wasBoundRequested: Boolean
        val hadCallbacks: Boolean
        synchronized(stateLock) {
            started = false
            binderToCleanup = remoteBinder
            remoteBinder = null
            wasBoundRequested = bindRequested
            bindRequested = false
            hadCallbacks = callbacksRegistered
            callbacksRegistered = false
            isBound = false
            isAuthOk = false
            lastFeatureRefreshAtMs = 0L
            lastKnownCanWrite = null
        }
        restoreJoinKeyIfNeeded()
        workerHandler.removeCallbacks(reconnectRunnable)
        if (binderToCleanup != null) {
            if (hadCallbacks) {
                unregisterCallbacks(binderToCleanup)
            }
            try {
                binderToCleanup.unlinkToDeath(deathRecipient, 0)
            } catch (_: Throwable) {
            }
        }
        if (wasBoundRequested) {
            try {
                appContext.unbindService(serviceConnection)
            } catch (_: Throwable) {
            }
        }
        notifyStateChanged()
    }

    private fun buildServiceIntent(action: String): Intent {
        return Intent(action).apply {
            component = ComponentName(CAN_PKG, CAN_SERVICE_CLS)
        }
    }

    private fun isCanPackageInstalled(): Boolean {
        return try {
            appContext.packageManager.getPackageInfo(CAN_PKG, 0)
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun bindInternal() {
        synchronized(stateLock) {
            if (!started || bindRequested || isBound) return
        }
        if (!isCanPackageInstalled()) {
            synchronized(stateLock) {
                serviceMissing = true
                lastError = "未检测到 $CAN_PKG/$CAN_SERVICE_CLS（非 NWD 固件或未安装）"
            }
            notifyStateChanged()
            return
        }

        val primaryIntent = buildServiceIntent(ACTION_CAN_SERVICE_PRIMARY)
        val fallbackIntent = buildServiceIntent(ACTION_CAN_SERVICE_FALLBACK)

        // 先尝试 startService 确保服务端处于运行态（Android 8+ 后台限制时忽略异常继续 bind）
        try {
            appContext.startService(primaryIntent)
        } catch (_: Throwable) {
        }

        var bound = try {
            appContext.bindService(primaryIntent, serviceConnection, Context.BIND_AUTO_CREATE)
        } catch (t: Throwable) {
            synchronized(stateLock) {
                lastError = "bindService(主Action) 异常: ${t.javaClass.simpleName}"
            }
            false
        }
        if (!bound) {
            bound = try {
                appContext.bindService(fallbackIntent, serviceConnection, Context.BIND_AUTO_CREATE)
            } catch (t: Throwable) {
                synchronized(stateLock) {
                    lastError = "bindService(备选Action) 异常: ${t.javaClass.simpleName}"
                }
                false
            }
        }

        synchronized(stateLock) {
            bindRequested = bound
            if (!bound && lastError.isEmpty()) {
                lastError = "bindService 返回 false"
            }
        }
        if (!bound) {
            scheduleReconnect()
            notifyStateChanged()
        }
    }

    private fun onBinderConnected(service: IBinder) {
        val refreshPhase = synchronized(stateLock) { featureRefreshPhase }
        if (refreshPhase == FEATURE_REFRESH_FLIPPED) {
            DebugLogger.i(DEBUG_TAG, "feature refresh rebound with flipped join, restoring join=$savedJoinKey")
            restoreJoinKey(savedJoinKey)
            synchronized(stateLock) {
                featureRefreshPhase = FEATURE_REFRESH_RESTORED
            }
            rebindKeepingStarted("restore join after feature refresh")
            return
        }
        if (refreshPhase == FEATURE_REFRESH_RESTORED) {
            synchronized(stateLock) {
                featureRefreshPhase = FEATURE_REFRESH_IDLE
            }
            DebugLogger.i(DEBUG_TAG, "feature refresh completed, join restored")
        }

        synchronized(stateLock) {
            if (!started) return
            remoteBinder = service
            isBound = true
            reconnectDelayMs = RECONNECT_BASE_MS
        }

        try {
            service.linkToDeath(deathRecipient, 0)
        } catch (_: Throwable) {
        }

        val descriptor = try {
            service.interfaceDescriptor ?: ""
        } catch (t: Throwable) {
            "异常:${t.javaClass.simpleName}"
        }

        // 1. 按 CanAppRemoteManager$CanAppRemoteController 顺序先注册所有只读回调
        val regErrors = registerCallbacks(service)

        // 2. 读取 can_app_apram_join_key，并按原厂 SDK 习惯写回当前 join，再调用 initSdkCfg 鉴权
        val joinKey = readParamJoinKey()
        if (writeJoinKeyAndVerify(joinKey)) {
            DebugLogger.i(DEBUG_TAG, "wrote current join=$joinKey after bind")
        } else {
            DebugLogger.w(
                DEBUG_TAG,
                "bind join write skipped/failed join=$joinKey canWrite=${canWriteJoinKey()}",
            )
        }
        val (appName, appSecret, joinByte, label) = if (joinKey == 1) {
            AuthProfile("nwdqz", "6cf383456a2cdfe4a6e8e19d60c6977b", 1.toByte(), "nwdqz(join=1)")
        } else {
            AuthProfile("nwdapp", "d6049e9ae396480cbd8358ed3d07df21", 0.toByte(), "nwdapp(join=$joinKey)")
        }

        val initErr = invokeFeature(service, TX_INIT_SDK_CFG) { data ->
            data.writeString(appName)
            data.writeString(appSecret)
            data.writeByte(joinByte)
            data.writeString("daiz_launcher")
        }

        synchronized(stateLock) {
            serviceDescriptor = descriptor
            callbacksRegistered = regErrors.isEmpty() || regErrors.size < 7
            isAuthOk = initErr == null
            authLabel = label
            lastError = when {
                initErr != null -> "initSdkCfg失败: $initErr"
                regErrors.isNotEmpty() -> "部分回调注册警告: ${regErrors.first()}"
                else -> ""
            }
        }
        notifyStateChanged()
        if (initErr == null) {
            val offset = getProtocalStartOffset(service)
            if (offset > 0) {
                DebugLogger.i(DEBUG_TAG, "protocol ready after bind offset=$offset")
            } else {
                DebugLogger.w(DEBUG_TAG, "protocol still not ready after bind offset=$offset")
                maybeRefreshFeatureBinding()
            }
        }
    }

    private data class AuthProfile(
        val appName: String,
        val appSecret: String,
        val joinByte: Byte,
        val label: String,
    )

    private fun readParamJoinKey(): Int {
        return try {
            Settings.System.getInt(appContext.contentResolver, SETTING_PARAM_JOIN)
        } catch (_: Throwable) {
            try {
                Settings.System.getString(appContext.contentResolver, SETTING_PARAM_JOIN)
                    ?.trim()
                    ?.toIntOrNull()
                    ?: 0
            } catch (_: Throwable) {
                0
            }
        }
    }

    private fun registerCallbacks(service: IBinder): List<String> {
        val errors = mutableListOf<String>()
        val outerCalls = listOf(TX_ADD_OUTERFACE_CB to "Outerface")
        for ((tx, tag) in outerCalls) {
            invokeFeature(service, tx) { it.writeStrongBinder(outerCallbackBinder) }
                ?.let { errors.add("$tag:$it") }
        }
        val modelCalls = listOf(
            TX_ADD_AIR_CB to "Air",
            TX_ADD_DOOR_CB to "Door",
            TX_ADD_SWC_ANGLE_CB to "SWCAngle",
            TX_ADD_RADAR_CB to "Radar",
            TX_ADD_CAR_INFO_CB to "CarInfo",
            TX_ADD_CAN_DATA_CB to "CanData",
        )
        for ((tx, tag) in modelCalls) {
            invokeFeature(service, tx) { it.writeStrongBinder(modelCallbackBinder) }
                ?.let { errors.add("$tag:$it") }
        }
        return errors
    }

    private fun unregisterCallbacks(service: IBinder) {
        invokeFeature(service, TX_REMOVE_OUTERFACE_CB) { it.writeStrongBinder(outerCallbackBinder) }
        val removeTxs = listOf(
            TX_REMOVE_AIR_CB,
            TX_REMOVE_DOOR_CB,
            TX_REMOVE_SWC_ANGLE_CB,
            TX_REMOVE_RADAR_CB,
            TX_REMOVE_CAR_INFO_CB,
            TX_REMOVE_CAN_DATA_CB,
        )
        for (tx in removeTxs) {
            invokeFeature(service, tx) { it.writeStrongBinder(modelCallbackBinder) }
        }
    }

    private fun getProtocalStartOffset(remote: IBinder): Int {
        val (offset, err) = invokeFeatureInt(remote, TX_GET_PROTOCAL_START_OFFSET) { }
        if (err != null || offset == null) {
            DebugLogger.w(
                DEBUG_TAG,
                "getProtocalStartOffset failed err=${err ?: "null"}",
            )
            return -1
        }
        DebugLogger.i(DEBUG_TAG, "getProtocalStartOffset=$offset")
        return offset
    }

    private fun sendCarInfoQuery(remote: IBinder, offset: Int, subtype: Int): String? {
        val (generated, genErr) = invokeFeatureBytes(remote, TX_GENERATE_NULL_PROTOCAL) { data ->
            data.writeByte(QUERY_FRAME_LEN)
            data.writeByte(QUERY_DATA_TYPE)
        }
        if (genErr != null) {
            DebugLogger.w(DEBUG_TAG, "generateNullProtocal失败 subtype=$subtype err=$genErr")
            return "generateNullProtocal失败: $genErr"
        }
        val frame = when {
            generated != null && generated.size > offset + 1 -> generated.copyOf()
            else -> {
                DebugLogger.w(
                    DEBUG_TAG,
                    "generateNullProtocal empty size=${generated?.size ?: 0}, fallback local Raise 2E frame",
                )
                buildRaise2EQueryFrame(subtype)
            }
        }
        val writeOffset = if (frame.size > offset + 1) offset else DEFAULT_PROTOCAL_START_OFFSET
        if (frame.size <= writeOffset + 1) {
            return "查询帧长度不足 size=${frame.size} offset=$writeOffset"
        }
        frame[writeOffset] = QUERY_CAR_INFO
        frame[writeOffset + 1] = subtype.toByte()
        DebugLogger.i(
            DEBUG_TAG,
            "send 0x41 query subtype=$subtype hex=${toHex(frame)}",
        )
        val sendErr = invokeFeature(remote, TX_SEND_QUERY) { it.writeByteArray(frame) }
        if (sendErr != null) {
            DebugLogger.w(
                DEBUG_TAG,
                "doCheckSumAndWriteData2Uart4CanBox失败 subtype=$subtype err=$sendErr",
            )
            return "doCheckSumAndWriteData2Uart4CanBox失败: $sendErr"
        }
        return null
    }

    private fun buildRaise2EQueryFrame(subtype: Int): ByteArray {
        val payloadLen = QUERY_FRAME_LEN.toInt() and 0xFF
        val frame = ByteArray(payloadLen + 4)
        frame[0] = RAISE_2E_HEAD
        frame[1] = QUERY_DATA_TYPE
        frame[2] = QUERY_FRAME_LEN
        frame[DEFAULT_PROTOCAL_START_OFFSET] = QUERY_CAR_INFO
        frame[DEFAULT_PROTOCAL_START_OFFSET + 1] = subtype.toByte()
        return frame
    }

    private fun probeProtocolDataType(remote: IBinder): Int {
        val sample = byteArrayOf(RAISE_2E_HEAD, QUERY_DATA_TYPE, QUERY_FRAME_LEN, 0, 0, 0)
        val (value, err) = invokeFeatureInt(remote, TX_GET_DATA_TYPE) { it.writeByteArray(sample) }
        if (err != null || value == null) {
            DebugLogger.w(DEBUG_TAG, "getDataType probe failed err=${err ?: "null"}")
            return -1
        }
        return value
    }

    private fun maybeRefreshFeatureBinding() {
        val now = System.currentTimeMillis()
        val canWrite = canWriteJoinKey()
        val permissionBecameAvailable: Boolean
        synchronized(stateLock) {
            if (!started) return
            if (featureRefreshPhase != FEATURE_REFRESH_IDLE) {
                DebugLogger.i(
                    DEBUG_TAG,
                    "skip feature refresh: already in progress phase=$featureRefreshPhase",
                )
                return
            }
            permissionBecameAvailable = lastKnownCanWrite == false && canWrite
            lastKnownCanWrite = canWrite
            if (!permissionBecameAvailable &&
                lastFeatureRefreshAtMs > 0L &&
                now - lastFeatureRefreshAtMs < FEATURE_REFRESH_COOLDOWN_MS
            ) {
                DebugLogger.i(
                    DEBUG_TAG,
                    "skip feature refresh: cooldown remainingMs=${FEATURE_REFRESH_COOLDOWN_MS - (now - lastFeatureRefreshAtMs)} canWrite=$canWrite",
                )
                return
            }
            lastFeatureRefreshAtMs = now
        }
        if (!canWrite) {
            DebugLogger.w(
                DEBUG_TAG,
                "WRITE_SETTINGS canWrite=false, still try join write; 请打开修改系统设置授权",
            )
        }
        val currentJoin = readParamJoinKey()
        val flippedJoin = if (currentJoin == 1) 0 else 1
        if (!writeJoinKeyAndVerify(flippedJoin)) {
            val readBack = readParamJoinKey()
            DebugLogger.w(
                DEBUG_TAG,
                "feature refresh join write failed current=$currentJoin flipped=$flippedJoin readBack=$readBack canWrite=$canWrite; 请打开修改系统设置授权 WRITE_SETTINGS",
            )
            restoreJoinKey(currentJoin)
            return
        }
        synchronized(stateLock) {
            if (!started) {
                restoreJoinKey(currentJoin)
                return
            }
            featureRefreshPhase = FEATURE_REFRESH_FLIPPED
            savedJoinKey = currentJoin
        }
        DebugLogger.w(
            DEBUG_TAG,
            "refresh CanService feature join $currentJoin -> $flippedJoin",
        )
        rebindKeepingStarted("protocol not ready")
    }

    private fun canWriteJoinKey(): Boolean {
        return try {
            Settings.System.canWrite(appContext)
        } catch (_: Throwable) {
            false
        }
    }

    private fun writeJoinKey(value: Int): Boolean {
        return try {
            Settings.System.putInt(appContext.contentResolver, SETTING_PARAM_JOIN, value)
        } catch (t: Throwable) {
            DebugLogger.w(DEBUG_TAG, "write join key failed: ${t.javaClass.simpleName}")
            false
        }
    }

    private fun writeJoinKeyAndVerify(value: Int): Boolean {
        val wrote = writeJoinKey(value)
        val readBack = readParamJoinKey()
        val ok = readBack == value
        if (!ok) {
            DebugLogger.w(
                DEBUG_TAG,
                "join write verify failed want=$value wrote=$wrote readBack=$readBack canWrite=${canWriteJoinKey()}",
            )
        }
        return ok
    }

    private fun restoreJoinKeyIfNeeded() {
        val phase = synchronized(stateLock) { featureRefreshPhase }
        if (phase == FEATURE_REFRESH_IDLE) return
        restoreJoinKey(savedJoinKey)
        if (phase == FEATURE_REFRESH_FLIPPED) {
            synchronized(stateLock) {
                featureRefreshPhase = FEATURE_REFRESH_IDLE
            }
        }
    }

    private fun restoreJoinKey(value: Int) {
        val ok = writeJoinKeyAndVerify(value)
        DebugLogger.i(DEBUG_TAG, "restore join key=$value ok=$ok readBack=${readParamJoinKey()}")
    }

    private fun rebindKeepingStarted(reason: String) {
        val binderToCleanup: IBinder?
        val wasBoundRequested: Boolean
        val hadCallbacks: Boolean
        synchronized(stateLock) {
            if (!started) return
            binderToCleanup = remoteBinder
            remoteBinder = null
            wasBoundRequested = bindRequested
            bindRequested = false
            hadCallbacks = callbacksRegistered
            callbacksRegistered = false
            isBound = false
            isAuthOk = false
            lastError = reason
        }
        workerHandler.removeCallbacks(reconnectRunnable)
        if (binderToCleanup != null) {
            if (hadCallbacks) {
                unregisterCallbacks(binderToCleanup)
            }
            try {
                binderToCleanup.unlinkToDeath(deathRecipient, 0)
            } catch (_: Throwable) {
            }
        }
        if (wasBoundRequested) {
            try {
                appContext.unbindService(serviceConnection)
            } catch (_: Throwable) {
            }
        }
        notifyStateChanged()
        workerHandler.post { bindInternal() }
    }

    private fun toHex(bytes: ByteArray): String {
        return bytes.joinToString(" ") { "%02X".format(it.toInt() and 0xFF) }
    }

    private fun invokeFeature(
        remote: IBinder,
        txCode: Int,
        writeArgs: (Parcel) -> Unit,
    ): String? {
        val data = Parcel.obtain()
        val reply = Parcel.obtain()
        return try {
            data.writeInterfaceToken(FEATURE_DESCRIPTOR)
            writeArgs(data)
            // CanRemote4AppFeature.onTransact 固定返回 false，必须忽略 transact 返回值，仅校验 reply.readException()
            remote.transact(txCode, data, reply, 0)
            if (reply.dataSize() <= 0) {
                return "AIDL空回复 tx=$txCode"
            }
            reply.readException()
            null
        } catch (t: Throwable) {
            "${t.javaClass.simpleName}: ${t.message ?: ""}".trim()
        } finally {
            reply.recycle()
            data.recycle()
        }
    }

    private fun invokeFeatureBytes(
        remote: IBinder,
        txCode: Int,
        writeArgs: (Parcel) -> Unit,
    ): Pair<ByteArray?, String?> {
        val data = Parcel.obtain()
        val reply = Parcel.obtain()
        return try {
            data.writeInterfaceToken(FEATURE_DESCRIPTOR)
            writeArgs(data)
            remote.transact(txCode, data, reply, 0)
            if (reply.dataSize() <= 0) {
                return Pair(null, "AIDL空回复 tx=$txCode")
            }
            reply.readException()
            Pair(reply.createByteArray(), null)
        } catch (t: Throwable) {
            Pair(null, "${t.javaClass.simpleName}: ${t.message ?: ""}".trim())
        } finally {
            reply.recycle()
            data.recycle()
        }
    }

    private fun invokeFeatureInt(
        remote: IBinder,
        txCode: Int,
        writeArgs: (Parcel) -> Unit,
    ): Pair<Int?, String?> {
        val data = Parcel.obtain()
        val reply = Parcel.obtain()
        return try {
            data.writeInterfaceToken(FEATURE_DESCRIPTOR)
            writeArgs(data)
            remote.transact(txCode, data, reply, 0)
            if (reply.dataSize() <= 0) {
                return Pair(null, "AIDL空回复 tx=$txCode")
            }
            reply.readException()
            Pair(reply.readInt(), null)
        } catch (t: Throwable) {
            Pair(null, "${t.javaClass.simpleName}: ${t.message ?: ""}".trim())
        } finally {
            reply.recycle()
            data.recycle()
        }
    }

    private fun handleRemoteGone(reason: String) {
        val shouldReconnect: Boolean
        val oldBinder: IBinder?
        val wasBoundRequested: Boolean
        synchronized(stateLock) {
            oldBinder = remoteBinder
            remoteBinder = null
            wasBoundRequested = bindRequested
            bindRequested = false
            callbacksRegistered = false
            isBound = false
            isAuthOk = false
            lastError = reason
            shouldReconnect = started && !serviceMissing
        }
        if (oldBinder != null) {
            try {
                oldBinder.unlinkToDeath(deathRecipient, 0)
            } catch (_: Throwable) {
            }
        }
        if (wasBoundRequested) {
            try {
                appContext.unbindService(serviceConnection)
            } catch (_: Throwable) {
            }
        }
        notifyStateChanged()
        if (shouldReconnect) {
            scheduleReconnect()
        } else {
            restoreJoinKeyIfNeeded()
        }
    }

    private fun scheduleReconnect() {
        val delay: Long
        synchronized(stateLock) {
            if (!started || serviceMissing) return
            delay = reconnectDelayMs
            reconnectDelayMs = (reconnectDelayMs * 2).coerceAtMost(RECONNECT_MAX_MS)
        }
        workerHandler.removeCallbacks(reconnectRunnable)
        workerHandler.postDelayed(reconnectRunnable, delay)
    }

    private fun dispatchIncoming(channel: String, bytes: ByteArray) {
        val packet = decodeIncomingBytes(channel, bytes)
        val now = System.currentTimeMillis()
        synchronized(stateLock) {
            receivedPacketCount += 1
            lastPacketType = "${packet.typeLabel}(${packet.dataType})"
            lastPacketHex = packet.hex
            lastPacketAtMs = now
        }
        listener.onAidlPacket(packet)
    }

    private fun notifyStateChanged() {
        listener.onAidlStateChanged(
            bound = isBound,
            authOk = isAuthOk,
            authLabel = authLabel,
            descriptor = serviceDescriptor,
            lastError = lastError,
        )
    }
}
