// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).
// Fan-Made Tribute Notice: GPL-3.0-only applies solely to the original rendering, animation, and HUD source
// code in this file. Mecha concepts/designations ("Freedom Gundam" / "ZGMF-X10A" / "ZAFT" /
// "G.U.N.D.A.M. Complex" / "SEED") belong to SOTSU / SUNRISE / Bandai Namco Filmworks for non-commercial
// fan tribute only (see NOTICE).

import Foundation

// @ninebot-theme
// id: freedom
// swiftCase: freedom
// kotlinCase: FREEDOM
// tier: official
// order: 145
// name: 自由高达 · X10A
// shortTag: 光翼壁纸·五彩大炮
// subtitle: 3/4 电影级蓝粉火焰光翼壁纸 · 红粒排气 · 虚空锁定五彩大炮
// description: ZGMF-X10A 自由高达电影级动态壁纸 V7：稳态 3/4 侧身光之翼构图，60 FPS 连续径向蓝粉火焰流动叠加 1:1 原生机甲/黑翼遮罩、胸口与肩部单调外排红色热能粒子、跟随档位颜色常亮且切档炫光爆发的双目、柔和景深漂浮光斑、大字号无框机甲字排版、投屏瞬间触发的 SEED OS 四阶段开机自检，以及第一视角「氮气内从右往左虚空锁定 → 末尾绿圈收锁 → 加粗五彩大炮持续喷射」接管特效。（非商业同人致敬二创）
// author: @Fancy
// authorUrl: https://github.com/zyfzsi
// appearance: dark
// brands: all
// screens: all
// tags: scifi, mechanical, racing
// entry: drawFreedomGundamTheme
// nitroEntry: drawFreedomNitroEffect
// nitroOpaqueTakeover: true
// reactive: true
// navigation: true
// mapBackdrop: true
// continuousDynamic: true
// usesGear: true

// MARK: - Official Dynamic Theme: ZGMF-X10A FREEDOM GUNDAM V5 (Blue/Pink Flame Wings + Red Exhaust + Gear-Colored Eyes + Void-Lock Rainbow Nitro)
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.

// MARK: - Stateful Motion Bus

public final class FreedomFXState {
    public var lastStamp: Double = -1.0
    public var lastScreenId: String = ""
    public var hasBootedOnce: Bool = false
    public var lastDashboardConnected: Bool = false
    public var bootActive: Bool = false
    public var bootElapsedSec: Double = 99.0
    public var psSweepElapsed: Double = 99.0
    public var lastMainPowerOn: Bool = true
    public var standbyMix: Double = 0.0
    public var syncBannerElapsed: Double = 99.0
    public var prevSpeed: Double = 0.0
    public var hadStandstill: Bool = false

    public var wingSpread: Double = 0.45
    public var overdriveMix: Double = 0.0
    public var regenMix: Double = 0.0
    public var eyeGlow: Double = 0.72
    public var eyeColR: Double = 68.0
    public var eyeColG: Double = 212.0
    public var eyeColB: Double = 255.0

    // Strictly dt-integrated monotonic outward phases (NEVER reverse on deceleration/regen!)
    public var animTime: Double = 0.0
    public var scanPhase: Double = 0.0
    public var scrollPhase: Double = 0.0
    public var regenWavePhase: Double = 0.0
    public var lockPhase: Double = 0.0
    public var wingBreath: Double = 0.0
    public var wingCyclePhase: Double = 0.0
    public var ventFlowAccum: Double = 0.0
    public var wingFlowAccum: Double = 0.0
    public var bokehFlowAccum: Double = 0.0

    public init() {}
}

private struct FreedomPalette {
    let spaceDeep: DashColor
    let zaftBlue: DashColor
    let zaftIndigo: DashColor
    let osYellow: DashColor
    let osCrimson: DashColor
    let armorWhite: DashColor
    let royalBlue: DashColor
    let plasmaCyan: DashColor
    let wingMagenta: DashColor
    let vfinGold: DashColor
    let emberOrange: DashColor
    let wingRed: DashColor
    let opticMint: DashColor
    let seedViolet: DashColor
    let slateMuted: DashColor
    let textSub: DashColor
}

private struct FreedomModeDomain {
    let key: String
    let code: String
    let englishTag: String
    let chineseTag: String
    let primary: DashColor
    let secondary: DashColor
    let wingBaseSpread: Double
}

private func fgMakePalette() -> FreedomPalette {
    return FreedomPalette(
        spaceDeep: rgba(4.0, 9.0, 22.0),
        zaftBlue: rgba(34.0, 52.0, 166.0),
        zaftIndigo: rgba(10.0, 16.0, 52.0),
        osYellow: rgba(246.0, 230.0, 68.0),
        osCrimson: rgba(255.0, 34.0, 54.0),
        armorWhite: rgba(246.0, 250.0, 255.0),
        royalBlue: rgba(44.0, 136.0, 255.0),
        plasmaCyan: rgba(58.0, 232.0, 255.0),
        wingMagenta: rgba(255.0, 64.0, 148.0),
        vfinGold: rgba(255.0, 208.0, 72.0),
        emberOrange: rgba(255.0, 152.0, 64.0),
        wingRed: rgba(255.0, 58.0, 82.0),
        opticMint: rgba(54.0, 246.0, 172.0),
        seedViolet: rgba(168.0, 94.0, 255.0),
        slateMuted: rgba(148.0, 166.0, 198.0),
        textSub: rgba(204.0, 224.0, 252.0)
    )
}

private func fgToDashPalette(_ p: FreedomPalette, accent: DashColor) -> DashThemePalette {
    return DashThemePalette(
        isDark: true,
        bgPrimary: p.spaceDeep,
        surfaceFill: rgba(8.0, 16.0, 38.0, 0.78),
        surfaceStroke: withAlpha(accent, 0.48),
        trackFill: rgba(255.0, 255.0, 255.0, 0.12),
        textPrimary: p.armorWhite,
        textSecondary: p.textSub,
        textMuted: p.slateMuted,
        accentPrimary: accent,
        accentSecondary: p.plasmaCyan,
        accentWarn: p.vfinGold,
        accentDanger: p.wingRed,
        accentRegen: p.opticMint
    )
}

private func fgResolveModeDomain(label: String, speedKmh: Double, hasGear: Bool) -> FreedomModeDomain {
    let key: String
    if hasGear && strLen(label) > 0 {
        key = label
    } else if speedKmh >= 54.0 {
        key = "X2"
    } else if speedKmh >= 34.0 {
        key = "S"
    } else {
        key = "D"
    }

    if key == "A" || key == "N" {
        return FreedomModeDomain(
            key: key, code: "OS-00", englishTag: "ASSIST", chineseTag: "格纳助力",
            primary: rgba(186.0, 218.0, 252.0), secondary: rgba(96.0, 174.0, 255.0),
            wingBaseSpread: 0.22
        )
    } else if key == "R" {
        return FreedomModeDomain(
            key: key, code: "OS-R0", englishTag: "REVERSE", chineseTag: "倒车姿态",
            primary: rgba(255.0, 198.0, 68.0), secondary: rgba(255.0, 128.0, 56.0),
            wingBaseSpread: 0.25
        )
    } else if key == "E" || key == "1" {
        return FreedomModeDomain(
            key: key, code: "OS-01", englishTag: "CRUISE", chineseTag: "巡航节能",
            primary: rgba(54.0, 246.0, 172.0), secondary: rgba(54.0, 228.0, 242.0),
            wingBaseSpread: 0.34
        )
    } else if key == "D" || key == "C" || key == "2" {
        return FreedomModeDomain(
            key: key, code: "OS-02", englishTag: "FREEDOM", chineseTag: "自由巡航",
            primary: rgba(68.0, 212.0, 255.0), secondary: rgba(52.0, 144.0, 255.0),
            wingBaseSpread: 0.52
        )
    } else if key == "S" || key == "F" || key == "3" {
        return FreedomModeDomain(
            key: key, code: "OS-03", englishTag: "HiMAT", chineseTag: "高机动",
            primary: rgba(255.0, 82.0, 118.0), secondary: rgba(255.0, 206.0, 68.0),
            wingBaseSpread: 0.80
        )
    } else if key == "4" || key == "X1" || key == "x1" {
        return FreedomModeDomain(
            key: key, code: "OS-04", englishTag: "MULTI LOCK", chineseTag: "多重锁定",
            primary: rgba(182.0, 112.0, 255.0), secondary: rgba(58.0, 232.0, 255.0),
            wingBaseSpread: 0.90
        )
    } else if key == "X2" || key == "x2" {
        return FreedomModeDomain(
            key: key, code: "OS-05", englishTag: "FULL BURST", chineseTag: "全弹发射",
            primary: rgba(255.0, 208.0, 72.0), secondary: rgba(255.0, 64.0, 132.0),
            wingBaseSpread: 1.00
        )
    } else {
        return FreedomModeDomain(
            key: key, code: "OS-03", englishTag: "HiMAT", chineseTag: "高机动",
            primary: rgba(255.0, 124.0, 68.0), secondary: rgba(255.0, 208.0, 72.0),
            wingBaseSpread: 0.74
        )
    }
}

private func fgEaseOutCubic(_ t: Double) -> Double {
    let u = 1.0 - dClamp(t, 0.0, 1.0)
    return 1.0 - u * u * u
}

private func fgEaseOutQuart(_ t: Double) -> Double {
    let u = 1.0 - dClamp(t, 0.0, 1.0)
    let u2 = u * u
    return 1.0 - u2 * u2
}

private func fgSqrt(_ v: Double) -> Double {
    if v <= 0.0 {
        return 0.0
    }
    var x = dMax(1.0, v * 0.5)
    for iter in 0..<8 {
        if iter >= 0 {
            x = 0.5 * (x + v / x)
        }
    }
    return x
}

private func fgDesaturatePS(_ c: DashColor, _ psAmount: Double) -> DashColor {
    let k = dClamp(psAmount, 0.0, 1.0)
    if k >= 0.99 {
        return c
    }
    let lum = c.r * 0.28 + c.g * 0.56 + c.b * 0.16
    let gray = rgba(lum * 0.90 + 14.0, lum * 0.95 + 16.0, lum * 1.06 + 20.0, c.a)
    return mixColor(gray, c, k)
}

// MARK: - State Stepping (Testable & Deterministic)

public func stepFreedomFX(
    fx: FreedomFXState,
    ctx: DashThemeContext
) {
    let s = ctx.s
    let rfx = ctx.fx
    let now = ctx.now
    let screenChanged = strLen(fx.lastScreenId) > 0 && fx.lastScreenId != ctx.screen.id
    let rawDt = (fx.lastStamp > 0.0) ? (now - fx.lastStamp) : -1.0

    // Exact duplicate timestamp (dt == 0 on same screen): keep ongoing boot / shift / overdrive state intact
    if !screenChanged && fx.lastStamp > 0.0 && dAbs(rawDt) < 0.0001 {
        return
    }

    let isColdStart = screenChanged || fx.lastStamp < 0.0 || rawDt < 0.0
    let isLongGap = !isColdStart && rawDt > 2.0
    let dt = (isColdStart || isLongGap) ? 0.0 : rawDt
    fx.lastStamp = now
    fx.lastScreenId = ctx.screen.id

    let mode = fgResolveModeDomain(
        label: ctx.effectiveGear.label,
        speedKmh: s.speedKmh,
        hasGear: ctx.signals.hasVehicleGear && rfx.gearMix > 0.15
    )

    let mainPowerOn = s.vehicleMainPowerOn ?? true
    let isStandby = (s.vehicleMainPowerOn == false)
    let liveWatts = s.vehiclePowerWatts ?? 0.0
    let isRegenNow = (ctx.signals.hasPower && (rfx.loadRegenFrac > 0.04 || liveWatts < -40.0))
        || (!ctx.signals.hasPower && s.longitudinalG < -0.16)
    let isOverdriveNow = !isStandby && (
        (ctx.signals.hasPower && (liveWatts >= 2600.0 || (liveWatts >= 2200.0 && rfx.loadOutFrac >= 0.78) || rfx.speedFrac >= 0.86))
        || (!ctx.signals.hasPower && (s.longitudinalG >= 0.48 || rfx.speedFrac >= 0.86))
    )

    let targetWing = dClamp(
        mode.wingBaseSpread * 0.56 + rfx.speedFrac * 0.34 + rfx.loadOutFrac * 0.28 + (isOverdriveNow ? 0.20 : 0.0) - (isStandby ? 0.36 : 0.0),
        0.10,
        1.0
    )
    let targetOverdrive = isOverdriveNow ? 1.0 : 0.0
    let targetRegen = isRegenNow ? dClamp(dMax(rfx.loadRegenFrac * 1.35, 0.35), 0.0, 1.0) : 0.0
    let targetStandby = isStandby ? 1.0 : 0.0
    let targetEye = isStandby ? 0.16 : dClamp(0.66 + rfx.speedFrac * 0.22 + rfx.loadOutFrac * 0.22, 0.52, 1.0)

    if isColdStart {
        // Static single-frame snapshot / gallery preview / first frame before live clock:
        // render the crisp live Freedom Gundam dynamic wallpaper immediately.
        fx.hasBootedOnce = false
        fx.lastDashboardConnected = s.dashboardConnected
        fx.bootActive = false
        fx.bootElapsedSec = 99.0
        fx.psSweepElapsed = 99.0
        fx.lastMainPowerOn = mainPowerOn
        fx.standbyMix = targetStandby
        fx.syncBannerElapsed = 99.0
        fx.prevSpeed = s.speedKmh
        fx.hadStandstill = s.speedKmh < 0.8
        fx.wingSpread = targetWing
        fx.overdriveMix = targetOverdrive
        fx.regenMix = targetRegen
        fx.eyeGlow = targetEye
        fx.eyeColR = mode.primary.r
        fx.eyeColG = mode.primary.g
        fx.eyeColB = mode.primary.b
        let seed = dAbs(s.displayedTripDistanceKm * 2.71 + s.speedKmh * 0.043 + dAbs(now) * 0.11)
        fx.animTime = dRem(seed, 60.0)
        fx.scanPhase = dRem(seed * 0.73, 1.0)
        fx.scrollPhase = dRem(seed * 1.19, 1.0)
        fx.regenWavePhase = dRem(seed * 0.89, 1.0)
        fx.lockPhase = dRem(seed * 0.61, 1.0)
        fx.wingBreath = dRem(seed * 0.37, 1.0)
        fx.wingCyclePhase = dRem(seed * 0.67, 1.0)
        fx.ventFlowAccum = dRem(seed * 0.91, 100.0)
        fx.wingFlowAccum = dRem(seed * 0.67, 100.0)
        fx.bokehFlowAccum = dRem(seed * 0.43, 100.0)
        return
    }

    if isLongGap {
        // Returning after a >2s pause (for example after Stage-3 opaque Nitro takeover ends):
        // snap smooth values cleanly, and NEVER reset `hasBootedOnce` while casting stays connected!
        if !s.dashboardConnected {
            fx.hasBootedOnce = false
            fx.bootActive = false
            fx.bootElapsedSec = 99.0
        }
        fx.lastDashboardConnected = s.dashboardConnected
        fx.lastMainPowerOn = mainPowerOn
        fx.standbyMix = targetStandby
        fx.prevSpeed = s.speedKmh
        fx.wingSpread = targetWing
        fx.overdriveMix = targetOverdrive
        fx.regenMix = targetRegen
        fx.eyeGlow = targetEye
        fx.eyeColR = mode.primary.r
        fx.eyeColG = mode.primary.g
        fx.eyeColB = mode.primary.b
        return
    }

    // Trigger Gundam SEED OS boot sequence ONLY while casting (`s.dashboardConnected == true`):
    //   1) The instant casting connects (`false -> true`) or first live frame when already casting
    //   2) Vehicle main power transitioning OFF -> ON while casting
    if !s.dashboardConnected {
        fx.hasBootedOnce = false
        if fx.bootActive {
            fx.bootActive = false
            fx.bootElapsedSec = 99.0
        }
    } else {
        let powerWokeUp = (!fx.lastMainPowerOn && mainPowerOn)
        if !fx.hasBootedOnce {
            fx.hasBootedOnce = true
            if s.isSimulated || s.speedKmh < 8.0 {
                fx.bootActive = true
                fx.bootElapsedSec = 0.0
            } else {
                // Mid-ride live theme switch while casting: never obscure speed; run brief non-blocking optical sweep
                fx.bootActive = false
                fx.bootElapsedSec = 99.0
                fx.psSweepElapsed = 0.0
            }
        } else if powerWokeUp {
            fx.bootActive = true
            fx.bootElapsedSec = 0.0
            fx.syncBannerElapsed = 0.0
        }
    }
    fx.lastDashboardConnected = s.dashboardConnected
    fx.lastMainPowerOn = mainPowerOn

    if fx.bootActive {
        fx.bootElapsedSec += dt
        if fx.bootElapsedSec >= 2.85 {
            fx.bootActive = false
            fx.bootElapsedSec = 99.0
            fx.syncBannerElapsed = 0.0
        }
    }

    if fx.psSweepElapsed < 2.0 {
        fx.psSweepElapsed += dt
    }

    if s.speedKmh < 0.8 {
        fx.hadStandstill = true
    } else if fx.hadStandstill && s.speedKmh >= 2.4 && !fx.bootActive {
        fx.hadStandstill = false
        fx.syncBannerElapsed = 0.0
    }
    fx.prevSpeed = s.speedKmh

    if fx.syncBannerElapsed < 5.0 {
        fx.syncBannerElapsed += dt
    }

    fx.standbyMix = reactiveExpEase(fx.standbyMix, targetStandby, dt, 0.16)
    fx.wingSpread = reactiveExpEase(fx.wingSpread, targetWing, dt, targetWing >= fx.wingSpread ? 0.13 : 0.22)
    fx.overdriveMix = reactiveExpEase(fx.overdriveMix, targetOverdrive, dt, isOverdriveNow ? 0.12 : 0.22)
    fx.regenMix = reactiveExpEase(fx.regenMix, targetRegen, dt, isRegenNow ? 0.10 : 0.18)
    fx.eyeGlow = reactiveExpEase(fx.eyeGlow, targetEye, dt, 0.14)
    fx.eyeColR = reactiveExpEase(fx.eyeColR, mode.primary.r, dt, 0.12)
    fx.eyeColG = reactiveExpEase(fx.eyeColG, mode.primary.g, dt, 0.12)
    fx.eyeColB = reactiveExpEase(fx.eyeColB, mode.primary.b, dt, 0.12)

    fx.animTime += dt
    fx.scanPhase = dRem(fx.scanPhase + dt * (0.24 + rfx.speedFrac * 0.42), 1.0)
    fx.scrollPhase = dRem(fx.scrollPhase + dt * (0.30 + fx.overdriveMix * 0.48), 1.0)
    fx.regenWavePhase = dRem(fx.regenWavePhase + dt * (0.70 + fx.regenMix * 0.80), 1.0)
    fx.lockPhase = dRem(fx.lockPhase + dt * (0.28 + rfx.speedFrac * 0.24 + fx.overdriveMix * 0.46), 1.0)
    fx.wingBreath = dRem(fx.wingBreath + dt * (0.22 + rfx.speedFrac * 0.30), 1.0)

    // Strictly monotonic outward flow accumulators (rate is ALWAYS > 0 even during hard braking/regen!)
    let standScale = 1.0 - fx.standbyMix * 0.65
    let ventRate = (0.78 + 0.85 * rfx.speedFrac + 0.55 * rfx.loadOutFrac + 0.45 * fx.overdriveMix) * standScale
    let wingRate = (0.56 + 0.76 * rfx.speedFrac + 0.46 * rfx.loadOutFrac + 0.60 * fx.overdriveMix) * standScale
    let wingCycleRate = (0.58 + 0.72 * rfx.speedFrac + 0.44 * rfx.loadOutFrac + 0.58 * fx.overdriveMix) * standScale
    let bokehRate = (0.09 + 0.14 * rfx.speedFrac + 0.08 * fx.overdriveMix) * standScale
    fx.wingCyclePhase = dRem(fx.wingCyclePhase + dt * wingCycleRate, 1.0)
    fx.ventFlowAccum = dRem(fx.ventFlowAccum + dt * ventRate, 10000.0)
    fx.wingFlowAccum = dRem(fx.wingFlowAccum + dt * wingRate, 10000.0)
    fx.bokehFlowAccum = dRem(fx.bokehFlowAccum + dt * bokehRate, 10000.0)
}

