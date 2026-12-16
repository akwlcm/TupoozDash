// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// MARK: - Default Built-In Nitro Effect (Fancy's 3-Stage Multi-Color Strobe -> Warp Shuttle -> Pure Steady Nitro HUD)
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.
//
// Dispatched automatically for every theme that does NOT declare a custom `// nitroEntry:` header.
// Themes declaring their own `// nitroEntry:` bypass this default effect completely, or may selectively
// compose its public building blocks (`drawDefaultNitroEdgeStrobes`, `drawDefaultNitroEffect`).
//
// Supports 8 custom Nitro color palettes (`s.nitro.colorId`, default `"purple"`):
//   - `"purple"`  : 幻影紫 (Classic NOS Violet-Magenta)
//   - `"cyan"`    : 液氮蓝 (Cryo N2O Ice-Blue)
//   - `"crimson"` : 赤焰红 (Twin-Turbo Scarlet-Orange Afterburner)
//   - `"gold"`    : 流金焰 (24K Solar Gold Overdrive)
//   - `"emerald"` : 量子绿 (Cyber Venom Acid-Emerald)
//   - `"pink"`    : 霓虹粉 (Midnight Synthwave Pink-Cyan)
//   - `"ice"`     : 极光银 (Starfield Xenon Silver-White)
//   - `"prism"`   : 幻彩光 (360° Full-Spectrum RGB Prism Overdrive)
//
// Three-Stage Entry & Smooth Exit Choreography:
//   - Stage 1 (`0.00s .. strobeDelaySec`, default 2.0s "左右先爆闪"):
//       Original theme stays 100% visible underneath (`shuttleMix = 0`, `takeoverMix = 0`).
//       Leftmost & rightmost full-height strobe strips fire crisp high-contrast ON/OFF pulses (`0% <-> 100%`).
//   - Stage 2 (`strobeDelaySec .. +0.72s`, "穿梭进入氮气"):
//       Edge strobe locks smoothly from flashing into steady full-height side glow (`edgeSteadyMix: 0 -> 1`)
//       while 96 3D radial speed-shuttle streaks burst across the screen and the deep void dissolves in.
//   - Stage 3 (`>= strobeDelaySec + 0.72s`, "纯氮气模式 · 两边常亮不闪"):
//       100% opaque pure Nitro screen (underlying theme skipped to save CPU).
//       Left & right neon rails stay steadily lit (zero flashing) + smooth radial shuttle streaks + centered speed & power.

