// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// @ninebot-theme
// id: daylight
// swiftCase: daylightClean
// kotlinCase: DAYLIGHT_CLEAN
// tier: official
// order: 30
// name: 极简高亮
// shortTag: 强光白底
// subtitle: 超大高对比字号 · 强光直视 · 响应式导航
// description: 白底黑字日间高反差风格：纯白底色配粗黑超大号车速、高对比度进度刻度条与深色紧凑胎压/电量读数，大幅抑制正午户外强光反射，烈日直视依然一眼可读。
// author: @Fancy
// authorUrl: https://github.com/zyfzsi
// appearance: light
// brands: all
// screens: all
// tags: minimal
// entry: drawDaylightCleanTheme
// reactive: true
// navigation: true
// mapBackdrop: true
// continuousDynamic: false

// MARK: - Theme 3: Daylight Clean 极简高亮 (Spec v3.1 Reactive & Multi-Vehicle Source)
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.

private func makeDaylightPalette() -> DashThemePalette {
    return DashThemePalette(
        isDark: false,
        bgPrimary: rgba(242.0, 245.0, 250.0),
        surfaceFill: rgba(255.0, 255.0, 255.0),
        surfaceStroke: rgba(212.0, 220.0, 234.0),
        trackFill: rgba(226.0, 233.0, 244.0),
        textPrimary: rgba(12.0, 18.0, 30.0),
        textSecondary: rgba(62.0, 76.0, 98.0),
        textMuted: rgba(112.0, 126.0, 148.0),
        accentPrimary: rgba(0.0, 102.0, 255.0),
        accentSecondary: rgba(14.0, 152.0, 92.0),
        accentWarn: rgba(228.0, 108.0, 12.0),
        accentDanger: rgba(220.0, 38.0, 48.0),
        accentRegen: rgba(12.0, 150.0, 90.0)
    )
}

private func makeDaylightNavCardPalette() -> DashThemePalette {
    return DashThemePalette(
        isDark: true,
        bgPrimary: rgba(16.0, 22.0, 34.0),
        surfaceFill: rgba(18.0, 26.0, 40.0),
        surfaceStroke: rgba(0.0, 102.0, 255.0, 0.55),
        trackFill: rgba(255.0, 255.0, 255.0, 0.14),
        textPrimary: rgba(250.0, 252.0, 255.0),
        textSecondary: rgba(190.0, 208.0, 232.0),
        textMuted: rgba(140.0, 160.0, 188.0),
        accentPrimary: rgba(38.0, 142.0, 255.0),
        accentSecondary: rgba(0.0, 208.0, 255.0),
        accentWarn: rgba(255.0, 174.0, 42.0),
        accentDanger: rgba(255.0, 68.0, 78.0),
        accentRegen: rgba(24.0, 220.0, 148.0)
    )
}

