// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.controller

import com.zyfzsi.ninebotdash.core.ble.BLEDiscoveredDevice
import java.io.ByteArrayOutputStream
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Protocol constants & strictly read-only driver for SPD (Hobbywing / 好盈科技 `HW_`) BLE motor controllers:
 * - Dedicated GATT Service `F1F0` (`0000F1F0-0000-1000-8000-00805F9B34FB`)
 * - Wire framing: `0A 55 | body... | CRC16_MODBUS_LE` (CRC computed over `body` after `0A 55`)
 * - Exact 1:1 Kotlin port of Swift `SPDControllerDriver.swift`.
 */
object SPDBLEConstants {
    const val PRIMARY_SERVICE_UUID = "0000F1F0-0000-1000-8000-00805F9B34FB"

    /** Fallback pass-through GATT services; explicitly excludes Ninebot's Nordic UART (`6E400001`). */
    val FALLBACK_SERVICE_UUIDS = listOf(
        "0000FFE0-0000-1000-8000-00805F9B34FB",
        "0000FFF0-0000-1000-8000-00805F9B34FB",
        "0000FF00-0000-1000-8000-00805F9B34FB"
    )

    val PREFERRED_NOTIFY_UUIDS = listOf(
        "0000F1F2-0000-1000-8000-00805F9B34FB",
        "0000F1F1-0000-1000-8000-00805F9B34FB",
        "0000FFE1-0000-1000-8000-00805F9B34FB",
        "0000FFF1-0000-1000-8000-00805F9B34FB",
        "0000FF01-0000-1000-8000-00805F9B34FB"
    )

    val PREFERRED_WRITE_UUIDS = listOf(
        "0000F1F1-0000-1000-8000-00805F9B34FB",
        "0000F1F2-0000-1000-8000-00805F9B34FB",
        "0000FFE2-0000-1000-8000-00805F9B34FB",
        "0000FFE1-0000-1000-8000-00805F9B34FB",
        "0000FFF2-0000-1000-8000-00805F9B34FB",
        "0000FF02-0000-1000-8000-00805F9B34FB"
    )

    const val HEADER_BYTE_0 = 0x0A
    const val HEADER_BYTE_1 = 0x55
    const val REQUEST_DIRECTION = 0x01
    const val REPLY_DIRECTION = 0x10

    const val CMD_READ_REALTIME = 0x01
    const val CMD_READ_INFO = 0x06
    const val CMD_ERROR_05 = 0x05
    const val CMD_ERROR_A5 = 0xA5
    const val CMD_PASSWORD_DELETE_NOTICE = 0x0C

    const val ACTIVE_POLL_INTERVAL_SEC = 0.10
    const val IDLE_POLL_INTERVAL_SEC = 0.25

    val CMD_REALTIME_CORE = byteArrayOf(0x0A, 0x55, 0x01, 0x01, 0x02, 0x01, 0x06, 0x38, 0x6E)
    val CMD_REALTIME_FAULT_TEMP = byteArrayOf(0x0A, 0x55, 0x01, 0x01, 0x02, 0x07, 0x03, 0xFB.toByte(), 0xCD.toByte())
    val CMD_REALTIME_MILEAGE = byteArrayOf(0x0A, 0x55, 0x01, 0x01, 0x02, 0x0A, 0x02, 0x3E, 0x9D.toByte())
    val CMD_REALTIME_STATUS_GEAR = byteArrayOf(0x0A, 0x55, 0x01, 0x01, 0x02, 0x0C, 0x03, 0xFC.toByte(), 0xFD.toByte())
    val CMD_INFO_MODEL = byteArrayOf(0x0A, 0x55, 0x01, 0x06, 0x0C, 0x01, 0x25, 0x19)
    val CMD_INFO_SOFT_VERSION = byteArrayOf(0x0A, 0x55, 0x01, 0x06, 0x08, 0x04, 0xE7.toByte(), 0xDA.toByte())

    val KNOWN_NAME_KEYWORDS = listOf("HW_", "HW-", "SPD-", "SPD_", "HOBBYWING", "好盈")

