// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// MARK: - Standard Pluggable Widgets & Dual-Mode Slot Resolvers
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.
//
// Standardizes:
//   1) `MetricKind` & `resolveMetricSlot`: Spec §5.1 BLE <-> GPS-only slot resolution (zero Altitude/Duration/Gears).
//   2) `drawSharedLoadReadoutWidget`: Spec §5.3 shared Integer-Watt Power <-> Longitudinal G-Force crossfade readout.
//   3) `drawCruiseWingWidget`: Borderless cruise telemetry wing for `stage.upperAltSlot` when navigation is hidden.

public enum MetricKind: String, Equatable, Sendable {
    case tripDistance
    case maxSpeed
    case avgSpeed
    case vehicleBattery
    case batteryVoltage
    case vehicleRange
    case peakPower
    case clock
    case sourceStatus
    case compassHeading
    case phoneBattery
}

public struct ResolvedMetricSlot: Equatable, Sendable {
    public let kind: MetricKind
    public let label: String
    public let value: String
    public let unit: String
    public let color: DashColor
    public let isPlaceholder: Bool
}

public func formatSingleMetric(
    kind: MetricKind,
    ctx: DashThemeContext,
    pal: DashThemePalette
) -> ResolvedMetricSlot {
    let s = ctx.s
    let bat = ctx.battery
    if kind == MetricKind.tripDistance {
        let km = dMax(0.0, s.displayedTripDistanceKm)
        let valStr = km >= 100.0 ? fmt1(km) : fmt1(km)
        return ResolvedMetricSlot(kind: kind, label: "里程", value: valStr, unit: "km", color: pal.textPrimary, isPlaceholder: false)
    } else if kind == MetricKind.maxSpeed {
        return ResolvedMetricSlot(kind: kind, label: "极速", value: fmt1(dMax(0.0, s.maxSpeedKmh)), unit: "km/h", color: pal.accentWarn, isPlaceholder: false)
    } else if kind == MetricKind.avgSpeed {
        return ResolvedMetricSlot(kind: kind, label: "均速", value: fmt1(dMax(0.0, s.avgSpeedKmh)), unit: "km/h", color: pal.accentSecondary, isPlaceholder: false)
    } else if kind == MetricKind.vehicleBattery {
        if let pct = bat.percent {
            let col = pct <= 15 ? pal.accentDanger : (pct <= 28 ? pal.accentWarn : pal.accentRegen)
            return ResolvedMetricSlot(kind: kind, label: bat.tag, value: "\(pct)", unit: "%", color: col, isPlaceholder: false)
        } else {
            if let vt = bat.voltageText {
                return ResolvedMetricSlot(kind: kind, label: "电压", value: vt, unit: "", color: pal.accentPrimary, isPlaceholder: false)
            } else {
                return ResolvedMetricSlot(kind: kind, label: "电量", value: "--", unit: "", color: pal.textMuted, isPlaceholder: true)
            }
        }
    } else if kind == MetricKind.batteryVoltage {
        if let v = bat.voltageVolts {
            return ResolvedMetricSlot(kind: kind, label: "电压", value: fmt1(v), unit: "V", color: pal.accentPrimary, isPlaceholder: false)
        } else {
            return ResolvedMetricSlot(kind: kind, label: "电压", value: "--", unit: "", color: pal.textMuted, isPlaceholder: true)
        }
    } else if kind == MetricKind.vehicleRange {
        if let rng = s.vehicleRangeKm {
            return ResolvedMetricSlot(kind: kind, label: "续航", value: fmt1(dMax(0.0, rng)), unit: "km", color: pal.textPrimary, isPlaceholder: false)
        } else {
            return ResolvedMetricSlot(kind: kind, label: "续航", value: "--", unit: "", color: pal.textMuted, isPlaceholder: true)
        }
    } else if kind == MetricKind.peakPower {
        let pk = dMax(s.peakPowerWatts, dMax(0.0, s.vehiclePowerWatts ?? 0.0))
        if pk >= 15.0 {
            return ResolvedMetricSlot(kind: kind, label: "峰值功率", value: "\(roundInt(pk))", unit: "W", color: pal.accentWarn, isPlaceholder: false)
        } else {
            return ResolvedMetricSlot(kind: kind, label: "峰值功率", value: "--", unit: "", color: pal.textMuted, isPlaceholder: true)
        }
    } else if kind == MetricKind.clock {
        return ResolvedMetricSlot(kind: kind, label: "时间", value: snapshotClockText(s), unit: "", color: pal.textPrimary, isPlaceholder: false)
    } else if kind == MetricKind.sourceStatus {
        let info = sourceIndicator(s: s, darkStyle: pal.isDark)
        return ResolvedMetricSlot(kind: kind, label: "信号", value: info.label, unit: "", color: info.color, isPlaceholder: false)
    } else if kind == MetricKind.phoneBattery {
        if s.batteryLevel >= 0.0 {
            let ph = iClamp(roundInt(s.batteryLevel * 100.0), 0, 100)
            let col = ph <= 20 ? pal.accentWarn : pal.accentRegen
            return ResolvedMetricSlot(kind: kind, label: "手机电量", value: "\(ph)", unit: "%", color: col, isPlaceholder: false)
        } else {
            return ResolvedMetricSlot(kind: kind, label: "手机电量", value: "--", unit: "", color: pal.textMuted, isPlaceholder: true)
        }
    } else {
        let deg = iMax(0, roundInt(s.headingDegrees)) % 360
        return ResolvedMetricSlot(kind: kind, label: "航向", value: "\(s.compassLabel) \(deg)°", unit: "", color: pal.textSecondary, isPlaceholder: false)
    }
}

