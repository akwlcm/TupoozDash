// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).
// Modified 2026-12-04 by chang797 for upstream review.

import Foundation

/// Supported external motor controller families (extensible registry).
/// Adding a new controller only requires registering a new
/// `ExternalControllerDriver` implementation in `ExternalControllerRegistry`.
public enum ExternalControllerKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case fardriver = "fardriver"
    case lingbo = "lingbo"
    case suniu = "suniu"
    case spd = "spd"
    case ausi = "ausi"
    case aptAuto = "apt_auto"
    case aptLegacy = "apt_legacy"
    case aptA8 = "apt_a8"
    case aptAusi = "apt_ausi"
    case yanxin = "yanxin"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .fardriver: return "远驱控制器"
        case .lingbo: return "凌博控制器"
        case .suniu: return "速牛控制器"
        case .spd: return "SPD 控制器"
        case .ausi: return "AUSI 控制器"
        case .aptAuto: return "APT 自动识别"
        case .aptLegacy: return "APT 旧版控制器"
        case .aptA8: return "APT 新版控制器"
        case .aptAusi: return "APT（AUSI 版）"
        case .yanxin: return "雁鑫控制器"
        }
    }

    public var shortBadge: String {
        switch self {
        case .fardriver: return "远驱蓝牙"
        case .lingbo: return "凌博蓝牙"
        case .suniu: return "速牛蓝牙"
        case .spd: return "SPD蓝牙"
        case .ausi: return "AUSI蓝牙"
        case .aptAuto: return "APT自动"
        case .aptLegacy: return "APT旧版"
        case .aptA8: return "APT新版"
        case .aptAusi: return "APT-AUSI"
        case .yanxin: return "雁鑫蓝牙"
        }
    }

    public var subtitle: String {
        switch self {
        case .fardriver: return "支持主流远驱型号实时车速、功率、电压与参数自动读取"
        case .lingbo: return "支持凌博主流型号实时车速、功率、电压与温度读取（支持可选配对密码）"
        case .suniu: return "支持速牛主流型号实时车速、功率、电压、温度与档位读取"
        case .spd: return "支持 SPD（好盈方案）实时车速、功率、电压、温度、档位与型号读取"
        case .ausi: return "支持 AUSI（玉铖科技）实时车速、功率、电压与温度读取"
        case .aptAuto: return "连接后依次尝试新版 A8、旧版和 AUSI 实时协议，收到车速后持续使用当前协议"
        case .aptLegacy: return "支持 APT / 安沛旧版（自动兼容 V6.0 以下与 V6.0 以上）实时车速、功率与温度读取"
        case .aptA8: return "支持 APT / 安沛新版实时车速、功率、电压与温度读取"
        case .aptAusi: return "支持 APT（AUSI 定制版）实时车速、功率、电压与温度读取"
        case .yanxin: return "支持雁鑫（VIT）实时车速、功率、电压、温度、刹车与参数自动读取（支持可选 4 位密码）"
        }
    }

    public var supportsAutoReadParams: Bool {
        switch self {
        case .fardriver, .yanxin: return true
        case .lingbo, .suniu, .spd, .ausi, .aptAuto, .aptLegacy, .aptA8, .aptAusi: return false
        }
    }

    /// True when the controller reports electrical/normalized RPM requiring pole-pair conversion.
    /// LingBo, Suniu, SPD, AUSI, APT, and Yanxin directly emit mechanical RPM.
    public var usesPolePairsForSpeed: Bool {
        switch self {
        case .fardriver: return true
        case .lingbo, .suniu, .spd, .ausi, .aptAuto, .aptLegacy, .aptA8, .aptAusi, .yanxin: return false
        }
    }

    public var isAPTVariant: Bool {
        switch self {
        case .aptAuto, .aptLegacy, .aptA8, .aptAusi: return true
        case .fardriver, .lingbo, .suniu, .spd, .ausi, .yanxin: return false
        }
    }
}

/// Common wheel/tire circumference presets for quick setup (in meters).
public enum ExternalControllerWheelPreset: String, CaseIterable, Codable, Sendable, Identifiable {
    case inch10 = "10"
    case inch12 = "12"
    case inch14 = "14"
    case inch16 = "16"
    case inch17 = "17"

