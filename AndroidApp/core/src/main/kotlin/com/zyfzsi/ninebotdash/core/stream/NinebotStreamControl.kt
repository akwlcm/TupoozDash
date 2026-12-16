// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.stream

import com.zyfzsi.ninebotdash.core.battery.BatterySourceKind
import com.zyfzsi.ninebotdash.core.navigation.NavigationManeuver
import com.zyfzsi.ninebotdash.core.navigation.NavigationStatus
import com.zyfzsi.ninebotdash.core.telemetry.DashboardTheme
import com.zyfzsi.ninebotdash.core.telemetry.ThemeCapabilities
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySnapshot
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySource
import java.util.Locale
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Adaptive congestion controller for the Ninebot 5-inch TFT UDP link.
 * Exact 1:1 port of iOS `NinebotCongestionGovernor`.
 */
class NinebotCongestionGovernor(baseBitrate: Int) {
    data class Adjustment(
        val level: Int,
        val targetBitrate: Int,
        val drainingQueue: Boolean,
        val reason: String
    )

    var baseBitrate: Int = max(MIN_BITRATE_BPS, baseBitrate)
        private set
    var level: Int = 0
        private set
    var dashboardBitrateCap: Int? = null
        private set

    private var consecutiveHighRttCount: Int = 0
    private var lastChangeUptime: Double = Double.NEGATIVE_INFINITY
    private var stableCleanSince: Double = 0.0
    private var skipToggle: Boolean = false

    val effectiveBitrate: Int
        get() {
            val ratio = BITRATE_RATIOS[min(level, BITRATE_RATIOS.size - 1)]
            val governed = max(MIN_BITRATE_BPS, (baseBitrate * ratio).roundToInt())
            val cap = dashboardBitrateCap
            return if (cap != null) max(MIN_BITRATE_BPS, min(governed, cap)) else governed
        }

    /** Adaptive JPEG compression quality (1..100) for 4.3-inch MJPEG/UDP dashboards (60 -> 50 -> 42 -> 34). */
    val effectiveJpegQuality: Int
        get() = JPEG_QUALITY_LEVELS[min(level, JPEG_QUALITY_LEVELS.size - 1)]

    val isDrainingQueue: Boolean get() = level >= 2

    fun reset(newBase: Int? = null) {
        if (newBase != null) {
            baseBitrate = max(MIN_BITRATE_BPS, newBase)
        }
        level = 0
        dashboardBitrateCap = null
        consecutiveHighRttCount = 0
        lastChangeUptime = Double.NEGATIVE_INFINITY
        stableCleanSince = 0.0
        skipToggle = false
    }

    fun recordRtt(rttMs: Double, uptime: Double): Adjustment? {
        if (!rttMs.isFinite() || rttMs < 0.0) return null

        // Level 0 -> 1 keeps fast bitrate-trim sensitivity (>=180ms single spike or 2x >=90ms).
        // Level >= 1 requires sustained or severe congestion (>=260ms spike or 2x >=120ms) before
        // enabling half-FPS queue draining so transient 190-220ms wireless jitter never slashes FPS.
        val severeSpikeThreshold = if (level == 0) 180.0 else 260.0
        val mildHighThreshold = if (level == 0) 90.0 else 120.0
        when {
            rttMs >= severeSpikeThreshold -> consecutiveHighRttCount += 2
            rttMs >= mildHighThreshold -> consecutiveHighRttCount += 1
            else -> consecutiveHighRttCount = 0
        }

        if (consecutiveHighRttCount >= 2) {
            stableCleanSince = uptime
            if (level < BITRATE_RATIOS.size - 1 && (uptime - lastChangeUptime) >= 2.5) {
                level += 1
                lastChangeUptime = uptime
                consecutiveHighRttCount = 0
                return Adjustment(
                    level = level,
                    targetBitrate = effectiveBitrate,
                    drainingQueue = isDrainingQueue,
                    reason = String.format(Locale.US, "RTT %.0fms 偏高", rttMs)
                )
            }
            return null
        }

        if (rttMs < 70.0) {
            if (stableCleanSince == 0.0) {
                stableCleanSince = uptime
            }
            val requiredStableSec = if (level >= 2) 3.5 else 6.0
            val requiredCooldownSec = if (level >= 2) 3.0 else 4.0
            if (level > 0 && (uptime - stableCleanSince) >= requiredStableSec && (uptime - lastChangeUptime) >= requiredCooldownSec) {
                level -= 1
                lastChangeUptime = uptime
                stableCleanSince = uptime
                if (level == 0) {
                    dashboardBitrateCap = null
                }
                return Adjustment(
                    level = level,
                    targetBitrate = effectiveBitrate,
                    drainingQueue = isDrainingQueue,
                    reason = String.format(Locale.US, "RTT %.0fms 恢复稳定", rttMs)
                )
            } else if (level == 0 && dashboardBitrateCap != null && (uptime - stableCleanSince) >= 10.0 && (uptime - lastChangeUptime) >= 4.0) {
                dashboardBitrateCap = null
                lastChangeUptime = uptime
                stableCleanSince = uptime
                return Adjustment(
                    level = 0,
                    targetBitrate = effectiveBitrate,
                    drainingQueue = false,
                    reason = String.format(Locale.US, "RTT %.0fms 稳定，释放码率上限", rttMs)
                )
            }
        } else {
            stableCleanSince = uptime
        }
        return null
    }

