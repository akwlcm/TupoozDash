// Copyright (c) 2026 shaun071212-cell <https://github.com/shaun071212-cell>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// @ninebot-theme
// id: moon
// swiftCase: moon
// kotlinCase: MOON
// tier: community
// order: 1060
// name: 月球
// shortTag: 月面光环
// subtitle: 矢量月面 · 随负荷变色光环 · 双向功率弧
// description: 纯矢量月球居中承载大车速，月面外的光环在静止时偏冷蓝、输出功率时转暖橙红、动能回收时转绿，左侧弧线同步显示驱动与回收；下方整瓦功率/纵向 G 共用读数，底部无框排布时间、电压、里程、电量与续航，导航时地图自动让位。
// author: @shaun071212-cell
// authorUrl: https://github.com/shaun071212-cell
// appearance: dark
// brands: all
// screens: all
// tags: minimal, scifi
// entry: drawMoonTheme
// reactive: true
// navigation: true
// mapBackdrop: true
// continuousDynamic: false

// MARK: - Community Theme: Moon (pure vector, Spec v3.2 reactive source)
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.

private func makeMoonPalette() -> DashThemePalette {
    return DashThemePalette(
        isDark: true,
        bgPrimary: rgba(0.0, 0.0, 0.0),
        surfaceFill: rgba(12.0, 14.0, 20.0),
        surfaceStroke: rgba(255.0, 255.0, 255.0, 0.12),
        trackFill: rgba(255.0, 255.0, 255.0, 0.16),
        textPrimary: rgba(246.0, 247.0, 250.0),
        textSecondary: rgba(214.0, 220.0, 232.0),
        textMuted: rgba(160.0, 168.0, 186.0),
        accentPrimary: rgba(120.0, 190.0, 255.0),
        accentSecondary: rgba(197.0, 139.0, 255.0),
        accentWarn: rgba(255.0, 174.0, 60.0),
        accentDanger: rgba(255.0, 84.0, 78.0),
        accentRegen: rgba(70.0, 220.0, 112.0)
    )
}

/// Halo colors from the moon edge outward: cool blue at rest, warm when driving, green when regenerating.
private func moonHaloColor(_ idx: Int, _ out: Double, _ reg: Double) -> DashColor {
    var cool = rgba(245.0, 252.0, 255.0)
    var warm = rgba(255.0, 253.0, 245.0)
    var green = rgba(248.0, 255.0, 245.0)
    if idx == 1 {
        cool = rgba(185.0, 228.0, 255.0)
        warm = rgba(255.0, 228.0, 175.0)
        green = rgba(200.0, 255.0, 185.0)
    } else if idx == 2 {
        cool = rgba(40.0, 150.0, 255.0)
        warm = rgba(245.0, 100.0, 28.0)
        green = rgba(70.0, 215.0, 80.0)
    } else if idx == 3 {
        cool = rgba(20.0, 80.0, 210.0)
        warm = rgba(200.0, 32.0, 18.0)
        green = rgba(25.0, 150.0, 45.0)
    } else if idx == 4 {
        cool = rgba(10.0, 35.0, 120.0)
        warm = rgba(135.0, 10.0, 10.0)
        green = rgba(10.0, 80.0, 25.0)
    }
    return mixColor(mixColor(cool, warm, out), green, reg)
}

private func moonCirclePath(cx: Double, cy: Double, radius: Double, steps: Int) -> DashPath {
    let path = DashPath()
    var i = 0
    while i <= steps {
        let a = 2.0 * DASH_PI * toDouble(i) / toDouble(steps)
        let x = cx + radius * dCos(a)
        let y = cy + radius * dSin(a)
        if i == 0 {
            path.moveTo(x, y)
        } else {
            path.lineTo(x, y)
        }
        i += 1
    }
    return path
}

