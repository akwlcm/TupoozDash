// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.controller

import com.zyfzsi.ninebotdash.core.ble.BLEDiscoveredDevice
import java.io.ByteArrayOutputStream
import java.util.Locale
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Protocol constants & unified strictly read-only driver for APT / Anpei motor controllers:
 * - Legacy binary V6.0- (`FD 48 55`) and V6.0+ (`FD 48 60`)
 * - AUSI custom binary (`FD 48 56`)
 * - New A8 binary stream (`0xA8 | payload... | SUM_R[sum] | SUM_T[255-sum]`) with CSV text fallback
 * Exact 1:1 Kotlin port of Swift `APTControllerDriver.swift`.
 */
object APTBLEConstants {
    val PREFERRED_SERVICE_UUIDS = listOf(
        "0000FFE0-0000-1000-8000-00805F9B34FB",
        "0000FF00-0000-1000-8000-00805F9B34FB",
        "0000FFF0-0000-1000-8000-00805F9B34FB",
        "FE400001-B5A3-F393-E0A9-E50E24DCCA9E"
    )

    /** Explicitly excludes Ninebot's Nordic UART (`6E400001`). */
    val FALLBACK_SERVICE_UUIDS = listOf(
        "0000FF01-0000-1000-8000-00805F9B34FB",
        "0000FFE5-0000-1000-8000-00805F9B34FB"
    )

    val PREFERRED_NOTIFY_UUIDS = listOf(
        "0000FFE1-0000-1000-8000-00805F9B34FB",
        "0000FF01-0000-1000-8000-00805F9B34FB",
        "0000FFF1-0000-1000-8000-00805F9B34FB",
        "FE400003-B5A3-F393-E0A9-E50E24DCCA9E",
        "0000FFE2-0000-1000-8000-00805F9B34FB"
    )

    val PREFERRED_WRITE_UUIDS = listOf(
        "0000FFE2-0000-1000-8000-00805F9B34FB",
        "0000FFE1-0000-1000-8000-00805F9B34FB",
        "0000FF02-0000-1000-8000-00805F9B34FB",
        "0000FF01-0000-1000-8000-00805F9B34FB",
        "0000FFF2-0000-1000-8000-00805F9B34FB",
        "0000FFF1-0000-1000-8000-00805F9B34FB",
        "FE400002-B5A3-F393-E0A9-E50E24DCCA9E"
    )

    const val LEGACY_FRAME_LENGTH = 32
    const val LEGACY_WARMUP_FRAME_COUNT = 3
    const val LEGACY_REALTIME_HEAD = 0xDF

    val CMD_REALTIME_V5 = byteArrayOf(0xFD.toByte(), 0x48, 0x55)
    val CMD_REALTIME_V6 = byteArrayOf(0xFD.toByte(), 0x48, 0x60)
    val CMD_REALTIME_AUSI = byteArrayOf(0xFD.toByte(), 0x48, 0x56)

    const val A8_FRAME_MAGIC = 0xA8
    const val A8_POLL_INTERVAL_SEC = 0.08

    /** 256-entry substitution table `SUM_R` used by real APT A8 firmware (`26424326.js`). */
    val A8_SUM_R = intArrayOf(
        179, 165, 196, 51, 108, 98, 15, 10, 5, 127, 69, 2, 141, 217, 157, 12,
        127, 19, 253, 0, 162, 232, 5, 146, 46, 191, 79, 131, 48, 128, 245, 20,
        47, 167, 84, 192, 16, 151, 16, 42, 55, 48, 89, 85, 239, 163, 108, 19,
        12, 133, 92, 192, 207, 35, 18, 47, 9, 22, 146, 229, 131, 23, 129, 133,
        158, 20, 228, 140, 55, 131, 43, 62, 205, 246, 110, 225, 230, 239, 246, 40,
        174, 246, 255, 242, 226, 234, 188, 53, 236, 149, 156, 52, 80, 130, 204, 249,
        70, 19, 253, 255, 168, 206, 103, 47, 15, 248, 14, 13, 58, 101, 68, 52,
        175, 142, 111, 0, 164, 228, 12, 138, 31, 100, 244, 217, 93, 108, 222, 86,
        113, 205, 38, 129, 45, 33, 205, 227, 69, 95, 192, 67, 178, 172, 93, 29,
        85, 116, 51, 80, 221, 186, 9, 23, 234, 172, 34, 58, 114, 123, 192, 134,
        101, 105, 231, 122, 140, 36, 99, 67, 183, 82, 13, 235, 23, 109, 73, 205,
        233, 209, 211, 76, 84, 19, 188, 196, 149, 149, 175, 193, 89, 87, 121, 111,
        106, 16, 200, 82, 142, 126, 51, 55, 173, 250, 123, 107, 49, 79, 17, 42,
        178, 204, 216, 90, 211, 152, 43, 122, 103, 70, 34, 213, 217, 169, 17, 251,
        202, 234, 82, 113, 251, 215, 69, 168, 110, 126, 148, 44, 200, 251, 188, 30,
        250, 142, 201, 228, 32, 241, 96, 31, 169, 232, 3, 221, 185, 25, 145, 17
    )

    /** 256-entry substitution table `SUM_T` used by real APT A8 firmware (`26424326.js`). */
    val A8_SUM_T = intArrayOf(
        39, 203, 5, 153, 7, 109, 150, 188, 87, 140, 74, 173, 160, 158, 143, 175,
        104, 32, 188, 79, 86, 45, 81, 153, 151, 79, 128, 139, 127, 149, 237, 202,
        116, 230, 179, 148, 8, 148, 167, 246, 101, 52, 224, 63, 238, 174, 119, 180,
        35, 144, 139, 133, 197, 168, 136, 0, 59, 209, 169, 5, 53, 13, 188, 186,
        143, 212, 38, 127, 120, 172, 38, 37, 211, 250, 94, 90, 221, 24, 143, 104,
        17, 167, 164, 32, 73, 39, 242, 16, 37, 197, 190, 253, 176, 115, 255, 141,
        65, 62, 102, 67, 160, 220, 156, 176, 106, 133, 203, 232, 183, 5, 95, 52,
        249, 14, 14, 6, 40, 210, 21, 50, 28, 209, 197, 90, 58, 240, 63, 170,
        82, 204, 124, 198, 200, 77, 144, 1, 242, 126, 47, 208, 194, 156, 112, 126,
        165, 109, 209, 33, 170, 210, 123, 204, 231, 160, 200, 6, 25, 172, 3, 123,
        138, 37, 111, 242, 56, 39, 138, 127, 51, 140, 146, 250, 71, 6, 73, 175,
        219, 107, 246, 87, 25, 79, 172, 72, 79, 216, 206, 232, 149, 206, 211, 103,
        177, 242, 71, 174, 55, 145, 18, 146, 245, 88, 253, 78, 141, 106, 114, 48,
        100, 176, 131, 146, 187, 112, 47, 12, 28, 34, 224, 232, 248, 127, 55, 214,
        142, 218, 12, 225, 14, 179, 177, 162, 255, 138, 119, 180, 222, 241, 116, 104,
        8, 229, 131, 185, 218, 94, 139, 130, 22, 37, 5, 238, 136, 230, 184, 48
    )

    val A8_INIT_FRAME_STRING: String = APTA8Codec.buildFrame(listOf("02", "01", "22", "0A", "2A"))
    /** Strictly read-only binary A8 controller-info handshake (`02,01,22,0A,2A` -> `A8 02 01 22 0A 2A 95 8A`). */
    val A8_INIT_PACKET: ByteArray = APTA8Codec.buildBinaryFrame(byteArrayOf(0x02, 0x01, 0x22, 0x0A, 0x2A))
    /** Strictly read-only binary A8 realtime poll (`02,01,24,01,1B` -> `A8 02 01 24 01 1B 8C 95`, 80 ms). */
    val A8_REALTIME_PACKET: ByteArray = APTA8Codec.buildBinaryFrame(byteArrayOf(0x02, 0x01, 0x24, 0x01, 0x1B))

