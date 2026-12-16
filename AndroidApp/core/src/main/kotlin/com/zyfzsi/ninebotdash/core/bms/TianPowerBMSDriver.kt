// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.bms

import com.zyfzsi.ninebotdash.core.ble.BLEDiscoveredDevice
import java.io.ByteArrayOutputStream
import kotlin.math.min

/**
 * Read-only driver for TianPower (天邦达 / TianPwr `TP_*`) Smart BMS over BLE.
 * Exact 1:1 Kotlin port of Swift `TianPowerBMSDriver.swift`.
 * Reference: `patman15/aiobmsble` (`tianpwr_bms.py`, Apache-2.0).
 */
class TianPowerBMSDriver : BMSDriver {
    companion object {
        val BLE_PROFILE = BMSBLEProfile(
            preferredServiceUUIDs = listOf("FF00"),
            fallbackServiceUUIDs = emptyList(),
            preferredNotifyUUIDs = listOf("FF01"),
            preferredWriteUUIDs = listOf("FF02"),
            nameHintPrefixes = listOf("TP_", "TIANPWR"),
            manufacturerIds = emptyList(),
            skipMtuRequest = true,
            allowAnyNotifyCharacteristicFallback = true
        )

        val STATUS_COMMAND: ByteArray = byteArrayOf(0x55, 0x04, 0x83.toByte(), 0xAA.toByte())
        val CAPACITY_COMMAND: ByteArray = byteArrayOf(0x55, 0x04, 0x84.toByte(), 0xAA.toByte())
    }

    override val kind: BMSKind = BMSKind.TIANPOWER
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
        if (upper.startsWith("TP_") || upper.contains("TIANPWR")) {
            score += 90
        }
        if (hasFF00 && score > 0) score += 15
        return score
    }

    override fun initialHandshakeFrames(): List<ByteArray> =
        listOf(STATUS_COMMAND.copyOf(), CAPACITY_COMMAND.copyOf())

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
            listOf(STATUS_COMMAND.copyOf(), CAPACITY_COMMAND.copyOf())
        } else {
            listOf(STATUS_COMMAND.copyOf())
        }
    }

    override fun ingestNotification(
        chunk: ByteArray,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): Pair<BMSTelemetry, BMSDecodeResult> {
        if (chunk.isEmpty()) return telemetry to BMSDecodeResult()

        frameBuffer = if (chunk.size == 20 &&
            (chunk[0].toInt() and 0xFF) == 0x55 &&
            (chunk[19].toInt() and 0xFF) == 0xAA
        ) {
            chunk.copyOf()
        } else {
            val out = ByteArrayOutputStream(frameBuffer.size + chunk.size)
            out.write(frameBuffer)
            out.write(chunk)
            out.toByteArray()
        }

        var validFrames = 0
        var droppedBytes = 0
        var telemetryUpdated = false
        var detectedKind: BMSKind? = null
        var protocolLabel: String? = null
        var curTelemetry = telemetry

        while (frameBuffer.size >= 20) {
            if ((frameBuffer[0].toInt() and 0xFF) != 0x55) {
                val idx = frameBuffer.indexOfFirst { (it.toInt() and 0xFF) == 0x55 }
                if (idx >= 0) {
                    frameBuffer = frameBuffer.copyOfRange(idx, frameBuffer.size)
                    droppedBytes += idx
                } else {
                    droppedBytes += frameBuffer.size
                    frameBuffer = ByteArray(0)
                    break
                }
            }
            if (frameBuffer.size < 20) break
            if ((frameBuffer[19].toInt() and 0xFF) != 0xAA) {
                frameBuffer = frameBuffer.copyOfRange(1, frameBuffer.size)
                droppedBytes += 1
                continue
            }

            val frame = frameBuffer.copyOfRange(0, 20)
            frameBuffer = frameBuffer.copyOfRange(20, frameBuffer.size)
            when (frame[2].toInt() and 0xFF) {
                0x83 -> {
                    val soc = min(100, BMSChecksum.readUInt16BE(frame, 3))
                    val voltage = BMSChecksum.readUInt16BE(frame, 5) / 100.0
                    val ambient = BMSChecksum.readInt16BE(frame, 9) / 10.0
                    val mosfet = BMSChecksum.readInt16BE(frame, 11) / 10.0
                    val current = BMSChecksum.readInt16BE(frame, 13) / 100.0
                    curTelemetry = curTelemetry.copy(
                        socPercent = soc,
                        packVoltageVolts = voltage,
                        currentAmps = current,
                        temperaturesC = if (ambient in -45.0..130.0) listOf(ambient) else curTelemetry.temperaturesC,
                        mosfetTempC = if (mosfet in -45.0..130.0) mosfet else curTelemetry.mosfetTempC,
                        detectedKind = BMSKind.TIANPOWER,
                        detectedProtocolLabel = "天邦达 TianPower",
                        lastUpdatedMs = nowWallMs,
                        lastUpdatedUptimeSec = uptimeSec
                    ).withRefreshedDerivedMetrics()
                    validFrames += 1
                    telemetryUpdated = true
                    detectedKind = BMSKind.TIANPOWER
                    protocolLabel = curTelemetry.detectedProtocolLabel
                }
                0x84 -> {
                    val cellCount = min(16, frame[3].toInt() and 0xFF)
                    val designAh = BMSChecksum.readUInt16BE(frame, 5) / 100.0
                    val remainingAh = BMSChecksum.readUInt16BE(frame, 7) / 100.0
                    val cycles = BMSChecksum.readUInt16BE(frame, 9)
                    val hi = BMSChecksum.readUInt32BE(frame, 11)
                    val lo = BMSChecksum.readUInt32BE(frame, 15)
                    val problemCode = ((hi shl 32) or lo) and 0x7FFFFFFC_FFFFFFFFL
                    curTelemetry = curTelemetry.copy(
                        cellCount = if (cellCount > 0) cellCount else curTelemetry.cellCount,
                        designCapacityAh = designAh,
                        remainingCapacityAh = remainingAh,
                        cycleCount = cycles,
                        faultCode = problemCode,
                        faultSummary = if (problemCode == 0L) null else "天邦达告警 0x${problemCode.toString(16).uppercase()}",
                        detectedKind = BMSKind.TIANPOWER,
                        detectedProtocolLabel = "天邦达 TianPower",
                        lastUpdatedMs = nowWallMs,
                        lastUpdatedUptimeSec = uptimeSec
                    )
                    validFrames += 1
                    telemetryUpdated = true
                    detectedKind = BMSKind.TIANPOWER
                    protocolLabel = curTelemetry.detectedProtocolLabel
                }
                else -> validFrames += 1
            }
        }

        if (frameBuffer.size > 256) {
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
}
