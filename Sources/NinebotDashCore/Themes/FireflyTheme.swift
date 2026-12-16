// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).
// Fan-Made Tribute Notice: GPL-3.0-only applies solely to the original rigging, particle, and HUD rendering source code
// in this file. Character designs/names ("Firefly" / "SAM" / "流萤" / "萨姆"), game logos, and sprite assets under
// Resources/Firefly/ belong to miHoYo / HoYoverse (Honkai: Star Rail) for non-commercial fan tribute only (see NOTICE).

import Foundation

// @ninebot-theme
// id: firefly
// swiftCase: firefly
// kotlinCase: FIREFLY
// tier: official
// order: 55
// name: 流萤 · 萨姆
// shortTag: Live2D 萨姆
// subtitle: 崩铁流萤 Live2D · 萨姆光翼觉醒 · 萤火燃烧特效
// description: 崩坏星穹铁道流萤主题仪表：多层骨骼驱动伪 Live2D 呼吸眨眼立绘与随速飘动长发，叠加萨姆四型完全燃烧等离子光翼与萤火粒子特效。（非商业同人致敬二创，角色与游戏标识版权归米哈游《崩坏：星穹铁道》所有）
// author: @Fancy
// authorUrl: https://github.com/zyfzsi
// appearance: dark
// tags: scifi
// brands: ninebot
// screens: 5inch
// entry: drawFireflyRegisteredTheme
// reactive: false
// navigation: true
// mapBackdrop: true
// continuousDynamic: true

// MARK: - Theme 6: FIREFLY 流萤 · 萨姆完全燃烧 (Cross-Platform Theme Source)
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.
//
// Honkai: Star Rail inspired anime mecha cockpit featuring:
// - Multi-layer rigged pseudo-Live2D Firefly portrait (chest breathing, delayed head nod/tilt,
//   organic eye blink cycle, speed-driven windswept back hair, G-force inertial lean,
//   and power-reactive transformation brooch starlight)
// - Articulated SAM Type-IV Complete Combustion hologram behind Firefly with independent
//   flapping plasma wings, visor flare, and smooth throttle-driven awakening
// - Bioluminescent drifting firefly particles & combustion flame feathers (H.264-friendly)
// - Full BLE <-> GPS+IMU dual-mode layout strictly respecting Ninebot 5-inch native keepouts

public final class FireflyFXState {
    public var lastStamp: Double = -1.0
    public var combustion: Double = 0.0
    public var wind: Double = 0.0
    public var gLean: Double = 0.0
    public var batSmooth: Double = -1.0
    public var bleBlend: Double = 0.0
    public var isContinuous: Bool = false

    // Strictly dt-integrated continuous phases (NEVER multiply epoch clock by variable frequency!)
    public var animTime: Double = 0.0
    public var breathPhase: Double = 0.0
    public var wingPhase: Double = 0.0
    public var hairPhase: Double = 0.0
    public var broochPhase: Double = 0.0
    public var particleTravel: Double = 0.0
    public var featherTravel: Double = 0.0

    public init() {}
}

public struct FireflyPalette: Equatable, Sendable {
    public let emerald: DashColor
    public let mint: DashColor
    public let gold: DashColor
    public let flame: DashColor
    public let crimson: DashColor
    public let rose: DashColor
    public let white: DashColor
    public let muted: DashColor
    public let panelFill: DashColor
    public let panelStroke: DashColor
}

public struct FireflyDockCell: Equatable, Sendable {
    public let label: String
    public let value: String
    public let unit: String
    public let color: DashColor
}

public struct FireflyAnimSample: Equatable, Sendable {
    public let combustion: Double
    public let wind: Double
    public let gLean: Double
    public let batSmooth: Double
    public let bleBlend: Double
    public let isContinuous: Bool
    public let animTime: Double
    public let breathPhase: Double
    public let wingPhase: Double
    public let hairPhase: Double
    public let broochPhase: Double
    public let particleTravel: Double
    public let featherTravel: Double
}

private func makeFireflyThemePalette(pal: FireflyPalette) -> DashThemePalette {
    return DashThemePalette(
        isDark: true,
        bgPrimary: rgba(0.0, 0.0, 0.0),
        surfaceFill: pal.panelFill,
        surfaceStroke: pal.panelStroke,
        trackFill: rgba(255.0, 255.0, 255.0, 0.10),
        textPrimary: pal.white,
        textSecondary: pal.mint,
        textMuted: pal.muted,
        accentPrimary: pal.emerald,
        accentSecondary: pal.mint,
        accentWarn: pal.gold,
        accentDanger: pal.crimson,
        accentRegen: pal.emerald
    )
}

public func drawFireflyRegisteredTheme(
    canvas: DashCanvas,
    powerFX: PowerFXState,
    reactiveFX: ReactiveThemeState,
    s: TelemetrySnapshot
) {
    let ctx = beginReactiveThemeFrame(
        themeKey: "firefly",
        canvas: canvas,
        state: reactiveFX,
        powerFX: powerFX,
        s: s
    )
    drawFireflyThemeCore(canvas: canvas, powerFX: powerFX, fireflyFX: reactiveFX.fireflyFX, ctx: ctx, s: s)
}

public func drawFireflyTheme(
    canvas: DashCanvas,
    powerFX: PowerFXState,
    fireflyFX: FireflyFXState,
    s: TelemetrySnapshot
) {
    let tempReactive = ReactiveThemeState()
    let ctx = beginReactiveThemeFrame(
        themeKey: "firefly",
        canvas: canvas,
        state: tempReactive,
        powerFX: powerFX,
        s: s
    )
    drawFireflyThemeCore(canvas: canvas, powerFX: powerFX, fireflyFX: fireflyFX, ctx: ctx, s: s)
}

