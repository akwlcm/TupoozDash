// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Strictly read-only BLE driver for Lanbao (蓝宝 / BLUEBABE) FA50 dual-table metering modules.
/// Protocol layout references the open-source MIT `maibms` (`LanBaoProtocol`) and `xmz28/CarWithin` read-only specs.
///
/// Protocol notes:
/// - Service `FFE0`, Notify `FFE1`, Write `FFE2` (fallback `FFE1` for merged UART bridges).
/// - 19-byte strictly read-only poll requests:
///   `[FA, 50, 28, A0, 15, 00, 09, M0..M5 (6B match code), cmd (0x01|0x02), 0x00, len (111|134), crcHi, crcLo, E5]`
///   - CRC-16 uses reflected polynomial `0xC328`, init `0xFFFF`, appended Big-Endian before tail `0xE5`.
///   - `cmd = 0x01` (len `111`) returns a 130-byte main realtime frame (pack voltage, current, SOC, remaining Ah,
///     temperature, relayed BMS brand/name, highest/lowest cell voltage & delta).
///   - `cmd = 0x02` (len `134`) returns a 153-byte auxiliary info frame (serial number, HW/SW version, cell count,
///     design capacity Ah, cycle count).
/// - Never emits settings, calibration, password-change, or MOS/relay control commands.
public final class LanbaoBMSDriver: BMSDriver {
    public static let bleProfileStatic = BMSBLEProfile(
        preferredServiceUUIDs: ["FFE0"],
        fallbackServiceUUIDs: [],
        preferredNotifyUUIDs: ["FFE1"],
        preferredWriteUUIDs: ["FFE2", "FFE1"],
        nameHintPrefixes: ["BLUEBABE", "BLUE", "LB", "蓝宝"],
        manufacturerIDs: [],
        skipMtuRequest: true,
        allowAnyNotifyCharacteristicFallback: true
    )

    public static let crcPolynomial: UInt16 = 0xC328
    public static let defaultMatchCodeBytes: [UInt8] = [6, 6, 6, 6, 6, 6]
    public static let requestHeaderPrefix: [UInt8] = [0xFA, 0x50, 0x28, 0xA0, 0x15, 0x00, 0x09]
    public static let mainCommandCode: UInt8 = 0x01
    public static let auxCommandCode: UInt8 = 0x02
    public static let mainDataLength: UInt8 = 111
    public static let auxDataLength: UInt8 = 134
    public static let mainFrameLength: Int = 130
    public static let auxFrameLength: Int = 153
    public static let frameHeaderLength: Int = 16
    public static let frameTail: UInt8 = 0xE5

