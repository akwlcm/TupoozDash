// Copyright (c) 2026 SilenceXSJ <https://github.com/SilenceXSJ>
// The shared NinebotDash Nitro overlay is by Fancy (zyfzsi).
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// @ninebot-theme
// id: chromaflux
// legacyAliases: chromafluxnitro
// swiftCase: chromaFlux
// kotlinCase: CHROMA_FLUX
// tier: community
// order: 1090
// name: 流光速域
// shortTag: 流光速域
// subtitle: 渐变斜刻度 · 双侧功率弧
// description: 透视光轨环绕中央车速，顶部 26 根渐变斜刻度随车速逐格点亮。双侧功率弧随给油上升、松油回落，内沿显示回收或制动力度。车速下方显示整瓦功率或纵向 G，底栏汇集单程、均速和极速，并随数据来源显示天气、气温及电压。
// author: @SilenceXSJ
// authorUrl: https://github.com/SilenceXSJ
// appearance: dark
// brands: all
// screens: all
// tags: racing, scifi
// entry: drawChromaFluxTheme
// reactive: true
// navigation: true
// mapBackdrop: true
// continuousDynamic: true

private struct ChromaPair {
    let lead: DashColor
    let trail: DashColor
}

private func chromaSpectrumColor(_ speed: Double, _ limit: Double) -> DashColor {
    let sp = dClamp(speed, 0.0, limit)
    let first = limit < 40.0 ? limit * 0.42 : 25.0
    let middle = (first + limit) * 0.5
    let span12 = dMax(1.0, middle - first)
    let span23 = dMax(1.0, limit - middle)

    let p0 = 0.0
    let p1 = 0.32 * first
    let p2 = 0.68 * first
    let p3 = 0.94 * first
    let p4 = first + 0.08 * span12
    let p5 = first + 0.52 * span12
    let p6 = first + 0.94 * span12
    let p7 = middle + 0.08 * span23
    let p8 = middle + 0.58 * span23
    let p9 = limit

    let c0 = rgba(0.0, 196.0, 224.0)
    let c1 = rgba(0.0, 235.0, 174.0)
    let c2 = rgba(30.0, 242.0, 102.0)
    let c3 = rgba(158.0, 255.0, 46.0)
    let c4 = rgba(255.0, 214.0, 36.0)
    let c5 = rgba(255.0, 150.0, 22.0)
    let c6 = rgba(255.0, 88.0, 24.0)
    let c7 = rgba(255.0, 52.0, 46.0)
    let c8 = rgba(255.0, 20.0, 72.0)
    let c9 = rgba(255.0, 10.0, 112.0)

    if sp <= p1 {
        return mixColor(c0, c1, (sp - p0) / dMax(0.01, p1 - p0))
    } else if sp <= p2 {
        return mixColor(c1, c2, (sp - p1) / dMax(0.01, p2 - p1))
    } else if sp <= p3 {
        return mixColor(c2, c3, (sp - p2) / dMax(0.01, p3 - p2))
    } else if sp <= p4 {
        return mixColor(c3, c4, (sp - p3) / dMax(0.01, p4 - p3))
    } else if sp <= p5 {
        return mixColor(c4, c5, (sp - p4) / dMax(0.01, p5 - p4))
    } else if sp <= p6 {
        return mixColor(c5, c6, (sp - p5) / dMax(0.01, p6 - p5))
    } else if sp <= p7 {
        return mixColor(c6, c7, (sp - p6) / dMax(0.01, p7 - p6))
    } else if sp <= p8 {
        return mixColor(c7, c8, (sp - p7) / dMax(0.01, p8 - p7))
    } else {
        return mixColor(c8, c9, (sp - p8) / dMax(0.01, p9 - p8))
    }
}

private func computeChromaHudCyan(_ speed: Double) -> DashColor {
    let lowSpeedMix = dClamp((24.0 - speed) / 10.0, 0.0, 1.0)
    return mixColor(rgba(0.0, 232.0, 255.0), rgba(110.0, 215.0, 255.0), lowSpeedMix)
}

// The theme's held-load and sky phases belong to this renderer. The common frame
// resets them on a theme/screen change or a clock discontinuity.
private func advanceChromaMotion(_ ctx: DashThemeContext, _ previousThrottle: Double,
                                 _ previousFlow: Double, _ previousStars: Double) {
    let fx = ctx.fx
    let target = ctx.signals.hasPower ? ctx.power.outputFrac : dClamp((ctx.s.longitudinalG - 0.03) / 0.55, 0.0, 1.0)
    if fx.didSnap {
        fx.loadHoldFrac = target
        return
    }
    if target >= previousThrottle {
        fx.loadHoldFrac = reactiveExpEase(previousThrottle, target, fx.dt, 0.055)
    } else {
        let eased = reactiveExpEase(previousThrottle, target, fx.dt, 0.55)
        let next = dMax(eased, previousThrottle - 0.85 * fx.dt)
        fx.loadHoldFrac = target <= 0.0 && next < 0.008 ? 0.0 : next
    }
    let speedCurve = fx.speedFrac * (0.45 + 0.55 * fx.speedFrac)
    let flowRate = (0.20 + 1.95 * speedCurve) * 1.10
    fx.warpPhase = dRem(previousFlow + flowRate * fx.dt, 1.0)
    fx.starPhase = dRem(previousStars + flowRate * 1.35 * fx.dt, 1.0)
}

private func drawChromaGradientStroke(
    canvas: DashCanvas,
    x1: Double,
    y1: Double,
    x2: Double,
    y2: Double,
    lineWidth: Double,
    cap: DashLineCap,
    colors: [DashColor],
    locations: [Double]
) {
    let path = DashPath()
    path.moveTo(x1, y1)
    path.lineTo(x2, y2)
    let pad = lineWidth + 2.0
    let minX = dMin(x1, x2) - pad
    let minY = dMin(y1, y2) - pad
    let maxX = dMax(x1, x2) + pad
    let maxY = dMax(y1, y2) + pad
    canvas.save()
    canvas.clipStrokedPath(path: path, lineWidth: lineWidth, cap: cap, join: DashLineJoin.round)
    canvas.fillLinearGradient(
        rect: DashRect(x: minX, y: minY, width: dMax(1.0, maxX - minX), height: dMax(1.0, maxY - minY)),
        x1: x1, y1: y1, x2: x2, y2: y2,
        colors: colors,
        locations: locations
    )
    canvas.restore()
}

private func drawChromaRadialStream(canvas: DashCanvas, cx: Double, cy: Double, angleRad: Double,
                                    progress: Double, rStart: Double, rSpan: Double, speedFrac: Double,
                                    streamColor: DashColor, widthMul: Double, lenMul: Double, alphaMul: Double, minLine: Double) {
    let ca = dCos(angleRad)
    let sa = dSin(angleRad)
    let ease = 0.12 * progress + 0.88 * progress * progress
    let rHead = rStart + rSpan * ease
    let streakLen = (24.0 + 48.0 * speedFrac) * (0.45 + 0.85 * ease) * lenMul
    let rTail = dMax(rStart * 0.96, rHead - streakLen)
    let light = dMin(1.0, dMin(progress * 6.0, (1.0 - progress) * 7.5)) * (0.68 + 0.32 * speedFrac) * alphaMul
    if light <= 0.015 || rHead <= rTail + 1.5 {
        return
    }
    let baseW = 1.35 + ease * (1.55 + 0.55 * speedFrac)
    let width = dMax(minLine, baseW * widthMul)
    let x0 = cx + ca * rTail
    let y0 = cy + sa * rTail
    let x1 = cx + ca * rHead
    let y1 = cy + sa * rHead
    let core = lightenColor(streamColor, 0.80)
    drawChromaGradientStroke(canvas: canvas, x1: x0, y1: y0, x2: x1, y2: y1, lineWidth: width,
                             cap: DashLineCap.round,
                             colors: [withAlpha(streamColor, 0.0), withAlpha(streamColor, light * 0.96),
                                      withAlpha(core, dMin(1.0, light))], locations: [0.0, 0.46, 1.0])
}

