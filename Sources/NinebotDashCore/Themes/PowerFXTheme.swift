// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// MARK: - Shared "Adrenaline" Motor Power FX (Cross-Platform Theme Source)
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.

public final class PowerFXState {
    public var holdWatts: Double = 0.0
    public var holdStamp: Double = 0.0
    public var lastStamp: Double = -1.0
    public var lastWatts: Double? = nil
    public var lastPeakWatts: Double = -1.0
    public var lastPeakRegenWatts: Double = 1.0
    public var cached: PowerReading? = nil

    public init() {}
}

public enum PowerLevel: String, Equatable, Sendable {
    case unavailable
    case idle
    case regen
    case eco
    case sport
    case boost
    case max

    public var tag: String {
        switch self {
        case PowerLevel.unavailable: return "--"
        case PowerLevel.idle: return "待命"
        case PowerLevel.regen: return "回收"
        case PowerLevel.eco: return "经济"
        case PowerLevel.sport: return "运动"
        case PowerLevel.boost: return "推背"
        case PowerLevel.max: return "全力"
        }
    }

    public var en: String {
        switch self {
        case PowerLevel.unavailable: return "--"
        case PowerLevel.idle: return "IDLE"
        case PowerLevel.regen: return "REGEN"
        case PowerLevel.eco: return "ECO"
        case PowerLevel.sport: return "SPORT"
        case PowerLevel.boost: return "BOOST"
        case PowerLevel.max: return "MAX"
        }
    }
}

public struct PowerReading: Equatable, Sendable {
    public let watts: Double?
    public let outputScale: Double
    public let regenScale: Double
    public let outputFrac: Double
    public let regenFrac: Double
    public let holdFrac: Double
    public let level: PowerLevel
    public let flash: Double

    public var isRegen: Bool { level == PowerLevel.regen }
    public var isOutput: Bool { outputFrac > 0.004 }
}

public struct PowerValueText: Equatable, Sendable {
    public let value: String
    public let unit: String
}

public struct ColorStop: Equatable, Sendable {
    public let pos: Double
    public let r: Double
    public let g: Double
    public let b: Double
}

/// Adaptive output power ceiling that floats monotonically with the highest observed power
/// across all vehicle power classes (500 W commuter up to 20 kW+ modified builds).
public func adaptivePowerOutputScale(_ peakWatts: Double) -> Double {
    if peakWatts <= 500.0 {
        return 500.0
    }
    if peakWatts <= 1000.0 {
        return ceilDouble(peakWatts / 100.0) * 100.0
    }
    if peakWatts <= 2500.0 {
        return ceilDouble(peakWatts / 250.0) * 250.0
    }
    if peakWatts <= 10000.0 {
        return ceilDouble(peakWatts / 500.0) * 500.0
    }
    return ceilDouble(peakWatts / 1000.0) * 1000.0
}

/// Adaptive regen power ceiling that floats monotonically with the highest observed regeneration.
public func adaptivePowerRegenScale(_ peakRegenAbsWatts: Double) -> Double {
    if peakRegenAbsWatts <= 200.0 {
        return 200.0
    }
    if peakRegenAbsWatts <= 1000.0 {
        return ceilDouble(peakRegenAbsWatts / 100.0) * 100.0
    }
    if peakRegenAbsWatts <= 3000.0 {
        return ceilDouble(peakRegenAbsWatts / 250.0) * 250.0
    }
    return ceilDouble(peakRegenAbsWatts / 500.0) * 500.0
}

