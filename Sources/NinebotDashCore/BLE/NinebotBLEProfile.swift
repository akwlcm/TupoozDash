// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Single read-only register mapping for a Ninebot vehicle board.
public struct NinebotRegisterSpec: Codable, Sendable, Equatable {
    public var board: UInt8
    public var register: UInt8
    public var length: UInt8
    public var enabled: Bool

    public init(board: UInt8, register: UInt8, length: UInt8 = 2, enabled: Bool = true) {
        self.board = board
        self.register = register
        self.length = length
        self.enabled = enabled
    }
}

/// Telemetry field identifier polled over Ninebot read-only BLE (`cmd = 0x01`).
public enum NinebotTelemetryField: String, CaseIterable, Codable, Sendable, Identifiable {
    case speed
    case power
    case battery
    case voltage
    case estimatedRange
    case remainingRange
    case tripMaxSpeed
    case tripAvgSpeed
    case tripDistance
    case tripDuration
    case tirePressure
    case disStatus
    case mainPower
    case nos
    case gear

    public var id: String { rawValue }

    public var isHighFrequency: Bool {
        self == .speed || self == .power
    }

    public var displayName: String {
        switch self {
        case .speed: return "实时车速"
        case .power: return "实时功率"
        case .battery: return "车辆电量"
        case .voltage: return "电池电压"
        case .estimatedRange: return "预估续航"
        case .remainingRange: return "剩余续航"
        case .tripMaxSpeed: return "本次极速"
        case .tripAvgSpeed: return "本次均速"
        case .tripDistance: return "原车本次里程"
        case .tripDuration: return "原车运行时长"
        case .tirePressure: return "原厂胎压与胎温"
        case .disStatus: return "车辆状态"
        case .mainPower: return "主电源状态"
        case .nos: return "原厂氮气状态"
        case .gear: return "当前档位"
        }
    }
}

/// Power register (`0x01:0xBD`) decoding mode.
/// - `standard`: Factory Ninebot signed 16-bit integer in 1 W units (supports negative regen).
/// - `unsignedTenthWatt`: Third-party controllers (e.g., SPD) encoding unsigned 16-bit power in 0.1 W units (0..6553.5 W).
public enum NinebotPowerDecodingMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case standard = "standard"
    case unsignedTenthWatt = "unsigned_tenth_watt"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .standard: return "标准模式（原厂默认）"
        case .unsignedTenthWatt: return "第三方控制器兼容（SPD 等）"
        }
    }

    public var diagnosticLabel: String {
        switch self {
        case .standard: return "标准(i16×1W)"
        case .unsignedTenthWatt: return "SPD兼容(u16×0.1W)"
        }
    }
}

/// Vehicle board addresses & register profile supporting multi-model Ninebot e-bikes & e-scooters.
public struct NinebotVehicleProfile: Codable, Sendable, Equatable {
    public enum Preset: String, CaseIterable, Codable, Sendable, Identifiable {
        case mainstreamTwoWheeler = "mainstream_2w"
        case scooterGT3Series = "scooter_gt3"
        case custom = "custom"

        public var id: String { rawValue }

        public var displayName: String {
            switch self {
            case .mainstreamTwoWheeler: return "主流电动二轮（Mz / Mmax2 / N3 等 · 默认）"
            case .scooterGT3Series: return "滑板车系列（GT3 / G3 / ZT3 等）"
            case .custom: return "自定义车型参数"
            }
        }
    }

    public var preset: Preset
    public var bleBoard: UInt8
    public var disBoard: UInt8
    public var vcuBoard: UInt8
    public var tftBoard: UInt8

