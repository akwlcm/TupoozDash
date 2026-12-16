// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.navigation

import java.util.Locale
import kotlin.math.abs

enum class NavigationTravelMode(
    val rawValue: String,
    val displayName: String,
    val shortLabel: String
) {
    ELECTROBIKE("electrobike", "电动车骑行", "电动车"),
    MOTORCYCLE("motorcycle", "摩托车导航", "摩托车"),
    BICYCLING("bicycling", "自行车骑行", "自行车");

    companion object {
        fun fromRaw(raw: String?): NavigationTravelMode =
            entries.firstOrNull { it.rawValue == raw } ?: ELECTROBIKE
    }
}

enum class NavigationStatus(val rawValue: String) {
    IDLE("idle"),
    PLANNING("planning"),
    NAVIGATING("navigating"),
    REROUTING("rerouting"),
    ARRIVED("arrived"),
    ERROR("error")
}

enum class NavigationManeuver(val rawValue: String, val shortChineseAction: String) {
    STRAIGHT("straight", "直行"),
    LEFT("left", "左转"),
    RIGHT("right", "右转"),
    SLIGHT_LEFT("slight_left", "左前方"),
    SLIGHT_RIGHT("slight_right", "右前方"),
    SHARP_LEFT("sharp_left", "向左后转"),
    SHARP_RIGHT("sharp_right", "向右后转"),
    U_TURN("u_turn", "掉头"),
    ROUNDABOUT("roundabout", "环岛"),
    ARRIVE("arrive", "到达"),
    UNKNOWN("unknown", "沿路前行");

    companion object {
        fun fromAmapAction(action: String, assistantAction: String = "", instruction: String = ""): NavigationManeuver {
            val combined = "$action $assistantAction".trim()
            matchKeyword(combined)?.let { return it }
            matchKeyword(instruction)?.let { return it }
            return STRAIGHT
        }

        private fun matchKeyword(source: String): NavigationManeuver? {
            if (source.isEmpty()) return null
            return when {
                source.contains("到达") || source.contains("目的地") -> ARRIVE
                source.contains("掉头") || source.contains("调头") -> U_TURN
                source.contains("环岛") -> ROUNDABOUT
                source.contains("左后") -> SHARP_LEFT
                source.contains("右后") -> SHARP_RIGHT
                source.contains("向左前方") || source.contains("左前方") || source.contains("靠左") || source.contains("靠最左") || source.contains("微左") -> SLIGHT_LEFT
                source.contains("向右前方") || source.contains("右前方") || source.contains("靠右") || source.contains("靠最右") || source.contains("微右") -> SLIGHT_RIGHT
                source.contains("左转") -> LEFT
                source.contains("右转") -> RIGHT
                source.contains("直行") -> STRAIGHT
                else -> null
            }
        }
    }
}

data class NavigationGeoPoint(
    val latitude: Double,
    val longitude: Double
) {
    val amapLngLatString: String
        get() = String.format(Locale.US, "%.6f,%.6f", longitude, latitude)

    companion object {
        fun parseAmapLngLat(raw: String): NavigationGeoPoint? {
            val parts = raw.trim().split(',')
            if (parts.size != 2) return null
            val lng = parts[0].trim().toDoubleOrNull() ?: return null
            val lat = parts[1].trim().toDoubleOrNull() ?: return null
            if (!lat.isFinite() || !lng.isFinite() || abs(lat) > 90.0 || abs(lng) > 180.0) return null
            return NavigationGeoPoint(latitude = lat, longitude = lng)
        }
    }
}

data class NavigationPOI(
    val id: String,
    val name: String,
    val address: String,
    val district: String,
    val coordinate: NavigationGeoPoint,
    val distanceMeters: Double? = null
) {
    val subtitle: String
        get() {
            val parts = listOf(district, address).filter { it.isNotEmpty() }
            return if (parts.isEmpty()) "目的地" else parts.joinToString(" · ")
        }
}

data class NavigationRouteStep(
    val instruction: String,
    val roadName: String,
    val orientation: String,
    val distanceMeters: Double,
    val durationSeconds: Double,
    val maneuver: NavigationManeuver,
    val rawAction: String,
    val polyline: List<NavigationGeoPoint>
)

