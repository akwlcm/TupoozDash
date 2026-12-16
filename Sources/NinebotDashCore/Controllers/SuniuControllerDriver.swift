// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Protocol constants for Suniu (速牛) BLE motor controllers:
/// `28 | len | cmd | data... | XOR | 29` (`len = 1 + data.count`, `XOR = len ^ cmd ^ data...`).
public enum SuniuBLEConstants {
    public static let primaryServiceUUID = "0000FF00-0000-1000-8000-00805F9B34FB"

    /// Fallback pass-through services; explicitly excludes Ninebot's Nordic UART (`6E400001`).
    public static let fallbackServiceUUIDs = [
        "0000FFE0-0000-1000-8000-00805F9B34FB",
        "0000FFF0-0000-1000-8000-00805F9B34FB",
        "FE400001-B5A3-F393-E0A9-E50E24DCCA9E"
    ]

    public static let preferredNotifyUUIDs = [
        "0000FF01-0000-1000-8000-00805F9B34FB",
        "0000FFE1-0000-1000-8000-00805F9B34FB",
        "0000FFF1-0000-1000-8000-00805F9B34FB",
        "FE400003-B5A3-F393-E0A9-E50E24DCCA9E"
    ]

    public static let preferredWriteUUIDs = [
        "0000FF02-0000-1000-8000-00805F9B34FB",
        "0000FF01-0000-1000-8000-00805F9B34FB",
        "0000FFE2-0000-1000-8000-00805F9B34FB",
        "0000FFE1-0000-1000-8000-00805F9B34FB",
        "0000FFF2-0000-1000-8000-00805F9B34FB",
        "FE400002-B5A3-F393-E0A9-E50E24DCCA9E"
    ]

    public static let frameHead: UInt8 = 0x28
    public static let frameTail: UInt8 = 0x29

    public static let replyCmdConnect: UInt8 = 0x90 // 0xD0 & ~0x40
    public static let replyCmdData: UInt8 = 0x93    // 0xD3 & ~0x40
    public static let subFaults: UInt8 = 0xF0
    public static let subFuncGear: UInt8 = 0xF1
    public static let subRunRealtime: UInt8 = 0xF3

    public static let connectIntervalSec: TimeInterval = 0.30
    public static let baseAlternateIntervalSec: TimeInterval = 0.12
    public static let runActiveIntervalSec: TimeInterval = 0.08
    public static let runLowSpeedIntervalSec: TimeInterval = 0.24

    /// Strictly read-only connect/heartbeat command (`28 01 D0 D1 29`, 300 ms).
    public static let cmdConnect = Data([0x28, 0x01, 0xD0, 0xD1, 0x29])
    /// Strictly read-only fault status query (`28 02 D3 F0 21 29`, alternates with `F1` @ 120 ms).
    public static let cmdFaults = Data([0x28, 0x02, 0xD3, 0xF0, 0x21, 0x29])
    /// Strictly read-only function/gear query (`28 02 D3 F1 20 29`, alternates with `F0` @ 120 ms).
    public static let cmdFuncGear = Data([0x28, 0x02, 0xD3, 0xF1, 0x20, 0x29])
    /// Strictly read-only realtime run query (`28 02 D3 F3 22 29`, 80 ms / 240 ms idle).
    public static let cmdRunRealtime = Data([0x28, 0x02, 0xD3, 0xF3, 0x22, 0x29])

    public static let knownNameKeywords: [String] = [
        "SUNIU", "速牛"
    ]

    public static let excludedNameKeywords: [String] = [
        "NINEBOT", "SEGWAY", "YUANQU", "FARDRIVER", "CONTROLDM",
        "LINGBO", "LBMC", "AUSI", "APT", "ANPEI", "安沛", "HW_", "HOBBYWING", "好盈",
        "ANT@", "ANT-", "ANT_", "ANTBLE", "JK-", "JK_", "JBD", "DALY", "HBB", "LEDDMX"
    ]
}

/// XOR framing utilities for Suniu `28 | len | cmd | data... | XOR | 29` frames.
public enum SuniuChecksum {
    public static func computeXor(_ bytes: [UInt8], start: Int, endExclusive: Int) -> UInt8 {
        var x: UInt8 = 0
        guard start >= 0, endExclusive <= bytes.count, start < endExclusive else { return 0 }
        for i in start..<endExclusive {
            x ^= bytes[i]
        }
        return x
    }

    public static func buildFrame(cmd: UInt8, data: [UInt8] = []) -> Data {
        let len = UInt8((1 + data.count) & 0xFF)
        var body: [UInt8] = [len, cmd]
        body.append(contentsOf: data)
        let xorByte = computeXor(body, start: 0, endExclusive: body.count)
        var raw: [UInt8] = [SuniuBLEConstants.frameHead]
        raw.reserveCapacity(body.count + 3)
        raw.append(contentsOf: body)
        raw.append(xorByte)
        raw.append(SuniuBLEConstants.frameTail)
        return Data(raw)
    }

