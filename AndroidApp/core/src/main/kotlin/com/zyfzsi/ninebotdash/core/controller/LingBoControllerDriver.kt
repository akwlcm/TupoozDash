// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.controller

import com.zyfzsi.ninebotdash.core.ble.BLEDiscoveredDevice
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt

/**
 * Protocol constants for LingBo (LBMC / GoldenMotor) BLE motor controllers (`AA 55` binary framing).
 * Exact 1:1 Kotlin port of Swift `LingBoControllerDriver.swift`.
 */
object LingBoBLEConstants {
    const val PRIMARY_SERVICE_UUID = "0000FFF0-0000-1000-8000-00805F9B34FB"
    const val PRIMARY_NOTIFY_UUID = "0000FFF1-0000-1000-8000-00805F9B34FB"
    const val PRIMARY_WRITE_UUID = "0000FFF2-0000-1000-8000-00805F9B34FB"
    const val AT_BOND_SERVICE_UUID = "0000FFC0-0000-1000-8000-00805F9B34FB"

    /** Explicitly excludes Ninebot's Nordic UART (6E400001) so the controller channel can never write to a Ninebot vehicle. */
    val FALLBACK_SERVICE_UUIDS = listOf(
        "0000FFE0-0000-1000-8000-00805F9B34FB",
        "FE400001-B5A3-F393-E0A9-E50E24DCCA9E"
    )
    val FALLBACK_NOTIFY_UUIDS = listOf(
        "0000FFE1-0000-1000-8000-00805F9B34FB",
        "FE400003-B5A3-F393-E0A9-E50E24DCCA9E"
    )
    val FALLBACK_WRITE_UUIDS = listOf(
        "0000FFE2-0000-1000-8000-00805F9B34FB",
        "0000FFE1-0000-1000-8000-00805F9B34FB",
        "FE400002-B5A3-F393-E0A9-E50E24DCCA9E"
    )

    const val HEADER_BYTE_0 = 0xAA
    const val HEADER_BYTE_1 = 0x55
    const val DEFAULT_I_BASE = 512

    val READ_PARAM_SLOT_PACKET = byteArrayOf(
        0xAA.toByte(), 0x55, 0x06, 0x10,
        0xB0.toByte(), 0xB1.toByte(), 0xB2.toByte(), 0xB3.toByte(),
        0xDB.toByte()
    )
    val READ_MOTOR_COEFF_PACKET = byteArrayOf(0xAA.toByte(), 0x55, 0x02, 0x20, 0x21)
    val READ_REALTIME_PACKET = byteArrayOf(0xAA.toByte(), 0x55, 0x02, 0x22, 0x23)

    val KNOWN_NAME_KEYWORDS = listOf(
        "LINGBO", "LBMC", "LB-", "LB_", "凌博", "GOLDENMOTOR"
    )

    val EXCLUDED_NAME_KEYWORDS = listOf(
        "NINEBOT", "SEGWAY", "YUANQU", "FARDRIVER", "CONTROLDM",
        "AUSI", "APT", "ANPEI", "SUNIU", "速牛", "HW_", "HOBBYWING", "好盈",
        "ANT@", "ANT-", "ANT_", "JK-", "JK_", "JBD", "DALY", "HBB", "LEDDMX"
    )

    fun makeBondPayload(password: String): ByteArray? {
        val trimmed = password.trim()
        if (trimmed.length != 6 || !trimmed.all { it in '0'..'9' }) return null
        return "AT+BOND=$trimmed\r\n".toByteArray(Charsets.US_ASCII)
    }
}

object LingBoChecksum {
    fun computeSum8(bytes: ByteArray, length: Int = bytes.size): Int {
        val n = min(length, bytes.size)
        var sum = 0
        for (i in 0 until n) {
            sum += bytes[i].toInt() and 0xFF
        }
        return sum and 0xFF
    }

    fun isValidFrame(frame: ByteArray): Boolean {
        if (frame.size < 5) return false
        if ((frame[0].toInt() and 0xFF) != LingBoBLEConstants.HEADER_BYTE_0) return false
        if ((frame[1].toInt() and 0xFF) != LingBoBLEConstants.HEADER_BYTE_1) return false
        val len = frame[2].toInt() and 0xFF
        if (len !in 2..128 || frame.size != len + 3) return false
        val expected = computeSum8(frame, frame.size - 1)
        return (frame[frame.size - 1].toInt() and 0xFF) == expected
    }
}

class LingBoFrameAccumulator(maxBufferBytes: Int = 1024) {
    private val maxBytes = max(128, maxBufferBytes)
    private var buffer = ByteArray(0)

