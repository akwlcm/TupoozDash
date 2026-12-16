// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.controller

import com.zyfzsi.ninebotdash.core.ble.BLEDiscoveredDevice
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Protocol constants for Yanxin (雁鑫 / VIT MCU) BLE motor controllers:
 * - Primary GATT service `FFE0` (`0000FFE0-0000-1000-8000-00805F9B34FB`), typically `FFE1` notify+write.
 * - Wire framing: `0xAA | len | frameIdx | ctrl | payload... | CRC16_MODBUS_LE`
 *   where `len = payload.size + 4`, `totalLen = len + 2`, CRC covers `frame[1 until len]`,
 *   and `ctrl = (protoVer shl 4) or (if (moreFragments) 0x03 else 0x01)`.
 * - Strictly read-only commands (`0x1F`/`0x0F` handshake, `0x01` heartbeat, `0x05` MultiRead, `0x04` Read).
 * - Exact 1:1 Kotlin port of Swift `YanxinControllerDriver.swift`.
 */
object YanxinBLEConstants {
    const val PRIMARY_SERVICE_UUID = "0000FFE0-0000-1000-8000-00805F9B34FB"

    val FALLBACK_SERVICE_UUIDS = listOf(
        "0000FFF0-0000-1000-8000-00805F9B34FB",
        "0000FF00-0000-1000-8000-00805F9B34FB"
    )

    val PREFERRED_NOTIFY_UUIDS = listOf(
        "0000FFE1-0000-1000-8000-00805F9B34FB",
        "0000FFF1-0000-1000-8000-00805F9B34FB",
        "0000FF01-0000-1000-8000-00805F9B34FB"
    )

    val PREFERRED_WRITE_UUIDS = listOf(
        "0000FFE1-0000-1000-8000-00805F9B34FB",
        "0000FFE2-0000-1000-8000-00805F9B34FB",
        "0000FFF2-0000-1000-8000-00805F9B34FB",
        "0000FF02-0000-1000-8000-00805F9B34FB"
    )

    const val HEADER_BYTE = 0xAA
    const val DEVICE_ID = 0x01
    const val TX_PROTOCOL_VERSION = 3
    const val MAX_TX_FRAGMENT_PAYLOAD = 18

    const val CMD_ERROR = 0x00
    const val CMD_HEARTBEAT = 0x01
    const val CMD_READ = 0x04
    const val CMD_MULTI_READ = 0x05
    const val CMD_HANDSHAKE_LEGACY = 0x0F
    const val CMD_HANDSHAKE_MODERN = 0x1F

    const val ERR_CODE_INVALID_ADDR = 2
    const val ERR_CODE_INCOMPATIBLE_HANDSHAKE = 5
    const val ERR_CODE_AUTH_OR_SESSION_REQUIRED = 6

    const val REG_MOTOR_POLE_PAIRS = 9
    const val REG_WHEEL_CIRCUMFERENCE_MM = 16
    const val REG_GEAR_RATIO_RAW = 17
    const val REG_RATED_VOLTAGE = 32
    const val REG_MAX_BUS_CURRENT_RAW = 38
    const val REG_CONTROLLER_MODEL = 63488 // 0xF800
    const val REG_FIRMWARE_VERSION = 63536 // 0xF830

    val AUTO_READ_PARAM_ADDRESSES = intArrayOf(
        REG_MOTOR_POLE_PAIRS,
        REG_WHEEL_CIRCUMFERENCE_MM,
        REG_GEAR_RATIO_RAW,
        REG_RATED_VOLTAGE,
        REG_MAX_BUS_CURRENT_RAW
    )

    const val MANUFACTURER_SIGNATURE_HEX = "564954" // "VIT"

    val CUSTOMER_TAG_MAP = listOf(
        "59585A4E" to 2, // YXZN
        "59584150" to 2, // YXAP
        "59584D56" to 3, // YXMV
        "534B465A" to 4  // SKFZ
    )

    const val ACTIVE_POLL_INTERVAL_SEC = 0.20
    const val IDLE_POLL_INTERVAL_SEC = 0.40
    const val HANDSHAKE_PROBE_TIMEOUT_SEC = 0.55

    val KNOWN_NAME_PREFIXES = listOf(
        "VITMC", "BLE_VIT", "YANXIN", "雁鑫", "YX"
    )

    val EXCLUDED_NAME_KEYWORDS = listOf(
        "NINEBOT", "SEGWAY", "YUANQU", "FARDRIVER", "CONTROLDM",
        "LINGBO", "LBMC", "SUNIU", "速牛", "HW_", "HOBBYWING", "好盈",
        "AUSI", "APT", "ANPEI", "安沛",
        "ANT@", "ANT-", "ANT_", "ANTBLE", "JK-", "JK_", "JBD", "DALY",
        "HBB", "LEDDMX", "LEDLIKE", "YADEA", "YD_", "AIMA", "APPLE", "AIRPOD", "HUAWEI", "HONOR"
    )

    fun sanitizePassword(raw: String): String {
        val sb = StringBuilder(4)
        for (ch in raw) {
            val code = ch.code
            if (code in 33..126) {
                sb.append(ch)
            }
        }
        return if (sb.length == 4) sb.toString() else ""
    }

    fun hasManufacturerSignature(manufacturerDataHex: String?): Boolean {
        val hex = manufacturerDataHex?.trim()?.uppercase() ?: return false
        return hex.isNotEmpty() && hex.contains(MANUFACTURER_SIGNATURE_HEX)
    }

    fun detectCustomerId(manufacturerDataHex: String?): Int? {
        val hex = manufacturerDataHex?.trim()?.uppercase() ?: return null
        if (!hex.contains(MANUFACTURER_SIGNATURE_HEX)) return null
        for ((tagHex, cid) in CUSTOMER_TAG_MAP) {
            if (hex.contains(tagHex)) return cid
        }
        return 0
    }

