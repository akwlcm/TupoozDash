// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import CoreGraphics
import CoreText
import CoreVideo
import Foundation
import ImageIO
import UniformTypeIdentifiers
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Optional per-renderer Nitro effect override (defaults to `nil`, which dispatches each theme's
/// declared `// nitroEntry:` or falls back to the built-in default Nitro effect).
public struct NitroEffectOverride {
    public let opaqueTakeover: Bool
    public let draw: (DashCanvas, NitroEffectContext) -> Void

    public init(
        opaqueTakeover: Bool = false,
        draw: @escaping (DashCanvas, NitroEffectContext) -> Void
    ) {
        self.opaqueTakeover = opaqueTakeover
        self.draw = draw
    }
}

/// Pure offscreen CoreGraphics + CoreText renderer targeting 848x480 BGRA CVPixelBuffer.
/// All 5 themes live in `Sources/NinebotDashCore/Themes/*.swift` (single source of truth
/// shared with Android via `Tools/sync_themes.py`) and draw strictly through `DashCanvas`.
public final class DashboardRenderer {
    public static let width = 848
    public static let height = 480
    /// Default decoded sprite LRU cache budget per renderer (28 MiB fits all 3 tiers + blink states
    /// of the heaviest Live2D theme without thrashing, while evicting older themes on switch).
    public static let defaultSpriteCacheByteLimit = 28 * 1024 * 1024

    /// Known Ninebot 5-inch native overlay regions measured on real hardware (848x480 video centered in 854x480 panel).
    public static let ninebotTopStatusBarZone = CGRect(x: 0, y: 0, width: 848, height: 44)
    public static let ninebotTopLeftZone = CGRect(x: 0, y: 0, width: 244, height: 44)
    public static let ninebotTopRightBarZone = CGRect(x: 590, y: 0, width: 258, height: 44)
    public static let ninebotRightFloatingBox = CGRect(x: 642, y: 44, width: 202, height: 216)

    private struct PoolSizeKey: Hashable {
        let width: Int
        let height: Int
    }

    private struct CachedSprite {
        let image: CGImage
        let bytes: Int
        var lastTick: UInt64
    }

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    private let spriteCacheByteLimit: Int
    private let poolLock = NSLock()
    private var pixelBufferPools: [PoolSizeKey: CVPixelBufferPool] = [:]
    private let fontCacheLock = NSLock()
    private var fontCache: [FontCacheKey: CTFont] = [:]
    private var mechaCGFontLoaded: Bool = false
    private var mechaCGFont: CGFont? = nil
    private let imageCacheLock = NSLock()
    private var imageCache: [String: CachedSprite] = [:]
    private var imageCacheBytes: Int = 0
    private var imageAccessTick: UInt64 = 0
    private var spriteURLIndex: [String: URL]?
    private var missingImages: Set<String> = []
    private var dynamicMapBackdrop: CGImage?
    private var customWallpaperThemeId: String?
    private var customWallpaperImage: CGImage?
    private var customWallpaperConfig: CustomWallpaperConfig = CustomWallpaperConfig()
    private let powerFX = PowerFXState()
    private let reactiveFX = ReactiveThemeState()
    private let nitroFX = NitroOverlayFXState()
    public var nitroEffectOverride: NitroEffectOverride? = nil
    public var hotThemeStore: HotThemeStore? = nil

    public init(
        spriteCacheByteLimit: Int = DashboardRenderer.defaultSpriteCacheByteLimit,
        hotThemeStore: HotThemeStore? = nil
    ) {
        self.spriteCacheByteLimit = max(1, spriteCacheByteLimit)
        self.hotThemeStore = hotThemeStore
        let defaultKey = PoolSizeKey(width: Self.width, height: Self.height)
        if let pool = Self.createPool(width: Self.width, height: Self.height) {
            pixelBufferPools[defaultKey] = pool
        }
    }

    /// Current estimated byte size of decoded theme sprites held in this renderer's LRU cache.
    public var spriteCacheByteCount: Int {
        imageCacheLock.withLock { imageCacheBytes }
    }

    /// Number of decoded theme sprites currently held in this renderer's LRU cache.
    public var spriteCacheEntryCount: Int {
        imageCacheLock.withLock { imageCache.count }
    }

    /// Evicts all cached theme sprites from memory (safe to call on memory pressure or view dismiss).
    public func clearSpriteCache() {
        imageCacheLock.withLock {
            imageCache.removeAll(keepingCapacity: false)
            imageCacheBytes = 0
            missingImages.removeAll(keepingCapacity: false)
        }
    }

    /// Evicts cached sprites belonging to a specific hot-loaded theme (call on update or uninstall).
    public func evictHotThemeSprites(installId: String) {
        let prefix = "__hot__/\(installId)/"
        imageCacheLock.withLock {
            for key in imageCache.keys where key.hasPrefix(prefix) {
                if let removed = imageCache.removeValue(forKey: key) {
                    imageCacheBytes = max(0, imageCacheBytes - removed.bytes)
                }
            }
            missingImages = missingImages.filter { !$0.hasPrefix(prefix) }
        }
    }

    /// Thread-safely updates the live dark-styled map tile rendered inside navigation widgets.
    public func setDynamicMapBackdrop(_ image: CGImage?) {
        imageCacheLock.withLock {
            dynamicMapBackdrop = image
        }
    }

    /// Thread-safely binds a single active static custom wallpaper for `theme`.
    /// Only one decoded wallpaper image is retained in memory at a time; binding for a specific
    /// theme prevents stale-frame flash during theme transitions.
    public func setCustomWallpaper(
        _ image: CGImage?,
        for theme: DashboardTheme?,
        config: CustomWallpaperConfig = CustomWallpaperConfig()
    ) {
        setCustomWallpaper(
            image,
            forThemeId: theme?.rawValue,
            supportsCustomWallpaper: theme?.capabilities.supportsCustomWallpaper ?? false,
            config: config
        )
    }

    public func setCustomWallpaper(
        _ image: CGImage?,
        forThemeId themeId: String?,
        supportsCustomWallpaper: Bool,
        config: CustomWallpaperConfig = CustomWallpaperConfig()
    ) {
        let safeConfig = config.clamped()
        imageCacheLock.withLock {
            if let image, let themeId, supportsCustomWallpaper {
                customWallpaperThemeId = themeId
                customWallpaperImage = image
                customWallpaperConfig = safeConfig
            } else {
                customWallpaperThemeId = nil
                customWallpaperImage = nil
                customWallpaperConfig = CustomWallpaperConfig(isEnabled: false)
            }
        }
    }

    /// Releases cached HiDPI pixel buffer pools above `maxPixels` (e.g. when leaving phone full-screen mode)
    /// while preserving standard casting pools so scooter streaming stays zero-allocation.
    public func releaseOversizedPixelBufferPools(maxPixels: Int = 1280 * 720) {
        poolLock.withLock {
            pixelBufferPools = pixelBufferPools.filter { key, _ in
                (key.width * key.height) <= maxPixels
            }
        }
    }

    /// Unified entry point supporting both built-in `DashboardTheme` cases and dynamically loaded hot themes.
    public func renderPixelBuffer(
        snapshot: TelemetrySnapshot,
        selection: ThemeSelection,
        screenProfile: DashScreenProfile = .fiveInch,
        drawKeepoutGuides: Bool = false
    ) -> CVPixelBuffer? {
        switch selection {
        case .builtin(let theme):
            return renderPixelBuffer(
                snapshot: snapshot,
                theme: theme,
                screenProfile: screenProfile,
                drawKeepoutGuides: drawKeepoutGuides
            )
        case .hot(let installId):
            return renderHotThemePixelBuffer(
                snapshot: snapshot,
                installId: installId,
                screenProfile: screenProfile,
                drawKeepoutGuides: drawKeepoutGuides
            )
        }
    }

    private func renderHotThemePixelBuffer(
        snapshot: TelemetrySnapshot,
        installId: String,
        screenProfile: DashScreenProfile,
        drawKeepoutGuides: Bool
    ) -> CVPixelBuffer? {
        guard let store = hotThemeStore, let installed = store.installedTheme(for: installId) else {
            return renderPixelBuffer(
                snapshot: snapshot,
                theme: .cyberSport,
                screenProfile: screenProfile,
                drawKeepoutGuides: drawKeepoutGuides
            )
        }
        let desc = AnyThemeDescriptor(hot: installed)
        let logicalW = max(64, Int(screenProfile.width.rounded()))
        let logicalH = max(64, Int(screenProfile.height.rounded()))
        let renderW = screenProfile.backingPixelWidth
        let renderH = screenProfile.backingPixelHeight
        let scaleX = Double(renderW) / max(1.0, screenProfile.width)
        let scaleY = Double(renderH) / max(1.0, screenProfile.height)
        guard let buffer = leasePixelBuffer(width: renderW, height: renderH) else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let ctx = CGContext(
            data: baseAddress,
            width: renderW,
            height: renderH,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return nil }

        ctx.translateBy(x: 0, y: CGFloat(renderH))
        ctx.scaleBy(x: CGFloat(scaleX), y: -CGFloat(scaleY))
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.setAllowsFontSmoothing(true)
        ctx.setShouldSmoothFonts(true)
        ctx.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: screenProfile.width, height: screenProfile.height))

        let boundWallpaper: (image: CGImage, config: CustomWallpaperConfig)? = imageCacheLock.withLock {
            guard desc.capabilities.supportsCustomWallpaper,
                  customWallpaperThemeId == installId,
                  customWallpaperConfig.isEnabled,
                  let img = customWallpaperImage else {
                return nil
            }
            return (img, customWallpaperConfig)
        }

        var effectiveSnapshot = snapshot
        if let wp = boundWallpaper {
            if !effectiveSnapshot.wallpaper.hasWallpaper {
                effectiveSnapshot.wallpaper = wp.config.toPresentation(hasImage: true)
            }
        } else if effectiveSnapshot.wallpaper.hasWallpaper {
            effectiveSnapshot.wallpaper.hasWallpaper = false
        }

        let canvas = CoreGraphicsDashCanvas(
            ctx: ctx,
            screen: screenProfile,
            colorSpace: colorSpace,
            fontProvider: self,
            shadowScale: CGFloat(min(scaleX, scaleY)),
            customWallpaperImage: boundWallpaper?.image,
            customWallpaperConfig: boundWallpaper?.config
        )

        stepNitroOverlayFX(fx: nitroFX, s: effectiveSnapshot, themeKey: installId)
        effectiveSnapshot = effectiveSnapshot.withDashboardSpeedLimit()
        let nitroFullyOpaque: Bool
        if let override = nitroEffectOverride {
            nitroFullyOpaque = override.opaqueTakeover && defaultNitroEffectIsFullyOpaque(nitroFX)
        } else if !desc.capabilities.hasCustomNitroEffect {
            nitroFullyOpaque = defaultNitroEffectIsFullyOpaque(nitroFX)
        } else {
            nitroFullyOpaque = desc.capabilities.nitroOpaqueTakeover && defaultNitroEffectIsFullyOpaque(nitroFX)
        }

        let instance = store.executable(for: installId)
        if !nitroFullyOpaque {
            let needsZeehoViewport = (screenProfile.id == DashScreenProfile.zeehoSixTwoInch.id)
            let needsLegacyViewport = !needsZeehoViewport && !desc.capabilities.isReactiveLayout && (logicalW != Self.width || logicalH != Self.height)
            if needsZeehoViewport {
                let srcW = Double(Self.width)
                let srcH = Double(Self.height)
                let cropTop = 48.0
                let activeH = srcH - cropTop
                let s = min(Double(logicalW) / srcW, Double(logicalH) / activeH)
                let fitW = srcW * s
                let fitH = activeH * s
                let dx = (Double(logicalW) - fitW) * 0.5
                let dy = (Double(logicalH) - fitH) * 0.5
                let virtualProfile = DashScreenProfile(
                    id: screenProfile.id,
                    displayName: screenProfile.displayName,
                    width: srcW,
                    height: srcH,
                    physicalInches: screenProfile.physicalInches,
                    topInset: cropTop,
                    floatingAnchor: .none,
                    floatingKeepout: nil,
                    brand: screenProfile.brand,
                    screenSize: screenProfile.screenSize
                )
                canvas.save()
                canvas.clipRect(rect: DashRect(x: dx, y: dy, width: fitW, height: fitH))
                canvas.translate(dx: dx, dy: dy - cropTop * s)
                canvas.scale(sx: s, sy: s)
                canvas.screen = virtualProfile
            } else if needsLegacyViewport {
                let fit = NinebotDashboardModel.aspectFitRect(
                    sourceWidth: Self.width,
                    sourceHeight: Self.height,
                    targetWidth: logicalW,
                    targetHeight: logicalH
                )
                let s = fit.width / Double(Self.width)
                canvas.save()
                canvas.clipRect(rect: DashRect(x: fit.x, y: fit.y, width: fit.width, height: fit.height))
                canvas.translate(dx: fit.x, dy: fit.y)
                canvas.scale(sx: s, sy: s)
                canvas.screen = .fiveInch
            }

            if let instance {
                if let err = FluxRuntime.renderTheme(
                    instance: instance,
                    installId: installId,
                    canvas: canvas,
                    powerFX: powerFX,
                    reactiveFX: reactiveFX,
                    snapshot: effectiveSnapshot
                ) {
                    store.recordRuntimeError(err.localizedDescription, for: installId)
                }
            } else {
                FluxRuntime.drawFailSafeSpeedHUD(
                    canvas: canvas,
                    snapshot: effectiveSnapshot,
                    errorSummary: store.lastRuntimeError(for: installId) ?? "主题加载失败"
                )
            }
            drawWeatherAlertBanner(canvas: canvas, s: effectiveSnapshot)

            if needsZeehoViewport || needsLegacyViewport {
                canvas.restore()
                canvas.screen = screenProfile
            }
        }

        if let override = nitroEffectOverride {
            if isNitroOverlayFXVisible(nitroFX) {
                let nitroCtx = makeNitroEffectContext(
                    canvas: canvas,
                    nitroFX: nitroFX,
                    powerFX: powerFX,
                    reactiveFX: reactiveFX,
                    s: effectiveSnapshot,
                    isLightTheme: desc.isLightAppearance
                )
                override.draw(canvas, nitroCtx)
            }
        } else if isNitroOverlayFXVisible(nitroFX) {
            let nitroCtx = makeNitroEffectContext(
                canvas: canvas,
                nitroFX: nitroFX,
                powerFX: powerFX,
                reactiveFX: reactiveFX,
                s: effectiveSnapshot,
                isLightTheme: desc.isLightAppearance
            )
            if desc.capabilities.hasCustomNitroEffect, let instance {
                if let err = FluxRuntime.renderNitro(instance: instance, installId: installId, canvas: canvas, ctx: nitroCtx) {
                    store.recordRuntimeError(err.localizedDescription, for: installId)
                }
            } else {
                drawDefaultNitroEffect(canvas: canvas, ctx: nitroCtx)
            }
        }

        if drawKeepoutGuides {
            drawKeepoutDebugOverlay(canvas: canvas)
        }
        return buffer
    }
    /// Renders a telemetry frame into a newly leased 32BGRA CVPixelBuffer matching `screenProfile`.
    /// Reactive themes draw natively at `screenProfile.width x screenProfile.height` (rasterized at
    /// `screenProfile.backingPixelWidth x screenProfile.backingPixelHeight` when `backingScale > 1.0`);
    /// unmigrated legacy themes automatically receive a crisp vector AspectFit viewport transform.
    public func renderPixelBuffer(
        snapshot: TelemetrySnapshot,
        theme: DashboardTheme,
        screenProfile: DashScreenProfile = .fiveInch,
        drawKeepoutGuides: Bool = false
    ) -> CVPixelBuffer? {
        let logicalW = max(64, Int(screenProfile.width.rounded()))
        let logicalH = max(64, Int(screenProfile.height.rounded()))
        let renderW = screenProfile.backingPixelWidth
        let renderH = screenProfile.backingPixelHeight
        let scaleX = Double(renderW) / max(1.0, screenProfile.width)
        let scaleY = Double(renderH) / max(1.0, screenProfile.height)
        guard let buffer = leasePixelBuffer(width: renderW, height: renderH) else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue

        guard let ctx = CGContext(
            data: baseAddress,
            width: renderW,
            height: renderH,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return nil }

        // Flip to top-left origin and map logical coordinates (0..screenProfile.width x height) to HiDPI backing pixels.
        ctx.translateBy(x: 0, y: CGFloat(renderH))
        ctx.scaleBy(x: CGFloat(scaleX), y: -CGFloat(scaleY))
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.setAllowsFontSmoothing(true)
        ctx.setShouldSmoothFonts(true)
        ctx.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: screenProfile.width, height: screenProfile.height))

        let boundWallpaper: (image: CGImage, config: CustomWallpaperConfig)? = imageCacheLock.withLock {
            guard theme.capabilities.supportsCustomWallpaper,
                  customWallpaperThemeId == theme.rawValue,
                  customWallpaperConfig.isEnabled,
                  let img = customWallpaperImage else {
                return nil
            }
            return (img, customWallpaperConfig)
        }

        var effectiveSnapshot = snapshot
        if let wp = boundWallpaper {
            if !effectiveSnapshot.wallpaper.hasWallpaper {
                effectiveSnapshot.wallpaper = wp.config.toPresentation(hasImage: true)
            }
        } else if effectiveSnapshot.wallpaper.hasWallpaper {
            effectiveSnapshot.wallpaper.hasWallpaper = false
        }

        let canvas = CoreGraphicsDashCanvas(
            ctx: ctx,
            screen: screenProfile,
            colorSpace: colorSpace,
            fontProvider: self,
            shadowScale: CGFloat(min(scaleX, scaleY)),
            customWallpaperImage: boundWallpaper?.image,
            customWallpaperConfig: boundWallpaper?.config
        )

        stepNitroOverlayFX(fx: nitroFX, s: effectiveSnapshot, themeKey: theme.rawValue)
        effectiveSnapshot = effectiveSnapshot.withDashboardSpeedLimit()
        let nitroFullyOpaque: Bool
        if let override = nitroEffectOverride {
            nitroFullyOpaque = override.opaqueTakeover && defaultNitroEffectIsFullyOpaque(nitroFX)
        } else {
            nitroFullyOpaque = shouldSkipBaseThemeForNitro(theme: theme, nitroFX: nitroFX)
        }
        if !nitroFullyOpaque {
            let needsZeehoViewport = (screenProfile.id == DashScreenProfile.zeehoSixTwoInch.id)
            let needsLegacyViewport = !needsZeehoViewport && !theme.capabilities.isReactiveLayout && (logicalW != Self.width || logicalH != Self.height)
            if needsZeehoViewport {
                // Render themes in their native 16:9 reference coordinate space (848x480 with 48px top bar
                // cropped away since ZEEHO 6.2" draws its own native top/bottom bars outside the 1024x480
                // video window), then isotropically vector-scale the 848x432 active workspace to 942x480
                // centered inside 1024x480. Preserves exact 1:1 proportions without editing theme layouts.
                let srcW = Double(Self.width)
                let srcH = Double(Self.height)
                let cropTop = 48.0
                let activeH = srcH - cropTop
                let s = min(Double(logicalW) / srcW, Double(logicalH) / activeH)
                let fitW = srcW * s
                let fitH = activeH * s
                let dx = (Double(logicalW) - fitW) * 0.5
                let dy = (Double(logicalH) - fitH) * 0.5
                let virtualProfile = DashScreenProfile(
                    id: screenProfile.id,
                    displayName: screenProfile.displayName,
                    width: srcW,
                    height: srcH,
                    physicalInches: screenProfile.physicalInches,
                    topInset: cropTop,
                    floatingAnchor: .none,
                    floatingKeepout: nil,
                    brand: screenProfile.brand,
                    screenSize: screenProfile.screenSize
                )
                canvas.save()
                canvas.clipRect(rect: DashRect(x: dx, y: dy, width: fitW, height: fitH))
                canvas.translate(dx: dx, dy: dy - cropTop * s)
                canvas.scale(sx: s, sy: s)
                canvas.screen = virtualProfile
            } else if needsLegacyViewport {
                let fit = NinebotDashboardModel.aspectFitRect(
                    sourceWidth: Self.width,
                    sourceHeight: Self.height,
                    targetWidth: logicalW,
                    targetHeight: logicalH
                )
                let s = fit.width / Double(Self.width)
                canvas.save()
                canvas.clipRect(rect: DashRect(x: fit.x, y: fit.y, width: fit.width, height: fit.height))
                canvas.translate(dx: fit.x, dy: fit.y)
                canvas.scale(sx: s, sy: s)
                canvas.screen = .fiveInch
            }

            dispatchRegisteredTheme(
                theme: theme,
                canvas: canvas,
                powerFX: powerFX,
                reactiveFX: reactiveFX,
                snapshot: effectiveSnapshot
            )
            // Shared rain alert strip on top of every theme (Spec §3.4).
            drawWeatherAlertBanner(canvas: canvas, s: effectiveSnapshot)

            if needsZeehoViewport || needsLegacyViewport {
                canvas.restore()
                canvas.screen = screenProfile
            }
        }

        // Full-bleed Nitro Boost dispatch: theme-declared `nitroEntry` (or explicit override) -> built-in default.
        if let override = nitroEffectOverride {
            if isNitroOverlayFXVisible(nitroFX) {
                let nitroCtx = makeNitroEffectContext(
                    canvas: canvas,
                    nitroFX: nitroFX,
                    powerFX: powerFX,
                    reactiveFX: reactiveFX,
                    s: effectiveSnapshot,
                    isLightTheme: theme.isLightAppearance
                )
                override.draw(canvas, nitroCtx)
            }
        } else {
            dispatchRegisteredNitroEffect(
                theme: theme,
                canvas: canvas,
                nitroFX: nitroFX,
                powerFX: powerFX,
                reactiveFX: reactiveFX,
                snapshot: effectiveSnapshot
            )
        }

        if drawKeepoutGuides {
            drawKeepoutDebugOverlay(canvas: canvas)
        }
        return buffer
    }

    /// Extracts a CGImage snapshot from a rendered 848x480 32BGRA pixel buffer.
    public func makeCGImage(from pixelBuffer: CVPixelBuffer) -> CGImage? {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else { return nil }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue

        guard let ctx = CGContext(
            data: base,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return nil }
        return ctx.makeImage()
    }

    /// Encodes a CGImage to JPEG bytes (used for HTTP MJPEG live preview & snapshots).
    public func encodeJPEG(from cgImage: CGImage, quality: CGFloat = 0.82) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            data,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality
        ]
        CGImageDestinationAddImage(dest, cgImage, opts as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    // MARK: - Pool

    private static func createPool(width: Int, height: Int) -> CVPixelBufferPool? {
        let minBuffers = (width * height) > (1280 * 720) ? 2 : 4
        let poolAttrs: [CFString: Any] = [
            kCVPixelBufferPoolMinimumBufferCountKey: minBuffers
        ]
        let bufAttrs: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey: width,
            kCVPixelBufferHeightKey: height,
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary
        ]
        var pool: CVPixelBufferPool?
        CVPixelBufferPoolCreate(kCFAllocatorDefault, poolAttrs as CFDictionary, bufAttrs as CFDictionary, &pool)
        return pool
    }

    private func leasePixelBuffer(width: Int, height: Int) -> CVPixelBuffer? {
        let key = PoolSizeKey(width: width, height: height)
        let pool: CVPixelBufferPool? = poolLock.withLock {
            if let existing = pixelBufferPools[key] {
                return existing
            }
            if pixelBufferPools.count >= 6 {
                pixelBufferPools.removeAll(keepingCapacity: true)
            }
            let created = Self.createPool(width: width, height: height)
            if let created {
                pixelBufferPools[key] = created
            }
            return created
        }

        var buffer: CVPixelBuffer?
        if let pool,
           CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &buffer) == kCVReturnSuccess {
            return buffer
        }
        let attrs: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary
        ]
        CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            attrs as CFDictionary,
            &buffer
        )
        return buffer
    }

    // MARK: - Cached Cross-Platform Font Loader

    private struct FontCacheKey: Hashable {
        let sizeTenths: Int
        let weight: DashFontWeight
        let monoDigits: Bool
        let design: DashFontDesign
    }

    private func loadMechaCGFontLocked() -> CGFont? {
        if mechaCGFontLoaded {
            return mechaCGFont
        }
        mechaCGFontLoaded = true
        var candidateBundles: [Bundle] = []
        #if SWIFT_PACKAGE
        candidateBundles.append(Bundle.module)
        #endif
        candidateBundles.append(Bundle.main)
        candidateBundles.append(Bundle(for: DashboardRenderer.self))

        let fm = FileManager.default
        var fontURL: URL? = nil
        for bundle in candidateBundles {
            if let resRoot = bundle.url(forResource: "Resources", withExtension: nil),
               let enumerator = fm.enumerator(
                   at: resRoot,
                   includingPropertiesForKeys: [.isRegularFileKey],
                   options: [.skipsHiddenFiles]
               ) {
                for case let url as URL in enumerator where url.lastPathComponent == "ChakraPetch-Bold.ttf" {
                    fontURL = url
                    break
                }
            }
            if fontURL != nil { break }
            if let direct = bundle.url(forResource: "ChakraPetch-Bold", withExtension: "ttf") {
                fontURL = direct
                break
            }
        }
        if let url = fontURL,
           let data = try? Data(contentsOf: url),
           let provider = CGDataProvider(data: data as CFData),
           let cgFont = CGFont(provider) {
            mechaCGFont = cgFont
        }
        return mechaCGFont
    }

    fileprivate func makeFont(
        size: CGFloat,
        weight: DashFontWeight,
        monoDigits: Bool,
        design: DashFontDesign = .standard
    ) -> CTFont {
        let key = FontCacheKey(
            sizeTenths: Int((size * 10.0).rounded()),
            weight: weight,
            monoDigits: monoDigits,
            design: design
        )
        if let cached = fontCacheLock.withLock({ fontCache[key] }) {
            return cached
        }
        let roundedSize = CGFloat(key.sizeTenths) / 10.0
        let created: CTFont
        switch design {
        case .mecha:
            let cgFont = fontCacheLock.withLock { loadMechaCGFontLocked() }
            if let cgFont {
                created = CTFontCreateWithGraphicsFont(cgFont, roundedSize, nil, nil)
            } else {
                created = CTFontCreateWithName("DINCondensed-Bold" as CFString, roundedSize, nil)
            }
        case .serifOS:
            created = CTFontCreateWithName("TimesNewRomanPS-BoldMT" as CFString, roundedSize, nil)
        case .standard:
            #if canImport(UIKit)
            let uiWeight: UIFont.Weight
            switch weight {
            case .medium: uiWeight = .medium
            case .semibold: uiWeight = .semibold
            case .bold: uiWeight = .bold
            case .heavy: uiWeight = .heavy
            }
            let font = monoDigits
                ? UIFont.monospacedDigitSystemFont(ofSize: roundedSize, weight: uiWeight)
                : UIFont.systemFont(ofSize: roundedSize, weight: uiWeight)
            created = font as CTFont
            #elseif canImport(AppKit)
            let nsWeight: NSFont.Weight
            switch weight {
            case .medium: nsWeight = .medium
            case .semibold: nsWeight = .semibold
            case .bold: nsWeight = .bold
            case .heavy: nsWeight = .heavy
            }
            let font = monoDigits
                ? NSFont.monospacedDigitSystemFont(ofSize: roundedSize, weight: nsWeight)
                : NSFont.systemFont(ofSize: roundedSize, weight: nsWeight)
            created = font as CTFont
            #else
            created = CTFontCreateWithName("HelveticaNeue-Bold" as CFString, roundedSize, nil)
            #endif
        }
        fontCacheLock.withLock {
            if fontCache.count > 384 { fontCache.removeAll(keepingCapacity: true) }
            fontCache[key] = created
        }
        return created
    }

    // MARK: - Cached Cross-Platform Theme Sprite Loader (SwiftPM Bundle.module + iOS Xcode Bundle.main)

    private static func buildSpriteURLIndex() -> [String: URL] {
        var index: [String: URL] = [:]
        var candidateBundles: [Bundle] = []
        #if SWIFT_PACKAGE
        candidateBundles.append(Bundle.module)
        #endif
        candidateBundles.append(Bundle.main)
        candidateBundles.append(Bundle(for: DashboardRenderer.self))

        let fm = FileManager.default
        for bundle in candidateBundles {
            // 1. Recursively index `Resources/` (SwiftPM `.copy("Resources")` or folder references)
            if let resRoot = bundle.url(forResource: "Resources", withExtension: nil),
               let enumerator = fm.enumerator(
                   at: resRoot,
                   includingPropertiesForKeys: [.isRegularFileKey],
                   options: [.skipsHiddenFiles]
               ) {
                for case let url as URL in enumerator where url.pathExtension.lowercased() == "png" {
                    let key = url.deletingPathExtension().lastPathComponent
                    if index[key] == nil {
                        index[key] = url
                    }
                }
            }
            // 2. Index flattened PNGs directly under bundle resource root (Xcode Copy Bundle Resources)
            if let rootURL = bundle.resourceURL,
               let items = try? fm.contentsOfDirectory(
                   at: rootURL,
                   includingPropertiesForKeys: [.isRegularFileKey],
                   options: [.skipsHiddenFiles]
               ) {
                for url in items where url.pathExtension.lowercased() == "png" {
                    let key = url.deletingPathExtension().lastPathComponent
                    if index[key] == nil {
                        index[key] = url
                    }
                }
            }
        }
        return index
    }

    fileprivate func loadImage(named name: String) -> CGImage? {
        if name == "__nav_map_backdrop" {
            return imageCacheLock.withLock { dynamicMapBackdrop }
        }

        let cachedHit: (CGImage?, Bool, URL?, Bool) = imageCacheLock.withLock {
            if var entry = imageCache[name] {
                imageAccessTick &+= 1
                entry.lastTick = imageAccessTick
                imageCache[name] = entry
                return (entry.image, false, nil, true)
            }
            if missingImages.contains(name) {
                return (nil, true, nil, true)
            }
            if let index = spriteURLIndex {
                return (nil, false, index[name], true)
            }
            return (nil, false, nil, false)
        }
        if let hit = cachedHit.0 { return hit }
        if cachedHit.1 { return nil }

        var foundURL = cachedHit.2
        if name.hasPrefix("__hot__/") {
            foundURL = hotThemeStore?.resolveAssetURL(scopedKey: name)
        } else {
            if !cachedHit.3 {
                let built = Self.buildSpriteURLIndex()
                foundURL = imageCacheLock.withLock {
                    if spriteURLIndex == nil {
                        spriteURLIndex = built
                    }
                    return spriteURLIndex?[name]
                }
            }
            if foundURL == nil {
                var fallbackBundles: [Bundle] = []
                #if SWIFT_PACKAGE
                fallbackBundles.append(Bundle.module)
                #endif
                fallbackBundles.append(Bundle.main)
                fallbackBundles.append(Bundle(for: DashboardRenderer.self))
                for bundle in fallbackBundles {
                    if let url = bundle.url(forResource: name, withExtension: "png") {
                        foundURL = url
                        imageCacheLock.withLock { spriteURLIndex?[name] = url }
                        break
                    }
                }
            }
        }

        guard let url = foundURL,
              let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            imageCacheLock.withLock {
                if missingImages.count > 256 {
                    missingImages.removeAll(keepingCapacity: true)
                }
                missingImages.insert(name)
            }
            return nil
        }

        let approxBytes = max(1, max(cg.bytesPerRow * cg.height, cg.width * cg.height * 4))
        imageCacheLock.withLock {
            imageAccessTick &+= 1
            if let prev = imageCache[name] {
                imageCacheBytes = max(0, imageCacheBytes - prev.bytes)
            }
            imageCache[name] = CachedSprite(image: cg, bytes: approxBytes, lastTick: imageAccessTick)
            imageCacheBytes += approxBytes

            while imageCacheBytes > spriteCacheByteLimit && imageCache.count > 1 {
                var oldestKey: String?
                var oldestTick: UInt64 = .max
                for (k, v) in imageCache where k != name {
                    if v.lastTick < oldestTick {
                        oldestTick = v.lastTick
                        oldestKey = k
                    }
                }
                guard let evictKey = oldestKey, let removed = imageCache.removeValue(forKey: evictKey) else {
                    break
                }
                imageCacheBytes = max(0, imageCacheBytes - removed.bytes)
            }
        }
        return cg
    }
}

