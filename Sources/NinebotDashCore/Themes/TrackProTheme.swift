// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// @ninebot-theme
// id: track
// swiftCase: trackPro
// kotlinCase: TRACK_PRO
// tier: official
// order: 20
// name: 赛道遥测
// shortTag: 赛道转速条
// subtitle: 顶部转速条 · 响应式导航 · 功率G值一体
// description: 赛道遥测横条风格：顶部配备全宽分段式速度与红线负荷灯带，搭配大字号车速、双向功率/纵向 G 计量条与无框遥测分区，信息密度均衡，兼顾日常通勤与激烈驾驶读数。
// author: @Fancy
// authorUrl: https://github.com/zyfzsi
// appearance: dark
// brands: all
// screens: all
// tags: racing
// entry: drawTrackProTheme
// reactive: true
// navigation: true
// mapBackdrop: true
// continuousDynamic: false
// customWallpaper: true

// MARK: - Theme 2: Track Pro 赛道遥测 (Spec v3.1 Reactive & Multi-Vehicle Source)
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.

public struct TrackCellSpec: Equatable, Sendable {
    public let title: String
    public let value: String
    public let unit: String
    public let color: DashColor
}

private func makeTrackPalette() -> DashThemePalette {
    return DashThemePalette(
        isDark: true,
        bgPrimary: rgba(6.0, 7.0, 10.0),
        surfaceFill: rgba(18.0, 20.0, 26.0),
        surfaceStroke: rgba(255.0, 255.0, 255.0, 0.11),
        trackFill: rgba(255.0, 255.0, 255.0, 0.09),
        textPrimary: rgba(250.0, 252.0, 255.0),
        textSecondary: rgba(185.0, 200.0, 220.0),
        textMuted: rgba(135.0, 148.0, 168.0),
        accentPrimary: rgba(255.0, 198.0, 24.0),
        accentSecondary: rgba(0.0, 225.0, 255.0),
        accentWarn: rgba(255.0, 165.0, 48.0),
        accentDanger: rgba(255.0, 55.0, 65.0),
        accentRegen: rgba(0.0, 235.0, 140.0)
    )
}