private func drawFireflyThemeCore(
    canvas: DashCanvas,
    powerFX: PowerFXState,
    fireflyFX: FireflyFXState,
    ctx: DashThemeContext,
    s: TelemetrySnapshot
) {
    let pal = FireflyPalette(
        emerald: rgba(56.0, 245.0, 196.0),
        mint: rgba(132.0, 255.0, 224.0),
        gold: rgba(255.0, 218.0, 108.0),
        flame: rgba(255.0, 134.0, 44.0),
        crimson: rgba(255.0, 62.0, 96.0),
        rose: rgba(255.0, 152.0, 184.0),
        white: rgba(246.0, 255.0, 252.0),
        muted: rgba(154.0, 196.0, 188.0),
        panelFill: rgba(9.0, 22.0, 26.0, 0.84),
        panelStroke: rgba(74.0, 232.0, 192.0, 0.36)
    )
    let dashPal = makeFireflyThemePalette(pal: pal)

    let maxScale = dMax(25.0, s.maxScaleKmh)
    let speed = dMax(0.0, s.speedKmh)
    let frac = dClamp(speed / maxScale, 0.0, 1.0)
    let meters = dMax(0.0, s.displayedTripDistanceKm) * 1000.0
    let clock = snapshotClockSec(s)
    let pr = ctx.power
    let hasBLEMode = s.bleConnected || (s.isSimulated && s.vehiclePowerWatts != nil)
    let inRed = speed >= maxScale * 0.875

    let anim = stepFireflyAnimation(
        state: fireflyFX,
        s: s,
        speedFrac: frac,
        power: pr,
        hasBLEMode: hasBLEMode,
        clock: clock
    )
    let pulse = 0.5 + 0.5 * dSin(anim.animTime * 2.0 * DASH_PI * 1.15)

    // 1. Full-bleed outer backdrop
    canvas.fillRect(rect: DashRect(x: 0.0, y: 0.0, width: DASH_WIDTH, height: DASH_HEIGHT), color: dashPal.bgPrimary)

    // 2. Full-screen atmospheric FX + SAM Complete Combustion + Live2D Firefly rig + particles (Spec v3.3: dynamic FX spreads full screen, ignoring keepouts!)
    canvas.save()
    canvas.clipRect(rect: DashRect(x: 0.0, y: 0.0, width: DASH_WIDTH, height: DASH_HEIGHT))

    drawFireflyBackdrop(canvas: canvas, frac: frac, anim: anim, power: pr, inRed: inRed, pulse: pulse, pal: pal)
    drawFireflyHexGrid(canvas: canvas, anim: anim, pal: pal)
    drawFireflyCombustionRibbons(canvas: canvas, anim: anim, pal: pal)
    drawFireflySAMHologram(canvas: canvas, anim: anim, pal: pal)
    drawFireflyParticles(canvas: canvas, frac: frac, anim: anim, meters: meters, foreground: false, pal: pal)
    drawFireflyLive2DCharacter(canvas: canvas, anim: anim, pal: pal)
    drawFireflyPlasmaFeathers(canvas: canvas, anim: anim, pal: pal)
    drawFireflyParticles(canvas: canvas, frac: frac, anim: anim, meters: meters, foreground: true, pal: pal)

    // 3. Redline / Complete Combustion full-screen 4-edge breathing vignette
    let combIntensity = dClamp((anim.combustion - 0.72) / 0.28, 0.0, 1.0)
    let redBlend = dClamp((frac - 0.84) / 0.08, 0.0, 1.0)
    let edgeStrength = dMax(redBlend, combIntensity)
    if edgeStrength > 0.01 {
        let edgeAlpha = edgeStrength * (0.16 + 0.14 * pulse)
        let edgeColor = mixColor(mixColor(pal.emerald, pal.flame, combIntensity), pal.crimson, redBlend)
        canvas.fillLinearGradient(
            rect: DashRect(x: 0.0, y: 0.0, width: 58.0, height: DASH_HEIGHT),
            x1: 0.0, y1: 0.0, x2: 58.0, y2: 0.0,
            colors: [withAlpha(edgeColor, edgeAlpha), withAlpha(edgeColor, 0.0)]
        )
        canvas.fillLinearGradient(
            rect: DashRect(x: DASH_WIDTH - 58.0, y: 0.0, width: 58.0, height: DASH_HEIGHT),
            x1: DASH_WIDTH, y1: 0.0, x2: DASH_WIDTH - 58.0, y2: 0.0,
            colors: [withAlpha(edgeColor, edgeAlpha), withAlpha(edgeColor, 0.0)]
        )
        canvas.fillLinearGradient(
            rect: DashRect(x: 0.0, y: 0.0, width: DASH_WIDTH, height: 42.0),
            x1: 0.0, y1: 0.0, x2: 0.0, y2: 42.0,
            colors: [withAlpha(edgeColor, edgeAlpha * 0.78), withAlpha(edgeColor, 0.0)]
        )
        canvas.fillLinearGradient(
            rect: DashRect(x: 0.0, y: DASH_HEIGHT - 46.0, width: DASH_WIDTH, height: 46.0),
            x1: 0.0, y1: DASH_HEIGHT, x2: 0.0, y2: DASH_HEIGHT - 46.0,
            colors: [withAlpha(edgeColor, edgeAlpha * 0.9), withAlpha(edgeColor, 0.0)]
        )
    }

    canvas.restore()

    // Clip all HUD text, gauges, pods & navigation strictly outside Ninebot native keep-outs
    canvas.save()
    canvas.clipOutNinebotKeepouts()

    // 4. Official Firefly HSR PV Logo & live source indicator (strictly below y=48 and left of x=616)
    drawFireflyHeader(canvas: canvas, s: s, anim: anim, frac: frac, pal: pal)

    // 5. Left Cockpit: SAM Hero Speed Reactor (cx=184, cy=260, R=134 — clean clearance below top-left logo!)
    drawFireflySpeedReactor(
        canvas: canvas,
        cx: 184.0,
        cy: 260.0,
        s: s,
        frac: frac,
        maxScale: maxScale,
        meters: meters,
        pulse: pulse,
        power: pr,
        anim: anim,
        hasBLEMode: hasBLEMode,
        pal: pal
    )

    // 6. Right-Bottom Pod (x: 616..834, y: 274..402 — strictly below Ninebot floating box y=48..268)
    drawFireflyRightPod(
        canvas: canvas,
        rect: DashRect(x: 616.0, y: 274.0, width: 218.0, height: 128.0),
        s: s,
        maxScale: maxScale,
        anim: anim,
        hasBLEMode: hasBLEMode,
        ctx: ctx,
        dashPal: dashPal,
        pal: pal
    )

    // 7. Sleek Bottom Chamfered Mecha Dock (y: 414..466)
    drawFireflyBottomDock(canvas: canvas, s: s, power: pr, hasBLEMode: hasBLEMode, ctx: ctx, dashPal: dashPal, pal: pal)

    canvas.restore()
}

private func stepFireflyAnimation(
    state: FireflyFXState,
    s: TelemetrySnapshot,
    speedFrac: Double,
    power: PowerReading,
    hasBLEMode: Bool,
    clock: Double
) -> FireflyAnimSample {
    let targetCombustion = dClamp(dMax(speedFrac * 0.85, power.outputFrac * 1.05), 0.0, 1.0)
    let targetWind = dClamp(speedFrac * 0.92 + power.outputFrac * 0.25, 0.0, 1.0)
    let gDead = dAbs(s.longitudinalG) < 0.03 ? 0.0 : dClamp(s.longitudinalG, -1.0, 1.0)
    let targetBle = hasBLEMode ? 1.0 : 0.0

    let targetBat: Double
    if let vb = s.vehicleBatteryPercent {
        targetBat = dClamp(toDouble(vb) / 100.0, 0.0, 1.0)
    } else {
        targetBat = 0.0
    }

    let prev = state.lastStamp
    let dt = prev > 0.0 ? (clock - prev) : -1.0

    if dt > 0.0 && dt < 2.0 {
        let combTau = targetCombustion >= state.combustion ? 0.16 : 0.34
        let aComb = 1.0 - dExp(-dt / combTau)
        state.combustion += (targetCombustion - state.combustion) * aComb

        let aWind = 1.0 - dExp(-dt / 0.24)
        state.wind += (targetWind - state.wind) * aWind

        let aLean = 1.0 - dExp(-dt / 0.22)
        state.gLean += (gDead - state.gLean) * aLean

        let aBat = 1.0 - dExp(-dt / 0.28)
        if state.batSmooth < 0.0 {
            state.batSmooth = targetBat
        } else {
            state.batSmooth += (targetBat - state.batSmooth) * aBat
        }

        let aBle = 1.0 - dExp(-dt / 0.20)
        state.bleBlend += (targetBle - state.bleBlend) * aBle

        // Smooth dt-integrated phases — guaranteed C1-continuous even under rapid speed/power swings!
        state.animTime += dt
        if state.animTime > 86_400.0 {
            state.animTime = dRem(state.animTime, 86_400.0)
        }
        let twoPi = 2.0 * DASH_PI
        // Calm human breathing (~4.3s/cycle at idle, ~3.4s at full combustion)
        state.breathPhase = dRem(state.breathPhase + dt * (1.45 + 0.40 * state.combustion), twoPi * 100.0)
        // Stately mecha wing breathing (~5.2s/cycle)
        state.wingPhase = dRem(state.wingPhase + dt * (1.15 + 0.55 * state.combustion), twoPi * 100.0)
        // Silky wind-driven hair wave
        state.hairPhase = dRem(state.hairPhase + dt * (1.35 + 1.65 * state.wind), twoPi * 100.0)
        // Gentle brooch heartbeat shimmer
        state.broochPhase = dRem(state.broochPhase + dt * (1.80 + 1.10 * state.combustion), twoPi * 100.0)
        // Smooth upward drift of fireflies & plasma feathers (pixels traveled)
        state.particleTravel = dRem(state.particleTravel + dt * (20.0 + 34.0 * state.combustion), 4200.0)
        state.featherTravel = dRem(state.featherTravel + dt * (16.0 + 24.0 * state.combustion), 3800.0)
        state.isContinuous = true
    } else {
        // First frame, static export (--dump-dir), or wake from long background pause -> snap cleanly!
        state.combustion = targetCombustion
        state.wind = targetWind
        state.gLean = gDead
        state.batSmooth = targetBat
        state.bleBlend = targetBle
        state.animTime = 1.2
        state.breathPhase = 0.6
        state.wingPhase = 0.8
        state.hairPhase = 0.5
        state.broochPhase = 1.1
        state.particleTravel = 140.0
        state.featherTravel = 95.0
        state.isContinuous = false
    }
    state.lastStamp = clock

    return FireflyAnimSample(
        combustion: state.combustion,
        wind: state.wind,
        gLean: state.gLean,
        batSmooth: state.batSmooth,
        bleBlend: state.bleBlend,
        isContinuous: state.isContinuous,
        animTime: state.animTime,
        breathPhase: state.breathPhase,
        wingPhase: state.wingPhase,
        hairPhase: state.hairPhase,
        broochPhase: state.broochPhase,
        particleTravel: state.particleTravel,
        featherTravel: state.featherTravel
    )
}

private func drawFireflyBackdrop(
    canvas: DashCanvas,
    frac: Double,
    anim: FireflyAnimSample,
    power: PowerReading,
    inRed: Bool,
    pulse: Double,
    pal: FireflyPalette
) {
    let w = DASH_WIDTH
    let h = DASH_HEIGHT

    // Deep obsidian-emerald Penacony dreamscape sky
    canvas.fillLinearGradient(
        rect: DashRect(x: 0.0, y: 0.0, width: w, height: h),
        x1: 0.0, y1: 0.0, x2: w, y2: h,
        colors: [
            rgba(5.0, 14.0, 18.0),
            rgba(7.0, 22.0, 24.0),
            rgba(4.0, 11.0, 16.0)
        ],
        locations: [0.0, 0.52, 1.0]
    )

    // Bioluminescent emerald aura behind Firefly & SAM stage
    let stageColor = mixColor(pal.emerald, pal.gold, anim.combustion * 0.42)
    canvas.drawRadialGlow(
        cx: 468.0, cy: 236.0, radius: 290.0 + 55.0 * anim.combustion,
        innerColor: withAlpha(stageColor, 0.14 + 0.18 * anim.combustion + 0.04 * pulse),
        outerColor: rgba(0.0, 0.0, 0.0, 0.0)
    )

    // Secondary warm combustion flame glow beneath stage when accelerating
    if anim.combustion > 0.22 {
        let k = (anim.combustion - 0.22) / 0.78
        let warmCol = inRed ? pal.crimson : pal.flame
        canvas.drawRadialGlow(
            cx: 472.0, cy: 368.0, radius: 210.0 + 70.0 * k,
            innerColor: withAlpha(warmCol, 0.08 + 0.18 * k + 0.05 * pulse),
            outerColor: rgba(0.0, 0.0, 0.0, 0.0)
        )
    }

    // Subtle reactor glow behind left speedometer
    let reactorTint = fireflySpeedColor(frac, pal: pal)
    canvas.drawRadialGlow(
        cx: 184.0, cy: 260.0, radius: 220.0,
        innerColor: withAlpha(reactorTint, 0.10 + 0.13 * frac),
        outerColor: rgba(0.0, 0.0, 0.0, 0.0)
    )
}