// MARK: - CoreGraphics + CoreText Backend Adapter for DashCanvas

private final class CoreGraphicsDashCanvas: DashCanvas {
    var screen: DashScreenProfile
    private let ctx: CGContext
    private let colorSpace: CGColorSpace
    private let fontProvider: DashboardRenderer
    private let shadowScale: CGFloat
    private let customWallpaperImage: CGImage?
    private let customWallpaperConfig: CustomWallpaperConfig?
    private var currentFontDesign: DashFontDesign = .standard
    private var fontDesignStack: [DashFontDesign] = []

    init(
        ctx: CGContext,
        screen: DashScreenProfile,
        colorSpace: CGColorSpace,
        fontProvider: DashboardRenderer,
        shadowScale: CGFloat = 1.0,
        customWallpaperImage: CGImage? = nil,
        customWallpaperConfig: CustomWallpaperConfig? = nil
    ) {
        self.ctx = ctx
        self.screen = screen
        self.colorSpace = colorSpace
        self.fontProvider = fontProvider
        self.shadowScale = max(1.0, shadowScale)
        self.customWallpaperImage = customWallpaperImage
        self.customWallpaperConfig = customWallpaperConfig
    }

    var hasCustomWallpaper: Bool {
        customWallpaperImage != nil && customWallpaperConfig != nil
    }

