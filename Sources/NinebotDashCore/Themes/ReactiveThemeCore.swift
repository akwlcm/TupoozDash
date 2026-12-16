// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// MARK: - Reactive Theme Core (Cross-Platform Single Source of Truth)
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.
//
// Provides:
//   1) `DashScaleMetrics`: Optical & human-factor auto-scaling across arbitrary screen resolutions & PPI.
//   2) `DashReactiveSignals`: Deterministic capability/data availability detection per frame.
//   3) `ReactiveThemeState`: Shared dt-decoupled motion & component-presence state bus (zero per-theme boilerplate).
//   4) `DashThemePalette` & `DashThemeContext`: Semantic styling tokens & unified widget context.

public struct DashScaleMetrics: Equatable, Sendable {
    public let widthScale: Double
    public let heightScale: Double
    public let geomScale: Double
    public let fontScale: Double
    public let isCompactScreen: Bool
    public let isWideScreen: Bool
}

public func computeScaleMetrics(screen: DashScreenProfile) -> DashScaleMetrics {
    let ws = dMax(0.25, screen.width / 848.0)
    let hs = dMax(0.25, screen.height / 480.0)
    let gs = dMin(ws, hs)
    let compact = screen.height < 340.0 || screen.physicalInches <= 4.5
    let wide = (screen.width / dMax(1.0, screen.height)) > 1.82
    let fs: Double
    if gs >= 1.0 {
        fs = 1.0 + (gs - 1.0) * 0.92
    } else {
        // Human-factor legibility compensation for compact displays (e.g. 4.3" 480x272)
        fs = dMax(0.56, gs * 1.12)
    }
    return DashScaleMetrics(
        widthScale: ws,
        heightScale: hs,
        geomScale: gs,
        fontScale: fs,
        isCompactScreen: compact,
        isWideScreen: wide
    )
}

/// Current speed for the main dashboard readout, in whole km/h.
public func dashboardSpeedText(_ snapshot: TelemetrySnapshot) -> String {
    return "\(iMax(0, roundInt(snapshot.speedKmh)))"
}

/// Scales a reference 848x480 geometric dimension proportionally without aspect distortion.
public func mPx(_ m: DashScaleMetrics, _ v: Double) -> Double {
    return v * m.geomScale
}

/// Scales a horizontal span proportionally to screen width.
public func mWx(_ m: DashScaleMetrics, _ v: Double) -> Double {
    return v * m.widthScale
}

/// Scales a vertical span proportionally to screen height.
public func mHy(_ m: DashScaleMetrics, _ v: Double) -> Double {
    return v * m.heightScale
}

/// Scales font size with small-screen human-factor legibility floor.
public func mSp(_ m: DashScaleMetrics, _ pt: Double) -> Double {
    let floorPt = m.isCompactScreen ? 8.5 : 11.0
    return dMax(floorPt, pt * m.fontScale)
}

/// Scales stroke width while enforcing >= 1.4px floor so H.264/JPEG 4:2:0 never crushes lines.
public func mLine(_ m: DashScaleMetrics, _ w: Double) -> Double {
    return dMax(1.4, w * m.geomScale)
}

public struct DashReactiveSignals: Equatable, Sendable {
    public let isNavActive: Bool
    public let isSimpleNav: Bool
    public let hasMapBackdrop: Bool
    public let hasPower: Bool
    public let hasBLEMode: Bool
    public let hasVehicleBattery: Bool
    public let hasRange: Bool
    public let hasVoltage: Bool
    public let hasTirePressure: Bool
    public let hasVehicleGear: Bool
    public let isNitroActive: Bool
}

public func isNavigationSessionActive(_ nav: NavigationHUDState?) -> Bool {
    guard let n = nav else { return false }
    return n.status == NavigationStatus.planning
        || n.status == NavigationStatus.navigating
        || n.status == NavigationStatus.rerouting
        || n.status == NavigationStatus.arrived
}

public func evaluateReactiveSignals(
    s: TelemetrySnapshot,
    bat: BatteryPresentation
) -> DashReactiveSignals {
    let nav = s.navigation ?? NavigationHUDState()
    let navActive = isNavigationSessionActive(s.navigation)
    let hasPower = s.vehiclePowerWatts != nil
    let hasBLE = s.bleConnected || (s.isSimulated && hasPower)
    return DashReactiveSignals(
        isNavActive: navActive,
        isSimpleNav: nav.simpleMode,
        hasMapBackdrop: navActive && !nav.simpleMode && nav.hasMapBackdrop,
        hasPower: hasPower,
        hasBLEMode: hasBLE,
        hasVehicleBattery: bat.hasData,
        hasRange: s.vehicleRangeKm != nil,
        hasVoltage: bat.voltageText != nil,
        hasTirePressure: s.tirePressure.hasSamples,
        hasVehicleGear: s.vehicleGear.hasData,
        isNitroActive: s.nitro.isEnabled && s.nitro.isActive
    )
}

