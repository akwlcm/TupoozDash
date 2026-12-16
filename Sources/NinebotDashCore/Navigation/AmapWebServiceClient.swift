// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

public enum AmapNavigationError: LocalizedError, Equatable, Sendable {
    case missingKey
    case invalidKeyFormat
    case networkUnavailable(diagnosticCode: String)
    case networkTimeout(diagnosticCode: String)
    case serviceUnavailable(diagnosticCode: String)
    case serviceError(infocode: String, message: String)
    case emptyRoute
    case invalidResponse

    /// Always fixed, plain Chinese suitable for direct UI display (zero HTTP/protocol/key details).
    public var errorDescription: String? {
        switch self {
        case .missingKey:
            return "请先配置您自己的高德地图 Key"
        case .invalidKeyFormat:
            return "高德地图 Key 格式无效，请检查是否完整复制"
        case .networkUnavailable:
            return "网络连接失败，请检查手机网络后重试"
        case .networkTimeout:
            return "网络连接超时，请稍后重试"
        case .serviceUnavailable:
            return "地图服务暂时无响应，请稍后重试"
        case .serviceError(_, let message):
            return message
        case .emptyRoute:
            return "未找到可用路线，请换个目的地重试"
        case .invalidResponse:
            return "地图服务返回格式异常，请稍后重试"
        }
    }

    /// Safe allowlisted category tag for diagnostic logs ONLY (never contains keys, URLs, or raw provider text).
    public var diagnosticCategory: String {
        switch self {
        case .missingKey: return "missing_key"
        case .invalidKeyFormat: return "invalid_key_format"
        case .networkUnavailable(let code): return code
        case .networkTimeout(let code): return code
        case .serviceUnavailable(let code): return code
        case .serviceError(let infocode, _):
            let clean = infocode.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }
            return clean.isEmpty ? "service_error" : "infocode_\(clean)"
        case .emptyRoute: return "empty_route"
        case .invalidResponse: return "invalid_response"
        }
    }
}

/// Pure Foundation (`URLSession`) client for Amap Web Service e-bike, motorcycle & bicycle navigation.
/// Zero third-party dependencies; never leaks raw keys, query URLs, or raw provider text in errors or logs.
public final class AmapWebServiceClient {
    public static let baseURL = "https://restapi.amap.com"
    /// Straight-line threshold (30 km) above which two-wheeler `20802`/`20003`/empty failures fall back to no-highway driving.
    public static let longDistanceFallbackMinStraightMeters: Double = 30_000.0
    /// Amap v5 `/v5/direction/driving` strategies: `35` = no highway (default for motorcycles & long-distance fallback), `32` = Amap recommended.
    public static let drivingStrategyAvoidHighway = "35"
    public static let drivingStrategyAllowHighway = "32"

    private let session: URLSession
    private let routeSession: URLSession
    private let customDataLoader: (@Sendable (URL) async throws -> Data)?

    private static let queryValueAllowed: CharacterSet = {
        var cs = CharacterSet.urlQueryAllowed
        cs.remove(charactersIn: "+&=/?#")
        return cs
    }()

    public init(
        timeoutSeconds: TimeInterval = 10.0,
        routeTimeoutSeconds: TimeInterval = 25.0,
        customDataLoader: (@Sendable (URL) async throws -> Data)? = nil
    ) {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = timeoutSeconds
        cfg.timeoutIntervalForResource = timeoutSeconds + 4.0
        cfg.waitsForConnectivity = false
        cfg.allowsExpensiveNetworkAccess = true
        cfg.allowsConstrainedNetworkAccess = true
        self.session = URLSession(configuration: cfg)

        let effectiveRouteTimeout = max(timeoutSeconds, routeTimeoutSeconds)
        let routeCfg = URLSessionConfiguration.ephemeral
        routeCfg.timeoutIntervalForRequest = effectiveRouteTimeout
        routeCfg.timeoutIntervalForResource = effectiveRouteTimeout + 6.0
        routeCfg.waitsForConnectivity = false
        routeCfg.allowsExpensiveNetworkAccess = true
        routeCfg.allowsConstrainedNetworkAccess = true
        self.routeSession = URLSession(configuration: routeCfg)
        self.customDataLoader = customDataLoader
    }