/// Resolves a telemetry slot strictly obeying Spec §5.1:
/// - In BLE mode (`signals.hasBLEMode`): keeps `blePrimary` steady (even if temporarily `--`) so layout never jumps mid-ride,
///   unless `blePrimary` is battery/voltage and a non-BLE battery source (e.g. Xiaoha/BMS) is already providing data.
/// - In GPS-only mode (`!signals.hasBLEMode`): cleanly falls back to `gpsFallback` if `blePrimary` has no data.
public func resolveMetricSlot(
    blePrimary: MetricKind,
    gpsFallback: MetricKind,
    ctx: DashThemeContext,
    pal: DashThemePalette
) -> ResolvedMetricSlot {
    let primaryItem = formatSingleMetric(kind: blePrimary, ctx: ctx, pal: pal)
    if !primaryItem.isPlaceholder {
        return primaryItem
    }
    if ctx.signals.hasBLEMode {
        return primaryItem
    }
    return formatSingleMetric(kind: gpsFallback, ctx: ctx, pal: pal)
}

/// Pluggable shared Motor Power (`W`) <-> Longitudinal G-Force (`G`) crossfade readout widget (Spec §5.3).
public func drawSharedLoadReadoutWidget(
    canvas: DashCanvas,
    slot: SlotPlacement,
    ctx: DashThemeContext,
    pal: DashThemePalette,
    skew: Double,
    showSubtitle: Bool
) {
    guard slot.isVisible else { return }
    let r = slot.rect
    let a = dClamp(slot.alpha, 0.0, 1.0)
    let m = ctx.metrics
    let pm = dClamp(ctx.fx.powerMix, 0.0, 1.0) * a
    let gm = dClamp(1.0 - ctx.fx.powerMix, 0.0, 1.0) * a

    let isRegen = ctx.fx.loadRegenFrac > 0.02 && ctx.fx.loadRegenFrac >= ctx.fx.loadOutFrac
    let fill = isRegen ? ctx.fx.loadRegenFrac : ctx.fx.loadOutFrac
    let redHot = isRegen ? 0.0 : dClamp((fill - 0.72) / 0.28, 0.0, 1.0)

    if pm > 0.02 {
        let w = ctx.s.vehiclePowerWatts ?? ctx.fx.lastValidPowerWatts
        let rw = roundInt(w)
        let valText = "\(rw)"
        let valColor = w < -40.0
            ? lightenColor(pal.accentRegen, 0.22)
            : mixColor(mixColor(pal.textPrimary, pal.accentWarn, dClamp((fill - 0.48) / 0.30, 0.0, 1.0)), pal.accentDanger, redHot)
        let glowCol = w < -40.0 ? pal.accentRegen : mixColor(pal.accentPrimary, pal.accentDanger, redHot)

        let isWide = (rw >= 1000) || (rw <= -100)
        let fontSz = mSp(m, isWide ? 48.0 : 54.0) * slot.scale
        let unitSz = mSp(m, 19.0) * slot.scale
        let anchorX = r.midX + (isWide ? mPx(m, 38.0) : mPx(m, 26.0))
        let valY = showSubtitle ? (r.y + r.height * 0.42) : r.midY

        canvas.drawText(
            text: valText,
            x: anchorX,
            y: valY,
            size: fontSz,
            weight: DashFontWeight.heavy,
            color: withAlpha(valColor, pm),
            align: DashTextAlign.right,
            monoDigits: true,
            glowColor: withAlpha(glowCol, 0.38 * pm),
            skew: skew,
            kern: -1.0
        )
        canvas.drawText(
            text: "W",
            x: anchorX + mPx(m, 7.0),
            y: valY + fontSz * 0.16,
            size: unitSz,
            weight: DashFontWeight.bold,
            color: withAlpha(pal.textSecondary, pm),
            align: DashTextAlign.left,
            skew: skew * 0.7
        )

        if showSubtitle {
            let peakW = roundInt(dMax(ctx.s.peakPowerWatts, dMax(0.0, w)))
            let subText = w < -40.0 ? "动能回收" : (peakW >= 50 ? "实时功率 · 峰值 \(peakW)W" : "实时功率")
            canvas.drawText(
                text: subText,
                x: r.midX,
                y: r.maxY - mPx(m, 8.0),
                size: mSp(m, 13.0),
                weight: DashFontWeight.bold,
                color: withAlpha(pal.textMuted, pm),
                align: DashTextAlign.center,
                monoDigits: true
            )
        }
    }

    if gm > 0.02 {
        let g = ctx.s.longitudinalG
        let gText = dAbs(g) < 0.03 ? "0.00" : fmtSigned2(g)
        let gColor = g < -0.04
            ? lightenColor(pal.accentDanger, 0.20)
            : mixColor(pal.textPrimary, pal.accentWarn, dClamp((fill - 0.5) / 0.5, 0.0, 1.0))
        let gGlow = g < -0.04 ? pal.accentDanger : pal.accentPrimary
        let fontSz = mSp(m, 46.0) * slot.scale
        let unitSz = mSp(m, 19.0) * slot.scale
        let anchorX = r.midX + mPx(m, 34.0)
        let valY = showSubtitle ? (r.y + r.height * 0.42) : r.midY

        canvas.drawText(
            text: gText,
            x: anchorX,
            y: valY,
            size: fontSz,
            weight: DashFontWeight.heavy,
            color: withAlpha(gColor, gm),
            align: DashTextAlign.right,
            monoDigits: true,
            glowColor: withAlpha(gGlow, 0.36 * gm),
            skew: skew,
            kern: -0.8
        )
        canvas.drawText(
            text: "G",
            x: anchorX + mPx(m, 7.0),
            y: valY + fontSz * 0.16,
            size: unitSz,
            weight: DashFontWeight.bold,
            color: withAlpha(pal.textSecondary, gm),
            align: DashTextAlign.left,
            skew: skew * 0.7
        )

        if showSubtitle {
            let gSub = g < -0.04
                ? "减速制动 · 峰值 \(fmt2(ctx.fx.gPeak))G"
                : (ctx.fx.gPeak >= 0.05 ? "纵向加速 · 峰值 \(fmt2(ctx.fx.gPeak))G" : "纵向加速度")
            canvas.drawText(
                text: gSub,
                x: r.midX,
                y: r.maxY - mPx(m, 8.0),
                size: mSp(m, 13.0),
                weight: DashFontWeight.bold,
                color: withAlpha(pal.textMuted, gm),
                align: DashTextAlign.center,
                monoDigits: true
            )
        }
    }
}