    fun recordLossReport(uptime: Double, detail: String = "仪表上报丢包"): Adjustment? {
        stableCleanSince = uptime
        consecutiveHighRttCount = 0
        if (level >= BITRATE_RATIOS.size - 1 || (uptime - lastChangeUptime) < 1.5) return null
        level += 1
        lastChangeUptime = uptime
        return Adjustment(
            level = level,
            targetBitrate = effectiveBitrate,
            drainingQueue = isDrainingQueue,
            reason = detail
        )
    }

    fun applyDashboardBitrateRequest(requestedBps: Int, uptime: Double): Adjustment? {
        if (requestedBps < MIN_BITRATE_BPS) return null
        val clamped = min(baseBitrate, requestedBps)
        val prev = effectiveBitrate
        dashboardBitrateCap = clamped
        stableCleanSince = uptime
        val next = effectiveBitrate
        if (next == prev) return null
        lastChangeUptime = uptime
        return Adjustment(
            level = level,
            targetBitrate = next,
            drainingQueue = isDrainingQueue,
            reason = "仪表请求码率 ${clamped / 1000} kbps"
        )
    }

    fun shouldSkipFrameForDrain(isKeyframe: Boolean): Boolean {
        if (isKeyframe || level < 2) {
            if (isKeyframe) skipToggle = false
            return false
        }
        skipToggle = !skipToggle
        return skipToggle
    }

    companion object {
        private val BITRATE_RATIOS = doubleArrayOf(1.0, 0.82, 0.65, 0.50)
        private val JPEG_QUALITY_LEVELS = intArrayOf(60, 50, 42, 34)
        private const val MIN_BITRATE_BPS = 450_000
    }
}

/**
 * Smart dirty-frame / idle-throttle gate for custom-drawn dashboards.
 * Mirrors CarWithin, ninebot_pro, NinebotEnhance, and NinebotDash iOS v1.2.1:
 * drops smoothly to 2 FPS (0.5s keepalive) when parked at 0 km/h to drain the TFT FIFO.
 */
class DashboardFrameGate(idleKeepaliveInterval: Double = 0.5) {
    val idleKeepaliveInterval: Double = max(0.2, idleKeepaliveInterval)

    private data class VisualState(
        val themeId: String,
        val isSimulated: Boolean,
        val telemetrySource: TelemetrySource,
        val bleConnected: Boolean,
        val dashboardConnected: Boolean,
        val maxScaleBucket: Int,
        val speedTenth: Int,
        val powerBucket: Int,
        val gBucket: Int,
        val leanBucket: Int,
        val batteryBucket: Int,
        val voltageTenth: Int,
        val batterySourceKind: BatterySourceKind,
        val rangeTenth: Int,
        val tripHundredth: Int,
        val durationSec: Int,
        val redlineActive: Boolean,
        val maxPowerStrobe: Boolean,
        val navStatus: NavigationStatus?,
        val navManeuver: NavigationManeuver?,
        val navTurnDistBucket: Int,
        val navRemDistBucket: Int,
        val navBackdropToken: Int,
        val navHeadingBucket: Int,
        val navRoadKey: String,
        val navSimpleMode: Boolean,
        val weatherKey: String,
        val nitroActive: Boolean,
        val nitroBucket: Int,
        val gearKey: String,
        val wallpaperKey: String
    )

