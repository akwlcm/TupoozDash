// Copyright (c) 2026 shaun071212-cell <https://github.com/shaun071212-cell>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Amap Web Service weather (`/v3/weather/weatherInfo`) data source + rain alert rules.
/// Exact twin of Kotlin `com.zyfzsi.ninebotdash.core.weather.AmapWeather`.
///
/// Uses the rider's existing Amap「Web服务」Key (same Key as navigation): reverse-geocodes the
/// GCJ-02 position to a district `adcode` once (again after moving > 3 km), then refreshes
/// live weather + today's forecast every 15 minutes.
public enum AmapWeather {
    public static let refreshIntervalSec: Double = 900.0
    public static let failureRetrySec: Double = 120.0
    public static let regeoMoveMeters: Double = 3000.0

    public struct Live: Equatable, Sendable {
        public let weather: String
        public let temperatureC: Double?
        public init(weather: String, temperatureC: Double?) {
            self.weather = weather
            self.temperatureC = temperatureC
        }
    }

    public struct DayCast: Equatable, Sendable {
        public let date: String
        public let dayWeather: String
        public let nightWeather: String
        public init(date: String, dayWeather: String, nightWeather: String) {
            self.date = date
            self.dayWeather = dayWeather
            self.nightWeather = nightWeather
        }
    }

    public static func regeoParams(key: String, gcj02: NavigationGeoPoint) -> [(String, String)] {
        [
            ("key", AmapWebServiceClient.normalizedKey(key)),
            ("location", gcj02.amapLngLatString),
            ("extensions", "base")
        ]
    }

    public static func weatherParams(key: String, adcode: String, forecast: Bool) -> [(String, String)] {
        [
            ("key", AmapWebServiceClient.normalizedKey(key)),
            ("city", adcode),
            ("extensions", forecast ? "all" : "base")
        ]
    }

    /// `regeocode.addressComponent.adcode` (empty string when missing, e.g. outside China).
    public static func parseRegeoAdcode(_ data: Data) -> String {
        guard let root = jsonObject(data), str(root["status"]) == "1",
              let regeo = root["regeocode"] as? [String: Any],
              let comp = regeo["addressComponent"] as? [String: Any] else {
            return ""
        }
        let adcode = str(comp["adcode"])
        return (adcode.count == 6 && adcode.allSatisfy { $0.isASCII && $0.isNumber }) ? adcode : ""
    }

    public static func parseLive(_ data: Data) -> Live? {
        guard let root = jsonObject(data), str(root["status"]) == "1",
              let lives = root["lives"] as? [Any],
              let first = lives.first as? [String: Any] else {
            return nil
        }
        let weather = str(first["weather"])
        if weather.isEmpty { return nil }
        var temp: Double? = Double(str(first["temperature"]))
        if let t = temp, !(t.isFinite && t > -80.0 && t < 70.0) {
            temp = nil
        }
        return Live(weather: weather, temperatureC: temp)
    }

    /// First entry of `forecasts[0].casts` (Amap always lists today first).
    public static func parseTodayCast(_ data: Data) -> DayCast? {
        guard let root = jsonObject(data), str(root["status"]) == "1",
              let forecasts = root["forecasts"] as? [Any],
              let fc = forecasts.first as? [String: Any],
              let casts = fc["casts"] as? [Any],
              let today = casts.first as? [String: Any] else {
            return nil
        }
        return DayCast(date: str(today["date"]), dayWeather: str(today["dayweather"]), nightWeather: str(today["nightweather"]))
    }

    /// Rain, snow, sleet and hail all make the road slippery for two-wheelers.
    public static func isWet(_ text: String) -> Bool {
        text.contains("雨") || text.contains("雪") || text.contains("冰雹")
    }

    /// Rain alert rules (level, text) — see Kotlin twin / Spec §5.2.
    public static func evaluate(live: Live?, today: DayCast?, localHour: Int) -> (Int, String) {
        if let l = live, isWet(l.weather) {
            return (WeatherReading.alertRainingNow, "正在下\(l.weather) · 注意路滑")
        }
        if let t = today {
            if localHour < 18 && isWet(t.dayWeather) {
                return (WeatherReading.alertRainLater, "今天白天有\(t.dayWeather) · 记得带雨具")
            }
            if isWet(t.nightWeather) {
                return (WeatherReading.alertRainLater, "今晚有\(t.nightWeather) · 记得带雨具")
            }
        }
        return (WeatherReading.alertNone, "")
    }