private func drawFireflyHexGrid(canvas: DashCanvas, anim: FireflyAnimSample, pal: FireflyPalette) {
    // Clean, sparse Glamoth mecha hex accents rotating gently (low clutter, H.264 friendly)
    let rotDeg = dRem(anim.animTime * 3.5, 360.0)
    let lineCol = withAlpha(pal.emerald, 0.045 + 0.045 * anim.combustion)

    // Subtle diagonal cyber-mecha wing lines framing the stage
    for i in 0..<4 {
        let yBase = 112.0 + toDouble(i) * 76.0
        canvas.drawLine(
            x1: 310.0, y1: yBase,
            x2: 356.0, y2: yBase - 22.0,
            color: lineCol, width: 1.6, cap: DashLineCap.round
        )
    }

    // Floating faint Glamoth diamond-hex ring behind Firefly's torso
    let cx = 468.0
    let cy = 248.0
    let r = 128.0 + 6.0 * anim.combustion
    let hex = DashPath()
    for i in 0..<6 {
        let ang = (toDouble(i) * 60.0 + rotDeg) * DASH_PI / 180.0
        let px = cx + dCos(ang) * r
        let py = cy + dSin(ang) * r
        if i == 0 {
            hex.moveTo(px, py)
        } else {
            hex.lineTo(px, py)
        }
    }
    hex.close()
    canvas.strokePath(
        path: hex,
        color: withAlpha(mixColor(pal.emerald, pal.gold, anim.combustion * 0.5), 0.14 + 0.16 * anim.combustion),
        lineWidth: 1.8, cap: DashLineCap.round, join: DashLineJoin.round, dash: [14.0, 10.0]
    )

    // Subtle concentric targeting arc behind stage
    canvas.drawArc(
        cx: cx, cy: cy, radius: r + 14.0,
        startDeg: 205.0, endDeg: 335.0,
        color: withAlpha(pal.mint, 0.16 + 0.18 * anim.combustion),
        lineWidth: 1.8, cap: DashLineCap.round
    )
}

private func drawFireflyCombustionRibbons(canvas: DashCanvas, anim: FireflyAnimSample, pal: FireflyPalette) {
    // Sweeping emerald-gold plasma ribbons gliding calmly behind Firefly
    let k = anim.combustion
    if k < 0.08 {
        return
    }
    let sway = dSin(anim.wingPhase * 0.9) * 10.0
    let ribbonCol = mixColor(pal.emerald, pal.gold, k * 0.55)

    for idx in 0..<3 {
        let offset = toDouble(idx) * 28.0
        let phase = anim.wingPhase + toDouble(idx) * 1.1
        let p = DashPath()
        let x0 = 342.0 + offset * 0.7
        let y0 = 408.0
        let cx1 = 410.0 + sway + dSin(phase) * 12.0
        let cy1 = 290.0 - offset * 0.5
        let x1 = 568.0 - offset * 0.5
        let y1 = 148.0 + offset * 0.9 + dCos(phase) * 8.0
        p.moveTo(x0, y0)
        p.quadTo(cx1, cy1, x1, y1)
        let rCol = idx == 2 ? pal.flame : ribbonCol
        canvas.strokePath(
            path: p,
            color: withAlpha(rCol, (0.07 + 0.18 * k) * (1.0 - toDouble(idx) * 0.18)),
            lineWidth: 8.0 + 6.0 * k - toDouble(idx) * 2.0,
            cap: DashLineCap.round, join: DashLineJoin.round, dash: nil
        )
    }
}

private func drawFireflySAMHologram(
    canvas: DashCanvas,
    anim: FireflyAnimSample,
    pal: FireflyPalette
) {
    // Stately, majestic SAM Complete Combustion hover & smooth wing expansion (zero twitch!)
    let c = anim.combustion
    let hover = dSin(anim.wingPhase * 0.85) * 3.0
    let wingBeat = dSin(anim.wingPhase)
    let glowBreath = 0.5 + 0.5 * dSin(anim.broochPhase * 0.7)
    let px = 452.0 - anim.gLean * 4.5
    let py = 138.0 + hover

    let samScale = 0.56 + 0.05 * c
    let baseAlpha = 0.36 + 0.56 * c
    let wingFlareDeg = 1.0 + 5.5 * c + wingBeat * (1.2 + 1.1 * c)
    let wingScale = samScale * (1.0 + 0.05 * c + 0.014 * wingBeat)

    // Left plasma wing (pivoted near SAM's left shoulder)
    let wlW = 280.0 * wingScale
    let wlH = 312.0 * wingScale
    canvas.drawImage(
        name: "firefly_sam_wing_l",
        cx: px - 26.0 * samScale,
        cy: py + 14.0 * samScale,
        width: wlW,
        height: wlH,
        anchorX: 0.86,
        anchorY: 0.64,
        rotationDeg: -wingFlareDeg,
        scaleX: 1.0,
        scaleY: 1.0,
        alpha: baseAlpha,
        additive: false
    )
    if c > 0.22 {
        let bloomA = dClamp((c - 0.22) / 0.78, 0.0, 1.0) * (0.42 + 0.18 * glowBreath)
        canvas.drawImage(
            name: "firefly_sam_wing_l",
            cx: px - 26.0 * samScale,
            cy: py + 14.0 * samScale,
            width: wlW * 1.03,
            height: wlH * 1.03,
            anchorX: 0.86,
            anchorY: 0.64,
            rotationDeg: -wingFlareDeg - 0.8,
            scaleX: 1.0,
            scaleY: 1.0,
            alpha: bloomA,
            additive: true
        )
    }

    // Right plasma wing (pivoted near SAM's right shoulder)
    let wrW = 360.0 * wingScale
    let wrH = 242.0 * wingScale
    canvas.drawImage(
        name: "firefly_sam_wing_r",
        cx: px + 20.0 * samScale,
        cy: py + 12.0 * samScale,
        width: wrW,
        height: wrH,
        anchorX: 0.22,
        anchorY: 0.62,
        rotationDeg: wingFlareDeg,
        scaleX: 1.0,
        scaleY: 1.0,
        alpha: baseAlpha,
        additive: false
    )
    if c > 0.22 {
        let bloomA = dClamp((c - 0.22) / 0.78, 0.0, 1.0) * (0.42 + 0.18 * glowBreath)
        canvas.drawImage(
            name: "firefly_sam_wing_r",
            cx: px + 20.0 * samScale,
            cy: py + 12.0 * samScale,
            width: wrW * 1.03,
            height: wrH * 1.03,
            anchorX: 0.22,
            anchorY: 0.62,
            rotationDeg: wingFlareDeg + 0.8,
            scaleX: 1.0,
            scaleY: 1.0,
            alpha: bloomA,
            additive: true
        )
    }

    // Central SAM armor torso & helmet
    let coreW = 320.0 * samScale
    let coreH = 180.0 * samScale
    canvas.drawImage(
        name: "firefly_sam_core",
        cx: px,
        cy: py + 12.0 * samScale,
        width: coreW,
        height: coreH,
        anchorX: 0.50,
        anchorY: 0.52,
        rotationDeg: -anim.gLean * 0.9,
        scaleX: 1.0,
        scaleY: 1.0,
        alpha: baseAlpha,
        additive: false
    )

    // SAM Visor Eyes + chest plasma glow
    let visorAlpha = 0.28 + 0.56 * c + 0.12 * glowBreath
    let visorY = py - 8.0 * samScale
    canvas.drawRadialGlow(
        cx: px - 6.0 * samScale, cy: visorY, radius: 13.0 + 12.0 * c,
        innerColor: withAlpha(pal.mint, visorAlpha),
        outerColor: withAlpha(pal.emerald, 0.0)
    )
    canvas.drawRadialGlow(
        cx: px + 10.0 * samScale, cy: visorY, radius: 13.0 + 12.0 * c,
        innerColor: withAlpha(pal.mint, visorAlpha),
        outerColor: withAlpha(pal.emerald, 0.0)
    )
    canvas.drawRadialGlow(
        cx: px, cy: py + 34.0 * samScale, radius: 26.0 + 22.0 * c,
        innerColor: withAlpha(mixColor(pal.mint, pal.gold, c * 0.4), 0.20 + 0.40 * c),
        outerColor: rgba(0.0, 0.0, 0.0, 0.0)
    )
}

