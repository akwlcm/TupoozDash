// Copyright (c) 2026 JZSTAR01 <https://github.com/JZSTAR01>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// @ninebot-theme
// id: hajimiao
// swiftCase: hajimiao
// kotlinCase: HAJIMIAO
// tier: community
// order: 1120
// name: 哈吉喵
// shortTag: 异色瞳猫娘
// subtitle: 三挡变阻器神圣进化 · 眨眼Wink摇尾 · 导航同屏
// description: 二次元星梦猫娘三挡滑动变阻器动态座舱：随车速（0-25 / 25-50 / 50+ km/h 或峰值满把）由双手托腮卖萌猫娘丝滑蜕变为自信微笑站姿与星穹捧星祈愿神女，联动色温升温、丁达尔圣光束与三挡变阻器游标条。
// author: @JZSTAR01
// authorUrl: https://github.com/JZSTAR01
// appearance: dark
// brands: all
// screens: all
// tags: scifi, racing
// entry: drawHajimiaoTheme
// reactive: true
// navigation: true
// mapBackdrop: true
// continuousDynamic: true

// MARK: - V3.0 HD Multi-Part Live2D Sprite Theme: 哈吉喵 (hajimiao) (Spec v3.3)
// Auto-synced to Android Kotlin & assets via `Tools/sync_themes.py`.

