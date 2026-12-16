// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Protocol constants for Nanjing FarDriver (ND72680 / ND72300 / ND72530 / ND96530, etc.) BLE modules.
public enum FarDriverBLEConstants {
    public static let serviceUUID = "0000FFE0-0000-1000-8000-00805F9B34FB"
    public static let characteristicUUID = "0000FFEC-0000-1000-8000-00805F9B34FB"

    // Common fallback UUIDs observed on alternative / B10 / HM-10 / JDY BLE pass-through modules
    public static let fallbackServiceUUIDs = [
        "0000FF00-0000-1000-8000-00805F9B34FB",
        "0000FFF0-0000-1000-8000-00805F9B34FB",
        "0000FF01-0000-1000-8000-00805F9B34FB",
        "0000FFB0-0000-1000-8000-00805F9B34FB",
        "0000FFD0-0000-1000-8000-00805F9B34FB"
    ]
    public static let fallbackNotifyUUIDs = [
        "0000FFE1-0000-1000-8000-00805F9B34FB",
        "0000FF01-0000-1000-8000-00805F9B34FB",
        "0000FFF1-0000-1000-8000-00805F9B34FB"
    ]
    public static let preferredWriteUUIDs = [
        "0000FFE2-0000-1000-8000-00805F9B34FB",
        "0000FF02-0000-1000-8000-00805F9B34FB",
        "0000FFEC-0000-1000-8000-00805F9B34FB",
        "0000FFE1-0000-1000-8000-00805F9B34FB",
        "0000FF01-0000-1000-8000-00805F9B34FB",
        "0000FFF2-0000-1000-8000-00805F9B34FB",
        "0000FFF1-0000-1000-8000-00805F9B34FB"
    ]

    public static let frameMagic: UInt8 = 0xAA
    public static let frameLength: Int = 16

    /// Official read-only keep-alive poll frame (`cmd = 0x13, sub = 0x07, a = 0x09, b = 0x5F`).
    /// Never modifies any controller setting.
    public static let readOnlyKeepalivePacket = Data([0xAA, 0x13, 0xEC, 0x07, 0x09, 0x5F, 0x18, 0xE7])

    /// 55-entry register base address rotation table for new-format FarDriver status packets.
    /// High-priority telemetry (`0xE2`, `0xE8`, `0xEE`) repeats every 7 frames (~5.8-6.0 Hz).
    public static let flashReadAddr: [UInt8] = [
        0xE2, 0xE8, 0xEE, 0x00, 0x06, 0x0C, 0x12,
        0xE2, 0xE8, 0xEE, 0x18, 0x1E, 0x24, 0x2A,
        0xE2, 0xE8, 0xEE, 0x30, 0x5D, 0x63, 0x69,
        0xE2, 0xE8, 0xEE, 0x7C, 0x82, 0x88, 0x8E,
        0xE2, 0xE8, 0xEE, 0x94, 0x9A, 0xA0, 0xA6,
        0xE2, 0xE8, 0xEE, 0xAC, 0xB2, 0xB8, 0xBE,
        0xE2, 0xE8, 0xEE, 0xC4, 0xCA, 0xD0,
        0xE2, 0xE8, 0xEE, 0xD6, 0xDC, 0xF4, 0xFA
    ]

    public static let knownNameKeywords: [String] = [
        "YUANQU", "FARDRIVER", "FD-", "ND72", "ND84", "ND96", "CONTROLDM", "HMSOFT", "BT05"
    ]

    /// Known non-FarDriver devices that also advertise the generic FFE0 serial service (BMS, AUSI, APT, LingBo, LEDs, other scooters).
    public static let excludedNameKeywords: [String] = [
        "ANT@", "ANT-", "ANT_", "ANTBLE", "AUSI", "APT", "ANPEI", "LINGBO", "LBMC", "SUNIU", "速牛", "HW_", "HOBBYWING", "好盈",
        "VITMC", "BLE_VIT", "YANXIN", "雁鑫",
        "JK-", "JK_", "JBD", "DALY",
        "HBB", "LEDDMX", "LEDLIKE", "NINEBOT", "SEGWAY", "AIMA", "YADEA", "YD_", "TCL_"
    ]
}

