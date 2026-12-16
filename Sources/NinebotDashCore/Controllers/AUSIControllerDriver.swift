// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Protocol constants for AUSI (Yucheng Tech / 玉铖科技) BLE motor controllers:
/// `AA | LEN | SEQ | TYPE(0x31/0x33) | payload... | CRC16/MODBUS(LE)`
public enum AUSIBLEConstants {
    public static let primaryServiceUUID = "0000FFE0-0000-1000-8000-00805F9B34FB"

    /// Fallback pass-through GATT services; explicitly excludes Ninebot's Nordic UART (`6E400001`).
    public static let fallbackServiceUUIDs = [
        "0000FFF0-0000-1000-8000-00805F9B34FB",
        "FE400001-B5A3-F393-E0A9-E50E24DCCA9E",
        "0000FF00-0000-1000-8000-00805F9B34FB"
    ]

    public static let preferredNotifyUUIDs = [
        "0000FFE1-0000-1000-8000-00805F9B34FB",
        "0000FFE2-0000-1000-8000-00805F9B34FB",
        "0000FFF1-0000-1000-8000-00805F9B34FB",
        "FE400003-B5A3-F393-E0A9-E50E24DCCA9E",
        "0000FF01-0000-1000-8000-00805F9B34FB"
    ]

    public static let preferredWriteUUIDs = [
        "0000FFE2-0000-1000-8000-00805F9B34FB",
        "0000FFE1-0000-1000-8000-00805F9B34FB",
        "0000FFF2-0000-1000-8000-00805F9B34FB",
        "FE400002-B5A3-F393-E0A9-E50E24DCCA9E",
        "0000FF02-0000-1000-8000-00805F9B34FB"
    ]

    public static let frameMagic: UInt8 = 0xAA
    public static let typeSingleOrLast: UInt8 = 0x31
    public static let typeMoreFragments: UInt8 = 0x33
    public static let maxChunkPayloadBytes: Int = 18
    public static let minRealtimePayloadBytes: Int = 40

    public static let handshakeQuietWindowSec: TimeInterval = 0.20
    public static let heartbeatIntervalSec: TimeInterval = 0.12

    /// Strictly read-only session handshake (`AA 0C 00 31 01 1F 01 41 55 02 00 07 83 38`, ASCII `"AU"`).
    public static let handshakePacket = Data([
        0xAA, 0x0C, 0x00, 0x31, 0x01, 0x1F, 0x01, 0x41, 0x55, 0x02, 0x00, 0x07, 0x83, 0x38
    ])

    /// Zero-seq reference heartbeat (`AA 0C 00 31 01 01 00 00 00 00 00 00 B1 29`).
    public static let zeroSeqHeartbeatPacket = Data([
        0xAA, 0x0C, 0x00, 0x31, 0x01, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xB1, 0x29
    ])

    public static let knownNameKeywords: [String] = [
        "AUSI", "AI-", "AI_"
    ]

    public static let excludedNameKeywords: [String] = [
        "NINEBOT", "SEGWAY", "YUANQU", "FARDRIVER", "CONTROLDM",
        "LINGBO", "LBMC", "SUNIU", "速牛", "HW_", "HOBBYWING", "好盈", "APT", "ANPEI", "安沛",
        "ANT@", "ANT-", "ANT_", "ANTBLE", "JK-", "JK_", "JBD", "DALY",
        "HBB", "LEDDMX", "LEDLIKE", "AIMA", "YADEA", "AIRPOD", "AIRTAG", "APPLE"
    ]
}