    public var speedReg: NinebotRegisterSpec
    public var powerReg: NinebotRegisterSpec
    public var powerDecodingMode: NinebotPowerDecodingMode
    public var batteryReg: NinebotRegisterSpec
    public var voltageReg: NinebotRegisterSpec
    public var voltageScale: Double
    public var autoProbeVoltageRegister: Bool
    public var estimatedRangeReg: NinebotRegisterSpec
    public var remainingRangeReg: NinebotRegisterSpec
    public var rangeMode: NinebotRangeMode
    public var tripMaxSpeedReg: NinebotRegisterSpec
    public var tripAvgSpeedReg: NinebotRegisterSpec
    public var tripDistanceReg: NinebotRegisterSpec
    public var tripDurationReg: NinebotRegisterSpec
    public var tirePressureReg: NinebotRegisterSpec
    public var disStatusReg: NinebotRegisterSpec
    public var mainPowerReg: NinebotRegisterSpec
    public var nosReg: NinebotRegisterSpec
    public var gearReg: NinebotRegisterSpec

    public static let defaultTwoWheeler = NinebotVehicleProfile(
        preset: .mainstreamTwoWheeler,
        bleBoard: 0x04,
        disBoard: 0x01,
        vcuBoard: 0x09,
        tftBoard: 0x23
    )

    public static let scooterGT3 = NinebotVehicleProfile(
        preset: .scooterGT3Series,
        bleBoard: 0x04,
        disBoard: 0x01,
        vcuBoard: 0x16,
        tftBoard: 0x23
    )

    public init(
        preset: Preset = .mainstreamTwoWheeler,
        bleBoard: UInt8 = 0x04,
        disBoard: UInt8 = 0x01,
        vcuBoard: UInt8 = 0x09,
        tftBoard: UInt8 = 0x23,
        speedReg: NinebotRegisterSpec? = nil,
        powerReg: NinebotRegisterSpec? = nil,
        powerDecodingMode: NinebotPowerDecodingMode = .standard,
        batteryReg: NinebotRegisterSpec? = nil,
        voltageReg: NinebotRegisterSpec? = nil,
        voltageScale: Double = 0.01,
        autoProbeVoltageRegister: Bool = true,
        estimatedRangeReg: NinebotRegisterSpec? = nil,
        remainingRangeReg: NinebotRegisterSpec? = nil,
        rangeMode: NinebotRangeMode = .standard,
        tripMaxSpeedReg: NinebotRegisterSpec? = nil,
        tripAvgSpeedReg: NinebotRegisterSpec? = nil,
        tripDistanceReg: NinebotRegisterSpec? = nil,
        tripDurationReg: NinebotRegisterSpec? = nil,
        tirePressureReg: NinebotRegisterSpec? = nil,
        disStatusReg: NinebotRegisterSpec? = nil,
        mainPowerReg: NinebotRegisterSpec? = nil,
        nosReg: NinebotRegisterSpec? = nil,
        gearReg: NinebotRegisterSpec? = nil
    ) {
        self.preset = preset
        self.bleBoard = bleBoard
        self.disBoard = disBoard
        self.vcuBoard = vcuBoard
        self.tftBoard = tftBoard
        self.speedReg = speedReg ?? NinebotRegisterSpec(board: disBoard, register: 0x26, length: 2)
        self.powerReg = powerReg ?? NinebotRegisterSpec(board: disBoard, register: 0xBD, length: 2)
        self.powerDecodingMode = powerDecodingMode
        self.batteryReg = batteryReg ?? NinebotRegisterSpec(board: disBoard, register: 0xB5, length: 2)
        // Verified on real Ninebot two-wheeler: DIS 0x01:0x33 returns live pack voltage (u16 LE * 0.01 = V).
        self.voltageReg = voltageReg ?? NinebotRegisterSpec(board: disBoard, register: 0x33, length: 2)
        self.voltageScale = voltageScale > 0 ? voltageScale : 0.01
        self.autoProbeVoltageRegister = autoProbeVoltageRegister
        self.estimatedRangeReg = estimatedRangeReg ?? NinebotRegisterSpec(board: disBoard, register: 0xAF, length: 2)
        self.remainingRangeReg = remainingRangeReg ?? NinebotRegisterSpec(board: disBoard, register: 0x25, length: 2)
        self.rangeMode = rangeMode
        self.tripMaxSpeedReg = tripMaxSpeedReg ?? NinebotRegisterSpec(board: disBoard, register: 0x24, length: 2)
        self.tripAvgSpeedReg = tripAvgSpeedReg ?? NinebotRegisterSpec(board: disBoard, register: 0x27, length: 2)
        self.tripDistanceReg = tripDistanceReg ?? NinebotRegisterSpec(board: disBoard, register: 0xB9, length: 2)
        self.tripDurationReg = tripDurationReg ?? NinebotRegisterSpec(board: disBoard, register: 0xBA, length: 2)
        // Factory TPMS (`rTirePressureRealTimeInfo`) lives on the Bluetooth board (`0x04:0x8A`, 10 bytes).
        self.tirePressureReg = tirePressureReg ?? NinebotRegisterSpec(board: bleBoard, register: 0x8A, length: UInt8(TirePressureReading.payloadLength))
        // Verified on real Ninebot two-wheeler: DIS 0x01:0xB2 bit 1 (0x0002) = 1 when locked/powered off, 0 when unlocked/on.
        self.disStatusReg = disStatusReg ?? NinebotRegisterSpec(board: disBoard, register: 0xB2, length: 2)
        self.mainPowerReg = mainPowerReg ?? NinebotRegisterSpec(board: vcuBoard, register: 0x03, length: 2)
        // Factory Ninebot NOS status (`rNos`, `DIS 0x01:0x5E`, 2 bytes: low=nos_value 0..100, high=nos_open 0/1).
        self.nosReg = nosReg ?? NinebotRegisterSpec(board: disBoard, register: 0x5E, length: 2)
        // Verified on real Mz330 + DIS firmware: active gear (`set_gear`) lives at `DIS 0x01:0x09` (2B LE, low byte 0..6).
        self.gearReg = gearReg ?? NinebotRegisterSpec(board: disBoard, register: 0x09, length: 2)
    }

