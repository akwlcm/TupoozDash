// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// @ninebot-theme
// id: puremap
// swiftCase: pureMap
// kotlinCase: PURE_MAP
// tier: official
// order: 130
// name: 全屏地图
// shortTag: 原色全屏导航
// subtitle: 高德原色街景基底 · 左上常驻车速 · 全屏路线导航
// description: 纯粹原色全屏地图动态主题：以高德日间浅色街景铺满整块屏幕基底（日常巡航与骑行导航全程实时跟随航向），左上主车速位常驻高反差大号时速，左中与左下方无框排布路口转向指引、整瓦功率/纵向 G 值、原厂胎压与电量里程，中央与右侧视野完整留给街道与骑行路线。
// author: @Fancy
// authorUrl: https://github.com/zyfzsi
// appearance: light
// brands: all
// screens: all
// tags: navigation, minimal
// entry: drawPureMapTheme
// reactive: true
// navigation: true
// mapBackdrop: true
// fullScreenMap: true
// continuousDynamic: true

// MARK: - Official Full-Screen Daylight Map Theme: 全屏地图 (Pure Map Navigation — Spec v3.3)
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.

private struct PureMapLayout {
    let hudRect: DashRect
    let riderX: Double
    let riderY: Double
    let mapVpScale: Double
    let compassCx: Double
    let compassCy: Double
    let mirrored: Bool
}

private struct PureMapMotion {
    let pulseRad: Double
    let chevronPhase: Double
    let speedFrac: Double
    let outFrac: Double
    let regFrac: Double
    let holdFrac: Double
    let redline: Double
}

private func pureMapPeriodicRad(now: Double, periodSec: Double) -> Double {
    let cyc = dRem(dAbs(now), periodSec)
    return (cyc / periodSec) * DASH_PI * 2.0
}

private func pureMapSqrt(_ v: Double) -> Double {
    if v <= 0.0001 {
        return 0.0
    }
    var g = dClamp(v * 0.5, 1.0, 2048.0)
    var iter = 0
    while iter < 7 {
        g = 0.5 * (g + v / g)
        iter += 1
    }
    return g
}

private func makePureMapPalette() -> DashThemePalette {
    return DashThemePalette(
        isDark: false,
        bgPrimary: rgba(245.0, 243.0, 236.0),
        surfaceFill: rgba(250.0, 251.0, 253.0, 0.90),
        surfaceStroke: rgba(22.0, 119.0, 255.0, 0.24),
        trackFill: rgba(15.0, 28.0, 46.0, 0.11),
        textPrimary: rgba(14.0, 23.0, 38.0),
        textSecondary: rgba(58.0, 72.0, 94.0),
        textMuted: rgba(102.0, 116.0, 138.0),
        accentPrimary: rgba(22.0, 119.0, 255.0),
        accentSecondary: rgba(0.0, 178.0, 116.0),
        accentWarn: rgba(217.0, 119.0, 6.0),
        accentDanger: rgba(220.0, 38.0, 38.0),
        accentRegen: rgba(5.0, 150.0, 105.0)
    )
}

private func buildPureMapMotion(ctx: DashThemeContext) -> PureMapMotion {
    let pulseRad = pureMapPeriodicRad(now: ctx.now, periodSec: 2.8)
    let chevronCyc = dRem(dAbs(ctx.now), 1.6) / 1.6
    return PureMapMotion(
        pulseRad: pulseRad,
        chevronPhase: chevronCyc,
        speedFrac: dClamp(ctx.fx.speedFrac, 0.0, 1.0),
        outFrac: dClamp(ctx.fx.loadOutFrac, 0.0, 1.0),
        regFrac: dClamp(ctx.fx.loadRegenFrac, 0.0, 1.0),
        holdFrac: dClamp(ctx.fx.loadHoldFrac, 0.0, 1.0),
        redline: dClamp(ctx.fx.redlineGlow, 0.0, 1.0)
    )
}

private func resolvePureMapLayout(ctx: DashThemeContext, stage: ResponsiveStage) -> PureMapLayout {
    let sp = ctx.screen
    let m = ctx.metrics
    let work = stage.workRect
    let mirrored = (sp.floatingAnchor == KeepoutAnchor.topLeft)
    let padX = mWx(m, 14.0)
    let widthRatio = m.isCompactScreen ? 0.270 : 0.244
    let hudW = dClamp(work.width * widthRatio, mWx(m, 200.0), mWx(m, 234.0))

    var hudX = mirrored ? (work.maxX - padX - hudW) : (work.minX + padX)
    if !mirrored && sp.floatingAnchor == KeepoutAnchor.bottomLeft {
        if let fk = sp.floatingKeepout {
            hudX = dMax(hudX, fk.maxX + mWx(m, 10.0))
        }
    } else if mirrored && sp.floatingAnchor == KeepoutAnchor.bottomRight {
        if let fk = sp.floatingKeepout {
            hudX = dMin(hudX, fk.minX - mWx(m, 10.0) - hudW)
        }
    }

    let hudTop = work.minY + mHy(m, 4.0)
    let hudBot = work.maxY - mHy(m, 6.0)
    let hudRect = DashRect(
        x: hudX,
        y: hudTop,
        width: hudW,
        height: dMax(90.0, hudBot - hudTop)
    )

    var corridorLeft = mirrored ? (work.minX + padX) : (hudRect.maxX + mWx(m, 14.0))
    var corridorRight = mirrored ? (hudRect.minX - mWx(m, 14.0)) : (work.maxX - padX)
    if !mirrored && sp.floatingAnchor == KeepoutAnchor.topRight {
        if let fk = sp.floatingKeepout {
            corridorRight = dLerp(fk.minX, work.maxX, 0.34)
        }
    } else if mirrored && sp.floatingAnchor == KeepoutAnchor.topLeft {
        if let fk = sp.floatingKeepout {
            corridorLeft = dLerp(fk.maxX, work.minX, 0.34)
        }
    }

    let rawRiderX = (corridorLeft + corridorRight) * 0.5
    let riderX = mirrored
        ? dClamp(rawRiderX, sp.width * 0.36, sp.width * 0.52)
        : dClamp(rawRiderX, sp.width * 0.48, sp.width * 0.62)
    let riderY = work.minY + work.height * 0.655

    let coverScale = dMax(sp.width / 848.0, sp.height / 480.0)
    let mapVpScale = 1.48 * coverScale

    let compR = mPx(m, 18.0)
    var compX = mirrored
        ? (work.minX + padX + compR + mWx(m, 4.0))
        : (work.maxX - padX - compR - mWx(m, 4.0))
    var compY = work.maxY - compR - mHy(m, 12.0)
    if !mirrored && sp.floatingAnchor == KeepoutAnchor.bottomRight {
        if let fk = sp.floatingKeepout {
            compX = dMin(compX, fk.minX - compR - mWx(m, 14.0))
        }
    } else if !mirrored && sp.floatingAnchor == KeepoutAnchor.topRight {
        // Stay clear of Ninebot conditional lower-right cruise-control toast (y: 404..468 on 5")
        compY = dMin(compY, work.minY + work.height * 0.78)
    }

    return PureMapLayout(
        hudRect: hudRect,
        riderX: riderX,
        riderY: riderY,
        mapVpScale: mapVpScale,
        compassCx: compX,
        compassCy: compY,
        mirrored: mirrored
    )
}