private func drawChromaSky(canvas: DashCanvas, work: DashRect, hero: DashRect, deckY: Double,
                           ctx: DashThemeContext, field: ChromaPair, speed: Double, speedFrac: Double, minLine: Double) {
    let center = work.midX
    let floor = deckY - 1.0
    let hudCyan = computeChromaHudCyan(speed)
    let crispCyan = lightenColor(hudCyan, 0.22)
    let cx = hero.midX
    let cy = hero.minY + hero.height * 0.40

    let horY = cy + 20.0
    canvas.fillLinearGradient(
        rect: DashRect(x: work.minX, y: work.minY, width: work.width, height: horY - work.minY),
        x1: center, y1: work.minY, x2: center, y2: horY,
        colors: [
            mixColor(rgba(18.0, 52.0, 98.0), hudCyan, 0.22 + 0.025 * dSin(ctx.fx.ambientPhase * 2.0 * DASH_PI)),
            mixColor(rgba(26.0, 68.0, 118.0), field.lead, 0.18 + speedFrac * 0.14),
            mixColor(rgba(38.0, 92.0, 146.0), field.lead, 0.32 + speedFrac * 0.18)
        ],
        locations: [0.0, 0.58, 1.0]
    )
    canvas.fillLinearGradient(
        rect: DashRect(x: work.minX, y: horY, width: work.width, height: deckY - horY),
        x1: center, y1: horY, x2: center, y2: deckY,
        colors: [
            mixColor(rgba(32.0, 82.0, 134.0), field.lead, 0.28 + speedFrac * 0.16),
            mixColor(rgba(22.0, 58.0, 102.0), hudCyan, 0.24),
            mixColor(rgba(14.0, 40.0, 76.0), field.lead, 0.20)
        ],
        locations: [0.0, 0.48, 1.0]
    )

    // Crisp luminous horizon laser line (sharp 1.7px vector rule, zero foggy bloom).
    let horL = lightenColor(hudCyan, 0.30)
    let horR = lightenColor(field.lead, 0.40)
    canvas.fillLinearGradient(
        rect: DashRect(x: work.minX, y: horY - 0.85, width: work.width, height: 1.7),
        x1: work.minX, y1: horY, x2: work.maxX, y2: horY,
        colors: [withAlpha(horL, 0.35), withAlpha(horL, 0.90), withAlpha(horR, 0.60), withAlpha(horL, 0.90), withAlpha(horR, 0.45)],
        locations: [0.0, 0.24, 0.50, 0.76, 1.0]
    )

    // Crisp Perspective Floor Runway (6 perspective rails + 5 speed-driven advancing waves).
    canvas.save()
    canvas.clipRect(rect: DashRect(x: work.minX, y: horY, width: work.width, height: floor - horY))
    let rails = [-2.55, -1.42, -0.58, 0.58, 1.42, 2.55]
    for r in 0..<6 {
        let off = rails[r]
        let isOuter = dAbs(off) >= 1.3
        let railAlpha = 0.48
        drawChromaGradientStroke(
            canvas: canvas,
            x1: cx + off * 36.0, y1: horY, x2: cx + off * 214.0, y2: floor,
            lineWidth: dMax(minLine, isOuter ? 1.45 : 1.15), cap: DashLineCap.butt,
            colors: [
                withAlpha(horL, 0.14),
                withAlpha(horL, (isOuter ? railAlpha : railAlpha * 0.78) + speedFrac * 0.10),
                withAlpha(field.lead, (isOuter ? railAlpha + 0.12 : railAlpha * 0.88) + speedFrac * 0.12)
            ],
            locations: [0.0, 0.42, 1.0]
        )
    }
    let waveLead = lightenColor(field.lead, 0.25)
    for i in 0..<5 {
        let z = dRem(ctx.fx.warpPhase * 0.72 + toDouble(i) / 5.0, 1.0)
        let p = z * z
        let wy = dLerp(horY + 3.0, floor - 2.0, p)
        let wa = dSin(z * DASH_PI) * (0.46 * 0.65 + speedFrac * 0.46 * 0.55)
        let wh = dMax(minLine, 1.05 + p * 1.45)
        canvas.fillLinearGradient(
            rect: DashRect(x: work.minX, y: wy - wh * 0.5, width: work.width, height: wh),
            x1: work.minX, y1: wy, x2: work.maxX, y2: wy,
            colors: [withAlpha(horL, wa * 0.35), withAlpha(horL, wa), withAlpha(waveLead, wa), withAlpha(horR, wa * 0.35)],
            locations: [0.0, 0.34, 0.66, 1.0]
        )
    }
    canvas.restore()

    // Unified single-center radial light-streams strictly within left/right ±37° sectors:
    // - Keeps the entire bottom corridor under the speed digits and power readout clean
    // - Starts right outside the digits and flies smoothly through the twin power arcs to the edges
    // - Density & velocity scale strictly with speed (decoupled from power load)
    let rStartBase = dMin(hero.width * 0.23, work.width * 0.175)
    let rSpan = work.width * 0.44
    let wave1Alpha = 0.74 + 0.26 * dClamp(speedFrac / 0.35, 0.0, 1.0)
    let wave2Alpha = dClamp((speedFrac - 0.12) / 0.38, 0.0, 1.0)
    let wave3Alpha = dClamp((speedFrac - 0.48) / 0.42, 0.0, 1.0)
    let rayDegs = [-37.0, -26.0, -16.0, -6.0, 5.0, 16.0, 26.0, 37.0]
    let extraDegs = [-31.0, -21.0, -11.0, 0.0, 11.0, 21.0, 31.0]
    let degToRad = DASH_PI / 180.0
    let streamCyan = crispCyan

    for side in 0..<2 {
        let sidePhase = toDouble(side) * 0.21
        for idx in 0..<8 {
            let deg = rayDegs[idx]
            let rad = (side == 0 ? (180.0 - deg) : deg) * degToRad
            let pri = idx == 1 || idx == 3 || idx == 5 || idx == 6
            let laneVis = pri ? 1.0 : (0.45 + 0.55 * dClamp(speedFrac / 0.25, 0.0, 1.0))
            let rJit = toDouble(idx % 3) * 8.0
            let col1 = ((idx == 0 || idx == 4)) ? streamCyan : field.lead

            let p1 = dRem(ctx.fx.warpPhase + toDouble(idx) * 0.37 + sidePhase, 1.0)
            drawChromaRadialStream(canvas: canvas, cx: cx, cy: cy, angleRad: rad, progress: p1,
                                   rStart: rStartBase + rJit, rSpan: rSpan, speedFrac: speedFrac, streamColor: col1,
                                   widthMul: pri ? 1.18 : 0.94, lenMul: 1.12, alphaMul: wave1Alpha * laneVis, minLine: minLine)

            if wave2Alpha > 0.02 {
                let col2 = (idx % 3 == 1) ? streamCyan : field.lead
                let p2 = dRem(ctx.fx.warpPhase + toDouble(idx) * 0.37 + 0.50 + sidePhase, 1.0)
                drawChromaRadialStream(canvas: canvas, cx: cx, cy: cy, angleRad: rad, progress: p2,
                                       rStart: rStartBase + rJit + 6.0, rSpan: rSpan, speedFrac: speedFrac, streamColor: col2,
                                       widthMul: pri ? 0.94 : 0.76, lenMul: 1.00, alphaMul: wave2Alpha * 0.84, minLine: minLine)
            }

            if wave3Alpha > 0.02 {
                let col3 = streamCyan
                let p3 = dRem(ctx.fx.starPhase + toDouble(idx) * 0.29 + 0.25 + sidePhase, 1.0)
                drawChromaRadialStream(canvas: canvas, cx: cx, cy: cy, angleRad: rad, progress: p3,
                                       rStart: rStartBase + rJit + 12.0, rSpan: rSpan, speedFrac: speedFrac, streamColor: col3,
                                       widthMul: 0.68, lenMul: 0.92, alphaMul: wave3Alpha * 0.66, minLine: minLine)
            }
        }

        if wave2Alpha > 0.05 {
            for idx in 0..<7 {
                let deg = extraDegs[idx]
                let rad = (side == 0 ? (180.0 - deg) : deg) * degToRad
                let colE = (idx % 2 == 0) ? streamCyan : field.lead
                let p = dRem(ctx.fx.starPhase + toDouble(idx) * 0.41 + 0.13 + sidePhase, 1.0)
                drawChromaRadialStream(canvas: canvas, cx: cx, cy: cy, angleRad: rad, progress: p,
                                       rStart: rStartBase + 14.0, rSpan: rSpan, speedFrac: speedFrac, streamColor: colE,
                                       widthMul: 0.78, lenMul: 0.96, alphaMul: wave2Alpha * (0.48 + 0.34 * speedFrac), minLine: minLine)
            }
        }
    }
}