private func moonHaloWedge(
    canvas: DashCanvas, cx: Double, cy: Double, moonR: Double, outer: Double,
    startDeg: Double, endDeg: Double,
    c0: DashColor, c1: DashColor, c2: DashColor, c3: DashColor, c4: DashColor, heat: Double
) {
    let inner = moonR * 0.92
    let span = outer - inner
    let wedge = DashPath()
    wedge.moveTo(cx, cy)
    let steps = iMax(1, ceilInt((endDeg - startDeg) / 6.0))
    let reach = outer * 1.04
    var i = 0
    while i <= steps {
        let a = (startDeg + (endDeg - startDeg) * toDouble(i) / toDouble(steps)) * DASH_PI / 180.0
        wedge.lineTo(cx + reach * dCos(a), cy + reach * dSin(a))
        i += 1
    }
    wedge.close()
    canvas.save()
    canvas.clipPath(path: wedge, evenOdd: false)
    canvas.drawRadialGradient(
        cx: cx, cy: cy, radius: outer,
        colors: [
            c0,
            c0,
            withAlpha(c0, 0.98),
            withAlpha(c1, 0.95),
            withAlpha(c1, 0.90),
            withAlpha(c2, 0.82 * heat),
            withAlpha(c3, 0.60 * heat),
            withAlpha(c4, 0.32 * heat),
            withAlpha(c4, 0.0)
        ],
        locations: [
            0.0,
            inner / outer,
            (inner + span * 0.09) / outer,
            (inner + span * 0.17) / outer,
            (inner + span * 0.245) / outer,
            (inner + span * 0.40) / outer,
            (inner + span * 0.58) / outer,
            (inner + span * 0.80) / outer,
            1.0
        ]
    )
    canvas.restore()
}

/// Outer radius blends from the large upper half to the smaller lower half between -10 and +30 degrees.
private func moonHaloRadius(_ deg: Double, _ top: Double, _ bottom: Double) -> Double {
    let rad = deg * DASH_PI / 180.0
    let sinV = dSin(rad)
    let upper = dSin(-10.0 * DASH_PI / 180.0)
    let lower = dSin(30.0 * DASH_PI / 180.0)
    let t = dClamp((sinV - upper) / (lower - upper), 0.0, 1.0)
    let k = t * t * (3.0 - 2.0 * t)
    return top - (top - bottom) * k
}

private func drawMoonHalo(
    canvas: DashCanvas, cx: Double, cy: Double, moonR: Double, breath: Double, out: Double, reg: Double, heat: Double, maxTop: Double
) {
    let c0 = moonHaloColor(0, out, reg)
    let c1 = moonHaloColor(1, out, reg)
    let c2 = moonHaloColor(2, out, reg)
    let c3 = moonHaloColor(3, out, reg)
    let c4 = moonHaloColor(4, out, reg)
    // The upper glow fades to zero at its outer radius, so capping it at the top keep-out edge
    // leaves a soft fade instead of a flat cut.
    let bottom = moonR * 1.68 * breath
    let top = dMax(bottom, dMin(moonR * 2.0 * breath, maxTop))
    moonHaloWedge(canvas: canvas, cx: cx, cy: cy, moonR: moonR, outer: top, startDeg: 190.0, endDeg: 350.0, c0: c0, c1: c1, c2: c2, c3: c3, c4: c4, heat: heat)
    moonHaloWedge(canvas: canvas, cx: cx, cy: cy, moonR: moonR, outer: bottom, startDeg: 30.0, endDeg: 150.0, c0: c0, c1: c1, c2: c2, c3: c3, c4: c4, heat: heat)
    var i = 0
    while i < 20 {
        let a = -10.0 + 2.0 * toDouble(i)
        let r = moonHaloRadius(a + 1.0, top, bottom)
        moonHaloWedge(canvas: canvas, cx: cx, cy: cy, moonR: moonR, outer: r, startDeg: a, endDeg: a + 2.0, c0: c0, c1: c1, c2: c2, c3: c3, c4: c4, heat: heat)
        moonHaloWedge(canvas: canvas, cx: cx, cy: cy, moonR: moonR, outer: r, startDeg: 180.0 - a - 2.0, endDeg: 180.0 - a, c0: c0, c1: c1, c2: c2, c3: c3, c4: c4, heat: heat)
        i += 1
    }
}

