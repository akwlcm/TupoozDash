// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// @ninebot-theme
// id: cyber
// swiftCase: cyberSport
// kotlinCase: CYBER_SPORT
// tier: official
// order: 10
// name: 运动霓虹
// shortTag: 霓虹圆弧
// subtitle: 双弧速度表 · 响应式导航 · 功率G值一体
// description: 赛博霓虹车机风格：青紫双色霓虹速度环搭配高对比度大号车速，辅以无框遥测读数、紧凑胎压状态与功率/纵向 G 共用圆表，层次分明且不刺眼，非常适合夜间城市骑行。
// author: @Fancy
// authorUrl: https://github.com/zyfzsi
// appearance: dark
// brands: all
// screens: all
// tags: scifi, racing
// entry: drawCyberSportTheme
// reactive: true
// navigation: true
// mapBackdrop: true
// continuousDynamic: false
// customWallpaper: true

// MARK: - Theme 1: Cyber Sport 运动霓虹 (Spec v3.1 Reactive & Multi-Vehicle Source)
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.

public struct CyberMetricRow: Equatable, Sendable {
    public let label: String
    public let value: String
    public let color: DashColor
}

private func makeCyberPalette() -> DashThemePalette {
    return DashThemePalette(
        isDark: true,
        bgPrimary: rgba(5.0, 7.0, 13.0),
        surfaceFill: rgba(12.0, 18.0, 32.0),
        surfaceStroke: rgba(0.0, 210.0, 255.0, 0.28),
        trackFill: rgba(255.0, 255.0, 255.0, 0.09),
        textPrimary: rgba(248.0, 252.0, 255.0),
        textSecondary: rgba(155.0, 186.0, 222.0),
        textMuted: rgba(120.0, 148.0, 184.0),
        accentPrimary: rgba(0.0, 224.0, 255.0),
        accentSecondary: rgba(84.0, 160.0, 255.0),
        accentWarn: rgba(255.0, 174.0, 62.0),
        accentDanger: rgba(255.0, 64.0, 88.0),
        accentRegen: rgba(36.0, 236.0, 172.0)
    )
}

