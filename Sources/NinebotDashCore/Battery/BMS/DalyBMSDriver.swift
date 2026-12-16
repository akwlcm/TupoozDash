// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Read-only tri-generation driver for Daly / 100Balance (达锂 / 百衡) Smart BMS over BLE.
/// Reference: `patman15/aiobmsble` (`daly_bms.py`, Apache-2.0) and Daly classic `0xA5` UART-BLE spec.
///
/// Auto-probes all three Daly BLE protocol generations (strictly read-only):
/// 1. Modbus `0xD2` (most Daly Smart BLE & 100Balance boards): `D2 03 00 00 00 3E D7 B9`
/// 2. Modbus `0x81` (newer 48S Daly boards, reply header `0x51`): `81 03 00 00 00 40 <CRC16-Modbus LE>`
/// 3. Classic `0xA5` 13-byte UART-over-BLE (`0x90` voltage/current/SOC): `A5 80 90 08 00*8 BD`
public final class DalyBMSDriver: BMSDriver {
    public enum SubProtocol: String, Sendable {
        case modbusD2
        case modbus81
        case classicA5
    }

    public static let bleProfileStatic = BMSBLEProfile(
        preferredServiceUUIDs: ["FFF0"],
        fallbackServiceUUIDs: ["FFE0"],
        preferredNotifyUUIDs: ["FFF1", "FFE1"],
        preferredWriteUUIDs: ["FFF2", "FFE1"],
        nameHintPrefixes: ["DL-", "DALY", "100BALANCE"],
        manufacturerIDs: [0x0102, 0x0104, 0x0107, 0x0302, 0x0303, 0x0402],
        skipMtuRequest: true,
        allowAnyNotifyCharacteristicFallback: true
    )

    public static func makeModbusReadCommand(devID: UInt8, addr: UInt16, count: UInt16) -> Data {
        var frame: [UInt8] = [
            devID, 0x03,
            UInt8((addr >> 8) & 0xFF), UInt8(addr & 0xFF),
            UInt8((count >> 8) & 0xFF), UInt8(count & 0xFF)
        ]
        let crc = BMSChecksum.crc16Modbus(frame[...])
        frame.append(UInt8(crc & 0xFF))
        frame.append(UInt8((crc >> 8) & 0xFF))
        return Data(frame)
    }

