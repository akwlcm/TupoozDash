// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Protocol constants for Yanxin (雁鑫 / VIT MCU) BLE motor controllers:
/// - Primary GATT service `FFE0` (`0000FFE0-0000-1000-8000-00805F9B34FB`), typically `FFE1` notify+write
/// - Wire framing: `0xAA | len | frameIdx | ctrl | payload... | CRC16_MODBUS_LE`
///   where `len = payload.count + 4`, `totalLen = len + 2`, CRC covers `frame[1 ..< len]`
///   and `ctrl = (protoVer << 4) | (moreFragments ? 0x03 : 0x01)`.
/// - Strictly read-only commands:
///   - `0x1F` / `0x0F`: session handshake (optional 4-char ASCII password + customerId)
///   - `0x01`: heartbeat realtime telemetry (voltage, bus/phase current, RPM, temps, gear, brake, faults)
///   - `0x05`: MultiRead read-only parameters (pole pairs, wheel circumference mm, gear ratio, rated V, max bus A)
///   - `0x04`: Read read-only device info (controller model `0xF800`, firmware version `0xF830`)
///   NEVER emits write (`0x02`/`0x03`/`0x08`), execute (`0x07`), or IAP (`0x09`) commands.
public enum YanxinBLEConstants {
    public static let primaryServiceUUID = "0000FFE0-0000-1000-8000-00805F9B34FB"

    /// Fallback pass-through GATT services; strictly excludes Ninebot's Nordic UART (`6E400001`).
    public static let fallbackServiceUUIDs = [
        "0000FFF0-0000-1000-8000-00805F9B34FB",
        "0000FF00-0000-1000-8000-00805F9B34FB"
    ]

    public static let preferredNotifyUUIDs = [
        "0000FFE1-0000-1000-8000-00805F9B34FB",
        "0000FFF1-0000-1000-8000-00805F9B34FB",
        "0000FF01-0000-1000-8000-00805F9B34FB"
    ]

    public static let preferredWriteUUIDs = [
        "0000FFE1-0000-1000-8000-00805F9B34FB",
        "0000FFE2-0000-1000-8000-00805F9B34FB",
        "0000FFF2-0000-1000-8000-00805F9B34FB",
        "0000FF02-0000-1000-8000-00805F9B34FB"
    ]

    public static let headerByte: UInt8 = 0xAA
    public static let deviceID: UInt8 = 0x01
    public static let txProtocolVersion: UInt8 = 3
    public static let maxTxFragmentPayload: Int = 18

    public static let cmdError: UInt8 = 0x00
    public static let cmdHeartbeat: UInt8 = 0x01
    public static let cmdRead: UInt8 = 0x04
    public static let cmdMultiRead: UInt8 = 0x05
    public static let cmdHandshakeLegacy: UInt8 = 0x0F
    public static let cmdHandshakeModern: UInt8 = 0x1F

    public static let errCodeInvalidAddr: UInt8 = 2
    public static let errCodeIncompatibleHandshake: UInt8 = 5
    public static let errCodeAuthOrSessionRequired: UInt8 = 6

    /// Strictly read-only register addresses from Yanxin MCU protocol.
    public static let regMotorPolePairs: UInt16 = 9
    public static let regWheelCircumferenceMm: UInt16 = 16
    public static let regGearRatioRaw: UInt16 = 17
    public static let regRatedVoltage: UInt16 = 32
    public static let regMaxBusCurrentRaw: UInt16 = 38
    public static let regControllerModel: UInt16 = 63488 // 0xF800 (ASCII up to 32B)
    public static let regFirmwareVersion: UInt16 = 63536 // 0xF830 (ASCII up to 32B)

    /// 5 registers = 12B inner payload = 18B wire frame -> fits in a single default MTU=23 BLE write.
    public static let autoReadParamAddresses: [UInt16] = [
        regMotorPolePairs,
        regWheelCircumferenceMm,
        regGearRatioRaw,
        regRatedVoltage,
        regMaxBusCurrentRaw
    ]

    /// Manufacturer-specific advertisement ASCII signature `"VIT"` (`0x56 0x49 0x54`).
    public static let manufacturerSignatureHex = "564954"

    /// Known Yanxin customer tag hex markers inside manufacturer data (`eE` in official client).
    public static let customerTagMap: [(tagHex: String, customerId: UInt16)] = [
        ("59585A4E", 2), // YXZN
        ("59584150", 2), // YXAP
        ("59584D56", 3), // YXMV
        ("534B465A", 4)  // SKFZ
    ]

    public static let activePollIntervalSec: TimeInterval = 0.20
    public static let idlePollIntervalSec: TimeInterval = 0.40
    public static let handshakeProbeTimeoutSec: TimeInterval = 0.55

    public static let knownNamePrefixes: [String] = [
        "VITMC", "BLE_VIT", "YANXIN", "雁鑫", "YX"
    ]

    public static let excludedNameKeywords: [String] = [
        "NINEBOT", "SEGWAY", "YUANQU", "FARDRIVER", "CONTROLDM",
        "LINGBO", "LBMC", "SUNIU", "速牛", "HW_", "HOBBYWING", "好盈",
        "AUSI", "APT", "ANPEI", "安沛",
        "ANT@", "ANT-", "ANT_", "ANTBLE", "JK-", "JK_", "JBD", "DALY",
        "HBB", "LEDDMX", "LEDLIKE", "YADEA", "YD_", "AIMA", "APPLE", "AIRPOD", "HUAWEI", "HONOR"
    ]

    /// Sanitizes an optional 4-character printable ASCII (`0x21...0x7E`) Yanxin BLE password.
    /// Returns the 4-character string if valid, or `""` otherwise.
    public static func sanitizePassword(_ raw: String) -> String {
        let filtered = raw.unicodeScalars.filter { $0.value >= 33 && $0.value <= 126 }
        guard filtered.count == 4 else { return "" }
        return String(String.UnicodeScalarView(filtered))
    }

    public static func hasManufacturerSignature(_ manufacturerDataHex: String?) -> Bool {
        guard let hex = manufacturerDataHex, !hex.isEmpty else { return false }
        return hex.uppercased().contains(manufacturerSignatureHex)
    }

