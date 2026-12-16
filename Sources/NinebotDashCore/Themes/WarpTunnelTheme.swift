// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// @ninebot-theme
// id: warp
// swiftCase: warpTunnel
// kotlinCase: WARP_TUNNEL
// tier: official
// order: 100
// name: 曲速穿梭
// shortTag: 动态科幻穿梭
// subtitle: 动态3D曲速隧道 · 随速星流穿梭 · 等离子能量翼
// description: 动态科幻穿梭风格：内置 3D 透视八角曲速隧道、56 道随速拉长星流光束、跑道脉冲与转向视差，居中大车速配双侧瞄准弧与宽幅等离子功率/G 值推进带，静止待机时亦保持柔顺动态漂移。
// author: @Fancy
// authorUrl: https://github.com/zyfzsi
// appearance: dark
// brands: all
// screens: all
// tags: scifi
// entry: drawWarpTunnelTheme
// reactive: true
// navigation: true
// mapBackdrop: true
// continuousDynamic: true

// MARK: - Theme 10: WARP TUNNEL 曲速穿梭 (Spec v3.1 Reactive & Multi-Vehicle Source)
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.

public final class WarpTunnelFXState {
    public var lastStamp: Double = -1.0
    public var warpPhase: Double = 0.0
    public var starPhase: Double = 0.0
    public var railPulsePhase: Double = 0.0
    public var lastHeading: Double = -1.0
    public var rollOffset: Double = 0.0
    public var powerMix: Double = 1.0
    public var speedFrac: Double = 0.0
    public var powerOutFill: Double = 0.0
    public var powerRegFill: Double = 0.0
    public var powerHoldFill: Double = 0.0
    public var scaleKW: Double = 0.5
    public var redlineGlow: Double = 0.0
    public var warpSurge: Double = 0.0
    public var batFill: Double = 0.0
    public var peakAbsG: Double = 0.0

    public init() {}
}

public struct WarpPalette: Equatable, Sendable {
    public let cyan: DashColor
    public let cobalt: DashColor
    public let violet: DashColor
    public let crimson: DashColor
    public let amber: DashColor
    public let emerald: DashColor
    public let starWhite: DashColor
    public let iceLabel: DashColor
}

public func updateWarpTunnelFX(
    fx: WarpTunnelFXState,
    s: TelemetrySnapshot,
    reading: PowerReading,
    bat: BatteryPresentation
) {
    let now = snapshotClockSec(s)
    let dt = (fx.lastStamp > 0.0 && now > fx.lastStamp) ? (now - fx.lastStamp) : -1.0
    let snap = (dt <= 0.0 || dt > 2.0)

    let hasPower = (s.vehiclePowerWatts != nil)
    let targetPowerMix = hasPower ? 1.0 : 0.0

    let maxScale = dMax(25.0, s.maxScaleKmh)
    let speed = dMax(0.0, s.speedKmh)
    let targetSpeedFrac = dClamp(speed / maxScale, 0.0, 1.0)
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
    } else if speed < 0.5 && s.tripDistanceKm < 0.01 {
        fx.peakAbsG = 0.0
    }

    let gPeakFrac = fx.peakAbsG > gDeadzone ? dClamp((fx.peakAbsG - gDeadzone) / gSpan, 0.0, 1.0) : 0.0

    let targetOut = hasPower ? reading.outputFrac : gPos
    let targetReg = hasPower ? reading.regenFrac : gNeg
    let targetHold = hasPower ? reading.holdFrac : gPeakFrac

    let speedHeat = dClamp((targetSpeedFrac - 0.76) / 0.24, 0.0, 1.0)
    let powerHeat = dClamp((targetOut - 0.72) / 0.28, 0.0, 1.0)
    let targetRedline = dMax(speedHeat, powerHeat)
    let targetSurge = dClamp(targetSpeedFrac * 0.72 + targetOut * 0.42 - targetReg * 0.22, 0.0, 1.0)

    let targetBat: Double
    if let pct = bat.percent {
        targetBat = dClamp(toDouble(pct) / 100.0, 0.0, 1.0)
    } else {
        if let volt = bat.voltageVolts {
            let nom = toDouble(s.batteryNominalVoltage ?? 72)
            let lo = nom * 0.88
            let hi = nom * 1.14
            targetBat = dClamp((volt - lo) / dMax(1.0, hi - lo), 0.0, 1.0)
        } else {
            targetBat = 0.0
        }
    }

    let headingNorm = dRem(dRem(s.headingDegrees, 360.0) + 360.0, 360.0)

    if snap {
        fx.powerMix = targetPowerMix
        fx.speedFrac = targetSpeedFrac
        fx.powerOutFill = targetOut
        fx.powerRegFill = targetReg
        fx.powerHoldFill = targetHold
        fx.scaleKW = targetScaleKW
        fx.redlineGlow = targetRedline
        fx.warpSurge = targetSurge
        fx.batFill = targetBat
        let seed = dAbs(s.tripDistanceKm * 3.17 + speed * 0.037 + dAbs(now) * 0.07)
        fx.warpPhase = dRem(seed, 1.0)
        fx.starPhase = dRem(seed * 1.43 + 0.27, 1.0)
        fx.railPulsePhase = dRem(seed * 1.85 + 0.51, 1.0)
        fx.rollOffset = 0.0
        fx.lastHeading = headingNorm
    } else {
        let aMode = 1.0 - dExp(-dt / 0.18)
        fx.powerMix += (targetPowerMix - fx.powerMix) * aMode

        let aSpeed = 1.0 - dExp(-dt / 0.055)
        fx.speedFrac += (targetSpeedFrac - fx.speedFrac) * aSpeed

        let outTau = targetOut >= fx.powerOutFill ? 0.045 : 0.15
        let aOut = 1.0 - dExp(-dt / outTau)
        fx.powerOutFill += (targetOut - fx.powerOutFill) * aOut

        let regTau = targetReg >= fx.powerRegFill ? 0.05 : 0.16
        let aReg = 1.0 - dExp(-dt / regTau)
        fx.powerRegFill += (targetReg - fx.powerRegFill) * aReg

        let holdTau = targetHold >= fx.powerHoldFill ? 0.035 : 0.18
        let aHold = 1.0 - dExp(-dt / holdTau)
        fx.powerHoldFill += (targetHold - fx.powerHoldFill) * aHold

        let aScale = 1.0 - dExp(-dt / 0.25)
        fx.scaleKW += (targetScaleKW - fx.scaleKW) * aScale

        let redTau = targetRedline >= fx.redlineGlow ? 0.09 : 0.22
        let aRed = 1.0 - dExp(-dt / redTau)
        fx.redlineGlow += (targetRedline - fx.redlineGlow) * aRed

        let surgeTau = targetSurge >= fx.warpSurge ? 0.07 : 0.18
        let aSurge = 1.0 - dExp(-dt / surgeTau)
        fx.warpSurge += (targetSurge - fx.warpSurge) * aSurge

        let aBat = 1.0 - dExp(-dt / 0.28)
        fx.batFill += (targetBat - fx.batFill) * aBat

        let speedCurve = fx.speedFrac * (0.45 + 0.55 * fx.speedFrac)
        let gateRate = 0.20 + 1.95 * speedCurve + 1.00 * fx.powerOutFill - 0.10 * fx.powerRegFill
        let clampedGateRate = dMax(0.12, gateRate)
        fx.warpPhase = dRem(fx.warpPhase + clampedGateRate * dt, 1.0)
        fx.starPhase = dRem(fx.starPhase + clampedGateRate * 1.55 * dt, 1.0)
        fx.railPulsePhase = dRem(fx.railPulsePhase + clampedGateRate * 1.30 * dt, 1.0)

        if fx.lastHeading >= 0.0 && dt > 0.005 {
            var dHead = headingNorm - fx.lastHeading
            if dHead > 180.0 {
                dHead -= 360.0
            }
            if dHead < -180.0 {
                dHead += 360.0
            }
            let turnRate = dHead / dt
            let speedWeight = dClamp(speed / 25.0, 0.0, 1.0)
            let targetRoll = dClamp(-turnRate * 0.28 * speedWeight, -14.0, 14.0)
            let aRoll = 1.0 - dExp(-dt / 0.24)
            fx.rollOffset += (targetRoll - fx.rollOffset) * aRoll
        }
        fx.lastHeading = headingNorm
    }

    fx.lastStamp = now
}

