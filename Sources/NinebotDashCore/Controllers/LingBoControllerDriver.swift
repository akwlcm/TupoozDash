// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Protocol constants for LingBo (LBMC / GoldenMotor) BLE motor controllers (`AA 55` binary framing).
public enum LingBoBLEConstants {
    public static let primaryServiceUUID = "0000FFF0-0000-1000-8000-00805F9B34FB"
    public static let primaryNotifyUUID = "0000FFF1-0000-1000-8000-00805F9B34FB"
    public static let primaryWriteUUID = "0000FFF2-0000-1000-8000-00805F9B34FB"

    /// Optional AT service used for pre-subscribe bonding password (`AT+BOND=<6 digits>\r\n`).
    public static let atBondServiceUUID = "0000FFC0-0000-1000-8000-00805F9B34FB"

    /// Explicitly excludes Ninebot's Nordic UART (`6E400001`) so the controller channel can never write to a Ninebot vehicle.
    public static let fallbackServiceUUIDs = [
        "0000FFE0-0000-1000-8000-00805F9B34FB",
        "FE400001-B5A3-F393-E0A9-E50E24DCCA9E"
    ]
    public static let fallbackNotifyUUIDs = [
        "0000FFE1-0000-1000-8000-00805F9B34FB",
        "FE400003-B5A3-F393-E0A9-E50E24DCCA9E"
    ]
    public static let fallbackWriteUUIDs = [
        "0000FFE2-0000-1000-8000-00805F9B34FB",
        "0000FFE1-0000-1000-8000-00805F9B34FB",
        "FE400002-B5A3-F393-E0A9-E50E24DCCA9E"
    ]

    public static let headerByte0: UInt8 = 0xAA
    public static let headerByte1: UInt8 = 0x55
    public static let defaultIBase: Int = 512

    /// Read parameter slot (`AA 55 06 10 B0 B1 B2 B3 DB`) — sent once after connect.
    public static let readParamSlotPacket = Data([0xAA, 0x55, 0x06, 0x10, 0xB0, 0xB1, 0xB2, 0xB3, 0xDB])
    /// Read motor coefficients (`AA 55 02 20 21`) — fetches `iBase` for exact phase current scaling.
    public static let readMotorCoeffPacket = Data([0xAA, 0x55, 0x02, 0x20, 0x21])
    /// Read realtime telemetry (`AA 55 02 22 23`) — polled at 100 ms (300 ms when < 3 km/h).
    public static let readRealtimePacket = Data([0xAA, 0x55, 0x02, 0x22, 0x23])

    public static let knownNameKeywords: [String] = [
        "LINGBO", "LBMC", "LB-", "LB_", "凌博", "GOLDENMOTOR"
    ]

    public static let excludedNameKeywords: [String] = [
        "NINEBOT", "SEGWAY", "YUANQU", "FARDRIVER", "CONTROLDM",
        "SUNIU", "速牛", "HW_", "HOBBYWING", "好盈", "AUSI", "APT", "ANPEI", "ANT@", "ANT-", "ANT_", "JK-", "JK_", "JBD", "DALY", "HBB", "LEDDMX"
    ]

    /// Builds `AT+BOND=<6 digits>\r\n` payload ONLY when `password` is an exact 6-digit ASCII string.
    public static func makeBondPayload(password: String) -> Data? {
        let trimmed = password.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count == 6, trimmed.allSatisfy({ $0 >= "0" && $0 <= "9" }) else { return nil }
        return "AT+BOND=\(trimmed)\r\n".data(using: .ascii)
    }
}

/// Frame checksum & framing utilities for LingBo `AA 55 | len | cmd/status | data... | sum8` packets.
public enum LingBoChecksum {
    public static func computeSum8(_ bytes: [UInt8], length: Int) -> UInt8 {
        let n = min(length, bytes.count)
        var sum: UInt32 = 0
        for i in 0..<n {
            sum &+= UInt32(bytes[i])
        }
        return UInt8(sum & 0xFF)
    }

    public static func isValidFrame(_ frame: [UInt8]) -> Bool {
        guard frame.count >= 5,
              frame[0] == LingBoBLEConstants.headerByte0,
              frame[1] == LingBoBLEConstants.headerByte1 else {
            return false
        }
        let len = Int(frame[2])
        guard len >= 2, len <= 128, frame.count == len + 3 else {
            return false
        }
        let expected = computeSum8(frame, length: frame.count - 1)
        return frame[frame.count - 1] == expected
    }
}