    public static func detectCustomerID(fromManufacturerDataHex manufacturerDataHex: String?) -> UInt16? {
        guard let hex = manufacturerDataHex?.uppercased(), hex.contains(manufacturerSignatureHex) else {
            return nil
        }
        for entry in customerTagMap {
            if hex.contains(entry.tagHex) {
                return entry.customerId
            }
        }
        return 0
    }

    /// Matches official Yanxin name pattern:
    /// `/^(?:VITMC\d+|[XY]\d+[A-Z]{0,2}(?:[_-].*)?|YX.*|BLE_VIT.*|YANXIN.*|雁鑫.*)$/i`
    /// with UTF-8 byte length <= 16 and non-Yanxin exclusions applied.
    public static func looksLikeYanxinDeviceName(_ rawName: String) -> Bool {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.utf8.count <= 16 else { return false }
        let upper = trimmed.uppercased()
        if excludedNameKeywords.contains(where: { upper.contains($0) }) {
            return false
        }
        if upper.hasPrefix("YX") || upper.hasPrefix("BLE_VIT") || upper.hasPrefix("YANXIN") || trimmed.hasPrefix("雁鑫") {
            return true
        }
        if upper.hasPrefix("VITMC") {
            let suffix = upper.dropFirst(5)
            return !suffix.isEmpty && suffix.allSatisfy { $0 >= "0" && $0 <= "9" }
        }
        // `[XY]\d+[A-Z]{0,2}(?:[_-].*)?`
        guard let first = upper.first, first == "X" || first == "Y" else { return false }
        var idx = upper.index(after: upper.startIndex)
        var digitCount = 0
        while idx < upper.endIndex, upper[idx] >= "0" && upper[idx] <= "9" {
            digitCount += 1
            idx = upper.index(after: idx)
        }
        guard digitCount >= 1 else { return false }
        var letterCount = 0
        while idx < upper.endIndex, upper[idx] >= "A" && upper[idx] <= "Z" {
            letterCount += 1
            idx = upper.index(after: idx)
        }
        guard letterCount <= 2 else { return false }
        if idx == upper.endIndex {
            return true
        }
        let sep = upper[idx]
        return sep == "_" || sep == "-"
    }
}

/// CRC-16/MODBUS framing & packet builder for Yanxin VIT MCU packets.
public enum YanxinChecksum {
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

    /// Wraps an inner protocol payload into one or more `0xAA` wire frames with CRC-16/MODBUS LE.
    public static func buildFrames(
        payload: [UInt8],
        maxFragmentPayload: Int = YanxinBLEConstants.maxTxFragmentPayload,
        protocolVersion: UInt8 = YanxinBLEConstants.txProtocolVersion
    ) -> [Data] {
        guard !payload.isEmpty else { return [] }
        let chunkLimit = max(1, min(230, maxFragmentPayload))
        var result: [Data] = []
        var offset = 0
        var frameIdx: UInt8 = 0
        while offset < payload.count {
            let remaining = payload.count - offset
            let take = min(remaining, chunkLimit)
            let hasMore = remaining > take
            let ctrl: UInt8 = ((protocolVersion & 0x0F) << 4) | (hasMore ? 0x03 : 0x01)
            var frame: [UInt8] = [
                YanxinBLEConstants.headerByte,
                UInt8((take + 4) & 0xFF),
                frameIdx,
                ctrl
            ]
            frame.append(contentsOf: payload[offset..<(offset + take)])
            let crc = crc16Modbus(frame, offset: 1, length: frame.count - 1)
            frame.append(UInt8(crc & 0xFF))
            frame.append(UInt8((crc >> 8) & 0xFF))
            result.append(Data(frame))
            offset += take
            frameIdx &+= 1
        }
        return result
    }

    public static func buildHandshakeFrame(
        password: String = "",
        customerId: UInt16 = 2,
        commandByte: UInt8 = YanxinBLEConstants.cmdHandshakeModern
    ) -> Data {
        let cmd: UInt8 = (commandByte == YanxinBLEConstants.cmdHandshakeLegacy)
            ? YanxinBLEConstants.cmdHandshakeLegacy
            : YanxinBLEConstants.cmdHandshakeModern
        let cleanPw = YanxinBLEConstants.sanitizePassword(password)
        var pwBytes: [UInt8] = [0, 0, 0, 0]
        if cleanPw.count == 4 {
            let scalars = Array(cleanPw.unicodeScalars)
            for i in 0..<4 {
                pwBytes[i] = UInt8(scalars[i].value & 0xFF)
            }
        }
        let payload: [UInt8] = [
            YanxinBLEConstants.deviceID,
            cmd,
            pwBytes[0], pwBytes[1], pwBytes[2], pwBytes[3],
            UInt8((customerId >> 8) & 0xFF),
            UInt8(customerId & 0xFF)
        ]
        return buildFrames(payload: payload)[0]
    }

    public static func buildHeartbeatFrame(seq: UInt8, prevSeq: UInt8) -> Data {
        let payload: [UInt8] = [
            YanxinBLEConstants.deviceID,
            YanxinBLEConstants.cmdHeartbeat,
            seq,
            prevSeq,
            0x00, 0x00, 0x00, 0x00
        ]
        return buildFrames(payload: payload)[0]
    }

    public static func buildReadFrame(address: UInt16) -> Data {
        let payload: [UInt8] = [
            YanxinBLEConstants.deviceID,
            YanxinBLEConstants.cmdRead,
            UInt8(address & 0xFF),
            UInt8((address >> 8) & 0xFF),
            0x00,
            0x00
        ]
        return buildFrames(payload: payload)[0]
    }

    public static func buildMultiReadFrame(addresses: [UInt16]) -> Data {
        var payload: [UInt8] = [
            YanxinBLEConstants.deviceID,
            YanxinBLEConstants.cmdMultiRead
        ]
        for addr in addresses {
            payload.append(UInt8(addr & 0xFF))
            payload.append(UInt8((addr >> 8) & 0xFF))
        }
        return buildFrames(payload: payload)[0]
    }

