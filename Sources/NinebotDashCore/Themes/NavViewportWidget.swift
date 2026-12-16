// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// MARK: - Pluggable Cross-Theme & Multi-Resolution Navigation Viewport Widget
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.
//
// Features:
//   - 100% slot-relative & resolution-independent (auto-scales across 4.3", 5", 7", and mirrored docks).
//   - Lockstep `viewportScale` on both Amap static dark tiles and Mercator route polylines so routes
//     stay pixel-locked to street geometry at every viewport size.
//   - Auto-promotes high-contrast Simple Large Turn-Arrow mode on ultra-compact slots (`height < 138px`).
//   - Palette-injected (`DashThemePalette`) with two framing styles (`seamlessVignette` / `sportBezel`).
//   - Zero-cost short-circuit when collapsed (`!slot.isVisible`), smooth slide+fade during transitions.

public enum NavFrameStyle: String, Equatable, Sendable {
    case seamlessVignette
    case sportBezel
}

public func drawNavViewportWidget(
    canvas: DashCanvas,
    slot: SlotPlacement,
    slideOffsetX: Double,
    ctx: DashThemeContext,
    pal: DashThemePalette,
    frameStyle: NavFrameStyle
) {
    guard slot.isVisible else { return }

    let box = slot.rect
    let a = dClamp(slot.alpha, 0.0, 1.0)
    let m = ctx.metrics
    let nav = ctx.effectiveNav
    let vpScale = dMin(box.width / 228.0, box.height / 220.0)

    let isActive = nav.status == NavigationStatus.navigating
        || nav.status == NavigationStatus.rerouting
        || nav.status == NavigationStatus.arrived
        || nav.status == NavigationStatus.planning

    let accent: DashColor
    if nav.status == NavigationStatus.rerouting {
        accent = pal.accentWarn
    } else if nav.status == NavigationStatus.arrived {
        accent = pal.accentRegen
    } else {
        accent = pal.accentPrimary
    }

    let cornerR = mPx(m, frameStyle == NavFrameStyle.sportBezel ? 10.0 : 12.0)
    let clipPath = DashPath()
    clipPath.addRoundedRect(box, cornerR)

    canvas.save()
    canvas.clipPath(path: clipPath, evenOdd: false)
    if dAbs(slideOffsetX) > 0.05 {
        canvas.translate(dx: slideOffsetX, dy: 0.0)
    }

    let forceCompactSimple = box.height < 138.0
    if nav.simpleMode || forceCompactSimple {
        drawSimpleNavContent(
            canvas: canvas,
            box: box,
            vpScale: vpScale,
            alpha: a,
            nav: nav,
            s: ctx.s,
            isActive: isActive,
            accent: accent,
            pal: pal,
            frameStyle: frameStyle
        )
    } else {
        drawMapNavContent(
            canvas: canvas,
            box: box,
            vpScale: vpScale,
            alpha: a,
            nav: nav,
            s: ctx.s,
            isActive: isActive,
            accent: accent,
            pal: pal,
            frameStyle: frameStyle
        )
    }

    canvas.restore()

    // Frameless cluster integration (Spec v3.2: NO 4-sided web card border around navigation viewport!)
    let edgeAccent = withAlpha(accent, (frameStyle == NavFrameStyle.sportBezel ? 0.72 : 0.52) * a)
    let tickY = box.y + dMax(2.6, 3.0 * vpScale)
    let pad = 12.0 * vpScale
    let span = (frameStyle == NavFrameStyle.sportBezel ? 36.0 : 26.0) * vpScale
    let lw = dMax(1.6, 2.0 * vpScale)
    canvas.drawLine(x1: box.x + pad, y1: tickY, x2: box.x + pad + span, y2: tickY, color: edgeAccent, width: lw, cap: DashLineCap.round)
    if frameStyle == NavFrameStyle.seamlessVignette {
        canvas.drawLine(x1: box.maxX - pad - span, y1: tickY, x2: box.maxX - pad, y2: tickY, color: edgeAccent, width: lw, cap: DashLineCap.round)
    }
}

