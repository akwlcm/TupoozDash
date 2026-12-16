// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.bms

import com.zyfzsi.ninebotdash.core.ble.BLEDiscoveredDevice
import kotlin.math.min

/**
 * Read-only driver for Wuhan Yanyang IoT (武汉彦阳物联 / YYBMS / Heltec Modbus SmartBMS OEM) over BLE.
 * Exact 1:1 Kotlin port of Swift `YanyangBMSDriver.swift`.
 *
 * References:
 * - `gunnicom/NIUyy` (`readvalues.py`, BLE `FFE0`/`FFE1`/`FFE2` Modbus RTU over UART bridge)
 * - `mr-manuel/venus-os_dbus-serialbattery` (`heltecmodbus.py`, register map & warning bit definitions)
 *
 * Strictly emits read-only Modbus RTU function code `0x03` (Read Holding Registers), slave `0x01`, CRC-16/MODBUS LE.
 */
class YanyangBMSDriver : BMSDriver {
    private sealed class QueryKind {
        data object Pack : QueryKind()
        data object SocTempCap : QueryKind()
        data object TempsOnly : QueryKind()
        data object CapSocOnly : QueryKind()
        data class Cells(val count: Int) : QueryKind()
        data object StatusFault : QueryKind()
        data object RunStateOnly : QueryKind()
        data object WarningsOnly : QueryKind()
        data object Balancing : QueryKind()
        data object HwType : QueryKind()

        val expectedByteCount: Int
            get() = when (this) {
                Pack -> 12
                SocTempCap -> 18
                TempsOnly -> 4
                CapSocOnly -> 6
                is Cells -> count * 2
                StatusFault -> 12
                RunStateOnly -> 4
                WarningsOnly -> 4
                Balancing -> 4
                HwType -> 26
            }

        fun commandData(): ByteArray = when (this) {
            Pack -> PACK_COMMAND
            SocTempCap -> SOC_TEMP_CAP_COMMAND
            TempsOnly -> TEMPS_ONLY_COMMAND
            CapSocOnly -> CAP_SOC_ONLY_COMMAND
            is Cells -> makeCellsCommand(count)
            StatusFault -> STATUS_FAULT_COMMAND
            RunStateOnly -> RUN_STATE_ONLY_COMMAND
            WarningsOnly -> WARNINGS_ONLY_COMMAND
            Balancing -> BALANCING_COMMAND
            HwType -> HW_TYPE_COMMAND
        }
    }