/// Checksum and framing helpers for both New-format (CRC-16/MODBUS seed 0x7F3C) and
/// Legacy-format (16-bit big-endian byte sum) FarDriver 16-byte status frames.
public enum FarDriverChecksum {
    /// Reflected CRC-16 (poly 0xA001) seeded with 0x7F3C (`a=0x3C, b=0x7F`), matching FarDriver's
    /// two-table `ComputeCRC` over bytes `0..<count`. Low byte goes to `frame[14]`, high byte to `frame[15]`.
    public static func computeNewFormatCRC(_ bytes: [UInt8], length: Int = 14) -> UInt16 {
        let n = min(length, bytes.count)
        var crc: UInt16 = 0x7F3C
        for i in 0..<n {
            crc ^= UInt16(bytes[i])
            for _ in 0..<8 {
                if (crc & 1) != 0 {
                    crc = (crc >> 1) ^ 0xA001
                } else {
                    crc >>= 1
                }
            }
        }
        return crc
    }

    /// 16-bit byte sum over bytes `0..<count` for Legacy-format frames (stored big-endian in `frame[14..15]`).
    public static func computeLegacySum(_ bytes: [UInt8], length: Int = 14) -> UInt16 {
        let n = min(length, bytes.count)
        var sum: UInt32 = 0
        for i in 0..<n {
            sum += UInt32(bytes[i])
        }
        return UInt16(sum & 0xFFFF)
    }

    public static func isNewFormat(_ frame: [UInt8]) -> Bool {
        guard frame.count >= 2 else { return false }
        return (frame[1] & 0xC0) == 0x80
    }

    public static func isLegacyFormat(_ frame: [UInt8]) -> Bool {
        guard frame.count >= 2 else { return false }
        return (frame[1] & 0x80) == 0x00 && frame[1] <= 0x36
    }

    public static func isValidFrame(_ frame: [UInt8]) -> Bool {
        guard frame.count == FarDriverBLEConstants.frameLength,
              frame[0] == FarDriverBLEConstants.frameMagic else {
            return false
        }
        if isNewFormat(frame) {
            let expected = computeNewFormatCRC(frame, length: 14)
            let actual = UInt16(frame[14]) | (UInt16(frame[15]) << 8)
            return expected == actual
        }
        if isLegacyFormat(frame) {
            let expected = computeLegacySum(frame, length: 14)
            let actual = (UInt16(frame[14]) << 8) | UInt16(frame[15])
            return expected == actual
        }
        return false
    }
}

/// Resynchronizing byte-stream frame extractor for 16-byte FarDriver BLE notifications.
/// Handles split packets, coalesced multi-frame packets, spurious 0xAA bytes inside payloads,
/// and ASCII `"AT+VERSION"` module probe replies cleanly.
public final class FarDriverFrameAccumulator {
    private var buffer: [UInt8] = []
    private let maxBufferBytes: Int

    public init(maxBufferBytes: Int = 512) {
        self.maxBufferBytes = max(64, maxBufferBytes)
    }

    public func reset() {
        buffer.removeAll(keepingCapacity: true)
    }

    public func feed(_ chunk: Data) -> (frames: [[UInt8]], droppedBytes: Int, sawATVersion: Bool) {
        guard !chunk.isEmpty else { return ([], 0, false) }
        // Detect non-passthrough AT module probe text ("AT+VERSION")
        if chunk.count >= 10,
           let text = String(data: chunk, encoding: .ascii),
           text.trimmingCharacters(in: .whitespacesAndNewlines) == "AT+VERSION" {
            return ([], 0, true)
        }

        buffer.append(contentsOf: chunk)
        if buffer.count > maxBufferBytes {
            buffer.removeFirst(buffer.count - maxBufferBytes)
        }

        var frames: [[UInt8]] = []
        var dropped = 0
        var i = 0
        while buffer.count - i >= FarDriverBLEConstants.frameLength {
            if buffer[i] == FarDriverBLEConstants.frameMagic {
                let candidate = Array(buffer[i..<(i + FarDriverBLEConstants.frameLength)])
                if FarDriverChecksum.isValidFrame(candidate) {
                    frames.append(candidate)
                    i += FarDriverBLEConstants.frameLength
                    continue
                }
            }
            dropped += 1
            i += 1
        }
        if i > 0 {
            buffer.removeFirst(i)
        }
        // Trim leading non-0xAA garbage when remaining tail is < 16 bytes
        if let firstSync = buffer.firstIndex(of: FarDriverBLEConstants.frameMagic) {
            if firstSync > 0 {
                dropped += firstSync
                buffer.removeFirst(firstSync)
            }
        } else if !buffer.isEmpty {
            dropped += buffer.count
            buffer.removeAll(keepingCapacity: true)
        }
        return (frames, dropped, false)
    }
}

