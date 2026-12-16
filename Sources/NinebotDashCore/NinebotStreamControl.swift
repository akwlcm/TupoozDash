// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Adaptive congestion controller for the Ninebot 5-inch TFT UDP link.
///
/// Rather than forcing extra keyframes when the receiver falls behind (which magnifies bursts),
/// this governor reacts to sustained high RTT or dashboard loss reports by:
/// 1. Lowering target bitrate live (100% -> 75% -> 55% -> 40%), and
/// 2. At level >= 2, alternating P-frame skips so the embedded decoder FIFO drains back to real time.
public final class NinebotCongestionGovernor {
    public struct Adjustment: Equatable, Sendable {
        public let level: Int
        public let targetBitrate: Int
        public let drainingQueue: Bool
        public let reason: String
    }

    private static let bitrateRatios: [Double] = [1.0, 0.82, 0.65, 0.50]
    private static let jpegQualityLevels: [Double] = [0.60, 0.50, 0.42, 0.34]
    private static let minBitrateBps = 450_000

    public private(set) var baseBitrate: Int
    public private(set) var level: Int = 0
    public private(set) var dashboardBitrateCap: Int?

    private var consecutiveHighRttCount: Int = 0
    private var lastChangeUptime: Double = -.infinity
    private var stableCleanSince: Double = 0
    private var skipToggle: Bool = false

    public init(baseBitrate: Int) {
        self.baseBitrate = max(Self.minBitrateBps, baseBitrate)
    }

    public var effectiveBitrate: Int {
        let ratio = Self.bitrateRatios[min(level, Self.bitrateRatios.count - 1)]
        let governed = max(Self.minBitrateBps, Int((Double(baseBitrate) * ratio).rounded()))
        if let cap = dashboardBitrateCap {
            return max(Self.minBitrateBps, min(governed, cap))
        }
        return governed
    }

    /// Adaptive JPEG compression quality for 4.3-inch MJPEG/UDP dashboards (0.60 -> 0.50 -> 0.42 -> 0.34).
    public var effectiveJpegQuality: Double {
        Self.jpegQualityLevels[min(level, Self.jpegQualityLevels.count - 1)]
    }

    public var effectiveJpegQualityPercent: Int {
        Int((effectiveJpegQuality * 100.0).rounded())
    }

    public var isDrainingQueue: Bool {
        level >= 2
    }

    public func reset(baseBitrate newBase: Int? = nil) {
        if let newBase {
            self.baseBitrate = max(Self.minBitrateBps, newBase)
        }
        level = 0
        dashboardBitrateCap = nil
        consecutiveHighRttCount = 0
        lastChangeUptime = -.infinity
        stableCleanSince = 0
        skipToggle = false
    }

    /// Evaluates a fresh UDP 5013 RTT measurement (in milliseconds) using monotonic `uptime`.
    @discardableResult
    public func recordRtt(_ rttMs: Double, at uptime: Double) -> Adjustment? {
        guard rttMs.isFinite, rttMs >= 0 else { return nil }

        // Level 0 -> 1 keeps fast bitrate-trim sensitivity (>=180ms single spike or 2x >=90ms).
        // Level >= 1 requires sustained or severe congestion (>=260ms spike or 2x >=120ms) before
        // enabling half-FPS queue draining so transient 190-220ms wireless jitter never slashes FPS.
        let severeSpikeThreshold = (level == 0) ? 180.0 : 260.0
        let mildHighThreshold = (level == 0) ? 90.0 : 120.0
        if rttMs >= severeSpikeThreshold {
            consecutiveHighRttCount += 2
        } else if rttMs >= mildHighThreshold {
            consecutiveHighRttCount += 1
        } else {
            consecutiveHighRttCount = 0
        }

        // Fast anti-lag escalation after 2 consecutive high-RTT samples or 1 severe spike.
        if consecutiveHighRttCount >= 2 {
            stableCleanSince = uptime
            if level < Self.bitrateRatios.count - 1, (uptime - lastChangeUptime) >= 2.5 {
                level += 1
                lastChangeUptime = uptime
                consecutiveHighRttCount = 0
                return Adjustment(
                    level: level,
                    targetBitrate: effectiveBitrate,
                    drainingQueue: isDrainingQueue,
                    reason: String(format: "RTT %.0fms 偏高", rttMs)
                )
            }
            return nil
        }

        // Exit frame-skipping drain quickly (3.5s) once RTT stabilizes; hold 6.0s before L1 -> L0 bitrate step-up.
        if rttMs < 70.0 {
            if stableCleanSince == 0 {
                stableCleanSince = uptime
            }
            let requiredStableSec = (level >= 2) ? 3.5 : 6.0
            let requiredCooldownSec = (level >= 2) ? 3.0 : 4.0
            if level > 0, (uptime - stableCleanSince) >= requiredStableSec, (uptime - lastChangeUptime) >= requiredCooldownSec {
                level -= 1
                lastChangeUptime = uptime
                stableCleanSince = uptime
                if level == 0 {
                    dashboardBitrateCap = nil
                }
                return Adjustment(
                    level: level,
                    targetBitrate: effectiveBitrate,
                    drainingQueue: isDrainingQueue,
                    reason: String(format: "RTT %.0fms 恢复稳定", rttMs)
                )
            } else if level == 0, dashboardBitrateCap != nil, (uptime - stableCleanSince) >= 10.0, (uptime - lastChangeUptime) >= 4.0 {
                dashboardBitrateCap = nil
                lastChangeUptime = uptime
                stableCleanSince = uptime
                return Adjustment(
                    level: 0,
                    targetBitrate: effectiveBitrate,
                    drainingQueue: false,
                    reason: String(format: "RTT %.0fms 稳定，释放码率上限", rttMs)
                )
            }
        } else {
            stableCleanSince = uptime
        }
        return nil
    }

