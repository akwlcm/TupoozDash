// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// @ninebot-theme
// id: apex
// swiftCase: apexDial
// kotlinCase: APEX_DIAL
// tier: official
// order: 110
// name: 钛曜巨盘
// shortTag: 超大主表盘
// subtitle: 纯白巨型座拱表盘 · 极简线性功率 · 单轴无框底栏
// description: 克制原厂风巨型单表盘座舱：采用纯白与钛灰单色主视觉配高区朱红警示，超大座拱主车速盘占据大幅画面，右翼集成时间与线性功率/纵向 G 共用推进槽，底部单轴无框排布紧凑胎压、内联电量条与里程。
// author: @Fancy
// authorUrl: https://github.com/zyfzsi
// appearance: dark
// brands: all
// screens: all
// tags: mechanical, minimal
// entry: drawApexDialTheme
// reactive: true
// navigation: true
// mapBackdrop: true
// continuousDynamic: false
// customWallpaper: true

// MARK: - Apex Dial 钛曜巨盘 (Restrained Monochrome + Vermilion Redline — Spec v3.2 Frameless & Multi-Screen)
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.

private struct ApexLayout {
    let dialCx: Double
    let dialCy: Double
    let dialR: Double
    let footY: Double
    let towerRect: DashRect
    let footerRect: DashRect
    let horizonY: Double
    let topBrowY: Double
    let showTopBrow: Bool
    let mirrored: Bool
}

/// Strictly restrained OEM monochrome palette:
/// - 90% Pure White (`#F7FAFF`) + Brushed Platinum (`#9AA4B4` / `#667080`) on Pitch Black (`#000000`)
/// - Vermilion Red (`#FF3B28`) strictly reserved for high-output / redline zone (`>= 75%`) & critical alerts
/// - Calm OEM Emerald (`#2AD882`) strictly reserved for active battery fill bar & active regeneration
private func makeApexPalette() -> DashThemePalette {
    return DashThemePalette(
        isDark: true,
        bgPrimary: rgba(0.0, 0.0, 0.0),
        surfaceFill: rgba(12.0, 14.0, 18.0, 0.94),
        surfaceStroke: rgba(216.0, 226.0, 240.0, 0.28),
        trackFill: rgba(255.0, 255.0, 255.0, 0.11),
        textPrimary: rgba(248.0, 250.0, 255.0),
        textSecondary: rgba(182.0, 192.0, 206.0),
        textMuted: rgba(118.0, 128.0, 144.0),
        accentPrimary: rgba(226.0, 234.0, 246.0),
        accentSecondary: rgba(164.0, 174.0, 190.0),
        accentWarn: rgba(255.0, 158.0, 44.0),
        accentDanger: rgba(255.0, 56.0, 40.0),
        accentRegen: rgba(42.0, 216.0, 130.0)
    )
}

private func buildApexWedgePath(
    cx: Double,
    cy: Double,
    innerR: Double,
    outerR: Double,
    startDeg: Double,
    endDeg: Double,
    steps: Int
) -> DashPath {
    let step = (endDeg - startDeg) / toDouble(steps)
    let p = DashPath()
    for i in 0...steps {
        let ang = (startDeg + toDouble(i) * step) * DASH_PI / 180.0
        let px = cx + dCos(ang) * outerR
        let py = cy + dSin(ang) * outerR
        if i == 0 {
            p.moveTo(px, py)
        } else {
            p.lineTo(px, py)
        }
    }
    var bi = steps
    while bi >= 0 {
        let ang = (startDeg + toDouble(bi) * step) * DASH_PI / 180.0
        p.lineTo(cx + dCos(ang) * innerR, cy + dSin(ang) * innerR)
        bi -= 1
    }
    p.close()
    return p
}