public func drawTrackProTheme(
    canvas: DashCanvas,
    powerFX: PowerFXState,
    reactiveFX: ReactiveThemeState,
    s: TelemetrySnapshot
) {
    let pal = makeTrackPalette()
    let ctx = beginReactiveThemeFrame(
        themeKey: "track",
        canvas: canvas,
        state: reactiveFX,
        powerFX: powerFX,
        s: s
    )
    let stage = resolveResponsiveStage(ctx: ctx, policy: UpperLayoutPolicy.expandHeroWhenNoNav)
    let m = ctx.metrics

    // Pure black outer canvas keeps native keepouts strictly R+G+B == 0 (or full-bleed custom static wallpaper)
    let hasWallpaper = drawThemeBackdrop(canvas: canvas, ctx: ctx, fallbackOuterColor: rgba(0.0, 0.0, 0.0))

    canvas.save()
    canvas.clipOutKeepouts()

    let wr = stage.workRect
    if !hasWallpaper {
        canvas.fillLinearGradient(
            rect: wr,
            x1: wr.minX, y1: wr.minY, x2: wr.maxX, y2: wr.maxY,
            colors: [rgba(10.0, 11.0, 14.0), rgba(4.0, 5.0, 7.0)]
        )
    }

    // 1. Dynamic Navigation Viewport (mounts in-place & mirrors automatically on top-left keepout!)
    drawNavViewportWidget(
        canvas: canvas,
        slot: stage.navSlot,
        slideOffsetX: stage.navSlideOffsetX,
        ctx: ctx,
        pal: pal,
        frameStyle: NavFrameStyle.sportBezel
    )

    let heroX0 = stage.upperHeroSlot.rect.minX + mWx(m, 4.0)
    let heroW = dMax(140.0, stage.upperHeroSlot.rect.width - mWx(m, 8.0))
    let barTopY = wr.minY + mHy(m, 10.0)
    let barH = mHy(m, 40.0)

    // 2. 26-Block Slanted Shift-Light Speed Bar (expands full width when cruising, contracts cleanly when navigating)
    let skew = mWx(m, 5.0)
    let barRect = DashRect(x: heroX0, y: barTopY, width: dMax(80.0, heroW - skew), height: barH)
    let blocks = m.isCompactScreen ? 18 : 26
    let spacing = mWx(m, 4.0)
    let blockW = dMax(2.0, (barRect.width - spacing * toDouble(blocks - 1)) / toDouble(blocks))
    let frac = ctx.fx.speedFrac

    for i in 0..<blocks {
        let t = toDouble(i + 1) / toDouble(blocks)
        let lit = (t <= frac + 0.005) && s.speedKmh > 0.3
        let x = barRect.minX + toDouble(i) * (blockW + spacing)
        let hRatio = 0.56 + 0.44 * t
        let bh = barRect.height * hRatio
        let y = barRect.maxY - bh

        let path = DashPath()
        path.moveTo(x + skew, y)
        path.lineTo(x + blockW + skew, y)
        path.lineTo(x + blockW, y + bh)
        path.lineTo(x, y + bh)
        path.close()

        let color: DashColor
        if !lit {
            color = pal.trackFill
        } else if t < 0.45 {
            color = pal.accentRegen
        } else if t < 0.72 {
            color = pal.accentPrimary
        } else {
            color = pal.accentDanger
        }
        canvas.fillPath(path: path, color: color)
    }

    let maxS = iMax(20, toInt(s.maxScaleKmh))
    let stepS = maxS == 25 ? 5 : iMax(10, maxS / 4)
    var v = 0
    while v <= maxS {
        let t = toDouble(v) / toDouble(maxS)
        let x = barRect.minX + t * barRect.width
        canvas.drawText(
            text: "\(v)", x: x, y: barRect.maxY + mHy(m, 12.0),
            size: mSp(m, 11.5), weight: DashFontWeight.bold, color: pal.textMuted,
            align: DashTextAlign.center, monoDigits: true
        )
        v += stepS
    }

    // 3. Frameless Racing Tenths Speed Cluster (Spec v3.2: open MoTeC cluster, zero web card boxes!)
    let panelTopY = barRect.maxY + mHy(m, 26.0)
    let bottomStripTopY = wr.maxY - mHy(m, 96.0)
    let panelBotY = bottomStripTopY - mHy(m, 12.0)
    let speedPanel = DashRect(x: heroX0, y: panelTopY, width: heroW, height: dMax(90.0, panelBotY - panelTopY))
    canvas.drawLine(
        x1: heroX0, y1: panelTopY - mHy(m, 4.0),
        x2: heroX0 + heroW, y2: panelTopY - mHy(m, 4.0),
        color: rgba(255.0, 255.0, 255.0, 0.11), width: mLine(m, 1.4)
    )

    let srcInfo = sourceIndicator(s: s, darkStyle: true)
    let topInfoY = speedPanel.minY + mHy(m, 18.0)
    canvas.fillCircle(cx: speedPanel.minX + mWx(m, 8.0), cy: topInfoY, radius: mPx(m, 4.0), color: srcInfo.color)
    canvas.drawText(
        text: srcInfo.label, x: speedPanel.minX + mWx(m, 18.0), y: topInfoY,
        size: mSp(m, 12.5), weight: DashFontWeight.bold, color: pal.textSecondary,
        align: DashTextAlign.left, monoDigits: true
    )
    canvas.drawText(
        text: snapshotClockText(s), x: speedPanel.maxX - mWx(m, 8.0), y: topInfoY,
        size: mSp(m, 15.5), weight: DashFontWeight.heavy, color: pal.textPrimary,
        align: DashTextAlign.right, monoDigits: true
    )

    let whole = iMax(0, toInt(s.speedKmh))
    let fracDigit = iClamp(toInt((dMax(0.0, s.speedKmh) - toDouble(whole)) * 10.0), 0, 9)
    let isCompactHero = speedPanel.width < mWx(m, 420.0)
    let mainSz = mSp(m, isCompactHero ? 116.0 : 148.0)
    let decSz = mSp(m, isCompactHero ? 40.0 : 52.0)
    let splitX = speedPanel.minX + speedPanel.width * (isCompactHero ? 0.54 : 0.56)
    let numCy = speedPanel.midY + mHy(m, 8.0)

    canvas.drawText(
        text: fmtInt2(whole), x: splitX, y: numCy,
        size: mainSz, weight: DashFontWeight.heavy, color: pal.textPrimary,
        align: DashTextAlign.right, monoDigits: true
    )
    canvas.drawText(
        text: ".\(fracDigit)", x: splitX + mWx(m, 6.0), y: numCy + mainSz * 0.18,
        size: decSz, weight: DashFontWeight.bold, color: pal.accentPrimary,
        align: DashTextAlign.left, monoDigits: true
    )
    canvas.drawText(
        text: "KM/H", x: speedPanel.maxX - mWx(m, 20.0), y: speedPanel.minY + mHy(m, 54.0),
        size: mSp(m, 19.0), weight: DashFontWeight.heavy, color: pal.textMuted, align: DashTextAlign.right
    )

    let bat = ctx.battery
    let batColor: DashColor
    if let p = bat.percent {
        batColor = p <= 20 ? pal.accentDanger : (p <= 40 ? pal.accentPrimary : pal.accentRegen)
    } else {
        batColor = pal.textMuted
    }
    if let vt = bat.voltageText {
        canvas.drawText(
            text: vt, x: speedPanel.maxX - mWx(m, 20.0), y: speedPanel.maxY - mHy(m, 44.0),
            size: mSp(m, 17.5), weight: DashFontWeight.heavy, color: pal.accentSecondary,
            align: DashTextAlign.right, monoDigits: true
        )
        canvas.drawText(
            text: bat.compactLabel, x: speedPanel.maxX - mWx(m, 20.0), y: speedPanel.maxY - mHy(m, 20.0),
            size: mSp(m, 13.0), weight: DashFontWeight.bold, color: batColor,
            align: DashTextAlign.right, monoDigits: true
        )
    } else {
        canvas.drawText(
            text: bat.compactLabel, x: speedPanel.maxX - mWx(m, 20.0), y: speedPanel.maxY - mHy(m, 22.0),
            size: mSp(m, 13.5), weight: DashFontWeight.bold, color: batColor,
            align: DashTextAlign.right, monoDigits: true
        )
    }

    // 4. Unified Power W <-> Longitudinal G Load Card (replaces separate Power card + redundant G bar!)
    let rightFreeX0 = speedPanel.maxX + mWx(m, 12.0)
    let rightFreeX1 = stage.lowerRightSlot.rect.maxX - mWx(m, 4.0)
    let loadCardRect: DashRect
    if rightFreeX1 - rightFreeX0 >= mWx(m, 150.0) {
        loadCardRect = DashRect(
            x: rightFreeX0,
            y: dMax(panelTopY, stage.midLoadSlot.rect.minY),
            width: rightFreeX1 - rightFreeX0,
            height: dMax(mHy(m, 74.0), panelBotY - dMax(panelTopY, stage.midLoadSlot.rect.minY))
        )
    } else {
        // Mirrored or bottom-right keepout layout: place compact load strip along lower section of speed panel!
        loadCardRect = DashRect(
            x: speedPanel.minX + mWx(m, 16.0),
            y: speedPanel.maxY - mHy(m, 56.0),
            width: dMax(100.0, speedPanel.width * 0.56),
            height: mHy(m, 46.0)
        )
    }
    drawTrackUnifiedLoadCard(canvas: canvas, rect: loadCardRect, ctx: ctx, pal: pal, hasCardFrame: rightFreeX1 - rightFreeX0 >= mWx(m, 150.0))

    // 5. Bottom Racing Strip with Priority TPMS Double-Cell!
    let stripLeft = stage.lowerLeftSlot.rect.minX + mWx(m, 4.0)
    let stripRight = stage.lowerRightSlot.rect.maxX - mWx(m, 4.0)
    let stripRect = DashRect(
        x: stripLeft,
        y: bottomStripTopY,
        width: dMax(160.0, stripRight - stripLeft),
        height: mHy(m, 92.0)
    )
    drawTrackBottomStrip(canvas: canvas, stripRect: stripRect, ctx: ctx, pal: pal)

    canvas.restore()
}

