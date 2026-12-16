// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).
// Modified 2026-12-04 by chang797 for upstream review.

import Foundation

/// Result returned after feeding a raw BLE notification chunk into a `BMSDriver`.
public struct BMSDecodeResult: Sendable, Equatable {
    public var validFrames: Int
    public var droppedBytes: Int
    public var telemetryUpdated: Bool
    public var detectedKind: BMSKind?
    public var protocolLabel: String?
    public var diagnosticMessage: String?

    public init(
        validFrames: Int = 0,
        droppedBytes: Int = 0,
        telemetryUpdated: Bool = false,
        detectedKind: BMSKind? = nil,
        protocolLabel: String? = nil,
        diagnosticMessage: String? = nil
    ) {
        self.validFrames = validFrames
        self.droppedBytes = droppedBytes
        self.telemetryUpdated = telemetryUpdated
        self.detectedKind = detectedKind
        self.protocolLabel = protocolLabel
        self.diagnosticMessage = diagnosticMessage
    }
}

/// Strictly read-only protocol driver boundary for smart BLE BMS protection boards.
/// Implementations MUST NEVER emit parameter-write, MOSFET-switch, calibration, or reboot frames.
public protocol BMSDriver: AnyObject {
    var kind: BMSKind { get }
    var bleProfile: BMSBLEProfile { get }

    func reset()

    /// Optional context hint passed right after GATT connection succeeds so drivers / auto-detectors
    /// can prioritize probing by discovered service UUID and device name.
    func onConnected(deviceName: String, activeServiceUUID: String?)

    /// Allows auto-probing drivers to tailor characteristic write preference (e.g. `FFE2` vs `FFE1`)
    /// based on the user's selected device name before GATT service discovery.
    func bleProfile(forDeviceNameHint nameHint: String) -> BMSBLEProfile

    /// Returns confidence score (> 0 means likely match) for sorting/badging in the scanner sheet.
    func matchConfidence(for device: BLEDiscoveredDevice) -> Int

    /// Strictly read-only handshake / info request frames sent right after GATT notify is enabled.
    func initialHandshakeFrames() -> [Data]

    /// Strictly read-only periodic poll frames; returns empty array if not due yet or driver streams passively.
    func nextPollFrames(
        uptime: TimeInterval,
        connectedAtUptime: TimeInterval,
        lastValidFrameUptime: TimeInterval?,
        lastPollUptime: TimeInterval?,
        pollIntervalSec: TimeInterval
    ) -> [Data]

    /// Feeds raw BLE notification bytes, reassembles frames, validates checksums, and updates `telemetry`.
    func ingestNotification(
        _ chunk: Data,
        into telemetry: inout BMSTelemetry,
        now: Date,
        uptime: TimeInterval
    ) -> BMSDecodeResult
}

public extension BMSDriver {
    func onConnected(deviceName: String, activeServiceUUID: String?) {}

    /// Allows auto-probing drivers to tailor characteristic write preference (e.g. `FFE2` vs `FFE1`)
    /// based on the user's selected device name before GATT service discovery.
    func bleProfile(forDeviceNameHint nameHint: String) -> BMSBLEProfile {
        bleProfile
    }
}

/// Central extensible registry for all supported smart BMS & metering module drivers.
public enum BMSDriverRegistry {
    public static func makeDriver(for kind: BMSKind, lanbaoMatchCode: String = "") -> BMSDriver {
        switch kind {
        case .auto: return AutoDetectBMSDriver(lanbaoMatchCode: lanbaoMatchCode)
        case .jikong: return JikongBMSDriver()
        case .jbd: return JBDBMSDriver()
        case .ant: return ANTBMSDriver()
        case .daly: return DalyBMSDriver()
        case .tianpower: return TianPowerBMSDriver()
        case .yanyang: return YanyangBMSDriver()
        case .lanbao: return LanbaoBMSDriver(matchCode: lanbaoMatchCode)
        case .luxing: return LuxingBMSDriver()
        }
    }

    public static func profile(for kind: BMSKind) -> BMSBLEProfile {
        switch kind {
        case .auto: return AutoDetectBMSDriver.bleProfileStatic
        case .jikong: return JikongBMSDriver.bleProfileStatic
        case .jbd: return JBDBMSDriver.bleProfileStatic
        case .ant: return ANTBMSDriver.bleProfileStatic
        case .daly: return DalyBMSDriver.bleProfileStatic
        case .tianpower: return TianPowerBMSDriver.bleProfileStatic
        case .yanyang: return YanyangBMSDriver.bleProfileStatic
        case .lanbao: return LanbaoBMSDriver.bleProfileStatic
        case .luxing: return LuxingBMSDriver.bleProfileStatic
        }
    }

