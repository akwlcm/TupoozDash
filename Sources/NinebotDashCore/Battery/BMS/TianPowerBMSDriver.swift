// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Read-only driver for TianPower (天邦达 / TianPwr `TP_*`) Smart BMS over BLE.
/// Reference: `patman15/aiobmsble` (`tianpwr_bms.py`, Apache-2.0).
///
/// Protocol notes:
/// - Service `FF00`, Notify `FF01`, Write `FF02`.
/// - Strictly read-only commands: `55 04 83 AA` (SOC/voltage/current/temps) & `55 04 84 AA` (cells/capacity/cycles).
/// - Fixed 20-byte response frames: `[0x55, ..., cmd, ..., 0xAA]`.
public final class TianPowerBMSDriver: BMSDriver {
    public static let bleProfileStatic = BMSBLEProfile(
        preferredServiceUUIDs: ["FF00"],
        fallbackServiceUUIDs: [],
        preferredNotifyUUIDs: ["FF01"],
        preferredWriteUUIDs: ["FF02"],
        nameHintPrefixes: ["TP_", "TIANPWR"],
        manufacturerIDs: [],
        skipMtuRequest: true,
        allowAnyNotifyCharacteristicFallback: true
    )

    public static let statusCommand: Data = Data([0x55, 0x04, 0x83, 0xAA])
    public static let capacityCommand: Data = Data([0x55, 0x04, 0x84, 0xAA])

    public var kind: BMSKind { .tianpower }
    public var bleProfile: BMSBLEProfile { Self.bleProfileStatic }

    private var frameBuffer: [UInt8] = []
    private var pollCounter: Int = 0

    public init() {}

    public func reset() {
        frameBuffer.removeAll(keepingCapacity: true)
        pollCounter = 0
    }

    public func matchConfidence(for device: BLEDiscoveredDevice) -> Int {
        var score = 0
        let upper = device.name.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let hasFF00 = device.advertisedServiceUUIDs.contains { BMSChecksum.uuidMatches($0, expected: "FF00") }
        if upper.hasPrefix("TP_") || upper.contains("TIANPWR") {
            score += 90
        }
        if hasFF00 && score > 0 { score += 15 }
        return score
    }

    public func initialHandshakeFrames() -> [Data] {
        [Self.statusCommand, Self.capacityCommand]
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
        if pollCounter % 3 == 1 {
            return [Self.statusCommand, Self.capacityCommand]
        }
        return [Self.statusCommand]
    }

    public func ingestNotification(
        _ chunk: Data,
        into telemetry: inout BMSTelemetry,
        now: Date,
        uptime: TimeInterval
    ) -> BMSDecodeResult {
        let bytes = [UInt8](chunk)
        guard !bytes.isEmpty else { return BMSDecodeResult() }

        if bytes.count == 20 && bytes[0] == 0x55 && bytes[19] == 0xAA {
            frameBuffer = bytes
        } else {
            frameBuffer.append(contentsOf: bytes)
        }

        var result = BMSDecodeResult()
        while frameBuffer.count >= 20 {
            if frameBuffer[0] != 0x55 {
                if let idx = frameBuffer.firstIndex(of: 0x55) {
                    frameBuffer.removeFirst(idx)
                    result.droppedBytes += idx
                } else {
                    result.droppedBytes += frameBuffer.count
                    frameBuffer.removeAll(keepingCapacity: true)
                    break
                }
            }
            guard frameBuffer.count >= 20 else { break }
            if frameBuffer[19] != 0xAA {
                frameBuffer.removeFirst()
                result.droppedBytes += 1
                continue
            }

            let frame = Array(frameBuffer[0..<20])
            frameBuffer.removeFirst(20)
            let cmd = frame[2]

            switch cmd {
            case 0x83:
                let soc = min(100, Int(BMSChecksum.readUInt16BE(frame, at: 3)))
                let voltage = Double(BMSChecksum.readUInt16BE(frame, at: 5)) / 100.0
                let ambient = Double(BMSChecksum.readInt16BE(frame, at: 9)) / 10.0
                let mosfet = Double(BMSChecksum.readInt16BE(frame, at: 11)) / 10.0
                let current = Double(BMSChecksum.readInt16BE(frame, at: 13)) / 100.0

                telemetry.socPercent = soc
                telemetry.packVoltageVolts = voltage
                telemetry.currentAmps = current
                if ambient >= -45.0 && ambient <= 130.0 {
                    telemetry.temperaturesC = [ambient]
                }
                if mosfet >= -45.0 && mosfet <= 130.0 {
                    telemetry.mosfetTempC = mosfet
                }
                telemetry.detectedKind = .tianpower
                telemetry.detectedProtocolLabel = "天邦达 TianPower"
                telemetry.lastUpdatedAt = now
                telemetry.lastUpdatedUptime = uptime
                telemetry.refreshDerivedMetrics()

                result.validFrames += 1
                result.telemetryUpdated = true
                result.detectedKind = .tianpower
                result.protocolLabel = telemetry.detectedProtocolLabel
            case 0x84:
                let cellCount = min(16, Int(frame[3]))
                let designAh = Double(BMSChecksum.readUInt16BE(frame, at: 5)) / 100.0
                let remainingAh = Double(BMSChecksum.readUInt16BE(frame, at: 7)) / 100.0
                let cycles = Int(BMSChecksum.readUInt16BE(frame, at: 9))
                let hi = UInt64(BMSChecksum.readUInt32BE(frame, at: 11))
                let lo = UInt64(BMSChecksum.readUInt32BE(frame, at: 15))
                let problemCode = ((hi << 32) | lo) & 0x7FFFFFFC_FFFFFFFF

                telemetry.cellCount = cellCount > 0 ? cellCount : telemetry.cellCount
                telemetry.designCapacityAh = designAh
                telemetry.remainingCapacityAh = remainingAh
                telemetry.cycleCount = cycles
                telemetry.faultCode = problemCode
                telemetry.faultSummary = problemCode == 0 ? nil : String(format: "天邦达告警 0x%llX", problemCode)
                telemetry.detectedKind = .tianpower
                telemetry.detectedProtocolLabel = "天邦达 TianPower"
                telemetry.lastUpdatedAt = now
                telemetry.lastUpdatedUptime = uptime

                result.validFrames += 1
                result.telemetryUpdated = true
                result.detectedKind = .tianpower
                result.protocolLabel = telemetry.detectedProtocolLabel
            default:
                result.validFrames += 1
            }
        }

        if frameBuffer.count > 256 {
            result.droppedBytes += frameBuffer.count
            frameBuffer.removeAll(keepingCapacity: true)
        }
        return result
    }
}