    val KNOWN_NAME_KEYWORDS = listOf("APT", "ANPEI", "安沛", "NEOPOLO")

    val EXCLUDED_NAME_KEYWORDS = listOf(
        "NINEBOT", "SEGWAY", "YUANQU", "FARDRIVER", "CONTROLDM",
        "LINGBO", "LBMC", "SUNIU", "速牛", "HW_", "HOBBYWING", "好盈",
        "ANT@", "ANT-", "ANT_", "JK-", "JK_", "JBD", "DALY", "HBB", "LEDDMX", "APPLE", "AIRPOD"
    )
}

object APTLegacyCodec {
    fun u16LE(b: ByteArray, offset: Int): Int =
        (b[offset].toInt() and 0xFF) or ((b[offset + 1].toInt() and 0xFF) shl 8)

    fun sm16LE(b: ByteArray, offset: Int): Int {
        val v = u16LE(b, offset)
        return if ((v and 0x8000) != 0) -(v and 0x7FFF) else v
    }

    fun isPlausibleRealtimeFrame(f: ByteArray): Boolean {
        if (f.size != APTBLEConstants.LEGACY_FRAME_LENGTH) return false
        if ((f[0].toInt() and 0xFF) != APTBLEConstants.LEGACY_REALTIME_HEAD) return false
        val volts = u16LE(f, 2) * 0.01
        val amps = sm16LE(f, 4) * 0.1
        val rpm = sm16LE(f, 6)
        val mosTemp = (f[8].toInt() and 0xFF) - 10
        val motorTemp = (f[12].toInt() and 0xFF) * 2
        val gearRaw = f[30].toInt() and 0xFF
        return volts in 10.0..220.0 &&
            abs(amps) <= 1000.0 &&
            abs(rpm) <= 15_000 &&
            mosTemp in -40..160 &&
            motorTemp in 0..240 &&
            gearRaw in 0..10
    }
}

class APTLegacyFrameAccumulator(private val maxBufferBytes: Int = 1024) {
    data class FeedResult(val frames: List<ByteArray>, val droppedBytes: Int)

    private var buffer = ByteArray(0)
    private var needsBoundaryConfirmation = false

    fun reset() {
        buffer = ByteArray(0)
        needsBoundaryConfirmation = false
    }

    fun feed(chunk: ByteArray): FeedResult {
        if (chunk.isEmpty()) return FeedResult(emptyList(), 0)
        val merged = ByteArray(buffer.size + chunk.size)
        System.arraycopy(buffer, 0, merged, 0, buffer.size)
        System.arraycopy(chunk, 0, merged, buffer.size, chunk.size)
        buffer = if (merged.size > maxBufferBytes) {
            needsBoundaryConfirmation = true
            merged.copyOfRange(merged.size - maxBufferBytes, merged.size)
        } else {
            merged
        }

        val frames = ArrayList<ByteArray>()
        var dropped = 0
        var i = 0
        val len = APTBLEConstants.LEGACY_FRAME_LENGTH

        while (buffer.size - i >= len) {
            if ((buffer[i].toInt() and 0xFF) == APTBLEConstants.LEGACY_REALTIME_HEAD) {
                val cand = buffer.copyOfRange(i, i + len)
                if (APTLegacyCodec.isPlausibleRealtimeFrame(cand)) {
                    if (needsBoundaryConfirmation) {
                        if (buffer.size - i < len * 2) break
                        val nextCand = buffer.copyOfRange(i + len, i + len * 2)
                        if (APTLegacyCodec.isPlausibleRealtimeFrame(nextCand)) {
                            needsBoundaryConfirmation = false
                            frames.add(cand)
                            i += len
                            continue
                        }
                    } else {
                        frames.add(cand)
                        i += len
                        continue
                    }
                }
            }
            needsBoundaryConfirmation = true
            dropped += 1
            i += 1
        }

        if (i > 0) {
            buffer = buffer.copyOfRange(i, buffer.size)
        }
        if (buffer.size < len) {
            val firstSync = buffer.indexOfFirst { (it.toInt() and 0xFF) == APTBLEConstants.LEGACY_REALTIME_HEAD }
            if (firstSync > 0) {
                needsBoundaryConfirmation = true
                dropped += firstSync
                buffer = buffer.copyOfRange(firstSync, buffer.size)
            } else if (firstSync < 0 && buffer.isNotEmpty()) {
                needsBoundaryConfirmation = true
                dropped += buffer.size
                buffer = ByteArray(0)
            }
        }
        return FeedResult(frames, dropped)
    }
}

data class APTA8Frame(
    val payload: ByteArray,
    val isRealtime: Boolean
) {
    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is APTA8Frame) return false
        return isRealtime == other.isRealtime && payload.contentEquals(other.payload)
    }

    override fun hashCode(): Int = 31 * payload.contentHashCode() + isRealtime.hashCode()
}

data class APTA8Layout(
    val offset: Int,
    val isLittleEndian: Boolean
)

data class APTA8RealtimeSample(
    val offset: Int,
    val isLittleEndian: Boolean,
    val voltageVolts: Double,
    val busCurrentAmps: Double,
    val rawRpm: Int,
    val mosfetTempC: Int,
    val motorTempC: Int,
    val phaseCurrentPeakAmps: Double,
    val throttleVoltageVolts: Double,
    val gear: Int?,
    val statusBits: Int,
    val faultBits: Int,
    val portBits: Int,
    val iqRefRaw: Int,
    val iqActRaw: Int,
    val idRefRaw: Int,
    val idActRaw: Int,
    val brakeActive: Boolean,
    val phaseCurrentAmps: Double
)

object APTA8Codec {
    fun checksum(bytes: ByteArray): Pair<Int, Int> {
        var sum = 0
        for (b in bytes) {
            sum = (sum + (b.toInt() and 0xFF)) and 0xFF
        }
        return sum to ((0xFF - sum) and 0xFF)
    }

    fun tableChecksum(bytes: ByteArray, offset: Int = 0, length: Int = bytes.size - offset): Pair<Int, Int> {
        var sum = 0
        val end = min(bytes.size, offset + max(0, length))
        for (i in offset until end) {
            sum = (sum + (bytes[i].toInt() and 0xFF)) and 0xFF
        }
        return APTBLEConstants.A8_SUM_R[sum] to APTBLEConstants.A8_SUM_T[(0xFF - sum) and 0xFF]
    }

    fun buildBinaryFrame(payload: ByteArray): ByteArray {
        val (r, t) = tableChecksum(payload)
        val out = ByteArray(payload.size + 3)
        out[0] = APTBLEConstants.A8_FRAME_MAGIC.toByte()
        System.arraycopy(payload, 0, out, 1, payload.size)
        out[payload.size + 1] = (r and 0xFF).toByte()
        out[payload.size + 2] = (t and 0xFF).toByte()
        return out
    }

    fun parseBinaryFrame(raw: ByteArray): APTA8Frame? {
        if (raw.size < 9 || (raw[0].toInt() and 0xFF) != APTBLEConstants.A8_FRAME_MAGIC) return null
        val payload = raw.copyOfRange(1, raw.size - 2)
        val sumA = raw[raw.size - 2].toInt() and 0xFF
        val sumB = raw[raw.size - 1].toInt() and 0xFF
        val (expR, expT) = tableChecksum(payload)
        if (sumA != expR || sumB != expT) return null
        return APTA8Frame(payload, containsRealtimeMarker(payload))
    }

    fun buildFrame(fields: List<String>, useSubstitutionTable: Boolean = false): String {
        val tokens = fields
            .flatMap { it.split(",") }
            .map { it.trim().uppercase(Locale.US) }
            .filter { it.isNotEmpty() }
        val bytes = tokens.mapNotNull { parseStrictHexByte(it)?.toByte() }.toByteArray()
        val (a, b) = if (useSubstitutionTable) tableChecksum(bytes) else checksum(bytes)
        val parts = ArrayList<String>(tokens.size + 3)
        parts.add("A8")
        parts.addAll(tokens)
        parts.add(String.format(Locale.US, "%02X", a))
        parts.add(String.format(Locale.US, "%02X", b))
        return parts.joinToString(",")
    }