    private enum CodingKeys: String, CodingKey {
        case preset, bleBoard, disBoard, vcuBoard, tftBoard
        case speedReg, powerReg, powerDecodingMode, batteryReg, voltageReg, voltageScale, autoProbeVoltageRegister
        case estimatedRangeReg, remainingRangeReg, rangeMode, tripMaxSpeedReg, tripAvgSpeedReg
        case tripDistanceReg, tripDurationReg, tirePressureReg, disStatusReg, mainPowerReg, nosReg, gearReg
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let preset = try c.decodeIfPresent(Preset.self, forKey: .preset) ?? .mainstreamTwoWheeler
        let ble = try c.decodeIfPresent(UInt8.self, forKey: .bleBoard) ?? 0x04
        let dis = try c.decodeIfPresent(UInt8.self, forKey: .disBoard) ?? 0x01
        let vcu = try c.decodeIfPresent(UInt8.self, forKey: .vcuBoard) ?? 0x09
        let tft = try c.decodeIfPresent(UInt8.self, forKey: .tftBoard) ?? 0x23
        self.init(
            preset: preset,
            bleBoard: ble,
            disBoard: dis,
            vcuBoard: vcu,
            tftBoard: tft,
            speedReg: try c.decodeIfPresent(NinebotRegisterSpec.self, forKey: .speedReg),
            powerReg: try c.decodeIfPresent(NinebotRegisterSpec.self, forKey: .powerReg),
            powerDecodingMode: try c.decodeIfPresent(NinebotPowerDecodingMode.self, forKey: .powerDecodingMode) ?? .standard,
            batteryReg: try c.decodeIfPresent(NinebotRegisterSpec.self, forKey: .batteryReg),
            voltageReg: try c.decodeIfPresent(NinebotRegisterSpec.self, forKey: .voltageReg),
            voltageScale: try c.decodeIfPresent(Double.self, forKey: .voltageScale) ?? 0.01,
            autoProbeVoltageRegister: try c.decodeIfPresent(Bool.self, forKey: .autoProbeVoltageRegister) ?? true,
            estimatedRangeReg: try c.decodeIfPresent(NinebotRegisterSpec.self, forKey: .estimatedRangeReg),
            remainingRangeReg: try c.decodeIfPresent(NinebotRegisterSpec.self, forKey: .remainingRangeReg),
            rangeMode: try c.decodeIfPresent(NinebotRangeMode.self, forKey: .rangeMode) ?? .standard,
            tripMaxSpeedReg: try c.decodeIfPresent(NinebotRegisterSpec.self, forKey: .tripMaxSpeedReg),
            tripAvgSpeedReg: try c.decodeIfPresent(NinebotRegisterSpec.self, forKey: .tripAvgSpeedReg),
            tripDistanceReg: try c.decodeIfPresent(NinebotRegisterSpec.self, forKey: .tripDistanceReg),
            tripDurationReg: try c.decodeIfPresent(NinebotRegisterSpec.self, forKey: .tripDurationReg),
            tirePressureReg: try c.decodeIfPresent(NinebotRegisterSpec.self, forKey: .tirePressureReg),
            disStatusReg: try c.decodeIfPresent(NinebotRegisterSpec.self, forKey: .disStatusReg),
            mainPowerReg: try c.decodeIfPresent(NinebotRegisterSpec.self, forKey: .mainPowerReg),
            nosReg: try c.decodeIfPresent(NinebotRegisterSpec.self, forKey: .nosReg),
            gearReg: try c.decodeIfPresent(NinebotRegisterSpec.self, forKey: .gearReg)
        )
    }

