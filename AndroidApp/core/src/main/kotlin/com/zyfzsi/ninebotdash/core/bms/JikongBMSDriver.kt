// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.bms

import com.zyfzsi.ninebotdash.core.ble.BLEDiscoveredDevice
import java.io.ByteArrayOutputStream
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Read-only driver for JiKong (JK / 极空) Smart Active-Balancing BMS over BLE.
 * Exact 1:1 Kotlin port of Swift `JikongBMSDriver.swift`.
 * Reference: `patman15/aiobmsble` (`jikong_bms.py`, Apache-2.0) & `syssi/esphome-jk-bms` (Apache-2.0).
 */
class JikongBMSDriver : BMSDriver {
    companion object {
        val BLE_PROFILE = BMSBLEProfile(
            preferredServiceUUIDs = listOf("FFE0"),
            fallbackServiceUUIDs = emptyList(),
            preferredNotifyUUIDs = listOf("FFE1"),
            preferredWriteUUIDs = listOf("FFE1", "FFE2"),
            nameHintPrefixes = listOf("JK-", "JK_", "JKBMS", "JIKONG"),
            manufacturerIds = listOf(0x0B65, 0x4B4A),
            skipMtuRequest = true,
            allowAnyNotifyCharacteristicFallback = true
        )

        private const val FRAME_LENGTH = 300
        private val RESPONSE_HEADER = byteArrayOf(0x55, 0xAA.toByte(), 0xEB.toByte(), 0x90.toByte())
        private val COMMAND_HEADER = byteArrayOf(0xAA.toByte(), 0x55, 0x90.toByte(), 0xEB.toByte())
        private val BT_MODULE_AT = byteArrayOf(0x41, 0x54, 0x0D, 0x0A)

        fun makeReadCommand(cmd: Int): ByteArray {
            val bytes = ByteArray(20)
            bytes[0] = 0xAA.toByte()
            bytes[1] = 0x55
            bytes[2] = 0x90.toByte()
            bytes[3] = 0xEB.toByte()
            bytes[4] = (cmd and 0xFF).toByte()
            bytes[5] = 0x00
            bytes[19] = BMSChecksum.sum8(bytes, 0, 19).toByte()
            return bytes
        }

        val DEVICE_INFO_COMMAND: ByteArray = makeReadCommand(0x97)
        val CELL_INFO_COMMAND: ByteArray = makeReadCommand(0x96)
    }

    override val kind: BMSKind = BMSKind.JIKONG
    override val bleProfile: BMSBLEProfile = BLE_PROFILE

    private var frameBuffer = ByteArray(0)
    private var swMajorVersion: Int? = null
    private var protocolOffset: Int = 0
    private var deviceInfoReceived: Boolean = false
    private var cellRequestSent: Boolean = false
    private var lastCellInfoUptimeSec: Double? = null

    override fun reset() {
        frameBuffer = ByteArray(0)
        swMajorVersion = null
        protocolOffset = 0
        deviceInfoReceived = false
        cellRequestSent = false
        lastCellInfoUptimeSec = null
    }

    override fun matchConfidence(device: BLEDiscoveredDevice): Int {
        var score = 0
        val upper = device.name.trim().uppercase()
        val hasFFE0 = device.advertisedServiceUUIDs.any { BMSChecksum.uuidMatches(it, "FFE0") }
        val hasJKMfg = device.manufacturerIds.any { it == 0x0B65 || it == 0x4B4A }
        if (hasJKMfg) score += 85
        if (upper.startsWith("JK-") || upper.startsWith("JK_") || upper.contains("JKBMS") || upper.contains("JIKONG")) {
            score += 75
        }
        if (hasFFE0 && score > 0) score += 15
        return score
    }

    override fun initialHandshakeFrames(): List<ByteArray> = listOf(DEVICE_INFO_COMMAND.copyOf())

