// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// @ninebot-theme
// id: navhud
// swiftCase: navHud
// kotlinCase: NAV_HUD
// tier: official
// order: 90
// name: 战机导航
// shortTag: 对称地图导航
// subtitle: 自适应高德地图 · 对称战机HUD · 骑行转向指引
// description: 战机平视座舱风格：专为高德骑行导航深度打造，采用无框暗角融合导航视口（巡航待机时自动展示电子罗盘与航向），居中大车速配双侧标尺与底部双向功率/G 值推进带，并支持简易大箭头模式。
// author: @Fancy
// authorUrl: https://github.com/zyfzsi
// appearance: dark
// brands: all
// screens: all
// tags: navigation, scifi
// entry: drawNavHudTheme
// reactive: true
// navigation: true
// mapBackdrop: true
// continuousDynamic: false
// customWallpaper: true

// MARK: - 战机导航 (Aero-T Stealth HUD) — Multi-Screen & Pluggable Reactive Theme (Spec v3.1)
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.

private func makeAeroThemePalette() -> DashThemePalette {
    return DashThemePalette(
        isDark: true,
        bgPrimary: rgba(0.0, 0.0, 0.0),
        surfaceFill: rgba(6.0, 12.0, 22.0, 0.85),
        surfaceStroke: rgba(0.0, 224.0, 255.0, 0.35),
        trackFill: rgba(22.0, 30.0, 44.0),
        textPrimary: rgba(248.0, 251.0, 255.0),
        textSecondary: rgba(196.0, 212.0, 230.0),
        textMuted: rgba(146.0, 166.0, 192.0),
        accentPrimary: rgba(0.0, 224.0, 255.0),
        accentSecondary: rgba(120.0, 246.0, 255.0),
        accentWarn: rgba(255.0, 186.0, 56.0),
        accentDanger: rgba(255.0, 44.0, 82.0),
        accentRegen: rgba(28.0, 236.0, 162.0)
    )
}

public func drawNavHudTheme(
    canvas: DashCanvas,
    powerFX: PowerFXState,
    reactiveFX: ReactiveThemeState,
    s: TelemetrySnapshot
) {
    let ctx = beginReactiveThemeFrame(
        themeKey: "navhud",
        canvas: canvas,
        state: reactiveFX,
        powerFX: powerFX,
        s: s
    )
    let pal = makeAeroThemePalette()
    let stage = resolveResponsiveStage(ctx: ctx, policy: UpperLayoutPolicy.swapUpperLeftWidget)

    // Pure OLED black across entire target screen (keepouts stay strictly R=G=B=0) or full-bleed custom static wallpaper
    let _ = drawThemeBackdrop(canvas: canvas, ctx: ctx, fallbackOuterColor: pal.bgPrimary)

    canvas.save()
    canvas.clipOutKeepouts()

    // 1. Subtle kinetic light wake behind active hero corridor
    drawAeroSpeedWake(canvas: canvas, heroSlot: stage.upperHeroSlot, ctx: ctx, pal: pal)

    // 2. Pluggable Upper-Side Slot:
    //    - Active navigation -> Seamless OLED `NavViewportWidget`
    //    - Cruise (no nav)   -> `CruiseWingWidget` (source + compass ruler + speed wave)
    drawNavViewportWidget(
        canvas: canvas,
        slot: stage.navSlot,
        slideOffsetX: stage.navSlideOffsetX,
        ctx: ctx,
        pal: pal,
        frameStyle: NavFrameStyle.seamlessVignette
    )
    drawCruiseWingWidget(
        canvas: canvas,
        slot: stage.upperAltSlot,
        ctx: ctx,
        pal: pal
    )

    // 3. Adaptive Upper Speed Monument (Clock + Twin Fighter Pitch-Ladder Velocity Rails + Hero Speed)
    drawAeroSpeedMonument(canvas: canvas, slot: stage.upperHeroSlot, ctx: ctx, pal: pal)

    // 4. Parametric Sweeping Stealth-Wing Power/G Horizon + Unboxed Integer-Watt Readout
    drawAeroStealthWingPower(canvas: canvas, stage: stage, ctx: ctx, pal: pal)

    // 5. Open Wing Sanctuaries (Left: Priority TPMS or Trip & Max Speed; Right: Battery & Range/Avg)
    drawAeroWingSanctuaries(canvas: canvas, stage: stage, ctx: ctx, pal: pal)

    canvas.restore()
}

