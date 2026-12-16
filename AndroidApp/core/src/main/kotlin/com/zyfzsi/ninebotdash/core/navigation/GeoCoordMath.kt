// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.navigation

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.asin
import kotlin.math.atan
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.floor
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Pure-math geographic coordinate & Web Mercator helpers for Amap cycling navigation.
 * Zero third-party dependencies; algorithmic twin of Swift `GeoCoordMath.swift`.
 */
object GeoCoordMath {
    private const val EARTH_RADIUS_METERS = 6_378_137.0
    private const val GCJ_A = 6_378_245.0
    private const val GCJ_EE = 0.00669342162296594323

    data class ProjectedSegmentResult(
        val projectedPoint: NavigationGeoPoint,
        val crossTrackMeters: Double,
        val alongFraction: Double
    )

    data class MercatorPixel(
        val x: Double,
        val y: Double
    )

    data class QuantizedTileCell(
        val zoom: Int,
        val gridX: Int,
        val gridY: Int,
        val center: NavigationGeoPoint,
        val centerWorldPx: MercatorPixel
    ) {
        val cacheKey: String get() = "${zoom}_${gridX}_${gridY}"
    }

    fun isOutOfChina(lat: Double, lng: Double): Boolean {
        if (lng < 73.5 || lng > 135.1) return true
        if (lat < 18.0 || lat > 53.6) return true
        // Exclude Korean peninsula & Japanese islands (e.g. Seoul 37.56, 126.97) while preserving Dandong (39.85..40.13, 124.15..124.40)
        if (lng > 124.5 && lat < 39.8) return true
        if (lng > 122.9 && lat < 37.2) return true
        // Exclude Taiwan island & surrounding sea
        if (lng > 119.8 && lng < 122.4 && lat > 21.8 && lat < 25.5) return true
        // Exclude Northern Vietnam / Laos / Myanmar south of Yunnan/Guangxi (e.g. Hanoi 21.03, 105.85)
        // while preserving Xishuangbanna / Mengla (21.48..22.01, 100.79..101.56) and Dongxing (21.54, 107.97)
        if (lat < 21.1 && lng < 108.2) return true
        if (lat < 22.0 && lng > 103.0 && lng < 107.5) return true
        return false
    }

    /** Converts raw GNSS WGS-84 coordinates into GCJ-02 coordinates required by Amap APIs. */
    fun wgs84ToGcj02(point: NavigationGeoPoint): NavigationGeoPoint {
        if (isOutOfChina(point.latitude, point.longitude)) {
            return point
        }
        val dLatRaw = transformLat(point.longitude - 105.0, point.latitude - 35.0)
        val dLngRaw = transformLng(point.longitude - 105.0, point.latitude - 35.0)
        val radLat = point.latitude / 180.0 * PI
        var magic = sin(radLat)
        magic = 1.0 - GCJ_EE * magic * magic
        val sqrtMagic = sqrt(magic)
        val dLat = (dLatRaw * 180.0) / ((GCJ_A * (1.0 - GCJ_EE)) / (magic * sqrtMagic) * PI)
        val dLng = (dLngRaw * 180.0) / (GCJ_A / sqrtMagic * cos(radLat) * PI)
        return NavigationGeoPoint(
            latitude = point.latitude + dLat,
            longitude = point.longitude + dLng
        )
    }

    fun haversineMeters(a: NavigationGeoPoint, b: NavigationGeoPoint): Double {
        val lat1 = a.latitude * PI / 180.0
        val lat2 = b.latitude * PI / 180.0
        val dLat = (b.latitude - a.latitude) * PI / 180.0
        val dLng = (b.longitude - a.longitude) * PI / 180.0
        val sLat = sin(dLat * 0.5)
        val sLng = sin(dLng * 0.5)
        val h = sLat * sLat + cos(lat1) * cos(lat2) * sLng * sLng
        return 2.0 * EARTH_RADIUS_METERS * asin(min(1.0, sqrt(max(0.0, h))))
    }

