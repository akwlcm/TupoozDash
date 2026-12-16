// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// @ninebot-theme
// id: gearshift
// swiftCase: gearShift
// kotlinCase: GEAR_SHIFT
// tier: official
// order: 140
// name: 脉冲档域
// shortTag: 全屏换挡变色
// subtitle: 九号蓝牙实时档位 · 居中巨字光幕 · 全屏斜切展开变色
// description: 九号蓝牙专属动态换挡座舱：为 A/E/D/S/X1/X2 打造深邃暗夜色域，检测到切档瞬间底层仪表优雅隐退，屏幕正中浮现精工巨字档位与双层空心光影回波，并由中央向两侧斜切展开液态光幕切换全局配色。仅支持九号车型，需配对蓝牙凭证。
// author: @Fancy
// authorUrl: https://github.com/zyfzsi
// appearance: dark
// brands: ninebot
// screens: 4.3inch, 5inch, 7inch
// tags: racing, scifi
// entry: drawGearShiftTheme
// reactive: true
// navigation: true
// mapBackdrop: true
// continuousDynamic: true
// requiresNinebotBLE: true
// usesGear: true

// MARK: - Official Dynamic Theme: GEAR SHIFT 脉冲档域 (Flagship Architectural Mode-Shift Cockpit)
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.
//
// Design Language (Spec v3.4):
//   - Deep smoked-obsidian luxury EV cockpit with volumetric ambient domes, smooth aerodynamic silk
//     light-veils, and precision cabin ambient LED edge filaments (zero dated synthwave grids).
//   - Complete fixed Ninebot gear ladder (`A · E · D · S · X1 · X2`) with zero layout jump across
//     custom enabled/disabled gear configurations (0px hidden when no live gear source exists).
//   - Signature Gear-Shift Choreography (t = 0.00..1.12s):
//       1) Clean stage handoff: underlying HUD fades gracefully out so ZERO ghost numbers fight the hero.
//       2) Dual slanted (-14°) volumetric liquid-light curtains sweep symmetrically from center to left
//          and right edges, unveiling the new gear's color world edge-to-edge with silky feathered bloom
//          and razor-fine specular wavefronts.
//       3) Optically dead-centered (W/2, H/2) monolithic titanium-white giant gear glyph accompanied by
//          two expanding hollow-outline typographic light echoes, wide-tracked mode title, and precision
//          horizon datum lines.

private struct GearDomainTheme {
    let key: String
    let englishTag: String
    let spacedEnglish: String
    let chineseTag: String
    let bgTop: DashColor
    let bgMid: DashColor
    let bgBot: DashColor
    let primary: DashColor
    let secondary: DashColor
    let platinumCore: DashColor
    let veilColor: DashColor
}

private struct GearShiftAnim {
    let isShifting: Bool
    let elapsed: Double
    let curtainFrac: Double
    let curtainFade: Double
    let hudAlpha: Double
    let hudColorMix: Double
    let heroAlpha: Double
    let heroScale: Double
    let echo1Frac: Double
    let echo1Alpha: Double
    let echo2Frac: Double
    let echo2Alpha: Double
    let flareAlpha: Double
    let edgeBloom: Double
    let afterglow: Double
    let shiftDir: Int
    let prevLabel: String
    let activeLabel: String
    let shiftCx: Double
    let shiftCy: Double
}

private func gsPeriodicRad(now: Double, periodSec: Double) -> Double {
    let cyc = dRem(dAbs(now), periodSec)
    return (cyc / periodSec) * DASH_PI * 2.0
}

private func gsEaseOutQuart(_ t: Double) -> Double {
    let u = 1.0 - dClamp(t, 0.0, 1.0)
    let u2 = u * u
    return 1.0 - u2 * u2
}

private func gsEaseOutCubic(_ t: Double) -> Double {
    let u = 1.0 - dClamp(t, 0.0, 1.0)
    return 1.0 - u * u * u
}

private func resolveGearDomain(label: String) -> GearDomainTheme {
    if label == "A" {
        return GearDomainTheme(
            key: "A",
            englishTag: "ASSIST",
            spacedEnglish: "A S S I S T",
            chineseTag: "助力推行",
            bgTop: rgba(10.0, 16.0, 26.0),
            bgMid: rgba(4.0, 7.0, 12.0),
            bgBot: rgba(7.0, 11.0, 19.0),
            primary: rgba(168.0, 214.0, 255.0),
            secondary: rgba(102.0, 146.0, 224.0),
            platinumCore: rgba(238.0, 246.0, 255.0),
            veilColor: rgba(142.0, 192.0, 248.0)
        )
    } else if label == "E" {
        return GearDomainTheme(
            key: "E",
            englishTag: "ECO",
            spacedEnglish: "E C O",
            chineseTag: "节能续航",
            bgTop: rgba(5.0, 22.0, 18.0),
            bgMid: rgba(3.0, 9.0, 9.0),
            bgBot: rgba(4.0, 15.0, 13.0),
            primary: rgba(36.0, 226.0, 168.0),
            secondary: rgba(18.0, 182.0, 206.0),
            platinumCore: rgba(226.0, 252.0, 242.0),
            veilColor: rgba(32.0, 214.0, 162.0)
        )
    } else if label == "D" || label == "C" {
        let isCruise = (label == "C")
        return GearDomainTheme(
            key: label,
            englishTag: isCruise ? "CRUISE" : "DRIVE",
            spacedEnglish: isCruise ? "C R U I S E" : "D R I V E",
            chineseTag: "城市巡航",
            bgTop: rgba(5.0, 17.0, 32.0),
            bgMid: rgba(3.0, 7.0, 14.0),
            bgBot: rgba(4.0, 12.0, 22.0),
            primary: rgba(28.0, 206.0, 255.0),
            secondary: rgba(56.0, 124.0, 255.0),
            platinumCore: rgba(226.0, 248.0, 255.0),
            veilColor: rgba(32.0, 188.0, 255.0)
        )
    } else if label == "S" || label == "F" {
        let isFusion = (label == "F")
        return GearDomainTheme(
            key: label,
            englishTag: isFusion ? "FUSION" : "SPORT",
            spacedEnglish: isFusion ? "F U S I O N" : "S P O R T",
            chineseTag: isFusion ? "融合狂飙" : "运动狂飙",
            bgTop: rgba(32.0, 9.0, 7.0),
            bgMid: rgba(11.0, 4.0, 4.0),
            bgBot: rgba(22.0, 6.0, 5.0),
            primary: rgba(255.0, 72.0, 42.0),
            secondary: rgba(255.0, 152.0, 36.0),
            platinumCore: rgba(255.0, 236.0, 224.0),
            veilColor: rgba(255.0, 84.0, 46.0)
        )
    } else if label == "4" {
        return GearDomainTheme(
            key: "4",
            englishTag: "TURBO",
            spacedEnglish: "T U R B O",
            chineseTag: "狂暴四档",
            bgTop: rgba(32.0, 6.0, 15.0),
            bgMid: rgba(11.0, 3.0, 7.0),
            bgBot: rgba(21.0, 5.0, 11.0),
            primary: rgba(248.0, 38.0, 102.0),
            secondary: rgba(255.0, 102.0, 52.0),
            platinumCore: rgba(255.0, 230.0, 238.0),
            veilColor: rgba(244.0, 46.0, 108.0)
        )
    } else if label == "X1" || label == "x1" {
        return GearDomainTheme(
            key: label,
            englishTag: "CUSTOM X1",
            spacedEnglish: "C U S T O M   X 1",
            chineseTag: "极客一档",
            bgTop: rgba(20.0, 8.0, 36.0),
            bgMid: rgba(8.0, 4.0, 15.0),
            bgBot: rgba(14.0, 6.0, 25.0),
            primary: rgba(172.0, 84.0, 255.0),
            secondary: rgba(238.0, 68.0, 202.0),
            platinumCore: rgba(244.0, 232.0, 255.0),
            veilColor: rgba(178.0, 92.0, 255.0)
        )
    } else if label == "X2" || label == "x2" {
        return GearDomainTheme(
            key: label,
            englishTag: "CUSTOM X2",
            spacedEnglish: "C U S T O M   X 2",
            chineseTag: "极客二档",
            bgTop: rgba(30.0, 16.0, 6.0),
            bgMid: rgba(12.0, 6.0, 5.0),
            bgBot: rgba(20.0, 10.0, 6.0),
            primary: rgba(255.0, 194.0, 52.0),
            secondary: rgba(244.0, 76.0, 128.0),
            platinumCore: rgba(255.0, 246.0, 224.0),
            veilColor: rgba(255.0, 178.0, 62.0)
        )
    } else if label == "R" {
        return GearDomainTheme(
            key: "R",
            englishTag: "REVERSE",
            spacedEnglish: "R E V E R S E",
            chineseTag: "倒车模式",
            bgTop: rgba(28.0, 10.0, 10.0),
            bgMid: rgba(11.0, 4.0, 5.0),
            bgBot: rgba(18.0, 7.0, 7.0),
            primary: rgba(255.0, 92.0, 92.0),
            secondary: rgba(255.0, 168.0, 64.0),
            platinumCore: rgba(255.0, 238.0, 238.0),
            veilColor: rgba(248.0, 96.0, 96.0)
        )
    } else if label == "N" {
        return GearDomainTheme(
            key: "N",
            englishTag: "NEUTRAL",
            spacedEnglish: "N E U T R A L",
            chineseTag: "驻车空挡",
            bgTop: rgba(9.0, 15.0, 24.0),
            bgMid: rgba(4.0, 7.0, 12.0),
            bgBot: rgba(6.0, 10.0, 18.0),
            primary: rgba(154.0, 186.0, 218.0),
            secondary: rgba(92.0, 138.0, 208.0),
            platinumCore: rgba(238.0, 244.0, 252.0),
            veilColor: rgba(136.0, 172.0, 212.0)
        )
    } else if label == "1" {
        return resolveGearDomain(label: "E")
    } else if label == "2" {
        return resolveGearDomain(label: "D")
    } else if label == "3" {
        return resolveGearDomain(label: "S")
    } else if strLen(label) > 0 {
        return GearDomainTheme(
            key: label,
            englishTag: "GEAR \(label)",
            spacedEnglish: "G E A R   \(label)",
            chineseTag: "动力档位",
            bgTop: rgba(20.0, 10.0, 34.0),
            bgMid: rgba(8.0, 4.0, 14.0),
            bgBot: rgba(14.0, 6.0, 22.0),
            primary: rgba(164.0, 92.0, 255.0),
            secondary: rgba(56.0, 204.0, 255.0),
            platinumCore: rgba(242.0, 236.0, 255.0),
            veilColor: rgba(154.0, 118.0, 255.0)
        )
    }

    // Standby domain when BLE gear is absent (calm obsidian cyan, 0px hidden gear rail)
    return GearDomainTheme(
        key: "",
        englishTag: "STANDBY",
        spacedEnglish: "S T A N D B Y",
        chineseTag: "待连蓝牙档位",
        bgTop: rgba(6.0, 15.0, 26.0),
        bgMid: rgba(3.0, 6.0, 12.0),
        bgBot: rgba(4.0, 10.0, 18.0),
        primary: rgba(46.0, 198.0, 242.0),
        secondary: rgba(96.0, 128.0, 244.0),
        platinumCore: rgba(232.0, 246.0, 255.0),
        veilColor: rgba(54.0, 178.0, 232.0)
    )
}

