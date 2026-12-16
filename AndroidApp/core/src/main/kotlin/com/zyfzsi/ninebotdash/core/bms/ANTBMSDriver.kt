// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.bms

import com.zyfzsi.ninebotdash.core.ble.BLEDiscoveredDevice
import java.io.ByteArrayOutputStream
import kotlin.math.min

/**
 * Read-only dual-generation driver for ANT BMS (蚂蚁智能保护板).
 * Exact 1:1 Kotlin port of Swift `ANTBMSDriver.swift`.
 * Reference: `patman15/aiobmsble` (`ant_bms.py` & `ant_leg_bms.py`, Apache-2.0) & `syssi/esphome-ant-bms`.
 */
class ANTBMSDriver : BMSDriver {
    enum class SubProtocol { MODERN_7E_A1, LEGACY_AA_55 }

    companion object {
        val ADDITIONAL_CHANNELS: List<BMSBLEChannel> = listOf(
            BMSBLEChannel(service = "FFE2", write = "FFE3", notify = "FFE3"),
            BMSBLEChannel(service = "FFE4", write = "FFE5", notify = "FFE5"),
            BMSBLEChannel(service = "FFE0", write = "FFE2", notify = "FFE3"),
            BMSBLEChannel(service = "FFE0", write = "FFE3", notify = "FFE2"),
            BMSBLEChannel(service = "FFE0", write = "FFE4", notify = "FFE5"),
            BMSBLEChannel(service = "FFE0", write = "FFE5", notify = "FFE4"),
            BMSBLEChannel(service = "FFF0", write = "FFF3", notify = "FFF4"),
            BMSBLEChannel(service = "FFF0", write = "FFF4", notify = "FFF3"),
            BMSBLEChannel(service = "FFF0", write = "FFF3", notify = "FFF3"),
            BMSBLEChannel(service = "FFF0", write = "FFF4", notify = "FFF4"),
            BMSBLEChannel(service = "FFF0", write = "FFF2", notify = "FFF1"),
            BMSBLEChannel(service = "FFF0", write = "FFF1", notify = "FFF2"),
            BMSBLEChannel(service = "FFF0", write = "FFF1", notify = "FFF1"),
            BMSBLEChannel(service = "FFF3", write = "FFF4", notify = "FFF4"),
            BMSBLEChannel(service = "FFF3", write = "FFF3", notify = "FFF4"),
            BMSBLEChannel(service = "FFF3", write = "FFF4", notify = "FFF3")
        )

        val BLE_PROFILE = BMSBLEProfile(
            preferredServiceUUIDs = listOf("FFE0"),
            fallbackServiceUUIDs = emptyList(),
            preferredNotifyUUIDs = listOf("FFE1"),
            preferredWriteUUIDs = listOf("FFE1", "FFE2"),
            nameHintPrefixes = listOf("ANT-BLE", "ANT_BLE", "ANTBMS", "ANT-", "ANT_", "蚂蚁"),
            manufacturerIds = emptyList(),
            skipMtuRequest = true,
            allowAnyNotifyCharacteristicFallback = true,
            additionalChannels = ADDITIONAL_CHANNELS
        )

        fun looksLikeAntDeviceName(rawName: String): Boolean {
            val trimmed = rawName.trim()
            if (trimmed.isEmpty()) return false
            if (trimmed.contains("蚂蚁")) return true
            val upper = trimmed.uppercase()
            if (upper.startsWith("ANT-BLE") || upper.startsWith("ANT_BLE") || upper.startsWith("ANTBMS") ||
                upper.startsWith("ANT-") || upper.startsWith("ANT_")
            ) {
                return true
            }
            if (upper.startsWith("ANT") && upper.length >= 4) {
                val fourth = upper[3]
                if (fourth in '0'..'9') return true
            }
            return false
        }

        fun makeModernReadCommand(cmd: Int = 0x01, addr: Int = 0x0000, length: Int = 0xBE): ByteArray {
            val body = byteArrayOf(
                0x7E,
                0xA1.toByte(),
                (cmd and 0xFF).toByte(),
                (addr and 0xFF).toByte(),
                ((addr ushr 8) and 0xFF).toByte(),
                (length and 0xFF).toByte()
            )
            val crc = BMSChecksum.crc16Modbus(body, 1, body.size)
            return byteArrayOf(
                body[0], body[1], body[2], body[3], body[4], body[5],
                (crc and 0xFF).toByte(),
                ((crc ushr 8) and 0xFF).toByte(),
                0xAA.toByte(),
                0x55
            )
        }

        val MODERN_STATUS_COMMAND: ByteArray = makeModernReadCommand()
        val LEGACY_STATUS_COMMAND: ByteArray = byteArrayOf(0xDB.toByte(), 0xDB.toByte(), 0x00, 0x00, 0x00, 0x00)
    }

