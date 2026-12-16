// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Errors raised when importing or persisting a per-theme static custom wallpaper.
public enum CustomWallpaperError: LocalizedError, Equatable, Sendable {
    case unsupportedTheme
    case emptyImageData
    case unsupportedFormat
    case imageTooSmall
    case encodeFailed

    public var errorDescription: String? {
        switch self {
        case .unsupportedTheme:
            return "当前主题未声明支持自定义静态壁纸"
        case .emptyImageData:
            return "所选图片为空，请重新选择"
        case .unsupportedFormat:
            return "无法解码所选图片，请选择 JPG / PNG / HEIC / WebP 静态照片"
        case .imageTooSmall:
            return "图片尺寸过小，请选择更清晰的照片"
        case .encodeFailed:
            return "壁纸处理保存失败，请检查存储空间后重试"
        }
    }
}

/// Decoded, orientation-normalized, alpha-flattened, EXIF-stripped static wallpaper ready for storage and rendering.
public struct SanitizedWallpaperImage {
    public let cgImage: CGImage
    public let jpegData: Data
    public let luminance: Double
    public let width: Int
    public let height: Int
}

/// Thread-safe per-theme app-private storage & sanitization pipeline for static custom wallpapers.
///
/// Each opted-in theme (`theme.capabilities.supportsCustomWallpaper`) stores its own sanitized
/// `<theme_id>.jpg` (max edge `1600 px`, EXIF stripped, transparent pixels flattened onto black)
/// alongside per-theme framing & readability config in `configs.json`.
public final class CustomWallpaperStore: @unchecked Sendable {
    public static let maxPixelDimension: Int = 1600
    public static let minPixelDimension: Int = 16
    public static let jpegQuality: CGFloat = 0.90

    private let baseDirectory: URL
    private let lock = NSLock()
    private var cachedConfigs: [String: CustomWallpaperConfig] = [:]

