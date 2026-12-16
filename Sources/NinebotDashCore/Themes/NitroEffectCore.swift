// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// MARK: - Pluggable Nitro Effect Core (State Machine, Color Palettes, Context & Shared NOS Tank Widget)
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.
//
// Shared across BOTH the built-in default Nitro effect (`drawDefaultNitroEffect` in `NitroWarpOverlay.swift`)
// and any theme-declared custom Nitro effect (`// nitroEntry: <funcName>` in `*Theme.swift`).
//
// Custom Nitro effects receive `(canvas: DashCanvas, ctx: NitroEffectContext)` across the full screen
// (`0..ctx.screen.width x 0..ctx.screen.height`) and may freely drive either:
//   - Immediate 1-stage visuals via `ctx.fx.activeMix`, `ctx.fx.ignitionFlash`, `ctx.fx.effectTime`,
//     `ctx.fx.shuttlePhase`, and `ctx.fx.smoothedIntensity`, OR
//   - 3-stage strobe -> warp -> takeover choreography respecting the user's `s.nitro.strobeDelaySec`
//     slider via `ctx.fx.strobeMix`, `ctx.fx.edgeSteadyMix`, `ctx.fx.shuttleMix`, `ctx.fx.takeoverMix`,
//     `ctx.fx.strobePhase`, and `ctx.fx.entryElapsed`.
//
// Custom Nitro effects may either use their own theme-specific colors or inherit the user's selected
// 8-color Nitro palette directly via `ctx.scheme` (and `nitroPrismColor(...)` when `ctx.scheme.isPrism`).

public final class NitroOverlayFXState {
    public var lastStamp: Double = -1.0
    public var dt: Double = 0.0
    public var didSnap: Bool = true
    public var activeMix: Double = 0.0
    public var strobeMix: Double = 0.0
    public var edgeSteadyMix: Double = 0.0
    public var shuttleMix: Double = 0.0
    public var takeoverMix: Double = 0.0
    public var entryElapsed: Double = 0.0
    public var effectTime: Double = 0.0
    public var ignitionFlash: Double = 0.0
    public var shuttlePhase: Double = 0.37
    public var strobePhase: Double = 0.06
    public var smoothedIntensity: Double = 1.0
    public var wasActive: Bool = false
    public var lastThemeKey: String = ""

    public init() {}
}

/// Shared 8-preset Nitro color palette tokens resolved from `s.nitro.colorId`.
/// Exposed publicly so custom theme Nitro effects can optionally follow user-selected Nitro colors.
public struct NitroColorScheme {
    public let isPrism: Bool
    public let voidR: Double
    public let voidG: Double
    public let voidB: Double
    public let nebulaInner: DashColor
    public let strobeDeepDark: DashColor
    public let strobeDeepLight: DashColor
    public let strobeBloomDark: DashColor
    public let strobeBloomLight: DashColor
    public let strobeAuraDark: DashColor
    public let strobeAuraLight: DashColor
    public let strobeCoreDark: DashColor
    public let strobeCoreLight: DashColor
    public let streakDeepDark: DashColor
    public let streakDeepLight: DashColor
    public let streakSecDark: DashColor
    public let streakSecLight: DashColor
    public let streakPriDark: DashColor
    public let streakPriLight: DashColor
    public let streakCoreDark: DashColor
    public let streakCoreLight: DashColor
    public let speedGlow: DashColor
    public let powerText: DashColor
    public let powerGlow: DashColor
    public let regenText: DashColor
    public let regenGlow: DashColor
    public let gaugeStartDark: DashColor
    public let gaugeStartLight: DashColor
    public let gaugeEndDark: DashColor
    public let gaugeEndLight: DashColor
    public let gaugeAccumDark: DashColor
    public let gaugeAccumLight: DashColor
}

/// Unified context passed to every Nitro effect entry (`drawDefaultNitroEffect` or theme-declared `nitroEntry`).
public struct NitroEffectContext {
    public let screen: DashScreenProfile
    public let metrics: DashScaleMetrics
    public let fx: NitroOverlayFXState
    public let powerFX: PowerFXState
    public let reactiveFX: ReactiveThemeState
    public let s: TelemetrySnapshot
    public let isLightTheme: Bool
    public let scheme: NitroColorScheme
    public let now: Double
}

/// Builds a `NitroEffectContext` for the current frame and screen profile.
public func makeNitroEffectContext(
    canvas: DashCanvas,
    nitroFX: NitroOverlayFXState,
    powerFX: PowerFXState,
    reactiveFX: ReactiveThemeState,
    s: TelemetrySnapshot,
    isLightTheme: Bool
) -> NitroEffectContext {
    let sp = canvas.screen
    return NitroEffectContext(
        screen: sp,
        metrics: computeScaleMetrics(screen: sp),
        fx: nitroFX,
        powerFX: powerFX,
        reactiveFX: reactiveFX,
        s: s,
        isLightTheme: isLightTheme,
        scheme: resolveNitroColorScheme(colorId: s.nitro.colorId),
        now: snapshotClockSec(s)
    )
}