private func blendGearDomain(_ a: GearDomainTheme, _ b: GearDomainTheme, _ k: Double) -> GearDomainTheme {
    let t = dClamp(k, 0.0, 1.0)
    return GearDomainTheme(
        key: b.key,
        englishTag: b.englishTag,
        spacedEnglish: b.spacedEnglish,
        chineseTag: b.chineseTag,
        bgTop: mixColor(a.bgTop, b.bgTop, t),
        bgMid: mixColor(a.bgMid, b.bgMid, t),
        bgBot: mixColor(a.bgBot, b.bgBot, t),
        primary: mixColor(a.primary, b.primary, t),
        secondary: mixColor(a.secondary, b.secondary, t),
        platinumCore: mixColor(a.platinumCore, b.platinumCore, t),
        veilColor: mixColor(a.veilColor, b.veilColor, t)
    )
}

private func makeGearShiftPalette(dom: GearDomainTheme) -> DashThemePalette {
    return DashThemePalette(
        isDark: true,
        bgPrimary: dom.bgMid,
        surfaceFill: mixColor(dom.bgMid, dom.bgTop, 0.50),
        surfaceStroke: withAlpha(dom.primary, 0.30),
        trackFill: rgba(164.0, 184.0, 210.0, 0.14),
        textPrimary: rgba(248.0, 251.0, 255.0),
        textSecondary: rgba(188.0, 204.0, 224.0),
        textMuted: rgba(118.0, 136.0, 162.0),
        accentPrimary: dom.primary,
        accentSecondary: dom.secondary,
        accentWarn: rgba(255.0, 186.0, 56.0),
        accentDanger: rgba(255.0, 60.0, 82.0),
        accentRegen: rgba(42.0, 232.0, 170.0)
    )
}

private func buildGearShiftAnim(ctx: DashThemeContext) -> GearShiftAnim {
    let sp = ctx.screen
    let activeLbl = strLen(ctx.fx.activeGearLabel) > 0 ? ctx.fx.activeGearLabel : ctx.effectiveGear.label
    let prevLbl = strLen(ctx.fx.previousGearLabel) > 0 ? ctx.fx.previousGearLabel : activeLbl
    let t = ctx.fx.gearShiftElapsedSec
    let hasGear = ctx.fx.gearMix > 0.05 && strLen(activeLbl) > 0
    let isShifting = hasGear && t >= 0.0 && t < 1.18

    // TRUE physical optical screen center (424, 240 on 5" 848x480)
    let shiftCx = sp.width * 0.5
    let shiftCy = sp.height * 0.5

    if !isShifting {
        return GearShiftAnim(
            isShifting: false,
            elapsed: 99.0,
            curtainFrac: 1.0,
            curtainFade: 0.0,
            hudAlpha: 1.0,
            hudColorMix: 1.0,
            heroAlpha: 0.0,
            heroScale: 1.0,
            echo1Frac: 1.0,
            echo1Alpha: 0.0,
            echo2Frac: 1.0,
            echo2Alpha: 0.0,
            flareAlpha: 0.0,
            edgeBloom: 0.0,
            afterglow: 0.0,
            shiftDir: 0,
            prevLabel: prevLbl,
            activeLabel: activeLbl,
            shiftCx: shiftCx,
            shiftCy: shiftCy
        )
    }

    // Dual slanted liquid-light curtain sweeps smoothly from center to edges over 0.03..0.56s
    let rawCurtain = dClamp((t - 0.03) / 0.53, 0.0, 1.0)
    let curtainFrac = rawCurtain * 0.35 + smoothstep(rawCurtain) * 0.65
    let curtainIn = smoothstep(dClamp(t / 0.06, 0.0, 1.0))
    let curtainOut = 1.0 - smoothstep(dClamp((t - 0.44) / 0.22, 0.0, 1.0))
    let curtainFade = curtainIn * curtainOut

    // Clean sequential stage handoff: giant emblem dissolves (0.56..0.76s) BEFORE HUD returns (0.72..0.98s) -> ZERO overlap!
    let hudOut = 1.0 - smoothstep(dClamp(t / 0.09, 0.0, 1.0))
    let hudReturn = smoothstep(dClamp((t - 0.72) / 0.26, 0.0, 1.0))
    let hudAlpha = dClamp(hudOut + hudReturn, 0.0, 1.0)
    let hudColorMix = t < 0.25 ? 0.0 : 1.0

    // Monolithic giant gear emblem: poised reveal (0.86 -> 1.00), crisp hold, clean dissolve by 0.76s
    let heroIn = smoothstep(dClamp((t - 0.02) / 0.10, 0.0, 1.0))
    let heroOut = 1.0 - smoothstep(dClamp((t - 0.54) / 0.22, 0.0, 1.0))
    let heroAlpha = heroIn * heroOut

    let heroScale: Double
    if t < 0.16 {
        heroScale = dLerp(0.86, 1.00, gsEaseOutQuart(t / 0.16))
    } else if t < 0.54 {
        heroScale = dLerp(1.00, 1.02, (t - 0.16) / 0.38)
    } else {
        heroScale = dLerp(1.02, 1.09, gsEaseOutCubic(dClamp((t - 0.54) / 0.22, 0.0, 1.0)))
    }

    // Two architectural hollow-outline typographic echoes rippling smoothly behind the giant letter
    let echo1Raw = dClamp((t - 0.06) / 0.50, 0.0, 1.0)
    let echo1Frac = gsEaseOutCubic(echo1Raw)
    let echo1Alpha = smoothstep(dClamp(echo1Raw / 0.12, 0.0, 1.0)) * (1.0 - smoothstep(dClamp((echo1Raw - 0.18) / 0.82, 0.0, 1.0))) * 0.56

    let echo2Raw = dClamp((t - 0.16) / 0.54, 0.0, 1.0)
    let echo2Frac = gsEaseOutCubic(echo2Raw)
    let echo2Alpha = smoothstep(dClamp(echo2Raw / 0.12, 0.0, 1.0)) * (1.0 - smoothstep(dClamp((echo2Raw - 0.18) / 0.82, 0.0, 1.0))) * 0.32

    // Anamorphic horizontal optical lens flare at ignition (crisp, silky, never harsh)
    let flareIn = smoothstep(dClamp(t / 0.05, 0.0, 1.0))
    let flareOut = 1.0 - smoothstep(dClamp((t - 0.09) / 0.34, 0.0, 1.0))
    let flareAlpha = flareIn * flareOut

    // Cabin ambient edge strip bloom when curtains reach left/right borders
    let edgeIn = smoothstep(dClamp((t - 0.36) / 0.16, 0.0, 1.0))
    let edgeOut = 1.0 - smoothstep(dClamp((t - 0.58) / 0.42, 0.0, 1.0))
    let edgeBloom = edgeIn * edgeOut

    let afterglow = (1.0 - smoothstep(dClamp((t - 0.62) / 0.54, 0.0, 1.0))) * smoothstep(dClamp(t / 0.18, 0.0, 1.0))

    return GearShiftAnim(
        isShifting: true,
        elapsed: t,
        curtainFrac: curtainFrac,
        curtainFade: curtainFade,
        hudAlpha: hudAlpha,
        hudColorMix: hudColorMix,
        heroAlpha: heroAlpha,
        heroScale: heroScale,
        echo1Frac: echo1Frac,
        echo1Alpha: echo1Alpha,
        echo2Frac: echo2Frac,
        echo2Alpha: echo2Alpha,
        flareAlpha: flareAlpha,
        edgeBloom: edgeBloom,
        afterglow: afterglow,
        shiftDir: ctx.fx.gearShiftDirection,
        prevLabel: prevLbl,
        activeLabel: activeLbl,
        shiftCx: shiftCx,
        shiftCy: shiftCy
    )
}

// MARK: - Pass 1: Luxury Obsidian Volumetric Atmosphere & Silk Airflow Ribbons (0..W x 0..H, Unclipped)