    public static func defaultDirectory() -> URL {
        let fm = FileManager.default
        let appSupport = (try? fm.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )) ?? fm.temporaryDirectory
        return appSupport
            .appendingPathComponent("NinebotDash", isDirectory: true)
            .appendingPathComponent("custom_wallpapers", isDirectory: true)
    }

    public init(baseDirectory: URL = CustomWallpaperStore.defaultDirectory()) {
        self.baseDirectory = baseDirectory
        ensureDirectoryExists()
        self.cachedConfigs = Self.readConfigsFile(at: baseDirectory.appendingPathComponent("configs.json"))
    }

    private static func safeFileStem(for themeId: String) -> String {
        themeId.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "..", with: "_")
    }

    public func imageURL(forThemeId themeId: String) -> URL {
        baseDirectory.appendingPathComponent("\(Self.safeFileStem(for: themeId)).jpg")
    }

    public func imageURL(for theme: DashboardTheme) -> URL {
        imageURL(forThemeId: theme.rawValue)
    }

    public func config(forThemeId themeId: String) -> CustomWallpaperConfig {
        lock.withLock {
            (cachedConfigs[themeId] ?? CustomWallpaperConfig()).clamped()
        }
    }

    public func config(for theme: DashboardTheme) -> CustomWallpaperConfig {
        config(forThemeId: theme.rawValue)
    }

    public func allConfigsById() -> [String: CustomWallpaperConfig] {
        lock.withLock { cachedConfigs.mapValues { $0.clamped() } }
    }

    public func allConfigs() -> [DashboardTheme: CustomWallpaperConfig] {
        let raw = lock.withLock { cachedConfigs }
        var result: [DashboardTheme: CustomWallpaperConfig] = [:]
        for theme in DashboardTheme.allCases where theme.capabilities.supportsCustomWallpaper {
            if let cfg = raw[theme.rawValue] {
                result[theme] = cfg.clamped()
            }
        }
        return result
    }

    public func hasImage(forThemeId themeId: String, supportsCustomWallpaper: Bool) -> Bool {
        guard supportsCustomWallpaper else { return false }
        return FileManager.default.fileExists(atPath: imageURL(forThemeId: themeId).path)
    }

    public func hasImage(for theme: DashboardTheme) -> Bool {
        hasImage(forThemeId: theme.rawValue, supportsCustomWallpaper: theme.capabilities.supportsCustomWallpaper)
    }

    public func themesWithImage() -> Set<DashboardTheme> {
        var set: Set<DashboardTheme> = []
        for theme in DashboardTheme.allCases where hasImage(for: theme) {
            set.insert(theme)
        }
        return set
    }

    public func loadImage(forThemeId themeId: String, supportsCustomWallpaper: Bool) -> CGImage? {
        guard supportsCustomWallpaper else { return nil }
        let url = imageURL(forThemeId: themeId)
        guard FileManager.default.fileExists(atPath: url.path),
              let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            return nil
        }
        return cg
    }

    /// Decodes the persisted sanitized JPEG for `theme` from disk (call off main & render threads).
    public func loadImage(for theme: DashboardTheme) -> CGImage? {
        loadImage(forThemeId: theme.rawValue, supportsCustomWallpaper: theme.capabilities.supportsCustomWallpaper)
    }

    public func saveImportedImage(
        data: Data,
        forThemeId themeId: String,
        supportsCustomWallpaper: Bool
    ) throws -> (image: CGImage, config: CustomWallpaperConfig) {
        guard supportsCustomWallpaper else {
            throw CustomWallpaperError.unsupportedTheme
        }
        let sanitized = try Self.sanitizeAndAnalyze(imageData: data)
        ensureDirectoryExists()
        let dst = imageURL(forThemeId: themeId)
        do {
            try sanitized.jpegData.write(to: dst, options: .atomic)
            var resValues = URLResourceValues()
            resValues.isExcludedFromBackup = true
            var mutableURL = dst
            try? mutableURL.setResourceValues(resValues)
        } catch {
            throw CustomWallpaperError.encodeFailed
        }

        let updatedConfig: CustomWallpaperConfig = lock.withLock {
            let prev = cachedConfigs[themeId] ?? CustomWallpaperConfig()
            let next = CustomWallpaperConfig(
                isEnabled: true,
                zoom: 1.0,
                offsetX: 0.0,
                offsetY: 0.0,
                dimStrength: prev.dimStrength,
                dynamicRidingVeil: prev.dynamicRidingVeil,
                imageLuminance: sanitized.luminance,
                revision: prev.revision + 1
            ).clamped()
            cachedConfigs[themeId] = next
            Self.writeConfigsFile(cachedConfigs, to: baseDirectory.appendingPathComponent("configs.json"))
            return next
        }
        return (sanitized.cgImage, updatedConfig)
    }

    /// Sanitizes raw picked photo bytes, saves `<theme_id>.jpg` atomically, updates `configs.json`,
    /// and returns the ready-to-render `CGImage` and new `CustomWallpaperConfig`.
    public func saveImportedImage(
        data: Data,
        for theme: DashboardTheme
    ) throws -> (image: CGImage, config: CustomWallpaperConfig) {
        try saveImportedImage(data: data, forThemeId: theme.rawValue, supportsCustomWallpaper: theme.capabilities.supportsCustomWallpaper)
    }

    @discardableResult
    public func updateConfig(
        _ config: CustomWallpaperConfig,
        forThemeId themeId: String,
        supportsCustomWallpaper: Bool
    ) -> CustomWallpaperConfig {
        guard supportsCustomWallpaper else {
            return CustomWallpaperConfig(isEnabled: false)
        }
        ensureDirectoryExists()
        return lock.withLock {
            let prevRev = cachedConfigs[themeId]?.revision ?? 0
            var next = config.clamped()
            next.revision = max(prevRev + 1, next.revision)
            cachedConfigs[themeId] = next
            Self.writeConfigsFile(cachedConfigs, to: baseDirectory.appendingPathComponent("configs.json"))
            return next
        }
    }

    /// Updates framing/scrim parameters for `theme`, clamps to safety bounds, bumps revision, and persists.
    @discardableResult
    public func updateConfig(
        _ config: CustomWallpaperConfig,
        for theme: DashboardTheme
    ) -> CustomWallpaperConfig {
        updateConfig(config, forThemeId: theme.rawValue, supportsCustomWallpaper: theme.capabilities.supportsCustomWallpaper)
    }

    public func clearWallpaper(forThemeId themeId: String) {
        let url = imageURL(forThemeId: themeId)
        try? FileManager.default.removeItem(at: url)
        lock.withLock {
            cachedConfigs.removeValue(forKey: themeId)
            Self.writeConfigsFile(cachedConfigs, to: baseDirectory.appendingPathComponent("configs.json"))
        }
    }

    /// Removes the saved wallpaper image and resets config for `theme`.
    public func clearWallpaper(for theme: DashboardTheme) {
        clearWallpaper(forThemeId: theme.rawValue)
    }

    // MARK: - Pure Image Sanitization & Luminance Analysis

    /// Decodes an arbitrary static image (JPG/PNG/HEIC/WebP), applies EXIF orientation, caps the
    /// longest edge to `maxDimension`, composites transparent pixels onto pure black (sRGB), computes
    /// perceived Rec.709 luminance in `[0, 1]`, and re-encodes to EXIF-free baseline JPEG.
    public static func sanitizeAndAnalyze(
        imageData: Data,
        maxDimension: Int = CustomWallpaperStore.maxPixelDimension
    ) throws -> SanitizedWallpaperImage {
        guard !imageData.isEmpty else {
            throw CustomWallpaperError.emptyImageData
        }
        let cappedMax = max(64, maxDimension)
        guard let src = CGImageSourceCreateWithData(imageData as CFData, nil) else {
            throw CustomWallpaperError.unsupportedFormat
        }
        let thumbOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: cappedMax
        ]
        guard let decoded = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary)
                ?? CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            throw CustomWallpaperError.unsupportedFormat
        }
        let w = decoded.width
        let h = decoded.height
        guard w >= minPixelDimension, h >= minPixelDimension else {
            throw CustomWallpaperError.imageTooSmall
        }

        // Flatten onto opaque black sRGB canvas (eliminates transparent PNG/WebP artifacts & wide-gamut drift).
        let srgb = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.noneSkipLast.rawValue
        guard let flatCtx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: srgb,
            bitmapInfo: bitmapInfo
        ) else {
            throw CustomWallpaperError.encodeFailed
        }
        flatCtx.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        flatCtx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        flatCtx.interpolationQuality = .high
        flatCtx.draw(decoded, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let flattened = flatCtx.makeImage() else {
            throw CustomWallpaperError.encodeFailed
        }

        let luminance = computeMeanLuminance(cgImage: flattened, colorSpace: srgb)

        let outData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            outData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw CustomWallpaperError.encodeFailed
        }
        let jpegOpts: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: jpegQuality
        ]
        CGImageDestinationAddImage(dest, flattened, jpegOpts as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw CustomWallpaperError.encodeFailed
        }

        return SanitizedWallpaperImage(
            cgImage: flattened,
            jpegData: outData as Data,
            luminance: luminance,
            width: w,
            height: h
        )
    }

    /// Computes average Rec.709 perceived luminance `[0, 1]` via a fast 32×32 downsample.
    public static func computeMeanLuminance(
        cgImage: CGImage,
        colorSpace: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    ) -> Double {
        let sampleSize = 32
        var pixels = [UInt8](repeating: 0, count: sampleSize * sampleSize * 4)
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.noneSkipLast.rawValue
        guard let ctx = CGContext(
            data: &pixels,
            width: sampleSize,
            height: sampleSize,
            bitsPerComponent: 8,
            bytesPerRow: sampleSize * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return CustomWallpaperConfig.defaultImageLuminance
        }
        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: sampleSize, height: sampleSize))
        var sum = 0.0
        let count = sampleSize * sampleSize
        for i in 0..<count {
            let o = i * 4
            let r = Double(pixels[o]) / 255.0
            let g = Double(pixels[o + 1]) / 255.0
            let b = Double(pixels[o + 2]) / 255.0
            sum += 0.2126 * r + 0.7152 * g + 0.0722 * b
        }
        return min(max(sum / Double(count), 0.0), 1.0)
    }

    // MARK: - Private Helpers

    private func ensureDirectoryExists() {
        try? FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
    }

    private static func readConfigsFile(at url: URL) -> [String: CustomWallpaperConfig] {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([String: CustomWallpaperConfig].self, from: data) else {
            return [:]
        }
        return decoded.mapValues { $0.clamped() }
    }

    private static func writeConfigsFile(_ configs: [String: CustomWallpaperConfig], to url: URL) {
        guard let data = try? JSONEncoder().encode(configs) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