    /// Handles an explicit packet-loss notification from the dashboard (RTCP APP subtype 1 or RR).
    @discardableResult
    public func recordLossReport(at uptime: Double, detail: String = "仪表上报丢包") -> Adjustment? {
        stableCleanSince = uptime
        consecutiveHighRttCount = 0
        guard level < Self.bitrateRatios.count - 1, (uptime - lastChangeUptime) >= 1.5 else {
            return nil
        }
        level += 1
        lastChangeUptime = uptime
        return Adjustment(
            level: level,
            targetBitrate: effectiveBitrate,
            drainingQueue: isDrainingQueue,
            reason: detail
        )
    }

    /// Applies a bitrate ceiling requested by the dashboard via RTCP APP subtype 3.
    @discardableResult
    public func applyDashboardBitrateRequest(_ requestedBps: Int, at uptime: Double) -> Adjustment? {
        guard requestedBps >= Self.minBitrateBps else { return nil }
        let clamped = min(baseBitrate, requestedBps)
        let prev = effectiveBitrate
        dashboardBitrateCap = clamped
        stableCleanSince = uptime
        let next = effectiveBitrate
        guard next != prev else { return nil }
        lastChangeUptime = uptime
        return Adjustment(
            level: level,
            targetBitrate: next,
            drainingQueue: isDrainingQueue,
            reason: "仪表请求码率 \(clamped / 1000) kbps"
        )
    }

    /// Returns true when a non-keyframe should be skipped to drain the dashboard's decode queue.
    public func shouldSkipFrameForDrain(isKeyframe: Bool) -> Bool {
        guard !isKeyframe, level >= 2 else {
            if isKeyframe { skipToggle = false }
            return false
        }
        skipToggle.toggle()
        return skipToggle
    }
}

/// Smart dirty-frame / idle-throttle gate for custom-drawn dashboards.
///
/// Mirrors the proven pattern from CarWithin, ninebot_pro, and NinebotEnhance's DrawPanel:
/// - Streams at full configured FPS whenever speed, power, peak-hold decay, redline pulse,
///   real acceleration/braking, lean angle, or theme/status are changing.
/// - Drops smoothly to `idleKeepaliveInterval` (default 0.5s = 2 FPS) only when the scooter is
///   genuinely parked/idle at 0 km/h, allowing the Ninebot 5-inch TFT decoder FIFO to drain
///   at every stop without freezing any live riding animation or effect.
public final class DashboardFrameGate {
    public let idleKeepaliveInterval: Double