private func drawFireflyLive2DCharacter(
    canvas: DashCanvas,
    anim: FireflyAnimSample,
    pal: FireflyPalette
) {
    // Graceful, authentic Live2D Layered Bust Rig — silky breathing, locked neck joint, soft wind sway!
    let sc = 0.675
    let spriteW = 376.0 * sc
    let spriteH = 512.0 * sc

    // Smooth integrated breathing + delayed secondary motion
    let breath = dSin(anim.breathPhase)
    let delayed = dSin(anim.breathPhase - 0.55)

    // Subtle inertial drift & calm float
    let baseX = 470.0 + anim.gLean * 2.4
    let baseY = 296.0 - breath * 1.5

    // Volume-conserving gentle torso breath + very subtle lean
    let bodyScaleX = 1.0 - 0.003 * breath
    let bodyScaleY = 1.0 + 0.008 * breath
    let bodyRot = -anim.gLean * 1.0 + breath * 0.25
    let bodyRotRad = bodyRot * DASH_PI / 180.0

    // Normalized sprite joint anchors
    let axCenter = 186.0 / 376.0
    let ayHair = 136.0 / 512.0
    let ayNeck = 206.0 / 512.0
    let ayWaist = 366.0 / 512.0

    // Exact kinematics: compute neck position FROM rotated/scaled torso waist so chin NEVER detaches!
    let bodyCx = baseX
    let bodyCy = baseY + (ayWaist - 0.5) * spriteH
    let neckDistFromWaist = (ayWaist - ayNeck) * spriteH * bodyScaleY
    let headCx = bodyCx + dSin(bodyRotRad) * neckDistFromWaist
    let headCy = bodyCy - dCos(bodyRotRad) * neckDistFromWaist

    // Graceful, dignified head micro-tilt (classic gentle Live2D follow-through)
    let headRot = bodyRot + delayed * 0.95 + dSin(anim.animTime * 0.55) * 0.45
    let headRotRad = headRot * DASH_PI / 180.0

    // Exact kinematics: anchor billowing back hair strictly to the rotated head center!
    let hairDistFromNeck = (ayNeck - ayHair) * spriteH
    let hairCx = headCx + dSin(headRotRad) * hairDistFromNeck
    let hairCy = headCy - dCos(headRotRad) * hairDistFromNeck

    // Silky wind-driven back hair sway (continuous integrated hairPhase, restrained elegant amplitude!)
    let windWave = dSin(anim.hairPhase) * (0.65 + 1.55 * anim.wind)
    let windWave2 = dSin(anim.hairPhase * 1.7 + 1.1) * (0.25 + 0.55 * anim.wind)
    let hairRot = headRot + anim.wind * 1.6 + windWave + windWave2
    let hairScaleX = 1.0 + 0.024 * anim.wind + 0.006 * dSin(anim.hairPhase * 1.2)

    // Soft emerald-gold halo BEHIND her hair (keeps her face 100% pure porcelain!)
    canvas.drawRadialGlow(
        cx: hairCx, cy: hairCy, radius: 108.0 + 22.0 * anim.combustion,
        innerColor: withAlpha(mixColor(pal.emerald, pal.gold, anim.combustion * 0.45), 0.14 + 0.22 * anim.combustion),
        outerColor: rgba(0.0, 0.0, 0.0, 0.0)
    )

    // Layer 1: Billowing Silver-Mint Back Hair
    canvas.drawImage(
        name: "firefly_hair_back",
        cx: hairCx,
        cy: hairCy,
        width: spriteW,
        height: spriteH,
        anchorX: axCenter,
        anchorY: ayHair,
        rotationDeg: hairRot,
        scaleX: hairScaleX,
        scaleY: 1.0,
        alpha: 1.0,
        additive: false
    )

    // Layer 2: Torso, Cloak & Arms clutching Transformation Brooch
    canvas.drawImage(
        name: "firefly_body",
        cx: bodyCx,
        cy: bodyCy,
        width: spriteW,
        height: spriteH,
        anchorX: axCenter,
        anchorY: ayWaist,
        rotationDeg: bodyRot,
        scaleX: bodyScaleX,
        scaleY: bodyScaleY,
        alpha: 1.0,
        additive: false
    )

    // Layer 3: Head with Calm Natural Live2D Blink Cycle
    let headSprite = selectFireflyBlinkSprite(animTime: anim.animTime, isContinuous: anim.isContinuous)
    canvas.drawImage(
        name: headSprite,
        cx: headCx,
        cy: headCy,
        width: spriteW,
        height: spriteH,
        anchorX: axCenter,
        anchorY: ayNeck,
        rotationDeg: headRot,
        scaleX: 1.0,
        scaleY: 1.0,
        alpha: 1.0,
        additive: false
    )

    // Layer 4: Luminous Transformation Brooch Pulse tracked strictly to torso kinematics!
    let broochDistFromWaist = (ayWaist - 260.0 / 512.0) * spriteH * bodyScaleY
    let broochX = bodyCx + dSin(bodyRotRad) * broochDistFromWaist + 2.0 * sc
    let broochY = bodyCy - dCos(bodyRotRad) * broochDistFromWaist
    let broochPulse = 0.5 + 0.5 * dSin(anim.broochPhase)
    let flareStr = 0.24 + 0.50 * anim.combustion + 0.12 * broochPulse
    let flareCol = mixColor(pal.emerald, pal.gold, 0.35 + 0.45 * anim.combustion)

    canvas.drawRadialGlow(
        cx: broochX, cy: broochY, radius: 16.0 + 24.0 * anim.combustion + 5.0 * broochPulse,
        innerColor: withAlpha(flareCol, dMin(0.80, flareStr)),
        outerColor: withAlpha(pal.emerald, 0.0)
    )

    // Delicate 4-point anime starlight glint on her brooch
    let starR = 6.5 + 11.5 * anim.combustion + 2.5 * broochPulse
    let starA = dMin(0.90, 0.22 + 0.58 * anim.combustion + 0.12 * broochPulse)
    drawFireflyStarGlint(canvas: canvas, cx: broochX, cy: broochY, rx: starR * 1.35, ry: starR * 0.85, color: withAlpha(pal.white, starA))
}

private func selectFireflyBlinkSprite(animTime: Double, isContinuous: Bool) -> String {
    if !isContinuous {
        return "firefly_head_open"
    }
    let period = 4.6
    let cycleIdx = floorInt(animTime / period)
    let phase = animTime - toDouble(cycleIdx) * period
    let offset = 1.2 + hashUnit(cycleIdx, 71) * 1.6
    let t = phase - offset
    if t >= 0.0 && t < 0.05 {
        return "firefly_head_half"
    } else if t >= 0.05 && t < 0.15 {
        return "firefly_head_closed"
    } else if t >= 0.15 && t < 0.21 {
        return "firefly_head_half"
    }
    // Occasional gentle double-blink (~18% of cycles)
    if hashUnit(cycleIdx, 97) > 0.82 {
        let t2 = t - 0.34
        if t2 >= 0.0 && t2 < 0.045 {
            return "firefly_head_half"
        } else if t2 >= 0.045 && t2 < 0.12 {
            return "firefly_head_closed"
        } else if t2 >= 0.12 && t2 < 0.17 {
            return "firefly_head_half"
        }
    }
    return "firefly_head_open"
}

private func drawFireflyStarGlint(canvas: DashCanvas, cx: Double, cy: Double, rx: Double, ry: Double, color: DashColor) {
    let p = DashPath()
    let inner = dMax(1.2, rx * 0.14)
    p.moveTo(cx, cy - ry)
    p.lineTo(cx + inner, cy - inner)
    p.lineTo(cx + rx, cy)
    p.lineTo(cx + inner, cy + inner)
    p.lineTo(cx, cy + ry)
    p.lineTo(cx - inner, cy + inner)
    p.lineTo(cx - rx, cy)
    p.lineTo(cx - inner, cy - inner)
    p.close()
    canvas.fillPath(path: p, color: color)
}