/// Shared per-renderer stateful animation bus. Automatically snaps on first frame, long gaps,
/// theme switches, or screen profile switches so new themes need zero custom `*FXState` classes.
public final class ReactiveThemeState {
    public var activeThemeKey: String = ""
    public var activeScreenId: String = ""
    public var lastStamp: Double = -1.0
    public var dt: Double = 0.0
    public var didSnap: Bool = true

    // Smooth component presence channels [0.0 ... 1.0]
    public var navMix: Double = 0.0
    public var powerMix: Double = 1.0
    public var bleMix: Double = 0.0
    public var batteryMix: Double = 0.0
    public var tireMix: Double = 0.0
    public var gearMix: Double = 0.0
    public var nitroMix: Double = 0.0

    // Custom wallpaper dynamic riding veil [0.0 = parked scenic showcase ... 1.0 = full riding protection]
    public var wallpaperRideMix: Double = 1.0
    public var wallpaperRideTarget: Double = 1.0

    // Gear-shift animation bus (dt-decoupled, ready for slide/pop/glow/color-morph theme effects)
    public var activeGearLabel: String = ""
    public var activeGearRaw: Int = -99
    public var previousGearLabel: String = ""
    public var gearShiftDirection: Int = 0
    public var gearShiftElapsedSec: Double = 99.0
    public var gearShiftProgress: Double = 1.0
    public var gearShiftPulse: Double = 0.0

    // Normalized continuous telemetry channels [0.0 ... 1.0]
    public var speedFrac: Double = 0.0
    public var loadOutFrac: Double = 0.0
    public var loadRegenFrac: Double = 0.0
    public var loadHoldFrac: Double = 0.0
    public var scaleKW: Double = 0.5
    public var redlineGlow: Double = 0.0
    public var batFrac: Double = 0.0
    public var deltaSpeedFrac: Double = 0.0
    public var headingSmooth: Double = 0.0
    public var gPeak: Double = 0.0
    public var gPeakStamp: Double = 0.0
    public var ambientPhase: Double = 0.0

    // Continuous 3D shuttle / starfield channels shared across dynamic themes
    public var warpPhase: Double = 0.0
    public var starPhase: Double = 0.0
    public var railPulsePhase: Double = 0.0
    public var lastHeading: Double = -1.0
    public var rollOffset: Double = 0.0
    public var warpSurge: Double = 0.0

    // Hold-last-valid caches to prevent 0W, --bar, or empty-route flashes during fade-out transitions
    public var lastValidPowerWatts: Double = 0.0
    public var lastActiveNav: NavigationHUDState = NavigationHUDState()
    public var lastValidTires: TirePressureReading = TirePressureReading()
    public var lastValidGear: VehicleGearReading = VehicleGearReading()

    // Dedicated Live2D animation bus for FireflyTheme
    public var fireflyFX: FireflyFXState = FireflyFXState()

    // Dedicated ZAFT boot / HiMAT wing / Full Burst / Hex wave animation bus for FreedomGundamTheme
    public var freedomFX: FreedomFXState = FreedomFXState()

    // Per-renderer damped power/G dial & mechanical virtual-gear tachometer kinematics
    public var powerDialWattsSmooth: Double = 0.0
    public var powerDialGSmooth: Double = 0.0
    public var powerDialNeedleFrac: Double = 0.0
    public var powerDialShiftReset: Bool = false
    public var powerDialGearHoldSec: Double = 99.0
    public var powerDialRegenActive: Bool = false
    public var virtualPowerGear: Int = 1

    // 3-Tier Sliding Rheostat (0-25 / 25-50 / 50+ km/h or sustained peak power) channels
    public var rheoActiveTier: Int = 1
    public var rheoPeakHoldSec: Double = 0.0
    public var rheoW1: Double = 1.0
    public var rheoW2: Double = 0.0
    public var rheoW3: Double = 0.0
    public var rheoSliderPos: Double = 0.0

    public init() {}
}