/// Returns true while any Nitro visual channel is active or still fading out.
public func isNitroOverlayFXVisible(_ fx: NitroOverlayFXState) -> Bool {
    return fx.activeMix > 0.006
        || fx.strobeMix > 0.006
        || fx.edgeSteadyMix > 0.006
        || fx.shuttleMix > 0.006
        || fx.takeoverMix > 0.006
}

/// Returns true when the standard 3-stage takeover backdrop (`voidAlpha = smoothstep(tMix / 0.64)`)
/// has reached 100% opacity, allowing host renderers to skip drawing the underlying base theme.
public func defaultNitroEffectIsFullyOpaque(_ fx: NitroOverlayFXState) -> Bool {
    return fx.takeoverMix >= 0.645
}

/// Branchless HSV -> RGB helper (`hueTurn` wraps `[0, 1)`) for full-spectrum RGB Prism mode.
public func nitroPrismColor(hueTurn: Double, sat: Double, bri: Double) -> DashColor {
    let h = dRem(dRem(hueTurn, 1.0) + 1.0, 1.0)
    let s = dClamp(sat, 0.0, 1.0)
    let v = dClamp(bri, 0.0, 1.0)
    let r0 = dClamp(dAbs(h * 6.0 - 3.0) - 1.0, 0.0, 1.0)
    let g0 = dClamp(2.0 - dAbs(h * 6.0 - 2.0), 0.0, 1.0)
    let b0 = dClamp(2.0 - dAbs(h * 6.0 - 4.0), 0.0, 1.0)
    let r = v * (1.0 - s + s * r0) * 255.0
    let g = v * (1.0 - s + s * g0) * 255.0
    let b = v * (1.0 - s + s * b0) * 255.0
    return rgba(r, g, b)
}

