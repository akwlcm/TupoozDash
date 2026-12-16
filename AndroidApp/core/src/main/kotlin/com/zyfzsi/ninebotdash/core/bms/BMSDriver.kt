// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.bms

import com.zyfzsi.ninebotdash.core.ble.BLEDiscoveredDevice
import kotlin.math.min

/** Result returned after feeding a raw BLE notification chunk into a [BMSDriver]. */
data class BMSDecodeResult(
    val validFrames: Int = 0,
    val droppedBytes: Int = 0,
    val telemetryUpdated: Boolean = false,
    val detectedKind: BMSKind? = null,
    val protocolLabel: String? = null,
    val diagnosticMessage: String? = null
)

/**
 * Strictly read-only protocol driver boundary for smart BLE BMS protection boards.
 * Exact 1:1 Kotlin port of Swift `BMSDriver.swift`.
 */
interface BMSDriver {
    val kind: BMSKind
    val bleProfile: BMSBLEProfile

    fun reset()

    fun onConnected(deviceName: String, activeServiceUUID: String?) {}

    fun bleProfileForDeviceNameHint(nameHint: String): BMSBLEProfile = bleProfile

    fun matchConfidence(device: BLEDiscoveredDevice): Int

    fun initialHandshakeFrames(): List<ByteArray>

    fun nextPollFrames(
        uptimeSec: Double,
        connectedAtUptimeSec: Double,
        lastValidFrameUptimeSec: Double?,
        lastPollUptimeSec: Double?,
        pollIntervalSec: Double
    ): List<ByteArray>

    fun ingestNotification(
        chunk: ByteArray,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): Pair<BMSTelemetry, BMSDecodeResult>
}

/** Central extensible registry for all supported smart BMS & metering module drivers. */
object BMSDriverRegistry {
    fun makeDriver(kind: BMSKind, lanbaoMatchCode: String = ""): BMSDriver = when (kind) {
        BMSKind.AUTO -> AutoDetectBMSDriver(lanbaoMatchCode)
        BMSKind.JIKONG -> JikongBMSDriver()
        BMSKind.JBD -> JBDBMSDriver()
        BMSKind.ANT -> ANTBMSDriver()
        BMSKind.DALY -> DalyBMSDriver()
        BMSKind.TIANPOWER -> TianPowerBMSDriver()
        BMSKind.YANYANG -> YanyangBMSDriver()
        BMSKind.LANBAO -> LanbaoBMSDriver(lanbaoMatchCode)
        BMSKind.LUXING -> LuxingBMSDriver()
    }

    fun profile(kind: BMSKind): BMSBLEProfile = when (kind) {
        BMSKind.AUTO -> AutoDetectBMSDriver.BLE_PROFILE
        BMSKind.JIKONG -> JikongBMSDriver.BLE_PROFILE
        BMSKind.JBD -> JBDBMSDriver.BLE_PROFILE
        BMSKind.ANT -> ANTBMSDriver.BLE_PROFILE
        BMSKind.DALY -> DalyBMSDriver.BLE_PROFILE
        BMSKind.TIANPOWER -> TianPowerBMSDriver.BLE_PROFILE
        BMSKind.YANYANG -> YanyangBMSDriver.BLE_PROFILE
        BMSKind.LANBAO -> LanbaoBMSDriver.BLE_PROFILE
        BMSKind.LUXING -> LuxingBMSDriver.BLE_PROFILE
    }

    fun inferKind(device: BLEDiscoveredDevice): Pair<BMSKind, Int>? {
        var best: Pair<BMSKind, Int>? = null
        for (kind in BMSKind.concreteKinds) {
            val score = makeDriver(kind).matchConfidence(device)
            if (score > 0 && (best == null || score > best.second)) {
                best = kind to score
            }
        }
        return best
    }

    val allCandidateServiceUUIDs: List<String> by lazy {
        val result = ArrayList<String>()
        val seen = HashSet<String>()
        for (kind in BMSKind.concreteKinds) {
            for (u in profile(kind).allCandidateServiceUUIDs) {
                val norm = BMSChecksum.normalizeUUID(u)
                if (seen.add(norm)) result.add(norm)
            }
        }
        result
    }
}

/**
 * Protocol auto-prober for [BMSKind.AUTO].
 * Exact 1:1 Kotlin port of Swift `AutoDetectBMSDriver`.
 */