    /// Best-effort brand inference from BLE advertisement metadata (service UUIDs, manufacturer IDs, name).
    public static func inferKind(for device: BLEDiscoveredDevice) -> (kind: BMSKind, score: Int)? {
        var best: (BMSKind, Int)?
        for kind in BMSKind.concreteKinds {
            let score = makeDriver(for: kind).matchConfidence(for: device)
            if score > 0 {
                if let current = best {
                    if score > current.1 { best = (kind, score) }
                } else {
                    best = (kind, score)
                }
            }
        }
        return best
    }

    public static let allCandidateServiceUUIDs: [String] = {
        var result: [String] = []
        var seen = Set<String>()
        for kind in BMSKind.concreteKinds {
            for u in profile(for: kind).allCandidateServiceUUIDs {
                let norm = BMSChecksum.normalizeUUID(u)
                if seen.insert(norm).inserted {
                    result.append(norm)
                }
            }
        }
        return result
    }()
}

/// Protocol auto-prober for `BMSKind.auto`.
/// Orders candidate read-only drivers using active GATT service UUID and device name hints,
/// probes sequentially until a checksum-verified frame decodes, then locks onto that driver.
public final class AutoDetectBMSDriver: BMSDriver {
    public static let bleProfileStatic = BMSBLEProfile(
        preferredServiceUUIDs: ["FFE0", "FF00", "FFF0"],
        fallbackServiceUUIDs: [],
        preferredNotifyUUIDs: ["FFE1", "FF01", "FFF1"],
        preferredWriteUUIDs: ["FFE1", "FF02", "FFF2", "FFE2"],
        nameHintPrefixes: ["JK-", "JK_", "JKBMS", "JBD-", "ANT-BLE", "ANT_BLE", "ANTBMS", "ANT-", "ANT_", "蚂蚁", "DL-", "TP_", "YY-", "YY_", "YYBMS", "YANYANG", "彦阳", "NIU_", "BLUEBABE", "BLUE", "LB", "蓝宝", "EM2APP", "EM02"],
        manufacturerIDs: [0x0B65, 0x4B4A, 0x0102, 0x0104, 0x0107, 0x0302, 0x0303, 0x0402],
        skipMtuRequest: true,
        allowAnyNotifyCharacteristicFallback: true,
        additionalChannels: ANTBMSDriver.additionalChannels
    )

    private static let bleProfilePreferFFE2Write = BMSBLEProfile(
        preferredServiceUUIDs: ["FFE0", "FF00", "FFF0"],
        fallbackServiceUUIDs: [],
        preferredNotifyUUIDs: ["FFE1", "FF01", "FFF1"],
        preferredWriteUUIDs: ["FFE2", "FFE1", "FF02", "FFF2"],
        nameHintPrefixes: bleProfileStatic.nameHintPrefixes,
        manufacturerIDs: bleProfileStatic.manufacturerIDs,
        skipMtuRequest: true,
        allowAnyNotifyCharacteristicFallback: true,
        additionalChannels: ANTBMSDriver.additionalChannels
    )

    public var kind: BMSKind { .auto }
    public var bleProfile: BMSBLEProfile { Self.bleProfileStatic }

    private let lanbaoMatchCode: String
    private var candidates: [BMSDriver] = []
    private var lockedDriver: BMSDriver?
    private var probeIndex: Int = 0
    private var lastProbeSwitchUptime: TimeInterval = 0

    public init(lanbaoMatchCode: String = "") {
        self.lanbaoMatchCode = lanbaoMatchCode
        reset()
    }

    public func bleProfile(forDeviceNameHint nameHint: String) -> BMSBLEProfile {
        let rawName = nameHint.trimmingCharacters(in: .whitespacesAndNewlines)
        let upperName = rawName.uppercased()
        let looksYanyang = upperName.hasPrefix("YY-") || upperName.hasPrefix("YY_")
            || upperName.contains("YYBMS") || upperName.contains("YANYANG")
            || upperName.contains("YYBCU") || rawName.contains("彦阳")
            || upperName.hasPrefix("NIU_") || upperName.contains("HELTEC")
        if LuxingBMSDriver.looksLikeLuxingDeviceName(rawName)
            || LanbaoBMSDriver.looksLikeLanbaoDeviceName(rawName)
            || looksYanyang {
            return Self.bleProfilePreferFFE2Write
        }
        return Self.bleProfileStatic
    }

    public func reset() {
        lockedDriver = nil
        probeIndex = 0
        lastProbeSwitchUptime = 0
        candidates = [
            JikongBMSDriver(),
            JBDBMSDriver(),
            ANTBMSDriver(),
            DalyBMSDriver(),
            TianPowerBMSDriver(),
            YanyangBMSDriver(),
            LanbaoBMSDriver(matchCode: lanbaoMatchCode),
            LuxingBMSDriver(requireActiveProbeBeforeLock: true)
        ]
    }

