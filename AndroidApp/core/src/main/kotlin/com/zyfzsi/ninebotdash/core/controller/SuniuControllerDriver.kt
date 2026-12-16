// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.controller

import com.zyfzsi.ninebotdash.core.ble.BLEDiscoveredDevice
import java.util.Locale
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Protocol constants for Suniu (速牛) BLE motor controllers:
 * `28 | len | cmd | data... | XOR | 29` (`len = 1 + data.size`, `XOR = len ^ cmd ^ data...`).
 * Exact 1:1 Kotlin port of Swift `SuniuControllerDriver.swift`.
 */
object SuniuBLEConstants {
    const val PRIMARY_SERVICE_UUID = "0000FF00-0000-1000-8000-00805F9B34FB"

    val FALLBACK_SERVICE_UUIDS = listOf(
        "0000FFE0-0000-1000-8000-00805F9B34FB",
        "0000FFF0-0000-1000-8000-00805F9B34FB",
        "FE400001-B5A3-F393-E0A9-E50E24DCCA9E"
    )

    val PREFERRED_NOTIFY_UUIDS = listOf(
        "0000FF01-0000-1000-8000-00805F9B34FB",
        "0000FFE1-0000-1000-8000-00805F9B34FB",
        "0000FFF1-0000-1000-8000-00805F9B34FB",
        "FE400003-B5A3-F393-E0A9-E50E24DCCA9E"
    )

    val PREFERRED_WRITE_UUIDS = listOf(
        "0000FF02-0000-1000-8000-00805F9B34FB",
        "0000FF01-0000-1000-8000-00805F9B34FB",
        "0000FFE2-0000-1000-8000-00805F9B34FB",
        "0000FFE1-0000-1000-8000-00805F9B34FB",
        "0000FFF2-0000-1000-8000-00805F9B34FB",
        "FE400002-B5A3-F393-E0A9-E50E24DCCA9E"
    )

    const val FRAME_HEAD = 0x28
    const val FRAME_TAIL = 0x29

    const val REPLY_CMD_CONNECT = 0x90
    const val REPLY_CMD_DATA = 0x93
    const val SUB_FAULTS = 0xF0
    const val SUB_FUNC_GEAR = 0xF1
    const val SUB_RUN_REALTIME = 0xF3

    const val CONNECT_INTERVAL_SEC = 0.30
    const val BASE_ALTERNATE_INTERVAL_SEC = 0.12
    const val RUN_ACTIVE_INTERVAL_SEC = 0.08
    const val RUN_LOW_SPEED_INTERVAL_SEC = 0.24

    val CMD_CONNECT = byteArrayOf(0x28, 0x01, 0xD0.toByte(), 0xD1.toByte(), 0x29)
    val CMD_FAULTS = byteArrayOf(0x28, 0x02, 0xD3.toByte(), 0xF0.toByte(), 0x21, 0x29)
    val CMD_FUNC_GEAR = byteArrayOf(0x28, 0x02, 0xD3.toByte(), 0xF1.toByte(), 0x20, 0x29)
    val CMD_RUN_REALTIME = byteArrayOf(0x28, 0x02, 0xD3.toByte(), 0xF3.toByte(), 0x22, 0x29)

    val KNOWN_NAME_KEYWORDS = listOf("SUNIU", "速牛")

    val EXCLUDED_NAME_KEYWORDS = listOf(
        "NINEBOT", "SEGWAY", "YUANQU", "FARDRIVER", "CONTROLDM",
        "LINGBO", "LBMC", "AUSI", "APT", "ANPEI", "安沛", "HW_", "HOBBYWING", "好盈",
        "ANT@", "ANT-", "ANT_", "ANTBLE", "JK-", "JK_", "JBD", "DALY", "HBB", "LEDDMX"
    )
}

object SuniuChecksum {
    fun computeXor(bytes: ByteArray, start: Int, endExclusive: Int): Int {
        if (start < 0 || endExclusive > bytes.size || start >= endExclusive) return 0
        var x = 0
        for (i in start until endExclusive) {
            x = x xor (bytes[i].toInt() and 0xFF)
        }
        return x and 0xFF
    }

