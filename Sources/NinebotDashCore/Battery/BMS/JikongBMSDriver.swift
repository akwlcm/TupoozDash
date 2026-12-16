// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Read-only driver for JiKong (JK / 极空) Smart Active-Balancing BMS over BLE.
/// Reference: `patman15/aiobmsble` (`jikong_bms.py`, Apache-2.0) & `syssi/esphome-jk-bms` (Apache-2.0).
///
/// Protocol notes:
/// - Service `FFE0`, Notify/Write characteristic `FFE1` (handles dual `FFE1` GATT layouts).
/// - Strictly read-only commands:
///   - `0x97`: Device Info (`Frame 0x03`, 300B) -> extracts `sw_version` to determine JK02 24S (`<11`, offset `-32`) vs 32S (`>=11`, offset `0`).
///   - `0x96`: Cell/Status Info (`Frame 0x02`, 300B) -> triggers live telemetry stream.
/// - Filters Bluetooth module `AT\r\n` noise and `0xC8` ready ACKs.
public final class JikongBMSDriver: BMSDriver {
    public static let bleProfileStatic = BMSBLEProfile(
        preferredServiceUUIDs: ["FFE0"],
        fallbackServiceUUIDs: [],
        preferredNotifyUUIDs: ["FFE1"],
        preferredWriteUUIDs: ["FFE1", "FFE2"],
        nameHintPrefixes: ["JK-", "JK_", "JKBMS", "JIKONG"],
        manufacturerIDs: [0x0B65, 0x4B4A],
        skipMtuRequest: true,
        allowAnyNotifyCharacteristicFallback: true
    )

    private static let responseHeader: [UInt8] = [0x55, 0xAA, 0xEB, 0x90]
    private static let commandHeader: [UInt8] = [0xAA, 0x55, 0x90, 0xEB]
    private static let btModuleAT: [UInt8] = [0x41, 0x54, 0x0D, 0x0A] // "AT\r\n"
    private static let frameLength = 300

    /// Strictly read-only 20-byte command builder (`0x97` Device Info, `0x96` Cell Info).
    public static func makeReadCommand(_ cmd: UInt8) -> Data {
        var bytes = [UInt8](repeating: 0, count: 20)
        bytes[0] = 0xAA
        bytes[1] = 0x55
        bytes[2] = 0x90
        bytes[3] = 0xEB
        bytes[4] = cmd
        bytes[5] = 0x00
        bytes[19] = BMSChecksum.sum8(bytes[0..<19])
        return Data(bytes)
    }

    public static let deviceInfoCommand: Data = makeReadCommand(0x97)
    public static let cellInfoCommand: Data = makeReadCommand(0x96)

    public var kind: BMSKind { .jikong }
    public var bleProfile: BMSBLEProfile { Self.bleProfileStatic }

    private var frameBuffer: [UInt8] = []
    private var swMajorVersion: Int?
    private var protocolOffset: Int = 0 // 0 = JK02_32S (SW >= 11), -32 = JK02_24S (SW < 11)
    private var deviceInfoReceived: Bool = false
    private var cellRequestSent: Bool = false
    private var lastCellInfoUptime: TimeInterval?

    public init() {}

    public func reset() {
        frameBuffer.removeAll(keepingCapacity: true)
        swMajorVersion = nil
        protocolOffset = 0
        deviceInfoReceived = false
        cellRequestSent = false
        lastCellInfoUptime = nil
    }

    public func matchConfidence(for device: BLEDiscoveredDevice) -> Int {
        var score = 0
        let upper = device.name.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let hasFFE0 = device.advertisedServiceUUIDs.contains { BMSChecksum.uuidMatches($0, expected: "FFE0") }
        let hasJKMfg = device.manufacturerIDs.contains { $0 == 0x0B65 || $0 == 0x4B4A }
        if hasJKMfg { score += 85 }
        if upper.hasPrefix("JK-") || upper.hasPrefix("JK_") || upper.contains("JKBMS") || upper.contains("JIKONG") {
            score += 75
        }
        if hasFFE0 && score > 0 { score += 15 }
        return score
    }

    public func initialHandshakeFrames() -> [Data] {
        // Request 0x97 Device Info first so SW version locks 24S vs 32S offsets accurately.
        [Self.deviceInfoCommand]
    }