private func drawTrackUnifiedLoadCard(
    canvas: DashCanvas,
    rect: DashRect,
    ctx: DashThemeContext,
    pal: DashThemePalette,
    hasCardFrame: Bool
) {
    let m = ctx.metrics
    let pm = dClamp(ctx.fx.powerMix, 0.0, 1.0)
    let gm = 1.0 - pm
    let outF = dClamp(ctx.fx.loadOutFrac, 0.0, 1.0)
    let regF = dClamp(ctx.fx.loadRegenFrac, 0.0, 1.0)
    let isReg = regF > 0.02 && regF >= outF

    if hasCardFrame {
        canvas.drawLine(
            x1: rect.minX, y1: rect.minY + mHy(m, 8.0),
            x2: rect.minX, y2: rect.maxY - mHy(m, 8.0),
            color: rgba(255.0, 255.0, 255.0, 0.12), width: mLine(m, 1.4)
        )
    }

    let padX = hasCardFrame ? mWx(m, 14.0) : mWx(m, 4.0)
    let topY = rect.minY + (hasCardFrame ? mHy(m, 18.0) : mHy(m, 10.0))

    if pm > 0.02 {
        let w = ctx.s.vehiclePowerWatts ?? ctx.fx.lastValidPowerWatts
        canvas.drawText(
            text: w < -15.0 ? "能量回收" : "实时功率",
            x: rect.minX + padX, y: topY,
            size: mSp(m, 11.5), weight: DashFontWeight.bold,
            color: withAlpha(w < -15.0 ? pal.accentRegen : pal.textMuted, pm),
            align: DashTextAlign.left
        )
        canvas.drawText(
            text: "\(roundInt(w)) W",
            x: rect.maxX - padX, y: topY + mHy(m, 4.0),
            size: mSp(m, 24.0), weight: DashFontWeight.heavy,
            color: withAlpha(w < -15.0 ? pal.accentRegen : pal.textPrimary, pm),
            align: DashTextAlign.right, monoDigits: true
        )
    }
    if gm > 0.02 {
        let g = ctx.s.longitudinalG
        let gStr = dAbs(g) < 0.03 ? "0.00G" : "\(fmtSigned2(g))G"
        canvas.drawText(
            text: g < -0.04 ? "纵向制动" : "纵向加速",
            x: rect.minX + padX, y: topY,
            size: mSp(m, 11.5), weight: DashFontWeight.bold,
            color: withAlpha(g < -0.04 ? pal.accentDanger : pal.textMuted, gm),
            align: DashTextAlign.left
        )
        canvas.drawText(
            text: gStr,
            x: rect.maxX - padX, y: topY + mHy(m, 4.0),
            size: mSp(m, 23.0), weight: DashFontWeight.heavy,
            color: withAlpha(g < -0.04 ? pal.accentDanger : pal.textPrimary, gm),
            align: DashTextAlign.right, monoDigits: true
        )
    }

    // Unified 14-segment Load Bar
    let barY = rect.maxY - (hasCardFrame ? mHy(m, 30.0) : mHy(m, 16.0))
    let barH = mHy(m, 14.0)
    let barW = dMax(40.0, rect.width - padX * 2.0)
    let segs = 14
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
        } else if t < 0.55 {
            col = pal.accentRegen
        } else if t < 0.80 {
            col = pal.accentPrimary
        } else {
            col = pal.accentDanger
        }
        canvas.fillRect(
            rect: DashRect(x: rect.minX + padX + toDouble(i) * (sw + gap), y: barY, width: sw, height: barH),
            color: col
        )
    }
}

