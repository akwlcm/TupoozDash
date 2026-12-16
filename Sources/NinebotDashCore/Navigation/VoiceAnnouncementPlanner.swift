// Copyright (c) 2026 Mostiiima / NYK555 (ported for NinebotDash)
// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).
// Voice architecture ported from Mostiiima/NinebotDash-VoiceiOS (GPL-3.0).

import Foundation

public enum VoiceAnnouncePriority: Int, Sendable, Comparable {
    case normal = 1
    case high = 2

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Distance bands at which a turn is announced. Mutually exclusive ranges, not thresholds.
/// A step is announced at most three times: 500 m, 200 m, 50 m.
public enum VoiceAnnounceTier: Int, CaseIterable, Sendable, Comparable {
    case fiveHundred = 0
    case twoHundred = 1
    case fifty = 2

    public var thresholdMeters: Double {
        switch self {
        case .fiveHundred: return 500
        case .twoHundred: return 200
        case .fifty: return 50
        }
    }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

    /// The single band covering `meters`, or `nil` when the turn is farther than 500 m / unusable.
    public static func tier(forMeters meters: Double) -> VoiceAnnounceTier? {
        guard meters.isFinite, meters >= 0, meters <= 500 else { return nil }
        return allCases.reversed().first { meters <= $0.thresholdMeters }
    }
}

/// How chatty guidance should be.
public enum VoiceAnnounceDensity: String, CaseIterable, Hashable, Sendable, Identifiable {
    case quiet
    case standard
    case detailed

    public var id: String { rawValue }

    /// Minimum gap between two ordinary turn cues.
    public var minGapSeconds: TimeInterval {
        switch self {
        case .quiet: return 20
        case .standard: return 10
        case .detailed: return 5
        }
    }

    public var includesFiveHundredCue: Bool { self != .quiet }

    public var displayName: String {
        switch self {
        case .quiet: return "简洁"
        case .standard: return "标准"
        case .detailed: return "详细"
        }
    }

    public var summary: String {
        switch self {
        case .quiet: return "间隔 20 秒，不播 500 米提前提示"
        case .standard: return "间隔 10 秒，三个档位齐全"
        case .detailed: return "间隔 5 秒，陌生路段提前准备"
        }
    }
}

/// De-duplication key: one announcement per (route generation, road, band).
public struct VoiceAnnounceKey: Hashable, Sendable {
    let epoch: UInt64
    let road: String
    let tier: Int
}

/// One ready-to-speak line.
public struct VoiceAnnouncement: Equatable, Sendable {
    public let text: String
    public let tier: VoiceAnnounceTier?
    public let priority: VoiceAnnouncePriority
}

/// Pure decision layer: decides *what* to announce and *when*, never how to speak it.
public struct VoiceAnnouncementPlanner: Sendable {
    public private(set) var epoch: UInt64 = 0
    public var density: VoiceAnnounceDensity

    private var spoken: Set<VoiceAnnounceKey> = []
    private var arrivalAnnounced = false
    private var offRouteAnnounced = false
    private var lastNormalCueAt: TimeInterval = -.infinity

    public init(density: VoiceAnnounceDensity = .standard) {
        self.density = density
    }

    /// Starts a new route generation (first plan or a successful reroute).
    public mutating func beginRoute() {
        epoch &+= 1
        spoken.removeAll(keepingCapacity: true)
        arrivalAnnounced = false
        offRouteAnnounced = false
        lastNormalCueAt = -.infinity
    }

    public mutating func endRoute() { beginRoute() }