private struct HajimiaoPalette {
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

private func hmMakePalette(_ fx: ReactiveThemeState) -> HajimiaoPalette {
    let w2 = fx.rheoW2
    let w3 = fx.rheoW3
    let basePrimary = mixColor(rgba(168.0, 98.0, 255.0), rgba(146.0, 134.0, 255.0), w2)
    let baseSecondary = mixColor(rgba(255.0, 104.0, 188.0), rgba(214.0, 132.0, 255.0), w2)
    let skyA = mixColor(mixColor(rgba(15.0, 9.0, 36.0), rgba(18.0, 14.0, 46.0), w2), rgba(28.0, 16.0, 58.0), w3)
    let skyB = mixColor(mixColor(rgba(29.0, 14.0, 54.0), rgba(36.0, 22.0, 68.0), w2), rgba(56.0, 28.0, 92.0), w3)
    return HajimiaoPalette(
        primary: mixColor(basePrimary, rgba(214.0, 156.0, 255.0), w3 * 0.72),
        secondary: mixColor(baseSecondary, rgba(255.0, 220.0, 132.0), w3 * 0.78),
        tertiary: mixColor(rgba(98.0, 234.0, 255.0), rgba(186.0, 236.0, 255.0), w3 * 0.55),
        gold: rgba(255.0, 214.0, 102.0),
        crimson: rgba(255.0, 56.0, 110.0),
        mint: rgba(68.0, 244.0, 192.0),
        pearl: rgba(252.0, 249.0, 255.0),
        mist: rgba(212.0, 194.0, 240.0),
        bgDeep: mixColor(rgba(8.0, 5.0, 20.0), rgba(14.0, 8.0, 30.0), w3 * 0.65),
        bgSkyA: skyA,
        bgSkyB: skyB,
        bgSkyC: rgba(7.0, 4.0, 18.0),
        dialCore: rgba(11.0, 7.0, 26.0, 0.90)
    )
}

private func hmMakeThemePalette(_ p: HajimiaoPalette) -> DashThemePalette {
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

private func hmReactiveAccent(_ fx: ReactiveThemeState, _ pal: HajimiaoPalette) -> DashColor {
    if fx.loadRegenFrac > 0.05 {
        return mixColor(pal.primary, pal.mint, dClamp(fx.loadRegenFrac * 1.3, 0.0, 1.0))
    }
    let surge = mixColor(pal.primary, pal.secondary, dClamp(fx.warpSurge, 0.0, 1.0))
    return mixColor(surge, pal.crimson, dClamp(fx.redlineGlow * 0.72, 0.0, 1.0))
}

private func hmHeatColor(_ frac: Double, _ pal: HajimiaoPalette, _ alpha: Double) -> DashColor {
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
private func hmChildJoint(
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

private func hmDrawStar4(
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

private func hmDrawDiamond(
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

private func hmDrawMiniHeart(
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

private func hmDrawPetalLeaf(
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

private func hmSelectHeadSprite(_ t: Double, _ warpSurge: Double, _ accelSmooth: Double) -> String {
    let period = 5.2
    let cycle = floorInt(t / period)
    let phase = t - toDouble(cycle) * period
    let blinkOffset = 1.35 + hashUnit(cycle, 71) * 1.55
    let dt = phase - blinkOffset
    if dt >= 0.0 && dt < 0.060 {
        return "hajimiao_head_half"
    } else if dt >= 0.060 && dt < 0.165 {
        return "hajimiao_head_closed"
    } else if dt >= 0.165 && dt < 0.225 {
        return "hajimiao_head_half"
    }
    if hashUnit(cycle, 97) > 0.80 {
        let dt2 = dt - 0.34
        if dt2 >= 0.0 && dt2 < 0.050 {
            return "hajimiao_head_half"
        } else if dt2 >= 0.050 && dt2 < 0.130 {
            return "hajimiao_head_closed"
        } else if dt2 >= 0.130 && dt2 < 0.180 {
            return "hajimiao_head_half"
        }
    }
    // Gentle playful heterochromatic WINK (>w●) every 3rd cycle (~15.6s) for 0.65s!
    let winkWindow = phase - 3.60
    if cycle % 3 == 1 && winkWindow >= 0.0 && winkWindow < 0.65 {
        return "hajimiao_head_wink"
    }
    return "hajimiao_head_open"
}

private func hmEarTwitchDeg(_ t: Double) -> Double {
    let period = 5.8
    let cycle = floorInt(t / period)
    let u = t - toDouble(cycle) * period - (1.1 + hashUnit(cycle, 43) * 1.8)
    // Cute natural kitten-ear double flick every ~5.8s!
    if u >= 0.0 && u < 0.14 {
        return -6.8 * dSin((u / 0.14) * DASH_PI)
    } else if u >= 0.20 && u < 0.33 {
        return -4.5 * dSin(((u - 0.20) / 0.13) * DASH_PI)
    }
    return dSin(t * 1.15) * 0.75
}

private func hmDrawLive2DRig(
    canvas: DashCanvas,
    drawCx: Double,
    drawTopY: Double,
    drawW: Double,
    drawH: Double,
    alpha: Double,
    ctx: DashThemeContext,
    pal: HajimiaoPalette
) {
    // Subtract fixed epoch so floating-point sine phase has sub-microsecond precision,
    // and use STRICTLY CONSTANT angular frequencies so speed changes NEVER cause phase-jumping jitter!
    let t = dMax(0.0, ctx.now - 1700000000.0)
    let fx = ctx.fx
    let wind = dClamp(fx.speedFrac * 0.80 + fx.warpSurge * 0.25, 0.0, 1.0)
    let gLean = dClamp((fx.loadOutFrac - fx.loadRegenFrac) * 1.35, -1.5, 1.5)
    let flutter = dSin(fx.ambientPhase * DASH_PI * 2.0)

    // Calm, silky Live2D breathing (4.76s period) & gentle posture drift (8.05s period)
    let breath = dSin(t * 1.32)
    let sway = dSin(t * 0.78)
    let swayDelayed = dSin(t * 0.78 - 0.65)
    let pawCuddle = dSin(t * 1.32 - 0.40)

    let axWaist = 238.0 / 480.0
    let ayWaist = 468.0 / 680.0
    let bodyCx = drawCx + sway * (drawW * 0.0065) + gLean * 1.4
    let bodyCy = drawTopY + ayWaist * drawH - breath * (drawH * 0.0035)
    let bodySx = 1.0 - 0.0035 * breath
    let bodySy = 1.0 + 0.0075 * breath
    let bodyRot = sway * 0.72 - gLean * 0.65

    // Child Joint 1: Neck / Head (238, 206) — graceful delayed tilt
    let axNeck = 238.0 / 480.0
    let ayNeck = 206.0 / 680.0
    let headPos = hmChildJoint(bodyCx, bodyCy, axWaist, ayWaist, bodyRot, bodySx, bodySy, axNeck, ayNeck, drawW, drawH)
    let headRot = bodyRot + swayDelayed * 1.55 + breath * 0.45

    // Child Joint 2: Center-anchored Silky Back Hair (240, 320) — breathes gently in volume without swinging a cropped edge!
    let axHair = 240.0 / 480.0
    let ayHair = 320.0 / 680.0
    let hairPos = hmChildJoint(bodyCx, bodyCy, axWaist, ayWaist, bodyRot, bodySx, bodySy, axHair, ayHair, drawW, drawH)
    let hairWave = dSin(t * 1.48) * (0.45 + 0.45 * wind) + flutter * (0.20 * wind)
    let hairRot = bodyRot + hairWave
    let hairSx = 1.0 + 0.015 * wind + 0.008 * dSin(t * 1.48 + 0.8)

    // Child Joint 3: Fluffy Cat Tail (342, 645) — relaxed, rhythmic feline sway (3.8s period)
    let axTail = 342.0 / 480.0
    let ayTail = 645.0 / 680.0
    let tailPos = hmChildJoint(bodyCx, bodyCy, axWaist, ayWaist, bodyRot, bodySx, bodySy, axTail, ayTail, drawW, drawH)
    let tailRot = bodyRot + dSin(t * 1.65) * (3.4 + 2.8 * wind) + flutter * (0.85 * wind)

    // Child Joint 4: Soft Cuddling Cat-Paws under Chin (242, 355)
    let axPaws = 242.0 / 480.0
    let ayPaws = 355.0 / 680.0
    let pawsPos = hmChildJoint(bodyCx, bodyCy, axWaist, ayWaist, bodyRot, bodySx, bodySy, axPaws, ayPaws, drawW, drawH)
    let pawsRot = bodyRot + swayDelayed * 1.05 + pawCuddle * 1.15
    let pawsDy = -0.5 * (1.0 + pawCuddle) * (drawH * 0.0038)

    // Child Joint 5: Twitching Left Cat Ear (118, 102)
    let axEar = 118.0 / 480.0
    let ayEar = 102.0 / 680.0
    let earPos = hmChildJoint(headPos.x, headPos.y, axNeck, ayNeck, headRot, 1.0, 1.0, axEar, ayEar, drawW, drawH)
    let earRot = headRot + hmEarTwitchDeg(t)

    // Child Joint 6: Dreamy Floating >w< Cat Speech Bubble (408, 112)
    let axBub = 408.0 / 480.0
    let ayBub = 112.0 / 680.0
    let bubCx = drawCx + (axBub - 0.5) * drawW + dSin(t * 1.10) * (drawW * 0.008)
    let bubCy = drawTopY + ayBub * drawH + dCos(t * 1.35) * (drawH * 0.007)
    let bubScale = 1.0 + 0.032 * dSin(t * 1.65) + 0.02 * fx.warpSurge
    let bubRot = dSin(t * 1.15) * 2.4

    let a = dClamp(alpha, 0.0, 1.0)
    canvas.drawImage(
        name: "hajimiao_hair_back",
        cx: hairPos.x, cy: hairPos.y, width: drawW, height: drawH,
        anchorX: axHair, anchorY: ayHair, rotationDeg: hairRot,
        scaleX: hairSx, scaleY: 1.0, alpha: a, additive: false
    )
    canvas.drawImage(
        name: "hajimiao_body",
        cx: bodyCx, cy: bodyCy, width: drawW, height: drawH,
        anchorX: axWaist, anchorY: ayWaist, rotationDeg: bodyRot,
        scaleX: bodySx, scaleY: bodySy, alpha: a, additive: false
    )
    canvas.drawImage(
        name: "hajimiao_tail",
        cx: tailPos.x, cy: tailPos.y, width: drawW, height: drawH,
        anchorX: axTail, anchorY: ayTail, rotationDeg: tailRot,
        scaleX: 1.0, scaleY: 1.0, alpha: a, additive: false
    )
    canvas.drawImage(
        name: "hajimiao_paws",
        cx: pawsPos.x, cy: pawsPos.y + pawsDy, width: drawW, height: drawH,
        anchorX: axPaws, anchorY: ayPaws, rotationDeg: pawsRot,
        scaleX: 1.0 + 0.006 * (0.5 + 0.5 * pawCuddle), scaleY: 1.0, alpha: a, additive: false
    )
    let headSprite = hmSelectHeadSprite(t, fx.warpSurge, fx.loadOutFrac)
    canvas.drawImage(
        name: headSprite,
        cx: headPos.x, cy: headPos.y, width: drawW, height: drawH,
        anchorX: axNeck, anchorY: ayNeck, rotationDeg: headRot,
        scaleX: 1.0, scaleY: 1.0, alpha: a, additive: false
    )
    canvas.drawImage(
        name: "hajimiao_ear_l",
        cx: earPos.x, cy: earPos.y, width: drawW, height: drawH,
        anchorX: axEar, anchorY: ayEar, rotationDeg: earRot,
        scaleX: 1.0, scaleY: 1.0, alpha: a, additive: false
    )
    canvas.drawImage(
        name: "hajimiao_bubble",
        cx: bubCx, cy: bubCy, width: drawW, height: drawH,
        anchorX: axBub, anchorY: ayBub, rotationDeg: bubRot,
        scaleX: bubScale, scaleY: bubScale, alpha: 0.96 * a, additive: false
    )

    let pinPos = hmChildJoint(headPos.x, headPos.y, axNeck, ayNeck, headRot, 1.0, 1.0, 268.0 / 480.0, 76.0 / 680.0, drawW, drawH)
    let glint = 0.5 + 0.5 * dSin(t * 2.1)
    let starR = drawW * (0.024 + 0.014 * glint + 0.012 * fx.warpSurge)
    canvas.drawRadialGlow(cx: pinPos.x, cy: pinPos.y, radius: starR * 2.1, innerColor: withAlpha(pal.tertiary, (0.38 + 0.26 * glint) * a), outerColor: withAlpha(pal.primary, 0.0))
    hmDrawStar4(canvas, pinPos.x, pinPos.y, starR, starR * 1.15, withAlpha(pal.pearl, (0.68 + 0.25 * glint) * a))
}

private func hmSelectT2HeadSprite(_ t: Double, _ warpSurge: Double) -> String {
    let period = 5.0
    let cycle = floorInt(t / period)
    let phase = t - toDouble(cycle) * period
    let blinkOffset = 1.25 + hashUnit(cycle, 79) * 1.50
    let dt = phase - blinkOffset
    if dt >= 0.0 && dt < 0.060 {
        return "hm2_head_half"
    } else if dt >= 0.060 && dt < 0.165 {
        return "hm2_head_closed"
    } else if dt >= 0.165 && dt < 0.225 {
        return "hm2_head_half"
    }
    let winkPeriod = 6.8
    let wCycle = floorInt(t / winkPeriod)
    let wPhase = t - toDouble(wCycle) * winkPeriod
    if (wPhase > 4.4 && wPhase < 5.05) || (warpSurge > 0.78 && dSin(t * 2.8) > 0.45) {
        return "hm2_head_wink"
    }
    return "hm2_head_open"
}

private func hmSelectT3HeadSprite(_ t: Double) -> String {
    let prayPeriod = 8.4
    let pCycle = floorInt(t / prayPeriod)
    let pPhase = t - toDouble(pCycle) * prayPeriod
    if pPhase >= 5.20 && pPhase < 5.32 {
        return "hm3_head_half"
    } else if pPhase >= 5.32 && pPhase < 6.45 {
        return (pCycle % 2 == 0) ? "hm3_head_closed" : "hm3_head_serene"
    } else if pPhase >= 6.45 && pPhase < 6.57 {
        return "hm3_head_half"
    }
    let period = 5.4
    let cycle = floorInt(t / period)
    let phase = t - toDouble(cycle) * period
    let blinkOffset = 1.40 + hashUnit(cycle, 83) * 1.55
    let dt = phase - blinkOffset
    if dt >= 0.0 && dt < 0.062 {
        return "hm3_head_half"
    } else if dt >= 0.062 && dt < 0.170 {
        return "hm3_head_closed"
    } else if dt >= 0.170 && dt < 0.232 {
        return "hm3_head_half"
    }
    return "hm3_head_open"
}

private func hmDrawT2Live2DRig(
    canvas: DashCanvas,
    drawCx: Double,
    drawTopY: Double,
    drawW: Double,
    drawH: Double,
    alpha: Double,
    ctx: DashThemeContext,
    pal: HajimiaoPalette
) {
    let t = dMax(0.0, ctx.now - 1700000000.0)
    let fx = ctx.fx
    let wind = dClamp(fx.speedFrac * 0.85 + fx.warpSurge * 0.25, 0.0, 1.0)
    let gLean = dClamp((fx.loadOutFrac - fx.loadRegenFrac) * 1.25, -1.4, 1.4)
    let flutter = dSin(fx.ambientPhase * DASH_PI * 2.0)

    let breath = dSin(t * 1.30)
    let sway = dSin(t * 0.76)
    let swayDelayed = dSin(t * 0.76 - 0.62)

    let axWaist = 360.0 / 720.0
    let ayWaist = 612.0 / 1020.0
    let bodyCx = drawCx + sway * (drawW * 0.0060) + gLean * 1.2
    let bodyCy = drawTopY + ayWaist * drawH - breath * (drawH * 0.0040)
    let bodySx = 1.0 - 0.0032 * breath
    let bodySy = 1.0 + 0.0078 * breath
    let bodyRot = sway * 0.68 - gLean * 0.56

    let axHair = 360.0 / 720.0
    let ayHair = 420.0 / 1020.0
    let hairPos = hmChildJoint(bodyCx, bodyCy, axWaist, ayWaist, bodyRot, bodySx, bodySy, axHair, ayHair, drawW, drawH)
    let hairRot = bodyRot + dSin(t * 1.46) * (0.55 + 0.65 * wind) + flutter * (0.24 * wind)
    let hairSx = 1.0 + 0.020 * wind + 0.009 * dSin(t * 1.46 + 0.8)

    let axTail = 248.0 / 720.0
    let ayTail = 775.0 / 1020.0
    let tailPos = hmChildJoint(bodyCx, bodyCy, axWaist, ayWaist, bodyRot, bodySx, bodySy, axTail, ayTail, drawW, drawH)
    let tailRot = bodyRot + dSin(t * 1.68 - 0.4) * (4.2 + 3.4 * wind) + flutter * (0.90 * wind)

    // Pivot right near cheek-finger contact (346, 226) => <0.4px finger slip while ears & hair buns tilt briskly!
    let axNeck = 346.0 / 720.0
    let ayNeck = 226.0 / 1020.0
    let headPos = hmChildJoint(bodyCx, bodyCy, axWaist, ayWaist, bodyRot, bodySx, bodySy, axNeck, ayNeck, drawW, drawH)
    let headRot = bodyRot + swayDelayed * 0.90 + breath * 0.35

    let axEar = 292.0 / 720.0
    let ayEar = 126.0 / 1020.0
    let earPos = hmChildJoint(headPos.x, headPos.y, axNeck, ayNeck, headRot, 1.0, 1.0, axEar, ayEar, drawW, drawH)
    let earRot = headRot + hmEarTwitchDeg(t + 1.7)

    let axStL = 154.0 / 720.0
    let ayStL = 256.0 / 1020.0
    let stLBase = hmChildJoint(bodyCx, bodyCy, axWaist, ayWaist, bodyRot * 0.4, 1.0, 1.0, axStL, ayStL, drawW, drawH)
    let stLDy = dSin(t * 1.95) * (drawH * 0.012)
    let stLRot = dSin(t * 1.35) * 6.5

    let axStR = 565.0 / 720.0
    let ayStR = 175.0 / 1020.0
    let stRBase = hmChildJoint(bodyCx, bodyCy, axWaist, ayWaist, bodyRot * 0.4, 1.0, 1.0, axStR, ayStR, drawW, drawH)
    let stRDy = dCos(t * 1.85) * (drawH * 0.013)
    let stRRot = -dSin(t * 1.28 + 0.7) * 6.5

    let a = dClamp(alpha, 0.0, 1.0)
    canvas.drawImage(
        name: "hm2_hair_back",
        cx: hairPos.x, cy: hairPos.y, width: drawW, height: drawH,
        anchorX: axHair, anchorY: ayHair, rotationDeg: hairRot,
        scaleX: hairSx, scaleY: 1.0, alpha: a, additive: false
    )
    canvas.drawImage(
        name: "hm2_tail",
        cx: tailPos.x, cy: tailPos.y, width: drawW, height: drawH,
        anchorX: axTail, anchorY: ayTail, rotationDeg: tailRot,
        scaleX: 1.0, scaleY: 1.0, alpha: a, additive: false
    )
    let headSprite = hmSelectT2HeadSprite(t, fx.warpSurge)
    canvas.drawImage(
        name: headSprite,
        cx: headPos.x, cy: headPos.y, width: drawW, height: drawH,
        anchorX: axNeck, anchorY: ayNeck, rotationDeg: headRot,
        scaleX: 1.0, scaleY: 1.0, alpha: a, additive: false
    )
    canvas.drawImage(
        name: "hm2_ear_l",
        cx: earPos.x, cy: earPos.y, width: drawW, height: drawH,
        anchorX: axEar, anchorY: ayEar, rotationDeg: earRot,
        scaleX: 1.0, scaleY: 1.0, alpha: a, additive: false
    )
    canvas.drawImage(
        name: "hm2_body",
        cx: bodyCx, cy: bodyCy, width: drawW, height: drawH,
        anchorX: axWaist, anchorY: ayWaist, rotationDeg: bodyRot,
        scaleX: bodySx, scaleY: bodySy, alpha: a, additive: false
    )
    let gl2 = 0.5 + 0.5 * dSin(t * 2.2)
    let stScaleL = 1.0 + 0.045 * gl2
    let stScaleR = 1.0 + 0.045 * (1.0 - gl2)
    canvas.drawRadialGlow(cx: stLBase.x, cy: stLBase.y + stLDy, radius: drawW * 0.055, innerColor: withAlpha(pal.tertiary, 0.42 * a * gl2), outerColor: withAlpha(pal.tertiary, 0.0))
    canvas.drawRadialGlow(cx: stRBase.x, cy: stRBase.y + stRDy, radius: drawW * 0.065, innerColor: withAlpha(pal.secondary, 0.42 * a * (1.0 - 0.5 * gl2)), outerColor: withAlpha(pal.secondary, 0.0))
    canvas.drawImage(
        name: "hm2_star_l",
        cx: stLBase.x, cy: stLBase.y + stLDy, width: drawW, height: drawH,
        anchorX: axStL, anchorY: ayStL, rotationDeg: stLRot,
        scaleX: stScaleL, scaleY: stScaleL, alpha: a, additive: false
    )
    canvas.drawImage(
        name: "hm2_star_r",
        cx: stRBase.x, cy: stRBase.y + stRDy, width: drawW, height: drawH,
        anchorX: axStR, anchorY: ayStR, rotationDeg: stRRot,
        scaleX: stScaleR, scaleY: stScaleR, alpha: a, additive: false
    )
}

private func hmDrawT3Live2DRig(
    canvas: DashCanvas,
    drawCx: Double,
    drawTopY: Double,
    drawW: Double,
    drawH: Double,
    alpha: Double,
    ctx: DashThemeContext,
    pal: HajimiaoPalette
) {
    let t = dMax(0.0, ctx.now - 1700000000.0)
    let fx = ctx.fx
    let wind = dClamp(fx.speedFrac * 0.85 + fx.warpSurge * 0.25, 0.0, 1.0)
    let gLean = dClamp((fx.loadOutFrac - fx.loadRegenFrac) * 1.15, -1.3, 1.3)
    let flutter = dSin(fx.ambientPhase * DASH_PI * 2.0)

    let lev = dSin(t * 1.08)
    let sw3 = dSin(t * 0.68)
    let swDelayed = dSin(t * 0.68 - 0.65)
    let sc3 = 1.0 + 0.0065 * dSin(t * 1.18)

    let axWaist = 374.0 / 720.0
    let ayWaist = 572.0 / 1020.0
    let bodyCx = drawCx + sw3 * (drawW * 0.0055) + gLean * 1.0
    let bodyCy = drawTopY + ayWaist * drawH - lev * (drawH * 0.0065)
    let bodyRot = sw3 * 0.55 - gLean * 0.45

    let axHair = 280.0 / 720.0
    let ayHair = 620.0 / 1020.0
    let hairPos = hmChildJoint(bodyCx, bodyCy, axWaist, ayWaist, bodyRot, sc3, sc3, axHair, ayHair, drawW, drawH)
    let hairRot = bodyRot + dSin(t * 1.38) * (0.85 + 1.15 * wind) + flutter * (0.35 * wind)
    let hairSx = sc3 * (1.0 + 0.024 * wind + 0.010 * dSin(t * 1.38 + 0.9))

    let axNeck = 462.0 / 720.0
    let ayNeck = 356.0 / 1020.0
    let headPos = hmChildJoint(bodyCx, bodyCy, axWaist, ayWaist, bodyRot, sc3, sc3, axNeck, ayNeck, drawW, drawH)
    let headRot = bodyRot + swDelayed * 0.85 + lev * 0.35

    let axEar = 348.0 / 720.0
    let ayEar = 206.0 / 1020.0
    let earPos = hmChildJoint(headPos.x, headPos.y, axNeck, ayNeck, headRot, sc3, sc3, axEar, ayEar, drawW, drawH)
    let earRot = headRot + hmEarTwitchDeg(t + 3.1) * 0.88

    let axCh = 576.0 / 720.0
    let ayCh = 198.0 / 1020.0
    let chPos = hmChildJoint(headPos.x, headPos.y, axNeck, ayNeck, headRot, sc3, sc3, axCh, ayCh, drawW, drawH)
    let chRot = headRot + dSin(t * 1.78 - 0.5) * (3.2 + 2.8 * wind)

    let a = dClamp(alpha, 0.0, 1.0)
    canvas.drawImage(
        name: "hm3_hair_back",
        cx: hairPos.x, cy: hairPos.y, width: drawW, height: drawH,
        anchorX: axHair, anchorY: ayHair, rotationDeg: hairRot,
        scaleX: hairSx, scaleY: sc3, alpha: a, additive: false
    )
    canvas.drawImage(
        name: "hm3_body",
        cx: bodyCx, cy: bodyCy, width: drawW, height: drawH,
        anchorX: axWaist, anchorY: ayWaist, rotationDeg: bodyRot,
        scaleX: sc3, scaleY: sc3, alpha: a, additive: false
    )
    let headSprite = hmSelectT3HeadSprite(t)
    canvas.drawImage(
        name: headSprite,
        cx: headPos.x, cy: headPos.y, width: drawW, height: drawH,
        anchorX: axNeck, anchorY: ayNeck, rotationDeg: headRot,
        scaleX: sc3, scaleY: sc3, alpha: a, additive: false
    )
    canvas.drawImage(
        name: "hm3_ear_l",
        cx: earPos.x, cy: earPos.y, width: drawW, height: drawH,
        anchorX: axEar, anchorY: ayEar, rotationDeg: earRot,
        scaleX: sc3, scaleY: sc3, alpha: a, additive: false
    )
    canvas.drawImage(
        name: "hm3_chains",
        cx: chPos.x, cy: chPos.y, width: drawW, height: drawH,
        anchorX: axCh, anchorY: ayCh, rotationDeg: chRot,
        scaleX: sc3, scaleY: sc3, alpha: a, additive: false
    )

    let starBloom = 0.5 + 0.5 * dSin(t * 2.45)
    let handStar = hmChildJoint(bodyCx, bodyCy, axWaist, ayWaist, bodyRot, sc3, sc3, 278.0 / 720.0, 392.0 / 1020.0, drawW, drawH)
    let sr = drawW * (0.046 + 0.020 * starBloom)
    canvas.drawRadialGlow(cx: handStar.x, cy: handStar.y, radius: sr * 2.6, innerColor: withAlpha(pal.gold, 0.46 * a), outerColor: withAlpha(pal.primary, 0.0))
    hmDrawStar4(canvas, handStar.x, handStar.y, sr, sr * 1.18, withAlpha(pal.pearl, (0.55 + 0.35 * starBloom) * a))
}

public func drawHajimiaoTheme(
    canvas: DashCanvas,
    powerFX: PowerFXState,
    reactiveFX: ReactiveThemeState,
    s: TelemetrySnapshot
) {
    let ctx = beginReactiveThemeFrame(
        themeKey: "hajimiao",
        canvas: canvas,
        state: reactiveFX,
        powerFX: powerFX,
        s: s
    )
    let pal = hmMakePalette(ctx.fx)
    let themePal = hmMakeThemePalette(pal)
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
    hmDrawAmbientScene(canvas: canvas, dockTopY: dockTopY, dialBox: dialBox, charBox: charBox, navDockedLeft: stage.navDockedLeft, ctx: ctx, pal: pal, breath: breath, pulse: pulse)

    // 2. Strictly clip all HUD elements, reactor, Live2D character, sparkline pod, dock & navigation outside keep-outs
    canvas.save()
    canvas.clipOutKeepouts()

    // 3. Top Cockpit Header Strip
    hmDrawTopHeader(canvas: canvas, heroR: heroR, topY: headerTopY, height: headerH, ctx: ctx, pal: pal)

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
            hmDrawUnderOverlayTelemetry(canvas: canvas, rect: underRect, alpha: stage.navSlot.alpha, ctx: ctx, pal: pal)
        }
    }

    // 5. Tall HD Multi-Part Live2D Character Stage (ALWAYS VISIBLE)
    hmDrawCharacterStage(canvas: canvas, box: charBox, navDockedLeft: stage.navDockedLeft, ctx: ctx, pal: pal, breath: breath)

    // 6. Grand Multi-Ring Speed + Power/G Reactor Dial
    hmDrawReactorDial(canvas: canvas, box: dialBox, ctx: ctx, pal: pal, breath: breath, pulse: pulse)

    // 7. Side Live Velocity Sparkline & Segmented Battery Pod
    hmDrawSideSparklinePod(canvas: canvas, stageBotY: stageBotY, stage: stage, ctx: ctx, pal: pal)

    // 8. Full-Width Frameless Bottom Telemetry Dock
    let dockX0 = stage.lowerLeftSlot.rect.minX
    let dockX1 = stage.lowerRightSlot.rect.maxX
    let dockRect = DashRect(x: dockX0, y: dockTopY, width: dMax(140.0, dockX1 - dockX0), height: dockH - mHy(m, 3.0))
    hmDrawBottomDock(canvas: canvas, rect: dockRect, ctx: ctx, pal: pal, themePal: themePal)

    canvas.restore()
}

private func hmDrawAmbientScene(
    canvas: DashCanvas,
    dockTopY: Double,
    dialBox: DashRect,
    charBox: DashRect,
    navDockedLeft: Bool,
    ctx: DashThemeContext,
    pal: HajimiaoPalette,
    breath: Double,
    pulse: Double
) {
    let sp = ctx.screen
    let m = ctx.metrics
    let fx = ctx.fx
    let fullRect = DashRect(x: 0.0, y: 0.0, width: sp.width, height: sp.height)
    let accent = hmReactiveAccent(fx, pal)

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

    // Floating pastel-pink hearts & prism stars across the starry night sky
    for pIdx in 0..<14 {
        let u0 = hashUnit(pIdx, 131)
        let v0 = hashUnit(pIdx, 257)
        let sz = hashUnit(pIdx, 389)
        let spdK = 0.25 + 0.50 * hashUnit(pIdx, 461)
        let px = dRem(u0 + fx.starPhase * spdK * 0.45 + dRem(ctx.now * 0.03 * spdK, 1.0), 1.0) * sp.width
        let py = (1.0 - dRem(v0 + dRem(ctx.now * 0.042 * spdK, 1.0), 1.0)) * sp.height
        let r = mPx(m, 3.8 + 4.4 * sz)
        let dim = py > dockTopY ? 0.18 : 1.0
        let hCol = (pIdx % 2 == 0) ? pal.secondary : pal.primary
        hmDrawMiniHeart(canvas, px, py, r, withAlpha(hCol, (0.24 + 0.28 * sz) * dim), mLine(m, 1.4))
    }

    for sIdx in 0..<20 {
        let sx = (0.03 + 0.94 * hashUnit(sIdx, 503)) * sp.width
        let sy = (0.03 + 0.92 * hashUnit(sIdx, 607)) * sp.height
        let twinkle = 0.35 + 0.65 * (0.5 + 0.5 * dSin(ctx.now * (2.1 + 2.2 * hashUnit(sIdx, 709)) + toDouble(sIdx) * 1.7))
        let rStar = mPx(m, 2.5 + 4.8 * hashUnit(sIdx, 809)) * (0.72 + 0.38 * twinkle)
        let deckDim = sy > dockTopY ? 0.18 : 1.0
        let col = (sIdx % 3 == 0) ? pal.pearl : ((sIdx % 3 == 1) ? pal.secondary : pal.gold)
        hmDrawStar4(canvas, sx, sy, rStar, rStar * 1.16, withAlpha(col, (0.26 + 0.52 * twinkle) * deckDim))
    }

    let scrimTop = dockTopY - mHy(m, 10.0)
    canvas.fillLinearGradient(
        rect: DashRect(x: 0.0, y: scrimTop, width: sp.width, height: sp.height - scrimTop),
        x1: sp.width * 0.5, y1: scrimTop, x2: sp.width * 0.5, y2: sp.height,
        colors: [withAlpha(pal.bgDeep, 0.0), withAlpha(pal.bgDeep, 0.78), withAlpha(pal.bgDeep, 0.92)],
        locations: [0.0, 0.35, 1.0]
    )

    // --- dsh-theme-rheostat 3-Tier Heating & Sacred Starry Sanctuary Evolution ---
    let w2 = fx.rheoW2
    let w3 = fx.rheoW3
    let sacredHeat = dClamp(w2 * 0.42 + w3, 0.0, 1.0)
    let tLoc = dMax(0.0, ctx.now - 1700000000.0)

    // 1) Tier 2 & Tier 3 Expanding Ambient Aura (14px -> 24px -> 34px equivalent spread) + Astral Ribbons!
    if sacredHeat > 0.02 {
        let warmCol = mixColor(pal.primary, pal.gold, w3 * 0.72)
        canvas.drawRadialGlow(
            cx: charBox.midX, cy: charBox.minY + charBox.height * 0.52,
            radius: charBox.height * (0.50 + 0.36 * sacredHeat),
            innerColor: withAlpha(warmCol, 0.14 + 0.26 * sacredHeat + 0.05 * pulse),
            outerColor: withAlpha(warmCol, 0.0)
        )
        let ribbonSway = dSin(tLoc * 1.18) * mWx(m, 10.0)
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
            let rCol = rIdx == 2 ? pal.gold : mixColor(pal.primary, pal.tertiary, 0.45)
            canvas.strokePath(
                path: rp,
                color: withAlpha(rCol, (0.05 + 0.20 * sacredHeat) * (1.0 - toDouble(rIdx) * 0.22)),
                lineWidth: mLine(m, 5.5 + 5.0 * sacredHeat - toDouble(rIdx) * 1.4),
                cap: DashLineCap.round, join: DashLineJoin.round, dash: nil
            )
        }
    }

    // 2) Tier 3 Volumetric Celestial God-Rays + Rising Sacred Stardust Motes!
    if w3 > 0.02 {
        for bIdx in 0..<4 {
            let bxTop = charBox.minX + charBox.width * (0.15 + 0.26 * toDouble(bIdx)) + dSin(tLoc * 0.55 + toDouble(bIdx)) * mWx(m, 8.0)
            let bxBot = bxTop - sp.width * 0.18
            let bwTop = mWx(m, 18.0 + 8.0 * toDouble(bIdx % 2))
            let bwBot = bwTop * 2.4
            let ray = DashPath()
            ray.moveTo(bxTop - bwTop * 0.5, 0.0)
            ray.lineTo(bxTop + bwTop * 0.5, 0.0)
            ray.lineTo(bxBot + bwBot * 0.5, dockTopY)
            ray.lineTo(bxBot - bwBot * 0.5, dockTopY)
            ray.close()
            let rayCol = bIdx % 2 == 0 ? pal.gold : pal.primary
            canvas.fillPath(path: ray, color: withAlpha(rayCol, w3 * (0.055 + 0.025 * breath)))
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
            hmDrawStar4(canvas, fxPos, fyPos, fLen * 0.72, fLen, withAlpha(fCol, fFade * (0.18 + 0.44 * fk) * (fyPos > dockTopY ? 0.20 : 1.0)))
        }
    }

    // 3) Tier 3 Sacred Sanctuary Edge Illumination
    let edgeStr = dMax(w3 * 0.85, dClamp(fx.redlineGlow, 0.0, 1.0))
    if edgeStr > 0.01 {
        let eAlpha = edgeStr * (0.14 + 0.10 * pulse)
        let eCol = mixColor(mixColor(pal.primary, pal.gold, w3 * 0.75), pal.crimson, fx.redlineGlow * 0.55)
        let ew = mWx(m, 52.0)
        let eh = mHy(m, 38.0)
        canvas.fillLinearGradient(rect: DashRect(x: 0.0, y: 0.0, width: ew, height: sp.height), x1: 0.0, y1: 0.0, x2: ew, y2: 0.0, colors: [withAlpha(eCol, eAlpha), withAlpha(eCol, 0.0)])
        canvas.fillLinearGradient(rect: DashRect(x: sp.width - ew, y: 0.0, width: ew, height: sp.height), x1: sp.width, y1: 0.0, x2: sp.width - ew, y2: 0.0, colors: [withAlpha(eCol, eAlpha), withAlpha(eCol, 0.0)])
        canvas.fillLinearGradient(rect: DashRect(x: 0.0, y: 0.0, width: sp.width, height: eh), x1: 0.0, y1: 0.0, x2: 0.0, y2: eh, colors: [withAlpha(eCol, eAlpha * 0.76), withAlpha(eCol, 0.0)])
        canvas.fillLinearGradient(rect: DashRect(x: 0.0, y: sp.height - eh, width: sp.width, height: eh), x1: 0.0, y1: sp.height, x2: 0.0, y2: sp.height - eh, colors: [withAlpha(eCol, eAlpha * 0.85), withAlpha(eCol, 0.0)])
    }

    canvas.restore()
}

private func hmDrawTopHeader(
    canvas: DashCanvas,
    heroR: DashRect,
    topY: Double,
    height: Double,
    ctx: DashThemeContext,
    pal: HajimiaoPalette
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
        name: "logo_gemini",
        cx: iconCx, cy: cy, width: iconSz, height: iconSz,
        anchorX: 0.5, anchorY: 0.5, rotationDeg: 0.0,
        scaleX: 1.0, scaleY: 1.0, alpha: 1.0, additive: false
    )

    if spanW >= mWx(m, 168.0) {
        canvas.drawText(
            text: "GEMINI",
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
    hmDrawStar4(canvas, x1 - clockW, cy, mPx(m, 3.8), mPx(m, 3.8), pal.gold)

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

private func hmDrawReactorDial(
    canvas: DashCanvas,
    box: DashRect,
    ctx: DashThemeContext,
    pal: HajimiaoPalette,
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
        let col = hmHeatColor(t, pal, 1.0)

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
        let tipCol = hmHeatColor(frac, pal, 1.0)
        canvas.drawRadialGlow(cx: tx, cy: ty, radius: ringW * 1.9, innerColor: withAlpha(tipCol, 0.85), outerColor: withAlpha(tipCol, 0.0))
        hmDrawStar4(canvas, tx, ty, ringW * 0.56, ringW * 0.56, pal.pearl)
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
    let cZone1 = rgba(168.0, 98.0, 255.0)
    let cZone2 = rgba(98.0, 214.0, 255.0)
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
        // Precision rheostat coil windings
        for tk in 1..<4 {
            let tx = zx + segW * (toDouble(tk) / 4.0)
            canvas.drawLine(x1: tx, y1: barY + 1.0, x2: tx, y2: barY + barH - 1.0, color: withAlpha(pal.bgDeep, 0.36), width: 1.0, cap: DashLineCap.butt)
        }
    }

    let wiperX = rheoX0 + dClamp(fx.rheoSliderPos, 0.0, 1.0) * rheoW
    let wiperY = barY + barH * 0.5
    let wiperCol = activeT == 3 ? cZone3 : (activeT == 2 ? cZone2 : cZone1)
    canvas.drawRadialGlow(cx: wiperX, cy: wiperY, radius: barH * 2.4, innerColor: withAlpha(wiperCol, 0.88), outerColor: withAlpha(wiperCol, 0.0))
    hmDrawDiamond(canvas, wiperX, wiperY, mPx(m, 5.2), mPx(m, 6.4), pal.pearl)
}

private func hmDrawCharacterStage(
    canvas: DashCanvas,
    box: DashRect,
    navDockedLeft: Bool,
    ctx: DashThemeContext,
    pal: HajimiaoPalette,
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
    let haloCy = drawTopY + drawH * (0.32 - 0.04 * w3)
    let haloR = dMin(box.width * 0.44, drawH * 0.28) * (1.0 + 0.16 * sacredBoost)
    let haloCol = mixColor(pal.secondary, pal.gold, w3 * 0.75)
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

    // Rotating Sacred Astrolabe behind Hajimiao (expands into 12-spoke Golden Starlight Crown in Tier 3!)
    let rotH = dRem(ctx.now * 0.32, DASH_PI * 2.0)
    canvas.drawArc(cx: haloCx, cy: haloCy, radius: haloR, startDeg: 0.0, endDeg: 360.0, color: withAlpha(haloCol, 0.34 + 0.28 * sacredBoost), lineWidth: mLine(m, 1.6 + 0.6 * w3), cap: DashLineCap.butt)
    canvas.drawArc(cx: haloCx, cy: haloCy, radius: haloR * 0.82, startDeg: 0.0, endDeg: 360.0, color: withAlpha(pal.tertiary, 0.24 + 0.20 * sacredBoost), lineWidth: mLine(m, 1.4), cap: DashLineCap.butt)
    for k in 0..<8 {
        let ang = rotH + toDouble(k) * (DASH_PI * 0.25)
        let hx = haloCx + dCos(ang) * haloR
        let hy = haloCy + dSin(ang) * haloR
        hmDrawDiamond(canvas, hx, hy, mPx(m, 3.2 + 1.4 * w3), mPx(m, 3.2 + 1.4 * w3), withAlpha(k % 2 == 0 ? pal.gold : haloCol, 0.78))
    }
    if sacredBoost > 0.05 {
        let outerR = haloR * 1.16
        canvas.drawArc(cx: haloCx, cy: haloCy, radius: outerR, startDeg: 0.0, endDeg: 360.0, color: withAlpha(pal.gold, 0.42 * sacredBoost), lineWidth: mLine(m, 1.5), cap: DashLineCap.butt)
        for sIdx in 0..<12 {
            let sAng = -rotH * 0.75 + toDouble(sIdx) * (DASH_PI / 6.0)
            let r0 = outerR * 0.93
            let r1 = outerR * (sIdx % 3 == 0 ? 1.12 : 1.04)
            canvas.drawLine(
                x1: haloCx + dCos(sAng) * r0, y1: haloCy + dSin(sAng) * r0,
                x2: haloCx + dCos(sAng) * r1, y2: haloCy + dSin(sAng) * r1,
                color: withAlpha(pal.gold, 0.55 * sacredBoost), width: mLine(m, 1.5), cap: DashLineCap.round
            )
        }
    }

    // 2. 3-Tier Smooth Cross-Faded Multi-Bone Live2D Character Forms
    if w1 > 0.008 {
        let a1 = dClamp(w1 * (1.36 - 0.36 * w1), 0.0, 1.0)
        hmDrawLive2DRig(canvas: canvas, drawCx: drawCx, drawTopY: drawTopY, drawW: drawW, drawH: drawH, alpha: a1, ctx: ctx, pal: pal)
    }

    if w2 > 0.008 {
        let a2 = dClamp(w2 * (1.36 - 0.36 * w2), 0.0, 1.0)
        hmDrawT2Live2DRig(canvas: canvas, drawCx: drawCx, drawTopY: drawTopY, drawW: drawW, drawH: drawH, alpha: a2, ctx: ctx, pal: pal)
    }

    if w3 > 0.008 {
        let a3 = dClamp(w3 * (1.36 - 0.36 * w3), 0.0, 1.0)
        hmDrawT3Live2DRig(canvas: canvas, drawCx: drawCx, drawTopY: drawTopY + mHy(m, 6.0), drawW: drawW * 1.03, drawH: drawH * 1.03, alpha: a3, ctx: ctx, pal: pal)
    }

    // Ascension Metamorphosis Shimmer Flash during Tier Cross-Fade!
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

private func hmDrawUnderOverlayTelemetry(
    canvas: DashCanvas,
    rect: DashRect,
    alpha: Double,
    ctx: DashThemeContext,
    pal: HajimiaoPalette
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

private func hmDrawSideSparklinePod(
    canvas: DashCanvas,
    stageBotY: Double,
    stage: ResponsiveStage,
    ctx: DashThemeContext,
    pal: HajimiaoPalette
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
                    hmDrawSparklinePodContents(canvas: canvas, podRect: podRect, ctx: ctx, pal: pal, bat: bat, fx: fx, s: s)
                }
            }
        }
    }
}

private func hmDrawSparklinePodContents(
    canvas: DashCanvas,
    podRect: DashRect,
    ctx: DashThemeContext,
    pal: HajimiaoPalette,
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

private func hmDrawBottomDock(
    canvas: DashCanvas,
    rect: DashRect,
    ctx: DashThemeContext,
    pal: HajimiaoPalette,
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