    public var id: String { rawValue }

    public var displayName: String {
        "\(rawValue) 寸"
    }

    public var circumferenceMeters: Double {
        switch self {
        case .inch10: return 1.31
        case .inch12: return 1.42
        case .inch14: return 1.57
        case .inch16: return 1.73
        case .inch17: return 1.82
        }
    }

    public static func matching(circumferenceMeters: Double) -> ExternalControllerWheelPreset? {
        allCases.first { abs($0.circumferenceMeters - circumferenceMeters) < 0.015 }
    }
}

/// Connection lifecycle state for an independent external motor controller BLE link.
public enum ExternalControllerConnectionState: Equatable, Sendable {
    case disconnected
    case scanning
    case connecting
    case connected(deviceName: String)
    case reconnecting(attempt: Int, reason: String)
    case error(message: String)

    public var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }

    public var isActive: Bool {
        switch self {
        case .scanning, .connecting, .connected, .reconnecting:
            return true
        case .disconnected, .error:
            return false
        }
    }

    /// Plain user-facing connection status (no internal protocol/UUID jargon).
    public var statusText: String {
        switch self {
        case .disconnected: return "未连接"
        case .scanning: return "正在搜索附近控制器…"
        case .connecting: return "正在连接控制器…"
        case .connected(let name): return name.isEmpty ? "已连接" : "已连接（\(name)）"
        case .reconnecting(let attempt, let reason): return "重连中（第 \(attempt) 次：\(reason)）"
        case .error(let message): return message
        }
    }
}

/// Read-only parameters automatically extracted from the controller's live broadcast frames.
public struct ExternalControllerAutoParams: Codable, Sendable, Equatable {
    public var controllerModel: String?
    public var motorPolePairs: Int?
    public var wheelCircumferenceMeters: Double?
    public var tireSpecText: String?
    public var gearRatio: Double?
    public var ratedVoltageVolts: Double?
    public var maxLineCurrentAmps: Double?
    public var ratedBatteryCapacityAh: Double?
    public var firmwareVersion: String?

    public init(
        controllerModel: String? = nil,
        motorPolePairs: Int? = nil,
        wheelCircumferenceMeters: Double? = nil,
        tireSpecText: String? = nil,
        gearRatio: Double? = nil,
        ratedVoltageVolts: Double? = nil,
        maxLineCurrentAmps: Double? = nil,
        ratedBatteryCapacityAh: Double? = nil,
        firmwareVersion: String? = nil
    ) {
        self.controllerModel = controllerModel
        self.motorPolePairs = motorPolePairs
        self.wheelCircumferenceMeters = wheelCircumferenceMeters
        self.tireSpecText = tireSpecText
        self.gearRatio = gearRatio
        self.ratedVoltageVolts = ratedVoltageVolts
        self.maxLineCurrentAmps = maxLineCurrentAmps
        self.ratedBatteryCapacityAh = ratedBatteryCapacityAh
        self.firmwareVersion = firmwareVersion
    }

    public var hasAnyValue: Bool {
        controllerModel != nil
            || motorPolePairs != nil
            || wheelCircumferenceMeters != nil
            || gearRatio != nil
            || ratedVoltageVolts != nil
            || maxLineCurrentAmps != nil
            || ratedBatteryCapacityAh != nil
    }

    public func merged(with newer: ExternalControllerAutoParams) -> ExternalControllerAutoParams {
        ExternalControllerAutoParams(
            controllerModel: newer.controllerModel ?? controllerModel,
            motorPolePairs: newer.motorPolePairs ?? motorPolePairs,
            wheelCircumferenceMeters: newer.wheelCircumferenceMeters ?? wheelCircumferenceMeters,
            tireSpecText: newer.tireSpecText ?? tireSpecText,
            gearRatio: newer.gearRatio ?? gearRatio,
            ratedVoltageVolts: newer.ratedVoltageVolts ?? ratedVoltageVolts,
            maxLineCurrentAmps: newer.maxLineCurrentAmps ?? maxLineCurrentAmps,
            ratedBatteryCapacityAh: newer.ratedBatteryCapacityAh ?? ratedBatteryCapacityAh,
            firmwareVersion: newer.firmwareVersion ?? firmwareVersion
        )
    }

