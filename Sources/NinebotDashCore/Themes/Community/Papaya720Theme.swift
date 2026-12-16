// Copyright (c) 2026 @chang797
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

// @ninebot-theme
// id: papaya720
// swiftCase: papaya720
// kotlinCase: PAPAYA_720
// tier: community
// order: 1150
// name: McLaren 720S
// shortTag: 720S
// subtitle: Silver dial · papaya gear · split telemetry gauge
// description: A silver open dial frames speed and a papaya virtual gear. Live watts drive the needle in 1,000 W ranges. The side wings show trip and tyre telemetry and make room for navigation.
// author: @chang797
// authorUrl: https://github.com/chang797
// appearance: dark
// brands: all
// screens: all
// tags: racing, mechanical
// entry: drawPapaya720Theme
// reactive: true
// navigation: true
// mapBackdrop: true
// continuousDynamic: false
// usesGear: true

import Foundation

public func drawPapaya720Theme(canvas: DashCanvas, powerFX: PowerFXState, reactiveFX: ReactiveThemeState, s: TelemetrySnapshot) {
    let ctx = beginReactiveThemeFrame(themeKey: "papaya720", canvas: canvas, state: reactiveFX, powerFX: powerFX, s: s)
    let pal = DashThemePalette(
        isDark: true, bgPrimary: rgba(12.0, 13.0, 20.0), surfaceFill: rgba(28.0, 27.0, 39.0),
        surfaceStroke: rgba(91.0, 89.0, 106.0), trackFill: rgba(60.0, 59.0, 73.0),
        textPrimary: rgba(248.0, 249.0, 252.0), textSecondary: rgba(202.0, 201.0, 214.0),
        textMuted: rgba(163.0, 163.0, 183.0), accentPrimary: rgba(255.0, 148.0, 36.0),
        accentSecondary: rgba(248.0, 104.0, 35.0), accentWarn: rgba(255.0, 180.0, 79.0),
        accentDanger: rgba(251.0, 59.0, 66.0), accentRegen: rgba(147.0, 235.0, 112.0)
    )
    let stage = resolveResponsiveStage(ctx: ctx, policy: UpperLayoutPolicy.expandHeroWhenNoNav)
    let work = stage.workRect
    let gap = dMin(work.width / 480.0, work.height / 244.0) * 4.0
    var leftEnd = work.minX + work.width * 0.28
    var rightStart = work.maxX - work.width * 0.28
    var leftTop = work.minY
    var leftBottom = work.maxY
    var rightTop = work.minY
    var rightBottom = work.maxY
    if let card = ctx.screen.floatingKeepout {
        if card.midX < work.midX {
            leftEnd = card.maxX
            if card.midY < work.midY {
                leftTop = card.maxY
            } else {
                leftBottom = card.minY
            }
        } else {
            rightStart = card.minX
            if card.midY < work.midY {
                rightTop = card.maxY
            } else {
                rightBottom = card.minY
            }
        }
    }
    let nav = stage.navSlot.rect
    if stage.navDockedLeft {
        leftEnd = dLerp(leftEnd, dMax(leftEnd, nav.maxX), stage.navMixEase)
        leftTop = dLerp(leftTop, dMax(leftTop, nav.maxY), stage.navMixEase)
    } else {
        rightStart = dLerp(rightStart, dMin(rightStart, nav.minX), stage.navMixEase)
        rightTop = dLerp(rightTop, dMax(rightTop, nav.maxY), stage.navMixEase)
    }
    let cx = (leftEnd + rightStart) * 0.5
    let radius = dMin((rightStart - leftEnd) * 0.5 - gap * 0.25, work.height * 0.47)
    let cy = work.midY
    let left = DashRect(x: work.minX + gap * 1.8, y: leftTop + gap, width: leftEnd - work.minX - gap * 3.0, height: leftBottom - leftTop - gap * 2.0)
    let right = DashRect(x: rightStart + gap, y: rightTop + gap, width: work.maxX - rightStart - gap * 2.8, height: rightBottom - rightTop - gap * 2.0)

    canvas.fillRect(rect: DashRect(x: 0.0, y: 0.0, width: ctx.screen.width, height: ctx.screen.height), color: rgba(0.0, 0.0, 0.0))
    canvas.save()
    canvas.clipOutKeepouts()
    canvas.fillLinearGradient(rect: work, x1: work.midX, y1: work.minY, x2: work.midX, y2: work.maxY, colors: [rgba(35.0, 33.0, 49.0), pal.surfaceFill, pal.bgPrimary], locations: [0.0, 0.48, 1.0])
    draw720TripWing(canvas, left, ctx, pal)
    draw720TelemetryWing(canvas, right, ctx, pal)
    canvas.save()
    canvas.translate(dx: cx, dy: cy)
    canvas.scale(sx: radius / 100.0, sy: radius / 100.0)
    draw720PowerDial(canvas, ctx, pal)
    canvas.restore()
    drawNavViewportWidget(canvas: canvas, slot: stage.navSlot, slideOffsetX: stage.navSlideOffsetX, ctx: ctx, pal: pal, frameStyle: NavFrameStyle.seamlessVignette)
    canvas.restore()
}