/// Strictly read-only `ExternalControllerDriver` for Nanjing FarDriver motor controllers
/// (ND72680, ND72300, ND72450, ND72530, ND96530, etc.), auto-detecting both New CRC-16
/// and Legacy Sum-16 frame formats and passively extracting motor/tire parameters.
public final class FarDriverControllerDriver: ExternalControllerDriver {
    public let kind: ExternalControllerKind = .fardriver

    public static let bleProfileStatic = ControllerBLEProfile(
        preferredServiceUUIDs: [FarDriverBLEConstants.serviceUUID],
        fallbackServiceUUIDs: FarDriverBLEConstants.fallbackServiceUUIDs,
        preferredNotifyUUIDs: [FarDriverBLEConstants.characteristicUUID] + FarDriverBLEConstants.fallbackNotifyUUIDs,
        preferredWriteUUIDs: FarDriverBLEConstants.preferredWriteUUIDs,
        nameHintPrefixes: FarDriverBLEConstants.knownNameKeywords,
        skipMtuRequest: true,
        usesRandomAddressPerBoot: true,
        allowAnyNotifyCharacteristicFallback: true
    )

    public var bleProfile: ControllerBLEProfile { Self.bleProfileStatic }

    private let accumulator = FarDriverFrameAccumulator()
    private var modelPartA0: String?
    private var modelPartA6: String?
    private var lastDetectedFormat: String?

    public init() {}

    public func reset() {
        accumulator.reset()
        modelPartA0 = nil
        modelPartA6 = nil
        lastDetectedFormat = nil
    }

    public func matchesDiscoveredDevice(_ device: BLEDiscoveredDevice) -> Bool {
        if device.isNinebotCandidate || YanxinBLEConstants.hasManufacturerSignature(device.manufacturerDataHex) {
            return false
        }
        let rawName = device.nameSource == .placeholder ? "" : device.name
        let upperName = rawName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if !upperName.isEmpty {
            if FarDriverBLEConstants.excludedNameKeywords.contains(where: { upperName.contains($0) }) {
                return false
            }
            if FarDriverBLEConstants.knownNameKeywords.contains(where: { upperName.contains($0) }) {
                return true
            }
            // Do not blindly tag named third-party FFE0 peripherals (e.g. ANT BMS, APT controllers, LEDs)
            return false
        }
        let upperUUIDs = device.advertisedServiceUUIDs.map { $0.uppercased() }
        return upperUUIDs.contains(where: { $0 == FarDriverBLEConstants.serviceUUID || $0 == "FFE0" })
    }

    /// Computes mechanical motor RPM and road speed (km/h) from FarDriver's raw RPM field.
    /// - Hub motors (`polePairs >= 16`): FarDriver normalizes raw RPM to 4 pole pairs (`motorRpm = rawRpm * 4 / polePairs`).
    /// - Mid-drive / low pole-pair motors (`polePairs < 16`): raw RPM is mechanical RPM; divide by `gearRatio`.
    public static func computeSpeed(rawRpm: Int, config: ExternalControllerConfig) -> (motorRpm: Double, speedKmh: Double) {
        let positiveRaw = Double(max(0, rawRpm))
        let poles = max(1, config.motorPolePairs)
        let motorRpm = poles >= 16 ? (positiveRaw * 4.0 / Double(poles)) : positiveRaw
        let wheelRpm = motorRpm / max(0.2, config.gearRatio)
        let speedKmh = (wheelRpm * config.wheelCircumferenceMeters * 60.0 / 1000.0) * config.speedCalibrationFactor
        return (motorRpm, max(0.0, speedKmh))
    }

    /// Computes exact physical tire circumference (meters) from FarDriver `AddrD0` rim/width/aspect bytes:
    /// `D_mm = rimInch * 25.4 + 2 * (widthMm * aspectRatio / 100)`.
    public static func computeTireCircumferenceMeters(
        rimInches: Int,
        widthMm: Int,
        aspectRatioPercent: Int
    ) -> Double? {
        guard (6...26).contains(rimInches),
              (50...220).contains(widthMm),
              (30...110).contains(aspectRatioPercent) else {
            return nil
        }
        let diameterMm = Double(rimInches) * 25.4 + 2.0 * (Double(widthMm) * Double(aspectRatioPercent) / 100.0)
        let circMeters = Double.pi * diameterMm / 1000.0
        guard circMeters >= 0.60 && circMeters <= 2.60 else { return nil }
        return circMeters
    }

