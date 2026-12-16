// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// @ninebot-theme
// id: aurorachord
// swiftCase: auroraChord
// kotlinCase: AURORA_CHORD
// tier: official
// order: 120
// name: 极光弦澜
// shortTag: 极简天际光幕
// subtitle: 全屏丝绸光幕 · 随速天际流翼 · 潮汐峰脊负载
// description: 极简全动态丝绸天际座舱：两层柔滑流光帷幕与极夜呼吸天光在全屏无界漫游，留出纯粹深邃的读数视野；超大号雕塑车速配随速展开的天际光翼，中部以单峰潮汐光脊一体呈现整瓦功率与纵向 G 值。
// author: @Fancy
// authorUrl: https://github.com/zyfzsi
// appearance: dark
// brands: all
// screens: all
// tags: minimal, scifi
// entry: drawAuroraChordTheme
// reactive: true
// navigation: true
// mapBackdrop: true
// continuousDynamic: true

// MARK: - Official Dynamic Theme: AURORA CHORD 极光弦澜 (Spec v3.3 Clean Full-Screen Horizon Veil)
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.
//
// Motion Continuity Invariant:
//   - Ambient phases use `periodicRad(now, periodSec)` which wraps at exact 2*PI multiples (zero jump).
//   - Speed-coupled phases (`ctx.fx.warpPhase`, `ctx.fx.starPhase`) are ONLY ever multiplied by exact
//     integers (1x or 2x of 2*PI) and blended smoothly via `dLerp` (never fractional multipliers or sign flips).

private struct AuroraVeilMotion {
    let slowA: Double
    let slowB: Double
    let silkFrontRad: Double
    let silkBackRad: Double
    let breathRad: Double
    let pulseRad: Double
    let speedFrac: Double
    let outFrac: Double
    let regFrac: Double
    let holdFrac: Double
    let redline: Double
    let regenBlend: Double
    let bankTiltY: Double
}

private func periodicRad(now: Double, periodSec: Double) -> Double {
    let cyc = dRem(dAbs(now), periodSec)
    return (cyc / periodSec) * DASH_PI * 2.0
}

private func makeAuroraVeilPalette(speedHeat: Double) -> DashThemePalette {
    let glacialSky = rgba(76.0, 206.0, 255.0)
    let mistIndigo = rgba(132.0, 148.0, 255.0)
    let sunsetRose = rgba(255.0, 102.0, 138.0)
    let seaMint = rgba(56.0, 234.0, 168.0)

    let primary = mixColor(glacialSky, sunsetRose, speedHeat * 0.68)

    return DashThemePalette(
        isDark: true,
        bgPrimary: rgba(4.0, 8.0, 16.0),
        surfaceFill: rgba(10.0, 18.0, 32.0),
        surfaceStroke: withAlpha(primary, 0.30),
        trackFill: rgba(136.0, 164.0, 198.0, 0.16),
        textPrimary: rgba(246.0, 250.0, 255.0),
        textSecondary: rgba(180.0, 200.0, 224.0),
        textMuted: rgba(114.0, 138.0, 168.0),
        accentPrimary: primary,
        accentSecondary: mistIndigo,
        accentWarn: rgba(255.0, 188.0, 76.0),
        accentDanger: rgba(255.0, 78.0, 112.0),
        accentRegen: seaMint
    )
}

private func buildAuroraVeilMotion(ctx: DashThemeContext) -> AuroraVeilMotion {
    // Pure wall-clock exact 2*PI periodic phases (9s / 12s / 18s / 24s) so the background glides
    // at ~2.5 px/frame with zero throttle-induced lurching and zero modulo wrap jumps.
    let slowA = periodicRad(now: ctx.now, periodSec: 18.0)
    let slowB = periodicRad(now: ctx.now, periodSec: 24.0)
    let silkFrontRad = periodicRad(now: ctx.now, periodSec: 9.5)
    let silkBackRad = periodicRad(now: ctx.now, periodSec: 13.5)
    let breathRad = periodicRad(now: ctx.now, periodSec: 6.0)
    let pulseRad = periodicRad(now: ctx.now, periodSec: 3.2)

    let outF = dClamp(ctx.fx.loadOutFrac, 0.0, 1.0)
    let regF = dClamp(ctx.fx.loadRegenFrac, 0.0, 1.0)
    let rawRegen = dClamp((regF - outF + 0.02) * 2.2, 0.0, 1.0)
    let regenBlend = smoothstep(rawRegen)
    let bankY = dClamp(ctx.fx.rollOffset / 14.0, -1.0, 1.0) * ctx.screen.height * 0.032

    return AuroraVeilMotion(
        slowA: slowA,
        slowB: slowB,
        silkFrontRad: silkFrontRad,
        silkBackRad: silkBackRad,
        breathRad: breathRad,
        pulseRad: pulseRad,
        speedFrac: dClamp(ctx.fx.speedFrac, 0.0, 1.0),
        outFrac: outF,
        regFrac: regF,
        holdFrac: dClamp(ctx.fx.loadHoldFrac, 0.0, 1.0),
        redline: dClamp(ctx.fx.redlineGlow, 0.0, 1.0),
        regenBlend: regenBlend,
        bankTiltY: bankY
    )
}

private func silkWaveY(
    baseY: Double,
    amp: Double,
    wavelengths: Double,
    phaseRad: Double,
    subPhaseRad: Double,
    phaseOffset: Double,
    u: Double,
    bankTiltY: Double
) -> Double {
    let spatial = u * DASH_PI * 2.0 * wavelengths + phaseOffset
    let wave = dSin(spatial - phaseRad) + 0.32 * dSin(spatial * 1.6 - subPhaseRad)
    let bank = (u - 0.5) * 2.0 * bankTiltY
    return baseY + wave * amp + bank
}