private func drawNitroEdgeStrobeStrip(
    canvas: DashCanvas,
    edgeX: Double,
    height: Double,
    inwardSign: Double,
    bloomW: Double,
    auraW: Double,
    coreW: Double,
    pulseMix: Double,
    scheme: NitroColorScheme,
    prismHueBase: Double,
    darkSceneMix: Double
) {
    if height < 24.0 || pulseMix <= 0.01 {
        return
    }

    let deepCol: DashColor
    let bloomCol: DashColor
    let auraCol: DashColor
    let coreTopCol: DashColor
    let coreMidCol: DashColor
    let coreBotCol: DashColor

    if scheme.isPrism {
        let satBoost = 0.96 - 0.06 * darkSceneMix
        let valScale = 0.90 + 0.10 * darkSceneMix
        deepCol = nitroPrismColor(hueTurn: prismHueBase + 0.10, sat: satBoost, bri: 0.92 * valScale)
        bloomCol = nitroPrismColor(hueTurn: prismHueBase, sat: satBoost, bri: valScale)
        auraCol = nitroPrismColor(hueTurn: prismHueBase + 0.22, sat: 0.88, bri: valScale)
        coreTopCol = nitroPrismColor(hueTurn: prismHueBase, sat: 0.65, bri: 1.0)
        coreMidCol = mixColor(rgba(246.0, 224.0, 255.0), rgba(255.0, 250.0, 255.0), darkSceneMix)
        coreBotCol = nitroPrismColor(hueTurn: prismHueBase + 0.36, sat: 0.65, bri: 1.0)
    } else {
        deepCol = mixColor(scheme.strobeDeepLight, scheme.strobeDeepDark, darkSceneMix)
        bloomCol = mixColor(scheme.strobeBloomLight, scheme.strobeBloomDark, darkSceneMix)
        auraCol = mixColor(scheme.strobeAuraLight, scheme.strobeAuraDark, darkSceneMix)
        coreTopCol = auraCol
        coreMidCol = mixColor(scheme.strobeCoreLight, scheme.strobeCoreDark, darkSceneMix)
        coreBotCol = auraCol
    }

    // 1. Subtle inward plasma glow spanning full 0..height (goes 100% transparent on OFF beats!)
    let bloomX = inwardSign > 0.0 ? edgeX : (edgeX - bloomW)
    let bloomRect = DashRect(x: bloomX, y: 0.0, width: bloomW, height: height)
    let innerBloomX = edgeX + inwardSign * bloomW
    let bloomA0 = dClamp(0.46 * pulseMix, 0.0, 0.62)
    let bloomA1 = dClamp(0.16 * pulseMix, 0.0, 0.28)
    canvas.fillLinearGradient(
        rect: bloomRect,
        x1: edgeX, y1: height * 0.5,
        x2: innerBloomX, y2: height * 0.5,
        colors: [
            withAlpha(bloomCol, bloomA0),
            withAlpha(deepCol, bloomA1),
            withAlpha(deepCol, 0.0)
        ],
        locations: [0.0, 0.32, 1.0]
    )

    // 2. Tight mid-band edge aura spanning full 0..height
    let auraX = inwardSign > 0.0 ? edgeX : (edgeX - auraW)
    let auraRect = DashRect(x: auraX, y: 0.0, width: auraW, height: height)
    let innerAuraX = edgeX + inwardSign * auraW
    let auraAlpha = dClamp(0.58 * pulseMix, 0.0, 0.72)
    canvas.fillLinearGradient(
        rect: auraRect,
        x1: edgeX, y1: height * 0.5,
        x2: innerAuraX, y2: height * 0.5,
        colors: [
            withAlpha(auraCol, auraAlpha),
            withAlpha(auraCol, 0.0)
        ],
        locations: [0.0, 1.0]
    )

    // 3. Full-height crisp neon core rail right on leftmost/rightmost bezel edge
    let coreX = inwardSign > 0.0 ? edgeX : (edgeX - coreW)
    let coreRect = DashRect(x: coreX, y: 0.0, width: coreW, height: height)
    let railAlpha = dClamp(0.92 * pulseMix, 0.0, 0.96)
    canvas.fillLinearGradient(
        rect: coreRect,
        x1: coreRect.midX, y1: 0.0,
        x2: coreRect.midX, y2: height,
        colors: [
            withAlpha(coreTopCol, railAlpha * 0.92),
            withAlpha(coreMidCol, railAlpha),
            withAlpha(coreBotCol, railAlpha * 0.92)
        ],
        locations: [0.0, 0.50, 1.0]
    )
}