data class NavigationRoute(
    val travelMode: NavigationTravelMode,
    val origin: NavigationGeoPoint,
    val destination: NavigationGeoPoint,
    val destinationName: String,
    val totalDistanceMeters: Double,
    val totalDurationSeconds: Double,
    val steps: List<NavigationRouteStep>,
    val usedLongDistanceFallback: Boolean = false,
    val strategyLabel: String = "",
    val trafficLightsCount: Int? = null,
    val tollsYuan: Double? = null,
    val viaRoads: List<String> = extractMajorViaRoads(steps)
) {
    val viaRoadsSummary: String
        get() = viaRoads.joinToString(" → ")

    fun sampledOverviewPoints(maxPoints: Int = 140): List<NavigationGeoPoint> {
        val cap = maxOf(8, maxPoints)
        val all = ArrayList<NavigationGeoPoint>()
        for (step in steps) {
            for (pt in step.polyline) {
                val last = all.lastOrNull()
                if (last != null && abs(last.latitude - pt.latitude) < 1e-6 && abs(last.longitude - pt.longitude) < 1e-6) {
                    continue
                }
                all.add(pt)
            }
        }
        if (all.size <= cap) return all
        val out = ArrayList<NavigationGeoPoint>(cap)
        val denom = (cap - 1).toDouble()
        val maxIdx = (all.size - 1).toDouble()
        for (i in 0 until cap) {
            val idx = minOf(all.size - 1, Math.round(i / denom * maxIdx).toInt())
            out.add(all[idx])
        }
        return out
    }

    companion object {
        fun extractMajorViaRoads(steps: List<NavigationRouteStep>, limit: Int = 3): List<String> {
            if (limit <= 0 || steps.isEmpty()) return emptyList()
            val totals = LinkedHashMap<String, Double>()
            val firstOrder = LinkedHashMap<String, Int>()
            for ((idx, step) in steps.withIndex()) {
                val name = step.roadName.trim()
                if (name.isEmpty() || name == "无名道路" || name == "内部道路" || name == "无名路") {
                    continue
                }
                totals[name] = (totals[name] ?: 0.0) + maxOf(0.0, step.distanceMeters)
                if (!firstOrder.containsKey(name)) {
                    firstOrder[name] = idx
                }
            }
            return totals.entries
                .sortedWith(compareByDescending<Map.Entry<String, Double>> { it.value }.thenBy { firstOrder[it.key] ?: 0 })
                .take(limit)
                .sortedBy { firstOrder[it.key] ?: 0 }
                .map { it.key }
        }

        fun assignCandidateLabels(routes: List<NavigationRoute>): List<String> {
            if (routes.isEmpty()) return emptyList()
            val minDuration = routes.minOf { it.totalDurationSeconds }
            val minDistance = routes.minOf { it.totalDistanceMeters }
            val lightValues = routes.mapNotNull { it.trafficLightsCount }
            val minLights = if (lightValues.size >= 2) lightValues.minOrNull() else null

            val labels = ArrayList<String>(routes.size)
            val usedTags = HashSet<String>()
            for ((idx, route) in routes.withIndex()) {
                val rawStrat = route.strategyLabel.trim()
                val candidate = when {
                    idx == 0 -> rawStrat.ifEmpty { "推荐路线" }
                    rawStrat.isNotEmpty() && !usedTags.contains(rawStrat) -> rawStrat
                    routes.size > 1 &&
                        route.totalDistanceMeters <= minDistance + 5.0 &&
                        routes.any { it.totalDistanceMeters > minDistance + 80.0 } &&
                        !usedTags.contains("距离最短") -> "距离最短"
                    minLights != null &&
                        route.trafficLightsCount == minLights &&
                        routes.any { (it.trafficLightsCount ?: minLights) > minLights } &&
                        !usedTags.contains("红绿灯最少") -> "红绿灯最少"
                    routes.size > 1 &&
                        route.totalDurationSeconds <= minDuration + 5.0 &&
                        routes.any { it.totalDurationSeconds > minDuration + 30.0 } &&
                        !usedTags.contains("耗时最短") -> "耗时最短"
                    else -> "备选方案 ${idx + 1}"
                }
                usedTags.add(candidate)
                labels.add(candidate)
            }
            return labels
        }
    }
}

data class NavigationMapPoint(
    val x: Double,
    val y: Double
)

/**
 * Render-ready immutable navigation HUD state carried inside `TelemetrySnapshot`.
 * Property names strictly match Swift `NavigationHUDState` for `Tools/sync_themes.py`.
 */
data class NavigationHUDState(
    val status: NavigationStatus = NavigationStatus.IDLE,
    val travelMode: NavigationTravelMode = NavigationTravelMode.ELECTROBIKE,
    val destinationName: String = "",
    val maneuver: NavigationManeuver = NavigationManeuver.STRAIGHT,
    val nextTurnDistanceMeters: Double = 0.0,
    val nextRoadName: String = "",
    val instructionText: String = "",
    val remainingDistanceMeters: Double = 0.0,
    val remainingDurationSeconds: Double = 0.0,
    val routeProgress: Double = 0.0,
    val offRouteMeters: Double = 0.0,
    val hasMapBackdrop: Boolean = false,
    val mapBackdropOffsetX: Double = 0.0,
    val mapBackdropOffsetY: Double = 0.0,
    val mapBackdropScale: Double = 1.0,
    val mapBackdropTilePx: Double = 512.0,
    val mapBackdropToken: Int = 0,
    val mapHeadingDeg: Double = 0.0,
    val riderHeadingDeg: Double = mapHeadingDeg,
    val isNorthUp: Boolean = false,
    val mapScaleMetersPerPx: Double = 1.8,
    val upcomingPoints: List<NavigationMapPoint> = emptyList(),
    val passedPoints: List<NavigationMapPoint> = emptyList(),
    val hasNextTurnPoint: Boolean = false,
    val nextTurnX: Double = 0.0,
    val nextTurnY: Double = 0.0,
    val hasDestPoint: Boolean = false,
    val destX: Double = 0.0,
    val destY: Double = 0.0,
    val isDemoRoute: Boolean = false,
    val simpleMode: Boolean = false
)

object AmapKeyRedactor {
    fun mask(key: String): String {
        val trimmed = key.trim()
        if (trimmed.isEmpty()) return "(未配置)"
        if (trimmed.length <= 8) return "****"
        return "${trimmed.take(4)}****${trimmed.takeLast(4)}"
    }
}