    public func recomputeDerivedMetrics(
        into telemetry: inout ExternalControllerTelemetry,
        config: ExternalControllerConfig
    ) {
        if let raw = telemetry.rawRpm {
            let (rpm, kmh) = Self.computeSpeed(rawRpm: raw, config: config)
            telemetry.motorRpm = rpm
            telemetry.speedKmh = kmh
        }
        if let v = telemetry.packVoltageVolts, let a = telemetry.lineCurrentAmps {
            let watts = v * a
            telemetry.powerWatts = watts
            if watts > telemetry.peakPowerWatts { telemetry.peakPowerWatts = watts }
            if watts < telemetry.peakRegenWatts { telemetry.peakRegenWatts = watts }
        }
    }

    public func ingestNotification(
        _ chunk: Data,
        into telemetry: inout ExternalControllerTelemetry,
        config: ExternalControllerConfig,
        now: Date,
        uptime: TimeInterval
    ) -> ControllerDecodeResult {
        let (frames, dropped, sawAT) = accumulator.feed(chunk)
        if sawAT {
            return ControllerDecodeResult(
                validFrames: 0,
                droppedBytes: dropped,
                diagnosticMessage: "远驱蓝牙模块返回 AT+VERSION（当前未处于数据透传模式）"
            )
        }
        guard !frames.isEmpty else {
            return ControllerDecodeResult(validFrames: 0, droppedBytes: dropped)
        }

        var speedUpdated = false
        var telemetryUpdated = false
        var autoParamsUpdated = false
        var activeProtoLabel: String?

        for frame in frames {
            if FarDriverChecksum.isNewFormat(frame) {
                let label = "新格式(CRC16)"
                activeProtoLabel = label
                telemetry.detectedProtocolLabel = label
                let patch = decodeNewFrame(frame, into: &telemetry, config: config, now: now, uptime: uptime)
                speedUpdated = speedUpdated || patch.speed
                telemetryUpdated = telemetryUpdated || patch.telemetry
                autoParamsUpdated = autoParamsUpdated || patch.autoParams
            } else if FarDriverChecksum.isLegacyFormat(frame) {
                let label = "旧格式(Sum16)"
                activeProtoLabel = label
                telemetry.detectedProtocolLabel = label
                let patch = decodeLegacyFrame(frame, into: &telemetry, config: config, now: now, uptime: uptime)
                speedUpdated = speedUpdated || patch.speed
                telemetryUpdated = telemetryUpdated || patch.telemetry
                autoParamsUpdated = autoParamsUpdated || patch.autoParams
            }
        }

        var diagMsg: String?
        if let proto = activeProtoLabel, proto != lastDetectedFormat {
            lastDetectedFormat = proto
            diagMsg = "远驱协议自动识别为：\(proto)"
        }

        return ControllerDecodeResult(
            validFrames: frames.count,
            droppedBytes: dropped,
            speedUpdated: speedUpdated,
            telemetryUpdated: telemetryUpdated,
            autoParamsUpdated: autoParamsUpdated,
            protocolLabel: activeProtoLabel,
            diagnosticMessage: diagMsg
        )
    }

    public func makeReadOnlyKeepaliveIfNeeded(
        uptime: TimeInterval,
        connectedAtUptime: TimeInterval,
        lastValidFrameUptime: TimeInterval?,
        lastKeepaliveUptime: TimeInterval?
    ) -> Data? {
        // Strictly read-only keep-alive:
        // - If connected for >= 2.2s without receiving any valid frame yet, send one gentle poll.
        // - Once streaming, optionally send at 1.2s cadence ONLY if stream stalls > 1.8s.
        let minGap: TimeInterval = 1.2
        if let lastTx = lastKeepaliveUptime, (uptime - lastTx) < minGap {
            return nil
        }
        if let lastRx = lastValidFrameUptime {
            if (uptime - lastRx) >= 1.8 {
                return FarDriverBLEConstants.readOnlyKeepalivePacket
            }
            return nil
        } else {
            if (uptime - connectedAtUptime) >= 2.2 {
                return FarDriverBLEConstants.readOnlyKeepalivePacket
            }
            return nil
        }
    }

