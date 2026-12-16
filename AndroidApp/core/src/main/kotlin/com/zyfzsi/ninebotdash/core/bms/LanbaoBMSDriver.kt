// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.bms

import com.zyfzsi.ninebotdash.core.ble.BLEDiscoveredDevice
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Strictly read-only BLE driver for Lanbao (蓝宝 / BLUEBABE) FA50 dual-table metering modules.
 * Exact 1:1 Kotlin port of Swift `LanbaoBMSDriver.swift`.
 * Protocol layout references MIT `maibms` (`LanBaoProtocol`) and `xmz28/CarWithin` read-only specs.
 *
 * Protocol notes:
 * - Service `FFE0`, Notify `FFE1`, Write `FFE2` (fallback `FFE1` for merged UART bridges).
 * - 19-byte strictly read-only poll requests:
 *   `[FA, 50, 28, A0, 15, 00, 09, M0..M5 (6B match code), cmd (0x01|0x02), 0x00, len (111|134), crcHi, crcLo, E5]`
 * - CRC-16 uses reflected polynomial `0xC328`, init `0xFFFF`, appended Big-Endian before tail `0xE5`.
 * - `cmd = 0x01` (len `111`) returns a 130-byte main realtime frame.
 * - `cmd = 0x02` (len `134`) returns a 153-byte auxiliary info/capacity frame.
 * - Never emits settings, calibration, password-change, or MOS/relay control commands.
 */
