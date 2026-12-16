// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Route preference matching Amap v5 `electrobike`, `driving` (motorcycle), and `bicycling` endpoints.
public enum NavigationTravelMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case electrobike = "electrobike"
    case motorcycle = "motorcycle"
    case bicycling = "bicycling"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .electrobike: return "电动车骑行"
        case .motorcycle: return "摩托车导航"
        case .bicycling: return "自行车骑行"
        }
    }

    public var shortLabel: String {
        switch self {
        case .electrobike: return "电动车"
        case .motorcycle: return "摩托车"
        case .bicycling: return "自行车"
        }
    }
}

/// High-level navigation session state consumed by both App UI and DashCanvas themes.
public enum NavigationStatus: String, Codable, Sendable {
    case idle = "idle"
    case planning = "planning"
    case navigating = "navigating"
    case rerouting = "rerouting"
    case arrived = "arrived"
    case error = "error"
}

/// Turn-by-turn maneuver classification rendered as crisp high-contrast vector arrows.
public enum NavigationManeuver: String, Codable, Sendable {
    case straight = "straight"
    case left = "left"
    case right = "right"
    case slightLeft = "slight_left"
    case slightRight = "slight_right"
    case sharpLeft = "sharp_left"
    case sharpRight = "sharp_right"
    case uTurn = "u_turn"
    case roundabout = "roundabout"
    case arrive = "arrive"
    case unknown = "unknown"

    public var shortChineseAction: String {
        switch self {
        case .straight: return "直行"
        case .left: return "左转"
        case .right: return "右转"
        case .slightLeft: return "左前方"
        case .slightRight: return "右前方"
        case .sharpLeft: return "向左后转"
        case .sharpRight: return "向右后转"
        case .uTurn: return "掉头"
        case .roundabout: return "环岛"
        case .arrive: return "到达"
        case .unknown: return "沿路前行"
        }
    }

    /// Parses Amap `navi.action` / `assistant_action` / `instruction` text into a canonical maneuver icon.
    public static func fromAmapAction(_ action: String, assistantAction: String = "", instruction: String = "") -> NavigationManeuver {
        let combined = "\(action) \(assistantAction)".trimmingCharacters(in: .whitespacesAndNewlines)
        if let matched = matchKeyword(combined) {
            return matched
        }
        if let fallback = matchKeyword(instruction) {
            return fallback
        }
        return .straight
    }

    private static func matchKeyword(_ source: String) -> NavigationManeuver? {
        guard !source.isEmpty else { return nil }
        if source.contains("到达") || source.contains("目的地") { return .arrive }
        if source.contains("掉头") || source.contains("调头") { return .uTurn }
        if source.contains("环岛") { return .roundabout }
        if source.contains("左后") { return .sharpLeft }
        if source.contains("右后") { return .sharpRight }
        if source.contains("向左前方") || source.contains("左前方") || source.contains("靠左") || source.contains("靠最左") || source.contains("微左") {
            return .slightLeft
        }
        if source.contains("向右前方") || source.contains("右前方") || source.contains("靠右") || source.contains("靠最右") || source.contains("微右") {
            return .slightRight
        }
        if source.contains("左转") { return .left }
        if source.contains("右转") { return .right }
        if source.contains("直行") { return .straight }
        return nil
    }
}

/// Geographic coordinate pair (GCJ-02 inside Amap routes & POIs; raw GPS is tagged WGS-84 before conversion).
public struct NavigationGeoPoint: Equatable, Hashable, Codable, Sendable {
    public let latitude: Double
    public let longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    /// Formats as Amap `lng,lat` query parameter with 6 decimal places (~0.1 m precision).
    public var amapLngLatString: String {
        String(format: "%.6f,%.6f", longitude, latitude)
    }

    public static func parseAmapLngLat(_ raw: String) -> NavigationGeoPoint? {
        let parts = raw.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ",")
        guard parts.count == 2,
              let lng = Double(parts[0].trimmingCharacters(in: .whitespaces)),
              let lat = Double(parts[1].trimmingCharacters(in: .whitespaces)),
              lat.isFinite, lng.isFinite,
              abs(lat) <= 90.0, abs(lng) <= 180.0 else {
            return nil
        }
        return NavigationGeoPoint(latitude: lat, longitude: lng)
    }
}

/// Searchable destination candidate returned by Amap `inputtips` or `place/text`.
public struct NavigationPOI: Equatable, Codable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let address: String
    public let district: String
    public let coordinate: NavigationGeoPoint
    public let distanceMeters: Double?

    public init(
        id: String,
        name: String,
        address: String,
        district: String,
        coordinate: NavigationGeoPoint,
        distanceMeters: Double? = nil
    ) {
        self.id = id
        self.name = name
        self.address = address
        self.district = district
        self.coordinate = coordinate
        self.distanceMeters = distanceMeters
    }

    public var subtitle: String {
        let parts = [district, address].filter { !$0.isEmpty }
        if parts.isEmpty { return "目的地" }
        return parts.joined(separator: " · ")
    }
}