    public static func normalizedKey(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func isPlausibleKey(_ raw: String) -> Bool {
        let k = normalizedKey(raw)
        guard k.count >= 16, k.count <= 64 else { return false }
        return k.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
    }

    /// Maps Amap `infocode` into fixed plain Chinese messages (NEVER forwards raw provider `info` text).
    public static func friendlyErrorMessage(infocode: String, rawInfo: String = "") -> String {
        _ = rawInfo
        switch infocode {
        case "10001":
            return "高德 Key 无效或已停用，请核对后重新保存"
        case "10002":
            return "当前高德 Key 未开通该地图服务权限"
        case "10003":
            return "高德 Key 今日免费额度已用完，请明日再试"
        case "10004":
            return "请求过于频繁，请稍后再试"
        case "10009":
            return "Key 类型不匹配：请在高德控制台新建服务平台为「Web服务」的 Key"
        case "10010", "10011", "10012":
            return "高德 Key 访问受限，请检查控制台白名单或权限设置"
        case "10020", "10021":
            return "高德 Key 账号额度受限，请检查控制台实名认证状态"
        case "20000":
            return "导航请求参数无效，请检查定位和目的地后重试"
        case "20003":
            return "地图算路服务返回未知错误，请稍后重试"
        case "20800":
            return "起终点不在中国大陆服务范围内，请检查定位或目的地"
        case "20801":
            return "起点或终点附近未找到可通行道路，请微调地点重试"
        case "20802":
            return "路线规划失败，请微调起终点或换个目的地重试"
        case "20803":
            return "起终点距离过远，超出当前模式的单次规划范围"
        case "30000", "30001", "30002", "30003":
            return "地图算路引擎响应超时或异常，请稍后重试"
        default:
            return "高德地图服务暂不可用，请稍后重试"
        }
    }

    // MARK: - Live Async Requests

    /// Verifies BOTH place search and cycling route planning permission on the user's Key.
    public func validateKey(_ rawKey: String) async throws {
        let key = Self.normalizedKey(rawKey)
        guard !key.isEmpty else { throw AmapNavigationError.missingKey }
        guard Self.isPlausibleKey(key) else { throw AmapNavigationError.invalidKeyFormat }
        _ = try await searchInputTips(key: key, keywords: "天安门", nearGcj02: nil)
        // Verify cycling routing service access with a short 220m urban test segment.
        let probeOrigin = NavigationGeoPoint(latitude: 39.9977, longitude: 116.4806)
        let probeDest = NavigationGeoPoint(latitude: 39.9997, longitude: 116.4806)
        _ = try await planCyclingRoute(
            key: key,
            originGcj02: probeOrigin,
            destinationGcj02: probeDest,
            destinationName: "验证路线",
            mode: .electrobike,
            allowLongDistanceFallback: false
        )
    }

    public func searchInputTips(
        key rawKey: String,
        keywords: String,
        nearGcj02: NavigationGeoPoint?
    ) async throws -> [NavigationPOI] {
        let key = Self.normalizedKey(rawKey)
        guard !key.isEmpty else { throw AmapNavigationError.missingKey }
        let q = keywords.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }

        var params: [(String, String)] = [
            ("key", key),
            ("keywords", q),
            ("datatype", "poi")
        ]
        if let nearGcj02 {
            params.append(("location", nearGcj02.amapLngLatString))
        }
        let data = try await getData(path: "/v3/assistant/inputtips", params: params)
        return try Self.parseInputTipsResponse(data, nearGcj02: nearGcj02)
    }