/// Parametric layout solver covering all 8 screen topologies (4.3", 5", 6.2" ZEEHO, 7", clean full-screen,
/// top-left mirrored keepout, bottom-right keepout, and ultra-wide dual-sidebar) across Cruise <-> Nav.
private func resolveApexLayout(ctx: DashThemeContext, stage: ResponsiveStage) -> ApexLayout {
    let sp = ctx.screen
    let m = ctx.metrics
    let work = stage.workRect
    let ease = stage.navMixEase
    let padX = mWx(m, 16.0)
    let gapX = mWx(m, 12.0)

    let footerH = dClamp(work.height * 0.118, mHy(m, 34.0), mHy(m, 52.0))
    let footerTop = work.maxY - footerH
    let footX0 = stage.lowerLeftSlot.rect.minX
    let footX1 = stage.lowerRightSlot.rect.maxX
    let footerRect = DashRect(x: footX0, y: footerTop, width: dMax(120.0, footX1 - footX0), height: footerH - mHy(m, 2.0))

    let horizonY = footerTop - mHy(m, 5.0)
    let topBrowY = work.minY + mHy(m, 6.0)
    let arenaTop = work.minY + mHy(m, 8.0)
    let arenaBot = horizonY - mHy(m, 4.0)
    let arenaH = dMax(110.0, arenaBot - arenaTop)

    // Seated-arch vertical geometry: crown = cy - R, foot = cy + R * sin(36°) = cy + 0.5878 * R
    let footRatio = 0.5878
    let heightDiv = 1.0 + footRatio
    let maxRByH = (arenaH - mHy(m, 2.0)) / heightDiv
    let mirrored = (sp.floatingAnchor == KeepoutAnchor.topLeft)

    var cruiseDialX0 = work.minX + padX
    var cruiseDialX1 = work.maxX - padX
    var navDialX0 = stage.upperHeroSlot.rect.minX
    var navDialX1 = stage.upperHeroSlot.rect.maxX

    var towerX0 = work.minX + padX
    var towerX1 = work.maxX - padX
    var towerY0 = arenaTop
    var towerY1 = arenaBot

    if sp.floatingAnchor == KeepoutAnchor.topRight {
        if let fk = sp.floatingKeepout {
            cruiseDialX0 = work.minX + padX
            cruiseDialX1 = dMin(work.maxX - padX, fk.minX - mWx(m, 6.0))
            navDialX0 = stage.navSlot.rect.maxX + mWx(m, 8.0)
            navDialX1 = dMin(work.maxX - padX, fk.minX - mWx(m, 6.0))

            let cruiseTowerLeft = dMax(work.minX + work.width * 0.620, fk.minX - mWx(m, 88.0))
            let navTowerLeft = fk.minX
            towerX0 = dLerp(cruiseTowerLeft, navTowerLeft, ease)
            towerX1 = work.maxX - padX
            towerY0 = dMax(arenaTop, fk.maxY + mHy(m, 6.0))
            towerY1 = arenaBot
        }
    } else if sp.floatingAnchor == KeepoutAnchor.topLeft {
        if let fk = sp.floatingKeepout {
            cruiseDialX0 = dMax(work.minX + padX, fk.maxX + mWx(m, 6.0))
            cruiseDialX1 = work.maxX - padX
            navDialX0 = dMax(work.minX + padX, fk.maxX + mWx(m, 6.0))
            navDialX1 = stage.navSlot.rect.minX - mWx(m, 8.0)

            towerX0 = work.minX + padX
            let cruiseTowerRight = dMin(work.maxX - work.width * 0.620, fk.maxX + mWx(m, 88.0))
            let navTowerRight = fk.maxX
            towerX1 = dLerp(cruiseTowerRight, navTowerRight, ease)
            towerY0 = dMax(arenaTop, fk.maxY + mHy(m, 6.0))
            towerY1 = arenaBot
        }
    } else if sp.floatingAnchor == KeepoutAnchor.bottomRight {
        if let fk = sp.floatingKeepout {
            cruiseDialX0 = work.minX + padX
            cruiseDialX1 = dMin(work.maxX - padX, fk.minX - gapX)
            navDialX0 = stage.navSlot.rect.maxX + mWx(m, 8.0)
            navDialX1 = dMin(work.maxX - padX, fk.minX - gapX)

            towerX0 = fk.minX + mWx(m, 2.0)
            towerX1 = work.maxX - padX
            towerY0 = arenaTop + mHy(m, 6.0)
            towerY1 = dMax(arenaTop + mHy(m, 96.0), fk.minY - mHy(m, 10.0))
        }
    } else if sp.floatingAnchor == KeepoutAnchor.bottomLeft {
        if let fk = sp.floatingKeepout {
            cruiseDialX0 = dMax(work.minX + padX, fk.maxX + gapX)
            cruiseDialX1 = work.maxX - padX
            navDialX0 = dMax(work.minX + padX, fk.maxX + gapX)
            navDialX1 = stage.navSlot.rect.minX - mWx(m, 8.0)

            towerX0 = work.minX + padX
            towerX1 = fk.maxX - mWx(m, 2.0)
            towerY0 = arenaTop + mHy(m, 6.0)
            towerY1 = dMax(arenaTop + mHy(m, 96.0), fk.minY - mHy(m, 10.0))
        }
    } else {
        let cruiseTowerW = dClamp(work.width * 0.355, mWx(m, 224.0), mWx(m, 360.0))
        let navTowerW = dClamp(work.width * 0.275, mWx(m, 190.0), mWx(m, 290.0))
        let effTowerW = dLerp(cruiseTowerW, navTowerW, ease)

        towerX1 = work.maxX - padX
        towerX0 = towerX1 - effTowerW
        towerY0 = arenaTop + mHy(m, 8.0)
        towerY1 = arenaBot

        cruiseDialX0 = work.minX + padX
        cruiseDialX1 = towerX0 - gapX
        navDialX0 = stage.navSlot.rect.maxX + mWx(m, 10.0)
        navDialX1 = towerX0 - gapX
    }

    let cruiseSpanW = dMax(110.0, cruiseDialX1 - cruiseDialX0)
    let navSpanW = dMax(100.0, navDialX1 - navDialX0)

    let cruiseR = dMax(54.0, dMin(cruiseSpanW * 0.482, maxRByH))
    let navR = dMax(48.0, dMin(navSpanW * 0.474, maxRByH * 0.94))
    let dialR = dLerp(cruiseR, navR, ease)

    let cruiseCx: Double
    if sp.floatingAnchor == KeepoutAnchor.topRight {
        cruiseCx = cruiseDialX0 + cruiseSpanW * 0.465
    } else if sp.floatingAnchor == KeepoutAnchor.topLeft {
        cruiseCx = cruiseDialX0 + cruiseSpanW * 0.535
    } else {
        cruiseCx = cruiseDialX0 + cruiseSpanW * 0.50
    }
    let navCx = navDialX0 + navSpanW * 0.50
    let dialCx = dLerp(cruiseCx, navCx, ease)

    let footY = arenaBot - mHy(m, 1.0)
    let seatedCy = dMax(arenaTop + dialR + mHy(m, 2.0), footY - dialR * footRatio)
    let verticalSlack = dMax(0.0, (seatedCy - dialR) - (arenaTop + mHy(m, 4.0)))
    let dialCy = seatedCy - verticalSlack * (0.36 * ease)
    let finalFootY = dialCy + dialR * footRatio

    var safeTowerX0 = towerX0
    var safeTowerX1 = towerX1
    if !mirrored && sp.floatingAnchor != KeepoutAnchor.bottomRight {
        let dyTop = dAbs(towerY0 - dialCy)
        let dialRightAtTower: Double
        if dyTop < dialR {
            let chordRatio = dClamp(1.0 - (dyTop / dialR) * (dyTop / dialR), 0.0, 1.0)
            let halfChord = dialR * (0.55 + 0.45 * chordRatio)
            dialRightAtTower = dialCx + halfChord
        } else {
            dialRightAtTower = dialCx + dialR * 0.82
        }
        let minAllowedX0 = sp.floatingAnchor == KeepoutAnchor.topRight
            ? dMax(dialRightAtTower + mWx(m, 16.0), dLerp(dialRightAtTower + mWx(m, 16.0), towerX0, ease))
            : (dialCx + dialR + gapX)
        safeTowerX0 = dMin(safeTowerX1 - mWx(m, 110.0), dMax(safeTowerX0, minAllowedX0))
    } else if mirrored {
        let dyTop = dAbs(towerY0 - dialCy)
        let dialLeftAtTower: Double
        if dyTop < dialR {
            let chordRatio = dClamp(1.0 - (dyTop / dialR) * (dyTop / dialR), 0.0, 1.0)
            let halfChord = dialR * (0.55 + 0.45 * chordRatio)
            dialLeftAtTower = dialCx - halfChord
        } else {
            dialLeftAtTower = dialCx - dialR * 0.82
        }
        safeTowerX1 = dMax(safeTowerX0 + mWx(m, 110.0), dMin(safeTowerX1, dialLeftAtTower - mWx(m, 16.0)))
    }

    let towerRect = DashRect(
        x: safeTowerX0,
        y: towerY0,
        width: dMax(96.0, safeTowerX1 - safeTowerX0),
        height: dMax(58.0, towerY1 - towerY0)
    )

    let showBrow = ease < 0.85
    return ApexLayout(
        dialCx: dialCx,
        dialCy: dialCy,
        dialR: dialR,
        footY: finalFootY,
        towerRect: towerRect,
        footerRect: footerRect,
        horizonY: horizonY,
        topBrowY: topBrowY,
        showTopBrow: showBrow,
        mirrored: mirrored
    )
}

public func drawApexDialTheme(
    canvas: DashCanvas,
    powerFX: PowerFXState,
    reactiveFX: ReactiveThemeState,
    s: TelemetrySnapshot
) {
    let ctx = beginReactiveThemeFrame(
        themeKey: "apex",
        canvas: canvas,
        state: reactiveFX,
        powerFX: powerFX,
        s: s
    )
    let pal = makeApexPalette()
    let stage = resolveResponsiveStage(ctx: ctx, policy: UpperLayoutPolicy.expandHeroWhenNoNav)
    let lay = resolveApexLayout(ctx: ctx, stage: stage)
    let pulse = 0.5 + 0.5 * dSin(ctx.now * 2.0 * DASH_PI * 2.0)

    // 1. Pure OLED pitch-black canvas (strictly R+G+B == 0 in all keepouts, zero rectangular boundary seam) or custom static wallpaper
    let _ = drawThemeBackdrop(canvas: canvas, ctx: ctx, fallbackOuterColor: pal.bgPrimary)

    canvas.save()
    canvas.clipOutKeepouts()

    // 2. Restrained monochrome satin halo behind the dial (warms ONLY when entering high-output redline)
    let redGlow = dClamp(ctx.fx.redlineGlow, 0.0, 1.0)
    let haloBaseCol = mixColor(rgba(190.0, 204.0, 224.0), pal.accentDanger, redGlow * 0.78)
    let haloAlpha = 0.065 + 0.045 * ctx.fx.speedFrac + 0.11 * redGlow + 0.04 * redGlow * pulse
    canvas.drawRadialGradient(
        cx: lay.dialCx,
        cy: lay.dialCy - lay.dialR * 0.06,
        radius: lay.dialR * 1.14,
        colors: [
            withAlpha(haloBaseCol, haloAlpha),
            withAlpha(haloBaseCol, haloAlpha * 0.25),
            rgba(0.0, 0.0, 0.0, 0.0)
        ],
        locations: [0.0, 0.58, 1.0]
    )

    // 3. Pluggable Monochrome-Integrated Navigation Viewport
    drawNavViewportWidget(
        canvas: canvas,
        slot: stage.navSlot,
        slideOffsetX: stage.navSlideOffsetX,
        ctx: ctx,
        pal: pal,
        frameStyle: NavFrameStyle.seamlessVignette
    )

    // 4. Unified Architectural Cockpit Frame Lines (open chamfered top brow & bottom horizon rail)
    drawApexCockpitRails(canvas: canvas, lay: lay, stage: stage, ctx: ctx, pal: pal)

    // 5. Monumental Monochrome + Vermilion-Redline Seated-Arch Speed Dial
    drawApexMasterDial(canvas: canvas, lay: lay, pulse: pulse, ctx: ctx, pal: pal)

    // 6. Clean Monochrome Command Wing (Clock + Source + Linear Blade Power/G Module)
    drawApexCommandTower(canvas: canvas, lay: lay, pulse: pulse, ctx: ctx, pal: pal)

    // 7. Single-Axis OEM Bottom Telemetry Strip (Quiet TPMS + Inline Battery Bar + Trip)
    drawApexBottomStrip(canvas: canvas, lay: lay, ctx: ctx, pal: pal)

    canvas.restore()
}