private func drawFireflyPlasmaFeathers(canvas: DashCanvas, anim: FireflyAnimSample, pal: FireflyPalette) {
    // Stylized luminous SAM emerald-gold plasma feather embers rising across the full screen via integrated featherTravel
    let k = anim.combustion
    let spanH = 448.0
    for i in 0..<8 {
        let seedX = hashUnit(i, 103)
        let seedY = hashUnit(i, 131)
        let rateK = 0.72 + 0.56 * hashUnit(i, 149)
        let yProg = dRem(seedY * spanH + anim.featherTravel * rateK, spanH)
        let py = 456.0 - yProg
        let px = 290.0 + seedX * 480.0 + dSin(anim.animTime * 1.15 + seedX * 10.0) * 16.0 - anim.wind * 16.0 * (yProg / spanH)

        // Smoothly fade feathers away around Firefly's face (zero sudden pop!)
        let fdx = (px - 470.0) / 56.0
        let fdy = (py - 236.0) / 62.0
        let faceClear = dClamp((fdx * fdx + fdy * fdy - 0.85) / 0.65, 0.0, 1.0)

        let fadeB = dClamp((456.0 - py) / 42.0, 0.0, 1.0)
        let fadeT = dClamp((py - 6.0) / 42.0, 0.0, 1.0)
        let a = fadeB * fadeT * faceClear * (0.16 + 0.42 * k)
        if a < 0.02 {
            continue
        }

        let len = 10.0 + 10.0 * hashUnit(i, 163) + 5.0 * k
        let ang = -0.75 + dSin(anim.animTime * 1.4 + toDouble(i)) * 0.25
        let dx = dCos(ang) * len
        let dy = dSin(ang) * len
        let nx = -dSin(ang) * (len * 0.26)
        let ny = dCos(ang) * (len * 0.26)

        let fPath = DashPath()
        fPath.moveTo(px - dx * 0.5, py - dy * 0.5)
        fPath.quadTo(px + nx, py + ny, px + dx * 0.5, py + dy * 0.5)
        fPath.quadTo(px - nx, py - ny, px - dx * 0.5, py - dy * 0.5)
        fPath.close()

        let flameMix = dClamp((k - 0.35) / 0.40, 0.0, 1.0)
        let col = (i % 3 == 0) ? pal.gold : ((i % 4 == 0) ? mixColor(pal.mint, pal.flame, flameMix) : pal.mint)
        canvas.fillPath(path: fPath, color: withAlpha(col, a))
    }
}

private func drawFireflyParticles(
    canvas: DashCanvas,
    frac: Double,
    anim: FireflyAnimSample,
    meters: Double,
    foreground: Bool,
    pal: FireflyPalette
) {
    // Smooth bioluminescent firefly orbs drifting edge-to-edge across the full 848x480 screen
    let spanH = 476.0
    let startIdx = foreground ? 16 : 0
    let endIdx = foreground ? 26 : 16
    let flameMix = dClamp((anim.combustion - 0.28) / 0.38, 0.0, 1.0)
    for i in startIdx..<endIdx {
        let seedX = hashUnit(i, 17)
        let seedY = hashUnit(i, 31)
        let speedK = 0.65 + 0.70 * hashUnit(i, 47)
        let yMoved = dRem(seedY * spanH + anim.particleTravel * speedK + meters * 1.1 * speedK, spanH)
        let py = 478.0 - yMoved

        let baseX = 18.0 + seedX * 812.0
        let wander = dSin(anim.animTime * (0.75 + 0.45 * speedK) + seedX * 12.0) * (12.0 + 8.0 * speedK)
        let px = baseX + wander - anim.wind * 20.0 * (yMoved / spanH)

        // Smoothly fade foreground particles around Firefly's face (zero sudden pop!)
        var faceClear = 1.0
        if foreground {
            let pdx = (px - 470.0) / 62.0
            let pdy = (py - 232.0) / 66.0
            faceClear = dClamp((pdx * pdx + pdy * pdy - 0.85) / 0.65, 0.0, 1.0)
        }

        let fadeBottom = dClamp((478.0 - py) / 42.0, 0.0, 1.0)
        let fadeTop = dClamp((py - 4.0) / 38.0, 0.0, 1.0)
        let twinkle = 0.62 + 0.38 * dSin(anim.animTime * (1.6 + speedK * 1.2) + toDouble(i) * 1.7)
        let depthScale = foreground ? 1.0 : 0.72
        let alpha = fadeBottom * fadeTop * faceClear * twinkle * (0.48 + 0.40 * anim.combustion) * depthScale
        if alpha < 0.02 {
            continue
        }

        let coreR = (1.5 + 1.8 * hashUnit(i, 61)) * (foreground ? 1.05 : 0.85)
        let col: DashColor
        if i % 5 == 0 {
            col = mixColor(pal.emerald, pal.flame, flameMix)
        } else if i % 3 == 0 {
            col = pal.gold
        } else {
            col = pal.emerald
        }

        canvas.drawRadialGlow(
            cx: px, cy: py, radius: coreR * (4.0 + 1.5 * anim.combustion),
            innerColor: withAlpha(col, alpha * 0.68),
            outerColor: withAlpha(col, 0.0)
        )

        if frac > 0.18 {
            let tailLen = (5.0 + 22.0 * frac) * speedK
            canvas.drawLine(
                x1: px, y1: py,
                x2: px + tailLen * 0.50, y2: py + tailLen * 0.82,
                color: withAlpha(col, alpha * 0.46),
                width: coreR * 0.95,
                cap: DashLineCap.round
            )
        }
        canvas.fillCircle(cx: px, cy: py, radius: coreR, color: withAlpha(pal.white, dMin(1.0, alpha * 1.25)))
    }
}

private func drawFireflyHeader(
    canvas: DashCanvas,
    s: TelemetrySnapshot,
    anim: FireflyAnimSample,
    frac: Double,
    pal: FireflyPalette
) {
    // Official Honkai: Star Rail — Firefly PV Ver. Logo (top-left pocket, strictly y: 48..132!)
    let logoW = 151.0
    let logoH = 84.0
    let logoCx = 88.0
    let logoCy = 90.0
    let auraBreath = 0.5 + 0.5 * dSin(anim.broochPhase * 0.7)

    canvas.drawRadialGlow(
        cx: logoCx + 4.0, cy: logoCy + 2.0, radius: 72.0 + 10.0 * anim.combustion,
        innerColor: withAlpha(mixColor(pal.emerald, pal.gold, 0.35 + 0.35 * anim.combustion), 0.14 + 0.14 * anim.combustion + 0.04 * auraBreath),
        outerColor: rgba(0.0, 0.0, 0.0, 0.0)
    )
    canvas.drawImage(
        name: "firefly_hsr_logo",
        cx: logoCx, cy: logoCy, width: logoW, height: logoH,
        anchorX: 0.5, anchorY: 0.5, rotationDeg: 0.0,
        scaleX: 1.0, scaleY: 1.0, alpha: 0.98, additive: false
    )

    // Frameless Live Telemetry Source Indicator (x: 484..606, y: 54..78 — zero bordered pill per Spec v3.2)
    let info = sourceIndicator(s: s, darkStyle: true)
    let srcChip = DashRect(x: 484.0, y: 54.0, width: 122.0, height: 24.0)
    let chipPath = DashPath()
    chipPath.addRoundedRect(srcChip, 12.0)
    canvas.fillPath(path: chipPath, color: rgba(7.0, 18.0, 22.0, 0.78))
    canvas.drawRadialGlow(
        cx: srcChip.minX + 13.0, cy: srcChip.midY, radius: 8.5,
        innerColor: withAlpha(info.color, 0.82), outerColor: withAlpha(info.color, 0.0)
    )
    canvas.fillCircle(cx: srcChip.minX + 13.0, cy: srcChip.midY, radius: 3.4, color: info.color)
    canvas.drawText(
        text: info.label, x: srcChip.minX + 23.0, y: srcChip.midY,
        size: 12.0, weight: DashFontWeight.bold, color: pal.white,
        align: DashTextAlign.left, monoDigits: true
    )
}