    fun parseStrictHexByte(token: String): Int? {
        if (token.isEmpty() || token.length > 2) return null
        var value = 0
        for (ch in token) {
            val v = when (ch) {
                in '0'..'9' -> ch - '0'
                in 'A'..'F' -> ch - 'A' + 10
                in 'a'..'f' -> ch - 'a' + 10
                else -> return null
            }
            value = (value shl 4) or v
        }
        return value and 0xFF
    }

    fun parseFrame(rawLine: String): APTA8Frame? {
        val compact = buildString(rawLine.length) {
            for (ch in rawLine) {
                if (!ch.isWhitespace()) append(ch.uppercaseChar())
            }
        }
        if (compact.isEmpty() || compact.startsWith(",") || compact.endsWith(",")) return null
        val tokens = compact.split(",")
        if (tokens.size < 5 || tokens[0] != "A8") return null

        val payloadLen = tokens.size - 3
        val payload = ByteArray(payloadLen)
        for (i in 0 until payloadLen) {
            val b = parseStrictHexByte(tokens[i + 1]) ?: return null
            payload[i] = b.toByte()
        }
        val sumA = parseStrictHexByte(tokens[tokens.size - 2]) ?: return null
        val sumB = parseStrictHexByte(tokens[tokens.size - 1]) ?: return null
        val (plainA, plainB) = checksum(payload)
        val (tableA, tableB) = tableChecksum(payload)
        if (!((sumA == tableA && sumB == tableB) || (sumA == plainA && sumB == plainB))) return null

        return APTA8Frame(payload, containsRealtimeMarker(payload))
    }

    private fun containsRealtimeMarker(payload: ByteArray): Boolean {
        if (payload.size < 2) return false
        for (idx in 0 until payload.size - 1) {
            if ((payload[idx].toInt() and 0xFF) == 0x24 && (payload[idx + 1].toInt() and 0xFF) == 0x01) {
                return true
            }
        }
        return false
    }

    fun parseRealtimePayload(
        b: ByteArray,
        confirmedLayout: APTA8Layout? = null,
        allowDefaultBigEndianOnTie: Boolean = false
    ): APTA8RealtimeSample? {
        if (b.size < 12) return null

        if (confirmedLayout != null) {
            if (confirmedLayout.offset < 0 || confirmedLayout.offset + 12 > b.size) return null
            return decodeCandidate(b, confirmedLayout.offset, confirmedLayout.isLittleEndian)
        }

        var markerEnd: Int? = null
        for (i in 0 until b.size - 1) {
            if ((b[i].toInt() and 0xFF) == 0x24 && (b[i + 1].toInt() and 0xFF) == 0x01) {
                var start = i + 2
                if (start < b.size && (b[start].toInt() and 0xFF) == 0x1B && (b.size - (start + 1)) == 27) {
                    start += 1
                }
                markerEnd = start
                break
            }
        }

        val allCandidates = ArrayList<APTA8RealtimeSample>()
        for (off in 0..(b.size - 12)) {
            for (le in listOf(false, true)) {
                val sample = decodeCandidate(b, off, le)
                if (sample != null) {
                    allCandidates.add(sample)
                }
            }
        }
        if (allCandidates.isEmpty()) return null

        val domain: List<APTA8RealtimeSample> = if (markerEnd != null) {
            val postMarkerFull = allCandidates.filter { it.offset >= markerEnd && (it.offset + 27 <= b.size) }
            if (postMarkerFull.isNotEmpty()) {
                postMarkerFull
            } else {
                val postMarker = allCandidates.filter { it.offset >= markerEnd }
                postMarker.ifEmpty { allCandidates }
            }
        } else {
            val fullOnly = allCandidates.filter { it.offset + 27 <= b.size }
            fullOnly.ifEmpty { allCandidates }
        }

        if (domain.size == 1) return domain[0]
        if (allowDefaultBigEndianOnTie) {
            val firstOff = domain.firstOrNull()?.offset
            if (firstOff != null && domain.all { it.offset == firstOff }) {
                return domain.firstOrNull { !it.isLittleEndian }
            }
        }
        return null
    }

    private fun decodeCandidate(b: ByteArray, off: Int, le: Boolean): APTA8RealtimeSample? {
        val voltage = rd16(b, off, le) / 10.0
        val busCurrent = rdS16(b, off + 2, le) / 10.0
        val rpm = rdS16(b, off + 4, le)
        val mosT = (b[off + 6].toInt() and 0xFF) - 55
        val motT = (b[off + 7].toInt() and 0xFF) - 55
        val peak = rd16(b, off + 8, le) / 10.0
        val thrV = rd16(b, off + 10, le) / 100.0

        if (voltage !in 10.0..320.0 ||
            busCurrent !in -100.0..1000.0 ||
            rpm !in -8000..8000 ||
            mosT !in -45..165 ||
            motT !in -45..200 ||
            peak !in 0.0..3200.0 ||
            thrV !in 0.0..6.5
        ) {
            return null
        }

        fun hasEnd(end: Int) = end <= b.size
        val gearByte: Int? = if (hasEnd(off + 13)) (b[off + 12].toInt() and 0xFF) else null
        val statusBits = if (hasEnd(off + 15)) rd16(b, off + 13, le) else 0
        val faultBits = if (hasEnd(off + 17)) rd16(b, off + 15, le) else 0
        val portBits = if (hasEnd(off + 19)) rd16(b, off + 17, le) else 0
        val iqRefRaw = if (hasEnd(off + 21)) rdS16(b, off + 19, le) else 0
        val iqActRaw = if (hasEnd(off + 23)) rdS16(b, off + 21, le) else 0
        val idRefRaw = if (hasEnd(off + 25)) rdS16(b, off + 23, le) else 0
        val idActRaw = if (hasEnd(off + 27)) rdS16(b, off + 25, le) else 0
        val brake = ((statusBits and (1 shl 4)) != 0) ||
            ((portBits and (1 shl 5)) != 0) ||
            ((portBits and (1 shl 6)) != 0)
        val phaseAmps = if (peak > 0.0) peak else (abs(iqActRaw) / 10.0)

        if (phaseAmps > 0.0 && abs(busCurrent) > phaseAmps * 2.0 + 20.0) {
            return null
        }
        if (phaseAmps == 0.0 && hasEnd(off + 23) && abs(busCurrent) > 40.0) {
            return null
        }

        return APTA8RealtimeSample(
            offset = off,
            isLittleEndian = le,
            voltageVolts = voltage,
            busCurrentAmps = busCurrent,
            rawRpm = rpm,
            mosfetTempC = mosT,
            motorTempC = motT,
            phaseCurrentPeakAmps = peak,
            throttleVoltageVolts = thrV,
            gear = gearByte?.let { it and 0x0F },
            statusBits = statusBits,
            faultBits = faultBits,
            portBits = portBits,
            iqRefRaw = iqRefRaw,
            iqActRaw = iqActRaw,
            idRefRaw = idRefRaw,
            idActRaw = idActRaw,
            brakeActive = brake,
            phaseCurrentAmps = phaseAmps
        )
    }

    private fun rd16(b: ByteArray, i: Int, le: Boolean): Int {
        val lo = b[i].toInt() and 0xFF
        val hi = b[i + 1].toInt() and 0xFF
        return if (le) (lo or (hi shl 8)) else ((lo shl 8) or hi)
    }

    private fun rdS16(b: ByteArray, i: Int, le: Boolean): Int =
        rd16(b, i, le).toShort().toInt()
}

class APTA8FrameAccumulator(private val maxBufferChars: Int = 4096) {
    data class FeedResult(val frames: List<APTA8Frame>, val droppedBytes: Int)

    private enum class LockedMode { BINARY, CSV }

    private var lockedMode: LockedMode? = null
    private var binaryBuffer = ByteArray(0)
    private val csvBuffer = ByteArrayOutputStream()

    fun reset() {
        lockedMode = null
        binaryBuffer = ByteArray(0)
        csvBuffer.reset()
    }

