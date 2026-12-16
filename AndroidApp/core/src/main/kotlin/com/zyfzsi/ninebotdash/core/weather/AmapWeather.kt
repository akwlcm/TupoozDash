// Copyright (c) 2026 shaun071212-cell <https://github.com/shaun071212-cell>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.weather

import com.zyfzsi.ninebotdash.core.navigation.AmapWebServiceClient
import com.zyfzsi.ninebotdash.core.navigation.GeoCoordMath
import com.zyfzsi.ninebotdash.core.navigation.NavigationGeoPoint
import com.zyfzsi.ninebotdash.core.telemetry.WeatherReading

/**
 * Amap Web Service weather (`/v3/weather/weatherInfo`) data source + rain alert rules.
 * Exact twin of `Sources/NinebotDashCore/Weather/AmapWeather.swift`.
 *
 * Uses the rider's existing Amap「Web服务」Key (same Key as navigation): reverse-geocodes the
 * GCJ-02 position to a district `adcode` once (again after moving > 3 km), then refreshes
 * live weather + today's forecast every 15 minutes.
 */
object AmapWeather {
    const val REFRESH_INTERVAL_SEC = 900.0
    const val FAILURE_RETRY_SEC = 120.0
    const val REGEO_MOVE_METERS = 3000.0

    data class Live(val weather: String, val temperatureC: Double?)
    data class DayCast(val date: String, val dayWeather: String, val nightWeather: String)

    fun regeoParams(key: String, gcj02: NavigationGeoPoint): Map<String, String> = linkedMapOf(
        "key" to AmapWebServiceClient.normalizedKey(key),
        "location" to gcj02.amapLngLatString,
        "extensions" to "base"
    )

    fun weatherParams(key: String, adcode: String, forecast: Boolean): Map<String, String> = linkedMapOf(
        "key" to AmapWebServiceClient.normalizedKey(key),
        "city" to adcode,
        "extensions" to if (forecast) "all" else "base"
    )

    /** `regeocode.addressComponent.adcode` (empty string when missing, e.g. outside China). */
    fun parseRegeoAdcode(jsonText: String): String {
        val root = AmapWebServiceClient.parseJsonObject(jsonText)
        if (str(root["status"]) != "1") return ""
        val regeo = root["regeocode"] as? Map<*, *> ?: return ""
        val comp = regeo["addressComponent"] as? Map<*, *> ?: return ""
        val adcode = str(comp["adcode"])
        return if (adcode.length == 6 && adcode.all { it in '0'..'9' }) adcode else ""
    }

    fun parseLive(jsonText: String): Live? {
        val root = AmapWebServiceClient.parseJsonObject(jsonText)
        if (str(root["status"]) != "1") return null
        val lives = root["lives"] as? List<*> ?: return null
        val first = lives.firstOrNull() as? Map<*, *> ?: return null
        val weather = str(first["weather"])
        if (weather.isEmpty()) return null
        val temp = str(first["temperature"]).toDoubleOrNull()?.takeIf { it.isFinite() && it > -80.0 && it < 70.0 }
        return Live(weather, temp)
    }

    /** First entry of `forecasts[0].casts` (Amap always lists today first). */
    fun parseTodayCast(jsonText: String): DayCast? {
        val root = AmapWebServiceClient.parseJsonObject(jsonText)
        if (str(root["status"]) != "1") return null
        val forecasts = root["forecasts"] as? List<*> ?: return null
        val fc = forecasts.firstOrNull() as? Map<*, *> ?: return null
        val casts = fc["casts"] as? List<*> ?: return null
        val today = casts.firstOrNull() as? Map<*, *> ?: return null
        return DayCast(str(today["date"]), str(today["dayweather"]), str(today["nightweather"]))
    }

    /** Rain, snow, sleet and hail all make the road slippery for two-wheelers. */
    fun isWet(text: String): Boolean =
        text.contains("雨") || text.contains("雪") || text.contains("冰雹")

    /**
     * Rain alert rules (level, text):
     * - 2 (raining now): live weather is wet → 「正在下小雨 · 注意路滑」
     * - 1 (rain later today): today's daytime (before 18:00) or tonight's forecast is wet →
     *   「今天白天有中雨 · 记得带雨具」/「今晚有小雨 · 记得带雨具」
     * - 0: no alert
     */
    fun evaluate(live: Live?, today: DayCast?, localHour: Int): Pair<Int, String> {
        if (live != null && isWet(live.weather)) {
            return WeatherReading.ALERT_RAINING_NOW to "正在下${live.weather} · 注意路滑"
        }
        if (today != null) {
            if (localHour < 18 && isWet(today.dayWeather)) {
                return WeatherReading.ALERT_RAIN_LATER to "今天白天有${today.dayWeather} · 记得带雨具"
            }
            if (isWet(today.nightWeather)) {
                return WeatherReading.ALERT_RAIN_LATER to "今晚有${today.nightWeather} · 记得带雨具"
            }
        }
        return WeatherReading.ALERT_NONE to ""
    }