    public static let modbusD2Command: Data = makeModbusReadCommand(devID: 0xD2, addr: 0x0000, count: 62)
    public static let modbus81Command: Data = makeModbusReadCommand(devID: 0x81, addr: 0x0000, count: 64)
    public static let classicA5Command: Data = {
        var b: [UInt8] = [0xA5, 0x80, 0x90, 0x08, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        b[12] = BMSChecksum.sum8(b[0..<12])
        return Data(b)
    }()

    public var kind: BMSKind { .daly }
    public var bleProfile: BMSBLEProfile { Self.bleProfileStatic }

    private static let probeOrder: [SubProtocol] = [.modbusD2, .modbus81, .classicA5]
    private var frameBuffer: [UInt8] = []
    private var lockedSubProtocol: SubProtocol?
    private var probeIndex: Int = 0
    private var lastSwitchUptime: TimeInterval = 0

    public init() {}

    public func reset() {
        frameBuffer.removeAll(keepingCapacity: true)
        lockedSubProtocol = nil
        probeIndex = 0
        lastSwitchUptime = 0
    }

    public func matchConfidence(for device: BLEDiscoveredDevice) -> Int {
        var score = 0
        let upper = device.name.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let hasFFF0 = device.advertisedServiceUUIDs.contains { BMSChecksum.uuidMatches($0, expected: "FFF0") }
        let hasDalyMfg = device.manufacturerIDs.contains { Self.bleProfileStatic.manufacturerIDs.contains($0) }
        if upper.hasPrefix("DL-") || upper.contains("DALY") || upper.contains("100BALANCE") {
            score += 85
        }
        if hasDalyMfg { score += 75 }
        if hasFFF0 { score += (score > 0 ? 20 : 55) }
        return score
    }

    public func initialHandshakeFrames() -> [Data] {
        [command(for: Self.probeOrder[0])]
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

        let ref = lastSwitchUptime > 0 ? lastSwitchUptime : connectedAtUptime
        guard (uptime - ref) >= 1.5 else { return [] }
        lastSwitchUptime = uptime
        probeIndex = (probeIndex + 1) % Self.probeOrder.count
        return [command(for: Self.probeOrder[probeIndex])]
    }

    private func command(for sub: SubProtocol) -> Data {
        switch sub {
        case .modbusD2: return Self.modbusD2Command
        case .modbus81: return Self.modbus81Command
        case .classicA5: return Self.classicA5Command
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

        frameBuffer.append(contentsOf: bytes)
        var result = BMSDecodeResult()

        while !frameBuffer.isEmpty {
            // 1. Modbus 0xD2 (`D2 03 <byteCount> ... <crcLo> <crcHi>`) or 0x81 reply (`51 03 <byteCount> ...`)
            if frameBuffer.count >= 3
                && (frameBuffer[0] == 0xD2 || frameBuffer[0] == 0x51)
                && frameBuffer[1] == 0x03 {
                let byteCount = Int(frameBuffer[2])
                let totalLen = byteCount + 5
                guard byteCount >= 4 && byteCount <= 220 else {
                    frameBuffer.removeFirst()
                    result.droppedBytes += 1
                    continue
                }
                guard frameBuffer.count >= totalLen else { break }

                let frame = Array(frameBuffer[0..<totalLen])
                let expectedCrc = BMSChecksum.crc16Modbus(frame[0..<(totalLen - 2)])
                let actualCrc = BMSChecksum.readUInt16LE(frame, at: totalLen - 2)
                if expectedCrc != actualCrc {
                    frameBuffer.removeFirst()
                    result.droppedBytes += 1
                    continue
                }

                frameBuffer.removeFirst(totalLen)
                if frame[0] == 0xD2 && byteCount >= 116 {
                    lockedSubProtocol = .modbusD2
                    parseModbusD2(frame, into: &telemetry, now: now, uptime: uptime, result: &result)
                } else if frame[0] == 0x51 && byteCount >= 124 {
                    lockedSubProtocol = .modbus81
                    parseModbus81(frame, into: &telemetry, now: now, uptime: uptime, result: &result)
                } else {
                    result.validFrames += 1
                }
                continue
            }

            // 2. Classic Daly 0xA5 (`A5 01 90 08 <8B> <sum8>`, fixed 13 bytes)
            if frameBuffer.count >= 4
                && frameBuffer[0] == 0xA5
                && frameBuffer[1] == 0x01
                && frameBuffer[3] == 0x08 {
                guard frameBuffer.count >= 13 else { break }
                let frame = Array(frameBuffer[0..<13])
                if BMSChecksum.sum8(frame[0..<12]) != frame[12] {
                    frameBuffer.removeFirst()
                    result.droppedBytes += 1
                    continue
                }
                frameBuffer.removeFirst(13)
                lockedSubProtocol = .classicA5
                if frame[2] == 0x90 {
                    parseClassicA5Basic(frame, into: &telemetry, now: now, uptime: uptime, result: &result)
                } else {
                    result.validFrames += 1
                }
                continue
            }

            // Advance to next candidate sync byte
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
            let drop = frameBuffer.count - 160
            frameBuffer.removeFirst(drop)
            result.droppedBytes += drop
        }
        return result
    }

    private func findNextHeader(in buf: [UInt8], from start: Int) -> Int? {
        guard start < buf.count else { return nil }
        for i in start..<buf.count {
            if i + 1 < buf.count && (buf[i] == 0xD2 || buf[i] == 0x51) && buf[i + 1] == 0x03 {
                return i
            }
            if i + 1 < buf.count && buf[i] == 0xA5 && buf[i + 1] == 0x01 {
                return i
            }
        }
        return nil
    }

    private func parseModbusD2(
        _ frame: [UInt8],
        into telemetry: inout BMSTelemetry,
        now: Date,
        uptime: TimeInterval,
        result: inout BMSDecodeResult
    ) {
        let head = 3
        guard frame.count >= head + 114 + 2 else { return }

        let voltage = Double(BMSChecksum.readUInt16BE(frame, at: head + 80)) / 10.0
        let current = (Double(BMSChecksum.readUInt16BE(frame, at: head + 82)) - 30000.0) / 10.0
        let socRaw = Double(BMSChecksum.readUInt16BE(frame, at: head + 84)) / 10.0
        let soc = min(100, max(0, Int(socRaw.rounded())))
        let remainingAh = Double(BMSChecksum.readUInt16BE(frame, at: head + 96)) / 10.0
        let cellCount = min(32, Int(BMSChecksum.readUInt16BE(frame, at: head + 98)))
        let tempCount = min(8, Int(BMSChecksum.readUInt16BE(frame, at: head + 100)))
        let cycles = Int(BMSChecksum.readUInt16BE(frame, at: head + 102))
        let balancer = BMSChecksum.readUInt16BE(frame, at: head + 104) != 0
        let chgMos = BMSChecksum.readUInt16BE(frame, at: head + 106) != 0
        let disMos = BMSChecksum.readUInt16BE(frame, at: head + 108) != 0
        let deltaMv = Int(BMSChecksum.readUInt16BE(frame, at: head + 112))

        var cells: [Double] = []
        cells.reserveCapacity(cellCount)
        for i in 0..<cellCount {
            let mv = BMSChecksum.readUInt16BE(frame, at: head + i * 2)
            if mv > 0 { cells.append(Double(mv) / 1000.0) }
        }

        var temps: [Double] = []
        let tempBase = head + 32 * 2
        for i in 0..<tempCount {
            let raw = BMSChecksum.readUInt16BE(frame, at: tempBase + i * 2)
            if raw > 0 {
                let c = Double(raw) - 40.0
                if c >= -40.0 && c <= 130.0 { temps.append(c) }
            }
        }

        var problemCode: UInt64 = 0
        if frame.count >= head + 124 + 2 {
            let hi = UInt64(BMSChecksum.readUInt32BE(frame, at: head + 116))
            let lo = UInt64(BMSChecksum.readUInt32BE(frame, at: head + 120))
            problemCode = (hi << 32) | lo
        }

        telemetry.socPercent = soc
        telemetry.packVoltageVolts = voltage
        telemetry.currentAmps = current
        telemetry.remainingCapacityAh = remainingAh
        telemetry.cycleCount = cycles
        telemetry.cellCount = cellCount > 0 ? cellCount : (cells.isEmpty ? nil : cells.count)
        telemetry.cellVoltagesVolts = cells
        telemetry.deltaCellMillivolts = deltaMv
        telemetry.temperaturesC = temps
        telemetry.chargeMosfetOn = chgMos
        telemetry.dischargeMosfetOn = disMos
        telemetry.balancingActive = balancer
        telemetry.faultCode = problemCode
        telemetry.faultSummary = problemCode == 0 ? nil : String(format: "达锂告警 0x%llX", problemCode)
        telemetry.detectedKind = .daly
        telemetry.detectedProtocolLabel = "达锂 / 百衡 (Modbus 0xD2)"
        telemetry.lastUpdatedAt = now
        telemetry.lastUpdatedUptime = uptime
        telemetry.refreshDerivedMetrics()

        result.validFrames += 1
        result.telemetryUpdated = true
        result.detectedKind = .daly
        result.protocolLabel = telemetry.detectedProtocolLabel
    }

    private func parseModbus81(
        _ frame: [UInt8],
        into telemetry: inout BMSTelemetry,
        now: Date,
        uptime: TimeInterval,
        result: inout BMSDecodeResult
    ) {
        let head = 3
        guard frame.count >= head + 124 + 2 else { return }

        let voltage = Double(BMSChecksum.readUInt16BE(frame, at: head + 112)) / 10.0
        let current = (Double(BMSChecksum.readUInt16BE(frame, at: head + 114)) - 30000.0) / 10.0
        let socRaw = Double(BMSChecksum.readUInt16BE(frame, at: head + 116)) / 10.0
        let soc = min(100, max(0, Int(socRaw.rounded())))
        let cellCount = min(48, Int(BMSChecksum.readUInt16BE(frame, at: head + 120)))
        let tempCount = min(8, Int(BMSChecksum.readUInt16BE(frame, at: head + 122)))

        var cells: [Double] = []
        cells.reserveCapacity(cellCount)
        for i in 0..<cellCount {
            let mv = BMSChecksum.readUInt16BE(frame, at: head + i * 2)
            if mv > 0 { cells.append(Double(mv) / 1000.0) }
        }

        var temps: [Double] = []
        let tempBase = head + 48 * 2
        for i in 0..<tempCount {
            let pos = tempBase + i * 2
            guard pos + 2 <= head + 112 else { break }
            let raw = BMSChecksum.readUInt16BE(frame, at: pos)
            if raw > 0 {
                let c = Double(raw) - 40.0
                if c >= -40.0 && c <= 130.0 { temps.append(c) }
            }
        }

        telemetry.socPercent = soc
        telemetry.packVoltageVolts = voltage
        telemetry.currentAmps = current
        telemetry.cellCount = cellCount > 0 ? cellCount : (cells.isEmpty ? nil : cells.count)
        telemetry.cellVoltagesVolts = cells
        telemetry.temperaturesC = temps
        telemetry.detectedKind = .daly
        telemetry.detectedProtocolLabel = "达锂 / 百衡 (Modbus 0x81)"
        telemetry.lastUpdatedAt = now
        telemetry.lastUpdatedUptime = uptime
        telemetry.refreshDerivedMetrics()

        result.validFrames += 1
        result.telemetryUpdated = true
        result.detectedKind = .daly
        result.protocolLabel = telemetry.detectedProtocolLabel
    }

    private func parseClassicA5Basic(
        _ frame: [UInt8],
        into telemetry: inout BMSTelemetry,
        now: Date,
        uptime: TimeInterval,
        result: inout BMSDecodeResult
    ) {
        let voltage = Double(BMSChecksum.readUInt16BE(frame, at: 4)) / 10.0
        let current = (Double(BMSChecksum.readUInt16BE(frame, at: 8)) - 30000.0) / 10.0
        let socRaw = Double(BMSChecksum.readUInt16BE(frame, at: 10)) / 10.0
        let soc = min(100, max(0, Int(socRaw.rounded())))

        telemetry.socPercent = soc
        telemetry.packVoltageVolts = voltage
        telemetry.currentAmps = current
        telemetry.detectedKind = .daly
        telemetry.detectedProtocolLabel = "达锂 Daly (经典 0xA5)"
        telemetry.lastUpdatedAt = now
        telemetry.lastUpdatedUptime = uptime
        telemetry.refreshDerivedMetrics()

        result.validFrames += 1
        result.telemetryUpdated = true
        result.detectedKind = .daly
        result.protocolLabel = telemetry.detectedProtocolLabel
    }
}
