// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.bms

import com.zyfzsi.ninebotdash.core.ble.BLEDiscoveredDevice
import java.io.ByteArrayOutputStream
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Read-only tri-generation driver for Daly / 100Balance (达锂 / 百衡) Smart BMS over BLE.
 * Exact 1:1 Kotlin port of Swift `DalyBMSDriver.swift`.
 * Reference: `patman15/aiobmsble` (`daly_bms.py`, Apache-2.0) & Daly classic `0xA5` spec.
 */
class DalyBMSDriver : BMSDriver {
    enum class SubProtocol { MODBUS_D2, MODBUS_81, CLASSIC_A5 }

    companion object {
        val BLE_PROFILE = BMSBLEProfile(
            preferredServiceUUIDs = listOf("FFF0"),
            fallbackServiceUUIDs = listOf("FFE0"),
            preferredNotifyUUIDs = listOf("FFF1", "FFE1"),
            preferredWriteUUIDs = listOf("FFF2", "FFE1"),
            nameHintPrefixes = listOf("DL-", "DALY", "100BALANCE"),
            manufacturerIds = listOf(0x0102, 0x0104, 0x0107, 0x0302, 0x0303, 0x0402),
            skipMtuRequest = true,
            allowAnyNotifyCharacteristicFallback = true
        )

        fun makeModbusReadCommand(devId: Int, addr: Int, count: Int): ByteArray {
            val body = byteArrayOf(
                (devId and 0xFF).toByte(),
                0x03,
                ((addr ushr 8) and 0xFF).toByte(),
                (addr and 0xFF).toByte(),
                ((count ushr 8) and 0xFF).toByte(),
                (count and 0xFF).toByte()
            )
            val crc = BMSChecksum.crc16Modbus(body)
            return byteArrayOf(
                body[0], body[1], body[2], body[3], body[4], body[5],
                (crc and 0xFF).toByte(),
                ((crc ushr 8) and 0xFF).toByte()
            )
        }

        val MODBUS_D2_COMMAND: ByteArray = makeModbusReadCommand(0xD2, 0x0000, 62)
        val MODBUS_81_COMMAND: ByteArray = makeModbusReadCommand(0x81, 0x0000, 64)
        val CLASSIC_A5_COMMAND: ByteArray = byteArrayOf(
            0xA5.toByte(), 0x80.toByte(), 0x90.toByte(), 0x08,
            0, 0, 0, 0, 0, 0, 0, 0, 0xBD.toByte()
        )

        private val PROBE_ORDER = listOf(SubProtocol.MODBUS_D2, SubProtocol.MODBUS_81, SubProtocol.CLASSIC_A5)
    }

    override val kind: BMSKind = BMSKind.DALY
    override val bleProfile: BMSBLEProfile = BLE_PROFILE

    private var frameBuffer = ByteArray(0)
    private var lockedSubProtocol: SubProtocol? = null
    private var probeIndex: Int = 0
    private var lastSwitchUptimeSec: Double = 0.0

    override fun reset() {
        frameBuffer = ByteArray(0)
        lockedSubProtocol = null
        probeIndex = 0
        lastSwitchUptimeSec = 0.0
    }

    override fun matchConfidence(device: BLEDiscoveredDevice): Int {
        var score = 0
        val upper = device.name.trim().uppercase()
        val hasFFF0 = device.advertisedServiceUUIDs.any { BMSChecksum.uuidMatches(it, "FFF0") }
        val hasDalyMfg = device.manufacturerIds.any { it in BLE_PROFILE.manufacturerIds }
        if (upper.startsWith("DL-") || upper.contains("DALY") || upper.contains("100BALANCE")) {
            score += 85
        }
        if (hasDalyMfg) score += 75
        if (hasFFF0) score += if (score > 0) 20 else 55
        return score
    }

    override fun initialHandshakeFrames(): List<ByteArray> = listOf(commandFor(PROBE_ORDER[0]))