public func drawCyberSportTheme(
    canvas: DashCanvas,
    powerFX: PowerFXState,
    reactiveFX: ReactiveThemeState,
    s: TelemetrySnapshot
) {
    let pal = makeCyberPalette()
    let ctx = beginReactiveThemeFrame(
        themeKey: "cyber",
        canvas: canvas,
        state: reactiveFX,
        powerFX: powerFX,
        s: s
    )
    let stage = resolveResponsiveStage(ctx: ctx, policy: UpperLayoutPolicy.swapUpperLeftWidget)
    let m = ctx.metrics

    // Pure black outer canvas keeps all native keep-out zones strictly R+G+B == 0 (or full-bleed custom static wallpaper)
    let hasWallpaper = drawThemeBackdrop(canvas: canvas, ctx: ctx, fallbackOuterColor: rgba(0.0, 0.0, 0.0))

    canvas.save()
    canvas.clipOutKeepouts()

    let wr = stage.workRect
    if !hasWallpaper {
        canvas.fillLinearGradient(
            rect: wr,
            x1: wr.midX, y1: wr.minY, x2: wr.midX, y2: wr.maxY,
            colors: [rgba(8.0, 12.0, 22.0), rgba(5.0, 7.0, 13.0)]
        )
    }

    let heroR = stage.upperHeroSlot.rect
    let dialCx = heroR.midX
    let dialCy = wr.minY + wr.height * 0.50

    canvas.drawRadialGlow(
        cx: dialCx, cy: dialCy, radius: mPx(m, 236.0),
        innerColor: rgba(0.0, 180.0, 255.0, 0.16 + 0.10 * ctx.fx.redlineGlow),
        outerColor: rgba(0.0, 180.0, 255.0, 0.0)
    )

    var gridY = wr.minY + mHy(m, 20.0)
    let gridStep = dMax(16.0, mHy(m, 32.0))
    while gridY < wr.maxY {
        canvas.drawLine(
            x1: wr.minX, y1: gridY, x2: wr.maxX, y2: gridY,
            color: rgba(120.0, 180.0, 255.0, 0.045),
            width: 1.0, cap: DashLineCap.butt
        )
        gridY += gridStep
    }

    // 1. Upper-Left (or mirrored Upper-Right): Navigation Viewport <-> Unified Power/G Neon Arc Card
    drawNavViewportWidget(
        canvas: canvas,
        slot: stage.navSlot,
        slideOffsetX: stage.navSlideOffsetX,
        ctx: ctx,
        pal: pal,
        frameStyle: NavFrameStyle.sportBezel
    )
    if stage.upperAltSlot.isVisible {
        let cardR = DashRect(
            x: stage.upperAltSlot.rect.x + mWx(m, 8.0),
            y: stage.upperAltSlot.rect.y + mHy(m, 10.0),
            width: dMax(80.0, stage.upperAltSlot.rect.width - mWx(m, 12.0)),
            height: dMax(60.0, stage.upperAltSlot.rect.height - mHy(m, 14.0))
        )
        drawCyberLoadArcCard(canvas: canvas, rect: cardR, alpha: stage.upperAltSlot.alpha, ctx: ctx, pal: pal)
    }

    // 2. Center Neon Dual-Arc Speedometer + Mandatory Clock Crown + Nav-Active Load Portal
    drawCyberCenterSpeedometer(
        canvas: canvas,
        cx: dialCx,
        cy: dialCy,
        heroRect: heroR,
        navMix: stage.navMixEase,
        ctx: ctx,
        pal: pal
    )

    // 3. Lower-Left & Lower-Right Glass Cards (auto-contracted for bottom/corner keepouts)
    let lowTopY = wr.minY + wr.height * 0.535
    let lowH = dMax(72.0, wr.maxY - lowTopY - mHy(m, 10.0))
    let cardW = dClamp(wr.width * 0.245, mWx(m, 168.0), mWx(m, 224.0))

    let leftCard = DashRect(
        x: stage.lowerLeftSlot.rect.minX + mWx(m, 2.0),
        y: lowTopY,
        width: dMin(cardW, stage.lowerLeftSlot.rect.width),
        height: lowH
    )
    drawCyberVehicleTripCard(canvas: canvas, rect: leftCard, ctx: ctx, pal: pal)

    let rightMaxX = stage.lowerRightSlot.rect.maxX - mWx(m, 2.0)
    let rightCardW = dMin(cardW, dMax(110.0, rightMaxX - (dialCx + mPx(m, 136.0))))
    if rightCardW >= mWx(m, 140.0) {
        let rightCard = DashRect(
            x: rightMaxX - rightCardW,
            y: lowTopY,
            width: rightCardW,
            height: lowH
        )
        drawCyberStatsAndPriorityTireCard(canvas: canvas, rect: rightCard, ctx: ctx, pal: pal)
    } else if hasPriorityTirePressure(ctx) {
        // Bottom-right keepout active -> place compact frameless TPMS strip cleanly below center dial!
        let tpW = mWx(m, 214.0)
        let tpH = mHy(m, 24.0)
        let tpRect = DashRect(x: dialCx - tpW * 0.5, y: wr.maxY - tpH - mHy(m, 6.0), width: tpW, height: tpH)
        drawTirePressureWidget(canvas: canvas, rect: tpRect, ctx: ctx, pal: pal, showFrame: false)
    }

    canvas.restore()
}

