// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// @ninebot-theme
// id: blade
// swiftCase: bladeSport
// kotlinCase: BLADE_SPORT
// tier: official
// order: 60
// name: 锋线竞速
// shortTag: 折线功率条
// subtitle: 折线功率条 · 超大斜体车速 · 橙黑运动风
// description: 橙黑锋锐折线运动风格：超大斜体主车速搭配折线形功率/纵向 G 推进带与动能回收槽，右侧无框直显实时功率、峰值功率与骑行统计，支持导航视口动态让位。
// author: @Fancy
// authorUrl: https://github.com/zyfzsi
// appearance: dark
// brands: all
// screens: all
// tags: racing
// entry: drawBladeSportTheme
// reactive: true
// navigation: true
// mapBackdrop: true
// continuousDynamic: false
// customWallpaper: true

// MARK: - 锋线竞速 (Blade Sport) — Multi-Screen & Pluggable Reactive Theme (Spec v3.1)
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.

private struct BladeStation {
    let u: Double
    let tx: Double
    let ty: Double
    let bx: Double
    let by: Double
}

private struct BladeCut {
    let tx: Double
    let ty: Double
    let bx: Double
    let by: Double
}

private let BLADE_RED_START = 0.85
private let BLADE_ORANGE = DashColor(r: 255.0, g: 163.0, b: 26.0, a: 1.0)
private let BLADE_ORANGE_HI = DashColor(r: 255.0, g: 198.0, b: 76.0, a: 1.0)
private let BLADE_RED = DashColor(r: 255.0, g: 50.0, b: 38.0, a: 1.0)
private let BLADE_RED_HI = DashColor(r: 255.0, g: 104.0, b: 76.0, a: 1.0)
private let BLADE_RED_DEEP = DashColor(r: 122.0, g: 12.0, b: 10.0, a: 1.0)
private let BLADE_TRACK = DashColor(r: 38.0, g: 38.0, b: 42.0, a: 1.0)
private let BLADE_WHITE = DashColor(r: 246.0, g: 246.0, b: 246.0, a: 1.0)
private let BLADE_GREY = DashColor(r: 172.0, g: 172.0, b: 180.0, a: 1.0)
private let BLADE_INK = DashColor(r: 16.0, g: 12.0, b: 6.0, a: 1.0)
private let BLADE_REGEN = DashColor(r: 64.0, g: 228.0, b: 164.0, a: 1.0)
private let BLADE_BRAKE = DashColor(r: 255.0, g: 96.0, b: 64.0, a: 1.0)

private func makeBladeThemePalette() -> DashThemePalette {
    return DashThemePalette(
        isDark: true,
        bgPrimary: rgba(0.0, 0.0, 0.0),
        surfaceFill: rgba(14.0, 14.0, 18.0, 0.92),
        surfaceStroke: rgba(255.0, 163.0, 26.0, 0.65),
        trackFill: BLADE_TRACK,
        textPrimary: BLADE_WHITE,
        textSecondary: rgba(214.0, 214.0, 220.0),
        textMuted: BLADE_GREY,
        accentPrimary: BLADE_ORANGE,
        accentSecondary: BLADE_ORANGE_HI,
        accentWarn: rgba(255.0, 206.0, 64.0),
        accentDanger: BLADE_RED,
        accentRegen: BLADE_REGEN
    )
}

/// Parametric broken-knee band stations scaled to `bandRect` (strictly clear of all keepouts).
private func bladeStationsForLayout(bandRect: DashRect, m: DashScaleMetrics) -> [BladeStation] {
    let xLeft = bandRect.minX + mWx(m, 46.0)
    let xRight = bandRect.maxX
    let span = dMax(120.0, xRight - xLeft)

    let lowTopY = bandRect.maxY - mHy(m, 52.0)
    let lowBotY = bandRect.maxY
    let highTopY = bandRect.minY + mHy(m, 6.0)
    let highBotY = highTopY + mHy(m, 26.0)
    let slantLow = mWx(m, 18.0)
    let slantHigh = mWx(m, 12.0)

    let k1x = xLeft + span * 0.288
    let k2x = xLeft + span * 0.312
    let k3x = xLeft + span * 0.493
    let k4x = xLeft + span * 0.578

    return [
        BladeStation(u: 0.0, tx: xLeft, ty: lowTopY, bx: xLeft + slantLow, by: lowBotY),
        BladeStation(u: 0.2803, tx: k1x, ty: lowTopY, bx: k1x + slantLow, by: lowBotY),
        BladeStation(u: 0.3167, tx: k2x, ty: lowTopY, bx: k2x + mWx(m, 38.0), by: lowBotY),
        BladeStation(u: 0.5315, tx: k3x, ty: highTopY, bx: k3x + mWx(m, 50.0), by: highBotY),
        BladeStation(u: 0.5912, tx: k4x, ty: highTopY, bx: k4x + mWx(m, 14.0), by: highBotY),
        BladeStation(u: 1.0, tx: xRight - slantHigh, ty: highTopY, bx: xRight, by: highBotY)
    ]
}

