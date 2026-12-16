// Copyright (c) 2026 dowevip
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// @ninebot-theme
// id: outproud
// swiftCase: outProud
// kotlinCase: OUT_PROUD
// tier: community
// order: 1160
// name: OUT & PROUD
// shortTag: 多彩竞速
// subtitle: 六色光谱 · 几何竞速 · 专属氮气特效
// description: 灵感源于多元文化与自由表达。以六色光谱、锐利的几何构成和竞速数字字体，融合高对比度遥测布局与专属动态特效，让每一次骑行都拥有鲜明的个性色彩。
// author: dowevip
// authorUrl: https://github.com/dowevip
// appearance: dark
// brands: all
// screens: all
// tags: minimal
// entry: drawOutProudTheme
// reactive: true
// navigation: true
// nitroEntry: drawChromaticRush
// nitroOpaqueTakeover: false
// mapBackdrop: true
// continuousDynamic: false
// requiresNinebotBLE: false
// usesGear: true

private func proudStripe(_ index: Int) -> DashColor {
    if index == 0 {
        return rgba(233.0, 35.0, 53.0)
    }
    if index == 1 {
        return rgba(255.0, 131.0, 27.0)
    }
    if index == 2 {
        return rgba(255.0, 218.0, 21.0)
    }
    if index == 3 {
        return rgba(0.0, 168.0, 90.0)
    }
    if index == 4 {
        return rgba(22.0, 103.0, 237.0)
    }
    return rgba(151.0, 54.0, 201.0)
}

// Independent slope on each edge also describes the SVG's one-sided pink and white cuts.
private func proudCut(canvas: DashCanvas, r: DashRect, leftCut: Double, rightCut: Double, ink: DashColor) {
    let path = DashPath()
    path.moveTo(r.x + leftCut, r.minY)
    path.lineTo(r.maxX, r.minY)
    path.lineTo(r.maxX - rightCut, r.maxY)
    path.lineTo(r.minX, r.maxY)
    path.close()
    canvas.fillPath(path: path, color: ink)
}

private func proudRainbow(canvas: DashCanvas, r: DashRect, lean: Double) {
    let step = (r.width - lean) / 6.0
    for i in 0..<6 {
        // Cover the antialiased seam with its neighbour; keep the outside silhouette exact.
        let seam = i < 5 ? 0.65 : 0.0
        let stripe = DashRect(x: r.x + toDouble(i) * step, y: r.y, width: step + lean + seam, height: r.height)
        proudCut(canvas: canvas, r: stripe, leftCut: lean, rightCut: lean, ink: proudStripe(i))
    }
}

private func proudGear(canvas: DashCanvas, r: DashRect, ctx: DashThemeContext, pal: DashThemePalette) {
    guard ctx.signals.hasVehicleGear else { return }
    let lean = r.height * 0.31
    proudCut(canvas: canvas, r: r, leftCut: lean, rightCut: lean, ink: pal.textPrimary)
    let label = ctx.s.vehicleGear.label
    let size = dMin(r.height * 0.78, (r.width - lean) / (0.75 * toDouble(strLen(label)) + 0.1))
    canvas.drawText(text: label, x: r.midX - size * 0.04, y: r.midY, size: size, weight: DashFontWeight.heavy, color: pal.bgPrimary, align: DashTextAlign.center, monoDigits: true, skew: 0.13)
}


// Each contour uses the same design grid, advance and forward lean. Holes have opposite winding.
private func proudContour(path: DashPath, xy: [Double], x: Double, y: Double, scale: Double) {
    for i in 0..<(xy.count / 2) {
        let py = xy[i * 2 + 1]
        let px = x + (xy[i * 2] + (100.0 - py) * 0.15) * scale
        if i == 0 {
            path.moveTo(px, y + py * scale)
        } else {
            path.lineTo(px, y + py * scale)
        }
    }
    path.close()
}