private func drawAeroSilkRibbon(
    canvas: DashCanvas,
    sp: DashScreenProfile,
    m: DashScaleMetrics,
    baseY: Double,
    amp: Double,
    veilDepth: Double,
    phaseRad: Double,
    subPhaseRad: Double,
    color: DashColor,
    veilAlpha: Double,
    rimAlpha: Double,
    bankTiltY: Double
) {
    let segs = 18
    var xs: [Double] = []
    var ys: [Double] = []
    var minY = sp.height
    var maxY = 0.0

    for idx in 0...segs {
        let u = toDouble(idx) / toDouble(segs)
        let px = sp.width * u
        let spatial = u * DASH_PI * 2.0 * 1.15
        let wave = dSin(spatial - phaseRad) + 0.28 * dSin(spatial * 1.7 - subPhaseRad)
        let py = baseY + wave * amp + (u - 0.5) * 2.0 * bankTiltY
        xs.append(px)
        ys.append(py)
        if py < minY {
            minY = py
        }
        if py > maxY {
            maxY = py
        }
    }

    let rimPath = DashPath()
    let veilPath = DashPath()
    rimPath.moveTo(xs[0], ys[0])
    veilPath.moveTo(xs[0], ys[0])

    for idx in 0..<segs {
        let mx = (xs[idx] + xs[idx + 1]) * 0.5
        let my = (ys[idx] + ys[idx + 1]) * 0.5
        if idx == segs - 1 {
            rimPath.quadTo(xs[idx], ys[idx], xs[idx + 1], ys[idx + 1])
            veilPath.quadTo(xs[idx], ys[idx], xs[idx + 1], ys[idx + 1])
        } else {
            rimPath.quadTo(xs[idx], ys[idx], mx, my)
            veilPath.quadTo(xs[idx], ys[idx], mx, my)
        }
    }

    let botY = dMin(sp.height, maxY + veilDepth)
    veilPath.lineTo(sp.width, botY)
    veilPath.lineTo(0.0, botY)
    veilPath.close()

    canvas.save()
    canvas.clipPath(path: veilPath, evenOdd: false)
    canvas.fillLinearGradient(
        rect: DashRect(x: 0.0, y: minY - 2.0, width: sp.width, height: dMax(8.0, botY - minY + 4.0)),
        x1: sp.width * 0.5, y1: minY,
        x2: sp.width * 0.5, y2: botY,
        colors: [
            withAlpha(color, veilAlpha),
            withAlpha(color, veilAlpha * 0.30),
            withAlpha(color, 0.0)
        ],
        locations: [0.0, 0.45, 1.0]
    )
    canvas.restore()

    if rimAlpha > 0.01 {
        canvas.strokePath(
            path: rimPath,
            color: withAlpha(lightenColor(color, 0.38), rimAlpha),
            lineWidth: mLine(m, 1.5),
            cap: DashLineCap.round,
            join: DashLineJoin.round,
            dash: nil
        )
    }
}

private func drawSingleDomainBackdrop(
    canvas: DashCanvas,
    ctx: DashThemeContext,
    dom: GearDomainTheme,
    slowA: Double,
    slowB: Double,
    silkA: Double,
    silkB: Double,
    breathRad: Double,
    edgeBoost: Double
) {
    let sp = ctx.screen
    let m = ctx.metrics
    let w = sp.width
    let h = sp.height
    let fullRect = DashRect(x: 0.0, y: 0.0, width: w, height: h)
    let speedFrac = dClamp(ctx.fx.speedFrac, 0.0, 1.0)
    let outFrac = dClamp(ctx.fx.loadOutFrac, 0.0, 1.0)
    let bankTiltY = dClamp(ctx.fx.rollOffset / 14.0, -1.0, 1.0) * h * 0.025
    let breath = 0.88 + 0.12 * dSin(breathRad)

    // 1. Deep luxury smoked-obsidian vertical atmosphere
    canvas.fillLinearGradient(
        rect: fullRect,
        x1: w * 0.5, y1: 0.0,
        x2: w * 0.5, y2: h,
        colors: [dom.bgTop, dom.bgMid, dom.bgBot],
        locations: [0.0, 0.54, 1.0]
    )

    // 2. Silky diagonal volumetric cabin light washes (spread seamlessly across keepouts too)
    let dome1X = w * (0.28 + 0.08 * dSin(slowA))
    let dome1Y = h * (0.12 + 0.04 * dCos(slowB))
    canvas.drawRadialGlow(
        cx: dome1X,
        cy: dome1Y,
        radius: dMax(w, h) * 0.62,
        innerColor: withAlpha(dom.primary, (0.22 + 0.08 * speedFrac + 0.10 * edgeBoost) * breath),
        outerColor: withAlpha(dom.primary, 0.0)
    )
    let dome2X = w * (0.78 + 0.07 * dCos(slowB))
    let dome2Y = h * (0.86 + 0.04 * dSin(slowA))
    canvas.drawRadialGlow(
        cx: dome2X,
        cy: dome2Y,
        radius: dMax(w, h) * 0.56,
        innerColor: withAlpha(dom.secondary, (0.19 + 0.07 * outFrac + 0.10 * edgeBoost) * breath),
        outerColor: withAlpha(dom.secondary, 0.0)
    )

    // 3. Two whisper-smooth aerodynamic silk light-veils across lower horizon (luxury continuous motion)
    drawAeroSilkRibbon(
        canvas: canvas,
        sp: sp,
        m: m,
        baseY: h * 0.66,
        amp: mHy(m, 14.0 + 8.0 * speedFrac),
        veilDepth: mHy(m, 96.0),
        phaseRad: silkB,
        subPhaseRad: slowA,
        color: dom.secondary,
        veilAlpha: 0.11 + 0.05 * outFrac + 0.05 * edgeBoost,
        rimAlpha: 0.14 + 0.08 * speedFrac,
        bankTiltY: -bankTiltY
    )
    drawAeroSilkRibbon(
        canvas: canvas,
        sp: sp,
        m: m,
        baseY: h * 0.72,
        amp: mHy(m, 11.0 + 7.0 * speedFrac),
        veilDepth: mHy(m, 84.0),
        phaseRad: silkA,
        subPhaseRad: slowB,
        color: dom.primary,
        veilAlpha: 0.13 + 0.06 * speedFrac + 0.06 * edgeBoost,
        rimAlpha: 0.22 + 0.12 * speedFrac + 0.10 * edgeBoost,
        bankTiltY: bankTiltY
    )

    // 4. Precision cabin ambient LED edge filaments along left & right vertical boundaries
    let glowSpan = mWx(m, 34.0 + 18.0 * edgeBoost)
    let edgeGlowA = (0.14 + 0.10 * speedFrac + 0.24 * edgeBoost) * breath
    canvas.fillLinearGradient(
        rect: DashRect(x: 0.0, y: 0.0, width: glowSpan, height: h),
        x1: 0.0, y1: h * 0.5, x2: glowSpan, y2: h * 0.5,
        colors: [withAlpha(dom.primary, edgeGlowA), withAlpha(dom.primary, 0.0)],
        locations: [0.0, 1.0]
    )
    canvas.fillLinearGradient(
        rect: DashRect(x: w - glowSpan, y: 0.0, width: glowSpan, height: h),
        x1: w, y1: h * 0.5, x2: w - glowSpan, y2: h * 0.5,
        colors: [withAlpha(dom.secondary, edgeGlowA), withAlpha(dom.secondary, 0.0)],
        locations: [0.0, 1.0]
    )
    let railW = mLine(m, 2.0)
    canvas.drawLine(
        x1: railW * 0.5, y1: 0.0, x2: railW * 0.5, y2: h,
        color: withAlpha(dom.primary, 0.36 + 0.42 * edgeBoost),
        width: railW,
        cap: DashLineCap.butt
    )
    canvas.drawLine(
        x1: w - railW * 0.5, y1: 0.0, x2: w - railW * 0.5, y2: h,
        color: withAlpha(dom.secondary, 0.36 + 0.42 * edgeBoost),
        width: railW,
        cap: DashLineCap.butt
    )
}

private func makeSlantedCorridorPath(
    cx: Double,
    halfSpan: Double,
    slantDx: Double,
    height: Double
) -> DashPath {
    // Slanted parallelogram corridor opening symmetrically from center (top leans right, bottom leans left)
    let p = DashPath()
    p.moveTo(cx - halfSpan + slantDx, -4.0)
    p.lineTo(cx + halfSpan + slantDx, -4.0)
    p.lineTo(cx + halfSpan - slantDx, height + 4.0)
    p.lineTo(cx - halfSpan - slantDx, height + 4.0)
    p.close()
    return p
}

private func drawFullScreenGearBackdropPass(
    canvas: DashCanvas,
    ctx: DashThemeContext,
    prevDom: GearDomainTheme,
    nextDom: GearDomainTheme,
    anim: GearShiftAnim
) {
    let sp = ctx.screen
    let slowA = gsPeriodicRad(now: ctx.now, periodSec: 16.0)
    let slowB = gsPeriodicRad(now: ctx.now, periodSec: 22.0)
    let silkA = gsPeriodicRad(now: ctx.now, periodSec: 8.5)
    let silkB = gsPeriodicRad(now: ctx.now, periodSec: 12.5)
    let breathRad = gsPeriodicRad(now: ctx.now, periodSec: 5.5)

    if anim.isShifting && anim.curtainFrac < 0.996 {
        // Outer wings still breathe in the previous gear's color world
        drawSingleDomainBackdrop(
            canvas: canvas,
            ctx: ctx,
            dom: prevDom,
            slowA: slowA,
            slowB: slowB,
            silkA: silkA,
            silkB: silkB,
            breathRad: breathRad,
            edgeBoost: 0.0
        )

        // Central slanted (-14°) liquid-light corridor expands symmetrically to unveil the new gear's color world!
        let slantDx = sp.height * 0.125
        let maxHalfSpan = sp.width * 0.5 + slantDx + 16.0
        let halfSpan = dMax(2.0, anim.curtainFrac * maxHalfSpan)
        let corridor = makeSlantedCorridorPath(
            cx: anim.shiftCx,
            halfSpan: halfSpan,
            slantDx: slantDx,
            height: sp.height
        )
        canvas.save()
        canvas.clipPath(path: corridor, evenOdd: false)
        drawSingleDomainBackdrop(
            canvas: canvas,
            ctx: ctx,
            dom: nextDom,
            slowA: slowA,
            slowB: slowB,
            silkA: silkA,
            silkB: silkB,
            breathRad: breathRad,
            edgeBoost: 0.45 * anim.curtainFade + anim.edgeBloom
        )
        canvas.restore()
    } else {
        drawSingleDomainBackdrop(
            canvas: canvas,
            ctx: ctx,
            dom: nextDom,
            slowA: slowA,
            slowB: slowB,
            silkA: silkA,
            silkB: silkB,
            breathRad: breathRad,
            edgeBoost: anim.edgeBloom + 0.30 * anim.afterglow
        )
    }
}

// MARK: - Pass 2: Clipped Precision HUD (Fades Cleanly During Shift Takeover)