// MARK: - 1. Kinetic Light Wake

private func drawAeroSpeedWake(
    canvas: DashCanvas,
    heroSlot: SlotPlacement,
    ctx: DashThemeContext,
    pal: DashThemePalette
) {
    let fx = ctx.fx
    let isRegen = fx.loadRegenFrac > 0.02 && fx.loadRegenFrac >= fx.loadOutFrac
    let aura = isRegen
        ? pal.accentRegen
        : mixColor(pal.accentPrimary, pal.accentDanger, fx.redlineGlow)
    let alpha = 0.065 + fx.speedFrac * 0.05 + fx.redlineGlow * 0.06 + fx.loadRegenFrac * 0.045
    let radius = dMin(heroSlot.rect.width * 0.48, heroSlot.rect.height * 0.80)

    canvas.drawRadialGlow(
        cx: heroSlot.rect.midX,
        cy: heroSlot.rect.midY + mHy(ctx.metrics, 4.0),
        radius: dMax(40.0, radius),
        innerColor: withAlpha(aura, alpha),
        outerColor: withAlpha(aura, 0.0)
    )
}

// MARK: - 2. Adaptive Fighter Pitch-Ladder Speed Monument

private func drawAeroSpeedMonument(
    canvas: DashCanvas,
    slot: SlotPlacement,
    ctx: DashThemeContext,
    pal: DashThemePalette
) {
    let r = slot.rect
    let m = ctx.metrics
    let fx = ctx.fx
    let cx = r.midX
    let frac = dClamp(fx.speedFrac, 0.0, 1.0)
    let isRegen = fx.loadRegenFrac > 0.02 && fx.loadRegenFrac >= fx.loadOutFrac

    let accent: DashColor
    if isRegen {
        accent = pal.accentRegen
    } else if frac < 0.72 {
        accent = mixColor(pal.accentPrimary, pal.accentSecondary, dClamp(frac / 0.72, 0.0, 1.0) * 0.45)
    } else {
        accent = mixColor(rgba(255.0, 140.0, 36.0), pal.accentDanger, dClamp((frac - 0.72) / 0.22, 0.0, 1.0))
    }

    // Mandatory Current Time floating cleanly at top center
    let clockY = r.minY + r.height * 0.072
    canvas.drawText(
        text: snapshotClockText(ctx.s),
        x: cx,
        y: clockY,
        size: mSp(m, 20.0),
        weight: DashFontWeight.heavy,
        color: pal.textSecondary,
        align: DashTextAlign.center,
        monoDigits: true,
        kern: mPx(m, 1.6)
    )

    // Twin Vertical Fighter-HUD Optical Pitch-Ladder Velocity Rails (auto-positioned to slot edges)
    let railInset = dClamp(r.width * 0.068, mWx(m, 14.0), mWx(m, 34.0))
    let leftX = r.minX + railInset
    let rightX = r.maxX - railInset
    let railTop = r.minY + r.height * 0.175
    let railBot = r.minY + r.height * 0.855
    let railH = dMax(40.0, railBot - railTop)
    let pulse = 0.5 + 0.5 * dSin(ctx.now * 2.0 * DASH_PI * 2.0)

    let baseW = mLine(m, 3.0)
    let redW = mLine(m, 3.5)
    let glowW = mLine(m, 9.0)

    canvas.drawLine(x1: leftX, y1: railTop, x2: leftX, y2: railBot, color: withAlpha(pal.trackFill, 0.95), width: baseW, cap: DashLineCap.round)
    canvas.drawLine(x1: rightX, y1: railTop, x2: rightX, y2: railBot, color: withAlpha(pal.trackFill, 0.95), width: baseW, cap: DashLineCap.round)

    let redY = railTop + railH * 0.20
    let redBarCol = withAlpha(pal.accentDanger, 0.36 + fx.redlineGlow * (0.40 + 0.22 * pulse))
    canvas.drawLine(x1: leftX, y1: railTop, x2: leftX, y2: redY, color: redBarCol, width: redW, cap: DashLineCap.round)
    canvas.drawLine(x1: rightX, y1: railTop, x2: rightX, y2: redY, color: redBarCol, width: redW, cap: DashLineCap.round)

    let curY = railBot - railH * frac
    if frac > 0.005 {
        canvas.drawLine(x1: leftX, y1: railBot, x2: leftX, y2: curY, color: withAlpha(accent, 0.28), width: glowW, cap: DashLineCap.round)
        canvas.drawLine(x1: leftX, y1: railBot, x2: leftX, y2: curY, color: accent, width: redW, cap: DashLineCap.round)
        canvas.drawLine(x1: rightX, y1: railBot, x2: rightX, y2: curY, color: withAlpha(accent, 0.28), width: glowW, cap: DashLineCap.round)
        canvas.drawLine(x1: rightX, y1: railBot, x2: rightX, y2: curY, color: accent, width: redW, cap: DashLineCap.round)
    }

    for i in 0...8 {
        let t = toDouble(i) / 8.0
        let y = railBot - railH * t
        let isMajor = (i % 2 == 0)
        let tickLen = mPx(m, isMajor ? 11.0 : 6.0)
        let lit = t <= frac + 0.01
        let tCol = lit
            ? (t >= 0.80 ? lightenColor(pal.accentDanger, 0.25) : withAlpha(accent, 0.92))
            : withAlpha(pal.textMuted, isMajor ? 0.58 : 0.32)
        let tw = mLine(m, isMajor ? 2.4 : 2.0)
        let pad = mPx(m, 3.0)
        canvas.drawLine(x1: leftX + pad, y1: y, x2: leftX + pad + tickLen, y2: y, color: tCol, width: tw, cap: DashLineCap.round)
        canvas.drawLine(x1: rightX - pad, y1: y, x2: rightX - pad - tickLen, y2: y, color: tCol, width: tw, cap: DashLineCap.round)
    }

    let triIn = mPx(m, 20.0)
    let triOut = mPx(m, 11.0)
    let triHalfH = mPx(m, 5.0)

    let lTri = DashPath()
    lTri.moveTo(leftX + triIn, curY)
    lTri.lineTo(leftX + triOut, curY - triHalfH)
    lTri.lineTo(leftX + triOut, curY + triHalfH)
    lTri.close()
    canvas.fillPath(path: lTri, color: pal.textPrimary)

    let rTri = DashPath()
    rTri.moveTo(rightX - triIn, curY)
    rTri.lineTo(rightX - triOut, curY - triHalfH)
    rTri.lineTo(rightX - triOut, curY + triHalfH)
    rTri.close()
    canvas.fillPath(path: rTri, color: pal.textPrimary)

    // Hero Speed Readout (auto-fits corridor width & compact screens)
    let speedInt = iMax(0, roundInt(ctx.s.speedKmh))
    let innerCorridorW = dMax(60.0, rightX - leftX - mPx(m, 44.0))
    let baseHeroPt = speedInt >= 100 ? 128.0 : 160.0
    let widthCappedPt = innerCorridorW / (speedInt >= 100 ? 2.15 : 1.55)
    let fontSize = dMin(mSp(m, baseHeroPt) * slot.scale, widthCappedPt)

    let speedColor = isRegen
        ? mixColor(pal.textPrimary, lightenColor(pal.accentRegen, 0.35), 0.35)
        : mixColor(pal.textPrimary, rgba(255.0, 218.0, 226.0), fx.redlineGlow * 0.78)

    canvas.drawText(
        text: "\(speedInt)",
        x: cx - mPx(m, 3.0),
        y: r.minY + r.height * 0.52,
        size: fontSize,
        weight: DashFontWeight.heavy,
        color: speedColor,
        align: DashTextAlign.center,
        monoDigits: true,
        glowColor: withAlpha(accent, 0.44 + fx.redlineGlow * 0.30),
        skew: 0.13,
        kern: mPx(m, -2.2)
    )

    canvas.drawText(
        text: "KM/H",
        x: cx,
        y: r.minY + r.height * 0.90,
        size: mSp(m, 15.0),
        weight: DashFontWeight.bold,
        color: pal.textSecondary,
        align: DashTextAlign.center,
        skew: 0.08,
        kern: mPx(m, 3.8)
    )
}