/// Reusable helper rendering the left/right full-height bezel strobe & steady-lock light rails.
/// Custom theme Nitro effects may call this directly if they want to reuse the standard Stage 1 pre-strobe.
public func drawDefaultNitroEdgeStrobes(
    canvas: DashCanvas,
    ctx: NitroEffectContext
) {
    let fx = ctx.fx
    let stMix = dClamp(fx.strobeMix, 0.0, 1.0)
    let edSteady = dClamp(fx.edgeSteadyMix, 0.0, 1.0)
    if stMix <= 0.006 && edSteady <= 0.006 {
        return
    }
    let W = ctx.screen.width
    let H = ctx.screen.height
    if W < 64.0 || H < 64.0 {
        return
    }

    let tMix = dClamp(fx.takeoverMix, 0.0, 1.0)
    let scalePx = dMin(W / 848.0, H / 480.0)
    let darkSceneMix = ctx.isLightTheme ? smoothstep(dClamp(tMix / 0.64, 0.0, 1.0)) : 1.0

    let pulse = nitroStrobePulseWave(phase: fx.strobePhase)
    let activePulseMix = dClamp(stMix * pulse + edSteady * 0.72, 0.0, 1.0)
    if activePulseMix <= 0.01 {
        return
    }

    let bloomW = dClamp(78.0 * scalePx, 44.0, 108.0)
    let auraW = dClamp(22.0 * scalePx, 13.0, 30.0)
    let coreW = dClamp(9.5 * scalePx, 5.5, 13.0)
    let strobeHue = dRem(fx.entryElapsed * 1.35 + 0.52, 1.0)
    let steadyHue = dRem(fx.shuttlePhase * 0.22 + 0.52, 1.0)
    let leftHue = stMix > 0.5 ? strobeHue : steadyHue
    let rightHue = dRem(leftHue + 0.42, 1.0)

    drawNitroEdgeStrobeStrip(
        canvas: canvas,
        edgeX: 0.0,
        height: H,
        inwardSign: 1.0,
        bloomW: bloomW,
        auraW: auraW,
        coreW: coreW,
        pulseMix: activePulseMix,
        scheme: ctx.scheme,
        prismHueBase: leftHue,
        darkSceneMix: darkSceneMix
    )
    drawNitroEdgeStrobeStrip(
        canvas: canvas,
        edgeX: W,
        height: H,
        inwardSign: -1.0,
        bloomW: bloomW,
        auraW: auraW,
        coreW: coreW,
        pulseMix: activePulseMix,
        scheme: ctx.scheme,
        prismHueBase: rightHue,
        darkSceneMix: darkSceneMix
    )
}