private func makeWarpPalette() -> WarpPalette {
    return WarpPalette(
        cyan: rgba(0.0, 234.0, 255.0),
        cobalt: rgba(34.0, 134.0, 255.0),
        violet: rgba(138.0, 82.0, 255.0),
        crimson: rgba(255.0, 44.0, 96.0),
        amber: rgba(255.0, 194.0, 74.0),
        emerald: rgba(26.0, 240.0, 176.0),
        starWhite: rgba(244.0, 251.0, 255.0),
        iceLabel: rgba(158.0, 204.0, 236.0)
    )
}

private func makeWarpThemePalette(wp: WarpPalette) -> DashThemePalette {
    return DashThemePalette(
        isDark: true,
        bgPrimary: rgba(0.0, 0.0, 0.0),
        surfaceFill: rgba(4.0, 11.0, 24.0, 0.88),
        surfaceStroke: rgba(0.0, 234.0, 255.0, 0.44),
        trackFill: rgba(255.0, 255.0, 255.0, 0.10),
        textPrimary: wp.starWhite,
        textSecondary: rgba(204.0, 232.0, 252.0),
        textMuted: wp.iceLabel,
        accentPrimary: wp.cyan,
        accentSecondary: wp.cobalt,
        accentWarn: wp.amber,
        accentDanger: wp.crimson,
        accentRegen: wp.emerald
    )
}

private func warpHeatColor(_ t: Double, pal: WarpPalette, alpha: Double = 1.0) -> DashColor {
    let x = dClamp(t, 0.0, 1.0)
    let c: DashColor
    if x < 0.48 {
        c = mixColor(pal.cyan, pal.cobalt, x / 0.48)
    } else if x < 0.74 {
        c = mixColor(pal.cobalt, pal.violet, (x - 0.48) / 0.26)
    } else if x < 0.89 {
        c = mixColor(pal.violet, pal.crimson, (x - 0.74) / 0.15)
    } else {
        c = mixColor(pal.crimson, pal.amber, (x - 0.89) / 0.11 * 0.55)
    }
    return withAlpha(c, alpha)
}

private func warpReactiveAccent(fx: ReactiveThemeState, pal: WarpPalette) -> DashColor {
    let heatT = dClamp(fx.warpSurge * 0.62 + fx.redlineGlow * 0.46, 0.0, 1.0)
    let base = warpHeatColor(heatT, pal: pal)
    if fx.loadRegenFrac > 0.05 {
        return mixColor(base, pal.emerald, dClamp(fx.loadRegenFrac * 0.85, 0.0, 0.85))
    }
    return base
}

private func buildOctagonGatePath(cx: Double, cy: Double, rx: Double, ry: Double) -> DashPath {
    let chX = rx * 0.48
    let chY = ry * 0.44
    let p = DashPath()
    p.moveTo(cx - chX, cy - ry)
    p.lineTo(cx + chX, cy - ry)
    p.lineTo(cx + rx, cy - chY)
    p.lineTo(cx + rx, cy + chY)
    p.lineTo(cx + chX, cy + ry)
    p.lineTo(cx - chX, cy + ry)
    p.lineTo(cx - rx, cy + chY)
    p.lineTo(cx - rx, cy - chY)
    p.close()
    return p
}

