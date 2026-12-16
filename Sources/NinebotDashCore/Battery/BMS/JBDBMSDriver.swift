// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Read-only driver for Jiabaida / Xiaoxiang / LLT Power / Overkill Solar (JBD / 嘉佰达 / 小象) Smart BMS.
/// Reference: `patman15/aiobmsble` (`jbd_bms.py`, Apache-2.0) & `syssi/esphome-jbd-bms` (Apache-2.0).
///
/// Protocol notes:
/// - Service `FF00`, Notify `FF01`, Write `FF02`.
/// - Strictly read-only commands:
///   - `0x03` Basic Info: `DD A5 03 00 FF FD 77`
///   - `0x04` Cell Voltages: `DD A5 04 00 FF FC 77`
/// - Handles both standard `0.01A/0.01Ah` and high-current `0.1A/0.1Ah` flag (`msg[27 + 2*tempCount] & 0x80`).
public final class JBDBMSDriver: BMSDriver {
    public static let bleProfileStatic = BMSBLEProfile(
        preferredServiceUUIDs: ["FF00"],
        fallbackServiceUUIDs: [],
        preferredNotifyUUIDs: ["FF01"],
        preferredWriteUUIDs: ["FF02"],
        nameHintPrefixes: ["JBD-", "JBD_", "XIAOXIANG", "LLT", "SP", "DP", "TITAN-", "SBL-"],
        manufacturerIDs: [],
        skipMtuRequest: true,
        allowAnyNotifyCharacteristicFallback: true
    )

    public static func makeReadCommand(_ cmd: UInt8) -> Data {
        let crc = BMSChecksum.jbdChecksum([cmd, 0x00][...])
        return Data([0xDD, 0xA5, cmd, 0x00, UInt8((crc >> 8) & 0xFF), UInt8(crc & 0xFF), 0x77])
    }

    public static let basicInfoCommand: Data = makeReadCommand(0x03) // DD A5 03 00 FF FD 77
    public static let cellVoltagesCommand: Data = makeReadCommand(0x04) // DD A5 04 00 FF FC 77

    public var kind: BMSKind { .jbd }
    public var bleProfile: BMSBLEProfile { Self.bleProfileStatic }

    private var frameBuffer: [UInt8] = []
    private var expectedFrameLength: Int = 0
    private var pollCounter: Int = 0

    public init() {}

    public func reset() {
        frameBuffer.removeAll(keepingCapacity: true)
        expectedFrameLength = 0
        pollCounter = 0
    }

    public func matchConfidence(for device: BLEDiscoveredDevice) -> Int {
        var score = 0
        let upper = device.name.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let hasFF00 = device.advertisedServiceUUIDs.contains { BMSChecksum.uuidMatches($0, expected: "FF00") }
        if upper.hasPrefix("JBD-") || upper.hasPrefix("JBD_") || upper.contains("XIAOXIANG") || upper.contains("JIABAIDA") {
            score += 85
        } else if upper.hasPrefix("LLT") || upper.hasPrefix("TITAN-") || upper.hasPrefix("SBL-") || upper.hasPrefix("OGR-") {
            score += 60
        }
        if hasFF00 {
            score += (score > 0 ? 20 : 50)
        }
        return score
    }

    public func initialHandshakeFrames() -> [Data] {
        [Self.basicInfoCommand]
    }

    public func nextPollFrames(
        uptime: TimeInterval,
        connectedAtUptime: TimeInterval,
        lastValidFrameUptime: TimeInterval?,
        lastPollUptime: TimeInterval?,
        pollIntervalSec: TimeInterval
    ) -> [Data] {
        let lastSent = lastPollUptime ?? connectedAtUptime
        guard (uptime - lastSent) >= pollIntervalSec else { return [] }
        pollCounter += 1
        // Fetch cell voltages every 3rd poll to keep traffic light while updating cell delta mV
        if pollCounter % 3 == 1 {
            return [Self.basicInfoCommand, Self.cellVoltagesCommand]
        }
        return [Self.basicInfoCommand]
    }

