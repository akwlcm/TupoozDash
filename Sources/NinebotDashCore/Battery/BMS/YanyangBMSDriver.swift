// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Read-only driver for Wuhan Yanyang IoT (武汉彦阳物联 / YYBMS / Heltec Modbus SmartBMS OEM) over BLE.
/// References:
/// - `gunnicom/NIUyy` (`readvalues.py`, BLE `FFE0`/`FFE1`/`FFE2` Modbus RTU over UART bridge)
/// - `mr-manuel/venus-os_dbus-serialbattery` (`heltecmodbus.py`, register map & warning bit definitions)
///
/// Protocol notes:
/// - Service `FFE0` (fallback `FFF0` / `FF00`), Notify `FFE1`, Write `FFE2` (fallback `FFE1` for single-char bridges).
/// - Strictly read-only Modbus RTU function code `0x03` (Read Holding Registers), slave address `0x01`, CRC-16/MODBUS LE.
/// - Payload registers are pure Little-Endian (u16 LE / u32 LE / i32 LE); packed byte pairs follow wire order `[B0, B1]`.
/// - Uses single-in-flight sequential polling across `0.5s` ticks to prevent 9600-bps UART collisions,
///   and automatically falls back to split register reads if a firmware returns Modbus exception `0x83`.
public final class YanyangBMSDriver: BMSDriver {
    public static let bleProfileStatic = BMSBLEProfile(
        preferredServiceUUIDs: ["FFE0"],
        fallbackServiceUUIDs: ["FFF0", "FF00"],
        preferredNotifyUUIDs: ["FFE1", "FFF1", "FF01"],
        preferredWriteUUIDs: ["FFE2", "FFE1", "FFF2", "FF02"],
        nameHintPrefixes: ["YY-", "YY_", "YYBMS", "YANYANG", "彦阳", "YYBCU", "NIU_", "HELTEC"],
        manufacturerIDs: [],
        skipMtuRequest: true,
        allowAnyNotifyCharacteristicFallback: true
    )

    public static let defaultSlaveID: UInt8 = 0x01

    /// Strictly read-only Modbus RTU function code `0x03` (Read Holding Registers) command builder.
    public static func makeModbusReadCommand(
        slaveID: UInt8 = defaultSlaveID,
        startAddr: UInt16,
        regCount: UInt16
    ) -> Data {
        var frame: [UInt8] = [
            slaveID, 0x03,
            UInt8((startAddr >> 8) & 0xFF), UInt8(startAddr & 0xFF),
            UInt8((regCount >> 8) & 0xFF), UInt8(regCount & 0xFF)
        ]
        let crc = BMSChecksum.crc16Modbus(frame[...])
        frame.append(UInt8(crc & 0xFF))
        frame.append(UInt8((crc >> 8) & 0xFF))
        return Data(frame)
    }

    /// Core pack registers `75..80` (6 regs / 12B): cell count, battery type, pack voltage (mV), current (0.01A), power (W).
    public static let packCommand: Data = makeModbusReadCommand(startAddr: 75, regCount: 6)
    /// Combined SOC / capacity / temperatures `112..120` (9 regs / 18B).
    public static let socTempCapCommand: Data = makeModbusReadCommand(startAddr: 112, regCount: 9)
    /// Split fallback for `112..113` (2 regs / 4B): MOS/balancer & cell temperatures.
    public static let tempsOnlyCommand: Data = makeModbusReadCommand(startAddr: 112, regCount: 2)
    /// Split fallback for `118..120` (3 regs / 6B): rated/actual capacity & SOC/SOH.
    public static let capSocOnlyCommand: Data = makeModbusReadCommand(startAddr: 118, regCount: 3)
    /// Combined MOS runState1 & warnings `152..157` (6 regs / 12B).
    public static let statusFaultCommand: Data = makeModbusReadCommand(startAddr: 152, regCount: 6)
    /// Split fallback for `152..153` (2 regs / 4B): MOS charge/discharge protection flags.
    public static let runStateOnlyCommand: Data = makeModbusReadCommand(startAddr: 152, regCount: 2)
    /// Split fallback for `156..157` (2 regs / 4B): protection & warning flags.
    public static let warningsOnlyCommand: Data = makeModbusReadCommand(startAddr: 156, regCount: 2)
    /// Active balancing bitmask `139..140` (2 regs / 4B).
    public static let balancingCommand: Data = makeModbusReadCommand(startAddr: 139, regCount: 2)
    /// Hardware type ASCII string `7..19` (13 regs / 26B).
    public static let hwTypeCommand: Data = makeModbusReadCommand(startAddr: 7, regCount: 13)