public func drawWarpTunnelTheme(
    canvas: DashCanvas,
    powerFX: PowerFXState,
    reactiveFX: ReactiveThemeState,
    s: TelemetrySnapshot
) {
    let ctx = beginReactiveThemeFrame(
        themeKey: "warp",
        canvas: canvas,
        state: reactiveFX,
        powerFX: powerFX,
        s: s
    )
    let wp = makeWarpPalette()
    let pal = makeWarpThemePalette(wp: wp)
    let stage = resolveResponsiveStage(ctx: ctx, policy: UpperLayoutPolicy.expandHeroWhenNoNav)
    let sp = ctx.screen
    let m = ctx.metrics

    let idleBreath = 0.5 + 0.5 * dSin(ctx.now * 2.0 * DASH_PI * 0.55)
    let redPulse = 0.5 + 0.5 * dSin(ctx.now * 2.0 * DASH_PI * 1.9)

    // 1. Full-bleed outer backdrop
    canvas.fillRect(rect: DashRect(x: 0.0, y: 0.0, width: sp.width, height: sp.height), color: pal.bgPrimary)

    // Compute adaptive core & vanishing-point coordinates clear of all vehicle keepouts
    let hero = stage.upperHeroSlot.rect
    let arcR = dMax(50.0, dMin(hero.width * 0.36, hero.height * 0.60))
    let arcMargin = arcR + mWx(m, 16.0)
    let desiredCoreX = dLerp(stage.workRect.midX, hero.midX, stage.navMixEase)
    let coreCx = hero.width > arcMargin * 2.0
        ? dClamp(desiredCoreX, hero.minX + arcMargin, hero.maxX - arcMargin)
        : hero.midX
    let coreCy = hero.minY + hero.height * 0.58

    // 2. Full-Screen 3D Hyperspace Warp Tunnel Scene (Spec v3.3: dynamic FX expands across 0..sp.width x 0..sp.height, ignoring keepouts!)
    drawWarpTunnelScene(
        canvas: canvas,
        coreCx: coreCx,
        coreCy: coreCy,
        stage: stage,
        ctx: ctx,
        wp: wp,
        idleBreath: idleBreath,
        redPulse: redPulse
    )

    // Clip all HUD text, gauges, telemetry & navigation strictly outside native keepouts
    canvas.save()
    canvas.clipOutKeepouts()

    // 3. Pluggable OLED Navigation Viewport (seamless cyan HUD)
    drawNavViewportWidget(
        canvas: canvas,
        slot: stage.navSlot,
        slideOffsetX: stage.navSlideOffsetX,
        ctx: ctx,
        pal: pal,
        frameStyle: NavFrameStyle.seamlessVignette
    )

    // 4. Center Holographic Speed Core + Mandatory Current Time (`HH:mm`) Crown
    drawWarpSpeedCore(
        canvas: canvas,
        cx: coreCx,
        cy: coreCy,
        arcR: arcR,
        stage: stage,
        ctx: ctx,
        wp: wp,
        idleBreath: idleBreath,
        redPulse: redPulse
    )

    // 5. Unified Straight Plasma Thruster Bar (Motor Power `W` <-> Longitudinal G `±G`)
    drawWarpThrusterBar(
        canvas: canvas,
        stage: stage,
        ctx: ctx,
        wp: wp,
        redPulse: redPulse
    )

    // 6. Symmetrical Lower Holographic Telemetry Deck (with Priority Tire Pressure!)
    drawWarpTelemetryDeck(
        canvas: canvas,
        stage: stage,
        ctx: ctx,
        wp: wp,
        pal: pal,
        redPulse: redPulse
    )

    canvas.restore()
}