    func drawCustomWallpaper(rect: DashRect) {
        guard let img = customWallpaperImage, let cfg = customWallpaperConfig,
              rect.width > 0.0, rect.height > 0.0 else { return }
        let dest = computeWallpaperDrawRect(
            imageWidth: Double(img.width),
            imageHeight: Double(img.height),
            target: rect,
            zoom: cfg.zoom,
            offsetX: cfg.offsetX,
            offsetY: cfg.offsetY
        )
        ctx.saveGState()
        ctx.clip(to: cgRect(rect))
        ctx.interpolationQuality = .high
        // Flip local Y inside the flipped top-left-origin CGContext so CGImage draws right-side-up.
        ctx.translateBy(x: CGFloat(dest.x), y: CGFloat(dest.y + dest.height))
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: CGFloat(dest.width), height: CGFloat(dest.height)))
        ctx.restoreGState()
    }

    func save() {
        ctx.saveGState()
        fontDesignStack.append(currentFontDesign)
    }

    func restore() {
        ctx.restoreGState()
        if let prev = fontDesignStack.popLast() {
            currentFontDesign = prev
        }
    }

    func setFontDesign(design: DashFontDesign) {
        currentFontDesign = design
    }

    func translate(dx: Double, dy: Double) {
        ctx.translateBy(x: CGFloat(dx), y: CGFloat(dy))
    }

    func scale(sx: Double, sy: Double) {
        ctx.scaleBy(x: CGFloat(sx), y: CGFloat(sy))
    }

    func clipRect(rect: DashRect) {
        ctx.clip(to: cgRect(rect))
    }

    func clipPath(path: DashPath, evenOdd: Bool) {
        ctx.addPath(cgPath(path))
        ctx.clip(using: evenOdd ? .evenOdd : .winding)
    }

    func clipStrokedPath(path: DashPath, lineWidth: Double, cap: DashLineCap, join: DashLineJoin) {
        ctx.addPath(cgPath(path))
        ctx.setLineWidth(CGFloat(lineWidth))
        ctx.setLineCap(cgCap(cap))
        ctx.setLineJoin(cgJoin(join))
        ctx.replacePathWithStrokedPath()
        ctx.clip()
    }

    func clipOutKeepouts() {
        let sp = screen
        let safeW = max(0.0, sp.width - sp.leftInset - sp.rightInset)
        let safeH = max(0.0, sp.height - sp.topInset - sp.bottomInset)
        ctx.clip(to: CGRect(x: sp.leftInset, y: sp.topInset, width: safeW, height: safeH))

        let fullCanvas = CGRect(x: 0, y: 0, width: sp.width, height: sp.height)
        func subtractRect(_ r: DashRect) {
            let clamped = cgRect(r).intersection(fullCanvas)
            guard !clamped.isNull, clamped.width > 0, clamped.height > 0 else { return }
            let p = CGMutablePath()
            p.addRect(fullCanvas)
            p.addRect(clamped)
            ctx.addPath(p)
            ctx.clip(using: .evenOdd)
        }

        if let fk = sp.floatingKeepout {
            subtractRect(fk)
        }
        for extra in sp.extraKeepouts {
            subtractRect(extra)
        }
    }

    func clipOutNinebotKeepouts() {
        clipOutKeepouts()
    }

    private func scaledShadowBlur(_ logicalBlur: CGFloat) -> CGFloat {
        min(42.0, logicalBlur * shadowScale)
    }

    func setShadow(blur: Double, color: DashColor) {
        ctx.setShadow(offset: .zero, blur: scaledShadowBlur(CGFloat(blur)), color: cgColor(color))
    }

    func clearShadow() {
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
    }

    func fillRect(rect: DashRect, color: DashColor) {
        ctx.saveGState()
        ctx.setFillColor(cgColor(color))
        ctx.fill(cgRect(rect))
        ctx.restoreGState()
    }

    func fillPath(path: DashPath, color: DashColor) {
        ctx.saveGState()
        ctx.addPath(cgPath(path))
        ctx.setFillColor(cgColor(color))
        ctx.fillPath()
        ctx.restoreGState()
    }

    func strokePath(path: DashPath, color: DashColor, lineWidth: Double, cap: DashLineCap, join: DashLineJoin, dash: [Double]?) {
        ctx.saveGState()
        ctx.addPath(cgPath(path))
        ctx.setStrokeColor(cgColor(color))
        ctx.setLineWidth(CGFloat(lineWidth))
        ctx.setLineCap(cgCap(cap))
        ctx.setLineJoin(cgJoin(join))
        if let dash, !dash.isEmpty {
            ctx.setLineDash(phase: 0, lengths: dash.map { CGFloat($0) })
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    func fillCircle(cx: Double, cy: Double, radius: Double, color: DashColor) {
        ctx.saveGState()
        ctx.setFillColor(cgColor(color))
        let r = CGFloat(radius)
        ctx.fillEllipse(in: CGRect(x: CGFloat(cx) - r, y: CGFloat(cy) - r, width: r * 2, height: r * 2))
        ctx.restoreGState()
    }

    func drawLine(x1: Double, y1: Double, x2: Double, y2: Double, color: DashColor, width: Double, cap: DashLineCap) {
        ctx.saveGState()
        ctx.setStrokeColor(cgColor(color))
        ctx.setLineWidth(CGFloat(width))
        ctx.setLineCap(cgCap(cap))
        ctx.move(to: CGPoint(x: x1, y: y1))
        ctx.addLine(to: CGPoint(x: x2, y: y2))
        ctx.strokePath()
        ctx.restoreGState()
    }

    func drawArc(cx: Double, cy: Double, radius: Double, startDeg: Double, endDeg: Double, color: DashColor, lineWidth: Double, cap: DashLineCap) {
        ctx.saveGState()
        ctx.setStrokeColor(cgColor(color))
        ctx.setLineWidth(CGFloat(lineWidth))
        ctx.setLineCap(cgCap(cap))
        ctx.addArc(
            center: CGPoint(x: cx, y: cy),
            radius: CGFloat(radius),
            startAngle: CGFloat(startDeg * .pi / 180.0),
            endAngle: CGFloat(endDeg * .pi / 180.0),
            clockwise: false
        )
        ctx.strokePath()
        ctx.restoreGState()
    }

    func drawPill(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double) {
        let r = cgRect(rect)
        guard r.width > 0, r.height > 0 else { return }
        let cr = safeCornerRadius(radius, for: r)
        let path: CGPath
        if cr > 0 {
            path = CGPath(roundedRect: r, cornerWidth: cr, cornerHeight: cr, transform: nil)
        } else {
            path = CGPath(rect: r, transform: nil)
        }
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setFillColor(cgColor(fill))
        ctx.fillPath()
        ctx.addPath(path)
        ctx.setStrokeColor(cgColor(stroke))
        ctx.setLineWidth(1.2)
        ctx.strokePath()
        ctx.restoreGState()
    }

    func drawSolidCard(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double) {
        drawPill(rect: rect, fill: fill, stroke: stroke, radius: radius)
    }

    func drawGlassCard(rect: DashRect) {
        drawSolidCard(
            rect: rect,
            fill: rgba(16.0, 24.0, 42.0, 0.78),
            stroke: rgba(95.0, 165.0, 255.0, 0.22),
            radius: 16.0
        )
    }

    func fillLinearGradient(rect: DashRect, x1: Double, y1: Double, x2: Double, y2: Double, colors: [DashColor], locations: [Double]?) {
        let cgColors = colors.map { cgColor($0) } as CFArray
        let grad: CGGradient?
        if let locations {
            let locs = locations.map { CGFloat($0) }
            grad = CGGradient(colorsSpace: colorSpace, colors: cgColors, locations: locs)
        } else {
            grad = CGGradient(colorsSpace: colorSpace, colors: cgColors, locations: nil)
        }
        guard let grad else { return }
        ctx.saveGState()
        ctx.clip(to: cgRect(rect))
        ctx.drawLinearGradient(
            grad,
            start: CGPoint(x: x1, y: y1),
            end: CGPoint(x: x2, y: y2),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
        ctx.restoreGState()
    }

    func drawRadialGlow(cx: Double, cy: Double, radius: Double, innerColor: DashColor, outerColor: DashColor) {
        drawRadialGradient(cx: cx, cy: cy, radius: radius, colors: [innerColor, outerColor], locations: [0.0, 1.0])
    }

    func drawRadialGradient(cx: Double, cy: Double, radius: Double, colors: [DashColor], locations: [Double]) {
        let cgColors = colors.map { cgColor($0) } as CFArray
        let locs = locations.map { CGFloat($0) }
        guard let grad = CGGradient(colorsSpace: colorSpace, colors: cgColors, locations: locs) else { return }
        let center = CGPoint(x: cx, y: cy)
        ctx.saveGState()
        ctx.drawRadialGradient(grad, startCenter: center, startRadius: 0, endCenter: center, endRadius: CGFloat(radius), options: [])
        ctx.restoreGState()
    }

    func drawText(
        text: String,
        x: Double,
        y: Double,
        size: Double,
        weight: DashFontWeight,
        color: DashColor,
        align: DashTextAlign,
        monoDigits: Bool,
        glowColor: DashColor?,
        skew: Double,
        kern: Double,
        strokeColor: DashColor?,
        strokeWidthPercent: Double
    ) {
        let font = fontProvider.makeFont(size: CGFloat(size), weight: weight, monoDigits: monoDigits, design: currentFontDesign)
        var attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): cgColor(color)
        ]
        if kern != 0.0 {
            attrs[NSAttributedString.Key(kCTKernAttributeName as String)] = NSNumber(value: kern)
        }
        if let strokeColor, strokeWidthPercent != 0.0 {
            attrs[NSAttributedString.Key(kCTStrokeColorAttributeName as String)] = cgColor(strokeColor)
            attrs[NSAttributedString.Key(kCTStrokeWidthAttributeName as String)] = NSNumber(value: strokeWidthPercent)
        }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
        var a: CGFloat = 0, d: CGFloat = 0, l: CGFloat = 0
        var lineWidth = CGFloat(CTLineGetTypographicBounds(line, &a, &d, &l))
        if kern != 0.0 { lineWidth -= CGFloat(kern) }

        let drawX: CGFloat
        switch align {
        case .left: drawX = CGFloat(x)
        case .center: drawX = CGFloat(x) - lineWidth * 0.5
        case .right: drawX = CGFloat(x) - lineWidth
        }
        let capHeight = CTFontGetCapHeight(font)
        let baselineY = CGFloat(y) + capHeight * 0.5

        ctx.saveGState()
        if let glowColor {
            ctx.setShadow(offset: .zero, blur: scaledShadowBlur(kern != 0.0 ? 12 : 14), color: cgColor(glowColor))
        }
        ctx.textMatrix = CGAffineTransform(a: 1, b: 0, c: CGFloat(skew), d: -1, tx: 0, ty: 0)
        ctx.textPosition = CGPoint(x: drawX, y: baselineY)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    func drawGradientText(
        text: String,
        x: Double,
        y: Double,
        size: Double,
        colors: [DashColor],
        glowColor: DashColor,
        skew: Double,
        align: DashTextAlign,
        kern: Double,
        horizontal: Bool
    ) {
        let font = fontProvider.makeFont(size: CGFloat(size), weight: .heavy, monoDigits: true, design: currentFontDesign)
        let fallbackColor = colors.last ?? rgba(255.0, 255.0, 255.0)
        var attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): cgColor(fallbackColor)
        ]
        if kern != 0.0 {
            attrs[NSAttributedString.Key(kCTKernAttributeName as String)] = NSNumber(value: kern)
        }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
        var a: CGFloat = 0, d: CGFloat = 0, l: CGFloat = 0
        var width = CGFloat(CTLineGetTypographicBounds(line, &a, &d, &l))
        if kern != 0.0 { width -= CGFloat(kern) }
        let cap = CTFontGetCapHeight(font)

        let x0: CGFloat
        switch align {
        case .left: x0 = CGFloat(x)
        case .center: x0 = CGFloat(x) - width * 0.5
        case .right: x0 = CGFloat(x) - width
        }
        let baseline = CGFloat(y) + cap * 0.5
        let matrix = CGAffineTransform(a: 1, b: 0, c: CGFloat(skew), d: -1, tx: 0, ty: 0)

        // Glow pass
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: scaledShadowBlur(size > 60.0 ? 26 : 12), color: cgColor(glowColor))
        ctx.textMatrix = matrix
        ctx.textPosition = CGPoint(x: x0, y: baseline)
        CTLineDraw(line, ctx)
        ctx.restoreGState()

        // Clipped glyph gradient pass
        let cgColors = colors.map { cgColor($0) } as CFArray
        guard let grad = CGGradient(colorsSpace: colorSpace, colors: cgColors, locations: nil) else { return }
        let glyphPath = CGMutablePath()
        for run in (CTLineGetGlyphRuns(line) as? [CTRun]) ?? [] {
            let count = CTRunGetGlyphCount(run)
            guard count > 0 else { continue }
            let runAttrs = CTRunGetAttributes(run) as NSDictionary
            guard let fontRef = runAttrs[kCTFontAttributeName as String] else { continue }
            let runFont = fontRef as! CTFont
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
            for i in 0..<count {
                var t = CGAffineTransform(a: 1, b: 0, c: CGFloat(skew), d: -1, tx: x0 + positions[i].x, ty: baseline - positions[i].y)
                if let gp = CTFontCreatePathForGlyph(runFont, glyphs[i], &t) {
                    glyphPath.addPath(gp)
                }
            }
        }
        guard !glyphPath.isEmpty else { return }
        ctx.saveGState()
        ctx.addPath(glyphPath)
        ctx.clip()
        let start = horizontal ? CGPoint(x: x0, y: baseline) : CGPoint(x: x0, y: baseline - cap)
        let end = horizontal ? CGPoint(x: x0 + width, y: baseline) : CGPoint(x: x0, y: baseline)
        ctx.drawLinearGradient(grad, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
    }

    func drawImage(
        name: String,
        cx: Double,
        cy: Double,
        width: Double,
        height: Double,
        anchorX: Double,
        anchorY: Double,
        rotationDeg: Double,
        scaleX: Double,
        scaleY: Double,
        alpha: Double,
        additive: Bool
    ) {
        guard alpha > 0.004, width > 0.0, height > 0.0,
              let img = fontProvider.loadImage(named: name) else { return }
        ctx.saveGState()
        ctx.setAlpha(CGFloat(dClamp(alpha, 0.0, 1.0)))
        if additive {
            ctx.setBlendMode(.plusLighter)
        }
        ctx.interpolationQuality = .high
        ctx.translateBy(x: CGFloat(cx), y: CGFloat(cy))
        if rotationDeg != 0.0 {
            ctx.rotate(by: CGFloat(rotationDeg * .pi / 180.0))
        }
        if scaleX != 1.0 || scaleY != 1.0 {
            ctx.scaleBy(x: CGFloat(scaleX), y: CGFloat(scaleY))
        }
        let x0 = -width * anchorX
        let y0 = -height * anchorY
        // Flip local Y inside the flipped top-left-origin CGContext so CGImage draws right-side-up
        ctx.translateBy(x: CGFloat(x0), y: CGFloat(y0 + height))
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        ctx.restoreGState()
    }

    // MARK: - Conversions

    private func cgColor(_ c: DashColor) -> CGColor {
        CGColor(colorSpace: colorSpace, components: [
            CGFloat(c.r / 255.0), CGFloat(c.g / 255.0), CGFloat(c.b / 255.0), CGFloat(c.a)
        ])!
    }

    private func cgRect(_ r: DashRect) -> CGRect {
        CGRect(x: r.x, y: r.y, width: r.width, height: r.height)
    }

    private func cgCap(_ cap: DashLineCap) -> CGLineCap {
        switch cap {
        case .butt: return .butt
        case .round: return .round
        case .square: return .square
        }
    }

    private func cgJoin(_ join: DashLineJoin) -> CGLineJoin {
        switch join {
        case .miter: return .miter
        case .round: return .round
        case .bevel: return .bevel
        }
    }

    private func safeCornerRadius(_ radius: Double, for rect: CGRect) -> CGFloat {
        let minDim = min(rect.width, rect.height)
        guard minDim > 0, radius > 0 else { return 0 }
        let clamped = min(CGFloat(radius), minDim * 0.5)
        // Strict CoreGraphics builds (macOS 14/15, iOS 16–18) assert `2 * r <= minDim`.
        return (clamped * 2.0 > minDim) ? max(0, clamped.nextDown) : clamped
    }

    private func cgPath(_ path: DashPath) -> CGPath {
        let out = CGMutablePath()
        for op in path.ops {
            switch op {
            case .moveTo(let x, let y):
                out.move(to: CGPoint(x: x, y: y))
            case .lineTo(let x, let y):
                out.addLine(to: CGPoint(x: x, y: y))
            case .quadTo(let cpx, let cpy, let x, let y):
                out.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: cpx, y: cpy))
            case .addRect(let rect):
                out.addRect(cgRect(rect))
            case .addRoundedRect(let rect, let radius):
                let r = cgRect(rect)
                guard r.width > 0, r.height > 0 else { continue }
                let cr = safeCornerRadius(radius, for: r)
                if cr > 0 {
                    out.addRoundedRect(in: r, cornerWidth: cr, cornerHeight: cr)
                } else {
                    out.addRect(r)
                }
            case .close:
                out.closeSubpath()
            }
        }
        return out
    }
}

extension TelemetrySnapshot {
    // Apply the cap to the render input only, including custom themes and the fallback HUD.
    func withDashboardSpeedLimit() -> Self {
        guard maxScaleKmh == 25, speedKmh > maxScaleKmh else { return self }
        var snapshot = self
        snapshot.speedKmh = maxScaleKmh
        return snapshot
    }
}