    val EXCLUDED_NAME_KEYWORDS = listOf(
        "NINEBOT", "SEGWAY", "YUANQU", "FARDRIVER", "CONTROLDM",
        "LINGBO", "LBMC", "SUNIU", "速牛", "AUSI", "APT", "ANPEI", "安沛",
        "ANT@", "ANT-", "ANT_", "ANTBLE", "JK-", "JK_", "JBD", "DALY",
        "HBB", "LEDDMX", "APPLE", "AIRPOD", "HUAWEI", "HONOR"
    )
}

object SPDChecksum {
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

    fun buildFrame(body: ByteArray): ByteArray {
        val crc = crc16Modbus(body, 0, body.size)
        val out = ByteArray(body.size + 4)
        out[0] = SPDBLEConstants.HEADER_BYTE_0.toByte()
        out[1] = SPDBLEConstants.HEADER_BYTE_1.toByte()
        System.arraycopy(body, 0, out, 2, body.size)
        out[out.size - 2] = (crc and 0xFF).toByte()
        out[out.size - 1] = ((crc ushr 8) and 0xFF).toByte()
        return out
    }

    fun isValidReplyFrame(frame: ByteArray): Boolean {
        if (frame.size < 8) return false
        if ((frame[0].toInt() and 0xFF) != SPDBLEConstants.HEADER_BYTE_0 ||
            (frame[1].toInt() and 0xFF) != SPDBLEConstants.HEADER_BYTE_1 ||
            (frame[2].toInt() and 0xFF) != SPDBLEConstants.REPLY_DIRECTION
        ) {
            return false
        }
        val len = frame[4].toInt() and 0xFF
        if (len !in 1..128 || frame.size != len + 7) return false
        val expected = crc16Modbus(frame, offset = 2, length = frame.size - 4)
        val actual = (frame[frame.size - 2].toInt() and 0xFF) or ((frame[frame.size - 1].toInt() and 0xFF) shl 8)
        return expected == actual
    }
}

class SPDFrameAccumulator(maxBufferBytes: Int = 1024) {
    private val maxBytes = max(128, maxBufferBytes)
    private var buffer = ByteArray(0)

    data class FeedResult(val frames: List<ByteArray>, val droppedBytes: Int)

    fun reset() {
        buffer = ByteArray(0)
    }

