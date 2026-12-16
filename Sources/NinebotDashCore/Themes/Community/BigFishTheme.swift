// Copyright (c) 2026 JZSTAR01 <https://github.com/JZSTAR01>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// @ninebot-theme
// id: bigfish
// swiftCase: bigFish
// kotlinCase: BIG_FISH
// tier: community
// order: 1130
// name: 蓝色大肥鱼
// shortTag: 深海鲸鱼娘
// subtitle: 三挡变阻器神圣进化 · 挥手摇尾扇耳 · 导航同屏
// description: 二次元深海鲸鱼娘三挡滑动变阻器动态座舱：随车速（0-25 / 25-50 / 50+ km/h 或峰值满把）由元气挥手小鲸女仆丝滑蜕变为金叶花冠蓝白精灵裙与金冠白纱执深海星辉权杖大圣女，联动色温升温与三挡变阻器游标条。
// author: @JZSTAR01
// authorUrl: https://github.com/JZSTAR01
// appearance: dark
// brands: all
// screens: all
// tags: scifi, minimal
// entry: drawBigFishTheme
// reactive: true
// navigation: true
// mapBackdrop: true
// continuousDynamic: true

// MARK: - V3.0 HD Multi-Part Live2D Sprite Theme: 蓝色大肥鱼 (bigfish) (Spec v3.3)
// Auto-synced to Android Kotlin & assets via `Tools/sync_themes.py`.

private struct BigFishPalette {
    let primary: DashColor
    let secondary: DashColor
    let tertiary: DashColor
    let gold: DashColor
    let crimson: DashColor
    let mint: DashColor
    let pearl: DashColor
    let mist: DashColor
    let bgDeep: DashColor
    let bgSkyA: DashColor
    let bgSkyB: DashColor
    let bgSkyC: DashColor
    let dialCore: DashColor
}

private func bfMakePalette(_ fx: ReactiveThemeState) -> BigFishPalette {
    let w2 = fx.rheoW2
    let w3 = fx.rheoW3
    let basePrimary = mixColor(rgba(36.0, 142.0, 255.0), rgba(88.0, 156.0, 255.0), w2)
    let baseSecondary = mixColor(rgba(76.0, 238.0, 255.0), rgba(148.0, 236.0, 255.0), w2)
    let skyA = mixColor(mixColor(rgba(7.0, 19.0, 42.0), rgba(12.0, 26.0, 56.0), w2), rgba(22.0, 34.0, 62.0), w3)
    let skyB = mixColor(mixColor(rgba(12.0, 34.0, 68.0), rgba(22.0, 44.0, 86.0), w2), rgba(44.0, 52.0, 86.0), w3)
    return BigFishPalette(
        primary: mixColor(basePrimary, rgba(128.0, 196.0, 255.0), w3 * 0.72),
        secondary: mixColor(baseSecondary, rgba(255.0, 224.0, 132.0), w3 * 0.80),
        tertiary: mixColor(rgba(152.0, 218.0, 255.0), rgba(255.0, 240.0, 192.0), w3 * 0.55),
        gold: rgba(255.0, 216.0, 106.0),
        crimson: rgba(255.0, 68.0, 114.0),
        mint: rgba(60.0, 244.0, 198.0),
        pearl: rgba(246.0, 252.0, 255.0),
        mist: rgba(180.0, 212.0, 242.0),
        bgDeep: mixColor(rgba(4.0, 10.0, 24.0), rgba(10.0, 16.0, 32.0), w3 * 0.65),
        bgSkyA: skyA,
        bgSkyB: skyB,
        bgSkyC: rgba(4.0, 9.0, 22.0),
        dialCore: rgba(6.0, 15.0, 34.0, 0.90)
    )
}

private func bfMakeThemePalette(_ p: BigFishPalette) -> DashThemePalette {
    return DashThemePalette(
        isDark: true,
        bgPrimary: p.bgDeep,
        surfaceFill: withAlpha(p.bgSkyA, 0.90),
        surfaceStroke: withAlpha(p.primary, 0.44),
        trackFill: withAlpha(p.mist, 0.15),
        textPrimary: p.pearl,
        textSecondary: lightenColor(p.mist, 0.35),
        textMuted: p.mist,
        accentPrimary: p.primary,
        accentSecondary: p.secondary,
        accentWarn: p.gold,
        accentDanger: p.crimson,
        accentRegen: p.mint
    )
}

private func bfReactiveAccent(_ fx: ReactiveThemeState, _ pal: BigFishPalette) -> DashColor {
    if fx.loadRegenFrac > 0.05 {
        return mixColor(pal.primary, pal.mint, dClamp(fx.loadRegenFrac * 1.3, 0.0, 1.0))
    }
    let surge = mixColor(pal.primary, pal.secondary, dClamp(fx.warpSurge, 0.0, 1.0))
    return mixColor(surge, pal.crimson, dClamp(fx.redlineGlow * 0.72, 0.0, 1.0))
}

private func bfHeatColor(_ frac: Double, _ pal: BigFishPalette, _ alpha: Double) -> DashColor {
    let u = dClamp(frac, 0.0, 1.0)
    var c = pal.primary
    if u < 0.48 {
        c = mixColor(pal.tertiary, pal.primary, u / 0.48)
    } else if u < 0.82 {
        c = mixColor(pal.primary, pal.secondary, (u - 0.48) / 0.34)
    } else {
        c = mixColor(pal.gold, pal.crimson, (u - 0.82) / 0.18)
    }
    return withAlpha(c, alpha)
}

// Exact 2D Forward Kinematics on shared 480x680 HD sprite sheet so rotated/scaled joints NEVER detach!
private func bfChildJoint(
    _ pCx: Double,
    _ pCy: Double,
    _ pAx: Double,
    _ pAy: Double,
    _ pRotDeg: Double,
    _ pSx: Double,
    _ pSy: Double,
    _ cAx: Double,
    _ cAy: Double,
    _ spriteW: Double,
    _ spriteH: Double
) -> DashPoint {
    let dxL = (cAx - pAx) * spriteW * pSx
    let dyL = (cAy - pAy) * spriteH * pSy
    let rad = pRotDeg * DASH_PI / 180.0
    let ca = dCos(rad)
    let sa = dSin(rad)
    return DashPoint(
        x: pCx + dxL * ca - dyL * sa,
        y: pCy + dxL * sa + dyL * ca
    )
}

private func bfDrawStar4(
    _ canvas: DashCanvas,
    _ cx: Double,
    _ cy: Double,
    _ rx: Double,
    _ ry: Double,
    _ color: DashColor
) {
    let p = DashPath()
    let irx = rx * 0.22
    let iry = ry * 0.22
    p.moveTo(cx, cy - ry)
    p.lineTo(cx + irx, cy - iry)
    p.lineTo(cx + rx, cy)
    p.lineTo(cx + irx, cy + iry)
    p.lineTo(cx, cy + ry)
    p.lineTo(cx - irx, cy + iry)
    p.lineTo(cx - rx, cy)
    p.lineTo(cx - irx, cy - iry)
    p.close()
    canvas.fillPath(path: p, color: color)
}

private func bfDrawDiamond(
    _ canvas: DashCanvas,
    _ cx: Double,
    _ cy: Double,
    _ rx: Double,
    _ ry: Double,
    _ color: DashColor
) {
    let p = DashPath()
    p.moveTo(cx, cy - ry)
    p.lineTo(cx + rx, cy)
    p.lineTo(cx, cy + ry)
    p.lineTo(cx - rx, cy)
    p.close()
    canvas.fillPath(path: p, color: color)
}