    public static func isValidFrame(_ frame: [UInt8]) -> Bool {
        guard frame.count >= 5,
              frame[0] == SuniuBLEConstants.frameHead,
              frame[frame.count - 1] == SuniuBLEConstants.frameTail else {
            return false
        }
        let len = Int(frame[1])
        guard len >= 1, len <= 64, frame.count == len + 4 else {
            return false
        }
        let expectedXor = computeXor(frame, start: 1, endExclusive: 2 + len)
        return frame[2 + len] == expectedXor
    }
}

/// Resynchronizing byte-stream frame extractor for Suniu `28 ... 29` frames.
public final class SuniuFrameAccumulator {
    private var buffer: [UInt8] = []
    private let maxBufferBytes: Int

    public init(maxBufferBytes: Int = 2048) {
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
        while buffer.count - i >= 5 {
            if buffer[i] == SuniuBLEConstants.frameHead {
                let len = Int(buffer[i + 1])
                if len >= 1 && len <= 64 {
                    let totalLen = len + 4
                    if buffer.count - i < totalLen {
                        break // Wait for remaining bytes
                    }
                    let candidate = Array(buffer[i..<(i + totalLen)])
                    if SuniuChecksum.isValidFrame(candidate) {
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
        if buffer.count < 5 {
            if let syncIdx = buffer.firstIndex(of: SuniuBLEConstants.frameHead) {
                if syncIdx > 0 {
                    dropped += syncIdx
                    buffer.removeFirst(syncIdx)
                }
            } else if !buffer.isEmpty {
                dropped += buffer.count
                buffer.removeAll(keepingCapacity: true)
            }
        }

        return (frames, dropped)
    }
}

/// Strictly read-only `ExternalControllerDriver` for Suniu (速牛) motor controllers.
public final class SuniuControllerDriver: ExternalControllerDriver {
    public let kind: ExternalControllerKind = .suniu
    /// 20 ms tick cleanly drives Suniu's 80 ms (run), 120 ms (F0/F1), and 300 ms (D0) schedules.
    public let preferredTickIntervalSec: TimeInterval = 0.02
    public let extraHandshakeGraceSec: TimeInterval = 2.5
    public let supportsWriteModeAutoFlip: Bool = true

    public static let bleProfileStatic = ControllerBLEProfile(
        preferredServiceUUIDs: [SuniuBLEConstants.primaryServiceUUID],
        fallbackServiceUUIDs: SuniuBLEConstants.fallbackServiceUUIDs,
        preferredNotifyUUIDs: SuniuBLEConstants.preferredNotifyUUIDs,
        preferredWriteUUIDs: SuniuBLEConstants.preferredWriteUUIDs,
        nameHintPrefixes: SuniuBLEConstants.knownNameKeywords,
        skipMtuRequest: true,
        usesRandomAddressPerBoot: true,
        allowAnyNotifyCharacteristicFallback: true
    )

    public var bleProfile: ControllerBLEProfile { Self.bleProfileStatic }

    private let accumulator = SuniuFrameAccumulator()
    private var lastConnectTxUptime: TimeInterval = 0
    private var lastRunTxUptime: TimeInterval = 0
    private var lastBaseTxUptime: TimeInterval = 0
    private var baseNextIsFuncGear = true
    private var cachedGear: Int?
    private var cachedFaultFlags: UInt16 = 0
    private var cachedBrakeActive = false
    private var lastDetectedLabel: String?

    public init() {}

    public func reset() {
        accumulator.reset()
        lastConnectTxUptime = 0
        lastRunTxUptime = 0
        lastBaseTxUptime = 0
        baseNextIsFuncGear = true
        cachedGear = nil
        cachedFaultFlags = 0
        cachedBrakeActive = false
        lastDetectedLabel = nil
    }

    public func onWriteModeFlipped(uptime: TimeInterval) {
        reset()
        lastConnectTxUptime = uptime
        lastRunTxUptime = uptime
        lastBaseTxUptime = uptime
    }

    public static func looksLikeSuniuBrand(deviceName: String) -> Bool {
        let trimmed = deviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let upper = trimmed.uppercased()
        if SuniuBLEConstants.excludedNameKeywords.contains(where: { upper.contains($0) }) {
            return false
        }
        return SuniuBLEConstants.knownNameKeywords.contains(where: { upper.contains($0) })
    }

    public func matchesDiscoveredDevice(_ device: BLEDiscoveredDevice) -> Bool {
        if device.isNinebotCandidate {
            return false
        }
        let rawName = device.nameSource == .placeholder ? "" : device.name
        return Self.looksLikeSuniuBrand(deviceName: rawName)
    }

    /// Computes mechanical RPM and road speed (km/h) from Suniu's direct mechanical RPM.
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

    /// Startup burst matching Habe `_startSuniuRealtime`: `D0` -> `F3` -> `F0`, then `baseNextIsFuncGear = true` (`F1`).
    public func initialReadOnlyFrames(config: ExternalControllerConfig) -> [ControllerOutboundFrame] {
        [
            ControllerOutboundFrame(data: SuniuBLEConstants.cmdConnect, delayAfterMs: 25),
            ControllerOutboundFrame(data: SuniuBLEConstants.cmdRunRealtime, delayAfterMs: 25),
            ControllerOutboundFrame(data: SuniuBLEConstants.cmdFaults, delayAfterMs: 0)
        ]
    }

    public func makeReadOnlyKeepaliveIfNeeded(
        uptime: TimeInterval,
        connectedAtUptime: TimeInterval,
        lastValidFrameUptime: TimeInterval?,
        lastKeepaliveUptime: TimeInterval?
    ) -> Data? {
        if let lastTx = lastKeepaliveUptime, (uptime - lastTx) < (SuniuBLEConstants.runActiveIntervalSec - 0.005) {
            return nil
        }
        return SuniuBLEConstants.cmdRunRealtime
    }

    public func nextReadOnlyFrames(
        uptime: TimeInterval,
        connectedAtUptime: TimeInterval,
        lastValidFrameUptime: TimeInterval?,
        lastWriteUptime: TimeInterval?,
        currentTelemetry: ExternalControllerTelemetry,
        config: ExternalControllerConfig
    ) -> ControllerTickPlan {
        let seed = connectedAtUptime > 0 ? connectedAtUptime : uptime
        if lastConnectTxUptime == 0 { lastConnectTxUptime = seed }
        if lastRunTxUptime == 0 { lastRunTxUptime = seed }
        if lastBaseTxUptime == 0 { lastBaseTxUptime = seed }

        var pending: [Data] = []

        if (uptime - lastConnectTxUptime) >= (SuniuBLEConstants.connectIntervalSec - 0.005) {
            lastConnectTxUptime = uptime
            pending.append(SuniuBLEConstants.cmdConnect)
        }

        let lowSpeed = (lastValidFrameUptime != nil) && ((currentTelemetry.speedKmh ?? 0.0) < 3.0)
        let runInterval = lowSpeed ? SuniuBLEConstants.runLowSpeedIntervalSec : SuniuBLEConstants.runActiveIntervalSec
        if (uptime - lastRunTxUptime) >= (runInterval - 0.005) {
            lastRunTxUptime = uptime
            pending.append(SuniuBLEConstants.cmdRunRealtime)
        }

        if (uptime - lastBaseTxUptime) >= (SuniuBLEConstants.baseAlternateIntervalSec - 0.005) {
            lastBaseTxUptime = uptime
            let basePkt = baseNextIsFuncGear ? SuniuBLEConstants.cmdFuncGear : SuniuBLEConstants.cmdFaults
            baseNextIsFuncGear.toggle()
            pending.append(basePkt)
        }

        guard !pending.isEmpty else { return .none }
        let frames = pending.enumerated().map { idx, pkt in
            ControllerOutboundFrame(data: pkt, delayAfterMs: idx < pending.count - 1 ? 20 : 0)
        }
        return ControllerTickPlan(frames: frames)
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

        let label = "速牛(28..29)"
        var validCount = 0
        var speedUpdated = false
        var telUpdated = false
        var diagMsg: String?

        for frame in frames {
            let len = Int(frame[1])
            let cmd = frame[2]
            let data = Array(frame[3..<(2 + len)])

            if cmd == SuniuBLEConstants.replyCmdConnect {
                validCount += 1
                continue
            }

            guard cmd == SuniuBLEConstants.replyCmdData, !data.isEmpty else {
                continue
            }

            let sub = data[0]
            switch sub {
            case SuniuBLEConstants.subFaults:
                guard data.count >= 5 else { continue }
                validCount += 1
                let u = UInt16(data[1] & 0x0F)
                let q = UInt16(data[2] & 0xFE)
                let w = UInt16(data[3] & 0x03)
                let e = UInt16(data[4] & 0x03)
                cachedFaultFlags = u | (q << 3) | (w << 11) | (e << 13)
                cachedBrakeActive = ((data[2] & 0x40) != 0) || ((data[4] & 0x02) != 0)
                telemetry.faultFlags = cachedFaultFlags
                telemetry.brakeActive = cachedBrakeActive

            case SuniuBLEConstants.subFuncGear:
                guard data.count >= 5 else { continue }
                validCount += 1
                let p = data[2]
                // 0=L->1, 1=M->2, 2=H->3, 3=S->4
                let gearNum = Int(p & 0x07) + 1
                cachedGear = gearNum
                telemetry.gear = gearNum

            case SuniuBLEConstants.subRunRealtime:
                guard data.count >= 15 else { continue }
                validCount += 1
                let voltageVolts = Double(Self.s16BE(data, 1)) * 0.1
                let busCurrentAmps = Double(Self.s16BE(data, 3)) * 0.1
                let phaseCurrentAmps = Double(Self.s16BE(data, 5)) * 0.1
                let mosTempC = Int((Double(Self.s16BE(data, 7)) * 0.1).rounded())
                let motorTempC = Int((Double(Self.s16BE(data, 9)) * 0.1).rounded())
                let rawRpm = Int(Self.s16BE(data, 11))

                guard voltageVolts >= 10.0 && voltageVolts <= 320.0,
                      abs(busCurrentAmps) <= 1500.0,
                      abs(rawRpm) <= 15_000,
                      mosTempC >= -50 && mosTempC <= 220,
                      motorTempC >= -50 && motorTempC <= 260 else {
                    continue
                }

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
                if phaseCurrentAmps.isFinite && abs(phaseCurrentAmps) <= 3200.0 {
                    telemetry.phaseACurrentAmps = abs(phaseCurrentAmps)
                }
                if let g = cachedGear {
                    telemetry.gear = g
                }
                telemetry.brakeActive = cachedBrakeActive
                telemetry.faultFlags = cachedFaultFlags
                telemetry.lastUpdatedAt = now

                speedUpdated = true
                telUpdated = true

            default:
                break
            }
        }

        if telUpdated && lastDetectedLabel != label {
            lastDetectedLabel = label
            diagMsg = "速牛协议已锁定：\(label)"
        }

        return ControllerDecodeResult(
            validFrames: validCount,
            droppedBytes: dropped,
            speedUpdated: speedUpdated,
            telemetryUpdated: telUpdated,
            autoParamsUpdated: false,
            protocolLabel: telUpdated ? label : nil,
            diagnosticMessage: diagMsg
        )
    }

    private static func s16BE(_ b: [UInt8], _ offset: Int) -> Int16 {
        let u = (UInt16(b[offset]) << 8) | UInt16(b[offset + 1])
        return Int16(bitPattern: u)
    }
}

/// Offline mock Suniu frame builders (`0x93` replies for `F3` run, `F0` faults, `F1` gear) for unit tests.
public enum MockSuniuFrameBuilder {
    public static func buildRunRealtimeReply(
        voltageVolts: Double,
        busCurrentAmps: Double,
        phaseCurrentAmps: Double = 35.0,
        mosTempC: Double,
        motorTempC: Double,
        rpm: Int,
        throttlePercent: Double = 25.0
    ) -> Data {
        var d: [UInt8] = [SuniuBLEConstants.subRunRealtime]
        func appendS16BE(_ val: Int) {
            let s = Int16(max(-32768, min(32767, val)))
            let u = UInt16(bitPattern: s)
            d.append(UInt8((u >> 8) & 0xFF))
            d.append(UInt8(u & 0xFF))
        }
        appendS16BE(Int((voltageVolts * 10.0).rounded()))
        appendS16BE(Int((busCurrentAmps * 10.0).rounded()))
        appendS16BE(Int((phaseCurrentAmps * 10.0).rounded()))
        appendS16BE(Int((mosTempC * 10.0).rounded()))
        appendS16BE(Int((motorTempC * 10.0).rounded()))
        appendS16BE(rpm)
        appendS16BE(Int((throttlePercent * 10.0).rounded()))
        return SuniuChecksum.buildFrame(cmd: SuniuBLEConstants.replyCmdData, data: d)
    }

    public static func buildFuncGearReply(gearIndex: UInt8, reverse: Bool = false) -> Data {
        let p: UInt8 = (gearIndex & 0x07) | (reverse ? 0x10 : 0x00)
        return SuniuChecksum.buildFrame(
            cmd: SuniuBLEConstants.replyCmdData,
            data: [SuniuBLEConstants.subFuncGear, 0x00, p, 0x00, 0x00]
        )
    }

    public static func buildFaultReply(b1: UInt8 = 0, b2: UInt8 = 0, b3: UInt8 = 0, b4: UInt8 = 0) -> Data {
        SuniuChecksum.buildFrame(
            cmd: SuniuBLEConstants.replyCmdData,
            data: [SuniuBLEConstants.subFaults, b1, b2, b3, b4]
        )
    }
}