public func computePowerReading(state: PowerFXState, s: TelemetrySnapshot) -> PowerReading {
    let now = snapshotClockSec(s)
    if let cached = state.cached {
        if state.lastStamp == now
            && state.lastWatts == s.vehiclePowerWatts
            && state.lastPeakWatts == s.peakPowerWatts
            && state.lastPeakRegenWatts == s.peakRegenWatts {
            return cached
        }
    }

    let w = s.vehiclePowerWatts
    let outW = dMax(0.0, w ?? 0.0)
    let prev = state.lastStamp
    if prev > 0.0 && now > prev && (now - prev) < 2.0 {
        let dt = now - prev
        if outW >= state.holdWatts {
            state.holdWatts = outW
            state.holdStamp = now
        } else if (now - state.holdStamp) > 0.9 {
            state.holdWatts = dMax(outW, state.holdWatts - 2600.0 * dt)
        }
    } else {
        state.holdWatts = outW
        state.holdStamp = now
    }

    let peakCandidate = dMax(dMax(s.peakPowerWatts, outW), state.holdWatts)
    let outputScale = adaptivePowerOutputScale(peakCandidate)
    let regenCandidate = dAbs(dMin(s.peakRegenWatts, w ?? 0.0))
    let regenScale = adaptivePowerRegenScale(regenCandidate)

    var outputFrac = 0.0
    var regenFrac = 0.0
    let level: PowerLevel
    if let actualW = w {
        if actualW > 15.0 {
            outputFrac = dMin(actualW / outputScale, 1.0)
            if outputFrac < 0.30 {
                level = PowerLevel.eco
            } else if outputFrac < 0.60 {
                level = PowerLevel.sport
            } else if outputFrac < 0.85 {
                level = PowerLevel.boost
            } else {
                level = PowerLevel.max
            }
        } else if actualW < -15.0 {
            regenFrac = dMin(dAbs(actualW) / regenScale, 1.0)
            level = PowerLevel.regen
        } else {
            level = PowerLevel.idle
        }
    } else {
        level = PowerLevel.unavailable
    }

    let holdFrac = dMin(state.holdWatts / outputScale, 1.0)
    let flash = level == PowerLevel.max ? (0.5 + 0.5 * dSin(now * 2.0 * DASH_PI * 3.0)) : 0.0

    let reading = PowerReading(
        watts: w,
        outputScale: outputScale,
        regenScale: regenScale,
        outputFrac: outputFrac,
        regenFrac: regenFrac,
        holdFrac: holdFrac,
        level: level,
        flash: flash
    )
    state.lastStamp = now
    state.lastWatts = w
    state.lastPeakWatts = s.peakPowerWatts
    state.lastPeakRegenWatts = s.peakRegenWatts
    state.cached = reading
    return reading
}

public func splitPowerValue(_ watts: Double?) -> PowerValueText {
    guard let w = watts else {
        return PowerValueText(value: "--", unit: "W")
    }
    let rounded = roundInt(w)
    if iMax(rounded, -rounded) >= 1000 {
        return PowerValueText(value: fmt1(toDouble(rounded) / 1000.0), unit: "kW")
    }
    return PowerValueText(value: "\(rounded)", unit: "W")
}

public func powerRegenColor(dark: Bool = true, alpha: Double = 1.0) -> DashColor {
    if dark {
        return rgba(60.0, 235.0, 140.0, alpha)
    } else {
        return rgba(14.0, 159.0, 110.0, alpha)
    }
}

public func powerHeatColor(_ t: Double, dark: Bool = true, alpha: Double = 1.0) -> DashColor {
    let stops: [ColorStop] = dark
        ? [
            ColorStop(pos: 0.00, r: 0.0, g: 214.0, b: 255.0),
            ColorStop(pos: 0.40, r: 255.0, g: 206.0, b: 40.0),
            ColorStop(pos: 0.68, r: 255.0, g: 118.0, b: 20.0),
            ColorStop(pos: 0.88, r: 255.0, g: 40.0, b: 52.0),
            ColorStop(pos: 1.00, r: 255.0, g: 56.0, b: 140.0)
        ]
        : [
            ColorStop(pos: 0.00, r: 0.0, g: 110.0, b: 255.0),
            ColorStop(pos: 0.18, r: 0.0, g: 170.0, b: 235.0),
            ColorStop(pos: 0.45, r: 245.0, g: 175.0, b: 0.0),
            ColorStop(pos: 0.75, r: 235.0, g: 90.0, b: 15.0),
            ColorStop(pos: 1.00, r: 214.0, g: 28.0, b: 40.0)
        ]
    let x = dClamp(t, 0.0, 1.0)
    for i in 1..<stops.count {
        if x <= stops[i].pos {
            let a = stops[i - 1]
            let b = stops[i]
            let k = (x - a.pos) / dMax(0.0001, b.pos - a.pos)
            return rgba(a.r + (b.r - a.r) * k, a.g + (b.g - a.g) * k, a.b + (b.b - a.b) * k, alpha)
        }
    }
    let last = stops[stops.count - 1]
    return rgba(last.r, last.g, last.b, alpha)
}