private func drawApexCockpitRails(
    canvas: DashCanvas,
    lay: ApexLayout,
    stage: ResponsiveStage,
    ctx: DashThemeContext,
    pal: DashThemePalette
) {
    let m = ctx.metrics
    let sp = ctx.screen
    let x0 = lay.footerRect.minX
    let x1 = lay.footerRect.maxX
    let hy = lay.horizonY
    let chX = mWx(m, 12.0)
    let chY = mHy(m, 9.0)
    let railCol = rgba(132.0, 144.0, 162.0, 0.36)

    // Lower open chamfered cockpit rail anchoring both the giant dial and command wing
    let botRail = DashPath()
    botRail.moveTo(x0, hy - chY)
    botRail.lineTo(x0 + chX, hy)
    botRail.lineTo(x1 - chX, hy)
    botRail.lineTo(x1, hy - chY)
    canvas.strokePath(
        path: botRail,
        color: railCol,
        lineWidth: mLine(m, 1.6),
        cap: DashLineCap.round,
        join: DashLineJoin.round,
        dash: nil
    )

    // Subtle pure-white highlight right under the dial's seated arch chord
    let chordHalf = lay.dialR * 0.80
    let cx0 = dMax(x0 + chX, lay.dialCx - chordHalf)
    let cx1 = dMin(x1 - chX, lay.dialCx + chordHalf)
    if cx1 > cx0 + 16.0 {
        canvas.fillLinearGradient(
            rect: DashRect(x: cx0, y: hy - mLine(m, 0.9), width: cx1 - cx0, height: mLine(m, 1.8)),
            x1: cx0, y1: hy, x2: cx1, y2: hy,
            colors: [
                rgba(255.0, 255.0, 255.0, 0.0),
                rgba(248.0, 250.0, 255.0, 0.62),
                rgba(255.0, 255.0, 255.0, 0.0)
            ],
            locations: [0.0, 0.5, 1.0]
        )
    }

    // Subtle upper chamfered cockpit brow line in Cruise mode (frames unobstructed upper span cleanly)
    if lay.showTopBrow {
        let browAlpha = dClamp(1.0 - stage.navMixEase * 1.4, 0.0, 1.0) * 0.30
        if browAlpha > 0.02 {
            var bx0 = stage.upperFreeRect.minX + mWx(m, 14.0)
            var bx1 = stage.upperFreeRect.maxX - mWx(m, 14.0)
            if sp.floatingAnchor == KeepoutAnchor.none {
                bx0 = lay.footerRect.minX
                bx1 = lay.footerRect.maxX
            }
            let by = lay.topBrowY
            if bx1 > bx0 + mWx(m, 80.0) {
                let topRail = DashPath()
                topRail.moveTo(bx0, by + chY)
                topRail.lineTo(bx0 + chX, by)
                topRail.lineTo(bx1 - chX, by)
                topRail.lineTo(bx1, by + chY)
                canvas.strokePath(
                    path: topRail,
                    color: rgba(132.0, 144.0, 162.0, browAlpha),
                    lineWidth: mLine(m, 1.5),
                    cap: DashLineCap.round,
                    join: DashLineJoin.round,
                    dash: nil
                )
            }
        }
    }
}