    private var lastSentState: VisualState? = null
    private var lastSentUptime: Double = Double.NEGATIVE_INFINITY
    private var lastPowerActiveUptime: Double = Double.NEGATIVE_INFINITY
    private var lastNitroActiveUptime: Double = Double.NEGATIVE_INFINITY
    private var lastNavSessionActive: Boolean? = null
    private var lastNavTransitionUptime: Double = Double.NEGATIVE_INFINITY
    private var lastGearKey: String? = null
    private var lastGearTransitionUptime: Double = Double.NEGATIVE_INFINITY
    private var lastWallpaperRidingActive: Boolean? = null
    private var lastWallpaperVeilTransitionUptime: Double = Double.NEGATIVE_INFINITY

    fun reset() {
        lastSentState = null
        lastSentUptime = Double.NEGATIVE_INFINITY
        lastPowerActiveUptime = Double.NEGATIVE_INFINITY
        lastNitroActiveUptime = Double.NEGATIVE_INFINITY
        lastNavSessionActive = null
        lastNavTransitionUptime = Double.NEGATIVE_INFINITY
        lastGearKey = null
        lastGearTransitionUptime = Double.NEGATIVE_INFINITY
        lastWallpaperRidingActive = null
        lastWallpaperVeilTransitionUptime = Double.NEGATIVE_INFINITY
    }

    fun shouldSend(
        snapshot: TelemetrySnapshot,
        theme: DashboardTheme,
        uptime: Double,
        antiPreempt: Boolean = false,
        antiPreemptInterval: Double = 0.2
    ): Boolean = shouldSend(
        snapshot = snapshot,
        themeId = theme.rawValue,
        capabilities = theme.capabilities,
        uptime = uptime,
        antiPreempt = antiPreempt,
        antiPreemptInterval = antiPreemptInterval
    )