private func proudDigit(canvas: DashCanvas, digit: Int, x: Double, y: Double, scale: Double, outline: Double, ink: DashColor) {
    let path = DashPath()
    if digit == 0 {
        proudContour(path: path, xy: [16.0, 0.0, 64.0, 0.0, 80.0, 16.0, 80.0, 84.0, 64.0, 100.0, 16.0, 100.0, 0.0, 84.0, 0.0, 16.0], x: x, y: y, scale: scale)
        proudContour(path: path, xy: [27.0, 23.0, 24.0, 26.0, 24.0, 74.0, 27.0, 77.0, 53.0, 77.0, 56.0, 74.0, 56.0, 26.0, 53.0, 23.0], x: x, y: y, scale: scale)
    } else if digit == 1 {
        proudContour(path: path, xy: [8.0, 19.0, 32.0, 0.0, 59.0, 0.0, 59.0, 77.0, 77.0, 77.0, 77.0, 100.0, 9.0, 100.0, 9.0, 77.0, 33.0, 77.0, 33.0, 28.0, 8.0, 44.0], x: x, y: y, scale: scale)
    } else if digit == 2 {
        proudContour(path: path, xy: [14.0, 0.0, 65.0, 0.0, 80.0, 15.0, 80.0, 43.0, 67.0, 57.0, 27.0, 74.0, 25.0, 77.0, 80.0, 77.0, 80.0, 100.0, 0.0, 100.0, 0.0, 70.0, 13.0, 56.0, 53.0, 39.0, 56.0, 36.0, 56.0, 26.0, 53.0, 23.0, 26.0, 23.0, 23.0, 26.0, 23.0, 34.0, 0.0, 34.0, 0.0, 15.0], x: x, y: y, scale: scale)
    } else if digit == 3 {
        proudContour(path: path, xy: [14.0, 0.0, 64.0, 0.0, 80.0, 16.0, 80.0, 40.0, 71.0, 49.0, 80.0, 59.0, 80.0, 84.0, 64.0, 100.0, 14.0, 100.0, 0.0, 86.0, 0.0, 67.0, 23.0, 67.0, 23.0, 74.0, 26.0, 77.0, 53.0, 77.0, 56.0, 74.0, 56.0, 62.0, 53.0, 59.0, 30.0, 59.0, 30.0, 40.0, 53.0, 40.0, 56.0, 37.0, 56.0, 26.0, 53.0, 23.0, 26.0, 23.0, 23.0, 26.0, 23.0, 33.0, 0.0, 33.0, 0.0, 14.0], x: x, y: y, scale: scale)
    } else if digit == 4 {
        proudContour(path: path, xy: [45.0, 0.0, 73.0, 0.0, 73.0, 59.0, 80.0, 59.0, 80.0, 81.0, 73.0, 81.0, 73.0, 100.0, 49.0, 100.0, 49.0, 81.0, 0.0, 81.0, 0.0, 59.0], x: x, y: y, scale: scale)
        proudContour(path: path, xy: [49.0, 31.0, 28.0, 59.0, 49.0, 59.0], x: x, y: y, scale: scale)
    } else if digit == 5 {
        proudContour(path: path, xy: [3.0, 0.0, 79.0, 0.0, 79.0, 23.0, 26.0, 23.0, 25.0, 37.0, 64.0, 37.0, 80.0, 53.0, 80.0, 84.0, 64.0, 100.0, 16.0, 100.0, 0.0, 84.0, 0.0, 68.0, 24.0, 68.0, 24.0, 74.0, 27.0, 77.0, 53.0, 77.0, 56.0, 74.0, 56.0, 62.0, 53.0, 59.0, 0.0, 59.0], x: x, y: y, scale: scale)
    } else if digit == 6 {
        proudContour(path: path, xy: [16.0, 0.0, 65.0, 0.0, 80.0, 15.0, 80.0, 31.0, 56.0, 31.0, 56.0, 26.0, 53.0, 23.0, 27.0, 23.0, 24.0, 26.0, 24.0, 37.0, 64.0, 37.0, 80.0, 53.0, 80.0, 84.0, 64.0, 100.0, 16.0, 100.0, 0.0, 84.0, 0.0, 16.0], x: x, y: y, scale: scale)
        proudContour(path: path, xy: [27.0, 58.0, 24.0, 61.0, 24.0, 74.0, 27.0, 77.0, 53.0, 77.0, 56.0, 74.0, 56.0, 61.0, 53.0, 58.0], x: x, y: y, scale: scale)
    } else if digit == 7 {
        proudContour(path: path, xy: [0.0, 0.0, 80.0, 0.0, 80.0, 23.0, 45.0, 100.0, 17.0, 100.0, 53.0, 23.0, 0.0, 23.0], x: x, y: y, scale: scale)
    } else if digit == 8 {
        proudContour(path: path, xy: [16.0, 0.0, 64.0, 0.0, 79.0, 15.0, 79.0, 38.0, 69.0, 49.0, 80.0, 60.0, 80.0, 84.0, 64.0, 100.0, 16.0, 100.0, 0.0, 84.0, 0.0, 60.0, 11.0, 49.0, 1.0, 38.0, 1.0, 15.0], x: x, y: y, scale: scale)
        proudContour(path: path, xy: [27.0, 21.0, 24.0, 24.0, 24.0, 35.0, 27.0, 38.0, 53.0, 38.0, 56.0, 35.0, 56.0, 24.0, 53.0, 21.0], x: x, y: y, scale: scale)
        proudContour(path: path, xy: [27.0, 60.0, 24.0, 63.0, 24.0, 76.0, 27.0, 79.0, 53.0, 79.0, 56.0, 76.0, 56.0, 63.0, 53.0, 60.0], x: x, y: y, scale: scale)
    } else {
        proudContour(path: path, xy: [16.0, 0.0, 64.0, 0.0, 80.0, 16.0, 80.0, 84.0, 64.0, 100.0, 15.0, 100.0, 0.0, 85.0, 0.0, 69.0, 24.0, 69.0, 24.0, 74.0, 27.0, 77.0, 53.0, 77.0, 56.0, 74.0, 56.0, 63.0, 16.0, 63.0, 0.0, 47.0, 0.0, 16.0], x: x, y: y, scale: scale)
        proudContour(path: path, xy: [27.0, 23.0, 24.0, 26.0, 24.0, 39.0, 27.0, 42.0, 53.0, 42.0, 56.0, 39.0, 56.0, 26.0, 53.0, 23.0], x: x, y: y, scale: scale)
    }
    if outline > 0.2 {
        canvas.strokePath(path: path, color: rgba(0.0, 0.0, 0.0), lineWidth: outline, cap: DashLineCap.butt, join: DashLineJoin.bevel, dash: nil)
    }
    canvas.fillPath(path: path, color: ink)
}

private func proudSpeed(canvas: DashCanvas, speed: Int, x: Double, y: Double, height: Double, outline: Double, ink: DashColor) {
    let count = strLen("\(speed)")
    let scale = height / 100.0
    let advance = 91.0 * scale
    let first = x - (95.0 * scale + toDouble(count - 1) * advance) * 0.5
    var remaining = speed
    for i in 0..<count {
        proudDigit(canvas: canvas, digit: remaining % 10, x: first + toDouble(count - i - 1) * advance, y: y - height * 0.5, scale: scale, outline: outline, ink: ink)
        remaining = remaining / 10
    }
}