    companion object {
        const val DEFAULT_SLAVE_ID: Int = 0x01

        val BLE_PROFILE = BMSBLEProfile(
            preferredServiceUUIDs = listOf("FFE0"),
            fallbackServiceUUIDs = listOf("FFF0", "FF00"),
            preferredNotifyUUIDs = listOf("FFE1", "FFF1", "FF01"),
            preferredWriteUUIDs = listOf("FFE2", "FFE1", "FFF2", "FF02"),
            nameHintPrefixes = listOf("YY-", "YY_", "YYBMS", "YANYANG", "彦阳", "YYBCU", "NIU_", "HELTEC"),
            manufacturerIds = emptyList(),
            skipMtuRequest = true,
            allowAnyNotifyCharacteristicFallback = true
        )

        /** Strictly read-only Modbus RTU function code `0x03` (Read Holding Registers) command builder. */
        fun makeModbusReadCommand(
            slaveId: Int = DEFAULT_SLAVE_ID,
            startAddr: Int,
            regCount: Int
        ): ByteArray {
            val frame = ByteArray(8)
            frame[0] = (slaveId and 0xFF).toByte()
            frame[1] = 0x03
            frame[2] = ((startAddr ushr 8) and 0xFF).toByte()
            frame[3] = (startAddr and 0xFF).toByte()
            frame[4] = ((regCount ushr 8) and 0xFF).toByte()
            frame[5] = (regCount and 0xFF).toByte()
            val crc = BMSChecksum.crc16Modbus(frame, 0, 6)
            frame[6] = (crc and 0xFF).toByte()
            frame[7] = ((crc ushr 8) and 0xFF).toByte()
            return frame
        }

        val PACK_COMMAND: ByteArray = makeModbusReadCommand(startAddr = 75, regCount = 6)
        val SOC_TEMP_CAP_COMMAND: ByteArray = makeModbusReadCommand(startAddr = 112, regCount = 9)
        val TEMPS_ONLY_COMMAND: ByteArray = makeModbusReadCommand(startAddr = 112, regCount = 2)
        val CAP_SOC_ONLY_COMMAND: ByteArray = makeModbusReadCommand(startAddr = 118, regCount = 3)
        val STATUS_FAULT_COMMAND: ByteArray = makeModbusReadCommand(startAddr = 152, regCount = 6)
        val RUN_STATE_ONLY_COMMAND: ByteArray = makeModbusReadCommand(startAddr = 152, regCount = 2)
        val WARNINGS_ONLY_COMMAND: ByteArray = makeModbusReadCommand(startAddr = 156, regCount = 2)
        val BALANCING_COMMAND: ByteArray = makeModbusReadCommand(startAddr = 139, regCount = 2)
        val HW_TYPE_COMMAND: ByteArray = makeModbusReadCommand(startAddr = 7, regCount = 13)

        fun makeCellsCommand(cellCount: Int): ByteArray {
            val clamped = cellCount.coerceIn(3, 32)
            return makeModbusReadCommand(startAddr = 81, regCount = clamped)
        }

        private fun decodeOffsetTemp(raw: Int): Double? {
            if (raw <= 0 || raw >= 0xFF) return null
            val c = raw.toDouble() - 40.0
            return if (c in -39.0..130.0) c else null
        }

        private fun looksLikeCellVoltages(payload: ByteArray): Boolean {
            val count = payload.size / 2
            if (count < 3) return false
            var valid = 0
            for (i in 0 until count) {
                val mv = BMSChecksum.readUInt16LE(payload, i * 2)
                if (mv in 1000..5000) valid += 1
            }
            return valid >= count - 1
        }

        fun formatFaultSummary(warnings: Long): String? {
            // Ignore bit 15 (full-charge informational protection) so 100% charged packs read healthy.
            val masked = warnings and (1L shl 15).inv() and 0xFFFF_FFFFL
            if (masked == 0L) return null
            val tags = ArrayList<String>()
            if ((masked and (1L shl 0)) != 0L) tags.add("单体过压")
            if ((masked and (1L shl 1)) != 0L) tags.add("单体欠压")
            if ((masked and (1L shl 3)) != 0L) tags.add("总压过压")
            if ((masked and (1L shl 4)) != 0L) tags.add("总压欠压")
            if ((masked and (1L shl 5)) != 0L) tags.add("充电过流")
            if ((masked and ((1L shl 6) or (1L shl 7))) != 0L) tags.add("放电过流")
            if ((masked and (1L shl 8)) != 0L) tags.add("短路保护")
            if ((masked and (1L shl 9)) != 0L) tags.add("充电过温")
            if ((masked and (1L shl 10)) != 0L) tags.add("充电低温")
            if ((masked and (1L shl 11)) != 0L) tags.add("放电过温")
            if ((masked and (1L shl 12)) != 0L) tags.add("放电低温")
            if ((masked and (1L shl 13)) != 0L) tags.add("MOS 过温")
            if ((masked and (1L shl 14)) != 0L) tags.add("低电量告警")
            if ((masked and 0xFFFF_0000L) != 0L) tags.add("内部故障")
            return if (tags.isEmpty()) "彦阳告警 0x${masked.toString(16).uppercase()}" else tags.joinToString(" / ")
        }
    }

    override val kind: BMSKind = BMSKind.YANYANG
    override val bleProfile: BMSBLEProfile = BLE_PROFILE

    private val frameBuffer = ArrayList<Byte>(128)
    private var pendingQuery: QueryKind? = null
    private var pendingQuerySentUptimeSec: Double? = null
    private val stepQueue = ArrayDeque<QueryKind>()
    private var cycleCounter: Int = 0
    private var lastCycleStartUptimeSec: Double? = null
    private var knownCellCount: Int? = null
    private var hasReceivedValidDataFrame: Boolean = false
    private var hwTypeReceived: Boolean = false
    private var splitSocTempCap: Boolean = false
    private var splitStatusFault: Boolean = false

    override fun reset() {
        frameBuffer.clear()
        pendingQuery = null
        pendingQuerySentUptimeSec = null
        stepQueue.clear()
        cycleCounter = 0
        lastCycleStartUptimeSec = null
        knownCellCount = null
        hasReceivedValidDataFrame = false
        hwTypeReceived = false
        splitSocTempCap = false
        splitStatusFault = false
    }

