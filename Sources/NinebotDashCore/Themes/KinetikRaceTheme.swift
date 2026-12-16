// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// @ninebot-theme
// id: kinetik
// swiftCase: kinetikRace
// kotlinCase: KINETIK_RACE
// tier: official
// order: 70
// name: 动能竞速
// shortTag: 中置功率环
// subtitle: 中置功率弧环 · 红白竞速美学 · 峰值动态光晕
// description: 红白中置功率圆环风格：居中的开放式能量环直显实时整瓦功率输出与左下动能回收（无功率时同环切换为纵向 G 值），搭配底部无框能量条、右侧遥测读数与可插拔导航视口。
// author: @Fancy
// authorUrl: https://github.com/zyfzsi
// appearance: dark
// brands: all
// screens: all
// tags: racing
// entry: drawKinetikRaceTheme
// reactive: true
// navigation: true
// mapBackdrop: true
// continuousDynamic: false
// customWallpaper: true

// MARK: - Kinetik Race Theme (Spec v3.1 Reactive & Multi-Vehicle Source)
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.

public final class KinetikFXState {
    public var lastStamp: Double = -1.0
    public var powerMix: Double = 1.0
    public var outputFill: Double = 0.0
    public var regenFill: Double = 0.0
    public var holdFill: Double = 0.0
    public var scaleKW: Double = 0.5
    public var redlineGlow: Double = 0.0
    public var batFill: Double = 0.0
    public var secFill: Double = 0.0
    public var deltaFill: Double = 0.0
    public var peakAbsG: Double = 0.0
    public var loadIntensity: Double = 0.0

    public init() {}
}

public func updateKinetikFX(
    fx: KinetikFXState,
    s: TelemetrySnapshot,
    reading: PowerReading,
    bat: BatteryPresentation
) {
    let now = snapshotClockSec(s)
    let dt = (fx.lastStamp > 0.0 && now > fx.lastStamp) ? (now - fx.lastStamp) : -1.0
    let snap = (dt <= 0.0 || dt > 2.0)

    let hasPower = (s.vehiclePowerWatts != nil)
    let targetPowerMix = hasPower ? 1.0 : 0.0

    let targetScaleKW = dMax(0.5, reading.outputScale / 1000.0)
    let gDeadzone = 0.03
    let gMax = 0.65
    let gSpan = gMax - gDeadzone
    let gRaw = s.longitudinalG
    let gPos = gRaw > gDeadzone ? dClamp((gRaw - gDeadzone) / gSpan, 0.0, 1.0) : 0.0
    let gNeg = gRaw < -gDeadzone ? dClamp((-gRaw - gDeadzone) / gSpan, 0.0, 1.0) : 0.0

    let absG = dAbs(gRaw)
    if snap {
        fx.peakAbsG = absG > gDeadzone ? absG : 0.0
    } else if absG > fx.peakAbsG {
        fx.peakAbsG = absG
    } else if s.speedKmh < 0.5 && s.tripDistanceKm < 0.01 {
        fx.peakAbsG = 0.0
    }

    let gPeakFrac = fx.peakAbsG > gDeadzone ? dClamp((fx.peakAbsG - gDeadzone) / gSpan, 0.0, 1.0) : 0.0

    let targetOut = hasPower ? reading.outputFrac : gPos
    let targetReg = hasPower ? reading.regenFrac : gNeg
    let targetHold = hasPower ? reading.holdFrac : gPeakFrac
    let targetRedline = dClamp((targetOut - 0.64) / 0.36, 0.0, 1.0)
    let targetLoad = dClamp(dMax(targetOut, targetReg * 0.7), 0.0, 1.0)

    let targetBat: Double
    if let pct = bat.percent {
        targetBat = dClamp(toDouble(pct) / 100.0, 0.0, 1.0)
    } else {
        if let volt = bat.voltageVolts {
            let nom = toDouble(s.batteryNominalVoltage ?? 72)
            let lo = nom * 0.88
            let hi = nom * 1.14
            targetBat = dClamp((volt - lo) / dMax(1.0, hi - lo), 0.0, 1.0)
        } else if s.hasGPSFix {
            targetBat = dClamp(1.0 - dMax(0.0, s.gpsAccuracyMeters - 2.0) / 28.0, 0.15, 1.0)
        } else {
            targetBat = 0.18
        }
    }

    let targetSec: Double
    if let rng = s.vehicleRangeKm {
        targetSec = dClamp(rng / 80.0, 0.0, 1.0)
    } else {
        targetSec = dClamp(dRem(dMax(0.0, s.displayedTripDistanceKm), 40.0) / 40.0, 0.06, 1.0)
    }

    let speedDelta = s.speedKmh - s.avgSpeedKmh
    let targetDelta = dClamp(speedDelta / 28.0, -1.0, 1.0)

    if snap {
        fx.powerMix = targetPowerMix
        fx.outputFill = targetOut
        fx.regenFill = targetReg
        fx.holdFill = targetHold
        fx.scaleKW = targetScaleKW
        fx.redlineGlow = targetRedline
        fx.batFill = targetBat
        fx.secFill = targetSec
        fx.deltaFill = targetDelta
        fx.loadIntensity = targetLoad
    } else {
        let aMode = 1.0 - dExp(-dt / 0.18)
        fx.powerMix += (targetPowerMix - fx.powerMix) * aMode

        let outTau = targetOut >= fx.outputFill ? 0.045 : 0.15
        let aOut = 1.0 - dExp(-dt / outTau)
        fx.outputFill += (targetOut - fx.outputFill) * aOut

        let regTau = targetReg >= fx.regenFill ? 0.05 : 0.16
        let aReg = 1.0 - dExp(-dt / regTau)
        fx.regenFill += (targetReg - fx.regenFill) * aReg

        let holdTau = targetHold >= fx.holdFill ? 0.035 : 0.18
        let aHold = 1.0 - dExp(-dt / holdTau)
        fx.holdFill += (targetHold - fx.holdFill) * aHold

        let aScale = 1.0 - dExp(-dt / 0.25)
        fx.scaleKW += (targetScaleKW - fx.scaleKW) * aScale

        let redTau = targetRedline >= fx.redlineGlow ? 0.09 : 0.22
        let aRed = 1.0 - dExp(-dt / redTau)
        fx.redlineGlow += (targetRedline - fx.redlineGlow) * aRed

        let aSlow = 1.0 - dExp(-dt / 0.28)
        fx.batFill += (targetBat - fx.batFill) * aSlow
        fx.secFill += (targetSec - fx.secFill) * aSlow

        let aDelta = 1.0 - dExp(-dt / 0.14)
        fx.deltaFill += (targetDelta - fx.deltaFill) * aDelta

        let aLoad = 1.0 - dExp(-dt / 0.12)
        fx.loadIntensity += (targetLoad - fx.loadIntensity) * aLoad
    }

    fx.lastStamp = now
}