/// Single step in a planned Amap cycling/e-bike route.
public struct NavigationRouteStep: Equatable, Codable, Sendable {
    public let instruction: String
    public let roadName: String
    public let orientation: String
    public let distanceMeters: Double
    public let durationSeconds: Double
    public let maneuver: NavigationManeuver
    public let rawAction: String
    public let polyline: [NavigationGeoPoint]

    public init(
        instruction: String,
        roadName: String,
        orientation: String,
        distanceMeters: Double,
        durationSeconds: Double,
        maneuver: NavigationManeuver,
        rawAction: String,
        polyline: [NavigationGeoPoint]
    ) {
        self.instruction = instruction
        self.roadName = roadName
        self.orientation = orientation
        self.distanceMeters = distanceMeters
        self.durationSeconds = durationSeconds
        self.maneuver = maneuver
        self.rawAction = rawAction
        self.polyline = polyline
    }
}

/// Complete planned navigation route returned by Amap Web Service v5.
public struct NavigationRoute: Equatable, Codable, Sendable {
    public let travelMode: NavigationTravelMode
    public let origin: NavigationGeoPoint
    public let destination: NavigationGeoPoint
    public let destinationName: String
    public let totalDistanceMeters: Double
    public let totalDurationSeconds: Double
    public let steps: [NavigationRouteStep]
    /// True when an e-bike/bicycle route exceeded Amap's two-wheeler range limit and transparently fell back to no-highway driving routing.
    public let usedLongDistanceFallback: Bool
    /// Optional human-readable strategy label returned by Amap (e.g. "躲避拥堵", "不走高速"); empty when absent or numeric.
    public let strategyLabel: String
    /// Optional traffic-light count along the route (returned by Amap `cost.traffic_lights` when available).
    public let trafficLightsCount: Int?
    /// Optional highway/bridge toll estimate in CNY (returned by Amap `cost.tolls` when available).
    public let tollsYuan: Double?
    /// Top major named roads traversed along this route in traversal order (for multi-route comparison cards).
    public let viaRoads: [String]

    public init(
        travelMode: NavigationTravelMode,
        origin: NavigationGeoPoint,
        destination: NavigationGeoPoint,
        destinationName: String,
        totalDistanceMeters: Double,
        totalDurationSeconds: Double,
        steps: [NavigationRouteStep],
        usedLongDistanceFallback: Bool = false,
        strategyLabel: String = "",
        trafficLightsCount: Int? = nil,
        tollsYuan: Double? = nil,
        viaRoads: [String] = []
    ) {
        self.travelMode = travelMode
        self.origin = origin
        self.destination = destination
        self.destinationName = destinationName
        self.totalDistanceMeters = totalDistanceMeters
        self.totalDurationSeconds = totalDurationSeconds
        self.steps = steps
        self.usedLongDistanceFallback = usedLongDistanceFallback
        self.strategyLabel = strategyLabel
        self.trafficLightsCount = trafficLightsCount
        self.tollsYuan = tollsYuan
        self.viaRoads = viaRoads.isEmpty ? Self.extractMajorViaRoads(from: steps) : viaRoads
    }

    public var viaRoadsSummary: String {
        viaRoads.joined(separator: " → ")
    }

    /// Downsamples all step polylines into a compact overview polyline (preserving endpoints) for route-picker map previews.
    public func sampledOverviewPoints(maxPoints: Int = 140) -> [NavigationGeoPoint] {
        let cap = max(8, maxPoints)
        var all: [NavigationGeoPoint] = []
        for step in steps {
            for pt in step.polyline {
                if let last = all.last,
                   abs(last.latitude - pt.latitude) < 1e-6 && abs(last.longitude - pt.longitude) < 1e-6 {
                    continue
                }
                all.append(pt)
            }
        }
        guard all.count > cap else { return all }
        var out: [NavigationGeoPoint] = []
        out.reserveCapacity(cap)
        let denom = Double(cap - 1)
        let maxIdx = Double(all.count - 1)
        for i in 0..<cap {
            let idx = min(all.count - 1, Int((Double(i) / denom * maxIdx).rounded()))
            out.append(all[idx])
        }
        return out
    }