    public func spec(for field: NinebotTelemetryField) -> NinebotRegisterSpec {
        switch field {
        case .speed: return speedReg
        case .power: return powerReg
        case .battery: return batteryReg
        case .voltage: return voltageReg
        case .estimatedRange: return estimatedRangeReg
        case .remainingRange: return remainingRangeReg
        case .tripMaxSpeed: return tripMaxSpeedReg
        case .tripAvgSpeed: return tripAvgSpeedReg
        case .tripDistance: return tripDistanceReg
        case .tripDuration: return tripDurationReg
        case .tirePressure: return tirePressureReg
        case .disStatus: return disStatusReg
        case .mainPower: return mainPowerReg
        case .nos: return nosReg
        case .gear: return gearReg
        }
    }

    /// Ordered strictly read-only voltage register candidates (`u16 LE * scale = V`).
    /// Never includes `DIS 0x01:0x1A` (which is dashboard firmware version `rDisV`).
    public var voltageProbeCandidates: [(spec: NinebotRegisterSpec, scale: Double, label: String)] {
        var list: [(NinebotRegisterSpec, Double, String)] = [
            (voltageReg, voltageScale, String(format: "主电压 0x%02X:0x%02X", voltageReg.board, voltageReg.register))
        ]
        if autoProbeVoltageRegister {
            let defaults: [(NinebotRegisterSpec, Double, String)] = [
                (NinebotRegisterSpec(board: disBoard, register: 0x33, length: 2), 0.01, "DIS 包电压 0x\(String(format: "%02X", disBoard)):0x33"),
                (NinebotRegisterSpec(board: 0x07, register: 0x1A, length: 2), 0.01, "BMS1 电压 0x07:0x1A"),
                (NinebotRegisterSpec(board: 0x06, register: 0x1A, length: 2), 0.01, "BMS2 电压 0x06:0x1A"),
                (NinebotRegisterSpec(board: 0x05, register: 0x1A, length: 2), 0.01, "BMS3 电压 0x05:0x1A"),
                (NinebotRegisterSpec(board: disBoard, register: 0xB1, length: 2), 0.01, "DIS 铅酸电压 0x\(String(format: "%02X", disBoard)):0xB1")
            ]
            for cand in defaults {
                if !list.contains(where: { $0.0.board == cand.0.board && $0.0.register == cand.0.register }) {
                    list.append(cand)
                }
            }
        }
        return list
    }