    // MARK: - New Format Decoder (CRC-16/MODBUS, Little-Endian)

    private func decodeNewFrame(
        _ f: [UInt8],
        into t: inout ExternalControllerTelemetry,
        config: ExternalControllerConfig,
        now: Date,
        uptime: TimeInterval
    ) -> (speed: Bool, telemetry: Bool, autoParams: Bool) {
        let index = Int(f[1] & 0x3F)
        guard index < FarDriverBLEConstants.flashReadAddr.count else {
            return (false, false, false)
        }
        let addr = FarDriverBLEConstants.flashReadAddr[index]
        // Payload p[0..11] corresponds to frame f[2..13]
        let p = Array(f[2..<14])
        var speedUpdated = false
        var telUpdated = false
        var autoUpdated = false

        switch addr {
        case 0xE2:
            t.gear = Int((p[0] >> 2) & 0x03) + 1
            t.faultFlags = UInt16(p[2]) | (UInt16(p[3] & 0x7F) << 8)
            t.brakeActive = (p[3] & 0x80) != 0
            let rawRpm = Int(s16LE(p, 6))
            t.rawRpm = rawRpm
            let (rpm, kmh) = Self.computeSpeed(rawRpm: rawRpm, config: config)
            t.motorRpm = rpm
            t.speedKmh = kmh
            t.lastSpeedUpdatedAt = now
            t.lastSpeedUpdatedUptime = uptime
            t.lastUpdatedAt = now
            speedUpdated = true
            telUpdated = true

        case 0xE8:
            let volts = Double(u16LE(p, 0)) / 10.0
            let amps = Double(s16LE(p, 4)) / 4.0
            if volts >= 15.0 && volts <= 135.0 {
                t.packVoltageVolts = volts
                telUpdated = true
            }
            if amps >= -350.0 && amps <= 650.0 {
                t.lineCurrentAmps = amps
                telUpdated = true
            }
            if let v = t.packVoltageVolts, let a = t.lineCurrentAmps {
                let watts = v * a
                t.powerWatts = watts
                if watts > t.peakPowerWatts { t.peakPowerWatts = watts }
                if watts < t.peakRegenWatts { t.peakRegenWatts = watts }
                telUpdated = true
            }
            if telUpdated { t.lastUpdatedAt = now }

        case 0xEE:
            let rawA = (UInt32(p[4]) << 16) | (UInt32(p[5]) << 8) | UInt32(p[6])
            let rawC = (UInt32(p[7]) << 16) | (UInt32(p[8]) << 8) | UInt32(p[9])
            t.phaseACurrentAmps = 1.953125 * sqrt(Double(rawA))
            t.phaseCCurrentAmps = 1.953125 * sqrt(Double(rawC))
            t.lastUpdatedAt = now
            telUpdated = true

        case 0xD6:
            let mos = Int(s16LE(p, 10))
            if mos >= -40 && mos <= 160 {
                t.controllerTempC = mos
                t.lastUpdatedAt = now
                telUpdated = true
            }

        case 0xF4:
            let mTemp = Int(s16LE(p, 0))
            if mTemp >= -40 && mTemp <= 220 {
                t.motorTempC = mTemp
                telUpdated = true
            }
            let soc = Int(p[3])
            if soc > 0 && soc <= 100 {
                t.batteryPercent = soc
                telUpdated = true
            } else if soc == 0 {
                t.batteryPercent = nil
            }
            if telUpdated { t.lastUpdatedAt = now }

        case 0x12:
            // Auto-readable motor/rated parameters: PolePairs (p[4]), RatedVoltage (p[10..11] / 10)
            var patch = ExternalControllerAutoParams()
            let poles = Int(p[4])
            if poles >= 2 && poles <= 64 {
                patch.motorPolePairs = poles
            }
            let ratedV = Double(u16LE(p, 10)) / 10.0
            if ratedV >= 24.0 && ratedV <= 125.0 {
                patch.ratedVoltageVolts = ratedV
            }
            autoUpdated = mergeAutoParams(patch, into: &t)

        case 0x18:
            // Auto-readable MaxLineCurr (p[2..3] / 4), BattRatedCap (p[8..9])
            var patch = ExternalControllerAutoParams()
            let maxLine = Double(u16LE(p, 2)) / 4.0
            if maxLine >= 10.0 && maxLine <= 650.0 {
                patch.maxLineCurrentAmps = maxLine
            }
            let capAh = Double(u16LE(p, 8))
            if capAh >= 5.0 && capAh <= 300.0 {
                patch.ratedBatteryCapacityAh = capAh
            }
            autoUpdated = mergeAutoParams(patch, into: &t)

        case 0x82:
            let fw = Int(p[9])
            if fw > 0 {
                var patch = ExternalControllerAutoParams()
                patch.firmwareVersion = "FW \(fw)"
                autoUpdated = mergeAutoParams(patch, into: &t)
            }

        case 0xA0:
            let part = sanitizeASCII(Array(p[2..<12]))
            if !part.isEmpty {
                modelPartA0 = part
                if let combined = combinedModelName() {
                    var patch = ExternalControllerAutoParams()
                    patch.controllerModel = combined
                    autoUpdated = mergeAutoParams(patch, into: &t)
                }
            }

        case 0xA6:
            let part = sanitizeASCII(Array(p[0..<10]))
            if !part.isEmpty {
                modelPartA6 = part
                if let combined = combinedModelName() {
                    var patch = ExternalControllerAutoParams()
                    patch.controllerModel = combined
                    autoUpdated = mergeAutoParams(patch, into: &t)
                }
            }

        case 0xD0:
            // Auto-readable tire geometry & ratio:
            // p[4]=WheelRatio (%), p[5]=WheelRadius (inch), p[7]=WheelWidth (mm), p[8..9]=RateRatio
            var patch = ExternalControllerAutoParams()
            let wheelRatio = Int(p[4])
            let wheelRadius = Int(p[5])
            let wheelWidth = Int(p[7])
            if let circ = Self.computeTireCircumferenceMeters(
                rimInches: wheelRadius,
                widthMm: wheelWidth,
                aspectRatioPercent: wheelRatio
            ) {
                patch.wheelCircumferenceMeters = circ
                patch.tireSpecText = "\(wheelWidth)/\(wheelRatio)-\(wheelRadius)"
            }
            // Only apply mid-drive gear ratio when motor is clearly non-hub (< 16 pole pairs)
            let effectivePoles = t.autoParams.motorPolePairs ?? config.motorPolePairs
            let rateRatioRaw = Int(u16LE(p, 8))
            if effectivePoles < 16 && rateRatioRaw >= 1000 && rateRatioRaw <= 20_000 {
                patch.gearRatio = Double(rateRatioRaw) / 1000.0
            }
            autoUpdated = mergeAutoParams(patch, into: &t)

        default:
            break
        }

        return (speedUpdated, telUpdated, autoUpdated)
    }