private func bladeCut(_ st: [BladeStation], _ u: Double) -> BladeCut {
    let uu = dClamp(u, 0.0, 1.0)
    var i = 0
    while i < st.count - 2 && uu > st[i + 1].u {
        i += 1
    }
    let a = st[i]
    let b = st[i + 1]
    let span = dMax(b.u - a.u, 0.0001)
    let k = dClamp((uu - a.u) / span, 0.0, 1.0)
    return BladeCut(
        tx: a.tx + (b.tx - a.tx) * k,
        ty: a.ty + (b.ty - a.ty) * k,
        bx: a.bx + (b.bx - a.bx) * k,
        by: a.by + (b.by - a.by) * k
    )
}

private func bladeBandPath(_ st: [BladeStation], _ u1: Double, _ u2: Double) -> DashPath {
    let p = DashPath()
    let c1 = bladeCut(st, u1)
    let c2 = bladeCut(st, u2)
    p.moveTo(c1.tx, c1.ty)
    for i in 0..<st.count {
        let s0 = st[i]
        if s0.u > u1 && s0.u < u2 {
            p.lineTo(s0.tx, s0.ty)
        }
    }
    p.lineTo(c2.tx, c2.ty)
    p.lineTo(c2.bx, c2.by)
    var j = st.count - 1
    while j >= 0 {
        let s1 = st[j]
        if s1.u > u1 && s1.u < u2 {
            p.lineTo(s1.bx, s1.by)
        }
        j -= 1
    }
    p.lineTo(c1.bx, c1.by)
    p.close()
    return p
}

private func bladeText(
    _ canvas: DashCanvas,
    _ text: String,
    _ x: Double,
    _ y: Double,
    _ size: Double,
    _ weight: DashFontWeight,
    _ color: DashColor,
    _ align: DashTextAlign,
    _ skew: Double
) {
    canvas.drawText(
        text: text, x: x, y: y, size: size, weight: weight,
        color: color, align: align, monoDigits: true, skew: skew
    )
}

private func bladeCutLine(_ canvas: DashCanvas, _ st: [BladeStation], _ u: Double, _ color: DashColor, _ width: Double) {
    let c = bladeCut(st, u)
    canvas.drawLine(x1: c.tx, y1: c.ty, x2: c.bx, y2: c.by, color: color, width: width, cap: DashLineCap.butt)
}

private func bladeFillBand(_ canvas: DashCanvas, _ bandRect: DashRect, _ path: DashPath, _ top: DashColor, _ bottom: DashColor) {
    canvas.save()
    canvas.clipPath(path: path)
    canvas.fillLinearGradient(
        rect: DashRect(x: bandRect.minX - 4.0, y: bandRect.minY - 4.0, width: bandRect.width + 8.0, height: bandRect.height + 8.0),
        x1: bandRect.midX, y1: bandRect.minY, x2: bandRect.midX, y2: bandRect.maxY,
        colors: [top, bottom], locations: nil
    )
    canvas.restore()
}

public func drawBladeSportTheme(
    canvas: DashCanvas,
    powerFX: PowerFXState,
    reactiveFX: ReactiveThemeState,
    s: TelemetrySnapshot
) {
    let ctx = beginReactiveThemeFrame(
        themeKey: "blade",
        canvas: canvas,
        state: reactiveFX,
        powerFX: powerFX,
        s: s
    )
    let pal = makeBladeThemePalette()
    let stage = resolveResponsiveStage(ctx: ctx, policy: UpperLayoutPolicy.expandHeroWhenNoNav)
    let m = ctx.metrics

    // Pure pitch-black base across full screen (or full-bleed custom static wallpaper + readability veil)
    let _ = drawThemeBackdrop(canvas: canvas, ctx: ctx, fallbackOuterColor: pal.bgPrimary)

    canvas.save()
    canvas.clipOutKeepouts()

    // 1. Pluggable Orange-Black Sport Navigation Viewport (auto-mounts when navigating, hides when idle!)
    drawNavViewportWidget(
        canvas: canvas,
        slot: stage.navSlot,
        slideOffsetX: stage.navSlideOffsetX,
        ctx: ctx,
        pal: pal,
        frameStyle: NavFrameStyle.sportBezel
    )

    // 2. Dynamically Reflowing Upper Cockpit (Header + Slanted Hero Speed + Power/G Readout)
    drawBladeDynamicUpperCockpit(canvas: canvas, stage: stage, ctx: ctx)

    // 3. Parametric Broken-Knee Band Region (auto-avoids bottom-left / bottom-right keepouts too!)
    let bandMinX = stage.lowerLeftSlot.rect.minX
    let bandMaxX = stage.lowerRightSlot.rect.maxX
    let bandMinY = stage.midLoadSlot.rect.minY
    let bandMaxY = stage.midLoadSlot.rect.maxY + mHy(m, 20.0)
    let bandRect = DashRect(x: bandMinX, y: bandMinY, width: dMax(120.0, bandMaxX - bandMinX), height: dMax(64.0, bandMaxY - bandMinY))

    drawBladeRideStatsOrTires(canvas: canvas, bandRect: bandRect, ctx: ctx, pal: pal)
    drawBladePowerBand(canvas: canvas, bandRect: bandRect, ctx: ctx)
    drawBladeBatteryOrHeadingBox(canvas: canvas, bandRect: bandRect, stage: stage, ctx: ctx)
    drawBladeFooter(canvas: canvas, stage: stage, ctx: ctx, pal: pal)

    canvas.restore()
}