private func makeKinetikPalette() -> DashThemePalette {
    return DashThemePalette(
        isDark: true,
        bgPrimary: rgba(0.0, 0.0, 0.0),
        surfaceFill: rgba(14.0, 10.0, 16.0, 0.92),
        surfaceStroke: rgba(242.0, 34.0, 72.0, 0.55),
        trackFill: rgba(255.0, 255.0, 255.0, 0.14),
        textPrimary: rgba(255.0, 255.0, 255.0),
        textSecondary: rgba(196.0, 192.0, 208.0),
        textMuted: rgba(164.0, 158.0, 176.0),
        accentPrimary: rgba(242.0, 32.0, 68.0),
        accentSecondary: rgba(255.0, 112.0, 134.0),
        accentWarn: rgba(255.0, 178.0, 64.0),
        accentDanger: rgba(255.0, 40.0, 76.0),
        accentRegen: rgba(62.0, 236.0, 194.0)
    )
}

private func kinetikArcColor(_ frac: Double, redBoost: Double) -> DashColor {
    let white = rgba(255.0, 255.0, 255.0)
    let warmPink = rgba(255.0, 128.0, 146.0)
    let crimson = rgba(242.0, 30.0, 66.0)
    if frac < 0.62 {
        return white
    } else if frac < 0.80 {
        let k = (frac - 0.62) / 0.18
        return mixColor(white, warmPink, k * k * (3.0 - 2.0 * k))
    } else {
        let k = dClamp((frac - 0.80) / 0.20, 0.0, 1.0)
        return mixColor(warmPink, lightenColor(crimson, redBoost * 0.20), k)
    }
}

/// Parametric chamfered Kinetik cockpit bezel contoured around `stage.workRect` and any active floating keepout!
private func buildResponsiveKinetikBezel(ctx: DashThemeContext, stage: ResponsiveStage) -> DashPath {
    let sp = ctx.screen
    let m = ctx.metrics
    let w = stage.workRect
    let x0 = w.minX + mWx(m, 10.0)
    let x1 = w.maxX - mWx(m, 10.0)
    let y0 = w.minY + mHy(m, 6.0)
    let y1 = w.maxY - mHy(m, 8.0)
    let ch = mPx(m, 13.0)
    let p = DashPath()

    if sp.floatingAnchor == KeepoutAnchor.topRight {
        if let fk = sp.floatingKeepout {
            let kx = dClamp(fk.minX - mWx(m, 8.0), x0 + ch * 3.0, x1 - ch * 2.0)
            let ky = dClamp(fk.maxY + mHy(m, 6.0), y0 + ch * 2.0, y1 - ch * 2.0)
            p.moveTo(x0 + ch, y0)
            p.lineTo(kx - ch, y0)
            p.lineTo(kx, y0 + ch)
            p.lineTo(kx, ky - ch)
            p.lineTo(kx + ch, ky)
            p.lineTo(x1 - ch, ky)
            p.lineTo(x1, ky + ch)
            p.lineTo(x1, y1 - ch)
            p.lineTo(x1 - ch, y1)
            p.lineTo(x0 + ch, y1)
            p.lineTo(x0, y1 - ch)
            p.lineTo(x0, y0 + ch)
            p.close()
            return p
        }
    } else if sp.floatingAnchor == KeepoutAnchor.topLeft {
        if let fk = sp.floatingKeepout {
            let kx = dClamp(fk.maxX + mWx(m, 8.0), x0 + ch * 2.0, x1 - ch * 3.0)
            let ky = dClamp(fk.maxY + mHy(m, 6.0), y0 + ch * 2.0, y1 - ch * 2.0)
            p.moveTo(kx + ch, y0)
            p.lineTo(x1 - ch, y0)
            p.lineTo(x1, y0 + ch)
            p.lineTo(x1, y1 - ch)
            p.lineTo(x1 - ch, y1)
            p.lineTo(x0 + ch, y1)
            p.lineTo(x0, y1 - ch)
            p.lineTo(x0, ky + ch)
            p.lineTo(x0 + ch, ky)
            p.lineTo(kx - ch, ky)
            p.lineTo(kx, ky - ch)
            p.lineTo(kx, y0 + ch)
            p.close()
            return p
        }
    } else if sp.floatingAnchor == KeepoutAnchor.bottomRight {
        if let fk = sp.floatingKeepout {
            let kx = dClamp(fk.minX - mWx(m, 8.0), x0 + ch * 3.0, x1 - ch * 2.0)
            let ky = dClamp(fk.minY - mHy(m, 6.0), y0 + ch * 2.0, y1 - ch * 2.0)
            p.moveTo(x0 + ch, y0)
            p.lineTo(x1 - ch, y0)
            p.lineTo(x1, y0 + ch)
            p.lineTo(x1, ky - ch)
            p.lineTo(x1 - ch, ky)
            p.lineTo(kx + ch, ky)
            p.lineTo(kx, ky + ch)
            p.lineTo(kx, y1 - ch)
            p.lineTo(kx - ch, y1)
            p.lineTo(x0 + ch, y1)
            p.lineTo(x0, y1 - ch)
            p.lineTo(x0, y0 + ch)
            p.close()
            return p
        }
    }

    p.moveTo(x0 + ch, y0)
    p.lineTo(x1 - ch, y0)
    p.lineTo(x1, y0 + ch)
    p.lineTo(x1, y1 - ch)
    p.lineTo(x1 - ch, y1)
    p.lineTo(x0 + ch, y1)
    p.lineTo(x0, y1 - ch)
    p.lineTo(x0, y0 + ch)
    p.close()
    return p
}

