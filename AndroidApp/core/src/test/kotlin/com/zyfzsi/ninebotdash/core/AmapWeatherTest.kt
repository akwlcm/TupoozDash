// Copyright (c) 2026 shaun071212-cell <https://github.com/shaun071212-cell>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core

import com.zyfzsi.ninebotdash.core.navigation.NavigationGeoPoint
import com.zyfzsi.ninebotdash.core.telemetry.WeatherReading
import com.zyfzsi.ninebotdash.core.weather.AmapWeather
import com.zyfzsi.ninebotdash.core.weather.AmapWeatherService
import org.junit.Assert.*
import org.junit.Test

class AmapWeatherTest {
    private val regeoJson = """{"status":"1","info":"OK","infocode":"10000","regeocode":{"formatted_address":"北京市东城区","addressComponent":{"city":[],"province":"北京市","adcode":"110101","district":"东城区"}}}"""
    private val liveJson = """{"status":"1","count":"1","info":"OK","infocode":"10000","lives":[{"province":"北京","city":"东城区","adcode":"110101","weather":"小雨","temperature":"17","winddirection":"东","windpower":"≤3","humidity":"80","reporttime":"2026-12-02 14:00:00"}]}"""
    private val liveSunnyJson = """{"status":"1","count":"1","info":"OK","infocode":"10000","lives":[{"adcode":"110101","weather":"晴","temperature":"21"}]}"""
    private val forecastJson = """{"status":"1","count":"1","info":"OK","infocode":"10000","forecasts":[{"city":"东城区","adcode":"110101","casts":[{"date":"2026-12-02","week":"3","dayweather":"多云","nightweather":"中雨","daytemp":"22","nighttemp":"12"},{"date":"2026-12-03","dayweather":"晴","nightweather":"晴"}]}]}"""

    @Test
    fun parsesRegeoLiveAndForecast() {
        assertEquals("110101", AmapWeather.parseRegeoAdcode(regeoJson))
        assertEquals("", AmapWeather.parseRegeoAdcode("""{"status":"0","infocode":"10001"}"""))
        val live = AmapWeather.parseLive(liveJson)!!
        assertEquals("小雨", live.weather)
        assertEquals(17.0, live.temperatureC!!, 1e-9)
        val today = AmapWeather.parseTodayCast(forecastJson)!!
        assertEquals("2026-12-02", today.date)
        assertEquals("多云", today.dayWeather)
        assertEquals("中雨", today.nightWeather)
    }

    @Test
    fun rainAlertRules() {
        val raining = AmapWeather.evaluate(AmapWeather.Live("小雨", 17.0), null, 10)
        assertEquals(WeatherReading.ALERT_RAINING_NOW, raining.first)
        assertEquals("正在下小雨 · 注意路滑", raining.second)

        val today = AmapWeather.DayCast("2026-12-02", "阵雨", "晴")
        val later = AmapWeather.evaluate(AmapWeather.Live("多云", 20.0), today, 9)
        assertEquals(WeatherReading.ALERT_RAIN_LATER, later.first)
        assertEquals("今天白天有阵雨 · 记得带雨具", later.second)
        // Daytime rain no longer counts after 18:00.
        assertEquals(WeatherReading.ALERT_NONE, AmapWeather.evaluate(AmapWeather.Live("多云", 20.0), today, 19).first)

        val night = AmapWeather.evaluate(AmapWeather.Live("晴", 20.0), AmapWeather.DayCast("d", "晴", "雨夹雪"), 20)
        assertEquals(WeatherReading.ALERT_RAIN_LATER, night.first)
        assertEquals("今晚有雨夹雪 · 记得带雨具", night.second)

        assertEquals(WeatherReading.ALERT_NONE, AmapWeather.evaluate(AmapWeather.Live("晴", 20.0), AmapWeather.DayCast("d", "晴", "多云"), 12).first)
    }