    // MARK: - Legacy Format Decoder (16-bit Sum, Big-Endian)

    private func decodeLegacyFrame(
        _ f: [UInt8],
        into t: inout ExternalControllerTelemetry,
        config: ExternalControllerConfig,
        now: Date,
        uptime: TimeInterval
    ) -> (speed: Bool, telemetry: Bool, autoParams: Bool) {
        let index = Int(f[1])
        var speedUpdated = false
        var telUpdated = false
        var autoUpdated = false

        switch index {
        case 0:
            t.gear = Int(f[4] & 0x03) + 1
            t.faultFlags = UInt16(f[8]) | (UInt16(f[9] & 0x7F) << 8)
            t.brakeActive = (f[9] & 0x80) != 0
            let rawRpm = Int(s16BE(f, 6))
            t.rawRpm = rawRpm
            let (rpm, kmh) = Self.computeSpeed(rawRpm: rawRpm, config: config)
            t.motorRpm = rpm
            t.speedKmh = kmh
            t.lastSpeedUpdatedAt = now
            t.lastSpeedUpdatedUptime = uptime
            t.lastUpdatedAt = now
            speedUpdated = true
            telUpdated = true

        case 1:
            let volts = Double(s16BE(f, 2)) / 10.0
            let amps = Double(s16BE(f, 4)) / 4.0
            if volts >= 15.0 && volts <= 135.0 {
                t.packVoltageVolts = volts
                telUpdated = true
            }
            if amps >= -350.0 && amps <= 650.0 {
                t.lineCurrentAmps = amps
                telUpdated = true
            }
            if let v = t.packVoltageVolts, let a = t.lineCurrentAmps {
                let watts = v * a
                t.powerWatts = watts
                if watts > t.peakPowerWatts { t.peakPowerWatts = watts }
                if watts < t.peakRegenWatts { t.peakRegenWatts = watts }
                telUpdated = true
            }
            if telUpdated { t.lastUpdatedAt = now }

        case 2:
            let rawA = (UInt32(f[2]) << 16) | (UInt32(f[3]) << 8) | UInt32(f[4])
            let rawC = (UInt32(f[9]) << 16) | (UInt32(f[10]) << 8) | UInt32(f[11])
            t.phaseACurrentAmps = 1.953125 * sqrt(Double(rawA))
            t.phaseCCurrentAmps = 1.953125 * sqrt(Double(rawC))
            t.lastUpdatedAt = now
            telUpdated = true

        case 4:
            let mos = Int(Int8(bitPattern: f[4]))
            if mos >= -40 && mos <= 160 {
                t.controllerTempC = mos
                t.lastUpdatedAt = now
                telUpdated = true
            }

        case 8:
            let poles = Int(f[10])
            if poles >= 2 && poles <= 64 {
                var patch = ExternalControllerAutoParams()
                patch.motorPolePairs = poles
                autoUpdated = mergeAutoParams(patch, into: &t)
            }

        case 10:
            let soc = Int(f[10])
            if soc > 0 && soc <= 100 {
                t.batteryPercent = soc
                t.lastUpdatedAt = now
                telUpdated = true
            } else if soc == 0 {
                t.batteryPercent = nil
            }

        case 13:
            let mTemp = Int(Int8(bitPattern: f[2]))
            if mTemp >= -40 && mTemp <= 220 {
                t.motorTempC = mTemp
                t.lastUpdatedAt = now
                telUpdated = true
            }
            let fw = Int(f[10])
            if fw > 0 {
                var patch = ExternalControllerAutoParams()
                patch.firmwareVersion = "FW \(fw)"
                autoUpdated = mergeAutoParams(patch, into: &t)
            }

        default:
            break
        }

        return (speedUpdated, telUpdated, autoUpdated)
    }