private func drawCyberCenterSpeedometer(
    canvas: DashCanvas,
    cx: Double,
    cy: Double,
    heroRect: DashRect,
    navMix: Double,
    ctx: DashThemeContext,
    pal: DashThemePalette
) {
    let m = ctx.metrics
    let s = ctx.s
    let maxR = dMin(heroRect.width * 0.43, mPx(m, 144.0))
    let radius = dMax(mPx(m, 96.0), maxR)
    let startDeg = 145.0
    let sweepDeg = 250.0
    let fraction = ctx.fx.speedFrac

    // Top Mandatory Clock + Live Source Header (Spec v3.2: frameless cluster header, NO web pill border!)
    let hdrSpanW = dMin(heroRect.width - mWx(m, 24.0), mWx(m, 224.0))
    let hdrY = heroRect.minY + mHy(m, 22.0)
    let hdrLeft = cx - hdrSpanW * 0.5
    let hdrRight = cx + hdrSpanW * 0.5

    let src = sourceIndicator(s: s, darkStyle: true)
    canvas.fillCircle(cx: hdrLeft + mWx(m, 5.0), cy: hdrY, radius: mPx(m, 3.8), color: src.color)
    canvas.drawText(
        text: src.label,
        x: hdrLeft + mWx(m, 15.0),
        y: hdrY,
        size: mSp(m, 12.5),
        weight: DashFontWeight.bold,
        color: pal.textSecondary,
        align: DashTextAlign.left,
        monoDigits: true
    )
    canvas.drawText(
        text: snapshotClockText(s),
        x: hdrRight,
        y: hdrY,
        size: mSp(m, 15.5),
        weight: DashFontWeight.heavy,
        color: pal.textPrimary,
        align: DashTextAlign.right,
        monoDigits: true
    )

    canvas.drawArc(
        cx: cx, cy: cy, radius: radius + mPx(m, 14.0),
        startDeg: startDeg, endDeg: startDeg + sweepDeg,
        color: rgba(0.0, 210.0, 255.0, 0.11), lineWidth: mLine(m, 2.0), cap: DashLineCap.round
    )

    let segments = 40
    let segSpan = sweepDeg / toDouble(segments)
    let gapDeg = 1.6
    for i in 0..<segments {
        let a0 = startDeg + toDouble(i) * segSpan + gapDeg * 0.5
        let a1 = startDeg + toDouble(i + 1) * segSpan - gapDeg * 0.5
        let t = toDouble(i + 1) / toDouble(segments)
        let isLit = t <= fraction + 0.005 && s.speedKmh > 0.3
        let segColor = isLit ? speedZoneColor(t) : rgba(255.0, 255.0, 255.0, 0.08)
        if isLit {
            canvas.drawArc(
                cx: cx, cy: cy, radius: radius,
                startDeg: a0, endDeg: a1,
                color: withAlpha(segColor, 0.24), lineWidth: mPx(m, 22.0), cap: DashLineCap.butt
            )
        }
        canvas.drawArc(
            cx: cx, cy: cy, radius: radius,
            startDeg: a0, endDeg: a1,
            color: segColor, lineWidth: mPx(m, 14.0), cap: DashLineCap.butt
        )
    }

    let maxScale = iMax(20, toInt(s.maxScaleKmh))
    let stepV = maxScale == 25 ? 5 : (maxScale > 100 ? 20 : 10)
    var v = 0
    while v <= maxScale {
        let t = toDouble(v) / toDouble(maxScale)
        let rad = (startDeg + t * sweepDeg) * DASH_PI / 180.0
        let rOuter = radius - mPx(m, 12.0)
        let rInner = radius - mPx(m, 22.0)
        let lit = toDouble(v) <= s.speedKmh + 0.5
        canvas.drawLine(
            x1: cx + dCos(rad) * rOuter, y1: cy + dSin(rad) * rOuter,
            x2: cx + dCos(rad) * rInner, y2: cy + dSin(rad) * rInner,
            color: lit ? rgba(230.0, 248.0, 255.0, 0.90) : rgba(150.0, 175.0, 210.0, 0.35),
            width: mLine(m, 2.0)
        )
        if !m.isCompactScreen {
            let rLabel = radius - mPx(m, 36.0)
            canvas.drawText(
                text: "\(v)",
                x: cx + dCos(rad) * rLabel, y: cy + dSin(rad) * rLabel,
                size: mSp(m, 12.0), weight: DashFontWeight.semibold,
                color: lit ? rgba(235.0, 248.0, 255.0, 0.95) : rgba(145.0, 168.0, 200.0, 0.55),
                align: DashTextAlign.center, monoDigits: true
            )
        }
        v += stepV
    }

    if s.speedKmh > 0.2 {
        let tipRad = (startDeg + fraction * sweepDeg) * DASH_PI / 180.0
        let tx = cx + dCos(tipRad) * radius
        let ty = cy + dSin(tipRad) * radius
        let tipColor = speedZoneColor(fraction)
        canvas.drawRadialGlow(
            cx: tx, cy: ty, radius: mPx(m, 16.0),
            innerColor: withAlpha(tipColor, 0.72), outerColor: withAlpha(tipColor, 0.0)
        )
        canvas.fillCircle(cx: tx, cy: ty, radius: mPx(m, 5.0), color: rgba(255.0, 255.0, 255.0))
    }

    let speedInt = iMax(0, roundInt(s.speedKmh))
    let spStr = "\(speedInt)"
    let spSize = mSp(m, strLen(spStr) >= 3 ? 92.0 : 108.0)
    canvas.drawText(
        text: spStr, x: cx, y: cy - mHy(m, 6.0),
        size: spSize, weight: DashFontWeight.heavy, color: pal.textPrimary,
        align: DashTextAlign.center, monoDigits: true,
        glowColor: withAlpha(speedZoneColor(fraction), 0.35)
    )
    canvas.drawText(
        text: "KM / H", x: cx, y: cy + radius * 0.42,
        size: mSp(m, 15.0), weight: DashFontWeight.bold, color: pal.accentPrimary,
        align: DashTextAlign.center
    )

    // When navigation occupies the upper-left card, smoothly mount the unified Power W <-> G readout in the dial's lower portal!
    if navMix > 0.02 {
        let portalSlot = SlotPlacement(
            rect: DashRect(x: cx - mWx(m, 88.0), y: cy + radius * 0.56, width: mWx(m, 176.0), height: mHy(m, 66.0)),
            alpha: navMix,
            scale: 0.72
        )
        drawSharedLoadReadoutWidget(canvas: canvas, slot: portalSlot, ctx: ctx, pal: pal, skew: 0.0, showSubtitle: true)
    }
}