    /// Plain user-facing summary of auto-read controller parameters.
    public var userSummaryText: String {
        var parts: [String] = []
        if let model = controllerModel, !model.isEmpty {
            parts.append(model)
        }
        if let poles = motorPolePairs {
            parts.append("\(poles) 极对")
        }
        if let circ = wheelCircumferenceMeters {
            if let spec = tireSpecText, !spec.isEmpty {
                parts.append(String(format: "轮胎 %@ (%.2f m)", spec, circ))
            } else {
                parts.append(String(format: "轮周长 %.2f m", circ))
            }
        }
        if let ratio = gearRatio, abs(ratio - 1.0) >= 0.05 {
            parts.append(String(format: "传动比 %.2f", ratio))
        }
        if let v = ratedVoltageVolts {
            parts.append(String(format: "%.0fV", v))
        }
        return parts.joined(separator: " · ")
    }
}

/// Persisted user configuration for the independent external controller BLE link.
public struct ExternalControllerConfig: Codable, Sendable, Equatable {
    public var enabled: Bool
    public var kind: ExternalControllerKind
    public var deviceNameHint: String
    public var preferredDeviceID: String?
    public var useControllerSpeed: Bool
    public var imuLeadCompensationEnabled: Bool
    public var autoConnectOnStream: Bool
    public var autoSyncParamsOnConnect: Bool
    public var manualOverridePolePairs: Bool
    public var manualOverrideWheelCircumference: Bool
    public var manualOverrideGearRatio: Bool
    public var wheelCircumferenceMeters: Double
    public var motorPolePairs: Int
    public var gearRatio: Double
    public var speedCalibrationFactor: Double
    public var lastAutoSyncedSummary: String?
    /// Optional 6-digit numeric bonding password for LingBo controllers (`AT+BOND=xxxxxx\r\n` on FFC0).
    public var lingboBondPassword: String
    /// Optional 4-character printable ASCII handshake password for Yanxin (VIT) controllers.
    public var yanxinPassword: String

    public static let `default` = ExternalControllerConfig()

    public init(
        enabled: Bool = false,
        kind: ExternalControllerKind = .fardriver,
        deviceNameHint: String = "",
        preferredDeviceID: String? = nil,
        useControllerSpeed: Bool = true,
        imuLeadCompensationEnabled: Bool = false,
        autoConnectOnStream: Bool = true,
        autoSyncParamsOnConnect: Bool = true,
        manualOverridePolePairs: Bool = false,
        manualOverrideWheelCircumference: Bool = false,
        manualOverrideGearRatio: Bool = false,
        wheelCircumferenceMeters: Double = 1.42,
        motorPolePairs: Int = 20,
        gearRatio: Double = 1.0,
        speedCalibrationFactor: Double = 1.0,
        lastAutoSyncedSummary: String? = nil,
        lingboBondPassword: String = "",
        yanxinPassword: String = ""
    ) {
        self.enabled = enabled
        self.kind = kind
        self.deviceNameHint = deviceNameHint.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedID = preferredDeviceID?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.preferredDeviceID = (cleanedID?.isEmpty == false) ? cleanedID : nil
        self.useControllerSpeed = useControllerSpeed
        self.imuLeadCompensationEnabled = imuLeadCompensationEnabled
        self.autoConnectOnStream = autoConnectOnStream
        self.autoSyncParamsOnConnect = autoSyncParamsOnConnect
        self.manualOverridePolePairs = manualOverridePolePairs
        self.manualOverrideWheelCircumference = manualOverrideWheelCircumference
        self.manualOverrideGearRatio = manualOverrideGearRatio
        self.wheelCircumferenceMeters = min(max(wheelCircumferenceMeters, 0.50), 3.00)
        self.motorPolePairs = min(max(motorPolePairs, 1), 64)
        self.gearRatio = min(max(gearRatio, 0.2), 20.0)
        self.speedCalibrationFactor = min(max(speedCalibrationFactor, 0.70), 1.30)
        let cleanedSummary = lastAutoSyncedSummary?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.lastAutoSyncedSummary = (cleanedSummary?.isEmpty == false) ? cleanedSummary : nil
        let trimmedPin = lingboBondPassword.trimmingCharacters(in: .whitespacesAndNewlines)
        let isExactSixDigits = trimmedPin.count == 6 && trimmedPin.allSatisfy { $0 >= "0" && $0 <= "9" }
        self.lingboBondPassword = isExactSixDigits ? trimmedPin : ""
        self.yanxinPassword = YanxinBLEConstants.sanitizePassword(yanxinPassword)
    }