// Angles increase clockwise in display coordinates. The open sector leaves room for the gear below the speed.
private func draw720PowerDial(_ canvas: DashCanvas, _ ctx: DashThemeContext, _ pal: DashThemePalette) {
    let start = 106.0
    let span = 263.0
    canvas.drawRadialGradient(cx: 0.0, cy: 0.0, radius: 100.0, colors: [rgba(14.0, 15.0, 22.0), rgba(26.0, 26.0, 37.0), rgba(35.0, 33.0, 47.0), withAlpha(pal.surfaceFill, 0.0)], locations: [0.0, 0.70, 0.91, 1.0])
    canvas.drawArc(cx: 0.0, cy: 0.0, radius: 95.0, startDeg: start, endDeg: start + span, color: rgba(8.0, 8.0, 14.0), lineWidth: 9.2, cap: DashLineCap.butt)
    canvas.drawArc(cx: 0.0, cy: 0.0, radius: 97.7, startDeg: start, endDeg: start + span, color: rgba(179.0, 176.0, 190.0), lineWidth: 1.2, cap: DashLineCap.butt)
    canvas.drawArc(cx: 0.0, cy: 0.0, radius: 93.5, startDeg: start, endDeg: start + span, color: rgba(78.0, 75.0, 92.0), lineWidth: 4.8, cap: DashLineCap.butt)
    canvas.drawArc(cx: 0.0, cy: 0.0, radius: 95.0, startDeg: 140.0, endDeg: 260.0, color: rgba(187.0, 185.0, 201.0), lineWidth: 1.4, cap: DashLineCap.butt)
    canvas.drawArc(cx: 0.0, cy: 0.0, radius: 91.0, startDeg: start, endDeg: start + span * 0.6, color: pal.textSecondary, lineWidth: 1.3, cap: DashLineCap.butt)
    canvas.drawArc(cx: 0.0, cy: 0.0, radius: 92.2, startDeg: start + span * 0.6, endDeg: start + span * 0.8, color: pal.accentPrimary, lineWidth: 2.0, cap: DashLineCap.butt)
    canvas.drawArc(cx: 0.0, cy: 0.0, radius: 92.8, startDeg: start + span * 0.8, endDeg: start + span, color: pal.accentDanger, lineWidth: 4.0, cap: DashLineCap.butt)

    let fineTicks = DashPath()
    let majorTicks = DashPath()
    for tick in 0...50 {
        let angle = (start + span * toDouble(tick) / 50.0) * DASH_PI / 180.0
        let dx = dCos(angle)
        let dy = dSin(angle)
        fineTicks.moveTo(dx * 60.0, dy * 60.0)
        fineTicks.lineTo(dx * 64.0, dy * 64.0)
        if tick % 5 == 0 {
            majorTicks.moveTo(dx * 86.0, dy * 86.0)
            majorTicks.lineTo(dx * 100.0, dy * 100.0)
            let digit = tick / 5
            let ink = digit >= 8 ? pal.accentDanger : pal.textPrimary
            canvas.drawText(text: "\(digit)", x: dx * 75.0, y: dy * 75.0, size: 13.2, weight: DashFontWeight.bold, color: ink, align: DashTextAlign.center, monoDigits: true)
        }
    }
    canvas.strokePath(path: fineTicks, color: rgba(88.0, 87.0, 105.0), lineWidth: 0.8, cap: DashLineCap.butt, join: DashLineJoin.miter, dash: nil)
    canvas.strokePath(path: majorTicks, color: pal.bgPrimary, lineWidth: 4.1, cap: DashLineCap.butt, join: DashLineJoin.miter, dash: nil)
    canvas.strokePath(path: majorTicks, color: pal.textPrimary, lineWidth: 1.65, cap: DashLineCap.butt, join: DashLineJoin.miter, dash: nil)
    let heel = DashPath()
    heel.moveTo(-26.0, 92.0)
    heel.lineTo(-21.0, 80.0)
    heel.quadTo(-20.0, 78.0, -17.0, 78.0)
    heel.lineTo(9.0, 78.0)
    heel.quadTo(12.0, 78.0, 13.0, 81.0)
    heel.lineTo(16.0, 91.0)
    canvas.strokePath(path: heel, color: pal.surfaceStroke, lineWidth: 1.3, cap: DashLineCap.butt, join: DashLineJoin.round, dash: nil)

    // A floating blade follows Ferrari Giallo's shared filtered needle without crossing the speed.
    let needleAngle = (start + span * dClamp(ctx.fx.powerDialNeedleFrac, 0.0, 1.0)) * DASH_PI / 180.0
    let dx = dCos(needleAngle)
    let dy = dSin(needleAngle)
    let blade = DashPath()
    blade.moveTo(dx * 99.0, dy * 99.0)
    blade.lineTo(dx * 67.0 - dy * 2.7, dy * 67.0 + dx * 2.7)
    blade.lineTo(dx * 62.0, dy * 62.0)
    blade.lineTo(dx * 67.0 + dy * 2.7, dy * 67.0 - dx * 2.7)
    blade.close()
    canvas.fillPath(path: blade, color: pal.accentSecondary)
    canvas.drawLine(x1: dx * 68.0, y1: dy * 68.0, x2: dx * 97.0, y2: dy * 97.0, color: rgba(255.0, 230.0, 174.0), width: 1.0, cap: DashLineCap.round)

    var scaleText = "×100 W"
    var gearText = "\(iMax(1, ctx.fx.virtualPowerGear))"
    var gearColor = pal.accentPrimary
    if ctx.s.vehiclePowerWatts == nil {
        scaleText = "×0.1 G"
        let smoothG = ctx.fx.powerDialGSmooth
        let cleanG = dAbs(smoothG) < 0.005 ? 0.0 : smoothG
        gearText = fmtSigned2(cleanG) + "G"
        if cleanG < -0.03 {
            gearColor = pal.accentRegen
        }
    } else if ctx.fx.powerDialRegenActive {
        gearText = "REG"
        gearColor = pal.accentRegen
    }
    let speedText = dashboardSpeedText(ctx.s)
    let speedSize = strLen(speedText) < 3 ? 55.0 : 45.0
    canvas.drawText(text: scaleText, x: 0.0, y: -35.0, size: 10.0, weight: DashFontWeight.semibold, color: pal.textSecondary, align: DashTextAlign.center)
    canvas.save()
    canvas.scale(sx: 1.10, sy: 0.94)
    canvas.drawText(text: speedText, x: 0.0, y: 0.0, size: speedSize, weight: DashFontWeight.heavy, color: pal.textPrimary, align: DashTextAlign.center, monoDigits: true)
    canvas.restore()
    canvas.drawText(text: "km/h", x: 0.0, y: 31.0, size: 12.0, weight: DashFontWeight.bold, color: pal.textSecondary, align: DashTextAlign.center)
    drawMotoGearBadge(canvas: canvas, badgeX: -22.0, badgeY: 43.0, badgeW: 32.0,
                     badgeH: 22.0, compact: true, ctx: ctx)
    let gearSize = strLen(gearText) <= 2 ? 30.0 : 18.0
    canvas.drawText(text: gearText, x: 49.0, y: 53.0, size: gearSize, weight: DashFontWeight.bold, color: gearColor, align: DashTextAlign.center, monoDigits: true)
}