    fun feed(chunk: ByteArray): FeedResult {
        if (chunk.isEmpty()) return FeedResult(emptyList(), 0)
        return when (lockedMode) {
            LockedMode.BINARY -> feedBinary(chunk)
            LockedMode.CSV -> feedCSV(chunk)
            null -> {
                val binRes = feedBinary(chunk)
                if (binRes.frames.isNotEmpty()) {
                    lockedMode = LockedMode.BINARY
                    csvBuffer.reset()
                    return binRes
                }
                val csvRes = feedCSV(chunk)
                if (csvRes.frames.isNotEmpty()) {
                    lockedMode = LockedMode.CSV
                    binaryBuffer = ByteArray(0)
                    return csvRes
                }
                FeedResult(emptyList(), min(binRes.droppedBytes, csvRes.droppedBytes))
            }
        }
    }

    private fun feedBinary(chunk: ByteArray): FeedResult {
        var dropped = 0
        val merged = ByteArray(binaryBuffer.size + chunk.size)
        System.arraycopy(binaryBuffer, 0, merged, 0, binaryBuffer.size)
        System.arraycopy(chunk, 0, merged, binaryBuffer.size, chunk.size)
        binaryBuffer = if (merged.size > maxBufferChars) {
            val excess = merged.size - maxBufferChars
            dropped += excess
            merged.copyOfRange(excess, merged.size)
        } else {
            merged
        }

        val frames = ArrayList<APTA8Frame>()
        var i = 0

        while (binaryBuffer.size - i >= 9) {
            if ((binaryBuffer[i].toInt() and 0xFF) != APTBLEConstants.A8_FRAME_MAGIC) {
                dropped += 1
                i += 1
                continue
            }

            val avail = binaryBuffer.size - i
            val maxCheckLen = min(64, avail)

            var markerRelOffset: Int? = null
            var has1BLengthByte = false
            val headerScanEnd = min(i + 7, binaryBuffer.size - 1)
            if (i + 1 < headerScanEnd) {
                for (pos in (i + 1) until headerScanEnd) {
                    if ((binaryBuffer[pos].toInt() and 0xFF) == 0x24 &&
                        (binaryBuffer[pos + 1].toInt() and 0xFF) == 0x01
                    ) {
                        markerRelOffset = pos - i
                        if (pos + 2 < binaryBuffer.size && (binaryBuffer[pos + 2].toInt() and 0xFF) == 0x1B) {
                            has1BLengthByte = true
                        }
                        break
                    }
                }
            }

            val minValidLen: Int
            val preferredExactLen: Int?
            if (markerRelOffset != null) {
                if (has1BLengthByte) {
                    minValidLen = markerRelOffset + 3 + 17 + 2
                    preferredExactLen = markerRelOffset + 3 + 27 + 2
                } else {
                    minValidLen = markerRelOffset + 2 + 17 + 2
                    preferredExactLen = markerRelOffset + 2 + 27 + 2
                }
            } else {
                minValidLen = 9
                preferredExactLen = null
            }

            if (avail < minValidLen) {
                break
            }

            var matchedLen: Int? = null
            if (preferredExactLen != null && preferredExactLen in minValidLen..maxCheckLen) {
                val cand = binaryBuffer.copyOfRange(i, i + preferredExactLen)
                if (APTA8Codec.parseBinaryFrame(cand) != null) {
                    matchedLen = preferredExactLen
                }
            }

            if (matchedLen == null) {
                if (preferredExactLen != null && has1BLengthByte && avail < preferredExactLen) {
                    break
                }
                for (candLen in minValidLen..maxCheckLen) {
                    val cand = binaryBuffer.copyOfRange(i, i + candLen)
                    if (APTA8Codec.parseBinaryFrame(cand) != null) {
                        matchedLen = candLen
                        break
                    }
                }
            }

            if (matchedLen != null) {
                val parsed = APTA8Codec.parseBinaryFrame(binaryBuffer.copyOfRange(i, i + matchedLen))
                if (parsed != null) {
                    frames.add(parsed)
                    i += matchedLen
                    continue
                }
            }

            if (avail < 40) {
                break
            }

            dropped += 1
            i += 1
        }

        if (i > 0) {
            binaryBuffer = binaryBuffer.copyOfRange(i, binaryBuffer.size)
        }
        if (binaryBuffer.size < 9) {
            val sync = binaryBuffer.indexOfFirst { (it.toInt() and 0xFF) == APTBLEConstants.A8_FRAME_MAGIC }
            if (sync > 0) {
                dropped += sync
                binaryBuffer = binaryBuffer.copyOfRange(sync, binaryBuffer.size)
            } else if (sync < 0 && binaryBuffer.isNotEmpty()) {
                dropped += binaryBuffer.size
                binaryBuffer = ByteArray(0)
            }
        }

        return FeedResult(frames, dropped)
    }

    private fun feedCSV(chunk: ByteArray): FeedResult {
        var dropped = 0
        var cur = csvBuffer.toByteArray()
        val out = ByteArrayOutputStream(cur.size + chunk.size)
        out.write(cur)
        var lastByte: Int = if (cur.isNotEmpty()) (cur.last().toInt() and 0xFF) else -1

        for (b in chunk) {
            val raw = b.toInt() and 0xFF
            if ((raw in 48..57) || (raw in 65..70) || raw == 44) {
                out.write(raw)
                lastByte = raw
            } else if (raw in 97..102) {
                val up = raw - 32
                out.write(up)
                lastByte = up
            } else if (raw == 10 || raw == 13) {
                if (lastByte != 10) {
                    out.write(10)
                    lastByte = 10
                }
            } else {
                dropped += 1
            }
        }

        cur = out.toByteArray()
        if (cur.size > maxBufferChars) {
            val excess = cur.size - maxBufferChars
            dropped += excess
            cur = cur.copyOfRange(excess, cur.size)
        }

        val frames = ArrayList<APTA8Frame>()
        var startOffset = 0
        while (startOffset < cur.size) {
            val nl = (startOffset until cur.size).firstOrNull { (cur[it].toInt() and 0xFF) == 10 } ?: break
            if (nl > startOffset) {
                val lineStr = String(cur, startOffset, nl - startOffset, Charsets.UTF_8)
                val (lf, ld) = extractFromTerminatedLine(lineStr)
                frames.addAll(lf)
                dropped += ld
            }
            startOffset = nl + 1
        }
        cur = if (startOffset > 0) cur.copyOfRange(startOffset, cur.size) else cur

        if (cur.isNotEmpty()) {
            val tailStr = String(cur, Charsets.UTF_8)
            val (tf, consumed, td) = extractClosedPrefixesFromTail(tailStr)
            if (tf.isNotEmpty() || consumed > 0) {
                frames.addAll(tf)
                dropped += td
                val cut = min(consumed, cur.size)
                cur = cur.copyOfRange(cut, cur.size)
            }
        }

        csvBuffer.reset()
        csvBuffer.write(cur)
        return FeedResult(frames, dropped)
    }

    private fun findAllA8HeaderOffsets(bytes: ByteArray): List<Int> {
        if (bytes.size < 3) return emptyList()
        val offsets = ArrayList<Int>()
        var i = 0
        while (i <= bytes.size - 3) {
            if (bytes[i] == 65.toByte() && bytes[i + 1] == 56.toByte() && bytes[i + 2] == 44.toByte()) {
                offsets.add(i)
                i += 3
            } else {
                i += 1
            }
        }
        return offsets
    }