    fun looksLikeYanxinDeviceName(rawName: String): Boolean {
        val trimmed = rawName.trim()
        if (trimmed.isEmpty() || trimmed.toByteArray(Charsets.UTF_8).size > 16) return false
        val upper = trimmed.uppercase()
        if (EXCLUDED_NAME_KEYWORDS.any { upper.contains(it) }) return false
        if (upper.startsWith("YX") ||
            upper.startsWith("BLE_VIT") ||
            upper.startsWith("YANXIN") ||
            trimmed.startsWith("雁鑫")
        ) {
            return true
        }
        if (upper.startsWith("VITMC")) {
            val suffix = upper.substring(5)
            return suffix.isNotEmpty() && suffix.all { it in '0'..'9' }
        }
        // `[XY]\d+[A-Z]{0,2}(?:[_-].*)?`
        val first = upper[0]
        if (first != 'X' && first != 'Y') return false
        var idx = 1
        var digitCount = 0
        while (idx < upper.length && upper[idx] in '0'..'9') {
            digitCount += 1
            idx += 1
        }
        if (digitCount < 1) return false
        var letterCount = 0
        while (idx < upper.length && upper[idx] in 'A'..'Z') {
            letterCount += 1
            idx += 1
        }
        if (letterCount > 2) return false
        if (idx == upper.length) return true
        val sep = upper[idx]
        return sep == '_' || sep == '-'
    }
}

object YanxinChecksum {
    fun crc16Modbus(bytes: ByteArray, offset: Int = 0, length: Int = bytes.size - offset): Int {
        val end = min(bytes.size, offset + max(0, length))
        if (offset < 0 || offset >= end) return 0xFFFF
        var crc = 0xFFFF
        for (i in offset until end) {
            crc = crc xor (bytes[i].toInt() and 0xFF)
            for (bit in 0 until 8) {
                crc = if ((crc and 1) != 0) {
                    (crc ushr 1) xor 0xA001
                } else {
                    crc ushr 1
                }
            }
        }
        return crc and 0xFFFF
    }

    fun buildFrames(
        payload: ByteArray,
        maxFragmentPayload: Int = YanxinBLEConstants.MAX_TX_FRAGMENT_PAYLOAD,
        protocolVersion: Int = YanxinBLEConstants.TX_PROTOCOL_VERSION
    ): List<ByteArray> {
        if (payload.isEmpty()) return emptyList()
        val chunkLimit = max(1, min(230, maxFragmentPayload))
        val result = ArrayList<ByteArray>()
        var offset = 0
        var frameIdx = 0
        while (offset < payload.size) {
            val remaining = payload.size - offset
            val take = min(remaining, chunkLimit)
            val hasMore = remaining > take
            val ctrl = ((protocolVersion and 0x0F) shl 4) or (if (hasMore) 0x03 else 0x01)
            val frame = ByteArray(take + 6)
            frame[0] = YanxinBLEConstants.HEADER_BYTE.toByte()
            frame[1] = ((take + 4) and 0xFF).toByte()
            frame[2] = (frameIdx and 0xFF).toByte()
            frame[3] = (ctrl and 0xFF).toByte()
            payload.copyInto(frame, destinationOffset = 4, startIndex = offset, endIndex = offset + take)
            val crc = crc16Modbus(frame, offset = 1, length = take + 3)
            frame[take + 4] = (crc and 0xFF).toByte()
            frame[take + 5] = ((crc ushr 8) and 0xFF).toByte()
            result.add(frame)
            offset += take
            frameIdx = (frameIdx + 1) and 0xFF
        }
        return result
    }

    fun buildHandshakeFrame(
        password: String = "",
        customerId: Int = 2,
        commandByte: Int = YanxinBLEConstants.CMD_HANDSHAKE_MODERN
    ): ByteArray {
        val cmd = if (commandByte == YanxinBLEConstants.CMD_HANDSHAKE_LEGACY) {
            YanxinBLEConstants.CMD_HANDSHAKE_LEGACY
        } else {
            YanxinBLEConstants.CMD_HANDSHAKE_MODERN
        }
        val cleanPw = YanxinBLEConstants.sanitizePassword(password)
        val pwBytes = ByteArray(4)
        if (cleanPw.length == 4) {
            for (i in 0 until 4) {
                pwBytes[i] = (cleanPw[i].code and 0xFF).toByte()
            }
        }
        val payload = byteArrayOf(
            YanxinBLEConstants.DEVICE_ID.toByte(),
            cmd.toByte(),
            pwBytes[0], pwBytes[1], pwBytes[2], pwBytes[3],
            ((customerId ushr 8) and 0xFF).toByte(),
            (customerId and 0xFF).toByte()
        )
        return buildFrames(payload)[0]
    }

    fun buildHeartbeatFrame(seq: Int, prevSeq: Int): ByteArray {
        val payload = byteArrayOf(
            YanxinBLEConstants.DEVICE_ID.toByte(),
            YanxinBLEConstants.CMD_HEARTBEAT.toByte(),
            (seq and 0xFF).toByte(),
            (prevSeq and 0xFF).toByte(),
            0, 0, 0, 0
        )
        return buildFrames(payload)[0]
    }

    fun buildReadFrame(address: Int): ByteArray {
        val payload = byteArrayOf(
            YanxinBLEConstants.DEVICE_ID.toByte(),
            YanxinBLEConstants.CMD_READ.toByte(),
            (address and 0xFF).toByte(),
            ((address ushr 8) and 0xFF).toByte(),
            0, 0
        )
        return buildFrames(payload)[0]
    }

    fun buildMultiReadFrame(addresses: IntArray): ByteArray {
        val payload = ByteArray(2 + addresses.size * 2)
        payload[0] = YanxinBLEConstants.DEVICE_ID.toByte()
        payload[1] = YanxinBLEConstants.CMD_MULTI_READ.toByte()
        for (i in addresses.indices) {
            val addr = addresses[i]
            payload[2 + i * 2] = (addr and 0xFF).toByte()
            payload[3 + i * 2] = ((addr ushr 8) and 0xFF).toByte()
        }
        return buildFrames(payload)[0]
    }

    fun isValidWireFrame(frame: ByteArray): Boolean {
        if (frame.size < 6 || (frame[0].toInt() and 0xFF) != YanxinBLEConstants.HEADER_BYTE) {
            return false
        }
        val len = frame[1].toInt() and 0xFF
        if (len < 4 || len > 240 || frame.size != len + 2) {
            return false
        }
        val expected = crc16Modbus(frame, offset = 1, length = len - 1)
        val actual = (frame[len].toInt() and 0xFF) or ((frame[len + 1].toInt() and 0xFF) shl 8)
        return expected == actual
    }
}