private func drawChromaEdgeTicks(_ canvas: DashCanvas, _ work: DashRect, _ cy: Double, _ crispCyan: DashColor,
                                 _ showNavigation: Bool, _ navDockedLeft: Bool, _ minLine: Double) {
    for side in 0..<2 {
        if showNavigation && ((side == 0) == navDockedLeft) {
            continue
        }
        let dir = side == 0 ? -1.0 : 1.0
        let edgeX = side == 0 ? (work.minX + 10.0) : (work.maxX - 10.0)
        canvas.drawLine(x1: edgeX, y1: cy, x2: edgeX - dir * 14.0, y2: cy,
                        color: withAlpha(crispCyan, 0.88), width: dMax(minLine, 2.0), cap: DashLineCap.round)
        canvas.drawLine(x1: edgeX, y1: cy - 24.0, x2: edgeX - dir * 8.5, y2: cy - 24.0,
                        color: withAlpha(crispCyan, 0.72), width: dMax(minLine, 1.8), cap: DashLineCap.round)
        canvas.drawLine(x1: edgeX, y1: cy + 24.0, x2: edgeX - dir * 8.5, y2: cy + 24.0,
                        color: withAlpha(crispCyan, 0.72), width: dMax(minLine, 1.8), cap: DashLineCap.round)
    }
}

private func drawChromaPowerIcon(canvas: DashCanvas, x: Double, y: Double, r: Double, color: DashColor, regen: Bool, minLine: Double) {
    let path = DashPath()
    if regen {
        canvas.drawArc(cx: x, cy: y, radius: r * 0.75, startDeg: -126.0, endDeg: 122.0,
                       color: color, lineWidth: dMax(minLine, r * 0.28), cap: DashLineCap.round)
        path.moveTo(x - r * 0.30, y + r * 0.24)
        path.lineTo(x - r * 0.56, y + r * 0.72)
        path.lineTo(x - r * 0.04, y + r * 0.87)
        canvas.strokePath(path: path, color: color, lineWidth: dMax(minLine, r * 0.28), cap: DashLineCap.round, join: DashLineJoin.round)
    } else {
        path.moveTo(x + r * 0.16, y - r)
        path.lineTo(x - r * 0.65, y + r * 0.12)
        path.lineTo(x - r * 0.05, y + r * 0.12)
        path.lineTo(x - r * 0.22, y + r)
        path.lineTo(x + r * 0.66, y - r * 0.15)
        path.lineTo(x + r * 0.04, y - r * 0.15)
        path.close()
        canvas.fillPath(path: path, color: color)
    }
}

private func drawChromaWeatherIcon(
    canvas: DashCanvas,
    cx: Double,
    cy: Double,
    unit: Double,
    condition: String,
    phase: Double,
    minLine: Double
) {
    let isStorm = condition.contains("雷")
    let isRain = condition.contains("雨") || condition.contains("冰雹")
    let isSnow = condition.contains("雪")
    let isPartlyCloud = condition.contains("多云")
    let isOvercast = condition.contains("阴") || condition.contains("雾") || condition.contains("霾") || condition.contains("沙") || condition.contains("尘")

    if !isStorm && !isRain && !isSnow && !isPartlyCloud && !isOvercast {
        // Sunny: glowing golden core + slowly rotating 8 rays
        canvas.drawRadialGlow(
            cx: cx,
            cy: cy,
            radius: unit * 1.45,
            innerColor: rgba(255.0, 224.0, 90.0, 0.50),
            outerColor: rgba(255.0, 180.0, 30.0, 0.0)
        )
        canvas.fillCircle(cx: cx, cy: cy, radius: unit * 0.54, color: rgba(255.0, 210.0, 63.0))
        let rot = phase * DASH_PI * 0.5
        let rayW = dMax(minLine, dMax(1.4, unit * 0.16))
        for i in 0..<8 {
            let ang = rot + toDouble(i) * (DASH_PI * 0.25)
            let ca = dCos(ang)
            let sa = dSin(ang)
            canvas.drawLine(
                x1: cx + ca * unit * 0.78,
                y1: cy + sa * unit * 0.78,
                x2: cx + ca * unit * 1.08,
                y2: cy + sa * unit * 1.08,
                color: rgba(255.0, 190.0, 46.0),
                width: rayW,
                cap: DashLineCap.round
            )
        }
        return
    }

    if isPartlyCloud {
        // Sun peeking from top-right behind bright cloud
        canvas.fillCircle(cx: cx + unit * 0.42, cy: cy - unit * 0.36, radius: unit * 0.44, color: rgba(255.0, 210.0, 63.0))
        let cloudC = rgba(220.0, 236.0, 250.0)
        canvas.fillCircle(cx: cx - unit * 0.35, cy: cy + unit * 0.18, radius: unit * 0.46, color: cloudC)
        canvas.fillCircle(cx: cx + unit * 0.16, cy: cy + unit * 0.02, radius: unit * 0.54, color: cloudC)
        canvas.fillCircle(cx: cx + unit * 0.66, cy: cy + unit * 0.26, radius: unit * 0.38, color: cloudC)
        canvas.fillRect(
            rect: DashRect(x: cx - unit * 0.42, y: cy + unit * 0.22, width: unit * 1.12, height: unit * 0.42),
            color: cloudC
        )
        return
    }

    // Cloud base for Overcast / Rain / Storm / Snow
    let cloudY = (isRain || isStorm || isSnow) ? (cy - unit * 0.18) : (cy + unit * 0.08)
    let cloudColor = (isRain || isStorm) ? rgba(155.0, 184.0, 212.0) : rgba(196.0, 214.0, 232.0)
    canvas.fillCircle(cx: cx - unit * 0.36, cy: cloudY + unit * 0.06, radius: unit * 0.44, color: cloudColor)
    canvas.fillCircle(cx: cx + unit * 0.14, cy: cloudY - unit * 0.12, radius: unit * 0.54, color: cloudColor)
    canvas.fillCircle(cx: cx + unit * 0.64, cy: cloudY + unit * 0.12, radius: unit * 0.38, color: cloudColor)
    canvas.fillRect(
        rect: DashRect(x: cx - unit * 0.40, y: cloudY + unit * 0.10, width: unit * 1.08, height: unit * 0.38),
        color: cloudColor
    )

    if isStorm {
        let bolt = DashPath()
        bolt.moveTo(cx + unit * 0.16, cloudY + unit * 0.42)
        bolt.lineTo(cx - unit * 0.18, cloudY + unit * 0.90)
        bolt.lineTo(cx + unit * 0.08, cloudY + unit * 0.90)
        bolt.lineTo(cx - unit * 0.14, cloudY + unit * 1.32)
        canvas.strokePath(
            path: bolt,
            color: rgba(255.0, 214.0, 48.0),
            lineWidth: dMax(minLine, dMax(1.6, unit * 0.18)),
            cap: DashLineCap.round,
            join: DashLineJoin.round
        )
    } else if isRain {
        let dropW = dMax(minLine, dMax(1.5, unit * 0.15))
        let dropShift = dRem(phase * 2.0, 1.0)
        for i in 0..<3 {
            let frac = dRem(dropShift + toDouble(i) * 0.33, 1.0)
            let dx = cx - unit * 0.34 + toDouble(i) * unit * 0.42
            let dy = cloudY + unit * 0.56 + frac * unit * 0.42
            canvas.drawLine(
                x1: dx,
                y1: dy,
                x2: dx - unit * 0.12,
                y2: dy + unit * 0.30,
                color: rgba(56.0, 189.0, 248.0, 0.92),
                width: dropW,
                cap: DashLineCap.round
            )
        }
    } else if isSnow {
        let flakeShift = dRem(phase * 1.4, 1.0)
        for i in 0..<3 {
            let frac = dRem(flakeShift + toDouble(i) * 0.33, 1.0)
            let dx = cx - unit * 0.34 + toDouble(i) * unit * 0.42
            let dy = cloudY + unit * 0.62 + frac * unit * 0.42
            canvas.fillCircle(cx: dx, cy: dy, radius: dMax(1.4, unit * 0.14), color: rgba(224.0, 242.0, 254.0, 0.92))
        }
    }
}