    private enum CodingKeys: String, CodingKey {
        case enabled, kind, deviceNameHint, preferredDeviceID, useControllerSpeed,
             imuLeadCompensationEnabled, autoConnectOnStream, autoSyncParamsOnConnect,
             manualOverridePolePairs, manualOverrideWheelCircumference, manualOverrideGearRatio,
             wheelCircumferenceMeters, motorPolePairs, gearRatio, speedCalibrationFactor,
             lastAutoSyncedSummary, lingboBondPassword, yanxinPassword
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            enabled: try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false,
            kind: try c.decodeIfPresent(ExternalControllerKind.self, forKey: .kind) ?? .fardriver,
            deviceNameHint: try c.decodeIfPresent(String.self, forKey: .deviceNameHint) ?? "",
            preferredDeviceID: try c.decodeIfPresent(String.self, forKey: .preferredDeviceID),
            useControllerSpeed: try c.decodeIfPresent(Bool.self, forKey: .useControllerSpeed) ?? true,
            imuLeadCompensationEnabled: try c.decodeIfPresent(Bool.self, forKey: .imuLeadCompensationEnabled) ?? false,
            autoConnectOnStream: try c.decodeIfPresent(Bool.self, forKey: .autoConnectOnStream) ?? true,
            autoSyncParamsOnConnect: try c.decodeIfPresent(Bool.self, forKey: .autoSyncParamsOnConnect) ?? true,
            manualOverridePolePairs: try c.decodeIfPresent(Bool.self, forKey: .manualOverridePolePairs) ?? false,
            manualOverrideWheelCircumference: try c.decodeIfPresent(Bool.self, forKey: .manualOverrideWheelCircumference) ?? false,
            manualOverrideGearRatio: try c.decodeIfPresent(Bool.self, forKey: .manualOverrideGearRatio) ?? false,
            wheelCircumferenceMeters: try c.decodeIfPresent(Double.self, forKey: .wheelCircumferenceMeters) ?? 1.42,
            motorPolePairs: try c.decodeIfPresent(Int.self, forKey: .motorPolePairs) ?? 20,
            gearRatio: try c.decodeIfPresent(Double.self, forKey: .gearRatio) ?? 1.0,
            speedCalibrationFactor: try c.decodeIfPresent(Double.self, forKey: .speedCalibrationFactor) ?? 1.0,
            lastAutoSyncedSummary: try c.decodeIfPresent(String.self, forKey: .lastAutoSyncedSummary),
            lingboBondPassword: try c.decodeIfPresent(String.self, forKey: .lingboBondPassword) ?? "",
            yanxinPassword: try c.decodeIfPresent(String.self, forKey: .yanxinPassword) ?? ""
        )
    }

    public var isDeviceConfigured: Bool {
        !deviceNameHint.isEmpty || preferredDeviceID != nil
    }

    public func normalized() -> ExternalControllerConfig {
        ExternalControllerConfig(
            enabled: enabled,
            kind: kind,
            deviceNameHint: deviceNameHint,
            preferredDeviceID: preferredDeviceID,
            useControllerSpeed: useControllerSpeed,
            imuLeadCompensationEnabled: imuLeadCompensationEnabled,
            autoConnectOnStream: autoConnectOnStream,
            autoSyncParamsOnConnect: autoSyncParamsOnConnect,
            manualOverridePolePairs: manualOverridePolePairs,
            manualOverrideWheelCircumference: manualOverrideWheelCircumference,
            manualOverrideGearRatio: manualOverrideGearRatio,
            wheelCircumferenceMeters: wheelCircumferenceMeters,
            motorPolePairs: motorPolePairs,
            gearRatio: gearRatio,
            speedCalibrationFactor: speedCalibrationFactor,
            lastAutoSyncedSummary: lastAutoSyncedSummary,
            lingboBondPassword: lingboBondPassword,
            yanxinPassword: yanxinPassword
        )
    }

    /// Applies auto-read controller parameters into this config while respecting manual user overrides
    /// unless `forceOverwriteManual == true` (triggered by user tapping "重新读取控制器参数").
    public func applyingAutoParams(
        _ params: ExternalControllerAutoParams,
        forceOverwriteManual: Bool = false
    ) -> (updated: ExternalControllerConfig, changedFields: [String]) {
        guard forceOverwriteManual || autoSyncParamsOnConnect else {
            return (self, [])
        }
        var next = self
        var changed: [String] = []

        if let poles = params.motorPolePairs, poles >= 2, poles <= 64 {
            if forceOverwriteManual || !next.manualOverridePolePairs {
                if next.motorPolePairs != poles {
                    next.motorPolePairs = poles
                    changed.append("极对数=\(poles)")
                }
                if forceOverwriteManual {
                    next.manualOverridePolePairs = false
                }
            }
        }

        if let circ = params.wheelCircumferenceMeters, circ >= 0.60, circ <= 2.60 {
            if forceOverwriteManual || !next.manualOverrideWheelCircumference {
                let rounded = (circ * 100.0).rounded() / 100.0
                if abs(next.wheelCircumferenceMeters - rounded) >= 0.005 {
                    next.wheelCircumferenceMeters = rounded
                    changed.append(String(format: "轮周长=%.2fm", rounded))
                }
                if forceOverwriteManual {
                    next.manualOverrideWheelCircumference = false
                }
            }
        }

        if let ratio = params.gearRatio, ratio >= 0.5, ratio <= 15.0 {
            if forceOverwriteManual || !next.manualOverrideGearRatio {
                let rounded = (ratio * 100.0).rounded() / 100.0
                if abs(next.gearRatio - rounded) >= 0.01 {
                    next.gearRatio = rounded
                    changed.append(String(format: "传动比=%.2f", rounded))
                }
                if forceOverwriteManual {
                    next.manualOverrideGearRatio = false
                }
            }
        }

        let summary = params.userSummaryText
        if !summary.isEmpty && next.lastAutoSyncedSummary != summary {
            next.lastAutoSyncedSummary = summary
        }

        return (next.normalized(), changed)
    }
}