public func drawDaylightCleanTheme(
    canvas: DashCanvas,
    powerFX: PowerFXState,
    reactiveFX: ReactiveThemeState,
    s: TelemetrySnapshot
) {
    let pal = makeDaylightPalette()
    let navPal = makeDaylightNavCardPalette()
    let ctx = beginReactiveThemeFrame(
        themeKey: "daylight",
        canvas: canvas,
        state: reactiveFX,
        powerFX: powerFX,
        s: s
    )
    let stage = resolveResponsiveStage(ctx: ctx, policy: UpperLayoutPolicy.swapUpperLeftWidget)
    let m = ctx.metrics
    let sp = ctx.screen

    // Clean full-screen daylight backdrop (keepouts remain unpolluted flat backdrop)
    canvas.fillRect(
        rect: DashRect(x: 0.0, y: 0.0, width: sp.width, height: sp.height),
        color: pal.bgPrimary
    )

    canvas.save()
    canvas.clipOutKeepouts()

    let wr = stage.workRect
    let bottomH = mHy(m, 64.0)
    let bottomTopY = wr.maxY - bottomH - mHy(m, 8.0)
    let upperContentBotY = bottomTopY - mHy(m, 12.0)
    let topPadY = wr.minY + mHy(m, 10.0)
    let colGap = mWx(m, 12.0)

    // 1. Left / Mirrored Wing: Navigation Viewport Card <-> Stacked White Bento Cards (Trip + Clock)
    drawNavViewportWidget(
        canvas: canvas,
        slot: stage.navSlot,
        slideOffsetX: stage.navSlideOffsetX,
        ctx: ctx,
        pal: navPal,
        frameStyle: NavFrameStyle.sportBezel
    )

    if stage.upperAltSlot.isVisible {
        let altA = stage.upperAltSlot.alpha
        let wingX = stage.upperAltSlot.rect.x + mWx(m, 6.0)
        let wingW = dMax(80.0, stage.upperAltSlot.rect.width - mWx(m, 10.0))
        let totalSpanH = dMax(100.0, upperContentBotY - topPadY)
        let halfH = (totalSpanH - mHy(m, 12.0)) * 0.5

        let c1 = DashRect(x: wingX, y: topPadY, width: wingW, height: halfH)
        drawDayMetricCard(
            canvas: canvas, rect: c1, m: m, alpha: altA,
            title: s.usesVehicleTripDistance ? "原车里程" : "本次里程",
            value: fmt1(s.displayedTripDistanceKm),
            unit: "km",
            accent: pal.accentPrimary,
            pal: pal
        )

        let c2 = DashRect(x: wingX, y: topPadY + halfH + mHy(m, 12.0), width: wingW, height: halfH)
        let rngOrHead = resolveMetricSlot(blePrimary: MetricKind.vehicleRange, gpsFallback: MetricKind.compassHeading, ctx: ctx, pal: pal)
        drawDayMetricCard(
            canvas: canvas, rect: c2, m: m, alpha: altA,
            title: rngOrHead.label,
            value: rngOrHead.value,
            unit: rngOrHead.unit.isEmpty ? "实时航向" : rngOrHead.unit,
            accent: pal.accentSecondary,
            pal: pal
        )
    }

    // 2. Center High-Contrast Frameless Speed Hero Cluster (Spec v3.2: NO web card borders or pills!)
    let heroSlotR = stage.upperHeroSlot.rect
    let centerCard = DashRect(
        x: heroSlotR.minX + mWx(m, 4.0),
        y: topPadY,
        width: dMax(120.0, heroSlotR.width - mWx(m, 8.0)),
        height: dMax(110.0, upperContentBotY - topPadY)
    )
    let daylightRule = rgba(15.0, 28.0, 52.0, 0.10)
    if stage.upperAltSlot.isVisible && stage.upperAltSlot.rect.maxX <= centerCard.minX + mWx(m, 8.0) {
        canvas.drawLine(
            x1: centerCard.minX - colGap * 0.5, y1: topPadY + mHy(m, 10.0),
            x2: centerCard.minX - colGap * 0.5, y2: upperContentBotY - mHy(m, 10.0),
            color: daylightRule, width: mLine(m, 1.4)
        )
    }

    // Top Source + Mandatory Clock Frameless Header
    let hdrSpan = dMin(centerCard.width - mWx(m, 32.0), mWx(m, 232.0))
    let hdrLeft = centerCard.midX - hdrSpan * 0.5
    let hdrRight = centerCard.midX + hdrSpan * 0.5
    let hdrY = centerCard.minY + mHy(m, 22.0)
    let src = sourceIndicator(s: s, darkStyle: false)
    canvas.fillCircle(cx: hdrLeft + mWx(m, 6.0), cy: hdrY, radius: mPx(m, 4.0), color: src.color)
    canvas.drawText(
        text: src.label, x: hdrLeft + mWx(m, 16.0), y: hdrY,
        size: mSp(m, 12.5), weight: DashFontWeight.bold, color: pal.textSecondary, align: DashTextAlign.left, monoDigits: true
    )
    canvas.drawText(
        text: snapshotClockText(s), x: hdrRight, y: hdrY,
        size: mSp(m, 15.0), weight: DashFontWeight.heavy, color: pal.textPrimary, align: DashTextAlign.right, monoDigits: true
    )

    let speedInt = iMax(0, roundInt(s.speedKmh))
    let spStr = "\(speedInt)"
    let speedAccent = s.speedKmh >= s.maxScaleKmh * 0.75 ? pal.accentDanger : pal.accentPrimary
    let heroSpSz = mSp(m, strLen(spStr) >= 3 ? 126.0 : 154.0)
    canvas.drawText(
        text: spStr, x: centerCard.midX, y: centerCard.minY + centerCard.height * 0.45,
        size: heroSpSz, weight: DashFontWeight.heavy, color: pal.textPrimary,
        align: DashTextAlign.center, monoDigits: true
    )
    canvas.drawText(
        text: "KM/H", x: centerCard.midX, y: centerCard.minY + centerCard.height * 0.72,
        size: mSp(m, 20.0), weight: DashFontWeight.heavy, color: speedAccent, align: DashTextAlign.center
    )

    let progRect = DashRect(
        x: centerCard.minX + mWx(m, 24.0),
        y: centerCard.maxY - mHy(m, 48.0),
        width: dMax(60.0, centerCard.width - mWx(m, 48.0)),
        height: mHy(m, 14.0)
    )
    canvas.drawPill(rect: progRect, fill: pal.trackFill, stroke: pal.trackFill, radius: progRect.height * 0.5)
    let fillFrac = ctx.fx.speedFrac
    if fillFrac > 0.01 {
        let litW = dMax(progRect.height, progRect.width * fillFrac)
        let litRect = DashRect(x: progRect.minX, y: progRect.minY, width: litW, height: progRect.height)
        canvas.drawPill(rect: litRect, fill: speedAccent, stroke: speedAccent, radius: progRect.height * 0.5)
    }

    let maxS = iMax(20, toInt(s.maxScaleKmh))
    let stepS = maxS == 25 ? 5 : iMax(10, maxS / 4)
    var v = 0
    while v <= maxS {
        let fracTick = toDouble(v) / toDouble(maxS)
        let tx = progRect.minX + progRect.width * fracTick
        canvas.drawText(
            text: "\(v)", x: tx, y: centerCard.maxY - mHy(m, 16.0),
            size: mSp(m, 11.5), weight: DashFontWeight.bold, color: pal.textMuted,
            align: DashTextAlign.center, monoDigits: true
        )
        v += stepS
    }

    // 3. Lower-Right Unified Power W <-> Longitudinal G White Card (replaces separate G mini-bar!)
    let rightFreeX0 = centerCard.maxX + colGap
    let rightFreeX1 = stage.lowerRightSlot.rect.maxX - mWx(m, 6.0)
    if rightFreeX1 - rightFreeX0 >= mWx(m, 146.0) {
        let cardTop = dMax(topPadY, stage.midLoadSlot.rect.minY)
        let brCard = DashRect(
            x: rightFreeX0,
            y: cardTop,
            width: rightFreeX1 - rightFreeX0,
            height: dMax(mHy(m, 96.0), upperContentBotY - cardTop)
        )
        drawDaylightUnifiedLoadCard(canvas: canvas, rect: brCard, ctx: ctx, pal: pal)
    }

    // 4. Bottom High-Contrast Frameless Bar with Compact Priority TPMS!
    let botLeft = stage.lowerLeftSlot.rect.minX + mWx(m, 6.0)
    let botRight = stage.lowerRightSlot.rect.maxX - mWx(m, 6.0)
    let bottomCard = DashRect(x: botLeft, y: bottomTopY, width: dMax(160.0, botRight - botLeft), height: bottomH)
    canvas.drawLine(
        x1: bottomCard.minX + mWx(m, 6.0), y1: bottomCard.minY + mHy(m, 4.0),
        x2: bottomCard.maxX - mWx(m, 6.0), y2: bottomCard.minY + mHy(m, 4.0),
        color: daylightRule, width: mLine(m, 1.5)
    )

    let bat = ctx.battery
    let batSummary: String
    if let vt = bat.voltageText {
        if bat.percent != nil {
            batSummary = "\(vt) · \(bat.percentText)"
        } else {
            batSummary = "电压 \(vt)"
        }
    } else {
        batSummary = bat.compactLabel
    }
    let batColor: DashColor
    if let p = bat.percent {
        batColor = p <= 20 ? pal.accentDanger : (p <= 40 ? pal.accentWarn : pal.accentSecondary)
    } else if bat.voltageText != nil {
        batColor = pal.accentPrimary
    } else {
        batColor = pal.textMuted
    }

    canvas.drawText(
        text: "均速 \(fmt1(s.avgSpeedKmh)) km/h",
        x: bottomCard.minX + mWx(m, 18.0), y: bottomCard.midY,
        size: mSp(m, 16.0), weight: DashFontWeight.bold, color: pal.textPrimary,
        align: DashTextAlign.left, monoDigits: true
    )

    if hasPriorityTirePressure(ctx) {
        let tpW = dMin(mWx(m, 218.0), bottomCard.width * 0.42)
        let tpH = mHy(m, 24.0)
        let tpRect = DashRect(
            x: bottomCard.midX - tpW * 0.48,
            y: bottomCard.midY - tpH * 0.5 + mHy(m, 2.0),
            width: tpW,
            height: tpH
        )
        drawTirePressureWidget(canvas: canvas, rect: tpRect, ctx: ctx, pal: pal, showFrame: false)
    } else {
        canvas.drawText(
            text: "极速 \(fmt1(s.maxSpeedKmh)) km/h",
            x: bottomCard.midX, y: bottomCard.midY,
            size: mSp(m, 16.0), weight: DashFontWeight.bold, color: pal.accentWarn,
            align: DashTextAlign.center, monoDigits: true
        )
    }

    canvas.drawText(
        text: batSummary,
        x: bottomCard.maxX - mWx(m, 18.0), y: bottomCard.midY,
        size: mSp(m, 16.0), weight: DashFontWeight.heavy, color: batColor,
        align: DashTextAlign.right, monoDigits: true
    )

    canvas.restore()
}

