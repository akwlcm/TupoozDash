// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// @ninebot-theme
// id: motosport
// swiftCase: motoSport
// kotlinCase: MOTO_SPORT
// tier: official
// order: 40
// name: Moto Sport
// shortTag: 机车 TFT 运动
// subtitle: 机车运动 TFT · 172pt 主车速 · 动态能量梯尺
// description: 机车全彩 TFT 座舱风格：高挑斜体超大车速搭配经典弧形拐角三色渐升速度带、右上角斜切实车档位徽章（支持切档动效）与 20 段锥形功率/纵向 G 量程弧，左侧配备可随导航热插拔动态折叠的 9 阶斜切电量阶梯柱与紧凑胎压栏。
// author: @Fancy
// authorUrl: https://github.com/zyfzsi
// appearance: dark
// brands: all
// screens: all
// tags: racing, mechanical
// entry: drawMotoSportTheme
// reactive: true
// navigation: true
// mapBackdrop: true
// continuousDynamic: false
// usesGear: true
// customWallpaper: true
// legacyAliases: bmw

// MARK: - Theme 4: Moto Sport TFT (Enlarged Center Gauges + Collapsible Left Energy Ladder + Original Speed Band)
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.

public struct MotoPalette: Equatable, Sendable {
    public let cyan: DashColor
    public let cyanSoft: DashColor
    public let lime: DashColor
    public let orange: DashColor
    public let crimson: DashColor
    public let white: DashColor
    public let muted: DashColor
    public let label: DashColor
}

public struct MotoCapsuleSpec: Equatable, Sendable {
    public let label: String
    public let value: String
    public let unit: String
    public let accent: DashColor
}

private func makeMotoThemePalette(_ p: MotoPalette) -> DashThemePalette {
    return DashThemePalette(
        isDark: true,
        bgPrimary: rgba(8.0, 11.0, 16.0),
        surfaceFill: rgba(16.0, 22.0, 32.0),
        surfaceStroke: rgba(24.0, 216.0, 245.0, 0.35),
        trackFill: rgba(150.0, 164.0, 180.0, 0.22),
        textPrimary: p.white,
        textSecondary: p.label,
        textMuted: p.muted,
        accentPrimary: p.cyan,
        accentSecondary: p.lime,
        accentWarn: p.orange,
        accentDanger: p.crimson,
        accentRegen: p.lime
    )
}

public func drawMotoSportTheme(
    canvas: DashCanvas,
    powerFX: PowerFXState,
    reactiveFX: ReactiveThemeState,
    s: TelemetrySnapshot
) {
    let pal = MotoPalette(
        cyan: rgba(24.0, 216.0, 245.0),
        cyanSoft: rgba(24.0, 216.0, 245.0, 0.32),
        lime: rgba(156.0, 232.0, 44.0),
        orange: rgba(255.0, 128.0, 26.0),
        crimson: rgba(255.0, 36.0, 52.0),
        white: rgba(246.0, 250.0, 255.0),
        muted: rgba(150.0, 166.0, 186.0),
        label: rgba(196.0, 208.0, 224.0)
    )
    let themePal = makeMotoThemePalette(pal)
    let ctx = beginReactiveThemeFrame(
        themeKey: "motosport",
        canvas: canvas,
        state: reactiveFX,
        powerFX: powerFX,
        s: s
    )
    let stage = resolveResponsiveStage(ctx: ctx, policy: UpperLayoutPolicy.expandHeroWhenNoNav)
    let m = ctx.metrics
    let sp = ctx.screen

    // Pure black outer canvas keeps native keepouts strictly R+G+B == 0 (or full-bleed custom static wallpaper)
    let hasWallpaper = drawThemeBackdrop(canvas: canvas, ctx: ctx, fallbackOuterColor: rgba(0.0, 0.0, 0.0))

    canvas.save()
    canvas.clipOutKeepouts()

    let wr = stage.workRect
    if !hasWallpaper {
        canvas.fillLinearGradient(
            rect: wr,
            x1: wr.midX, y1: wr.minY, x2: wr.midX, y2: wr.maxY,
            colors: [rgba(14.0, 19.0, 26.0), rgba(8.0, 11.0, 16.0), rgba(12.0, 16.0, 23.0)]
        )
    }
    canvas.drawRadialGlow(
        cx: stage.upperHeroSlot.rect.minX + stage.upperHeroSlot.rect.width * 0.50,
        cy: wr.minY + mHy(m, 146.0),
        radius: mPx(m, 320.0),
        innerColor: rgba(30.0, 64.0, 96.0, 0.22),
        outerColor: rgba(8.0, 11.0, 16.0, 0.0)
    )

    // 1. Dynamic Navigation Viewport (mounts in-place & mirrors automatically on top-left keepout)
    drawNavViewportWidget(
        canvas: canvas,
        slot: stage.navSlot,
        slideOffsetX: stage.navSlideOffsetX,
        ctx: ctx,
        pal: themePal,
        frameStyle: NavFrameStyle.seamlessVignette
    )

    let maxScale = dMax(25.0, s.maxScaleKmh)
    let orangeSpeed = maxScale * 0.75
    let redSpeed = maxScale * 0.875

    // 2. Compact Header Row + Higher Cyan Divider (`y = 104` on 5-inch) so the middle cockpit stretches taller!
    let heroR = stage.upperHeroSlot.rect
    let leftWingAlpha = heroR.width >= mWx(m, 480.0) ? dClamp(1.0 - stage.navMixEase * 1.35, 0.0, 1.0) : 0.0
    drawMotoHeader(canvas: canvas, heroRect: heroR, leftWingAlpha: leftWingAlpha, ctx: ctx, pal: pal)

    let divY = heroR.minY + mHy(m, 56.0)
    drawMotoHorizontalCyanDivider(
        canvas: canvas,
        y: divY,
        startX: heroR.minX + mWx(m, 16.0),
        endX: heroR.maxX - mWx(m, 8.0)
    )

    // 3. Vertically Expanded Middle Cockpit (`y = 104..297` on 5-inch):
    //    - Left: Pluggable 9-Rung Slanted Energy / Pace Ladder (collapses dynamically when Navigation mounts!)
    //    - Center: Enlarged `172pt` (`skew: 0.19`) Hero Speed + bottom-right `km/h`
    //    - Right: Enlarged `63px` radius `drawPowerArc` Power / G Gauge
    let isCompactHero = heroR.width < mWx(m, 450.0)
    let isSmallScreen = sp.width <= 520.0
    let gaugeR = mPx(m, isCompactHero ? 49.0 : 63.0)
    let gaugeCx = heroR.maxX - gaugeR - mWx(m, isCompactHero ? 24.0 : 18.0)
    let gaugeCy = divY + mHy(m, isCompactHero ? 88.0 : 94.0)

    let speedRightX = isCompactHero
        ? dMin(heroR.minX + heroR.width * 0.44, gaugeCx - gaugeR - mWx(m, 64.0))
        : dMin(heroR.minX + heroR.width * (isSmallScreen ? 0.632 : 0.618), gaugeCx - gaugeR - mWx(m, isSmallScreen ? 78.0 : 88.0))
    let speedCy = divY + mHy(m, isCompactHero ? 82.0 : 91.0)
    let speedText = dashboardSpeedText(s)
    let speedBasePt = isCompactHero
        ? (strLen(speedText) >= 3 ? 108.0 : 138.0)
        : (isSmallScreen
            ? (strLen(speedText) >= 3 ? 116.0 : 148.0)
            : (strLen(speedText) >= 3 ? 134.0 : 172.0))
    let speedBottomY = speedCy + mSp(m, speedBasePt) * 0.3524

    if leftWingAlpha > 0.02 {
        let slideX = -mWx(m, 32.0) * stage.navMixEase
        drawMotoCollapsibleEnergyWing(
            canvas: canvas,
            x0: heroR.minX + mWx(m, 14.0) + slideX,
            topY: divY + mHy(m, 17.0),
            bottomY: speedBottomY,
            alpha: leftWingAlpha,
            maxScale: maxScale,
            ctx: ctx,
            pal: pal
        )
    }

    drawMotoHeroSpeed(
        canvas: canvas,
        rightX: speedRightX,
        cy: speedCy,
        gaugeLeftX: gaugeCx - gaugeR,
        compact: isCompactHero,
        ctx: ctx,
        orangeSpeed: orangeSpeed,
        redSpeed: redSpeed,
        pal: pal
    )

    drawMotoPowerGauge(
        canvas: canvas,
        cx: gaugeCx,
        cy: gaugeCy,
        radius: gaugeR,
        compact: isCompactHero,
        ctx: ctx,
        pal: pal
    )

    // 4. Original Full-Width Rising Ramp Speed Band (anchored slightly lower to give the middle gauges maximum vertical room)
    let bandLeft = stage.lowerLeftSlot.rect.minX + mWx(m, 16.0)
    let bandRight = stage.lowerRightSlot.rect.maxX - mWx(m, 18.0)
    let ribbonBottomY = wr.maxY - mHy(m, 66.0)
    let highTrackY = ribbonBottomY - mHy(m, 84.0)
    let lowTrackY = ribbonBottomY - mHy(m, 32.0)

    drawMotoFullWidthBottomSpeedBand(
        canvas: canvas,
        bandLeft: bandLeft,
        bandRight: bandRight,
        lowTrackY: lowTrackY,
        highTrackY: highTrackY,
        ribbonBottomY: ribbonBottomY,
        ctx: ctx,
        maxScale: maxScale,
        orangeSpeed: orangeSpeed,
        redSpeed: redSpeed,
        pal: pal
    )

    // 5. Bottom Frameless Info Strip + Compact Priority TPMS
    let capRect = DashRect(
        x: stage.lowerLeftSlot.rect.minX + mWx(m, 12.0),
        y: ribbonBottomY + mHy(m, 10.0),
        width: dMax(160.0, (stage.lowerRightSlot.rect.maxX - mWx(m, 12.0)) - (stage.lowerLeftSlot.rect.minX + mWx(m, 12.0))),
        height: mHy(m, 44.0)
    )
    drawMotoBottomCapsules(canvas: canvas, rect: capRect, ctx: ctx, pal: pal, themePal: themePal)

    canvas.restore()
}