private func drawWarpTunnelScene(
    canvas: DashCanvas,
    coreCx: Double,
    coreCy: Double,
    stage: ResponsiveStage,
    ctx: DashThemeContext,
    wp: WarpPalette,
    idleBreath: Double,
    redPulse: Double
) {
    let m = ctx.metrics
    let fx = ctx.fx
    let sp = ctx.screen
    let fullRect = DashRect(x: 0.0, y: 0.0, width: sp.width, height: sp.height)
    let vpX = coreCx + fx.rollOffset * m.geomScale
    let vpY = coreCy + mHy(m, 6.0)
    let accent = warpReactiveAccent(fx: fx, pal: wp)
    let farAccent = fx.loadRegenFrac > 0.08
        ? mixColor(wp.cyan, wp.emerald, 0.35 + fx.loadRegenFrac * 0.55)
        : (fx.redlineGlow > 0.12
            ? mixColor(wp.violet, wp.crimson, fx.redlineGlow * 0.75)
            : mixColor(wp.cobalt, wp.violet, dClamp(fx.warpSurge * 0.65, 0.0, 0.65)))

    canvas.save()
    canvas.clipRect(rect: fullRect)

    canvas.fillLinearGradient(
        rect: fullRect,
        x1: fullRect.midX, y1: 0.0, x2: fullRect.midX, y2: sp.height,
        colors: [rgba(2.0, 5.0, 14.0), rgba(4.0, 13.0, 30.0), rgba(3.0, 8.0, 20.0)],
        locations: [0.0, 0.42, 1.0]
    )

    let nebulaAlpha = 0.24 + 0.22 * fx.warpSurge + 0.06 * idleBreath + 0.14 * fx.redlineGlow * redPulse
    canvas.drawRadialGradient(
        cx: vpX, cy: vpY, radius: sp.width * 0.56,
        colors: [
            withAlpha(accent, dMin(0.60, nebulaAlpha)),
            withAlpha(farAccent, dMin(0.30, nebulaAlpha * 0.48)),
            rgba(2.0, 6.0, 18.0, 0.0)
        ],
        locations: [0.0, 0.44, 1.0]
    )

    // Converging 3D perspective corridor rails spanning full-bleed canvas
    let baseRx = sp.width * 0.45
    let baseRy = sp.height * 0.52
    let railXs: [Double] = [-0.48, 0.48, 1.0, 1.0, 0.48, -0.48, -1.0, -1.0, -1.0, 1.0, -0.20, 0.20]
    let railYs: [Double] = [-1.0, -1.0, -0.44, 0.44, 1.0, 1.0, 0.44, -0.44, 0.0, 0.0, 1.0, 1.0]
    let nearS = 1.72
    let midS = 0.56
    let farS = 0.16

    for idx in 0..<railXs.count {
        let rx = railXs[idx] * baseRx
        let ry = railYs[idx] * baseRy
        let isFloorRunway = (idx == 4 || idx == 5 || idx == 10 || idx == 11)
        let isSideMid = (idx == 8 || idx == 9)
        let baseAlpha = isFloorRunway ? (0.36 + 0.28 * fx.warpSurge) : (isSideMid ? 0.22 : (0.26 + 0.22 * fx.warpSurge))
        let railCol = isFloorRunway ? accent : farAccent

        canvas.drawLine(
            x1: vpX + rx * farS, y1: vpY + ry * farS,
            x2: vpX + rx * midS, y2: vpY + ry * midS,
            color: withAlpha(railCol, baseAlpha * 0.48),
            width: mLine(m, isFloorRunway ? 1.8 : 1.5),
            cap: DashLineCap.butt
        )
        canvas.drawLine(
            x1: vpX + rx * midS, y1: vpY + ry * midS,
            x2: vpX + rx * nearS, y2: vpY + ry * nearS,
            color: withAlpha(lightenColor(railCol, 0.24), baseAlpha),
            width: mLine(m, isFloorRunway ? 2.4 : 1.7),
            cap: DashLineCap.butt
        )

        if isFloorRunway {
            for pIdx in 0..<3 {
                let pu = dRem(toDouble(pIdx) / 3.0 + fx.railPulsePhase + (idx >= 10 ? 0.16 : 0.0), 1.0)
                let sA = 0.17 * dExp(pu * 2.15)
                let sB = sA * (1.15 + 0.20 * fx.warpSurge)
                let pa = dClamp(pu / 0.18, 0.0, 1.0) * dClamp((1.0 - pu) / 0.15, 0.0, 1.0) * (0.48 + 0.50 * fx.warpSurge)
                canvas.drawLine(
                    x1: vpX + rx * sA, y1: vpY + ry * sA,
                    x2: vpX + rx * sB, y2: vpY + ry * sB,
                    color: withAlpha(lightenColor(accent, 0.60), pa),
                    width: mLine(m, 2.2 + 2.2 * pu),
                    cap: DashLineCap.round
                )
            }
        }
    }

    // 9 Flying 3D Chamfered Octagonal Warp Gates
    let gateCount = 9
    for g in 0..<gateCount {
        let u = dRem(toDouble(g) / toDouble(gateCount) + fx.warpPhase, 1.0)
        let sc = 0.14 * dExp(u * 2.34)
        let grx = baseRx * sc
        let gry = baseRy * sc
        let vis = dClamp(u / 0.20, 0.0, 1.0) * dClamp((1.0 - u) / 0.14, 0.0, 1.0)
        if vis > 0.01 {
            let gatePath = buildOctagonGatePath(cx: vpX, cy: vpY, rx: grx, ry: gry)
            let depthColor = mixColor(farAccent, lightenColor(accent, 0.30), u)
            let ringAlpha = vis * (0.28 + 0.52 * u) * (0.74 + 0.34 * fx.warpSurge)
            let lw = mLine(m, 1.5 + 2.0 * u)
            canvas.strokePath(path: gatePath, color: withAlpha(depthColor, dMin(0.96, ringAlpha)), lineWidth: lw, cap: DashLineCap.butt, join: DashLineJoin.miter, dash: nil)
        }
    }

    // 48 Coherent 3D Hyperspace Photon Warp Streaks
    for i in 0..<48 {
        let theta = hashUnit(i, 17) * 2.0 * DASH_PI
        let laneSpeed = 0.68 + 0.64 * hashUnit(i, 29)
        let u = dRem(hashUnit(i, 43) + fx.starPhase * laneSpeed, 1.0)
        let dx = dCos(theta) * 1.50
        let dy = dSin(theta) * 0.94
        let r0 = mPx(m, 38.0) * dExp(u * 2.52)
        let streakLen = mPx(m, (5.0 + 15.0 * u) + (28.0 + 118.0 * u) * fx.warpSurge * laneSpeed)
        let starAlpha = dClamp((u - 0.08) / 0.22, 0.0, 1.0) * dClamp((1.0 - u) / 0.10, 0.0, 1.0) * (0.36 + 0.60 * u) * (0.64 + 0.46 * fx.warpSurge)
        if starAlpha > 0.02 {
            let tint = (i % 3 == 0) ? wp.starWhite : ((i % 3 == 1) ? accent : lightenColor(farAccent, 0.38))
            let x1 = vpX + dx * r0
            let y1 = vpY + dy * r0
            let x2 = vpX + dx * (r0 + streakLen)
            let y2 = vpY + dy * (r0 + streakLen)
            canvas.drawLine(x1: x1, y1: y1, x2: x2, y2: y2, color: withAlpha(tint, dMin(0.98, starAlpha)), width: mLine(m, 1.5 + 1.3 * u), cap: DashLineCap.round)
        }
    }

    // Dark translucent cockpit floor veil below midLoadSlot for crystal-clear telemetry contrast
    let veilTop = stage.midLoadSlot.rect.minY - mHy(m, 8.0)
    canvas.fillLinearGradient(
        rect: DashRect(x: 0.0, y: veilTop, width: sp.width, height: dMax(20.0, stage.workRect.maxY - veilTop)),
        x1: fullRect.midX, y1: veilTop, x2: fullRect.midX, y2: stage.workRect.maxY,
        colors: [rgba(2.0, 5.0, 14.0, 0.0), rgba(2.0, 6.0, 16.0, 0.72), rgba(1.0, 4.0, 12.0, 0.88)],
        locations: [0.0, 0.40, 1.0]
    )

    canvas.restore()
}

