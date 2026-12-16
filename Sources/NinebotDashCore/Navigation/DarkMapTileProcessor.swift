// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import CoreGraphics
import Foundation
import ImageIO

/// Visual styling mode applied to fetched Amap static map tiles.
public enum MapTileStyleMode: String, Equatable, Sendable {
    case darkCockpit
    case originalDaylight
}

/// Fetches, styles (dark cockpit or original Amap daylight), and LRU-caches quantized Amap static map tiles
/// for crisp lock-screen-safe street backdrops.
public final class DarkMapTileProcessor {
    public struct CachedTile {
        public let cell: GeoCoordMath.QuantizedTileCell
        public let image: CGImage
        public let token: Int
        public let tileSizePx: Int
        public let styleMode: MapTileStyleMode
    }

    public static let tileZoom = 16
    public static let tileSizePx = 512
    public static let fullScreenTileSizePx = 1024
    public static let gridStepPx = 128.0
    public static let fullScreenGridStepPx = 192.0
    private static let maxCachedTiles = 24
    private static let maxFailedCells = 64
    private static let maxConcurrentFetches = 2

    private let lock = NSLock()
    private let client: AmapWebServiceClient
    private var cache: [String: CachedTile] = [:]
    private var lruOrder: [String] = []
    private var inFlightTasks: [String: Task<Void, Never>] = [:]
    private var failedCooldownUntil: [String: Double] = [:]
    private var nextToken: Int = 1
    private var generation: UInt64 = 1
    private var lastApiKeyHash: Int = 0
    private var activeTile: CachedTile?

    public var onLog: ((String) -> Void)?

    public init(client: AmapWebServiceClient = AmapWebServiceClient()) {
        self.client = client
    }

    public func clearCache() {
        let tasksToCancel: [Task<Void, Never>] = lock.withLock {
            generation &+= 1
            let tasks = Array(inFlightTasks.values)
            inFlightTasks.removeAll()
            cache.removeAll()
            lruOrder.removeAll()
            failedCooldownUntil.removeAll()
            activeTile = nil
            return tasks
        }
        for t in tasksToCancel {
            t.cancel()
        }
    }

    /// Returns the best currently cached tile covering `gcjPoint` (and triggers a generation-scoped async fetch if needed).
    public func resolveTile(
        for gcjPoint: NavigationGeoPoint,
        apiKey: String,
        enabled: Bool,
        uptime: Double,
        styleMode: MapTileStyleMode = .darkCockpit,
        fullScreenCoverage: Bool = false
    ) -> CachedTile? {
        guard enabled else {
            return nil
        }
        let cleanKey = AmapWebServiceClient.normalizedKey(apiKey)
        guard !cleanKey.isEmpty else { return nil }

        let reqSizePx = fullScreenCoverage ? Self.fullScreenTileSizePx : Self.tileSizePx
        let reqGridStep = fullScreenCoverage ? Self.fullScreenGridStepPx : Self.gridStepPx
        let targetCell = GeoCoordMath.quantizedTileCell(
            for: gcjPoint,
            zoom: Self.tileZoom,
            gridStepPx: reqGridStep
        )
        let key = (styleMode == .darkCockpit && !fullScreenCoverage)
            ? targetCell.cacheKey
            : "\(styleMode.rawValue)_\(reqSizePx)_\(targetCell.cacheKey)"
        let keyHash = cleanKey.hashValue
        let holdReachPx = fullScreenCoverage ? 310.0 : 156.0

        var fetchGeneration: UInt64?
        var cancelledOldTasks: [Task<Void, Never>] = []
        let bestCached: CachedTile? = lock.withLock {
            if lastApiKeyHash != 0 && lastApiKeyHash != keyHash {
                generation &+= 1
                cancelledOldTasks = Array(inFlightTasks.values)
                inFlightTasks.removeAll()
                cache.removeAll()
                lruOrder.removeAll()
                failedCooldownUntil.removeAll()
                activeTile = nil
            }
            lastApiKeyHash = keyHash

            if let hit = cache[key] {
                touchLRULocked(key)
                activeTile = hit
                return hit
            }
            let cooldownUntil = failedCooldownUntil[key] ?? 0.0
            if inFlightTasks[key] == nil && inFlightTasks.count < Self.maxConcurrentFetches && uptime >= cooldownUntil {
                fetchGeneration = generation
            }
            // Keep showing previously cached matching-style tile only while rider stays safely within its rotated viewport coverage
            if let prev = activeTile, prev.styleMode == styleMode, prev.tileSizePx == reqSizePx {
                let riderWorld = GeoCoordMath.latLngToWorldPx(gcjPoint, zoom: prev.cell.zoom)
                let dx = abs(riderWorld.x - prev.cell.centerWorldPx.x)
                let dy = abs(riderWorld.y - prev.cell.centerWorldPx.y)
                if dx <= holdReachPx && dy <= holdReachPx {
                    return prev
                }
            }
            return nil
        }

        for t in cancelledOldTasks {
            t.cancel()
        }

        if let gen = fetchGeneration {
            let task = Task<Void, Never>.detached(priority: .utility) { [weak self] in
                guard let self else { return }
                await self.fetchAndStyleTile(
                    cacheKey: key,
                    cell: targetCell,
                    sizePx: reqSizePx,
                    styleMode: styleMode,
                    apiKey: cleanKey,
                    expectedGeneration: gen
                )
            }
            let shouldCancelImmediately: Bool = lock.withLock {
                if generation != gen || inFlightTasks[key] != nil {
                    return true
                }
                inFlightTasks[key] = task
                return false
            }
            if shouldCancelImmediately {
                task.cancel()
            }
        }
        return bestCached
    }