// MARK: - Precision Gundam Optical Geometry & Minimal Icons

private func fgChamferRectPath(rect: DashRect, cut: Double) -> DashPath {
    let c = dMin(cut, dMin(rect.width * 0.40, rect.height * 0.40))
    let p = DashPath()
    p.moveTo(rect.minX + c, rect.minY)
    p.lineTo(rect.maxX - c, rect.minY)
    p.lineTo(rect.maxX, rect.minY + c)
    p.lineTo(rect.maxX, rect.maxY - c)
    p.lineTo(rect.maxX - c, rect.maxY)
    p.lineTo(rect.minX + c, rect.maxY)
    p.lineTo(rect.minX, rect.maxY - c)
    p.lineTo(rect.minX, rect.minY + c)
    p.close()
    return p
}

private func fgDrawCrosshairPlus(
    canvas: DashCanvas,
    cx: Double,
    cy: Double,
    arm: Double,
    color: DashColor,
    lineW: Double
) {
    canvas.drawLine(x1: cx - arm, y1: cy, x2: cx + arm, y2: cy, color: color, width: lineW, cap: DashLineCap.square)
    canvas.drawLine(x1: cx, y1: cy - arm, x2: cx, y2: cy + arm, color: color, width: lineW, cap: DashLineCap.square)
}

/// Authentic Gundam SEED Notched Circular Optical Reticle (used for SEED OS Boot Phase 4 & 1st-Person Multi-Lock-On!).
private func fgDrawSeedOpticalReticle(
    canvas: DashCanvas,
    cx: Double,
    cy: Double,
    radius: Double,
    rotPhase: Double,
    outerCol: DashColor,
    innerCol: DashColor,
    crossCol: DashColor,
    alpha: Double,
    lineW: Double,
    detailed: Bool
) {
    if alpha <= 0.02 || radius < 7.0 {
        return
    }
    let rotDeg = rotPhase * 360.0
    let counterDeg = -rotPhase * 216.0

    let rOut = radius
    for i in 0..<4 {
        let a0 = rotDeg + toDouble(i) * 90.0 + 10.0
        let a1 = a0 + 70.0
        canvas.drawArc(
            cx: cx, cy: cy, radius: rOut,
            startDeg: a0, endDeg: a1,
            color: withAlpha(outerCol, 0.72 * alpha),
            lineWidth: lineW * 1.15, cap: DashLineCap.butt
        )
    }

    let toothCount = detailed ? 12 : 8
    let toothLen = radius * (detailed ? 0.08 : 0.14)
    for i in 0..<toothCount {
        let deg = rotDeg + toDouble(i) * (360.0 / toDouble(toothCount))
        let rad = deg * DASH_PI / 180.0
        let isMajor = (i % 2 == 0)
        let r0 = isMajor ? (rOut - toothLen * 1.15) : (rOut - toothLen * 0.55)
        let r1 = isMajor ? (rOut + toothLen * 0.70) : (rOut + toothLen * 0.25)
        canvas.drawLine(
            x1: cx + dCos(rad) * r0, y1: cy + dSin(rad) * r0,
            x2: cx + dCos(rad) * r1, y2: cy + dSin(rad) * r1,
            color: withAlpha(isMajor ? outerCol : innerCol, (isMajor ? 0.85 : 0.45) * alpha),
            width: isMajor ? (lineW * 1.45) : lineW,
            cap: DashLineCap.butt
        )
    }

    let rIn = radius * 0.72
    for i in 0..<4 {
        let a0 = counterDeg + toDouble(i) * 90.0 + 16.0
        let a1 = a0 + 54.0
        canvas.drawArc(
            cx: cx, cy: cy, radius: rIn,
            startDeg: a0, endDeg: a1,
            color: withAlpha(innerCol, 0.74 * alpha),
            lineWidth: lineW * 1.30, cap: DashLineCap.butt
        )
    }

    fgDrawCrosshairPlus(
        canvas: canvas, cx: cx, cy: cy,
        arm: dClamp(radius * (detailed ? 0.12 : 0.26), 3.5, 10.0),
        color: withAlpha(crossCol, 0.92 * alpha),
        lineW: lineW * 1.15
    )
}

/// Minimalist Nuclear Core Micro-Icon for bottom whisper bar.
private func fgDrawNuclearCoreIcon(
    canvas: DashCanvas,
    cx: Double,
    cy: Double,
    r: Double,
    color: DashColor,
    alpha: Double,
    lineW: Double
) {
    canvas.drawArc(cx: cx, cy: cy, radius: r, startDeg: 0.0, endDeg: 360.0, color: withAlpha(color, 0.88 * alpha), lineWidth: lineW, cap: DashLineCap.butt)
    canvas.fillCircle(cx: cx, cy: cy, radius: r * 0.34, color: withAlpha(lightenColor(color, 0.35), 0.96 * alpha))
    for i in 0..<4 {
        let ang = (toDouble(i) * 90.0 + 45.0) * DASH_PI / 180.0
        canvas.drawLine(
            x1: cx + dCos(ang) * r * 0.56, y1: cy + dSin(ang) * r * 0.56,
            x2: cx + dCos(ang) * r * 1.20, y2: cy + dSin(ang) * r * 1.20,
            color: withAlpha(color, 0.90 * alpha), width: lineW * 1.1, cap: DashLineCap.square
        )
    }
}

/// Piercing Cinema Anamorphic Horizontal Lens Flare (like Freedom Ascension key art!).
private func fgDrawAnamorphicFlare(
    canvas: DashCanvas,
    cx: Double,
    cy: Double,
    halfSpan: Double,
    coreRadius: Double,
    coreCol: DashColor,
    streakCol: DashColor,
    alpha: Double
) {
    if alpha <= 0.02 || halfSpan < 4.0 {
        return
    }
    // Outer soft optical bloom
    canvas.drawRadialGlow(
        cx: cx, cy: cy, radius: coreRadius * 2.4,
        innerColor: withAlpha(streakCol, 0.44 * alpha),
        outerColor: withAlpha(streakCol, 0.0)
    )
    // Wide horizontal anamorphic cyan/gold streak (left + right symmetric falloff)
    let streakH = dMax(2.2, coreRadius * 0.42)
    let leftRect = DashRect(x: cx - halfSpan, y: cy - streakH * 0.5, width: halfSpan, height: streakH)
    canvas.fillLinearGradient(
        rect: leftRect, x1: cx - halfSpan, y1: cy, x2: cx, y2: cy,
        colors: [withAlpha(streakCol, 0.0), withAlpha(streakCol, 0.55 * alpha), withAlpha(coreCol, 0.92 * alpha)],
        locations: [0.0, 0.65, 1.0]
    )
    let rightRect = DashRect(x: cx, y: cy - streakH * 0.5, width: halfSpan, height: streakH)
    canvas.fillLinearGradient(
        rect: rightRect, x1: cx, y1: cy, x2: cx + halfSpan, y2: cy,
        colors: [withAlpha(coreCol, 0.92 * alpha), withAlpha(streakCol, 0.55 * alpha), withAlpha(streakCol, 0.0)],
        locations: [0.0, 0.35, 1.0]
    )
    // Crisp razor-thin white central optical spike
    let thinSpan = halfSpan * 0.62
    canvas.drawLine(
        x1: cx - thinSpan, y1: cy, x2: cx + thinSpan, y2: cy,
        color: withAlpha(rgba(255.0, 255.0, 255.0), 0.78 * alpha),
        width: dMax(1.0, coreRadius * 0.14), cap: DashLineCap.round
    )
    // Radiant pure-white sensor core
    canvas.drawRadialGlow(
        cx: cx, cy: cy, radius: coreRadius,
        innerColor: withAlpha(rgba(255.0, 255.0, 255.0), 0.95 * alpha),
        outerColor: withAlpha(coreCol, 0.0)
    )
}

// MARK: - Live-Wallpaper Layer: Pixel-Aligned Background Wing Flames + Red Exhaust Dispersion + Gear-Colored Eyes + Floating Bokeh

/// True 60 FPS sub-pixel continuous radial flame advection strictly confined by a 1:1 native wallpaper occluder cap!
private func fgDrawAlignedWingFlames(
    canvas: DashCanvas,
    m: DashScaleMetrics,
    camCx: Double,
    camCy: Double,
    drawW: Double,
    drawH: Double,
    ctx: DashThemeContext,
    fx: FreedomFXState,
    pal: FreedomPalette,
    psActive: Double
) {
    if psActive <= 0.03 {
        return
    }
    let rfx = ctx.fx
    let flameDrive = dClamp(rfx.speedFrac * 0.50 + rfx.loadOutFrac * 0.35 + fx.overdriveMix * 0.45, 0.0, 1.0)
    let hubX = camCx + (0.585 - 0.50) * drawW
    let hubY = camCy + (0.340 - 0.42) * drawH

    // 1. 32 True 60 FPS continuously translating additive flame tongues aligned strictly to the 4 background wing flame sectors:
    //    Sector 1 (0..9):   Upper Blue Wing (-67 .. -29 deg)
    //    Sector 2 (10..17): Far-Right Crimson/Rose-Pink Thrusters (-7 .. +13 deg)
    //    Sector 3 (18..27): Lower-Right Main Pink (+35..+45 deg) & Blue (+45..+53 deg) Wing
    //    Sector 4 (28..31): Inner Lower Steep Blue Wing behind forearm (+60 .. +70 deg)
    let tongueAngs: [Double] = [
        -66.0, -61.0, -56.0, -51.0, -46.0, -41.0, -37.0, -33.0, -30.0, -49.0,
        -7.0, -4.0, -1.0, 2.0, 5.0, 8.0, 11.0, 13.0,
        35.0, 38.0, 40.5, 43.0, 45.0, 46.5, 48.0, 49.5, 51.0, 53.0,
        60.5, 63.5, 66.5, 69.5
    ]
    let tonguePink: [Int] = [
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        1, 1, 1, 1, 1, 1, 1, 1,
        1, 1, 1, 1, 1, 0, 0, 0, 0, 0,
        0, 0, 0, 0
    ]
    let tongueSector: [Int] = [
        1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
        2, 2, 2, 2, 2, 2, 2, 2,
        3, 3, 3, 3, 3, 3, 3, 3, 3, 3,
        4, 4, 4, 4
    ]

    for k in 0..<32 {
        let baseDeg = tongueAngs[k] + (hashUnit(k, 8101) - 0.5) * 3.0
        let ang = baseDeg * DASH_PI / 180.0
        let ux = dCos(ang)
        let uy = dSin(ang)
        let nx = -uy
        let ny = ux

        let sec = tongueSector[k]
        let rStartFrac: Double
        let rTravelFrac: Double
        if sec == 1 {
            rStartFrac = 0.085
            rTravelFrac = 0.27 + 0.05 * flameDrive
        } else if sec == 2 {
            rStartFrac = 0.225
            rTravelFrac = 0.22 + 0.05 * flameDrive
        } else if sec == 3 {
            rStartFrac = 0.115
            rTravelFrac = 0.33 + 0.06 * flameDrive
        } else {
            rStartFrac = 0.110
            rTravelFrac = 0.28 + 0.05 * flameDrive
        }

        let rateMul = (k % 2 == 0) ? (0.86 + hashUnit(k, 8102) * 0.28) : (1.16 + hashUnit(k, 8102) * 0.34)
        let phaseOff = hashUnit(k, 8103)
        let p = dRem(fx.wingFlowAccum * rateMul + phaseOff, 1.0)
        let rCur = (rStartFrac + (0.85 * p + 0.15 * p * p) * rTravelFrac) * drawW
        let curl = dSin(p * 5.2 + phaseOff * 6.28318) * mPx(m, 3.8) * p
        let curlDeg = dCos(p * 5.2 + phaseOff * 6.28318) * 2.2 * p

        let cx = hubX + ux * rCur + nx * curl
        let cy = hubY + uy * rCur + ny * curl

        let scaleMul = 0.84 + hashUnit(k, 8104) * 0.42
        let lenW = drawW * (0.14 + 0.09 * p) * scaleMul
        let thickH = lenW * (0.34 + 0.10 * p)

        let fadeIn = smoothstep(dClamp(p / 0.22, 0.0, 1.0))
        let fadeOut = 1.0 - smoothstep(dClamp((p - 0.46) / 0.54, 0.0, 1.0))
        let isPinkT = (tonguePink[k] == 1)
        let baseGain = (isPinkT ? 0.68 : 0.62) + 0.20 * flameDrive
        let tAlpha = dClamp(baseGain * fadeIn * fadeOut * psActive, 0.0, 0.86)

        if tAlpha > 0.012 {
            canvas.drawImage(
                name: isPinkT ? "freedom_flame_pink" : "freedom_flame_blue",
                cx: cx, cy: cy,
                width: lenW, height: thickH,
                anchorX: 0.5, anchorY: 0.5,
                rotationDeg: baseDeg + curlDeg,
                scaleX: 1.0, scaleY: 1.0,
                alpha: tAlpha,
                additive: true
            )
        }
    }

    // 2. 1:1 Native Wallpaper Occluder Cap (500x540 over x=460..960):
    //    Restores pixel-exact armor shoulder, shoulder vent, forearm, dark charcoal mechanical wing binder & struts
    //    while letting the 60 FPS continuous blue/pink flames flow strictly inside the background's exact wing channels!
    let occX = camCx - (20.0 / 960.0) * drawW
    let occY = camCy
    let occW = drawW * (500.0 / 960.0)
    let occH = drawH
    canvas.drawImage(
        name: "freedom_wing_occluder",
        cx: occX, cy: occY,
        width: occW, height: occH,
        anchorX: 0.0, anchorY: 0.42,
        rotationDeg: 0.0, scaleX: 1.0, scaleY: 1.0,
        alpha: 1.0,
        additive: false
    )

    // 3. 12 delicate outward fire micro-embers strictly aligned to the backpack hub `(0.585, 0.340)` open tips
    let sectorAngs: [Double] = [-54.0, -45.0, -36.0, -3.0, 4.0, 10.0, 38.0, 44.0, 50.0, 56.0, 61.0, 66.0]
    let sectorPink: [Int]    = [    0,     0,     0,    1,   1,    1,    1,    0,    1,    0,    0,    0]
    for cIdx in 0..<12 {
        let ang = (sectorAngs[cIdx] + (hashUnit(cIdx, 8201) - 0.5) * 4.0) * DASH_PI / 180.0
        let ux = dCos(ang)
        let uy = dSin(ang)
        let nx = -uy
        let ny = ux
        let rateMul = 0.90 + hashUnit(cIdx, 8202) * 0.45
        let p = dRem(fx.wingFlowAccum * rateMul + hashUnit(cIdx, 8203), 1.0)
        // Start strictly beyond outer mechanical binder/arm rim so sparks only emerge from outer flame tips
        let rStart = (sectorPink[cIdx] == 1 && sectorAngs[cIdx] < 20.0) ? (drawW * 0.33) : (drawW * 0.24)
        let rSpan = drawW * (0.18 + 0.06 * flameDrive)
        let rCur = rStart + p * rSpan
        let curl = dSin(p * 5.0 + toDouble(cIdx) * 1.9) * mPx(m, 6.0) * p
        let px = hubX + ux * rCur + nx * curl
        let py = hubY + uy * rCur + ny * curl
        let fade = dClamp(p * 5.0, 0.0, 1.0) * (1.0 - p) * (0.64 + 0.24 * flameDrive) * psActive
        let isPinkC = (sectorPink[cIdx] == 1)
        let outerC = isPinkC ? pal.wingMagenta : pal.plasmaCyan
        let coreC = isPinkC ? rgba(255.0, 206.0, 234.0) : rgba(210.0, 248.0, 255.0)
        let rGlow = mPx(m, (3.2 + hashUnit(cIdx, 8204) * 3.8) * (0.75 + 0.45 * p))
        canvas.drawRadialGlow(
            cx: px, cy: py, radius: rGlow,
            innerColor: withAlpha(outerC, 0.56 * fade),
            outerColor: withAlpha(outerC, 0.0)
        )
        canvas.fillCircle(
            cx: px, cy: py, radius: mPx(m, (0.95 + hashUnit(cIdx, 8205) * 0.95) * (1.0 - 0.40 * p)),
            color: withAlpha(coreC, 0.88 * fade)
        )
    }
}