private func drawWarpSpeedCore(
    canvas: DashCanvas,
    cx: Double,
    cy: Double,
    arcR: Double,
    stage: ResponsiveStage,
    ctx: DashThemeContext,
    wp: WarpPalette,
    idleBreath: Double,
    redPulse: Double
) {
    let m = ctx.metrics
    let fx = ctx.fx
    let s = ctx.s
    let accent = warpReactiveAccent(fx: fx, pal: wp)
    let rs = arcR / 136.0

    canvas.drawRadialGradient(
        cx: cx, cy: cy, radius: arcR * 0.98,
        colors: [rgba(2.0, 7.0, 18.0, 0.88), rgba(2.0, 7.0, 18.0, 0.64), rgba(2.0, 7.0, 18.0, 0.0)],
        locations: [0.0, 0.62, 1.0]
    )

    // Source status dot in cruise mode
    let cruiseAlpha = dClamp(1.0 - stage.navMixEase * 2.0, 0.0, 1.0)
    if cruiseAlpha > 0.04 {
        let src = sourceIndicator(s: s, darkStyle: true)
        let sx = stage.upperFreeRect.minX + mWx(m, 22.0)
        let sy = stage.workRect.minY + mHy(m, 24.0)
        canvas.fillCircle(cx: sx, cy: sy, radius: mPx(m, 4.0), color: withAlpha(src.color, cruiseAlpha))
        canvas.drawText(text: src.label, x: sx + mWx(m, 11.0), y: sy, size: mSp(m, 12.5), weight: DashFontWeight.bold, color: rgba(224.0, 240.0, 255.0, 0.92 * cruiseAlpha), align: DashTextAlign.left, monoDigits: true)
    }

    // Mandatory Current Time (`HH:mm`) Crown
    let crownY = stage.workRect.minY + mHy(m, 24.0)
    let wingLineOut = mWx(m, 68.0)
    let wingLineIn = mWx(m, 38.0)
    canvas.drawLine(x1: cx - wingLineOut, y1: crownY, x2: cx - wingLineIn, y2: crownY, color: withAlpha(accent, 0.62), width: mLine(m, 1.8), cap: DashLineCap.round)
    canvas.drawLine(x1: cx + wingLineIn, y1: crownY, x2: cx + wingLineOut, y2: crownY, color: withAlpha(accent, 0.62), width: mLine(m, 1.8), cap: DashLineCap.round)
    canvas.drawText(
        text: snapshotClockText(s),
        x: cx, y: crownY,
        size: mSp(m, 21.0), weight: DashFontWeight.heavy,
        color: wp.starWhite, align: DashTextAlign.center, monoDigits: true,
        glowColor: withAlpha(accent, 0.45)
    )

    // Twin Symmetrical Holographic Warp Velocity Arcs
    let arcSweep = 78.0
    let leftStart = 141.0
    let leftEnd = 219.0
    let rightStart = -39.0
    let rightEnd = 39.0
    let arcW = dMax(4.0, 8.2 * rs)

    canvas.drawArc(cx: cx, cy: cy, radius: arcR, startDeg: leftStart, endDeg: leftEnd, color: rgba(255.0, 255.0, 255.0, 0.10), lineWidth: arcW, cap: DashLineCap.butt)
    canvas.drawArc(cx: cx, cy: cy, radius: arcR, startDeg: rightStart, endDeg: rightEnd, color: rgba(255.0, 255.0, 255.0, 0.10), lineWidth: arcW, cap: DashLineCap.butt)

    let bands = 20
    let bandDeg = arcSweep / toDouble(bands)
    let exactBands = fx.speedFrac * toDouble(bands)
    if exactBands > 0.02 {
        for b in 0..<bands {
            let fill = dClamp(exactBands - toDouble(b), 0.0, 1.0)
            if fill > 0.01 {
                let t = (toDouble(b) + fill) / toDouble(bands)
                let col = warpHeatColor(t, pal: wp)
                let la0 = leftStart + toDouble(b) * bandDeg
                let la1 = la0 + bandDeg * fill + 0.35
                let ra1 = rightEnd - toDouble(b) * bandDeg
                let ra0 = ra1 - bandDeg * fill - 0.35
                canvas.drawArc(cx: cx, cy: cy, radius: arcR, startDeg: la0, endDeg: la1, color: withAlpha(lightenColor(col, 0.18), 0.96 * fill), lineWidth: arcW, cap: DashLineCap.butt)
                canvas.drawArc(cx: cx, cy: cy, radius: arcR, startDeg: ra0, endDeg: ra1, color: withAlpha(lightenColor(col, 0.18), 0.96 * fill), lineWidth: arcW, cap: DashLineCap.butt)
            }
        }
    }

    // L1 Hero Speed Numerals
    let speedText = "\(iMax(0, roundInt(s.speedKmh)))"
    let basePt = strLen(speedText) >= 3 ? 98.0 : 126.0
    let digitSz = dMax(mSp(m, 42.0), basePt * rs)
    let bottomTint = fx.redlineGlow > 0.20
        ? mixColor(rgba(218.0, 246.0, 255.0), rgba(255.0, 146.0, 168.0), fx.redlineGlow)
        : mixColor(rgba(218.0, 248.0, 255.0), lightenColor(accent, 0.56), 0.36 + 0.34 * fx.warpSurge)
    let speedGlow = withAlpha(fx.redlineGlow > 0.25 ? wp.crimson : accent, 0.52 + 0.24 * fx.warpSurge + 0.14 * fx.redlineGlow * redPulse)

    canvas.drawGradientText(
        text: speedText,
        x: cx, y: cy - 2.0 * rs,
        size: digitSz,
        colors: [rgba(255.0, 255.0, 255.0), rgba(244.0, 252.0, 255.0), bottomTint],
        glowColor: speedGlow,
        skew: 0.08,
        align: DashTextAlign.center,
        kern: 0.0,
        horizontal: false
    )
    canvas.drawText(
        text: "KM/H",
        x: cx, y: cy + 60.0 * rs,
        size: mSp(m, 13.5), weight: DashFontWeight.heavy,
        color: mixColor(wp.iceLabel, wp.starWhite, 0.38),
        align: DashTextAlign.center, glowColor: withAlpha(accent, 0.35), kern: mPx(m, 3.2)
    )
}