    fun feed(chunk: ByteArray): FeedResult {
        if (chunk.isEmpty()) return FeedResult(emptyList(), 0)
        buffer += chunk
        var dropped = 0
        if (buffer.size > maxBytes) {
            val excess = buffer.size - maxBytes
            buffer = buffer.copyOfRange(excess, buffer.size)
            dropped += excess
        }

        val frames = ArrayList<ByteArray>()
        var i = 0
        while (buffer.size - i >= 8) {
            if ((buffer[i].toInt() and 0xFF) == SPDBLEConstants.HEADER_BYTE_0 &&
                (buffer[i + 1].toInt() and 0xFF) == SPDBLEConstants.HEADER_BYTE_1 &&
                (buffer[i + 2].toInt() and 0xFF) == SPDBLEConstants.REPLY_DIRECTION
            ) {
                val len = buffer[i + 4].toInt() and 0xFF
                if (len in 1..128) {
                    val totalLen = len + 7
                    if (buffer.size - i < totalLen) {
                        break
                    }
                    val candidate = buffer.copyOfRange(i, i + totalLen)
                    if (SPDChecksum.isValidReplyFrame(candidate)) {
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
        if (buffer.size < 8) {
            val sync = buffer.indexOfFirst { (it.toInt() and 0xFF) == SPDBLEConstants.HEADER_BYTE_0 }
            if (sync > 0) {
                dropped += sync
                buffer = buffer.copyOfRange(sync, buffer.size)
            } else if (sync < 0 && buffer.isNotEmpty()) {
                dropped += buffer.size
                buffer = ByteArray(0)
            }
        }
        return FeedResult(frames, dropped)
    }
}

class SPDControllerDriver : ExternalControllerDriver {
    companion object {
        val BLE_PROFILE = ControllerBLEProfile(
            preferredServiceUUIDs = listOf(SPDBLEConstants.PRIMARY_SERVICE_UUID),
            fallbackServiceUUIDs = SPDBLEConstants.FALLBACK_SERVICE_UUIDS,
            preferredNotifyUUIDs = SPDBLEConstants.PREFERRED_NOTIFY_UUIDS,
            preferredWriteUUIDs = SPDBLEConstants.PREFERRED_WRITE_UUIDS,
            nameHintPrefixes = listOf("HW_", "SPD"),
            skipMtuRequest = true,
            usesRandomAddressPerBoot = true,
            allowAnyNotifyCharacteristicFallback = true
        )

        private val POLL_ROTATION = listOf(
            SPDBLEConstants.CMD_REALTIME_CORE,
            SPDBLEConstants.CMD_REALTIME_STATUS_GEAR,
            SPDBLEConstants.CMD_REALTIME_CORE,
            SPDBLEConstants.CMD_REALTIME_FAULT_TEMP
        )

        fun looksLikeSPDDeviceName(rawName: String): Boolean {
            val upper = rawName.trim().uppercase()
            if (upper.isEmpty()) return false
            if (SPDBLEConstants.EXCLUDED_NAME_KEYWORDS.any { upper.contains(it) }) return false
            if (SPDBLEConstants.KNOWN_NAME_KEYWORDS.any { upper.contains(it) }) return true

            val tokens = ArrayList<String>()
            val sb = StringBuilder()
            for (ch in upper) {
                if (ch in '0'..'9' || ch in 'A'..'Z') {
                    sb.append(ch)
                } else if (sb.isNotEmpty()) {
                    tokens.add(sb.toString())
                    sb.setLength(0)
                }
            }
            if (sb.isNotEmpty()) tokens.add(sb.toString())
            return tokens.contains("SPD") || (tokens.firstOrNull()?.startsWith("SPD") == true)
        }

        fun computeSpeed(
            rawRpm: Int,
            controllerSpeedKmh: Int?,
            config: ExternalControllerConfig
        ): Pair<Double, Double> {
            val motorRpm = abs(rawRpm).toDouble()
            val wheelRpm = motorRpm / max(0.2, config.gearRatio)
            val rpmSpeedKmh = max(0.0, (wheelRpm * config.wheelCircumferenceMeters * 60.0 / 1000.0) * config.speedCalibrationFactor)

            val manualGeometry = config.manualOverrideWheelCircumference || config.manualOverrideGearRatio
            if (!manualGeometry && controllerSpeedKmh != null && controllerSpeedKmh >= 0) {
                if (controllerSpeedKmh > 0 || abs(rawRpm) < 60) {
                    return motorRpm to max(0.0, controllerSpeedKmh.toDouble() * config.speedCalibrationFactor)
                }
            }
            return motorRpm to rpmSpeedKmh
        }
    }

    override val kind: ExternalControllerKind = ExternalControllerKind.SPD
    override val bleProfile: ControllerBLEProfile = BLE_PROFILE
    override val preferredTickIntervalSec: Double = 0.05
    override val extraHandshakeGraceSec: Double = 2.0
    override val supportsWriteModeAutoFlip: Boolean = true

    private val accumulator = SPDFrameAccumulator()
    private var pollCursor = 0
    private var lastControllerSpeedKmh: Int? = null
    private var cachedMotorTempC: Int? = null
    private var cachedGear: Int? = null
    private var cachedBrakeActive = false
    private var cachedFaultFlags = 0
    private var lastDetectedLabel: String? = null

    override fun reset() {
        accumulator.reset()
        pollCursor = 0
        lastControllerSpeedKmh = null
        cachedMotorTempC = null
        cachedGear = null
        cachedBrakeActive = false
        cachedFaultFlags = 0
        lastDetectedLabel = null
    }

    override fun matchesDiscoveredDevice(device: BLEDiscoveredDevice): Boolean {
        if (device.isNinebotCandidate) return false
        val rawName = if (device.nameSource == BLEDiscoveredDevice.NameSource.PLACEHOLDER) "" else device.name
        val upperName = rawName.trim().uppercase()
        if (upperName.isNotEmpty()) {
            if (SPDBLEConstants.EXCLUDED_NAME_KEYWORDS.any { upperName.contains(it) }) return false
            if (looksLikeSPDDeviceName(rawName)) return true
        }
        val upperUuids = device.advertisedServiceUUIDs.map { it.uppercase() }
        return upperUuids.any { it == SPDBLEConstants.PRIMARY_SERVICE_UUID || it == "F1F0" }
    }

    override fun recomputeDerivedMetrics(
        current: ExternalControllerTelemetry,
        config: ExternalControllerConfig
    ): ExternalControllerTelemetry {
        var t = current
        t.rawRpm?.let { raw ->
            val (rpm, kmh) = computeSpeed(raw, lastControllerSpeedKmh, config)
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
        ControllerOutboundFrame(SPDBLEConstants.CMD_INFO_MODEL, delayAfterMs = 120),
        ControllerOutboundFrame(SPDBLEConstants.CMD_INFO_SOFT_VERSION, delayAfterMs = 120),
        ControllerOutboundFrame(SPDBLEConstants.CMD_REALTIME_CORE, delayAfterMs = 0)
    )

    override fun makeReadOnlyKeepaliveIfNeeded(
        uptimeSec: Double,
        connectedAtUptimeSec: Double,
        lastValidFrameUptimeSec: Double?,
        lastKeepaliveUptimeSec: Double?
    ): ByteArray? {
        if (lastKeepaliveUptimeSec != null && (uptimeSec - lastKeepaliveUptimeSec) < (SPDBLEConstants.ACTIVE_POLL_INTERVAL_SEC - 0.01)) {
            return null
        }
        return SPDBLEConstants.CMD_REALTIME_CORE
    }

    override fun nextReadOnlyFrames(
        uptimeSec: Double,
        connectedAtUptimeSec: Double,
        lastValidFrameUptimeSec: Double?,
        lastWriteUptimeSec: Double?,
        currentTelemetry: ExternalControllerTelemetry,
        config: ExternalControllerConfig
    ): ControllerTickPlan {
        if (connectedAtUptimeSec > 0.0 && (uptimeSec - connectedAtUptimeSec) < 0.25) {
            return ControllerTickPlan.NONE
        }
        val lowSpeed = lastValidFrameUptimeSec != null && (currentTelemetry.speedKmh ?: 0.0) < 3.0
        val interval = if (lowSpeed) SPDBLEConstants.IDLE_POLL_INTERVAL_SEC else SPDBLEConstants.ACTIVE_POLL_INTERVAL_SEC
        if (lastWriteUptimeSec != null && (uptimeSec - lastWriteUptimeSec) < (interval - 0.01)) {
            return ControllerTickPlan.NONE
        }
        val pkt = POLL_ROTATION[pollCursor % POLL_ROTATION.size]
        pollCursor = (pollCursor + 1) % POLL_ROTATION.size
        return ControllerTickPlan(frames = listOf(ControllerOutboundFrame(pkt)))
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

        val label = "SPD(0A55)"
        var t = current
        var validCount = 0
        var speedUpdated = false
        var telUpdated = false
        var autoUpdated = false
        var diagMsg: String? = null

        for (frame in fed.frames) {
            val cmd = frame[3].toInt() and 0xFF
            if (cmd == SPDBLEConstants.CMD_ERROR_05 ||
                cmd == SPDBLEConstants.CMD_ERROR_A5 ||
                cmd == SPDBLEConstants.CMD_PASSWORD_DELETE_NOTICE
            ) {
                continue
            }

            val featureId = frame[5].toInt() and 0xFF
            val content = frame.copyOfRange(6, frame.size - 2)

            when (cmd) {
                SPDBLEConstants.CMD_READ_INFO -> {
                    if (featureId == 0x01) {
                        val model = formatControllerModel(content)
                        if (model != null) {
                            validCount += 1
                            val merged = t.autoParams.merged(ExternalControllerAutoParams(controllerModel = model))
                            if (merged != t.autoParams) {
                                t = t.copy(autoParams = merged)
                                autoUpdated = true
                            }
                        }
                    } else if (featureId == 0x04) {
                        val fw = sanitizeAscii(content)
                        if (!fw.isNullOrEmpty()) {
                            validCount += 1
                            val merged = t.autoParams.merged(ExternalControllerAutoParams(firmwareVersion = fw))
                            if (merged != t.autoParams) {
                                t = t.copy(autoParams = merged)
                                autoUpdated = true
                            }
                        }
                    }
                }

                SPDBLEConstants.CMD_READ_REALTIME -> {
                    val regCount = content.size / 2
                    if (regCount < 1) continue

                    if (featureId == 0x01 && regCount >= 6) {
                        val rawRpm = s16LE(content, 0)
                        val ctrlSpeedKmh = u16LE(content, 2)
                        val voltageVolts = u16LE(content, 4) / 10.0
                        val busCurrentAmps = s16LE(content, 6) / 10.0
                        val phaseCurrentAmps = u16LE(content, 8) / 10.0
                        val mosTempC = s16LE(content, 10)

                        if (voltageVolts !in 10.0..320.0 ||
                            abs(busCurrentAmps) > 1500.0 ||
                            abs(rawRpm) > 25_000 ||
                            ctrlSpeedKmh > 300 ||
                            mosTempC !in -50..220
                        ) {
                            continue
                        }

                        validCount += 1
                        lastControllerSpeedKmh = ctrlSpeedKmh
                        val (rpm, kmh) = computeSpeed(rawRpm, ctrlSpeedKmh, config)
                        val watts = voltageVolts * busCurrentAmps
                        val nextPeakP = max(t.peakPowerWatts, watts)
                        val nextPeakR = min(t.peakRegenWatts, watts)
                        val nextPhase = if (phaseCurrentAmps <= 3200.0) phaseCurrentAmps else t.phaseACurrentAmps

                        t = t.copy(
                            rawRpm = rawRpm,
                            motorRpm = rpm,
                            speedKmh = kmh,
                            phaseACurrentAmps = nextPhase,
                            packVoltageVolts = voltageVolts,
                            lineCurrentAmps = busCurrentAmps,
                            powerWatts = watts,
                            peakPowerWatts = nextPeakP,
                            peakRegenWatts = nextPeakR,
                            controllerTempC = mosTempC,
                            motorTempC = cachedMotorTempC ?: t.motorTempC,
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
                    } else if (featureId == 0x07 && regCount >= 3) {
                        val motorTempC = s16LE(content, 0)
                        val faultLo = u16LE(content, 2)
                        val faultHi = u16LE(content, 4)
                        validCount += 1
                        if (motorTempC in -50..260) {
                            cachedMotorTempC = motorTempC
                        }
                        cachedFaultFlags = if (faultHi != 0) (faultLo or 0x8000) else faultLo
                        t = t.copy(
                            motorTempC = cachedMotorTempC ?: t.motorTempC,
                            faultFlags = cachedFaultFlags,
                            lastUpdatedMs = nowMs
                        )
                        telUpdated = true
                    } else if (featureId == 0x0C && regCount >= 3) {
                        val statusBits = u16LE(content, 0)
                        val gearVal = u16LE(content, 2)
                        validCount += 1
                        cachedBrakeActive = (statusBits and (1 shl 4)) != 0
                        if (gearVal in 0..15) {
                            cachedGear = gearVal
                        }
                        t = t.copy(
                            brakeActive = cachedBrakeActive,
                            gear = cachedGear ?: t.gear,
                            lastUpdatedMs = nowMs
                        )
                        telUpdated = true
                    } else if (featureId == 0x0A && regCount >= 2) {
                        validCount += 1
                    }
                }
            }
        }

        if (telUpdated && lastDetectedLabel != label) {
            lastDetectedLabel = label
            diagMsg = "SPD 协议已锁定：$label"
        }

        return ControllerDecodeResult(
            telemetry = t,
            validFrames = validCount,
            droppedBytes = fed.droppedBytes,
            speedUpdated = speedUpdated,
            telemetryUpdated = telUpdated,
            autoParamsUpdated = autoUpdated,
            protocolLabel = if (telUpdated) label else null,
            diagnosticMessage = diagMsg
        )
    }

    private fun u16LE(b: ByteArray, offset: Int): Int =
        (b[offset].toInt() and 0xFF) or ((b[offset + 1].toInt() and 0xFF) shl 8)

    private fun s16LE(b: ByteArray, offset: Int): Int =
        u16LE(b, offset).toShort().toInt()

    private fun sanitizeAscii(bytes: ByteArray): String? {
        val sb = StringBuilder()
        for (raw in bytes) {
            val v = raw.toInt() and 0xFF
            if (v == 0) break
            if (v in 0x20..0x7E) sb.append(v.toChar())
        }
        val s = sb.toString().trim()
        return s.ifEmpty { null }
    }

    private fun formatControllerModel(bytes: ByteArray): String? {
        val printable = ArrayList<Byte>()
        for (raw in bytes) {
            val v = raw.toInt() and 0xFF
            if (v == 0) break
            if (v in 0x20..0x7E) printable.add(raw)
        }
        if (printable.size < 3) return null
        if (printable.size >= 11 && !printable.contains(0x2D.toByte())) {
            printable.add(3, 0x2D.toByte())
            if (printable.size >= 11) {
                printable.add(11, 0x2D.toByte())
            }
        }
        val out = ByteArrayOutputStream(printable.size)
        for (b in printable) out.write(b.toInt() and 0xFF)
        val s = out.toString(Charsets.UTF_8.name()).trim()
        return if (s.length >= 3) s.take(24) else null
    }
}

object MockSPDFrameBuilder {
    fun buildRealtimeReply(startFeatureId: Int, registerValues: IntArray): ByteArray {
        val body = ByteArray(4 + registerValues.size * 2)
        body[0] = SPDBLEConstants.REPLY_DIRECTION.toByte()
        body[1] = SPDBLEConstants.CMD_READ_REALTIME.toByte()
        body[2] = ((1 + registerValues.size * 2) and 0xFF).toByte()
        body[3] = (startFeatureId and 0xFF).toByte()
        for (i in registerValues.indices) {
            val w = registerValues[i] and 0xFFFF
            body[4 + i * 2] = (w and 0xFF).toByte()
            body[5 + i * 2] = ((w ushr 8) and 0xFF).toByte()
        }
        return SPDChecksum.buildFrame(body)
    }

    fun buildCoreRealtimeReply(
        rpm: Int,
        speedKmh: Int,
        voltageVolts: Double,
        busCurrentAmps: Double,
        phaseCurrentAmps: Double,
        mosTempC: Int
    ): ByteArray {
        val rpmU = max(-32768, min(32767, rpm)).toShort().toInt() and 0xFFFF
        val spdU = max(0, min(65535, speedKmh))
        val voltU = max(0, min(65535, (voltageVolts * 10.0).roundToInt()))
        val busU = max(-32768, min(32767, (busCurrentAmps * 10.0).roundToInt())).toShort().toInt() and 0xFFFF
        val phaseU = max(0, min(65535, (phaseCurrentAmps * 10.0).roundToInt()))
        val mosU = max(-32768, min(32767, mosTempC)).toShort().toInt() and 0xFFFF
        return buildRealtimeReply(
            startFeatureId = 0x01,
            registerValues = intArrayOf(rpmU, spdU, voltU, busU, phaseU, mosU)
        )
    }

    fun buildFaultTempReply(motorTempC: Int, faultBits32: Long = 0L): ByteArray {
        val motU = max(-32768, min(32767, motorTempC)).toShort().toInt() and 0xFFFF
        val faultLo = (faultBits32 and 0xFFFFL).toInt()
        val faultHi = ((faultBits32 ushr 16) and 0xFFFFL).toInt()
        return buildRealtimeReply(startFeatureId = 0x07, registerValues = intArrayOf(motU, faultLo, faultHi))
    }

    fun buildStatusGearReply(statusBits: Int = 0x0001, gear: Int = 2, throttlePercent: Int = 30): ByteArray {
        val gearU = max(0, min(15, gear))
        val thrU = max(0, min(100, throttlePercent))
        return buildRealtimeReply(startFeatureId = 0x0C, registerValues = intArrayOf(statusBits and 0xFFFF, gearU, thrU))
    }

    fun buildInfoReply(featureId: Int, asciiText: String): ByteArray {
        val ascii = asciiText.toByteArray(Charsets.UTF_8)
        val body = ByteArray(4 + ascii.size)
        body[0] = SPDBLEConstants.REPLY_DIRECTION.toByte()
        body[1] = SPDBLEConstants.CMD_READ_INFO.toByte()
        body[2] = ((1 + ascii.size) and 0xFF).toByte()
        body[3] = (featureId and 0xFF).toByte()
        System.arraycopy(ascii, 0, body, 4, ascii.size)
        return SPDChecksum.buildFrame(body)
    }
}