    private static func jsonObject(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private static func str(_ raw: Any?) -> String {
        if let s = raw as? String {
            return s.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let n = raw as? NSNumber {
            return n.stringValue
        }
        return ""
    }
}

/// Stateful refresher (twin of Kotlin `AmapWeatherService`). Thread-safe; `current` may be read
/// from the render loop while `refresh` runs in a background `Task`.
public final class AmapWeatherService: @unchecked Sendable {
    private let lock = NSLock()
    private let fetch: @Sendable (String, [(String, String)]) async throws -> Data
    private let wallClockSec: @Sendable () -> Double
    private let localHour: @Sendable () -> Int

    private var _current = WeatherReading()
    private var adcode: String = ""
    private var adcodePoint: NavigationGeoPoint?
    private var lastAttemptUptime: Double = -1e9
    private var lastAttemptFailed: Bool = false
    private var lastKey: String = ""
    /// Set by `markAttempt`, cleared when `refresh` ends: at most one request chain at a time.
    private var inFlight: Bool = false

    /// - Parameter wallClockSec: the same clock `snapshotClockSec` uses on iOS
    ///   (`Date().timeIntervalSinceReferenceDate`).
    public init(
        fetch: @escaping @Sendable (String, [(String, String)]) async throws -> Data,
        wallClockSec: @escaping @Sendable () -> Double = { Date().timeIntervalSinceReferenceDate },
        localHour: @escaping @Sendable () -> Int = { Calendar.current.component(.hour, from: Date()) }
    ) {
        self.fetch = fetch
        self.wallClockSec = wallClockSec
        self.localHour = localHour
    }

    /// Convenience: reuse an `AmapWebServiceClient`'s HTTPS transport.
    public convenience init(client: AmapWebServiceClient) {
        self.init(fetch: { path, params in try await client.getData(path: path, params: params) })
    }

    public var current: WeatherReading {
        lock.withLock { _current }
    }

    public func needsRefresh(key: String, gcj02: NavigationGeoPoint?, uptimeSec: Double) -> Bool {
        let k = AmapWebServiceClient.normalizedKey(key)
        guard !k.isEmpty, let here = gcj02 else { return false }
        return lock.withLock {
            if inFlight { return false }
            if k != lastKey { return true }
            guard !adcode.isEmpty, let anchor = adcodePoint else {
                return lastAttemptUptime < 0.0 || uptimeSec - lastAttemptUptime >= AmapWeather.failureRetrySec
            }
            let sinceLast = uptimeSec - lastAttemptUptime
            // Moving > 3 km re-resolves the district, but never more often than the failure-retry cooldown.
            if GeoCoordMath.haversineMeters(anchor, here) > AmapWeather.regeoMoveMeters {
                return sinceLast >= AmapWeather.failureRetrySec
            }
            let interval = lastAttemptFailed ? AmapWeather.failureRetrySec : AmapWeather.refreshIntervalSec
            return sinceLast >= interval
        }
    }

    /// Call on the render loop right before starting `refresh` to avoid duplicate jobs.
    public func markAttempt(key: String, uptimeSec: Double) {
        let k = AmapWebServiceClient.normalizedKey(key)
        lock.withLock {
            inFlight = true
            lastAttemptUptime = uptimeSec
            if k != lastKey {
                lastKey = k
                adcode = ""
                adcodePoint = nil
            }
        }
    }

    /// Network work; swallows all errors (weather is optional and must never disturb casting).
    public func refresh(key: String, gcj02: NavigationGeoPoint) async {
        defer { lock.withLock { inFlight = false } }
        do {
            let (cachedCode, anchor) = lock.withLock { (adcode, adcodePoint) }
            var code = cachedCode
            if code.isEmpty || anchor == nil || GeoCoordMath.haversineMeters(anchor!, gcj02) > AmapWeather.regeoMoveMeters {
                code = AmapWeather.parseRegeoAdcode(try await fetch("/v3/geocode/regeo", AmapWeather.regeoParams(key: key, gcj02: gcj02)))
                if code.isEmpty {
                    lock.withLock { lastAttemptFailed = true }
                    return
                }
                lock.withLock {
                    adcode = code
                    adcodePoint = gcj02
                }
            }
            let live = AmapWeather.parseLive(try await fetch("/v3/weather/weatherInfo", AmapWeather.weatherParams(key: key, adcode: code, forecast: false)))
            let today = AmapWeather.parseTodayCast(try await fetch("/v3/weather/weatherInfo", AmapWeather.weatherParams(key: key, adcode: code, forecast: true)))
            if live == nil && today == nil {
                lock.withLock { lastAttemptFailed = true }
                return
            }
            apply(live: live, today: today)
            lock.withLock { lastAttemptFailed = false }
        } catch {
            lock.withLock { lastAttemptFailed = true }
        }
    }

    /// Merges a fresh result; `alertSinceSec` only moves when the alert level or wording changes.
    public func apply(live: AmapWeather.Live?, today: AmapWeather.DayCast?) {
        let (level, text) = AmapWeather.evaluate(live: live, today: today, localHour: localHour())
        let now = wallClockSec()
        lock.withLock {
            let prev = _current
            let since = (level != prev.rainAlert || text != prev.alertText) ? now : prev.alertSinceSec
            _current = WeatherReading(
                conditionText: live?.weather ?? prev.conditionText,
                temperatureC: live?.temperatureC ?? prev.temperatureC,
                rainAlert: level,
                alertText: text,
                alertSinceSec: level == WeatherReading.alertNone ? 0 : since
            )
        }
    }

    public func clear() {
        lock.withLock {
            _current = WeatherReading()
            adcode = ""
            adcodePoint = nil
            lastAttemptUptime = -1e9
            lastKey = ""
        }
    }
}
