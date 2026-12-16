// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Active resolved source supplying the dashboard's vehicle battery readout.
public enum BatterySourceKind: String, Codable, Sendable, Equatable {
    case none = "none"
    case demo = "demo"
    case vehicleBLE = "vehicle_ble"
    case smartBMS = "smart_bms"
    case xiaohaBLE = "xiaoha_ble"
    case voltageEstimated = "voltage_estimated"

    public var shortTag: String {
        switch self {
        case .none: return "电量"
        case .demo: return "电量"
        case .vehicleBLE: return "电量"
        case .smartBMS: return "BMS"
        case .xiaohaBLE: return "小哈"
        case .voltageEstimated: return "估算"
        }
    }
}

/// Nominal voltage platform selection for voltage-based SOC simulation.
public enum BatteryVoltagePlatform: String, CaseIterable, Codable, Sendable, Identifiable {
    case auto48Or72 = "auto_48_72"
    case v48 = "48v"
    case v60 = "60v"
    case v72 = "72v"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .auto48Or72: return "自动判断 (48V / 60V / 72V)"
        case .v48: return "48V"
        case .v60: return "60V"
        case .v72: return "72V"
        }
    }

    public var fixedNominalVoltage: Int? {
        switch self {
        case .auto48Or72: return nil
        case .v48: return 48
        case .v60: return 60
        case .v72: return 72
        }
    }
}

/// Battery chemistry curve used when simulating SOC from live voltage + Ah capacity.
public enum BatteryChemistry: String, CaseIterable, Codable, Sendable, Identifiable {
    case ternaryLithium = "ncm"
    case lfp = "lfp"
    case leadAcid = "lead_acid"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .ternaryLithium: return "三元锂 (NCM)"
        case .lfp: return "磷酸铁锂 (LFP)"
        case .leadAcid: return "铅酸电池"
        }
    }
}

/// Persisted user settings for abstracted battery telemetry.
public struct BatterySettingsConfig: Codable, Sendable, Equatable {
    public var xiaohaEnabled: Bool
    public var xiaohaBoundPrefix: String?
    public var xiaohaBoundDeviceID: String?
    public var xiaohaScanIntervalSec: Double
    public var voltagePlatform: BatteryVoltagePlatform
    public var batteryChemistry: BatteryChemistry
    public var batteryCapacityAh: Double
    public var forceVoltageSimulation: Bool
    public var preferIntegratedSOC: Bool

    public init(
        xiaohaEnabled: Bool = false,
        xiaohaBoundPrefix: String? = nil,
        xiaohaBoundDeviceID: String? = nil,
        xiaohaScanIntervalSec: Double = 20.0,
        voltagePlatform: BatteryVoltagePlatform = .auto48Or72,
        batteryChemistry: BatteryChemistry = .ternaryLithium,
        batteryCapacityAh: Double = 32.0,
        forceVoltageSimulation: Bool = false,
        preferIntegratedSOC: Bool = false
    ) {
        self.xiaohaEnabled = xiaohaEnabled
        self.xiaohaBoundPrefix = xiaohaBoundPrefix?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased().nilIfEmpty
        self.xiaohaBoundDeviceID = xiaohaBoundDeviceID?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.xiaohaScanIntervalSec = min(max(xiaohaScanIntervalSec, 15.0), 60.0)
        self.voltagePlatform = voltagePlatform
        self.batteryChemistry = batteryChemistry
        self.batteryCapacityAh = min(max(batteryCapacityAh, 5.0), 300.0)
        self.forceVoltageSimulation = forceVoltageSimulation
        self.preferIntegratedSOC = preferIntegratedSOC
    }

    private enum CodingKeys: String, CodingKey {
        case xiaohaEnabled, xiaohaBoundPrefix, xiaohaBoundDeviceID, xiaohaScanIntervalSec,
             voltagePlatform, batteryChemistry, batteryCapacityAh,
             forceVoltageSimulation, preferIntegratedSOC
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            xiaohaEnabled: try c.decodeIfPresent(Bool.self, forKey: .xiaohaEnabled) ?? false,
            xiaohaBoundPrefix: try c.decodeIfPresent(String.self, forKey: .xiaohaBoundPrefix),
            xiaohaBoundDeviceID: try c.decodeIfPresent(String.self, forKey: .xiaohaBoundDeviceID),
            xiaohaScanIntervalSec: try c.decodeIfPresent(Double.self, forKey: .xiaohaScanIntervalSec) ?? 20.0,
            voltagePlatform: try c.decodeIfPresent(BatteryVoltagePlatform.self, forKey: .voltagePlatform) ?? .auto48Or72,
            batteryChemistry: try c.decodeIfPresent(BatteryChemistry.self, forKey: .batteryChemistry) ?? .ternaryLithium,
            batteryCapacityAh: try c.decodeIfPresent(Double.self, forKey: .batteryCapacityAh) ?? 32.0,
            forceVoltageSimulation: try c.decodeIfPresent(Bool.self, forKey: .forceVoltageSimulation) ?? false,
            preferIntegratedSOC: try c.decodeIfPresent(Bool.self, forKey: .preferIntegratedSOC) ?? false
        )
    }

    public static let `default` = BatterySettingsConfig()
}