    private func fetchAndStyleTile(
        cacheKey key: String,
        cell: GeoCoordMath.QuantizedTileCell,
        sizePx: Int,
        styleMode: MapTileStyleMode,
        apiKey: String,
        expectedGeneration: UInt64
    ) async {
        do {
            try Task.checkCancellation()
            let data = try await client.fetchStaticMapPNG(
                key: apiKey,
                centerGcj02: cell.center,
                zoom: cell.zoom,
                sizePx: sizePx
            )
            try Task.checkCancellation()
            let decoded: CGImage?
            switch styleMode {
            case .darkCockpit:
                decoded = Self.decodeAndDarkStyle(pngData: data)
            case .originalDaylight:
                decoded = Self.decodeOriginalDaylight(pngData: data)
            }
            guard let styled = decoded else {
                throw AmapNavigationError.invalidResponse
            }
            lock.withLock {
                guard generation == expectedGeneration else { return }
                inFlightTasks.removeValue(forKey: key)
                failedCooldownUntil.removeValue(forKey: key)
                let tok = nextToken
                nextToken += 1
                let actualTilePx = (styled.width == styled.height && styled.width >= 256) ? styled.width : sizePx
                let entry = CachedTile(cell: cell, image: styled, token: tok, tileSizePx: actualTilePx, styleMode: styleMode)
                cache[key] = entry
                touchLRULocked(key)
                evictIfNeededLocked()
                activeTile = entry
            }
        } catch is CancellationError {
            lock.withLock {
                if generation == expectedGeneration {
                    inFlightTasks.removeValue(forKey: key)
                }
            }
        } catch {
            let now = ProcessInfo.processInfo.systemUptime
            let shouldLog: Bool = lock.withLock {
                guard generation == expectedGeneration else { return false }
                inFlightTasks.removeValue(forKey: key)
                failedCooldownUntil[key] = now + 20.0
                trimFailedCooldownsLocked(now: now)
                return true
            }
            if shouldLog {
                let category = (error as? AmapNavigationError)?.diagnosticCategory ?? "tile_error"
                onLog?("暗黑街道底图加载降级（cell=\(key), code=\(category)）")
            }
        }
    }

    private func touchLRULocked(_ key: String) {
        if let idx = lruOrder.firstIndex(of: key) {
            lruOrder.remove(at: idx)
        }
        lruOrder.append(key)
    }