private func drawCyberLoadArcCard(
    canvas: DashCanvas,
    rect: DashRect,
    alpha: Double,
    ctx: DashThemeContext,
    pal: DashThemePalette
) {
    let m = ctx.metrics
    let pm = dClamp(ctx.fx.powerMix, 0.0, 1.0) * alpha
    let gm = dClamp(1.0 - ctx.fx.powerMix, 0.0, 1.0) * alpha
    let outF = dClamp(ctx.fx.loadOutFrac, 0.0, 1.0)
    let regF = dClamp(ctx.fx.loadRegenFrac, 0.0, 1.0)
    let isReg = regF > 0.02 && regF >= outF
    let accent = isReg ? pal.accentRegen : mixColor(pal.accentPrimary, pal.accentDanger, dClamp((outF - 0.65) / 0.35, 0.0, 1.0))

    // Spec v3.2: Frameless cluster section — subtle top accent hairline instead of 4-sided glass card box!
    canvas.drawLine(
        x1: rect.minX + mWx(m, 8.0), y1: rect.minY + mHy(m, 4.0),
        x2: rect.maxX - mWx(m, 8.0), y2: rect.minY + mHy(m, 4.0),
        color: withAlpha(pal.accentPrimary, 0.26 * alpha), width: mLine(m, 1.5), cap: DashLineCap.round
    )

    let headY = rect.minY + mHy(m, 20.0)
    if pm > 0.02 {
        canvas.drawText(
            text: isReg ? "能量回收" : "电机功率",
            x: rect.minX + mWx(m, 14.0), y: headY,
            size: mSp(m, 13.0), weight: DashFontWeight.bold, color: withAlpha(pal.textSecondary, pm), align: DashTextAlign.left
        )
        canvas.drawText(
            text: "\(roundInt(ctx.power.outputScale))W",
            x: rect.maxX - mWx(m, 14.0), y: headY,
            size: mSp(m, 12.0), weight: DashFontWeight.heavy,
            color: withAlpha(pal.textMuted, pm),
            align: DashTextAlign.right, monoDigits: true
        )
    }
    if gm > 0.02 {
        let g = ctx.s.longitudinalG
        canvas.drawText(
            text: g < -0.04 ? "制动负载" : "纵向G值",
            x: rect.minX + mWx(m, 14.0), y: headY,
            size: mSp(m, 13.0), weight: DashFontWeight.bold, color: withAlpha(pal.textSecondary, gm), align: DashTextAlign.left
        )
        canvas.drawText(
            text: g < -0.04 ? "BRAKE" : "ACCEL",
            x: rect.maxX - mWx(m, 14.0), y: headY,
            size: mSp(m, 12.5), weight: DashFontWeight.heavy,
            color: withAlpha(g < -0.04 ? pal.accentDanger : pal.accentPrimary, gm),
            align: DashTextAlign.right
        )
    }

    // Unified 21-segment Load Arc (serves both Power W and Longitudinal G!)
    let arcCy = rect.minY + rect.height * 0.56
    let arcR = dMin(rect.width * 0.29, rect.height * 0.31)
    let regenSweep = 34.0
    let outSweep = 206.0
    let segs = 21
    let regenSegs = 4
    let outSegs = segs - regenSegs

    for i in 0..<regenSegs {
        let t = toDouble(i + 1) / toDouble(regenSegs)
        let a1 = 184.0 - toDouble(i) * (regenSweep / toDouble(regenSegs)) - 1.2
        let a0 = 184.0 - toDouble(i + 1) * (regenSweep / toDouble(regenSegs)) + 1.2
        let lit = regF >= t - 0.08 && regF > 0.02
        let col = lit ? withAlpha(gm > pm ? pal.accentDanger : pal.accentRegen, alpha) : withAlpha(pal.trackFill, alpha)
        canvas.drawArc(cx: rect.midX, cy: arcCy, radius: arcR, startDeg: a0, endDeg: a1, color: col, lineWidth: mPx(m, 10.5), cap: DashLineCap.butt)
    }
    for i in 0..<outSegs {
        let t = toDouble(i + 1) / toDouble(outSegs)
        let a0 = 186.0 + toDouble(i) * (outSweep / toDouble(outSegs)) + 1.2
        let a1 = 186.0 + toDouble(i + 1) * (outSweep / toDouble(outSegs)) - 1.2
        let lit = outF >= t - 0.04 && outF > 0.015
        let hotCol = mixColor(pal.accentPrimary, mixColor(pal.accentWarn, pal.accentDanger, dClamp((t - 0.6) / 0.4, 0.0, 1.0)), dClamp((t - 0.35) / 0.65, 0.0, 1.0))
        let col = lit ? withAlpha(hotCol, alpha) : withAlpha(pal.trackFill, alpha)
        canvas.drawArc(cx: rect.midX, cy: arcCy, radius: arcR, startDeg: a0, endDeg: a1, color: col, lineWidth: mPx(m, 10.5), cap: DashLineCap.butt)
    }

    if pm > 0.02 {
        let w = ctx.s.vehiclePowerWatts ?? ctx.fx.lastValidPowerWatts
        let rw = roundInt(w)
        let wStr = "\(rw)"
        let valSz = mSp(m, strLen(wStr) >= 4 ? 26.0 : 30.0)
        canvas.drawText(
            text: wStr, x: rect.midX, y: arcCy - mHy(m, 2.0),
            size: valSz, weight: DashFontWeight.heavy,
            color: withAlpha(w < -20.0 ? pal.accentRegen : pal.textPrimary, pm),
            align: DashTextAlign.center, monoDigits: true
        )
        canvas.drawText(
            text: w < -20.0 ? "回收 W" : "W",
            x: rect.midX, y: arcCy + mHy(m, 22.0),
            size: mSp(m, 12.5), weight: DashFontWeight.heavy, color: withAlpha(accent, pm), align: DashTextAlign.center
        )
        let peakStr = ctx.s.peakPowerWatts > 10.0 ? "\(roundInt(ctx.s.peakPowerWatts))W" : "--"
        canvas.drawText(
            text: "峰值 \(peakStr)",
            x: rect.midX, y: rect.maxY - mHy(m, 14.0),
            size: mSp(m, 12.5), weight: DashFontWeight.bold, color: withAlpha(pal.accentWarn, pm),
            align: DashTextAlign.center, monoDigits: true
        )
    }
    if gm > 0.02 {
        let g = ctx.s.longitudinalG
        let gStr = dAbs(g) < 0.03 ? "0.00" : fmtSigned2(g)
        canvas.drawText(
            text: gStr, x: rect.midX, y: arcCy - mHy(m, 2.0),
            size: mSp(m, 28.0), weight: DashFontWeight.heavy,
            color: withAlpha(g < -0.04 ? pal.accentDanger : pal.textPrimary, gm),
            align: DashTextAlign.center, monoDigits: true
        )
        canvas.drawText(
            text: "G",
            x: rect.midX, y: arcCy + mHy(m, 22.0),
            size: mSp(m, 12.5), weight: DashFontWeight.heavy, color: withAlpha(pal.accentPrimary, gm), align: DashTextAlign.center
        )
        canvas.drawText(
            text: "峰值 \(fmt2(ctx.fx.gPeak))G",
            x: rect.midX, y: rect.maxY - mHy(m, 14.0),
            size: mSp(m, 12.5), weight: DashFontWeight.bold, color: withAlpha(pal.textMuted, gm),
            align: DashTextAlign.center, monoDigits: true
        )
    }
}

