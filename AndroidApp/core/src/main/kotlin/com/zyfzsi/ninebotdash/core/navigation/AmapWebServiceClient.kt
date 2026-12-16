// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.navigation

import java.io.ByteArrayOutputStream
import java.io.IOException
import java.net.HttpURLConnection
import java.net.SocketTimeoutException
import java.net.URL
import java.net.URLEncoder
import java.nio.charset.StandardCharsets
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

class AmapNavigationException(
    val code: String,
    override val message: String
) : Exception(message) {
    /** Safe allowlisted category tag for diagnostic logs ONLY (never contains raw keys, URLs, or provider text). */
    val diagnosticCategory: String
        get() = code.filter { it in 'a'..'z' || it in 'A'..'Z' || it in '0'..'9' || it == '_' }
            .ifEmpty { "service_error" }
}

/**
 * Pure Kotlin JVM client for Amap Web Service e-bike, motorcycle & bicycle navigation.
 * Zero third-party dependencies (includes strict built-in RFC 8259 JSON parser so `:core` stays Android-free).
 */
class AmapWebServiceClient(
    private val timeoutMs: Int = 10_000,
    private val routeTimeoutMs: Int = 25_000,
    private val connectionOpener: ((URL) -> HttpURLConnection)? = null,
    private val customTextLoader: ((String, Map<String, String>) -> String)? = null
) {
    data class DirectionRequest(
        val path: String,
        val params: LinkedHashMap<String, String>
    )

    companion object {
        const val BASE_URL = "https://restapi.amap.com"
        /** Straight-line threshold (30 km) above which two-wheeler `20802`/`20003`/empty failures fall back to no-highway driving. */
        const val LONG_DISTANCE_FALLBACK_MIN_STRAIGHT_METERS = 30_000.0
        /** Amap v5 `/v5/direction/driving` strategies: `35` = no highway (default for motorcycles & long-distance fallback), `32` = Amap recommended. */
        const val DRIVING_STRATEGY_AVOID_HIGHWAY = "35"
        const val DRIVING_STRATEGY_ALLOW_HIGHWAY = "32"

        fun normalizedKey(raw: String): String = raw.trim()

        fun isPlausibleKey(raw: String): Boolean {
            val k = normalizedKey(raw)
            if (k.length !in 16..64) return false
            return k.all { it in 'a'..'z' || it in 'A'..'Z' || it in '0'..'9' || it == '_' || it == '-' }
        }

        /** Maps Amap `infocode` to fixed plain Chinese messages (NEVER forwards raw provider `info` text). */
        fun friendlyErrorMessage(infocode: String, rawInfo: String = ""): String {
            @Suppress("UNUSED_VARIABLE")
            val ignored = rawInfo
            return when (infocode) {
                "10001" -> "高德 Key 无效或已停用，请核对后重新保存"
                "10002" -> "当前高德 Key 未开通该地图服务权限"
                "10003" -> "高德 Key 今日免费额度已用完，请明日再试"
                "10004" -> "请求过于频繁，请稍后再试"
                "10009" -> "Key 类型不匹配：请在高德控制台新建服务平台为「Web服务」的 Key"
                "10010", "10011", "10012" -> "高德 Key 访问受限，请检查控制台白名单或权限设置"
                "10020", "10021" -> "高德 Key 账号额度受限，请检查控制台实名认证状态"
                "20000" -> "导航请求参数无效，请检查定位和目的地后重试"
                "20003" -> "地图算路服务返回未知错误，请稍后重试"
                "20800" -> "起终点不在中国大陆服务范围内，请检查定位或目的地"
                "20801" -> "起点或终点附近未找到可通行道路，请微调地点重试"
                "20802" -> "路线规划失败，请微调起终点或换个目的地重试"
                "20803" -> "起终点距离过远，超出当前模式的单次规划范围"
                "30000", "30001", "30002", "30003" -> "地图算路引擎响应超时或异常，请稍后重试"
                else -> "高德地图服务暂不可用，请稍后重试"
            }
        }

        /**
         * Builds the Amap v5 direction endpoint path and query parameters for a given travel mode.
         * Note: Amap `/v5/direction/motor` is a paid business-contract API unavailable to personal Web Service keys,
         * so `MOTORCYCLE` uses the free `/v5/direction/driving` endpoint (defaulting to `strategy=35` no-highway).
         */
        fun buildDirectionRequest(
            key: String,
            originGcj02: NavigationGeoPoint,
            destinationGcj02: NavigationGeoPoint,
            mode: NavigationTravelMode,
            avoidHighwayForMotorcycle: Boolean = true,
            alternativeRouteCount: Int = 1
        ): DirectionRequest {
            val params = LinkedHashMap<String, String>()
            params["key"] = key
            params["origin"] = originGcj02.amapLngLatString
            params["destination"] = destinationGcj02.amapLngLatString
            val path = when (mode) {
                NavigationTravelMode.ELECTROBIKE -> "/v5/direction/electrobike"
                NavigationTravelMode.BICYCLING -> "/v5/direction/bicycling"
                NavigationTravelMode.MOTORCYCLE -> {
                    params["strategy"] = if (avoidHighwayForMotorcycle) {
                        DRIVING_STRATEGY_AVOID_HIGHWAY
                    } else {
                        DRIVING_STRATEGY_ALLOW_HIGHWAY
                    }
                    "/v5/direction/driving"
                }
            }
            val clampedAlt = max(1, min(3, alternativeRouteCount))
            if (clampedAlt > 1) {
                params["alternative_route"] = clampedAlt.toString()
            }
            params["show_fields"] = "cost,navi,polyline"
            return DirectionRequest(path = path, params = params)
        }

        /**
         * Decides whether a two-wheeler (`ELECTROBIKE`/`BICYCLING`) routing error should transparently fall back
         * to no-highway `/v5/direction/driving` so long-distance navigation succeeds instead of failing with `20803`.
         */
        fun shouldFallbackToLongDistanceDriving(
            error: AmapNavigationException,
            mode: NavigationTravelMode,
            straightDistanceMeters: Double
        ): Boolean {
            if (mode != NavigationTravelMode.ELECTROBIKE && mode != NavigationTravelMode.BICYCLING) {
                return false
            }
            if (error.code == "infocode_20803") {
                return true
            }
            if (straightDistanceMeters >= LONG_DISTANCE_FALLBACK_MIN_STRAIGHT_METERS) {
                if (error.code == "infocode_20802" || error.code == "infocode_20003" || error.code == "EMPTY_ROUTE") {
                    return true
                }
            }
            return false
        }

        fun buildStaticMapUrl(
            rawKey: String,
            centerGcj02: NavigationGeoPoint,
            zoom: Int = 16,
            sizePx: Int = 512
        ): String? {
            val key = normalizedKey(rawKey)
            if (key.isEmpty()) return null
            val z = max(3, min(17, zoom))
            val loc = encodeQueryComponent(centerGcj02.amapLngLatString)
            val k = encodeQueryComponent(key)
            return "$BASE_URL/v3/staticmap?key=$k&location=$loc&zoom=$z&size=${sizePx}*${sizePx}&scale=1"
        }

        private fun encodeQueryComponent(value: String): String =
            URLEncoder.encode(value, "UTF-8").replace("+", "%20")

        // MARK: - Pure Offline-Testable Parsers

        fun parseInputTipsResponse(
            jsonText: String,
            nearGcj02: NavigationGeoPoint? = null
        ): List<NavigationPOI> {
            val root = parseJsonObject(jsonText)
            checkStatus(root)
            val tips = root["tips"] as? List<*> ?: return emptyList()
            val out = ArrayList<NavigationPOI>(tips.size)
            for ((idx, entry) in tips.withIndex()) {
                val item = entry as? Map<*, *> ?: continue
                val locStr = stringVal(item["location"])
                val coord = NavigationGeoPoint.parseAmapLngLat(locStr) ?: continue
                val name = stringVal(item["name"])
                if (name.isEmpty()) continue
                val id = stringVal(item["id"]).ifEmpty { "tip_${idx}_$locStr" }
                val address = stringVal(item["address"])
                val district = stringVal(item["district"])
                val dist = nearGcj02?.let { GeoCoordMath.haversineMeters(it, coord) }
                out.add(NavigationPOI(id, name, address, district, coord, dist))
            }
            return out
        }

        fun parsePlaceTextResponse(
            jsonText: String,
            nearGcj02: NavigationGeoPoint? = null
        ): List<NavigationPOI> {
            val root = parseJsonObject(jsonText)
            checkStatus(root)
            val pois = root["pois"] as? List<*> ?: return emptyList()
            val out = ArrayList<NavigationPOI>(pois.size)
            for ((idx, entry) in pois.withIndex()) {
                val item = entry as? Map<*, *> ?: continue
                val locStr = stringVal(item["location"])
                val coord = NavigationGeoPoint.parseAmapLngLat(locStr) ?: continue
                val name = stringVal(item["name"])
                if (name.isEmpty()) continue
                val id = stringVal(item["id"]).ifEmpty { "poi_${idx}_$locStr" }
                val address = stringVal(item["address"])
                val city = stringVal(item["cityname"])
                val ad = stringVal(item["adname"])
                val district = when {
                    ad.isEmpty() -> city
                    city.isEmpty() || city == ad -> ad
                    else -> "$city$ad"
                }
                val dist = nearGcj02?.let { GeoCoordMath.haversineMeters(it, coord) }
                out.add(NavigationPOI(id, name, address, district, coord, dist))
            }
            return out
        }

        fun parseDirectionV5Response(
            jsonText: String,
            mode: NavigationTravelMode,
            fallbackOrigin: NavigationGeoPoint,
            fallbackDestination: NavigationGeoPoint,
            destinationName: String,
            usedLongDistanceFallback: Boolean = false
        ): NavigationRoute {
            val routes = parseDirectionV5Routes(
                jsonText = jsonText,
                mode = mode,
                fallbackOrigin = fallbackOrigin,
                fallbackDestination = fallbackDestination,
                destinationName = destinationName,
                usedLongDistanceFallback = usedLongDistanceFallback,
                maxRoutes = 1
            )
            return routes.firstOrNull()
                ?: throw AmapNavigationException("EMPTY_ROUTE", "未找到可用路线，请换个目的地重试")
        }

        fun parseDirectionV5Routes(
            jsonText: String,
            mode: NavigationTravelMode,
            fallbackOrigin: NavigationGeoPoint,
            fallbackDestination: NavigationGeoPoint,
            destinationName: String,
            usedLongDistanceFallback: Boolean = false,
            maxRoutes: Int = 3
        ): List<NavigationRoute> {
            val root = parseJsonObject(jsonText)
            checkStatus(root)
            val routeObj = root["route"] as? Map<*, *>
                ?: throw AmapNavigationException("EMPTY_ROUTE", "未找到可用路线，请换个目的地重试")
            val paths = routeObj["paths"] as? List<*>
                ?: throw AmapNavigationException("EMPTY_ROUTE", "未找到可用路线，请换个目的地重试")
            if (paths.isEmpty()) {
                throw AmapNavigationException("EMPTY_ROUTE", "未找到可用路线，请换个目的地重试")
            }

            val origin = NavigationGeoPoint.parseAmapLngLat(stringVal(routeObj["origin"])) ?: fallbackOrigin
            val dest = NavigationGeoPoint.parseAmapLngLat(stringVal(routeObj["destination"])) ?: fallbackDestination
            val safeName = destinationName.ifEmpty { "目的地" }
            val limit = max(1, min(3, maxRoutes))
            val routes = ArrayList<NavigationRoute>(min(paths.size, limit))

            for (rawPath in paths) {
                if (routes.size >= limit) break
                val pathMap = rawPath as? Map<*, *> ?: continue
                val parsed = parseSingleDirectionPath(
                    bestPath = pathMap,
                    mode = mode,
                    origin = origin,
                    destination = dest,
                    destinationName = safeName,
                    usedLongDistanceFallback = usedLongDistanceFallback
                ) ?: continue
                val isDup = routes.any { existing ->
                    abs(existing.totalDistanceMeters - parsed.totalDistanceMeters) < 5.0 &&
                        abs(existing.totalDurationSeconds - parsed.totalDurationSeconds) < 5.0 &&
                        existing.viaRoads == parsed.viaRoads &&
                        existing.steps.size == parsed.steps.size
                }
                if (!isDup) {
                    routes.add(parsed)
                }
            }

            if (routes.isEmpty()) {
                throw AmapNavigationException("EMPTY_ROUTE", "未找到可用路线，请换个目的地重试")
            }
            return routes
        }

        private fun parseSingleDirectionPath(
            bestPath: Map<*, *>,
            mode: NavigationTravelMode,
            origin: NavigationGeoPoint,
            destination: NavigationGeoPoint,
            destinationName: String,
            usedLongDistanceFallback: Boolean
        ): NavigationRoute? {
            val pathDist = finiteNonNegativeDouble(bestPath["distance"]) ?: 0.0
            val pathCost = bestPath["cost"] as? Map<*, *>
            val pathDur = finiteNonNegativeDouble(bestPath["duration"])
                ?: finiteNonNegativeDouble(pathCost?.get("duration"))
                ?: 0.0
            val rawStrategy = stringVal(bestPath["strategy"])
            val strategyLabel = if (rawStrategy.isNotEmpty() && !rawStrategy.all { it in '0'..'9' }) rawStrategy else ""
            val pathLights = finiteNonNegativeDouble(pathCost?.get("traffic_lights"))
                ?: finiteNonNegativeDouble(bestPath["traffic_lights"])
            val pathTolls = finiteNonNegativeDouble(pathCost?.get("tolls"))
                ?: finiteNonNegativeDouble(bestPath["tolls"])

            val rawSteps = bestPath["steps"] as? List<*> ?: emptyList<Any>()
            val steps = ArrayList<NavigationRouteStep>(rawSteps.size)
            var sumDist = 0.0
            var sumDur = 0.0
            var summedStepLights = 0
            var hasStepLights = false

            for (rawStep in rawSteps) {
                val stepObj = rawStep as? Map<*, *> ?: continue
                val instruction = stringVal(stepObj["instruction"])
                val roadName = stringVal(stepObj["road_name"])
                val orientation = stringVal(stepObj["orientation"])
                val poly = parsePolyline(stringVal(stepObj["polyline"]))
                if (poly.isEmpty()) continue

                val geoLen = polylineLengthMeters(poly)
                val parsedDist = finiteNonNegativeDouble(stepObj["step_distance"])
                    ?: finiteNonNegativeDouble(stepObj["distance"])
                    ?: 0.0
                val stepDist = if (parsedDist > 0.0) parsedDist else geoLen
                val stepCost = stepObj["cost"] as? Map<*, *>
                val fallbackSpeedMps = when (mode) {
                    NavigationTravelMode.MOTORCYCLE -> 13.9
                    NavigationTravelMode.ELECTROBIKE -> if (usedLongDistanceFallback) 8.5 else 5.5
                    NavigationTravelMode.BICYCLING -> 3.8
                }
                val stepDur = finiteNonNegativeDouble(stepCost?.get("duration"))
                    ?: finiteNonNegativeDouble(stepObj["duration"])
                    ?: max(1.0, stepDist / fallbackSpeedMps)
                val sLights = finiteNonNegativeDouble(stepCost?.get("traffic_lights"))
                if (sLights != null) {
                    summedStepLights += Math.round(sLights).toInt()
                    hasStepLights = true
                }
                val naviObj = (stepObj["navi"] as? Map<*, *>) ?: (stepCost?.get("navi") as? Map<*, *>)
                val rawAction = stringVal(naviObj?.get("action")).ifEmpty { stringVal(stepObj["action"]) }
                val assistAction = stringVal(naviObj?.get("assistant_action")).ifEmpty { stringVal(stepObj["assistant_action"]) }
                val maneuver = NavigationManeuver.fromAmapAction(rawAction, assistAction, instruction)
                sumDist += stepDist
                sumDur += stepDur
                steps.add(
                    NavigationRouteStep(
                        instruction = instruction,
                        roadName = roadName,
                        orientation = orientation,
                        distanceMeters = stepDist,
                        durationSeconds = stepDur,
                        maneuver = maneuver,
                        rawAction = rawAction,
                        polyline = poly
                    )
                )
            }

            if (steps.isEmpty()) return null

            val resolvedLights = pathLights?.let { Math.round(it).toInt() }
                ?: if (hasStepLights) summedStepLights else null
            return NavigationRoute(
                travelMode = mode,
                origin = origin,
                destination = destination,
                destinationName = destinationName,
                totalDistanceMeters = if (pathDist > 0.0) pathDist else sumDist,
                totalDurationSeconds = if (pathDur > 0.0) pathDur else sumDur,
                steps = steps,
                usedLongDistanceFallback = usedLongDistanceFallback,
                strategyLabel = strategyLabel,
                trafficLightsCount = resolvedLights,
                tollsYuan = pathTolls,
                viaRoads = NavigationRoute.extractMajorViaRoads(steps)
            )
        }

        fun parsePolyline(raw: String): List<NavigationGeoPoint> {
            if (raw.isEmpty()) return emptyList()
            val pairs = raw.split(';')
            val pts = ArrayList<NavigationGeoPoint>(pairs.size)
            for (pair in pairs) {
                val pt = NavigationGeoPoint.parseAmapLngLat(pair) ?: continue
                val last = pts.lastOrNull()
                if (last != null && abs(last.latitude - pt.latitude) < 1e-7 && abs(last.longitude - pt.longitude) < 1e-7) {
                    continue
                }
                pts.add(pt)
            }
            return pts
        }

        private fun polylineLengthMeters(pts: List<NavigationGeoPoint>): Double {
            if (pts.size < 2) return 0.0
            var total = 0.0
            for (i in 0 until pts.size - 1) {
                total += GeoCoordMath.haversineMeters(pts[i], pts[i + 1])
            }
            return total
        }

        private fun checkStatus(root: Map<String, Any?>) {
            val status = stringVal(root["status"])
            if (status == "1") return
            val infocode = stringVal(root["infocode"])
            throw AmapNavigationException(
                code = if (infocode.isEmpty()) "SERVICE_ERROR" else "infocode_$infocode",
                message = friendlyErrorMessage(infocode)
            )
        }

        private fun stringVal(raw: Any?): String = when (raw) {
            is String -> raw.trim()
            is Number -> raw.toString()
            else -> ""
        }

        private fun finiteNonNegativeDouble(raw: Any?): Double? = when (raw) {
            is Number -> raw.toDouble().takeIf { it.isFinite() && it >= 0.0 && it <= 1e8 }
            is String -> raw.trim().toDoubleOrNull()?.takeIf { it.isFinite() && it >= 0.0 && it <= 1e8 }
            else -> null
        }

        @Suppress("UNCHECKED_CAST")
        internal fun parseJsonObject(text: String): Map<String, Any?> {
            val parsed = try {
                MiniJsonParser(text).parse()
            } catch (_: Throwable) {
                throw AmapNavigationException("PARSE_ERROR", "地图服务返回格式异常，请稍后重试")
            }
            return parsed as? Map<String, Any?>
                ?: throw AmapNavigationException("INVALID_RESPONSE", "地图服务返回格式异常，请稍后重试")
        }
    }

    // MARK: - Live Synchronous Requests (call off main thread)

    /** Verifies BOTH place search and cycling routing permission on the user's Key. */
    fun validateKey(rawKey: String) {
        val key = normalizedKey(rawKey)
        if (key.isEmpty()) throw AmapNavigationException("MISSING_KEY", "请先配置您自己的高德地图 Key")
        if (!isPlausibleKey(key)) throw AmapNavigationException("INVALID_KEY", "高德地图 Key 格式无效，请检查是否完整复制")
        searchInputTips(key, "天安门", null)
        val probeOrigin = NavigationGeoPoint(39.9977, 116.4806)
        val probeDest = NavigationGeoPoint(39.9997, 116.4806)
        planCyclingRoute(
            rawKey = key,
            originGcj02 = probeOrigin,
            destinationGcj02 = probeDest,
            destinationName = "验证路线",
            mode = NavigationTravelMode.ELECTROBIKE,
            allowLongDistanceFallback = false
        )
    }

    fun searchInputTips(
        rawKey: String,
        keywords: String,
        nearGcj02: NavigationGeoPoint?
    ): List<NavigationPOI> {
        val key = normalizedKey(rawKey)
        if (key.isEmpty()) throw AmapNavigationException("MISSING_KEY", "请先配置您自己的高德地图 Key")
        val q = keywords.trim()
        if (q.isEmpty()) return emptyList()

        val params = LinkedHashMap<String, String>()
        params["key"] = key
        params["keywords"] = q
        params["datatype"] = "poi"
        if (nearGcj02 != null) {
            params["location"] = nearGcj02.amapLngLatString
        }
        val body = httpGetText("/v3/assistant/inputtips", params)
        return parseInputTipsResponse(body, nearGcj02)
    }

    /** Searches POIs with documented `/v5/place/around` locality bias first, falling back to `/v5/place/text`. */
    fun searchPlaceText(
        rawKey: String,
        keywords: String,
        nearGcj02: NavigationGeoPoint?,
        pageSize: Int = 15
    ): List<NavigationPOI> {
        val key = normalizedKey(rawKey)
        if (key.isEmpty()) throw AmapNavigationException("MISSING_KEY", "请先配置您自己的高德地图 Key")
        val q = keywords.trim()
        if (q.isEmpty()) return emptyList()
        val clampedPage = max(1, min(25, pageSize)).toString()

        if (nearGcj02 != null) {
            val aroundParams = LinkedHashMap<String, String>()
            aroundParams["key"] = key
            aroundParams["keywords"] = q
            aroundParams["location"] = nearGcj02.amapLngLatString
            aroundParams["radius"] = "50000"
            aroundParams["sortrule"] = "weight"
            aroundParams["page_size"] = clampedPage
            val localHits = runCatching {
                val aroundBody = httpGetText("/v5/place/around", aroundParams)
                parsePlaceTextResponse(aroundBody, nearGcj02)
            }.getOrNull()
            if (!localHits.isNullOrEmpty()) {
                return localHits
            }
        }

        val params = LinkedHashMap<String, String>()
        params["key"] = key
        params["keywords"] = q
        params["page_size"] = clampedPage
        val body = httpGetText("/v5/place/text", params)
        return parsePlaceTextResponse(body, nearGcj02)
    }

    /** Plans up to `maxAlternatives` (1..3) candidate routes for user selection, with automatic long-distance fallback. */
    fun planRouteOptions(
        rawKey: String,
        originGcj02: NavigationGeoPoint,
        destinationGcj02: NavigationGeoPoint,
        destinationName: String,
        mode: NavigationTravelMode,
        avoidHighwayForMotorcycle: Boolean = true,
        maxAlternatives: Int = 3,
        allowLongDistanceFallback: Boolean = true
    ): List<NavigationRoute> {
        val key = normalizedKey(rawKey)
        if (key.isEmpty()) throw AmapNavigationException("MISSING_KEY", "请先配置您自己的高德地图 Key")
        val clampedMax = max(1, min(3, maxAlternatives))

        fun fetchAndParse(
            requestMode: NavigationTravelMode,
            avoidHighway: Boolean,
            outputMode: NavigationTravelMode,
            isFallback: Boolean
        ): List<NavigationRoute> {
            val req = buildDirectionRequest(
                key = key,
                originGcj02 = originGcj02,
                destinationGcj02 = destinationGcj02,
                mode = requestMode,
                avoidHighwayForMotorcycle = avoidHighway,
                alternativeRouteCount = clampedMax
            )
            return try {
                val body = httpGetText(req.path, req.params, useRouteTimeout = true)
                parseDirectionV5Routes(
                    jsonText = body,
                    mode = outputMode,
                    fallbackOrigin = originGcj02,
                    fallbackDestination = destinationGcj02,
                    destinationName = destinationName,
                    usedLongDistanceFallback = isFallback,
                    maxRoutes = clampedMax
                )
            } catch (ex: AmapNavigationException) {
                if (ex.code == "infocode_20000" && clampedMax > 1) {
                    val singleReq = buildDirectionRequest(
                        key = key,
                        originGcj02 = originGcj02,
                        destinationGcj02 = destinationGcj02,
                        mode = requestMode,
                        avoidHighwayForMotorcycle = avoidHighway,
                        alternativeRouteCount = 1
                    )
                    val body = httpGetText(singleReq.path, singleReq.params, useRouteTimeout = true)
                    parseDirectionV5Routes(
                        jsonText = body,
                        mode = outputMode,
                        fallbackOrigin = originGcj02,
                        fallbackDestination = destinationGcj02,
                        destinationName = destinationName,
                        usedLongDistanceFallback = isFallback,
                        maxRoutes = clampedMax
                    )
                } else {
                    throw ex
                }
            }
        }

        return try {
            fetchAndParse(
                requestMode = mode,
                avoidHighway = avoidHighwayForMotorcycle,
                outputMode = mode,
                isFallback = false
            )
        } catch (ex: AmapNavigationException) {
            val straightDist = GeoCoordMath.haversineMeters(originGcj02, destinationGcj02)
            if (!allowLongDistanceFallback || !shouldFallbackToLongDistanceDriving(ex, mode, straightDist)) {
                throw ex
            }
            fetchAndParse(
                requestMode = NavigationTravelMode.MOTORCYCLE,
                avoidHighway = true,
                outputMode = mode,
                isFallback = true
            )
        }
    }

    fun planCyclingRoute(
        rawKey: String,
        originGcj02: NavigationGeoPoint,
        destinationGcj02: NavigationGeoPoint,
        destinationName: String,
        mode: NavigationTravelMode,
        avoidHighwayForMotorcycle: Boolean = true,
        allowLongDistanceFallback: Boolean = true
    ): NavigationRoute {
        val routes = planRouteOptions(
            rawKey = rawKey,
            originGcj02 = originGcj02,
            destinationGcj02 = destinationGcj02,
            destinationName = destinationName,
            mode = mode,
            avoidHighwayForMotorcycle = avoidHighwayForMotorcycle,
            maxAlternatives = 1,
            allowLongDistanceFallback = allowLongDistanceFallback
        )
        return routes.firstOrNull()
            ?: throw AmapNavigationException("EMPTY_ROUTE", "未找到可用路线，请换个目的地重试")
    }

    fun fetchStaticMapBytes(
        rawKey: String,
        centerGcj02: NavigationGeoPoint,
        zoom: Int = 16,
        sizePx: Int = 512
    ): ByteArray {
        val urlStr = buildStaticMapUrl(rawKey, centerGcj02, zoom, sizePx)
            ?: throw AmapNavigationException("MISSING_KEY", "请先配置您自己的高德地图 Key")
        val bytes = httpGetBytes(URL(urlStr))
        val isPng = bytes.size > 16 &&
            (bytes[0].toInt() and 0xFF) == 0x89 &&
            bytes[1].toInt() == 0x50 &&
            bytes[2].toInt() == 0x4E &&
            bytes[3].toInt() == 0x47
        val isJpg = bytes.size > 16 &&
            (bytes[0].toInt() and 0xFF) == 0xFF &&
            (bytes[1].toInt() and 0xFF) == 0xD8
        if (!isPng && !isJpg) {
            val txt = String(bytes, StandardCharsets.UTF_8)
            val obj = runCatching { parseJsonObject(txt) }.getOrNull()
            if (obj != null) {
                val code = stringVal(obj["infocode"])
                throw AmapNavigationException(
                    if (code.isEmpty()) "STATICMAP_ERR" else "infocode_$code",
                    friendlyErrorMessage(code)
                )
            }
            throw AmapNavigationException("INVALID_RESPONSE", "地图服务返回格式异常，请稍后重试")
        }
        return bytes
    }

    /** Shared HTTPS GET used by navigation and the weather data source (`core.weather`). */
    fun httpGetText(path: String, params: Map<String, String>, useRouteTimeout: Boolean = false): String {
        customTextLoader?.let { return it(path, params) }
        val query = params.entries.joinToString("&") { (k, v) ->
            "${encodeQueryComponent(k)}=${encodeQueryComponent(v)}"
        }
        val effectiveTimeoutMs = if (useRouteTimeout) max(timeoutMs, routeTimeoutMs) else timeoutMs
        val bytes = httpGetBytes(URL("$BASE_URL$path?$query"), requestTimeoutMs = effectiveTimeoutMs)
        return String(bytes, StandardCharsets.UTF_8)
    }

    private fun httpGetBytes(url: URL, requestTimeoutMs: Int = timeoutMs): ByteArray {
        val extraMarginMs = if (requestTimeoutMs > timeoutMs) 6_000L else 4_000L
        val deadlineNanos = System.nanoTime() + (requestTimeoutMs.toLong() + extraMarginMs) * 1_000_000L
        var lastEx: AmapNavigationException = AmapNavigationException("NETWORK", "网络连接失败，请检查手机网络后重试")
        for (attempt in 0 until 2) {
            if (Thread.currentThread().isInterrupted) {
                throw AmapNavigationException("CANCELLED", "请求已取消")
            }
            val remainingMs = ((deadlineNanos - System.nanoTime()) / 1_000_000L).toInt()
            if (remainingMs <= 100) {
                throw AmapNavigationException("TIMEOUT", "网络连接超时，请稍后重试")
            }
            val conn = try {
                connectionOpener?.invoke(url) ?: (url.openConnection() as HttpURLConnection)
            } catch (_: Throwable) {
                lastEx = AmapNavigationException("NETWORK", "网络连接失败，请检查手机网络后重试")
                if (attempt == 0) continue
                throw lastEx
            }
            try {
                conn.requestMethod = "GET"
                val stepTimeout = min(requestTimeoutMs, max(500, remainingMs))
                conn.connectTimeout = stepTimeout
                conn.readTimeout = stepTimeout
                conn.useCaches = false
                val code = conn.responseCode
                if (code !in 200..299) {
                    throw AmapNavigationException("http_$code", "地图服务暂时无响应，请稍后重试")
                }
                val stream = conn.inputStream
                val bos = ByteArrayOutputStream(4096)
                val buf = ByteArray(4096)
                stream?.use { inp ->
                    while (true) {
                        if (Thread.currentThread().isInterrupted) {
                            throw AmapNavigationException("CANCELLED", "请求已取消")
                        }
                        if (System.nanoTime() > deadlineNanos) {
                            throw AmapNavigationException("TIMEOUT", "网络连接超时，请稍后重试")
                        }
                        val n = inp.read(buf)
                        if (n <= 0) break
                        bos.write(buf, 0, n)
                    }
                }
                return bos.toByteArray()
            } catch (e: AmapNavigationException) {
                throw e
            } catch (_: SocketTimeoutException) {
                throw AmapNavigationException("TIMEOUT", "网络连接超时，请稍后重试")
            } catch (_: IOException) {
                // Retry once to pick up a newly validated cellular/Wi-Fi network path on handoff.
                lastEx = AmapNavigationException("NETWORK", "网络连接失败，请检查手机网络后重试")
                if (attempt == 0 && System.nanoTime() + 1_500_000_000L < deadlineNanos) {
                    continue
                }
                throw lastEx
            } catch (_: Throwable) {
                throw AmapNavigationException("NETWORK", "网络连接失败，请检查手机网络后重试")
            } finally {
                runCatching { conn.disconnect() }
            }
        }
        throw lastEx
    }
}