public func powerAccent(_ r: PowerReading, dark: Bool = true) -> DashColor {
    if r.isOutput {
        return powerHeatColor(r.outputFrac, dark: dark)
    }
    if r.isRegen {
        return powerRegenColor(dark: dark)
    }
    return dark ? rgba(150.0, 170.0, 195.0) : rgba(90.0, 104.0, 128.0)
}

public func drawPowerArc(
    canvas: DashCanvas,
    cx: Double,
    cy: Double,
    radius: Double,
    lineWidth: Double,
    startDeg: Double,
    regenSweep: Double,
    outputSweep: Double,
    segments: Int,
    reading: PowerReading,
    dark: Bool = true
) {
    let zero = startDeg + regenSweep
    let dimTrack = dark ? rgba(255.0, 255.0, 255.0, 0.08) : rgba(30.0, 45.0, 70.0, 0.10)
    let regenW = lineWidth * 0.55

    // Regen sector
    canvas.drawArc(
        cx: cx, cy: cy, radius: radius,
        startDeg: startDeg, endDeg: zero - 2.0,
        color: powerRegenColor(dark: dark, alpha: dark ? 0.16 : 0.18),
        lineWidth: regenW, cap: DashLineCap.butt
    )
    if reading.regenFrac > 0.01 {
        canvas.save()
        if dark {
            canvas.setShadow(blur: 8.0, color: powerRegenColor(dark: true, alpha: 0.6))
        }
        canvas.drawArc(
            cx: cx, cy: cy, radius: radius,
            startDeg: zero - 2.0 - reading.regenFrac * (regenSweep - 2.0),
            endDeg: zero - 2.0,
            color: powerRegenColor(dark: dark),
            lineWidth: regenW, cap: DashLineCap.butt
        )
        canvas.restore()
    }

    // Output segments
    let segSpan = outputSweep / toDouble(segments)
    let gap = dMin(2.4, segSpan * 0.28)
    let lit = reading.isOutput ? iMin(segments, iMax(1, ceilInt(reading.outputFrac * toDouble(segments)))) : 0
    let holdIdx = reading.holdFrac > 0.01 ? iMin(segments - 1, ceilInt(reading.holdFrac * toDouble(segments)) - 1) : -1

    for i in 0..<segments {
        let a0 = zero + toDouble(i) * segSpan + gap * 0.5
        let a1 = zero + toDouble(i + 1) * segSpan - gap * 0.5
        let t = toDouble(i + 1) / toDouble(segments)
        let lw = lineWidth * (0.72 + 0.56 * t)
        if i < lit {
            let base = powerHeatColor(t, dark: dark)
            let head = toDouble(iMax(0, 3 - (lit - 1 - i))) / 3.0
            let col = dark ? lightenColor(base, head * 0.45 + reading.flash * 0.25) : base
            if dark {
                canvas.drawArc(
                    cx: cx, cy: cy, radius: radius,
                    startDeg: a0, endDeg: a1,
                    color: withAlpha(base, 0.16 + 0.30 * reading.outputFrac),
                    lineWidth: lw * 1.9, cap: DashLineCap.butt
                )
            }
            canvas.drawArc(
                cx: cx, cy: cy, radius: radius,
                startDeg: a0, endDeg: a1,
                color: col, lineWidth: lw, cap: DashLineCap.butt
            )
        } else if i == holdIdx {
            let hc = dark ? rgba(255.0, 255.0, 255.0, 0.92) : powerHeatColor(t, dark: false)
            canvas.drawArc(
                cx: cx, cy: cy, radius: radius,
                startDeg: a0, endDeg: a1,
                color: hc, lineWidth: lw, cap: DashLineCap.butt
            )
        } else {
            canvas.drawArc(
                cx: cx, cy: cy, radius: radius,
                startDeg: a0, endDeg: a1,
                color: dimTrack, lineWidth: lw, cap: DashLineCap.butt
            )
        }
    }

    // Zero notch
    let zr = zero * DASH_PI / 180.0
    canvas.drawLine(
        x1: cx + dCos(zr) * (radius - lineWidth),
        y1: cy + dSin(zr) * (radius - lineWidth),
        x2: cx + dCos(zr) * (radius + lineWidth),
        y2: cy + dSin(zr) * (radius + lineWidth),
        color: dark ? rgba(255.0, 255.0, 255.0, 0.9) : rgba(30.0, 40.0, 58.0, 0.75),
        width: 2.4
    )

    // Head flare at high load
    if dark && reading.outputFrac > 0.55 {
        let headDeg = (zero + reading.outputFrac * outputSweep) * DASH_PI / 180.0
        let px = cx + dCos(headDeg) * radius
        let py = cy + dSin(headDeg) * radius
        let c = powerHeatColor(reading.outputFrac, dark: true)
        let k = (reading.outputFrac - 0.55) / 0.45
        canvas.save()
        canvas.clipOutNinebotKeepouts()
        canvas.drawRadialGlow(
            cx: px, cy: py,
            radius: lineWidth * (1.6 + 1.4 * k + reading.flash),
            innerColor: withAlpha(c, 0.55 + 0.35 * k),
            outerColor: withAlpha(c, 0.0)
        )
        canvas.restore()
    }
}