    public func ingestNotification(
        _ chunk: Data,
        into telemetry: inout BMSTelemetry,
        now: Date,
        uptime: TimeInterval
    ) -> BMSDecodeResult {
        let bytes = [UInt8](chunk)
        guard !bytes.isEmpty else { return BMSDecodeResult() }

        // Start of fresh JBD response frame: [0xDD, cmd(03|04|05), status(00|80), len, ...]
        if bytes.count >= 4,
           bytes[0] == 0xDD,
           (bytes[1] == 0x03 || bytes[1] == 0x04 || bytes[1] == 0x05),
           (bytes[2] == 0x00 || bytes[2] == 0x80),
           frameBuffer.first != 0xDD {
            frameBuffer.removeAll(keepingCapacity: true)
            expectedFrameLength = Int(bytes[3]) + 7
        }

        frameBuffer.append(contentsOf: bytes)
        var result = BMSDecodeResult()

        while !frameBuffer.isEmpty {
            // Find start byte 0xDD with valid cmd & status
            if frameBuffer[0] != 0xDD {
                if let idx = frameBuffer.firstIndex(of: 0xDD) {
                    frameBuffer.removeFirst(idx)
                    result.droppedBytes += idx
                } else {
                    result.droppedBytes += frameBuffer.count
                    frameBuffer.removeAll(keepingCapacity: true)
                    break
                }
            }
            guard frameBuffer.count >= 7 else { break }
            let cmd = frameBuffer[1]
            let status = frameBuffer[2]
            let dataLen = Int(frameBuffer[3])
            let totalLen = dataLen + 7
            guard (cmd == 0x03 || cmd == 0x04 || cmd == 0x05) && (status == 0x00 || status == 0x80) else {
                frameBuffer.removeFirst()
                result.droppedBytes += 1
                continue
            }
            expectedFrameLength = totalLen
            guard frameBuffer.count >= totalLen else { break }

            let frame = Array(frameBuffer[0..<totalLen])
            if frame[totalLen - 1] != 0x77 {
                frameBuffer.removeFirst()
                result.droppedBytes += 1
                continue
            }

            let expectedCrc = BMSChecksum.jbdChecksum(frame[2..<(totalLen - 3)])
            let actualCrc = BMSChecksum.readUInt16BE(frame, at: totalLen - 3)
            if expectedCrc != actualCrc {
                frameBuffer.removeFirst()
                result.droppedBytes += 1
                continue
            }

            frameBuffer.removeFirst(totalLen)
            expectedFrameLength = 0

            if (status & 0x80) != 0 {
                // BMS reported command error status — valid frame structure, no telemetry payload
                result.validFrames += 1
                continue
            }

            switch cmd {
            case 0x03:
                parseBasicInfo(frame, dataLen: dataLen, into: &telemetry, now: now, uptime: uptime, result: &result)
            case 0x04:
                parseCellVoltages(frame, dataLen: dataLen, into: &telemetry, now: now, uptime: uptime, result: &result)
            default:
                result.validFrames += 1
            }
        }

        if frameBuffer.count > 512 {
            result.droppedBytes += frameBuffer.count
            frameBuffer.removeAll(keepingCapacity: true)
            expectedFrameLength = 0
        }
        return result
    }

