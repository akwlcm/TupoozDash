// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.bms

import com.zyfzsi.ninebotdash.core.ble.BLEDiscoveredDevice
import java.io.ByteArrayOutputStream
import kotlin.math.min

/**
 * Read-only driver for Jiabaida / Xiaoxiang / LLT Power / Overkill Solar (JBD / 嘉佰达 / 小象) Smart BMS.
 * Exact 1:1 Kotlin port of Swift `JBDBMSDriver.swift`.
 * Reference: `patman15/aiobmsble` (`jbd_bms.py`, Apache-2.0) & `syssi/esphome-jbd-bms` (Apache-2.0).
 */
class JBDBMSDriver : BMSDriver {
    companion object {
        val BLE_PROFILE = BMSBLEProfile(
            preferredServiceUUIDs = listOf("FF00"),
            fallbackServiceUUIDs = emptyList(),
            preferredNotifyUUIDs = listOf("FF01"),
            preferredWriteUUIDs = listOf("FF02"),
            nameHintPrefixes = listOf("JBD-", "JBD_", "XIAOXIANG", "LLT", "SP", "DP", "TITAN-", "SBL-"),
            manufacturerIds = emptyList(),
            skipMtuRequest = true,
            allowAnyNotifyCharacteristicFallback = true
        )

        fun makeReadCommand(cmd: Int): ByteArray {
            val crc = BMSChecksum.jbdChecksum(byteArrayOf((cmd and 0xFF).toByte(), 0x00))
            return byteArrayOf(
                0xDD.toByte(),
                0xA5.toByte(),
                (cmd and 0xFF).toByte(),
                0x00,
                ((crc ushr 8) and 0xFF).toByte(),
                (crc and 0xFF).toByte(),
                0x77
            )
        }

        val BASIC_INFO_COMMAND: ByteArray = makeReadCommand(0x03)
        val CELL_VOLTAGES_COMMAND: ByteArray = makeReadCommand(0x04)
    }

    override val kind: BMSKind = BMSKind.JBD
    override val bleProfile: BMSBLEProfile = BLE_PROFILE

    private var frameBuffer = ByteArray(0)
    private var pollCounter: Int = 0

    override fun reset() {
        frameBuffer = ByteArray(0)
        pollCounter = 0
    }

    override fun matchConfidence(device: BLEDiscoveredDevice): Int {
        var score = 0
        val upper = device.name.trim().uppercase()
        val hasFF00 = device.advertisedServiceUUIDs.any { BMSChecksum.uuidMatches(it, "FF00") }
        if (upper.startsWith("JBD-") || upper.startsWith("JBD_") || upper.contains("XIAOXIANG") || upper.contains("JIABAIDA")) {
            score += 85
        } else if (upper.startsWith("LLT") || upper.startsWith("TITAN-") || upper.startsWith("SBL-") || upper.startsWith("OGR-")) {
            score += 60
        }
        if (hasFF00) {
            score += if (score > 0) 20 else 50
        }
        return score
    }

    override fun initialHandshakeFrames(): List<ByteArray> = listOf(BASIC_INFO_COMMAND.copyOf())

    override fun nextPollFrames(
        uptimeSec: Double,
        connectedAtUptimeSec: Double,
        lastValidFrameUptimeSec: Double?,
        lastPollUptimeSec: Double?,
        pollIntervalSec: Double
    ): List<ByteArray> {
        val lastSent = lastPollUptimeSec ?: connectedAtUptimeSec
        if (uptimeSec - lastSent < pollIntervalSec) return emptyList()
        pollCounter += 1
        return if (pollCounter % 3 == 1) {
            listOf(BASIC_INFO_COMMAND.copyOf(), CELL_VOLTAGES_COMMAND.copyOf())
        } else {
            listOf(BASIC_INFO_COMMAND.copyOf())
        }
    }