    /// Rebuilds default register board targets when user updates DIS/VCU board overrides.
    public mutating func applyBoardOverrides(ble: UInt8, dis: UInt8, vcu: UInt8, tft: UInt8) {
        let oldBle = bleBoard
        let oldDis = disBoard
        let oldVcu = vcuBoard
        bleBoard = ble
        disBoard = dis
        vcuBoard = vcu
        tftBoard = tft
        if speedReg.board == oldDis { speedReg.board = dis }
        if powerReg.board == oldDis { powerReg.board = dis }
        if batteryReg.board == oldDis { batteryReg.board = dis }
        if voltageReg.board == oldDis { voltageReg.board = dis }
        if estimatedRangeReg.board == oldDis { estimatedRangeReg.board = dis }
        if remainingRangeReg.board == oldDis { remainingRangeReg.board = dis }
        if tripMaxSpeedReg.board == oldDis { tripMaxSpeedReg.board = dis }
        if tripAvgSpeedReg.board == oldDis { tripAvgSpeedReg.board = dis }
        if tripDistanceReg.board == oldDis { tripDistanceReg.board = dis }
        if tripDurationReg.board == oldDis { tripDurationReg.board = dis }
        if tirePressureReg.board == oldBle { tirePressureReg.board = ble }
        if disStatusReg.board == oldDis { disStatusReg.board = dis }
        if mainPowerReg.board == oldVcu { mainPowerReg.board = vcu }
        if nosReg.board == oldDis { nosReg.board = dis }
        if gearReg.board == oldDis { gearReg.board = dis }
    }
}

/// Decoded live vehicle telemetry state read from Ninebot BLE registers.
/// Any unsupported or timed-out register gracefully degrades to `nil` (`--` in UI)
/// without interrupting other registers or the connection.
public struct VehicleBLETelemetry: Sendable, Equatable {
    public var speedKmh: Double?
    public var powerWatts: Double?
    public var peakPowerWatts: Double = 0
    public var peakRegenWatts: Double = 0
    public var batteryPercent: Int?
    public var packVoltageVolts: Double?
    public var activeVoltageSourceDesc: String?
    public var estimatedRangeKm: Double?
    public var remainingRangeKm: Double?
    public var tripMaxSpeedKmh: Double?
    public var tripAvgSpeedKmh: Double?
    public var tripDistanceKm: Double?
    public var tripDurationSec: TimeInterval?
    public var tirePressure: TirePressureReading = TirePressureReading()
    public var disStatusRaw: UInt16?
    /// Sticky within the current vehicle session once `DIS 0x01:0xB2` has returned at least one valid sample,
    /// preventing transient `0xB2` timeouts or reconnect read-ordering from falling back to constantly non-zero `VCU 0x09:0x03`.
    public var disStatusSupported: Bool = false
    public var mainPowerRaw: UInt16?
    public var nosPercent: Int?
    public var nosOpen: Bool?
    public var gearRaw: Int?
    private(set) var usesDz110PMk2GearLabels = false
    public var lastSpeedUpdatedAt: Date?
    public var lastSpeedUpdatedUptime: TimeInterval?
    public var lastPowerUpdatedUptime: TimeInterval?
    public var lastBatteryUpdatedUptime: TimeInterval?
    public var lastVoltageUpdatedUptime: TimeInterval?
    public var lastRangeUpdatedUptime: TimeInterval?
    public var lastTripDistanceUpdatedUptime: TimeInterval?
    public var lastTripDurationUpdatedUptime: TimeInterval?
    public var lastTireUpdatedUptime: TimeInterval?
    public var lastNosUpdatedUptime: TimeInterval?
    public var lastGearUpdatedUptime: TimeInterval?
    public var lastUpdatedAt: Date?