private func drawSilkVeilLayer(
    canvas: DashCanvas,
    sp: DashScreenProfile,
    m: DashScaleMetrics,
    baseY: Double,
    amp: Double,
    veilDepth: Double,
    wavelengths: Double,
    phaseRad: Double,
    subPhaseRad: Double,
    phaseOffset: Double,
    crestColor: DashColor,
    veilAlpha: Double,
    rimAlpha: Double,
    rimWidth: Double,
    bankTiltY: Double
) {
    let segs = 20
    var xs: [Double] = []
    var ys: [Double] = []
    var minY = sp.height
    var maxY = 0.0

    for idx in 0...segs {
        let u = toDouble(idx) / toDouble(segs)
        let px = sp.width * u
        let py = silkWaveY(
            baseY: baseY,
            amp: amp,
            wavelengths: wavelengths,
            phaseRad: phaseRad,
            subPhaseRad: subPhaseRad,
            phaseOffset: phaseOffset,
            u: u,
            bankTiltY: bankTiltY
        )
        xs.append(px)
        ys.append(py)
        if py < minY {
            minY = py
        }
        if py > maxY {
            maxY = py
        }
    }

    let rimPath = DashPath()
    let veilPath = DashPath()
    rimPath.moveTo(xs[0], ys[0])
    veilPath.moveTo(xs[0], ys[0])

    for idx in 0..<segs {
        let mx = (xs[idx] + xs[idx + 1]) * 0.5
        let my = (ys[idx] + ys[idx + 1]) * 0.5
        if idx == segs - 1 {
            rimPath.quadTo(xs[idx], ys[idx], xs[idx + 1], ys[idx + 1])
            veilPath.quadTo(xs[idx], ys[idx], xs[idx + 1], ys[idx + 1])
        } else {
            rimPath.quadTo(xs[idx], ys[idx], mx, my)
            veilPath.quadTo(xs[idx], ys[idx], mx, my)
        }
    }

    let botY = dMin(sp.height, maxY + veilDepth)
    veilPath.lineTo(sp.width, botY)
    veilPath.lineTo(0.0, botY)
    veilPath.close()

    canvas.save()
    canvas.clipPath(path: veilPath, evenOdd: false)
    canvas.fillLinearGradient(
        rect: DashRect(x: 0.0, y: minY - 2.0, width: sp.width, height: dMax(8.0, botY - minY + 4.0)),
        x1: sp.width * 0.5,
        y1: minY,
        x2: sp.width * 0.5,
        y2: botY,
        colors: [
            withAlpha(crestColor, veilAlpha),
            withAlpha(crestColor, veilAlpha * 0.35),
            withAlpha(crestColor, 0.0)
        ],
        locations: [0.0, 0.45, 1.0]
    )
    canvas.restore()

    if rimAlpha > 0.01 {
        canvas.strokePath(
            path: rimPath,
            color: withAlpha(lightenColor(crestColor, 0.28), rimAlpha),
            lineWidth: mLine(m, rimWidth),
            cap: DashLineCap.round,
            join: DashLineJoin.round,
            dash: nil
        )
    }
}

private func drawAuroraCleanFullScreenBackdrop(
    canvas: DashCanvas,
    ctx: DashThemeContext,
    pal: DashThemePalette,
    motion: AuroraVeilMotion
) {
    let sp = ctx.screen
    let m = ctx.metrics
    let fullRect = DashRect(x: 0.0, y: 0.0, width: sp.width, height: sp.height)

    // 1. Calm nocturnal velvet sky (decoupled from fast power blips so the backdrop never flashes or twitches)
    let speedHeat = smoothstep(dClamp((motion.speedFrac - 0.74) / 0.26, 0.0, 1.0))
    let topSky = mixColor(rgba(7.0, 15.0, 28.0), rgba(22.0, 12.0, 26.0), speedHeat * 0.65)
    let midSky = rgba(4.0, 9.0, 17.0)
    let botSky = rgba(4.0, 8.0, 15.0)

    canvas.fillLinearGradient(
        rect: fullRect,
        x1: sp.width * 0.5,
        y1: 0.0,
        x2: sp.width * 0.5,
        y2: sp.height,
        colors: [topSky, midSky, botSky],
        locations: [0.0, 0.58, 1.0]
    )

    // 2. Two slow-breathing Turrell-style diffuse atmospheric domes (18s / 24s exact periodic cycles)
    let domeAx = sp.width * (0.34 + 0.14 * dSin(motion.slowA))
    let domeAy = sp.height * (0.14 + 0.06 * dCos(motion.slowB))
    canvas.drawRadialGlow(
        cx: domeAx,
        cy: domeAy,
        radius: dMax(sp.width, sp.height) * 0.56,
        innerColor: withAlpha(pal.accentPrimary, 0.16 + 0.05 * motion.speedFrac),
        outerColor: withAlpha(pal.accentPrimary, 0.0)
    )

    let domeBx = sp.width * (0.74 + 0.12 * dCos(motion.slowB))
    let domeBy = sp.height * (0.50 + 0.07 * dSin(motion.slowA))
    let secondaryGlowCol = mixColor(pal.accentSecondary, pal.accentDanger, speedHeat * 0.55)
    canvas.drawRadialGlow(
        cx: domeBx,
        cy: domeBy,
        radius: dMax(sp.width, sp.height) * 0.50,
        innerColor: withAlpha(secondaryGlowCol, 0.14 + 0.05 * motion.speedFrac),
        outerColor: withAlpha(secondaryGlowCol, 0.0)
    )

    // 3. Soft upper-sky northern mist crest (stays high near top edge so hero speed sits in clean velvet air)
    let skyAmp = sp.height * (0.015 + 0.008 * motion.speedFrac)
    drawSilkVeilLayer(
        canvas: canvas,
        sp: sp,
        m: m,
        baseY: sp.height * 0.095,
        amp: skyAmp,
        veilDepth: sp.height * 0.20,
        wavelengths: 0.90,
        phaseRad: motion.slowA,
        subPhaseRad: motion.slowB,
        phaseOffset: 0.6,
        crestColor: mixColor(pal.accentPrimary, pal.accentSecondary, 0.45),
        veilAlpha: 0.11 + 0.03 * motion.speedFrac,
        rimAlpha: 0.16 + 0.05 * motion.speedFrac,
        rimWidth: 1.5,
        bankTiltY: motion.bankTiltY * 0.5
    )

    // 4. Sculptural Dual-Silk Horizon Veil (pure 9.5s / 13.5s inertial glide, zero throttle/regen twitch)
    let backAmp = sp.height * (0.022 + 0.012 * motion.speedFrac)
    drawSilkVeilLayer(
        canvas: canvas,
        sp: sp,
        m: m,
        baseY: sp.height * 0.545,
        amp: backAmp,
        veilDepth: sp.height * 0.24,
        wavelengths: 0.85,
        phaseRad: motion.silkBackRad,
        subPhaseRad: motion.slowB,
        phaseOffset: 2.1,
        crestColor: mixColor(pal.accentSecondary, pal.accentPrimary, 0.35),
        veilAlpha: 0.12 + 0.04 * motion.speedFrac,
        rimAlpha: 0.20 + 0.06 * motion.speedFrac,
        rimWidth: 1.5,
        bankTiltY: motion.bankTiltY
    )

    let frontAmp = sp.height * (0.026 + 0.014 * motion.speedFrac)
    drawSilkVeilLayer(
        canvas: canvas,
        sp: sp,
        m: m,
        baseY: sp.height * 0.585,
        amp: frontAmp,
        veilDepth: sp.height * 0.25,
        wavelengths: 1.10,
        phaseRad: motion.silkFrontRad,
        subPhaseRad: motion.slowA,
        phaseOffset: 0.0,
        crestColor: pal.accentPrimary,
        veilAlpha: 0.16 + 0.05 * motion.speedFrac,
        rimAlpha: 0.32 + 0.10 * motion.speedFrac,
        rimWidth: 1.9,
        bankTiltY: motion.bankTiltY
    )
}