    override fun matchConfidence(device: BLEDiscoveredDevice): Int {
        var score = 0
        val rawName = device.name.trim()
        val upper = rawName.uppercase()
        val upperId = device.id.trim().uppercase()
        val hasFFE0 = device.advertisedServiceUUIDs.any { BMSChecksum.uuidMatches(it, "FFE0") }

        if (upper.startsWith("YY-") || upper.startsWith("YY_") || upper.contains("YYBMS") ||
            upper.contains("YANYANG") || upper.contains("YYBCU") || rawName.contains("彦阳")
        ) {
            score += 90
        } else if (!device.advertisesNUS && (upper.contains("HELTEC") || upper.startsWith("HT-S"))) {
            score += 75
        } else if (!device.advertisesNUS && upper.startsWith("NIU_") && hasFFE0) {
            score += 55
        } else if (!device.advertisesNUS && upperId.startsWith("48:87:2D") && hasFFE0) {
            score += 35
        }

        if (hasFFE0 && score >= 75) {
            score += 15
        }
        return score
    }

    override fun initialHandshakeFrames(): List<ByteArray> {
        frameBuffer.clear()
        stepQueue.clear()
        enqueueSocTempCapSteps(stepQueue)
        enqueueStatusFaultSteps(stepQueue)
        stepQueue.addLast(QueryKind.Balancing)
        if (!hwTypeReceived) {
            stepQueue.addLast(QueryKind.HwType)
        }
        pendingQuery = QueryKind.Pack
        pendingQuerySentUptimeSec = null
        cycleCounter = 0
        lastCycleStartUptimeSec = null
        return listOf(PACK_COMMAND)
    }

    override fun nextPollFrames(
        uptimeSec: Double,
        connectedAtUptimeSec: Double,
        lastValidFrameUptimeSec: Double?,
        lastPollUptimeSec: Double?,
        pollIntervalSec: Double
    ): List<ByteArray> {
        val lastSent = pendingQuerySentUptimeSec ?: lastPollUptimeSec ?: connectedAtUptimeSec

        val active = pendingQuery
        if (active != null) {
            if (uptimeSec - lastSent < 1.5) return emptyList()
            if (!hasReceivedValidDataFrame && lastValidFrameUptimeSec == null) {
                pendingQuery = QueryKind.Pack
                pendingQuerySentUptimeSec = uptimeSec
                return listOf(PACK_COMMAND)
            }
            pendingQuery = null
            pendingQuerySentUptimeSec = null
            if (active == QueryKind.HwType) {
                hwTypeReceived = true
            }
        }

        if (stepQueue.isNotEmpty()) {
            if (uptimeSec - lastSent < 0.15) return emptyList()
            if (lastCycleStartUptimeSec == null) {
                lastCycleStartUptimeSec = connectedAtUptimeSec
            }
            val next = stepQueue.removeFirst()
            pendingQuery = next
            pendingQuerySentUptimeSec = uptimeSec
            return listOf(next.commandData())
        }

        val cycleRef = lastCycleStartUptimeSec ?: connectedAtUptimeSec
        if (uptimeSec - cycleRef < pollIntervalSec) return emptyList()

        cycleCounter += 1
        lastCycleStartUptimeSec = uptimeSec
        enqueueSocTempCapSteps(stepQueue)
        if (cycleCounter % 2 == 0) {
            val count = knownCellCount
            if (count != null && count in 3..32) {
                stepQueue.addLast(QueryKind.Cells(count))
            }
            enqueueStatusFaultSteps(stepQueue)
            stepQueue.addLast(QueryKind.Balancing)
        }
        if (!hwTypeReceived && cycleCounter <= 2) {
            stepQueue.addLast(QueryKind.HwType)
        }

        pendingQuery = QueryKind.Pack
        pendingQuerySentUptimeSec = uptimeSec
        return listOf(PACK_COMMAND)
    }

