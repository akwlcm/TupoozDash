// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.controller

import com.zyfzsi.ninebotdash.core.ble.BLEDiscoveredDevice
import com.zyfzsi.ninebotdash.core.ble.NinebotNUSConstants

data class ControllerDecodeResult(
    val telemetry: ExternalControllerTelemetry,
    val validFrames: Int = 0,
    val droppedBytes: Int = 0,
    val speedUpdated: Boolean = false,
    val telemetryUpdated: Boolean = false,
    val autoParamsUpdated: Boolean = false,
    val protocolLabel: String? = null,
    val diagnosticMessage: String? = null
)

data class ControllerOutboundFrame(
    val data: ByteArray,
    val delayAfterMs: Int = 0
) {
    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is ControllerOutboundFrame) return false
        return delayAfterMs == other.delayAfterMs && data.contentEquals(other.data)
    }

    override fun hashCode(): Int = 31 * data.contentHashCode() + delayAfterMs
}

data class ControllerTickPlan(
    val frames: List<ControllerOutboundFrame> = emptyList(),
    val diagnosticMessage: String? = null
) {
    companion object {
        val NONE = ControllerTickPlan()
    }
}

/**
 * Strictly read-only protocol driver boundary for external motor controllers.
 * Exact 1:1 Kotlin port of Swift `ExternalControllerDriver.swift`.
 */
interface ExternalControllerDriver {
    val kind: ExternalControllerKind
    val bleProfile: ControllerBLEProfile

    val preferredTickIntervalSec: Double get() = 0.5
    val extraHandshakeGraceSec: Double get() = 0.0
    val supportsWriteModeAutoFlip: Boolean get() = false
    val minimumWriteModeProbeSec: Double get() = 0.0

    fun reset()
    fun matchesDiscoveredDevice(device: BLEDiscoveredDevice): Boolean

    fun bleProfile(config: ExternalControllerConfig): ControllerBLEProfile = bleProfile

    fun ingestNotification(
        chunk: ByteArray,
        current: ExternalControllerTelemetry,
        config: ExternalControllerConfig,
        nowMs: Long,
        uptimeSec: Double
    ): ControllerDecodeResult

    fun recomputeDerivedMetrics(
        current: ExternalControllerTelemetry,
        config: ExternalControllerConfig
    ): ExternalControllerTelemetry

    fun makeReadOnlyKeepaliveIfNeeded(
        uptimeSec: Double,
        connectedAtUptimeSec: Double,
        lastValidFrameUptimeSec: Double?,
        lastKeepaliveUptimeSec: Double?
    ): ByteArray?

    fun initialReadOnlyFrames(config: ExternalControllerConfig): List<ControllerOutboundFrame> = emptyList()

    fun nextReadOnlyFrames(
        uptimeSec: Double,
        connectedAtUptimeSec: Double,
        lastValidFrameUptimeSec: Double?,
        lastWriteUptimeSec: Double?,
        currentTelemetry: ExternalControllerTelemetry,
        config: ExternalControllerConfig
    ): ControllerTickPlan {
        val pkt = makeReadOnlyKeepaliveIfNeeded(
            uptimeSec = uptimeSec,
            connectedAtUptimeSec = connectedAtUptimeSec,
            lastValidFrameUptimeSec = lastValidFrameUptimeSec,
            lastKeepaliveUptimeSec = lastWriteUptimeSec
        )
        return if (pkt != null) {
            ControllerTickPlan(frames = listOf(ControllerOutboundFrame(pkt)))
        } else {
            ControllerTickPlan.NONE
        }
    }

    fun onWriteModeFlipped(uptimeSec: Double) {}
}

object ExternalControllerRegistry {
    fun makeDriver(kind: ExternalControllerKind): ExternalControllerDriver =
        when (kind) {
            ExternalControllerKind.FARDRIVER -> FarDriverControllerDriver()
            ExternalControllerKind.LINGBO -> LingBoControllerDriver()
            ExternalControllerKind.SUNIU -> SuniuControllerDriver()
            ExternalControllerKind.SPD -> SPDControllerDriver()
            ExternalControllerKind.AUSI -> AUSIControllerDriver()
            ExternalControllerKind.APT_AUTO,
            ExternalControllerKind.APT_LEGACY,
            ExternalControllerKind.APT_A8,
            ExternalControllerKind.APT_AUSI -> APTControllerDriver(kind)
            ExternalControllerKind.YANXIN -> YanxinControllerDriver()
        }

    fun profile(kind: ExternalControllerKind): ControllerBLEProfile =
        makeDriver(kind).bleProfile

    fun profile(kind: ExternalControllerKind, config: ExternalControllerConfig): ControllerBLEProfile =
        makeDriver(kind).bleProfile(config)

    fun matchedKind(device: BLEDiscoveredDevice): ExternalControllerKind? {
        val probeOrder = listOf(
            ExternalControllerKind.YANXIN,
            ExternalControllerKind.FARDRIVER,
            ExternalControllerKind.LINGBO,
            ExternalControllerKind.SUNIU,
            ExternalControllerKind.SPD,
            ExternalControllerKind.APT_AUSI,
            ExternalControllerKind.AUSI,
            ExternalControllerKind.APT_A8,
            ExternalControllerKind.APT_LEGACY
        )
        for (kind in probeOrder) {
            if (makeDriver(kind).matchesDiscoveredDevice(device)) {
                return kind
            }
        }
        return null
    }

    fun scannerBadgeText(device: BLEDiscoveredDevice): String? {
        val kind = matchedKind(device) ?: return null
        if (kind.isAPTVariant && !APTControllerDriver.hasExplicitVariantHint(device.name)) {
            return "APT 控制器"
        }
        return kind.displayName
    }

    fun selectionKind(device: BLEDiscoveredDevice, current: ExternalControllerKind): ExternalControllerKind {
        val matched = matchedKind(device) ?: return current
        if (matched.isAPTVariant && !APTControllerDriver.hasExplicitVariantHint(device.name)) {
            return if (current.isAPTVariant) current else ExternalControllerKind.APT_AUTO
        }
        return matched
    }

    val allCandidateServiceUUIDs: List<String> by lazy {
        val excludedNUS = NinebotNUSConstants.SERVICE_UUID.uppercase()
        val out = LinkedHashSet<String>()
        for (kind in ExternalControllerKind.entries) {
            profile(kind).allCandidateServiceUUIDs.forEach { raw ->
                val norm = raw.uppercase()
                if (norm != excludedNUS) out.add(norm)
            }
        }
        out.toList()
    }
}