private func drawChromaRouteIcon(canvas: DashCanvas, x: Double, y: Double, u: Double, color: DashColor, minLine: Double) {
    let path = DashPath()
    path.moveTo(x - u * 0.53, y + u * 0.44)
    path.quadTo(x + u * 0.16, y + u * 0.57, x, y)
    path.quadTo(x - u * 0.13, y - u * 0.57, x + u * 0.53, y - u * 0.44)
    canvas.strokePath(path: path, color: color, lineWidth: dMax(minLine, u * 0.19), cap: DashLineCap.round)
    canvas.fillCircle(cx: x - u * 0.53, cy: y + u * 0.44, radius: u * 0.21, color: color)
    canvas.fillCircle(cx: x + u * 0.53, cy: y - u * 0.44, radius: u * 0.21, color: color)
}

private func drawChromaAvgIcon(canvas: DashCanvas, x: Double, y: Double, u: Double, color: DashColor, minLine: Double) {
    let lw = dMax(minLine, dMax(1.3, u * 0.18))
    canvas.drawLine(
        x1: x - u * 0.62, y1: y, x2: x + u * 0.62, y2: y,
        color: withAlpha(color, 0.45), width: dMax(minLine, dMax(1.2, u * 0.14)), cap: DashLineCap.round
    )
    let wave = DashPath()
    wave.moveTo(x - u * 0.58, y + u * 0.28)
    wave.quadTo(x - u * 0.28, y - u * 0.62, x, y)
    wave.quadTo(x + u * 0.28, y + u * 0.62, x + u * 0.58, y - u * 0.28)
    canvas.strokePath(path: wave, color: color, lineWidth: lw, cap: DashLineCap.round, join: DashLineJoin.round)
}

private func drawChromaPeakIcon(canvas: DashCanvas, x: Double, y: Double, u: Double, color: DashColor, atPeak: Bool, minLine: Double) {
    if atPeak {
        canvas.drawRadialGlow(cx: x, cy: y, radius: u * 1.22, innerColor: withAlpha(color, 0.27), outerColor: withAlpha(color, 0.0))
    }
    let base = y + u * 0.17
    let r = u * 0.64
    canvas.drawArc(cx: x, cy: base, radius: r, startDeg: 168.0, endDeg: 372.0,
                   color: color, lineWidth: dMax(minLine, u * 0.18), cap: DashLineCap.round)
    canvas.drawLine(x1: x, y1: base, x2: x + r * 0.74, y2: base - r * 0.45,
                    color: color, width: dMax(minLine, u * 0.18), cap: DashLineCap.round)
    canvas.fillCircle(cx: x, cy: base, radius: u * 0.14, color: color)
}

private func drawChromaFooterReading(canvas: DashCanvas, value: String, unit: String, x: Double, y: Double,
                                     pt: Double, unitPt: Double, valueColor: DashColor, unitColor: DashColor,
                                     maxWidth: Double) {
    let valueWidth = (toDouble(strLen(value) - 1) * 0.68 + 0.36) * pt
    let unitWidth = unitPt * (unit == "km" ? 1.6 : 2.55)
    let scale = dMin(1.0, maxWidth / (valueWidth + 2.5 + unitWidth))
    let valueEnd = x + valueWidth * scale
    canvas.drawText(text: value, x: valueEnd, y: y, size: pt * scale, weight: DashFontWeight.heavy,
                    color: valueColor, align: DashTextAlign.right, monoDigits: true)
    canvas.drawText(text: unit, x: valueEnd + 2.5 * scale, y: y + pt * scale * 0.10, size: unitPt * scale,
                    weight: DashFontWeight.bold, color: unitColor, align: DashTextAlign.left)
}

// The cockpit uses a normalized 480 × 272 coordinate system. The platform widgets
// receive the resulting rectangles in the actual screen's coordinate system.
private func chromaScaleRect(_ r: DashRect, _ scale: Double) -> DashRect {
    return DashRect(x: r.x * scale, y: r.y * scale, width: r.width * scale, height: r.height * scale)
}

private struct ChromaLayout {
    let scale: Double
    let minLine: Double
    let full: DashRect
    let hero: DashRect
    let blade: DashRect
    let nav: DashRect
    let clock: DashRect
    let tires: DashRect
    let trip: DashRect
    let weather: DashRect
    let battery: DashRect
    let deckY: Double
}