private func drawGearLadderRail(
    canvas: DashCanvas,
    cx: Double,
    y: Double,
    maxWidth: Double,
    ctx: DashThemeContext,
    dom: GearDomainTheme,
    pal: DashThemePalette,
    hudAlpha: Double
) {
    let gearMix = dClamp(ctx.fx.gearMix, 0.0, 1.0) * hudAlpha
    if gearMix < 0.01 {
        return
    }
    let activeLbl = strLen(ctx.fx.activeGearLabel) > 0 ? ctx.fx.activeGearLabel : ctx.effectiveGear.label
    if strLen(activeLbl) == 0 {
        return
    }
    let m = ctx.metrics

    let prevLbl = ctx.fx.previousGearLabel
    let isDz110PMk2Style = activeLbl == "C" || activeLbl == "F" || activeLbl == "x1" || activeLbl == "x2"
        || prevLbl == "C" || prevLbl == "F" || prevLbl == "x1" || prevLbl == "x2"
    let isNinebotStyle = (ctx.effectiveGear.source == VehicleGearSource.ninebotBLE || ctx.effectiveGear.source == VehicleGearSource.demo)
        || isDz110PMk2Style
        || activeLbl == "A" || activeLbl == "E" || activeLbl == "D" || activeLbl == "S" || activeLbl == "4" || activeLbl == "X1" || activeLbl == "X2"

    if isNinebotStyle {
        // Complete fixed Ninebot gear ladder: zero layout jump regardless of which gears the rider enabled/disabled!
        var ladder: [String] = isDz110PMk2Style ? ["A", "E", "C", "F", "x1", "x2"] : ["A", "E", "D", "S", "X1", "X2"]
        if activeLbl == "4" {
            ladder = isDz110PMk2Style ? ["A", "E", "C", "F", "4", "x1", "x2"] : ["A", "E", "D", "S", "4", "X1", "X2"]
        }

        let count = ladder.count
        let slotW = dMin(mWx(m, 40.0), maxWidth / toDouble(count))
        let totalW = slotW * toDouble(count)
        let startX = cx - totalW * 0.5
        let baseLineY = y + mHy(m, 11.5)

        canvas.drawLine(
            x1: startX + slotW * 0.14,
            y1: baseLineY,
            x2: startX + totalW - slotW * 0.14,
            y2: baseLineY,
            color: rgba(164.0, 186.0, 212.0, 0.12 * gearMix),
            width: mLine(m, 1.4),
            cap: DashLineCap.round
        )

        for idx in 0..<count {
            let item = ladder[idx]
            let ix = startX + (toDouble(idx) + 0.5) * slotW
            let isCur = (item == activeLbl)
            if isCur {
                canvas.drawRadialGlow(
                    cx: ix,
                    cy: y,
                    radius: mPx(m, 22.0),
                    innerColor: withAlpha(dom.primary, 0.34 * gearMix),
                    outerColor: withAlpha(dom.primary, 0.0)
                )
                canvas.drawText(
                    text: item,
                    x: ix,
                    y: y - mHy(m, 1.0),
                    size: mSp(m, 19.0),
                    weight: DashFontWeight.heavy,
                    color: withAlpha(rgba(255.0, 255.0, 255.0), gearMix),
                    align: DashTextAlign.center,
                    monoDigits: true,
                    glowColor: withAlpha(dom.primary, 0.65 * gearMix)
                )
                let barHalf = slotW * 0.34
                canvas.drawLine(
                    x1: ix - barHalf,
                    y1: baseLineY,
                    x2: ix + barHalf,
                    y2: baseLineY,
                    color: withAlpha(dom.primary, gearMix),
                    width: mLine(m, 2.8),
                    cap: DashLineCap.round
                )
            } else {
                canvas.drawText(
                    text: item,
                    x: ix,
                    y: y + mHy(m, 0.5),
                    size: mSp(m, 13.0),
                    weight: DashFontWeight.bold,
                    color: withAlpha(pal.textMuted, 0.38 * gearMix),
                    align: DashTextAlign.center,
                    monoDigits: true
                )
            }
        }
    } else {
        canvas.drawRadialGlow(
            cx: cx,
            cy: y,
            radius: mPx(m, 24.0),
            innerColor: withAlpha(dom.primary, 0.30 * gearMix),
            outerColor: withAlpha(dom.primary, 0.0)
        )
        canvas.drawText(
            text: "GEAR \(activeLbl)",
            x: cx,
            y: y,
            size: mSp(m, 18.5),
            weight: DashFontWeight.heavy,
            color: withAlpha(rgba(255.0, 255.0, 255.0), gearMix),
            align: DashTextAlign.center,
            monoDigits: true,
            glowColor: withAlpha(dom.primary, 0.60 * gearMix)
        )
    }
}

private func drawGearShiftHeroCluster(
    canvas: DashCanvas,
    ctx: DashThemeContext,
    stage: ResponsiveStage,
    dom: GearDomainTheme,
    pal: DashThemePalette,
    anim: GearShiftAnim,
    hudAlpha: Double
) {
    if hudAlpha < 0.01 {
        return
    }
    let hero = stage.upperHeroSlot.rect
    let m = ctx.metrics
    let s = ctx.s
    let cx = hero.midX
    let hasGearRail = ctx.fx.gearMix > 0.01 && strLen(ctx.effectiveGear.label) > 0
    let speedFrac = dClamp(ctx.fx.speedFrac, 0.0, 1.0)
    let redline = dClamp(ctx.fx.redlineGlow, 0.0, 1.0)
    let afterBoost = anim.afterglow

    // L1 Monumental Upright Speed Readout — sized to generously fill vertical space between gear rail and km/h
    let speedInt = iMax(0, roundInt(s.speedKmh))
    let speedStr = "\(speedInt)"
    let digitCount = strLen(speedStr)
    let isThreeDigits = digitCount >= 3

    let railY = hero.minY + mHy(m, 13.0)
    let topContentY = hasGearRail ? (railY + mHy(m, 13.5)) : (hero.minY + mHy(m, 2.0))
    let unitY = hero.maxY - mHy(m, 4.0)
    let botContentY = unitY - mHy(m, 11.0)
    let availBandH = dMax(48.0, botContentY - topContentY)

    // Cap-height of upright heavy digits is ~0.72 * pt; scale boldly to fill the vertical band without clipping
    let targetBasePt = isThreeDigits
        ? (hasGearRail ? 162.0 : 178.0)
        : (hasGearRail ? 204.0 : 224.0)
    let maxByWidth = hero.width * (isThreeDigits ? 0.38 : 0.52)
    let maxByHeight = availBandH / 0.80
    let speedPt = dMin(mSp(m, targetBasePt), dMin(maxByWidth, maxByHeight))
    let centerY = (topContentY + botContentY) * 0.5
    let speedY = centerY + mHy(m, 1.0)

    // Split-center twin wing-arcs hug the left & right flanks of the enlarged upright digits with guaranteed clearance
    let arcR = dMin(availBandH * 0.62, hero.height * 0.46)
    let estDigitW = toDouble(digitCount) * speedPt * 0.68 + (isThreeDigits ? -6.0 : -2.0)
    let outerMaxHalf = dMax(arcR, hero.width * 0.47 - mPx(m, 9.0))
    let desiredWingHalf = dMax(arcR, estDigitW * 0.5 + mWx(m, 20.0))
    let wingHalf = dMin(outerMaxHalf, desiredWingHalf)
    let wingSplit = dMax(0.0, wingHalf - arcR)
    let cxL = cx - wingSplit
    let cxR = cx + wingSplit

    // Soft smoked-glass backlight behind speed readout
    canvas.drawRadialGlow(
        cx: cx,
        cy: centerY,
        radius: dMax(arcR, wingHalf) * 1.28,
        innerColor: withAlpha(dom.primary, (0.14 + 0.10 * speedFrac + 0.12 * afterBoost) * hudAlpha),
        outerColor: withAlpha(dom.primary, 0.0)
    )

    // Sleek precision instrument twin wing-arcs (refined automotive gauge strokes)
    let trackW = mLine(m, 3.6)
    let activeW = mLine(m, 4.4)
    canvas.drawArc(
        cx: cxL, cy: centerY, radius: arcR,
        startDeg: 146.0, endDeg: 214.0,
        color: rgba(176.0, 196.0, 220.0, 0.14 * hudAlpha),
        lineWidth: trackW,
        cap: DashLineCap.round
    )
    canvas.drawArc(
        cx: cxR, cy: centerY, radius: arcR,
        startDeg: 326.0, endDeg: 394.0,
        color: rgba(176.0, 196.0, 220.0, 0.14 * hudAlpha),
        lineWidth: trackW,
        cap: DashLineCap.round
    )

    // Fine outer metallic bezel hairlines
    let outerR = arcR + mPx(m, 9.0)
    canvas.drawArc(
        cx: cxL, cy: centerY, radius: outerR,
        startDeg: 154.0, endDeg: 206.0,
        color: withAlpha(dom.primary, (0.22 + 0.18 * afterBoost) * hudAlpha),
        lineWidth: mLine(m, 1.4),
        cap: DashLineCap.round
    )
    canvas.drawArc(
        cx: cxR, cy: centerY, radius: outerR,
        startDeg: 334.0, endDeg: 386.0,
        color: withAlpha(dom.secondary, (0.22 + 0.18 * afterBoost) * hudAlpha),
        lineWidth: mLine(m, 1.4),
        cap: DashLineCap.round
    )

    let fillSpan = 68.0 * dMax(0.03, speedFrac)
    let arcColL = mixColor(dom.primary, pal.accentDanger, redline * 0.72)
    let arcColR = mixColor(dom.secondary, pal.accentDanger, redline * 0.72)

    canvas.drawArc(
        cx: cxL, cy: centerY, radius: arcR,
        startDeg: 146.0, endDeg: 146.0 + fillSpan,
        color: withAlpha(arcColL, 0.24 * hudAlpha),
        lineWidth: activeW * 2.2,
        cap: DashLineCap.round
    )
    canvas.drawArc(
        cx: cxL, cy: centerY, radius: arcR,
        startDeg: 146.0, endDeg: 146.0 + fillSpan,
        color: withAlpha(arcColL, hudAlpha),
        lineWidth: activeW,
        cap: DashLineCap.round
    )
    canvas.drawArc(
        cx: cxR, cy: centerY, radius: arcR,
        startDeg: 394.0 - fillSpan, endDeg: 394.0,
        color: withAlpha(arcColR, 0.24 * hudAlpha),
        lineWidth: activeW * 2.2,
        cap: DashLineCap.round
    )
    canvas.drawArc(
        cx: cxR, cy: centerY, radius: arcR,
        startDeg: 394.0 - fillSpan, endDeg: 394.0,
        color: withAlpha(arcColR, hudAlpha),
        lineWidth: activeW,
        cap: DashLineCap.round
    )

    let tipAngL = (146.0 + fillSpan) * DASH_PI / 180.0
    let tipAngR = (394.0 - fillSpan) * DASH_PI / 180.0
    canvas.fillCircle(
        cx: cxL + dCos(tipAngL) * arcR,
        cy: centerY + dSin(tipAngL) * arcR,
        radius: mPx(m, 3.2),
        color: withAlpha(rgba(255.0, 255.0, 255.0), hudAlpha)
    )
    canvas.fillCircle(
        cx: cxR + dCos(tipAngR) * arcR,
        cy: centerY + dSin(tipAngR) * arcR,
        radius: mPx(m, 3.2),
        color: withAlpha(rgba(255.0, 255.0, 255.0), hudAlpha)
    )

    if hasGearRail {
        drawGearLadderRail(
            canvas: canvas,
            cx: cx,
            y: railY,
            maxWidth: hero.width * 0.90,
            ctx: ctx,
            dom: dom,
            pal: pal,
            hudAlpha: hudAlpha
        )
    }

    let speedTopCol = rgba(255.0, 255.0, 255.0, hudAlpha)
    let speedBotCol = withAlpha(mixColor(dom.platinumCore, pal.accentDanger, redline * 0.55), hudAlpha)
    canvas.drawGradientText(
        text: speedStr,
        x: cx,
        y: speedY,
        size: speedPt,
        colors: [speedTopCol, speedTopCol, speedBotCol],
        glowColor: withAlpha(mixColor(dom.primary, pal.accentDanger, redline * 0.7), (0.36 + 0.18 * afterBoost) * hudAlpha),
        skew: 0.0,
        align: DashTextAlign.center,
        kern: isThreeDigits ? -3.0 : -2.0,
        horizontal: false
    )

    canvas.drawText(
        text: "km/h",
        x: cx,
        y: unitY,
        size: mSp(m, 14.0),
        weight: DashFontWeight.bold,
        color: withAlpha(dom.primary, 0.90 * hudAlpha),
        align: DashTextAlign.center
    )
}