private func drawMoonLightBands(
    canvas: DashCanvas, cx: Double, cy: Double, moonR: Double, out: Double, reg: Double, breathWave: Double
) {
    let dim = 1.03 - 0.15 * breathWave
    var layer = 0
    while layer < 5 {
        var hw = 14.0
        var al = 0.16
        var ci = 3
        if layer == 1 {
            hw = 10.0
            al = 0.22
        } else if layer == 2 {
            hw = 6.5
            al = 0.40
            ci = 2
        } else if layer == 3 {
            hw = 3.6
            al = 0.60
            ci = 2
        } else if layer == 4 {
            hw = 1.6
            al = 0.90
            ci = 1
        }
        let c = moonHaloColor(ci, out, reg)
        let a = al * dim
        var side = 0
        while side < 2 {
            let sd = side == 0 ? -1.0 : 1.0
            let x0 = cx + sd * moonR * 0.6
            let x1 = cx + sd * moonR * 2.45
            let path = DashPath()
            path.moveTo(x0, cy - hw)
            path.lineTo(x1, cy - hw * 0.2)
            path.lineTo(x1, cy + hw * 0.2)
            path.lineTo(x0, cy + hw)
            path.close()
            canvas.save()
            canvas.clipPath(path: path, evenOdd: false)
            canvas.fillLinearGradient(
                rect: DashRect(x: dMin(x0, x1), y: cy - hw, width: dAbs(x1 - x0), height: hw * 2.0),
                x1: x0, y1: cy, x2: x1, y2: cy,
                colors: [withAlpha(c, a), withAlpha(c, a * 0.6), withAlpha(c, 0.0)],
                locations: [0.0, 0.55, 1.0]
            )
            canvas.restore()
            side += 1
        }
        layer += 1
    }
}

private func drawMoonStars(canvas: DashCanvas, wr: DashRect, m: DashScaleMetrics, now: Double) {
    var i = 0
    while i < 56 {
        let x = wr.minX + hashUnit(i, 11) * wr.width
        let y = wr.minY + hashUnit(i, 12) * wr.height
        let r = mPx(m, 0.6 + hashUnit(i, 13) * 0.9)
        let twinkle = 0.7 + 0.3 * dSin(now * (0.6 + hashUnit(i, 14)) + hashUnit(i, 15) * 6.0)
        let a = (0.25 + hashUnit(i, 16) * 0.5) * twinkle
        canvas.fillCircle(cx: x, cy: y, radius: r, color: rgba(235.0, 240.0, 255.0, a))
        i += 1
    }
}

/// Pure-vector lunar surface: shaded sphere, maria patches, craters and limb darkening, all clipped to the disc.
private func drawMoonBody(canvas: DashCanvas, cx: Double, cy: Double, r: Double) {
    let circle = moonCirclePath(cx: cx, cy: cy, radius: r - 0.5, steps: 96)
    circle.close()
    canvas.save()
    canvas.clipPath(path: circle, evenOdd: false)

    canvas.fillCircle(cx: cx, cy: cy, radius: r, color: rgba(58.0, 58.0, 57.0))
    canvas.drawRadialGradient(
        cx: cx - r * 0.28, cy: cy - r * 0.30, radius: r * 1.55,
        colors: [rgba(140.0, 140.0, 136.0), rgba(98.0, 98.0, 95.0), rgba(58.0, 58.0, 57.0), rgba(30.0, 30.0, 30.0)],
        locations: [0.0, 0.38, 0.72, 1.0]
    )

    // Dark maria patches (fixed layout so the face never jitters).
    canvas.fillCircle(cx: cx - r * 0.32, cy: cy - r * 0.18, radius: r * 0.34, color: rgba(28.0, 28.0, 30.0, 0.30))
    canvas.fillCircle(cx: cx + r * 0.30, cy: cy - r * 0.34, radius: r * 0.26, color: rgba(28.0, 28.0, 30.0, 0.26))
    canvas.fillCircle(cx: cx + r * 0.12, cy: cy + r * 0.30, radius: r * 0.30, color: rgba(28.0, 28.0, 30.0, 0.28))
    canvas.fillCircle(cx: cx - r * 0.42, cy: cy + r * 0.40, radius: r * 0.18, color: rgba(28.0, 28.0, 30.0, 0.24))

    // Craters from a deterministic hash: dark bowl with a lighter rim on the lit side.
    var i = 0
    while i < 26 {
        let ux = hashUnit(i, 31) * 1.8 - 0.9
        let uy = hashUnit(i, 32) * 1.8 - 0.9
        if ux * ux + uy * uy < 0.78 {
            let cr = r * (0.03 + hashUnit(i, 33) * 0.085)
            let px = cx + ux * r
            let py = cy + uy * r
            canvas.fillCircle(cx: px, cy: py, radius: cr, color: rgba(24.0, 24.0, 26.0, 0.32))
            canvas.drawArc(cx: px, cy: py, radius: cr, startDeg: 180.0, endDeg: 300.0, color: rgba(225.0, 225.0, 220.0, 0.30), lineWidth: 1.4, cap: DashLineCap.round)
        }
        i += 1
    }

    // Limb darkening so the disc reads as a sphere.
    canvas.drawRadialGradient(
        cx: cx, cy: cy, radius: r,
        colors: [rgba(0.0, 0.0, 0.0, 0.0), rgba(0.0, 0.0, 0.0, 0.0), rgba(0.0, 0.0, 0.0, 0.42)],
        locations: [0.0, 0.66, 1.0]
    )
    canvas.restore()
}