private func chromaLayout(_ ctx: DashThemeContext, _ stage: ResponsiveStage) -> ChromaLayout {
    let screen = ctx.screen
    let scale = dMin(screen.width / 480.0, screen.height / 272.0)
    let full = DashRect(x: 0.0, y: 0.0, width: screen.width / scale, height: screen.height / scale)
    let work = chromaScaleRect(stage.workRect, 1.0 / scale)
    let upper = chromaScaleRect(stage.upperFreeRect, 1.0 / scale)
    let dock = chromaScaleRect(stage.navSlot.rect, 1.0 / scale)
    let compact = screen.id == "4.3inch"
    let ae3 = screen.id == "zeeho_ae3"
    let upperCard = screen.floatingAnchor == KeepoutAnchor.topRight || screen.floatingAnchor == KeepoutAnchor.topLeft
    let sideWidth = upperCard ? work.width - upper.width : work.width * 0.235
    let sideX = screen.floatingAnchor == KeepoutAnchor.topLeft ? work.minX : work.maxX - sideWidth
    let deckY = work.maxY - 30.0
    let cardBottom = upperCard ? upper.maxY : work.minY
    let lowerCard = screen.floatingAnchor == KeepoutAnchor.bottomRight || screen.floatingAnchor == KeepoutAnchor.bottomLeft

    // Fit the clock and tires to the same side pocket even when either sensor drops out.
    var clockY = upperCard ? cardBottom + 23.0 : work.minY + 57.0
    // On the reference 5-inch screen the temporary cruise popup starts at y=404.
    var tireY = upperCard ? cardBottom + (compact ? 57.0 : 49.0) : clockY + 30.0
    if ae3 {
        clockY = deckY + 12.0
        tireY = work.minY + 54.0
    } else if lowerCard {
        clockY = work.minY + 49.0
        tireY = clockY + 26.0
    }
    let clock = DashRect(x: sideX + 6.0, y: clockY - 15.0, width: sideWidth - 12.0, height: 30.0)
    let tireW = dMin(sideWidth - 15.0, 95.0)
    let tires = DashRect(x: clock.midX - tireW * 0.5, y: tireY, width: tireW, height: 28.0)

    var bladeY = work.minY + 20.0
    if weatherAlertBannerAlpha(s: ctx.s) > 0.0 {
        let bannerH = dClamp(screen.height * 0.096, 30.0, 52.0)
        bladeY = work.minY + (dMax(6.0, bannerH * 0.18) + bannerH) / scale + 20.0
    }
    var bodyLeft = upper.minX
    var bodyRight = upperCard ? upper.maxX : sideX - 4.0
    var navBottom = deckY - 25.0
    if lowerCard {
        if let keepout = screen.floatingKeepout {
            let card = chromaScaleRect(keepout, 1.0 / scale)
            if screen.floatingAnchor == KeepoutAnchor.bottomRight {
                bodyRight = dMin(bodyRight, card.minX - 4.0)
            } else {
                bodyLeft = dMax(bodyLeft, card.maxX + 4.0)
            }
            if dock.minX < card.maxX && dock.maxX > card.minX {
                navBottom = dMin(navBottom, card.minY - 4.0)
            }
        }
    }
    let blade = DashRect(x: bodyLeft + 15.0, y: bladeY - 16.5, width: bodyRight - bodyLeft - 30.0, height: 16.5)
    let top = dMax(work.minY + 30.0, bladeY + 10.0)
    let nav = DashRect(x: dock.x, y: top, width: dock.width, height: dMax(48.0, navBottom - top))
    let slide = stage.navMixEase
    let left = stage.navDockedLeft ? dLerp(bodyLeft, dMax(bodyLeft, nav.maxX + 8.0), slide) : bodyLeft
    let right = stage.navDockedLeft ? bodyRight : dLerp(bodyRight, dMin(bodyRight, nav.minX - 8.0), slide)
    let hero = DashRect(x: left, y: top, width: dMax(45.0, right - left), height: deckY - top)

    let footerLeft = lowerCard ? stage.lowerLeftSlot.rect.minX / scale : work.minX
    let footerRight = lowerCard ? stage.lowerRightSlot.rect.maxX / scale : work.maxX
    let footerWidth = footerRight - footerLeft
    let fiveInch = screen.id == "5inch"
    let trip = DashRect(x: footerLeft, y: deckY, width: footerWidth * (compact || fiveInch ? 0.525 : 0.55), height: 30.0)
    // The compact layout reserves footer space for the native TCS and headlight indicators.
    // The 5-inch cruise popup can cover the footer below its native right-hand window.
    let weatherLeft = compact ? footerLeft + footerWidth * 0.655 : trip.maxX + 3.0
    var footerEnd = compact ? footerLeft + footerWidth * 0.929 : footerRight
    if fiveInch {
        footerEnd = upper.maxX
    } else if ae3 {
        footerEnd = sideX
    }
    let batteryWidth = dMin(83.0, (footerEnd - weatherLeft) * (fiveInch ? 0.50 : 0.54))
    let weatherEnd = ae3 ? footerEnd : footerEnd - batteryWidth
    let weather = DashRect(x: weatherLeft, y: deckY + 1.0, width: weatherEnd - weatherLeft, height: fiveInch ? 15.0 : 30.0)
    var battery = DashRect(x: weatherEnd, y: weather.y, width: batteryWidth, height: 30.0)
    if ae3 {
        battery = DashRect(x: tires.x, y: tires.maxY + 4.0, width: tires.width, height: 30.0)
    }
    // All theme strokes use local coordinates inside canvas.scale; apply the physical pixel floor once.
    return ChromaLayout(scale: scale, minLine: mLine(ctx.metrics, 0.0) / scale, full: full, hero: hero, blade: blade, nav: nav,
                        clock: clock, tires: tires, trip: trip, weather: weather, battery: battery, deckY: deckY)
}

private func drawChromaBlade(_ c: DashCanvas, _ box: DashRect, _ speed: Double, _ limit: Double, _ lead: DashColor, _ minLine: Double) {
    let fraction = dClamp(speed / limit, 0.0, 1.0)
    let pitch = box.width / 26.0
    let slant = dMin(3.28, pitch * 0.45)
    for i in 0..<26 {
        let pos = toDouble(i + 1) / 26.0
        let h = dLerp(6.0, box.height, toDouble(i) / 25.0)
        let x = box.minX + toDouble(i) * pitch
        let base = chromaSpectrumColor(pos * limit, limit)
        let active = speed > 0.3 && pos <= fraction + 0.008
        let fade = dClamp(1.0 - (fraction - pos) * 5.2, 0.0, 1.0)
        let lit = lightenColor(mixColor(base, lead, 0.20), fade * 0.42)
        let tick = DashPath()
        tick.moveTo(x + slant, box.maxY - h)
        tick.lineTo(x + pitch, box.maxY - h)
        tick.lineTo(x + pitch - slant, box.maxY)
        tick.lineTo(x, box.maxY)
        tick.close()
        c.fillPath(path: tick, color: active ? withAlpha(lit, 0.98) : withAlpha(base, 0.36))
    }
    let lineY = box.maxY + 1.7
    c.fillLinearGradient(rect: DashRect(x: box.x, y: lineY, width: box.width, height: dMax(minLine, 1.02)),
                         x1: box.x, y1: lineY, x2: box.maxX, y2: lineY,
                         colors: [withAlpha(computeChromaHudCyan(speed), 0.46), withAlpha(lead, 0.82), rgba(255.0, 255.0, 255.0, 0.10)],
                         locations: [0.0, dClamp(fraction, 0.05, 0.97), 1.0])
    if speed > 0.5 {
        let x = box.minX + fraction * box.width
        c.fillRect(rect: DashRect(x: x - 1.3, y: box.maxY - 17.55, width: 2.6, height: 18.55),
                   color: rgba(255.0, 255.0, 255.0, 0.96))
    }
    let boundaries = [25.0, 25.0 + (limit - 25.0) * 0.5]
    for boundary in boundaries {
        let x = box.minX + box.width * boundary / limit
        let color = speed >= boundary - 0.5 ? rgba(244.0, 248.0, 255.0, 0.82) : rgba(163.0, 183.0, 207.0, 0.68)
        c.drawLine(x1: x, y1: box.maxY + 0.57, x2: x, y2: box.maxY + 4.8, color: color, width: dMax(minLine, 1.08))
    }
}