// Work in wing-local units so trip text can move below the navigation viewport on compact clusters.
private func draw720TripWing(_ canvas: DashCanvas, _ rect: DashRect, _ ctx: DashThemeContext, _ pal: DashThemePalette) {
    let unit = dMin(rect.width / 116.0, rect.height / 122.0)
    canvas.save()
    canvas.translate(dx: rect.midX - 58.0 * unit, dy: rect.midY - 61.0 * unit)
    canvas.scale(sx: unit, sy: unit)
    let seam = DashPath()
    seam.moveTo(0.0, 4.0)
    seam.lineTo(96.0, 4.0)
    seam.quadTo(101.0, 4.0, 105.0, 6.0)
    seam.lineTo(116.0, 12.0)
    canvas.strokePath(path: seam, color: pal.accentSecondary, lineWidth: 1.5, cap: DashLineCap.butt, join: DashLineJoin.round, dash: nil)
    canvas.drawText(text: "TRIP", x: 1.0, y: 18.0, size: 10.0, weight: DashFontWeight.semibold, color: pal.textMuted, align: DashTextAlign.left, kern: 1.3)
    let trip = fmt1(dMax(0.0, ctx.s.displayedTripDistanceKm))
    let tripSize = strLen(trip) < 6 ? 24.0 : 18.0
    canvas.drawText(text: trip, x: 0.0, y: 39.0, size: tripSize, weight: DashFontWeight.semibold, color: pal.textPrimary, align: DashTextAlign.left, monoDigits: true)
    canvas.drawText(text: "km", x: 108.0, y: 42.0, size: 11.0, weight: DashFontWeight.medium, color: pal.textSecondary, align: DashTextAlign.right)
    canvas.drawLine(x1: 0.0, y1: 55.0, x2: 108.0, y2: 55.0, color: pal.surfaceStroke, width: 0.65)
    canvas.drawText(text: "AVG SPEED", x: 1.0, y: 68.0, size: 10.0, weight: DashFontWeight.semibold, color: pal.textMuted, align: DashTextAlign.left, kern: 0.7)
    canvas.drawText(text: fmt0(dMax(0.0, ctx.s.avgSpeedKmh)), x: 0.0, y: 88.0, size: 22.0, weight: DashFontWeight.semibold, color: pal.textPrimary, align: DashTextAlign.left, monoDigits: true)
    canvas.drawText(text: "km/h", x: 108.0, y: 90.0, size: 11.0, weight: DashFontWeight.medium, color: pal.textSecondary, align: DashTextAlign.right)
    canvas.drawLine(x1: 0.0, y1: 102.0, x2: 108.0, y2: 102.0, color: pal.surfaceStroke, width: 0.65)
    canvas.drawText(text: snapshotClockText(ctx.s), x: 1.0, y: 115.0, size: 12.0, weight: DashFontWeight.semibold, color: pal.textSecondary, align: DashTextAlign.left, monoDigits: true)
    canvas.restore()
}