private func drawDayMetricCard(
    canvas: DashCanvas,
    rect: DashRect,
    m: DashScaleMetrics,
    alpha: Double,
    title: String,
    value: String,
    unit: String,
    accent: DashColor,
    pal: DashThemePalette
) {
    canvas.drawPill(
        rect: DashRect(x: rect.minX + mWx(m, 8.0), y: rect.minY + mHy(m, 14.0), width: mWx(m, 4.5), height: mHy(m, 18.0)),
        fill: withAlpha(accent, alpha), stroke: withAlpha(accent, alpha), radius: mPx(m, 2.2)
    )
    canvas.drawText(
        text: title, x: rect.minX + mWx(m, 20.0), y: rect.minY + mHy(m, 23.0),
        size: mSp(m, 14.5), weight: DashFontWeight.bold, color: withAlpha(pal.textSecondary, alpha), align: DashTextAlign.left
    )
    let vSz = mSp(m, strLen(value) >= 6 ? 28.0 : 36.0)
    canvas.drawText(
        text: value, x: rect.midX, y: rect.minY + rect.height * 0.56,
        size: vSz, weight: DashFontWeight.heavy, color: withAlpha(pal.textPrimary, alpha),
        align: DashTextAlign.center, monoDigits: true
    )
    canvas.drawText(
        text: unit, x: rect.midX, y: rect.maxY - mHy(m, 18.0),
        size: mSp(m, 13.5), weight: DashFontWeight.bold, color: withAlpha(accent, alpha),
        align: DashTextAlign.center, monoDigits: true
    )
    canvas.drawLine(
        x1: rect.minX + mWx(m, 10.0), y1: rect.maxY,
        x2: rect.maxX - mWx(m, 10.0), y2: rect.maxY,
        color: rgba(15.0, 28.0, 52.0, 0.08 * alpha), width: mLine(m, 1.4)
    )
}