private func drawBladeDynamicUpperCockpit(
    canvas: DashCanvas,
    stage: ResponsiveStage,
    ctx: DashThemeContext
) {
    let hero = stage.upperHeroSlot.rect
    let ease = stage.navMixEase
    let m = ctx.metrics
    let s = ctx.s
    let fx = ctx.fx

    // Top Header Bar: stretches across full `hero` width (contracts smoothly when Nav mounts!)
    let hdrY = hero.minY + mHy(m, 24.0)
    let divY = hero.minY + mHy(m, 50.0)
    bladeText(canvas, snapshotClockText(s), hero.minX + mWx(m, 6.0), hdrY, mSp(m, dLerp(30.0, 24.0, ease)), DashFontWeight.heavy, BLADE_WHITE, DashTextAlign.left, 0.0)

    let tripVal = fmt1(dMax(0.0, s.displayedTripDistanceKm))
    let unitX = hero.maxX - mWx(m, 22.0)
    let valRightX = unitX - mWx(m, 6.0)
    let lblX = valRightX - mPx(m, toDouble(strLen(tripVal)) * 16.5 + 36.0)
    if lblX > hero.minX + mWx(m, 88.0) {
        bladeText(canvas, "里程", lblX, hdrY + mHy(m, 2.0), mSp(m, 14.5), DashFontWeight.bold, BLADE_GREY, DashTextAlign.left, 0.0)
    }
    bladeText(canvas, tripVal, valRightX, hdrY, mSp(m, dLerp(28.0, 23.0, ease)), DashFontWeight.heavy, BLADE_WHITE, DashTextAlign.right, 0.0)
    bladeText(canvas, "km", unitX, hdrY + mHy(m, 3.0), mSp(m, 14.0), DashFontWeight.bold, BLADE_GREY, DashTextAlign.left, 0.0)

    canvas.fillLinearGradient(
        rect: DashRect(x: hero.minX, y: divY, width: hero.width, height: mLine(m, 2.5)),
        x1: hero.minX, y1: divY, x2: hero.maxX, y2: divY,
        colors: [withAlpha(BLADE_ORANGE, 0.0), withAlpha(BLADE_ORANGE, 0.95), withAlpha(BLADE_ORANGE, 0.0)],
        locations: [0.0, 0.60, 1.0]
    )

    // Slanted Hero Speed + Shared Power/G Readout inside `hero`
    let v = iMax(0, roundInt(s.speedKmh))
    let speedFontPt = dLerp(v >= 100 ? 136.0 : 154.0, v >= 100 ? 106.0 : 122.0, ease)
    let speedSz = mSp(m, speedFontPt)
    let speedRightX = hero.minX + hero.width * dLerp(0.57, 0.54, ease)
    let speedY = hero.minY + hero.height * 0.58

    bladeText(canvas, "\(v)", speedRightX, speedY, speedSz, DashFontWeight.heavy, BLADE_WHITE, DashTextAlign.right, 0.16)
    bladeText(canvas, "km/h", speedRightX + mWx(m, dLerp(28.0, 14.0, ease)), speedY - speedSz * 0.27, mSp(m, dLerp(18.0, 14.5, ease)), DashFontWeight.semibold, BLADE_GREY, DashTextAlign.left, 0.16)

    // Power (W) <-> Longitudinal G Readout + Peak positioned cleanly on the right side of `hero`
    let pm = dClamp(fx.powerMix, 0.0, 1.0)
    let gm = 1.0 - pm
    let redHot = dClamp((fx.loadOutFrac - 0.80) / 0.08, 0.0, 1.0)
    let regenK = dClamp(fx.loadRegenFrac * 4.0, 0.0, 1.0)
    let valueColor = mixColor(mixColor(BLADE_WHITE, BLADE_RED_HI, redHot), BLADE_REGEN, regenK)

    let pwrRightX = hero.maxX - mWx(m, 24.0)
    let pwrUnitX = pwrRightX + mWx(m, 6.0)
    let pwrLblX = hero.minX + hero.width * dLerp(0.73, 0.62, ease)
    let showInlineLabels = (pwrRightX - pwrLblX) > mWx(m, 92.0)
    let row1Y = hero.minY + hero.height * 0.76
    let row2Y = hero.minY + hero.height * 0.94
    let valSz = mSp(m, dLerp(31.0, 25.0, ease))
    let pkSz = mSp(m, dLerp(22.0, 18.5, ease))

    if pm > 0.01 {
        let w = s.vehiclePowerWatts ?? fx.lastValidPowerWatts
        let peakW = dMax(s.peakPowerWatts, dMax(0.0, w))
        if showInlineLabels {
            bladeText(canvas, "功率", pwrLblX, row1Y + mHy(m, 4.0), mSp(m, 14.0), DashFontWeight.bold, withAlpha(BLADE_GREY, pm), DashTextAlign.left, 0.0)
            bladeText(canvas, "峰值", pwrLblX, row2Y + mHy(m, 2.0), mSp(m, 13.5), DashFontWeight.bold, withAlpha(BLADE_GREY, pm), DashTextAlign.left, 0.0)
        }
        bladeText(canvas, "\(roundInt(w))", pwrRightX, row1Y, valSz, DashFontWeight.heavy, withAlpha(valueColor, pm), DashTextAlign.right, 0.12)
        bladeText(canvas, "W", pwrUnitX, row1Y + mHy(m, 5.0), mSp(m, 14.0), DashFontWeight.bold, withAlpha(BLADE_GREY, pm), DashTextAlign.left, 0.0)
        bladeText(canvas, "\(roundInt(peakW))", pwrRightX, row2Y, pkSz, DashFontWeight.heavy, withAlpha(BLADE_ORANGE, pm), DashTextAlign.right, 0.12)
        bladeText(canvas, "W", pwrUnitX, row2Y + mHy(m, 2.0), mSp(m, 12.5), DashFontWeight.bold, withAlpha(BLADE_GREY, pm), DashTextAlign.left, 0.0)
    }
    if gm > 0.01 {
        let g = s.longitudinalG
        let gText = dAbs(g) < 0.03 ? "0.00" : fmtSigned2(g)
        if showInlineLabels {
            bladeText(canvas, "加速", pwrLblX, row1Y + mHy(m, 4.0), mSp(m, 14.0), DashFontWeight.bold, withAlpha(BLADE_GREY, gm), DashTextAlign.left, 0.0)
            bladeText(canvas, "峰值", pwrLblX, row2Y + mHy(m, 2.0), mSp(m, 13.5), DashFontWeight.bold, withAlpha(BLADE_GREY, gm), DashTextAlign.left, 0.0)
        }
        bladeText(canvas, gText, pwrRightX, row1Y, valSz, DashFontWeight.heavy, withAlpha(valueColor, gm), DashTextAlign.right, 0.12)
        bladeText(canvas, "G", pwrUnitX, row1Y + mHy(m, 5.0), mSp(m, 14.0), DashFontWeight.bold, withAlpha(BLADE_GREY, gm), DashTextAlign.left, 0.0)
        bladeText(canvas, fmt2(fx.gPeak), pwrRightX, row2Y, pkSz, DashFontWeight.heavy, withAlpha(BLADE_ORANGE, gm), DashTextAlign.right, 0.12)
        bladeText(canvas, "G", pwrUnitX, row2Y + mHy(m, 2.0), mSp(m, 12.5), DashFontWeight.bold, withAlpha(BLADE_GREY, gm), DashTextAlign.left, 0.0)
    }
}