    fun buildFrame(cmd: Int, data: ByteArray = ByteArray(0)): ByteArray {
        val len = (1 + data.size) and 0xFF
        val out = ByteArray(data.size + 5)
        out[0] = SuniuBLEConstants.FRAME_HEAD.toByte()
        out[1] = len.toByte()
        out[2] = (cmd and 0xFF).toByte()
        System.arraycopy(data, 0, out, 3, data.size)
        val xorByte = computeXor(out, start = 1, endExclusive = 3 + data.size)
        out[3 + data.size] = xorByte.toByte()
        out[4 + data.size] = SuniuBLEConstants.FRAME_TAIL.toByte()
        return out
    }

    fun isValidFrame(frame: ByteArray): Boolean {
        if (frame.size < 5 ||
            (frame[0].toInt() and 0xFF) != SuniuBLEConstants.FRAME_HEAD ||
            (frame[frame.size - 1].toInt() and 0xFF) != SuniuBLEConstants.FRAME_TAIL
        ) {
            return false
        }
        val len = frame[1].toInt() and 0xFF
        if (len !in 1..64 || frame.size != len + 4) return false
        val expectedXor = computeXor(frame, start = 1, endExclusive = 2 + len)
        return (frame[2 + len].toInt() and 0xFF) == expectedXor
    }
}

class SuniuFrameAccumulator(private val maxBufferBytes: Int = 2048) {
    data class FeedResult(val frames: List<ByteArray>, val droppedBytes: Int)

    private var buffer = ByteArray(0)

    fun reset() {
        buffer = ByteArray(0)
    }