    override val kind: BMSKind = BMSKind.ANT
    override val bleProfile: BMSBLEProfile = BLE_PROFILE

    private var frameBuffer = ByteArray(0)
    private var preferredOrder: List<SubProtocol> = listOf(SubProtocol.MODERN_7E_A1, SubProtocol.LEGACY_AA_55)
    private var lockedSubProtocol: SubProtocol? = null
    private var probeIndex: Int = 0
    private var lastSwitchUptimeSec: Double = 0.0

    override fun reset() {
        frameBuffer = ByteArray(0)
        preferredOrder = listOf(SubProtocol.MODERN_7E_A1, SubProtocol.LEGACY_AA_55)
        lockedSubProtocol = null
        probeIndex = 0
        lastSwitchUptimeSec = 0.0
    }

    override fun onConnected(deviceName: String, activeServiceUUID: String?) {
        val upper = deviceName.trim().uppercase()
        preferredOrder = if (
            upper.startsWith("ANT-BLE0") || upper.startsWith("ANT-BLE1") || upper.startsWith("ANT-BLE22") ||
            upper.startsWith("ANT_BLE0") || upper.startsWith("ANT_BLE1") || upper.startsWith("ANT_BLE22")
        ) {
            listOf(SubProtocol.LEGACY_AA_55, SubProtocol.MODERN_7E_A1)
        } else {
            listOf(SubProtocol.MODERN_7E_A1, SubProtocol.LEGACY_AA_55)
        }
        lockedSubProtocol = null
        probeIndex = 0
        lastSwitchUptimeSec = 0.0
    }

    override fun matchConfidence(device: BLEDiscoveredDevice): Int {
        var score = 0
        val hasAntService = device.advertisedServiceUUIDs.any { uuid ->
            BLE_PROFILE.allCandidateServiceUUIDs.any { BMSChecksum.uuidMatches(uuid, it) }
        }
        if (looksLikeAntDeviceName(device.name)) {
            score += 90
        }
        if (hasAntService && score > 0) score += 15
        return score
    }