class LanbaoBMSDriver(matchCode: String = "") : BMSDriver {
    companion object {
        val BLE_PROFILE = BMSBLEProfile(
            preferredServiceUUIDs = listOf("FFE0"),
            fallbackServiceUUIDs = emptyList(),
            preferredNotifyUUIDs = listOf("FFE1"),
            preferredWriteUUIDs = listOf("FFE2", "FFE1"),
            nameHintPrefixes = listOf("BLUEBABE", "BLUE", "LB", "蓝宝"),
            manufacturerIds = emptyList(),
            skipMtuRequest = true,
            allowAnyNotifyCharacteristicFallback = true
        )

        const val CRC_POLYNOMIAL: Int = 0xC328
        val DEFAULT_MATCH_CODE_BYTES: ByteArray = byteArrayOf(6, 6, 6, 6, 6, 6)
        val REQUEST_HEADER_PREFIX: ByteArray = byteArrayOf(
            0xFA.toByte(), 0x50, 0x28, 0xA0.toByte(), 0x15, 0x00, 0x09
        )
        const val MAIN_COMMAND_CODE: Int = 0x01
        const val AUX_COMMAND_CODE: Int = 0x02
        const val MAIN_DATA_LENGTH: Int = 111
        const val AUX_DATA_LENGTH: Int = 134
        const val MAIN_FRAME_LENGTH: Int = 130
        const val AUX_FRAME_LENGTH: Int = 153
        const val FRAME_HEADER_LENGTH: Int = 16
        const val FRAME_TAIL: Int = 0xE5

        /**
         * Parses user-supplied match code into 6 wire bytes.
         * Accepts 6 ASCII decimal digits (e.g. `"666666"`, `"123456"`) or 12 hex characters
         * (optionally separated by spaces/`:`/`-`). Falls back safely to `[6, 6, 6, 6, 6, 6]`.
         */
        fun parseMatchCode(raw: String?): ByteArray {
            val trimmed = raw?.trim().orEmpty()
            if (trimmed.isEmpty()) return DEFAULT_MATCH_CODE_BYTES.copyOf()
            if (trimmed.length == 6 && trimmed.all { it in '0'..'9' }) {
                return ByteArray(6) { idx -> (trimmed[idx].code - '0'.code).toByte() }
            }
            val compact = trimmed.replace(" ", "").replace(":", "").replace("-", "")
            val hex = parseHexBytes(compact)
            if (hex != null && hex.size == 6) return hex
            return DEFAULT_MATCH_CODE_BYTES.copyOf()
        }

        /** Returns `true` when [raw] is blank (factory default) or a valid 6-digit / 6-byte-hex match code. */
        fun isValidMatchCodeInput(raw: String): Boolean {
            val trimmed = raw.trim()
            if (trimmed.isEmpty()) return true
            if (trimmed.length == 6 && trimmed.all { it in '0'..'9' }) return true
            val compact = trimmed.replace(" ", "").replace(":", "").replace("-", "")
            return parseHexBytes(compact)?.size == 6
        }

        /** Strictly read-only 19-byte FA50 request builder (`0x01` main table or `0x02` auxiliary table only). */
        fun makeReadCommand(
            command: Int,
            matchCodeBytes: ByteArray = DEFAULT_MATCH_CODE_BYTES
        ): ByteArray {
            val safeCmd = if (command == AUX_COMMAND_CODE) AUX_COMMAND_CODE else MAIN_COMMAND_CODE
            val expectedLen = if (safeCmd == AUX_COMMAND_CODE) AUX_DATA_LENGTH else MAIN_DATA_LENGTH
            val safeMatch = if (matchCodeBytes.size == 6) matchCodeBytes else DEFAULT_MATCH_CODE_BYTES

            val frame = ByteArray(19)
            REQUEST_HEADER_PREFIX.copyInto(frame, destinationOffset = 0)
            safeMatch.copyInto(frame, destinationOffset = 7)
            frame[13] = safeCmd.toByte()
            frame[14] = 0x00
            frame[15] = expectedLen.toByte()

            val crc = BMSChecksum.crc16Reflected(frame, CRC_POLYNOMIAL, fromIndex = 0, toIndex = 16)
            frame[16] = ((crc ushr 8) and 0xFF).toByte()
            frame[17] = (crc and 0xFF).toByte()
            frame[18] = FRAME_TAIL.toByte()
            return frame
        }

        val DEFAULT_MAIN_COMMAND: ByteArray = makeReadCommand(MAIN_COMMAND_CODE)
        val DEFAULT_AUX_COMMAND: ByteArray = makeReadCommand(AUX_COMMAND_CODE)

        /** Boundary read-only whitelist check verifying [data] is a legal 19-byte FA50 read-only query. */
        fun isPermittedReadOnlyCommand(data: ByteArray): Boolean {
            if (data.size != 19) return false
            for (i in 0 until 7) {
                if (data[i] != REQUEST_HEADER_PREFIX[i]) return false
            }
            if ((data[14].toInt() and 0xFF) != 0x00) return false
            val cmd = data[13].toInt() and 0xFF
            val len = data[15].toInt() and 0xFF
            val validCmdLen = (cmd == MAIN_COMMAND_CODE && len == MAIN_DATA_LENGTH) ||
                (cmd == AUX_COMMAND_CODE && len == AUX_DATA_LENGTH)
            if (!validCmdLen) return false
            if ((data[18].toInt() and 0xFF) != FRAME_TAIL) return false
            val expectedCrc = BMSChecksum.crc16Reflected(data, CRC_POLYNOMIAL, fromIndex = 0, toIndex = 16)
            val actualCrc = BMSChecksum.readUInt16BE(data, 16)
            return expectedCrc == actualCrc
        }

        fun relayBrandName(code: Int): String? = when (code) {
            1 -> "ANT"
            2 -> "彦阳"
            3 -> "极空"
            4 -> "JBD"
            else -> null
        }

        fun looksLikeLanbaoDeviceName(rawName: String): Boolean {
            val trimmed = rawName.trim()
            if (trimmed.isEmpty()) return false
            if (trimmed.contains("蓝宝")) return true
            val upper = trimmed.uppercase()
            if (upper.startsWith("BLUEBABE")) return true
            if (upper.startsWith("BLUE") && !upper.startsWith("BLUETOOTH")) return true
            if (upper.startsWith("LB-") || upper.startsWith("LB_")) return true
            if (upper.startsWith("LB") && upper.length >= 4) {
                val suffix = upper.substring(2)
                if (suffix.all { it in '0'..'9' || it in 'A'..'F' }) return true
            }
            return false
        }

        private fun cleanAscii(b: ByteArray, start: Int, count: Int): String {
            if (start < 0 || start >= b.size || count <= 0) return ""
            val end = min(b.size, start + count)
            val sb = StringBuilder(end - start)
            for (idx in start until end) {
                val v = b[idx].toInt() and 0xFF
                if (v == 0) break
                if (v in 0x20..0x7E) sb.append(v.toChar())
            }
            return sb.toString().trim()
        }

        private fun parseHexBytes(s: String): ByteArray? {
            if (s.isEmpty() || s.length % 2 != 0 || s.length > 64) return null
            val out = ByteArray(s.length / 2)
            fun nibble(c: Char): Int = when (c) {
                in '0'..'9' -> c.code - '0'.code
                in 'A'..'F' -> c.code - 'A'.code + 10
                in 'a'..'f' -> c.code - 'a'.code + 10
                else -> -1
            }
            var idx = 0
            while (idx < s.length) {
                val hi = nibble(s[idx])
                val lo = nibble(s[idx + 1])
                if (hi < 0 || lo < 0) return null
                out[idx / 2] = ((hi shl 4) or lo).toByte()
                idx += 2
            }
            return out
        }
    }

