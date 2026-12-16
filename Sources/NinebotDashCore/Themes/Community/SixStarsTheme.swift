// Copyright (c) 2026 dowevip
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// @ninebot-theme
// id: sixstars
// swiftCase: sixStars
// kotlinCase: SIX_STARS
// tier: community
// order: 1180
// name: 六星通缉 SIX STARS
// shortTag: 落日街头
// subtitle: 迈阿密落日 · 游戏 HUD · 六星通缉
// description: 致敬《GTA VI》的游戏风格仪表主题。融合迈阿密落日、复古漫画人物、六星通缉标识、游戏 HUD 图标及自定义小地图导航。专属 SIX STAR MODE 氮气特效带来六星激活、日夜场景切换及动态加速效果，让骑行更具游戏沉浸感。
// author: dowevip
// authorUrl: https://github.com/dowevip
// appearance: dark
// brands: all
// screens: all
// tags: racing, navigation
// entry: drawSixStarsTheme
// nitroEntry: drawSixStarMode
// nitroOpaqueTakeover: false
// reactive: true
// navigation: true
// mapBackdrop: true
// continuousDynamic: false
// usesGear: true

private func sixCream() -> DashColor {
    return rgba(249.0, 237.0, 212.0)
}

private func sixText(canvas: DashCanvas, text: String, x: Double, y: Double, size: Double, span: Double, color: DashColor) {
    let fitted = dMin(size, span / (0.68 * toDouble(iMax(1, strLen(text))) + 0.12))
    canvas.drawText(text: text, x: x, y: y, size: fitted, weight: DashFontWeight.heavy, color: color, align: DashTextAlign.left, monoDigits: true, skew: 0.16)
}

private func sixSlash(canvas: DashCanvas, x: Double, y: Double, length: Double) {
    canvas.drawLine(x1: x + length * 0.38, y1: y, x2: x, y2: y + length, color: rgba(249.0, 237.0, 212.0, 0.64), width: 1.65, cap: DashLineCap.butt)
}

private func sixCell(canvas: DashCanvas, x: Double, y: Double, width: Double, height: Double, lean: Double, fraction: Double, ink: DashColor, empty: DashColor) {
    let cell = DashPath()
    cell.moveTo(x + lean, y)
    cell.lineTo(x + lean + width, y)
    cell.lineTo(x + width, y + height)
    cell.lineTo(x, y + height)
    cell.close()
    canvas.fillPath(path: cell, color: empty)
    if fraction > 0.0 {
        let active = DashPath()
        active.moveTo(x + lean, y)
        active.lineTo(x + lean + width * fraction, y)
        active.lineTo(x + width * fraction, y + height)
        active.lineTo(x, y + height)
        active.close()
        canvas.fillPath(path: active, color: ink)
    }
}

private func sixSpeed(canvas: DashCanvas, kmh: Double) {
    let speed = iMax(0, roundInt(kmh))
    let count = strLen("\(speed)")
    let naturalWidth = 222.0 + 188.0 * toDouble(count - 1)
    let availableWidth = count > 2 ? 392.0 : 410.0
    let scale = dMin(1.0, availableWidth / naturalWidth)
    let start = 440.0 - naturalWidth * scale * 0.5
    var remaining = speed
    for i in 0..<count {
        canvas.save()
        canvas.translate(dx: start + 188.0 * scale * toDouble(count - i - 1), dy: 440.0 - 163.0 * scale)
        canvas.scale(sx: scale, sy: scale)
        sixDigit(canvas: canvas, digit: remaining % 10)
        canvas.restore()
        remaining = remaining / 10
    }
    sixSpeedTrim(canvas: canvas)
}

private func sixPowerTint(_ index: Int) -> DashColor {
    if index < 2 {
        return rgba(255.0, 57.0, 121.0)
    }
    if index == 2 {
        return rgba(255.0, 66.0, 123.0)
    }
    if index == 3 {
        return rgba(255.0, 84.0, 127.0)
    }
    if index == 4 {
        return rgba(255.0, 127.0, 142.0)
    }
    return rgba(255.0, 156.0, 175.0)
}

private func sixLoad(canvas: DashCanvas, ctx: DashThemeContext, iconAspect: Double) {
    let dark = rgba(75.0, 32.0, 85.0)
    let hasBattery = ctx.battery.percent != nil
    if let percent = ctx.battery.percent {
        sixIconBattery(canvas: canvas, x: 27.0, y: 454.0, size: 40.0, iconAspect: iconAspect)
        sixBatteryOutline(canvas: canvas)
        for i in 0..<6 {
            let cell = dClamp(toDouble(percent) * 0.06 - toDouble(i), 0.0, 1.0)
            sixCell(canvas: canvas, x: 87.0 + 23.0 * toDouble(i), y: 466.0, width: 19.0, height: 20.0, lean: 10.0, fraction: cell, ink: rgba(255.0, 56.0, 120.0), empty: dark)
        }
        sixText(canvas: canvas, text: ctx.battery.percentText, x: 257.0, y: 475.0, size: 38.0, span: 132.0, color: sixCream())
    }

    let phone = ctx.s.telemetrySource == TelemetrySource.gpsIMU && !ctx.signals.hasBLEMode
    var label = ""
    var fraction = 0.0
    var reverse = false
    if let watts = ctx.power.watts {
        label = "\(roundInt(watts)) W"
        reverse = watts < 0.0
        fraction = reverse ? ctx.fx.loadRegenFrac : ctx.fx.loadOutFrac
    } else if phone {
        label = "\(fmtSigned2(ctx.s.longitudinalG)) G"
        reverse = ctx.s.longitudinalG < 0.0
        fraction = dClamp(dAbs(ctx.s.longitudinalG) / 0.7, 0.0, 1.0)
    }
    guard label != "" else { return }

    if hasBattery {
        sixSlash(canvas: canvas, x: 392.0, y: 464.0, length: 28.0)
    }
    let x = hasBattery ? 446.0 : 237.0
    let barX = hasBattery ? 648.0 : 494.0
    let originalX: [Double] = [648.0, 686.0, 723.0, 757.0, 789.0, 826.0, 864.0]
    let originalWidth: [Double] = [34.0, 33.0, 32.0, 31.0, 33.0, 33.0, 34.0]
    let regen = rgba(191.0, 157.0, 255.0)
    if ctx.power.watts == nil && phone {
        sixIconAcceleration(canvas: canvas, x: x, y: 454.0, size: 39.0, iconAspect: iconAspect)
    } else {
        sixIconPower(canvas: canvas, x: x, y: 454.0, size: 39.0, iconAspect: iconAspect)
    }
    sixText(canvas: canvas, text: label, x: x + 53.0, y: 476.0, size: 38.0, span: barX - x - 63.0, color: reverse ? regen : sixCream())
    for i in 0..<7 {
        let cell = dClamp(fraction * 7.0 - toDouble(i), 0.0, 1.0)
        let segmentX = hasBattery ? originalX[i] : barX + 55.0 * toDouble(i)
        let segmentW = hasBattery ? originalWidth[i] : 52.0
        sixCell(canvas: canvas, x: segmentX, y: 469.3, width: segmentW, height: 21.7, lean: 12.0, fraction: cell, ink: reverse ? regen : sixPowerTint(i), empty: dark)
    }
}

private func sixWheel(canvas: DashCanvas, tag: String, x: Double, pressure: Double?, temperature: Double?, width: Double) {
    guard pressure != nil || temperature != nil else { return }
    let p = pressure ?? 2.4
    let t = temperature ?? 25.0
    // Match the shared TPMS widget's alert thresholds. Its severity helper is private.
    let danger = p < 1.55 || p > 3.35 || t >= 62.0
    let warn = p < 1.85 || p > 3.10 || t >= 52.0
    let ink = danger ? rgba(255.0, 95.0, 112.0) : (warn ? rgba(255.0, 177.0, 78.0) : sixCream())
    sixText(canvas: canvas, text: tag, x: x, y: 546.0, size: 16.0, span: 17.0, color: ink)
    if let value = pressure {
        sixText(canvas: canvas, text: fmt1(value), x: x + 17.0, y: 546.0, size: 22.0, span: 48.0, color: ink)
    }
    if let value = temperature {
        let offset = pressure != nil ? 64.0 : 17.0
        sixText(canvas: canvas, text: "\(roundInt(value))°C", x: x + offset, y: 547.0, size: 16.0, span: width - offset, color: ink)
    }
}

private func sixPeakSpeed(canvas: DashCanvas, maxSpeedKmh: Double) {
    guard maxSpeedKmh > 0.0 else { return }
    let text = fmt0(maxSpeedKmh)
    let ink = sixCream()
    sixText(canvas: canvas, text: "本次最高车速", x: 27.0, y: 365.0, size: 21.0, span: 181.0, color: withAlpha(ink, 0.78))
    sixText(canvas: canvas, text: text, x: 27.0, y: 405.0, size: 46.0, span: 105.0, color: ink)
    let unitX = 34.0 + toDouble(strLen(text)) * 30.0
    sixText(canvas: canvas, text: "km/h", x: unitX, y: 410.0, size: 21.0, span: 65.0, color: ink)
}

private func sixFooter(canvas: DashCanvas, ctx: DashThemeContext, iconAspect: Double) {
    let ink = sixCream()
    canvas.drawLine(x1: 17.0, y1: 510.5, x2: 990.0, y2: 510.5, color: ink, width: 1.8, cap: DashLineCap.butt)
    if let voltage = ctx.battery.voltageText {
        sixIconVoltage(canvas: canvas, x: 16.0, y: 529.0, size: 32.0, iconAspect: iconAspect)
        sixText(canvas: canvas, text: voltage, x: 57.0, y: 545.0, size: 27.0, span: 86.0, color: ink)
        sixSlash(canvas: canvas, x: 148.0, y: 531.0, length: 28.0)
    }
    let rangeLabel: String
    let rangeValue: String
    if let range = ctx.s.vehicleRangeKm {
        rangeLabel = "续航"
        rangeValue = "\(fmt1(dMax(0.0, range))) km"
    } else if ctx.signals.hasBLEMode {
        // Like Hyperdrive's main telemetry slot, keep the BLE metric during gaps.
        rangeLabel = "续航"
        rangeValue = "--"
    } else {
        rangeLabel = "均速"
        rangeValue = "\(fmt1(dMax(0.0, ctx.s.avgSpeedKmh))) km/h"
    }
    sixIconRange(canvas: canvas, x: 173.0, y: 529.0, size: 32.0, iconAspect: iconAspect)
    sixText(canvas: canvas, text: rangeLabel, x: 214.0, y: 531.0, size: 15.0, span: 82.0, color: ink)
    sixText(canvas: canvas, text: rangeValue, x: 214.0, y: 551.0, size: 25.0, span: 82.0, color: ink)
    sixSlash(canvas: canvas, x: 296.0, y: 531.0, length: 28.0)
    if ctx.signals.hasVehicleGear {
        sixGearCut(canvas: canvas)
        let gear = ctx.effectiveGear.label
        let gearSize = dMin(35.0, 49.0 / (0.69 * toDouble(iMax(1, strLen(gear)))))
        canvas.drawText(text: gear, x: 354.0, y: 546.0, size: gearSize, weight: DashFontWeight.heavy, color: rgba(27.0, 13.0, 32.0), align: DashTextAlign.center, monoDigits: true, skew: 0.19)
        sixSlash(canvas: canvas, x: 406.0, y: 531.0, length: 28.0)
    }
    let tires = ctx.s.tirePressure
    if tires.hasSamples {
        sixIconTire(canvas: canvas, x: 428.0, y: 529.0, size: 33.0, iconAspect: iconAspect)
        sixWheel(canvas: canvas, tag: "F", x: 466.0, pressure: tires.frontPressureBar, temperature: tires.frontTemperatureC, width: 106.0)
        sixSlash(canvas: canvas, x: 574.0, y: 531.0, length: 28.0)
        sixWheel(canvas: canvas, tag: "R", x: 590.0, pressure: tires.rearPressureBar, temperature: tires.rearTemperatureC, width: 107.0)
        sixSlash(canvas: canvas, x: 701.0, y: 531.0, length: 28.0)
    }
    sixIconTrip(canvas: canvas, x: 724.0, y: 529.0, size: 32.0, iconAspect: iconAspect)
    sixText(canvas: canvas, text: "本次", x: 766.0, y: 531.0, size: 15.0, span: 93.0, color: ink)
    sixText(canvas: canvas, text: "\(fmt1(ctx.s.displayedTripDistanceKm)) km", x: 766.0, y: 551.0, size: 25.0, span: 93.0, color: ink)
    sixSlash(canvas: canvas, x: 862.0, y: 531.0, length: 28.0)
    sixIconClock(canvas: canvas, x: 882.0, y: 529.0, size: 32.0, iconAspect: iconAspect)
    sixText(canvas: canvas, text: snapshotClockText(ctx.s), x: 923.0, y: 545.0, size: 27.0, span: 76.0, color: ink)
}

private func sixNitroElapsed(_ nitroMix: Double) -> Double {
    if nitroMix <= 0.0 {
        return 0.0
    }
    if nitroMix >= 0.9999 {
        return 2.0
    }
    var lo = 0.0
    var hi = 2.0
    for step in 0..<14 {
        let mid = (lo + hi) * 0.5
        let valMix = 1.0 - dExp(-mid / 0.12)
        if valMix < nitroMix && step >= 0 {
            lo = mid
        } else {
            hi = mid
        }
    }
    return (lo + hi) * 0.5
}

