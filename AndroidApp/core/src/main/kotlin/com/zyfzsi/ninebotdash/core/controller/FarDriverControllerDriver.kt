// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.controller

import com.zyfzsi.ninebotdash.core.ble.BLEDiscoveredDevice
import kotlin.math.PI
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt

object FarDriverBLEConstants {
    const val SERVICE_UUID = "0000FFE0-0000-1000-8000-00805F9B34FB"
    const val CHARACTERISTIC_UUID = "0000FFEC-0000-1000-8000-00805F9B34FB"

    val FALLBACK_SERVICE_UUIDS = listOf(
        "0000FF00-0000-1000-8000-00805F9B34FB",
        "0000FFF0-0000-1000-8000-00805F9B34FB",
        "0000FF01-0000-1000-8000-00805F9B34FB",
        "0000FFB0-0000-1000-8000-00805F9B34FB",
        "0000FFD0-0000-1000-8000-00805F9B34FB"
    )
    val FALLBACK_NOTIFY_UUIDS = listOf(
        "0000FFE1-0000-1000-8000-00805F9B34FB",
        "0000FF01-0000-1000-8000-00805F9B34FB",
        "0000FFF1-0000-1000-8000-00805F9B34FB"
    )
    val PREFERRED_WRITE_UUIDS = listOf(
        "0000FFE2-0000-1000-8000-00805F9B34FB",
        "0000FF02-0000-1000-8000-00805F9B34FB",
        "0000FFEC-0000-1000-8000-00805F9B34FB",
        "0000FFE1-0000-1000-8000-00805F9B34FB",
        "0000FF01-0000-1000-8000-00805F9B34FB",
        "0000FFF2-0000-1000-8000-00805F9B34FB",
        "0000FFF1-0000-1000-8000-00805F9B34FB"
    )

    const val FRAME_MAGIC = 0xAA
    const val FRAME_LENGTH = 16

    /** Strictly read-only keep-alive poll frame (never modifies any controller parameter). */
    val READ_ONLY_KEEPALIVE_PACKET = byteArrayOf(
        0xAA.toByte(), 0x13, 0xEC.toByte(), 0x07, 0x09, 0x5F, 0x18, 0xE7.toByte()
    )

    val FLASH_READ_ADDR = intArrayOf(
        0xE2, 0xE8, 0xEE, 0x00, 0x06, 0x0C, 0x12,
        0xE2, 0xE8, 0xEE, 0x18, 0x1E, 0x24, 0x2A,
        0xE2, 0xE8, 0xEE, 0x30, 0x5D, 0x63, 0x69,
        0xE2, 0xE8, 0xEE, 0x7C, 0x82, 0x88, 0x8E,
        0xE2, 0xE8, 0xEE, 0x94, 0x9A, 0xA0, 0xA6,
        0xE2, 0xE8, 0xEE, 0xAC, 0xB2, 0xB8, 0xBE,
        0xE2, 0xE8, 0xEE, 0xC4, 0xCA, 0xD0,
        0xE2, 0xE8, 0xEE, 0xD6, 0xDC, 0xF4, 0xFA
    )

    val KNOWN_NAME_KEYWORDS = listOf(
        "YUANQU", "FARDRIVER", "FD-", "ND72", "ND84", "ND96", "CONTROLDM", "HMSOFT", "BT05"
    )

    val EXCLUDED_NAME_KEYWORDS = listOf(
        "ANT@", "ANT-", "ANT_", "ANTBLE", "AUSI", "APT", "ANPEI", "LINGBO", "LBMC", "SUNIU", "速牛", "HW_", "HOBBYWING", "好盈",
        "VITMC", "BLE_VIT", "YANXIN", "雁鑫",
        "JK-", "JK_", "JBD", "DALY",
        "HBB", "LEDDMX", "LEDLIKE", "NINEBOT", "SEGWAY", "AIMA", "YADEA", "YD_", "TCL_"
    )
}