    override val kind: BMSKind = BMSKind.LANBAO
    override val bleProfile: BMSBLEProfile = BLE_PROFILE

    val matchCodeBytes: ByteArray = parseMatchCode(matchCode)
    private val mainCommand: ByteArray = makeReadCommand(MAIN_COMMAND_CODE, matchCodeBytes)
    private val auxCommand: ByteArray = makeReadCommand(AUX_COMMAND_CODE, matchCodeBytes)

    private val frameBuffer = ArrayList<Byte>(256)
    private var pendingCommand: Int? = null
    private var pendingSentUptimeSec: Double? = null
    private var cycleCounter: Int = 0
    private var lastMainPollUptimeSec: Double? = null
    private var lastAuxReceivedUptimeSec: Double? = null
    private var needsAuxFollowUp: Boolean = false
    private var hasReceivedMainFrame: Boolean = false

    private var cachedSerialNumber: String? = null
    private var cachedHardwareVersion: String? = null
    private var cachedSoftwareVersion: String? = null
    private var cachedRelayBrand: String? = null
    private var cachedRelayName: String? = null

    override fun reset() {
        frameBuffer.clear()
        pendingCommand = null
        pendingSentUptimeSec = null
        cycleCounter = 0
        lastMainPollUptimeSec = null
        lastAuxReceivedUptimeSec = null
        needsAuxFollowUp = false
        hasReceivedMainFrame = false
        cachedSerialNumber = null
        cachedHardwareVersion = null
        cachedSoftwareVersion = null
        cachedRelayBrand = null
        cachedRelayName = null
    }

    override fun matchConfidence(device: BLEDiscoveredDevice): Int {
        var score = 0
        val rawName = device.name.trim()
        val upper = rawName.uppercase()
        val hasFFE0 = device.advertisedServiceUUIDs.any { BMSChecksum.uuidMatches(it, "FFE0") }

        if (upper.startsWith("BLUEBABE") || rawName.contains("蓝宝")) {
            score += 95
        } else if (!device.advertisesNUS && upper.startsWith("BLUE") && !upper.startsWith("BLUETOOTH")) {
            score += if (hasFFE0) 85 else 65
        } else if (!device.advertisesNUS && (upper.startsWith("LB-") || upper.startsWith("LB_") || matchesCompactPrefix(upper))) {
            score += if (hasFFE0) 85 else 65
        } else if (!device.advertisesNUS && upper.startsWith("LB")) {
            score += if (hasFFE0) 75 else if (upper.length <= 16) 40 else 0
        }

        if (hasFFE0 && score >= 90) {
            score += 5
        }
        return score
    }

    override fun initialHandshakeFrames(): List<ByteArray> {
        frameBuffer.clear()
        cycleCounter = 0
        lastMainPollUptimeSec = null
        needsAuxFollowUp = true
        pendingCommand = MAIN_COMMAND_CODE
        pendingSentUptimeSec = null
        if (!isPermittedReadOnlyCommand(mainCommand)) return emptyList()
        return listOf(mainCommand.copyOf())
    }