// Nitro pulses follow the ribbon's diagonal. They are painted before the hero and deck foreground.
private func proudRushRibbon(canvas: DashCanvas, flag: DashRect, slot: DashRect, mix: Double, phase: Double) {
    let expand = smoothstep(dClamp((mix - 0.13) / 0.84, 0.0, 1.0))
    let width = flag.width + slot.width * 0.17 * expand
    let height = flag.height + slot.height * 0.11 * expand
    let ribbon = DashRect(x: flag.maxX - width, y: flag.y, width: width, height: height)
    let lean = dMin(width * 0.53, height * 0.54)

    canvas.save()
    canvas.clipRect(rect: DashRect(x: slot.x, y: flag.y, width: slot.width, height: height))
    proudRainbow(canvas: canvas, r: ribbon, lean: lean)
    let bandW = (width - lean) / 6.0
    for i in 0..<6 {
        let index = toDouble(i)
        let travel = dRem(phase + index * 0.19, 1.0)
        let tail = smoothstep(dClamp(travel * 4.0, 0.0, 1.0)) * smoothstep(dClamp((1.0 - travel) * 5.0, 0.0, 1.0))
        let length = height * 0.32 * expand * tail
        let y = flag.y + height * (0.84 - travel * 0.76)
        let x = ribbon.x + lean * (1.0 - (y - flag.y) / height) - (5.0 + index * 3.2) * expand
        let cut = length * lean / height
        let streak = DashRect(x: x, y: y - length, width: cut + bandW * 0.13 * expand, height: length)
        proudCut(canvas: canvas, r: streak, leftCut: cut, rightCut: cut, ink: proudStripe(i))
    }
    canvas.restore()
}

private func proudHero(canvas: DashCanvas, stage: ResponsiveStage, ctx: DashThemeContext, pal: DashThemePalette) {
    let r = stage.upperHeroSlot.rect
    let m = ctx.metrics
    let narrow = r.width < r.height * 2.04
    let speed = iMax(0, roundInt(ctx.s.speedKmh))
    let flagW = dMin(r.width * (narrow ? 0.51 : 0.46), r.height * 1.28)
    let flagX = r.maxX - flagW
    let flagY = r.y + r.height * 0.075
    let run = r.maxY - flagY + stage.midLoadSlot.rect.height * 0.26
    let flag = DashRect(x: flagX, y: flagY, width: flagW, height: run)
    let rush = ctx.fx.nitroMix
    if rush > 0.13 {
        let phase = ctx.fx.warpPhase
        proudRushRibbon(canvas: canvas, flag: flag, slot: r, mix: rush, phase: phase)
    } else {
        proudRainbow(canvas: canvas, r: flag, lean: dMin(flagW * 0.53, run * 0.54))
    }

    let numberX = r.x + r.width * (narrow ? 0.025 : 0.195)
    let numberW = flagX + flagW * 0.39 - numberX
    let digits = toDouble(iMax(2, strLen("\(speed)")))
    let size = dMin(r.height * (narrow ? 0.67 : 0.75), numberW / (digits * 0.91 + 0.12))
    let cy = r.y + r.height * (narrow ? 0.36 : 0.47)
    let unitSize = dMin(mSp(m, 25.0), r.height * 0.115)
    let unitY = r.y + r.height * (narrow ? 0.75 : 0.903)
    let unitW = unitSize * 4.65
    let unitRight = flag.minX + flagW * 0.59
    let unit = DashRect(x: unitRight - unitW, y: unitY - unitSize * 0.70, width: unitW, height: unitSize * 1.40)
    proudCut(canvas: canvas, r: unit, leftCut: 0.0, rightCut: unitSize * 0.70, ink: pal.bgPrimary)
    proudSpeed(canvas: canvas, speed: speed, x: numberX + numberW * 0.50, y: cy, height: size, outline: mPx(m, 10.0) * smoothstep(dClamp((rush - 0.13) / 0.47, 0.0, 1.0)), ink: pal.textPrimary)
    canvas.drawText(text: "km/h", x: unit.maxX - unitSize * 0.82, y: unitY, size: unitSize, weight: DashFontWeight.bold, color: pal.textPrimary, align: DashTextAlign.right, skew: 0.12)

    let edge = dMax(stage.upperFreeRect.x, r.x - mWx(m, 18.0))
    let brandX = narrow ? r.x + mWx(m, 12.0) : r.x + r.width * 0.016
    let brandY = r.y + r.height * (narrow ? 0.84 : 0.20)
    let brandSize = narrow ? dMin(mSp(m, 19.0), r.width * 0.055) : dMin(mSp(m, 24.0), r.width * 0.043)
    let wedgeX = narrow ? r.x : edge
    let ignition = smoothstep(dClamp(rush / 0.71, 0.0, 1.0))
    let baseWedgeW = dMin(brandX - wedgeX - 1.0, brandSize * 0.90)
    let wedgeW = dMin(brandX - wedgeX - 1.0, brandSize * (0.90 + ignition * 0.17))
    let wedge = DashRect(x: wedgeX, y: brandY - brandSize * (0.36 + 0.17 * ignition), width: wedgeW, height: brandSize * (1.48 + 0.73 * ignition))
    let navBox = stage.navSlot.rect
    let navRight = navBox.x + navBox.width * stage.navMixEase
    if ignition > 0.0 && stage.navSlot.isVisible && stage.navDockedLeft && wedge.minX < navRight && wedge.maxX > navBox.minX {
        // Preserve the approved stationary wedge inside the overlap; clip only the ignition extension.
        let baseWedge = DashRect(x: wedgeX, y: brandY - brandSize * 0.36, width: baseWedgeW, height: brandSize * 1.48)
        proudCut(canvas: canvas, r: baseWedge, leftCut: 0.0, rightCut: baseWedgeW, ink: pal.accentSecondary)
        if wedge.maxX > navRight {
            canvas.save()
            canvas.clipRect(rect: DashRect(x: navRight, y: wedge.y, width: wedge.maxX - navRight, height: wedge.height))
            proudCut(canvas: canvas, r: wedge, leftCut: 0.0, rightCut: wedgeW, ink: pal.accentSecondary)
            canvas.restore()
        }
    } else {
        proudCut(canvas: canvas, r: wedge, leftCut: 0.0, rightCut: wedgeW, ink: pal.accentSecondary)
    }
    if narrow {
        canvas.drawText(text: "OUT & PROUD", x: brandX, y: brandY, size: brandSize, weight: DashFontWeight.heavy, color: pal.textPrimary, align: DashTextAlign.left, skew: 0.12)
        proudCut(canvas: canvas, r: DashRect(x: brandX, y: brandY + brandSize * 0.64, width: brandSize * 5.9, height: brandSize * 0.20), leftCut: 0.0, rightCut: brandSize * 0.34, ink: pal.accentSecondary)
        let gearH = r.height * 0.155
        proudGear(canvas: canvas, r: DashRect(x: flag.x + flagW * 0.72 - gearH, y: brandY - gearH * 0.28, width: gearH * 2.0, height: gearH), ctx: ctx, pal: pal)
    } else {
        canvas.drawText(text: "OUT &", x: brandX, y: brandY, size: brandSize, weight: DashFontWeight.heavy, color: pal.textPrimary, align: DashTextAlign.left, skew: 0.12)
        canvas.drawText(text: "PROUD", x: brandX, y: brandY + brandSize * 1.10, size: brandSize, weight: DashFontWeight.heavy, color: pal.textPrimary, align: DashTextAlign.left, skew: 0.12)
        proudCut(canvas: canvas, r: DashRect(x: brandX, y: brandY + brandSize * 1.88, width: brandSize * 4.20, height: brandSize * 0.25), leftCut: 0.0, rightCut: brandSize * 0.36, ink: pal.accentSecondary)
        let gearH = dMin(r.height * 0.18, r.width * 0.074)
        proudGear(canvas: canvas, r: DashRect(x: r.x, y: r.y + r.height * 0.77, width: gearH * 1.90, height: gearH), ctx: ctx, pal: pal)
    }
}