private func sixArtRightTile(canvas: DashCanvas, name: String, x: Double, y: Double, tileW: Double, artH: Double, rightEdge: Double, needsRightFill: Bool, alpha: Double) {
    canvas.drawImage(name: name, cx: x, cy: y, width: tileW, height: artH, anchorX: 0.0, anchorY: 0.0, rotationDeg: 0.0, alpha: alpha)
    if needsRightFill {
        canvas.drawImage(name: name, cx: rightEdge - 1.0, cy: y, width: tileW, height: artH, anchorX: 1.0, anchorY: 0.0, rotationDeg: 0.0, scaleX: -1.0, scaleY: 1.0, alpha: alpha)
    }
}

private func sixArt(canvas: DashCanvas, visible: DashRect, pictureWidth: Double, pixelAspect: Double, navMix: Double, navDockedLeft: Bool, nightMix: Double) {
    let shift = navDockedLeft ? 0.31 : 0.14
    let artX = visible.x + pictureWidth * shift * navMix
    let artW = pictureWidth * dLerp(1.075, 0.93, navMix)
    let artH = artW * (466.0 / 792.0) * pixelAspect
    let artY = visible.y - artH * dLerp(0.227, 0.13, navMix)
    let daySky = rgba(127.0, 42.0, 107.0)
    let dayDark = rgba(37.0, 17.0, 44.0)
    let sky = nightMix > 0.001 ? mixColor(daySky, rgba(24.0, 18.0, 62.0), nightMix) : daySky
    let dark = nightMix > 0.001 ? mixColor(dayDark, rgba(15.0, 11.0, 34.0), nightMix) : dayDark
    canvas.fillLinearGradient(rect: visible, x1: visible.midX, y1: visible.y, x2: visible.midX, y2: visible.maxY, colors: [sky, dark], locations: [0.0, 1.0])
    canvas.save()
    canvas.clipRect(rect: visible)
    if navMix > 0.004 {
        // Extend the same shoreline behind the map, then blend into the character artwork.
        let extensionWidth = artX - visible.minX + artW * 0.10
        let extensionHeight = dMax(visible.height, extensionWidth * 500.0 / 232.0 * pixelAspect)
        let extY = visible.y - extensionHeight * 0.12
        if nightMix <= 0.001 {
            canvas.drawImage(name: "sixstars_coast_extension", cx: visible.minX, cy: extY,
                width: extensionWidth, height: extensionHeight, anchorX: 0.0, anchorY: 0.0, rotationDeg: 0.0, alpha: navMix)
        } else if nightMix >= 0.999 {
            canvas.drawImage(name: "sixstars_midnight_extension", cx: visible.minX, cy: extY,
                width: extensionWidth, height: extensionHeight, anchorX: 0.0, anchorY: 0.0, rotationDeg: 0.0, alpha: navMix)
        } else {
            canvas.drawImage(name: "sixstars_coast_extension", cx: visible.minX, cy: extY,
                width: extensionWidth, height: extensionHeight, anchorX: 0.0, anchorY: 0.0, rotationDeg: 0.0, alpha: navMix)
            canvas.drawImage(name: "sixstars_midnight_extension", cx: visible.minX, cy: extY,
                width: extensionWidth, height: extensionHeight, anchorX: 0.0, anchorY: 0.0, rotationDeg: 0.0, alpha: navMix * nightMix)
        }
        canvas.fillRect(rect: DashRect(x: visible.minX, y: visible.minY, width: extensionWidth, height: visible.height),
            color: rgba(27.0, 13.0, 32.0, 0.34 * navMix))
    }
    // The two art tiles overlap by eight source pixels so fractional scale leaves no seam.
    let tileW = artW * 400.0 / 792.0
    let tileStep = artW * 392.0 / 792.0
    let leftAlpha = 1.0 - navMix
    let rightEdge = artX + tileStep + tileW
    let needsRightFill = visible.maxX > rightEdge
    if nightMix <= 0.001 {
        if navMix > 0.004 {
            canvas.drawImage(name: "sixstars_coast_feather", cx: artX, cy: artY, width: tileW, height: artH, anchorX: 0.0, anchorY: 0.0, rotationDeg: 0.0, alpha: 1.0)
        }
        canvas.drawImage(name: "sixstars_coast_left", cx: artX, cy: artY, width: tileW, height: artH, anchorX: 0.0, anchorY: 0.0, rotationDeg: 0.0, alpha: leftAlpha)
        sixArtRightTile(canvas: canvas, name: "sixstars_coast_right", x: artX + tileStep, y: artY, tileW: tileW, artH: artH, rightEdge: rightEdge, needsRightFill: needsRightFill, alpha: 1.0)
    } else if nightMix >= 0.999 {
        if navMix > 0.004 {
            canvas.drawImage(name: "sixstars_midnight_feather", cx: artX, cy: artY, width: tileW, height: artH, anchorX: 0.0, anchorY: 0.0, rotationDeg: 0.0, alpha: 1.0)
        }
        if leftAlpha > 0.004 {
            canvas.drawImage(name: "sixstars_midnight_left", cx: artX, cy: artY, width: tileW, height: artH, anchorX: 0.0, anchorY: 0.0, rotationDeg: 0.0, alpha: leftAlpha)
        }
        sixArtRightTile(canvas: canvas, name: "sixstars_midnight_right", x: artX + tileStep, y: artY, tileW: tileW, artH: artH, rightEdge: rightEdge, needsRightFill: needsRightFill, alpha: 1.0)
    } else {
        if navMix > 0.004 {
            // Balance RGBA feather crossfade to avoid double-darkening or day bleed at steady state.
            let dayFeatherAlpha = dClamp(1.0 - nightMix * nightMix, 0.0, 1.0)
            canvas.drawImage(name: "sixstars_coast_feather", cx: artX, cy: artY, width: tileW, height: artH, anchorX: 0.0, anchorY: 0.0, rotationDeg: 0.0, alpha: dayFeatherAlpha)
            canvas.drawImage(name: "sixstars_midnight_feather", cx: artX, cy: artY, width: tileW, height: artH, anchorX: 0.0, anchorY: 0.0, rotationDeg: 0.0, alpha: nightMix)
        }
        if leftAlpha > 0.004 {
            canvas.drawImage(name: "sixstars_coast_left", cx: artX, cy: artY, width: tileW, height: artH, anchorX: 0.0, anchorY: 0.0, rotationDeg: 0.0, alpha: leftAlpha)
            canvas.drawImage(name: "sixstars_midnight_left", cx: artX, cy: artY, width: tileW, height: artH, anchorX: 0.0, anchorY: 0.0, rotationDeg: 0.0, alpha: leftAlpha * nightMix)
        }
        sixArtRightTile(canvas: canvas, name: "sixstars_coast_right", x: artX + tileStep, y: artY, tileW: tileW, artH: artH, rightEdge: rightEdge, needsRightFill: needsRightFill, alpha: 1.0)
        sixArtRightTile(canvas: canvas, name: "sixstars_midnight_right", x: artX + tileStep, y: artY, tileW: tileW, artH: artH, rightEdge: rightEdge, needsRightFill: needsRightFill, alpha: nightMix)
    }
    canvas.fillLinearGradient(rect: DashRect(x: visible.x, y: visible.y, width: visible.width, height: 68.0),
        x1: visible.midX, y1: visible.y, x2: visible.midX, y2: visible.y + 68.0,
        colors: [rgba(22.0, 8.0, 25.0, 0.66), rgba(22.0, 8.0, 25.0, 0.0)], locations: [0.0, 1.0])
    canvas.restore()
}

private func sixSignature(canvas: DashCanvas, top: DashRect, iconAspect: Double, nitroOn: Bool, nitroMix: Double, nitroElapsed: Double, didSnap: Bool) {
    let x = top.maxX - 248.0
    for i in 0..<6 {
        var lit = 0.0
        var pop = 0.0
        if nitroOn {
            if didSnap {
                lit = 1.0
                pop = 0.0
            } else {
                let tStart = toDouble(i) * 0.042
                lit = smoothstep(dClamp((nitroElapsed - tStart) / 0.06, 0.0, 1.0))
                let u = dClamp((nitroElapsed - tStart) / 0.11, 0.0, 1.0)
                if u > 0.0 && u < 1.0 {
                    pop = dSin(u * DASH_PI)
                }
            }
        } else if nitroMix > 0.006 {
            lit = smoothstep(nitroMix)
            pop = 0.0
        }
        sixIconStar(canvas: canvas, x: x + toDouble(i) * 37.0, y: top.y + 12.0, size: 36.0, iconAspect: iconAspect, lit: lit, pop: pop)
    }
}