// MARK: - 3. Parametric Stealth-Wing Power/G Horizon

private func aeroWingTopY(baseY: Double, dropH: Double, u: Double) -> Double {
    return baseY + dropH * u * (0.42 + 0.58 * u)
}

private func aeroWingThickness(rootT: Double, tipT: Double, u: Double) -> Double {
    return rootT - (rootT - tipT) * u
}

private func buildAeroWingHalf(
    apexX: Double,
    spanX: Double,
    baseY: Double,
    dropH: Double,
    rootT: Double,
    tipT: Double,
    isRight: Bool,
    u0: Double,
    u1: Double
) -> DashPath {
    let p = DashPath()
    let steps = 20
    let dir = isRight ? 1.0 : -1.0
    for i in 0...steps {
        let u = u0 + (u1 - u0) * (toDouble(i) / toDouble(steps))
        let x = apexX + dir * spanX * u
        let ty = aeroWingTopY(baseY: baseY, dropH: dropH, u: u)
        if i == 0 {
            p.moveTo(x, ty)
        } else {
            p.lineTo(x, ty)
        }
    }
    var j = steps
    while j >= 0 {
        let u = u0 + (u1 - u0) * (toDouble(j) / toDouble(steps))
        let x = apexX + dir * spanX * u
        let by = aeroWingTopY(baseY: baseY, dropH: dropH, u: u) + aeroWingThickness(rootT: rootT, tipT: tipT, u: u)
        p.lineTo(x, by)
        j -= 1
    }
    p.close()
    return p
}

