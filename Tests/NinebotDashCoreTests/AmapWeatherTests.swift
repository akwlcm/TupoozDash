// Copyright (c) 2026 shaun071212-cell <https://github.com/shaun071212-cell>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

#if canImport(XCTest)
import XCTest
@testable import NinebotDashCore

/// Twin of Android `AmapWeatherTest` (same fixtures, same expectations).
final class AmapWeatherTests: XCTestCase {
    private let regeoJson = #"{"status":"1","info":"OK","infocode":"10000","regeocode":{"formatted_address":"北京市东城区","addressComponent":{"city":[],"province":"北京市","adcode":"110101","district":"东城区"}}}"#
    private let liveJson = #"{"status":"1","count":"1","info":"OK","infocode":"10000","lives":[{"province":"北京","city":"东城区","adcode":"110101","weather":"小雨","temperature":"17","reporttime":"2026-12-02 14:00:00"}]}"#
    private let forecastJson = #"{"status":"1","count":"1","info":"OK","infocode":"10000","forecasts":[{"city":"东城区","adcode":"110101","casts":[{"date":"2026-12-02","week":"3","dayweather":"多云","nightweather":"中雨"},{"date":"2026-12-03","dayweather":"晴","nightweather":"晴"}]}]}"#

    func testParsesRegeoLiveAndForecast() {
        XCTAssertEqual(AmapWeather.parseRegeoAdcode(Data(regeoJson.utf8)), "110101")
        XCTAssertEqual(AmapWeather.parseRegeoAdcode(Data(#"{"status":"0","infocode":"10001"}"#.utf8)), "")
        let live = AmapWeather.parseLive(Data(liveJson.utf8))
        XCTAssertEqual(live?.weather, "小雨")
        XCTAssertEqual(live?.temperatureC ?? 0, 17.0, accuracy: 1e-9)
        let today = AmapWeather.parseTodayCast(Data(forecastJson.utf8))
        XCTAssertEqual(today?.dayWeather, "多云")
        XCTAssertEqual(today?.nightWeather, "中雨")
    }

    func testRainAlertRules() {
        let raining = AmapWeather.evaluate(live: .init(weather: "小雨", temperatureC: 17), today: nil, localHour: 10)
        XCTAssertEqual(raining.0, WeatherReading.alertRainingNow)
        XCTAssertEqual(raining.1, "正在下小雨 · 注意路滑")

        let today = AmapWeather.DayCast(date: "2026-12-02", dayWeather: "阵雨", nightWeather: "晴")
        let later = AmapWeather.evaluate(live: .init(weather: "多云", temperatureC: 20), today: today, localHour: 9)
        XCTAssertEqual(later.0, WeatherReading.alertRainLater)
        XCTAssertEqual(later.1, "今天白天有阵雨 · 记得带雨具")
        XCTAssertEqual(AmapWeather.evaluate(live: .init(weather: "多云", temperatureC: 20), today: today, localHour: 19).0, WeatherReading.alertNone)

        let night = AmapWeather.evaluate(live: .init(weather: "晴", temperatureC: 20), today: .init(date: "d", dayWeather: "晴", nightWeather: "雨夹雪"), localHour: 20)
        XCTAssertEqual(night.1, "今晚有雨夹雪 · 记得带雨具")
    }

    func testBannerAlphaFollowsSnapshotClock() {
        var s = TelemetrySnapshot(timestamp: Date(timeIntervalSinceReferenceDate: 1000))
        XCTAssertEqual(weatherAlertBannerAlpha(s: s), 0.0)
        s.weather = WeatherReading(conditionText: "多云", rainAlert: 1, alertText: "今天白天有小雨 · 记得带雨具", alertSinceSec: 995)
        XCTAssertEqual(weatherAlertBannerAlpha(s: s), 1.0, accuracy: 1e-9)
        s.timestamp = Date(timeIntervalSinceReferenceDate: 1020)
        XCTAssertEqual(weatherAlertBannerAlpha(s: s), 0.0)
        s.timestamp = Date(timeIntervalSinceReferenceDate: 995 + 600 + 5)
        XCTAssertEqual(weatherAlertBannerAlpha(s: s), 1.0, accuracy: 1e-9)
    }

    func testInFlightRequestBlocksDuplicatesEvenAfterMovingFar() async {
        let regeo = Data(regeoJson.utf8)
        let live = Data(liveJson.utf8)
        let svc = AmapWeatherService(
            fetch: { path, _ in path == "/v3/geocode/regeo" ? regeo : live },
            wallClockSec: { 1.0 },
            localHour: { 12 }
        )
        let key = "0123456789abcdef0123"
        let here = NavigationGeoPoint(latitude: 39.9087, longitude: 116.3975)
        svc.markAttempt(key: key, uptimeSec: 0.0)
        await svc.refresh(key: key, gcj02: here)
        svc.markAttempt(key: key, uptimeSec: 2000.0)
        let far = NavigationGeoPoint(latitude: 40.2, longitude: 116.3975)
        for frame in 0..<300 {
            XCTAssertFalse(svc.needsRefresh(key: key, gcj02: far, uptimeSec: 2000.0 + Double(frame) * 10.0))
        }
        await svc.refresh(key: key, gcj02: far)
        XCTAssertTrue(svc.needsRefresh(key: key, gcj02: NavigationGeoPoint(latitude: 40.5, longitude: 116.3975), uptimeSec: 5000.0))
        // Fresh anchor + moved far again: cooldown applies.
        XCTAssertFalse(svc.needsRefresh(key: key, gcj02: NavigationGeoPoint(latitude: 40.5, longitude: 116.3975), uptimeSec: 2060.0))
    }
}
#endif
