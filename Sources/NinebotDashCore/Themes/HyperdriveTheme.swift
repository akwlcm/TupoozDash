// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// @ninebot-theme
// id: hyper
// swiftCase: hyperdrive
// kotlinCase: HYPERDRIVE
// tier: official
// order: 50
// name: 超维引擎
// shortTag: 曲速反应堆
// subtitle: 曲速星流 · 反应堆速度环 · 随速旋转涡轮
// description: 超维环形反应堆风格：分段式圆形速度主环配合随里程旋转的装饰外环与功率/纵向 G 能量弧，发起高德导航时主环平滑平移让位，科技感与信息清晰度兼得。
// author: @Fancy
// authorUrl: https://github.com/zyfzsi
// appearance: dark
// brands: all
// screens: all
// tags: scifi
// entry: drawHyperdriveTheme
// reactive: true
// navigation: true
// mapBackdrop: true
// continuousDynamic: false
// customWallpaper: true

// MARK: - Theme 5: HYPERDRIVE 超维引擎 (Spec v3.1 Reactive & Multi-Vehicle Source)
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.

public struct HyperPalette: Equatable, Sendable {
    public let cyan: DashColor
    public let violet: DashColor
    public let magenta: DashColor
    public let red: DashColor
    public let green: DashColor
    public let amber: DashColor
}

public struct HyperStatCol: Equatable, Sendable {
    public let label: String
    public let value: String
    public let color: DashColor
}

private func makeHyperPalette() -> HyperPalette {
    return HyperPalette(
        cyan: rgba(0.0, 236.0, 255.0),
        violet: rgba(138.0, 92.0, 255.0),
        magenta: rgba(255.0, 46.0, 176.0),
        red: rgba(255.0, 44.0, 84.0),
        green: rgba(40.0, 255.0, 168.0),
        amber: rgba(255.0, 186.0, 48.0)
    )
}

private func makeHyperThemePalette(hp: HyperPalette) -> DashThemePalette {
    return DashThemePalette(
        isDark: true,
        bgPrimary: rgba(0.0, 0.0, 0.0),
        surfaceFill: rgba(14.0, 8.0, 34.0, 0.88),
        surfaceStroke: rgba(0.0, 236.0, 255.0, 0.45),
        trackFill: rgba(255.0, 255.0, 255.0, 0.08),
        textPrimary: rgba(246.0, 250.0, 255.0),
        textSecondary: rgba(196.0, 192.0, 238.0),
        textMuted: rgba(164.0, 156.0, 212.0),
        accentPrimary: hp.cyan,
        accentSecondary: hp.violet,
        accentWarn: hp.amber,
        accentDanger: hp.red,
        accentRegen: hp.green
    )
}

private func hyperSpeedColor(_ t: Double, pal: HyperPalette) -> DashColor {
    let stops: [ColorStop] = [
        ColorStop(pos: 0.00, r: pal.cyan.r, g: pal.cyan.g, b: pal.cyan.b),
        ColorStop(pos: 0.50, r: pal.violet.r, g: pal.violet.g, b: pal.violet.b),
        ColorStop(pos: 0.78, r: pal.magenta.r, g: pal.magenta.g, b: pal.magenta.b),
        ColorStop(pos: 0.92, r: pal.red.r, g: pal.red.g, b: pal.red.b),
        ColorStop(pos: 1.00, r: pal.red.r, g: pal.red.g, b: pal.red.b)
    ]
    let x = dClamp(t, 0.0, 1.0)
    for i in 1..<stops.count {
        if x <= stops[i].pos {
            let a = stops[i - 1]
            let b = stops[i]
            let k = (x - a.pos) / dMax(0.0001, b.pos - a.pos)
            return rgba(a.r + (b.r - a.r) * k, a.g + (b.g - a.g) * k, a.b + (b.b - a.b) * k)
        }
    }
    return pal.red
}