/// Parsed Xiaoha lithium battery BLE broadcast sample (e.g. `HBB1000000001SOC046`).
public struct XiaohaBatteryReading: Sendable, Equatable {
    public let percent: Int
    public let devicePrefix: String
    public let rawName: String
    public let deviceID: String
    public let rssi: Int
    public let advertisedServiceUUIDs: [String]
    public let observedAt: Date
    public let observedUptime: TimeInterval

    public init(
        percent: Int,
        devicePrefix: String,
        rawName: String,
        deviceID: String,
        rssi: Int,
        advertisedServiceUUIDs: [String] = [],
        observedAt: Date = Date(),
        observedUptime: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) {
        self.percent = min(max(percent, 0), 100)
        self.devicePrefix = devicePrefix
        self.rawName = rawName
        self.deviceID = deviceID
        self.rssi = rssi
        self.advertisedServiceUUIDs = advertisedServiceUUIDs
        self.observedAt = observedAt
        self.observedUptime = observedUptime
    }
}

/// Unified battery telemetry output consumed by `TelemetrySnapshot`, UI status cards, and HTTP preview.
public struct ResolvedBatteryState: Sendable, Equatable {
    public var percent: Int?
    public var voltageVolts: Double?
    public var sourceKind: BatterySourceKind
    public var nominalVoltage: Int?
    public var isEstimated: Bool
    public var alwaysShowVoltage: Bool
    public var xiaohaDeviceName: String?
    public var xiaohaAgeSec: TimeInterval?
    public var bmsDeviceName: String?
    public var bmsProtocolLabel: String?
    public var bmsCurrentAmps: Double?
    public var bmsDeltaCellMv: Int?

    public init(
        percent: Int? = nil,
        voltageVolts: Double? = nil,
        sourceKind: BatterySourceKind = .none,
        nominalVoltage: Int? = nil,
        isEstimated: Bool = false,
        alwaysShowVoltage: Bool = false,
        xiaohaDeviceName: String? = nil,
        xiaohaAgeSec: TimeInterval? = nil,
        bmsDeviceName: String? = nil,
        bmsProtocolLabel: String? = nil,
        bmsCurrentAmps: Double? = nil,
        bmsDeltaCellMv: Int? = nil
    ) {
        self.percent = percent.map { min(max($0, 0), 100) }
        self.voltageVolts = voltageVolts
        self.sourceKind = sourceKind
        self.nominalVoltage = nominalVoltage
        self.isEstimated = isEstimated
        self.alwaysShowVoltage = alwaysShowVoltage
        self.xiaohaDeviceName = xiaohaDeviceName
        self.xiaohaAgeSec = xiaohaAgeSec
        self.bmsDeviceName = bmsDeviceName
        self.bmsProtocolLabel = bmsProtocolLabel
        self.bmsCurrentAmps = bmsCurrentAmps
        self.bmsDeltaCellMv = bmsDeltaCellMv
    }

    public var hasAnyData: Bool {
        percent != nil || voltageVolts != nil
    }

    /// Concise human-readable status summary for mobile app UI and diagnostic logs.
    public var summaryText: String {
        let pctPart: String? = percent.map { isEstimated ? "~\($0)%" : "\($0)%" }
        let voltPart: String? = voltageVolts.map { String(format: "%.1fV", $0) }
        switch sourceKind {
        case .none:
            return "无电量（未连接蓝牙）"
        case .demo:
            if let v = voltPart, let p = pctPart { return "模拟 \(p) (\(v))" }
            return "模拟 \(pctPart ?? "--")"
        case .smartBMS:
            let prefix = isEstimated ? "BMS 估算" : "BMS"
            if let v = voltPart, let p = pctPart { return "\(prefix) \(p) | 电压 \(v)" }
            if let p = pctPart { return "\(prefix) \(p)" }
            return voltPart.map { "BMS 电压 \($0)" } ?? "BMS --"
        case .xiaohaBLE:
            if let v = voltPart, let p = pctPart { return "小哈 \(p) | 电压 \(v)" }
            return "小哈 \(pctPart ?? "--")"
        case .vehicleBLE:
            if let v = voltPart, let p = pctPart { return "电量 \(p) | 电压 \(v)" }
            return "电量 \(pctPart ?? "--")"
        case .voltageEstimated:
            let nomTag = nominalVoltage.map { "\($0)V" } ?? ""
            if let v = voltPart, let p = pctPart {
                return nomTag.isEmpty ? "电压 \(v) | 估算 \(p)" : "电压 \(v) (\(nomTag)) | 估算 \(p)"
            }
            return voltPart.map { "电压 \($0)" } ?? "无电量"
        }
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