    public static func isValidWireFrame(_ frame: [UInt8]) -> Bool {
        guard frame.count >= 6, frame[0] == YanxinBLEConstants.headerByte else {
            return false
        }
        let len = Int(frame[1])
        guard len >= 4, len <= 240, frame.count == len + 2 else {
            return false
        }
        let expected = crc16Modbus(frame, offset: 1, length: len - 1)
        let actual = UInt16(frame[len]) | (UInt16(frame[len + 1]) << 8)
        return expected == actual
    }
}

/// Streaming byte-level resynchronizer + multi-fragment reassembler for Yanxin `0xAA` wire frames.
/// Handles arbitrary BLE notification splits, coalesced frames, garbage prefixes, CRC validation,
/// and multi-fragment payloads (`frameIdx = 0, 1, 2...` with `moreFragments = (ctrl >> 1) & 1`).
public final class YanxinFrameAccumulator {
    private var buffer: [UInt8] = []
    private var reassembly: [UInt8] = []
    private var expectedFrameIndex: UInt8 = 0
    private let maxBufferBytes: Int
    private let maxReassemblyBytes: Int

    public init(maxBufferBytes: Int = 1024, maxReassemblyBytes: Int = 512) {
        self.maxBufferBytes = max(128, maxBufferBytes)
        self.maxReassemblyBytes = max(128, maxReassemblyBytes)
    }

    public func reset() {
        buffer.removeAll(keepingCapacity: true)
        reassembly.removeAll(keepingCapacity: true)
        expectedFrameIndex = 0
    }