    /// Searches POIs with documented `/v5/place/around` locality bias when near a GPS coordinate,
    /// automatically falling back to nationwide `/v5/place/text` if no local hits are returned.
    public func searchPlaceText(
        key rawKey: String,
        keywords: String,
        nearGcj02: NavigationGeoPoint?,
        pageSize: Int = 15
    ) async throws -> [NavigationPOI] {
        let key = Self.normalizedKey(rawKey)
        guard !key.isEmpty else { throw AmapNavigationError.missingKey }
        let q = keywords.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        let clampedPage = "\(max(1, min(25, pageSize)))"

        if let nearGcj02 {
            let aroundParams: [(String, String)] = [
                ("key", key),
                ("keywords", q),
                ("location", nearGcj02.amapLngLatString),
                ("radius", "50000"),
                ("sortrule", "weight"),
                ("page_size", clampedPage)
            ]
            if let aroundData = try? await getData(path: "/v5/place/around", params: aroundParams),
               let localHits = try? Self.parsePlaceTextResponse(aroundData, nearGcj02: nearGcj02),
               !localHits.isEmpty {
                return localHits
            }
        }

        let textParams: [(String, String)] = [
            ("key", key),
            ("keywords", q),
            ("page_size", clampedPage)
        ]
        let data = try await getData(path: "/v5/place/text", params: textParams)
        return try Self.parsePlaceTextResponse(data, nearGcj02: nearGcj02)
    }

    /// Builds the Amap v5 direction endpoint path and query parameters for a given travel mode.
    /// Note: Amap `/v5/direction/motor` is a paid business-contract API unavailable to personal Web Service keys,
    /// so `.motorcycle` uses the free `/v5/direction/driving` endpoint (defaulting to `strategy=35` no-highway).
    public static func buildDirectionRequest(
        key: String,
        originGcj02: NavigationGeoPoint,
        destinationGcj02: NavigationGeoPoint,
        mode: NavigationTravelMode,
        avoidHighwayForMotorcycle: Bool = true,
        alternativeRouteCount: Int = 1
    ) -> (path: String, params: [(String, String)]) {
        let path: String
        var params: [(String, String)] = [
            ("key", key),
            ("origin", originGcj02.amapLngLatString),
            ("destination", destinationGcj02.amapLngLatString)
        ]
        switch mode {
        case .electrobike:
            path = "/v5/direction/electrobike"
        case .bicycling:
            path = "/v5/direction/bicycling"
        case .motorcycle:
            path = "/v5/direction/driving"
            params.append(("strategy", avoidHighwayForMotorcycle ? drivingStrategyAvoidHighway : drivingStrategyAllowHighway))
        }
        let clampedAlt = max(1, min(3, alternativeRouteCount))
        if clampedAlt > 1 {
            params.append(("alternative_route", "\(clampedAlt)"))
        }
        params.append(("show_fields", "cost,navi,polyline"))
        return (path, params)
    }

    /// Decides whether a two-wheeler (`electrobike`/`bicycling`) routing error should transparently fall back
    /// to no-highway `/v5/direction/driving` so long-distance navigation succeeds instead of failing with `20803`.
    public static func shouldFallbackToLongDistanceDriving(
        for error: AmapNavigationError,
        mode: NavigationTravelMode,
        straightDistanceMeters: Double
    ) -> Bool {
        guard mode == .electrobike || mode == .bicycling else { return false }
        switch error {
        case .serviceError(let infocode, _):
            if infocode == "20803" {
                return true
            }
            if straightDistanceMeters >= longDistanceFallbackMinStraightMeters,
               (infocode == "20802" || infocode == "20003") {
                return true
            }
            return false
        case .emptyRoute:
            return straightDistanceMeters >= longDistanceFallbackMinStraightMeters
        default:
            return false
        }
    }