public func drawKinetikRaceTheme(
    canvas: DashCanvas,
    powerFX: PowerFXState,
    reactiveFX: ReactiveThemeState,
    s: TelemetrySnapshot
) {
    let ctx = beginReactiveThemeFrame(
        themeKey: "kinetik",
        canvas: canvas,
        state: reactiveFX,
        powerFX: powerFX,
        s: s
    )
    let pal = makeKinetikPalette()
    let stage = resolveResponsiveStage(ctx: ctx, policy: UpperLayoutPolicy.swapUpperLeftWidget)
    let m = ctx.metrics
    let pulse = 0.5 + 0.5 * dSin(ctx.now * 2.0 * DASH_PI * 2.2)

    // 1. Pure pitch-black base so keepout zones stay strictly R+G+B == 0 (or full-bleed custom static wallpaper)
    let hasWallpaper = drawThemeBackdrop(canvas: canvas, ctx: ctx, fallbackOuterColor: pal.bgPrimary)

    canvas.save()
    canvas.clipOutKeepouts()

    let cockpit = buildResponsiveKinetikBezel(ctx: ctx, stage: stage)
    canvas.save()
    canvas.clipPath(path: cockpit)

    let work = stage.workRect
    if !hasWallpaper {
        canvas.fillLinearGradient(
            rect: work,
            x1: work.minX, y1: work.minY, x2: work.maxX, y2: work.maxY,
            colors: [rgba(11.0, 8.0, 12.0), rgba(8.0, 6.0, 9.0), rgba(15.0, 8.0, 13.0)],
            locations: [0.0, 0.55, 1.0]
        )
    }

    // Subtle dark architectural blueprint grid
    let gridStep = dMax(20.0, mPx(m, 36.0))
    let gridCol = rgba(255.0, 255.0, 255.0, 0.028)
    var gx = work.minX + gridStep
    while gx < work.maxX {
        canvas.drawLine(x1: gx, y1: work.minY, x2: gx, y2: work.maxY, color: gridCol, width: mLine(m, 1.4), cap: DashLineCap.butt)
        gx += gridStep
    }
    var gy = work.minY + gridStep * 0.7
    while gy < work.maxY {
        canvas.drawLine(x1: work.minX, y1: gy, x2: work.maxX, y2: gy, color: gridCol, width: mLine(m, 1.4), cap: DashLineCap.butt)
        gy += gridStep
    }

    // Center ring anchor inside hero corridor
    let hero = stage.upperHeroSlot.rect
    let ringCx = hero.midX
    let ringCy = work.minY + work.height * 0.435
    let rimR = dMax(54.0, dMin(hero.width * 0.37, work.height * 0.305))

    // Crimson redline radial glow behind high-load arc sector
    let glowStrength = 0.16 + 0.34 * ctx.fx.redlineGlow + 0.12 * ctx.fx.redlineGlow * pulse
    canvas.drawRadialGradient(
        cx: ringCx + rimR * 0.85, cy: ringCy + rimR * 0.15, radius: rimR * 1.15,
        colors: [
            rgba(236.0, 24.0, 62.0, glowStrength),
            rgba(180.0, 14.0, 44.0, glowStrength * 0.38),
            rgba(120.0, 8.0, 30.0, 0.0)
        ],
        locations: [0.0, 0.45, 1.0]
    )
    if ctx.fx.loadRegenFrac > 0.03 {
        canvas.drawRadialGradient(
            cx: ringCx - rimR * 0.85, cy: ringCy + rimR * 0.30, radius: rimR * 0.78,
            colors: [rgba(48.0, 224.0, 184.0, 0.24 * ctx.fx.loadRegenFrac), rgba(48.0, 224.0, 184.0, 0.0)],
            locations: [0.0, 1.0]
        )
    }
    canvas.restore()

    // Crisp outer chamfered bezel border
    canvas.strokePath(
        path: cockpit,
        color: rgba(114.0, 104.0, 120.0, 0.44),
        lineWidth: mLine(m, 1.9),
        cap: DashLineCap.butt,
        join: DashLineJoin.miter,
        dash: nil
    )

    // 2. Pluggable Upper-Side Slot: Navigation Sport Bezel <-> Kinetik Stat Wing
    drawNavViewportWidget(
        canvas: canvas,
        slot: stage.navSlot,
        slideOffsetX: stage.navSlideOffsetX,
        ctx: ctx,
        pal: pal,
        frameStyle: NavFrameStyle.sportBezel
    )
    drawKinetikCruiseStatWing(canvas: canvas, slot: stage.upperAltSlot, ctx: ctx, pal: pal)

    // 3. Header + Center Open-Bottom Power (`W`) <-> Longitudinal G (`±G`) Ring
    drawKinetikHeader(canvas: canvas, ringCx: ringCx, stage: stage, ctx: ctx)
    drawKinetikPowerRing(canvas: canvas, cx: ringCx, cy: ringCy, rimR: rimR, pulse: pulse, ctx: ctx, pal: pal)

    // 4. Priority Tire Pressure Deck (when active) + Dual Bottom Bars + Right Wing Clock/Peak/Delta
    drawKinetikPriorityTireDeck(canvas: canvas, ringCx: ringCx, rimR: rimR, stage: stage, ctx: ctx, pal: pal)
    drawKinetikBottomBarsAndRightWing(canvas: canvas, stage: stage, ctx: ctx, pal: pal)

    canvas.restore()
}