/// Strictly outward-only red thermal particle dispersion for chest & shoulder exhaust vents (never sucks back inward!).
private func fgDrawRedExhaustDispersion(
    canvas: DashCanvas,
    m: DashScaleMetrics,
    ventX: Double,
    ventY: Double,
    slatDirX: Double,
    slatDirY: Double,
    slatHalfSpan: Double,
    jetDirX: Double,
    jetDirY: Double,
    maxTravel: Double,
    spreadWidth: Double,
    particleCount: Int,
    ventFlowAccum: Double,
    ventDrive: Double,
    alpha: Double,
    seedBase: Int
) {
    if alpha <= 0.03 {
        return
    }
    let perpX = -jetDirY
    let perpY = jetDirX
    let deepRed = rgba(235.0, 16.0, 46.0)
    let crimsonGlow = rgba(255.0, 38.0, 72.0)
    let hotCoral = rgba(255.0, 132.0, 148.0)
    let emberCore = rgba(255.0, 212.0, 216.0)

    // Warm crimson-red internal louver glow right inside the vent mouth
    canvas.drawRadialGlow(
        cx: ventX, cy: ventY,
        radius: mPx(m, 15.0 + 4.0 * ventDrive),
        innerColor: withAlpha(crimsonGlow, (0.36 + 0.24 * ventDrive) * alpha),
        outerColor: withAlpha(deepRed, 0.0)
    )

    // Outward-only dispersing crimson-red heat particles (strictly monotonic `ventFlowAccum`)
    for i in 0..<particleCount {
        let slatT = (hashUnit(i, seedBase + 1) - 0.5) * 2.0
        let sx = ventX + slatDirX * slatT * slatHalfSpan
        let sy = ventY + slatDirY * slatT * slatHalfSpan
        let rateMul = 0.80 + hashUnit(i, seedBase + 2) * 0.44
        let p = dRem(ventFlowAccum * rateMul + hashUnit(i, seedBase + 3), 1.0)
        // Fast vent exit, smoothly decelerating & diffusing wide into the air as p -> 1.0
        let outEase = 1.0 - (1.0 - p) * (1.0 - p)
        let dist = outEase * maxTravel * (0.72 + hashUnit(i, seedBase + 5) * 0.46)
        let fan = (hashUnit(i, seedBase + 4) - 0.5) * 2.0 * (0.14 + p * 0.96) * spreadWidth
        let curl = dSin(p * 4.4 + toDouble(i) * 1.3) * mPx(m, 4.0) * p
        let px = sx + jetDirX * dist + perpX * (fan + curl)
        let py = sy + jetDirY * dist + perpY * (fan + curl) - p * p * mHy(m, 6.5)

        let fadeIn = dClamp(p * 6.5, 0.0, 1.0)
        let fadeOut = (1.0 - p) * (1.0 - p * 0.35)
        let pa = fadeIn * fadeOut * (0.72 + 0.24 * ventDrive) * alpha

        // Soft crimson-red diffusing outer glow
        let glowR = mPx(m, 3.8 + p * 7.2)
        canvas.drawRadialGlow(
            cx: px, cy: py, radius: glowR,
            innerColor: withAlpha(crimsonGlow, 0.64 * pa),
            outerColor: withAlpha(deepRed, 0.0)
        )
        // Glowing ruby / hot-coral particle core shrinking smoothly as it disperses
        let coreR = mPx(m, (1.35 + hashUnit(i, seedBase + 6) * 1.45) * (1.05 - 0.50 * p))
        canvas.fillCircle(
            cx: px, cy: py, radius: coreR,
            color: withAlpha(p < 0.30 ? emberCore : hotCoral, 0.95 * pa)
        )
    }
}

/// Always-on gear-colored Freedom eye optic + brief horizontal ignition flare ONLY on gear shift (forehead sensor untouched!).
private func fgDrawGearColoredEye(
    canvas: DashCanvas,
    m: DashScaleMetrics,
    eyeSx: Double,
    eyeSy: Double,
    ctx: DashThemeContext,
    fx: FreedomFXState,
    domain: FreedomModeDomain
) {
    let rfx = ctx.fx
    let psFactor = 1.0 - fx.standbyMix * 0.80
    let eyeCol = fgDesaturatePS(rgba(fx.eyeColR, fx.eyeColG, fx.eyeColB), psFactor)
    let opticPulse = 0.90 + 0.10 * dSin(fx.animTime * 4.2)
    let baseEyeA = dClamp((0.90 + 0.10 * rfx.speedFrac) * opticPulse, 0.0, 1.0) * (1.0 - fx.standbyMix * 0.78)

    if baseEyeA > 0.02 {
        // 1. Localized gear-colored eye-socket bloom (constant, no wide horizontal bar during normal riding)
        canvas.drawRadialGlow(
            cx: eyeSx, cy: eyeSy,
            radius: mPx(m, 16.5),
            innerColor: withAlpha(eyeCol, 0.58 * baseEyeA),
            outerColor: withAlpha(eyeCol, 0.0)
        )
        // 2. Tight vivid gear-colored iris glow
        canvas.drawRadialGlow(
            cx: eyeSx, cy: eyeSy,
            radius: mPx(m, 7.8),
            innerColor: withAlpha(lightenColor(eyeCol, 0.25), 0.94 * baseEyeA),
            outerColor: withAlpha(eyeCol, 0.0)
        )
        // 3. Crisp angled Gundam visor eye slit matching the 3/4 profile head (-13 deg tilt)
        let dx = mPx(m, 4.5)
        let dy = -mPx(m, 1.05)
        canvas.drawLine(
            x1: eyeSx - dx, y1: eyeSy - dy,
            x2: eyeSx + dx, y2: eyeSy + dy,
            color: withAlpha(lightenColor(eyeCol, 0.35), 0.96 * baseEyeA),
            width: mLine(m, 3.1), cap: DashLineCap.round
        )
        canvas.drawLine(
            x1: eyeSx - dx * 0.58, y1: eyeSy - dy * 0.58,
            x2: eyeSx + dx * 0.58, y2: eyeSy + dy * 0.58,
            color: withAlpha(lightenColor(eyeCol, 0.80), 0.98 * baseEyeA),
            width: mLine(m, 1.5), cap: DashLineCap.round
        )
    }

    // 4. Brief horizontal gear-shift surge flare ONLY on the eye (never on forehead top sensor!)
    let shiftSec = rfx.gearShiftElapsedSec
    if shiftSec >= 0.0 && shiftSec < 0.95 {
        let ignite = fgEaseOutQuart(dClamp(shiftSec / 0.12, 0.0, 1.0))
        let decay = 1.0 - smoothstep(dClamp((shiftSec - 0.28) / 0.67, 0.0, 1.0))
        let shiftFlare = ignite * decay * (1.0 - fx.standbyMix * 0.85)
        if shiftFlare > 0.02 {
            let gearCol = domain.primary
            let gearCore = lightenColor(gearCol, 0.45)
            let span = mWx(m, 42.0 + 78.0 * shiftFlare)
            fgDrawAnamorphicFlare(
                canvas: canvas, cx: eyeSx, cy: eyeSy,
                halfSpan: span, coreRadius: mPx(m, 9.0 + 6.0 * shiftFlare),
                coreCol: gearCore, streakCol: gearCol, alpha: shiftFlare
            )
        }
    }
}

/// Floating creamy ivory-white out-of-focus elliptical & round lens bokeh motes (matching user reference particle crop!).
private func fgDrawFloatingBokehMotes(
    canvas: DashCanvas,
    w: Double,
    h: Double,
    m: DashScaleMetrics,
    fx: FreedomFXState,
    psActive: Double
) {
    if psActive <= 0.03 {
        return
    }
    for i in 0..<18 {
        let bx0 = hashUnit(i, 9401)
        let by0 = hashUnit(i, 9402)
        let rateMul = 0.70 + hashUnit(i, 9403) * 0.65
        // Strictly monotonic upward drift (never reverses on braking/deceleration!)
        let u = dRem(by0 - fx.bokehFlowAccum * rateMul + 1000.0, 1.0)
        let driftX = fx.bokehFlowAccum * rateMul * 0.22
        let swayX = dSin(fx.animTime * 0.72 + toDouble(i) * 1.4) * 0.014
        let nxPos = dRem(bx0 + driftX + swayX + 1000.0, 1.0)
        let px = nxPos * w
        let py = u * h

        let isPetal = (i % 3 == 0)
        let majorW: Double
        let minorH: Double
        if isPetal {
            majorW = mPx(m, 16.0 + hashUnit(i, 9404) * 11.0)
            minorH = majorW * (0.58 + hashUnit(i, 9405) * 0.12)
        } else {
            majorW = mPx(m, 7.5 + hashUnit(i, 9404) * 7.5)
            minorH = majorW * (0.76 + hashUnit(i, 9405) * 0.18)
        }
        let tiltDeg = -36.0 + (hashUnit(i, 9406) - 0.5) * 18.0
        let edgeFade = smoothstep(dClamp(u / 0.14, 0.0, 1.0)) * smoothstep(dClamp((1.0 - u) / 0.14, 0.0, 1.0))
        let shimmer = 0.82 + 0.18 * dSin(fx.animTime * 1.6 + toDouble(i) * 2.1)
        let speedZoneSoften = (nxPos < 0.25 && u > 0.30 && u < 0.64) ? 0.42 : 1.0
        let baseA = isPetal ? 0.68 : 0.76
        let moteAlpha = dClamp(baseA * edgeFade * shimmer * speedZoneSoften * psActive, 0.0, 0.90)

        canvas.drawImage(
            name: "freedom_bokeh_mote",
            cx: px, cy: py,
            width: majorW, height: minorH,
            anchorX: 0.5, anchorY: 0.5,
            rotationDeg: tiltDeg,
            scaleX: 1.0, scaleY: 1.0,
            alpha: moteAlpha,
            additive: false
        )
    }
}

private func fgDrawFreedomLiveWallpaper(
    canvas: DashCanvas,
    sp: DashScreenProfile,
    m: DashScaleMetrics,
    ctx: DashThemeContext,
    fx: FreedomFXState,
    pal: FreedomPalette,
    domain: FreedomModeDomain
) {
    let w = sp.width
    let h = sp.height
    let rfx = ctx.fx
    let psActive = 1.0 - fx.standbyMix * 0.80

    // 1. Rock-Solid Fixed Cinema Camera (ZERO swaying / ZERO breathing zoom / ZERO G-force drift!)
    let zoom = 1.02
    let coverScale = dMax(w / 960.0, h / 540.0) * zoom
    let drawW = 960.0 * coverScale
    let drawH = 540.0 * coverScale
    let camCx = w * 0.50
    let camCy = h * 0.42

    // Base 3D-CG studio wallpaper (`960x540`)
    canvas.drawImage(
        name: "freedom_wallpaper",
        cx: camCx, cy: camCy,
        width: drawW, height: drawH,
        anchorX: 0.50, anchorY: 0.42,
        rotationDeg: 0.0, scaleX: 1.0, scaleY: 1.0,
        alpha: 1.0, additive: false
    )

    // Exact mapped feature anchors on screen (calibrated via `grid_calibration.png`)
    let eyeSx = camCx + (0.4236 - 0.50) * drawW
    let eyeSy = camCy + (0.3505 - 0.42) * drawH
    let chestVentX = camCx + (0.415 - 0.50) * drawW
    let chestVentY = camCy + (0.600 - 0.42) * drawH
    let shVentX = camCx + (0.656 - 0.50) * drawW
    let shVentY = camCy + (0.366 - 0.42) * drawH

    // 2. True 60 FPS Continuous Radial Wing Flames + 1:1 Native Wallpaper Occluder Cap + Open-Tip Micro-Embers
    fgDrawAlignedWingFlames(
        canvas: canvas, m: m,
        camCx: camCx, camCy: camCy, drawW: drawW, drawH: drawH,
        ctx: ctx, fx: fx, pal: pal, psActive: psActive
    )

    // 3. Strictly Outward-Only Red Exhaust Dispersion on Chest & Shoulder Vents
    let ventDrive = dClamp(rfx.speedFrac * 0.55 + rfx.loadOutFrac * 0.45 + fx.overdriveMix * 0.35, 0.0, 1.0)
    // 4a. Chest Slatted Golden Exhaust Vent (胸口排气口 -> red dispersing particles outward forward-down-left)
    fgDrawRedExhaustDispersion(
        canvas: canvas, m: m,
        ventX: chestVentX, ventY: chestVentY,
        slatDirX: 0.0, slatDirY: 1.0, slatHalfSpan: mHy(m, 12.0),
        jetDirX: -0.92, jetDirY: 0.38,
        maxTravel: mPx(m, 54.0 + 20.0 * ventDrive),
        spreadWidth: mPx(m, 22.0),
        particleCount: 16,
        ventFlowAccum: fx.ventFlowAccum,
        ventDrive: ventDrive,
        alpha: psActive, seedBase: 7100
    )
    // 4b. Shoulder Outer Slatted Thruster Grille (肩膀排气口 -> red dispersing particles outward right-down)
    fgDrawRedExhaustDispersion(
        canvas: canvas, m: m,
        ventX: shVentX, ventY: shVentY,
        slatDirX: -0.18, slatDirY: 0.98, slatHalfSpan: mHy(m, 21.0),
        jetDirX: 0.90, jetDirY: 0.43,
        maxTravel: mPx(m, 66.0 + 24.0 * ventDrive),
        spreadWidth: mPx(m, 28.0),
        particleCount: 20,
        ventFlowAccum: fx.ventFlowAccum,
        ventDrive: ventDrive,
        alpha: psActive, seedBase: 7200
    )

    // 5. Always-On Gear-Colored Eye + Brief Gear-Shift Horizontal Surge (forehead sensor untouched!)
    fgDrawGearColoredEye(
        canvas: canvas, m: m,
        eyeSx: eyeSx, eyeSy: eyeSy,
        ctx: ctx, fx: fx, domain: domain
    )

    // 6. Floating Creamy Ivory-White Lens Bokeh Motes (matching user reference crop, zero meteor streaks!)
    fgDrawFloatingBokehMotes(
        canvas: canvas, w: w, h: h, m: m,
        fx: fx, psActive: psActive
    )

    // 7. Phase Shift Down Nocturnal Hangar Veil (when vehicleMainPowerOn == false)
    if fx.standbyMix > 0.02 {
        canvas.fillRect(
            rect: DashRect(x: 0.0, y: 0.0, width: w, height: h),
            color: rgba(4.0, 8.0, 20.0, 0.62 * smoothstep(fx.standbyMix))
        )
    }
}

// MARK: - Minimalist Wallpaper Floating Typography Modules (ZERO Boxes / ZERO Wireframe Clutter)

private func fgDrawMinimalTopWhisper(
    canvas: DashCanvas,
    headerRect: DashRect,
    ctx: DashThemeContext,
    pal: FreedomPalette,
    hasNavLeft: Bool,
    isStandby: Bool,
    psFactor: Double,
    alpha: Double
) {
    if alpha <= 0.02 || headerRect.width < 100.0 {
        return
    }
    let m = ctx.metrics
    let s = ctx.s
    let y = headerRect.minY + mHy(m, 11.0)
    let info = sourceIndicator(s: s, darkStyle: true)

    // Keep status whisper cleanly anchored in the dark-cobalt upper-left sky (leaves right Wings of Light 100% pure!)
    if !hasNavLeft && headerRect.width >= 200.0 {
        let titleTag = isStandby ? "ZGMF-X10A · STANDBY" : "ZGMF-X10A · FREEDOM"
        canvas.drawText(
            text: titleTag,
            x: headerRect.minX + mWx(m, 6.0),
            y: y,
            size: mSp(m, 10.0),
            weight: DashFontWeight.bold,
            color: withAlpha(pal.armorWhite, 0.76 * alpha),
            align: DashTextAlign.left,
            glowColor: rgba(4.0, 10.0, 26.0, 0.80 * alpha),
            kern: 1.4
        )
        canvas.drawText(
            text: "·  \(info.label)",
            x: headerRect.minX + mWx(m, 168.0),
            y: y,
            size: mSp(m, 9.6),
            weight: DashFontWeight.bold,
            color: withAlpha(fgDesaturatePS(info.color, psFactor), 0.90 * alpha),
            align: DashTextAlign.left,
            glowColor: rgba(4.0, 10.0, 26.0, 0.85 * alpha)
        )
    } else {
        canvas.drawText(
            text: info.label,
            x: headerRect.minX + mWx(m, 4.0),
            y: y,
            size: mSp(m, 9.8),
            weight: DashFontWeight.bold,
            color: withAlpha(fgDesaturatePS(info.color, psFactor), 0.90 * alpha),
            align: DashTextAlign.left,
            glowColor: rgba(4.0, 10.0, 26.0, 0.85 * alpha)
        )
    }
}