/// Unified normalized live telemetry emitted by any external motor controller driver.
public struct ExternalControllerTelemetry: Sendable, Equatable {
    public static let speedFreshnessInterval: TimeInterval = 6

    public var speedKmh: Double?
    public var motorRpm: Double?
    public var rawRpm: Int?
    public var powerWatts: Double?
    public var peakPowerWatts: Double = 0
    public var peakRegenWatts: Double = 0
    public var packVoltageVolts: Double?
    public var lineCurrentAmps: Double?
    public var phaseACurrentAmps: Double?
    public var phaseCCurrentAmps: Double?
    public var batteryPercent: Int?
    public var controllerTempC: Int?
    public var motorTempC: Int?
    public var gear: Int?
    public var brakeActive: Bool?
    public var faultFlags: UInt16?

    public var tripDistanceKm: Double = 0
    public var tripMaxSpeedKmh: Double = 0
    public var tripAvgSpeedKmh: Double = 0
    public var tripDurationSec: TimeInterval = 0

    public var lastSpeedUpdatedAt: Date?
    public var lastSpeedUpdatedUptime: TimeInterval?
    public var lastUpdatedAt: Date?
    public var detectedProtocolLabel: String?
    public var autoParams = ExternalControllerAutoParams()

    public init() {}

    public func speedAge(at uptime: TimeInterval, now: Date = Date()) -> TimeInterval? {
        if let lastSpeedUpdatedUptime { return max(0, uptime - lastSpeedUpdatedUptime) }
        return lastSpeedUpdatedAt.map { max(0, now.timeIntervalSince($0)) }
    }

    public func freshSpeedKmh(at uptime: TimeInterval, now: Date = Date()) -> Double? {
        guard let age = speedAge(at: uptime, now: now), age < Self.speedFreshnessInterval else { return nil }
        return speedKmh
    }