private func bfDrawMiniHeart(
    _ canvas: DashCanvas,
    _ cx: Double,
    _ cy: Double,
    _ r: Double,
    _ color: DashColor,
    _ lw: Double
) {
    let p = DashPath()
    p.moveTo(cx, cy + r * 0.84)
    p.quadTo(cx - r * 1.24, cy + r * 0.08, cx - r * 0.90, cy - r * 0.56)
    p.quadTo(cx - r * 0.54, cy - r * 1.04, cx, cy - r * 0.34)
    p.quadTo(cx + r * 0.54, cy - r * 1.04, cx + r * 0.90, cy - r * 0.56)
    p.quadTo(cx + r * 1.24, cy + r * 0.08, cx, cy + r * 0.84)
    p.close()
    canvas.strokePath(path: p, color: color, lineWidth: lw, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
}

private func bfDrawPetalLeaf(
    _ canvas: DashCanvas,
    _ cx: Double,
    _ cy: Double,
    _ r: Double,
    _ ang: Double,
    _ color: DashColor
) {
    let ca = dCos(ang)
    let sa = dSin(ang)
    let tx = cx + ca * r
    let ty = cy + sa * r
    let bx = cx - ca * r
    let by = cy - sa * r
    let nx = -sa * (r * 0.52)
    let ny = ca * (r * 0.52)
    let p = DashPath()
    p.moveTo(bx, by)
    p.quadTo(cx + nx, cy + ny, tx, ty)
    p.quadTo(cx - nx, cy - ny, bx, by)
    p.close()
    canvas.fillPath(path: p, color: color)
}

private func bfSelectHeadSprite(_ t: Double, _ speedFrac: Double, _ waveBurst: Double) -> String {
    if waveBurst > 0.68 {
        return "bigfish_head_happy"
    }
    let period = 5.0
    let cycle = floorInt(t / period)
    let phase = t - toDouble(cycle) * period
    let blinkOffset = 1.35 + hashUnit(cycle, 67) * 1.50
    let dt = phase - blinkOffset
    if dt >= 0.0 && dt < 0.060 {
        return "bigfish_head_half"
    } else if dt >= 0.060 && dt < 0.165 {
        return "bigfish_head_closed"
    } else if dt >= 0.165 && dt < 0.225 {
        return "bigfish_head_half"
    }
    if hashUnit(cycle, 89) > 0.82 {
        let dt2 = dt - 0.34
        if dt2 >= 0.0 && dt2 < 0.050 {
            return "bigfish_head_half"
        } else if dt2 >= 0.050 && dt2 < 0.130 {
            return "bigfish_head_closed"
        } else if dt2 >= 0.130 && dt2 < 0.180 {
            return "bigfish_head_half"
        }
    }
    return "bigfish_head_open"
}

private func bfDrawLive2DRig(
    canvas: DashCanvas,
    drawCx: Double,
    drawTopY: Double,
    drawW: Double,
    drawH: Double,
    alpha: Double,
    ctx: DashThemeContext,
    pal: BigFishPalette
) {
    // Monotonic local time + strictly constant frequencies => 0 phase-jump jitter during simulated riding!
    let t = dMax(0.0, ctx.now - 1700000000.0)
    let fx = ctx.fx
    let wind = dClamp(fx.speedFrac * 0.80 + fx.warpSurge * 0.25, 0.0, 1.0)
    let gLean = dClamp((fx.loadOutFrac - fx.loadRegenFrac) * 1.30, -1.4, 1.4)
    let flutter = dSin(fx.ambientPhase * DASH_PI * 2.0)

    // Smooth greeting smile swell every 7.2s (modulates amplitude ONLY, never frequency!)
    let burstPeriod = 7.2
    let bCycle = floorInt(t / burstPeriod)
    let bPhase = t - toDouble(bCycle) * burstPeriod
    let waveBurst = (bPhase > 4.6 && bPhase < 6.4) ? dSin(((bPhase - 4.6) / 1.8) * DASH_PI) : 0.0

    // Calm maid breathing (4.5s period) & gentle sway (7.5s period)
    let breath = dSin(t * 1.40)
    let sway = dSin(t * 0.84)
    let swayDelayed = dSin(t * 0.84 - 0.60)

    let axWaist = 240.0 / 480.0
    let ayWaist = 430.0 / 680.0
    let bodyCx = drawCx + sway * (drawW * 0.0065) + gLean * 1.3
    let bodyCy = drawTopY + ayWaist * drawH - breath * (drawH * 0.0038)
    let bodySx = 1.0 - 0.0035 * breath
    let bodySy = 1.0 + 0.0080 * breath
    let bodyRot = sway * 0.78 - gLean * 0.65

    // Child Joint 1: Smooth Ocean-Whale Tail Swish (3.9s period, gentle ±5.2°..±8.4°)
    let axTail = 302.0 / 480.0
    let ayTail = 492.0 / 680.0
    let tailPos = bfChildJoint(bodyCx, bodyCy, axWaist, ayWaist, bodyRot, bodySx, bodySy, axTail, ayTail, drawW, drawH)
    let tailRot = bodyRot + dSin(t * 1.62 - 0.5) * (5.2 + 3.2 * wind) + flutter * (0.9 * wind)

    // Child Joint 2: Friendly Relaxed Hand Waving at Elbow (304, 274) — 2.9s wave cycle, zero phase jump!
    let axWave = 304.0 / 480.0
    let ayWave = 274.0 / 680.0
    let wavePos = bfChildJoint(bodyCx, bodyCy, axWaist, ayWaist, bodyRot, bodySx, bodySy, axWave, ayWave, drawW, drawH)
    let waveAmp = 5.4 + 4.2 * waveBurst + 1.8 * wind
    let waveRot = bodyRot + 1.5 + dSin(t * 2.15) * waveAmp

    // Child Joint 3: Neck / Head (236, 196)
    let axNeck = 236.0 / 480.0
    let ayNeck = 196.0 / 680.0
    let headPos = bfChildJoint(bodyCx, bodyCy, axWaist, ayWaist, bodyRot, bodySx, bodySy, axNeck, ayNeck, drawW, drawH)
    let headRot = bodyRot + swayDelayed * 1.65 + dSin(t * 2.15 - 0.4) * (0.55 + 0.85 * waveBurst)

    // Child Joint 4: Flowing Ocean-Blue Back Hair (232, 165)
    let axHair = 232.0 / 480.0
    let ayHair = 165.0 / 680.0
    let hairPos = bfChildJoint(headPos.x, headPos.y, axNeck, ayNeck, headRot, 1.0, 1.0, axHair, ayHair, drawW, drawH)
    let hairRot = headRot + wind * 0.9 + dSin(t * 1.52) * (1.2 + 1.6 * wind) + flutter * (0.45 * wind)
    let hairSx = 1.0 + 0.018 * wind + 0.005 * dSin(t * 1.52 + 0.7)

    // Child Joints 5 & 6: Soft Whale-Fin Ears (Left: 170,174; Right: 294,136)
    let axFinL = 170.0 / 480.0
    let ayFinL = 174.0 / 680.0
    let finLPos = bfChildJoint(headPos.x, headPos.y, axNeck, ayNeck, headRot, 1.0, 1.0, axFinL, ayFinL, drawW, drawH)
    let flap = dSin(t * 1.85) * (2.8 + 2.2 * waveBurst + 1.2 * wind)
    let finLRot = headRot - flap

    let axFinR = 294.0 / 480.0
    let ayFinR = 136.0 / 680.0
    let finRPos = bfChildJoint(headPos.x, headPos.y, axNeck, ayNeck, headRot, 1.0, 1.0, axFinR, ayFinR, drawW, drawH)
    let finRRot = headRot + flap

    // Child Joint 7: Soft Elastic Ahoge on Top (212, 46)
    let axAhoge = 212.0 / 480.0
    let ayAhoge = 46.0 / 680.0
    let ahogePos = bfChildJoint(headPos.x, headPos.y, axNeck, ayNeck, headRot, 1.0, 1.0, axAhoge, ayAhoge, drawW, drawH)
    let ahogeRot = headRot + dSin(t * 1.95 - 0.4) * (4.5 + 2.5 * wind)

    let a = dClamp(alpha, 0.0, 1.0)
    canvas.drawImage(
        name: "bigfish_hair_back",
        cx: hairPos.x, cy: hairPos.y, width: drawW, height: drawH,
        anchorX: axHair, anchorY: ayHair, rotationDeg: hairRot,
        scaleX: hairSx, scaleY: 1.0, alpha: a, additive: false
    )
    canvas.drawImage(
        name: "bigfish_tail",
        cx: tailPos.x, cy: tailPos.y, width: drawW, height: drawH,
        anchorX: axTail, anchorY: ayTail, rotationDeg: tailRot,
        scaleX: 1.0, scaleY: 1.0, alpha: a, additive: false
    )
    canvas.drawImage(
        name: "bigfish_body",
        cx: bodyCx, cy: bodyCy, width: drawW, height: drawH,
        anchorX: axWaist, anchorY: ayWaist, rotationDeg: bodyRot,
        scaleX: bodySx, scaleY: bodySy, alpha: a, additive: false
    )
    canvas.drawImage(
        name: "bigfish_arm_wave",
        cx: wavePos.x, cy: wavePos.y, width: drawW, height: drawH,
        anchorX: axWave, anchorY: ayWave, rotationDeg: waveRot,
        scaleX: 1.0, scaleY: 1.0, alpha: a, additive: false
    )
    let headSprite = bfSelectHeadSprite(t, fx.speedFrac, waveBurst)
    canvas.drawImage(
        name: headSprite,
        cx: headPos.x, cy: headPos.y, width: drawW, height: drawH,
        anchorX: axNeck, anchorY: ayNeck, rotationDeg: headRot,
        scaleX: 1.0, scaleY: 1.0, alpha: a, additive: false
    )
    canvas.drawImage(
        name: "bigfish_fin_l",
        cx: finLPos.x, cy: finLPos.y, width: drawW, height: drawH,
        anchorX: axFinL, anchorY: ayFinL, rotationDeg: finLRot,
        scaleX: 1.0, scaleY: 1.0, alpha: a, additive: false
    )
    canvas.drawImage(
        name: "bigfish_fin_r",
        cx: finRPos.x, cy: finRPos.y, width: drawW, height: drawH,
        anchorX: axFinR, anchorY: ayFinR, rotationDeg: finRRot,
        scaleX: 1.0, scaleY: 1.0, alpha: a, additive: false
    )
    canvas.drawImage(
        name: "bigfish_ahoge",
        cx: ahogePos.x, cy: ahogePos.y, width: drawW, height: drawH,
        anchorX: axAhoge, anchorY: ayAhoge, rotationDeg: ahogeRot,
        scaleX: 1.0, scaleY: 1.0, alpha: a, additive: false
    )
}

private func bfSelectT2HeadSprite(_ t: Double, _ joyBurst: Double) -> String {
    if joyBurst > 0.68 {
        return "bf2_head_happy"
    }
    let period = 4.9
    let cycle = floorInt(t / period)
    let phase = t - toDouble(cycle) * period
    let blinkOffset = 1.30 + hashUnit(cycle, 71) * 1.45
    let dt = phase - blinkOffset
    if dt >= 0.0 && dt < 0.060 {
        return "bf2_head_half"
    } else if dt >= 0.060 && dt < 0.165 {
        return "bf2_head_closed"
    } else if dt >= 0.165 && dt < 0.225 {
        return "bf2_head_half"
    }
    return "bf2_head_open"
}

private func bfSelectT3HeadSprite(_ t: Double) -> String {
    let prayPeriod = 8.6
    let pCycle = floorInt(t / prayPeriod)
    let pPhase = t - toDouble(pCycle) * prayPeriod
    if pPhase >= 5.30 && pPhase < 5.42 {
        return "bf3_head_half"
    } else if pPhase >= 5.42 && pPhase < 6.55 {
        return (pCycle % 2 == 0) ? "bf3_head_closed" : "bf3_head_serene"
    } else if pPhase >= 6.55 && pPhase < 6.67 {
        return "bf3_head_half"
    }
    let period = 5.3
    let cycle = floorInt(t / period)
    let phase = t - toDouble(cycle) * period
    let blinkOffset = 1.40 + hashUnit(cycle, 89) * 1.50
    let dt = phase - blinkOffset
    if dt >= 0.0 && dt < 0.062 {
        return "bf3_head_half"
    } else if dt >= 0.062 && dt < 0.170 {
        return "bf3_head_closed"
    } else if dt >= 0.170 && dt < 0.232 {
        return "bf3_head_half"
    }
    return "bf3_head_open"
}

private func bfDrawT2Live2DRig(
    canvas: DashCanvas,
    drawCx: Double,
    drawTopY: Double,
    drawW: Double,
    drawH: Double,
    alpha: Double,
    ctx: DashThemeContext,
    pal: BigFishPalette
) {
    let t = dMax(0.0, ctx.now - 1700000000.0)
    let fx = ctx.fx
    let wind = dClamp(fx.speedFrac * 0.85 + fx.warpSurge * 0.25, 0.0, 1.0)
    let gLean = dClamp((fx.loadOutFrac - fx.loadRegenFrac) * 1.25, -1.4, 1.4)
    let flutter = dSin(fx.ambientPhase * DASH_PI * 2.0)

    let burstPeriod = 7.4
    let bCycle = floorInt(t / burstPeriod)
    let bPhase = t - toDouble(bCycle) * burstPeriod
    let joyBurst = (bPhase > 4.7 && bPhase < 6.5) ? dSin(((bPhase - 4.7) / 1.8) * DASH_PI) : 0.0

    let breath = dSin(t * 1.34)
    let sway = dSin(t * 0.80)
    let swayDelayed = dSin(t * 0.80 - 0.60)

    let axWaist = 360.0 / 720.0
    let ayWaist = 612.0 / 1020.0
    let bodyCx = drawCx + sway * (drawW * 0.0060) + gLean * 1.2
    let bodyCy = drawTopY + ayWaist * drawH - breath * (drawH * 0.0040)
    let bodySx = 1.0 - 0.0032 * breath
    let bodySy = 1.0 + 0.0078 * breath
    let bodyRot = sway * 0.72 - gLean * 0.58

    let axHair = 348.0 / 720.0
    let ayHair = 320.0 / 1020.0
    let hairPos = bfChildJoint(bodyCx, bodyCy, axWaist, ayWaist, bodyRot, bodySx, bodySy, axHair, ayHair, drawW, drawH)
    let hairRot = bodyRot + dSin(t * 1.48) * (0.75 + 0.95 * wind) + flutter * (0.30 * wind)
    let hairSx = 1.0 + 0.022 * wind + 0.008 * dSin(t * 1.48 + 0.8)

    let axTail = 558.0 / 720.0
    let ayTail = 675.0 / 1020.0
    let tailPos = bfChildJoint(bodyCx, bodyCy, axWaist, ayWaist, bodyRot, bodySx, bodySy, axTail, ayTail, drawW, drawH)
    let tailRot = bodyRot + dSin(t * 1.64 - 0.5) * (5.2 + 3.4 * wind) + flutter * (0.95 * wind)

    let axNeck = 346.0 / 720.0
    let ayNeck = 200.0 / 1020.0
    let headPos = bfChildJoint(bodyCx, bodyCy, axWaist, ayWaist, bodyRot, bodySx, bodySy, axNeck, ayNeck, drawW, drawH)
    let headRot = bodyRot + swayDelayed * 1.55 + joyBurst * 1.15

    let flap = dSin(t * 1.88) * (2.8 + 2.2 * joyBurst + 1.4 * wind)
    let axFinL = 274.0 / 720.0
    let ayFinL = 156.0 / 1020.0
    let finLPos = bfChildJoint(headPos.x, headPos.y, axNeck, ayNeck, headRot, 1.0, 1.0, axFinL, ayFinL, drawW, drawH)
    let finLRot = headRot - flap

    let axFinR = 402.0 / 720.0
    let ayFinR = 134.0 / 1020.0
    let finRPos = bfChildJoint(headPos.x, headPos.y, axNeck, ayNeck, headRot, 1.0, 1.0, axFinR, ayFinR, drawW, drawH)
    let finRRot = headRot + flap

    let axAhoge = 312.0 / 720.0
    let ayAhoge = 38.0 / 1020.0
    let ahogePos = bfChildJoint(headPos.x, headPos.y, axNeck, ayNeck, headRot, 1.0, 1.0, axAhoge, ayAhoge, drawW, drawH)
    let ahogeRot = headRot + dSin(t * 2.22 - 0.4) * (4.2 + 2.6 * wind)

    let a = dClamp(alpha, 0.0, 1.0)
    canvas.drawImage(
        name: "bf2_hair_back",
        cx: hairPos.x, cy: hairPos.y, width: drawW, height: drawH,
        anchorX: axHair, anchorY: ayHair, rotationDeg: hairRot,
        scaleX: hairSx, scaleY: 1.0, alpha: a, additive: false
    )
    canvas.drawImage(
        name: "bf2_tail",
        cx: tailPos.x, cy: tailPos.y, width: drawW, height: drawH,
        anchorX: axTail, anchorY: ayTail, rotationDeg: tailRot,
        scaleX: 1.0, scaleY: 1.0, alpha: a, additive: false
    )
    canvas.drawImage(
        name: "bf2_body",
        cx: bodyCx, cy: bodyCy, width: drawW, height: drawH,
        anchorX: axWaist, anchorY: ayWaist, rotationDeg: bodyRot,
        scaleX: bodySx, scaleY: bodySy, alpha: a, additive: false
    )
    let headSprite = bfSelectT2HeadSprite(t, joyBurst)
    canvas.drawImage(
        name: headSprite,
        cx: headPos.x, cy: headPos.y, width: drawW, height: drawH,
        anchorX: axNeck, anchorY: ayNeck, rotationDeg: headRot,
        scaleX: 1.0, scaleY: 1.0, alpha: a, additive: false
    )
    canvas.drawImage(
        name: "bf2_fin_l",
        cx: finLPos.x, cy: finLPos.y, width: drawW, height: drawH,
        anchorX: axFinL, anchorY: ayFinL, rotationDeg: finLRot,
        scaleX: 1.0, scaleY: 1.0, alpha: a, additive: false
    )
    canvas.drawImage(
        name: "bf2_fin_r",
        cx: finRPos.x, cy: finRPos.y, width: drawW, height: drawH,
        anchorX: axFinR, anchorY: ayFinR, rotationDeg: finRRot,
        scaleX: 1.0, scaleY: 1.0, alpha: a, additive: false
    )
    canvas.drawImage(
        name: "bf2_ahoge",
        cx: ahogePos.x, cy: ahogePos.y, width: drawW, height: drawH,
        anchorX: axAhoge, anchorY: ayAhoge, rotationDeg: ahogeRot,
        scaleX: 1.0, scaleY: 1.0, alpha: a, additive: false
    )

    let gl2 = 0.5 + 0.5 * dSin(t * 2.1)
    let crL = bfChildJoint(headPos.x, headPos.y, axNeck, ayNeck, headRot, 1.0, 1.0, 268.0 / 720.0, 78.0 / 1020.0, drawW, drawH)
    let crR = bfChildJoint(headPos.x, headPos.y, axNeck, ayNeck, headRot, 1.0, 1.0, 396.0 / 720.0, 74.0 / 1020.0, drawW, drawH)
    bfDrawStar4(canvas, crL.x, crL.y, drawW * 0.020, drawW * 0.025, withAlpha(pal.gold, (0.52 + 0.35 * gl2) * a))
    bfDrawStar4(canvas, crR.x, crR.y, drawW * 0.020, drawW * 0.025, withAlpha(pal.pearl, (0.52 + 0.35 * (1.0 - gl2)) * a))
}

private func bfDrawT3Live2DRig(
    canvas: DashCanvas,
    drawCx: Double,
    drawTopY: Double,
    drawW: Double,
    drawH: Double,
    alpha: Double,
    ctx: DashThemeContext,
    pal: BigFishPalette
) {
    let t = dMax(0.0, ctx.now - 1700000000.0)
    let fx = ctx.fx
    let wind = dClamp(fx.speedFrac * 0.85 + fx.warpSurge * 0.25, 0.0, 1.0)
    let gLean = dClamp((fx.loadOutFrac - fx.loadRegenFrac) * 1.15, -1.3, 1.3)
    let flutter = dSin(fx.ambientPhase * DASH_PI * 2.0)

    let lev = dSin(t * 1.06)
    let sw3 = dSin(t * 0.66)
    let swDelayed = dSin(t * 0.66 - 0.60)
    let sc3 = 1.0 + 0.0065 * dSin(t * 1.18)

    let axWaist = 360.0 / 720.0
    let ayWaist = 572.0 / 1020.0
    let bodyCx = drawCx + sw3 * (drawW * 0.0055) + gLean * 1.0
    let bodyCy = drawTopY + ayWaist * drawH - lev * (drawH * 0.0065)
    let bodyRot = sw3 * 0.55 - gLean * 0.45

    let axHair = 360.0 / 720.0
    let ayHair = 340.0 / 1020.0
    let hairPos = bfChildJoint(bodyCx, bodyCy, axWaist, ayWaist, bodyRot, sc3, sc3, axHair, ayHair, drawW, drawH)
    let hairRot = bodyRot + dSin(t * 1.36) * (0.45 + 0.55 * wind)
    let hairSx = sc3 * (1.0 + 0.020 * wind + 0.009 * dSin(t * 1.36 + 0.8))

    let axTail = 618.0 / 720.0
    let ayTail = 725.0 / 1020.0
    let tailPos = bfChildJoint(bodyCx, bodyCy, axWaist, ayWaist, bodyRot, sc3, sc3, axTail, ayTail, drawW, drawH)
    let tailRot = bodyRot + dSin(t * 1.56 - 0.5) * (4.6 + 2.8 * wind) + flutter * (0.80 * wind)

    let axScep = 362.0 / 720.0
    let ayScep = 440.0 / 1020.0
    let scepPos = bfChildJoint(bodyCx, bodyCy, axWaist, ayWaist, bodyRot, sc3, sc3, axScep, ayScep, drawW, drawH)
    let scepDy = -dSin(t * 1.24 - 0.35) * (drawH * 0.0042)
    let scepRot = bodyRot + dSin(t * 1.24 - 0.35) * 0.55

    let axNeck = 360.0 / 720.0
    let ayNeck = 188.0 / 1020.0
    let headPos = bfChildJoint(bodyCx, bodyCy, axWaist, ayWaist, bodyRot, sc3, sc3, axNeck, ayNeck, drawW, drawH)
    let headDy = dSin(t * 1.24) * (drawH * 0.0022)
    let headRot = bodyRot + swDelayed * 0.72

    let flap = dSin(t * 1.72) * (2.2 + 1.4 * wind)
    let axFinL = 310.0 / 720.0
    let ayFinL = 152.0 / 1020.0
    let finLPos = bfChildJoint(bodyCx, bodyCy, axWaist, ayWaist, bodyRot, sc3, sc3, axFinL, ayFinL, drawW, drawH)
    let finLRot = bodyRot - flap

    let axFinR = 412.0 / 720.0
    let ayFinR = 146.0 / 1020.0
    let finRPos = bfChildJoint(bodyCx, bodyCy, axWaist, ayWaist, bodyRot, sc3, sc3, axFinR, ayFinR, drawW, drawH)
    let finRRot = bodyRot + flap

    let axAhoge = 358.0 / 720.0
    let ayAhoge = 28.0 / 1020.0
    let ahogePos = bfChildJoint(bodyCx, bodyCy, axWaist, ayWaist, bodyRot, sc3, sc3, axAhoge, ayAhoge, drawW, drawH)
    let ahogeRot = bodyRot + dSin(t * 2.05 - 0.4) * (3.8 + 2.4 * wind)

    let a = dClamp(alpha, 0.0, 1.0)
    canvas.drawImage(
        name: "bf3_hair_back",
        cx: hairPos.x, cy: hairPos.y, width: drawW, height: drawH,
        anchorX: axHair, anchorY: ayHair, rotationDeg: hairRot,
        scaleX: hairSx, scaleY: sc3, alpha: a, additive: false
    )
    canvas.drawImage(
        name: "bf3_tail",
        cx: tailPos.x, cy: tailPos.y, width: drawW, height: drawH,
        anchorX: axTail, anchorY: ayTail, rotationDeg: tailRot,
        scaleX: sc3, scaleY: sc3, alpha: a, additive: false
    )
    canvas.drawImage(
        name: "bf3_body",
        cx: bodyCx, cy: bodyCy, width: drawW, height: drawH,
        anchorX: axWaist, anchorY: ayWaist, rotationDeg: bodyRot,
        scaleX: sc3, scaleY: sc3, alpha: a, additive: false
    )
    canvas.drawImage(
        name: "bf3_scepter",
        cx: scepPos.x, cy: scepPos.y + scepDy, width: drawW, height: drawH,
        anchorX: axScep, anchorY: ayScep, rotationDeg: scepRot,
        scaleX: sc3, scaleY: sc3, alpha: a, additive: false
    )
    let headSprite = bfSelectT3HeadSprite(t)
    canvas.drawImage(
        name: headSprite,
        cx: headPos.x, cy: headPos.y + headDy, width: drawW, height: drawH,
        anchorX: axNeck, anchorY: ayNeck, rotationDeg: headRot,
        scaleX: sc3, scaleY: sc3, alpha: a, additive: false
    )
    canvas.drawImage(
        name: "bf3_fin_l",
        cx: finLPos.x, cy: finLPos.y, width: drawW, height: drawH,
        anchorX: axFinL, anchorY: ayFinL, rotationDeg: finLRot,
        scaleX: sc3, scaleY: sc3, alpha: a, additive: false
    )
    canvas.drawImage(
        name: "bf3_fin_r",
        cx: finRPos.x, cy: finRPos.y, width: drawW, height: drawH,
        anchorX: axFinR, anchorY: ayFinR, rotationDeg: finRRot,
        scaleX: sc3, scaleY: sc3, alpha: a, additive: false
    )
    canvas.drawImage(
        name: "bf3_ahoge",
        cx: ahogePos.x, cy: ahogePos.y, width: drawW, height: drawH,
        anchorX: axAhoge, anchorY: ayAhoge, rotationDeg: ahogeRot,
        scaleX: sc3, scaleY: sc3, alpha: a, additive: false
    )

    let sunBloom = 0.5 + 0.5 * dSin(t * 2.30)
    let scepterGem = bfChildJoint(scepPos.x, scepPos.y + scepDy, axScep, ayScep, scepRot, sc3, sc3, 361.0 / 720.0, 260.0 / 1020.0, drawW, drawH)
    let sr = drawW * (0.038 + 0.016 * sunBloom)
    canvas.drawRadialGlow(cx: scepterGem.x, cy: scepterGem.y, radius: sr * 2.5, innerColor: withAlpha(pal.secondary, 0.44 * a), outerColor: withAlpha(pal.primary, 0.0))
    bfDrawStar4(canvas, scepterGem.x, scepterGem.y, sr * 0.82, sr * 1.12, withAlpha(pal.pearl, (0.52 + 0.36 * sunBloom) * a))
}

public func drawBigFishTheme(
    canvas: DashCanvas,
    powerFX: PowerFXState,
    reactiveFX: ReactiveThemeState,
    s: TelemetrySnapshot
) {
    let ctx = beginReactiveThemeFrame(
        themeKey: "bigfish",
        canvas: canvas,
        state: reactiveFX,
        powerFX: powerFX,
        s: s
    )
    let pal = bfMakePalette(ctx.fx)
    let themePal = bfMakeThemePalette(pal)
    let stage = resolveResponsiveStage(ctx: ctx, policy: UpperLayoutPolicy.expandHeroWhenNoNav)
    let sp = ctx.screen
    let m = ctx.metrics

    let wr = stage.workRect
    let dockH = dClamp(wr.height * 0.138, mHy(m, 34.0), mHy(m, 58.0))
    let dockTopY = wr.maxY - dockH
    let headerH = mHy(m, 30.0)
    let headerTopY = wr.minY + mHy(m, 6.5)
    let stageTopY = headerTopY + headerH + mHy(m, 4.0)
    let stageBotY = dockTopY - mHy(m, 6.0)
    let breath = 0.5 + 0.5 * dSin(ctx.now * 2.0 * DASH_PI * 0.46)
    let pulse = 0.5 + 0.5 * dSin(ctx.now * 2.0 * DASH_PI * 1.85)

    // Coexisting Reactor Box + Tall Live2D Character Box (Character is NEVER occluded when Navigation mounts!)
    let heroR = stage.upperHeroSlot.rect
    let charRatio = dLerp(0.41, 0.43, stage.navMixEase)
    var charX0 = heroR.maxX - heroR.width * charRatio
    var charX1 = heroR.maxX
    var dialX0 = heroR.minX
    var dialX1 = charX0 - mWx(m, 6.0)

    if !stage.navDockedLeft {
        charX0 = heroR.minX
        charX1 = heroR.minX + heroR.width * charRatio
        dialX0 = charX1 + mWx(m, 6.0)
        dialX1 = heroR.maxX
    }

    if sp.floatingAnchor == KeepoutAnchor.bottomRight {
        if let fk = sp.floatingKeepout {
            charX1 = dMin(charX1, fk.minX - mWx(m, 6.0))
            dialX1 = dMin(dialX1, charX0 - mWx(m, 4.0))
        }
    }

    let charBox = DashRect(x: charX0, y: stageTopY - mHy(m, 4.0), width: dMax(64.0, charX1 - charX0), height: dMax(80.0, stageBotY - (stageTopY - mHy(m, 4.0))))
    let dialBox = DashRect(x: dialX0, y: stageTopY, width: dMax(80.0, dialX1 - dialX0), height: dMax(80.0, stageBotY - stageTopY))

    // 1. Full-screen ambient scene + Unclipped Awakening Wings BEFORE clipOutKeepouts() (exact FireflyTheme Spec v3.3 §2.1 architecture!)
    canvas.fillRect(rect: DashRect(x: 0.0, y: 0.0, width: sp.width, height: sp.height), color: pal.bgDeep)
    bfDrawAmbientScene(canvas: canvas, dockTopY: dockTopY, dialBox: dialBox, charBox: charBox, navDockedLeft: stage.navDockedLeft, ctx: ctx, pal: pal, breath: breath, pulse: pulse)

    // 2. Strictly clip all HUD elements, reactor, Live2D character, sparkline pod, dock & navigation outside keep-outs
    canvas.save()
    canvas.clipOutKeepouts()

    // 3. Top Cockpit Header Strip
    bfDrawTopHeader(canvas: canvas, heroR: heroR, topY: headerTopY, height: headerH, ctx: ctx, pal: pal)

    // 4. Pluggable Amap Navigation Viewport + Under-Nav Telemetry Wing
    drawNavViewportWidget(
        canvas: canvas,
        slot: stage.navSlot,
        slideOffsetX: stage.navSlideOffsetX,
        ctx: ctx,
        pal: themePal,
        frameStyle: NavFrameStyle.seamlessVignette
    )
    if stage.navSlot.isVisible {
        let nr = stage.navSlot.rect
        let underTop = nr.maxY + mHy(m, 8.0)
        if stageBotY - underTop >= mHy(m, 46.0) {
            let underRect = DashRect(x: nr.minX + mWx(m, 8.0), y: underTop, width: nr.width - mWx(m, 16.0), height: stageBotY - underTop)
            bfDrawUnderOverlayTelemetry(canvas: canvas, rect: underRect, alpha: stage.navSlot.alpha, ctx: ctx, pal: pal)
        }
    }

    // 5. Tall HD Multi-Part Live2D Character Stage (ALWAYS VISIBLE)
    bfDrawCharacterStage(canvas: canvas, box: charBox, navDockedLeft: stage.navDockedLeft, ctx: ctx, pal: pal, breath: breath)

    // 6. Grand Multi-Ring Speed + Power/G Reactor Dial
    bfDrawReactorDial(canvas: canvas, box: dialBox, ctx: ctx, pal: pal, breath: breath, pulse: pulse)

    // 7. Side Live Velocity Sparkline & Segmented Battery Pod
    bfDrawSideSparklinePod(canvas: canvas, stageBotY: stageBotY, stage: stage, ctx: ctx, pal: pal)

    // 8. Full-Width Frameless Bottom Telemetry Dock
    let dockX0 = stage.lowerLeftSlot.rect.minX
    let dockX1 = stage.lowerRightSlot.rect.maxX
    let dockRect = DashRect(x: dockX0, y: dockTopY, width: dMax(140.0, dockX1 - dockX0), height: dockH - mHy(m, 3.0))
    bfDrawBottomDock(canvas: canvas, rect: dockRect, ctx: ctx, pal: pal, themePal: themePal)

    canvas.restore()
}

private func bfDrawAmbientScene(
    canvas: DashCanvas,
    dockTopY: Double,
    dialBox: DashRect,
    charBox: DashRect,
    navDockedLeft: Bool,
    ctx: DashThemeContext,
    pal: BigFishPalette,
    breath: Double,
    pulse: Double
) {
    let sp = ctx.screen
    let m = ctx.metrics
    let fx = ctx.fx
    let fullRect = DashRect(x: 0.0, y: 0.0, width: sp.width, height: sp.height)
    let accent = bfReactiveAccent(fx, pal)

    canvas.save()
    canvas.clipRect(rect: fullRect)

    canvas.fillLinearGradient(
        rect: fullRect,
        x1: 0.0, y1: 0.0, x2: sp.width, y2: sp.height,
        colors: [pal.bgSkyA, pal.bgSkyB, pal.bgSkyC],
        locations: [0.0, 0.48, 1.0]
    )

    for gIdx in 1..<6 {
        let gy = sp.height * (toDouble(gIdx) / 6.0)
        canvas.drawLine(x1: 0.0, y1: gy, x2: sp.width, y2: gy, color: withAlpha(pal.mist, 0.035), width: 1.0, cap: DashLineCap.butt)
    }

    let haloAlpha = 0.24 + 0.18 * fx.warpSurge + 0.06 * breath + 0.14 * fx.redlineGlow * pulse
    canvas.drawRadialGradient(
        cx: dialBox.midX, cy: dialBox.midY, radius: dMax(sp.width, sp.height) * 0.46,
        colors: [
            withAlpha(accent, dMin(0.38, haloAlpha)),
            withAlpha(pal.primary, dMin(0.20, haloAlpha * 0.50)),
            withAlpha(pal.bgDeep, 0.0)
        ],
        locations: [0.0, 0.45, 1.0]
    )
    canvas.drawRadialGlow(
        cx: charBox.midX, cy: charBox.midY, radius: sp.height * 0.48,
        innerColor: withAlpha(pal.secondary, 0.24 + 0.12 * fx.warpSurge),
        outerColor: withAlpha(pal.secondary, 0.0)
    )
    canvas.drawRadialGlow(
        cx: sp.width * 0.88, cy: sp.height * 0.14, radius: sp.width * 0.30,
        innerColor: withAlpha(pal.primary, 0.18 + 0.08 * breath),
        outerColor: withAlpha(pal.primary, 0.0)
    )

    let slashCos = 0.9205
    let slashSin = -0.3907
    let perpX = -slashSin
    let perpY = slashCos
    for i in 0..<8 {
        let seedX = hashUnit(i, 23)
        let seedY = hashUnit(i, 53)
        let seedL = hashUnit(i, 89)
        let travel = dRem(seedX + fx.starPhase * (0.55 + 0.55 * seedL), 1.0)
        let sx = (travel * 1.30 - 0.15) * sp.width
        let sy = (0.04 + seedY * 0.72) * sp.height
        let halfLen = mPx(m, 30.0 + 68.0 * seedL) * (0.65 + 0.65 * fx.warpSurge)
        let halfW = mPx(m, 1.1 + 1.6 * seedL)
        let fade = dClamp(travel / 0.15, 0.0, 1.0) * dClamp((1.0 - travel) / 0.15, 0.0, 1.0)
        let deckDim = sy > dockTopY ? 0.18 : 1.0
        let streakCol = (i % 3 == 0) ? pal.tertiary : ((i % 3 == 1) ? pal.primary : pal.secondary)
        let alpha = fade * (0.14 + 0.28 * fx.warpSurge) * deckDim

        if alpha > 0.02 {
            let p = DashPath()
            p.moveTo(sx - slashCos * halfLen, sy - slashSin * halfLen)
            p.lineTo(sx + perpX * halfW, sy + perpY * halfW)
            p.lineTo(sx + slashCos * halfLen, sy + slashSin * halfLen)
            p.lineTo(sx - perpX * halfW, sy - perpY * halfW)
            p.close()
            canvas.fillPath(path: p, color: withAlpha(streakCol, alpha))
        }
    }

    // Rising crystal-clear deep-sea bubbles across the full ocean canvas
    for bIdx in 0..<18 {
        let u0 = hashUnit(bIdx, 149)
        let v0 = hashUnit(bIdx, 271)
        let sz = hashUnit(bIdx, 397)
        let spdK = 0.28 + 0.55 * hashUnit(bIdx, 487)
        let rise = dRem(v0 + fx.warpPhase * 0.35 * spdK + dRem(ctx.now * 0.055 * spdK, 1.0), 1.0)
        let bx = u0 * sp.width + dSin(ctx.now * 1.8 + toDouble(bIdx) * 1.3) * mPx(m, 8.0)
        let by = (1.0 - rise) * (sp.height + mPx(m, 24.0)) - mPx(m, 12.0)
        let br = mPx(m, 3.0 + 6.4 * sz)
        let dim = by > dockTopY ? 0.18 : 1.0
        let bAlpha = (0.22 + 0.30 * sz) * dim
        canvas.drawArc(cx: bx, cy: by, radius: br, startDeg: 0.0, endDeg: 360.0, color: withAlpha(pal.secondary, bAlpha), lineWidth: mLine(m, 1.4), cap: DashLineCap.round)
        canvas.fillCircle(cx: bx - br * 0.34, cy: by - br * 0.34, radius: dMax(1.0, br * 0.22), color: withAlpha(pal.pearl, bAlpha * 1.15))
    }

    for sIdx in 0..<20 {
        let sx = (0.03 + 0.94 * hashUnit(sIdx, 503)) * sp.width
        let sy = (0.03 + 0.92 * hashUnit(sIdx, 607)) * sp.height
        let twinkle = 0.35 + 0.65 * (0.5 + 0.5 * dSin(ctx.now * (2.1 + 2.2 * hashUnit(sIdx, 709)) + toDouble(sIdx) * 1.7))
        let rStar = mPx(m, 2.5 + 4.8 * hashUnit(sIdx, 809)) * (0.72 + 0.38 * twinkle)
        let deckDim = sy > dockTopY ? 0.18 : 1.0
        let col = (sIdx % 3 == 0) ? pal.pearl : ((sIdx % 3 == 1) ? pal.secondary : pal.gold)
        bfDrawStar4(canvas, sx, sy, rStar, rStar * 1.16, withAlpha(col, (0.26 + 0.52 * twinkle) * deckDim))
    }

    let scrimTop = dockTopY - mHy(m, 10.0)
    canvas.fillLinearGradient(
        rect: DashRect(x: 0.0, y: scrimTop, width: sp.width, height: sp.height - scrimTop),
        x1: sp.width * 0.5, y1: scrimTop, x2: sp.width * 0.5, y2: sp.height,
        colors: [withAlpha(pal.bgDeep, 0.0), withAlpha(pal.bgDeep, 0.78), withAlpha(pal.bgDeep, 0.92)],
        locations: [0.0, 0.35, 1.0]
    )

    // --- dsh-theme-rheostat 3-Tier Heating & Golden Cloud-Sea Sanctuary Evolution ---
    let w2 = fx.rheoW2
    let w3 = fx.rheoW3
    let sacredHeat = dClamp(w2 * 0.42 + w3, 0.0, 1.0)
    let tLoc = dMax(0.0, ctx.now - 1700000000.0)

    if sacredHeat > 0.02 {
        let warmCol = mixColor(pal.primary, pal.gold, w3 * 0.78)
        canvas.drawRadialGlow(
            cx: charBox.midX, cy: charBox.minY + charBox.height * 0.48,
            radius: charBox.height * (0.52 + 0.38 * sacredHeat),
            innerColor: withAlpha(warmCol, 0.14 + 0.28 * sacredHeat + 0.05 * pulse),
            outerColor: withAlpha(warmCol, 0.0)
        )
        let ribbonSway = dSin(tLoc * 1.15) * mWx(m, 10.0)
        for rIdx in 0..<3 {
            let off = toDouble(rIdx) * mWx(m, 22.0)
            let ph = tLoc * 1.25 + toDouble(rIdx) * 1.1
            let rp = DashPath()
            let rx0 = charBox.midX - charBox.width * 0.42 + off * 0.7
            let ry0 = dockTopY - mHy(m, 4.0)
            let rcx = charBox.midX - charBox.width * 0.10 + ribbonSway + dSin(ph) * mWx(m, 10.0)
            let rcy = charBox.midY - off * 0.35
            let rx1 = charBox.midX + charBox.width * 0.48 - off * 0.4
            let ry1 = charBox.minY + mHy(m, 20.0) + off * 0.65 + dCos(ph) * mHy(m, 7.0)
            rp.moveTo(rx0, ry0)
            rp.quadTo(rcx, rcy, rx1, ry1)
            let rCol = rIdx == 2 ? pal.gold : mixColor(pal.primary, pal.secondary, 0.5)
            canvas.strokePath(
                path: rp,
                color: withAlpha(rCol, (0.05 + 0.20 * sacredHeat) * (1.0 - toDouble(rIdx) * 0.22)),
                lineWidth: mLine(m, 5.5 + 5.0 * sacredHeat - toDouble(rIdx) * 1.4),
                cap: DashLineCap.round, join: DashLineJoin.round, dash: nil
            )
        }
    }

    // Tier 3 Heavenly Cloud-Sea Volumetric Sunbeams!
    if w3 > 0.02 {
        for bIdx in 0..<5 {
            let spread = (toDouble(bIdx) - 2.0) * sp.width * 0.095
            let bxTop = charBox.midX + spread * 0.35
            let bxBot = charBox.midX + spread * 1.45
            let bwTop = mWx(m, 20.0)
            let bwBot = mWx(m, 52.0)
            let ray = DashPath()
            ray.moveTo(bxTop - bwTop * 0.5, 0.0)
            ray.lineTo(bxTop + bwTop * 0.5, 0.0)
            ray.lineTo(bxBot + bwBot * 0.5, dockTopY)
            ray.lineTo(bxBot - bwBot * 0.5, dockTopY)
            ray.close()
            let rayCol = bIdx % 2 == 0 ? pal.gold : pal.pearl
            canvas.fillPath(path: ray, color: withAlpha(rayCol, w3 * (0.058 + 0.026 * breath)))
        }
    }

    if sacredHeat > 0.12 {
        let fk = (sacredHeat - 0.12) / 0.88
        for fIdx in 0..<10 {
            let fu = hashUnit(fIdx, 911)
            let fv = hashUnit(fIdx, 977)
            let rise = dRem(fv + fx.warpPhase * (0.36 + 0.30 * fu) + dRem(tLoc * 0.065, 1.0), 1.0)
            let fxPos = (0.08 + 0.86 * fu) * sp.width + dSin(tLoc * 1.4 + toDouble(fIdx)) * mWx(m, 8.0)
            let fyPos = (1.0 - rise) * sp.height
            let fLen = mPx(m, 6.5 + 7.5 * fu) * (0.75 + 0.45 * fk)
            let fFade = dClamp(rise / 0.15, 0.0, 1.0) * dClamp((1.0 - rise) / 0.15, 0.0, 1.0)
            let fCol = (fIdx % 2 == 0) ? pal.gold : pal.tertiary
            bfDrawStar4(canvas, fxPos, fyPos, fLen * 0.68, fLen, withAlpha(fCol, fFade * (0.18 + 0.44 * fk) * (fyPos > dockTopY ? 0.20 : 1.0)))
        }
    }

    let edgeStr = dMax(w3 * 0.85, dClamp(fx.redlineGlow, 0.0, 1.0))
    if edgeStr > 0.01 {
        let eAlpha = edgeStr * (0.14 + 0.10 * pulse)
        let eCol = mixColor(mixColor(pal.primary, pal.gold, w3 * 0.80), pal.crimson, fx.redlineGlow * 0.55)
        let ew = mWx(m, 52.0)
        let eh = mHy(m, 38.0)
        canvas.fillLinearGradient(rect: DashRect(x: 0.0, y: 0.0, width: ew, height: sp.height), x1: 0.0, y1: 0.0, x2: ew, y2: 0.0, colors: [withAlpha(eCol, eAlpha), withAlpha(eCol, 0.0)])
        canvas.fillLinearGradient(rect: DashRect(x: sp.width - ew, y: 0.0, width: ew, height: sp.height), x1: sp.width, y1: 0.0, x2: sp.width - ew, y2: 0.0, colors: [withAlpha(eCol, eAlpha), withAlpha(eCol, 0.0)])
        canvas.fillLinearGradient(rect: DashRect(x: 0.0, y: 0.0, width: sp.width, height: eh), x1: 0.0, y1: 0.0, x2: 0.0, y2: eh, colors: [withAlpha(eCol, eAlpha * 0.76), withAlpha(eCol, 0.0)])
        canvas.fillLinearGradient(rect: DashRect(x: 0.0, y: sp.height - eh, width: sp.width, height: eh), x1: 0.0, y1: sp.height, x2: 0.0, y2: sp.height - eh, colors: [withAlpha(eCol, eAlpha * 0.85), withAlpha(eCol, 0.0)])
    }

    canvas.restore()
}

private func bfDrawTopHeader(
    canvas: DashCanvas,
    heroR: DashRect,
    topY: Double,
    height: Double,
    ctx: DashThemeContext,
    pal: BigFishPalette
) {
    let m = ctx.metrics
    let s = ctx.s
    let cy = topY + height * 0.48
    let x0 = heroR.minX + mWx(m, 4.0)
    let x1 = heroR.maxX - mWx(m, 4.0)
    let spanW = x1 - x0

    // Left: Official Brand Icon (Gemini Sparkle / DeepSeek Whale / Claude Sunburst) + Crisp Brand Wordmark!
    let iconSz = mHy(m, 19.0)
    let iconCx = x0 + iconSz * 0.52
    canvas.drawRadialGlow(
        cx: iconCx, cy: cy, radius: iconSz * 0.85,
        innerColor: withAlpha(pal.primary, 0.36),
        outerColor: withAlpha(pal.primary, 0.0)
    )
    canvas.drawImage(
        name: "logo_deepseek",
        cx: iconCx, cy: cy, width: iconSz, height: iconSz,
        anchorX: 0.5, anchorY: 0.5, rotationDeg: 0.0,
        scaleX: 1.0, scaleY: 1.0, alpha: 1.0, additive: false
    )

    if spanW >= mWx(m, 168.0) {
        canvas.drawText(
            text: "DEEPSEEK",
            x: x0 + iconSz + mWx(m, 7.5),
            y: cy,
            size: mSp(m, 14.0),
            weight: DashFontWeight.heavy,
            color: pal.pearl,
            align: DashTextAlign.left,
            glowColor: withAlpha(pal.primary, 0.40),
            kern: 1.2
        )
    }

    let clockStr = snapshotClockText(s)
    canvas.drawText(
        text: clockStr,
        x: x1,
        y: cy,
        size: mSp(m, 18.5),
        weight: DashFontWeight.heavy,
        color: pal.pearl,
        align: DashTextAlign.right,
        monoDigits: true,
        glowColor: withAlpha(pal.primary, 0.36)
    )
    let clockW = mWx(m, 56.0)
    bfDrawStar4(canvas, x1 - clockW, cy, mPx(m, 3.8), mPx(m, 3.8), pal.gold)

    if spanW >= mWx(m, 252.0) {
        let src = sourceIndicator(s: s, darkStyle: true)
        let srcRight = x1 - clockW - mWx(m, 10.0)
        canvas.drawText(
            text: src.label,
            x: srcRight,
            y: cy,
            size: mSp(m, 12.0),
            weight: DashFontWeight.bold,
            color: pal.mist,
            align: DashTextAlign.right,
            monoDigits: true
        )
        let srcSz = mSp(m, 12.0)
        var estEm = 4.45
        if s.telemetrySource == TelemetrySource.externalController && s.bleConnected {
            estEm = 4.20
        } else if s.telemetrySource == TelemetrySource.vehicleBLE && s.bleConnected {
            estEm = 4.45
        } else if s.isSimulated {
            estEm = 4.20
        } else if s.hasGPSFix {
            estEm = toDouble(strLen(src.label)) * 0.68
        } else {
            estEm = 5.50
        }
        let approxLblW = estEm * srcSz
        canvas.fillCircle(cx: srcRight - approxLblW - mWx(m, 7.5), cy: cy, radius: mPx(m, 3.3), color: src.color)
    }

    let lineY = topY + height
    canvas.fillLinearGradient(
        rect: DashRect(x: x0, y: lineY - 1.0, width: dMax(40.0, spanW), height: mLine(m, 1.6)),
        x1: x0, y1: lineY, x2: x1, y2: lineY,
        colors: [withAlpha(pal.primary, 0.78), withAlpha(pal.secondary, 0.45), withAlpha(pal.tertiary, 0.12)],
        locations: [0.0, 0.55, 1.0]
    )
}

private func bfDrawReactorDial(
    canvas: DashCanvas,
    box: DashRect,
    ctx: DashThemeContext,
    pal: BigFishPalette,
    breath: Double,
    pulse: Double
) {
    let m = ctx.metrics
    let fx = ctx.fx
    let s = ctx.s
    let cx = box.midX
    let cy = box.minY + box.height * 0.462
    let maxR = dMax(mPx(m, 40.0), dMin(box.width * 0.45, box.height * 0.418))
    let ringR = maxR * 0.90
    let startDeg = 132.0
    let sweep = 276.0
    let maxScale = dMax(25.0, s.maxScaleKmh)
    let frac = dClamp(fx.speedFrac, 0.0, 1.0)

    canvas.drawRadialGradient(
        cx: cx, cy: cy, radius: maxR * 1.06,
        colors: [pal.dialCore, withAlpha(pal.bgSkyA, 0.76), withAlpha(pal.bgDeep, 0.0)],
        locations: [0.0, 0.74, 1.0]
    )

    canvas.drawArc(
        cx: cx, cy: cy, radius: maxR,
        startDeg: startDeg, endDeg: startDeg + sweep,
        color: withAlpha(pal.primary, 0.28), lineWidth: mLine(m, 1.6), cap: DashLineCap.round
    )
    let locks: [Double] = [132.0, 224.0, 316.0, 408.0]
    for bDeg in locks {
        canvas.drawArc(
            cx: cx, cy: cy, radius: maxR,
            startDeg: bDeg - 4.5, endDeg: bDeg + 4.5,
            color: withAlpha(pal.secondary, 0.88), lineWidth: mLine(m, 3.0), cap: DashLineCap.butt
        )
    }

    let segments = 42
    let segSpan = sweep / toDouble(segments)
    let exactLit = frac * toDouble(segments)
    let fullLit = floorInt(exactLit)
    let partial = exactLit - toDouble(fullLit)
    let ringW = dMax(mLine(m, 8.0), ringR * 0.118)

    for i in 0..<segments {
        let a0 = startDeg + toDouble(i) * segSpan + 0.9
        let a1 = startDeg + toDouble(i + 1) * segSpan - 0.9
        let t = toDouble(i + 1) / toDouble(segments)
        let col = bfHeatColor(t, pal, 1.0)

        if i < fullLit {
            let headBoost = toDouble(iMax(0, 5 - (fullLit - 1 - i))) / 5.0
            canvas.drawArc(cx: cx, cy: cy, radius: ringR, startDeg: a0, endDeg: a1, color: withAlpha(col, 0.18 + 0.18 * headBoost), lineWidth: ringW * 1.75, cap: DashLineCap.butt)
            canvas.drawArc(cx: cx, cy: cy, radius: ringR, startDeg: a0, endDeg: a1, color: lightenColor(col, headBoost * 0.42), lineWidth: ringW, cap: DashLineCap.butt)
        } else if i == fullLit && partial > 0.02 {
            canvas.drawArc(cx: cx, cy: cy, radius: ringR, startDeg: a0, endDeg: a1, color: withAlpha(pal.mist, 0.10), lineWidth: ringW, cap: DashLineCap.butt)
            canvas.drawArc(cx: cx, cy: cy, radius: ringR, startDeg: a0, endDeg: a1, color: withAlpha(lightenColor(col, 0.35), partial), lineWidth: ringW, cap: DashLineCap.butt)
        } else {
            let isRed = t > 0.85
            canvas.drawArc(cx: cx, cy: cy, radius: ringR, startDeg: a0, endDeg: a1, color: isRed ? withAlpha(pal.crimson, 0.24) : withAlpha(pal.mist, 0.10), lineWidth: ringW, cap: DashLineCap.butt)
        }
    }

    if s.speedKmh > 0.3 {
        let tipRad = (startDeg + frac * sweep) * DASH_PI / 180.0
        let tx = cx + dCos(tipRad) * ringR
        let ty = cy + dSin(tipRad) * ringR
        let tipCol = bfHeatColor(frac, pal, 1.0)
        canvas.drawRadialGlow(cx: tx, cy: ty, radius: ringW * 1.9, innerColor: withAlpha(tipCol, 0.85), outerColor: withAlpha(tipCol, 0.0))
        bfDrawStar4(canvas, tx, ty, ringW * 0.56, ringW * 0.56, pal.pearl)
    }

    let maxInt = toInt(maxScale)
    let stepVal = maxInt == 25 ? 5 : (maxInt > 85 ? 20 : 10)
    let showScaleNums = ringR >= mPx(m, 88.0)
    var v = 0
    while v <= maxInt {
        let t = toDouble(v) / toDouble(iMax(1, maxInt))
        let deg = startDeg + t * sweep
        let rad = deg * DASH_PI / 180.0
        let ca = dCos(rad)
        let sa = dSin(rad)
        let lit = v <= roundInt(s.speedKmh)
        let rOuter = ringR - ringW * 0.68
        let rInner = rOuter - (v % 20 == 0 ? mPx(m, 6.5) : mPx(m, 3.8))
        canvas.drawLine(
            x1: cx + ca * rOuter, y1: cy + sa * rOuter,
            x2: cx + ca * rInner, y2: cy + sa * rInner,
            color: lit ? pal.secondary : withAlpha(pal.mist, 0.32),
            width: v % 20 == 0 ? mLine(m, 1.8) : mLine(m, 1.3),
            cap: DashLineCap.round
        )
        if showScaleNums && (v % 20 == 0 || v == maxInt) {
            let rNum = rInner - mPx(m, 9.5)
            canvas.drawText(
                text: "\(v)",
                x: cx + ca * rNum,
                y: cy + sa * rNum,
                size: mSp(m, 11.0),
                weight: DashFontWeight.bold,
                color: lit ? pal.pearl : withAlpha(pal.mist, 0.52),
                align: DashTextAlign.center,
                monoDigits: true
            )
        }
        v += stepVal
    }

    let innerR = ringR * 0.68
    let innerStart = 148.0
    let innerSweep = 244.0
    canvas.drawArc(
        cx: cx, cy: cy, radius: innerR,
        startDeg: innerStart, endDeg: innerStart + innerSweep,
        color: withAlpha(pal.mist, 0.12), lineWidth: mLine(m, 4.0), cap: DashLineCap.round
    )

    let pm = fx.powerMix
    let gm = 1.0 - pm
    if pm > 0.02 {
        if fx.loadRegenFrac > 0.02 {
            let span = dMax(4.0, fx.loadRegenFrac * innerSweep * 0.78)
            canvas.drawArc(cx: cx, cy: cy, radius: innerR, startDeg: innerStart, endDeg: innerStart + span, color: withAlpha(pal.mint, 0.90 * pm), lineWidth: mLine(m, 4.2), cap: DashLineCap.round)
        } else if fx.loadOutFrac > 0.02 {
            let span = dMax(4.0, fx.loadOutFrac * innerSweep)
            let pCol = fx.loadOutFrac > 0.78 ? pal.crimson : pal.gold
            canvas.drawArc(cx: cx, cy: cy, radius: innerR, startDeg: innerStart, endDeg: innerStart + span, color: withAlpha(pCol, 0.90 * pm), lineWidth: mLine(m, 4.2), cap: DashLineCap.round)
        }
    }
    if gm > 0.02 {
        let midDeg = 270.0
        let gNorm = dClamp(s.longitudinalG / 0.45, -1.0, 1.0)
        if dAbs(gNorm) > 0.03 {
            let span = gNorm * (innerSweep * 0.46)
            let a0 = span >= 0.0 ? midDeg : (midDeg + span)
            let a1 = span >= 0.0 ? (midDeg + span) : midDeg
            let gCol = gNorm >= 0.0 ? pal.tertiary : pal.crimson
            canvas.drawArc(cx: cx, cy: cy, radius: innerR, startDeg: a0, endDeg: a1, color: withAlpha(gCol, 0.92 * gm), lineWidth: mLine(m, 4.2), cap: DashLineCap.round)
        }
    }

    let rotRing = dRem(ctx.now * (14.0 + 36.0 * frac), 360.0)
    canvas.drawArc(cx: cx, cy: cy, radius: innerR * 0.88, startDeg: rotRing, endDeg: rotRing + 54.0, color: withAlpha(pal.secondary, 0.34), lineWidth: mLine(m, 1.4), cap: DashLineCap.round)
    canvas.drawArc(cx: cx, cy: cy, radius: innerR * 0.88, startDeg: rotRing + 180.0, endDeg: rotRing + 234.0, color: withAlpha(pal.primary, 0.34), lineWidth: mLine(m, 1.4), cap: DashLineCap.round)

    let spdInt = iMax(0, roundInt(s.speedKmh))
    let spdStr = "\(spdInt)"
    let digits = strLen(spdStr)
    let baseHero = ringR * (digits >= 3 ? 0.64 : 0.76)
    let heroSize = dClamp(baseHero, mSp(m, 46.0), mSp(m, 96.0))
    let speedY = cy - ringR * 0.08
    let glowCol = fx.redlineGlow > 0.28 ? pal.crimson : pal.primary
    let gradTop = pal.pearl
    let gradMid = fx.redlineGlow > 0.35 ? lightenColor(pal.gold, 0.30) : lightenColor(pal.tertiary, 0.48)
    let gradBot = fx.redlineGlow > 0.35 ? pal.crimson : pal.secondary

    canvas.drawGradientText(
        text: spdStr,
        x: cx,
        y: speedY,
        size: heroSize,
        colors: [gradTop, gradMid, gradBot],
        glowColor: withAlpha(glowCol, 0.56 + 0.24 * fx.warpSurge),
        skew: 0.08,
        align: DashTextAlign.center,
        kern: -1.6
    )

    canvas.drawText(
        text: "km/h",
        x: cx,
        y: speedY + heroSize * 0.55,
        size: dClamp(ringR * 0.135, mSp(m, 12.0), mSp(m, 15.5)),
        weight: DashFontWeight.heavy,
        color: pal.secondary,
        align: DashTextAlign.center,
        skew: 0.06,
        kern: 1.2
    )

    let portalY = cy + ringR * 0.60

    if pm > 0.02 {
        let wVal = s.vehiclePowerWatts ?? fx.lastValidPowerWatts
        let wInt = roundInt(wVal)
        let wText = "\(wInt)"
        let pCol = fx.loadRegenFrac > 0.04 ? pal.mint : (fx.loadOutFrac > 0.78 ? lightenColor(pal.crimson, 0.22) : pal.gold)
        let pSz = dClamp(ringR * 0.23, mSp(m, 18.0), mSp(m, 27.0))
        let uSz = dClamp(pSz * 0.52, mSp(m, 11.0), mSp(m, 14.5))
        let valW = toDouble(strLen(wText)) * pSz * 0.56
        let gapW = mPx(m, 4.5)
        let anchorX = cx - (valW + gapW + uSz * 0.90) * 0.5 + valW

        canvas.drawText(text: wText, x: anchorX, y: portalY, size: pSz, weight: DashFontWeight.heavy, color: withAlpha(pCol, pm), align: DashTextAlign.right, monoDigits: true, skew: 0.06)
        canvas.drawText(text: "W", x: anchorX + gapW, y: portalY + pSz * 0.12, size: uSz, weight: DashFontWeight.heavy, color: withAlpha(pal.mist, pm), align: DashTextAlign.left)
    }

    if gm > 0.02 {
        let g = s.longitudinalG
        let gText = dAbs(g) < 0.03 ? "0.00" : fmtSigned2(g)
        let gCol = g < -0.04 ? lightenColor(pal.crimson, 0.22) : pal.pearl
        let pSz = dClamp(ringR * 0.23, mSp(m, 18.0), mSp(m, 27.0))
        let uSz = dClamp(pSz * 0.52, mSp(m, 11.0), mSp(m, 14.5))
        let valW = toDouble(strLen(gText)) * pSz * 0.55
        let gapW = mPx(m, 4.5)
        let anchorX = cx - (valW + gapW + uSz * 0.78) * 0.5 + valW

        canvas.drawText(text: gText, x: anchorX, y: portalY, size: pSz, weight: DashFontWeight.heavy, color: withAlpha(gCol, gm), align: DashTextAlign.right, monoDigits: true, skew: 0.06)
        canvas.drawText(text: "G", x: anchorX + gapW, y: portalY + pSz * 0.12, size: uSz, weight: DashFontWeight.heavy, color: withAlpha(pal.tertiary, gm), align: DashTextAlign.left)
    }

    // dsh-theme-rheostat 3-Gear Sliding Rheostat Bar (0-25 | 25-50 | 50+ MAX)
    let rheoW = dClamp(ringR * 1.68, mWx(m, 140.0), box.width * 0.90)
    let rheoX0 = cx - rheoW * 0.5
    let barH = mHy(m, 7.2)
    let barY = box.maxY - barH - mHy(m, 4.0)
    let segGap = mWx(m, 4.0)
    let segW = (rheoW - segGap * 2.0) / 3.0
    let activeT = fx.rheoActiveTier
    let cZone1 = rgba(56.0, 165.0, 255.0)
    let cZone2 = rgba(129.0, 140.0, 248.0)
    let cZone3 = rgba(255.0, 214.0, 102.0)

    for z in 0..<3 {
        let zx = rheoX0 + toDouble(z) * (segW + segGap)
        let zCol = z == 0 ? cZone1 : (z == 1 ? cZone2 : cZone3)
        let isLit = (z + 1) <= activeT
        let isCur = (z + 1) == activeT
        let skew = mPx(m, 2.2)
        if isCur {
            canvas.drawRadialGlow(cx: zx + segW * 0.5, cy: barY + barH * 0.5, radius: segW * 0.58, innerColor: withAlpha(zCol, 0.34 + 0.14 * pulse), outerColor: withAlpha(zCol, 0.0))
        }
        let segP = DashPath()
        segP.moveTo(zx + skew, barY)
        segP.lineTo(zx + segW + skew, barY)
        segP.lineTo(zx + segW, barY + barH)
        segP.lineTo(zx, barY + barH)
        segP.close()
        canvas.fillPath(path: segP, color: isCur ? lightenColor(zCol, 0.18) : withAlpha(zCol, isLit ? 0.54 : 0.16))
        for tk in 1..<4 {
            let tx = zx + segW * (toDouble(tk) / 4.0)
            canvas.drawLine(x1: tx, y1: barY + 1.0, x2: tx, y2: barY + barH - 1.0, color: withAlpha(pal.bgDeep, 0.36), width: 1.0, cap: DashLineCap.butt)
        }
    }

    let wiperX = rheoX0 + dClamp(fx.rheoSliderPos, 0.0, 1.0) * rheoW
    let wiperY = barY + barH * 0.5
    let wiperCol = activeT == 3 ? cZone3 : (activeT == 2 ? cZone2 : cZone1)
    canvas.drawRadialGlow(cx: wiperX, cy: wiperY, radius: barH * 2.4, innerColor: withAlpha(wiperCol, 0.88), outerColor: withAlpha(wiperCol, 0.0))
    bfDrawDiamond(canvas, wiperX, wiperY, mPx(m, 5.2), mPx(m, 6.4), pal.pearl)
}

private func bfDrawCharacterStage(
    canvas: DashCanvas,
    box: DashRect,
    navDockedLeft: Bool,
    ctx: DashThemeContext,
    pal: BigFishPalette,
    breath: Double
) {
    let m = ctx.metrics
    let fx = ctx.fx

    // Wide wing-safe clip inside outer clipOutKeepouts() so unfurling Awakening Wings spread freely!
    let stageClip = DashRect(x: 0.0, y: 0.0, width: ctx.screen.width, height: box.maxY)
    canvas.save()
    canvas.clipRect(rect: stageClip)

    let fitScale = dMin((box.width * 1.04) / 480.0, (box.height * 0.97) / 680.0)
    let drawW = 480.0 * fitScale
    let drawH = 680.0 * fitScale
    let drawCx = box.midX
    let drawTopY = box.maxY - drawH + mHy(m, 2.0)
    let sashTopY = dMax(box.minY, drawTopY - mHy(m, 18.0))
    let sashH = dMax(40.0, box.maxY - sashTopY)

    // 1. Slanted 2.5D Anime Key-Visual Sash + Sacred Character Halo!
    let slant = box.width * 0.13 * (navDockedLeft ? 1.0 : -1.0)
    let banX0 = box.midX - box.width * 0.28
    let banX1 = box.midX + box.width * 0.28
    let banner = DashPath()
    banner.moveTo(banX0 + slant, sashTopY)
    banner.lineTo(banX1 + slant, sashTopY)
    banner.lineTo(banX1 - slant, box.maxY)
    banner.lineTo(banX0 - slant, box.maxY)
    banner.close()

    canvas.save()
    canvas.clipPath(path: banner, evenOdd: false)
    canvas.fillLinearGradient(
        rect: DashRect(x: box.x, y: sashTopY, width: box.width, height: sashH),
        x1: box.midX, y1: sashTopY, x2: box.midX, y2: box.maxY,
        colors: [withAlpha(pal.primary, 0.44), withAlpha(pal.secondary, 0.24), withAlpha(pal.primary, 0.0)],
        locations: [0.0, 0.58, 1.0]
    )
    canvas.restore()

    let tapeX = navDockedLeft ? (banX0 - mWx(m, 6.0)) : (banX1 + mWx(m, 6.0))
    let tapeW = mWx(m, 4.0)
    let tape = DashPath()
    tape.moveTo(tapeX + slant, sashTopY + mHy(m, 6.0))
    tape.lineTo(tapeX + tapeW + slant, sashTopY + mHy(m, 6.0))
    tape.lineTo(tapeX + tapeW - slant, box.maxY)
    tape.lineTo(tapeX - slant, box.maxY)
    tape.close()
    canvas.fillPath(path: tape, color: withAlpha(pal.pearl, 0.68))

    let w1 = fx.rheoW1
    let w2 = fx.rheoW2
    let w3 = fx.rheoW3
    let sacredBoost = w2 * 0.45 + w3
    let haloCx = box.midX
    let haloCy = drawTopY + drawH * (0.32 - 0.06 * w3)
    let haloR = dMin(box.width * 0.44, drawH * 0.28) * (1.0 + 0.18 * sacredBoost)
    let haloCol = mixColor(pal.secondary, pal.gold, w3 * 0.80)
    var maxLocalGlowR = haloR * (1.35 + 0.15 * sacredBoost)
    if navDockedLeft {
        if let fk = ctx.screen.floatingKeepout {
            if fk.minX > haloCx {
                maxLocalGlowR = dMin(maxLocalGlowR, fk.minX - haloCx)
            }
        }
    }
    canvas.drawRadialGlow(
        cx: haloCx, cy: haloCy, radius: dMax(mPx(m, 36.0), maxLocalGlowR),
        innerColor: withAlpha(haloCol, 0.28 + 0.16 * sacredBoost + 0.06 * breath),
        outerColor: withAlpha(haloCol, 0.0)
    )

    // Deep-Sea Ripple Halo evolving into Tier-3 Solar Heaven Halo!
    let ripple = 0.94 + 0.06 * breath
    let rotH = dRem(ctx.now * 0.28, DASH_PI * 2.0)
    canvas.drawArc(cx: haloCx, cy: haloCy, radius: haloR * ripple, startDeg: 0.0, endDeg: 360.0, color: withAlpha(haloCol, 0.36 + 0.28 * sacredBoost), lineWidth: mLine(m, 1.6 + 0.6 * w3), cap: DashLineCap.round)
    canvas.drawArc(cx: haloCx, cy: haloCy, radius: haloR * 0.78, startDeg: 20.0, endDeg: 160.0, color: withAlpha(pal.tertiary, 0.28 + 0.22 * sacredBoost), lineWidth: mLine(m, 1.5), cap: DashLineCap.round)
    canvas.drawArc(cx: haloCx, cy: haloCy, radius: haloR * 0.78, startDeg: 200.0, endDeg: 340.0, color: withAlpha(pal.tertiary, 0.28 + 0.22 * sacredBoost), lineWidth: mLine(m, 1.5), cap: DashLineCap.round)
    if sacredBoost > 0.05 {
        let outerR = haloR * 1.15
        canvas.drawArc(cx: haloCx, cy: haloCy, radius: outerR, startDeg: 0.0, endDeg: 360.0, color: withAlpha(pal.gold, 0.44 * sacredBoost), lineWidth: mLine(m, 1.5), cap: DashLineCap.butt)
        for sIdx in 0..<12 {
            let sAng = rotH + toDouble(sIdx) * (DASH_PI / 6.0)
            let r0 = outerR * 0.92
            let r1 = outerR * (sIdx % 3 == 0 ? 1.13 : 1.04)
            canvas.drawLine(
                x1: haloCx + dCos(sAng) * r0, y1: haloCy + dSin(sAng) * r0,
                x2: haloCx + dCos(sAng) * r1, y2: haloCy + dSin(sAng) * r1,
                color: withAlpha(pal.gold, 0.56 * sacredBoost), width: mLine(m, 1.5), cap: DashLineCap.round
            )
        }
    }

    // 2. 3-Tier Smooth Cross-Faded Multi-Bone Live2D Character Forms
    if w1 > 0.008 {
        let a1 = dClamp(w1 * (1.36 - 0.36 * w1), 0.0, 1.0)
        bfDrawLive2DRig(canvas: canvas, drawCx: drawCx, drawTopY: drawTopY, drawW: drawW, drawH: drawH, alpha: a1, ctx: ctx, pal: pal)
    }

    if w2 > 0.008 {
        let a2 = dClamp(w2 * (1.36 - 0.36 * w2), 0.0, 1.0)
        bfDrawT2Live2DRig(canvas: canvas, drawCx: drawCx, drawTopY: drawTopY, drawW: drawW, drawH: drawH, alpha: a2, ctx: ctx, pal: pal)
    }

    if w3 > 0.008 {
        let a3 = dClamp(w3 * (1.36 - 0.36 * w3), 0.0, 1.0)
        bfDrawT3Live2DRig(canvas: canvas, drawCx: drawCx, drawTopY: drawTopY + mHy(m, 6.0), drawW: drawW * 1.03, drawH: drawH * 1.03, alpha: a3, ctx: ctx, pal: pal)
    }

    let transFlash = dMin(1.0, 3.8 * dMax(w1 * w2, dMax(w2 * w3, w1 * w3)))
    if transFlash > 0.02 {
        canvas.drawRadialGlow(
            cx: box.midX, cy: drawTopY + drawH * 0.42, radius: drawW * 0.62,
            innerColor: withAlpha(pal.gold, 0.28 * transFlash),
            outerColor: withAlpha(pal.primary, 0.0)
        )
    }

    // Subtle bottom seam blend into dock (zero heavy shadow band across legs/gown!)
    let fadeH = box.height * 0.04
    let fadePad = mWx(m, 10.0)
    canvas.fillLinearGradient(
        rect: DashRect(x: box.x - fadePad, y: box.maxY - fadeH, width: box.width + fadePad * 2.0, height: fadeH),
        x1: box.midX, y1: box.maxY - fadeH, x2: box.midX, y2: box.maxY,
        colors: [withAlpha(pal.bgDeep, 0.0), withAlpha(pal.bgDeep, 0.22)],
        locations: [0.0, 1.0]
    )

    canvas.restore()
}

private func bfDrawUnderOverlayTelemetry(
    canvas: DashCanvas,
    rect: DashRect,
    alpha: Double,
    ctx: DashThemeContext,
    pal: BigFishPalette
) {
    let m = ctx.metrics
    let s = ctx.s
    let a = dClamp(alpha, 0.0, 1.0)
    canvas.drawLine(x1: rect.minX, y1: rect.minY, x2: rect.maxX, y2: rect.minY, color: withAlpha(pal.primary, 0.36 * a), width: mLine(m, 1.5), cap: DashLineCap.round)

    let deg = iMax(0, roundInt(s.headingDegrees)) % 360
    canvas.drawText(text: "航向方位", x: rect.minX, y: rect.minY + rect.height * 0.28, size: mSp(m, 11.8), weight: DashFontWeight.bold, color: withAlpha(pal.mist, a), align: DashTextAlign.left)
    canvas.drawText(text: "\(s.compassLabel) \(fmtDeg3(toDouble(deg)))°", x: rect.maxX, y: rect.minY + rect.height * 0.28, size: mSp(m, 15.5), weight: DashFontWeight.heavy, color: withAlpha(pal.pearl, a), align: DashTextAlign.right, monoDigits: true)

    canvas.drawText(text: "本次均速", x: rect.minX, y: rect.minY + rect.height * 0.72, size: mSp(m, 11.8), weight: DashFontWeight.bold, color: withAlpha(pal.mist, a), align: DashTextAlign.left)
    canvas.drawText(text: "\(fmt1(dMax(0.0, s.avgSpeedKmh))) km/h", x: rect.maxX, y: rect.minY + rect.height * 0.72, size: mSp(m, 15.5), weight: DashFontWeight.heavy, color: withAlpha(pal.tertiary, a), align: DashTextAlign.right, monoDigits: true)
}

private func bfDrawSideSparklinePod(
    canvas: DashCanvas,
    stageBotY: Double,
    stage: ResponsiveStage,
    ctx: DashThemeContext,
    pal: BigFishPalette
) {
    let sp = ctx.screen
    let m = ctx.metrics
    let s = ctx.s
    let fx = ctx.fx
    let bat = ctx.battery

    if let fk = sp.floatingKeepout {
        if sp.floatingAnchor == KeepoutAnchor.topRight || sp.floatingAnchor == KeepoutAnchor.topLeft {
            let podTop = fk.maxY + mHy(m, 10.0)
            let podH = stageBotY - podTop
            if podH >= mHy(m, 72.0) {
                var podX0 = fk.minX + mWx(m, 6.0)
                var podX1 = stage.workRect.maxX - mWx(m, 16.0)
                if sp.floatingAnchor == KeepoutAnchor.topLeft {
                    podX0 = stage.workRect.minX + mWx(m, 16.0)
                    podX1 = fk.maxX - mWx(m, 6.0)
                }
                let podW = podX1 - podX0
                if podW >= mWx(m, 120.0) {
                    let podRect = DashRect(x: podX0, y: podTop, width: podW, height: podH)
                    bfDrawSparklinePodContents(canvas: canvas, podRect: podRect, ctx: ctx, pal: pal, bat: bat, fx: fx, s: s)
                }
            }
        }
    }
}

private func bfDrawSparklinePodContents(
    canvas: DashCanvas,
    podRect: DashRect,
    ctx: DashThemeContext,
    pal: BigFishPalette,
    bat: BatteryPresentation,
    fx: ReactiveThemeState,
    s: TelemetrySnapshot
) {
    let m = ctx.metrics

    canvas.fillLinearGradient(
        rect: DashRect(x: podRect.minX, y: podRect.minY, width: podRect.width, height: mLine(m, 1.8)),
        x1: podRect.minX, y1: podRect.minY, x2: podRect.maxX, y2: podRect.minY,
        colors: [pal.primary, pal.secondary, withAlpha(pal.tertiary, 0.25)],
        locations: [0.0, 0.55, 1.0]
    )

    let row1Y = podRect.minY + podRect.height * 0.21
    var leftTag = "均速"
    var leftVal = "\(fmt1(dMax(0.0, s.avgSpeedKmh)))"
    var leftCol = pal.mint
    var hasBatCells = false

    if bat.hasData {
        leftTag = bat.tag
        if let pct = bat.percent {
            leftVal = bat.percentText
            leftCol = pct <= 20 ? pal.crimson : (pct <= 40 ? pal.gold : pal.mint)
            hasBatCells = true
        } else {
            if let vt = bat.voltageText {
                leftVal = vt
                leftCol = pal.tertiary
            }
        }
    }

    canvas.drawText(text: leftTag, x: podRect.minX, y: row1Y - podRect.height * 0.08, size: mSp(m, 11.0), weight: DashFontWeight.bold, color: pal.mist, align: DashTextAlign.left)
    canvas.drawText(text: leftVal, x: podRect.minX, y: row1Y + podRect.height * 0.10, size: mSp(m, 20.5), weight: DashFontWeight.heavy, color: leftCol, align: DashTextAlign.left, monoDigits: true)

    var rightTag = "量程"
    var rightVal = "\(roundInt(dMax(25.0, s.maxScaleKmh))) km/h"
    var rightCol = pal.pearl
    if let vt = bat.voltageText {
        rightTag = "电压"
        rightVal = vt
        rightCol = pal.tertiary
    } else if bat.hasData {
        rightTag = "均速"
        rightVal = "\(fmt1(dMax(0.0, s.avgSpeedKmh))) km/h"
        rightCol = pal.tertiary
    }
    canvas.drawText(text: rightTag, x: podRect.maxX, y: row1Y - podRect.height * 0.08, size: mSp(m, 11.0), weight: DashFontWeight.bold, color: pal.mist, align: DashTextAlign.right)
    canvas.drawText(text: rightVal, x: podRect.maxX, y: row1Y + podRect.height * 0.10, size: mSp(m, 17.5), weight: DashFontWeight.heavy, color: rightCol, align: DashTextAlign.right, monoDigits: true)

    let cellY = podRect.minY + podRect.height * 0.45
    let cells = 12
    let cGap = mWx(m, 2.4)
    let cW = dMax(2.5, (podRect.width - cGap * toDouble(cells - 1)) / toDouble(cells))
    let cH = mHy(m, 5.5)
    let cSkew = mPx(m, 2.0)
    let litCells = hasBatCells ? (fx.batFrac > 0.01 ? iMin(cells, iMax(1, roundInt(fx.batFrac * toDouble(cells)))) : 0) : roundInt(fx.speedFrac * toDouble(cells))
    let activeBarCol = hasBatCells ? leftCol : pal.secondary
    for ci in 0..<cells {
        let cx0 = podRect.minX + toDouble(ci) * (cW + cGap)
        let cx1 = cx0 + cW
        let p = DashPath()
        p.moveTo(cx0 + cSkew, cellY - cH * 0.5)
        p.lineTo(cx1 + cSkew, cellY - cH * 0.5)
        p.lineTo(cx1, cellY + cH * 0.5)
        p.lineTo(cx0, cellY + cH * 0.5)
        p.close()
        canvas.fillPath(path: p, color: ci < litCells ? activeBarCol : withAlpha(pal.mist, 0.14))
    }

    let chartTop = podRect.minY + podRect.height * 0.56
    let chartBot = podRect.maxY - mHy(m, 4.0)
    let chartH = dMax(14.0, chartBot - chartTop)
    let hist = s.speedHistory
    let n = hist.count
    let maxS = dMax(25.0, s.maxScaleKmh)

    canvas.drawLine(x1: podRect.minX, y1: chartBot, x2: podRect.maxX, y2: chartBot, color: withAlpha(pal.mist, 0.20), width: mLine(m, 1.4), cap: DashLineCap.round)

    if n >= 2 {
        let avgY = chartBot - dClamp(s.avgSpeedKmh / maxS, 0.0, 1.0) * chartH
        let guide = DashPath()
        guide.moveTo(podRect.minX, avgY)
        guide.lineTo(podRect.maxX, avgY)
        canvas.strokePath(path: guide, color: withAlpha(pal.tertiary, 0.26), lineWidth: mLine(m, 1.4), cap: DashLineCap.butt, join: DashLineJoin.miter, dash: [4.0, 4.0])

        let spark = DashPath()
        let area = DashPath()
        var lastX = podRect.minX
        var lastY = chartBot
        for idx in 0..<n {
            let u = toDouble(idx) / toDouble(n - 1)
            let px = podRect.minX + podRect.width * u
            let py = chartBot - dClamp(hist[idx] / maxS, 0.0, 1.0) * chartH
            if idx == 0 {
                spark.moveTo(px, py)
                area.moveTo(px, chartBot)
                area.lineTo(px, py)
            } else {
                spark.lineTo(px, py)
                area.lineTo(px, py)
            }
            lastX = px
            lastY = py
        }
        area.lineTo(lastX, chartBot)
        area.close()

        canvas.save()
        canvas.clipPath(path: area, evenOdd: false)
        canvas.fillLinearGradient(
            rect: DashRect(x: podRect.minX, y: chartTop, width: podRect.width, height: chartH + 2.0),
            x1: podRect.midX, y1: chartTop, x2: podRect.midX, y2: chartBot,
            colors: [withAlpha(pal.primary, 0.36), withAlpha(pal.primary, 0.0)],
            locations: [0.0, 1.0]
        )
        canvas.restore()

        canvas.strokePath(path: spark, color: pal.secondary, lineWidth: mLine(m, 2.2), cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)
        canvas.drawRadialGlow(cx: lastX, cy: lastY, radius: mPx(m, 8.0), innerColor: withAlpha(pal.gold, 0.85), outerColor: withAlpha(pal.gold, 0.0))
        canvas.fillCircle(cx: lastX, cy: lastY, radius: mPx(m, 2.8), color: pal.pearl)
    }
}

private func bfDrawBottomDock(
    canvas: DashCanvas,
    rect: DashRect,
    ctx: DashThemeContext,
    pal: BigFishPalette,
    themePal: DashThemePalette
) {
    let m = ctx.metrics
    let s = ctx.s
    let bat = ctx.battery
    let hasTPMS = hasPriorityTirePressure(ctx)

    canvas.fillLinearGradient(
        rect: DashRect(x: rect.minX, y: rect.minY, width: rect.width, height: mLine(m, 1.8)),
        x1: rect.minX, y1: rect.minY, x2: rect.maxX, y2: rect.minY,
        colors: [pal.primary, pal.secondary, pal.gold, withAlpha(pal.primary, 0.45)],
        locations: [0.0, 0.38, 0.72, 1.0]
    )

    let innerTop = rect.minY + mHy(m, 4.0)
    let innerH = dMax(24.0, rect.maxY - innerTop)
    let midY = innerTop + innerH * 0.52

    let leftW = dMin(rect.width * 0.35, dMax(mWx(m, 232.0), rect.width * 0.32))
    if hasTPMS {
        let tpRect = DashRect(x: rect.minX, y: innerTop, width: leftW, height: innerH)
        drawTirePressureWidget(canvas: canvas, rect: tpRect, ctx: ctx, pal: themePal, showFrame: false)
    } else {
        canvas.drawText(text: "本次均速", x: rect.minX, y: midY, size: mSp(m, 12.5), weight: DashFontWeight.bold, color: pal.mist, align: DashTextAlign.left)
        canvas.drawText(text: "\(fmt1(dMax(0.0, s.avgSpeedKmh))) km/h", x: rect.minX + leftW - mWx(m, 8.0), y: midY, size: mSp(m, 19.0), weight: DashFontWeight.heavy, color: pal.tertiary, align: DashTextAlign.right, monoDigits: true)
    }

    let remX0 = rect.minX + leftW + mWx(m, 10.0)
    let remW = dMax(100.0, rect.maxX - remX0)
    let colW = remW / 3.0

    for dIdx in 0..<3 {
        let sx = (dIdx == 0) ? (remX0 - mWx(m, 5.0)) : (remX0 + colW * toDouble(dIdx))
        canvas.drawLine(
            x1: sx + mWx(m, 4.0), y1: innerTop + innerH * 0.18,
            x2: sx - mWx(m, 4.0), y2: innerTop + innerH * 0.84,
            color: withAlpha(pal.primary, 0.38), width: mLine(m, 1.5), cap: DashLineCap.round
        )
    }

    let c1Cx = remX0 + colW * 0.5
    canvas.drawText(text: "里程", x: c1Cx, y: innerTop + innerH * 0.24, size: mSp(m, 11.2), weight: DashFontWeight.bold, color: pal.mist, align: DashTextAlign.center)
    canvas.drawText(text: "\(fmt1(dMax(0.0, s.displayedTripDistanceKm))) km", x: c1Cx, y: innerTop + innerH * 0.72, size: mSp(m, 19.0), weight: DashFontWeight.heavy, color: pal.pearl, align: DashTextAlign.center, monoDigits: true)

    let c2Cx = remX0 + colW * 1.5
    let sidePodHidden = (ctx.screen.floatingKeepout == nil)
    if sidePodHidden && bat.hasData {
        let bVal = bat.percent != nil ? bat.percentText : (bat.voltageText ?? "--")
        let bCol = (bat.percent ?? 80) <= 20 ? pal.crimson : pal.mint
        canvas.drawText(text: bat.tag, x: c2Cx, y: innerTop + innerH * 0.24, size: mSp(m, 11.2), weight: DashFontWeight.bold, color: pal.mist, align: DashTextAlign.center)
        canvas.drawText(text: bVal, x: c2Cx, y: innerTop + innerH * 0.72, size: mSp(m, 19.5), weight: DashFontWeight.heavy, color: bCol, align: DashTextAlign.center, monoDigits: true)
    } else {
        canvas.drawText(text: "极速", x: c2Cx, y: innerTop + innerH * 0.24, size: mSp(m, 11.2), weight: DashFontWeight.bold, color: pal.mist, align: DashTextAlign.center)
        canvas.drawText(text: "\(fmt1(dMax(0.0, s.maxSpeedKmh))) km/h", x: c2Cx, y: innerTop + innerH * 0.72, size: mSp(m, 19.0), weight: DashFontWeight.heavy, color: pal.gold, align: DashTextAlign.center, monoDigits: true)
    }

    let c3Cx = remX0 + colW * 2.5
    var c3Lbl = "航向"
    var c3Val = "\(s.compassLabel) \(fmtDeg3(s.headingDegrees))°"
    var c3Col = pal.secondary
    if sidePodHidden {
        if let vt = bat.voltageText {
            c3Lbl = "电压"
            c3Val = vt
            c3Col = pal.tertiary
        } else {
            if let rng = s.vehicleRangeKm {
                c3Lbl = "续航"
                c3Val = "\(fmt1(dMax(0.0, rng))) km"
                c3Col = pal.mint
            }
        }
    } else {
        if let rng = s.vehicleRangeKm {
            c3Lbl = "续航"
            c3Val = "\(fmt1(dMax(0.0, rng))) km"
            c3Col = pal.mint
        } else {
            if let vt = bat.voltageText {
                c3Lbl = bat.isEstimated ? "估算电压" : "电池电压"
                c3Val = vt
                c3Col = pal.tertiary
            }
        }
    }
    canvas.drawText(text: c3Lbl, x: c3Cx, y: innerTop + innerH * 0.24, size: mSp(m, 11.2), weight: DashFontWeight.bold, color: pal.mist, align: DashTextAlign.center)
    canvas.drawText(text: c3Val, x: c3Cx, y: innerTop + innerH * 0.72, size: mSp(m, 19.0), weight: DashFontWeight.heavy, color: c3Col, align: DashTextAlign.center, monoDigits: true)
}