    fun feed(chunk: ByteArray): FeedResult {
        if (chunk.isEmpty()) return FeedResult(emptyList(), 0)
        var dropped = 0
        val merged = ByteArray(buffer.size + chunk.size)
        System.arraycopy(buffer, 0, merged, 0, buffer.size)
        System.arraycopy(chunk, 0, merged, buffer.size, chunk.size)
        buffer = if (merged.size > maxBufferBytes) {
            val excess = merged.size - maxBufferBytes
            dropped += excess
            merged.copyOfRange(excess, merged.size)
        } else {
            merged
        }

        val frames = ArrayList<ByteArray>()
        var i = 0
        while (buffer.size - i >= 5) {
            if ((buffer[i].toInt() and 0xFF) == SuniuBLEConstants.FRAME_HEAD) {
                val len = buffer[i + 1].toInt() and 0xFF
                if (len in 1..64) {
                    val totalLen = len + 4
                    if (buffer.size - i < totalLen) {
                        break
                    }
                    val candidate = buffer.copyOfRange(i, i + totalLen)
                    if (SuniuChecksum.isValidFrame(candidate)) {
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
        if (buffer.size < 5) {
            val syncIdx = buffer.indexOfFirst { (it.toInt() and 0xFF) == SuniuBLEConstants.FRAME_HEAD }
            if (syncIdx > 0) {
                dropped += syncIdx
                buffer = buffer.copyOfRange(syncIdx, buffer.size)
            } else if (syncIdx < 0 && buffer.isNotEmpty()) {
                dropped += buffer.size
                buffer = ByteArray(0)
            }
        }

        return FeedResult(frames, dropped)
    }
}

class SuniuControllerDriver : ExternalControllerDriver {
    override val kind: ExternalControllerKind = ExternalControllerKind.SUNIU
    override val preferredTickIntervalSec: Double = 0.02
    override val extraHandshakeGraceSec: Double = 2.5
    override val supportsWriteModeAutoFlip: Boolean = true

    companion object {
        val BLE_PROFILE = ControllerBLEProfile(
            preferredServiceUUIDs = listOf(SuniuBLEConstants.PRIMARY_SERVICE_UUID),
            fallbackServiceUUIDs = SuniuBLEConstants.FALLBACK_SERVICE_UUIDS,
            preferredNotifyUUIDs = SuniuBLEConstants.PREFERRED_NOTIFY_UUIDS,
            preferredWriteUUIDs = SuniuBLEConstants.PREFERRED_WRITE_UUIDS,
            nameHintPrefixes = SuniuBLEConstants.KNOWN_NAME_KEYWORDS,
            skipMtuRequest = true,
            usesRandomAddressPerBoot = true,
            allowAnyNotifyCharacteristicFallback = true
        )

        fun looksLikeSuniuBrand(deviceName: String): Boolean {
            val trimmed = deviceName.trim()
            if (trimmed.isEmpty()) return false
            val upper = trimmed.uppercase(Locale.US)
            if (SuniuBLEConstants.EXCLUDED_NAME_KEYWORDS.any { upper.contains(it) }) return false
            return SuniuBLEConstants.KNOWN_NAME_KEYWORDS.any { upper.contains(it) }
        }

        fun computeSpeed(rawRpm: Int, config: ExternalControllerConfig): Pair<Double, Double> {
            val motorRpm = abs(rawRpm).toDouble()
            val wheelRpm = motorRpm / max(0.2, config.gearRatio)
            val speedKmh = (wheelRpm * config.wheelCircumferenceMeters * 60.0 / 1000.0) * config.speedCalibrationFactor
            return motorRpm to max(0.0, speedKmh)
        }
    }

    override val bleProfile: ControllerBLEProfile = BLE_PROFILE

    private val accumulator = SuniuFrameAccumulator()
    private var lastConnectTxUptimeSec = 0.0
    private var lastRunTxUptimeSec = 0.0
    private var lastBaseTxUptimeSec = 0.0
    private var baseNextIsFuncGear = true
    private var cachedGear: Int? = null
    private var cachedFaultFlags: Int = 0
    private var cachedBrakeActive = false
    private var lastDetectedLabel: String? = null

    override fun reset() {
        accumulator.reset()
        lastConnectTxUptimeSec = 0.0
        lastRunTxUptimeSec = 0.0
        lastBaseTxUptimeSec = 0.0
        baseNextIsFuncGear = true
        cachedGear = null
        cachedFaultFlags = 0
        cachedBrakeActive = false
        lastDetectedLabel = null
    }

    override fun onWriteModeFlipped(uptimeSec: Double) {
        reset()
        lastConnectTxUptimeSec = uptimeSec
        lastRunTxUptimeSec = uptimeSec
        lastBaseTxUptimeSec = uptimeSec
    }

    override fun matchesDiscoveredDevice(device: BLEDiscoveredDevice): Boolean {
        if (device.isNinebotCandidate) return false
        val rawName = if (device.nameSource == BLEDiscoveredDevice.NameSource.PLACEHOLDER) "" else device.name
        return looksLikeSuniuBrand(rawName)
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
        listOf(
            ControllerOutboundFrame(SuniuBLEConstants.CMD_CONNECT, delayAfterMs = 25),
            ControllerOutboundFrame(SuniuBLEConstants.CMD_RUN_REALTIME, delayAfterMs = 25),
            ControllerOutboundFrame(SuniuBLEConstants.CMD_FAULTS, delayAfterMs = 0)
        )

    override fun makeReadOnlyKeepaliveIfNeeded(
        uptimeSec: Double,
        connectedAtUptimeSec: Double,
        lastValidFrameUptimeSec: Double?,
        lastKeepaliveUptimeSec: Double?
    ): ByteArray? {
        if (lastKeepaliveUptimeSec != null && (uptimeSec - lastKeepaliveUptimeSec) < (SuniuBLEConstants.RUN_ACTIVE_INTERVAL_SEC - 0.005)) {
            return null
        }
        return SuniuBLEConstants.CMD_RUN_REALTIME
    }

    override fun nextReadOnlyFrames(
        uptimeSec: Double,
        connectedAtUptimeSec: Double,
        lastValidFrameUptimeSec: Double?,
        lastWriteUptimeSec: Double?,
        currentTelemetry: ExternalControllerTelemetry,
        config: ExternalControllerConfig
    ): ControllerTickPlan {
        val seed = if (connectedAtUptimeSec > 0.0) connectedAtUptimeSec else uptimeSec
        if (lastConnectTxUptimeSec == 0.0) lastConnectTxUptimeSec = seed
        if (lastRunTxUptimeSec == 0.0) lastRunTxUptimeSec = seed
        if (lastBaseTxUptimeSec == 0.0) lastBaseTxUptimeSec = seed

        val pending = ArrayList<ByteArray>()

        if ((uptimeSec - lastConnectTxUptimeSec) >= (SuniuBLEConstants.CONNECT_INTERVAL_SEC - 0.005)) {
            lastConnectTxUptimeSec = uptimeSec
            pending.add(SuniuBLEConstants.CMD_CONNECT)
        }

        val lowSpeed = lastValidFrameUptimeSec != null && (currentTelemetry.speedKmh ?: 0.0) < 3.0
        val runInterval = if (lowSpeed) SuniuBLEConstants.RUN_LOW_SPEED_INTERVAL_SEC else SuniuBLEConstants.RUN_ACTIVE_INTERVAL_SEC
        if ((uptimeSec - lastRunTxUptimeSec) >= (runInterval - 0.005)) {
            lastRunTxUptimeSec = uptimeSec
            pending.add(SuniuBLEConstants.CMD_RUN_REALTIME)
        }

        if ((uptimeSec - lastBaseTxUptimeSec) >= (SuniuBLEConstants.BASE_ALTERNATE_INTERVAL_SEC - 0.005)) {
            lastBaseTxUptimeSec = uptimeSec
            val basePkt = if (baseNextIsFuncGear) SuniuBLEConstants.CMD_FUNC_GEAR else SuniuBLEConstants.CMD_FAULTS
            baseNextIsFuncGear = !baseNextIsFuncGear
            pending.add(basePkt)
        }

        if (pending.isEmpty()) return ControllerTickPlan.NONE
        val frames = pending.mapIndexed { idx, pkt ->
            ControllerOutboundFrame(pkt, delayAfterMs = if (idx < pending.size - 1) 20 else 0)
        }
        return ControllerTickPlan(frames = frames)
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

        val label = "速牛(28..29)"
        var t = current
        var validCount = 0
        var speedUpdated = false
        var telUpdated = false
        var diagMsg: String? = null

        for (frame in fed.frames) {
            val len = frame[1].toInt() and 0xFF
            val cmd = frame[2].toInt() and 0xFF
            val data = frame.copyOfRange(3, 2 + len)

            if (cmd == SuniuBLEConstants.REPLY_CMD_CONNECT) {
                validCount += 1
                continue
            }

            if (cmd != SuniuBLEConstants.REPLY_CMD_DATA || data.isEmpty()) continue

            when (data[0].toInt() and 0xFF) {
                SuniuBLEConstants.SUB_FAULTS -> {
                    if (data.size < 5) continue
                    validCount += 1
                    val u = data[1].toInt() and 0x0F
                    val q = data[2].toInt() and 0xFE
                    val w = data[3].toInt() and 0x03
                    val e = data[4].toInt() and 0x03
                    cachedFaultFlags = (u or (q shl 3) or (w shl 11) or (e shl 13)) and 0xFFFF
                    cachedBrakeActive = ((data[2].toInt() and 0x40) != 0) || ((data[4].toInt() and 0x02) != 0)
                    t = t.copy(faultFlags = cachedFaultFlags, brakeActive = cachedBrakeActive)
                }
                SuniuBLEConstants.SUB_FUNC_GEAR -> {
                    if (data.size < 5) continue
                    validCount += 1
                    val p = data[2].toInt() and 0xFF
                    val gearNum = (p and 0x07) + 1
                    cachedGear = gearNum
                    t = t.copy(gear = gearNum)
                }
                SuniuBLEConstants.SUB_RUN_REALTIME -> {
                    if (data.size < 15) continue
                    validCount += 1
                    val voltageVolts = s16BE(data, 1) * 0.1
                    val busCurrentAmps = s16BE(data, 3) * 0.1
                    val phaseCurrentAmps = s16BE(data, 5) * 0.1
                    val mosTempC = (s16BE(data, 7) * 0.1).roundToInt()
                    val motorTempC = (s16BE(data, 9) * 0.1).roundToInt()
                    val rawRpm = s16BE(data, 11)

                    if (voltageVolts !in 10.0..320.0 ||
                        abs(busCurrentAmps) > 1500.0 ||
                        abs(rawRpm) > 15_000 ||
                        mosTempC !in -50..220 ||
                        motorTempC !in -50..260
                    ) {
                        continue
                    }

                    val (rpm, kmh) = computeSpeed(rawRpm, config)
                    val watts = voltageVolts * busCurrentAmps
                    val nextPeakP = max(t.peakPowerWatts, watts)
                    val nextPeakR = min(t.peakRegenWatts, watts)
                    val phaseMag = if (phaseCurrentAmps.isFinite() && abs(phaseCurrentAmps) <= 3200.0) {
                        abs(phaseCurrentAmps)
                    } else {
                        t.phaseACurrentAmps
                    }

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
                        gear = cachedGear ?: t.gear,
                        brakeActive = cachedBrakeActive,
                        faultFlags = cachedFaultFlags,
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

        if (telUpdated && lastDetectedLabel != label) {
            lastDetectedLabel = label
            diagMsg = "速牛协议已锁定：$label"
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

    private fun s16BE(b: ByteArray, offset: Int): Int {
        val u = ((b[offset].toInt() and 0xFF) shl 8) or (b[offset + 1].toInt() and 0xFF)
        return u.toShort().toInt()
    }
}

object MockSuniuFrameBuilder {
    fun buildRunRealtimeReply(
        voltageVolts: Double,
        busCurrentAmps: Double,
        phaseCurrentAmps: Double = 35.0,
        mosTempC: Double,
        motorTempC: Double,
        rpm: Int,
        throttlePercent: Double = 25.0
    ): ByteArray {
        val d = ByteArray(15)
        d[0] = SuniuBLEConstants.SUB_RUN_REALTIME.toByte()
        fun putS16BE(idx: Int, value: Int) {
            val s = max(-32768, min(32767, value)).toShort().toInt()
            d[idx] = ((s ushr 8) and 0xFF).toByte()
            d[idx + 1] = (s and 0xFF).toByte()
        }
        putS16BE(1, (voltageVolts * 10.0).roundToInt())
        putS16BE(3, (busCurrentAmps * 10.0).roundToInt())
        putS16BE(5, (phaseCurrentAmps * 10.0).roundToInt())
        putS16BE(7, (mosTempC * 10.0).roundToInt())
        putS16BE(9, (motorTempC * 10.0).roundToInt())
        putS16BE(11, rpm)
        putS16BE(13, (throttlePercent * 10.0).roundToInt())
        return SuniuChecksum.buildFrame(cmd = SuniuBLEConstants.REPLY_CMD_DATA, data = d)
    }

    fun buildFuncGearReply(gearIndex: Int, reverse: Boolean = false): ByteArray {
        val p = (gearIndex and 0x07) or (if (reverse) 0x10 else 0x00)
        return SuniuChecksum.buildFrame(
            cmd = SuniuBLEConstants.REPLY_CMD_DATA,
            data = byteArrayOf(SuniuBLEConstants.SUB_FUNC_GEAR.toByte(), 0x00, p.toByte(), 0x00, 0x00)
        )
    }

    fun buildFaultReply(b1: Int = 0, b2: Int = 0, b3: Int = 0, b4: Int = 0): ByteArray =
        SuniuChecksum.buildFrame(
            cmd = SuniuBLEConstants.REPLY_CMD_DATA,
            data = byteArrayOf(
                SuniuBLEConstants.SUB_FAULTS.toByte(),
                b1.toByte(), b2.toByte(), b3.toByte(), b4.toByte()
            )
        )
}