private func makeMotoSlantedRectPath(x: Double, y: Double, width: Double, height: Double, slantDx: Double) -> DashPath {
    let p = DashPath()
    p.moveTo(x + slantDx, y)
    p.lineTo(x + width + slantDx, y)
    p.lineTo(x + width, y + height)
    p.lineTo(x, y + height)
    p.close()
    return p
}

private func drawMotoSportSlashes(canvas: DashCanvas, ox: Double, oy: Double, stripeWidth: Double, height: Double, slant: Double, pal: MotoPalette) {
    let colors: [DashColor] = [pal.cyan, pal.lime, pal.orange]
    for i in 0..<colors.count {
        let bx = ox + toDouble(i) * (stripeWidth + 2.0)
        let path = makeMotoSlantedRectPath(x: bx, y: oy, width: stripeWidth, height: height, slantDx: slant)
        canvas.fillPath(path: path, color: colors[i])
    }
}

private func drawMotoHorizontalCyanDivider(canvas: DashCanvas, y: Double, startX: Double, endX: Double) {
    let w = dMax(20.0, endX - startX)
    canvas.fillLinearGradient(
        rect: DashRect(x: startX, y: y - 1.0, width: w, height: 8.0),
        x1: startX, y1: y, x2: startX, y2: y + 7.0,
        colors: [rgba(24.0, 216.0, 245.0, 0.18), rgba(24.0, 216.0, 245.0, 0.0)]
    )
    canvas.fillLinearGradient(
        rect: DashRect(x: startX, y: y - 1.1, width: w, height: 2.2),
        x1: startX, y1: y, x2: endX, y2: y,
        colors: [
            rgba(24.0, 216.0, 245.0, 0.10),
            rgba(24.0, 216.0, 245.0, 0.92),
            rgba(24.0, 216.0, 245.0, 0.92),
            rgba(24.0, 216.0, 245.0, 0.12)
        ],
        locations: [0.0, 0.14, 0.84, 1.0]
    )
}

private func drawMotoHeader(
    canvas: DashCanvas,
    heroRect: DashRect,
    leftWingAlpha: Double,
    ctx: DashThemeContext,
    pal: MotoPalette
) {
    let m = ctx.metrics
    let s = ctx.s
    let x0 = heroRect.minX + mWx(m, 16.0)
    let x1 = heroRect.maxX - mWx(m, 10.0)
    let row1Y = heroRect.minY + mHy(m, 20.0)
    let row2Y = heroRect.minY + mHy(m, 43.0)
    let isCompact = heroRect.width < mWx(m, 450.0)

    drawMotoSportSlashes(
        canvas: canvas,
        ox: x0, oy: row1Y - mHy(m, 10.0),
        stripeWidth: mWx(m, 6.8), height: mHy(m, 20.0), slant: mWx(m, 5.6),
        pal: pal
    )
    canvas.drawText(
        text: snapshotClockText(s), x: x0 + mWx(m, 36.0), y: row1Y,
        size: mSp(m, 20.0), weight: DashFontWeight.heavy, color: pal.white,
        align: DashTextAlign.left, monoDigits: true, skew: 0.08
    )

    let src = sourceIndicator(s: s, darkStyle: true)
    canvas.fillCircle(cx: x0 + mWx(m, 5.0), cy: row2Y, radius: mPx(m, 4.0), color: src.color)
    canvas.drawText(
        text: src.label, x: x0 + mWx(m, 15.0), y: row2Y,
        size: mSp(m, 13.5), weight: DashFontWeight.bold, color: pal.label,
        align: DashTextAlign.left, monoDigits: true
    )

    if !isCompact {
        let midX = heroRect.midX - mWx(m, 12.0)
        canvas.drawText(
            text: s.usesVehicleTripDistance ? "原车" : "里程",
            x: midX - mWx(m, 86.0), y: row1Y + mHy(m, 1.0),
            size: mSp(m, 14.5), weight: DashFontWeight.bold, color: pal.label, align: DashTextAlign.left
        )
        let tripKm = dMax(0.0, s.displayedTripDistanceKm)
        let tripStr = tripKm >= 100.0 ? fmt1(tripKm) : fmt2(tripKm)
        canvas.drawText(
            text: tripStr, x: midX + mWx(m, 62.0), y: row1Y,
            size: mSp(m, 26.0), weight: DashFontWeight.heavy, color: pal.white,
            align: DashTextAlign.right, monoDigits: true, skew: 0.10
        )
        canvas.drawText(
            text: "km", x: midX + mWx(m, 68.0), y: row1Y + mHy(m, 3.5),
            size: mSp(m, 13.5), weight: DashFontWeight.bold, color: pal.muted, align: DashTextAlign.left
        )
        canvas.drawText(
            text: "航向 \(s.compassLabel) \(fmtDeg3(s.headingDegrees))°",
            x: midX - mWx(m, 86.0), y: row2Y,
            size: mSp(m, 13.5), weight: DashFontWeight.bold, color: pal.muted,
            align: DashTextAlign.left, monoDigits: true
        )
    }

    // Right Header:
    // - When Left Energy Wing is hidden (during Navigation), displays full Battery % + Live Voltage (`79.4V 55km`) so nothing is ever lost.
    // - When Left Energy Wing is visible (Cruise), highlights Remaining Range / Voltage cleanly without duplicating giant SOC twice!
    let bat = ctx.battery
    let compactBatAlpha = bat.hasData ? dClamp(1.0 - leftWingAlpha, 0.0, 1.0) : 1.0
    let cruiseHeaderAlpha = bat.hasData ? leftWingAlpha : 0.0

    if cruiseHeaderAlpha > 0.02 {
        if let rng = s.vehicleRangeKm {
            canvas.drawText(
                text: "\(fmt0(rng))", x: x1 - mWx(m, 32.0), y: row1Y,
                size: mSp(m, 23.0), weight: DashFontWeight.heavy, color: withAlpha(pal.lime, cruiseHeaderAlpha),
                align: DashTextAlign.right, monoDigits: true, skew: 0.08
            )
            canvas.drawText(
                text: "km", x: x1, y: row1Y + mHy(m, 2.0),
                size: mSp(m, 13.0), weight: DashFontWeight.bold, color: withAlpha(pal.label, cruiseHeaderAlpha),
                align: DashTextAlign.right
            )
            let subTxt = bat.voltageText != nil ? "续航 · \(bat.voltageText ?? "")" : "预估剩余续航"
            canvas.drawText(
                text: subTxt, x: x1, y: row2Y,
                size: mSp(m, 13.5), weight: DashFontWeight.bold, color: withAlpha(pal.cyan, cruiseHeaderAlpha),
                align: DashTextAlign.right, monoDigits: true
            )
        } else {
            let vMain = bat.voltageText ?? bat.percentText
            canvas.drawText(
                text: vMain, x: x1, y: row1Y,
                size: mSp(m, 21.0), weight: DashFontWeight.heavy, color: withAlpha(pal.cyan, cruiseHeaderAlpha),
                align: DashTextAlign.right, monoDigits: true
            )
            canvas.drawText(
                text: "极速 \(fmt1(s.maxSpeedKmh)) km/h", x: x1, y: row2Y,
                size: mSp(m, 13.5), weight: DashFontWeight.bold, color: withAlpha(pal.orange, cruiseHeaderAlpha),
                align: DashTextAlign.right, monoDigits: true
            )
        }
    }

    if compactBatAlpha > 0.02 {
        let batColor: DashColor
        if let p = bat.percent {
            batColor = p <= 15 ? pal.crimson : (p <= 30 ? pal.orange : pal.lime)
        } else if bat.voltageText != nil {
            batColor = pal.cyan
        } else {
            batColor = pal.muted
        }

        canvas.drawText(
            text: bat.percentText, x: x1 - mWx(m, 38.0), y: row1Y,
            size: mSp(m, 21.0), weight: DashFontWeight.heavy,
            color: withAlpha(bat.percent != nil ? pal.white : pal.muted, compactBatAlpha),
            align: DashTextAlign.right, monoDigits: true
        )
        canvas.drawText(
            text: bat.tag, x: x1, y: row1Y + mHy(m, 1.0),
            size: mSp(m, 13.0), weight: DashFontWeight.bold, color: withAlpha(batColor, compactBatAlpha), align: DashTextAlign.right
        )

        let secondLine: String
        let secondCol: DashColor
        if let vt = bat.voltageText {
            if let rng = s.vehicleRangeKm {
                secondLine = "\(vt)  \(fmt0(rng))km"
            } else {
                secondLine = "电压 \(vt)"
            }
            secondCol = pal.cyan
        } else {
            if let rng = s.vehicleRangeKm {
                secondLine = "续航 \(fmt0(rng)) km"
                secondCol = rgba(182.0, 236.0, 150.0)
            } else {
                secondLine = "极速 \(fmt1(s.maxSpeedKmh)) km/h"
                secondCol = pal.label
            }
        }
        canvas.drawText(
            text: secondLine, x: x1, y: row2Y,
            size: mSp(m, 14.0), weight: DashFontWeight.bold, color: withAlpha(secondCol, compactBatAlpha),
            align: DashTextAlign.right, monoDigits: true
        )
    }
}