    fun shouldSend(
        snapshot: TelemetrySnapshot,
        themeId: String,
        capabilities: ThemeCapabilities,
        uptime: Double,
        antiPreempt: Boolean = false,
        antiPreemptInterval: Double = 0.2
    ): Boolean {
        val speed = max(0.0, snapshot.speedKmh)
        val watts = snapshot.vehiclePowerWatts ?: 0.0
        val absWatts = abs(watts)
        val maxScale = max(25.0, snapshot.maxScaleKmh)
        val peakPowerCandidate = max(snapshot.peakPowerWatts, max(0.0, watts))
        val powerScale = when {
            peakPowerCandidate <= 500.0 -> 500.0
            peakPowerCandidate <= 1000.0 -> kotlin.math.ceil(peakPowerCandidate / 100.0) * 100.0
            peakPowerCandidate <= 2500.0 -> kotlin.math.ceil(peakPowerCandidate / 250.0) * 250.0
            peakPowerCandidate <= 10000.0 -> kotlin.math.ceil(peakPowerCandidate / 500.0) * 500.0
            else -> kotlin.math.ceil(peakPowerCandidate / 1000.0) * 1000.0
        }

        if (absWatts > 25.0) {
            lastPowerActiveUptime = uptime
        }
        val nitroActiveNow = snapshot.nitro.isEnabled && snapshot.nitro.isActive
        if (nitroActiveNow) {
            lastNitroActiveUptime = uptime
        }
        val redlineActive = speed >= maxScale * 0.875
        val maxPowerStrobe = watts >= powerScale * 0.84
        val powerDecayActive = (uptime - lastPowerActiveUptime) < 1.8
        val nitroFXActive = nitroActiveNow || (uptime - lastNitroActiveUptime) < 0.85
        val significantG = abs(snapshot.longitudinalG) >= 0.08

        val supportsNav = capabilities.supportsNavigation
        val navStatusVal = snapshot.navigation?.status
        val navSessionActive = supportsNav && (
            navStatusVal == NavigationStatus.PLANNING ||
                navStatusVal == NavigationStatus.NAVIGATING ||
                navStatusVal == NavigationStatus.REROUTING ||
                navStatusVal == NavigationStatus.ARRIVED
            )
        val prevNav = lastNavSessionActive
        if (prevNav != null && prevNav != navSessionActive) {
            lastNavTransitionUptime = uptime
        }
        lastNavSessionActive = navSessionActive
        val navTransitionActive = (uptime - lastNavTransitionUptime) < 0.65

        val currentGearKey = "${snapshot.vehicleGear.source.rawValue}|${snapshot.vehicleGear.rawValue ?: -99}|${snapshot.vehicleGear.label}"
        val prevGear = lastGearKey
        if (prevGear != null && prevGear != currentGearKey) {
            lastGearTransitionUptime = uptime
        }
        lastGearKey = currentGearKey
        val gearHoldWindow = if (capabilities.requiresNinebotBLE) 1.25 else 0.90
        val gearTransitionActive = (uptime - lastGearTransitionUptime) < gearHoldWindow

        val wallpaperActive = capabilities.supportsCustomWallpaper && snapshot.wallpaper.hasWallpaper
        val currentWallpaperKey = if (wallpaperActive) {
            val dimPct = (snapshot.wallpaper.dimStrength * 100.0).roundToInt()
            "${snapshot.wallpaper.revision}|$dimPct|${if (snapshot.wallpaper.dynamicRidingVeil) 1 else 0}"
        } else {
            ""
        }
        if (wallpaperActive && snapshot.wallpaper.dynamicRidingVeil) {
            val ridingNow = when {
                speed >= 3.0 -> true
                speed <= 1.2 -> false
                else -> lastWallpaperRidingActive ?: false
            }
            val prevRiding = lastWallpaperRidingActive
            if (prevRiding != null && prevRiding != ridingNow) {
                lastWallpaperVeilTransitionUptime = uptime
            }
            lastWallpaperRidingActive = ridingNow
        } else {
            lastWallpaperRidingActive = null
        }
        val wallpaperVeilTransitionActive = wallpaperActive &&
            snapshot.wallpaper.dynamicRidingVeil &&
            (uptime - lastWallpaperVeilTransitionUptime) < 2.6

        val current = VisualState(
            themeId = themeId,
            isSimulated = snapshot.isSimulated,
            telemetrySource = snapshot.telemetrySource,
            bleConnected = snapshot.bleConnected,
            dashboardConnected = snapshot.dashboardConnected,
            maxScaleBucket = maxScale.roundToInt(),
            speedTenth = (speed * 10.0).roundToInt(),
            powerBucket = (watts / 15.0).roundToInt(),
            gBucket = if (significantG) (snapshot.longitudinalG * 20.0).roundToInt() else 0,
            leanBucket = (snapshot.leanAngleDeg / 1.5).roundToInt(),
            batteryBucket = snapshot.vehicleBatteryPercent ?: -1,
            voltageTenth = ((snapshot.vehicleBatteryVoltage ?: -1.0) * 10.0).roundToInt(),
            batterySourceKind = snapshot.batterySourceKind,
            rangeTenth = ((snapshot.vehicleRangeKm ?: -1.0) * 10.0).roundToInt(),
            tripHundredth = (snapshot.tripDistanceKm * 100.0).roundToInt(),
            durationSec = snapshot.tripDurationSec.toInt(),
            redlineActive = redlineActive,
            maxPowerStrobe = maxPowerStrobe,
            navStatus = if (navSessionActive) snapshot.navigation?.status else null,
            navManeuver = if (navSessionActive) snapshot.navigation?.maneuver else null,
            navTurnDistBucket = if (navSessionActive) ((snapshot.navigation?.nextTurnDistanceMeters ?: -1.0) / 5.0).roundToInt() else -1,
            navRemDistBucket = if (navSessionActive) ((snapshot.navigation?.remainingDistanceMeters ?: -1.0) / 10.0).roundToInt() else -1,
            navBackdropToken = if (navSessionActive) (snapshot.navigation?.mapBackdropToken ?: 0) else 0,
            navHeadingBucket = if (navSessionActive) {
                val trackHeading = if (snapshot.navigation?.isNorthUp == true) {
                    snapshot.navigation.riderHeadingDeg
                } else {
                    snapshot.navigation?.mapHeadingDeg ?: 0.0
                }
                (trackHeading / 3.0).roundToInt()
            } else 0,
            navRoadKey = if (navSessionActive) "${snapshot.navigation?.nextRoadName.orEmpty()}|${snapshot.navigation?.destinationName.orEmpty()}" else "",
            navSimpleMode = if (navSessionActive) (snapshot.navigation?.simpleMode ?: false) else false,
            weatherKey = "${snapshot.weather.rainAlert}|${snapshot.weather.alertText}",
            nitroActive = nitroActiveNow,
            nitroBucket = if (snapshot.nitro.isEnabled) snapshot.nitro.levelPercent.roundToInt() else -1,
            gearKey = currentGearKey,
            wallpaperKey = currentWallpaperKey
        )
        // Rain banner fade-in / hold / fade-out must not be throttled to 2 FPS at a standstill.
        val weatherBannerActive = snapshot.weather.bannerActive(snapshot.timestampMs / 1000.0)

        val activeMotionOrFX = snapshot.isSimulated ||
            speed >= 0.4 ||
            absWatts > 25.0 ||
            powerDecayActive ||
            nitroFXActive ||
            navTransitionActive ||
            gearTransitionActive ||
            wallpaperVeilTransitionActive ||
            redlineActive ||
            maxPowerStrobe ||
            significantG ||
            weatherBannerActive

        var effectiveIdleInterval = idleKeepaliveInterval
        if (capabilities.isContinuousDynamic) {
            effectiveIdleInterval = min(effectiveIdleInterval, 0.08)
        }
        if (antiPreempt) {
            effectiveIdleInterval = min(effectiveIdleInterval, max(0.2, antiPreemptInterval))
        }
        val dueKeepalive = (uptime - lastSentUptime) >= effectiveIdleInterval
        val stateChanged = (lastSentState != current)

        if (activeMotionOrFX || stateChanged || dueKeepalive) {
            lastSentState = current
            lastSentUptime = uptime
            return true
        }
        return false
    }
}