private func fgDrawWallpaperSpeedSignature(
    canvas: DashCanvas,
    anchorX: Double,
    speedY: Double,
    maxWidth: Double,
    ctx: DashThemeContext,
    fx: FreedomFXState,
    pal: FreedomPalette,
    domain: FreedomModeDomain,
    psFactor: Double,
    compactNav: Double,
    alpha: Double
) {
    if alpha <= 0.02 {
        return
    }
    let m = ctx.metrics
    let s = ctx.s
    let speedInt = iClamp(roundInt(dMax(0.0, s.speedKmh)), 0, 999)
    let speedStr = "\(speedInt)"

    let baseSz = dLerp(mSp(m, 92.0), mSp(m, 62.0), compactNav)
    let speedSz = dClamp(dMin(baseSz, maxWidth * 0.56), mSp(m, 44.0), mSp(m, 114.0))

    // Edge-less subtle atmospheric backdrop glow so white digits stay razor-legible on any lighting
    canvas.drawRadialGradient(
        cx: anchorX + speedSz * 0.85, cy: speedY + mHy(m, 8.0),
        radius: speedSz * 1.45,
        colors: [
            rgba(4.0, 10.0, 28.0, 0.46 * alpha),
            rgba(4.0, 10.0, 28.0, 0.0)
        ],
        locations: [0.0, 1.0]
    )

    // Sleek frameless micro-overline when Full Burst activates
    let overY = speedY - speedSz * 0.56 - mHy(m, 6.0)
    if fx.overdriveMix > 0.14 {
        let oa = smoothstep(fx.overdriveMix) * alpha
        canvas.drawText(
            text: "FULL BURST // HIGH OUTPUT",
            x: anchorX, y: overY,
            size: mSp(m, 10.5), weight: DashFontWeight.heavy,
            color: withAlpha(pal.vfinGold, 0.96 * oa),
            align: DashTextAlign.left,
            glowColor: withAlpha(pal.wingRed, 0.65 * oa),
            kern: 1.4
        )
    }

    // Colossal frameless ChakraPetch-Bold Speedometer (no leading `000` ghost clutter!)
    let activeAccent = fgDesaturatePS(
        mixColor(domain.primary, pal.vfinGold, fx.overdriveMix * 0.85),
        psFactor
    )
    canvas.drawText(
        text: speedStr,
        x: anchorX,
        y: speedY,
        size: speedSz,
        weight: DashFontWeight.heavy,
        color: withAlpha(pal.armorWhite, 0.98 * alpha),
        align: DashTextAlign.left,
        monoDigits: true,
        glowColor: withAlpha(activeAccent, (0.42 + 0.38 * fx.overdriveMix) * alpha),
        skew: -0.07,
        kern: -1.2
    )

    // Clean `KM/H` right beside digit baseline
    let digitCount = strLen(speedStr)
    let unitX = anchorX + speedSz * (digitCount >= 3 ? 1.74 : (digitCount == 2 ? 1.18 : 0.64))
    let unitY = speedY + speedSz * 0.24
    canvas.drawText(
        text: "KM/H",
        x: unitX, y: unitY,
        size: dClamp(speedSz * 0.18, mSp(m, 13.0), mSp(m, 18.0)),
        weight: DashFontWeight.bold,
        color: withAlpha(pal.textSub, 0.88 * alpha),
        align: DashTextAlign.left,
        glowColor: rgba(4.0, 10.0, 26.0, 0.72 * alpha),
        kern: 1.0
    )

    // Slim Glowing Wing-of-Light Accent Underline (widened for enlarged mode/power labels)
    let lineY = speedY + speedSz * 0.46 + mHy(m, 8.0)
    let lineW = dClamp(maxWidth * 0.92, mWx(m, 142.0), mWx(m, 214.0))
    let lineH = mHy(m, 2.8)
    canvas.fillRect(
        rect: DashRect(x: anchorX, y: lineY, width: lineW, height: lineH),
        color: rgba(255.0, 255.0, 255.0, 0.18 * alpha)
    )
    let fillFrac = dClamp(dMax(ctx.fx.speedFrac, ctx.fx.loadOutFrac), 0.08, 1.0)
    let litW = lineW * fillFrac
    canvas.fillLinearGradient(
        rect: DashRect(x: anchorX, y: lineY, width: litW, height: lineH),
        x1: anchorX, y1: lineY, x2: anchorX + litW, y2: lineY,
        colors: [
            withAlpha(activeAccent, 0.96 * alpha),
            withAlpha(lightenColor(activeAccent, 0.42), 0.98 * alpha)
        ],
        locations: [0.0, 1.0]
    )
    // Bright plasma tip spark at end of underline
    canvas.drawRadialGlow(
        cx: anchorX + litW, cy: lineY + lineH * 0.5, radius: mPx(m, 7.0),
        innerColor: withAlpha(pal.armorWhite, 0.88 * alpha),
        outerColor: withAlpha(activeAccent, 0.0)
    )

    // Frameless Mode & Live Power / G-Force Whisper directly below the accent underline (enlarged V4 fonts)
    let subY = lineY + mHy(m, 19.0)
    let shiftSec = ctx.fx.gearShiftElapsedSec
    let isShifting = (shiftSec >= 0.0 && shiftSec < 0.95)
    let pwrText: String
    let pwrCol: DashColor
    if ctx.signals.hasPower {
        let wVal = s.vehiclePowerWatts ?? ctx.fx.lastValidPowerWatts
        pwrText = "\(fmt1(wVal / 1000.0)) kW"
        pwrCol = fgDesaturatePS(fx.overdriveMix > 0.35 ? pal.vfinGold : pal.armorWhite, psFactor)
    } else {
        let g = s.longitudinalG
        pwrText = "\(dAbs(g) < 0.03 ? "0.00" : fmtSigned2(g)) G"
        pwrCol = fgDesaturatePS(pal.armorWhite, psFactor)
    }

    if isShifting {
        let inT = fgEaseOutQuart(dClamp(shiftSec / 0.14, 0.0, 1.0))
        let outT = 1.0 - smoothstep(dClamp((shiftSec - 0.65) / 0.30, 0.0, 1.0))
        let shA = inT * outT * alpha
        let prevG = strLen(ctx.fx.previousGearLabel) > 0 ? ctx.fx.previousGearLabel : "D"
        fgDrawAnamorphicFlare(
            canvas: canvas,
            cx: anchorX + lineW * 0.42, cy: subY,
            halfSpan: lineW * (0.55 + 0.35 * inT),
            coreRadius: mPx(m, 7.0),
            coreCol: domain.primary, streakCol: pal.vfinGold,
            alpha: shA * 0.42
        )
        canvas.drawText(
            text: "MODE SHIFT  \(prevG) >>> \(domain.key) · \(domain.englishTag)",
            x: anchorX, y: subY,
            size: mSp(m, 14.4), weight: DashFontWeight.heavy,
            color: withAlpha(pal.armorWhite, 0.98 * alpha),
            align: DashTextAlign.left,
            glowColor: withAlpha(domain.primary, 0.78 * alpha),
            kern: 0.8
        )
    } else {
        let modeStr = "\(domain.key)  \(domain.englishTag)"
        canvas.drawText(
            text: modeStr,
            x: anchorX, y: subY,
            size: mSp(m, 15.8), weight: DashFontWeight.heavy,
            color: withAlpha(fgDesaturatePS(domain.primary, psFactor), 0.96 * alpha),
            align: DashTextAlign.left,
            glowColor: withAlpha(domain.primary, 0.42 * alpha),
            kern: 0.8
        )
        canvas.drawText(
            text: pwrText,
            x: anchorX + lineW, y: subY,
            size: mSp(m, 15.8), weight: DashFontWeight.bold,
            color: withAlpha(pwrCol, 0.94 * alpha),
            align: DashTextAlign.right,
            monoDigits: true,
            glowColor: rgba(4.0, 10.0, 26.0, 0.72 * alpha)
        )
    }
}

/// Frameless Single-Row Bottom Whisper Strip (Enlarged V4 fonts + Spec v3.3 18.8pt TPMS without "bar" + TRIP).
private func fgDrawMinimalBottomStrip(
    canvas: DashCanvas,
    rect: DashRect,
    ctx: DashThemeContext,
    pal: FreedomPalette,
    psFactor: Double,
    alpha: Double
) {
    if alpha <= 0.02 || rect.width < 120.0 {
        return
    }
    let m = ctx.metrics
    let s = ctx.s
    let bat = ctx.battery
    let cy = rect.midY

    // Left: Nuclear Battery % + Voltage (strictly never leaks phone battery when !bat.hasData) + Range + SEED NOS
    let pctVal = bat.percent
    let batCol: DashColor
    if let p = pctVal {
        batCol = p <= 15 ? pal.wingRed : (p <= 28 ? pal.vfinGold : pal.opticMint)
    } else {
        batCol = pal.plasmaCyan
    }
    let cBat = fgDesaturatePS(batCol, psFactor)

    let lx = rect.minX + mWx(m, 6.0)
    fgDrawNuclearCoreIcon(canvas: canvas, cx: lx + mPx(m, 7.0), cy: cy, r: mPx(m, 6.5), color: cBat, alpha: alpha, lineW: mLine(m, 1.3))

    let batStr: String
    if let p = pctVal {
        if let vt = bat.voltageText {
            batStr = "\(p)%  \(vt)"
        } else {
            batStr = "\(p)%"
        }
    } else {
        if let vt = bat.voltageText {
            batStr = vt
        } else {
            batStr = "--"
        }
    }

    let batX = lx + mWx(m, 19.0)
    canvas.drawText(
        text: batStr,
        x: batX, y: cy,
        size: mSp(m, 17.0), weight: DashFontWeight.heavy,
        color: withAlpha(cBat, 0.96 * alpha),
        align: DashTextAlign.left, monoDigits: true,
        glowColor: rgba(4.0, 10.0, 26.0, 0.78 * alpha)
    )

    // Range & SEED NOS whisper right after battery (adapts cleanly on compact screens)
    if rect.width >= mWx(m, 500.0) {
        let auxX = batX + mWx(m, strLen(batStr) >= 8 ? 128.0 : 76.0)
        var auxText = ""
        if let rng = s.vehicleRangeKm {
            auxText = "续航 \(fmt0(dMax(0.0, rng))) km"
        } else {
            auxText = "极速 \(fmt0(dMax(0.0, s.maxSpeedKmh)))"
        }
        if hasNitroTankWidget(s: s) && rect.width >= mWx(m, 720.0) {
            auxText = "\(auxText)  ·  SEED \(iClamp(roundInt(s.nitro.levelPercent), 0, 100))%"
        }
        canvas.drawText(
            text: auxText,
            x: auxX, y: cy,
            size: mSp(m, 14.0), weight: DashFontWeight.bold,
            color: withAlpha(pal.textSub, 0.88 * alpha),
            align: DashTextAlign.left, monoDigits: true,
            glowColor: rgba(4.0, 10.0, 26.0, 0.75 * alpha)
        )
    }

    // Center-Right (only when TPMS has samples): Frameless Spec v3.3 TPMS (`18.8pt` pressure, ZERO "bar" text!)
    if ctx.fx.tireMix > 0.05 && rect.width >= mWx(m, 360.0) {
        let t = ctx.effectiveTires
        let tAlpha = alpha * dClamp(ctx.fx.tireMix, 0.0, 1.0)
        let tx0 = rect.minX + rect.width * 0.46

        var fWarn = false
        var fBarStr = "--"
        if let b = t.frontPressureBar {
            if b < 1.8 || b > 3.2 {
                fWarn = true
            }
            fBarStr = fmt1(b)
        }
        var rWarn = false
        var rBarStr = "--"
        if let b = t.rearPressureBar {
            if b < 1.8 || b > 3.2 {
                rWarn = true
            }
            rBarStr = fmt1(b)
        }

        canvas.drawText(
            text: "前",
            x: tx0, y: cy,
            size: mSp(m, 13.4), weight: DashFontWeight.bold,
            color: withAlpha(fgDesaturatePS(fWarn ? pal.wingRed : pal.vfinGold, psFactor), 0.92 * tAlpha),
            align: DashTextAlign.left
        )
        canvas.drawText(
            text: fBarStr,
            x: tx0 + mWx(m, 18.0), y: cy,
            size: mSp(m, 18.8), weight: DashFontWeight.heavy,
            color: withAlpha(fWarn ? pal.wingRed : pal.armorWhite, 0.98 * tAlpha),
            align: DashTextAlign.left, monoDigits: true,
            glowColor: rgba(4.0, 10.0, 26.0, 0.78 * tAlpha)
        )
        if let ft = t.frontTemperatureC {
            canvas.drawText(
                text: "\(fmt0(ft))°C",
                x: tx0 + mWx(m, 56.0), y: cy + mHy(m, 1.0),
                size: mSp(m, 12.6), weight: DashFontWeight.bold,
                color: withAlpha(pal.textSub, 0.84 * tAlpha),
                align: DashTextAlign.left, monoDigits: true
            )
        }

        let tx1 = tx0 + mWx(m, 102.0)
        canvas.drawText(
            text: "后",
            x: tx1, y: cy,
            size: mSp(m, 13.4), weight: DashFontWeight.bold,
            color: withAlpha(fgDesaturatePS(rWarn ? pal.wingRed : pal.vfinGold, psFactor), 0.92 * tAlpha),
            align: DashTextAlign.left
        )
        canvas.drawText(
            text: rBarStr,
            x: tx1 + mWx(m, 18.0), y: cy,
            size: mSp(m, 18.8), weight: DashFontWeight.heavy,
            color: withAlpha(rWarn ? pal.wingRed : pal.armorWhite, 0.98 * tAlpha),
            align: DashTextAlign.left, monoDigits: true,
            glowColor: rgba(4.0, 10.0, 26.0, 0.78 * tAlpha)
        )
        if let rt = t.rearTemperatureC {
            canvas.drawText(
                text: "\(fmt0(rt))°C",
                x: tx1 + mWx(m, 56.0), y: cy + mHy(m, 1.0),
                size: mSp(m, 12.6), weight: DashFontWeight.bold,
                color: withAlpha(pal.textSub, 0.84 * tAlpha),
                align: DashTextAlign.left, monoDigits: true
            )
        }
    }

    // Far-Right: TRIP + Clock
    let tripKm = fmt1(dMax(0.0, s.displayedTripDistanceKm))
    canvas.drawText(
        text: "TRIP \(tripKm) km  ·  \(snapshotClockText(s))",
        x: rect.maxX - mWx(m, 6.0), y: cy,
        size: mSp(m, 14.2), weight: DashFontWeight.bold,
        color: withAlpha(pal.armorWhite, 0.92 * alpha),
        align: DashTextAlign.right, monoDigits: true,
        glowColor: rgba(4.0, 10.0, 26.0, 0.78 * alpha)
    )
}

// MARK: - Faithful 4-Phase Gundam SEED OS Boot Sequence (0.00 .. 2.85s)

private func fgDrawSeedBootBackdropFullBleed(
    canvas: DashCanvas,
    sp: DashScreenProfile,
    pal: FreedomPalette,
    bootSec: Double
) {
    let w = sp.width
    let h = sp.height
    let cx = w * 0.5
    let cy = h * 0.5

    let bgAlpha: Double
    if bootSec < 2.35 {
        bgAlpha = 1.0
    } else {
        bgAlpha = 1.0 - smoothstep(dClamp((bootSec - 2.35) / 0.34, 0.0, 1.0))
    }
    if bgAlpha <= 0.01 {
        return
    }

    canvas.fillRect(rect: DashRect(x: 0.0, y: 0.0, width: w, height: h), color: withAlpha(pal.zaftIndigo, bgAlpha))
    canvas.drawRadialGradient(
        cx: cx, cy: cy, radius: dMax(w, h) * 0.72,
        colors: [
            withAlpha(rgba(44.0, 74.0, 210.0), 0.52 * bgAlpha),
            withAlpha(pal.zaftIndigo, 0.0)
        ],
        locations: [0.0, 1.0]
    )

    let rayFade = bootSec < 0.55 ? 1.0 : dClamp(1.0 - (bootSec - 0.55) / 1.40, 0.22, 1.0)
    let rayCount = 24
    let rayR = dMax(w, h) * 0.85
    for i in 0..<rayCount {
        let ang = (toDouble(i) * (360.0 / toDouble(rayCount)) + bootSec * 6.0) * DASH_PI / 180.0
        let isBright = (i % 3 == 0)
        canvas.drawLine(
            x1: cx, y1: cy,
            x2: cx + dCos(ang) * rayR, y2: cy + dSin(ang) * rayR,
            color: withAlpha(isBright ? pal.armorWhite : pal.plasmaCyan, (isBright ? 0.16 : 0.08) * rayFade * bgAlpha),
            width: isBright ? 3.0 : 1.5, cap: DashLineCap.butt
        )
    }
}