/// Pluggable Left Cockpit Wing using the iconic original Moto Sport 9-rung stepped slanted silhouette!
/// - With vehicle battery / BMS / Xiaoha / voltage (`bat.hasData`): renders Practical Vehicle Energy & Live Voltage Ladder (`100 / 50 / 0`).
/// - In pure GPS-only mode (`!bat.hasData`): automatically morphs into a Live Speed Pace Ladder (`配速 Δ`) so it is never stuck at `--`.
/// - Smoothly collapses & hides (`alpha -> 0`) when the Navigation Map widget mounts on the left!
private func drawMotoCollapsibleEnergyWing(
    canvas: DashCanvas,
    x0: Double,
    topY: Double,
    bottomY: Double,
    alpha: Double,
    maxScale: Double,
    ctx: DashThemeContext,
    pal: MotoPalette
) {
    let m = ctx.metrics
    let s = ctx.s
    let bat = ctx.battery
    let a = dClamp(alpha, 0.0, 1.0)
    guard a > 0.02 else { return }

    let rungs = 9
    let rungTopY = topY + mHy(m, 21.0)
    let ladderH = dMax(mHy(m, 72.0), bottomY - rungTopY)
    let gap = ladderH * 0.036
    let rungH = (ladderH - gap * toDouble(rungs - 1)) / toDouble(rungs)
    let rightX = x0 + mWx(m, 86.0)
    let headerRightX = rightX

    if bat.hasData {
        let frac: Double
        let valText: String
        let valColor: DashColor
        if let p = bat.percent {
            frac = dClamp(toDouble(p) / 100.0, 0.0, 1.0)
            valText = "\(p)%"
            valColor = p <= 15 ? pal.crimson : (p <= 30 ? pal.orange : pal.lime)
        } else {
            frac = dClamp(ctx.fx.batFrac, 0.15, 1.0)
            valText = bat.voltageText ?? "--"
            valColor = pal.cyan
        }

        canvas.drawText(
            text: bat.tag, x: x0, y: topY,
            size: mSp(m, 14.0), weight: DashFontWeight.heavy, color: withAlpha(pal.white, a), align: DashTextAlign.left
        )
        canvas.drawText(
            text: valText, x: headerRightX, y: topY - mHy(m, 0.5),
            size: mSp(m, 18.0), weight: DashFontWeight.heavy, color: withAlpha(valColor, a),
            align: DashTextAlign.right, monoDigits: true, skew: 0.08
        )

        let litCount = iMax(frac > 0.02 ? 1 : 0, roundInt(frac * toDouble(rungs)))
        let lowWarn = (bat.percent ?? 100) <= 20

        for i in 0..<rungs {
            let fromBottom = (rungs - 1) - i
            let y = rungTopY + toDouble(i) * (rungH + gap)
            let wFrac = toDouble(fromBottom) / toDouble(rungs - 1)
            let leftX = x0 + mWx(m, 55.0 - wFrac * 55.0)
            let isLit = fromBottom < litCount

            let fill: DashColor
            if !isLit {
                fill = rgba(150.0, 164.0, 180.0, 0.22 * a)
            } else if lowWarn {
                fill = withAlpha(fromBottom == 0 ? pal.crimson : pal.orange, a)
            } else if fromBottom >= 6 {
                fill = withAlpha(pal.lime, a)
            } else if fromBottom >= 2 {
                fill = withAlpha(pal.cyan, a)
            } else {
                fill = withAlpha(pal.orange, a)
            }

            let path = DashPath()
            path.moveTo(leftX + mWx(m, 3.2), y)
            path.lineTo(rightX, y)
            path.lineTo(rightX, y + rungH)
            path.lineTo(leftX, y + rungH)
            path.close()

            canvas.save()
            if isLit {
                canvas.setShadow(blur: mPx(m, 6.0), color: withAlpha(fill, 0.52))
            }
            canvas.fillPath(path: path, color: fill)
            canvas.restore()
        }
    } else {
        // Pure GPS-only fallback: Live Speed Pace Ladder (`配速` + `Δ km/h` vs Avg Speed)
        let delta = s.speedKmh - s.avgSpeedKmh
        let prefix = delta >= 0.05 ? "+" : (delta <= -0.05 ? "-" : "")
        let deltaCol = delta >= 0.0 ? pal.cyan : pal.orange
        canvas.drawText(
            text: "配速", x: x0, y: topY,
            size: mSp(m, 14.0), weight: DashFontWeight.heavy, color: withAlpha(pal.white, a), align: DashTextAlign.left
        )
        canvas.drawText(
            text: "\(prefix)\(fmt1(dAbs(delta)))", x: headerRightX, y: topY - mHy(m, 0.5),
            size: mSp(m, 17.5), weight: DashFontWeight.heavy, color: withAlpha(deltaCol, a),
            align: DashTextAlign.right, monoDigits: true, skew: 0.08
        )

        let speedRatio = dClamp(s.speedKmh / maxScale, 0.0, 1.0)
        let litCount = s.speedKmh > 0.5 ? iMax(1, roundInt(speedRatio * toDouble(rungs))) : 0

        for i in 0..<rungs {
            let fromBottom = (rungs - 1) - i
            let y = rungTopY + toDouble(i) * (rungH + gap)
            let wFrac = toDouble(fromBottom) / toDouble(rungs - 1)
            let leftX = x0 + mWx(m, 55.0 - wFrac * 55.0)
            let isLit = fromBottom < litCount

            let fill: DashColor
            if !isLit {
                fill = rgba(150.0, 164.0, 180.0, 0.22 * a)
            } else if fromBottom >= 7 {
                fill = withAlpha(pal.crimson, a)
            } else if fromBottom >= 5 {
                fill = withAlpha(pal.orange, a)
            } else {
                fill = withAlpha(pal.cyan, a)
            }

            let path = DashPath()
            path.moveTo(leftX + mWx(m, 3.2), y)
            path.lineTo(rightX, y)
            path.lineTo(rightX, y + rungH)
            path.lineTo(leftX, y + rungH)
            path.close()

            canvas.save()
            if isLit {
                canvas.setShadow(blur: mPx(m, 6.0), color: withAlpha(fill, 0.50))
            }
            canvas.fillPath(path: path, color: fill)
            canvas.restore()
        }
    }
}

private struct MotoGearStyle {
    let border: DashColor
    let fillEdge: DashColor
    let fillCenter: DashColor
    let glow: DashColor
}

private func motoEaseOutCubic(_ t: Double) -> Double {
    let u = 1.0 - dClamp(t, 0.0, 1.0)
    return 1.0 - u * u * u
}