private func drawAuroraMinimalHero(
    canvas: DashCanvas,
    ctx: DashThemeContext,
    stage: ResponsiveStage,
    pal: DashThemePalette,
    motion: AuroraVeilMotion
) {
    let hero = stage.upperHeroSlot.rect
    let m = ctx.metrics
    let s = ctx.s

    // 1. Minimalist top whisper row: live source dot + label on left, mandatory HH:mm clock on right
    let headerY = hero.minY + hero.height * 0.125
    let src = sourceIndicator(s: s, darkStyle: true)
    let dotBreath = 0.72 + 0.28 * dSin(motion.breathRad)
    let dotR = mPx(m, 3.6)
    canvas.fillCircle(
        cx: hero.minX + dotR,
        cy: headerY,
        radius: dotR,
        color: withAlpha(src.color, dotBreath)
    )

    let headerTagPt = dMin(mSp(m, 13.0), hero.height * 0.105)
    canvas.drawText(
        text: truncateLabel(src.label, hero.width >= mWx(m, 300.0) ? 14 : 9),
        x: hero.minX + dotR * 2.0 + mWx(m, 7.0),
        y: headerY,
        size: headerTagPt,
        weight: DashFontWeight.bold,
        color: pal.textSecondary,
        align: DashTextAlign.left,
        monoDigits: true
    )

    let clockPt = dClamp(dMin(mSp(m, 20.5), hero.height * 0.135), m.isCompactScreen ? 10.5 : 17.5, mSp(m, 24.0))
    canvas.drawText(
        text: snapshotClockText(s),
        x: hero.maxX,
        y: headerY,
        size: clockPt,
        weight: DashFontWeight.heavy,
        color: pal.textPrimary,
        align: DashTextAlign.right,
        monoDigits: true
    )

    // 2. Spacious Sculptural Hero Speed (zero side clutter)
    let speedVal = iMax(0, roundInt(s.speedKmh))
    let speedText = "\(speedVal)"
    let isThreeDigit = strLen(speedText) >= 3
    let baseSpeedPt = isThreeDigit ? 120.0 : 154.0
    let speedPt = dMin(
        mSp(m, baseSpeedPt),
        dMin(hero.height * 0.67, hero.width * (isThreeDigit ? 0.46 : 0.56))
    )
    let speedCx = hero.midX
    let speedCy = hero.minY + hero.height * 0.535

    let haloPulse = 0.88 + 0.12 * dSin(motion.breathRad)
    canvas.drawRadialGlow(
        cx: speedCx,
        cy: speedCy,
        radius: speedPt * 0.96,
        innerColor: withAlpha(pal.accentPrimary, (0.10 + 0.12 * motion.speedFrac) * haloPulse),
        outerColor: withAlpha(pal.accentPrimary, 0.0)
    )

    let gradTop = rgba(252.0, 254.0, 255.0)
    let gradMid = mixColor(rgba(234.0, 246.0, 255.0), rgba(255.0, 228.0, 236.0), motion.redline * 0.8)
    let gradBot = mixColor(
        mixColor(rgba(168.0, 226.0, 255.0), rgba(164.0, 244.0, 214.0), motion.regenBlend),
        rgba(255.0, 128.0, 156.0),
        motion.redline * 0.85
    )
    canvas.drawGradientText(
        text: speedText,
        x: speedCx,
        y: speedCy,
        size: speedPt,
        colors: [gradTop, gradMid, gradBot],
        glowColor: withAlpha(pal.accentPrimary, 0.34 + 0.24 * motion.redline),
        skew: 0.0,
        align: DashTextAlign.center,
        kern: isThreeDigit ? -2.4 : -1.6,
        horizontal: false
    )

    // 3. Single Architectural Horizon Light-Wing beneath the speed
    let unitY = hero.maxY - hero.height * 0.105
    let unitPt = dMin(mSp(m, 13.5), hero.height * 0.095)
    canvas.drawText(
        text: "km/h",
        x: speedCx,
        y: unitY,
        size: unitPt,
        weight: DashFontWeight.bold,
        color: pal.textSecondary,
        align: DashTextAlign.center,
        kern: 1.5
    )

    let innerGap = unitPt * 2.45
    let maxWingSpan = hero.width * 0.36 - innerGap
    if maxWingSpan > mWx(m, 20.0) {
        // Subtle dim reference track
        let trackCol = rgba(148.0, 176.0, 210.0, 0.14)
        let trackW = mLine(m, 1.6)
        canvas.drawLine(
            x1: speedCx - innerGap - maxWingSpan,
            y1: unitY,
            x2: speedCx - innerGap,
            y2: unitY,
            color: trackCol,
            width: trackW,
            cap: DashLineCap.round
        )
        canvas.drawLine(
            x1: speedCx + innerGap,
            y1: unitY,
            x2: speedCx + innerGap + maxWingSpan,
            y2: unitY,
            color: trackCol,
            width: trackW,
            cap: DashLineCap.round
        )

        // Dynamic lit horizon wing (gentle idle breath at 0 km/h, expands symmetrically with speed)
        let idleStub = 0.07 + 0.03 * dSin(motion.breathRad)
        let wingFrac = dClamp(idleStub + (1.0 - idleStub) * motion.speedFrac, 0.0, 1.0)
        let litSpan = maxWingSpan * wingFrac
        let wingCol = mixColor(pal.accentPrimary, pal.accentDanger, motion.redline * 0.65)
        let litW = mLine(m, 2.4)

        let leftTipX = speedCx - innerGap - litSpan
        let rightTipX = speedCx + innerGap + litSpan
        canvas.drawLine(
            x1: leftTipX,
            y1: unitY,
            x2: speedCx - innerGap,
            y2: unitY,
            color: withAlpha(wingCol, 0.88),
            width: litW,
            cap: DashLineCap.round
        )
        canvas.drawLine(
            x1: speedCx + innerGap,
            y1: unitY,
            x2: rightTipX,
            y2: unitY,
            color: withAlpha(wingCol, 0.88),
            width: litW,
            cap: DashLineCap.round
        )

        if motion.speedFrac > 0.02 {
            let glowR = mPx(m, 9.0)
            canvas.drawRadialGlow(
                cx: leftTipX,
                cy: unitY,
                radius: glowR,
                innerColor: withAlpha(wingCol, 0.45),
                outerColor: withAlpha(wingCol, 0.0)
            )
            canvas.drawRadialGlow(
                cx: rightTipX,
                cy: unitY,
                radius: glowR,
                innerColor: withAlpha(wingCol, 0.45),
                outerColor: withAlpha(wingCol, 0.0)
            )
        }
    }
}