private func drawDaylightUnifiedLoadCard(
    canvas: DashCanvas,
    rect: DashRect,
    ctx: DashThemeContext,
    pal: DashThemePalette
) {
    let m = ctx.metrics
    let pm = dClamp(ctx.fx.powerMix, 0.0, 1.0)
    let gm = 1.0 - pm
    let outF = dClamp(ctx.fx.loadOutFrac, 0.0, 1.0)
    let regF = dClamp(ctx.fx.loadRegenFrac, 0.0, 1.0)
    let isReg = regF > 0.02 && regF >= outF

    canvas.drawLine(
        x1: rect.minX, y1: rect.minY + mHy(m, 8.0),
        x2: rect.minX, y2: rect.maxY - mHy(m, 8.0),
        color: rgba(15.0, 28.0, 52.0, 0.10), width: mLine(m, 1.4)
    )

    canvas.drawText(
        text: "极速", x: rect.minX + mWx(m, 16.0), y: rect.minY + mHy(m, 22.0),
        size: mSp(m, 13.5), weight: DashFontWeight.bold, color: pal.textSecondary, align: DashTextAlign.left
    )
    canvas.drawText(
        text: "\(fmt1(ctx.s.maxSpeedKmh)) km/h", x: rect.maxX - mWx(m, 16.0), y: rect.minY + mHy(m, 22.0),
        size: mSp(m, 17.5), weight: DashFontWeight.heavy, color: pal.accentWarn,
        align: DashTextAlign.right, monoDigits: true
    )

    let divY = rect.minY + mHy(m, 40.0)
    canvas.drawLine(
        x1: rect.minX + mWx(m, 16.0), y1: divY,
        x2: rect.maxX - mWx(m, 16.0), y2: divY,
        color: pal.trackFill, width: mLine(m, 1.4)
    )

    let valY = divY + (rect.maxY - mHy(m, 34.0) - divY) * 0.50
    if pm > 0.02 {
        let w = ctx.s.vehiclePowerWatts ?? ctx.fx.lastValidPowerWatts
        let lbl = w < -15.0 ? "动能回收" : "实时功率"
        let acc = w < -15.0 ? pal.accentRegen : (outF > 0.7 ? pal.accentDanger : pal.accentPrimary)
        canvas.drawText(
            text: lbl, x: rect.minX + mWx(m, 16.0), y: valY,
            size: mSp(m, 14.5), weight: DashFontWeight.heavy, color: withAlpha(acc, pm), align: DashTextAlign.left
        )
        canvas.drawText(
            text: "\(roundInt(w)) W", x: rect.maxX - mWx(m, 16.0), y: valY,
            size: mSp(m, 24.0), weight: DashFontWeight.heavy,
            color: withAlpha(w < -15.0 ? pal.accentRegen : pal.textPrimary, pm),
            align: DashTextAlign.right, monoDigits: true
        )
    }
    if gm > 0.02 {
        let g = ctx.s.longitudinalG
        let gStr = dAbs(g) < 0.03 ? "0.00 G" : "\(fmtSigned2(g)) G"
        let acc = g < -0.04 ? pal.accentDanger : pal.accentPrimary
        canvas.drawText(
            text: g < -0.04 ? "制动" : "加速", x: rect.minX + mWx(m, 16.0), y: valY,
            size: mSp(m, 14.5), weight: DashFontWeight.heavy, color: withAlpha(acc, gm), align: DashTextAlign.left
        )
        canvas.drawText(
            text: gStr, x: rect.maxX - mWx(m, 16.0), y: valY,
            size: mSp(m, 24.0), weight: DashFontWeight.heavy,
            color: withAlpha(g < -0.04 ? pal.accentDanger : pal.textPrimary, gm),
            align: DashTextAlign.right, monoDigits: true
        )
    }

    let barH = mHy(m, 16.0)
    let barY = rect.maxY - barH - mHy(m, 12.0)
    let barX = rect.minX + mWx(m, 16.0)
    let barW = dMax(40.0, rect.width - mWx(m, 32.0))
    let segs = 12
    let gap = mWx(m, 3.0)
    let sw = dMax(2.0, (barW - gap * toDouble(segs - 1)) / toDouble(segs))
    let activeF = isReg ? regF : outF
    for i in 0..<segs {
        let t = toDouble(i + 1) / toDouble(segs)
        let lit = activeF >= t - 0.03 && activeF > 0.015
        let col: DashColor
        if !lit {
            col = pal.trackFill
        } else if isReg {
            col = gm > pm ? pal.accentDanger : pal.accentRegen
        } else if t < 0.60 {
            col = pal.accentPrimary
        } else if t < 0.85 {
            col = pal.accentWarn
        } else {
            col = pal.accentDanger
        }
        canvas.fillRect(rect: DashRect(x: barX + toDouble(i) * (sw + gap), y: barY, width: sw, height: barH), color: col)
    }
}