class AutoDetectBMSDriver(
    private val lanbaoMatchCode: String = ""
) : BMSDriver {
    companion object {
        val BLE_PROFILE = BMSBLEProfile(
            preferredServiceUUIDs = listOf("FFE0", "FF00", "FFF0"),
            fallbackServiceUUIDs = emptyList(),
            preferredNotifyUUIDs = listOf("FFE1", "FF01", "FFF1"),
            preferredWriteUUIDs = listOf("FFE1", "FF02", "FFF2", "FFE2"),
            nameHintPrefixes = listOf("JK-", "JK_", "JKBMS", "JBD-", "ANT-BLE", "ANT_BLE", "ANTBMS", "ANT-", "ANT_", "蚂蚁", "DL-", "TP_", "YY-", "YY_", "YYBMS", "YANYANG", "彦阳", "NIU_", "BLUEBABE", "BLUE", "LB", "蓝宝", "EM2APP", "EM02"),
            manufacturerIds = listOf(0x0B65, 0x4B4A, 0x0102, 0x0104, 0x0107, 0x0302, 0x0303, 0x0402),
            skipMtuRequest = true,
            allowAnyNotifyCharacteristicFallback = true,
            additionalChannels = ANTBMSDriver.ADDITIONAL_CHANNELS
        )

        private val BLE_PROFILE_PREFER_FFE2_WRITE = BLE_PROFILE.copy(
            preferredWriteUUIDs = listOf("FFE2", "FFE1", "FF02", "FFF2")
        )
    }

    override val kind: BMSKind = BMSKind.AUTO
    override val bleProfile: BMSBLEProfile = BLE_PROFILE

    private var candidates: List<BMSDriver> = emptyList()
    private var lockedDriver: BMSDriver? = null
    private var probeIndex: Int = 0
    private var lastProbeSwitchUptimeSec: Double = 0.0

    init {
        reset()
    }

    override fun bleProfileForDeviceNameHint(nameHint: String): BMSBLEProfile {
        val rawName = nameHint.trim()
        val upperName = rawName.uppercase()
        val looksYanyang = upperName.startsWith("YY-") || upperName.startsWith("YY_") ||
            upperName.contains("YYBMS") || upperName.contains("YANYANG") ||
            upperName.contains("YYBCU") || rawName.contains("彦阳") ||
            upperName.startsWith("NIU_") || upperName.contains("HELTEC")
        return if (
            LuxingBMSDriver.looksLikeLuxingDeviceName(rawName) ||
            LanbaoBMSDriver.looksLikeLanbaoDeviceName(rawName) ||
            looksYanyang
        ) {
            BLE_PROFILE_PREFER_FFE2_WRITE
        } else {
            BLE_PROFILE
        }
    }

    override fun reset() {
        lockedDriver = null
        probeIndex = 0
        lastProbeSwitchUptimeSec = 0.0
        candidates = listOf(
            JikongBMSDriver(),
            JBDBMSDriver(),
            ANTBMSDriver(),
            DalyBMSDriver(),
            TianPowerBMSDriver(),
            YanyangBMSDriver(),
            LanbaoBMSDriver(lanbaoMatchCode),
            LuxingBMSDriver(requireActiveProbeBeforeLock = true)
        )
    }

    override fun onConnected(deviceName: String, activeServiceUUID: String?) {
        lockedDriver = null
        probeIndex = 0
        lastProbeSwitchUptimeSec = 0.0

        val rawName = deviceName.trim()
        val upperName = rawName.uppercase()
        val normSvc = activeServiceUUID?.let { BMSChecksum.normalizeUUID(it) }.orEmpty()
        val looksLuxing = LuxingBMSDriver.looksLikeLuxingDeviceName(rawName)
        val excludeLuxing = LuxingBMSDriver.isExcludedDeviceName(rawName)
        val looksLanbao = LanbaoBMSDriver.looksLikeLanbaoDeviceName(rawName)
        val looksYanyang = upperName.startsWith("YY-") || upperName.startsWith("YY_") ||
            upperName.contains("YYBMS") || upperName.contains("YANYANG") ||
            upperName.contains("YYBCU") || rawName.contains("彦阳") ||
            upperName.startsWith("NIU_") || upperName.contains("HELTEC")

        val looksAnt = ANTBMSDriver.looksLikeAntDeviceName(rawName)
        val baseOrderedKinds = when {
            listOf("FFE2", "FFE4").any { BMSChecksum.uuidMatches(normSvc, it) } ->
                listOf(BMSKind.ANT)
            BMSChecksum.uuidMatches(normSvc, "FFF3") ->
                listOf(BMSKind.ANT, BMSKind.DALY, BMSKind.JBD, BMSKind.YANYANG)
            BMSChecksum.uuidMatches(normSvc, "FF00") -> when {
                looksYanyang -> listOf(BMSKind.YANYANG, BMSKind.JBD, BMSKind.TIANPOWER)
                upperName.startsWith("TP_") -> listOf(BMSKind.TIANPOWER, BMSKind.JBD)
                else -> listOf(BMSKind.JBD, BMSKind.TIANPOWER)
            }
            BMSChecksum.uuidMatches(normSvc, "FFF0") -> when {
                looksAnt -> listOf(BMSKind.ANT, BMSKind.DALY, BMSKind.JBD, BMSKind.YANYANG, BMSKind.LANBAO, BMSKind.JIKONG)
                looksYanyang -> listOf(BMSKind.YANYANG, BMSKind.DALY, BMSKind.JBD, BMSKind.ANT, BMSKind.LANBAO, BMSKind.JIKONG)
                looksLanbao -> listOf(BMSKind.LANBAO, BMSKind.DALY, BMSKind.JBD, BMSKind.YANYANG, BMSKind.ANT, BMSKind.JIKONG)
                else -> listOf(BMSKind.DALY, BMSKind.JBD, BMSKind.YANYANG, BMSKind.ANT, BMSKind.LANBAO, BMSKind.JIKONG)
            }
            BMSChecksum.uuidMatches(normSvc, "FFE0") -> when {
                looksLuxing -> listOf(BMSKind.LUXING, BMSKind.LANBAO, BMSKind.YANYANG, BMSKind.JIKONG, BMSKind.ANT, BMSKind.DALY)
                looksLanbao -> listOf(BMSKind.LANBAO, BMSKind.YANYANG, BMSKind.JIKONG, BMSKind.ANT, BMSKind.DALY, BMSKind.LUXING)
                looksYanyang -> listOf(BMSKind.YANYANG, BMSKind.JIKONG, BMSKind.ANT, BMSKind.DALY, BMSKind.LANBAO, BMSKind.LUXING)
                looksAnt -> listOf(BMSKind.ANT, BMSKind.JIKONG, BMSKind.DALY, BMSKind.YANYANG, BMSKind.LANBAO, BMSKind.LUXING)
                upperName.startsWith("DL-") -> listOf(BMSKind.DALY, BMSKind.JIKONG, BMSKind.ANT, BMSKind.YANYANG, BMSKind.LANBAO, BMSKind.LUXING)
                else -> listOf(BMSKind.JIKONG, BMSKind.ANT, BMSKind.DALY, BMSKind.YANYANG, BMSKind.LANBAO, BMSKind.LUXING)
            }
            else -> when {
                looksLuxing -> listOf(BMSKind.LUXING, BMSKind.LANBAO, BMSKind.JIKONG, BMSKind.JBD, BMSKind.ANT, BMSKind.DALY, BMSKind.TIANPOWER, BMSKind.YANYANG)
                looksLanbao -> listOf(BMSKind.LANBAO, BMSKind.JIKONG, BMSKind.JBD, BMSKind.ANT, BMSKind.DALY, BMSKind.TIANPOWER, BMSKind.YANYANG, BMSKind.LUXING)
                looksYanyang -> listOf(BMSKind.YANYANG, BMSKind.JIKONG, BMSKind.JBD, BMSKind.ANT, BMSKind.DALY, BMSKind.TIANPOWER, BMSKind.LANBAO, BMSKind.LUXING)
                looksAnt -> listOf(BMSKind.ANT, BMSKind.JIKONG, BMSKind.JBD, BMSKind.DALY, BMSKind.TIANPOWER, BMSKind.YANYANG, BMSKind.LANBAO, BMSKind.LUXING)
                upperName.startsWith("JBD") || upperName.contains("XIAOXIANG") ->
                    listOf(BMSKind.JBD, BMSKind.TIANPOWER, BMSKind.JIKONG, BMSKind.ANT, BMSKind.DALY, BMSKind.YANYANG, BMSKind.LANBAO, BMSKind.LUXING)
                upperName.startsWith("DL-") -> listOf(BMSKind.DALY, BMSKind.JIKONG, BMSKind.JBD, BMSKind.ANT, BMSKind.TIANPOWER, BMSKind.YANYANG, BMSKind.LANBAO, BMSKind.LUXING)
                upperName.startsWith("TP_") -> listOf(BMSKind.TIANPOWER, BMSKind.JBD, BMSKind.JIKONG, BMSKind.ANT, BMSKind.DALY, BMSKind.YANYANG, BMSKind.LANBAO, BMSKind.LUXING)
                else -> listOf(BMSKind.JIKONG, BMSKind.JBD, BMSKind.ANT, BMSKind.DALY, BMSKind.TIANPOWER, BMSKind.YANYANG, BMSKind.LANBAO, BMSKind.LUXING)
            }
        }
        val orderedKinds = if (excludeLuxing) baseOrderedKinds.filter { it != BMSKind.LUXING } else baseOrderedKinds

        candidates = orderedKinds.map { k ->
            val d = if (k == BMSKind.LUXING) {
                LuxingBMSDriver(requireActiveProbeBeforeLock = true)
            } else {
                BMSDriverRegistry.makeDriver(k, lanbaoMatchCode)
            }
            d.also { it.onConnected(deviceName, activeServiceUUID) }
        }
    }

    override fun matchConfidence(device: BLEDiscoveredDevice): Int =
        BMSDriverRegistry.inferKind(device)?.second ?: 0

    override fun initialHandshakeFrames(): List<ByteArray> {
        lockedDriver?.let { return it.initialHandshakeFrames() }
        if (candidates.isEmpty()) return emptyList()
        val first = candidates[0]
        val hs = first.initialHandshakeFrames()
        if (hs.isNotEmpty()) return hs
        return first.nextPollFrames(10.0, 0.0, null, null, 1.5)
    }

    override fun nextPollFrames(
        uptimeSec: Double,
        connectedAtUptimeSec: Double,
        lastValidFrameUptimeSec: Double?,
        lastPollUptimeSec: Double?,
        pollIntervalSec: Double
    ): List<ByteArray> {
        lockedDriver?.let {
            return it.nextPollFrames(uptimeSec, connectedAtUptimeSec, lastValidFrameUptimeSec, lastPollUptimeSec, pollIntervalSec)
        }
        if (candidates.isEmpty()) return emptyList()

        val probeRef = if (lastProbeSwitchUptimeSec > 0.0) lastProbeSwitchUptimeSec else connectedAtUptimeSec
        if (candidates.size > 1 && uptimeSec - probeRef >= 2.0) {
            if (candidates[probeIndex].kind == BMSKind.LUXING) {
                candidates[probeIndex].reset()
            }
            lastProbeSwitchUptimeSec = uptimeSec
            probeIndex = (probeIndex + 1) % candidates.size
            val active = candidates[probeIndex]
            val hs = active.initialHandshakeFrames()
            if (hs.isNotEmpty()) return hs
            return active.nextPollFrames(uptimeSec, connectedAtUptimeSec, null, null, pollIntervalSec)
        }

        val active = candidates[probeIndex]
        return active.nextPollFrames(
            uptimeSec,
            connectedAtUptimeSec,
            lastValidFrameUptimeSec,
            lastPollUptimeSec,
            min(pollIntervalSec, 1.0)
        )
    }

    override fun ingestNotification(
        chunk: ByteArray,
        telemetry: BMSTelemetry,
        nowWallMs: Long,
        uptimeSec: Double
    ): Pair<BMSTelemetry, BMSDecodeResult> {
        lockedDriver?.let { return it.ingestNotification(chunk, telemetry, nowWallMs, uptimeSec) }
        if (candidates.isEmpty()) return telemetry to BMSDecodeResult()

        val count = candidates.size
        for (step in 0 until count) {
            val idx = (probeIndex + step) % count
            val candidate = candidates[idx]
            val (nextTelemetry, res) = candidate.ingestNotification(chunk, telemetry, nowWallMs, uptimeSec)
            if (res.validFrames > 0) {
                lockedDriver = candidate
                probeIndex = idx
                val enriched = res.copy(
                    detectedKind = candidate.kind,
                    diagnosticMessage = res.diagnosticMessage
                        ?: "自动识别 BMS / 计量模块协议成功：${res.protocolLabel ?: candidate.kind.displayName}"
                )
                return nextTelemetry to enriched
            }
        }
        return telemetry to BMSDecodeResult()
    }
}