    private struct VisualState: Equatable {
        var themeId: String
        var isSimulated: Bool
        var telemetrySource: TelemetrySource
        var bleConnected: Bool
        var dashboardConnected: Bool
        var maxScaleBucket: Int
        var speedTenth: Int
        var powerBucket: Int
        var gBucket: Int
        var leanBucket: Int
        var batteryBucket: Int
        var voltageTenth: Int
        var batterySourceKind: BatterySourceKind
        var rangeTenth: Int
        var tripHundredth: Int
        var durationSec: Int
        var redlineActive: Bool
        var maxPowerStrobe: Bool
        var navStatus: NavigationStatus?
        var navManeuver: NavigationManeuver?
        var navTurnDistBucket: Int
        var navRemDistBucket: Int
        var navBackdropToken: Int
        var navHeadingBucket: Int
        var navRoadKey: String
        var navSimpleMode: Bool
        var weatherKey: String
        var nitroActive: Bool
        var nitroBucket: Int
        var gearKey: String
        var wallpaperKey: String
    }

    private var lastSentState: VisualState?
    private var lastSentUptime: Double = -.infinity
    private var lastPowerActiveUptime: Double = -.infinity
    private var lastNitroActiveUptime: Double = -.infinity
    private var lastNavSessionActive: Bool? = nil
    private var lastNavTransitionUptime: Double = -.infinity
    private var lastGearKey: String? = nil
    private var lastGearTransitionUptime: Double = -.infinity
    private var lastWallpaperRidingActive: Bool? = nil
    private var lastWallpaperVeilTransitionUptime: Double = -.infinity

    public init(idleKeepaliveInterval: Double = 0.5) {
        self.idleKeepaliveInterval = max(0.2, idleKeepaliveInterval)
    }

    public func reset() {
        lastSentState = nil
        lastSentUptime = -.infinity
        lastPowerActiveUptime = -.infinity
        lastNitroActiveUptime = -.infinity
        lastNavSessionActive = nil
        lastNavTransitionUptime = -.infinity
        lastGearKey = nil
        lastGearTransitionUptime = -.infinity
        lastWallpaperRidingActive = nil
        lastWallpaperVeilTransitionUptime = -.infinity
    }

    /// Returns true if this frame should be encoded and sent to the Ninebot dashboard.
    /// When `antiPreempt` is true (e.g. official Ninebot app session coexists in background),
    /// standstill keepalive tightens to `antiPreemptInterval` (default 0.2s = 5 FPS, or 0.3s = ~3.3 FPS
    /// for bandwidth-sensitive 4.3-inch JPEG dashboards) so the dashboard never reverts to the official map.
    public func shouldSend(
        snapshot s: TelemetrySnapshot,
        theme: DashboardTheme,
        uptime now: Double,
        antiPreempt: Bool = false,
        antiPreemptInterval: Double = 0.2
    ) -> Bool {
        shouldSend(
            snapshot: s,
            themeId: theme.rawValue,
            capabilities: theme.capabilities,
            uptime: now,
            antiPreempt: antiPreempt,
            antiPreemptInterval: antiPreemptInterval
        )
    }