    public func onConnected(deviceName: String, activeServiceUUID: String?) {
        lockedDriver = nil
        probeIndex = 0
        lastProbeSwitchUptime = 0

        let rawName = deviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        let upperName = rawName.uppercased()
        let normSvc = activeServiceUUID.map { BMSChecksum.normalizeUUID($0) } ?? ""
        let looksLuxing = LuxingBMSDriver.looksLikeLuxingDeviceName(rawName)
        let excludeLuxing = LuxingBMSDriver.isExcludedDeviceName(rawName)
        let looksLanbao = LanbaoBMSDriver.looksLikeLanbaoDeviceName(rawName)
        let looksYanyang = upperName.hasPrefix("YY-") || upperName.hasPrefix("YY_")
            || upperName.contains("YYBMS") || upperName.contains("YANYANG")
            || upperName.contains("YYBCU") || rawName.contains("彦阳")
            || upperName.hasPrefix("NIU_") || upperName.contains("HELTEC")

        let looksANT = ANTBMSDriver.looksLikeANTDeviceName(rawName)
        let baseOrderedKinds: [BMSKind]
        if ["FFE2", "FFE4"].contains(where: { BMSChecksum.uuidMatches(normSvc, expected: $0) }) {
            baseOrderedKinds = [.ant]
        } else if BMSChecksum.uuidMatches(normSvc, expected: "FFF3") {
            baseOrderedKinds = [.ant, .daly, .jbd, .yanyang]
        } else if BMSChecksum.uuidMatches(normSvc, expected: "FF00") {
            if looksYanyang {
                baseOrderedKinds = [.yanyang, .jbd, .tianpower]
            } else if upperName.hasPrefix("TP_") {
                baseOrderedKinds = [.tianpower, .jbd]
            } else {
                baseOrderedKinds = [.jbd, .tianpower]
            }
        } else if BMSChecksum.uuidMatches(normSvc, expected: "FFF0") {
            if looksANT {
                baseOrderedKinds = [.ant, .daly, .jbd, .yanyang, .lanbao, .jikong]
            } else if looksYanyang {
                baseOrderedKinds = [.yanyang, .daly, .jbd, .ant, .lanbao, .jikong]
            } else if looksLanbao {
                baseOrderedKinds = [.lanbao, .daly, .jbd, .yanyang, .ant, .jikong]
            } else {
                baseOrderedKinds = [.daly, .jbd, .yanyang, .ant, .lanbao, .jikong]
            }
        } else if BMSChecksum.uuidMatches(normSvc, expected: "FFE0") {
            if looksLuxing {
                baseOrderedKinds = [.luxing, .lanbao, .yanyang, .jikong, .ant, .daly]
            } else if looksLanbao {
                baseOrderedKinds = [.lanbao, .yanyang, .jikong, .ant, .daly, .luxing]
            } else if looksYanyang {
                baseOrderedKinds = [.yanyang, .jikong, .ant, .daly, .lanbao, .luxing]
            } else if looksANT {
                baseOrderedKinds = [.ant, .jikong, .daly, .yanyang, .lanbao, .luxing]
            } else if upperName.hasPrefix("DL-") {
                baseOrderedKinds = [.daly, .jikong, .ant, .yanyang, .lanbao, .luxing]
            } else {
                baseOrderedKinds = [.jikong, .ant, .daly, .yanyang, .lanbao, .luxing]
            }
        } else {
            if looksLuxing {
                baseOrderedKinds = [.luxing, .lanbao, .jikong, .jbd, .ant, .daly, .tianpower, .yanyang]
            } else if looksLanbao {
                baseOrderedKinds = [.lanbao, .jikong, .jbd, .ant, .daly, .tianpower, .yanyang, .luxing]
            } else if looksYanyang {
                baseOrderedKinds = [.yanyang, .jikong, .jbd, .ant, .daly, .tianpower, .lanbao, .luxing]
            } else if looksANT {
                baseOrderedKinds = [.ant, .jikong, .jbd, .daly, .tianpower, .yanyang, .lanbao, .luxing]
            } else if upperName.hasPrefix("JBD") || upperName.contains("XIAOXIANG") {
                baseOrderedKinds = [.jbd, .tianpower, .jikong, .ant, .daly, .yanyang, .lanbao, .luxing]
            } else if upperName.hasPrefix("DL-") {
                baseOrderedKinds = [.daly, .jikong, .jbd, .ant, .tianpower, .yanyang, .lanbao, .luxing]
            } else if upperName.hasPrefix("TP_") {
                baseOrderedKinds = [.tianpower, .jbd, .jikong, .ant, .daly, .yanyang, .lanbao, .luxing]
            } else {
                baseOrderedKinds = [.jikong, .jbd, .ant, .daly, .tianpower, .yanyang, .lanbao, .luxing]
            }
        }
        let orderedKinds = excludeLuxing ? baseOrderedKinds.filter { $0 != .luxing } : baseOrderedKinds

        candidates = orderedKinds.map { kind in
            let d: BMSDriver = (kind == .luxing)
                ? LuxingBMSDriver(requireActiveProbeBeforeLock: true)
                : BMSDriverRegistry.makeDriver(for: kind, lanbaoMatchCode: lanbaoMatchCode)
            d.onConnected(deviceName: deviceName, activeServiceUUID: activeServiceUUID)
            return d
        }
    }