    /// Extracts the top `limit` longest distinct named roads along the route, ordered by first appearance.
    public static func extractMajorViaRoads(from steps: [NavigationRouteStep], limit: Int = 3) -> [String] {
        guard limit > 0, !steps.isEmpty else { return [] }
        var totals: [String: Double] = [:]
        var firstOrder: [String: Int] = [:]
        for (idx, step) in steps.enumerated() {
            let name = step.roadName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty,
                  name != "无名道路",
                  name != "内部道路",
                  name != "无名路" else {
                continue
            }
            totals[name, default: 0.0] += max(0.0, step.distanceMeters)
            if firstOrder[name] == nil {
                firstOrder[name] = idx
            }
        }
        let ranked = totals.sorted { lhs, rhs in
            if abs(lhs.value - rhs.value) > 1.0 {
                return lhs.value > rhs.value
            }
            return (firstOrder[lhs.key] ?? 0) < (firstOrder[rhs.key] ?? 0)
        }
        return ranked.prefix(limit)
            .sorted { (firstOrder[$0.key] ?? 0) < (firstOrder[$1.key] ?? 0) }
            .map(\.key)
    }

    /// Assigns concise, distinct Chinese comparison tags for 1..3 candidate routes.
    public static func assignCandidateLabels(for routes: [NavigationRoute]) -> [String] {
        guard !routes.isEmpty else { return [] }
        let minDuration = routes.map(\.totalDurationSeconds).min() ?? 0.0
        let minDistance = routes.map(\.totalDistanceMeters).min() ?? 0.0
        let lightValues = routes.compactMap(\.trafficLightsCount)
        let minLights = lightValues.count >= 2 ? lightValues.min() : nil

        var labels: [String] = []
        labels.reserveCapacity(routes.count)
        var usedTags: Set<String> = []

        for (idx, route) in routes.enumerated() {
            let rawStrat = route.strategyLabel.trimmingCharacters(in: .whitespacesAndNewlines)
            let candidate: String
            if idx == 0 {
                candidate = rawStrat.isEmpty ? "推荐路线" : rawStrat
            } else if !rawStrat.isEmpty && !usedTags.contains(rawStrat) {
                candidate = rawStrat
            } else if routes.count > 1,
                      route.totalDistanceMeters <= minDistance + 5.0,
                      routes.contains(where: { $0.totalDistanceMeters > minDistance + 80.0 }),
                      !usedTags.contains("距离最短") {
                candidate = "距离最短"
            } else if let ml = minLights,
                      let lights = route.trafficLightsCount,
                      lights == ml,
                      routes.contains(where: { ($0.trafficLightsCount ?? ml) > ml }),
                      !usedTags.contains("红绿灯最少") {
                candidate = "红绿灯最少"
            } else if routes.count > 1,
                      route.totalDurationSeconds <= minDuration + 5.0,
                      routes.contains(where: { $0.totalDurationSeconds > minDuration + 30.0 }),
                      !usedTags.contains("耗时最短") {
                candidate = "耗时最短"
            } else {
                candidate = "备选方案 \(idx + 1)"
            }
            usedTags.insert(candidate)
            labels.append(candidate)
        }
        return labels
    }

    private enum CodingKeys: String, CodingKey {
        case travelMode
        case origin
        case destination
        case destinationName
        case totalDistanceMeters
        case totalDurationSeconds
        case steps
        case usedLongDistanceFallback
        case strategyLabel
        case trafficLightsCount
        case tollsYuan
        case viaRoads
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.travelMode = try c.decode(NavigationTravelMode.self, forKey: .travelMode)
        self.origin = try c.decode(NavigationGeoPoint.self, forKey: .origin)
        self.destination = try c.decode(NavigationGeoPoint.self, forKey: .destination)
        self.destinationName = try c.decode(String.self, forKey: .destinationName)
        self.totalDistanceMeters = try c.decode(Double.self, forKey: .totalDistanceMeters)
        self.totalDurationSeconds = try c.decode(Double.self, forKey: .totalDurationSeconds)
        let decodedSteps = try c.decode([NavigationRouteStep].self, forKey: .steps)
        self.steps = decodedSteps
        self.usedLongDistanceFallback = try c.decodeIfPresent(Bool.self, forKey: .usedLongDistanceFallback) ?? false
        self.strategyLabel = try c.decodeIfPresent(String.self, forKey: .strategyLabel) ?? ""
        self.trafficLightsCount = try c.decodeIfPresent(Int.self, forKey: .trafficLightsCount)
        self.tollsYuan = try c.decodeIfPresent(Double.self, forKey: .tollsYuan)
        let decodedVia = try c.decodeIfPresent([String].self, forKey: .viaRoads) ?? []
        self.viaRoads = decodedVia.isEmpty ? Self.extractMajorViaRoads(from: decodedSteps) : decodedVia
    }
}