private func draw720TelemetryWing(_ canvas: DashCanvas, _ rect: DashRect, _ ctx: DashThemeContext, _ pal: DashThemePalette) {
    let unit = dMin(rect.width / 116.0, rect.height / 108.0)
    canvas.save()
    canvas.translate(dx: rect.midX - 58.0 * unit, dy: rect.midY - 54.0 * unit)
    canvas.scale(sx: unit, sy: unit)
    canvas.drawText(text: "720", x: 101.3, y: 5.0, size: 14.0, weight: DashFontWeight.heavy, color: pal.textPrimary, align: DashTextAlign.right, skew: 0.16)
    canvas.drawText(text: "S", x: 112.0, y: 5.0, size: 14.0, weight: DashFontWeight.heavy, color: pal.accentDanger, align: DashTextAlign.right, skew: 0.16)
    let seam = DashPath()
    seam.moveTo(0.0, 20.0)
    seam.lineTo(12.0, 14.0)
    seam.quadTo(16.0, 12.0, 23.0, 12.0)
    seam.lineTo(113.0, 12.0)
    canvas.strokePath(path: seam, color: pal.accentSecondary, lineWidth: 1.4, cap: DashLineCap.butt, join: DashLineJoin.round, dash: nil)

    let tires = ctx.s.tirePressure
    if tires.hasSamples {
        draw720WheelGauge(canvas, tires.frontPressureBar, tires.frontTemperatureC, true, pal)
        draw720WheelGauge(canvas, tires.rearPressureBar, tires.rearTemperatureC, false, pal)
    } else {
        var label = "MAX km/h"
        var value = fmt0(dMax(0.0, ctx.s.maxSpeedKmh))
        var amount = ctx.s.maxSpeedKmh / dMax(1.0, ctx.s.maxScaleKmh)
        if let percent = ctx.battery.percent {
            label = "BATTERY"
            value = ctx.battery.percentText
            amount = toDouble(percent) / 100.0
        }
        canvas.drawArc(cx: 58.0, cy: 57.0, radius: 34.0, startDeg: 113.0, endDeg: 427.0, color: pal.surfaceStroke, lineWidth: 3.0, cap: DashLineCap.butt)
        if amount > 0.0 {
            canvas.drawArc(cx: 58.0, cy: 57.0, radius: 34.0, startDeg: 113.0, endDeg: 113.0 + 314.0 * dClamp(amount, 0.0, 1.0), color: pal.accentRegen, lineWidth: 3.5, cap: DashLineCap.butt)
        }
        canvas.drawText(text: value, x: 58.0, y: 53.0, size: 21.0, weight: DashFontWeight.bold, color: pal.textPrimary, align: DashTextAlign.center, monoDigits: true)
        canvas.drawText(text: label, x: 58.0, y: 72.0, size: 9.0, weight: DashFontWeight.semibold, color: pal.textSecondary, align: DashTextAlign.center)
    }

    // Pack telemetry has its own footer, with no phone-battery substitution.
    if let voltage = ctx.battery.voltageText {
        canvas.drawText(text: voltage, x: 112.0, y: 101.0, size: 11.0, weight: DashFontWeight.semibold, color: pal.textPrimary, align: DashTextAlign.right, monoDigits: true)
    }
    if let percent = ctx.battery.percent {
        let cell = DashPath()
        cell.addRoundedRect(DashRect(x: 3.0, y: 97.0, width: 14.0, height: 7.0), 1.5)
        canvas.strokePath(path: cell, color: pal.textMuted, lineWidth: 0.9, cap: DashLineCap.butt, join: DashLineJoin.round, dash: nil)
        canvas.drawLine(x1: 18.7, y1: 99.0, x2: 18.7, y2: 102.0, color: pal.textMuted, width: 1.0)
        if percent > 0 {
            canvas.fillRect(rect: DashRect(x: 4.5, y: 98.5, width: 11.0 * toDouble(percent) / 100.0, height: 4.0), color: pal.accentRegen)
        }
        if tires.hasSamples {
            canvas.drawText(text: ctx.battery.percentText, x: 23.0, y: 101.0, size: 11.0, weight: DashFontWeight.semibold, color: pal.textSecondary, align: DashTextAlign.left, monoDigits: true)
        }
    }
    canvas.restore()
}