private func drawCyberVehicleTripCard(
    canvas: DashCanvas,
    rect: DashRect,
    ctx: DashThemeContext,
    pal: DashThemePalette
) {
    let m = ctx.metrics
    let s = ctx.s
    let bat = ctx.battery
    // Spec v3.2: Frameless cluster section — subtle top accent hairline instead of 4-sided glass card box!
    canvas.drawLine(
        x1: rect.minX + mWx(m, 8.0), y1: rect.minY + mHy(m, 4.0),
        x2: rect.maxX - mWx(m, 8.0), y2: rect.minY + mHy(m, 4.0),
        color: withAlpha(pal.accentPrimary, 0.24), width: mLine(m, 1.5), cap: DashLineCap.round
    )

    let headY = rect.minY + mHy(m, 20.0)
    canvas.drawText(
        text: s.usesVehicleTripDistance ? "原车行程" : "本次骑行",
        x: rect.minX + mWx(m, 14.0), y: headY,
        size: mSp(m, 13.0), weight: DashFontWeight.bold, color: pal.textSecondary, align: DashTextAlign.left
    )

    let batColor: DashColor
    if let p = bat.percent {
        batColor = p <= 20 ? pal.accentDanger : (p <= 40 ? pal.accentWarn : pal.accentRegen)
    } else {
        batColor = pal.textMuted
    }
    canvas.drawText(
        text: bat.compactLabel,
        x: rect.maxX - mWx(m, 14.0), y: headY,
        size: mSp(m, 12.0), weight: DashFontWeight.bold, color: batColor,
        align: DashTextAlign.right, monoDigits: true
    )

    let rngOrHead = resolveMetricSlot(blePrimary: MetricKind.vehicleRange, gpsFallback: MetricKind.compassHeading, ctx: ctx, pal: pal)
    let row2Val = rngOrHead.unit.isEmpty ? rngOrHead.value : "\(rngOrHead.value) \(rngOrHead.unit)"

    let row3: CyberMetricRow
    if let vt = bat.voltageText {
        row3 = CyberMetricRow(label: "电压", value: vt, color: pal.accentPrimary)
    } else {
        let deg = iMax(0, roundInt(s.headingDegrees)) % 360
        row3 = CyberMetricRow(label: "航向", value: "\(s.compassLabel) \(deg)°", color: pal.textSecondary)
    }

    let rows: [CyberMetricRow] = [
        CyberMetricRow(label: "里程", value: "\(fmt1(s.displayedTripDistanceKm)) km", color: pal.textPrimary),
        CyberMetricRow(label: rngOrHead.label, value: row2Val, color: pal.accentRegen),
        row3
    ]

    let startY = rect.minY + rect.height * 0.36
    let stepY = dMax(mHy(m, 26.0), (rect.height - (startY - rect.minY) - mHy(m, 12.0)) / 2.4)
    for idx in 0..<rows.count {
        let row = rows[idx]
        let y = startY + toDouble(idx) * stepY
        if idx > 0 {
            canvas.drawLine(
                x1: rect.minX + mWx(m, 14.0), y1: y - stepY * 0.5,
                x2: rect.maxX - mWx(m, 14.0), y2: y - stepY * 0.5,
                color: rgba(255.0, 255.0, 255.0, 0.07), width: 1.0
            )
        }
        canvas.drawText(
            text: row.label, x: rect.minX + mWx(m, 14.0), y: y,
            size: mSp(m, 13.0), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.left
        )
        canvas.drawText(
            text: row.value, x: rect.maxX - mWx(m, 14.0), y: y,
            size: mSp(m, 19.0), weight: DashFontWeight.heavy, color: row.color,
            align: DashTextAlign.right, monoDigits: true
        )
    }
}

