// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Pure-math geographic coordinate & Web Mercator helpers for Amap cycling navigation.
/// Zero third-party dependencies; bit-for-bit algorithmic twin of Kotlin `GeoCoordMath.kt`.
public enum GeoCoordMath {
    private static let earthRadiusMeters = 6_378_137.0
    private static let gcjA = 6_378_245.0
    private static let gcjEE = 0.00669342162296594323

    public struct ProjectedSegmentResult: Equatable, Sendable {
        public let projectedPoint: NavigationGeoPoint
        public let crossTrackMeters: Double
        public let alongFraction: Double

        public init(projectedPoint: NavigationGeoPoint, crossTrackMeters: Double, alongFraction: Double) {
            self.projectedPoint = projectedPoint
            self.crossTrackMeters = crossTrackMeters
            self.alongFraction = alongFraction
        }
    }

    public struct MercatorPixel: Equatable, Hashable, Sendable {
        public let x: Double
        public let y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    public struct QuantizedTileCell: Equatable, Hashable, Sendable {
        public let zoom: Int
        public let gridX: Int
        public let gridY: Int
        public let center: NavigationGeoPoint
        public let centerWorldPx: MercatorPixel

        public var cacheKey: String {
            "\(zoom)_\(gridX)_\(gridY)"
        }
    }

    /// Tightened mainland China bounding check for WGS-84 -> GCJ-02 offset application.
    /// Excludes Korea, Japan, Vietnam/Laos/Myanmar, and Taiwan outside mainland GCJ-02 coverage,
    /// while preserving border cities such as Xishuangbanna/Mengla, Dongxing, and Dandong.
    public static func isOutOfChina(lat: Double, lng: Double) -> Bool {
        if lng < 73.5 || lng > 135.1 { return true }
        if lat < 18.0 || lat > 53.6 { return true }
        // Exclude Korean peninsula & Japanese islands (e.g. Seoul 37.56, 126.97) while preserving Dandong (39.85..40.13, 124.15..124.40)
        if lng > 124.5 && lat < 39.8 { return true }
        if lng > 122.9 && lat < 37.2 { return true }
        // Exclude Taiwan island & surrounding sea
        if lng > 119.8 && lng < 122.4 && lat > 21.8 && lat < 25.5 { return true }
        // Exclude Northern Vietnam / Laos / Myanmar south of Yunnan/Guangxi (e.g. Hanoi 21.03, 105.85)
        // while preserving Xishuangbanna / Mengla (21.48..22.01, 100.79..101.56) and Dongxing (21.54, 107.97)
        if lat < 21.1 && lng < 108.2 { return true }
        if lat < 22.0 && lng > 103.0 && lng < 107.5 { return true }
        return false
    }

    /// Converts raw GNSS WGS-84 coordinates into GCJ-02 coordinates required by Amap APIs.
    public static func wgs84ToGcj02(_ point: NavigationGeoPoint) -> NavigationGeoPoint {
        if isOutOfChina(lat: point.latitude, lng: point.longitude) {
            return point
        }
        let dLatRaw = transformLat(point.longitude - 105.0, point.latitude - 35.0)
        let dLngRaw = transformLng(point.longitude - 105.0, point.latitude - 35.0)
        let radLat = point.latitude / 180.0 * .pi
        var magic = sin(radLat)
        magic = 1.0 - gcjEE * magic * magic
        let sqrtMagic = sqrt(magic)
        let dLat = (dLatRaw * 180.0) / ((gcjA * (1.0 - gcjEE)) / (magic * sqrtMagic) * .pi)
        let dLng = (dLngRaw * 180.0) / (gcjA / sqrtMagic * cos(radLat) * .pi)
        return NavigationGeoPoint(
            latitude: point.latitude + dLat,
            longitude: point.longitude + dLng
        )
    }

    /// Haversine surface distance in meters between two coordinates.
    public static func haversineMeters(_ a: NavigationGeoPoint, _ b: NavigationGeoPoint) -> Double {
        let lat1 = a.latitude * .pi / 180.0
        let lat2 = b.latitude * .pi / 180.0
        let dLat = (b.latitude - a.latitude) * .pi / 180.0
        let dLng = (b.longitude - a.longitude) * .pi / 180.0
        let sLat = sin(dLat * 0.5)
        let sLng = sin(dLng * 0.5)
        let h = sLat * sLat + cos(lat1) * cos(lat2) * sLng * sLng
        return 2.0 * earthRadiusMeters * asin(min(1.0, sqrt(max(0.0, h))))
    }

    /// Initial compass bearing in degrees [0, 360), where 0 = North, 90 = East.
    public static func initialBearingDeg(from a: NavigationGeoPoint, to b: NavigationGeoPoint) -> Double {
        let lat1 = a.latitude * .pi / 180.0
        let lat2 = b.latitude * .pi / 180.0
        let dLng = (b.longitude - a.longitude) * .pi / 180.0
        let y = sin(dLng) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLng)
        let deg = atan2(y, x) * 180.0 / .pi
        return normalizeDegrees(deg)
    }

    public static func normalizeDegrees(_ deg: Double) -> Double {
        let r = deg.truncatingRemainder(dividingBy: 360.0)
        return r < 0.0 ? r + 360.0 : r
    }

    /// Shortest signed angular delta (target - current) in (-180, +180].
    public static func shortestAngleDeltaDeg(from current: Double, to target: Double) -> Double {
        var delta = normalizeDegrees(target) - normalizeDegrees(current)
        if delta > 180.0 { delta -= 360.0 }
        if delta <= -180.0 { delta += 360.0 }
        return delta
    }