private func sixNavRoute(canvas: DashCanvas, nav: NavigationHUDState, riderX: Double, riderY: Double, scale: Double, iconAspect: Double) {
    let route = DashPath()
    var first = true
    for point in nav.upcomingPoints {
        let x = riderX + point.x * scale
        let y = riderY + point.y * scale
        if first {
            route.moveTo(x, y)
            first = false
        } else {
            route.lineTo(x, y)
        }
    }
    if nav.upcomingPoints.count >= 2 {
        canvas.strokePath(path: route, color: rgba(4.0, 2.0, 7.0), lineWidth: 11.0 * scale, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
        canvas.strokePath(path: route, color: rgba(255.0, 216.0, 49.0), lineWidth: 6.7 * scale, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    }
    if nav.hasDestPoint {
        let size = 29.0 * scale
        sixIconDestination(canvas: canvas, x: riderX + nav.destX * scale - size * 0.5, y: riderY + nav.destY * scale - size * 0.5, size: size, iconAspect: iconAspect)
    }
}

private func sixNavModule(canvas: DashCanvas, nav: NavigationHUDState, x: Double, y: Double, height: Double, iconAspect: Double) {
    canvas.save()
    canvas.translate(dx: x, dy: y)
    canvas.scale(sx: 1.0, sy: height / 188.0)

    let window = DashPath()
    window.moveTo(27.0, 0.0)
    window.lineTo(205.0, 0.0)
    window.quadTo(228.0, 0.0, 224.0, 22.0)
    window.lineTo(194.0, 166.0)
    window.quadTo(188.0, 188.0, 163.0, 188.0)
    window.lineTo(24.0, 188.0)
    window.quadTo(1.0, 188.0, 2.0, 163.0)
    window.lineTo(11.0, 19.0)
    window.quadTo(13.0, 2.0, 27.0, 0.0)
    window.close()
    canvas.clipPath(path: window, evenOdd: false)
    let box = DashRect(x: 0.0, y: 0.0, width: 225.0, height: 188.0)
    canvas.fillRect(rect: box, color: rgba(38.0, 19.0, 44.0))

    let mapAspect = iconAspect * 188.0 / height
    if nav.simpleMode {
        sixNavInstruction(canvas: canvas, nav: nav, y: 67.0, iconAspect: mapAspect)
    } else {
        // Reserve the module header for instructions. Clip the tile and the route together below it.
        canvas.save()
        canvas.clipRect(rect: DashRect(x: 0.0, y: 54.0, width: 225.0, height: 134.0))
        let riderX = 101.0
        let riderY = 155.0
        let scale = 0.73

        if nav.hasMapBackdrop {
            // Same projected rider-relative scale, tile anchor and heading as NavViewportWidget.
            let tilePx = dMax(256.0, nav.mapBackdropTilePx)
            let tileSize = tilePx * dMax(0.25, nav.mapBackdropScale) * scale
            canvas.drawImage(name: "__nav_map_backdrop", cx: riderX, cy: riderY, width: tileSize, height: tileSize,
                anchorX: 0.5 + nav.mapBackdropOffsetX / tilePx, anchorY: 0.5 + nav.mapBackdropOffsetY / tilePx,
                rotationDeg: nav.isNorthUp ? 0.0 : -nav.mapHeadingDeg, alpha: 0.95)
        }
        sixNavRoute(canvas: canvas, nav: nav, riderX: riderX, riderY: riderY, scale: scale, iconAspect: mapAspect)
        if nav.status == NavigationStatus.navigating || nav.status == NavigationStatus.rerouting || nav.status == NavigationStatus.arrived {
            sixIconRider(canvas: canvas, x: riderX - 20.0, y: riderY - 20.0, size: 40.0, iconAspect: mapAspect, headingDeg: nav.isNorthUp ? nav.riderHeadingDeg : 0.0)
        }
        canvas.restore()

        canvas.drawLine(x1: 23.0, y1: 53.5, x2: 195.0, y2: 53.5,
            color: rgba(249.0, 237.0, 212.0, 0.43), width: 1.6, cap: DashLineCap.butt)
        sixNavInstruction(canvas: canvas, nav: nav, y: 7.0, iconAspect: mapAspect)
    }
    canvas.restore()
}

private func sixNavInstruction(canvas: DashCanvas, nav: NavigationHUDState, y: Double, iconAspect: Double) {
    let maneuver = nav.maneuver
    if maneuver == NavigationManeuver.left {
        sixIconLeft(canvas: canvas, x: 24.0, y: y, size: 40.0, iconAspect: iconAspect)
    } else if maneuver == NavigationManeuver.right {
        sixIconRight(canvas: canvas, x: 24.0, y: y, size: 40.0, iconAspect: iconAspect)
    } else {
        canvas.save()
        sixIconTransform(canvas: canvas, x: 24.0, y: y, size: 40.0, iconAspect: iconAspect)
        sixIconBadge(canvas: canvas)
        drawNavTurnGlyph(canvas: canvas, cx: 32.0, cy: 32.0, scale: 1.15, maneuver: maneuver, color: rgba(119.0, 242.0, 217.0))
        canvas.restore()
    }
    var text = ""
    if nav.status == NavigationStatus.planning {
        text = "规划中"
    } else if nav.status == NavigationStatus.rerouting {
        text = "重算中"
    } else if nav.status == NavigationStatus.arrived {
        text = "已到达"
    } else if nav.nextTurnDistanceMeters < 1000.0 {
        text = "\(iMax(0, roundInt(nav.nextTurnDistanceMeters))) m"
    } else {
        text = "\(fmt1(nav.nextTurnDistanceMeters / 1000.0)) km"
    }
    sixText(canvas: canvas, text: text, x: 77.0, y: y + 20.0, size: 32.0, span: 126.0, color: sixCream())
}

public func drawSixStarsTheme(canvas: DashCanvas, powerFX: PowerFXState, reactiveFX: ReactiveThemeState, s: TelemetrySnapshot) {
    let ctx = beginReactiveThemeFrame(themeKey: "sixstars", canvas: canvas, state: reactiveFX, powerFX: powerFX, s: s)
    let stage = resolveResponsiveStage(ctx: ctx, policy: UpperLayoutPolicy.expandHeroWhenNoNav)
    let sp = ctx.screen
    let work = stage.workRect
    let keepsRightBottom = sp.floatingAnchor == KeepoutAnchor.bottomRight
    let deckRight = keepsRightBottom ? stage.lowerRightSlot.rect.maxX : work.maxX
    let sx = dMax(1.0, deckRight - work.minX) / 1024.0
    let sy = work.height / 542.0

    // Paint the neutral keepout colour first, then clip all art and instruments simultaneously.
    canvas.fillRect(rect: DashRect(x: 0.0, y: 0.0, width: sp.width, height: sp.height), color: rgba(0.0, 0.0, 0.0))
    canvas.save()
    canvas.clipOutKeepouts()
    canvas.translate(dx: work.minX, dy: work.minY - 58.0 * sy)
    canvas.scale(sx: sx, sy: sy)

    let upper = stage.upperFreeRect
    let artLeft = (upper.minX - work.minX) / sx
    let artRight = (upper.maxX - work.minX) / sx
    let art = DashRect(x: artLeft, y: 58.0, width: artRight - artLeft, height: 397.0)
    let artRenderRight = sp.floatingAnchor == KeepoutAnchor.topRight ? 1024.0 : artRight
    let artRenderRect = DashRect(x: art.minX, y: art.y, width: artRenderRight - art.minX, height: art.height)
    let iconAspect = sx / sy
    let nitroOn = ctx.signals.isNitroActive
    let nitroMix = dClamp(ctx.fx.nitroMix, 0.0, 1.0)
    let nitroElapsed = nitroOn ? (ctx.fx.didSnap ? 2.0 : sixNitroElapsed(nitroMix)) : 0.0
    let nightMix: Double
    if nitroOn {
        nightMix = ctx.fx.didSnap ? 1.0 : smoothstep(dClamp((nitroElapsed - 0.30) / 0.50, 0.0, 1.0))
    } else {
        nightMix = nitroMix <= 0.006 ? 0.0 : smoothstep(nitroMix)
    }
    sixArt(canvas: canvas, visible: artRenderRect, pictureWidth: art.width, pixelAspect: iconAspect,
        navMix: stage.navMixEase, navDockedLeft: stage.navDockedLeft, nightMix: nightMix)
    sixDeck(canvas: canvas)

    if ctx.signals.isNavActive {
        let nav = ctx.effectiveNav
        let dockLeft = stage.navDockedLeft
        let mapX = dockLeft ? art.minX + 7.0 : art.maxX - 235.0
        let mapBottom = 325.0
        let mapTop = 137.0
        let mapHeight = dMin(mapBottom - mapTop, dMax(90.0, upper.height / sy - 85.0))
        sixNavModule(canvas: canvas, nav: nav, x: mapX, y: mapBottom - mapHeight, height: mapHeight, iconAspect: iconAspect)
    }
    sixSignature(canvas: canvas, top: art, iconAspect: iconAspect, nitroOn: nitroOn, nitroMix: nitroMix, nitroElapsed: nitroElapsed, didSnap: ctx.fx.didSnap)

    canvas.save()
    if sp.floatingAnchor == KeepoutAnchor.topLeft {
        canvas.translate(dx: 52.0, dy: 17.0)
        canvas.scale(sx: 0.96, sy: 0.96)
    }
    sixSpeed(canvas: canvas, kmh: s.speedKmh)
    canvas.restore()
    sixPeakSpeed(canvas: canvas, maxSpeedKmh: s.maxSpeedKmh)
    sixLoad(canvas: canvas, ctx: ctx, iconAspect: iconAspect)
    sixFooter(canvas: canvas, ctx: ctx, iconAspect: iconAspect)
    canvas.restore()
}

private func sixModeSpeedLines(canvas: DashCanvas, skyClip: DashRect, phase: Double, mix: Double) {
    guard mix > 0.006 && skyClip.width > 90.0 && skyClip.height > 40.0 else { return }
    canvas.save()
    canvas.clipRect(rect: skyClip)
    let yFracs: [Double] = [0.08, 0.20, 0.34, 0.48, 0.62, 0.76, 0.88]
    let lenFracs: [Double] = [0.34, 0.24, 0.40, 0.28, 0.36, 0.22, 0.32]
    let speedMult: [Double] = [1.0, 1.35, 0.88, 1.25, 1.10, 1.42, 0.94]
    let offsets: [Double] = [0.06, 0.42, 0.74, 0.20, 0.58, 0.88, 0.33]
    let weights: [Double] = [2.4, 2.0, 3.0, 2.2, 2.6, 2.0, 2.8]
    let alphas: [Double] = [0.24, 0.18, 0.28, 0.20, 0.26, 0.18, 0.24]
    let span = skyClip.width + 180.0
    for i in 0..<7 {
        let u = dRem(phase * speedMult[i] + offsets[i], 1.0)
        let xHead = skyClip.maxX + 60.0 - u * span
        let segLen = skyClip.width * lenFracs[i]
        let y0 = skyClip.minY + skyClip.height * yFracs[i]
        let slantDy = segLen * 0.045
        let tint: DashColor
        if i == 0 || i == 3 || i == 6 {
            tint = rgba(255.0, 57.0, 121.0, alphas[i] * mix)
        } else if i == 1 || i == 4 {
            tint = rgba(191.0, 157.0, 255.0, alphas[i] * mix)
        } else {
            tint = rgba(119.0, 242.0, 217.0, alphas[i] * mix)
        }
        canvas.drawLine(x1: xHead, y1: y0, x2: xHead + segLen, y2: y0 - slantDy, color: tint, width: weights[i], cap: DashLineCap.round)
    }
    canvas.restore()
}

private func sixIconNitroCircle(canvas: DashCanvas, mix: Double) {
    canvas.fillCircle(cx: 32.0, cy: 32.0, radius: 30.5, color: rgba(117.0, 54.0, 62.0, mix))
    canvas.drawArc(cx: 32.0, cy: 32.0, radius: 30.5, startDeg: 0.0, endDeg: 360.0, color: rgba(102.0, 52.0, 60.0, mix), lineWidth: 1.5, cap: DashLineCap.butt)
}

private func sixIconNitroHanger(canvas: DashCanvas, x: Double, y: Double, size: Double, iconAspect: Double, mix: Double) {
    canvas.save()
    sixIconTransform(canvas: canvas, x: x, y: y, size: size, iconAspect: iconAspect)
    sixIconNitroCircle(canvas: canvas, mix: mix)
    let p = DashPath()
    p.moveTo(27.1, 18.8)
    p.quadTo(27.20, 15.16, 29.25, 13.57)
    p.quadTo(31.30, 11.99, 34.10, 13.00)
    p.quadTo(37.17, 14.27, 37.44, 17.12)
    p.quadTo(37.71, 19.98, 35.30, 22.60)
    p.quadTo(33.52, 24.41, 32.75, 25.94)
    p.quadTo(31.98, 27.47, 32.00, 29.50)
    p.lineTo(47.5, 41.8)
    p.quadTo(50.8, 44.5, 47.0, 47.0)
    p.lineTo(17.0, 47.0)
    p.quadTo(13.2, 44.5, 16.5, 41.8)
    p.lineTo(32.0, 29.5)
    canvas.strokePath(path: p, color: rgba(242.0, 229.0, 224.0, mix), lineWidth: 4.6, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
}

private func sixIconNitroPerson(canvas: DashCanvas, x: Double, y: Double, size: Double, iconAspect: Double, mix: Double) {
    canvas.save()
    sixIconTransform(canvas: canvas, x: x, y: y, size: size, iconAspect: iconAspect)
    sixIconNitroCircle(canvas: canvas, mix: mix)
    let p = DashPath()
    p.moveTo(32.0, 12.6)
    p.quadTo(26.03, 12.77, 23.25, 16.70)
    p.quadTo(20.47, 20.63, 20.50, 26.20)
    p.quadTo(20.64, 31.64, 23.24, 35.56)
    p.quadTo(25.83, 39.48, 29.20, 41.40)
    p.quadTo(32.0, 43.2, 34.8, 41.4)
    p.quadTo(38.17, 39.48, 40.76, 35.56)
    p.quadTo(43.36, 31.64, 43.50, 26.20)
    p.quadTo(43.53, 20.63, 40.75, 16.70)
    p.quadTo(37.97, 12.77, 32.00, 12.60)
    p.close()
    p.moveTo(20.7, 47.6)
    p.quadTo(20.7, 44.3, 25.8, 43.8)
    p.lineTo(29.0, 43.5)
    p.quadTo(32.0, 45.3, 35.0, 43.5)
    p.lineTo(38.2, 43.8)
    p.quadTo(43.3, 44.3, 43.3, 47.6)
    p.lineTo(43.3, 49.8)
    p.lineTo(20.7, 49.8)
    p.close()
    canvas.fillPath(path: p, color: rgba(242.0, 229.0, 224.0, mix))
    canvas.restore()
}

private func sixIconNitroCar(canvas: DashCanvas, x: Double, y: Double, size: Double, iconAspect: Double, mix: Double) {
    canvas.save()
    sixIconTransform(canvas: canvas, x: x, y: y, size: size, iconAspect: iconAspect)
    sixIconNitroCircle(canvas: canvas, mix: mix)
    let p = DashPath()
    p.moveTo(14.0, 44.0)
    p.lineTo(14.0, 27.0)
    p.quadTo(14.0, 22.7, 18.0, 19.3)
    p.lineTo(23.0, 15.6)
    p.quadTo(24.6, 14.2, 27.5, 14.2)
    p.lineTo(36.5, 14.2)
    p.quadTo(39.4, 14.2, 41.0, 15.6)
    p.lineTo(46.0, 19.3)
    p.quadTo(50.0, 22.7, 50.0, 27.0)
    p.lineTo(50.0, 44.5)
    p.quadTo(50.0, 48.0, 47.3, 48.0)
    p.lineTo(42.7, 43.4)
    p.quadTo(41.5, 42.2, 39.3, 42.2)
    p.lineTo(24.7, 42.2)
    p.quadTo(22.5, 42.2, 21.3, 43.4)
    p.lineTo(16.7, 48.0)
    p.quadTo(14.0, 48.0, 14.0, 44.0)
    p.close()
    p.moveTo(19.0, 26.2)
    p.lineTo(22.6, 20.5)
    p.quadTo(24.3, 18.4, 27.3, 18.4)
    p.lineTo(36.7, 18.4)
    p.quadTo(39.7, 18.4, 41.4, 20.5)
    p.lineTo(45.0, 26.2)
    p.close()
    p.moveTo(16.8, 33.5)
    p.lineTo(21.4, 33.5)
    p.lineTo(21.4, 28.9)
    p.lineTo(24.0, 28.9)
    p.lineTo(24.0, 37.5)
    p.lineTo(16.8, 37.5)
    p.close()
    p.moveTo(47.2, 33.5)
    p.lineTo(42.6, 33.5)
    p.lineTo(42.6, 28.9)
    p.lineTo(40.0, 28.9)
    p.lineTo(40.0, 37.5)
    p.lineTo(47.2, 37.5)
    p.close()
    canvas.clipPath(path: p, evenOdd: true)
    canvas.fillRect(rect: DashRect(x: 0.0, y: 0.0, width: 64.0, height: 64.0), color: rgba(242.0, 229.0, 224.0, mix))
    canvas.restore()
}

private func sixModeBadge(canvas: DashCanvas, top: DashRect, mix: Double, iconAspect: Double, isCompact: Bool, navDockedRight: Bool, mapTop: Double) {
    guard mix > 0.006 && top.width >= 250.0 else { return }
    let starsRight = top.maxX - 27.0
    let starsLeft = top.maxX - 248.0
    let iconSize = isCompact ? 28.5 : 30.0
    let iconGap = isCompact ? 5.0 : 6.0
    let iconsTotalW = iconSize * 3.0 + iconGap * 2.0
    let rowY = top.y + 52.0
    if navDockedRight && rowY + iconSize > mapTop - 4.0 {
        return
    }

    let iconsLeft = starsRight - iconsTotalW
    sixIconNitroHanger(canvas: canvas, x: iconsLeft, y: rowY, size: iconSize, iconAspect: iconAspect, mix: mix)
    sixIconNitroPerson(canvas: canvas, x: iconsLeft + iconSize + iconGap, y: rowY, size: iconSize, iconAspect: iconAspect, mix: mix)
    sixIconNitroCar(canvas: canvas, x: iconsLeft + (iconSize + iconGap) * 2.0, y: rowY, size: iconSize, iconAspect: iconAspect, mix: mix)

    // Place SIX STAR MODE text side-by-side to the left of the 3 icons when space permits; omit on compact screens.
    let badgeGap = 8.0
    let badgeW = iconsLeft - badgeGap - starsLeft
    guard !isCompact && badgeW >= 96.0 else { return }
    let badgeH = 24.0
    let badgeX = starsLeft
    let badgeY = rowY + (iconSize - badgeH) * 0.5
    let lean = 6.0
    let scrim = DashPath()
    scrim.moveTo(badgeX + lean, badgeY)
    scrim.lineTo(badgeX + badgeW, badgeY)
    scrim.lineTo(badgeX + badgeW - lean, badgeY + badgeH)
    scrim.lineTo(badgeX, badgeY + badgeH)
    scrim.close()
    canvas.fillPath(path: scrim, color: rgba(18.0, 9.0, 32.0, 0.62 * mix))

    let accent = DashPath()
    accent.moveTo(badgeX + lean, badgeY)
    accent.lineTo(badgeX + lean + 5.0, badgeY)
    accent.lineTo(badgeX + 5.0, badgeY + badgeH)
    accent.lineTo(badgeX, badgeY + badgeH)
    accent.close()
    canvas.fillPath(path: accent, color: rgba(255.0, 57.0, 121.0, 0.94 * mix))

    canvas.drawLine(
        x1: badgeX + 5.0,
        y1: badgeY + badgeH - 1.0,
        x2: badgeX + badgeW - lean,
        y2: badgeY + badgeH - 1.0,
        color: rgba(255.0, 57.0, 121.0, 0.55 * mix),
        width: 1.8,
        cap: DashLineCap.butt
    )

    let textSize = dMin(13.8, (badgeW - 14.0) / 8.2)
    canvas.drawText(
        text: "SIX STAR MODE",
        x: badgeX + badgeW * 0.5 + 2.5,
        y: badgeY + badgeH * 0.5,
        size: textSize,
        weight: DashFontWeight.heavy,
        color: withAlpha(sixCream(), mix),
        align: DashTextAlign.center,
        monoDigits: false,
        skew: 0.16
    )
}

public func drawSixStarMode(canvas: DashCanvas, ctx: NitroEffectContext) {
    guard isNitroOverlayFXVisible(ctx.fx) else { return }
    let nitroOn = ctx.s.nitro.isEnabled && ctx.s.nitro.isActive
    let steadyMix: Double
    if nitroOn {
        let elapsed = ctx.fx.didSnap ? 2.0 : ctx.fx.effectTime
        steadyMix = ctx.fx.didSnap ? 1.0 : smoothstep(dClamp((elapsed - 0.30) / 0.50, 0.0, 1.0))
    } else {
        steadyMix = smoothstep(dClamp(ctx.fx.activeMix, 0.0, 1.0))
    }
    guard steadyMix > 0.006 else { return }

    let sp = ctx.screen
    let isZeeho = sp.id == "zeeho_6.2inch"
    let work: DashRect
    let upper: DashRect
    let keepsRightBottom: Bool
    let deckRight: Double
    let navDockedLeft: Bool
    let isNavActive = isNavigationSessionActive(ctx.s.navigation)
    let topRightAnchor = sp.floatingAnchor == KeepoutAnchor.topRight

    canvas.save()
    if isZeeho {
        let srcW = DASH_WIDTH
        let srcH = DASH_HEIGHT
        let cropTop = 48.0
        let activeH = srcH - cropTop
        let scale = dMin(sp.width / srcW, sp.height / activeH)
        let fitW = srcW * scale
        let fitH = activeH * scale
        let dx = (sp.width - fitW) * 0.5
        let dy = (sp.height - fitH) * 0.5
        canvas.clipRect(rect: DashRect(x: dx, y: dy, width: fitW, height: fitH))
        canvas.translate(dx: dx, dy: dy - cropTop * scale)
        canvas.scale(sx: scale, sy: scale)
        work = DashRect(x: 0.0, y: cropTop, width: srcW, height: activeH)
        upper = DashRect(x: 0.0, y: cropTop, width: srcW, height: activeH * 0.509)
        keepsRightBottom = false
        deckRight = work.maxX
        navDockedLeft = true
    } else {
        canvas.clipOutKeepouts()
        let workX0 = sp.leftInset
        let workX1 = dMax(workX0 + 120.0, sp.width - sp.rightInset)
        let workY0 = sp.topInset
        let workY1 = dMax(workY0 + 100.0, sp.height - sp.bottomInset)
        work = DashRect(x: workX0, y: workY0, width: workX1 - workX0, height: workY1 - workY0)
        var upperBotY = workY0 + work.height * 0.509
        if sp.floatingAnchor == KeepoutAnchor.topRight || sp.floatingAnchor == KeepoutAnchor.topLeft {
            if let fk = sp.floatingKeepout {
                upperBotY = dClamp(fk.maxY, workY0 + work.height * 0.42, workY0 + work.height * 0.62)
            }
        }
        var upX0 = workX0
        var upX1 = workX1
        var dockLeft = true
        if sp.floatingAnchor == KeepoutAnchor.topRight {
            if let fk = sp.floatingKeepout {
                upX1 = dMax(workX0 + 180.0, fk.minX - mWx(ctx.metrics, 4.0))
            }
        } else if sp.floatingAnchor == KeepoutAnchor.topLeft {
            dockLeft = false
            if let fk = sp.floatingKeepout {
                upX0 = dMin(workX1 - 180.0, fk.maxX + mWx(ctx.metrics, 4.0))
            }
        }
        upper = DashRect(x: upX0, y: workY0, width: dMax(140.0, upX1 - upX0), height: dMax(64.0, upperBotY - workY0))
        keepsRightBottom = sp.floatingAnchor == KeepoutAnchor.bottomRight
        if keepsRightBottom {
            if let fk = sp.floatingKeepout {
                deckRight = dMax(workX0 + 220.0, fk.minX - mWx(ctx.metrics, 18.0))
            } else {
                deckRight = work.maxX
            }
        } else {
            deckRight = work.maxX
        }
        navDockedLeft = dockLeft
    }

    let sx = dMax(1.0, deckRight - work.minX) / 1024.0
    let sy = work.height / 542.0
    canvas.translate(dx: work.minX, dy: work.minY - 58.0 * sy)
    canvas.scale(sx: sx, sy: sy)

    let artLeft = (upper.minX - work.minX) / sx
    let artRight = (upper.maxX - work.minX) / sx
    let art = DashRect(x: artLeft, y: 58.0, width: artRight - artLeft, height: 397.0)
    let artRenderRight = topRightAnchor ? dMin(1024.0, artRight + 68.0) : artRight

    let mapBottom = 325.0
    let mapTop = 137.0
    let mapHeight = dMin(mapBottom - mapTop, dMax(90.0, upper.height / sy - 85.0))
    let actualMapTop = mapBottom - mapHeight

    // Keep speed lines strictly inside the open midnight sky/coast, clear of character faces, stars, badge, nav, and deck.
    let navEase = smoothstep(dClamp(ctx.reactiveFX.navMix, 0.0, 1.0))
    let charRight = art.minX + art.width * (navDockedLeft ? dLerp(0.45, 0.64, navEase) : dLerp(0.45, 0.56, navEase))
    var lineMinX = charRight
    var lineMaxX = artRenderRight
    if isNavActive {
        if navDockedLeft {
            lineMinX = dMax(lineMinX, art.minX + 242.0)
        } else {
            lineMaxX = dMin(lineMaxX, art.maxX - 242.0)
        }
    }
    let skyClip = DashRect(x: lineMinX, y: art.y + 88.0, width: dMax(0.0, lineMaxX - lineMinX), height: 112.0)
    sixModeSpeedLines(canvas: canvas, skyClip: skyClip, phase: ctx.fx.shuttlePhase, mix: steadyMix)
    sixModeBadge(canvas: canvas, top: art, mix: steadyMix, iconAspect: sx / sy, isCompact: ctx.metrics.isCompactScreen, navDockedRight: isNavActive && !navDockedLeft, mapTop: actualMapTop)
    canvas.restore()
}

// Use a square physical icon footprint even when the responsive deck uses unequal axes.
private func sixIconTransform(canvas: DashCanvas, x: Double, y: Double, size: Double, iconAspect: Double) {
    let w = size * dMin(1.0, 1.0 / iconAspect)
    let h = size * dMin(1.0, iconAspect)
    canvas.translate(dx: x + (size - w) * 0.5, dy: y + (size - h) * 0.5)
    canvas.scale(sx: w / 64.0, sy: h / 64.0)
}

// MARK: - Vector geometry from HUD_overlay.svg and the SIX STARS icon kit
private func sixDeck(canvas: DashCanvas) {
    let shape0 = DashPath()
    shape0.moveTo(0.0, 331.0)
    shape0.lineTo(228.0, 331.0)
    shape0.lineTo(302.0, 265.0)
    shape0.quadTo(306.0, 263.0, 314.0, 263.0)
    shape0.lineTo(624.0, 263.0)
    shape0.lineTo(643.0, 271.0)
    shape0.lineTo(666.0, 298.0)
    shape0.lineTo(666.0, 306.0)
    shape0.lineTo(653.0, 340.0)
    shape0.lineTo(752.0, 348.0)
    shape0.lineTo(800.0, 404.0)
    shape0.lineTo(1024.0, 404.0)
    shape0.lineTo(1024.0, 600.0)
    shape0.lineTo(0.0, 600.0)
    shape0.lineTo(0.0, 331.0)
    shape0.close()
    canvas.fillPath(path: shape0, color: rgba(27.0, 13.0, 32.0))
}

private func sixSpeedTrim(canvas: DashCanvas) {
    let shape1 = DashPath()
    shape1.moveTo(698.0, 371.67)
    shape1.lineTo(696.67, 370.33)
    shape1.lineTo(695.33, 369.67)
    shape1.lineTo(692.33, 369.67)
    shape1.lineTo(691.33, 370.33)
    shape1.lineTo(690.33, 370.33)
    shape1.lineTo(687.67, 372.33)
    shape1.lineTo(687.33, 372.33)
    shape1.lineTo(685.67, 370.33)
    shape1.lineTo(685.0, 370.33)
    shape1.lineTo(684.33, 369.67)
    shape1.lineTo(681.0, 369.67)
    shape1.lineTo(680.0, 370.33)
    shape1.lineTo(679.33, 370.33)
    shape1.lineTo(677.67, 371.67)
    shape1.lineTo(676.67, 371.33)
    shape1.lineTo(677.0, 370.33)
    shape1.lineTo(676.33, 370.0)
    shape1.lineTo(671.67, 370.0)
    shape1.lineTo(671.0, 370.67)
    shape1.lineTo(671.0, 371.67)
    shape1.lineTo(669.33, 376.0)
    shape1.lineTo(669.33, 377.0)
    shape1.lineTo(668.67, 378.33)
    shape1.lineTo(668.0, 381.67)
    shape1.lineTo(667.33, 382.67)
    shape1.lineTo(666.67, 386.0)
    shape1.lineTo(665.33, 389.0)
    shape1.lineTo(671.0, 389.0)
    shape1.lineTo(671.33, 388.67)
    shape1.lineTo(672.0, 385.67)
    shape1.lineTo(672.67, 384.67)
    shape1.lineTo(672.67, 383.67)
    shape1.lineTo(675.33, 376.0)
    shape1.lineTo(677.33, 374.33)
    shape1.lineTo(679.67, 374.33)
    shape1.lineTo(680.67, 375.33)
    shape1.lineTo(680.67, 377.33)
    shape1.lineTo(680.0, 378.67)
    shape1.lineTo(680.0, 379.67)
    shape1.lineTo(679.33, 380.67)
    shape1.lineTo(679.33, 381.67)
    shape1.lineTo(678.67, 383.0)
    shape1.lineTo(678.67, 384.0)
    shape1.lineTo(677.0, 389.0)
    shape1.lineTo(678.33, 389.0)
    shape1.lineTo(678.67, 389.33)
    shape1.lineTo(679.33, 389.0)
    shape1.lineTo(681.0, 389.0)
    shape1.lineTo(681.67, 389.33)
    shape1.lineTo(682.67, 388.67)
    shape1.lineTo(683.33, 385.67)
    shape1.lineTo(684.0, 384.67)
    shape1.lineTo(684.0, 383.67)
    shape1.lineTo(684.67, 382.33)
    shape1.lineTo(684.67, 381.33)
    shape1.lineTo(686.0, 378.33)
    shape1.lineTo(686.0, 377.33)
    shape1.lineTo(686.67, 376.0)
    shape1.lineTo(687.67, 375.0)
    shape1.lineTo(689.0, 374.33)
    shape1.lineTo(690.67, 374.33)
    shape1.lineTo(691.67, 375.33)
    shape1.lineTo(692.0, 376.67)
    shape1.lineTo(691.0, 379.0)
    shape1.lineTo(691.0, 380.0)
    shape1.lineTo(690.33, 381.33)
    shape1.lineTo(689.67, 384.67)
    shape1.lineTo(689.0, 385.67)
    shape1.lineTo(688.0, 389.0)
    shape1.lineTo(693.67, 389.0)
    shape1.lineTo(698.0, 375.67)
    shape1.lineTo(698.0, 374.0)
    shape1.lineTo(698.33, 373.67)
    shape1.lineTo(698.0, 371.67)
    shape1.close()
    shape1.moveTo(719.0, 362.0)
    shape1.lineTo(714.67, 362.0)
    shape1.lineTo(714.0, 362.67)
    shape1.lineTo(709.67, 370.0)
    shape1.lineTo(707.67, 372.67)
    shape1.lineTo(707.33, 373.67)
    shape1.lineTo(706.33, 374.67)
    shape1.lineTo(706.0, 375.67)
    shape1.lineTo(703.67, 378.67)
    shape1.lineTo(703.0, 380.33)
    shape1.lineTo(698.33, 387.0)
    shape1.lineTo(698.0, 388.0)
    shape1.lineTo(696.67, 389.67)
    shape1.lineTo(696.67, 390.33)
    shape1.lineTo(701.0, 390.33)
    shape1.lineTo(701.33, 389.33)
    shape1.lineTo(716.33, 366.67)
    shape1.lineTo(719.0, 362.0)
    shape1.close()
    shape1.moveTo(722.67, 361.0)
    shape1.lineTo(722.0, 362.0)
    shape1.lineTo(721.67, 364.33)
    shape1.lineTo(721.0, 365.33)
    shape1.lineTo(721.0, 366.33)
    shape1.lineTo(720.33, 367.33)
    shape1.lineTo(720.33, 368.33)
    shape1.lineTo(719.67, 369.33)
    shape1.lineTo(719.67, 370.33)
    shape1.lineTo(718.33, 374.33)
    shape1.lineTo(717.67, 375.33)
    shape1.lineTo(717.0, 378.67)
    shape1.lineTo(716.33, 379.67)
    shape1.lineTo(716.33, 380.67)
    shape1.lineTo(714.67, 385.0)
    shape1.lineTo(714.67, 386.0)
    shape1.lineTo(713.67, 389.0)
    shape1.lineTo(718.67, 389.0)
    shape1.lineTo(719.0, 389.33)
    shape1.lineTo(719.67, 389.0)
    shape1.lineTo(719.67, 388.33)
    shape1.lineTo(721.0, 385.33)
    shape1.lineTo(721.0, 384.33)
    shape1.lineTo(721.67, 383.33)
    shape1.lineTo(721.67, 382.33)
    shape1.lineTo(722.33, 381.33)
    shape1.lineTo(722.33, 380.33)
    shape1.lineTo(723.0, 379.33)
    shape1.lineTo(723.33, 377.33)
    shape1.lineTo(725.33, 375.0)
    shape1.lineTo(726.0, 375.0)
    shape1.lineTo(726.67, 374.33)
    shape1.lineTo(728.33, 374.33)
    shape1.lineTo(729.0, 374.67)
    shape1.lineTo(730.0, 376.0)
    shape1.lineTo(730.0, 377.0)
    shape1.lineTo(726.0, 389.0)
    shape1.lineTo(732.0, 389.0)
    shape1.lineTo(732.33, 387.0)
    shape1.lineTo(733.0, 386.0)
    shape1.lineTo(733.0, 385.0)
    shape1.lineTo(733.67, 384.0)
    shape1.lineTo(733.67, 383.0)
    shape1.lineTo(734.33, 382.0)
    shape1.lineTo(734.33, 381.0)
    shape1.lineTo(735.67, 377.67)
    shape1.lineTo(735.67, 376.67)
    shape1.lineTo(736.33, 375.67)
    shape1.lineTo(736.33, 374.0)
    shape1.lineTo(736.67, 373.67)
    shape1.lineTo(736.33, 373.33)
    shape1.lineTo(736.33, 372.0)
    shape1.lineTo(735.67, 371.0)
    shape1.lineTo(734.67, 370.33)
    shape1.lineTo(732.67, 369.67)
    shape1.lineTo(730.67, 369.67)
    shape1.lineTo(729.33, 370.33)
    shape1.lineTo(728.33, 370.33)
    shape1.lineTo(727.67, 371.0)
    shape1.lineTo(727.0, 371.0)
    shape1.lineTo(726.0, 371.67)
    shape1.lineTo(725.33, 371.0)
    shape1.lineTo(727.33, 365.33)
    shape1.lineTo(727.33, 364.33)
    shape1.lineTo(728.0, 363.33)
    shape1.lineTo(728.33, 361.33)
    shape1.lineTo(728.0, 361.0)
    shape1.lineTo(722.67, 361.0)
    shape1.close()
    shape1.moveTo(652.0, 361.0)
    shape1.lineTo(642.67, 389.0)
    shape1.lineTo(646.33, 389.0)
    shape1.lineTo(646.67, 389.33)
    shape1.lineTo(648.33, 389.33)
    shape1.lineTo(649.0, 389.0)
    shape1.lineTo(650.33, 384.33)
    shape1.lineTo(652.0, 382.67)
    shape1.lineTo(653.67, 381.67)
    shape1.lineTo(654.67, 382.33)
    shape1.lineTo(656.0, 388.67)
    shape1.lineTo(656.67, 389.33)
    shape1.lineTo(657.0, 389.0)
    shape1.lineTo(658.0, 389.33)
    shape1.lineTo(658.67, 389.0)
    shape1.lineTo(662.67, 389.0)
    shape1.lineTo(662.33, 387.0)
    shape1.lineTo(661.67, 385.67)
    shape1.lineTo(661.67, 384.67)
    shape1.lineTo(660.33, 381.33)
    shape1.lineTo(660.33, 380.33)
    shape1.lineTo(659.33, 377.33)
    shape1.lineTo(667.67, 370.33)
    shape1.lineTo(666.67, 370.33)
    shape1.lineTo(666.33, 370.0)
    shape1.lineTo(661.67, 370.0)
    shape1.lineTo(659.33, 371.67)
    shape1.lineTo(654.0, 376.67)
    shape1.lineTo(653.33, 376.67)
    shape1.lineTo(653.0, 376.0)
    shape1.lineTo(654.0, 374.0)
    shape1.lineTo(654.0, 373.0)
    shape1.lineTo(654.67, 372.0)
    shape1.lineTo(654.67, 371.0)
    shape1.lineTo(655.33, 370.0)
    shape1.lineTo(655.33, 369.0)
    shape1.lineTo(656.0, 368.0)
    shape1.lineTo(656.0, 367.0)
    shape1.lineTo(656.67, 366.0)
    shape1.lineTo(656.67, 365.0)
    shape1.lineTo(658.0, 361.0)
    shape1.lineTo(652.0, 361.0)
    shape1.close()
    canvas.fillPath(path: shape1, color: rgba(249.0, 237.0, 212.0))
    let shape2 = DashPath()
    shape2.moveTo(626.0, 421.0)
    shape2.lineTo(644.0, 403.0)
    shape2.lineTo(668.0, 403.0)
    shape2.lineTo(649.0, 421.0)
    shape2.lineTo(626.0, 421.0)
    shape2.close()
    canvas.fillPath(path: shape2, color: rgba(255.0, 56.0, 120.0))
    let shape3 = DashPath()
    shape3.moveTo(657.0, 421.0)
    shape3.lineTo(676.0, 403.0)
    shape3.lineTo(700.0, 403.0)
    shape3.lineTo(681.0, 421.0)
    shape3.lineTo(657.0, 421.0)
    shape3.close()
    canvas.fillPath(path: shape3, color: rgba(255.0, 117.0, 73.0))
    let shape4 = DashPath()
    shape4.moveTo(689.0, 421.0)
    shape4.lineTo(709.0, 403.0)
    shape4.lineTo(733.0, 403.0)
    shape4.lineTo(714.0, 421.0)
    shape4.lineTo(689.0, 421.0)
    shape4.close()
    canvas.fillPath(path: shape4, color: rgba(255.0, 206.0, 33.0))
}

private func sixGearCut(canvas: DashCanvas) {
    let shape8 = DashPath()
    shape8.moveTo(327.0, 533.0)
    shape8.quadTo(330.0, 528.0, 337.0, 528.0)
    shape8.lineTo(388.0, 528.0)
    shape8.quadTo(393.0, 528.0, 390.0, 534.0)
    shape8.lineTo(376.0, 559.0)
    shape8.quadTo(374.0, 565.0, 367.0, 565.0)
    shape8.lineTo(320.0, 565.0)
    shape8.quadTo(314.0, 565.0, 318.0, 559.0)
    shape8.lineTo(327.0, 533.0)
    shape8.close()
    canvas.fillPath(path: shape8, color: rgba(255.0, 87.0, 125.0))
}

private func sixBatteryOutline(canvas: DashCanvas) {
    let path = DashPath()
    path.moveTo(78.67, 489.0)
    path.lineTo(79.67, 491.0)
    path.lineTo(82.67, 493.0)
    path.lineTo(222.0, 493.0)
    path.lineTo(225.67, 491.0)
    path.lineTo(227.33, 488.67)
    path.lineTo(228.67, 486.0)
    path.lineTo(228.67, 485.33)
    path.lineTo(232.0, 479.0)
    path.lineTo(232.0, 478.33)
    path.lineTo(232.67, 477.67)
    path.lineTo(234.0, 475.0)
    path.lineTo(234.0, 474.33)
    path.lineTo(234.67, 473.67)
    path.lineTo(237.67, 467.33)
    path.lineTo(238.33, 465.33)
    path.lineTo(238.33, 462.33)
    path.lineTo(237.0, 459.67)
    path.lineTo(235.33, 458.33)
    path.lineTo(234.67, 458.33)
    path.lineTo(233.67, 457.67)
    path.lineTo(94.67, 457.67)
    path.lineTo(92.0, 459.0)
    path.lineTo(89.67, 461.67)
    path.lineTo(89.67, 462.33)
    path.lineTo(89.0, 463.0)
    path.lineTo(89.0, 463.67)
    path.lineTo(84.67, 472.0)
    path.lineTo(84.67, 472.67)
    path.lineTo(83.33, 475.0)
    path.lineTo(83.33, 475.67)
    path.lineTo(82.67, 476.33)
    path.lineTo(82.67, 477.0)
    path.lineTo(82.0, 477.67)
    path.lineTo(82.0, 478.33)
    path.lineTo(81.33, 479.0)
    path.lineTo(81.33, 479.67)
    path.lineTo(80.0, 482.0)
    path.lineTo(80.0, 482.67)
    path.lineTo(78.67, 485.33)
    path.lineTo(78.67, 489.0)
    path.close()
    path.moveTo(82.67, 487.33)
    path.lineTo(82.67, 485.33)
    path.lineTo(83.33, 484.33)
    path.lineTo(83.33, 483.67)
    path.lineTo(84.0, 483.0)
    path.lineTo(84.0, 482.33)
    path.lineTo(84.67, 481.67)
    path.lineTo(88.33, 474.33)
    path.lineTo(88.33, 473.67)
    path.lineTo(89.67, 471.33)
    path.lineTo(89.67, 470.67)
    path.lineTo(90.33, 470.0)
    path.lineTo(90.33, 469.33)
    path.lineTo(91.0, 468.67)
    path.lineTo(91.0, 468.0)
    path.lineTo(91.67, 467.33)
    path.lineTo(91.67, 466.67)
    path.lineTo(92.33, 466.0)
    path.lineTo(92.33, 465.33)
    path.lineTo(94.33, 462.67)
    path.lineTo(96.33, 461.67)
    path.lineTo(231.33, 461.67)
    path.lineTo(232.67, 462.33)
    path.lineTo(233.67, 463.67)
    path.lineTo(233.67, 466.33)
    path.lineTo(226.67, 480.33)
    path.lineTo(226.67, 481.0)
    path.lineTo(226.0, 481.67)
    path.lineTo(226.0, 482.33)
    path.lineTo(224.0, 486.33)
    path.lineTo(221.0, 489.0)
    path.lineTo(84.33, 489.0)
    path.lineTo(83.67, 488.67)
    path.lineTo(82.67, 487.33)
    path.close()
    canvas.save()
    canvas.clipPath(path: path, evenOdd: true)
    canvas.fillRect(rect: DashRect(x: 0.0, y: 0.0, width: 1024.0, height: 600.0), color: sixCream())
    canvas.restore()
}

private func sixDigit(canvas: DashCanvas, digit: Int) {
    let path = DashPath()
    if digit == 0 {
        path.moveTo(113.72, 0.0)
        path.lineTo(168.12, 0.0)
        path.quadTo(214.02, 0.0, 200.58, 34.06)
        path.lineTo(163.14, 128.94)
        path.quadTo(149.7, 163.0, 103.8, 163.0)
        path.lineTo(49.4, 163.0)
        path.quadTo(3.5, 163.0, 16.94, 128.94)
        path.lineTo(54.38, 34.06)
        path.quadTo(67.82, 0.0, 113.72, 0.0)
        path.close()
        path.moveTo(110.96, 32.84)
        path.lineTo(72.56, 130.16)
        path.lineTo(106.56, 130.16)
        path.lineTo(144.96, 32.84)
        path.lineTo(110.96, 32.84)
        path.close()
    } else if digit == 1 {
        path.moveTo(127.32, 0.0)
        path.lineTo(178.32, 0.0)
        path.lineTo(126.48, 131.37)
        path.lineTo(157.08, 131.37)
        path.lineTo(144.6, 163.0)
        path.lineTo(18.8, 163.0)
        path.lineTo(31.28, 131.37)
        path.lineTo(72.08, 131.37)
        path.lineTo(106.16, 45.01)
        path.lineTo(59.34, 55.96)
        path.lineTo(73.26, 20.68)
        path.lineTo(127.32, 0.0)
        path.close()
    } else if digit == 2 {
        path.moveTo(51.98, 40.14)
        path.quadTo(67.82, 0.0, 120.52, 0.0)
        path.lineTo(166.42, 0.0)
        path.quadTo(214.02, 0.0, 200.1, 35.28)
        path.lineTo(188.1, 65.69)
        path.quadTo(181.38, 82.72, 150.6, 96.1)
        path.lineTo(73.04, 128.94)
        path.lineTo(163.14, 128.94)
        path.lineTo(149.7, 163.0)
        path.lineTo(1.8, 163.0)
        path.lineTo(18.6, 120.43)
        path.lineTo(128.86, 69.34)
        path.lineTo(142.78, 34.06)
        path.lineTo(108.78, 34.06)
        path.lineTo(101.58, 52.31)
        path.lineTo(47.18, 52.31)
        path.lineTo(51.98, 40.14)
        path.close()
    } else if digit == 3 {
        path.moveTo(55.6, 35.28)
        path.quadTo(69.52, 0.0, 118.82, 0.0)
        path.lineTo(164.72, 0.0)
        path.quadTo(214.02, 0.0, 200.1, 35.28)
        path.lineTo(191.94, 55.96)
        path.quadTo(185.22, 72.99, 163.64, 80.28)
        path.quadTo(180.68, 88.8, 173.96, 105.83)
        path.lineTo(164.84, 128.94)
        path.quadTo(151.4, 163.0, 103.8, 163.0)
        path.lineTo(49.4, 163.0)
        path.quadTo(1.8, 163.0, 14.76, 130.16)
        path.lineTo(21.96, 111.91)
        path.lineTo(76.36, 111.91)
        path.lineTo(69.64, 128.94)
        path.lineTo(108.74, 128.94)
        path.lineTo(121.22, 97.31)
        path.lineTo(88.92, 97.31)
        path.lineTo(101.4, 65.69)
        path.lineTo(133.7, 65.69)
        path.lineTo(146.18, 34.06)
        path.lineTo(110.48, 34.06)
        path.lineTo(104.24, 49.87)
        path.lineTo(49.84, 49.87)
        path.lineTo(55.6, 35.28)
        path.close()
    } else if digit == 4 {
        path.moveTo(211.0, 0.33)
        path.lineTo(146.33, 0.33)
        path.lineTo(145.0, 1.0)
        path.lineTo(138.67, 5.33)
        path.lineTo(136.67, 6.33)
        path.lineTo(133.67, 8.67)
        path.lineTo(132.67, 9.0)
        path.lineTo(131.67, 10.0)
        path.lineTo(129.0, 11.33)
        path.lineTo(122.0, 16.33)
        path.lineTo(120.33, 17.0)
        path.lineTo(101.0, 30.0)
        path.lineTo(100.0, 30.33)
        path.lineTo(91.33, 36.33)
        path.lineTo(85.0, 40.0)
        path.lineTo(84.0, 41.0)
        path.lineTo(83.0, 41.33)
        path.lineTo(76.33, 46.0)
        path.lineTo(75.33, 46.33)
        path.lineTo(59.0, 57.33)
        path.lineTo(57.33, 58.0)
        path.lineTo(50.67, 62.67)
        path.lineTo(48.67, 63.67)
        path.lineTo(47.67, 64.67)
        path.lineTo(46.67, 65.0)
        path.lineTo(40.0, 69.67)
        path.lineTo(38.33, 70.33)
        path.lineTo(37.33, 71.33)
        path.lineTo(34.67, 72.67)
        path.lineTo(33.67, 73.67)
        path.lineTo(32.67, 74.0)
        path.lineTo(27.0, 78.0)
        path.lineTo(26.0, 78.33)
        path.lineTo(25.0, 79.33)
        path.lineTo(24.0, 79.67)
        path.lineTo(18.0, 83.67)
        path.lineTo(18.0, 84.0)
        path.lineTo(17.33, 84.33)
        path.lineTo(16.67, 86.33)
        path.lineTo(16.0, 87.0)
        path.lineTo(16.0, 88.0)
        path.lineTo(15.33, 88.67)
        path.lineTo(15.33, 89.33)
        path.lineTo(13.33, 93.67)
        path.lineTo(13.0, 95.33)
        path.lineTo(12.33, 96.33)
        path.lineTo(11.67, 99.0)
        path.lineTo(7.0, 110.0)
        path.lineTo(7.0, 111.0)
        path.lineTo(6.33, 112.0)
        path.lineTo(5.67, 114.67)
        path.lineTo(5.0, 115.67)
        path.lineTo(4.67, 117.33)
        path.lineTo(2.67, 121.67)
        path.lineTo(2.67, 122.67)
        path.lineTo(1.33, 125.33)
        path.lineTo(1.33, 126.33)
        path.lineTo(0.67, 127.33)
        path.lineTo(0.67, 128.67)
        path.lineTo(1.33, 129.0)
        path.lineTo(108.0, 129.0)
        path.lineTo(108.67, 129.67)
        path.lineTo(108.33, 131.0)
        path.lineTo(106.67, 134.33)
        path.lineTo(106.33, 136.0)
        path.lineTo(105.33, 137.67)
        path.lineTo(105.33, 138.67)
        path.lineTo(103.33, 143.0)
        path.lineTo(102.67, 145.67)
        path.lineTo(102.0, 146.67)
        path.lineTo(99.67, 153.67)
        path.lineTo(98.33, 156.33)
        path.lineTo(98.33, 157.33)
        path.lineTo(96.33, 161.67)
        path.lineTo(96.33, 163.0)
        path.lineTo(150.67, 163.0)
        path.lineTo(151.33, 162.33)
        path.lineTo(151.33, 161.67)
        path.lineTo(154.0, 155.67)
        path.lineTo(154.33, 154.0)
        path.lineTo(155.0, 153.0)
        path.lineTo(155.0, 152.33)
        path.lineTo(155.67, 151.33)
        path.lineTo(157.67, 145.67)
        path.lineTo(159.0, 143.33)
        path.lineTo(159.0, 142.67)
        path.lineTo(159.67, 141.67)
        path.lineTo(159.67, 141.0)
        path.lineTo(160.33, 140.0)
        path.lineTo(160.33, 139.33)
        path.lineTo(161.0, 138.33)
        path.lineTo(161.0, 137.67)
        path.lineTo(161.67, 136.67)
        path.lineTo(161.67, 136.0)
        path.lineTo(163.33, 132.67)
        path.lineTo(164.33, 129.67)
        path.lineTo(165.0, 129.0)
        path.lineTo(166.0, 128.67)
        path.lineTo(184.0, 128.67)
        path.lineTo(184.33, 128.33)
        path.lineTo(185.67, 124.33)
        path.lineTo(186.33, 123.33)
        path.lineTo(186.33, 122.67)
        path.lineTo(191.67, 110.0)
        path.lineTo(191.67, 109.33)
        path.lineTo(192.67, 107.67)
        path.lineTo(192.67, 107.0)
        path.lineTo(193.33, 106.0)
        path.lineTo(193.33, 105.33)
        path.lineTo(194.0, 104.33)
        path.lineTo(194.0, 103.67)
        path.lineTo(194.67, 102.67)
        path.lineTo(194.67, 102.0)
        path.lineTo(195.33, 101.0)
        path.lineTo(197.33, 95.33)
        path.lineTo(198.33, 93.67)
        path.lineTo(198.33, 93.0)
        path.lineTo(201.0, 87.0)
        path.lineTo(201.0, 86.33)
        path.lineTo(179.67, 86.33)
        path.lineTo(179.0, 85.33)
        path.lineTo(180.0, 82.33)
        path.lineTo(180.67, 81.33)
        path.lineTo(181.33, 78.67)
        path.lineTo(182.67, 76.0)
        path.lineTo(184.33, 70.67)
        path.lineTo(185.67, 68.0)
        path.lineTo(186.33, 65.33)
        path.lineTo(188.33, 61.0)
        path.lineTo(188.33, 60.0)
        path.lineTo(192.0, 51.33)
        path.lineTo(192.67, 48.67)
        path.lineTo(195.33, 42.67)
        path.lineTo(196.0, 40.0)
        path.lineTo(196.67, 39.0)
        path.lineTo(196.67, 38.33)
        path.lineTo(198.67, 34.0)
        path.lineTo(199.0, 32.33)
        path.lineTo(201.0, 28.0)
        path.lineTo(203.67, 20.0)
        path.lineTo(204.67, 18.33)
        path.lineTo(205.0, 16.67)
        path.lineTo(206.0, 15.0)
        path.lineTo(207.33, 10.67)
        path.lineTo(208.0, 9.67)
        path.lineTo(210.0, 3.67)
        path.lineTo(211.33, 1.0)
        path.lineTo(211.0, 0.33)
        path.close()
        path.moveTo(140.67, 44.33)
        path.lineTo(140.33, 46.33)
        path.lineTo(139.67, 47.33)
        path.lineTo(139.33, 49.0)
        path.lineTo(138.0, 51.67)
        path.lineTo(137.0, 55.0)
        path.lineTo(136.0, 56.67)
        path.lineTo(136.0, 57.67)
        path.lineTo(133.33, 63.67)
        path.lineTo(133.33, 64.67)
        path.lineTo(132.67, 65.67)
        path.lineTo(132.67, 66.33)
        path.lineTo(130.0, 72.33)
        path.lineTo(129.67, 74.0)
        path.lineTo(126.33, 81.67)
        path.lineTo(126.33, 82.67)
        path.lineTo(125.67, 83.67)
        path.lineTo(125.67, 84.33)
        path.lineTo(124.33, 86.33)
        path.lineTo(79.67, 86.33)
        path.lineTo(79.0, 85.67)
        path.lineTo(80.33, 84.33)
        path.lineTo(83.67, 82.33)
        path.lineTo(89.0, 78.33)
        path.lineTo(90.0, 78.0)
        path.lineTo(90.33, 77.33)
        path.lineTo(91.33, 77.0)
        path.lineTo(100.33, 71.0)
        path.lineTo(102.67, 69.0)
        path.lineTo(129.67, 51.0)
        path.lineTo(130.67, 50.0)
        path.lineTo(135.67, 46.67)
        path.lineTo(139.33, 44.67)
        path.lineTo(139.67, 44.0)
        path.lineTo(140.67, 44.33)
        path.close()
    } else if digit == 5 {
        path.moveTo(72.92, 0.0)
        path.lineTo(208.92, 0.0)
        path.lineTo(195.48, 34.06)
        path.lineTo(112.18, 34.06)
        path.lineTo(103.06, 57.17)
        path.lineTo(142.16, 57.17)
        path.quadTo(191.46, 57.17, 178.02, 91.23)
        path.lineTo(163.14, 128.94)
        path.quadTo(149.7, 163.0, 102.1, 163.0)
        path.lineTo(49.4, 163.0)
        path.quadTo(3.5, 163.0, 16.46, 130.16)
        path.lineTo(23.66, 111.91)
        path.lineTo(78.06, 111.91)
        path.lineTo(71.34, 128.94)
        path.lineTo(107.04, 128.94)
        path.lineTo(121.92, 91.23)
        path.lineTo(36.92, 91.23)
        path.lineTo(72.92, 0.0)
        path.close()
    } else if digit == 6 {
        path.moveTo(115.42, 0.0)
        path.lineTo(171.52, 0.0)
        path.quadTo(214.02, 0.0, 200.58, 34.06)
        path.lineTo(195.3, 47.44)
        path.lineTo(140.9, 47.44)
        path.lineTo(146.66, 32.84)
        path.lineTo(110.96, 32.84)
        path.lineTo(99.44, 62.04)
        path.lineTo(145.34, 62.04)
        path.quadTo(189.54, 62.04, 176.1, 96.1)
        path.lineTo(163.14, 128.94)
        path.quadTo(149.7, 163.0, 102.1, 163.0)
        path.lineTo(49.4, 163.0)
        path.quadTo(3.5, 163.0, 16.94, 128.94)
        path.lineTo(54.38, 34.06)
        path.quadTo(67.82, 0.0, 115.42, 0.0)
        path.close()
        path.moveTo(86.48, 94.88)
        path.lineTo(72.56, 130.16)
        path.lineTo(106.56, 130.16)
        path.lineTo(120.48, 94.88)
        path.lineTo(86.48, 94.88)
        path.close()
    } else if digit == 7 {
        path.moveTo(66.12, 0.0)
        path.lineTo(214.02, 0.0)
        path.lineTo(201.06, 32.84)
        path.lineTo(90.2, 163.0)
        path.lineTo(30.7, 163.0)
        path.lineTo(144.0, 35.28)
        path.lineTo(52.2, 35.28)
        path.lineTo(66.12, 0.0)
        path.close()
    } else if digit == 8 {
        path.moveTo(221.67, 22.0)
        path.lineTo(201.33, 1.67)
        path.lineTo(200.0, 1.0)
        path.lineTo(186.0, 0.67)
        path.lineTo(185.67, 0.33)
        path.lineTo(148.0, 0.33)
        path.lineTo(147.67, 0.67)
        path.lineTo(128.67, 0.67)
        path.lineTo(128.33, 1.0)
        path.lineTo(94.33, 1.0)
        path.lineTo(94.0, 0.67)
        path.lineTo(91.33, 0.67)
        path.lineTo(91.0, 1.0)
        path.lineTo(89.33, 1.0)
        path.lineTo(86.33, 2.33)
        path.lineTo(84.0, 4.0)
        path.lineTo(81.0, 5.33)
        path.lineTo(78.0, 7.33)
        path.lineTo(77.33, 7.33)
        path.lineTo(75.67, 8.67)
        path.lineTo(71.67, 10.67)
        path.lineTo(69.33, 12.33)
        path.lineTo(68.67, 12.33)
        path.lineTo(68.0, 13.0)
        path.lineTo(64.0, 15.0)
        path.lineTo(62.33, 16.33)
        path.lineTo(61.67, 16.33)
        path.lineTo(60.0, 17.67)
        path.lineTo(53.67, 21.0)
        path.lineTo(51.33, 22.67)
        path.lineTo(50.67, 22.67)
        path.lineTo(48.67, 25.0)
        path.lineTo(47.33, 29.0)
        path.lineTo(46.67, 29.67)
        path.lineTo(46.67, 30.33)
        path.lineTo(45.33, 32.67)
        path.lineTo(45.33, 33.33)
        path.lineTo(43.0, 38.33)
        path.lineTo(41.67, 42.33)
        path.lineTo(40.33, 44.67)
        path.lineTo(38.33, 50.33)
        path.lineTo(37.33, 52.0)
        path.lineTo(36.33, 55.33)
        path.lineTo(35.0, 57.67)
        path.lineTo(34.67, 60.67)
        path.lineTo(50.0, 78.67)
        path.lineTo(49.0, 80.0)
        path.lineTo(45.67, 81.67)
        path.lineTo(45.0, 82.33)
        path.lineTo(44.33, 82.33)
        path.lineTo(42.67, 83.67)
        path.lineTo(42.0, 83.67)
        path.lineTo(40.33, 85.0)
        path.lineTo(39.67, 85.0)
        path.lineTo(37.0, 87.0)
        path.lineTo(36.33, 87.0)
        path.lineTo(20.33, 96.67)
        path.lineTo(18.0, 97.67)
        path.lineTo(16.67, 99.0)
        path.lineTo(14.67, 103.67)
        path.lineTo(13.67, 107.0)
        path.lineTo(13.0, 108.0)
        path.lineTo(13.0, 108.67)
        path.lineTo(12.33, 109.67)
        path.lineTo(12.33, 110.33)
        path.lineTo(11.67, 111.33)
        path.lineTo(11.67, 112.0)
        path.lineTo(11.0, 113.0)
        path.lineTo(11.0, 113.67)
        path.lineTo(10.33, 114.67)
        path.lineTo(10.33, 115.33)
        path.lineTo(9.67, 116.33)
        path.lineTo(9.67, 117.0)
        path.lineTo(9.0, 118.0)
        path.lineTo(8.67, 119.67)
        path.lineTo(6.67, 124.0)
        path.lineTo(6.33, 125.67)
        path.lineTo(4.0, 130.67)
        path.lineTo(3.33, 133.33)
        path.lineTo(0.67, 139.33)
        path.lineTo(0.33, 141.33)
        path.lineTo(0.0, 141.67)
        path.lineTo(0.0, 142.67)
        path.lineTo(0.67, 144.0)
        path.lineTo(20.33, 162.0)
        path.lineTo(23.0, 163.0)
        path.lineTo(142.0, 163.0)
        path.lineTo(142.33, 162.67)
        path.lineTo(144.0, 162.67)
        path.lineTo(151.0, 158.33)
        path.lineTo(152.67, 157.67)
        path.lineTo(155.33, 155.67)
        path.lineTo(156.0, 155.67)
        path.lineTo(157.67, 154.33)
        path.lineTo(166.67, 149.33)
        path.lineTo(168.33, 148.0)
        path.lineTo(169.0, 148.0)
        path.lineTo(170.67, 146.67)
        path.lineTo(176.33, 143.67)
        path.lineTo(178.67, 141.0)
        path.lineTo(178.67, 140.33)
        path.lineTo(182.67, 131.0)
        path.lineTo(183.0, 129.33)
        path.lineTo(184.0, 127.67)
        path.lineTo(184.33, 126.0)
        path.lineTo(188.33, 116.67)
        path.lineTo(189.0, 114.0)
        path.lineTo(194.0, 102.33)
        path.lineTo(194.0, 100.67)
        path.lineTo(177.67, 83.33)
        path.lineTo(176.67, 82.0)
        path.lineTo(176.67, 81.33)
        path.lineTo(177.33, 80.33)
        path.lineTo(178.67, 79.33)
        path.lineTo(180.67, 78.67)
        path.lineTo(182.33, 77.33)
        path.lineTo(183.0, 77.33)
        path.lineTo(190.0, 73.0)
        path.lineTo(193.0, 71.67)
        path.lineTo(196.0, 69.67)
        path.lineTo(196.67, 69.67)
        path.lineTo(198.33, 68.33)
        path.lineTo(204.33, 65.33)
        path.lineTo(205.33, 64.33)
        path.lineTo(206.67, 61.33)
        path.lineTo(207.0, 59.67)
        path.lineTo(209.33, 55.0)
        path.lineTo(209.33, 54.33)
        path.lineTo(210.0, 53.33)
        path.lineTo(212.0, 47.67)
        path.lineTo(212.67, 47.0)
        path.lineTo(214.0, 43.0)
        path.lineTo(216.33, 38.33)
        path.lineTo(216.33, 37.67)
        path.lineTo(217.0, 36.67)
        path.lineTo(217.0, 36.0)
        path.lineTo(217.67, 35.0)
        path.lineTo(219.67, 29.33)
        path.lineTo(222.0, 24.67)
        path.lineTo(222.0, 22.67)
        path.lineTo(221.67, 22.0)
        path.close()
        path.moveTo(135.0, 101.0)
        path.lineTo(133.33, 105.67)
        path.lineTo(130.33, 112.0)
        path.lineTo(129.0, 116.0)
        path.lineTo(126.67, 120.67)
        path.lineTo(126.33, 122.33)
        path.lineTo(125.67, 123.67)
        path.lineTo(124.0, 125.33)
        path.lineTo(122.67, 126.0)
        path.lineTo(67.67, 126.0)
        path.lineTo(66.67, 125.33)
        path.lineTo(66.0, 124.33)
        path.lineTo(66.0, 123.0)
        path.lineTo(66.67, 122.0)
        path.lineTo(67.33, 119.67)
        path.lineTo(69.0, 116.67)
        path.lineTo(69.67, 114.33)
        path.lineTo(71.0, 112.0)
        path.lineTo(71.0, 111.33)
        path.lineTo(72.33, 109.0)
        path.lineTo(72.33, 108.33)
        path.lineTo(73.67, 106.0)
        path.lineTo(73.67, 105.33)
        path.lineTo(75.0, 103.0)
        path.lineTo(75.0, 102.33)
        path.lineTo(76.0, 100.33)
        path.lineTo(77.33, 99.33)
        path.lineTo(96.0, 99.33)
        path.lineTo(96.33, 99.0)
        path.lineTo(133.67, 99.33)
        path.lineTo(135.0, 101.0)
        path.close()
        path.moveTo(91.0, 61.0)
        path.lineTo(91.0, 60.0)
        path.lineTo(92.0, 58.0)
        path.lineTo(92.0, 57.33)
        path.lineTo(93.33, 55.0)
        path.lineTo(93.33, 54.33)
        path.lineTo(94.67, 52.0)
        path.lineTo(94.67, 51.33)
        path.lineTo(96.0, 49.0)
        path.lineTo(96.0, 48.33)
        path.lineTo(99.0, 42.67)
        path.lineTo(99.0, 42.0)
        path.lineTo(99.67, 41.33)
        path.lineTo(100.67, 38.33)
        path.lineTo(103.0, 36.33)
        path.lineTo(155.33, 36.33)
        path.lineTo(156.67, 37.0)
        path.lineTo(157.67, 38.33)
        path.lineTo(157.0, 41.0)
        path.lineTo(154.33, 46.33)
        path.lineTo(153.67, 48.67)
        path.lineTo(152.0, 51.67)
        path.lineTo(152.0, 52.33)
        path.lineTo(149.33, 58.0)
        path.lineTo(149.33, 58.67)
        path.lineTo(148.33, 60.67)
        path.lineTo(146.33, 62.33)
        path.lineTo(145.33, 62.67)
        path.lineTo(92.67, 62.33)
        path.lineTo(91.0, 61.0)
        path.close()
    } else {
        path.moveTo(113.72, 0.0)
        path.lineTo(166.42, 0.0)
        path.quadTo(214.02, 0.0, 200.58, 34.06)
        path.lineTo(163.14, 128.94)
        path.quadTo(149.7, 163.0, 102.1, 163.0)
        path.lineTo(49.4, 163.0)
        path.quadTo(5.2, 163.0, 17.68, 131.37)
        path.lineTo(23.44, 116.78)
        path.lineTo(77.84, 116.78)
        path.lineTo(72.56, 130.16)
        path.lineTo(106.56, 130.16)
        path.lineTo(118.56, 99.75)
        path.lineTo(76.06, 99.75)
        path.quadTo(28.46, 99.75, 41.42, 66.9)
        path.lineTo(54.38, 34.06)
        path.quadTo(67.82, 0.0, 113.72, 0.0)
        path.close()
        path.moveTo(109.26, 32.84)
        path.lineTo(95.82, 66.9)
        path.lineTo(131.52, 66.9)
        path.lineTo(144.96, 32.84)
        path.lineTo(109.26, 32.84)
        path.close()
    }
    canvas.save()
    canvas.clipPath(path: path, evenOdd: true)
    canvas.fillRect(rect: DashRect(x: -5.0, y: 0.0, width: 240.0, height: 164.0), color: sixCream())
    canvas.restore()
}

private func sixIconBadge(canvas: DashCanvas) {
    canvas.fillCircle(cx: 32.0, cy: 32.0, radius: 30.5, color: rgba(39.0, 37.0, 45.0))
    canvas.fillCircle(cx: 32.0, cy: 32.0, radius: 27.5, color: rgba(65.0, 65.0, 71.0))
}

private func sixIconAcceleration(canvas: DashCanvas, x: Double, y: Double, size: Double, iconAspect: Double) {
    canvas.save()
    sixIconTransform(canvas: canvas, x: x, y: y, size: size, iconAspect: iconAspect)
    sixIconBadge(canvas: canvas)
    canvas.drawText(text: "G", x: 32.0, y: 32.0, size: 40.0, weight: DashFontWeight.heavy,
        color: rgba(119.0, 242.0, 217.0), align: DashTextAlign.center)
    canvas.restore()
}

private func sixIconBattery(canvas: DashCanvas, x: Double, y: Double, size: Double, iconAspect: Double) {
    canvas.save()
    sixIconTransform(canvas: canvas, x: x, y: y, size: size, iconAspect: iconAspect)
    sixIconBadge(canvas: canvas)
    let pink = rgba(243.0, 169.0, 199.0)
    let shell = DashPath()
    shell.addRoundedRect(DashRect(x: 12.0, y: 21.0, width: 37.0, height: 23.0), 4.0)
    canvas.strokePath(path: shell, color: pink, lineWidth: 4.0, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.fillRect(rect: DashRect(x: 49.0, y: 28.0, width: 5.0, height: 9.0), color: pink)
    canvas.fillRect(rect: DashRect(x: 18.0, y: 27.0, width: 22.0, height: 11.0), color: pink)
    canvas.restore()
}

private func sixIconVoltage(canvas: DashCanvas, x: Double, y: Double, size: Double, iconAspect: Double) {
    canvas.save()
    sixIconTransform(canvas: canvas, x: x, y: y, size: size, iconAspect: iconAspect)
    canvas.fillCircle(cx: 32.0, cy: 32.0, radius: 30.5, color: rgba(39.0, 37.0, 45.0))
    canvas.fillCircle(cx: 32.0, cy: 32.0, radius: 27.5, color: rgba(65.0, 65.0, 71.0))
    let shape10 = DashPath()
    shape10.addRoundedRect(DashRect(x: 13.0, y: 22.0, width: 36.0, height: 24.0), 4.0)
    canvas.fillPath(path: shape10, color: rgba(255.0, 215.0, 123.0))
    let shape11 = DashPath()
    shape11.addRoundedRect(DashRect(x: 49.0, y: 29.0, width: 4.0, height: 10.0), 1.0)
    canvas.fillPath(path: shape11, color: rgba(255.0, 215.0, 123.0))
    let shape12 = DashPath()
    shape12.moveTo(19.0, 34.0)
    shape12.lineTo(28.0, 34.0)
    shape12.moveTo(23.5, 29.5)
    shape12.lineTo(23.5, 38.5)
    shape12.moveTo(35.0, 34.0)
    shape12.lineTo(43.0, 34.0)
    canvas.strokePath(path: shape12, color: rgba(65.0, 65.0, 71.0), lineWidth: 3.0, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
}

private func sixIconRange(canvas: DashCanvas, x: Double, y: Double, size: Double, iconAspect: Double) {
    canvas.save()
    sixIconTransform(canvas: canvas, x: x, y: y, size: size, iconAspect: iconAspect)
    sixIconBadge(canvas: canvas)
    let green = rgba(145.0, 223.0, 141.0)
    let route = DashPath()
    route.moveTo(14.0, 46.0)
    route.lineTo(25.0, 34.0)
    route.lineTo(33.0, 39.0)
    route.lineTo(49.0, 20.0)
    route.moveTo(37.0, 20.0)
    route.lineTo(49.0, 20.0)
    route.lineTo(49.0, 32.0)
    canvas.strokePath(path: route, color: green, lineWidth: 5.0, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
}

private func sixIconPower(canvas: DashCanvas, x: Double, y: Double, size: Double, iconAspect: Double) {
    canvas.save()
    sixIconTransform(canvas: canvas, x: x, y: y, size: size, iconAspect: iconAspect)
    canvas.fillCircle(cx: 32.0, cy: 32.0, radius: 30.5, color: rgba(39.0, 37.0, 45.0))
    canvas.fillCircle(cx: 32.0, cy: 32.0, radius: 27.5, color: rgba(65.0, 65.0, 71.0))
    let shape17 = DashPath()
    shape17.moveTo(36.0, 12.0)
    shape17.lineTo(15.0, 36.0)
    shape17.lineTo(29.0, 36.0)
    shape17.lineTo(26.0, 51.0)
    shape17.lineTo(49.0, 27.0)
    shape17.lineTo(34.0, 27.0)
    shape17.lineTo(39.0, 12.0)
    shape17.lineTo(36.0, 12.0)
    shape17.close()
    canvas.fillPath(path: shape17, color: rgba(119.0, 242.0, 217.0))
    canvas.restore()
}

private func sixIconTire(canvas: DashCanvas, x: Double, y: Double, size: Double, iconAspect: Double) {
    canvas.save()
    sixIconTransform(canvas: canvas, x: x, y: y, size: size, iconAspect: iconAspect)
    canvas.fillCircle(cx: 32.0, cy: 32.0, radius: 30.5, color: rgba(39.0, 37.0, 45.0))
    canvas.fillCircle(cx: 32.0, cy: 32.0, radius: 27.5, color: rgba(65.0, 65.0, 71.0))
    let shape18 = DashPath()
    shape18.moveTo(19.0, 17.0)
    shape18.quadTo(9.0, 30.0, 13.0, 43.0)
    shape18.quadTo(17.0, 52.0, 32.0, 52.0)
    shape18.quadTo(47.0, 52.0, 51.0, 43.0)
    shape18.quadTo(55.0, 30.0, 45.0, 17.0)
    shape18.lineTo(40.0, 23.0)
    shape18.quadTo(46.0, 32.0, 43.0, 40.0)
    shape18.quadTo(40.0, 44.0, 32.0, 44.0)
    shape18.quadTo(24.0, 44.0, 21.0, 40.0)
    shape18.quadTo(18.0, 32.0, 24.0, 23.0)
    shape18.lineTo(19.0, 17.0)
    shape18.close()
    canvas.fillPath(path: shape18, color: rgba(169.0, 145.0, 237.0))
    let shape19 = DashPath()
    shape19.addRoundedRect(DashRect(x: 29.0, y: 19.0, width: 6.0, height: 15.0), 3.0)
    canvas.fillPath(path: shape19, color: rgba(169.0, 145.0, 237.0))
    canvas.fillCircle(cx: 32.0, cy: 39.0, radius: 3.0, color: rgba(169.0, 145.0, 237.0))
    canvas.restore()
}

private func sixIconTrip(canvas: DashCanvas, x: Double, y: Double, size: Double, iconAspect: Double) {
    canvas.save()
    sixIconTransform(canvas: canvas, x: x, y: y, size: size, iconAspect: iconAspect)
    sixIconBadge(canvas: canvas)
    let pink = rgba(243.0, 169.0, 199.0)
    let road = DashPath()
    road.moveTo(13.0, 49.0)
    road.lineTo(24.0, 16.0)
    road.moveTo(40.0, 16.0)
    road.lineTo(51.0, 49.0)
    road.moveTo(32.0, 19.0)
    road.lineTo(32.0, 28.0)
    road.moveTo(32.0, 37.0)
    road.lineTo(32.0, 47.0)
    canvas.strokePath(path: road, color: pink, lineWidth: 4.5, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
}

private func sixIconClock(canvas: DashCanvas, x: Double, y: Double, size: Double, iconAspect: Double) {
    canvas.save()
    sixIconTransform(canvas: canvas, x: x, y: y, size: size, iconAspect: iconAspect)
    canvas.fillCircle(cx: 32.0, cy: 32.0, radius: 30.5, color: rgba(39.0, 37.0, 45.0))
    canvas.fillCircle(cx: 32.0, cy: 32.0, radius: 27.5, color: rgba(65.0, 65.0, 71.0))
    canvas.fillCircle(cx: 32.0, cy: 32.0, radius: 18.0, color: rgba(255.0, 215.0, 123.0))
    let shape23 = DashPath()
    shape23.moveTo(32.0, 19.0)
    shape23.lineTo(32.0, 32.0)
    shape23.lineTo(41.0, 37.0)
    canvas.strokePath(path: shape23, color: rgba(65.0, 65.0, 71.0), lineWidth: 4.0, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
}

private func sixIconLeft(canvas: DashCanvas, x: Double, y: Double, size: Double, iconAspect: Double) {
    canvas.save()
    sixIconTransform(canvas: canvas, x: x, y: y, size: size, iconAspect: iconAspect)
    canvas.fillCircle(cx: 32.0, cy: 32.0, radius: 30.5, color: rgba(39.0, 37.0, 45.0))
    canvas.fillCircle(cx: 32.0, cy: 32.0, radius: 27.5, color: rgba(65.0, 65.0, 71.0))
    let shape24 = DashPath()
    shape24.moveTo(48.0, 44.0)
    shape24.lineTo(48.0, 30.0)
    shape24.quadTo(48.0, 23.0, 40.0, 23.0)
    shape24.lineTo(28.0, 23.0)
    shape24.lineTo(28.0, 15.0)
    shape24.lineTo(13.0, 30.0)
    shape24.lineTo(28.0, 45.0)
    shape24.lineTo(28.0, 37.0)
    shape24.lineTo(36.0, 37.0)
    shape24.lineTo(36.0, 44.0)
    shape24.lineTo(48.0, 44.0)
    shape24.close()
    canvas.fillPath(path: shape24, color: rgba(119.0, 242.0, 217.0))
    canvas.restore()
}

private func sixIconRight(canvas: DashCanvas, x: Double, y: Double, size: Double, iconAspect: Double) {
    canvas.save()
    sixIconTransform(canvas: canvas, x: x, y: y, size: size, iconAspect: iconAspect)
    canvas.fillCircle(cx: 32.0, cy: 32.0, radius: 30.5, color: rgba(39.0, 37.0, 45.0))
    canvas.fillCircle(cx: 32.0, cy: 32.0, radius: 27.5, color: rgba(65.0, 65.0, 71.0))
    let shape25 = DashPath()
    shape25.moveTo(16.0, 44.0)
    shape25.lineTo(16.0, 30.0)
    shape25.quadTo(16.0, 23.0, 24.0, 23.0)
    shape25.lineTo(36.0, 23.0)
    shape25.lineTo(36.0, 15.0)
    shape25.lineTo(51.0, 30.0)
    shape25.lineTo(36.0, 45.0)
    shape25.lineTo(36.0, 37.0)
    shape25.lineTo(28.0, 37.0)
    shape25.lineTo(28.0, 44.0)
    shape25.lineTo(16.0, 44.0)
    shape25.close()
    canvas.fillPath(path: shape25, color: rgba(119.0, 242.0, 217.0))
    canvas.restore()
}

private func sixIconStar(canvas: DashCanvas, x: Double, y: Double, size: Double, iconAspect: Double, lit: Double, pop: Double) {
    canvas.save()
    sixIconTransform(canvas: canvas, x: x, y: y, size: size, iconAspect: iconAspect)
    let shape26 = DashPath()
    shape26.moveTo(32.0, 5.0)
    shape26.lineTo(40.0, 24.0)
    shape26.lineTo(60.0, 25.0)
    shape26.lineTo(45.0, 39.0)
    shape26.lineTo(50.0, 58.0)
    shape26.lineTo(32.0, 47.0)
    shape26.lineTo(14.0, 58.0)
    shape26.lineTo(19.0, 39.0)
    shape26.lineTo(4.0, 25.0)
    shape26.lineTo(24.0, 24.0)
    shape26.lineTo(32.0, 5.0)
    shape26.close()
    if lit <= 0.001 && pop <= 0.001 {
        canvas.fillPath(path: shape26, color: rgba(159.0, 24.0, 34.0))
        canvas.strokePath(path: shape26, color: rgba(57.0, 52.0, 56.0), lineWidth: 3.4, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    } else {
        if pop > 0.001 {
            let starScale = 1.0 + 0.12 * pop
            canvas.translate(dx: 32.0, dy: 32.0)
            canvas.scale(sx: starScale, sy: starScale)
            canvas.translate(dx: -32.0, dy: -32.0)
        }
        canvas.drawRadialGlow(
            cx: 32.0,
            cy: 32.0,
            radius: 34.0,
            innerColor: rgba(255.0, 57.0, 121.0, 0.28 * lit + 0.22 * pop),
            outerColor: rgba(255.0, 57.0, 121.0, 0.0)
        )
        let activeFill = mixColor(rgba(218.0, 32.0, 54.0), rgba(246.0, 52.0, 82.0), pop)
        let fillInk = mixColor(rgba(159.0, 24.0, 34.0), activeFill, lit)
        let activeStroke = mixColor(rgba(249.0, 237.0, 212.0), rgba(255.0, 246.0, 228.0), pop)
        let strokeInk = mixColor(rgba(57.0, 52.0, 56.0), activeStroke, lit)
        canvas.fillPath(path: shape26, color: fillInk)
        canvas.strokePath(path: shape26, color: strokeInk, lineWidth: 3.4 + 0.8 * lit + 0.6 * pop, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    }
    canvas.restore()
}

private func sixIconRider(canvas: DashCanvas, x: Double, y: Double, size: Double, iconAspect: Double, headingDeg: Double) {
    canvas.save()
    sixIconTransform(canvas: canvas, x: x, y: y, size: size, iconAspect: iconAspect)
    let shape27 = DashPath()
    let angle = headingDeg * DASH_PI / 180.0
    let c = dCos(angle)
    let s = dSin(angle)
    let vectorX: [Double] = [0.0, 23.0, 0.0, -23.0]
    let vectorY: [Double] = [-26.0, 23.0, 14.0, 23.0]
    shape27.moveTo(32.0 + 26.0 * s, 32.0 - 26.0 * c)
    for i in 1..<4 {
        let vx = vectorX[i]
        let vy = vectorY[i]
        shape27.lineTo(32.0 + vx * c - vy * s, 32.0 + vx * s + vy * c)
    }
    shape27.close()
    canvas.fillPath(path: shape27, color: rgba(255.0, 255.0, 255.0))
    canvas.strokePath(path: shape27, color: rgba(22.0, 19.0, 28.0), lineWidth: 4.0, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
}

private func sixIconDestination(canvas: DashCanvas, x: Double, y: Double, size: Double, iconAspect: Double) {
    canvas.save()
    sixIconTransform(canvas: canvas, x: x, y: y, size: size, iconAspect: iconAspect)
    let shape28 = DashPath()
    shape28.moveTo(32.0, 8.0)
    shape28.lineTo(55.0, 32.0)
    shape28.lineTo(32.0, 56.0)
    shape28.lineTo(9.0, 32.0)
    shape28.lineTo(32.0, 8.0)
    shape28.close()
    canvas.fillPath(path: shape28, color: rgba(255.0, 215.0, 123.0))
    canvas.strokePath(path: shape28, color: rgba(39.0, 37.0, 45.0), lineWidth: 4.0, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
    canvas.restore()
}