    override fun ingestNotification(
        chunk: ByteArray,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): Pair<BMSTelemetry, BMSDecodeResult> {
        if (chunk.isEmpty()) return telemetry to BMSDecodeResult()

        if (chunk.size >= 4 &&
            (chunk[0].toInt() and 0xFF) == 0xDD &&
            (chunk[1].toInt() and 0xFF) in listOf(0x03, 0x04, 0x05) &&
            (chunk[2].toInt() and 0xFF) in listOf(0x00, 0x80) &&
            (frameBuffer.isEmpty() || (frameBuffer[0].toInt() and 0xFF) != 0xDD)
        ) {
            frameBuffer = ByteArray(0)
        }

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
            if ((frameBuffer[0].toInt() and 0xFF) != 0xDD) {
                val idx = frameBuffer.indexOfFirst { (it.toInt() and 0xFF) == 0xDD }
                if (idx >= 0) {
                    frameBuffer = frameBuffer.copyOfRange(idx, frameBuffer.size)
                    droppedBytes += idx
                } else {
                    droppedBytes += frameBuffer.size
                    frameBuffer = ByteArray(0)
                    break
                }
            }
            if (frameBuffer.size < 7) break
            val cmd = frameBuffer[1].toInt() and 0xFF
            val status = frameBuffer[2].toInt() and 0xFF
            val dataLen = frameBuffer[3].toInt() and 0xFF
            val totalLen = dataLen + 7
            if (cmd !in listOf(0x03, 0x04, 0x05) || status !in listOf(0x00, 0x80)) {
                frameBuffer = frameBuffer.copyOfRange(1, frameBuffer.size)
                droppedBytes += 1
                continue
            }
            if (frameBuffer.size < totalLen) break

            val frame = frameBuffer.copyOfRange(0, totalLen)
            if ((frame[totalLen - 1].toInt() and 0xFF) != 0x77) {
                frameBuffer = frameBuffer.copyOfRange(1, frameBuffer.size)
                droppedBytes += 1
                continue
            }

            val expectedCrc = BMSChecksum.jbdChecksum(frame, 2, totalLen - 3)
            val actualCrc = BMSChecksum.readUInt16BE(frame, totalLen - 3)
            if (expectedCrc != actualCrc) {
                frameBuffer = frameBuffer.copyOfRange(1, frameBuffer.size)
                droppedBytes += 1
                continue
            }

            frameBuffer = frameBuffer.copyOfRange(totalLen, frameBuffer.size)
            if ((status and 0x80) != 0) {
                validFrames += 1
                continue
            }

            when (cmd) {
                0x03 -> {
                    if (dataLen >= 23 && frame.size >= 30) {
                        curTelemetry = parseBasicInfo(frame, dataLen, curTelemetry, nowWallMs, uptimeSec)
                        validFrames += 1
                        telemetryUpdated = true
                        detectedKind = BMSKind.JBD
                        protocolLabel = curTelemetry.detectedProtocolLabel
                    }
                }
                0x04 -> {
                    val updated = parseCellVoltages(frame, dataLen, curTelemetry, nowWallMs, uptimeSec)
                    if (updated != null) {
                        curTelemetry = updated
                        validFrames += 1
                        telemetryUpdated = true
                        detectedKind = BMSKind.JBD
                        protocolLabel = curTelemetry.detectedProtocolLabel ?: "嘉佰达 / 小象 JBD"
                    }
                }
                else -> validFrames += 1
            }
        }

        if (frameBuffer.size > 512) {
            droppedBytes += frameBuffer.size
            frameBuffer = ByteArray(0)
        }