    override fun nextPollFrames(
        uptimeSec: Double,
        connectedAtUptimeSec: Double,
        lastValidFrameUptimeSec: Double?,
        lastPollUptimeSec: Double?,
        pollIntervalSec: Double
    ): List<ByteArray> {
        val lastSent = lastPollUptimeSec ?: connectedAtUptimeSec
        if (!deviceInfoReceived) {
            if (uptimeSec - lastSent >= 1.2) {
                return if (cellRequestSent) {
                    cellRequestSent = false
                    listOf(DEVICE_INFO_COMMAND.copyOf())
                } else {
                    cellRequestSent = true
                    listOf(CELL_INFO_COMMAND.copyOf())
                }
            }
            return emptyList()
        }
        if (!cellRequestSent) {
            cellRequestSent = true
            return listOf(CELL_INFO_COMMAND.copyOf())
        }
        val ref = lastCellInfoUptimeSec ?: lastValidFrameUptimeSec ?: connectedAtUptimeSec
        if (uptimeSec - ref >= max(pollIntervalSec, 3.0) && uptimeSec - lastSent >= max(pollIntervalSec, 2.0)) {
            return listOf(CELL_INFO_COMMAND.copyOf())
        }
        return emptyList()
    }

    override fun ingestNotification(
        chunk: ByteArray,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): Pair<BMSTelemetry, BMSDecodeResult> {
        if (chunk.isEmpty()) return telemetry to BMSDecodeResult()
        var startOff = 0
        while (chunk.size - startOff >= 4 && matchesPrefix(chunk, startOff, BT_MODULE_AT)) {
            startOff += 4
        }
        if (startOff >= chunk.size) return telemetry to BMSDecodeResult()
        val incoming = if (startOff == 0) chunk else chunk.copyOfRange(startOff, chunk.size)

        val startsWithRsp = incoming.size >= 4 && matchesPrefix(incoming, 0, RESPONSE_HEADER)
        val startsWithCmd = incoming.size >= 4 && matchesPrefix(incoming, 0, COMMAND_HEADER)
        if ((frameBuffer.size >= FRAME_LENGTH && (startsWithRsp || startsWithCmd)) ||
            (frameBuffer.isNotEmpty() && !(frameBuffer.size >= 4 && matchesPrefix(frameBuffer, 0, RESPONSE_HEADER)))
        ) {
            frameBuffer = ByteArray(0)
        }
        if (startsWithCmd && frameBuffer.isEmpty()) {
            return telemetry to BMSDecodeResult()
        }

        val out = ByteArrayOutputStream(frameBuffer.size + incoming.size)
        out.write(frameBuffer)
        out.write(incoming)
        frameBuffer = out.toByteArray()

        var validFrames = 0
        var droppedBytes = 0
        var telemetryUpdated = false
        var detectedKind: BMSKind? = null
        var protocolLabel: String? = null
        var curTelemetry = telemetry

        val firstHdr = findResponseHeader(frameBuffer)
        if (firstHdr != null && firstHdr > 0) {
            frameBuffer = frameBuffer.copyOfRange(firstHdr, frameBuffer.size)
            droppedBytes += firstHdr
        } else if (firstHdr == null && frameBuffer.size >= 4) {
            val keep = min(3, frameBuffer.size)
            val drop = frameBuffer.size - keep
            frameBuffer = frameBuffer.copyOfRange(drop, frameBuffer.size)
            return curTelemetry to BMSDecodeResult(droppedBytes = drop)
        }

        while (frameBuffer.size >= FRAME_LENGTH) {
            if (!matchesPrefix(frameBuffer, 0, RESPONSE_HEADER)) {
                frameBuffer = frameBuffer.copyOfRange(1, frameBuffer.size)
                droppedBytes += 1
                val nextIdx = findResponseHeader(frameBuffer)
                if (nextIdx != null && nextIdx > 0) {
                    frameBuffer = frameBuffer.copyOfRange(nextIdx, frameBuffer.size)
                    droppedBytes += nextIdx
                }
                continue
            }

            val frame = frameBuffer.copyOfRange(0, FRAME_LENGTH)
            val expectedCrc = BMSChecksum.sum8(frame, 0, FRAME_LENGTH - 1)
            val actualCrc = frame[FRAME_LENGTH - 1].toInt() and 0xFF
            if (expectedCrc != actualCrc) {
                frameBuffer = frameBuffer.copyOfRange(4, frameBuffer.size)
                droppedBytes += 4
                continue
            }

            frameBuffer = frameBuffer.copyOfRange(FRAME_LENGTH, frameBuffer.size)
            while (frameBuffer.size >= 4 && matchesPrefix(frameBuffer, 0, BT_MODULE_AT)) {
                frameBuffer = frameBuffer.copyOfRange(4, frameBuffer.size)
            }

            when (frame[4].toInt() and 0xFF) {
                0x03 -> {
                    curTelemetry = parseDeviceInfoFrame(frame, curTelemetry)
                    validFrames += 1
                    detectedKind = BMSKind.JIKONG
                    protocolLabel = curTelemetry.detectedProtocolLabel
                }
                0x02 -> {
                    curTelemetry = parseCellStatusFrame(frame, curTelemetry, nowWallMs, uptimeSec)
                    validFrames += 1
                    telemetryUpdated = true
                    detectedKind = BMSKind.JIKONG
                    protocolLabel = curTelemetry.detectedProtocolLabel
                }
                else -> validFrames += 1
            }
        }

        if (frameBuffer.size > 1024) {
            val drop = frameBuffer.size - FRAME_LENGTH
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

    private fun matchesPrefix(buf: ByteArray, offset: Int, prefix: ByteArray): Boolean {
        if (offset + prefix.size > buf.size) return false
        for (i in prefix.indices) {
            if (buf[offset + i] != prefix[i]) return false
        }
        return true
    }

    private fun findResponseHeader(buf: ByteArray): Int? {
        if (buf.size < 4) return null
        for (i in 0..(buf.size - 4)) {
            if (matchesPrefix(buf, i, RESPONSE_HEADER)) return i
        }
        return null
    }

    private fun parseDeviceInfoFrame(frame: ByteArray, telemetry: BMSTelemetry): BMSTelemetry {
        val model = BMSChecksum.asciiPrintable(frame, 6, 22)
        val swStr = BMSChecksum.asciiPrintable(frame, 30, 38)
        val swMajor = leadingInt(swStr) ?: 11
        swMajorVersion = swMajor
        protocolOffset = if (swMajor < 11) -32 else 0
        deviceInfoReceived = true
        val protoLabel = if (swMajor < 11) "极空 JK02 (24S · v$swStr)" else "极空 JK02 (32S · v$swStr)"
        return telemetry.copy(
            detectedKind = BMSKind.JIKONG,
            deviceModel = model.ifEmpty { null },
            firmwareVersion = swStr.ifEmpty { null },
            detectedProtocolLabel = protoLabel
        )
    }

    private fun parseCellStatusFrame(
        frame: ByteArray,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): BMSTelemetry {
        val off: Int
        val swMaj: Int
        if (deviceInfoReceived) {
            off = protocolOffset
            swMaj = swMajorVersion ?: 11
        } else {
            val v32 = BMSChecksum.readUInt32LE(frame, 150) / 1000.0
            val soc32 = frame[173].toInt() and 0xFF
            val v24 = BMSChecksum.readUInt32LE(frame, 150 - 32) / 1000.0
            val soc24 = frame[173 - 32].toInt() and 0xFF
            val ok32 = v32 in 8.0..130.0 && soc32 <= 100
            val ok24 = v24 in 8.0..130.0 && soc24 <= 100
            if (ok24 && !ok32) {
                off = -32
                swMaj = 10
            } else {
                off = 0
                swMaj = 11
            }
        }
        val halfOff = off / 2

        val cellMask = BMSChecksum.readUInt32LE(frame, 70 + halfOff)
        val cellCount = min(32, java.lang.Long.bitCount(cellMask))
        val cells = ArrayList<Double>(cellCount)
        for (i in 0 until cellCount) {
            val pos = 6 + i * 2
            if (pos + 2 > frame.size) break
            val mv = BMSChecksum.readUInt16LE(frame, pos)
            if (mv > 0) cells.add(mv / 1000.0)
        }

        val deltaV = BMSChecksum.readUInt16LE(frame, 76 + halfOff) / 1000.0
        val voltage = BMSChecksum.readUInt32LE(frame, 150 + off) / 1000.0
        val current = BMSChecksum.readInt32LE(frame, 158 + off) / 1000.0
        val rawProblem = BMSChecksum.readUInt32LE(frame, 166 + off)
        val problemCode = if (off != 0) (rawProblem ushr 16) else rawProblem
        val balancing = (frame[172 + off].toInt() and 0xFF) != 0
        val soc = min(100, frame[173 + off].toInt() and 0xFF)
        val remainingAh = BMSChecksum.readUInt32LE(frame, 174 + off) / 1000.0
        val designAh = BMSChecksum.readUInt32LE(frame, 178 + off) / 1000.0
        val cycles = BMSChecksum.readUInt32LE(frame, 182 + off).toInt()
        val chgMos = (frame[198 + off].toInt() and 0xFF) != 0
        val disMos = (frame[199 + off].toInt() and 0xFF) != 0
        val tempMask = frame[214 + off].toInt() and 0xFF

        val tempDefs: List<Triple<Int, Int, Boolean>> = when {
            swMaj >= 14 -> listOf(
                Triple(0, 144, true), Triple(1, 162, false), Triple(2, 164, false),
                Triple(3, 254, true), Triple(4, 256, false), Triple(5, 258, false)
            )
            swMaj >= 11 -> listOf(
                Triple(0, 144, true), Triple(1, 162, false), Triple(2, 164, false), Triple(3, 254, true)
            )
            else -> listOf(
                Triple(0, 130, false), Triple(1, 132, false), Triple(2, 134, true)
            )
        }
        val temps = ArrayList<Double>()
        var mosTemp: Double? = null
        for ((bit, pos, isMos) in tempDefs) {
            if ((tempMask and (1 shl bit)) == 0 || pos + 2 > frame.size) continue
            val raw = BMSChecksum.readInt16LE(frame, pos)
            if (raw != -2000) {
                val c = raw / 10.0
                if (isMos) {
                    mosTemp = mosTemp?.let { max(it, c) } ?: c
                } else {
                    temps.add(c)
                }
            }
        }

        lastCellInfoUptimeSec = uptimeSec
        val label = telemetry.detectedProtocolLabel ?: if (off == -32) "极空 JK02 (24S)" else "极空 JK02 (32S)"
        return telemetry.copy(
            socPercent = soc,
            packVoltageVolts = voltage,
            currentAmps = current,
            remainingCapacityAh = remainingAh,
            designCapacityAh = designAh,
            cycleCount = cycles,
            cellCount = if (cellCount > 0) cellCount else cells.size.takeIf { it > 0 },
            cellVoltagesVolts = cells,
            deltaCellMillivolts = (deltaV * 1000.0).roundToInt(),
            temperaturesC = temps,
            mosfetTempC = mosTemp,
            chargeMosfetOn = chgMos,
            dischargeMosfetOn = disMos,
            balancingActive = balancing,
            faultCode = problemCode,
            faultSummary = formatFaultSummary(problemCode),
            detectedKind = BMSKind.JIKONG,
            detectedProtocolLabel = label,
            lastUpdatedMs = nowWallMs,
            lastUpdatedUptimeSec = uptimeSec
        ).withRefreshedDerivedMetrics()
    }

    private fun leadingInt(s: String): Int? {
        val digits = s.takeWhile { it in '0'..'9' }
        return digits.toIntOrNull()
    }

    private fun formatFaultSummary(code: Long): String? {
        val masked = code and ((1L shl 4) or (1L shl 19)).inv()
        if (masked == 0L) return null
        val tags = ArrayList<String>()
        if ((masked and (1L shl 1)) != 0L) tags.add("MOS 过温")
        if ((masked and (1L shl 5)) != 0L) tags.add("总压过压")
        if ((masked and (1L shl 6)) != 0L) tags.add("充电过流")
        if ((masked and ((1L shl 7) or (1L shl 14))) != 0L) tags.add("短路保护")
        if ((masked and (1L shl 11)) != 0L) tags.add("单体欠压")
        if ((masked and (1L shl 12)) != 0L) tags.add("总压欠压")
        if ((masked and ((1L shl 13) or (1L shl 25) or (1L shl 26))) != 0L) tags.add("放电过流")
        if ((masked and ((1L shl 8) or (1L shl 15) or (1L shl 21))) != 0L) tags.add("电池过温")
        if ((masked and ((1L shl 9) or (1L shl 27))) != 0L) tags.add("电池低温")
        return if (tags.isEmpty()) "保护状态 0x${masked.toString(16).uppercase()}" else tags.joinToString(" / ")
    }
}