private func drawTideLoadCrest(
    canvas: DashCanvas,
    xStart: Double,
    xEnd: Double,
    baseY: Double,
    peakHeight: Double,
    directionSign: Double,
    crestColor: DashColor,
    m: DashScaleMetrics
) {
    let span = xEnd - xStart
    if dAbs(span) < 3.0 || peakHeight < 1.2 {
        return
    }
    let samples = 16
    var xs: [Double] = []
    var ys: [Double] = []
    for idx in 0...samples {
        let u = toDouble(idx) / toDouble(samples)
        let px = xStart + span * u
        // Smooth raised-cosine bell crest (zero kinks at both ends, sleek luminous apex)
        let bell = 0.5 * (1.0 - dCos(u * DASH_PI * 2.0))
        let skewedU = u < 0.65 ? (u / 0.65 * 0.5) : (0.5 + (u - 0.65) / 0.35 * 0.5)
        let shape = 0.5 * (1.0 - dCos(skewedU * DASH_PI * 2.0))
        let h = peakHeight * (0.35 * bell + 0.65 * shape)
        xs.append(px)
        ys.append(baseY + directionSign * h)
    }

    let rimPath = DashPath()
    let fillPath = DashPath()
    rimPath.moveTo(xs[0], ys[0])
    fillPath.moveTo(xs[0], baseY)
    fillPath.lineTo(xs[0], ys[0])

    for idx in 0..<samples {
        let mx = (xs[idx] + xs[idx + 1]) * 0.5
        let my = (ys[idx] + ys[idx + 1]) * 0.5
        if idx == samples - 1 {
            rimPath.quadTo(xs[idx], ys[idx], xs[idx + 1], ys[idx + 1])
            fillPath.quadTo(xs[idx], ys[idx], xs[idx + 1], ys[idx + 1])
        } else {
            rimPath.quadTo(xs[idx], ys[idx], mx, my)
            fillPath.quadTo(xs[idx], ys[idx], mx, my)
        }
    }
    fillPath.lineTo(xs[samples], baseY)
    fillPath.close()

    let leftX = dMin(xStart, xEnd)
    let rightX = dMax(xStart, xEnd)
    let topY = dMin(baseY, baseY + directionSign * peakHeight)
    let botY = dMax(baseY, baseY + directionSign * peakHeight)

    canvas.save()
    canvas.clipPath(path: fillPath, evenOdd: false)
    canvas.fillLinearGradient(
        rect: DashRect(x: leftX, y: topY - 2.0, width: dMax(4.0, rightX - leftX), height: dMax(4.0, botY - topY + 4.0)),
        x1: (leftX + rightX) * 0.5,
        y1: baseY + directionSign * peakHeight,
        x2: (leftX + rightX) * 0.5,
        y2: baseY,
        colors: [withAlpha(crestColor, 0.46), withAlpha(crestColor, 0.05)],
        locations: [0.0, 1.0]
    )
    canvas.restore()

    canvas.strokePath(
        path: rimPath,
        color: withAlpha(lightenColor(crestColor, 0.25), 0.92),
        lineWidth: mLine(m, 2.2),
        cap: DashLineCap.round,
        join: DashLineJoin.round,
        dash: nil
    )

    canvas.drawRadialGlow(
        cx: xEnd,
        cy: baseY,
        radius: mPx(m, 11.0),
        innerColor: withAlpha(crestColor, 0.50),
        outerColor: withAlpha(crestColor, 0.0)
    )
    canvas.fillCircle(cx: xEnd, cy: baseY, radius: mPx(m, 2.8), color: rgba(248.0, 252.0, 255.0, 0.95))
}