    public func nextPollFrames(
        uptime: TimeInterval,
        connectedAtUptime: TimeInterval,
        lastValidFrameUptime: TimeInterval?,
        lastPollUptime: TimeInterval?,
        pollIntervalSec: TimeInterval
    ) -> [Data] {
        let lastSent = lastPollUptime ?? connectedAtUptime
        if !deviceInfoReceived {
            // Re-request 0x97 if not answered yet, and also trigger 0x96 after 1.2s in case firmware streams directly
            if (uptime - lastSent) >= 1.2 {
                if cellRequestSent {
                    cellRequestSent = false
                    return [Self.deviceInfoCommand]
                } else {
                    cellRequestSent = true
                    return [Self.cellInfoCommand]
                }
            }
            return []
        }
        if !cellRequestSent {
            cellRequestSent = true
            return [Self.cellInfoCommand]
        }
        // Once JK starts streaming 0x02 frames (~1 Hz), only re-poll 0x96 if stream goes quiet.
        let ref = lastCellInfoUptime ?? lastValidFrameUptime ?? connectedAtUptime
        if (uptime - ref) >= max(pollIntervalSec, 3.0) && (uptime - lastSent) >= max(pollIntervalSec, 2.0) {
            return [Self.cellInfoCommand]
        }
        return []
    }

    public func ingestNotification(
        _ chunk: Data,
        into telemetry: inout BMSTelemetry,
        now: Date,
        uptime: TimeInterval
    ) -> BMSDecodeResult {
        var bytes = [UInt8](chunk)
        guard !bytes.isEmpty else { return BMSDecodeResult() }

        // Strip leading AT\r\n injected by BLE serial bridge
        while bytes.count >= 4 && Array(bytes[0..<4]) == Self.btModuleAT {
            bytes.removeFirst(4)
        }
        guard !bytes.isEmpty else { return BMSDecodeResult() }

        // Start of a new response frame (`55 AA EB 90`) or command echo/ready ACK (`AA 55 90 EB`)
        let startsWithRsp = bytes.count >= 4 && Array(bytes[0..<4]) == Self.responseHeader
        let startsWithCmd = bytes.count >= 4 && Array(bytes[0..<4]) == Self.commandHeader
        if (frameBuffer.count >= Self.frameLength && (startsWithRsp || startsWithCmd))
            || (!frameBuffer.isEmpty && !(frameBuffer.count >= 4 && Array(frameBuffer[0..<4]) == Self.responseHeader)) {
            frameBuffer.removeAll(keepingCapacity: true)
        }

        if startsWithCmd && frameBuffer.isEmpty {
            // Ready ACK (0xC8) or command echo — ignore safely
            return BMSDecodeResult()
        }

        frameBuffer.append(contentsOf: bytes)

        // Re-align to `55 AA EB 90` if garbage preceded header
        if let headerIdx = findResponseHeader(in: frameBuffer), headerIdx > 0 {
            frameBuffer.removeFirst(headerIdx)
        } else if frameBuffer.count >= 4 && findResponseHeader(in: frameBuffer) == nil {
            let keep = min(3, frameBuffer.count)
            let dropped = frameBuffer.count - keep
            frameBuffer.removeFirst(dropped)
            return BMSDecodeResult(droppedBytes: dropped)
        }

        var result = BMSDecodeResult()
        while frameBuffer.count >= Self.frameLength {
            // Confirm header at 0
            guard Array(frameBuffer[0..<4]) == Self.responseHeader else {
                frameBuffer.removeFirst()
                result.droppedBytes += 1
                if let nextIdx = findResponseHeader(in: frameBuffer), nextIdx > 0 {
                    frameBuffer.removeFirst(nextIdx)
                    result.droppedBytes += nextIdx
                }
                continue
            }

            let frame = Array(frameBuffer[0..<Self.frameLength])
            let expectedCrc = BMSChecksum.sum8(frame[0..<(Self.frameLength - 1)])
            if expectedCrc != frame[Self.frameLength - 1] {
                // Corrupt frame; advance past header to resync
                frameBuffer.removeFirst(4)
                result.droppedBytes += 4
                continue
            }

            frameBuffer.removeFirst(Self.frameLength)
            // Trim trailing AT\r\n or ready ACK if glued immediately after the 300B frame
            while frameBuffer.count >= 4 && Array(frameBuffer[0..<4]) == Self.btModuleAT {
                frameBuffer.removeFirst(4)
            }

            let frameType = frame[4]
            switch frameType {
            case 0x03:
                parseDeviceInfoFrame(frame, into: &telemetry, result: &result)
            case 0x02:
                parseCellStatusFrame(frame, into: &telemetry, now: now, uptime: uptime, result: &result)
            default:
                // Frame 0x01 (Settings) or unknown valid JK frame — still confirms JK link alive
                result.validFrames += 1
            }
        }

        if frameBuffer.count > 1024 {
            let drop = frameBuffer.count - 300
            frameBuffer.removeFirst(drop)
            result.droppedBytes += drop
        }
        return result
    }

