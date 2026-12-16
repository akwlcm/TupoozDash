// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).
// Modified 2026-12-04 by chang797 for upstream review.

import Foundation

/// Read-only dual-generation driver for ANT BMS (蚂蚁智能保护板).
/// Reference: `patman15/aiobmsble` (`ant_bms.py` & `ant_leg_bms.py`, Apache-2.0) and
/// `syssi/esphome-ant-bms` (Apache-2.0).
///
/// Automatically handles both protocol generations on compatible ANT GATT channels:
/// 1. New ANT (`7E A1`, ANT-BLE24* / ANT-BLE3*): command `7E A1 01 00 00 BE <CRC16-Modbus LE> AA 55`
/// 2. Legacy ANT (`DB DB`, ANT-BLE0* / 1* / 22*): command `DB DB 00 00 00 00` -> 140B `AA 55 AA FF ...`
public final class ANTBMSDriver: BMSDriver {
    public enum SubProtocol: String, Sendable {
        case modern7EA1
        case legacyAA55
    }

    static let additionalChannels: [BMSBLEChannel] = [
        .init(service: "FFE2", write: "FFE3", notify: "FFE3"),
        .init(service: "FFE4", write: "FFE5", notify: "FFE5"),
        .init(service: "FFE0", write: "FFE2", notify: "FFE3"),
        .init(service: "FFE0", write: "FFE3", notify: "FFE2"),
        .init(service: "FFE0", write: "FFE4", notify: "FFE5"),
        .init(service: "FFE0", write: "FFE5", notify: "FFE4"),
        .init(service: "FFF0", write: "FFF3", notify: "FFF4"),
        .init(service: "FFF0", write: "FFF4", notify: "FFF3"),
        .init(service: "FFF0", write: "FFF3", notify: "FFF3"),
        .init(service: "FFF0", write: "FFF4", notify: "FFF4"),
        .init(service: "FFF0", write: "FFF2", notify: "FFF1"),
        .init(service: "FFF0", write: "FFF1", notify: "FFF2"),
        .init(service: "FFF0", write: "FFF1", notify: "FFF1"),
        .init(service: "FFF3", write: "FFF4", notify: "FFF4"),
        .init(service: "FFF3", write: "FFF3", notify: "FFF4"),
        .init(service: "FFF3", write: "FFF4", notify: "FFF3")
    ]

    public static let bleProfileStatic = BMSBLEProfile(
        preferredServiceUUIDs: ["FFE0"],
        fallbackServiceUUIDs: [],
        preferredNotifyUUIDs: ["FFE1"],
        preferredWriteUUIDs: ["FFE1", "FFE2"],
        nameHintPrefixes: ["ANT-BLE", "ANT_BLE", "ANTBMS", "ANT-", "ANT_", "蚂蚁"],
        manufacturerIDs: [],
        skipMtuRequest: true,
        allowAnyNotifyCharacteristicFallback: true,
        additionalChannels: additionalChannels
    )

    public static func looksLikeANTDeviceName(_ rawName: String) -> Bool {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed.contains("蚂蚁") { return true }
        let upper = trimmed.uppercased()
        if upper.hasPrefix("ANT-BLE") || upper.hasPrefix("ANT_BLE") || upper.hasPrefix("ANTBMS")
            || upper.hasPrefix("ANT-") || upper.hasPrefix("ANT_") {
            return true
        }
        if upper.hasPrefix("ANT"), upper.count >= 4 {
            let fourth = upper[upper.index(upper.startIndex, offsetBy: 3)]
            if fourth.isASCII && fourth.isNumber {
                return true
            }
        }
        return false
    }

    /// Strictly read-only New ANT status query (`cmd=0x01, adr=0x0000, len=0xBE`).
    public static func makeModernReadCommand(cmd: UInt8 = 0x01, addr: UInt16 = 0x0000, length: UInt8 = 0xBE) -> Data {
        var frame: [UInt8] = [
            0x7E, 0xA1, cmd,
            UInt8(addr & 0xFF), UInt8((addr >> 8) & 0xFF),
            length
        ]
        let crc = BMSChecksum.crc16Modbus(frame[1...])
        frame.append(UInt8(crc & 0xFF))
        frame.append(UInt8((crc >> 8) & 0xFF))
        frame.append(0xAA)
        frame.append(0x55)
        return Data(frame)
    }