    public func shouldSend(
        snapshot s: TelemetrySnapshot,
        themeId: String,
        capabilities: ThemeCapabilities,
        uptime now: Double,
        antiPreempt: Bool = false,
        antiPreemptInterval: Double = 0.2
    ) -> Bool {
        let speed = max(0.0, s.speedKmh)
        let watts = s.vehiclePowerWatts ?? 0.0
        let absWatts = abs(watts)
        let maxScale = max(25.0, s.maxScaleKmh)
        let powerScale = adaptivePowerOutputScale(max(s.peakPowerWatts, max(0.0, watts)))

        if absWatts > 25.0 {
            lastPowerActiveUptime = now
        }
        let nitroActiveNow = s.nitro.isEnabled && s.nitro.isActive
        if nitroActiveNow {
            lastNitroActiveUptime = now
        }
        // Keep full FPS while moving, while PowerFX peak-hold decays (~1.8s), while Nitro fades out (~0.85s), or while strobes run.
        let redlineActive = speed >= maxScale * 0.875
        let maxPowerStrobe = watts >= powerScale * 0.84
        let powerDecayActive = (now - lastPowerActiveUptime) < 1.8
        let nitroFXActive = nitroActiveNow || (now - lastNitroActiveUptime) < 0.85
        let significantG = abs(s.longitudinalG) >= 0.08

        let supportsNav = capabilities.supportsNavigation
        let navSessionActive: Bool = {
            guard supportsNav, let nav = s.navigation else { return false }
            return nav.status == .planning || nav.status == .navigating || nav.status == .rerouting || nav.status == .arrived
        }()
        if let prevNav = lastNavSessionActive, prevNav != navSessionActive {
            lastNavTransitionUptime = now
        }
        lastNavSessionActive = navSessionActive
        let navTransitionActive = (now - lastNavTransitionUptime) < 0.65

        let currentGearKey = "\(s.vehicleGear.source.rawValue)|\(s.vehicleGear.rawValue ?? -99)|\(s.vehicleGear.label)"
        if let prevGear = lastGearKey, prevGear != currentGearKey {
            lastGearTransitionUptime = now
        }
        lastGearKey = currentGearKey
        let gearHoldWindow = capabilities.requiresNinebotBLE ? 1.25 : 0.90
        let gearTransitionActive = (now - lastGearTransitionUptime) < gearHoldWindow

        let wallpaperActive = capabilities.supportsCustomWallpaper && s.wallpaper.hasWallpaper
        let currentWallpaperKey: String
        if wallpaperActive {
            let dimPct = Int((s.wallpaper.dimStrength * 100.0).rounded())
            currentWallpaperKey = "\(s.wallpaper.revision)|\(dimPct)|\(s.wallpaper.dynamicRidingVeil ? 1 : 0)"
        } else {
            currentWallpaperKey = ""
        }
        if wallpaperActive && s.wallpaper.dynamicRidingVeil {
            let ridingNow: Bool
            if speed >= 3.0 {
                ridingNow = true
            } else if speed <= 1.2 {
                ridingNow = false
            } else {
                ridingNow = lastWallpaperRidingActive ?? false
            }
            if let prevRiding = lastWallpaperRidingActive, prevRiding != ridingNow {
                lastWallpaperVeilTransitionUptime = now
            }
            lastWallpaperRidingActive = ridingNow
        } else {
            lastWallpaperRidingActive = nil
        }
        let wallpaperVeilTransitionActive = wallpaperActive
            && s.wallpaper.dynamicRidingVeil
            && (now - lastWallpaperVeilTransitionUptime) < 2.6

        let current = VisualState(
            themeId: themeId,
            isSimulated: s.isSimulated,
            telemetrySource: s.telemetrySource,
            bleConnected: s.bleConnected,
            dashboardConnected: s.dashboardConnected,
            maxScaleBucket: Int(maxScale.rounded()),
            speedTenth: Int((speed * 10.0).rounded()),
            powerBucket: Int((watts / 15.0).rounded()),
            // Apply ±0.08g deadband at standstill so 50Hz parked IMU noise doesn't force 20 FPS idle churn
            gBucket: significantG ? Int((s.longitudinalG * 20.0).rounded()) : 0,
            leanBucket: Int((s.leanAngleDeg / 1.5).rounded()),
            batteryBucket: s.vehicleBatteryPercent ?? -1,
            voltageTenth: Int(((s.vehicleBatteryVoltage ?? -1.0) * 10.0).rounded()),
            batterySourceKind: s.batterySourceKind,
            rangeTenth: Int(((s.vehicleRangeKm ?? -1.0) * 10.0).rounded()),
            tripHundredth: Int((s.tripDistanceKm * 100.0).rounded()),
            durationSec: Int(s.tripDurationSec),
            redlineActive: redlineActive,
            maxPowerStrobe: maxPowerStrobe,
            navStatus: navSessionActive ? s.navigation?.status : nil,
            navManeuver: navSessionActive ? s.navigation?.maneuver : nil,
            navTurnDistBucket: navSessionActive ? Int(((s.navigation?.nextTurnDistanceMeters ?? -1.0) / 5.0).rounded()) : -1,
            navRemDistBucket: navSessionActive ? Int(((s.navigation?.remainingDistanceMeters ?? -1.0) / 10.0).rounded()) : -1,
            navBackdropToken: navSessionActive ? (s.navigation?.mapBackdropToken ?? 0) : 0,
            navHeadingBucket: navSessionActive ? Int((((s.navigation?.isNorthUp == true) ? (s.navigation?.riderHeadingDeg ?? 0.0) : (s.navigation?.mapHeadingDeg ?? 0.0)) / 3.0).rounded()) : 0,
            navRoadKey: navSessionActive ? "\(s.navigation?.nextRoadName ?? "")|\(s.navigation?.destinationName ?? "")" : "",
            navSimpleMode: navSessionActive ? (s.navigation?.simpleMode ?? false) : false,
            weatherKey: "\(s.weather.rainAlert)|\(s.weather.alertText)",
            nitroActive: nitroActiveNow,
            nitroBucket: s.nitro.isEnabled ? Int(s.nitro.levelPercent.rounded()) : -1,
            gearKey: currentGearKey,
            wallpaperKey: currentWallpaperKey
        )
        // Rain banner fade-in / hold / fade-out must not be throttled to 2 FPS at a standstill.
        let weatherBannerActive = s.weather.bannerActive(clockSec: s.timestamp.timeIntervalSinceReferenceDate)

        let activeMotionOrFX = s.isSimulated
            || speed >= 0.4
            || absWatts > 25.0
            || powerDecayActive
            || nitroFXActive
            || navTransitionActive
            || gearTransitionActive
            || wallpaperVeilTransitionActive
            || redlineActive
            || maxPowerStrobe
            || significantG
            || weatherBannerActive

        var effectiveIdleInterval = idleKeepaliveInterval
        if capabilities.isContinuousDynamic {
            effectiveIdleInterval = min(effectiveIdleInterval, 0.08)
        }
        if antiPreempt {
            effectiveIdleInterval = min(effectiveIdleInterval, max(0.2, antiPreemptInterval))
        }
        let dueKeepalive = (now - lastSentUptime) >= effectiveIdleInterval
        let stateChanged = (lastSentState != current)

        if activeMotionOrFX || stateChanged || dueKeepalive {
            lastSentState = current
            lastSentUptime = now
            return true
        }
        return false
    }
}