private func drawBladeRideStatsOrTires(
    canvas: DashCanvas,
    bandRect: DashRect,
    ctx: DashThemeContext,
    pal: DashThemePalette
) {
    let m = ctx.metrics
    let s = ctx.s
    let x0 = bandRect.minX
    let stripW = dMin(bandRect.width * 0.31, mWx(m, 248.0))
    let tm = dClamp(ctx.fx.tireMix, 0.0, 1.0)
    let sm = 1.0 - tm

    // Spec v3.2: Frameless sub-deck — Max Speed stays visible on top row while compact frameless TPMS replaces secondary orange strip!
    let topRowY = bandRect.minY + mHy(m, 14.0)
    let stripTop = bandRect.minY + mHy(m, 32.0)
    let stripBot = stripTop + mHy(m, 26.0)
    let valRight = x0 + stripW * 0.64

    if tm > 0.02 {
        bladeText(canvas, "极速", x0 + mWx(m, 4.0), topRowY, mSp(m, 13.5), DashFontWeight.bold, withAlpha(BLADE_GREY, tm), DashTextAlign.left, 0.0)
        bladeText(canvas, fmt1(dMax(0.0, s.maxSpeedKmh)), valRight, topRowY, mSp(m, 20.0), DashFontWeight.heavy, withAlpha(BLADE_ORANGE_HI, tm), DashTextAlign.right, 0.0)
        bladeText(canvas, "km/h", valRight + mWx(m, 5.0), topRowY + mHy(m, 2.0), mSp(m, 12.0), DashFontWeight.bold, withAlpha(BLADE_GREY, tm), DashTextAlign.left, 0.0)

        let tpRect = DashRect(
            x: x0 + mWx(m, 2.0),
            y: stripTop + mHy(m, 1.0),
            width: dMax(stripW, mWx(m, 214.0)),
            height: mHy(m, 24.0)
        )
        drawTirePressureWidget(canvas: canvas, rect: tpRect, ctx: ctx, pal: pal, showFrame: false)
    }

    if sm > 0.02 {
        bladeText(canvas, "均速", x0 + mWx(m, 8.0), topRowY, mSp(m, 14.5), DashFontWeight.bold, withAlpha(BLADE_GREY, sm), DashTextAlign.left, 0.0)
        bladeText(canvas, fmt1(dMax(0.0, s.avgSpeedKmh)), valRight, topRowY, mSp(m, 21.0), DashFontWeight.heavy, withAlpha(BLADE_WHITE, sm), DashTextAlign.right, 0.0)
        bladeText(canvas, "km/h", valRight + mWx(m, 5.0), topRowY + mHy(m, 2.0), mSp(m, 12.5), DashFontWeight.bold, withAlpha(BLADE_GREY, sm), DashTextAlign.left, 0.0)

        let strip = DashPath()
        strip.moveTo(x0, stripTop)
        strip.lineTo(x0 + stripW * 0.94, stripTop)
        strip.lineTo(x0 + stripW * 0.94 + mWx(m, 16.0), stripBot)
        strip.lineTo(x0, stripBot)
        strip.close()
        canvas.fillPath(path: strip, color: withAlpha(BLADE_ORANGE, sm))

        let midStripY = (stripTop + stripBot) * 0.5
        bladeText(canvas, "极速", x0 + mWx(m, 10.0), midStripY, mSp(m, 14.5), DashFontWeight.heavy, withAlpha(BLADE_INK, sm), DashTextAlign.left, 0.0)
        bladeText(canvas, fmt1(dMax(0.0, s.maxSpeedKmh)), valRight, midStripY, mSp(m, 21.0), DashFontWeight.heavy, withAlpha(BLADE_INK, sm), DashTextAlign.right, 0.0)
        bladeText(canvas, "km/h", valRight + mWx(m, 5.0), midStripY + mHy(m, 2.0), mSp(m, 12.5), DashFontWeight.heavy, withAlpha(BLADE_INK, sm), DashTextAlign.left, 0.0)
    }
}