private func drawFireflySpeedReactor(
    canvas: DashCanvas,
    cx: Double,
    cy: Double,
    s: TelemetrySnapshot,
    frac: Double,
    maxScale: Double,
    meters: Double,
    pulse: Double,
    power: PowerReading,
    anim: FireflyAnimSample,
    hasBLEMode: Bool,
    pal: FireflyPalette
) {
    let ringR = 134.0
    let startDeg = 132.0
    let sweep = 276.0

    // High-contrast obsidian-emerald reactor backplate so L1 speed pops in bright sunlight!
    canvas.drawRadialGradient(
        cx: cx, cy: cy, radius: 162.0,
        colors: [
            rgba(5.0, 15.0, 19.0, 0.94),
            rgba(6.0, 18.0, 22.0, 0.82),
            rgba(6.0, 18.0, 22.0, 0.0)
        ],
        locations: [0.0, 0.76, 1.0]
    )

    // Outer mecha HUD bracket arc
    canvas.drawArc(
        cx: cx, cy: cy, radius: 150.0,
        startDeg: startDeg, endDeg: startDeg + sweep,
        color: withAlpha(pal.emerald, 0.24), lineWidth: 1.8, cap: DashLineCap.round
    )
    let brackets: [Double] = [132.0, 224.0, 316.0, 408.0]
    for bDeg in brackets {
        canvas.drawArc(
            cx: cx, cy: cy, radius: 150.0,
            startDeg: bDeg - 4.5, endDeg: bDeg + 4.5,
            color: withAlpha(pal.mint, 0.88), lineWidth: 3.2, cap: DashLineCap.butt
        )
    }

    // 48-segment bioluminescent speed ring with smooth sub-segment frontier interpolation!
    let segments = 48
    let segSpan = sweep / toDouble(segments)
    let exactLit = frac * toDouble(segments)
    let fullLit = floorInt(exactLit)
    let partial = exactLit - toDouble(fullLit)

    for i in 0..<segments {
        let a0 = startDeg + toDouble(i) * segSpan + 0.85
        let a1 = startDeg + toDouble(i + 1) * segSpan - 0.85
        let t = toDouble(i + 1) / toDouble(segments)
        let col = fireflySpeedColor(t, pal: pal)

        if i < fullLit {
            let headBoost = toDouble(iMax(0, 5 - (fullLit - 1 - i))) / 5.0
            canvas.drawArc(
                cx: cx, cy: cy, radius: ringR,
                startDeg: a0, endDeg: a1,
                color: withAlpha(col, 0.18 + 0.16 * headBoost),
                lineWidth: 28.0, cap: DashLineCap.butt
            )
            canvas.drawArc(
                cx: cx, cy: cy, radius: ringR,
                startDeg: a0, endDeg: a1,
                color: lightenColor(col, headBoost * 0.45),
                lineWidth: 16.0, cap: DashLineCap.butt
            )
        } else if i == fullLit && partial > 0.02 {
            // Smooth fractional leading cell (zero discrete staircase jitter!)
            canvas.drawArc(
                cx: cx, cy: cy, radius: ringR,
                startDeg: a0, endDeg: a1,
                color: rgba(255.0, 255.0, 255.0, 0.07),
                lineWidth: 16.0, cap: DashLineCap.butt
            )
            canvas.drawArc(
                cx: cx, cy: cy, radius: ringR,
                startDeg: a0, endDeg: a1,
                color: withAlpha(lightenColor(col, 0.35), partial),
                lineWidth: 16.0, cap: DashLineCap.butt
            )
        } else {
            let isRedSeg = t > 0.875
            canvas.drawArc(
                cx: cx, cy: cy, radius: ringR,
                startDeg: a0, endDeg: a1,
                color: isRedSeg ? withAlpha(pal.crimson, 0.22) : rgba(255.0, 255.0, 255.0, 0.075),
                lineWidth: 16.0, cap: DashLineCap.butt
            )
        }
    }

    // Continuous floating-point luminous comet head
    if s.speedKmh > 0.25 {
        let tipRad = (startDeg + frac * sweep) * DASH_PI / 180.0
        let tx = cx + dCos(tipRad) * ringR
        let ty = cy + dSin(tipRad) * ringR
        let tipCol = fireflySpeedColor(frac, pal: pal)
        canvas.drawRadialGlow(cx: tx, cy: ty, radius: 28.0, innerColor: withAlpha(tipCol, 0.88), outerColor: withAlpha(tipCol, 0.0))
        canvas.fillCircle(cx: tx, cy: ty, radius: 6.0, color: pal.white)
    }

    // Major ticks & crisp speed numerals
    let maxInt = toInt(maxScale)
    let stepVal = maxInt == 25 ? 5 : (maxInt > 85 ? 20 : 10)
    var v = 0
    while v <= maxInt {
        let t = toDouble(v) / toDouble(iMax(1, maxInt))
        let rad = (startDeg + t * sweep) * DASH_PI / 180.0
        let lit = toDouble(v) <= s.speedKmh + 0.5
        canvas.drawLine(
            x1: cx + dCos(rad) * 122.0, y1: cy + dSin(rad) * 122.0,
            x2: cx + dCos(rad) * 112.0, y2: cy + dSin(rad) * 112.0,
            color: lit ? pal.white : withAlpha(pal.muted, 0.45),
            width: 2.2
        )
        let lr = 100.0
        canvas.drawText(
            text: "\(v)",
            x: cx + dCos(rad) * lr, y: cy + dSin(rad) * lr,
            size: 12.5, weight: DashFontWeight.bold,
            color: lit ? pal.white : withAlpha(pal.muted, 0.72),
            align: DashTextAlign.center, monoDigits: true
        )
        v += stepVal
    }

    // Distance-driven rotating Glamoth turbine ring
    let spin = dRem(meters * 10.0, 360.0)
    for k in 0..<12 {
        let a = toDouble(k) * 30.0 + spin
        let segCol = anim.combustion > 0.45
            ? withAlpha(mixColor(pal.emerald, pal.gold, anim.combustion), 0.36 + 0.40 * anim.combustion)
            : withAlpha(pal.emerald, 0.34)
        canvas.drawArc(
            cx: cx, cy: cy, radius: 87.0,
            startDeg: a, endDeg: a + 12.0,
            color: segCol, lineWidth: 2.6 + 1.4 * anim.combustion, cap: DashLineCap.butt
        )
    }

    // Inner Adrenaline Power Ring (BLE mode) OR Dual-Sided G-Force Arc (GPS-only mode)
    if hasBLEMode {
        drawPowerArc(
            canvas: canvas, cx: cx, cy: cy, radius: 77.0, lineWidth: 7.5,
            startDeg: 132.0, regenSweep: 28.0, outputSweep: 248.0, segments: 28, reading: power, dark: true
        )
    } else {
        // GPS-only inner G-force symmetric arc along bottom/sides
        canvas.drawArc(
            cx: cx, cy: cy, radius: 77.0,
            startDeg: 145.0, endDeg: 395.0,
            color: rgba(255.0, 255.0, 255.0, 0.08), lineWidth: 6.5, cap: DashLineCap.round
        )
        let gNorm = dClamp(s.longitudinalG, -1.0, 1.0)
        if dAbs(gNorm) > 0.03 {
            let gSpan = dAbs(gNorm) * 115.0
            let gCol = gNorm >= 0.0 ? pal.emerald : pal.crimson
            if gNorm >= 0.0 {
                canvas.drawArc(
                    cx: cx, cy: cy, radius: 77.0,
                    startDeg: 270.0, endDeg: 270.0 + gSpan,
                    color: gCol, lineWidth: 7.5, cap: DashLineCap.round
                )
            } else {
                canvas.drawArc(
                    cx: cx, cy: cy, radius: 77.0,
                    startDeg: 270.0 - gSpan, endDeg: 270.0,
                    color: gCol, lineWidth: 7.5, cap: DashLineCap.round
                )
            }
        }
    }

    // L1 HERO SPEED DIGITS (114pt / 92pt for 3-digit — crystal clear at 60cm on 5-inch TFT!)
    let speedText = "\(iMax(0, roundInt(s.speedKmh)))"
    let digitSize = speedText.count >= 3 ? 90.0 : 114.0
    let glowCol = fireflySpeedColor(frac, pal: pal)
    canvas.drawGradientText(
        text: speedText, x: cx - 2.0, y: cy - 10.0, size: digitSize,
        colors: [
            rgba(255.0, 255.0, 255.0),
            rgba(222.0, 255.0, 246.0),
            lightenColor(glowCol, 0.30)
        ],
        glowColor: withAlpha(glowCol, 0.72 + 0.24 * pulse),
        skew: 0.13, align: DashTextAlign.center, kern: 0.0, horizontal: false
    )
    canvas.drawText(
        text: "KM/H", x: cx, y: cy + 44.0,
        size: 13.5, weight: DashFontWeight.heavy, color: withAlpha(pal.mint, 0.90),
        align: DashTextAlign.center, monoDigits: false, glowColor: nil, skew: 0.0, kern: 3.6
    )

    // Bottom portal readout inside reactor: Realtime Power (BLE) <-> G-Force (GPS-only)
    if hasBLEMode {
        let parts = splitPowerValue(power.watts)
        let pAccent = powerAccent(power, dark: true)
        canvas.drawText(
            text: parts.value, x: cx + 4.0, y: cy + 82.0,
            size: 24.0 + 5.0 * power.outputFrac, weight: DashFontWeight.heavy,
            color: power.isRegen ? powerRegenColor(dark: true) : pal.white,
            align: DashTextAlign.right, monoDigits: true,
            glowColor: power.isOutput ? withAlpha(pAccent, 0.35 + 0.50 * power.outputFrac) : nil
        )
        canvas.drawText(
            text: parts.unit, x: cx + 10.0, y: cy + 85.0,
            size: 13.5, weight: DashFontWeight.heavy, color: pAccent, align: DashTextAlign.left
        )
        let pTag = power.level == PowerLevel.max ? "完全燃烧" : (power.level == PowerLevel.unavailable ? "功率" : power.level.tag)
        let tagCol = (power.level == PowerLevel.idle || power.level == PowerLevel.unavailable) ? pal.muted : pAccent
        canvas.drawText(
            text: pTag, x: cx, y: cy + 106.0,
            size: 12.5, weight: DashFontWeight.heavy, color: tagCol,
            align: DashTextAlign.center,
            glowColor: power.level == PowerLevel.max ? withAlpha(pAccent, 0.5 + 0.45 * power.flash) : nil
        )
    } else {
        let absG = dAbs(s.longitudinalG)
        let gStr = absG < 0.03 ? "0.00" : fmtSigned2(s.longitudinalG)
        let gCol = absG < 0.05 ? pal.muted : (s.longitudinalG >= 0.0 ? pal.emerald : pal.crimson)
        canvas.drawText(
            text: gStr, x: cx + 12.0, y: cy + 84.0,
            size: 20.5, weight: DashFontWeight.heavy, color: pal.white,
            align: DashTextAlign.right, monoDigits: true,
            glowColor: absG > 0.2 ? withAlpha(gCol, 0.45) : nil
        )
        canvas.drawText(
            text: "G", x: cx + 17.0, y: cy + 86.0,
            size: 13.0, weight: DashFontWeight.heavy, color: gCol, align: DashTextAlign.left
        )
        let gTag = absG < 0.05 ? "惯导平稳" : (s.longitudinalG > 0.0 ? "加速推力" : "制动力度")
        canvas.drawText(
            text: gTag, x: cx, y: cy + 107.0,
            size: 12.5, weight: DashFontWeight.bold, color: gCol, align: DashTextAlign.center
        )
    }
}