private func drawMoonRings(canvas: DashCanvas, cx: Double, cy: Double, r: Double, m: DashScaleMetrics) {
    let white = rgba(255.0, 255.0, 255.0, 0.9)
    let k = r / 112.0
    let dotted = moonCirclePath(cx: cx, cy: cy, radius: 113.7 * k, steps: 160)
    canvas.strokePath(path: dotted, color: white, lineWidth: mLine(m, 2.4), dash: [2.2, 5.1 * k])
    let corners = [225.0, 315.0, 135.0, 45.0]
    var i = 0
    while i < 4 {
        let a = corners[i]
        canvas.drawArc(cx: cx, cy: cy, radius: 113.7 * k, startDeg: a - 6.0, endDeg: a + 6.0, color: white, lineWidth: mLine(m, 3.8), cap: DashLineCap.round)
        i += 1
    }
    let dashed = moonCirclePath(cx: cx, cy: cy, radius: 126.6 * k, steps: 160)
    canvas.strokePath(path: dashed, color: white, lineWidth: mLine(m, 1.9), dash: [6.0 * k, 6.0 * k])
    canvas.drawArc(cx: cx, cy: cy, radius: 129.9 * k, startDeg: 0.0, endDeg: 360.0, color: white, lineWidth: mLine(m, 1.7), cap: DashLineCap.butt)
}

/// Left power arc (shared channel for motor power and longitudinal G): output grows upward, regeneration downward.
private func drawMoonPowerArc(
    canvas: DashCanvas, cx: Double, cy: Double, r: Double, m: DashScaleMetrics, out: Double, reg: Double, pal: DashThemePalette
) {
    let k = r / 112.0
    let rad = 183.7 * k
    let line = rgba(235.0, 236.0, 240.0, 0.85)
    canvas.drawArc(cx: cx, cy: cy, radius: rad, startDeg: 132.0, endDeg: 232.0, color: line, lineWidth: mLine(m, 2.2), cap: DashLineCap.butt)
    let ticks = [132.0, 180.0, 232.0]
    var i = 0
    while i < 3 {
        let a = ticks[i] * DASH_PI / 180.0
        canvas.drawLine(
            x1: cx + (rad - 6.0 * k) * dCos(a), y1: cy + (rad - 6.0 * k) * dSin(a),
            x2: cx + (rad + 9.0 * k) * dCos(a), y2: cy + (rad + 9.0 * k) * dSin(a),
            color: line, width: mLine(m, 2.2)
        )
        i += 1
    }
    if out > 0.005 {
        let end = 180.0 + 52.0 * dMin(1.0, out)
        canvas.drawArc(cx: cx, cy: cy, radius: rad - 3.0 * k, startDeg: 180.0, endDeg: end, color: rgba(244.0, 245.0, 247.0, 0.30), lineWidth: mLine(m, 16.0 * k), cap: DashLineCap.butt)
        canvas.drawArc(cx: cx, cy: cy, radius: rad - 3.0 * k, startDeg: 180.0, endDeg: end, color: rgba(244.0, 245.0, 247.0), lineWidth: mLine(m, 10.0 * k), cap: DashLineCap.butt)
    } else if reg > 0.005 {
        let start = 180.0 - 48.0 * dMin(1.0, reg)
        canvas.drawArc(cx: cx, cy: cy, radius: rad - 3.0 * k, startDeg: start, endDeg: 180.0, color: withAlpha(pal.accentRegen, 0.32), lineWidth: mLine(m, 16.0 * k), cap: DashLineCap.butt)
        canvas.drawArc(cx: cx, cy: cy, radius: rad - 3.0 * k, startDeg: start, endDeg: 180.0, color: pal.accentRegen, lineWidth: mLine(m, 10.0 * k), cap: DashLineCap.butt)
    }
}

private func moonMetricCx(_ x0: Double, _ span: Double, _ i: Int, _ n: Int) -> Double {
    return x0 + span * (toDouble(i) + 0.5) / toDouble(n)
}