private func drawMapNavContent(
    canvas: DashCanvas,
    box: DashRect,
    vpScale: Double,
    alpha: Double,
    nav: NavigationHUDState,
    s: TelemetrySnapshot,
    isActive: Bool,
    accent: DashColor,
    pal: DashThemePalette,
    frameStyle: NavFrameStyle
) {
    let bgCol = pal.isDark ? withAlpha(pal.bgPrimary, alpha) : rgba(14.0, 22.0, 36.0, alpha)
    canvas.fillRect(rect: box, color: bgCol)

    let headerReserved = 44.0 * vpScale
    let mapRect = DashRect(x: box.x, y: box.y + headerReserved, width: box.width, height: dMax(20.0, box.height - headerReserved))
    let riderX = box.midX
    let riderY = box.y + box.height * 0.718
    let heading = nav.isNorthUp ? 0.0 : ((nav.hasMapBackdrop || isActive) ? nav.mapHeadingDeg : s.headingDegrees)
    let riderHeading = (nav.hasMapBackdrop || isActive) ? nav.riderHeadingDeg : s.headingDegrees
    let arrowRotDeg = nav.isNorthUp ? riderHeading : 0.0

    drawNavHorizonGrid(
        canvas: canvas,
        riderX: riderX,
        riderY: riderY,
        vpScale: vpScale,
        headingDeg: heading,
        accent: accent,
        alpha: alpha
    )

    if nav.hasMapBackdrop {
        let tilePx = dMax(256.0, nav.mapBackdropTilePx)
        // Lockstep `vpScale` keeps raster streets aligned 1:1 with projected vector route points!
        let drawSize = tilePx * dMax(0.25, nav.mapBackdropScale) * vpScale
        let anchorX = 0.5 + (nav.mapBackdropOffsetX / tilePx)
        let anchorY = 0.5 + (nav.mapBackdropOffsetY / tilePx)
        canvas.drawImage(
            name: "__nav_map_backdrop",
            cx: riderX,
            cy: riderY,
            width: drawSize,
            height: drawSize,
            anchorX: anchorX,
            anchorY: anchorY,
            rotationDeg: -heading,
            alpha: 0.92 * alpha
        )
        canvas.fillRect(rect: box, color: rgba(2.0, 5.0, 11.0, 0.24 * alpha))
    }

    if isActive {
        drawNavRouteRibbon(
            canvas: canvas,
            nav: nav,
            riderX: riderX,
            riderY: riderY,
            vpScale: vpScale,
            alpha: alpha,
            accent: accent,
            pal: pal
        )
    }

    drawNavRiderDelta(canvas: canvas, x: riderX, y: riderY, vpScale: vpScale, alpha: alpha, accent: accent, headingDeg: arrowRotDeg)
    drawNavNorthMarker(
        canvas: canvas,
        mapRect: mapRect,
        riderX: riderX,
        riderY: riderY,
        vpScale: vpScale,
        alpha: alpha,
        headingDeg: heading,
        pal: pal
    )

    // 4-edge OLED/Cluster scrims so map edges melt seamlessly into `pal.bgPrimary` with ZERO web box frame!
    let scrimBase = pal.isDark ? pal.bgPrimary : rgba(14.0, 22.0, 36.0)
    let topScrimH = 88.0 * vpScale
    let botScrimH = 34.0 * vpScale
    let sideScrimW = 16.0 * vpScale

    canvas.fillLinearGradient(
        rect: DashRect(x: box.x, y: box.y, width: box.width, height: topScrimH),
        x1: box.midX, y1: box.y, x2: box.midX, y2: box.y + topScrimH,
        colors: [withAlpha(scrimBase, 0.97 * alpha), withAlpha(scrimBase, 0.84 * alpha), withAlpha(scrimBase, 0.0)],
        locations: [0.0, 0.72, 1.0]
    )
    canvas.fillLinearGradient(
        rect: DashRect(x: box.x, y: box.y + box.height - botScrimH, width: box.width, height: botScrimH),
        x1: box.midX, y1: box.maxY - botScrimH, x2: box.midX, y2: box.maxY,
        colors: [withAlpha(scrimBase, 0.0), withAlpha(scrimBase, 0.84 * alpha), withAlpha(scrimBase, 0.98 * alpha)],
        locations: [0.0, 0.58, 1.0]
    )
    if pal.isDark {
        canvas.fillLinearGradient(
            rect: DashRect(x: box.x, y: box.y, width: sideScrimW, height: box.height),
            x1: box.x, y1: box.midY, x2: box.x + sideScrimW, y2: box.midY,
            colors: [withAlpha(scrimBase, 0.82 * alpha), withAlpha(scrimBase, 0.0)],
            locations: [0.0, 1.0]
        )
        canvas.fillLinearGradient(
            rect: DashRect(x: box.maxX - sideScrimW, y: box.y, width: sideScrimW, height: box.height),
            x1: box.maxX - sideScrimW, y1: box.midY, x2: box.maxX, y2: box.midY,
            colors: [withAlpha(scrimBase, 0.0), withAlpha(scrimBase, 0.82 * alpha)],
            locations: [0.0, 1.0]
        )
    }

    drawNavHeaderOverlay(
        canvas: canvas,
        box: box,
        vpScale: vpScale,
        alpha: alpha,
        nav: nav,
        s: s,
        isActive: isActive,
        accent: accent,
        pal: pal
    )
    drawNavFooterOverlay(
        canvas: canvas,
        box: box,
        vpScale: vpScale,
        alpha: alpha,
        nav: nav,
        isActive: isActive,
        accent: accent,
        pal: pal
    )
}