private func drawGearShiftLoadBlade(
    canvas: DashCanvas,
    ctx: DashThemeContext,
    stage: ResponsiveStage,
    dom: GearDomainTheme,
    pal: DashThemePalette,
    anim: GearShiftAnim,
    hudAlpha: Double
) {
    let slot = stage.midLoadSlot
    guard slot.isVisible && hudAlpha >= 0.01 else { return }
    let r = slot.rect
    let m = ctx.metrics
    let pm = dClamp(ctx.fx.powerMix, 0.0, 1.0) * hudAlpha
    let gm = dClamp(1.0 - ctx.fx.powerMix, 0.0, 1.0) * hudAlpha
    let outF = dClamp(ctx.fx.loadOutFrac, 0.0, 1.0)
    let regF = dClamp(ctx.fx.loadRegenFrac, 0.0, 1.0)
    let holdF = dClamp(ctx.fx.loadHoldFrac, 0.0, 1.0)
    let redHot = dClamp((outF - 0.74) / 0.26, 0.0, 1.0)

    let readoutY = r.minY + r.height * 0.32
    let subY = readoutY + mHy(m, 4.0)

    if pm > 0.02 {
        let wVal = ctx.s.vehiclePowerWatts ?? ctx.fx.lastValidPowerWatts
        let rw = roundInt(wVal)
        let isRegen = wVal < -40.0
        let valCol = isRegen
            ? lightenColor(pal.accentRegen, 0.20)
            : mixColor(pal.textPrimary, pal.accentDanger, redHot)
        let glowCol = isRegen ? pal.accentRegen : mixColor(dom.primary, pal.accentDanger, redHot)
        let valPt = mSp(m, 38.0)
        let unitPt = mSp(m, 16.5)

        canvas.drawText(
            text: "\(rw)",
            x: r.minX,
            y: readoutY,
            size: valPt,
            weight: DashFontWeight.heavy,
            color: withAlpha(valCol, pm),
            align: DashTextAlign.left,
            monoDigits: true,
            glowColor: withAlpha(glowCol, 0.28 * pm)
        )
        let digitW = toDouble(strLen("\(rw)")) * valPt * 0.68
        canvas.drawText(
            text: "W",
            x: r.minX + digitW + mWx(m, 10.0),
            y: readoutY + valPt * 0.14,
            size: unitPt,
            weight: DashFontWeight.bold,
            color: withAlpha(dom.primary, 0.90 * pm),
            align: DashTextAlign.left
        )

        let peakW = roundInt(dMax(ctx.s.peakPowerWatts, dMax(0.0, wVal)))
        let rightLabel = isRegen ? "动能回收" : (peakW >= 50 ? "峰值 \(peakW) W" : "实时功率")
        canvas.drawText(
            text: rightLabel,
            x: r.maxX,
            y: subY,
            size: mSp(m, 14.0),
            weight: DashFontWeight.bold,
            color: withAlpha(isRegen ? pal.accentRegen : pal.textSecondary, 0.90 * pm),
            align: DashTextAlign.right,
            monoDigits: true
        )
    }

    if gm > 0.02 {
        let gVal = ctx.s.longitudinalG
        let gStr = dAbs(gVal) < 0.03 ? "0.00" : fmtSigned2(gVal)
        let isBrk = gVal < -0.04
        let valCol = isBrk ? lightenColor(pal.accentDanger, 0.22) : pal.textPrimary
        let glowCol = isBrk ? pal.accentDanger : dom.primary
        let valPt = mSp(m, 36.0)
        let unitPt = mSp(m, 16.5)

        canvas.drawText(
            text: gStr,
            x: r.minX,
            y: readoutY,
            size: valPt,
            weight: DashFontWeight.heavy,
            color: withAlpha(valCol, gm),
            align: DashTextAlign.left,
            monoDigits: true,
            glowColor: withAlpha(glowCol, 0.28 * gm)
        )
        let digitW = toDouble(strLen(gStr)) * valPt * 0.64
        canvas.drawText(
            text: "G",
            x: r.minX + digitW + mWx(m, 10.0),
            y: readoutY + valPt * 0.14,
            size: unitPt,
            weight: DashFontWeight.bold,
            color: withAlpha(dom.primary, 0.90 * gm),
            align: DashTextAlign.left
        )

        let gSub = isBrk
            ? "制动 · 峰值 \(fmt2(ctx.fx.gPeak))G"
            : (ctx.fx.gPeak >= 0.05 ? "加速 · 峰值 \(fmt2(ctx.fx.gPeak))G" : "纵向加速度")
        canvas.drawText(
            text: gSub,
            x: r.maxX,
            y: subY,
            size: mSp(m, 14.0),
            weight: DashFontWeight.bold,
            color: withAlpha(pal.textSecondary, 0.90 * gm),
            align: DashTextAlign.right,
            monoDigits: true
        )
    }

    // Refined precision 30-slot micro-bladed telemetry bar (sleek automotive instrument feel)
    let bladeY = r.minY + r.height * 0.77
    let bladeH = dClamp(mHy(m, 9.5), 5.5, r.height * 0.20)
    let regenZoneW = r.width * 0.22
    let zeroX = r.minX + regenZoneW
    let driveZoneW = r.width - regenZoneW
    let slant = mWx(m, 3.2)

    let regenSegs = 7
    let regenGap = mWx(m, 2.6)
    let regenSegW = dMax(2.2, (regenZoneW - mWx(m, 6.0) - regenGap * toDouble(regenSegs - 1)) / toDouble(regenSegs))
    for i in 0..<regenSegs {
        let fracEnd = toDouble(i + 1) / toDouble(regenSegs)
        let fracStart = toDouble(i) / toDouble(regenSegs)
        let lit = dClamp((regF - fracStart) / dMax(0.01, fracEnd - fracStart), 0.0, 1.0)
        let xRight = zeroX - mWx(m, 4.0) - toDouble(i) * (regenSegW + regenGap)
        let xLeft = xRight - regenSegW
        let trackC = rgba(164.0, 186.0, 214.0, 0.13 * hudAlpha)
        let segCol = lit > 0.02 ? mixColor(trackC, withAlpha(pal.accentRegen, hudAlpha), lit) : trackC
        let segP = DashPath()
        segP.moveTo(xLeft + slant, bladeY - bladeH * 0.5)
        segP.lineTo(xRight + slant, bladeY - bladeH * 0.5)
        segP.lineTo(xRight, bladeY + bladeH * 0.5)
        segP.lineTo(xLeft, bladeY + bladeH * 0.5)
        segP.close()
        canvas.fillPath(path: segP, color: segCol)
    }

    let driveSegs = 24
    let driveGap = mWx(m, 2.6)
    let driveStartX = zeroX + mWx(m, 4.0)
    let driveAvailW = dMax(20.0, driveZoneW - mWx(m, 4.0) - slant)
    let driveSegW = dMax(2.2, (driveAvailW - driveGap * toDouble(driveSegs - 1)) / toDouble(driveSegs))
    for i in 0..<driveSegs {
        let u = toDouble(i) / toDouble(driveSegs - 1)
        let fracStart = toDouble(i) / toDouble(driveSegs)
        let fracEnd = toDouble(i + 1) / toDouble(driveSegs)
        let lit = dClamp((outF - fracStart) / dMax(0.01, fracEnd - fracStart), 0.0, 1.0)
        let xLeft = driveStartX + toDouble(i) * (driveSegW + driveGap)
        let xRight = xLeft + driveSegW

        let activeCol: DashColor
        if u < 0.64 {
            activeCol = mixColor(dom.primary, dom.secondary, u / 0.64)
        } else if u < 0.86 {
            activeCol = mixColor(dom.secondary, pal.accentWarn, (u - 0.64) / 0.22)
        } else {
            activeCol = mixColor(pal.accentWarn, pal.accentDanger, (u - 0.86) / 0.14)
        }
        let trackCol = rgba(164.0, 186.0, 214.0, (0.13 + 0.05 * anim.afterglow) * hudAlpha)
        let segCol = lit > 0.02 ? mixColor(trackCol, withAlpha(activeCol, hudAlpha), lit) : trackCol

        let segP = DashPath()
        segP.moveTo(xLeft + slant, bladeY - bladeH * 0.5)
        segP.lineTo(xRight + slant, bladeY - bladeH * 0.5)
        segP.lineTo(xRight, bladeY + bladeH * 0.5)
        segP.lineTo(xLeft, bladeY + bladeH * 0.5)
        segP.close()
        canvas.fillPath(path: segP, color: segCol)
    }

    canvas.drawLine(
        x1: zeroX + slant * 0.5,
        y1: bladeY - bladeH * 0.82,
        x2: zeroX,
        y2: bladeY + bladeH * 0.82,
        color: rgba(255.0, 255.0, 255.0, 0.70 * hudAlpha),
        width: mLine(m, 1.8),
        cap: DashLineCap.round
    )

    if holdF > 0.04 {
        let holdX = driveStartX + driveAvailW * holdF
        canvas.drawRadialGlow(
            cx: holdX + slant * 0.5,
            cy: bladeY,
            radius: mPx(m, 12.0),
            innerColor: withAlpha(dom.platinumCore, 0.45 * hudAlpha),
            outerColor: withAlpha(dom.primary, 0.0)
        )
        canvas.drawLine(
            x1: holdX + slant,
            y1: bladeY - bladeH * 0.80,
            x2: holdX,
            y2: bladeY + bladeH * 0.80,
            color: rgba(255.0, 255.0, 255.0, 0.92 * hudAlpha),
            width: mLine(m, 2.2),
            cap: DashLineCap.round
        )
    }
}