    /// Shortest signed longitude delta (to - from) in (-180, +180].
    public static func shortestLngDeltaDeg(from: Double, to: Double) -> Double {
        var delta = (to - from).truncatingRemainder(dividingBy: 360.0)
        if delta > 180.0 { delta -= 360.0 }
        if delta <= -180.0 { delta += 360.0 }
        return delta
    }

    /// Projects point `p` onto segment `a -> b` in local tangent plane meters.
    public static func projectPointToSegment(
        p: NavigationGeoPoint,
        a: NavigationGeoPoint,
        b: NavigationGeoPoint
    ) -> ProjectedSegmentResult {
        let refLatRad = ((a.latitude + b.latitude) * 0.5) * .pi / 180.0
        let mPerDegLat = 111_132.92
        let mPerDegLng = max(1.0, 111_319.49 * cos(refLatRad))

        let dLngAB = shortestLngDeltaDeg(from: a.longitude, to: b.longitude)
        let dLngAP = shortestLngDeltaDeg(from: a.longitude, to: p.longitude)
        let bx = dLngAB * mPerDegLng
        let by = (b.latitude - a.latitude) * mPerDegLat
        let px = dLngAP * mPerDegLng
        let py = (p.latitude - a.latitude) * mPerDegLat

        let abLenSq = bx * bx + by * by
        let t: Double
        if abLenSq < 1e-6 {
            t = 0.0
        } else {
            t = min(1.0, max(0.0, (px * bx + py * by) / abLenSq))
        }
        let dx = px - bx * t
        let dy = py - by * t
        let dist = sqrt(dx * dx + dy * dy)
        var projLng = a.longitude + dLngAB * t
        if projLng > 180.0 { projLng -= 360.0 }
        if projLng < -180.0 { projLng += 360.0 }
        let projPoint = NavigationGeoPoint(
            latitude: a.latitude + (b.latitude - a.latitude) * t,
            longitude: projLng
        )
        return ProjectedSegmentResult(
            projectedPoint: projPoint,
            crossTrackMeters: dist,
            alongFraction: t
        )
    }

    /// Exact Web Mercator (EPSG:3857) world pixel coordinates at integer zoom level (`256 * 2^zoom` world size).
    public static func latLngToWorldPx(_ point: NavigationGeoPoint, zoom: Int) -> MercatorPixel {
        let clampedLat = min(max(point.latitude, -85.05112878), 85.05112878)
        let worldSize = 256.0 * pow(2.0, Double(zoom))
        let x = (point.longitude + 180.0) / 360.0 * worldSize
        let sinLat = sin(clampedLat * .pi / 180.0)
        let y = (0.5 - log((1.0 + sinLat) / (1.0 - sinLat)) / (4.0 * .pi)) * worldSize
        return MercatorPixel(x: x, y: y)
    }

    /// Inverse Web Mercator world pixel -> lat/lng.
    public static func worldPxToLatLng(_ px: MercatorPixel, zoom: Int) -> NavigationGeoPoint {
        let worldSize = 256.0 * pow(2.0, Double(zoom))
        let lng = px.x / worldSize * 360.0 - 180.0
        let n = .pi - 2.0 * .pi * px.y / worldSize
        let lat = 180.0 / .pi * atan(0.5 * (exp(n) - exp(-n)))
        return NavigationGeoPoint(latitude: lat, longitude: lng)
    }

    /// Ground resolution in meters per Web Mercator pixel at `latitude` and `zoom`.
    public static func metersPerPixel(latitude: Double, zoom: Int) -> Double {
        let worldSize = 256.0 * pow(2.0, Double(zoom))
        return max(0.05, cos(latitude * .pi / 180.0) * 2.0 * .pi * earthRadiusMeters / worldSize)
    }

    /// Quantizes a GCJ-02 point onto a stable Web Mercator tile grid (`gridStepPx` spacing, default 128 px for 512x512 static maps so rotated viewports stay fully covered).
    public static func quantizedTileCell(
        for gcjPoint: NavigationGeoPoint,
        zoom: Int = 16,
        gridStepPx: Double = 128.0
    ) -> QuantizedTileCell {
        let world = latLngToWorldPx(gcjPoint, zoom: zoom)
        let gx = Int(floor(world.x / gridStepPx))
        let gy = Int(floor(world.y / gridStepPx))
        let centerPx = MercatorPixel(
            x: (Double(gx) + 0.5) * gridStepPx,
            y: (Double(gy) + 0.5) * gridStepPx
        )
        let center = worldPxToLatLng(centerPx, zoom: zoom)
        return QuantizedTileCell(
            zoom: zoom,
            gridX: gx,
            gridY: gy,
            center: center,
            centerWorldPx: centerPx
        )
    }

    // MARK: - GCJ-02 Polynomials

    private static func transformLat(_ x: Double, _ y: Double) -> Double {
        var ret = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        ret += (20.0 * sin(y * .pi) + 40.0 * sin(y / 3.0 * .pi)) * 2.0 / 3.0
        ret += (160.0 * sin(y / 12.0 * .pi) + 320.0 * sin(y * .pi / 30.0)) * 2.0 / 3.0
        return ret
    }

    private static func transformLng(_ x: Double, _ y: Double) -> Double {
        var ret = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        ret += (20.0 * sin(x * .pi) + 40.0 * sin(x / 3.0 * .pi)) * 2.0 / 3.0
        ret += (150.0 * sin(x / 12.0 * .pi) + 300.0 * sin(x / 30.0 * .pi)) * 2.0 / 3.0
        return ret
    }
}