private func drawAuroraTideLoadInstrument(
    canvas: DashCanvas,
    ctx: DashThemeContext,
    stage: ResponsiveStage,
    pal: DashThemePalette,
    motion: AuroraVeilMotion
) {
    let midR = stage.midLoadSlot.rect
    let m = ctx.metrics
    let pm = dClamp(ctx.fx.powerMix, 0.0, 1.0)
    let gm = dClamp(1.0 - ctx.fx.powerMix, 0.0, 1.0)

    let readoutW = dClamp(midR.width * 0.28, mWx(m, 146.0), mWx(m, 228.0))
    let axisX0 = midR.minX
    let axisX1 = dMax(axisX0 + mWx(m, 90.0), midR.maxX - readoutW - mWx(m, 22.0))
    let axisW = axisX1 - axisX0
    let axisY = midR.minY + midR.height * 0.54
    let originX = axisX0 + axisW * 0.28
    let leftSpan = originX - axisX0
    let rightSpan = axisX1 - originX
    let maxCrestH = dMax(mHy(m, 12.0), midR.height * 0.42)

    // 1. Clean hairline horizon axis
    canvas.drawLine(
        x1: axisX0,
        y1: axisY,
        x2: axisX1,
        y2: axisY,
        color: rgba(156.0, 184.0, 218.0, 0.20),
        width: mLine(m, 1.5),
        cap: DashLineCap.round
    )

    // Subtle idle breathing wave when parked at 0 load
    let idleFade = dClamp(1.0 - (motion.outFrac + motion.regFrac) * 6.0, 0.0, 1.0)
    if idleFade > 0.04 {
        let breathW = rightSpan * (0.28 + 0.08 * dSin(motion.breathRad))
        let breathH = mHy(m, 4.5) * (0.65 + 0.35 * dSin(motion.breathRad)) * idleFade
        drawTideLoadCrest(
            canvas: canvas,
            xStart: originX,
            xEnd: originX + breathW,
            baseY: axisY,
            peakHeight: breathH,
            directionSign: -1.0,
            crestColor: withAlpha(pal.accentPrimary, 0.55 * idleFade),
            m: m
        )
    }

    // 2. Upward Tide Crest for Drive Output (W > 0) or +G Acceleration
    if motion.outFrac > 0.008 {
        let actX = originX + rightSpan * motion.outFrac
        let crestH = maxCrestH * (0.22 + 0.78 * motion.outFrac)
        let outCol = mixColor(
            pal.accentPrimary,
            pal.accentDanger,
            dClamp((motion.outFrac - 0.65) / 0.35, 0.0, 1.0)
        )
        drawTideLoadCrest(
            canvas: canvas,
            xStart: originX,
            xEnd: actX,
            baseY: axisY,
            peakHeight: crestH,
            directionSign: -1.0,
            crestColor: outCol,
            m: m
        )
    }

    // 3. Downward Tide Crest for Regenerative Braking (W < 0) or -G Braking
    if motion.regFrac > 0.008 {
        let regX = originX - leftSpan * motion.regFrac
        let crestH = maxCrestH * 0.85 * (0.24 + 0.76 * motion.regFrac)
        let regCol = pm >= 0.5 ? pal.accentRegen : pal.accentWarn
        drawTideLoadCrest(
            canvas: canvas,
            xStart: originX,
            xEnd: regX,
            baseY: axisY,
            peakHeight: crestH,
            directionSign: 1.0,
            crestColor: regCol,
            m: m
        )
    }

    // Origin anchor pearl + subtle peak-hold pearl
    canvas.fillCircle(cx: originX, cy: axisY, radius: mPx(m, 2.6), color: rgba(226.0, 238.0, 252.0, 0.72))
    if motion.holdFrac > 0.04 {
        let holdX = originX + rightSpan * motion.holdFrac
        canvas.fillCircle(cx: holdX, cy: axisY, radius: mPx(m, 2.6), color: withAlpha(pal.accentWarn, 0.85))
    }

    // 4. Right Focal Readout: Shared Integer Watts (W) <-> Longitudinal G-Force (±G)
    let valY = midR.minY + midR.height * 0.42
    let subY = midR.maxY - mHy(m, 5.0)
    let subPt = dMin(mSp(m, 12.2), midR.height * 0.17)

    if pm > 0.02 {
        let liveW = ctx.s.vehiclePowerWatts ?? ctx.fx.lastValidPowerWatts
        let rw = roundInt(liveW)
        let wStr = "\(rw)"
        let isWide = strLen(wStr) >= 4
        let numPt = dMin(mSp(m, isWide ? 38.0 : 44.0), midR.height * 0.50)
        let unitPt = dMin(mSp(m, 17.5), midR.height * 0.24)
        let numRightX = midR.maxX - unitPt * 1.24

        let redHot = liveW < -40.0 ? 0.0 : dClamp((motion.outFrac - 0.70) / 0.30, 0.0, 1.0)
        let wCol = liveW < -40.0
            ? lightenColor(pal.accentRegen, 0.18)
            : mixColor(mixColor(pal.textPrimary, pal.accentWarn, dClamp((motion.outFrac - 0.48) / 0.30, 0.0, 1.0)), pal.accentDanger, redHot)

        canvas.drawText(
            text: wStr,
            x: numRightX,
            y: valY,
            size: numPt,
            weight: DashFontWeight.heavy,
            color: withAlpha(wCol, pm),
            align: DashTextAlign.right,
            monoDigits: true,
            glowColor: withAlpha(liveW < -40.0 ? pal.accentRegen : pal.accentPrimary, 0.28 * pm),
            kern: -0.8
        )
        canvas.drawText(
            text: "W",
            x: midR.maxX,
            y: valY + numPt * 0.15,
            size: unitPt,
            weight: DashFontWeight.bold,
            color: withAlpha(pal.textSecondary, pm),
            align: DashTextAlign.right
        )

        let peakW = roundInt(dMax(ctx.s.peakPowerWatts, dMax(0.0, liveW)))
        let subText = liveW < -40.0 ? "动能回收" : (peakW >= 50 ? "峰值 \(peakW)W" : "实时功率")
        canvas.drawText(
            text: subText,
            x: midR.maxX,
            y: subY,
            size: subPt,
            weight: DashFontWeight.semibold,
            color: withAlpha(pal.textMuted, pm),
            align: DashTextAlign.right,
            monoDigits: true
        )
    }

    if gm > 0.02 {
        let gVal = ctx.s.longitudinalG
        let gStr = dAbs(gVal) < 0.03 ? "0.00" : fmtSigned2(gVal)
        let numPt = dMin(mSp(m, 38.0), midR.height * 0.48)
        let unitPt = dMin(mSp(m, 17.5), midR.height * 0.24)
        let numRightX = midR.maxX - unitPt * 1.18

        let gCol = gVal < -0.04
            ? lightenColor(pal.accentWarn, 0.16)
            : mixColor(pal.textPrimary, pal.accentPrimary, dClamp(motion.outFrac, 0.0, 1.0))

        canvas.drawText(
            text: gStr,
            x: numRightX,
            y: valY,
            size: numPt,
            weight: DashFontWeight.heavy,
            color: withAlpha(gCol, gm),
            align: DashTextAlign.right,
            monoDigits: true,
            glowColor: withAlpha(pal.accentPrimary, 0.24 * gm),
            kern: -0.6
        )
        canvas.drawText(
            text: "G",
            x: midR.maxX,
            y: valY + numPt * 0.15,
            size: unitPt,
            weight: DashFontWeight.bold,
            color: withAlpha(pal.textSecondary, gm),
            align: DashTextAlign.right
        )

        let gSub = gVal < -0.04
            ? "制动峰值 \(fmt2(ctx.fx.gPeak))G"
            : (ctx.fx.gPeak >= 0.05 ? "加速峰值 \(fmt2(ctx.fx.gPeak))G" : "纵向加速度")
        canvas.drawText(
            text: gSub,
            x: midR.maxX,
            y: subY,
            size: subPt,
            weight: DashFontWeight.semibold,
            color: withAlpha(pal.textMuted, gm),
            align: DashTextAlign.right,
            monoDigits: true
        )
    }
}

