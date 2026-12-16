// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).
// Modified 2026-12-04 by chang797 for upstream review.

import Foundation

/// Outcome of feeding a raw BLE notification chunk into an `ExternalControllerDriver`.
public struct ControllerDecodeResult: Sendable, Equatable {
    public var validFrames: Int
    public var droppedBytes: Int
    public var speedUpdated: Bool
    public var telemetryUpdated: Bool
    public var autoParamsUpdated: Bool
    public var protocolLabel: String?
    public var diagnosticMessage: String?

    public init(
        validFrames: Int = 0,
        droppedBytes: Int = 0,
        speedUpdated: Bool = false,
        telemetryUpdated: Bool = false,
        autoParamsUpdated: Bool = false,
        protocolLabel: String? = nil,
        diagnosticMessage: String? = nil
    ) {
        self.validFrames = validFrames
        self.droppedBytes = droppedBytes
        self.speedUpdated = speedUpdated
        self.telemetryUpdated = telemetryUpdated
        self.autoParamsUpdated = autoParamsUpdated
        self.protocolLabel = protocolLabel
        self.diagnosticMessage = diagnosticMessage
    }
}

/// Single strictly read-only outbound BLE command emitted by an `ExternalControllerDriver`.
public struct ControllerOutboundFrame: Sendable, Equatable {
    public let data: Data
    public let delayAfterMs: Int

    public init(data: Data, delayAfterMs: Int = 0) {
        self.data = data
        self.delayAfterMs = max(0, delayAfterMs)
    }
}

/// Scheduled outbound batch and optional diagnostic log produced on a driver tick.
public struct ControllerTickPlan: Sendable, Equatable {
    public let frames: [ControllerOutboundFrame]
    public let diagnosticMessage: String?

    public static let none = ControllerTickPlan(frames: [], diagnosticMessage: nil)

    public init(frames: [ControllerOutboundFrame] = [], diagnosticMessage: String? = nil) {
        self.frames = frames
        self.diagnosticMessage = diagnosticMessage
    }
}

/// Strictly read-only protocol driver boundary for external motor controllers.
/// Each supported controller brand (FarDriver, LingBo, APT, etc.) implements
/// this interface without touching platform BLE transport, telemetry arbitration, or UI code.
public protocol ExternalControllerDriver: AnyObject {
    var kind: ExternalControllerKind { get }
    var bleProfile: ControllerBLEProfile { get }

    /// Preferred client tick cadence (seconds) for active-polling drivers.
    var preferredTickIntervalSec: TimeInterval { get }
    /// Extra handshake/probe grace seconds added to standard stale timeout before first valid frame arrives.
    var extraHandshakeGraceSec: TimeInterval { get }
    /// Whether client may automatically flip WriteWithoutResponse <-> WriteWithResponse once if silent.
    var supportsWriteModeAutoFlip: Bool { get }
    /// Minimum time needed to try a driver's initial read protocols in one BLE write mode.
    var minimumWriteModeProbeSec: TimeInterval { get }

    func reset()
    func matchesDiscoveredDevice(_ device: BLEDiscoveredDevice) -> Bool

    /// Builds a config-aware BLE profile (e.g. injecting LingBo optional FFC0 bonding payload).
    func bleProfile(for config: ExternalControllerConfig) -> ControllerBLEProfile

    /// Parses incoming notification bytes into normalized telemetry and optional auto-read params.
    func ingestNotification(
        _ chunk: Data,
        into telemetry: inout ExternalControllerTelemetry,
        config: ExternalControllerConfig,
        now: Date,
        uptime: TimeInterval
    ) -> ControllerDecodeResult

    /// Recomputes derived speed/RPM metrics immediately when user edits wheel/pole/calibration config.
    func recomputeDerivedMetrics(
        into telemetry: inout ExternalControllerTelemetry,
        config: ExternalControllerConfig
    )

    /// Optional strictly read-only keepalive/poll packet (must NEVER modify controller parameters).
    func makeReadOnlyKeepaliveIfNeeded(
        uptime: TimeInterval,
        connectedAtUptime: TimeInterval,
        lastValidFrameUptime: TimeInterval?,
        lastKeepaliveUptime: TimeInterval?
    ) -> Data?

    /// Optional strictly read-only initialization burst sent immediately after notifications are enabled.
    func initialReadOnlyFrames(config: ExternalControllerConfig) -> [ControllerOutboundFrame]

    /// Optional strictly read-only periodic poll/tier-switch planner invoked on every client tick.
    func nextReadOnlyFrames(
        uptime: TimeInterval,
        connectedAtUptime: TimeInterval,
        lastValidFrameUptime: TimeInterval?,
        lastWriteUptime: TimeInterval?,
        currentTelemetry: ExternalControllerTelemetry,
        config: ExternalControllerConfig
    ) -> ControllerTickPlan

