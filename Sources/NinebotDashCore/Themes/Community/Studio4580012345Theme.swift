// Copyright (c) 2026 @chang797
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).
// Independent theme for NinebotDash. Original project copyright (c) 2026 Fancy (zyfzsi).
// https://github.com/zyfzsi/NinebotDash

// @ninebot-theme
// id: studio4580012345
// swiftCase: studio4580012345
// kotlinCase: STUDIO_4580012345
// tier: community
// order: 1100
// name: Ferrari Giallo
// shortTag: Ferrari Giallo
// subtitle: Adaptive instrument cluster
// description: Live drive power sweeps a gold dial in 100 W marks with damped virtual gears every 1000 W, switching to longitudinal G in phone-only mode.
// author: @chang797
// authorUrl: https://github.com/chang797
// appearance: dark
// brands: all
// screens: all
// tags: racing, mechanical
// entry: drawStudio4580012345Theme
// reactive: true
// navigation: true
// mapBackdrop: true
// continuousDynamic: false
// usesGear: true

import Foundation

public func drawStudio4580012345Theme(canvas: DashCanvas, powerFX: PowerFXState, reactiveFX: ReactiveThemeState, s: TelemetrySnapshot) {
    let ctx = beginReactiveThemeFrame(themeKey: "studio4580012345", canvas: canvas, state: reactiveFX, powerFX: powerFX, s: s)
    let pal = DashThemePalette(isDark: true, bgPrimary: rgba(24.0, 23.0, 27.0), surfaceFill: rgba(24.0, 23.0, 27.0), surfaceStroke: rgba(48.0, 64.0, 57.0), trackFill: rgba(48.0, 64.0, 57.0), textPrimary: rgba(248.0, 241.0, 222.0), textSecondary: rgba(166.0, 180.0, 169.0), textMuted: rgba(166.0, 180.0, 169.0), accentPrimary: rgba(243.0, 193.0, 5.0), accentSecondary: rgba(243.0, 193.0, 5.0), accentWarn: rgba(255.0, 192.0, 115.0), accentDanger: rgba(255.0, 119.0, 94.0), accentRegen: rgba(153.0, 206.0, 171.0))
    let stage = resolveResponsiveStage(ctx: ctx, policy: UpperLayoutPolicy.expandHeroWhenNoNav)
    var leftTopLabel = "MAX"
    var leftTopValue = "\(iMax(0, roundInt(s.maxSpeedKmh))) km/h"
    if let percent = ctx.battery.percent {
        leftTopLabel = "BATTERY"
        leftTopValue = "\(percent)%"
    }
    var dialUnitText = "×100 W"
    let gialloFraction = dClamp(ctx.fx.powerDialNeedleFrac, 0.0, 1.0)
    var gearValue = "1"
    let needleColor = rgba(242.0, 12.0, 4.0)
    var gearTextColor = rgba(249.0, 248.0, 238.0)
    if s.vehiclePowerWatts != nil {
        if ctx.fx.powerDialRegenActive {
            gearValue = "REG"
            gearTextColor = rgba(182.0, 248.0, 212.0)
        } else {
            gearValue = "\(iMax(1, ctx.fx.virtualPowerGear))"
        }
    } else {
        dialUnitText = "×0.1 G"
        let gSmooth = ctx.fx.powerDialGSmooth
        let cleanG = dAbs(gSmooth) < 0.005 ? 0.0 : gSmooth
        gearValue = fmtSigned2(cleanG) + "G"
        if cleanG < -0.03 {
            gearTextColor = rgba(182.0, 248.0, 212.0)
        }
    }
    let speedValue = dashboardSpeedText(s)
    let tripValue = fmt1(dMax(0.0, s.displayedTripDistanceKm)) + " km"
    let clockValue = snapshotClockText(s)
    let screen = DashRect(x: 0.0, y: 0.0, width: ctx.screen.width, height: ctx.screen.height)
    canvas.fillRect(rect: screen, color: rgba(0.0, 0.0, 0.0))
    canvas.save()
    canvas.clipOutKeepouts()
    canvas.fillRect(rect: screen, color: pal.bgPrimary)
    canvas.save()
    let work = stage.workRect
    let unit = dMin(work.width / 480.0, work.height / 244.0)
    let gap = 4.0 * unit
    var mainLeft = work.minX
    var mainRight = work.minX + work.width * 348.0 / 480.0
    var leftCard = false
    var topCard = false
    var hasBottomCard = false
    var sideTop = work.minY + 3.0 * unit
    var sideBottom = work.maxY - 3.0 * unit
    if let card = ctx.screen.floatingKeepout {
        leftCard = card.midX < work.midX
        topCard = card.midY < work.midY
        hasBottomCard = !topCard
        mainLeft = leftCard ? card.maxX : work.minX
        mainRight = leftCard ? work.maxX : card.minX
        if topCard {
            sideTop = card.maxY + 3.0 * unit
        } else {
            sideBottom = card.minY - 3.0 * unit
        }
    }
    let main = DashRect(x: mainLeft, y: work.minY, width: mainRight - mainLeft, height: work.height)
    let idle = drawStudio4580012345ThemeFit(DashRect(x: 0.0, y: 28.0, width: 348.0, height: 244.0), main, unit, 0.5, 0.5)
    let nav = stage.navSlot.rect
    let heroSource = DashRect(x: 72.0, y: 29.0, width: 234.0, height: 239.0)
    let railSource = DashRect(x: 8.0, y: 91.0, width: 72.0, height: 130.0)
    let sideSource = DashRect(x: 310.0, y: 164.0, width: 162.0, height: 105.0)
    let heroLeft = stage.navDockedLeft ? dMax(mainLeft, nav.maxX + gap) : mainLeft + gap
    let heroRight = stage.navDockedLeft ? mainRight - gap : dMin(mainRight, nav.minX - gap)
    let heroArea = DashRect(x: heroLeft, y: work.minY, width: heroRight - heroLeft, height: work.height)
    let heroNav = drawStudio4580012345ThemeFit(heroSource, heroArea, unit, 0.5, 0.5)
    let heroFrame = lerpRect(drawStudio4580012345ThemeIdle(idle, heroSource), heroNav, stage.navMixEase)
    let railTop = nav.maxY + gap
    let railArea = DashRect(x: nav.minX + gap, y: railTop, width: nav.width - 2.0 * gap, height: work.maxY - gap - railTop)
    let railAlign = stage.navDockedLeft ? 0.0 : 1.0
    let railNav = drawStudio4580012345ThemeFit(railSource, railArea, unit, railAlign, 0.5)
    let railFrame = lerpRect(drawStudio4580012345ThemeIdle(idle, railSource), railNav, stage.navMixEase)
    let idleSideX = leftCard ? work.minX + 8.0 * unit : idle.x + sideSource.x * idle.width / 348.0
    let navSideX = leftCard ? idleSideX : mainRight + gap
    let sideX = dLerp(idleSideX, navSideX, stage.navMixEase)
    let sideRight = leftCard ? mainLeft - gap : work.maxX - 8.0 * unit
    let sideArea = DashRect(x: sideX, y: sideTop, width: sideRight - sideX, height: sideBottom - sideTop)
    let sideAlignX = leftCard ? 0.0 : 1.0
    let sideAlignY = hasBottomCard ? 0.5 : 1.0
    let sideFrame = drawStudio4580012345ThemeFit(sideSource, sideArea, unit, sideAlignX, sideAlignY)

    // Accent block
    canvas.save()
    canvas.translate(dx: work.x, dy: work.y)
    canvas.scale(sx: work.width / 480.0, sy: work.height / 244.0)
    canvas.translate(dx: 0.0, dy: -28.0)
    canvas.clipRect(rect: DashRect(x: 0.0, y: 28.0, width: 480.0, height: 244.0))
    let outline0 = DashPath()
    outline0.addRoundedRect(DashRect(x: 0.0, y: 28.0, width: 480.0, height: 244.0), 0.0)
    canvas.save()
    canvas.clipPath(path: outline0, evenOdd: false)
    canvas.fillLinearGradient(rect: DashRect(x: 0.0, y: 28.0, width: 480.0, height: 244.0), x1: 0.0, y1: 28.0, x2: 0.0, y2: 272.0, colors: [rgba(17.0, 16.0, 19.0), rgba(24.0, 23.0, 27.0)], locations: [0.0, 1.0])
    canvas.restore()
    let outline1 = DashPath()
    outline1.addRoundedRect(DashRect(x: 0.0, y: 82.412, width: 480.0, height: 14.884), 0.0)
    canvas.save()
    canvas.clipPath(path: outline1, evenOdd: false)
    canvas.fillLinearGradient(rect: DashRect(x: 0.0, y: 82.412, width: 480.0, height: 14.884), x1: 0.0, y1: 82.412, x2: 0.0, y2: 97.296, colors: [rgba(119.0, 115.0, 107.0), rgba(51.0, 50.0, 50.0), rgba(104.0, 101.0, 95.0)], locations: [0.0, 0.68, 1.0])
    canvas.restore()
    let outline2 = DashPath()
    outline2.addRoundedRect(DashRect(x: 0.0, y: 99.004, width: 480.0, height: 140.056), 0.0)
    canvas.save()
    canvas.clipPath(path: outline2, evenOdd: false)
    canvas.fillLinearGradient(rect: DashRect(x: 0.0, y: 99.004, width: 480.0, height: 140.056), x1: 0.0, y1: 99.004, x2: 480.0, y2: 239.06, colors: [rgba(45.0, 43.0, 45.0), rgba(75.0, 73.0, 71.0), rgba(100.0, 96.0, 91.0)], locations: [0.0, 0.64, 1.0])
    canvas.restore()
    canvas.save()
    canvas.clipRect(rect: DashRect(x: 0.0, y: 239.06, width: 480.0, height: 32.94))
    canvas.fillRect(rect: DashRect(x: 0.0, y: 239.06, width: 480.0, height: 32.94), color: rgba(45.0, 43.0, 45.0))
    let weave3 = DashPath()
    for thread in 0...99 {
        let xx = -32.94 + toDouble(thread) * 5.217
        weave3.moveTo(xx, 272.0)
        weave3.lineTo(xx + 32.94, 239.06)
    }
    canvas.strokePath(path: weave3, color: rgba(67.0, 65.0, 63.0), lineWidth: 2.661, cap: DashLineCap.butt, join: DashLineJoin.miter, dash: [3.6, 1.878])
    canvas.restore()
    canvas.drawLine(x1: 0.0, y1: 239.06, x2: 480.0, y2: 239.06, color: rgba(186.0, 184.0, 176.0, 0.529), width: 0.976, cap: DashLineCap.butt)
    canvas.restore()

    // Power gauge
    canvas.save()
    let widgetScale5 = heroFrame.width / heroSource.width
    canvas.translate(dx: heroFrame.x, dy: heroFrame.y)
    canvas.scale(sx: widgetScale5, sy: widgetScale5)
    canvas.translate(dx: -heroSource.x, dy: -heroSource.y)
    canvas.clipRect(rect: DashRect(x: 72.0, y: 29.0, width: 234.0, height: 239.0))
    let outline5 = DashPath()
    outline5.addRoundedRect(DashRect(x: 75.51, y: 35.01, width: 226.98, height: 226.98), 113.49)
    canvas.save()
    canvas.clipPath(path: outline5, evenOdd: false)
    canvas.fillLinearGradient(rect: DashRect(x: 75.51, y: 35.01, width: 226.98, height: 226.98), x1: 75.51, y1: 35.01, x2: 75.51, y2: 261.99, colors: [rgba(171.0, 168.0, 158.0), rgba(57.0, 54.0, 58.0), rgba(20.0, 20.0, 22.0), rgba(63.0, 61.0, 58.0), rgba(223.0, 220.0, 206.0)], locations: [0.0, 0.1, 0.47, 0.83, 1.0])
    canvas.restore()
    canvas.drawRadialGradient(cx: 189.0, cy: 148.5, radius: 111.674, colors: [rgba(51.0, 50.0, 54.0), rgba(28.0, 27.0, 32.0), rgba(23.0, 22.0, 27.0), rgba(111.0, 106.0, 101.0)], locations: [0.0, 0.83, 0.96, 1.0])
    for index in 0...93 {
        let angle = (45.0 + toDouble(index) * 2.968) * DASH_PI / 180.0
        let dx = dCos(angle)
        let dy = dSin(angle)
        canvas.drawLine(x1: 189.0 + dx * 107.135, y1: 148.5 + dy * 107.135, x2: 189.0 + dx * 109.518, y2: 148.5 + dy * 109.518, color: rgba(204.0, 197.0, 175.0), width: 1.021, cap: DashLineCap.butt)
    }
    for index in 0...12 {
        let angle = (45.0 + toDouble(index) * 23.0) * DASH_PI / 180.0
        let dx = dCos(angle)
        let dy = dSin(angle)
        canvas.drawLine(x1: 189.0 + dx * 106.454, y1: 148.5 + dy * 106.454, x2: 189.0 + dx * 112.809, y2: 148.5 + dy * 112.809, color: rgba(255.0, 252.0, 221.0), width: 1.589, cap: DashLineCap.butt)
    }
    let outline9 = DashPath()
    outline9.addRoundedRect(DashRect(x: 82.546, y: 42.046, width: 212.907, height: 212.907), 106.454)
    canvas.save()
    canvas.clipPath(path: outline9, evenOdd: false)
    canvas.fillLinearGradient(rect: DashRect(x: 82.546, y: 42.046, width: 212.907, height: 212.907), x1: 82.546, y1: 42.046, x2: 82.546, y2: 254.954, colors: [rgba(249.0, 212.0, 45.0), rgba(243.0, 193.0, 5.0), rgba(205.0, 141.0, 3.0), rgba(192.0, 139.0, 4.0), rgba(205.0, 141.0, 3.0), rgba(243.0, 193.0, 5.0), rgba(249.0, 212.0, 45.0)], locations: [0.0, 0.18, 0.34, 0.55, 0.73, 0.86, 1.0])
    canvas.restore()
    canvas.drawRadialGradient(cx: 189.0, cy: 148.5, radius: 106.227, colors: [rgba(66.0, 43.0, 12.0, 0.0), rgba(113.0, 64.0, 5.0, 0.271), rgba(249.0, 206.0, 39.0, 0.0), rgba(255.0, 223.0, 58.0, 0.188)], locations: [0.0, 0.5, 0.85, 1.0])
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 105.432, startDeg: 0.0, endDeg: 359.9, color: rgba(249.0, 212.0, 45.0), lineWidth: 0.908, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 96.013, startDeg: 90.0, endDeg: 316.0, color: rgba(205.0, 141.0, 3.0), lineWidth: 1.021, cap: DashLineCap.butt)
    for index in 0...50 {
        let angle = (90.0 + toDouble(index) * 4.5) * DASH_PI / 180.0
        let dx = dCos(angle)
        let dy = dSin(angle)
        canvas.drawLine(x1: 189.0 + dx * 98.055, y1: 148.5 + dy * 98.055, x2: 189.0 + dx * 103.162, y2: 148.5 + dy * 103.162, color: rgba(205.0, 141.0, 3.0), width: 1.021, cap: DashLineCap.butt)
    }
    for index in 0...10 {
        let angle = (90.0 + toDouble(index) * 22.5) * DASH_PI / 180.0
        let dx = dCos(angle)
        let dy = dSin(angle)
        canvas.drawLine(x1: 189.0 + dx * 95.786, y1: 148.5 + dy * 95.786, x2: 189.0 + dx * 104.978, y2: 148.5 + dy * 104.978, color: rgba(165.0, 115.0, 24.0), width: 1.362, cap: DashLineCap.butt)
    }
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 112.5, endDeg: 225.0, color: rgba(97.0, 87.0, 74.0), lineWidth: 5.334, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 112.84, endDeg: 117.785, color: rgba(255.0, 249.0, 237.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 118.465, endDeg: 123.41, color: rgba(255.0, 249.0, 237.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 124.09, endDeg: 129.035, color: rgba(255.0, 249.0, 237.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 129.715, endDeg: 134.66, color: rgba(255.0, 249.0, 237.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 135.34, endDeg: 140.285, color: rgba(255.0, 249.0, 237.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 140.965, endDeg: 145.91, color: rgba(255.0, 249.0, 237.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 146.59, endDeg: 151.535, color: rgba(255.0, 249.0, 237.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 152.215, endDeg: 157.16, color: rgba(255.0, 249.0, 237.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 157.84, endDeg: 162.785, color: rgba(255.0, 249.0, 237.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 163.465, endDeg: 168.41, color: rgba(255.0, 249.0, 237.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 169.09, endDeg: 174.035, color: rgba(255.0, 249.0, 237.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 174.715, endDeg: 179.66, color: rgba(255.0, 249.0, 237.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 180.34, endDeg: 185.285, color: rgba(255.0, 249.0, 237.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 185.965, endDeg: 190.91, color: rgba(255.0, 249.0, 237.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 191.59, endDeg: 196.535, color: rgba(255.0, 249.0, 237.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 197.215, endDeg: 202.16, color: rgba(255.0, 249.0, 237.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 202.84, endDeg: 207.785, color: rgba(255.0, 249.0, 237.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 208.465, endDeg: 213.41, color: rgba(255.0, 249.0, 237.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 214.09, endDeg: 219.035, color: rgba(255.0, 249.0, 237.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 219.715, endDeg: 224.66, color: rgba(255.0, 249.0, 237.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 225.0, endDeg: 270.0, color: rgba(136.0, 59.0, 8.0), lineWidth: 5.334, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 225.34, endDeg: 230.285, color: rgba(255.0, 134.0, 30.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 230.965, endDeg: 235.91, color: rgba(255.0, 134.0, 30.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 236.59, endDeg: 241.535, color: rgba(255.0, 134.0, 30.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 242.215, endDeg: 247.16, color: rgba(255.0, 134.0, 30.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 247.84, endDeg: 252.785, color: rgba(255.0, 134.0, 30.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 253.465, endDeg: 258.41, color: rgba(255.0, 134.0, 30.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 259.09, endDeg: 264.035, color: rgba(255.0, 134.0, 30.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 264.715, endDeg: 269.66, color: rgba(255.0, 134.0, 30.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 270.0, endDeg: 315.0, color: rgba(160.0, 34.0, 11.0), lineWidth: 5.334, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 270.34, endDeg: 275.285, color: rgba(242.0, 27.0, 20.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 275.965, endDeg: 280.91, color: rgba(242.0, 27.0, 20.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 281.59, endDeg: 286.535, color: rgba(242.0, 27.0, 20.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 287.215, endDeg: 292.16, color: rgba(242.0, 27.0, 20.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 292.84, endDeg: 297.785, color: rgba(242.0, 27.0, 20.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 298.465, endDeg: 303.41, color: rgba(242.0, 27.0, 20.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 304.09, endDeg: 309.035, color: rgba(242.0, 27.0, 20.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawArc(cx: 189.0, cy: 148.5, radius: 100.325, startDeg: 309.715, endDeg: 314.66, color: rgba(242.0, 27.0, 20.0), lineWidth: 3.405, cap: DashLineCap.butt)
    canvas.drawRadialGradient(cx: 189.0, cy: 148.5, radius: 55.043, colors: [rgba(52.0, 40.0, 23.0), rgba(48.0, 37.0, 27.0), rgba(36.0, 31.0, 27.0), rgba(23.0, 32.0, 32.0), rgba(246.0, 212.0, 99.0)], locations: [0.0, 0.68, 0.96, 0.983, 1.0])
    for index in 0...108 {
        let angle = (0.0 + toDouble(index) * 3.303) * DASH_PI / 180.0
        let dx = dCos(angle)
        let dy = dSin(angle)
        canvas.drawLine(x1: 189.0 + dx * 51.865, y1: 148.5 + dy * 51.865, x2: 189.0 + dx * 52.886, y2: 148.5 + dy * 52.886, color: rgba(202.0, 184.0, 156.0), width: 0.908, cap: DashLineCap.butt)
    }
    canvas.drawLine(x1: 86.859, y1: 148.5, x2: 241.773, y2: 148.5, color: rgba(248.0, 220.0, 155.0, 0.149), width: 0.567, cap: DashLineCap.butt)
    canvas.drawLine(x1: 189.0, y1: 44.089, x2: 189.0, y2: 200.705, color: rgba(248.0, 220.0, 155.0, 0.149), width: 0.567, cap: DashLineCap.butt)
    let numeral58 = DashPath()
    numeral58.moveTo(182.491, 225.427)
    numeral58.lineTo(195.333, 225.427)
    numeral58.lineTo(197.268, 227.065)
    numeral58.lineTo(197.268, 235.631)
    numeral58.lineTo(195.333, 237.268)
    numeral58.lineTo(182.491, 237.268)
    numeral58.lineTo(180.732, 235.631)
    numeral58.lineTo(180.732, 227.065)
    numeral58.lineTo(182.491, 225.427)
    canvas.save()
    canvas.translate(dx: 0.0, dy: 1.119)
    canvas.strokePath(path: numeral58, color: rgba(134.0, 90.0, 23.0), lineWidth: 5.016, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    canvas.save()
    canvas.translate(dx: 0.0, dy: -0.617)
    canvas.strokePath(path: numeral58, color: rgba(255.0, 242.0, 176.0), lineWidth: 4.245, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    canvas.save()
    canvas.translate(dx: 0.0, dy: 0.0)
    canvas.strokePath(path: numeral58, color: rgba(243.0, 193.0, 5.0), lineWidth: 2.778, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    let numeral59 = DashPath()
    numeral59.moveTo(157.959, 219.246)
    numeral59.lineTo(157.959, 230.836)
    canvas.save()
    canvas.translate(dx: 0.0, dy: 1.119)
    canvas.strokePath(path: numeral59, color: rgba(97.0, 87.0, 74.0), lineWidth: 5.016, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    canvas.save()
    canvas.translate(dx: 0.0, dy: -0.617)
    canvas.strokePath(path: numeral59, color: rgba(255.0, 255.0, 255.0), lineWidth: 4.245, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    canvas.save()
    canvas.translate(dx: 0.0, dy: 0.0)
    canvas.strokePath(path: numeral59, color: rgba(255.0, 249.0, 237.0), lineWidth: 2.778, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    let numeral60 = DashPath()
    numeral60.moveTo(123.304, 202.547)
    numeral60.lineTo(125.415, 201.287)
    numeral60.lineTo(137.553, 201.287)
    numeral60.lineTo(139.488, 202.799)
    numeral60.lineTo(139.488, 205.319)
    numeral60.lineTo(137.377, 206.704)
    numeral60.lineTo(125.063, 207.586)
    numeral60.lineTo(123.128, 209.098)
    numeral60.lineTo(123.128, 212.751)
    numeral60.lineTo(139.312, 212.751)
    canvas.save()
    canvas.translate(dx: 0.0, dy: 1.119)
    canvas.strokePath(path: numeral60, color: rgba(97.0, 87.0, 74.0), lineWidth: 5.016, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    canvas.save()
    canvas.translate(dx: 0.0, dy: -0.617)
    canvas.strokePath(path: numeral60, color: rgba(255.0, 255.0, 255.0), lineWidth: 4.245, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    canvas.save()
    canvas.translate(dx: 0.0, dy: 0.0)
    canvas.strokePath(path: numeral60, color: rgba(255.0, 249.0, 237.0), lineWidth: 2.778, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    let numeral61 = DashPath()
    numeral61.moveTo(105.591, 174.536)
    numeral61.lineTo(119.84, 174.536)
    numeral61.lineTo(121.599, 176.047)
    numeral61.lineTo(121.599, 178.441)
    numeral61.lineTo(119.312, 180.078)
    numeral61.lineTo(110.165, 180.078)
    numeral61.moveTo(118.96, 180.078)
    numeral61.lineTo(121.775, 181.59)
    numeral61.lineTo(121.775, 184.236)
    numeral61.lineTo(119.84, 185.873)
    numeral61.lineTo(105.767, 185.873)
    canvas.save()
    canvas.translate(dx: 0.0, dy: 1.119)
    canvas.strokePath(path: numeral61, color: rgba(97.0, 87.0, 74.0), lineWidth: 5.016, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    canvas.save()
    canvas.translate(dx: 0.0, dy: -0.617)
    canvas.strokePath(path: numeral61, color: rgba(255.0, 255.0, 255.0), lineWidth: 4.245, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    canvas.save()
    canvas.translate(dx: 0.0, dy: 0.0)
    canvas.strokePath(path: numeral61, color: rgba(255.0, 249.0, 237.0), lineWidth: 2.778, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    let numeral62 = DashPath()
    numeral62.moveTo(112.389, 154.295)
    numeral62.lineTo(112.389, 142.705)
    numeral62.lineTo(109.926, 142.705)
    numeral62.lineTo(99.195, 150.012)
    numeral62.lineTo(99.195, 150.768)
    numeral62.lineTo(115.731, 150.768)
    canvas.save()
    canvas.translate(dx: 0.0, dy: 1.119)
    canvas.strokePath(path: numeral62, color: rgba(97.0, 87.0, 74.0), lineWidth: 5.016, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    canvas.save()
    canvas.translate(dx: 0.0, dy: -0.617)
    canvas.strokePath(path: numeral62, color: rgba(255.0, 255.0, 255.0), lineWidth: 4.245, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    canvas.save()
    canvas.translate(dx: 0.0, dy: 0.0)
    canvas.strokePath(path: numeral62, color: rgba(255.0, 249.0, 237.0), lineWidth: 2.778, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    let numeral63 = DashPath()
    numeral63.moveTo(121.423, 111.127)
    numeral63.lineTo(105.943, 111.127)
    numeral63.lineTo(105.943, 116.67)
    numeral63.lineTo(118.96, 116.67)
    numeral63.lineTo(121.423, 118.181)
    numeral63.lineTo(121.423, 121.079)
    numeral63.lineTo(119.488, 122.464)
    numeral63.lineTo(107.526, 122.464)
    numeral63.lineTo(105.415, 121.205)
    canvas.save()
    canvas.translate(dx: 0.0, dy: 1.119)
    canvas.strokePath(path: numeral63, color: rgba(97.0, 87.0, 74.0), lineWidth: 5.016, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    canvas.save()
    canvas.translate(dx: 0.0, dy: -0.617)
    canvas.strokePath(path: numeral63, color: rgba(255.0, 255.0, 255.0), lineWidth: 4.245, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    canvas.save()
    canvas.translate(dx: 0.0, dy: 0.0)
    canvas.strokePath(path: numeral63, color: rgba(255.0, 249.0, 237.0), lineWidth: 2.778, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    let numeral64 = DashPath()
    numeral64.moveTo(139.136, 85.635)
    numeral64.lineTo(137.025, 84.249)
    numeral64.lineTo(125.943, 84.249)
    numeral64.lineTo(123.48, 85.887)
    numeral64.lineTo(123.48, 93.949)
    numeral64.lineTo(125.767, 95.587)
    numeral64.lineTo(137.025, 95.587)
    numeral64.lineTo(139.312, 93.949)
    numeral64.lineTo(139.312, 91.43)
    numeral64.lineTo(137.025, 89.792)
    numeral64.lineTo(124.008, 89.792)
    canvas.save()
    canvas.translate(dx: 0.0, dy: 1.119)
    canvas.strokePath(path: numeral64, color: rgba(136.0, 59.0, 8.0), lineWidth: 5.016, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    canvas.save()
    canvas.translate(dx: 0.0, dy: -0.617)
    canvas.strokePath(path: numeral64, color: rgba(255.0, 209.0, 144.0), lineWidth: 4.245, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    canvas.save()
    canvas.translate(dx: 0.0, dy: 0.0)
    canvas.strokePath(path: numeral64, color: rgba(255.0, 134.0, 30.0), lineWidth: 2.778, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    let numeral65 = DashPath()
    numeral65.moveTo(149.638, 66.416)
    numeral65.lineTo(165.822, 66.416)
    numeral65.lineTo(165.822, 68.054)
    numeral65.lineTo(153.508, 77.628)
    canvas.save()
    canvas.translate(dx: 0.0, dy: 1.119)
    canvas.strokePath(path: numeral65, color: rgba(136.0, 59.0, 8.0), lineWidth: 5.016, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    canvas.save()
    canvas.translate(dx: 0.0, dy: -0.617)
    canvas.strokePath(path: numeral65, color: rgba(255.0, 209.0, 144.0), lineWidth: 4.245, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    canvas.save()
    canvas.translate(dx: 0.0, dy: 0.0)
    canvas.strokePath(path: numeral65, color: rgba(255.0, 134.0, 30.0), lineWidth: 2.778, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    let numeral66 = DashPath()
    numeral66.moveTo(183.019, 59.983)
    numeral66.lineTo(194.805, 59.983)
    numeral66.lineTo(196.916, 61.495)
    numeral66.lineTo(196.916, 63.763)
    numeral66.lineTo(194.629, 65.526)
    numeral66.lineTo(183.019, 65.526)
    numeral66.lineTo(181.084, 63.889)
    numeral66.lineTo(181.084, 61.495)
    numeral66.lineTo(183.019, 59.983)
    numeral66.moveTo(183.019, 65.526)
    numeral66.lineTo(180.908, 67.038)
    numeral66.lineTo(180.908, 69.809)
    numeral66.lineTo(183.019, 71.321)
    numeral66.lineTo(195.157, 71.321)
    numeral66.lineTo(197.092, 69.683)
    numeral66.lineTo(197.092, 67.038)
    numeral66.lineTo(194.629, 65.526)
    canvas.save()
    canvas.translate(dx: 0.0, dy: 1.119)
    canvas.strokePath(path: numeral66, color: rgba(160.0, 34.0, 11.0), lineWidth: 5.016, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    canvas.save()
    canvas.translate(dx: 0.0, dy: -0.617)
    canvas.strokePath(path: numeral66, color: rgba(255.0, 106.0, 69.0), lineWidth: 4.245, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    canvas.save()
    canvas.translate(dx: 0.0, dy: 0.0)
    canvas.strokePath(path: numeral66, color: rgba(242.0, 27.0, 20.0), lineWidth: 2.778, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    let numeral67 = DashPath()
    numeral67.moveTo(228.01, 71.959)
    numeral67.lineTo(214.641, 71.959)
    numeral67.lineTo(212.354, 70.447)
    numeral67.lineTo(212.354, 67.802)
    numeral67.lineTo(214.641, 66.29)
    numeral67.lineTo(225.723, 66.29)
    numeral67.lineTo(228.01, 67.928)
    numeral67.lineTo(228.01, 75.99)
    numeral67.lineTo(225.723, 77.628)
    numeral67.lineTo(214.113, 77.628)
    numeral67.lineTo(212.354, 76.368)
    canvas.save()
    canvas.translate(dx: 0.0, dy: 1.119)
    canvas.strokePath(path: numeral67, color: rgba(160.0, 34.0, 11.0), lineWidth: 5.016, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    canvas.save()
    canvas.translate(dx: 0.0, dy: -0.617)
    canvas.strokePath(path: numeral67, color: rgba(255.0, 106.0, 69.0), lineWidth: 4.245, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    canvas.save()
    canvas.translate(dx: 0.0, dy: 0.0)
    canvas.strokePath(path: numeral67, color: rgba(242.0, 27.0, 20.0), lineWidth: 2.778, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    let numeral68 = DashPath()
    numeral68.moveTo(236.794, 84.123)
    numeral68.lineTo(236.794, 95.713)
    numeral68.moveTo(243.976, 83.997)
    numeral68.lineTo(256.818, 83.997)
    numeral68.lineTo(258.753, 85.635)
    numeral68.lineTo(258.753, 94.201)
    numeral68.lineTo(256.818, 95.839)
    numeral68.lineTo(243.976, 95.839)
    numeral68.lineTo(242.217, 94.201)
    numeral68.lineTo(242.217, 85.635)
    numeral68.lineTo(243.976, 83.997)
    canvas.save()
    canvas.translate(dx: 0.0, dy: 1.119)
    canvas.strokePath(path: numeral68, color: rgba(160.0, 34.0, 11.0), lineWidth: 5.016, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    canvas.save()
    canvas.translate(dx: 0.0, dy: -0.617)
    canvas.strokePath(path: numeral68, color: rgba(255.0, 106.0, 69.0), lineWidth: 4.245, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    canvas.save()
    canvas.translate(dx: 0.0, dy: 0.0)
    canvas.strokePath(path: numeral68, color: rgba(242.0, 27.0, 20.0), lineWidth: 2.778, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
    canvas.drawText(text: dialUnitText, x: 204.5, y: 175.0, size: 9.5, weight: DashFontWeight.bold, color: rgba(249.0, 237.0, 204.0), align: DashTextAlign.center, monoDigits: true)
    let theta = (90.0 + 225.0 * gialloFraction) * DASH_PI / 180.0
    canvas.drawLine(x1: 189.0, y1: 148.5, x2: 189.0 + dCos(theta) * 104.524, y2: 148.5 + dSin(theta) * 104.524, color: needleColor, width: 5.435, cap: DashLineCap.round)
    canvas.drawRadialGradient(cx: 189.0, cy: 148.5, radius: 13.165, colors: [rgba(99.0, 84.0, 64.0), rgba(41.0, 35.0, 27.0), rgba(56.0, 44.0, 30.0), rgba(191.0, 154.0, 76.0)], locations: [0.0, 0.63, 0.9, 1.0])
    canvas.restore()

    // Speedometer
    canvas.save()
    let widgetScale72 = heroFrame.width / heroSource.width
    canvas.translate(dx: heroFrame.x, dy: heroFrame.y)
    canvas.scale(sx: widgetScale72, sy: widgetScale72)
    canvas.translate(dx: -heroSource.x, dy: -heroSource.y)
    canvas.clipRect(rect: DashRect(x: 185.0, y: 114.0, width: 117.0, height: 44.0))
    let outline72 = DashPath()
    outline72.addRoundedRect(DashRect(x: 185.0, y: 114.0, width: 117.0, height: 44.0), 5.6)
    outline72.addRoundedRect(DashRect(x: 186.0, y: 115.0, width: 115.0, height: 42.0), 4.6)
    canvas.save()
    canvas.clipPath(path: outline72, evenOdd: true)
    canvas.fillLinearGradient(rect: DashRect(x: 185.0, y: 114.0, width: 117.0, height: 44.0), x1: 185.0, y1: 114.0, x2: 302.0, y2: 158.0, colors: [rgba(247.0, 239.0, 220.0), rgba(170.0, 162.0, 141.0), rgba(81.0, 76.0, 67.0), rgba(212.0, 203.0, 187.0)], locations: [0.0, 0.18, 0.74, 1.0])
    canvas.restore()
    let outline73 = DashPath()
    outline73.addRoundedRect(DashRect(x: 186.0, y: 115.0, width: 115.0, height: 42.0), 4.8)
    canvas.save()
    canvas.clipPath(path: outline73, evenOdd: false)
    canvas.fillLinearGradient(rect: DashRect(x: 186.0, y: 115.0, width: 115.0, height: 42.0), x1: 186.0, y1: 115.0, x2: 301.0, y2: 157.0, colors: [rgba(146.0, 145.0, 138.0, 0.953), rgba(98.0, 99.0, 97.0, 0.929), rgba(60.0, 62.0, 60.0, 0.929), rgba(135.0, 131.0, 112.0, 0.922)], locations: [0.0, 0.25, 0.58, 1.0])
    canvas.restore()
    canvas.drawLine(x1: 190.6, y1: 115.4, x2: 296.4, y2: 115.4, color: rgba(252.0, 244.0, 215.0, 0.341), width: 0.6, cap: DashLineCap.butt)
    let speedSize = dMin(35.0, 78.0 / (toDouble(strLen(speedValue)) * 0.74))
    canvas.drawText(text: speedValue, x: 269.0, y: 136.0, size: speedSize,
                    weight: DashFontWeight.heavy, color: rgba(249.0, 248.0, 238.0),
                    align: DashTextAlign.right, monoDigits: true, skew: 0.19)
    canvas.drawText(text: "km/h", x: 297.5, y: 144.2, size: 9.6, weight: DashFontWeight.bold, color: rgba(249.0, 248.0, 238.0), align: DashTextAlign.right, monoDigits: false)
    canvas.restore()

    // Battery level / GPS max speed fallback
    canvas.save()
    let widgetScale77 = railFrame.width / railSource.width
    canvas.translate(dx: railFrame.x, dy: railFrame.y)
    canvas.scale(sx: widgetScale77, sy: widgetScale77)
    canvas.translate(dx: -railSource.x, dy: -railSource.y)
    canvas.clipRect(rect: DashRect(x: 8.0, y: 91.0, width: 72.0, height: 44.0))
    canvas.drawLine(x1: 8.0, y1: 92.0, x2: 78.0, y2: 92.0, color: rgba(48.0, 64.0, 57.0), width: 1.2, cap: DashLineCap.butt)
    canvas.drawLine(x1: 8.0, y1: 92.0, x2: 18.8, y2: 92.0, color: rgba(243.0, 193.0, 5.0), width: 2.0, cap: DashLineCap.butt)
    canvas.drawText(text: leftTopLabel, x: 9.0, y: 103.76, size: 8.68, weight: DashFontWeight.bold, color: rgba(166.0, 180.0, 169.0), align: DashTextAlign.left, monoDigits: false)
    canvas.drawText(text: leftTopValue, x: 9.0, y: 122.68, size: dMin(18.5, 69.0 / (toDouble(iMax(1, strLen(leftTopValue))) * 0.68)), weight: DashFontWeight.bold, color: rgba(248.0, 241.0, 222.0), align: DashTextAlign.left, monoDigits: true)
    canvas.restore()

    // Trip distance
    canvas.save()
    let widgetScale81 = railFrame.width / railSource.width
    canvas.translate(dx: railFrame.x, dy: railFrame.y)
    canvas.scale(sx: widgetScale81, sy: widgetScale81)
    canvas.translate(dx: -railSource.x, dy: -railSource.y)
    canvas.clipRect(rect: DashRect(x: 8.0, y: 176.0, width: 72.0, height: 45.0))
    canvas.drawLine(x1: 8.0, y1: 177.0, x2: 78.0, y2: 177.0, color: rgba(48.0, 64.0, 57.0), width: 1.2, cap: DashLineCap.butt)
    canvas.drawLine(x1: 8.0, y1: 177.0, x2: 18.8, y2: 177.0, color: rgba(243.0, 193.0, 5.0), width: 2.0, cap: DashLineCap.butt)
    canvas.drawText(text: "TRIP", x: 9.0, y: 189.05, size: 10.0, weight: DashFontWeight.bold, color: rgba(166.0, 180.0, 169.0), align: DashTextAlign.left, monoDigits: false)
    canvas.drawText(text: tripValue, x: 9.0, y: 208.4, size: dMin(20.25, 69.0 / (toDouble(iMax(1, strLen(tripValue))) * 0.70)), weight: DashFontWeight.bold, color: rgba(248.0, 241.0, 222.0), align: DashTextAlign.left, monoDigits: true)
    canvas.restore()

    // Pack voltage & mandatory clock
    canvas.save()
    let widgetScale85 = sideFrame.width / sideSource.width
    canvas.translate(dx: sideFrame.x, dy: sideFrame.y)
    canvas.scale(sx: widgetScale85, sy: widgetScale85)
    canvas.translate(dx: -sideSource.x, dy: -sideSource.y)
    canvas.clipRect(rect: DashRect(x: 312.0, y: 164.0, width: 158.0, height: 44.0))
    if let voltageText = ctx.battery.voltageText {
        canvas.drawLine(x1: 314.0, y1: 165.0, x2: 390.0, y2: 165.0, color: rgba(48.0, 64.0, 57.0), width: 1.2, cap: DashLineCap.butt)
        canvas.drawLine(x1: 314.0, y1: 165.0, x2: 328.0, y2: 165.0, color: rgba(243.0, 193.0, 5.0), width: 2.0, cap: DashLineCap.butt)
        canvas.drawText(text: "VOLTAGE", x: 315.0, y: 176.76, size: 9.2, weight: DashFontWeight.bold, color: rgba(166.0, 180.0, 169.0), align: DashTextAlign.left, monoDigits: false)
        canvas.drawText(text: voltageText, x: 315.0, y: 195.68, size: dMin(19.0, 74.0 / (toDouble(iMax(1, strLen(voltageText))) * 0.68)), weight: DashFontWeight.bold, color: rgba(248.0, 241.0, 222.0), align: DashTextAlign.left, monoDigits: true)
        canvas.drawLine(x1: 400.0, y1: 165.0, x2: 468.0, y2: 165.0, color: rgba(48.0, 64.0, 57.0), width: 1.2, cap: DashLineCap.butt)
        canvas.drawLine(x1: 400.0, y1: 165.0, x2: 413.0, y2: 165.0, color: rgba(243.0, 193.0, 5.0), width: 2.0, cap: DashLineCap.butt)
        canvas.drawText(text: "TIME", x: 401.0, y: 176.76, size: 9.2, weight: DashFontWeight.bold, color: rgba(166.0, 180.0, 169.0), align: DashTextAlign.left, monoDigits: false)
        canvas.drawText(text: clockValue, x: 401.0, y: 195.68, size: dMin(19.0, 66.0 / (toDouble(iMax(1, strLen(clockValue))) * 0.68)), weight: DashFontWeight.bold, color: rgba(248.0, 241.0, 222.0), align: DashTextAlign.left, monoDigits: true)
    } else {
        canvas.drawLine(x1: 332.0, y1: 165.0, x2: 466.0, y2: 165.0, color: rgba(48.0, 64.0, 57.0), width: 1.2, cap: DashLineCap.butt)
        canvas.drawLine(x1: 332.0, y1: 165.0, x2: 349.0, y2: 165.0, color: rgba(243.0, 193.0, 5.0), width: 2.0, cap: DashLineCap.butt)
        canvas.drawText(text: "TIME", x: 333.0, y: 176.76, size: 10.0, weight: DashFontWeight.bold, color: rgba(166.0, 180.0, 169.0), align: DashTextAlign.left, monoDigits: false)
        canvas.drawText(text: clockValue, x: 333.0, y: 195.68, size: dMin(19.8, 133.0 / (toDouble(iMax(1, strLen(clockValue))) * 0.70)), weight: DashFontWeight.bold, color: rgba(248.0, 241.0, 222.0), align: DashTextAlign.left, monoDigits: true)
    }
    canvas.restore()

    // Tire pressure
    canvas.save()
    let widgetScale89 = sideFrame.width / sideSource.width
    canvas.translate(dx: sideFrame.x, dy: sideFrame.y)
    canvas.scale(sx: widgetScale89, sy: widgetScale89)
    canvas.translate(dx: -sideSource.x, dy: -sideSource.y)
    canvas.clipRect(rect: DashRect(x: 310.0, y: 253.0, width: 162.0, height: 16.0))
    if hasPriorityTirePressure(ctx) {
        let available = 162.0 * widgetScale89
        let minRow = mPx(ctx.metrics, 12.0) + mWx(ctx.metrics, 17.0) + mSp(ctx.metrics, 153.3)
        let showTitle = available * 0.77 >= minRow
        if showTitle {
            canvas.drawText(text: "TIRES", x: 311.0, y: 261.0, size: 6.08, weight: DashFontWeight.bold, color: rgba(243.0, 193.0, 5.0), align: DashTextAlign.left)
        }
        let inset = showTitle ? 37.26 : 0.0
        let rowScale = dMin(1.0, (available - inset * widgetScale89) / minRow)
        let tireUnit = widgetScale89 / rowScale
        canvas.save()
        canvas.scale(sx: 1.0 / tireUnit, sy: 1.0 / tireUnit)
        let tireRect = DashRect(x: (310.0 + inset) * tireUnit, y: 253.0 * tireUnit, width: (162.0 - inset) * tireUnit, height: 16.0 * tireUnit)
        drawTirePressureWidget(canvas: canvas, rect: tireRect, ctx: ctx, pal: pal, showFrame: false)
        canvas.restore()
    }
    canvas.restore()

    // Virtual gear / longitudinal G readout
    canvas.save()
    let widgetScale90 = heroFrame.width / heroSource.width
    canvas.translate(dx: heroFrame.x, dy: heroFrame.y)
    canvas.scale(sx: widgetScale90, sy: widgetScale90)
    canvas.translate(dx: -heroSource.x, dy: -heroSource.y)
    drawMotoGearBadge(canvas: canvas, badgeX: 269.0, badgeY: 90.0, badgeW: 28.0,
                     badgeH: 20.0, compact: true, ctx: ctx)
    canvas.clipRect(rect: DashRect(x: 233.0, y: 160.0, width: 69.0, height: 27.0))
    let outline90 = DashPath()
    outline90.addRoundedRect(DashRect(x: 233.0, y: 160.0, width: 69.0, height: 27.0), 3.78)
    outline90.addRoundedRect(DashRect(x: 234.0, y: 161.0, width: 67.0, height: 25.0), 2.78)
    canvas.save()
    canvas.clipPath(path: outline90, evenOdd: true)
    canvas.fillLinearGradient(rect: DashRect(x: 233.0, y: 160.0, width: 69.0, height: 27.0), x1: 233.0, y1: 160.0, x2: 302.0, y2: 187.0, colors: [rgba(247.0, 239.0, 220.0), rgba(170.0, 162.0, 141.0), rgba(81.0, 76.0, 67.0), rgba(212.0, 203.0, 187.0)], locations: [0.0, 0.18, 0.74, 1.0])
    canvas.restore()
    let outline91 = DashPath()
    outline91.addRoundedRect(DashRect(x: 234.0, y: 161.0, width: 67.0, height: 25.0), 2.98)
    canvas.save()
    canvas.clipPath(path: outline91, evenOdd: false)
    canvas.fillLinearGradient(rect: DashRect(x: 234.0, y: 161.0, width: 67.0, height: 25.0), x1: 234.0, y1: 161.0, x2: 301.0, y2: 186.0, colors: [rgba(165.0, 164.0, 154.0, 0.937), rgba(131.0, 131.0, 123.0, 0.949), rgba(112.0, 110.0, 103.0, 0.949), rgba(130.0, 124.0, 102.0, 0.89)], locations: [0.0, 0.25, 0.58, 1.0])
    canvas.restore()
    canvas.drawLine(x1: 236.78, y1: 161.4, x2: 298.22, y2: 161.4, color: rgba(252.0, 244.0, 215.0, 0.341), width: 0.6, cap: DashLineCap.butt)
    canvas.drawText(text: gearValue, x: 267.5, y: 174.04, size: dMin(18.63, 60.0 / (toDouble(iMax(1, strLen(gearValue))) * 0.65)), weight: DashFontWeight.bold, color: gearTextColor, align: DashTextAlign.center, monoDigits: true)
    canvas.restore()
    canvas.restore()
    drawNavViewportWidget(canvas: canvas, slot: stage.navSlot, slideOffsetX: stage.navSlideOffsetX, ctx: ctx, pal: pal, frameStyle: NavFrameStyle.seamlessVignette)
    canvas.restore()
}

private func drawStudio4580012345ThemeFit(_ source: DashRect, _ target: DashRect, _ cap: Double, _ ax: Double, _ ay: Double) -> DashRect {
    let scale = dMax(0.001, dMin(cap, dMin(target.width / source.width, target.height / source.height)))
    let w = source.width * scale
    let h = source.height * scale
    return DashRect(x: target.x + (target.width - w) * ax, y: target.y + (target.height - h) * ay, width: w, height: h)
}

private func drawStudio4580012345ThemeIdle(_ frame: DashRect, _ source: DashRect) -> DashRect {
    let scale = frame.width / 348.0
    return DashRect(x: frame.x + source.x * scale, y: frame.y + (source.y - 28.0) * scale, width: source.width * scale, height: source.height * scale)
}