class YanxinFrameAccumulator(
    maxBufferBytes: Int = 1024,
    maxReassemblyBytes: Int = 512
) {
    private val cap = max(128, maxBufferBytes)
    private val reassemblyCap = max(128, maxReassemblyBytes)
    private val buffer = ArrayList<Byte>(128)
    private val reassembly = ArrayList<Byte>(64)
    private var expectedFrameIndex: Int = 0

    data class FeedResult(
        val messages: List<ByteArray>,
        val droppedBytes: Int
    )

    fun reset() {
        buffer.clear()
        reassembly.clear()
        expectedFrameIndex = 0
    }

    fun feed(chunk: ByteArray): FeedResult {
        if (chunk.isEmpty()) return FeedResult(emptyList(), 0)
        for (b in chunk) buffer.add(b)
        var dropped = 0
        if (buffer.size > cap) {
            val excess = buffer.size - cap
            buffer.subList(0, excess).clear()
            dropped += excess
        }

        val messages = ArrayList<ByteArray>()
        var i = 0
        while (buffer.size - i >= 6) {
            if ((buffer[i].toInt() and 0xFF) == YanxinBLEConstants.HEADER_BYTE) {
                val len = buffer[i + 1].toInt() and 0xFF
                if (len in 4..240) {
                    val totalLen = len + 2
                    if (buffer.size - i < totalLen) {
                        break
                    }
                    val candidate = ByteArray(totalLen) { buffer[i + it] }
                    if (YanxinChecksum.isValidWireFrame(candidate)) {
                        val frameIdx = candidate[2].toInt() and 0xFF
                        val ctrl = candidate[3].toInt() and 0xFF
                        val moreFragments = ((ctrl ushr 1) and 1) != 0
                        val fragLen = len - 4

                        if (frameIdx == 0) {
                            reassembly.clear()
                            if (!moreFragments) {
                                expectedFrameIndex = 0
                                if (fragLen > 0) {
                                    messages.add(candidate.copyOfRange(4, len))
                                }
                            } else {
                                for (k in 4 until len) reassembly.add(candidate[k])
                                expectedFrameIndex = 1
                            }
                        } else if (frameIdx == expectedFrameIndex && reassembly.isNotEmpty()) {
                            if (reassembly.size + fragLen <= reassemblyCap) {
                                for (k in 4 until len) reassembly.add(candidate[k])
                                expectedFrameIndex = (expectedFrameIndex + 1) and 0xFF
                                if (!moreFragments) {
                                    messages.add(ByteArray(reassembly.size) { reassembly[it] })
                                    reassembly.clear()
                                    expectedFrameIndex = 0
                                }
                            } else {
                                reassembly.clear()
                                expectedFrameIndex = 0
                            }
                        } else {
                            reassembly.clear()
                            expectedFrameIndex = 0
                        }

                        i += totalLen
                        continue
                    }
                }
            }
            dropped += 1
            i += 1
        }

        if (i > 0) {
            buffer.subList(0, i).clear()
        }
        if (buffer.size < 6) {
            val sync = buffer.indexOfFirst { (it.toInt() and 0xFF) == YanxinBLEConstants.HEADER_BYTE }
            if (sync > 0) {
                dropped += sync
                buffer.subList(0, sync).clear()
            } else if (sync < 0 && buffer.isNotEmpty()) {
                dropped += buffer.size
                buffer.clear()
            }
        }
        return FeedResult(messages, dropped)
    }
}

class YanxinControllerDriver : ExternalControllerDriver {
    private sealed class HandshakeProbe {
        data class Handshake(val cmdByte: Int, val customerId: Int) : HandshakeProbe()
        data object LegacyHeartbeat : HandshakeProbe()
    }

    private sealed class MetaReadPhase {
        data object MultiRead : MetaReadPhase()
        data class SingleFallback(val index: Int) : MetaReadPhase()
        data object ReadModel : MetaReadPhase()
        data object ReadFirmware : MetaReadPhase()
        data object Done : MetaReadPhase()
    }

    companion object {
        private val SINGLE_FALLBACK_ORDER = intArrayOf(
            YanxinBLEConstants.REG_WHEEL_CIRCUMFERENCE_MM,
            YanxinBLEConstants.REG_GEAR_RATIO_RAW,
            YanxinBLEConstants.REG_MOTOR_POLE_PAIRS,
            YanxinBLEConstants.REG_RATED_VOLTAGE,
            YanxinBLEConstants.REG_MAX_BUS_CURRENT_RAW
        )

        val BLE_PROFILE = ControllerBLEProfile(
            preferredServiceUUIDs = listOf(YanxinBLEConstants.PRIMARY_SERVICE_UUID),
            fallbackServiceUUIDs = YanxinBLEConstants.FALLBACK_SERVICE_UUIDS,
            preferredNotifyUUIDs = YanxinBLEConstants.PREFERRED_NOTIFY_UUIDS,
            preferredWriteUUIDs = YanxinBLEConstants.PREFERRED_WRITE_UUIDS,
            nameHintPrefixes = YanxinBLEConstants.KNOWN_NAME_PREFIXES,
            skipMtuRequest = false,
            usesRandomAddressPerBoot = true,
            allowAnyNotifyCharacteristicFallback = true
        )

        fun computeSpeed(rawRpm: Int, config: ExternalControllerConfig): Pair<Double, Double> {
            val motorRpm = abs(rawRpm).toDouble()
            val wheelRpm = motorRpm / max(0.2, config.gearRatio)
            val speedKmh = (wheelRpm * config.wheelCircumferenceMeters * 60.0 / 1000.0) * config.speedCalibrationFactor
            return motorRpm to max(0.0, speedKmh)
        }

        private fun mapGear(rawNibble: Int): Int? = when (rawNibble) {
            0 -> 0 // P
            2 -> 1 // 1档
            3 -> 2 // 2档
            4 -> 3 // 3档
            5 -> 4 // S档
            6 -> 6 // R档
            else -> null
        }

        private fun applyRegisterWord(
            address: Int,
            rawWord: Int,
            params: ExternalControllerAutoParams
        ): ExternalControllerAutoParams = when (address) {
            YanxinBLEConstants.REG_MOTOR_POLE_PAIRS ->
                if (rawWord in 2..64) params.copy(motorPolePairs = rawWord) else params
            YanxinBLEConstants.REG_WHEEL_CIRCUMFERENCE_MM -> {
                val meters = rawWord / 1000.0
                if (meters in 0.50..3.00) params.copy(wheelCircumferenceMeters = meters) else params
            }
            YanxinBLEConstants.REG_GEAR_RATIO_RAW -> {
                val ratio = rawWord * 0.0025
                if (ratio in 0.20..20.0) params.copy(gearRatio = ratio) else params
            }
            YanxinBLEConstants.REG_RATED_VOLTAGE -> {
                val volts = rawWord.toDouble()
                if (volts in 24.0..200.0) params.copy(ratedVoltageVolts = volts) else params
            }
            YanxinBLEConstants.REG_MAX_BUS_CURRENT_RAW -> {
                val amps = rawWord * 0.1
                if (amps in 1.0..2000.0) params.copy(maxLineCurrentAmps = amps) else params
            }
            else -> params
        }

        private fun sanitizeASCIIString(bytes: ByteArray, offset: Int, maxLength: Int): String? {
            val end = min(bytes.size, offset + maxLength)
            val sb = StringBuilder()
            for (i in offset until end) {
                val b = bytes[i].toInt() and 0xFF
                if (b == 0) break
                if (b in 0x20..0x7E) sb.append(b.toChar())
            }
            return sb.toString().trim().takeIf { it.isNotEmpty() }
        }

        private fun u16LE(b: ByteArray, offset: Int): Int =
            (b[offset].toInt() and 0xFF) or ((b[offset + 1].toInt() and 0xFF) shl 8)

        private fun u32LE(b: ByteArray, offset: Int): Long =
            (b[offset].toLong() and 0xFFL) or
                ((b[offset + 1].toLong() and 0xFFL) shl 8) or
                ((b[offset + 2].toLong() and 0xFFL) shl 16) or
                ((b[offset + 3].toLong() and 0xFFL) shl 24)
    }