    /// Dynamic strictly read-only cell voltage query `81..(81+N-1)` (clamped to `3...32` cells).
    public static func makeCellsCommand(cellCount: Int) -> Data {
        let clamped = min(32, max(3, cellCount))
        return makeModbusReadCommand(startAddr: 81, regCount: UInt16(clamped))
    }

    private enum QueryKind: Equatable {
        case pack
        case socTempCap
        case tempsOnly
        case capSocOnly
        case cells(Int)
        case statusFault
        case runStateOnly
        case warningsOnly
        case balancing
        case hwType

        var expectedByteCount: Int {
            switch self {
            case .pack: return 12
            case .socTempCap: return 18
            case .tempsOnly: return 4
            case .capSocOnly: return 6
            case .cells(let count): return count * 2
            case .statusFault: return 12
            case .runStateOnly: return 4
            case .warningsOnly: return 4
            case .balancing: return 4
            case .hwType: return 26
            }
        }

        func commandData() -> Data {
            switch self {
            case .pack: return YanyangBMSDriver.packCommand
            case .socTempCap: return YanyangBMSDriver.socTempCapCommand
            case .tempsOnly: return YanyangBMSDriver.tempsOnlyCommand
            case .capSocOnly: return YanyangBMSDriver.capSocOnlyCommand
            case .cells(let count): return YanyangBMSDriver.makeCellsCommand(cellCount: count)
            case .statusFault: return YanyangBMSDriver.statusFaultCommand
            case .runStateOnly: return YanyangBMSDriver.runStateOnlyCommand
            case .warningsOnly: return YanyangBMSDriver.warningsOnlyCommand
            case .balancing: return YanyangBMSDriver.balancingCommand
            case .hwType: return YanyangBMSDriver.hwTypeCommand
            }
        }
    }

    public var kind: BMSKind { .yanyang }
    public var bleProfile: BMSBLEProfile { Self.bleProfileStatic }

    private var frameBuffer: [UInt8] = []
    private var pendingQuery: QueryKind?
    private var pendingQuerySentUptime: TimeInterval?
    private var stepQueue: [QueryKind] = []
    private var cycleCounter: Int = 0
    private var lastCycleStartUptime: TimeInterval?
    private var knownCellCount: Int?
    private var hasReceivedValidDataFrame: Bool = false
    private var hwTypeReceived: Bool = false
    private var splitSocTempCap: Bool = false
    private var splitStatusFault: Bool = false

    public init() {}

    public func reset() {
        frameBuffer.removeAll(keepingCapacity: true)
        pendingQuery = nil
        pendingQuerySentUptime = nil
        stepQueue.removeAll(keepingCapacity: true)
        cycleCounter = 0
        lastCycleStartUptime = nil
        knownCellCount = nil
        hasReceivedValidDataFrame = false
        hwTypeReceived = false
        splitSocTempCap = false
        splitStatusFault = false
    }

    public func matchConfidence(for device: BLEDiscoveredDevice) -> Int {
        var score = 0
        let rawName = device.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let upper = rawName.uppercased()
        let upperID = device.id.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let hasFFE0 = device.advertisedServiceUUIDs.contains { BMSChecksum.uuidMatches($0, expected: "FFE0") }

        if upper.hasPrefix("YY-") || upper.hasPrefix("YY_") || upper.contains("YYBMS")
            || upper.contains("YANYANG") || upper.contains("YYBCU") || rawName.contains("彦阳") {
            score += 90
        } else if !device.advertisesNUS && (upper.contains("HELTEC") || upper.hasPrefix("HT-S")) {
            score += 75
        } else if !device.advertisesNUS && upper.hasPrefix("NIU_") && hasFFE0 {
            score += 55
        } else if !device.advertisesNUS && upperID.hasPrefix("48:87:2D") && hasFFE0 {
            // Shenzhen Da Xia Long Que DX-BT24 BLE UART module commonly paired with YYBMS
            score += 35
        }

        if hasFFE0 && score >= 75 {
            score += 15
        }
        return score
    }