private func fgDrawSeedOSBootOverlay(
    canvas: DashCanvas,
    workRect: DashRect,
    safeUpperRect: DashRect,
    sp: DashScreenProfile,
    m: DashScaleMetrics,
    pal: FreedomPalette,
    bootSec: Double
) {
    let hasTopRightKeepout = (sp.floatingAnchor == KeepoutAnchor.topRight && sp.floatingKeepout != nil)
    let hasTopLeftKeepout = (sp.floatingAnchor == KeepoutAnchor.topLeft && sp.floatingKeepout != nil)

    let osBounds: DashRect
    if hasTopRightKeepout {
        osBounds = DashRect(
            x: workRect.minX + mWx(m, 20.0),
            y: workRect.minY + mHy(m, 10.0),
            width: dMax(240.0, safeUpperRect.maxX - workRect.minX - mWx(m, 34.0)),
            height: dMax(180.0, workRect.height - mHy(m, 22.0))
        )
    } else if hasTopLeftKeepout {
        osBounds = DashRect(
            x: safeUpperRect.minX + mWx(m, 14.0),
            y: workRect.minY + mHy(m, 10.0),
            width: dMax(240.0, workRect.maxX - safeUpperRect.minX - mWx(m, 30.0)),
            height: dMax(180.0, workRect.height - mHy(m, 22.0))
        )
    } else {
        let bw = dMin(workRect.width - mWx(m, 48.0), workRect.height * 1.48)
        osBounds = DashRect(
            x: workRect.midX - bw * 0.5,
            y: workRect.minY + mHy(m, 14.0),
            width: bw,
            height: dMax(180.0, workRect.height - mHy(m, 28.0))
        )
    }

    // PHASE 1 (0.00 .. 0.55s): ZAFT Crest + "MOBILE SUIT NEO OPERATION SYSTEM"
    if bootSec < 0.55 {
        let inT = fgEaseOutQuart(dClamp(bootSec / 0.16, 0.0, 1.0))
        let outT = 1.0 - smoothstep(dClamp((bootSec - 0.42) / 0.13, 0.0, 1.0))
        let a = inT * outT
        let crestH = dClamp(osBounds.height * 0.52, mHy(m, 110.0), mHy(m, 220.0)) * (0.86 + 0.14 * inT)
        let crestW = crestH * (276.0 / 300.0)
        let crestCy = osBounds.minY + osBounds.height * 0.42

        canvas.drawRadialGlow(
            cx: osBounds.midX, cy: crestCy, radius: crestH * 0.72,
            innerColor: withAlpha(pal.plasmaCyan, 0.42 * a),
            outerColor: withAlpha(pal.zaftBlue, 0.0)
        )
        canvas.drawImage(
            name: "freedom_zaft_crest",
            cx: osBounds.midX, cy: crestCy,
            width: crestW, height: crestH,
            anchorX: 0.5, anchorY: 0.5,
            rotationDeg: 0.0, scaleX: 1.0, scaleY: 1.0,
            alpha: 0.96 * a, additive: false
        )

        canvas.save()
        canvas.setFontDesign(design: DashFontDesign.serifOS)
        let titleY = osBounds.minY + osBounds.height * 0.79
        let titleSz = dClamp(osBounds.width * 0.036, mSp(m, 12.0), mSp(m, 23.0))
        canvas.drawText(
            text: "MOBILE SUIT NEO OPERATION SYSTEM",
            x: osBounds.midX, y: titleY,
            size: titleSz, weight: DashFontWeight.heavy,
            color: withAlpha(pal.armorWhite, 0.98 * a),
            align: DashTextAlign.center,
            glowColor: withAlpha(pal.plasmaCyan, 0.72 * a),
            kern: 1.0
        )
        canvas.restore()
        return
    }

    // PHASE 2 (0.55 .. 1.85s) & PHASE 3 (1.85 .. 2.35s)
    if bootSec < 2.48 {
        let fadeOut = bootSec < 2.35 ? 1.0 : (1.0 - smoothstep(dClamp((bootSec - 2.35) / 0.13, 0.0, 1.0)))
        let frameOpen = fgEaseOutCubic(dClamp((bootSec - 0.55) / 0.18, 0.0, 1.0))
        let panelDrop = fgEaseOutQuart(dClamp((bootSec - 0.58) / 0.22, 0.0, 1.0))

        let frameW = osBounds.width * (0.25 + 0.75 * frameOpen)
        let frameRect = DashRect(x: osBounds.midX - frameW * 0.5, y: osBounds.minY, width: frameW, height: osBounds.height)
        let lw = mLine(m, 1.4)
        canvas.strokePath(path: fgChamferRectPath(rect: frameRect, cut: 2.0), color: withAlpha(pal.osYellow, 0.90 * fadeOut), lineWidth: lw)
        let innerF = frameRect.insetBy(dx: mPx(m, 4.0), dy: mPx(m, 4.0))
        canvas.strokePath(path: fgChamferRectPath(rect: innerF, cut: 1.0), color: withAlpha(pal.osYellow, 0.45 * fadeOut), lineWidth: lw * 0.7)

        let footerH = mHy(m, 26.0)
        let boxInsetX = mWx(m, 18.0)
        let boxTop = innerF.minY + mHy(m, 10.0)
        let boxFullH = dMax(110.0, innerF.height - footerH - mHy(m, 16.0))
        let boxRect = DashRect(
            x: innerF.minX + boxInsetX,
            y: boxTop,
            width: dMax(160.0, innerF.width - boxInsetX * 2.0),
            height: boxFullH * panelDrop
        )

        canvas.fillRect(rect: boxRect, color: withAlpha(pal.zaftBlue, 0.86 * fadeOut))
        canvas.strokePath(path: fgChamferRectPath(rect: boxRect, cut: 0.0), color: withAlpha(pal.osYellow, 0.82 * fadeOut), lineWidth: lw)

        if panelDrop > 0.35 {
            canvas.save()
            canvas.clipRect(rect: boxRect)
            let wmH = boxFullH * 0.78
            let wmW = wmH * (276.0 / 300.0)
            canvas.drawImage(
                name: "freedom_zaft_crest",
                cx: boxRect.midX + boxRect.width * 0.14,
                cy: boxTop + boxFullH * 0.52,
                width: wmW, height: wmH,
                anchorX: 0.5, anchorY: 0.5,
                rotationDeg: 0.0, scaleX: 1.0, scaleY: 1.0,
                alpha: 0.22 * panelDrop * fadeOut, additive: false
            )
            canvas.restore()
        }

        let ruleY = innerF.maxY - footerH
        canvas.drawLine(
            x1: innerF.minX + mWx(m, 12.0), y1: ruleY,
            x2: innerF.maxX - mWx(m, 12.0), y2: ruleY,
            color: withAlpha(pal.osCrimson, 0.90 * fadeOut), width: mLine(m, 1.8)
        )
        canvas.drawText(
            text: "Series   ZGMF-X10A   Freedom   OS-X10A",
            x: innerF.midX, y: ruleY + footerH * 0.52,
            size: mSp(m, 10.5), weight: DashFontWeight.bold,
            color: withAlpha(pal.osCrimson, 0.95 * fadeOut),
            align: DashTextAlign.center, kern: 1.2
        )

        if panelDrop > 0.70 {
            let hdrH = dClamp(boxFullH * 0.175, mHy(m, 26.0), mHy(m, 44.0))
            let rowsTop = boxTop + hdrH + mHy(m, 12.0)
            let rowsAvailH = dMax(72.0, boxFullH - hdrH - mHy(m, 34.0))
            let rowStep = rowsAvailH / 6.0
            let initSz = dClamp(rowStep * 0.86, mSp(m, 16.0), mSp(m, 34.0))
            let wordSz = dClamp(rowStep * 0.68, mSp(m, 13.0), mSp(m, 26.0))
            let initX = boxRect.minX + mWx(m, 24.0)

            let initials = ["G", "U", "N", "D", "A", "M"]
            let lowerWords = ["eneration", "nsubdued", "uclear", "rive", "ssault", "odule"]
            let upperWords = ["ENERATION", "NSUBDUED", "UCLEAR", "RIVE", "SSAULT", "ODULE"]

            canvas.save()
            canvas.setFontDesign(design: DashFontDesign.serifOS)

            for i in 0..<6 {
                let ry = rowsTop + toDouble(i) * rowStep + rowStep * 0.36
                let tStart = 0.72 + toDouble(i) * 0.145
                let sweep = dClamp((bootSec - tStart) / 0.20, 0.0, 1.0)
                let letterAdv = (i == 5) ? (initSz * 1.04) : ((i == 0 || i == 2) ? (initSz * 0.88) : (initSz * 0.82))
                let wordX = initX + letterAdv
                let wordMaxW = dMax(100.0, boxRect.maxX - wordX - mWx(m, 16.0))
                let splitX = wordX + wordMaxW * sweep

                canvas.drawText(
                    text: initials[i],
                    x: initX, y: ry,
                    size: initSz, weight: DashFontWeight.heavy,
                    color: withAlpha(pal.osCrimson, 0.98 * fadeOut),
                    align: DashTextAlign.left,
                    glowColor: withAlpha(pal.osCrimson, 0.68 * fadeOut)
                )

                if sweep < 0.995 {
                    canvas.save()
                    canvas.clipRect(rect: DashRect(x: splitX, y: ry - rowStep * 0.60, width: dMax(1.0, boxRect.maxX - splitX), height: rowStep * 1.25))
                    canvas.drawText(
                        text: lowerWords[i],
                        x: wordX, y: ry + mHy(m, 2.0),
                        size: wordSz, weight: DashFontWeight.bold,
                        color: rgba(8.0, 12.0, 28.0, 0.90 * fadeOut),
                        align: DashTextAlign.left, kern: 0.6
                    )
                    canvas.restore()
                }

                if sweep > 0.005 {
                    canvas.save()
                    canvas.clipRect(rect: DashRect(x: wordX - 4.0, y: ry - rowStep * 0.60, width: dMax(1.0, splitX - wordX + 4.0), height: rowStep * 1.25))
                    canvas.drawText(
                        text: upperWords[i],
                        x: wordX, y: ry + mHy(m, 2.0),
                        size: wordSz, weight: DashFontWeight.heavy,
                        color: withAlpha(pal.osCrimson, 0.98 * fadeOut),
                        align: DashTextAlign.left,
                        glowColor: withAlpha(pal.osCrimson, 0.60 * fadeOut),
                        kern: 1.0
                    )
                    canvas.restore()
                }

                if sweep > 0.02 && sweep < 0.98 {
                    canvas.drawLine(
                        x1: splitX, y1: ry - rowStep * 0.42,
                        x2: splitX, y2: ry + rowStep * 0.42,
                        color: withAlpha(pal.armorWhite, 0.90 * fadeOut), width: mLine(m, 2.2)
                    )
                }
            }

            let compSweep = dClamp((bootSec - 1.62) / 0.18, 0.0, 1.0)
            let compY = boxTop + boxFullH - mHy(m, 14.0)
            let compX = boxRect.maxX - mWx(m, 18.0)
            let compIsRed = compSweep >= 0.45
            canvas.drawText(
                text: compIsRed ? "COMPLEX" : "Complex",
                x: compX, y: compY,
                size: wordSz * 0.96, weight: DashFontWeight.heavy,
                color: compIsRed ? withAlpha(pal.osCrimson, 0.98 * fadeOut) : rgba(8.0, 12.0, 28.0, 0.88 * fadeOut),
                align: DashTextAlign.right,
                glowColor: compIsRed ? withAlpha(pal.osCrimson, 0.62 * fadeOut) : nil,
                kern: compIsRed ? 1.4 : 0.6
            )

            if bootSec >= 1.85 {
                let slamT = fgEaseOutQuart(dClamp((bootSec - 1.85) / 0.14, 0.0, 1.0))
                let hdrW = boxRect.width * slamT
                let hdrRect = DashRect(x: boxRect.midX - hdrW * 0.5, y: boxTop, width: hdrW, height: hdrH)
                canvas.fillRect(rect: hdrRect, color: withAlpha(pal.armorWhite, 0.97 * fadeOut))
                if slamT > 0.45 {
                    let hdrSz = dClamp(hdrH * 0.64, mSp(m, 15.0), mSp(m, 30.0))
                    canvas.drawText(
                        text: "G.U.N.D.A.M Complex",
                        x: boxRect.midX, y: hdrRect.midY,
                        size: hdrSz, weight: DashFontWeight.heavy,
                        color: withAlpha(pal.osCrimson, 0.98 * fadeOut),
                        align: DashTextAlign.center,
                        glowColor: withAlpha(pal.osCrimson, 0.55 * fadeOut),
                        kern: 1.5
                    )
                }
            }

            canvas.restore()
        }
    }

    // PHASE 4 (2.35 .. 2.85s): Panoramic Cockpit Optical Reticle Iris revealing the V3 3D-CG Wallpaper!
    if bootSec >= 2.35 {
        let p4 = dClamp((bootSec - 2.35) / 0.50, 0.0, 1.0)
        let irisR = dMax(workRect.width, workRect.height) * (0.14 + 0.56 * fgEaseOutQuart(p4))
        let irisA = (1.0 - smoothstep(dClamp((p4 - 0.52) / 0.48, 0.0, 1.0)))
        let icx = osBounds.midX
        let icy = osBounds.midY

        fgDrawSeedOpticalReticle(
            canvas: canvas, cx: icx, cy: icy, radius: irisR,
            rotPhase: p4 * 0.42, outerCol: pal.opticMint, innerCol: pal.osYellow,
            crossCol: pal.osCrimson, alpha: irisA * 0.96, lineW: mLine(m, 2.0), detailed: true
        )

        let flash = dClamp(1.0 - dAbs(p4 - 0.22) * 3.8, 0.0, 1.0)
        if flash > 0.02 {
            canvas.drawRadialGlow(
                cx: icx, cy: icy, radius: irisR * 0.65,
                innerColor: withAlpha(pal.osYellow, 0.48 * flash),
                outerColor: withAlpha(pal.opticMint, 0.0)
            )
        }
    }
}

// MARK: - Main Registered Theme Entry (`entry: drawFreedomGundamTheme`)

public func drawFreedomGundamTheme(
    canvas: DashCanvas,
    powerFX: PowerFXState,
    reactiveFX: ReactiveThemeState,
    s: TelemetrySnapshot
) {
    let ctx = beginReactiveThemeFrame(
        themeKey: "freedom",
        canvas: canvas,
        state: reactiveFX,
        powerFX: powerFX,
        s: s
    )
    let fx = reactiveFX.freedomFX
    stepFreedomFX(fx: fx, ctx: ctx)

    let sp = ctx.screen
    let m = ctx.metrics
    let pal = fgMakePalette()
    let domain = fgResolveModeDomain(
        label: ctx.effectiveGear.label,
        speedKmh: s.speedKmh,
        hasGear: ctx.signals.hasVehicleGear && ctx.fx.gearMix > 0.15
    )
    let psFactor = 1.0 - fx.standbyMix * 0.78
    let activeAccent = fgDesaturatePS(mixColor(domain.primary, pal.vfinGold, fx.overdriveMix * 0.60), psFactor)
    let stage = resolveResponsiveStage(ctx: ctx, policy: UpperLayoutPolicy.swapUpperLeftWidget)
    let work = stage.workRect
    let navMix = stage.navMixEase

    let hasTopLeftKeepout = (sp.floatingAnchor == KeepoutAnchor.topLeft && sp.floatingKeepout != nil)
    let hasBottomRightKeepout = (sp.floatingAnchor == KeepoutAnchor.bottomRight && sp.floatingKeepout != nil)

    // =========================================================================
    // LAYER 1 (FULL-BLEED, BEFORE clipOutKeepouts):
    // Rock-Solid 3D-CG Wallpaper + 5-Channel Wing Jet-Streams + Chest/Shoulder Exhaust + Shift-Only Eye Flare
    // =========================================================================
    fgDrawFreedomLiveWallpaper(canvas: canvas, sp: sp, m: m, ctx: ctx, fx: fx, pal: pal, domain: domain)

    if fx.bootActive {
        fgDrawSeedBootBackdropFullBleed(canvas: canvas, sp: sp, pal: pal, bootSec: fx.bootElapsedSec)
    }

    // =========================================================================
    // LAYER 2 (STRICTLY INSIDE clipOutKeepouts + Minimalist Wallpaper Typography):
    // =========================================================================
    canvas.save()
    canvas.clipOutKeepouts()
    canvas.setFontDesign(design: DashFontDesign.mecha)

    let hudBootAlpha = fx.bootActive ? smoothstep(dClamp((fx.bootElapsedSec - 2.35) / 0.36, 0.0, 1.0)) : 1.0

    if hudBootAlpha > 0.02 {
        // 1. Minimalist Top Whisper Corners (clear of any keepout & Nav)
        let headerH = mHy(m, 24.0)
        let hdrFull = DashRect(
            x: stage.upperFreeRect.minX + mWx(m, 14.0),
            y: work.minY + mHy(m, 2.0),
            width: dMax(100.0, stage.upperFreeRect.width - mWx(m, 24.0)),
            height: headerH
        )
        let hdrNavX0 = stage.navDockedLeft ? (stage.navSlot.rect.maxX + mWx(m, 10.0)) : (stage.upperFreeRect.minX + mWx(m, 14.0))
        let hdrNavX1 = stage.navDockedLeft ? (stage.upperFreeRect.maxX - mWx(m, 10.0)) : (stage.navSlot.rect.minX - mWx(m, 10.0))
        let hdrNav = DashRect(x: hdrNavX0, y: work.minY + mHy(m, 2.0), width: dMax(100.0, hdrNavX1 - hdrNavX0), height: headerH)
        let headerRect = lerpRect(hdrFull, hdrNav, navMix)

        fgDrawMinimalTopWhisper(
            canvas: canvas, headerRect: headerRect, ctx: ctx, pal: pal,
            hasNavLeft: (stage.navSlot.isVisible && stage.navDockedLeft) || hasTopLeftKeepout,
            isStandby: fx.standbyMix > 0.5, psFactor: psFactor, alpha: hudBootAlpha
        )

        // 2. Pluggable Seamless Navigation Viewport (dissolves smoothly into left sky when active!)
        if stage.navSlot.isVisible {
            let navPal = fgToDashPalette(pal, accent: activeAccent)
            drawNavViewportWidget(
                canvas: canvas,
                slot: stage.navSlot,
                slideOffsetX: stage.navSlideOffsetX,
                ctx: ctx,
                pal: navPal,
                frameStyle: NavFrameStyle.seamlessVignette
            )
        }

        // 3. Left Negative-Space Floating Speed & Mode Signature (ZERO boxes, glides cleanly under Nav if mounted!)
        let speedAnchorX: Double
        let speedCenterY: Double
        let speedMaxW: Double
        if hasTopLeftKeepout {
            speedAnchorX = work.minX + mWx(m, 24.0)
            speedCenterY = dMin(work.maxY - mHy(m, 92.0), stage.upperFreeRect.maxY + mHy(m, 54.0))
            speedMaxW = dClamp(work.width * 0.28, mWx(m, 150.0), mWx(m, 240.0))
        } else {
            let baseAnchorX = work.minX + mWx(m, 24.0)
            let cruiseY = work.minY + work.height * 0.44
            let navY = dMin(work.maxY - mHy(m, 84.0), dMax(stage.navSlot.rect.maxY + mHy(m, 48.0), work.minY + work.height * 0.67))
            speedAnchorX = baseAnchorX
            speedCenterY = dLerp(cruiseY, navY, navMix)
            speedMaxW = dClamp(work.width * 0.28, mWx(m, 154.0), mWx(m, 250.0))
        }

        fgDrawWallpaperSpeedSignature(
            canvas: canvas,
            anchorX: speedAnchorX,
            speedY: speedCenterY,
            maxWidth: speedMaxW,
            ctx: ctx,
            fx: fx,
            pal: pal,
            domain: domain,
            psFactor: psFactor,
            compactNav: navMix,
            alpha: dClamp(1.0 - fx.standbyMix * 1.40, 0.0, 1.0) * hudBootAlpha
        )

        // 4. Frameless Standby Movie-Title Whisper (when vehicleMainPowerOn == false)
        if fx.standbyMix > 0.06 {
            let stA = smoothstep(fx.standbyMix) * hudBootAlpha
            let stX = speedAnchorX
            let stY = work.minY + work.height * 0.44
            canvas.drawText(
                text: "ZGMF-X10A // STANDBY",
                x: stX, y: stY - mHy(m, 18.0),
                size: mSp(m, 10.5), weight: DashFontWeight.bold,
                color: withAlpha(pal.plasmaCyan, 0.86 * stA),
                align: DashTextAlign.left, kern: 1.6
            )
            canvas.drawText(
                text: "PHASE SHIFT STANDBY",
                x: stX, y: stY + mHy(m, 4.0),
                size: mSp(m, 20.0), weight: DashFontWeight.heavy,
                color: withAlpha(pal.armorWhite, 0.94 * stA),
                align: DashTextAlign.left,
                glowColor: withAlpha(pal.royalBlue, 0.45 * stA),
                kern: 0.8
            )
            canvas.drawText(
                text: "装甲待机 · 请开启车辆电源启动系统",
                x: stX, y: stY + mHy(m, 26.0),
                size: mSp(m, 10.5), weight: DashFontWeight.bold,
                color: withAlpha(pal.textSub, 0.80 * stA),
                align: DashTextAlign.left
            )
        }

        // 5. Mid-Ride Live Switch Brief Optical Sweep (non-blocking)
        if fx.psSweepElapsed >= 0.0 && fx.psSweepElapsed < 0.85 {
            let p = dClamp(fx.psSweepElapsed / 0.85, 0.0, 1.0)
            let sy = work.minY + work.height * p
            let beamH = mHy(m, 16.0)
            let a = (1.0 - p) * 0.78 * hudBootAlpha
            let r = DashRect(x: work.minX, y: sy - beamH, width: work.width, height: beamH * 2.0)
            canvas.fillLinearGradient(
                rect: r, x1: r.midX, y1: r.minY, x2: r.midX, y2: r.maxY,
                colors: [
                    withAlpha(pal.plasmaCyan, 0.0),
                    withAlpha(pal.plasmaCyan, 0.45 * a),
                    withAlpha(pal.armorWhite, 0.78 * a),
                    withAlpha(pal.wingMagenta, 0.0)
                ],
                locations: [0.0, 0.44, 0.52, 1.0]
            )
        }

        // 6. Frameless Single-Row Bottom Whisper Strip (Enlarged V4 Battery + Voltage + Range + TPMS + TRIP)
        let botH = mHy(m, 34.0)
        let botW: Double
        if hasBottomRightKeepout {
            if let fk = sp.floatingKeepout {
                botW = dMax(120.0, fk.minX - work.minX - mWx(m, 20.0))
            } else {
                botW = dMax(120.0, work.width - mWx(m, 20.0))
            }
        } else {
            botW = dMax(120.0, work.width - mWx(m, 20.0))
        }
        let botRect = DashRect(x: work.minX + mWx(m, 10.0), y: work.maxY - botH - mHy(m, 4.0), width: botW, height: botH)
        fgDrawMinimalBottomStrip(canvas: canvas, rect: botRect, ctx: ctx, pal: pal, psFactor: psFactor, alpha: hudBootAlpha)
    }

    // 7. Faithful 4-Phase Gundam SEED OS Boot Overlay (when active)
    if fx.bootActive {
        fgDrawSeedOSBootOverlay(
            canvas: canvas, workRect: work, safeUpperRect: stage.upperFreeRect,
            sp: sp, m: m, pal: pal, bootSec: fx.bootElapsedSec
        )
    }

    canvas.restore()
}