private func auroraCleanTireAlert(pressure: Double?, tempC: Double?) -> Int {
    let p = pressure ?? 2.4
    let t = tempC ?? 25.0
    if (pressure != nil && (p < 1.55 || p > 3.35)) || (tempC != nil && t >= 62.0) {
        return 2
    }
    if (pressure != nil && (p < 1.85 || p > 3.10)) || (tempC != nil && t >= 52.0) {
        return 1
    }
    return 0
}

private func drawAuroraCleanWheelTire(
    canvas: DashCanvas,
    x0: Double,
    cy: Double,
    wheelTag: String,
    pressure: Double?,
    tempC: Double?,
    m: DashScaleMetrics,
    pal: DashThemePalette,
    alpha: Double
) {
    let alert = auroraCleanTireAlert(pressure: pressure, tempC: tempC)
    let dotCol: DashColor
    let valCol: DashColor
    if alert == 2 {
        dotCol = pal.accentDanger
        valCol = pal.accentDanger
    } else if alert == 1 {
        dotCol = pal.accentWarn
        valCol = pal.accentWarn
    } else {
        dotCol = pal.accentPrimary
        valCol = pal.textPrimary
    }

    let pStr = pressure != nil ? fmt1(pressure ?? 0.0) : "--"
    let tStr = tempC != nil ? "\(roundInt(tempC ?? 0.0))°C" : "--°C"

    // Spec v3.3: Frameless, zero `bar` unit, enlarged subordinate value (~17.5pt on 5", strictly inside 16.0..19.0pt)
    let valPt = m.isCompactScreen ? dClamp(mSp(m, 17.5), 10.5, 15.0) : dClamp(mSp(m, 17.5), 16.5, 18.5)
    let tagPt = m.isCompactScreen ? mSp(m, 13.0) : dClamp(mSp(m, 13.5), 12.5, 14.5)
    let dotR = mPx(m, 2.8)

    canvas.fillCircle(
        cx: x0 + dotR,
        cy: cy,
        radius: dotR,
        color: withAlpha(dotCol, (alert > 0 ? 1.0 : 0.85) * alpha)
    )

    let tagX = x0 + dotR * 2.0 + mWx(m, 5.0)
    canvas.drawText(
        text: wheelTag,
        x: tagX,
        y: cy,
        size: tagPt,
        weight: DashFontWeight.bold,
        color: withAlpha(alert > 0 ? dotCol : pal.textMuted, alpha),
        align: DashTextAlign.left,
        monoDigits: true
    )

    let valX = tagX + tagPt * 0.98
    canvas.drawText(
        text: pStr,
        x: valX,
        y: cy,
        size: valPt,
        weight: DashFontWeight.heavy,
        color: withAlpha(valCol, alpha),
        align: DashTextAlign.left,
        monoDigits: true
    )

    let tempX = valX + valPt * 1.98
    let tempHot = alert > 0 && (tempC ?? 25.0) >= 52.0
    canvas.drawText(
        text: tStr,
        x: tempX,
        y: cy + mHy(m, 0.5),
        size: tagPt,
        weight: DashFontWeight.semibold,
        color: withAlpha(tempHot ? dotCol : pal.textSecondary, 0.90 * alpha),
        align: DashTextAlign.left,
        monoDigits: true
    )
}

private func drawAuroraCleanStat(
    canvas: DashCanvas,
    x: Double,
    y: Double,
    label: String,
    value: String,
    unit: String,
    valPt: Double,
    subPt: Double,
    valColor: DashColor,
    pal: DashThemePalette,
    m: DashScaleMetrics,
    rightAligned: Bool
) {
    if rightAligned {
        let unitCharFactor = strLen(unit) <= 2 ? 0.78 : 0.62
        let unitW = strLen(unit) > 0 ? (subPt * toDouble(strLen(unit)) * unitCharFactor + mWx(m, 5.0)) : 0.0
        if strLen(unit) > 0 {
            canvas.drawText(
                text: unit,
                x: x,
                y: y + valPt * 0.12,
                size: subPt,
                weight: DashFontWeight.semibold,
                color: pal.textMuted,
                align: DashTextAlign.right
            )
        }
        let valRightX = x - unitW
        canvas.drawText(
            text: value,
            x: valRightX,
            y: y,
            size: valPt,
            weight: DashFontWeight.heavy,
            color: valColor,
            align: DashTextAlign.right,
            monoDigits: true
        )
        let approxValW = valPt * toDouble(iMax(2, strLen(value))) * 0.60 + mWx(m, 6.0)
        canvas.drawText(
            text: label,
            x: valRightX - approxValW,
            y: y + valPt * 0.10,
            size: subPt,
            weight: DashFontWeight.semibold,
            color: pal.textMuted,
            align: DashTextAlign.right
        )
    } else {
        canvas.drawText(
            text: label,
            x: x,
            y: y + valPt * 0.10,
            size: subPt,
            weight: DashFontWeight.semibold,
            color: pal.textMuted,
            align: DashTextAlign.left
        )
        let valX = x + subPt * toDouble(strLen(label)) * 1.06 + mWx(m, 6.0)
        canvas.drawText(
            text: value,
            x: valX,
            y: y,
            size: valPt,
            weight: DashFontWeight.heavy,
            color: valColor,
            align: DashTextAlign.left,
            monoDigits: true
        )
        if strLen(unit) > 0 {
            let unitX = valX + valPt * toDouble(strLen(value)) * 0.62 + mWx(m, 4.5)
            canvas.drawText(
                text: unit,
                x: unitX,
                y: y + valPt * 0.12,
                size: subPt,
                weight: DashFontWeight.semibold,
                color: pal.textMuted,
                align: DashTextAlign.left
            )
        }
    }
}