private func drawGearShiftLowerDeck(
    canvas: DashCanvas,
    ctx: DashThemeContext,
    stage: ResponsiveStage,
    dom: GearDomainTheme,
    pal: DashThemePalette,
    hudAlpha: Double
) {
    if hudAlpha < 0.01 {
        return
    }
    let leftR = stage.lowerLeftSlot.rect
    let rightR = stage.lowerRightSlot.rect
    let m = ctx.metrics
    let s = ctx.s
    let bat = ctx.battery

    // Subtle hairline horizon divider
    let divY = dMin(leftR.minY, rightR.minY) - mHy(m, 2.0)
    canvas.fillLinearGradient(
        rect: DashRect(x: leftR.minX, y: divY, width: rightR.maxX - leftR.minX, height: mLine(m, 1.4)),
        x1: leftR.minX, y1: divY, x2: rightR.maxX, y2: divY,
        colors: [
            withAlpha(dom.primary, 0.0),
            withAlpha(dom.primary, 0.28 * hudAlpha),
            withAlpha(dom.secondary, 0.28 * hudAlpha),
            withAlpha(dom.secondary, 0.0)
        ],
        locations: [0.0, 0.22, 0.78, 1.0]
    )

    let row1Y = leftR.minY + leftR.height * 0.30
    let row2Y = leftR.minY + leftR.height * 0.76
    let mainPt = mSp(m, 19.0)
    let subPt = mSp(m, 13.0)

    // --- LOWER LEFT: Mandatory Clock + Trip Distance + Priority Frameless TPMS ---
    let clockText = snapshotClockText(s)
    let tripKm = fmt1(dMax(0.0, s.displayedTripDistanceKm))
    canvas.drawText(
        text: clockText,
        x: leftR.minX,
        y: row1Y,
        size: mainPt,
        weight: DashFontWeight.heavy,
        color: withAlpha(pal.textPrimary, hudAlpha),
        align: DashTextAlign.left,
        monoDigits: true
    )

    let tripX = leftR.minX + mainPt * 3.45
    canvas.drawText(
        text: "\(tripKm) km",
        x: tripX,
        y: row1Y,
        size: mSp(m, 18.0),
        weight: DashFontWeight.bold,
        color: withAlpha(pal.textSecondary, hudAlpha),
        align: DashTextAlign.left,
        monoDigits: true
    )

    if ctx.fx.gearMix > 0.05 && strLen(dom.key) > 0 {
        canvas.drawText(
            text: dom.englishTag,
            x: leftR.maxX,
            y: row1Y,
            size: subPt,
            weight: DashFontWeight.heavy,
            color: withAlpha(dom.primary, 0.90 * ctx.fx.gearMix * hudAlpha),
            align: DashTextAlign.right
        )
    } else {
        canvas.drawText(
            text: "极速 \(fmt1(dMax(0.0, s.maxSpeedKmh)))",
            x: leftR.maxX,
            y: row1Y,
            size: subPt,
            weight: DashFontWeight.bold,
            color: withAlpha(pal.textSecondary, hudAlpha),
            align: DashTextAlign.right,
            monoDigits: true
        )
    }

    if hasPriorityTirePressure(ctx) && hudAlpha > 0.35 {
        let tpH = dMin(mHy(m, 25.0), leftR.height * 0.44)
        let tpRect = DashRect(
            x: leftR.minX,
            y: leftR.maxY - tpH,
            width: leftR.width,
            height: tpH
        )
        drawTirePressureWidget(canvas: canvas, rect: tpRect, ctx: ctx, pal: pal, showFrame: false)
    } else if !hasPriorityTirePressure(ctx) {
        let maxStr = fmt1(dMax(0.0, s.maxSpeedKmh))
        let avgStr = fmt1(dMax(0.0, s.avgSpeedKmh))
        canvas.drawText(
            text: "极速 \(maxStr)  ·  均速 \(avgStr) km/h",
            x: leftR.minX,
            y: row2Y,
            size: subPt,
            weight: DashFontWeight.bold,
            color: withAlpha(pal.textMuted, hudAlpha),
            align: DashTextAlign.left,
            monoDigits: true
        )
    }

    // --- LOWER RIGHT: Vehicle Battery + Mandatory Live Voltage + Range (or GPS Compass + Sparkline) ---
    if bat.hasData {
        let batCol: DashColor
        if let pct = bat.percent {
            batCol = pct <= 15 ? pal.accentDanger : (pct <= 28 ? pal.accentWarn : pal.accentRegen)
        } else {
            batCol = dom.primary
        }

        let primaryBatText: String
        if bat.percent != nil {
            primaryBatText = "\(bat.tag) \(bat.percentText)"
        } else {
            if let vt = bat.voltageText {
                primaryBatText = "电压 \(vt)"
            } else {
                primaryBatText = "电量 --"
            }
        }
        canvas.drawText(
            text: primaryBatText,
            x: rightR.minX,
            y: row1Y,
            size: mSp(m, 18.5),
            weight: DashFontWeight.heavy,
            color: withAlpha(batCol, hudAlpha),
            align: DashTextAlign.left,
            monoDigits: true
        )

        if let vt = bat.voltageText {
            if bat.percent != nil {
                let rightMeta: String
                if let rng = s.vehicleRangeKm {
                    rightMeta = "\(vt)  ·  \(fmt0(dMax(0.0, rng)))km"
                } else {
                    rightMeta = vt
                }
                canvas.drawText(
                    text: rightMeta,
                    x: rightR.maxX,
                    y: row1Y,
                    size: mSp(m, 17.5),
                    weight: DashFontWeight.bold,
                    color: withAlpha(dom.platinumCore, hudAlpha),
                    align: DashTextAlign.right,
                    monoDigits: true
                )
            } else {
                if let rng = s.vehicleRangeKm {
                    canvas.drawText(
                        text: "续航 \(fmt1(dMax(0.0, rng))) km",
                        x: rightR.maxX,
                        y: row1Y,
                        size: mSp(m, 16.5),
                        weight: DashFontWeight.bold,
                        color: withAlpha(pal.textSecondary, hudAlpha),
                        align: DashTextAlign.right,
                        monoDigits: true
                    )
                }
            }
        } else {
            if let rng = s.vehicleRangeKm {
                canvas.drawText(
                    text: "续航 \(fmt1(dMax(0.0, rng))) km",
                    x: rightR.maxX,
                    y: row1Y,
                    size: mSp(m, 17.0),
                    weight: DashFontWeight.bold,
                    color: withAlpha(pal.textSecondary, hudAlpha),
                    align: DashTextAlign.right,
                    monoDigits: true
                )
            }
        }

        let barY = row2Y
        let barW = rightR.width
        let lineW = mLine(m, 3.2)
        canvas.drawLine(
            x1: rightR.minX, y1: barY,
            x2: rightR.maxX, y2: barY,
            color: rgba(164.0, 186.0, 214.0, 0.14 * hudAlpha),
            width: lineW,
            cap: DashLineCap.round
        )
        let fillW = barW * dClamp(ctx.fx.batFrac, 0.0, 1.0)
        if fillW > 2.0 {
            let tipX = rightR.minX + fillW
            canvas.drawLine(
                x1: rightR.minX, y1: barY,
                x2: tipX, y2: barY,
                color: withAlpha(batCol, hudAlpha),
                width: lineW,
                cap: DashLineCap.round
            )
            canvas.fillCircle(cx: tipX, cy: barY, radius: mPx(m, 2.6), color: rgba(255.0, 255.0, 255.0, 0.92 * hudAlpha))
        }
    } else {
        let deg = iMax(0, roundInt(s.headingDegrees)) % 360
        canvas.drawText(
            text: "\(s.compassLabel) \(fmtDeg3(toDouble(deg)))°",
            x: rightR.minX,
            y: row1Y,
            size: mSp(m, 18.0),
            weight: DashFontWeight.heavy,
            color: withAlpha(pal.textPrimary, hudAlpha),
            align: DashTextAlign.left,
            monoDigits: true
        )
        let src = sourceIndicator(s: s, darkStyle: true)
        canvas.drawText(
            text: src.label,
            x: rightR.maxX,
            y: row1Y,
            size: subPt,
            weight: DashFontWeight.bold,
            color: withAlpha(src.color, hudAlpha),
            align: DashTextAlign.right,
            monoDigits: true
        )

        let hist = s.speedHistory
        let hCount = hist.count
        let maxS = dMax(25.0, s.maxScaleKmh)
        let waveTop = row2Y - dMin(mHy(m, 8.0), rightR.height * 0.16)
        let waveBot = row2Y + dMin(mHy(m, 5.0), rightR.height * 0.10)
        let waveH = dMax(6.0, waveBot - waveTop)
        canvas.drawLine(
            x1: rightR.minX, y1: waveBot,
            x2: rightR.maxX, y2: waveBot,
            color: rgba(164.0, 186.0, 214.0, 0.14 * hudAlpha),
            width: mLine(m, 1.4),
            cap: DashLineCap.round
        )
        if hCount >= 2 {
            let ribbon = DashPath()
            var lastX = rightR.minX
            var lastY = waveBot
            for idx in 0..<hCount {
                let u = toDouble(idx) / toDouble(hCount - 1)
                let px = rightR.minX + rightR.width * u
                let py = waveBot - waveH * dClamp(hist[idx] / maxS, 0.0, 1.0)
                if idx == 0 {
                    ribbon.moveTo(px, py)
                } else {
                    ribbon.lineTo(px, py)
                }
                lastX = px
                lastY = py
            }
            canvas.strokePath(
                path: ribbon,
                color: withAlpha(dom.primary, 0.80 * hudAlpha),
                lineWidth: mLine(m, 2.0),
                cap: DashLineCap.round,
                join: DashLineJoin.round,
                dash: nil
            )
            canvas.fillCircle(cx: lastX, cy: lastY, radius: mPx(m, 2.4), color: withAlpha(dom.platinumCore, hudAlpha))
        }
    }
}