    override fun nextPollFrames(
        uptimeSec: Double,
        connectedAtUptimeSec: Double,
        lastValidFrameUptimeSec: Double?,
        lastPollUptimeSec: Double?,
        pollIntervalSec: Double
    ): List<ByteArray> {
        lockedSubProtocol?.let { locked ->
            val lastSent = lastPollUptimeSec ?: connectedAtUptimeSec
            if (uptimeSec - lastSent < pollIntervalSec) return emptyList()
            return listOf(commandFor(locked))
        }
        val ref = if (lastSwitchUptimeSec > 0.0) lastSwitchUptimeSec else connectedAtUptimeSec
        if (uptimeSec - ref < 1.5) return emptyList()
        lastSwitchUptimeSec = uptimeSec
        probeIndex = (probeIndex + 1) % PROBE_ORDER.size
        return listOf(commandFor(PROBE_ORDER[probeIndex]))
    }

    private fun commandFor(sub: SubProtocol): ByteArray = when (sub) {
        SubProtocol.MODBUS_D2 -> MODBUS_D2_COMMAND.copyOf()
        SubProtocol.MODBUS_81 -> MODBUS_81_COMMAND.copyOf()
        SubProtocol.CLASSIC_A5 -> CLASSIC_A5_COMMAND.copyOf()
    }

    override fun ingestNotification(
        chunk: ByteArray,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): Pair<BMSTelemetry, BMSDecodeResult> {
        if (chunk.isEmpty()) return telemetry to BMSDecodeResult()

        val out = ByteArrayOutputStream(frameBuffer.size + chunk.size)
        out.write(frameBuffer)
        out.write(chunk)
        frameBuffer = out.toByteArray()

        var validFrames = 0
        var droppedBytes = 0
        var telemetryUpdated = false
        var detectedKind: BMSKind? = null
        var protocolLabel: String? = null
        var curTelemetry = telemetry

        while (frameBuffer.isNotEmpty()) {
            // 1. Modbus 0xD2 / 0x81 reply (`D2|51 03 <byteCount> ... <crcLo> <crcHi>`)
            if (frameBuffer.size >= 3 &&
                ((frameBuffer[0].toInt() and 0xFF) == 0xD2 || (frameBuffer[0].toInt() and 0xFF) == 0x51) &&
                (frameBuffer[1].toInt() and 0xFF) == 0x03
            ) {
                val byteCount = frameBuffer[2].toInt() and 0xFF
                val totalLen = byteCount + 5
                if (byteCount !in 4..220) {
                    frameBuffer = frameBuffer.copyOfRange(1, frameBuffer.size)
                    droppedBytes += 1
                    continue
                }
                if (frameBuffer.size < totalLen) break
                val frame = frameBuffer.copyOfRange(0, totalLen)
                val expectedCrc = BMSChecksum.crc16Modbus(frame, 0, totalLen - 2)
                val actualCrc = BMSChecksum.readUInt16LE(frame, totalLen - 2)
                if (expectedCrc != actualCrc) {
                    frameBuffer = frameBuffer.copyOfRange(1, frameBuffer.size)
                    droppedBytes += 1
                    continue
                }
                frameBuffer = frameBuffer.copyOfRange(totalLen, frameBuffer.size)
                val hdr = frame[0].toInt() and 0xFF
                if (hdr == 0xD2 && byteCount >= 116) {
                    lockedSubProtocol = SubProtocol.MODBUS_D2
                    curTelemetry = parseModbusD2(frame, curTelemetry, nowWallMs, uptimeSec)
                    validFrames += 1
                    telemetryUpdated = true
                    detectedKind = BMSKind.DALY
                    protocolLabel = curTelemetry.detectedProtocolLabel
                } else if (hdr == 0x51 && byteCount >= 124) {
                    lockedSubProtocol = SubProtocol.MODBUS_81
                    curTelemetry = parseModbus81(frame, curTelemetry, nowWallMs, uptimeSec)
                    validFrames += 1
                    telemetryUpdated = true
                    detectedKind = BMSKind.DALY
                    protocolLabel = curTelemetry.detectedProtocolLabel
                } else {
                    validFrames += 1
                }
                continue
            }

            // 2. Classic Daly 0xA5 (`A5 01 <cmd> 08 <8B> <sum8>`)
            if (frameBuffer.size >= 4 &&
                (frameBuffer[0].toInt() and 0xFF) == 0xA5 &&
                (frameBuffer[1].toInt() and 0xFF) == 0x01 &&
                (frameBuffer[3].toInt() and 0xFF) == 0x08
            ) {
                if (frameBuffer.size < 13) break
                val frame = frameBuffer.copyOfRange(0, 13)
                if (BMSChecksum.sum8(frame, 0, 12) != (frame[12].toInt() and 0xFF)) {
                    frameBuffer = frameBuffer.copyOfRange(1, frameBuffer.size)
                    droppedBytes += 1
                    continue
                }
                frameBuffer = frameBuffer.copyOfRange(13, frameBuffer.size)
                lockedSubProtocol = SubProtocol.CLASSIC_A5
                if ((frame[2].toInt() and 0xFF) == 0x90) {
                    curTelemetry = parseClassicA5(frame, curTelemetry, nowWallMs, uptimeSec)
                    validFrames += 1
                    telemetryUpdated = true
                    detectedKind = BMSKind.DALY
                    protocolLabel = curTelemetry.detectedProtocolLabel
                } else {
                    validFrames += 1
                }
                continue
            }

            val nextIdx = findNextHeader(frameBuffer, 1)
            if (nextIdx != null) {
                frameBuffer = frameBuffer.copyOfRange(nextIdx, frameBuffer.size)
                droppedBytes += nextIdx
            } else {
                val keep = min(3, frameBuffer.size)
                val drop = frameBuffer.size - keep
                if (drop > 0) {
                    frameBuffer = frameBuffer.copyOfRange(drop, frameBuffer.size)
                    droppedBytes += drop
                }
                break
            }
        }

        if (frameBuffer.size > 512) {
            val drop = frameBuffer.size - 160
            frameBuffer = frameBuffer.copyOfRange(drop, frameBuffer.size)
            droppedBytes += drop
        }

        return curTelemetry to BMSDecodeResult(
            validFrames = validFrames,
            droppedBytes = droppedBytes,
            telemetryUpdated = telemetryUpdated,
            detectedKind = detectedKind,
            protocolLabel = protocolLabel
        )
    }