    private func evictIfNeededLocked() {
        while lruOrder.count > Self.maxCachedTiles {
            let oldest = lruOrder.removeFirst()
            cache.removeValue(forKey: oldest)
        }
    }

    private func trimFailedCooldownsLocked(now: Double) {
        if failedCooldownUntil.count <= Self.maxFailedCells { return }
        failedCooldownUntil = failedCooldownUntil.filter { $0.value > now }
        while failedCooldownUntil.count > Self.maxFailedCells {
            if let earliest = failedCooldownUntil.min(by: { $0.value < $1.value })?.key {
                failedCooldownUntil.removeValue(forKey: earliest)
            } else {
                break
            }
        }
    }

    /// Eagerly decodes Amap's original daylight static map PNG into an uncompressed opaque RGB `CGImage`.
    public static func decodeOriginalDaylight(pngData: Data) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(pngData as CFData, nil),
              let raw = CGImageSourceCreateImageAtIndex(src, 0, nil),
              raw.width > 0, raw.height > 0 else {
            return nil
        }
        let w = raw.width
        let h = raw.height
        let bytesPerRow = w * 4
        let cs = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.noneSkipLast.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: cs,
            bitmapInfo: bitmapInfo
        ) else {
            return raw
        }
        ctx.draw(raw, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage() ?? raw
    }

    /// Converts Amap's daylight static map PNG into a sleek high-contrast dark cockpit street map.
    /// Pure CoreGraphics CPU pass (~4 ms for 512x512).
    public static func decodeAndDarkStyle(pngData: Data) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(pngData as CFData, nil),
              let raw = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            return nil
        }
        let w = raw.width
        let h = raw.height
        guard w > 0, h > 0 else { return nil }

        let bytesPerRow = w * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * h)
        let cs = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue

        guard let ctx = CGContext(
            data: &pixels,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: cs,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }
        ctx.draw(raw, in: CGRect(x: 0, y: 0, width: w, height: h))

        let count = w * h
        for i in 0..<count {
            let off = i * 4
            let r = Int(pixels[off])
            let g = Int(pixels[off + 1])
            let b = Int(pixels[off + 2])

            let (nr, ng, nb) = transformDaylightMapPixel(r: r, g: g, b: b)
            pixels[off] = nr
            pixels[off + 1] = ng
            pixels[off + 2] = nb
            pixels[off + 3] = 255
        }

        return ctx.makeImage()
    }

    /// Deterministic daylight-to-dark-cockpit pixel shader shared algorithmically with Android `AndroidDarkMapTileManager`.
    public static func transformDaylightMapPixel(r: Int, g: Int, b: Int) -> (UInt8, UInt8, UInt8) {
        let maxC = max(r, max(g, b))
        let minC = min(r, min(g, b))
        let sat = maxC - minC
        let lum = (r * 77 + g * 150 + b * 29) >> 8

        if b > r + 18 && b > 175 && sat > 18 {
            return (7, 24, 48)
        }
        if g > r + 10 && g >= b + 4 && lum > 150 {
            return (10, 30, 26)
        }
        if r > b + 28 && g > b + 12 && r > 200 {
            return (54, 84, 118)
        }
        if lum >= 249 && sat <= 6 {
            return (34, 50, 74)
        }
        if lum >= 224 && sat <= 18 {
            return (9, 14, 24)
        }
        if lum >= 186 {
            let k = max(0, min(255, 245 - lum))
            let cr = min(255, 16 + (k * 3) / 5)
            let cg = min(255, 24 + (k * 4) / 5)
            let cb = min(255, 38 + k)
            return (UInt8(cr), UInt8(cg), UInt8(cb))
        }
        let inv = max(0, min(255, 215 - lum))
        let cr = min(130, 28 + inv / 3)
        let cg = min(168, 44 + (inv * 2) / 5)
        let cb = min(204, 64 + inv / 2)
        return (UInt8(cr), UInt8(cg), UInt8(cb))
    }
}