private func drawBladeTickLabel(
    canvas: DashCanvas,
    st: [BladeStation],
    m: DashScaleMetrics,
    u: Double,
    text: String,
    alpha: Double
) {
    let c = bladeCut(st, u)
    let w = dClamp((u - 0.30) / 0.03, 0.0, 1.0) * (1.0 - dClamp((u - 0.515) / 0.03, 0.0, 1.0))
    let x = c.bx + mWx(m, 12.0) * w
    let y = c.by + mHy(m, 16.0) - mHy(m, 3.0) * w
    let redK = dClamp((u - (BLADE_RED_START - 0.01)) / 0.02, 0.0, 1.0)
    let color = mixColor(BLADE_WHITE, rgba(255.0, 76.0, 60.0), redK)
    bladeText(canvas, text, x, y, mSp(m, 16.5), DashFontWeight.heavy, withAlpha(color, alpha), DashTextAlign.center, 0.12)
}

private func drawBladePowerBand(
    canvas: DashCanvas,
    bandRect: DashRect,
    ctx: DashThemeContext
) {
    let m = ctx.metrics
    let fx = ctx.fx
    let st = bladeStationsForLayout(bandRect: bandRect, m: m)
    let pm = dClamp(fx.powerMix, 0.0, 1.0)
    let gm = 1.0 - pm
    let fill = dClamp(fx.loadOutFrac, 0.0, 1.0)
    let back = dClamp(fx.loadRegenFrac, 0.0, 1.0)
    let black = rgba(0.0, 0.0, 0.0)

    canvas.fillPath(path: bladeBandPath(st, 0.0, 1.0), color: BLADE_TRACK)
    let redHot = dClamp((fill - 0.80) / 0.06, 0.0, 1.0)
    let pulse = 0.5 + 0.5 * dSin(ctx.now * 2.0 * DASH_PI * 2.0)
    canvas.fillPath(path: bladeBandPath(st, BLADE_RED_START, 1.0), color: withAlpha(BLADE_RED_DEEP, 0.6 + 0.3 * redHot * pulse))

    if fill > 0.002 {
        bladeFillBand(canvas, bandRect, bladeBandPath(st, 0.0, dMin(fill, BLADE_RED_START)), BLADE_ORANGE_HI, BLADE_ORANGE)
        if fill > BLADE_RED_START {
            bladeFillBand(canvas, bandRect, bladeBandPath(st, BLADE_RED_START, fill), BLADE_RED_HI, BLADE_RED)
        }
    }

    let cutW = mLine(m, 2.8)
    if pm > 0.01 {
        let minorStep: Double
        if fx.scaleKW <= 0.85 {
            minorStep = 0.1
        } else if fx.scaleKW <= 1.75 {
            minorStep = 0.25
        } else if fx.scaleKW <= 4.5 {
            minorStep = 0.5
        } else if fx.scaleKW <= 10.5 {
            minorStep = 1.0
        } else if fx.scaleKW <= 20.5 {
            minorStep = 2.0
        } else {
            minorStep = 5.0
        }
        for k in 1..<40 {
            let u = toDouble(k) * minorStep / fx.scaleKW
            if u < 0.995 {
                bladeCutLine(canvas, st, u, withAlpha(black, 0.9 * pm), cutW)
            }
        }
    }
    if gm > 0.01 {
        for k in 1..<5 {
            bladeCutLine(canvas, st, toDouble(k) * 0.2, withAlpha(black, 0.9 * gm), cutW)
        }
    }

    if fill > 0.004 {
        bladeCutLine(canvas, st, fill, mixColor(rgba(255.0, 240.0, 200.0), rgba(255.0, 214.0, 204.0), redHot), cutW)
    }
    let holdU = fx.loadHoldFrac
    if holdU > fill + 0.018 && holdU <= 1.0 {
        bladeCutLine(canvas, st, holdU, withAlpha(BLADE_WHITE, 0.85), cutW)
    }

    let r0 = bladeCut(st, BLADE_RED_START)
    let r1 = bladeCut(st, 1.0)
    canvas.drawLine(x1: r0.tx, y1: r0.ty, x2: r1.tx, y2: r1.ty, color: BLADE_RED, width: mLine(m, 3.8), cap: DashLineCap.butt)

    // Slope accent rail + dashed white ramp cue
    let sKneeLow = bladeCut(st, 0.305)
    let sKneeHigh = bladeCut(st, 0.535)
    let railOffY = mHy(m, 5.5)
    let rail = DashPath()
    rail.moveTo(sKneeLow.tx - mWx(m, 26.0), sKneeLow.ty - railOffY)
    rail.lineTo(sKneeLow.tx, sKneeLow.ty - railOffY)
    rail.lineTo(sKneeHigh.tx, sKneeHigh.ty - railOffY)
    rail.lineTo(r0.tx - mWx(m, 6.0), r0.ty - railOffY)
    canvas.strokePath(path: rail, color: withAlpha(BLADE_GREY, 0.55), lineWidth: mLine(m, 2.0), cap: DashLineCap.butt, join: DashLineJoin.miter, dash: nil)

    let dashes = DashPath()
    dashes.moveTo(sKneeLow.tx + mWx(m, 3.0), sKneeLow.ty - railOffY * 0.8)
    dashes.lineTo(sKneeHigh.tx - mWx(m, 3.0), sKneeHigh.ty - railOffY * 0.8)
    canvas.strokePath(path: dashes, color: withAlpha(BLADE_WHITE, 0.90), lineWidth: mLine(m, 4.4), cap: DashLineCap.butt, join: DashLineJoin.miter, dash: [mPx(m, 14.0), mPx(m, 8.0)])

    // Regen / braking pocket left of zero
    let cZero = bladeCut(st, 0.0)
    let pocketW = mWx(m, 34.0)
    let pocketGap = mWx(m, 12.0)
    let pTopR = cZero.tx - pocketGap
    let pTopL = pTopR - pocketW
    let pBotR = cZero.bx - pocketGap
    let pBotL = pBotR - pocketW

    let pocket = DashPath()
    pocket.moveTo(pTopL, cZero.ty)
    pocket.lineTo(pTopR, cZero.ty)
    pocket.lineTo(pBotR, cZero.by)
    pocket.lineTo(pBotL, cZero.by)
    pocket.close()
    canvas.fillPath(path: pocket, color: BLADE_TRACK)

    if back > 0.01 {
        let k = 1.0 - back
        let pf = DashPath()
        pf.moveTo(pTopL + pocketW * k, cZero.ty)
        pf.lineTo(pTopR, cZero.ty)
        pf.lineTo(pBotR, cZero.by)
        pf.lineTo(pBotL + pocketW * k, cZero.by)
        pf.close()
        canvas.fillPath(path: pf, color: mixColor(BLADE_BRAKE, BLADE_REGEN, pm))
    }

    let pocketMidX = (pBotL + pBotR) * 0.5
    let pocketLblY = cZero.by + mHy(m, 16.0)
    if pm > 0.01 {
        let majorStep: Double
        let decimalTick: Bool
        if fx.scaleKW <= 0.85 {
            majorStep = 0.2
            decimalTick = true
        } else if fx.scaleKW <= 1.75 {
            majorStep = 0.5
            decimalTick = true
        } else if fx.scaleKW <= 8.5 {
            majorStep = 1.0
            decimalTick = false
        } else if fx.scaleKW <= 18.5 {
            majorStep = 2.0
            decimalTick = false
        } else {
            majorStep = 5.0
            decimalTick = false
        }
        for k in 0..<13 {
            let value = toDouble(k) * majorStep
            let u = value / fx.scaleKW
            if u <= 1.04 {
                let fade = u <= 1.0 ? 1.0 : dClamp(1.0 - (u - 1.0) / 0.04, 0.0, 1.0)
                let label: String
                if k == 0 {
                    label = "0"
                } else if decimalTick {
                    let whole = roundInt(value)
                    label = dAbs(value - toDouble(whole)) < 0.02 ? "\(whole)" : fmt1(value)
                } else {
                    label = "\(roundInt(value))"
                }
                drawBladeTickLabel(canvas: canvas, st: st, m: m, u: dMin(u, 1.0), text: label, alpha: pm * fade)
            }
        }
        bladeText(canvas, "回收", pocketMidX, pocketLblY, mSp(m, 12.5), DashFontWeight.bold, withAlpha(BLADE_GREY, pm), DashTextAlign.center, 0.0)
    }
    if gm > 0.01 {
        for k in 0..<6 {
            let label = k == 0 ? "0" : fmt1(toDouble(k) * 0.1)
            drawBladeTickLabel(canvas: canvas, st: st, m: m, u: toDouble(k) * 0.2, text: label, alpha: gm)
        }
        bladeText(canvas, "制动", pocketMidX, pocketLblY, mSp(m, 12.5), DashFontWeight.bold, withAlpha(BLADE_GREY, gm), DashTextAlign.center, 0.0)
    }
}