    public init() {}

    /// Resolved Ninebot gear reading decoded from `DIS 0x01:0x09` (`gearRaw`).
    public var gearReading: VehicleGearReading {
        gearRaw.map { VehicleGearReading.fromNinebotRaw($0, usesDz110PMk2GearLabels: usesDz110PMk2GearLabels) } ?? VehicleGearReading()
    }

    /// Preferred display range: respects `mode` (`standard` 0x25 vs `precise` 0xAF) and falls back cleanly if nil.
    public func preferredRangeKm(mode: NinebotRangeMode) -> Double? {
        switch mode {
        case .standard: return remainingRangeKm ?? estimatedRangeKm
        case .precise: return estimatedRangeKm ?? remainingRangeKm
        }
    }

    /// Preferred display range: remaining range (`0x25`) falling back to estimated range (`0xAF`).
    public var preferredRangeKm: Double? {
        preferredRangeKm(mode: .standard)
    }

    /// Returns a copy where any field whose monotonic timestamp has exceeded its real-vehicle freshness
    /// window (`power` 3s, `speed`/`nos` 6s, `battery`/`range`/`Gen2 trip` 15s, `tirePressure` 75s) is cleared to `nil`.
    public func freshReadings(at nowUptime: TimeInterval) -> VehicleBLETelemetry {
        var out = self
        func expired(_ ts: TimeInterval?, _ maxAge: TimeInterval) -> Bool {
            guard let ts else { return false }
            return nowUptime >= ts && (nowUptime - ts) >= maxAge
        }
        if expired(lastSpeedUpdatedUptime, 6.0) { out.speedKmh = nil }
        if expired(lastPowerUpdatedUptime, 3.0) { out.powerWatts = nil }
        if expired(lastBatteryUpdatedUptime, 15.0) { out.batteryPercent = nil }
        if expired(lastVoltageUpdatedUptime, 15.0) { out.packVoltageVolts = nil }
        if expired(lastRangeUpdatedUptime, 15.0) {
            out.remainingRangeKm = nil
            out.estimatedRangeKm = nil
        }
        if expired(lastTripDistanceUpdatedUptime, 15.0) { out.tripDistanceKm = nil }
        if expired(lastTripDurationUpdatedUptime, 15.0) { out.tripDurationSec = nil }
        if expired(lastTireUpdatedUptime, 75.0) { out.tirePressure = TirePressureReading() }
        if expired(lastNosUpdatedUptime, 6.0) {
            out.nosPercent = nil
            out.nosOpen = nil
        }
        if expired(lastGearUpdatedUptime, 15.0) {
            out.gearRaw = nil
        }
        return out
    }

    /// Real-scooter verified (`mzmix25` DIS `0x01:0xB2`): bit 1 (`0x0002`) is `1` when locked/powered off, `0` when unlocked/on.
    public var isVehicleLocked: Bool? {
        disStatusRaw.map { ($0 & 0x0002) != 0 }
    }

    /// Unified vehicle power-on state: prefers verified DIS `0x01:0xB2` lock bit (`!isVehicleLocked`),
    /// falling back to `VCU 0x09:0x03 != 0` only on models where `0x01:0xB2` has never been observed.
    public var effectiveVehiclePoweredOn: Bool? {
        if let locked = isVehicleLocked {
            return !locked
        }
        if disStatusSupported {
            return nil
        }
        return mainPowerRaw.map { $0 != 0 }
    }