private func drawAuroraCleanLowerDeck(
    canvas: DashCanvas,
    ctx: DashThemeContext,
    stage: ResponsiveStage,
    pal: DashThemePalette,
    motion: AuroraVeilMotion
) {
    let leftR = stage.lowerLeftSlot.rect
    let rightR = stage.lowerRightSlot.rect
    let m = ctx.metrics
    let s = ctx.s

    let row1Y = leftR.minY + leftR.height * 0.28
    let row2Y = leftR.minY + leftR.height * 0.77
    let valPt = dMin(mSp(m, 21.0), leftR.height * 0.35)
    let subPt = dMin(mSp(m, 12.2), leftR.height * 0.20)

    // Left Wing Row 1: Trip Distance + Range (or Max Speed when range unavailable)
    drawAuroraCleanStat(
        canvas: canvas,
        x: leftR.minX,
        y: row1Y,
        label: "里程",
        value: fmt1(dMax(0.0, s.displayedTripDistanceKm)),
        unit: "km",
        valPt: valPt,
        subPt: subPt,
        valColor: pal.textPrimary,
        pal: pal,
        m: m,
        rightAligned: false
    )

    if let rng = s.vehicleRangeKm {
        drawAuroraCleanStat(
            canvas: canvas,
            x: leftR.maxX,
            y: row1Y,
            label: "续航",
            value: fmt1(dMax(0.0, rng)),
            unit: "km",
            valPt: valPt,
            subPt: subPt,
            valColor: pal.textPrimary,
            pal: pal,
            m: m,
            rightAligned: true
        )
    } else {
        drawAuroraCleanStat(
            canvas: canvas,
            x: leftR.maxX,
            y: row1Y,
            label: "极速",
            value: fmt1(dMax(0.0, s.maxSpeedKmh)),
            unit: "km/h",
            valPt: valPt,
            subPt: subPt,
            valColor: pal.accentWarn,
            pal: pal,
            m: m,
            rightAligned: true
        )
    }

    // Left Wing Row 2: Priority Frameless TPMS (or spacious single Avg Speed when TPMS absent)
    let tpAlpha = dClamp(ctx.fx.tireMix, 0.0, 1.0)
    if tpAlpha > 0.02 {
        let tp = ctx.effectiveTires
        let halfW = leftR.width * 0.5
        drawAuroraCleanWheelTire(
            canvas: canvas,
            x0: leftR.minX,
            cy: row2Y,
            wheelTag: "F",
            pressure: tp.frontPressureBar,
            tempC: tp.frontTemperatureC,
            m: m,
            pal: pal,
            alpha: tpAlpha
        )
        drawAuroraCleanWheelTire(
            canvas: canvas,
            x0: leftR.minX + halfW + mWx(m, 6.0),
            cy: row2Y,
            wheelTag: "R",
            pressure: tp.rearPressureBar,
            tempC: tp.rearTemperatureC,
            m: m,
            pal: pal,
            alpha: tpAlpha
        )
    } else {
        drawAuroraCleanStat(
            canvas: canvas,
            x: leftR.minX,
            y: row2Y,
            label: "均速",
            value: fmt1(dMax(0.0, s.avgSpeedKmh)),
            unit: "km/h",
            valPt: valPt * 0.92,
            subPt: subPt,
            valColor: pal.textSecondary,
            pal: pal,
            m: m,
            rightAligned: false
        )
    }

    // Right Wing: Vehicle Energy + Mandatory Live Voltage + Single Continuous Luminous Filament
    let bat = ctx.battery
    if bat.hasData || ctx.signals.hasBLEMode {
        let batCol: DashColor
        if let pct = bat.percent {
            batCol = pct <= 15 ? pal.accentDanger : (pct <= 28 ? pal.accentWarn : pal.accentRegen)
        } else if bat.voltageText != nil {
            batCol = pal.accentPrimary
        } else {
            batCol = pal.textMuted
        }

        let primaryBatVal: String
        let primaryBatTag: String
        if bat.percent != nil {
            primaryBatTag = bat.tag
            primaryBatVal = bat.percentText
        } else {
            if let vtOnly = bat.voltageText {
                primaryBatTag = "电压"
                primaryBatVal = vtOnly
            } else {
                primaryBatTag = "电量"
                primaryBatVal = "--"
            }
        }

        drawAuroraCleanStat(
            canvas: canvas,
            x: rightR.minX,
            y: row1Y,
            label: primaryBatTag,
            value: primaryBatVal,
            unit: "",
            valPt: valPt,
            subPt: subPt,
            valColor: batCol,
            pal: pal,
            m: m,
            rightAligned: false
        )

        if let vt = bat.voltageText {
            if bat.percent != nil {
                drawAuroraCleanStat(
                    canvas: canvas,
                    x: rightR.maxX,
                    y: row1Y,
                    label: "电压",
                    value: vt,
                    unit: "",
                    valPt: valPt * 0.96,
                    subPt: subPt,
                    valColor: pal.accentPrimary,
                    pal: pal,
                    m: m,
                    rightAligned: true
                )
            }
        } else if s.vehicleRangeKm != nil {
            drawAuroraCleanStat(
                canvas: canvas,
                x: rightR.maxX,
                y: row1Y,
                label: "极速",
                value: fmt1(dMax(0.0, s.maxSpeedKmh)),
                unit: "km/h",
                valPt: valPt * 0.92,
                subPt: subPt,
                valColor: pal.accentWarn,
                pal: pal,
                m: m,
                rightAligned: true
            )
        }

        // Sleek single continuous luminous energy filament (zero choppy ticks)
        let barY = row2Y
        let barW = rightR.width
        let lineH = mLine(m, 3.2)
        canvas.drawLine(
            x1: rightR.minX,
            y1: barY,
            x2: rightR.maxX,
            y2: barY,
            color: rgba(140.0, 168.0, 204.0, 0.16),
            width: lineH,
            cap: DashLineCap.round
        )

        let fillFrac = bat.hasData ? dClamp(ctx.fx.batFrac, 0.0, 1.0) : 0.0
        let fillW = barW * fillFrac
        if fillW > 2.0 {
            let tipX = rightR.minX + fillW
            canvas.drawLine(
                x1: rightR.minX,
                y1: barY,
                x2: tipX,
                y2: barY,
                color: withAlpha(batCol, 0.88),
                width: lineH,
                cap: DashLineCap.round
            )
            // Subtle traveling charge shimmer during regen (exact 1x integer phase wrap)
            let shimmerX = rightR.minX + fillW * (0.5 + 0.45 * dSin(motion.pulseRad))
            if motion.regenBlend > 0.05 {
                canvas.drawRadialGlow(
                    cx: shimmerX,
                    cy: barY,
                    radius: mPx(m, 14.0),
                    innerColor: withAlpha(lightenColor(pal.accentRegen, 0.40), 0.55 * motion.regenBlend),
                    outerColor: withAlpha(pal.accentRegen, 0.0)
                )
            }
            canvas.fillCircle(cx: tipX, cy: barY, radius: mPx(m, 2.6), color: rgba(246.0, 252.0, 255.0, 0.92))
        }
    } else {
        // Pure GPS+IMU mode: zero phone battery leak, spacious heading + smooth velocity filament
        let deg = iMax(0, roundInt(s.headingDegrees)) % 360
        drawAuroraCleanStat(
            canvas: canvas,
            x: rightR.minX,
            y: row1Y,
            label: "航向",
            value: "\(s.compassLabel) \(fmtDeg3(toDouble(deg)))°",
            unit: "",
            valPt: valPt * 0.92,
            subPt: subPt,
            valColor: pal.textPrimary,
            pal: pal,
            m: m,
            rightAligned: false
        )

        let hist = s.speedHistory
        let hCount = hist.count
        let maxS = dMax(25.0, s.maxScaleKmh)
        let waveTop = row2Y - dMin(mHy(m, 9.0), rightR.height * 0.16)
        let waveBot = row2Y + dMin(mHy(m, 5.0), rightR.height * 0.10)
        let waveH = dMax(6.0, waveBot - waveTop)

        canvas.drawLine(
            x1: rightR.minX,
            y1: waveBot,
            x2: rightR.maxX,
            y2: waveBot,
            color: rgba(140.0, 168.0, 204.0, 0.16),
            width: mLine(m, 1.6),
            cap: DashLineCap.round
        )
        if hCount >= 2 {
            let ribbon = DashPath()
            var lastX = rightR.minX
            var lastY = waveBot
            for idx in 0..<hCount {
                let u = toDouble(idx) / toDouble(hCount - 1)
                let px = rightR.minX + rightR.width * u
                let py = waveBot - waveH * dClamp(hist[idx] / maxS, 0.0, 1.0)
                if idx == 0 {
                    ribbon.moveTo(px, py)
                } else {
                    ribbon.lineTo(px, py)
                }
                lastX = px
                lastY = py
            }
            canvas.strokePath(
                path: ribbon,
                color: withAlpha(pal.accentPrimary, 0.78),
                lineWidth: mLine(m, 2.0),
                cap: DashLineCap.round,
                join: DashLineJoin.round,
                dash: nil
            )
            canvas.fillCircle(cx: lastX, cy: lastY, radius: mPx(m, 2.4), color: pal.textPrimary)
        }
    }
}