private func draw720WheelGauge(_ canvas: DashCanvas, _ pressure: Double?, _ temperature: Double?, _ front: Bool, _ pal: DashThemePalette) {
    let start = front ? 106.0 : 277.0
    let end = front ? 263.0 : 434.0
    let x = front ? 40.0 : 77.0
    canvas.drawArc(cx: 58.0, cy: 57.0, radius: 37.0, startDeg: start, endDeg: end, color: pal.surfaceStroke, lineWidth: 3.8, cap: DashLineCap.butt)
    var wheelLabel = front ? "F" : "R"
    var value = ""
    var fraction = 0.0
    if let p = pressure {
        value = fmt1(p)
        fraction = p / 4.0
        if let t = temperature {
            wheelLabel += " " + fmt0(t) + "°C"
        }
    } else {
        guard let t = temperature else { return }
        value = fmt0(t) + "°C"
        fraction = (t + 20.0) / 120.0
    }
    let sweep = (end - start) * dClamp(fraction, 0.0, 1.0)
    if sweep > 0.0 {
        let activeStart = front ? start : end - sweep
        canvas.drawArc(cx: 58.0, cy: 57.0, radius: 37.0, startDeg: activeStart, endDeg: activeStart + sweep, color: pal.accentRegen, lineWidth: 4.2, cap: DashLineCap.butt)
    }
    canvas.drawText(text: value, x: x, y: 54.0, size: 17.0, weight: DashFontWeight.bold, color: pal.textPrimary, align: DashTextAlign.center, monoDigits: true)
    canvas.drawText(text: wheelLabel, x: x, y: 70.0, size: 9.0, weight: DashFontWeight.semibold, color: pal.textSecondary, align: DashTextAlign.center)
}