private func drawKinetikHeader(
    canvas: DashCanvas,
    ringCx: Double,
    stage: ResponsiveStage,
    ctx: DashThemeContext
) {
    let m = ctx.metrics
    let hdrY = stage.workRect.minY + mHy(m, 24.0)
    canvas.drawText(
        text: "KINETIK",
        x: ringCx, y: hdrY,
        size: mSp(m, 13.5), weight: DashFontWeight.heavy,
        color: rgba(148.0, 142.0, 158.0),
        align: DashTextAlign.center, kern: mPx(m, 3.6)
    )
    canvas.fillCircle(cx: ringCx + mWx(m, 44.0), cy: hdrY + mHy(m, 3.0), radius: mPx(m, 2.4), color: rgba(238.0, 34.0, 70.0))
}

private func drawKinetikSlimBar(
    canvas: DashCanvas,
    x: Double,
    y: Double,
    width: Double,
    label: String,
    value: String,
    frac: Double,
    barColor: DashColor,
    m: DashScaleMetrics,
    alpha: Double
) {
    canvas.drawText(
        text: label,
        x: x, y: y,
        size: mSp(m, 13.0), weight: DashFontWeight.bold,
        color: rgba(168.0, 164.0, 178.0, alpha), align: DashTextAlign.left
    )
    canvas.drawText(
        text: value,
        x: x + width, y: y - mHy(m, 1.5),
        size: mSp(m, 19.5), weight: DashFontWeight.heavy,
        color: rgba(255.0, 255.0, 255.0, alpha), align: DashTextAlign.right, monoDigits: true
    )

    let trackY = y + mHy(m, 16.0)
    canvas.fillRect(
        rect: DashRect(x: x, y: trackY, width: width, height: mLine(m, 2.2)),
        color: rgba(255.0, 255.0, 255.0, 0.16 * alpha)
    )
    let fillW = width * dClamp(frac, 0.0, 1.0)
    if fillW >= 3.0 {
        canvas.fillRect(
            rect: DashRect(x: x, y: trackY - mHy(m, 1.4), width: fillW, height: mHy(m, 5.2)),
            color: withAlpha(barColor, alpha)
        )
    }
}