    override fun ingestNotification(
        chunk: ByteArray,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): Pair<BMSTelemetry, BMSDecodeResult> {
        if (chunk.isEmpty()) return telemetry to BMSDecodeResult()
        for (b in chunk) frameBuffer.add(b)

        var tel = telemetry
        var validFrames = 0
        var droppedBytes = 0
        var telemetryUpdated = false
        var detectedKind: BMSKind? = null
        var protocolLabel: String? = null
        var diagnosticMessage: String? = null

        while (frameBuffer.isNotEmpty()) {
            val b0 = frameBuffer[0].toInt() and 0xFF

            // 1. Standard Modbus RTU Read Holding Registers reply: `[0x01, 0x03, byteCount, payload..., crcLo, crcHi]`
            if (frameBuffer.size >= 3 && b0 == DEFAULT_SLAVE_ID && (frameBuffer[1].toInt() and 0xFF) == 0x03) {
                val byteCount = frameBuffer[2].toInt() and 0xFF
                if (byteCount < 2 || byteCount > 128 || (byteCount % 2) != 0) {
                    frameBuffer.removeAt(0)
                    droppedBytes += 1
                    continue
                }
                val totalLen = byteCount + 5
                if (frameBuffer.size < totalLen) break

                val frame = ByteArray(totalLen) { frameBuffer[it] }
                val expectedCrc = BMSChecksum.crc16Modbus(frame, 0, totalLen - 2)
                val actualCrc = BMSChecksum.readUInt16LE(frame, totalLen - 2)
                if (expectedCrc != actualCrc) {
                    frameBuffer.removeAt(0)
                    droppedBytes += 1
                    continue
                }

                frameBuffer.subList(0, totalLen).clear()
                val payload = frame.copyOfRange(3, 3 + byteCount)
                val (nextTel, res) = dispatchValidPayload(payload, tel, nowWallMs, uptimeSec)
                tel = nextTel
                validFrames += res.validFrames
                if (res.telemetryUpdated) telemetryUpdated = true
                if (res.detectedKind != null) detectedKind = res.detectedKind
                if (res.protocolLabel != null) protocolLabel = res.protocolLabel
                if (res.diagnosticMessage != null) diagnosticMessage = res.diagnosticMessage
                continue
            }

            // 2. Modbus Exception reply: `[0x01, 0x83, exCode, crcLo, crcHi]` (fixed 5 bytes)
            if (frameBuffer.size >= 2 && b0 == DEFAULT_SLAVE_ID && (frameBuffer[1].toInt() and 0xFF) == 0x83) {
                if (frameBuffer.size < 5) break
                val frame = ByteArray(5) { frameBuffer[it] }
                val expectedCrc = BMSChecksum.crc16Modbus(frame, 0, 3)
                val actualCrc = BMSChecksum.readUInt16LE(frame, 3)
                if (expectedCrc != actualCrc) {
                    frameBuffer.removeAt(0)
                    droppedBytes += 1
                    continue
                }
                frameBuffer.subList(0, 5).clear()
                val exRes = handleModbusException(frame[2].toInt() and 0xFF)
                validFrames += exRes.validFrames
                if (exRes.diagnosticMessage != null) diagnosticMessage = exRes.diagnosticMessage
                continue
            }

            // 3. Resync to next candidate `[0x01, 0x03]` or `[0x01, 0x83]` header
            val nextIdx = findNextHeader(1)
            if (nextIdx != null) {
                frameBuffer.subList(0, nextIdx).clear()
                droppedBytes += nextIdx
            } else {
                val keep = min(2, frameBuffer.size)
                val drop = frameBuffer.size - keep
                if (drop > 0) {
                    frameBuffer.subList(0, drop).clear()
                    droppedBytes += drop
                }
                break
            }
        }

        if (frameBuffer.size > 512) {
            val drop = frameBuffer.size - 160
            frameBuffer.subList(0, drop).clear()
            droppedBytes += drop
        }

        return tel to BMSDecodeResult(
            validFrames = validFrames,
            droppedBytes = droppedBytes,
            telemetryUpdated = telemetryUpdated,
            detectedKind = detectedKind,
            protocolLabel = protocolLabel,
            diagnosticMessage = diagnosticMessage
        )
    }

    private fun enqueueSocTempCapSteps(queue: ArrayDeque<QueryKind>) {
        if (splitSocTempCap) {
            queue.addLast(QueryKind.TempsOnly)
            queue.addLast(QueryKind.CapSocOnly)
        } else {
            queue.addLast(QueryKind.SocTempCap)
        }
    }

    private fun enqueueStatusFaultSteps(queue: ArrayDeque<QueryKind>) {
        if (splitStatusFault) {
            queue.addLast(QueryKind.RunStateOnly)
            queue.addLast(QueryKind.WarningsOnly)
        } else {
            queue.addLast(QueryKind.StatusFault)
        }
    }