    override fun initialHandshakeFrames(): List<ByteArray> = listOf(commandFor(preferredOrder[0]))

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
        if (uptimeSec - ref < 1.6) return emptyList()
        lastSwitchUptimeSec = uptimeSec
        probeIndex = (probeIndex + 1) % preferredOrder.size
        return listOf(commandFor(preferredOrder[probeIndex]))
    }

    private fun commandFor(sub: SubProtocol): ByteArray = when (sub) {
        SubProtocol.MODERN_7E_A1 -> MODERN_STATUS_COMMAND.copyOf()
        SubProtocol.LEGACY_AA_55 -> LEGACY_STATUS_COMMAND.copyOf()
    }

    override fun ingestNotification(
        chunk: ByteArray,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): Pair<BMSTelemetry, BMSDecodeResult> {
        if (chunk.isEmpty()) return telemetry to BMSDecodeResult()

        // Payload can contain either header at a BLE notification boundary. Frame length and checksum determine alignment.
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
            // 1. Modern ANT (`7E A1`)
            if (frameBuffer.size >= 2 &&
                (frameBuffer[0].toInt() and 0xFF) == 0x7E &&
                (frameBuffer[1].toInt() and 0xFF) == 0xA1
            ) {
                if (frameBuffer.size < 10) break
                val expLen = (frameBuffer[5].toInt() and 0xFF) + 10
                if (expLen !in 10..400) {
                    frameBuffer = frameBuffer.copyOfRange(2, frameBuffer.size)
                    droppedBytes += 2
                    continue
                }
                if (frameBuffer.size < expLen) break
                val frame = frameBuffer.copyOfRange(0, expLen)
                if ((frame[expLen - 2].toInt() and 0xFF) != 0xAA || (frame[expLen - 1].toInt() and 0xFF) != 0x55) {
                    frameBuffer = frameBuffer.copyOfRange(2, frameBuffer.size)
                    droppedBytes += 2
                    continue
                }
                val expectedCrc = BMSChecksum.crc16Modbus(frame, 1, expLen - 4)
                val actualCrc = BMSChecksum.readUInt16LE(frame, expLen - 4)
                if (expectedCrc != actualCrc) {
                    frameBuffer = frameBuffer.copyOfRange(2, frameBuffer.size)
                    droppedBytes += 2
                    continue
                }
                frameBuffer = frameBuffer.copyOfRange(expLen, frameBuffer.size)
                if ((frame[2].toInt() and 0xFF) == 0x11 && frame[3].toInt() == 0 && frame[4].toInt() == 0) {
                    val parsed = parseModernStatusFrame(frame, curTelemetry, nowWallMs, uptimeSec)
                    if (parsed != null) {
                        curTelemetry = parsed
                        validFrames += 1
                        telemetryUpdated = true
                        detectedKind = BMSKind.ANT
                        protocolLabel = curTelemetry.detectedProtocolLabel
                    }
                }
                continue
            }

            // 2. Legacy ANT (`AA 55 AA FF`, fixed 140 bytes)
            if (frameBuffer.size >= 4 &&
                (frameBuffer[0].toInt() and 0xFF) == 0xAA && (frameBuffer[1].toInt() and 0xFF) == 0x55 &&
                (frameBuffer[2].toInt() and 0xFF) == 0xAA && (frameBuffer[3].toInt() and 0xFF) == 0xFF
            ) {
                if (frameBuffer.size < 140) break
                val frame = frameBuffer.copyOfRange(0, 140)
                val expectedCrc = BMSChecksum.sum16(frame, 4, 138)
                val actualCrc = BMSChecksum.readUInt16BE(frame, 138)
                if (expectedCrc != actualCrc) {
                    frameBuffer = frameBuffer.copyOfRange(4, frameBuffer.size)
                    droppedBytes += 4
                    continue
                }
                frameBuffer = frameBuffer.copyOfRange(140, frameBuffer.size)
                val parsed = parseLegacyStatusFrame(frame, curTelemetry, nowWallMs, uptimeSec)
                if (parsed != null) {
                    curTelemetry = parsed
                    validFrames += 1
                    telemetryUpdated = true
                    detectedKind = BMSKind.ANT
                    protocolLabel = curTelemetry.detectedProtocolLabel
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
            val drop = frameBuffer.size - 140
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
            if (i + 1 < buf.size && (buf[i].toInt() and 0xFF) == 0x7E && (buf[i + 1].toInt() and 0xFF) == 0xA1) {
                return i
            }
            if (i + 3 < buf.size &&
                (buf[i].toInt() and 0xFF) == 0xAA && (buf[i + 1].toInt() and 0xFF) == 0x55 &&
                (buf[i + 2].toInt() and 0xFF) == 0xAA && (buf[i + 3].toInt() and 0xFF) == 0xFF
            ) {
                return i
            }
        }
        return null
    }

    private fun parseModernStatusFrame(
        frame: ByteArray,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): BMSTelemetry? {
        if (frame.size < 48) return null
        val tempCount = frame[8].toInt() and 0xFF
        val cellCount = frame[9].toInt() and 0xFF
        if (tempCount > 16 || cellCount !in 1..64) return null
        val dynStart = (tempCount + cellCount) * 2
        if (dynStart + 58 > frame.size - 4) return null

        val cells = ArrayList<Double>(cellCount)
        for (i in 0 until cellCount) {
            val pos = 34 + i * 2
            if (pos + 2 > frame.size - 4) break
            val mv = BMSChecksum.readUInt16LE(frame, pos) and 0x1FFF
            if (mv in 500..6000) cells.add(mv / 1000.0)
        }

        val temps = ArrayList<Double>()
        var mosTemp: Double? = null
        val tempBase = 34 + cellCount * 2
        for (i in 0 until (tempCount + 2)) {
            val pos = tempBase + i * 2
            if (pos + 2 > frame.size - 4) break
            val c = BMSChecksum.readInt16LE(frame, pos).toDouble()
            if (c != -40.0 && c in -45.0..130.0) {
                if (i == tempCount) mosTemp = c else if (i < tempCount) temps.add(c)
            }
        }

        val voltage = BMSChecksum.readUInt16LE(frame, dynStart + 38) / 100.0
        // Modern ANT (`7E A1`) raw Int16 LE current is discharge-positive, charge/regen-negative
        // (same hardware convention as Legacy ANT 140B; negate into BMSTelemetry charge-positive convention).
        val rawCurrent = BMSChecksum.readInt16LE(frame, dynStart + 40) / 10.0
        val current = if (rawCurrent == 0.0) 0.0 else -rawCurrent
        val soc = BMSChecksum.readUInt16LE(frame, dynStart + 42)
        if (voltage <= 0.0 || voltage > 650.0 || soc > 100) return null
        lockedSubProtocol = SubProtocol.MODERN_7E_A1
        val disMosState = frame[dynStart + 46].toInt() and 0xFF
        val chgMosState = frame[dynStart + 47].toInt() and 0xFF
        val balState = frame[dynStart + 48].toInt() and 0xFF
        val designAh = BMSChecksum.readUInt32LE(frame, dynStart + 50) / 1_000_000.0
        val remainingAh = BMSChecksum.readUInt32LE(frame, dynStart + 54) / 1_000_000.0
        val deltaMv = if (dynStart + 84 <= frame.size - 4) BMSChecksum.readUInt16LE(frame, dynStart + 82) else null

        val chgPart = if (chgMosState in listOf(0x00, 0x01, 0x04, 0x0D)) 0 else (chgMosState shl 8)
        val disPart = if (disMosState <= 0x01 || disMosState == 0x0B) 0 else disMosState
        val problemCode = chgPart or disPart

        return telemetry.copy(
            socPercent = soc,
            packVoltageVolts = voltage,
            currentAmps = current,
            remainingCapacityAh = remainingAh,
            designCapacityAh = designAh,
            cellCount = if (cellCount > 0) cellCount else cells.size.takeIf { it > 0 },
            cellVoltagesVolts = cells,
            deltaCellMillivolts = deltaMv,
            temperaturesC = temps,
            mosfetTempC = mosTemp,
            chargeMosfetOn = chgMosState == 0x01,
            dischargeMosfetOn = disMosState == 0x01,
            balancingActive = (balState and 0x04) != 0,
            faultCode = problemCode.toLong(),
            faultSummary = formatFaultSummary(problemCode),
            detectedKind = BMSKind.ANT,
            detectedProtocolLabel = "蚂蚁 BMS (新协议 7E A1)",
            lastUpdatedMs = nowWallMs,
            lastUpdatedUptimeSec = uptimeSec
        ).withRefreshedDerivedMetrics()
    }

    private fun parseLegacyStatusFrame(
        frame: ByteArray,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): BMSTelemetry? {
        if (frame.size != 140) return null
        val voltage = BMSChecksum.readUInt16BE(frame, 4) / 10.0
        val cellCount = frame[123].toInt() and 0xFF
        val soc = frame[74].toInt() and 0xFF
        if (cellCount !in 1..32 || voltage <= 0.0 || voltage > 650.0 || soc > 100) return null
        lockedSubProtocol = SubProtocol.LEGACY_AA_55
        val cells = ArrayList<Double>(cellCount)
        for (i in 0 until cellCount) {
            val pos = 6 + i * 2
            if (pos + 2 > 70) break
            val mv = BMSChecksum.readUInt16BE(frame, pos)
            if (mv in 500..6000) cells.add(mv / 1000.0)
        }

        val rawCurrent = BMSChecksum.readInt32BE(frame, 70) / 10.0
        val current = if (rawCurrent == 0.0) 0.0 else -rawCurrent
        val designAh = BMSChecksum.readUInt32BE(frame, 75) / 1_000_000.0
        val remainingAh = BMSChecksum.readUInt32BE(frame, 79) / 1_000_000.0

        val temps = ArrayList<Double>()
        for (i in 0 until 6) {
            val c = BMSChecksum.readInt16BE(frame, 91 + i * 2).toDouble()
            if (c in -45.0..130.0) temps.add(c)
        }

        val chgState = frame[103].toInt() and 0xFF
        val disState = frame[104].toInt() and 0xFF
        val balState = frame[105].toInt() and 0xFF
        val chgErr = if (chgState == 0x01 || chgState == 0x04) 0 else ((chgState and 0x0F) shl 8)
        val disErr = if (disState == 0x01 || disState == 0x04 || disState == 0x0B) 0 else (disState and 0x0F)
        val problemCode = chgErr or disErr

        return telemetry.copy(
            socPercent = soc,
            packVoltageVolts = voltage,
            currentAmps = current,
            remainingCapacityAh = remainingAh,
            designCapacityAh = if (designAh > 0.0) designAh else telemetry.designCapacityAh,
            cellCount = if (cellCount > 0) cellCount else cells.size.takeIf { it > 0 },
            cellVoltagesVolts = cells,
            temperaturesC = temps,
            chargeMosfetOn = chgState == 0x01,
            dischargeMosfetOn = disState == 0x01,
            balancingActive = (balState and 0x04) != 0,
            faultCode = problemCode.toLong(),
            faultSummary = formatFaultSummary(problemCode),
            detectedKind = BMSKind.ANT,
            detectedProtocolLabel = "蚂蚁 BMS (旧协议 140B)",
            lastUpdatedMs = nowWallMs,
            lastUpdatedUptimeSec = uptimeSec
        ).withRefreshedDerivedMetrics()
    }

    private fun formatFaultSummary(code: Int): String? {
        if (code == 0) return null
        val tags = ArrayList<String>()
        val dis = code and 0xFF
        val chg = (code ushr 8) and 0xFF
        when (dis) {
            0x02 -> tags.add("单体欠压")
            0x03, 0x04 -> tags.add("放电过流")
            0x05, 0x10 -> tags.add("总压欠压")
            0x06, 0x0A -> tags.add("放电过温")
            0x07 -> tags.add("MOS 过温")
            0x0C -> tags.add("短路保护")
            0x0F -> tags.add("放电 MOS 锁定")
            0x11 -> tags.add("放电低温")
            0x12 -> tags.add("压差过大")
            0 -> Unit
            else -> tags.add("放电保护 0x${dis.toString(16).uppercase().padStart(2, '0')}")
        }
        when (chg) {
            0x02, 0x0F -> tags.add("单体过压")
            0x03 -> tags.add("充电过流")
            0x05 -> tags.add("总压过压")
            0x06 -> tags.add("充电过温")
            0x0E -> tags.add("充电 MOS 锁定")
            0x10 -> tags.add("充电低温")
            0 -> Unit
            else -> tags.add("充电保护 0x${chg.toString(16).uppercase().padStart(2, '0')}")
        }
        return if (tags.isEmpty()) null else tags.joinToString(" / ")
    }
}