public func drawHyperdriveTheme(
    canvas: DashCanvas,
    powerFX: PowerFXState,
    reactiveFX: ReactiveThemeState,
    s: TelemetrySnapshot
) {
    let ctx = beginReactiveThemeFrame(
        themeKey: "hyper",
        canvas: canvas,
        state: reactiveFX,
        powerFX: powerFX,
        s: s
    )
    let hp = makeHyperPalette()
    let pal = makeHyperThemePalette(hp: hp)
    let stage = resolveResponsiveStage(ctx: ctx, policy: UpperLayoutPolicy.expandHeroWhenNoNav)
    let m = ctx.metrics
    let ease = stage.navMixEase

    // 1. Pure pitch-black outer canvas so every keepout zone stays strictly R+G+B == 0 (or full-bleed custom static wallpaper)
    let hasWallpaper = drawThemeBackdrop(canvas: canvas, ctx: ctx, fallbackOuterColor: pal.bgPrimary)

    canvas.save()
    canvas.clipOutKeepouts()

    let work = stage.workRect
    if !hasWallpaper {
        canvas.fillLinearGradient(
            rect: work,
            x1: work.minX, y1: work.minY, x2: work.maxX, y2: work.maxY,
            colors: [rgba(10.0, 4.0, 26.0), rgba(4.0, 3.0, 14.0), rgba(8.0, 3.0, 20.0)]
        )
    }

    // Compute adaptive reactor center & outer radius across cruise <-> navigation and 4.3" / 5" / 7"
    let hero = stage.upperHeroSlot.rect
    let cruiseCx = hero.minX + hero.width * 0.40
    let cruiseCy = work.minY + work.height * 0.48
    let navCx = hero.midX
    let navCy = hero.midY + mHy(m, 14.0)
    let cx = dLerp(cruiseCx, navCx, ease)
    let cy = dLerp(cruiseCy, navCy, ease)

    let cruiseMaxR = dMin(hero.width * 0.295, work.height * 0.39)
    let navMaxR = dMin(hero.width * 0.44, hero.height * 0.44)
    let outerR = dMax(56.0, dLerp(cruiseMaxR, navMaxR, ease))
    let rs = outerR / 194.0

    let maxScale = dMax(25.0, s.maxScaleKmh)
    let frac = dClamp(ctx.fx.speedFrac, 0.0, 1.0)
    let meters = dMax(0.0, s.displayedTripDistanceKm) * 1000.0
    let inRed = frac >= 0.86
    let pulse = inRed ? (0.5 + 0.5 * dSin(ctx.now * 2.0 * DASH_PI * 1.8)) : 0.0
    let surge = dClamp(ctx.fx.loadOutFrac, 0.0, 1.0)

    let heat = hyperSpeedColor(frac, pal: hp)
    canvas.drawRadialGlow(
        cx: cx, cy: cy, radius: outerR * 1.65,
        innerColor: withAlpha(heat, 0.12 + 0.14 * frac + 0.10 * pulse),
        outerColor: rgba(0.0, 0.0, 0.0, 0.0)
    )
    canvas.drawRadialGlow(
        cx: stage.lowerRightSlot.rect.midX,
        cy: stage.lowerRightSlot.rect.midY,
        radius: mPx(m, 220.0),
        innerColor: withAlpha(hp.magenta, 0.10),
        outerColor: rgba(0.0, 0.0, 0.0, 0.0)
    )

    if surge > 0.25 {
        let k = (surge - 0.25) / 0.75
        canvas.drawRadialGlow(
            cx: cx, cy: cy, radius: outerR * (1.28 + 0.36 * k),
            innerColor: powerHeatColor(surge, dark: true, alpha: 0.10 + 0.20 * k),
            outerColor: rgba(0.0, 0.0, 0.0, 0.0)
        )
    }

    // 2. Coherent Warp Streaks (clipped to workRect and outside active Nav slot)
    drawHyperWarpStreaks(canvas: canvas, stage: stage, cx: cx, cy: cy, outerR: outerR, frac: frac, meters: meters, surge: surge, m: m, hp: hp)

    // 3. Pluggable OLED Navigation Viewport
    drawNavViewportWidget(
        canvas: canvas,
        slot: stage.navSlot,
        slideOffsetX: stage.navSlideOffsetX,
        ctx: ctx,
        pal: pal,
        frameStyle: NavFrameStyle.seamlessVignette
    )

    // 4. Header Bar (Mandatory HH:mm Clock + Source Pill + Brand)
    drawHyperHeader(canvas: canvas, stage: stage, ctx: ctx, hp: hp)

    // 5. Multi-Ring Turbine Speed & Unified Power/G Reactor (zero secondary G-rail!)
    drawHyperReactor(canvas: canvas, cx: cx, cy: cy, rs: rs, maxScale: maxScale, meters: meters, pulse: pulse, ctx: ctx, hp: hp)

    // 6. Left Energy & Voltage Column + Right Chamfered Trip / Priority TPMS Deck
    drawHyperLeftEnergyDeck(canvas: canvas, stage: stage, ctx: ctx, hp: hp, pal: pal)
    drawHyperRightTelemetryPanel(canvas: canvas, stage: stage, maxScale: maxScale, ctx: ctx, hp: hp, pal: pal)

    canvas.restore()
}