    private fun handleModbusException(code: Int): BMSDecodeResult {
        val active = pendingQuery ?: return BMSDecodeResult()
        pendingQuery = null
        pendingQuerySentUptimeSec = null
        var diag: String? = null

        when (active) {
            QueryKind.SocTempCap -> {
                if (!splitSocTempCap) {
                    splitSocTempCap = true
                    stepQueue.removeAll { it == QueryKind.SocTempCap }
                    stepQueue.addFirst(QueryKind.CapSocOnly)
                    stepQueue.addFirst(QueryKind.TempsOnly)
                    diag = "彦阳 BMS 寄存器 112..120 返回异常 0x${code.toString(16).uppercase().padStart(2, '0')}，已自动切换为分段读取"
                }
            }
            QueryKind.StatusFault -> {
                if (!splitStatusFault) {
                    splitStatusFault = true
                    stepQueue.removeAll { it == QueryKind.StatusFault }
                    stepQueue.addFirst(QueryKind.WarningsOnly)
                    stepQueue.addFirst(QueryKind.RunStateOnly)
                    diag = "彦阳 BMS 寄存器 152..157 返回异常 0x${code.toString(16).uppercase().padStart(2, '0')}，已自动切换为分段读取"
                }
            }
            QueryKind.HwType -> {
                hwTypeReceived = true
            }
            else -> Unit
        }

        return BMSDecodeResult(
            validFrames = if (hasReceivedValidDataFrame) 1 else 0,
            diagnosticMessage = diag
        )
    }

    private fun dispatchValidPayload(
        payload: ByteArray,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): Pair<BMSTelemetry, BMSDecodeResult> {
        val expected = pendingQuery
        if (expected != null && expected.expectedByteCount == payload.size) {
            val applied = applyPayload(payload, expected, telemetry, nowWallMs, uptimeSec)
            if (applied != null) {
                pendingQuery = null
                pendingQuerySentUptimeSec = null
                return applied
            }
        }

        when (payload.size) {
            12 -> {
                applyPayload(payload, QueryKind.Pack, telemetry, nowWallMs, uptimeSec)?.let {
                    if (pendingQuery == QueryKind.Pack) {
                        pendingQuery = null
                        pendingQuerySentUptimeSec = null
                    }
                    return it
                }
            }
            18 -> {
                applyPayload(payload, QueryKind.SocTempCap, telemetry, nowWallMs, uptimeSec)?.let {
                    if (pendingQuery == QueryKind.SocTempCap) {
                        pendingQuery = null
                        pendingQuerySentUptimeSec = null
                    }
                    return it
                }
            }
            6 -> {
                applyPayload(payload, QueryKind.CapSocOnly, telemetry, nowWallMs, uptimeSec)?.let {
                    if (pendingQuery == QueryKind.CapSocOnly) {
                        pendingQuery = null
                        pendingQuerySentUptimeSec = null
                    }
                    return it
                }
            }
            26 -> {
                val cells = knownCellCount
                val target = if (cells == 13 && looksLikeCellVoltages(payload)) {
                    QueryKind.Cells(13)
                } else {
                    QueryKind.HwType
                }
                applyPayload(payload, target, telemetry, nowWallMs, uptimeSec)?.let { return it }
            }
            else -> {
                val cells = knownCellCount
                if (cells != null && payload.size == cells * 2 && looksLikeCellVoltages(payload)) {
                    applyPayload(payload, QueryKind.Cells(cells), telemetry, nowWallMs, uptimeSec)?.let { return it }
                }
            }
        }
        return telemetry to BMSDecodeResult()
    }

    private fun applyPayload(
        payload: ByteArray,
        query: QueryKind,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): Pair<BMSTelemetry, BMSDecodeResult>? = when (query) {
        QueryKind.Pack -> parsePack(payload, telemetry, nowWallMs, uptimeSec)
        QueryKind.SocTempCap -> parseSocTempCap(payload, telemetry, nowWallMs, uptimeSec)
        QueryKind.TempsOnly -> parseTempsOnly(payload, telemetry, nowWallMs, uptimeSec)
        QueryKind.CapSocOnly -> parseCapSocOnly(payload, telemetry, nowWallMs, uptimeSec)
        is QueryKind.Cells -> parseCells(payload, query.count, telemetry, nowWallMs, uptimeSec)
        QueryKind.StatusFault -> parseStatusFault(payload, telemetry, nowWallMs, uptimeSec)
        QueryKind.RunStateOnly -> parseRunStateOnly(payload, telemetry, nowWallMs, uptimeSec)
        QueryKind.WarningsOnly -> parseWarningsOnly(payload, telemetry, nowWallMs, uptimeSec)
        QueryKind.Balancing -> parseBalancing(payload, telemetry, nowWallMs, uptimeSec)
        QueryKind.HwType -> parseHwType(payload, telemetry, nowWallMs, uptimeSec)
    }