/// Resynchronizing byte-stream frame extractor for variable-length LingBo `AA 55` frames.
public final class LingBoFrameAccumulator {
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
        if buffer.count > maxBufferBytes {
            buffer.removeFirst(buffer.count - maxBufferBytes)
        }

        var frames: [[UInt8]] = []
        var dropped = 0
        var i = 0
        while buffer.count - i >= 5 {
            if buffer[i] == LingBoBLEConstants.headerByte0 && buffer[i + 1] == LingBoBLEConstants.headerByte1 {
                let len = Int(buffer[i + 2])
                if len >= 2 && len <= 128 {
                    let totalLen = len + 3
                    if buffer.count - i < totalLen {
                        break // Wait for more BLE bytes
                    }
                    let candidate = Array(buffer[i..<(i + totalLen)])
                    if LingBoChecksum.isValidFrame(candidate) {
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
        // Trim leading garbage when remaining tail < 5 bytes and does not start with 0xAA
        if let syncIdx = buffer.firstIndex(of: LingBoBLEConstants.headerByte0) {
            if syncIdx > 0 {
                dropped += syncIdx
                buffer.removeFirst(syncIdx)
            }
        } else if !buffer.isEmpty {
            dropped += buffer.count
            buffer.removeAll(keepingCapacity: true)
        }

        return (frames, dropped)
    }
}

/// Strictly read-only `ExternalControllerDriver` for LingBo (LBMC) motor controllers.
public final class LingBoControllerDriver: ExternalControllerDriver {
    public let kind: ExternalControllerKind = .lingbo
    public let preferredTickIntervalSec: TimeInterval = 0.1
    public let extraHandshakeGraceSec: TimeInterval = 2.0
    public let supportsWriteModeAutoFlip: Bool = true

    public static let bleProfileStatic = ControllerBLEProfile(
        preferredServiceUUIDs: [LingBoBLEConstants.primaryServiceUUID],
        fallbackServiceUUIDs: LingBoBLEConstants.fallbackServiceUUIDs,
        preferredNotifyUUIDs: [LingBoBLEConstants.primaryNotifyUUID] + LingBoBLEConstants.fallbackNotifyUUIDs,
        preferredWriteUUIDs: [LingBoBLEConstants.primaryWriteUUID] + LingBoBLEConstants.fallbackWriteUUIDs,
        nameHintPrefixes: LingBoBLEConstants.knownNameKeywords,
        skipMtuRequest: true,
        usesRandomAddressPerBoot: true,
        allowAnyNotifyCharacteristicFallback: true
    )

    public var bleProfile: ControllerBLEProfile { Self.bleProfileStatic }

    private let accumulator = LingBoFrameAccumulator()
    private var motorIBase: Int = LingBoBLEConstants.defaultIBase
    private var hasMotorCoeffs = false
    private var coeffRetriesSent = 0
    private var lastCoeffRequestUptime: TimeInterval = 0
    private var lastDetectedLabel: String?

    public init() {}

    public func reset() {
        accumulator.reset()
        motorIBase = LingBoBLEConstants.defaultIBase
        hasMotorCoeffs = false
        coeffRetriesSent = 0
        lastCoeffRequestUptime = 0
        lastDetectedLabel = nil
    }

    public func bleProfile(for config: ExternalControllerConfig) -> ControllerBLEProfile {
        guard let bondPayload = LingBoBLEConstants.makeBondPayload(password: config.lingboBondPassword) else {
            return Self.bleProfileStatic
        }
        return ControllerBLEProfile(
            preferredServiceUUIDs: Self.bleProfileStatic.preferredServiceUUIDs,
            fallbackServiceUUIDs: Self.bleProfileStatic.fallbackServiceUUIDs,
            preferredNotifyUUIDs: Self.bleProfileStatic.preferredNotifyUUIDs,
            preferredWriteUUIDs: Self.bleProfileStatic.preferredWriteUUIDs,
            nameHintPrefixes: Self.bleProfileStatic.nameHintPrefixes,
            skipMtuRequest: Self.bleProfileStatic.skipMtuRequest,
            usesRandomAddressPerBoot: Self.bleProfileStatic.usesRandomAddressPerBoot,
            allowAnyNotifyCharacteristicFallback: Self.bleProfileStatic.allowAnyNotifyCharacteristicFallback,
            auxiliaryWriteServiceUUIDs: [LingBoBLEConstants.atBondServiceUUID],
            preSubscribeAuxiliaryPayload: bondPayload,
            preSubscribeDelayMs: 120
        )
    }

    public func matchesDiscoveredDevice(_ device: BLEDiscoveredDevice) -> Bool {
        if device.isNinebotCandidate {
            return false
        }
        let upperName = device.name.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !upperName.isEmpty else { return false }
        if LingBoBLEConstants.excludedNameKeywords.contains(where: { upperName.contains($0) }) {
            return false
        }
        return LingBoBLEConstants.knownNameKeywords.contains(where: { upperName.contains($0) })
    }

    /// Computes mechanical RPM and road speed (km/h) from LingBo's direct mechanical RPM.
    /// Negative RPM (reverse / reversed hall phase) displays positive speed magnitude.
    public static func computeSpeed(rawRpm: Int, config: ExternalControllerConfig) -> (motorRpm: Double, speedKmh: Double) {
        let motorRpm = Double(abs(rawRpm))
        let wheelRpm = motorRpm / max(0.2, config.gearRatio)
        let speedKmh = (wheelRpm * config.wheelCircumferenceMeters * 60.0 / 1000.0) * config.speedCalibrationFactor
        return (motorRpm, max(0.0, speedKmh))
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

    public func initialReadOnlyFrames(config: ExternalControllerConfig) -> [ControllerOutboundFrame] {
        [
            ControllerOutboundFrame(data: LingBoBLEConstants.readParamSlotPacket, delayAfterMs: 80),
            ControllerOutboundFrame(data: LingBoBLEConstants.readMotorCoeffPacket, delayAfterMs: 80),
            ControllerOutboundFrame(data: LingBoBLEConstants.readRealtimePacket, delayAfterMs: 0)
        ]
    }

    public func makeReadOnlyKeepaliveIfNeeded(
        uptime: TimeInterval,
        connectedAtUptime: TimeInterval,
        lastValidFrameUptime: TimeInterval?,
        lastKeepaliveUptime: TimeInterval?
    ) -> Data? {
        if let lastTx = lastKeepaliveUptime, (uptime - lastTx) < 0.09 {
            return nil
        }
        return LingBoBLEConstants.readRealtimePacket
    }

    public func nextReadOnlyFrames(
        uptime: TimeInterval,
        connectedAtUptime: TimeInterval,
        lastValidFrameUptime: TimeInterval?,
        lastWriteUptime: TimeInterval?,
        currentTelemetry: ExternalControllerTelemetry,
        config: ExternalControllerConfig
    ) -> ControllerTickPlan {
        // Retry reading motor coefficients (0x20) up to 2 times until received so phase current scaling uses real iBase.
        if !hasMotorCoeffs && coeffRetriesSent < 2 && connectedAtUptime > 0 {
            let ref = max(connectedAtUptime, lastCoeffRequestUptime)
            if (uptime - ref) >= 1.2 {
                coeffRetriesSent += 1
                lastCoeffRequestUptime = uptime
                return ControllerTickPlan(frames: [
                    ControllerOutboundFrame(data: LingBoBLEConstants.readMotorCoeffPacket, delayAfterMs: 60),
                    ControllerOutboundFrame(data: LingBoBLEConstants.readRealtimePacket, delayAfterMs: 0)
                ])
            }
        }

        // Adaptive realtime poll cadence: 100 ms while moving, 300 ms when idle / < 3 km/h.
        let lowSpeed = (lastValidFrameUptime != nil) && ((currentTelemetry.speedKmh ?? 0.0) < 3.0)
        let pollInterval: TimeInterval = lowSpeed ? 0.30 : 0.10
        if let lastTx = lastWriteUptime, (uptime - lastTx) < (pollInterval - 0.015) {
            return .none
        }
        return ControllerTickPlan(frames: [
            ControllerOutboundFrame(data: LingBoBLEConstants.readRealtimePacket, delayAfterMs: 0)
        ])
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

        var validCount = 0
        var speedUpdated = false
        var telUpdated = false
        var activeProtoLabel: String?
        var diagMsg: String?

        for frame in frames {
            let status = frame[3]
            // Bit7 = error/discard, Bit6 = reply flag (must be 1)
            if (status & 0x80) != 0 || (status & 0x40) == 0 {
                continue
            }
            let cmd = status & 0x3F
            let payload = Array(frame[4..<(frame.count - 1)])

            switch cmd {
            case 0x10:
                validCount += 1

            case 0x20:
                guard payload.count >= 11 else { continue }
                validCount += 1
                let leIBase = abs(Int(s16LE(payload, 0)))
                let leVBase = abs(Int(s16LE(payload, 2)))
                let beIBase = abs(Int(s16BE(payload, 0)))
                let beVBase = abs(Int(s16BE(payload, 2)))
                let lePlausible = (1...8192).contains(leIBase) && (0...19999).contains(leVBase)
                let bePlausible = (1...8192).contains(beIBase) && (1...19999).contains(beVBase)
                let chosenIBase = (!lePlausible && bePlausible) ? beIBase : leIBase
                if chosenIBase > 0 && chosenIBase <= 8192 {
                    motorIBase = chosenIBase
                    if !hasMotorCoeffs {
                        hasMotorCoeffs = true
                        diagMsg = "凌博电机系数已读取（iBase=\(motorIBase)）"
                    }
                }

            case 0x22:
                guard payload.count >= 18 else { continue }
                validCount += 1
                let isLongFrame = payload.count >= 22
                let label = isLongFrame ? "凌博(AA55 长帧)" : "凌博(AA55 短帧)"
                activeProtoLabel = label
                telemetry.detectedProtocolLabel = label

                let rawRpm = Int(s16LE(payload, 0))
                telemetry.rawRpm = rawRpm
                let (rpm, kmh) = Self.computeSpeed(rawRpm: rawRpm, config: config)
                telemetry.motorRpm = rpm
                telemetry.speedKmh = kmh
                telemetry.lastSpeedUpdatedAt = now
                telemetry.lastSpeedUpdatedUptime = uptime
                speedUpdated = true

                let phaseSq = u32LE(payload, 2)
                let phaseAmps = sqrt(Double(phaseSq)) * Double(motorIBase) / 1024.0
                if phaseAmps.isFinite && phaseAmps >= 0 && phaseAmps <= 3200.0 {
                    telemetry.phaseACurrentAmps = phaseAmps
                } else {
                    telemetry.phaseACurrentAmps = nil
                }

                // Never mix stale voltage/current/temps/gear from earlier frames into a fresh sample timestamp.
                let voltsRaw = Double(u16LE(payload, 6)) / 100.0
                let ampsRaw = Double(s16LE(payload, 8)) / 50.0
                let validVolts: Double? = (voltsRaw >= 15.0 && voltsRaw <= 150.0) ? voltsRaw : nil
                let validAmps: Double? = (ampsRaw >= -350.0 && ampsRaw <= 650.0) ? ampsRaw : nil
                telemetry.packVoltageVolts = validVolts
                telemetry.lineCurrentAmps = validAmps
                if let v = validVolts, let a = validAmps {
                    let watts = v * a
                    telemetry.powerWatts = watts
                    if watts > telemetry.peakPowerWatts { telemetry.peakPowerWatts = watts }
                    if watts < telemetry.peakRegenWatts { telemetry.peakRegenWatts = watts }
                } else {
                    telemetry.powerWatts = nil
                }

                let mosTemp = isLongFrame ? Int(u16LE(payload, 10)) : Int(s16LE(payload, 10))
                telemetry.controllerTempC = (mosTemp >= -40 && mosTemp <= 160) ? mosTemp : nil
                let motorTemp = isLongFrame ? Int(u16LE(payload, 12)) : Int(s16LE(payload, 12))
                telemetry.motorTempC = (motorTemp >= -40 && motorTemp <= 220) ? motorTemp : nil

                let fault32 = u32LE(payload, 14)
                let low16 = UInt16(fault32 & 0xFFFF)
                telemetry.faultFlags = (fault32 >> 16) != 0 ? (low16 | 0x8000) : low16

                if payload.count >= 23 {
                    let g = Int(payload[22])
                    telemetry.gear = (g >= 0 && g <= 15) ? g : nil
                } else {
                    telemetry.gear = nil
                }

                telemetry.lastUpdatedAt = now
                telUpdated = true

            default:
                break
            }
        }

        if let proto = activeProtoLabel, proto != lastDetectedLabel {
            lastDetectedLabel = proto
            if diagMsg == nil {
                diagMsg = "凌博协议识别为：\(proto)"
            }
        }

        return ControllerDecodeResult(
            validFrames: validCount,
            droppedBytes: dropped,
            speedUpdated: speedUpdated,
            telemetryUpdated: telUpdated,
            autoParamsUpdated: false,
            protocolLabel: activeProtoLabel,
            diagnosticMessage: diagMsg
        )
    }

    // MARK: - Little-Endian Helpers

    private func u16LE(_ b: [UInt8], _ offset: Int) -> UInt16 {
        UInt16(b[offset]) | (UInt16(b[offset + 1]) << 8)
    }

    private func s16LE(_ b: [UInt8], _ offset: Int) -> Int16 {
        Int16(bitPattern: u16LE(b, offset))
    }

    private func s16BE(_ b: [UInt8], _ offset: Int) -> Int16 {
        let u = (UInt16(b[offset]) << 8) | UInt16(b[offset + 1])
        return Int16(bitPattern: u)
    }

    private func u32LE(_ b: [UInt8], _ offset: Int) -> UInt32 {
        UInt32(b[offset])
            | (UInt32(b[offset + 1]) << 8)
            | (UInt32(b[offset + 2]) << 16)
            | (UInt32(b[offset + 3]) << 24)
    }
}

/// Offline mock LingBo frame builder for unit tests.
public enum MockLingBoFrameBuilder {
    public static func buildReplyFrame(cmd: UInt8, payload: [UInt8], errorFlag: Bool = false) -> Data {
        let len = UInt8(payload.count + 2)
        let status: UInt8 = (errorFlag ? 0x80 : 0x00) | 0x40 | (cmd & 0x3F)
        var frame: [UInt8] = [LingBoBLEConstants.headerByte0, LingBoBLEConstants.headerByte1, len, status]
        frame.append(contentsOf: payload)
        let sum = LingBoChecksum.computeSum8(frame, length: frame.count)
        frame.append(sum)
        return Data(frame)
    }

    public static func motorCoeffReply(iBase: Int16 = 640, vBase: UInt16 = 7200) -> Data {
        var payload = [UInt8](repeating: 0, count: 11)
        let ib = UInt16(bitPattern: iBase)
        payload[0] = UInt8(ib & 0xFF)
        payload[1] = UInt8((ib >> 8) & 0xFF)
        payload[2] = UInt8(vBase & 0xFF)
        payload[3] = UInt8((vBase >> 8) & 0xFF)
        return buildReplyFrame(cmd: 0x20, payload: payload)
    }

    public static func realtimeReply(
        rpm: Int16,
        phaseCurrentSq: UInt32,
        voltageVolts: Double,
        busCurrentAmps: Double,
        mosTempC: Int16,
        motorTempC: Int16,
        faultBits: UInt32 = 0,
        gear: UInt8? = 2,
        longFrame: Bool = true
    ) -> Data {
        let payloadLen = longFrame ? 36 : 18
        var p = [UInt8](repeating: 0, count: payloadLen)
        let r = UInt16(bitPattern: rpm)
        p[0] = UInt8(r & 0xFF); p[1] = UInt8((r >> 8) & 0xFF)
        p[2] = UInt8(phaseCurrentSq & 0xFF)
        p[3] = UInt8((phaseCurrentSq >> 8) & 0xFF)
        p[4] = UInt8((phaseCurrentSq >> 16) & 0xFF)
        p[5] = UInt8((phaseCurrentSq >> 24) & 0xFF)
        let vRaw = UInt16(max(0, min(65535, Int((voltageVolts * 100.0).rounded()))))
        p[6] = UInt8(vRaw & 0xFF); p[7] = UInt8((vRaw >> 8) & 0xFF)
        let aRaw = UInt16(bitPattern: Int16(max(-32768, min(32767, Int((busCurrentAmps * 50.0).rounded())))))
        p[8] = UInt8(aRaw & 0xFF); p[9] = UInt8((aRaw >> 8) & 0xFF)
        let mosRaw = UInt16(bitPattern: mosTempC)
        p[10] = UInt8(mosRaw & 0xFF); p[11] = UInt8((mosRaw >> 8) & 0xFF)
        let motRaw = UInt16(bitPattern: motorTempC)
        p[12] = UInt8(motRaw & 0xFF); p[13] = UInt8((motRaw >> 8) & 0xFF)
        p[14] = UInt8(faultBits & 0xFF)
        p[15] = UInt8((faultBits >> 8) & 0xFF)
        p[16] = UInt8((faultBits >> 16) & 0xFF)
        p[17] = UInt8((faultBits >> 24) & 0xFF)
        if longFrame, let gear {
            p[22] = gear
        }
        return buildReplyFrame(cmd: 0x22, payload: p)
    }
}