private func drawWarpThrusterBar(
    canvas: DashCanvas,
    stage: ResponsiveStage,
    ctx: DashThemeContext,
    wp: WarpPalette,
    redPulse: Double
) {
    let m = ctx.metrics
    let fx = ctx.fx
    let band = stage.midLoadSlot.rect

    let leftPillW = mWx(m, 44.0)
    let rightPillW = mWx(m, 74.0)
    let outerX = band.minX + leftPillW + mWx(m, 8.0)
    let outerW = dMax(80.0, band.width - leftPillW - rightPillW - mWx(m, 16.0))
    let outerH = dClamp(band.height * 0.34, mHy(m, 22.0), mHy(m, 34.0))
    let outerY = band.minY + mHy(m, 10.0)
    let outerRect = DashRect(x: outerX, y: outerY, width: outerW, height: outerH)
    // Spec v3.2: Frameless floating warp energy cells — NO outer rounded box border or pill borders!

    let pad = mWx(m, 2.0)
    let cellY = outerRect.minY + mHy(m, 4.0)
    let cellH = dMax(6.0, outerRect.height - mHy(m, 8.0))
    let zeroX = outerRect.minX + outerRect.width * 0.20

    // Left Regen / Braking cells (6 cells)
    let regCells = 6
    let regGap = mWx(m, 2.8)
    let regRightEdge = zeroX - mWx(m, 6.0)
    let regSpan = dMax(18.0, regRightEdge - (outerRect.minX + pad))
    let regCellW = dMax(2.0, (regSpan - regGap * toDouble(regCells - 1)) / toDouble(regCells))
    let regExact = fx.loadRegenFrac * toDouble(regCells)

    for i in 0..<regCells {
        let xR = regRightEdge - toDouble(i) * (regCellW + regGap)
        let rect = DashRect(x: xR - regCellW, y: cellY, width: regCellW, height: cellH)
        let cell = DashPath()
        cell.addRoundedRect(rect, mPx(m, 2.2))
        let fill = dClamp(regExact - toDouble(i), 0.0, 1.0)
        if fill > 0.02 {
            canvas.fillPath(path: cell, color: withAlpha(wp.emerald, 0.32 + 0.68 * fill))
        } else {
            canvas.fillPath(path: cell, color: withAlpha(wp.emerald, 0.13))
        }
    }

    // Right Output / Acceleration cells (26 cells)
    let outX0 = zeroX + mWx(m, 6.0)
    let outCells = 26
    let outGap = mWx(m, 2.6)
    let outSpan = dMax(40.0, (outerRect.maxX - pad) - outX0)
    let outCellW = dMax(2.0, (outSpan - outGap * toDouble(outCells - 1)) / toDouble(outCells))
    let outExact = fx.loadOutFrac * toDouble(outCells)
    let holdIdx = fx.loadHoldFrac > 0.02 ? iMin(outCells - 1, iMax(0, ceilInt(fx.loadHoldFrac * toDouble(outCells)) - 1)) : -1

    for i in 0..<outCells {
        let t = toDouble(i + 1) / toDouble(outCells)
        let x = outX0 + toDouble(i) * (outCellW + outGap)
        let rect = DashRect(x: x, y: cellY, width: outCellW, height: cellH)
        let cell = DashPath()
        cell.addRoundedRect(rect, mPx(m, 2.2))
        let fill = dClamp(outExact - toDouble(i), 0.0, 1.0)
        if fill > 0.02 {
            let base = warpHeatColor(t, pal: wp)
            canvas.fillPath(path: cell, color: withAlpha(lightenColor(base, 0.16), 0.28 + 0.72 * fill))
        } else if i == holdIdx {
            canvas.fillPath(path: cell, color: rgba(255.0, 255.0, 255.0, 0.90))
        } else {
            canvas.fillPath(path: cell, color: t > 0.82 ? withAlpha(wp.crimson, 0.18) : rgba(255.0, 255.0, 255.0, 0.085))
        }
    }

    if fx.loadOutFrac > 0.03 {
        let headX = outX0 + fx.loadOutFrac * outSpan
        let headCol = warpHeatColor(fx.loadOutFrac, pal: wp)
        canvas.drawRadialGlow(cx: headX, cy: outerRect.midY, radius: mPx(m, 15.0 + 14.0 * fx.loadOutFrac), innerColor: withAlpha(lightenColor(headCol, 0.45), 0.72), outerColor: withAlpha(headCol, 0.0))
    }

    canvas.drawLine(x1: zeroX, y1: outerRect.minY + 2.0, x2: zeroX, y2: outerRect.maxY - 2.0, color: wp.starWhite, width: mLine(m, 2.6), cap: DashLineCap.round)

    let isPowerMode = fx.powerMix >= 0.5
    let leftTag = isPowerMode ? "回收" : "制动"
    let rightTag = isPowerMode ? "\(roundInt(ctx.power.outputScale)) W" : "0.65 G"
    canvas.drawText(text: leftTag, x: band.minX + leftPillW * 0.5, y: outerRect.midY, size: mSp(m, 12.5), weight: DashFontWeight.bold, color: wp.emerald, align: DashTextAlign.center)
    canvas.drawText(text: rightTag, x: outerRect.maxX + mWx(m, 8.0) + rightPillW * 0.5, y: outerRect.midY, size: mSp(m, 12.5), weight: DashFontWeight.bold, color: wp.starWhite, align: DashTextAlign.center, monoDigits: true)
}