private func drawSimpleNavContent(
    canvas: DashCanvas,
    box: DashRect,
    vpScale: Double,
    alpha: Double,
    nav: NavigationHUDState,
    s: TelemetrySnapshot,
    isActive: Bool,
    accent: DashColor,
    pal: DashThemePalette,
    frameStyle: NavFrameStyle
) {
    let bgCol = pal.isDark ? withAlpha(pal.bgPrimary, alpha) : rgba(14.0, 22.0, 36.0, alpha)
    canvas.fillRect(rect: box, color: bgCol)
    canvas.drawRadialGlow(
        cx: box.midX,
        cy: box.y + 64.0 * vpScale,
        radius: 78.0 * vpScale,
        innerColor: withAlpha(accent, (isActive ? 0.16 : 0.10) * alpha),
        outerColor: withAlpha(accent, 0.0)
    )

    let maneuver = isActive ? nav.maneuver : NavigationManeuver.straight
    let glyphScale = (isActive ? 3.10 : 2.55) * vpScale
    let glyphColor = withAlpha(accent, (isActive ? 1.0 : 0.85) * alpha)
    drawNavTurnGlyph(
        canvas: canvas,
        cx: box.midX,
        cy: box.y + 62.0 * vpScale,
        scale: glyphScale,
        maneuver: maneuver,
        color: glyphColor
    )

    let textScale = dMax(0.66, vpScale)
    let primaryText: String
    let primarySize: Double
    let primaryColor: DashColor
    let bottomText: String
    let bottomSize: Double
    let bottomColor: DashColor

    if nav.status == NavigationStatus.planning {
        primaryText = "规划中"
        primarySize = 34.0 * textScale
        primaryColor = rgba(248.0, 251.0, 255.0, alpha)
        bottomText = truncateLabel(nav.destinationName.isEmpty ? "正在计算路线" : nav.destinationName, 8)
        bottomSize = 18.0 * textScale
        bottomColor = rgba(202.0, 214.0, 230.0, alpha)
    } else if nav.status == NavigationStatus.arrived {
        primaryText = "已到达"
        primarySize = 36.0 * textScale
        primaryColor = withAlpha(lightenColor(pal.accentRegen, 0.35), alpha)
        bottomText = "导航结束"
        bottomSize = 20.0 * textScale
        bottomColor = withAlpha(pal.accentRegen, alpha)
    } else if nav.status == NavigationStatus.rerouting {
        primaryText = "重算中"
        primarySize = 34.0 * textScale
        primaryColor = withAlpha(pal.accentWarn, alpha)
        bottomText = nav.remainingDistanceMeters > 1.0 ? "余 \(navFormatRemainingDist(nav.remainingDistanceMeters))" : "正在重新规划"
        bottomSize = 22.0 * textScale
        bottomColor = rgba(202.0, 214.0, 230.0, alpha)
    } else {
        let turnM = dClamp(nav.nextTurnDistanceMeters, 0.0, 100_000_000.0)
        let remM = dClamp(nav.remainingDistanceMeters, 0.0, 100_000_000.0)
        primaryText = navFormatLargeTurnDist(turnM)
        primarySize = (turnM >= 10_000.0 ? 40.0 : 44.0) * textScale
        primaryColor = rgba(248.0, 251.0, 255.0, alpha)
        let isFinalLeg = remM < 1000.0 && dAbs(remM - turnM) < 25.0
        if isFinalLeg {
            bottomText = "即将到达终点"
            bottomSize = 20.0 * textScale
            bottomColor = withAlpha(lightenColor(pal.accentRegen, 0.30), alpha)
        } else {
            bottomText = "余 \(navFormatRemainingDist(remM))"
            bottomSize = 24.0 * textScale
            bottomColor = withAlpha(lightenColor(accent, 0.32), alpha)
        }
    }

    canvas.drawText(
        text: primaryText,
        x: box.midX,
        y: box.y + 138.0 * vpScale,
        size: primarySize,
        weight: DashFontWeight.heavy,
        color: primaryColor,
        align: DashTextAlign.center,
        monoDigits: true,
        glowColor: withAlpha(accent, 0.30 * alpha),
        skew: 0.0,
        kern: -0.4,
        strokeColor: nil,
        strokeWidthPercent: 0.0
    )

    canvas.drawLine(
        x1: box.midX - 44.0 * vpScale,
        y1: box.y + 170.0 * vpScale,
        x2: box.midX + 44.0 * vpScale,
        y2: box.y + 170.0 * vpScale,
        color: withAlpha(accent, 0.28 * alpha),
        width: dMax(1.4, 1.6 * vpScale),
        cap: DashLineCap.round
    )

    canvas.drawText(
        text: bottomText,
        x: box.midX,
        y: box.y + 196.0 * vpScale,
        size: bottomSize,
        weight: DashFontWeight.heavy,
        color: bottomColor,
        align: DashTextAlign.center,
        monoDigits: true
    )
}