    private fun extractFromTerminatedLine(line: String): Pair<List<APTA8Frame>, Int> {
        val bytes = line.toByteArray(Charsets.UTF_8)
        val headers = findAllA8HeaderOffsets(bytes)
        if (headers.isEmpty()) return emptyList<APTA8Frame>() to bytes.size

        val frames = ArrayList<APTA8Frame>()
        var dropped = headers[0]
        var hIdx = 0

        while (hIdx < headers.size) {
            val start = headers[hIdx]
            val fullSlice = String(bytes, start, bytes.size - start, Charsets.UTF_8)
            val fullParsed = APTA8Codec.parseFrame(fullSlice)
            if (fullParsed != null) {
                frames.add(fullParsed)
                return frames to dropped
            }

            var matchedNextIdx: Int? = null
            if (hIdx + 1 < headers.size) {
                for (nextIdx in (hIdx + 1) until headers.size) {
                    val end = headers[nextIdx]
                    val slice = String(bytes, start, end - start, Charsets.UTF_8)
                    val parsed = APTA8Codec.parseFrame(slice)
                    if (parsed != null) {
                        frames.add(parsed)
                        matchedNextIdx = nextIdx
                        break
                    }
                }
            }

            if (matchedNextIdx != null) {
                hIdx = matchedNextIdx
            } else if (hIdx + 1 < headers.size) {
                dropped += headers[hIdx + 1] - start
                hIdx += 1
            } else {
                dropped += bytes.size - start
                break
            }
        }

        return frames to dropped
    }

    private data class TailResult(val frames: List<APTA8Frame>, val consumed: Int, val dropped: Int)

    private fun extractClosedPrefixesFromTail(tail: String): TailResult {
        val bytes = tail.toByteArray(Charsets.UTF_8)
        val headers = findAllA8HeaderOffsets(bytes)
        if (headers.isEmpty()) {
            if (bytes.size >= 2 && bytes[bytes.size - 2] == 65.toByte() && bytes[bytes.size - 1] == 56.toByte()) {
                val d = bytes.size - 2
                return TailResult(emptyList(), d, d)
            }
            if (bytes.isNotEmpty() && bytes.last() == 65.toByte()) {
                val d = bytes.size - 1
                return TailResult(emptyList(), d, d)
            }
            return TailResult(emptyList(), bytes.size, bytes.size)
        }

        val frames = ArrayList<APTA8Frame>()
        var consumed = headers[0]
        var dropped = headers[0]
        var hIdx = 0

        while (hIdx + 1 < headers.size) {
            val start = headers[hIdx]
            var matchedNextIdx: Int? = null
            for (nextIdx in (hIdx + 1) until headers.size) {
                val end = headers[nextIdx]
                if (end > start && bytes[end - 1] == 44.toByte()) continue
                val slice = String(bytes, start, end - start, Charsets.UTF_8)
                val parsed = APTA8Codec.parseFrame(slice)
                if (parsed != null) {
                    frames.add(parsed)
                    matchedNextIdx = nextIdx
                    break
                }
            }
            if (matchedNextIdx != null) {
                consumed = headers[matchedNextIdx]
                hIdx = matchedNextIdx
                continue
            }

            var recStartIdx = -1
            var recEndIdx = -1
            var recFrame: APTA8Frame? = null
            if (hIdx + 2 < headers.size) {
                outer@ for (candStartIdx in (hIdx + 1) until (headers.size - 1)) {
                    val candStart = headers[candStartIdx]
                    for (candEndIdx in (candStartIdx + 1) until headers.size) {
                        val candEnd = headers[candEndIdx]
                        if (candEnd > candStart && bytes[candEnd - 1] == 44.toByte()) continue
                        val slice = String(bytes, candStart, candEnd - candStart, Charsets.UTF_8)
                        val parsed = APTA8Codec.parseFrame(slice)
                        if (parsed != null) {
                            recStartIdx = candStartIdx
                            recEndIdx = candEndIdx
                            recFrame = parsed
                            break@outer
                        }
                    }
                }
            }
            if (recFrame != null) {
                dropped += headers[recStartIdx] - start
                frames.add(recFrame)
                consumed = headers[recEndIdx]
                hIdx = recEndIdx
            } else {
                break
            }
        }
        return TailResult(frames, consumed, dropped)
    }
}