    /// Notifies the driver that the BLE client automatically flipped WriteWithoutResponse <-> WriteWithResponse.
    func onWriteModeFlipped(uptime: TimeInterval)
}

public extension ExternalControllerDriver {
    var preferredTickIntervalSec: TimeInterval { 0.5 }
    var extraHandshakeGraceSec: TimeInterval { 0.0 }
    var supportsWriteModeAutoFlip: Bool { false }
    var minimumWriteModeProbeSec: TimeInterval { 0 }

    func bleProfile(for config: ExternalControllerConfig) -> ControllerBLEProfile {
        bleProfile
    }

    func initialReadOnlyFrames(config: ExternalControllerConfig) -> [ControllerOutboundFrame] {
        []
    }

    func onWriteModeFlipped(uptime: TimeInterval) {}

    func nextReadOnlyFrames(
        uptime: TimeInterval,
        connectedAtUptime: TimeInterval,
        lastValidFrameUptime: TimeInterval?,
        lastWriteUptime: TimeInterval?,
        currentTelemetry: ExternalControllerTelemetry,
        config: ExternalControllerConfig
    ) -> ControllerTickPlan {
        if let pkt = makeReadOnlyKeepaliveIfNeeded(
            uptime: uptime,
            connectedAtUptime: connectedAtUptime,
            lastValidFrameUptime: lastValidFrameUptime,
            lastKeepaliveUptime: lastWriteUptime
        ) {
            return ControllerTickPlan(frames: [ControllerOutboundFrame(data: pkt)])
        }
        return .none
    }
}

/// Central extensible registry for all external motor controller drivers.
public enum ExternalControllerRegistry {
    public static func makeDriver(for kind: ExternalControllerKind) -> ExternalControllerDriver {
        switch kind {
        case .fardriver:
            return FarDriverControllerDriver()
        case .lingbo:
            return LingBoControllerDriver()
        case .suniu:
            return SuniuControllerDriver()
        case .spd:
            return SPDControllerDriver()
        case .ausi:
            return AUSIControllerDriver()
        case .aptAuto, .aptLegacy, .aptA8, .aptAusi:
            return APTControllerDriver(kind: kind)
        case .yanxin:
            return YanxinControllerDriver()
        }
    }

    public static func profile(for kind: ExternalControllerKind) -> ControllerBLEProfile {
        makeDriver(for: kind).bleProfile
    }

    public static func profile(for kind: ExternalControllerKind, config: ExternalControllerConfig) -> ControllerBLEProfile {
        makeDriver(for: kind).bleProfile(for: config)
    }

    public static func matchedKind(for device: BLEDiscoveredDevice) -> ExternalControllerKind? {
        // Check Yanxin (specific VIT manufacturer tag / names) before FarDriver FFE0 fallback,
        // and specific APT sub-hints (AUSI / A8) before standalone AUSI and generic APT legacy fallback.
        let probeOrder: [ExternalControllerKind] = [.yanxin, .fardriver, .lingbo, .suniu, .spd, .aptAusi, .ausi, .aptA8, .aptLegacy]
        for kind in probeOrder {
            let driver = makeDriver(for: kind)
            if driver.matchesDiscoveredDevice(device) {
                return kind
            }
        }
        return nil
    }

    /// Plain user-facing scanner badge text; shows neutral "APT 控制器" for generic APT advertisements
    /// that do not explicitly identify Legacy vs A8 vs AUSI.
    public static func scannerBadgeText(for device: BLEDiscoveredDevice) -> String? {
        guard let kind = matchedKind(for: device) else { return nil }
        if kind.isAPTVariant && !APTControllerDriver.hasExplicitVariantHint(deviceName: device.name) {
            return "APT 控制器"
        }
        return kind.displayName
    }

    public static func selectionKind(for device: BLEDiscoveredDevice, current: ExternalControllerKind) -> ExternalControllerKind {
        guard let matched = matchedKind(for: device) else { return current }
        if matched.isAPTVariant && !APTControllerDriver.hasExplicitVariantHint(deviceName: device.name) {
            return current.isAPTVariant ? current : .aptAuto
        }
        return matched
    }

    /// Global candidate Service UUIDs used for scanning / querying OS-connected external controllers.
    /// Deliberately excludes Ninebot's Nordic UART Service (`6E400001-...`) so connected Ninebot
    /// scooters never leak into external controller discovery lists.
    public static let allCandidateServiceUUIDs: [String] = {
        let excludedNUS = NinebotNUSConstants.serviceUUID.uppercased()
        var result: [String] = []
        var seen = Set<String>()
        for kind in ExternalControllerKind.allCases {
            for u in profile(for: kind).allCandidateServiceUUIDs {
                let norm = u.uppercased()
                if norm == excludedNUS { continue }
                if seen.insert(norm).inserted {
                    result.append(norm)
                }
            }
        }
        return result
    }()
}