/// Resolves one of the 8 user-configurable Nitro color palettes (`s.nitro.colorId`, default `"purple"`).
public func resolveNitroColorScheme(colorId: String) -> NitroColorScheme {
    if colorId == "cyan" {
        return NitroColorScheme(
            isPrism: false,
            voidR: 2.0, voidG: 6.0, voidB: 13.0,
            nebulaInner: rgba(10.0, 118.0, 214.0),
            strobeDeepDark: rgba(12.0, 108.0, 248.0),
            strobeDeepLight: rgba(8.0, 92.0, 218.0),
            strobeBloomDark: rgba(24.0, 202.0, 255.0),
            strobeBloomLight: rgba(10.0, 156.0, 232.0),
            strobeAuraDark: rgba(64.0, 242.0, 255.0),
            strobeAuraLight: rgba(14.0, 188.0, 238.0),
            strobeCoreDark: rgba(236.0, 253.0, 255.0),
            strobeCoreLight: rgba(186.0, 242.0, 255.0),
            streakDeepDark: rgba(14.0, 116.0, 244.0),
            streakDeepLight: rgba(10.0, 96.0, 214.0),
            streakSecDark: rgba(34.0, 211.0, 255.0),
            streakSecLight: rgba(12.0, 158.0, 228.0),
            streakPriDark: rgba(0.0, 245.0, 232.0),
            streakPriLight: rgba(8.0, 186.0, 212.0),
            streakCoreDark: rgba(232.0, 252.0, 255.0),
            streakCoreLight: rgba(16.0, 142.0, 224.0),
            speedGlow: rgba(24.0, 214.0, 255.0),
            powerText: rgba(168.0, 242.0, 255.0),
            powerGlow: rgba(14.0, 192.0, 248.0),
            regenText: rgba(112.0, 242.0, 198.0),
            regenGlow: rgba(52.0, 211.0, 153.0),
            gaugeStartDark: rgba(14.0, 165.0, 233.0),
            gaugeStartLight: rgba(2.0, 132.0, 199.0),
            gaugeEndDark: rgba(34.0, 242.0, 232.0),
            gaugeEndLight: rgba(6.0, 182.0, 212.0),
            gaugeAccumDark: rgba(59.0, 130.0, 246.0),
            gaugeAccumLight: rgba(37.0, 99.0, 235.0)
        )
    } else if colorId == "crimson" {
        return NitroColorScheme(
            isPrism: false,
            voidR: 12.0, voidG: 2.0, voidB: 4.0,
            nebulaInner: rgba(196.0, 22.0, 48.0),
            strobeDeepDark: rgba(206.0, 16.0, 52.0),
            strobeDeepLight: rgba(186.0, 14.0, 44.0),
            strobeBloomDark: rgba(255.0, 48.0, 72.0),
            strobeBloomLight: rgba(224.0, 28.0, 56.0),
            strobeAuraDark: rgba(255.0, 104.0, 42.0),
            strobeAuraLight: rgba(238.0, 68.0, 28.0),
            strobeCoreDark: rgba(255.0, 242.0, 232.0),
            strobeCoreLight: rgba(255.0, 196.0, 178.0),
            streakDeepDark: rgba(212.0, 18.0, 52.0),
            streakDeepLight: rgba(184.0, 16.0, 44.0),
            streakSecDark: rgba(255.0, 52.0, 72.0),
            streakSecLight: rgba(218.0, 28.0, 56.0),
            streakPriDark: rgba(255.0, 118.0, 36.0),
            streakPriLight: rgba(232.0, 76.0, 20.0),
            streakCoreDark: rgba(255.0, 238.0, 224.0),
            streakCoreLight: rgba(214.0, 32.0, 48.0),
            speedGlow: rgba(255.0, 52.0, 76.0),
            powerText: rgba(255.0, 192.0, 176.0),
            powerGlow: rgba(255.0, 72.0, 48.0),
            regenText: rgba(112.0, 242.0, 198.0),
            regenGlow: rgba(52.0, 211.0, 153.0),
            gaugeStartDark: rgba(225.0, 29.0, 72.0),
            gaugeStartLight: rgba(190.0, 18.0, 60.0),
            gaugeEndDark: rgba(255.0, 108.0, 36.0),
            gaugeEndLight: rgba(234.0, 88.0, 12.0),
            gaugeAccumDark: rgba(190.0, 24.0, 93.0),
            gaugeAccumLight: rgba(157.0, 23.0, 77.0)
        )
    } else if colorId == "gold" {
        return NitroColorScheme(
            isPrism: false,
            voidR: 11.0, voidG: 6.0, voidB: 2.0,
            nebulaInner: rgba(198.0, 112.0, 12.0),
            strobeDeepDark: rgba(214.0, 98.0, 8.0),
            strobeDeepLight: rgba(188.0, 82.0, 6.0),
            strobeBloomDark: rgba(255.0, 164.0, 18.0),
            strobeBloomLight: rgba(224.0, 128.0, 8.0),
            strobeAuraDark: rgba(255.0, 214.0, 48.0),
            strobeAuraLight: rgba(238.0, 168.0, 16.0),
            strobeCoreDark: rgba(255.0, 252.0, 232.0),
            strobeCoreLight: rgba(255.0, 228.0, 164.0),
            streakDeepDark: rgba(218.0, 108.0, 12.0),
            streakDeepLight: rgba(186.0, 88.0, 8.0),
            streakSecDark: rgba(255.0, 168.0, 24.0),
            streakSecLight: rgba(218.0, 134.0, 12.0),
            streakPriDark: rgba(255.0, 216.0, 58.0),
            streakPriLight: rgba(232.0, 168.0, 18.0),
            streakCoreDark: rgba(255.0, 250.0, 226.0),
            streakCoreLight: rgba(204.0, 118.0, 10.0),
            speedGlow: rgba(255.0, 178.0, 28.0),
            powerText: rgba(255.0, 232.0, 168.0),
            powerGlow: rgba(245.0, 158.0, 11.0),
            regenText: rgba(112.0, 242.0, 198.0),
            regenGlow: rgba(52.0, 211.0, 153.0),
            gaugeStartDark: rgba(245.0, 158.0, 11.0),
            gaugeStartLight: rgba(217.0, 119.0, 6.0),
            gaugeEndDark: rgba(253.0, 224.0, 71.0),
            gaugeEndLight: rgba(234.0, 179.0, 8.0),
            gaugeAccumDark: rgba(234.0, 88.0, 12.0),
            gaugeAccumLight: rgba(194.0, 65.0, 12.0)
        )
    } else if colorId == "emerald" {
        return NitroColorScheme(
            isPrism: false,
            voidR: 2.0, voidG: 10.0, voidB: 5.0,
            nebulaInner: rgba(12.0, 168.0, 84.0),
            strobeDeepDark: rgba(8.0, 168.0, 88.0),
            strobeDeepLight: rgba(6.0, 142.0, 72.0),
            strobeBloomDark: rgba(36.0, 238.0, 124.0),
            strobeBloomLight: rgba(16.0, 192.0, 96.0),
            strobeAuraDark: rgba(138.0, 255.0, 72.0),
            strobeAuraLight: rgba(64.0, 214.0, 68.0),
            strobeCoreDark: rgba(238.0, 255.0, 242.0),
            strobeCoreLight: rgba(192.0, 252.0, 212.0),
            streakDeepDark: rgba(12.0, 182.0, 92.0),
            streakDeepLight: rgba(8.0, 148.0, 76.0),
            streakSecDark: rgba(46.0, 242.0, 126.0),
            streakSecLight: rgba(18.0, 188.0, 96.0),
            streakPriDark: rgba(142.0, 255.0, 68.0),
            streakPriLight: rgba(68.0, 206.0, 42.0),
            streakCoreDark: rgba(236.0, 255.0, 242.0),
            streakCoreLight: rgba(14.0, 166.0, 82.0),
            speedGlow: rgba(46.0, 242.0, 126.0),
            powerText: rgba(186.0, 255.0, 212.0),
            powerGlow: rgba(24.0, 218.0, 108.0),
            regenText: rgba(112.0, 232.0, 255.0),
            regenGlow: rgba(34.0, 211.0, 238.0),
            gaugeStartDark: rgba(16.0, 185.0, 129.0),
            gaugeStartLight: rgba(5.0, 150.0, 105.0),
            gaugeEndDark: rgba(132.0, 255.0, 72.0),
            gaugeEndLight: rgba(22.0, 163.0, 74.0),
            gaugeAccumDark: rgba(20.0, 184.0, 166.0),
            gaugeAccumLight: rgba(13.0, 148.0, 136.0)
        )
    } else if colorId == "pink" {
        return NitroColorScheme(
            isPrism: false,
            voidR: 11.0, voidG: 2.0, voidB: 9.0,
            nebulaInner: rgba(206.0, 24.0, 136.0),
            strobeDeepDark: rgba(198.0, 20.0, 138.0),
            strobeDeepLight: rgba(176.0, 16.0, 122.0),
            strobeBloomDark: rgba(255.0, 58.0, 178.0),
            strobeBloomLight: rgba(222.0, 32.0, 148.0),
            strobeAuraDark: rgba(255.0, 112.0, 214.0),
            strobeAuraLight: rgba(238.0, 64.0, 178.0),
            strobeCoreDark: rgba(255.0, 240.0, 250.0),
            strobeCoreLight: rgba(255.0, 196.0, 234.0),
            streakDeepDark: rgba(212.0, 26.0, 148.0),
            streakDeepLight: rgba(182.0, 18.0, 126.0),
            streakSecDark: rgba(56.0, 228.0, 255.0),
            streakSecLight: rgba(16.0, 172.0, 218.0),
            streakPriDark: rgba(255.0, 68.0, 188.0),
            streakPriLight: rgba(224.0, 34.0, 156.0),
            streakCoreDark: rgba(255.0, 236.0, 248.0),
            streakCoreLight: rgba(208.0, 28.0, 146.0),
            speedGlow: rgba(255.0, 64.0, 186.0),
            powerText: rgba(255.0, 192.0, 234.0),
            powerGlow: rgba(244.0, 56.0, 172.0),
            regenText: rgba(112.0, 242.0, 198.0),
            regenGlow: rgba(52.0, 211.0, 153.0),
            gaugeStartDark: rgba(236.0, 72.0, 153.0),
            gaugeStartLight: rgba(219.0, 39.0, 119.0),
            gaugeEndDark: rgba(56.0, 228.0, 255.0),
            gaugeEndLight: rgba(14.0, 165.0, 233.0),
            gaugeAccumDark: rgba(192.0, 38.0, 211.0),
            gaugeAccumLight: rgba(162.0, 28.0, 175.0)
        )
    } else if colorId == "ice" {
        return NitroColorScheme(
            isPrism: false,
            voidR: 3.0, voidG: 6.0, voidB: 12.0,
            nebulaInner: rgba(88.0, 148.0, 214.0),
            strobeDeepDark: rgba(76.0, 138.0, 224.0),
            strobeDeepLight: rgba(52.0, 108.0, 196.0),
            strobeBloomDark: rgba(164.0, 214.0, 255.0),
            strobeBloomLight: rgba(92.0, 158.0, 232.0),
            strobeAuraDark: rgba(224.0, 244.0, 255.0),
            strobeAuraLight: rgba(136.0, 192.0, 248.0),
            strobeCoreDark: rgba(255.0, 255.0, 255.0),
            strobeCoreLight: rgba(218.0, 238.0, 255.0),
            streakDeepDark: rgba(118.0, 168.0, 236.0),
            streakDeepLight: rgba(74.0, 124.0, 204.0),
            streakSecDark: rgba(186.0, 222.0, 255.0),
            streakSecLight: rgba(112.0, 166.0, 232.0),
            streakPriDark: rgba(236.0, 246.0, 255.0),
            streakPriLight: rgba(148.0, 196.0, 246.0),
            streakCoreDark: rgba(255.0, 255.0, 255.0),
            streakCoreLight: rgba(88.0, 142.0, 218.0),
            speedGlow: rgba(148.0, 208.0, 255.0),
            powerText: rgba(226.0, 242.0, 255.0),
            powerGlow: rgba(112.0, 184.0, 255.0),
            regenText: rgba(112.0, 242.0, 198.0),
            regenGlow: rgba(52.0, 211.0, 153.0),
            gaugeStartDark: rgba(148.0, 197.0, 255.0),
            gaugeStartLight: rgba(59.0, 130.0, 246.0),
            gaugeEndDark: rgba(241.0, 245.0, 249.0),
            gaugeEndLight: rgba(148.0, 163.0, 184.0),
            gaugeAccumDark: rgba(96.0, 165.0, 250.0),
            gaugeAccumLight: rgba(37.0, 99.0, 235.0)
        )
    } else if colorId == "prism" {
        return NitroColorScheme(
            isPrism: true,
            voidR: 4.0, voidG: 3.0, voidB: 11.0,
            nebulaInner: rgba(132.0, 42.0, 216.0),
            strobeDeepDark: rgba(132.0, 32.0, 255.0),
            strobeDeepLight: rgba(116.0, 22.0, 228.0),
            strobeBloomDark: rgba(34.0, 211.0, 255.0),
            strobeBloomLight: rgba(14.0, 165.0, 233.0),
            strobeAuraDark: rgba(255.0, 68.0, 214.0),
            strobeAuraLight: rgba(218.0, 32.0, 182.0),
            strobeCoreDark: rgba(255.0, 248.0, 255.0),
            strobeCoreLight: rgba(242.0, 212.0, 255.0),
            streakDeepDark: rgba(138.0, 43.0, 255.0),
            streakDeepLight: rgba(112.0, 28.0, 224.0),
            streakSecDark: rgba(34.0, 211.0, 255.0),
            streakSecLight: rgba(12.0, 158.0, 228.0),
            streakPriDark: rgba(255.0, 68.0, 198.0),
            streakPriLight: rgba(218.0, 28.0, 164.0),
            streakCoreDark: rgba(252.0, 242.0, 255.0),
            streakCoreLight: rgba(148.0, 26.0, 232.0),
            speedGlow: rgba(214.0, 72.0, 255.0),
            powerText: rgba(232.0, 224.0, 255.0),
            powerGlow: rgba(56.0, 214.0, 255.0),
            regenText: rgba(112.0, 242.0, 198.0),
            regenGlow: rgba(52.0, 211.0, 153.0),
            gaugeStartDark: rgba(34.0, 211.0, 238.0),
            gaugeStartLight: rgba(6.0, 182.0, 212.0),
            gaugeEndDark: rgba(244.0, 63.0, 188.0),
            gaugeEndLight: rgba(219.0, 39.0, 119.0),
            gaugeAccumDark: rgba(168.0, 85.0, 247.0),
            gaugeAccumLight: rgba(124.0, 58.0, 237.0)
        )
    }

    // Default `"purple"`: Classic NOS Phantom Violet
    return NitroColorScheme(
        isPrism: false,
        voidR: 4.0, voidG: 2.0, voidB: 11.0,
        nebulaInner: rgba(96.0, 20.0, 196.0),
        strobeDeepDark: rgba(132.0, 32.0, 255.0),
        strobeDeepLight: rgba(116.0, 22.0, 228.0),
        strobeBloomDark: rgba(214.0, 58.0, 255.0),
        strobeBloomLight: rgba(176.0, 28.0, 238.0),
        strobeAuraDark: rgba(244.0, 76.0, 252.0),
        strobeAuraLight: rgba(208.0, 32.0, 232.0),
        strobeCoreDark: rgba(254.0, 242.0, 255.0),
        strobeCoreLight: rgba(242.0, 182.0, 255.0),
        streakDeepDark: rgba(138.0, 43.0, 255.0),
        streakDeepLight: rgba(112.0, 28.0, 224.0),
        streakSecDark: rgba(176.0, 92.0, 255.0),
        streakSecLight: rgba(136.0, 36.0, 238.0),
        streakPriDark: rgba(220.0, 68.0, 244.0),
        streakPriLight: rgba(182.0, 24.0, 220.0),
        streakCoreDark: rgba(248.0, 228.0, 255.0),
        streakCoreLight: rgba(148.0, 26.0, 232.0),
        speedGlow: rgba(198.0, 64.0, 255.0),
        powerText: rgba(232.0, 184.0, 255.0),
        powerGlow: rgba(182.0, 52.0, 255.0),
        regenText: rgba(112.0, 242.0, 198.0),
        regenGlow: rgba(52.0, 211.0, 153.0),
        gaugeStartDark: rgba(168.0, 85.0, 255.0),
        gaugeStartLight: rgba(124.0, 58.0, 237.0),
        gaugeEndDark: rgba(232.0, 68.0, 248.0),
        gaugeEndLight: rgba(192.0, 38.0, 211.0),
        gaugeAccumDark: rgba(96.0, 118.0, 255.0),
        gaugeAccumLight: rgba(79.0, 70.0, 229.0)
    )
}