private func drawBladeBatteryOrHeadingBox(
    canvas: DashCanvas,
    bandRect: DashRect,
    stage: ResponsiveStage,
    ctx: DashThemeContext
) {
    let m = ctx.metrics
    let battery = ctx.battery
    let rightSlot = stage.lowerRightSlot.rect
    let boxW = mPx(m, 66.0)
    let boxH = mPx(m, 56.0)
    let box = DashRect(
        x: rightSlot.maxX - boxW - mWx(m, 8.0),
        y: dMin(rightSlot.maxY - boxH - mHy(m, 4.0), bandRect.minY + mHy(m, 64.0)),
        width: boxW,
        height: boxH
    )

    // Spec v3.2: Frameless battery/heading readout — crisp top accent bar instead of 4-sided white rounded box!
    canvas.drawLine(
        x1: box.minX + mWx(m, 6.0), y1: box.minY + mHy(m, 2.0),
        x2: box.maxX - mWx(m, 6.0), y2: box.minY + mHy(m, 2.0),
        color: BLADE_ORANGE, width: mLine(m, 2.6), cap: DashLineCap.butt
    )

    // Never leaks phone battery! Uses vehicle battery percent/voltage when present, else crossfades to Compass Heading.
    let hasBatPct = battery.percent != nil
    let bm = hasBatPct ? dClamp(ctx.fx.batteryMix, 0.0, 1.0) : 0.0
    let hm = 1.0 - bm

    if bm > 0.01 {
        if let pct = battery.percent {
            let low = dClamp((20.0 - toDouble(pct)) / 10.0, 0.0, 1.0)
            let numColor = mixColor(BLADE_WHITE, BLADE_RED_HI, low)
            bladeText(canvas, "\(pct)", box.midX, box.y + box.height * 0.40, mSp(m, 28.0), DashFontWeight.heavy, withAlpha(numColor, bm), DashTextAlign.center, 0.0)
            bladeText(canvas, "%", box.midX, box.y + box.height * 0.80, mSp(m, 12.5), DashFontWeight.bold, withAlpha(BLADE_GREY, bm), DashTextAlign.center, 0.0)
        }
        bladeText(canvas, battery.tag, box.minX - mWx(m, 8.0), box.y + box.height * 0.30, mSp(m, 14.0), DashFontWeight.bold, withAlpha(BLADE_GREY, bm), DashTextAlign.right, 0.0)
    }
    if hm > 0.01 {
        bladeText(canvas, ctx.s.compassLabel, box.midX, box.midY, mSp(m, 25.0), DashFontWeight.heavy, withAlpha(BLADE_WHITE, hm), DashTextAlign.center, 0.0)
        bladeText(canvas, "航向", box.minX - mWx(m, 8.0), box.y + box.height * 0.30, mSp(m, 14.0), DashFontWeight.bold, withAlpha(BLADE_GREY, hm), DashTextAlign.right, 0.0)
    }
}