    public static let modernStatusCommand: Data = makeModernReadCommand()
    public static let legacyStatusCommand: Data = Data([0xDB, 0xDB, 0x00, 0x00, 0x00, 0x00])

    public var kind: BMSKind { .ant }
    public var bleProfile: BMSBLEProfile { Self.bleProfileStatic }

    private var frameBuffer: [UInt8] = []
    private var preferredOrder: [SubProtocol] = [.modern7EA1, .legacyAA55]
    private var lockedSubProtocol: SubProtocol?
    private var probeIndex: Int = 0
    private var lastSwitchUptime: TimeInterval = 0

    public init() {}

    public func reset() {
        frameBuffer.removeAll(keepingCapacity: true)
        preferredOrder = [.modern7EA1, .legacyAA55]
        lockedSubProtocol = nil
        probeIndex = 0
        lastSwitchUptime = 0
    }

    public func onConnected(deviceName: String, activeServiceUUID: String?) {
        let upper = deviceName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if upper.hasPrefix("ANT-BLE0") || upper.hasPrefix("ANT-BLE1") || upper.hasPrefix("ANT-BLE22")
            || upper.hasPrefix("ANT_BLE0") || upper.hasPrefix("ANT_BLE1") || upper.hasPrefix("ANT_BLE22") {
            preferredOrder = [.legacyAA55, .modern7EA1]
        } else {
            preferredOrder = [.modern7EA1, .legacyAA55]
        }
        lockedSubProtocol = nil
        probeIndex = 0
        lastSwitchUptime = 0
    }

    public func matchConfidence(for device: BLEDiscoveredDevice) -> Int {
        var score = 0
        let hasANTService = device.advertisedServiceUUIDs.contains { uuid in
            Self.bleProfileStatic.allCandidateServiceUUIDs.contains { BMSChecksum.uuidMatches(uuid, expected: $0) }
        }
        if Self.looksLikeANTDeviceName(device.name) {
            score += 90
        }
        if hasANTService && score > 0 { score += 15 }
        return score
    }

    public func initialHandshakeFrames() -> [Data] {
        [command(for: preferredOrder[0])]
    }

    public func nextPollFrames(
        uptime: TimeInterval,
        connectedAtUptime: TimeInterval,
        lastValidFrameUptime: TimeInterval?,
        lastPollUptime: TimeInterval?,
        pollIntervalSec: TimeInterval
    ) -> [Data] {
        if let locked = lockedSubProtocol {
            let lastSent = lastPollUptime ?? connectedAtUptime
            guard (uptime - lastSent) >= pollIntervalSec else { return [] }
            return [command(for: locked)]
        }

        // Not locked yet: alternate between modern 7E A1 and legacy DB DB every 1.6s
        let ref = lastSwitchUptime > 0 ? lastSwitchUptime : connectedAtUptime
        guard (uptime - ref) >= 1.6 else { return [] }
        lastSwitchUptime = uptime
        probeIndex = (probeIndex + 1) % preferredOrder.count
        return [command(for: preferredOrder[probeIndex])]
    }

    private func command(for sub: SubProtocol) -> Data {
        switch sub {
        case .modern7EA1: return Self.modernStatusCommand
        case .legacyAA55: return Self.legacyStatusCommand
        }
    }