    private fun findNextHeader(buf: ByteArray, start: Int): Int? {
        for (i in start until buf.size) {
            if (i + 1 < buf.size) {
                val b0 = buf[i].toInt() and 0xFF
                val b1 = buf[i + 1].toInt() and 0xFF
                if ((b0 == 0xD2 || b0 == 0x51) && b1 == 0x03) return i
                if (b0 == 0xA5 && b1 == 0x01) return i
            }
        }
        return null
    }

    private fun parseModbusD2(
        frame: ByteArray,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): BMSTelemetry {
        val head = 3
        val voltage = BMSChecksum.readUInt16BE(frame, head + 80) / 10.0
        val current = (BMSChecksum.readUInt16BE(frame, head + 82) - 30000.0) / 10.0
        val soc = (BMSChecksum.readUInt16BE(frame, head + 84) / 10.0).roundToInt().coerceIn(0, 100)
        val remainingAh = BMSChecksum.readUInt16BE(frame, head + 96) / 10.0
        val cellCount = min(32, BMSChecksum.readUInt16BE(frame, head + 98))
        val tempCount = min(8, BMSChecksum.readUInt16BE(frame, head + 100))
        val cycles = BMSChecksum.readUInt16BE(frame, head + 102)
        val balancer = BMSChecksum.readUInt16BE(frame, head + 104) != 0
        val chgMos = BMSChecksum.readUInt16BE(frame, head + 106) != 0
        val disMos = BMSChecksum.readUInt16BE(frame, head + 108) != 0
        val deltaMv = BMSChecksum.readUInt16BE(frame, head + 112)

        val cells = ArrayList<Double>(cellCount)
        for (i in 0 until cellCount) {
            val mv = BMSChecksum.readUInt16BE(frame, head + i * 2)
            if (mv > 0) cells.add(mv / 1000.0)
        }

        val temps = ArrayList<Double>()
        val tempBase = head + 32 * 2
        for (i in 0 until tempCount) {
            val raw = BMSChecksum.readUInt16BE(frame, tempBase + i * 2)
            if (raw > 0) {
                val c = raw - 40.0
                if (c in -40.0..130.0) temps.add(c)
            }
        }

        val problemCode = if (frame.size >= head + 126) {
            (BMSChecksum.readUInt32BE(frame, head + 116) shl 32) or BMSChecksum.readUInt32BE(frame, head + 120)
        } else {
            0L
        }

        return telemetry.copy(
            socPercent = soc,
            packVoltageVolts = voltage,
            currentAmps = current,
            remainingCapacityAh = remainingAh,
            cycleCount = cycles,
            cellCount = if (cellCount > 0) cellCount else cells.size.takeIf { it > 0 },
            cellVoltagesVolts = cells,
            deltaCellMillivolts = deltaMv,
            temperaturesC = temps,
            chargeMosfetOn = chgMos,
            dischargeMosfetOn = disMos,
            balancingActive = balancer,
            faultCode = problemCode,
            faultSummary = if (problemCode == 0L) null else "达锂告警 0x${problemCode.toString(16).uppercase()}",
            detectedKind = BMSKind.DALY,
            detectedProtocolLabel = "达锂 / 百衡 (Modbus 0xD2)",
            lastUpdatedMs = nowWallMs,
            lastUpdatedUptimeSec = uptimeSec
        ).withRefreshedDerivedMetrics()
    }