class APTControllerDriver(
    override val kind: ExternalControllerKind = ExternalControllerKind.APT_LEGACY
) : ExternalControllerDriver {
    private data class BinaryPollTier(
        val command: ByteArray,
        val intervalSec: Double,
        val label: String
    )

    companion object {
        val BLE_PROFILE = ControllerBLEProfile(
            preferredServiceUUIDs = APTBLEConstants.PREFERRED_SERVICE_UUIDS,
            fallbackServiceUUIDs = APTBLEConstants.FALLBACK_SERVICE_UUIDS,
            preferredNotifyUUIDs = APTBLEConstants.PREFERRED_NOTIFY_UUIDS,
            preferredWriteUUIDs = APTBLEConstants.PREFERRED_WRITE_UUIDS,
            nameHintPrefixes = APTBLEConstants.KNOWN_NAME_KEYWORDS,
            skipMtuRequest = false,
            usesRandomAddressPerBoot = true,
            allowAnyNotifyCharacteristicFallback = true
        )

        private fun alphanumericTokens(upper: String): List<String> {
            val out = ArrayList<String>()
            val cur = StringBuilder()
            for (ch in upper) {
                if (ch in '0'..'9' || ch in 'A'..'Z') {
                    cur.append(ch)
                } else if (cur.isNotEmpty()) {
                    out.add(cur.toString())
                    cur.setLength(0)
                }
            }
            if (cur.isNotEmpty()) out.add(cur.toString())
            return out
        }

        fun looksLikeAPTBrand(deviceName: String): Boolean {
            val upper = deviceName.trim().uppercase(Locale.US)
            if (upper.isEmpty()) return false
            if (APTBLEConstants.EXCLUDED_NAME_KEYWORDS.any { upper.contains(it) }) return false
            if (upper.contains("ANPEI") || upper.contains("安沛") || upper.contains("NEOPOLO")) return true
            val tokens = alphanumericTokens(upper)
            val first = tokens.firstOrNull()
            if (first == "AP" || first == "APL" || first == "AS") return true
            for (tok in tokens) {
                if (tok == "APT") return true
                if (tok.startsWith("APT") && !tok.startsWith("APTER") && !tok.startsWith("APTOR")) return true
            }
            return false
        }

        fun explicitVariant(deviceName: String): ExternalControllerKind? {
            if (!looksLikeAPTBrand(deviceName)) return null
            val upper = deviceName.trim().uppercase(Locale.US)
            if (upper.contains("NEOPOLO")) return ExternalControllerKind.APT_A8
            val tokens = alphanumericTokens(upper)
            if (tokens.contains("AUSI") || tokens.contains("APTAUSI")) return ExternalControllerKind.APT_AUSI
            if (tokens.contains("A8") || tokens.contains("APTA8") || tokens.contains("NEW") || upper.contains("新版")) {
                return ExternalControllerKind.APT_A8
            }
            return null
        }

        fun hasExplicitVariantHint(deviceName: String): Boolean =
            explicitVariant(deviceName) != null

        fun computeSpeed(rawRpm: Int, config: ExternalControllerConfig): Pair<Double, Double> {
            val motorRpm = abs(rawRpm).toDouble()
            val wheelRpm = motorRpm / max(0.2, config.gearRatio)
            val speedKmh = (wheelRpm * config.wheelCircumferenceMeters * 60.0 / 1000.0) * config.speedCalibrationFactor
            return motorRpm to max(0.0, speedKmh)
        }

        private const val AUTO_A8_WINDOW_SEC = 2.4
        private const val BINARY_TIER_WINDOW_SEC = 1.8
    }

    override val bleProfile: ControllerBLEProfile = BLE_PROFILE
    override val preferredTickIntervalSec: Double = 0.02
    override val supportsWriteModeAutoFlip: Boolean = true
    override val minimumWriteModeProbeSec: Double
        get() = if (kind == ExternalControllerKind.APT_AUTO) {
            AUTO_A8_WINDOW_SEC + binaryTiers.size * BINARY_TIER_WINDOW_SEC + 0.5
        } else {
            0.0
        }
    override val extraHandshakeGraceSec: Double
        get() = when (kind) {
            ExternalControllerKind.APT_AUTO -> 2.0 * minimumWriteModeProbeSec
            ExternalControllerKind.APT_A8 -> 2.5
            ExternalControllerKind.APT_LEGACY -> 3.5
            ExternalControllerKind.APT_AUSI -> 4.5
            else -> 2.5
        }

    private val legacyAccumulator = APTLegacyFrameAccumulator()
    private val a8Accumulator = APTA8FrameAccumulator()
    private val binaryTiers: List<BinaryPollTier> = run {
        val legacyV5 = BinaryPollTier(APTBLEConstants.CMD_REALTIME_V5, 0.10, "APT 旧版(FD4855)")
        val legacyV6 = BinaryPollTier(APTBLEConstants.CMD_REALTIME_V6, 0.12, "APT 旧版(FD4860)")
        val ausi = BinaryPollTier(APTBLEConstants.CMD_REALTIME_AUSI, 0.10, "APT AUSI(FD4856)")
        when (kind) {
            ExternalControllerKind.APT_AUTO -> listOf(legacyV5, legacyV6, ausi)
            ExternalControllerKind.APT_AUSI -> listOf(ausi, legacyV5, legacyV6)
            else -> listOf(legacyV5, legacyV6)
        }
    }
    private var autoTryingA8 = true
    private val usesA8: Boolean
        get() = kind == ExternalControllerKind.APT_A8 || (kind == ExternalControllerKind.APT_AUTO && autoTryingA8)

    private var activeTierIndex = 0
    private var tierStartedUptimeSec = 0.0
    private var tierLocked = false
    private var warmupFramesRemaining = APTBLEConstants.LEGACY_WARMUP_FRAME_COUNT
    private var confirmedA8Layout: APTA8Layout? = null
    private var confirmedA8FrameCount = 0
    private var consecutiveA8LayoutMisses = 0
    private var consecutiveAmbiguousA8Frames = 0
    private var a8InitRetried = false
    private var lastDetectedLabel: String? = null

    override fun reset() {
        autoTryingA8 = true
        legacyAccumulator.reset()
        a8Accumulator.reset()
        activeTierIndex = 0
        tierStartedUptimeSec = 0.0
        tierLocked = false
        warmupFramesRemaining = APTBLEConstants.LEGACY_WARMUP_FRAME_COUNT
        confirmedA8Layout = null
        confirmedA8FrameCount = 0
        consecutiveA8LayoutMisses = 0
        consecutiveAmbiguousA8Frames = 0
        a8InitRetried = false
        lastDetectedLabel = null
    }

    override fun onWriteModeFlipped(uptimeSec: Double) {
        if (kind == ExternalControllerKind.APT_AUTO) reset()
        tierStartedUptimeSec = uptimeSec
        a8InitRetried = false
    }

    override fun matchesDiscoveredDevice(device: BLEDiscoveredDevice): Boolean {
        if (device.isNinebotCandidate) return false
        if (!looksLikeAPTBrand(device.name)) return false
        val explicit = explicitVariant(device.name)
        return when (kind) {
            ExternalControllerKind.APT_AUTO -> true
            ExternalControllerKind.APT_AUSI -> explicit == ExternalControllerKind.APT_AUSI
            ExternalControllerKind.APT_A8 -> explicit == ExternalControllerKind.APT_A8
            ExternalControllerKind.APT_LEGACY -> explicit == null
            else -> false
        }
    }

    override fun recomputeDerivedMetrics(
        current: ExternalControllerTelemetry,
        config: ExternalControllerConfig
    ): ExternalControllerTelemetry {
        var next = current
        val raw = current.rawRpm
        if (raw != null) {
            val (rpm, kmh) = computeSpeed(raw, config)
            next = next.copy(motorRpm = rpm, speedKmh = kmh)
        }
        val v = next.packVoltageVolts
        val a = next.lineCurrentAmps
        if (v != null && a != null) {
            val watts = v * a
            next = next.copy(
                powerWatts = watts,
                peakPowerWatts = max(next.peakPowerWatts, watts),
                peakRegenWatts = min(next.peakRegenWatts, watts)
            )
        }
        return next
    }

    override fun initialReadOnlyFrames(config: ExternalControllerConfig): List<ControllerOutboundFrame> =
        if (usesA8) {
            listOf(
                ControllerOutboundFrame(APTBLEConstants.A8_INIT_PACKET, delayAfterMs = 120),
                ControllerOutboundFrame(APTBLEConstants.A8_REALTIME_PACKET, delayAfterMs = 0)
            )
        } else {
            listOf(ControllerOutboundFrame(binaryTiers[activeTierIndex].command, delayAfterMs = 0))
        }

    override fun makeReadOnlyKeepaliveIfNeeded(
        uptimeSec: Double,
        connectedAtUptimeSec: Double,
        lastValidFrameUptimeSec: Double?,
        lastKeepaliveUptimeSec: Double?
    ): ByteArray? {
        if (usesA8) {
            if (lastKeepaliveUptimeSec != null && (uptimeSec - lastKeepaliveUptimeSec) < (APTBLEConstants.A8_POLL_INTERVAL_SEC - 0.005)) {
                return null
            }
            return APTBLEConstants.A8_REALTIME_PACKET
        }
        val tier = binaryTiers[activeTierIndex]
        if (lastKeepaliveUptimeSec != null && (uptimeSec - lastKeepaliveUptimeSec) < (tier.intervalSec - 0.015)) {
            return null
        }
        return tier.command
    }

    override fun nextReadOnlyFrames(
        uptimeSec: Double,
        connectedAtUptimeSec: Double,
        lastValidFrameUptimeSec: Double?,
        lastWriteUptimeSec: Double?,
        currentTelemetry: ExternalControllerTelemetry,
        config: ExternalControllerConfig
    ): ControllerTickPlan {
        if (tierStartedUptimeSec == 0.0) {
            tierStartedUptimeSec = if (connectedAtUptimeSec > 0.0) connectedAtUptimeSec else uptimeSec
        }
        val elapsed = uptimeSec - tierStartedUptimeSec
        if (usesA8) {
            if (kind == ExternalControllerKind.APT_AUTO && !tierLocked && lastValidFrameUptimeSec == null && elapsed >= AUTO_A8_WINDOW_SEC) {
                autoTryingA8 = false
                tierStartedUptimeSec = uptimeSec
                return ControllerTickPlan(
                    frames = initialReadOnlyFrames(config),
                    diagnosticMessage = "APT 新版(A8)暂未收到车速，切换尝试旧版/AUSI 二进制协议…"
                )
            }
            if (lastValidFrameUptimeSec == null && !a8InitRetried && connectedAtUptimeSec > 0.0 && !tierLocked && elapsed >= 1.4) {
                a8InitRetried = true
                return ControllerTickPlan(
                    frames = listOf(
                        ControllerOutboundFrame(APTBLEConstants.A8_INIT_PACKET, delayAfterMs = 120),
                        ControllerOutboundFrame(APTBLEConstants.A8_REALTIME_PACKET, delayAfterMs = 0)
                    ),
                    diagnosticMessage = "APT 新版暂未收到应答，重发 A8 初始化与实时轮询指令…"
                )
            }
            if (connectedAtUptimeSec > 0.0 && (uptimeSec - connectedAtUptimeSec) < 0.115) {
                return ControllerTickPlan.NONE
            }
            if (lastWriteUptimeSec != null && (uptimeSec - lastWriteUptimeSec) < (APTBLEConstants.A8_POLL_INTERVAL_SEC - 0.005)) {
                return ControllerTickPlan.NONE
            }
            return ControllerTickPlan(frames = listOf(ControllerOutboundFrame(APTBLEConstants.A8_REALTIME_PACKET, delayAfterMs = 0)))
        }

        if (!tierLocked && lastValidFrameUptimeSec == null && binaryTiers.size > 1) {
            if (elapsed >= BINARY_TIER_WINDOW_SEC) {
                activeTierIndex = (activeTierIndex + 1) % binaryTiers.size
                tierStartedUptimeSec = uptimeSec
                if (kind == ExternalControllerKind.APT_AUTO) {
                    legacyAccumulator.reset()
                    warmupFramesRemaining = APTBLEConstants.LEGACY_WARMUP_FRAME_COUNT
                }
                val nextTier = binaryTiers[activeTierIndex]
                return ControllerTickPlan(
                    frames = listOf(ControllerOutboundFrame(nextTier.command, delayAfterMs = 0)),
                    diagnosticMessage = "APT 1.8s 无有效实时帧，自动切换查询档位：${nextTier.label}"
                )
            }
        }

        val tier = binaryTiers[activeTierIndex]
        if (lastWriteUptimeSec != null && (uptimeSec - lastWriteUptimeSec) < (tier.intervalSec - 0.005)) {
            return ControllerTickPlan.NONE
        }
        return ControllerTickPlan(frames = listOf(ControllerOutboundFrame(tier.command, delayAfterMs = 0)))
    }

    override fun ingestNotification(
        chunk: ByteArray,
        current: ExternalControllerTelemetry,
        config: ExternalControllerConfig,
        nowMs: Long,
        uptimeSec: Double
    ): ControllerDecodeResult {
        if (usesA8 || (kind == ExternalControllerKind.APT_AUTO && !tierLocked)) {
            val result = ingestA8(chunk, current, config, nowMs, uptimeSec)
            if (result.speedUpdated) {
                autoTryingA8 = true
                tierLocked = true
            }
            if (usesA8) return result
        }
        return ingestLegacyBinary(chunk, current, config, nowMs, uptimeSec)
    }

    private fun ingestA8(
        chunk: ByteArray,
        current: ExternalControllerTelemetry,
        config: ExternalControllerConfig,
        nowMs: Long,
        uptimeSec: Double
    ): ControllerDecodeResult {
        val fed = a8Accumulator.feed(chunk)
        if (fed.frames.isEmpty()) {
            return ControllerDecodeResult(telemetry = current, validFrames = 0, droppedBytes = fed.droppedBytes)
        }

        val label = "APT 新版(A8)"
        var t = current
        var validCount = 0
        var speedUpdated = false
        var telUpdated = false

        for (frame in fed.frames) {
            validCount += 1
            if (!frame.isRealtime) continue

            val locked = confirmedA8Layout
            val resolvedSample: APTA8RealtimeSample? = if (locked != null) {
                val direct = APTA8Codec.parseRealtimePayload(frame.payload, confirmedLayout = locked)
                if (direct != null) {
                    consecutiveA8LayoutMisses = 0
                    confirmedA8FrameCount += 1
                    direct
                } else {
                    val recovered = APTA8Codec.parseRealtimePayload(frame.payload, confirmedLayout = null)
                    if (recovered != null) {
                        consecutiveA8LayoutMisses += 1
                        if (consecutiveA8LayoutMisses >= 2 || confirmedA8FrameCount <= 1) {
                            confirmedA8Layout = APTA8Layout(recovered.offset, recovered.isLittleEndian)
                            confirmedA8FrameCount = 1
                            consecutiveA8LayoutMisses = 0
                            recovered
                        } else {
                            null
                        }
                    } else {
                        consecutiveA8LayoutMisses += 1
                        if (consecutiveA8LayoutMisses >= 3) {
                            confirmedA8Layout = null
                            confirmedA8FrameCount = 0
                            consecutiveA8LayoutMisses = 0
                        }
                        null
                    }
                }
            } else {
                val discovered = APTA8Codec.parseRealtimePayload(frame.payload, confirmedLayout = null)
                if (discovered != null) {
                    confirmedA8Layout = APTA8Layout(discovered.offset, discovered.isLittleEndian)
                    confirmedA8FrameCount = 1
                    consecutiveA8LayoutMisses = 0
                    consecutiveAmbiguousA8Frames = 0
                    discovered
                } else {
                    consecutiveAmbiguousA8Frames += 1
                    if (consecutiveAmbiguousA8Frames >= 3) {
                        val fallbackBE = APTA8Codec.parseRealtimePayload(
                            frame.payload,
                            confirmedLayout = null,
                            allowDefaultBigEndianOnTie = true
                        )
                        if (fallbackBE != null) {
                            confirmedA8Layout = APTA8Layout(fallbackBE.offset, fallbackBE.isLittleEndian)
                            confirmedA8FrameCount = 1
                            consecutiveA8LayoutMisses = 0
                            consecutiveAmbiguousA8Frames = 0
                        }
                        fallbackBE
                    } else {
                        null
                    }
                }
            }

            val sample = resolvedSample ?: continue
            val (rpm, kmh) = computeSpeed(sample.rawRpm, config)
            val watts = sample.voltageVolts * sample.busCurrentAmps
            val nextPeakP = max(t.peakPowerWatts, watts)
            val nextPeakR = min(t.peakRegenWatts, watts)

            t = t.copy(
                rawRpm = sample.rawRpm,
                motorRpm = rpm,
                speedKmh = kmh,
                phaseACurrentAmps = sample.phaseCurrentAmps,
                packVoltageVolts = sample.voltageVolts,
                lineCurrentAmps = sample.busCurrentAmps,
                powerWatts = watts,
                peakPowerWatts = nextPeakP,
                peakRegenWatts = nextPeakR,
                controllerTempC = sample.mosfetTempC,
                motorTempC = sample.motorTempC,
                gear = sample.gear ?: t.gear,
                brakeActive = sample.brakeActive,
                faultFlags = sample.faultBits and 0x07FF,
                lastSpeedUpdatedMs = nowMs,
                lastSpeedUpdatedUptimeSec = uptimeSec,
                lastUpdatedMs = nowMs,
                detectedProtocolLabel = label
            )
            speedUpdated = true
            telUpdated = true
        }

        var diagMsg: String? = null
        if (telUpdated && lastDetectedLabel != label) {
            lastDetectedLabel = label
            diagMsg = "APT 协议识别为：$label"
        }

        return ControllerDecodeResult(
            telemetry = t,
            validFrames = validCount,
            droppedBytes = fed.droppedBytes,
            speedUpdated = speedUpdated,
            telemetryUpdated = telUpdated,
            autoParamsUpdated = false,
            protocolLabel = if (telUpdated) label else null,
            diagnosticMessage = diagMsg
        )
    }

    private fun ingestLegacyBinary(
        chunk: ByteArray,
        current: ExternalControllerTelemetry,
        config: ExternalControllerConfig,
        nowMs: Long,
        uptimeSec: Double
    ): ControllerDecodeResult {
        val fed = legacyAccumulator.feed(chunk)
        if (fed.frames.isEmpty()) {
            return ControllerDecodeResult(telemetry = current, validFrames = 0, droppedBytes = fed.droppedBytes)
        }

        val tierLabel = binaryTiers[activeTierIndex].label
        var t = current
        var validCount = 0
        var speedUpdated = false
        var telUpdated = false

        for (f in fed.frames) {
            validCount += 1
            if (warmupFramesRemaining > 0) {
                warmupFramesRemaining -= 1
                continue
            }

            tierLocked = true
            val volts = APTLegacyCodec.u16LE(f, 2) * 0.01
            val amps = APTLegacyCodec.sm16LE(f, 4) * 0.1
            val rawRpm = APTLegacyCodec.sm16LE(f, 6)
            val mosTemp = (f[8].toInt() and 0xFF) - 10
            val motorTemp = (f[12].toInt() and 0xFF) * 2
            val brakeActive = ((f[9].toInt() and 0x08) != 0) || ((f[17].toInt() and 0x06) != 0)
            val nowError = APTLegacyCodec.u16LE(f, 19)
            val iqAct = APTLegacyCodec.sm16LE(f, 21)
            val gear = (f[30].toInt() and 0xFF) - 2

            val (rpm, kmh) = computeSpeed(rawRpm, config)
            val watts = volts * amps
            val nextPeakP = max(t.peakPowerWatts, watts)
            val nextPeakR = min(t.peakRegenWatts, watts)

            t = t.copy(
                rawRpm = rawRpm,
                motorRpm = rpm,
                speedKmh = kmh,
                phaseACurrentAmps = abs(iqAct).toDouble(),
                packVoltageVolts = volts,
                lineCurrentAmps = amps,
                powerWatts = watts,
                peakPowerWatts = nextPeakP,
                peakRegenWatts = nextPeakR,
                controllerTempC = mosTemp,
                motorTempC = motorTemp,
                gear = gear,
                brakeActive = brakeActive,
                faultFlags = nowError,
                lastSpeedUpdatedMs = nowMs,
                lastSpeedUpdatedUptimeSec = uptimeSec,
                lastUpdatedMs = nowMs,
                detectedProtocolLabel = tierLabel
            )
            speedUpdated = true
            telUpdated = true
        }

        var diagMsg: String? = null
        if (telUpdated && lastDetectedLabel != tierLabel) {
            lastDetectedLabel = tierLabel
            diagMsg = "APT 协议已锁定：$tierLabel"
        }

        return ControllerDecodeResult(
            telemetry = t,
            validFrames = validCount,
            droppedBytes = fed.droppedBytes,
            speedUpdated = speedUpdated,
            telemetryUpdated = telUpdated,
            autoParamsUpdated = false,
            protocolLabel = if (telUpdated) tierLabel else null,
            diagnosticMessage = diagMsg
        )
    }
}