private func resolveMotoGearStyle(label: String) -> MotoGearStyle {
    if label == "A" || label == "E" || label == "1" {
        return MotoGearStyle(
            border: rgba(62.0, 224.0, 78.0),
            fillEdge: rgba(14.0, 92.0, 32.0, 0.90),
            fillCenter: rgba(38.0, 154.0, 58.0, 0.96),
            glow: rgba(56.0, 228.0, 82.0)
        )
    } else if label == "D" || label == "C" || label == "2" {
        return MotoGearStyle(
            border: rgba(40.0, 138.0, 232.0),
            fillEdge: rgba(10.0, 58.0, 122.0, 0.90),
            fillCenter: rgba(24.0, 98.0, 182.0, 0.96),
            glow: rgba(48.0, 152.0, 248.0)
        )
    } else if label == "S" || label == "F" || label == "3" || label == "4" || label == "R" {
        return MotoGearStyle(
            border: rgba(226.0, 48.0, 60.0),
            fillEdge: rgba(98.0, 20.0, 32.0, 0.90),
            fillCenter: rgba(160.0, 38.0, 52.0, 0.96),
            glow: rgba(242.0, 56.0, 68.0)
        )
    }
    // P, X1, X2, N, and extended gears: crisp white-silver border + cool slate luminous fill
    return MotoGearStyle(
        border: rgba(240.0, 248.0, 255.0),
        fillEdge: rgba(66.0, 76.0, 89.0, 0.88),
        fillCenter: rgba(124.0, 136.0, 150.0, 0.94),
        glow: rgba(210.0, 228.0, 248.0)
    )
}

private func blendMotoGearStyle(_ a: MotoGearStyle, _ b: MotoGearStyle, _ k: Double) -> MotoGearStyle {
    let t = dClamp(k, 0.0, 1.0)
    return MotoGearStyle(
        border: mixColor(a.border, b.border, t),
        fillEdge: mixColor(a.fillEdge, b.fillEdge, t),
        fillCenter: mixColor(a.fillCenter, b.fillCenter, t),
        glow: mixColor(a.glow, b.glow, t)
    )
}

private func drawMotoGearGlyph(
    canvas: DashCanvas,
    label: String,
    centerX: Double,
    centerY: Double,
    badgeH: Double,
    alpha: Double,
    glow: DashColor
) {
    guard alpha > 0.01 && strLen(label) > 0 else { return }
    let isMultiChar = strLen(label) >= 2
    let fontSize = badgeH * (isMultiChar ? 0.50 : 0.62)
    let skew = 0.14
    // Compensate horizontal optical center for right-leaning italic text skew
    let drawX = centerX - fontSize * 0.36 * skew
    canvas.drawText(
        text: label,
        x: drawX,
        y: centerY,
        size: fontSize,
        weight: DashFontWeight.heavy,
        color: rgba(248.0, 252.0, 255.0, alpha),
        align: DashTextAlign.center,
        monoDigits: true,
        glowColor: withAlpha(glow, 0.42 * alpha),
        skew: skew
    )
}

/// Slanted parallelogram Moto TFT gear badge placed at the upper-right of the speed numerals
/// (above `km/h`), matching P / A / E / D / S / X1 / X2 colors with tactile shift animations.
func drawMotoGearBadge(
    canvas: DashCanvas,
    badgeX: Double,
    badgeY: Double,
    badgeW: Double,
    badgeH: Double,
    compact: Bool,
    ctx: DashThemeContext
) {
    let m = ctx.metrics
    let s = ctx.s
    let isLockedPark = (s.vehicleMainPowerOn == false && s.speedKmh < 0.5 && (s.bleConnected || ctx.signals.hasVehicleGear))
    let rawLabel = strLen(ctx.fx.activeGearLabel) > 0 ? ctx.fx.activeGearLabel : ctx.effectiveGear.label
    let label = isLockedPark ? "P" : rawLabel
    let alpha = isLockedPark ? 1.0 : dClamp(ctx.fx.gearMix, 0.0, 1.0)
    guard alpha > 0.02 && strLen(label) > 0 else { return }

    let prevLabel = ctx.fx.previousGearLabel
    let t = ctx.fx.gearShiftElapsedSec
    let isShifting = !isLockedPark && t < 0.68 && strLen(prevLabel) > 0 && prevLabel != label
    let pulse = isShifting ? dClamp(ctx.fx.gearShiftPulse, 0.0, 1.0) : 0.0
    let shiftDir = ctx.fx.gearShiftDirection

    let targetStyle = resolveMotoGearStyle(label: label)
    let curStyle: MotoGearStyle
    if isShifting {
        let prevStyle = resolveMotoGearStyle(label: prevLabel)
        curStyle = blendMotoGearStyle(prevStyle, targetStyle, motoEaseOutCubic(t / 0.24))
    } else {
        curStyle = targetStyle
    }

    let slantDx = badgeH * 0.165
    let centerX = badgeX + (badgeW + slantDx) * 0.5
    let centerY = badgeY + badgeH * 0.5
    let flashK = isShifting ? dClamp(1.0 - t / 0.22, 0.0, 1.0) : 0.0
    let flashSq = flashK * flashK

    // Tight mechanical pop scale on gear change (peaks ~1.10 at t=0.09s, settles by t=0.34s)
    var popScale = 1.0
    if isShifting && t < 0.34 {
        if t < 0.09 {
            popScale = 1.0 + 0.10 * dSin((t / 0.09) * DASH_PI * 0.5)
        } else {
            popScale = 1.0 + 0.10 * (1.0 - motoEaseOutCubic((t - 0.09) / 0.25))
        }
    }

    // 1. Subtle ambient backlight bloom behind the badge (flares briefly on gear shift)
    let bloomR = dMax(badgeW, badgeH) * (0.86 + 0.34 * pulse)
    let bloomAlpha = (0.16 + 0.42 * pulse) * alpha
    canvas.drawRadialGlow(
        cx: centerX,
        cy: centerY,
        radius: bloomR,
        innerColor: withAlpha(curStyle.glow, bloomAlpha),
        outerColor: rgba(0.0, 0.0, 0.0, 0.0)
    )

    // 2. Expanding slanted parallelogram shockwave echo on gear shift (t = 0.00..0.42s)
    if isShifting && t < 0.42 {
        let echoP = motoEaseOutCubic(t / 0.42)
        let expand = mPx(m, compact ? 7.5 : 10.0) * echoP
        let echoW = badgeW + expand * 2.0
        let echoH = badgeH + expand * 2.0
        let echoSlant = echoH * 0.165
        let echoX = centerX - (echoW + echoSlant) * 0.5
        let echoY = centerY - echoH * 0.5
        let echoAlpha = (1.0 - echoP) * (1.0 - echoP * 0.30) * 0.85 * alpha
        let echoPath = makeMotoSlantedRectPath(x: echoX, y: echoY, width: echoW, height: echoH, slantDx: echoSlant)
        canvas.save()
        canvas.setShadow(blur: mPx(m, 6.0), color: withAlpha(targetStyle.glow, echoAlpha * 0.75))
        canvas.strokePath(
            path: echoPath,
            color: withAlpha(targetStyle.border, echoAlpha),
            lineWidth: mLine(m, (compact ? 1.8 : 2.2) * (1.0 - 0.45 * echoP)),
            cap: DashLineCap.butt,
            join: DashLineJoin.miter,
            dash: nil
        )
        canvas.restore()
    }

    let boxPath = makeMotoSlantedRectPath(x: badgeX, y: badgeY, width: badgeW, height: badgeH, slantDx: slantDx)

    canvas.save()
    if popScale > 1.0005 {
        canvas.translate(dx: centerX, dy: centerY)
        canvas.scale(sx: popScale, sy: popScale)
        canvas.translate(dx: -centerX, dy: -centerY)
    }

    // 3. Clipped interior: luminous radial core + edge depth + specular sweep + rolling glyph
    canvas.save()
    canvas.clipPath(path: boxPath, evenOdd: false)

    let boundsRect = DashRect(x: badgeX - 2.0, y: badgeY - 2.0, width: badgeW + slantDx + 4.0, height: badgeH + 4.0)
    canvas.fillLinearGradient(
        rect: boundsRect,
        x1: centerX, y1: badgeY, x2: centerX, y2: badgeY + badgeH,
        colors: [
            withAlpha(curStyle.fillEdge, curStyle.fillEdge.a * alpha),
            withAlpha(mixColor(curStyle.fillEdge, rgba(6.0, 9.0, 14.0), 0.18), curStyle.fillEdge.a * alpha)
        ]
    )
    canvas.drawRadialGlow(
        cx: centerX,
        cy: centerY,
        radius: dMax(badgeW, badgeH) * 0.64,
        innerColor: withAlpha(curStyle.fillCenter, curStyle.fillCenter.a * alpha),
        outerColor: withAlpha(curStyle.fillEdge, 0.0)
    )
    if flashSq > 0.01 {
        canvas.fillRect(rect: boundsRect, color: withAlpha(targetStyle.border, 0.26 * flashSq * alpha))
    }

    // Feathered diagonal specular glass sheen sweeping left-to-right across the newly engaged badge
    if isShifting && t >= 0.04 && t < 0.40 {
        let sweepP = (t - 0.04) / 0.36
        let sweepAlpha = dSin(sweepP * DASH_PI) * 0.34 * alpha
        let ribbonW = badgeW * 0.48
        let ribbonX = badgeX - ribbonW + (badgeW + slantDx + ribbonW * 1.4) * sweepP
        let ribbonPath = makeMotoSlantedRectPath(
            x: ribbonX, y: badgeY - 2.0,
            width: ribbonW, height: badgeH + 4.0,
            slantDx: slantDx * 1.15
        )
        canvas.save()
        canvas.clipPath(path: ribbonPath, evenOdd: false)
        canvas.fillLinearGradient(
            rect: boundsRect,
            x1: ribbonX, y1: centerY,
            x2: ribbonX + ribbonW, y2: centerY,
            colors: [
                rgba(255.0, 255.0, 255.0, 0.0),
                rgba(255.0, 255.0, 255.0, sweepAlpha),
                rgba(255.0, 255.0, 255.0, 0.0)
            ],
            locations: [0.0, 0.5, 1.0]
        )
        canvas.restore()
    }

    // Directional vertical glyph roll (upshift rises from below; downshift drops from above)
    if isShifting && t < 0.26 {
        let dirSign = shiftDir >= 0 ? 1.0 : -1.0
        if t < 0.14 {
            let outP = motoEaseOutCubic(t / 0.14)
            let outY = centerY - dirSign * badgeH * 0.50 * outP
            let outAlpha = (1.0 - outP) * alpha
            drawMotoGearGlyph(
                canvas: canvas, label: prevLabel,
                centerX: centerX, centerY: outY,
                badgeH: badgeH, alpha: outAlpha, glow: curStyle.glow
            )
        }
        if t >= 0.03 {
            let inP = motoEaseOutCubic((t - 0.03) / 0.23)
            let inY = centerY + dirSign * badgeH * 0.54 * (1.0 - inP)
            let inAlpha = dClamp(inP * 1.15, 0.0, 1.0) * alpha
            drawMotoGearGlyph(
                canvas: canvas, label: label,
                centerX: centerX, centerY: inY,
                badgeH: badgeH, alpha: inAlpha, glow: targetStyle.glow
            )
        }
    } else {
        drawMotoGearGlyph(
            canvas: canvas, label: label,
            centerX: centerX, centerY: centerY,
            badgeH: badgeH, alpha: alpha, glow: curStyle.glow
        )
    }
    canvas.restore()

    // 4. Crisp miter-joined slanted parallelogram border with subtle neon bloom
    let borderCol = mixColor(curStyle.border, rgba(255.0, 255.0, 255.0), 0.35 * flashSq)
    canvas.save()
    canvas.setShadow(
        blur: mPx(m, (compact ? 4.0 : 5.5) + 6.5 * flashK),
        color: withAlpha(curStyle.glow, (0.36 + 0.44 * flashK) * alpha)
    )
    canvas.strokePath(
        path: boxPath,
        color: withAlpha(borderCol, alpha),
        lineWidth: mLine(m, compact ? 1.9 : 2.3),
        cap: DashLineCap.butt,
        join: DashLineJoin.miter,
        dash: nil
    )
    canvas.restore()

    canvas.restore()
}