/// Pluggable Cruise Telemetry Wing for `stage.upperAltSlot` when navigation is inactive (`navMix -> 0`).
/// Displays live telemetry source badge, compass heading tape, and a smooth 60-sample velocity trend ribbon.
public func drawCruiseWingWidget(
    canvas: DashCanvas,
    slot: SlotPlacement,
    ctx: DashThemeContext,
    pal: DashThemePalette
) {
    guard slot.isVisible else { return }
    let box = slot.rect
    let a = dClamp(slot.alpha, 0.0, 1.0)
    let m = ctx.metrics
    let s = ctx.s

    let accent = pal.accentPrimary
    let topTickY = box.y + mPx(m, 4.0)
    canvas.drawLine(
        x1: box.x,
        y1: topTickY,
        x2: box.x + box.width * 0.36,
        y2: topTickY,
        color: withAlpha(accent, 0.55 * a),
        width: mLine(m, 2.0),
        cap: DashLineCap.round
    )

    // 1. Live Telemetry Source Indicator
    let src = sourceIndicator(s: s, darkStyle: pal.isDark)
    let row1Y = box.y + box.height * 0.16
    canvas.fillCircle(cx: box.x + mPx(m, 6.0), cy: row1Y, radius: mPx(m, 4.2), color: withAlpha(src.color, a))
    canvas.drawText(
        text: src.label,
        x: box.x + mPx(m, 17.0),
        y: row1Y,
        size: mSp(m, 14.0),
        weight: DashFontWeight.bold,
        color: withAlpha(pal.textSecondary, a),
        align: DashTextAlign.left,
        monoDigits: true
    )

    // 2. Crisp Heading & Compass Readout
    let deg = iMax(0, roundInt(s.headingDegrees)) % 360
    let headY = box.y + box.height * 0.39
    canvas.drawText(
        text: s.compassLabel,
        x: box.x,
        y: headY,
        size: mSp(m, 28.0),
        weight: DashFontWeight.heavy,
        color: withAlpha(pal.textPrimary, a),
        align: DashTextAlign.left,
        glowColor: withAlpha(accent, 0.25 * a)
    )
    canvas.drawText(
        text: "\(fmtDeg3(toDouble(deg)))°",
        x: box.maxX,
        y: headY + mPx(m, 2.0),
        size: mSp(m, 20.0),
        weight: DashFontWeight.heavy,
        color: withAlpha(accent, a),
        align: DashTextAlign.right,
        monoDigits: true
    )

    // Subtle compass ruler ticks
    let rulerY = box.y + box.height * 0.54
    let ticks = 9
    let fracShift = dRem(dMax(0.0, s.headingDegrees), 15.0) / 15.0
    for i in 0..<ticks {
        let u = (toDouble(i) + 0.5 - fracShift * 0.5) / toDouble(ticks)
        if u >= 0.02 && u <= 0.98 {
            let tx = box.x + box.width * u
            let isCenter = (i == ticks / 2)
            let th = isCenter ? mPx(m, 8.0) : mPx(m, 4.5)
            let col = isCenter ? withAlpha(accent, 0.90 * a) : withAlpha(pal.textMuted, 0.36 * a)
            canvas.drawLine(x1: tx, y1: rulerY - th * 0.5, x2: tx, y2: rulerY + th * 0.5, color: col, width: mLine(m, isCenter ? 2.2 : 1.5), cap: DashLineCap.round)
        }
    }

    // 3. Velocity Trend Sparkline Wave (low-priority gap filler per Spec §3.1, only mounted when Nav is hidden!)
    let chartTop = box.y + box.height * 0.65
    let chartBot = box.maxY - mPx(m, 18.0)
    let chartH = dMax(18.0, chartBot - chartTop)
    canvas.drawLine(
        x1: box.x, y1: chartBot,
        x2: box.maxX, y2: chartBot,
        color: withAlpha(pal.trackFill, 0.90 * a),
        width: mLine(m, 1.6),
        cap: DashLineCap.round
    )

    let hist = s.speedHistory
    let count = hist.count
    let maxS = dMax(25.0, s.maxScaleKmh)
    if count >= 2 {
        let spark = DashPath()
        let fillPath = DashPath()
        var lastX = box.x
        var lastY = chartBot
        for idx in 0..<count {
            let u = toDouble(idx) / toDouble(count - 1)
            let x = box.x + box.width * u
            let vFrac = dClamp(hist[idx] / maxS, 0.0, 1.0)
            let y = chartBot - chartH * vFrac
            if idx == 0 {
                spark.moveTo(x, y)
                fillPath.moveTo(x, chartBot)
                fillPath.lineTo(x, y)
            } else {
                spark.lineTo(x, y)
                fillPath.lineTo(x, y)
            }
            lastX = x
            lastY = y
        }
        fillPath.lineTo(lastX, chartBot)
        fillPath.close()

        canvas.save()
        canvas.clipPath(path: fillPath, evenOdd: false)
        canvas.fillLinearGradient(
            rect: DashRect(x: box.x, y: chartTop, width: box.width, height: chartH + 2.0),
            x1: box.midX, y1: chartTop, x2: box.midX, y2: chartBot,
            colors: [withAlpha(accent, 0.28 * a), withAlpha(accent, 0.0)],
            locations: [0.0, 1.0]
        )
        canvas.restore()

        canvas.strokePath(
            path: spark,
            color: withAlpha(accent, 0.90 * a),
            lineWidth: mLine(m, 2.2),
            cap: DashLineCap.round,
            join: DashLineJoin.round,
            dash: nil
        )
        canvas.fillCircle(cx: lastX, cy: lastY, radius: mPx(m, 3.0), color: rgba(255.0, 255.0, 255.0, a))
    }

    canvas.drawText(
        text: "速度趋势",
        x: box.x,
        y: box.maxY - mPx(m, 4.0),
        size: mSp(m, 12.0),
        weight: DashFontWeight.bold,
        color: withAlpha(pal.textMuted, 0.85 * a),
        align: DashTextAlign.left
    )
}