private func drawKinetikCruiseStatWing(
    canvas: DashCanvas,
    slot: SlotPlacement,
    ctx: DashThemeContext,
    pal: DashThemePalette
) {
    guard slot.isVisible else { return }
    let r = slot.rect
    let a = dClamp(slot.alpha, 0.0, 1.0)
    let m = ctx.metrics
    let s = ctx.s

    // Source badge at top of wing
    let src = sourceIndicator(s: s, darkStyle: true)
    let srcY = r.minY + mHy(m, 12.0)
    canvas.fillCircle(cx: r.minX + mWx(m, 5.0), cy: srcY, radius: mPx(m, 3.8), color: withAlpha(src.color, a))
    canvas.drawText(
        text: src.label,
        x: r.minX + mWx(m, 15.0), y: srcY,
        size: mSp(m, 12.5), weight: DashFontWeight.bold,
        color: rgba(196.0, 192.0, 206.0, a), align: DashTextAlign.left, monoDigits: true
    )

    // 2-column underline-accent Max & Avg Speed blocks
    let lblY = r.minY + r.height * 0.24
    let valY = r.minY + r.height * 0.42
    let barY = r.minY + r.height * 0.53
    let col2X = r.minX + r.width * 0.52

    canvas.drawText(text: "极速", x: r.minX, y: lblY, size: mSp(m, 13.0), weight: DashFontWeight.bold, color: withAlpha(pal.textMuted, a), align: DashTextAlign.left)
    canvas.drawText(text: fmt0(dMax(0.0, s.maxSpeedKmh)), x: r.minX, y: valY, size: mSp(m, 32.0), weight: DashFontWeight.heavy, color: rgba(255.0, 255.0, 255.0, a), align: DashTextAlign.left, monoDigits: true)
    canvas.fillRect(rect: DashRect(x: r.minX, y: barY, width: dMin(r.width * 0.36, mWx(m, 44.0)), height: mHy(m, 3.2)), color: rgba(255.0, 255.0, 255.0, 0.94 * a))

    canvas.drawText(text: "均速", x: col2X, y: lblY, size: mSp(m, 13.0), weight: DashFontWeight.bold, color: withAlpha(pal.textMuted, a), align: DashTextAlign.left)
    canvas.drawText(text: fmt0(dMax(0.0, s.avgSpeedKmh)), x: col2X, y: valY, size: mSp(m, 32.0), weight: DashFontWeight.heavy, color: rgba(255.0, 255.0, 255.0, a), align: DashTextAlign.left, monoDigits: true)
    canvas.fillRect(rect: DashRect(x: col2X, y: barY, width: dMin(r.width * 0.36, mWx(m, 44.0)), height: mHy(m, 3.2)), color: withAlpha(pal.accentPrimary, a))

    // Trip (`displayedTripDistanceKm`) & Heading slim bars
    let tripKm = dMax(0.0, s.displayedTripDistanceKm)
    let tripFrac = dClamp(dRem(tripKm, 20.0) / 20.0, 0.0, 1.0)
    let tripBarFrac = (tripKm > 0.05 && tripFrac < 0.05) ? 1.0 : tripFrac
    drawKinetikSlimBar(
        canvas: canvas,
        x: r.minX, y: r.minY + r.height * 0.70, width: r.width,
        label: "里程",
        value: "\(fmt1(tripKm)) km",
        frac: tripBarFrac,
        barColor: pal.accentPrimary,
        m: m, alpha: a
    )

    if !hasPriorityTirePressure(ctx) {
        let headingNorm = dRem(dRem(s.headingDegrees, 360.0) + 360.0, 360.0)
        drawKinetikSlimBar(
            canvas: canvas,
            x: r.minX, y: r.minY + r.height * 0.92, width: r.width,
            label: "航向",
            value: "\(s.compassLabel) \(fmtDeg3(headingNorm))°",
            frac: dClamp(headingNorm / 360.0, 0.05, 1.0),
            barColor: pal.textPrimary,
            m: m, alpha: a
        )
    }
}