/// Guards UDP 5013 heartbeat spacing and auto-drains Ninebot dashboard RX-queue backlogs.
///
/// Embedded Ninebot 5013 daemons typically read one datagram per ~1 s loop tick. If socket recovery
/// or transient bursts push extra heartbeats inside the same second, 1–2 stale packets can remain
/// stuck in the dashboard's RX buffer forever under a rigid 1.0 Hz sender, locking measured RTT
/// near 1050–2050 ms and pinning `NinebotCongestionGovernor` at L3.
public final class NinebotHeartbeatPacer {
    public struct ReplyDecision: Sendable, Equatable {
        public let feedCongestionGovernor: Bool
        public let snapSmoothedRtt: Bool
        public let startedDrainSkipTicks: Int
        public let lagPackets: Int
        public let finishedDrain: Bool
        public let effectiveRttMs: Double
        public let pinnedPipelineLag: Int
        public let newlyPinnedPipelineLag: Bool

        public init(
            feedCongestionGovernor: Bool,
            snapSmoothedRtt: Bool,
            startedDrainSkipTicks: Int,
            lagPackets: Int,
            finishedDrain: Bool,
            effectiveRttMs: Double = 0.0,
            pinnedPipelineLag: Int = 0,
            newlyPinnedPipelineLag: Bool = false
        ) {
            self.feedCongestionGovernor = feedCongestionGovernor
            self.snapSmoothedRtt = snapSmoothedRtt
            self.startedDrainSkipTicks = startedDrainSkipTicks
            self.lagPackets = lagPackets
            self.finishedDrain = finishedDrain
            self.effectiveRttMs = effectiveRttMs
            self.pinnedPipelineLag = pinnedPipelineLag
            self.newlyPinnedPipelineLag = newlyPinnedPipelineLag
        }
    }

    public let minSendIntervalSec: Double
    public let backlogRttThresholdMs: Double
    public let cleanRttThresholdMs: Double
    public let drainTriggerCount: Int
    public let maxDrainSkipTicks: Int
    public let drainCooldownSec: Double

    private var lastSentAt: Double = -.infinity
    private var sentTimestamps: [UInt32: Double] = [:]
    private var skipTicksRemaining: Int = 0
    private var consecutiveBacklogReplies: Int = 0
    private var lastDrainStartedAt: Double = -.infinity
    private var drainingUntil: Double = -.infinity
    private var drainingActive: Bool = false
    private var lagAtDrainStart: Int = 0
    private var repliesDuringSkip: Int = 0
    private var resumedSendAfterSkip: Bool = false
    private var unshrunkSilentDrainCount: Int = 0
    private var lastUnshrunkLag: Int = 0
    private var awaitingDeepBacklogContinuation: Bool = false
    public private(set) var pinnedPipelineLag: Int = 0

    public var isDraining: Bool {
        drainingActive || skipTicksRemaining > 0
    }