/// Vertically expanded original Moto Sport center speed numerals (`172pt`, `skew: 0.19`, right-aligned, bottom-right `km/h` + upper-right gear badge).
private func drawMotoHeroSpeed(
    canvas: DashCanvas,
    rightX: Double,
    cy: Double,
    gaugeLeftX: Double,
    compact: Bool,
    ctx: DashThemeContext,
    orangeSpeed: Double,
    redSpeed: Double,
    pal: MotoPalette
) {
    let m = ctx.metrics
    let s = ctx.s
    let text = dashboardSpeedText(s)
    let isSmallScreen = ctx.screen.width <= 520.0
    let basePt = compact
        ? (strLen(text) >= 3 ? 108.0 : 138.0)
        : (isSmallScreen
            ? (strLen(text) >= 3 ? 116.0 : 148.0)
            : (strLen(text) >= 3 ? 134.0 : 172.0))
    let size = mSp(m, basePt)

    let glow: DashColor
    let digitColor: DashColor
    if s.speedKmh >= redSpeed {
        glow = withAlpha(pal.crimson, 0.65)
        digitColor = rgba(255.0, 228.0, 230.0)
    } else if s.speedKmh >= orangeSpeed {
        glow = withAlpha(pal.orange, 0.55)
        digitColor = rgba(255.0, 242.0, 222.0)
    } else {
        glow = rgba(120.0, 220.0, 255.0, 0.28)
        digitColor = pal.white
    }

    canvas.drawText(
        text: text, x: rightX, y: cy,
        size: size, weight: DashFontWeight.heavy, color: digitColor,
        align: DashTextAlign.right, monoDigits: true,
        glowColor: glow, skew: 0.19
    )
    canvas.drawText(
        text: "km/h", x: rightX + mWx(m, 10.0), y: cy + mHy(m, compact ? 40.0 : 50.0),
        size: mSp(m, compact ? 16.5 : 19.5), weight: DashFontWeight.heavy, color: pal.label,
        align: DashTextAlign.left, skew: 0.10
    )

    // Upper-right slanted parallelogram gear badge anchored cleanly to the hero speed top height
    // (zero vertical jump across 99<->100 km/h) and snug above `km/h` with generous power-gauge clearance.
    let idealH = mHy(m, compact ? 34.0 : 42.0)
    let idealW = idealH * 1.20
    let idealSlant = idealH * 0.165
    let heroCapH = mSp(m, compact ? 138.0 : (isSmallScreen ? 148.0 : 172.0)) * 0.71
    let badgeX = dMax(
        rightX + mWx(m, compact ? 11.0 : 14.0),
        rightX + (size * 0.71) * 0.155 + mWx(m, compact ? 3.0 : 5.0) - idealSlant
    )
    let maxBadgeW = dMax(mWx(m, 26.0), (gaugeLeftX - mWx(m, compact ? 7.0 : 11.0)) - badgeX)
    let badgeW = dMin(idealW, maxBadgeW)
    let badgeH = dMin(idealH, badgeW / 1.12)
    let badgeY = dMax(cy - mHy(m, compact ? 50.0 : 61.0), cy - heroCapH * 0.5 - mHy(m, 1.0))

    drawMotoGearBadge(
        canvas: canvas,
        badgeX: badgeX,
        badgeY: badgeY,
        badgeW: badgeW,
        badgeH: badgeH,
        compact: compact,
        ctx: ctx
    )
}