    private fun parsePack(
        payload: ByteArray,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): Pair<BMSTelemetry, BMSDecodeResult>? {
        if (payload.size < 12) return null
        val cellCount = payload[0].toInt() and 0xFF
        val batteryType = payload[1].toInt() and 0xFF
        val voltageVolts = BMSChecksum.readUInt32LE(payload, 2).toDouble() / 1000.0
        if (cellCount !in 3..32 || batteryType > 5 || voltageVolts < 5.0 || voltageVolts > 150.0) {
            return null
        }

        // Verified in NIUyy & heltecmodbus.py: register 78..79 raw Int32 LE (0.01A) is discharge-positive.
        // Negate into BMSTelemetry charge-positive / discharge-negative convention.
        val rawCurrentCentiA = BMSChecksum.readInt32LE(payload, 6)
        val currentAmps = if (rawCurrentCentiA == 0) 0.0 else -(rawCurrentCentiA.toDouble() / 100.0)

        knownCellCount = cellCount
        if (cycleCounter == 0 && stepQueue.none { it is QueryKind.Cells }) {
            val list = stepQueue.toMutableList()
            val idx = list.indexOfFirst { it == QueryKind.SocTempCap || it == QueryKind.CapSocOnly }
            val insertAt = if (idx >= 0) min(idx + 1, list.size) else 0
            list.add(insertAt, QueryKind.Cells(cellCount))
            stepQueue.clear()
            list.forEach { stepQueue.addLast(it) }
        }

        val updated = stampProtocolMeta(
            telemetry.copy(
                cellCount = cellCount,
                packVoltageVolts = voltageVolts,
                currentAmps = currentAmps
            ),
            nowWallMs,
            uptimeSec
        ).withRefreshedDerivedMetrics()

        hasReceivedValidDataFrame = true
        return updated to BMSDecodeResult(
            validFrames = 1,
            telemetryUpdated = true,
            detectedKind = BMSKind.YANYANG,
            protocolLabel = updated.detectedProtocolLabel
        )
    }

    private fun parseSocTempCap(
        payload: ByteArray,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): Pair<BMSTelemetry, BMSDecodeResult>? {
        if (payload.size < 18) return null
        val socRaw = payload[16].toInt() and 0xFF
        val sohRaw = payload[17].toInt() and 0xFF
        if (socRaw > 100 || sohRaw > 100) return null

        var next = applyTemperatureRegisters(
            reg112B0 = payload[0].toInt() and 0xFF,
            reg112B1 = payload[1].toInt() and 0xFF,
            reg113B0 = payload[2].toInt() and 0xFF,
            reg113B1 = payload[3].toInt() and 0xFF,
            telemetry = telemetry
        )
        val designAh = BMSChecksum.readUInt16LE(payload, 12).toDouble() / 10.0
        val actualAh = BMSChecksum.readUInt16LE(payload, 14).toDouble() / 10.0
        next = applyCapacityAndSoc(designAh, actualAh, socRaw, next)
        next = stampProtocolMeta(next, nowWallMs, uptimeSec).withRefreshedDerivedMetrics()

        hasReceivedValidDataFrame = true
        return next to BMSDecodeResult(
            validFrames = 1,
            telemetryUpdated = true,
            detectedKind = BMSKind.YANYANG,
            protocolLabel = next.detectedProtocolLabel
        )
    }

    private fun parseTempsOnly(
        payload: ByteArray,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): Pair<BMSTelemetry, BMSDecodeResult>? {
        if (payload.size < 4) return null
        val next = stampProtocolMeta(
            applyTemperatureRegisters(
                reg112B0 = payload[0].toInt() and 0xFF,
                reg112B1 = payload[1].toInt() and 0xFF,
                reg113B0 = payload[2].toInt() and 0xFF,
                reg113B1 = payload[3].toInt() and 0xFF,
                telemetry = telemetry
            ),
            nowWallMs,
            uptimeSec
        )
        hasReceivedValidDataFrame = true
        return next to BMSDecodeResult(
            validFrames = 1,
            telemetryUpdated = true,
            detectedKind = BMSKind.YANYANG,
            protocolLabel = next.detectedProtocolLabel
        )
    }