    /// Parses user-supplied match code into 6 wire bytes.
    /// Accepts:
    /// - 6 ASCII decimal digits (e.g. `"666666"` -> `[6, 6, 6, 6, 6, 6]`, `"123456"` -> `[1, 2, 3, 4, 5, 6]`)
    /// - 12 hex characters (optionally separated by spaces/`:`/`-`, e.g. `"06 06 06 06 06 06"` -> `[6, 6, 6, 6, 6, 6]`)
    /// Falls back safely to factory default `[6, 6, 6, 6, 6, 6]` when blank or malformed.
    public static func parseMatchCode(_ raw: String?) -> [UInt8] {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return defaultMatchCodeBytes
        }
        let utf8 = Array(trimmed.utf8)
        if utf8.count == 6, utf8.allSatisfy({ (48...57).contains($0) }) {
            return utf8.map { $0 - 48 }
        }
        let compact = trimmed
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: ":", with: "")
            .replacingOccurrences(of: "-", with: "")
        if let hex = parseHexBytes(compact), hex.count == 6 {
            return hex
        }
        return defaultMatchCodeBytes
    }

    /// Returns `true` when `raw` is empty (factory default) or a valid 6-digit / 6-byte-hex match code.
    public static func isValidMatchCodeInput(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }
        let utf8 = Array(trimmed.utf8)
        if utf8.count == 6, utf8.allSatisfy({ (48...57).contains($0) }) {
            return true
        }
        let compact = trimmed
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: ":", with: "")
            .replacingOccurrences(of: "-", with: "")
        return parseHexBytes(compact)?.count == 6
    }

    /// Strictly read-only 19-byte FA50 request builder (`0x01` main table or `0x02` auxiliary table only).
    public static func makeReadCommand(
        command: UInt8,
        matchCodeBytes: [UInt8] = defaultMatchCodeBytes
    ) -> Data {
        let safeCmd: UInt8 = (command == auxCommandCode) ? auxCommandCode : mainCommandCode
        let expectedLen: UInt8 = (safeCmd == auxCommandCode) ? auxDataLength : mainDataLength
        let safeMatch = (matchCodeBytes.count == 6) ? matchCodeBytes : defaultMatchCodeBytes

        var frame = requestHeaderPrefix
        frame.append(contentsOf: safeMatch)
        frame.append(safeCmd)
        frame.append(0x00)
        frame.append(expectedLen)

        let crc = BMSChecksum.crc16Reflected(frame[...], polynomial: crcPolynomial)
        frame.append(UInt8((crc >> 8) & 0xFF))
        frame.append(UInt8(crc & 0xFF))
        frame.append(frameTail)
        return Data(frame)
    }

    public static let defaultMainCommand: Data = makeReadCommand(command: mainCommandCode)
    public static let defaultAuxCommand: Data = makeReadCommand(command: auxCommandCode)

    /// Boundary read-only whitelist check verifying that `data` is a legal 19-byte FA50 read-only query frame.
    public static func isPermittedReadOnlyCommand(_ data: Data) -> Bool {
        let b = [UInt8](data)
        guard b.count == 19 else { return false }
        guard Array(b.prefix(7)) == requestHeaderPrefix else { return false }
        guard b[14] == 0x00 else { return false }
        let validCmdLen = (b[13] == mainCommandCode && b[15] == mainDataLength)
            || (b[13] == auxCommandCode && b[15] == auxDataLength)
        guard validCmdLen else { return false }
        guard b[18] == frameTail else { return false }
        let expectedCrc = BMSChecksum.crc16Reflected(b[0..<16], polynomial: crcPolynomial)
        let actualCrc = BMSChecksum.readUInt16BE(b, at: 16)
        return expectedCrc == actualCrc
    }

    /// Maps Lanbao's relayed BMS brand byte (`d[50]`) to a concise Chinese/brand label.
    public static func relayBrandName(for code: UInt8) -> String? {
        switch code {
        case 1: return "ANT"
        case 2: return "彦阳"
        case 3: return "极空"
        case 4: return "JBD"
        default: return nil
        }
    }

    /// Best-effort name check used for GATT characteristic preference and auto-probe ordering.
    public static func looksLikeLanbaoDeviceName(_ rawName: String) -> Bool {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed.contains("蓝宝") { return true }
        let upper = trimmed.uppercased()
        if upper.hasPrefix("BLUEBABE") { return true }
        if upper.hasPrefix("BLUE") && !upper.hasPrefix("BLUETOOTH") { return true }
        if upper.hasPrefix("LB-") || upper.hasPrefix("LB_") { return true }
        if upper.hasPrefix("LB"), upper.count >= 4 {
            let suffix = upper.dropFirst(2)
            if suffix.allSatisfy({ $0.isASCII && ($0.isNumber || ("A"..."F").contains($0)) }) {
                return true
            }
        }
        return false
    }

    public var kind: BMSKind { .lanbao }
    public var bleProfile: BMSBLEProfile { Self.bleProfileStatic }

    public let matchCodeBytes: [UInt8]
    private let mainCommand: Data
    private let auxCommand: Data

    private var frameBuffer: [UInt8] = []
    private var pendingCommand: UInt8?
    private var pendingSentUptime: TimeInterval?
    private var cycleCounter: Int = 0
    private var lastMainPollUptime: TimeInterval?
    private var lastAuxReceivedUptime: TimeInterval?
    private var needsAuxFollowUp: Bool = false
    private var hasReceivedMainFrame: Bool = false

    private var cachedSerialNumber: String?
    private var cachedHardwareVersion: String?
    private var cachedSoftwareVersion: String?
    private var cachedRelayBrand: String?
    private var cachedRelayName: String?

    public init(matchCode: String = "") {
        let parsed = Self.parseMatchCode(matchCode)
        self.matchCodeBytes = parsed
        self.mainCommand = Self.makeReadCommand(command: Self.mainCommandCode, matchCodeBytes: parsed)
        self.auxCommand = Self.makeReadCommand(command: Self.auxCommandCode, matchCodeBytes: parsed)
    }

    public func reset() {
        frameBuffer.removeAll(keepingCapacity: true)
        pendingCommand = nil
        pendingSentUptime = nil
        cycleCounter = 0
        lastMainPollUptime = nil
        lastAuxReceivedUptime = nil
        needsAuxFollowUp = false
        hasReceivedMainFrame = false
        cachedSerialNumber = nil
        cachedHardwareVersion = nil
        cachedSoftwareVersion = nil
        cachedRelayBrand = nil
        cachedRelayName = nil
    }

    public func matchConfidence(for device: BLEDiscoveredDevice) -> Int {
        var score = 0
        let rawName = device.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let upper = rawName.uppercased()
        let hasFFE0 = device.advertisedServiceUUIDs.contains { BMSChecksum.uuidMatches($0, expected: "FFE0") }

        if upper.hasPrefix("BLUEBABE") || rawName.contains("蓝宝") {
            score += 95
        } else if !device.advertisesNUS && upper.hasPrefix("BLUE") && !upper.hasPrefix("BLUETOOTH") {
            score += hasFFE0 ? 85 : 65
        } else if !device.advertisesNUS && (upper.hasPrefix("LB-") || upper.hasPrefix("LB_") || matchesLanbaoCompactPrefix(upper)) {
            score += hasFFE0 ? 85 : 65
        } else if !device.advertisesNUS && upper.hasPrefix("LB") {
            if hasFFE0 {
                score += 75
            } else if upper.count <= 16 {
                score += 40
            }
        }

        if hasFFE0 && score >= 90 {
            score += 5
        }
        return score
    }

    public func initialHandshakeFrames() -> [Data] {
        frameBuffer.removeAll(keepingCapacity: true)
        cycleCounter = 0
        lastMainPollUptime = nil
        needsAuxFollowUp = true
        pendingCommand = Self.mainCommandCode
        pendingSentUptime = nil
        guard Self.isPermittedReadOnlyCommand(mainCommand) else { return [] }
        return [mainCommand]
    }

    public func nextPollFrames(
        uptime: TimeInterval,
        connectedAtUptime: TimeInterval,
        lastValidFrameUptime: TimeInterval?,
        lastPollUptime: TimeInterval?,
        pollIntervalSec: TimeInterval
    ) -> [Data] {
        let lastSent = pendingSentUptime ?? lastPollUptime ?? connectedAtUptime

        // Keep single request in flight so 9600-bps BLE UART bridges never collide.
        if let active = pendingCommand {
            guard (uptime - lastSent) >= 1.5 else { return [] }
            if !hasReceivedMainFrame && lastValidFrameUptime == nil {
                pendingCommand = Self.mainCommandCode
                pendingSentUptime = uptime
                guard Self.isPermittedReadOnlyCommand(mainCommand) else { return [] }
                return [mainCommand]
            }
            pendingCommand = nil
            pendingSentUptime = nil
            if active == Self.auxCommandCode {
                needsAuxFollowUp = false
            }
        }

        // Send auxiliary info/capacity follow-up shortly after main realtime reply completes.
        if needsAuxFollowUp && hasReceivedMainFrame {
            guard (uptime - lastSent) >= 0.25 else { return [] }
            needsAuxFollowUp = false
            pendingCommand = Self.auxCommandCode
            pendingSentUptime = uptime
            guard Self.isPermittedReadOnlyCommand(auxCommand) else { return [] }
            return [auxCommand]
        }

        // Periodic main realtime poll.
        let cycleRef = lastMainPollUptime ?? lastPollUptime ?? connectedAtUptime
        guard (uptime - cycleRef) >= pollIntervalSec else { return [] }

        cycleCounter += 1
        lastMainPollUptime = uptime
        let auxRefreshInterval = max(15.0, pollIntervalSec * 4.0)
        if let lastAux = lastAuxReceivedUptime {
            if (uptime - lastAux) >= auxRefreshInterval || (cycleCounter % 5 == 0) {
                needsAuxFollowUp = true
            }
        } else if cycleCounter <= 2 || (cycleCounter % 5 == 0) {
            needsAuxFollowUp = true
        }

        pendingCommand = Self.mainCommandCode
        pendingSentUptime = uptime
        guard Self.isPermittedReadOnlyCommand(mainCommand) else { return [] }
        return [mainCommand]
    }

    public func ingestNotification(
        _ chunk: Data,
        into telemetry: inout BMSTelemetry,
        now: Date,
        uptime: TimeInterval
    ) -> BMSDecodeResult {
        let bytes = [UInt8](chunk)
        guard !bytes.isEmpty else { return BMSDecodeResult() }

        frameBuffer.append(contentsOf: bytes)
        var result = BMSDecodeResult()

        while !frameBuffer.isEmpty {
            if frameBuffer[0] != 0xFA {
                if let nextStart = frameBuffer.dropFirst().firstIndex(of: 0xFA) {
                    frameBuffer.removeFirst(nextStart)
                    result.droppedBytes += nextStart
                    continue
                } else {
                    result.droppedBytes += frameBuffer.count
                    frameBuffer.removeAll(keepingCapacity: true)
                    break
                }
            }

            guard frameBuffer.count >= 5 else { break }
            guard frameBuffer[1] == 0x50 && frameBuffer[4] == 0x15 else {
                frameBuffer.removeFirst()
                result.droppedBytes += 1
                continue
            }

            guard frameBuffer.count >= Self.mainFrameLength else { break }

            if let matchedSize = matchValidFrameSize(in: frameBuffer, at: 0) {
                let frame = Array(frameBuffer[0..<matchedSize])
                frameBuffer.removeFirst(matchedSize)
                let payload = Array(frame[Self.frameHeaderLength..<(matchedSize - 3)])
                if matchedSize == Self.auxFrameLength {
                    decodeAuxFrame(payload, into: &telemetry, now: now, uptime: uptime, result: &result)
                } else {
                    decodeMainFrame(payload, into: &telemetry, now: now, uptime: uptime, result: &result)
                }
                continue
            }

            // If a truncated/corrupt FA50 prefix sits ahead of an already-complete CRC-verified frame
            // (total buffer 130..152 bytes), drop the proven-invalid prefix immediately instead of stalling.
            if let embeddedIdx = findEmbeddedValidFrameStart(in: frameBuffer) {
                frameBuffer.removeFirst(embeddedIdx)
                result.droppedBytes += embeddedIdx
                continue
            }

            // If buffer already holds >= 153 bytes and matched neither 130B nor 153B CRC, advance past false header.
            if frameBuffer.count >= Self.auxFrameLength {
                frameBuffer.removeFirst()
                result.droppedBytes += 1
                continue
            }

            // 130 <= count < 153: could still be an in-flight 153-byte auxiliary frame waiting for tail chunks.
            break
        }

        if frameBuffer.count > 1024 {
            let drop = frameBuffer.count - 256
            frameBuffer.removeFirst(drop)
            result.droppedBytes += drop
        }
        return result
    }

    // MARK: - Frame Validation & Decoders

    private func matchValidFrameSize(in buf: [UInt8], at offset: Int) -> Int? {
        let available = buf.count - offset
        guard available >= Self.mainFrameLength else { return nil }
        guard buf[offset] == 0xFA, buf[offset + 1] == 0x50, buf[offset + 4] == 0x15 else { return nil }
        for size in [Self.mainFrameLength, Self.auxFrameLength] {
            guard available >= size else { continue }
            guard buf[offset + size - 1] == Self.frameTail else { continue }
            let expectedCrc = BMSChecksum.crc16Reflected(buf[offset..<(offset + size - 3)], polynomial: Self.crcPolynomial)
            let actualCrc = BMSChecksum.readUInt16BE(buf, at: offset + size - 3)
            if expectedCrc == actualCrc {
                return size
            }
        }
        return nil
    }

    private func findEmbeddedValidFrameStart(in buf: [UInt8]) -> Int? {
        guard buf.count > Self.mainFrameLength else { return nil }
        let maxStart = buf.count - Self.mainFrameLength
        for idx in 1...maxStart {
            if buf[idx] == 0xFA && matchValidFrameSize(in: buf, at: idx) != nil {
                return idx
            }
        }
        return nil
    }

    private func decodeMainFrame(
        _ d: [UInt8],
        into telemetry: inout BMSTelemetry,
        now: Date,
        uptime: TimeInterval,
        result: inout BMSDecodeResult
    ) {
        guard d.count >= Int(Self.mainDataLength) else { return }

        let voltageVolts = Double(BMSChecksum.readUInt16BE(d, at: 0)) / 100.0
        let rawSocDeci = Int(BMSChecksum.readUInt16BE(d, at: 6))
        let socPercent = rawSocDeci / 10
        guard voltageVolts > 0.0, voltageVolts <= 650.0, rawSocDeci <= 1009, socPercent <= 100 else {
            return
        }

        // Lanbao FA50 current (Int32 BE, 0.01A) retains factory sign: positive = charging, negative = discharging,
        // matching BMSTelemetry directly (users with reversed shunts can flip via `invertCurrentDirection`).
        let rawCurrentCentiA = BMSChecksum.readInt32BE(d, at: 2)
        let currentAmps = rawCurrentCentiA == 0 ? 0.0 : (Double(rawCurrentCentiA) / 100.0)

        let tempC = Double(Int8(bitPattern: d[14]))
        let remainingAh = Double(BMSChecksum.readUInt32BE(d, at: 15)) / 100_000.0
        let relayBrand = Self.relayBrandName(for: d[50])
        let relayName = Self.cleanAscii(d, start: 57, count: 25)
        let maxCellV = Double(BMSChecksum.readUInt16BE(d, at: 82)) / 1000.0
        let minCellV = Double(BMSChecksum.readUInt16BE(d, at: 84)) / 1000.0
        let deltaMv = Int(BMSChecksum.readUInt16BE(d, at: 86))

        telemetry.packVoltageVolts = voltageVolts
        telemetry.currentAmps = currentAmps
        telemetry.socPercent = min(100, max(0, socPercent))
        if remainingAh >= 0.0 && remainingAh <= 2000.0 {
            telemetry.remainingCapacityAh = remainingAh
        }
        if tempC >= -40.0 && tempC <= 120.0 {
            telemetry.temperaturesC = [tempC]
        }

        // Lanbao does not expose a per-cell array; only min/max cell and delta when relaying a BMS.
        telemetry.cellVoltagesVolts = []
        if maxCellV >= 0.5 && maxCellV <= 5.5 && minCellV >= 0.5 && minCellV <= 5.5 && maxCellV >= minCellV {
            telemetry.maxCellVolts = maxCellV
            telemetry.minCellVolts = minCellV
            if deltaMv >= 0 && deltaMv <= 5000 {
                telemetry.deltaCellMillivolts = deltaMv
            } else {
                telemetry.deltaCellMillivolts = max(0, Int(((maxCellV - minCellV) * 1000.0).rounded()))
            }
        } else {
            telemetry.maxCellVolts = nil
            telemetry.minCellVolts = nil
            telemetry.deltaCellMillivolts = (deltaMv > 0 && deltaMv <= 5000) ? deltaMv : nil
        }

        cachedRelayBrand = relayBrand
        cachedRelayName = relayName.isEmpty ? nil : relayName

        stampProtocolMeta(into: &telemetry, now: now, uptime: uptime)
        telemetry.refreshDerivedMetrics()

        hasReceivedMainFrame = true
        pendingCommand = nil
        pendingSentUptime = nil

        result.validFrames += 1
        result.telemetryUpdated = true
        result.detectedKind = .lanbao
        result.protocolLabel = telemetry.detectedProtocolLabel
    }

    private func decodeAuxFrame(
        _ d: [UInt8],
        into telemetry: inout BMSTelemetry,
        now: Date,
        uptime: TimeInterval,
        result: inout BMSDecodeResult
    ) {
        guard d.count >= Int(Self.auxDataLength) else { return }

        let serial = Self.cleanAscii(d, start: 0, count: 16)
        let hwVer = Self.cleanAscii(d, start: 16, count: 8)
        let swVer = Self.cleanAscii(d, start: 24, count: 8)
        let cellCount = Int(d[47])
        let designAh = Double(BMSChecksum.readUInt32BE(d, at: 48)) / 1000.0
        let cycleCount = Int(BMSChecksum.readUInt16BE(d, at: 57))

        if !serial.isEmpty { cachedSerialNumber = serial }
        if !hwVer.isEmpty { cachedHardwareVersion = hwVer }
        if !swVer.isEmpty { cachedSoftwareVersion = swVer }

        if (1...48).contains(cellCount) {
            telemetry.cellCount = cellCount
        }
        if designAh > 0.0 && designAh <= 2000.0 {
            telemetry.designCapacityAh = designAh
        }
        if cycleCount > 0 && cycleCount < 65_535 {
            telemetry.cycleCount = cycleCount
        }

        stampProtocolMeta(into: &telemetry, now: now, uptime: uptime)

        lastAuxReceivedUptime = uptime
        pendingCommand = nil
        pendingSentUptime = nil

        result.validFrames += 1
        result.telemetryUpdated = telemetry.hasValidBatteryData
        result.detectedKind = .lanbao
        result.protocolLabel = telemetry.detectedProtocolLabel
    }

    private func stampProtocolMeta(into telemetry: inout BMSTelemetry, now: Date, uptime: TimeInterval) {
        telemetry.detectedKind = .lanbao
        if let brand = cachedRelayBrand {
            telemetry.detectedProtocolLabel = "蓝宝 FA50（中继：\(brand)）"
        } else {
            telemetry.detectedProtocolLabel = "蓝宝 FA50"
        }
        if let relayName = cachedRelayName, !relayName.isEmpty {
            telemetry.deviceModel = relayName
        } else if let sn = cachedSerialNumber, !sn.isEmpty {
            telemetry.deviceModel = sn
        }
        if let sw = cachedSoftwareVersion, let hw = cachedHardwareVersion {
            telemetry.firmwareVersion = "\(sw) / HW \(hw)"
        } else if let sw = cachedSoftwareVersion {
            telemetry.firmwareVersion = sw
        } else if let hw = cachedHardwareVersion {
            telemetry.firmwareVersion = "HW \(hw)"
        }
        telemetry.lastUpdatedAt = now
        telemetry.lastUpdatedUptime = uptime
    }

    private func matchesLanbaoCompactPrefix(_ upper: String) -> Bool {
        guard upper.hasPrefix("LB"), upper.count >= 6 else { return false }
        let suffix = upper.dropFirst(2)
        return suffix.allSatisfy { $0.isASCII && ($0.isNumber || ("A"..."F").contains($0)) }
    }

    private static func cleanAscii(_ b: [UInt8], start: Int, count: Int) -> String {
        guard start >= 0, start < b.count, count > 0 else { return "" }
        let end = min(b.count, start + count)
        var bytes: [UInt8] = []
        bytes.reserveCapacity(end - start)
        for idx in start..<end {
            let v = b[idx]
            if v == 0 { break }
            if (0x20...0x7E).contains(v) {
                bytes.append(v)
            }
        }
        return String(bytes: bytes, encoding: .ascii)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private static func parseHexBytes(_ s: String) -> [UInt8]? {
        let chars = Array(s.utf8)
        guard !chars.isEmpty, chars.count % 2 == 0, chars.count <= 64 else { return nil }
        var out: [UInt8] = []
        out.reserveCapacity(chars.count / 2)
        func nibble(_ b: UInt8) -> UInt8? {
            switch b {
            case 48...57: return b - 48
            case 65...70: return b - 55
            case 97...102: return b - 87
            default: return nil
            }
        }
        var idx = 0
        while idx < chars.count {
            guard let hi = nibble(chars[idx]), let lo = nibble(chars[idx + 1]) else { return nil }
            out.append((hi << 4) | lo)
            idx += 2
        }
        return out
    }
}