private func drawHyperWarpStreaks(
    canvas: DashCanvas,
    stage: ResponsiveStage,
    cx: Double,
    cy: Double,
    outerR: Double,
    frac: Double,
    meters: Double,
    surge: Double,
    m: DashScaleMetrics,
    hp: HyperPalette
) {
    canvas.save()
    canvas.clipRect(rect: stage.workRect)

    let travel = mPx(m, 480.0)
    let innerR = outerR * 1.05
    let navVisible = stage.navSlot.isVisible && stage.navMixEase > 0.12
    let navRect = stage.navSlot.rect.insetBy(dx: -mWx(m, 6.0), dy: -mHy(m, 6.0))

    for i in 0..<56 {
        let theta = hashUnit(i, 11) * 2.0 * DASH_PI
        let lane = 0.55 + 0.45 * hashUnit(i, 23)
        let phase = hashUnit(i, 37) * travel
        let moved = dRem(meters * 14.0 * lane + ctx_FallbackSeed(frac, i), travel)
        let r = innerR + dRem(phase + moved, travel)
        let len = mPx(m, (4.0 + (12.0 + 76.0 * lane) * frac) * (1.0 + 0.75 * surge))
        let dx = dCos(theta)
        let dy = dSin(theta)
        let x1 = cx + dx * r
        let y1 = cy + dy * r
        let x2 = cx + dx * (r + len)
        let y2 = cy + dy * (r + len)

        let hitsNav = navVisible
            && x1 >= navRect.minX && x1 <= navRect.maxX
            && y1 >= navRect.minY && y1 <= navRect.maxY
        if !hitsNav {
            let fadeIn = dMin(1.0, (r - innerR) / dMax(24.0, mPx(m, 120.0)))
            let alpha = dMin(0.92, (0.12 + 0.52 * frac) * (1.0 + 0.65 * surge)) * fadeIn * (0.45 + 0.55 * lane)
            let base = (i % 3 == 0) ? hp.magenta : ((i % 3 == 1) ? hp.cyan : hp.violet)
            canvas.drawLine(
                x1: x1, y1: y1, x2: x2, y2: y2,
                color: withAlpha(base, alpha),
                width: mLine(m, 1.5 + 1.1 * lane),
                cap: DashLineCap.round
            )
        }
    }
    canvas.restore()
}

private func ctx_FallbackSeed(_ frac: Double, _ i: Int) -> Double {
    return frac * toDouble(i % 7) * 3.0
}

private func drawHyperHeader(
    canvas: DashCanvas,
    stage: ResponsiveStage,
    ctx: DashThemeContext,
    hp: HyperPalette
) {
    let m = ctx.metrics
    let hero = stage.upperHeroSlot.rect
    let hdrY = stage.workRect.minY + mHy(m, 20.0)
    let cruiseAlpha = dClamp(1.0 - stage.navMixEase * 2.0, 0.0, 1.0)

    if cruiseAlpha > 0.04 {
        let brandX = stage.upperFreeRect.minX + mWx(m, 18.0)
        canvas.drawGradientText(
            text: "HYPERDRIVE",
            x: brandX, y: hdrY,
            size: mSp(m, 17.5),
            colors: [withAlpha(hp.cyan, cruiseAlpha), withAlpha(hp.magenta, cruiseAlpha)],
            glowColor: withAlpha(hp.violet, 0.55 * cruiseAlpha),
            skew: 0.16, align: DashTextAlign.left, kern: mPx(m, 2.2), horizontal: true
        )
    }

    // Mandatory Current Time (`HH:mm`) + Frameless Source Tag cleanly anchored in upper hero header (Spec v3.2: NO pill border!)
    let src = sourceIndicator(s: ctx.s, darkStyle: true)
    let srcRightX = hero.maxX - mWx(m, 8.0)
    canvas.drawText(
        text: src.label,
        x: srcRightX, y: hdrY,
        size: mSp(m, 12.5), weight: DashFontWeight.bold,
        color: rgba(226.0, 234.0, 252.0), align: DashTextAlign.right, monoDigits: true
    )
    let dotX = srcRightX - mWx(m, toDouble(strLen(src.label)) * 12.8 + 8.0)
    canvas.fillCircle(cx: dotX, cy: hdrY, radius: mPx(m, 3.8), color: src.color)

    let clkX = dotX - mWx(m, 14.0)
    canvas.drawText(
        text: snapshotClockText(ctx.s),
        x: clkX, y: hdrY,
        size: mSp(m, 21.0), weight: DashFontWeight.heavy,
        color: rgba(248.0, 252.0, 255.0), align: DashTextAlign.right,
        monoDigits: true, glowColor: withAlpha(hp.cyan, 0.35)
    )
}