/** Strict zero-dependency RFC 8259 JSON parser for pure JVM `:core`. */
internal class MiniJsonParser(private val s: String) {
    private var pos = 0

    fun parse(): Any? {
        skipWs()
        val v = parseValue()
        skipWs()
        if (pos != s.length) throw IllegalArgumentException("Trailing content")
        return v
    }

    private fun parseValue(): Any? {
        skipWs()
        if (pos >= s.length) throw IllegalArgumentException("Unexpected end of JSON")
        return when (s[pos]) {
            '{' -> parseObject()
            '[' -> parseArray()
            '"' -> parseString()
            't' -> { expect("true"); true }
            'f' -> { expect("false"); false }
            'n' -> { expect("null"); null }
            '-', in '0'..'9' -> parseNumber()
            else -> throw IllegalArgumentException("Unexpected character")
        }
    }

    private fun parseObject(): Map<String, Any?> {
        pos++ // '{'
        val map = LinkedHashMap<String, Any?>()
        skipWs()
        if (pos < s.length && s[pos] == '}') {
            pos++
            return map
        }
        while (pos < s.length) {
            skipWs()
            val key = parseString()
            skipWs()
            if (pos >= s.length || s[pos] != ':') throw IllegalArgumentException("Expected ':'")
            pos++
            map[key] = parseValue()
            skipWs()
            if (pos < s.length && s[pos] == ',') {
                pos++
                continue
            }
            if (pos < s.length && s[pos] == '}') {
                pos++
                return map
            }
            throw IllegalArgumentException("Expected ',' or '}'")
        }
        throw IllegalArgumentException("Unterminated object")
    }