/// CRC-16/MODBUS framing & packet builder for AUSI `AA | LEN | SEQ | TYPE | payload | CRC16(LE)` frames.
public enum AUSIChecksum {
    /// Standard reflected CRC-16/MODBUS (`init = 0xFFFF`, `poly = 0xA001`, no final XOR).
    public static func crc16Modbus<S: Sequence>(_ bytes: S) -> UInt16 where S.Element == UInt8 {
        var crc: UInt16 = 0xFFFF
        for b in bytes {
            crc ^= UInt16(b)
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

    /// Splits an application payload into `<= 18`-byte AUSI wire frames (`0x33` continuation, `0x31` final).
    public static func buildFrames(payload: [UInt8]) -> [Data] {
        guard !payload.isEmpty else {
            let body: [UInt8] = [4, 0, AUSIBLEConstants.typeSingleOrLast]
            let crc = crc16Modbus(body)
            return [Data([AUSIBLEConstants.frameMagic] + body + [UInt8(crc & 0xFF), UInt8((crc >> 8) & 0xFF)])]
        }

        var frames: [Data] = []
        var offset = 0
        var seq: UInt8 = 0
        while offset < payload.count {
            let remaining = payload.count - offset
            let take = min(remaining, AUSIBLEConstants.maxChunkPayloadBytes)
            let frameType: UInt8 = remaining > AUSIBLEConstants.maxChunkPayloadBytes
                ? AUSIBLEConstants.typeMoreFragments
                : AUSIBLEConstants.typeSingleOrLast
            let slice = payload[offset..<(offset + take)]
            var body: [UInt8] = [UInt8((take + 4) & 0xFF), seq, frameType]
            body.append(contentsOf: slice)
            let crc = crc16Modbus(body)
            var raw: [UInt8] = [AUSIBLEConstants.frameMagic]
            raw.reserveCapacity(take + 6)
            raw.append(contentsOf: body)
            raw.append(UInt8(crc & 0xFF))
            raw.append(UInt8((crc >> 8) & 0xFF))
            frames.append(Data(raw))
            offset += take
            seq &+= 1
        }
        return frames
    }

    /// Builds a strictly read-only AUSI realtime heartbeat/poll packet (`[0x01, 0x01, seq, ack, 0, 0, 0, 0]`).
    public static func makeHeartbeatPacket(seq: UInt8, ack: UInt8) -> Data {
        buildFrames(payload: [0x01, 0x01, seq, ack, 0x00, 0x00, 0x00, 0x00])[0]
    }

    public static func isValidFrame(_ frame: [UInt8]) -> Bool {
        guard frame.count >= 6, frame[0] == AUSIBLEConstants.frameMagic else {
            return false
        }
        let len = Int(frame[1])
        guard len >= 4, len <= 72, frame.count == len + 2 else {
            return false
        }
        let expected = crc16Modbus(frame[1..<len])
        let actual = UInt16(frame[len]) | (UInt16(frame[len + 1]) << 8)
        return expected == actual
    }
}

/// Resynchronizing byte-stream extractor and `0x33 -> 0x31` multi-fragment assembler for AUSI frames.
public final class AUSIFrameAccumulator {
    private var buffer: [UInt8] = []
    private var pending: [UInt8] = []
    private var expectSeq: Int = 0
    private let maxBufferBytes: Int
    private let maxPendingBytes: Int

    public init(maxBufferBytes: Int = 2048, maxPendingBytes: Int = 512) {
        self.maxBufferBytes = max(128, maxBufferBytes)
        self.maxPendingBytes = max(64, maxPendingBytes)
    }

    public func reset() {
        buffer.removeAll(keepingCapacity: true)
        pending.removeAll(keepingCapacity: true)
        expectSeq = 0
    }

    public func feed(_ chunk: Data) -> (packets: [[UInt8]], validFrames: Int, droppedBytes: Int) {
        guard !chunk.isEmpty else { return ([], 0, 0) }
        buffer.append(contentsOf: chunk)
        var dropped = 0
        if buffer.count > maxBufferBytes {
            let excess = buffer.count - maxBufferBytes
            buffer.removeFirst(excess)
            dropped += excess
            pending.removeAll(keepingCapacity: true)
            expectSeq = 0
        }

        var packets: [[UInt8]] = []
        var validFrames = 0
        var i = 0

        while buffer.count - i >= 6 {
            if buffer[i] == AUSIBLEConstants.frameMagic {
                let len = Int(buffer[i + 1])
                if len >= 4 && len <= 72 {
                    let totalLen = len + 2
                    if buffer.count - i < totalLen {
                        break // Wait for remaining bytes of this candidate frame
                    }
                    let candidate = Array(buffer[i..<(i + totalLen)])
                    if AUSIChecksum.isValidFrame(candidate) {
                        validFrames += 1
                        let seq = Int(candidate[2])
                        let frameType = candidate[3]
                        let more = (frameType & 0x02) != 0
                        let frag = Array(candidate[4..<len])

                        if seq == 0 {
                            if more {
                                pending = frag
                                expectSeq = 1
                            } else {
                                pending.removeAll(keepingCapacity: true)
                                expectSeq = 0
                                packets.append(frag)
                            }
                        } else if seq == expectSeq && !pending.isEmpty {
                            pending.append(contentsOf: frag)
                            if pending.count > maxPendingBytes {
                                pending.removeAll(keepingCapacity: true)
                                expectSeq = 0
                            } else if more {
                                expectSeq = (seq + 1) & 0xFF
                            } else {
                                packets.append(pending)
                                pending.removeAll(keepingCapacity: true)
                                expectSeq = 0
                            }
                        } else {
                            pending.removeAll(keepingCapacity: true)
                            expectSeq = 0
                        }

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
        // Trim leading non-0xAA garbage when remaining tail < 6 bytes
        if buffer.count < 6 {
            if let syncIdx = buffer.firstIndex(of: AUSIBLEConstants.frameMagic) {
                if syncIdx > 0 {
                    dropped += syncIdx
                    buffer.removeFirst(syncIdx)
                }
            } else if !buffer.isEmpty {
                dropped += buffer.count
                buffer.removeAll(keepingCapacity: true)
            }
        }

        return (packets, validFrames, dropped)
    }
}

/// Strictly read-only `ExternalControllerDriver` for AUSI (Yucheng Tech / 玉铖科技) motor controllers.
public final class AUSIControllerDriver: ExternalControllerDriver {
    public let kind: ExternalControllerKind = .ausi
    /// 40 ms tick cleanly divides the 200 ms handshake quiet window and 120 ms heartbeat cadence.
    public let preferredTickIntervalSec: TimeInterval = 0.04
    public let extraHandshakeGraceSec: TimeInterval = 3.0
    public let supportsWriteModeAutoFlip: Bool = true

    public static let bleProfileStatic = ControllerBLEProfile(
        preferredServiceUUIDs: [AUSIBLEConstants.primaryServiceUUID],
        fallbackServiceUUIDs: AUSIBLEConstants.fallbackServiceUUIDs,
        preferredNotifyUUIDs: AUSIBLEConstants.preferredNotifyUUIDs,
        preferredWriteUUIDs: AUSIBLEConstants.preferredWriteUUIDs,
        nameHintPrefixes: AUSIBLEConstants.knownNameKeywords,
        skipMtuRequest: false,
        usesRandomAddressPerBoot: true,
        allowAnyNotifyCharacteristicFallback: true
    )

    public var bleProfile: ControllerBLEProfile { Self.bleProfileStatic }

    private let accumulator = AUSIFrameAccumulator()
    private var heartbeatSeq: UInt8 = 0
    private var handshakeSentUptime: TimeInterval = 0
    private var lastHeartbeatUptime: TimeInterval = 0
    private var handshakeRetried = false
    private var handshakeAckLogged = false
    private var lastDetectedLabel: String?

    public init() {}

    public func reset() {
        accumulator.reset()
        heartbeatSeq = 0
        handshakeSentUptime = 0
        lastHeartbeatUptime = 0
        handshakeRetried = false
        handshakeAckLogged = false
        lastDetectedLabel = nil
    }

    public func onWriteModeFlipped(uptime: TimeInterval) {
        reset()
        handshakeSentUptime = uptime
    }

    private static func alphanumericTokens(_ upper: String) -> [String] {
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
        return tokens
    }

    /// True if the BLE device name identifies a standalone AUSI (Yucheng) controller rather than APT-AUSI.
    public static func looksLikeAUSIBrand(deviceName: String) -> Bool {
        let trimmed = deviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if APTControllerDriver.looksLikeAPTBrand(deviceName: trimmed) {
            return false
        }
        let upper = trimmed.uppercased()
        if AUSIBLEConstants.excludedNameKeywords.contains(where: { upper.contains($0) }) {
            return false
        }
        if upper.contains("AUSI") {
            return true
        }
        let tokens = alphanumericTokens(upper)
        if let first = tokens.first {
            if first == "AI" {
                return true
            }
            if first.hasPrefix("AI"), first.count >= 3, let third = first.dropFirst(2).first, third.isNumber {
                return true
            }
        }
        return false
    }

    public func matchesDiscoveredDevice(_ device: BLEDiscoveredDevice) -> Bool {
        if device.isNinebotCandidate {
            return false
        }
        let rawName = device.nameSource == .placeholder ? "" : device.name
        return Self.looksLikeAUSIBrand(deviceName: rawName)
    }

    /// Computes mechanical RPM and road speed (km/h) from AUSI's direct mechanical RPM (`u16 - 20000`).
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
        [ControllerOutboundFrame(data: AUSIBLEConstants.handshakePacket, delayAfterMs: 200)]
    }

    public func makeReadOnlyKeepaliveIfNeeded(
        uptime: TimeInterval,
        connectedAtUptime: TimeInterval,
        lastValidFrameUptime: TimeInterval?,
        lastKeepaliveUptime: TimeInterval?
    ) -> Data? {
        let ref = handshakeSentUptime > 0 ? handshakeSentUptime : connectedAtUptime
        if ref > 0 && (uptime - ref) < (AUSIBLEConstants.handshakeQuietWindowSec - 0.005) {
            return nil
        }
        if let lastTx = lastKeepaliveUptime, (uptime - lastTx) < (AUSIBLEConstants.heartbeatIntervalSec - 0.005) {
            return nil
        }
        let prev = heartbeatSeq
        let next = prev &+ 1
        heartbeatSeq = next
        lastHeartbeatUptime = uptime
        return AUSIChecksum.makeHeartbeatPacket(seq: next, ack: prev)
    }

    public func nextReadOnlyFrames(
        uptime: TimeInterval,
        connectedAtUptime: TimeInterval,
        lastValidFrameUptime: TimeInterval?,
        lastWriteUptime: TimeInterval?,
        currentTelemetry: ExternalControllerTelemetry,
        config: ExternalControllerConfig
    ) -> ControllerTickPlan {
        if handshakeSentUptime == 0 {
            handshakeSentUptime = connectedAtUptime > 0 ? connectedAtUptime : uptime
        }

        // Respect 200 ms handshake quiet window before starting 120 ms heartbeat polling
        if (uptime - handshakeSentUptime) < (AUSIBLEConstants.handshakeQuietWindowSec - 0.005) {
            return .none
        }

        // One-shot handshake retry at 2.0 s if no realtime telemetry has arrived yet
        if lastValidFrameUptime == nil,
           !handshakeRetried,
           connectedAtUptime > 0,
           (uptime - connectedAtUptime) >= 2.0 {
            handshakeRetried = true
            handshakeSentUptime = uptime
            heartbeatSeq = 0
            lastHeartbeatUptime = 0
            return ControllerTickPlan(
                frames: [ControllerOutboundFrame(data: AUSIBLEConstants.handshakePacket, delayAfterMs: 200)],
                diagnosticMessage: "AUSI 暂未收到实时帧，重发只读握手指令…"
            )
        }

        let lastHb = lastHeartbeatUptime > 0 ? lastHeartbeatUptime : 0
        if lastHb > 0 && (uptime - lastHb) < (AUSIBLEConstants.heartbeatIntervalSec - 0.005) {
            return .none
        }

        let prev = heartbeatSeq
        let next = prev &+ 1
        heartbeatSeq = next
        lastHeartbeatUptime = uptime
        let pkt = AUSIChecksum.makeHeartbeatPacket(seq: next, ack: prev)
        return ControllerTickPlan(frames: [ControllerOutboundFrame(data: pkt, delayAfterMs: 0)])
    }

    public func ingestNotification(
        _ chunk: Data,
        into telemetry: inout ExternalControllerTelemetry,
        config: ExternalControllerConfig,
        now: Date,
        uptime: TimeInterval
    ) -> ControllerDecodeResult {
        let (packets, validFrames, droppedBytes) = accumulator.feed(chunk)
        guard !packets.isEmpty else {
            return ControllerDecodeResult(validFrames: validFrames, droppedBytes: droppedBytes)
        }

        let label = "AUSI 玉铖"
        var speedUpdated = false
        var telUpdated = false
        var diagMsg: String?

        for p in packets {
            guard p.count >= 2 else { continue }
            let cmd = p[1]

            if cmd == 0x00 {
                let errCmd = p.count > 2 ? p[2] : 0
                let errCode = p.count > 3 ? p[3] : 0
                diagMsg = String(format: "AUSI 控制器返回错误响应（cmd=0x%02X, code=%d）", errCmd, errCode)
                continue
            }

            if cmd == 0x1F || cmd == 0x0F {
                if !handshakeAckLogged {
                    handshakeAckLogged = true
                    diagMsg = diagMsg ?? "AUSI 控制器握手已确认，开始同步实时遥测"
                }
                continue
            }

            guard cmd == 0x01, p.count >= AUSIBLEConstants.minRealtimePayloadBytes else {
                continue
            }

            let faultState = Self.u32LE(p, 4)
            let voltageVolts = Double(Self.u16LE(p, 8)) * 0.1
            let busCurrentAmps = Double(Self.u16LE(p, 10)) * 0.1 - 1500.0
            let rawRpm = Int(Self.u16LE(p, 12)) - 20_000
            let phaseCurrentAmps = Double(Self.u16LE(p, 14)) * 0.1 - 3000.0
            let iqActAmps = Double(Self.u16LE(p, 16)) * 0.1 - 3000.0
            let mosTempC = Int((Double(Self.u16LE(p, 18)) * 0.1 - 60.0).rounded())
            let motorTempC = Int((Double(Self.u16LE(p, 20)) * 0.1 - 60.0).rounded())
            let runState = Self.u32LE(p, 24)

            // Physical plausibility bounds
            guard voltageVolts >= 10.0 && voltageVolts <= 320.0,
                  abs(busCurrentAmps) <= 1500.0,
                  abs(rawRpm) <= 20_000,
                  mosTempC >= -60 && mosTempC <= 220,
                  motorTempC >= -60 && motorTempC <= 260 else {
                continue
            }

            let lowRun = UInt16(runState & 0xFFFF)
            let highRun = UInt16((runState >> 16) & 0xFFFF)
            let gear = Int(lowRun & 0x0F)
            let brakeActive = ((lowRun & (1 << 7)) != 0) || ((highRun & (1 << 15)) != 0)

            telemetry.detectedProtocolLabel = label
            telemetry.packVoltageVolts = voltageVolts
            telemetry.lineCurrentAmps = busCurrentAmps
            let watts = voltageVolts * busCurrentAmps
            telemetry.powerWatts = watts
            if watts > telemetry.peakPowerWatts { telemetry.peakPowerWatts = watts }
            if watts < telemetry.peakRegenWatts { telemetry.peakRegenWatts = watts }

            telemetry.rawRpm = rawRpm
            let (rpm, kmh) = Self.computeSpeed(rawRpm: rawRpm, config: config)
            telemetry.motorRpm = rpm
            telemetry.speedKmh = kmh
            telemetry.lastSpeedUpdatedAt = now
            telemetry.lastSpeedUpdatedUptime = uptime

            telemetry.controllerTempC = mosTempC
            telemetry.motorTempC = motorTempC
            telemetry.phaseACurrentAmps = abs(phaseCurrentAmps) > 0.05 ? abs(phaseCurrentAmps) : abs(iqActAmps)
            telemetry.gear = gear
            telemetry.brakeActive = brakeActive
            telemetry.faultFlags = UInt16((faultState & 0xFFFF) | ((faultState >> 16) & 0xFFFF))
            telemetry.lastUpdatedAt = now

            speedUpdated = true
            telUpdated = true
        }

        if telUpdated && lastDetectedLabel != label {
            lastDetectedLabel = label
            diagMsg = "AUSI 协议已锁定：\(label)"
        }

        return ControllerDecodeResult(
            validFrames: validFrames,
            droppedBytes: droppedBytes,
            speedUpdated: speedUpdated,
            telemetryUpdated: telUpdated,
            autoParamsUpdated: false,
            protocolLabel: telUpdated ? label : nil,
            diagnosticMessage: diagMsg
        )
    }

    private static func u16LE(_ b: [UInt8], _ offset: Int) -> UInt16 {
        UInt16(b[offset]) | (UInt16(b[offset + 1]) << 8)
    }

    private static func u32LE(_ b: [UInt8], _ offset: Int) -> UInt32 {
        UInt32(b[offset])
            | (UInt32(b[offset + 1]) << 8)
            | (UInt32(b[offset + 2]) << 16)
            | (UInt32(b[offset + 3]) << 24)
    }
}

/// Offline mock AUSI frame builder (supports both multi-fragment `0x33..0x31` and single-frame encoding) for unit tests.
public enum MockAUSIFrameBuilder {
    public static func buildRealtimePayload(
        addr: UInt8 = 0x01,
        event: UInt8 = 0x00,
        faultState: UInt32 = 0,
        voltageVolts: Double,
        busCurrentAmps: Double,
        rpm: Int,
        phaseCurrentAmps: Double = 0,
        iqActAmps: Double = 0,
        mosTempC: Double,
        motorTempC: Double,
        throttleVolts: Double = 1.20,
        gear: UInt8 = 3,
        brake: Bool = false,
        hardBrake: Bool = false,
        totalBytes: Int = 44
    ) -> [UInt8] {
        var p = [UInt8](repeating: 0, count: max(40, totalBytes))
        p[0] = addr
        p[1] = 0x01
        p[2] = event

        func putU16(_ idx: Int, _ val: Int) {
            let clamped = UInt16(max(0, min(65535, val)))
            p[idx] = UInt8(clamped & 0xFF)
            p[idx + 1] = UInt8((clamped >> 8) & 0xFF)
        }
        func putU32(_ idx: Int, _ val: UInt32) {
            p[idx] = UInt8(val & 0xFF)
            p[idx + 1] = UInt8((val >> 8) & 0xFF)
            p[idx + 2] = UInt8((val >> 16) & 0xFF)
            p[idx + 3] = UInt8((val >> 24) & 0xFF)
        }

        putU32(4, faultState)
        putU16(8, Int((voltageVolts * 10.0).rounded()))
        putU16(10, Int(((busCurrentAmps + 1500.0) * 10.0).rounded()))
        putU16(12, rpm + 20_000)
        putU16(14, Int(((phaseCurrentAmps + 3000.0) * 10.0).rounded()))
        putU16(16, Int(((iqActAmps + 3000.0) * 10.0).rounded()))
        putU16(18, Int(((mosTempC + 60.0) * 10.0).rounded()))
        putU16(20, Int(((motorTempC + 60.0) * 10.0).rounded()))
        putU16(22, Int((throttleVolts * 100.0).rounded()))

        var runState = UInt32(gear & 0x0F)
        if brake { runState |= (1 << 7) }
        if hardBrake { runState |= (1 << 31) }
        putU32(24, runState)
        if p.count >= 38 { putU16(36, 1500) }
        return p
    }

    public static func buildFragmentedRealtimeFrames(
        faultState: UInt32 = 0,
        voltageVolts: Double,
        busCurrentAmps: Double,
        rpm: Int,
        phaseCurrentAmps: Double = 0,
        iqActAmps: Double = 0,
        mosTempC: Double,
        motorTempC: Double,
        throttleVolts: Double = 1.20,
        gear: UInt8 = 3,
        brake: Bool = false,
        hardBrake: Bool = false,
        totalBytes: Int = 44
    ) -> [Data] {
        let payload = buildRealtimePayload(
            faultState: faultState,
            voltageVolts: voltageVolts,
            busCurrentAmps: busCurrentAmps,
            rpm: rpm,
            phaseCurrentAmps: phaseCurrentAmps,
            iqActAmps: iqActAmps,
            mosTempC: mosTempC,
            motorTempC: motorTempC,
            throttleVolts: throttleVolts,
            gear: gear,
            brake: brake,
            hardBrake: hardBrake,
            totalBytes: totalBytes
        )
        return AUSIChecksum.buildFrames(payload: payload)
    }

    public static func buildHandshakeAckFrame() -> Data {
        AUSIChecksum.buildFrames(payload: [0x01, 0x1F, 0x00, 0x00])[0]
    }

    public static func buildErrorFrame(errCmd: UInt8, errCode: UInt8) -> Data {
        AUSIChecksum.buildFrames(payload: [0x01, 0x00, errCmd, errCode, 0x00, 0x00, 0x00, 0x00])[0]
    }
}