private func drawHyperReactor(
    canvas: DashCanvas,
    cx: Double,
    cy: Double,
    rs: Double,
    maxScale: Double,
    meters: Double,
    pulse: Double,
    ctx: DashThemeContext,
    hp: HyperPalette
) {
    let m = ctx.metrics
    let s = ctx.s
    let fx = ctx.fx
    let frac = dClamp(fx.speedFrac, 0.0, 1.0)
    let ringR = 174.0 * rs
    let outerArcR = 192.0 * rs
    let startDeg = 135.0
    let sweep = 270.0

    // Core dark nebula sanctuary
    canvas.drawRadialGradient(
        cx: cx, cy: cy, radius: 204.0 * rs,
        colors: [rgba(10.0, 5.0, 26.0, 0.96), rgba(10.0, 5.0, 26.0, 0.86), rgba(10.0, 5.0, 26.0, 0.0)],
        locations: [0.0, 0.72, 1.0]
    )

    // Outer hairline + HUD brackets
    canvas.drawArc(
        cx: cx, cy: cy, radius: outerArcR,
        startDeg: startDeg, endDeg: startDeg + sweep,
        color: withAlpha(hp.cyan, 0.24), lineWidth: dMax(1.4, 1.5 * rs), cap: DashLineCap.round
    )
    let brackets: [Double] = [180.0, 270.0, 360.0]
    for a in brackets {
        canvas.drawArc(
            cx: cx, cy: cy, radius: outerArcR,
            startDeg: a - 5.0, endDeg: a + 5.0,
            color: withAlpha(hp.cyan, 0.86), lineWidth: dMax(1.8, 3.0 * rs), cap: DashLineCap.butt
        )
    }

    // 60-segment turbine speed ring
    let segments = 60
    let segSpan = sweep / toDouble(segments)
    let litSegs = s.speedKmh > 0.3 ? iMin(segments, iMax(1, ceilInt(frac * toDouble(segments)))) : 0
    let haloW = dMax(6.0, 30.0 * rs)
    let coreW = dMax(4.0, 18.0 * rs)
    for i in 0..<segments {
        let a0 = startDeg + toDouble(i) * segSpan + 0.65
        let a1 = startDeg + toDouble(i + 1) * segSpan - 0.65
        let t = toDouble(i + 1) / toDouble(segments)
        if i < litSegs {
            let col = hyperSpeedColor(t, pal: hp)
            let headBoost = toDouble(iMax(0, 6 - (litSegs - 1 - i))) / 6.0
            canvas.drawArc(
                cx: cx, cy: cy, radius: ringR,
                startDeg: a0, endDeg: a1,
                color: withAlpha(col, 0.20 + 0.15 * headBoost), lineWidth: haloW, cap: DashLineCap.butt
            )
            canvas.drawArc(
                cx: cx, cy: cy, radius: ringR,
                startDeg: a0, endDeg: a1,
                color: mixColor(col, rgba(255.0, 255.0, 255.0), headBoost * 0.55),
                lineWidth: coreW, cap: DashLineCap.butt
            )
        } else {
            let redZone = t > 0.875
            canvas.drawArc(
                cx: cx, cy: cy, radius: ringR,
                startDeg: a0, endDeg: a1,
                color: redZone ? withAlpha(hp.red, 0.22) : rgba(255.0, 255.0, 255.0, 0.07),
                lineWidth: coreW, cap: DashLineCap.butt
            )
        }
    }

    if s.speedKmh > 0.3 {
        let tipRad = (startDeg + frac * sweep) * DASH_PI / 180.0
        let tx = cx + dCos(tipRad) * ringR
        let ty = cy + dSin(tipRad) * ringR
        let col = hyperSpeedColor(frac, pal: hp)
        canvas.drawRadialGlow(cx: tx, cy: ty, radius: 28.0 * rs, innerColor: withAlpha(col, 0.85), outerColor: withAlpha(col, 0.0))
        canvas.fillCircle(cx: tx, cy: ty, radius: dMax(2.6, 6.2 * rs), color: rgba(255.0, 255.0, 255.0))
    }

    // Scale numerals on non-compact reactor sizes
    let showScaleNums = outerArcR >= 122.0
    let maxInt = toInt(maxScale)
    let stepV = maxInt == 25 ? 5 : (maxInt >= 100 ? 20 : 10)
    var v = 0
    while v <= maxInt {
        let t = toDouble(v) / toDouble(iMax(1, maxInt))
        let rad = (startDeg + t * sweep) * DASH_PI / 180.0
        let lit = toDouble(v) <= s.speedKmh + 0.5
        let r0 = 160.0 * rs
        let r1 = 149.0 * rs
        canvas.drawLine(
            x1: cx + dCos(rad) * r0, y1: cy + dSin(rad) * r0,
            x2: cx + dCos(rad) * r1, y2: cy + dSin(rad) * r1,
            color: lit ? rgba(240.0, 250.0, 255.0, 0.95) : rgba(170.0, 160.0, 220.0, 0.42),
            width: dMax(1.4, 2.2 * rs)
        )
        if showScaleNums {
            let lr = 135.0 * rs
            canvas.drawText(
                text: "\(v)",
                x: cx + dCos(rad) * lr, y: cy + dSin(rad) * lr,
                size: dMax(10.0, 13.0 * rs), weight: DashFontWeight.bold,
                color: lit ? rgba(240.0, 250.0, 255.0) : rgba(160.0, 150.0, 210.0, 0.72),
                align: DashTextAlign.center, monoDigits: true
            )
        }
        v += stepV
    }

    // Counter-rotating turbine rings
    let spin = dRem(meters * 9.0 + ctx.fx.ambientPhase * 120.0, 360.0)
    for k in 0..<18 {
        let a = toDouble(k) * 20.0 + spin
        let col = fx.loadOutFrac > 0.30
            ? powerHeatColor(fx.loadOutFrac, dark: true, alpha: 0.36 + 0.44 * fx.loadOutFrac)
            : withAlpha(hp.violet, 0.55)
        canvas.drawArc(
            cx: cx, cy: cy, radius: 118.0 * rs,
            startDeg: a, endDeg: a + 9.0,
            color: col, lineWidth: dMax(1.5, (2.8 + 1.8 * fx.loadOutFrac) * rs), cap: DashLineCap.butt
        )
    }

    // Unified Inner Adrenaline Ring: Motor Power (W) <-> Longitudinal G-Force (±G) on the EXACT SAME arc!
    let loadR = 100.0 * rs
    let loadW = dMax(3.2, 7.6 * rs)
    let zeroDeg = 162.0
    let outSweep = 243.0
    let regSweep = 27.0
    canvas.drawArc(
        cx: cx, cy: cy, radius: loadR,
        startDeg: zeroDeg - regSweep, endDeg: zeroDeg + outSweep,
        color: rgba(255.0, 255.0, 255.0, 0.10), lineWidth: loadW, cap: DashLineCap.round
    )
    if fx.loadOutFrac > 0.01 {
        let outCol = powerHeatColor(fx.loadOutFrac, dark: true)
        canvas.drawArc(
            cx: cx, cy: cy, radius: loadR,
            startDeg: zeroDeg, endDeg: zeroDeg + outSweep * dClamp(fx.loadOutFrac, 0.0, 1.0),
            color: outCol, lineWidth: loadW, cap: DashLineCap.round
        )
    }
    if fx.loadRegenFrac > 0.01 {
        let regCol = fx.powerMix >= 0.5 ? hp.green : hp.magenta
        canvas.drawArc(
            cx: cx, cy: cy, radius: loadR,
            startDeg: zeroDeg - regSweep * dClamp(fx.loadRegenFrac, 0.0, 1.0), endDeg: zeroDeg,
            color: regCol, lineWidth: loadW, cap: DashLineCap.round
        )
    }

    // Drive status tag
    let mode: String
    let modeColor: DashColor
    if s.speedKmh < 1.5 {
        mode = "STANDBY"
        modeColor = hp.green
    } else if frac < 0.50 {
        mode = "CRUISE"
        modeColor = hp.cyan
    } else if frac < 0.78 {
        mode = "HYPER"
        modeColor = lightenColor(hp.violet, 0.22)
    } else {
        mode = "WARP"
        modeColor = hp.magenta
    }
    canvas.drawText(
        text: mode, x: cx, y: cy - 64.0 * rs,
        size: dMax(9.5, 13.0 * rs), weight: DashFontWeight.heavy, color: modeColor,
        align: DashTextAlign.center, glowColor: withAlpha(modeColor, 0.65), kern: 2.6 * rs
    )

    // Chrome gradient Hero Speed
    let speedText = "\(iMax(0, roundInt(s.speedKmh)))"
    let baseDigitPt = strLen(speedText) >= 3 ? 88.0 : 110.0
    let digitSz = dMax(mSp(m, 40.0), baseDigitPt * rs)
    let glowCol = hyperSpeedColor(frac, pal: hp)
    canvas.drawGradientText(
        text: speedText, x: cx - 2.0 * rs, y: cy - 4.0 * rs, size: digitSz,
        colors: [rgba(255.0, 255.0, 255.0), rgba(214.0, 236.0, 255.0), mixColor(glowCol, rgba(255.0, 255.0, 255.0), 0.25)],
        glowColor: withAlpha(glowCol, 0.72 + 0.22 * pulse),
        skew: 0.12, align: DashTextAlign.center, kern: 0.0, horizontal: false
    )
    canvas.drawText(
        text: "KM/H", x: cx, y: cy + 48.0 * rs,
        size: dMax(9.5, 12.5 * rs), weight: DashFontWeight.heavy, color: rgba(176.0, 204.0, 255.0, 0.88),
        align: DashTextAlign.center, kern: 3.2 * rs
    )

    // Unified Bottom Portal: Integer Watts (`W`) <-> Longitudinal G-Force (`±G`) crossfaded via `powerMix`
    let pm = dClamp(fx.powerMix, 0.0, 1.0)
    let gm = 1.0 - pm
    let portalY = cy + 80.0 * rs
    let valFontSz = dMax(mSp(m, 16.0), 25.0 * rs)
    let unitFontSz = dMax(mSp(m, 10.5), 13.5 * rs)

    if pm > 0.02 {
        let w = s.vehiclePowerWatts ?? fx.lastValidPowerWatts
        let wStr = "\(roundInt(w))"
        let pCol = w < -35.0 ? hp.green : (fx.loadOutFrac > 0.72 ? hp.magenta : rgba(250.0, 252.0, 255.0))
        canvas.drawText(
            text: wStr, x: cx + 8.0 * rs, y: portalY,
            size: valFontSz, weight: DashFontWeight.heavy,
            color: withAlpha(pCol, pm), align: DashTextAlign.right, monoDigits: true,
            glowColor: withAlpha(hp.cyan, 0.35 * pm)
        )
        canvas.drawText(
            text: "W", x: cx + 13.0 * rs, y: portalY + 3.0 * rs,
            size: unitFontSz, weight: DashFontWeight.heavy,
            color: withAlpha(hp.cyan, pm), align: DashTextAlign.left
        )
    }
    if gm > 0.02 {
        let g = s.longitudinalG
        let gStr = dAbs(g) < 0.03 ? "0.00" : fmtSigned2(g)
        let gCol = g < -0.04 ? hp.magenta : rgba(250.0, 252.0, 255.0)
        canvas.drawText(
            text: gStr, x: cx + 10.0 * rs, y: portalY,
            size: valFontSz, weight: DashFontWeight.heavy,
            color: withAlpha(gCol, gm), align: DashTextAlign.right, monoDigits: true,
            glowColor: withAlpha(hp.violet, 0.35 * gm)
        )
        canvas.drawText(
            text: "G", x: cx + 15.0 * rs, y: portalY + 3.0 * rs,
            size: unitFontSz, weight: DashFontWeight.heavy,
            color: withAlpha(hp.violet, gm), align: DashTextAlign.left
        )
    }
}