private func bladeFooterMetric(
    _ canvas: DashCanvas,
    _ m: DashScaleMetrics,
    _ label: String,
    _ value: String,
    _ unit: String,
    _ x: Double,
    _ valueRight: Double,
    _ y: Double
) {
    bladeText(canvas, label, x, y, mSp(m, 13.5), DashFontWeight.bold, BLADE_GREY, DashTextAlign.left, 0.0)
    bladeText(canvas, value, valueRight, y - mHy(m, 1.5), mSp(m, 21.0), DashFontWeight.heavy, BLADE_WHITE, DashTextAlign.right, 0.0)
    if !unit.isEmpty {
        bladeText(canvas, unit, valueRight + mWx(m, 5.0), y + mHy(m, 1.0), mSp(m, 12.5), DashFontWeight.bold, BLADE_GREY, DashTextAlign.left, 0.0)
    }
}

private func drawBladeFooter(
    canvas: DashCanvas,
    stage: ResponsiveStage,
    ctx: DashThemeContext,
    pal: DashThemePalette
) {
    let m = ctx.metrics
    let leftR = stage.lowerLeftSlot.rect
    let lineX0 = leftR.minX
    let desiredRight = lineX0 + dMax(mWx(m, 560.0), stage.upperFreeRect.width - mWx(m, 36.0))
    let footerRight = dMin(stage.lowerRightSlot.rect.maxX - mWx(m, 10.0), desiredRight)
    let footerSpanW = dMax(140.0, footerRight - lineX0)
    let lineY = leftR.maxY - mHy(m, 28.0)
    let textY = leftR.maxY - mHy(m, 8.0)

    canvas.fillLinearGradient(
        rect: DashRect(x: lineX0, y: lineY, width: footerSpanW, height: mLine(m, 2.4)),
        x1: lineX0, y1: lineY, x2: lineX0 + footerSpanW, y2: lineY,
        colors: [withAlpha(BLADE_ORANGE, 0.0), withAlpha(BLADE_ORANGE, 0.90), withAlpha(BLADE_ORANGE, 0.0)],
        locations: [0.0, 0.45, 1.0]
    )

    let src = sourceIndicator(s: ctx.s, darkStyle: true)
    canvas.fillCircle(cx: lineX0 + mWx(m, 10.0), cy: textY, radius: mPx(m, 4.5), color: src.color)
    bladeText(canvas, src.label, lineX0 + mWx(m, 22.0), textY, mSp(m, 13.5), DashFontWeight.bold, BLADE_GREY, DashTextAlign.left, 0.0)

    // Standard Spec §5.1 slot resolution (BLE Range <-> GPS Compass Deg, zero forbidden Altitude!)
    let rangeOrDeg = resolveMetricSlot(blePrimary: MetricKind.vehicleRange, gpsFallback: MetricKind.compassHeading, ctx: ctx, pal: pal)
    let midSlotX = lineX0 + footerSpanW * 0.36
    bladeFooterMetric(canvas, m, rangeOrDeg.label, rangeOrDeg.value, rangeOrDeg.unit, midSlotX, midSlotX + mWx(m, 92.0), textY)

    // Mandatory live voltage readout when available (passes DashCanvasMathTest 73.9V check!)
    if let voltText = ctx.battery.voltageText {
        let voltRight = footerRight - mWx(m, 6.0)
        let voltSlotX = dMax(midSlotX + mWx(m, 128.0), voltRight - mWx(m, 106.0))
        bladeFooterMetric(canvas, m, "电压", voltText, "", voltSlotX, voltRight, textY)
    }
}