private func buildAeroEchoSlice(
    apexX: Double,
    spanX: Double,
    baseY: Double,
    dropH: Double,
    rootT: Double,
    tipT: Double,
    isRight: Bool,
    u0: Double,
    u1: Double,
    yOffset: Double,
    thickness: Double
) -> DashPath {
    let p = DashPath()
    let steps = 14
    let dir = isRight ? 1.0 : -1.0
    for i in 0...steps {
        let u = u0 + (u1 - u0) * (toDouble(i) / toDouble(steps))
        let x = apexX + dir * spanX * u
        let by = aeroWingTopY(baseY: baseY, dropH: dropH, u: u) + aeroWingThickness(rootT: rootT, tipT: tipT, u: u) + yOffset
        if i == 0 {
            p.moveTo(x, by)
        } else {
            p.lineTo(x, by)
        }
    }
    var j = steps
    while j >= 0 {
        let u = u0 + (u1 - u0) * (toDouble(j) / toDouble(steps))
        let x = apexX + dir * spanX * u
        let by = aeroWingTopY(baseY: baseY, dropH: dropH, u: u) + aeroWingThickness(rootT: rootT, tipT: tipT, u: u) + yOffset + thickness
        p.lineTo(x, by)
        j -= 1
    }
    p.close()
    return p
}