private func drawChromaPowerArcs(_ c: DashCanvas, _ hero: DashRect, _ cy: Double, _ fontSize: Double,
                                 _ digits: Double, _ ctx: DashThemeContext, _ field: ChromaPair, _ cyan: DashColor, _ minLine: Double) {
    let load = ctx.fx.loadHoldFrac
    let regen = dClamp(ctx.fx.loadRegenFrac, 0.0, 1.0)
    let trim = dMin(1.0, hero.width / 300.0)
    let halfBand = 9.34 * trim
    // Reserve the outer brackets and their stroke on both sides, including during navigation.
    let maxReach = hero.width * 0.5 - halfBand - 17.5 * trim - 2.0
    let nominalOffset = hero.width * 0.068
    let radius = dMin(dMax(hero.width * 0.255, hero.height * 0.56), dMin(hero.height * 0.66, maxReach - nominalOffset))
    let digitHalf = fontSize * digits * 0.42 + 11.3 * trim
    let offset = dMin(dMax(nominalOffset, digitHalf - (radius - halfBand) * 0.83), maxReach - radius)
    let orbit = radius + halfBand + 17.5 * trim
    let drift = dSin(ctx.fx.ambientPhase * 2.0 * DASH_PI) * 4.5
    let step = (68.0 + 1.85) / 12.0
    let hudCyan = computeChromaHudCyan(ctx.s.speedKmh)
    for side in 0..<2 {
        let dir = side == 0 ? -1.0 : 1.0
        let x = hero.midX + dir * offset
        let bottom = side == 0 ? 146.0 : 34.0
        let top = side == 0 ? 214.0 : -34.0
        let guideRadius = radius - halfBand - 2.6 * trim
        let guideWidth = dMax(minLine, 1.6 * trim)
        let guideTop = top + dir * 2.0
        let guideBottom = bottom - dir * 2.0
        c.drawArc(cx: x, cy: cy, radius: guideRadius, startDeg: dMin(guideTop, guideBottom), endDeg: dMax(guideTop, guideBottom),
                  color: withAlpha(cyan, 0.72), lineWidth: guideWidth, cap: DashLineCap.round)
        if regen > 0.001 {
            let end = dLerp(guideTop, guideBottom, regen)
            let highlight = withAlpha(lightenColor(cyan, 0.84), dMin(1.0, regen * 40.0))
            c.drawArc(cx: x, cy: cy, radius: guideRadius, startDeg: dMin(guideTop, end), endDeg: dMax(guideTop, end),
                      color: highlight, lineWidth: guideWidth, cap: DashLineCap.round)
        }
        for i in 0..<12 {
            let pos = toDouble(i) * step
            let mid = (pos + (step - 1.85) * 0.5) / 68.0
            let a = dLerp(bottom, top, pos / 68.0)
            let b = dLerp(bottom, top, (pos + step - 1.85) / 68.0)
            let lo = dMin(a, b)
            let hi = dMax(a, b)
            let width = (4.6 + mid * 2.0) * 2.83 * trim
            let lit = dClamp(load * 12.0 - toDouble(i), 0.0, 1.0)
            if lit > 0.02 {
                let base = mid < 0.28 ? mixColor(hudCyan, field.lead, mid / 0.28) : mixColor(field.lead, field.trail, (mid - 0.28) / 0.72)
                let glint = dClamp(1.0 - dAbs(mid - ctx.fx.railPulsePhase * dMax(0.18, load)) * 4.8, 0.0, 1.0)
                c.drawArc(cx: x, cy: cy, radius: radius, startDeg: lo - 0.25, endDeg: hi + 0.25,
                          color: rgba(6.0, 20.0, 42.0, 0.46), lineWidth: dMax(minLine, width + 2.0 * trim), cap: DashLineCap.butt)
                c.drawArc(cx: x, cy: cy, radius: radius, startDeg: lo, endDeg: hi,
                          color: withAlpha(lightenColor(base, glint * 0.34), 0.50 + lit * 0.50), lineWidth: dMax(minLine, width), cap: DashLineCap.butt)
                if lit > 0.45 {
                    c.drawArc(cx: x, cy: cy, radius: radius, startDeg: lo + 0.45, endDeg: hi - 0.45,
                              color: withAlpha(lightenColor(base, 0.46), lit * 0.55), lineWidth: dMax(minLine, width * 0.28), cap: DashLineCap.butt)
                }
            } else {
                c.drawArc(cx: x, cy: cy, radius: radius, startDeg: lo, endDeg: hi,
                          color: rgba(218.0, 244.0, 255.0, 0.32), lineWidth: dMax(minLine, width * 0.88), cap: DashLineCap.butt)
            }
        }
        for end in 0..<2 {
            let angle = (end == 0 ? bottom : top) * DASH_PI / 180.0
            c.fillCircle(cx: x + dCos(angle) * radius, cy: cy + dSin(angle) * radius,
                         radius: 1.4 * trim, color: withAlpha(cyan, load > 0.02 ? 0.90 : 0.58))
        }
        for i in 0..<10 {
            let deg = -36.0 + toDouble(i) * 8.0
            let rad = (side == 0 ? 180.0 - deg : deg) * DASH_PI / 180.0
            let major = i == 0 || i == 2 || i == 5 || i == 7 || i == 9
            let inner = radius + halfBand + 2.2 * trim
            let outer = radius + halfBand + (major ? 11.8 : 7.2) * trim
            c.drawLine(x1: x + dCos(rad) * inner, y1: cy + dSin(rad) * inner,
                       x2: x + dCos(rad) * outer, y2: cy + dSin(rad) * outer,
                       color: withAlpha(cyan, major ? 0.96 : 0.56), width: dMax(minLine, (major ? 1.95 : 1.35) * trim), cap: DashLineCap.round)
        }
        for ring in 0..<2 {
            let start = ring == 0 ? -32.0 + drift : 6.0 - drift
            let sweep = ring == 0 ? 24.0 : 22.0
            let a = side == 0 ? 180.0 - start - sweep : start
            c.drawArc(cx: x, cy: cy, radius: orbit, startDeg: a, endDeg: a + sweep,
                      color: withAlpha(cyan, 0.82), lineWidth: dMax(minLine, 2.0 * trim), cap: DashLineCap.round)
        }
    }
}

