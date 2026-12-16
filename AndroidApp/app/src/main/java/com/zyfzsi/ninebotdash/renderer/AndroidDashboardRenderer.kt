// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.renderer

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Typeface
import com.zyfzsi.ninebotdash.core.hottheme.AnyThemeDescriptor
import com.zyfzsi.ninebotdash.core.hottheme.ThemeSelection
import com.zyfzsi.ninebotdash.core.stream.NinebotDashboardModel
import com.zyfzsi.ninebotdash.core.telemetry.CustomWallpaperConfig
import com.zyfzsi.ninebotdash.core.telemetry.DashboardTheme
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySnapshot
import com.zyfzsi.ninebotdash.renderer.generated.NitroEffectContext
import com.zyfzsi.ninebotdash.renderer.generated.NitroOverlayFXState
import com.zyfzsi.ninebotdash.renderer.generated.PowerFXState
import com.zyfzsi.ninebotdash.renderer.generated.ReactiveThemeState
import com.zyfzsi.ninebotdash.renderer.generated.defaultNitroEffectIsFullyOpaque
import com.zyfzsi.ninebotdash.renderer.generated.dispatchGeneratedNitroEffect
import com.zyfzsi.ninebotdash.renderer.generated.dispatchGeneratedTheme
import com.zyfzsi.ninebotdash.renderer.generated.drawDefaultNitroEffect
import com.zyfzsi.ninebotdash.renderer.generated.drawKeepoutDebugOverlay
import com.zyfzsi.ninebotdash.renderer.generated.drawWeatherAlertBanner
import com.zyfzsi.ninebotdash.renderer.generated.isNitroOverlayFXVisible
import com.zyfzsi.ninebotdash.renderer.generated.makeNitroEffectContext
import com.zyfzsi.ninebotdash.renderer.generated.shouldSkipBaseThemeForNitro
import com.zyfzsi.ninebotdash.renderer.generated.stepNitroOverlayFX
import com.zyfzsi.ninebotdash.renderer.hottheme.AndroidHotThemeStore
import com.zyfzsi.ninebotdash.renderer.hottheme.FluxRuntime
import java.io.ByteArrayOutputStream
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Optional per-renderer Nitro effect override (defaults to `null`, which dispatches each theme's
 * declared `// nitroEntry:` or falls back to the built-in default Nitro effect).
 */
data class NitroEffectOverride(
    val opaqueTakeover: Boolean = false,
    val draw: (DashCanvas, NitroEffectContext) -> Unit
)

/**
 * Multi-resolution ARGB_8888 renderer dispatching all 10 cross-platform themes synced
 * from `Sources/NinebotDashCore/Themes/`.
 *
 * Reactive themes draw natively at `screenProfile.width x screenProfile.height` (zero letterboxing);
 * unmigrated legacy themes automatically receive a crisp vector AspectFit viewport transform.
 */