    private fun parseArray(): List<Any?> {
        pos++ // '['
        val list = ArrayList<Any?>()
        skipWs()
        if (pos < s.length && s[pos] == ']') {
            pos++
            return list
        }
        while (pos < s.length) {
            list.add(parseValue())
            skipWs()
            if (pos < s.length && s[pos] == ',') {
                pos++
                continue
            }
            if (pos < s.length && s[pos] == ']') {
                pos++
                return list
            }
            throw IllegalArgumentException("Expected ',' or ']'")
        }
        throw IllegalArgumentException("Unterminated array")
    }

    private fun parseString(): String {
        if (pos >= s.length || s[pos] != '"') throw IllegalArgumentException("Expected '\"'")
        pos++
        val sb = StringBuilder()
        while (pos < s.length) {
            val ch = s[pos++]
            if (ch == '"') return sb.toString()
            if (ch.code < 0x20) throw IllegalArgumentException("Unescaped control char")
            if (ch == '\\') {
                if (pos >= s.length) throw IllegalArgumentException("Unterminated escape")
                when (s[pos++]) {
                    '"' -> sb.append('"')
                    '\\' -> sb.append('\\')
                    '/' -> sb.append('/')
                    'b' -> sb.append('\b')
                    'f' -> sb.append('\u000C')
                    'n' -> sb.append('\n')
                    'r' -> sb.append('\r')
                    't' -> sb.append('\t')
                    'u' -> {
                        val unit = parseHex4()
                        val c = unit.toChar()
                        if (Character.isHighSurrogate(c)) {
                            if (pos + 2 > s.length || s[pos] != '\\' || s[pos + 1] != 'u') {
                                throw IllegalArgumentException("Lone high surrogate")
                            }
                            pos += 2
                            val low = parseHex4().toChar()
                            if (!Character.isLowSurrogate(low)) {
                                throw IllegalArgumentException("Invalid low surrogate")
                            }
                            sb.append(c)
                            sb.append(low)
                        } else if (Character.isLowSurrogate(c)) {
                            throw IllegalArgumentException("Lone low surrogate")
                        } else {
                            sb.append(c)
                        }
                    }
                    else -> throw IllegalArgumentException("Invalid escape")
                }
            } else {
                sb.append(ch)
            }
        }
        throw IllegalArgumentException("Unterminated string")
    }