private func drawWarpTelemetryDeck(
    canvas: DashCanvas,
    stage: ResponsiveStage,
    ctx: DashThemeContext,
    wp: WarpPalette,
    pal: DashThemePalette,
    redPulse: Double
) {
    let m = ctx.metrics
    let fx = ctx.fx
    let s = ctx.s
    let bat = ctx.battery
    let accent = warpReactiveAccent(fx: fx, pal: wp)

    let leftWingL = stage.lowerLeftSlot.rect.minX + mWx(m, 6.0)
    let rightWingR = stage.lowerRightSlot.rect.maxX - mWx(m, 6.0)
    let totalSpan = dMax(160.0, rightWingR - leftWingL)
    let wingW = dMin(totalSpan * 0.29, mWx(m, 222.0))
    let leftWingR = leftWingL + wingW
    let rightWingL = rightWingR - wingW
    let centerCx = (leftWingR + rightWingL) * 0.5

    let deckTop = stage.midLoadSlot.rect.minY + mHy(m, 56.0)
    let labelY = deckTop + mHy(m, 18.0)
    let bigValY = deckTop + mHy(m, 48.0)
    let barY = stage.lowerLeftSlot.rect.maxY - mHy(m, 34.0)
    let subRowY = stage.lowerLeftSlot.rect.maxY - mHy(m, 10.0)

    // === CENTER: Unified Integer-Watt Power (`W`) <-> Longitudinal G (`±G`) ===
    let pm = dClamp(fx.powerMix, 0.0, 1.0)
    let gm = 1.0 - pm
    let valY = deckTop + mHy(m, 36.0)
    let capY = deckTop + mHy(m, 72.0)

    if pm > 0.02 {
        let wVal = s.vehiclePowerWatts ?? fx.lastValidPowerWatts
        let text = "\(roundInt(wVal))"
        let hc = warpHeatColor(fx.loadOutFrac, pal: wp)
        let heroCol = fx.loadRegenFrac > 0.04 ? wp.emerald : (fx.loadOutFrac > 0.08 ? mixColor(wp.starWhite, lightenColor(hc, 0.45), 0.34) : wp.starWhite)
        let peakW = roundInt(dMax(s.peakPowerWatts, dMax(0.0, wVal)))
        let pPrefix = fx.loadRegenFrac > 0.04 ? "动能回收" : "实时功率"
        let capText = peakW > 0 ? "\(pPrefix) · 峰值 \(peakW) W" : pPrefix

        let splitX = centerCx + mWx(m, toDouble(strLen(text)) * 10.5 - 12.0)
        canvas.drawText(text: text, x: splitX, y: valY, size: mSp(m, 38.0), weight: DashFontWeight.heavy, color: withAlpha(heroCol, pm), align: DashTextAlign.right, monoDigits: true, glowColor: withAlpha(hc, 0.45 * pm), skew: 0.06)
        canvas.drawText(text: "W", x: splitX + mWx(m, 7.0), y: valY + mHy(m, 5.0), size: mSp(m, 17.0), weight: DashFontWeight.heavy, color: withAlpha(fx.loadRegenFrac > 0.04 ? wp.emerald : accent, pm), align: DashTextAlign.left)
        canvas.drawText(text: capText, x: centerCx, y: capY, size: mSp(m, 12.5), weight: DashFontWeight.bold, color: withAlpha(wp.iceLabel, 0.92 * pm), align: DashTextAlign.center, monoDigits: true)
    }
    if gm > 0.02 {
        let g = s.longitudinalG
        let text = dAbs(g) < 0.03 ? "0.00" : fmtSigned2(g)
        let gCol = g < -0.03 ? wp.emerald : wp.starWhite
        let gPrefix = g < -0.03 ? "纵向制动" : "纵向加速"
        let capText = fx.gPeak > 0.03 ? "\(gPrefix) · 峰值 \(fmt2(fx.gPeak)) G" : gPrefix

        let splitX = centerCx + mWx(m, 30.0)
        canvas.drawText(text: text, x: splitX, y: valY, size: mSp(m, 36.0), weight: DashFontWeight.heavy, color: withAlpha(gCol, gm), align: DashTextAlign.right, monoDigits: true, skew: 0.06)
        canvas.drawText(text: "G", x: splitX + mWx(m, 7.0), y: valY + mHy(m, 5.0), size: mSp(m, 17.0), weight: DashFontWeight.heavy, color: withAlpha(accent, gm), align: DashTextAlign.left)
        canvas.drawText(text: capText, x: centerCx, y: capY, size: mSp(m, 12.5), weight: DashFontWeight.bold, color: withAlpha(wp.iceLabel, 0.92 * gm), align: DashTextAlign.center, monoDigits: true)
    }

    // === LEFT WING: Trip & Max Speed stay visible, with compact frameless Priority TPMS below cyan bar! ===
    let tripKm = dMax(0.0, s.displayedTripDistanceKm)
    let tm = dClamp(fx.tireMix, 0.0, 1.0)
    let sm = 1.0 - tm

    canvas.drawText(text: "本次里程", x: leftWingL, y: labelY, size: mSp(m, 12.5), weight: DashFontWeight.bold, color: wp.iceLabel, align: DashTextAlign.left)
    canvas.drawText(text: "\(fmt1(tripKm)) km", x: leftWingL, y: bigValY, size: mSp(m, 23.0), weight: DashFontWeight.heavy, color: wp.starWhite, align: DashTextAlign.left, monoDigits: true)

    canvas.drawText(text: "本次极速", x: leftWingR, y: labelY, size: mSp(m, 12.5), weight: DashFontWeight.bold, color: wp.iceLabel, align: DashTextAlign.right)
    canvas.drawText(text: fmt1(dMax(0.0, s.maxSpeedKmh)), x: leftWingR, y: bigValY, size: mSp(m, 23.0), weight: DashFontWeight.heavy, color: wp.cyan, align: DashTextAlign.right, monoDigits: true)

    canvas.drawLine(x1: leftWingL, y1: barY, x2: leftWingR, y2: barY, color: withAlpha(wp.cyan, 0.28), width: mLine(m, 2.0), cap: DashLineCap.round)

    if tm > 0.02 {
        let tpH = dMax(15.0, mHy(m, 25.0))
        let tpRect = DashRect(x: leftWingL, y: barY + mHy(m, 5.0), width: dMax(wingW, dMax(mWx(m, 214.0), mSp(m, 198.0))), height: tpH)
        drawTirePressureWidget(canvas: canvas, rect: tpRect, ctx: ctx, pal: pal, showFrame: false)
    }
    if sm > 0.02 {
        canvas.drawText(text: "本次均速", x: leftWingL, y: subRowY, size: mSp(m, 12.5), weight: DashFontWeight.bold, color: withAlpha(wp.iceLabel, sm), align: DashTextAlign.left)
        canvas.drawText(text: "\(fmt1(dMax(0.0, s.avgSpeedKmh))) km/h", x: leftWingR, y: subRowY, size: mSp(m, 14.5), weight: DashFontWeight.heavy, color: withAlpha(wp.starWhite, sm), align: DashTextAlign.right, monoDigits: true)
    }

    // === RIGHT WING: Vehicle Battery + Mandatory `73.9V` Voltage (ZERO phone battery 99% leak!) ===
    let batLabel: String
    let batValStr: String
    let batColor: DashColor
    var hasBatteryBar = false

    if bat.hasData {
        batLabel = bat.tag
        if let p = bat.percent {
            batValStr = bat.percentText
            batColor = p <= 20 ? wp.crimson : (p <= 45 ? wp.amber : wp.emerald)
            hasBatteryBar = true
        } else {
            if let vt = bat.voltageText {
                batValStr = vt
                batColor = wp.cyan
                hasBatteryBar = true
            } else {
                batValStr = "--"
                batColor = wp.iceLabel
            }
        }
    } else {
        batLabel = "满刻度"
        batValStr = "\(roundInt(dMax(25.0, s.maxScaleKmh)))"
        batColor = wp.cyan
    }

    canvas.drawText(text: batLabel, x: rightWingL, y: labelY, size: mSp(m, 12.5), weight: DashFontWeight.bold, color: wp.iceLabel, align: DashTextAlign.left)
    canvas.drawText(text: batValStr, x: rightWingL, y: bigValY, size: mSp(m, strLen(batValStr) >= 5 ? 20.5 : 23.0), weight: DashFontWeight.heavy, color: batColor, align: DashTextAlign.left, monoDigits: true, glowColor: withAlpha(batColor, 0.32))

    let r2Label: String
    let r2Val: String
    let r2Color: DashColor
    var rightSubLabel = ""
    var rightSubVal = ""
    var rightSubCol = wp.cyan

    if let rng = s.vehicleRangeKm {
        r2Label = "剩余续航"
        r2Val = "\(fmt1(rng)) km"
        r2Color = wp.starWhite
        if let vt = bat.voltageText {
            rightSubLabel = "电池电压"
            rightSubVal = vt
            rightSubCol = wp.cyan
        } else {
            rightSubLabel = "航向方位"
            rightSubVal = "\(s.compassLabel) \(fmtDeg3(s.headingDegrees))°"
            rightSubCol = wp.iceLabel
        }
    } else {
        if let vt = bat.voltageText {
            r2Label = "电池电压"
            r2Val = vt
            r2Color = wp.cyan
            if let nom = s.batteryNominalVoltage {
                rightSubLabel = bat.isEstimated ? "电压估算" : "标称电压"
                rightSubVal = "\(nom)V 平台"
            } else {
                rightSubLabel = "航向方位"
                rightSubVal = "\(s.compassLabel) \(fmtDeg3(s.headingDegrees))°"
                rightSubCol = wp.iceLabel
            }
        } else {
            r2Label = "航向"
            r2Val = "\(s.compassLabel) \(fmtDeg3(s.headingDegrees))°"
            r2Color = wp.starWhite
            rightSubLabel = "定位状态"
            rightSubVal = s.hasGPSFix ? "GPS ±\(fmt0(dMax(1.0, s.gpsAccuracyMeters)))m" : "定位中"
            rightSubCol = wp.iceLabel
        }
    }

    canvas.drawText(text: r2Label, x: rightWingR, y: labelY, size: mSp(m, 12.5), weight: DashFontWeight.bold, color: wp.iceLabel, align: DashTextAlign.right)
    canvas.drawText(text: r2Val, x: rightWingR, y: bigValY, size: mSp(m, 22.0), weight: DashFontWeight.heavy, color: r2Color, align: DashTextAlign.right, monoDigits: true)

    let barRect = DashRect(x: rightWingL, y: barY - mHy(m, 3.0), width: wingW, height: mHy(m, 5.5))
    canvas.drawPill(rect: barRect, fill: rgba(255.0, 255.0, 255.0, 0.10), stroke: rgba(255.0, 255.0, 255.0, 0.10), radius: mPx(m, 2.8))
    if hasBatteryBar && fx.batFrac > 0.01 {
        let fw = dMax(6.0, barRect.width * fx.batFrac)
        let fillRect = DashRect(x: barRect.minX, y: barRect.minY, width: fw, height: barRect.height)
        canvas.drawPill(rect: fillRect, fill: batColor, stroke: batColor, radius: mPx(m, 2.8))
    }

    canvas.drawText(text: rightSubLabel, x: rightWingL, y: subRowY, size: mSp(m, 12.5), weight: DashFontWeight.bold, color: wp.iceLabel, align: DashTextAlign.left)
    canvas.drawText(text: rightSubVal, x: rightWingR, y: subRowY, size: mSp(m, 14.5), weight: DashFontWeight.heavy, color: rightSubCol, align: DashTextAlign.right, monoDigits: true)
}