public struct DashThemePalette: Equatable, Sendable {
    public let isDark: Bool
    public let bgPrimary: DashColor
    public let surfaceFill: DashColor
    public let surfaceStroke: DashColor
    public let trackFill: DashColor
    public let textPrimary: DashColor
    public let textSecondary: DashColor
    public let textMuted: DashColor
    public let accentPrimary: DashColor
    public let accentSecondary: DashColor
    public let accentWarn: DashColor
    public let accentDanger: DashColor
    public let accentRegen: DashColor
}

public struct DashThemeContext {
    public let screen: DashScreenProfile
    public let metrics: DashScaleMetrics
    public let s: TelemetrySnapshot
    public let signals: DashReactiveSignals
    public let power: PowerReading
    public let battery: BatteryPresentation
    public let effectiveNav: NavigationHUDState
    public let effectiveTires: TirePressureReading
    public let effectiveGear: VehicleGearReading
    public let fx: ReactiveThemeState
    public let now: Double
}

public func reactiveExpEase(_ cur: Double, _ target: Double, _ dt: Double, _ tau: Double) -> Double {
    let safeTau = dMax(0.008, tau)
    let a = 1.0 - dExp(-dt / safeTau)
    return cur + (target - cur) * a
}

/// Evaluates signals, advances `ReactiveThemeState` with dt-independent smoothing, and returns a unified `DashThemeContext`.
public func beginReactiveThemeFrame(
    themeKey: String,
    canvas: DashCanvas,
    state: ReactiveThemeState,
    powerFX: PowerFXState,
    s: TelemetrySnapshot
) -> DashThemeContext {
    let screen = canvas.screen
    let metrics = computeScaleMetrics(screen: screen)
    let power = computePowerReading(state: powerFX, s: s)
    let bat = resolveBatteryPresentation(s: s)
    let sig = evaluateReactiveSignals(s: s, bat: bat)
    let now = snapshotClockSec(s)

    let contextSwitched = (state.activeThemeKey != themeKey) || (state.activeScreenId != screen.id)
    let rawDt = (state.lastStamp > 0.0 && now > state.lastStamp) ? (now - state.lastStamp) : -1.0
    let snap = contextSwitched || rawDt <= 0.0 || rawDt > 2.0
    let dt = snap ? 0.0 : rawDt

    state.activeThemeKey = themeKey
    state.activeScreenId = screen.id
    state.lastStamp = now
    state.dt = dt
    state.didSnap = snap

    if let liveW = s.vehiclePowerWatts {
        state.lastValidPowerWatts = liveW
    }
    let liveNav = s.navigation ?? NavigationHUDState()
    if sig.isNavActive {
        state.lastActiveNav = liveNav
    }
    if sig.hasTirePressure {
        state.lastValidTires = s.tirePressure
    }
    if sig.hasVehicleGear {
        state.lastValidGear = s.vehicleGear
    }

    let targetNav = sig.isNavActive ? 1.0 : 0.0
    let targetPower = sig.hasPower ? 1.0 : 0.0
    let targetBLE = sig.hasBLEMode ? 1.0 : 0.0
    let targetBatMix = sig.hasVehicleBattery ? 1.0 : 0.0
    let targetTireMix = sig.hasTirePressure ? 1.0 : 0.0
    let targetGearMix = sig.hasVehicleGear ? 1.0 : 0.0
    let targetNitroMix = sig.isNitroActive ? 1.0 : 0.0

    let maxScale = dMax(25.0, s.maxScaleKmh)
    let speed = dMax(0.0, s.speedKmh)
    let targetWallpaperRide: Double
    if !s.wallpaper.dynamicRidingVeil {
        targetWallpaperRide = 1.0
    } else if speed >= 3.0 {
        targetWallpaperRide = 1.0
    } else if speed <= 1.2 {
        targetWallpaperRide = 0.0
    } else {
        targetWallpaperRide = snap ? (speed >= 2.0 ? 1.0 : 0.0) : state.wallpaperRideTarget
    }
    state.wallpaperRideTarget = targetWallpaperRide
    let targetSpeed = dClamp(speed / maxScale, 0.0, 1.0)
    let targetScaleKW = dMax(0.5, power.outputScale / 1000.0)
    let targetDelta = dClamp((speed - s.avgSpeedKmh) / 28.0, -1.0, 1.0)
    let headingNorm = dRem(dRem(s.headingDegrees, 360.0) + 360.0, 360.0)

    let gDead = 0.03
    let gSpan = 0.55
    let gRaw = s.longitudinalG
    let gPos = gRaw > gDead ? dClamp((gRaw - gDead) / gSpan, 0.0, 1.0) : 0.0
    let gNeg = gRaw < -gDead ? dClamp((-gRaw - gDead) / gSpan, 0.0, 1.0) : 0.0
    let absG = dAbs(gRaw)
    if snap || absG >= state.gPeak {
        state.gPeak = absG > gDead ? absG : 0.0
        state.gPeakStamp = now
    } else if s.speedKmh < 0.5 && s.tripDistanceKm < 0.01 {
        state.gPeak = 0.0
    } else if now - state.gPeakStamp > 0.9 {
        state.gPeak = dMax(absG > gDead ? absG : 0.0, state.gPeak - 0.34 * dt)
    }
    let gPeakFrac = state.gPeak > gDead ? dClamp((state.gPeak - gDead) / gSpan, 0.0, 1.0) : 0.0

    let targetOut = sig.hasPower ? power.outputFrac : gPos
    let targetReg = sig.hasPower ? power.regenFrac : gNeg
    let targetHold = sig.hasPower ? power.holdFrac : gPeakFrac
    let targetRedline = dClamp(dMax((targetSpeed - 0.78) / 0.22, (targetOut - 0.74) / 0.26), 0.0, 1.0)
    let targetSurge = dClamp(targetSpeed * 0.72 + targetOut * 0.42 - targetReg * 0.22, 0.0, 1.0)

    let targetBatFrac: Double
    if let pct = bat.percent {
        targetBatFrac = dClamp(toDouble(pct) / 100.0, 0.0, 1.0)
    } else {
        if let volt = bat.voltageVolts {
            let nom = toDouble(s.batteryNominalVoltage ?? 72)
            let lo = nom * 0.88
            let hi = nom * 1.14
            targetBatFrac = dClamp((volt - lo) / dMax(1.0, hi - lo), 0.0, 1.0)
        } else if s.batteryLevel >= 0.0 {
            targetBatFrac = dClamp(s.batteryLevel, 0.0, 1.0)
        } else {
            targetBatFrac = 0.0
        }
    }

    if snap {
        state.navMix = targetNav
        state.powerMix = targetPower
        state.bleMix = targetBLE
        state.batteryMix = targetBatMix
        state.tireMix = targetTireMix
        state.gearMix = targetGearMix
        state.nitroMix = targetNitroMix
        state.wallpaperRideMix = targetWallpaperRide
        if sig.hasVehicleGear {
            state.activeGearLabel = s.vehicleGear.label
            state.activeGearRaw = s.vehicleGear.rawValue ?? -99
            state.previousGearLabel = s.vehicleGear.label
        } else {
            state.activeGearLabel = ""
            state.activeGearRaw = -99
            state.previousGearLabel = ""
        }
        state.gearShiftDirection = 0
        state.gearShiftElapsedSec = 99.0
        state.gearShiftProgress = 1.0
        state.gearShiftPulse = 0.0
        state.speedFrac = targetSpeed
        state.loadOutFrac = targetOut
        state.loadRegenFrac = targetReg
        state.loadHoldFrac = targetHold
        state.scaleKW = targetScaleKW
        state.redlineGlow = targetRedline
        state.batFrac = targetBatFrac
        state.deltaSpeedFrac = targetDelta
        state.headingSmooth = headingNorm
        state.ambientPhase = 0.0
        let seed = dAbs(s.displayedTripDistanceKm * 3.17 + speed * 0.037 + dAbs(now) * 0.07)
        state.warpPhase = dRem(seed, 1.0)
        state.starPhase = dRem(seed * 1.43 + 0.27, 1.0)
        state.railPulsePhase = dRem(seed * 1.85 + 0.51, 1.0)
        state.rollOffset = 0.0
        state.lastHeading = headingNorm
        state.warpSurge = targetSurge
        let snapWatts = s.vehiclePowerWatts ?? 0.0
        state.powerDialWattsSmooth = snapWatts
        state.powerDialGSmooth = gRaw
        state.powerDialShiftReset = false
        state.powerDialGearHoldSec = 99.0
        if sig.hasPower {
            if snapWatts < -60.0 {
                state.powerDialRegenActive = true
                state.virtualPowerGear = 1
                state.powerDialNeedleFrac = 0.0
            } else {
                state.powerDialRegenActive = false
                let snapDriveWatts = dMax(0.0, snapWatts)
                let snapGear = iMax(1, floorInt(snapDriveWatts / 1000.0) + 1)
                state.virtualPowerGear = snapGear
                let snapFloor = toDouble(snapGear - 1) * 1000.0
                state.powerDialNeedleFrac = dClamp((snapDriveWatts - snapFloor) / 1000.0, 0.0, 1.0)
            }
        } else {
            state.powerDialRegenActive = false
            state.virtualPowerGear = 1
            state.powerDialNeedleFrac = dClamp(dAbs(gRaw), 0.0, 1.0)
        }

        let liveWattsSnap = s.vehiclePowerWatts ?? 0.0
        let isPeakSnap = (sig.hasPower && (targetOut >= 0.84 || liveWattsSnap >= 2200.0)) || (!sig.hasPower && gPos >= 0.78)
        state.rheoPeakHoldSec = isPeakSnap ? 0.65 : 0.0
        let snapTier = (speed >= 50.0 || isPeakSnap) ? 3 : (speed >= 25.0 ? 2 : 1)
        state.rheoActiveTier = snapTier
        state.rheoW1 = snapTier == 1 ? 1.0 : 0.0
        state.rheoW2 = snapTier == 2 ? 1.0 : 0.0
        state.rheoW3 = snapTier == 3 ? 1.0 : 0.0
        var snapSlider = speed < 25.0 ? ((speed / 25.0) / 3.0) : (speed < 50.0 ? ((1.0 + (speed - 25.0) / 25.0) / 3.0) : ((2.0 + dClamp((speed - 50.0) / 25.0, 0.0, 1.0)) / 3.0))
        if snapTier == 3 && speed < 50.0 {
            snapSlider = dMax(snapSlider, 0.70 + 0.30 * targetOut)
        }
        state.rheoSliderPos = dClamp(snapSlider, 0.0, 1.0)
    } else {
        state.navMix = reactiveExpEase(state.navMix, targetNav, dt, 0.20)
        state.powerMix = reactiveExpEase(state.powerMix, targetPower, dt, 0.18)
        state.bleMix = reactiveExpEase(state.bleMix, targetBLE, dt, 0.20)
        state.batteryMix = reactiveExpEase(state.batteryMix, targetBatMix, dt, 0.22)
        state.tireMix = reactiveExpEase(state.tireMix, targetTireMix, dt, 0.20)
        state.gearMix = reactiveExpEase(state.gearMix, targetGearMix, dt, 0.18)
        state.nitroMix = reactiveExpEase(state.nitroMix, targetNitroMix, dt, sig.isNitroActive ? 0.12 : 0.16)
        let wpTau = targetWallpaperRide > state.wallpaperRideMix ? 0.35 : 1.10
        state.wallpaperRideMix = reactiveExpEase(state.wallpaperRideMix, targetWallpaperRide, dt, wpTau)
        if !sig.isNitroActive && state.nitroMix < 0.006 {
            state.nitroMix = 0.0
        }
        if sig.hasVehicleGear {
            let curGearLabel = s.vehicleGear.label
            let curGearRaw = s.vehicleGear.rawValue ?? -99
            if strLen(state.activeGearLabel) > 0 && (curGearLabel != state.activeGearLabel || curGearRaw != state.activeGearRaw) {
                state.previousGearLabel = state.activeGearLabel
                if state.activeGearRaw != -99 && curGearRaw != -99 && curGearRaw != state.activeGearRaw {
                    state.gearShiftDirection = curGearRaw > state.activeGearRaw ? 1 : -1
                } else {
                    state.gearShiftDirection = 1
                }
                state.activeGearLabel = curGearLabel
                state.activeGearRaw = curGearRaw
                state.gearShiftElapsedSec = 0.0
                state.gearShiftProgress = 0.0
                state.gearShiftPulse = 1.0
            } else if strLen(state.activeGearLabel) == 0 {
                state.activeGearLabel = curGearLabel
                state.activeGearRaw = curGearRaw
                state.previousGearLabel = curGearLabel
            }
            state.gearShiftElapsedSec = dMin(99.0, state.gearShiftElapsedSec + dt)
            state.gearShiftProgress = dClamp(state.gearShiftElapsedSec / 0.55, 0.0, 1.0)
            state.gearShiftPulse = reactiveExpEase(state.gearShiftPulse, 0.0, dt, 0.22)
            if state.gearShiftPulse < 0.005 {
                state.gearShiftPulse = 0.0
            }
        } else {
            state.gearShiftElapsedSec = dMin(99.0, state.gearShiftElapsedSec + dt)
            state.gearShiftProgress = dClamp(state.gearShiftElapsedSec / 0.55, 0.0, 1.0)
            state.gearShiftPulse = reactiveExpEase(state.gearShiftPulse, 0.0, dt, 0.22)
            if state.gearShiftPulse < 0.005 {
                state.gearShiftPulse = 0.0
            }
            if state.gearMix < 0.01 {
                state.activeGearLabel = ""
                state.activeGearRaw = -99
                state.previousGearLabel = ""
                state.gearShiftDirection = 0
            }
        }
        state.speedFrac = reactiveExpEase(state.speedFrac, targetSpeed, dt, targetSpeed >= state.speedFrac ? 0.055 : 0.14)
        state.loadOutFrac = reactiveExpEase(state.loadOutFrac, targetOut, dt, targetOut >= state.loadOutFrac ? 0.045 : 0.15)
        state.loadRegenFrac = reactiveExpEase(state.loadRegenFrac, targetReg, dt, targetReg >= state.loadRegenFrac ? 0.050 : 0.16)
        state.loadHoldFrac = reactiveExpEase(state.loadHoldFrac, targetHold, dt, targetHold >= state.loadHoldFrac ? 0.035 : 0.18)
        state.scaleKW = reactiveExpEase(state.scaleKW, targetScaleKW, dt, 0.26)
        state.redlineGlow = reactiveExpEase(state.redlineGlow, targetRedline, dt, targetRedline >= state.redlineGlow ? 0.09 : 0.22)
        state.batFrac = reactiveExpEase(state.batFrac, targetBatFrac, dt, 0.25)
        state.deltaSpeedFrac = reactiveExpEase(state.deltaSpeedFrac, targetDelta, dt, 0.14)
        state.warpSurge = reactiveExpEase(state.warpSurge, targetSurge, dt, targetSurge >= state.warpSurge ? 0.07 : 0.18)

        var dHeadSmooth = headingNorm - state.headingSmooth
        if dHeadSmooth > 180.0 {
            dHeadSmooth -= 360.0
        }
        if dHeadSmooth < -180.0 {
            dHeadSmooth += 360.0
        }
        let aHead = 1.0 - dExp(-dt / 0.16)
        state.headingSmooth = dRem(dRem(state.headingSmooth + dHeadSmooth * aHead, 360.0) + 360.0, 360.0)

        let speedCurve = state.speedFrac * (0.45 + 0.55 * state.speedFrac)
        let gateRate = dMax(0.12, 0.20 + 1.95 * speedCurve + 1.00 * state.loadOutFrac - 0.10 * state.loadRegenFrac)
        state.warpPhase = dRem(state.warpPhase + gateRate * dt, 1.0)
        state.starPhase = dRem(state.starPhase + gateRate * 1.55 * dt, 1.0)
        state.railPulsePhase = dRem(state.railPulsePhase + gateRate * 1.30 * dt, 1.0)

        if state.lastHeading >= 0.0 && dt > 0.005 {
            var dTurn = headingNorm - state.lastHeading
            if dTurn > 180.0 {
                dTurn -= 360.0
            }
            if dTurn < -180.0 {
                dTurn += 360.0
            }
            let turnRate = dTurn / dt
            let speedWeight = dClamp(speed / 25.0, 0.0, 1.0)
            let targetRoll = dClamp(-turnRate * 0.28 * speedWeight, -14.0, 14.0)
            state.rollOffset = reactiveExpEase(state.rollOffset, targetRoll, dt, 0.24)
        }
        state.lastHeading = headingNorm
        state.ambientPhase = dRem(state.ambientPhase + dt * (0.65 + targetOut * 1.85), 1.0)
        state.powerDialGSmooth = reactiveExpEase(state.powerDialGSmooth, gRaw, dt, 0.22)
        state.powerDialGearHoldSec = dMin(99.0, state.powerDialGearHoldSec + dt)
        if let liveWatts = s.vehiclePowerWatts {
            if state.powerMix < 0.05 {
                state.powerDialWattsSmooth = liveWatts
                state.powerDialShiftReset = false
                state.powerDialGearHoldSec = 99.0
                state.powerDialRegenActive = liveWatts < -60.0
                let initDriveW = dMax(0.0, liveWatts)
                state.virtualPowerGear = liveWatts <= 0.0 ? 1 : iMax(1, floorInt(initDriveW / 1000.0) + 1)
            } else {
                let wattsTau = liveWatts >= state.powerDialWattsSmooth ? 0.22 : 0.26
                state.powerDialWattsSmooth = reactiveExpEase(state.powerDialWattsSmooth, liveWatts, dt, wattsTau)
                if state.powerDialRegenActive {
                    if liveWatts > -20.0 && state.powerDialWattsSmooth > -20.0 {
                        state.powerDialRegenActive = false
                    }
                } else {
                    if liveWatts < -60.0 && state.powerDialWattsSmooth < -45.0 {
                        state.powerDialRegenActive = true
                    }
                }

                if liveWatts <= 25.0 || state.powerDialWattsSmooth <= 15.0 {
                    // Throttle closed / coasting / regenerative braking: return needle calmly to 0 without fake downshift rev-ups
                    state.powerDialShiftReset = false
                    let coastDrop = state.powerDialNeedleFrac * (1.0 - dExp(-dt / 0.16))
                    let stepZero = dMin(0.20, dMax(1.8 * dt, coastDrop))
                    state.powerDialNeedleFrac = dMax(0.0, state.powerDialNeedleFrac - stepZero)
                    if state.powerDialNeedleFrac <= 0.05 {
                        state.virtualPowerGear = 1
                        state.powerDialGearHoldSec = 99.0
                    }
                } else {
                    let wattsStep = 1000.0
                    let hystWatts = 65.0
                    let smoothDriveW = dMax(0.0, state.powerDialWattsSmooth)
                    let prevGear = iMax(1, state.virtualPowerGear)
                    let rawGear = iMax(1, floorInt(smoothDriveW / wattsStep) + 1)

                    if !state.powerDialShiftReset {
                        if state.powerDialNeedleFrac <= 0.04 && prevGear == 1 && rawGear > 1 && state.powerDialGearHoldSec >= 0.45 {
                            // Launching directly from 0 stop pin: engage target gear cleanly and climb smoothly from 0
                            state.virtualPowerGear = rawGear
                            state.powerDialGearHoldSec = 0.0
                        } else if rawGear > prevGear && smoothDriveW >= toDouble(prevGear) * wattsStep + hystWatts && state.powerDialGearHoldSec >= 0.50 {
                            if state.powerDialNeedleFrac >= 0.74 || state.powerDialGearHoldSec >= 0.90 {
                                state.virtualPowerGear = rawGear
                                state.powerDialGearHoldSec = 0.0
                                if state.powerDialNeedleFrac > 0.06 {
                                    state.powerDialShiftReset = true
                                }
                            }
                        } else if rawGear < prevGear && smoothDriveW < toDouble(prevGear - 1) * wattsStep - hystWatts && state.powerDialGearHoldSec >= 0.55 {
                            state.virtualPowerGear = rawGear
                            state.powerDialGearHoldSec = 0.0
                            if state.powerDialNeedleFrac > 0.06 {
                                state.powerDialShiftReset = true
                            }
                        }
                    }

                    if state.powerDialShiftReset {
                        // Fast mechanical return-spring whip back to dial head (0), strictly counter-clockwise (<50 deg/frame -> zero 360 illusion)
                        let springDrop = state.powerDialNeedleFrac * (1.0 - dExp(-dt / 0.042))
                        let stepBack = dMin(0.22, dMax(5.2 * dt, springDrop))
                        state.powerDialNeedleFrac = dMax(0.0, state.powerDialNeedleFrac - stepBack)
                        if state.powerDialNeedleFrac <= 0.025 {
                            state.powerDialNeedleFrac = 0.0
                            state.powerDialShiftReset = false
                        }
                    } else {
                        let activeGear = iMax(1, state.virtualPowerGear)
                        let gearFloor = toDouble(activeGear - 1) * wattsStep
                        let targetNeedle = dClamp((smoothDriveW - gearFloor) / wattsStep, 0.0, 1.0)
                        if targetNeedle >= state.powerDialNeedleFrac {
                            if rawGear > activeGear {
                                // Pulling briskly into upper shift zone before snapping back to 0
                                let pullUp = (1.0 - state.powerDialNeedleFrac) * (1.0 - dExp(-dt / 0.16))
                                let pullStep = dMin(0.11, dMin(2.6 * dt, dMax(0.9 * dt, pullUp)))
                                state.powerDialNeedleFrac = dClamp(state.powerDialNeedleFrac + pullStep, 0.0, 1.0)
                            } else {
                                // Smooth oil-damped mechanical climb from dial head toward reading
                                let easedUp = (targetNeedle - state.powerDialNeedleFrac) * (1.0 - dExp(-dt / 0.36))
                                let riseStep = dMin(0.065, dMin(1.40 * dt, easedUp))
                                state.powerDialNeedleFrac = dClamp(state.powerDialNeedleFrac + riseStep, 0.0, 1.0)
                            }
                        } else {
                            let easedDown = (state.powerDialNeedleFrac - targetNeedle) * (1.0 - dExp(-dt / 0.26))
                            let fallStep = dMin(0.09, dMin(2.0 * dt, easedDown))
                            state.powerDialNeedleFrac = dClamp(state.powerDialNeedleFrac - fallStep, 0.0, 1.0)
                        }
                    }
                }
            }
        } else {
            state.powerDialShiftReset = false
            state.powerDialRegenActive = false
            let targetGNeedle = dClamp(dAbs(state.powerDialGSmooth), 0.0, 1.0)
            if targetGNeedle >= state.powerDialNeedleFrac {
                let gUp = (targetGNeedle - state.powerDialNeedleFrac) * (1.0 - dExp(-dt / 0.28))
                state.powerDialNeedleFrac = dClamp(state.powerDialNeedleFrac + dMin(0.07, dMin(1.6 * dt, gUp)), 0.0, 1.0)
            } else {
                let gDown = (state.powerDialNeedleFrac - targetGNeedle) * (1.0 - dExp(-dt / 0.22))
                state.powerDialNeedleFrac = dClamp(state.powerDialNeedleFrac - dMin(0.09, dMin(2.2 * dt, gDown)), 0.0, 1.0)
            }
        }

        let rheoWatts = s.vehiclePowerWatts ?? state.lastValidPowerWatts
        let isPeakBurst = (sig.hasPower && (targetOut >= 0.84 || rheoWatts >= 2200.0)) || (!sig.hasPower && gPos >= 0.78)
        if isPeakBurst {
            state.rheoPeakHoldSec = dMin(1.6, state.rheoPeakHoldSec + dt)
        } else {
            state.rheoPeakHoldSec = dMax(0.0, state.rheoPeakHoldSec - dt * 1.15)
        }
        let prevT = state.rheoActiveTier
        var nextTier = prevT
        if state.rheoPeakHoldSec >= 0.55 || speed >= 50.0 {
            nextTier = 3
        } else if prevT == 3 {
            if speed < 47.8 && state.rheoPeakHoldSec <= 0.10 {
                nextTier = speed >= 23.2 ? 2 : 1
            }
        } else if prevT == 2 {
            if speed >= 50.0 {
                nextTier = 3
            } else if speed < 23.2 {
                nextTier = 1
            }
        } else {
            if speed >= 50.0 {
                nextTier = 3
            } else if speed >= 25.0 {
                nextTier = 2
            }
        }
        state.rheoActiveTier = nextTier
        let tw1 = nextTier == 1 ? 1.0 : 0.0
        let tw2 = nextTier == 2 ? 1.0 : 0.0
        let tw3 = nextTier == 3 ? 1.0 : 0.0
        let rw1 = reactiveExpEase(state.rheoW1, tw1, dt, 0.28)
        let rw2 = reactiveExpEase(state.rheoW2, tw2, dt, 0.28)
        let rw3 = reactiveExpEase(state.rheoW3, tw3, dt, 0.28)
        let rSum = dMax(0.0001, rw1 + rw2 + rw3)
        state.rheoW1 = rw1 / rSum
        state.rheoW2 = rw2 / rSum
        state.rheoW3 = rw3 / rSum

        var targetSlider = speed < 25.0 ? ((speed / 25.0) / 3.0) : (speed < 50.0 ? ((1.0 + (speed - 25.0) / 25.0) / 3.0) : ((2.0 + dClamp((speed - 50.0) / 25.0, 0.0, 1.0)) / 3.0))
        if nextTier == 3 && speed < 50.0 {
            targetSlider = dMax(targetSlider, 0.70 + 0.30 * targetOut)
        }
        state.rheoSliderPos = reactiveExpEase(state.rheoSliderPos, dClamp(targetSlider, 0.0, 1.0), dt, 0.14)
    }

    let effectiveNav = sig.isNavActive ? liveNav : state.lastActiveNav
    let effectiveTires = sig.hasTirePressure ? s.tirePressure : state.lastValidTires
    let effectiveGear = sig.hasVehicleGear ? s.vehicleGear : state.lastValidGear
    return DashThemeContext(
        screen: screen,
        metrics: metrics,
        s: s,
        signals: sig,
        power: power,
        battery: bat,
        effectiveNav: effectiveNav,
        effectiveTires: effectiveTires,
        effectiveGear: effectiveGear,
        fx: state,
        now: now
    )
}