    /// Plans up to `maxAlternatives` (1...3) candidate routes for user selection, with automatic long-distance fallback.
    public func planRouteOptions(
        key rawKey: String,
        originGcj02: NavigationGeoPoint,
        destinationGcj02: NavigationGeoPoint,
        destinationName: String,
        mode: NavigationTravelMode,
        avoidHighwayForMotorcycle: Bool = true,
        maxAlternatives: Int = 3,
        allowLongDistanceFallback: Bool = true
    ) async throws -> [NavigationRoute] {
        let key = Self.normalizedKey(rawKey)
        guard !key.isEmpty else { throw AmapNavigationError.missingKey }
        let clampedMax = max(1, min(3, maxAlternatives))

        func fetchAndParse(
            requestMode: NavigationTravelMode,
            avoidHighway: Bool,
            outputMode: NavigationTravelMode,
            isFallback: Bool
        ) async throws -> [NavigationRoute] {
            let req = Self.buildDirectionRequest(
                key: key,
                originGcj02: originGcj02,
                destinationGcj02: destinationGcj02,
                mode: requestMode,
                avoidHighwayForMotorcycle: avoidHighway,
                alternativeRouteCount: clampedMax
            )
            do {
                let data = try await getData(path: req.path, params: req.params, useRouteTimeout: true)
                return try Self.parseDirectionV5Routes(
                    data,
                    mode: outputMode,
                    fallbackOrigin: originGcj02,
                    fallbackDestination: destinationGcj02,
                    destinationName: destinationName,
                    usedLongDistanceFallback: isFallback,
                    maxRoutes: clampedMax
                )
            } catch let AmapNavigationError.serviceError(infocode, _) where infocode == "20000" && clampedMax > 1 {
                // Defensive retry without `alternative_route` in case a specific Amap endpoint rejects it with INVALID_PARAMS.
                let singleReq = Self.buildDirectionRequest(
                    key: key,
                    originGcj02: originGcj02,
                    destinationGcj02: destinationGcj02,
                    mode: requestMode,
                    avoidHighwayForMotorcycle: avoidHighway,
                    alternativeRouteCount: 1
                )
                let data = try await getData(path: singleReq.path, params: singleReq.params, useRouteTimeout: true)
                return try Self.parseDirectionV5Routes(
                    data,
                    mode: outputMode,
                    fallbackOrigin: originGcj02,
                    fallbackDestination: destinationGcj02,
                    destinationName: destinationName,
                    usedLongDistanceFallback: isFallback,
                    maxRoutes: clampedMax
                )
            }
        }

        do {
            return try await fetchAndParse(
                requestMode: mode,
                avoidHighway: avoidHighwayForMotorcycle,
                outputMode: mode,
                isFallback: false
            )
        } catch let amapErr as AmapNavigationError {
            let straightDist = GeoCoordMath.haversineMeters(originGcj02, destinationGcj02)
            guard allowLongDistanceFallback,
                  Self.shouldFallbackToLongDistanceDriving(
                    for: amapErr,
                    mode: mode,
                    straightDistanceMeters: straightDist
                  ) else {
                throw amapErr
            }
            return try await fetchAndParse(
                requestMode: .motorcycle,
                avoidHighway: true,
                outputMode: mode,
                isFallback: true
            )
        }
    }

    public func planCyclingRoute(
        key rawKey: String,
        originGcj02: NavigationGeoPoint,
        destinationGcj02: NavigationGeoPoint,
        destinationName: String,
        mode: NavigationTravelMode,
        avoidHighwayForMotorcycle: Bool = true,
        allowLongDistanceFallback: Bool = true
    ) async throws -> NavigationRoute {
        let routes = try await planRouteOptions(
            key: rawKey,
            originGcj02: originGcj02,
            destinationGcj02: destinationGcj02,
            destinationName: destinationName,
            mode: mode,
            avoidHighwayForMotorcycle: avoidHighwayForMotorcycle,
            maxAlternatives: 1,
            allowLongDistanceFallback: allowLongDistanceFallback
        )
        guard let first = routes.first else {
            throw AmapNavigationError.emptyRoute
        }
        return first
    }