    public func ingestNotification(
        _ chunk: Data,
        into telemetry: inout BMSTelemetry,
        now: Date,
        uptime: TimeInterval
    ) -> BMSDecodeResult {
        let bytes = [UInt8](chunk)
        guard !bytes.isEmpty else { return BMSDecodeResult() }

        // Payload can contain either header at a BLE notification boundary. Frame length and checksum determine alignment.
        frameBuffer.append(contentsOf: bytes)
        var result = BMSDecodeResult()

        while !frameBuffer.isEmpty {
            // Check Modern ANT (`7E A1`)
            if frameBuffer.count >= 2 && frameBuffer[0] == 0x7E && frameBuffer[1] == 0xA1 {
                guard frameBuffer.count >= 10 else { break }
                let expLen = Int(frameBuffer[5]) + 10
                guard expLen >= 10 && expLen <= 400 else {
                    frameBuffer.removeFirst(2)
                    result.droppedBytes += 2
                    continue
                }
                guard frameBuffer.count >= expLen else { break }
                let frame = Array(frameBuffer[0..<expLen])
                if frame[expLen - 2] != 0xAA || frame[expLen - 1] != 0x55 {
                    frameBuffer.removeFirst(2)
                    result.droppedBytes += 2
                    continue
                }
                let expectedCrc = BMSChecksum.crc16Modbus(frame[1..<(expLen - 4)])
                let actualCrc = BMSChecksum.readUInt16LE(frame, at: expLen - 4)
                if expectedCrc != actualCrc {
                    frameBuffer.removeFirst(2)
                    result.droppedBytes += 2
                    continue
                }
                frameBuffer.removeFirst(expLen)
                if frame[2] == 0x11, frame[3] == 0, frame[4] == 0 {
                    parseModernStatusFrame(frame, into: &telemetry, now: now, uptime: uptime, result: &result)
                }
                continue
            }

            // Check Legacy ANT (`AA 55 AA FF`, fixed 140 bytes)
            if frameBuffer.count >= 4
                && frameBuffer[0] == 0xAA && frameBuffer[1] == 0x55
                && frameBuffer[2] == 0xAA && frameBuffer[3] == 0xFF {
                guard frameBuffer.count >= 140 else { break }
                let frame = Array(frameBuffer[0..<140])
                let expectedCrc = BMSChecksum.sum16(frame[4..<138])
                let actualCrc = BMSChecksum.readUInt16BE(frame, at: 138)
                if expectedCrc != actualCrc {
                    frameBuffer.removeFirst(4)
                    result.droppedBytes += 4
                    continue
                }
                frameBuffer.removeFirst(140)
                parseLegacyStatusFrame(frame, into: &telemetry, now: now, uptime: uptime, result: &result)
                continue
            }

            // Otherwise advance to next candidate header (`7E A1` or `AA 55 AA FF`)
            if let nextIdx = findNextHeader(in: frameBuffer, from: 1) {
                frameBuffer.removeFirst(nextIdx)
                result.droppedBytes += nextIdx
            } else {
                let keep = min(3, frameBuffer.count)
                let drop = frameBuffer.count - keep
                if drop > 0 {
                    frameBuffer.removeFirst(drop)
                    result.droppedBytes += drop
                }
                break
            }
        }

        if frameBuffer.count > 512 {
            let drop = frameBuffer.count - 140
            frameBuffer.removeFirst(drop)
            result.droppedBytes += drop
        }
        return result
    }

    private func findNextHeader(in buf: [UInt8], from start: Int) -> Int? {
        guard start < buf.count else { return nil }
        for i in start..<buf.count {
            if i + 1 < buf.count && buf[i] == 0x7E && buf[i + 1] == 0xA1 {
                return i
            }
            if i + 3 < buf.count && buf[i] == 0xAA && buf[i + 1] == 0x55 && buf[i + 2] == 0xAA && buf[i + 3] == 0xFF {
                return i
            }
        }
        return nil
    }