// MARK: - Pass 1: Full-Screen Daylight Map Canvas (`0..W x 0..H` Penetrating Keepouts per Spec v3.3)

private func mapRotPoint(
    cx: Double,
    cy: Double,
    ux: Double,
    uy: Double,
    cosH: Double,
    sinH: Double
) -> DashPoint {
    let rx = ux * cosH + uy * sinH
    let ry = -ux * sinH + uy * cosH
    return DashPoint(x: cx + rx, y: cy + ry)
}

private func fillRotatedMapQuad(
    canvas: DashCanvas,
    cx: Double,
    cy: Double,
    x0: Double,
    y0: Double,
    w: Double,
    h: Double,
    cosH: Double,
    sinH: Double,
    color: DashColor
) {
    let p0 = mapRotPoint(cx: cx, cy: cy, ux: x0, uy: y0, cosH: cosH, sinH: sinH)
    let p1 = mapRotPoint(cx: cx, cy: cy, ux: x0 + w, uy: y0, cosH: cosH, sinH: sinH)
    let p2 = mapRotPoint(cx: cx, cy: cy, ux: x0 + w, uy: y0 + h, cosH: cosH, sinH: sinH)
    let p3 = mapRotPoint(cx: cx, cy: cy, ux: x0, uy: y0 + h, cosH: cosH, sinH: sinH)
    let path = DashPath()
    path.moveTo(p0.x, p0.y)
    path.lineTo(p1.x, p1.y)
    path.lineTo(p2.x, p2.y)
    path.lineTo(p3.x, p3.y)
    path.close()
    canvas.fillPath(path: path, color: color)
}

private func drawRotatedMapRoad(
    canvas: DashCanvas,
    cx: Double,
    cy: Double,
    x1: Double,
    y1: Double,
    x2: Double,
    y2: Double,
    cosH: Double,
    sinH: Double,
    casingColor: DashColor,
    fillColor: DashColor,
    casingW: Double,
    fillW: Double
) {
    let a = mapRotPoint(cx: cx, cy: cy, ux: x1, uy: y1, cosH: cosH, sinH: sinH)
    let b = mapRotPoint(cx: cx, cy: cy, ux: x2, uy: y2, cosH: cosH, sinH: sinH)
    canvas.drawLine(x1: a.x, y1: a.y, x2: b.x, y2: b.y, color: casingColor, width: casingW, cap: DashLineCap.butt)
    canvas.drawLine(x1: a.x, y1: a.y, x2: b.x, y2: b.y, color: fillColor, width: fillW, cap: DashLineCap.butt)
}