    // MARK: - Helpers

    private func mergeAutoParams(
        _ patch: ExternalControllerAutoParams,
        into telemetry: inout ExternalControllerTelemetry
    ) -> Bool {
        guard patch.hasAnyValue else { return false }
        let merged = telemetry.autoParams.merged(with: patch)
        if merged != telemetry.autoParams {
            telemetry.autoParams = merged
            return true
        }
        return false
    }

    private func combinedModelName() -> String? {
        let raw = ((modelPartA0 ?? "") + (modelPartA6 ?? "")).trimmingCharacters(in: .whitespacesAndNewlines)
        guard raw.count >= 3 else { return nil }
        return String(raw.prefix(20))
    }

    private func sanitizeASCII(_ bytes: [UInt8]) -> String {
        var chars: [Character] = []
        for b in bytes {
            if b == 0 { break }
            if b >= 0x20 && b <= 0x7E {
                chars.append(Character(UnicodeScalar(b)))
            }
        }
        return String(chars).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func u16LE(_ b: [UInt8], _ offset: Int) -> UInt16 {
        UInt16(b[offset]) | (UInt16(b[offset + 1]) << 8)
    }

    private func s16LE(_ b: [UInt8], _ offset: Int) -> Int16 {
        Int16(bitPattern: u16LE(b, offset))
    }

    private func u16BE(_ b: [UInt8], _ offset: Int) -> UInt16 {
        (UInt16(b[offset]) << 8) | UInt16(b[offset + 1])
    }

    private func s16BE(_ b: [UInt8], _ offset: Int) -> Int16 {
        Int16(bitPattern: u16BE(b, offset))
    }
}

/// Offline mock FarDriver controller frame builder & responder for unit tests / CI self-test.
public enum MockFarDriverFrameBuilder {
    /// Builds a valid 16-byte New-format (CRC-16) frame for a given register address in `flashReadAddr`.
    public static func buildNewFrame(address: UInt8, fillPayload: (inout [UInt8]) -> Void) -> Data {
        let index = FarDriverBLEConstants.flashReadAddr.firstIndex(of: address) ?? 0
        var frame = [UInt8](repeating: 0, count: 16)
        frame[0] = FarDriverBLEConstants.frameMagic
        frame[1] = 0x80 | UInt8(index & 0x3F)
        var payload = [UInt8](repeating: 0, count: 12)
        fillPayload(&payload)
        for i in 0..<12 { frame[2 + i] = payload[i] }
        let crc = FarDriverChecksum.computeNewFormatCRC(frame, length: 14)
        frame[14] = UInt8(crc & 0xFF)
        frame[15] = UInt8((crc >> 8) & 0xFF)
        return Data(frame)
    }