    fun initialBearingDeg(from: NavigationGeoPoint, to: NavigationGeoPoint): Double {
        val lat1 = from.latitude * PI / 180.0
        val lat2 = to.latitude * PI / 180.0
        val dLng = (to.longitude - from.longitude) * PI / 180.0
        val y = sin(dLng) * cos(lat2)
        val x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLng)
        return normalizeDegrees(atan2(y, x) * 180.0 / PI)
    }

    fun normalizeDegrees(deg: Double): Double {
        val r = deg % 360.0
        return if (r < 0.0) r + 360.0 else r
    }

    fun shortestAngleDeltaDeg(from: Double, to: Double): Double {
        var delta = normalizeDegrees(to) - normalizeDegrees(from)
        if (delta > 180.0) delta -= 360.0
        if (delta <= -180.0) delta += 360.0
        return delta
    }

    fun shortestLngDeltaDeg(from: Double, to: Double): Double {
        var delta = (to - from) % 360.0
        if (delta > 180.0) delta -= 360.0
        if (delta <= -180.0) delta += 360.0
        return delta
    }

    fun projectPointToSegment(
        p: NavigationGeoPoint,
        a: NavigationGeoPoint,
        b: NavigationGeoPoint
    ): ProjectedSegmentResult {
        val refLatRad = ((a.latitude + b.latitude) * 0.5) * PI / 180.0
        val mPerDegLat = 111_132.92
        val mPerDegLng = max(1.0, 111_319.49 * cos(refLatRad))

        val dLngAB = shortestLngDeltaDeg(a.longitude, b.longitude)
        val dLngAP = shortestLngDeltaDeg(a.longitude, p.longitude)
        val bx = dLngAB * mPerDegLng
        val by = (b.latitude - a.latitude) * mPerDegLat
        val px = dLngAP * mPerDegLng
        val py = (p.latitude - a.latitude) * mPerDegLat

        val abLenSq = bx * bx + by * by
        val t = if (abLenSq < 1e-6) {
            0.0
        } else {
            min(1.0, max(0.0, (px * bx + py * by) / abLenSq))
        }
        val dx = px - bx * t
        val dy = py - by * t
        val dist = sqrt(dx * dx + dy * dy)
        var projLng = a.longitude + dLngAB * t
        if (projLng > 180.0) projLng -= 360.0
        if (projLng < -180.0) projLng += 360.0
        val proj = NavigationGeoPoint(
            latitude = a.latitude + (b.latitude - a.latitude) * t,
            longitude = projLng
        )
        return ProjectedSegmentResult(proj, dist, t)
    }

    fun latLngToWorldPx(point: NavigationGeoPoint, zoom: Int): MercatorPixel {
        val clampedLat = min(max(point.latitude, -85.05112878), 85.05112878)
        val worldSize = 256.0 * 2.0.pow(zoom.toDouble())
        val x = (point.longitude + 180.0) / 360.0 * worldSize
        val sinLat = sin(clampedLat * PI / 180.0)
        val y = (0.5 - ln((1.0 + sinLat) / (1.0 - sinLat)) / (4.0 * PI)) * worldSize
        return MercatorPixel(x, y)
    }

    fun worldPxToLatLng(px: MercatorPixel, zoom: Int): NavigationGeoPoint {
        val worldSize = 256.0 * 2.0.pow(zoom.toDouble())
        val lng = px.x / worldSize * 360.0 - 180.0
        val n = PI - 2.0 * PI * px.y / worldSize
        val lat = 180.0 / PI * atan(0.5 * (exp(n) - exp(-n)))
        return NavigationGeoPoint(lat, lng)
    }

    fun metersPerPixel(latitude: Double, zoom: Int): Double {
        val worldSize = 256.0 * 2.0.pow(zoom.toDouble())
        return max(0.05, cos(latitude * PI / 180.0) * 2.0 * PI * EARTH_RADIUS_METERS / worldSize)
    }

    fun quantizedTileCell(
        gcjPoint: NavigationGeoPoint,
        zoom: Int = 16,
        gridStepPx: Double = 128.0
    ): QuantizedTileCell {
        val world = latLngToWorldPx(gcjPoint, zoom)
        val gx = floor(world.x / gridStepPx).toInt()
        val gy = floor(world.y / gridStepPx).toInt()
        val centerPx = MercatorPixel(
            x = (gx.toDouble() + 0.5) * gridStepPx,
            y = (gy.toDouble() + 0.5) * gridStepPx
        )
        val center = worldPxToLatLng(centerPx, zoom)
        return QuantizedTileCell(zoom, gx, gy, center, centerPx)
    }

    private fun transformLat(x: Double, y: Double): Double {
        var ret = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * PI) + 20.0 * sin(2.0 * x * PI)) * 2.0 / 3.0
        ret += (20.0 * sin(y * PI) + 40.0 * sin(y / 3.0 * PI)) * 2.0 / 3.0
        ret += (160.0 * sin(y / 12.0 * PI) + 320.0 * sin(y * PI / 30.0)) * 2.0 / 3.0
        return ret
    }

    private fun transformLng(x: Double, y: Double): Double {
        var ret = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * PI) + 20.0 * sin(2.0 * x * PI)) * 2.0 / 3.0
        ret += (20.0 * sin(x * PI) + 40.0 * sin(x / 3.0 * PI)) * 2.0 / 3.0
        ret += (150.0 * sin(x / 12.0 * PI) + 300.0 * sin(x / 30.0 * PI)) * 2.0 / 3.0
        return ret
    }
}