object FarDriverChecksum {
    fun computeNewFormatCRC(bytes: ByteArray, length: Int = 14): Int {
        val n = min(length, bytes.size)
        var crc = 0x7F3C
        for (i in 0 until n) {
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

    fun computeLegacySum(bytes: ByteArray, length: Int = 14): Int {
        val n = min(length, bytes.size)
        var sum = 0
        for (i in 0 until n) {
            sum += (bytes[i].toInt() and 0xFF)
        }
        return sum and 0xFFFF
    }

    fun isNewFormat(frame: ByteArray): Boolean =
        frame.size >= 2 && ((frame[1].toInt() and 0xC0) == 0x80)

    fun isLegacyFormat(frame: ByteArray): Boolean {
        if (frame.size < 2) return false
        val b1 = frame[1].toInt() and 0xFF
        return (b1 and 0x80) == 0 && b1 <= 0x36
    }

    fun isValidFrame(frame: ByteArray): Boolean {
        if (frame.size != FarDriverBLEConstants.FRAME_LENGTH) return false
        if ((frame[0].toInt() and 0xFF) != FarDriverBLEConstants.FRAME_MAGIC) return false
        if (isNewFormat(frame)) {
            val expected = computeNewFormatCRC(frame, 14)
            val actual = (frame[14].toInt() and 0xFF) or ((frame[15].toInt() and 0xFF) shl 8)
            return expected == actual
        }
        if (isLegacyFormat(frame)) {
            val expected = computeLegacySum(frame, 14)
            val actual = ((frame[14].toInt() and 0xFF) shl 8) or (frame[15].toInt() and 0xFF)
            return expected == actual
        }
        return false
    }
}

class FarDriverFrameAccumulator(maxBufferBytes: Int = 512) {
    private val cap = max(64, maxBufferBytes)
    private val buffer = ArrayList<Byte>(64)

    data class FeedResult(
        val frames: List<ByteArray>,
        val droppedBytes: Int,
        val sawATVersion: Boolean
    )

    fun reset() {
        buffer.clear()
    }

    fun feed(chunk: ByteArray): FeedResult {
        if (chunk.isEmpty()) return FeedResult(emptyList(), 0, false)
        if (chunk.size >= 10) {
            val txt = runCatching { String(chunk, Charsets.US_ASCII).trim() }.getOrNull()
            if (txt == "AT+VERSION") {
                return FeedResult(emptyList(), 0, true)
            }
        }

        for (b in chunk) buffer.add(b)
        if (buffer.size > cap) {
            val excess = buffer.size - cap
            buffer.subList(0, excess).clear()
        }

        val frames = ArrayList<ByteArray>()
        var dropped = 0
        var i = 0
        while (buffer.size - i >= FarDriverBLEConstants.FRAME_LENGTH) {
            if ((buffer[i].toInt() and 0xFF) == FarDriverBLEConstants.FRAME_MAGIC) {
                val cand = ByteArray(FarDriverBLEConstants.FRAME_LENGTH) { buffer[i + it] }
                if (FarDriverChecksum.isValidFrame(cand)) {
                    frames.add(cand)
                    i += FarDriverBLEConstants.FRAME_LENGTH
                    continue
                }
            }
            dropped += 1
            i += 1
        }
        if (i > 0) {
            buffer.subList(0, i).clear()
        }
        val firstSync = buffer.indexOfFirst { (it.toInt() and 0xFF) == FarDriverBLEConstants.FRAME_MAGIC }
        if (firstSync > 0) {
            dropped += firstSync
            buffer.subList(0, firstSync).clear()
        } else if (firstSync < 0 && buffer.isNotEmpty()) {
            dropped += buffer.size
            buffer.clear()
        }
        return FeedResult(frames, dropped, false)
    }
}

class FarDriverControllerDriver : ExternalControllerDriver {
    companion object {
        val BLE_PROFILE = ControllerBLEProfile(
            preferredServiceUUIDs = listOf(FarDriverBLEConstants.SERVICE_UUID),
            fallbackServiceUUIDs = FarDriverBLEConstants.FALLBACK_SERVICE_UUIDS,
            preferredNotifyUUIDs = listOf(FarDriverBLEConstants.CHARACTERISTIC_UUID) + FarDriverBLEConstants.FALLBACK_NOTIFY_UUIDS,
            preferredWriteUUIDs = FarDriverBLEConstants.PREFERRED_WRITE_UUIDS,
            nameHintPrefixes = FarDriverBLEConstants.KNOWN_NAME_KEYWORDS,
            skipMtuRequest = true,
            usesRandomAddressPerBoot = true,
            allowAnyNotifyCharacteristicFallback = true
        )

        fun computeSpeed(rawRpm: Int, config: ExternalControllerConfig): Pair<Double, Double> {
            val positiveRaw = max(0, rawRpm).toDouble()
            val poles = max(1, config.motorPolePairs)
            val motorRpm = if (poles >= 16) (positiveRaw * 4.0 / poles.toDouble()) else positiveRaw
            val wheelRpm = motorRpm / max(0.2, config.gearRatio)
            val speedKmh = (wheelRpm * config.wheelCircumferenceMeters * 60.0 / 1000.0) * config.speedCalibrationFactor
            return motorRpm to max(0.0, speedKmh)
        }

        fun computeTireCircumferenceMeters(
            rimInches: Int,
            widthMm: Int,
            aspectRatioPercent: Int
        ): Double? {
            if (rimInches !in 6..26 || widthMm !in 50..220 || aspectRatioPercent !in 30..110) {
                return null
            }
            val diameterMm = rimInches * 25.4 + 2.0 * (widthMm * aspectRatioPercent / 100.0)
            val circMeters = PI * diameterMm / 1000.0
            return if (circMeters in 0.60..2.60) circMeters else null
        }
    }

    override val kind: ExternalControllerKind = ExternalControllerKind.FARDRIVER
    override val bleProfile: ControllerBLEProfile = BLE_PROFILE

    private val accumulator = FarDriverFrameAccumulator()
    private var modelPartA0: String? = null
    private var modelPartA6: String? = null
    private var lastDetectedFormat: String? = null

    override fun reset() {
        accumulator.reset()
        modelPartA0 = null
        modelPartA6 = null
        lastDetectedFormat = null
    }

    override fun matchesDiscoveredDevice(device: BLEDiscoveredDevice): Boolean {
        if (device.isNinebotCandidate || YanxinBLEConstants.hasManufacturerSignature(device.manufacturerDataHex)) return false
        val rawName = if (device.nameSource == BLEDiscoveredDevice.NameSource.PLACEHOLDER) "" else device.name
        val upperName = rawName.trim().uppercase()
        if (upperName.isNotEmpty()) {
            if (FarDriverBLEConstants.EXCLUDED_NAME_KEYWORDS.any { upperName.contains(it) }) {
                return false
            }
            if (FarDriverBLEConstants.KNOWN_NAME_KEYWORDS.any { upperName.contains(it) }) {
                return true
            }
            return false
        }
        val upperUuids = device.advertisedServiceUUIDs.map { it.uppercase() }
        return upperUuids.any { it == FarDriverBLEConstants.SERVICE_UUID || it == "FFE0" }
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

    override fun ingestNotification(
        chunk: ByteArray,
        current: ExternalControllerTelemetry,
        config: ExternalControllerConfig,
        nowMs: Long,
        uptimeSec: Double
    ): ControllerDecodeResult {
        val fed = accumulator.feed(chunk)
        if (fed.sawATVersion) {
            return ControllerDecodeResult(
                telemetry = current,
                validFrames = 0,
                droppedBytes = fed.droppedBytes,
                diagnosticMessage = "远驱蓝牙模块返回 AT+VERSION（当前未处于数据透传模式）"
            )
        }
        if (fed.frames.isEmpty()) {
            return ControllerDecodeResult(telemetry = current, validFrames = 0, droppedBytes = fed.droppedBytes)
        }

        var t = current
        var speedUpdated = false
        var telUpdated = false
        var autoUpdated = false
        var activeProtoLabel: String? = null

        for (frame in fed.frames) {
            if (FarDriverChecksum.isNewFormat(frame)) {
                val label = "新格式(CRC16)"
                activeProtoLabel = label
                t = t.copy(detectedProtocolLabel = label)
                val res = decodeNewFrame(frame, t, config, nowMs, uptimeSec)
                t = res.telemetry
                speedUpdated = speedUpdated || res.speed
                telUpdated = telUpdated || res.tel
                autoUpdated = autoUpdated || res.auto
            } else if (FarDriverChecksum.isLegacyFormat(frame)) {
                val label = "旧格式(Sum16)"
                activeProtoLabel = label
                t = t.copy(detectedProtocolLabel = label)
                val res = decodeLegacyFrame(frame, t, config, nowMs, uptimeSec)
                t = res.telemetry
                speedUpdated = speedUpdated || res.speed
                telUpdated = telUpdated || res.tel
                autoUpdated = autoUpdated || res.auto
            }
        }

        var diagMsg: String? = null
        if (activeProtoLabel != null && activeProtoLabel != lastDetectedFormat) {
            lastDetectedFormat = activeProtoLabel
            diagMsg = "远驱协议自动识别为：$activeProtoLabel"
        }

        return ControllerDecodeResult(
            telemetry = t,
            validFrames = fed.frames.size,
            droppedBytes = fed.droppedBytes,
            speedUpdated = speedUpdated,
            telemetryUpdated = telUpdated,
            autoParamsUpdated = autoUpdated,
            protocolLabel = activeProtoLabel,
            diagnosticMessage = diagMsg
        )
    }

    override fun makeReadOnlyKeepaliveIfNeeded(
        uptimeSec: Double,
        connectedAtUptimeSec: Double,
        lastValidFrameUptimeSec: Double?,
        lastKeepaliveUptimeSec: Double?
    ): ByteArray? {
        if (lastKeepaliveUptimeSec != null && (uptimeSec - lastKeepaliveUptimeSec) < 1.2) {
            return null
        }
        return if (lastValidFrameUptimeSec != null) {
            if ((uptimeSec - lastValidFrameUptimeSec) >= 1.8) FarDriverBLEConstants.READ_ONLY_KEEPALIVE_PACKET else null
        } else {
            if ((uptimeSec - connectedAtUptimeSec) >= 2.2) FarDriverBLEConstants.READ_ONLY_KEEPALIVE_PACKET else null
        }
    }

    private data class FramePatch(
        val telemetry: ExternalControllerTelemetry,
        val speed: Boolean = false,
        val tel: Boolean = false,
        val auto: Boolean = false
    )

    private fun decodeNewFrame(
        f: ByteArray,
        current: ExternalControllerTelemetry,
        config: ExternalControllerConfig,
        nowMs: Long,
        uptimeSec: Double
    ): FramePatch {
        val index = f[1].toInt() and 0x3F
        if (index >= FarDriverBLEConstants.FLASH_READ_ADDR.size) return FramePatch(current)
        val addr = FarDriverBLEConstants.FLASH_READ_ADDR[index]
        val p = f.copyOfRange(2, 14)
        var t = current

        return when (addr) {
            0xE2 -> {
                val gear = (((p[0].toInt() and 0xFF) ushr 2) and 0x03) + 1
                val faults = (p[2].toInt() and 0xFF) or (((p[3].toInt() and 0x7F) shl 8))
                val brake = (p[3].toInt() and 0x80) != 0
                val rawRpm = s16LE(p, 6)
                val (rpm, kmh) = computeSpeed(rawRpm, config)
                FramePatch(
                    telemetry = t.copy(
                        gear = gear,
                        faultFlags = faults,
                        brakeActive = brake,
                        rawRpm = rawRpm,
                        motorRpm = rpm,
                        speedKmh = kmh,
                        lastSpeedUpdatedMs = nowMs,
                        lastSpeedUpdatedUptimeSec = uptimeSec,
                        lastUpdatedMs = nowMs
                    ),
                    speed = true,
                    tel = true
                )
            }

            0xE8 -> {
                var changed = false
                val volts = u16LE(p, 0) / 10.0
                val amps = s16LE(p, 4) / 4.0
                if (volts in 15.0..135.0) {
                    t = t.copy(packVoltageVolts = volts)
                    changed = true
                }
                if (amps in -350.0..650.0) {
                    t = t.copy(lineCurrentAmps = amps)
                    changed = true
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
                    changed = true
                }
                if (changed) t = t.copy(lastUpdatedMs = nowMs)
                FramePatch(telemetry = t, tel = changed)
            }

            0xEE -> {
                val rawA = ((p[4].toInt() and 0xFF) shl 16) or ((p[5].toInt() and 0xFF) shl 8) or (p[6].toInt() and 0xFF)
                val rawC = ((p[7].toInt() and 0xFF) shl 16) or ((p[8].toInt() and 0xFF) shl 8) or (p[9].toInt() and 0xFF)
                FramePatch(
                    telemetry = t.copy(
                        phaseACurrentAmps = 1.953125 * sqrt(rawA.toDouble()),
                        phaseCCurrentAmps = 1.953125 * sqrt(rawC.toDouble()),
                        lastUpdatedMs = nowMs
                    ),
                    tel = true
                )
            }

            0xD6 -> {
                val mos = s16LE(p, 10)
                if (mos in -40..160) {
                    FramePatch(telemetry = t.copy(controllerTempC = mos, lastUpdatedMs = nowMs), tel = true)
                } else {
                    FramePatch(t)
                }
            }

            0xF4 -> {
                var changed = false
                val mTemp = s16LE(p, 0)
                if (mTemp in -40..220) {
                    t = t.copy(motorTempC = mTemp)
                    changed = true
                }
                val soc = p[3].toInt() and 0xFF
                if (soc in 1..100) {
                    t = t.copy(batteryPercent = soc)
                    changed = true
                } else if (soc == 0 && t.batteryPercent != null) {
                    t = t.copy(batteryPercent = null)
                    changed = true
                }
                if (changed) t = t.copy(lastUpdatedMs = nowMs)
                FramePatch(telemetry = t, tel = changed)
            }

            0x12 -> {
                val poles = (p[4].toInt() and 0xFF).takeIf { it in 2..64 }
                val ratedV = (u16LE(p, 10) / 10.0).takeIf { it in 24.0..125.0 }
                applyAutoPatch(t, ExternalControllerAutoParams(motorPolePairs = poles, ratedVoltageVolts = ratedV))
            }

            0x18 -> {
                val maxLine = (u16LE(p, 2) / 4.0).takeIf { it in 10.0..650.0 }
                val capAh = u16LE(p, 8).toDouble().takeIf { it in 5.0..300.0 }
                applyAutoPatch(t, ExternalControllerAutoParams(maxLineCurrentAmps = maxLine, ratedBatteryCapacityAh = capAh))
            }

            0x82 -> {
                val fw = (p[9].toInt() and 0xFF).takeIf { it > 0 }?.let { "FW $it" }
                applyAutoPatch(t, ExternalControllerAutoParams(firmwareVersion = fw))
            }

            0xA0 -> {
                val part = sanitizeAscii(p, 2, 12)
                if (part.isNotEmpty()) {
                    modelPartA0 = part
                    val model = combinedModelName()
                    if (model != null) {
                        return applyAutoPatch(t, ExternalControllerAutoParams(controllerModel = model))
                    }
                }
                FramePatch(t)
            }

            0xA6 -> {
                val part = sanitizeAscii(p, 0, 10)
                if (part.isNotEmpty()) {
                    modelPartA6 = part
                    val model = combinedModelName()
                    if (model != null) {
                        return applyAutoPatch(t, ExternalControllerAutoParams(controllerModel = model))
                    }
                }
                FramePatch(t)
            }

            0xD0 -> {
                val wheelRatio = p[4].toInt() and 0xFF
                val wheelRadius = p[5].toInt() and 0xFF
                val wheelWidth = p[7].toInt() and 0xFF
                val circ = computeTireCircumferenceMeters(wheelRadius, wheelWidth, wheelRatio)
                val tireSpec = if (circ != null) "$wheelWidth/$wheelRatio-$wheelRadius" else null
                val effectivePoles = t.autoParams.motorPolePairs ?: config.motorPolePairs
                val rateRatioRaw = u16LE(p, 8)
                val gearRatio = if (effectivePoles < 16 && rateRatioRaw in 1000..20_000) {
                    rateRatioRaw / 1000.0
                } else {
                    null
                }
                applyAutoPatch(
                    t,
                    ExternalControllerAutoParams(
                        wheelCircumferenceMeters = circ,
                        tireSpecText = tireSpec,
                        gearRatio = gearRatio
                    )
                )
            }

            else -> FramePatch(t)
        }
    }

    private fun decodeLegacyFrame(
        f: ByteArray,
        current: ExternalControllerTelemetry,
        config: ExternalControllerConfig,
        nowMs: Long,
        uptimeSec: Double
    ): FramePatch {
        val index = f[1].toInt() and 0xFF
        var t = current
        return when (index) {
            0 -> {
                val gear = (f[4].toInt() and 0x03) + 1
                val faults = (f[8].toInt() and 0xFF) or ((f[9].toInt() and 0x7F) shl 8)
                val brake = (f[9].toInt() and 0x80) != 0
                val rawRpm = s16BE(f, 6)
                val (rpm, kmh) = computeSpeed(rawRpm, config)
                FramePatch(
                    telemetry = t.copy(
                        gear = gear,
                        faultFlags = faults,
                        brakeActive = brake,
                        rawRpm = rawRpm,
                        motorRpm = rpm,
                        speedKmh = kmh,
                        lastSpeedUpdatedMs = nowMs,
                        lastSpeedUpdatedUptimeSec = uptimeSec,
                        lastUpdatedMs = nowMs
                    ),
                    speed = true,
                    tel = true
                )
            }

            1 -> {
                var changed = false
                val volts = s16BE(f, 2) / 10.0
                val amps = s16BE(f, 4) / 4.0
                if (volts in 15.0..135.0) {
                    t = t.copy(packVoltageVolts = volts)
                    changed = true
                }
                if (amps in -350.0..650.0) {
                    t = t.copy(lineCurrentAmps = amps)
                    changed = true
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
                    changed = true
                }
                if (changed) t = t.copy(lastUpdatedMs = nowMs)
                FramePatch(telemetry = t, tel = changed)
            }

            2 -> {
                val rawA = ((f[2].toInt() and 0xFF) shl 16) or ((f[3].toInt() and 0xFF) shl 8) or (f[4].toInt() and 0xFF)
                val rawC = ((f[9].toInt() and 0xFF) shl 16) or ((f[10].toInt() and 0xFF) shl 8) or (f[11].toInt() and 0xFF)
                FramePatch(
                    telemetry = t.copy(
                        phaseACurrentAmps = 1.953125 * sqrt(rawA.toDouble()),
                        phaseCCurrentAmps = 1.953125 * sqrt(rawC.toDouble()),
                        lastUpdatedMs = nowMs
                    ),
                    tel = true
                )
            }

            4 -> {
                val mos = f[4].toInt()
                if (mos in -40..160) {
                    FramePatch(telemetry = t.copy(controllerTempC = mos, lastUpdatedMs = nowMs), tel = true)
                } else {
                    FramePatch(t)
                }
            }

            8 -> {
                val poles = (f[10].toInt() and 0xFF).takeIf { it in 2..64 }
                applyAutoPatch(t, ExternalControllerAutoParams(motorPolePairs = poles))
            }

            10 -> {
                val soc = f[10].toInt() and 0xFF
                if (soc in 1..100) {
                    FramePatch(telemetry = t.copy(batteryPercent = soc, lastUpdatedMs = nowMs), tel = true)
                } else if (soc == 0 && t.batteryPercent != null) {
                    FramePatch(telemetry = t.copy(batteryPercent = null, lastUpdatedMs = nowMs), tel = true)
                } else {
                    FramePatch(t)
                }
            }

            13 -> {
                var changed = false
                val mTemp = f[2].toInt()
                if (mTemp in -40..220) {
                    t = t.copy(motorTempC = mTemp, lastUpdatedMs = nowMs)
                    changed = true
                }
                val fw = (f[10].toInt() and 0xFF).takeIf { it > 0 }?.let { "FW $it" }
                val autoRes = applyAutoPatch(t, ExternalControllerAutoParams(firmwareVersion = fw))
                FramePatch(telemetry = autoRes.telemetry, tel = changed, auto = autoRes.auto)
            }

            else -> FramePatch(t)
        }
    }

    private fun applyAutoPatch(
        current: ExternalControllerTelemetry,
        patch: ExternalControllerAutoParams
    ): FramePatch {
        if (!patch.hasAnyValue) return FramePatch(current)
        val merged = current.autoParams.merged(patch)
        return if (merged != current.autoParams) {
            FramePatch(telemetry = current.copy(autoParams = merged), auto = true)
        } else {
            FramePatch(current)
        }
    }

    private fun combinedModelName(): String? {
        val raw = ((modelPartA0 ?: "") + (modelPartA6 ?: "")).trim()
        return if (raw.length >= 3) raw.take(20) else null
    }

    private fun sanitizeAscii(bytes: ByteArray, start: Int, end: Int): String {
        val sb = StringBuilder()
        for (i in start until min(end, bytes.size)) {
            val v = bytes[i].toInt() and 0xFF
            if (v == 0) break
            if (v in 0x20..0x7E) sb.append(v.toChar())
        }
        return sb.toString().trim()
    }

    private fun u16LE(b: ByteArray, off: Int): Int =
        (b[off].toInt() and 0xFF) or ((b[off + 1].toInt() and 0xFF) shl 8)

    private fun s16LE(b: ByteArray, off: Int): Int = u16LE(b, off).toShort().toInt()

    private fun u16BE(b: ByteArray, off: Int): Int =
        ((b[off].toInt() and 0xFF) shl 8) or (b[off + 1].toInt() and 0xFF)

    private fun s16BE(b: ByteArray, off: Int): Int = u16BE(b, off).toShort().toInt()
}

object MockFarDriverFrameBuilder {
    fun buildNewFrame(address: Int, fillPayload: (ByteArray) -> Unit): ByteArray {
        val index = FarDriverBLEConstants.FLASH_READ_ADDR.indexOfFirst { it == address }.coerceAtLeast(0)
        val frame = ByteArray(16)
        frame[0] = FarDriverBLEConstants.FRAME_MAGIC.toByte()
        frame[1] = (0x80 or (index and 0x3F)).toByte()
        val payload = ByteArray(12)
        fillPayload(payload)
        System.arraycopy(payload, 0, frame, 2, 12)
        val crc = FarDriverChecksum.computeNewFormatCRC(frame, 14)
        frame[14] = (crc and 0xFF).toByte()
        frame[15] = ((crc ushr 8) and 0xFF).toByte()
        return frame
    }

    fun buildLegacyFrame(index: Int, fillFrame: (ByteArray) -> Unit): ByteArray {
        val frame = ByteArray(16)
        frame[0] = FarDriverBLEConstants.FRAME_MAGIC.toByte()
        frame[1] = (index and 0x7F).toByte()
        fillFrame(frame)
        val sum = FarDriverChecksum.computeLegacySum(frame, 14)
        frame[14] = ((sum ushr 8) and 0xFF).toByte()
        frame[15] = (sum and 0xFF).toByte()
        return frame
    }

    fun newSpeedFrame(rawRpm: Int, gear: Int = 2, brake: Boolean = false): ByteArray =
        buildNewFrame(0xE2) { p ->
            p[0] = (((max(0, gear - 1)) and 0x03) shl 2).toByte()
            p[3] = if (brake) 0x80.toByte() else 0x00
            val u = rawRpm.toShort().toInt() and 0xFFFF
            p[6] = (u and 0xFF).toByte()
            p[7] = ((u ushr 8) and 0xFF).toByte()
        }

    fun newElectricalFrame(voltageVolts: Double, lineCurrentAmps: Double): ByteArray =
        buildNewFrame(0xE8) { p ->
            val vRaw = (voltageVolts * 10.0).roundToInt().coerceIn(0, 65535)
            val aRaw = (lineCurrentAmps * 4.0).roundToInt().coerceIn(-32768, 32767) and 0xFFFF
            p[0] = (vRaw and 0xFF).toByte()
            p[1] = ((vRaw ushr 8) and 0xFF).toByte()
            p[4] = (aRaw and 0xFF).toByte()
            p[5] = ((aRaw ushr 8) and 0xFF).toByte()
        }

    fun newMotorParamsFrame(polePairs: Int, ratedVoltageVolts: Double = 72.0): ByteArray =
        buildNewFrame(0x12) { p ->
            p[4] = polePairs.coerceIn(0, 255).toByte()
            val rv = (ratedVoltageVolts * 10.0).roundToInt().coerceIn(0, 65535)
            p[10] = (rv and 0xFF).toByte()
            p[11] = ((rv ushr 8) and 0xFF).toByte()
        }

    fun newWheelParamsFrame(
        rimInches: Int,
        widthMm: Int,
        aspectRatioPercent: Int,
        rateRatio: Int = 1000
    ): ByteArray = buildNewFrame(0xD0) { p ->
        p[4] = aspectRatioPercent.coerceIn(0, 255).toByte()
        p[5] = rimInches.coerceIn(0, 255).toByte()
        p[7] = widthMm.coerceIn(0, 255).toByte()
        val rr = rateRatio.coerceIn(0, 65535)
        p[8] = (rr and 0xFF).toByte()
        p[9] = ((rr ushr 8) and 0xFF).toByte()
    }

    fun newModelNameFrame(modelName: String): ByteArray =
        buildNewFrame(0xA0) { p ->
            val bytes = modelName.toByteArray(Charsets.US_ASCII)
            val n = min(10, bytes.size)
            System.arraycopy(bytes, 0, p, 2, n)
        }

    fun newSocAndMotorTempFrame(soc: Int, motorTempC: Int): ByteArray =
        buildNewFrame(0xF4) { p ->
            val mt = motorTempC.coerceIn(-40, 220).toShort().toInt() and 0xFFFF
            p[0] = (mt and 0xFF).toByte()
            p[1] = ((mt ushr 8) and 0xFF).toByte()
            p[3] = soc.coerceIn(0, 100).toByte()
        }

    fun newMosTempFrame(mosTempC: Int): ByteArray =
        buildNewFrame(0xD6) { p ->
            val t = mosTempC.coerceIn(-40, 160).toShort().toInt() and 0xFFFF
            p[10] = (t and 0xFF).toByte()
            p[11] = ((t ushr 8) and 0xFF).toByte()
        }
}