/// Screen-space point relative to the rider marker anchor inside the left symmetric map viewport (in pixels).
public struct NavigationMapPoint: Equatable, Sendable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// Render-ready immutable navigation HUD state carried inside `TelemetrySnapshot`.
/// Consumed directly by cross-platform `NavHudTheme.swift` (and its transpiled Kotlin twin).
public struct NavigationHUDState: Equatable, Sendable {
    public let status: NavigationStatus
    public let travelMode: NavigationTravelMode
    public let destinationName: String
    public let maneuver: NavigationManeuver
    public let nextTurnDistanceMeters: Double
    public let nextRoadName: String
    public let instructionText: String
    public let remainingDistanceMeters: Double
    public let remainingDurationSeconds: Double
    public let routeProgress: Double
    public let offRouteMeters: Double
    public let hasMapBackdrop: Bool
    public let mapBackdropOffsetX: Double
    public let mapBackdropOffsetY: Double
    public let mapBackdropScale: Double
    public let mapBackdropTilePx: Double
    public let mapBackdropToken: Int
    public let mapHeadingDeg: Double
    public let riderHeadingDeg: Double
    public let isNorthUp: Bool
    public let mapScaleMetersPerPx: Double
    public let upcomingPoints: [NavigationMapPoint]
    public let passedPoints: [NavigationMapPoint]
    public let hasNextTurnPoint: Bool
    public let nextTurnX: Double
    public let nextTurnY: Double
    public let hasDestPoint: Bool
    public let destX: Double
    public let destY: Double
    public let isDemoRoute: Bool
    public let simpleMode: Bool

    public init(
        status: NavigationStatus = .idle,
        travelMode: NavigationTravelMode = .electrobike,
        destinationName: String = "",
        maneuver: NavigationManeuver = .straight,
        nextTurnDistanceMeters: Double = 0,
        nextRoadName: String = "",
        instructionText: String = "",
        remainingDistanceMeters: Double = 0,
        remainingDurationSeconds: Double = 0,
        routeProgress: Double = 0,
        offRouteMeters: Double = 0,
        hasMapBackdrop: Bool = false,
        mapBackdropOffsetX: Double = 0,
        mapBackdropOffsetY: Double = 0,
        mapBackdropScale: Double = 1.0,
        mapBackdropTilePx: Double = 512.0,
        mapBackdropToken: Int = 0,
        mapHeadingDeg: Double = 0,
        riderHeadingDeg: Double? = nil,
        isNorthUp: Bool = false,
        mapScaleMetersPerPx: Double = 1.8,
        upcomingPoints: [NavigationMapPoint] = [],
        passedPoints: [NavigationMapPoint] = [],
        hasNextTurnPoint: Bool = false,
        nextTurnX: Double = 0,
        nextTurnY: Double = 0,
        hasDestPoint: Bool = false,
        destX: Double = 0,
        destY: Double = 0,
        isDemoRoute: Bool = false,
        simpleMode: Bool = false
    ) {
        self.status = status
        self.travelMode = travelMode
        self.destinationName = destinationName
        self.maneuver = maneuver
        self.nextTurnDistanceMeters = nextTurnDistanceMeters
        self.nextRoadName = nextRoadName
        self.instructionText = instructionText
        self.remainingDistanceMeters = remainingDistanceMeters
        self.remainingDurationSeconds = remainingDurationSeconds
        self.routeProgress = routeProgress
        self.offRouteMeters = offRouteMeters
        self.hasMapBackdrop = hasMapBackdrop
        self.mapBackdropOffsetX = mapBackdropOffsetX
        self.mapBackdropOffsetY = mapBackdropOffsetY
        self.mapBackdropScale = mapBackdropScale
        self.mapBackdropTilePx = mapBackdropTilePx
        self.mapBackdropToken = mapBackdropToken
        self.mapHeadingDeg = mapHeadingDeg
        self.riderHeadingDeg = riderHeadingDeg ?? mapHeadingDeg
        self.isNorthUp = isNorthUp
        self.mapScaleMetersPerPx = mapScaleMetersPerPx
        self.upcomingPoints = upcomingPoints
        self.passedPoints = passedPoints
        self.hasNextTurnPoint = hasNextTurnPoint
        self.nextTurnX = nextTurnX
        self.nextTurnY = nextTurnY
        self.hasDestPoint = hasDestPoint
        self.destX = destX
        self.destY = destY
        self.isDemoRoute = isDemoRoute
        self.simpleMode = simpleMode
    }
}

/// Masking helper so user Amap keys are never printed verbatim to logs.
public enum AmapKeyRedactor {
    public static func mask(_ key: String) -> String {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "(未配置)" }
        if trimmed.count <= 8 { return "****" }
        let prefix = trimmed.prefix(4)
        let suffix = trimmed.suffix(4)
        return "\(prefix)****\(suffix)"
    }
}