    public init(
        minSendIntervalSec: Double = 0.85,
        backlogRttThresholdMs: Double = 850.0,
        cleanRttThresholdMs: Double = 750.0,
        drainTriggerCount: Int = 3,
        maxDrainSkipTicks: Int = 3,
        drainCooldownSec: Double = 12.0
    ) {
        self.minSendIntervalSec = max(0.2, minSendIntervalSec)
        self.backlogRttThresholdMs = backlogRttThresholdMs
        self.cleanRttThresholdMs = cleanRttThresholdMs
        self.drainTriggerCount = max(1, drainTriggerCount)
        self.maxDrainSkipTicks = max(1, min(4, maxDrainSkipTicks))
        self.drainCooldownSec = max(2.0, drainCooldownSec)
    }

    public func reset() {
        lastSentAt = -.infinity
        clearInFlightHistory()
    }

    /// Clears counter-indexed history and active drain state across socket rebuilds while keeping
    /// `lastSentAt` intact so the 0.85s minimum send-spacing guard still protects immediate recovery.
    public func clearInFlightHistory() {
        sentTimestamps.removeAll(keepingCapacity: true)
        skipTicksRemaining = 0
        consecutiveBacklogReplies = 0
        lastDrainStartedAt = -.infinity
        drainingUntil = -.infinity
        drainingActive = false
        lagAtDrainStart = 0
        repliesDuringSkip = 0
        resumedSendAfterSkip = false
        unshrunkSilentDrainCount = 0
        lastUnshrunkLag = 0
        awaitingDeepBacklogContinuation = false
        pinnedPipelineLag = 0
    }

    public func recordSent(at now: Double, counter: UInt32? = nil) {
        lastSentAt = now
        if drainingActive && skipTicksRemaining == 0 {
            resumedSendAfterSkip = true
        }
        if let counter {
            sentTimestamps[counter] = now
            if sentTimestamps.count > 20 {
                sentTimestamps = sentTimestamps.filter { counter &- $0.key <= 16 }
            }
        }
    }

    /// Seconds remaining before the next heartbeat may safely be sent without double-queuing.
    public func remainingDelayUntilNextSend(at now: Double) -> Double {
        guard lastSentAt.isFinite else { return 0.0 }
        return max(0.0, (lastSentAt + minSendIntervalSec) - now)
    }

    /// Evaluates a periodic 1.0s heartbeat tick. Returns true if a heartbeat should be sent now.
    public func consumePeriodicTick(at now: Double) -> Bool {
        if skipTicksRemaining > 0 {
            skipTicksRemaining -= 1
            return false
        }
        if lastSentAt.isFinite && (now - lastSentAt) < minSendIntervalSec {
            return false
        }
        return true
    }

    /// Returns true if an immediate post-recovery heartbeat can be sent without violating spacing.
    public func canSendImmediateRecovery(at now: Double) -> Bool {
        guard skipTicksRemaining == 0 else { return false }
        if lastSentAt.isFinite && (now - lastSentAt) < minSendIntervalSec {
            return false
        }
        return true
    }

    private func resolveEffectiveRtt(
        rawRttMs: Double,
        echoed: UInt32,
        currentCounter: UInt32,
        lagPackets: Int,
        now: Double
    ) -> Double {
        guard pinnedPipelineLag > 0, echoed != 0, lagPackets > 0 else { return rawRttMs }
        let offset = min(pinnedPipelineLag, lagPackets)
        let triggerCounter = echoed &+ UInt32(offset)
        if let triggerSentAt = sentTimestamps[triggerCounter] {
            return max(0.0, (now - triggerSentAt) * 1000.0)
        }
        if triggerCounter == currentCounter && lastSentAt.isFinite && now >= lastSentAt {
            return max(0.0, (now - lastSentAt) * 1000.0)
        }
        return max(0.0, rawRttMs - Double(offset) * 1000.0)
    }

