package com.daiz.daiz_launcher.filament

import android.app.ActivityManager
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.view.Choreographer
import android.view.Surface
import com.google.android.filament.Camera
import com.google.android.filament.Colors
import com.google.android.filament.Engine
import com.google.android.filament.Entity
import com.google.android.filament.EntityManager
import com.google.android.filament.IndirectLight
import com.google.android.filament.LightManager
import com.google.android.filament.Renderer
import com.google.android.filament.Scene
import com.google.android.filament.SwapChain
import com.google.android.filament.SwapChainFlags
import com.google.android.filament.View
import com.google.android.filament.Viewport
import com.google.android.filament.gltfio.AssetLoader
import com.google.android.filament.gltfio.FilamentAsset
import com.google.android.filament.gltfio.ResourceLoader
import com.google.android.filament.gltfio.UbershaderProvider
import com.google.android.filament.utils.Float3
import com.google.android.filament.utils.Manipulator
import com.google.android.filament.utils.Utils
import com.google.android.filament.utils.scale
import com.google.android.filament.utils.translation
import com.google.android.filament.utils.transpose
import io.flutter.FlutterInjector
import io.flutter.view.TextureRegistry
import java.io.File
import java.nio.ByteBuffer

enum class PerformanceTier(val scale: Float, val minFrameIntervalMs: Long, val idleSleepMs: Long) {
    LOW(0.55f, 33L, 500L),
    MEDIUM(0.75f, 22L, 1200L),
    HIGH(1.0f, 16L, 2500L);

    companion object {
        fun fromString(value: String?): PerformanceTier = when (value) {
            "low" -> LOW
            "high" -> HIGH
            else -> MEDIUM
        }
    }
}

/**
 * 基于 Google Filament 的透明背景 3D 渲染引擎，输出至 Flutter TextureRegistry。
 * 支持高/中/低三档性能调节、手势旋转时才唤醒帧循环（静止 0fps），以及离页后释放资源以适配 2GB 内存车机。
 */