private func drawApexMasterDial(
    canvas: DashCanvas,
    lay: ApexLayout,
    pulse: Double,
    ctx: DashThemeContext,
    pal: DashThemePalette
) {
    let m = ctx.metrics
    let fx = ctx.fx
    let s = ctx.s
    let cx = lay.dialCx
    let cy = lay.dialCy
    let outerR = lay.dialR
    let ds = outerR / 216.0

    let startDeg = 144.0
    let sweepDeg = 252.0
    let endDeg = startDeg + sweepDeg
    let redStartFrac = 0.75
    let redStartDeg = startDeg + sweepDeg * redStartFrac

    let trackR = outerR * 0.908
    let trackW = dMax(5.0, 13.5 * ds)
    let datumR = outerR * 0.642
    let footY = lay.footY

    canvas.save()
    canvas.clipRect(rect: DashRect(
        x: cx - outerR - mPx(m, 20.0),
        y: cy - outerR - mPx(m, 18.0),
        width: (outerR + mPx(m, 20.0)) * 2.0,
        height: (footY - (cy - outerR)) + mPx(m, 20.0)
    ))

    // 1. Deep satin graphite lens interior (pure achromatic dark depth)
    canvas.drawRadialGradient(
        cx: cx, cy: cy, radius: outerR,
        colors: [
            rgba(7.0, 8.0, 11.0, 0.98),
            rgba(13.0, 15.0, 20.0, 0.95),
            rgba(22.0, 26.0, 34.0, 0.88),
            rgba(0.0, 0.0, 0.0, 0.0)
        ],
        locations: [0.0, 0.58, 0.91, 1.0]
    )

    // 2. Vermilion Redline Sector Wedge (`75%..100%` — the ONLY warm color inside the dial!)
    let redGlow = dClamp(fx.redlineGlow, 0.0, 1.0)
    let redWedgeAlpha = 0.20 + 0.36 * redGlow + 0.12 * redGlow * pulse
    let redWedge = buildApexWedgePath(
        cx: cx, cy: cy,
        innerR: datumR,
        outerR: outerR - 2.0 * ds,
        startDeg: redStartDeg, endDeg: endDeg,
        steps: 22
    )
    canvas.save()
    canvas.clipPath(path: redWedge)
    canvas.drawRadialGradient(
        cx: cx, cy: cy, radius: outerR,
        colors: [
            rgba(180.0, 24.0, 18.0, 0.0),
            rgba(214.0, 34.0, 24.0, redWedgeAlpha * 0.52),
            rgba(255.0, 56.0, 40.0, dMin(0.90, redWedgeAlpha * 1.15))
        ],
        locations: [0.62, 0.82, 1.0]
    )
    canvas.restore()

    // 3. Recessed Scale Track + Continuous Satin-White Sweep (ignites Vermilion ONLY above 75%)
    canvas.drawArc(
        cx: cx, cy: cy, radius: trackR,
        startDeg: startDeg, endDeg: endDeg,
        color: rgba(255.0, 255.0, 255.0, 0.055),
        lineWidth: trackW, cap: DashLineCap.butt
    )

    let fill = dClamp(fx.speedFrac, 0.0, 1.0)
    let activeDeg = startDeg + fill * sweepDeg
    if fill > 0.005 {
        let whiteEndFrac = dMin(fill, redStartFrac)
        let whiteEndDeg = startDeg + whiteEndFrac * sweepDeg
        if whiteEndFrac > 0.004 {
            canvas.drawArc(
                cx: cx, cy: cy, radius: trackR,
                startDeg: startDeg, endDeg: whiteEndDeg,
                color: rgba(255.0, 255.0, 255.0, 0.14),
                lineWidth: trackW * 1.55, cap: DashLineCap.butt
            )
            canvas.drawArc(
                cx: cx, cy: cy, radius: trackR,
                startDeg: startDeg, endDeg: whiteEndDeg,
                color: rgba(244.0, 248.0, 255.0, 0.88),
                lineWidth: trackW * 0.68, cap: DashLineCap.butt
            )
        }
        if fill > redStartFrac {
            canvas.drawArc(
                cx: cx, cy: cy, radius: trackR,
                startDeg: redStartDeg - 0.4, endDeg: activeDeg,
                color: withAlpha(pal.accentDanger, 0.28),
                lineWidth: trackW * 1.65, cap: DashLineCap.butt
            )
            canvas.drawArc(
                cx: cx, cy: cy, radius: trackR,
                startDeg: redStartDeg - 0.4, endDeg: activeDeg,
                color: lightenColor(pal.accentDanger, 0.14 * pulse),
                lineWidth: trackW * 0.72, cap: DashLineCap.butt
            )
        }
    }

    // 4. Sculpted Inner Datum Ring with Stepped Radial Notches (architectural mechanical depth)
    canvas.drawArc(
        cx: cx, cy: cy, radius: datumR,
        startDeg: startDeg, endDeg: endDeg,
        color: rgba(148.0, 160.0, 178.0, 0.24),
        lineWidth: mLine(m, 1.5), cap: DashLineCap.butt
    )

    // 5. Crisp Luminous Pure-White Outer Perimeter Halo Ring
    canvas.drawArc(
        cx: cx, cy: cy, radius: outerR,
        startDeg: startDeg, endDeg: endDeg,
        color: rgba(255.0, 255.0, 255.0, 0.16),
        lineWidth: dMax(5.0, 10.5 * ds), cap: DashLineCap.round
    )
    canvas.drawArc(
        cx: cx, cy: cy, radius: outerR,
        startDeg: startDeg, endDeg: endDeg,
        color: rgba(248.0, 250.0, 255.0, 0.94),
        lineWidth: dMax(2.2, 3.6 * ds), cap: DashLineCap.round
    )

    // 6. Calibrated Monochrome + Redline Scale Ticks & Upright Numerals
    let scaleMax = dMax(25.0, s.maxScaleKmh)
    let majorStep = scaleMax == 25.0 ? 5 : (scaleMax >= 115.0 ? 20 : 10)
    let majorCount = iMax(4, roundInt(scaleMax / toDouble(majorStep)))
    let subDivs = 5
    let totalTicks = majorCount * subDivs
    let showNumerals = outerR >= 104.0

    for idx in 0...totalTicks {
        let frac = toDouble(idx) / toDouble(totalTicks)
        let deg = startDeg + frac * sweepDeg
        let rad = deg * DASH_PI / 180.0
        let cosA = dCos(rad)
        let sinA = dSin(rad)
        let isMajor = (idx % subDivs == 0)
        let inRed = frac >= redStartFrac - 0.001
        let isLit = frac <= fill + 0.005

        if isMajor {
            let tickIn = outerR * 0.854
            let tickOut = outerR * 0.960
            let tCol: DashColor
            if inRed {
                tCol = inRed && isLit ? lightenColor(pal.accentDanger, 0.20) : pal.accentDanger
            } else if isLit {
                tCol = rgba(255.0, 255.0, 255.0, 1.0)
            } else {
                tCol = rgba(198.0, 208.0, 222.0, 0.78)
            }
            canvas.drawLine(
                x1: cx + cosA * tickIn, y1: cy + sinA * tickIn,
                x2: cx + cosA * tickOut, y2: cy + sinA * tickOut,
                color: tCol, width: dMax(1.6, 2.8 * ds), cap: DashLineCap.butt
            )

            // Matching inward architectural micro-notch on the inner datum ring (keeps generous room around numerals)
            let notchCol = inRed ? withAlpha(pal.accentDanger, 0.52) : rgba(168.0, 180.0, 198.0, 0.40)
            canvas.drawLine(
                x1: cx + cosA * (datumR - 4.4 * ds), y1: cy + sinA * (datumR - 4.4 * ds),
                x2: cx + cosA * datumR, y2: cy + sinA * datumR,
                color: notchCol, width: dMax(1.4, 1.9 * ds), cap: DashLineCap.butt
            )

            if showNumerals {
                let numVal = (idx / subDivs) * majorStep
                let numR = numVal >= 100 ? (outerR * 0.720) : (outerR * 0.754)
                let numBasePt = majorCount >= 9 ? 17.5 : (numVal >= 100 ? 18.0 : 20.5)
                let numSz = dMax(9.5, numBasePt * ds)
                let numCol: DashColor
                if inRed {
                    numCol = isLit ? lightenColor(pal.accentDanger, 0.18) : pal.accentDanger
                } else if isLit {
                    numCol = rgba(255.0, 255.0, 255.0, 1.0)
                } else {
                    numCol = rgba(176.0, 186.0, 202.0, 0.80)
                }
                canvas.drawText(
                    text: "\(numVal)",
                    x: cx + cosA * numR,
                    y: cy + sinA * numR,
                    size: numSz,
                    weight: DashFontWeight.heavy,
                    color: numCol,
                    align: DashTextAlign.center,
                    monoDigits: true
                )
            }
        } else {
            let tickIn = outerR * 0.892
            let tickOut = outerR * 0.954
            let mCol = inRed
                ? withAlpha(pal.accentDanger, 0.58)
                : (isLit ? rgba(248.0, 250.0, 255.0, 0.72) : rgba(138.0, 150.0, 168.0, 0.32))
            canvas.drawLine(
                x1: cx + cosA * tickIn, y1: cy + sinA * tickIn,
                x2: cx + cosA * tickOut, y2: cy + sinA * tickOut,
                color: mCol, width: dMax(1.4, 1.5 * ds), cap: DashLineCap.butt
            )
        }
    }

    // 7. Precision Pure-White Tapered Pointer Needle (turns Vermilion ONLY inside redline >= 75%)
    let pRad = activeDeg * DASH_PI / 180.0
    let cosP = dCos(pRad)
    let sinP = dSin(pRad)
    let perpX = -sinP
    let perpY = cosP
    let inRedNeedle = fill >= redStartFrac
    let needleCol = inRedNeedle ? lightenColor(pal.accentDanger, 0.18) : rgba(255.0, 255.0, 255.0)
    let needleGlow = inRedNeedle ? pal.accentDanger : rgba(220.0, 232.0, 250.0)

    let tipX = cx + cosP * (outerR * 0.968)
    let tipY = cy + sinP * (outerR * 0.968)
    canvas.drawRadialGradient(
        cx: tipX, cy: tipY, radius: dMax(9.0, 18.0 * ds),
        colors: [withAlpha(needleGlow, 0.52), withAlpha(needleGlow, 0.14), withAlpha(needleGlow, 0.0)],
        locations: [0.0, 0.45, 1.0]
    )

    let baseR = datumR + 1.5 * ds
    let tipR = outerR * 0.968
    let baseW = dMax(1.8, 3.4 * ds)
    let tipW = dMax(0.9, 1.2 * ds)
    let needle = DashPath()
    needle.moveTo(cx + cosP * baseR + perpX * baseW, cy + sinP * baseR + perpY * baseW)
    needle.lineTo(cx + cosP * tipR + perpX * tipW, cy + sinP * tipR + perpY * tipW)
    needle.lineTo(cx + cosP * tipR - perpX * tipW, cy + sinP * tipR - perpY * tipW)
    needle.lineTo(cx + cosP * baseR - perpX * baseW, cy + sinP * baseR - perpY * baseW)
    needle.close()

    canvas.save()
    canvas.setShadow(blur: dMax(4.0, 8.0 * ds), color: withAlpha(needleGlow, 0.75))
    canvas.fillPath(path: needle, color: needleCol)
    canvas.restore()

    // 8. Calm Monochrome Center Typography (Pure White L1 Speed + Platinum Labels, ZERO rainbow!)
    canvas.drawText(
        text: "SPEED",
        x: cx,
        y: cy - outerR * 0.395,
        size: dMax(mSp(m, 11.0), 13.5 * ds),
        weight: DashFontWeight.bold,
        color: pal.textMuted,
        align: DashTextAlign.center,
        kern: mPx(m, 2.6)
    )

    let speedInt = iMax(0, roundInt(s.speedKmh))
    let speedText = "\(speedInt)"
    let baseSpeedPt = strLen(speedText) >= 3 ? 108.0 : 132.0
    let speedPt = dMin(dMax(mSp(m, 44.0), baseSpeedPt * ds), outerR * (strLen(speedText) >= 3 ? 0.54 : 0.65))
    let speedGlow = redGlow > 0.25 ? withAlpha(pal.accentDanger, 0.36 * redGlow) : rgba(255.0, 255.0, 255.0, 0.12)

    canvas.drawText(
        text: speedText,
        x: cx,
        y: cy - outerR * 0.01,
        size: speedPt,
        weight: DashFontWeight.heavy,
        color: pal.textPrimary,
        align: DashTextAlign.center,
        monoDigits: true,
        glowColor: speedGlow,
        kern: strLen(speedText) >= 3 ? -2.0 * ds : -1.0 * ds
    )

    // Precision platinum hairline rule under speed
    let ruleY = cy + outerR * 0.315
    let ruleHalfW = outerR * 0.44
    canvas.fillLinearGradient(
        rect: DashRect(x: cx - ruleHalfW, y: ruleY - mLine(m, 0.8), width: ruleHalfW * 2.0, height: mLine(m, 1.5)),
        x1: cx - ruleHalfW, y1: ruleY, x2: cx + ruleHalfW, y2: ruleY,
        colors: [
            rgba(180.0, 192.0, 210.0, 0.06),
            rgba(218.0, 228.0, 242.0, 0.45),
            rgba(180.0, 192.0, 210.0, 0.06)
        ],
        locations: [0.0, 0.5, 1.0]
    )

    canvas.drawText(
        text: "km/h",
        x: cx,
        y: cy + outerR * 0.445,
        size: dMax(mSp(m, 12.0), 15.0 * ds),
        weight: DashFontWeight.bold,
        color: pal.textSecondary,
        align: DashTextAlign.center,
        kern: mPx(m, 1.4)
    )

    canvas.restore()
}