/// Computes a crisp high-contrast ON/OFF strobe pulse (`0.0` in OFF half-cycle, `1.0` in ON half-cycle)
/// so left/right edge bars visibly flash hard at both 15 FPS and 30 FPS instead of blending into a static border.
public func nitroStrobePulseWave(phase: Double) -> Double {
    let p = dRem(phase, 1.0)
    if p >= 0.46 {
        return 0.0
    }
    let rise = dClamp(p / 0.04, 0.0, 1.0)
    let fall = dClamp((0.46 - p) / 0.07, 0.0, 1.0)
    return rise * fall
}

/// Advances the shared Nitro transition & phase state once per frame before theme dispatch.
/// Drives BOTH immediate channels (`activeMix`, `effectTime`, `ignitionFlash`) and the standard 3-stage
/// choreography (`strobeMix` -> `edgeSteadyMix` / `shuttleMix` / `takeoverMix`).
public func stepNitroOverlayFX(
    fx: NitroOverlayFXState,
    s: TelemetrySnapshot,
    themeKey: String
) {
    let strobePreHoldSec = dClamp(s.nitro.strobeDelaySec, 0.0, 3.0)
    let immediateEntry = strobePreHoldSec <= 0.01
    let warpDissolveSec = 0.72

    let now = snapshotClockSec(s)
    let isNowActive = s.nitro.isEnabled && s.nitro.isActive
    let rawIntensity = isNowActive ? dClamp(s.nitro.intensity, 0.75, 1.0) : fx.smoothedIntensity
    let themeChanged = (fx.lastThemeKey != "" && fx.lastThemeKey != themeKey)
    fx.lastThemeKey = themeKey

    let dt = (fx.lastStamp > 0.0 && now > fx.lastStamp) ? (now - fx.lastStamp) : -1.0
    if dt <= 0.0 || dt > 2.0 {
        fx.dt = 0.0
        fx.didSnap = true
        if fx.lastStamp < 0.0 || isNowActive != fx.wasActive || dt > 2.0 {
            if isNowActive {
                // Static single-frame snapshot (no live frame clock yet) shows steady-state active Nitro (Stage 3)
                fx.entryElapsed = strobePreHoldSec + warpDissolveSec + 0.5
                fx.effectTime = fx.entryElapsed
                fx.activeMix = 1.0
                fx.strobeMix = 0.0
                fx.edgeSteadyMix = 1.0
                fx.shuttleMix = 1.0
                fx.takeoverMix = 1.0
                fx.ignitionFlash = 0.0
                fx.smoothedIntensity = dClamp(s.nitro.intensity, 0.75, 1.0)
            } else {
                fx.entryElapsed = 0.0
                fx.effectTime = 0.0
                fx.activeMix = 0.0
                fx.strobeMix = 0.0
                fx.edgeSteadyMix = 0.0
                fx.shuttleMix = 0.0
                fx.takeoverMix = 0.0
                fx.ignitionFlash = 0.0
                fx.smoothedIntensity = 1.0
            }
            fx.wasActive = isNowActive
        }
        fx.lastStamp = now
        return
    }

    fx.dt = dt
    fx.didSnap = false

    if isNowActive {
        if immediateEntry {
            // 0.0s strobe delay: skip pre-strobe hold and enter full Nitro immediately
            if !fx.wasActive || themeChanged {
                fx.ignitionFlash = 0.85
                fx.effectTime = 0.0
            }
            fx.entryElapsed = warpDissolveSec + 0.5
            fx.activeMix = 1.0
            fx.strobeMix = 0.0
            fx.edgeSteadyMix = 1.0
            fx.shuttleMix = 1.0
            fx.takeoverMix = 1.0
        } else {
            if !fx.wasActive || themeChanged {
                if !themeChanged && fx.takeoverMix > 0.08 {
                    // Brief re-activation while still dissolving out: resume smoothly without re-running pre-strobe
                    fx.entryElapsed = strobePreHoldSec + fx.takeoverMix * warpDissolveSec
                    fx.strobeMix = 0.0
                    fx.edgeSteadyMix = 1.0
                    fx.ignitionFlash = 0.35
                } else {
                    // Fresh Nitro entry: start at Stage 1 pre-strobe with immediate bright ON beat
                    fx.entryElapsed = 0.0
                    fx.effectTime = 0.0
                    fx.strobePhase = 0.06
                    fx.activeMix = 0.0
                    fx.strobeMix = 1.0
                    fx.edgeSteadyMix = 0.0
                    fx.shuttleMix = 0.0
                    fx.takeoverMix = 0.0
                    fx.ignitionFlash = 1.0
                }
            } else {
                fx.entryElapsed += dt
            }

            let aActive = 1.0 - dExp(-dt / 0.12)
            fx.activeMix += (1.0 - fx.activeMix) * aActive
            if fx.activeMix > 0.996 {
                fx.activeMix = 1.0
            }

            if fx.entryElapsed < strobePreHoldSec {
                // Stage 1 (0.00s .. strobePreHoldSec): Pre-strobe over live original theme
                fx.strobeMix = 1.0
                fx.edgeSteadyMix = 0.0
                fx.shuttleMix = 0.0
                fx.takeoverMix = 0.0
            } else {
                // Stage 2 (strobePreHoldSec .. +0.72s) -> Stage 3: Strobe locks smoothly into steady rails + Takeover
                let warpElapsed = fx.entryElapsed - strobePreHoldSec
                let lockT = smoothstep(dClamp(warpElapsed / 0.28, 0.0, 1.0))
                fx.strobeMix = dClamp(1.0 - lockT, 0.0, 1.0)
                fx.edgeSteadyMix = lockT
                fx.shuttleMix = smoothstep(dClamp(warpElapsed / 0.20, 0.0, 1.0))
                let rawT = dClamp(warpElapsed / warpDissolveSec, 0.0, 1.0)
                fx.takeoverMix = smoothstep(rawT)
            }
        }
        fx.effectTime += dt
    } else {
        fx.entryElapsed = 0.0

        let aActive = 1.0 - dExp(-dt / 0.16)
        fx.activeMix += (0.0 - fx.activeMix) * aActive
        if fx.activeMix < 0.006 {
            fx.activeMix = 0.0
        }

        let aStrobe = 1.0 - dExp(-dt / 0.08)
        fx.strobeMix += (0.0 - fx.strobeMix) * aStrobe
        if fx.strobeMix < 0.006 {
            fx.strobeMix = 0.0
        }

        let aSteady = 1.0 - dExp(-dt / 0.18)
        fx.edgeSteadyMix += (0.0 - fx.edgeSteadyMix) * aSteady
        if fx.edgeSteadyMix < 0.006 {
            fx.edgeSteadyMix = 0.0
        }

        let aTakeover = 1.0 - dExp(-dt / 0.15)
        fx.takeoverMix += (0.0 - fx.takeoverMix) * aTakeover
        if fx.takeoverMix < 0.006 {
            fx.takeoverMix = 0.0
        }

        let aShuttle = 1.0 - dExp(-dt / 0.24)
        fx.shuttleMix += (0.0 - fx.shuttleMix) * aShuttle
        if fx.shuttleMix < 0.006 {
            fx.shuttleMix = 0.0
        }

        if isNitroOverlayFXVisible(fx) {
            fx.effectTime += dt
        } else {
            fx.effectTime = 0.0
        }
    }
    fx.wasActive = isNowActive

    let aFlash = 1.0 - dExp(-dt / 0.20)
    fx.ignitionFlash += (0.0 - fx.ignitionFlash) * aFlash

    let aInt = 1.0 - dExp(-dt / 0.12)
    fx.smoothedIntensity += (rawIntensity - fx.smoothedIntensity) * aInt

    if fx.strobeMix > 0.004 {
        // 3.6 Hz -> 4.8 Hz charge-up cadence across the pre-strobe hold (zero 15/30 FPS aliasing, safe against 0s divide)
        let preProgress = strobePreHoldSec > 0.05 ? dClamp(fx.entryElapsed / strobePreHoldSec, 0.0, 1.0) : 1.0
        let strobeHz = 3.6 + 1.2 * preProgress
        fx.strobePhase = dRem(fx.strobePhase + strobeHz * dt, 1.0)
    }

    if fx.activeMix > 0.004 || fx.shuttleMix > 0.004 || fx.takeoverMix > 0.004 {
        let shuttleRate = 2.05 + 1.35 * fx.smoothedIntensity
        fx.shuttlePhase = dRem(fx.shuttlePhase + shuttleRate * dt, 1.0)
    }

    fx.lastStamp = now
}