private func drawFireflyRightPod(
    canvas: DashCanvas,
    rect: DashRect,
    s: TelemetrySnapshot,
    maxScale: Double,
    anim: FireflyAnimSample,
    hasBLEMode: Bool,
    ctx: DashThemeContext,
    dashPal: DashThemePalette,
    pal: FireflyPalette
) {
    // Chamfered SAM telemetry card strictly below Ninebot right box (y: 274..402)
    let cut = 12.0
    let shape = DashPath()
    shape.moveTo(rect.minX + cut, rect.minY)
    shape.lineTo(rect.maxX, rect.minY)
    shape.lineTo(rect.maxX, rect.maxY - cut)
    shape.lineTo(rect.maxX - cut, rect.maxY)
    shape.lineTo(rect.minX, rect.maxY)
    shape.lineTo(rect.minX, rect.minY + cut)
    shape.close()

    canvas.fillPath(path: shape, color: pal.panelFill)
    canvas.save()
    canvas.clipStrokedPath(path: shape, lineWidth: 1.8)
    canvas.fillLinearGradient(
        rect: rect.insetBy(dx: -2.0, dy: -2.0),
        x1: rect.minX, y1: rect.minY, x2: rect.maxX, y2: rect.maxY,
        colors: [withAlpha(pal.emerald, 0.85), withAlpha(pal.gold, 0.55), withAlpha(pal.emerald, 0.72)]
    )
    canvas.restore()

    // Top half: Unified abstracted battery (NEVER falls back to phone battery) + mandatory live voltage
    let bat = resolveBatteryPresentation(s: s)
    let pct = bat.percent

    let batCol: DashColor
    if let p = pct {
        if p <= 20 {
            batCol = pal.crimson
        } else if p <= 45 {
            batCol = pal.gold
        } else {
            batCol = pal.emerald
        }
    } else if bat.voltageText != nil {
        batCol = pal.mint
    } else {
        batCol = pal.muted
    }

    if ctx.fx.navMix > 0.02 {
        // Compact header strip keeps battery % + live voltage always visible during active navigation
        canvas.drawText(
            text: bat.percentText, x: rect.minX + 14.0, y: rect.minY + 15.0,
            size: 14.5, weight: DashFontWeight.heavy, color: pct != nil ? batCol : pal.muted,
            align: DashTextAlign.left, monoDigits: true
        )
        let navRightText = bat.voltageText ?? (s.vehicleRangeKm != nil ? "\(fmt0(s.vehicleRangeKm ?? 0.0)) km" : "--")
        canvas.drawText(
            text: navRightText, x: rect.maxX - 14.0, y: rect.minY + 15.0,
            size: 14.0, weight: DashFontWeight.heavy, color: pal.mint,
            align: DashTextAlign.right, monoDigits: true
        )
        canvas.drawLine(
            x1: rect.minX + 12.0, y1: rect.minY + 26.0,
            x2: rect.maxX - 12.0, y2: rect.minY + 26.0,
            color: withAlpha(pal.emerald, 0.25), width: 1.0
        )
        let navSlot = SlotPlacement(
            rect: DashRect(x: rect.minX + 6.0, y: rect.minY + 29.0, width: rect.width - 12.0, height: rect.height - 35.0),
            alpha: ctx.fx.navMix,
            scale: 1.0
        )
        drawNavViewportWidget(
            canvas: canvas,
            slot: navSlot,
            slideOffsetX: 0.0,
            ctx: ctx,
            pal: dashPal,
            frameStyle: NavFrameStyle.seamlessVignette
        )
        return
    }

    canvas.drawText(
        text: bat.tag, x: rect.minX + 14.0, y: rect.minY + 18.0,
        size: 12.5, weight: DashFontWeight.bold, color: pal.muted, align: DashTextAlign.left
    )
    let pctSize = bat.percentText.count >= 5 ? 19.5 : 22.0
    canvas.drawText(
        text: bat.percentText, x: rect.minX + 14.0, y: rect.minY + 41.0,
        size: pctSize, weight: DashFontWeight.heavy, color: pct != nil ? pal.white : pal.muted,
        align: DashTextAlign.left, monoDigits: true
    )

    // Right side of top half: Live Voltage (highest priority whenever available) -> Range (BLE) -> Altitude (GPS)
    let auxLabel: String
    let auxVal: String
    let auxCol: DashColor
    if let vt = bat.voltageText {
        auxLabel = "电压"
        auxVal = vt
        auxCol = pal.mint
    } else if hasBLEMode {
        auxLabel = "续航"
        if let rng = s.vehicleRangeKm {
            auxVal = "\(fmt0(rng)) km"
            auxCol = pal.mint
        } else {
            auxVal = "-- km"
            auxCol = pal.muted
        }
    } else {
        auxLabel = "海拔"
        auxVal = "\(fmt0(s.altitudeMeters)) m"
        auxCol = pal.gold
    }
    canvas.drawText(
        text: auxLabel, x: rect.maxX - 14.0, y: rect.minY + 18.0,
        size: 12.5, weight: DashFontWeight.bold, color: pal.muted, align: DashTextAlign.right
    )
    canvas.drawText(
        text: auxVal, x: rect.maxX - 14.0, y: rect.minY + 41.0,
        size: 20.0, weight: DashFontWeight.heavy, color: auxCol,
        align: DashTextAlign.right, monoDigits: true
    )

    // Smooth segmented energy cell bar
    let barY = rect.minY + 57.0
    let barX = rect.minX + 14.0
    let barW = rect.width - 28.0
    let segs = 10
    let gap = 3.0
    let cellW = (barW - gap * toDouble(segs - 1)) / toDouble(segs)
    let exactCells = pct == nil ? 0.0 : anim.batSmooth * toDouble(segs)
    for i in 0..<segs {
        let cx = barX + toDouble(i) * (cellW + gap)
        let r = DashRect(x: cx, y: barY, width: cellW, height: 7.5)
        let fillFrac = dClamp(exactCells - toDouble(i), 0.0, 1.0)
        if fillFrac > 0.05 {
            canvas.fillRect(rect: r, color: withAlpha(batCol, 0.25 + 0.75 * fillFrac))
        } else {
            canvas.fillRect(rect: r, color: rgba(255.0, 255.0, 255.0, 0.09))
        }
    }

    // Bottom half: Glowing real-time Speed Sparkline
    let chart = DashRect(x: rect.minX + 14.0, y: rect.minY + 74.0, width: rect.width - 28.0, height: rect.height - 84.0)
    let samples: [Double] = s.speedHistory.isEmpty ? [0.0, s.speedKmh] : s.speedHistory
    let peak = dMax(maxScale, listMaxDouble(samples, 0.0) * 1.05)
    let n = iMax(2, samples.count)

    var pts: [DashPoint] = []
    for idx in 0..<samples.count {
        let px = chart.minX + chart.width * toDouble(idx) / toDouble(n - 1)
        let py = chart.maxY - dClamp(samples[idx] / peak, 0.0, 1.0) * chart.height
        pts.append(DashPoint(x: px, y: py))
    }

    // Dashed average speed guide
    let avgY = chart.maxY - dClamp(s.avgSpeedKmh / peak, 0.0, 1.0) * chart.height
    let guide = DashPath()
    guide.moveTo(chart.minX, avgY)
    guide.lineTo(chart.maxX, avgY)
    canvas.strokePath(
        path: guide, color: withAlpha(pal.mint, 0.28),
        lineWidth: 1.4, cap: DashLineCap.butt, join: DashLineJoin.miter, dash: [4.0, 4.0]
    )

    guard pts.count >= 2 else { return }
    let line = DashPath()
    line.moveTo(pts[0].x, pts[0].y)
    for i in 1..<pts.count {
        let mx = (pts[i - 1].x + pts[i].x) * 0.5
        let my = (pts[i - 1].y + pts[i].y) * 0.5
        line.quadTo(pts[i - 1].x, pts[i - 1].y, mx, my)
    }
    let lastPt = pts[pts.count - 1]
    line.lineTo(lastPt.x, lastPt.y)

    let area = DashPath()
    area.addPath(line)
    area.lineTo(lastPt.x, chart.maxY)
    area.lineTo(pts[0].x, chart.maxY)
    area.close()

    canvas.save()
    canvas.clipPath(path: area, evenOdd: false)
    canvas.fillLinearGradient(
        rect: chart, x1: 0.0, y1: chart.minY, x2: 0.0, y2: chart.maxY,
        colors: [withAlpha(pal.emerald, 0.34), withAlpha(pal.emerald, 0.0)]
    )
    canvas.restore()

    canvas.strokePath(
        path: line, color: withAlpha(pal.emerald, 0.35),
        lineWidth: 6.0, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil
    )
    canvas.save()
    canvas.clipStrokedPath(path: line, lineWidth: 2.6, cap: DashLineCap.round, join: DashLineJoin.round)
    canvas.fillLinearGradient(
        rect: chart.insetBy(dx: -3.0, dy: -3.0),
        x1: chart.minX, y1: 0.0, x2: chart.maxX, y2: 0.0,
        colors: [pal.emerald, pal.gold]
    )
    canvas.restore()

    canvas.drawRadialGlow(
        cx: lastPt.x, cy: lastPt.y, radius: 11.0,
        innerColor: withAlpha(pal.gold, 0.90), outerColor: withAlpha(pal.gold, 0.0)
    )
    canvas.fillCircle(cx: lastPt.x, cy: lastPt.y, radius: 3.6, color: pal.white)
}