    private fun parseHex4(): Int {
        if (pos + 4 > s.length) throw IllegalArgumentException("Invalid unicode escape")
        var v = 0
        for (i in 0 until 4) {
            val c = s[pos++]
            val d = when (c) {
                in '0'..'9' -> c - '0'
                in 'a'..'f' -> c - 'a' + 10
                in 'A'..'F' -> c - 'A' + 10
                else -> throw IllegalArgumentException("Invalid hex digit")
            }
            v = (v shl 4) or d
        }
        return v
    }

    private fun parseNumber(): Number {
        val start = pos
        if (pos < s.length && s[pos] == '-') pos++
        if (pos >= s.length) throw IllegalArgumentException("Invalid number")
        if (s[pos] == '0') {
            pos++
            if (pos < s.length && s[pos] in '0'..'9') {
                throw IllegalArgumentException("Leading zero not allowed")
            }
        } else if (s[pos] in '1'..'9') {
            while (pos < s.length && s[pos] in '0'..'9') pos++
        } else {
            throw IllegalArgumentException("Expected digit")
        }
        var isFloat = false
        if (pos < s.length && s[pos] == '.') {
            isFloat = true
            pos++
            val fracStart = pos
            while (pos < s.length && s[pos] in '0'..'9') pos++
            if (pos == fracStart) throw IllegalArgumentException("Empty fraction")
        }
        if (pos < s.length && (s[pos] == 'e' || s[pos] == 'E')) {
            isFloat = true
            pos++
            if (pos < s.length && (s[pos] == '+' || s[pos] == '-')) pos++
            val expStart = pos
            while (pos < s.length && s[pos] in '0'..'9') pos++
            if (pos == expStart) throw IllegalArgumentException("Empty exponent")
        }
        val token = s.substring(start, pos)
        val num: Number = if (isFloat) {
            val d = token.toDouble()
            if (!d.isFinite()) throw IllegalArgumentException("Non-finite number")
            d
        } else {
            token.toLongOrNull() ?: token.toDouble().also {
                if (!it.isFinite()) throw IllegalArgumentException("Non-finite number")
            }
        }
        return num
    }

    private fun expect(lit: String) {
        if (!s.startsWith(lit, pos)) throw IllegalArgumentException("Expected $lit")
        pos += lit.length
    }

    private fun skipWs() {
        while (pos < s.length && (s[pos] == ' ' || s[pos] == '\n' || s[pos] == '\r' || s[pos] == '\t')) {
            pos++
        }
    }
}