    override val kind: ExternalControllerKind = ExternalControllerKind.YANXIN
    override val bleProfile: ControllerBLEProfile = BLE_PROFILE
    override val preferredTickIntervalSec: Double = 0.1
    override val extraHandshakeGraceSec: Double = 10.0
    override val supportsWriteModeAutoFlip: Boolean = true
    override val minimumWriteModeProbeSec: Double = 6.5

    private val accumulator = YanxinFrameAccumulator()
    private var handshakeCompleted = false
    private var usesLegacyNoHandshake = false
    private var lockedHandshakeCmd = YanxinBLEConstants.CMD_HANDSHAKE_MODERN
    private var lockedCustomerId = 2
    private var hasLockedHandshakeProfile = false
    private var probeIndex = 0
    private var probeAdvanceRequested = false
    private var passwordRejected = false
    private var sessionExpiredNeedsRehandshake = false
    private var needsImmediateHeartbeat = false
    private var heartbeatSeq = 0
    private var hasReceivedHeartbeat = false

    private var metaPhase: MetaReadPhase = MetaReadPhase.MultiRead
    private var metaInFlight = false
    private var metaSentAtUptimeSec = 0.0
    private var metaRetryCount = 0
    private var lastMetaDoneUptimeSec = 0.0
    private var lastDetectedLabel: String? = null

    override fun reset() {
        accumulator.reset()
        handshakeCompleted = false
        usesLegacyNoHandshake = false
        lockedHandshakeCmd = YanxinBLEConstants.CMD_HANDSHAKE_MODERN
        lockedCustomerId = 2
        hasLockedHandshakeProfile = false
        probeIndex = 0
        probeAdvanceRequested = false
        passwordRejected = false
        sessionExpiredNeedsRehandshake = false
        needsImmediateHeartbeat = false
        heartbeatSeq = 0
        hasReceivedHeartbeat = false
        metaPhase = MetaReadPhase.MultiRead
        metaInFlight = false
        metaSentAtUptimeSec = 0.0
        metaRetryCount = 0
        lastMetaDoneUptimeSec = 0.0
        lastDetectedLabel = null
    }

    override fun onWriteModeFlipped(uptimeSec: Double) {
        accumulator.reset()
        handshakeCompleted = false
        usesLegacyNoHandshake = false
        probeIndex = 0
        probeAdvanceRequested = false
        passwordRejected = false
        sessionExpiredNeedsRehandshake = false
        needsImmediateHeartbeat = false
        metaInFlight = false
    }

    override fun matchesDiscoveredDevice(device: BLEDiscoveredDevice): Boolean {
        if (device.isNinebotCandidate) return false
        if (YanxinBLEConstants.hasManufacturerSignature(device.manufacturerDataHex)) return true
        val rawName = if (device.nameSource == BLEDiscoveredDevice.NameSource.PLACEHOLDER) "" else device.name
        return YanxinBLEConstants.looksLikeYanxinDeviceName(rawName)
    }

    override fun recomputeDerivedMetrics(
        current: ExternalControllerTelemetry,
        config: ExternalControllerConfig
    ): ExternalControllerTelemetry {
        var out = current
        val raw = out.rawRpm
        if (raw != null) {
            val (rpm, kmh) = computeSpeed(raw, config)
            out = out.copy(motorRpm = rpm, speedKmh = kmh)
        }
        val v = out.packVoltageVolts
        val a = out.lineCurrentAmps
        if (v != null && a != null) {
            val watts = v * a
            out = out.copy(
                powerWatts = watts,
                peakPowerWatts = max(out.peakPowerWatts, watts),
                peakRegenWatts = min(out.peakRegenWatts, watts)
            )
        }
        return out
    }

    private fun probePlan(config: ExternalControllerConfig): List<HandshakeProbe> {
        val hasPassword = YanxinBLEConstants.sanitizePassword(config.yanxinPassword).isNotEmpty()
        val list = ArrayList<HandshakeProbe>(11)
        list.add(HandshakeProbe.Handshake(YanxinBLEConstants.CMD_HANDSHAKE_MODERN, 2))
        list.add(HandshakeProbe.Handshake(YanxinBLEConstants.CMD_HANDSHAKE_LEGACY, 2))
        if (!hasPassword) {
            list.add(HandshakeProbe.LegacyHeartbeat)
        }
        for (cid in intArrayOf(0, 1, 3, 4)) {
            list.add(HandshakeProbe.Handshake(YanxinBLEConstants.CMD_HANDSHAKE_MODERN, cid))
            list.add(HandshakeProbe.Handshake(YanxinBLEConstants.CMD_HANDSHAKE_LEGACY, cid))
        }
        return list
    }

    private fun nextHeartbeatPacket(): ByteArray {
        val prev = heartbeatSeq
        heartbeatSeq = (heartbeatSeq + 1) and 0xFF
        return YanxinChecksum.buildHeartbeatFrame(seq = heartbeatSeq, prevSeq = prev)
    }