private func drawKinetikPowerRing(
    canvas: DashCanvas,
    cx: Double,
    cy: Double,
    rimR: Double,
    pulse: Double,
    ctx: DashThemeContext,
    pal: DashThemePalette
) {
    let m = ctx.metrics
    let fx = ctx.fx
    let s = ctx.s
    let rs = rimR / 135.0
    let bandR = rimR * 0.938
    let bandW = dMax(5.5, 14.8 * rs)

    let zeroDeg = 180.0
    let outSweep = 212.0
    let regSweep = 34.0
    let endDeg = zeroDeg + outSweep
    let regEndDeg = zeroDeg - regSweep

    // 1. Outer technical rim guide track
    let rimSteps = 40
    let rimStepDeg = outSweep / toDouble(rimSteps)
    for i in 0..<rimSteps {
        let a0 = zeroDeg + toDouble(i) * rimStepDeg
        let a1 = a0 + rimStepDeg + 0.30
        let t = toDouble(i) / toDouble(rimSteps - 1)
        let rimCol: DashColor
        if t < 0.68 {
            rimCol = rgba(238.0, 236.0, 245.0, 0.54 - 0.16 * t)
        } else {
            let k = (t - 0.68) / 0.32
            let baseRed = rgba(242.0, 34.0, 72.0, 0.38 + 0.52 * fx.redlineGlow + 0.10 * pulse * fx.redlineGlow)
            rimCol = mixColor(rgba(238.0, 236.0, 245.0, 0.42), baseRed, k)
        }
        canvas.drawArc(cx: cx, cy: cy, radius: rimR, startDeg: a0, endDeg: a1, color: rimCol, lineWidth: dMax(1.5, 2.5 * rs), cap: DashLineCap.butt)
    }

    canvas.drawArc(cx: cx, cy: cy, radius: bandR, startDeg: zeroDeg, endDeg: endDeg, color: rgba(255.0, 255.0, 255.0, 0.068), lineWidth: bandW, cap: DashLineCap.butt)

    let regenTrackCol = fx.powerMix >= 0.5 ? rgba(64.0, 232.0, 188.0, 0.20) : rgba(242.0, 62.0, 92.0, 0.20)
    canvas.drawArc(cx: cx, cy: cy, radius: rimR, startDeg: regEndDeg, endDeg: zeroDeg - 2.0, color: regenTrackCol, lineWidth: dMax(1.5, 2.5 * rs), cap: DashLineCap.butt)
    canvas.drawArc(cx: cx, cy: cy, radius: bandR, startDeg: regEndDeg, endDeg: zeroDeg - 2.0, color: withAlpha(regenTrackCol, 0.10), lineWidth: bandW * 0.75, cap: DashLineCap.butt)

    // 2. Unified Active Power / Acceleration Arc Band
    let fill = dClamp(fx.loadOutFrac, 0.0, 1.0)
    if fill > 0.004 {
        let activeSpan = fill * outSweep
        let slices = iMax(8, iMin(88, ceilInt(activeSpan / 2.4)))
        let sliceSpan = activeSpan / toDouble(slices)
        for i in 0..<slices {
            let a0 = zeroDeg + toDouble(i) * sliceSpan
            let a1 = a0 + sliceSpan + (i == slices - 1 ? 0.0 : 0.25)
            let midFrac = (toDouble(i) + 0.5) / toDouble(slices) * fill
            let col = kinetikArcColor(midFrac, redBoost: pulse)
            canvas.drawArc(cx: cx, cy: cy, radius: bandR, startDeg: a0, endDeg: a1, color: col, lineWidth: bandW, cap: DashLineCap.butt)
        }
        if fill > 0.62 {
            let redK = dClamp((fill - 0.62) / 0.38, 0.0, 1.0)
            let tipRad = (zeroDeg + activeSpan) * DASH_PI / 180.0
            canvas.drawRadialGlow(
                cx: cx + dCos(tipRad) * bandR, cy: cy + dSin(tipRad) * bandR,
                radius: (18.0 + 14.0 * redK + 6.0 * redK * pulse) * rs,
                innerColor: rgba(255.0, 44.0, 82.0, (0.56 + 0.22 * pulse) * redK),
                outerColor: rgba(255.0, 44.0, 82.0, 0.0)
            )
        }
    }

    // Peak-hold notch
    let hold = dClamp(fx.loadHoldFrac, 0.0, 1.0)
    if hold > fill + 0.025 && hold > 0.06 {
        let holdDeg = zeroDeg + hold * outSweep
        let holdCol = hold >= 0.76 ? rgba(255.0, 74.0, 102.0) : rgba(255.0, 255.0, 255.0, 0.92)
        canvas.drawArc(cx: cx, cy: cy, radius: bandR, startDeg: holdDeg - 2.2, endDeg: holdDeg + 1.0, color: holdCol, lineWidth: bandW + 2.0 * rs, cap: DashLineCap.butt)
    }

    // Active Regen / Braking Tail
    let reg = dClamp(fx.loadRegenFrac, 0.0, 1.0)
    if reg > 0.008 {
        let regSpan = reg * (regSweep - 2.5)
        let regCol = fx.powerMix >= 0.5 ? pal.accentRegen : rgba(255.0, 68.0, 96.0)
        canvas.drawArc(cx: cx, cy: cy, radius: bandR, startDeg: zeroDeg - 2.0 - regSpan, endDeg: zeroDeg - 2.0, color: regCol, lineWidth: bandW * 0.78, cap: DashLineCap.butt)
    }

    // Zero reference tick
    canvas.drawLine(
        x1: cx - rimR - 3.5 * rs, y1: cy,
        x2: cx - bandR + bandW * 0.5 + 2.5 * rs, y2: cy,
        color: rgba(255.0, 255.0, 255.0, 0.94), width: dMax(1.6, 2.5 * rs), cap: DashLineCap.butt
    )

    // Scale anchors
    let leftTag = fx.powerMix >= 0.5 ? "回收" : "制动"
    let rightTag = fx.powerMix >= 0.5 ? "\(roundInt(ctx.power.outputScale)) W" : "0.65 G"
    canvas.drawText(text: leftTag, x: cx - rimR * 0.88, y: cy + rimR * 0.66, size: mSp(m, 11.5), weight: DashFontWeight.bold, color: reg > 0.04 ? pal.accentRegen : pal.textMuted, align: DashTextAlign.center)
    canvas.drawText(text: rightTag, x: cx + rimR * 0.88, y: cy + rimR * 0.66, size: mSp(m, 11.5), weight: DashFontWeight.bold, color: fill >= 0.78 ? pal.accentSecondary : pal.textMuted, align: DashTextAlign.center, monoDigits: true)

    // Center Hero Speed
    let speedInt = iMax(0, roundInt(s.speedKmh))
    let speedPt = speedInt >= 100 ? 94.0 : 120.0
    let speedSz = dMax(mSp(m, 42.0), speedPt * rs)
    canvas.drawText(
        text: "\(speedInt)",
        x: cx, y: cy - 10.0 * rs,
        size: speedSz, weight: DashFontWeight.heavy,
        color: pal.textPrimary, align: DashTextAlign.center, monoDigits: true,
        glowColor: rgba(255.0, 255.0, 255.0, 0.12)
    )
    canvas.drawText(
        text: "km/h",
        x: cx, y: cy + 48.0 * rs,
        size: mSp(m, 14.0), weight: DashFontWeight.bold,
        color: pal.textMuted, align: DashTextAlign.center, kern: mPx(m, 1.4)
    )

    // Center-Bottom Unified Integer-Watt Power (`1200 W`, NEVER `kW`!) <-> Longitudinal G (`±G`) Readout
    let pm = dClamp(fx.powerMix, 0.0, 1.0)
    let gm = 1.0 - pm
    let readoutY = cy + 88.0 * rs
    let tagY = cy + 114.0 * rs

    if pm > 0.02 {
        let w = s.vehiclePowerWatts ?? fx.lastValidPowerWatts
        let wText = "\(roundInt(w)) W"
        let pCol = w < -35.0 ? pal.accentRegen : (fill >= 0.78 ? pal.accentSecondary : pal.textPrimary)
        let pTag = w < -35.0 ? "动能回收" : "实时功率"
        canvas.drawText(text: wText, x: cx, y: readoutY, size: dMax(mSp(m, 18.0), 28.0 * rs), weight: DashFontWeight.heavy, color: withAlpha(pCol, pm), align: DashTextAlign.center, monoDigits: true)
        canvas.drawText(text: pTag, x: cx, y: tagY, size: mSp(m, 12.5), weight: DashFontWeight.bold, color: withAlpha(pal.textMuted, pm), align: DashTextAlign.center)
    }
    if gm > 0.02 {
        let gDisp = dAbs(s.longitudinalG) < 0.025 ? 0.0 : s.longitudinalG
        let gText = "\(fmtSigned2(gDisp)) G"
        let gCol = gDisp < -0.04 ? pal.accentSecondary : pal.textPrimary
        let gTag = gDisp < -0.04 ? "纵向制动" : (gDisp > 0.04 ? "纵向加速" : "纵向 G 值")
        canvas.drawText(text: gText, x: cx, y: readoutY, size: dMax(mSp(m, 18.0), 28.0 * rs), weight: DashFontWeight.heavy, color: withAlpha(gCol, gm), align: DashTextAlign.center, monoDigits: true)
        canvas.drawText(text: gTag, x: cx, y: tagY, size: mSp(m, 12.5), weight: DashFontWeight.bold, color: withAlpha(pal.textMuted, gm), align: DashTextAlign.center)
    }
}