private func drawMoonMetric(
    canvas: DashCanvas, m: DashScaleMetrics, cx: Double, top: Double,
    label: String, value: String, unit: String, color: DashColor, bar: Double, pal: DashThemePalette
) {
    canvas.drawText(
        text: label, x: cx, y: top + mHy(m, 8.0),
        size: mSp(m, 12.5), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.center
    )
    let line = unit.isEmpty ? value : "\(value) \(unit)"
    canvas.drawText(
        text: line, x: cx, y: top + mHy(m, 32.0),
        size: mSp(m, 24.0), weight: DashFontWeight.heavy, color: color, align: DashTextAlign.center, monoDigits: true
    )
    if bar >= 0.0 {
        let bw = mWx(m, 74.0)
        let by = top + mHy(m, 54.0)
        canvas.drawLine(x1: cx - bw * 0.5, y1: by, x2: cx + bw * 0.5, y2: by, color: pal.trackFill, width: mLine(m, 5.0), cap: DashLineCap.round)
        if bar > 0.01 {
            canvas.drawLine(x1: cx - bw * 0.5, y1: by, x2: cx - bw * 0.5 + bw * dClamp(bar, 0.0, 1.0), y2: by, color: color, width: mLine(m, 5.0), cap: DashLineCap.round)
        }
    }
}