private func drawHyperLeftEnergyDeck(
    canvas: DashCanvas,
    stage: ResponsiveStage,
    ctx: DashThemeContext,
    hp: HyperPalette,
    pal: DashThemePalette
) {
    let m = ctx.metrics
    let bat = ctx.battery
    let leftR = stage.lowerLeftSlot.rect
    let x0 = leftR.minX
    let topY = leftR.minY + mHy(m, 6.0)
    let valY = leftR.minY + leftR.height * 0.44
    let barY = leftR.maxY - mHy(m, 16.0)

    // Column 1: Vehicle Battery (NEVER leaks phone battery 99% when bat.hasData == false!)
    let c1Label: String
    let c1Val: String
    let c1Col: DashColor
    if bat.hasData {
        c1Label = bat.tag
        if let p = bat.percent {
            c1Val = "\(p)%"
            c1Col = p <= 20 ? hp.red : (p <= 45 ? hp.amber : hp.green)
        } else {
            c1Val = bat.voltageText ?? "--"
            c1Col = hp.cyan
        }
    } else {
        let deg = iMax(0, roundInt(ctx.s.headingDegrees)) % 360
        c1Label = "航向"
        c1Val = "\(ctx.s.compassLabel) \(deg)°"
        c1Col = hp.cyan
    }

    canvas.drawText(text: c1Label, x: x0, y: topY, size: mSp(m, 13.0), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.left)
    canvas.drawText(text: c1Val, x: x0, y: valY, size: mSp(m, 25.0), weight: DashFontWeight.heavy, color: c1Col, align: DashTextAlign.left, monoDigits: true, glowColor: withAlpha(c1Col, 0.30))

    // Column 2: Mandatory Live Voltage (`73.9V`) when available, else BLE Range / Avg Speed (zero Altitude!)
    let col2X = x0 + dMin(leftR.width * 0.48, mWx(m, 128.0))
    let c2Label: String
    let c2Val: String
    let c2Col: DashColor
    if let vt = bat.voltageText {
        c2Label = "电池电压"
        c2Val = vt
        c2Col = hp.cyan
    } else {
        if let rng = ctx.s.vehicleRangeKm {
            c2Label = "剩余续航"
            c2Val = "\(fmt1(rng)) km"
            c2Col = rgba(244.0, 248.0, 255.0)
        } else {
            c2Label = "均速"
            c2Val = "\(fmt1(dMax(0.0, ctx.s.avgSpeedKmh))) km/h"
            c2Col = hp.violet
        }
    }
    canvas.drawText(text: c2Label, x: col2X, y: topY, size: mSp(m, 13.0), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.left)
    canvas.drawText(text: c2Val, x: col2X, y: valY, size: mSp(m, 23.0), weight: DashFontWeight.heavy, color: c2Col, align: DashTextAlign.left, monoDigits: true)

    // Segmented horizontal energy cell bar along bottom of left wing
    let cells = 12
    let spanW = dMin(leftR.width * 0.88, mWx(m, 232.0))
    let gap = mWx(m, 3.5)
    let cellW = dMax(4.0, (spanW - gap * toDouble(cells - 1)) / toDouble(cells))
    let cellH = mHy(m, 8.0)
    let litCount = bat.hasData ? iMax(ctx.fx.batFrac > 0.02 ? 1 : 0, roundInt(ctx.fx.batFrac * toDouble(cells))) : 0
    for i in 0..<cells {
        let cx0 = x0 + toDouble(i) * (cellW + gap)
        let cr = DashRect(x: cx0, y: barY, width: cellW, height: cellH)
        let cp = DashPath()
        cp.addRoundedRect(cr, mPx(m, 2.2))
        if i < litCount {
            canvas.fillPath(path: cp, color: c1Col)
        } else {
            canvas.fillPath(path: cp, color: rgba(255.0, 255.0, 255.0, 0.08))
        }
    }
}