    private fun packetForProbe(probe: HandshakeProbe, config: ExternalControllerConfig): ByteArray =
        when (probe) {
            is HandshakeProbe.Handshake -> YanxinChecksum.buildHandshakeFrame(
                password = config.yanxinPassword,
                customerId = probe.customerId,
                commandByte = probe.cmdByte
            )
            HandshakeProbe.LegacyHeartbeat -> nextHeartbeatPacket()
        }

    override fun initialReadOnlyFrames(config: ExternalControllerConfig): List<ControllerOutboundFrame> {
        probeIndex = 0
        probeAdvanceRequested = false
        passwordRejected = false
        sessionExpiredNeedsRehandshake = false
        val first = probePlan(config).firstOrNull() ?: return emptyList()
        return listOf(ControllerOutboundFrame(packetForProbe(first, config), delayAfterMs = 0))
    }

    override fun makeReadOnlyKeepaliveIfNeeded(
        uptimeSec: Double,
        connectedAtUptimeSec: Double,
        lastValidFrameUptimeSec: Double?,
        lastKeepaliveUptimeSec: Double?
    ): ByteArray? {
        if (lastKeepaliveUptimeSec != null && (uptimeSec - lastKeepaliveUptimeSec) < (YanxinBLEConstants.ACTIVE_POLL_INTERVAL_SEC - 0.01)) {
            return null
        }
        return nextHeartbeatPacket()
    }

    override fun nextReadOnlyFrames(
        uptimeSec: Double,
        connectedAtUptimeSec: Double,
        lastValidFrameUptimeSec: Double?,
        lastWriteUptimeSec: Double?,
        currentTelemetry: ExternalControllerTelemetry,
        config: ExternalControllerConfig
    ): ControllerTickPlan {
        if (sessionExpiredNeedsRehandshake && hasLockedHandshakeProfile) {
            if (lastWriteUptimeSec != null && (uptimeSec - lastWriteUptimeSec) < 0.20) {
                return ControllerTickPlan.NONE
            }
            sessionExpiredNeedsRehandshake = false
            val frame = YanxinChecksum.buildHandshakeFrame(
                password = config.yanxinPassword,
                customerId = lockedCustomerId,
                commandByte = lockedHandshakeCmd
            )
            return ControllerTickPlan(frames = listOf(ControllerOutboundFrame(frame, delayAfterMs = 0)))
        }

        if (!handshakeCompleted) {
            if (passwordRejected) {
                if (lastWriteUptimeSec != null && (uptimeSec - lastWriteUptimeSec) < 2.5) {
                    return ControllerTickPlan.NONE
                }
                val frame = YanxinChecksum.buildHandshakeFrame(
                    password = config.yanxinPassword,
                    customerId = lockedCustomerId,
                    commandByte = lockedHandshakeCmd
                )
                return ControllerTickPlan(frames = listOf(ControllerOutboundFrame(frame, delayAfterMs = 0)))
            }

            val probes = probePlan(config)
            if (probes.isEmpty()) return ControllerTickPlan.NONE
            val refUptime = lastWriteUptimeSec ?: connectedAtUptimeSec
            val shouldAdvance = probeAdvanceRequested ||
                (refUptime > 0.0 && (uptimeSec - refUptime) >= YanxinBLEConstants.HANDSHAKE_PROBE_TIMEOUT_SEC)
            if (!shouldAdvance) return ControllerTickPlan.NONE
            probeAdvanceRequested = false
            probeIndex = (probeIndex + 1) % probes.size
            val nextProbe = probes[probeIndex]
            return ControllerTickPlan(
                frames = listOf(ControllerOutboundFrame(packetForProbe(nextProbe, config), delayAfterMs = 0))
            )
        }

        if (needsImmediateHeartbeat) {
            needsImmediateHeartbeat = false
            return ControllerTickPlan(frames = listOf(ControllerOutboundFrame(nextHeartbeatPacket(), delayAfterMs = 0)))
        }

        if (metaInFlight && (uptimeSec - metaSentAtUptimeSec) >= 0.90) {
            metaInFlight = false
            if (metaRetryCount < 1) {
                metaRetryCount += 1
            } else {
                advanceMetaPhaseAfterFailure()
            }
        }

        val lowSpeed = (lastValidFrameUptimeSec != null) && ((currentTelemetry.speedKmh ?: 0.0) < 3.0)
        val pollInterval = if (lowSpeed) YanxinBLEConstants.IDLE_POLL_INTERVAL_SEC else YanxinBLEConstants.ACTIVE_POLL_INTERVAL_SEC
        val sinceLastWrite = if (lastWriteUptimeSec != null) (uptimeSec - lastWriteUptimeSec) else pollInterval
        val heartbeatDue = sinceLastWrite >= (pollInterval - 0.015)

        val canSendMeta = hasReceivedHeartbeat && !metaInFlight && metaPhase != MetaReadPhase.Done
        if (canSendMeta && !heartbeatDue && sinceLastWrite >= 0.09 && (uptimeSec - lastMetaDoneUptimeSec) >= 0.12) {
            val metaPacket = makeCurrentMetaPacket()
            if (metaPacket != null) {
                metaInFlight = true
                metaSentAtUptimeSec = uptimeSec
                return ControllerTickPlan(frames = listOf(ControllerOutboundFrame(metaPacket, delayAfterMs = 0)))
            }
        }

        if (!heartbeatDue) return ControllerTickPlan.NONE
        val hb = nextHeartbeatPacket()
        if (canSendMeta && (uptimeSec - lastMetaDoneUptimeSec) >= 0.35) {
            val metaPacket = makeCurrentMetaPacket()
            if (metaPacket != null) {
                metaInFlight = true
                metaSentAtUptimeSec = uptimeSec
                return ControllerTickPlan(
                    frames = listOf(
                        ControllerOutboundFrame(hb, delayAfterMs = 80),
                        ControllerOutboundFrame(metaPacket, delayAfterMs = 0)
                    )
                )
            }
        }
        return ControllerTickPlan(frames = listOf(ControllerOutboundFrame(hb, delayAfterMs = 0)))
    }