    public func feed(_ chunk: Data) -> (messages: [[UInt8]], droppedBytes: Int) {
        guard !chunk.isEmpty else { return ([], 0) }
        buffer.append(contentsOf: chunk)
        var dropped = 0
        if buffer.count > maxBufferBytes {
            let excess = buffer.count - maxBufferBytes
            buffer.removeFirst(excess)
            dropped += excess
        }

        var messages: [[UInt8]] = []
        var i = 0
        while buffer.count - i >= 6 {
            if buffer[i] == YanxinBLEConstants.headerByte {
                let len = Int(buffer[i + 1])
                if len >= 4 && len <= 240 {
                    let totalLen = len + 2
                    if buffer.count - i < totalLen {
                        break // wait for more BLE bytes
                    }
                    let candidate = Array(buffer[i..<(i + totalLen)])
                    if YanxinChecksum.isValidWireFrame(candidate) {
                        let frameIdx = candidate[2]
                        let ctrl = candidate[3]
                        let moreFragments = ((ctrl >> 1) & 1) != 0
                        let frag = Array(candidate[4..<len])

                        if frameIdx == 0 {
                            reassembly.removeAll(keepingCapacity: true)
                            if !moreFragments {
                                expectedFrameIndex = 0
                                if !frag.isEmpty {
                                    messages.append(frag)
                                }
                            } else {
                                reassembly.append(contentsOf: frag)
                                expectedFrameIndex = 1
                            }
                        } else if frameIdx == expectedFrameIndex && !reassembly.isEmpty {
                            if reassembly.count + frag.count <= maxReassemblyBytes {
                                reassembly.append(contentsOf: frag)
                                expectedFrameIndex &+= 1
                                if !moreFragments {
                                    messages.append(reassembly)
                                    reassembly.removeAll(keepingCapacity: true)
                                    expectedFrameIndex = 0
                                }
                            } else {
                                reassembly.removeAll(keepingCapacity: true)
                                expectedFrameIndex = 0
                            }
                        } else {
                            reassembly.removeAll(keepingCapacity: true)
                            expectedFrameIndex = 0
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
        if buffer.count < 6 {
            if let sync = buffer.firstIndex(of: YanxinBLEConstants.headerByte) {
                if sync > 0 {
                    dropped += sync
                    buffer.removeFirst(sync)
                }
            } else if !buffer.isEmpty {
                dropped += buffer.count
                buffer.removeAll(keepingCapacity: true)
            }
        }
        return (messages, dropped)
    }
}

/// Strictly read-only `ExternalControllerDriver` for Yanxin (雁鑫 / VIT MCU) BLE motor controllers.
public final class YanxinControllerDriver: ExternalControllerDriver {
    private enum HandshakeProbe: Equatable {
        case handshake(cmdByte: UInt8, customerId: UInt16)
        case legacyHeartbeat
    }

    private enum MetaReadPhase: Equatable {
        case multiRead
        case singleFallback(index: Int)
        case readModel
        case readFirmware
        case done
    }

    private static let singleFallbackOrder: [UInt16] = [
        YanxinBLEConstants.regWheelCircumferenceMm,
        YanxinBLEConstants.regGearRatioRaw,
        YanxinBLEConstants.regMotorPolePairs,
        YanxinBLEConstants.regRatedVoltage,
        YanxinBLEConstants.regMaxBusCurrentRaw
    ]

    public let kind: ExternalControllerKind = .yanxin

    public static let bleProfileStatic = ControllerBLEProfile(
        preferredServiceUUIDs: [YanxinBLEConstants.primaryServiceUUID],
        fallbackServiceUUIDs: YanxinBLEConstants.fallbackServiceUUIDs,
        preferredNotifyUUIDs: YanxinBLEConstants.preferredNotifyUUIDs,
        preferredWriteUUIDs: YanxinBLEConstants.preferredWriteUUIDs,
        nameHintPrefixes: YanxinBLEConstants.knownNamePrefixes,
        skipMtuRequest: false,
        usesRandomAddressPerBoot: true,
        allowAnyNotifyCharacteristicFallback: true
    )

    public var bleProfile: ControllerBLEProfile { Self.bleProfileStatic }
    public var preferredTickIntervalSec: TimeInterval { 0.1 }
    public var extraHandshakeGraceSec: TimeInterval { 10.0 }
    public var supportsWriteModeAutoFlip: Bool { true }
    public var minimumWriteModeProbeSec: TimeInterval { 6.5 }

    private let accumulator = YanxinFrameAccumulator()
    private var handshakeCompleted: Bool = false
    private var usesLegacyNoHandshake: Bool = false
    private var lockedHandshakeCmd: UInt8 = YanxinBLEConstants.cmdHandshakeModern
    private var lockedCustomerId: UInt16 = 2
    private var hasLockedHandshakeProfile: Bool = false
    private var probeIndex: Int = 0
    private var probeAdvanceRequested: Bool = false
    private var passwordRejected: Bool = false
    private var sessionExpiredNeedsRehandshake: Bool = false
    private var needsImmediateHeartbeat: Bool = false
    private var heartbeatSeq: UInt8 = 0
    private var hasReceivedHeartbeat: Bool = false

    private var metaPhase: MetaReadPhase = .multiRead
    private var metaInFlight: Bool = false
    private var metaSentAtUptime: TimeInterval = 0
    private var metaRetryCount: Int = 0
    private var lastMetaDoneUptime: TimeInterval = 0
    private var lastDetectedLabel: String?

    public init() {}

    public func reset() {
        accumulator.reset()
        handshakeCompleted = false
        usesLegacyNoHandshake = false
        lockedHandshakeCmd = YanxinBLEConstants.cmdHandshakeModern
        lockedCustomerId = 2
        hasLockedHandshakeProfile = false
        probeIndex = 0
        probeAdvanceRequested = false
        passwordRejected = false
        sessionExpiredNeedsRehandshake = false
        needsImmediateHeartbeat = false
        heartbeatSeq = 0
        hasReceivedHeartbeat = false
        metaPhase = .multiRead
        metaInFlight = false
        metaSentAtUptime = 0
        metaRetryCount = 0
        lastMetaDoneUptime = 0
        lastDetectedLabel = nil
    }

    public func onWriteModeFlipped(uptime: TimeInterval) {
        accumulator.reset()
        handshakeCompleted = false
        usesLegacyNoHandshake = false
        probeIndex = 0
        probeAdvanceRequested = false
        passwordRejected = false
        sessionExpiredNeedsRehandshake = false
        needsImmediateHeartbeat = false
        metaInFlight = false
    }

    public func matchesDiscoveredDevice(_ device: BLEDiscoveredDevice) -> Bool {
        if device.isNinebotCandidate {
            return false
        }
        if YanxinBLEConstants.hasManufacturerSignature(device.manufacturerDataHex) {
            return true
        }
        let rawName = (device.nameSource == .placeholder) ? "" : device.name
        return YanxinBLEConstants.looksLikeYanxinDeviceName(rawName)
    }

    /// Computes mechanical motor RPM and road speed (km/h) from Yanxin's direct mechanical RPM (`motor_speed`).
    /// Matches official `useRealtimeStatus.js`: `(abs(motor_speed) / gearRatio) * wheelCircMm * 6e-5`.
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

    private func probePlan(for config: ExternalControllerConfig) -> [HandshakeProbe] {
        let hasPassword = !YanxinBLEConstants.sanitizePassword(config.yanxinPassword).isEmpty
        var list: [HandshakeProbe] = [
            .handshake(cmdByte: YanxinBLEConstants.cmdHandshakeModern, customerId: 2),
            .handshake(cmdByte: YanxinBLEConstants.cmdHandshakeLegacy, customerId: 2)
        ]
        if !hasPassword {
            list.append(.legacyHeartbeat)
        }
        for cid: UInt16 in [0, 1, 3, 4] {
            list.append(.handshake(cmdByte: YanxinBLEConstants.cmdHandshakeModern, customerId: cid))
            list.append(.handshake(cmdByte: YanxinBLEConstants.cmdHandshakeLegacy, customerId: cid))
        }
        return list
    }

    private func nextHeartbeatPacket() -> Data {
        let prev = heartbeatSeq
        heartbeatSeq &+= 1
        return YanxinChecksum.buildHeartbeatFrame(seq: heartbeatSeq, prevSeq: prev)
    }

    private func packet(for probe: HandshakeProbe, config: ExternalControllerConfig) -> Data {
        switch probe {
        case .handshake(let cmdByte, let customerId):
            return YanxinChecksum.buildHandshakeFrame(
                password: config.yanxinPassword,
                customerId: customerId,
                commandByte: cmdByte
            )
        case .legacyHeartbeat:
            return nextHeartbeatPacket()
        }
    }

    public func initialReadOnlyFrames(config: ExternalControllerConfig) -> [ControllerOutboundFrame] {
        probeIndex = 0
        probeAdvanceRequested = false
        passwordRejected = false
        sessionExpiredNeedsRehandshake = false
        let probes = probePlan(for: config)
        guard let first = probes.first else { return [] }
        return [ControllerOutboundFrame(data: packet(for: first, config: config), delayAfterMs: 0)]
    }

    public func makeReadOnlyKeepaliveIfNeeded(
        uptime: TimeInterval,
        connectedAtUptime: TimeInterval,
        lastValidFrameUptime: TimeInterval?,
        lastKeepaliveUptime: TimeInterval?
    ) -> Data? {
        if let lastTx = lastKeepaliveUptime, (uptime - lastTx) < (YanxinBLEConstants.activePollIntervalSec - 0.01) {
            return nil
        }
        return nextHeartbeatPacket()
    }

    public func nextReadOnlyFrames(
        uptime: TimeInterval,
        connectedAtUptime: TimeInterval,
        lastValidFrameUptime: TimeInterval?,
        lastWriteUptime: TimeInterval?,
        currentTelemetry: ExternalControllerTelemetry,
        config: ExternalControllerConfig
    ) -> ControllerTickPlan {
        // 1. Re-handshake immediately if controller reported session expired (err_code == 6).
        if sessionExpiredNeedsRehandshake && hasLockedHandshakeProfile {
            if let lastTx = lastWriteUptime, (uptime - lastTx) < 0.20 {
                return .none
            }
            sessionExpiredNeedsRehandshake = false
            let frame = YanxinChecksum.buildHandshakeFrame(
                password: config.yanxinPassword,
                customerId: lockedCustomerId,
                commandByte: lockedHandshakeCmd
            )
            return ControllerTickPlan(frames: [ControllerOutboundFrame(data: frame, delayAfterMs: 0)])
        }

        // 2. Handshake probe loop until controller accepts handshake or responds to legacy heartbeat.
        if !handshakeCompleted {
            if passwordRejected {
                // Avoid spamming wrong password; retry gently every 2.5s only.
                if let lastTx = lastWriteUptime, (uptime - lastTx) < 2.5 {
                    return .none
                }
                let frame = YanxinChecksum.buildHandshakeFrame(
                    password: config.yanxinPassword,
                    customerId: lockedCustomerId,
                    commandByte: lockedHandshakeCmd
                )
                return ControllerTickPlan(frames: [ControllerOutboundFrame(data: frame, delayAfterMs: 0)])
            }

            let probes = probePlan(for: config)
            guard !probes.isEmpty else { return .none }
            let refUptime = lastWriteUptime ?? connectedAtUptime
            let shouldAdvance = probeAdvanceRequested
                || (refUptime > 0 && (uptime - refUptime) >= YanxinBLEConstants.handshakeProbeTimeoutSec)
            guard shouldAdvance else { return .none }
            probeAdvanceRequested = false
            probeIndex = (probeIndex + 1) % probes.count
            let nextProbe = probes[probeIndex]
            return ControllerTickPlan(frames: [
                ControllerOutboundFrame(data: packet(for: nextProbe, config: config), delayAfterMs: 0)
            ])
        }

        // 3. Immediate first heartbeat right after handshake completes.
        if needsImmediateHeartbeat {
            needsImmediateHeartbeat = false
            return ControllerTickPlan(frames: [
                ControllerOutboundFrame(data: nextHeartbeatPacket(), delayAfterMs: 0)
            ])
        }

        // 4. Advance timed-out metadata query if controller did not reply within 0.9s.
        if metaInFlight && (uptime - metaSentAtUptime) >= 0.90 {
            metaInFlight = false
            if metaRetryCount < 1 {
                metaRetryCount += 1
            } else {
                advanceMetaPhaseAfterFailure()
            }
        }

        // 5. Adaptive heartbeat polling (200 ms moving / 400 ms idle).
        let lowSpeed = (lastValidFrameUptime != nil) && ((currentTelemetry.speedKmh ?? 0.0) < 3.0)
        let pollInterval = lowSpeed ? YanxinBLEConstants.idlePollIntervalSec : YanxinBLEConstants.activePollIntervalSec
        let sinceLastWrite = lastWriteUptime.map { uptime - $0 } ?? pollInterval
        let heartbeatDue = sinceLastWrite >= (pollInterval - 0.015)

        // 6. Interleave one-shot read-only parameter/info reads cleanly after first heartbeat arrives.
        let canSendMeta = hasReceivedHeartbeat && !metaInFlight && metaPhase != .done
        if canSendMeta && !heartbeatDue && sinceLastWrite >= 0.09 && (uptime - lastMetaDoneUptime) >= 0.12,
           let metaPacket = makeCurrentMetaPacket() {
            metaInFlight = true
            metaSentAtUptime = uptime
            return ControllerTickPlan(frames: [ControllerOutboundFrame(data: metaPacket, delayAfterMs: 0)])
        }

        guard heartbeatDue else { return .none }
        let hb = nextHeartbeatPacket()
        if canSendMeta && (uptime - lastMetaDoneUptime) >= 0.35,
           let metaPacket = makeCurrentMetaPacket() {
            metaInFlight = true
            metaSentAtUptime = uptime
            return ControllerTickPlan(frames: [
                ControllerOutboundFrame(data: hb, delayAfterMs: 80),
                ControllerOutboundFrame(data: metaPacket, delayAfterMs: 0)
            ])
        }
        return ControllerTickPlan(frames: [
            ControllerOutboundFrame(data: hb, delayAfterMs: 0)
        ])
    }

    private func makeCurrentMetaPacket() -> Data? {
        switch metaPhase {
        case .multiRead:
            return YanxinChecksum.buildMultiReadFrame(addresses: YanxinBLEConstants.autoReadParamAddresses)
        case .singleFallback(let idx):
            guard idx >= 0 && idx < Self.singleFallbackOrder.count else { return nil }
            return YanxinChecksum.buildReadFrame(address: Self.singleFallbackOrder[idx])
        case .readModel:
            return YanxinChecksum.buildReadFrame(address: YanxinBLEConstants.regControllerModel)
        case .readFirmware:
            return YanxinChecksum.buildReadFrame(address: YanxinBLEConstants.regFirmwareVersion)
        case .done:
            return nil
        }
    }

    private func advanceMetaPhaseAfterSuccess(uptime: TimeInterval) {
        metaInFlight = false
        metaRetryCount = 0
        lastMetaDoneUptime = uptime
        switch metaPhase {
        case .multiRead:
            metaPhase = .readModel
        case .singleFallback(let idx):
            if idx + 1 < Self.singleFallbackOrder.count {
                metaPhase = .singleFallback(index: idx + 1)
            } else {
                metaPhase = .readModel
            }
        case .readModel:
            metaPhase = .readFirmware
        case .readFirmware, .done:
            metaPhase = .done
        }
    }

    private func advanceMetaPhaseAfterFailure() {
        metaInFlight = false
        metaRetryCount = 0
        switch metaPhase {
        case .multiRead:
            // Fall back to individual read-only register queries if firmware rejects MultiRead.
            metaPhase = .singleFallback(index: 0)
        case .singleFallback(let idx):
            if idx + 1 < Self.singleFallbackOrder.count {
                metaPhase = .singleFallback(index: idx + 1)
            } else {
                metaPhase = .readModel
            }
        case .readModel:
            metaPhase = .readFirmware
        case .readFirmware, .done:
            metaPhase = .done
        }
    }

    public func ingestNotification(
        _ chunk: Data,
        into telemetry: inout ExternalControllerTelemetry,
        config: ExternalControllerConfig,
        now: Date,
        uptime: TimeInterval
    ) -> ControllerDecodeResult {
        let (messages, dropped) = accumulator.feed(chunk)
        guard !messages.isEmpty else {
            return ControllerDecodeResult(validFrames: 0, droppedBytes: dropped)
        }

        var validCount = 0
        var speedUpdated = false
        var telUpdated = false
        var autoUpdated = false
        var activeProtoLabel: String?
        var diagMsg: String?

        for msg in messages {
            guard msg.count >= 2 else { continue }
            let cmd = msg[1]

            switch cmd {
            case YanxinBLEConstants.cmdError:
                guard msg.count >= 8 else { continue }
                validCount += 1
                let errCmdLow = msg[2] & 0x0F
                let errCode = msg[3]
                if errCmdLow == YanxinBLEConstants.cmdHandshakeLegacy {
                    let probes = probePlan(for: config)
                    let currentProbe = (probeIndex < probes.count) ? probes[probeIndex] : nil
                    if errCode == YanxinBLEConstants.errCodeAuthOrSessionRequired {
                        if case .handshake(let hCmd, let cid) = currentProbe {
                            lockedHandshakeCmd = hCmd
                            lockedCustomerId = cid
                            hasLockedHandshakeProfile = true
                        }
                        if !passwordRejected {
                            passwordRejected = true
                            let hasPw = !YanxinBLEConstants.sanitizePassword(config.yanxinPassword).isEmpty
                            diagMsg = hasPw
                                ? "雁鑫控制器 4 位连接密码错误，请核对后重试"
                                : "雁鑫控制器已启用连接密码，请在「外接控制器」设置中填写 4 位密码"
                        }
                    } else if errCode == YanxinBLEConstants.errCodeIncompatibleHandshake {
                        probeAdvanceRequested = true
                    }
                } else if errCode == YanxinBLEConstants.errCodeAuthOrSessionRequired {
                    if handshakeCompleted && !usesLegacyNoHandshake {
                        handshakeCompleted = false
                        sessionExpiredNeedsRehandshake = true
                        metaInFlight = false
                        diagMsg = "雁鑫控制器会话已过期，正在自动重新握手…"
                    }
                } else if metaInFlight && (errCmdLow == YanxinBLEConstants.cmdMultiRead || errCmdLow == YanxinBLEConstants.cmdRead) {
                    advanceMetaPhaseAfterFailure()
                }

            case YanxinBLEConstants.cmdHandshakeLegacy, YanxinBLEConstants.cmdHandshakeModern:
                guard msg.count >= 8 else { continue }
                validCount += 1
                if !handshakeCompleted {
                    let probes = probePlan(for: config)
                    if !hasLockedHandshakeProfile, probeIndex < probes.count,
                       case .handshake(let hCmd, let cid) = probes[probeIndex] {
                        lockedHandshakeCmd = hCmd
                        lockedCustomerId = cid
                        hasLockedHandshakeProfile = true
                    }
                    handshakeCompleted = true
                    usesLegacyNoHandshake = false
                    passwordRejected = false
                    sessionExpiredNeedsRehandshake = false
                    needsImmediateHeartbeat = true
                    let label = lockedHandshakeCmd == YanxinBLEConstants.cmdHandshakeLegacy
                        ? "雁鑫(VIT 旧握手)"
                        : "雁鑫(VIT 协议)"
                    activeProtoLabel = label
                    telemetry.detectedProtocolLabel = label
                    if lastDetectedLabel != label {
                        lastDetectedLabel = label
                        diagMsg = "雁鑫控制器握手成功（\(label)），正在读取实时数据…"
                    }
                }

            case YanxinBLEConstants.cmdHeartbeat:
                guard msg.count >= 32 else { continue }
                let busVoltage = Double(Self.u16LE(msg, 8)) * 0.1
                var busCurrent = Double(Self.u16LE(msg, 10)) * 0.1 - 1500.0
                let rawRpm = Int(Self.u16LE(msg, 12)) - 20000
                var phaseCurrent = Double(Self.u16LE(msg, 14)) * 0.1 - 3000.0
                let mosTemp = Double(Self.u16LE(msg, 18)) * 0.1 - 60.0
                let motorTemp = Double(Self.u16LE(msg, 20)) * 0.1 - 60.0
                let runState = Self.u32LE(msg, 24)
                let chipIoState = Self.u32LE(msg, 28)

                // Match official `vit_mcu_protocol.js` line 464:
                // zero out current ADC offsets when power-stage bit 22 of chip_io_state is inactive.
                if ((chipIoState >> 22) & 1) == 0 {
                    busCurrent = 0.0
                    phaseCurrent = 0.0
                }

                guard busVoltage >= 10.0 && busVoltage <= 320.0,
                      abs(busCurrent) <= 1500.0,
                      abs(rawRpm) <= 25_000 else {
                    continue
                }

                validCount += 1
                if !handshakeCompleted {
                    handshakeCompleted = true
                    usesLegacyNoHandshake = true
                    passwordRejected = false
                    sessionExpiredNeedsRehandshake = false
                }
                hasReceivedHeartbeat = true

                let label: String
                if usesLegacyNoHandshake {
                    label = "雁鑫(VIT 免握手)"
                } else if lockedHandshakeCmd == YanxinBLEConstants.cmdHandshakeLegacy {
                    label = "雁鑫(VIT 旧握手)"
                } else {
                    label = "雁鑫(VIT 协议)"
                }
                activeProtoLabel = label
                telemetry.detectedProtocolLabel = label
                if lastDetectedLabel != label {
                    lastDetectedLabel = label
                    if diagMsg == nil {
                        diagMsg = "雁鑫协议已锁定：\(label)"
                    }
                }

                telemetry.packVoltageVolts = busVoltage
                telemetry.lineCurrentAmps = busCurrent
                let watts = busVoltage * busCurrent
                telemetry.powerWatts = watts
                if watts > telemetry.peakPowerWatts { telemetry.peakPowerWatts = watts }
                if watts < telemetry.peakRegenWatts { telemetry.peakRegenWatts = watts }

                let absPhase = abs(phaseCurrent)
                telemetry.phaseACurrentAmps = (absPhase <= 3200.0) ? absPhase : nil

                telemetry.rawRpm = rawRpm
                let (rpm, kmh) = Self.computeSpeed(rawRpm: rawRpm, config: config)
                telemetry.motorRpm = rpm
                telemetry.speedKmh = kmh
                telemetry.lastSpeedUpdatedAt = now
                telemetry.lastSpeedUpdatedUptime = uptime

                telemetry.controllerTempC = (mosTemp >= -40.0 && mosTemp <= 180.0) ? Int(mosTemp.rounded()) : nil
                telemetry.motorTempC = (motorTemp >= -40.0 && motorTemp <= 220.0) ? Int(motorTemp.rounded()) : nil

                let runW1 = UInt16(runState & 0xFFFF)
                let runW2 = UInt16((runState >> 16) & 0xFFFF)
                telemetry.brakeActive = ((runW1 & (1 << 7)) != 0) || ((runW2 & (1 << 15)) != 0)
                telemetry.gear = Self.mapGear(rawNibble: Int(runW1 & 0x0F))

                let fault32 = Self.u32LE(msg, 4)
                let faultLo = UInt16(fault32 & 0xFFFF)
                telemetry.faultFlags = ((fault32 >> 16) != 0) ? (faultLo | 0x8000) : faultLo

                telemetry.lastUpdatedAt = now
                speedUpdated = true
                telUpdated = true

            case YanxinBLEConstants.cmdMultiRead:
                guard msg.count >= 4 else { continue }
                validCount += 1
                var words: [UInt16] = []
                var offset = 2
                while offset + 1 < msg.count {
                    words.append(Self.u16LE(msg, offset))
                    offset += 2
                }
                if metaPhase == .multiRead && words.count == YanxinBLEConstants.autoReadParamAddresses.count {
                    var patch = ExternalControllerAutoParams()
                    for (idx, addr) in YanxinBLEConstants.autoReadParamAddresses.enumerated() {
                        Self.applyRegisterWord(address: addr, rawWord: words[idx], into: &patch)
                    }
                    let merged = telemetry.autoParams.merged(with: patch)
                    if merged != telemetry.autoParams {
                        telemetry.autoParams = merged
                        autoUpdated = true
                    }
                    advanceMetaPhaseAfterSuccess(uptime: uptime)
                }

            case YanxinBLEConstants.cmdRead:
                guard msg.count >= 6 else { continue }
                validCount += 1
                let addr = Self.u16LE(msg, 2)
                let payload = Array(msg[4...])
                var patch = ExternalControllerAutoParams()
                if addr == YanxinBLEConstants.regControllerModel {
                    if let text = Self.sanitizeASCIIString(payload, maxLength: 32) {
                        patch.controllerModel = text
                    }
                    if metaPhase == .readModel {
                        advanceMetaPhaseAfterSuccess(uptime: uptime)
                    }
                } else if addr == YanxinBLEConstants.regFirmwareVersion {
                    if let text = Self.sanitizeASCIIString(payload, maxLength: 32) {
                        patch.firmwareVersion = text
                    }
                    if metaPhase == .readFirmware {
                        advanceMetaPhaseAfterSuccess(uptime: uptime)
                    }
                } else if payload.count >= 2 {
                    let word = Self.u16LE(payload, 0)
                    Self.applyRegisterWord(address: addr, rawWord: word, into: &patch)
                    if case .singleFallback(let idx) = metaPhase,
                       idx < Self.singleFallbackOrder.count,
                       Self.singleFallbackOrder[idx] == addr {
                        advanceMetaPhaseAfterSuccess(uptime: uptime)
                    }
                }
                let merged = telemetry.autoParams.merged(with: patch)
                if merged != telemetry.autoParams {
                    telemetry.autoParams = merged
                    autoUpdated = true
                }

            default:
                break
            }
        }

        return ControllerDecodeResult(
            validFrames: validCount,
            droppedBytes: dropped,
            speedUpdated: speedUpdated,
            telemetryUpdated: telUpdated,
            autoParamsUpdated: autoUpdated,
            protocolLabel: activeProtoLabel,
            diagnosticMessage: diagMsg
        )
    }

    // MARK: - Decoding Helpers

    private static func mapGear(rawNibble: Int) -> Int? {
        switch rawNibble {
        case 0: return 0 // P
        case 2: return 1 // 1档
        case 3: return 2 // 2档
        case 4: return 3 // 3档
        case 5: return 4 // S档
        case 6: return 6 // R档
        default: return nil
        }
    }

    private static func applyRegisterWord(
        address: UInt16,
        rawWord: UInt16,
        into params: inout ExternalControllerAutoParams
    ) {
        let value = Int(rawWord)
        switch address {
        case YanxinBLEConstants.regMotorPolePairs:
            if (2...64).contains(value) {
                params.motorPolePairs = value
            }
        case YanxinBLEConstants.regWheelCircumferenceMm:
            let meters = Double(value) / 1000.0
            if meters >= 0.50 && meters <= 3.00 {
                params.wheelCircumferenceMeters = meters
            }
        case YanxinBLEConstants.regGearRatioRaw:
            let ratio = Double(value) * 0.0025
            if ratio >= 0.20 && ratio <= 20.0 {
                params.gearRatio = ratio
            }
        case YanxinBLEConstants.regRatedVoltage:
            let volts = Double(value)
            if volts >= 24.0 && volts <= 200.0 {
                params.ratedVoltageVolts = volts
            }
        case YanxinBLEConstants.regMaxBusCurrentRaw:
            let amps = Double(value) * 0.1
            if amps >= 1.0 && amps <= 2000.0 {
                params.maxLineCurrentAmps = amps
            }
        default:
            break
        }
    }

    private static func sanitizeASCIIString(_ bytes: [UInt8], maxLength: Int) -> String? {
        var raw: [UInt8] = []
        for b in bytes.prefix(maxLength) {
            if b == 0 { break }
            if b >= 0x20 && b <= 0x7E {
                raw.append(b)
            }
        }
        let s = String(decoding: raw, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? nil : s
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

/// Offline mock Yanxin (VIT MCU) frame builders for unit tests and preview self-tests.
public enum MockYanxinFrameBuilder {
    public static func wrapMessage(
        _ message: [UInt8],
        maxFragmentPayload: Int = 18,
        protocolVersion: UInt8 = 3
    ) -> [Data] {
        YanxinChecksum.buildFrames(
            payload: message,
            maxFragmentPayload: maxFragmentPayload,
            protocolVersion: protocolVersion
        )
    }

    public static func handshakeReply(commandByte: UInt8 = YanxinBLEConstants.cmdHandshakeModern) -> Data {
        let msg: [UInt8] = [YanxinBLEConstants.deviceID, commandByte, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00]
        return wrapMessage(msg, maxFragmentPayload: 18)[0]
    }

    public static func errorReply(errCmd: UInt8, errCode: UInt8, errMsg: UInt32 = 0) -> Data {
        let msg: [UInt8] = [
            YanxinBLEConstants.deviceID,
            YanxinBLEConstants.cmdError,
            errCmd,
            errCode,
            UInt8(errMsg & 0xFF),
            UInt8((errMsg >> 8) & 0xFF),
            UInt8((errMsg >> 16) & 0xFF),
            UInt8((errMsg >> 24) & 0xFF)
        ]
        return wrapMessage(msg, maxFragmentPayload: 18)[0]
    }

    public static func heartbeatReply(
        busVoltageVolts: Double,
        busCurrentAmps: Double,
        motorSpeedRpm: Int,
        phaseCurrentAmps: Double = 0,
        fwCurrentAmps: Double = 0,
        mosTempC: Double = 32.0,
        motorTempC: Double = 45.0,
        throttleVolts: Double = 1.2,
        gearRaw: Int = 4,
        brakeActive: Bool = false,
        hardBrake: Bool = false,
        powerStageEnabled: Bool = true,
        faultState32: UInt32 = 0,
        power15vVolts: Double = 14.2,
        boostTimeSec: Int16 = 0,
        maxFragmentPayload: Int = 18
    ) -> [Data] {
        var msg = [UInt8](repeating: 0, count: 40)
        msg[0] = YanxinBLEConstants.deviceID
        msg[1] = YanxinBLEConstants.cmdHeartbeat
        msg[2] = 0x00 // event
        msg[3] = 0x00

        // fault_state (4..7)
        putU32LE(&msg, 4, faultState32)
        // bus_voltage (8..9): 0.1V
        putU16LE(&msg, 8, UInt16(max(0, min(65535, Int((busVoltageVolts * 10.0).rounded())))))
        // bus_current (10..11): 0.1A - 1500
        putU16LE(&msg, 10, UInt16(max(0, min(65535, Int(((busCurrentAmps + 1500.0) * 10.0).rounded())))))
        // motor_speed (12..13): raw - 20000
        putU16LE(&msg, 12, UInt16(max(0, min(65535, motorSpeedRpm + 20000))))
        // phase_current (14..15): 0.1A - 3000
        putU16LE(&msg, 14, UInt16(max(0, min(65535, Int(((phaseCurrentAmps + 3000.0) * 10.0).rounded())))))
        // fw_current (16..17): 0.1A - 3000
        putU16LE(&msg, 16, UInt16(max(0, min(65535, Int(((fwCurrentAmps + 3000.0) * 10.0).rounded())))))
        // mos_temp (18..19): 0.1C - 60
        putU16LE(&msg, 18, UInt16(max(0, min(65535, Int(((mosTempC + 60.0) * 10.0).rounded())))))
        // motor_temp (20..21): 0.1C - 60
        putU16LE(&msg, 20, UInt16(max(0, min(65535, Int(((motorTempC + 60.0) * 10.0).rounded())))))
        // throttle (22..23): 0.01V
        putU16LE(&msg, 22, UInt16(max(0, min(65535, Int((throttleVolts * 100.0).rounded())))))

        // run_state (24..27)
        var runW1: UInt16 = UInt16(gearRaw & 0x0F)
        if brakeActive { runW1 |= (1 << 7) }
        var runW2: UInt16 = 0
        if hardBrake { runW2 |= (1 << 15) }
        let runState = UInt32(runW1) | (UInt32(runW2) << 16)
        putU32LE(&msg, 24, runState)

        // chip_io_state (28..31)
        let chipIo: UInt32 = powerStageEnabled ? (1 << 22) : 0
        putU32LE(&msg, 28, chipIo)

        // mcu_io_state (32..35) = 0
        // power15v (36..37): 0.01V signed
        putU16LE(&msg, 36, UInt16(bitPattern: Int16(max(-32768, min(32767, Int((power15vVolts * 100.0).rounded()))))))
        // BoostTime (38..39): signed
        putU16LE(&msg, 38, UInt16(bitPattern: boostTimeSec))

        return wrapMessage(msg, maxFragmentPayload: maxFragmentPayload)
    }

    public static func multiReadReply(values: [UInt16], maxFragmentPayload: Int = 18) -> [Data] {
        var msg: [UInt8] = [YanxinBLEConstants.deviceID, YanxinBLEConstants.cmdMultiRead]
        for v in values {
            msg.append(UInt8(v & 0xFF))
            msg.append(UInt8((v >> 8) & 0xFF))
        }
        return wrapMessage(msg, maxFragmentPayload: maxFragmentPayload)
    }

    public static func readWordReply(address: UInt16, value: UInt16) -> Data {
        let msg: [UInt8] = [
            YanxinBLEConstants.deviceID,
            YanxinBLEConstants.cmdRead,
            UInt8(address & 0xFF),
            UInt8((address >> 8) & 0xFF),
            UInt8(value & 0xFF),
            UInt8((value >> 8) & 0xFF)
        ]
        return wrapMessage(msg, maxFragmentPayload: 18)[0]
    }

    public static func readStringReply(address: UInt16, text: String, maxFragmentPayload: Int = 18) -> [Data] {
        var msg: [UInt8] = [
            YanxinBLEConstants.deviceID,
            YanxinBLEConstants.cmdRead,
            UInt8(address & 0xFF),
            UInt8((address >> 8) & 0xFF)
        ]
        msg.append(contentsOf: text.utf8.prefix(32))
        msg.append(0x00)
        return wrapMessage(msg, maxFragmentPayload: maxFragmentPayload)
    }

    private static func putU16LE(_ buf: inout [UInt8], _ offset: Int, _ val: UInt16) {
        buf[offset] = UInt8(val & 0xFF)
        buf[offset + 1] = UInt8((val >> 8) & 0xFF)
    }

    private static func putU32LE(_ buf: inout [UInt8], _ offset: Int, _ val: UInt32) {
        buf[offset] = UInt8(val & 0xFF)
        buf[offset + 1] = UInt8((val >> 8) & 0xFF)
        buf[offset + 2] = UInt8((val >> 16) & 0xFF)
        buf[offset + 3] = UInt8((val >> 24) & 0xFF)
    }
}