private func drawTrackBottomStrip(
    canvas: DashCanvas,
    stripRect: DashRect,
    ctx: DashThemeContext,
    pal: DashThemePalette
) {
    let m = ctx.metrics
    let s = ctx.s
    let rngOrHead = resolveMetricSlot(blePrimary: MetricKind.vehicleRange, gpsFallback: MetricKind.compassHeading, ctx: ctx, pal: pal)
    let gap = mWx(m, 10.0)

    let cells: [TrackCellSpec]
    let showTPMS = hasPriorityTirePressure(ctx)
    if showTPMS {
        // Priority TPMS occupies a dedicated double-width safety cell on the right!
        cells = [
            TrackCellSpec(title: s.usesVehicleTripDistance ? "原车里程" : "本次里程", value: fmt1(s.displayedTripDistanceKm), unit: "km", color: pal.textPrimary),
            TrackCellSpec(title: "最高车速", value: fmt1(s.maxSpeedKmh), unit: "km/h", color: pal.accentWarn),
            TrackCellSpec(title: rngOrHead.label, value: rngOrHead.value, unit: rngOrHead.unit, color: pal.accentRegen)
        ]
    } else {
        cells = [
            TrackCellSpec(title: s.usesVehicleTripDistance ? "原车里程" : "本次里程", value: fmt1(s.displayedTripDistanceKm), unit: "km", color: pal.textPrimary),
            TrackCellSpec(title: "最高车速", value: fmt1(s.maxSpeedKmh), unit: "km/h", color: pal.accentWarn),
            TrackCellSpec(title: "平均车速", value: fmt1(s.avgSpeedKmh), unit: "km/h", color: pal.accentSecondary),
            TrackCellSpec(title: rngOrHead.label, value: rngOrHead.value, unit: rngOrHead.unit, color: pal.accentRegen)
        ]
    }

    let totalUnits = showTPMS ? 4.4 : toDouble(cells.count)
    let totalGaps = showTPMS ? 3.0 : toDouble(cells.count - 1)
    let unitW = dMax(50.0, (stripRect.width - gap * totalGaps) / totalUnits)

    canvas.drawLine(
        x1: stripRect.minX, y1: stripRect.minY + mHy(m, 4.0),
        x2: stripRect.maxX, y2: stripRect.minY + mHy(m, 4.0),
        color: rgba(255.0, 255.0, 255.0, 0.13), width: mLine(m, 1.5)
    )

    for i in 0..<cells.count {
        let cell = cells[i]
        let rect = DashRect(x: stripRect.minX + toDouble(i) * (unitW + gap), y: stripRect.minY, width: unitW, height: stripRect.height)
        if i > 0 {
            canvas.drawLine(
                x1: rect.minX - gap * 0.5, y1: rect.minY + mHy(m, 18.0),
                x2: rect.minX - gap * 0.5, y2: rect.maxY - mHy(m, 12.0),
                color: rgba(255.0, 255.0, 255.0, 0.10), width: mLine(m, 1.4)
            )
        }
        canvas.drawText(
            text: cell.title, x: rect.midX, y: rect.minY + mHy(m, 24.0),
            size: mSp(m, 12.0), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.center
        )
        let disp = cell.unit.isEmpty ? cell.value : "\(cell.value)"
        canvas.drawText(
            text: disp, x: rect.midX, y: rect.minY + mHy(m, 56.0),
            size: mSp(m, 23.0), weight: DashFontWeight.heavy, color: cell.color,
            align: DashTextAlign.center, monoDigits: true
        )
        if !cell.unit.isEmpty {
            canvas.drawText(
                text: cell.unit, x: rect.midX, y: rect.maxY - mHy(m, 10.0),
                size: mSp(m, 11.0), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.center
            )
        }
    }

    if showTPMS {
        let tpX = stripRect.minX + toDouble(cells.count) * (unitW + gap)
        let tpW = dMax(80.0, stripRect.maxX - tpX)
        let tpZone = DashRect(x: tpX, y: stripRect.minY, width: tpW, height: stripRect.height)
        canvas.drawLine(
            x1: tpZone.minX - gap * 0.5, y1: tpZone.minY + mHy(m, 18.0),
            x2: tpZone.minX - gap * 0.5, y2: tpZone.maxY - mHy(m, 12.0),
            color: rgba(255.0, 255.0, 255.0, 0.10), width: mLine(m, 1.4)
        )
        canvas.drawText(
            text: "胎压胎温",
            x: tpZone.minX + mWx(m, 4.0), y: tpZone.minY + mHy(m, 24.0),
            size: mSp(m, 11.5), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.left
        )
        let innerTP = DashRect(
            x: tpZone.minX + mWx(m, 4.0),
            y: tpZone.minY + mHy(m, 38.0),
            width: dMax(60.0, tpZone.width - mWx(m, 8.0)),
            height: dMax(mHy(m, 42.0), tpZone.height - mHy(m, 44.0))
        )
        drawTirePressureWidget(canvas: canvas, rect: innerTP, ctx: ctx, pal: pal, showFrame: false)
    }
}