/// Procedural Amap-styled daylight urban street grid rendered when live Amap static map tiles are not yet loaded
/// (e.g., Theme Gallery preview, Demo simulation, or GPS-only riding without an Amap Web Key).
/// Strictly periodic on a `640 x 640` world tile so distance scrolling wraps with zero seam or jump.
private func drawProceduralDaylightStreetMap(
    canvas: DashCanvas,
    ctx: DashThemeContext,
    layout: PureMapLayout,
    headingDeg: Double
) {
    let sp = ctx.screen
    let s = layout.mapVpScale * 0.76
    let tileP = 640.0 * s
    let rad = headingDeg * DASH_PI / 180.0
    let cosH = dCos(rad)
    let sinH = dSin(rad)

    // Smooth distance-coupled world scroll along current heading
    let distMeters = dMax(0.0, ctx.s.displayedTripDistanceKm) * 1000.0
    let scrollPx = distMeters * 0.44 * s
    let camU = dRem(dRem(scrollPx * dSin(rad), tileP) + tileP, tileP)
    let camV = dRem(dRem(-scrollPx * dCos(rad), tileP) + tileP, tileP)

    let parkFill = rgba(212.0, 239.0, 206.0)
    let parkAccent = rgba(196.0, 231.0, 189.0)
    let blockFill = rgba(235.0, 231.0, 222.0)
    let riverBank = rgba(142.0, 196.0, 248.0)
    let riverWater = rgba(169.0, 214.0, 255.0)

    let minorCase = rgba(214.0, 209.0, 198.0)
    let majorCase = rgba(196.0, 190.0, 178.0)
    let roadWhite = rgba(255.0, 255.0, 255.0)
    let hwyCase = rgba(226.0, 164.0, 56.0)
    let hwyGold = rgba(255.0, 223.0, 126.0)

    // 1. Land-use polygons (green parks + urban building footprints) across 3x3 periodic torus
    for ty in -1...1 {
        for tx in -1...1 {
            let ox = toDouble(tx) * tileP - camU
            let oy = toDouble(ty) * tileP - camV

            // Park A & Park B
            fillRotatedMapQuad(
                canvas: canvas, cx: layout.riderX, cy: layout.riderY,
                x0: ox + 22.0 * s, y0: oy + 22.0 * s, w: 116.0 * s, h: 116.0 * s,
                cosH: cosH, sinH: sinH, color: parkFill
            )
            fillRotatedMapQuad(
                canvas: canvas, cx: layout.riderX, cy: layout.riderY,
                x0: ox + 42.0 * s, y0: oy + 44.0 * s, w: 68.0 * s, h: 58.0 * s,
                cosH: cosH, sinH: sinH, color: parkAccent
            )
            fillRotatedMapQuad(
                canvas: canvas, cx: layout.riderX, cy: layout.riderY,
                x0: ox + 344.0 * s, y0: oy + 342.0 * s, w: 120.0 * s, h: 118.0 * s,
                cosH: cosH, sinH: sinH, color: parkFill
            )

            // Architectural urban blocks
            fillRotatedMapQuad(
                canvas: canvas, cx: layout.riderX, cy: layout.riderY,
                x0: ox + 178.0 * s, y0: oy + 26.0 * s, w: 124.0 * s, h: 110.0 * s,
                cosH: cosH, sinH: sinH, color: blockFill
            )
            fillRotatedMapQuad(
                canvas: canvas, cx: layout.riderX, cy: layout.riderY,
                x0: ox + 346.0 * s, y0: oy + 28.0 * s, w: 116.0 * s, h: 106.0 * s,
                cosH: cosH, sinH: sinH, color: blockFill
            )
            fillRotatedMapQuad(
                canvas: canvas, cx: layout.riderX, cy: layout.riderY,
                x0: ox + 26.0 * s, y0: oy + 182.0 * s, w: 112.0 * s, h: 118.0 * s,
                cosH: cosH, sinH: sinH, color: blockFill
            )
            fillRotatedMapQuad(
                canvas: canvas, cx: layout.riderX, cy: layout.riderY,
                x0: ox + 502.0 * s, y0: oy + 184.0 * s, w: 112.0 * s, h: 116.0 * s,
                cosH: cosH, sinH: sinH, color: blockFill
            )
            fillRotatedMapQuad(
                canvas: canvas, cx: layout.riderX, cy: layout.riderY,
                x0: ox + 180.0 * s, y0: oy + 344.0 * s, w: 120.0 * s, h: 114.0 * s,
                cosH: cosH, sinH: sinH, color: blockFill
            )
        }
    }

    // 2. Continuous winding urban river (exact 1-cycle sine per tileP -> seamless across tile boundaries)
    for ty in -1...1 {
        let oy = toDouble(ty) * tileP - camV + 528.0 * s
        let riverPath = DashPath()
        let steps = 28
        let xStart = -tileP - camU
        let xSpan = tileP * 3.0
        for i in 0...steps {
            let u = xStart + xSpan * (toDouble(i) / toDouble(steps))
            let wavePhase = ((u + camU) / tileP) * DASH_PI * 2.0
            let v = oy + dSin(wavePhase) * 34.0 * s
            let pt = mapRotPoint(cx: layout.riderX, cy: layout.riderY, ux: u, uy: v, cosH: cosH, sinH: sinH)
            if i == 0 {
                riverPath.moveTo(pt.x, pt.y)
            } else {
                riverPath.lineTo(pt.x, pt.y)
            }
        }
        canvas.strokePath(path: riverPath, color: riverBank, lineWidth: 28.0 * s, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
        canvas.strokePath(path: riverPath, color: riverWater, lineWidth: 23.0 * s, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    }

    // 3. Secondary neighborhood street grid (every 160 world units)
    let spanLo = -tileP - camU
    let spanHi = tileP * 2.0 - camU
    let vSpanLo = -tileP - camV
    let vSpanHi = tileP * 2.0 - camV

    for k in -4...8 {
        if k % 2 == 0 {
            continue
        }
        let posU = toDouble(k) * 160.0 * s - camU
        let posV = toDouble(k) * 160.0 * s - camV
        drawRotatedMapRoad(
            canvas: canvas, cx: layout.riderX, cy: layout.riderY,
            x1: posU, y1: vSpanLo, x2: posU, y2: vSpanHi,
            cosH: cosH, sinH: sinH,
            casingColor: minorCase, fillColor: roadWhite,
            casingW: dMax(5.0, 8.5 * s), fillW: dMax(3.4, 6.2 * s)
        )
        drawRotatedMapRoad(
            canvas: canvas, cx: layout.riderX, cy: layout.riderY,
            x1: spanLo, y1: posV, x2: spanHi, y2: posV,
            cosH: cosH, sinH: sinH,
            casingColor: minorCase, fillColor: roadWhite,
            casingW: dMax(5.0, 8.5 * s), fillW: dMax(3.4, 6.2 * s)
        )
    }

    // 4. Primary urban boulevards (every 320 world units) + diagonal avenue
    for k in -2...4 {
        let posU = toDouble(k) * 320.0 * s - camU
        let posV = toDouble(k) * 320.0 * s - camV
        drawRotatedMapRoad(
            canvas: canvas, cx: layout.riderX, cy: layout.riderY,
            x1: posU, y1: vSpanLo, x2: posU, y2: vSpanHi,
            cosH: cosH, sinH: sinH,
            casingColor: majorCase, fillColor: roadWhite,
            casingW: dMax(9.0, 15.0 * s), fillW: dMax(6.8, 11.8 * s)
        )
        if k % 2 != 0 {
            // Warm Amap arterial ring expressway
            drawRotatedMapRoad(
                canvas: canvas, cx: layout.riderX, cy: layout.riderY,
                x1: spanLo, y1: posV, x2: spanHi, y2: posV,
                cosH: cosH, sinH: sinH,
                casingColor: hwyCase, fillColor: hwyGold,
                casingW: dMax(10.5, 17.5 * s), fillW: dMax(8.0, 13.5 * s)
            )
        } else {
            drawRotatedMapRoad(
                canvas: canvas, cx: layout.riderX, cy: layout.riderY,
                x1: spanLo, y1: posV, x2: spanHi, y2: posV,
                cosH: cosH, sinH: sinH,
                casingColor: majorCase, fillColor: roadWhite,
                casingW: dMax(9.0, 15.0 * s), fillW: dMax(6.8, 11.8 * s)
            )
        }
    }

    // Subtle soft atmospheric edge warmth so procedural canvas feels natural at full bleed
    canvas.fillRect(
        rect: DashRect(x: 0.0, y: 0.0, width: sp.width, height: sp.height),
        color: rgba(255.0, 253.0, 248.0, 0.06)
    )
}

private func drawPureMapRouteOverlay(
    canvas: DashCanvas,
    nav: NavigationHUDState,
    layout: PureMapLayout,
    alpha: Double,
    hasLiveTile: Bool,
    chevronPhase: Double,
    pal: DashThemePalette
) {
    guard alpha > 0.01 else { return }
    let vp = layout.mapVpScale
    let rx = layout.riderX
    let ry = layout.riderY

    // When using procedural street backdrop in Demo/preview, lay a crisp roadbed right under the route
    if !hasLiveTile && (nav.passedPoints.count >= 2 || nav.upcomingPoints.count >= 2) {
        let roadBed = DashPath()
        var bedStarted = false
        for pt in nav.passedPoints {
            let px = rx + pt.x * vp
            let py = ry + pt.y * vp
            if !bedStarted {
                roadBed.moveTo(px, py)
                bedStarted = true
            } else {
                roadBed.lineTo(px, py)
            }
        }
        for pt in nav.upcomingPoints {
            let px = rx + pt.x * vp
            let py = ry + pt.y * vp
            if !bedStarted {
                roadBed.moveTo(px, py)
                bedStarted = true
            } else {
                roadBed.lineTo(px, py)
            }
        }
        if bedStarted {
            canvas.strokePath(
                path: roadBed,
                color: rgba(192.0, 186.0, 174.0, 0.92 * alpha),
                lineWidth: dMax(14.0, 20.0 * vp),
                cap: DashLineCap.round,
                join: DashLineJoin.round,
                dash: nil
            )
            canvas.strokePath(
                path: roadBed,
                color: rgba(255.0, 255.0, 255.0, 0.96 * alpha),
                lineWidth: dMax(11.0, 16.0 * vp),
                cap: DashLineCap.round,
                join: DashLineJoin.round,
                dash: nil
            )
        }
    }

    // 1. Passed route leg (cool muted Amap gray)
    if nav.passedPoints.count >= 2 {
        let passed = DashPath()
        var started = false
        for pt in nav.passedPoints {
            let px = rx + pt.x * vp
            let py = ry + pt.y * vp
            if !started {
                passed.moveTo(px, py)
                started = true
            } else {
                passed.lineTo(px, py)
            }
        }
        if started {
            canvas.strokePath(
                path: passed,
                color: rgba(126.0, 138.0, 154.0, 0.78 * alpha),
                lineWidth: dMax(6.5, 9.5 * vp),
                cap: DashLineCap.round,
                join: DashLineJoin.round,
                dash: nil
            )
            canvas.strokePath(
                path: passed,
                color: rgba(176.0, 186.0, 198.0, 0.90 * alpha),
                lineWidth: dMax(4.2, 6.4 * vp),
                cap: DashLineCap.round,
                join: DashLineJoin.round,
                dash: nil
            )
        }
    }

    // 2. Upcoming route ribbon (authentic Amap emerald/amber traffic route + white directional chevrons)
    let isRerouting = (nav.status == NavigationStatus.rerouting)
    let routeOuter = isRerouting ? rgba(186.0, 94.0, 8.0, 0.95 * alpha) : rgba(0.0, 126.0, 82.0, 0.95 * alpha)
    let routeInner = isRerouting ? rgba(245.0, 158.0, 11.0, 0.98 * alpha) : rgba(0.0, 186.0, 118.0, 0.98 * alpha)
    let outerW = dMax(8.5, 12.2 * vp)
    let innerW = dMax(5.8, 8.6 * vp)

    if nav.upcomingPoints.count >= 2 {
        let upcoming = DashPath()
        var started = false
        for pt in nav.upcomingPoints {
            let px = rx + pt.x * vp
            let py = ry + pt.y * vp
            if !started {
                upcoming.moveTo(px, py)
                started = true
            } else {
                upcoming.lineTo(px, py)
            }
        }
        if started {
            canvas.strokePath(
                path: upcoming,
                color: routeOuter,
                lineWidth: outerW,
                cap: DashLineCap.round,
                join: DashLineJoin.round,
                dash: nil
            )
            canvas.strokePath(
                path: upcoming,
                color: routeInner,
                lineWidth: innerW,
                cap: DashLineCap.round,
                join: DashLineJoin.round,
                dash: nil
            )

            // Crisp animated directional chevrons marching forward along the route ribbon
            let spacing = dMax(28.0, 38.0 * vp)
            var accum = chevronPhase * spacing
            let chevSize = dMax(2.5, 3.3 * vp)
            let chevLw = dMax(1.4, 1.8 * vp)
            for idx in 0..<(nav.upcomingPoints.count - 1) {
                let p0 = nav.upcomingPoints[idx]
                let p1 = nav.upcomingPoints[idx + 1]
                let x0 = rx + p0.x * vp
                let y0 = ry + p0.y * vp
                let dx = (p1.x - p0.x) * vp
                let dy = (p1.y - p0.y) * vp
                let segLen = pureMapSqrt(dx * dx + dy * dy)
                if segLen < 2.0 {
                    continue
                }
                let ux = dx / segLen
                let uy = dy / segLen
                let nx = -uy
                let ny = ux
                var distAlong = spacing - accum
                while distAlong <= segLen {
                    let cx = x0 + ux * distAlong
                    let cy = y0 + uy * distAlong
                    let chev = DashPath()
                    chev.moveTo(cx - ux * chevSize + nx * chevSize * 0.88, cy - uy * chevSize + ny * chevSize * 0.88)
                    chev.lineTo(cx + ux * chevSize * 0.65, cy + uy * chevSize * 0.65)
                    chev.lineTo(cx - ux * chevSize - nx * chevSize * 0.88, cy - uy * chevSize - ny * chevSize * 0.88)
                    canvas.strokePath(
                        path: chev,
                        color: rgba(255.0, 255.0, 255.0, 0.92 * alpha),
                        lineWidth: chevLw,
                        cap: DashLineCap.round,
                        join: DashLineJoin.round,
                        dash: nil
                    )
                    distAlong += spacing
                }
                accum = dRem(accum + segLen, spacing)
            }
        }
    }

    // 3. Turn node & Destination pin
    if nav.hasNextTurnPoint {
        let tx = rx + nav.nextTurnX * vp
        let ty = ry + nav.nextTurnY * vp
        canvas.fillCircle(cx: tx, cy: ty, radius: dMax(5.2, 6.8 * vp), color: rgba(22.0, 119.0, 255.0, 0.95 * alpha))
        canvas.fillCircle(cx: tx, cy: ty, radius: dMax(2.8, 3.6 * vp), color: rgba(255.0, 255.0, 255.0, alpha))
    }

    if nav.hasDestPoint {
        let dx = rx + nav.destX * vp
        let dy = ry + nav.destY * vp
        canvas.fillCircle(cx: dx, cy: dy, radius: dMax(7.0, 9.5 * vp), color: withAlpha(pal.accentDanger, 0.28 * alpha))
        canvas.fillCircle(cx: dx, cy: dy, radius: dMax(4.5, 6.2 * vp), color: withAlpha(pal.accentDanger, 0.96 * alpha))
        canvas.fillCircle(cx: dx, cy: dy, radius: dMax(2.0, 2.6 * vp), color: rgba(255.0, 255.0, 255.0, alpha))
    }
}

private func drawPureMapRiderPuck(
    canvas: DashCanvas,
    layout: PureMapLayout,
    motion: PureMapMotion,
    pal: DashThemePalette,
    headingDeg: Double
) {
    let x = layout.riderX
    let y = layout.riderY
    let s = dMax(0.72, layout.mapVpScale * 0.82)
    let breath = 0.5 + 0.5 * dSin(motion.pulseRad)
    let rad = (headingDeg - 90.0) * DASH_PI / 180.0
    let fx = dCos(rad)
    let fy = dSin(rad)
    let rx = -fy
    let ry = fx

    // 1. Continuous breathing GPS accuracy ring (keeps smooth alive motion even when parked at 0 km/h)
    let haloR = (28.0 + 7.5 * breath) * s
    canvas.fillCircle(
        cx: x,
        cy: y,
        radius: haloR,
        color: withAlpha(pal.accentPrimary, 0.11 + 0.07 * breath)
    )
    canvas.drawArc(
        cx: x,
        cy: y,
        radius: haloR,
        startDeg: 0.0,
        endDeg: 360.0,
        color: withAlpha(pal.accentPrimary, 0.22 + 0.12 * breath),
        lineWidth: dMax(1.4, 1.5 * s),
        cap: DashLineCap.round
    )

    // 2. Forward Amap blue view-cone sector
    let cone = DashPath()
    cone.moveTo(x + fx * 4.0 * s, y + fy * 4.0 * s)
    cone.lineTo(x - rx * 24.0 * s + fx * 62.0 * s, y - ry * 24.0 * s + fy * 62.0 * s)
    cone.lineTo(x + rx * 24.0 * s + fx * 62.0 * s, y + ry * 24.0 * s + fy * 62.0 * s)
    cone.close()
    canvas.save()
    canvas.clipPath(path: cone, evenOdd: false)
    canvas.fillLinearGradient(
        rect: DashRect(x: x - 68.0 * s, y: y - 68.0 * s, width: 136.0 * s, height: 136.0 * s),
        x1: x + fx * 4.0 * s,
        y1: y + fy * 4.0 * s,
        x2: x + fx * 64.0 * s,
        y2: y + fy * 64.0 * s,
        colors: [withAlpha(pal.accentPrimary, 0.30), withAlpha(pal.accentPrimary, 0.0)],
        locations: [0.0, 1.0]
    )
    canvas.restore()

    // 3. Crisp white circular puck + vibrant Amap-blue navigation delta arrow
    canvas.fillCircle(cx: x, cy: y + 2.0 * s, radius: 16.5 * s, color: rgba(14.0, 26.0, 46.0, 0.20))
    canvas.fillCircle(cx: x, cy: y, radius: 15.5 * s, color: rgba(255.0, 255.0, 255.0, 0.98))
    canvas.drawArc(
        cx: x,
        cy: y,
        radius: 15.5 * s,
        startDeg: 0.0,
        endDeg: 360.0,
        color: withAlpha(pal.accentPrimary, 0.32),
        lineWidth: dMax(1.4, 1.6 * s),
        cap: DashLineCap.round
    )

    let arrow = DashPath()
    arrow.moveTo(x + fx * 10.2 * s, y + fy * 10.2 * s)
    arrow.lineTo(x + rx * 7.6 * s - fx * 7.2 * s, y + ry * 7.6 * s - fy * 7.2 * s)
    arrow.lineTo(x - fx * 3.4 * s, y - fy * 3.4 * s)
    arrow.lineTo(x - rx * 7.6 * s - fx * 7.2 * s, y - ry * 7.6 * s - fy * 7.2 * s)
    arrow.close()
    canvas.fillPath(path: arrow, color: pal.accentPrimary)
}

private func drawPureMapFullScreenBackdrop(
    canvas: DashCanvas,
    ctx: DashThemeContext,
    stage: ResponsiveStage,
    layout: PureMapLayout,
    motion: PureMapMotion,
    pal: DashThemePalette
) {
    let sp = ctx.screen
    let fullRect = DashRect(x: 0.0, y: 0.0, width: sp.width, height: sp.height)
    canvas.fillRect(rect: fullRect, color: pal.bgPrimary)

    let liveNav = ctx.s.navigation ?? NavigationHUDState()
    let hasLiveTile = liveNav.hasMapBackdrop
    let mapHeading = liveNav.isNorthUp ? 0.0 : ((hasLiveTile || ctx.signals.isNavActive) ? liveNav.mapHeadingDeg : ctx.fx.headingSmooth)
    let riderHeading = (hasLiveTile || ctx.signals.isNavActive) ? liveNav.riderHeadingDeg : ctx.fx.headingSmooth
    let arrowRotDeg = liveNav.isNorthUp ? riderHeading : 0.0

    if hasLiveTile {
        let tilePx = dMax(256.0, liveNav.mapBackdropTilePx)
        let drawSize = tilePx * dMax(0.35, liveNav.mapBackdropScale) * layout.mapVpScale
        let anchorX = 0.5 + (liveNav.mapBackdropOffsetX / tilePx)
        let anchorY = 0.5 + (liveNav.mapBackdropOffsetY / tilePx)
        canvas.drawImage(
            name: "__nav_map_backdrop",
            cx: layout.riderX,
            cy: layout.riderY,
            width: drawSize,
            height: drawSize,
            anchorX: anchorX,
            anchorY: anchorY,
            rotationDeg: -mapHeading,
            alpha: 1.0
        )
    } else {
        drawProceduralDaylightStreetMap(
            canvas: canvas,
            ctx: ctx,
            layout: layout,
            headingDeg: mapHeading
        )
    }

    // Active route polyline (with smooth fade-out via `stage.navMixEase` + `ctx.effectiveNav`)
    if stage.navMixEase > 0.01 {
        let routeNav = ctx.signals.isNavActive ? liveNav : ctx.effectiveNav
        drawPureMapRouteOverlay(
            canvas: canvas,
            nav: routeNav,
            layout: layout,
            alpha: stage.navMixEase,
            hasLiveTile: hasLiveTile,
            chevronPhase: motion.chevronPhase,
            pal: pal
        )
    }

    drawPureMapRiderPuck(canvas: canvas, layout: layout, motion: motion, pal: pal, headingDeg: arrowRotDeg)

    // Seamless frameless frosted-daylight edge feather behind the left (or mirrored right) HUD column
    // tightly hugged to the slimmed HUD width so maximum crisp street map remains unobstructed!
    let featherW = dMin(sp.width * 0.34, layout.hudRect.width + mWx(ctx.metrics, 56.0))
    if layout.mirrored {
        let fx0 = sp.width - featherW
        canvas.fillLinearGradient(
            rect: DashRect(x: fx0, y: 0.0, width: featherW, height: sp.height),
            x1: sp.width,
            y1: sp.height * 0.5,
            x2: fx0,
            y2: sp.height * 0.5,
            colors: [
                rgba(250.0, 251.0, 253.0, 0.93),
                rgba(250.0, 251.0, 253.0, 0.84),
                rgba(250.0, 251.0, 253.0, 0.36),
                rgba(250.0, 251.0, 253.0, 0.0)
            ],
            locations: [0.0, 0.72, 0.89, 1.0]
        )
    } else {
        canvas.fillLinearGradient(
            rect: DashRect(x: 0.0, y: 0.0, width: featherW, height: sp.height),
            x1: 0.0,
            y1: sp.height * 0.5,
            x2: featherW,
            y2: sp.height * 0.5,
            colors: [
                rgba(250.0, 251.0, 253.0, 0.93),
                rgba(250.0, 251.0, 253.0, 0.84),
                rgba(250.0, 251.0, 253.0, 0.36),
                rgba(250.0, 251.0, 253.0, 0.0)
            ],
            locations: [0.0, 0.72, 0.89, 1.0]
        )
    }
}

// MARK: - Pass 2: Clipped Left-Column Speed, Turn Guidance & Telemetry HUD (Zero Keepout Overlap)

private func fillRoundedBadge(canvas: DashCanvas, rect: DashRect, radius: Double, color: DashColor) {
    let p = DashPath()
    p.addRoundedRect(rect, radius)
    canvas.fillPath(path: p, color: color)
}

private func drawPureMapSpeedAndHeader(
    canvas: DashCanvas,
    ctx: DashThemeContext,
    hud: DashRect,
    motion: PureMapMotion,
    pal: DashThemePalette
) {
    let m = ctx.metrics
    let s = ctx.s
    let textHalo = rgba(255.0, 255.0, 255.0, 0.92)

    // 1. Top Row: Mandatory HH:mm Clock + Live Source Status (+ Weather Temp if available)
    let row1Y = hud.minY + hud.height * 0.044
    let clockPt = dClamp(dMin(mSp(m, 19.5), hud.height * 0.054), m.isCompactScreen ? 10.5 : 17.5, mSp(m, 22.0))
    canvas.drawText(
        text: snapshotClockText(s),
        x: hud.minX,
        y: row1Y,
        size: clockPt,
        weight: DashFontWeight.heavy,
        color: pal.textPrimary,
        align: DashTextAlign.left,
        monoDigits: true,
        glowColor: textHalo
    )

    let src = sourceIndicator(s: s, darkStyle: false)
    let metaPt = dMin(mSp(m, 11.8), hud.height * 0.034)
    var rightTag = src.label
    if let tempC = s.weather.temperatureC {
        rightTag = "\(src.label) · \(roundInt(tempC))°C"
    }
    let dotR = mPx(m, 3.2)
    let dotX = hud.maxX - dotR
    let tagRightX = dotX - dotR - mWx(m, 5.0)
    canvas.fillCircle(cx: dotX, cy: row1Y, radius: dotR, color: src.color)
    canvas.drawText(
        text: truncateLabel(rightTag, 10),
        x: tagRightX,
        y: row1Y,
        size: metaPt,
        weight: DashFontWeight.bold,
        color: pal.textSecondary,
        align: DashTextAlign.right,
        monoDigits: true,
        glowColor: textHalo
    )

    // 2. Permanent Upper-Left Hero Speed ("左边本来放车速的地方显示速度")
    let speedInt = iMax(0, roundInt(s.speedKmh))
    let speedStr = "\(speedInt)"
    let isThreeDigit = strLen(speedStr) >= 3
    let baseHeroPt = isThreeDigit ? 88.0 : 112.0
    let maxByWidth = hud.width / (isThreeDigit ? 2.28 : 1.56)
    let heroPt = dMin(mSp(m, baseHeroPt), dMin(hud.height * 0.275, maxByWidth))
    let speedCy = hud.minY + hud.height * 0.222

    let isRegen = motion.regFrac > 0.03 && motion.regFrac > motion.outFrac
    let speedCol: DashColor
    let barAccent: DashColor
    if isRegen {
        speedCol = mixColor(pal.textPrimary, pal.accentRegen, 0.55)
        barAccent = pal.accentRegen
    } else if motion.redline > 0.02 {
        speedCol = mixColor(pal.textPrimary, pal.accentDanger, motion.redline * 0.88)
        barAccent = mixColor(pal.accentPrimary, pal.accentDanger, motion.redline)
    } else {
        speedCol = pal.textPrimary
        barAccent = pal.accentPrimary
    }

    canvas.drawText(
        text: speedStr,
        x: hud.minX,
        y: speedCy,
        size: heroPt,
        weight: DashFontWeight.heavy,
        color: speedCol,
        align: DashTextAlign.left,
        monoDigits: true,
        glowColor: textHalo,
        kern: isThreeDigit ? -3.4 : -1.6
    )

    let unitPt = dMin(mSp(m, 13.5), hud.height * 0.038)
    canvas.drawText(
        text: "km/h",
        x: hud.maxX,
        y: speedCy + heroPt * 0.27,
        size: unitPt,
        weight: DashFontWeight.heavy,
        color: pal.textSecondary,
        align: DashTextAlign.right,
        glowColor: textHalo
    )

    // 3. Sleek frameless speed progress hairline beneath hero speed
    let barY = hud.minY + hud.height * 0.374
    let barLw = mLine(m, 3.6)
    canvas.drawLine(
        x1: hud.minX,
        y1: barY,
        x2: hud.maxX,
        y2: barY,
        color: pal.trackFill,
        width: barLw,
        cap: DashLineCap.round
    )
    let fillW = hud.width * motion.speedFrac
    if fillW > 2.0 {
        canvas.drawLine(
            x1: hud.minX,
            y1: barY,
            x2: hud.minX + fillW,
            y2: barY,
            color: barAccent,
            width: barLw,
            cap: DashLineCap.round
        )
    }
}

private func drawPureMapGuidanceAndLoad(
    canvas: DashCanvas,
    ctx: DashThemeContext,
    stage: ResponsiveStage,
    hud: DashRect,
    motion: PureMapMotion,
    pal: DashThemePalette
) {
    let m = ctx.metrics
    let textHalo = rgba(255.0, 255.0, 255.0, 0.90)
    let navA = stage.navMixEase
    let cruiseA = dClamp(1.0 - navA * 1.30, 0.0, 1.0)

    let bandTop = hud.minY + hud.height * 0.415
    let bandH = hud.height * 0.200

    // 1A. Active Turn-by-Turn Navigation Guidance (placed cleanly in left-middle below speed)
    if navA > 0.02 {
        let nav = ctx.signals.isNavActive ? (ctx.s.navigation ?? ctx.effectiveNav) : ctx.effectiveNav
        let badgeCol: DashColor
        if nav.status == NavigationStatus.rerouting {
            badgeCol = pal.accentWarn
        } else if nav.status == NavigationStatus.arrived {
            badgeCol = pal.accentRegen
        } else {
            badgeCol = pal.accentPrimary
        }

        let iconBoxSz = dClamp(bandH * 0.54, mPx(m, 28.0), mPx(m, 42.0))
        let iconRect = DashRect(x: hud.minX, y: bandTop + mHy(m, 2.0), width: iconBoxSz, height: iconBoxSz)
        fillRoundedBadge(canvas: canvas, rect: iconRect, radius: mPx(m, 9.0), color: withAlpha(badgeCol, navA))

        let glyphScale = dMax(0.68, iconBoxSz / 31.0)
        drawNavTurnGlyph(
            canvas: canvas,
            cx: iconRect.midX,
            cy: iconRect.midY + mHy(m, 1.0),
            scale: glyphScale,
            maneuver: nav.maneuver,
            color: rgba(255.0, 255.0, 255.0, navA)
        )

        let textX = iconRect.maxX + mWx(m, 8.0)
        let primaryText: String
        let secondaryText: String
        if nav.status == NavigationStatus.planning {
            primaryText = "规划中"
            secondaryText = truncateLabel(nav.destinationName.isEmpty ? "计算导航路线" : nav.destinationName, 7)
        } else if nav.status == NavigationStatus.arrived {
            primaryText = "已到达"
            secondaryText = truncateLabel(nav.destinationName.isEmpty ? "导航结束" : nav.destinationName, 7)
        } else if nav.status == NavigationStatus.rerouting {
            primaryText = "偏航重算"
            secondaryText = truncateLabel(nav.destinationName.isEmpty ? "重新规划路线" : nav.destinationName, 7)
        } else {
            let distM = dClamp(nav.nextTurnDistanceMeters, 0.0, 100_000_000.0)
            primaryText = navFormatLargeTurnDist(distM)
            let road = nav.nextRoadName
            let action = navManeuverActionLabel(nav.maneuver)
            secondaryText = truncateLabel(road.isEmpty ? action : "\(action) \(road)", 8)
        }

        let distPt = dMin(mSp(m, 25.0), bandH * 0.34)
        let roadPt = dMin(mSp(m, 14.5), bandH * 0.20)
        canvas.drawText(
            text: primaryText,
            x: textX,
            y: iconRect.minY + iconBoxSz * 0.36,
            size: distPt,
            weight: DashFontWeight.heavy,
            color: withAlpha(pal.textPrimary, navA),
            align: DashTextAlign.left,
            monoDigits: true,
            glowColor: withAlpha(textHalo, navA)
        )
        canvas.drawText(
            text: secondaryText,
            x: textX,
            y: iconRect.minY + iconBoxSz * 0.84,
            size: roadPt,
            weight: DashFontWeight.bold,
            color: withAlpha(pal.textSecondary, navA),
            align: DashTextAlign.left,
            glowColor: withAlpha(textHalo, navA)
        )

        let etaY = bandTop + bandH * 0.86
        let etaPt = dMin(mSp(m, 13.0), bandH * 0.18)
        if nav.status == NavigationStatus.navigating || nav.status == NavigationStatus.rerouting {
            let remStr = "余 \(navFormatRemainingDist(nav.remainingDistanceMeters)) · \(navFormatRemainingTime(nav.remainingDurationSeconds))"
            canvas.drawText(
                text: remStr,
                x: hud.minX,
                y: etaY,
                size: etaPt,
                weight: DashFontWeight.bold,
                color: withAlpha(badgeCol, navA),
                align: DashTextAlign.left,
                monoDigits: true,
                glowColor: withAlpha(textHalo, navA)
            )
        }
    }

    // 1B. Cruise Street-Map Heading Indicator when no route is active
    if cruiseA > 0.02 {
        let deg = iMax(0, roundInt(ctx.s.headingDegrees)) % 360
        let headPt = dMin(mSp(m, 21.0), bandH * 0.30)
        let subPt = dMin(mSp(m, 12.8), bandH * 0.18)
        let headY = bandTop + bandH * 0.34
        canvas.drawText(
            text: "\(ctx.s.compassLabel) \(fmtDeg3(toDouble(deg)))°",
            x: hud.minX,
            y: headY,
            size: headPt,
            weight: DashFontWeight.heavy,
            color: withAlpha(pal.textPrimary, cruiseA),
            align: DashTextAlign.left,
            monoDigits: true,
            glowColor: withAlpha(textHalo, cruiseA)
        )
        let modeHint = (ctx.s.navigation?.hasMapBackdrop ?? false) ? "实时街景巡航" : "地图巡航待命"
        canvas.drawText(
            text: modeHint,
            x: hud.minX,
            y: bandTop + bandH * 0.72,
            size: subPt,
            weight: DashFontWeight.bold,
            color: withAlpha(pal.textMuted, cruiseA),
            align: DashTextAlign.left,
            glowColor: withAlpha(textHalo, cruiseA)
        )
    }

    // 2. Shared Motor Power (Integer W) <-> Longitudinal G-Force (±G) Single Instrument (Spec §4.2)
    let loadTop = hud.minY + hud.height * 0.640
    let loadH = hud.height * 0.132
    let valY = loadTop + loadH * 0.42
    let barY = loadTop + loadH * 0.88
    let pm = dClamp(ctx.fx.powerMix, 0.0, 1.0)
    let gm = dClamp(1.0 - ctx.fx.powerMix, 0.0, 1.0)

    let labelPt = dMin(mSp(m, 11.8), loadH * 0.26)
    let valPt = dClamp(dMin(mSp(m, 23.0), loadH * 0.52), m.isCompactScreen ? 11.0 : 18.0, mSp(m, 25.0))
    let unitPt = dMin(mSp(m, 13.0), loadH * 0.30)

    if pm > 0.02 {
        let liveW = ctx.s.vehiclePowerWatts ?? ctx.fx.lastValidPowerWatts
        let rw = roundInt(liveW)
        let isRegenW = liveW < -40.0
        let redHot = isRegenW ? 0.0 : dClamp((motion.outFrac - 0.70) / 0.30, 0.0, 1.0)
        let wCol = isRegenW
            ? pal.accentRegen
            : mixColor(mixColor(pal.textPrimary, pal.accentWarn, dClamp((motion.outFrac - 0.48) / 0.30, 0.0, 1.0)), pal.accentDanger, redHot)
        let peakW = roundInt(dMax(ctx.s.peakPowerWatts, dMax(0.0, liveW)))
        let wLabel = isRegenW ? "动能回收" : (peakW >= 50 ? "功率·峰\(peakW)W" : "实时功率")

        canvas.drawText(
            text: wLabel,
            x: hud.minX,
            y: valY + mHy(m, 2.0),
            size: labelPt,
            weight: DashFontWeight.bold,
            color: withAlpha(pal.textMuted, pm),
            align: DashTextAlign.left,
            monoDigits: true,
            glowColor: withAlpha(textHalo, pm)
        )
        canvas.drawText(
            text: "\(rw)",
            x: hud.maxX - unitPt * 1.22,
            y: valY,
            size: valPt,
            weight: DashFontWeight.heavy,
            color: withAlpha(wCol, pm),
            align: DashTextAlign.right,
            monoDigits: true,
            glowColor: withAlpha(textHalo, pm)
        )
        canvas.drawText(
            text: "W",
            x: hud.maxX,
            y: valY + valPt * 0.14,
            size: unitPt,
            weight: DashFontWeight.heavy,
            color: withAlpha(pal.textSecondary, pm),
            align: DashTextAlign.right,
            glowColor: withAlpha(textHalo, pm)
        )
    }

    if gm > 0.02 {
        let gVal = ctx.s.longitudinalG
        let gStr = dAbs(gVal) < 0.03 ? "0.00" : fmtSigned2(gVal)
        let gCol = gVal < -0.04 ? pal.accentWarn : pal.textPrimary
        let gLabel = gVal < -0.04 ? "减速制动" : "纵向加速"

        canvas.drawText(
            text: gLabel,
            x: hud.minX,
            y: valY + mHy(m, 2.0),
            size: labelPt,
            weight: DashFontWeight.bold,
            color: withAlpha(pal.textMuted, gm),
            align: DashTextAlign.left,
            glowColor: withAlpha(textHalo, gm)
        )
        canvas.drawText(
            text: gStr,
            x: hud.maxX - unitPt * 1.18,
            y: valY,
            size: valPt,
            weight: DashFontWeight.heavy,
            color: withAlpha(gCol, gm),
            align: DashTextAlign.right,
            monoDigits: true,
            glowColor: withAlpha(textHalo, gm)
        )
        canvas.drawText(
            text: "G",
            x: hud.maxX,
            y: valY + valPt * 0.14,
            size: unitPt,
            weight: DashFontWeight.heavy,
            color: withAlpha(pal.textSecondary, gm),
            align: DashTextAlign.right,
            glowColor: withAlpha(textHalo, gm)
        )
    }

    // Bidirectional load track (left = regen / -G, right = output / +G)
    let originX = hud.minX + hud.width * 0.28
    let leftSpan = originX - hud.minX
    let rightSpan = hud.maxX - originX
    let trackLw = mLine(m, 3.0)
    canvas.drawLine(x1: hud.minX, y1: barY, x2: hud.maxX, y2: barY, color: pal.trackFill, width: trackLw, cap: DashLineCap.round)

    if motion.outFrac > 0.01 {
        let outCol = mixColor(pal.accentPrimary, pal.accentDanger, dClamp((motion.outFrac - 0.68) / 0.32, 0.0, 1.0))
        canvas.drawLine(
            x1: originX,
            y1: barY,
            x2: originX + rightSpan * motion.outFrac,
            y2: barY,
            color: outCol,
            width: trackLw,
            cap: DashLineCap.round
        )
    }
    if motion.regFrac > 0.01 {
        let regCol = pm >= 0.5 ? pal.accentRegen : pal.accentWarn
        canvas.drawLine(
            x1: originX,
            y1: barY,
            x2: originX - leftSpan * motion.regFrac,
            y2: barY,
            color: regCol,
            width: trackLw,
            cap: DashLineCap.round
        )
    }
    canvas.fillCircle(cx: originX, cy: barY, radius: mPx(m, 2.2), color: pal.textMuted)
    if motion.holdFrac > 0.04 {
        canvas.fillCircle(cx: originX + rightSpan * motion.holdFrac, cy: barY, radius: mPx(m, 2.4), color: pal.accentWarn)
    }
}

private func drawPureMapBottomTelemetry(
    canvas: DashCanvas,
    ctx: DashThemeContext,
    hud: DashRect,
    pal: DashThemePalette
) {
    let m = ctx.metrics
    let s = ctx.s
    let bat = ctx.battery
    let textHalo = rgba(255.0, 255.0, 255.0, 0.90)

    let divY = hud.minY + hud.height * 0.795
    canvas.drawLine(
        x1: hud.minX,
        y1: divY,
        x2: hud.maxX,
        y2: divY,
        color: rgba(14.0, 23.0, 38.0, 0.09),
        width: mLine(m, 1.4),
        cap: DashLineCap.round
    )

    let tm = dClamp(ctx.fx.tireMix, 0.0, 1.0)
    if tm > 0.02 {
        let tpRect = DashRect(
            x: hud.minX,
            y: hud.minY + hud.height * 0.812,
            width: hud.width,
            height: mHy(m, 24.0)
        )
        drawTirePressureWidget(canvas: canvas, rect: tpRect, ctx: ctx, pal: pal, showFrame: false)
    }

    let rowY = tm > 0.02 ? (hud.minY + hud.height * 0.942) : (hud.minY + hud.height * 0.895)
    let valPt = dClamp(dMin(mSp(m, 18.5), hud.height * 0.050), m.isCompactScreen ? 10.5 : 17.5, mSp(m, 20.5))
    let subPt = dMin(mSp(m, 11.8), hud.height * 0.034)

    if bat.hasData {
        // Vehicle Battery % + Mandatory Live Voltage ("73.9V" when present) + Range/Trip
        var leftCurX = hud.minX
        if let pct = bat.percent {
            let batCol = pct <= 15 ? pal.accentDanger : (pct <= 28 ? pal.accentWarn : pal.accentRegen)
            let pctStr = "\(pct)%"
            canvas.drawText(
                text: pctStr,
                x: leftCurX,
                y: rowY,
                size: valPt,
                weight: DashFontWeight.heavy,
                color: batCol,
                align: DashTextAlign.left,
                monoDigits: true,
                glowColor: textHalo
            )
            let digitCount = dMax(1.0, toDouble(strLen(pctStr) - 1))
            leftCurX += valPt * (digitCount * 0.65 + 1.02) + mWx(m, 8.0)
            if let vt = bat.voltageText {
                canvas.drawText(
                    text: vt,
                    x: leftCurX,
                    y: rowY + mHy(m, 1.0),
                    size: subPt,
                    weight: DashFontWeight.bold,
                    color: pal.textSecondary,
                    align: DashTextAlign.left,
                    monoDigits: true,
                    glowColor: textHalo
                )
            }
        } else {
            if let vt = bat.voltageText {
                canvas.drawText(
                    text: vt,
                    x: leftCurX,
                    y: rowY,
                    size: valPt,
                    weight: DashFontWeight.heavy,
                    color: pal.accentPrimary,
                    align: DashTextAlign.left,
                    monoDigits: true,
                    glowColor: textHalo
                )
            }
        }

        let rightText: String
        if let rng = s.vehicleRangeKm {
            rightText = "续航 \(fmt1(dMax(0.0, rng)))km"
        } else {
            rightText = "里程 \(fmt1(dMax(0.0, s.displayedTripDistanceKm)))km"
        }
        canvas.drawText(
            text: rightText,
            x: hud.maxX,
            y: rowY,
            size: subPt * 1.12,
            weight: DashFontWeight.heavy,
            color: pal.textPrimary,
            align: DashTextAlign.right,
            monoDigits: true,
            glowColor: textHalo
        )
    } else {
        // Pure GPS+IMU mode: Trip Distance & Max Speed (strictly zero phone battery leak!)
        let tripStr = "\(fmt1(dMax(0.0, s.displayedTripDistanceKm)))"
        canvas.drawText(
            text: tripStr,
            x: hud.minX,
            y: rowY,
            size: valPt,
            weight: DashFontWeight.heavy,
            color: pal.textPrimary,
            align: DashTextAlign.left,
            monoDigits: true,
            glowColor: textHalo
        )
        let tripUnitX = hud.minX + valPt * toDouble(strLen(tripStr)) * 0.62 + mWx(m, 4.0)
        canvas.drawText(
            text: "km",
            x: tripUnitX,
            y: rowY + mHy(m, 2.0),
            size: subPt,
            weight: DashFontWeight.bold,
            color: pal.textMuted,
            align: DashTextAlign.left,
            glowColor: textHalo
        )

        canvas.drawText(
            text: "极速 \(fmt1(dMax(0.0, s.maxSpeedKmh)))",
            x: hud.maxX,
            y: rowY,
            size: subPt * 1.12,
            weight: DashFontWeight.heavy,
            color: pal.textSecondary,
            align: DashTextAlign.right,
            monoDigits: true,
            glowColor: textHalo
        )
    }
}

private func drawPureMapNorthCompassBadge(
    canvas: DashCanvas,
    ctx: DashThemeContext,
    layout: PureMapLayout,
    pal: DashThemePalette
) {
    let m = ctx.metrics
    let liveNav = ctx.s.navigation ?? NavigationHUDState()
    let heading = liveNav.isNorthUp ? 0.0 : ((liveNav.hasMapBackdrop || ctx.signals.isNavActive) ? liveNav.mapHeadingDeg : ctx.fx.headingSmooth)
    let cx = layout.compassCx
    let cy = layout.compassCy
    let r = mPx(m, 16.5)

    canvas.fillCircle(cx: cx, cy: cy + mHy(m, 1.5), radius: r + mPx(m, 1.0), color: rgba(14.0, 23.0, 38.0, 0.14))
    canvas.fillCircle(cx: cx, cy: cy, radius: r, color: rgba(255.0, 255.0, 255.0, 0.94))

    // Rotating North-South needle
    let rad = (-heading - 90.0) * DASH_PI / 180.0
    let ux = dCos(rad)
    let uy = dSin(rad)
    let nx = -uy
    let ny = ux
    let tipLen = r * 0.62
    let halfBase = r * 0.20

    let northNeedle = DashPath()
    northNeedle.moveTo(cx + ux * tipLen, cy + uy * tipLen)
    northNeedle.lineTo(cx + nx * halfBase, cy + ny * halfBase)
    northNeedle.lineTo(cx - nx * halfBase, cy - ny * halfBase)
    northNeedle.close()
    canvas.fillPath(path: northNeedle, color: pal.accentDanger)

    let southNeedle = DashPath()
    southNeedle.moveTo(cx - ux * tipLen * 0.78, cy - uy * tipLen * 0.78)
    southNeedle.lineTo(cx + nx * halfBase, cy + ny * halfBase)
    southNeedle.lineTo(cx - nx * halfBase, cy - ny * halfBase)
    southNeedle.close()
    canvas.fillPath(path: southNeedle, color: rgba(148.0, 163.0, 184.0, 0.85))

    canvas.drawText(
        text: "N",
        x: cx,
        y: cy - r - mHy(m, 6.5),
        size: mSp(m, 10.5),
        weight: DashFontWeight.heavy,
        color: pal.accentDanger,
        align: DashTextAlign.center,
        glowColor: rgba(255.0, 255.0, 255.0, 0.92)
    )
}

public func drawPureMapTheme(
    canvas: DashCanvas,
    powerFX: PowerFXState,
    reactiveFX: ReactiveThemeState,
    s: TelemetrySnapshot
) {
    let ctx = beginReactiveThemeFrame(
        themeKey: "puremap",
        canvas: canvas,
        state: reactiveFX,
        powerFX: powerFX,
        s: s
    )
    let pal = makePureMapPalette()
    let stage = resolveResponsiveStage(ctx: ctx, policy: UpperLayoutPolicy.expandHeroWhenNoNav)
    let layout = resolvePureMapLayout(ctx: ctx, stage: stage)
    let motion = buildPureMapMotion(ctx: ctx)

    // Pass 1 (Spec v3.3): Full-screen original daylight street map + route ribbon + rider puck (`0..W x 0..H`)
    drawPureMapFullScreenBackdrop(
        canvas: canvas,
        ctx: ctx,
        stage: stage,
        layout: layout,
        motion: motion,
        pal: pal
    )

    // Pass 2 (Spec v3.3): Strictly clip out native firmware keep-outs before drawing HUD text & readouts
    canvas.save()
    canvas.clipOutKeepouts()

    drawPureMapSpeedAndHeader(canvas: canvas, ctx: ctx, hud: layout.hudRect, motion: motion, pal: pal)
    drawPureMapGuidanceAndLoad(canvas: canvas, ctx: ctx, stage: stage, hud: layout.hudRect, motion: motion, pal: pal)
    drawPureMapBottomTelemetry(canvas: canvas, ctx: ctx, hud: layout.hudRect, pal: pal)
    drawPureMapNorthCompassBadge(canvas: canvas, ctx: ctx, layout: layout, pal: pal)

    canvas.restore()
}
