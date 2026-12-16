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
 * Protocol constants for AUSI (Yucheng Tech / 玉铖科技) BLE motor controllers:
 * `AA | LEN | SEQ | TYPE(0x31/0x33) | payload... | CRC16/MODBUS(LE)`
 * Exact 1:1 Kotlin port of Swift `AUSIControllerDriver.swift`.
 */
object AUSIBLEConstants {
    const val PRIMARY_SERVICE_UUID = "0000FFE0-0000-1000-8000-00805F9B34FB"

    /** Fallback pass-through GATT services; explicitly excludes Ninebot's Nordic UART (`6E400001`). */
    val FALLBACK_SERVICE_UUIDS = listOf(
        "0000FFF0-0000-1000-8000-00805F9B34FB",
        "FE400001-B5A3-F393-E0A9-E50E24DCCA9E",
        "0000FF00-0000-1000-8000-00805F9B34FB"
    )

    val PREFERRED_NOTIFY_UUIDS = listOf(
        "0000FFE1-0000-1000-8000-00805F9B34FB",
        "0000FFE2-0000-1000-8000-00805F9B34FB",
        "0000FFF1-0000-1000-8000-00805F9B34FB",
        "FE400003-B5A3-F393-E0A9-E50E24DCCA9E",
        "0000FF01-0000-1000-8000-00805F9B34FB"
    )

    val PREFERRED_WRITE_UUIDS = listOf(
        "0000FFE2-0000-1000-8000-00805F9B34FB",
        "0000FFE1-0000-1000-8000-00805F9B34FB",
        "0000FFF2-0000-1000-8000-00805F9B34FB",
        "FE400002-B5A3-F393-E0A9-E50E24DCCA9E",
        "0000FF02-0000-1000-8000-00805F9B34FB"
    )

    const val FRAME_MAGIC = 0xAA
    const val TYPE_SINGLE_OR_LAST = 0x31
    const val TYPE_MORE_FRAGMENTS = 0x33
    const val MAX_CHUNK_PAYLOAD_BYTES = 18
    const val MIN_REALTIME_PAYLOAD_BYTES = 40

    const val HANDSHAKE_QUIET_WINDOW_SEC = 0.20
    const val HEARTBEAT_INTERVAL_SEC = 0.12

    /** Strictly read-only session handshake (`AA 0C 00 31 01 1F 01 41 55 02 00 07 83 38`, ASCII `"AU"`). */
    val HANDSHAKE_PACKET = byteArrayOf(
        0xAA.toByte(), 0x0C, 0x00, 0x31,
        0x01, 0x1F, 0x01, 0x41, 0x55, 0x02, 0x00, 0x07,
        0x83.toByte(), 0x38
    )

    /** Zero-seq reference heartbeat (`AA 0C 00 31 01 01 00 00 00 00 00 00 B1 29`). */
    val ZERO_SEQ_HEARTBEAT_PACKET = byteArrayOf(
        0xAA.toByte(), 0x0C, 0x00, 0x31,
        0x01, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0xB1.toByte(), 0x29
    )

    val KNOWN_NAME_KEYWORDS = listOf("AUSI", "AI-", "AI_")

    val EXCLUDED_NAME_KEYWORDS = listOf(
        "NINEBOT", "SEGWAY", "YUANQU", "FARDRIVER", "CONTROLDM",
        "LINGBO", "LBMC", "SUNIU", "速牛", "HW_", "HOBBYWING", "好盈", "APT", "ANPEI", "安沛",
        "ANT@", "ANT-", "ANT_", "ANTBLE", "JK-", "JK_", "JBD", "DALY",
        "HBB", "LEDDMX", "LEDLIKE", "AIMA", "YADEA", "AIRPOD", "AIRTAG", "APPLE"
    )
}