    private fun makeCurrentMetaPacket(): ByteArray? = when (val phase = metaPhase) {
        MetaReadPhase.MultiRead -> YanxinChecksum.buildMultiReadFrame(YanxinBLEConstants.AUTO_READ_PARAM_ADDRESSES)
        is MetaReadPhase.SingleFallback ->
            if (phase.index in SINGLE_FALLBACK_ORDER.indices) {
                YanxinChecksum.buildReadFrame(SINGLE_FALLBACK_ORDER[phase.index])
            } else null
        MetaReadPhase.ReadModel -> YanxinChecksum.buildReadFrame(YanxinBLEConstants.REG_CONTROLLER_MODEL)
        MetaReadPhase.ReadFirmware -> YanxinChecksum.buildReadFrame(YanxinBLEConstants.REG_FIRMWARE_VERSION)
        MetaReadPhase.Done -> null
    }

    private fun advanceMetaPhaseAfterSuccess(uptimeSec: Double) {
        metaInFlight = false
        metaRetryCount = 0
        lastMetaDoneUptimeSec = uptimeSec
        metaPhase = when (val phase = metaPhase) {
            MetaReadPhase.MultiRead -> MetaReadPhase.ReadModel
            is MetaReadPhase.SingleFallback ->
                if (phase.index + 1 < SINGLE_FALLBACK_ORDER.size) {
                    MetaReadPhase.SingleFallback(phase.index + 1)
                } else {
                    MetaReadPhase.ReadModel
                }
            MetaReadPhase.ReadModel -> MetaReadPhase.ReadFirmware
            MetaReadPhase.ReadFirmware, MetaReadPhase.Done -> MetaReadPhase.Done
        }
    }

    private fun advanceMetaPhaseAfterFailure() {
        metaInFlight = false
        metaRetryCount = 0
        metaPhase = when (val phase = metaPhase) {
            MetaReadPhase.MultiRead -> MetaReadPhase.SingleFallback(0)
            is MetaReadPhase.SingleFallback ->
                if (phase.index + 1 < SINGLE_FALLBACK_ORDER.size) {
                    MetaReadPhase.SingleFallback(phase.index + 1)
                } else {
                    MetaReadPhase.ReadModel
                }
            MetaReadPhase.ReadModel -> MetaReadPhase.ReadFirmware
            MetaReadPhase.ReadFirmware, MetaReadPhase.Done -> MetaReadPhase.Done
        }
    }