    public mutating func clearField(_ field: NinebotTelemetryField) {
        switch field {
        case .speed:
            speedKmh = nil
            lastSpeedUpdatedAt = nil
            lastSpeedUpdatedUptime = nil
        case .power:
            powerWatts = nil
            lastPowerUpdatedUptime = nil
        case .battery:
            batteryPercent = nil
            lastBatteryUpdatedUptime = nil
        case .voltage:
            packVoltageVolts = nil
            activeVoltageSourceDesc = nil
            lastVoltageUpdatedUptime = nil
        case .estimatedRange:
            estimatedRangeKm = nil
        case .remainingRange:
            remainingRangeKm = nil
        case .tripMaxSpeed:
            tripMaxSpeedKmh = nil
        case .tripAvgSpeed:
            tripAvgSpeedKmh = nil
        case .tripDistance:
            tripDistanceKm = nil
            lastTripDistanceUpdatedUptime = nil
        case .tripDuration:
            tripDurationSec = nil
            lastTripDurationUpdatedUptime = nil
        case .tirePressure:
            tirePressure = TirePressureReading()
            lastTireUpdatedUptime = nil
        case .disStatus:
            disStatusRaw = nil
        case .mainPower:
            mainPowerRaw = nil
        case .nos:
            nosPercent = nil
            nosOpen = nil
            lastNosUpdatedUptime = nil
        case .gear:
            gearRaw = nil
            lastGearUpdatedUptime = nil
        }
    }

    /// Clears instantaneous live fields on disconnect so stale readings from a prior session
    /// never bleed into a fresh reconnect or linger when disconnected.
    /// Pass `resetVehicleCapabilities: true` when starting a brand-new connection / explicit disconnect
    /// so per-vehicle register capabilities (such as `disStatusSupported`) are re-detected cleanly.
    public mutating func clearLiveReadings(resetVehicleCapabilities: Bool = false) {
        speedKmh = nil
        powerWatts = nil
        batteryPercent = nil
        packVoltageVolts = nil
        activeVoltageSourceDesc = nil
        estimatedRangeKm = nil
        remainingRangeKm = nil
        tripMaxSpeedKmh = nil
        tripAvgSpeedKmh = nil
        tripDistanceKm = nil
        tripDurationSec = nil
        tirePressure = TirePressureReading()
        disStatusRaw = nil
        if resetVehicleCapabilities {
            disStatusSupported = false
        }
        mainPowerRaw = nil
        nosPercent = nil
        nosOpen = nil
        gearRaw = nil
        lastSpeedUpdatedAt = nil
        lastSpeedUpdatedUptime = nil
        lastPowerUpdatedUptime = nil
        lastBatteryUpdatedUptime = nil
        lastVoltageUpdatedUptime = nil
        lastRangeUpdatedUptime = nil
        lastTripDistanceUpdatedUptime = nil
        lastTripDurationUpdatedUptime = nil
        lastTireUpdatedUptime = nil
        lastNosUpdatedUptime = nil
        lastGearUpdatedUptime = nil
    }

    public mutating func clearPowerReadings() {
        powerWatts = nil
        peakPowerWatts = 0
        peakRegenWatts = 0
        lastPowerUpdatedUptime = nil
    }