        return curTelemetry to BMSDecodeResult(
            validFrames = validFrames,
            droppedBytes = droppedBytes,
            telemetryUpdated = telemetryUpdated,
            detectedKind = detectedKind,
            protocolLabel = protocolLabel
        )
    }

    private fun parseBasicInfo(
        frame: ByteArray,
        dataLen: Int,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): BMSTelemetry {
        val payloadEnd = 4 + dataLen
        val voltage = BMSChecksum.readUInt16BE(frame, 4) / 100.0
        val tempCount = frame[26].toInt() and 0xFF
        val ctrlPos = 27 + tempCount * 2
        val useDeciScale = ctrlPos < payloadEnd && ((frame[ctrlPos].toInt() and 0x80) != 0)
        val divider = if (useDeciScale) 10.0 else 100.0

        val current = BMSChecksum.readInt16BE(frame, 6) / divider
        val remainingAh = BMSChecksum.readUInt16BE(frame, 8) / divider
        val designAh = BMSChecksum.readUInt16BE(frame, 10) / divider
        val cycles = BMSChecksum.readUInt16BE(frame, 12)
        val balancerMask = BMSChecksum.readUInt32BE(frame, 16)
        val problemCode = BMSChecksum.readUInt16BE(frame, 20)
        val swRaw = frame[22].toInt() and 0xFF
        val swStr = "${swRaw ushr 4}.${swRaw and 0x0F}"
        val soc = min(100, frame[23].toInt() and 0xFF)
        val fetByte = frame[24].toInt() and 0xFF
        val chgMos = (fetByte and 0x01) != 0
        val disMos = (fetByte and 0x02) != 0
        val cellCount = min(32, frame[25].toInt() and 0xFF)

        val temps = ArrayList<Double>()
        for (i in 0 until min(tempCount, 8)) {
            val pos = 27 + i * 2
            if (pos + 2 > payloadEnd) break
            val raw = BMSChecksum.readUInt16BE(frame, pos)
            if (raw > 0) {
                val c = (raw - 2731.0) / 10.0
                if (c in -45.0..130.0) temps.add(c)
            }
        }

        val label = if (useDeciScale) "嘉佰达 JBD (大电流 v$swStr)" else "嘉佰达 / 小象 JBD (v$swStr)"
        return telemetry.copy(
            socPercent = soc,
            packVoltageVolts = voltage,
            currentAmps = current,
            remainingCapacityAh = remainingAh,
            designCapacityAh = designAh,
            cycleCount = cycles,
            cellCount = if (cellCount > 0) cellCount else telemetry.cellCount,
            temperaturesC = temps,
            chargeMosfetOn = chgMos,
            dischargeMosfetOn = disMos,
            balancingActive = balancerMask != 0L,
            faultCode = problemCode.toLong(),
            faultSummary = formatFaultSummary(problemCode),
            firmwareVersion = swStr,
            detectedKind = BMSKind.JBD,
            detectedProtocolLabel = label,
            lastUpdatedMs = nowWallMs,
            lastUpdatedUptimeSec = uptimeSec
        ).withRefreshedDerivedMetrics()
    }

    private fun parseCellVoltages(
        frame: ByteArray,
        dataLen: Int,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): BMSTelemetry? {
        val count = min(32, dataLen / 2)
        if (count <= 0) return null
        val cells = ArrayList<Double>(count)
        for (i in 0 until count) {
            val mv = BMSChecksum.readUInt16BE(frame, 4 + i * 2)
            if (mv > 0) cells.add(mv / 1000.0)
        }
        if (cells.isEmpty()) return null
        return telemetry.copy(
            cellVoltagesVolts = cells,
            cellCount = telemetry.cellCount ?: cells.size,
            detectedKind = BMSKind.JBD,
            lastUpdatedMs = nowWallMs,
            lastUpdatedUptimeSec = uptimeSec
        ).withRefreshedDerivedMetrics()
    }

    private fun formatFaultSummary(code: Int): String? {
        if (code == 0) return null
        val tags = ArrayList<String>()
        if ((code and (1 shl 0)) != 0) tags.add("单体过压")
        if ((code and (1 shl 1)) != 0) tags.add("单体欠压")
        if ((code and (1 shl 2)) != 0) tags.add("总压过压")
        if ((code and (1 shl 3)) != 0) tags.add("总压欠压")
        if ((code and (1 shl 4)) != 0) tags.add("充电过温")
        if ((code and (1 shl 5)) != 0) tags.add("充电低温")
        if ((code and (1 shl 6)) != 0) tags.add("放电过温")
        if ((code and (1 shl 7)) != 0) tags.add("放电低温")
        if ((code and (1 shl 8)) != 0) tags.add("充电过流")
        if ((code and (1 shl 9)) != 0) tags.add("放电过流")
        if ((code and (1 shl 10)) != 0) tags.add("短路保护")
        if ((code and (1 shl 11)) != 0) tags.add("前端采样异常")
        if ((code and (1 shl 12)) != 0) tags.add("MOS 软件锁定")
        return if (tags.isEmpty()) "保护状态 0x${code.toString(16).uppercase()}" else tags.joinToString(" / ")
    }
}