    private func findResponseHeader(in buf: [UInt8]) -> Int? {
        guard buf.count >= 4 else { return nil }
        for i in 0...(buf.count - 4) {
            if buf[i] == 0x55 && buf[i + 1] == 0xAA && buf[i + 2] == 0xEB && buf[i + 3] == 0x90 {
                return i
            }
        }
        return nil
    }

    private func parseDeviceInfoFrame(_ frame: [UInt8], into telemetry: inout BMSTelemetry, result: inout BMSDecodeResult) {
        let model = BMSChecksum.asciiPrintable(frame, range: 6..<22)
        let swStr = BMSChecksum.asciiPrintable(frame, range: 30..<38)
        let swMajor = Self.leadingInt(swStr) ?? 11
        swMajorVersion = swMajor
        protocolOffset = swMajor < 11 ? -32 : 0
        deviceInfoReceived = true

        telemetry.detectedKind = .jikong
        telemetry.deviceModel = model.isEmpty ? nil : model
        telemetry.firmwareVersion = swStr.isEmpty ? nil : swStr
        let protoLabel = swMajor < 11 ? "极空 JK02 (24S · v\(swStr))" : "极空 JK02 (32S · v\(swStr))"
        telemetry.detectedProtocolLabel = protoLabel

        result.validFrames += 1
        result.detectedKind = .jikong
        result.protocolLabel = protoLabel
    }