/// Returns true when tire pressure & temperature telemetry is active or cross-fading,
/// allowing themes to prioritize TPMS over optional secondary ride statistics (Spec v3.1).
public func hasPriorityTirePressure(_ ctx: DashThemeContext) -> Bool {
    return ctx.fx.tireMix > 0.02
}

private func tireAlertLevel(pressureBar: Double?, tempC: Double?) -> Int {
    let p = pressureBar ?? 2.4
    let t = tempC ?? 25.0
    if (pressureBar != nil && (p < 1.55 || p > 3.35)) || (tempC != nil && t >= 62.0) {
        return 2
    }
    if (pressureBar != nil && (p < 1.85 || p > 3.10)) || (tempC != nil && t >= 52.0) {
        return 1
    }
    return 0
}

private func drawCompactWheelTireInline(
    canvas: DashCanvas,
    rect: DashRect,
    wheelTag: String,
    pressureBar: Double?,
    tempC: Double?,
    m: DashScaleMetrics,
    pal: DashThemePalette,
    alpha: Double,
    spreadFullRow: Bool
) {
    let alertLv = tireAlertLevel(pressureBar: pressureBar, tempC: tempC)
    let dotCol: DashColor
    let numCol: DashColor
    if alertLv == 2 {
        dotCol = pal.accentDanger
        numCol = pal.accentDanger
    } else if alertLv == 1 {
        dotCol = pal.accentWarn
        numCol = pal.accentWarn
    } else {
        dotCol = pal.accentPrimary
        numCol = pal.textPrimary
    }

    let pStr = pressureBar != nil ? fmt1(pressureBar ?? 0.0) : "--"
    let tStr = tempC != nil ? "\(roundInt(tempC ?? 0.0))°C" : "--°C"
    let cy = rect.midY
    let dotR = mPx(m, 3.0)
    let x0 = rect.x

    canvas.fillCircle(
        cx: x0 + dotR + mWx(m, 1.0),
        cy: cy,
        radius: dotR,
        color: withAlpha(dotCol, (alertLv > 0 ? 1.0 : 0.88) * alpha)
    )
    let tagX = x0 + dotR * 2.0 + mWx(m, 4.5)
    let isTight = !spreadFullRow && rect.width < mSp(m, 17.5) * 4.95
    let tagSp = isTight ? mSp(m, 12.2) : mSp(m, 13.5)
    let pSp = isTight ? mSp(m, 16.0) : mSp(m, 17.5)
    let tSp = isTight ? mSp(m, 12.0) : mSp(m, 13.5)

    canvas.drawText(
        text: wheelTag,
        x: tagX,
        y: cy,
        size: tagSp,
        weight: DashFontWeight.heavy,
        color: withAlpha(alertLv > 0 ? dotCol : pal.textMuted, alpha),
        align: DashTextAlign.left,
        monoDigits: true
    )

    let pX = tagX + tagSp * 0.96
    canvas.drawText(
        text: pStr,
        x: pX,
        y: cy,
        size: pSp,
        weight: DashFontWeight.heavy,
        color: withAlpha(numCol, alpha),
        align: DashTextAlign.left,
        monoDigits: true
    )

    if spreadFullRow {
        canvas.drawText(
            text: tStr,
            x: rect.maxX,
            y: cy,
            size: tSp,
            weight: DashFontWeight.bold,
            color: withAlpha(alertLv > 0 && (tempC ?? 25.0) >= 52.0 ? dotCol : pal.textSecondary, 0.92 * alpha),
            align: DashTextAlign.right,
            monoDigits: true
        )
    } else {
        let tX = pX + pSp * 2.02
        canvas.drawText(
            text: tStr,
            x: tX,
            y: cy + mHy(m, 0.5),
            size: tSp,
            weight: DashFontWeight.bold,
            color: withAlpha(alertLv > 0 && (tempC ?? 25.0) >= 52.0 ? dotCol : pal.textSecondary, 0.92 * alpha),
            align: DashTextAlign.left,
            monoDigits: true
        )
    }
}