    private func parseModernStatusFrame(
        _ frame: [UInt8],
        into telemetry: inout BMSTelemetry,
        now: Date,
        uptime: TimeInterval,
        result: inout BMSDecodeResult
    ) {
        guard frame.count >= 48 else { return }
        let tempCount = Int(frame[8])
        let cellCount = Int(frame[9])
        guard tempCount <= 16, (1...64).contains(cellCount) else { return }
        let dynStart = (tempCount + cellCount) * 2
        guard dynStart + 58 <= frame.count - 4 else { return }

        var cells: [Double] = []
        cells.reserveCapacity(cellCount)
        for i in 0..<cellCount {
            let pos = 34 + i * 2
            guard pos + 2 <= frame.count - 4 else { break }
            let mv = BMSChecksum.readUInt16LE(frame, at: pos) & 0x1fff
            if (500...6000).contains(mv) { cells.append(Double(mv) / 1000.0) }
        }

        var temps: [Double] = []
        var mosTemp: Double?
        let tempBase = 34 + cellCount * 2
        for i in 0..<(tempCount + 2) {
            let pos = tempBase + i * 2
            guard pos + 2 <= frame.count - 4 else { break }
            let c = Double(BMSChecksum.readInt16LE(frame, at: pos))
            if c != -40, c >= -45.0 && c <= 130.0 {
                if i == tempCount {
                    mosTemp = c
                } else if i < tempCount {
                    temps.append(c)
                }
            }
        }

        let voltage = Double(BMSChecksum.readUInt16LE(frame, at: dynStart + 38)) / 100.0
        // Modern ANT (`7E A1`) raw Int16 LE current is discharge-positive, charge/regen-negative
        // (same hardware convention as Legacy ANT 140B; negate into BMSTelemetry charge-positive convention).
        let rawCurrent = Double(BMSChecksum.readInt16LE(frame, at: dynStart + 40)) / 10.0
        let current = rawCurrent == 0 ? 0.0 : -rawCurrent
        let soc = Int(BMSChecksum.readUInt16LE(frame, at: dynStart + 42))
        guard voltage > 0, voltage <= 650, soc <= 100 else { return }
        lockedSubProtocol = .modern7EA1
        let disMosState = frame[dynStart + 46]
        let chgMosState = frame[dynStart + 47]
        let balState = frame[dynStart + 48]
        let designAh = Double(BMSChecksum.readUInt32LE(frame, at: dynStart + 50)) / 1_000_000.0
        let remainingAh = Double(BMSChecksum.readUInt32LE(frame, at: dynStart + 54)) / 1_000_000.0
        var deltaMv: Int?
        if dynStart + 84 <= frame.count - 4 {
            deltaMv = Int(BMSChecksum.readUInt16LE(frame, at: dynStart + 82))
        }

        let problemCode = Self.computeModernProblemCode(disState: disMosState, chgState: chgMosState)

        telemetry.socPercent = soc
        telemetry.packVoltageVolts = voltage
        telemetry.currentAmps = current
        telemetry.remainingCapacityAh = remainingAh
        telemetry.designCapacityAh = designAh
        telemetry.cellCount = cellCount > 0 ? cellCount : (cells.isEmpty ? nil : cells.count)
        telemetry.cellVoltagesVolts = cells
        telemetry.deltaCellMillivolts = deltaMv
        telemetry.temperaturesC = temps
        telemetry.mosfetTempC = mosTemp
        telemetry.chargeMosfetOn = (chgMosState == 0x01)
        telemetry.dischargeMosfetOn = (disMosState == 0x01)
        telemetry.balancingActive = (balState & 0x04) != 0
        telemetry.faultCode = UInt64(problemCode)
        telemetry.faultSummary = Self.formatFaultSummary(problemCode)
        telemetry.detectedKind = .ant
        telemetry.detectedProtocolLabel = "蚂蚁 BMS (新协议 7E A1)"
        telemetry.lastUpdatedAt = now
        telemetry.lastUpdatedUptime = uptime
        telemetry.refreshDerivedMetrics()

        result.validFrames += 1
        result.telemetryUpdated = true
        result.detectedKind = .ant
        result.protocolLabel = telemetry.detectedProtocolLabel
    }