/**
 * Guards UDP 5013 heartbeat spacing and auto-drains Ninebot dashboard RX-queue backlogs.
 * Exact 1:1 port of iOS `NinebotHeartbeatPacer`.
 */
class NinebotHeartbeatPacer(
    val minSendIntervalSec: Double = 0.85,
    val backlogRttThresholdMs: Double = 850.0,
    val cleanRttThresholdMs: Double = 750.0,
    val drainTriggerCount: Int = 3,
    val maxDrainSkipTicks: Int = 3,
    val drainCooldownSec: Double = 12.0
) {
    data class ReplyDecision(
        val feedCongestionGovernor: Boolean,
        val snapSmoothedRtt: Boolean,
        val startedDrainSkipTicks: Int,
        val lagPackets: Int,
        val finishedDrain: Boolean,
        val effectiveRttMs: Double = 0.0,
        val pinnedPipelineLag: Int = 0,
        val newlyPinnedPipelineLag: Boolean = false
    )

    private val clampedMinSendInterval = max(0.2, minSendIntervalSec)
    private val clampedTriggerCount = max(1, drainTriggerCount)
    private val clampedMaxSkip = maxDrainSkipTicks.coerceIn(1, 4)
    private val clampedCooldown = max(2.0, drainCooldownSec)

    private var lastSentAt: Double = Double.NEGATIVE_INFINITY
    private val sentTimestamps = LinkedHashMap<Long, Double>()
    private var skipTicksRemaining: Int = 0
    private var consecutiveBacklogReplies: Int = 0
    private var lastDrainStartedAt: Double = Double.NEGATIVE_INFINITY
    private var drainingUntil: Double = Double.NEGATIVE_INFINITY
    private var drainingActive: Boolean = false
    private var lagAtDrainStart: Int = 0
    private var repliesDuringSkip: Int = 0
    private var resumedSendAfterSkip: Boolean = false
    private var unshrunkSilentDrainCount: Int = 0
    private var lastUnshrunkLag: Int = 0
    private var awaitingDeepBacklogContinuation: Boolean = false
    var pinnedPipelineLag: Int = 0
        private set

    val isDraining: Boolean get() = drainingActive || skipTicksRemaining > 0

    fun reset() {
        lastSentAt = Double.NEGATIVE_INFINITY
        clearInFlightHistory()
    }

    /**
     * Clears counter-indexed history and active drain state across socket rebuilds while keeping
     * [lastSentAt] intact so the 0.85s minimum send-spacing guard still protects immediate recovery.
     */
    fun clearInFlightHistory() {
        sentTimestamps.clear()
        skipTicksRemaining = 0
        consecutiveBacklogReplies = 0
        lastDrainStartedAt = Double.NEGATIVE_INFINITY
        drainingUntil = Double.NEGATIVE_INFINITY
        drainingActive = false
        lagAtDrainStart = 0
        repliesDuringSkip = 0
        resumedSendAfterSkip = false
        unshrunkSilentDrainCount = 0
        lastUnshrunkLag = 0
        awaitingDeepBacklogContinuation = false
        pinnedPipelineLag = 0
    }

    fun recordSent(now: Double, counter: Long? = null) {
        lastSentAt = now
        if (drainingActive && skipTicksRemaining == 0) {
            resumedSendAfterSkip = true
        }
        if (counter != null) {
            sentTimestamps[counter and 0xFFFF_FFFFL] = now
            while (sentTimestamps.size > 20) {
                val firstKey = sentTimestamps.keys.firstOrNull() ?: break
                sentTimestamps.remove(firstKey)
            }
        }
    }

    fun remainingDelayUntilNextSend(now: Double): Double {
        if (!lastSentAt.isFinite()) return 0.0
        return max(0.0, (lastSentAt + clampedMinSendInterval) - now)
    }

    fun consumePeriodicTick(now: Double): Boolean {
        if (skipTicksRemaining > 0) {
            skipTicksRemaining -= 1
            return false
        }
        if (lastSentAt.isFinite() && (now - lastSentAt) < clampedMinSendInterval) {
            return false
        }
        return true
    }

    fun canSendImmediateRecovery(now: Double): Boolean {
        if (skipTicksRemaining > 0) return false
        if (lastSentAt.isFinite() && (now - lastSentAt) < clampedMinSendInterval) {
            return false
        }
        return true
    }

    private fun resolveEffectiveRtt(
        rawRttMs: Double,
        echoed: Long,
        currentCounter: Long,
        lagPackets: Int,
        now: Double
    ): Double {
        if (pinnedPipelineLag <= 0 || echoed == 0L || lagPackets <= 0) return rawRttMs
        val offset = min(pinnedPipelineLag, lagPackets)
        val triggerCounter = (echoed + offset.toLong()) and 0xFFFF_FFFFL
        val triggerSentAt = sentTimestamps[triggerCounter]
        if (triggerSentAt != null) {
            return max(0.0, (now - triggerSentAt) * 1000.0)
        }
        if (triggerCounter == (currentCounter and 0xFFFF_FFFFL) && lastSentAt.isFinite() && now >= lastSentAt) {
            return max(0.0, (now - lastSentAt) * 1000.0)
        }
        return max(0.0, rawRttMs - offset.toDouble() * 1000.0)
    }

    fun recordReply(
        echoed: Long,
        currentCounter: Long,
        rttMs: Double,
        now: Double
    ): ReplyDecision {
        val delta = (currentCounter - echoed) and 0xFFFF_FFFFL
        val lagPackets = if (echoed == 0L || delta >= 16L) 0 else delta.toInt()

        if (pinnedPipelineLag > 0 && lagPackets < pinnedPipelineLag) {
            pinnedPipelineLag = lagPackets
            if (lagPackets == 0) {
                unshrunkSilentDrainCount = 0
                lastUnshrunkLag = 0
            }
        }

        if (drainingActive) {
            if (lagPackets == 0 && rttMs < cleanRttThresholdMs) {
                drainingActive = false
                awaitingDeepBacklogContinuation = false
                skipTicksRemaining = 0
                consecutiveBacklogReplies = 0
                lagAtDrainStart = 0
                repliesDuringSkip = 0
                resumedSendAfterSkip = false
                unshrunkSilentDrainCount = 0
                lastUnshrunkLag = 0
                pinnedPipelineLag = 0
                return ReplyDecision(
                    feedCongestionGovernor = true,
                    snapSmoothedRtt = true,
                    startedDrainSkipTicks = 0,
                    lagPackets = 0,
                    finishedDrain = true,
                    effectiveRttMs = rttMs,
                    pinnedPipelineLag = 0,
                    newlyPinnedPipelineLag = false
                )
            }
            if (!resumedSendAfterSkip && (skipTicksRemaining > 0 || now < drainingUntil)) {
                repliesDuringSkip += 1
                val effRtt = resolveEffectiveRtt(rttMs, echoed, currentCounter, lagPackets, now)
                return ReplyDecision(
                    feedCongestionGovernor = false,
                    snapSmoothedRtt = false,
                    startedDrainSkipTicks = 0,
                    lagPackets = lagPackets,
                    finishedDrain = false,
                    effectiveRttMs = effRtt,
                    pinnedPipelineLag = pinnedPipelineLag,
                    newlyPinnedPipelineLag = false
                )
            }
            drainingActive = false
            val startedLag = lagAtDrainStart
            val didShrink = lagPackets < startedLag
            val wasSilentDuringSkip = (repliesDuringSkip == 0)
            lagAtDrainStart = 0
            repliesDuringSkip = 0
            resumedSendAfterSkip = false

            val wakeTriggerCounter = (echoed + max(0, lagPackets).toLong()) and 0xFFFF_FFFFL
            val wakeTriggerRttMs: Double? = sentTimestamps[wakeTriggerCounter]?.let {
                max(0.0, (now - it) * 1000.0)
            } ?: if (wakeTriggerCounter == (currentCounter and 0xFFFF_FFFFL) && lastSentAt.isFinite() && now >= lastSentAt) {
                max(0.0, (now - lastSentAt) * 1000.0)
            } else {
                null
            }

            if (!didShrink &&
                wasSilentDuringSkip &&
                lagPackets >= 1 &&
                lagPackets == startedLag &&
                wakeTriggerRttMs != null &&
                wakeTriggerRttMs < 180.0
            ) {
                if (lastUnshrunkLag == lagPackets) {
                    unshrunkSilentDrainCount += 1
                } else {
                    lastUnshrunkLag = lagPackets
                    unshrunkSilentDrainCount = 1
                }
                // Require 2 independent drain probes (spaced by the 12s cooldown) with identical
                // invariant lag, 0 replies during silence, and <180ms wake-trigger RTT so transient
                // Wi-Fi stalls can never falsely pin a pipeline offset.
                awaitingDeepBacklogContinuation = false
                consecutiveBacklogReplies = 0
                if (unshrunkSilentDrainCount >= 2) {
                    pinnedPipelineLag = lagPackets
                    val effRtt = resolveEffectiveRtt(rttMs, echoed, currentCounter, lagPackets, now)
                    return ReplyDecision(
                        feedCongestionGovernor = true,
                        snapSmoothedRtt = true,
                        startedDrainSkipTicks = 0,
                        lagPackets = lagPackets,
                        finishedDrain = true,
                        effectiveRttMs = effRtt,
                        pinnedPipelineLag = pinnedPipelineLag,
                        newlyPinnedPipelineLag = true
                    )
                }
            } else {
                unshrunkSilentDrainCount = 0
                lastUnshrunkLag = 0
                val effAfterDrain = resolveEffectiveRtt(rttMs, echoed, currentCounter, lagPackets, now)
                // If a single drain window shrank a deep backlog (e.g. 7-inch 11 -> 8 packets),
                // allow rapid follow-up drain cycles instead of stalling for the full 12s cooldown.
                val excessAfterDrain = max(0, lagPackets - pinnedPipelineLag)
                if (didShrink && excessAfterDrain >= 2 && effAfterDrain >= backlogRttThresholdMs) {
                    awaitingDeepBacklogContinuation = true
                }
            }
        }

        val effectiveRtt = resolveEffectiveRtt(rttMs, echoed, currentCounter, lagPackets, now)
        val excessLag = max(0, lagPackets - pinnedPipelineLag)

        if (excessLag >= 1 && effectiveRtt >= backlogRttThresholdMs) {
            consecutiveBacklogReplies += 1
            val requiredTrigger = if (awaitingDeepBacklogContinuation) min(2, clampedTriggerCount) else clampedTriggerCount
            val cooldownSatisfied = awaitingDeepBacklogContinuation || (now - lastDrainStartedAt) >= clampedCooldown
            if (consecutiveBacklogReplies >= requiredTrigger && cooldownSatisfied) {
                val skip = min(max(excessLag, 1), clampedMaxSkip)
                skipTicksRemaining = skip
                drainingActive = true
                lagAtDrainStart = lagPackets
                repliesDuringSkip = 0
                resumedSendAfterSkip = false
                lastDrainStartedAt = now
                drainingUntil = now + skip.toDouble() + 1.5
                consecutiveBacklogReplies = 0
                return ReplyDecision(
                    feedCongestionGovernor = false,
                    snapSmoothedRtt = false,
                    startedDrainSkipTicks = skip,
                    lagPackets = lagPackets,
                    finishedDrain = false,
                    effectiveRttMs = effectiveRtt,
                    pinnedPipelineLag = pinnedPipelineLag,
                    newlyPinnedPipelineLag = false
                )
            }
            val suspectingFixedPipeline = (unshrunkSilentDrainCount >= 1 && lagPackets == lastUnshrunkLag)
            return ReplyDecision(
                feedCongestionGovernor = !awaitingDeepBacklogContinuation && !suspectingFixedPipeline,
                snapSmoothedRtt = false,
                startedDrainSkipTicks = 0,
                lagPackets = lagPackets,
                finishedDrain = false,
                effectiveRttMs = effectiveRtt,
                pinnedPipelineLag = pinnedPipelineLag,
                newlyPinnedPipelineLag = false
            )
        }

        if (excessLag == 0 || effectiveRtt < cleanRttThresholdMs) {
            val wasContinuing = awaitingDeepBacklogContinuation
            awaitingDeepBacklogContinuation = false
            consecutiveBacklogReplies = 0
            if (wasContinuing) {
                return ReplyDecision(
                    feedCongestionGovernor = true,
                    snapSmoothedRtt = true,
                    startedDrainSkipTicks = 0,
                    lagPackets = lagPackets,
                    finishedDrain = true,
                    effectiveRttMs = effectiveRtt,
                    pinnedPipelineLag = pinnedPipelineLag,
                    newlyPinnedPipelineLag = false
                )
            }
        }
        return ReplyDecision(
            feedCongestionGovernor = true,
            snapSmoothedRtt = false,
            startedDrainSkipTicks = 0,
            lagPackets = lagPackets,
            finishedDrain = false,
            effectiveRttMs = effectiveRtt,
            pinnedPipelineLag = pinnedPipelineLag,
            newlyPinnedPipelineLag = false
        )
    }
}