private func drawKinetikPriorityTireDeck(
    canvas: DashCanvas,
    ringCx: Double,
    rimR: Double,
    stage: ResponsiveStage,
    ctx: DashThemeContext,
    pal: DashThemePalette
) {
    guard hasPriorityTirePressure(ctx) else { return }
    let m = ctx.metrics
    let leftX = stage.lowerLeftSlot.rect.minX + mWx(m, 6.0)
    let maxRight = dMax(leftX + mWx(m, 160.0), ringCx - rimR - mWx(m, 12.0))
    let tpW = dMin(mWx(m, 232.0), maxRight - leftX)
    let tpY = stage.midLoadSlot.rect.minY + mHy(m, 14.0)
    canvas.drawText(
        text: "胎压胎温",
        x: leftX, y: tpY + mHy(m, 6.0),
        size: mSp(m, 11.5), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.left
    )
    let tpRect = DashRect(x: leftX, y: tpY + mHy(m, 18.0), width: tpW, height: mHy(m, 24.0))
    drawTirePressureWidget(canvas: canvas, rect: tpRect, ctx: ctx, pal: pal, showFrame: false)
    canvas.fillRect(
        rect: DashRect(x: leftX, y: tpRect.maxY + mHy(m, 4.0), width: mWx(m, 42.0), height: mHy(m, 2.4)),
        color: withAlpha(pal.accentPrimary, dClamp(ctx.fx.tireMix, 0.0, 1.0))
    )
}