// MARK: - Reserved Frameless 3-State NOS Tank Widget (For Optional Theme Opt-In)

/// Returns true when the snapshot exposes a valid NOS tank state for optional theme display.
public func hasNitroTankWidget(s: TelemetrySnapshot) -> Bool {
    return s.nitro.isEnabled && s.nitro.hasTank
}

/// Reserved frameless 3-state NOS progress bar widget implementing the official Ninebot dashboard states:
/// - `s.nitro.isOpen == false` -> Disabled / cooling slate-gray cells
/// - `s.nitro.isOpen && (s.nitro.isActive || s.nitro.levelPercent >= 99.5)` -> Highlighted active palette cells
/// - Otherwise -> Standard accumulation cells
/// Strictly frameless per Spec v3.2 (zero card border or pill outline).
public func drawNitroGaugeWidget(
    canvas: DashCanvas,
    rect: DashRect,
    m: DashScaleMetrics,
    pal: DashThemePalette,
    s: TelemetrySnapshot,
    showLabel: Bool
) {
    if !hasNitroTankWidget(s: s) || rect.width < 48.0 || rect.height < 8.0 {
        return
    }

    let scheme = resolveNitroColorScheme(colorId: s.nitro.colorId)
    let frac = dClamp(s.nitro.levelPercent / 100.0, 0.0, 1.0)
    let isOpen = s.nitro.isOpen
    let isHighlight = isOpen && (s.nitro.isActive || s.nitro.levelPercent >= 99.5)

    let labelReserve = showLabel ? mWx(m, 42.0) : 0.0
    let pctReserve = showLabel ? mWx(m, 40.0) : 0.0
    let barX = rect.minX + labelReserve
    let barW = dMax(24.0, rect.width - labelReserve - pctReserve)
    let barH = dClamp(rect.height * 0.56, mHy(m, 6.0), mHy(m, 14.0))
    let barY = rect.midY - barH * 0.5

    let activeStart = pal.isDark ? scheme.gaugeStartDark : scheme.gaugeStartLight
    let activeEnd = pal.isDark ? scheme.gaugeEndDark : scheme.gaugeEndLight
    let accumStart = pal.isDark ? scheme.gaugeAccumDark : scheme.gaugeAccumLight
    let disabledGray = withAlpha(pal.textMuted, pal.isDark ? 0.36 : 0.45)
    let emptyTrack = pal.isDark ? rgba(255.0, 255.0, 255.0, 0.10) : rgba(15.0, 23.0, 42.0, 0.10)

    if showLabel {
        let tagCol = !isOpen ? pal.textMuted : (isHighlight ? activeEnd : activeStart)
        canvas.drawText(
            text: "NOS",
            x: rect.minX,
            y: rect.midY,
            size: mSp(m, 11.5),
            weight: DashFontWeight.heavy,
            color: tagCol,
            align: DashTextAlign.left
        )
        let pctStr = "\(iClamp(roundInt(s.nitro.levelPercent), 0, 100))%"
        canvas.drawText(
            text: pctStr,
            x: rect.maxX,
            y: rect.midY,
            size: mSp(m, 12.0),
            weight: DashFontWeight.heavy,
            color: !isOpen ? pal.textMuted : pal.textPrimary,
            align: DashTextAlign.right,
            monoDigits: true
        )
    }

    let cells = 12
    let gap = mWx(m, 2.5)
    let cellW = dMax(2.0, (barW - gap * toDouble(cells - 1)) / toDouble(cells))
    let exactCells = frac * toDouble(cells)

    for i in 0..<cells {
        let cx = barX + toDouble(i) * (cellW + gap)
        let cRect = DashRect(x: cx, y: barY, width: cellW, height: barH)
        let p = DashPath()
        p.addRoundedRect(cRect, mPx(m, 1.8))

        let fill = dClamp(exactCells - toDouble(i), 0.0, 1.0)
        if fill > 0.02 {
            let t = toDouble(i + 1) / toDouble(cells)
            let col: DashColor
            if !isOpen {
                col = disabledGray
            } else if scheme.isPrism && isHighlight {
                let prismBri = pal.isDark ? 1.0 : 0.88
                col = nitroPrismColor(hueTurn: 0.50 + 0.42 * t, sat: 0.88, bri: prismBri)
            } else if isHighlight {
                col = mixColor(activeStart, activeEnd, t)
            } else {
                col = mixColor(accumStart, activeStart, t)
            }
            canvas.fillPath(path: p, color: withAlpha(col, 0.35 + 0.65 * fill))
        } else {
            canvas.fillPath(path: p, color: emptyTrack)
        }
    }

    if isHighlight && frac > 0.04 {
        let headX = barX + frac * barW
        canvas.drawRadialGlow(
            cx: headX,
            cy: rect.midY,
            radius: dMax(8.0, barH * 1.5),
            innerColor: withAlpha(activeEnd, 0.65),
            outerColor: withAlpha(activeEnd, 0.0)
        )
    }
}