// MARK: - Pass 3a: Unclipped Architectural Liquid-Light Curtain & Optical Flare (Pure Vector FX, ZERO Text)

private func drawSlantedCurtainWavefront(
    canvas: DashCanvas,
    edgeCenterX: Double,
    slantDx: Double,
    height: Double,
    isRightSide: Bool,
    trailWidth: Double,
    fade: Double,
    m: DashScaleMetrics,
    dom: GearDomainTheme
) {
    let dir = isRightSide ? 1.0 : -1.0
    let topEdgeX = edgeCenterX + slantDx
    let botEdgeX = edgeCenterX - slantDx

    // Exact unit normal perpendicular to slanted edge vector (-0.25*h, +h): (nx=0.97014, ny=0.24254)
    // Guarantees the volumetric gradient fades cleanly to 0.0 along the entire trailing slanted edge!
    let perpW = trailWidth * 0.97014
    let gradX2 = edgeCenterX - dir * perpW * 0.97014
    let gradY2 = height * 0.5 - dir * perpW * 0.24254

    // Silky volumetric feathered light-sheet trailing inward from the sweeping curtain edge
    let sheet = DashPath()
    sheet.moveTo(topEdgeX, -4.0)
    sheet.lineTo(topEdgeX - dir * trailWidth, -4.0)
    sheet.lineTo(botEdgeX - dir * trailWidth, height + 4.0)
    sheet.lineTo(botEdgeX, height + 4.0)
    sheet.close()

    let minBoxX = dMin(dMin(topEdgeX, botEdgeX), dMin(topEdgeX - dir * trailWidth, botEdgeX - dir * trailWidth))
    let maxBoxX = dMax(dMax(topEdgeX, botEdgeX), dMax(topEdgeX - dir * trailWidth, botEdgeX - dir * trailWidth))

    canvas.save()
    canvas.clipPath(path: sheet, evenOdd: false)
    canvas.fillLinearGradient(
        rect: DashRect(x: minBoxX - 4.0, y: 0.0, width: dMax(8.0, maxBoxX - minBoxX + 8.0), height: height),
        x1: edgeCenterX, y1: height * 0.5,
        x2: gradX2, y2: gradY2,
        colors: [
            withAlpha(dom.primary, 0.42 * fade),
            withAlpha(dom.secondary, 0.15 * fade),
            withAlpha(dom.primary, 0.0)
        ],
        locations: [0.0, 0.40, 1.0]
    )
    canvas.restore()

    // Soft outer atmospheric edge bloom (feathers strictly along the normal vector, zero hard outer border!)
    let leadBloom = DashPath()
    let leadW = mWx(m, 22.0)
    let leadPerp = leadW * 0.97014
    leadBloom.moveTo(topEdgeX, -4.0)
    leadBloom.lineTo(topEdgeX + dir * leadW, -4.0)
    leadBloom.lineTo(botEdgeX + dir * leadW, height + 4.0)
    leadBloom.lineTo(botEdgeX, height + 4.0)
    leadBloom.close()

    let minLeadX = dMin(dMin(topEdgeX, botEdgeX), dMin(topEdgeX + dir * leadW, botEdgeX + dir * leadW))
    let maxLeadX = dMax(dMax(topEdgeX, botEdgeX), dMax(topEdgeX + dir * leadW, botEdgeX + dir * leadW))
    canvas.save()
    canvas.clipPath(path: leadBloom, evenOdd: false)
    canvas.fillLinearGradient(
        rect: DashRect(x: minLeadX - 4.0, y: 0.0, width: dMax(8.0, maxLeadX - minLeadX + 8.0), height: height),
        x1: edgeCenterX, y1: height * 0.5,
        x2: edgeCenterX + dir * leadPerp * 0.97014, y2: height * 0.5 + dir * leadPerp * 0.24254,
        colors: [
            withAlpha(dom.primary, 0.26 * fade),
            withAlpha(dom.primary, 0.0)
        ],
        locations: [0.0, 1.0]
    )
    canvas.restore()

    // Razor-sharp optical specular leading filament
    canvas.drawLine(
        x1: topEdgeX, y1: -4.0,
        x2: botEdgeX, y2: height + 4.0,
        color: withAlpha(dom.primary, 0.55 * fade),
        width: mLine(m, 5.2),
        cap: DashLineCap.butt
    )
    canvas.drawLine(
        x1: topEdgeX, y1: -4.0,
        x2: botEdgeX, y2: height + 4.0,
        color: withAlpha(dom.platinumCore, 0.92 * fade),
        width: mLine(m, 1.8),
        cap: DashLineCap.butt
    )
}

private func drawGearShiftCinemaBackdropFX(
    canvas: DashCanvas,
    ctx: DashThemeContext,
    nextDom: GearDomainTheme,
    anim: GearShiftAnim
) {
    guard anim.isShifting else { return }
    let sp = ctx.screen
    let m = ctx.metrics
    let w = sp.width
    let h = sp.height
    let cx = anim.shiftCx
    let cy = anim.shiftCy
    let ha = anim.heroAlpha

    // 1. Deep silky volumetric backlight centered strictly at (W/2, H/2) — unclipped, zero rectangular edges!
    if ha > 0.01 {
        let hazeR = dMin(w, h) * 0.68
        canvas.drawRadialGlow(
            cx: cx,
            cy: cy,
            radius: hazeR,
            innerColor: withAlpha(nextDom.primary, 0.36 * ha),
            outerColor: withAlpha(nextDom.primary, 0.0)
        )
        canvas.drawRadialGlow(
            cx: cx,
            cy: cy,
            radius: hazeR * 0.44,
            innerColor: withAlpha(nextDom.secondary, 0.24 * ha),
            outerColor: withAlpha(nextDom.secondary, 0.0)
        )

        // Precision architectural horizontal datum hairlines symmetrically framing the dead-center composition
        let datumReveal = gsEaseOutQuart(dClamp(anim.elapsed / 0.24, 0.0, 1.0))
        let datumHalfW = mWx(m, 148.0) * datumReveal
        let topDatumY = cy - mHy(m, 108.0)
        let botDatumY = cy + mHy(m, 108.0)
        if datumHalfW > 6.0 {
            let lineH = mLine(m, 1.4)
            canvas.fillLinearGradient(
                rect: DashRect(x: cx - datumHalfW, y: topDatumY - lineH * 0.5, width: datumHalfW * 2.0, height: lineH),
                x1: cx - datumHalfW, y1: topDatumY, x2: cx + datumHalfW, y2: topDatumY,
                colors: [
                    withAlpha(nextDom.primary, 0.0),
                    withAlpha(nextDom.primary, 0.55 * ha),
                    withAlpha(nextDom.platinumCore, 0.72 * ha),
                    withAlpha(nextDom.primary, 0.55 * ha),
                    withAlpha(nextDom.primary, 0.0)
                ],
                locations: [0.0, 0.24, 0.50, 0.76, 1.0]
            )
            canvas.fillLinearGradient(
                rect: DashRect(x: cx - datumHalfW, y: botDatumY - lineH * 0.5, width: datumHalfW * 2.0, height: lineH),
                x1: cx - datumHalfW, y1: botDatumY, x2: cx + datumHalfW, y2: botDatumY,
                colors: [
                    withAlpha(nextDom.secondary, 0.0),
                    withAlpha(nextDom.secondary, 0.55 * ha),
                    withAlpha(nextDom.platinumCore, 0.72 * ha),
                    withAlpha(nextDom.secondary, 0.55 * ha),
                    withAlpha(nextDom.secondary, 0.0)
                ],
                locations: [0.0, 0.24, 0.50, 0.76, 1.0]
            )
        }
    }

    // 2. Silky anamorphic horizontal optical lens flare at shift ignition (ultra-fine cinema aesthetic)
    if anim.flareAlpha > 0.01 {
        let fa = anim.flareAlpha
        let flareHalfW = w * (0.28 + 0.26 * gsEaseOutCubic(dClamp(anim.elapsed / 0.16, 0.0, 1.0)))
        let flareHalfH = mHy(m, 18.0) * fa
        canvas.fillLinearGradient(
            rect: DashRect(x: cx - flareHalfW, y: cy - flareHalfH, width: flareHalfW * 2.0, height: dMax(2.0, flareHalfH * 2.0)),
            x1: cx, y1: cy - flareHalfH, x2: cx, y2: cy + flareHalfH,
            colors: [
                withAlpha(nextDom.primary, 0.0),
                withAlpha(nextDom.primary, 0.36 * fa),
                withAlpha(nextDom.platinumCore, 0.65 * fa),
                withAlpha(nextDom.primary, 0.36 * fa),
                withAlpha(nextDom.primary, 0.0)
            ],
            locations: [0.0, 0.36, 0.50, 0.64, 1.0]
        )
        let coreLineH = mLine(m, 1.8)
        canvas.fillLinearGradient(
            rect: DashRect(x: cx - flareHalfW, y: cy - coreLineH * 0.5, width: flareHalfW * 2.0, height: coreLineH),
            x1: cx - flareHalfW, y1: cy, x2: cx + flareHalfW, y2: cy,
            colors: [
                rgba(255.0, 255.0, 255.0, 0.0),
                withAlpha(nextDom.platinumCore, 0.85 * fa),
                rgba(255.0, 255.0, 255.0, 0.96 * fa),
                withAlpha(nextDom.platinumCore, 0.85 * fa),
                rgba(255.0, 255.0, 255.0, 0.0)
            ],
            locations: [0.0, 0.30, 0.50, 0.70, 1.0]
        )
    }

    // 3. Dual slanted (-14°) volumetric liquid-light curtain wavefronts sweeping symmetrically to both edges!
    if anim.curtainFade > 0.01 && anim.curtainFrac < 0.996 {
        let slantDx = h * 0.125
        let maxHalfSpan = w * 0.5 + slantDx + 16.0
        let halfSpan = dMax(2.0, anim.curtainFrac * maxHalfSpan)
        let trailW = mWx(m, 92.0) * (0.65 + 0.35 * anim.curtainFrac)

        drawSlantedCurtainWavefront(
            canvas: canvas,
            edgeCenterX: cx - halfSpan,
            slantDx: slantDx,
            height: h,
            isRightSide: false,
            trailWidth: trailW,
            fade: anim.curtainFade,
            m: m,
            dom: nextDom
        )
        drawSlantedCurtainWavefront(
            canvas: canvas,
            edgeCenterX: cx + halfSpan,
            slantDx: slantDx,
            height: h,
            isRightSide: true,
            trailWidth: trailW,
            fade: anim.curtainFade,
            m: m,
            dom: nextDom
        )
    }

    // 4. Refined cabin ambient edge strip bloom as the new color locks onto the full display
    if anim.edgeBloom > 0.01 {
        let eb = anim.edgeBloom
        let sideW = mWx(m, 64.0)
        canvas.fillLinearGradient(
            rect: DashRect(x: 0.0, y: 0.0, width: sideW, height: h),
            x1: 0.0, y1: h * 0.5, x2: sideW, y2: h * 0.5,
            colors: [withAlpha(nextDom.primary, 0.48 * eb), withAlpha(nextDom.primary, 0.0)],
            locations: [0.0, 1.0]
        )
        canvas.fillLinearGradient(
            rect: DashRect(x: w - sideW, y: 0.0, width: sideW, height: h),
            x1: w, y1: h * 0.5, x2: w - sideW, y2: h * 0.5,
            colors: [withAlpha(nextDom.secondary, 0.48 * eb), withAlpha(nextDom.secondary, 0.0)],
            locations: [0.0, 1.0]
        )
    }
}