private func renderNitroWarpOverlayCore(
    canvas: DashCanvas,
    fx: NitroOverlayFXState,
    s: TelemetrySnapshot,
    scheme: NitroColorScheme,
    isLightTheme: Bool
) {
    let stMix = dClamp(fx.strobeMix, 0.0, 1.0)
    let edSteady = dClamp(fx.edgeSteadyMix, 0.0, 1.0)
    let sMix = dClamp(fx.shuttleMix, 0.0, 1.0)
    let tMix = dClamp(fx.takeoverMix, 0.0, 1.0)
    if stMix <= 0.006 && edSteady <= 0.006 && sMix <= 0.006 && tMix <= 0.006 {
        return
    }

    let sp = canvas.screen
    let W = sp.width
    let H = sp.height
    if W < 64.0 || H < 64.0 {
        return
    }

    let scalePx = dMin(W / 848.0, H / 480.0)
    let lineScale = dMax(0.85, scalePx)
    let intensity = fx.smoothedIntensity
    let darkSceneMix = isLightTheme ? smoothstep(dClamp(tMix / 0.64, 0.0, 1.0)) : 1.0

    let vpX = W * 0.5
    let vpY = H * 0.46
    let clearR = dMin(W, H) * 0.27

    canvas.save()
    canvas.clipRect(rect: DashRect(x: 0.0, y: 0.0, width: W, height: H))

    // 0. Stage 2 -> 3 Pure Nitro Abyssal Dissolve Backdrop (steady, non-flashing!):
    //    Reaches ~95%+ opacity by tMix=0.62 BEFORE the centered Pure Nitro speed numeral emerges,
    //    eliminating any double-speedometer ghosting during both entry and exit!
    let voidAlpha = smoothstep(dClamp(tMix / 0.64, 0.0, 1.0))
    if voidAlpha > 0.004 {
        canvas.fillRect(
            rect: DashRect(x: 0.0, y: 0.0, width: W, height: H),
            color: rgba(scheme.voidR, scheme.voidG, scheme.voidB, voidAlpha)
        )
        let nebulaCol = scheme.isPrism
            ? nitroPrismColor(hueTurn: fx.shuttlePhase * 0.22 + 0.72, sat: 0.86, bri: 0.72)
            : scheme.nebulaInner
        canvas.drawRadialGlow(
            cx: vpX,
            cy: vpY,
            radius: dMax(W, H) * 0.56,
            innerColor: withAlpha(nebulaCol, dClamp(0.26 * voidAlpha, 0.0, 0.40)),
            outerColor: rgba(scheme.voidR, scheme.voidG, scheme.voidB, 0.0)
        )
    }

    // 1. Leftmost (`x = 0`) & Rightmost (`x = W`) Full-Height Light Strips:
    //    - Stage 1 (`0.00s .. strobeDelaySec`): Explosive ON/OFF strobe (`0% <-> 100%`) over uncovered original theme!
    //    - Stage 2 -> 3 (`>= strobeDelaySec`): Stops flashing and stays STEADILY LIT (`0.72` gentle constant glow) on both sides!
    if stMix > 0.006 || edSteady > 0.006 {
        let pulse = nitroStrobePulseWave(phase: fx.strobePhase)
        let activePulseMix = dClamp(stMix * pulse + edSteady * 0.72, 0.0, 1.0)
        if activePulseMix > 0.01 {
            let bloomW = dClamp(78.0 * scalePx, 44.0, 108.0)
            let auraW = dClamp(22.0 * scalePx, 13.0, 30.0)
            let coreW = dClamp(9.5 * scalePx, 5.5, 13.0)
            let strobeHue = dRem(fx.entryElapsed * 1.35 + 0.52, 1.0)
            let steadyHue = dRem(fx.shuttlePhase * 0.22 + 0.52, 1.0)
            let leftHue = stMix > 0.5 ? strobeHue : steadyHue
            let rightHue = dRem(leftHue + 0.42, 1.0)

            drawNitroEdgeStrobeStrip(
                canvas: canvas,
                edgeX: 0.0,
                height: H,
                inwardSign: 1.0,
                bloomW: bloomW,
                auraW: auraW,
                coreW: coreW,
                pulseMix: activePulseMix,
                scheme: scheme,
                prismHueBase: leftHue,
                darkSceneMix: darkSceneMix
            )
            drawNitroEdgeStrobeStrip(
                canvas: canvas,
                edgeX: W,
                height: H,
                inwardSign: -1.0,
                bloomW: bloomW,
                auraW: auraW,
                coreW: coreW,
                pulseMix: activePulseMix,
                scheme: scheme,
                prismHueBase: rightHue,
                darkSceneMix: darkSceneMix
            )
        }
    }

    // 2. Stage 2 -> 3: 96 Full-Screen 3D Radial Shuttle Streaks (steady intensity, zero strobe flicker)
    if sMix > 0.01 {
        let baseDeep = mixColor(scheme.streakDeepLight, scheme.streakDeepDark, darkSceneMix)
        let baseSec = mixColor(scheme.streakSecLight, scheme.streakSecDark, darkSceneMix)
        let basePri = mixColor(scheme.streakPriLight, scheme.streakPriDark, darkSceneMix)
        let baseCore = mixColor(scheme.streakCoreLight, scheme.streakCoreDark, darkSceneMix)

        let aspectStretchX = dClamp((W / H) * 0.84, 1.20, 1.85)
        let streakCount = 96
        for i in 0..<streakCount {
            let baseAngle = (toDouble(i) + (hashUnit(i, 19) - 0.5) * 0.72) / toDouble(streakCount) * 2.0 * DASH_PI
            let laneSpeed = 0.66 + 0.68 * hashUnit(i, 31)
            let u = dRem(hashUnit(i, 47) + fx.shuttlePhase * laneSpeed, 1.0)

            let dx = dCos(baseAngle) * aspectStretchX
            let dy = dSin(baseAngle) * 0.96
            let r0 = clearR * dExp(u * 1.42)
            let len = (34.0 + 198.0 * u * u) * scalePx * (0.76 + 0.42 * intensity) * (0.45 + 0.55 * sMix)

            let x1 = vpX + dx * r0
            let y1 = vpY + dy * r0
            let x2 = vpX + dx * (r0 + len)
            let y2 = vpY + dy * (r0 + len)

            let fadeIn = dClamp(u / 0.15, 0.0, 1.0)
            let fadeOut = dClamp((1.0 - u) / 0.10, 0.0, 1.0)
            let baseAlpha = fadeIn * fadeOut * (0.38 + 0.62 * u) * sMix

            if baseAlpha > 0.02 {
                let tier = i % 3
                if scheme.isPrism {
                    let hue = dRem(toDouble(i) / toDouble(streakCount) + fx.shuttlePhase * 0.18, 1.0)
                    let prismPri = nitroPrismColor(hueTurn: hue, sat: 0.92, bri: 0.88 + 0.12 * darkSceneMix)
                    if tier == 0 {
                        let prismCore = nitroPrismColor(hueTurn: hue, sat: 0.78 - 0.58 * darkSceneMix, bri: 1.0)
                        let glowW = dMax(4.0, (4.2 + 4.0 * u) * lineScale)
                        let innerW = dMax(2.3, (2.3 + 2.0 * u) * lineScale)
                        canvas.drawLine(
                            x1: x1, y1: y1, x2: x2, y2: y2,
                            color: withAlpha(prismPri, dMin(0.76, baseAlpha * 0.66)),
                            width: glowW,
                            cap: DashLineCap.round
                        )
                        canvas.drawLine(
                            x1: x1, y1: y1, x2: x2, y2: y2,
                            color: withAlpha(prismCore, dMin(0.98, baseAlpha * 0.94)),
                            width: innerW,
                            cap: DashLineCap.round
                        )
                    } else if tier == 1 {
                        let w = dMax(2.4, (2.5 + 2.5 * u) * lineScale)
                        canvas.drawLine(
                            x1: x1, y1: y1, x2: x2, y2: y2,
                            color: withAlpha(prismPri, dMin(0.94, baseAlpha * 0.90)),
                            width: w,
                            cap: DashLineCap.round
                        )
                    } else {
                        let prismSec = nitroPrismColor(hueTurn: hue + 0.09, sat: 0.88, bri: 0.86 + 0.14 * darkSceneMix)
                        let w = dMax(2.1, (2.2 + 2.1 * u) * lineScale)
                        canvas.drawLine(
                            x1: x1, y1: y1, x2: x2, y2: y2,
                            color: withAlpha(prismSec, dMin(0.90, baseAlpha * 0.84)),
                            width: w,
                            cap: DashLineCap.round
                        )
                    }
                } else {
                    if tier == 0 {
                        let glowW = dMax(4.0, (4.2 + 4.0 * u) * lineScale)
                        let innerW = dMax(2.3, (2.3 + 2.0 * u) * lineScale)
                        canvas.drawLine(
                            x1: x1, y1: y1, x2: x2, y2: y2,
                            color: withAlpha(basePri, dMin(0.76, baseAlpha * 0.66)),
                            width: glowW,
                            cap: DashLineCap.round
                        )
                        canvas.drawLine(
                            x1: x1, y1: y1, x2: x2, y2: y2,
                            color: withAlpha(baseCore, dMin(0.98, baseAlpha * 0.94)),
                            width: innerW,
                            cap: DashLineCap.round
                        )
                    } else if tier == 1 {
                        let w = dMax(2.4, (2.5 + 2.5 * u) * lineScale)
                        canvas.drawLine(
                            x1: x1, y1: y1, x2: x2, y2: y2,
                            color: withAlpha(basePri, dMin(0.94, baseAlpha * 0.90)),
                            width: w,
                            cap: DashLineCap.round
                        )
                    } else {
                        let col = (i % 2 == 0) ? baseSec : baseDeep
                        let w = dMax(2.1, (2.2 + 2.1 * u) * lineScale)
                        canvas.drawLine(
                            x1: x1, y1: y1, x2: x2, y2: y2,
                            color: withAlpha(col, dMin(0.90, baseAlpha * 0.84)),
                            width: w,
                            cap: DashLineCap.round
                        )
                    }
                }
            }
        }
    }

    // 3. Stage 2B -> 3 Pure Nitro Center HUD: Steady non-flashing giant speed & power readout (`tMix > 0.52`)
    let hudAlpha = smoothstep(dClamp((tMix - 0.52) / 0.48, 0.0, 1.0))
    if hudAlpha > 0.01 {
        let zoom = 0.86 + 0.14 * hudAlpha
        let speedInt = iClamp(roundInt(dMax(0.0, s.speedKmh)), 0, 999)
        let speedText = "\(speedInt)"
        let cx = W * 0.5
        let speedGlowAlpha = dClamp(0.68 * hudAlpha, 0.0, 0.92)
        let activeSpeedGlow = scheme.isPrism
            ? nitroPrismColor(hueTurn: 0.78 + fx.shuttlePhase * 0.22, sat: 0.80, bri: 1.0)
            : scheme.speedGlow

        if let rawWatts = s.vehiclePowerWatts {
            let speedSize = (speedInt >= 100 ? 164.0 : 192.0) * scalePx * zoom
            let speedY = H * 0.43
            canvas.drawText(
                text: speedText,
                x: cx,
                y: speedY,
                size: speedSize,
                weight: DashFontWeight.heavy,
                color: rgba(253.0, 249.0, 255.0, hudAlpha),
                align: DashTextAlign.center,
                monoDigits: true,
                glowColor: withAlpha(activeSpeedGlow, speedGlowAlpha)
            )

            let powerText = "\(roundInt(rawWatts)) W"
            let powerSize = 40.0 * scalePx * zoom
            let powerY = H * (0.67 + 0.03 * hudAlpha)
            let activePowerText = scheme.isPrism
                ? nitroPrismColor(hueTurn: 0.52 + fx.shuttlePhase * 0.22, sat: 0.34, bri: 1.0)
                : scheme.powerText
            let activePowerGlow = scheme.isPrism
                ? nitroPrismColor(hueTurn: 0.52 + fx.shuttlePhase * 0.22, sat: 0.86, bri: 1.0)
                : scheme.powerGlow
            let powerCol = rawWatts < -20.0
                ? withAlpha(scheme.regenText, hudAlpha)
                : withAlpha(activePowerText, hudAlpha)
            let powerGlow = rawWatts < -20.0
                ? withAlpha(scheme.regenGlow, 0.45 * hudAlpha)
                : withAlpha(activePowerGlow, 0.52 * hudAlpha)
            canvas.drawText(
                text: powerText,
                x: cx,
                y: powerY,
                size: powerSize,
                weight: DashFontWeight.heavy,
                color: powerCol,
                align: DashTextAlign.center,
                monoDigits: true,
                glowColor: powerGlow
            )
        } else {
            let speedSize = (speedInt >= 100 ? 170.0 : 198.0) * scalePx * zoom
            canvas.drawText(
                text: speedText,
                x: cx,
                y: H * 0.48,
                size: speedSize,
                weight: DashFontWeight.heavy,
                color: rgba(253.0, 249.0, 255.0, hudAlpha),
                align: DashTextAlign.center,
                monoDigits: true,
                glowColor: withAlpha(activeSpeedGlow, speedGlowAlpha)
            )
        }
    }

    canvas.restore()
}