    override fun nextPollFrames(
        uptimeSec: Double,
        connectedAtUptimeSec: Double,
        lastValidFrameUptimeSec: Double?,
        lastPollUptimeSec: Double?,
        pollIntervalSec: Double
    ): List<ByteArray> {
        val lastSent = pendingSentUptimeSec ?: lastPollUptimeSec ?: connectedAtUptimeSec

        val active = pendingCommand
        if (active != null) {
            if (uptimeSec - lastSent < 1.5) return emptyList()
            if (!hasReceivedMainFrame && lastValidFrameUptimeSec == null) {
                pendingCommand = MAIN_COMMAND_CODE
                pendingSentUptimeSec = uptimeSec
                if (!isPermittedReadOnlyCommand(mainCommand)) return emptyList()
                return listOf(mainCommand.copyOf())
            }
            pendingCommand = null
            pendingSentUptimeSec = null
            if (active == AUX_COMMAND_CODE) {
                needsAuxFollowUp = false
            }
        }

        if (needsAuxFollowUp && hasReceivedMainFrame) {
            if (uptimeSec - lastSent < 0.25) return emptyList()
            needsAuxFollowUp = false
            pendingCommand = AUX_COMMAND_CODE
            pendingSentUptimeSec = uptimeSec
            if (!isPermittedReadOnlyCommand(auxCommand)) return emptyList()
            return listOf(auxCommand.copyOf())
        }

        val cycleRef = lastMainPollUptimeSec ?: lastPollUptimeSec ?: connectedAtUptimeSec
        if (uptimeSec - cycleRef < pollIntervalSec) return emptyList()

        cycleCounter += 1
        lastMainPollUptimeSec = uptimeSec
        val auxRefreshInterval = max(15.0, pollIntervalSec * 4.0)
        val lastAux = lastAuxReceivedUptimeSec
        if (lastAux != null) {
            if ((uptimeSec - lastAux) >= auxRefreshInterval || (cycleCounter % 5 == 0)) {
                needsAuxFollowUp = true
            }
        } else if (cycleCounter <= 2 || (cycleCounter % 5 == 0)) {
            needsAuxFollowUp = true
        }

        pendingCommand = MAIN_COMMAND_CODE
        pendingSentUptimeSec = uptimeSec
        if (!isPermittedReadOnlyCommand(mainCommand)) return emptyList()
        return listOf(mainCommand.copyOf())
    }

    override fun ingestNotification(
        chunk: ByteArray,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): Pair<BMSTelemetry, BMSDecodeResult> {
        if (chunk.isEmpty()) return telemetry to BMSDecodeResult()
        for (b in chunk) frameBuffer.add(b)

        var current = telemetry
        var validFrames = 0
        var droppedBytes = 0
        var telemetryUpdated = false
        var detectedKind: BMSKind? = null
        var protocolLabel: String? = null

        while (frameBuffer.isNotEmpty()) {
            if ((frameBuffer[0].toInt() and 0xFF) != 0xFA) {
                val nextStart = findNextHeaderByte(1)
                if (nextStart >= 0) {
                    dropHead(nextStart)
                    droppedBytes += nextStart
                    continue
                } else {
                    droppedBytes += frameBuffer.size
                    frameBuffer.clear()
                    break
                }
            }

            if (frameBuffer.size < 5) break
            if ((frameBuffer[1].toInt() and 0xFF) != 0x50 || (frameBuffer[4].toInt() and 0xFF) != 0x15) {
                dropHead(1)
                droppedBytes += 1
                continue
            }

            if (frameBuffer.size < MAIN_FRAME_LENGTH) break

            val matchedSize = matchValidFrameSize(0)
            if (matchedSize != null) {
                val frame = ByteArray(matchedSize) { idx -> frameBuffer[idx] }
                dropHead(matchedSize)
                val payload = frame.copyOfRange(FRAME_HEADER_LENGTH, matchedSize - 3)
                val decoded = if (matchedSize == AUX_FRAME_LENGTH) {
                    decodeAuxFrame(payload, current, nowWallMs, uptimeSec)
                } else {
                    decodeMainFrame(payload, current, nowWallMs, uptimeSec)
                }
                if (decoded != null) {
                    current = decoded.first
                    validFrames += 1
                    if (decoded.second) telemetryUpdated = true
                    detectedKind = BMSKind.LANBAO
                    protocolLabel = current.detectedProtocolLabel
                }
                continue
            }

            val embeddedIdx = findEmbeddedValidFrameStart()
            if (embeddedIdx > 0) {
                dropHead(embeddedIdx)
                droppedBytes += embeddedIdx
                continue
            }

            if (frameBuffer.size >= AUX_FRAME_LENGTH) {
                dropHead(1)
                droppedBytes += 1
                continue
            }

            // 130 <= size < 153: may still be waiting for the tail chunks of a 153-byte auxiliary frame.
            break
        }

        if (frameBuffer.size > 1024) {
            val drop = frameBuffer.size - 256
            dropHead(drop)
            droppedBytes += drop
        }

        return current to BMSDecodeResult(
            validFrames = validFrames,
            droppedBytes = droppedBytes,
            telemetryUpdated = telemetryUpdated,
            detectedKind = detectedKind,
            protocolLabel = protocolLabel
        )
    }