private func drawFireflyBottomDock(
    canvas: DashCanvas,
    s: TelemetrySnapshot,
    power: PowerReading,
    hasBLEMode: Bool,
    ctx: DashThemeContext,
    dashPal: DashThemePalette,
    pal: FireflyPalette
) {
    // Primary 4 trip metrics strictly inside x: 16..606 (always clear even if Ninebot cruise toast appears at x:616..844!)
    let mainRect = DashRect(x: 16.0, y: 414.0, width: 590.0, height: 52.0)
    let cut = 10.0
    let mainPath = DashPath()
    mainPath.moveTo(mainRect.minX + cut, mainRect.minY)
    mainPath.lineTo(mainRect.maxX, mainRect.minY)
    mainPath.lineTo(mainRect.maxX - cut, mainRect.maxY)
    mainPath.lineTo(mainRect.minX, mainRect.maxY)
    mainPath.close()

    canvas.fillPath(path: mainPath, color: pal.panelFill)
    canvas.strokePath(path: mainPath, color: pal.panelStroke, lineWidth: 1.6)

    // Luminous emerald-gold top highlight line across dock
    canvas.fillLinearGradient(
        rect: DashRect(x: mainRect.minX + cut, y: mainRect.minY, width: mainRect.width - cut, height: 2.2),
        x1: mainRect.minX, y1: 0.0, x2: mainRect.maxX, y2: 0.0,
        colors: [pal.emerald, pal.gold, withAlpha(pal.emerald, 0.45)]
    )

    let tripKm = s.displayedTripDistanceKm
    let tripStr = tripKm >= 100.0 ? fmt1(tripKm) : fmt2(tripKm)
    let cells: [FireflyDockCell] = [
        FireflyDockCell(label: "里程", value: tripStr, unit: "km", color: pal.white),
        FireflyDockCell(label: "计时", value: s.formattedDuration, unit: "", color: pal.mint),
        FireflyDockCell(label: "极速", value: fmt1(s.maxSpeedKmh), unit: "km/h", color: pal.gold),
        FireflyDockCell(label: "均速", value: fmt1(s.avgSpeedKmh), unit: "km/h", color: pal.emerald)
    ]

    let cellW = (mainRect.width - 28.0) / 4.0
    for i in 0..<cells.count {
        let cell = cells[i]
        let cx0 = mainRect.minX + 18.0 + toDouble(i) * cellW
        canvas.drawText(
            text: cell.label, x: cx0, y: mainRect.minY + 14.0,
            size: 12.0, weight: DashFontWeight.bold, color: pal.muted, align: DashTextAlign.left
        )
        canvas.drawText(
            text: cell.value, x: cx0, y: mainRect.minY + 35.5,
            size: 21.0, weight: DashFontWeight.heavy, color: cell.color,
            align: DashTextAlign.left, monoDigits: true
        )
        if !cell.unit.isEmpty {
            canvas.drawText(
                text: cell.unit, x: cx0 + cellW - 18.0, y: mainRect.minY + 14.0,
                size: 11.5, weight: DashFontWeight.bold, color: withAlpha(pal.muted, 0.78), align: DashTextAlign.right
            )
        }
        if i > 0 {
            canvas.drawLine(
                x1: cx0 - 9.0, y1: mainRect.minY + 11.0,
                x2: cx0 - 9.0, y2: mainRect.maxY - 11.0,
                color: withAlpha(pal.emerald, 0.18), width: 1.5
            )
        }
    }

    // Secondary right pod (x: 616..834, y: 414..466): Peak Power/Regen (BLE) or Compass/G (GPS)
    let subRect = DashRect(x: 616.0, y: 414.0, width: 218.0, height: 52.0)
    let subPath = DashPath()
    subPath.moveTo(subRect.minX + cut, subRect.minY)
    subPath.lineTo(subRect.maxX, subRect.minY)
    subPath.lineTo(subRect.maxX - cut, subRect.maxY)
    subPath.lineTo(subRect.minX, subRect.maxY)
    subPath.close()

    canvas.fillPath(path: subPath, color: pal.panelFill)
    canvas.strokePath(path: subPath, color: pal.panelStroke, lineWidth: 1.6)

    if ctx.fx.tireMix > 0.02 {
        drawTirePressureWidget(
            canvas: canvas,
            rect: subRect.insetBy(dx: 12.0, dy: 5.0),
            ctx: ctx,
            pal: dashPal,
            showFrame: false
        )
    } else if hasBLEMode {
        let peakStr = s.peakPowerWatts > 10.0 ? formatPowerCompact(s.peakPowerWatts) : "--"
        let regenStr = s.peakRegenWatts < -10.0 ? formatPowerCompact(s.peakRegenWatts) : "--"
        canvas.drawText(
            text: "峰值输出", x: subRect.minX + 18.0, y: subRect.minY + 14.0,
            size: 12.0, weight: DashFontWeight.bold, color: pal.muted, align: DashTextAlign.left
        )
        canvas.drawText(
            text: peakStr, x: subRect.minX + 18.0, y: subRect.minY + 35.5,
            size: 19.5, weight: DashFontWeight.heavy, color: pal.flame,
            align: DashTextAlign.left, monoDigits: true
        )
        canvas.drawLine(
            x1: subRect.midX + 6.0, y1: subRect.minY + 11.0,
            x2: subRect.midX + 6.0, y2: subRect.maxY - 11.0,
            color: withAlpha(pal.emerald, 0.18), width: 1.5
        )
        canvas.drawText(
            text: "最大回收", x: subRect.maxX - 18.0, y: subRect.minY + 14.0,
            size: 12.0, weight: DashFontWeight.bold, color: pal.muted, align: DashTextAlign.right
        )
        canvas.drawText(
            text: regenStr, x: subRect.maxX - 18.0, y: subRect.minY + 35.5,
            size: 18.5, weight: DashFontWeight.heavy, color: powerRegenColor(dark: true),
            align: DashTextAlign.right, monoDigits: true
        )
    } else {
        canvas.drawText(
            text: "航向", x: subRect.minX + 18.0, y: subRect.minY + 14.0,
            size: 12.0, weight: DashFontWeight.bold, color: pal.muted, align: DashTextAlign.left
        )
        canvas.drawText(
            text: "\(s.compassLabel) \(fmtDeg3(s.headingDegrees))°", x: subRect.minX + 18.0, y: subRect.minY + 35.5,
            size: 19.5, weight: DashFontWeight.heavy, color: pal.mint,
            align: DashTextAlign.left, monoDigits: true
        )
        let gStr = dAbs(s.longitudinalG) < 0.03 ? "0.00G" : "\(fmtSigned2(s.longitudinalG))G"
        canvas.drawText(
            text: "纵G", x: subRect.maxX - 18.0, y: subRect.minY + 14.0,
            size: 12.0, weight: DashFontWeight.bold, color: pal.muted, align: DashTextAlign.right
        )
        canvas.drawText(
            text: gStr, x: subRect.maxX - 18.0, y: subRect.minY + 35.5,
            size: 18.0, weight: DashFontWeight.heavy,
            color: s.longitudinalG >= 0.0 ? pal.emerald : pal.crimson,
            align: DashTextAlign.right, monoDigits: true
        )
    }
}

private func fireflySpeedColor(_ t: Double, pal: FireflyPalette) -> DashColor {
    let stops: [ColorStop] = [
        ColorStop(pos: 0.00, r: pal.emerald.r, g: pal.emerald.g, b: pal.emerald.b),
        ColorStop(pos: 0.48, r: pal.mint.r, g: pal.mint.g, b: pal.mint.b),
        ColorStop(pos: 0.72, r: pal.gold.r, g: pal.gold.g, b: pal.gold.b),
        ColorStop(pos: 0.88, r: pal.flame.r, g: pal.flame.g, b: pal.flame.b),
        ColorStop(pos: 1.00, r: pal.crimson.r, g: pal.crimson.g, b: pal.crimson.b)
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
    return pal.crimson
}