private func drawChromaReadout(_ c: DashCanvas, _ hero: DashRect, _ ctx: DashThemeContext, _ pal: DashThemePalette,
                               _ field: ChromaPair, _ speed: Double, _ minLine: Double) {
    let live = ctx.s.isSimulated || ctx.s.telemetrySource == TelemetrySource.demo || ctx.s.bleConnected || ctx.s.hasGPSFix
    let digits = live ? "\(roundInt(speed))" : "--"
    let count = toDouble(strLen(digits))
    let pt = dMin(113.0, dMin(hero.height * 0.66, hero.width * 0.65 / (count * 0.67 + 0.10)))
    let cy = hero.minY + hero.height * 0.40
    let cyan = lightenColor(computeChromaHudCyan(speed), 0.22)
    drawChromaPowerArcs(c, hero, cy, pt, count, ctx, field, cyan, minLine)
    c.drawGradientText(text: digits, x: hero.midX, y: cy, size: pt,
                       colors: [rgba(255.0, 255.0, 255.0), mixColor(rgba(255.0, 254.0, 253.0), field.lead, 0.08),
                                mixColor(rgba(248.0, 247.0, 246.0), field.lead, 0.44)],
                       glowColor: withAlpha(field.lead, 0.0), skew: 0.10, align: DashTextAlign.center, kern: 0.0, horizontal: false)

    let y = hero.minY + hero.height * 0.78
    let watts = "\(roundInt(ctx.s.vehiclePowerWatts ?? ctx.fx.lastValidPowerWatts))W"
    let acceleration = "\(fmtSigned2(ctx.s.longitudinalG)) G"
    let mix = ctx.fx.powerMix
    // The proportional W is wider than a monospaced digit. Size the actual unit
    // separately so a short wattage or a long signed reading fits during a source change.
    let wattWidth = (toDouble(strLen(watts) - 1) * 0.67 + 1.05) * 17.0
    let gWidth = (toDouble(strLen(acceleration) - 2) * 0.67 + 1.12) * 16.0
    let valueWidth = dMax(gWidth, wattWidth)
    let fit = dMin(1.0, (hero.width - 8.0) / (90.0 + valueWidth))
    let w = (69.0 + valueWidth) * fit
    let left = hero.midX - w * 0.5
    for side in 0..<2 {
        let dir = side == 0 ? 1.0 : -1.0
        let x = hero.midX - dir * (w * 0.5 + 10.5 * fit)
        let arm = 5.0 * fit
        let bracket = DashPath()
        bracket.moveTo(x + dir * arm, y - 10.0 * fit)
        bracket.lineTo(x, y - 10.0 * fit)
        bracket.lineTo(x, y + 10.0 * fit)
        bracket.lineTo(x + dir * arm, y + 10.0 * fit)
        c.strokePath(path: bracket, color: withAlpha(cyan, 0.96), lineWidth: dMax(minLine, 2.6 * fit), cap: DashLineCap.square, join: DashLineJoin.miter)
    }
    c.drawText(text: "km/h", x: left + 40.0 * fit, y: y, size: 13.3 * fit, weight: DashFontWeight.heavy,
               color: cyan, align: DashTextAlign.right)
    c.fillCircle(cx: left + 47.0 * fit, cy: y, radius: 1.4 * fit, color: rgba(238.0, 246.0, 255.0, 0.34))
    let textX = left + 69.0 * fit
    let regen = ctx.signals.hasPower ? ctx.power.regenFrac > 0.0 : ctx.s.longitudinalG < -0.03
    drawChromaPowerIcon(canvas: c, x: left + 56.0 * fit, y: y, r: 5.8 * fit, color: field.lead, regen: regen, minLine: minLine)
    if mix > 0.001 {
        c.drawText(text: watts, x: textX, y: y, size: 17.0 * fit, weight: DashFontWeight.heavy,
                   color: withAlpha(pal.textPrimary, mix), align: DashTextAlign.left, monoDigits: true)
    }
    if mix < 0.999 {
        c.drawText(text: acceleration, x: textX, y: y, size: 16.0 * fit, weight: DashFontWeight.heavy,
                   color: withAlpha(pal.textPrimary, 1.0 - mix), align: DashTextAlign.left, monoDigits: true)
    }
}

private func drawChromaClock(_ c: DashCanvas, _ box: DashRect, _ ctx: DashThemeContext, _ field: ChromaPair, _ cyan: DashColor, _ minLine: Double) {
    let pt = dMin(22.0, box.width * 0.23)
    let half = dMin(box.width * 0.42, 50.0)
    for i in 0..<2 {
        let y = box.midY + (i == 0 ? -15.0 : 16.0)
        let h = dMax(minLine, i == 0 ? 1.8 : 1.3)
        c.fillLinearGradient(rect: DashRect(x: box.midX - half, y: y, width: half * 2.0, height: h),
                             x1: box.midX - half, y1: y, x2: box.midX + half, y2: y,
                             colors: [withAlpha(cyan, 0.0), withAlpha(cyan, 0.87), withAlpha(field.lead, 0.86), withAlpha(field.lead, 0.0)],
                             locations: [0.0, 0.24, 0.76, 1.0])
    }
    c.drawText(text: snapshotClockText(ctx.s), x: box.midX, y: box.midY, size: pt, weight: DashFontWeight.heavy,
               color: rgba(255.0, 255.0, 255.0), align: DashTextAlign.center, monoDigits: true)
}

private func drawChromaWeather(_ c: DashCanvas, _ box: DashRect, _ ctx: DashThemeContext, _ color: DashColor, _ minLine: Double) {
    let reading = ctx.s.weather
    if !reading.hasData {
        return
    }
    let hasIcon = !reading.conditionText.isEmpty
    var text = ""
    if let temp = reading.temperatureC {
        text = "\(fmt0(temp))°"
    }
    let iconWidth = hasIcon ? 17.0 : 0.0
    let width = iconWidth + toDouble(strLen(text)) * 8.3
    let fit = dMin(1.0, (box.width - 3.0) / dMax(1.0, width))
    let x = box.midX - width * fit * 0.5
    if hasIcon {
        drawChromaWeatherIcon(canvas: c, cx: x + 7.5 * fit, cy: box.midY, unit: 6.0 * fit,
                              condition: reading.conditionText, phase: ctx.fx.ambientPhase, minLine: minLine)
    }
    if !text.isEmpty {
        c.drawText(text: text, x: x + iconWidth * fit, y: box.midY, size: 12.0 * fit, weight: DashFontWeight.heavy,
                   color: color, align: DashTextAlign.left, monoDigits: true)
    }
}

private func drawChromaFooter(_ c: DashCanvas, _ layout: ChromaLayout, _ ctx: DashThemeContext,
                              _ pal: DashThemePalette, _ field: ChromaPair, _ cyan: DashColor) {
    let deck = layout.trip
    let y = deck.midY + 1.0
    let values = [fmt1(ctx.s.displayedTripDistanceKm), fmt1(ctx.s.avgSpeedKmh), fmt1(ctx.s.maxSpeedKmh)]
    let activePeak = ctx.s.speedKmh > 5.0 && ctx.s.speedKmh >= ctx.s.maxSpeedKmh - 0.5
    let span = deck.width / 3.0
    let pt = ctx.metrics.isCompactScreen ? 13.0 : 13.6
    for i in 0..<3 {
        let edge = deck.minX + toDouble(i) * span
        let x = edge + 8.0
        if i > 0 {
            c.drawLine(x1: edge - 1.0, y1: y - 7.5, x2: edge - 1.0, y2: y + 7.5,
                       color: withAlpha(pal.textMuted, 0.32), width: dMax(layout.minLine, 1.4))
        }
        let unit = i == 0 ? "km" : "km/h"
        if i == 0 {
            drawChromaRouteIcon(canvas: c, x: x, y: y, u: 7.5, color: cyan, minLine: layout.minLine)
        } else if i == 1 {
            drawChromaAvgIcon(canvas: c, x: x, y: y, u: 7.5, color: mixColor(cyan, field.lead, 0.40), minLine: layout.minLine)
        } else {
            drawChromaPeakIcon(canvas: c, x: x, y: y, u: 7.5, color: field.lead, atPeak: activePeak, minLine: layout.minLine)
        }
        let valueColor = i == 2 && activePeak ? field.lead : pal.textPrimary
        drawChromaFooterReading(canvas: c, value: values[i], unit: unit, x: x + 8.0, y: y,
                                pt: pt, unitPt: 9.0, valueColor: valueColor, unitColor: i == 0 ? field.lead : pal.textMuted,
                                maxWidth: span - 19.0)
    }
    let hasWeather = ctx.s.weather.hasData && (!ctx.s.weather.conditionText.isEmpty || ctx.s.weather.temperatureC != nil)
    let box = layout.battery
    let fiveInch = ctx.screen.id == "5inch"
    let rowFont = mSp(ctx.metrics, 18.0) / layout.scale
    let topRow = box.minY + box.height * 0.25
    let bottomRow = box.minY + box.height * 0.75
    var status = ctx.battery.percent != nil ? ctx.battery.percentText : ""
    let range = ctx.s.vehicleRangeKm ?? -1.0
    let hasRange = (ctx.signals.hasBLEMode || ctx.battery.hasData) && range >= 0.0 && range < 6553.5
    let weatherBox = (fiveInch && !hasRange)
        ? DashRect(x: layout.weather.x, y: layout.weather.y, width: layout.weather.width, height: box.height)
        : layout.weather
    drawChromaWeather(c, weatherBox, ctx, pal.textPrimary, layout.minLine)
    if hasRange {
        let rangeText = fmt0(range) + "km"
        if fiveInch {
            let rangeY = hasWeather ? bottomRow : box.midY
            let rangePt = dMin(rowFont, (layout.weather.width - 4.0) / (toDouble(strLen(rangeText)) * 0.65))
            c.drawText(text: rangeText, x: layout.weather.midX, y: rangeY, size: rangePt, weight: DashFontWeight.bold,
                       color: pal.textSecondary, align: DashTextAlign.center, monoDigits: true)
        } else {
            let gap = status.isEmpty ? "" : " · "
            status += gap + rangeText
        }
    }
    if !status.isEmpty {
        let y = fiveInch ? (ctx.battery.voltageText == nil ? box.midY : topRow) : (ctx.battery.voltageText == nil ? box.midY : box.midY - 7.0)
        let pt = fiveInch
            ? dMin(rowFont, (box.width - 4.0) / (toDouble(strLen(status)) * 0.65))
            : dMin(11.5, (box.width - 4.0) / (toDouble(strLen(status)) * 0.65))
        c.drawText(text: status, x: box.midX, y: y, size: pt, weight: DashFontWeight.bold,
                   color: pal.textSecondary, align: DashTextAlign.center, monoDigits: true)
    }
    if let volts = ctx.battery.voltageText {
        let y = fiveInch ? (status.isEmpty ? box.midY : bottomRow) : (status.isEmpty ? box.midY : box.midY + 6.0)
        let pt = dMin(14.0, (box.width - 4.0) / (toDouble(strLen(volts)) * 0.68))
        c.drawText(text: volts, x: box.midX, y: y, size: pt, weight: DashFontWeight.heavy,
                   color: cyan, align: DashTextAlign.center, monoDigits: true)
    }
}