    private func parseLegacyStatusFrame(
        _ frame: [UInt8],
        into telemetry: inout BMSTelemetry,
        now: Date,
        uptime: TimeInterval,
        result: inout BMSDecodeResult
    ) {
        guard frame.count == 140 else { return }

        let voltage = Double(BMSChecksum.readUInt16BE(frame, at: 4)) / 10.0
        let cellCount = Int(frame[123])
        let soc = Int(frame[74])
        guard (1...32).contains(cellCount), voltage > 0, voltage <= 650, soc <= 100 else { return }
        lockedSubProtocol = .legacyAA55
        var cells: [Double] = []
        cells.reserveCapacity(cellCount)
        for i in 0..<cellCount {
            let pos = 6 + i * 2
            guard pos + 2 <= 70 else { break }
            let mv = BMSChecksum.readUInt16BE(frame, at: pos)
            if (500...6000).contains(mv) { cells.append(Double(mv) / 1000.0) }
        }

        // Legacy ANT current is Int32 BE discharge-positive -> negate for charge-positive convention
        let rawCurrent = Double(BMSChecksum.readInt32BE(frame, at: 70)) / 10.0
        let current = rawCurrent == 0 ? 0.0 : -rawCurrent
        let designAh = Double(BMSChecksum.readUInt32BE(frame, at: 75)) / 1_000_000.0
        let remainingAh = Double(BMSChecksum.readUInt32BE(frame, at: 79)) / 1_000_000.0

        var temps: [Double] = []
        for i in 0..<6 {
            let c = Double(BMSChecksum.readInt16BE(frame, at: 91 + i * 2))
            if c >= -45.0 && c <= 130.0 {
                temps.append(c)
            }
        }

        let chgState = frame[103]
        let disState = frame[104]
        let balState = frame[105]
        let chgErr = (chgState == 0x01 || chgState == 0x04) ? UInt16(0) : (UInt16(chgState & 0x0F) << 8)
        let disErr = (disState == 0x01 || disState == 0x04 || disState == 0x0B) ? UInt16(0) : UInt16(disState & 0x0F)
        let problemCode = chgErr | disErr

        telemetry.socPercent = soc
        telemetry.packVoltageVolts = voltage
        telemetry.currentAmps = current
        telemetry.remainingCapacityAh = remainingAh
        telemetry.designCapacityAh = designAh > 0 ? designAh : telemetry.designCapacityAh
        telemetry.cellCount = cellCount > 0 ? cellCount : (cells.isEmpty ? nil : cells.count)
        telemetry.cellVoltagesVolts = cells
        telemetry.temperaturesC = temps
        telemetry.chargeMosfetOn = (chgState == 0x01)
        telemetry.dischargeMosfetOn = (disState == 0x01)
        telemetry.balancingActive = (balState & 0x04) != 0
        telemetry.faultCode = UInt64(problemCode)
        telemetry.faultSummary = Self.formatFaultSummary(problemCode)
        telemetry.detectedKind = .ant
        telemetry.detectedProtocolLabel = "蚂蚁 BMS (旧协议 140B)"
        telemetry.lastUpdatedAt = now
        telemetry.lastUpdatedUptime = uptime
        telemetry.refreshDerivedMetrics()

        result.validFrames += 1
        result.telemetryUpdated = true
        result.detectedKind = .ant
        result.protocolLabel = telemetry.detectedProtocolLabel
    }

    private static func computeModernProblemCode(disState: UInt8, chgState: UInt8) -> UInt16 {
        let chgPart: UInt16 = (chgState == 0x00 || chgState == 0x01 || chgState == 0x04 || chgState == 0x0D)
            ? 0 : (UInt16(chgState) << 8)
        let disPart: UInt16 = (disState <= 0x01 || disState == 0x0B) ? 0 : UInt16(disState)
        return chgPart | disPart
    }

    private static func formatFaultSummary(_ code: UInt16) -> String? {
        guard code != 0 else { return nil }
        var tags: [String] = []
        let dis = code & 0xFF
        let chg = (code >> 8) & 0xFF
        switch dis {
        case 0x02: tags.append("单体欠压")
        case 0x03, 0x04: tags.append("放电过流")
        case 0x05, 0x10: tags.append("总压欠压")
        case 0x06, 0x0A: tags.append("放电过温")
        case 0x07: tags.append("MOS 过温")
        case 0x0C: tags.append("短路保护")
        case 0x0F: tags.append("放电 MOS 锁定")
        case 0x11: tags.append("放电低温")
        case 0x12: tags.append("压差过大")
        case 0: break
        default: tags.append(String(format: "放电保护 0x%02X", dis))
        }
        switch chg {
        case 0x02, 0x0F: tags.append("单体过压")
        case 0x03: tags.append("充电过流")
        case 0x05: tags.append("总压过压")
        case 0x06: tags.append("充电过温")
        case 0x0E: tags.append("充电 MOS 锁定")
        case 0x10: tags.append("充电低温")
        case 0: break
        default: tags.append(String(format: "充电保护 0x%02X", chg))
        }
        return tags.isEmpty ? nil : tags.joined(separator: " / ")
    }
}
