// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.bms

import com.zyfzsi.ninebotdash.core.ble.BLEDiscoveredDevice
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Strictly read-only BLE driver for LuXing (陆行) EM02 / EM2APP Bluetooth battery metering modules.
 * Exact 1:1 Kotlin port of Swift `LuxingBMSDriver.swift`.
 * Protocol layout references the open-source MIT `lswlc33/maibms` (`LuXingProtocol`) read-only spec
 * and real-device EM2APP verification contributed in NinebotDash Issue #45 (`@deanwu333`).
 */
class LuxingBMSDriver(
    private val requireActiveProbeBeforeLock: Boolean = false
) : BMSDriver {
    companion object {
        val BLE_PROFILE = BMSBLEProfile(
            preferredServiceUUIDs = listOf("FFE0"),
            fallbackServiceUUIDs = emptyList(),
            preferredNotifyUUIDs = listOf("FFE1"),
            preferredWriteUUIDs = listOf("FFE2", "FFE1"),
            nameHintPrefixes = listOf("EM2APP", "EM02"),
            manufacturerIds = emptyList(),
            skipMtuRequest = true,
            allowAnyNotifyCharacteristicFallback = true
        )

        const val DEFAULT_SLAVE_ID: Int = 0x01
        const val MIN_REQUEST_INTERVAL_SEC: Double = 0.3
        const val REQUEST_TIMEOUT_SEC: Double = 1.5

        // Register blocks (start address, register count, expected response byteCount).
        const val INFO_START_ADDR: Int = 0x0FA0
        const val INFO_REG_COUNT: Int = 89
        const val INFO_BYTE_COUNT: Int = 178

        const val REALTIME_START_ADDR: Int = 0x0FFC
        const val REALTIME_REG_COUNT: Int = 54
        const val REALTIME_BYTE_COUNT: Int = 108

        const val RELAY_START_ADDR: Int = 0x1068
        const val RELAY_REG_COUNT: Int = 45
        const val RELAY_BYTE_COUNT: Int = 90

        const val CYCLES_START_ADDR: Int = 0x1038
        const val CYCLES_REG_COUNT: Int = 48
        const val CYCLES_BYTE_COUNT: Int = 96

        const val STEP_REALTIME: Int = 0
        const val STEP_RELAY: Int = 1
        const val STEP_CYCLES: Int = 2
        const val STEP_COUNT: Int = 3

        /** Strictly read-only Modbus RTU function code `0x03` (Read Holding Registers) request builder. */
        private fun makeReadCommand(startAddr: Int, regCount: Int): ByteArray {
            val frame = ByteArray(8)
            frame[0] = (DEFAULT_SLAVE_ID and 0xFF).toByte()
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

        // Keep authoritative command frames private so callers cannot mutate the whitelist in place.
        private val infoCommandBytes: ByteArray = makeReadCommand(INFO_START_ADDR, INFO_REG_COUNT)
        private val realtimeCommandBytes: ByteArray = makeReadCommand(REALTIME_START_ADDR, REALTIME_REG_COUNT)
        private val relayCommandBytes: ByteArray = makeReadCommand(RELAY_START_ADDR, RELAY_REG_COUNT)
        private val cyclesCommandBytes: ByteArray = makeReadCommand(CYCLES_START_ADDR, CYCLES_REG_COUNT)
        private val allCommandBytes: List<ByteArray> =
            listOf(infoCommandBytes, realtimeCommandBytes, relayCommandBytes, cyclesCommandBytes)

        val INFO_COMMAND: ByteArray get() = infoCommandBytes.copyOf()
        val REALTIME_COMMAND: ByteArray get() = realtimeCommandBytes.copyOf()
        val RELAY_COMMAND: ByteArray get() = relayCommandBytes.copyOf()
        val CYCLES_COMMAND: ByteArray get() = cyclesCommandBytes.copyOf()
        val ALL_COMMANDS: List<ByteArray> get() = allCommandBytes.map { it.copyOf() }

        /** Boundary read-only whitelist verifying [data] byte-for-byte equals one of the four FC03 requests. */
        fun isPermittedReadOnlyCommand(data: ByteArray): Boolean =
            allCommandBytes.any { it.contentEquals(data) }

        fun commandForStep(step: Int): ByteArray = when (step % STEP_COUNT) {
            STEP_REALTIME -> realtimeCommandBytes.copyOf()
            STEP_RELAY -> relayCommandBytes.copyOf()
            else -> cyclesCommandBytes.copyOf()
        }

        fun expectedByteCountForStep(step: Int): Int = when (step % STEP_COUNT) {
            STEP_REALTIME -> REALTIME_BYTE_COUNT
            STEP_RELAY -> RELAY_BYTE_COUNT
            else -> CYCLES_BYTE_COUNT
        }

        fun isKnownResponseByteCount(byteCount: Int): Boolean =
            byteCount == INFO_BYTE_COUNT ||
                byteCount == REALTIME_BYTE_COUNT ||
                byteCount == RELAY_BYTE_COUNT ||
                byteCount == CYCLES_BYTE_COUNT

        /**
         * Best-effort name check used for GATT characteristic preference (`FFE2`) and auto-probe ordering.
         * Explicitly excludes `CJ01` which shares the `FFE0` bridge but uses an incompatible register map.
         */
        fun looksLikeLuxingDeviceName(rawName: String): Boolean {
            val upper = rawName.trim().uppercase()
            if (upper.startsWith("CJ01")) return false
            return upper.startsWith("EM2APP") || upper.startsWith("EM02")
        }

        /** Returns `true` for known incompatible `CJ01` devices so [AutoDetectBMSDriver] excludes LuXing probing. */
        fun isExcludedDeviceName(rawName: String): Boolean =
            rawName.trim().uppercase().startsWith("CJ01")

        /** Maps LuXing's relayed BMS vendor ID (`d[50]` in the 90B relay block) to a concise Chinese brand label. */
        fun relayBrandName(code: Int): String? = when (code) {
            1 -> "彦阳"
            2 -> "蚂蚁"
            3 -> "嘉佰达"
            4 -> "极空"
            5 -> "超力源"
            6 -> "达锂"
            7 -> "小哈"
            8 -> "陆行电量计"
            9 -> "蓝宝"
            10 -> "蓝宝（带天线）"
            11 -> "黑蛇精灵"
            12 -> "明唐"
            13 -> "小哈换电"
            14 -> "电岭"
            15 -> "锋锐"
            16 -> "比亚迪"
            17 -> "亿纬"
            18 -> "超威"
            19 -> "天能"
            20 -> "闪充"
            21 -> "佰铭城"
            22 -> "黄金锂电"
            23 -> "华集源"
            24 -> "弗铭"
            25 -> "星恒"
            26 -> "新途"
            28 -> "优旦"
            29 -> "中船海为"
            30 -> "克林"
            31 -> "乐充"
            32 -> "澄芯"
            33 -> "新能安"
            34 -> "美顺"
            else -> null
        }

        /**
         * Temperature register encoding (`EM02.js` signed `Int8 - 40`):
         * `0x00` (-40°C) and `0xFF` denote unconnected/invalid; negative `Int8` (`0x80..0xFE`)
         * falls below `-39°C` and is rejected.
         */
        private fun decodeOffsetTemp(raw: Int): Double? {
            val u = raw and 0xFF
            if (u == 0x00 || u == 0xFF) return null
            val c = u.toByte().toInt() - 40
            return if (c in -39..87) c.toDouble() else null
        }
    }

    private sealed class RealtimeDecodeOutcome {
        data object Rejected : RealtimeDecodeOutcome()
        data class LiveAccepted(val telemetry: BMSTelemetry) : RealtimeDecodeOutcome()
        data class EmptyAccepted(val telemetry: BMSTelemetry) : RealtimeDecodeOutcome()
    }

    override val kind: BMSKind = BMSKind.LUXING
    override val bleProfile: BMSBLEProfile = BLE_PROFILE

    private val frameBuffer = ArrayList<Byte>(256)
    private var stepIndex: Int = STEP_REALTIME
    private var pendingStep: Int? = null
    private var pendingSentUptimeSec: Double? = null
    private var lastRealtimeCompleteUptimeSec: Double? = null
    private var lastRelayUptimeSec: Double? = null
    private var lastCyclesUptimeSec: Double? = null
    private var cycleCounter: Int = 0
    private var hasReceivedValidDataFrame: Boolean = false

    private var cachedRelayBrand: String? = null
    private var cachedRelayName: String? = null

    override fun reset() {
        frameBuffer.clear()
        stepIndex = STEP_REALTIME
        pendingStep = null
        pendingSentUptimeSec = null
        lastRealtimeCompleteUptimeSec = null
        lastRelayUptimeSec = null
        lastCyclesUptimeSec = null
        cycleCounter = 0
        hasReceivedValidDataFrame = false
        cachedRelayBrand = null
        cachedRelayName = null
    }

    override fun matchConfidence(device: BLEDiscoveredDevice): Int {
        val rawName = device.name.trim()
        if (isExcludedDeviceName(rawName)) return 0

        var score = 0
        val upper = rawName.uppercase()
        val hasFFE0 = device.advertisedServiceUUIDs.any { BMSChecksum.uuidMatches(it, "FFE0") }
        if (upper.startsWith("EM2APP") || upper.startsWith("EM02")) {
            score += 95
        }
        if (hasFFE0 && score >= 90) {
            score += 5
        }
        return score
    }

    override fun initialHandshakeFrames(): List<ByteArray> {
        frameBuffer.clear()
        stepIndex = STEP_REALTIME
        pendingStep = STEP_REALTIME
        pendingSentUptimeSec = null
        lastRealtimeCompleteUptimeSec = null
        lastRelayUptimeSec = null
        lastCyclesUptimeSec = null
        cycleCounter = 0
        val cmd = commandForStep(STEP_REALTIME)
        if (!isPermittedReadOnlyCommand(cmd)) return emptyList()
        return listOf(cmd)
    }

    override fun nextPollFrames(
        uptimeSec: Double,
        connectedAtUptimeSec: Double,
        lastValidFrameUptimeSec: Double?,
        lastPollUptimeSec: Double?,
        pollIntervalSec: Double
    ): List<ByteArray> {
        val lastSent = pendingSentUptimeSec ?: lastPollUptimeSec ?: connectedAtUptimeSec

        if (pendingStep != null) {
            if (uptimeSec - lastSent < REQUEST_TIMEOUT_SEC) return emptyList()
            // Drop any incomplete / corrupted tail bytes from the timed-out exchange before issuing the next read.
            frameBuffer.clear()
            if (!hasReceivedValidDataFrame && lastValidFrameUptimeSec == null) {
                // Retry realtime block until the first valid live reading arrives.
                pendingStep = STEP_REALTIME
                pendingSentUptimeSec = uptimeSec
                val cmd = realtimeCommandBytes.copyOf()
                if (!isPermittedReadOnlyCommand(cmd)) return emptyList()
                return listOf(cmd)
            }
            // Data is already flowing: skip the timed-out block without retry and advance.
            completePendingAdvance(uptimeSec)
        }

        val current = stepIndex
        if (current == STEP_REALTIME) {
            val cycleRef = lastRealtimeCompleteUptimeSec ?: connectedAtUptimeSec
            if (uptimeSec - cycleRef < pollIntervalSec) return emptyList()
        }
        if (uptimeSec - lastSent < MIN_REQUEST_INTERVAL_SEC) return emptyList()

        pendingStep = current
        pendingSentUptimeSec = uptimeSec
        val cmd = commandForStep(current)
        if (!isPermittedReadOnlyCommand(cmd)) return emptyList()
        return listOf(cmd)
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
            if (b0 != DEFAULT_SLAVE_ID) {
                dropHead(1)
                droppedBytes += 1
                continue
            }
            if (frameBuffer.size < 2) break
            val fc = frameBuffer[1].toInt() and 0xFF

            // 1. Normal Modbus RTU FC03 reply: `[0x01, 0x03, byteCount, payload..., crcLo, crcHi]`
            if (fc == 0x03) {
                if (frameBuffer.size < 3) break
                val byteCount = frameBuffer[2].toInt() and 0xFF
                if (!isKnownResponseByteCount(byteCount)) {
                    dropHead(1)
                    droppedBytes += 1
                    continue
                }
                val totalLen = byteCount + 5
                if (frameBuffer.size < totalLen) {
                    // Only scan ahead for an embedded complete FC03 frame when the leading header's length
                    // does NOT match our in-flight request (e.g. corrupt `01 03 B2` ahead of a 108B reply).
                    // If it matches the expected response length, let the fragmented frame finish arriving
                    // (or expire on the 1.5s request timeout) so payload bytes cannot prematurely truncate it.
                    val matchesPending = pendingStep?.let { expectedByteCountForStep(it) == byteCount } ?: false
                    if (!matchesPending) {
                        val embeddedIdx = findEmbeddedValidFC03FrameStart()
                        if (embeddedIdx != null) {
                            dropHead(embeddedIdx)
                            droppedBytes += embeddedIdx
                            continue
                        }
                    }
                    break
                }

                val frame = ByteArray(totalLen) { frameBuffer[it] }
                val expectedCrc = BMSChecksum.crc16Modbus(frame, 0, totalLen - 2)
                val actualCrc = BMSChecksum.readUInt16LE(frame, totalLen - 2)
                if (expectedCrc != actualCrc) {
                    dropHead(1)
                    droppedBytes += 1
                    continue
                }

                dropHead(totalLen)
                val payload = frame.copyOfRange(3, 3 + byteCount)
                when (byteCount) {
                    REALTIME_BYTE_COUNT -> {
                        when (val outcome = decodeRealtime(payload, tel, nowWallMs, uptimeSec)) {
                            is RealtimeDecodeOutcome.LiveAccepted -> {
                                tel = outcome.telemetry
                                hasReceivedValidDataFrame = true
                                validFrames += 1
                                telemetryUpdated = true
                                detectedKind = BMSKind.LUXING
                                protocolLabel = tel.detectedProtocolLabel
                                val expected = pendingStep
                                if (expected != null && expectedByteCountForStep(expected) == byteCount) {
                                    completePendingAdvance(uptimeSec)
                                }
                            }
                            is RealtimeDecodeOutcome.EmptyAccepted -> {
                                // Realtime frame carried no live electrical reading (e.g. only static rated capacity):
                                // publish cleared fields and advance rotation, but do NOT refresh watchdog liveness.
                                tel = outcome.telemetry
                                telemetryUpdated = true
                                if (hasReceivedValidDataFrame) {
                                    detectedKind = BMSKind.LUXING
                                    protocolLabel = tel.detectedProtocolLabel
                                }
                                val expected = pendingStep
                                if (expected != null && expectedByteCountForStep(expected) == byteCount) {
                                    completePendingAdvance(uptimeSec)
                                }
                            }
                            RealtimeDecodeOutcome.Rejected -> Unit
                        }
                    }
                    RELAY_BYTE_COUNT -> {
                        val decoded = decodeRelay(payload, tel, uptimeSec)
                        if (decoded != null) {
                            tel = decoded
                            // Metadata-only block: never increments `validFrames` (prevents pre-realtime AutoDetect
                            // lock and prevents stale live readings from indefinitely defeating the watchdog).
                            if (tel.hasValidBatteryData) telemetryUpdated = true
                            if (hasReceivedValidDataFrame) {
                                detectedKind = BMSKind.LUXING
                                protocolLabel = tel.detectedProtocolLabel
                            }
                            val expected = pendingStep
                            if (expected != null && expectedByteCountForStep(expected) == byteCount) {
                                completePendingAdvance(uptimeSec)
                            }
                        }
                    }
                    CYCLES_BYTE_COUNT -> {
                        val decoded = decodeCycles(payload, tel, uptimeSec)
                        if (decoded != null) {
                            tel = decoded
                            if (tel.hasValidBatteryData) telemetryUpdated = true
                            if (hasReceivedValidDataFrame) {
                                detectedKind = BMSKind.LUXING
                                protocolLabel = tel.detectedProtocolLabel
                            }
                            val expected = pendingStep
                            if (expected != null && expectedByteCountForStep(expected) == byteCount) {
                                completePendingAdvance(uptimeSec)
                            }
                        }
                    }
                    else -> {
                        // Info block (178B): pacing-only, never decoded into telemetry and never refreshes liveness.
                    }
                }
                continue
            }

            // 2. Modbus exception reply: `[0x01, 0x83, exCode, crcLo, crcHi]` (fixed 5 bytes)
            if (fc == 0x83) {
                if (frameBuffer.size < 5) break
                val frame = ByteArray(5) { frameBuffer[it] }
                val expectedCrc = BMSChecksum.crc16Modbus(frame, 0, 3)
                val actualCrc = BMSChecksum.readUInt16LE(frame, 3)
                if (expectedCrc != actualCrc) {
                    dropHead(1)
                    droppedBytes += 1
                    continue
                }
                dropHead(5)
                // Never count an exception as a valid live frame: prevents incompatible FFE0 Modbus boards
                // (e.g. Yanyang / CJ01) from locking AutoDetect and ensures persistent realtime errors still
                // trigger the client's stale-data reconnect watchdog.
                val active = pendingStep
                if (active != null) {
                    if (active == STEP_REALTIME && !hasReceivedValidDataFrame) {
                        val code = frame[2].toInt() and 0xFF
                        diagnosticMessage =
                            "陆行电量计实时数据块返回 Modbus 异常 0x${code.toString(16).uppercase().padStart(2, '0')}"
                        pendingStep = null
                        pendingSentUptimeSec = null
                    } else {
                        completePendingAdvance(uptimeSec)
                    }
                }
                continue
            }

            // 3. Resync to next plausible `[0x01, 0x03|0x83]` header.
            val nextIdx = findNextHeader(1)
            if (nextIdx != null) {
                dropHead(nextIdx)
                droppedBytes += nextIdx
            } else {
                val keep = minOf(1, frameBuffer.size)
                val drop = frameBuffer.size - keep
                if (drop > 0) {
                    dropHead(drop)
                    droppedBytes += drop
                }
                break
            }
        }

        if (frameBuffer.size > 1024) {
            val drop = frameBuffer.size - 256
            dropHead(drop)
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

    // MARK: - Block Decoders

    /**
     * Realtime block (byteCount 108). Multi-byte fields are little-endian; offsets are relative to
     * the start of the payload (after `[0x01, 0x03, byteCount]`).
     */
    private fun decodeRealtime(
        d: ByteArray,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): RealtimeDecodeOutcome {
        if (d.size < REALTIME_BYTE_COUNT) return RealtimeDecodeOutcome.Rejected
        if (!hasReceivedValidDataFrame && requireActiveProbeBeforeLock && pendingStep != STEP_REALTIME) {
            return RealtimeDecodeOutcome.Rejected
        }

        val cellCount = d[0].toInt() and 0xFF
        if (cellCount > 30) return RealtimeDecodeOutcome.Rejected
        val mosSensorCount = d[2].toInt() and 0xFF
        val balaSensorCount = d[4].toInt() and 0xFF
        val ntcCount = d[7].toInt() and 0xFF
        if (mosSensorCount > 8 || balaSensorCount > 8 || ntcCount > 16) return RealtimeDecodeOutcome.Rejected

        // Keep MOS / balancer temperatures in `mosfetTempC` (same convention as YanyangBMSDriver)
        // and battery NTC probes `T1..T8` in `temperaturesC`.
        val mosCandidates = ArrayList<Double>(2)
        if (mosSensorCount > 0) {
            decodeOffsetTemp(d[3].toInt() and 0xFF)?.let { mosCandidates.add(it) }
        }
        if (balaSensorCount > 0) {
            decodeOffsetTemp(d[5].toInt() and 0xFF)?.let { mosCandidates.add(it) }
        }
        val mosTemp = mosCandidates.maxOrNull()

        val temps = ArrayList<Double>()
        val clampedNtc = minOf(ntcCount, 8)
        for (i in 0 until clampedNtc) {
            decodeOffsetTemp(d[8 + i].toInt() and 0xFF)?.let { temps.add(it) }
        }

        val rawVoltageMv = BMSChecksum.readUInt32LE(d, 22)
        val voltageVolts = when {
            rawVoltageMv == 0xFFFF_FFFFL -> null
            rawVoltageMv in 1L..650_000L -> rawVoltageMv / 1000.0
            else -> null
        }

        val rawCurrentCentiA = BMSChecksum.readInt32LE(d, 26)
        val currentAmps = when {
            rawCurrentCentiA == Int.MAX_VALUE -> null
            abs(rawCurrentCentiA.toLong()) > 1_000_000L -> null
            rawCurrentCentiA == 0 -> 0.0
            // EM02 wire current is discharge-positive; negate into BMSTelemetry charge-positive convention.
            else -> -(rawCurrentCentiA / 100.0)
        }

        // Align strictly with `BMSTelemetry.withRefreshedDerivedMetrics()` (`0.5 < v < 5.5` -> `501..5499 mV`).
        val cells = ArrayList<Double>(cellCount)
        for (i in 0 until cellCount) {
            val mv = BMSChecksum.readUInt16LE(d, 30 + i * 2)
            if (mv in 501..5499) cells.add(mv / 1000.0)
        }
        val rawMaxCellMv = BMSChecksum.readUInt16LE(d, 92)
        val rawMinCellMv = BMSChecksum.readUInt16LE(d, 94)
        val rawMaxValid = rawMaxCellMv in 501..5499
        val rawMinValid = rawMinCellMv in 501..5499
        val explicitConsistent = !(rawMinValid && rawMaxValid && rawMinCellMv > rawMaxCellMv)
        val explicitMaxVolts = if (explicitConsistent && rawMaxValid) rawMaxCellMv / 1000.0 else null
        val explicitMinVolts = if (explicitConsistent && rawMinValid) rawMinCellMv / 1000.0 else null

        val rawDesignDeciAh = BMSChecksum.readUInt16LE(d, 102)
        val designAh = if (rawDesignDeciAh == 0xFFFF || rawDesignDeciAh == 0) {
            null
        } else {
            val ah = rawDesignDeciAh / 10.0
            if (ah <= 2000.0) ah else null
        }

        val socRaw = d[106].toInt() and 0xFF
        val soc = if (socRaw <= 100) socRaw else null

        // Validity gates:
        // 1. Before initial lock, require a plausible pack voltage (>= 5.0V) so all-zero or non-LuXing
        //    108B frames cannot falsely lock `AutoDetectBMSDriver`.
        // 2. Static `designAh` alone does NOT constitute a live electrical reading and MUST NOT renew
        //    the client's stale-frame watchdog; once locked, a sentinel-only / capacity-only realtime
        //    frame still clears stale live readings and advances rotation without incrementing `validFrames`.
        val hasPlausibleVoltage = (voltageVolts ?: 0.0) >= 5.0
        val hasLiveElectricalReading = voltageVolts != null ||
            cells.isNotEmpty() ||
            explicitMinVolts != null ||
            explicitMaxVolts != null ||
            (currentAmps != null && currentAmps != 0.0) ||
            (soc != null && soc != 0)
        if (!hasReceivedValidDataFrame && !hasPlausibleVoltage) {
            return RealtimeDecodeOutcome.Rejected
        }

        val computedRemainingAh = if (designAh != null && soc != null) {
            designAh * soc / 100.0
        } else {
            null
        }

        // Overwrite live fields cleanly from this frame so invalid/sentinel transitions clear stale data.
        val updated = telemetry.copy(
            cellCount = if (cellCount in 1..30) cellCount else null,
            cellVoltagesVolts = cells,
            minCellVolts = null,
            maxCellVolts = null,
            deltaCellMillivolts = null,
            packVoltageVolts = voltageVolts,
            currentAmps = currentAmps,
            dischargePowerWatts = null,
            socPercent = soc,
            designCapacityAh = designAh,
            remainingCapacityAh = computedRemainingAh,
            temperaturesC = temps,
            mosfetTempC = mosTemp
        )
        var refreshed = stampProtocolMeta(
            telemetry = updated,
            nowWallMs = if (hasLiveElectricalReading) nowWallMs else null,
            uptimeSec = if (hasLiveElectricalReading) uptimeSec else null,
            updateLiveTimestamp = hasLiveElectricalReading
        ).withRefreshedDerivedMetrics()

        // Prefer valid explicit cell extremes (including single-sided valid min or max when the other is 0xFFFF).
        if (explicitMinVolts != null || explicitMaxVolts != null) {
            val nextMin = if (explicitMinVolts != null) {
                refreshed.minCellVolts?.let { min(it, explicitMinVolts) } ?: explicitMinVolts
            } else {
                refreshed.minCellVolts
            }
            val nextMax = if (explicitMaxVolts != null) {
                refreshed.maxCellVolts?.let { max(it, explicitMaxVolts) } ?: explicitMaxVolts
            } else {
                refreshed.maxCellVolts
            }
            val nextDelta = if (nextMin != null && nextMax != null && nextMax >= nextMin) {
                max(0, ((nextMax - nextMin) * 1000.0).roundToInt())
            } else {
                null
            }
            refreshed = refreshed.copy(
                minCellVolts = nextMin,
                maxCellVolts = nextMax,
                deltaCellMillivolts = nextDelta
            )
        }
        return if (hasLiveElectricalReading) {
            RealtimeDecodeOutcome.LiveAccepted(refreshed)
        } else {
            RealtimeDecodeOutcome.EmptyAccepted(refreshed)
        }
    }

    /** Relay block (byteCount 90): bound/connection flags, brand ID, ASCII name, MAC. */
    private fun decodeRelay(
        d: ByteArray,
        telemetry: BMSTelemetry,
        uptimeSec: Double
    ): BMSTelemetry? {
        if (d.size < RELAY_BYTE_COUNT) return null
        // d[18..21] is the relayed board's own voltage — deliberately ignored so it never merges
        // into the metering module's pack voltage.
        val brandName = relayBrandName(d[50].toInt() and 0xFF)
        val relayName = BMSChecksum.asciiPrintable(d, 51, 84)
        cachedRelayBrand = brandName
        cachedRelayName = relayName.ifEmpty { null }
        lastRelayUptimeSec = uptimeSec
        return stampProtocolMeta(
            telemetry = telemetry,
            nowWallMs = null,
            uptimeSec = null,
            updateLiveTimestamp = false
        )
    }

    /** Cycles block (byteCount 96): charge cycle count as `u16 LE` (`0xFFFF` invalid; `0..65534` valid). */
    private fun decodeCycles(
        d: ByteArray,
        telemetry: BMSTelemetry,
        uptimeSec: Double
    ): BMSTelemetry? {
        if (d.size < CYCLES_BYTE_COUNT) return null
        val cycles = BMSChecksum.readUInt16LE(d, 0)
        val next = if (hasReceivedValidDataFrame) {
            telemetry.copy(cycleCount = if (cycles <= 65_534) cycles else null)
        } else {
            telemetry
        }
        lastCyclesUptimeSec = uptimeSec
        return stampProtocolMeta(
            telemetry = next,
            nowWallMs = null,
            uptimeSec = null,
            updateLiveTimestamp = false
        )
    }

    private fun stampProtocolMeta(
        telemetry: BMSTelemetry,
        nowWallMs: Long?,
        uptimeSec: Double?,
        updateLiveTimestamp: Boolean
    ): BMSTelemetry {
        val nonSelfBrand = cachedRelayBrand?.takeIf { it != "陆行电量计" }
        val relayLabel = nonSelfBrand ?: cachedRelayName
        var next = telemetry
        if (hasReceivedValidDataFrame || updateLiveTimestamp) {
            next = next.copy(
                detectedKind = BMSKind.LUXING,
                detectedProtocolLabel = if (!relayLabel.isNullOrEmpty()) "陆行电量计（中继：$relayLabel）" else "陆行电量计",
                deviceModel = cachedRelayName ?: nonSelfBrand
            )
        }
        if (updateLiveTimestamp && nowWallMs != null && uptimeSec != null) {
            next = next.copy(
                lastUpdatedMs = nowWallMs,
                lastUpdatedUptimeSec = uptimeSec
            )
        }
        return next
    }

    // MARK: - Adaptive Rotation & Resync Helpers

    private fun completePendingAdvance(uptimeSec: Double) {
        val finished = pendingStep ?: return
        pendingStep = null
        pendingSentUptimeSec = null
        when (finished % STEP_COUNT) {
            STEP_REALTIME -> {
                cycleCounter += 1
                lastRealtimeCompleteUptimeSec = uptimeSec
                stepIndex = nextStepAfterRealtime()
            }
            else -> stepIndex = STEP_REALTIME
        }
    }

    private fun nextStepAfterRealtime(): Int {
        if (cycleCounter <= 2 && (lastRelayUptimeSec == null || lastCyclesUptimeSec == null)) {
            return when {
                lastRelayUptimeSec == null && lastCyclesUptimeSec == null ->
                    if (cycleCounter % 2 == 1) STEP_RELAY else STEP_CYCLES
                lastRelayUptimeSec == null -> STEP_RELAY
                else -> STEP_CYCLES
            }
        }
        if (cycleCounter % 5 == 0) {
            val relayRef = lastRelayUptimeSec
            val cyclesRef = lastCyclesUptimeSec
            return when {
                relayRef == null && cyclesRef == null ->
                    if (cycleCounter % 10 == 0) STEP_CYCLES else STEP_RELAY
                relayRef == null -> STEP_RELAY
                cyclesRef == null -> STEP_CYCLES
                relayRef <= cyclesRef -> STEP_RELAY
                else -> STEP_CYCLES
            }
        }
        return STEP_REALTIME
    }

    private fun findEmbeddedValidFC03FrameStart(): Int? {
        val minFrameLen = RELAY_BYTE_COUNT + 5 // shortest valid FC03 frame (95B)
        if (frameBuffer.size <= minFrameLen) return null
        val maxStart = frameBuffer.size - minFrameLen
        for (idx in 1..maxStart) {
            if ((frameBuffer[idx].toInt() and 0xFF) != DEFAULT_SLAVE_ID) continue
            if ((frameBuffer[idx + 1].toInt() and 0xFF) != 0x03) continue
            val bc = frameBuffer[idx + 2].toInt() and 0xFF
            if (!isKnownResponseByteCount(bc)) continue
            val totalLen = bc + 5
            if (idx + totalLen > frameBuffer.size) continue
            val candidate = ByteArray(totalLen) { frameBuffer[idx + it] }
            val expectedCrc = BMSChecksum.crc16Modbus(candidate, 0, totalLen - 2)
            val actualCrc = BMSChecksum.readUInt16LE(candidate, totalLen - 2)
            if (expectedCrc == actualCrc) return idx
        }
        return null
    }

    private fun findNextHeader(from: Int): Int? {
        for (i in from until frameBuffer.size) {
            if ((frameBuffer[i].toInt() and 0xFF) == DEFAULT_SLAVE_ID && i + 1 < frameBuffer.size) {
                val fc = frameBuffer[i + 1].toInt() and 0xFF
                if (fc == 0x03 || fc == 0x83) return i
            }
        }
        return null
    }

    private fun dropHead(count: Int) {
        if (count <= 0) return
        if (count >= frameBuffer.size) {
            frameBuffer.clear()
        } else {
            frameBuffer.subList(0, count).clear()
        }
    }
}