public func drawChromaFluxTheme(
    canvas: DashCanvas,
    powerFX: PowerFXState,
    reactiveFX: ReactiveThemeState,
    s: TelemetrySnapshot
) {
    let previousThrottle = reactiveFX.loadHoldFrac
    let previousFlow = reactiveFX.warpPhase
    let previousStars = reactiveFX.starPhase
    let ctx = beginReactiveThemeFrame(themeKey: "chromaflux", canvas: canvas, state: reactiveFX, powerFX: powerFX, s: s)
    advanceChromaMotion(ctx, previousThrottle, previousFlow, previousStars)
    let stage = resolveResponsiveStage(ctx: ctx, policy: UpperLayoutPolicy.expandHeroWhenNoNav)
    let layout = chromaLayout(ctx, stage)
    let limit = dMax(25.0, s.maxScaleKmh)
    let speed = dMax(0.0, s.speedKmh)
    // Keep the original saturated magenta sky throughout the highest speed band.
    let highBandStart = 25.0 + (limit - 25.0) * 0.5
    let lead = chromaSpectrumColor(speed, highBandStart)
    let field = ChromaPair(lead: lead, trail: lightenColor(lead, 0.20))
    let cyan = lightenColor(computeChromaHudCyan(speed), 0.22)
    let pal = DashThemePalette(isDark: true, bgPrimary: rgba(3.0, 9.0, 18.0), surfaceFill: rgba(8.0, 12.0, 18.0),
                               surfaceStroke: field.trail, trackFill: rgba(40.0, 57.0, 70.0), textPrimary: rgba(244.0, 248.0, 255.0),
                               textSecondary: rgba(184.0, 207.0, 229.0), textMuted: rgba(156.0, 178.0, 204.0),
                               accentPrimary: cyan, accentSecondary: field.trail, accentWarn: rgba(255.0, 168.0, 32.0),
                               accentDanger: rgba(255.0, 36.0, 74.0), accentRegen: cyan)

    canvas.save()
    canvas.scale(sx: layout.scale, sy: layout.scale)
    drawChromaSky(canvas: canvas, work: layout.full, hero: layout.hero, deckY: layout.deckY, ctx: ctx,
                  field: field, speed: speed, speedFrac: dClamp(speed / highBandStart, 0.0, 1.0), minLine: layout.minLine)
    let deckY = layout.deckY
    canvas.fillLinearGradient(rect: DashRect(x: 0.0, y: deckY, width: layout.full.width, height: layout.full.maxY - deckY),
                              x1: 0.0, y1: deckY, x2: layout.full.maxX, y2: layout.full.maxY,
                              colors: [rgba(12.0, 30.0, 58.0), rgba(6.0, 17.0, 36.0)])
    canvas.fillLinearGradient(rect: DashRect(x: 8.0, y: deckY - 1.0, width: layout.full.width - 16.0, height: 2.1),
                              x1: 8.0, y1: deckY, x2: layout.full.maxX - 8.0, y2: deckY,
                              colors: [withAlpha(cyan, 0.36), cyan, field.lead, withAlpha(field.lead, 0.34)],
                              locations: [0.0, 0.45, 0.70, 1.0])
    let glintX = dLerp(14.0, layout.full.maxX - 14.0, ctx.fx.railPulsePhase)
    canvas.fillRect(rect: DashRect(x: glintX - 6.0, y: deckY - 1.3, width: 12.0, height: 2.6),
                    color: rgba(255.0, 255.0, 255.0, 0.96))
    canvas.restore()

    canvas.save()
    canvas.clipOutKeepouts()
    canvas.save()
    canvas.scale(sx: layout.scale, sy: layout.scale)
    let cy = layout.hero.minY + layout.hero.height * 0.40
    drawChromaEdgeTicks(canvas, layout.full, cy, cyan, ctx.fx.navMix > 0.15, stage.navDockedLeft, layout.minLine)
    drawChromaBlade(canvas, layout.blade, speed, limit, lead, layout.minLine)
    drawChromaReadout(canvas, layout.hero, ctx, pal, field, speed, layout.minLine)
    drawChromaClock(canvas, layout.clock, ctx, field, cyan, layout.minLine)
    drawChromaFooter(canvas, layout, ctx, pal, field, cyan)
    canvas.restore()

    if stage.navSlot.isVisible {
        let nav = chromaScaleRect(layout.nav, layout.scale)
        let reveal = nav.width * stage.navMixEase
        let x = stage.navDockedLeft ? nav.x : nav.maxX - reveal
        canvas.save()
        canvas.clipRect(rect: DashRect(x: x, y: nav.y, width: reveal, height: nav.height))
        drawNavViewportWidget(canvas: canvas, slot: SlotPlacement(rect: nav, alpha: stage.navSlot.alpha, scale: stage.navSlot.scale),
                              slideOffsetX: stage.navSlideOffsetX, ctx: ctx, pal: pal, frameStyle: NavFrameStyle.seamlessVignette)
        canvas.restore()
    }
    if hasPriorityTirePressure(ctx) {
        drawTirePressureWidget(canvas: canvas, rect: chromaScaleRect(layout.tires, layout.scale), ctx: ctx, pal: pal, showFrame: false)
    }
    canvas.restore()
}