    /// Inspects an echoed 5013 heartbeat counter & RTT to detect and drain dashboard RX backlogs,
    /// while automatically recognizing edge-triggered (`EPOLLET`) fixed-depth dashboard pipelines
    /// that only pop queued packets when woken by a newly arriving packet.
    public func recordReply(
        echoed: UInt32,
        currentCounter: UInt32,
        rttMs: Double,
        at now: Double
    ) -> ReplyDecision {
        let delta = currentCounter &- echoed
        let lagPackets: Int = (echoed == 0 || delta >= 16) ? 0 : Int(delta)

        if pinnedPipelineLag > 0 && lagPackets < pinnedPipelineLag {
            pinnedPipelineLag = lagPackets
            if lagPackets == 0 {
                unshrunkSilentDrainCount = 0
                lastUnshrunkLag = 0
            }
        }

        if drainingActive {
            if lagPackets == 0 && rttMs < cleanRttThresholdMs {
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
                    feedCongestionGovernor: true,
                    snapSmoothedRtt: true,
                    startedDrainSkipTicks: 0,
                    lagPackets: 0,
                    finishedDrain: true,
                    effectiveRttMs: rttMs,
                    pinnedPipelineLag: 0,
                    newlyPinnedPipelineLag: false
                )
            }
            if !resumedSendAfterSkip && (skipTicksRemaining > 0 || now < drainingUntil) {
                repliesDuringSkip += 1
                let effRtt = resolveEffectiveRtt(
                    rawRttMs: rttMs,
                    echoed: echoed,
                    currentCounter: currentCounter,
                    lagPackets: lagPackets,
                    now: now
                )
                return ReplyDecision(
                    feedCongestionGovernor: false,
                    snapSmoothedRtt: false,
                    startedDrainSkipTicks: 0,
                    lagPackets: lagPackets,
                    finishedDrain: false,
                    effectiveRttMs: effRtt,
                    pinnedPipelineLag: pinnedPipelineLag,
                    newlyPinnedPipelineLag: false
                )
            }
            drainingActive = false
            let startedLag = lagAtDrainStart
            let didShrink = lagPackets < startedLag
            let wasSilentDuringSkip = (repliesDuringSkip == 0)
            lagAtDrainStart = 0
            repliesDuringSkip = 0
            resumedSendAfterSkip = false

            let wakeTriggerCounter = echoed &+ UInt32(max(0, lagPackets))
            let wakeTriggerRttMs: Double? = {
                if let ts = sentTimestamps[wakeTriggerCounter] {
                    return max(0.0, (now - ts) * 1000.0)
                }
                if wakeTriggerCounter == currentCounter && lastSentAt.isFinite && now >= lastSentAt {
                    return max(0.0, (now - lastSentAt) * 1000.0)
                }
                return nil
            }()

            if !didShrink &&
                wasSilentDuringSkip &&
                lagPackets >= 1 &&
                lagPackets == startedLag &&
                (wakeTriggerRttMs != nil && wakeTriggerRttMs! < 180.0) {
                if lastUnshrunkLag == lagPackets {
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
                if unshrunkSilentDrainCount >= 2 {
                    pinnedPipelineLag = lagPackets
                    let effRtt = resolveEffectiveRtt(
                        rawRttMs: rttMs,
                        echoed: echoed,
                        currentCounter: currentCounter,
                        lagPackets: lagPackets,
                        now: now
                    )
                    return ReplyDecision(
                        feedCongestionGovernor: true,
                        snapSmoothedRtt: true,
                        startedDrainSkipTicks: 0,
                        lagPackets: lagPackets,
                        finishedDrain: true,
                        effectiveRttMs: effRtt,
                        pinnedPipelineLag: pinnedPipelineLag,
                        newlyPinnedPipelineLag: true
                    )
                }
            } else {
                unshrunkSilentDrainCount = 0
                lastUnshrunkLag = 0
                let effAfterDrain = resolveEffectiveRtt(
                    rawRttMs: rttMs,
                    echoed: echoed,
                    currentCounter: currentCounter,
                    lagPackets: lagPackets,
                    now: now
                )
                // If a single drain window shrank a deep backlog (e.g. 7-inch 11 -> 8 packets),
                // allow rapid follow-up drain cycles instead of stalling for the full 12s cooldown.
                let excessAfterDrain = max(0, lagPackets - pinnedPipelineLag)
                if didShrink && excessAfterDrain >= 2 && effAfterDrain >= backlogRttThresholdMs {
                    awaitingDeepBacklogContinuation = true
                }
            }
        }

        let effectiveRtt = resolveEffectiveRtt(
            rawRttMs: rttMs,
            echoed: echoed,
            currentCounter: currentCounter,
            lagPackets: lagPackets,
            now: now
        )
        let excessLag = max(0, lagPackets - pinnedPipelineLag)

        if excessLag >= 1 && effectiveRtt >= backlogRttThresholdMs {
            consecutiveBacklogReplies += 1
            let requiredTrigger = awaitingDeepBacklogContinuation ? min(2, drainTriggerCount) : drainTriggerCount
            let cooldownSatisfied = awaitingDeepBacklogContinuation || (now - lastDrainStartedAt) >= drainCooldownSec
            if consecutiveBacklogReplies >= requiredTrigger && cooldownSatisfied {
                let skip = min(max(excessLag, 1), maxDrainSkipTicks)
                skipTicksRemaining = skip
                drainingActive = true
                lagAtDrainStart = lagPackets
                repliesDuringSkip = 0
                resumedSendAfterSkip = false
                lastDrainStartedAt = now
                drainingUntil = now + Double(skip) + 1.5
                consecutiveBacklogReplies = 0
                return ReplyDecision(
                    feedCongestionGovernor: false,
                    snapSmoothedRtt: false,
                    startedDrainSkipTicks: skip,
                    lagPackets: lagPackets,
                    finishedDrain: false,
                    effectiveRttMs: effectiveRtt,
                    pinnedPipelineLag: pinnedPipelineLag,
                    newlyPinnedPipelineLag: false
                )
            }
            let suspectingFixedPipeline = (unshrunkSilentDrainCount >= 1 && lagPackets == lastUnshrunkLag)
            return ReplyDecision(
                feedCongestionGovernor: !awaitingDeepBacklogContinuation && !suspectingFixedPipeline,
                snapSmoothedRtt: false,
                startedDrainSkipTicks: 0,
                lagPackets: lagPackets,
                finishedDrain: false,
                effectiveRttMs: effectiveRtt,
                pinnedPipelineLag: pinnedPipelineLag,
                newlyPinnedPipelineLag: false
            )
        }

        if excessLag == 0 || effectiveRtt < cleanRttThresholdMs {
            let wasContinuing = awaitingDeepBacklogContinuation
            awaitingDeepBacklogContinuation = false
            consecutiveBacklogReplies = 0
            if wasContinuing {
                return ReplyDecision(
                    feedCongestionGovernor: true,
                    snapSmoothedRtt: true,
                    startedDrainSkipTicks: 0,
                    lagPackets: lagPackets,
                    finishedDrain: true,
                    effectiveRttMs: effectiveRtt,
                    pinnedPipelineLag: pinnedPipelineLag,
                    newlyPinnedPipelineLag: false
                )
            }
        }
        return ReplyDecision(
            feedCongestionGovernor: true,
            snapSmoothedRtt: false,
            startedDrainSkipTicks: 0,
            lagPackets: lagPackets,
            finishedDrain: false,
            effectiveRttMs: effectiveRtt,
            pinnedPipelineLag: pinnedPipelineLag,
            newlyPinnedPipelineLag: false
        )
    }
}