    public static func buildQueryURL(path: String, params: [(String, String)]) -> URL? {
        let encoded = params.map { pair -> String in
            let k = pair.0.addingPercentEncoding(withAllowedCharacters: queryValueAllowed) ?? pair.0
            let v = pair.1.addingPercentEncoding(withAllowedCharacters: queryValueAllowed) ?? pair.1
            return "\(k)=\(v)"
        }.joined(separator: "&")
        return URL(string: "\(baseURL)\(path)?\(encoded)")
    }

    public static func buildStaticMapURL(
        key rawKey: String,
        centerGcj02: NavigationGeoPoint,
        zoom: Int = 16,
        sizePx: Int = 512
    ) -> URL? {
        let key = normalizedKey(rawKey)
        guard !key.isEmpty else { return nil }
        return buildQueryURL(path: "/v3/staticmap", params: [
            ("key", key),
            ("location", centerGcj02.amapLngLatString),
            ("zoom", "\(max(3, min(17, zoom)))"),
            ("size", "\(sizePx)*\(sizePx)"),
            ("scale", "1")
        ])
    }

    public func fetchStaticMapPNG(
        key rawKey: String,
        centerGcj02: NavigationGeoPoint,
        zoom: Int = 16,
        sizePx: Int = 512
    ) async throws -> Data {
        guard let url = Self.buildStaticMapURL(key: rawKey, centerGcj02: centerGcj02, zoom: zoom, sizePx: sizePx) else {
            throw AmapNavigationError.missingKey
        }
        let data = try await fetchDataWithTransientRetry(url: url)
        // Validate PNG/JPEG magic bytes (Amap returns JSON error text when key/quota fails).
        let isPNG = data.count > 16 && data[0] == 0x89 && data[1] == 0x50 && data[2] == 0x4E && data[3] == 0x47
        let isJPG = data.count > 16 && data[0] == 0xFF && data[1] == 0xD8
        if !isPNG && !isJPG {
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let code = Self.stringValue(obj["infocode"])
                throw AmapNavigationError.serviceError(
                    infocode: code,
                    message: Self.friendlyErrorMessage(infocode: code)
                )
            }
            throw AmapNavigationError.invalidResponse
        }
        return data
    }

    // MARK: - Pure Offline-Testable Parsers

    public static func parseInputTipsResponse(
        _ data: Data,
        nearGcj02: NavigationGeoPoint? = nil
    ) throws -> [NavigationPOI] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AmapNavigationError.invalidResponse
        }
        try checkStatus(root)
        guard let tips = root["tips"] as? [[String: Any]] else {
            return []
        }
        var results: [NavigationPOI] = []
        results.reserveCapacity(tips.count)
        for (idx, item) in tips.enumerated() {
            let locStr = stringValue(item["location"])
            guard let coord = NavigationGeoPoint.parseAmapLngLat(locStr) else { continue }
            let name = stringValue(item["name"])
            guard !name.isEmpty else { continue }
            let rawId = stringValue(item["id"])
            let id = rawId.isEmpty ? "tip_\(idx)_\(locStr)" : rawId
            let address = stringValue(item["address"])
            let district = stringValue(item["district"])
            let dist = nearGcj02.map { GeoCoordMath.haversineMeters($0, coord) }
            results.append(NavigationPOI(
                id: id,
                name: name,
                address: address,
                district: district,
                coordinate: coord,
                distanceMeters: dist
            ))
        }
        return results
    }

    public static func parsePlaceTextResponse(
        _ data: Data,
        nearGcj02: NavigationGeoPoint? = nil
    ) throws -> [NavigationPOI] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AmapNavigationError.invalidResponse
        }
        try checkStatus(root)
        guard let pois = root["pois"] as? [[String: Any]] else {
            return []
        }
        var results: [NavigationPOI] = []
        results.reserveCapacity(pois.count)
        for (idx, item) in pois.enumerated() {
            let locStr = stringValue(item["location"])
            guard let coord = NavigationGeoPoint.parseAmapLngLat(locStr) else { continue }
            let name = stringValue(item["name"])
            guard !name.isEmpty else { continue }
            let rawId = stringValue(item["id"])
            let id = rawId.isEmpty ? "poi_\(idx)_\(locStr)" : rawId
            let address = stringValue(item["address"])
            let city = stringValue(item["cityname"])
            let ad = stringValue(item["adname"])
            let district = ad.isEmpty ? city : (city.isEmpty || city == ad ? ad : "\(city)\(ad)")
            let dist = nearGcj02.map { GeoCoordMath.haversineMeters($0, coord) }
            results.append(NavigationPOI(
                id: id,
                name: name,
                address: address,
                district: district,
                coordinate: coord,
                distanceMeters: dist
            ))
        }
        return results
    }

    public static func parseDirectionV5Response(
        _ data: Data,
        mode: NavigationTravelMode,
        fallbackOrigin: NavigationGeoPoint,
        fallbackDestination: NavigationGeoPoint,
        destinationName: String,
        usedLongDistanceFallback: Bool = false
    ) throws -> NavigationRoute {
        let routes = try parseDirectionV5Routes(
            data,
            mode: mode,
            fallbackOrigin: fallbackOrigin,
            fallbackDestination: fallbackDestination,
            destinationName: destinationName,
            usedLongDistanceFallback: usedLongDistanceFallback,
            maxRoutes: 1
        )
        guard let first = routes.first else {
            throw AmapNavigationError.emptyRoute
        }
        return first
    }

    public static func parseDirectionV5Routes(
        _ data: Data,
        mode: NavigationTravelMode,
        fallbackOrigin: NavigationGeoPoint,
        fallbackDestination: NavigationGeoPoint,
        destinationName: String,
        usedLongDistanceFallback: Bool = false,
        maxRoutes: Int = 3
    ) throws -> [NavigationRoute] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AmapNavigationError.invalidResponse
        }
        try checkStatus(root)
        guard let routeObj = root["route"] as? [String: Any],
              let paths = routeObj["paths"] as? [[String: Any]],
              !paths.isEmpty else {
            throw AmapNavigationError.emptyRoute
        }

        let origin = NavigationGeoPoint.parseAmapLngLat(stringValue(routeObj["origin"])) ?? fallbackOrigin
        let dest = NavigationGeoPoint.parseAmapLngLat(stringValue(routeObj["destination"])) ?? fallbackDestination
        let safeName = destinationName.isEmpty ? "目的地" : destinationName
        let limit = max(1, min(3, maxRoutes))
        var routes: [NavigationRoute] = []
        routes.reserveCapacity(min(paths.count, limit))

        for pathObj in paths {
            if routes.count >= limit { break }
            guard let parsed = parseSingleDirectionPath(
                pathObj,
                mode: mode,
                origin: origin,
                destination: dest,
                destinationName: safeName,
                usedLongDistanceFallback: usedLongDistanceFallback
            ) else {
                continue
            }
            let isDup = routes.contains { existing in
                abs(existing.totalDistanceMeters - parsed.totalDistanceMeters) < 5.0
                    && abs(existing.totalDurationSeconds - parsed.totalDurationSeconds) < 5.0
                    && existing.viaRoads == parsed.viaRoads
                    && existing.steps.count == parsed.steps.count
            }
            if !isDup {
                routes.append(parsed)
            }
        }

        guard !routes.isEmpty else {
            throw AmapNavigationError.emptyRoute
        }
        return routes
    }

    private static func parseSingleDirectionPath(
        _ bestPath: [String: Any],
        mode: NavigationTravelMode,
        origin: NavigationGeoPoint,
        destination: NavigationGeoPoint,
        destinationName: String,
        usedLongDistanceFallback: Bool
    ) -> NavigationRoute? {
        let pathDist = finiteNonNegativeDouble(bestPath["distance"]) ?? 0.0
        let pathCost = bestPath["cost"] as? [String: Any]
        let pathDur = finiteNonNegativeDouble(bestPath["duration"])
            ?? finiteNonNegativeDouble(pathCost?["duration"])
            ?? 0.0
        let rawStrategy = stringValue(bestPath["strategy"])
        let strategyLabel = (!rawStrategy.isEmpty && !rawStrategy.allSatisfy(\.isNumber)) ? rawStrategy : ""
        let pathLights = finiteNonNegativeDouble(pathCost?["traffic_lights"])
            ?? finiteNonNegativeDouble(bestPath["traffic_lights"])
        let pathTolls = finiteNonNegativeDouble(pathCost?["tolls"])
            ?? finiteNonNegativeDouble(bestPath["tolls"])

        let rawSteps = (bestPath["steps"] as? [[String: Any]]) ?? []
        var steps: [NavigationRouteStep] = []
        steps.reserveCapacity(rawSteps.count)
        var sumDist = 0.0
        var sumDur = 0.0
        var summedStepLights = 0
        var hasStepLights = false

        for stepObj in rawSteps {
            let instruction = stringValue(stepObj["instruction"])
            let roadName = stringValue(stepObj["road_name"])
            let orientation = stringValue(stepObj["orientation"])
            let poly = parsePolyline(stringValue(stepObj["polyline"]))
            guard !poly.isEmpty else { continue }

            let geoLen = polylineLengthMeters(poly)
            let parsedDist = finiteNonNegativeDouble(stepObj["step_distance"])
                ?? finiteNonNegativeDouble(stepObj["distance"])
                ?? 0.0
            let stepDist = parsedDist > 0.0 ? parsedDist : geoLen
            let stepCost = stepObj["cost"] as? [String: Any]
            let parsedDur = finiteNonNegativeDouble(stepCost?["duration"])
                ?? finiteNonNegativeDouble(stepObj["duration"])
            let fallbackSpeedMps: Double
            switch mode {
            case .motorcycle: fallbackSpeedMps = 13.9
            case .electrobike: fallbackSpeedMps = usedLongDistanceFallback ? 8.5 : 5.5
            case .bicycling: fallbackSpeedMps = 3.8
            }
            let stepDur = parsedDur ?? max(1.0, stepDist / fallbackSpeedMps)
            if let sLights = finiteNonNegativeDouble(stepCost?["traffic_lights"]) {
                summedStepLights += Int(sLights.rounded())
                hasStepLights = true
            }
            let naviObj = (stepObj["navi"] as? [String: Any]) ?? (stepCost?["navi"] as? [String: Any])
            let rawAction = stringValue(naviObj?["action"]).isEmpty
                ? stringValue(stepObj["action"])
                : stringValue(naviObj?["action"])
            let assistAction = stringValue(naviObj?["assistant_action"]).isEmpty
                ? stringValue(stepObj["assistant_action"])
                : stringValue(naviObj?["assistant_action"])
            let maneuver = NavigationManeuver.fromAmapAction(
                rawAction,
                assistantAction: assistAction,
                instruction: instruction
            )
            sumDist += stepDist
            sumDur += stepDur
            steps.append(NavigationRouteStep(
                instruction: instruction,
                roadName: roadName,
                orientation: orientation,
                distanceMeters: stepDist,
                durationSeconds: stepDur,
                maneuver: maneuver,
                rawAction: rawAction,
                polyline: poly
            ))
        }

        guard !steps.isEmpty else { return nil }

        let resolvedLights: Int? = pathLights.map { Int($0.rounded()) } ?? (hasStepLights ? summedStepLights : nil)
        return NavigationRoute(
            travelMode: mode,
            origin: origin,
            destination: destination,
            destinationName: destinationName,
            totalDistanceMeters: pathDist > 0.0 ? pathDist : sumDist,
            totalDurationSeconds: pathDur > 0.0 ? pathDur : sumDur,
            steps: steps,
            usedLongDistanceFallback: usedLongDistanceFallback,
            strategyLabel: strategyLabel,
            trafficLightsCount: resolvedLights,
            tollsYuan: pathTolls,
            viaRoads: NavigationRoute.extractMajorViaRoads(from: steps)
        )
    }

    public static func parsePolyline(_ raw: String) -> [NavigationGeoPoint] {
        guard !raw.isEmpty else { return [] }
        let pairs = raw.split(separator: ";")
        var pts: [NavigationGeoPoint] = []
        pts.reserveCapacity(pairs.count)
        for pair in pairs {
            if let pt = NavigationGeoPoint.parseAmapLngLat(String(pair)) {
                if let last = pts.last,
                   abs(last.latitude - pt.latitude) < 1e-7 && abs(last.longitude - pt.longitude) < 1e-7 {
                    continue
                }
                pts.append(pt)
            }
        }
        return pts
    }

    private static func polylineLengthMeters(_ pts: [NavigationGeoPoint]) -> Double {
        guard pts.count >= 2 else { return 0.0 }
        var total = 0.0
        for i in 0..<(pts.count - 1) {
            total += GeoCoordMath.haversineMeters(pts[i], pts[i + 1])
        }
        return total
    }

    // MARK: - Internal Helpers

    /// Shared HTTPS GET used by navigation and the weather data source (`AmapWeatherService`).
    func getData(path: String, params: [(String, String)], useRouteTimeout: Bool = false) async throws -> Data {
        guard let url = Self.buildQueryURL(path: path, params: params) else {
            throw AmapNavigationError.invalidResponse
        }
        return try await fetchDataWithTransientRetry(url: url, useRouteTimeout: useRouteTimeout)
    }

    private func fetchDataWithTransientRetry(url: URL, useRouteTimeout: Bool = false) async throws -> Data {
        if let customDataLoader {
            return try await customDataLoader(url)
        }
        let targetSession = useRouteTimeout ? routeSession : session
        var lastError: AmapNavigationError = .networkUnavailable(diagnosticCode: "network_error")
        for attempt in 0..<2 {
            try Task.checkCancellation()
            do {
                let (data, response) = try await targetSession.data(from: url)
                if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                    throw AmapNavigationError.serviceUnavailable(diagnosticCode: "http_\(http.statusCode)")
                }
                return data
            } catch let cancel as CancellationError {
                throw cancel
            } catch let amapErr as AmapNavigationError {
                throw amapErr
            } catch let urlErr as URLError {
                if urlErr.code == .cancelled {
                    throw CancellationError()
                }
                if urlErr.code == .timedOut {
                    lastError = .networkTimeout(diagnosticCode: "url_timeout")
                } else {
                    lastError = .networkUnavailable(diagnosticCode: "url_\(urlErr.code.rawValue)")
                }
                let retryable = urlErr.code == .networkConnectionLost
                    || urlErr.code == .notConnectedToInternet
                    || urlErr.code == .cannotConnectToHost
                if attempt == 0 && retryable {
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    continue
                }
                throw lastError
            } catch {
                throw AmapNavigationError.networkUnavailable(diagnosticCode: "transport_error")
            }
        }
        throw lastError
    }

    private static func checkStatus(_ root: [String: Any]) throws {
        let status = stringValue(root["status"])
        let infocode = stringValue(root["infocode"])
        if status == "1" {
            return
        }
        throw AmapNavigationError.serviceError(
            infocode: infocode,
            message: friendlyErrorMessage(infocode: infocode)
        )
    }

    private static func stringValue(_ raw: Any?) -> String {
        if let s = raw as? String {
            return s.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let n = raw as? NSNumber {
            return n.stringValue
        }
        return ""
    }

    private static func finiteNonNegativeDouble(_ raw: Any?) -> Double? {
        let candidate: Double?
        if let d = raw as? Double {
            candidate = d
        } else if let i = raw as? Int {
            candidate = Double(i)
        } else if let n = raw as? NSNumber {
            candidate = n.doubleValue
        } else if let s = raw as? String {
            candidate = Double(s.trimmingCharacters(in: .whitespacesAndNewlines))
        } else {
            candidate = nil
        }
        guard let v = candidate, v.isFinite, v >= 0.0, v <= 1e8 else {
            return nil
        }
        return v
    }
}