/// Enlarged original Moto Sport circular `drawPowerArc` gauge (`radius = 63px` on cruise, `lineWidth = 12.5px`),
/// seamlessly serving Power (`W`) <-> Longitudinal G (`±G`) via `ctx.fx.powerMix`.
private func drawMotoPowerGauge(
    canvas: DashCanvas,
    cx: Double,
    cy: Double,
    radius: Double,
    compact: Bool,
    ctx: DashThemeContext,
    pal: MotoPalette
) {
    let m = ctx.metrics
    let s = ctx.s
    let pm = dClamp(ctx.fx.powerMix, 0.0, 1.0)
    let gm = 1.0 - pm
    let outF = dClamp(ctx.fx.loadOutFrac, 0.0, 1.0)
    let regF = dClamp(ctx.fx.loadRegenFrac, 0.0, 1.0)
    let holdF = dClamp(ctx.fx.loadHoldFrac, 0.0, 1.0)

    let arcLevel: PowerLevel
    if regF > 0.02 && regF >= outF {
        arcLevel = PowerLevel.regen
    } else if outF >= 0.85 {
        arcLevel = PowerLevel.max
    } else if outF >= 0.60 {
        arcLevel = PowerLevel.boost
    } else if outF >= 0.30 {
        arcLevel = PowerLevel.sport
    } else if outF > 0.015 {
        arcLevel = PowerLevel.eco
    } else {
        arcLevel = PowerLevel.idle
    }
    let synthWatts: Double? = regF > 0.02 && regF >= outF ? (-regF * 800.0) : (outF > 0.015 ? outF * 3000.0 : 0.0)
    let arcReading = PowerReading(
        watts: pm >= 0.5 ? (s.vehiclePowerWatts ?? ctx.fx.lastValidPowerWatts) : synthWatts,
        outputScale: ctx.power.outputScale,
        regenScale: ctx.power.regenScale,
        outputFrac: outF,
        regenFrac: regF,
        holdFrac: holdF,
        level: arcLevel,
        flash: ctx.power.flash
    )
    let accent = powerAccent(arcReading, dark: true)

    let glowAlpha = arcReading.isRegen ? 0.10 : (0.08 + 0.30 * outF + 0.12 * arcReading.flash)
    canvas.drawRadialGlow(
        cx: cx, cy: cy - mHy(m, 4.0), radius: radius + mPx(m, 26.0 + 22.0 * outF),
        innerColor: withAlpha(accent, glowAlpha), outerColor: rgba(0.0, 0.0, 0.0, 0.0)
    )

    drawPowerArc(
        canvas: canvas, cx: cx, cy: cy, radius: radius, lineWidth: mPx(m, compact ? 11.0 : 12.6),
        startDeg: 160.0, regenSweep: 26.0, outputSweep: 194.0, segments: 20, reading: arcReading, dark: true
    )

    if pm > 0.02 {
        let w = s.vehiclePowerWatts ?? ctx.fx.lastValidPowerWatts
        let wStr = "\(roundInt(w))"
        let valBase = compact ? (strLen(wStr) >= 4 ? 26.0 : 30.0) : (strLen(wStr) >= 4 ? 30.5 : 35.0)
        let valSize = mSp(m, valBase + 5.0 * outF)
        let valColor = w < -15.0 ? powerRegenColor(dark: true) : pal.white
        canvas.drawText(
            text: wStr, x: cx, y: cy - mHy(m, 6.0),
            size: valSize, weight: DashFontWeight.heavy, color: withAlpha(valColor, pm),
            align: DashTextAlign.center, monoDigits: true,
            glowColor: w > 15.0 ? withAlpha(accent, (0.30 + 0.55 * outF) * pm) : nil,
            skew: 0.10
        )

        let tag = w < -15.0 ? "回收 W" : "功率 W"
        let tagCol = dAbs(w) <= 15.0 ? pal.muted : accent
        canvas.drawText(
            text: tag, x: cx, y: cy + mHy(m, compact ? 20.0 : 23.0),
            size: mSp(m, compact ? 13.0 : 14.0), weight: DashFontWeight.heavy, color: withAlpha(tagCol, pm),
            align: DashTextAlign.center,
            glowColor: arcLevel == PowerLevel.max ? withAlpha(accent, (0.4 + 0.5 * arcReading.flash) * pm) : nil
        )

        let rowY = cy + radius * 0.90
        let regenText = s.peakRegenWatts < -10.0 ? "\(roundInt(s.peakRegenWatts))W" : "--"
        let peakText = s.peakPowerWatts > 10.0 ? "\(roundInt(s.peakPowerWatts))W" : "--"
        canvas.drawText(
            text: "峰值 \(peakText)", x: cx - mWx(m, 10.0), y: rowY,
            size: mSp(m, compact ? 12.0 : 13.5), weight: DashFontWeight.heavy, color: withAlpha(pal.orange, pm),
            align: DashTextAlign.left, monoDigits: true
        )
        canvas.drawText(
            text: regenText, x: cx - mWx(m, 18.0), y: rowY,
            size: mSp(m, compact ? 11.5 : 12.5), weight: DashFontWeight.bold, color: powerRegenColor(dark: true, alpha: 0.82 * pm),
            align: DashTextAlign.right, monoDigits: true
        )
    }

    if gm > 0.02 {
        let g = s.longitudinalG
        let gStr = dAbs(g) < 0.03 ? "0.00" : fmtSigned2(g)
        let valSize = mSp(m, (compact ? 27.0 : 31.0) + 4.0 * outF)
        let gCol = g < -0.04 ? powerRegenColor(dark: true) : pal.white
        canvas.drawText(
            text: gStr, x: cx, y: cy - mHy(m, 6.0),
            size: valSize, weight: DashFontWeight.heavy, color: withAlpha(gCol, gm),
            align: DashTextAlign.center, monoDigits: true,
            glowColor: outF > 0.05 ? withAlpha(accent, 0.45 * gm) : nil,
            skew: 0.10
        )
        let gTag = g < -0.04 ? "制动 G" : "加速 G"
        let gTagCol = dAbs(g) < 0.04 ? pal.muted : accent
        canvas.drawText(
            text: gTag, x: cx, y: cy + mHy(m, compact ? 20.0 : 23.0),
            size: mSp(m, compact ? 13.0 : 14.0), weight: DashFontWeight.heavy, color: withAlpha(gTagCol, gm),
            align: DashTextAlign.center
        )
        let rowY = cy + radius * 0.90
        canvas.drawText(
            text: "峰值 \(fmt2(ctx.fx.gPeak))G", x: cx, y: rowY,
            size: mSp(m, compact ? 12.0 : 13.0), weight: DashFontWeight.heavy, color: withAlpha(pal.cyan, gm),
            align: DashTextAlign.center, monoDigits: true
        )
    }
}

private func motoSpeedX(
    _ kmh: Double,
    maxScale: Double,
    lowKneeSpeed: Double,
    zeroX: Double,
    plateauStartX: Double,
    plateauMaxX: Double
) -> Double {
    let v = dClamp(kmh, 0.0, maxScale)
    if v <= lowKneeSpeed {
        let t = v / dMax(lowKneeSpeed, 1.0)
        return zeroX + t * (plateauStartX - zeroX)
    } else {
        let t = (v - lowKneeSpeed) / dMax(maxScale - lowKneeSpeed, 1.0)
        return plateauStartX + t * (plateauMaxX - plateauStartX)
    }
}

private func makeMotoSlabPath(x0: Double, x1: Double, topY: Double, bottomY: Double, slantK: Double) -> DashPath {
    let dropH = bottomY - topY
    let p = DashPath()
    p.moveTo(x0, topY)
    p.lineTo(x1, topY)
    p.lineTo(x1 - dropH * slantK, bottomY)
    p.lineTo(x0 - dropH * slantK, bottomY)
    p.close()
    return p
}

private func drawMotoZoneSlab(
    canvas: DashCanvas,
    x0: Double,
    x1: Double,
    liveX: Double,
    topY: Double,
    bottomY: Double,
    slantK: Double,
    dimColors: [DashColor],
    litColors: [DashColor]
) {
    guard x1 > x0 + 1.0 else { return }
    let dropH = bottomY - topY
    canvas.save()
    canvas.clipPath(path: makeMotoSlabPath(x0: x0, x1: x1, topY: topY, bottomY: bottomY, slantK: slantK), evenOdd: false)
    canvas.fillLinearGradient(
        rect: DashRect(x: x0 - 40.0, y: topY, width: x1 - x0 + 60.0, height: dropH),
        x1: x0, y1: topY, x2: x0, y2: bottomY,
        colors: dimColors
    )
    if liveX > x0 {
        canvas.clipPath(path: makeMotoSlabPath(x0: x0, x1: dMin(liveX, x1), topY: topY, bottomY: bottomY, slantK: slantK), evenOdd: false)
        canvas.fillLinearGradient(
            rect: DashRect(x: x0 - 40.0, y: topY, width: x1 - x0 + 60.0, height: dropH),
            x1: x0, y1: topY, x2: x0, y2: bottomY,
            colors: litColors
        )
    }
    canvas.restore()
}