/// Centralized cross-platform background power & on-demand rendering policy.
/// Ensures offscreen rendering, sensors, and BLE polling only run when an actual consumer needs them.
public enum BackgroundPowerPolicy {
    /// Returns true only when at least one consumer needs rendered frames right now:
    /// - App UI is in the foreground, OR
    /// - At least one LAN browser is actively reading `/stream`, OR
    /// - Dashboard streaming is enabled AND the underlying streamer is ready to accept video frames.
    public static func shouldRunRenderLoop(
        appForeground: Bool,
        isStreaming: Bool,
        streamerAcceptsVideoFrames: Bool,
        hasHTTPStreamClients: Bool
    ) -> Bool {
        appForeground || hasHTTPStreamClients || (isStreaming && streamerAcceptsVideoFrames)
    }

    /// Returns true when vehicle BLE should throttle down to low-power background standby
    /// (0.5 Hz power/lock register polling, suppressing background active BLE connect scans).
    public static func shouldUseBLEBackgroundStandby(
        appForeground: Bool,
        isStreaming: Bool,
        hasHTTPStreamClients: Bool,
        powerSavingEnabled: Bool
    ) -> Bool {
        powerSavingEnabled && !appForeground && !isStreaming && !hasHTTPStreamClients
    }

    /// Returns true when GPS + 50 Hz IMU sensors should pause in background.
    /// Pauses only when Power Saving Mode is enabled, app is backgrounded, not streaming to a
    /// dashboard, and no LAN HTTP `/stream` viewer is actively consuming live telemetry.
    public static func shouldPauseSensorsInBackground(
        appForeground: Bool,
        isStreaming: Bool,
        hasHTTPStreamClients: Bool = false,
        powerSavingEnabled: Bool = true
    ) -> Bool {
        powerSavingEnabled && !appForeground && !isStreaming && !hasHTTPStreamClients
    }
}