class Car3dRenderer(
    private val context: Context,
    private val textureEntry: TextureRegistry.SurfaceTextureEntry
) : Choreographer.FrameCallback {

    companion object {
        private var utilsInitialized = false
        private const val TARGET_ASSET_PATH = "assets/models/tiguan_2014.glb"

        @Synchronized
        private fun ensureFilamentInitialized() {
            if (!utilsInitialized) {
                Utils.init()
                utilsInitialized = true
            }
        }
    }

    val textureId: Long get() = textureEntry.id()

    private val mainHandler = Handler(Looper.getMainLooper())
    private val choreographer = Choreographer.getInstance()

    private var engine: Engine? = null
    private var renderer: Renderer? = null
    private var scene: Scene? = null
    private var view: View? = null
    private var camera: Camera? = null
    private var swapChain: SwapChain? = null
    private var renderSurface: Surface? = null

    private var materialProvider: UbershaderProvider? = null
    private var assetLoader: AssetLoader? = null
    private var resourceLoader: ResourceLoader? = null
    private var asset: FilamentAsset? = null
    private var indirectLight: IndirectLight? = null

    @Entity private var sunLightEntity: Int = 0
    @Entity private var rimLightEntity: Int = 0

    private var manipulator: Manipulator? = null
    private val readyRenderables = IntArray(128)
    private val eyePos = DoubleArray(3)
    private val target = DoubleArray(3)
    private val upward = DoubleArray(3)

    private var logicalWidth = 800
    private var logicalHeight = 500
    private var devicePixelRatio = 1.0f
    private var renderWidth = 600
    private var renderHeight = 375

    private var performanceTier = PerformanceTier.MEDIUM
    private var autoRotateEnabled = false
    private var loadedSource = "none"
    private var activeUntilMs = 0L
    private var lastRenderedMs = 0L
    private var lastTickNanos = 0L
    private var frameLoopScheduled = false
    private var isPaused = false
    private var isDisposed = false
    private var is3dUnsupported = false
    private var unsupportedReason: String? = null
    private var selectedAssetPath: String = TARGET_ASSET_PATH
    private var customModelFilePath: String? = null

    private var lastTouchX = 0f
    private var lastTouchY = 0f

    private fun isOpenGlEs3Supported(): Boolean {
        return try {
            val am = context.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
            val reqGlEsVersion = am?.deviceConfigurationInfo?.reqGlEsVersion ?: 0x20000
            val major = (reqGlEsVersion ushr 16) and 0xffff
            major >= 3
        } catch (_: Throwable) {
            true
        }
    }

    fun initialize(
        width: Int,
        height: Int,
        dpr: Float,
        tierName: String?,
        autoRotate: Boolean,
        assetPath: String?,
        customPath: String?
    ): Map<String, Any> {
        logicalWidth = width.coerceAtLeast(120)
        logicalHeight = height.coerceAtLeast(120)
        devicePixelRatio = dpr.coerceIn(1.0f, 3.0f)
        performanceTier = PerformanceTier.fromString(tierName)
        autoRotateEnabled = autoRotate && performanceTier == PerformanceTier.HIGH
        selectedAssetPath = if (!assetPath.isNullOrBlank()) assetPath else TARGET_ASSET_PATH
        customModelFilePath = customPath

        if (!isOpenGlEs3Supported()) {
            is3dUnsupported = true
            unsupportedReason = "当前设备 GPU 仅支持 OpenGL ES 2.0，已切换 2D 兼容模式"
            loadedSource = "2d_fallback"
            return mapOf(
                "supported" to false,
                "loadedSource" to loadedSource,
                "reason" to (unsupportedReason ?: "")
            )
        }

        return try {
            ensureFilamentInitialized()
            ensureEngineCreated()
            updateSurfaceSize(forceRecreateSwapChain = true)
            loadActiveModel()
            wakeUp(2500L)

            mapOf(
                "supported" to true,
                "textureId" to textureId,
                "loadedSource" to loadedSource,
                "renderWidth" to renderWidth,
                "renderHeight" to renderHeight
            )
        } catch (t: Throwable) {
            is3dUnsupported = true
            unsupportedReason = "3D 渲染初始化失败，已切换 2D 兼容模式 (${t.javaClass.simpleName})"
            loadedSource = "2d_fallback"
            releaseGpuResources()
            mapOf(
                "supported" to false,
                "loadedSource" to loadedSource,
                "reason" to (unsupportedReason ?: "")
            )
        }
    }

    private fun ensureEngineCreated() {
        if (engine != null) return

        val eng = Engine.create()
        engine = eng
        renderer = eng.createRenderer().apply {
            clearOptions = clearOptions.apply {
                clear = true
                clearColor = doubleArrayOf(0.0, 0.0, 0.0, 0.0)
            }
        }
        scene = eng.createScene().apply {
            skybox = null
        }

        val camEntity = eng.entityManager.create()
        camera = eng.createCamera(camEntity).apply {
            setExposure(16f, 1f / 125f, 100f)
        }

        view = eng.createView().apply {
            scene = this@Car3dRenderer.scene
            camera = this@Car3dRenderer.camera
            blendMode = View.BlendMode.TRANSLUCENT
        }

        val provider = UbershaderProvider(eng)
        materialProvider = provider
        assetLoader = AssetLoader(eng, provider, EntityManager.get())
        resourceLoader = ResourceLoader(eng, true)

        // Studio spherical harmonics IBL (27 floats: 9 bands * RGB), zero external .ktx needed
        val shBands = floatArrayOf(
            0.55f, 0.62f, 0.72f,
            0.22f, 0.28f, 0.36f,
            -0.06f, -0.04f, 0.02f,
            0.08f, 0.08f, 0.10f,
            0.05f, 0.06f, 0.08f,
            -0.08f, -0.07f, -0.05f,
            0.10f, 0.11f, 0.13f,
            0.04f, 0.04f, 0.05f,
            0.06f, 0.07f, 0.09f
        )
        indirectLight = IndirectLight.Builder()
            .irradiance(3, shBands)
            .intensity(42_000f)
            .build(eng)
        scene?.indirectLight = indirectLight

        // Key sunlight
        sunLightEntity = EntityManager.get().create()
        val sunColor = Colors.cct(6_200f, null)
        LightManager.Builder(LightManager.Type.SUN)
            .color(sunColor[0], sunColor[1], sunColor[2])
            .intensity(105_000f)
            .direction(0.42f, -0.78f, -0.45f)
            .castShadows(false)
            .build(eng, sunLightEntity)
        scene?.addEntity(sunLightEntity)

        // Subtle cool rim light to highlight SUV body contours
        rimLightEntity = EntityManager.get().create()
        LightManager.Builder(LightManager.Type.DIRECTIONAL)
            .color(0.75f, 0.88f, 1.0f)
            .intensity(48_000f)
            .direction(-0.65f, -0.25f, 0.72f)
            .castShadows(false)
            .build(eng, rimLightEntity)
        scene?.addEntity(rimLightEntity)

        applyTierQuality()
    }

    private fun applyTierQuality() {
        val v = view ?: return
        when (performanceTier) {
            PerformanceTier.LOW -> {
                v.isPostProcessingEnabled = false
                v.isShadowingEnabled = false
                v.antiAliasing = View.AntiAliasing.NONE
                v.multiSampleAntiAliasingOptions = v.multiSampleAntiAliasingOptions.apply {
                    enabled = false
                }
                v.renderQuality = v.renderQuality.apply {
                    hdrColorBuffer = View.QualityLevel.LOW
                }
            }
            PerformanceTier.MEDIUM -> {
                v.isPostProcessingEnabled = true
                v.isShadowingEnabled = false
                v.antiAliasing = View.AntiAliasing.FXAA
                v.multiSampleAntiAliasingOptions = v.multiSampleAntiAliasingOptions.apply {
                    enabled = false
                }
                v.renderQuality = v.renderQuality.apply {
                    hdrColorBuffer = View.QualityLevel.LOW
                }
            }
            PerformanceTier.HIGH -> {
                v.isPostProcessingEnabled = true
                v.isShadowingEnabled = false
                v.antiAliasing = View.AntiAliasing.FXAA
                v.multiSampleAntiAliasingOptions = v.multiSampleAntiAliasingOptions.apply {
                    enabled = true
                    sampleCount = 2
                }
                v.renderQuality = v.renderQuality.apply {
                    hdrColorBuffer = View.QualityLevel.MEDIUM
                }
            }
        }
    }

    fun updateSettings(tierName: String?, autoRotate: Boolean) {
        val nextTier = PerformanceTier.fromString(tierName)
        val scaleChanged = nextTier != performanceTier
        performanceTier = nextTier
        autoRotateEnabled = autoRotate && performanceTier == PerformanceTier.HIGH
        if (engine != null) {
            applyTierQuality()
            if (scaleChanged) {
                updateSurfaceSize(forceRecreateSwapChain = true)
            }
            wakeUp(1500L)
        }
    }

    fun resize(width: Int, height: Int, dpr: Float) {
        val w = width.coerceAtLeast(120)
        val h = height.coerceAtLeast(120)
        val nextDpr = dpr.coerceIn(1.0f, 3.0f)
        if (w == logicalWidth && h == logicalHeight && nextDpr == devicePixelRatio) return
        logicalWidth = w
        logicalHeight = h
        devicePixelRatio = nextDpr
        if (engine != null) {
            updateSurfaceSize(forceRecreateSwapChain = true)
            wakeUp(1000L)
        }
    }

    private fun updateSurfaceSize(forceRecreateSwapChain: Boolean) {
        val eng = engine ?: return
        val maxW = if (performanceTier == PerformanceTier.HIGH) 1920 else 1280
        val maxH = if (performanceTier == PerformanceTier.HIGH) 1080 else 720
        val factor = devicePixelRatio * performanceTier.scale

        renderWidth = (logicalWidth * factor).toInt().coerceIn(160, maxW)
        renderHeight = (logicalHeight * factor).toInt().coerceIn(120, maxH)

        val surfaceTexture = textureEntry.surfaceTexture()
        surfaceTexture.setDefaultBufferSize(renderWidth, renderHeight)

        if (forceRecreateSwapChain || swapChain == null) {
            swapChain?.let {
                eng.destroySwapChain(it)
                eng.flushAndWait()
            }
            renderSurface?.release()
            val surface = Surface(surfaceTexture)
            renderSurface = surface
            swapChain = eng.createSwapChain(surface, SwapChainFlags.CONFIG_TRANSPARENT)
        }

        view?.viewport = Viewport(0, 0, renderWidth, renderHeight)
        if (manipulator == null) {
            manipulator = Manipulator.Builder()
                .targetPosition(0f, -0.08f, 0f)
                .orbitHomePosition(2.45f, 0.85f, 2.85f)
                .orbitSpeed(0.009f, 0.007f)
                .zoomSpeed(0.06f)
                .viewport(renderWidth, renderHeight)
                .build(Manipulator.Mode.ORBIT)
        } else {
            manipulator?.setViewport(renderWidth, renderHeight)
        }

        val aspect = renderWidth.toDouble() / renderHeight.toDouble().coerceAtLeast(1.0)
        camera?.setLensProjection(30.0, aspect, 0.05, 100.0)
    }

    fun loadModel(
        assetPath: String? = selectedAssetPath,
        customPath: String? = customModelFilePath
    ): Map<String, Any> {
        selectedAssetPath = if (!assetPath.isNullOrBlank()) assetPath else TARGET_ASSET_PATH
        customModelFilePath = customPath
        if (is3dUnsupported) {
            loadedSource = "2d_fallback"
            return mapOf("loadedSource" to loadedSource)
        }
        if (isPaused && engine == null) {
            val expectedSource = when {
                !customPath.isNullOrBlank() && File(customPath).exists() -> "custom_file"
                else -> selectedAssetPath.substringAfterLast('/')
            }
            loadedSource = expectedSource
            return mapOf("loadedSource" to loadedSource)
        }
        return try {
            if (engine == null) {
                ensureEngineCreated()
                updateSurfaceSize(forceRecreateSwapChain = true)
            }
            loadActiveModel()
            resetCamera()
            wakeUp(2500L)
            mapOf("loadedSource" to loadedSource)
        } catch (_: Throwable) {
            is3dUnsupported = true
            loadedSource = "2d_fallback"
            releaseGpuResources()
            mapOf("loadedSource" to loadedSource)
        }
    }

    private fun loadActiveModel() {
        val loader = assetLoader ?: return
        val resLoader = resourceLoader ?: return
        destroyActiveAsset()

        val buffer: ByteBuffer
        val custom = customModelFilePath
        if (!custom.isNullOrBlank() && File(custom).exists()) {
            val bytes = File(custom).readBytes()
            buffer = ByteBuffer.allocateDirect(bytes.size).put(bytes)
            buffer.flip()
            loadedSource = "custom_file"
        } else {
            val primaryBytes = tryOpenFlutterAssetBytes(selectedAssetPath)
            val fallbackBytes = if (primaryBytes == null && selectedAssetPath != TARGET_ASSET_PATH) {
                tryOpenFlutterAssetBytes(TARGET_ASSET_PATH)
            } else {
                null
            }
            val assetBytes = primaryBytes ?: fallbackBytes
            if (assetBytes != null) {
                buffer = ByteBuffer.allocateDirect(assetBytes.size).put(assetBytes)
                buffer.flip()
                loadedSource = (if (primaryBytes != null) selectedAssetPath else TARGET_ASSET_PATH)
                    .substringAfterLast('/')
            } else {
                buffer = ProceduralSuvGlb.buildDemoSuvGlb()
                loadedSource = "demo_suv"
            }
        }

        val created = loader.createAsset(buffer) ?: return
        asset = created
        resLoader.asyncBeginLoad(created)
        created.releaseSourceData()
        fitAssetToUnitCube(created)
    }

    private fun tryOpenFlutterAssetBytes(assetPath: String): ByteArray? {
        return try {
            val lookupKey = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset(assetPath)
            context.assets.open(lookupKey).use { it.readBytes() }
        } catch (_: Throwable) {
            null
        }
    }

    private fun fitAssetToUnitCube(filamentAsset: FilamentAsset) {
        val eng = engine ?: return
        val tm = eng.transformManager
        val centerArr = filamentAsset.boundingBox.center
        val halfArr = filamentAsset.boundingBox.halfExtent
        val maxHalf = maxOf(halfArr[0], halfArr[1], halfArr[2]).coerceAtLeast(0.001f)
        val maxExtent = 2.0f * maxHalf
        val scaleFactor = 2.25f / maxExtent

        val center = Float3(centerArr[0], centerArr[1], centerArr[2])
        // Built-in 2014 Tiguan model faces -Z; rotate 180° around Y (det = +1) so front faces +Z camera.
        val scaleVec = if (loadedSource == "tiguan_2014.glb") {
            Float3(-scaleFactor, scaleFactor, -scaleFactor)
        } else {
            Float3(scaleFactor)
        }
        val transform = scale(scaleVec) * translation(-center)
        tm.setTransform(tm.getInstance(filamentAsset.root), transpose(transform).toFloatArray())
    }

    private fun destroyActiveAsset() {
        resourceLoader?.asyncCancelLoad()
        resourceLoader?.evictResourceData()
        asset?.let { current ->
            scene?.removeEntities(current.entities)
            assetLoader?.destroyAsset(current)
            asset = null
        }
    }

    fun onOrbitStart(normX: Float, normY: Float) {
        val px = (normX * renderWidth).toInt()
        val py = (normY * renderHeight).toInt()
        lastTouchX = normX
        lastTouchY = normY
        manipulator?.grabBegin(px, py, false)
        wakeUp(performanceTier.idleSleepMs)
    }

    fun onOrbitUpdate(normX: Float, normY: Float) {
        val px = (normX * renderWidth).toInt()
        val py = (normY * renderHeight).toInt()
        lastTouchX = normX
        lastTouchY = normY
        manipulator?.grabUpdate(px, py)
        wakeUp(performanceTier.idleSleepMs)
    }

    fun onOrbitEnd() {
        manipulator?.grabEnd()
        wakeUp(performanceTier.idleSleepMs)
    }

    fun onZoom(delta: Float) {
        val px = (lastTouchX * renderWidth).toInt()
        val py = (lastTouchY * renderHeight).toInt()
        manipulator?.scroll(px, py, delta)
        wakeUp(performanceTier.idleSleepMs)
    }

    fun resetCamera() {
        manipulator?.let { it.jumpToBookmark(it.homeBookmark) }
        wakeUp(performanceTier.idleSleepMs)
    }

    fun onPageVisibilityChanged(visible: Boolean) {
        if (isDisposed || is3dUnsupported) return
        if (visible) {
            isPaused = false
            try {
                if (engine == null) {
                    ensureEngineCreated()
                    updateSurfaceSize(forceRecreateSwapChain = true)
                    loadActiveModel()
                } else if (swapChain == null) {
                    updateSurfaceSize(forceRecreateSwapChain = true)
                }
                wakeUp(2000L)
            } catch (_: Throwable) {
                is3dUnsupported = true
                loadedSource = "2d_fallback"
                releaseGpuResources()
            }
        } else {
            isPaused = true
            stopFrameLoop()
            if (performanceTier == PerformanceTier.LOW) {
                // 低档性能模式：离开主页立刻销毁 GPU 引擎与纹理，释放全部 3D 内存给高德/系统
                releaseGpuResources()
            } else {
                // 中/高档：先销毁 SwapChain 并 flush，保留轻量化内存或等待后台回收
                engine?.let { eng ->
                    swapChain?.let { sc ->
                        eng.destroySwapChain(sc)
                        eng.flushAndWait()
                    }
                    swapChain = null
                }
                renderSurface?.release()
                renderSurface = null
            }
        }
    }

    fun onAppBackgrounded() {
        isPaused = true
        stopFrameLoop()
        if (performanceTier != PerformanceTier.HIGH) {
            releaseGpuResources()
        }
    }

    private fun wakeUp(durationMs: Long) {
        if (isDisposed || isPaused) return
        val now = System.currentTimeMillis()
        activeUntilMs = maxOf(activeUntilMs, now + durationMs)
        if (!frameLoopScheduled) {
            frameLoopScheduled = true
            lastTickNanos = 0L
            choreographer.postFrameCallback(this)
        }
    }

    private fun stopFrameLoop() {
        if (frameLoopScheduled) {
            choreographer.removeFrameCallback(this)
            frameLoopScheduled = false
        }
    }

    override fun doFrame(frameTimeNanos: Long) {
        frameLoopScheduled = false
        if (isDisposed || isPaused) return

        val nowMs = System.currentTimeMillis()
        val elapsedSinceLastRender = nowMs - lastRenderedMs
        if (elapsedSinceLastRender < performanceTier.minFrameIntervalMs) {
            frameLoopScheduled = true
            choreographer.postFrameCallback(this)
            return
        }

        val dtSeconds = if (lastTickNanos == 0L) 0.016f else ((frameTimeNanos - lastTickNanos) / 1_000_000_000.0).toFloat().coerceIn(0.001f, 0.05f)
        lastTickNanos = frameTimeNanos

        if (autoRotateEnabled && performanceTier == PerformanceTier.HIGH) {
            // 仅高档开启柔和自转展示
            manipulator?.grabBegin(renderWidth / 2, renderHeight / 2, false)
            manipulator?.grabUpdate((renderWidth / 2) + 1, renderHeight / 2)
            manipulator?.grabEnd()
        }

        renderFrame(frameTimeNanos, dtSeconds)
        lastRenderedMs = nowMs

        val stillLoading = (resourceLoader?.asyncGetLoadProgress() ?: 1.0f) < 1.0f
        if (stillLoading || autoRotateEnabled || nowMs < activeUntilMs) {
            frameLoopScheduled = true
            choreographer.postFrameCallback(this)
        }
    }

    private fun renderFrame(frameTimeNanos: Long, dtSeconds: Float) {
        val eng = engine ?: return
        val r = renderer ?: return
        val sc = swapChain ?: return
        val v = view ?: return
        val cam = camera ?: return

        resourceLoader?.asyncUpdateLoad()
        assetLoader?.gc()
        asset?.let { populateScene(it) }

        manipulator?.let { cm ->
            cm.update(dtSeconds)
            cm.getLookAt(eyePos, target, upward)
            cam.lookAt(
                eyePos[0], eyePos[1], eyePos[2],
                target[0], target[1], target[2],
                upward[0], upward[1], upward[2]
            )
        }

        if (r.beginFrame(sc, frameTimeNanos)) {
            r.render(v)
            r.endFrame()
        }
    }

    private fun populateScene(filamentAsset: FilamentAsset) {
        val sc = scene ?: return
        var count: Int
        while (true) {
            count = filamentAsset.popRenderables(readyRenderables)
            if (count == 0) break
            sc.addEntities(readyRenderables.take(count).toIntArray())
        }
        sc.addEntities(filamentAsset.lightEntities)
    }

    fun releaseGpuResources() {
        stopFrameLoop()
        val eng = engine ?: return

        destroyActiveAsset()
        assetLoader?.destroy()
        assetLoader = null
        materialProvider?.destroyMaterials()
        materialProvider?.destroy()
        materialProvider = null
        resourceLoader?.destroy()
        resourceLoader = null

        indirectLight?.let {
            eng.destroyIndirectLight(it)
            indirectLight = null
        }

        if (sunLightEntity != 0) {
            scene?.removeEntities(intArrayOf(sunLightEntity))
            eng.destroyEntity(sunLightEntity)
            EntityManager.get().destroy(sunLightEntity)
            sunLightEntity = 0
        }
        if (rimLightEntity != 0) {
            scene?.removeEntities(intArrayOf(rimLightEntity))
            eng.destroyEntity(rimLightEntity)
            EntityManager.get().destroy(rimLightEntity)
            rimLightEntity = 0
        }

        swapChain?.let {
            eng.destroySwapChain(it)
            eng.flushAndWait()
            swapChain = null
        }
        renderSurface?.release()
        renderSurface = null

        renderer?.let { eng.destroyRenderer(it) }
        renderer = null
        view?.let { eng.destroyView(it) }
        view = null
        scene?.let { eng.destroyScene(it) }
        scene = null
        camera?.let { cam ->
            val camEntity = cam.entity
            eng.destroyCameraComponent(camEntity)
            EntityManager.get().destroy(camEntity)
        }
        camera = null

        eng.destroy()
        engine = null
    }

    fun dispose() {
        if (isDisposed) return
        isDisposed = true
        mainHandler.removeCallbacksAndMessages(null)
        releaseGpuResources()
        textureEntry.release()
    }
}