object AUSIChecksum {
    /** Standard reflected CRC-16/MODBUS (`init = 0xFFFF`, `poly = 0xA001`, no final XOR). */
    fun crc16Modbus(bytes: ByteArray, offset: Int = 0, length: Int = bytes.size - offset): Int {
        var crc = 0xFFFF
        val end = min(bytes.size, offset + max(0, length))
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

    /** Splits an application payload into `<= 18`-byte AUSI wire frames (`0x33` continuation, `0x31` final). */
    fun buildFrames(payload: ByteArray): List<ByteArray> {
        if (payload.isEmpty()) {
            val body = byteArrayOf(4, 0, AUSIBLEConstants.TYPE_SINGLE_OR_LAST.toByte())
            val crc = crc16Modbus(body)
            return listOf(
                byteArrayOf(
                    AUSIBLEConstants.FRAME_MAGIC.toByte(),
                    body[0], body[1], body[2],
                    (crc and 0xFF).toByte(),
                    ((crc ushr 8) and 0xFF).toByte()
                )
            )
        }

        val out = ArrayList<ByteArray>()
        var offset = 0
        var seq = 0
        while (offset < payload.size) {
            val remaining = payload.size - offset
            val take = min(remaining, AUSIBLEConstants.MAX_CHUNK_PAYLOAD_BYTES)
            val frameType = if (remaining > AUSIBLEConstants.MAX_CHUNK_PAYLOAD_BYTES) {
                AUSIBLEConstants.TYPE_MORE_FRAGMENTS
            } else {
                AUSIBLEConstants.TYPE_SINGLE_OR_LAST
            }
            val raw = ByteArray(take + 6)
            raw[0] = AUSIBLEConstants.FRAME_MAGIC.toByte()
            raw[1] = ((take + 4) and 0xFF).toByte()
            raw[2] = (seq and 0xFF).toByte()
            raw[3] = (frameType and 0xFF).toByte()
            System.arraycopy(payload, offset, raw, 4, take)
            val crc = crc16Modbus(raw, offset = 1, length = take + 3)
            raw[take + 4] = (crc and 0xFF).toByte()
            raw[take + 5] = ((crc ushr 8) and 0xFF).toByte()
            out.add(raw)
            offset += take
            seq = (seq + 1) and 0xFF
        }
        return out
    }

    /** Builds a strictly read-only AUSI realtime heartbeat/poll packet (`[0x01, 0x01, seq, ack, 0, 0, 0, 0]`). */
    fun makeHeartbeatPacket(seq: Int, ack: Int): ByteArray =
        buildFrames(
            byteArrayOf(
                0x01, 0x01,
                (seq and 0xFF).toByte(),
                (ack and 0xFF).toByte(),
                0x00, 0x00, 0x00, 0x00
            )
        )[0]

    fun isValidFrame(frame: ByteArray): Boolean {
        if (frame.size < 6 || (frame[0].toInt() and 0xFF) != AUSIBLEConstants.FRAME_MAGIC) return false
        val len = frame[1].toInt() and 0xFF
        if (len !in 4..72 || frame.size != len + 2) return false
        val expected = crc16Modbus(frame, offset = 1, length = len - 1)
        val actual = (frame[len].toInt() and 0xFF) or ((frame[len + 1].toInt() and 0xFF) shl 8)
        return expected == actual
    }
}

class AUSIFrameAccumulator(
    private val maxBufferBytes: Int = 2048,
    private val maxPendingBytes: Int = 512
) {
    data class FeedResult(
        val packets: List<ByteArray>,
        val validFrames: Int,
        val droppedBytes: Int
    )

    private var buffer = ByteArray(0)
    private val pending = ByteArrayOutputStream()
    private var expectSeq = 0

    fun reset() {
        buffer = ByteArray(0)
        pending.reset()
        expectSeq = 0
    }

    fun feed(chunk: ByteArray): FeedResult {
        if (chunk.isEmpty()) return FeedResult(emptyList(), 0, 0)

        var dropped = 0
        val merged = ByteArray(buffer.size + chunk.size)
        System.arraycopy(buffer, 0, merged, 0, buffer.size)
        System.arraycopy(chunk, 0, merged, buffer.size, chunk.size)
        buffer = if (merged.size > maxBufferBytes) {
            val excess = merged.size - maxBufferBytes
            dropped += excess
            pending.reset()
            expectSeq = 0
            merged.copyOfRange(excess, merged.size)
        } else {
            merged
        }

        val packets = ArrayList<ByteArray>()
        var validFrames = 0
        var i = 0

        while (buffer.size - i >= 6) {
            if ((buffer[i].toInt() and 0xFF) == AUSIBLEConstants.FRAME_MAGIC) {
                val len = buffer[i + 1].toInt() and 0xFF
                if (len in 4..72) {
                    val totalLen = len + 2
                    if (buffer.size - i < totalLen) {
                        break // Wait for remaining bytes
                    }
                    val candidate = buffer.copyOfRange(i, i + totalLen)
                    if (AUSIChecksum.isValidFrame(candidate)) {
                        validFrames += 1
                        val seq = candidate[2].toInt() and 0xFF
                        val frameType = candidate[3].toInt() and 0xFF
                        val more = (frameType and 0x02) != 0
                        val frag = candidate.copyOfRange(4, len)

                        if (seq == 0) {
                            pending.reset()
                            if (more) {
                                pending.write(frag)
                                expectSeq = 1
                            } else {
                                expectSeq = 0
                                packets.add(frag)
                            }
                        } else if (seq == expectSeq && pending.size() > 0) {
                            pending.write(frag)
                            if (pending.size() > maxPendingBytes) {
                                pending.reset()
                                expectSeq = 0
                            } else if (more) {
                                expectSeq = (seq + 1) and 0xFF
                            } else {
                                packets.add(pending.toByteArray())
                                pending.reset()
                                expectSeq = 0
                            }
                        } else {
                            pending.reset()
                            expectSeq = 0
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
            buffer = buffer.copyOfRange(i, buffer.size)
        }
        if (buffer.size < 6) {
            val syncIdx = buffer.indexOfFirst { (it.toInt() and 0xFF) == AUSIBLEConstants.FRAME_MAGIC }
            if (syncIdx > 0) {
                dropped += syncIdx
                buffer = buffer.copyOfRange(syncIdx, buffer.size)
            } else if (syncIdx < 0 && buffer.isNotEmpty()) {
                dropped += buffer.size
                buffer = ByteArray(0)
            }
        }

        return FeedResult(packets, validFrames, dropped)
    }
}

class AUSIControllerDriver : ExternalControllerDriver {
    override val kind: ExternalControllerKind = ExternalControllerKind.AUSI
    override val preferredTickIntervalSec: Double = 0.04
    override val extraHandshakeGraceSec: Double = 3.0
    override val supportsWriteModeAutoFlip: Boolean = true

    companion object {
        val BLE_PROFILE = ControllerBLEProfile(
            preferredServiceUUIDs = listOf(AUSIBLEConstants.PRIMARY_SERVICE_UUID),
            fallbackServiceUUIDs = AUSIBLEConstants.FALLBACK_SERVICE_UUIDS,
            preferredNotifyUUIDs = AUSIBLEConstants.PREFERRED_NOTIFY_UUIDS,
            preferredWriteUUIDs = AUSIBLEConstants.PREFERRED_WRITE_UUIDS,
            nameHintPrefixes = AUSIBLEConstants.KNOWN_NAME_KEYWORDS,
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

        fun looksLikeAUSIBrand(deviceName: String): Boolean {
            val trimmed = deviceName.trim()
            if (trimmed.isEmpty()) return false
            if (APTControllerDriver.looksLikeAPTBrand(trimmed)) return false
            val upper = trimmed.uppercase(Locale.US)
            if (AUSIBLEConstants.EXCLUDED_NAME_KEYWORDS.any { upper.contains(it) }) return false
            if (upper.contains("AUSI")) return true
            val first = alphanumericTokens(upper).firstOrNull() ?: return false
            if (first == "AI") return true
            if (first.startsWith("AI") && first.length >= 3 && first[2].isDigit()) return true
            return false
        }

        fun computeSpeed(rawRpm: Int, config: ExternalControllerConfig): Pair<Double, Double> {
            val motorRpm = abs(rawRpm).toDouble()
            val wheelRpm = motorRpm / max(0.2, config.gearRatio)
            val speedKmh = (wheelRpm * config.wheelCircumferenceMeters * 60.0 / 1000.0) * config.speedCalibrationFactor
            return motorRpm to max(0.0, speedKmh)
        }
    }

    override val bleProfile: ControllerBLEProfile = BLE_PROFILE

    private val accumulator = AUSIFrameAccumulator()
    private var heartbeatSeq = 0
    private var handshakeSentUptimeSec = 0.0
    private var lastHeartbeatUptimeSec = 0.0
    private var handshakeRetried = false
    private var handshakeAckLogged = false
    private var lastDetectedLabel: String? = null

    override fun reset() {
        accumulator.reset()
        heartbeatSeq = 0
        handshakeSentUptimeSec = 0.0
        lastHeartbeatUptimeSec = 0.0
        handshakeRetried = false
        handshakeAckLogged = false
        lastDetectedLabel = null
    }

    override fun onWriteModeFlipped(uptimeSec: Double) {
        reset()
        handshakeSentUptimeSec = uptimeSec
    }

    override fun matchesDiscoveredDevice(device: BLEDiscoveredDevice): Boolean {
        if (device.isNinebotCandidate) return false
        val rawName = if (device.nameSource == BLEDiscoveredDevice.NameSource.PLACEHOLDER) "" else device.name
        return looksLikeAUSIBrand(rawName)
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
        listOf(ControllerOutboundFrame(AUSIBLEConstants.HANDSHAKE_PACKET, delayAfterMs = 200))

    override fun makeReadOnlyKeepaliveIfNeeded(
        uptimeSec: Double,
        connectedAtUptimeSec: Double,
        lastValidFrameUptimeSec: Double?,
        lastKeepaliveUptimeSec: Double?
    ): ByteArray? {
        val ref = if (handshakeSentUptimeSec > 0.0) handshakeSentUptimeSec else connectedAtUptimeSec
        if (ref > 0.0 && (uptimeSec - ref) < (AUSIBLEConstants.HANDSHAKE_QUIET_WINDOW_SEC - 0.005)) {
            return null
        }
        if (lastKeepaliveUptimeSec != null && (uptimeSec - lastKeepaliveUptimeSec) < (AUSIBLEConstants.HEARTBEAT_INTERVAL_SEC - 0.005)) {
            return null
        }
        val prev = heartbeatSeq
        val next = (prev + 1) and 0xFF
        heartbeatSeq = next
        lastHeartbeatUptimeSec = uptimeSec
        return AUSIChecksum.makeHeartbeatPacket(seq = next, ack = prev)
    }

    override fun nextReadOnlyFrames(
        uptimeSec: Double,
        connectedAtUptimeSec: Double,
        lastValidFrameUptimeSec: Double?,
        lastWriteUptimeSec: Double?,
        currentTelemetry: ExternalControllerTelemetry,
        config: ExternalControllerConfig
    ): ControllerTickPlan {
        if (handshakeSentUptimeSec == 0.0) {
            handshakeSentUptimeSec = if (connectedAtUptimeSec > 0.0) connectedAtUptimeSec else uptimeSec
        }

        if ((uptimeSec - handshakeSentUptimeSec) < (AUSIBLEConstants.HANDSHAKE_QUIET_WINDOW_SEC - 0.005)) {
            return ControllerTickPlan.NONE
        }

        if (lastValidFrameUptimeSec == null && !handshakeRetried && connectedAtUptimeSec > 0.0 && (uptimeSec - connectedAtUptimeSec) >= 2.0) {
            handshakeRetried = true
            handshakeSentUptimeSec = uptimeSec
            heartbeatSeq = 0
            lastHeartbeatUptimeSec = 0.0
            return ControllerTickPlan(
                frames = listOf(ControllerOutboundFrame(AUSIBLEConstants.HANDSHAKE_PACKET, delayAfterMs = 200)),
                diagnosticMessage = "AUSI 暂未收到实时帧，重发只读握手指令…"
            )
        }

        if (lastHeartbeatUptimeSec > 0.0 && (uptimeSec - lastHeartbeatUptimeSec) < (AUSIBLEConstants.HEARTBEAT_INTERVAL_SEC - 0.005)) {
            return ControllerTickPlan.NONE
        }

        val prev = heartbeatSeq
        val next = (prev + 1) and 0xFF
        heartbeatSeq = next
        lastHeartbeatUptimeSec = uptimeSec
        return ControllerTickPlan(frames = listOf(ControllerOutboundFrame(AUSIChecksum.makeHeartbeatPacket(seq = next, ack = prev))))
    }

    override fun ingestNotification(
        chunk: ByteArray,
        current: ExternalControllerTelemetry,
        config: ExternalControllerConfig,
        nowMs: Long,
        uptimeSec: Double
    ): ControllerDecodeResult {
        val fed = accumulator.feed(chunk)
        if (fed.packets.isEmpty()) {
            return ControllerDecodeResult(telemetry = current, validFrames = fed.validFrames, droppedBytes = fed.droppedBytes)
        }

        val label = "AUSI 玉铖"
        var t = current
        var speedUpdated = false
        var telUpdated = false
        var diagMsg: String? = null

        for (p in fed.packets) {
            if (p.size < 2) continue
            val cmd = p[1].toInt() and 0xFF

            if (cmd == 0x00) {
                val errCmd = if (p.size > 2) (p[2].toInt() and 0xFF) else 0
                val errCode = if (p.size > 3) (p[3].toInt() and 0xFF) else 0
                diagMsg = String.format(Locale.US, "AUSI 控制器返回错误响应（cmd=0x%02X, code=%d）", errCmd, errCode)
                continue
            }

            if (cmd == 0x1F || cmd == 0x0F) {
                if (!handshakeAckLogged) {
                    handshakeAckLogged = true
                    if (diagMsg == null) diagMsg = "AUSI 控制器握手已确认，开始同步实时遥测"
                }
                continue
            }

            if (cmd != 0x01 || p.size < AUSIBLEConstants.MIN_REALTIME_PAYLOAD_BYTES) continue

            val faultState = u32LE(p, 4)
            val voltageVolts = u16LE(p, 8) * 0.1
            val busCurrentAmps = u16LE(p, 10) * 0.1 - 1500.0
            val rawRpm = u16LE(p, 12) - 20_000
            val phaseCurrentAmps = u16LE(p, 14) * 0.1 - 3000.0
            val iqActAmps = u16LE(p, 16) * 0.1 - 3000.0
            val mosTempC = (u16LE(p, 18) * 0.1 - 60.0).roundToInt()
            val motorTempC = (u16LE(p, 20) * 0.1 - 60.0).roundToInt()
            val runState = u32LE(p, 24)

            if (voltageVolts !in 10.0..320.0 ||
                abs(busCurrentAmps) > 1500.0 ||
                abs(rawRpm) > 20_000 ||
                mosTempC !in -60..220 ||
                motorTempC !in -60..260
            ) {
                continue
            }

            val lowRun = (runState and 0xFFFFL).toInt()
            val highRun = ((runState ushr 16) and 0xFFFFL).toInt()
            val gear = lowRun and 0x0F
            val brakeActive = ((lowRun and (1 shl 7)) != 0) || ((highRun and (1 shl 15)) != 0)
            val (rpm, kmh) = computeSpeed(rawRpm, config)
            val watts = voltageVolts * busCurrentAmps
            val nextPeakP = max(t.peakPowerWatts, watts)
            val nextPeakR = min(t.peakRegenWatts, watts)
            val phaseMag = if (abs(phaseCurrentAmps) > 0.05) abs(phaseCurrentAmps) else abs(iqActAmps)
            val foldedFault = ((faultState and 0xFFFFL) or ((faultState ushr 16) and 0xFFFFL)).toInt()

            t = t.copy(
                rawRpm = rawRpm,
                motorRpm = rpm,
                speedKmh = kmh,
                phaseACurrentAmps = phaseMag,
                packVoltageVolts = voltageVolts,
                lineCurrentAmps = busCurrentAmps,
                powerWatts = watts,
                peakPowerWatts = nextPeakP,
                peakRegenWatts = nextPeakR,
                controllerTempC = mosTempC,
                motorTempC = motorTempC,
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

        if (telUpdated && lastDetectedLabel != label) {
            lastDetectedLabel = label
            diagMsg = "AUSI 协议已锁定：$label"
        }

        return ControllerDecodeResult(
            telemetry = t,
            validFrames = fed.validFrames,
            droppedBytes = fed.droppedBytes,
            speedUpdated = speedUpdated,
            telemetryUpdated = telUpdated,
            autoParamsUpdated = false,
            protocolLabel = if (telUpdated) label else null,
            diagnosticMessage = diagMsg
        )
    }

    private fun u16LE(b: ByteArray, offset: Int): Int =
        (b[offset].toInt() and 0xFF) or ((b[offset + 1].toInt() and 0xFF) shl 8)

    private fun u32LE(b: ByteArray, offset: Int): Long =
        (b[offset].toLong() and 0xFFL) or
            ((b[offset + 1].toLong() and 0xFFL) shl 8) or
            ((b[offset + 2].toLong() and 0xFFL) shl 16) or
            ((b[offset + 3].toLong() and 0xFFL) shl 24)
}

object MockAUSIFrameBuilder {
    fun buildRealtimePayload(
        addr: Int = 0x01,
        event: Int = 0x00,
        faultState: Long = 0L,
        voltageVolts: Double,
        busCurrentAmps: Double,
        rpm: Int,
        phaseCurrentAmps: Double = 0.0,
        iqActAmps: Double = 0.0,
        mosTempC: Double,
        motorTempC: Double,
        throttleVolts: Double = 1.20,
        gear: Int = 3,
        brake: Boolean = false,
        hardBrake: Boolean = false,
        totalBytes: Int = 44
    ): ByteArray {
        val p = ByteArray(max(40, totalBytes))
        p[0] = (addr and 0xFF).toByte()
        p[1] = 0x01
        p[2] = (event and 0xFF).toByte()

        fun putU16(idx: Int, value: Int) {
            val clamped = max(0, min(65535, value))
            p[idx] = (clamped and 0xFF).toByte()
            p[idx + 1] = ((clamped ushr 8) and 0xFF).toByte()
        }

        fun putU32(idx: Int, value: Long) {
            p[idx] = (value and 0xFFL).toByte()
            p[idx + 1] = ((value ushr 8) and 0xFFL).toByte()
            p[idx + 2] = ((value ushr 16) and 0xFFL).toByte()
            p[idx + 3] = ((value ushr 24) and 0xFFL).toByte()
        }

        putU32(4, faultState)
        putU16(8, (voltageVolts * 10.0).roundToInt())
        putU16(10, ((busCurrentAmps + 1500.0) * 10.0).roundToInt())
        putU16(12, rpm + 20_000)
        putU16(14, ((phaseCurrentAmps + 3000.0) * 10.0).roundToInt())
        putU16(16, ((iqActAmps + 3000.0) * 10.0).roundToInt())
        putU16(18, ((mosTempC + 60.0) * 10.0).roundToInt())
        putU16(20, ((motorTempC + 60.0) * 10.0).roundToInt())
        putU16(22, (throttleVolts * 100.0).roundToInt())

        var runState = (gear and 0x0F).toLong()
        if (brake) runState = runState or (1L shl 7)
        if (hardBrake) runState = runState or (1L shl 31)
        putU32(24, runState)
        if (p.size >= 38) putU16(36, 1500)
        return p
    }

    fun buildFragmentedRealtimeFrames(
        faultState: Long = 0L,
        voltageVolts: Double,
        busCurrentAmps: Double,
        rpm: Int,
        phaseCurrentAmps: Double = 0.0,
        iqActAmps: Double = 0.0,
        mosTempC: Double,
        motorTempC: Double,
        throttleVolts: Double = 1.20,
        gear: Int = 3,
        brake: Boolean = false,
        hardBrake: Boolean = false,
        totalBytes: Int = 44
    ): List<ByteArray> = AUSIChecksum.buildFrames(
        buildRealtimePayload(
            faultState = faultState,
            voltageVolts = voltageVolts,
            busCurrentAmps = busCurrentAmps,
            rpm = rpm,
            phaseCurrentAmps = phaseCurrentAmps,
            iqActAmps = iqActAmps,
            mosTempC = mosTempC,
            motorTempC = motorTempC,
            throttleVolts = throttleVolts,
            gear = gear,
            brake = brake,
            hardBrake = hardBrake,
            totalBytes = totalBytes
        )
    )

    fun buildHandshakeAckFrame(): ByteArray =
        AUSIChecksum.buildFrames(byteArrayOf(0x01, 0x1F, 0x00, 0x00))[0]

    fun buildErrorFrame(errCmd: Int, errCode: Int): ByteArray =
        AUSIChecksum.buildFrames(byteArrayOf(0x01, 0x00, errCmd.toByte(), errCode.toByte(), 0, 0, 0, 0))[0]
}