object MockAPTFrameBuilder {
    fun buildLegacyRealtimeFrame(
        head: Int = 0xDF,
        voltageVolts: Double,
        busCurrentAmps: Double,
        rpm: Int,
        mosTempC: Int,
        motorTempC: Int,
        brakeInControl: Boolean = false,
        brakeInIO: Boolean = false,
        nowError: Int = 0,
        iqAct: Int = 0,
        gear: Int = 2
    ): ByteArray {
        val f = ByteArray(32)
        f[0] = (head and 0xFF).toByte()
        val vRaw = max(0, min(65535, (voltageVolts * 100.0).roundToInt()))
        f[2] = (vRaw and 0xFF).toByte()
        f[3] = ((vRaw ushr 8) and 0xFF).toByte()
        val aRaw = encodeSM16((busCurrentAmps * 10.0).roundToInt())
        f[4] = (aRaw and 0xFF).toByte()
        f[5] = ((aRaw ushr 8) and 0xFF).toByte()
        val rRaw = encodeSM16(rpm)
        f[6] = (rRaw and 0xFF).toByte()
        f[7] = ((rRaw ushr 8) and 0xFF).toByte()
        f[8] = max(0, min(255, mosTempC + 10)).toByte()
        if (brakeInControl) f[9] = (f[9].toInt() or 0x08).toByte()
        f[12] = max(0, min(255, motorTempC / 2)).toByte()
        if (brakeInIO) f[17] = (f[17].toInt() or 0x04).toByte()
        f[19] = (nowError and 0xFF).toByte()
        f[20] = ((nowError ushr 8) and 0xFF).toByte()
        val iqRaw = encodeSM16(iqAct)
        f[21] = (iqRaw and 0xFF).toByte()
        f[22] = ((iqRaw ushr 8) and 0xFF).toByte()
        f[30] = max(0, min(10, gear + 2)).toByte()
        return f
    }