    public func matchConfidence(for device: BLEDiscoveredDevice) -> Int {
        BMSDriverRegistry.inferKind(for: device)?.score ?? 0
    }

    public func initialHandshakeFrames() -> [Data] {
        if let locked = lockedDriver {
            return locked.initialHandshakeFrames()
        }
        guard !candidates.isEmpty else { return [] }
        let first = candidates[0]
        let hs = first.initialHandshakeFrames()
        if !hs.isEmpty { return hs }
        return first.nextPollFrames(
            uptime: 10.0,
            connectedAtUptime: 0,
            lastValidFrameUptime: nil,
            lastPollUptime: nil,
            pollIntervalSec: 1.5
        )
    }

    public func nextPollFrames(
        uptime: TimeInterval,
        connectedAtUptime: TimeInterval,
        lastValidFrameUptime: TimeInterval?,
        lastPollUptime: TimeInterval?,
        pollIntervalSec: TimeInterval
    ) -> [Data] {
        if let locked = lockedDriver {
            return locked.nextPollFrames(
                uptime: uptime,
                connectedAtUptime: connectedAtUptime,
                lastValidFrameUptime: lastValidFrameUptime,
                lastPollUptime: lastPollUptime,
                pollIntervalSec: pollIntervalSec
            )
        }
        guard !candidates.isEmpty else { return [] }

        // Advance candidate every 2.0s while probing if no valid frame has decoded yet.
        let probeReference = lastProbeSwitchUptime > 0 ? lastProbeSwitchUptime : connectedAtUptime
        if candidates.count > 1, (uptime - probeReference) >= 2.0 {
            if candidates[probeIndex].kind == .luxing {
                candidates[probeIndex].reset()
            }
            lastProbeSwitchUptime = uptime
            probeIndex = (probeIndex + 1) % candidates.count
            let active = candidates[probeIndex]
            let hs = active.initialHandshakeFrames()
            if !hs.isEmpty { return hs }
            return active.nextPollFrames(
                uptime: uptime,
                connectedAtUptime: connectedAtUptime,
                lastValidFrameUptime: nil,
                lastPollUptime: nil,
                pollIntervalSec: pollIntervalSec
            )
        }

        // Let the current candidate send its follow-up poll if needed (e.g. JK 0x97 -> 0x96).
        let active = candidates[probeIndex]
        return active.nextPollFrames(
            uptime: uptime,
            connectedAtUptime: connectedAtUptime,
            lastValidFrameUptime: lastValidFrameUptime,
            lastPollUptime: lastPollUptime,
            pollIntervalSec: min(pollIntervalSec, 1.0)
        )
    }

    public func ingestNotification(
        _ chunk: Data,
        into telemetry: inout BMSTelemetry,
        now: Date,
        uptime: TimeInterval
    ) -> BMSDecodeResult {
        if let locked = lockedDriver {
            return locked.ingestNotification(chunk, into: &telemetry, now: now, uptime: uptime)
        }
        guard !candidates.isEmpty else { return BMSDecodeResult() }

        // Feed current probe candidate first, then remaining candidates (each has its own buffer/CRC check)
        // so unsolicited frames or rapid replies lock immediately with zero false positives.
        let count = candidates.count
        for step in 0..<count {
            let idx = (probeIndex + step) % count
            let candidate = candidates[idx]
            var trialTelemetry = telemetry
            var res = candidate.ingestNotification(chunk, into: &trialTelemetry, now: now, uptime: uptime)
            if res.validFrames > 0 {
                telemetry = trialTelemetry
                lockedDriver = candidate
                probeIndex = idx
                res.detectedKind = candidate.kind
                if res.diagnosticMessage == nil {
                    res.diagnosticMessage = "自动识别 BMS / 计量模块协议成功：\(res.protocolLabel ?? candidate.kind.displayName)"
                }
                return res
            }
        }
        return BMSDecodeResult()
    }
}