private func drawNavHorizonGrid(
    canvas: DashCanvas,
    riderX: Double,
    riderY: Double,
    vpScale: Double,
    headingDeg: Double,
    accent: DashColor,
    alpha: Double
) {
    let rad = -headingDeg * DASH_PI / 180.0
    let cosA = dCos(rad)
    let sinA = dSin(rad)
    let axisCol = withAlpha(accent, 0.14 * alpha)
    let span = 95.0 * vpScale
    let lw = dMax(1.4, 1.6 * vpScale)

    canvas.drawLine(
        x1: riderX - span * cosA, y1: riderY - span * sinA,
        x2: riderX + span * cosA, y2: riderY + span * sinA,
        color: axisCol, width: lw, cap: DashLineCap.butt
    )
    canvas.drawLine(
        x1: riderX + span * sinA, y1: riderY - span * cosA,
        x2: riderX - span * sinA, y2: riderY + span * cosA,
        color: axisCol, width: lw, cap: DashLineCap.butt
    )
    canvas.drawArc(cx: riderX, cy: riderY, radius: 44.0 * vpScale, startDeg: 196.0, endDeg: 344.0, color: withAlpha(accent, 0.24 * alpha), lineWidth: lw, cap: DashLineCap.round)
    canvas.drawArc(cx: riderX, cy: riderY, radius: 84.0 * vpScale, startDeg: 210.0, endDeg: 330.0, color: withAlpha(accent, 0.14 * alpha), lineWidth: lw, cap: DashLineCap.round)
}