    public mutating func applyDecodedPayload(
        _ payload: Data,
        for field: NinebotTelemetryField,
        voltageScale: Double = 0.01,
        voltageSourceDesc: String? = nil,
        powerDecodingMode: NinebotPowerDecodingMode = .standard,
        now: Date = Date(),
        uptime: TimeInterval = ProcessInfo.processInfo.systemUptime,
        vehicleSN: String? = nil
    ) -> Bool {
        if field == .tirePressure {
            guard let decoded = TirePressureReading.decode(payload) else { return false }
            tirePressure = decoded
            lastTireUpdatedUptime = uptime
            lastUpdatedAt = now
            return true
        }

        if field == .battery {
            guard payload.count >= 1 && payload.count <= 2 else { return false }
            let low = Int(payload[payload.startIndex])
            guard low <= 100 else { return false }
            batteryPercent = low
            lastBatteryUpdatedUptime = uptime
            lastUpdatedAt = now
            return true
        }

        if field == .gear {
            // Verified on real Mz330 + DIS firmware (`write_ble_reg(0x09, &set_gear, 1)`):
            // 1B or 2B LE read (`0x0000`..`0x000F`); reject `0xFFFF` or non-zero high byte.
            guard payload.count >= 1 && payload.count <= 2 else { return false }
            let low = Int(payload[payload.startIndex])
            if payload.count == 2 {
                let high = Int(payload[payload.startIndex + 1])
                guard high == 0 else { return false }
            }
            guard (0...15).contains(low) else { return false }
            gearRaw = low
            // Dz110P Mk2 uses its own display labels for the transmitted gear values.
            usesDz110PMk2GearLabels = vehicleSN?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased().hasPrefix("N4DI") == true
            lastGearUpdatedUptime = uptime
            lastUpdatedAt = now
            return true
        }

        guard payload.count >= 2 else { return false }
        let b0 = UInt16(payload[payload.startIndex])
        let b1 = UInt16(payload[payload.startIndex + 1])
        let u16 = b0 | (b1 << 8)
        let i16 = Int16(bitPattern: u16)

        switch field {
        case .speed:
            guard u16 <= 3000 else { return false }
            speedKmh = Double(u16) * 0.1
            lastSpeedUpdatedAt = now
            lastSpeedUpdatedUptime = uptime
        case .power:
            let watts: Double = switch powerDecodingMode {
            case .standard: Double(i16)
            case .unsignedTenthWatt: Double(u16) * 0.1
            }
            powerWatts = watts
            lastPowerUpdatedUptime = uptime
            if watts > peakPowerWatts { peakPowerWatts = watts }
            if watts < peakRegenWatts { peakRegenWatts = watts }
        case .battery, .tirePressure, .gear:
            return false
        case .voltage:
            let scale = voltageScale > 0 ? voltageScale : 0.01
            let volts = Double(u16) * scale
            guard volts >= 25.0 && volts <= 115.0 else {
                return false
            }
            packVoltageVolts = volts
            lastVoltageUpdatedUptime = uptime
            if let voltageSourceDesc {
                activeVoltageSourceDesc = voltageSourceDesc
            }
        case .estimatedRange:
            guard u16 != 0xFFFF else { return false }
            estimatedRangeKm = Double(u16) * 0.1
            lastRangeUpdatedUptime = uptime
        case .remainingRange:
            guard u16 != 0xFFFF else { return false }
            remainingRangeKm = Double(u16) * 0.1
            lastRangeUpdatedUptime = uptime
        case .tripMaxSpeed:
            guard u16 != 0xFFFF else { return false }
            tripMaxSpeedKmh = Double(u16) * 0.1
        case .tripAvgSpeed:
            guard u16 != 0xFFFF else { return false }
            tripAvgSpeedKmh = Double(u16) * 0.1
        case .tripDistance:
            // Verified on Gen2 Ninebot two-wheelers (e.g. MMAX90): DIS 0x01:0xB9 is in 0.1 km (100 m) units; 0xFFFF = invalid.
            guard u16 != 0xFFFF else { return false }
            tripDistanceKm = Double(u16) * 0.1
            lastTripDistanceUpdatedUptime = uptime
        case .tripDuration:
            // Gen2 original vehicle running time (`0x01:0xBA`) in 1 s units; 0xFFFF = invalid.
            guard u16 != 0xFFFF else { return false }
            tripDurationSec = TimeInterval(u16)
            lastTripDurationUpdatedUptime = uptime
        case .disStatus:
            disStatusRaw = u16
            disStatusSupported = true
        case .mainPower:
            mainPowerRaw = u16
        case .nos:
            // Factory `rNos` (`DIS 0x01:0x5E`, 2B): low byte = nos_value (0..100%), high byte = nos_open (0/1).
            guard u16 != 0xFFFF, b0 <= 100, b1 <= 1 else { return false }
            nosPercent = Int(b0)
            nosOpen = (b1 != 0)
            lastNosUpdatedUptime = uptime
        }
        lastUpdatedAt = now
        return true
    }
}
