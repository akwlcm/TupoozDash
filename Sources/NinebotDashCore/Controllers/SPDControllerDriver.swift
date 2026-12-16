// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Protocol constants for SPD (Hobbywing / 好盈科技 `HW_`) BLE motor controllers:
/// - Dedicated GATT Service `F1F0` (`0000F1F0-0000-1000-8000-00805F9B34FB`)
/// - Wire framing: `0A 55 | body... | CRC16_MODBUS_LE` (CRC computed over `body` after `0A 55`)
/// - Strictly read-only register & info queries (`cmd = 0x01` realtime, `cmd = 0x06` device info; never `0x03`/`0x08`).
public enum SPDBLEConstants {
    public static let primaryServiceUUID = "0000F1F0-0000-1000-8000-00805F9B34FB"

    /// Fallback pass-through GATT services; explicitly excludes Ninebot's Nordic UART (`6E400001`).
    public static let fallbackServiceUUIDs = [
        "0000FFE0-0000-1000-8000-00805F9B34FB",
        "0000FFF0-0000-1000-8000-00805F9B34FB",
        "0000FF00-0000-1000-8000-00805F9B34FB"
    ]

    public static let preferredNotifyUUIDs = [
        "0000F1F2-0000-1000-8000-00805F9B34FB",
        "0000F1F1-0000-1000-8000-00805F9B34FB",
        "0000FFE1-0000-1000-8000-00805F9B34FB",
        "0000FFF1-0000-1000-8000-00805F9B34FB",
        "0000FF01-0000-1000-8000-00805F9B34FB"
    ]

    public static let preferredWriteUUIDs = [
        "0000F1F1-0000-1000-8000-00805F9B34FB",
        "0000F1F2-0000-1000-8000-00805F9B34FB",
        "0000FFE2-0000-1000-8000-00805F9B34FB",
        "0000FFE1-0000-1000-8000-00805F9B34FB",
        "0000FFF2-0000-1000-8000-00805F9B34FB",
        "0000FF02-0000-1000-8000-00805F9B34FB"
    ]

    public static let headerByte0: UInt8 = 0x0A
    public static let headerByte1: UInt8 = 0x55
    public static let requestDirection: UInt8 = 0x01
    public static let replyDirection: UInt8 = 0x10

    public static let cmdReadRealtime: UInt8 = 0x01
    public static let cmdReadInfo: UInt8 = 0x06
    public static let cmdError05: UInt8 = 0x05
    public static let cmdErrorA5: UInt8 = 0xA5
    public static let cmdPasswordDeleteNotice: UInt8 = 0x0C

    public static let activePollIntervalSec: TimeInterval = 0.10
    public static let idlePollIntervalSec: TimeInterval = 0.25

    /// Strictly read-only core telemetry query (`01 01 02 01 06` -> `0A 55 01 01 02 01 06 38 6E`):
    /// reads `0x01..0x06` (RPM, speed km/h, bus V, bus A, phase A, MOS °C).
    public static let cmdRealtimeCore = Data([0x0A, 0x55, 0x01, 0x01, 0x02, 0x01, 0x06, 0x38, 0x6E])

    /// Strictly read-only motor temp & 32-bit fault bitmap query (`01 01 02 07 03` -> `0A 55 01 01 02 07 03 FB CD`).
    public static let cmdRealtimeFaultTemp = Data([0x0A, 0x55, 0x01, 0x01, 0x02, 0x07, 0x03, 0xFB, 0xCD])

    /// Strictly read-only mileage query (`01 01 02 0A 02` -> `0A 55 01 01 02 0A 02 3E 9D`).
    public static let cmdRealtimeMileage = Data([0x0A, 0x55, 0x01, 0x01, 0x02, 0x0A, 0x02, 0x3E, 0x9D])

    /// Strictly read-only vehicle status, gear & throttle query (`01 01 02 0C 03` -> `0A 55 01 01 02 0C 03 FC FD`).
    public static let cmdRealtimeStatusGear = Data([0x0A, 0x55, 0x01, 0x01, 0x02, 0x0C, 0x03, 0xFC, 0xFD])