    fun buildA8RealtimePayloadBytes(
        prefixBytes: ByteArray = byteArrayOf(0x01, 0x02, 0x24, 0x01, 0x1B),
        littleEndian: Boolean = false,
        voltageVolts: Double,
        busCurrentAmps: Double,
        rpm: Int,
        mosTempC: Int,
        motorTempC: Int,
        phasePeakAmps: Double,
        throttleVolts: Double = 1.25,
        gear: Int = 2,
        statusBits: Int = 0,
        faultBits: Int = 0,
        portBits: Int = 0,
        iqRefRaw: Int = 0,
        iqActRaw: Int = 0,
        idRefRaw: Int = 0,
        idActRaw: Int = 0
    ): ByteArray {
        val out = ByteArrayOutputStream(prefixBytes.size + 27)
        out.write(prefixBytes)
        fun put16(v: Int) {
            val u = v and 0xFFFF
            if (littleEndian) {
                out.write(u and 0xFF)
                out.write((u ushr 8) and 0xFF)
            } else {
                out.write((u ushr 8) and 0xFF)
                out.write(u and 0xFF)
            }
        }
        put16(max(0, min(65535, (voltageVolts * 10.0).roundToInt())))
        put16(max(-32768, min(32767, (busCurrentAmps * 10.0).roundToInt())).toShort().toInt())
        put16(max(-32768, min(32767, rpm)).toShort().toInt())
        out.write(max(0, min(255, mosTempC + 55)))
        out.write(max(0, min(255, motorTempC + 55)))
        put16(max(0, min(65535, (phasePeakAmps * 10.0).roundToInt())))
        put16(max(0, min(65535, (throttleVolts * 100.0).roundToInt())))
        out.write(gear and 0x0F)
        put16(statusBits)
        put16(faultBits)
        put16(portBits)
        put16(iqRefRaw.toShort().toInt())
        put16(iqActRaw.toShort().toInt())
        put16(idRefRaw.toShort().toInt())
        put16(idActRaw.toShort().toInt())
        return out.toByteArray()
    }

    fun buildA8BinaryRealtimeFrame(
        prefixBytes: ByteArray = byteArrayOf(0x01, 0x02, 0x24, 0x01, 0x1B),
        littleEndian: Boolean = false,
        voltageVolts: Double,
        busCurrentAmps: Double,
        rpm: Int,
        mosTempC: Int,
        motorTempC: Int,
        phasePeakAmps: Double,
        throttleVolts: Double = 1.25,
        gear: Int = 2,
        statusBits: Int = 0,
        faultBits: Int = 0,
        portBits: Int = 0,
        iqRefRaw: Int = 0,
        iqActRaw: Int = 0,
        idRefRaw: Int = 0,
        idActRaw: Int = 0
    ): ByteArray = APTA8Codec.buildBinaryFrame(
        buildA8RealtimePayloadBytes(
            prefixBytes = prefixBytes,
            littleEndian = littleEndian,
            voltageVolts = voltageVolts,
            busCurrentAmps = busCurrentAmps,
            rpm = rpm,
            mosTempC = mosTempC,
            motorTempC = motorTempC,
            phasePeakAmps = phasePeakAmps,
            throttleVolts = throttleVolts,
            gear = gear,
            statusBits = statusBits,
            faultBits = faultBits,
            portBits = portBits,
            iqRefRaw = iqRefRaw,
            iqActRaw = iqActRaw,
            idRefRaw = idRefRaw,
            idActRaw = idActRaw
        )
    )

    fun buildA8RealtimeFrame(
        prefixBytes: ByteArray = byteArrayOf(0x24, 0x01),
        littleEndian: Boolean = false,
        voltageVolts: Double,
        busCurrentAmps: Double,
        rpm: Int,
        mosTempC: Int,
        motorTempC: Int,
        phasePeakAmps: Double,
        throttleVolts: Double = 1.25,
        gear: Int = 2,
        statusBits: Int = 0,
        faultBits: Int = 0,
        portBits: Int = 0,
        iqRefRaw: Int = 0,
        iqActRaw: Int = 0,
        idRefRaw: Int = 0,
        idActRaw: Int = 0,
        appendNewline: Boolean = true
    ): ByteArray {
        val raw = buildA8RealtimePayloadBytes(
            prefixBytes = prefixBytes,
            littleEndian = littleEndian,
            voltageVolts = voltageVolts,
            busCurrentAmps = busCurrentAmps,
            rpm = rpm,
            mosTempC = mosTempC,
            motorTempC = motorTempC,
            phasePeakAmps = phasePeakAmps,
            throttleVolts = throttleVolts,
            gear = gear,
            statusBits = statusBits,
            faultBits = faultBits,
            portBits = portBits,
            iqRefRaw = iqRefRaw,
            iqActRaw = iqActRaw,
            idRefRaw = idRefRaw,
            idActRaw = idActRaw
        )
        val tokens = raw.map { String.format(Locale.US, "%02X", it.toInt() and 0xFF) }
        val line = APTA8Codec.buildFrame(tokens) + (if (appendNewline) "\r\n" else "")
        return line.toByteArray(Charsets.UTF_8)
    }

    private fun encodeSM16(value: Int): Int {
        val mag = min(0x7FFF, abs(value))
        return if (value < 0) (0x8000 or mag) else mag
    }
}