    private fun parseCapSocOnly(
        payload: ByteArray,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): Pair<BMSTelemetry, BMSDecodeResult>? {
        if (payload.size < 6) return null
        val socRaw = payload[4].toInt() and 0xFF
        val sohRaw = payload[5].toInt() and 0xFF
        if (socRaw > 100 || sohRaw > 100) return null

        val designAh = BMSChecksum.readUInt16LE(payload, 0).toDouble() / 10.0
        val actualAh = BMSChecksum.readUInt16LE(payload, 2).toDouble() / 10.0
        val next = stampProtocolMeta(
            applyCapacityAndSoc(designAh, actualAh, socRaw, telemetry),
            nowWallMs,
            uptimeSec
        ).withRefreshedDerivedMetrics()

        hasReceivedValidDataFrame = true
        return next to BMSDecodeResult(
            validFrames = 1,
            telemetryUpdated = true,
            detectedKind = BMSKind.YANYANG,
            protocolLabel = next.detectedProtocolLabel
        )
    }

    private fun parseCells(
        payload: ByteArray,
        expectedCount: Int,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): Pair<BMSTelemetry, BMSDecodeResult>? {
        val count = min(expectedCount, payload.size / 2)
        if (count < 3) return null
        val cells = ArrayList<Double>(count)
        for (i in 0 until count) {
            val mv = BMSChecksum.readUInt16LE(payload, i * 2)
            if (mv in 500..5500) {
                cells.add(mv.toDouble() / 1000.0)
            }
        }
        if (cells.isEmpty()) return null

        val next = stampProtocolMeta(
            telemetry.copy(
                cellCount = telemetry.cellCount ?: cells.size,
                cellVoltagesVolts = cells,
                deltaCellMillivolts = null
            ),
            nowWallMs,
            uptimeSec
        ).withRefreshedDerivedMetrics()

        hasReceivedValidDataFrame = true
        return next to BMSDecodeResult(
            validFrames = 1,
            telemetryUpdated = true,
            detectedKind = BMSKind.YANYANG,
            protocolLabel = next.detectedProtocolLabel
        )
    }

    private fun parseStatusFault(
        payload: ByteArray,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): Pair<BMSTelemetry, BMSDecodeResult>? {
        if (payload.size < 12) return null
        val runState1 = BMSChecksum.readUInt32LE(payload, 0)
        val warnings = BMSChecksum.readUInt32LE(payload, 8)
        val next = stampProtocolMeta(
            telemetry.copy(
                chargeMosfetOn = (runState1 and 0x1000_0000L) == 0L,
                dischargeMosfetOn = (runState1 and 0x2000_0000L) == 0L,
                faultCode = warnings,
                faultSummary = formatFaultSummary(warnings)
            ),
            nowWallMs,
            uptimeSec
        )
        hasReceivedValidDataFrame = true
        return next to BMSDecodeResult(
            validFrames = 1,
            telemetryUpdated = true,
            detectedKind = BMSKind.YANYANG,
            protocolLabel = next.detectedProtocolLabel
        )
    }

    private fun parseRunStateOnly(
        payload: ByteArray,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): Pair<BMSTelemetry, BMSDecodeResult>? {
        if (payload.size < 4) return null
        val runState1 = BMSChecksum.readUInt32LE(payload, 0)
        val next = stampProtocolMeta(
            telemetry.copy(
                chargeMosfetOn = (runState1 and 0x1000_0000L) == 0L,
                dischargeMosfetOn = (runState1 and 0x2000_0000L) == 0L
            ),
            nowWallMs,
            uptimeSec
        )
        hasReceivedValidDataFrame = true
        return next to BMSDecodeResult(
            validFrames = 1,
            telemetryUpdated = true,
            detectedKind = BMSKind.YANYANG,
            protocolLabel = next.detectedProtocolLabel
        )
    }