    /// Clears instantaneous live fields on disconnect while preserving trip peaks/distance until reset.
    public mutating func clearLiveReadings() {
        speedKmh = nil
        motorRpm = nil
        rawRpm = nil
        powerWatts = nil
        packVoltageVolts = nil
        lineCurrentAmps = nil
        phaseACurrentAmps = nil
        phaseCCurrentAmps = nil
        batteryPercent = nil
        controllerTempC = nil
        motorTempC = nil
        gear = nil
        brakeActive = nil
        faultFlags = nil
        lastSpeedUpdatedAt = nil
        lastSpeedUpdatedUptime = nil
    }

    public mutating func resetTripAndPeaks() {
        peakPowerWatts = 0
        peakRegenWatts = 0
        tripDistanceKm = 0
        tripMaxSpeedKmh = 0
        tripAvgSpeedKmh = 0
        tripDurationSec = 0
    }
}

/// Declarative GATT discovery profile provided by each `ExternalControllerDriver`.
public struct ControllerBLEProfile: Sendable, Equatable {
    public let preferredServiceUUIDs: [String]
    public let fallbackServiceUUIDs: [String]
    public let preferredNotifyUUIDs: [String]
    public let preferredWriteUUIDs: [String]
    public let nameHintPrefixes: [String]
    public let skipMtuRequest: Bool
    public let usesRandomAddressPerBoot: Bool
    public let allowAnyNotifyCharacteristicFallback: Bool
    /// Optional auxiliary service UUIDs (e.g. LingBo `FFC0`) used to send a one-shot bonding command
    /// before subscribing to notifications on the primary data service.
    public let auxiliaryWriteServiceUUIDs: [String]
    public let preSubscribeAuxiliaryPayload: Data?
    public let preSubscribeDelayMs: Int

    public init(
        preferredServiceUUIDs: [String],
        fallbackServiceUUIDs: [String] = [],
        preferredNotifyUUIDs: [String],
        preferredWriteUUIDs: [String] = [],
        nameHintPrefixes: [String] = [],
        skipMtuRequest: Bool = true,
        usesRandomAddressPerBoot: Bool = true,
        allowAnyNotifyCharacteristicFallback: Bool = true,
        auxiliaryWriteServiceUUIDs: [String] = [],
        preSubscribeAuxiliaryPayload: Data? = nil,
        preSubscribeDelayMs: Int = 120
    ) {
        self.preferredServiceUUIDs = preferredServiceUUIDs
        self.fallbackServiceUUIDs = fallbackServiceUUIDs
        self.preferredNotifyUUIDs = preferredNotifyUUIDs
        self.preferredWriteUUIDs = preferredWriteUUIDs
        self.nameHintPrefixes = nameHintPrefixes
        self.skipMtuRequest = skipMtuRequest
        self.usesRandomAddressPerBoot = usesRandomAddressPerBoot
        self.allowAnyNotifyCharacteristicFallback = allowAnyNotifyCharacteristicFallback
        self.auxiliaryWriteServiceUUIDs = auxiliaryWriteServiceUUIDs
        self.preSubscribeAuxiliaryPayload = preSubscribeAuxiliaryPayload
        self.preSubscribeDelayMs = max(0, preSubscribeDelayMs)
    }

    public var allCandidateServiceUUIDs: [String] {
        preferredServiceUUIDs + fallbackServiceUUIDs
    }
}

/// Independent BLE transport channel dedicated to the external motor controller so it can
/// stay connected simultaneously alongside Ninebot's primary NUS BLE channel and Xiaoha scanner.
public protocol ControllerBLETransport: AnyObject {
    var adapterState: BLEAdapterState { get }
    var onDiscoveredDevice: ((BLEDiscoveredDevice) -> Void)? { get set }
    /// All link-scoped callbacks carry the `attemptToken` passed into `connect(...)` so stale
    /// events from a replaced connection attempt can never bleed into the active session.
    var onConnected: ((UInt64, String, String) -> Void)? { get set } // (attemptToken, deviceName, deviceID)
    var onDisconnected: ((UInt64, String?) -> Void)? { get set }     // (attemptToken, reason)
    var onNotification: ((UInt64, Data) -> Void)? { get set }        // (attemptToken, payload)
    var onLog: ((String) -> Void)? { get set }