// MARK: - First-Person Cockpit "五彩大炮" (HiMAT Full Burst) Void Lock-On & Continuous Sustained Laser Helpers

/// Draws an angled first-person Freedom peripheral weapon barrel protruding from a cockpit screen edge.
private func fgDrawFirstPersonCannonBarrel(
    canvas: DashCanvas,
    baseX: Double,
    baseY: Double,
    muzzleX: Double,
    muzzleY: Double,
    halfWidth: Double,
    accentCol: DashColor,
    chargeGlow: Double,
    alpha: Double,
    lineW: Double
) {
    let dx = muzzleX - baseX
    let dy = muzzleY - baseY
    let dist = dMax(1.0, fgSqrt(dx * dx + dy * dy))
    let nx = -dy / dist
    let ny = dx / dist

    let p = DashPath()
    p.moveTo(baseX + nx * halfWidth * 1.45, baseY + ny * halfWidth * 1.45)
    p.lineTo(muzzleX + nx * halfWidth * 0.78, muzzleY + ny * halfWidth * 0.78)
    p.lineTo(muzzleX - nx * halfWidth * 0.78, muzzleY - ny * halfWidth * 0.78)
    p.lineTo(baseX - nx * halfWidth * 1.45, baseY - ny * halfWidth * 1.45)
    p.close()

    canvas.fillPath(path: p, color: rgba(16.0, 24.0, 44.0, 0.92 * alpha))
    canvas.strokePath(path: p, color: withAlpha(lightenColor(accentCol, 0.35), 0.76 * alpha), lineWidth: lineW)

    // Glowing plasma cooling channel along the barrel spine
    canvas.drawLine(
        x1: baseX + dx * 0.25, y1: baseY + dy * 0.25,
        x2: muzzleX - dx * 0.08, y2: muzzleY - dy * 0.08,
        color: withAlpha(accentCol, (0.45 + 0.55 * chargeGlow) * alpha),
        width: dMax(2.0, halfWidth * 0.36), cap: DashLineCap.round
    )

    // Intense charging/firing muzzle energy core
    if chargeGlow > 0.04 {
        canvas.drawRadialGlow(
            cx: muzzleX, cy: muzzleY, radius: halfWidth * (2.6 + 2.4 * chargeGlow),
            innerColor: withAlpha(accentCol, 0.72 * chargeGlow * alpha),
            outerColor: withAlpha(accentCol, 0.0)
        )
        canvas.drawRadialGlow(
            cx: muzzleX, cy: muzzleY, radius: halfWidth * (1.2 + 0.9 * chargeGlow),
            innerColor: withAlpha(rgba(255.0, 255.0, 255.0), 0.96 * chargeGlow * alpha),
            outerColor: withAlpha(accentCol, 0.0)
        )
    }
}

/// Authentic Gundam SEED Central Warm Amber-Gold Fire-Control Dial (from anime 6s-10s lock-on sequence).
private func fgDrawSeedAmberFCSDial(
    canvas: DashCanvas,
    cx: Double,
    cy: Double,
    dialR: Double,
    rotPhase: Double,
    alpha: Double,
    lineW: Double
) {
    if alpha <= 0.02 || dialR < 16.0 {
        return
    }
    let amber = rgba(246.0, 208.0, 76.0)
    let amberSoft = rgba(245.0, 196.0, 62.0)

    // Warm translucent amber-gold spherical radar center glow
    canvas.drawRadialGlow(
        cx: cx, cy: cy, radius: dialR * 0.95,
        innerColor: withAlpha(amberSoft, 0.16 * alpha),
        outerColor: withAlpha(amberSoft, 0.0)
    )

    // Crisp outer amber reference circle
    canvas.drawArc(
        cx: cx, cy: cy, radius: dialR,
        startDeg: 0.0, endDeg: 360.0,
        color: withAlpha(amber, 0.62 * alpha),
        lineWidth: lineW * 0.95, cap: DashLineCap.butt
    )

    // 4 inward-hooked C-caliper arcs around top/bottom/left/right (`[ ]` hooked inner segments)
    let calR = dialR * 0.91
    let hookIn = dialR * 0.075
    let rotOff = rotPhase * 12.0
    for q in 0..<4 {
        let centerDeg = -90.0 + toDouble(q) * 90.0 + rotOff
        let a0 = centerDeg - 25.0
        let a1 = centerDeg + 25.0
        canvas.drawArc(
            cx: cx, cy: cy, radius: calR,
            startDeg: a0, endDeg: a1,
            color: withAlpha(amber, 0.88 * alpha),
            lineWidth: lineW * 1.45, cap: DashLineCap.butt
        )
        let rad0 = a0 * DASH_PI / 180.0
        let rad1 = a1 * DASH_PI / 180.0
        canvas.drawLine(
            x1: cx + dCos(rad0) * calR, y1: cy + dSin(rad0) * calR,
            x2: cx + dCos(rad0) * (calR - hookIn), y2: cy + dSin(rad0) * (calR - hookIn),
            color: withAlpha(amber, 0.88 * alpha), width: lineW * 1.3, cap: DashLineCap.square
        )
        canvas.drawLine(
            x1: cx + dCos(rad1) * calR, y1: cy + dSin(rad1) * calR,
            x2: cx + dCos(rad1) * (calR - hookIn), y2: cy + dSin(rad1) * (calR - hookIn),
            color: withAlpha(amber, 0.88 * alpha), width: lineW * 1.3, cap: DashLineCap.square
        )
    }

    // Concentric inner amber C-caliper ring (left & right hooked C-arcs matching Kira's multi-lock visor HUD)
    let innerCalR = dialR * 0.56
    let innerHook = dialR * 0.055
    let innerRot = -rotPhase * 8.0
    for side in 0..<2 {
        let cDeg = (side == 0 ? 180.0 : 0.0) + innerRot
        let ia0 = cDeg - 44.0
        let ia1 = cDeg + 44.0
        canvas.drawArc(
            cx: cx, cy: cy, radius: innerCalR,
            startDeg: ia0, endDeg: ia1,
            color: withAlpha(amber, 0.74 * alpha),
            lineWidth: lineW * 1.25, cap: DashLineCap.butt
        )
        let ir0 = ia0 * DASH_PI / 180.0
        let ir1 = ia1 * DASH_PI / 180.0
        canvas.drawLine(
            x1: cx + dCos(ir0) * innerCalR, y1: cy + dSin(ir0) * innerCalR,
            x2: cx + dCos(ir0) * (innerCalR - innerHook), y2: cy + dSin(ir0) * (innerCalR - innerHook),
            color: withAlpha(amber, 0.74 * alpha), width: lineW * 1.1, cap: DashLineCap.square
        )
        canvas.drawLine(
            x1: cx + dCos(ir1) * innerCalR, y1: cy + dSin(ir1) * innerCalR,
            x2: cx + dCos(ir1) * (innerCalR - innerHook), y2: cy + dSin(ir1) * (innerCalR - innerHook),
            color: withAlpha(amber, 0.74 * alpha), width: lineW * 1.1, cap: DashLineCap.square
        )
    }

    // 12-o'clock hollow amber trapezoid index pointer sitting above the top arc
    let topY = cy - dialR - lineW * 3.0
    let trapH = dClamp(dialR * 0.095, 6.0, 12.0)
    let topW = trapH * 1.15
    let botW = trapH * 0.52
    let ptr = DashPath()
    ptr.moveTo(cx - topW, topY - trapH)
    ptr.lineTo(cx + topW, topY - trapH)
    ptr.lineTo(cx + botW, topY)
    ptr.lineTo(cx - botW, topY)
    ptr.close()
    canvas.strokePath(path: ptr, color: withAlpha(amber, 0.92 * alpha), lineWidth: lineW * 1.25)

    // 6-o'clock subtle lower amber index tick
    canvas.drawLine(
        x1: cx, y1: cy + innerCalR * 0.85,
        x2: cx, y2: cy + dialR * 0.98,
        color: withAlpha(amber, 0.65 * alpha),
        width: lineW * 1.2, cap: DashLineCap.square
    )
}

/// Iconic Gundam SEED ZAFT Neon-Crimson `[ (Y) ]` Bracketed Void Lock-On Reticle (zero target text clutter!).
private func fgDrawZaftCrimsonVoidLock(
    canvas: DashCanvas,
    cx: Double,
    cy: Double,
    radius: Double,
    alpha: Double,
    lineW: Double
) {
    if alpha <= 0.02 || radius < 5.0 {
        return
    }
    let crimson = rgba(255.0, 34.0, 68.0)
    let iceCyan = rgba(130.0, 238.0, 255.0)

    // Glowing white-cyan void lock core dot
    canvas.drawRadialGlow(
        cx: cx, cy: cy, radius: radius * 0.62,
        innerColor: withAlpha(iceCyan, 0.52 * alpha),
        outerColor: withAlpha(iceCyan, 0.0)
    )
    canvas.fillCircle(
        cx: cx, cy: cy, radius: dMax(2.2, radius * 0.20),
        color: withAlpha(rgba(255.0, 255.0, 255.0), 0.95 * alpha)
    )

    // Inner neon-crimson ring
    canvas.drawArc(
        cx: cx, cy: cy, radius: radius,
        startDeg: 0.0, endDeg: 360.0,
        color: withAlpha(crimson, 0.94 * alpha),
        lineWidth: lineW * 1.15, cap: DashLineCap.butt
    )

    // 3 radial Y-ticks pointing inward at -135 deg, -45 deg, and +90 deg
    let tickDegs: [Double] = [-135.0, -45.0, 90.0]
    for i in 0..<3 {
        let rad = tickDegs[i] * DASH_PI / 180.0
        let rOut = radius * 1.04
        let rIn = radius * 0.40
        canvas.drawLine(
            x1: cx + dCos(rad) * rOut, y1: cy + dSin(rad) * rOut,
            x2: cx + dCos(rad) * rIn, y2: cy + dSin(rad) * rIn,
            color: withAlpha(crimson, 0.95 * alpha),
            width: lineW * 1.15, cap: DashLineCap.square
        )
    }

    // Left & Right vertical angled crimson `[` and `]` caliper brackets
    let bDx = radius * 1.46
    let bDy = radius * 1.06
    let hook = radius * 0.36
    let bCol = withAlpha(crimson, 0.96 * alpha)
    let bW = lineW * 1.42

    let leftB = DashPath()
    leftB.moveTo(cx - bDx + hook, cy - bDy)
    leftB.lineTo(cx - bDx, cy - bDy + hook * 0.55)
    leftB.lineTo(cx - bDx, cy + bDy - hook * 0.55)
    leftB.lineTo(cx - bDx + hook, cy + bDy)
    canvas.strokePath(path: leftB, color: bCol, lineWidth: bW, cap: DashLineCap.square, join: DashLineJoin.miter)

    let rightB = DashPath()
    rightB.moveTo(cx + bDx - hook, cy - bDy)
    rightB.lineTo(cx + bDx, cy - bDy + hook * 0.55)
    rightB.lineTo(cx + bDx, cy + bDy - hook * 0.55)
    rightB.lineTo(cx + bDx - hook, cy + bDy)
    canvas.strokePath(path: rightB, color: bCol, lineWidth: bW, cap: DashLineCap.square, join: DashLineJoin.miter)
}

/// Draws a continuous sustained 1st-person perspective rainbow laser beam + energy pulses + optional golden railgun lightning!
private func fgDrawSustainedRainbowLaser(
    canvas: DashCanvas,
    m: DashScaleMetrics,
    muzzleX: Double,
    muzzleY: Double,
    aimX: Double,
    aimY: Double,
    outerCol: DashColor,
    midCol: DashColor,
    muzzleHalfW: Double,
    hasGoldenLightning: Bool,
    rawT: Double,
    fireIgnite: Double,
    seedBase: Int,
    alpha: Double
) {
    if alpha <= 0.02 {
        return
    }
    let dx = aimX - muzzleX
    let dy = aimY - muzzleY
    let dist = dMax(1.0, fgSqrt(dx * dx + dy * dy))
    let nx = -dy / dist
    let ny = dx / dist

    // Subtle high-frequency plasma output throb so continuous laser looks alive & torrential
    let throb = 1.0 + 0.09 * dSin(rawT * 34.0 + toDouble(seedBase) * 0.7)
    let wNear = muzzleHalfW * throb
    let wFar = wNear * 0.56
    let ux = dx / dist
    let uy = dy / dist
    let bloomBackX = muzzleX - ux * wNear * 1.45
    let bloomBackY = muzzleY - uy * wNear * 1.45
    let sheathBackX = muzzleX - ux * wNear * 0.48
    let sheathBackY = muzzleY - uy * wNear * 0.48

    // 0. Blazing Muzzle Discharge Bloom right at the thickened weapon barrel mouth
    canvas.drawRadialGlow(
        cx: muzzleX, cy: muzzleY, radius: wNear * 2.5,
        innerColor: withAlpha(outerCol, 0.72 * alpha),
        outerColor: withAlpha(outerCol, 0.0)
    )

    // 1. Outer Atmospheric Plasma Bloom Cone (tapered smoothly into barrel mouth with zero flat edge!)
    let bloom = DashPath()
    bloom.moveTo(bloomBackX + nx * wNear * 0.95, bloomBackY + ny * wNear * 0.95)
    bloom.lineTo(muzzleX + nx * wNear * 2.15, muzzleY + ny * wNear * 2.15)
    bloom.lineTo(aimX + nx * wFar * 2.15, aimY + ny * wFar * 2.15)
    bloom.lineTo(aimX - nx * wFar * 2.15, aimY - ny * wFar * 2.15)
    bloom.lineTo(muzzleX - nx * wNear * 2.15, muzzleY - ny * wNear * 2.15)
    bloom.lineTo(bloomBackX - nx * wNear * 0.95, bloomBackY - ny * wNear * 0.95)
    bloom.close()
    canvas.fillPath(path: bloom, color: withAlpha(outerCol, 0.34 * alpha))

    // 2. Vivid Saturated Weapon Plasma Sheath (tapered smoothly from barrel mouth)
    let sheath = DashPath()
    sheath.moveTo(sheathBackX + nx * wNear * 0.72, sheathBackY + ny * wNear * 0.72)
    sheath.lineTo(muzzleX + nx * wNear * 1.24, muzzleY + ny * wNear * 1.24)
    sheath.lineTo(aimX + nx * wFar * 1.24, aimY + ny * wFar * 1.24)
    sheath.lineTo(aimX - nx * wFar * 1.24, aimY - ny * wFar * 1.24)
    sheath.lineTo(muzzleX - nx * wNear * 1.24, muzzleY - ny * wNear * 1.24)
    sheath.lineTo(sheathBackX - nx * wNear * 0.72, sheathBackY - ny * wNear * 0.72)
    sheath.close()
    canvas.fillPath(path: sheath, color: withAlpha(outerCol, 0.82 * alpha))

    // 3. Mid-Halo Plasma Layer (e.g. Ice-Cyan core halo inside Crimson Balaena, or Mint-Lime inside Emerald Rifle)
    let midCone = DashPath()
    midCone.moveTo(muzzleX + nx * wNear * 0.76, muzzleY + ny * wNear * 0.76)
    midCone.lineTo(aimX + nx * wFar * 0.76, aimY + ny * wFar * 0.76)
    midCone.lineTo(aimX - nx * wFar * 0.76, aimY - ny * wFar * 0.76)
    midCone.lineTo(muzzleX - nx * wNear * 0.76, muzzleY - ny * wNear * 0.76)
    midCone.close()
    canvas.fillPath(path: midCone, color: withAlpha(midCol, 0.92 * alpha))

    // 4. Searing Pure-White Inner Laser Core
    let coreCone = DashPath()
    coreCone.moveTo(muzzleX + nx * wNear * 0.42, muzzleY + ny * wNear * 0.42)
    coreCone.lineTo(aimX + nx * wFar * 0.42, aimY + ny * wFar * 0.42)
    coreCone.lineTo(aimX - nx * wFar * 0.42, aimY - ny * wFar * 0.42)
    coreCone.lineTo(muzzleX - nx * wNear * 0.42, muzzleY - ny * wNear * 0.42)
    coreCone.close()
    canvas.fillPath(path: coreCone, color: withAlpha(rgba(255.0, 255.0, 255.0), 0.99 * alpha))

    // 5. Four High-Speed Traveling Energy Pulses racing continuously down the beam (muzzle -> locked void point!)
    for pIdx in 0..<4 {
        let u = dRem(rawT * 3.8 + toDouble(pIdx) * 0.25 + toDouble(seedBase % 7) * 0.13, 1.0)
        let uTail = dMax(0.0, u - 0.13)
        let px0 = dLerp(muzzleX, aimX, uTail)
        let py0 = dLerp(muzzleY, aimY, uTail)
        let px1 = dLerp(muzzleX, aimX, u)
        let py1 = dLerp(muzzleY, aimY, u)
        let pw = dLerp(wNear, wFar, u)
        let pAlpha = dClamp(u * (1.05 - u) * 3.6, 0.0, 1.0) * alpha
        canvas.drawLine(
            x1: px0, y1: py0, x2: px1, y2: py1,
            color: withAlpha(rgba(255.0, 255.0, 255.0), 0.94 * pAlpha),
            width: dMax(3.0, pw * 1.05), cap: DashLineCap.round
        )
        canvas.drawRadialGlow(
            cx: px1, cy: py1, radius: pw * 2.3,
            innerColor: withAlpha(lightenColor(midCol, 0.50), 0.68 * pAlpha),
            outerColor: withAlpha(outerCol, 0.0)
        )
    }

    // 6. Signature MMI-M15 Xiphias Railgun: 2 Intertwining Crackling Golden-Yellow Jagged Electric Lightning Bolts!
    if hasGoldenLightning {
        let zapTick = roundInt(rawT * 24.0)
        let goldBolt = rgba(255.0, 224.0, 56.0)
        let boltWhite = rgba(255.0, 250.0, 210.0)
        let segCount = 10
        for boltIdx in 0..<2 {
            let boltPath = DashPath()
            boltPath.moveTo(muzzleX, muzzleY)
            for seg in 1..<segCount {
                let f = toDouble(seg) / toDouble(segCount)
                let env = dSin(f * DASH_PI)
                let spread = dLerp(wNear * 2.35, wFar * 2.55, f) * env
                let randSign = (hashUnit(seg + zapTick * 17 + boltIdx * 97, seedBase + 401) - 0.5) * 2.0
                let spiralBias = dSin(f * DASH_PI * 4.0 + rawT * 18.0 + toDouble(boltIdx) * DASH_PI) * 0.45
                let off = (randSign * 0.85 + spiralBias) * spread
                let lx = dLerp(muzzleX, aimX, f) + nx * off
                let ly = dLerp(muzzleY, aimY, f) + ny * off
                boltPath.lineTo(lx, ly)
            }
            boltPath.lineTo(aimX, aimY)
            canvas.strokePath(
                path: boltPath,
                color: withAlpha(goldBolt, 0.92 * alpha),
                lineWidth: mLine(m, boltIdx == 0 ? 4.6 : 3.1),
                cap: DashLineCap.round, join: DashLineJoin.round
            )
            canvas.strokePath(
                path: boltPath,
                color: withAlpha(boltWhite, 0.95 * alpha),
                lineWidth: mLine(m, boltIdx == 0 ? 1.8 : 1.3),
                cap: DashLineCap.round, join: DashLineJoin.round
            )
        }
    }

    // 7. Continuous Sustained Focal Convergence Shimmer inside the Locked Void Reticle (NO destruction!)
    if fireIgnite >= 0.85 {
        let shimmer = 0.84 + 0.16 * dSin(rawT * 28.0 + toDouble(seedBase))
        let focalR = wFar * 3.8 * shimmer
        canvas.drawRadialGlow(
            cx: aimX, cy: aimY, radius: focalR,
            innerColor: withAlpha(rgba(255.0, 255.0, 255.0), 0.96 * alpha),
            outerColor: withAlpha(outerCol, 0.0)
        )
        // Crisp 4-ray continuous optical convergence cross-glint
        let glintLen = wFar * 2.7 * shimmer
        canvas.drawLine(
            x1: aimX - glintLen, y1: aimY, x2: aimX + glintLen, y2: aimY,
            color: withAlpha(rgba(255.0, 255.0, 255.0), 0.88 * alpha),
            width: mLine(m, 1.8), cap: DashLineCap.round
        )
        canvas.drawLine(
            x1: aimX, y1: aimY - glintLen * 0.72, x2: aimX, y2: aimY + glintLen * 0.72,
            color: withAlpha(lightenColor(midCol, 0.45), 0.84 * alpha),
            width: mLine(m, 1.5), cap: DashLineCap.round
        )
    }
}