    private func parseCellStatusFrame(
        _ frame: [UInt8],
        into telemetry: inout BMSTelemetry,
        now: Date,
        uptime: TimeInterval,
        result: inout BMSDecodeResult
    ) {
        // If Frame 0x02 arrived before 0x03, auto-select offset via plausibility of voltage & SOC
        let off: Int
        let swMaj: Int
        if deviceInfoReceived {
            off = protocolOffset
            swMaj = swMajorVersion ?? 11
        } else {
            let v32 = Double(BMSChecksum.readUInt32LE(frame, at: 150)) / 1000.0
            let soc32 = Int(frame[173])
            let v24 = Double(BMSChecksum.readUInt32LE(frame, at: 150 - 32)) / 1000.0
            let soc24 = Int(frame[173 - 32])
            let ok32 = (v32 >= 8.0 && v32 <= 130.0 && soc32 <= 100)
            let ok24 = (v24 >= 8.0 && v24 <= 130.0 && soc24 <= 100)
            if ok24 && !ok32 {
                off = -32
                swMaj = 10
            } else {
                off = 0
                swMaj = 11
            }
        }
        let halfOff = off / 2

        let cellMask = BMSChecksum.readUInt32LE(frame, at: 70 + halfOff)
        let cellCount = min(32, cellMask.nonzeroBitCount)
        var cells: [Double] = []
        cells.reserveCapacity(cellCount)
        for i in 0..<cellCount {
            let pos = 6 + i * 2
            guard pos + 2 <= frame.count else { break }
            let mv = BMSChecksum.readUInt16LE(frame, at: pos)
            if mv > 0 {
                cells.append(Double(mv) / 1000.0)
            }
        }

        let deltaV = Double(BMSChecksum.readUInt16LE(frame, at: 76 + halfOff)) / 1000.0
        let voltage = Double(BMSChecksum.readUInt32LE(frame, at: 150 + off)) / 1000.0
        let current = Double(BMSChecksum.readInt32LE(frame, at: 158 + off)) / 1000.0
        let rawProblem = BMSChecksum.readUInt32LE(frame, at: 166 + off)
        let problemCode = (off != 0) ? (rawProblem >> 16) : rawProblem
        let balancing = frame[172 + off] != 0
        let soc = min(100, Int(frame[173 + off]))
        let remainingAh = Double(BMSChecksum.readUInt32LE(frame, at: 174 + off)) / 1000.0
        let designAh = Double(BMSChecksum.readUInt32LE(frame, at: 178 + off)) / 1000.0
        let cycles = Int(BMSChecksum.readUInt32LE(frame, at: 182 + off))
        let chgMos = frame[198 + off] != 0
        let disMos = frame[199 + off] != 0
        let tempMask = Int(frame[214 + off])

        let tempDefs: [(bit: Int, pos: Int, isMos: Bool)]
        if swMaj >= 14 {
            tempDefs = [(0, 144, true), (1, 162, false), (2, 164, false), (3, 254, true), (4, 256, false), (5, 258, false)]
        } else if swMaj >= 11 {
            tempDefs = [(0, 144, true), (1, 162, false), (2, 164, false), (3, 254, true)]
        } else {
            tempDefs = [(0, 130, false), (1, 132, false), (2, 134, true)]
        }
        var temps: [Double] = []
        var mosTemp: Double?
        for def in tempDefs where (tempMask & (1 << def.bit)) != 0 {
            guard def.pos + 2 <= frame.count else { continue }
            let raw = Int(BMSChecksum.readInt16LE(frame, at: def.pos))
            if raw != -2000 {
                let c = Double(raw) / 10.0
                if def.isMos {
                    mosTemp = mosTemp.map { max($0, c) } ?? c
                } else {
                    temps.append(c)
                }
            }
        }

        telemetry.socPercent = soc
        telemetry.packVoltageVolts = voltage
        telemetry.currentAmps = current
        telemetry.remainingCapacityAh = remainingAh
        telemetry.designCapacityAh = designAh
        telemetry.cycleCount = cycles
        telemetry.cellCount = cellCount > 0 ? cellCount : (cells.isEmpty ? nil : cells.count)
        telemetry.cellVoltagesVolts = cells
        telemetry.deltaCellMillivolts = Int((deltaV * 1000.0).rounded())
        telemetry.temperaturesC = temps
        telemetry.mosfetTempC = mosTemp
        telemetry.chargeMosfetOn = chgMos
        telemetry.dischargeMosfetOn = disMos
        telemetry.balancingActive = balancing
        telemetry.faultCode = UInt64(problemCode)
        telemetry.faultSummary = Self.formatFaultSummary(problemCode)
        telemetry.detectedKind = .jikong
        if telemetry.detectedProtocolLabel == nil {
            telemetry.detectedProtocolLabel = (off == -32) ? "极空 JK02 (24S)" : "极空 JK02 (32S)"
        }
        telemetry.lastUpdatedAt = now
        telemetry.lastUpdatedUptime = uptime
        telemetry.refreshDerivedMetrics()

        lastCellInfoUptime = uptime
        result.validFrames += 1
        result.telemetryUpdated = true
        result.detectedKind = .jikong
        result.protocolLabel = telemetry.detectedProtocolLabel
    }

    private static func leadingInt(_ s: String) -> Int? {
        let digits = s.prefix { $0.isASCII && $0.isNumber }
        return digits.isEmpty ? nil : Int(digits)
    }

    private static func formatFaultSummary(_ code: UInt32) -> String? {
        // Ignore informational bits (bit 4 = full charged, bit 19 = modify password)
        let criticalMask: UInt32 = ~((1 << 4) | (1 << 19))
        let masked = code & criticalMask
        guard masked != 0 else { return nil }
        var tags: [String] = []
        if (masked & (1 << 1)) != 0 { tags.append("MOS 过温") }
        if (masked & (1 << 5)) != 0 { tags.append("总压过压") }
        if (masked & (1 << 6)) != 0 { tags.append("充电过流") }
        if (masked & ((1 << 7) | (1 << 14))) != 0 { tags.append("短路保护") }
        if (masked & (1 << 11)) != 0 { tags.append("单体欠压") }
        if (masked & (1 << 12)) != 0 { tags.append("总压欠压") }
        if (masked & ((1 << 13) | (1 << 25) | (1 << 26))) != 0 { tags.append("放电过流") }
        if (masked & ((1 << 8) | (1 << 15) | (1 << 21))) != 0 { tags.append("电池过温") }
        if (masked & ((1 << 9) | (1 << 27))) != 0 { tags.append("电池低温") }
        return tags.isEmpty ? String(format: "保护状态 0x%X", masked) : tags.joined(separator: " / ")
    }
}