    /// Strictly read-only controller model query (`01 06 0C 01` -> `0A 55 01 06 0C 01 25 19`).
    public static let cmdInfoModel = Data([0x0A, 0x55, 0x01, 0x06, 0x0C, 0x01, 0x25, 0x19])

    /// Strictly read-only software version query (`01 06 08 04` -> `0A 55 01 06 08 04 E7 DA`).
    public static let cmdInfoSoftVersion = Data([0x0A, 0x55, 0x01, 0x06, 0x08, 0x04, 0xE7, 0xDA])

    public static let knownNameKeywords: [String] = [
        "HW_", "HW-", "SPD-", "SPD_", "HOBBYWING", "好盈"
    ]

    public static let excludedNameKeywords: [String] = [
        "NINEBOT", "SEGWAY", "YUANQU", "FARDRIVER", "CONTROLDM",
        "LINGBO", "LBMC", "SUNIU", "速牛", "AUSI", "APT", "ANPEI", "安沛",
        "ANT@", "ANT-", "ANT_", "ANTBLE", "JK-", "JK_", "JBD", "DALY",
        "HBB", "LEDDMX", "APPLE", "AIRPOD", "HUAWEI", "HONOR"
    ]
}

/// CRC-16/MODBUS framing helpers for SPD `0A 55 | body... | CRC16_LE` packets.
public enum SPDChecksum {
    /// Standard reflected CRC-16/MODBUS (`init = 0xFFFF`, `poly = 0xA001`), computed over `bytes[offset ..< offset + length]`.
    public static func crc16Modbus(_ bytes: [UInt8], offset: Int = 0, length: Int? = nil) -> UInt16 {
        let len = length ?? max(0, bytes.count - offset)
        let end = min(bytes.count, offset + max(0, len))
        guard offset >= 0 && offset < end else { return 0xFFFF }
        var crc: UInt16 = 0xFFFF
        for i in offset..<end {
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

    public static func buildFrame(body: [UInt8]) -> Data {
        let crc = crc16Modbus(body, offset: 0, length: body.count)
        var raw: [UInt8] = [SPDBLEConstants.headerByte0, SPDBLEConstants.headerByte1]
        raw.append(contentsOf: body)
        raw.append(UInt8(crc & 0xFF))
        raw.append(UInt8((crc >> 8) & 0xFF))
        return Data(raw)
    }

    /// Validates an upstream controller reply (`0A 55 10 <cmd> <len> <payload[len]> <crcLo> <crcHi>`).
    public static func isValidReplyFrame(_ frame: [UInt8]) -> Bool {
        guard frame.count >= 8 else { return false }
        guard frame[0] == SPDBLEConstants.headerByte0,
              frame[1] == SPDBLEConstants.headerByte1,
              frame[2] == SPDBLEConstants.replyDirection else {
            return false
        }
        let len = Int(frame[4])
        guard len >= 1 && len <= 128 && frame.count == len + 7 else {
            return false
        }
        let expected = crc16Modbus(frame, offset: 2, length: frame.count - 4)
        let actual = UInt16(frame[frame.count - 2]) | (UInt16(frame[frame.count - 1]) << 8)
        return expected == actual
    }
}

/// Streaming frame reassembler for SPD `0A 55 10 <cmd> <len> ... <CRC16_LE>` notifications.
/// Uses exact length (`totalLen = len + 7`) plus CRC-16/MODBUS verification so split chunks, coalesced packets,
/// and embedded `0x0A 0x55` payload bytes never corrupt frame boundaries.
public final class SPDFrameAccumulator {
    private var buffer: [UInt8] = []
    private let maxBufferBytes: Int

    public init(maxBufferBytes: Int = 1024) {
        self.maxBufferBytes = max(128, maxBufferBytes)
    }

    public func reset() {
        buffer.removeAll(keepingCapacity: true)
    }

    public func feed(_ chunk: Data) -> (frames: [[UInt8]], droppedBytes: Int) {
        guard !chunk.isEmpty else { return ([], 0) }
        buffer.append(contentsOf: chunk)
        var dropped = 0
        if buffer.count > maxBufferBytes {
            let excess = buffer.count - maxBufferBytes
            buffer.removeFirst(excess)
            dropped += excess
        }

        var frames: [[UInt8]] = []
        var i = 0
        while buffer.count - i >= 8 {
            if buffer[i] == SPDBLEConstants.headerByte0 &&
                buffer[i + 1] == SPDBLEConstants.headerByte1 &&
                buffer[i + 2] == SPDBLEConstants.replyDirection {
                let len = Int(buffer[i + 4])
                if len >= 1 && len <= 128 {
                    let totalLen = len + 7
                    if buffer.count - i < totalLen {
                        break // wait for remaining bytes of split notification
                    }
                    let candidate = Array(buffer[i..<(i + totalLen)])
                    if SPDChecksum.isValidReplyFrame(candidate) {
                        frames.append(candidate)
                        i += totalLen
                        continue
                    }
                }
            }
            dropped += 1
            i += 1
        }

        if i > 0 {
            buffer.removeFirst(i)
        }
        if buffer.count < 8 {
            if let sync = buffer.firstIndex(of: SPDBLEConstants.headerByte0) {
                if sync > 0 {
                    dropped += sync
                    buffer.removeFirst(sync)
                }
            } else if !buffer.isEmpty {
                dropped += buffer.count
                buffer.removeAll(keepingCapacity: true)
            }
        }
        return (frames, dropped)
    }
}

/// Strictly read-only `ExternalControllerDriver` for SPD (Hobbywing / 好盈科技 `HW_`) BLE motor controllers.
public final class SPDControllerDriver: ExternalControllerDriver {
    public let kind: ExternalControllerKind = .spd

    public static let bleProfileStatic = ControllerBLEProfile(
        preferredServiceUUIDs: [SPDBLEConstants.primaryServiceUUID],
        fallbackServiceUUIDs: SPDBLEConstants.fallbackServiceUUIDs,
        preferredNotifyUUIDs: SPDBLEConstants.preferredNotifyUUIDs,
        preferredWriteUUIDs: SPDBLEConstants.preferredWriteUUIDs,
        nameHintPrefixes: ["HW_", "SPD"],
        skipMtuRequest: true,
        usesRandomAddressPerBoot: true,
        allowAnyNotifyCharacteristicFallback: true
    )

    public var bleProfile: ControllerBLEProfile { Self.bleProfileStatic }
    public var preferredTickIntervalSec: TimeInterval { 0.05 }
    public var extraHandshakeGraceSec: TimeInterval { 2.0 }
    public var supportsWriteModeAutoFlip: Bool { true }

    private static let pollRotation: [Data] = [
        SPDBLEConstants.cmdRealtimeCore,
        SPDBLEConstants.cmdRealtimeStatusGear,
        SPDBLEConstants.cmdRealtimeCore,
        SPDBLEConstants.cmdRealtimeFaultTemp
    ]

    private let accumulator = SPDFrameAccumulator()
    private var pollCursor: Int = 0
    private var lastControllerSpeedKmh: Int?
    private var cachedMotorTempC: Int?
    private var cachedGear: Int?
    private var cachedBrakeActive: Bool = false
    private var cachedFaultFlags: UInt16 = 0
    private var lastDetectedLabel: String?

    public init() {}

    public func reset() {
        accumulator.reset()
        pollCursor = 0
        lastControllerSpeedKmh = nil
        cachedMotorTempC = nil
        cachedGear = nil
        cachedBrakeActive = false
        cachedFaultFlags = 0
        lastDetectedLabel = nil
    }

    public static func looksLikeSPDDeviceName(_ rawName: String) -> Bool {
        let upper = rawName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !upper.isEmpty else { return false }
        if SPDBLEConstants.excludedNameKeywords.contains(where: { upper.contains($0) }) {
            return false
        }
        if SPDBLEConstants.knownNameKeywords.contains(where: { upper.contains($0) }) {
            return true
        }
        var tokens: [String] = []
        var cur = ""
        for scalar in upper.unicodeScalars {
            let isAlnum = (scalar.value >= 48 && scalar.value <= 57) || (scalar.value >= 65 && scalar.value <= 90)
            if isAlnum {
                cur.unicodeScalars.append(scalar)
            } else if !cur.isEmpty {
                tokens.append(cur)
                cur.removeAll(keepingCapacity: true)
            }
        }
        if !cur.isEmpty { tokens.append(cur) }
        if tokens.contains("SPD") || tokens.first?.hasPrefix("SPD") == true {
            return true
        }
        return false
    }

    public func matchesDiscoveredDevice(_ device: BLEDiscoveredDevice) -> Bool {
        if device.isNinebotCandidate {
            return false
        }
        let rawName = (device.nameSource == .placeholder) ? "" : device.name
        let upperName = rawName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if !upperName.isEmpty {
            if SPDBLEConstants.excludedNameKeywords.contains(where: { upperName.contains($0) }) {
                return false
            }
            if Self.looksLikeSPDDeviceName(rawName) {
                return true
            }
        }
        let upperUUIDs = device.advertisedServiceUUIDs.map { $0.uppercased() }
        if upperUUIDs.contains(where: { $0 == SPDBLEConstants.primaryServiceUUID || $0 == "F1F0" }) {
            return true
        }
        return false
    }

    /// Computes mechanical RPM and road speed (km/h):
    /// - Uses SPD's native speed register (`0x02`, scaled by `speedCalibrationFactor`) by default so both
    ///   hub-motor and high-RPM mid-drive scooters read accurately out of the box.
    /// - Automatically falls back to RPM-derived speed when the user manually overrides wheel circumference / gear ratio
    ///   or when the controller's internal speed table is unconfigured (`0x02 == 0` while `|RPM| >= 60`).
    public static func computeSpeed(
        rawRpm: Int,
        controllerSpeedKmh: Int?,
        config: ExternalControllerConfig
    ) -> (motorRpm: Double, speedKmh: Double) {
        let motorRpm = Double(abs(rawRpm))
        let wheelRpm = motorRpm / max(0.2, config.gearRatio)
        let rpmSpeedKmh = max(0.0, (wheelRpm * config.wheelCircumferenceMeters * 60.0 / 1000.0) * config.speedCalibrationFactor)

        let manualGeometry = config.manualOverrideWheelCircumference || config.manualOverrideGearRatio
        if !manualGeometry, let ctrlKmh = controllerSpeedKmh, ctrlKmh >= 0 {
            if ctrlKmh > 0 || abs(rawRpm) < 60 {
                return (motorRpm, max(0.0, Double(ctrlKmh) * config.speedCalibrationFactor))
            }
        }
        return (motorRpm, rpmSpeedKmh)
    }

    public func recomputeDerivedMetrics(
        into telemetry: inout ExternalControllerTelemetry,
        config: ExternalControllerConfig
    ) {
        if let raw = telemetry.rawRpm {
            let (rpm, kmh) = Self.computeSpeed(
                rawRpm: raw,
                controllerSpeedKmh: lastControllerSpeedKmh,
                config: config
            )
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

    public func initialReadOnlyFrames(config: ExternalControllerConfig) -> [ControllerOutboundFrame] {
        [
            ControllerOutboundFrame(data: SPDBLEConstants.cmdInfoModel, delayAfterMs: 120),
            ControllerOutboundFrame(data: SPDBLEConstants.cmdInfoSoftVersion, delayAfterMs: 120),
            ControllerOutboundFrame(data: SPDBLEConstants.cmdRealtimeCore, delayAfterMs: 0)
        ]
    }

    public func makeReadOnlyKeepaliveIfNeeded(
        uptime: TimeInterval,
        connectedAtUptime: TimeInterval,
        lastValidFrameUptime: TimeInterval?,
        lastKeepaliveUptime: TimeInterval?
    ) -> Data? {
        if let lastTx = lastKeepaliveUptime, (uptime - lastTx) < (SPDBLEConstants.activePollIntervalSec - 0.01) {
            return nil
        }
        return SPDBLEConstants.cmdRealtimeCore
    }

    public func nextReadOnlyFrames(
        uptime: TimeInterval,
        connectedAtUptime: TimeInterval,
        lastValidFrameUptime: TimeInterval?,
        lastWriteUptime: TimeInterval?,
        currentTelemetry: ExternalControllerTelemetry,
        config: ExternalControllerConfig
    ) -> ControllerTickPlan {
        if connectedAtUptime > 0 && (uptime - connectedAtUptime) < 0.25 {
            return .none
        }
        let lowSpeed = (lastValidFrameUptime != nil) && ((currentTelemetry.speedKmh ?? 0.0) < 3.0)
        let interval = lowSpeed ? SPDBLEConstants.idlePollIntervalSec : SPDBLEConstants.activePollIntervalSec
        if let lastTx = lastWriteUptime, (uptime - lastTx) < (interval - 0.01) {
            return .none
        }
        let pkt = Self.pollRotation[pollCursor % Self.pollRotation.count]
        pollCursor = (pollCursor + 1) % Self.pollRotation.count
        return ControllerTickPlan(frames: [ControllerOutboundFrame(data: pkt, delayAfterMs: 0)])
    }

    public func ingestNotification(
        _ chunk: Data,
        into telemetry: inout ExternalControllerTelemetry,
        config: ExternalControllerConfig,
        now: Date,
        uptime: TimeInterval
    ) -> ControllerDecodeResult {
        let (frames, dropped) = accumulator.feed(chunk)
        guard !frames.isEmpty else {
            return ControllerDecodeResult(validFrames: 0, droppedBytes: dropped)
        }

        let label = "SPD(0A55)"
        var validCount = 0
        var speedUpdated = false
        var telUpdated = false
        var autoUpdated = false
        var diagMsg: String?

        for frame in frames {
            let cmd = frame[3]
            if cmd == SPDBLEConstants.cmdError05 ||
                cmd == SPDBLEConstants.cmdErrorA5 ||
                cmd == SPDBLEConstants.cmdPasswordDeleteNotice {
                continue
            }

            let featureId = frame[5]
            let content = Array(frame[6..<(frame.count - 2)])

            switch cmd {
            case SPDBLEConstants.cmdReadInfo:
                if featureId == 0x01, let model = Self.formatControllerModel(content) {
                    validCount += 1
                    let merged = telemetry.autoParams.merged(with: ExternalControllerAutoParams(controllerModel: model))
                    if merged != telemetry.autoParams {
                        telemetry.autoParams = merged
                        autoUpdated = true
                    }
                } else if featureId == 0x04, let fw = Self.sanitizeASCII(content), !fw.isEmpty {
                    validCount += 1
                    let merged = telemetry.autoParams.merged(with: ExternalControllerAutoParams(firmwareVersion: fw))
                    if merged != telemetry.autoParams {
                        telemetry.autoParams = merged
                        autoUpdated = true
                    }
                }

            case SPDBLEConstants.cmdReadRealtime:
                let regCount = content.count / 2
                guard regCount >= 1 else { continue }

                if featureId == 0x01 && regCount >= 6 {
                    let rawRpm = Int(Self.s16LE(content, 0))
                    let ctrlSpeedKmh = Int(Self.u16LE(content, 2))
                    let voltageVolts = Double(Self.u16LE(content, 4)) / 10.0
                    let busCurrentAmps = Double(Self.s16LE(content, 6)) / 10.0
                    let phaseCurrentAmps = Double(Self.u16LE(content, 8)) / 10.0
                    let mosTempC = Int(Self.s16LE(content, 10))

                    guard voltageVolts >= 10.0 && voltageVolts <= 320.0,
                          abs(busCurrentAmps) <= 1500.0,
                          abs(rawRpm) <= 25_000,
                          ctrlSpeedKmh <= 300,
                          mosTempC >= -50 && mosTempC <= 220 else {
                        continue
                    }

                    validCount += 1
                    lastControllerSpeedKmh = ctrlSpeedKmh
                    telemetry.detectedProtocolLabel = label

                    telemetry.packVoltageVolts = voltageVolts
                    telemetry.lineCurrentAmps = busCurrentAmps
                    let watts = voltageVolts * busCurrentAmps
                    telemetry.powerWatts = watts
                    if watts > telemetry.peakPowerWatts { telemetry.peakPowerWatts = watts }
                    if watts < telemetry.peakRegenWatts { telemetry.peakRegenWatts = watts }

                    telemetry.rawRpm = rawRpm
                    let (rpm, kmh) = Self.computeSpeed(
                        rawRpm: rawRpm,
                        controllerSpeedKmh: ctrlSpeedKmh,
                        config: config
                    )
                    telemetry.motorRpm = rpm
                    telemetry.speedKmh = kmh
                    telemetry.lastSpeedUpdatedAt = now
                    telemetry.lastSpeedUpdatedUptime = uptime

                    telemetry.controllerTempC = mosTempC
                    if phaseCurrentAmps <= 3200.0 {
                        telemetry.phaseACurrentAmps = phaseCurrentAmps
                    }
                    if let mt = cachedMotorTempC {
                        telemetry.motorTempC = mt
                    }
                    if let g = cachedGear {
                        telemetry.gear = g
                    }
                    telemetry.brakeActive = cachedBrakeActive
                    telemetry.faultFlags = cachedFaultFlags
                    telemetry.lastUpdatedAt = now

                    speedUpdated = true
                    telUpdated = true
                } else if featureId == 0x07 && regCount >= 3 {
                    let motorTempC = Int(Self.s16LE(content, 0))
                    let faultLo = Self.u16LE(content, 2)
                    let faultHi = Self.u16LE(content, 4)
                    validCount += 1
                    if motorTempC >= -50 && motorTempC <= 260 {
                        cachedMotorTempC = motorTempC
                        telemetry.motorTempC = motorTempC
                    }
                    let foldedFault: UInt16 = (faultHi != 0) ? (faultLo | 0x8000) : faultLo
                    cachedFaultFlags = foldedFault
                    telemetry.faultFlags = foldedFault
                    telemetry.lastUpdatedAt = now
                    telUpdated = true
                } else if featureId == 0x0C && regCount >= 3 {
                    let statusBits = Self.u16LE(content, 0)
                    let gearVal = Int(Self.u16LE(content, 2))
                    validCount += 1
                    // In `pages/index/index.js`: `_n = _r.toString(2).padStart(16, "0")`, `ebs = _n[11]` -> bit 4
                    let ebsActive = (statusBits & (1 << 4)) != 0
                    cachedBrakeActive = ebsActive
                    telemetry.brakeActive = ebsActive
                    if gearVal >= 0 && gearVal <= 15 {
                        cachedGear = gearVal
                        telemetry.gear = gearVal
                    }
                    telemetry.lastUpdatedAt = now
                    telUpdated = true
                } else if featureId == 0x0A && regCount >= 2 {
                    validCount += 1
                }

            default:
                break
            }
        }

        if telUpdated && lastDetectedLabel != label {
            lastDetectedLabel = label
            diagMsg = "SPD 协议已锁定：\(label)"
        }

        return ControllerDecodeResult(
            validFrames: validCount,
            droppedBytes: dropped,
            speedUpdated: speedUpdated,
            telemetryUpdated: telUpdated,
            autoParamsUpdated: autoUpdated,
            protocolLabel: telUpdated ? label : nil,
            diagnosticMessage: diagMsg
        )
    }

    private static func u16LE(_ b: [UInt8], _ offset: Int) -> UInt16 {
        UInt16(b[offset]) | (UInt16(b[offset + 1]) << 8)
    }

    private static func s16LE(_ b: [UInt8], _ offset: Int) -> Int16 {
        Int16(bitPattern: u16LE(b, offset))
    }

    private static func sanitizeASCII(_ bytes: [UInt8]) -> String? {
        var chars: [Character] = []
        for b in bytes {
            if b == 0 { break }
            if b >= 0x20 && b <= 0x7E {
                chars.append(Character(UnicodeScalar(b)))
            }
        }
        let s = String(chars).trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? nil : s
    }

    /// Formats 12-byte SPD controller model payload per `pages/info/index.js` (`splice(3,0,'-'); splice(11,0,'-')`).
    private static func formatControllerModel(_ bytes: [UInt8]) -> String? {
        var printable: [UInt8] = []
        for b in bytes {
            if b == 0 { break }
            if b >= 0x20 && b <= 0x7E {
                printable.append(b)
            }
        }
        guard printable.count >= 3 else { return nil }
        if printable.count >= 11 && !printable.contains(0x2D) {
            printable.insert(0x2D, at: 3)
            if printable.count >= 11 {
                printable.insert(0x2D, at: 11)
            }
        }
        let s = String(decoding: printable, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return s.count >= 3 ? String(s.prefix(24)) : nil
    }
}

/// Offline mock SPD reply builders (`0A 55 10 ...`) for unit tests and preview self-tests.
public enum MockSPDFrameBuilder {
    public static func buildRealtimeReply(startFeatureId: UInt8, registerValues: [UInt16]) -> Data {
        var body: [UInt8] = [
            SPDBLEConstants.replyDirection,
            SPDBLEConstants.cmdReadRealtime,
            UInt8((1 + registerValues.count * 2) & 0xFF),
            startFeatureId
        ]
        for word in registerValues {
            body.append(UInt8(word & 0xFF))
            body.append(UInt8((word >> 8) & 0xFF))
        }
        return SPDChecksum.buildFrame(body: body)
    }

    public static func buildCoreRealtimeReply(
        rpm: Int,
        speedKmh: Int,
        voltageVolts: Double,
        busCurrentAmps: Double,
        phaseCurrentAmps: Double,
        mosTempC: Int
    ) -> Data {
        let rpmU = UInt16(bitPattern: Int16(max(-32768, min(32767, rpm))))
        let spdU = UInt16(max(0, min(65535, speedKmh)))
        let voltU = UInt16(max(0, min(65535, Int((voltageVolts * 10.0).rounded()))))
        let busU = UInt16(bitPattern: Int16(max(-32768, min(32767, Int((busCurrentAmps * 10.0).rounded())))))
        let phaseU = UInt16(max(0, min(65535, Int((phaseCurrentAmps * 10.0).rounded()))))
        let mosU = UInt16(bitPattern: Int16(max(-32768, min(32767, mosTempC))))
        return buildRealtimeReply(
            startFeatureId: 0x01,
            registerValues: [rpmU, spdU, voltU, busU, phaseU, mosU]
        )
    }

    public static func buildFaultTempReply(motorTempC: Int, faultBits32: UInt32 = 0) -> Data {
        let motU = UInt16(bitPattern: Int16(max(-32768, min(32767, motorTempC))))
        let faultLo = UInt16(faultBits32 & 0xFFFF)
        let faultHi = UInt16((faultBits32 >> 16) & 0xFFFF)
        return buildRealtimeReply(startFeatureId: 0x07, registerValues: [motU, faultLo, faultHi])
    }

    public static func buildStatusGearReply(statusBits: UInt16 = 0x0001, gear: Int = 2, throttlePercent: Int = 30) -> Data {
        let gearU = UInt16(max(0, min(15, gear)))
        let thrU = UInt16(max(0, min(100, throttlePercent)))
        return buildRealtimeReply(startFeatureId: 0x0C, registerValues: [statusBits, gearU, thrU])
    }

    public static func buildInfoReply(featureId: UInt8, asciiText: String) -> Data {
        let ascii = Array(asciiText.utf8)
        var body: [UInt8] = [
            SPDBLEConstants.replyDirection,
            SPDBLEConstants.cmdReadInfo,
            UInt8((1 + ascii.count) & 0xFF),
            featureId
        ]
        body.append(contentsOf: ascii)
        return SPDChecksum.buildFrame(body: body)
    }
}