private func drawHyperRightTelemetryPanel(
    canvas: DashCanvas,
    stage: ResponsiveStage,
    maxScale: Double,
    ctx: DashThemeContext,
    hp: HyperPalette,
    pal: DashThemePalette
) {
    let m = ctx.metrics
    let s = ctx.s
    let rightSlot = stage.lowerRightSlot.rect
    let topEdge = dMin(stage.midLoadSlot.rect.minY + mHy(m, 8.0), rightSlot.minY - mHy(m, 20.0))
    let rect = DashRect(
        x: rightSlot.minX,
        y: topEdge,
        width: rightSlot.width,
        height: dMax(64.0, rightSlot.maxY - topEdge)
    )

    // Spec v3.2: Frameless open cluster wing — top neon gradient hairline instead of 4-sided chamfered box!
    let topRuleRect = DashRect(x: rect.minX + mWx(m, 4.0), y: rect.minY + mHy(m, 6.0), width: dMax(40.0, rect.width - mWx(m, 8.0)), height: mLine(m, 2.0))
    canvas.fillLinearGradient(
        rect: topRuleRect,
        x1: topRuleRect.minX, y1: topRuleRect.midY, x2: topRuleRect.maxX, y2: topRuleRect.midY,
        colors: [withAlpha(hp.cyan, 0.80), withAlpha(hp.violet, 0.55), withAlpha(hp.magenta, 0.80)],
        locations: [0.0, 0.5, 1.0]
    )

    // Top Row: Trip (`displayedTripDistanceKm`), Range/Avg, Max Speed (zero Duration!)
    let padX = mWx(m, 6.0)
    let tripVal = fmt1(dMax(0.0, s.displayedTripDistanceKm))
    let midMetric = resolveMetricSlot(blePrimary: MetricKind.vehicleRange, gpsFallback: MetricKind.avgSpeed, ctx: ctx, pal: pal)
    let cols: [HyperStatCol] = [
        HyperStatCol(label: "里程 km", value: tripVal, color: rgba(245.0, 248.0, 255.0)),
        HyperStatCol(label: midMetric.label, value: midMetric.value, color: hp.cyan),
        HyperStatCol(label: "极速", value: fmt1(dMax(0.0, s.maxSpeedKmh)), color: rgba(255.0, 120.0, 196.0))
    ]
    let colW = (rect.width - padX * 2.0) / 3.0
    let lblY = rect.minY + mHy(m, 26.0)
    let valY = rect.minY + mHy(m, 52.0)

    for i in 0..<cols.count {
        let col = cols[i]
        let x = rect.minX + padX + toDouble(i) * colW
        canvas.drawText(text: col.label, x: x, y: lblY, size: mSp(m, 12.0), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.left)
        canvas.drawText(text: col.value, x: x, y: valY, size: mSp(m, 22.0), weight: DashFontWeight.heavy, color: col.color, align: DashTextAlign.left, monoDigits: true)
    }

    // Lower Zone: Compact frameless Priority Tire Pressure (`drawTirePressureWidget`) preempts optional speed trace!
    let lowerRect = DashRect(
        x: rect.minX + padX,
        y: rect.minY + mHy(m, 76.0),
        width: dMax(40.0, rect.width - padX * 2.0),
        height: dMax(20.0, rect.maxY - (rect.minY + mHy(m, 82.0)))
    )
    let tm = dClamp(ctx.fx.tireMix, 0.0, 1.0)
    if tm > 0.02 {
        canvas.drawLine(
            x1: lowerRect.minX, y1: lowerRect.minY - mHy(m, 6.0),
            x2: lowerRect.maxX, y2: lowerRect.minY - mHy(m, 6.0),
            color: rgba(255.0, 255.0, 255.0, 0.12 * tm), width: mLine(m, 1.4)
        )
        let tpH = mHy(m, 24.0)
        let tpCompact = DashRect(x: lowerRect.x, y: lowerRect.minY + mHy(m, 4.0), width: lowerRect.width, height: tpH)
        drawTirePressureWidget(canvas: canvas, rect: tpCompact, ctx: ctx, pal: pal, showFrame: false)
    }

    if tm < 0.98 && lowerRect.height >= mHy(m, 28.0) {
        let sa = 1.0 - tm
        let samples: [Double] = s.speedHistory.isEmpty ? [0.0, s.speedKmh] : s.speedHistory
        let peak = dMax(maxScale, listMaxDouble(samples, 0.0) * 1.05)
        let n = iMax(2, samples.count)
        let line = DashPath()
        var lastX = lowerRect.minX
        var lastY = lowerRect.maxY
        for idx in 0..<samples.count {
            let px = lowerRect.minX + lowerRect.width * toDouble(idx) / toDouble(n - 1)
            let py = lowerRect.maxY - dClamp(samples[idx] / peak, 0.0, 1.0) * (lowerRect.height - mHy(m, 12.0))
            if idx == 0 {
                line.moveTo(px, py)
            } else {
                line.lineTo(px, py)
            }
            lastX = px
            lastY = py
        }
        canvas.strokePath(
            path: line,
            color: withAlpha(hp.magenta, 0.82 * sa),
            lineWidth: mLine(m, 2.2),
            cap: DashLineCap.round,
            join: DashLineJoin.round,
            dash: nil
        )
        canvas.fillCircle(cx: lastX, cy: lastY, radius: mPx(m, 3.4), color: rgba(255.0, 255.0, 255.0, sa))
    }
}