private func drawNavRouteRibbon(
    canvas: DashCanvas,
    nav: NavigationHUDState,
    riderX: Double,
    riderY: Double,
    vpScale: Double,
    alpha: Double,
    accent: DashColor,
    pal: DashThemePalette
) {
    if nav.passedPoints.count >= 2 {
        let passed = DashPath()
        var started = false
        for pt in nav.passedPoints {
            let px = riderX + pt.x * vpScale
            let py = riderY + pt.y * vpScale
            if !started {
                passed.moveTo(px, py)
                started = true
            } else {
                passed.lineTo(px, py)
            }
        }
        if started {
            let d = dMax(3.0, 5.0 * vpScale)
            canvas.strokePath(
                path: passed,
                color: rgba(146.0, 166.0, 192.0, 0.55 * alpha),
                lineWidth: dMax(2.0, 3.0 * vpScale),
                cap: DashLineCap.round,
                join: DashLineJoin.round,
                dash: [d, d]
            )
        }
    }

    if nav.upcomingPoints.count >= 2 {
        let path = DashPath()
        var started = false
        for pt in nav.upcomingPoints {
            let px = riderX + pt.x * vpScale
            let py = riderY + pt.y * vpScale
            if !started {
                path.moveTo(px, py)
                started = true
            } else {
                path.lineTo(px, py)
            }
        }
        if started {
            canvas.strokePath(path: path, color: withAlpha(accent, 0.26 * alpha), lineWidth: dMax(6.0, 12.0 * vpScale), cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
            canvas.strokePath(path: path, color: withAlpha(accent, 0.94 * alpha), lineWidth: dMax(3.0, 5.2 * vpScale), cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
            canvas.strokePath(path: path, color: rgba(255.0, 255.0, 255.0, 0.90 * alpha), lineWidth: dMax(1.4, 2.0 * vpScale), cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
        }
    }

    if nav.hasNextTurnPoint {
        let tx = riderX + nav.nextTurnX * vpScale
        let ty = riderY + nav.nextTurnY * vpScale
        canvas.fillCircle(cx: tx, cy: ty, radius: dMax(3.5, 6.0 * vpScale), color: withAlpha(pal.accentWarn, 0.34 * alpha))
        canvas.fillCircle(cx: tx, cy: ty, radius: dMax(2.0, 3.0 * vpScale), color: rgba(255.0, 255.0, 255.0, alpha))
    }

    if nav.hasDestPoint {
        let dx = riderX + nav.destX * vpScale
        let dy = riderY + nav.destY * vpScale
        canvas.fillCircle(cx: dx, cy: dy, radius: dMax(4.5, 7.5 * vpScale), color: withAlpha(pal.accentRegen, 0.36 * alpha))
        canvas.fillCircle(cx: dx, cy: dy, radius: dMax(2.2, 3.5 * vpScale), color: withAlpha(lightenColor(pal.accentRegen, 0.35), alpha))
    }
}

private func drawNavRiderDelta(
    canvas: DashCanvas,
    x: Double,
    y: Double,
    vpScale: Double,
    alpha: Double,
    accent: DashColor,
    headingDeg: Double
) {
    let s = dMax(0.65, vpScale)
    let rad = (headingDeg - 90.0) * DASH_PI / 180.0
    let fx = dCos(rad)
    let fy = dSin(rad)
    let rx = -fy
    let ry = fx

    let cone = DashPath()
    cone.moveTo(x + fx * 4.0 * s, y + fy * 4.0 * s)
    cone.lineTo(x - rx * 19.0 * s + fx * 46.0 * s, y - ry * 19.0 * s + fy * 46.0 * s)
    cone.lineTo(x + rx * 19.0 * s + fx * 46.0 * s, y + ry * 19.0 * s + fy * 46.0 * s)
    cone.close()
    canvas.save()
    canvas.clipPath(path: cone, evenOdd: false)
    canvas.fillLinearGradient(
        rect: DashRect(x: x - 52.0 * s, y: y - 52.0 * s, width: 104.0 * s, height: 104.0 * s),
        x1: x + fx * 4.0 * s, y1: y + fy * 4.0 * s,
        x2: x + fx * 48.0 * s, y2: y + fy * 48.0 * s,
        colors: [withAlpha(accent, 0.30 * alpha), withAlpha(accent, 0.0)],
        locations: [0.0, 1.0]
    )
    canvas.restore()

    let ship = DashPath()
    ship.moveTo(x + fx * 11.5 * s, y + fy * 11.5 * s)
    ship.lineTo(x + rx * 8.5 * s - fx * 7.5 * s, y + ry * 8.5 * s - fy * 7.5 * s)
    ship.lineTo(x - fx * 3.5 * s, y - fy * 3.5 * s)
    ship.lineTo(x - rx * 8.5 * s - fx * 7.5 * s, y - ry * 8.5 * s - fy * 7.5 * s)
    ship.close()
    canvas.fillPath(path: ship, color: rgba(248.0, 251.0, 255.0, alpha))
    canvas.strokePath(path: ship, color: withAlpha(accent, alpha), lineWidth: dMax(1.4, 1.8 * s), cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
}

private func drawNavNorthMarker(
    canvas: DashCanvas,
    mapRect: DashRect,
    riderX: Double,
    riderY: Double,
    vpScale: Double,
    alpha: Double,
    headingDeg: Double,
    pal: DashThemePalette
) {
    let rad = (-headingDeg - 90.0) * DASH_PI / 180.0
    let padX = 18.0 * vpScale
    let nx = dClamp(riderX + dCos(rad) * 62.0 * vpScale, mapRect.x + padX, mapRect.maxX - padX)
    let ny = dClamp(riderY + dSin(rad) * 44.0 * vpScale, mapRect.y + 24.0 * vpScale, mapRect.maxY - 34.0 * vpScale)
    canvas.drawText(
        text: "N",
        x: nx,
        y: ny,
        size: dMax(10.0, 12.5 * vpScale),
        weight: DashFontWeight.heavy,
        color: withAlpha(lightenColor(pal.accentDanger, 0.25), alpha),
        align: DashTextAlign.center,
        glowColor: rgba(0.0, 0.0, 0.0, 0.90 * alpha)
    )
}

private func drawNavHeaderOverlay(
    canvas: DashCanvas,
    box: DashRect,
    vpScale: Double,
    alpha: Double,
    nav: NavigationHUDState,
    s: TelemetrySnapshot,
    isActive: Bool,
    accent: DashColor,
    pal: DashThemePalette
) {
    let maneuver = isActive ? nav.maneuver : NavigationManeuver.straight
    drawNavTurnGlyph(
        canvas: canvas,
        cx: box.x + 28.0 * vpScale,
        cy: box.y + 39.0 * vpScale,
        scale: dMax(0.85, 1.52 * vpScale),
        maneuver: maneuver,
        color: withAlpha(accent, alpha)
    )

    let tScale = dMax(0.68, vpScale)
    let primary: String
    let primarySize: Double
    let secondary: String
    let secondarySize: Double

    if nav.status == NavigationStatus.planning {
        primary = "规划中"
        primarySize = 31.0 * tScale
        secondary = truncateLabel(nav.destinationName.isEmpty ? "计算导航路线" : nav.destinationName, 8)
        secondarySize = 18.0 * tScale
    } else if nav.status == NavigationStatus.arrived {
        primary = "已到达"
        primarySize = 31.0 * tScale
        secondary = truncateLabel(nav.destinationName.isEmpty ? "目的地附近" : nav.destinationName, 8)
        secondarySize = 18.0 * tScale
    } else if nav.status == NavigationStatus.rerouting {
        primary = "偏航重算"
        primarySize = 28.0 * tScale
        secondary = truncateLabel(nav.destinationName.isEmpty ? "重新规划中" : nav.destinationName, 8)
        secondarySize = 18.0 * tScale
    } else {
        let distM = dClamp(nav.nextTurnDistanceMeters, 0.0, 100_000_000.0)
        primary = navFormatLargeTurnDist(distM)
        primarySize = (distM >= 10_000.0 ? 31.0 : 34.0) * tScale
        let road = nav.nextRoadName
        let prefix = navManeuverActionLabel(nav.maneuver)
        secondary = truncateLabel(road.isEmpty ? prefix : "\(prefix) \(road)", 8)
        secondarySize = 18.5 * tScale
    }

    canvas.drawText(
        text: primary,
        x: box.x + 56.0 * vpScale,
        y: box.y + 27.0 * vpScale,
        size: primarySize,
        weight: DashFontWeight.heavy,
        color: rgba(248.0, 251.0, 255.0, alpha),
        align: DashTextAlign.left,
        monoDigits: true,
        glowColor: withAlpha(accent, 0.32 * alpha),
        kern: -0.4
    )
    canvas.drawText(
        text: secondary,
        x: box.x + 56.0 * vpScale,
        y: box.y + 57.0 * vpScale,
        size: secondarySize,
        weight: DashFontWeight.bold,
        color: rgba(224.0, 240.0, 255.0, alpha),
        align: DashTextAlign.left,
        glowColor: rgba(0.0, 0.0, 0.0, 0.85 * alpha)
    )
}

private func drawNavFooterOverlay(
    canvas: DashCanvas,
    box: DashRect,
    vpScale: Double,
    alpha: Double,
    nav: NavigationHUDState,
    isActive: Bool,
    accent: DashColor,
    pal: DashThemePalette
) {
    let y = box.maxY - 13.0 * vpScale
    let padX = 12.0 * vpScale
    let fSize = dMax(10.5, 13.5 * vpScale)

    if isActive && nav.status != NavigationStatus.arrived {
        canvas.drawText(
            text: "余 \(navFormatRemainingDist(nav.remainingDistanceMeters))",
            x: box.x + padX,
            y: y,
            size: fSize,
            weight: DashFontWeight.heavy,
            color: rgba(248.0, 251.0, 255.0, alpha),
            align: DashTextAlign.left,
            monoDigits: true
        )
        canvas.drawText(
            text: navFormatRemainingTime(nav.remainingDurationSeconds),
            x: box.maxX - padX,
            y: y,
            size: fSize,
            weight: DashFontWeight.heavy,
            color: withAlpha(lightenColor(accent, 0.18), alpha),
            align: DashTextAlign.right,
            monoDigits: true
        )
    } else if nav.status == NavigationStatus.arrived {
        canvas.drawText(
            text: "导航结束",
            x: box.midX,
            y: y,
            size: fSize,
            weight: DashFontWeight.heavy,
            color: withAlpha(pal.accentRegen, alpha),
            align: DashTextAlign.center
        )
    }
}

public func drawNavTurnGlyph(
    canvas: DashCanvas,
    cx: Double,
    cy: Double,
    scale: Double,
    maneuver: NavigationManeuver,
    color: DashColor
) {
    let u = dMax(0.70, scale)
    let lw = 2.6 * u + 0.6
    let hasHalo = u >= 2.1
    let haloCol = withAlpha(color, color.a * 0.22)
    let haloLw = lw * 2.1

    let p = DashPath()
    if maneuver == NavigationManeuver.left {
        p.moveTo(cx + 5.0 * u, cy + 12.0 * u)
        p.lineTo(cx + 5.0 * u, cy - 2.0 * u)
        p.lineTo(cx - 8.0 * u, cy - 2.0 * u)
        let head = DashPath()
        head.moveTo(cx - 2.0 * u, cy - 9.0 * u)
        head.lineTo(cx - 10.0 * u, cy - 2.0 * u)
        head.lineTo(cx - 2.0 * u, cy + 5.0 * u)
        if hasHalo {
            canvas.strokePath(path: p, color: haloCol, lineWidth: haloLw, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
            canvas.strokePath(path: head, color: haloCol, lineWidth: haloLw, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
        }
        canvas.strokePath(path: p, color: color, lineWidth: lw, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
        canvas.strokePath(path: head, color: color, lineWidth: lw, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    } else if maneuver == NavigationManeuver.right {
        p.moveTo(cx - 5.0 * u, cy + 12.0 * u)
        p.lineTo(cx - 5.0 * u, cy - 2.0 * u)
        p.lineTo(cx + 8.0 * u, cy - 2.0 * u)
        let head = DashPath()
        head.moveTo(cx + 2.0 * u, cy - 9.0 * u)
        head.lineTo(cx + 10.0 * u, cy - 2.0 * u)
        head.lineTo(cx + 2.0 * u, cy + 5.0 * u)
        if hasHalo {
            canvas.strokePath(path: p, color: haloCol, lineWidth: haloLw, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
            canvas.strokePath(path: head, color: haloCol, lineWidth: haloLw, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
        }
        canvas.strokePath(path: p, color: color, lineWidth: lw, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
        canvas.strokePath(path: head, color: color, lineWidth: lw, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    } else if maneuver == NavigationManeuver.slightLeft {
        canvas.drawLine(x1: cx + 3.0 * u, y1: cy + 12.0 * u, x2: cx + 3.0 * u, y2: cy - 9.0 * u, color: withAlpha(color, color.a * 0.28), width: lw * 0.72, cap: DashLineCap.round)
        p.moveTo(cx + 3.0 * u, cy + 12.0 * u)
        p.lineTo(cx + 3.0 * u, cy + 1.0 * u)
        p.lineTo(cx - 7.0 * u, cy - 9.0 * u)
        let head = DashPath()
        head.moveTo(cx - 8.5 * u, cy - 2.0 * u)
        head.lineTo(cx - 8.5 * u, cy - 10.5 * u)
        head.lineTo(cx, cy - 10.5 * u)
        if hasHalo {
            canvas.strokePath(path: p, color: haloCol, lineWidth: haloLw, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
            canvas.strokePath(path: head, color: haloCol, lineWidth: haloLw, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
        }
        canvas.strokePath(path: p, color: color, lineWidth: lw, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
        canvas.strokePath(path: head, color: color, lineWidth: lw * 0.94, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    } else if maneuver == NavigationManeuver.slightRight {
        canvas.drawLine(x1: cx - 3.0 * u, y1: cy + 12.0 * u, x2: cx - 3.0 * u, y2: cy - 9.0 * u, color: withAlpha(color, color.a * 0.28), width: lw * 0.72, cap: DashLineCap.round)
        p.moveTo(cx - 3.0 * u, cy + 12.0 * u)
        p.lineTo(cx - 3.0 * u, cy + 1.0 * u)
        p.lineTo(cx + 7.0 * u, cy - 9.0 * u)
        let head = DashPath()
        head.moveTo(cx + 8.5 * u, cy - 2.0 * u)
        head.lineTo(cx + 8.5 * u, cy - 10.5 * u)
        head.lineTo(cx, cy - 10.5 * u)
        if hasHalo {
            canvas.strokePath(path: p, color: haloCol, lineWidth: haloLw, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
            canvas.strokePath(path: head, color: haloCol, lineWidth: haloLw, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
        }
        canvas.strokePath(path: p, color: color, lineWidth: lw, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
        canvas.strokePath(path: head, color: color, lineWidth: lw * 0.94, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    } else if maneuver == NavigationManeuver.sharpLeft {
        p.moveTo(cx + 6.0 * u, cy + 12.0 * u)
        p.lineTo(cx + 6.0 * u, cy - 7.0 * u)
        p.lineTo(cx - 7.0 * u, cy + 6.0 * u)
        let head = DashPath()
        head.moveTo(cx - 8.5 * u, cy - 1.0 * u)
        head.lineTo(cx - 8.5 * u, cy + 7.5 * u)
        head.lineTo(cx, cy + 7.5 * u)
        if hasHalo {
            canvas.strokePath(path: p, color: haloCol, lineWidth: haloLw, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
            canvas.strokePath(path: head, color: haloCol, lineWidth: haloLw, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
        }
        canvas.strokePath(path: p, color: color, lineWidth: lw, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
        canvas.strokePath(path: head, color: color, lineWidth: lw * 0.94, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    } else if maneuver == NavigationManeuver.sharpRight {
        p.moveTo(cx - 6.0 * u, cy + 12.0 * u)
        p.lineTo(cx - 6.0 * u, cy - 7.0 * u)
        p.lineTo(cx + 7.0 * u, cy + 6.0 * u)
        let head = DashPath()
        head.moveTo(cx + 8.5 * u, cy - 1.0 * u)
        head.lineTo(cx + 8.5 * u, cy + 7.5 * u)
        head.lineTo(cx, cy + 7.5 * u)
        if hasHalo {
            canvas.strokePath(path: p, color: haloCol, lineWidth: haloLw, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
            canvas.strokePath(path: head, color: haloCol, lineWidth: haloLw, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
        }
        canvas.strokePath(path: p, color: color, lineWidth: lw, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
        canvas.strokePath(path: head, color: color, lineWidth: lw * 0.94, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    } else if maneuver == NavigationManeuver.uTurn {
        p.moveTo(cx + 6.0 * u, cy + 12.0 * u)
        p.lineTo(cx + 6.0 * u, cy - 5.0 * u)
        p.lineTo(cx - 6.0 * u, cy - 5.0 * u)
        p.lineTo(cx - 6.0 * u, cy + 7.0 * u)
        let head = DashPath()
        head.moveTo(cx - 11.0 * u, cy + 2.0 * u)
        head.lineTo(cx - 6.0 * u, cy + 9.0 * u)
        head.lineTo(cx - 1.0 * u, cy + 2.0 * u)
        if hasHalo {
            canvas.strokePath(path: p, color: haloCol, lineWidth: haloLw, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
            canvas.strokePath(path: head, color: haloCol, lineWidth: haloLw, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
        }
        canvas.strokePath(path: p, color: color, lineWidth: lw, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
        canvas.strokePath(path: head, color: color, lineWidth: lw, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    } else if maneuver == NavigationManeuver.roundabout {
        let head = DashPath()
        head.moveTo(cx + 3.0 * u, cy - 9.5 * u)
        head.lineTo(cx + 10.0 * u, cy - 9.5 * u)
        head.lineTo(cx + 10.0 * u, cy - 2.5 * u)
        if hasHalo {
            canvas.drawArc(cx: cx, cy: cy + 1.0 * u, radius: 6.0 * u, startDeg: 0.0, endDeg: 360.0, color: haloCol, lineWidth: haloLw * 0.85, cap: DashLineCap.round)
        }
        canvas.drawLine(x1: cx, y1: cy + 13.0 * u, x2: cx, y2: cy + 6.0 * u, color: color, width: lw * 0.90, cap: DashLineCap.round)
        canvas.drawArc(cx: cx, cy: cy + 1.0 * u, radius: 6.0 * u, startDeg: 0.0, endDeg: 360.0, color: color, lineWidth: lw * 0.86, cap: DashLineCap.round)
        canvas.drawLine(x1: cx + 4.0 * u, y1: cy - 3.5 * u, x2: cx + 9.0 * u, y2: cy - 9.0 * u, color: color, width: lw * 0.90, cap: DashLineCap.round)
        canvas.strokePath(path: head, color: color, lineWidth: lw * 0.86, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    } else if maneuver == NavigationManeuver.arrive {
        if hasHalo {
            canvas.drawArc(cx: cx, cy: cy, radius: 10.0 * u, startDeg: 0.0, endDeg: 360.0, color: haloCol, lineWidth: haloLw * 0.85, cap: DashLineCap.round)
        }
        canvas.drawArc(cx: cx, cy: cy, radius: 10.0 * u, startDeg: 0.0, endDeg: 360.0, color: color, lineWidth: lw * 0.88, cap: DashLineCap.round)
        canvas.fillCircle(cx: cx, cy: cy, radius: 4.0 * u, color: color)
    } else {
        p.moveTo(cx, cy + 12.0 * u)
        p.lineTo(cx, cy - 10.0 * u)
        let head = DashPath()
        head.moveTo(cx - 7.0 * u, cy - 3.0 * u)
        head.lineTo(cx, cy - 11.0 * u)
        head.lineTo(cx + 7.0 * u, cy - 3.0 * u)
        if hasHalo {
            canvas.strokePath(path: p, color: haloCol, lineWidth: haloLw, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
            canvas.strokePath(path: head, color: haloCol, lineWidth: haloLw, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
        }
        canvas.strokePath(path: p, color: color, lineWidth: lw, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
        canvas.strokePath(path: head, color: color, lineWidth: lw, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    }
}

public func navManeuverActionLabel(_ m: NavigationManeuver) -> String {
    if m == NavigationManeuver.left {
        return "左转"
    }
    if m == NavigationManeuver.right {
        return "右转"
    }
    if m == NavigationManeuver.slightLeft {
        return "左前方"
    }
    if m == NavigationManeuver.slightRight {
        return "右前方"
    }
    if m == NavigationManeuver.sharpLeft {
        return "左后转"
    }
    if m == NavigationManeuver.sharpRight {
        return "右后转"
    }
    if m == NavigationManeuver.uTurn {
        return "掉头"
    }
    if m == NavigationManeuver.roundabout {
        return "环岛"
    }
    if m == NavigationManeuver.arrive {
        return "到达"
    }
    return "直行"
}

public func navFormatLargeTurnDist(_ meters: Double) -> String {
    let m = dClamp(meters, 0.0, 100_000_000.0)
    if m < 1000.0 {
        let rounded = iMax(0, roundInt(m / 5.0) * 5)
        return "\(rounded)米"
    }
    if m < 10_000.0 {
        return "\(fmt1(m / 1000.0))km"
    }
    return "\(roundInt(m / 1000.0))km"
}

public func navFormatRemainingDist(_ meters: Double) -> String {
    let m = dClamp(meters, 0.0, 100_000_000.0)
    if m < 1000.0 {
        return "\(iMax(0, roundInt(m)))m"
    }
    return "\(fmt1(m / 1000.0))km"
}

public func navFormatRemainingTime(_ seconds: Double) -> String {
    let clamped = dClamp(seconds, 0.0, 864_000.0)
    if clamped <= 0.0 {
        return "--分"
    }
    let mins = iMax(1, roundInt(clamped / 60.0))
    if mins < 60 {
        return "约\(mins)分"
    }
    let h = mins / 60
    let rem = mins % 60
    return rem == 0 ? "约\(h)时" : "约\(h)时\(rem)分"
}