    func startScan()
    func stopScan()
    func connect(deviceID: String?, nameHint: String, profile: ControllerBLEProfile, attemptToken: UInt64)
    func disconnect()
    func writeWithoutResponse(_ data: Data)
    func write(_ data: Data, preferWithResponse: Bool)
}

public extension ControllerBLETransport {
    func connect(deviceID: String?, nameHint: String, profile: ControllerBLEProfile) {
        connect(deviceID: deviceID, nameHint: nameHint, profile: profile, attemptToken: 0)
    }

    func write(_ data: Data, preferWithResponse: Bool) {
        writeWithoutResponse(data)
    }
}

/// Deterministic offline mock transport for unit-testing any `ExternalControllerDriver` & client.
public final class MockControllerBLETransport: ControllerBLETransport {
    public var adapterState: BLEAdapterState = .poweredOn
    public var onDiscoveredDevice: ((BLEDiscoveredDevice) -> Void)?
    public var onConnected: ((UInt64, String, String) -> Void)?
    public var onDisconnected: ((UInt64, String?) -> Void)?
    public var onNotification: ((UInt64, Data) -> Void)?
    public var onLog: ((String) -> Void)?

    private let lock = NSLock()
    private var _writtenFrames: [Data] = []
    private var _writtenPreferWithResponseModes: [Bool] = []
    private var _activeAttemptToken: UInt64 = 0
    public var writtenFrames: [Data] { lock.withLock { _writtenFrames } }
    public var writtenPreferWithResponseModes: [Bool] { lock.withLock { _writtenPreferWithResponseModes } }
    public var lastAttemptToken: UInt64 { lock.withLock { _activeAttemptToken } }
    public private(set) var connectCount: Int = 0
    public private(set) var disconnectCount: Int = 0
    public private(set) var isConnected: Bool = false
    public private(set) var lastConnectedProfile: ControllerBLEProfile?
    public private(set) var lastConnectedDeviceID: String?
    public private(set) var lastConnectedNameHint: String?
    public var simulatedDeviceName: String = "YuanQuFOC680"
    public var simulatedDeviceID: String = "MOCK-FD-680"
    public var onWriteHook: ((Data) -> Void)?
    public var onWriteWithModeHook: ((Data, Bool) -> Void)?

    public init() {}

    public func startScan() {}
    public func stopScan() {}

    public func connect(deviceID: String?, nameHint: String, profile: ControllerBLEProfile, attemptToken: UInt64) {
        let (devName, devID): (String, String) = lock.withLock {
            connectCount += 1
            isConnected = true
            _activeAttemptToken = attemptToken
            lastConnectedProfile = profile
            lastConnectedDeviceID = deviceID
            lastConnectedNameHint = nameHint
            return (nameHint.isEmpty ? simulatedDeviceName : nameHint, deviceID ?? simulatedDeviceID)
        }
        onConnected?(attemptToken, devName, devID)
    }

    public func disconnect() {
        let (wasConnected, token): (Bool, UInt64) = lock.withLock {
            let prev = isConnected
            isConnected = false
            disconnectCount += 1
            return (prev, _activeAttemptToken)
        }
        if wasConnected {
            onDisconnected?(token, "主动断开")
        }
    }

    public func writeWithoutResponse(_ data: Data) {
        write(data, preferWithResponse: false)
    }

    public func write(_ data: Data, preferWithResponse: Bool) {
        lock.withLock {
            _writtenFrames.append(data)
            _writtenPreferWithResponseModes.append(preferWithResponse)
        }
        onWriteHook?(data)
        onWriteWithModeHook?(data, preferWithResponse)
    }

    public func simulateNotification(_ chunk: Data) {
        let token = lock.withLock { _activeAttemptToken }
        onNotification?(token, chunk)
    }

    public func simulateUnexpectedDisconnect(reason: String = "模拟控制器断链") {
        let token = lock.withLock { () -> UInt64 in
            isConnected = false
            return _activeAttemptToken
        }
        onDisconnected?(token, reason)
    }

    public func simulateStaleConnected(attemptToken: UInt64, deviceName: String, deviceID: String) {
        onConnected?(attemptToken, deviceName, deviceID)
    }

    public func clearRecordedWrites() {
        lock.withLock {
            _writtenFrames.removeAll()
            _writtenPreferWithResponseModes.removeAll()
        }
    }
}