    override fun ingestNotification(
        chunk: ByteArray,
        current: ExternalControllerTelemetry,
        config: ExternalControllerConfig,
        nowMs: Long,
        uptimeSec: Double
    ): ControllerDecodeResult {
        val feed = accumulator.feed(chunk)
        if (feed.messages.isEmpty()) {
            return ControllerDecodeResult(telemetry = current, validFrames = 0, droppedBytes = feed.droppedBytes)
        }

        var tel = current
        var validCount = 0
        var speedUpdated = false
        var telUpdated = false
        var autoUpdated = false
        var activeProtoLabel: String? = null
        var diagMsg: String? = null

        for (msg in feed.messages) {
            if (msg.size < 2) continue
            val cmd = msg[1].toInt() and 0xFF

            when (cmd) {
                YanxinBLEConstants.CMD_ERROR -> {
                    if (msg.size < 8) continue
                    validCount += 1
                    val errCmdLow = msg[2].toInt() and 0x0F
                    val errCode = msg[3].toInt() and 0xFF
                    if (errCmdLow == YanxinBLEConstants.CMD_HANDSHAKE_LEGACY) {
                        val probes = probePlan(config)
                        val curProbe = probes.getOrNull(probeIndex)
                        if (errCode == YanxinBLEConstants.ERR_CODE_AUTH_OR_SESSION_REQUIRED) {
                            if (curProbe is HandshakeProbe.Handshake) {
                                lockedHandshakeCmd = curProbe.cmdByte
                                lockedCustomerId = curProbe.customerId
                                hasLockedHandshakeProfile = true
                            }
                            if (!passwordRejected) {
                                passwordRejected = true
                                val hasPw = YanxinBLEConstants.sanitizePassword(config.yanxinPassword).isNotEmpty()
                                diagMsg = if (hasPw) {
                                    "雁鑫控制器 4 位连接密码错误，请核对后重试"
                                } else {
                                    "雁鑫控制器已启用连接密码，请在「外接控制器」设置中填写 4 位密码"
                                }
                            }
                        } else if (errCode == YanxinBLEConstants.ERR_CODE_INCOMPATIBLE_HANDSHAKE) {
                            probeAdvanceRequested = true
                        }
                    } else if (errCode == YanxinBLEConstants.ERR_CODE_AUTH_OR_SESSION_REQUIRED) {
                        if (handshakeCompleted && !usesLegacyNoHandshake) {
                            handshakeCompleted = false
                            sessionExpiredNeedsRehandshake = true
                            metaInFlight = false
                            diagMsg = "雁鑫控制器会话已过期，正在自动重新握手…"
                        }
                    } else if (metaInFlight && (errCmdLow == YanxinBLEConstants.CMD_MULTI_READ || errCmdLow == YanxinBLEConstants.CMD_READ)) {
                        advanceMetaPhaseAfterFailure()
                    }
                }

                YanxinBLEConstants.CMD_HANDSHAKE_LEGACY,
                YanxinBLEConstants.CMD_HANDSHAKE_MODERN -> {
                    if (msg.size < 8) continue
                    validCount += 1
                    if (!handshakeCompleted) {
                        val probes = probePlan(config)
                        val curProbe = probes.getOrNull(probeIndex)
                        if (!hasLockedHandshakeProfile && curProbe is HandshakeProbe.Handshake) {
                            lockedHandshakeCmd = curProbe.cmdByte
                            lockedCustomerId = curProbe.customerId
                            hasLockedHandshakeProfile = true
                        }
                        handshakeCompleted = true
                        usesLegacyNoHandshake = false
                        passwordRejected = false
                        sessionExpiredNeedsRehandshake = false
                        needsImmediateHeartbeat = true
                        val label = if (lockedHandshakeCmd == YanxinBLEConstants.CMD_HANDSHAKE_LEGACY) {
                            "雁鑫(VIT 旧握手)"
                        } else {
                            "雁鑫(VIT 协议)"
                        }
                        activeProtoLabel = label
                        tel = tel.copy(detectedProtocolLabel = label)
                        if (lastDetectedLabel != label) {
                            lastDetectedLabel = label
                            diagMsg = "雁鑫控制器握手成功（$label），正在读取实时数据…"
                        }
                    }
                }

                YanxinBLEConstants.CMD_HEARTBEAT -> {
                    if (msg.size < 32) continue
                    val busVoltage = u16LE(msg, 8) * 0.1
                    var busCurrent = u16LE(msg, 10) * 0.1 - 1500.0
                    val rawRpm = u16LE(msg, 12) - 20000
                    var phaseCurrent = u16LE(msg, 14) * 0.1 - 3000.0
                    val mosTemp = u16LE(msg, 18) * 0.1 - 60.0
                    val motorTemp = u16LE(msg, 20) * 0.1 - 60.0
                    val runState = u32LE(msg, 24)
                    val chipIoState = u32LE(msg, 28)

                    if (((chipIoState ushr 22) and 1L) == 0L) {
                        busCurrent = 0.0
                        phaseCurrent = 0.0
                    }

                    if (busVoltage !in 10.0..320.0 ||
                        abs(busCurrent) > 1500.0 ||
                        abs(rawRpm) > 25_000
                    ) {
                        continue
                    }

                    validCount += 1
                    if (!handshakeCompleted) {
                        handshakeCompleted = true
                        usesLegacyNoHandshake = true
                        passwordRejected = false
                        sessionExpiredNeedsRehandshake = false
                    }
                    hasReceivedHeartbeat = true

                    val label = when {
                        usesLegacyNoHandshake -> "雁鑫(VIT 免握手)"
                        lockedHandshakeCmd == YanxinBLEConstants.CMD_HANDSHAKE_LEGACY -> "雁鑫(VIT 旧握手)"
                        else -> "雁鑫(VIT 协议)"
                    }
                    activeProtoLabel = label
                    if (lastDetectedLabel != label) {
                        lastDetectedLabel = label
                        if (diagMsg == null) {
                            diagMsg = "雁鑫协议已锁定：$label"
                        }
                    }

                    val watts = busVoltage * busCurrent
                    val absPhase = abs(phaseCurrent)
                    val (rpm, kmh) = computeSpeed(rawRpm, config)

                    val runW1 = (runState and 0xFFFFL).toInt()
                    val runW2 = ((runState ushr 16) and 0xFFFFL).toInt()
                    val brakeActive = ((runW1 and (1 shl 7)) != 0) || ((runW2 and (1 shl 15)) != 0)
                    val gear = mapGear(runW1 and 0x0F)

                    val fault32 = u32LE(msg, 4)
                    val faultLo = (fault32 and 0xFFFFL).toInt()
                    val foldedFault = if ((fault32 ushr 16) != 0L) (faultLo or 0x8000) else faultLo

                    tel = tel.copy(
                        speedKmh = kmh,
                        motorRpm = rpm,
                        rawRpm = rawRpm,
                        powerWatts = watts,
                        peakPowerWatts = max(tel.peakPowerWatts, watts),
                        peakRegenWatts = min(tel.peakRegenWatts, watts),
                        packVoltageVolts = busVoltage,
                        lineCurrentAmps = busCurrent,
                        phaseACurrentAmps = if (absPhase <= 3200.0) absPhase else null,
                        controllerTempC = if (mosTemp in -40.0..180.0) mosTemp.roundToInt() else null,
                        motorTempC = if (motorTemp in -40.0..220.0) motorTemp.roundToInt() else null,
                        gear = gear,
                        brakeActive = brakeActive,
                        faultFlags = foldedFault,
                        lastSpeedUpdatedMs = nowMs,
                        lastSpeedUpdatedUptimeSec = uptimeSec,
                        lastUpdatedMs = nowMs,
                        detectedProtocolLabel = label
                    )
                    speedUpdated = true
                    telUpdated = true
                }

                YanxinBLEConstants.CMD_MULTI_READ -> {
                    if (msg.size < 4) continue
                    validCount += 1
                    val count = (msg.size - 2) / 2
                    if (metaPhase == MetaReadPhase.MultiRead && count == YanxinBLEConstants.AUTO_READ_PARAM_ADDRESSES.size) {
                        var patch = ExternalControllerAutoParams()
                        for (idx in 0 until count) {
                            val word = u16LE(msg, 2 + idx * 2)
                            patch = applyRegisterWord(YanxinBLEConstants.AUTO_READ_PARAM_ADDRESSES[idx], word, patch)
                        }
                        val merged = tel.autoParams.merged(patch)
                        if (merged != tel.autoParams) {
                            tel = tel.copy(autoParams = merged)
                            autoUpdated = true
                        }
                        advanceMetaPhaseAfterSuccess(uptimeSec)
                    }
                }

                YanxinBLEConstants.CMD_READ -> {
                    if (msg.size < 6) continue
                    validCount += 1
                    val addr = u16LE(msg, 2)
                    var patch = ExternalControllerAutoParams()
                    when (addr) {
                        YanxinBLEConstants.REG_CONTROLLER_MODEL -> {
                            sanitizeASCIIString(msg, 4, 32)?.let { patch = patch.copy(controllerModel = it) }
                            if (metaPhase == MetaReadPhase.ReadModel) advanceMetaPhaseAfterSuccess(uptimeSec)
                        }
                        YanxinBLEConstants.REG_FIRMWARE_VERSION -> {
                            sanitizeASCIIString(msg, 4, 32)?.let { patch = patch.copy(firmwareVersion = it) }
                            if (metaPhase == MetaReadPhase.ReadFirmware) advanceMetaPhaseAfterSuccess(uptimeSec)
                        }
                        else -> {
                            val word = u16LE(msg, 4)
                            patch = applyRegisterWord(addr, word, patch)
                            val phase = metaPhase
                            if (phase is MetaReadPhase.SingleFallback &&
                                phase.index in SINGLE_FALLBACK_ORDER.indices &&
                                SINGLE_FALLBACK_ORDER[phase.index] == addr
                            ) {
                                advanceMetaPhaseAfterSuccess(uptimeSec)
                            }
                        }
                    }
                    val merged = tel.autoParams.merged(patch)
                    if (merged != tel.autoParams) {
                        tel = tel.copy(autoParams = merged)
                        autoUpdated = true
                    }
                }
            }
        }

        return ControllerDecodeResult(
            telemetry = tel,
            validFrames = validCount,
            droppedBytes = feed.droppedBytes,
            speedUpdated = speedUpdated,
            telemetryUpdated = telUpdated,
            autoParamsUpdated = autoUpdated,
            protocolLabel = activeProtoLabel,
            diagnosticMessage = diagMsg
        )
    }
}