private func drawCyberStatsAndPriorityTireCard(
    canvas: DashCanvas,
    rect: DashRect,
    ctx: DashThemeContext,
    pal: DashThemePalette
) {
    let m = ctx.metrics
    let s = ctx.s
    canvas.drawLine(
        x1: rect.minX + mWx(m, 8.0), y1: rect.minY + mHy(m, 4.0),
        x2: rect.maxX - mWx(m, 8.0), y2: rect.minY + mHy(m, 4.0),
        color: withAlpha(pal.accentPrimary, 0.24), width: mLine(m, 1.5), cap: DashLineCap.round
    )

    let topLblY = rect.minY + mHy(m, 20.0)
    let topValY = rect.minY + mHy(m, 44.0)

    canvas.drawText(
        text: "极速", x: rect.minX + mWx(m, 10.0), y: topLblY,
        size: mSp(m, 11.5), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.left
    )
    canvas.drawText(
        text: fmt1(s.maxSpeedKmh), x: rect.minX + mWx(m, 10.0), y: topValY,
        size: mSp(m, 22.0), weight: DashFontWeight.heavy, color: pal.accentWarn,
        align: DashTextAlign.left, monoDigits: true
    )

    canvas.drawLine(
        x1: rect.midX, y1: rect.minY + mHy(m, 16.0),
        x2: rect.midX, y2: rect.minY + mHy(m, 54.0),
        color: rgba(255.0, 255.0, 255.0, 0.10), width: mLine(m, 1.4)
    )

    canvas.drawText(
        text: "均速", x: rect.midX + mWx(m, 12.0), y: topLblY,
        size: mSp(m, 11.5), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.left
    )
    canvas.drawText(
        text: fmt1(s.avgSpeedKmh), x: rect.midX + mWx(m, 12.0), y: topValY,
        size: mSp(m, 22.0), weight: DashFontWeight.heavy, color: pal.accentPrimary,
        align: DashTextAlign.left, monoDigits: true
    )

    let divY = rect.minY + mHy(m, 64.0)
    canvas.drawLine(
        x1: rect.minX + mWx(m, 8.0), y1: divY,
        x2: rect.maxX - mWx(m, 8.0), y2: divY,
        color: rgba(255.0, 255.0, 255.0, 0.08), width: mLine(m, 1.4)
    )

    let lowerZone = DashRect(
        x: rect.minX + mWx(m, 8.0),
        y: divY + mHy(m, 8.0),
        width: rect.width - mWx(m, 16.0),
        height: dMax(24.0, rect.maxY - divY - mHy(m, 12.0))
    )

    // Priority Display Rule (Spec v3.2): Compact frameless Tire Pressure & Temperature
    if hasPriorityTirePressure(ctx) {
        let tpH = dMin(mHy(m, 40.0), lowerZone.height)
        let tpRect = DashRect(
            x: lowerZone.x,
            y: lowerZone.midY - tpH * 0.5,
            width: lowerZone.width,
            height: tpH
        )
        drawTirePressureWidget(canvas: canvas, rect: tpRect, ctx: ctx, pal: pal, showFrame: false)
    } else {
        let hist = s.speedHistory
        let count = hist.count
        let maxS = dMax(25.0, s.maxScaleKmh)
        let chartBot = lowerZone.maxY - mHy(m, 4.0)
        let chartTop = lowerZone.minY + mHy(m, 16.0)
        let chartH = dMax(16.0, chartBot - chartTop)
        canvas.drawText(
            text: "速度趋势",
            x: lowerZone.minX + mWx(m, 2.0), y: lowerZone.minY + mHy(m, 8.0),
            size: mSp(m, 11.0), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.left
        )
        if count >= 2 {
            let spark = DashPath()
            for idx in 0..<count {
                let u = toDouble(idx) / toDouble(count - 1)
                let x = lowerZone.x + lowerZone.width * u
                let y = chartBot - chartH * dClamp(hist[idx] / maxS, 0.0, 1.0)
                if idx == 0 {
                    spark.moveTo(x, y)
                } else {
                    spark.lineTo(x, y)
                }
            }
            canvas.strokePath(path: spark, color: pal.accentPrimary, lineWidth: mLine(m, 2.2), cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
        }
    }
}