    private func parseBasicInfo(
        _ frame: [UInt8],
        dataLen: Int,
        into telemetry: inout BMSTelemetry,
        now: Date,
        uptime: TimeInterval,
        result: inout BMSDecodeResult
    ) {
        // Basic info requires at least 23 bytes of payload (offsets 4..26)
        guard dataLen >= 23, frame.count >= 27 + 3 else { return }
        let payloadEnd = 4 + dataLen

        let voltage = Double(BMSChecksum.readUInt16BE(frame, at: 4)) / 100.0
        let tempCount = Int(frame[26])
        let ctrlPos = 27 + tempCount * 2
        let useDeciScale = (ctrlPos < payloadEnd) && ((frame[ctrlPos] & 0x80) != 0)
        let currentDivider: Double = useDeciScale ? 10.0 : 100.0

        let current = Double(BMSChecksum.readInt16BE(frame, at: 6)) / currentDivider
        let remainingAh = Double(BMSChecksum.readUInt16BE(frame, at: 8)) / currentDivider
        let designAh = Double(BMSChecksum.readUInt16BE(frame, at: 10)) / currentDivider
        let cycles = Int(BMSChecksum.readUInt16BE(frame, at: 12))
        let balancerMask = BMSChecksum.readUInt32BE(frame, at: 16)
        let problemCode = BMSChecksum.readUInt16BE(frame, at: 20)
        let swRaw = frame[22]
        let swStr = "\(swRaw >> 4).\(swRaw & 0x0F)"
        let soc = min(100, Int(frame[23]))
        let fetByte = frame[24]
        let chgMos = (fetByte & 0x01) != 0
        let disMos = (fetByte & 0x02) != 0
        let cellCount = min(32, Int(frame[25]))

        var temps: [Double] = []
        for i in 0..<min(tempCount, 8) {
            let pos = 27 + i * 2
            guard pos + 2 <= payloadEnd else { break }
            let raw = BMSChecksum.readUInt16BE(frame, at: pos)
            if raw > 0 {
                let c = (Double(raw) - 2731.0) / 10.0
                if c >= -45.0 && c <= 130.0 {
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
        telemetry.cellCount = cellCount > 0 ? cellCount : telemetry.cellCount
        telemetry.temperaturesC = temps
        telemetry.chargeMosfetOn = chgMos
        telemetry.dischargeMosfetOn = disMos
        telemetry.balancingActive = balancerMask != 0
        telemetry.faultCode = UInt64(problemCode)
        telemetry.faultSummary = Self.formatFaultSummary(problemCode)
        telemetry.firmwareVersion = swStr
        telemetry.detectedKind = .jbd
        telemetry.detectedProtocolLabel = useDeciScale ? "嘉佰达 JBD (大电流 v\(swStr))" : "嘉佰达 / 小象 JBD (v\(swStr))"
        telemetry.lastUpdatedAt = now
        telemetry.lastUpdatedUptime = uptime
        telemetry.refreshDerivedMetrics()

        result.validFrames += 1
        result.telemetryUpdated = true
        result.detectedKind = .jbd
        result.protocolLabel = telemetry.detectedProtocolLabel
    }

    private func parseCellVoltages(
        _ frame: [UInt8],
        dataLen: Int,
        into telemetry: inout BMSTelemetry,
        now: Date,
        uptime: TimeInterval,
        result: inout BMSDecodeResult
    ) {
        let count = min(32, dataLen / 2)
        guard count > 0 else { return }
        var cells: [Double] = []
        cells.reserveCapacity(count)
        for i in 0..<count {
            let mv = BMSChecksum.readUInt16BE(frame, at: 4 + i * 2)
            if mv > 0 {
                cells.append(Double(mv) / 1000.0)
            }
        }
        guard !cells.isEmpty else { return }
        telemetry.cellVoltagesVolts = cells
        if telemetry.cellCount == nil {
            telemetry.cellCount = cells.count
        }
        telemetry.detectedKind = .jbd
        telemetry.lastUpdatedAt = now
        telemetry.lastUpdatedUptime = uptime
        telemetry.refreshDerivedMetrics()

        result.validFrames += 1
        result.telemetryUpdated = true
        result.detectedKind = .jbd
        result.protocolLabel = telemetry.detectedProtocolLabel ?? "嘉佰达 / 小象 JBD"
    }

    private static func formatFaultSummary(_ code: UInt16) -> String? {
        guard code != 0 else { return nil }
        var tags: [String] = []
        if (code & (1 << 0)) != 0 { tags.append("单体过压") }
        if (code & (1 << 1)) != 0 { tags.append("单体欠压") }
        if (code & (1 << 2)) != 0 { tags.append("总压过压") }
        if (code & (1 << 3)) != 0 { tags.append("总压欠压") }
        if (code & (1 << 4)) != 0 { tags.append("充电过温") }
        if (code & (1 << 5)) != 0 { tags.append("充电低温") }
        if (code & (1 << 6)) != 0 { tags.append("放电过温") }
        if (code & (1 << 7)) != 0 { tags.append("放电低温") }
        if (code & (1 << 8)) != 0 { tags.append("充电过流") }
        if (code & (1 << 9)) != 0 { tags.append("放电过流") }
        if (code & (1 << 10)) != 0 { tags.append("短路保护") }
        if (code & (1 << 11)) != 0 { tags.append("前端采样异常") }
        if (code & (1 << 12)) != 0 { tags.append("MOS 软件锁定") }
        return tags.isEmpty ? String(format: "保护状态 0x%X", code) : tags.joined(separator: " / ")
    }
}