/// Built-in default Nitro effect (Fancy's 3-stage strobe -> radial warp shuttle -> steady Pure Nitro HUD).
/// Invoked automatically by `dispatchRegisteredNitroEffect` / `dispatchGeneratedNitroEffect` whenever a theme
/// does not declare its own `// nitroEntry:` function.
public func drawDefaultNitroEffect(
    canvas: DashCanvas,
    ctx: NitroEffectContext
) {
    renderNitroWarpOverlayCore(
        canvas: canvas,
        fx: ctx.fx,
        s: ctx.s,
        scheme: ctx.scheme,
        isLightTheme: ctx.isLightTheme
    )
}

/// Backward-compatible wrapper rendering the default three-stage Nitro strobe -> warp -> steady Pure Nitro HUD.
/// Expects `stepNitroOverlayFX` to have been called for this frame by the host renderer.
public func drawNitroWarpOverlay(
    canvas: DashCanvas,
    fx: NitroOverlayFXState,
    s: TelemetrySnapshot,
    isLightTheme: Bool
) {
    let scheme = resolveNitroColorScheme(colorId: s.nitro.colorId)
    renderNitroWarpOverlayCore(
        canvas: canvas,
        fx: fx,
        s: s,
        scheme: scheme,
        isLightTheme: isLightTheme
    )
}