    private fun str(raw: Any?): String = when (raw) {
        is String -> raw.trim()
        is Number -> raw.toString()
        else -> ""
    }
}

/**
 * Stateful refresher. Not thread-safe by itself: call [needsRefresh] from the render loop and
 * [refreshBlocking] from ONE background worker at a time; [current] is safe to read anywhere.
 *
 * @param fetchText performs an HTTPS GET against `https://restapi.amap.com{path}?{params}`.
 * @param wallClockSec the same clock the platform's `snapshotClockSec` uses (Android: epoch seconds).
 */
class AmapWeatherService(
    private val fetchText: (path: String, params: Map<String, String>) -> String,
    private val wallClockSec: () -> Double,
    private val localHour: () -> Int
) {
    @Volatile
    var current: WeatherReading = WeatherReading()
        private set

    @Volatile private var adcode: String = ""
    @Volatile private var adcodePoint: NavigationGeoPoint? = null
    @Volatile private var lastAttemptUptime: Double = -1e9
    @Volatile private var lastAttemptFailed: Boolean = false
    @Volatile private var lastKey: String = ""
    /** Set by [markAttempt], cleared when [refreshBlocking] ends: at most one request chain at a time. */
    @Volatile private var inFlight: Boolean = false

    fun needsRefresh(key: String, gcj02: NavigationGeoPoint?, uptimeSec: Double): Boolean {
        val k = AmapWebServiceClient.normalizedKey(key)
        if (k.isEmpty() || gcj02 == null) return false
        if (inFlight) return false
        if (k != lastKey) return true
        val anchor = adcodePoint
        if (adcode.isEmpty() || anchor == null) return uptimeSec - lastAttemptUptime >= AmapWeather.FAILURE_RETRY_SEC || lastAttemptUptime < 0.0
        val sinceLast = uptimeSec - lastAttemptUptime
        // Moving > 3 km re-resolves the district, but never more often than the failure-retry cooldown.
        if (GeoCoordMath.haversineMeters(anchor, gcj02) > AmapWeather.REGEO_MOVE_METERS) return sinceLast >= AmapWeather.FAILURE_RETRY_SEC
        val interval = if (lastAttemptFailed) AmapWeather.FAILURE_RETRY_SEC else AmapWeather.REFRESH_INTERVAL_SEC
        return sinceLast >= interval
    }

    /** Call [markAttempt] on the render thread right before submitting this to avoid duplicate jobs. */
    fun markAttempt(key: String, uptimeSec: Double) {
        inFlight = true
        lastAttemptUptime = uptimeSec
        val k = AmapWebServiceClient.normalizedKey(key)
        if (k != lastKey) {
            lastKey = k
            adcode = ""
            adcodePoint = null
        }
    }

    /** Network work; swallows all errors (weather is optional and must never disturb casting). */
    fun refreshBlocking(key: String, gcj02: NavigationGeoPoint) {
        try {
            val anchor = adcodePoint
            if (adcode.isEmpty() || anchor == null || GeoCoordMath.haversineMeters(anchor, gcj02) > AmapWeather.REGEO_MOVE_METERS) {
                val code = AmapWeather.parseRegeoAdcode(fetchText("/v3/geocode/regeo", AmapWeather.regeoParams(key, gcj02)))
                if (code.isEmpty()) {
                    lastAttemptFailed = true
                    return
                }
                adcode = code
                adcodePoint = gcj02
            }
            val live = AmapWeather.parseLive(fetchText("/v3/weather/weatherInfo", AmapWeather.weatherParams(key, adcode, false)))
            val today = AmapWeather.parseTodayCast(fetchText("/v3/weather/weatherInfo", AmapWeather.weatherParams(key, adcode, true)))
            if (live == null && today == null) {
                lastAttemptFailed = true
                return
            }
            apply(live, today)
            lastAttemptFailed = false
        } catch (_: Throwable) {
            lastAttemptFailed = true
        } finally {
            inFlight = false
        }
    }

    /** Merges a fresh result; `alertSinceSec` only moves when the alert level or wording changes. */
    fun apply(live: AmapWeather.Live?, today: AmapWeather.DayCast?) {
        val (level, text) = AmapWeather.evaluate(live, today, localHour())
        val prev = current
        val since = if (level != prev.rainAlert || text != prev.alertText) wallClockSec() else prev.alertSinceSec
        current = WeatherReading(
            conditionText = live?.weather ?: prev.conditionText,
            temperatureC = live?.temperatureC ?: prev.temperatureC,
            rainAlert = level,
            alertText = text,
            alertSinceSec = if (level == WeatherReading.ALERT_NONE) 0.0 else since
        )
    }

    fun clear() {
        current = WeatherReading()
        adcode = ""
        adcodePoint = null
        lastAttemptUptime = -1e9
        lastKey = ""
    }
}