private func drawKinetikBottomBarsAndRightWing(
    canvas: DashCanvas,
    stage: ResponsiveStage,
    ctx: DashThemeContext,
    pal: DashThemePalette
) {
    let m = ctx.metrics
    let s = ctx.s
    let bat = ctx.battery
    let fx = ctx.fx

    let leftMinX = stage.lowerLeftSlot.rect.minX + mWx(m, 6.0)
    let rightMaxX = stage.lowerRightSlot.rect.maxX - mWx(m, 8.0)
    let totalSpan = dMax(160.0, rightMaxX - leftMinX)

    // Split bottom deck into 68% Dual Horizontal Bars (left) + 28% Stacked Clock/Peak/Delta Wing (right)
    let rightWingW = dClamp(totalSpan * 0.27, mWx(m, 132.0), mWx(m, 212.0))
    let divX = rightMaxX - rightWingW - mWx(m, 14.0)
    let barsW = dMax(90.0, divX - leftMinX - mWx(m, 14.0))
    let lowTopY = stage.lowerLeftSlot.rect.minY

    // 1. Upper White Bar: Vehicle Battery + Mandatory Live Voltage (`73.9V` — NEVER leaks 99% phone battery!)
    let topLabel: String
    let topValue: String
    var lowBat = false
    if bat.hasData {
        topLabel = bat.tag
        if let vt = bat.voltageText {
            if bat.percent != nil {
                topValue = "\(bat.percentText)  \(vt)"
            } else {
                topValue = vt
            }
        } else {
            topValue = bat.percentText
        }
        if let p = bat.percent {
            lowBat = p <= 20
        }
    } else {
        topLabel = "定位"
        topValue = s.hasGPSFix ? "GPS ±\(fmt0(dMax(1.0, s.gpsAccuracyMeters)))m" : "定位中"
    }

    let bar1Y = lowTopY + mHy(m, 14.0)
    drawKinetikSlimBar(
        canvas: canvas,
        x: leftMinX, y: bar1Y, width: barsW,
        label: topLabel,
        value: topValue,
        frac: bat.hasData ? fx.batFrac : (s.hasGPSFix ? 0.75 : 0.20),
        barColor: lowBat ? pal.accentPrimary : pal.textPrimary,
        m: m, alpha: 1.0
    )

    // 2. Lower Crimson Bar: Vehicle Range <-> Trip Distance (`displayedTripDistanceKm`, zero forbidden Altitude!)
    let botLabel: String
    let botValue: String
    let botFrac: Double
    if let rng = s.vehicleRangeKm {
        botLabel = "续航"
        botValue = "\(fmt1(rng)) km"
        botFrac = dClamp(rng / 80.0, 0.04, 1.0)
    } else {
        let km = dMax(0.0, s.displayedTripDistanceKm)
        botLabel = "里程"
        botValue = "\(fmt1(km)) km"
        botFrac = dClamp(dRem(km, 30.0) / 30.0, 0.06, 1.0)
    }

    let bar2Y = lowTopY + mHy(m, 52.0)
    canvas.drawText(text: botLabel, x: leftMinX, y: bar2Y, size: mSp(m, 13.0), weight: DashFontWeight.bold, color: pal.accentSecondary, align: DashTextAlign.left)
    canvas.drawText(text: botValue, x: leftMinX + barsW, y: bar2Y - mHy(m, 1.5), size: mSp(m, 19.5), weight: DashFontWeight.heavy, color: pal.accentSecondary, align: DashTextAlign.right, monoDigits: true)
    let t2Y = bar2Y + mHy(m, 16.0)
    canvas.fillRect(rect: DashRect(x: leftMinX, y: t2Y, width: barsW, height: mLine(m, 2.2)), color: rgba(238.0, 32.0, 68.0, 0.25))
    let bFillW = barsW * botFrac
    if bFillW >= 3.0 {
        canvas.fillRect(rect: DashRect(x: leftMinX, y: t2Y - mHy(m, 1.4), width: bFillW, height: mHy(m, 5.2)), color: pal.accentPrimary)
    }

    // 3. Right Wing Stack: Vertical Divider + Mandatory Current Time (`HH:mm`) + Peak Power/G + Delta Box
    let wingTopY = dMin(stage.midLoadSlot.rect.minY + mHy(m, 16.0), lowTopY - mHy(m, 64.0))
    canvas.drawLine(x1: divX, y1: wingTopY, x2: divX, y2: stage.lowerRightSlot.rect.maxY - mHy(m, 6.0), color: rgba(255.0, 255.0, 255.0, 0.14), width: mLine(m, 1.6), cap: DashLineCap.butt)

    let rx = divX + mWx(m, 14.0)
    canvas.drawText(text: snapshotClockText(s), x: rx, y: wingTopY + mHy(m, 18.0), size: mSp(m, 33.0), weight: DashFontWeight.heavy, color: pal.textPrimary, align: DashTextAlign.left, monoDigits: true)
    canvas.drawText(text: "当前时间", x: rx, y: wingTopY + mHy(m, 42.0), size: mSp(m, 12.0), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.left)

    let peakValText: String
    let peakLabel: String
    if fx.powerMix >= 0.5 {
        let bestW = dMax(s.peakPowerWatts, dMax(0.0, s.vehiclePowerWatts ?? fx.lastValidPowerWatts))
        peakValText = "\(roundInt(bestW)) W"
        peakLabel = "峰值功率"
    } else {
        peakValText = "\(fmt2(fx.gPeak)) G"
        peakLabel = "峰值 G 值"
    }
    canvas.drawText(text: peakValText, x: rx, y: wingTopY + mHy(m, 74.0), size: mSp(m, 23.0), weight: DashFontWeight.heavy, color: pal.accentSecondary, align: DashTextAlign.left, monoDigits: true)
    canvas.drawText(text: peakLabel, x: rx, y: wingTopY + mHy(m, 96.0), size: mSp(m, 12.0), weight: DashFontWeight.bold, color: rgba(232.0, 96.0, 118.0), align: DashTextAlign.left)

    let deltaBoxY = wingTopY + mHy(m, 114.0)
    if deltaBoxY + mHy(m, 24.0) <= stage.workRect.maxY - mHy(m, 6.0) {
        let boxRect = DashRect(x: rx, y: deltaBoxY, width: rightWingW, height: mHy(m, 22.0))
        let delta = s.speedKmh - s.avgSpeedKmh
        let mag = dClamp(dAbs(fx.deltaSpeedFrac), 0.0, 1.0)
        let gradW = dMax(mWx(m, 22.0), (rightWingW - mWx(m, 58.0)) * mag)
        let gradRect = DashRect(x: boxRect.minX, y: boxRect.minY + mHy(m, 3.0), width: gradW, height: dMax(4.0, boxRect.height - mHy(m, 6.0)))
        let gCol = fx.deltaSpeedFrac >= -0.02 ? rgba(255.0, 255.0, 255.0, 0.80) : rgba(242.0, 36.0, 74.0, 0.85)
        canvas.fillLinearGradient(
            rect: gradRect,
            x1: gradRect.minX, y1: gradRect.midY, x2: gradRect.maxX, y2: gradRect.midY,
            colors: [gCol, withAlpha(gCol, 0.0)],
            locations: [0.0, 1.0]
        )
        let deltaPrefix = delta >= 0.05 ? "+" : (delta <= -0.05 ? "-" : "")
        canvas.drawText(
            text: "Δ \(deltaPrefix)\(fmt1(dAbs(delta)))",
            x: boxRect.maxX - mWx(m, 4.0), y: boxRect.midY,
            size: mSp(m, 14.0), weight: DashFontWeight.heavy,
            color: pal.textPrimary, align: DashTextAlign.right, monoDigits: true
        )
    }
}