public func drawMoonTheme(
    canvas: DashCanvas,
    powerFX: PowerFXState,
    reactiveFX: ReactiveThemeState,
    s: TelemetrySnapshot
) {
    let ctx = beginReactiveThemeFrame(
        themeKey: "moon",
        canvas: canvas,
        state: reactiveFX,
        powerFX: powerFX,
        s: s
    )
    let pal = makeMoonPalette()
    let stage = resolveResponsiveStage(ctx: ctx, policy: UpperLayoutPolicy.expandHeroWhenNoNav)
    let m = ctx.metrics
    let sp = ctx.screen
    let wr = stage.workRect
    let now = ctx.now
    let out = dClamp(ctx.fx.loadOutFrac, 0.0, 1.0)
    let reg = dClamp(ctx.fx.loadRegenFrac, 0.0, 1.0)

    canvas.fillRect(rect: DashRect(x: 0.0, y: 0.0, width: sp.width, height: sp.height), color: pal.bgPrimary)
    canvas.save()
    canvas.clipOutKeepouts()

    drawMoonStars(canvas: canvas, wr: wr, m: m, now: now)

    let hero = stage.upperHeroSlot.rect
    // Keep the whole moon (rings + top end of the power arc, which reaches ~1.36 R above center)
    // below the top keep-out: nudge the center down a little, then shrink only if still needed.
    let cx = hero.midX
    let cy = hero.midY + mHy(m, 12.0)
    let headroom = cy - wr.minY - mHy(m, 4.0)
    let moonR = dMax(mPx(m, 56.0), dMin(dMin(hero.height * 0.455, hero.width * 0.33), headroom / 1.38))
    let breathWave = dSin(dRem(now, 1000.0) * DASH_PI * 2.0 / 4.0)
    let breath = 0.96 + 0.04 * breathWave
    let heat = 0.75 + 0.25 * out

    drawMoonHalo(canvas: canvas, cx: cx, cy: cy, moonR: moonR, breath: breath, out: out, reg: reg, heat: heat, maxTop: cy - wr.minY)
    drawMoonLightBands(canvas: canvas, cx: cx, cy: cy, moonR: moonR, out: out, reg: reg, breathWave: breathWave)
    drawMoonBody(canvas: canvas, cx: cx, cy: cy, r: moonR)
    drawMoonRings(canvas: canvas, cx: cx, cy: cy, r: moonR, m: m)
    drawMoonPowerArc(canvas: canvas, cx: cx, cy: cy, r: moonR, m: m, out: out, reg: reg, pal: pal)

    let speedInt = iMax(0, roundInt(s.speedKmh))
    let spStr = "\(speedInt)"
    let spSize = mSp(m, strLen(spStr) >= 3 ? 92.0 : 104.0)
    canvas.drawText(
        text: spStr, x: cx, y: cy - moonR * 0.06,
        size: spSize, weight: DashFontWeight.heavy, color: pal.textPrimary,
        align: DashTextAlign.center, monoDigits: true, glowColor: rgba(0.0, 0.0, 0.0, 0.6)
    )
    canvas.drawText(
        text: "km/h", x: cx, y: cy + moonR * 0.60,
        size: mSp(m, 15.0), weight: DashFontWeight.bold, color: rgba(255.0, 255.0, 255.0, 0.72), align: DashTextAlign.center
    )

    // Navigation viewport (collapses to zero pixels when not navigating).
    drawNavViewportWidget(
        canvas: canvas,
        slot: stage.navSlot,
        slideOffsetX: stage.navSlideOffsetX,
        ctx: ctx,
        pal: pal,
        frameStyle: NavFrameStyle.seamlessVignette
    )

    // Shared motor power (integer W) <-> longitudinal G readout.
    drawSharedLoadReadoutWidget(canvas: canvas, slot: stage.midLoadSlot, ctx: ctx, pal: pal, skew: 0.0, showSubtitle: false)

    // Bottom row: clock, voltage, trip, battery, range, with compact frameless tire pressure above.
    let bx0 = stage.lowerLeftSlot.rect.minX
    let bx1 = stage.lowerRightSlot.rect.maxX
    let span = dMax(120.0, bx1 - bx0)
    var rowTop = stage.lowerLeftSlot.rect.minY + mHy(m, 6.0)
    if hasPriorityTirePressure(ctx) {
        let tpW = dMin(span, mWx(m, 300.0))
        let tpRect = DashRect(x: bx0 + (span - tpW) * 0.5, y: rowTop, width: tpW, height: mHy(m, 24.0))
        drawTirePressureWidget(canvas: canvas, rect: tpRect, ctx: ctx, pal: pal, showFrame: false)
        rowTop += mHy(m, 28.0)
    }
    canvas.drawLine(
        x1: bx0 + mWx(m, 10.0), y1: rowTop - mHy(m, 2.0),
        x2: bx1 - mWx(m, 10.0), y2: rowTop - mHy(m, 2.0),
        color: rgba(255.0, 255.0, 255.0, 0.10), width: mLine(m, 1.4)
    )

    let bat = ctx.battery
    let hasVolt = bat.voltageVolts != nil
    let hasPct = bat.percent != nil
    let hasRange = s.vehicleRangeKm != nil
    var n = 2
    if hasVolt {
        n += 1
    }
    if hasPct {
        n += 1
    }
    if hasRange {
        n += 1
    }
    var idx = 0

    let clock = formatSingleMetric(kind: MetricKind.clock, ctx: ctx, pal: pal)
    drawMoonMetric(canvas: canvas, m: m, cx: moonMetricCx(bx0, span, idx, n), top: rowTop, label: clock.label, value: clock.value, unit: clock.unit, color: pal.textPrimary, bar: -1.0, pal: pal)
    idx += 1
    if hasVolt {
        let v = formatSingleMetric(kind: MetricKind.batteryVoltage, ctx: ctx, pal: pal)
        drawMoonMetric(canvas: canvas, m: m, cx: moonMetricCx(bx0, span, idx, n), top: rowTop, label: v.label, value: v.value + v.unit, unit: "", color: pal.accentPrimary, bar: -1.0, pal: pal)
        idx += 1
    }
    let trip = formatSingleMetric(kind: MetricKind.tripDistance, ctx: ctx, pal: pal)
    drawMoonMetric(canvas: canvas, m: m, cx: moonMetricCx(bx0, span, idx, n), top: rowTop, label: trip.label, value: trip.value, unit: trip.unit, color: pal.textPrimary, bar: -1.0, pal: pal)
    idx += 1
    if hasPct {
        let b = formatSingleMetric(kind: MetricKind.vehicleBattery, ctx: ctx, pal: pal)
        drawMoonMetric(canvas: canvas, m: m, cx: moonMetricCx(bx0, span, idx, n), top: rowTop, label: b.label, value: b.value, unit: b.unit, color: b.color, bar: ctx.fx.batFrac, pal: pal)
        idx += 1
    }
    if hasRange {
        let r = formatSingleMetric(kind: MetricKind.vehicleRange, ctx: ctx, pal: pal)
        drawMoonMetric(canvas: canvas, m: m, cx: moonMetricCx(bx0, span, idx, n), top: rowTop, label: r.label, value: r.value, unit: r.unit, color: pal.textPrimary, bar: -1.0, pal: pal)
        idx += 1
    }

    canvas.restore()
}