    private fun parseWarningsOnly(
        payload: ByteArray,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): Pair<BMSTelemetry, BMSDecodeResult>? {
        if (payload.size < 4) return null
        val warnings = BMSChecksum.readUInt32LE(payload, 0)
        val next = stampProtocolMeta(
            telemetry.copy(
                faultCode = warnings,
                faultSummary = formatFaultSummary(warnings)
            ),
            nowWallMs,
            uptimeSec
        )
        hasReceivedValidDataFrame = true
        return next to BMSDecodeResult(
            validFrames = 1,
            telemetryUpdated = true,
            detectedKind = BMSKind.YANYANG,
            protocolLabel = next.detectedProtocolLabel
        )
    }

    private fun parseBalancing(
        payload: ByteArray,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): Pair<BMSTelemetry, BMSDecodeResult>? {
        if (payload.size < 4) return null
        val mask = BMSChecksum.readUInt32LE(payload, 0)
        val next = stampProtocolMeta(
            telemetry.copy(balancingActive = mask != 0L),
            nowWallMs,
            uptimeSec
        )
        hasReceivedValidDataFrame = true
        return next to BMSDecodeResult(
            validFrames = 1,
            telemetryUpdated = true,
            detectedKind = BMSKind.YANYANG,
            protocolLabel = next.detectedProtocolLabel
        )
    }

    private fun parseHwType(
        payload: ByteArray,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): Pair<BMSTelemetry, BMSDecodeResult>? {
        if (payload.size < 2) return null
        val model = BMSChecksum.asciiPrintable(payload, 0, payload.size)
        hwTypeReceived = true
        val withModel = if (model.isNotEmpty()) {
            telemetry.copy(
                deviceModel = model,
                detectedProtocolLabel = "彦阳 YYBMS ($model)"
            )
        } else {
            telemetry
        }
        val next = stampProtocolMeta(withModel, nowWallMs, uptimeSec)
        hasReceivedValidDataFrame = true
        return next to BMSDecodeResult(
            validFrames = 1,
            telemetryUpdated = model.isNotEmpty(),
            detectedKind = BMSKind.YANYANG,
            protocolLabel = next.detectedProtocolLabel
        )
    }

    private fun applyTemperatureRegisters(
        reg112B0: Int,
        reg112B1: Int,
        reg113B0: Int,
        reg113B1: Int,
        telemetry: BMSTelemetry
    ): BMSTelemetry {
        val mosCandidates = buildList {
            decodeOffsetTemp(reg112B0)?.let { add(it) }
            decodeOffsetTemp(reg112B1)?.let { add(it) }
        }
        val cellTemps = buildList {
            decodeOffsetTemp(reg113B1)?.let { add(it) }
            decodeOffsetTemp(reg113B0)?.let { add(it) }
        }
        return telemetry.copy(
            mosfetTempC = mosCandidates.maxOrNull() ?: telemetry.mosfetTempC,
            temperaturesC = if (cellTemps.isNotEmpty()) cellTemps else telemetry.temperaturesC
        )
    }

    private fun applyCapacityAndSoc(
        designAh: Double,
        actualAh: Double,
        soc: Int,
        telemetry: BMSTelemetry
    ): BMSTelemetry {
        val clampedSoc = soc.coerceIn(0, 100)
        val nextDesign = if (designAh > 0.0) designAh else telemetry.designCapacityAh
        val nextRemaining = when {
            actualAh > 0.0 -> actualAh
            designAh > 0.0 -> designAh * clampedSoc / 100.0
            else -> telemetry.remainingCapacityAh
        }
        return telemetry.copy(
            socPercent = clampedSoc,
            designCapacityAh = nextDesign,
            remainingCapacityAh = nextRemaining
        )
    }

    private fun stampProtocolMeta(
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): BMSTelemetry {
        val label = telemetry.detectedProtocolLabel ?: run {
            val model = telemetry.deviceModel
            if (!model.isNullOrEmpty()) "彦阳 YYBMS ($model)" else "彦阳 YYBMS (Modbus)"
        }
        return telemetry.copy(
            detectedKind = BMSKind.YANYANG,
            detectedProtocolLabel = label,
            lastUpdatedMs = nowWallMs,
            lastUpdatedUptimeSec = uptimeSec
        )
    }

    private fun findNextHeader(from: Int): Int? {
        for (i in from until frameBuffer.size) {
            if (i + 1 < frameBuffer.size && (frameBuffer[i].toInt() and 0xFF) == DEFAULT_SLAVE_ID) {
                val fc = frameBuffer[i + 1].toInt() and 0xFF
                if (fc == 0x03 || fc == 0x83) return i
            }
        }
        return null
    }
}