    private fun parseModbus81(
        frame: ByteArray,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): BMSTelemetry {
        val head = 3
        val voltage = BMSChecksum.readUInt16BE(frame, head + 112) / 10.0
        val current = (BMSChecksum.readUInt16BE(frame, head + 114) - 30000.0) / 10.0
        val soc = (BMSChecksum.readUInt16BE(frame, head + 116) / 10.0).roundToInt().coerceIn(0, 100)
        val cellCount = min(48, BMSChecksum.readUInt16BE(frame, head + 120))
        val tempCount = min(8, BMSChecksum.readUInt16BE(frame, head + 122))

        val cells = ArrayList<Double>(cellCount)
        for (i in 0 until cellCount) {
            val mv = BMSChecksum.readUInt16BE(frame, head + i * 2)
            if (mv > 0) cells.add(mv / 1000.0)
        }

        val temps = ArrayList<Double>()
        val tempBase = head + 48 * 2
        for (i in 0 until tempCount) {
            val pos = tempBase + i * 2
            if (pos + 2 > head + 112) break
            val raw = BMSChecksum.readUInt16BE(frame, pos)
            if (raw > 0) {
                val c = raw - 40.0
                if (c in -40.0..130.0) temps.add(c)
            }
        }

        return telemetry.copy(
            socPercent = soc,
            packVoltageVolts = voltage,
            currentAmps = current,
            cellCount = if (cellCount > 0) cellCount else cells.size.takeIf { it > 0 },
            cellVoltagesVolts = cells,
            temperaturesC = temps,
            detectedKind = BMSKind.DALY,
            detectedProtocolLabel = "达锂 / 百衡 (Modbus 0x81)",
            lastUpdatedMs = nowWallMs,
            lastUpdatedUptimeSec = uptimeSec
        ).withRefreshedDerivedMetrics()
    }

    private fun parseClassicA5(
        frame: ByteArray,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): BMSTelemetry {
        val voltage = BMSChecksum.readUInt16BE(frame, 4) / 10.0
        val current = (BMSChecksum.readUInt16BE(frame, 8) - 30000.0) / 10.0
        val soc = (BMSChecksum.readUInt16BE(frame, 10) / 10.0).roundToInt().coerceIn(0, 100)
        return telemetry.copy(
            socPercent = soc,
            packVoltageVolts = voltage,
            currentAmps = current,
            detectedKind = BMSKind.DALY,
            detectedProtocolLabel = "达锂 Daly (经典 0xA5)",
            lastUpdatedMs = nowWallMs,
            lastUpdatedUptimeSec = uptimeSec
        ).withRefreshedDerivedMetrics()
    }
}