private func drawAeroStealthWingPower(
    canvas: DashCanvas,
    stage: ResponsiveStage,
    ctx: DashThemeContext,
    pal: DashThemePalette
) {
    let m = ctx.metrics
    let fx = ctx.fx
    let band = stage.midLoadSlot.rect
    let apexX = band.midX
    let spanX = dMax(40.0, band.width * 0.5)
    let baseY = band.minY
    let dropH = dMax(24.0, band.height * 0.76)
    let rootT = mHy(m, 22.0)
    let tipT = dMax(3.5, mHy(m, 6.0))

    let pm = dClamp(fx.powerMix, 0.0, 1.0)
    let isRegen = fx.loadRegenFrac > 0.02 && fx.loadRegenFrac >= fx.loadOutFrac
    let fill = isRegen ? dClamp(fx.loadRegenFrac, 0.0, 1.0) : dClamp(fx.loadOutFrac, 0.0, 1.0)
    let redHot = isRegen ? 0.0 : dClamp((fill - 0.72) / 0.28, 0.0, 1.0)
    let pulse = 0.5 + 0.5 * dSin(ctx.now * 2.0 * DASH_PI * 2.0)

    let leftBase = buildAeroWingHalf(apexX: apexX, spanX: spanX, baseY: baseY, dropH: dropH, rootT: rootT, tipT: tipT, isRight: false, u0: 0.0, u1: 1.0)
    let rightBase = buildAeroWingHalf(apexX: apexX, spanX: spanX, baseY: baseY, dropH: dropH, rootT: rootT, tipT: tipT, isRight: true, u0: 0.0, u1: 1.0)
    canvas.fillPath(path: leftBase, color: pal.trackFill)
    canvas.fillPath(path: rightBase, color: pal.trackFill)

    if !isRegen {
        let tipAlpha = 0.34 + redHot * (0.28 + 0.16 * pulse)
        canvas.fillPath(path: buildAeroWingHalf(apexX: apexX, spanX: spanX, baseY: baseY, dropH: dropH, rootT: rootT, tipT: tipT, isRight: false, u0: 0.78, u1: 1.0), color: withAlpha(pal.accentDanger, tipAlpha))
        canvas.fillPath(path: buildAeroWingHalf(apexX: apexX, spanX: spanX, baseY: baseY, dropH: dropH, rootT: rootT, tipT: tipT, isRight: true, u0: 0.78, u1: 1.0), color: withAlpha(pal.accentDanger, tipAlpha))
    }

    if fill > 0.004 {
        let leftFill = buildAeroWingHalf(apexX: apexX, spanX: spanX, baseY: baseY, dropH: dropH, rootT: rootT, tipT: tipT, isRight: false, u0: 0.0, u1: fill)
        let rightFill = buildAeroWingHalf(apexX: apexX, spanX: spanX, baseY: baseY, dropH: dropH, rootT: rootT, tipT: tipT, isRight: true, u0: 0.0, u1: fill)
        let gradColors: [DashColor]
        let gradLocs: [Double]
        if isRegen {
            gradColors = pm >= 0.5
                ? [lightenColor(pal.accentRegen, 0.35), pal.accentRegen, rgba(16.0, 180.0, 130.0)]
                : [pal.accentWarn, lightenColor(pal.accentDanger, 0.25), pal.accentDanger]
            gradLocs = [0.0, 0.55, 1.0]
        } else {
            gradColors = [rgba(216.0, 248.0, 255.0), pal.accentPrimary, rgba(36.0, 128.0, 255.0), pal.accentWarn, pal.accentDanger]
            gradLocs = [0.0, 0.26, 0.55, 0.80, 1.0]
        }

        let curtainCol = isRegen
            ? (pm >= 0.5 ? pal.accentRegen : pal.accentDanger)
            : mixColor(mixColor(pal.accentPrimary, rgba(36.0, 128.0, 255.0), dClamp(fill * 0.8, 0.0, 1.0)), pal.accentDanger, redHot)
        let baseCurtainA = 0.10 + fill * 0.09
        let sliceStep = mHy(m, 4.2)
        let sliceThick = mHy(m, 5.2)
        for layer in 0..<6 {
            let t = toDouble(layer) / 6.0
            let decay = (1.0 - t) * (1.0 - t)
            let yOff = toDouble(layer) * sliceStep
            let col = withAlpha(curtainCol, baseCurtainA * decay)
            canvas.fillPath(path: buildAeroEchoSlice(apexX: apexX, spanX: spanX, baseY: baseY, dropH: dropH, rootT: rootT, tipT: tipT, isRight: false, u0: 0.0, u1: fill, yOffset: yOff, thickness: sliceThick), color: col)
            canvas.fillPath(path: buildAeroEchoSlice(apexX: apexX, spanX: spanX, baseY: baseY, dropH: dropH, rootT: rootT, tipT: tipT, isRight: true, u0: 0.0, u1: fill, yOffset: yOff, thickness: sliceThick), color: col)
        }

        let gradH = dropH + rootT + mHy(m, 8.0)
        canvas.save()
        canvas.clipPath(path: leftFill, evenOdd: false)
        canvas.fillLinearGradient(
            rect: DashRect(x: apexX - spanX - 2.0, y: baseY - 2.0, width: spanX + 4.0, height: gradH),
            x1: apexX, y1: baseY + rootT * 0.6, x2: apexX - spanX, y2: baseY + dropH,
            colors: gradColors, locations: gradLocs
        )
        canvas.restore()

        canvas.save()
        canvas.clipPath(path: rightFill, evenOdd: false)
        canvas.fillLinearGradient(
            rect: DashRect(x: apexX - 2.0, y: baseY - 2.0, width: spanX + 4.0, height: gradH),
            x1: apexX, y1: baseY + rootT * 0.6, x2: apexX + spanX, y2: baseY + dropH,
            colors: gradColors, locations: gradLocs
        )
        canvas.restore()

        let leadXLeft = apexX - spanX * fill
        let leadXRight = apexX + spanX * fill
        let leadTy = aeroWingTopY(baseY: baseY, dropH: dropH, u: fill)
        let leadBy = leadTy + aeroWingThickness(rootT: rootT, tipT: tipT, u: fill)
        let leadLw = mLine(m, 3.0)
        canvas.drawLine(x1: leadXLeft, y1: leadTy - 2.0, x2: leadXLeft, y2: leadBy + 2.0, color: pal.textPrimary, width: leadLw, cap: DashLineCap.round)
        canvas.drawLine(x1: leadXRight, y1: leadTy - 2.0, x2: leadXRight, y2: leadBy + 2.0, color: pal.textPrimary, width: leadLw, cap: DashLineCap.round)
    }

    if !isRegen && fx.loadHoldFrac > fill + 0.025 && fx.loadHoldFrac <= 1.0 {
        let hu = fx.loadHoldFrac
        let hTy = aeroWingTopY(baseY: baseY, dropH: dropH, u: hu)
        let hBy = hTy + aeroWingThickness(rootT: rootT, tipT: tipT, u: hu)
        let lx = apexX - spanX * hu
        let rx = apexX + spanX * hu
        let hLw = mLine(m, 2.5)
        canvas.drawLine(x1: lx, y1: hTy - 2.5, x2: lx, y2: hBy + 2.5, color: withAlpha(pal.textPrimary, 0.85), width: hLw, cap: DashLineCap.round)
        canvas.drawLine(x1: rx, y1: hTy - 2.5, x2: rx, y2: hBy + 2.5, color: withAlpha(pal.textPrimary, 0.85), width: hLw, cap: DashLineCap.round)
    }

    let ridge = DashPath()
    for i in 0...32 {
        let t = toDouble(i) / 32.0
        let sgn = t < 0.5 ? -1.0 : 1.0
        let u = dAbs(t - 0.5) * 2.0
        let x = apexX + sgn * spanX * u
        let y = aeroWingTopY(baseY: baseY, dropH: dropH, u: u)
        if i == 0 {
            ridge.moveTo(x, y)
        } else {
            ridge.lineTo(x, y)
        }
    }
    let ridgeCol = isRegen ? lightenColor(pal.accentRegen, 0.25) : mixColor(pal.accentSecondary, lightenColor(pal.accentDanger, 0.20), redHot)
    canvas.strokePath(path: ridge, color: withAlpha(ridgeCol, 0.58), lineWidth: mLine(m, 2.0), cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)

    // Pluggable Shared Power (W) <-> Longitudinal G-Force Cathedral Readout nested cleanly beneath apex
    let readoutW = mWx(m, 240.0)
    let readoutH = mHy(m, 102.0)
    let readoutSlot = SlotPlacement(
        rect: DashRect(x: apexX - readoutW * 0.5, y: baseY + mHy(m, 40.0), width: readoutW, height: readoutH),
        alpha: 1.0,
        scale: 1.12
    )
    drawSharedLoadReadoutWidget(
        canvas: canvas,
        slot: readoutSlot,
        ctx: ctx,
        pal: pal,
        skew: 0.11,
        showSubtitle: true
    )
}