    /// Builds a valid 16-byte Legacy-format (16-bit big-endian sum) frame for a given index (`0...53`).
    public static func buildLegacyFrame(index: UInt8, fillFrame: (inout [UInt8]) -> Void) -> Data {
        var frame = [UInt8](repeating: 0, count: 16)
        frame[0] = FarDriverBLEConstants.frameMagic
        frame[1] = index & 0x7F
        fillFrame(&frame)
        let sum = FarDriverChecksum.computeLegacySum(frame, length: 14)
        frame[14] = UInt8((sum >> 8) & 0xFF)
        frame[15] = UInt8(sum & 0xFF)
        return Data(frame)
    }

    public static func newSpeedFrame(rawRpm: Int16, gear: Int = 2, brake: Bool = false) -> Data {
        buildNewFrame(address: 0xE2) { p in
            p[0] = UInt8((max(0, gear - 1) & 0x03) << 2)
            p[3] = brake ? 0x80 : 0x00
            let u = UInt16(bitPattern: rawRpm)
            p[6] = UInt8(u & 0xFF)
            p[7] = UInt8((u >> 8) & 0xFF)
        }
    }

    public static func newElectricalFrame(voltageVolts: Double, lineCurrentAmps: Double) -> Data {
        buildNewFrame(address: 0xE8) { p in
            let vRaw = UInt16(max(0, min(65535, Int((voltageVolts * 10.0).rounded()))))
            let aRaw = UInt16(bitPattern: Int16(max(-32768, min(32767, Int((lineCurrentAmps * 4.0).rounded())))))
            p[0] = UInt8(vRaw & 0xFF)
            p[1] = UInt8((vRaw >> 8) & 0xFF)
            p[4] = UInt8(aRaw & 0xFF)
            p[5] = UInt8((aRaw >> 8) & 0xFF)
        }
    }

    public static func newMotorParamsFrame(polePairs: Int, ratedVoltageVolts: Double = 72.0) -> Data {
        buildNewFrame(address: 0x12) { p in
            p[4] = UInt8(max(0, min(255, polePairs)))
            let rv = UInt16(max(0, min(65535, Int((ratedVoltageVolts * 10.0).rounded()))))
            p[10] = UInt8(rv & 0xFF)
            p[11] = UInt8((rv >> 8) & 0xFF)
        }
    }

    public static func newWheelParamsFrame(
        rimInches: Int,
        widthMm: Int,
        aspectRatioPercent: Int,
        rateRatio: Int = 1000
    ) -> Data {
        buildNewFrame(address: 0xD0) { p in
            p[4] = UInt8(max(0, min(255, aspectRatioPercent)))
            p[5] = UInt8(max(0, min(255, rimInches)))
            p[7] = UInt8(max(0, min(255, widthMm)))
            let rr = UInt16(max(0, min(65535, rateRatio)))
            p[8] = UInt8(rr & 0xFF)
            p[9] = UInt8((rr >> 8) & 0xFF)
        }
    }

    public static func newModelNameFrame(modelName: String) -> Data {
        buildNewFrame(address: 0xA0) { p in
            let bytes = Array(modelName.utf8.prefix(10))
            for (idx, b) in bytes.enumerated() {
                p[2 + idx] = b
            }
        }
    }

    public static func newSocAndMotorTempFrame(soc: Int, motorTempC: Int) -> Data {
        buildNewFrame(address: 0xF4) { p in
            let mt = UInt16(bitPattern: Int16(max(-40, min(220, motorTempC))))
            p[0] = UInt8(mt & 0xFF)
            p[1] = UInt8((mt >> 8) & 0xFF)
            p[3] = UInt8(max(0, min(100, soc)))
        }
    }

    public static func newMosTempFrame(mosTempC: Int) -> Data {
        buildNewFrame(address: 0xD6) { p in
            let t = UInt16(bitPattern: Int16(max(-40, min(160, mosTempC))))
            p[10] = UInt8(t & 0xFF)
            p[11] = UInt8((t >> 8) & 0xFF)
        }
    }
}