class AndroidDashboardRenderer(
    private val appContext: Context? = null,
    spriteCacheByteLimit: Int = DEFAULT_SPRITE_CACHE_BYTE_LIMIT,
    var hotThemeStore: AndroidHotThemeStore? = null
) {
    companion object {
        const val WIDTH = 848
        const val HEIGHT = 480
        /**
         * Default decoded sprite LRU cache budget per renderer (28 MiB fits all 3 tiers + blink states
         * of the heaviest Live2D theme without thrashing, while evicting older themes on switch).
         */
        const val DEFAULT_SPRITE_CACHE_BYTE_LIMIT = 28 * 1024 * 1024
        private const val THEME_ASSETS_ROOT = "themes"
    }

    private val spriteByteLimit = max(1, spriteCacheByteLimit)
    private val powerFX = PowerFXState()
    private val reactiveFX = ReactiveThemeState()
    private val nitroFX = NitroOverlayFXState()
    var nitroEffectOverride: NitroEffectOverride? = null
    @Volatile
    private var dynamicMapBackdrop: Bitmap? = null
    private data class BoundWallpaper(
        val themeId: String,
        val bitmap: Bitmap,
        val config: CustomWallpaperConfig
    )
    @Volatile
    private var activeWallpaper: BoundWallpaper? = null
    private val spriteCache = LinkedHashMap<String, Bitmap>(32, 0.75f, true)
    private var spriteCacheBytes: Int = 0
    private var spriteAssetIndex: Map<String, String>? = null
    private val missingSprites = HashSet<String>()
    private var bitmap: Bitmap = Bitmap.createBitmap(WIDTH, HEIGHT, Bitmap.Config.ARGB_8888)
    private var rawCanvas: Canvas = Canvas(bitmap)
    private var mechaTypefaceLoaded: Boolean = false
    private var mechaTypeface: Typeface? = null
    private val dashCanvas = AndroidDashCanvas(
        canvas = rawCanvas,
        screen = DashScreenProfile.FIVE_INCH,
        imageProvider = { name -> loadSprite(name) },
        typefaceProvider = { design -> loadTypeface(design) }
    )
    private val jpegBuffer = ByteArrayOutputStream(65_536)

    private fun loadTypeface(design: DashFontDesign): Typeface? {
        if (design != DashFontDesign.MECHA) return null
        if (mechaTypefaceLoaded) return mechaTypeface
        mechaTypefaceLoaded = true
        val assets = appContext?.assets ?: return null
        mechaTypeface = runCatching {
            Typeface.createFromAsset(assets, "$THEME_ASSETS_ROOT/fonts/ChakraPetch-Bold.ttf")
        }.getOrNull()
        return mechaTypeface
    }

    val spriteCacheByteCount: Int
        get() = spriteCacheBytes

    val spriteCacheEntryCount: Int
        get() = spriteCache.size

    fun clearSpriteCache() {
        spriteCache.clear()
        spriteCacheBytes = 0
        missingSprites.clear()
    }

    fun evictHotThemeSprites(installId: String) {
        val prefix = "__hot__/$installId/"
        val it = spriteCache.entries.iterator()
        while (it.hasNext()) {
            val e = it.next()
            if (e.key.startsWith(prefix)) {
                spriteCacheBytes = max(0, spriteCacheBytes - estimateBitmapBytes(e.value))
                it.remove()
            }
        }
        missingSprites.removeAll { it.startsWith(prefix) }
    }

    fun setDynamicMapBackdrop(bitmap: Bitmap?) {
        dynamicMapBackdrop = bitmap
    }

    /**
     * Thread-safely binds a single active static custom wallpaper for [theme].
     * Retains at most one decoded wallpaper Bitmap in memory and validates theme identity per frame
     * so switching themes never flashes a previous theme's wallpaper.
     */
    fun setCustomWallpaper(
        bitmap: Bitmap?,
        theme: DashboardTheme?,
        config: CustomWallpaperConfig = CustomWallpaperConfig()
    ) {
        setCustomWallpaper(
            bitmap = bitmap,
            themeId = theme?.rawValue,
            supportsCustomWallpaper = theme?.capabilities?.supportsCustomWallpaper == true,
            config = config
        )
    }

    fun setCustomWallpaper(
        bitmap: Bitmap?,
        themeId: String?,
        supportsCustomWallpaper: Boolean,
        config: CustomWallpaperConfig = CustomWallpaperConfig()
    ) {
        val safeConfig = config.clamped()
        activeWallpaper = if (bitmap != null && !bitmap.isRecycled && themeId != null && supportsCustomWallpaper) {
            BoundWallpaper(themeId = themeId, bitmap = bitmap, config = safeConfig)
        } else {
            null
        }
    }

    private fun estimateBitmapBytes(bmp: Bitmap): Int {
        val alloc = runCatching { bmp.allocationByteCount }.getOrDefault(0)
        val dimBytes = bmp.width.toLong() * bmp.height.toLong() * 4L
        val best = max(alloc.toLong(), dimBytes).coerceAtMost(Int.MAX_VALUE.toLong()).toInt()
        return max(1, best)
    }

    private fun buildSpriteAssetIndex(): Map<String, String> {
        val assets = appContext?.assets ?: return emptyMap()
        val index = HashMap<String, String>()
        fun scanDir(dir: String, depth: Int) {
            val entries = runCatching { assets.list(dir) }.getOrNull() ?: return
            for (entry in entries) {
                val full = "$dir/$entry"
                if (entry.endsWith(".png", ignoreCase = true)) {
                    val key = entry.substring(0, entry.length - 4)
                    if (!index.containsKey(key)) {
                        index[key] = full
                    }
                } else if (depth < 2 && !entry.contains('.')) {
                    scanDir(full, depth + 1)
                }
            }
        }
        scanDir(THEME_ASSETS_ROOT, 0)
        return index
    }

    private fun cacheSprite(name: String, decoded: Bitmap) {
        val prev = spriteCache.remove(name)
        if (prev != null) {
            spriteCacheBytes = max(0, spriteCacheBytes - estimateBitmapBytes(prev))
        }
        val bytes = estimateBitmapBytes(decoded)
        spriteCache[name] = decoded
        spriteCacheBytes += bytes

        while (spriteCacheBytes > spriteByteLimit && spriteCache.size > 1) {
            val iterator = spriteCache.entries.iterator()
            if (!iterator.hasNext()) break
            val eldest = iterator.next()
            if (eldest.key == name) {
                if (!iterator.hasNext()) break
                val nextEldest = iterator.next()
                iterator.remove()
                spriteCacheBytes = max(0, spriteCacheBytes - estimateBitmapBytes(nextEldest.value))
            } else {
                iterator.remove()
                spriteCacheBytes = max(0, spriteCacheBytes - estimateBitmapBytes(eldest.value))
            }
        }
    }

    private fun loadSprite(name: String): Bitmap? {
        if (name == "__nav_map_backdrop") return dynamicMapBackdrop
        spriteCache[name]?.let { return it }
        if (missingSprites.contains(name)) return null
        if (name.startsWith("__hot__/")) {
            val file = hotThemeStore?.resolveAssetFile(name)
            val decoded = file?.let { f ->
                runCatching { BitmapFactory.decodeFile(f.absolutePath) }.getOrNull()
            }
            if (decoded != null) {
                cacheSprite(name, decoded)
                return decoded
            }
            if (missingSprites.size > 256) missingSprites.clear()
            missingSprites.add(name)
            return null
        }
        val assets = appContext?.assets ?: return null
        val index = spriteAssetIndex ?: buildSpriteAssetIndex().also { spriteAssetIndex = it }
        val assetPath = index[name] ?: "$THEME_ASSETS_ROOT/$name.png"
        val decoded = runCatching {
            assets.open(assetPath).use { stream -> BitmapFactory.decodeStream(stream) }
        }.getOrNull()
        if (decoded != null) {
            cacheSprite(name, decoded)
            return decoded
        }
        if (missingSprites.size > 256) {
            missingSprites.clear()
        }
        missingSprites.add(name)
        return null
    }

    private fun ensureBitmapSize(targetW: Int, targetH: Int) {
        if (bitmap.width != targetW || bitmap.height != targetH) {
            bitmap = Bitmap.createBitmap(targetW, targetH, Bitmap.Config.ARGB_8888)
            rawCanvas = Canvas(bitmap)
        }
    }

    /**
     * Renders [snapshot] with [theme] into the internal ARGB_8888 bitmap matching [screenProfile].
     * Callers must finish reading/copying/blitting before the next call to [renderFrame].
     */
    fun renderFrame(
        snapshot: TelemetrySnapshot,
        theme: DashboardTheme,
        screenProfile: DashScreenProfile = DashScreenProfile.FIVE_INCH,
        drawKeepoutGuides: Boolean = false
    ): Bitmap {
        val logicalW = max(64, screenProfile.width.roundToInt())
        val logicalH = max(64, screenProfile.height.roundToInt())
        val renderW = screenProfile.backingPixelWidth
        val renderH = screenProfile.backingPixelHeight
        ensureBitmapSize(renderW, renderH)

        rawCanvas.drawColor(Color.BLACK)
        val scaleX = (renderW.toDouble() / max(1.0, screenProfile.width)).toFloat()
        val scaleY = (renderH.toDouble() / max(1.0, screenProfile.height)).toFloat()
        rawCanvas.save()
        if (scaleX != 1f || scaleY != 1f) {
            rawCanvas.scale(scaleX, scaleY)
        }
        val boundWp = activeWallpaper?.takeIf {
            theme.capabilities.supportsCustomWallpaper &&
                it.themeId == theme.rawValue &&
                it.config.isEnabled &&
                !it.bitmap.isRecycled
        }
        val wallpaperSnapshot = if (boundWp != null) {
            if (snapshot.wallpaper.hasWallpaper) {
                snapshot
            } else {
                snapshot.copy(wallpaper = boundWp.config.toPresentation(hasImage = true))
            }
        } else if (snapshot.wallpaper.hasWallpaper) {
            snapshot.copy(wallpaper = snapshot.wallpaper.copy(hasWallpaper = false))
        } else {
            snapshot
        }
        val effectiveSnapshot = wallpaperSnapshot.withDashboardSpeedLimit()
        dashCanvas.bind(
            newCanvas = rawCanvas,
            newScreen = screenProfile,
            wallpaperBitmap = boundWp?.bitmap,
            wallpaperConfig = boundWp?.config
        )

        stepNitroOverlayFX(nitroFX, wallpaperSnapshot, theme.rawValue)
        val override = nitroEffectOverride
        val nitroFullyOpaque = if (override != null) {
            override.opaqueTakeover && defaultNitroEffectIsFullyOpaque(nitroFX)
        } else {
            shouldSkipBaseThemeForNitro(theme, nitroFX)
        }
        if (!nitroFullyOpaque) {
            val needsZeehoViewport = screenProfile.id == DashScreenProfile.ZEEHO_SIX_TWO_INCH.id
            val needsLegacyViewport = !needsZeehoViewport && !theme.capabilities.isReactiveLayout && (logicalW != WIDTH || logicalH != HEIGHT)
            if (needsZeehoViewport) {
                // Render themes in their native 16:9 reference coordinate space (848x480 with 48px top bar
                // cropped away since ZEEHO 6.2" draws its own native top/bottom bars outside the 1024x480
                // video window), then isotropically vector-scale the 848x432 active workspace to 942x480
                // centered inside 1024x480. Preserves exact 1:1 proportions without editing theme layouts.
                val srcW = WIDTH.toDouble()
                val srcH = HEIGHT.toDouble()
                val cropTop = 48.0
                val activeH = srcH - cropTop
                val s = kotlin.math.min(logicalW.toDouble() / srcW, logicalH.toDouble() / activeH)
                val fitW = srcW * s
                val fitH = activeH * s
                val dx = (logicalW.toDouble() - fitW) * 0.5
                val dy = (logicalH.toDouble() - fitH) * 0.5
                val virtualProfile = DashScreenProfile(
                    id = screenProfile.id,
                    displayName = screenProfile.displayName,
                    width = srcW,
                    height = srcH,
                    physicalInches = screenProfile.physicalInches,
                    topInset = cropTop,
                    floatingAnchor = KeepoutAnchor.NONE,
                    floatingKeepout = null,
                    brand = screenProfile.brand,
                    screenSize = screenProfile.screenSize
                )
                dashCanvas.save()
                dashCanvas.clipRect(DashRect(dx, dy, fitW, fitH))
                dashCanvas.translate(dx, dy - cropTop * s)
                dashCanvas.scale(s, s)
                dashCanvas.screen = virtualProfile
            } else if (needsLegacyViewport) {
                val fit = NinebotDashboardModel.aspectFitRect(WIDTH, HEIGHT, logicalW, logicalH)
                val s = fit.width.toDouble() / WIDTH.toDouble()
                dashCanvas.save()
                dashCanvas.clipRect(DashRect(fit.x.toDouble(), fit.y.toDouble(), fit.width.toDouble(), fit.height.toDouble()))
                dashCanvas.translate(fit.x.toDouble(), fit.y.toDouble())
                dashCanvas.scale(s, s)
                dashCanvas.screen = DashScreenProfile.FIVE_INCH
            }

            dispatchGeneratedTheme(theme, dashCanvas, powerFX, reactiveFX, effectiveSnapshot)
            // Shared rain alert strip on top of every theme (Spec §3.4).
            drawWeatherAlertBanner(dashCanvas, effectiveSnapshot)

            if (needsZeehoViewport || needsLegacyViewport) {
                dashCanvas.restore()
                dashCanvas.screen = screenProfile
            }
        }

        // Full-bleed Nitro Boost dispatch: theme-declared `nitroEntry` (or explicit override) -> built-in default.
        if (override != null) {
            if (isNitroOverlayFXVisible(nitroFX)) {
                val nitroCtx = makeNitroEffectContext(
                    canvas = dashCanvas,
                    nitroFX = nitroFX,
                    powerFX = powerFX,
                    reactiveFX = reactiveFX,
                    s = effectiveSnapshot,
                    isLightTheme = theme.isLightAppearance
                )
                override.draw(dashCanvas, nitroCtx)
            }
        } else {
            dispatchGeneratedNitroEffect(theme, dashCanvas, nitroFX, powerFX, reactiveFX, effectiveSnapshot)
        }

        if (drawKeepoutGuides) {
            drawKeepoutDebugOverlay(dashCanvas)
        }
        rawCanvas.restore()
        return bitmap
    }

    /**
     * Renders into a freshly allocated Bitmap matching [screenProfile] (safe for independent ownership / snapshots).
     */
    fun renderFrame(
        snapshot: TelemetrySnapshot,
        selection: ThemeSelection,
        screenProfile: DashScreenProfile = DashScreenProfile.FIVE_INCH,
        drawKeepoutGuides: Boolean = false
    ): Bitmap = when (selection) {
        is ThemeSelection.Builtin -> renderFrame(snapshot, selection.theme, screenProfile, drawKeepoutGuides)
        is ThemeSelection.Hot -> renderHotFrame(snapshot, selection.installId, screenProfile, drawKeepoutGuides)
    }

    private fun renderHotFrame(
        snapshot: TelemetrySnapshot,
        installId: String,
        screenProfile: DashScreenProfile,
        drawKeepoutGuides: Boolean
    ): Bitmap {
        val store = hotThemeStore
        val installed = store?.installedTheme(installId)
            ?: return renderFrame(snapshot, DashboardTheme.CYBER_SPORT, screenProfile, drawKeepoutGuides)
        val desc = AnyThemeDescriptor.fromHot(installed)
        val logicalW = max(64, screenProfile.width.roundToInt())
        val logicalH = max(64, screenProfile.height.roundToInt())
        val renderW = screenProfile.backingPixelWidth
        val renderH = screenProfile.backingPixelHeight
        ensureBitmapSize(renderW, renderH)

        rawCanvas.drawColor(Color.BLACK)
        val scaleX = (renderW.toDouble() / max(1.0, screenProfile.width)).toFloat()
        val scaleY = (renderH.toDouble() / max(1.0, screenProfile.height)).toFloat()
        rawCanvas.save()
        if (scaleX != 1f || scaleY != 1f) {
            rawCanvas.scale(scaleX, scaleY)
        }
        val boundWp = activeWallpaper?.takeIf {
            desc.capabilities.supportsCustomWallpaper &&
                it.themeId == installId &&
                it.config.isEnabled &&
                !it.bitmap.isRecycled
        }
        val wallpaperSnapshot = if (boundWp != null) {
            if (snapshot.wallpaper.hasWallpaper) snapshot
            else snapshot.copy(wallpaper = boundWp.config.toPresentation(hasImage = true))
        } else if (snapshot.wallpaper.hasWallpaper) {
            snapshot.copy(wallpaper = snapshot.wallpaper.copy(hasWallpaper = false))
        } else {
            snapshot
        }
        val effectiveSnapshot = wallpaperSnapshot.withDashboardSpeedLimit()
        dashCanvas.bind(
            newCanvas = rawCanvas,
            newScreen = screenProfile,
            wallpaperBitmap = boundWp?.bitmap,
            wallpaperConfig = boundWp?.config
        )

        stepNitroOverlayFX(nitroFX, wallpaperSnapshot, installId)
        val override = nitroEffectOverride
        val nitroFullyOpaque = when {
            override != null -> override.opaqueTakeover && defaultNitroEffectIsFullyOpaque(nitroFX)
            !desc.capabilities.hasCustomNitroEffect -> defaultNitroEffectIsFullyOpaque(nitroFX)
            else -> desc.capabilities.nitroOpaqueTakeover && defaultNitroEffectIsFullyOpaque(nitroFX)
        }
        val instance = store.executable(installId)
        if (!nitroFullyOpaque) {
            val needsZeehoViewport = screenProfile.id == DashScreenProfile.ZEEHO_SIX_TWO_INCH.id
            val needsLegacyViewport = !needsZeehoViewport && !desc.capabilities.isReactiveLayout && (logicalW != WIDTH || logicalH != HEIGHT)
            if (needsZeehoViewport) {
                val srcW = WIDTH.toDouble()
                val srcH = HEIGHT.toDouble()
                val cropTop = 48.0
                val activeH = srcH - cropTop
                val s = kotlin.math.min(logicalW.toDouble() / srcW, logicalH.toDouble() / activeH)
                val fitW = srcW * s
                val fitH = activeH * s
                val dx = (logicalW.toDouble() - fitW) * 0.5
                val dy = (logicalH.toDouble() - fitH) * 0.5
                val virtualProfile = DashScreenProfile(
                    id = screenProfile.id, displayName = screenProfile.displayName,
                    width = srcW, height = srcH, physicalInches = screenProfile.physicalInches,
                    topInset = cropTop, floatingAnchor = KeepoutAnchor.NONE, floatingKeepout = null,
                    brand = screenProfile.brand, screenSize = screenProfile.screenSize
                )
                dashCanvas.save()
                dashCanvas.clipRect(DashRect(dx, dy, fitW, fitH))
                dashCanvas.translate(dx, dy - cropTop * s)
                dashCanvas.scale(s, s)
                dashCanvas.screen = virtualProfile
            } else if (needsLegacyViewport) {
                val fit = NinebotDashboardModel.aspectFitRect(WIDTH, HEIGHT, logicalW, logicalH)
                val s = fit.width.toDouble() / WIDTH.toDouble()
                dashCanvas.save()
                dashCanvas.clipRect(DashRect(fit.x.toDouble(), fit.y.toDouble(), fit.width.toDouble(), fit.height.toDouble()))
                dashCanvas.translate(fit.x.toDouble(), fit.y.toDouble())
                dashCanvas.scale(s, s)
                dashCanvas.screen = DashScreenProfile.FIVE_INCH
            }

            if (instance != null) {
                val err = FluxRuntime.renderTheme(instance, installId, dashCanvas, powerFX, reactiveFX, effectiveSnapshot)
                if (err != null) store.recordRuntimeError(installId, err.message)
            } else {
                FluxRuntime.drawFailSafeSpeedHUD(dashCanvas, effectiveSnapshot, store.lastRuntimeError(installId) ?: "主题加载失败")
            }
            drawWeatherAlertBanner(dashCanvas, effectiveSnapshot)

            if (needsZeehoViewport || needsLegacyViewport) {
                dashCanvas.restore()
                dashCanvas.screen = screenProfile
            }
        }

        if (override != null) {
            if (isNitroOverlayFXVisible(nitroFX)) {
                val nitroCtx = makeNitroEffectContext(dashCanvas, nitroFX, powerFX, reactiveFX, effectiveSnapshot, desc.isLightAppearance)
                override.draw(dashCanvas, nitroCtx)
            }
        } else if (isNitroOverlayFXVisible(nitroFX)) {
            val nitroCtx = makeNitroEffectContext(dashCanvas, nitroFX, powerFX, reactiveFX, effectiveSnapshot, desc.isLightAppearance)
            if (desc.capabilities.hasCustomNitroEffect && instance != null) {
                val err = FluxRuntime.renderNitro(instance, installId, dashCanvas, nitroCtx)
                if (err != null) store.recordRuntimeError(installId, err.message)
            } else {
                drawDefaultNitroEffect(dashCanvas, nitroCtx)
            }
        }

        if (drawKeepoutGuides) {
            drawKeepoutDebugOverlay(dashCanvas)
        }
        rawCanvas.restore()
        return bitmap
    }

    fun renderStandaloneBitmap(
        snapshot: TelemetrySnapshot,
        selection: ThemeSelection,
        screenProfile: DashScreenProfile = DashScreenProfile.FIVE_INCH,
        drawKeepoutGuides: Boolean = false
    ): Bitmap {
        renderFrame(snapshot, selection, screenProfile, drawKeepoutGuides)
        return bitmap.copy(Bitmap.Config.ARGB_8888, false)
    }

    fun renderStandaloneBitmap(
        snapshot: TelemetrySnapshot,
        theme: DashboardTheme,
        screenProfile: DashScreenProfile = DashScreenProfile.FIVE_INCH,
        drawKeepoutGuides: Boolean = false
    ): Bitmap {
        renderFrame(snapshot, theme, screenProfile, drawKeepoutGuides)
        return bitmap.copy(Bitmap.Config.ARGB_8888, false)
    }

    /**
     * Encodes the given [bmp] to JPEG bytes for HTTP MJPEG live preview & snapshot downloads.
     */
    fun encodeJpeg(bmp: Bitmap = bitmap, quality: Int = 82): ByteArray {
        jpegBuffer.reset()
        bmp.compress(Bitmap.CompressFormat.JPEG, quality.coerceIn(30, 100), jpegBuffer)
        return jpegBuffer.toByteArray()
    }
}

// Apply the cap to the render input only, including custom themes and the fallback HUD.
internal fun TelemetrySnapshot.withDashboardSpeedLimit(): TelemetrySnapshot =
    if (maxScaleKmh == 25.0 && speedKmh > maxScaleKmh) copy(speedKmh = maxScaleKmh) else this