// MARK: - 4. Open Wing Sanctuaries (Adaptive Lower Slots + Priority TPMS)

private func drawAeroWingSanctuaries(
    canvas: DashCanvas,
    stage: ResponsiveStage,
    ctx: DashThemeContext,
    pal: DashThemePalette
) {
    let m = ctx.metrics
    let leftR = stage.lowerLeftSlot.rect
    let rightR = stage.lowerRightSlot.rect

    let labelY = leftR.minY + leftR.height * 0.11
    let valueY = leftR.minY + leftR.height * 0.43
    let metaY = leftR.maxY - mHy(m, 8.0)

    // === LEFT WING: Trip & Max Speed stay visible, with compact frameless Priority TPMS right below! ===
    let tripSlot = formatSingleMetric(kind: MetricKind.tripDistance, ctx: ctx, pal: pal)
    let maxSlot = formatSingleMetric(kind: MetricKind.maxSpeed, ctx: ctx, pal: pal)
    let tm = dClamp(ctx.fx.tireMix, 0.0, 1.0)

    canvas.drawText(text: tripSlot.label, x: leftR.minX, y: labelY, size: mSp(m, 13.5), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.left)
    canvas.drawText(text: tripSlot.value, x: leftR.minX, y: valueY, size: mSp(m, 28.0), weight: DashFontWeight.heavy, color: pal.textPrimary, align: DashTextAlign.left, monoDigits: true, skew: 0.05)
    let tripOffset = mPx(m, toDouble(strLen(tripSlot.value)) * 17.0 + 6.0)
    canvas.drawText(text: tripSlot.unit, x: leftR.minX + tripOffset, y: valueY + mHy(m, 5.0), size: mSp(m, 13.0), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.left)

    let col2X = leftR.minX + leftR.width * 0.46
    canvas.drawText(text: maxSlot.label, x: col2X, y: labelY, size: mSp(m, 13.5), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.left)
    canvas.drawText(text: maxSlot.value, x: col2X, y: valueY, size: mSp(m, 27.0), weight: DashFontWeight.heavy, color: pal.accentWarn, align: DashTextAlign.left, monoDigits: true, skew: 0.05)

    if tm > 0.02 {
        let tpRect = DashRect(
            x: leftR.minX,
            y: valueY + mHy(m, 14.0),
            width: dMax(leftR.width * 0.94, mWx(m, 214.0)),
            height: mHy(m, 24.0)
        )
        drawTirePressureWidget(canvas: canvas, rect: tpRect, ctx: ctx, pal: pal, showFrame: false)
    }

    let src = sourceIndicator(s: ctx.s, darkStyle: true)
    canvas.fillCircle(cx: leftR.minX + mPx(m, 5.0), cy: metaY, radius: mPx(m, 4.0), color: src.color)
    let leftMeta: String
    if ctx.signals.hasBLEMode && !hasPriorityTirePressure(ctx) {
        leftMeta = "\(src.label) · 均速 \(fmt1(dMax(0.0, ctx.s.avgSpeedKmh)))"
    } else {
        leftMeta = src.label
    }
    canvas.drawText(text: leftMeta, x: leftR.minX + mPx(m, 15.0), y: metaY, size: mSp(m, 12.0), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.left, monoDigits: true)

    // === RIGHT WING: Battery/Phone & BLE Range <-> GPS Avg Speed ===
    let batSlot = resolveMetricSlot(blePrimary: MetricKind.vehicleBattery, gpsFallback: MetricKind.phoneBattery, ctx: ctx, pal: pal)
    let secSlot = resolveMetricSlot(blePrimary: MetricKind.vehicleRange, gpsFallback: MetricKind.avgSpeed, ctx: ctx, pal: pal)

    let batAnchorX = rightR.maxX - rightR.width * 0.42
    let batDisplay = batSlot.unit.isEmpty ? batSlot.value : "\(batSlot.value)\(batSlot.unit)"
    canvas.drawText(text: batSlot.label, x: batAnchorX, y: labelY, size: mSp(m, 13.5), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.right)
    canvas.drawText(text: batDisplay, x: batAnchorX, y: valueY, size: mSp(m, 29.0), weight: DashFontWeight.heavy, color: batSlot.color, align: DashTextAlign.right, monoDigits: true, skew: 0.05)

    let barW = dMin(mWx(m, 92.0), rightR.width * 0.36)
    let barY = valueY + mHy(m, 20.0)
    canvas.drawLine(x1: batAnchorX - barW, y1: barY, x2: batAnchorX, y2: barY, color: pal.trackFill, width: mLine(m, 3.4), cap: DashLineCap.round)
    let bf = dClamp(ctx.fx.batFrac, 0.0, 1.0)
    if bf > 0.02 {
        canvas.drawLine(x1: batAnchorX - barW, y1: barY, x2: batAnchorX - barW + barW * bf, y2: barY, color: batSlot.color, width: mLine(m, 3.4), cap: DashLineCap.round)
    }

    canvas.drawText(text: secSlot.label, x: rightR.maxX, y: labelY, size: mSp(m, 13.5), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.right)
    if secSlot.isPlaceholder || secSlot.unit.isEmpty {
        canvas.drawText(text: secSlot.value, x: rightR.maxX, y: valueY, size: mSp(m, 29.0), weight: DashFontWeight.heavy, color: secSlot.color, align: DashTextAlign.right, monoDigits: true)
    } else {
        let unitW = mPx(m, toDouble(strLen(secSlot.unit)) * 8.2 + 6.0)
        canvas.drawText(text: secSlot.value, x: rightR.maxX - unitW, y: valueY, size: mSp(m, 29.0), weight: DashFontWeight.heavy, color: secSlot.color, align: DashTextAlign.right, monoDigits: true, skew: 0.05)
        canvas.drawText(text: secSlot.unit, x: rightR.maxX, y: valueY + mHy(m, 5.0), size: mSp(m, 13.0), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.right)
    }

    let deg = iMax(0, roundInt(ctx.s.headingDegrees)) % 360
    let rightMeta: String
    if let vt = ctx.battery.voltageText {
        rightMeta = ctx.signals.isNavActive ? "\(vt) · \(ctx.s.compassLabel) \(deg)°" : vt
    } else if ctx.signals.isNavActive {
        rightMeta = "\(ctx.s.compassLabel) \(deg)°"
    } else {
        rightMeta = ""
    }
    if !rightMeta.isEmpty {
        canvas.drawText(text: rightMeta, x: rightR.maxX, y: metaY, size: mSp(m, 12.5), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.right, monoDigits: true)
    }
}