/// Restored original Moto Sport full-width rising ramp speed band:
/// curved quad-bezier knee, 3-zone slanted slabs, glossy sheen, glowing cursor, notched ticks, and crimson-stroked redline numerals.
private func drawMotoFullWidthBottomSpeedBand(
    canvas: DashCanvas,
    bandLeft: Double,
    bandRight: Double,
    lowTrackY: Double,
    highTrackY: Double,
    ribbonBottomY: Double,
    ctx: DashThemeContext,
    maxScale: Double,
    orangeSpeed: Double,
    redSpeed: Double,
    pal: MotoPalette
) {
    let m = ctx.metrics
    let speed = dClamp(ctx.s.speedKmh, 0.0, maxScale)
    let lowStartX = bandLeft
    let trackEndX = dMax(lowStartX + 180.0, bandRight)
    let span = trackEndX - lowStartX

    let zeroX = lowStartX + span * 0.040
    let ribbonStartX = lowStartX + span * 0.0425
    let kneeStartX = lowStartX + span * 0.157
    let kneeEndX = lowStartX + span * 0.210
    let plateauStartX = lowStartX + span * 0.227
    let plateauMaxX = trackEndX - mWx(m, 22.0)
    let slantK = 0.30

    let isLowRange = maxScale == 25.0
    let lowKneeSpeed = isLowRange ? 10.0 : dMin(20.0, maxScale * 0.25)
    let orangeStartX = motoSpeedX(orangeSpeed, maxScale: maxScale, lowKneeSpeed: lowKneeSpeed, zeroX: zeroX, plateauStartX: plateauStartX, plateauMaxX: plateauMaxX)
    let redStartX = motoSpeedX(redSpeed, maxScale: maxScale, lowKneeSpeed: lowKneeSpeed, zeroX: zeroX, plateauStartX: plateauStartX, plateauMaxX: plateauMaxX)
    let liveX = motoSpeedX(speed, maxScale: maxScale, lowKneeSpeed: lowKneeSpeed, zeroX: zeroX, plateauStartX: plateauStartX, plateauMaxX: plateauMaxX)
    let inOrange = speed >= orangeSpeed
    let inRed = speed >= redSpeed

    let lowBodyTopY = lowTrackY + mHy(m, 9.0)
    let highBodyTopY = highTrackY + mHy(m, 9.0)
    let lowDropH = ribbonBottomY - lowBodyTopY
    let highDropH = ribbonBottomY - highBodyTopY

    // 1. Ribbon silhouette
    let fullRibbon = DashPath()
    fullRibbon.moveTo(ribbonStartX, lowBodyTopY)
    fullRibbon.lineTo(kneeStartX + mWx(m, 4.0), lowBodyTopY)
    fullRibbon.lineTo(kneeEndX + mWx(m, 4.0), highBodyTopY)
    fullRibbon.lineTo(trackEndX - mWx(m, 2.0), highBodyTopY)
    fullRibbon.lineTo(trackEndX - mWx(m, 2.0) - highDropH * slantK, ribbonBottomY)
    fullRibbon.lineTo(ribbonStartX - lowDropH * slantK, ribbonBottomY)
    fullRibbon.close()

    canvas.save()
    canvas.clipPath(path: fullRibbon, evenOdd: false)

    // 2. Unlit slate body
    canvas.fillLinearGradient(
        rect: DashRect(x: lowStartX - mWx(m, 4.0), y: highBodyTopY, width: span + mWx(m, 16.0), height: highDropH),
        x1: lowStartX + span * 0.5, y1: highBodyTopY, x2: lowStartX + span * 0.5, y2: ribbonBottomY,
        colors: [rgba(84.0, 98.0, 116.0, 0.42), rgba(52.0, 62.0, 76.0, 0.30)]
    )

    // 3. Orange / red slanted zones
    drawMotoZoneSlab(
        canvas: canvas, x0: orangeStartX, x1: redStartX - mWx(m, 3.0), liveX: liveX,
        topY: highBodyTopY, bottomY: ribbonBottomY, slantK: slantK,
        dimColors: [rgba(200.0, 92.0, 22.0, 0.42), rgba(160.0, 64.0, 16.0, 0.34)],
        litColors: [rgba(255.0, 170.0, 46.0), rgba(255.0, 98.0, 18.0)]
    )
    drawMotoZoneSlab(
        canvas: canvas, x0: redStartX + mWx(m, 2.0), x1: trackEndX - mWx(m, 2.0), liveX: liveX,
        topY: highBodyTopY, bottomY: ribbonBottomY, slantK: slantK,
        dimColors: [rgba(200.0, 30.0, 40.0, 0.40), rgba(150.0, 18.0, 26.0, 0.32)],
        litColors: [rgba(255.0, 60.0, 70.0), rgba(222.0, 18.0, 32.0)]
    )

    // 4. Live speed fill + glossy sheen + glowing slanted cursor
    if speed > 0.4 {
        let normalMaxX = dMin(liveX, orangeStartX)
        if normalMaxX > lowStartX + mWx(m, 12.0) {
            let active = makeMotoSlabPath(x0: lowStartX - mWx(m, 4.0), x1: normalMaxX, topY: highBodyTopY, bottomY: ribbonBottomY, slantK: slantK)
            canvas.save()
            canvas.clipPath(path: active, evenOdd: false)
            canvas.fillLinearGradient(
                rect: DashRect(x: 0.0, y: highBodyTopY, width: dMax(1.0, normalMaxX + mWx(m, 4.0)), height: highDropH),
                x1: lowStartX + mWx(m, 16.0), y1: highBodyTopY, x2: dMax(lowStartX + mWx(m, 36.0), liveX), y2: highBodyTopY,
                colors: [rgba(10.0, 92.0, 170.0, 0.92), rgba(24.0, 176.0, 236.0, 0.96), rgba(190.0, 240.0, 255.0)]
            )
            canvas.fillLinearGradient(
                rect: DashRect(x: 0.0, y: highBodyTopY, width: normalMaxX + mWx(m, 4.0), height: highDropH * 0.45),
                x1: 0.0, y1: highBodyTopY, x2: 0.0, y2: highBodyTopY + highDropH * 0.45,
                colors: [rgba(255.0, 255.0, 255.0, 0.22), rgba(255.0, 255.0, 255.0, 0.0)]
            )
            canvas.restore()
        }

        canvas.save()
        let cursorGlow = inRed ? pal.crimson : (inOrange ? pal.orange : rgba(60.0, 228.0, 255.0, 0.95))
        canvas.setShadow(blur: mPx(m, 14.0), color: cursorGlow)
        canvas.drawLine(
            x1: liveX, y1: highBodyTopY - mHy(m, 2.0),
            x2: liveX - (highDropH + mHy(m, 2.0)) * slantK, y2: ribbonBottomY,
            color: pal.white, width: mLine(m, 4.5)
        )
        canvas.restore()
    }

    // Diagonal seam at knee
    let seamTopX = kneeEndX + mWx(m, 4.0)
    canvas.drawLine(
        x1: seamTopX, y1: highBodyTopY,
        x2: seamTopX - highDropH * slantK, y2: ribbonBottomY,
        color: rgba(8.0, 11.0, 16.0, 0.75), width: mLine(m, 3.0)
    )
    canvas.restore()

    canvas.strokePath(path: fullRibbon, color: rgba(255.0, 255.0, 255.0, 0.18), lineWidth: mLine(m, 1.4))

    // 5. Original Curved Quadratic-Bezier White Rising Spine + Glowing Crimson Redline Spine
    let whiteSpine = DashPath()
    whiteSpine.moveTo(lowStartX, lowTrackY)
    whiteSpine.lineTo(kneeStartX - mWx(m, 8.0), lowTrackY)
    whiteSpine.quadTo(kneeStartX, lowTrackY, kneeStartX + mWx(m, 6.0), lowTrackY - mHy(m, 12.0))
    whiteSpine.lineTo(kneeEndX - mWx(m, 8.0), highTrackY + mHy(m, 12.0))
    whiteSpine.quadTo(kneeEndX, highTrackY, kneeEndX + mWx(m, 8.0), highTrackY)
    whiteSpine.lineTo(orangeStartX - mWx(m, 3.0), highTrackY)
    canvas.strokePath(path: whiteSpine, color: pal.white, lineWidth: mLine(m, 5.0), cap: DashLineCap.butt, join: DashLineJoin.round, dash: nil)

    canvas.save()
    canvas.setShadow(blur: mPx(m, 9.0), color: rgba(255.0, 24.0, 38.0, 0.65))
    canvas.drawLine(x1: orangeStartX + mWx(m, 2.0), y1: highTrackY, x2: trackEndX, y2: highTrackY, color: pal.crimson, width: mLine(m, 5.5))
    canvas.restore()

    // 6. Notched ticks on the low shelf and upper spine
    let upperTicks: [Double]
    if isLowRange {
        upperTicks = [10.0, 15.0, 20.0, 25.0]
    } else if maxScale <= 65.0 {
        upperTicks = [20.0, 30.0, 40.0, 50.0, 60.0]
    } else if maxScale <= 85.0 {
        upperTicks = [20.0, 30.0, 40.0, 50.0, 60.0, 70.0, 80.0]
    } else if maxScale <= 105.0 {
        upperTicks = [20.0, 40.0, 60.0, 80.0, 100.0]
    } else {
        upperTicks = [20.0, 40.0, 60.0, 80.0, 100.0, 120.0]
    }

    let lowShelfTick = isLowRange ? 5.0 : 10.0
    let lowTicks: [Double] = [0.0, lowShelfTick]
    for lv in lowTicks {
        let tx = motoSpeedX(lv, maxScale: maxScale, lowKneeSpeed: lowKneeSpeed, zeroX: zeroX, plateauStartX: plateauStartX, plateauMaxX: plateauMaxX)
        canvas.drawLine(x1: tx, y1: lowTrackY - mHy(m, 3.5), x2: tx, y2: lowTrackY + mHy(m, 5.0), color: rgba(8.0, 11.0, 16.0), width: mLine(m, 2.4))
        canvas.drawLine(x1: tx, y1: lowTrackY + mHy(m, 3.0), x2: tx - mWx(m, 2.5), y2: lowTrackY + mHy(m, 9.0), color: pal.white, width: mLine(m, 2.2))
    }

    let subCount = upperTicks.count * 2 - 1
    for i in 0..<subCount {
        let frac = toDouble(i) / toDouble(iMax(1, subCount - 1))
        let tickVal = lowKneeSpeed + frac * (maxScale - lowKneeSpeed)
        let tx = motoSpeedX(tickVal, maxScale: maxScale, lowKneeSpeed: lowKneeSpeed, zeroX: zeroX, plateauStartX: plateauStartX, plateauMaxX: plateauMaxX)
        let isMajor = (i % 2 == 0)
        canvas.drawLine(x1: tx, y1: highTrackY - mHy(m, 4.0), x2: tx, y2: highTrackY + mHy(m, 4.0), color: rgba(8.0, 11.0, 16.0), width: mLine(m, 2.6))
        canvas.drawLine(
            x1: tx + mWx(m, 1.0), y1: highTrackY + mHy(m, 3.5),
            x2: tx - mWx(m, 2.0), y2: highTrackY + mHy(m, isMajor ? 10.0 : 7.0),
            color: tickVal >= orangeSpeed ? pal.crimson : rgba(226.0, 234.0, 244.0, 0.9),
            width: mLine(m, isMajor ? 2.4 : 1.6)
        )
    }

    // 7. Slanted scale numerals
    let x0Pos = motoSpeedX(0.0, maxScale: maxScale, lowKneeSpeed: lowKneeSpeed, zeroX: zeroX, plateauStartX: plateauStartX, plateauMaxX: plateauMaxX)
    let lowShelfTickX = motoSpeedX(lowShelfTick, maxScale: maxScale, lowKneeSpeed: lowKneeSpeed, zeroX: zeroX, plateauStartX: plateauStartX, plateauMaxX: plateauMaxX)
    canvas.drawText(
        text: "0", x: x0Pos + mWx(m, 2.0), y: lowTrackY - mHy(m, 22.0),
        size: mSp(m, 25.0), weight: DashFontWeight.heavy, color: pal.white,
        align: DashTextAlign.center, monoDigits: true, skew: 0.22
    )
    canvas.drawText(
        text: "\(toInt(lowShelfTick))", x: lowShelfTickX + mWx(m, 2.0), y: lowTrackY - mHy(m, 20.0),
        size: mSp(m, 18.0), weight: DashFontWeight.bold, color: rgba(226.0, 234.0, 244.0),
        align: DashTextAlign.center, monoDigits: true, skew: 0.20
    )
    for tickVal in upperTicks {
        let tx = motoSpeedX(tickVal, maxScale: maxScale, lowKneeSpeed: lowKneeSpeed, zeroX: zeroX, plateauStartX: plateauStartX, plateauMaxX: plateauMaxX) + mWx(m, 4.0)
        let label = "\(toInt(tickVal))"
        let reached = speed + 0.5 >= tickVal
        if tickVal >= orangeSpeed {
            canvas.drawText(
                text: label, x: tx, y: highTrackY - mHy(m, 21.0),
                size: mSp(m, 24.0), weight: DashFontWeight.heavy,
                color: reached ? rgba(255.0, 220.0, 222.0) : rgba(68.0, 10.0, 14.0, 0.85),
                align: DashTextAlign.center, monoDigits: true,
                glowColor: rgba(255.0, 24.0, 38.0, 0.62), skew: 0.22,
                strokeColor: pal.crimson, strokeWidthPercent: -6.8
            )
        } else {
            canvas.drawText(
                text: label, x: tx, y: highTrackY - mHy(m, 20.0),
                size: mSp(m, 22.0), weight: DashFontWeight.heavy,
                color: reached ? pal.white : rgba(200.0, 212.0, 226.0, 0.78),
                align: DashTextAlign.center, monoDigits: true, skew: 0.22
            )
        }
    }
}