/// Pluggable high-priority frameless Front & Rear Tire Pressure + Temperature (`°C`) widget (Spec v3.3).
/// - Strictly frameless and omits the redundant `bar` unit string (`● F 2.4 25°C  ● R 2.6 30°C`).
/// - Uses clearly legible yet subordinate typography (`~17.5pt` value, `~13.5pt` wheel/temp) so speed & power stay dominant.
/// - Automatically hides with 0 pixels when the vehicle does not report TPMS (`ctx.fx.tireMix <= 0.02`).
public func drawTirePressureWidget(
    canvas: DashCanvas,
    rect: DashRect,
    ctx: DashThemeContext,
    pal: DashThemePalette,
    showFrame: Bool
) {
    let alpha = dClamp(ctx.fx.tireMix, 0.0, 1.0)
    guard alpha > 0.02 && rect.width > 42.0 && rect.height > 10.0 else { return }
    let m = ctx.metrics
    let tp = ctx.effectiveTires

    canvas.save()
    canvas.clipRect(rect: rect)

    let minWheelW = mPx(m, 6.0) + mWx(m, 4.5) + mSp(m, 12.2) * 0.96 + mSp(m, 16.0) * 2.02 + mSp(m, 12.0) * 2.55
    let twoWheelMinW = minWheelW * 2.0 + mWx(m, 8.0)
    let canFitSingleRow = rect.width >= twoWheelMinW || rect.height < mSp(m, 16.0) * 1.85
    if canFitSingleRow {
        let gap = rect.width >= twoWheelMinW + mWx(m, 12.0) ? mWx(m, 10.0) : mWx(m, 6.0)
        let halfW = dMax(24.0, (rect.width - gap) * 0.5)
        let frontRect = DashRect(x: rect.x, y: rect.y, width: halfW, height: rect.height)
        let rearRect = DashRect(x: rect.x + halfW + gap, y: rect.y, width: halfW, height: rect.height)
        drawCompactWheelTireInline(
            canvas: canvas,
            rect: frontRect,
            wheelTag: "F",
            pressureBar: tp.frontPressureBar,
            tempC: tp.frontTemperatureC,
            m: m,
            pal: pal,
            alpha: alpha,
            spreadFullRow: false
        )
        drawCompactWheelTireInline(
            canvas: canvas,
            rect: rearRect,
            wheelTag: "R",
            pressureBar: tp.rearPressureBar,
            tempC: tp.rearTemperatureC,
            m: m,
            pal: pal,
            alpha: alpha,
            spreadFullRow: false
        )
    } else {
        let rowH = dMin(mHy(m, 20.5), rect.height * 0.48)
        let rowGap = dClamp(rect.height * 0.08, mHy(m, 2.0), mHy(m, 6.0))
        let r1Y = rect.midY - rowH - rowGap * 0.5
        let r2Y = rect.midY + rowGap * 0.5
        let frontRect = DashRect(x: rect.x, y: r1Y, width: rect.width, height: rowH)
        let rearRect = DashRect(x: rect.x, y: r2Y, width: rect.width, height: rowH)
        drawCompactWheelTireInline(
            canvas: canvas,
            rect: frontRect,
            wheelTag: "F",
            pressureBar: tp.frontPressureBar,
            tempC: tp.frontTemperatureC,
            m: m,
            pal: pal,
            alpha: alpha,
            spreadFullRow: true
        )
        drawCompactWheelTireInline(
            canvas: canvas,
            rect: rearRect,
            wheelTag: "R",
            pressureBar: tp.rearPressureBar,
            tempC: tp.rearTemperatureC,
            m: m,
            pal: pal,
            alpha: alpha,
            spreadFullRow: true
        )
    }

    canvas.restore()
}