/// Restrained OEM Command Wing:
/// - Pure White Clock + Quiet Platinum Source label (subtle 3px status dot)
/// - Pure White Integer-Watt Power (`W`) <-> Longitudinal G (`±G`) + Sleek Continuous Linear Blade Gauge
///   (zero colorful Lego grid; turns Vermilion only near redline, Emerald only during active regen!)
private func drawApexCommandTower(
    canvas: DashCanvas,
    lay: ApexLayout,
    pulse: Double,
    ctx: DashThemeContext,
    pal: DashThemePalette
) {
    let r = lay.towerRect
    let m = ctx.metrics
    let fx = ctx.fx
    let s = ctx.s
    let isCompactW = r.width < mWx(m, 232.0)
    let isTall = r.height >= mHy(m, 204.0)

    let x0 = r.minX
    let x1 = r.maxX
    let w = r.width

    // === SECTION 1: Mandatory Current Time (`HH:mm`) & Subtle Source Status ===
    let row1Y = r.minY + dMin(mHy(m, 20.0), r.height * 0.15)
    let clockPt = isCompactW ? mSp(m, 22.0) : mSp(m, 28.0)
    canvas.drawText(
        text: snapshotClockText(s),
        x: x0,
        y: row1Y,
        size: clockPt,
        weight: DashFontWeight.heavy,
        color: pal.textPrimary,
        align: DashTextAlign.left,
        monoDigits: true
    )

    let src = sourceIndicator(s: s, darkStyle: true)
    let srcLabel = isCompactW ? truncateLabel(src.label, 6) : src.label
    let dotR = mPx(m, 3.0)
    // Keep status dot calm platinum/emerald rather than loud purple/neon
    let calmDotCol = s.bleConnected ? pal.accentRegen : pal.textSecondary
    canvas.fillCircle(cx: x1 - dotR, cy: row1Y + mHy(m, 1.5), radius: dotR, color: calmDotCol)
    canvas.drawText(
        text: srcLabel,
        x: x1 - dotR * 2.0 - mWx(m, 5.5),
        y: row1Y + mHy(m, 1.5),
        size: mSp(m, isCompactW ? 11.5 : 12.5),
        weight: DashFontWeight.bold,
        color: pal.textMuted,
        align: DashTextAlign.right,
        monoDigits: true
    )

    let div1Y = row1Y + dMin(mHy(m, 18.0), r.height * 0.14)
    canvas.fillRect(
        rect: DashRect(x: x0, y: div1Y, width: w, height: mLine(m, 1.4)),
        color: rgba(148.0, 160.0, 178.0, 0.22)
    )

    // === SECTION 2: Unified Motor Power (`W`, integer watts) <-> Longitudinal G (`±G`) Linear Blade Module ===
    let loadTop = div1Y + dMin(mHy(m, 12.0), r.height * 0.08)
    let loadBlockH = isTall ? mHy(m, 96.0) : dMax(mHy(m, 52.0), r.maxY - loadTop)
    let loadLblY = loadTop + loadBlockH * 0.14
    let loadValY = loadTop + loadBlockH * 0.52
    let bladeY = loadTop + loadBlockH * 0.82
    let bladeH = dClamp(loadBlockH * 0.10, mHy(m, 6.0), mHy(m, 9.5))

    let pm = dClamp(fx.powerMix, 0.0, 1.0)
    let gm = 1.0 - pm
    let outF = dClamp(fx.loadOutFrac, 0.0, 1.0)
    let regF = dClamp(fx.loadRegenFrac, 0.0, 1.0)
    let holdF = dClamp(fx.loadHoldFrac, 0.0, 1.0)

    if pm > 0.02 {
        let watts = s.vehiclePowerWatts ?? fx.lastValidPowerWatts
        let wInt = roundInt(watts)
        let wText = "\(wInt)"
        let peakW = roundInt(dMax(s.peakPowerWatts, dMax(0.0, watts)))
        let isReg = watts < -35.0
        let isRed = !isReg && outF >= 0.80

        // Restrained color: Pure White during normal output, Emerald ONLY on regen, Vermilion ONLY at redline!
        let valCol = isReg ? pal.accentRegen : (isRed ? pal.accentDanger : pal.textPrimary)
        let modeLbl = isReg ? "动能回收" : "实时功率"

        canvas.drawText(
            text: modeLbl,
            x: x0, y: loadLblY,
            size: mSp(m, 12.0), weight: DashFontWeight.bold,
            color: withAlpha(isReg ? pal.accentRegen : pal.textMuted, pm),
            align: DashTextAlign.left
        )
        let rightHint = (!isCompactW && peakW >= 50) ? "峰值 \(peakW) W" : "\(roundInt(ctx.power.outputScale)) W"
        canvas.drawText(
            text: rightHint,
            x: x1, y: loadLblY,
            size: mSp(m, 11.5), weight: DashFontWeight.bold,
            color: withAlpha(pal.textMuted, 0.88 * pm),
            align: DashTextAlign.right, monoDigits: true
        )

        let wideDigits = strLen(wText) >= 4
        let valPt = mSp(m, isCompactW ? (wideDigits ? 28.0 : 32.0) : (wideDigits ? 36.0 : 40.0))
        let unitSz = mSp(m, isCompactW ? 13.5 : 16.5)
        let unitW = mWx(m, isCompactW ? 22.0 : 26.0)
        let valRightX = x1 - unitW

        canvas.drawText(
            text: wText,
            x: valRightX, y: loadValY,
            size: valPt, weight: DashFontWeight.heavy,
            color: withAlpha(valCol, pm),
            align: DashTextAlign.right, monoDigits: true,
            glowColor: isRed ? withAlpha(pal.accentDanger, 0.30 * pm) : nil
        )
        canvas.drawText(
            text: "W",
            x: valRightX + mWx(m, 4.5), y: loadValY + valPt * 0.13,
            size: unitSz, weight: DashFontWeight.bold,
            color: withAlpha(pal.textSecondary, pm),
            align: DashTextAlign.left
        )
    }

    if gm > 0.02 {
        let g = s.longitudinalG
        let gDisp = dAbs(g) < 0.025 ? 0.0 : g
        let gText = fmtSigned2(gDisp)
        let isBrk = gDisp < -0.04
        let valCol = isBrk ? pal.accentDanger : pal.textPrimary
        let modeLbl = isBrk ? "纵向制动" : (gDisp > 0.04 ? "纵向加速" : "纵向 G 值")

        canvas.drawText(
            text: modeLbl,
            x: x0, y: loadLblY,
            size: mSp(m, 12.0), weight: DashFontWeight.bold,
            color: withAlpha(pal.textMuted, gm),
            align: DashTextAlign.left
        )
        let gRightHint = fx.gPeak >= 0.05 ? "峰值 \(fmt2(fx.gPeak)) G" : "0.65 G"
        canvas.drawText(
            text: gRightHint,
            x: x1, y: loadLblY,
            size: mSp(m, 11.5), weight: DashFontWeight.bold,
            color: withAlpha(pal.textMuted, 0.88 * gm),
            align: DashTextAlign.right, monoDigits: true
        )

        let valPt = mSp(m, isCompactW ? 27.0 : 35.0)
        let unitSz = mSp(m, isCompactW ? 13.5 : 16.5)
        let unitW = mWx(m, isCompactW ? 18.0 : 22.0)
        let valRightX = x1 - unitW

        canvas.drawText(
            text: gText,
            x: valRightX, y: loadValY,
            size: valPt, weight: DashFontWeight.heavy,
            color: withAlpha(valCol, gm),
            align: DashTextAlign.right, monoDigits: true
        )
        canvas.drawText(
            text: "G",
            x: valRightX + mWx(m, 4.5), y: loadValY + valPt * 0.13,
            size: unitSz, weight: DashFontWeight.bold,
            color: withAlpha(pal.textSecondary, gm),
            align: DashTextAlign.left
        )
    }

    // Sleek Continuous Linear Blade Bar (quiet dark-slate track, pure white output blade, vermilion redline tip)
    let trackPath = DashPath()
    trackPath.addRoundedRect(DashRect(x: x0, y: bladeY, width: w, height: bladeH), bladeH * 0.5)
    canvas.fillPath(path: trackPath, color: rgba(255.0, 255.0, 255.0, 0.11))

    let zeroX = x0 + w * 0.20
    let outSpan = dMax(24.0, x1 - zeroX)
    let regSpan = dMax(14.0, zeroX - x0)

    if regF > 0.01 {
        let rw = regSpan * regF
        let regCol = fx.powerMix >= 0.5 ? pal.accentRegen : pal.accentDanger
        let regPath = DashPath()
        regPath.addRoundedRect(DashRect(x: zeroX - rw, y: bladeY, width: rw, height: bladeH), bladeH * 0.5)
        canvas.fillPath(path: regPath, color: regCol)
    }

    if outF > 0.008 {
        let ow = outSpan * outF
        let fillCol = outF >= 0.80 ? pal.accentDanger : pal.textPrimary
        let outPath = DashPath()
        outPath.addRoundedRect(DashRect(x: zeroX, y: bladeY, width: ow, height: bladeH), bladeH * 0.5)
        canvas.fillPath(path: outPath, color: fillCol)
    }

    if holdF > outF + 0.02 && holdF > 0.05 {
        let hx = zeroX + outSpan * holdF
        canvas.drawLine(
            x1: hx, y1: bladeY - mHy(m, 1.5),
            x2: hx, y2: bladeY + bladeH + mHy(m, 1.5),
            color: rgba(255.0, 255.0, 255.0, 0.72),
            width: mLine(m, 1.8), cap: DashLineCap.butt
        )
    }

    // Fine white zero-origin notch
    canvas.drawLine(
        x1: zeroX, y1: bladeY - mHy(m, 2.5),
        x2: zeroX, y2: bladeY + bladeH + mHy(m, 2.5),
        color: pal.textPrimary,
        width: mLine(m, 2.0), cap: DashLineCap.round
    )

    // === SECTION 3: Extended Monochrome Telemetry on Tall Widescreen / Non-TopRight Topologies ===
    if isTall {
        let extTop = loadTop + loadBlockH + mHy(m, 8.0)
        let extH = r.maxY - extTop
        if extH >= mHy(m, 58.0) {
            canvas.fillRect(
                rect: DashRect(x: x0, y: extTop, width: w, height: mLine(m, 1.4)),
                color: rgba(148.0, 160.0, 178.0, 0.18)
            )

            let statLblY = extTop + mHy(m, 16.0)
            let statValY = extTop + mHy(m, 40.0)
            canvas.drawText(text: "本次极速", x: x0, y: statLblY, size: mSp(m, 12.0), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.left)
            canvas.drawText(text: "\(fmt1(dMax(0.0, s.maxSpeedKmh)))", x: x0, y: statValY, size: mSp(m, 24.0), weight: DashFontWeight.heavy, color: pal.textPrimary, align: DashTextAlign.left, monoDigits: true)

            canvas.drawText(text: "本次均速", x: x1, y: statLblY, size: mSp(m, 12.0), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.right)
            canvas.drawText(text: "\(fmt1(dMax(0.0, s.avgSpeedKmh)))", x: x1, y: statValY, size: mSp(m, 24.0), weight: DashFontWeight.heavy, color: pal.textSecondary, align: DashTextAlign.right, monoDigits: true)

            if extH >= mHy(m, 134.0) {
                let compY = extTop + mHy(m, 74.0)
                let headingNorm = dRem(dRem(s.headingDegrees, 360.0) + 360.0, 360.0)
                canvas.drawText(text: "电子航向", x: x0, y: compY, size: mSp(m, 12.0), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.left)
                canvas.drawText(text: "\(s.compassLabel) \(fmtDeg3(headingNorm))°", x: x1, y: compY, size: mSp(m, 16.5), weight: DashFontWeight.heavy, color: pal.textPrimary, align: DashTextAlign.right, monoDigits: true)

                let rulerY = compY + mHy(m, 18.0)
                let ticks = 11
                let fracShift = dRem(dMax(0.0, headingNorm), 15.0) / 15.0
                for ti in 0..<ticks {
                    let u = (toDouble(ti) + 0.5 - fracShift * 0.5) / toDouble(ticks)
                    if u >= 0.02 && u <= 0.98 {
                        let tx = x0 + w * u
                        let isCtr = (ti == ticks / 2)
                        let th = isCtr ? mHy(m, 8.5) : mHy(m, 4.5)
                        let col = isCtr ? pal.textPrimary : rgba(148.0, 160.0, 178.0, 0.28)
                        canvas.drawLine(x1: tx, y1: rulerY - th * 0.5, x2: tx, y2: rulerY + th * 0.5, color: col, width: mLine(m, isCtr ? 2.0 : 1.4), cap: DashLineCap.round)
                    }
                }

                let chartTop = rulerY + mHy(m, 14.0)
                let chartBot = r.maxY - mHy(m, 6.0)
                let chartH = chartBot - chartTop
                let hist = s.speedHistory
                if chartH >= mHy(m, 26.0) && hist.count >= 2 {
                    let maxS = dMax(25.0, s.maxScaleKmh)
                    let spark = DashPath()
                    let fillP = DashPath()
                    var lastX = x0
                    var lastY = chartBot
                    for hi in 0..<hist.count {
                        let u = toDouble(hi) / toDouble(hist.count - 1)
                        let px = x0 + w * u
                        let py = chartBot - chartH * dClamp(hist[hi] / maxS, 0.0, 1.0)
                        if hi == 0 {
                            spark.moveTo(px, py)
                            fillP.moveTo(px, chartBot)
                            fillP.lineTo(px, py)
                        } else {
                            spark.lineTo(px, py)
                            fillP.lineTo(px, py)
                        }
                        lastX = px
                        lastY = py
                    }
                    fillP.lineTo(lastX, chartBot)
                    fillP.close()

                    canvas.save()
                    canvas.clipPath(path: fillP, evenOdd: false)
                    canvas.fillLinearGradient(
                        rect: DashRect(x: x0, y: chartTop, width: w, height: chartH + 2.0),
                        x1: x0, y1: chartTop, x2: x0, y2: chartBot,
                        colors: [rgba(226.0, 234.0, 246.0, 0.20), rgba(226.0, 234.0, 246.0, 0.0)],
                        locations: [0.0, 1.0]
                    )
                    canvas.restore()
                    canvas.strokePath(path: spark, color: rgba(226.0, 234.0, 246.0, 0.78), lineWidth: mLine(m, 1.8), cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
                    canvas.fillCircle(cx: lastX, cy: lastY, radius: mPx(m, 2.6), color: pal.textPrimary)
                }
            }
        }
    }
}

/// Calm Single-Axis OEM Bottom Telemetry Strip:
/// - Left: Quiet platinum-white compact TPMS (`<= 16pt`, 2-row on 4.3", 0px hidden when absent -> Max/Avg fallback).
/// - Center: Inline single-axis `84%  [━━━━━━━━░░]  61.2 km` (or `~45%  [━━━━░░░░]  73.9V`) with calm emerald bar
///   and pure white text (auto-adapts to 2-row on compact 4.3" or when 3 values coexist in narrow space).
/// - Right: Inline `里程 12.6 km` in pure white & muted platinum.
private func drawApexBottomStrip(
    canvas: DashCanvas,
    lay: ApexLayout,
    ctx: DashThemeContext,
    pal: DashThemePalette
) {
    let f = lay.footerRect
    let m = ctx.metrics
    let fx = ctx.fx
    let s = ctx.s
    let bat = ctx.battery

    let gap = mWx(m, 16.0)
    let leftW = m.isCompactScreen ? dMin(f.width * 0.25, mWx(m, 198.0)) : (f.width * 0.34)
    let centerW = m.isCompactScreen ? (f.width * 0.50) : (f.width * 0.44)
    let centerX = f.minX + leftW + gap
    let rightX = centerX + centerW + gap
    let rightW = dMax(54.0, f.maxX - rightX)

    let midY = f.midY
    let row1Y = f.minY + f.height * 0.34
    let row2Y = f.minY + f.height * 0.76

    // === 1. LEFT ZONE: Priority Compact Frameless TPMS (`<= 16pt`) <-> Max/Avg Speed Fallback ===
    let tm = dClamp(fx.tireMix, 0.0, 1.0)
    let fbAlpha = 1.0 - tm

    if tm > 0.02 {
        let tpH = m.isCompactScreen ? dMax(mHy(m, 36.0), f.height) : dMax(20.0, f.height - mHy(m, 4.0))
        let tpY = m.isCompactScreen ? f.minY : (f.minY + mHy(m, 2.0))
        let tpRect = DashRect(x: f.minX, y: tpY, width: leftW, height: tpH)
        drawTirePressureWidget(canvas: canvas, rect: tpRect, ctx: ctx, pal: pal, showFrame: false)
    }
    if fbAlpha > 0.02 {
        if m.isCompactScreen {
            canvas.drawText(text: "极速 \(fmt0(dMax(0.0, s.maxSpeedKmh)))", x: f.minX, y: row1Y, size: mSp(m, 13.5), weight: DashFontWeight.heavy, color: withAlpha(pal.textPrimary, fbAlpha), align: DashTextAlign.left, monoDigits: true)
            canvas.drawText(text: "均速 \(fmt0(dMax(0.0, s.avgSpeedKmh)))", x: f.minX, y: row2Y, size: mSp(m, 13.5), weight: DashFontWeight.heavy, color: withAlpha(pal.textSecondary, fbAlpha), align: DashTextAlign.left, monoDigits: true)
        } else {
            let halfL = leftW * 0.5
            canvas.drawText(text: "极速", x: f.minX, y: midY + mHy(m, 1.0), size: mSp(m, 12.0), weight: DashFontWeight.bold, color: withAlpha(pal.textMuted, fbAlpha), align: DashTextAlign.left)
            canvas.drawText(text: "\(fmt1(dMax(0.0, s.maxSpeedKmh)))", x: f.minX + mWx(m, 30.0), y: midY, size: mSp(m, 18.0), weight: DashFontWeight.heavy, color: withAlpha(pal.textPrimary, fbAlpha), align: DashTextAlign.left, monoDigits: true)

            let col2X = f.minX + halfL + mWx(m, 6.0)
            canvas.drawText(text: "均速", x: col2X, y: midY + mHy(m, 1.0), size: mSp(m, 12.0), weight: DashFontWeight.bold, color: withAlpha(pal.textMuted, fbAlpha), align: DashTextAlign.left)
            canvas.drawText(text: "\(fmt1(dMax(0.0, s.avgSpeedKmh)))", x: col2X + mWx(m, 30.0), y: midY, size: mSp(m, 18.0), weight: DashFontWeight.heavy, color: withAlpha(pal.textSecondary, fbAlpha), align: DashTextAlign.left, monoDigits: true)
        }
    }

    // === 2. CENTER ZONE: Calm OEM Inline Battery Bar (Pure White Text + Single Emerald Capsule Bar) ===
    if bat.hasData {
        var lowBat = false
        var warnBat = false
        if let p = bat.percent {
            lowBat = p <= 15
            warnBat = p <= 28
        }
        let barCol = lowBat ? pal.accentDanger : (warnBat ? pal.accentWarn : pal.accentRegen)
        let pctCol = lowBat ? pal.accentDanger : pal.textPrimary

        let leftPctText = bat.percent != nil ? bat.percentText : (bat.voltageText ?? "--")
        let hasBothVoltAndRange = (bat.voltageText != nil) && (s.vehicleRangeKm != nil)

        let rightDetail: String
        if let vt = bat.voltageText {
            if let rng = s.vehicleRangeKm {
                rightDetail = "\(vt) · \(fmt0(dMax(0.0, rng)))km"
            } else {
                rightDetail = vt
            }
        } else {
            if let rng = s.vehicleRangeKm {
                rightDetail = "\(fmt0(dMax(0.0, rng))) km"
            } else {
                rightDetail = bat.tag
            }
        }

        let leftResW = mWx(m, strLen(leftPctText) >= 4 ? 62.0 : 48.0)
        let rightResW = mWx(m, hasBothVoltAndRange ? 114.0 : (strLen(rightDetail) >= 6 ? 64.0 : 56.0))
        let inlineBarW = centerW - leftResW - rightResW - mWx(m, 16.0)

        if !m.isCompactScreen && inlineBarW >= mWx(m, 56.0) {
            // Single-axis OEM layout: `84%  [━━━━━━━━░░]  61 km`
            canvas.drawText(
                text: leftPctText,
                x: centerX, y: midY,
                size: mSp(m, 20.0), weight: DashFontWeight.heavy,
                color: pctCol, align: DashTextAlign.left, monoDigits: true
            )
            canvas.drawText(
                text: rightDetail,
                x: centerX + centerW, y: midY + mHy(m, 0.5),
                size: mSp(m, hasBothVoltAndRange ? 15.5 : 18.5), weight: DashFontWeight.heavy,
                color: pal.textPrimary, align: DashTextAlign.right, monoDigits: true
            )

            let barH = dClamp(f.height * 0.22, mHy(m, 7.5), mHy(m, 10.5))
            let barX = centerX + leftResW + mWx(m, 8.0)
            let barY = midY - barH * 0.5 + mHy(m, 0.5)
            let bgP = DashPath()
            bgP.addRoundedRect(DashRect(x: barX, y: barY, width: inlineBarW, height: barH), barH * 0.5)
            canvas.fillPath(path: bgP, color: rgba(255.0, 255.0, 255.0, 0.14))

            let fillW = inlineBarW * dClamp(fx.batFrac, 0.0, 1.0)
            if fillW > 2.5 {
                let fgP = DashPath()
                fgP.addRoundedRect(DashRect(x: barX, y: barY, width: fillW, height: barH), barH * 0.5)
                canvas.fillPath(path: fgP, color: barCol)
            }
        } else {
            // Compact fallback on 4.3" or narrow corridors: clean 2-tier without block clutter
            canvas.drawText(
                text: "\(bat.tag) \(leftPctText)",
                x: centerX, y: row1Y,
                size: mSp(m, 16.0), weight: DashFontWeight.heavy,
                color: pctCol, align: DashTextAlign.left, monoDigits: true
            )
            canvas.drawText(
                text: rightDetail,
                x: centerX + centerW, y: row1Y,
                size: mSp(m, 14.5), weight: DashFontWeight.heavy,
                color: pal.textSecondary, align: DashTextAlign.right, monoDigits: true
            )
            let barH = dClamp(f.height * 0.20, mHy(m, 5.5), mHy(m, 8.0))
            let barY = f.minY + f.height * 0.66
            let bgP = DashPath()
            bgP.addRoundedRect(DashRect(x: centerX, y: barY, width: centerW, height: barH), barH * 0.5)
            canvas.fillPath(path: bgP, color: rgba(255.0, 255.0, 255.0, 0.14))
            let fillW = centerW * dClamp(fx.batFrac, 0.0, 1.0)
            if fillW > 2.5 {
                let fgP = DashPath()
                fgP.addRoundedRect(DashRect(x: centerX, y: barY, width: fillW, height: barH), barH * 0.5)
                canvas.fillPath(path: fgP, color: barCol)
            }
        }
    } else {
        // Pure GPS-only fallback (strictly 0% phone battery leak!)
        let headingNorm = dRem(dRem(s.headingDegrees, 360.0) + 360.0, 360.0)
        let gpsStr = s.hasGPSFix ? "GPS ±\(fmt0(dMax(1.0, s.gpsAccuracyMeters)))m" : "定位中"
        if !m.isCompactScreen {
            canvas.drawText(
                text: "航向 \(s.compassLabel) \(fmtDeg3(headingNorm))°",
                x: centerX, y: midY,
                size: mSp(m, 17.5), weight: DashFontWeight.heavy,
                color: pal.textPrimary, align: DashTextAlign.left, monoDigits: true
            )
            canvas.drawText(
                text: gpsStr,
                x: centerX + centerW, y: midY + mHy(m, 0.5),
                size: mSp(m, 14.5), weight: DashFontWeight.bold,
                color: pal.textSecondary, align: DashTextAlign.right, monoDigits: true
            )
        } else {
            canvas.drawText(text: "\(s.compassLabel) \(fmtDeg3(headingNorm))°", x: centerX, y: row1Y, size: mSp(m, 14.5), weight: DashFontWeight.heavy, color: pal.textPrimary, align: DashTextAlign.left, monoDigits: true)
            canvas.drawText(text: gpsStr, x: centerX + centerW, y: row1Y, size: mSp(m, 13.0), weight: DashFontWeight.bold, color: pal.textSecondary, align: DashTextAlign.right, monoDigits: true)
        }
    }

    // === 3. RIGHT ZONE: Clean Single-Axis Trip Distance (`s.displayedTripDistanceKm`) ===
    let tripKm = dMax(0.0, s.displayedTripDistanceKm)
    let tripTag = s.usesVehicleTripDistance ? "原车" : "里程"
    let rightMax = rightX + rightW

    if !m.isCompactScreen && rightW >= mWx(m, 136.0) {
        let numText = "\(fmt1(tripKm)) km"
        canvas.drawText(
            text: numText,
            x: rightMax, y: midY,
            size: mSp(m, 19.0), weight: DashFontWeight.heavy,
            color: pal.textPrimary, align: DashTextAlign.right, monoDigits: true
        )
        let estNumW = mWx(m, toDouble(strLen(numText)) * 10.6 + 10.0)
        if rightMax - estNumW > rightX + mWx(m, 26.0) {
            canvas.drawText(
                text: tripTag,
                x: rightMax - estNumW, y: midY + mHy(m, 1.5),
                size: mSp(m, 12.0), weight: DashFontWeight.bold,
                color: pal.textMuted, align: DashTextAlign.right
            )
        }
    } else {
        canvas.drawText(
            text: "\(fmt1(tripKm)) km",
            x: rightMax, y: row1Y,
            size: mSp(m, 16.0), weight: DashFontWeight.heavy,
            color: pal.textPrimary, align: DashTextAlign.right, monoDigits: true
        )
        canvas.drawText(
            text: tripTag,
            x: rightMax, y: row2Y,
            size: mSp(m, 11.0), weight: DashFontWeight.bold,
            color: pal.textMuted, align: DashTextAlign.right
        )
    }
}