    /// Feeds one HUD sample; returns the line to speak, or `nil` when nothing is due.
    public mutating func plan(hud: NavigationHUDState, now: TimeInterval) -> VoiceAnnouncement? {
        guard hud.status == .navigating || hud.status == .rerouting else { return nil }
        guard !hud.isDemoRoute else { return nil }

        // Off-route: announce the "recalculating" line once per planner epoch. The dedicated
        // event wording lives in rerouting(); we surface it here so a mid-ride detour is spoken
        // instead of silently swallowed.
        if hud.status == .rerouting {
            guard !offRouteAnnounced else { return nil }
            offRouteAnnounced = true
            return Self.rerouting()
        }
        offRouteAnnounced = false

        let meters = hud.nextTurnDistanceMeters
        guard meters.isFinite, meters >= 0 else { return nil }

        if hud.maneuver == .arrive {
            guard !arrivalAnnounced else { return nil }
            arrivalAnnounced = true
            return VoiceAnnouncement(text: Self.arrivingText(), tier: nil, priority: .normal)
        }

        guard let tier = VoiceAnnounceTier.tier(forMeters: meters) else { return nil }
        if tier == .fiveHundred, !density.includesFiveHundredCue { return nil }

        let key = VoiceAnnounceKey(epoch: epoch, road: hud.nextRoadName, tier: tier.rawValue)
        guard !spoken.contains(key) else { return nil }
        if now - lastNormalCueAt < density.minGapSeconds { return nil }

        // Consume every farther band once this cue is committed so GPS jitter can't replay a stale line.
        for farther in VoiceAnnounceTier.allCases where farther < tier {
            spoken.insert(VoiceAnnounceKey(epoch: epoch, road: hud.nextRoadName, tier: farther.rawValue))
        }
        spoken.insert(key)
        lastNormalCueAt = now

        return VoiceAnnouncement(
            text: Self.turnText(for: tier, meters: meters, hud: hud),
            tier: tier,
            priority: .normal
        )
    }

    // MARK: - Text generation

    public static func turnText(for tier: VoiceAnnounceTier, meters: Double, hud: NavigationHUDState) -> String {
        let action = hud.maneuver.shortChineseAction
        if tier == .fiveHundred { return "前方 " + distanceText(meters) + action }
        return "前方 " + distanceText(meters) + action + roadTail(hud)
    }

    public static func roadTail(_ hud: NavigationHUDState) -> String {
        let road = hud.nextRoadName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard hud.maneuver != .straight, !road.isEmpty, road.count <= 12 else { return "" }
        return "，进入" + road
    }

    public static func distanceText(_ meters: Double) -> String {
        guard meters.isFinite, meters >= 0 else { return "" }
        if meters >= 1000 { return String(format: "%.1f 公里", (meters / 100.0).rounded() / 10.0) }
        if meters >= 500 { return "\(Int((meters / 50.0).rounded()) * 50) 米" }
        if meters >= 100 { return "\(Int((meters / 10.0).rounded()) * 10) 米" }
        return "\(max(10, Int((meters / 10.0).rounded()) * 10)) 米"
    }

    public static func arrivingText() -> String { "即将到达目的地" }

    // MARK: - Event wording

    public static func planningSucceeded(destination: String, totalMeters: Double) -> VoiceAnnouncement {
        VoiceAnnouncement(
            text: "已为您规划到\(destination)的路线，全程\(routeDistanceText(totalMeters))",
            tier: nil,
            priority: .high
        )
    }

    public static func rerouting() -> VoiceAnnouncement {
        VoiceAnnouncement(text: "已偏航，正在重新规划路线", tier: nil, priority: .high)
    }

    public static func rerouteSucceeded(destination: String) -> VoiceAnnouncement {
        VoiceAnnouncement(text: "已重新规划路线，继续前往\(destination)", tier: nil, priority: .high)
    }

    public static func arrived() -> VoiceAnnouncement {
        VoiceAnnouncement(text: "已到达目的地，导航结束", tier: nil, priority: .high)
    }

    public static func sample() -> VoiceAnnouncement {
        VoiceAnnouncement(text: "前方 200 米左转，进入望京街", tier: .twoHundred, priority: .high)
    }

    public static func routeDistanceText(_ meters: Double) -> String {
        guard meters.isFinite, meters > 0 else { return "未知距离" }
        return String(format: "%.1f 公里", (meters / 100.0).rounded() / 10.0)
    }
}