// MARK: - Pass 3b: Clipped Optically Centered Monolithic Gear & Typographic Echoes (Inside clipOutKeepouts)

private func drawMonolithicCenteredGearTypography(
    canvas: DashCanvas,
    ctx: DashThemeContext,
    nextDom: GearDomainTheme,
    anim: GearShiftAnim
) {
    guard anim.isShifting && anim.heroAlpha > 0.01 else { return }
    let sp = ctx.screen
    let m = ctx.metrics
    let ha = anim.heroAlpha
    let sc = anim.heroScale
    let cx = anim.shiftCx
    let cy = anim.shiftCy

    let isWideGlyph = strLen(anim.activeLabel) >= 2
    let baseGlyphPt = isWideGlyph ? 182.0 : 228.0
    let maxH = sp.height * (isWideGlyph ? 0.40 : 0.49)
    let glyphPt = dMin(mSp(m, baseGlyphPt), maxH) * sc

    // 1. Expanding concentric hollow-outline typographic light echoes (upright skew=0 -> 100% concentric!)
    if anim.echo2Alpha > 0.01 {
        let e2Scale = 1.0 + 0.44 * anim.echo2Frac
        canvas.drawText(
            text: anim.activeLabel,
            x: cx,
            y: cy,
            size: glyphPt * e2Scale,
            weight: DashFontWeight.heavy,
            color: rgba(0.0, 0.0, 0.0, 0.0),
            align: DashTextAlign.center,
            monoDigits: true,
            glowColor: withAlpha(nextDom.secondary, anim.echo2Alpha * 0.60),
            skew: 0.0,
            kern: isWideGlyph ? -3.0 : 0.0,
            strokeColor: withAlpha(nextDom.secondary, anim.echo2Alpha),
            strokeWidthPercent: 0.9
        )
    }
    if anim.echo1Alpha > 0.01 {
        let e1Scale = 1.0 + 0.28 * anim.echo1Frac
        canvas.drawText(
            text: anim.activeLabel,
            x: cx,
            y: cy,
            size: glyphPt * e1Scale,
            weight: DashFontWeight.heavy,
            color: rgba(0.0, 0.0, 0.0, 0.0),
            align: DashTextAlign.center,
            monoDigits: true,
            glowColor: withAlpha(nextDom.primary, anim.echo1Alpha * 0.68),
            skew: 0.0,
            kern: isWideGlyph ? -3.0 : 0.0,
            strokeColor: withAlpha(nextDom.platinumCore, anim.echo1Alpha),
            strokeWidthPercent: 1.2
        )
    }

    // 2. MONOLITHIC BACKLIT TITANIUM-WHITE GIANT GEAR LETTER (exact physical center y = H/2!)
    let tintedMetallic = lightenColor(nextDom.primary, 0.48)
    canvas.drawGradientText(
        text: anim.activeLabel,
        x: cx,
        y: cy,
        size: glyphPt,
        colors: [
            rgba(255.0, 255.0, 255.0, ha),
            rgba(250.0, 252.0, 255.0, ha),
            withAlpha(tintedMetallic, ha)
        ],
        glowColor: withAlpha(nextDom.primary, 0.68 * ha),
        skew: 0.0,
        align: DashTextAlign.center,
        kern: isWideGlyph ? -3.0 : 0.0,
        horizontal: false
    )

    // 3. Symmetric Top Breadcrumb (cy - 130px) — understated luxury shift trail
    if strLen(anim.prevLabel) > 0 && anim.prevLabel != anim.activeLabel {
        let arrow = anim.shiftDir < 0 ? "▾" : "▸"
        let trailY = cy - mHy(m, 130.0)
        canvas.drawText(
            text: "\(anim.prevLabel)   \(arrow)   \(anim.activeLabel)",
            x: cx,
            y: trailY,
            size: mSp(m, 16.0),
            weight: DashFontWeight.bold,
            color: withAlpha(nextDom.platinumCore, 0.86 * ha),
            align: DashTextAlign.center,
            monoDigits: true,
            glowColor: withAlpha(nextDom.primary, 0.40 * ha)
        )
    }

    // 4. Symmetric Bottom Mode Title (cy + 132px English wide-tracked + cy + 158px Chinese caption)
    let engY = cy + mHy(m, 132.0)
    canvas.drawText(
        text: nextDom.spacedEnglish,
        x: cx,
        y: engY,
        size: mSp(m, 17.5),
        weight: DashFontWeight.heavy,
        color: withAlpha(nextDom.primary, 0.96 * ha),
        align: DashTextAlign.center,
        glowColor: withAlpha(nextDom.primary, 0.45 * ha)
    )
    let cnY = cy + mHy(m, 158.0)
    canvas.drawText(
        text: nextDom.chineseTag,
        x: cx,
        y: cnY,
        size: mSp(m, 13.5),
        weight: DashFontWeight.semibold,
        color: withAlpha(rgba(218.0, 228.0, 240.0), 0.76 * ha),
        align: DashTextAlign.center
    )
}

// MARK: - Registered Theme Entry

public func drawGearShiftTheme(
    canvas: DashCanvas,
    powerFX: PowerFXState,
    reactiveFX: ReactiveThemeState,
    s: TelemetrySnapshot
) {
    let ctx = beginReactiveThemeFrame(
        themeKey: "gearshift",
        canvas: canvas,
        state: reactiveFX,
        powerFX: powerFX,
        s: s
    )
    let stage = resolveResponsiveStage(ctx: ctx, policy: UpperLayoutPolicy.expandHeroWhenNoNav)
    let anim = buildGearShiftAnim(ctx: ctx)

    let activeGearLabel = ctx.fx.gearMix > 0.01 ? anim.activeLabel : ""
    let nextDom = resolveGearDomain(label: activeGearLabel)
    let prevDom = anim.isShifting ? resolveGearDomain(label: anim.prevLabel) : nextDom
    let hudDom = anim.isShifting ? blendGearDomain(prevDom, nextDom, anim.hudColorMix) : nextDom
    let pal = makeGearShiftPalette(dom: hudDom)

    // Pass 1 (Spec v3.4): Unclipped full-screen luxury atmosphere + dual slanted liquid-light curtain color wipe
    drawFullScreenGearBackdropPass(
        canvas: canvas,
        ctx: ctx,
        prevDom: prevDom,
        nextDom: nextDom,
        anim: anim
    )

    // Pass 2 (Spec v3.4): Clipped HUD readouts (cleanly fades out during peak shift takeover so ZERO ghost clutter!)
    if anim.hudAlpha > 0.01 {
        canvas.save()
        canvas.clipOutKeepouts()

        if anim.hudAlpha > 0.20 {
            drawNavViewportWidget(
                canvas: canvas,
                slot: stage.navSlot,
                slideOffsetX: stage.navSlideOffsetX,
                ctx: ctx,
                pal: pal,
                frameStyle: NavFrameStyle.seamlessVignette
            )
        }

        drawGearShiftHeroCluster(
            canvas: canvas,
            ctx: ctx,
            stage: stage,
            dom: hudDom,
            pal: pal,
            anim: anim,
            hudAlpha: anim.hudAlpha
        )

        drawGearShiftLoadBlade(
            canvas: canvas,
            ctx: ctx,
            stage: stage,
            dom: hudDom,
            pal: pal,
            anim: anim,
            hudAlpha: anim.hudAlpha
        )

        drawGearShiftLowerDeck(
            canvas: canvas,
            ctx: ctx,
            stage: stage,
            dom: hudDom,
            pal: pal,
            hudAlpha: anim.hudAlpha
        )

        canvas.restore()
    }

    // Pass 3a (Unclipped full-screen pure vector FX — ZERO text): backlight haze + datum lines + optical flare + slanted curtains
    if anim.isShifting {
        drawGearShiftCinemaBackdropFX(
            canvas: canvas,
            ctx: ctx,
            nextDom: nextDom,
            anim: anim
        )

        // Pass 3b (Clipped): Dead-center monolithic titanium gear + expanding hollow-outline typographic echoes
        canvas.save()
        canvas.clipOutKeepouts()
        drawMonolithicCenteredGearTypography(
            canvas: canvas,
            ctx: ctx,
            nextDom: nextDom,
            anim: anim
        )
        canvas.restore()
    }
}