private func proudMeter(canvas: DashCanvas, r: DashRect, fraction: Double, reverse: Bool, pal: DashThemePalette) {
    let lean = dMin(r.height * 13.0 / 42.0, r.width * 0.055)
    let pitch = (r.width - lean) / 12.0
    let active = ceilInt(dClamp(fraction, 0.0, 1.0) * 12.0)
    for i in 0..<12 {
        let lit = reverse ? i >= 12 - active : i < active
        let ink = reverse ? pal.accentRegen : proudStripe(i / 2)
        let cell = DashRect(x: r.x + toDouble(i) * pitch, y: r.y, width: lean + pitch * (24.0 / 28.0), height: r.height)
        proudCut(canvas: canvas, r: cell, leftCut: lean, rightCut: lean, ink: lit ? ink : pal.trackFill)
    }
}

private func proudIcon(canvas: DashCanvas, kind: Int, x: Double, y: Double, size: Double, ink: DashColor) {
    canvas.save()
    canvas.translate(dx: x, dy: y - size * 0.5)
    let u = size / 16.0
    let path = DashPath()
    if kind == 0 {
        // Solid lightning bolt for pack voltage.
        path.moveTo(10.0 * u, 0.5 * u)
        path.lineTo(3.5 * u, 9.0 * u)
        path.lineTo(7.2 * u, 9.0 * u)
        path.lineTo(5.7 * u, 15.5 * u)
        path.lineTo(12.5 * u, 6.5 * u)
        path.lineTo(8.7 * u, 6.5 * u)
        path.close()
        canvas.fillPath(path: path, color: ink)
    } else if kind == 1 {
        // Road edges and dashed centre line for remaining range.
        path.moveTo(1.0 * u, 15.0 * u)
        path.lineTo(5.5 * u, 1.0 * u)
        path.moveTo(10.5 * u, 1.0 * u)
        path.lineTo(15.0 * u, 15.0 * u)
        for i in 0..<3 {
            let top = (1.0 + 4.8 * toDouble(i)) * u
            path.moveTo(8.0 * u, top)
            path.lineTo(8.0 * u, top + 2.7 * u)
        }
    } else if kind == 2 {
        // Open tire shoulder with an exclamation mark and tread base.
        path.moveTo(4.0 * u, 2.0 * u)
        path.quadTo(-0.5 * u, 5.0 * u, 2.0 * u, 11.0 * u)
        path.lineTo(4.0 * u, 14.0 * u)
        path.lineTo(12.0 * u, 14.0 * u)
        path.lineTo(14.0 * u, 11.0 * u)
        path.quadTo(16.5 * u, 5.0 * u, 12.0 * u, 2.0 * u)
        path.moveTo(3.0 * u, 15.0 * u)
        path.lineTo(13.0 * u, 15.0 * u)
        path.moveTo(8.0 * u, 3.1 * u)
        path.lineTo(8.0 * u, 8.5 * u)
        canvas.fillCircle(cx: 8.0 * u, cy: 11.0 * u, radius: u, color: ink)
    } else if kind == 3 {
        // A map pin above a winding trip trace.
        path.moveTo(10.0 * u, 10.0 * u)
        path.quadTo(5.8 * u, 5.0 * u, 6.5 * u, 3.0 * u)
        path.quadTo(7.0 * u, 0.5 * u, 10.0 * u, 0.5 * u)
        path.quadTo(13.0 * u, 0.5 * u, 13.5 * u, 3.0 * u)
        path.quadTo(14.2 * u, 5.0 * u, 10.0 * u, 10.0 * u)
        path.close()
        canvas.fillCircle(cx: 10.0 * u, cy: 4.0 * u, radius: 1.25 * u, color: ink)
        path.moveTo(3.0 * u, 6.0 * u)
        path.quadTo(7.0 * u, 8.0 * u, 4.0 * u, 10.0 * u)
        path.quadTo(0.0, 10.0 * u, 1.1 * u, 13.5 * u)
        path.quadTo(1.5 * u, 15.0 * u, 4.0 * u, 15.0 * u)
        path.lineTo(12.5 * u, 15.0 * u)
        path.quadTo(16.5 * u, 15.0 * u, 14.5 * u, 11.6 * u)
    } else {
        // Analogue clock with four hour ticks.
        path.addRoundedRect(DashRect(x: u, y: u, width: 14.0 * u, height: 14.0 * u), 7.0 * u)
        path.moveTo(8.0 * u, u)
        path.lineTo(8.0 * u, 2.8 * u)
        path.moveTo(8.0 * u, 13.2 * u)
        path.lineTo(8.0 * u, 15.0 * u)
        path.moveTo(u, 8.0 * u)
        path.lineTo(2.8 * u, 8.0 * u)
        path.moveTo(13.2 * u, 8.0 * u)
        path.lineTo(15.0 * u, 8.0 * u)
        path.moveTo(8.0 * u, 4.5 * u)
        path.lineTo(8.0 * u, 8.0 * u)
        path.lineTo(10.1 * u, 9.2 * u)
    }
    if kind != 0 {
        canvas.strokePath(path: path, color: ink, lineWidth: dMax(1.0, size * 0.082), cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    }
    canvas.restore()
}

private func proudBattery(canvas: DashCanvas, r: DashRect, ctx: DashThemeContext, pal: DashThemePalette) {
    let m = ctx.metrics
    let besideKeepout = ctx.screen.floatingAnchor == KeepoutAnchor.bottomRight
    if let pct = ctx.battery.percent {
        let h = r.height * 0.62
        let plate = DashRect(x: r.x, y: r.y, width: r.width, height: h)
        let cut = dMin(h * 0.48, r.width * 0.14)
        proudCut(canvas: canvas, r: plate, leftCut: cut, rightCut: cut, ink: pal.textPrimary)
        let iconW = dMin(r.width * 0.25, h * 0.98)
        let iconH = iconW * 0.54
        let iconX = r.x + cut * 0.76 + r.width * 0.064
        let icon = DashRect(x: iconX, y: plate.midY - iconH * 0.50, width: iconW, height: iconH)
        let line = dMax(1.3, iconH * 0.14)
        let shell = DashPath()
        shell.addRoundedRect(icon, line * 1.25)
        canvas.strokePath(path: shell, color: pal.bgPrimary, lineWidth: line, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
        let terminal = DashPath()
        terminal.addRoundedRect(DashRect(x: icon.maxX, y: icon.midY - iconH * 0.20, width: line * 1.45, height: iconH * 0.40), line * 0.65)
        canvas.fillPath(path: terminal, color: pal.bgPrimary)
        let fill = icon.insetBy(dx: line * 1.35, dy: line * 1.35)
        let charge = DashPath()
        charge.addRoundedRect(DashRect(x: fill.x, y: fill.y, width: fill.width * toDouble(pct) / 100.0, height: fill.height), line * 0.36)
        if pct > 0 {
            canvas.fillPath(path: charge, color: proudStripe(3))
        }
        let valueX = icon.maxX + iconW * 0.26
        let value = ctx.battery.percentText
        let fitWidth = r.maxX - cut * 0.96 - valueX - mWx(m, besideKeepout ? 10.0 : 4.0)
        // Reserve room for wide trailing `%` and optional `~` / 3-digit values against the slanted right edge.
        let fitted = dMin(h * 0.80, fitWidth / (0.78 * toDouble(strLen(value)) + 0.22))
        canvas.drawText(text: value, x: valueX, y: plate.midY, size: fitted, weight: DashFontWeight.heavy, color: pal.bgPrimary, align: DashTextAlign.left, monoDigits: true, skew: 0.13)
    }
    let detailY = ctx.battery.percent != nil ? r.y + r.height * 0.85 : r.midY
    let both = ctx.battery.voltageText != nil
    let detailW = both ? r.width * 0.435 : r.width * 0.92
    let iconSize = mSp(m, 16.0)
    if both {
        proudSlash(canvas: canvas, x: r.midX, y: detailY, height: iconSize * 1.20, m: m, ink: pal.textPrimary)
    }
    let iconGap = iconSize * 1.22
    if let voltage = ctx.battery.voltageText {
        let x = r.x + r.width * 0.045
        let size = dMin(mSp(m, 22.0), (detailW - iconGap) / (0.65 * toDouble(strLen(voltage))))
        proudIcon(canvas: canvas, kind: 0, x: x, y: detailY, size: iconSize, ink: pal.textPrimary)
        canvas.drawText(text: voltage, x: x + iconGap, y: detailY, size: size, weight: DashFontWeight.bold, color: pal.textPrimary, align: DashTextAlign.left, monoDigits: true)
    }
    let metric = resolveMetricSlot(blePrimary: MetricKind.vehicleRange, gpsFallback: MetricKind.avgSpeed, ctx: ctx, pal: pal)
    var value = metric.value
    if metric.kind == MetricKind.avgSpeed || metric.isPlaceholder {
        value = "\(metric.label) \(value)"
    }
    if metric.unit != "" {
        value = "\(value) \(metric.unit)"
    }
    let x = both ? r.midX + r.width * 0.055 : r.x + r.width * 0.045
    let size = dMin(mSp(m, 22.0), (detailW - iconGap) / (0.64 * toDouble(strLen(value))))
    let fitted = besideKeepout ? dMin(size, (detailW - iconGap - mWx(m, 12.0)) / (0.73 * toDouble(strLen(value)))) : size
    proudIcon(canvas: canvas, kind: 1, x: x, y: detailY, size: iconSize, ink: pal.textPrimary)
    canvas.drawText(text: value, x: x + iconGap, y: detailY, size: fitted, weight: DashFontWeight.bold, color: pal.textPrimary, align: DashTextAlign.left, monoDigits: true)
}

private func proudLoad(canvas: DashCanvas, r: DashRect, ctx: DashThemeContext, pal: DashThemePalette) {
    let s = ctx.s
    let m = ctx.metrics
    let batteryW = r.width * 0.39
    let phone = s.telemetrySource == TelemetrySource.gpsIMU && !ctx.signals.hasBLEMode
    let reverse = (s.vehiclePowerWatts ?? s.longitudinalG) < 0.0
    var label = "实时功率"
    var value = "—"
    var unit = ""
    if let watts = s.vehiclePowerWatts {
        label = watts < 0.0 ? "动能回收" : "实时功率"
        value = "\(roundInt(watts))"
        unit = "W"
    } else if phone {
        label = "纵向加速度"
        value = fmtSigned2(s.longitudinalG)
        unit = "G"
    }
    let valueW = r.width * 0.258
    let unitSize = dMin(r.height * 0.25, mSp(m, 25.0))
    let size = dMin(dMin(mSp(m, 57.0), r.height * 0.52), (valueW - unitSize * 1.5) / (0.67 * toDouble(strLen(value)) + 0.09))
    let cy = r.y + r.height * 0.60
    let ink = reverse && unit != "" ? pal.accentRegen : pal.textPrimary
    canvas.drawText(text: label, x: r.x, y: r.y + r.height * 0.29, size: mSp(m, 16.0), weight: DashFontWeight.bold, color: pal.textSecondary, align: DashTextAlign.left)
    canvas.drawText(text: value, x: r.x, y: cy, size: size, weight: DashFontWeight.heavy, color: ink, align: DashTextAlign.left, monoDigits: true, skew: 0.12)
    if unit != "" {
        let unitX = r.x + size * (0.70 * toDouble(strLen(value)) + 0.08)
        canvas.drawText(text: unit, x: unitX, y: cy + size * 0.20, size: unitSize, weight: DashFontWeight.bold, color: ink, align: DashTextAlign.left)
        let x = r.x + valueW + r.width * 0.012
        let end = r.maxX - batteryW - r.width * 0.039
        let fraction = reverse ? ctx.fx.loadRegenFrac : ctx.fx.loadOutFrac
        proudMeter(canvas: canvas, r: DashRect(x: x, y: cy - r.height * 0.165, width: end - x, height: r.height * 0.33), fraction: fraction, reverse: reverse, pal: pal)
    }
    proudBattery(canvas: canvas, r: DashRect(x: r.maxX - batteryW, y: r.y, width: batteryW, height: r.height), ctx: ctx, pal: pal)
}

private func proudSlash(canvas: DashCanvas, x: Double, y: Double, height: Double, m: DashScaleMetrics, ink: DashColor) {
    let lean = height * 0.15
    canvas.drawLine(x1: x - lean, y1: y + height * 0.50, x2: x + lean, y2: y - height * 0.50, color: ink, width: mLine(m, 1.5), cap: DashLineCap.butt)
}

private func proudFooterValue(canvas: DashCanvas, r: DashRect, label: String, value: String, icon: Int, m: DashScaleMetrics, pal: DashThemePalette) {
    let iconSize = dMin(mSp(m, 29.0), r.width * 0.26)
    let x = r.x + iconSize * 1.24
    let centered = label == ""
    proudIcon(canvas: canvas, kind: icon, x: r.x, y: r.y + r.height * 0.52, size: iconSize, ink: pal.textPrimary)
    if !centered {
        canvas.drawText(text: label, x: x, y: r.y + r.height * 0.32, size: mSp(m, 13.0), weight: DashFontWeight.bold, color: pal.textPrimary, align: DashTextAlign.left, skew: 0.09)
    }
    let size = dMin(mSp(m, centered ? 33.0 : 27.0), (r.maxX - x) / (0.67 * toDouble(strLen(value)) + 0.12))
    let y = r.y + r.height * (centered ? 0.54 : 0.72)
    canvas.drawText(text: value, x: x, y: y, size: size, weight: DashFontWeight.heavy, color: pal.textPrimary, align: DashTextAlign.left, monoDigits: true, skew: 0.12)
}

private func proudFooter(canvas: DashCanvas, stage: ResponsiveStage, ctx: DashThemeContext, pal: DashThemePalette) {
    let m = ctx.metrics
    let work = stage.workRect
    let left = stage.lowerLeftSlot.rect
    let right = stage.lowerRightSlot.rect
    let edge = ctx.screen.floatingAnchor == KeepoutAnchor.bottomRight ? right.maxX : work.maxX
    let bandH = dMin(ctx.screen.height * 0.043, (work.maxY - left.y) * 0.23)
    let pinkW = (edge - left.x) * 0.095
    let gap = mWx(m, 9.0)
    let bandY = work.maxY - bandH
    proudCut(canvas: canvas, r: DashRect(x: left.x, y: bandY, width: pinkW, height: bandH), leftCut: bandH * 0.90, rightCut: bandH * 0.90, ink: pal.accentSecondary)
    let bandX = left.x + pinkW
    proudRainbow(canvas: canvas, r: DashRect(x: bandX, y: bandY, width: edge - bandX, height: bandH), lean: bandH * 0.75)
    let railH = mLine(m, 2.6)
    proudCut(canvas: canvas, r: DashRect(x: bandX + gap, y: bandY - railH * 2.1, width: edge - bandX - gap, height: railH), leftCut: railH * 1.4, rightCut: 0.0, ink: pal.textPrimary)
    let r = DashRect(x: left.x, y: left.y, width: right.maxX - left.x, height: bandY - left.y - mHy(m, 8.0))
    let tires = hasPriorityTirePressure(ctx)
    let tireW = tires ? r.width * 0.55 : 0.0
    if tires {
        let iconSize = dMin(mSp(m, 29.0), tireW * 0.080)
        let iconGap = iconSize * 1.20
        let rearX = r.x + tireW * 0.50
        let wheelRect = DashRect(x: r.x + iconGap, y: r.y + r.height * 0.45, width: tireW - gap, height: r.height * 0.55)
        let labelSize = mSp(m, 13.0)
        let labelY = r.y + r.height * 0.31
        let iconY = r.y + r.height * 0.54
        proudIcon(canvas: canvas, kind: 2, x: r.x, y: iconY, size: iconSize, ink: pal.textPrimary)
        proudIcon(canvas: canvas, kind: 2, x: rearX, y: iconY, size: iconSize, ink: pal.textPrimary)
        canvas.drawText(text: "前轮", x: wheelRect.x, y: labelY, size: labelSize, weight: DashFontWeight.bold, color: pal.textPrimary, align: DashTextAlign.left, skew: 0.09)
        canvas.drawText(text: "后轮", x: rearX + iconGap, y: labelY, size: labelSize, weight: DashFontWeight.bold, color: pal.textPrimary, align: DashTextAlign.left, skew: 0.09)
        // Leave the shared TPMS widget in charge of both readings and their warning colours.
        drawTirePressureWidget(canvas: canvas, rect: wheelRect, ctx: ctx, pal: pal, showFrame: false)
        proudSlash(canvas: canvas, x: rearX - gap * 0.95, y: iconY, height: r.height * 0.64, m: m, ink: pal.textPrimary)
        proudSlash(canvas: canvas, x: r.x + tireW - gap * 0.62, y: iconY, height: r.height * 0.64, m: m, ink: pal.textPrimary)
    }
    let tripW = (r.width - tireW) * 0.52
    let trip = DashRect(x: r.x + tireW + gap, y: r.y, width: tripW - gap * 2.0, height: r.height)
    let clock = DashRect(x: r.x + tireW + tripW + gap, y: r.y, width: r.width - tireW - tripW - gap, height: r.height)
    proudSlash(canvas: canvas, x: clock.x - gap, y: r.y + r.height * 0.54, height: r.height * 0.64, m: m, ink: pal.textPrimary)
    proudFooterValue(canvas: canvas, r: trip, label: "单次里程", value: "\(fmt1(ctx.s.displayedTripDistanceKm)) km", icon: 3, m: m, pal: pal)
    proudFooterValue(canvas: canvas, r: clock, label: "", value: snapshotClockText(ctx.s), icon: 4, m: m, pal: pal)
}

public func drawOutProudTheme(
    canvas: DashCanvas,
    powerFX: PowerFXState,
    reactiveFX: ReactiveThemeState,
    s: TelemetrySnapshot
) {
    let ctx = beginReactiveThemeFrame(themeKey: "outproud", canvas: canvas, state: reactiveFX, powerFX: powerFX, s: s)
    let stage = resolveResponsiveStage(ctx: ctx, policy: UpperLayoutPolicy.expandHeroWhenNoNav)
    let m = ctx.metrics
    let pal = DashThemePalette(
        isDark: true, bgPrimary: rgba(0.0, 0.0, 0.0), surfaceFill: rgba(0.0, 0.0, 0.0),
        surfaceStroke: rgba(74.0, 74.0, 74.0), trackFill: rgba(40.0, 40.0, 40.0),
        textPrimary: rgba(248.0, 244.0, 232.0), textSecondary: rgba(188.0, 188.0, 188.0),
        textMuted: rgba(153.0, 153.0, 153.0), accentPrimary: proudStripe(3),
        accentSecondary: rgba(255.0, 67.0, 153.0), accentWarn: rgba(255.0, 183.0, 50.0),
        accentDanger: rgba(255.0, 70.0, 65.0), accentRegen: rgba(89.0, 226.0, 228.0)
    )
    canvas.fillRect(rect: DashRect(x: 0.0, y: 0.0, width: ctx.screen.width, height: ctx.screen.height), color: pal.bgPrimary)
    canvas.save()
    canvas.clipOutKeepouts()
    if stage.navSlot.isVisible {
        let box = stage.navSlot.rect
        let visibleW = box.width * stage.navMixEase
        let x = stage.navDockedLeft ? box.x : box.maxX - visibleW
        canvas.save()
        canvas.clipRect(rect: DashRect(x: x, y: box.y, width: visibleW, height: box.height))
        drawNavViewportWidget(canvas: canvas, slot: stage.navSlot, slideOffsetX: stage.navSlideOffsetX, ctx: ctx, pal: pal, frameStyle: NavFrameStyle.seamlessVignette)
        canvas.restore()
    }
    proudHero(canvas: canvas, stage: stage, ctx: ctx, pal: pal)
    let mid = stage.midLoadSlot.rect
    let rush = smoothstep(dClamp(ctx.fx.nitroMix / 0.71, 0.0, 1.0))
    let ruleH = mLine(m, 3.6 + 1.1 * rush)
    let deckTop = mid.y + mid.height * 0.16
    let deckBottom = mid.maxY
    let corner = mid.x + mid.width * 0.609
    let inset = dMin(mid.height * 0.35, mid.width * 0.060)
    // The upper stripe disappears behind the black panel; the white edge follows its front face.
    canvas.fillRect(rect: DashRect(x: stage.workRect.x, y: deckTop, width: stage.workRect.width, height: deckBottom - deckTop), color: pal.bgPrimary)
    let outline = DashPath()
    outline.moveTo(mid.x + mWx(m, 20.0), deckTop)
    outline.lineTo(corner, deckTop)
    outline.lineTo(corner - inset, deckBottom)
    outline.lineTo(mid.x, deckBottom)
    canvas.strokePath(path: outline, color: pal.textPrimary, lineWidth: ruleH, cap: DashLineCap.butt, join: DashLineJoin.bevel, dash: nil)
    proudCut(canvas: canvas, r: DashRect(x: corner - inset + mWx(m, 5.0), y: deckBottom - ruleH * 0.5, width: mid.maxX - corner + inset - mWx(m, 5.0), height: ruleH), leftCut: ruleH * 1.80, rightCut: 0.0, ink: pal.textPrimary)
    let accentW = mWx(m, 20.0)
    let accentH = mid.height * 0.31
    proudCut(canvas: canvas, r: DashRect(x: mid.maxX - accentW, y: deckBottom - accentH + ruleH * 0.5, width: accentW, height: accentH), leftCut: accentW * 0.72, rightCut: accentW * 0.72, ink: pal.accentSecondary)
    let slashW = mWx(m, 26.0 + 71.0 * rush)
    proudCut(canvas: canvas, r: DashRect(x: mid.x + mWx(m, 65.0), y: deckTop - ruleH * 0.5, width: slashW, height: ruleH), leftCut: ruleH, rightCut: ruleH, ink: pal.accentSecondary)
    proudLoad(canvas: canvas, r: mid, ctx: ctx, pal: pal)
    proudFooter(canvas: canvas, stage: stage, ctx: ctx, pal: pal)
    canvas.restore()
}

// CHROMATIC RUSH draws only in the narrow gap below the upper edge, above the hero contents.
public func drawChromaticRush(canvas: DashCanvas, ctx: NitroEffectContext) {
    let mix = dClamp(ctx.fx.activeMix, 0.0, 1.0)
    guard mix > 0.006 else { return }
    let sp = ctx.screen
    let m = ctx.metrics
    let on = ctx.s.nitro.isEnabled && ctx.s.nitro.isActive
    let elapsed = on ? dMin(ctx.fx.entryElapsed, ctx.fx.effectTime) : ctx.fx.effectTime
    let fired = ctx.fx.didSnap && on
    let ignition = fired ? 1.0 : smoothstep(dClamp(elapsed / 0.15, 0.0, 1.0))
    let burst = fired ? 1.0 : smoothstep(dClamp((elapsed - 0.08) / 0.37, 0.0, 1.0))
    let navMix = smoothstep(dClamp(ctx.reactiveFX.navMix, 0.0, 1.0))
    var left = sp.leftInset
    var right = sp.width - sp.rightInset
    if sp.id == "zeeho_6.2inch" {
        // The shared renderer places the base theme in a centred, top-cropped viewport on this model.
        let scale = dMin(sp.width / DASH_WIDTH, sp.height / (DASH_HEIGHT - NINEBOT_TOP_BAR.height))
        let side = (sp.width - DASH_WIDTH * scale) * 0.5
        left = dMax(left, side)
        right = dMin(right, sp.width - side)
    }
    if let keepout = sp.floatingKeepout {
        if sp.floatingAnchor == KeepoutAnchor.topRight {
            right = dMin(right, keepout.minX)
        } else if sp.floatingAnchor == KeepoutAnchor.topLeft {
            left = dMax(left, keepout.maxX)
        }
    }
    let available = right - left
    let margin = mWx(m, 22.0)
    // Reserve more than the native map's width on its docked side as it appears.
    let navReserve = available * 0.49 * navMix
    if sp.floatingAnchor == KeepoutAnchor.topLeft {
        right -= navReserve
    } else {
        left += navReserve
    }
    let h = mHy(m, 5.0) * mix
    let y = sp.topInset + mHy(m, 5.0)
    let span = right - left - margin * 2.0
    guard span > mWx(m, 75.0) else { return }
    let deck = DashRect(x: left + margin, y: y, width: span, height: h)
    let pink = rgba(255.0, 67.0, 153.0)
    let kick = mix * ignition
    canvas.save()
    canvas.clipOutKeepouts()
    canvas.clipRect(rect: deck)
    let lead = deck.width * 0.22 * kick
    if lead > h {
        proudCut(canvas: canvas, r: DashRect(x: deck.x, y: y, width: lead, height: h), leftCut: 0.0, rightCut: h * 0.58, ink: pink)
    }
    let trackW = deck.width * 0.70
    let pitch = trackW / 6.0
    let sweep = dRem(ctx.fx.effectTime * 0.86, 1.0)
    for i in 0..<6 {
        let local = dRem(sweep + toDouble(i) * 0.26, 1.0)
        let gate = smoothstep(dClamp(local * 5.0, 0.0, 1.0)) * smoothstep(dClamp((1.0 - local) * 5.0, 0.0, 1.0))
        let width = pitch * (0.55 + 0.25 * gate) * mix * burst
        let x = deck.maxX - trackW + pitch * toDouble(i) + pitch * 0.16 * local
        if width > h {
            proudCut(canvas: canvas, r: DashRect(x: x, y: y, width: width, height: h), leftCut: h * 0.58, rightCut: h * 0.58, ink: proudStripe(i))
        }
    }
    canvas.restore()
}