    @Test
    fun serviceRefreshesAndKeepsAlertAnchorUntilWordingChanges() {
        var clock = 1000.0
        var live = liveSunnyJson
        val calls = ArrayList<String>()
        val svc = AmapWeatherService(
            fetchText = { path, params ->
                calls.add(path + "|" + params["extensions"])
                when {
                    path == "/v3/geocode/regeo" -> regeoJson
                    params["extensions"] == "base" -> live
                    else -> forecastJson
                }
            },
            wallClockSec = { clock },
            localHour = { 21 }
        )
        val here = NavigationGeoPoint(39.9087, 116.3975)
        assertFalse(svc.needsRefresh("", here, 0.0))
        assertTrue(svc.needsRefresh("0123456789abcdef0123", here, 0.0))
        svc.markAttempt("0123456789abcdef0123", 0.0)
        svc.refreshBlocking("0123456789abcdef0123", here)
        assertEquals(listOf("/v3/geocode/regeo|base", "/v3/weather/weatherInfo|base", "/v3/weather/weatherInfo|all"), calls)
        assertEquals("晴", svc.current.conditionText)
        assertEquals(WeatherReading.ALERT_RAIN_LATER, svc.current.rainAlert)
        assertEquals("今晚有中雨 · 记得带雨具", svc.current.alertText)
        assertEquals(1000.0, svc.current.alertSinceSec, 1e-9)

        // Same wording 15 min later keeps the original anchor; adcode is cached (no second regeo).
        assertFalse(svc.needsRefresh("0123456789abcdef0123", here, 60.0))
        assertTrue(svc.needsRefresh("0123456789abcdef0123", here, 900.0))
        clock = 1900.0
        calls.clear()
        svc.markAttempt("0123456789abcdef0123", 900.0)
        svc.refreshBlocking("0123456789abcdef0123", here)
        assertEquals(2, calls.size)
        assertEquals(1000.0, svc.current.alertSinceSec, 1e-9)

        // Starts raining → level changes → new anchor.
        clock = 2800.0
        live = liveJson
        svc.markAttempt("0123456789abcdef0123", 1800.0)
        svc.refreshBlocking("0123456789abcdef0123", here)
        assertEquals(WeatherReading.ALERT_RAINING_NOW, svc.current.rainAlert)
        assertEquals(2800.0, svc.current.alertSinceSec, 1e-9)

        // Moving > 3 km forces a new reverse-geocode, but only after the minimum cooldown.
        val far = NavigationGeoPoint(39.99, 116.3975)
        assertFalse(svc.needsRefresh("0123456789abcdef0123", far, 1801.0))
        assertTrue(svc.needsRefresh("0123456789abcdef0123", far, 1921.0))
    }

    @Test
    fun inFlightRequestBlocksDuplicatesEvenAfterMovingFar() {
        val svc = AmapWeatherService(
            fetchText = { path, _ -> if (path == "/v3/geocode/regeo") regeoJson else liveJson },
            wallClockSec = { 1.0 },
            localHour = { 12 }
        )
        val key = "0123456789abcdef0123"
        val here = NavigationGeoPoint(39.9087, 116.3975)
        svc.markAttempt(key, 0.0)
        svc.refreshBlocking(key, here)
        // A new attempt is submitted; until it finishes, every frame must say "no".
        svc.markAttempt(key, 2000.0)
        val far = NavigationGeoPoint(40.2, 116.3975)
        var frame = 0
        while (frame < 300) {
            assertFalse(svc.needsRefresh(key, far, 2000.0 + frame * 10.0))
            frame += 1
        }
        svc.refreshBlocking(key, far)
        assertTrue(svc.needsRefresh(key, NavigationGeoPoint(40.5, 116.3975), 5000.0))
    }

    @Test
    fun serviceSwallowsNetworkErrors() {
        val svc = AmapWeatherService(
            fetchText = { _, _ -> throw java.io.IOException("offline") },
            wallClockSec = { 1.0 },
            localHour = { 12 }
        )
        svc.markAttempt("0123456789abcdef0123", 0.0)
        svc.refreshBlocking("0123456789abcdef0123", NavigationGeoPoint(39.9, 116.4))
        assertFalse(svc.current.hasData)
        assertEquals(WeatherReading.ALERT_NONE, svc.current.rainAlert)
        assertFalse(svc.needsRefresh("0123456789abcdef0123", NavigationGeoPoint(39.9, 116.4), 60.0))
        assertTrue(svc.needsRefresh("0123456789abcdef0123", NavigationGeoPoint(39.9, 116.4), 121.0))
    }
}