    data class FeedResult(val frames: List<ByteArray>, val droppedBytes: Int)

    fun reset() {
        buffer = ByteArray(0)
    }

    fun feed(chunk: ByteArray): FeedResult {
        if (chunk.isEmpty()) return FeedResult(emptyList(), 0)
        buffer = buffer + chunk
        if (buffer.size > maxBytes) {
            buffer = buffer.copyOfRange(buffer.size - maxBytes, buffer.size)
        }

        val frames = ArrayList<ByteArray>()
        var dropped = 0
        var i = 0
        while (buffer.size - i >= 5) {
            val b0 = buffer[i].toInt() and 0xFF
            val b1 = buffer[i + 1].toInt() and 0xFF
            if (b0 == LingBoBLEConstants.HEADER_BYTE_0 && b1 == LingBoBLEConstants.HEADER_BYTE_1) {
                val len = buffer[i + 2].toInt() and 0xFF
                if (len in 2..128) {
                    val totalLen = len + 3
                    if (buffer.size - i < totalLen) {
                        break
                    }
                    val candidate = buffer.copyOfRange(i, i + totalLen)
                    if (LingBoChecksum.isValidFrame(candidate)) {
                        frames.add(candidate)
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
        val firstSync = buffer.indexOfFirst { (it.toInt() and 0xFF) == LingBoBLEConstants.HEADER_BYTE_0 }
        if (firstSync > 0) {
            dropped += firstSync
            buffer = buffer.copyOfRange(firstSync, buffer.size)
        } else if (firstSync < 0 && buffer.isNotEmpty()) {
            dropped += buffer.size
            buffer = ByteArray(0)
        }
        return FeedResult(frames, dropped)
    }
}

class LingBoControllerDriver : ExternalControllerDriver {
    companion object {
        val BLE_PROFILE = ControllerBLEProfile(
            preferredServiceUUIDs = listOf(LingBoBLEConstants.PRIMARY_SERVICE_UUID),
            fallbackServiceUUIDs = LingBoBLEConstants.FALLBACK_SERVICE_UUIDS,
            preferredNotifyUUIDs = listOf(LingBoBLEConstants.PRIMARY_NOTIFY_UUID) + LingBoBLEConstants.FALLBACK_NOTIFY_UUIDS,
            preferredWriteUUIDs = listOf(LingBoBLEConstants.PRIMARY_WRITE_UUID) + LingBoBLEConstants.FALLBACK_WRITE_UUIDS,
            nameHintPrefixes = LingBoBLEConstants.KNOWN_NAME_KEYWORDS,
            skipMtuRequest = true,
            usesRandomAddressPerBoot = true,
            allowAnyNotifyCharacteristicFallback = true
        )

        fun computeSpeed(rawRpm: Int, config: ExternalControllerConfig): Pair<Double, Double> {
            val motorRpm = abs(rawRpm).toDouble()
            val wheelRpm = motorRpm / max(0.2, config.gearRatio)
            val speedKmh = (wheelRpm * config.wheelCircumferenceMeters * 60.0 / 1000.0) * config.speedCalibrationFactor
            return motorRpm to max(0.0, speedKmh)
        }
    }

    override val kind: ExternalControllerKind = ExternalControllerKind.LINGBO
    override val bleProfile: ControllerBLEProfile = BLE_PROFILE
    override val preferredTickIntervalSec: Double = 0.1
    override val extraHandshakeGraceSec: Double = 2.0
    override val supportsWriteModeAutoFlip: Boolean = true

    private val accumulator = LingBoFrameAccumulator()
    private var motorIBase: Int = LingBoBLEConstants.DEFAULT_I_BASE
    private var hasMotorCoeffs = false
    private var coeffRetriesSent = 0
    private var lastCoeffRequestUptimeSec = 0.0
    private var lastDetectedLabel: String? = null

    override fun reset() {
        accumulator.reset()
        motorIBase = LingBoBLEConstants.DEFAULT_I_BASE
        hasMotorCoeffs = false
        coeffRetriesSent = 0
        lastCoeffRequestUptimeSec = 0.0
        lastDetectedLabel = null
    }

    override fun bleProfile(config: ExternalControllerConfig): ControllerBLEProfile {
        val bondPayload = LingBoBLEConstants.makeBondPayload(config.lingboBondPassword) ?: return BLE_PROFILE
        return BLE_PROFILE.copy(
            auxiliaryWriteServiceUUIDs = listOf(LingBoBLEConstants.AT_BOND_SERVICE_UUID),
            preSubscribeAuxiliaryPayload = bondPayload,
            preSubscribeDelayMs = 120
        )
    }

    override fun matchesDiscoveredDevice(device: BLEDiscoveredDevice): Boolean {
        if (device.isNinebotCandidate) return false
        val upperName = device.name.trim().uppercase()
        if (upperName.isEmpty()) return false
        if (LingBoBLEConstants.EXCLUDED_NAME_KEYWORDS.any { upperName.contains(it) }) return false
        return LingBoBLEConstants.KNOWN_NAME_KEYWORDS.any { upperName.contains(it) }
    }

    override fun recomputeDerivedMetrics(
        current: ExternalControllerTelemetry,
        config: ExternalControllerConfig
    ): ExternalControllerTelemetry {
        var t = current
        t.rawRpm?.let { raw ->
            val (rpm, kmh) = computeSpeed(raw, config)
            t = t.copy(motorRpm = rpm, speedKmh = kmh)
        }
        val v = t.packVoltageVolts
        val a = t.lineCurrentAmps
        if (v != null && a != null) {
            val watts = v * a
            t = t.copy(
                powerWatts = watts,
                peakPowerWatts = max(t.peakPowerWatts, watts),
                peakRegenWatts = min(t.peakRegenWatts, watts)
            )
        }
        return t
    }

    override fun initialReadOnlyFrames(config: ExternalControllerConfig): List<ControllerOutboundFrame> = listOf(
        ControllerOutboundFrame(LingBoBLEConstants.READ_PARAM_SLOT_PACKET, delayAfterMs = 80),
        ControllerOutboundFrame(LingBoBLEConstants.READ_MOTOR_COEFF_PACKET, delayAfterMs = 80),
        ControllerOutboundFrame(LingBoBLEConstants.READ_REALTIME_PACKET, delayAfterMs = 0)
    )

    override fun makeReadOnlyKeepaliveIfNeeded(
        uptimeSec: Double,
        connectedAtUptimeSec: Double,
        lastValidFrameUptimeSec: Double?,
        lastKeepaliveUptimeSec: Double?
    ): ByteArray? {
        if (lastKeepaliveUptimeSec != null && (uptimeSec - lastKeepaliveUptimeSec) < 0.09) {
            return null
        }
        return LingBoBLEConstants.READ_REALTIME_PACKET
    }

    override fun nextReadOnlyFrames(
        uptimeSec: Double,
        connectedAtUptimeSec: Double,
        lastValidFrameUptimeSec: Double?,
        lastWriteUptimeSec: Double?,
        currentTelemetry: ExternalControllerTelemetry,
        config: ExternalControllerConfig
    ): ControllerTickPlan {
        if (!hasMotorCoeffs && coeffRetriesSent < 2 && connectedAtUptimeSec > 0.0) {
            val ref = max(connectedAtUptimeSec, lastCoeffRequestUptimeSec)
            if ((uptimeSec - ref) >= 1.2) {
                coeffRetriesSent += 1
                lastCoeffRequestUptimeSec = uptimeSec
                return ControllerTickPlan(
                    frames = listOf(
                        ControllerOutboundFrame(LingBoBLEConstants.READ_MOTOR_COEFF_PACKET, delayAfterMs = 60),
                        ControllerOutboundFrame(LingBoBLEConstants.READ_REALTIME_PACKET, delayAfterMs = 0)
                    )
                )
            }
        }

        val lowSpeed = lastValidFrameUptimeSec != null && (currentTelemetry.speedKmh ?: 0.0) < 3.0
        val pollInterval = if (lowSpeed) 0.30 else 0.10
        if (lastWriteUptimeSec != null && (uptimeSec - lastWriteUptimeSec) < (pollInterval - 0.015)) {
            return ControllerTickPlan.NONE
        }
        return ControllerTickPlan(frames = listOf(ControllerOutboundFrame(LingBoBLEConstants.READ_REALTIME_PACKET)))
    }

    override fun ingestNotification(
        chunk: ByteArray,
        current: ExternalControllerTelemetry,
        config: ExternalControllerConfig,
        nowMs: Long,
        uptimeSec: Double
    ): ControllerDecodeResult {
        val fed = accumulator.feed(chunk)
        if (fed.frames.isEmpty()) {
            return ControllerDecodeResult(telemetry = current, validFrames = 0, droppedBytes = fed.droppedBytes)
        }

        var t = current
        var validCount = 0
        var speedUpdated = false
        var telUpdated = false
        var activeLabel: String? = null
        var diagMsg: String? = null

        for (frame in fed.frames) {
            val status = frame[3].toInt() and 0xFF
            if ((status and 0x80) != 0 || (status and 0x40) == 0) continue
            val cmd = status and 0x3F
            val payload = frame.copyOfRange(4, frame.size - 1)

            when (cmd) {
                0x10 -> {
                    validCount += 1
                }
                0x20 -> {
                    if (payload.size < 11) continue
                    validCount += 1
                    val leIBase = abs(s16LE(payload, 0))
                    val leVBase = abs(s16LE(payload, 2))
                    val beIBase = abs(s16BE(payload, 0))
                    val beVBase = abs(s16BE(payload, 2))
                    val lePlausible = leIBase in 1..8192 && leVBase in 0..19999
                    val bePlausible = beIBase in 1..8192 && beVBase in 1..19999
                    val chosenIBase = if (!lePlausible && bePlausible) beIBase else leIBase
                    if (chosenIBase in 1..8192) {
                        motorIBase = chosenIBase
                        if (!hasMotorCoeffs) {
                            hasMotorCoeffs = true
                            diagMsg = "凌博电机系数已读取（iBase=$motorIBase）"
                        }
                    }
                }
                0x22 -> {
                    if (payload.size < 18) continue
                    validCount += 1
                    val isLongFrame = payload.size >= 22
                    val label = if (isLongFrame) "凌博(AA55 长帧)" else "凌博(AA55 短帧)"
                    activeLabel = label

                    val rawRpm = s16LE(payload, 0)
                    val (rpm, kmh) = computeSpeed(rawRpm, config)

                    val phaseSq = u32LE(payload, 2)
                    val phaseAmps = sqrt(phaseSq.toDouble()) * motorIBase.toDouble() / 1024.0
                    val nextPhase = if (phaseAmps.isFinite() && phaseAmps in 0.0..3200.0) phaseAmps else null

                    // Never mix stale voltage/current/temps/gear from earlier frames into a fresh sample timestamp.
                    val voltsRaw = u16LE(payload, 6) / 100.0
                    val ampsRaw = s16LE(payload, 8) / 50.0
                    val nextVolts = if (voltsRaw in 15.0..150.0) voltsRaw else null
                    val nextAmps = if (ampsRaw in -350.0..650.0) ampsRaw else null
                    var nextWatts: Double? = null
                    var nextPeakP = t.peakPowerWatts
                    var nextPeakR = t.peakRegenWatts
                    if (nextVolts != null && nextAmps != null) {
                        val watts = nextVolts * nextAmps
                        nextWatts = watts
                        if (watts > nextPeakP) nextPeakP = watts
                        if (watts < nextPeakR) nextPeakR = watts
                    }

                    val mosTemp = if (isLongFrame) u16LE(payload, 10) else s16LE(payload, 10)
                    val nextMos = if (mosTemp in -40..160) mosTemp else null
                    val motorTemp = if (isLongFrame) u16LE(payload, 12) else s16LE(payload, 12)
                    val nextMotor = if (motorTemp in -40..220) motorTemp else null

                    val fault32 = u32LE(payload, 14)
                    val low16 = (fault32 and 0xFFFFL).toInt()
                    val nextFault = if ((fault32 ushr 16) != 0L) (low16 or 0x8000) else low16

                    val nextGear = if (payload.size >= 23) {
                        val g = payload[22].toInt() and 0xFF
                        if (g in 0..15) g else null
                    } else {
                        null
                    }

                    t = t.copy(
                        rawRpm = rawRpm,
                        motorRpm = rpm,
                        speedKmh = kmh,
                        phaseACurrentAmps = nextPhase,
                        packVoltageVolts = nextVolts,
                        lineCurrentAmps = nextAmps,
                        powerWatts = nextWatts,
                        peakPowerWatts = nextPeakP,
                        peakRegenWatts = nextPeakR,
                        controllerTempC = nextMos,
                        motorTempC = nextMotor,
                        faultFlags = nextFault,
                        gear = nextGear,
                        lastSpeedUpdatedMs = nowMs,
                        lastSpeedUpdatedUptimeSec = uptimeSec,
                        lastUpdatedMs = nowMs,
                        detectedProtocolLabel = label
                    )
                    speedUpdated = true
                    telUpdated = true
                }
            }
        }

        if (activeLabel != null && activeLabel != lastDetectedLabel) {
            lastDetectedLabel = activeLabel
            if (diagMsg == null) {
                diagMsg = "凌博协议识别为：$activeLabel"
            }
        }

        return ControllerDecodeResult(
            telemetry = t,
            validFrames = validCount,
            droppedBytes = fed.droppedBytes,
            speedUpdated = speedUpdated,
            telemetryUpdated = telUpdated,
            autoParamsUpdated = false,
            protocolLabel = activeLabel,
            diagnosticMessage = diagMsg
        )
    }

    private fun u16LE(b: ByteArray, offset: Int): Int =
        (b[offset].toInt() and 0xFF) or ((b[offset + 1].toInt() and 0xFF) shl 8)

    private fun s16LE(b: ByteArray, offset: Int): Int =
        u16LE(b, offset).toShort().toInt()

    private fun u16BE(b: ByteArray, offset: Int): Int =
        ((b[offset].toInt() and 0xFF) shl 8) or (b[offset + 1].toInt() and 0xFF)

    private fun s16BE(b: ByteArray, offset: Int): Int =
        u16BE(b, offset).toShort().toInt()

    private fun u32LE(b: ByteArray, offset: Int): Long =
        (b[offset].toLong() and 0xFFL) or
            ((b[offset + 1].toLong() and 0xFFL) shl 8) or
            ((b[offset + 2].toLong() and 0xFFL) shl 16) or
            ((b[offset + 3].toLong() and 0xFFL) shl 24)
}

object MockLingBoFrameBuilder {
    fun buildReplyFrame(cmd: Int, payload: ByteArray, errorFlag: Boolean = false): ByteArray {
        val len = (payload.size + 2) and 0xFF
        val status = (if (errorFlag) 0x80 else 0x00) or 0x40 or (cmd and 0x3F)
        val out = ByteArray(payload.size + 5)
        out[0] = LingBoBLEConstants.HEADER_BYTE_0.toByte()
        out[1] = LingBoBLEConstants.HEADER_BYTE_1.toByte()
        out[2] = len.toByte()
        out[3] = status.toByte()
        System.arraycopy(payload, 0, out, 4, payload.size)
        out[out.size - 1] = LingBoChecksum.computeSum8(out, out.size - 1).toByte()
        return out
    }

    fun motorCoeffReply(iBase: Int = 640, vBase: Int = 7200): ByteArray {
        val payload = ByteArray(11)
        payload[0] = (iBase and 0xFF).toByte()
        payload[1] = ((iBase shr 8) and 0xFF).toByte()
        payload[2] = (vBase and 0xFF).toByte()
        payload[3] = ((vBase shr 8) and 0xFF).toByte()
        return buildReplyFrame(0x20, payload)
    }

    fun realtimeReply(
        rpm: Int,
        phaseCurrentSq: Long,
        voltageVolts: Double,
        busCurrentAmps: Double,
        mosTempC: Int,
        motorTempC: Int,
        faultBits: Long = 0L,
        gear: Int? = 2,
        longFrame: Boolean = true
    ): ByteArray {
        val payloadLen = if (longFrame) 36 else 18
        val p = ByteArray(payloadLen)
        p[0] = (rpm and 0xFF).toByte()
        p[1] = ((rpm shr 8) and 0xFF).toByte()
        p[2] = (phaseCurrentSq and 0xFFL).toByte()
        p[3] = ((phaseCurrentSq ushr 8) and 0xFFL).toByte()
        p[4] = ((phaseCurrentSq ushr 16) and 0xFFL).toByte()
        p[5] = ((phaseCurrentSq ushr 24) and 0xFFL).toByte()
        val vRaw = (voltageVolts * 100.0).roundToInt().coerceIn(0, 65535)
        p[6] = (vRaw and 0xFF).toByte()
        p[7] = ((vRaw shr 8) and 0xFF).toByte()
        val aRaw = (busCurrentAmps * 50.0).roundToInt().coerceIn(-32768, 32767)
        p[8] = (aRaw and 0xFF).toByte()
        p[9] = ((aRaw shr 8) and 0xFF).toByte()
        p[10] = (mosTempC and 0xFF).toByte()
        p[11] = ((mosTempC shr 8) and 0xFF).toByte()
        p[12] = (motorTempC and 0xFF).toByte()
        p[13] = ((motorTempC shr 8) and 0xFF).toByte()
        p[14] = (faultBits and 0xFFL).toByte()
        p[15] = ((faultBits ushr 8) and 0xFFL).toByte()
        p[16] = ((faultBits ushr 16) and 0xFFL).toByte()
        p[17] = ((faultBits ushr 24) and 0xFFL).toByte()
        if (longFrame && gear != null) {
            p[22] = (gear and 0xFF).toByte()
        }
        return buildReplyFrame(0x22, p)
    }
}