    // MARK: - Frame Validation & Decoders

    private fun matchValidFrameSize(offset: Int): Int? {
        val available = frameBuffer.size - offset
        if (available < MAIN_FRAME_LENGTH) return null
        if ((frameBuffer[offset].toInt() and 0xFF) != 0xFA ||
            (frameBuffer[offset + 1].toInt() and 0xFF) != 0x50 ||
            (frameBuffer[offset + 4].toInt() and 0xFF) != 0x15
        ) {
            return null
        }
        val sizes = intArrayOf(MAIN_FRAME_LENGTH, AUX_FRAME_LENGTH)
        for (size in sizes) {
            if (available < size) continue
            if ((frameBuffer[offset + size - 1].toInt() and 0xFF) != FRAME_TAIL) continue
            val candidate = ByteArray(size) { idx -> frameBuffer[offset + idx] }
            val expectedCrc = BMSChecksum.crc16Reflected(candidate, CRC_POLYNOMIAL, fromIndex = 0, toIndex = size - 3)
            val actualCrc = BMSChecksum.readUInt16BE(candidate, size - 3)
            if (expectedCrc == actualCrc) return size
        }
        return null
    }

    private fun findEmbeddedValidFrameStart(): Int {
        if (frameBuffer.size <= MAIN_FRAME_LENGTH) return -1
        val maxStart = frameBuffer.size - MAIN_FRAME_LENGTH
        for (idx in 1..maxStart) {
            if ((frameBuffer[idx].toInt() and 0xFF) == 0xFA && matchValidFrameSize(idx) != null) {
                return idx
            }
        }
        return -1
    }

    private fun decodeMainFrame(
        d: ByteArray,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): Pair<BMSTelemetry, Boolean>? {
        if (d.size < MAIN_DATA_LENGTH) return null

        val voltageVolts = BMSChecksum.readUInt16BE(d, 0) / 100.0
        val rawSocDeci = BMSChecksum.readUInt16BE(d, 6)
        val socPercent = rawSocDeci / 10
        if (voltageVolts <= 0.0 || voltageVolts > 650.0 || rawSocDeci > 1009 || socPercent > 100) {
            return null
        }

        val rawCurrentCentiA = BMSChecksum.readInt32BE(d, 2)
        val currentAmps = if (rawCurrentCentiA == 0) 0.0 else rawCurrentCentiA / 100.0
        val tempC = d[14].toInt().toDouble() // signed Byte -> -128..127 °C
        val remainingAh = BMSChecksum.readUInt32BE(d, 15) / 100_000.0
        val relayBrand = relayBrandName(d[50].toInt() and 0xFF)
        val relayName = cleanAscii(d, 57, 25)
        val maxCellV = BMSChecksum.readUInt16BE(d, 82) / 1000.0
        val minCellV = BMSChecksum.readUInt16BE(d, 84) / 1000.0
        val deltaMv = BMSChecksum.readUInt16BE(d, 86)

        val validCells = maxCellV in 0.5..5.5 && minCellV in 0.5..5.5 && maxCellV >= minCellV
        val resolvedMinCell = if (validCells) minCellV else null
        val resolvedMaxCell = if (validCells) maxCellV else null
        val resolvedDelta = when {
            validCells && deltaMv in 0..5000 -> deltaMv
            validCells -> max(0, ((maxCellV - minCellV) * 1000.0).roundToInt())
            deltaMv in 1..5000 -> deltaMv
            else -> null
        }

        cachedRelayBrand = relayBrand
        cachedRelayName = relayName.ifEmpty { null }

        val updated = stampProtocolMeta(
            telemetry.copy(
                packVoltageVolts = voltageVolts,
                currentAmps = currentAmps,
                socPercent = socPercent.coerceIn(0, 100),
                remainingCapacityAh = if (remainingAh in 0.0..2000.0) remainingAh else telemetry.remainingCapacityAh,
                temperaturesC = if (tempC in -40.0..120.0) listOf(tempC) else telemetry.temperaturesC,
                cellVoltagesVolts = emptyList(),
                minCellVolts = resolvedMinCell,
                maxCellVolts = resolvedMaxCell,
                deltaCellMillivolts = resolvedDelta
            ),
            nowWallMs = nowWallMs,
            uptimeSec = uptimeSec
        ).withRefreshedDerivedMetrics()

        hasReceivedMainFrame = true
        pendingCommand = null
        pendingSentUptimeSec = null
        return updated to true
    }