private func drawMotoBottomCapsules(
    canvas: DashCanvas,
    rect: DashRect,
    ctx: DashThemeContext,
    pal: MotoPalette,
    themePal: DashThemePalette
) {
    let m = ctx.metrics
    let s = ctx.s
    let rngOrHead = resolveMetricSlot(blePrimary: MetricKind.vehicleRange, gpsFallback: MetricKind.compassHeading, ctx: ctx, pal: themePal)

    let caps: [MotoCapsuleSpec] = [
        MotoCapsuleSpec(label: "极速", value: fmt1(s.maxSpeedKmh), unit: "km/h", accent: rgba(255.0, 168.0, 70.0)),
        MotoCapsuleSpec(label: "均速", value: fmt1(s.avgSpeedKmh), unit: "km/h", accent: pal.cyan),
        MotoCapsuleSpec(label: rngOrHead.label, value: rngOrHead.value, unit: rngOrHead.unit, accent: pal.lime)
    ]

    let gap = mWx(m, 14.0)
    let showTires = hasPriorityTirePressure(ctx)

    // Spec v3.2: Frameless cluster bottom strip + compact subordinate TPMS
    canvas.drawLine(
        x1: rect.minX + mWx(m, 4.0), y1: rect.minY + mHy(m, 2.0),
        x2: rect.maxX - mWx(m, 4.0), y2: rect.minY + mHy(m, 2.0),
        color: rgba(24.0, 216.0, 245.0, 0.18), width: mLine(m, 1.4)
    )

    var cursorX = rect.minX + mWx(m, 4.0)
    let midY = rect.midY + mHy(m, 2.0)

    if showTires {
        let tpW = dMin(dMax(mWx(m, 218.0), mSp(m, 198.0)), rect.width * 0.36)
        let tpH = dMax(15.0, mHy(m, 24.0))
        let innerTp = DashRect(x: cursorX, y: midY - tpH * 0.5, width: tpW, height: tpH)
        drawTirePressureWidget(canvas: canvas, rect: innerTp, ctx: ctx, pal: themePal, showFrame: false)
        cursorX += tpW + gap
    }

    let remCount = caps.count
    let remW = dMax(80.0, rect.maxX - cursorX)
    let itemW = dMax(48.0, (remW - gap * toDouble(iMax(0, remCount - 1))) / toDouble(iMax(1, remCount)))

    for k in 0..<remCount {
        let c = caps[k]
        let x = cursorX + toDouble(k) * (itemW + gap)
        if showTires || k > 0 {
            canvas.drawLine(
                x1: x - gap * 0.5 + mWx(m, 3.0), y1: rect.minY + mHy(m, 8.0),
                x2: x - gap * 0.5 - mWx(m, 3.0), y2: rect.maxY - mHy(m, 6.0),
                color: withAlpha(c.accent, 0.38), width: mLine(m, 1.8), cap: DashLineCap.round
            )
        }

        canvas.drawText(
            text: c.label, x: x + mWx(m, 6.0), y: midY,
            size: mSp(m, 13.0), weight: DashFontWeight.heavy, color: pal.label, align: DashTextAlign.left
        )
        let rightEdge = x + itemW - mWx(m, 6.0)
        if c.unit.isEmpty {
            canvas.drawText(
                text: c.value, x: rightEdge, y: midY,
                size: mSp(m, 20.0), weight: DashFontWeight.heavy, color: c.accent,
                align: DashTextAlign.right, monoDigits: true, skew: 0.08
            )
        } else {
            canvas.drawText(
                text: c.unit, x: rightEdge, y: midY + mHy(m, 2.5),
                size: mSp(m, 12.0), weight: DashFontWeight.bold, color: pal.muted, align: DashTextAlign.right
            )
            let unitShift = strLen(c.unit) >= 3 ? mWx(m, 34.0) : (strLen(c.unit) == 2 ? mWx(m, 23.0) : mWx(m, 16.0))
            canvas.drawText(
                text: c.value, x: rightEdge - unitShift, y: midY,
                size: mSp(m, 22.0), weight: DashFontWeight.heavy, color: c.accent,
                align: DashTextAlign.right, monoDigits: true, skew: 0.08
            )
        }
    }
}