    public func initialHandshakeFrames() -> [Data] {
        frameBuffer.removeAll(keepingCapacity: true)
        stepQueue.removeAll(keepingCapacity: true)
        enqueueSocTempCapSteps(into: &stepQueue)
        enqueueStatusFaultSteps(into: &stepQueue)
        stepQueue.append(.balancing)
        if !hwTypeReceived {
            stepQueue.append(.hwType)
        }
        pendingQuery = .pack
        pendingQuerySentUptime = nil
        cycleCounter = 0
        lastCycleStartUptime = nil
        return [Self.packCommand]
    }

    public func nextPollFrames(
        uptime: TimeInterval,
        connectedAtUptime: TimeInterval,
        lastValidFrameUptime: TimeInterval?,
        lastPollUptime: TimeInterval?,
        pollIntervalSec: TimeInterval
    ) -> [Data] {
        let lastSent = pendingQuerySentUptime ?? lastPollUptime ?? connectedAtUptime

        // If a request is still in flight, wait up to 1.5s before retrying/advancing so 9600-bps UART never collides.
        if let active = pendingQuery {
            guard (uptime - lastSent) >= 1.5 else { return [] }
            if !hasReceivedValidDataFrame && lastValidFrameUptime == nil {
                // Keep retrying core `pack` handshake until the BMS answers at least once.
                pendingQuery = .pack
                pendingQuerySentUptime = uptime
                return [Self.packCommand]
            }
            // Session is alive but this individual step timed out — drop it and advance cleanly.
            pendingQuery = nil
            pendingQuerySentUptime = nil
            if active == .hwType {
                hwTypeReceived = true
            }
        }

        // Continue remaining queued steps in the current poll cycle (spaced by >= 0.15s / next 0.5s watchdog tick).
        if !stepQueue.isEmpty {
            guard (uptime - lastSent) >= 0.15 else { return [] }
            if lastCycleStartUptime == nil {
                lastCycleStartUptime = connectedAtUptime
            }
            let next = stepQueue.removeFirst()
            pendingQuery = next
            pendingQuerySentUptime = uptime
            return [next.commandData()]
        }

        // Start a fresh cycle once `pollIntervalSec` has elapsed since the previous cycle began.
        let cycleRef = lastCycleStartUptime ?? connectedAtUptime
        guard (uptime - cycleRef) >= pollIntervalSec else { return [] }

        cycleCounter += 1
        lastCycleStartUptime = uptime
        enqueueSocTempCapSteps(into: &stepQueue)
        if cycleCounter % 2 == 0 {
            if let count = knownCellCount, (3...32).contains(count) {
                stepQueue.append(.cells(count))
            }
            enqueueStatusFaultSteps(into: &stepQueue)
            stepQueue.append(.balancing)
        }
        if !hwTypeReceived && cycleCounter <= 2 {
            stepQueue.append(.hwType)
        }

        pendingQuery = .pack
        pendingQuerySentUptime = uptime
        return [Self.packCommand]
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
            // 1. Standard Modbus RTU Read Holding Registers reply: `[0x01, 0x03, byteCount, payload..., crcLo, crcHi]`
            if frameBuffer.count >= 3
                && frameBuffer[0] == Self.defaultSlaveID
                && frameBuffer[1] == 0x03 {
                let byteCount = Int(frameBuffer[2])
                guard byteCount >= 2 && byteCount <= 128 && (byteCount % 2) == 0 else {
                    frameBuffer.removeFirst()
                    result.droppedBytes += 1
                    continue
                }
                let totalLen = byteCount + 5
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
                let payload = Array(frame[3..<(3 + byteCount)])
                dispatchValidPayload(payload, into: &telemetry, now: now, uptime: uptime, result: &result)
                continue
            }

            // 2. Modbus Exception reply: `[0x01, 0x83, exCode, crcLo, crcHi]` (fixed 5 bytes)
            if frameBuffer.count >= 2
                && frameBuffer[0] == Self.defaultSlaveID
                && frameBuffer[1] == 0x83 {
                guard frameBuffer.count >= 5 else { break }
                let frame = Array(frameBuffer[0..<5])
                let expectedCrc = BMSChecksum.crc16Modbus(frame[0..<3])
                let actualCrc = BMSChecksum.readUInt16LE(frame, at: 3)
                if expectedCrc != actualCrc {
                    frameBuffer.removeFirst()
                    result.droppedBytes += 1
                    continue
                }
                frameBuffer.removeFirst(5)
                handleModbusException(code: frame[2], result: &result)
                continue
            }

            // 3. Resync to next candidate `[0x01, 0x03]` or `[0x01, 0x83]` header
            if let nextIdx = findNextHeader(in: frameBuffer, from: 1) {
                frameBuffer.removeFirst(nextIdx)
                result.droppedBytes += nextIdx
            } else {
                let keep = min(2, frameBuffer.count)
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

    // MARK: - Dispatch & Exception Fallback

    private func enqueueSocTempCapSteps(into queue: inout [QueryKind]) {
        if splitSocTempCap {
            queue.append(.tempsOnly)
            queue.append(.capSocOnly)
        } else {
            queue.append(.socTempCap)
        }
    }

    private func enqueueStatusFaultSteps(into queue: inout [QueryKind]) {
        if splitStatusFault {
            queue.append(.runStateOnly)
            queue.append(.warningsOnly)
        } else {
            queue.append(.statusFault)
        }
    }

    private func handleModbusException(code: UInt8, result: inout BMSDecodeResult) {
        guard let active = pendingQuery else { return }
        pendingQuery = nil
        pendingQuerySentUptime = nil

        switch active {
        case .socTempCap:
            if !splitSocTempCap {
                splitSocTempCap = true
                stepQueue.removeAll { $0 == .socTempCap }
                stepQueue.insert(contentsOf: [.tempsOnly, .capSocOnly], at: 0)
                result.diagnosticMessage = String(format: "彦阳 BMS 寄存器 112..120 返回异常 0x%02X，已自动切换为分段读取", code)
            }
        case .statusFault:
            if !splitStatusFault {
                splitStatusFault = true
                stepQueue.removeAll { $0 == .statusFault }
                stepQueue.insert(contentsOf: [.runStateOnly, .warningsOnly], at: 0)
                result.diagnosticMessage = String(format: "彦阳 BMS 寄存器 152..157 返回异常 0x%02X，已自动切换为分段读取", code)
            }
        case .hwType:
            hwTypeReceived = true
        default:
            break
        }

        if hasReceivedValidDataFrame {
            result.validFrames += 1
        }
    }

    private func dispatchValidPayload(
        _ payload: [UInt8],
        into telemetry: inout BMSTelemetry,
        now: Date,
        uptime: TimeInterval,
        result: inout BMSDecodeResult
    ) {
        if let expected = pendingQuery, expected.expectedByteCount == payload.count {
            let accepted = applyPayload(payload, as: expected, into: &telemetry, now: now, uptime: uptime, result: &result)
            if accepted {
                pendingQuery = nil
                pendingQuerySentUptime = nil
                return
            }
        }

        // Fallback matching by byteCount + plausibility (supports unsolicited/delayed chunks and direct offline parsing)
        switch payload.count {
        case 12:
            if applyPayload(payload, as: .pack, into: &telemetry, now: now, uptime: uptime, result: &result) {
                if pendingQuery == .pack { pendingQuery = nil; pendingQuerySentUptime = nil }
            }
        case 18:
            if applyPayload(payload, as: .socTempCap, into: &telemetry, now: now, uptime: uptime, result: &result) {
                if pendingQuery == .socTempCap { pendingQuery = nil; pendingQuerySentUptime = nil }
            }
        case 6:
            if applyPayload(payload, as: .capSocOnly, into: &telemetry, now: now, uptime: uptime, result: &result) {
                if pendingQuery == .capSocOnly { pendingQuery = nil; pendingQuerySentUptime = nil }
            }
        case 26:
            if let cells = knownCellCount, cells == 13, Self.looksLikeCellVoltages(payload) {
                _ = applyPayload(payload, as: .cells(13), into: &telemetry, now: now, uptime: uptime, result: &result)
            } else {
                _ = applyPayload(payload, as: .hwType, into: &telemetry, now: now, uptime: uptime, result: &result)
            }
        default:
            if let cells = knownCellCount, payload.count == cells * 2, Self.looksLikeCellVoltages(payload) {
                _ = applyPayload(payload, as: .cells(cells), into: &telemetry, now: now, uptime: uptime, result: &result)
            }
        }
    }

    private func applyPayload(
        _ payload: [UInt8],
        as query: QueryKind,
        into telemetry: inout BMSTelemetry,
        now: Date,
        uptime: TimeInterval,
        result: inout BMSDecodeResult
    ) -> Bool {
        switch query {
        case .pack:
            return parsePack(payload, into: &telemetry, now: now, uptime: uptime, result: &result)
        case .socTempCap:
            return parseSocTempCap(payload, into: &telemetry, now: now, uptime: uptime, result: &result)
        case .tempsOnly:
            return parseTempsOnly(payload, into: &telemetry, now: now, uptime: uptime, result: &result)
        case .capSocOnly:
            return parseCapSocOnly(payload, into: &telemetry, now: now, uptime: uptime, result: &result)
        case .cells(let count):
            return parseCells(payload, expectedCount: count, into: &telemetry, now: now, uptime: uptime, result: &result)
        case .statusFault:
            return parseStatusFault(payload, into: &telemetry, now: now, uptime: uptime, result: &result)
        case .runStateOnly:
            return parseRunStateOnly(payload, into: &telemetry, now: now, uptime: uptime, result: &result)
        case .warningsOnly:
            return parseWarningsOnly(payload, into: &telemetry, now: now, uptime: uptime, result: &result)
        case .balancing:
            return parseBalancing(payload, into: &telemetry, now: now, uptime: uptime, result: &result)
        case .hwType:
            return parseHwType(payload, into: &telemetry, now: now, uptime: uptime, result: &result)
        }
    }

    // MARK: - Register Decoders

    private func parsePack(
        _ payload: [UInt8],
        into telemetry: inout BMSTelemetry,
        now: Date,
        uptime: TimeInterval,
        result: inout BMSDecodeResult
    ) -> Bool {
        guard payload.count >= 12 else { return false }
        let cellCount = Int(payload[0])
        let batteryType = payload[1]
        let voltageVolts = Double(BMSChecksum.readUInt32LE(payload, at: 2)) / 1000.0
        guard (3...32).contains(cellCount), batteryType <= 5, voltageVolts >= 5.0, voltageVolts <= 150.0 else {
            return false
        }

        // Verified in NIUyy & heltecmodbus.py: register 78..79 raw Int32 LE (0.01A) is discharge-positive.
        // Negate into BMSTelemetry charge-positive / discharge-negative convention.
        let rawCurrentCentiA = BMSChecksum.readInt32LE(payload, at: 6)
        let currentAmps = rawCurrentCentiA == 0 ? 0.0 : -(Double(rawCurrentCentiA) / 100.0)

        knownCellCount = cellCount
        // On initial cycle, insert cell voltage read right after SOC/temps once cellCount is known.
        if cycleCounter == 0 && !stepQueue.contains(where: { if case .cells = $0 { return true }; return false }) {
            let insertAt: Int
            if let idx = stepQueue.firstIndex(where: { $0 == .socTempCap || $0 == .capSocOnly }) {
                insertAt = idx + 1
            } else {
                insertAt = 0
            }
            stepQueue.insert(.cells(cellCount), at: min(insertAt, stepQueue.count))
        }

        telemetry.cellCount = cellCount
        telemetry.packVoltageVolts = voltageVolts
        telemetry.currentAmps = currentAmps
        stampProtocolMeta(into: &telemetry, now: now, uptime: uptime)
        telemetry.refreshDerivedMetrics()

        hasReceivedValidDataFrame = true
        result.validFrames += 1
        result.telemetryUpdated = true
        result.detectedKind = .yanyang
        result.protocolLabel = telemetry.detectedProtocolLabel
        return true
    }

    private func parseSocTempCap(
        _ payload: [UInt8],
        into telemetry: inout BMSTelemetry,
        now: Date,
        uptime: TimeInterval,
        result: inout BMSDecodeResult
    ) -> Bool {
        guard payload.count >= 18 else { return false }
        let socRaw = Int(payload[16])
        let sohRaw = Int(payload[17])
        guard socRaw <= 100, sohRaw <= 100 else { return false }

        applyTemperatureRegisters(reg112B0: payload[0], reg112B1: payload[1], reg113B0: payload[2], reg113B1: payload[3], into: &telemetry)

        let designAh = Double(BMSChecksum.readUInt16LE(payload, at: 12)) / 10.0
        let actualAh = Double(BMSChecksum.readUInt16LE(payload, at: 14)) / 10.0
        applyCapacityAndSoc(designAh: designAh, actualAh: actualAh, soc: socRaw, into: &telemetry)

        stampProtocolMeta(into: &telemetry, now: now, uptime: uptime)
        telemetry.refreshDerivedMetrics()

        hasReceivedValidDataFrame = true
        result.validFrames += 1
        result.telemetryUpdated = true
        result.detectedKind = .yanyang
        result.protocolLabel = telemetry.detectedProtocolLabel
        return true
    }

    private func parseTempsOnly(
        _ payload: [UInt8],
        into telemetry: inout BMSTelemetry,
        now: Date,
        uptime: TimeInterval,
        result: inout BMSDecodeResult
    ) -> Bool {
        guard payload.count >= 4 else { return false }
        applyTemperatureRegisters(reg112B0: payload[0], reg112B1: payload[1], reg113B0: payload[2], reg113B1: payload[3], into: &telemetry)
        stampProtocolMeta(into: &telemetry, now: now, uptime: uptime)

        hasReceivedValidDataFrame = true
        result.validFrames += 1
        result.telemetryUpdated = true
        result.detectedKind = .yanyang
        result.protocolLabel = telemetry.detectedProtocolLabel
        return true
    }

    private func parseCapSocOnly(
        _ payload: [UInt8],
        into telemetry: inout BMSTelemetry,
        now: Date,
        uptime: TimeInterval,
        result: inout BMSDecodeResult
    ) -> Bool {
        guard payload.count >= 6 else { return false }
        let socRaw = Int(payload[4])
        let sohRaw = Int(payload[5])
        guard socRaw <= 100, sohRaw <= 100 else { return false }

        let designAh = Double(BMSChecksum.readUInt16LE(payload, at: 0)) / 10.0
        let actualAh = Double(BMSChecksum.readUInt16LE(payload, at: 2)) / 10.0
        applyCapacityAndSoc(designAh: designAh, actualAh: actualAh, soc: socRaw, into: &telemetry)

        stampProtocolMeta(into: &telemetry, now: now, uptime: uptime)
        telemetry.refreshDerivedMetrics()

        hasReceivedValidDataFrame = true
        result.validFrames += 1
        result.telemetryUpdated = true
        result.detectedKind = .yanyang
        result.protocolLabel = telemetry.detectedProtocolLabel
        return true
    }

    private func parseCells(
        _ payload: [UInt8],
        expectedCount: Int,
        into telemetry: inout BMSTelemetry,
        now: Date,
        uptime: TimeInterval,
        result: inout BMSDecodeResult
    ) -> Bool {
        let count = min(expectedCount, payload.count / 2)
        guard count >= 3 else { return false }
        var cells: [Double] = []
        cells.reserveCapacity(count)
        for i in 0..<count {
            let mv = BMSChecksum.readUInt16LE(payload, at: i * 2)
            if mv >= 500 && mv <= 5500 {
                cells.append(Double(mv) / 1000.0)
            }
        }
        guard !cells.isEmpty else { return false }

        telemetry.cellCount = telemetry.cellCount ?? cells.count
        telemetry.cellVoltagesVolts = cells
        telemetry.deltaCellMillivolts = nil // Let refreshDerivedMetrics() recompute accurately from latest cells
        stampProtocolMeta(into: &telemetry, now: now, uptime: uptime)
        telemetry.refreshDerivedMetrics()

        hasReceivedValidDataFrame = true
        result.validFrames += 1
        result.telemetryUpdated = true
        result.detectedKind = .yanyang
        result.protocolLabel = telemetry.detectedProtocolLabel
        return true
    }

    private func parseStatusFault(
        _ payload: [UInt8],
        into telemetry: inout BMSTelemetry,
        now: Date,
        uptime: TimeInterval,
        result: inout BMSDecodeResult
    ) -> Bool {
        guard payload.count >= 12 else { return false }
        let runState1 = BMSChecksum.readUInt32LE(payload, at: 0)
        let warnings = BMSChecksum.readUInt32LE(payload, at: 8)
        applyRunState(runState1, into: &telemetry)
        applyWarnings(warnings, into: &telemetry)
        stampProtocolMeta(into: &telemetry, now: now, uptime: uptime)

        hasReceivedValidDataFrame = true
        result.validFrames += 1
        result.telemetryUpdated = true
        result.detectedKind = .yanyang
        result.protocolLabel = telemetry.detectedProtocolLabel
        return true
    }

    private func parseRunStateOnly(
        _ payload: [UInt8],
        into telemetry: inout BMSTelemetry,
        now: Date,
        uptime: TimeInterval,
        result: inout BMSDecodeResult
    ) -> Bool {
        guard payload.count >= 4 else { return false }
        applyRunState(BMSChecksum.readUInt32LE(payload, at: 0), into: &telemetry)
        stampProtocolMeta(into: &telemetry, now: now, uptime: uptime)

        hasReceivedValidDataFrame = true
        result.validFrames += 1
        result.telemetryUpdated = true
        result.detectedKind = .yanyang
        result.protocolLabel = telemetry.detectedProtocolLabel
        return true
    }

    private func parseWarningsOnly(
        _ payload: [UInt8],
        into telemetry: inout BMSTelemetry,
        now: Date,
        uptime: TimeInterval,
        result: inout BMSDecodeResult
    ) -> Bool {
        guard payload.count >= 4 else { return false }
        applyWarnings(BMSChecksum.readUInt32LE(payload, at: 0), into: &telemetry)
        stampProtocolMeta(into: &telemetry, now: now, uptime: uptime)

        hasReceivedValidDataFrame = true
        result.validFrames += 1
        result.telemetryUpdated = true
        result.detectedKind = .yanyang
        result.protocolLabel = telemetry.detectedProtocolLabel
        return true
    }

    private func parseBalancing(
        _ payload: [UInt8],
        into telemetry: inout BMSTelemetry,
        now: Date,
        uptime: TimeInterval,
        result: inout BMSDecodeResult
    ) -> Bool {
        guard payload.count >= 4 else { return false }
        let mask = BMSChecksum.readUInt32LE(payload, at: 0)
        telemetry.balancingActive = (mask != 0)
        stampProtocolMeta(into: &telemetry, now: now, uptime: uptime)

        hasReceivedValidDataFrame = true
        result.validFrames += 1
        result.telemetryUpdated = true
        result.detectedKind = .yanyang
        result.protocolLabel = telemetry.detectedProtocolLabel
        return true
    }

    private func parseHwType(
        _ payload: [UInt8],
        into telemetry: inout BMSTelemetry,
        now: Date,
        uptime: TimeInterval,
        result: inout BMSDecodeResult
    ) -> Bool {
        guard payload.count >= 2 else { return false }
        let model = BMSChecksum.asciiPrintable(payload, range: 0..<payload.count)
        hwTypeReceived = true
        if !model.isEmpty {
            telemetry.deviceModel = model
            telemetry.detectedProtocolLabel = "彦阳 YYBMS (\(model))"
        }
        stampProtocolMeta(into: &telemetry, now: now, uptime: uptime)

        hasReceivedValidDataFrame = true
        result.validFrames += 1
        result.telemetryUpdated = !model.isEmpty
        result.detectedKind = .yanyang
        result.protocolLabel = telemetry.detectedProtocolLabel
        return true
    }

    // MARK: - Field Helpers

    private func applyTemperatureRegisters(
        reg112B0: UInt8,
        reg112B1: UInt8,
        reg113B0: UInt8,
        reg113B1: UInt8,
        into telemetry: inout BMSTelemetry
    ) {
        // Reg 112: B0 = balancer temp + 40, B1 = MOS temp + 40 (take max valid as mosfetTempC per heltecmodbus.py)
        var mosCandidates: [Double] = []
        if let balC = Self.decodeOffsetTemp(reg112B0) { mosCandidates.append(balC) }
        if let mosC = Self.decodeOffsetTemp(reg112B1) { mosCandidates.append(mosC) }
        if let mosMax = mosCandidates.max() {
            telemetry.mosfetTempC = mosMax
        }

        // Reg 113: B1 = T1 + 40, B0 = T2 + 40
        var cellTemps: [Double] = []
        if let t1 = Self.decodeOffsetTemp(reg113B1) { cellTemps.append(t1) }
        if let t2 = Self.decodeOffsetTemp(reg113B0) { cellTemps.append(t2) }
        if !cellTemps.isEmpty {
            telemetry.temperaturesC = cellTemps
        }
    }

    private func applyCapacityAndSoc(
        designAh: Double,
        actualAh: Double,
        soc: Int,
        into telemetry: inout BMSTelemetry
    ) {
        telemetry.socPercent = min(100, max(0, soc))
        if designAh > 0 {
            telemetry.designCapacityAh = designAh
        }
        if actualAh > 0 {
            telemetry.remainingCapacityAh = actualAh
        } else if designAh > 0 {
            telemetry.remainingCapacityAh = designAh * Double(soc) / 100.0
        }
    }

    private func applyRunState(_ runState1: UInt32, into telemetry: inout BMSTelemetry) {
        // bit 28: charge protection active (0 = charge MOS ON); bit 29: discharge protection active (0 = discharge MOS ON)
        telemetry.chargeMosfetOn = (runState1 & 0x1000_0000) == 0
        telemetry.dischargeMosfetOn = (runState1 & 0x2000_0000) == 0
    }

    private func applyWarnings(_ warnings: UInt32, into telemetry: inout BMSTelemetry) {
        telemetry.faultCode = UInt64(warnings)
        telemetry.faultSummary = Self.formatFaultSummary(warnings)
    }

    private func stampProtocolMeta(into telemetry: inout BMSTelemetry, now: Date, uptime: TimeInterval) {
        telemetry.detectedKind = .yanyang
        if telemetry.detectedProtocolLabel == nil {
            if let model = telemetry.deviceModel, !model.isEmpty {
                telemetry.detectedProtocolLabel = "彦阳 YYBMS (\(model))"
            } else {
                telemetry.detectedProtocolLabel = "彦阳 YYBMS (Modbus)"
            }
        }
        telemetry.lastUpdatedAt = now
        telemetry.lastUpdatedUptime = uptime
    }

    private func findNextHeader(in buf: [UInt8], from start: Int) -> Int? {
        guard start < buf.count else { return nil }
        for i in start..<buf.count {
            if i + 1 < buf.count
                && buf[i] == Self.defaultSlaveID
                && (buf[i + 1] == 0x03 || buf[i + 1] == 0x83) {
                return i
            }
        }
        return nil
    }

    private static func decodeOffsetTemp(_ raw: UInt8) -> Double? {
        guard raw > 0 && raw < 0xFF else { return nil }
        let c = Double(raw) - 40.0
        return (c >= -39.0 && c <= 130.0) ? c : nil
    }

    private static func looksLikeCellVoltages(_ payload: [UInt8]) -> Bool {
        let count = payload.count / 2
        guard count >= 3 else { return false }
        var valid = 0
        for i in 0..<count {
            let mv = BMSChecksum.readUInt16LE(payload, at: i * 2)
            if mv >= 1000 && mv <= 5000 { valid += 1 }
        }
        return valid >= count - 1
    }

    public static func formatFaultSummary(_ warnings: UInt32) -> String? {
        // Ignore bit 15 (full-charge informational protection) so 100% charged packs read healthy.
        let masked = warnings & ~(UInt32(1) << 15)
        guard masked != 0 else { return nil }
        var tags: [String] = []
        if (masked & (1 << 0)) != 0 { tags.append("单体过压") }
        if (masked & (1 << 1)) != 0 { tags.append("单体欠压") }
        if (masked & (1 << 3)) != 0 { tags.append("总压过压") }
        if (masked & (1 << 4)) != 0 { tags.append("总压欠压") }
        if (masked & (1 << 5)) != 0 { tags.append("充电过流") }
        if (masked & ((1 << 6) | (1 << 7))) != 0 { tags.append("放电过流") }
        if (masked & (1 << 8)) != 0 { tags.append("短路保护") }
        if (masked & (1 << 9)) != 0 { tags.append("充电过温") }
        if (masked & (1 << 10)) != 0 { tags.append("充电低温") }
        if (masked & (1 << 11)) != 0 { tags.append("放电过温") }
        if (masked & (1 << 12)) != 0 { tags.append("放电低温") }
        if (masked & (1 << 13)) != 0 { tags.append("MOS 过温") }
        if (masked & (1 << 14)) != 0 { tags.append("低电量告警") }
        if (masked & 0xFFFF_0000) != 0 { tags.append("内部故障") }
        return tags.isEmpty ? String(format: "彦阳告警 0x%X", masked) : tags.joined(separator: " / ")
    }
}