    private fun decodeAuxFrame(
        d: ByteArray,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): Pair<BMSTelemetry, Boolean>? {
        if (d.size < AUX_DATA_LENGTH) return null

        val serial = cleanAscii(d, 0, 16)
        val hwVer = cleanAscii(d, 16, 8)
        val swVer = cleanAscii(d, 24, 8)
        val cellCount = d[47].toInt() and 0xFF
        val designAh = BMSChecksum.readUInt32BE(d, 48) / 1000.0
        val cycles = BMSChecksum.readUInt16BE(d, 57)

        if (serial.isNotEmpty()) cachedSerialNumber = serial
        if (hwVer.isNotEmpty()) cachedHardwareVersion = hwVer
        if (swVer.isNotEmpty()) cachedSoftwareVersion = swVer

        val updated = stampProtocolMeta(
            telemetry.copy(
                cellCount = if (cellCount in 1..48) cellCount else telemetry.cellCount,
                designCapacityAh = if (designAh > 0.0 && designAh <= 2000.0) designAh else telemetry.designCapacityAh,
                cycleCount = if (cycles in 1..65_534) cycles else telemetry.cycleCount
            ),
            nowWallMs = nowWallMs,
            uptimeSec = uptimeSec
        )

        lastAuxReceivedUptimeSec = uptimeSec
        pendingCommand = null
        pendingSentUptimeSec = null
        return updated to updated.hasValidBatteryData
    }

    private fun stampProtocolMeta(
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): BMSTelemetry {
        val label = cachedRelayBrand?.let { "蓝宝 FA50（中继：$it）" } ?: "蓝宝 FA50"
        val model = cachedRelayName?.takeIf { it.isNotEmpty() }
            ?: cachedSerialNumber?.takeIf { it.isNotEmpty() }
            ?: telemetry.deviceModel
        val fw = when {
            cachedSoftwareVersion != null && cachedHardwareVersion != null ->
                "${cachedSoftwareVersion} / HW ${cachedHardwareVersion}"
            cachedSoftwareVersion != null -> cachedSoftwareVersion
            cachedHardwareVersion != null -> "HW ${cachedHardwareVersion}"
            else -> telemetry.firmwareVersion
        }
        return telemetry.copy(
            detectedKind = BMSKind.LANBAO,
            detectedProtocolLabel = label,
            deviceModel = model,
            firmwareVersion = fw,
            lastUpdatedMs = nowWallMs,
            lastUpdatedUptimeSec = uptimeSec
        )
    }

    private fun matchesCompactPrefix(upper: String): Boolean {
        if (!upper.startsWith("LB") || upper.length < 6) return false
        val suffix = upper.substring(2)
        return suffix.all { it in '0'..'9' || it in 'A'..'F' }
    }

    private fun findNextHeaderByte(from: Int): Int {
        for (i in from until frameBuffer.size) {
            if ((frameBuffer[i].toInt() and 0xFF) == 0xFA) return i
        }
        return -1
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