public func drawAuroraChordTheme(
    canvas: DashCanvas,
    powerFX: PowerFXState,
    reactiveFX: ReactiveThemeState,
    s: TelemetrySnapshot
) {
    let ctx = beginReactiveThemeFrame(
        themeKey: "aurorachord",
        canvas: canvas,
        state: reactiveFX,
        powerFX: powerFX,
        s: s
    )
    let motion = buildAuroraVeilMotion(ctx: ctx)
    let speedHeat = smoothstep(dClamp((motion.speedFrac - 0.74) / 0.26, 0.0, 1.0))
    let pal = makeAuroraVeilPalette(speedHeat: speedHeat)
    let stage = resolveResponsiveStage(ctx: ctx, policy: UpperLayoutPolicy.expandHeroWhenNoNav)

    // Pass 1 (Spec v3.3): Calm, spacious full-screen silk horizon & atmospheric domes (`0..W x 0..H`)
    drawAuroraCleanFullScreenBackdrop(canvas: canvas, ctx: ctx, pal: pal, motion: motion)

    // Pass 2 (Spec v3.3): Clip out native firmware keep-outs before drawing HUD readouts & navigation
    canvas.save()
    canvas.clipOutKeepouts()

    drawNavViewportWidget(
        canvas: canvas,
        slot: stage.navSlot,
        slideOffsetX: stage.navSlideOffsetX,
        ctx: ctx,
        pal: pal,
        frameStyle: NavFrameStyle.seamlessVignette
    )

    drawAuroraMinimalHero(canvas: canvas, ctx: ctx, stage: stage, pal: pal, motion: motion)
    drawAuroraTideLoadInstrument(canvas: canvas, ctx: ctx, stage: stage, pal: pal, motion: motion)
    drawAuroraCleanLowerDeck(canvas: canvas, ctx: ctx, stage: stage, pal: pal, motion: motion)

    canvas.restore()
}