public func drawPowerBar(
    canvas: DashCanvas,
    rect: DashRect,
    segments: Int,
    reading: PowerReading,
    dark: Bool = true,
    regenShare: Double = 0.13,
    skew: Double = 3.0
) {
    let regenW = rect.width * regenShare
    let zeroX = rect.minX + regenW
    let dim = dark ? rgba(255.0, 255.0, 255.0, 0.09) : rgba(30.0, 45.0, 70.0, 0.10)

    // Regen strip
    let regenH = rect.height * 0.38
    let regenRect = DashRect(x: rect.minX, y: rect.maxY - regenH, width: regenW - 4.0, height: regenH)
    canvas.fillRect(rect: regenRect, color: powerRegenColor(dark: dark, alpha: dark ? 0.16 : 0.18))
    if reading.regenFrac > 0.01 {
        let fw = regenRect.width * reading.regenFrac
        canvas.fillRect(
            rect: DashRect(x: regenRect.maxX - fw, y: regenRect.minY, width: fw, height: regenH),
            color: powerRegenColor(dark: dark)
        )
    }

    // Output blocks
    let outX0 = zeroX + 3.0
    let gap = 3.0
    let blockW = (rect.maxX - outX0 - gap * toDouble(segments - 1)) / toDouble(segments)
    let lit = reading.isOutput ? iMin(segments, iMax(1, ceilInt(reading.outputFrac * toDouble(segments)))) : 0
    let holdIdx = reading.holdFrac > 0.01 ? iMin(segments - 1, ceilInt(reading.holdFrac * toDouble(segments)) - 1) : -1

    for i in 0..<segments {
        let t = toDouble(i + 1) / toDouble(segments)
        let h = rect.height * (0.42 + 0.58 * t)
        let x = outX0 + toDouble(i) * (blockW + gap)
        let y = rect.maxY - h
        let path = DashPath()
        path.moveTo(x + skew, y)
        path.lineTo(x + blockW + skew, y)
        path.lineTo(x + blockW, rect.maxY)
        path.lineTo(x, rect.maxY)
        path.close()

        canvas.save()
        if i < lit {
            let base = powerHeatColor(t, dark: dark)
            let head = toDouble(iMax(0, 2 - (lit - 1 - i))) / 2.0
            if dark {
                canvas.setShadow(blur: 4.0 + 10.0 * reading.outputFrac, color: withAlpha(base, 0.75))
            }
            let fillCol = dark ? lightenColor(base, head * 0.35 + reading.flash * 0.25) : base
            canvas.fillPath(path: path, color: fillCol)
        } else if i == holdIdx {
            let strokeCol = dark ? rgba(255.0, 255.0, 255.0, 0.95) : powerHeatColor(t, dark: false)
            canvas.strokePath(path: path, color: strokeCol, lineWidth: 2.0)
        } else {
            canvas.fillPath(path: path, color: dim)
        }
        canvas.restore()
    }

    canvas.drawLine(
        x1: zeroX, y1: rect.minY + rect.height * 0.35,
        x2: zeroX, y2: rect.maxY + 2.0,
        color: dark ? rgba(255.0, 255.0, 255.0, 0.85) : rgba(30.0, 40.0, 58.0, 0.7),
        width: 2.0
    )
}