object MockYanxinFrameBuilder {
    fun wrapMessage(
        message: ByteArray,
        maxFragmentPayload: Int = 18,
        protocolVersion: Int = 3
    ): List<ByteArray> = YanxinChecksum.buildFrames(message, maxFragmentPayload, protocolVersion)

    fun handshakeReply(commandByte: Int = YanxinBLEConstants.CMD_HANDSHAKE_MODERN): ByteArray {
        val msg = byteArrayOf(YanxinBLEConstants.DEVICE_ID.toByte(), commandByte.toByte(), 1, 0, 0, 0, 0, 0)
        return wrapMessage(msg)[0]
    }

    fun errorReply(errCmd: Int, errCode: Int, errMsg: Long = 0L): ByteArray {
        val msg = byteArrayOf(
            YanxinBLEConstants.DEVICE_ID.toByte(),
            YanxinBLEConstants.CMD_ERROR.toByte(),
            (errCmd and 0xFF).toByte(),
            (errCode and 0xFF).toByte(),
            (errMsg and 0xFFL).toByte(),
            ((errMsg ushr 8) and 0xFFL).toByte(),
            ((errMsg ushr 16) and 0xFFL).toByte(),
            ((errMsg ushr 24) and 0xFFL).toByte()
        )
        return wrapMessage(msg)[0]
    }

    fun heartbeatReply(
        busVoltageVolts: Double,
        busCurrentAmps: Double,
        motorSpeedRpm: Int,
        phaseCurrentAmps: Double = 0.0,
        fwCurrentAmps: Double = 0.0,
        mosTempC: Double = 32.0,
        motorTempC: Double = 45.0,
        throttleVolts: Double = 1.2,
        gearRaw: Int = 4,
        brakeActive: Boolean = false,
        hardBrake: Boolean = false,
        powerStageEnabled: Boolean = true,
        faultState32: Long = 0L,
        power15vVolts: Double = 14.2,
        boostTimeSec: Int = 0,
        maxFragmentPayload: Int = 18
    ): List<ByteArray> {
        val msg = ByteArray(40)
        msg[0] = YanxinBLEConstants.DEVICE_ID.toByte()
        msg[1] = YanxinBLEConstants.CMD_HEARTBEAT.toByte()
        putU32LE(msg, 4, faultState32)
        putU16LE(msg, 8, (busVoltageVolts * 10.0).roundToInt().coerceIn(0, 65535))
        putU16LE(msg, 10, ((busCurrentAmps + 1500.0) * 10.0).roundToInt().coerceIn(0, 65535))
        putU16LE(msg, 12, (motorSpeedRpm + 20000).coerceIn(0, 65535))
        putU16LE(msg, 14, ((phaseCurrentAmps + 3000.0) * 10.0).roundToInt().coerceIn(0, 65535))
        putU16LE(msg, 16, ((fwCurrentAmps + 3000.0) * 10.0).roundToInt().coerceIn(0, 65535))
        putU16LE(msg, 18, ((mosTempC + 60.0) * 10.0).roundToInt().coerceIn(0, 65535))
        putU16LE(msg, 20, ((motorTempC + 60.0) * 10.0).roundToInt().coerceIn(0, 65535))
        putU16LE(msg, 22, (throttleVolts * 100.0).roundToInt().coerceIn(0, 65535))
        var runW1 = gearRaw and 0x0F
        if (brakeActive) runW1 = runW1 or (1 shl 7)
        var runW2 = 0
        if (hardBrake) runW2 = runW2 or (1 shl 15)
        putU32LE(msg, 24, (runW1.toLong() and 0xFFFFL) or ((runW2.toLong() and 0xFFFFL) shl 16))
        putU32LE(msg, 28, if (powerStageEnabled) (1L shl 22) else 0L)
        putU16LE(msg, 36, (power15vVolts * 100.0).roundToInt().coerceIn(-32768, 32767) and 0xFFFF)
        putU16LE(msg, 38, boostTimeSec.coerceIn(-32768, 32767) and 0xFFFF)
        return wrapMessage(msg, maxFragmentPayload)
    }

    fun multiReadReply(values: IntArray, maxFragmentPayload: Int = 18): List<ByteArray> {
        val msg = ByteArray(2 + values.size * 2)
        msg[0] = YanxinBLEConstants.DEVICE_ID.toByte()
        msg[1] = YanxinBLEConstants.CMD_MULTI_READ.toByte()
        for (i in values.indices) {
            putU16LE(msg, 2 + i * 2, values[i] and 0xFFFF)
        }
        return wrapMessage(msg, maxFragmentPayload)
    }

    fun readWordReply(address: Int, value: Int): ByteArray {
        val msg = ByteArray(6)
        msg[0] = YanxinBLEConstants.DEVICE_ID.toByte()
        msg[1] = YanxinBLEConstants.CMD_READ.toByte()
        putU16LE(msg, 2, address and 0xFFFF)
        putU16LE(msg, 4, value and 0xFFFF)
        return wrapMessage(msg)[0]
    }

    fun readStringReply(address: Int, text: String, maxFragmentPayload: Int = 18): List<ByteArray> {
        val utf8 = text.toByteArray(Charsets.UTF_8).take(32)
        val msg = ByteArray(4 + utf8.size + 1)
        msg[0] = YanxinBLEConstants.DEVICE_ID.toByte()
        msg[1] = YanxinBLEConstants.CMD_READ.toByte()
        putU16LE(msg, 2, address and 0xFFFF)
        for (i in utf8.indices) msg[4 + i] = utf8[i]
        msg[4 + utf8.size] = 0
        return wrapMessage(msg, maxFragmentPayload)
    }

    private fun putU16LE(buf: ByteArray, offset: Int, value: Int) {
        buf[offset] = (value and 0xFF).toByte()
        buf[offset + 1] = ((value ushr 8) and 0xFF).toByte()
    }

    private fun putU32LE(buf: ByteArray, offset: Int, value: Long) {
        buf[offset] = (value and 0xFFL).toByte()
        buf[offset + 1] = ((value ushr 8) and 0xFFL).toByte()
        buf[offset + 2] = ((value ushr 16) and 0xFFL).toByte()
        buf[offset + 3] = ((value ushr 24) and 0xFFL).toByte()
    }
}