// MARK: - Custom Full-Bleed Nitro Effect (`nitroEntry: drawFreedomNitroEffect`)
// 100% Anime-Faithful First-Person Cockpit POV ("五彩大炮" Right-to-Left Lock-On -> Final Green Circle Lock-Down -> Thickened Continuous 5-Color Barrage):
//   Stage 1 (pre-takeover): Edge charge rails & SEED crystal ignition ONLY (ZERO enemy target reticles outside Nitro!).
//   Phase 1 (0.00..2.24s inside Nitro): Concentric Warm Amber SEED FCS Dial powers up -> Right-to-Left neon-green rim-spider acquisition (`0.78 -> 0.66 -> 0.50 -> 0.34 -> 0.22`) -> climax Final Double Green Circle locking down onto far-left target with amber bow-tie confirmation snap!
//   Phase 2 (2.24s..end): All 5 thickened Rainbow Cannons erupt simultaneously & continuously sustain thick plasma lasers + crackling golden railgun lightning onto all 5 locked void coordinates!

public func drawFreedomNitroEffect(
    canvas: DashCanvas,
    ctx: NitroEffectContext
) {
    let fx = ctx.fx
    if !isNitroOverlayFXVisible(fx) {
        return
    }

    let sp = ctx.screen
    let m = ctx.metrics
    let w = sp.width
    let h = sp.height
    let cx = w * 0.5
    let cy = h * 0.5
    let pal = fgMakePalette()
    let scheme = ctx.scheme
    let tMix = dClamp(fx.takeoverMix, 0.0, 1.0)
    let sMix = dClamp(fx.shuttleMix, 0.0, 1.0)
    let stMix = dClamp(fx.strobeMix, 0.0, 1.0)
    let edgeSteady = dClamp(fx.edgeSteadyMix, 0.0, 1.0)
    let intensity = dClamp(fx.smoothedIntensity, 0.45, 1.0)

    let prismHue = dRem(fx.effectTime * 0.42, 1.0)
    let primaryBeam: DashColor
    let secondaryBeam: DashColor
    if scheme.isPrism {
        primaryBeam = nitroPrismColor(hueTurn: prismHue, sat: 0.92, bri: 1.0)
        secondaryBeam = nitroPrismColor(hueTurn: prismHue + 0.30, sat: 0.88, bri: 1.0)
    } else {
        primaryBeam = scheme.streakPriDark
        secondaryBeam = scheme.streakSecDark
    }

    // Non-looping continuous takeover timeline:
    // Live Nitro plays full 2.24s Right-to-Left lock-on + final green circle lock-down before opening fire;
    // static single-frame snapshots (`fx.didSnap == true`) jump directly to steady-state Full-Burst firing!
    let strobeHold = dClamp(ctx.s.nitro.strobeDelaySec, 0.0, 3.0)
    let rawT = fx.didSnap ? 3.20 : dMax(0.0, fx.effectTime - strobeHold)
    let fireStartT = 2.24
    let isFiring = (rawT >= fireStartT)
    let fireIgnite = isFiring ? fgEaseOutQuart(dClamp((rawT - fireStartT) / 0.16, 0.0, 1.0)) : 0.0
    let chargeGlow = isFiring ? 1.0 : smoothstep(dClamp(rawT / fireStartT, 0.0, 1.0))

    // 5 Void Lock-On Coordinates ordered STRICTLY FROM RIGHT TO LEFT (x: 0.78 -> 0.66 -> 0.50 -> 0.34 -> 0.22)!
    let lockXs: [Double] = [0.78, 0.66, 0.50, 0.34, 0.22]
    let lockYs: [Double] = [0.24, 0.41, 0.23, 0.41, 0.24]

    canvas.save()
    canvas.setFontDesign(design: DashFontDesign.mecha)

    // =========================================================================
    // STAGE 2–3: OPAQUE FIRST-PERSON PANORAMIC COCKPIT "五彩大炮" VOID-LOCK TAKEOVER
    // =========================================================================
    let voidAlpha = smoothstep(dClamp(tMix / 0.64, 0.0, 1.0))
    if voidAlpha > 0.008 {
        // Subtle crisp cockpit recoil micro-vibration during sustained beam firing
        let shakeMag = isFiring ? 0.65 * voidAlpha : 0.0
        let shakeX = dSin(rawT * 54.0) * mWx(m, 1.6) * shakeMag
        let shakeY = dCos(rawT * 63.0) * mHy(m, 1.3) * shakeMag
        let panCy = h * 0.39 + shakeY

        // 1. Deep Cosmic Era Space Void
        canvas.fillRect(rect: DashRect(x: 0.0, y: 0.0, width: w, height: h), color: withAlpha(rgba(4.0, 7.0, 18.0), voidAlpha))
        canvas.drawRadialGradient(
            cx: cx + shakeX, cy: panCy, radius: dMax(w, h) * 0.75,
            colors: [
                withAlpha(rgba(20.0, 38.0, 96.0), (0.44 + 0.18 * chargeGlow) * voidAlpha),
                withAlpha(rgba(4.0, 7.0, 18.0), 0.0)
            ],
            locations: [0.0, 1.0]
        )

        // 2. 48 First-Person Radial Warp Starlight Streaks rushing past the cockpit canopy
        let maxR = dMax(w, h) * 0.76
        for i in 0..<48 {
            let ang = hashUnit(i, 5401) * DASH_PI * 2.0
            let phase = dRem(fx.shuttlePhase + hashUnit(i, 5402), 1.0)
            let r0 = maxR * (0.08 + phase * phase * 0.76)
            let len = maxR * (0.05 + phase * 0.22 * intensity)
            let r1 = r0 + len
            let sAlpha = dClamp(phase * (1.15 - phase) * 2.2, 0.0, 1.0) * voidAlpha * sMix
            let col = i % 3 == 0 ? pal.armorWhite : (i % 2 == 0 ? pal.plasmaCyan : primaryBeam)
            canvas.drawLine(
                x1: cx + shakeX + dCos(ang) * r0, y1: panCy + dSin(ang) * r0,
                x2: cx + shakeX + dCos(ang) * r1, y2: panCy + dSin(ang) * r1,
                color: withAlpha(col, 0.66 * sAlpha),
                width: mLine(m, 1.0 + phase * 1.8), cap: DashLineCap.round
            )
        }

        // 3. Central Warm Amber-Gold SEED Fire-Control Dial + Initial FCS Power-Up Pulse Ring (`0.00 .. 0.36s`)
        let dialR = dMin(w, h) * 0.265
        let dialAlpha = (isFiring ? 0.42 : 0.84) * voidAlpha
        fgDrawSeedAmberFCSDial(
            canvas: canvas,
            cx: cx + shakeX, cy: panCy,
            dialR: dialR,
            rotPhase: dRem(rawT * 0.14, 1.0),
            alpha: dialAlpha,
            lineW: mLine(m, 1.35)
        )
        if rawT < 0.42 {
            let pOpen = fgEaseOutCubic(dClamp(rawT / 0.38, 0.0, 1.0))
            let ringA = (1.0 - smoothstep(dClamp((rawT - 0.16) / 0.26, 0.0, 1.0))) * 0.72 * voidAlpha
            canvas.drawArc(
                cx: cx + shakeX, cy: panCy, radius: dialR * (0.14 + 0.84 * pOpen),
                startDeg: 0.0, endDeg: 360.0,
                color: withAlpha(rgba(255.0, 188.0, 74.0), ringA),
                lineWidth: mLine(m, 5.5 * (1.0 - 0.5 * pOpen)), cap: DashLineCap.butt
            )
        }

        // Compute live locked void coordinates (gentle ±2.4pt organic tracking breath while lasers remain 100% locked onto them!)
        let t0X = lockXs[0] * w + shakeX + (isFiring ? dSin(rawT * 2.6 + 0.4) * mWx(m, 2.4) : 0.0)
        let t0Y = lockYs[0] * h + shakeY + (isFiring ? dCos(rawT * 2.2 + 0.4) * mHy(m, 2.0) : 0.0)
        let t1X = lockXs[1] * w + shakeX + (isFiring ? dSin(rawT * 2.6 + 1.9) * mWx(m, 2.4) : 0.0)
        let t1Y = lockYs[1] * h + shakeY + (isFiring ? dCos(rawT * 2.2 + 1.9) * mHy(m, 2.0) : 0.0)
        let t2X = lockXs[2] * w + shakeX + (isFiring ? dSin(rawT * 2.4 + 3.2) * mWx(m, 2.4) : 0.0)
        let t2Y = lockYs[2] * h + shakeY + (isFiring ? dCos(rawT * 2.0 + 3.2) * mHy(m, 2.0) : 0.0)
        let t3X = lockXs[3] * w + shakeX + (isFiring ? dSin(rawT * 2.4 + 4.7) * mWx(m, 2.4) : 0.0)
        let t3Y = lockYs[3] * h + shakeY + (isFiring ? dCos(rawT * 2.0 + 4.7) * mHy(m, 2.0) : 0.0)
        let t4X = lockXs[4] * w + shakeX + (isFiring ? dSin(rawT * 2.8 + 5.6) * mWx(m, 2.2) : 0.0)
        let t4Y = lockYs[4] * h + shakeY + (isFiring ? dCos(rawT * 2.3 + 5.6) * mHy(m, 1.8) : 0.0)
        let liveXs: [Double] = [t0X, t1X, t2X, t3X, t4X]
        let liveYs: [Double] = [t0Y, t1Y, t2Y, t3Y, t4Y]

        // 4. Right-to-Left Sequential Acquisition (`0.32s .. 1.52s`) + Climax Final Double Green Circle Lock-Down (`1.50s .. 2.22s`)!
        let lockR = mPx(m, 17.5)
        let neonGreen = rgba(68.0, 255.0, 114.0)
        let iceBlueDot = rgba(130.0, 224.0, 255.0)
        let raySpan = dMax(w, h) * 0.56

        // 4a. Subtle glowing white-ice-blue void radar star dots before each point snaps locked (matching anime f_21/f_28)
        if voidAlpha > 0.35 && rawT >= 0.16 && !isFiring {
            let dotFade = smoothstep(dClamp((rawT - 0.16) / 0.16, 0.0, 1.0)) * voidAlpha
            for i in 0..<5 {
                let lockSnapT = (i < 4) ? (0.32 + toDouble(i) * 0.30 + 0.20) : 1.98
                if rawT < lockSnapT + 0.06 {
                    let dxPos = liveXs[i]
                    let dyPos = liveYs[i]
                    canvas.drawRadialGlow(
                        cx: dxPos, cy: dyPos, radius: mPx(m, 8.0),
                        innerColor: withAlpha(iceBlueDot, 0.65 * dotFade),
                        outerColor: withAlpha(iceBlueDot, 0.0)
                    )
                    canvas.fillCircle(
                        cx: dxPos, cy: dyPos, radius: mPx(m, 2.5),
                        color: withAlpha(rgba(255.0, 255.0, 255.0), 0.96 * dotFade)
                    )
                }
            }
        }

        // 4b. Targets 0..3 (Right -> Mid-Right -> Center -> Mid-Left): contracting neon-green ring + 3 rim-anchored spider rays -> crimson `[ (Y) ]` lock!
        for i in 0..<4 {
            let t0 = 0.32 + toDouble(i) * 0.30
            let tx = liveXs[i]
            let ty = liveYs[i]

            if rawT >= t0 && rawT < t0 + 0.36 {
                let acqP = dClamp((rawT - t0) / 0.24, 0.0, 1.0)
                let fadeG = (rawT < t0 + 0.22)
                    ? dClamp(acqP * 2.4, 0.0, 1.0)
                    : dClamp(1.0 - (rawT - (t0 + 0.22)) / 0.14, 0.0, 1.0)
                let scanR = lockR * (2.9 - 1.88 * fgEaseOutQuart(acqP))
                let gAlpha = 0.90 * fadeG * voidAlpha

                canvas.drawArc(
                    cx: tx, cy: ty, radius: scanR,
                    startDeg: 0.0, endDeg: 360.0,
                    color: withAlpha(neonGreen, gAlpha),
                    lineWidth: mLine(m, 1.65), cap: DashLineCap.butt
                )
                // 3 rim-anchored green spider-web triangulation lines starting from the outer edge of the green circle!
                let baseAng = (toDouble(i) * 41.0 + 24.0 + (1.0 - acqP) * 32.0) * DASH_PI / 180.0
                for rIdx in 0..<3 {
                    let rAng = baseAng + toDouble(rIdx) * (DASH_PI * 2.0 / 3.0)
                    let cosA = dCos(rAng)
                    let sinA = dSin(rAng)
                    canvas.drawLine(
                        x1: tx + cosA * scanR, y1: ty + sinA * scanR,
                        x2: tx + cosA * (scanR + raySpan), y2: ty + sinA * (scanR + raySpan),
                        color: withAlpha(neonGreen, 0.56 * gAlpha),
                        width: mLine(m, 1.25), cap: DashLineCap.butt
                    )
                }
            }

            // ZAFT Neon-Crimson `[ (Y) ]` Void Lock Bracket snaps shut and stays locked!
            let snapStart = t0 + 0.20
            if rawT >= snapStart {
                let snapP = fgEaseOutQuart(dClamp((rawT - snapStart) / 0.16, 0.0, 1.0))
                let curR = lockR * (1.45 - 0.45 * snapP)
                fgDrawZaftCrimsonVoidLock(
                    canvas: canvas, cx: tx, cy: ty,
                    radius: curR, alpha: 0.96 * snapP * voidAlpha,
                    lineW: mLine(m, 1.55)
                )
            }
        }

        // 4c. Target 4 (Far-Left Final Target `(0.22, 0.24)`): Climax Double Neon-Green Lock-Down Circle (`1.50s .. 2.22s`) + `f_34` Amber Bow-Tie Confirm!
        if rawT >= 1.50 && rawT < 2.24 {
            let finalP = dClamp((rawT - 1.50) / 0.52, 0.0, 1.0)
            let easedP = fgEaseOutCubic(finalP)
            let fadeInF = dClamp((rawT - 1.50) / 0.10, 0.0, 1.0)
            let fadeOutF = (rawT < 2.06) ? 1.0 : dClamp(1.0 - (rawT - 2.06) / 0.18, 0.0, 1.0)
            let fgAlpha = fadeInF * fadeOutF * voidAlpha

            // Primary high-visibility Neon-Green Lock-Down Circle sweeping down from ~102pt -> ~18pt!
            let innerGreenR = lockR * (5.8 - 4.76 * easedP)
            let outerGreenR = innerGreenR * 1.52

            // Soft green optical ring halo behind the contracting circle
            canvas.drawRadialGlow(
                cx: t4X, cy: t4Y, radius: innerGreenR * 1.28,
                innerColor: withAlpha(neonGreen, 0.22 * fgAlpha),
                outerColor: withAlpha(neonGreen, 0.0)
            )
            // Secondary outer harmonic green circle
            canvas.drawArc(
                cx: t4X, cy: t4Y, radius: outerGreenR,
                startDeg: 0.0, endDeg: 360.0,
                color: withAlpha(neonGreen, 0.46 * fgAlpha),
                lineWidth: mLine(m, 1.45), cap: DashLineCap.butt
            )
            // Primary crisp contracting neon-green lock-down circle
            canvas.drawArc(
                cx: t4X, cy: t4Y, radius: innerGreenR,
                startDeg: 0.0, endDeg: 360.0,
                color: withAlpha(neonGreen, 0.96 * fgAlpha),
                lineWidth: mLine(m, 2.35), cap: DashLineCap.butt
            )
            // 3 bright rim-anchored neon-green spider-web rangefinder lines rotating & cinching down with the green circle
            let fBaseAng = (-26.0 + (1.0 - easedP) * 48.0) * DASH_PI / 180.0
            for rIdx in 0..<3 {
                let rAng = fBaseAng + toDouble(rIdx) * (DASH_PI * 2.0 / 3.0)
                let cosA = dCos(rAng)
                let sinA = dSin(rAng)
                canvas.drawLine(
                    x1: t4X + cosA * innerGreenR, y1: t4Y + sinA * innerGreenR,
                    x2: t4X + cosA * (innerGreenR + raySpan * 1.15), y2: t4Y + sinA * (innerGreenR + raySpan * 1.15),
                    color: withAlpha(neonGreen, 0.78 * fgAlpha),
                    width: mLine(m, 1.65), cap: DashLineCap.butt
                )
            }

            // Anime `f_34.jpg` Final Lock-Down Amber-Gold Square + Inward Bow-Tie Confirmation Snap (`1.96s .. 2.22s`)!
            if rawT >= 1.96 && rawT < 2.24 {
                let cP = dClamp((rawT - 1.96) / 0.26, 0.0, 1.0)
                let cAlpha = dClamp(cP * 4.5, 0.0, 1.0) * (1.0 - smoothstep(dClamp((cP - 0.45) / 0.55, 0.0, 1.0))) * voidAlpha
                let amberSnap = rgba(255.0, 198.0, 56.0)
                let boxHalf = lockR * (1.08 - 0.14 * cP)

                // Center square frame around the final locked target
                let cRect = DashRect(x: t4X - boxHalf, y: t4Y - boxHalf, width: boxHalf * 2.0, height: boxHalf * 2.0)
                canvas.strokePath(path: fgChamferRectPath(rect: cRect, cut: 0.0), color: withAlpha(amberSnap, 0.95 * cAlpha), lineWidth: mLine(m, 1.65))

                // Left & Right inward-pointing amber bow-tie confirmation wedges (`▶ [•] ◀`)
                let wTipOffset = boxHalf * 1.08
                let wOuter = boxHalf * 2.45
                let wHalfH = boxHalf * 0.62
                let leftWedge = DashPath()
                leftWedge.moveTo(t4X - wTipOffset, t4Y)
                leftWedge.lineTo(t4X - wOuter, t4Y - wHalfH)
                leftWedge.lineTo(t4X - wOuter, t4Y + wHalfH)
                leftWedge.close()
                canvas.fillPath(path: leftWedge, color: withAlpha(amberSnap, 0.90 * cAlpha))

                let rightWedge = DashPath()
                rightWedge.moveTo(t4X + wTipOffset, t4Y)
                rightWedge.lineTo(t4X + wOuter, t4Y - wHalfH)
                rightWedge.lineTo(t4X + wOuter, t4Y + wHalfH)
                rightWedge.close()
                canvas.fillPath(path: rightWedge, color: withAlpha(amberSnap, 0.90 * cAlpha))

                // Crisp green lock-confirm ring pulse
                canvas.drawArc(
                    cx: t4X, cy: t4Y, radius: lockR * (1.12 + 1.35 * fgEaseOutQuart(cP)),
                    startDeg: 0.0, endDeg: 360.0,
                    color: withAlpha(neonGreen, 0.85 * cAlpha),
                    lineWidth: mLine(m, 2.0), cap: DashLineCap.butt
                )
            }
        }

        // 5th ZAFT Crimson `[ (Y) ]` Void Lock Bracket snaps shut on the final far-left target at 1.98s and holds continuously!
        if rawT >= 1.98 {
            let snapP = fgEaseOutQuart(dClamp((rawT - 1.98) / 0.16, 0.0, 1.0))
            let curR = lockR * (1.42 - 0.42 * snapP)
            fgDrawZaftCrimsonVoidLock(
                canvas: canvas, cx: t4X, cy: t4Y,
                radius: curR, alpha: 0.98 * snapP * voidAlpha,
                lineW: mLine(m, 1.60)
            )
        }

        // 5. Five Peripheral Freedom Weapon Muzzles & Thickened Continuous Sustained 5-Color Rainbow Lasers!
        let m1X = w * 0.06 + shakeX
        let m1Y = h * 0.11 + shakeY
        let m2X = w * 0.94 + shakeX
        let m2Y = h * 0.11 + shakeY
        let m3X = w * 0.05 + shakeX
        let m3Y = h * 0.78 + shakeY
        let m4X = w * 0.95 + shakeX
        let m4Y = h * 0.78 + shakeY
        let m5X = w * 0.81 + shakeX
        let m5Y = h * 0.90 + shakeY

        if isFiring {
            let beamA = dClamp(fireIgnite * 1.25, 0.0, 1.0) * voidAlpha
            let hwHeavy = mPx(m, 21.5)
            let hwRail = mPx(m, 14.8)
            let hwRifle = mPx(m, 13.6)

            // Cannon 1 (Top-Left M100 Balaena): Crimson-Magenta sheath + Ice-Cyan halo + Pure-White core -> Lock 4 (Far-Left Upper)
            fgDrawSustainedRainbowLaser(
                canvas: canvas, m: m,
                muzzleX: m1X, muzzleY: m1Y,
                aimX: dLerp(m1X, t4X, fireIgnite), aimY: dLerp(m1Y, t4Y, fireIgnite),
                outerCol: rgba(255.0, 28.0, 74.0), midCol: rgba(78.0, 236.0, 255.0),
                muzzleHalfW: hwHeavy, hasGoldenLightning: false,
                rawT: rawT, fireIgnite: fireIgnite, seedBase: 6101, alpha: beamA
            )

            // Cannon 2 (Top-Right M100 Balaena): Crimson-Magenta sheath + Ice-Cyan halo + Pure-White core -> Lock 0 (Far-Right Upper)
            fgDrawSustainedRainbowLaser(
                canvas: canvas, m: m,
                muzzleX: m2X, muzzleY: m2Y,
                aimX: dLerp(m2X, t0X, fireIgnite), aimY: dLerp(m2Y, t0Y, fireIgnite),
                outerCol: rgba(255.0, 34.0, 96.0), midCol: rgba(78.0, 236.0, 255.0),
                muzzleHalfW: hwHeavy, hasGoldenLightning: false,
                rawT: rawT, fireIgnite: fireIgnite, seedBase: 6202, alpha: beamA
            )

            // Cannon 3 (Lower-Left MMI-M15 Xiphias Railgun): Pale-Gold/Silver core + Thick Crackling Golden Lightning -> Lock 3 (Mid-Left Lower)
            fgDrawSustainedRainbowLaser(
                canvas: canvas, m: m,
                muzzleX: m3X, muzzleY: m3Y,
                aimX: dLerp(m3X, t3X, fireIgnite), aimY: dLerp(m3Y, t3Y, fireIgnite),
                outerCol: rgba(255.0, 206.0, 64.0), midCol: rgba(255.0, 240.0, 175.0),
                muzzleHalfW: hwRail, hasGoldenLightning: true,
                rawT: rawT, fireIgnite: fireIgnite, seedBase: 6303, alpha: beamA
            )

            // Cannon 4 (Lower-Right MMI-M15 Xiphias Railgun): Pale-Gold/Silver core + Thick Crackling Golden Lightning -> Lock 1 (Mid-Right Lower)
            fgDrawSustainedRainbowLaser(
                canvas: canvas, m: m,
                muzzleX: m4X, muzzleY: m4Y,
                aimX: dLerp(m4X, t1X, fireIgnite), aimY: dLerp(m4Y, t1Y, fireIgnite),
                outerCol: rgba(255.0, 206.0, 64.0), midCol: rgba(255.0, 240.0, 175.0),
                muzzleHalfW: hwRail, hasGoldenLightning: true,
                rawT: rawT, fireIgnite: fireIgnite, seedBase: 6404, alpha: beamA
            )

            // Cannon 5 (Right-Flank MA-M20 Lupus Beam Rifle): Thick Neon Emerald-Lime Green -> Lock 2 (Center Upper)
            fgDrawSustainedRainbowLaser(
                canvas: canvas, m: m,
                muzzleX: m5X, muzzleY: m5Y,
                aimX: dLerp(m5X, t2X, fireIgnite), aimY: dLerp(m5Y, t2Y, fireIgnite),
                outerCol: rgba(42.0, 255.0, 96.0), midCol: rgba(156.0, 255.0, 178.0),
                muzzleHalfW: hwRifle, hasGoldenLightning: false,
                rawT: rawT, fireIgnite: fireIgnite, seedBase: 6505, alpha: beamA
            )

            // Re-stroke crimson `[ (Y) ]` void lock brackets cleanly above the laser convergence shimmer so lock stays crisp!
            for i in 0..<5 {
                fgDrawZaftCrimsonVoidLock(
                    canvas: canvas, cx: liveXs[i], cy: liveYs[i],
                    radius: lockR, alpha: 0.90 * voidAlpha,
                    lineW: mLine(m, 1.55)
                )
            }
        }

        // 6. Five Thickened First-Person Peripheral Freedom Weapon Barrels protruding from screen edges!
        let bW = mPx(m, 15.5)
        let bLw = mLine(m, 1.45)
        fgDrawFirstPersonCannonBarrel(canvas: canvas, baseX: -mWx(m, 18.0), baseY: -mHy(m, 12.0), muzzleX: m1X, muzzleY: m1Y, halfWidth: bW, accentCol: rgba(255.0, 38.0, 94.0), chargeGlow: chargeGlow, alpha: voidAlpha, lineW: bLw)
        fgDrawFirstPersonCannonBarrel(canvas: canvas, baseX: w + mWx(m, 18.0), baseY: -mHy(m, 12.0), muzzleX: m2X, muzzleY: m2Y, halfWidth: bW, accentCol: pal.plasmaCyan, chargeGlow: chargeGlow, alpha: voidAlpha, lineW: bLw)
        fgDrawFirstPersonCannonBarrel(canvas: canvas, baseX: -mWx(m, 18.0), baseY: h * 0.92, muzzleX: m3X, muzzleY: m3Y, halfWidth: bW * 0.85, accentCol: pal.vfinGold, chargeGlow: chargeGlow, alpha: voidAlpha, lineW: bLw)
        fgDrawFirstPersonCannonBarrel(canvas: canvas, baseX: w + mWx(m, 18.0), baseY: h * 0.92, muzzleX: m4X, muzzleY: m4Y, halfWidth: bW * 0.85, accentCol: pal.vfinGold, chargeGlow: chargeGlow, alpha: voidAlpha, lineW: bLw)
        fgDrawFirstPersonCannonBarrel(canvas: canvas, baseX: w * 0.91, baseY: h + mHy(m, 16.0), muzzleX: m5X, muzzleY: m5Y, halfWidth: bW * 0.74, accentCol: rgba(42.0, 255.0, 96.0), chargeGlow: chargeGlow, alpha: voidAlpha, lineW: bLw)

        // 7. Panoramic First-Person Top Fire-Control Whisper Status
        let statusText = isFiring
            ? "HiMAT FULL BURST // SUSTAINED BARRAGE"
            : "MULTI LOCK-ON // VOID COORDINATES"
        canvas.drawText(
            text: statusText,
            x: cx, y: mHy(m, 18.0),
            size: mSp(m, 11.4), weight: DashFontWeight.heavy,
            color: withAlpha(isFiring ? pal.vfinGold : rgba(64.0, 255.0, 108.0), 0.96 * voidAlpha),
            align: DashTextAlign.center,
            glowColor: withAlpha(isFiring ? pal.wingMagenta : rgba(64.0, 255.0, 108.0), 0.55 * voidAlpha),
            kern: 1.6
        )

        // 8. Clean Lower-Center Cockpit Speed & Power Console (leaves upper panoramic viewport wide open for lasers!)
        let speedY = h * 0.69
        canvas.drawRadialGradient(
            cx: cx, cy: speedY + mHy(m, 10.0), radius: dMin(w * 0.36, h * 0.32),
            colors: [
                rgba(4.0, 8.0, 22.0, 0.82 * voidAlpha),
                rgba(4.0, 8.0, 22.0, 0.0)
            ],
            locations: [0.0, 1.0]
        )

        let speedInt = iClamp(roundInt(dMax(0.0, ctx.s.speedKmh)), 0, 999)
        let speedStr = "\(speedInt)"
        let speedSz = dClamp(dMin(h * 0.28, w * 0.18), mSp(m, 60.0), mSp(m, 132.0))
        canvas.drawGradientText(
            text: speedStr,
            x: cx, y: speedY,
            size: speedSz,
            colors: [pal.armorWhite, lightenColor(isFiring ? pal.plasmaCyan : pal.opticMint, 0.42), pal.armorWhite],
            glowColor: withAlpha(isFiring ? pal.wingMagenta : pal.plasmaCyan, 0.82 * voidAlpha),
            skew: -0.08, align: DashTextAlign.center, kern: -1.0, horizontal: false
        )

        let subY = speedY + speedSz * 0.44 + mHy(m, 10.0)
        canvas.drawText(
            text: "KM/H  ·  FULL BURST",
            x: cx, y: subY,
            size: mSp(m, 13.4), weight: DashFontWeight.heavy,
            color: withAlpha(pal.plasmaCyan, 0.95 * voidAlpha),
            align: DashTextAlign.center, kern: 1.5
        )

        if let watts = ctx.s.vehiclePowerWatts {
            let pwrY = subY + mHy(m, 20.0)
            canvas.drawText(
                text: "\(fmt1(watts / 1000.0)) kW  (\(roundInt(watts)) W)",
                x: cx, y: pwrY,
                size: mSp(m, 14.8), weight: DashFontWeight.heavy,
                color: withAlpha(pal.vfinGold, 0.96 * voidAlpha),
                align: DashTextAlign.center, monoDigits: true,
                glowColor: withAlpha(pal.vfinGold, 0.35 * voidAlpha)
            )
        }

        if hasNitroTankWidget(s: ctx.s) {
            let gW = dClamp(w * 0.34, mWx(m, 164.0), mWx(m, 300.0))
            let gRect = DashRect(x: cx - gW * 0.5, y: h - mHy(m, 24.0), width: gW, height: mHy(m, 13.0))
            let nPal = fgToDashPalette(pal, accent: isFiring ? pal.wingMagenta : primaryBeam)
            drawNitroGaugeWidget(canvas: canvas, rect: gRect, m: m, pal: nPal, s: ctx.s, showLabel: true)
        }
    }

    // =========================================================================
    // STAGE 1 & PRE-TAKEOVER: Edge Charge Rails + SEED Crystal Flash ONLY (ZERO outside-Nitro target reticles!)
    // =========================================================================
    let strobeOn = fx.strobePhase < 0.48
    let pulseMix = dClamp((strobeOn ? stMix : 0.0) + edgeSteady * 0.92, 0.0, 1.0)
    if pulseMix > 0.02 {
        let bloomW = mWx(m, 64.0)
        let coreW = mWx(m, 7.0)
        canvas.fillLinearGradient(
            rect: DashRect(x: 0.0, y: 0.0, width: bloomW, height: h),
            x1: 0.0, y1: cy, x2: bloomW, y2: cy,
            colors: [withAlpha(pal.wingMagenta, 0.68 * pulseMix), withAlpha(primaryBeam, 0.22 * pulseMix), withAlpha(primaryBeam, 0.0)],
            locations: [0.0, 0.36, 1.0]
        )
        canvas.fillRect(rect: DashRect(x: 0.0, y: 0.0, width: coreW, height: h), color: withAlpha(lightenColor(pal.wingMagenta, 0.50), 0.92 * pulseMix))

        canvas.fillLinearGradient(
            rect: DashRect(x: w - bloomW, y: 0.0, width: bloomW, height: h),
            x1: w, y1: cy, x2: w - bloomW, y2: cy,
            colors: [withAlpha(pal.plasmaCyan, 0.68 * pulseMix), withAlpha(secondaryBeam, 0.22 * pulseMix), withAlpha(secondaryBeam, 0.0)],
            locations: [0.0, 0.36, 1.0]
        )
        canvas.fillRect(rect: DashRect(x: w - coreW, y: 0.0, width: coreW, height: h), color: withAlpha(lightenColor(pal.plasmaCyan, 0.50), 0.92 * pulseMix))
    }

    // Brief SEED Crystal Awakening Flash on Nitro ignition
    if fx.ignitionFlash > 0.03 {
        let f = dClamp(fx.ignitionFlash, 0.0, 1.0)
        let prog = 1.0 - f
        let crystalH = dMin(w, h) * (0.20 + prog * 0.34)
        let crystalW = crystalH * (260.0 / 202.0)
        canvas.drawImage(
            name: "freedom_seed_crystal",
            cx: cx, cy: h * 0.36,
            width: crystalW, height: crystalH,
            anchorX: 0.5, anchorY: 0.5,
            rotationDeg: prog * 14.0, scaleX: 1.0, scaleY: 1.0,
            alpha: 0.94 * f, additive: true
        )
        canvas.drawArc(
            cx: cx, cy: h * 0.36, radius: dMin(w, h) * (0.12 + prog * 0.52),
            startDeg: 0.0, endDeg: 360.0,
            color: withAlpha(lightenColor(pal.plasmaCyan, 0.45), 0.82 * f),
            lineWidth: mLine(m, 2.5 + 3.5 * f), cap: DashLineCap.round
        )
    }

    canvas.restore()
}