/**
 * Centralized cross-platform background power & on-demand rendering policy.
 * Mirrors Swift `BackgroundPowerPolicy` 1:1.
 */
object BackgroundPowerPolicy {
    /**
     * Returns true only when at least one consumer needs rendered frames right now:
     * - App UI is in the foreground, OR
     * - At least one LAN browser is actively reading `/stream`, OR
     * - Dashboard streaming is enabled AND the underlying streamer is ready to accept video frames.
     */
    fun shouldRunRenderLoop(
        appForeground: Boolean,
        isStreaming: Boolean,
        streamerAcceptsVideoFrames: Boolean,
        hasHttpStreamClients: Boolean
    ): Boolean = appForeground || hasHttpStreamClients || (isStreaming && streamerAcceptsVideoFrames)

    /**
     * Returns true when vehicle BLE should throttle down to low-power background standby
     * (0.5 Hz power/lock register polling, balanced connection priority, no background connect scan).
     */
    fun shouldUseBleBackgroundStandby(
        appForeground: Boolean,
        isStreaming: Boolean,
        hasHttpStreamClients: Boolean,
        powerSavingEnabled: Boolean
    ): Boolean = powerSavingEnabled && !appForeground && !isStreaming && !hasHttpStreamClients

    /**
     * Returns true when GPS + 50 Hz IMU sensors should pause in background.
     * Pauses only when Power Saving Mode is enabled, app is backgrounded, not streaming to a
     * dashboard, and no LAN HTTP `/stream` viewer is actively consuming live telemetry.
     */
    fun shouldPauseSensorsInBackground(
        appForeground: Boolean,
        isStreaming: Boolean,
        hasHttpStreamClients: Boolean = false,
        powerSavingEnabled: Boolean = true
    ): Boolean = powerSavingEnabled && !appForeground && !isStreaming && !hasHttpStreamClients
}
