// Copyright (c) 2026 SilenceXSJ
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under GPL-3.0-only with the additional terms in NOTICE.
// The contributor confirms permission to distribute the character and artwork with this
// theme under those terms, including downstream redistribution. Evangelion character
// rights remain with their respective owners.
import Foundation

// @ninebot-theme
// id: asuka
// name: 明日香 · 贰号机
// shortTag: 插入栓座舱
// subtitle: 中央驾驶员 · 同步率光带 · 双模导航
// description: 明日香的头肩和胸口随呼吸起伏，发梢随风摆动，双眼自然眨动。身后双层八角环交替外扩，流焰与火星升起。左翼显示车速与功率或纵向 G，巡航显示车电；小屏用转向提示，大屏可展开地图。
// author: SilenceXSJ
// authorUrl: https://github.com/SilenceXSJ
// tier: community
// order: 1110
// appearance: dark
// brands: all
// screens: all
// tags: scifi, mechanical
// entry: drawAsukaTheme
// reactive: true
// navigation: true
// mapBackdrop: true
// continuousDynamic: true

private let asukaPalette = DashThemePalette(
    isDark: true, bgPrimary: rgba(16.0, 10.0, 14.0), surfaceFill: rgba(54.0, 24.0, 29.0),
    surfaceStroke: rgba(155.0, 75.0, 48.0), trackFill: rgba(90.0, 44.0, 37.0),
    textPrimary: rgba(251.0, 249.0, 245.0), textSecondary: rgba(224.0, 214.0, 208.0),
    textMuted: rgba(195.0, 177.0, 173.0), accentPrimary: rgba(255.0, 172.0, 104.0),
    accentSecondary: rgba(255.0, 205.0, 119.0), accentWarn: rgba(255.0, 136.0, 53.0),
    accentDanger: rgba(248.0, 68.0, 65.0), accentRegen: rgba(76.0, 231.0, 157.0)
)

private func asukaLabel(_ c: DashCanvas, _ value: String, _ x: Double, _ y: Double, _ size: Double,
                        _ color: DashColor, _ alignment: DashTextAlign = DashTextAlign.left,
                        _ weight: DashFontWeight = DashFontWeight.semibold) {
    c.drawText(text: value, x: x, y: y, size: size, weight: weight, color: color, align: alignment, monoDigits: true)
}

// The illustration has its own aspect ratio. The three HUD columns are solved in
// screen space so an ultra-wide or mirrored instrument never stretches the pilot.
public func drawAsukaTheme(canvas: DashCanvas, powerFX: PowerFXState, reactiveFX: ReactiveThemeState, s: TelemetrySnapshot) {
    let ctx = beginReactiveThemeFrame(themeKey: "asuka", canvas: canvas, state: reactiveFX, powerFX: powerFX, s: s)
    let stage = resolveResponsiveStage(ctx: ctx, policy: UpperLayoutPolicy.expandHeroWhenNoNav)
    let work = stage.workRect
    let m = ctx.metrics
    let footerY = work.maxY - work.height * 0.155
    let panelH = footerY - work.minY
    let pilotW = dMin(work.width * 0.42, (panelH - mHy(m, 4.0)) * 320.0 / 325.0)
    let pilotH = pilotW * 325.0 / 320.0
    let pilotX = work.midX + work.width * (stage.navDockedLeft ? 0.011 : -0.011)
    let pilot = DashRect(x: pilotX - pilotW * 0.5, y: footerY - pilotH, width: pilotW, height: pilotH)
    var portrait = pilot
    if ctx.screen.id == "4.3inch" {
        // On the native panel the original pilot occupies 200 × 204 whole pixels,
        // centred six pixels right of the midpoint and anchored to the footer.
        let w = toDouble(floorInt(pilot.width))
        let h = toDouble(roundInt(pilot.height))
        let cx = toDouble(roundInt(work.midX + work.width * 0.0125))
        portrait = DashRect(x: cx - w * 0.5, y: toDouble(roundInt(footerY)) - h, width: w, height: h)
    }
    let rings = asukaRingPulses(ctx.now)
    asukaCockpit(canvas, ctx, portrait, rings)

    canvas.save()
    canvas.clipOutKeepouts()
    asukaDrawPilot(canvas, portrait, ctx.now)

    let pad = mWx(m, 14.0)
    let leftX = work.minX + pad
    let rightX = work.maxX - pad
    var speedX = leftX
    var speedEnd = pilot.minX - pad * 0.3
    var sideX = pilot.maxX + pad * 0.25
    var sideEnd = rightX
    if !stage.navDockedLeft {
        speedX = pilot.maxX + pad * 0.3
        speedEnd = rightX
        sideX = leftX
        sideEnd = pilot.minX - pad * 0.25
    }
    let nav = ctx.effectiveNav
    let liveStatus = s.navigation?.status ?? NavigationStatus.idle
    let allowMap = liveStatus == NavigationStatus.navigating || liveStatus == NavigationStatus.idle
    let mapMode = allowMap && !m.isCompactScreen && !nav.simpleMode && nav.status == NavigationStatus.navigating
    let mapMix = mapMode ? stage.navMixEase : 0.0
    let speedTop = dLerp(work.minY, stage.navSlot.rect.maxY + mHy(m, 6.0), mapMix)
    if mapMix > 0.1 {
        let target = stage.navSlot.rect
        let visible = DashRect(x: target.x, y: target.y, width: target.width, height: target.height * mapMix)
        let slot = SlotPlacement(rect: visible, alpha: mapMix, scale: stage.navSlot.scale)
        drawNavViewportWidget(canvas: canvas, slot: slot, slideOffsetX: stage.navSlideOffsetX,
                              ctx: ctx, pal: asukaPalette, frameStyle: NavFrameStyle.seamlessVignette)
    }
    let speedBox = DashRect(x: speedX, y: speedTop, width: speedEnd - speedX, height: footerY - speedTop)
    // Dim the fixed rails gently as one pair of octagons hands over to the next.
    var railLight = 0.55
    for ring in rings {
        railLight += 0.45 * ring.light * ring.light
    }
    asukaSpeed(canvas, ctx, speedBox, mapMix, stage.navDockedLeft, railLight)

    var pocketY = work.minY + panelH * 0.33
    if let native = ctx.screen.floatingKeepout {
        if ctx.screen.floatingAnchor == KeepoutAnchor.topRight || ctx.screen.floatingAnchor == KeepoutAnchor.topLeft {
            pocketY = dMax(pocketY, native.maxY + mHy(m, 4.0))
        } else if ctx.screen.floatingAnchor == KeepoutAnchor.bottomRight {
            // The right-hand pocket moves above a bottom-right native card.
            pocketY = work.minY + mHy(m, 4.0)
        }
    }
    var pocketBottom = footerY - mHy(m, 6.0)
    if ctx.screen.floatingAnchor == KeepoutAnchor.bottomRight {
        if let native = ctx.screen.floatingKeepout {
            pocketBottom = dMin(pocketBottom, native.minY - mHy(m, 5.0))
        }
    }
    let pocket = DashRect(x: sideX, y: pocketY, width: sideEnd - sideX, height: pocketBottom - pocketY)
    canvas.save()
    canvas.clipRect(rect: pocket)
    if !mapMode && (ctx.signals.isNavActive || liveStatus == NavigationStatus.error) {
        asukaTurn(canvas, ctx, s.navigation ?? nav, pocket)
    } else {
        asukaVehicle(canvas, ctx, pocket)
    }
    canvas.restore()
    asukaFooter(canvas, ctx, stage, footerY)
    canvas.restore()
}

private func asukaPolygon(_ sides: Int, _ radius: Double, _ offset: Double) -> DashPath {
    let path = DashPath()
    for i in 0..<sides {
        let a = (toDouble(i) + offset) * 2.0 * DASH_PI / toDouble(sides)
        let x = radius * dCos(a)
        let y = radius * dSin(a)
        if i == 0 {
            path.moveTo(x, y)
        } else {
            path.lineTo(x, y)
        }
    }
    path.close()
    return path
}

private func asukaHoneycomb(_ level: Int) -> DashPath {
    let grid = DashPath()
    let radius = 6.4
    let cellH = radius * 1.73205
    for col in 0..<37 {
        let x = toDouble(col - 18) * radius * 1.5
        for row in 0..<27 {
            let y = toDouble(row - 13) * cellH + toDouble(col % 2) * cellH * 0.5
            let r2 = x * x + y * y
            let distance = (r2 - 12100.0) / 5720.0
            let shade = dExp(-distance * distance)
            if shade > 0.14 && roundInt(shade * 6.0) == level {
                // Each cell owns three edges; shared edges keep one stroke weight.
                grid.moveTo(x - radius, y)
                grid.lineTo(x - radius * 0.5, y - cellH * 0.5)
                grid.lineTo(x + radius * 0.5, y - cellH * 0.5)
                grid.lineTo(x + radius, y)
            }
        }
    }
    return grid
}

private let asukaCells = [
    asukaHoneycomb(1), asukaHoneycomb(2), asukaHoneycomb(3),
    asukaHoneycomb(4), asukaHoneycomb(5), asukaHoneycomb(6),
]
private let asukaOuterRing = asukaPolygon(8, 104.0, 0.5)
private let asukaInnerRing = asukaPolygon(8, 92.4, 0.5)

private struct AsukaBloomFace {
    let sector: DashPath
    let nx: Double
    let ny: Double
}

private func asukaBloomFaces() -> [AsukaBloomFace] {
    var faces: [AsukaBloomFace] = []
    for i in 0..<8 {
        let a = toDouble(i) * DASH_PI / 4.0
        let nx = dCos(a)
        let ny = dSin(a)
        // The edges meet on the bisectors. That makes the glow continuous
        // through the corners without stacking two bright strips there.
        let halfSide = 124.0 * (dSin(DASH_PI / 8.0) / dCos(DASH_PI / 8.0))
        let sector = DashPath()
        sector.moveTo(0.0, 0.0)
        sector.lineTo(124.0 * nx - halfSide * ny, 124.0 * ny + halfSide * nx)
        sector.lineTo(124.0 * nx + halfSide * ny, 124.0 * ny - halfSide * nx)
        sector.close()
        faces.append(AsukaBloomFace(sector: sector, nx: nx, ny: ny))
    }
    return faces
}

private func asukaEmber(_ alpha: Double) -> DashColor {
    return rgba(250.0, 82.0, 51.0, alpha)
}

private let asukaBloom = asukaBloomFaces()
private let asukaBloomBounds = DashRect(x: -135.0, y: -135.0, width: 270.0, height: 270.0)
// The cores are 85.4 and 96.1 units from the centre, measured along a face normal.
private let asukaBloomStops = [0.0, 0.14, 0.25, 0.33, 0.395, 0.45, 0.49, 0.535, 0.565, 0.61, 0.67, 0.75, 0.86, 1.0]
private let asukaBloomInks = [
    asukaEmber(0.0), asukaEmber(0.02), asukaEmber(0.085), asukaEmber(0.20),
    asukaEmber(0.54), asukaEmber(0.30), asukaEmber(0.17), asukaEmber(0.38),
    asukaEmber(0.60), asukaEmber(0.32), asukaEmber(0.12), asukaEmber(0.045),
    asukaEmber(0.01), asukaEmber(0.0),
]

// The octagons and power rails share the same white-hot core and diffuse amber halo.
private func asukaLitEdge(_ c: DashCanvas, _ path: DashPath, _ intensity: Double, _ inner: Bool, _ scale: Double) {
    let light = intensity * (inner ? 0.86 : 1.0)
    c.save()
    c.setShadow(blur: 4.5 * scale, color: rgba(255.0, 101.0, 39.0, 0.88 * light))
    c.strokePath(path: path, color: rgba(255.0, 118.0, 43.0, 0.53 * light), lineWidth: 3.8 * scale, join: DashLineJoin.round)
    c.clearShadow()
    c.strokePath(path: path, color: rgba(255.0, 169.0, 73.0, 0.75 * light), lineWidth: 2.55 * scale, join: DashLineJoin.round)
    c.strokePath(path: path, color: rgba(255.0, 224.0, 152.0, 0.96 * light), lineWidth: 1.65 * scale, join: DashLineJoin.round)
    c.strokePath(path: path, color: rgba(255.0, 250.0, 232.0, 0.94 * light), lineWidth: 0.85 * scale, join: DashLineJoin.round)
    c.restore()
}

private func asukaCycle(_ now: Double, _ period: Double) -> Double {
    let elapsed = dRem(now, period)
    return (elapsed < 0.0 ? elapsed + period : elapsed) / period
}

private struct AsukaRingPulse {
    let scale: Double
    let light: Double
}

private func asukaRingPulse(_ age: Double, _ interval: Double) -> AsukaRingPulse {
    let fade = 0.46
    let u = dClamp(age / (interval + fade), 0.0, 1.0)
    let travel = u + 0.075 * dSin(2.0 * DASH_PI * u)
    let alpha = smoothstep(age / fade) * (1.0 - smoothstep((age - interval) / fade))
    return AsukaRingPulse(scale: dLerp(0.952, 1.048, travel), light: alpha * (0.86 + 0.14 * dSin(DASH_PI * u)))
}

private func asukaRingPulses(_ now: Double) -> [AsukaRingPulse] {
    // A long expansion and a short one alternate. During the handoff both pairs
    // travel outwards, so the old outline never appears to jump back in.
    let slow = 2.9
    let fast = 1.5
    let period = slow + fast
    let t = asukaCycle(now + 1.25, period) * period
    return [asukaRingPulse(t, slow), asukaRingPulse(dRem(t + fast, period), fast)]
}

// Overlapping soft ellipses follow the plume. Their centres drift with the wind
// and their widths taper towards the tip, without a hard outline around the fire.
private let asukaFlameStops = [0.0, 0.24, 0.55, 0.80, 1.0]

private func asukaFlameEdge(_ path: DashPath, _ points: [DashPoint], _ reverse: Bool) {
    let last = points.count - 1
    var prev = reverse ? points[last] : points[0]
    for i in 1...last {
        let index = reverse ? last - i : i
        let next = points[index]
        path.quadTo(prev.x, prev.y, (prev.x + next.x) * 0.5, (prev.y + next.y) * 0.5)
        prev = next
    }
    path.lineTo(prev.x, prev.y)
}

private func asukaFlame(_ c: DashCanvas, _ height: Double, _ width: Double, _ curl: Double, _ heat: Double) {
    if heat < 0.025 {
        return
    }
    let steps = 20
    var left: [DashPoint] = []
    var right: [DashPoint] = []
    for i in 0...steps {
        let u = toDouble(i) / toDouble(steps)
        let taper = dSin(DASH_PI * u)
        let wave = curl - u * 6.4
        let curlX = (0.20 + 0.92 * u) * dSin(wave) + 0.21 * u * dSin(2.0 * wave - 0.8)
        let x = width * (u * 0.65 + curlX)
        let radius = width * taper * (1.60 - 0.78 * u) * (0.90 + 0.24 * dSin(wave - 0.65))
        let alpha = heat * taper
        let lip = x + radius * (0.18 + 0.33 * dSin(wave - 1.1))
        let hotWidth = radius * (0.18 + 0.11 * dCos(1.35 * wave))
        left.append(DashPoint(x: lip - hotWidth, y: -u * height))
        right.append(DashPoint(x: lip + hotWidth, y: -u * height))
        if i == 0 || i == steps {
            continue
        }
        c.save()
        c.translate(dx: x, dy: -u * height)
        c.scale(sx: radius, sy: height * (0.095 + 0.055 * taper))
        c.drawRadialGradient(cx: 0.0, cy: 0.0, radius: 1.0,
                             colors: [rgba(255.0, 239.0, 156.0, 0.68 * alpha), rgba(255.0, 197.0, 74.0, 0.53 * alpha),
                                      rgba(255.0, 122.0, 29.0, 0.27 * alpha), rgba(248.0, 77.0, 20.0, 0.08 * alpha),
                                      rgba(248.0, 77.0, 20.0, 0.0)], locations: asukaFlameStops)
        c.restore()
    }
    let filament = DashPath()
    filament.moveTo(left[0].x, left[0].y)
    asukaFlameEdge(filament, left, false)
    asukaFlameEdge(filament, right, true)
    filament.close()
    c.save()
    c.clipPath(path: filament)
    c.fillLinearGradient(rect: DashRect(x: -width * 3.0, y: -height, width: width * 6.0, height: height),
                         x1: 0.0, y1: 0.0, x2: 0.0, y2: -height,
                         colors: [rgba(255.0, 137.0, 40.0, 0.0), rgba(255.0, 188.0, 70.0, 0.42 * heat),
                                  rgba(255.0, 233.0, 143.0, 0.83 * heat), rgba(255.0, 204.0, 95.0, 0.53 * heat),
                                  rgba(255.0, 158.0, 55.0, 0.0)], locations: [0.0, 0.23, 0.55, 0.77, 1.0])
    c.restore()
}

private func asukaFirelight(_ c: DashCanvas, _ now: Double) {
    let gust = asukaCycle(now, 5.6) * 2.0 * DASH_PI
    for i in 0..<6 {
        let lane = toDouble(i / 2)
        let side = i % 2 == 0 ? -1.0 : 1.0
        let life = 3.9 + 0.38 * lane + (side + 1.0) * 0.24
        let age = dRem(asukaCycle(now, life) + toDouble(i) * 0.371, 1.0)
        let arc = dSin(age * DASH_PI)
        let curl = age * 2.0 * DASH_PI + toDouble(i) * 1.72
        let x = side * (38.0 + lane * 11.0 + 20.0 * arc + 5.5 * dSin(curl))
        let y = 118.0 - age * 177.0
        let height = (66.0 + 31.0 * arc + 7.0 * lane) * (0.94 + 0.16 * dSin(curl + 0.4))
        let width = 13.0 + 6.5 * arc + 2.5 * lane
        let heat = arc * arc * (0.82 + 0.28 * dSin(gust + side * 0.85))
        c.save()
        c.translate(dx: x, dy: y)
        c.scale(sx: side, sy: 1.0)
        c.drawRadialGlow(cx: 0.0, cy: -height * 0.44, radius: width * 2.05,
                         innerColor: rgba(255.0, 119.0, 34.0, 0.38 * heat), outerColor: rgba(255.0, 102.0, 28.0, 0.0))
        asukaFlame(c, height, width, curl, heat)
        c.restore()
    }

    for i in 0..<26 {
        let seed = toDouble((i * 17) % 29) / 29.0
        let life = 4.4 + 2.2 * seed
        let age = dRem(asukaCycle(now, life) + toDouble((i * 13) % 31) / 31.0, 1.0)
        let side = i % 2 == 0 ? -1.0 : 1.0
        let x = side * (18.0 + 125.0 * seed + 21.0 * age) + 7.0 * dSin(age * 6.0 + toDouble(i))
        let y = 112.0 - age * 252.0
        let light = dSin(age * DASH_PI) * (0.48 + 0.40 * seed)
        let dx = side * (0.3 + 1.35 * seed)
        let dy = 1.1 + 2.8 * seed
        c.drawLine(x1: x, y1: y, x2: x + dx, y2: y - dy, color: rgba(255.0, 116.0, 35.0, light * 0.25), width: 2.7, cap: DashLineCap.round)
        c.drawLine(x1: x, y1: y, x2: x + dx, y2: y - dy, color: rgba(255.0, 203.0, 120.0, light), width: 0.65 + seed * 0.45, cap: DashLineCap.round)
    }
}

private func asukaCockpit(_ c: DashCanvas, _ ctx: DashThemeContext, _ pilot: DashRect, _ rings: [AsukaRingPulse]) {
    let screen = ctx.screen
    let bounds = DashRect(x: 0.0, y: 0.0, width: screen.width, height: screen.height)
    // The same edge colour fills the screen and ends the glow, including under the OEM overlays.
    let breath = dSin(dRem(ctx.now, 6.0) * DASH_PI / 3.0)
    let edge = rgba(8.0 + 2.0 * breath, 7.0 + 1.5 * breath, 13.0 + 1.5 * breath)
    c.fillRect(rect: bounds, color: edge)
    let k = pilot.height / 204.0
    c.save()
    c.translate(dx: pilot.midX - k * 7.0, dy: pilot.minY + k * 97.3)
    c.scale(sx: k, sy: k)
    c.drawRadialGradient(cx: 0.0, cy: 0.0, radius: 238.0 + 7.0 * breath,
                         colors: [rgba(145.0, 51.0, 29.0), rgba(94.0, 29.0, 25.0), rgba(40.0, 15.0, 22.0), edge],
                         locations: [0.0, 0.40, 0.72, 1.0])
    for i in 0..<6 {
        c.strokePath(path: asukaCells[i], color: rgba(211.0, 78.0, 55.0, 0.21 * toDouble(i + 1) / 6.0), lineWidth: 0.55)
    }
    asukaFirelight(c, ctx.now)
    for ring in rings {
        if ring.light > 0.001 {
            asukaDrawRings(c, ring)
        }
    }
    c.restore()
}

private func asukaDrawRings(_ c: DashCanvas, _ ring: AsukaRingPulse) {
    c.save()
    c.scale(sx: ring.scale, sy: ring.scale)
    var halo: [DashColor] = []
    for ink in asukaBloomInks {
        halo.append(withAlpha(ink, ink.a * ring.light))
    }
    for face in asukaBloom {
        c.save()
        c.clipPath(path: face.sector)
        c.fillLinearGradient(rect: asukaBloomBounds, x1: 60.0 * face.nx, y1: 60.0 * face.ny,
                             x2: 124.0 * face.nx, y2: 124.0 * face.ny, colors: halo, locations: asukaBloomStops)
        c.restore()
    }
    asukaLitEdge(c, asukaOuterRing, ring.light, false, 1.0)
    asukaLitEdge(c, asukaInnerRing, ring.light, true, 1.0)
    c.restore()
}

// At 100 design units the quadratic controls meet on each pair of arc tangents.
private func asukaRailPath(_ radius: Double) -> DashPath {
    let path = DashPath()
    let start = 148.3 * DASH_PI / 180.0
    let step = (211.7 - 148.3) * DASH_PI / 180.0 / 6.0
    let controlRadius = radius / dCos(step * 0.5)
    path.moveTo(radius * dCos(start), radius * dSin(start))
    for i in 0..<6 {
        let mid = start + (toDouble(i) + 0.5) * step
        let end = mid + step * 0.5
        path.quadTo(controlRadius * dCos(mid), controlRadius * dSin(mid), radius * dCos(end), radius * dSin(end))
    }
    return path
}

private let asukaOuterRail = asukaRailPath(100.0)
private let asukaInnerRail = asukaRailPath(87.9)

private func asukaPowerArc(_ c: DashCanvas, _ ctx: DashThemeContext, _ box: DashRect, _ cy: Double, _ faceH: Double, _ light: Double) {
    let radius = dMin(box.width * 0.94, faceH * 0.736)
    let cx = box.minX + radius + dMin(box.width * 0.060, radius * 0.070)
    let railY = cy + faceH * 0.007
    if radius <= 0.0 {
        return
    }
    c.save()
    c.translate(dx: cx, dy: railY)
    c.scale(sx: radius / 100.0, sy: radius / 100.0)
    let stroke = dMax(0.75 * 100.0 / radius, 0.84)
    asukaLitEdge(c, asukaOuterRail, light, false, stroke)
    asukaLitEdge(c, asukaInnerRail, light, true, stroke)
    c.restore()
    let fraction = dMax(ctx.fx.loadOutFrac, ctx.fx.loadRegenFrac)
    let braking = ctx.fx.loadRegenFrac > ctx.fx.loadOutFrac
    let pitch = 62.6 / 17.0
    for i in 0..<17 {
        let t = toDouble(i) / 16.0
        let start = 148.7 + toDouble(i) * pitch
        let lit = braking ? asukaPalette.accentRegen : mixColor(rgba(255.0, 170.0, 77.0), rgba(245.0, 69.0, 39.0), t)
        let segment = braking ? 16 - i : i
        let dim = mixColor(rgba(114.0, 48.0, 34.0), rgba(87.0, 29.0, 23.0), t)
        c.drawArc(cx: cx, cy: railY, radius: radius * 0.94, startDeg: start + 0.26, endDeg: start + pitch - 0.26,
                  color: toDouble(segment) < fraction * 17.0 ? lit : dim, lineWidth: radius * 0.062, cap: DashLineCap.butt)
    }
}

private let asukaTraceStops = [0.0, 0.11, 0.25, 0.33, 0.42, 0.59, 0.73, 0.82, 0.93, 1.0]
private let asukaTraceInks = [
    rgba(186.0, 146.0, 121.0, 0.23), rgba(193.0, 168.0, 143.0, 0.55),
    rgba(166.0, 231.0, 195.0, 0.94), rgba(170.0, 216.0, 170.0, 0.84),
    rgba(255.0, 203.0, 159.0, 0.96), rgba(252.0, 187.0, 150.0, 0.95),
    rgba(161.0, 218.0, 179.0, 0.92), rgba(170.0, 203.0, 174.0, 0.78),
    rgba(190.0, 145.0, 143.0, 0.65), rgba(180.0, 128.0, 128.0, 0.23),
]

private func asukaWaveform(_ c: DashCanvas, _ box: DashRect, _ phase: Double) {
    let width = dMin(box.width * 0.46, box.height * 0.38)
    let k = width / 174.0
    c.save()
    c.translate(dx: box.minX + box.width * 0.686 - width * 0.5, dy: box.minY + box.height * 0.872)
    c.scale(sx: k, sy: k)
    let wave = DashPath()
    for i in 0...90 {
        let t = toDouble(i) / 90.0
        let x = t * 174.0
        let y = -17.0 * dSin((3.0 * t + phase) * 2.0 * DASH_PI)
        if i == 0 {
            wave.moveTo(x, y)
        } else {
            wave.lineTo(x, y)
        }
    }
    // Broad pools of light sit behind the axis and the single travelling trace.
    c.drawRadialGlow(cx: 43.0, cy: 5.0, radius: 26.0, innerColor: rgba(99.0, 238.0, 151.0, 0.19), outerColor: rgba(99.0, 238.0, 151.0, 0.0))
    c.drawRadialGlow(cx: 87.0, cy: 0.0, radius: 32.0, innerColor: rgba(255.0, 159.0, 81.0, 0.19), outerColor: rgba(255.0, 159.0, 81.0, 0.0))
    c.drawRadialGlow(cx: 130.0, cy: -4.0, radius: 25.0, innerColor: rgba(115.0, 233.0, 158.0, 0.15), outerColor: rgba(115.0, 233.0, 158.0, 0.0))
    c.fillLinearGradient(rect: DashRect(x: -3.0, y: -0.92, width: 180.0, height: 1.84),
                         x1: -3.0, y1: 0.0, x2: 177.0, y2: 0.0,
                         colors: [rgba(159.0, 170.0, 154.0, 0.22), rgba(149.0, 216.0, 164.0, 0.74),
                                  rgba(197.0, 210.0, 148.0, 0.78), rgba(152.0, 217.0, 169.0, 0.73), rgba(175.0, 141.0, 145.0, 0.25)])
    c.clipStrokedPath(path: wave, lineWidth: 2.05, cap: DashLineCap.round, join: DashLineJoin.round)
    c.fillLinearGradient(rect: DashRect(x: -2.0, y: -19.0, width: 178.0, height: 38.0),
                         x1: 0.0, y1: 0.0, x2: 174.0, y2: 0.0, colors: asukaTraceInks, locations: asukaTraceStops)
    c.restore()
}

private func asukaSpeedRail(_ c: DashCanvas, _ ctx: DashThemeContext, _ box: DashRect, _ speedOnLeft: Bool) {
    // Native 4.3-inch blade artwork, fitted under the current screen's status bar.
    let k = dMin(box.width / 140.0, box.height / 216.0)
    let left = speedOnLeft ? box.minX + 5.0 * k : box.maxX - 177.3 * k
    // Round once so easing back to 0.0% also turns off the last lit segment.
    let syncPercent = toDouble(roundInt(ctx.fx.speedFrac * 1000.0)) / 10.0
    c.save()
    c.translate(dx: left, dy: box.minY - 2.0 * k)
    c.scale(sx: k, sy: k)
    for i in 0..<20 {
        let t = toDouble(i) / 19.0
        let x = toDouble(i) * 8.7
        let top = 13.5 - 6.5 * t
        let bottom = 24.0 - 3.4 * t
        let p = DashPath()
        p.moveTo(x + 4.3, top)
        p.lineTo(x + 12.0, top - 0.3)
        p.lineTo(x + 7.2, bottom)
        p.lineTo(x, bottom + 0.13)
        p.close()
        var color = asukaPalette.accentRegen
        if t < 0.46 {
            color = mixColor(rgba(74.0, 231.0, 157.0), rgba(222.0, 210.0, 109.0), t / 0.46)
        } else if t < 0.76 {
            color = mixColor(rgba(222.0, 210.0, 109.0), rgba(255.0, 132.0, 55.0), (t - 0.46) / 0.30)
        } else {
            color = mixColor(rgba(255.0, 132.0, 55.0), rgba(242.0, 68.0, 65.0), (t - 0.76) / 0.24)
        }
        c.fillPath(path: p, color: withAlpha(color, toDouble(i) * 5.0 < syncPercent ? 1.0 : 0.36))
    }
    c.drawLine(x1: 4.7, y1: 11.2, x2: 177.0, y2: 5.1, color: rgba(233.0, 144.0, 107.0, 0.58), width: 1.0)
    c.restore()
    let sync = fmt1(syncPercent)
    asukaLabel(c, "EVA-02  //  SYNC \(sync)%", left + k, box.minY + 32.0 * k, 9.5 * k,
               asukaPalette.textSecondary, DashTextAlign.left, DashFontWeight.bold)
}

private func asukaSpeed(_ c: DashCanvas, _ ctx: DashThemeContext, _ box: DashRect, _ mapMix: Double, _ speedOnLeft: Bool, _ railLight: Double) {
    let pal = asukaPalette
    let m = ctx.metrics
    let showRail = mapMix < 0.5
    let railH = showRail ? box.height * 0.17 : 0.0
    if showRail {
        asukaSpeedRail(c, ctx, box, speedOnLeft)
    }
    let faceH = box.height - railH
    let cy = box.minY + railH + faceH * 0.44
    asukaPowerArc(c, ctx, box, cy, faceH, railLight)
    let speed = fmt0(dMax(0.0, ctx.s.speedKmh))
    let nudge = dMin(mWx(m, 7.0), box.width * 0.031)
    let speedX = box.minX + box.width * 0.59 + (speedOnLeft ? -nudge : nudge)
    let size = dMin(faceH * dLerp(0.56, 0.67, mapMix), box.width * (strLen(speed) > 2 ? 0.40 : 0.58))
    c.drawGradientText(text: speed, x: speedX, y: cy - size * 0.055, size: size,
                       colors: [pal.textPrimary, rgba(255.0, 249.0, 235.0), rgba(255.0, 207.0, 142.0)],
                       glowColor: rgba(255.0, 142.0, 60.0, 0.07), skew: 0.11, align: DashTextAlign.center, kern: -mPx(m, 1.8))
    let unitY = cy + size * dLerp(0.49, 0.55, mapMix)
    let unitX = box.minX + box.width * dLerp(0.308, 0.234, mapMix)
    var load = "\(fmtSigned2(ctx.s.longitudinalG)) G"
    var valueOffset = 3.0
    var valueWidth = toDouble(strLen(load)) * 0.64
    var color = pal.textPrimary
    if let watts = ctx.power.watts {
        load = "\(fmt0(watts))W"
        valueOffset = 3.98
        valueWidth = 1.06 + toDouble(strLen(load) - 1) * 0.69
        color = watts < -25.0 ? pal.accentRegen : pal.textPrimary
    }
    // Size the row once. Both the symbol and the left edge of the number have
    // their own positions so a wide W or a leading 1 cannot run into the bolt.
    let rowSize = dMin(mSp(m, 25.0), (box.maxX - unitX) / (valueOffset + valueWidth))
    asukaLabel(c, "km/h", unitX, unitY, rowSize * 0.97, pal.textSecondary)
    let dot = rowSize * 0.145
    c.fillRect(rect: DashRect(x: unitX + rowSize * 2.57 - dot * 0.5, y: unitY - dot * 0.5, width: dot, height: dot),
               color: rgba(224.0, 151.0, 113.0))
    if let watts = ctx.power.watts {
        asukaLoadSymbol(c, unitX + rowSize * 3.28, unitY, rowSize * 0.50, watts < -25.0)
    }
    asukaLabel(c, load, unitX + rowSize * valueOffset, unitY, rowSize, color, DashTextAlign.left, DashFontWeight.bold)
    if showRail {
        asukaWaveform(c, box, ctx.fx.ambientPhase)
    }
}

private func asukaLoadSymbol(_ c: DashCanvas, _ x: Double, _ y: Double, _ r: Double, _ regen: Bool) {
    c.save()
    c.translate(dx: x, dy: y)
    c.scale(sx: r, sy: r)
    if regen {
        c.drawArc(cx: 0.0, cy: 0.0, radius: 0.68, startDeg: 32.0, endDeg: 315.0,
                  color: asukaPalette.accentRegen, lineWidth: 0.22, cap: DashLineCap.round)
        c.drawLine(x1: 0.4, y1: -0.69, x2: 0.56, y2: -0.2, color: asukaPalette.accentRegen, width: 0.22)
    } else {
        let p = DashPath()
        p.moveTo(0.26, -1.07)
        p.lineTo(-0.71, 0.20)
        p.lineTo(-0.08, 0.20)
        p.lineTo(-0.22, 1.07)
        p.lineTo(0.71, -0.18)
        p.lineTo(0.06, -0.18)
        p.close()
        c.clipPath(path: p)
        c.fillLinearGradient(rect: DashRect(x: -0.72, y: -1.08, width: 1.44, height: 2.16),
                             x1: 0.0, y1: -1.07, x2: 0.0, y2: 1.07,
                             colors: [rgba(255.0, 185.0, 140.0), rgba(246.0, 138.0, 72.0), rgba(240.0, 153.0, 100.0)])
    }
    c.restore()
}

private func asukaVehicle(_ c: DashCanvas, _ ctx: DashThemeContext, _ box: DashRect) {
    let pal = asukaPalette
    let battery = ctx.battery
    var range = ""
    if let km = ctx.s.vehicleRangeKm {
        if km >= 0.0 {
            range = "\(fmt0(km))km"
        }
    }
    let voltage = battery.voltageText ?? ""
    var main = battery.percentText
    var details = voltage
    if battery.percent == nil {
        main = voltage
        details = ""
    }
    if strLen(range) > 0 {
        if strLen(main) == 0 {
            main = range
        } else {
            details = strLen(details) > 0 ? "\(details) · \(range)" : range
        }
    }
    let showPeak = strLen(main) == 0
    if showPeak {
        main = fmt0(dMax(0.0, ctx.s.maxSpeedKmh))
    }
    let size = dMin(dMin(mSp(ctx.metrics, 76.0), box.height * 0.55), box.width / (0.68 * toDouble(strLen(main))))
    let mid = box.minY + box.height * 0.54
    c.drawText(text: main, x: box.maxX - size * 0.065, y: mid - size * 0.26, size: size, weight: DashFontWeight.heavy,
               color: pal.textPrimary, align: DashTextAlign.right, monoDigits: true, skew: 0.10)
    if showPeak {
        asukaIconReading(c, asukaPeak, "km/h", box.minX, box.maxX, mid + size * 0.51,
                         mSp(ctx.metrics, 23.0), pal.accentPrimary, pal.textSecondary, true)
        return
    }
    let detailSize = dMin(mSp(ctx.metrics, 24.0), box.width / (0.68 * toDouble(iMax(1, strLen(details)))))
    asukaLabel(c, details, box.maxX, mid + size * 0.51, detailSize, pal.accentPrimary, DashTextAlign.right, DashFontWeight.bold)
}

private struct AsukaTurnReading {
    let value: String
    let unit: String
}

// The next maneuver stays available even beyond the map viewport. Distances
// round to 5 m until the first value that would round to a kilometre.
private func asukaTurnReading(_ nav: NavigationHUDState) -> AsukaTurnReading? {
    guard nav.status == NavigationStatus.navigating && nav.maneuver != NavigationManeuver.unknown else { return nil }
    var meters = nav.nextTurnDistanceMeters
    if nav.maneuver == NavigationManeuver.arrive && !(meters > 0.0 && meters <= 100_000_000.0) {
        meters = nav.remainingDistanceMeters
    }
    guard meters > 0.0 && meters <= 100_000_000.0 else { return nil }
    if meters < 5.0 {
        return AsukaTurnReading(value: "\(iMax(1, roundInt(meters)))", unit: "m")
    }
    if meters < 997.5 {
        return AsukaTurnReading(value: "\(roundInt(meters / 5.0) * 5)", unit: "m")
    }
    let km = meters / 1000.0
    let value = km < 9.95 ? fmt1(km) : fmt0(km)
    return AsukaTurnReading(value: value, unit: "km")
}

private func asukaTurn(_ c: DashCanvas, _ ctx: DashThemeContext, _ nav: NavigationHUDState, _ box: DashRect) {
    let pal = asukaPalette
    let cy = box.midY - (ctx.battery.voltageText != nil ? box.height * 0.095 : 0.0)
    var voltageY = cy
    if let cue = asukaTurnReading(nav) {
        let unitSize = mSp(ctx.metrics, 22.0)
        let right = box.maxX - unitSize * (cue.unit == "km" ? 1.62 : 1.08)
        let size = dMin(mSp(ctx.metrics, 58.0), (right - box.minX - box.width * 0.30) / (toDouble(strLen(cue.value)) * 0.7))
        let radius = dMin(box.height * 0.22, box.width * 0.13)
        asukaManeuver(c, nav.maneuver, box.minX + box.width * 0.145, cy, radius)
        asukaLabel(c, cue.value, right, cy, size, pal.textPrimary, DashTextAlign.right, DashFontWeight.heavy)
        asukaLabel(c, cue.unit, box.maxX, cy + size * 0.19, unitSize, pal.textSecondary, DashTextAlign.right)
        voltageY = cy + size * 0.85
    } else {
        let r = dMin(box.height * 0.21, box.width * 0.21)
        if nav.status == NavigationStatus.navigating && nav.maneuver != NavigationManeuver.unknown {
            asukaManeuver(c, nav.maneuver, box.midX, cy, r)
        } else {
            let ink = nav.status == NavigationStatus.error ? pal.accentDanger : (nav.status == NavigationStatus.arrived ? pal.accentRegen : pal.accentPrimary)
            asukaDrawIcon(c, asukaRouteStatus(nav.status), box.midX, cy, r, ink)
        }
        voltageY = cy + r * 1.55
    }
    if let voltage = ctx.battery.voltageText {
        asukaLabel(c, voltage, box.maxX, voltageY, mSp(ctx.metrics, 18.0), pal.accentPrimary, DashTextAlign.right)
    }
}

private func asukaManeuver(_ c: DashCanvas, _ maneuver: NavigationManeuver, _ x: Double, _ y: Double, _ r: Double) {
    if maneuver == NavigationManeuver.left || maneuver == NavigationManeuver.right {
        c.save()
        c.translate(dx: x, dy: y)
        c.scale(sx: maneuver == NavigationManeuver.left ? r : -r, sy: r)
        c.fillPath(path: asukaTurnArrow, color: asukaPalette.accentRegen)
        c.restore()
    } else {
        drawNavTurnGlyph(canvas: c, cx: x, cy: y, scale: r / 10.0, maneuver: maneuver, color: asukaPalette.accentRegen)
    }
}

private func asukaMakeTurnArrow() -> DashPath {
    let p = DashPath()
    p.moveTo(-1.0, -0.1)
    p.lineTo(-0.13, -0.96)
    p.lineTo(-0.13, -0.36)
    p.lineTo(0.25, -0.36)
    p.quadTo(1.0, -0.36, 1.0, 0.39)
    p.lineTo(1.0, 1.14)
    p.lineTo(0.56, 1.14)
    p.lineTo(0.56, 0.45)
    p.quadTo(0.56, 0.08, 0.18, 0.08)
    p.lineTo(-0.13, 0.08)
    p.lineTo(-0.13, 0.70)
    p.close()
    return p
}

private let asukaTurnArrow = asukaMakeTurnArrow()

// Instrument signs share a 20 × 20 coordinate space and rounded strokes.
private func asukaIconLine(_ p: DashPath, _ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) {
    p.moveTo(x1, y1)
    p.lineTo(x2, y2)
}

private func asukaIconCircle(_ p: DashPath, _ x: Double, _ y: Double, _ r: Double) {
    p.addRoundedRect(DashRect(x: x - r, y: y - r, width: r * 2.0, height: r * 2.0), r)
}

private func asukaDrawIcon(_ c: DashCanvas, _ shape: DashPath, _ x: Double, _ y: Double, _ r: Double, _ color: DashColor) {
    c.save()
    c.translate(dx: x, dy: y)
    c.scale(sx: r / 10.0, sy: r / 10.0)
    c.strokePath(path: shape, color: color, lineWidth: 2.0, cap: DashLineCap.round, join: DashLineJoin.round)
    c.restore()
}

private func asukaClockShape() -> DashPath {
    let p = DashPath()
    asukaIconCircle(p, 0.0, 0.0, 8.0)
    p.moveTo(0.0, -4.8)
    p.lineTo(0.0, 0.0)
    p.lineTo(3.7, 2.5)
    return p
}

private func asukaTripShape() -> DashPath {
    let p = DashPath()
    asukaIconCircle(p, -6.4, 5.8, 1.8)
    asukaIconCircle(p, 6.4, -5.8, 1.8)
    p.moveTo(-4.3, 5.8)
    p.lineTo(2.9, 5.8)
    p.quadTo(9.2, 5.8, 6.8, 1.3)
    p.quadTo(5.7, -0.5, 2.6, -0.5)
    p.lineTo(-1.6, -0.5)
    p.quadTo(-8.4, -0.5, -6.4, -4.3)
    p.quadTo(-5.4, -5.8, -2.7, -5.8)
    p.lineTo(4.2, -5.8)
    return p
}

private func asukaSpeedShape(_ peak: Bool) -> DashPath {
    let p = DashPath()
    p.moveTo(-7.3, 4.3)
    p.quadTo(-10.5, -3.0, -4.0, -7.0)
    p.quadTo(1.1, -10.0, 6.3, -6.0)
    p.quadTo(10.0, -3.0, 8.0, 3.5)
    if peak {
        asukaIconLine(p, -2.0, 3.5, 4.6, -4.0)
        p.moveTo(0.3, -3.7)
        p.lineTo(4.7, -4.0)
        p.lineTo(4.5, 0.4)
    } else {
        asukaIconLine(p, -3.0, 2.0, 2.0, -3.0)
        asukaIconLine(p, -5.0, 6.5, 5.0, 6.5)
    }
    return p
}

private let asukaClock = asukaClockShape()
private let asukaTrip = asukaTripShape()
private let asukaAverage = asukaSpeedShape(false)
private let asukaPeak = asukaSpeedShape(true)

private func asukaRouteStatus(_ status: NavigationStatus) -> DashPath {
    let p = DashPath()
    if status == NavigationStatus.planning {
        asukaIconLine(p, -6.0, -8.0, 6.0, -8.0)
        asukaIconLine(p, -6.0, 8.0, 6.0, 8.0)
        p.moveTo(-5.0, -7.0)
        p.quadTo(-5.0, -3.3, 0.0, 0.0)
        p.quadTo(5.0, 3.3, 5.0, 7.0)
        p.moveTo(5.0, -7.0)
        p.quadTo(5.0, -3.3, 0.0, 0.0)
        p.quadTo(-5.0, 3.3, -5.0, 7.0)
    } else if status == NavigationStatus.rerouting {
        p.moveTo(-6.5, 8.0)
        p.lineTo(-6.5, 3.0)
        p.quadTo(-6.5, 0.0, -3.5, 0.0)
        p.lineTo(2.0, 0.0)
        p.quadTo(5.5, 0.0, 5.5, -3.5)
        p.lineTo(5.5, -8.0)
        p.moveTo(1.5, -4.5)
        p.lineTo(5.5, -8.5)
        p.lineTo(9.0, -4.5)
    } else if status == NavigationStatus.arrived {
        asukaIconLine(p, -6.0, 8.0, -6.0, -8.5)
        p.moveTo(-5.5, -7.0)
        p.quadTo(-2.5, -9.0, 1.0, -6.7)
        p.quadTo(4.0, -4.9, 7.0, -6.8)
        p.lineTo(7.0, 0.6)
        p.quadTo(4.0, 2.6, 0.8, 0.6)
        p.quadTo(-2.0, -1.0, -5.5, 0.6)
    } else if status == NavigationStatus.error {
        p.moveTo(0.0, -8.0)
        p.lineTo(9.0, 7.4)
        p.lineTo(-9.0, 7.4)
        p.close()
        asukaIconLine(p, 0.0, -2.5, 0.0, 1.8)
        asukaIconLine(p, 0.0, 4.5, 0.0, 4.7)
    } else {
        p.moveTo(0.0, 8.0)
        p.quadTo(-7.0, 1.0, -6.5, -3.3)
        p.quadTo(-5.5, -9.0, 0.0, -9.0)
        p.quadTo(5.5, -9.0, 6.5, -3.3)
        p.quadTo(7.0, 1.0, 0.0, 8.0)
        asukaIconCircle(p, 0.0, -3.4, 1.8)
    }
    return p
}

private func asukaWeatherShape(_ condition: String) -> DashPath {
    let p = DashPath()
    let storm = condition.contains("雷")
    let snow = condition.contains("雪") || condition.contains("冰雹") || condition.contains("冰粒")
    let rain = condition.contains("雨")
    let haze = condition.contains("雾") || condition.contains("霾") || condition.contains("沙") || condition.contains("尘")
    let partly = condition.contains("多云") || condition.contains("少云")
    if storm || snow || rain || haze || partly || condition.contains("阴") || condition.contains("云") {
        if partly {
            p.moveTo(1.0, -5.0)
            p.quadTo(3.0, -10.0, 7.2, -6.2)
            asukaIconLine(p, 5.1, -9.0, 5.6, -10.1)
            asukaIconLine(p, 8.7, -6.5, 9.6, -7.2)
        }
        let y = (storm || snow || rain || haze) ? -2.0 : 0.8
        p.moveTo(-5.0, y + 4.8)
        p.quadTo(-10.0, y + 4.3, -8.1, y + 0.4)
        p.quadTo(-7.4, y - 1.6, -4.6, y - 1.5)
        p.quadTo(-2.5, y - 8.0, 2.4, y - 5.0)
        p.quadTo(4.8, y - 3.8, 4.8, y - 1.8)
        p.quadTo(9.3, y - 1.8, 8.8, y + 2.0)
        p.quadTo(8.4, y + 4.8, 5.0, y + 4.8)
        p.close()
        if storm {
            p.moveTo(1.5, 3.1)
            p.lineTo(-1.8, 6.0)
            p.lineTo(1.2, 6.0)
            p.lineTo(-1.0, 9.0)
        } else if snow {
            asukaIconLine(p, 0.0, 3.8, 0.0, 9.5)
            asukaIconLine(p, -2.5, 5.0, 2.5, 8.3)
            asukaIconLine(p, -2.5, 8.3, 2.5, 5.0)
        } else if rain {
            for i in 0..<3 {
                let x = -4.2 + toDouble(i) * 4.5
                asukaIconLine(p, x, 5.3, x - 1.5, 8.5)
            }
        } else if haze {
            asukaIconLine(p, -7.0, 5.8, 5.2, 5.8)
            asukaIconLine(p, -3.8, 9.0, 7.0, 9.0)
        }
    } else if condition.contains("晴") {
        asukaIconCircle(p, 0.0, 0.0, 4.0)
        for i in 0..<8 {
            let a = toDouble(i) * DASH_PI / 4.0
            asukaIconLine(p, 6.7 * dCos(a), 6.7 * dSin(a), 9.0 * dCos(a), 9.0 * dSin(a))
        }
    } else if condition.contains("风") {
        p.moveTo(-8.5, -2.4)
        p.lineTo(2.5, -2.4)
        p.quadTo(9.0, -2.4, 6.2, -6.8)
        p.quadTo(4.0, -9.0, 2.3, -6.5)
        p.moveTo(-6.5, 2.3)
        p.lineTo(4.0, 2.3)
        p.quadTo(9.2, 2.5, 7.1, 6.5)
        p.quadTo(5.6, 8.2, 3.8, 6.5)
    } else {
        // Only a temperature or an unrecognised condition is available.
        p.moveTo(-2.6, 1.9)
        p.lineTo(-2.6, -5.8)
        p.quadTo(-2.6, -10.3, 1.2, -8.4)
        p.quadTo(2.6, -7.8, 2.6, -5.8)
        p.lineTo(2.6, 1.9)
        p.quadTo(7.5, 7.8, 1.2, 9.0)
        p.quadTo(-6.8, 9.7, -4.3, 3.5)
        p.close()
        asukaIconLine(p, 0.0, -2.5, 0.0, 5.0)
    }
    return p
}

private func asukaReadingWidth(_ value: String) -> Double {
    var width = 0.0
    for glyph in value {
        let ch = "\(glyph)"
        if ch == "." || ch == ":" || ch == " " {
            width += 0.31
        } else if ch == "°" || ch == "/" || ch == "-" {
            width += 0.47
        } else if ch == "m" {
            width += 0.94
        } else {
            width += 0.69
        }
    }
    return width
}

private func asukaIconReading(_ c: DashCanvas, _ shape: DashPath, _ value: String, _ left: Double, _ right: Double,
                              _ y: Double, _ preferred: Double, _ iconColor: DashColor, _ ink: DashColor, _ alignRight: Bool = false) {
    let span = right - left
    let ems = 1.25 + asukaReadingWidth(value)
    let s = dMin(preferred, span / ems)
    let x = alignRight ? right - s * ems : left
    asukaDrawIcon(c, shape, x + s * 0.48, y, s * 0.49, iconColor)
    if strLen(value) > 0 {
        asukaLabel(c, value, x + s * 1.20, y, s, ink)
    }
}

private func asukaFooter(_ c: DashCanvas, _ ctx: DashThemeContext, _ stage: ResponsiveStage, _ top: Double) {
    let m = ctx.metrics
    let pal = asukaPalette
    let base = stage.workRect
    let small = ctx.screen.id == "4.3inch"
    let left = stage.lowerLeftSlot.rect.minX
    var right = stage.lowerRightSlot.rect.maxX
    if small {
        right = dMin(right, base.maxX - base.width * 0.105)
    }
    let width = right - left
    let h = base.maxY - top
    let cy = top + h * 0.52
    c.fillRect(rect: DashRect(x: base.minX, y: top, width: base.width, height: h), color: rgba(17.0, 11.0, 15.0))
    let ruleH = mPx(m, 1.6)
    let line = DashRect(x: left, y: top - ruleH, width: width, height: ruleH)
    c.fillLinearGradient(rect: line, x1: left, y1: line.y, x2: right, y2: line.y,
                         colors: [rgba(155.0, 56.0, 43.0, 0.3), pal.accentPrimary, rgba(195.0, 70.0, 57.0, 0.23)])
    let textSize = small ? 16.0 : mSp(m, 25.0)
    let tripX = left + width * 0.165
    let tireX = left + width * 0.334
    let tireEnd = small ? base.minX + base.width * 0.524 : left + width * 0.75
    let gap = small ? 5.0 : width * 0.023
    asukaIconReading(c, asukaClock, snapshotClockText(ctx.s), left, tripX - gap, cy, textSize, pal.accentPrimary, pal.textPrimary)
    let trip = "\(fmt1(dMax(0.0, ctx.s.displayedTripDistanceKm))) km"
    asukaIconReading(c, asukaTrip, trip, tripX, tireX - gap, cy, textSize, pal.accentPrimary, pal.textPrimary)
    for divider in [tripX, tireX] {
        let x = divider - (small ? 2.8 : width * 0.018)
        c.drawLine(x1: x, y1: cy - textSize * 0.42, x2: x, y2: cy + textSize * 0.42,
                   color: rgba(154.0, 129.0, 119.0, 0.5), width: mPx(m, 1.3))
    }
    if hasPriorityTirePressure(ctx) {
        if small {
            let tires = ctx.effectiveTires
            let hasTemperature = tires.frontTemperatureC != nil || tires.rearTemperatureC != nil
            let pressureY = hasTemperature ? cy - 6.5 : cy
            asukaCompactWheel(c, "F", tires.frontPressureBar, tires.frontTemperatureC, tireX, pressureY, cy + 8.0)
            asukaCompactWheel(c, "R", tires.rearPressureBar, tires.rearTemperatureC, (tireX + tireEnd) * 0.5, pressureY, cy + 8.0)
        } else {
            let rect = DashRect(x: tireX, y: top + 1.0, width: tireEnd - tireX, height: h - 2.0)
            drawTirePressureWidget(canvas: c, rect: rect, ctx: ctx, pal: pal, showFrame: false)
        }
    } else {
        let avg = "\(fmt1(dMax(0.0, ctx.s.avgSpeedKmh))) km/h"
        asukaIconReading(c, asukaAverage, avg, tireX, tireEnd, cy, textSize, pal.accentPrimary, pal.textPrimary)
    }
    let weather = ctx.s.weather
    if weather.temperatureC != nil || strLen(weather.conditionText) > 0 {
        var temperature = ""
        if let temp = weather.temperatureC {
            temperature = "\(fmt0(temp))°C"
        }
        let start = small ? base.minX + base.width * 0.65 : tireEnd + gap
        asukaIconReading(c, asukaWeatherShape(weather.conditionText), temperature, start, right, cy, textSize,
                         pal.accentSecondary, pal.textSecondary, true)
    }
}

// Stack temperature below each wheel so both readings fit to the left of the compact panel's TCS mark.
private func asukaCompactWheel(_ c: DashCanvas, _ label: String, _ pressure: Double?, _ temp: Double?,
                               _ x: Double, _ pressureY: Double, _ tempY: Double) {
    if pressure == nil && temp == nil {
        return
    }
    let pal = asukaPalette
    let value = pressure ?? 2.4
    let heat = temp ?? 0.0
    var dot = pal.accentRegen
    var ink = pal.textPrimary
    if value < 1.55 || value > 3.35 || heat >= 62.0 {
        dot = pal.accentDanger
        ink = dot
    } else if value < 1.85 || value > 3.10 || heat >= 52.0 {
        dot = pal.accentWarn
        ink = dot
    }
    c.fillCircle(cx: x + 2.0, cy: pressureY, radius: 2.0, color: dot)
    asukaLabel(c, label, x + 8.0, pressureY, 12.5, pal.textSecondary)
    if let bar = pressure {
        asukaLabel(c, fmt1(bar), x + 20.0, pressureY, 16.0, ink)
    }
    if let degrees = temp {
        asukaLabel(c, "\(fmt0(degrees))°C", x + 8.0, tempY, 12.5, degrees >= 52.0 ? dot : pal.textSecondary)
    }
}

// Paths follow the original 583 × 592 illustration. The integers in each outline
// are quarter-pixel coordinates, preserving thin seams and catchlights when scaled.
// The three loose locks have independent poses. The full portrait shares the torso's breathing motion.
private struct AsukaInk {
    let color: DashColor
    let poses: [DashPath]
}

private let asukaPoseCount = 96

private func asukaDigit(_ mark: String) -> Int {
    switch mark {
    case "0": return 0
    case "1": return 1
    case "2": return 2
    case "3": return 3
    case "4": return 4
    case "5": return 5
    case "6": return 6
    case "7": return 7
    case "8": return 8
    default: return 9
    }
}

private func asukaHairPoint(_ lock: Int, _ x: Double, _ y: Double, _ phase: Double) -> DashPoint {
    var bend = 0.0
    var delay = 0.0
    var dx = 0.0
    var dy = 0.0
    if lock == 1 {
        bend = smoothstep((145.0 - x) / 131.0)
        delay = 0.3
        dx = -8.0
        dy = 25.0
    } else if lock == 2 {
        bend = smoothstep((x - 430.0) / 144.0)
        delay = 1.35
        dx = 12.0
        dy = 31.0
    } else {
        let root = dMax(449.0, 445.0 + (y - 276.0) * 0.095)
        bend = smoothstep((y - 300.0) / 128.0) * smoothstep((x - root) / 12.0)
        delay = 2.45
        dx = 19.0
        dy = 8.0
    }
    let wave = phase - 1.6 * bend + delay
    let lift = bend * (0.82 * dSin(wave) + 0.18 * dSin(2.0 * wave - 0.4))
    let sway = bend * (0.78 * dSin(wave - 0.75) + 0.22 * dSin(2.0 * wave - 1.4))
    return DashPoint(x: x + dx * sway, y: y + dy * lift)
}

private func asukaOutlines(_ lock: Int, _ contours: [String]) -> [DashPath] {
    let count = lock == 0 ? 1 : asukaPoseCount
    var poses: [DashPath] = []
    var phases: [Double] = []
    for i in 0..<count {
        poses.append(DashPath())
        phases.append(toDouble(i) * 2.0 * DASH_PI / toDouble(count))
    }
    for contour in contours {
        var first = true
        var x = 0.0
        var coordinate = 0
        let pairs = contour + " "
        for glyph in pairs {
            let mark = "\(glyph)"
            if mark == "," {
                x = toDouble(coordinate) * 0.25
                coordinate = 0
            } else if mark == " " {
                let y = toDouble(coordinate) * 0.25
                for i in 0..<count {
                    let point = lock == 0 ? DashPoint(x: x, y: y) : asukaHairPoint(lock, x, y, phases[i])
                    if first {
                        poses[i].moveTo(point.x, point.y)
                    } else {
                        poses[i].lineTo(point.x, point.y)
                    }
                }
                first = false
                coordinate = 0
            } else {
                coordinate = coordinate * 10 + asukaDigit(mark)
            }
        }
        for path in poses {
            path.close()
        }
    }
    return poses
}

private func asukaInk(_ r: Double, _ g: Double, _ b: Double, _ lock: Int, _ contours: [String]) -> AsukaInk {
    // Restore the small midtone loss in the deep reds of the traced suit.
    let warmShadow = dClamp((r - g - 16.0) / 92.0, 0.0, 1.0) * dClamp((142.0 - g) / 100.0, 0.0, 1.0)
    let gain = 1.0 + 0.018 * warmShadow
    return AsukaInk(color: rgba(dMin(255.0, r * gain), dMin(255.0, g * gain), dMin(255.0, b * gain)), poses: asukaOutlines(lock, contours))
}

private func asukaPaint(_ c: DashCanvas, _ inks: [AsukaInk], _ pose: Int) {
    for ink in inks {
        c.fillPath(path: ink.poses[pose], color: ink.color)
    }
}

private func asukaBlink(_ now: Double) -> Double {
    let t = asukaCycle(now, 10.0) * 10.0
    let elapsed = t - (t < 4.9 ? 1.0 : 4.9)
    let release = t < 4.9 ? 0.30 : 0.24
    return smoothstep(elapsed / 0.105) * (1.0 - smoothstep((elapsed - release) / 0.16))
}

// The signed span follows each eye from its outer corner towards the nose.
// Both lids meet on the same curve. The iris keeps its shape behind the aperture.
private func asukaLids(_ opening: DashPath, _ lashes: DashPath, _ crease: DashPath, _ blink: Double,
                       _ x: Double, _ y: Double, _ span: Double, _ slant: Double) {
    let innerX = x + span
    let midX = x + span * 0.46
    let outerY = y + blink * 7.4
    let innerY = y + slant + blink * 4.2
    let upperY = y + slant * 0.46 + dLerp(-30.0, 16.0, blink)
    let lowerY = y + slant * 0.46 + dLerp(37.0, 16.0, blink)
    opening.moveTo(x, outerY)
    opening.quadTo(midX, upperY, innerX, innerY)
    opening.quadTo(midX, lowerY, x, outerY)
    opening.close()

    lashes.moveTo(x - span * 0.055, outerY + 0.35)
    lashes.quadTo(x + span * 0.05, outerY - 1.0, x + span * 0.08, outerY - 2.1)
    lashes.quadTo(midX, upperY - 3.7, innerX, innerY - 0.55)
    lashes.quadTo(midX, upperY + 3.8, x + span * 0.07, outerY + 1.4)
    lashes.close()
    crease.moveTo(x + span * 0.26, outerY - 5.5)
    crease.quadTo(midX, upperY - 5.0, innerX - span * 0.07, innerY - 4.0)
}

private func asukaPaintOpenEyes(_ c: DashCanvas) {
    let compact = c.screen.id == "4.3inch"
    for eye in asukaEyes {
        c.fillPath(path: eye.path, color: compact ? eye.compactColor : eye.color)
    }
}

private func asukaDrawEyes(_ c: DashCanvas, _ now: Double) {
    let blink = asukaBlink(now)
    if blink < 0.001 {
        asukaPaintOpenEyes(c)
        return
    }
    let opening = DashPath()
    let lashes = DashPath()
    let crease = DashPath()
    asukaLids(opening, lashes, crease, blink, 214.8, 179.6, 40.0, -1.0)
    asukaLids(opening, lashes, crease, blink, 342.7, 160.3, -44.0, 8.0)

    // The first pigment is the traced silhouette of both eyes, including the sclera.
    let sockets = asukaEyes[0].path
    let skin = rgba(252.0, 215.0, 197.0)
    c.strokePath(path: sockets, color: skin, lineWidth: 3.4, join: DashLineJoin.round)
    c.fillPath(path: sockets, color: skin)
    if blink < 0.999 {
        c.save()
        c.clipPath(path: opening)
        asukaPaintOpenEyes(c)
        c.restore()
    }
    c.strokePath(path: crease, color: rgba(142.0, 79.0, 71.0, 0.45 * blink), lineWidth: 1.15, cap: DashLineCap.round)
    c.fillPath(path: lashes, color: rgba(32.0, 18.0, 21.0))
}

private func asukaPilotBreath(_ now: Double) -> Double {
    // One deeper breath and one shallower breath, with slightly longer exhales.
    let cycle = asukaCycle(now - 0.65, 7.6) * 7.6
    let deep = cycle < 4.5
    let t = deep ? cycle : cycle - 4.5
    let inhale = deep ? 2.1 : 1.5
    let exhale = deep ? 2.4 : 1.6
    let air = t < inhale ? smoothstep(t / inhale) : 1.0 - smoothstep((t - inhale) / exhale)
    return -1.0 + (deep ? 2.0 : 1.24) * air
}

private func asukaDrawPilot(_ c: DashCanvas, _ rect: DashRect, _ now: Double) {
    let gust = asukaCycle(now, 12.0)
    let progress = 3.0 * gust + 0.08 * dSin(2.0 * DASH_PI * gust)
    let pose = (roundInt(progress * toDouble(asukaPoseCount)) + asukaPoseCount) % asukaPoseCount
    c.save()
    c.translate(dx: rect.x, dy: rect.y)
    c.scale(sx: rect.width / 583.0, sy: rect.height / 592.0)
    // The waist rises a little. Above it the torso opens, carrying the collar,
    // jaw, eyes and hair roots together while the loose ends keep their own motion.
    let breath = asukaPilotBreath(now)
    let expand = 0.0036 * breath
    let stretch = 0.0056 * breath
    c.translate(dx: -291.5 * expand - 1.0 * breath, dy: -592.0 * stretch - 1.20 * breath)
    c.scale(sx: 1.0 + expand, sy: 1.0 + stretch)
    asukaPaint(c, asukaLeftLock, pose)
    asukaPaint(c, asukaUpperLock, pose)
    asukaPaint(c, asukaLowerLock, pose)
    asukaPaint(c, asukaPilot, 0)
    asukaDrawComplexion(c)
    asukaDrawEyes(c, now)
    c.fillPath(path: asukaSmile, color: rgba(26.0, 12.0, 9.0))

    // The suit in the original artwork fades into the cockpit at the footer.
    c.save()
    c.clipPath(path: asukaPilot[0].poses[0])
    let fade = DashRect(x: 0.0, y: 562.4, width: 583.0, height: 29.6)
    c.fillLinearGradient(rect: fade, x1: 0.0, y1: fade.minY, x2: 0.0, y2: fade.maxY,
                         colors: [rgba(16.0, 10.0, 14.0, 0.0), rgba(16.0, 10.0, 14.0, 0.88)])
    c.restore()
    c.restore()
}

// The cheeks and forehead use smooth washes sampled from the light skin in the original.
// The silhouette leaves the jaw, nose ink, cast shadows and eye whites visible.
private let asukaSkinShape = asukaOutlines(0, [
    "853,675 858,705 863,706",
    "910,669 893,675 882,686 879,681 878,690 879,686 883,687 885,683 902,674 901,671",
    "1377,646 1373,646 1375,647 1371,653 1369,651 1369,658 1363,659 1366,665 1363,669 1362,662 1358,670 1362,671 1357,674 1357,679 1335,699 1337,707 1333,705 1334,711 1329,713 1331,715 1329,718 1325,715 1322,722 1311,722 1286,737 1261,734 1257,731 1259,730 1230,713 1223,711 1229,721 1218,714 1221,707 1213,701 1211,691 1207,694 1201,687 1201,679 1194,674 1197,669 1193,655 1202,646 1190,658 1193,657 1194,661 1191,663 1190,661 1182,670 1177,665 1178,655 1175,655 1174,663 1190,697 1189,706 1178,706 1147,678 1146,682 1154,689 1151,693 1150,690 1158,694 1155,702 1162,703 1162,707 1158,707 1166,711 1163,718 1170,719 1169,727 1171,725 1174,727 1171,733 1175,731 1177,741 1179,738 1190,751 1187,754 1185,750 1190,757 1190,762 1185,763 1178,758 1178,762 1174,761 1173,755 1173,758 1165,757 1165,751 1162,754 1151,746 1181,778 1178,782 1115,746 1079,718 1031,671 1046,703 1062,719 1066,729 1061,730 1054,726 1061,734 1054,738 1017,718 1006,706 1013,718 1010,749 997,769 997,775 975,790 954,794 949,791 951,789 946,783 929,786 925,782 914,782 903,774 910,769 894,765 893,759 893,762 887,761 883,753 878,754 877,749 873,750 865,738 874,773 914,861 934,893 967,927 997,950 1102,1018 1166,1051 1175,1050 1197,1033 1202,1033 1211,1021 1238,1006 1277,966 1283,965 1297,951 1293,955 1290,953 1297,946 1299,949 1298,945 1303,943 1302,939 1342,887 1359,853 1367,847 1367,841 1375,833 1377,822 1378,827 1382,818 1378,817 1379,811 1383,813 1386,809 1382,809 1382,801 1394,777 1395,765 1398,763 1399,767 1399,763 1406,761 1403,757 1411,755 1411,737 1415,735 1414,717 1413,729 1409,733 1403,731 1402,713 1402,727 1399,727 1398,702 1401,697 1402,706 1402,695 1378,655",
    "1125,854 1134,857 1129,866 1118,863",
    "1081,806 1086,809 1094,833 1097,830 1098,850 1106,861 1106,865 1102,865 1110,867 1109,871 1106,870 1110,874 1107,883 1087,882 1062,863 1062,854 1074,830",
    "883,647 883,669 903,658 919,658 906,658 907,654 913,654 897,647",
    "902,571 894,617 887,630 893,633 911,630 915,633 910,635 913,637 914,634 927,634 931,638 945,637 947,642 955,645 955,649 978,657 973,650 966,650 969,645 965,649 955,643 930,618 910,590",
    "1294,571 1298,571 1294,574 1310,593 1311,590 1319,595 1325,593 1357,617 1318,585 1305,570 1310,567",
    "1153,553 1173,625 1171,630 1182,622 1178,622 1181,618 1185,621 1191,615 1183,618 1189,611 1197,611 1194,610 1197,606 1201,609 1201,603 1205,602 1205,606 1209,598 1210,602 1213,595 1217,598 1219,591 1222,594 1237,585 1230,587 1165,551"
])[0]

private struct AsukaSkinTint {
    let x: Double
    let y: Double
    let radius: Double
    let color: DashColor
}

private let asukaSkinTints = [
    AsukaSkinTint(x: 236.0, y: 206.0, radius: 30.0, color: rgba(253.0, 213.0, 193.0)),
    AsukaSkinTint(x: 261.0, y: 209.0, radius: 25.0, color: rgba(254.0, 210.0, 189.0)),
    AsukaSkinTint(x: 314.0, y: 206.0, radius: 40.0, color: rgba(254.0, 214.0, 193.0)),
    AsukaSkinTint(x: 280.0, y: 238.0, radius: 42.0, color: rgba(254.0, 216.0, 196.0)),
    AsukaSkinTint(x: 227.0, y: 157.0, radius: 27.0, color: rgba(253.0, 215.0, 191.0)),
    AsukaSkinTint(x: 303.0, y: 160.0, radius: 27.0, color: rgba(251.0, 223.0, 212.0)),
]

private func asukaDrawComplexion(_ c: DashCanvas) {
    c.save()
    c.clipPath(path: asukaSkinShape)
    c.fillRect(rect: DashRect(x: 190.0, y: 125.0, width: 175.0, height: 145.0), color: rgba(252.0, 215.0, 197.0))
    for tint in asukaSkinTints {
        c.drawRadialGradient(cx: tint.x, cy: tint.y, radius: tint.radius,
                             colors: [withAlpha(tint.color, 0.85), withAlpha(tint.color, 0.68), withAlpha(tint.color, 0.20), withAlpha(tint.color, 0.0)],
                             locations: [0.0, 0.4, 0.75, 1.0])
    }
    c.restore()
}

// The smile is two tapered strokes. Its open centre and raised corner survive the compact layout.
private func asukaMouthOutline() -> DashPath {
    let path = DashPath()
    path.moveTo(267.92, 231.67)
    path.quadTo(268.66, 231.18, 269.6, 231.85)
    path.quadTo(271.38, 232.99, 274.52, 232.37)
    path.quadTo(278.4, 232.03, 281.06, 231.79)
    path.quadTo(278.56, 233.14, 275.42, 233.72)
    path.quadTo(272.32, 234.34, 270.34, 234.03)
    path.quadTo(268.51, 233.7, 267.92, 231.67)
    path.close()
    path.moveTo(286.98, 230.62)
    path.quadTo(291.38, 228.86, 294.78, 228.26)
    path.quadTo(300.74, 226.8, 303.41, 224.95)
    path.quadTo(304.05, 222.2, 305.49, 222.02)
    path.quadTo(307.53, 221.55, 306.71, 223.8)
    path.quadTo(305.58, 226.25, 301.92, 227.61)
    path.quadTo(297.15, 229.36, 292.17, 230.16)
    path.quadTo(289.54, 230.74, 286.98, 230.62)
    path.close()
    return path
}

private let asukaSmile = asukaMouthOutline()

private let asukaLeftLock = [
    asukaInk(144.0, 54.0, 38.0, 1, [
        "615,865 555,913 487,941 453,945 451,949 425,949 423,953 329,953 277,933 239,899 219,863 209,813 209,879 213,881 217,907 229,931 241,941 241,947 277,971 261,973 259,977 213,981 211,985 173,993 163,1001 153,1001 129,1013 123,1021 105,1029 87,1049 81,1049 45,1097 41,1115 33,1125 33,1139 25,1157 25,1195 27,1177 47,1125 55,1119 63,1101 117,1051 157,1031 167,1031 193,1019 235,1015 237,1011 423,1015 425,1011 459,1007 615,899"
    ]),
    asukaInk(36.0, 24.0, 33.0, 1, [
        "89,1069 61,1093 41,1121 33,1141 29,1141 25,1177 25,1167 49,1115",
        "151,1031 133,1037 107,1057"
    ]),
    asukaInk(230.0, 76.0, 38.0, 1, [
        "503,955 447,963 453,963 453,967 389,969 379,977 369,975 365,979 309,979 299,989 303,995 297,997 305,995 347,1005 389,1005 469,981 485,967 491,967 487,961"
    ]),
    asukaInk(95.0, 10.0, 8.0, 1, [
        "319,1011 259,1005 201,1009 179,1015 171,1007 147,1015 147,1023 155,1025 133,1035 125,1031 129,1025 121,1023 159,1001 129,1013 113,1025 121,1023 121,1029 87,1055 59,1087 53,1085 59,1095 45,1115 37,1117 41,1123 33,1125 25,1195 31,1157 35,1157 35,1163 35,1149 39,1151 39,1139 51,1117 63,1107 65,1097 121,1047 155,1035 155,1031 191,1023 191,1019 211,1019 207,1015",
        "615,865 555,913 523,929 513,929 513,933 501,933 501,937 459,945 461,949 437,949 437,953 339,953 371,959 409,959 491,943 561,913 597,887",
        "209,813 209,879 213,881 217,907 221,907 229,931 261,963 271,963 269,967 277,971 359,971 377,967 299,965 261,945 235,917 215,879 211,863 215,829 211,827"
    ]),
    asukaInk(197.0, 93.0, 45.0, 1, [
        "295,943 329,957 303,961 349,961",
        "615,883 609,887 611,879 565,915 475,951 421,963 391,963 403,965 381,973 259,977 195,991 201,991 201,997 183,995 191,997 185,1001 223,997 223,1001 293,1001 365,1013 393,1011 441,999 507,975 615,899"
    ]),
    asukaInk(56.0, 0.0, 0.0, 1, [
        "201,1015 141,1033 89,1067 61,1093 41,1121 39,1131 29,1141 25,1167 55,1107 95,1065 125,1043 175,1021",
        "277,969 313,969 279,959 289,967",
        "615,865 589,885 601,881"
    ]),
    asukaInk(198.0, 110.0, 86.0, 1, [
        "393,1011 327,1007 273,997 277,985 295,977 375,973 247,977 183,993 147,1011 193,1001 289,1003 365,1013",
        "529,959 515,969 503,969 497,979",
        "213,851 219,881 243,923 273,949 311,963 425,967 439,961 469,959 539,937 575,917 583,905 597,903 601,907 579,919 583,921 569,931 615,897 615,873 563,915 505,941 429,961 363,961 317,951 265,925 229,885"
    ]),
    asukaInk(121.0, 46.0, 34.0, 1, [
        "205,1009 145,1011 159,1001 133,1013 89,1045 57,1083 61,1089 65,1073 87,1053 93,1055 87,1065 109,1049 93,1051 107,1037 113,1037 115,1045 127,1033"
    ]),
    asukaInk(119.0, 28.0, 25.0, 1, [
        "217,899 237,937 257,959 269,963 267,955 225,917"
    ]),
    asukaInk(108.0, 41.0, 39.0, 1, [
        "105,1041 87,1063 81,1061 87,1055 59,1087 53,1087 59,1095 37,1121 93,1057 99,1059 113,1049 93,1051",
        "169,1019 147,1015 147,1023 155,1025 133,1035 125,1031 129,1025 121,1023 123,1027 109,1037 115,1039 111,1045"
    ]),
    asukaInk(255.0, 155.0, 125.0, 1, [
        "561,921 483,951 439,961 487,955"
    ]),
    asukaInk(136.0, 39.0, 9.0, 1, [
        "505,977 455,997 373,1015 407,1013 403,1011 449,1001"
    ]),
    asukaInk(82.0, 6.0, 4.0, 1, [
        "289,1011 213,1009 157,1027 175,1027 181,1017 185,1021 235,1009",
        "211,865 209,879 211,873 213,893 215,889 223,909 253,943 285,965 269,967 305,965 287,965 289,961 267,951 239,925 219,893"
    ]),
    asukaInk(189.0, 95.0, 51.0, 1, [
        "453,965 423,961 393,967",
        "615,883 549,933 479,959 505,955 487,963 493,967 473,981 437,995 373,1009 295,997 309,977 379,975 259,981 237,987 223,1001 283,999 379,1013 455,995 525,963 615,899"
    ]),
    asukaInk(197.0, 91.0, 36.0, 1, [
        "329,989 353,997 391,997 431,989 439,979 461,971 391,971 399,975 367,979 371,981 361,987 335,983"
    ]),
    asukaInk(133.0, 60.0, 56.0, 1, [
        "159,1009 151,1013 145,1009 95,1041 57,1083 61,1089 59,1083 65,1085 67,1073 123,1023 131,1025 129,1033 153,1025 143,1019"
    ]),
    asukaInk(172.0, 80.0, 61.0, 1, [
        "147,1011 193,1001 297,1005 183,1001 201,995 195,989 213,991 205,987",
        "213,851 225,895 263,943 299,961 335,953 301,949 293,943 297,941 287,941 289,937 253,917 229,885"
    ]),
    asukaInk(87.0, 4.0, 2.0, 1, [
        "219,901 253,943 275,959 281,957 275,959 245,933 223,899"
    ]),
    asukaInk(104.0, 9.0, 6.0, 1, [
        "229,919 251,949 253,945 267,955"
    ]),
    asukaInk(172.0, 93.0, 84.0, 1, [
        "201,993 195,989 187,999 183,993 147,1011",
        "215,849 225,895 231,905 247,909 223,875"
    ]),
    asukaInk(118.0, 45.0, 37.0, 1, [
        "129,1025 121,1023 123,1027 109,1037 115,1039 111,1045 121,1041",
        "169,1019 147,1015 147,1023 155,1025 145,1029"
    ]),
    asukaInk(186.0, 91.0, 57.0, 1, [
        "223,1001 283,999 341,1011 393,1011 273,997 277,985 309,977 237,987",
        "615,883 575,911 565,923 583,905 601,907 569,931 615,897"
    ]),
    asukaInk(113.0, 50.0, 48.0, 1, [
        "87,1055 57,1085 59,1095 49,1107 85,1067 81,1061"
    ]),
]

private let asukaUpperLock = [
    asukaInk(148.0, 57.0, 40.0, 2, [
        "1717,413 1747,475 1739,413",
        "1637,413 1637,651 1649,651 1659,661 1663,659 1665,667 1781,771 1795,775 1801,783 1833,799 1843,799 1853,807 1863,807 1889,819 1923,823 1925,827 2015,835 2017,839 2043,839 2045,843 2083,847 2097,855 2123,859 2171,883 2193,903 2199,903 2245,953 2269,1009 2273,1055 2277,1057 2269,1115 2249,1155 2233,1169 2229,1179 2251,1167 2279,1139 2303,1095 2303,1081 2307,1079 2309,1135 2305,1137 2305,1155 2289,1193 2291,1199 2291,1193 2303,1179 2303,1169 2311,1159 2319,1121 2323,1119 2327,1037 2323,1035 2319,989 2287,913 2267,891 2267,885 2199,821 2119,777 2109,777 2067,757 2127,759 2129,763 2151,763 2153,767 2187,775 2215,791 2225,803 2231,803 2259,835 2251,817 2239,807 2239,801 2203,765 2159,741 2145,741 2127,733 2045,733 2043,737 1957,733 1955,729 1937,729 1935,725 1921,725 1919,721 1885,713 1853,697 1799,651 1799,645 1783,631 1783,625 1767,607 1735,543 1735,533 1723,515 1723,505 1711,483 1691,417 1687,413"
    ]),
    asukaInk(28.0, 17.0, 26.0, 2, [
        "2309,1089 2311,1123 2307,1143 2305,1137 2305,1157 2301,1157 2303,1165 2297,1169 2299,1187 2303,1167 2307,1167 2311,1147 2315,1147 2315,1111 2311,1121",
        "2277,1061 2269,1117 2265,1117 2263,1133 2255,1145 2253,1141 2255,1149 2251,1153 2249,1149 2251,1155 2233,1169 2235,1175 2251,1167 2273,1141 2273,1125 2277,1123 2281,1129 2277,1123",
        "2283,927 2303,963 2319,1011 2319,989 2317,997 2305,963",
        "2217,853 2263,899 2271,913 2271,907 2255,887",
        "2191,765 2235,807 2205,771",
        "1637,571 1649,609 1701,699 1697,689 1705,687 1759,741 1695,671 1669,633"
    ]),
    asukaInk(229.0, 84.0, 40.0, 2, [
        "1867,777 1875,785 1871,789 1893,801 1955,819 2001,821 1985,817 1989,813 1983,809 1997,805 1957,795 1953,789 1957,785 1993,789 2007,797 2029,801 2035,807 2109,825 2131,839 2153,841 2187,863 2183,865 2187,863 2199,871 2191,873 2199,871 2203,875 2199,877 2203,875 2219,885 2205,865 2181,849 2181,843 2161,837 2093,795 2053,785 2047,779 2019,775 1989,755 1975,757 1927,747 1879,747 1899,779 1883,787",
        "1885,787 1893,783 1899,787 1893,791",
        "1731,637 1753,673 1775,697 1775,705 1795,721 1805,715 1789,701 1777,671 1767,665 1751,641 1747,643 1737,635",
        "1637,433 1637,525 1651,543 1655,561 1663,565 1677,591 1691,605 1697,603 1723,621 1713,599 1713,585 1709,587 1695,565 1697,559 1687,549 1689,543 1679,535 1677,523 1671,519 1673,511 1667,509 1661,495 1661,483 1653,477 1649,451 1643,451",
        "1651,413 1655,425 1657,421 1661,423 1679,463 1687,461 1687,435 1679,413"
    ]),
    asukaInk(89.0, 8.0, 5.0, 2, [
        "2267,1117 2249,1155 2229,1179 2259,1145",
        "1985,835 2043,839 2045,843 2083,847 2097,855 2123,859 2183,891 2233,937 2261,985 2261,995 2267,997 2265,1007 2267,999 2271,1003 2269,1023 2273,1025 2273,1051 2277,1057 2277,1113 2259,1159 2287,1127 2299,1103 2301,1085 2303,1095 2305,1079 2311,1089 2309,1135 2291,1199 2315,1143 2315,1099 2289,1019 2277,1003 2277,995 2269,989 2271,983 2265,973 2255,965 2239,931 2227,917 2229,913 2245,931 2233,913 2199,883 2203,893 2113,843 2049,835",
        "2309,1145 2309,1157 2305,1153",
        "2313,1119 2315,1141 2311,1143",
        "1999,749 2081,775 2133,799 2197,839 2249,887 2285,935 2313,995 2325,1045 2327,1091 2323,1009 2317,1009 2319,989 2315,987 2307,953 2287,913 2267,891 2267,885 2215,833 2183,815 2187,813 2177,817 2169,807 2173,809 2171,815 2099,777 2073,769 2071,765 2079,761 2069,761 2067,757 2043,759",
        "1637,547 1637,641 1641,651 1649,651 1659,661 1663,659 1665,667 1707,705 1707,693 1771,757 1811,787 1825,791 1825,795 1877,815 1887,815 1889,819 1903,819 1905,823 1975,831 1951,829 1875,807 1851,795 1853,791 1847,791 1833,779 1819,775 1809,763 1775,743 1749,717 1739,715 1717,683 1707,653 1671,613 1659,587 1651,581 1649,565",
        "1753,729 1757,727 1767,737 1763,739",
        "1677,643 1687,657 1683,669 1673,653",
        "1671,637 1675,639 1673,647 1669,645",
        "1671,619 1677,627 1675,635 1669,625",
        "1663,605 1669,613 1667,619 1661,611",
        "1709,473 1735,565 1773,651 1813,709 1871,763 1799,687 1783,659 1785,653 1781,653 1763,621 1765,615 1819,679 1887,723 1961,739 2089,735 2151,747 2173,755 2209,783 2203,777 2207,775 2229,797 2225,803 2231,803 2259,835 2251,817 2239,807 2239,801 2203,765 2197,765 2183,753 2175,753 2167,745 2153,743 2159,741 2151,743 2105,733 2045,733 2043,737 1961,735 1899,721 1853,699 1799,651 1799,645 1783,631 1783,625 1779,625 1745,577",
        "1653,451 1689,535 1737,617 1699,549",
        "1721,413 1741,455 1741,465 1747,465 1747,473 1747,461 1743,459 1735,429 1727,415"
    ]),
    asukaInk(195.0, 92.0, 43.0, 2, [
        "2109,777 2119,785 2127,785 2123,781 2115,783 2117,777",
        "2121,753 2143,751 2149,755 2141,757 2171,759 2167,765 2177,765 2171,759 2161,761 2159,755 2149,751",
        "1637,421 1637,533 1685,601 1693,609 1697,603 1765,699 1825,759 1883,799 1921,811 1927,817 1941,815 1971,827 2003,827 1987,829 2029,827 2109,839 2053,817 1963,797 1953,789 1969,785 2109,827 2151,847 2201,879 2251,927 2281,971 2303,1023 2293,975 2301,981 2273,923 2269,927 2235,887 2237,883 2233,885 2227,879 2229,873 2211,855 2159,819 2081,779 2055,777 2057,771 1985,753 1981,747 1897,731 1867,719 1847,703 1843,703 1849,709 1847,713 1833,709 1833,713 1827,713 1857,745 1899,779 1891,781 1843,745 1801,701 1781,671 1733,575 1687,413 1649,413 1729,581 1725,583 1723,579 1757,641 1759,653 1717,595 1675,517"
    ]),
    asukaInk(55.0, 0.0, 1.0, 2, [
        "2311,1095 2309,1139 2305,1137 2305,1155 2297,1169 2299,1187 2303,1167 2307,1167 2311,1147 2315,1147",
        "2277,1061 2275,1113 2269,1113 2271,1101 2265,1125 2261,1125 2263,1133 2255,1145 2253,1141 2255,1149 2251,1153 2249,1149 2251,1155 2237,1165 2235,1175 2247,1163 2251,1167 2273,1141 2273,1125 2277,1123 2281,1129 2277,1123",
        "2257,977 2257,983 2261,983 2281,1017",
        "2045,843 2063,841 2071,843 2071,847 2065,847 2081,847 2085,843 2049,839 2057,841",
        "2145,803 2217,853 2271,911 2313,985 2311,989 2323,1017 2323,1033 2323,1009 2319,1007 2315,977 2313,981 2295,941 2271,905 2221,853",
        "2179,757 2239,811 2205,771",
        "2021,755 2059,765 2125,793 2065,765 2077,761 2053,763",
        "1821,675 1857,705 1905,725 1873,713 1835,689",
        "1743,577 1775,651 1755,607 1757,601 1793,649 1817,673 1793,647",
        "1637,571 1637,583 1697,695 1705,703 1697,689 1705,687 1761,745 1799,775 1849,801 1845,803 1855,801 1863,805 1831,791 1787,763 1713,693 1677,645"
    ]),
    asukaInk(174.0, 127.0, 122.0, 2, [
        "2195,777 2225,801 2211,785"
    ]),
    asukaInk(198.0, 112.0, 87.0, 2, [
        "1957,821 1965,827 2001,825 2001,829 1985,829 2031,829 2113,839 2091,829 2075,829 2073,825 2043,829 2029,823 2021,827 2011,821 1983,825 1977,821",
        "2105,777 2133,789 2127,781 2113,781 2119,777",
        "2003,757 2033,767 2039,773 2071,777 2073,783 2097,789 2175,837 2189,841 2193,849 2227,875 2239,899 2271,931 2283,951 2285,983 2297,1007 2317,1071 2315,1091 2321,1119 2325,1077 2315,1011 2287,943 2249,891 2205,849 2145,809 2089,781",
        "2289,957 2289,971 2285,967",
        "1821,753 1843,775 1875,795 1923,813 1923,817 1943,819 1937,821 1953,819 1893,803 1871,791 1873,785 1863,773 1845,775 1845,767",
        "1769,625 1815,685 1811,691 1803,681 1811,697 1857,745 1853,735 1845,733 1853,731 1849,721 1887,735 1933,739 1973,749 2013,747 2047,755 2127,753 2173,767 2195,779 2193,773 2171,757 2113,741 1967,743 1897,729 1861,713 1827,689",
        "1681,413 1695,451 1699,479 1707,493 1703,505 1709,523 1703,529 1709,531 1707,537 1727,577 1725,583 1721,581 1757,637 1765,657 1799,703 1815,715 1815,721 1843,753 1853,755 1871,771 1875,769 1857,757 1807,707 1775,659 1733,569 1691,417",
        "1713,521 1713,535 1707,527"
    ]),
    asukaInk(119.0, 43.0, 29.0, 2, [
        "2261,989 2271,1023 2275,1019 2285,1031",
        "2075,839 2115,845 2113,851 2091,847 2165,879 2233,937 2273,993 2301,1051 2305,1073 2293,1059 2291,1087 2299,1097 2305,1077 2315,1097 2307,1073 2307,1049 2291,1007 2243,929 2161,859 2157,863 2097,839",
        "2201,905 2209,905 2229,929",
        "1707,695 1723,719 1725,713 1759,745",
        "1773,635 1791,671 1791,657",
        "1637,589 1637,651 1649,651 1659,661 1651,637 1653,625",
        "1637,539 1637,565 1669,625 1683,639 1683,647 1725,703 1797,767 1837,791 1909,815 1875,801 1799,747 1797,739 1779,733 1739,697 1721,653 1729,657 1713,631 1707,637 1693,619 1675,609 1653,579 1653,567"
    ]),
    asukaInk(247.0, 154.0, 93.0, 2, [
        "1973,783 2041,805 1991,785",
        "1867,777 1875,785 1871,789 1913,809 1955,819 2001,821 1905,797",
        "1673,413 1687,461 1687,435 1679,413"
    ]),
    asukaInk(116.0, 26.0, 25.0, 2, [
        "2145,801 2185,819 2243,863 2203,825 2199,829 2185,813 2177,817 2171,807 2171,815"
    ]),
    asukaInk(99.0, 36.0, 32.0, 2, [
        "2267,997 2277,1053 2277,1115 2261,1155 2287,1127 2301,1085 2303,1095 2287,1037 2291,1031 2283,1031 2283,1021",
        "2199,903 2229,935 2233,933 2225,917",
        "2265,897 2289,927 2311,973 2295,931",
        "2185,765 2209,783 2187,765 2193,763 2213,777 2251,821 2249,825 2239,803 2195,761",
        "1637,585 1641,619 1651,625 1667,667 1695,693",
        "1637,557 1637,569 1667,625 1715,689 1673,623 1677,627 1673,633 1671,619 1649,589 1649,569 1639,565"
    ]),
    asukaInk(244.0, 142.0, 115.0, 2, [
        "1761,633 1759,643 1785,679"
    ]),
    asukaInk(124.0, 18.0, 6.0, 2, [
        "2239,919 2291,1005 2275,967",
        "2129,845 2157,861 2161,857 2223,903 2169,861",
        "1651,559 1655,577 1677,609 1693,617 1707,635 1713,629 1731,655 1729,659 1721,649 1741,697 1835,771 1769,709 1703,617 1705,625 1699,625",
        "1637,413 1689,519 1647,413"
    ]),
    asukaInk(138.0, 44.0, 11.0, 2, [
        "1955,789 2131,841 2131,849 2157,861 2161,857 2171,869 2193,877 2193,883 2199,881 2251,933 2249,939 2293,1007 2295,1023 2299,1021 2279,971 2255,935 2185,869 2109,829 1981,789",
        "1857,747 1873,767 1901,781",
        "1723,599 1759,651 1739,613 1731,611 1735,607",
        "1643,549 1677,609 1693,617 1707,635 1713,629 1731,655 1729,659 1721,649 1741,697 1839,773 1763,699 1697,605 1693,611",
        "1637,413 1653,459 1655,447 1685,517 1699,535 1701,549 1717,577 1725,581 1651,417"
    ]),
    asukaInk(82.0, 8.0, 5.0, 2, [
        "2269,999 2303,1071 2291,1031",
        "2031,837 2071,847 2075,841 2077,847 2093,851 2091,845 2115,847",
        "2093,777 2195,839 2201,837 2257,887 2261,899 2247,885 2273,907 2273,917 2275,913 2291,937 2289,943 2293,949 2291,937 2299,949 2297,959 2299,953 2307,963 2319,997 2315,1001 2325,1049 2311,967 2287,913 2265,891 2267,885 2265,889 2249,871 2173,817",
        "2007,753 2045,759 2049,765 2063,761 2063,767 2055,767 2079,771 2067,765 2079,761",
        "2119,739 2171,751 2189,767 2191,763 2233,799 2249,825 2251,817 2211,773 2199,767 2203,765 2197,767 2149,743",
        "1693,675 1707,705 1701,685 1769,753 1811,783 1819,781 1829,795 1855,807 1859,801 1865,811 1889,819 1929,823 1909,823 1909,817 1865,805 1797,769 1753,733 1697,671 1713,697",
        "1769,633 1773,649 1801,693 1853,747 1811,705",
        "1771,621 1819,677 1877,717 1965,739 2021,737 1951,735 1875,713 1809,665",
        "1713,489 1745,587 1751,585 1749,597 1749,591 1755,591 1751,601 1761,623 1759,609 1767,615 1769,611 1741,573 1719,511 1719,493"
    ]),
    asukaInk(46.0, 1.0, 1.0, 2, [
        "2275,1093 2275,1113 2269,1113 2265,1137 2239,1173 2261,1153 2275,1113"
    ]),
    asukaInk(191.0, 93.0, 51.0, 2, [
        "1957,821 1973,823 1971,827 2003,827 1987,829 2017,825 2045,831 2077,825 2075,829 2095,831 2003,807 1985,809 1991,813 1987,817 2003,821 1997,825",
        "1827,713 1891,771 1879,745 1989,753 2019,773 2093,793 2161,835 2181,841 2183,849 2211,869 2219,887 2153,843 2137,841 2197,871 2195,875 2251,927 2281,971 2303,1023 2291,959 2271,927 2227,879 2225,869 2159,819 2081,779 2055,777 2031,763 1985,753 1981,747 1895,733 1849,711",
        "1715,589 1725,621 1705,613 1765,699 1843,775 1873,793 1867,775 1897,787 1887,787 1895,781 1885,783 1877,775 1887,777 1843,745 1791,693 1757,643 1791,693 1791,701 1807,715 1795,723 1773,705 1773,697 1729,637 1737,633 1749,643",
        "1651,455 1673,519 1711,585 1675,517",
        "1681,413 1691,449 1687,463 1677,463 1659,423 1657,429 1727,579 1713,501 1707,501 1687,417"
    ]),
    asukaInk(201.0, 92.0, 37.0, 2, [
        "2033,797 2089,821 2099,817 2099,811 2081,801 2053,795 2051,799 2041,793",
        "1895,773 1911,795 1951,805 1965,803 1953,795 1955,785 1973,777 1985,783 1991,779 1987,771 1975,771 1969,763 1921,755 1903,759 1903,769",
        "1637,457 1641,521 1653,535 1655,549 1701,601 1703,589 1693,563 1657,505"
    ]),
    asukaInk(139.0, 63.0, 59.0, 2, [
        "1707,695 1723,719 1727,715"
    ]),
    asukaInk(174.0, 85.0, 65.0, 2, [
        "2295,975 2303,1001 2301,1025 2317,1071 2321,1119 2323,1053 2319,1035 2315,1039 2317,1023 2307,987 2305,993 2303,979 2301,983",
        "2217,859 2271,925 2259,903",
        "1969,743 2047,755 2137,751 2129,755 2139,757 2147,755 2139,749 2161,755 2145,759 2159,757 2165,761 2159,763 2195,779 2171,757 2121,747 2133,745 2101,743 2113,741",
        "1769,625 1815,685 1811,691 1803,681 1811,697 1837,725 1825,713 1847,711 1841,703 1845,701 1813,683 1823,685"
    ]),
    asukaInk(161.0, 61.0, 24.0, 2, [
        "1955,789 1983,801 2033,811 1969,793 1987,791",
        "1649,555 1701,625 1703,615 1721,637 1697,605 1693,611",
        "1669,459 1691,525 1725,581"
    ]),
    asukaInk(89.0, 12.0, 11.0, 2, [
        "2245,871 2289,923 2275,897"
    ]),
    asukaInk(122.0, 39.0, 16.0, 2, [
        "2229,915 2281,997 2279,1003 2293,1021 2307,1069 2307,1049 2291,1007",
        "2119,845 2203,891 2161,859 2157,863",
        "1653,577 1673,613 1709,653 1735,709 1819,773 1875,805 1909,815 1875,801 1747,705 1735,691 1721,653 1729,657 1713,631 1707,637 1693,619 1685,619"
    ]),
    asukaInk(164.0, 86.0, 77.0, 2, [
        "2321,1043 2315,1085 2321,1119 2325,1089",
        "2147,749 2161,755 2151,761 2159,757 2165,765 2173,759 2179,765 2171,767 2195,779 2179,761",
        "2053,755 2099,753 2075,745",
        "1769,625 1779,643 1817,681"
    ]),
    asukaInk(224.0, 128.0, 81.0, 2, [
        "1867,777 1875,785 1871,789 1913,809 1955,819 2001,821 1905,797",
        "1673,413 1687,461 1687,435 1679,413"
    ]),
    asukaInk(112.0, 40.0, 31.0, 2, [
        "2293,1059 2291,1087 2299,1097 2303,1083",
        "1673,623 1685,641 1683,647 1715,689",
        "1637,589 1637,611 1651,625 1651,633 1653,625",
        "1637,557 1649,585 1649,569 1639,565"
    ]),
    asukaInk(76.0, 0.0, 0.0, 2, [
        "1709,693 1761,745 1799,775 1805,773 1809,781"
    ]),
    asukaInk(187.0, 94.0, 60.0, 2, [
        "1957,821 1973,823 1971,827 2003,827 1987,829 2015,829 2013,823 2019,829 2071,829",
        "2003,757 2039,773 2071,777 2073,783 2097,789 2189,841 2227,875 2239,899 2279,941 2285,983 2303,1023 2289,955 2227,879 2225,869 2123,799 2081,779 2055,777 2031,763",
        "1821,753 1843,775 1873,793 1863,773 1845,775 1845,767",
        "1827,713 1857,745 1853,735 1845,733 1853,731 1849,721 1887,735 1983,749 1895,733 1849,711",
        "1793,695 1843,753 1875,769",
        "1697,463 1707,493 1703,505 1709,523 1703,529 1709,531 1707,537 1727,579 1713,501 1707,501"
    ]),
    asukaInk(103.0, 30.0, 18.0, 2, [
        "2191,891 2197,903 2227,919 2205,893",
        "2091,847 2119,859 2123,855 2155,873 2149,863 2109,843 2105,843 2117,847 2113,851",
        "1637,623 1639,649 1659,661 1649,625"
    ]),
    asukaInk(197.0, 96.0, 38.0, 2, [
        "2039,803 2091,819 2079,801 2049,795",
        "1903,789 1931,803 1965,803 1937,791 1939,783 1925,785 1923,791"
    ]),
]

private let asukaLowerLock = [
    asukaInk(152.0, 60.0, 44.0, 3, [
        "1797,1065 1797,1281 1823,1555 1827,1555 1827,1545 1843,1507 1847,1473 1851,1471 1851,1445 1855,1443 1855,1333 1851,1331 1851,1305 1847,1303 1847,1281 1843,1279 1837,1243 1843,1243 1889,1293 1889,1299 1913,1329 1917,1343 1925,1349 1949,1405 1953,1439 1957,1441 1957,1467 1961,1469 1965,1539 1961,1541 1961,1579 1957,1581 1949,1623 1917,1679 1887,1709 1881,1709 1875,1719 1877,1715 1903,1711 1959,1679 1979,1659 1979,1653 1991,1643 1991,1637 2015,1607 2035,1567 2035,1557 2047,1531 2047,1517 2051,1515 2051,1497 2055,1495 2055,1397 2051,1395 2047,1357 2043,1355 2035,1321 2027,1311 2027,1301 1991,1233 1971,1211 1959,1141 1955,1139 1955,1129 1951,1127 1951,1117 1931,1065"
    ]),
    asukaInk(33.0, 16.0, 24.0, 3, [
        "1973,1659 1933,1691 1927,1689 1923,1697 1933,1695 1937,1689 1941,1691 1953,1677 1957,1679",
        "2011,1577 1999,1619 1981,1649 1991,1641 1989,1637 2013,1601",
        "1965,1577 1943,1645 1923,1677 1893,1709 1917,1687 1943,1649 1963,1601",
        "1879,1261 1933,1317 1971,1373 1921,1301",
        "1797,1201 1803,1211 1821,1223 1821,1229 1833,1243 1831,1231 1869,1253 1839,1227"
    ]),
    asukaInk(231.0, 78.0, 40.0, 3, [
        "1887,1065 1895,1075 1895,1085 1909,1097 1911,1113 1919,1117 1923,1129 1941,1141 1953,1137 1935,1079 1933,1085 1921,1065",
        "1797,1065 1797,1125 1827,1145 1835,1157 1851,1161 1889,1195 1957,1279 1955,1285 1959,1285 1965,1301 1973,1305 1973,1319 1981,1323 2005,1371 2007,1389 2017,1403 2019,1425 2029,1443 2033,1467 2041,1475 2045,1455 2033,1347 2025,1339 2013,1303 2005,1297 2005,1291 1997,1285 1967,1235 1941,1209 1917,1175 1853,1111 1845,1109 1841,1097 1835,1097"
    ]),
    asukaInk(90.0, 11.0, 10.0, 3, [
        "1797,1167 1797,1263 1803,1345 1805,1289 1817,1309 1817,1339 1807,1383 1817,1481 1829,1437 1827,1407 1821,1399 1821,1365 1827,1345 1821,1279 1827,1263 1831,1269 1823,1247 1825,1237 1843,1277 1835,1235 1873,1261 1895,1283 1895,1293 1905,1303 1937,1373 1937,1383 1941,1383 1949,1419 1953,1421 1953,1439 1957,1441 1961,1495 1965,1495 1961,1589 1949,1627 1925,1671 1893,1705 1877,1713 1891,1715 1943,1691 1979,1659 1979,1653 1991,1643 2003,1617 2019,1599 2035,1567 2043,1535 2029,1569 2017,1585 2017,1571 2029,1547 2023,1531 2023,1503 2019,1483 2007,1469 1999,1407 1985,1373 1973,1359 1961,1329 1907,1267 1901,1251 1885,1231 1823,1177 1805,1175",
        "1953,1619 1951,1631 1949,1623",
        "1957,1607 1959,1615 1955,1621 1953,1611",
        "1961,1595 1963,1603 1959,1609 1957,1599",
        "1813,1215 1823,1217 1825,1225",
        "1823,1065 1907,1141 1961,1201 2013,1279 2043,1353 2027,1301 2023,1301 2023,1293 2003,1253 1995,1247 1991,1233 1971,1211 1971,1199 1963,1197 1887,1107 1867,1095 1845,1073 1843,1065"
    ]),
    asukaInk(195.0, 92.0, 43.0, 3, [
        "1847,1417 1831,1503 1821,1533 1825,1537 1831,1531 1827,1549 1851,1457 1855,1421 1851,1427",
        "1835,1499 1839,1503 1837,1515 1833,1513",
        "1849,1427 1851,1439 1847,1441",
        "1841,1283 1843,1307 1847,1311",
        "1881,1065 1943,1159 1957,1155 1961,1171 1963,1165 1951,1121 1929,1065",
        "1797,1065 1797,1131 1903,1223 1953,1283 1989,1347 2025,1447 2033,1491 2033,1549 2045,1519 2045,1505 2049,1503 2053,1423 2041,1361 2037,1359 2035,1341 2021,1305 1987,1243 1941,1183 1937,1185 1931,1179 1933,1175 1913,1155 1909,1157 1911,1151 1895,1135 1891,1137 1877,1119 1873,1121 1869,1117 1873,1115 1863,1111 1817,1065"
    ]),
    asukaInk(56.0, 0.0, 0.0, 3, [
        "1967,1487 1967,1567 1959,1595 1963,1601 1955,1609 1959,1613 1953,1615 1953,1625 1943,1639 1941,1651 1931,1659 1919,1681 1885,1711 1889,1715 1891,1709 1901,1711 1901,1703 1923,1681 1959,1615 1969,1553",
        "2009,1479 2015,1519 2013,1565 1997,1619 1975,1657 1961,1671 1907,1705 1933,1695 1937,1689 1941,1691 1979,1657 2011,1601 2023,1589 2021,1585 2027,1583 2025,1575 2021,1587 2015,1593 2011,1591 2017,1517",
        "1807,1279 1819,1307 1819,1343 1809,1391 1819,1355 1821,1309",
        "1797,1201 1803,1211 1821,1223 1837,1255 1831,1231 1875,1259 1929,1313 1961,1357 1987,1407 1963,1355 1931,1311 1881,1261 1839,1227",
        "1825,1065 1939,1171 1985,1231 1971,1211 1971,1197 1969,1209 1931,1161"
    ]),
    asukaInk(167.0, 46.0, 40.0, 3, [
        "1875,1273 1873,1279 1889,1291 1897,1311 1905,1313 1909,1327 1905,1307 1897,1305 1891,1287"
    ]),
    asukaInk(198.0, 107.0, 89.0, 3, [
        "1809,1299 1811,1337 1813,1309",
        "1829,1251 1839,1283 1845,1333 1845,1417 1837,1475 1821,1533 1823,1555 1839,1517 1839,1501 1843,1501 1847,1491 1847,1463 1855,1443 1851,1319 1843,1283",
        "1931,1145 1937,1151 1935,1159 1967,1195 1959,1147 1939,1153",
        "1965,1183 1965,1195 1961,1189",
        "1805,1065 1825,1077 1863,1117 1907,1151 1909,1159 1917,1163 1963,1221 1973,1227 1975,1237 2023,1315 2035,1343 2037,1367 2043,1375 2051,1445 2049,1487 2041,1509 2033,1495 2033,1545 2025,1567 2035,1551 2051,1501 2055,1431 2043,1363 2023,1307 1971,1219 1929,1167 1819,1065"
    ]),
    asukaInk(118.0, 40.0, 27.0, 3, [
        "1825,1239 1819,1245 1807,1243 1809,1275 1825,1309 1825,1339 1811,1393 1821,1517 1841,1425 1837,1337 1829,1309 1835,1283 1831,1267 1827,1271 1829,1255 1835,1259",
        "1799,1143 1799,1197 1841,1223 1935,1311 1969,1359 1997,1419 1997,1433 1971,1379 1923,1313 1919,1315 1955,1409 1969,1471 1973,1549 1967,1603 1959,1621 1963,1641 1957,1649 1967,1645 1969,1653 1983,1637 2007,1577 2011,1501 2005,1477 2009,1473 2021,1521 2017,1583 2031,1563 2023,1567 2031,1527 2023,1497 2025,1477 2019,1477 2017,1439 2015,1445 2005,1399 2003,1405 1977,1337 1975,1341 1953,1303 1911,1253 1905,1233 1853,1181 1811,1157",
        "1835,1065 1967,1199 1899,1125 1907,1121 1863,1077 1859,1065"
    ]),
    asukaInk(115.0, 3.0, 7.0, 3, [
        "1797,1253 1803,1345 1805,1299 1803,1313"
    ]),
    asukaInk(104.0, 39.0, 32.0, 3, [
        "2021,1543 2013,1591 2021,1583 2015,1583 2025,1557",
        "2005,1483 1999,1487 2007,1503 2001,1529 2005,1543 1985,1613 1975,1627 1969,1625 1973,1599 1969,1555 1969,1593 1965,1591 1957,1625 1907,1703 1961,1669 1999,1611 2013,1535 2011,1495 2009,1501",
        "1969,1477 1973,1545 1975,1485",
        "1963,1435 1965,1457 1971,1447",
        "1809,1393 1813,1451 1819,1439 1815,1395",
        "1945,1327 1971,1369 1957,1335",
        "1899,1287 1909,1295 1905,1301 1907,1297 1935,1349 1955,1415 1961,1409 1951,1391 1961,1383 1971,1393 1973,1413 1989,1425 1981,1403 1987,1397 1983,1401 1951,1345",
        "1797,1205 1803,1251 1817,1291 1813,1253 1821,1241 1825,1249 1825,1237 1835,1253 1819,1223",
        "1797,1187 1797,1199 1879,1255 1941,1321 1885,1251"
    ]),
    asukaInk(120.0, 9.0, 0.0, 3, [
        "1835,1291 1831,1309 1839,1337 1841,1421 1841,1333",
        "1855,1181 1907,1233 1913,1253 1955,1303 1975,1339 1979,1335 2003,1389 2003,1403 2007,1399 2015,1443 2019,1439 2031,1525 2019,1439 1979,1333 1927,1255",
        "1797,1135 1797,1143 1803,1141 1811,1155 1829,1161 1851,1179",
        "1861,1065 1865,1077 1895,1103 1921,1137 1879,1067"
    ]),
    asukaInk(133.0, 41.0, 10.0, 3, [
        "1835,1291 1831,1309 1839,1337 1841,1421 1843,1333",
        "1797,1133 1797,1143 1803,1141 1811,1155 1853,1179 1907,1233 1913,1253 1955,1303 1975,1339 1979,1335 2003,1389 2003,1403 2007,1399 2015,1443 2019,1439 2031,1525 2029,1475 2015,1419 1963,1301 1901,1223",
        "1861,1065 1865,1077 1895,1103 1909,1127 1935,1151 1879,1065"
    ]),
    asukaInk(81.0, 8.0, 6.0, 3, [
        "2007,1585 2001,1609 1969,1661 1917,1697 1923,1699 1923,1693 1959,1675 1969,1661 1963,1673 1983,1651 1985,1637 1991,1639 1997,1629 1991,1637 1989,1629",
        "2035,1557 2013,1591 2013,1603 2035,1567",
        "2009,1475 2013,1587 2013,1525 2017,1525 2017,1557 2019,1521",
        "1957,1437 1965,1505 1969,1501 1969,1567 1971,1509",
        "1973,1373 1969,1375 1997,1431",
        "1897,1289 1917,1323 1945,1397 1927,1339",
        "1847,1233 1865,1249 1855,1247 1923,1301 1929,1315 1913,1299 1967,1371 1971,1369 1963,1355 1961,1359 1951,1345 1959,1349 1931,1309",
        "1975,1221 2007,1269 1991,1233",
        "1797,1219 1803,1311 1805,1285 1819,1299 1815,1301 1817,1365 1813,1363 1809,1395 1823,1339 1823,1309 1807,1275",
        "1831,1065 1853,1093 1855,1089 1869,1107 1879,1109 1891,1121 1879,1115 1957,1189"
    ]),
    asukaInk(188.0, 90.0, 51.0, 3, [
        "1847,1417 1821,1533 1825,1537 1831,1531 1827,1549 1851,1457 1853,1427",
        "1977,1323 2005,1387 2003,1371",
        "1797,1127 1903,1223 1963,1299 1955,1279 1905,1221 1901,1209 1851,1163 1835,1159 1827,1147",
        "1913,1115 1943,1159 1957,1155 1959,1161 1955,1137 1945,1143 1931,1139",
        "1881,1065 1909,1109 1907,1097",
        "1801,1065 1841,1095 1847,1109 1853,1109 1919,1175 1969,1235 2015,1303 2027,1339 2035,1347 2037,1389 2043,1399 2047,1455 2041,1477 2031,1467 2015,1403 2007,1393 2025,1447 2033,1515 2039,1525 2051,1485 2045,1379 2033,1335 2009,1281 1943,1187 1913,1155 1909,1157 1907,1147 1813,1065"
    ]),
    asukaInk(198.0, 91.0, 36.0, 3, [
        "1929,1229 1963,1271 2011,1375 2027,1393 2025,1353 2013,1323 1985,1279 1971,1267 1967,1251 1951,1251 1949,1239",
        "1797,1067 1797,1115 1837,1141 1839,1137 1851,1143 1845,1117",
        "1897,1065 1937,1127 1941,1119 1933,1099 1915,1081 1913,1065"
    ]),
    asukaInk(174.0, 85.0, 61.0, 3, [
        "1829,1251 1839,1273 1845,1333 1841,1449 1845,1417 1855,1425 1855,1355 1853,1359 1851,1319 1849,1335 1849,1315 1841,1307 1839,1283 1843,1283",
        "1937,1155 1935,1159 1967,1195 1957,1157 1943,1161"
    ]),
    asukaInk(87.0, 4.0, 2.0, 3, [
        "1911,1315 1939,1373 1927,1339 1917,1329 1919,1321"
    ]),
    asukaInk(121.0, 36.0, 15.0, 3, [
        "1827,1265 1823,1291 1829,1345 1823,1399 1829,1407 1831,1437 1817,1483 1821,1517 1841,1425 1837,1337 1829,1309 1835,1283",
        "1799,1143 1797,1165 1805,1173 1823,1175 1885,1229 1909,1267 1967,1335 2001,1407 2009,1469 2023,1491 2029,1545 2031,1527 2023,1497 2025,1477 2019,1477 2017,1439 2015,1445 2005,1399 2003,1405 1977,1337 1975,1341 1953,1303 1911,1253 1905,1233 1885,1217 1885,1211",
        "1845,1065 1865,1091 1879,1097 1907,1125 1893,1103 1863,1077 1859,1065"
    ]),
    asukaInk(173.0, 95.0, 83.0, 3, [
        "1961,1167 1957,1177 1949,1175 1967,1195"
    ]),
    asukaInk(115.0, 43.0, 33.0, 3, [
        "2005,1483 1999,1487 2007,1503 2001,1529 2005,1543 1981,1621 1971,1627 1969,1577 1959,1621 1963,1641 1957,1651 1965,1645 1969,1653 1977,1647 1997,1601 1999,1605 2001,1587 2003,1593 2011,1537",
        "1963,1435 1965,1457 1971,1447",
        "1923,1313 1919,1317 1943,1369 1955,1415 1961,1409 1951,1391 1961,1383 1971,1393 1973,1413 1989,1425 1965,1371",
        "1807,1243 1809,1273 1817,1291 1813,1281 1817,1245",
        "1797,1187 1799,1197 1841,1223 1897,1271 1941,1321 1885,1251"
    ]),
    asukaInk(163.0, 60.0, 60.0, 3, [
        "1809,1297 1805,1367 1805,1349 1811,1361"
    ]),
    asukaInk(182.0, 87.0, 58.0, 3, [
        "1847,1417 1821,1533 1825,1537 1831,1531 1827,1549 1851,1457 1853,1427",
        "2037,1359 2051,1445 2049,1487 2041,1509 2033,1495 2033,1515 2039,1525 2049,1503 2051,1431 2045,1379",
        "1973,1233 2013,1295 2035,1349 2009,1281",
        "1931,1145 1943,1159 1961,1157 1959,1149 1939,1153",
        "1805,1065 1905,1149 1967,1223 1943,1187 1913,1155 1909,1157 1907,1147 1813,1065"
    ]),
    asukaInk(107.0, 46.0, 46.0, 3, [
        "1939,1663 1907,1703 1943,1677 1933,1679",
        "1797,1207 1803,1233 1807,1221 1817,1227"
    ]),
    asukaInk(105.0, 31.0, 16.0, 3, [
        "1817,1403 1821,1441 1815,1449 1815,1469 1829,1419",
        "1821,1243 1815,1253 1817,1267 1827,1263"
    ]),
    asukaInk(195.0, 95.0, 37.0, 3, [
        "1929,1229 1943,1249 1949,1239"
    ]),
]

private let asukaPilot = [
    asukaInk(146.0, 63.0, 51.0, 0, [
        "1681,683 1721,727 1727,727 1745,747 1761,755",
        "1707,109 1697,109 1695,105 1685,105 1683,101 1665,101 1663,97 1609,97 1607,101 1593,101 1591,105 1581,105 1579,109 1573,109 1571,113 1565,113 1563,117 1549,121 1543,129 1537,129 1523,145 1517,145 1515,143 1515,81 1511,79 1511,57 1507,55 1507,41 1503,39 1499,25 1487,13 1481,13 1479,9 1473,9 1471,5 1453,5 1451,1 1429,1 1427,5 1405,5 1403,9 1393,9 1391,13 1369,17 1367,21 1361,21 1359,25 1353,25 1351,29 1345,29 1343,33 1329,37 1323,45 1317,45 1315,49 1309,49 1307,45 1301,45 1299,41 1289,41 1287,37 1277,37 1275,33 1265,33 1263,29 1253,29 1251,25 1237,25 1235,21 1221,21 1219,17 1193,17 1191,13 1109,13 1107,17 1089,17 1087,21 1073,21 1071,25 1057,25 1055,29 1049,29 1047,33 1037,33 1035,37 1029,37 1027,41 1021,41 1019,45 1005,45 1003,41 953,41 951,45 933,45 931,49 909,53 907,57 893,61 887,69 881,69 875,77 869,77 825,121 825,127 807,145 713,145 711,149 689,149 687,153 669,153 667,157 657,157 655,161 645,161 643,165 637,165 625,177 625,183 621,185 621,195 617,197 617,243 621,245 621,263 625,265 625,279 629,281 629,295 633,297 633,303 625,305 623,301 605,301 603,297 545,297 543,301 521,305 519,309 513,309 511,313 505,313 503,317 489,321 481,329 483,331 485,327 507,327 509,323 527,323 529,327 555,327 557,331 571,331 573,335 587,335 589,339 599,339 601,343 611,343 613,347 625,349 625,355 619,361 613,361 607,369 601,369 565,405 565,411 553,421 549,435 541,441 541,447 537,449 537,455 533,457 533,467 529,469 529,479 525,481 525,491 521,493 521,507 517,511 523,511 541,491 547,491 557,479 563,479 573,467 587,463 593,455 599,455 601,451 607,451 609,447 615,447 617,443 623,443 625,439 633,441 633,447 629,449 629,455 625,457 625,467 621,469 621,475 617,477 613,499 609,501 609,515 605,517 605,527 601,529 601,543 597,545 597,563 593,565 593,587 589,589 589,683 593,685 593,699 599,699 599,685 603,683 603,673 607,671 607,657 611,655 611,649 615,647 615,637 619,635 619,629 623,627 623,617 627,615 627,609 631,607 631,601 635,599 635,593 639,591 643,577 651,571 651,565 655,563 657,571 661,573 661,607 665,609 665,639 669,641 669,667 673,669 673,687 677,689 677,703 681,705 681,715 685,717 685,727 689,729 689,735 685,737 685,747 681,749 681,759 677,761 677,767 673,769 673,779 669,781 669,787 665,789 661,803 653,809 649,823 637,833 637,839 621,853 621,859 617,861 617,899 475,999 483,999 485,995 491,995 493,991 503,991 505,987 511,987 513,983 527,979 533,971 539,971 541,967 555,963 561,955 569,957 521,1005 521,1011 505,1025 505,1031 493,1041 493,1047 481,1057 481,1063 463,1081 449,1085 443,1093 429,1097 423,1105 417,1105 411,1113 397,1117 391,1125 377,1129 371,1137 365,1137 359,1145 345,1149 339,1157 325,1161 319,1169 313,1169 307,1177 293,1181 287,1189 273,1193 267,1201 261,1201 255,1209 241,1213 235,1221 229,1221 223,1229 217,1229 211,1237 205,1237 199,1245 193,1245 187,1253 181,1253 175,1261 169,1261 163,1269 157,1269 151,1277 145,1277 139,1285 133,1285 123,1297 117,1297 111,1305 105,1305 99,1313 93,1313 87,1321 81,1321 75,1329 69,1329 63,1337 57,1337 51,1345 45,1345 39,1353 33,1353 27,1361 21,1361 13,1369 13,1375 5,1381 5,1411 9,1413 9,1427 13,1429 13,1435 17,1437 17,1447 21,1449 21,1455 25,1457 25,1463 29,1465 29,1471 33,1473 33,1479 37,1481 37,1487 41,1489 45,1503 53,1509 53,1515 57,1517 57,1523 61,1525 61,1531 65,1533 65,1543 69,1545 69,1551 73,1553 73,1559 77,1561 77,1571 81,1573 81,1583 85,1585 85,1599 81,1601 81,1635 77,1637 77,1699 81,1701 81,1731 85,1733 85,1751 89,1753 89,1763 93,1765 97,1787 101,1789 101,1795 105,1797 105,1803 109,1805 109,1811 113,1813 117,1827 125,1833 125,1839 165,1879 171,1879 177,1887 183,1887 175,1879 175,1873 167,1867 167,1861 159,1855 159,1849 155,1847 155,1841 151,1839 151,1833 147,1831 147,1821 143,1819 143,1809 139,1807 139,1793 135,1791 135,1773 131,1771 131,1705 135,1703 135,1681 139,1679 139,1673 143,1671 153,1681 153,1687 165,1697 165,1703 173,1709 173,1715 185,1725 185,1731 197,1741 197,1747 209,1757 209,1763 221,1773 221,1779 229,1785 229,1791 241,1801 241,1807 253,1817 253,1823 265,1833 265,1839 277,1849 277,1855 285,1861 285,1867 297,1877 297,1883 309,1893 309,1899 321,1909 305,1925 305,1931 301,1933 301,1939 297,1941 297,1971 301,1973 301,1983 305,1985 305,1995 309,1997 313,2011 321,2019 327,2019 329,2023 355,2023 357,2019 367,2019 369,2015 375,2015 377,2011 381,2013 381,2019 377,2021 377,2031 373,2033 373,2039 369,2041 369,2047 365,2049 365,2059 359,2065 325,2065 321,2069 321,2075 317,2077 317,2083 313,2085 309,2099 301,2105 301,2111 297,2113 297,2119 293,2121 293,2127 289,2129 289,2135 285,2137 283,2145 279,2143 279,2133 275,2131 275,2105 271,2103 271,2093 249,2089 249,2095 245,2097 245,2107 241,2109 241,2123 237,2125 237,2139 233,2141 233,2155 229,2157 229,2167 225,2169 225,2183 221,2185 221,2195 229,2201 229,2207 237,2213 237,2219 245,2225 245,2231 253,2237 253,2243 261,2251 267,2251 269,2255 287,2255 289,2259 307,2259 309,2263 327,2263 329,2267 339,2267 343,2263 343,2257 351,2251 355,2237 361,2231 365,2233 365,2239 361,2241 361,2251 357,2253 357,2267 353,2269 353,2287 349,2289 349,2323 345,2325 345,2355 349,2357 349,2367 1491,2367 1495,2363 1495,2345 1499,2343 1499,2325 1503,2323 1503,2309 1507,2307 1507,2289 1511,2287 1511,2273 1515,2271 1515,2253 1519,2251 1519,2229 1523,2227 1523,2205 1527,2203 1527,2173 1531,2171 1531,2109 1535,2107 1535,2073 1539,2071 1539,2049 1543,2047 1543,2025 1547,2023 1547,2005 1551,2003 1551,1981 1555,1979 1555,1961 1559,1959 1559,1941 1563,1939 1563,1921 1567,1919 1567,1901 1571,1899 1571,1889 1573,1887 1599,1887 1599,1881 1603,1879 1603,1865 1607,1863 1607,1853 1611,1851 1611,1837 1615,1835 1615,1821 1619,1819 1619,1809 1623,1807 1627,1793 1635,1787 1635,1781 1639,1779 1639,1773 1643,1771 1647,1757 1655,1751 1655,1745 1659,1743 1659,1737 1663,1735 1667,1721 1675,1715 1675,1709 1679,1707 1679,1701 1683,1699 1683,1693 1687,1691 1691,1677 1699,1671 1699,1665 1703,1663 1703,1657 1707,1655 1707,1649 1711,1647 1711,1641 1715,1639 1715,1633 1719,1631 1723,1617 1731,1611 1731,1605 1735,1603 1735,1597 1739,1595 1739,1589 1743,1587 1743,1581 1747,1579 1747,1573 1751,1571 1751,1565 1755,1563 1755,1553 1759,1551 1765,1535 1769,1537 1769,1547 1765,1549 1765,1559 1761,1561 1761,1571 1757,1573 1753,1595 1749,1597 1749,1603 1745,1605 1745,1615 1741,1617 1741,1623 1737,1625 1737,1631 1733,1633 1733,1639 1729,1641 1729,1647 1725,1649 1725,1655 1721,1657 1717,1671 1709,1677 1709,1683 1705,1685 1701,1699 1693,1705 1693,1711 1685,1717 1685,1723 1673,1733 1673,1739 1669,1743 1673,1739 1679,1739 1689,1727 1695,1727 1713,1707 1719,1707 1755,1671 1755,1665 1771,1651 1771,1645 1783,1635 1783,1629 1791,1623 1791,1617 1799,1611 1799,1605 1803,1603 1803,1597 1807,1595 1807,1589 1811,1587 1811,1581 1815,1579 1815,1573 1819,1571 1819,1565 1823,1563 1795,1281 1795,1065 1797,1063 1927,1063 1927,1057 1923,1055 1923,1045 1919,1043 1919,1037 1915,1035 1911,1021 1903,1015 1903,1009 1899,1007 1895,993 1887,987 1887,981 1879,975 1879,969 1871,963 1871,957 1863,951 1863,945 1855,939 1855,933 1843,923 1843,917 1835,911 1835,905 1819,891 1819,885 1807,875 1807,869 1791,855 1791,849 1779,839 1779,833 1763,819 1763,813 1747,799 1747,793 1735,783 1735,777 1727,771 1727,765 1715,755 1715,749 1707,743 1707,737 1699,731 1699,725 1691,719 1691,713 1683,707 1683,701 1675,695 1675,689 1671,687 1671,681 1667,679 1669,671 1665,673 1649,653 1635,651 1635,413 1637,411 1687,411 1687,405 1683,403 1683,393 1679,391 1679,381 1675,379 1675,369 1671,367 1671,357 1667,355 1667,349 1663,347 1663,337 1659,335 1659,329 1663,327 1669,333 1669,339 1681,349 1681,355 1689,361 1689,367 1697,373 1697,379 1701,381 1705,395 1713,401 1713,407 1717,411 1735,411 1735,397 1731,395 1727,373 1723,371 1723,365 1719,363 1719,353 1715,351 1715,345 1711,343 1711,337 1707,335 1707,329 1703,327 1703,321 1699,319 1695,305 1683,295 1683,289 1671,279 1671,273 1643,245 1637,245 1627,233 1621,233 1615,225 1609,225 1607,221 1627,219 1629,223 1647,223 1649,227 1659,227 1661,231 1675,231 1677,235 1683,235 1685,239 1695,239 1697,243 1703,243 1705,247 1711,247 1713,251 1719,251 1721,255 1735,259 1741,267 1747,267 1753,275 1759,275 1769,287 1771,285 1763,279 1763,273 1743,255 1743,249 1731,237 1725,237 1707,217 1701,217 1695,209 1689,209 1683,201 1677,201 1675,197 1669,197 1667,193 1657,193 1655,189 1649,189 1647,185 1633,185 1631,181 1609,181 1607,177 1589,177 1587,181 1565,181 1563,185 1553,185 1551,181 1577,155 1583,155 1593,143 1599,143 1605,135 1619,131 1625,123 1635,123 1637,119 1643,119 1645,115 1659,115 1661,111 1707,111",
        "1395,1891 1401,1897 1401,1907 1397,1909 1389,1955 1373,1993 1373,2007 1361,2033 1361,2047 1353,2061 1353,2075 1349,2077 1349,2091 1341,2109 1341,2127 1337,2129 1333,2223 1329,2225 1329,2331 1325,2333 1325,2351 1313,2357 1303,2343 1299,2317 1291,2303 1291,2285 1287,2283 1283,2245 1279,2243 1279,2217 1275,2215 1271,2137 1267,2135 1267,2065 1263,2063 1263,1981 1271,1961 1283,1951 1285,1943",
        "643,1343 649,1349 649,1359 637,1377 637,1387 621,1425 621,1439 613,1457 613,1479 609,1481 609,1579 613,1581 621,1623 649,1671 673,1695 691,1703 729,1743 735,1743 757,1765 761,1815 749,1829 749,1835 711,1873 705,1873 691,1889 685,1889 671,1905 665,1905 651,1921 645,1921 631,1937 625,1937 567,1993 561,1993 535,1959 535,1953 547,1939 551,1917 547,1915 547,1901 531,1873 523,1867 523,1861 465,1857 451,1835 451,1825 423,1767 423,1757 415,1747 415,1737 407,1727 399,1697 387,1679 387,1669 379,1659 379,1649 371,1639 363,1609 351,1591 351,1581 343,1571 343,1561 335,1551 327,1521 315,1503 307,1433 321,1423 363,1411 373,1403 383,1403 393,1395 403,1395 453,1371 465,1377 433,1445 433,1455 421,1481 421,1495 417,1497 413,1539 409,1541 409,1631 413,1633 413,1651 437,1707 455,1723 439,1683 439,1617 443,1615 443,1597 447,1595 455,1561 479,1513 487,1507 495,1489 511,1475 511,1469 577,1399 583,1399 637,1343"
    ]),
    asukaInk(36.0, 18.0, 24.0, 0, [
        "687,2287 697,2317 713,2337 705,2309",
        "1165,2239 1073,2339 1053,2367 1143,2269",
        "241,2109 233,2153 241,2133 239,2125 243,2123",
        "457,2105 437,2123 375,2217 363,2245 361,2241 363,2247 357,2253 353,2287 349,2289 349,2323 345,2325 349,2367 381,2367 379,2269 387,2227 419,2169 433,2155 435,2141",
        "439,1999 417,2011 409,2007 377,2007 381,2019 365,2049 365,2059 359,2065 325,2065 283,2145 275,2131 271,2093 249,2089 253,2113 245,2165 233,2187 225,2191 221,2185 221,2195 261,2251 287,2255 289,2259 307,2259 309,2263 327,2263 329,2267 343,2263 339,2255 335,2259 333,2255 293,2247 293,2239 323,2233 337,2215 371,2091 399,2053 407,2021 421,2009 437,2005",
        "297,1949 297,1971 299,1959 303,1971 301,1983 303,1977 325,2017 321,2019 331,2017 333,2021 329,2023 333,2023 321,2007 325,2001 331,2003 337,2017 337,2013 347,2011 339,2011 329,1999 321,1967 319,1981 323,1991 317,1993 319,1987 313,1979 311,1983 307,1979",
        "321,1993 327,1995 323,2003 317,1997",
        "545,1929 529,1947 527,1957 533,1959 533,1953 543,1947 539,1937 543,1933 547,1939",
        "321,1923 311,1931 303,1949 317,1935",
        "1063,1919 1035,1941 1033,1955 1029,1947 1031,1965 1027,1961 1019,1979 1021,1965 1017,1965 1019,1953 1015,1953 1005,1981 1007,1987 1001,1991 993,2019 979,2029 967,2027 975,2033 967,2037 967,2045 959,2051 949,2051 961,2059 961,2073 949,2099 939,2169 929,2205 925,2207 925,2225 911,2267 907,2295 901,2303 891,2355 901,2355 907,2343 909,2353 919,2317 923,2315 933,2261 955,2201 957,2165 975,2087 983,2077 991,2077 987,2079 987,2073 1021,2069 1011,2065 1009,2061 1013,2059 995,2055 1013,2037 1009,2033 1013,2017 1003,2023 999,2011 1013,1989 1021,1997 1041,1947",
        "917,2263 927,2261 925,2267",
        "931,2255 929,2269 927,2257",
        "927,2243 931,2245 929,2253 925,2251",
        "957,2117 959,2131 959,2125 963,2125 963,2139 959,2137 961,2151 955,2171 945,2173 941,2181 941,2159 945,2159 945,2167 949,2137 947,2123 953,2125",
        "963,2075 971,2073 973,2079 967,2081",
        "1025,1967 1027,1977 1021,1987 1019,1979",
        "1149,1889 1171,1883 1185,1887 1181,1881 1215,1843 1187,1867 1177,1867 1135,1839 1163,1867 1159,1873 1167,1873",
        "915,1789 923,1819 917,1831 937,1835 999,1891 951,1839 959,1819 991,1807 939,1813",
        "795,1749 783,1763 785,1773 779,1791 785,1793 783,1805 791,1805 787,1815 797,1815 795,1823 821,1847 851,1853 861,1845 867,1829 857,1773 821,1751",
        "821,1803 825,1817 819,1811",
        "1171,1713 1179,1731 1209,1761 1223,1761 1239,1773 1235,1775 1245,1775 1245,1781 1251,1781 1247,1787 1251,1797 1227,1833 1269,1793 1271,1797 1291,1793 1317,1799 1363,1797 1293,1791 1237,1759 1229,1763",
        "1005,1693 989,1695 951,1713 947,1709 953,1707 903,1719 831,1717 849,1719 839,1721 867,1721 869,1725 859,1729 889,1741 905,1765 905,1741 923,1737 915,1733 917,1729 965,1715",
        "83,1681 81,1721 83,1715 87,1727 85,1751 87,1741 91,1749 89,1763 91,1759 95,1763 93,1775 95,1771 99,1773 103,1793 119,1821 117,1827 119,1823 125,1839 127,1835 161,1875 169,1875 165,1879 181,1887 167,1861 157,1855 159,1849 153,1847 161,1859 155,1865 135,1845 105,1793 83,1709",
        "1689,1661 1685,1671 1677,1675 1625,1671 1621,1677 1655,1681 1661,1691 1671,1681 1673,1705 1683,1687",
        "115,1609 143,1655 145,1675 151,1673 169,1691",
        "723,1595 727,1615 743,1641 743,1665 759,1759 757,1787 761,1753 755,1693 749,1681 753,1673 747,1669 743,1647 753,1651 755,1659 775,1681 809,1705 815,1705 815,1709 823,1707 787,1687 753,1653 737,1631",
        "1777,1589 1749,1649 1689,1717 1707,1707 1739,1673 1763,1631",
        "75,1533 79,1551 101,1581",
        "1401,1495 1381,1507 1351,1535",
        "1167,1465 1177,1465 1185,1473 1183,1485 1173,1491 1191,1497 1197,1477 1193,1463 1183,1467",
        "1121,1447 1103,1453 1111,1457 1111,1467 1087,1495 1081,1485 1079,1465 1075,1509 1079,1515 1091,1517 1089,1507 1097,1491 1109,1481 1109,1513 1105,1519 1095,1519 1115,1515 1117,1521 1129,1455 1119,1451",
        "1805,1397 1791,1409 1787,1427 1801,1413",
        "677,1391 663,1427 655,1471 653,1555 661,1605 681,1671 707,1705 689,1681 659,1585 659,1469",
        "1733,1345 1719,1345 1707,1353 1695,1369 1687,1391 1687,1429 1693,1441 1715,1461 1715,1457 1735,1451 1751,1435 1761,1403 1755,1363",
        "1747,1373 1751,1375 1749,1385 1745,1381",
        "1609,1323 1575,1325 1555,1333 1545,1413 1529,1457 1527,1453 1521,1459 1513,1447 1509,1455 1501,1445 1499,1431 1505,1489 1503,1531 1507,1539 1507,1583 1503,1591 1509,1625 1503,1663 1483,1707 1441,1757 1393,1787 1371,1791 1391,1789 1395,1799 1361,1857 1345,1873 1339,1871 1341,1861 1337,1863 1319,1851 1293,1851 1249,1867 1227,1899 1225,1923 1231,1933 1221,1937 1245,1941 1269,1935 1285,1939 1295,1931 1303,1935 1299,1933 1319,1927 1315,1925 1333,1909 1393,1819 1403,1821 1403,1849 1397,1881 1391,1889 1401,1897 1401,1907 1393,1925 1393,1941 1389,1941 1389,1961 1391,1945 1395,1945 1397,2041 1383,2059 1383,2067 1341,2143 1337,2129 1339,2145 1347,2151 1351,2255 1367,2367 1491,2367 1495,2363 1495,2345 1499,2343 1499,2325 1507,2307 1507,2289 1511,2287 1519,2229 1523,2227 1523,2205 1527,2203 1535,2073 1539,2071 1539,2049 1543,2047 1543,2025 1547,2023 1547,2005 1551,2003 1551,1981 1555,1979 1567,1901 1573,1887 1599,1887 1595,1877 1601,1849 1595,1861 1589,1863 1591,1839 1591,1851 1581,1873 1561,1875 1567,1675 1559,1547 1627,1471 1633,1457 1625,1375 1621,1371 1617,1337",
        "1297,1927 1285,1939 1279,1935",
        "769,1159 759,1163 753,1153 719,1129 701,1129 633,1153 611,1175 565,1249 549,1259 525,1263 345,1273 259,1287 251,1275 251,1255 243,1247 241,1231 229,1221 229,1225 217,1229 139,1285 133,1285 117,1309 99,1359 91,1369 73,1427 71,1451 77,1489 91,1509 129,1537 153,1545 203,1573 243,1619 299,1703 347,1753 357,1757 411,1753 413,1741 391,1691 383,1661 377,1655 379,1649 373,1647 375,1641 363,1619 363,1609 351,1591 351,1581 343,1571 343,1561 335,1551 327,1521 315,1503 307,1433 321,1423 363,1411 373,1403 383,1403 393,1395 403,1395 453,1371 465,1377 519,1351 533,1351 581,1321 597,1317 597,1313 659,1285 659,1281 679,1273 683,1277 695,1273 717,1291 731,1313 735,1329 733,1385 739,1427 715,1497 713,1551 717,1571 717,1509 729,1483 741,1469 733,1469 737,1463 733,1457 747,1415 753,1413 755,1397 775,1357 769,1349 773,1325 753,1367 739,1347 739,1327 749,1299 749,1263 755,1247 755,1205",
        "1347,1063 1339,1059 1285,1097 1277,1109 1277,1127 1293,1129 1341,1099",
        "617,1035 601,1027 589,1027 567,1035 553,1049 541,1075 541,1101 551,1117 561,1123 583,1123 613,1101 625,1073 625,1049",
        "1759,979 1801,1041 1827,1063 1783,1015",
        "1475,973 1499,1005 1497,1013 1507,1011",
        "1525,935 1545,981 1565,1009",
        "1085,827 1085,843 1081,857 1089,867 1105,879 1105,873 1091,855 1089,831",
        "785,827 759,881 779,849",
        "705,789 675,855 689,833",
        "929,777 931,781 933,779",
        "991,771 975,777 951,781 951,785 971,783",
        "1301,719 1277,725 1261,723 1257,725 1259,727 1291,727 1301,723",
        "907,707 891,723 889,731",
        "1327,705 1317,715 1327,711",
        "1193,647 1185,653 1181,661 1191,653",
        "589,643 589,677 591,671 597,685 601,675 603,683 605,647 597,667 593,643",
        "1539,501 1551,567 1549,531",
        "1545,479 1551,523 1571,581 1591,663 1599,673 1609,709 1629,749 1597,671 1595,651 1577,605",
        "831,509 831,553 833,555 835,595 831,599 831,617 821,651 821,679 815,693 811,727 813,729 811,733 813,745 811,773 815,785 813,791 815,803 819,807 817,813 823,823 819,827 781,787 779,779 771,771 747,721 747,715 739,697 739,685 733,673 731,701 735,729 735,759 741,781 739,797 743,801 737,803 733,795 725,789 727,787 723,785 701,753 689,721 691,717 687,707 681,701 679,691 677,703 679,695 683,703 681,715 683,713 685,715 685,727 687,725 707,767 733,807 737,809 737,813 749,827 751,827 751,819 747,813 745,801 745,773 743,771 745,765 741,763 743,755 741,747 743,745 747,749 749,743 757,759 773,779 771,781 789,799 791,805 797,809 807,823 835,847 837,845 839,847 837,839 845,831 863,847 861,851 863,857 865,849 879,855 887,865 889,863 897,873 895,875 899,877 907,895 911,897 911,903 921,915 917,921 861,923 845,917 847,915 845,911 851,903 849,901 851,895 833,915 827,913 819,915 813,911 807,913 785,905 781,907 747,905 745,901 757,885 735,905 711,905 691,911 691,913 739,911 741,909 791,911 817,919 841,921 845,925 855,923 877,935 875,937 877,941 885,945 881,949 879,945 877,947 879,953 859,971 849,985 837,1009 825,1023 815,1047 823,1037 833,1013 845,995 867,975 867,971 875,965 873,963 887,949 891,949 907,931 919,927 933,929 949,943 949,947 957,953 959,961 963,963 933,1005 913,1047 917,1039 923,1035 921,1033 927,1027 925,1025 931,1021 935,1011 939,1009 941,1011 909,1071 897,1097 893,1093 895,1091 891,1099 887,1095 887,1101 893,1111 889,1117 887,1109 885,1115 889,1117 889,1131 885,1153 879,1165 875,1199 895,1207 901,1213 905,1213 911,1221 923,1225 955,1247 977,1257 983,1263 1009,1277 1013,1277 1015,1281 1035,1289 1053,1307 1069,1333 1075,1337 1077,1349 1119,1411 1129,1417 1135,1425 1159,1425 1167,1417 1177,1413 1221,1377 1249,1349 1255,1337 1261,1337 1259,1335 1261,1333 1267,1333 1269,1329 1275,1329 1277,1325 1285,1325 1287,1321 1301,1321 1305,1317 1359,1309 1365,1305 1393,1301 1399,1297 1411,1297 1427,1293 1431,1289 1445,1287 1457,1289 1463,1237 1463,1181 1459,1159 1443,1161 1433,1165 1431,1169 1425,1169 1383,1185 1367,1187 1363,1191 1351,1193 1339,1191 1329,1199 1305,1209 1297,1209 1279,1217 1269,1217 1265,1221 1245,1225 1235,1233 1215,1265 1207,1271 1203,1281 1181,1303 1173,1307 1157,1305 1155,1309 1149,1289 1147,1291 1145,1287 1145,1295 1143,1297 1141,1295 1139,1275 1129,1265 1133,1263 1121,1243 1117,1241 1119,1235 1115,1227 1109,1225 1109,1219 1105,1213 1095,1207 1087,1197 1083,1199 1069,1187 1067,1189 1043,1171 1037,1163 1027,1161 1013,1143 1009,1145 1005,1141 991,1143 985,1135 979,1135 977,1131 963,1123 929,1093 921,1083 919,1069 925,1063 923,1061 925,1057 931,1053 929,1051 933,1043 937,1041 937,1035 947,1029 945,1027 949,1019 947,1017 955,1011 957,1005 983,981 1001,983 1005,989 1011,991 1013,1005 1027,1033 1027,1039 1021,1051 1023,1053 1021,1055 1023,1077 1027,1087 1025,1093 1005,1113 1019,1099 1027,1095 1039,1105 1051,1111 1053,1109 1067,1121 1073,1121 1083,1127 1097,1127 1093,1105 1089,1097 1085,1095 1085,1089 1073,1077 1075,1067 1071,1059 1075,1057 1119,1079 1121,1077 1133,1093 1137,1089 1141,1097 1141,1107 1151,1115 1155,1125 1167,1137 1187,1137 1193,1131 1193,1127 1201,1121 1207,1097 1211,1097 1233,1075 1237,1075 1251,1065 1265,1061 1271,1053 1273,1055 1285,1049 1295,1041 1299,1041 1303,1033 1315,1029 1317,1023 1329,1015 1335,1005 1341,1003 1375,955 1379,953 1391,955 1399,971 1427,995 1431,1003 1431,1011 1433,1009 1435,1015 1437,1015 1437,1007 1431,997 1433,995 1431,997 1429,995 1431,991 1427,987 1429,983 1435,989 1437,987 1439,989 1437,995 1439,993 1441,995 1441,991 1447,989 1451,993 1465,997 1429,977 1413,977 1399,967 1391,953 1393,949 1389,941 1389,905 1379,875 1373,865 1389,829 1395,823 1397,807 1403,803 1405,795 1413,791 1413,785 1415,783 1417,785 1415,783 1417,779 1439,775 1463,749 1467,763 1465,749 1469,733 1477,717 1485,709 1485,705 1495,695 1503,697 1511,713 1511,703 1517,697 1515,695 1519,687 1515,671 1515,625 1511,593 1517,561 1515,545 1517,541 1527,549 1527,553 1533,557 1553,585 1553,579 1543,571 1515,527 1485,497 1497,515 1517,535 1513,541 1515,553 1513,555 1511,551 1509,565 1505,561 1505,555 1503,557 1501,555 1501,547 1495,539 1497,535 1491,531 1491,523 1483,507 1487,521 1491,525 1491,533 1495,539 1511,603 1511,621 1515,637 1513,655 1515,657 1511,665 1511,677 1509,679 1505,669 1499,663 1469,613 1447,585 1433,573 1439,581 1433,587 1431,583 1433,609 1437,615 1441,665 1445,671 1443,683 1439,685 1437,673 1435,677 1423,655 1413,647 1413,643 1403,633 1393,619 1393,615 1387,611 1355,571 1349,569 1351,567 1349,561 1311,519 1319,535 1313,545 1307,541 1311,539 1305,541 1289,531 1287,533 1279,529 1271,521 1265,521 1231,495 1243,517 1249,521 1287,573 1291,567 1311,559 1325,559 1355,577 1387,613 1409,647 1407,721 1411,721 1421,671 1425,673 1435,703 1421,717 1421,723 1427,727 1435,713 1441,711 1445,721 1447,735 1445,737 1449,733 1447,705 1463,691 1467,683 1449,699 1447,697 1443,645 1455,631 1463,635 1467,645 1467,639 1463,637 1465,635 1461,629 1453,629 1449,633 1443,631 1441,605 1445,595 1449,595 1457,603 1457,607 1477,631 1489,657 1493,659 1497,667 1497,675 1445,755 1429,769 1411,769 1407,765 1403,767 1373,851 1345,899 1311,941 1213,1037 1179,1057 1163,1059 1145,1053 1081,1017 1053,1005 977,959 943,931 911,893 911,889 903,875 899,873 891,853 879,835 871,815 863,805 851,777 837,757 819,717 821,683 827,653 841,643 847,645 869,703 867,709 859,711 869,721 865,725 855,723 853,727 865,733 877,745 903,763 883,733 883,721 891,709 911,691 917,693 915,713 921,731 937,751 943,743 949,747 943,755 949,763 957,767 973,769 979,767 989,757 995,745 995,717 991,709 995,707 1005,719 1007,719 1007,713 1003,709 1001,699 977,681 965,677 961,673 963,669 1011,691 1057,721 1039,701 1031,683 1027,681 1007,641 1007,635 999,617 993,611 1001,633 1013,653 1013,659 1027,683 1025,689 987,655 947,603 945,591 941,589 909,517 901,489 897,485 895,469 895,485 887,497 889,501 885,517 885,533 889,519 887,517 891,511 893,497 891,493 897,491 901,495 913,535 917,539 917,545 937,591 945,599 945,603 949,605 953,615 957,617 961,627 969,635 969,639 991,665 987,667 979,661 937,645 929,645 905,637 875,635 871,631 875,571 879,565 883,539 881,539 881,545 875,557 875,571 871,587 869,631 863,637 867,641 869,679 865,681 859,671 851,647 851,639 843,623 839,591 833,577",
        "943,1001 945,1007 941,1011 939,1005",
        "949,989 951,997 945,1003 943,993 945,991 947,993 945,991",
        "957,979 959,983 951,991 949,989",
        "961,971 963,969 965,973 963,975",
        "1347,907 1349,913 1341,931 1313,967 1291,989 1253,1013 1251,1011 1297,965 1337,915",
        "829,815 839,827 833,835 829,823 825,821",
        "819,761 825,769 829,783 841,799 873,825 887,853 885,857 873,851 865,841 839,821 825,803 819,791 817,775",
        "821,741 825,743 833,761 841,771 845,785 861,803 859,809 839,791 831,779 819,749",
        "1021,693 1023,691 1025,695 1023,697",
        "957,689 963,687 973,691 985,701 987,709 975,715 963,713 959,709",
        "1007,685 1013,683 1023,691 1019,693",
        "949,669 957,667 961,671 955,673",
        "957,661 965,659 991,673 983,675",
        "953,659 955,657 959,659 957,661",
        "873,699 871,643 875,639 897,643 921,655 927,655 935,661 947,663 951,667 949,669 929,667 909,673 891,685 881,695 879,701",
        "839,613 845,635 841,641 831,645 829,639 835,615",
        "1337,561 1341,559 1351,565 1343,567",
        "1253,515 1267,527 1275,529 1301,545 1311,555 1285,567 1271,549 1271,545 1251,521",
        "685,461 633,551 627,571 659,519 663,525 659,535 661,567 667,517",
        "983,579 987,593 997,603 1013,627 1073,687 1141,735 1173,751 1183,759 1185,757 1171,739 1155,711 1135,665 1145,659 1151,661 1181,693 1183,691 1179,687 1167,657 1201,631 1239,607 1255,599 1257,601 1271,599 1271,597 1257,597 1231,609 1225,607 1247,591 1269,587 1279,595 1301,603 1305,607 1303,609 1291,607 1257,609 1239,617 1209,647 1199,673 1201,675 1235,639 1239,639 1241,643 1237,647 1235,657 1237,673 1249,693 1257,699 1257,703 1271,713 1281,715 1287,711 1293,711 1311,693 1319,669 1319,639 1317,637 1319,629 1337,643 1335,647 1339,653 1335,645 1337,643 1343,645 1349,655 1345,675 1341,681 1345,681 1355,671 1359,659 1367,647 1373,643 1371,639 1363,641 1349,631 1351,627 1361,625 1363,619 1351,625 1343,625 1323,613 1291,577 1289,579 1297,589 1295,593 1281,585 1267,585 1243,573 1233,565 1229,565 1177,529 1119,471 1111,459 1105,455 1099,443 1103,449 1103,459 1121,503 1133,543 1137,569 1141,577 1143,601 1149,609 1149,615 1155,627 1157,627 1155,615 1151,607 1151,597 1143,575 1143,567 1139,561 1139,551 1135,545 1127,517 1129,515 1123,505 1119,485 1113,475 1117,471 1129,487 1165,523 1169,523 1197,547 1201,547 1203,551 1213,555 1221,563 1225,563 1251,581 1249,585 1215,601 1165,641 1159,637 1159,631 1157,631 1157,637 1161,641 1159,649 1165,651 1163,653 1163,659 1167,665 1165,669 1153,657 1153,651 1151,655 1139,643 1137,637 1091,579 1121,639 1121,645 1133,667 1131,669 1139,683 1143,699 1155,719 1157,729 1155,731 1159,733 1149,735 1075,685 1019,629",
        "1157,737 1159,735 1163,737 1161,739",
        "1263,683 1265,687 1257,693 1255,691",
        "1193,631 1167,651 1163,649 1167,643 1189,629",
        "1285,623 1299,623 1313,635 1313,645 1305,653 1295,653 1279,641 1279,629",
        "1113,615 1121,619 1121,623 1143,653 1137,659 1127,655 1127,649 1119,637 1119,631 1115,623 1111,621",
        "1227,609 1219,615 1215,613 1223,607",
        "1499,407 1523,459 1523,435 1509,425",
        "1473,347 1535,399 1543,471 1541,419 1545,411 1565,429 1561,415 1557,419 1535,393",
        "1451,341 1497,403 1475,367",
        "1429,259 1465,285 1495,315 1559,411 1537,373 1535,353 1531,349 1527,353 1503,321 1501,289 1501,311 1495,313 1461,279 1469,265 1469,253 1469,261 1459,275",
        "857,183 791,191 761,201",
        "1435,159 1447,175 1451,169 1459,169 1447,171",
        "803,145 777,149 713,145 711,149 689,149 695,151 683,155 669,153 677,155 669,159 657,157 661,159 635,177 671,159 699,159 683,193 647,239 637,243 635,255 627,195 625,201 631,263 649,313 629,309 641,313 657,329 677,377 661,393 615,413 599,425 593,423 587,433 535,463 525,481 527,489 525,483 557,455 637,407 651,403 635,435 637,439 683,375 693,373 693,365 697,369 713,345 695,359 691,355 717,267 705,283 691,327 683,313 677,313 663,263 665,239 677,215 689,203 691,193 727,155 751,149 783,149 789,153 785,161",
        "961,97 933,95 907,115 929,97",
        "909,67 879,79 857,97",
        "1295,55 1307,65 1313,63 1313,59",
        "1089,27 1033,51 1011,47 983,49 1035,53",
        "1371,23 1359,33 1375,35 1443,73 1469,95 1483,151 1483,181 1475,183 1493,217 1501,257 1505,241 1513,249 1523,301 1525,287 1513,247 1499,227 1503,205 1515,195 1511,189 1521,163 1515,137 1517,151 1511,165 1509,143 1507,147 1499,139 1485,83 1457,61 1419,43 1401,23 1417,11 1471,5 1435,1"
    ]),
    asukaInk(227.0, 75.0, 38.0, 0, [
        "1247,2027 1233,2065 1225,2119 1249,2103 1251,2107 1225,2137 1185,2255 1175,2323 1187,2329 1209,2311 1215,2315 1201,2345 1183,2367 1305,2365 1295,2329 1285,2311 1287,2305 1281,2301 1283,2293 1273,2275 1269,2215 1267,2229 1263,2221 1261,2171 1265,2171 1267,2193 1265,2173 1269,2161 1265,2077 1259,2063 1257,2033 1253,2035",
        "1261,2095 1265,2099 1261,2109 1249,2103",
        "529,1979 521,1975 509,1981 499,1993 463,2013 437,2041 443,2051 437,2057 409,2057 387,2085 375,2129 387,2131 411,2119 463,2081 527,2009 531,1997",
        "667,1955 643,1953 627,1965 623,1961 607,1969 601,1977 597,1973 587,1983 585,1979 587,1983 579,1985 577,1993 563,1993 503,2061 499,2073 493,2075 461,2133 429,2215 405,2309 401,2367 703,2367 651,2257 637,2193 637,2179 641,2177 637,2173 641,2163 637,2133 643,2097 641,2081 645,2053 651,2051 653,2013 669,1967",
        "597,2257 599,2265 595,2269",
        "391,1943 375,1959 389,1975 401,1979 405,1977 407,1963 401,1947",
        "541,1915 529,1903 517,1875 495,1875 495,1871 437,1903 433,1901 439,1895 435,1899 431,1895 431,1899 423,1897 389,1913 383,1907 359,1929 367,1939 403,1929 423,1969 433,1975 445,1975 507,1943",
        "761,1827 753,1827 711,1873 701,1877 691,1889 685,1889 651,1921 645,1921 609,1955 615,1949 615,1955 653,1941 689,1943 743,1867 753,1877 757,1891 763,1891 765,1879 771,1881 773,1877",
        "153,1559 147,1565 149,1577 179,1645 285,1779 357,1883 367,1893 411,1883 415,1887 411,1895 453,1871 463,1861 453,1859 437,1839 407,1771 393,1767 399,1763 371,1767 337,1757 277,1689 263,1669 265,1665 263,1669 261,1659 251,1653 249,1643 245,1645 245,1637 213,1593 177,1567",
        "1721,1531 1709,1543 1703,1573 1707,1567 1713,1571 1715,1555 1725,1541",
        "1421,1509 1399,1513 1345,1563 1335,1559 1291,1607 1267,1623 1255,1625 1201,1663 1197,1671 1205,1685 1207,1707 1229,1735 1263,1761 1315,1777 1373,1777 1397,1769 1427,1751 1457,1725 1461,1711 1475,1697 1497,1651 1501,1611 1495,1589 1485,1573",
        "789,1433 757,1461 745,1483 747,1489 739,1493 731,1525 735,1583 759,1641 785,1663 785,1669 795,1671 821,1691 859,1705 897,1707 957,1691 989,1671 1011,1645 1011,1621 991,1595 925,1535 917,1507 905,1491 907,1483 893,1463 883,1457 883,1447 867,1415 823,1417 819,1423 803,1427 793,1435",
        "473,1399 467,1399 457,1411 447,1449 443,1453 439,1447 437,1467 441,1473 445,1459 455,1449 461,1427 469,1421 475,1405",
        "97,1323 81,1323 81,1329 69,1331 49,1351 37,1353 27,1367 27,1381 57,1405 71,1403 83,1363 93,1349",
        "767,1415 769,1425 781,1427 799,1415 833,1403 865,1403 891,1417 895,1399 907,1397 915,1403 947,1447 949,1475 939,1493 939,1509 949,1523 951,1537 1017,1617 1023,1641 1069,1617 1073,1619 1061,1659 1023,1723 1031,1735 1067,1747 1111,1753 1151,1751 1157,1745 1157,1731 1143,1679 1149,1651 1153,1647 1175,1669 1187,1671 1191,1661 1213,1639 1281,1603 1333,1549 1331,1545 1347,1533 1343,1529 1369,1487 1383,1473 1393,1477 1389,1469 1395,1469 1403,1481 1417,1481 1415,1485 1425,1485 1441,1495 1477,1531 1483,1543 1493,1545 1495,1541 1491,1495 1479,1455 1455,1403 1457,1397 1471,1401 1475,1397 1475,1371 1451,1321 1449,1307 1439,1301 1313,1325 1275,1337 1231,1381 1169,1431 1155,1437 1135,1437 1097,1397 1063,1337 1039,1305 919,1237 893,1217 869,1213 847,1229 813,1269 813,1307 817,1305 817,1311 831,1301 835,1303 803,1343",
        "1077,1443 1087,1437 1117,1435 1137,1449 1141,1465 1133,1487 1133,1517 1139,1501 1155,1483 1147,1479 1147,1465 1157,1453 1175,1449 1201,1457 1205,1463 1203,1497 1169,1517 1173,1525 1187,1527 1193,1533 1193,1543 1189,1547 1143,1545 1137,1521 1107,1535 1079,1531 1065,1513 1067,1475 1071,1469 1073,1473",
        "381,1197 367,1193 365,1187 371,1181 355,1181 353,1177 361,1173 353,1173 353,1167 347,1171 347,1167 315,1191 315,1215 297,1219 291,1211 263,1229 261,1239 267,1241 261,1245 287,1231 381,1203 377,1201",
        "1347,1111 1299,1135 1273,1139 1267,1133 1265,1109 1211,1161 1177,1181 1161,1185 1157,1191 1161,1219 1187,1225 1185,1275 1189,1279 1201,1273 1205,1261 1233,1223 1309,1199 1343,1181 1367,1161 1371,1143",
        "825,1065 809,1075 785,1131 771,1187 769,1229 777,1255 787,1263 823,1225 835,1223 845,1211 849,1215 847,1211 859,1199 867,1151 873,1137 873,1119",
        "1563,1065 1563,1111 1567,1113 1577,1185 1579,1305 1595,1311 1611,1307 1625,1323 1631,1363 1639,1381 1643,1441 1657,1441 1651,1399 1663,1363 1681,1343 1683,1347 1661,1379 1661,1401 1675,1411 1685,1363 1699,1347 1693,1343 1695,1337 1685,1345 1681,1343 1703,1323 1729,1319 1729,1325 1745,1339 1743,1335 1747,1333 1763,1349 1773,1371 1777,1409 1777,1399 1781,1401 1791,1383 1795,1363 1793,1269 1789,1265 1789,1243 1781,1227 1777,1193 1773,1197 1763,1179 1747,1165 1743,1167 1743,1161 1725,1147 1733,1149 1721,1137 1721,1131 1687,1099 1669,1097 1647,1085 1607,1075 1593,1067",
        "1679,1125 1693,1127 1715,1139 1751,1177 1759,1203 1759,1227 1751,1243 1727,1235 1685,1185 1669,1153 1669,1135",
        "645,1051 633,1083 631,1071 629,1097 619,1109 629,1101 627,1113 643,1093 647,1079",
        "1339,1031 1327,1033 1307,1061 1329,1055 1333,1045 1339,1043",
        "1477,1017 1463,1019 1461,1041 1475,1097 1479,1213 1473,1313 1493,1351 1511,1405 1521,1407 1539,1379 1547,1337 1547,1133 1541,1121 1537,1073 1533,1071 1535,1059 1525,1035 1511,1031 1505,1023",
        "1371,979 1359,991 1349,1017 1345,1019 1345,1043 1351,1049 1357,1063 1357,1073 1353,1083 1353,1103 1361,1119 1385,1147 1385,1151 1371,1169 1375,1173 1391,1173 1399,1169 1401,1171 1405,1167 1413,1167 1419,1161 1439,1157 1437,1153 1443,1143 1443,1091 1439,1083 1441,1073 1437,1069 1439,1067 1433,1047 1421,1033 1397,1013 1387,985 1379,979",
        "751,947 745,941 723,935 699,933 707,935 697,937 695,933 693,937 683,937 679,939 701,937 703,939 697,945 709,951 717,951 721,955 725,953 727,957 715,967 687,979 685,977 659,979 647,975 645,969 673,939 669,939 665,931 651,931 649,935 631,943 615,957 611,955 609,959 605,959 607,961 603,965 599,963 601,965 597,969 595,967 589,969 585,977 581,975 557,995 559,997 525,1031 515,1035 517,1037 513,1041 511,1039 513,1041 505,1049 503,1047 501,1057 493,1067 491,1063 473,1093 461,1105 457,1103 459,1097 437,1099 439,1101 435,1105 431,1103 425,1109 417,1107 419,1109 415,1113 413,1111 407,1117 403,1117 405,1119 401,1121 401,1153 409,1187 409,1199 405,1205 397,1209 387,1209 381,1213 371,1213 365,1217 355,1217 351,1221 329,1225 313,1233 295,1237 263,1253 265,1255 261,1267 265,1271 291,1271 299,1267 315,1267 325,1263 343,1263 355,1259 379,1259 399,1255 515,1251 539,1247 557,1237 597,1175 593,1169 593,1163 563,1165 549,1161 531,1149 519,1133 517,1103 537,1047 559,1025 587,1011 611,1011 615,1015 609,1019 619,1021 613,1023 623,1033 625,1031 627,1033 631,1051 633,1043 639,1037 643,1045 641,1047 643,1043 637,1035 639,1031 649,1039 653,1047 653,1085 641,1115 629,1129 631,1141 637,1143 677,1125 695,1119 703,1119 709,1115 721,1115 745,1133 753,1135 757,1131 763,1131 775,1087 791,1051 789,1043 791,1041 759,997 749,967",
        "687,869 681,883 689,893 693,881",
        "1711,805 1721,837 1739,851 1769,913 1779,923 1783,939 1827,981 1847,1011 1851,1009 1881,1057 1879,1061 1921,1063 1921,1057 1925,1057 1903,1009 1869,963 1871,957 1869,963 1865,959 1863,945 1815,881 1807,875 1815,883 1811,887 1805,879 1813,891 1809,893 1785,867 1765,855 1753,839 1731,823 1723,811",
        "1571,661 1563,673 1565,683 1561,685 1557,679 1563,709 1587,751 1591,781 1593,773 1603,791 1607,815 1619,829 1617,835 1625,841 1637,873 1617,855 1617,861 1611,857 1609,843 1603,843 1599,833 1561,795 1543,791 1555,837 1565,843 1577,863 1569,867 1575,869 1579,881 1585,879 1589,883 1585,887 1593,899 1591,907 1593,903 1605,915 1615,939 1625,947 1639,973 1653,985 1655,997 1713,1045 1719,1061 1729,1065 1739,1081 1795,1125 1795,1063 1769,1035 1767,1023 1739,991 1693,925 1683,919 1681,901 1729,957 1729,951 1713,937 1713,923 1709,929 1701,921 1701,915 1673,879 1669,859 1649,821 1649,807 1647,811 1637,801 1629,779 1611,761 1593,725 1585,669 1581,675",
        "1543,195 1537,201 1519,203 1523,209 1517,223 1527,249 1527,277 1529,265 1559,345 1573,401 1583,413 1583,421 1587,421 1591,439 1599,441 1605,465 1635,521 1635,419 1625,405 1627,395 1613,377 1591,325 1595,323 1611,345 1627,355 1633,379 1639,389 1645,389 1645,403 1653,411 1679,411 1665,369 1661,369 1661,359 1655,367 1649,355 1649,329 1647,343 1631,299 1623,291 1625,285 1615,271 1619,267 1631,279 1635,275 1659,303 1655,289 1619,251 1595,243 1589,237 1587,229 1591,227 1581,227 1573,219 1577,217 1573,211 1595,207 1621,209 1623,205 1671,217 1667,207 1671,203 1653,201 1649,195 1637,195 1627,189",
        "671,187 645,187 643,203 647,211 657,213 671,197",
        "747,183 713,183 695,203 691,217 679,229 675,249 687,265 697,269 709,261 711,253 713,257 713,249 729,225 737,203 745,197",
        "759,219 755,237 751,239 751,247 743,267 743,277 739,283 737,301 733,309 729,349 717,373 721,371 723,373 721,377 737,365 741,367 733,383 731,403 727,409 729,423 719,443 719,455 713,465 705,517 707,523 705,525 707,537 705,559 707,567 713,571 719,565 721,555 729,541 727,537 729,529 743,501 743,495 751,487 753,489 755,473 759,469 761,471 761,467 767,461 767,455 775,447 777,451 773,469 777,481 771,523 771,543 769,545 771,565 769,569 771,581 775,583 773,597 777,625 775,627 779,637 779,647 785,651 783,653 785,655 791,647 789,637 793,629 793,611 797,607 797,595 801,589 801,575 809,557 811,537 815,531 817,533 821,477 837,453 841,455 841,467 843,461 845,463 849,481 847,501 851,511 851,521 855,525 851,529 851,551 855,561 861,557 861,531 857,529 867,505 865,499 869,495 871,423 867,385 871,377 869,373 873,367 873,359 877,353 875,347 875,327 877,325 881,327 885,351 889,353 899,379 901,397 899,413 903,417 903,425 919,481 929,499 931,509 945,525 941,531 945,535 945,507 943,503 941,507 937,497 939,491 935,473 937,469 949,483 951,493 955,491 959,493 959,501 971,511 971,515 995,549 999,551 999,555 1011,563 1015,575 1039,599 1077,627 1079,633 1083,627 1089,629 1087,623 1089,619 1075,581 1071,561 1073,555 1069,557 1067,555 1069,547 1073,543 1075,545 1075,519 1073,517 1075,515 1073,507 1071,509 1065,505 1063,495 1065,483 1057,459 1061,457 1067,463 1073,477 1075,473 1077,475 1079,491 1081,487 1105,519 1103,517 1105,505 1101,495 1103,493 1101,483 1081,447 1081,441 1075,429 1073,401 1069,399 1065,391 1065,385 1069,381 1067,377 1069,371 1077,379 1079,375 1089,383 1097,401 1103,407 1101,409 1107,415 1107,421 1123,439 1123,443 1127,443 1147,465 1151,465 1173,483 1203,501 1201,483 1197,481 1191,469 1189,457 1191,449 1183,441 1177,429 1181,427 1195,441 1201,441 1207,453 1229,455 1219,437 1221,435 1209,417 1201,411 1203,409 1197,403 1201,399 1215,407 1219,405 1223,411 1225,407 1237,411 1249,421 1263,427 1275,439 1283,441 1291,453 1303,461 1305,457 1319,469 1325,471 1333,481 1343,485 1357,499 1369,519 1377,521 1385,533 1395,539 1399,553 1401,543 1395,533 1393,497 1385,489 1385,479 1381,477 1383,475 1379,471 1379,465 1369,449 1373,443 1397,465 1409,471 1427,495 1431,505 1439,511 1437,517 1453,525 1467,543 1475,543 1477,535 1473,531 1473,519 1461,497 1457,473 1453,475 1445,467 1443,459 1437,451 1427,445 1423,435 1413,425 1413,419 1393,395 1391,387 1377,367 1375,361 1377,349 1371,343 1373,339 1377,341 1385,339 1393,343 1399,351 1399,357 1405,355 1409,359 1407,361 1409,359 1421,373 1429,375 1435,383 1437,381 1441,389 1449,391 1461,401 1471,403 1475,407 1473,397 1477,395 1469,389 1471,387 1469,383 1459,375 1457,365 1453,365 1435,345 1437,343 1429,339 1429,335 1397,301 1401,299 1395,299 1379,285 1375,285 1373,279 1375,277 1385,281 1387,277 1399,279 1401,283 1409,287 1407,291 1409,287 1413,291 1411,293 1413,291 1429,293 1431,289 1421,279 1411,275 1407,271 1409,267 1395,267 1363,251 1361,247 1351,245 1331,219 1333,215 1325,209 1331,207 1327,205 1329,199 1317,187 1277,159 1269,157 1265,151 1263,153 1257,147 1253,149 1243,143 1245,139 1223,137 1221,131 1211,131 1209,127 1199,127 1195,123 1177,123 1173,119 1107,119 1101,123 1081,123 1077,131 1081,137 1079,141 1075,137 1067,139 1063,135 1053,137 1049,133 1053,131 1047,131 1049,133 1045,135 1041,131 1033,131 1017,123 1001,125 983,119 979,121 969,119 965,115 959,117 951,113 933,115 915,127 915,131 903,143 895,163 887,169 883,205 879,209 877,235 869,251 863,243 865,245 863,247 855,243 851,235 841,227 837,227 819,215 785,215 763,223",
        "899,99 883,99 835,139 831,161 841,163 869,145 881,133 885,121 889,121 887,117",
        "1333,67 1417,135 1431,137 1431,141 1443,131 1459,105 1457,93 1435,81 1433,75 1419,73 1395,57 1377,61 1377,65 1361,65 1359,69 1349,63 1351,55 1347,55",
        "1079,47 1079,57 1093,57 1079,67 1083,69 1079,73 1075,71 1079,73 1079,87 1095,93 1125,95 1151,91 1187,93 1229,103 1243,113 1255,113 1281,133 1293,135 1303,145 1313,147 1315,153 1325,155 1363,197 1389,197 1409,173 1409,151 1381,129 1301,91 1263,85 1249,75 1231,71 1241,65 1269,63 1263,65 1261,59 1239,65 1239,59 1245,55 1165,37 1129,37",
        "1451,35 1447,41 1467,59 1481,61 1489,45 1489,35 1481,27 1465,27"
    ]),
    asukaInk(253.0, 214.0, 195.0, 0, [
        "545,1973 549,1987 553,1985 551,1977",
        "487,1857 495,1863 511,1863 529,1881 519,1861",
        "1397,1505 1365,1527 1353,1543",
        "877,1427 887,1443 887,1451 889,1447 903,1467 895,1447",
        "1703,1335 1707,1345 1733,1341 1721,1329 1711,1329",
        "887,1171 905,1193 943,1221 1063,1287 1075,1301 1087,1331 1115,1375 1147,1405 1155,1405 1179,1389 1251,1319 1267,1309 1409,1279 1441,1267 1453,1257 1453,1187 1431,1183 1353,1211 1311,1219 1335,1223 1335,1227 1307,1227 1247,1251 1237,1261 1231,1261 1215,1287 1181,1323 1169,1331 1151,1331 1141,1325 1115,1285 1093,1235 1065,1213 1029,1197 1003,1193 893,1161",
        "1367,921 1361,925 1353,945 1333,975 1335,979 1333,981 1331,979 1333,983 1325,995 1347,973 1361,953 1369,929",
        "1347,909 1339,915 1329,931 1305,959 1253,1011 1291,987 1311,967 1339,931",
        "821,773 825,795 837,813 883,853 869,825 837,799",
        "825,753 837,783 857,803 839,783",
        "957,691 963,711 971,715 979,715 985,711 985,705 979,697 963,689",
        "933,663 947,667 947,665",
        "927,659 897,645 877,643 875,645 875,699 879,699 879,695 901,675 927,665 897,669 895,667 907,659",
        "1459,635 1447,645 1451,693 1461,685 1469,667",
        "1121,629 1131,653 1137,655 1139,651",
        "1285,625 1281,629 1281,641 1297,653 1307,651 1311,645 1311,635 1299,625",
        "837,621 833,641 841,635",
        "1445,607 1445,629 1449,629 1455,621",
        "1495,669 1485,657 1475,635 1457,611 1477,655 1477,673 1467,691 1451,707 1451,727 1453,729 1451,737 1447,741 1443,739 1443,723 1439,713 1427,731 1419,723 1419,717 1423,711 1433,703 1427,685 1423,681 1423,675 1421,675 1421,689 1413,713 1413,723 1407,729 1403,725 1407,661 1401,641 1377,607 1349,577 1319,561 1295,569 1293,575 1321,609 1343,623 1351,623 1361,615 1365,615 1367,621 1359,629 1351,629 1351,631 1363,639 1375,637 1377,641 1369,647 1357,671 1345,683 1339,681 1343,675 1347,655 1345,649 1319,631 1321,667 1317,675 1317,683 1303,705 1291,713 1277,717 1267,713 1255,701 1255,697 1261,691 1267,691 1269,701 1285,703 1293,699 1305,683 1305,671 1301,669 1301,663 1295,675 1297,677 1285,685 1275,683 1271,685 1269,679 1261,679 1257,693 1251,695 1245,689 1235,669 1235,649 1239,645 1239,639 1237,639 1201,677 1197,675 1199,663 1207,647 1233,619 1245,611 1275,605 1303,607 1267,589 1251,593 1251,595 1271,595 1273,599 1255,603 1215,627 1183,665 1179,663 1181,653 1199,637 1171,657 1181,685 1185,689 1183,697 1151,665 1145,663 1139,667 1165,725 1189,757 1187,761 1145,741 1085,701 1039,659 1003,619 1045,705 1061,721 1059,725 1055,725 1015,697 981,681 1001,695 1003,699 1009,699 1049,727 1045,729 1029,721 1005,703 1005,709 1009,713 1007,721 993,709 993,715 997,719 997,743 993,753 977,769 959,769 943,759 945,751 951,749 959,759 971,761 981,753 981,749 979,753 975,753 973,747 965,743 965,735 959,735 961,741 959,745 953,745 949,739 941,739 941,749 935,751 919,729 915,719 915,693 911,693 893,709 885,721 885,733 897,753 905,761 901,765 861,733 849,727 851,721 861,723 867,721 855,713 857,707 867,707 867,703 859,689 843,647 829,657 823,717 839,753 853,773 899,865 921,901 943,927 971,951 1055,1003 1089,1019 1099,1027 1103,1027 1145,1051 1163,1057 1171,1057 1205,1041 1227,1023 1319,929 1343,899 1359,873 1391,799 1391,793 1395,789 1401,765 1407,763 1411,767 1429,767 1443,755 1491,681",
        "1127,855 1131,861 1127,865 1121,865 1119,861",
        "891,829 893,827 895,831 893,833",
        "1083,821 1087,821 1093,831 1091,847 1097,861 1109,875 1107,881 1097,877 1077,857 1083,841 1081,827",
        "889,817 891,819 889,825 887,823",
        "1079,815 1083,813 1085,819 1083,821",
        "885,807 887,809 885,817 883,815",
        "925,779 931,775 935,781 929,783",
        "993,771 981,781 961,787 949,785 951,779 975,775 989,769",
        "961,749 963,747 965,751 963,753",
        "1303,719 1301,725 1291,729 1259,729 1255,725 1257,721 1277,723 1297,717",
        "1091,715 1093,713 1097,715 1095,717",
        "1081,713 1087,711 1093,719 1091,721",
        "903,709 905,713 889,733 887,731 889,723",
        "1327,703 1329,711 1317,717 1315,713",
        "1379,621 1381,619 1385,623 1381,625",
        "1257,521 1287,563 1307,553 1299,551 1281,537 1265,529",
        "897,499 881,569 875,631 905,635 913,639 923,639 929,643 951,647 973,655 985,663 933,591 913,547",
        "1121,481 1133,515 1145,569 1149,575 1149,585 1153,591 1159,625 1163,637 1167,637 1209,603 1247,581 1175,535",
        "1161,609 1163,607 1165,611 1163,613",
        "1157,587 1161,593 1159,603 1155,593",
        "1153,571 1157,577 1155,587 1151,583",
        "1185,557 1187,555 1191,557 1189,559",
        "1145,541 1153,563 1151,573 1147,571 1147,561 1143,559",
        "1139,509 1147,515 1141,523 1137,521",
        "621,201 617,223 621,223",
        "719,173 757,169 723,167",
        "695,163 669,167 645,177 655,177 653,173 661,177 687,175",
        "1391,49 1375,43 1357,61 1373,59",
        "1237,25 1269,35 1249,25",
        "1079,23 1069,27 1057,25 1061,29 1053,33 1049,29 1053,33 1047,37",
        "1425,25 1443,29 1471,15 1491,17 1477,9 1451,9 1433,15"
    ]),
    asukaInk(100.0, 18.0, 21.0, 0, [
        "245,2097 239,2139 229,2165 241,2143",
        "1393,1935 1377,1991 1373,1993 1373,2007 1361,2033 1361,2047 1353,2061 1353,2075 1349,2077 1349,2091 1341,2109 1341,2127 1337,2129 1333,2223 1329,2225 1329,2331 1325,2351 1313,2357 1315,2367 1367,2367 1353,2257 1345,2143 1351,2123 1397,2037",
        "469,1863 447,1881 457,1877",
        "609,1553 609,1579 613,1581 613,1595 629,1637 675,1695 687,1699 639,1643 619,1599",
        "115,1313 97,1347 69,1427 57,1411 55,1417 25,1387 11,1389 17,1367 23,1361 5,1381 5,1409 9,1409 21,1443 63,1519 61,1531 67,1527 65,1543 69,1535 73,1559 77,1553 87,1567 85,1573 77,1561 81,1583 83,1575 87,1581 83,1617 81,1601 79,1649 77,1643 77,1691 81,1691 85,1751 89,1753 97,1787 125,1839 161,1875 183,1887 179,1881 173,1881 173,1873 159,1855 139,1807 135,1773 131,1771 131,1725 131,1765 127,1765 125,1729 129,1713 131,1719 133,1689 135,1703 137,1665 139,1679 143,1671 161,1687 167,1701 173,1703 253,1803 325,1909 297,1947 297,1971 301,1973 305,1995 309,1995 309,2003 315,2007 313,2011 329,2023 355,2023 377,2011 381,2013 379,2021 403,2013 409,2015 399,2023 403,2029 399,2053 365,2107 333,2221 325,2229 263,2233 253,2223 249,2211 245,2211 235,2179 243,2167 251,2133 251,2091 243,2163 227,2185 225,2171 223,2193 247,2217 247,2231 261,2251 325,2255 337,2263 309,2261 339,2265 361,2231 365,2233 363,2247 367,2233 393,2197 415,2155 435,2129 439,2133 425,2165 399,2203 383,2243 379,2269 381,2365 375,2361 375,2351 373,2367 391,2367 393,2309 409,2221 425,2187 433,2181 437,2155 445,2151 499,2057 559,1993 559,1989 549,1991 543,1985 535,1963 535,1953 547,1939 551,1917 519,1947 521,1953 483,1975 465,1975 429,1985 411,1957 417,1973 411,1985 359,2005 339,2007 333,2001 323,1969 379,1943 357,1945 347,1939 353,1915 351,1897 309,1839 305,1825 243,1745 243,1739 213,1711 183,1669 177,1653 165,1643 137,1585 135,1567 141,1559 137,1545 143,1543 197,1571 213,1585 301,1709 335,1747 363,1761 409,1755 443,1817 443,1805 435,1795 431,1777 427,1777 423,1757 419,1757 395,1689 391,1689 415,1743 411,1753 387,1755 383,1759 349,1755 315,1715 309,1717 307,1705 293,1693 255,1633 245,1629 241,1611 229,1605 231,1601 221,1589 193,1567 179,1563 177,1557 165,1555 163,1547 139,1543 83,1499 75,1485 73,1425 77,1407 81,1407 81,1395 87,1393 85,1383 91,1381 89,1371 95,1371 93,1361 99,1361 97,1353 103,1351 101,1341 105,1341",
        "443,2119 447,2125 441,2133 437,2125",
        "525,1963 535,1973 539,1985 539,2001 475,2077 431,2111 425,2121 411,2123 413,2127 395,2139 373,2139 373,2099 379,2097 393,2067 457,2007 465,1993 479,1989 513,1961",
        "147,1657 151,1661 149,1667 155,1667 153,1671 145,1669",
        "95,1583 109,1603 87,1687 85,1623",
        "9,1385 7,1399 5,1387",
        "393,1121 363,1151 367,1147 375,1149 367,1157 371,1161 381,1153 385,1155 373,1165 373,1173 385,1165 389,1167 375,1185 379,1183 403,1201 405,1191 395,1155",
        "605,1025 589,1025 575,1031 603,1029 617,1035 609,1039 619,1053 617,1075 621,1081 615,1079 609,1091 615,1085 619,1093 605,1111 579,1123 605,1113 619,1097 627,1079 627,1047",
        "623,1049 627,1051 625,1073 621,1069",
        "1761,827 1759,835 1783,857 1761,833",
        "647,825 625,849 617,867",
        "1681,683 1715,719 1711,709",
        "1641,653 1687,729 1701,741 1699,725 1697,729 1693,725 1691,713 1689,717 1687,709 1681,707 1683,701 1681,705 1667,679 1669,671 1665,673 1649,653",
        "1669,335 1717,409 1723,411 1703,375",
        "1635,291 1663,345 1659,321",
        "1713,249 1757,275 1727,253",
        "1583,217 1649,257 1683,293 1669,277 1671,273 1615,225",
        "1443,1 1429,1 1427,5 1405,5 1411,7 1403,11 1393,9 1395,11 1329,45 1319,47 1315,51 1303,51 1301,47 1295,45 1293,47 1283,45 1215,21 1203,21 1195,17 1133,15 1095,21 1029,49 1011,45 957,47 943,53 919,57 857,89 825,121 825,127 807,145 713,147 729,149 737,145 759,145 765,149 763,151 735,151 723,159 721,165 701,183 689,185 687,189 685,183 689,181 691,177 689,177 655,225 641,211 637,201 639,179 655,167 697,157 699,161 699,157 689,159 675,157 679,153 697,151 689,149 687,153 669,153 667,157 657,157 655,161 645,161 647,163 645,165 637,165 639,167 631,175 625,189 625,241 627,243 627,269 629,265 631,267 629,295 633,279 635,291 639,293 639,299 643,303 641,309 635,301 635,295 633,295 631,305 625,305 623,301 605,301 603,297 545,297 547,299 545,301 533,301 535,303 533,305 523,305 521,309 501,317 489,327 495,325 505,327 503,325 505,323 533,319 583,321 585,323 581,327 585,331 583,333 589,333 593,337 589,339 599,339 601,343 623,347 625,355 637,351 649,351 669,363 669,367 663,369 663,373 653,383 647,383 643,387 625,387 623,385 633,379 619,381 583,401 573,411 567,413 541,441 541,447 537,449 537,455 533,457 533,467 529,469 525,491 521,493 521,507 517,511 523,511 541,491 547,491 557,479 563,479 573,467 587,463 585,461 591,459 593,455 599,455 601,451 607,451 609,447 615,447 617,443 623,443 625,439 631,439 633,435 639,437 617,479 617,487 613,489 613,499 609,501 609,519 607,521 605,517 605,527 601,529 601,543 597,545 597,563 593,565 593,587 589,589 589,683 593,685 593,699 599,699 599,685 603,683 601,679 603,673 607,671 607,657 611,655 611,647 613,645 615,647 613,641 617,631 619,635 617,627 621,623 623,627 621,617 625,613 629,595 641,583 649,569 651,571 651,565 655,563 661,573 663,591 661,607 665,609 665,629 667,631 665,639 669,641 669,667 673,669 673,687 677,689 677,703 681,705 681,713 685,717 685,723 695,747 695,755 691,763 695,769 695,787 691,795 691,803 683,813 673,837 665,847 663,857 635,897 637,903 633,907 631,903 625,915 619,915 603,929 587,939 575,953 567,951 565,955 569,959 565,963 569,959 591,953 595,957 545,993 543,987 551,983 557,975 545,985 541,985 537,993 529,997 533,999 521,1005 521,1011 513,1017 507,1031 495,1043 493,1041 493,1047 483,1059 481,1057 481,1063 463,1081 449,1085 451,1087 445,1091 449,1091 451,1087 459,1087 471,1079 479,1067 489,1061 499,1045 579,971 647,927 657,925 677,925 679,927 687,923 729,921 743,923 753,929 759,937 759,973 761,967 765,971 769,989 779,999 777,1001 783,1005 785,1013 799,1033 799,1055 791,1081 781,1095 781,1103 777,1107 775,1103 779,1111 775,1117 771,1117 775,1123 767,1129 767,1135 761,1139 757,1147 725,1123 715,1125 699,1123 619,1153 617,1151 619,1145 615,1143 629,1123 617,1129 607,1119 589,1129 571,1131 553,1125 539,1111 541,1105 553,1119 543,1107 539,1097 539,1085 543,1075 543,1067 541,1071 539,1069 539,1059 547,1049 547,1045 557,1035 591,1015 555,1033 541,1049 533,1067 529,1083 531,1125 551,1147 557,1145 569,1157 581,1157 593,1149 607,1151 609,1153 605,1157 607,1155 613,1157 603,1171 587,1205 575,1219 577,1221 567,1227 561,1241 543,1251 511,1257 445,1259 413,1263 411,1261 409,1263 371,1263 361,1267 335,1267 329,1271 307,1271 273,1279 265,1277 259,1283 253,1275 251,1259 261,1249 249,1251 243,1237 267,1221 269,1217 303,1199 307,1199 313,1209 309,1201 309,1191 287,1201 259,1225 253,1225 243,1231 237,1223 239,1217 229,1223 233,1221 243,1233 247,1255 249,1253 251,1255 253,1277 259,1287 281,1285 291,1279 309,1279 351,1271 517,1263 547,1259 561,1253 585,1221 595,1201 607,1185 607,1181 619,1167 619,1163 635,1151 643,1151 647,1147 653,1147 699,1129 719,1129 757,1159 759,1165 767,1167 767,1179 763,1189 759,1191 755,1237 753,1239 751,1237 749,1243 745,1307 739,1321 739,1369 745,1405 755,1361 761,1355 763,1349 767,1351 765,1359 771,1357 773,1353 775,1359 771,1361 767,1377 755,1399 757,1401 741,1429 739,1427 735,1401 733,1319 709,1279 699,1267 689,1275 687,1271 669,1277 639,1295 559,1333 549,1341 533,1349 521,1351 525,1353 501,1381 501,1387 487,1407 479,1423 481,1427 469,1445 455,1479 451,1483 453,1485 447,1499 443,1525 439,1527 435,1567 431,1575 431,1603 429,1605 431,1627 429,1641 425,1647 429,1681 433,1689 437,1687 439,1689 439,1697 441,1693 443,1695 443,1705 447,1709 447,1703 443,1699 443,1685 439,1683 439,1659 437,1657 439,1617 443,1615 443,1597 447,1595 447,1585 451,1579 451,1573 455,1571 455,1561 459,1559 459,1553 463,1551 463,1545 467,1543 467,1537 471,1535 471,1529 475,1527 479,1513 483,1511 487,1501 491,1499 495,1489 503,1483 511,1469 539,1441 539,1437 577,1399 581,1399 591,1391 637,1343 643,1343 655,1329 657,1335 649,1347 649,1359 645,1361 645,1371 643,1373 641,1369 643,1379 639,1383 639,1393 635,1395 633,1389 635,1405 631,1407 631,1417 627,1419 627,1447 625,1449 629,1465 627,1483 631,1489 631,1519 635,1523 641,1555 639,1575 643,1577 643,1593 651,1609 647,1613 647,1619 649,1613 653,1619 651,1627 671,1667 679,1673 685,1685 697,1695 709,1711 705,1713 695,1705 693,1707 707,1715 731,1743 735,1743 757,1765 759,1771 757,1787 761,1789 761,1819 763,1817 769,1833 769,1825 771,1823 773,1825 769,1809 771,1793 781,1807 785,1841 795,1851 799,1861 795,1879 797,1891 793,1893 785,1877 777,1869 777,1855 775,1871 779,1875 781,1891 777,1893 779,1903 767,1909 765,1917 753,1905 739,1903 731,1907 719,1919 717,1925 709,1931 701,1943 699,1941 687,1949 679,1947 675,1959 677,1967 675,2009 679,2013 683,2091 687,2099 689,2093 691,2095 695,2131 693,2141 695,2145 697,2141 699,2143 699,2157 703,2159 703,2171 707,2173 709,2191 707,2195 735,2271 739,2303 737,2307 733,2309 721,2297 701,2267 693,2263 687,2241 677,2233 677,2227 673,2225 673,2219 669,2217 669,2207 665,2207 657,2195 655,2253 667,2281 671,2283 671,2289 675,2291 675,2297 677,2295 681,2299 679,2305 685,2309 683,2315 687,2313 691,2317 693,2325 691,2331 701,2339 715,2367 1169,2367 1175,2359 1181,2357 1179,2355 1183,2351 1185,2353 1181,2347 1185,2345 1189,2335 1177,2337 1167,2331 1167,2317 1173,2305 1173,2279 1175,2277 1177,2279 1177,2263 1181,2259 1181,2245 1185,2241 1185,2229 1189,2227 1189,2219 1195,2209 1193,2203 1197,2201 1197,2193 1199,2191 1201,2193 1205,2173 1209,2171 1209,2163 1213,2161 1213,2151 1217,2149 1217,2143 1215,2145 1213,2143 1215,2149 1209,2151 1211,2159 1209,2161 1207,2157 1203,2163 1201,2161 1213,2129 1209,2125 1213,2121 1211,2115 1217,2097 1217,2083 1221,2077 1225,2057 1231,2049 1233,2057 1231,2043 1235,2037 1237,2045 1239,2017 1243,2007 1257,1991 1259,1993 1259,2023 1263,2029 1263,2037 1263,2011 1261,2009 1263,2007 1261,2001 1263,1981 1267,1979 1267,1969 1271,1961 1279,1955 1283,1945 1295,1939 1297,1935 1313,1927 1319,1927 1321,1923 1331,1923 1333,1919 1339,1919 1341,1915 1347,1915 1349,1911 1363,1907 1361,1905 1363,1903 1371,1903 1369,1901 1371,1899 1379,1899 1381,1895 1393,1891 1403,1847 1407,1809 1405,1799 1409,1797 1409,1793 1405,1795 1403,1805 1391,1819 1391,1823 1379,1837 1379,1841 1375,1843 1369,1855 1365,1853 1365,1849 1369,1847 1373,1835 1377,1833 1377,1829 1381,1827 1401,1789 1397,1783 1405,1781 1407,1777 1437,1759 1465,1731 1481,1709 1495,1683 1497,1671 1501,1665 1501,1657 1505,1653 1507,1637 1505,1493 1507,1491 1511,1499 1511,1487 1515,1481 1517,1469 1525,1477 1525,1469 1531,1459 1533,1445 1545,1411 1553,1339 1559,1331 1565,1327 1575,1325 1577,1327 1583,1323 1605,1321 1609,1329 1615,1333 1615,1341 1619,1347 1621,1377 1627,1397 1627,1415 1631,1419 1631,1443 1633,1445 1633,1461 1625,1475 1567,1535 1557,1553 1561,1587 1561,1643 1565,1673 1563,1687 1565,1781 1563,1783 1563,1831 1561,1833 1563,1835 1561,1841 1563,1877 1569,1879 1579,1877 1585,1867 1587,1877 1589,1877 1597,1861 1599,1863 1597,1875 1615,1815 1619,1813 1619,1807 1633,1781 1623,1783 1615,1765 1617,1741 1625,1733 1625,1723 1629,1717 1641,1719 1643,1715 1651,1723 1649,1719 1655,1715 1663,1689 1669,1681 1673,1683 1665,1715 1653,1739 1649,1753 1651,1755 1653,1749 1655,1751 1655,1745 1659,1743 1659,1737 1663,1735 1663,1729 1667,1727 1667,1719 1673,1713 1675,1715 1675,1709 1679,1707 1679,1701 1683,1699 1683,1691 1685,1689 1687,1691 1685,1685 1691,1683 1691,1677 1695,1675 1697,1669 1699,1671 1699,1663 1701,1661 1703,1663 1703,1655 1705,1653 1707,1655 1707,1645 1709,1643 1711,1647 1711,1639 1713,1637 1715,1639 1717,1627 1723,1623 1721,1619 1727,1615 1725,1611 1729,1607 1731,1611 1729,1603 1733,1593 1745,1575 1747,1579 1745,1571 1749,1565 1751,1571 1749,1563 1753,1557 1755,1563 1755,1553 1759,1551 1765,1535 1769,1537 1769,1547 1765,1549 1767,1565 1763,1569 1761,1561 1763,1573 1759,1577 1757,1573 1759,1587 1755,1589 1753,1585 1755,1595 1751,1601 1749,1597 1751,1605 1747,1609 1745,1605 1747,1611 1741,1617 1741,1625 1739,1627 1737,1625 1737,1633 1735,1635 1733,1633 1733,1641 1731,1643 1729,1641 1729,1649 1727,1651 1725,1649 1725,1657 1723,1659 1721,1657 1721,1665 1719,1667 1717,1665 1717,1671 1713,1673 1711,1679 1709,1677 1709,1685 1707,1687 1705,1685 1701,1699 1693,1705 1693,1711 1685,1717 1685,1723 1677,1729 1689,1725 1687,1723 1693,1721 1707,1709 1711,1711 1721,1701 1723,1703 1761,1657 1771,1641 1773,1629 1775,1627 1777,1629 1779,1603 1799,1563 1803,1537 1801,1523 1809,1507 1809,1497 1815,1485 1807,1389 1805,1387 1805,1391 1801,1395 1799,1393 1803,1369 1801,1327 1801,1351 1797,1377 1787,1413 1781,1425 1781,1433 1775,1439 1767,1465 1731,1537 1721,1565 1717,1569 1715,1575 1717,1577 1709,1587 1701,1617 1693,1631 1693,1639 1689,1645 1685,1665 1679,1673 1671,1669 1675,1665 1675,1657 1683,1637 1681,1619 1677,1617 1679,1599 1683,1593 1681,1579 1685,1571 1689,1545 1711,1517 1715,1507 1733,1489 1733,1483 1737,1481 1737,1475 1743,1469 1739,1471 1737,1467 1743,1465 1761,1439 1763,1431 1759,1433 1749,1449 1733,1461 1723,1459 1737,1451 1751,1437 1759,1423 1759,1415 1763,1409 1763,1377 1755,1359 1737,1345 1719,1345 1707,1351 1697,1361 1689,1375 1683,1399 1685,1431 1701,1451 1695,1453 1681,1437 1677,1439 1675,1445 1667,1437 1673,1447 1667,1455 1663,1455 1655,1463 1649,1463 1641,1457 1645,1453 1641,1447 1639,1451 1637,1449 1633,1399 1629,1385 1625,1347 1621,1341 1621,1329 1617,1327 1613,1319 1605,1319 1599,1315 1581,1317 1569,1307 1569,1299 1565,1297 1567,1295 1565,1293 1567,1173 1563,1157 1563,1137 1557,1113 1559,1111 1553,1085 1555,1055 1559,1053 1579,1057 1591,1063 1603,1065 1607,1069 1621,1071 1631,1077 1669,1087 1671,1091 1689,1095 1695,1101 1727,1119 1751,1143 1769,1171 1773,1173 1789,1209 1789,1217 1795,1235 1795,1253 1795,1167 1783,1155 1769,1131 1747,1115 1729,1091 1727,1095 1713,1079 1703,1075 1701,1071 1687,1063 1681,1055 1661,1049 1659,1045 1653,1045 1651,1037 1647,1035 1649,1023 1643,1017 1637,1017 1633,1013 1621,1011 1619,1013 1611,1009 1605,999 1597,993 1603,985 1597,985 1595,977 1583,965 1575,949 1577,947 1563,931 1561,921 1555,917 1553,909 1551,911 1549,909 1549,903 1545,901 1541,887 1531,871 1533,861 1523,841 1521,807 1515,797 1517,793 1513,787 1507,761 1507,739 1513,729 1519,729 1537,737 1547,747 1549,757 1563,767 1581,791 1581,795 1605,823 1563,745 1565,743 1557,731 1547,709 1549,707 1545,697 1539,689 1523,635 1523,617 1517,583 1523,577 1531,603 1535,597 1541,599 1545,605 1545,611 1547,597 1541,583 1547,581 1569,615 1575,617 1579,627 1579,639 1581,637 1583,639 1581,645 1587,647 1589,665 1601,687 1609,713 1613,717 1641,785 1649,795 1681,865 1777,1013 1797,1039 1821,1063 1843,1063 1833,1031 1827,1025 1829,1021 1823,1015 1825,1011 1821,1009 1817,1001 1819,997 1845,1025 1857,1045 1867,1055 1823,995 1789,957 1777,939 1781,949 1811,987 1805,991 1799,987 1803,983 1797,987 1795,985 1797,979 1795,981 1793,979 1795,975 1789,971 1789,967 1785,969 1777,963 1775,959 1777,951 1769,949 1763,939 1765,935 1747,917 1749,915 1737,901 1725,879 1721,877 1721,871 1717,869 1717,859 1693,837 1685,825 1677,821 1677,815 1665,803 1667,799 1665,787 1655,767 1659,763 1653,757 1649,739 1645,737 1641,727 1641,719 1625,689 1627,685 1633,695 1633,689 1629,687 1629,679 1625,677 1625,671 1621,669 1621,663 1617,659 1619,653 1611,637 1611,629 1615,627 1619,633 1617,625 1625,621 1635,633 1635,637 1635,575 1633,573 1635,571 1635,543 1631,543 1629,537 1617,527 1615,519 1609,513 1607,515 1605,513 1605,507 1601,505 1601,499 1591,485 1579,445 1565,419 1565,411 1561,409 1563,403 1561,401 1559,405 1557,403 1557,393 1555,397 1553,395 1555,387 1553,385 1551,389 1547,385 1549,379 1551,381 1551,373 1547,367 1549,353 1545,351 1545,341 1541,337 1529,291 1523,281 1523,273 1515,247 1499,225 1505,205 1515,195 1531,187 1551,183 1549,181 1559,175 1557,173 1583,147 1603,135 1611,135 1613,131 1619,131 1617,129 1623,127 1625,123 1635,123 1637,119 1645,115 1659,113 1635,117 1597,133 1575,147 1543,179 1517,191 1515,183 1521,163 1527,153 1543,135 1571,115 1611,99 1663,99 1673,103 1683,103 1691,109 1677,111 1697,109 1707,111 1663,99 1639,99 1637,97 1609,99 1585,105 1571,113 1565,113 1563,117 1539,131 1523,151 1521,145 1517,147 1515,145 1515,83 1511,79 1507,41 1503,39 1499,25 1493,49 1487,57 1481,75 1477,77 1457,57 1441,49 1429,39 1421,39 1415,33 1417,31 1427,35 1417,23 1413,25 1417,29 1415,33 1403,23 1405,19 1421,11 1443,9 1429,11 1417,9",
        "915,2315 919,2317 917,2325 913,2323",
        "701,2309 699,2319 697,2311",
        "695,2301 699,2303 697,2311 693,2309",
        "945,2215 945,2231 941,2227",
        "929,2215 931,2221 927,2225 925,2217",
        "933,2199 935,2207 931,2211 929,2201",
        "935,2181 939,2183 937,2191 933,2189",
        "945,2067 951,2065 957,2073 953,2075",
        "997,2053 1003,2049 1021,2053",
        "1081,2043 1065,2051 1045,2053 1041,2049 1071,2041",
        "993,2021 995,2029 1005,2031 1009,2037 995,2053 995,2067 999,2069 987,2071 975,2085 973,2073 961,2071 959,2055 971,2051 981,2039 977,2031 987,2029",
        "1269,1959 1269,1967 1229,2011 1227,2007",
        "1159,1883 1167,1877 1163,1861 1177,1869 1187,1865 1191,1869 1179,1885",
        "1361,1859 1363,1865 1341,1899 1319,1923 1305,1929 1303,1923 1313,1917 1335,1883",
        "1331,1859 1335,1881 1303,1921 1273,1937 1243,1939 1237,1935 1261,1931 1239,1931 1229,1919 1229,1899 1243,1877 1261,1863 1295,1851 1321,1853",
        "1249,1805 1251,1809 1243,1817 1241,1813",
        "923,1805 935,1815 961,1815 943,1827 951,1841 949,1845 935,1831 921,1829 925,1819 919,1809",
        "919,1797 923,1799 921,1807 917,1805",
        "1249,1805 1259,1791 1257,1773 1289,1787 1269,1791 1253,1807",
        "791,1751 805,1747 819,1751 849,1775 865,1811 865,1835 855,1849 839,1851 823,1845 795,1815 785,1799 785,1759",
        "1187,1729 1201,1739 1191,1737",
        "755,1723 759,1729 757,1741 753,1737",
        "867,1719 917,1719 901,1723 907,1725 899,1729 907,1737 901,1741 901,1755 881,1727 883,1723",
        "751,1693 755,1697 753,1719 749,1713",
        "1627,1677 1637,1671 1687,1673 1677,1695 1673,1693 1675,1681 1663,1685",
        "1013,1669 1015,1677 1005,1681",
        "1753,1643 1755,1649 1743,1667 1703,1707 1701,1703",
        "667,1643 671,1645 671,1657 665,1649",
        "1761,1627 1763,1633 1759,1637 1757,1629",
        "663,1601 667,1607 665,1615 661,1609",
        "657,1561 657,1581 653,1565",
        "663,1549 681,1633 711,1695 709,1699 703,1697 691,1679 675,1641 659,1577 659,1555",
        "447,1549 451,1571 447,1573 441,1599 441,1565 445,1563",
        "719,1491 723,1493 721,1505 717,1503",
        "1623,1477 1625,1483 1565,1549 1567,1537",
        "723,1477 727,1483 725,1493 721,1491",
        "657,1475 655,1563 653,1485",
        "729,1459 731,1467 727,1473 725,1463",
        "653,1453 655,1467 651,1469",
        "1637,1449 1641,1457 1629,1475 1627,1471",
        "733,1449 731,1461 729,1453",
        "671,1409 673,1415 661,1461 661,1435",
        "501,1393 503,1401 495,1413 503,1411 505,1421 487,1441 483,1437 477,1443 475,1439",
        "1497,1387 1501,1391 1499,1399",
        "1493,1373 1497,1379 1495,1387 1491,1383",
        "1735,1345 1735,1349 1729,1349 1743,1349 1759,1369 1759,1419 1739,1449 1715,1457 1699,1447 1685,1427 1685,1393 1693,1371 1711,1349",
        "791,1275 793,1281 777,1307 775,1299",
        "539,1069 539,1107 535,1103 535,1073",
        "925,1051 927,1055 919,1067 917,1061",
        "1581,1049 1587,1045 1593,1049",
        "1615,1033 1619,1029 1639,1035 1641,1039 1635,1043 1641,1045 1633,1049 1627,1041 1619,1043",
        "821,1031 823,1027 827,1029 823,1033",
        "1449,995 1507,1021 1523,1023 1537,1041 1549,1087 1559,1189 1553,1341 1543,1389 1529,1417 1513,1417 1507,1411 1489,1353 1485,1355 1493,1367 1491,1375 1467,1327 1457,1317 1465,1231 1457,1059 1469,1111 1469,1089 1461,1067 1459,1025 1447,1001",
        "1411,979 1431,977 1433,981 1419,985",
        "865,967 867,971 861,979 859,973",
        "869,963 871,967 867,969 865,967",
        "1377,955 1383,961 1385,969 1389,971 1391,983 1391,977 1393,975 1395,977 1399,995 1419,1013 1425,1023 1427,1033 1435,1039 1441,1063 1445,1067 1443,1071 1449,1091 1451,1141 1447,1143 1447,1153 1441,1161 1417,1171 1429,1169 1439,1161 1459,1159 1463,1165 1463,1191 1465,1193 1463,1251 1457,1289 1451,1287 1441,1291 1417,1291 1427,1293 1413,1295 1409,1299 1393,1299 1391,1303 1375,1303 1373,1307 1359,1307 1357,1311 1319,1315 1315,1319 1295,1319 1269,1327 1265,1335 1263,1331 1247,1345 1247,1351 1243,1357 1211,1387 1207,1387 1197,1399 1181,1407 1183,1409 1173,1417 1161,1419 1167,1421 1157,1427 1135,1427 1133,1425 1139,1423 1139,1419 1133,1417 1127,1419 1117,1409 1113,1399 1105,1393 1105,1389 1101,1387 1101,1383 1097,1381 1097,1377 1093,1375 1093,1371 1089,1369 1081,1353 1077,1351 1073,1341 1073,1331 1071,1337 1061,1317 1037,1293 1041,1291 1035,1289 1031,1291 1021,1285 1025,1283 1021,1279 1011,1279 1009,1273 1003,1275 1001,1271 989,1267 987,1263 973,1259 959,1247 953,1247 939,1235 933,1235 927,1229 929,1227 921,1227 913,1223 909,1215 903,1215 895,1207 889,1207 881,1201 881,1195 877,1193 877,1171 881,1165 883,1149 881,1161 877,1167 877,1183 873,1191 871,1207 867,1211 883,1203 957,1251 961,1251 971,1259 975,1259 1039,1297 1053,1311 1077,1349 1081,1361 1113,1407 1133,1427 1141,1431 1161,1427 1189,1407 1273,1331 1305,1321 1345,1315 1353,1311 1365,1311 1371,1307 1401,1303 1407,1299 1417,1299 1423,1295 1433,1295 1437,1291 1451,1289 1455,1319 1459,1321 1459,1327 1469,1343 1469,1349 1477,1365 1477,1371 1481,1375 1479,1377 1489,1405 1487,1417 1479,1409 1473,1419 1483,1439 1487,1457 1491,1461 1491,1469 1495,1473 1491,1485 1493,1483 1497,1487 1495,1499 1499,1509 1501,1543 1505,1551 1505,1571 1507,1573 1503,1581 1499,1577 1487,1553 1457,1515 1437,1497 1421,1489 1407,1489 1379,1507 1343,1541 1331,1557 1365,1523 1405,1495 1431,1495 1455,1517 1485,1555 1505,1597 1507,1607 1505,1639 1499,1665 1489,1683 1491,1687 1461,1735 1433,1761 1401,1781 1363,1791 1313,1791 1283,1783 1237,1757 1213,1733 1203,1717 1199,1699 1195,1695 1193,1673 1183,1683 1173,1681 1165,1675 1163,1679 1153,1681 1151,1675 1151,1689 1157,1695 1159,1703 1157,1709 1161,1715 1159,1725 1161,1723 1165,1727 1163,1733 1165,1747 1157,1759 1133,1765 1131,1763 1089,1763 1085,1759 1067,1759 1043,1751 1033,1745 1031,1739 1023,1739 1011,1729 1011,1717 1035,1685 1045,1665 1057,1649 1055,1647 1041,1649 1021,1647 1017,1643 1017,1633 1015,1633 1011,1655 993,1677 965,1697 943,1707 907,1715 841,1713 837,1709 831,1709 815,1701 785,1681 755,1651 731,1609 731,1603 723,1585 723,1573 719,1561 719,1517 723,1503 737,1477 771,1441 777,1439 787,1429 791,1429 789,1427 769,1437 755,1449 751,1447 757,1429 755,1419 759,1415 761,1421 761,1413 765,1411 765,1401 767,1399 769,1401 767,1393 771,1389 773,1393 773,1383 775,1381 777,1383 777,1375 779,1373 781,1375 779,1367 783,1363 785,1369 783,1357 791,1349 793,1353 791,1343 801,1327 797,1287 821,1251 855,1219 839,1227 825,1243 817,1247 801,1265 795,1277 791,1275 791,1271 797,1259 827,1227 783,1275 773,1269 767,1253 769,1241 765,1239 761,1199 775,1157 779,1135 791,1111 795,1095 817,1055 833,1057 857,1079 863,1087 863,1093 873,1105 871,1109 881,1125 877,1131 871,1163 881,1131 879,1127 881,1125 883,1127 887,1121 889,1129 895,1099 907,1077 917,1065 919,1081 959,1121 1007,1153 1009,1149 1013,1157 1021,1161 1027,1169 1019,1159 1021,1153 1061,1189 1075,1193 1101,1211 1111,1225 1135,1279 1139,1281 1143,1297 1147,1295 1153,1307 1159,1313 1165,1313 1173,1309 1189,1293 1181,1301 1179,1299 1181,1287 1177,1273 1175,1277 1173,1275 1173,1237 1165,1231 1169,1227 1163,1227 1149,1209 1149,1187 1159,1177 1173,1177 1163,1175 1169,1169 1177,1169 1191,1159 1203,1157 1201,1155 1227,1125 1233,1123 1241,1115 1245,1107 1265,1089 1267,1083 1289,1063 1293,1065 1293,1061 1309,1045 1335,1007 1339,1011 1339,1017 1345,1007 1345,997",
        "1163,1455 1155,1459 1151,1477 1161,1479 1165,1467 1173,1467 1185,1477 1175,1489 1145,1505 1141,1533 1169,1543 1187,1543 1189,1535 1185,1531 1161,1527 1155,1519 1167,1507 1195,1497 1199,1463 1183,1455",
        "1187,1471 1191,1475 1187,1483",
        "1087,1441 1077,1455 1077,1477 1069,1503 1071,1519 1091,1529 1113,1529 1123,1513 1131,1453 1119,1443",
        "1079,1491 1081,1495 1095,1495 1085,1513 1075,1503",
        "1109,1483 1107,1511 1095,1515 1089,1509",
        "1117,1455 1127,1461 1127,1479 1123,1481 1123,1499 1119,1499 1119,1489 1111,1511 1109,1495 1113,1483 1105,1473",
        "1105,1455 1111,1463 1085,1493 1091,1455",
        "869,1411 887,1429 903,1455 945,1541 969,1567 947,1539 891,1427",
        "847,1407 823,1411 795,1425",
        "1269,1217 1239,1227 1193,1289 1201,1285 1205,1273 1243,1225",
        "1355,1177 1313,1203 1339,1191 1347,1193 1343,1189",
        "1343,1051 1281,1099 1273,1115 1275,1135 1297,1131 1321,1119 1339,1103 1349,1105 1343,1093 1351,1077 1351,1059",
        "1347,1067 1343,1093 1329,1111 1319,1113 1317,1119 1311,1117 1309,1123 1303,1121 1301,1127 1277,1125 1275,1111 1287,1095 1333,1061",
        "893,939 895,943 891,945 889,943",
        "1419,927 1421,933 1417,937 1413,931",
        "913,925 915,923 925,925 917,929",
        "863,925 865,923 909,923 913,927 895,941 893,939 899,931 885,931 883,937 879,931",
        "809,915 819,913 823,917 817,919",
        "847,901 849,907 845,911 845,919 855,923 853,925 831,919",
        "705,909 709,905 735,905 739,901 745,905 775,905 785,909 783,911 773,909 769,911 707,911",
        "645,889 647,893 639,899",
        "747,901 763,883 767,885 763,893 771,893 775,897 789,897 791,893 799,891 805,883 809,885 797,899 787,905",
        "807,883 809,879 813,881 809,885",
        "781,879 783,877 787,881 783,883",
        "825,875 827,873 829,877 827,879",
        "811,875 813,873 815,877 813,879",
        "773,869 775,871 771,877 769,871",
        "829,869 831,867 833,871 831,873",
        "815,869 817,867 819,871 817,873",
        "775,863 777,865 775,871 773,869",
        "833,863 835,861 837,865 835,867",
        "819,863 821,861 823,865 821,867",
        "817,859 819,861 817,867 815,865",
        "777,857 779,855 781,859 779,861",
        "785,847 787,849 783,855 781,849",
        "827,845 831,847 829,855 825,851",
        "817,841 819,855 813,857 813,869 795,883 791,883 783,875 793,871 793,863 797,857 799,845 797,843 807,839",
        "815,839 817,837 821,839 819,841",
        "787,837 789,839 787,847 785,845",
        "823,837 831,835 839,843 835,847",
        "843,835 845,833 847,837 845,839",
        "811,833 813,831 815,835 813,837",
        "815,829 819,827 821,831 817,833",
        "777,827 779,829 777,835 775,833",
        "791,823 793,825 791,837 789,835",
        "825,821 829,825 827,831 823,827",
        "795,819 797,823 793,825 791,823",
        "747,817 751,819 749,827",
        "781,815 783,817 781,825 779,823",
        "811,811 821,821 819,827 809,813",
        "801,813 803,811 817,827 813,829",
        "795,809 799,815 797,819 793,817",
        "791,803 795,801 797,805 793,807",
        "787,799 791,797 793,801 791,803",
        "729,799 739,807 735,809",
        "713,781 719,789 719,833 725,833 727,845 721,881 703,895 703,903 683,907 683,911 621,937 619,933 643,909 675,865",
        "775,733 777,731 781,733 779,735",
        "687,717 691,719 689,729",
        "1615,713 1619,717 1617,723 1613,721",
        "1517,705 1523,711 1521,717",
        "683,705 687,707 685,715 681,711",
        "1611,703 1613,713 1609,711",
        "727,701 731,703 729,735",
        "735,681 739,687 739,695 755,739 773,773 781,783 779,789 757,759 741,727 739,727 743,759 741,761 743,787 741,789 739,787 735,733 731,715 733,709 731,697",
        "817,651 819,667 813,691 811,689 811,667",
        "1487,631 1495,639 1495,651 1485,637",
        "1583,623 1587,627 1585,633 1581,631",
        "1395,625 1397,623 1401,629 1399,631",
        "1389,617 1391,615 1397,623 1395,625",
        "1383,609 1385,607 1389,613 1387,615",
        "1389,607 1391,605 1393,609 1391,611",
        "1379,605 1383,603 1385,607 1383,609",
        "1385,601 1387,599 1389,603 1387,605",
        "1511,595 1515,607 1511,619",
        "829,587 831,589 829,597 827,595",
        "1373,587 1375,585 1377,589 1375,591",
        "1507,579 1509,593 1505,591",
        "827,573 831,579 829,587 825,581",
        "1349,573 1355,571 1381,603 1379,605",
        "1555,553 1567,583 1569,607 1555,579",
        "1499,547 1507,567 1505,577 1497,557",
        "1327,537 1345,557 1343,561 1335,555 1325,541",
        "1517,531 1523,537 1521,543 1515,535",
        "637,531 639,537 631,547 633,533",
        "649,511 651,517 639,533 637,529",
        "1257,511 1261,509 1271,517 1267,519",
        "1489,507 1499,519 1497,523 1487,513",
        "673,483 675,497 663,535 665,509 661,509 651,527 649,523",
        "1221,479 1225,477 1233,485 1229,487",
        "539,465 531,479 529,475",
        "1527,451 1533,459 1531,465 1525,459",
        "1511,427 1523,439 1521,455 1509,433",
        "609,423 593,435 587,433 603,421",
        "607,421 615,413 623,415 613,423",
        "657,405 659,409 647,423 649,411",
        "637,407 627,415 621,413 631,405",
        "669,387 671,393 659,407 659,399 651,397",
        "1499,371 1519,387 1515,423 1503,409 1505,399 1495,375",
        "1525,353 1535,355 1535,373",
        "511,317 517,311 559,299 599,299 649,321 663,351 633,333 581,315 539,313 515,321",
        "707,279 711,293 707,295 701,329 693,341 691,323",
        "1519,271 1523,275 1521,283",
        "1505,247 1511,251 1517,269 1525,319 1523,345 1505,317",
        "1499,227 1503,231 1499,243",
        "663,219 669,289 685,343 691,347 689,361 693,365 675,385 677,373 673,363 681,357 659,307 649,271 651,231",
        "627,197 631,205 627,231",
        "789,193 793,189 801,191 799,195",
        "813,189 819,185 827,187 825,191",
        "1455,171 1471,179 1475,187 1467,251 1463,251 1463,241 1461,251 1465,253 1461,271 1455,269 1457,259 1447,267 1413,245 1435,207 1443,183",
        "1517,163 1517,175 1513,171",
        "767,151 773,157 769,163 775,167 743,205 705,281 697,285 671,253 669,241 673,231 689,211 691,201 715,177 713,173 729,155",
        "1019,57 1009,61 999,73 999,83 987,99 933,93 917,101 857,179 787,191 781,187 789,179 785,169 807,147 807,153 811,149 813,153 823,141 819,139 823,129 883,83 925,63 955,55 1013,53",
        "1131,21 1189,23 1255,39 1291,55 1317,75 1311,77 1285,61 1279,61 1293,71 1299,73 1297,77 1283,73 1261,73 1285,75 1293,79 1315,83 1319,87 1337,91 1389,117 1437,167 1431,169 1421,179 1423,181 1417,183 1419,185 1417,187 1411,187 1417,189 1419,185 1435,177 1433,175 1439,171 1443,173 1443,179 1421,221 1409,235 1411,237 1401,239 1391,233 1363,203 1325,171 1273,137 1251,129 1243,123 1237,123 1213,113 1205,113 1199,109 1171,105 1105,105 1103,107 1049,107 1047,105 1037,107 1031,105 1031,107 1041,111 1045,109 1047,111 1095,111 1115,107 1117,109 1131,107 1163,109 1167,107 1177,111 1193,111 1241,127 1289,151 1325,175 1349,195 1379,227 1373,229 1365,223 1363,225 1349,217 1347,219 1413,251 1465,287 1493,315 1521,355 1525,357 1525,361 1533,369 1545,395 1553,405 1549,409 1553,413 1551,417 1541,407 1539,409 1531,395 1535,393 1547,405 1511,369 1489,353 1457,337 1451,331 1443,329 1427,317 1445,335 1473,371 1509,431 1513,445 1525,467 1525,473 1529,477 1529,485 1541,519 1541,531 1549,565 1545,567 1537,555 1539,549 1533,535 1531,521 1519,519 1501,493 1459,457 1451,443 1453,439 1457,441 1455,437 1451,441 1445,433 1447,429 1453,433 1451,431 1453,423 1433,405 1429,395 1419,393 1411,385 1393,359 1381,349 1455,451 1489,527 1489,535 1493,539 1493,547 1501,567 1501,577 1505,585 1505,597 1509,607 1509,627 1513,643 1509,679 1501,661 1503,651 1499,631 1491,625 1493,619 1491,623 1481,613 1477,603 1461,585 1457,573 1439,553 1437,547 1425,539 1421,543 1407,511 1421,555 1425,581 1435,619 1435,641 1433,643 1427,615 1423,611 1421,617 1415,617 1413,615 1415,613 1409,607 1397,601 1393,591 1395,587 1383,581 1377,559 1369,553 1371,551 1353,531 1349,521 1347,523 1345,519 1341,521 1327,515 1281,463 1253,451 1227,427 1225,421 1227,419 1223,419 1213,411 1251,457 1279,483 1313,529 1311,531 1303,529 1259,503 1195,449 1225,495 1295,587 1289,575 1291,565 1287,567 1273,549 1275,551 1273,555 1267,549 1263,541 1265,539 1271,545 1261,533 1265,537 1263,541 1251,525 1253,523 1259,529 1241,515 1241,511 1237,509 1239,503 1247,505 1265,519 1301,537 1307,543 1319,549 1325,549 1339,563 1337,561 1341,559 1345,563 1341,569 1343,571 1341,569 1343,567 1349,569 1349,573 1381,607 1403,639 1399,633 1401,629 1411,643 1419,649 1433,673 1439,691 1443,697 1449,699 1451,697 1447,695 1447,669 1443,653 1441,659 1439,657 1437,645 1439,633 1431,597 1437,591 1439,583 1437,581 1441,579 1477,623 1505,669 1509,681 1511,681 1513,659 1515,657 1517,659 1517,697 1511,703 1509,711 1505,695 1501,693 1499,687 1473,725 1467,739 1467,747 1457,753 1457,757 1447,769 1437,777 1407,781 1403,797 1399,799 1397,817 1373,865 1373,871 1389,903 1391,953 1389,955 1385,951 1379,951 1349,989 1343,1001 1319,1019 1309,1031 1299,1035 1295,1041 1271,1051 1265,1059 1259,1059 1257,1063 1247,1065 1221,1079 1215,1085 1211,1095 1207,1097 1203,1113 1199,1115 1193,1129 1185,1137 1167,1135 1153,1121 1147,1109 1141,1105 1139,1091 1131,1083 1115,1075 1109,1069 1091,1063 1065,1047 1059,1047 1057,1043 1047,1045 1089,1099 1097,1125 1093,1129 1091,1127 1087,1129 1061,1115 1033,1093 1027,1091 1029,1079 1021,1057 1029,1045 1027,1043 1029,1039 1019,1005 1013,997 1011,987 983,971 977,975 969,989 955,1003 955,1007 939,1029 935,1041 931,1045 929,1043 929,1037 941,1013 967,975 969,963 939,933 925,925 919,911 891,867 891,863 879,859 883,857 865,841 869,845 867,849 833,821 837,825 837,829 833,831 827,821 829,815 831,817 827,811 825,811 823,823 819,819 819,807 815,801 815,789 811,775 813,703 819,683 819,661 827,633 827,623 831,617 835,583 839,587 841,607 835,613 835,619 837,613 843,613 847,629 833,547 835,543 833,525 835,475 827,531 829,551 827,565 829,567 825,571 823,567 821,595 815,601 815,619 811,623 811,639 807,647 809,649 807,677 799,703 799,711 793,715 789,723 791,725 785,731 775,729 771,733 763,719 771,711 771,707 765,705 765,691 761,685 761,677 755,661 757,633 753,621 753,603 751,605 747,603 745,593 743,595 739,591 739,571 741,569 739,585 735,591 733,613 727,619 729,625 725,631 727,635 719,641 715,655 709,649 701,657 703,659 701,663 705,667 705,691 709,695 711,703 709,705 715,715 713,721 719,731 719,737 715,739 703,725 697,703 695,707 693,705 695,691 693,677 695,675 691,669 693,667 691,665 693,655 689,649 691,635 681,615 681,603 673,577 673,565 675,563 675,531 687,497 689,499 693,463 691,459 697,451 699,437 719,401 721,391 705,415 697,435 691,441 675,447 665,459 657,457 649,467 645,465 667,419 691,383 691,379 719,341 719,319 731,275 731,267 735,261 739,235 747,217 755,207 777,199 805,195 813,191 833,191 849,187 861,191 861,187 867,181 871,181 873,187 869,191 869,225 867,227 863,219 863,229 867,231 865,233 867,239 869,237 869,197 873,189 873,181 869,177 877,169 883,153 895,139 903,123 923,103 931,99 961,99 1025,115 1029,119 1037,119 1053,127 1033,117 1029,111 1023,111 1021,109 1025,107 1013,97 1015,93 1001,91 1013,71 1039,51 1061,43 1077,33 1101,25",
        "869,677 865,681 867,683 869,681 871,683",
        "909,663 917,661 925,663 925,661",
        "941,653 949,659 945,653",
        "1459,627 1457,631 1465,639 1473,661 1465,687 1471,679 1473,657",
        "1259,599 1245,601 1231,609 1225,607 1245,593 1197,623 1189,635 1203,623 1213,619 1215,623 1209,627 1239,607",
        "1227,609 1219,615 1215,613 1223,607",
        "1107,585 1131,617 1139,621 1135,609 1125,605",
        "1281,581 1275,573 1271,577 1265,575",
        "765,477 751,523 747,525 747,531 753,517 757,549 753,549 753,541 757,601 757,515",
        "885,397 887,475 889,467 893,471 893,483 889,495 883,499 885,525 881,531 879,525 875,553 871,563 867,631 855,637 851,637 849,633 851,643 853,639 863,639 867,645 867,671 867,641 863,637 867,633 867,615 869,613 871,617 873,613 875,581 883,553 883,541 887,533 885,525 891,515 891,511 889,515 887,513 887,499 891,493 893,495 891,507 893,497 899,493 905,515 913,531 915,541 913,537 915,529 949,601 947,605 945,603 965,633 967,635 965,633 967,629 981,647 1015,681 1011,683 1007,679 1001,679 995,673 993,665 977,649 991,665 989,667 985,665 987,667 985,669 991,673 989,675 981,673 983,679 981,677 987,675 1003,683 1007,687 1003,689 1007,691 1005,689 1011,687 1015,695 1013,693 1019,687 1021,689 1019,697 1023,699 1031,697 1025,689 1029,681 1031,685 1029,681 1027,683 1023,679 1025,675 1027,677 1025,673 1023,677 1019,673 1021,667 1023,669 1021,665 1019,669 1015,665 1017,659 1019,661 1017,657 1015,661 1011,657 1013,651 1015,653 1001,621 1003,625 1001,631 995,621 997,615 999,617 995,609 1003,605 1025,635 1023,637 1013,627 1073,687 1067,681 1069,679 1093,703 1091,701 1097,699 1099,701 1097,705 1109,715 1117,719 1115,717 1119,715 1123,723 1121,721 1123,719 1129,721 1127,725 1129,727 1127,725 1133,723 1143,731 1163,739 1139,691 1139,685 1135,681 1135,675 1137,673 1139,675 1137,671 1135,675 1131,671 1129,661 1135,659 1127,653 1125,645 1119,643 1121,637 1123,639 1117,627 1115,629 1111,623 1113,621 1115,623 1117,619 1123,619 1125,623 1123,625 1121,623 1129,627 1127,631 1125,629 1127,631 1131,629 1143,645 1141,649 1133,641 1143,653 1141,655 1143,647 1167,671 1167,665 1169,663 1171,665 1169,661 1167,663 1163,661 1163,653 1169,649 1165,651 1163,649 1165,647 1163,649 1159,647 1161,639 1155,635 1157,631 1159,633 1157,627 1153,629 1159,643 1151,651 1143,645 1125,619 1121,617 1099,585 1099,581 1083,565 1077,555 1091,583 1091,591 1099,607 1099,613 1101,609 1107,617 1105,623 1103,619 1111,637 1121,673 1129,683 1127,687 1123,685 1127,691 1125,699 1121,701 1115,699 1097,683 1091,681 1083,669 1079,671 1075,663 1067,659 1065,653 1055,645 1053,639 1047,637 1047,633 1035,627 1021,609 1013,607 1011,597 1005,591 1005,587 995,581 993,573 979,557 973,543 955,525 959,541 965,547 965,553 981,583 997,629 1025,683 1023,685 1009,671 997,641 993,637 987,639 979,631 1005,661 1003,665 971,633 961,617 963,613 965,615 961,609 959,613 955,609 959,605 957,599 949,591 945,575 941,573 935,557 937,553 931,549 933,547 927,541 929,537 927,541 917,521 913,519 913,511 909,507 909,499 901,483 897,463 899,459 891,435",
        "1157,737 1159,735 1163,737 1161,739",
        "1151,733 1153,731 1159,733 1157,735",
        "1109,713 1111,711 1115,713 1113,715",
        "1117,711 1119,709 1131,713 1145,727 1143,729 1131,723",
        "1113,709 1115,707 1119,709 1117,711",
        "1103,709 1107,707 1111,711 1107,713",
        "1097,705 1099,703 1103,705 1101,707",
        "1087,697 1091,695 1093,699 1091,701",
        "1021,697 1023,695 1027,697 1025,699",
        "1081,693 1083,691 1087,693 1085,695",
        "1135,689 1137,687 1139,691 1137,693",
        "1077,689 1081,687 1083,691 1081,693",
        "1063,677 1067,675 1069,679 1067,681",
        "1059,673 1063,671 1065,675 1063,677",
        "1125,669 1127,667 1131,673 1129,675",
        "1055,669 1059,667 1061,671 1059,673",
        "1051,665 1055,663 1057,667 1055,669",
        "1125,659 1127,661 1125,667 1123,665",
        "1047,661 1051,659 1053,663 1051,665",
        "1043,657 1047,655 1049,659 1047,661",
        "1155,657 1157,651 1161,655 1157,659",
        "1039,653 1043,651 1045,655 1043,657",
        "1125,647 1127,649 1125,655 1123,653",
        "1035,649 1039,647 1041,651 1039,653",
        "1031,645 1035,643 1037,647 1035,649",
        "1009,641 1011,643 1009,649 1007,647",
        "1035,641 1037,639 1041,641 1039,643",
        "1027,641 1031,639 1033,643 1031,645",
        "1033,637 1035,635 1037,639 1035,641",
        "1023,637 1027,635 1029,639 1027,641",
        "1005,633 1007,635 1005,641 1003,639",
        "1113,631 1123,651 1121,659 1111,639",
        "1115,631 1117,629 1119,633 1117,635",
        "1001,631 1003,629 1005,633 1003,635",
        "1109,623 1111,625 1109,633 1107,631",
        "959,625 963,623 965,627 963,629",
        "1017,619 1019,617 1025,625 1023,627",
        "957,619 959,617 961,621 959,623",
        "951,613 955,611 957,615 955,617",
        "1111,609 1113,607 1115,611 1113,613",
        "949,607 951,605 953,609 951,611",
        "1105,603 1107,601 1111,607 1107,609",
        "953,603 955,601 957,605 955,607",
        "1101,597 1103,595 1107,601 1105,603",
        "991,595 993,593 995,597 993,599",
        "1097,591 1099,589 1101,593 1099,595",
        "987,585 991,591 989,595 985,591",
        "947,585 949,587 947,593 945,591",
        "1093,585 1095,583 1099,589 1097,591",
        "991,577 1011,605 1009,607 1001,601 989,583",
        "873,577 875,595 871,613 869,611 869,591",
        "987,569 991,573 989,579 985,575",
        "983,563 985,565 983,571 981,569",
        "877,555 879,567 875,569 873,565",
        "903,495 905,507 901,503",
        "895,473 899,479 897,491 893,489",
        "1077,389 1097,439 1095,441 1101,461 1113,487 1117,505 1129,535 1141,595 1151,623 1151,617 1141,595 1133,549 1125,527 1125,519 1121,513 1123,503 1127,507 1127,515 1131,521 1131,525 1119,489 1123,495 1121,505 1113,489 1115,481 1119,485 1115,479 1117,473 1123,479 1121,477 1123,473 1163,515 1181,529 1179,533 1191,543 1189,541 1191,537 1197,541 1195,545 1197,547 1195,545 1201,543 1215,553 1209,555 1201,549 1221,563 1213,557 1219,555 1227,561 1225,563 1227,567 1241,575 1239,573 1245,571 1259,581 1279,585 1291,591 1287,587 1273,585 1261,579 1255,573 1257,571 1255,573 1247,569 1249,567 1243,567 1235,563 1233,559 1219,553 1215,549 1217,545 1207,539 1201,529 1197,529 1189,521 1183,519 1177,511 1155,497 1121,459 1115,461 1113,455 1109,453 1109,447 1101,441 1091,421 1093,415",
        "1233,569 1235,567 1239,569 1237,571",
        "1227,565 1229,563 1233,565 1231,567",
        "1111,471 1113,483 1109,479",
        "1107,461 1109,471 1105,469",
        "1081,61 1051,71 1063,73",
        "1383,17 1405,13 1401,23 1415,39 1415,47 1439,49 1459,61 1481,81 1489,97 1501,145 1499,201 1503,205 1497,229 1489,213 1499,251 1495,309 1463,279 1471,267 1477,189 1483,199 1483,153 1467,93 1407,51 1383,41 1441,75 1467,97 1459,131 1443,137 1429,149 1393,117 1335,81 1323,69 1327,65 1321,59 1335,47 1361,37 1379,39 1359,31",
        "1405,13 1419,11 1413,15"
    ]),
    asukaInk(196.0, 94.0, 44.0, 0, [
        "367,1955 373,1955 401,1985 413,1979 411,1967 397,1943",
        "433,1903 477,1877 509,1865 519,1875 533,1903 541,1907 531,1877 529,1883 511,1865 495,1865 485,1859 477,1861",
        "399,1761 409,1771 445,1847 453,1857 461,1855 443,1829 407,1761",
        "1495,1647 1489,1663 1491,1671 1491,1661 1497,1657",
        "625,1567 633,1607 649,1641",
        "1339,1557 1339,1561 1345,1561 1399,1513 1417,1507 1467,1561 1487,1573 1485,1577 1497,1589 1501,1609 1495,1581 1465,1535 1459,1535 1461,1531 1455,1529 1457,1525 1425,1497 1405,1499 1405,1505 1397,1503 1399,1507 1359,1543 1351,1543",
        "1409,1485 1395,1471 1389,1471 1395,1475 1393,1479 1383,1475 1371,1487 1347,1529 1373,1503",
        "613,1469 609,1497 611,1537 615,1527 619,1545",
        "863,1415 879,1437 885,1479 903,1515 927,1541 957,1563 947,1555 945,1545 939,1545 937,1541 943,1539 935,1537 939,1533 935,1525 927,1523 925,1519 931,1517 923,1515 921,1511 925,1509 919,1507 923,1501 913,1497 913,1483 909,1485 909,1475 903,1475 905,1467 901,1469 891,1451 885,1451 885,1443 875,1427 883,1429",
        "899,1399 893,1405 893,1427 935,1501 947,1475 943,1447 913,1403",
        "499,1373 493,1381 473,1383 471,1379 463,1385 441,1429 435,1461 431,1457 423,1481 409,1557 409,1611 411,1605 419,1629 423,1581 435,1513 441,1505 439,1499 445,1495 447,1479 461,1453 459,1449 497,1385",
        "1709,1329 1695,1339 1697,1345 1707,1347 1701,1335",
        "1715,1327 1725,1329 1731,1339 1747,1347 1735,1329",
        "1679,1127 1671,1135 1671,1145 1687,1185 1727,1233 1751,1241 1757,1227 1757,1203 1749,1177 1715,1141 1693,1129",
        "1533,1043 1549,1133 1555,1217 1551,1125 1541,1099 1545,1091 1539,1077 1543,1075",
        "725,955 697,947 695,943 701,939 683,939 669,945 647,973 659,977 691,975 715,965",
        "613,901 521,967 569,939",
        "713,811 707,831 699,839 695,831 693,849 689,853 687,847 687,855 683,855 679,867 651,905 657,909 651,917 679,905 691,891 707,853",
        "683,775 677,789 671,791 669,805 665,809 663,805 665,813 657,825 655,819 657,829 645,851 617,883 617,897 663,825",
        "1645,683 1643,695 1653,725 1681,783 1789,949 1879,1063 1927,1063 1919,1037 1831,901 1819,891 1751,801 1805,877 1811,893 1709,785",
        "1525,599 1535,661 1557,721 1593,795 1637,869 1635,875 1619,859 1601,833 1549,781 1521,741 1543,813 1581,893 1633,975 1723,1075 1795,1131 1795,1065 1815,1063 1797,1043 1803,1057 1795,1051 1791,1055 1775,1037 1775,1029 1739,989 1679,905 1681,901 1725,959 1765,1003 1677,865 1609,719 1603,717 1601,697 1579,647 1555,613 1557,603 1553,613 1565,677 1563,685 1555,677 1543,643 1533,629",
        "609,367 593,377 555,421 575,401 597,389 587,391 585,387",
        "661,363 649,355 625,359 631,363 599,385",
        "545,307 577,309 569,305 589,303",
        "1479,219 1479,251 1471,281 1489,297 1493,239 1493,267 1487,291 1477,271",
        "1535,189 1511,203 1505,225 1523,259 1527,281 1573,405 1635,529 1635,413 1591,323 1597,325 1629,367 1649,411 1687,411 1665,351 1601,251 1645,293 1667,329 1707,375 1727,409 1731,401 1715,347 1675,287 1633,249 1563,209 1629,215 1635,221 1649,221 1709,241 1747,259 1743,261 1751,261 1705,217 1647,187 1631,183 1567,183",
        "1721,239 1725,237 1739,251 1733,253",
        "1437,183 1433,181 1381,219 1405,235",
        "1465,179 1453,177 1437,213 1417,245 1443,261 1449,261 1465,225 1471,187",
        "1637,103 1603,105 1573,117 1533,151 1533,167 1529,167 1527,159 1523,179 1539,177 1571,145 1627,117 1619,113 1623,105",
        "659,445 659,447 737,365 741,367 727,395 727,401 723,403 725,413 717,427 717,437 709,453 709,463 705,469 705,479 701,487 701,529 699,531 701,593 713,643 715,597 723,577 727,557 739,537 739,531 747,515 747,509 751,505 751,499 767,461 767,455 775,447 777,451 765,497 765,515 761,535 761,573 765,595 765,615 773,647 773,657 791,699 799,619 807,591 807,581 811,575 811,567 823,527 831,463 837,453 841,455 839,567 843,575 843,583 847,587 847,603 849,591 853,599 861,601 861,617 863,607 861,595 865,593 865,575 871,545 871,531 875,521 875,507 879,497 879,469 881,467 881,399 875,347 875,327 877,325 881,327 881,337 885,347 885,369 889,379 891,411 895,419 897,439 905,465 909,469 917,499 921,503 923,513 957,581 973,607 987,623 989,621 985,615 985,607 983,609 981,607 981,597 977,595 977,585 971,581 967,571 969,567 967,571 963,565 965,563 961,557 961,551 953,539 951,525 947,519 935,473 937,469 945,477 953,497 975,533 1015,583 1079,643 1117,671 1085,591 1085,579 1081,571 1077,569 1077,563 1069,551 1073,543 1091,567 1083,535 1055,457 1057,447 1061,449 1083,505 1115,569 1133,595 1137,605 1139,605 1125,535 1121,529 1109,487 1097,463 1097,455 1093,449 1087,425 1067,377 1067,373 1071,371 1105,423 1141,465 1193,511 1241,547 1265,559 1265,555 1261,553 1261,547 1225,501 1217,487 1213,485 1191,449 1175,429 1181,427 1223,469 1259,497 1293,517 1283,505 1285,503 1289,505 1281,491 1239,449 1219,423 1197,403 1203,399 1245,423 1287,453 1323,487 1303,463 1305,457 1309,459 1343,493 1377,533 1425,605 1421,573 1403,515 1379,463 1367,447 1369,439 1433,511 1465,555 1495,607 1499,621 1505,629 1503,633 1505,615 1501,611 1501,587 1497,577 1497,567 1493,561 1489,539 1481,517 1473,503 1473,497 1469,495 1469,489 1447,447 1425,415 1413,403 1409,393 1405,391 1371,341 1373,339 1379,341 1449,395 1507,457 1503,443 1505,441 1509,447 1509,441 1507,443 1505,441 1501,423 1493,413 1493,409 1475,379 1447,343 1423,319 1415,307 1391,295 1379,285 1375,285 1373,279 1375,277 1383,279 1425,299 1469,327 1497,349 1503,349 1501,343 1505,341 1521,363 1521,359 1517,357 1509,341 1505,339 1485,311 1455,283 1425,263 1421,263 1409,253 1389,243 1381,243 1379,239 1359,231 1353,225 1329,213 1325,209 1333,207 1339,211 1353,213 1367,221 1337,189 1313,171 1303,167 1289,155 1249,135 1199,117 1155,111 1093,113 1091,115 1035,113 1075,131 1081,137 1079,141 1075,137 1069,137 1053,129 975,105 933,103 921,109 911,119 885,155 881,177 877,183 873,215 873,247 869,251 859,233 853,203 849,195 845,203 843,201 841,203 821,203 813,199 811,203 793,203 795,205 779,211 771,211 769,209 773,207 765,207 769,211 767,213 757,211 757,215 753,219 751,217 745,231 741,257 729,297 725,317 725,337 719,345 719,351 711,357 711,361 695,381 695,385 687,395 687,401 685,403 683,401 685,411 677,427",
        "1003,59 971,57 939,63 877,91 827,131 831,139 793,183 857,175 881,139 925,91 957,89 985,93 987,79 997,67 995,61",
        "1379,57 1357,63 1367,49 1351,63 1359,65",
        "1269,33 1277,39 1295,41",
        "1059,29 1037,33 1021,43 1035,43",
        "1009,83 1013,87 1047,67 1091,55 1091,61 1063,77 1039,101 1177,101 1229,113 1281,137 1331,171 1369,205 1397,193 1431,165 1383,119 1345,99 1297,83 1233,73 1233,67 1287,69 1255,55 1265,51 1281,57 1271,49 1201,29 1131,25 1087,33 1035,57"
    ]),
    asukaInk(84.0, 158.0, 99.0, 0, [
        "885,1169 885,1177 921,1209 1061,1289 1115,1379 1149,1409 1181,1391 1261,1315 1417,1279 1443,1269 1457,1253 1457,1179 1439,1177 1247,1237 1181,1319 1167,1329 1153,1329 1133,1307 1111,1247 1095,1223 979,1155 909,1109 903,1115"
    ]),
    asukaInk(208.0, 33.0, 30.0, 0, [
        "1247,2027 1233,2065 1225,2119 1249,2103 1251,2107 1225,2137 1185,2255 1175,2323 1187,2329 1209,2311 1215,2315 1201,2345 1183,2367 1293,2367 1269,2285 1261,2277 1263,2249 1255,2131 1251,2121 1253,2105 1259,2107 1267,2171 1269,2137 1257,2033 1253,2035",
        "1261,2095 1265,2099 1261,2109 1249,2103",
        "525,1975 509,1981 499,1993 463,2013 437,2041 443,2051 437,2057 415,2055 407,2059 387,2085 375,2129 387,2131 411,2119 449,2093 481,2063 527,2009 531,1985",
        "667,1955 625,1965 581,1985 577,1993 565,1995 539,2019 503,2061 499,2073 493,2075 461,2133 429,2215 405,2309 401,2367 593,2367 597,2279 577,2225 581,2223 617,2245 591,2185 591,2175 649,2267 645,2275 629,2261 597,2245 609,2287 623,2311 621,2367 703,2367 651,2257 637,2193 637,2179 641,2177 637,2173 641,2163 637,2133 643,2097 641,2081 645,2053 651,2051 653,2013 669,1967",
        "541,1915 531,1907 515,1877 495,1875 495,1871 431,1909 425,1907 431,1895 431,1899 423,1897 389,1913 383,1907 359,1929 367,1939 403,1929 423,1969 433,1975 445,1975 507,1943",
        "761,1827 753,1827 711,1873 701,1877 691,1889 685,1889 651,1921 645,1921 609,1955 615,1949 615,1955 653,1941 689,1943 743,1867 753,1877 757,1891 763,1891 765,1879 771,1881 773,1877",
        "1481,1685 1473,1691 1443,1677 1417,1677 1355,1709 1317,1721 1265,1717 1205,1687 1205,1703 1223,1723 1223,1729 1263,1761 1305,1775 1353,1779 1397,1769 1427,1751 1457,1725 1461,1711",
        "153,1559 147,1565 149,1577 179,1645 285,1779 357,1883 367,1893 411,1883 415,1887 411,1895 453,1871 463,1861 447,1857 403,1769 393,1767 397,1765 359,1765 337,1757 291,1707 205,1591 187,1573",
        "1721,1531 1709,1543 1703,1573 1707,1567 1713,1571 1715,1555 1725,1541",
        "745,1483 747,1489 739,1493 735,1503 731,1561 739,1597 759,1641 785,1663 785,1669 795,1671 821,1691 843,1701 897,1707 961,1689 989,1671 1003,1651 1009,1649 1011,1621 965,1569 1011,1623 1009,1647 967,1659 891,1661 835,1631 789,1591 755,1569 745,1555 743,1517 747,1485 763,1455",
        "97,1323 81,1323 81,1329 69,1331 49,1351 37,1353 27,1367 27,1381 57,1405 71,1403 83,1363 93,1349",
        "767,1415 769,1425 781,1427 823,1405 857,1401 887,1417 891,1401 901,1393 921,1407 949,1451 951,1475 941,1495 941,1509 953,1533 951,1537 1017,1617 1023,1641 1069,1617 1073,1619 1061,1659 1023,1723 1031,1735 1067,1747 1111,1753 1151,1751 1157,1745 1157,1731 1143,1679 1149,1651 1153,1647 1175,1669 1187,1671 1191,1661 1213,1639 1281,1603 1333,1549 1331,1545 1343,1537 1347,1519 1361,1495 1385,1467 1395,1465 1407,1481 1417,1481 1415,1485 1425,1485 1441,1495 1477,1531 1483,1543 1493,1545 1495,1541 1491,1495 1479,1455 1455,1403 1457,1397 1471,1401 1475,1397 1475,1371 1451,1321 1449,1307 1439,1301 1313,1325 1275,1337 1231,1381 1169,1431 1155,1437 1135,1437 1097,1397 1063,1337 1039,1305 919,1237 893,1217 869,1213 847,1229 813,1269 813,1307 817,1305 817,1311 831,1301 835,1303 803,1343",
        "1077,1443 1087,1437 1117,1435 1137,1449 1141,1465 1133,1487 1133,1517 1139,1501 1155,1483 1147,1479 1147,1465 1157,1453 1175,1449 1201,1457 1205,1463 1203,1497 1169,1517 1173,1525 1187,1527 1193,1533 1193,1543 1189,1547 1143,1545 1137,1521 1107,1535 1079,1531 1065,1513 1067,1475 1071,1469 1073,1473",
        "381,1197 367,1193 365,1187 371,1181 355,1181 353,1177 361,1173 353,1173 353,1167 347,1171 347,1167 315,1191 315,1215 297,1219 291,1211 263,1229 261,1239 267,1241 261,1245 287,1231 381,1203 377,1201",
        "1347,1111 1299,1135 1273,1139 1267,1133 1265,1109 1211,1161 1177,1181 1161,1185 1157,1191 1161,1219 1187,1225 1185,1275 1189,1279 1201,1273 1205,1261 1233,1223 1309,1199 1343,1181 1367,1161 1371,1143",
        "825,1065 809,1075 785,1131 771,1187 769,1229 777,1255 787,1263 823,1225 835,1223 845,1211 849,1215 847,1211 859,1199 867,1151 873,1137 873,1119",
        "1563,1065 1563,1111 1567,1113 1577,1185 1579,1305 1595,1311 1611,1307 1625,1323 1631,1363 1639,1381 1643,1441 1657,1441 1651,1399 1663,1363 1681,1343 1683,1347 1661,1379 1661,1401 1675,1411 1679,1381 1685,1363 1695,1351 1683,1349 1693,1337 1685,1345 1681,1343 1703,1323 1729,1319 1729,1325 1737,1327 1745,1339 1743,1335 1747,1333 1763,1349 1773,1371 1777,1409 1777,1399 1781,1401 1791,1383 1795,1363 1793,1291 1777,1193 1773,1197 1763,1179 1747,1165 1761,1195 1763,1225 1753,1245 1739,1245 1691,1197 1667,1147 1667,1133 1677,1123 1689,1123 1733,1149 1721,1137 1721,1131 1687,1099 1669,1097 1615,1075 1625,1085 1619,1087 1583,1065",
        "645,1051 639,1075 619,1109 629,1101 627,1113 643,1093 647,1079",
        "1339,1031 1327,1033 1307,1061 1329,1055 1333,1045 1339,1043",
        "1477,1017 1463,1019 1461,1041 1475,1097 1479,1213 1473,1313 1493,1351 1511,1405 1521,1407 1539,1379 1547,1337 1549,1189 1545,1131 1525,1035 1511,1031 1505,1023",
        "1371,979 1359,991 1349,1017 1345,1019 1345,1043 1351,1049 1357,1063 1357,1073 1353,1083 1353,1103 1361,1119 1385,1147 1385,1151 1371,1169 1375,1173 1391,1173 1399,1169 1401,1171 1405,1167 1413,1167 1419,1161 1439,1157 1437,1153 1443,1143 1443,1091 1439,1083 1441,1073 1437,1069 1439,1067 1433,1047 1421,1033 1397,1013 1387,985 1379,979",
        "751,947 745,941 739,941 735,937 699,933 721,939 733,953 729,959 719,967 695,977 677,981 655,981 643,973 643,967 661,947 673,939 669,939 665,931 651,931 649,935 631,943 615,957 611,957 603,965 593,969 591,973 577,981 553,1001 501,1053 493,1067 491,1063 473,1093 461,1105 457,1103 459,1097 447,1097 425,1109 417,1107 419,1109 415,1113 409,1113 407,1117 403,1117 405,1119 401,1121 401,1153 409,1187 409,1199 405,1205 397,1209 387,1209 381,1213 371,1213 365,1217 355,1217 351,1221 329,1225 313,1233 295,1237 263,1253 265,1255 261,1267 265,1271 291,1271 299,1267 315,1267 325,1263 343,1263 355,1259 379,1259 399,1255 515,1251 539,1247 557,1237 597,1175 593,1169 593,1163 563,1165 549,1161 531,1149 519,1133 517,1103 537,1047 559,1025 587,1011 611,1011 615,1015 609,1019 617,1019 641,1039 643,1045 637,1035 641,1031 653,1047 653,1085 641,1115 629,1129 631,1141 637,1143 677,1125 695,1119 703,1119 709,1115 721,1115 745,1133 753,1135 757,1131 763,1131 775,1087 791,1051 789,1043 791,1041 759,997 749,967",
        "671,187 645,187 643,203 647,211 657,213 671,197",
        "747,183 713,183 695,203 691,217 679,229 675,249 687,265 697,269 709,261 711,253 713,257 713,249 729,225 737,203 745,197",
        "1333,67 1417,135 1431,137 1431,141 1443,131 1459,105 1457,93 1435,81 1433,75 1419,73 1395,57 1377,61 1377,65 1349,69 1351,55 1347,55",
        "1451,35 1447,41 1467,59 1481,61 1489,45 1489,35 1481,27 1465,27"
    ]),
    asukaInk(57.0, 0.0, 0.0, 0, [
        "763,2341 767,2367 771,2367",
        "1327,2333 1325,2351 1317,2357 1319,2367 1327,2367",
        "667,2245 669,2259 697,2317 725,2365 735,2367 707,2315 709,2311 717,2321 689,2271 683,2275 685,2263 681,2267",
        "735,2239 761,2331 755,2291",
        "1185,2207 1141,2267 1049,2367 1059,2367 1079,2339 1167,2241",
        "243,2115 229,2161 239,2141",
        "469,2091 437,2123 375,2217 363,2245 361,2241 363,2247 357,2257 367,2239 371,2253 369,2233 375,2225 379,2227 377,2233 383,2233 371,2367 383,2367 379,2347 379,2269 387,2227 419,2169 433,2155 435,2141",
        "249,2091 253,2113 245,2161 235,2185 227,2191 221,2185 223,2195 239,2213 261,2251 269,2255 281,2253 289,2259 307,2259 309,2263 327,2263 329,2267 343,2263 339,2255 335,2259 333,2255 303,2251 291,2245 295,2237 323,2233 337,2215 365,2109 369,2109 371,2095 357,2125 331,2221 325,2227 263,2231 241,2193 241,2169 245,2155 249,2155 249,2137 253,2137 253,2101 257,2101 257,2109 265,2111 259,2091",
        "1225,2021 1171,2061 1205,2041",
        "1267,1973 1251,1993 1265,1975 1267,1979",
        "545,1927 529,1945 527,1959 533,1961 543,1945 541,1941 547,1939",
        "1395,1925 1393,1941 1389,1941 1389,1961 1393,1943 1399,1997 1397,2041 1383,2059 1383,2067 1341,2143 1337,2129 1339,2145 1347,2151 1351,2255 1367,2367 1369,2355 1365,2351 1349,2195 1347,2135 1399,2035 1401,1993",
        "795,1905 805,1925 827,1949",
        "867,1857 849,1861 855,1867",
        "795,1749 783,1763 781,1789 775,1767 775,1785 787,1817 821,1849 851,1853 861,1845 867,1829 857,1773 821,1751",
        "795,1749 825,1755 857,1791 863,1809 863,1837 853,1849 827,1845 791,1805 785,1781 799,1757 809,1759 797,1755 791,1759 789,1755",
        "833,1739 865,1769 877,1793 875,1781 863,1763",
        "1449,1749 1405,1781 1355,1795 1299,1791 1265,1777 1233,1757 1215,1739 1201,1715 1211,1739 1227,1753 1223,1757 1163,1701 1185,1739 1251,1795 1233,1823 1195,1861 1179,1867 1169,1865 1125,1831 1163,1867 1159,1873 1165,1871 1167,1875 1147,1889 1069,1913 1035,1941 1037,1947 1033,1951 1027,1945 1033,1927 1023,1951 1019,1949 1015,1927 1013,1963 993,2019 985,2027 975,2029 935,2015 901,1995 915,2007 975,2033 967,2037 967,2045 959,2051 933,2047 961,2071 945,2109 933,2191 925,2207 925,2223 909,2267 909,2283 885,2367 891,2365 897,2353 903,2357 901,2367 907,2367 915,2329 923,2315 923,2301 927,2299 939,2245 955,2201 975,2089 983,2077 991,2077 987,2079 987,2073 1001,2071 1013,2075 1063,2055 1051,2059 1001,2059 995,2055 1007,2039 1021,2037 1009,2031 1011,2021 1019,2009 1035,1959 1051,1933 1075,1915 1173,1883 1187,1889 1181,1881 1269,1793 1271,1797 1279,1793 1329,1803 1365,1799 1387,1791 1391,1797 1393,1793 1395,1799 1391,1801 1389,1815 1345,1873 1339,1871 1341,1861 1337,1863 1319,1851 1293,1851 1277,1859 1269,1857 1267,1863 1249,1867 1235,1883 1227,1899 1225,1923 1229,1929 1217,1933 1213,1927 1225,1941 1275,1935 1295,1939 1319,1927 1315,1925 1345,1893 1395,1817 1403,1821 1405,1831 1397,1881 1391,1889 1395,1891 1411,1791 1405,1793 1401,1783",
        "917,2265 923,2259 927,2261 925,2267",
        "927,2243 931,2245 929,2253 925,2251",
        "957,2117 961,2149 957,2163 947,2175 943,2171 947,2125 953,2125",
        "963,2075 971,2073 973,2079 967,2081",
        "985,2039 981,2053 993,2059 979,2077 963,2065 965,2055",
        "1013,1989 1017,2005 1003,2023 1001,2011",
        "1029,1949 1033,1957 1019,1979 1019,1959",
        "1297,1927 1285,1939 1279,1935",
        "1341,1885 1343,1893 1323,1915 1321,1909",
        "1175,1869 1171,1879 1169,1871",
        "1333,1863 1329,1889 1291,1927 1279,1929 1295,1915 1277,1927 1241,1929 1233,1923 1229,1907 1237,1887 1265,1863 1295,1853 1317,1853",
        "1403,1791 1405,1795 1399,1803 1397,1799",
        "1233,1777 1239,1773 1245,1781 1241,1783",
        "1221,1767 1227,1765 1239,1773 1233,1777",
        "1745,1671 1721,1699 1733,1691 1745,1677",
        "83,1639 81,1721 83,1717 85,1751 87,1747 89,1763 95,1767 93,1775 95,1771 125,1839 161,1875 167,1873 165,1879 183,1887 167,1867 167,1861 157,1855 155,1841 159,1865 137,1847 111,1803 95,1761 83,1707",
        "1509,1603 1503,1659 1479,1711 1489,1693 1493,1693 1507,1651",
        "353,1593 363,1615 365,1633 371,1633 375,1669 381,1663 383,1671 379,1673 387,1673 385,1687 389,1681 387,1671 375,1657 379,1653",
        "1727,1553 1685,1669 1677,1675 1653,1671 1623,1671 1619,1675 1619,1695 1625,1677 1631,1681 1629,1695 1633,1681 1641,1683 1641,1693 1653,1681 1657,1685 1657,1701 1661,1689 1669,1681 1673,1683 1663,1727 1683,1687 1705,1613 1729,1559",
        "1637,1675 1661,1675 1653,1679",
        "441,1547 435,1575 435,1613",
        "1791,1543 1777,1589 1749,1649 1717,1689 1695,1709 1693,1705 1695,1709 1685,1721 1707,1707 1751,1655 1783,1581",
        "1413,1491 1405,1491 1381,1507 1347,1539 1381,1507",
        "1693,1465 1703,1471 1717,1471 1735,1463 1719,1467 1719,1463",
        "1195,1463 1189,1459 1163,1459 1167,1461 1165,1465 1175,1465 1183,1471 1185,1481 1147,1507 1143,1533 1173,1531 1159,1531 1153,1517 1165,1505 1193,1495 1197,1481",
        "469,1455 455,1483 445,1523",
        "1095,1443 1103,1445 1093,1449 1105,1453 1111,1459 1111,1467 1087,1495 1081,1485 1085,1477 1083,1455 1075,1485 1077,1521 1087,1523 1083,1525 1115,1525 1129,1455 1121,1447",
        "1109,1481 1109,1511 1099,1519 1089,1513 1089,1507 1099,1489",
        "1753,1431 1729,1453 1711,1453 1691,1437 1715,1461 1715,1457 1735,1451",
        "887,1427 929,1505 909,1461",
        "1807,1389 1797,1403 1791,1401 1779,1447 1757,1487 1731,1551 1743,1533 1791,1423 1803,1409",
        "677,1389 663,1427 653,1487 657,1587 681,1673 711,1709 711,1717 739,1745 689,1679 671,1633 659,1585 659,1469",
        "9,1377 5,1381 5,1403 9,1403 19,1433 67,1519 77,1549 93,1571 93,1579 103,1587 111,1609 145,1661 145,1675 151,1673 259,1807 327,1907 327,1915 297,1949 301,1983 303,1979 321,2019 337,2021 325,2013 321,2005 325,2001 337,2017 375,2005 381,2013 379,2023 395,2021 393,2027 399,2029 397,2055 373,2089 399,2053 401,2035 409,2027 405,2025 407,2021 459,1993 453,1991 411,2011 409,2007 383,2009 375,2005 415,1987 409,1987 365,2007 341,2011 329,1997 321,1969 359,1951 317,1965 317,1979 311,1983 307,1979 303,1951 333,1913 275,1823 185,1713 105,1591 83,1539 41,1471 39,1459 11,1403",
        "321,1993 327,1999 323,2003 317,1997",
        "1711,1351 1693,1371 1687,1389 1693,1421 1687,1427 1685,1399 1689,1433 1691,1425 1697,1431 1693,1421 1697,1383 1715,1359 1697,1383 1693,1381 1693,1371 1701,1367",
        "1691,1381 1695,1383 1693,1395 1689,1391",
        "1719,1345 1715,1349 1741,1349 1749,1355 1751,1365 1747,1369 1753,1375 1753,1405 1745,1427 1751,1415 1755,1427 1753,1403 1759,1405 1759,1413 1761,1405 1757,1367 1745,1351 1733,1345",
        "1559,1321 1549,1363 1545,1413 1529,1457 1527,1453 1523,1459 1519,1457 1511,1431 1507,1439 1503,1435 1495,1409 1503,1485 1503,1537 1507,1547 1507,1583 1499,1581 1505,1595 1509,1509 1515,1503 1515,1489 1523,1491 1545,1417 1557,1343 1565,1329 1597,1325 1611,1337 1627,1441 1627,1457 1621,1467 1627,1461 1629,1447 1631,1463 1589,1513 1573,1527 1571,1523 1583,1509 1561,1533 1557,1583 1563,1675 1561,1879 1589,1879 1593,1875 1593,1885 1599,1887 1595,1877 1609,1823 1595,1861 1587,1861 1597,1825 1581,1873 1561,1875 1567,1675 1565,1591 1561,1589 1559,1547 1631,1465 1633,1435 1615,1327 1609,1321 1563,1327",
        "669,1301 637,1343 647,1337",
        "133,1285 101,1343 73,1425 71,1451 79,1493 91,1509 129,1537 203,1571 297,1701 343,1751 355,1757 411,1753 415,1761 419,1749 417,1753 411,1737 407,1737 407,1727 405,1731 401,1729 403,1719 401,1723 397,1721 401,1713 399,1707 397,1713 393,1709 395,1697 391,1707 401,1725 403,1741 385,1753 353,1749 309,1707 291,1675 281,1669 265,1639 245,1619 243,1609 213,1573 173,1547 155,1543 151,1547 139,1541 121,1525 101,1515 81,1493 73,1459 73,1427 77,1415 85,1413 97,1367 113,1339 113,1319",
        "243,1243 247,1263 251,1253",
        "229,1221 225,1225 235,1227 233,1235 239,1241 243,1233",
        "479,1369 519,1351 533,1351 581,1321 597,1317 597,1313 679,1273 685,1275 683,1281 685,1275 695,1273 717,1291 733,1319 733,1385 739,1427 717,1487 713,1557 725,1613 741,1641 759,1765 757,1787 757,1771 761,1771 763,1811 763,1763 755,1693 751,1689 753,1673 747,1665 749,1651 765,1675 807,1707 889,1741 905,1767 923,1819 921,1825 909,1831 937,1835 1005,1901 1011,1913 1005,1895 951,1839 959,1819 1009,1803 939,1813 919,1795 903,1751 907,1739 925,1739 953,1729 929,1729 993,1703 1037,1669 1001,1691 989,1693 987,1689 1001,1677 1007,1663 985,1687 965,1699 973,1703 963,1709 951,1705 897,1719 851,1717 807,1699 779,1679 757,1657 733,1621 717,1569 717,1515 727,1487 753,1457 739,1465 733,1457 747,1415 753,1413 755,1397 777,1353 769,1349 785,1301 769,1325 753,1367 743,1357 747,1355 741,1355 739,1327 749,1299 755,1213 747,1251 743,1307 737,1321 711,1279 697,1265 579,1321 539,1345",
        "925,1815 949,1821 939,1823 935,1829",
        "753,1395 755,1401 751,1405 749,1397",
        "877,1175 875,1201 883,1201 1043,1297 1075,1339 1077,1349 1105,1393 1139,1427 1167,1421 1213,1385 1259,1337 1291,1321 1361,1309 1447,1287 1455,1289 1457,1301 1459,1267 1457,1287 1453,1279 1453,1285 1443,1289 1419,1289 1345,1311 1279,1321 1255,1335 1231,1367 1175,1407 1173,1415 1159,1419 1131,1417 1097,1369 1085,1361 1087,1355 1077,1349 1073,1327 1059,1309 1053,1309 1043,1291 973,1251 963,1251 961,1245 949,1243 945,1235 935,1235 933,1227 915,1223 917,1217 889,1199 885,1201",
        "1459,1149 1457,1159 1425,1169 1443,1161 1457,1161 1461,1171",
        "773,1147 759,1163 755,1151 747,1151 719,1129 699,1129 635,1151 611,1175 565,1249 549,1259 343,1273 267,1287 257,1285 251,1265 251,1277 257,1287 271,1287 345,1273 551,1259 571,1245 615,1171 633,1153 703,1129 717,1129 757,1161 757,1207",
        "391,1127 387,1131 389,1141 379,1151 387,1147 391,1151 391,1169",
        "537,1109 535,1121 537,1117 541,1129 549,1137 563,1141 557,1135 561,1131 551,1127",
        "1701,1099 1743,1129 1779,1177 1795,1233 1791,1209 1795,1199 1783,1187 1769,1159 1733,1119",
        "1349,1061 1345,1057 1335,1059 1289,1095 1317,1073 1339,1069 1341,1081 1329,1103 1297,1123 1283,1123 1277,1117 1277,1107 1285,1097 1277,1107 1275,1129 1293,1129 1345,1101 1341,1091 1347,1081",
        "615,1033 603,1027 585,1029 611,1033 607,1037 617,1047 619,1065 617,1077 601,1101 607,1103 605,1109 581,1123 555,1119 541,1101 541,1079 553,1049 567,1035 579,1031 567,1035 553,1049 541,1075 541,1101 551,1117 561,1123 583,1123 609,1107 625,1077 625,1047",
        "1517,1019 1525,1021 1535,1033 1543,1059 1553,1049 1563,1049 1543,1039 1525,1019",
        "635,931 607,945 583,949 569,959 597,951 599,957",
        "1671,837 1703,899 1799,1039 1827,1063 1783,1015 1743,959",
        "1085,827 1085,839 1087,837 1089,841 1089,831",
        "707,785 661,879 611,935 637,913 669,871 695,821",
        "909,663 925,663 925,661",
        "951,651 937,653 937,655 949,659",
        "1193,647 1185,653 1181,661 1187,657 1185,655",
        "989,603 995,617 999,619 997,623 1011,653 1013,651 1015,653 1013,659 1027,687 1025,689 1003,667 997,665 969,633 969,639 991,665 987,667 979,661 975,665 971,661 973,659 967,657 971,659 967,661 979,667 983,665 991,673 983,675 965,665 961,669 973,675 979,675 1029,703 1027,701 1033,699 1031,695 1033,689 1039,701 1047,709 1039,701 1031,683 1027,681 1007,641 1003,625",
        "1023,691 1025,693 1023,699 1021,697",
        "1027,687 1029,685 1031,689 1029,691",
        "1007,685 1013,683 1023,691 1019,693",
        "997,685 999,683 1003,685 1001,687",
        "989,681 991,679 995,681 993,683",
        "973,673 975,671 979,673 977,675",
        "997,671 1001,669 1005,673 1001,675",
        "969,671 971,669 975,671 973,673",
        "1019,669 1021,667 1023,671 1021,673",
        "1015,661 1017,659 1019,663 1017,665",
        "977,647 979,645 989,657 987,659",
        "973,641 975,639 977,643 975,645",
        "1003,635 1005,633 1007,637 1005,639",
        "1143,593 1143,601 1147,607",
        "1309,597 1291,577 1289,579 1297,589 1295,593 1281,585 1259,587 1231,599 1181,633 1191,627 1195,629 1185,639 1199,627 1203,629 1181,647 1201,631 1239,607 1259,599 1245,601 1231,609 1225,607 1247,591 1259,587 1269,587 1275,591 1271,587 1275,585 1303,599 1301,595 1303,591",
        "1207,623 1209,625 1203,629 1201,627",
        "1227,609 1219,615 1215,613 1223,607",
        "1295,585 1297,583 1301,589 1299,591",
        "1625,543 1635,577 1635,563",
        "959,533 977,567 987,595 997,603 1013,627 1073,687 1081,691 1093,703 1097,703 1099,707 1117,719 1121,719 1141,735 1149,739 1147,737 1151,735 1155,743 1157,743 1153,741 1155,739 1165,743 1167,741 1155,721 1157,713 1155,717 1151,713 1153,707 1155,709 1153,705 1151,709 1147,705 1147,701 1151,699 1149,697 1145,699 1139,689 1139,683 1141,681 1143,685 1135,665 1147,659 1171,681 1169,675 1171,673 1175,675 1175,677 1167,657 1171,653 1169,651 1181,641 1165,651 1163,649 1165,645 1171,641 1169,643 1165,641 1169,637 1163,641 1157,631 1157,637 1161,641 1159,649 1165,651 1163,653 1163,659 1167,665 1165,669 1153,657 1153,651 1151,655 1141,645 1139,647 1137,645 1139,641 1129,629 1127,631 1125,629 1127,625 1111,607 1089,575 1105,605 1105,611 1117,635 1123,641 1121,645 1125,649 1125,655 1131,665 1133,661 1137,663 1133,671 1131,669 1139,683 1143,699 1155,719 1157,729 1155,731 1159,733 1149,735 1135,725 1131,727 1115,713 1111,715 1109,713 1111,711 1109,709 1107,711 1105,705 1097,701 1095,703 1069,677 1067,679 1021,633 1023,631 1013,621 1011,623 1009,621 1011,617 989,589 967,543",
        "1157,737 1159,735 1163,737 1161,739",
        "1141,733 1145,731 1147,735 1145,737",
        "1137,673 1139,675 1137,681 1135,679",
        "1163,673 1167,671 1169,675 1167,677",
        "1159,669 1163,667 1165,671 1163,673",
        "1155,665 1159,663 1161,667 1159,669",
        "1151,661 1155,659 1157,663 1155,665",
        "1167,653 1169,655 1165,661 1163,655",
        "1141,657 1147,653 1151,655 1149,659",
        "1165,641 1167,643 1161,647 1159,645",
        "1129,633 1131,631 1133,635 1131,637",
        "1113,615 1121,619 1121,623 1143,653 1139,657 1143,659 1139,663 1127,655 1127,649 1111,619",
        "1131,525 1129,531 1127,527 1129,535 1131,533 1133,535 1131,539 1133,551 1135,549 1139,553 1137,569 1139,563 1143,567 1147,593 1151,599 1149,615 1151,619 1149,615 1151,609 1155,615 1153,625 1157,627",
        "1527,465 1525,465 1531,477 1539,513 1543,519 1549,563 1553,571 1551,573 1543,569 1505,515 1469,479 1475,487 1493,539 1497,541 1495,545 1497,553 1501,555 1499,557 1501,569 1503,565 1505,567 1503,577 1509,589 1507,593 1511,605 1511,625 1515,643 1513,655 1515,657 1509,679 1481,633 1483,635 1481,637 1477,635 1479,629 1477,627 1475,629 1473,627 1475,623 1469,621 1471,617 1423,557 1439,629 1441,667 1445,675 1441,685 1437,683 1437,673 1435,677 1423,655 1413,647 1413,643 1405,635 1403,637 1401,635 1403,631 1393,615 1387,611 1355,571 1349,569 1353,567 1313,521 1287,487 1255,455 1251,453 1287,489 1317,529 1319,535 1313,545 1307,541 1311,539 1305,541 1289,531 1287,533 1271,521 1263,523 1261,517 1257,519 1255,517 1257,513 1237,499 1219,481 1243,517 1251,521 1249,523 1259,529 1257,533 1255,531 1287,573 1291,567 1299,565 1301,561 1305,563 1311,559 1325,559 1335,567 1339,563 1343,571 1347,571 1359,583 1365,585 1365,589 1373,599 1389,613 1387,615 1409,647 1409,689 1409,667 1411,665 1409,647 1411,645 1425,661 1423,667 1417,665 1419,671 1417,689 1419,671 1423,669 1435,699 1423,669 1425,665 1443,699 1441,701 1445,699 1451,701 1447,705 1447,713 1447,705 1463,691 1461,689 1467,683 1449,699 1447,697 1443,645 1453,633 1451,631 1453,629 1463,635 1467,645 1467,639 1461,629 1453,629 1449,637 1443,631 1441,605 1445,595 1449,595 1457,603 1457,607 1477,631 1489,657 1493,659 1497,667 1495,677 1497,677 1497,667 1493,659 1495,657 1505,671 1507,685 1505,687 1499,683 1477,715 1465,739 1465,747 1457,751 1455,757 1441,773 1433,777 1409,777 1405,781 1397,803 1395,817 1371,865 1371,873 1379,883 1387,903 1387,941 1389,943 1387,947 1377,949 1343,999 1335,1003 1305,1031 1275,1049 1271,1049 1255,1061 1223,1075 1209,1091 1203,1109 1185,1135 1181,1137 1169,1135 1155,1121 1139,1089 1131,1081 1045,1031 1029,1015 1027,1023 1021,1013 1019,999 1009,983 1015,981 1033,993 995,969 1003,975 1001,979 983,969 977,973 973,971 973,965 969,959 941,935 947,933 967,953 991,967 959,945 923,909 915,895 911,893 903,875 899,873 891,853 885,851 887,847 883,839 877,837 879,831 877,829 875,831 873,829 875,823 867,819 871,815 861,799 859,801 861,807 855,811 849,805 851,803 841,793 839,795 835,791 837,787 839,789 835,783 829,781 839,795 841,793 851,803 849,805 871,823 873,821 875,823 873,829 879,841 881,839 885,843 883,847 881,845 887,853 885,857 873,851 865,841 841,821 835,821 831,815 833,813 837,817 823,799 827,805 825,809 817,801 817,795 819,793 821,795 817,775 819,761 823,767 825,765 827,767 825,775 827,777 829,773 831,777 819,749 821,741 825,743 833,761 841,771 845,785 855,795 855,797 845,783 843,773 833,761 825,741 817,733 819,753 817,755 813,753 813,729 817,701 821,707 819,719 859,795 851,777 837,757 819,717 821,683 827,653 841,643 845,643 855,669 857,665 859,669 845,623 843,627 841,625 843,613 833,569 831,505 829,537 835,595 831,599 831,617 821,651 823,679 821,681 819,677 811,727 813,729 811,733 813,745 811,773 815,785 813,791 815,803 819,807 817,813 823,823 819,827 781,787 779,779 771,771 747,721 747,715 739,697 739,685 733,671 731,673 733,677 731,701 735,729 735,759 737,775 741,783 739,797 743,801 737,803 733,795 725,789 727,787 723,785 703,755 689,719 691,717 683,701 677,679 679,693 677,703 679,699 683,709 681,715 685,717 685,727 691,731 705,765 733,807 737,809 737,813 751,829 753,827 747,813 745,799 745,773 743,771 745,765 741,757 743,755 741,747 743,745 747,749 749,743 777,789 789,799 791,805 823,839 827,839 835,849 839,847 837,839 845,831 863,847 861,863 857,869 857,879 863,851 865,849 881,857 879,859 885,861 887,865 889,863 897,873 895,875 899,877 911,903 921,915 917,921 899,923 897,921 861,923 855,919 847,919 845,911 851,903 855,883 853,891 847,897 849,899 833,915 827,913 821,915 813,911 809,913 795,909 793,905 813,889 833,855 809,891 791,907 747,905 745,901 767,871 783,841 787,819 781,839 759,881 741,901 735,905 699,907 689,913 673,915 673,917 701,915 707,911 785,911 813,919 839,921 845,925 859,925 877,935 875,937 879,943 849,975 851,977 849,985 845,989 843,987 845,989 843,995 817,1035 807,1059 809,1065 809,1059 823,1039 839,1007 859,981 903,935 911,929 933,929 935,933 943,937 949,947 957,953 961,963 937,997 903,1065 897,1071 885,1095 883,1109 887,1113 885,1117 887,1115 889,1117 887,1139 895,1103 905,1083 913,1075 943,1109 975,1135 1011,1159 1021,1161 1025,1169 1031,1173 1027,1167 1029,1163 1049,1183 1081,1199 1101,1213 1125,1257 1143,1301 1159,1315 1167,1315 1193,1289 1201,1285 1205,1275 1213,1267 1207,1271 1203,1281 1181,1303 1173,1307 1157,1305 1155,1309 1151,1299 1151,1269 1149,1269 1149,1289 1147,1291 1145,1287 1143,1297 1139,1275 1129,1265 1133,1263 1121,1243 1117,1241 1119,1235 1115,1227 1109,1225 1109,1219 1105,1213 1095,1207 1087,1197 1083,1199 1069,1187 1067,1189 1043,1171 1037,1163 1027,1161 1015,1147 1003,1123 1003,1117 1027,1095 1039,1105 1051,1111 1053,1109 1067,1121 1097,1129 1093,1105 1089,1097 1085,1095 1085,1089 1073,1077 1075,1067 1071,1059 1075,1057 1119,1079 1121,1077 1133,1093 1137,1089 1141,1097 1141,1107 1151,1115 1155,1125 1167,1137 1187,1137 1193,1131 1193,1127 1201,1121 1207,1097 1211,1097 1233,1075 1237,1075 1251,1065 1265,1061 1271,1053 1273,1055 1295,1041 1299,1041 1303,1033 1317,1029 1315,1027 1317,1023 1329,1015 1335,1005 1341,1007 1353,983 1369,965 1371,959 1379,953 1387,959 1391,957 1397,969 1427,999 1431,1017 1435,1021 1433,1025 1439,1033 1439,1047 1443,1043 1447,1047 1449,1061 1449,1045 1445,1027 1439,1015 1439,1007 1433,995 1429,993 1431,991 1427,987 1429,983 1439,991 1437,995 1439,993 1449,1011 1443,997 1445,991 1473,1001 1499,1015 1513,1017 1467,961 1435,889 1425,855 1425,865 1429,867 1433,889 1437,893 1441,909 1453,931 1453,937 1477,975 1477,979 1481,981 1481,985 1495,1003 1491,1007 1465,977 1477,995 1475,999 1431,977 1413,977 1397,963 1391,953 1393,949 1389,941 1389,905 1379,875 1373,867 1387,839 1389,829 1395,823 1397,807 1403,803 1405,795 1415,789 1413,785 1415,783 1417,785 1415,783 1417,779 1439,775 1461,751 1465,753 1469,777 1473,783 1477,805 1485,823 1485,831 1497,859 1497,865 1501,871 1505,889 1509,893 1509,901 1513,905 1517,921 1521,925 1529,949 1545,981 1573,1019 1539,965 1527,935 1523,931 1523,925 1503,873 1499,855 1495,851 1491,833 1487,829 1487,821 1483,817 1483,807 1479,803 1479,795 1475,789 1475,781 1471,777 1471,767 1467,763 1465,749 1469,733 1477,717 1485,709 1485,705 1495,695 1501,695 1503,701 1507,703 1509,717 1511,703 1517,697 1515,695 1519,685 1515,671 1513,579 1519,545 1525,547 1527,553 1533,557 1557,591 1553,581 1551,567 1553,561 1547,539 1549,531 1543,519 1545,517",
        "889,1105 893,1111 889,1117",
        "1031,1033 1087,1099 1095,1115 1087,1127 1029,1089 1031,1077 1025,1065 1025,1051 1031,1045",
        "939,1009 941,1011 897,1097 893,1093 895,1091 893,1087 897,1085 895,1081 913,1047 923,1035 935,1011",
        "943,1001 945,1007 941,1011 939,1005",
        "949,989 951,997 945,1003 943,995",
        "983,981 1001,983 1005,989 1011,991 1013,1005 1027,1033 1027,1039 1021,1051 1023,1077 1027,1087 1003,1113 997,1113 1009,1139 1007,1143 1005,1141 991,1143 985,1135 979,1135 977,1131 963,1123 929,1093 921,1083 919,1073 939,1033 947,1029 945,1027 949,1019 947,1017",
        "965,981 967,979 971,981 969,983",
        "957,979 959,983 951,991 949,989",
        "1001,979 1007,977 1009,981 1007,983",
        "973,971 975,977 971,979 969,975",
        "851,975 853,971 857,973 853,977",
        "961,971 963,969 965,973 963,975",
        "879,943 881,941 885,945 881,947",
        "937,931 939,929 943,931 941,933",
        "929,923 933,921 935,925 933,927",
        "841,911 843,915 839,917 837,915",
        "921,907 931,917 929,923 919,911",
        "913,901 915,899 919,905 917,907",
        "911,897 913,895 915,899 913,901",
        "907,891 909,889 911,893 909,895",
        "903,883 905,881 907,885 905,887",
        "899,877 901,875 903,879 901,881",
        "895,869 897,867 899,871 897,873",
        "891,863 893,861 895,865 893,867",
        "889,851 891,859 887,861 885,859",
        "855,839 857,837 861,839 859,841",
        "851,835 855,833 857,837 855,839",
        "841,827 845,825 849,829 845,831",
        "837,823 841,821 843,825 841,827",
        "829,815 839,827 833,835 829,823 825,821",
        "857,811 865,809 869,815 865,817",
        "827,809 829,807 831,811 829,813",
        "831,783 833,781 835,785 833,787",
        "815,775 819,779 817,795 813,781",
        "825,771 827,769 829,773 827,775",
        "821,755 823,757 821,763 819,761",
        "741,705 741,719 737,711",
        "737,689 739,717 735,721 733,691",
        "855,659 857,661 855,667 853,665",
        "851,657 853,655 855,659 853,661",
        "849,651 851,649 853,653 851,655",
        "1487,643 1495,653 1493,659 1485,649",
        "845,637 847,635 849,639 847,641",
        "1441,641 1443,633 1449,637",
        "829,627 831,629 829,639 827,637",
        "1439,615 1443,623 1441,635 1437,627",
        "839,613 845,635 843,639 847,641 835,643 837,645 825,657 823,651 827,645 831,645 829,639 835,615",
        "833,603 837,601 839,605 835,609",
        "1435,597 1439,601 1437,615 1433,609",
        "1439,591 1443,593 1441,601 1437,599",
        "1441,585 1449,589 1443,593",
        "1429,571 1437,579 1433,587 1427,579",
        "1349,573 1351,571 1355,573 1353,575",
        "1337,561 1341,559 1351,565 1343,567",
        "1335,551 1337,549 1341,553 1337,555",
        "1293,539 1295,537 1301,539 1337,563 1333,565 1319,557 1311,559 1309,557 1313,553 1299,543 1295,543",
        "1265,523 1269,521 1277,527 1273,529",
        "1253,515 1267,527 1275,529 1301,545 1311,555 1295,563 1297,565 1295,567 1291,565 1285,567 1271,549 1271,545 1251,521",
        "1483,495 1517,535 1509,565 1505,555 1501,555 1497,535 1479,499",
        "693,447 669,483 625,567 597,667 589,631 589,677 591,673 599,699 613,609 637,551 659,519 663,525 657,559 661,607 663,537 675,487",
        "1099,441 1109,477 1113,475 1115,477 1111,481 1113,485 1115,483 1119,485 1117,491 1115,489 1117,497 1119,493 1123,497 1121,503 1119,501 1121,509 1125,507 1123,497 1113,475 1117,471 1129,487 1165,523 1171,523 1173,525 1171,527 1197,547 1201,547 1203,551 1249,579 1251,583 1247,585 1255,579 1265,583 1227,563 1185,533 1183,535 1153,505 1151,509 1147,505 1149,503 1147,505 1143,501 1145,499 1143,501 1139,497 1141,493 1111,461",
        "1239,573 1241,571 1245,573 1243,575",
        "1233,569 1235,567 1239,569 1237,571",
        "887,415 887,453 891,445 893,453 889,457 893,459 895,485 887,497 889,501 885,515 885,533 881,537 875,555 869,601 871,633 869,635 867,633 865,637 859,637 867,641 869,679 865,683 867,685 869,683 871,689 871,643 877,639 871,641 869,649 867,637 871,633 885,635 875,635 871,631 871,609 875,591 875,573 883,547 883,535 887,531 889,519 887,517 891,511 893,497 891,495 895,491 901,495 913,535 917,539 917,545 937,591 945,595 945,603 953,609 951,611 961,621 959,623 965,631 967,629 951,605 945,601 947,599 945,591 941,589 915,531 915,525 911,521 911,515 895,473 893,443 889,441",
        "937,587 939,585 941,589 939,591",
        "871,587 873,585 875,589 873,591",
        "933,579 935,577 937,581 935,583",
        "929,571 931,569 933,573 931,575",
        "925,561 927,559 931,565 927,567",
        "923,549 925,551 923,557 921,555",
        "1437,325 1499,407 1517,449 1521,447 1523,461 1521,431 1505,417 1493,391 1451,335",
        "583,319 633,339 635,345 625,349 625,353 651,349 623,331",
        "1609,227 1671,277 1647,253",
        "805,145 713,145 711,149 689,149 693,151 657,157 661,159 635,175 627,191 625,221 631,263 649,313 621,305 651,321 677,377 661,393 615,413 599,425 593,423 587,433 529,469 527,489 525,485 559,455 637,407 651,403 633,435 637,439 631,439 633,447 625,463 643,429 685,373 691,377 677,401 717,341 717,335 695,359 691,355 721,257 701,291 691,327 683,313 677,313 667,285 667,237 693,193 721,161 735,151 749,151 737,151 737,147 783,151 787,155 779,169",
        "683,345 687,347 685,357 681,353",
        "681,333 683,341 679,347 677,339",
        "695,321 699,325 697,331 693,329",
        "655,229 663,247 661,281 667,279 663,303 663,285 659,289 653,275 651,249",
        "715,149 713,159 699,177 693,177 695,169 671,209 635,249 631,241 631,205 637,177 651,167 675,159 697,157 697,165 703,149",
        "1635,123 1597,135 1575,149 1543,181 1521,191 1555,179 1553,173 1593,139 1625,123",
        "1233,123 1289,149 1325,175 1273,139",
        "1023,113 993,101 931,95 911,109 859,181 767,197 759,195 763,187 751,199 743,217 755,205 775,197 861,183 877,165 881,151 901,123 931,97 961,97",
        "931,59 911,63 865,87 829,121 875,85",
        "1047,43 1029,51 981,47 935,57 977,49 1009,49 1021,53 1021,61 1025,61",
        "1051,43 1109,21 1169,19 1215,25 1255,37 1303,59 1319,73 1313,63 1323,53 1305,59 1287,47 1231,27 1171,19 1169,15 1111,19",
        "1435,1 1425,7 1421,5 1411,11 1385,17 1341,41 1363,33 1375,35 1425,63 1431,69 1439,71 1467,93 1473,121 1477,127 1477,135 1481,141 1483,181 1479,185 1471,175 1435,159 1423,149 1439,165 1445,177 1453,169 1459,169 1481,189 1481,193 1483,189 1485,191 1483,197 1489,211 1491,203 1495,209 1491,215 1499,235 1499,307 1501,311 1499,313 1493,311 1461,279 1469,265 1473,201 1473,217 1469,231 1469,259 1465,269 1459,275 1455,275 1449,269 1435,263 1407,243 1391,235 1349,193 1329,177 1385,229 1383,233 1379,233 1413,249 1465,285 1511,335 1513,341 1525,355 1525,359 1537,373 1545,391 1549,393 1547,395 1559,413 1557,417 1515,375 1469,343 1457,339 1471,347 1497,369 1513,377 1533,397 1537,405 1539,469 1549,501 1549,511 1553,517 1551,523 1557,535 1555,539 1559,543 1559,553 1565,565 1565,573 1569,579 1569,587 1577,609 1577,617 1589,647 1591,663 1605,689 1603,691 1605,695 1609,697 1607,699 1613,717 1615,715 1617,717 1615,721 1619,731 1625,737 1623,739 1647,791 1611,703 1611,697 1607,693 1607,687 1603,683 1603,675 1599,671 1595,649 1591,645 1591,639 1583,621 1583,613 1575,593 1575,583 1571,577 1563,541 1555,519 1555,511 1547,491 1547,481 1543,475 1541,459 1543,413 1545,411 1565,431 1567,427 1535,365 1537,353 1531,349 1527,323 1529,299 1525,297 1525,287 1521,281 1521,273 1513,247 1505,235 1499,231 1501,229 1499,227 1501,213 1499,207 1501,205 1503,209 1503,205 1517,193 1513,193 1511,189 1515,185 1515,177 1523,155 1543,133 1559,121 1591,105 1581,105 1579,109 1573,109 1571,113 1553,123 1531,143 1523,155 1517,151 1519,145 1515,143 1515,127 1515,151 1511,165 1509,163 1509,143 1507,147 1499,139 1497,123 1489,101 1489,89 1487,93 1485,83 1483,85 1475,75 1485,91 1499,147 1499,197 1493,199 1485,185 1485,151 1481,145 1481,135 1477,131 1477,115 1473,113 1469,93 1463,91 1449,77 1449,73 1433,69 1443,65 1449,67 1455,65 1457,61 1463,71 1471,73 1449,55 1427,43 1417,41 1401,23 1403,19 1417,11 1427,11 1435,7 1471,5 1453,5 1451,1",
        "1505,243 1515,255 1523,303 1527,305 1527,353 1503,319 1501,247",
        "1495,213 1499,215 1497,227 1493,223",
        "1487,195 1491,197 1489,205 1485,203",
        "1367,27 1387,17 1397,17 1407,33 1387,43 1369,33 1377,29",
        "1451,5 1437,5 1447,1"
    ]),
    asukaInk(178.0, 142.0, 141.0, 0, [
        "487,1857 495,1863 511,1863 523,1877 529,1877 523,1865 521,1869 511,1863 519,1861 501,1863 489,1859 495,1857",
        "1605,1853 1597,1883 1607,1861",
        "817,1797 819,1811 827,1817",
        "679,1643 697,1685 699,1681",
        "1109,1485 1093,1505 1093,1511 1103,1513 1101,1507 1093,1505 1101,1497 1105,1505",
        "1749,1371 1711,1435 1715,1443 1731,1439 1747,1421 1751,1405",
        "1737,1359 1717,1361 1701,1379 1695,1399 1697,1429 1723,1395 1741,1363",
        "523,1353 495,1365 505,1369",
        "1703,1337 1707,1345 1733,1341 1721,1329 1711,1329 1721,1331",
        "539,1099 541,1111 561,1127 587,1125 559,1125 543,1111",
        "579,1045 563,1057 557,1071 555,1097 565,1111 577,1109",
        "605,1039 591,1043 589,1107 607,1093 615,1077 617,1053",
        "1367,921 1361,925 1353,945 1333,975 1335,979 1333,981 1331,979 1333,983 1325,995 1347,973 1361,953 1369,929",
        "1347,907 1341,911 1305,957 1251,1013 1287,991 1323,955 1339,931 1333,939 1331,935 1327,937 1325,933 1345,909 1347,915 1341,927 1347,915",
        "1311,965 1289,989 1265,1005 1261,1003 1291,973 1295,977 1309,963",
        "1305,957 1307,955 1309,959 1307,961",
        "1311,951 1313,955 1309,957 1307,955",
        "1319,951 1321,949 1323,953 1321,955",
        "1129,857 1125,857 1121,863 1125,865 1129,863",
        "1127,857 1129,861 1125,865 1121,861",
        "811,813 821,827 819,821",
        "1081,809 1081,825 1069,845 1065,861 1077,873 1091,877 1075,861 1075,845 1081,825 1083,845 1079,851 1079,859 1093,873 1107,881 1107,873 1091,851 1091,829",
        "1085,825 1091,831 1089,845 1093,857 1107,875 1105,881 1089,869 1079,857",
        "949,785 957,787 977,781 967,785 951,785 949,781",
        "917,777 929,783 935,783 937,779",
        "927,779 929,777 933,779 931,781",
        "993,769 971,775 987,771 989,773 981,779 991,775",
        "1407,763 1413,767 1403,763 1385,815 1403,765",
        "819,763 821,789 829,805 849,827 881,855 885,855 871,825 839,799 827,783",
        "873,845 877,843 879,847 877,849",
        "873,835 875,837 873,845 869,841",
        "869,825 871,827 869,835 867,833",
        "863,821 865,819 867,823 865,825",
        "851,815 853,813 857,815 855,817",
        "829,789 831,791 827,797 825,791",
        "823,775 827,781 825,787 821,783",
        "821,743 821,749 833,779 841,791 859,807 859,803 843,785 839,771",
        "847,795 849,793 857,801 853,803",
        "839,787 843,785 847,791 845,793",
        "835,781 839,779 841,783 839,785",
        "835,771 837,773 835,779 833,777",
        "981,749 979,753 975,753 973,747 965,743 965,735 959,735 961,741 959,745 953,745 949,739 941,739 941,747 943,743 949,747 943,753 943,757 949,763 943,757 943,753 949,749 959,759 971,761 977,757",
        "961,749 963,747 965,751 963,753",
        "1303,719 1297,717 1281,723 1257,721 1255,727 1287,729 1303,723",
        "1301,721 1299,725 1287,729 1263,729 1257,725 1259,723 1283,723 1291,719",
        "1329,705 1323,707 1325,705 1329,707 1325,713 1319,715 1317,713 1319,709 1315,715 1323,715 1329,709",
        "957,691 961,711 971,715 979,715 985,711 985,703 975,693 965,689",
        "957,691 965,689 977,695 985,703 985,709 975,715 965,713 959,705",
        "1495,673 1443,757 1427,767 1443,757",
        "1421,671 1413,717 1423,679 1433,703 1419,721 1429,729 1435,717 1427,729 1419,719 1435,701",
        "1013,667 1013,673 1023,683",
        "1305,671 1301,669 1301,663 1299,663 1299,671 1295,675 1297,677 1285,685 1275,683 1271,685 1269,679 1261,679 1257,689 1261,683 1265,687 1255,695 1251,695 1241,681 1245,689 1255,697 1255,701 1265,711 1273,715 1289,713 1283,715 1269,713 1255,701 1255,697 1261,691 1267,691 1269,701 1285,703 1293,699 1305,683",
        "1505,657 1509,677 1509,657",
        "951,657 983,673 989,673",
        "821,717 829,737 853,777 897,865 933,919 969,951 1005,975 1025,985 1051,1003 1079,1015 1151,1055 1167,1059 1181,1055 1209,1039 1233,1019 1299,953 1327,921 1355,881 1383,823 1383,819 1379,833 1345,897 1313,937 1251,1001 1221,1029 1193,1049 1173,1057 1155,1055 1153,1053 1159,1051 1155,1049 1145,1051 1143,1049 1149,1047 1147,1045 1137,1047 1135,1045 1141,1043 1135,1041 1125,1033 1121,1033 1111,1025 1087,1013 1045,983 989,949 973,937 927,889 911,863 869,769 867,757 863,751 863,741 855,735 859,731 903,765 905,761 895,751 889,739 895,725 909,711 911,699 891,719 889,715 899,701 913,691 917,695 915,715 917,693 913,691 903,697 885,719 883,727 885,735 901,757 897,761 863,733 851,727 855,721 867,723 867,719 857,713 863,707 857,709 853,705 853,689 847,673 849,661 869,705 867,707 869,705 863,695 845,645 829,653",
        "1113,1033 1115,1031 1119,1033 1117,1035",
        "1105,1029 1107,1027 1113,1029 1111,1031",
        "1091,1021 1093,1019 1097,1021 1095,1023",
        "1077,1013 1079,1011 1083,1013 1081,1015",
        "1069,1009 1071,1007 1075,1009 1073,1011",
        "1061,1005 1063,1003 1067,1005 1065,1007",
        "1053,1001 1055,999 1061,1001 1059,1003",
        "1045,997 1047,995 1053,997 1051,999",
        "1039,993 1041,991 1045,993 1043,995",
        "1031,989 1033,987 1039,989 1037,991",
        "1025,985 1031,983 1033,987 1031,989",
        "1019,981 1021,979 1027,981 1025,983",
        "1013,977 1015,975 1021,977 1019,979",
        "1005,973 1007,971 1015,973 1013,975",
        "999,969 1001,967 1007,969 1005,971",
        "993,965 995,963 1001,965 999,967",
        "979,957 987,955 993,957 995,961 989,963",
        "969,949 975,947 981,955 979,957",
        "959,941 963,939 969,945 965,947",
        "955,937 959,935 961,939 959,941",
        "933,915 935,913 937,917 935,919",
        "929,909 931,907 933,911 931,913",
        "925,905 927,903 929,907 927,909",
        "921,899 923,897 925,901 923,903",
        "917,893 919,891 921,895 919,897",
        "915,883 917,885 915,891 913,889",
        "909,879 911,877 913,881 911,883",
        "905,873 907,871 909,875 907,877",
        "903,863 905,865 903,871 901,869",
        "899,855 901,857 899,863 897,861",
        "895,849 897,851 895,857 893,855",
        "889,845 891,843 893,847 891,849",
        "885,837 887,835 889,839 887,841",
        "883,827 885,829 883,835 881,833",
        "877,821 879,819 881,823 879,825",
        "873,813 875,811 877,815 875,817",
        "869,807 871,805 873,809 871,811",
        "865,799 867,797 869,801 867,803",
        "861,791 863,789 865,793 863,795",
        "857,783 859,781 861,785 859,787",
        "831,727 833,729 831,735 829,733",
        "887,719 889,721 887,729 885,727",
        "827,717 829,719 827,727 825,725",
        "849,717 855,713 865,717 867,721 859,723",
        "827,675 829,677 829,711 827,713 825,711 825,677",
        "831,653 833,655 831,667 829,665",
        "845,651 847,653 845,661 843,659",
        "833,651 835,649 841,651 839,653",
        "839,649 841,645 845,647 841,651",
        "921,641 947,647 977,659 961,651",
        "875,641 873,643 873,697 875,701 879,701 875,697 875,673 879,661 879,651 875,645 889,643 911,651 899,645",
        "853,641 861,671 867,679 863,655 865,645 863,641",
        "1155,639 1151,643 1155,645 1149,649 1157,643",
        "1459,633 1445,645 1451,671 1449,695 1461,687 1469,667 1467,649",
        "1457,633 1461,639 1453,641",
        "1195,627 1167,645 1165,649 1183,639",
        "1117,621 1129,653 1137,657 1141,653",
        "1125,633 1139,649 1135,657 1129,651 1123,637",
        "839,615 835,621 831,643 841,639 843,635 839,627",
        "837,623 841,635 835,641 833,633",
        "1449,597 1445,597 1443,605 1445,631 1459,625 1465,629 1477,669 1465,691 1449,705 1451,733 1445,735 1445,741 1451,735 1449,707 1463,695 1475,675 1485,677 1491,667 1495,669",
        "1471,631 1479,641 1475,653 1469,641",
        "1465,621 1471,627 1469,633 1463,625",
        "1447,613 1449,623 1455,623 1447,631",
        "1451,603 1455,617 1447,609",
        "1287,599 1269,589 1259,589 1247,593 1241,599 1219,611 1215,615 1251,597 1261,599 1239,609 1207,629 1169,657 1177,679 1181,683 1183,689 1181,693 1151,663 1145,661 1137,665 1165,727 1187,757 1185,759 1141,737 1085,699 1023,641 999,609 997,611 1041,701 1059,721 1057,723 1011,693 979,677 973,677 969,673 933,661 929,657 925,657 927,661 925,665 909,665 907,663 913,659 919,659 905,661 893,667 889,671 911,665 921,667 891,683 881,695 897,679 911,671 923,667 945,667 951,671 969,675 971,679 983,683 1001,699 1009,719 1007,721 993,709 995,719 993,715 995,709 1005,721 1009,721 1009,715 1005,709 1007,703 1019,715 1053,731 1015,703 995,693 989,687 991,685 1021,699 1063,727 1039,697 1015,647 1019,645 1031,667 1083,717 1123,747 1173,775 1131,735 1135,733 1187,761 1185,753 1165,727 1141,677 1141,671 1143,669 1167,691 1145,667 1149,663 1187,699 1183,695 1181,683 1169,659 1185,647 1187,649 1179,659 1179,663 1183,665 1193,651 1223,621 1235,615 1237,617 1211,643 1199,665 1197,675 1203,677 1209,687 1221,663 1221,657 1239,639 1213,661 1201,675 1199,665 1211,643 1235,619 1249,611 1261,609 1253,609 1245,613 1243,611 1245,607 1279,597",
        "1125,731 1127,729 1131,731 1129,733",
        "1111,723 1117,721 1125,727 1119,729",
        "1089,707 1091,705 1095,707 1093,709",
        "1209,669 1211,671 1205,677 1203,675",
        "1191,647 1193,651 1181,663 1179,659",
        "1015,635 1019,639 1015,647 1013,645",
        "1009,631 1011,629 1015,635 1011,637",
        "1237,613 1239,611 1243,613 1241,615",
        "1251,595 1259,589 1269,589 1277,595 1275,597 1259,595 1253,597",
        "1285,577 1287,583 1283,585 1287,585 1297,593",
        "1291,569 1291,575 1327,615 1345,623 1323,611 1291,573 1297,567 1321,561 1325,565 1315,569 1315,575 1335,597 1359,615 1353,623 1349,623 1361,617 1365,619 1357,629 1349,629 1349,631 1361,639 1375,641 1361,657 1357,669 1347,681 1341,679 1347,663 1347,651 1337,641 1317,631 1319,637 1317,681 1319,673 1319,637 1317,633 1319,631 1331,639 1337,657 1345,659 1341,683 1347,681 1355,673 1365,651 1377,643 1393,675 1403,687 1403,651 1405,649 1407,651 1407,689 1405,691 1405,729 1411,725 1411,721 1409,723 1405,721 1407,647 1391,623 1367,593 1347,573 1335,569 1325,561 1311,561",
        "1343,655 1345,653 1347,657 1345,659",
        "1351,631 1363,625 1367,619 1371,619 1377,635 1373,639 1361,639",
        "1349,581 1351,579 1355,583 1351,585",
        "1345,579 1347,577 1351,579 1349,581",
        "1339,575 1345,573 1347,577 1345,579",
        "1331,571 1333,569 1339,571 1337,573",
        "1323,567 1325,565 1331,567 1329,569",
        "1253,517 1253,521 1277,549 1277,553 1285,563 1293,563 1309,555 1307,551 1267,529",
        "1285,559 1287,557 1291,561 1287,563",
        "1259,527 1263,525 1271,533 1267,535",
        "897,495 893,505 891,519 893,521 889,523 889,541 885,543 887,549 881,561 881,577 877,581 873,631 917,639 877,633 873,629 875,625 883,627 887,625 895,593 897,569 901,565 917,595 933,617 951,635 959,639 945,617 949,613 955,625 983,657 981,661 989,665 967,639 935,591 911,537 911,531 905,523 907,521 903,519 903,509 899,503 899,495",
        "877,621 879,619 881,623 879,625",
        "943,611 945,609 947,613 945,615",
        "879,601 881,603 879,617 877,615",
        "1117,475 1133,521 1137,545 1141,551 1141,561 1145,567 1145,575 1153,597 1157,625 1161,631 1161,637 1165,639 1205,607 1249,581 1227,569 1165,525",
        "1153,589 1157,591 1155,605 1151,593",
        "1151,577 1153,579 1151,587 1149,585",
        "1145,567 1147,565 1149,569 1147,571",
        "1199,555 1201,553 1205,555 1203,557",
        "1193,551 1195,549 1199,551 1197,553",
        "1141,551 1143,549 1145,553 1143,555",
        "1147,537 1149,535 1163,547 1197,567 1223,579 1231,579 1203,559 1209,557 1245,579 1247,583 1213,601 1165,639 1161,635 1155,613 1157,603 1161,607 1161,615 1167,627 1167,617 1159,597 1159,587 1151,565",
        "1137,527 1141,529 1139,543",
        "1121,481 1135,497 1133,501 1125,497",
        "1535,385 1535,391 1551,407",
        "623,201 617,207 617,223 623,221",
        "697,159 667,165 661,171 655,169 645,177 655,177 653,173 673,177 661,177 659,173 693,161 691,173 683,177 687,177",
        "1659,101 1663,109 1689,109",
        "1391,49 1377,57 1391,49 1379,41 1367,51 1367,57 1363,55 1357,61 1373,59 1367,57 1373,53 1367,51 1379,43",
        "1237,25 1269,35 1263,29 1255,31 1251,25",
        "1079,23 1073,27 1057,25 1067,29 1053,33 1049,29 1053,33 1047,37",
        "1491,17 1487,13 1469,15 1451,27 1429,27 1451,27 1471,15",
        "1479,9 1445,9 1435,13 1425,25 1447,9"
    ]),
    asukaInk(169.0, 38.0, 42.0, 0, [
        "1251,2013 1241,2017 1239,2045 1235,2045 1235,2039 1235,2057 1231,2057 1231,2051 1219,2083 1215,2121 1211,2125 1217,2135 1211,2147 1215,2161 1195,2203 1197,2209 1187,2229 1187,2241 1183,2241 1169,2331 1177,2335 1189,2333 1191,2337 1183,2347 1183,2357 1171,2367 1187,2367 1189,2355 1205,2343 1207,2327 1211,2327 1213,2313 1195,2321 1181,2317 1181,2277 1193,2227 1203,2213 1205,2189 1217,2169 1219,2147 1231,2125 1251,2103 1259,2107 1261,2139 1261,2129 1267,2131 1267,2149 1263,2149 1269,2181 1273,2269 1287,2313 1297,2329 1303,2367 1313,2367 1305,2355 1309,2353 1297,2325 1285,2269 1279,2261 1281,2245 1277,2245 1267,2107 1263,2105 1263,2039",
        "1217,2141 1219,2149 1215,2151 1213,2145",
        "1251,2049 1259,2067 1259,2097 1233,2119 1227,2091 1237,2063 1235,2057",
        "565,1995 549,2003 515,2039 447,2151 439,2155 435,2181 427,2187 411,2221 395,2309 393,2367 401,2367 405,2299 427,2215 433,2211 439,2183 443,2183 451,2155 461,2143 465,2123 473,2117 473,2109 489,2083 499,2077 521,2043",
        "525,1965 513,1963 479,1991 465,1995 459,2007 399,2063 381,2097 375,2099 373,2137 389,2139 409,2129 411,2121 425,2119 431,2109 473,2077 537,2001 537,1985",
        "523,1981 529,1987 527,2003 511,2025 503,2029 499,2041 433,2107 411,2121 399,2123 395,2129 379,2119 381,2103 391,2081 409,2059 437,2055 441,2051 435,2045 441,2045 441,2035 463,2011 499,1991 509,1979",
        "481,1879 491,1873 511,1873 523,1889 509,1867",
        "757,1817 749,1833 761,1835 771,1863 765,1883 763,1879 759,1883 753,1881 743,1869 739,1871 703,1929 683,1943 653,1943 639,1949 631,1941 627,1943 627,1937 621,1941 625,1943 621,1947 617,1945 597,1965 601,1967 593,1975 589,1971 593,1965 587,1973 595,1977 569,1993 595,1979 597,1971 603,1975 611,1967 609,1973 617,1969 611,1967 645,1951 657,1951 659,1955 653,1957 665,1959 669,1975 655,2013 655,2031 651,2031 653,2051 647,2053 643,2081 639,2211 643,2213 641,2235 645,2247 641,2251 649,2269 659,2273 679,2315 683,2335 693,2341 697,2367 713,2367 703,2345 689,2331 689,2317 681,2315 679,2299 673,2297 653,2253 657,2193 671,2207 671,2217 685,2237 683,2241 685,2237 689,2241 687,2251 689,2245 695,2263 703,2267 733,2307 737,2303 733,2271 717,2231 717,2215 711,2213 705,2195 705,2173 697,2157 697,2143 695,2147 691,2141 689,2095 687,2101 681,2091 673,1959 679,1945 687,1947 701,1941 731,1905 739,1901 753,1903 757,1909 763,1907 765,1915 765,1909 777,1903 775,1893 779,1887 773,1871 777,1853 779,1869 785,1875 791,1871 795,1877 797,1861 783,1841 781,1827 777,1833 771,1825 769,1835 763,1819 759,1823",
        "781,1835 783,1843 779,1847",
        "771,1835 775,1839 773,1847 769,1845",
        "1651,1719 1649,1723 1643,1717 1641,1721 1631,1719 1627,1723 1627,1733 1619,1741 1617,1763 1623,1781 1637,1779 1635,1773 1647,1763",
        "1643,1753 1647,1761 1641,1767 1639,1759",
        "247,1639 245,1645 271,1683 307,1723 311,1735 343,1761 401,1769 419,1801 401,1765 363,1763 339,1755 293,1705 273,1673 255,1657 257,1653 261,1657",
        "141,1555 143,1559 137,1567 139,1585 167,1643 179,1653 185,1669 215,1711 245,1739 245,1745 307,1825 311,1839 353,1897 355,1915 349,1939 357,1943 379,1941 381,1945 375,1947 397,1941 413,1969 415,1963 431,1981 483,1973 517,1955 517,1947 549,1917 547,1911 533,1909 535,1925 507,1945 469,1965 437,1973 421,1969 403,1931 379,1939 365,1935 371,1917 395,1911 423,1895 431,1899 427,1903 479,1859 459,1857 453,1861 455,1865 447,1877 423,1891 411,1885 373,1889 359,1883 339,1863 307,1813 305,1803 295,1799 257,1741 245,1733 241,1721 183,1653 177,1629 169,1625 165,1611 159,1607 149,1575 157,1567 169,1565 191,1577 217,1607 189,1571 181,1571 177,1565 153,1555 145,1559",
        "381,1939 389,1937 391,1941 383,1943",
        "469,1861 467,1869 453,1879 451,1875",
        "935,1505 949,1539 967,1563 959,1561 1013,1621 1011,1645 1005,1647 993,1671 1009,1655 1015,1631 1021,1645 1055,1645 1059,1649 1015,1713 1013,1729 1023,1737 1031,1737 1043,1749 1067,1757 1133,1763 1157,1757 1163,1747 1163,1727 1157,1725 1159,1715 1155,1695 1149,1689 1149,1675 1157,1679 1165,1673 1183,1681 1193,1671 1197,1695 1201,1687 1203,1701 1203,1685 1197,1671 1217,1647 1291,1605 1345,1547 1337,1555 1333,1553 1345,1537 1347,1523 1339,1541 1287,1593 1245,1625 1213,1639 1191,1665 1173,1669 1151,1651 1153,1655 1147,1657 1141,1681 1155,1725 1155,1741 1149,1751 1123,1753 1059,1745 1055,1739 1031,1733 1031,1705 1057,1669 1071,1619 1039,1635 1021,1631 1015,1617 949,1533 941,1495",
        "99,1313 51,1345 45,1345 39,1353 33,1353 19,1367 25,1389 55,1415 57,1409 59,1415 69,1415 89,1355 105,1325",
        "85,1333 91,1349 71,1397 57,1401 41,1393 31,1381 31,1365 41,1353 51,1351 75,1333",
        "1561,1059 1555,1067 1555,1085 1569,1173 1567,1297 1581,1315 1599,1313 1613,1317 1623,1329 1637,1435 1647,1453 1643,1457 1655,1461 1671,1449 1667,1435 1675,1443 1677,1437 1681,1439 1681,1427 1677,1427 1681,1391 1693,1359 1703,1349 1683,1353 1679,1349 1701,1331 1715,1325 1737,1327 1749,1345 1747,1349 1751,1347 1759,1355 1767,1375 1769,1413 1761,1427 1763,1439 1747,1459 1735,1489 1691,1545 1679,1617 1685,1629 1687,1615 1697,1615 1705,1587 1715,1577 1717,1559 1721,1559 1741,1511 1739,1495 1743,1485 1761,1469 1771,1439 1779,1433 1779,1417 1785,1413 1799,1351 1793,1235 1789,1233 1785,1211 1781,1211 1777,1187 1765,1177 1747,1143 1725,1121 1689,1097 1671,1095 1669,1089 1579,1059",
        "1777,1413 1779,1423 1775,1427 1773,1415",
        "1673,1371 1679,1385 1669,1407 1659,1401 1659,1379 1663,1373 1667,1377",
        "1683,1357 1685,1361 1679,1365 1677,1361",
        "1569,1067 1593,1065 1655,1095 1677,1097 1677,1103 1703,1119 1697,1127 1717,1137 1745,1165 1757,1185 1761,1205 1763,1197 1769,1203 1779,1203 1781,1227 1789,1241 1787,1245 1791,1243 1789,1261 1795,1269 1795,1289 1791,1295 1795,1327 1791,1373 1775,1403 1771,1371 1761,1349 1729,1321 1703,1325 1669,1357 1657,1381 1655,1397 1651,1395 1651,1411 1647,1411 1645,1395 1633,1371 1625,1325 1611,1309 1595,1311 1585,1307 1577,1293 1575,1185 1563,1111 1563,1073",
        "813,1065 781,1135 775,1173 767,1189 765,1225 775,1269 783,1273 797,1257 799,1263 809,1247 825,1241 845,1221 851,1223 823,1251 799,1287 803,1327 793,1343 795,1353 791,1351 785,1357 783,1375 775,1383 775,1393 769,1393 771,1401 767,1401 763,1421 757,1419 759,1439 781,1429 787,1433 771,1443 737,1483 727,1519 729,1567 729,1525 737,1495 745,1489 743,1483 767,1449 789,1433 829,1417 811,1419 813,1413 837,1405 849,1407 841,1413 879,1415 891,1423 881,1411 853,1399 821,1403 805,1417 775,1421 769,1413 795,1353 819,1329 833,1303 825,1307 813,1295 813,1277 817,1277 821,1259 855,1225 877,1215 905,1225 907,1231 1003,1287 1011,1287 1047,1315 1065,1349 1075,1355 1079,1371 1117,1423 1109,1435 1091,1435 1077,1441 1075,1461 1069,1465 1065,1487 1065,1517 1069,1525 1085,1535 1137,1533 1141,1543 1161,1545 1169,1551 1183,1551 1193,1543 1193,1535 1173,1515 1203,1501 1203,1457 1189,1449 1159,1445 1143,1461 1137,1445 1145,1437 1155,1441 1185,1417 1197,1413 1277,1337 1399,1307 1433,1303 1441,1307 1459,1331 1461,1349 1471,1363 1475,1389 1463,1401 1457,1399 1461,1409 1461,1429 1467,1431 1475,1453 1481,1455 1487,1497 1491,1499 1491,1529 1479,1531 1455,1505 1425,1483 1405,1481 1445,1501 1489,1555 1497,1555 1499,1529 1493,1499 1495,1487 1491,1483 1493,1473 1471,1419 1477,1407 1483,1405 1483,1393 1467,1343 1453,1319 1451,1301 1421,1299 1383,1307 1381,1311 1305,1323 1271,1335 1221,1387 1187,1411 1187,1415 1177,1417 1169,1427 1155,1433 1133,1431 1113,1413 1077,1363 1073,1347 1049,1311 1027,1291 1015,1289 1009,1281 969,1263 945,1245 921,1235 917,1227 903,1225 897,1215 875,1207 867,1209 869,1157 875,1131 881,1127 861,1087 845,1069 825,1057",
        "1163,1453 1183,1453 1203,1463 1203,1491 1191,1503 1163,1515 1167,1527 1185,1529 1191,1535 1187,1545 1149,1543 1139,1533 1141,1507 1169,1485 1167,1479 1155,1481 1149,1477 1153,1459",
        "1087,1439 1121,1441 1135,1455 1127,1513 1113,1531 1083,1529 1069,1519 1067,1495 1075,1477 1077,1447",
        "799,1421 803,1417 811,1419 807,1423",
        "829,1069 853,1093 871,1123 865,1187 861,1199 835,1223 823,1225 795,1255 779,1255 773,1241 769,1205 781,1153 803,1089 821,1069",
        "1463,1011 1461,1053 1471,1089 1471,1111 1465,1113 1463,1141 1467,1141 1475,1179 1475,1233 1471,1237 1469,1279 1465,1289 1463,1279 1463,1311 1459,1317 1467,1321 1469,1333 1491,1353 1509,1411 1513,1415 1529,1415 1541,1389 1549,1321 1553,1317 1555,1245 1547,1145 1547,1331 1537,1389 1519,1407 1475,1319 1473,1285 1481,1201 1473,1131 1477,1101 1465,1039 1475,1021 1487,1021 1509,1031 1521,1031 1531,1053 1531,1041 1527,1039 1531,1035 1521,1031 1519,1025 1491,1015",
        "1387,971 1381,969 1373,971 1355,993 1347,1011 1337,1021 1335,1019 1331,1029 1325,1033 1319,1033 1303,1055 1295,1061 1295,1065 1291,1067 1289,1065 1291,1063 1269,1083 1267,1089 1247,1107 1243,1115 1233,1125 1227,1127 1207,1149 1201,1161 1199,1159 1191,1161 1177,1171 1169,1171 1165,1175 1173,1175 1175,1177 1173,1179 1159,1179 1151,1187 1151,1209 1163,1225 1171,1227 1167,1231 1175,1237 1175,1275 1177,1271 1181,1285 1189,1287 1193,1285 1197,1277 1201,1277 1205,1265 1217,1253 1217,1249 1221,1247 1221,1243 1225,1241 1233,1225 1251,1221 1249,1219 1261,1213 1269,1213 1275,1209 1297,1205 1301,1201 1309,1201 1313,1197 1319,1197 1321,1193 1329,1193 1335,1185 1339,1187 1353,1177 1373,1179 1383,1175 1403,1173 1405,1169 1423,1165 1421,1163 1425,1161 1411,1163 1409,1167 1391,1169 1387,1167 1381,1159 1383,1147 1359,1119 1357,1113 1357,1099 1353,1093 1357,1083 1357,1059 1347,1043 1347,1025 1361,993 1373,983 1381,985 1391,1001 1393,997 1395,999 1399,1017 1401,1015 1415,1027 1411,1029 1417,1031 1425,1039 1423,1041 1433,1053 1443,1105 1441,1107 1439,1149 1435,1157 1429,1159 1443,1157 1445,1143 1449,1141 1447,1091 1441,1071 1443,1067 1439,1063 1433,1039 1425,1033 1423,1023 1417,1013 1397,995 1393,977 1391,985",
        "1369,1137 1365,1151 1371,1157 1357,1171 1309,1199 1247,1215 1241,1223 1227,1227 1201,1271 1191,1271 1185,1265 1185,1225 1167,1223 1169,1219 1157,1209 1157,1191 1163,1185 1189,1177 1209,1159 1221,1157 1249,1123 1261,1123 1265,1117 1269,1135 1285,1139 1305,1133 1339,1113 1353,1117",
        "1343,1049 1353,1059 1351,1105 1313,1127 1291,1135 1271,1135 1267,1101 1281,1093 1279,1087 1283,1083 1297,1081",
        "1327,1041 1331,1043 1329,1053 1323,1049",
        "587,969 583,977 579,973 565,987 569,983 569,989 571,981 585,977",
        "755,933 743,925 729,923 687,925 679,929 677,927 657,927 647,929 637,939 631,939 625,947 619,947 611,957 607,955 597,963 599,967 623,949 627,949 631,943 655,933 661,933 663,937 669,939 667,943 665,941 667,943 663,947 673,939 695,933 713,935 721,939 729,949 725,943 727,939 745,943 743,945 747,949 749,967 753,969 757,989 777,1021 775,1023 777,1021 781,1025 779,1029 789,1035 787,1037 789,1049 785,1063 787,1067 781,1075 775,1095 771,1097 771,1107 767,1109 767,1117 759,1123 755,1131 745,1131 729,1119 725,1121 713,1115 691,1119 687,1123 679,1123 675,1127 669,1127 667,1131 649,1135 647,1139 633,1137 629,1131 637,1123 635,1117 645,1109 643,1103 647,1099 651,1085 651,1047 641,1033 637,1035 635,1033 639,1041 635,1043 635,1049 631,1053 625,1033 623,1035 611,1023 619,1021 615,1021 611,1013 587,1013 567,1019 561,1027 543,1035 527,1067 519,1097 519,1125 527,1143 541,1155 563,1163 561,1165 581,1165 591,1171 591,1185 587,1187 583,1199 575,1207 573,1213 569,1217 567,1215 567,1221 561,1227 557,1227 557,1233 547,1243 539,1243 537,1247 515,1247 513,1249 483,1249 449,1253 439,1251 421,1255 387,1255 385,1257 383,1255 329,1261 305,1267 293,1265 285,1269 279,1267 273,1269 265,1261 273,1249 317,1227 345,1219 355,1221 351,1219 355,1215 365,1215 371,1211 383,1209 385,1211 397,1209 403,1205 409,1197 409,1179 405,1157 401,1149 401,1123 413,1113 443,1101 445,1097 459,1097 461,1099 459,1103 461,1103 481,1083 481,1079 487,1077 485,1075 495,1065 501,1053 523,1031 529,1029 563,993 557,997 555,995 559,991 557,991 517,1033 513,1033 501,1045 497,1055 495,1053 491,1061 485,1067 481,1067 477,1077 469,1085 467,1083 469,1085 463,1089 461,1087 457,1091 449,1087 453,1091 451,1095 447,1097 437,1095 425,1101 421,1105 425,1107 423,1109 413,1109 415,1111 413,1113 405,1113 403,1117 395,1121 399,1123 397,1155 407,1191 407,1197 403,1203 397,1201 399,1195 401,1197 385,1193 379,1185 377,1187 373,1185 369,1171 371,1167 363,1155 367,1149 361,1145 353,1145 347,1153 341,1153 343,1155 339,1159 335,1157 337,1159 335,1163 327,1161 331,1163 321,1165 323,1167 317,1169 315,1173 301,1177 287,1189 269,1197 265,1205 261,1203 247,1213 255,1211 257,1215 247,1223 251,1221 259,1223 267,1217 269,1219 267,1223 247,1235 247,1241 255,1249 261,1251 259,1257 255,1259 259,1273 273,1277 307,1269 329,1269 335,1265 361,1265 371,1261 409,1261 411,1259 413,1261 415,1259 529,1253 543,1249 561,1239 565,1227 575,1221 573,1219 585,1205 585,1201 605,1167 603,1157 605,1155 611,1157 605,1155 607,1153 593,1151 581,1159 569,1159 557,1147 551,1149 529,1125 527,1083 533,1061 543,1043 567,1023 591,1013 593,1017 589,1019 609,1023 629,1043 631,1067 627,1093 619,1099 613,1115 609,1117 609,1121 613,1121 617,1127 623,1125 627,1127 617,1143 621,1145 619,1147 627,1149 631,1145 655,1139 679,1127 693,1125 699,1121 715,1123 725,1121 751,1141 757,1141 763,1137 765,1129 773,1123 769,1117 775,1115 779,1095 785,1089 783,1087 791,1075 797,1055 797,1033 783,1013 781,1005 775,1001 777,999 767,989 763,971 761,969 759,975 757,973 757,937",
        "285,1221 293,1225 291,1229 285,1227 289,1229 287,1233 281,1229",
        "311,1201 313,1211 309,1209",
        "311,1191 309,1203 303,1201 271,1219 267,1217 285,1203 271,1205 289,1197 291,1191 295,1195",
        "357,1171 361,1175 355,1179 361,1179 367,1191 373,1193 375,1207 319,1225 321,1217 315,1209 319,1189 339,1173",
        "639,585 631,595 617,635",
        "679,183 659,179 641,185 639,201 649,217 661,215",
        "665,187 669,197 653,207 645,197 653,187",
        "767,163 757,159 761,171 753,177 719,175 693,201 691,211 671,241 673,253 693,277 705,273 741,205 769,171",
        "739,179 745,187 745,197 723,223 707,261 701,267 683,263 677,239 691,219 693,203 697,205 715,183",
        "1325,69 1335,79 1393,115 1425,145 1433,147 1443,135 1457,131 1461,119 1459,91 1451,89 1437,75 1423,73 1409,59 1393,53 1351,69 1347,63 1365,49 1365,43 1357,41 1335,49",
        "1349,71 1367,71 1365,65 1395,57 1457,93 1459,109 1441,135 1419,137",
        "1431,35 1451,53 1459,53 1473,69 1481,69 1497,25 1471,19 1451,31",
        "1463,27 1481,25 1487,31 1487,45 1479,57 1459,49 1457,39"
    ]),
    asukaInk(192.0, 108.0, 82.0, 0, [
        "335,1991 337,2001 343,2005 359,2001 341,1999",
        "409,1965 407,1977 399,1985 415,1979",
        "377,1949 347,1963 355,1963",
        "433,1903 477,1877 509,1865 519,1875 533,1903 541,1907 529,1873 529,1883 511,1865 495,1865 485,1857 469,1867",
        "395,1761 409,1771 453,1857 461,1855 431,1807 409,1759",
        "97,1589 95,1607 99,1601 101,1611 97,1615 95,1611 91,1617 91,1653 91,1629 97,1627 97,1615 105,1603",
        "191,1573 211,1593 209,1585",
        "431,1547 425,1573 417,1583 409,1571 409,1621 423,1673 423,1581",
        "1821,1537 1797,1603 1775,1643 1815,1579 1823,1559",
        "1407,1497 1403,1499 1405,1505 1399,1501 1399,1507 1359,1543 1353,1545 1351,1541 1339,1561 1345,1561 1399,1511 1407,1507 1427,1511 1451,1541 1487,1573 1497,1589 1503,1617 1499,1651 1489,1675 1499,1653 1503,1599 1495,1579 1471,1541 1459,1535 1463,1531 1455,1529 1455,1521 1435,1501",
        "421,1487 417,1519 425,1491",
        "911,1483 907,1491 919,1507 927,1535 957,1563 943,1549 945,1545 951,1551 947,1545 939,1545 937,1541 943,1539 935,1537 939,1531 933,1521 931,1525 925,1519 931,1517 929,1513 923,1515 921,1511 927,1507 919,1507 923,1499 917,1501 911,1487 915,1485",
        "1409,1485 1395,1471 1389,1471 1395,1475 1393,1479 1383,1475 1371,1487 1347,1529 1353,1529 1369,1513 1369,1507 1375,1509 1379,1505 1375,1509 1373,1503 1379,1499 1383,1503 1385,1495 1389,1499 1391,1491 1395,1493",
        "1167,1471 1167,1475 1171,1471 1177,1479 1171,1485 1181,1479 1179,1473",
        "613,1457 609,1537 623,1599 649,1653 703,1707 673,1677 635,1601 615,1513",
        "689,1697 693,1695 699,1703",
        "461,1453 455,1455 439,1497 435,1529 441,1499 447,1493",
        "435,1445 425,1471 435,1463",
        "863,1415 877,1429 885,1457 895,1463 907,1481 911,1477 909,1473 907,1477 903,1475 905,1465 901,1469 891,1451 885,1451 885,1443 875,1427 879,1425 887,1433 875,1419",
        "899,1399 893,1405 893,1427 935,1501 947,1475 943,1447 913,1403",
        "509,1367 505,1371 493,1367 473,1375 461,1387 461,1393 471,1385 483,1387 481,1411",
        "1709,1329 1695,1339 1705,1349 1711,1347 1701,1341 1705,1339 1701,1335",
        "1715,1327 1725,1329 1733,1343 1747,1347 1735,1329",
        "1467,1159 1465,1263 1469,1233",
        "1679,1127 1671,1135 1671,1145 1687,1185 1727,1233 1751,1241 1757,1227 1757,1203 1749,1177 1715,1141 1693,1129",
        "1533,1043 1549,1133 1555,1217 1549,1109 1549,1115 1545,1115 1541,1099 1543,1093 1547,1099 1545,1085 1543,1091 1539,1083 1543,1071",
        "591,957 565,965 563,973",
        "725,955 697,947 695,943 701,939 683,939 669,945 647,973 659,977 691,975 715,965",
        "611,903 527,963 569,939",
        "1651,807 1653,823 1659,825 1657,829 1667,843 1689,897 1709,927 1715,923 1715,937 1731,951 1731,957 1727,961 1719,951 1777,1019 1791,1041 1793,1055 1803,1063 1817,1063 1771,1009 1723,933 1717,933 1715,927 1719,927 1675,859",
        "713,795 673,873 625,931 681,905 667,905 665,893 693,851 695,839 701,843 703,855 707,853 715,821",
        "1687,793 1697,809 1695,795",
        "1737,785 1779,845 1797,863 1789,855 1791,849 1789,853 1775,829 1773,833 1771,825",
        "687,737 679,769 659,813 617,871 617,897 651,849 677,801 691,755",
        "1517,733 1531,775 1543,773",
        "773,649 777,671 789,701 795,709 793,699 795,655 791,667 785,671",
        "1617,637 1685,789 1685,777 1677,773 1685,765 1707,781",
        "1547,589 1557,637 1569,635 1575,639 1573,643 1569,641 1579,651 1581,661 1587,663 1589,683 1607,733 1615,739 1615,747 1647,805 1567,617",
        "1523,589 1533,659 1557,723 1589,787 1585,767 1573,753 1565,723 1557,713 1549,687 1553,681 1549,681 1551,665",
        "701,587 713,649 717,591 713,595",
        "1017,585 1037,603 1023,587",
        "807,583 803,595 803,607 799,615 797,641",
        "1077,563 1079,581 1085,587 1083,589 1091,607 1103,651 1099,653 1093,649 1087,649 1083,641 1075,637 1073,631 1055,619 1073,639 1079,641 1119,673 1087,595 1085,577",
        "1389,551 1397,563 1395,555",
        "815,551 807,579 811,575",
        "1083,543 1081,555 1087,565 1093,569 1085,543",
        "967,521 993,557 1011,577 1011,573 995,559 987,549 981,535",
        "931,529 961,589 981,619 995,633 977,581 951,531 949,521 951,545 959,557 951,563 945,547",
        "1397,501 1399,517 1403,519 1403,529 1409,543 1409,555 1413,561 1409,571 1401,565 1401,569 1429,615 1429,603 1419,561",
        "767,493 761,535 765,615 763,521",
        "829,481 821,509 819,545",
        "879,477 873,507 873,525 869,531 863,585 857,593 851,591 851,585 847,581 843,567 841,549 843,525 839,489 837,561 851,631 863,629 871,531 875,525 875,511 879,501",
        "1459,469 1487,547 1481,565 1465,557 1489,597 1509,655 1499,571 1483,519",
        "1505,629 1509,637 1507,649",
        "1203,467 1205,479 1215,491 1219,505 1223,507 1221,509 1239,523 1237,525 1249,539 1247,549 1273,565 1285,579",
        "1291,457 1329,495 1315,475",
        "1227,433 1247,459 1253,481 1241,479 1211,457 1263,501 1307,525 1281,489",
        "1077,399 1079,419 1085,427 1083,429 1087,447 1105,481 1113,513 1119,525 1119,541 1123,555 1119,563 1115,561 1117,557 1113,555 1099,531 1097,535 1125,583 1125,587 1141,611 1153,639 1143,607 1141,609 1139,607 1141,601 1139,589 1135,581 1123,525",
        "889,385 893,427 907,467",
        "1501,377 1507,385 1505,393 1513,417 1515,385",
        "1387,363 1399,389 1455,463 1435,427",
        "665,363 651,355 615,361 565,405 565,411 553,425 575,403 613,379 639,369 657,369",
        "725,317 721,343 685,395 651,459 707,395 703,389 711,365 725,345",
        "1431,313 1443,325 1457,329",
        "1415,313 1459,363 1487,405 1493,425 1485,429 1477,423 1513,469 1539,535 1523,469 1499,417 1453,349",
        "1641,311 1643,327 1647,325 1645,333 1651,329 1653,353 1657,361 1663,359 1681,411 1687,411 1675,369",
        "541,307 547,309 543,311 591,313 633,329 621,321 625,317 651,331 641,323 645,321 597,303 563,301",
        "1507,251 1509,323 1523,341 1511,257 1511,265 1507,265",
        "1587,225 1645,263 1683,305 1703,335 1701,347 1667,327 1667,321 1655,311 1709,379 1725,409 1735,411 1715,345 1713,351 1707,331 1683,295 1629,245",
        "1345,221 1353,231 1405,261 1423,265 1433,277 1449,285 1473,311 1475,323 1483,333 1475,333 1495,347 1535,389 1535,383 1539,387 1503,331 1459,285 1405,249",
        "1477,199 1477,245 1467,279 1495,305 1491,223 1483,215 1483,203 1483,209 1477,209",
        "853,191 819,193 757,209 745,229 727,313 747,237 763,213 819,207 843,213 859,231",
        "1503,219 1505,231 1521,255 1525,279 1551,347 1549,331 1537,309 1535,289 1529,285 1531,275 1525,277 1523,247 1509,227 1515,203 1541,191 1581,185 1639,189 1643,185 1643,191 1675,201 1705,227 1703,233 1679,233 1721,247 1763,277 1759,269 1755,271 1749,265 1751,261 1705,217 1681,201 1643,185 1605,181 1547,185 1523,193 1509,203",
        "1453,175 1417,247 1443,263 1451,261 1457,247 1453,243 1445,253 1437,253 1429,243 1429,233 1447,193 1457,187 1465,199 1459,243 1471,195 1471,183 1463,177 1459,181",
        "1441,175 1401,207 1379,217 1403,237 1427,205",
        "723,165 741,165 743,161 765,157 739,155 751,157 745,161 731,161 731,157",
        "1035,113 1063,127 1079,117 1181,113 1181,117 1253,137 1255,143 1273,149 1327,185 1347,205 1341,211 1375,227 1317,173 1273,145 1217,121 1165,111",
        "1657,101 1617,101 1579,113 1555,129 1529,155 1521,173 1521,187 1541,177 1589,135 1621,119 1661,109",
        "1589,123 1589,133 1553,155 1545,149 1569,125 1585,119",
        "1053,129 979,105 933,101 911,117 885,153 875,211 885,163 909,127 931,109 973,109",
        "1263,77 1331,97 1385,123 1417,155 1419,175 1433,167 1393,125 1353,101 1311,85",
        "1039,101 1159,101 1205,107 1275,135 1319,163 1369,207 1377,203 1363,199 1343,177 1291,139 1273,135 1265,125 1213,105 1151,97 1109,99 1107,103 1073,99 1063,89 1073,71",
        "1261,61 1271,63 1263,67 1289,71 1271,61",
        "1009,57 979,55 941,61 885,85 845,113 825,135 835,135 861,107 907,81 919,79 923,89 903,107 855,167 839,175 819,175 813,169 825,145 785,187 859,175 903,113 927,91 985,95 989,89 989,77 979,85 959,87 923,79 919,73 943,71 951,65 967,67 971,61 985,61 993,71",
        "957,43 925,49 891,65 941,49 941,45",
        "1377,41 1351,63 1359,65 1381,57 1367,63 1355,61",
        "1269,33 1273,39 1299,43",
        "1059,29 1037,33 1019,45 1049,39 1045,35",
        "1005,89 1061,63 1057,61 1061,51 1079,39 1131,29 1173,29 1221,37 1277,55 1309,71 1283,53 1209,29 1187,25 1115,25 1085,33 1041,53 1019,67",
        "1411,19 1421,21 1429,29 1423,21 1431,15 1419,15 1417,21"
    ]),
    asukaInk(118.0, 41.0, 27.0, 0, [
        "241,2145 227,2183 241,2163",
        "1393,1849 1375,1855 1375,1863 1371,1859 1373,1875 1365,1889 1329,1921 1381,1895 1377,1879 1387,1867 1393,1877",
        "99,1633 91,1655 85,1643 87,1685",
        "105,1599 101,1623 105,1635 97,1667 97,1747 119,1809 139,1819 127,1751 135,1691 131,1689 139,1673 137,1653",
        "121,1761 127,1765 131,1791 127,1811 109,1777",
        "431,1577 425,1613 425,1683 451,1719 435,1669",
        "1811,1435 1809,1443 1771,1479 1733,1555 1683,1693 1767,1535 1769,1547 1753,1597 1705,1691 1713,1675 1733,1655 1737,1657 1737,1651 1741,1653 1771,1593 1795,1527 1797,1541 1779,1607 1747,1675 1787,1615 1819,1523",
        "673,1289 663,1289 649,1303 643,1301 629,1313 571,1337 547,1355 533,1355 543,1357 537,1367 521,1365 511,1375 511,1367 487,1405 497,1391 499,1397 473,1449 459,1503 453,1507 437,1621 455,1553 471,1527 469,1519 475,1517 469,1507 479,1497 483,1505 493,1483 583,1395 587,1385 591,1387 583,1381 613,1351 625,1349 629,1335 641,1323 645,1327 641,1333",
        "687,1285 647,1341 649,1363 645,1361 623,1433 621,1425 617,1499 623,1533 629,1539 631,1571 635,1569 633,1585 649,1629 667,1663 699,1699 677,1673 649,1557 651,1441 657,1439 657,1443 649,1427 663,1395 669,1399 679,1385 681,1433 671,1449 663,1485 661,1555 677,1625 705,1691 699,1689 741,1739 747,1733 741,1671 733,1637 721,1619 713,1569 703,1545 707,1541 701,1533 709,1475 721,1439 731,1429 729,1377 723,1373 723,1333 705,1295",
        "871,867 869,871 873,875 863,877 863,885 859,887 861,893 859,895 863,903 867,905 867,909 869,905 873,913 885,911 889,915 901,911 899,897 901,895 897,885 891,881 891,877 881,867 877,867 875,875 871,873",
        "865,889 869,895 867,901 863,897",
        "869,879 871,883 865,887 863,883",
        "851,863 841,861 839,865 835,863 827,871 827,875 819,885 821,887 817,893 815,891 813,895 815,903 821,901 823,897 829,903 835,901 839,887 843,883 847,887 845,891 849,889 847,885",
        "819,891 821,897 817,899 815,897",
        "825,843 817,835 803,827 797,827 795,821 791,823 783,853 759,887 759,891 749,901 771,901 773,903 793,901 811,885 829,853",
        "1399,821 1393,849 1383,865 1397,905 1399,957 1403,959 1403,965 1407,967 1415,967 1425,973 1433,973 1457,985 1459,989 1469,991 1463,985 1465,983 1445,953 1445,947 1435,929 1435,921 1431,917 1427,899 1423,897 1425,895 1419,883 1421,881 1417,873 1419,871 1417,873 1415,871 1417,867 1415,869 1411,859 1413,855 1407,849 1407,841 1413,837 1413,819 1403,829",
        "785,807 781,805 777,797 775,799 769,793 769,789 767,791 759,785 755,789 757,799 751,805 755,809 757,831 749,833 745,827 743,829 741,823 739,827 731,817 733,815 731,817 727,813 729,807 727,811 719,805 717,789 709,781 707,771 693,751 693,747 689,779 677,809 669,821 669,827 663,833 663,851 631,899 623,907 619,903 613,907 603,919 567,943 565,947 561,947 559,951 515,973 485,993 491,995 485,993 489,989 503,991 497,989 503,985 511,987 507,985 513,981 519,983 515,981 525,979 533,971 539,971 541,967 545,967 543,965 545,963 551,963 559,959 561,955 567,955 571,947 575,947 577,951 581,947 591,947 603,941 603,937 621,923 659,877 659,873 667,863 691,815 691,809 699,797 699,791 707,779 711,783 711,789 713,787 717,799 717,831 715,833 717,845 711,849 713,851 711,863 707,865 709,877 701,887 699,885 701,891 699,893 695,891 691,899 693,901 689,905 685,905 681,911 667,915 675,911 685,911 695,903 699,905 733,901 745,893 755,883 771,845 769,843 777,837",
        "1501,715 1483,741 1481,769 1491,779 1499,835 1543,921 1535,923 1533,915 1529,929 1527,923 1527,929 1533,931 1531,937 1533,931 1541,939 1543,963 1555,961 1561,967 1561,979 1555,983 1577,1023 1555,1003 1525,951 1461,761 1447,777 1431,779 1439,783 1423,795 1419,807 1443,899 1477,971 1517,1015 1525,1015 1557,1043 1605,1059 1611,1055 1617,1063 1719,1103 1757,1139 1795,1193 1795,1143 1787,1137 1793,1135 1741,1097 1665,1027 1665,1019 1637,995 1641,991 1613,967 1609,957 1613,953 1589,935 1563,901 1529,823 1513,731 1519,729 1539,757 1587,803 1529,717 1517,707 1509,725",
        "1587,1039 1591,1037 1609,1055 1599,1053",
        "1087,567 1111,597 1111,601 1115,603 1123,617 1141,635 1139,637 1147,647 1145,645 1151,641 1151,637 1147,633 1141,615 1135,611 1129,597 1119,585 1115,585 1095,567 1099,571 1099,575 1095,577",
        "1099,579 1101,577 1107,583 1103,585",
        "1531,563 1519,583 1519,659 1521,649 1527,677 1533,667 1551,715 1527,647 1521,589 1541,625 1547,619 1549,627 1545,591 1549,587 1575,617 1585,653 1561,569 1559,579 1557,569 1561,581 1557,595",
        "649,543 629,577 641,571 641,581 655,563",
        "955,529 959,527 969,541 983,573 995,587 999,597 1011,607 1013,615 1027,633 1079,685 1089,689 1091,693 1109,703 1113,709 1143,727 1145,713 1141,711 1137,687 1135,691 1125,677 1129,671 1125,667 1125,661 1123,663 1121,661 1117,639 1109,629 1109,623 1093,595 1089,581 1091,595 1095,599 1093,601 1099,613 1103,615 1103,625 1109,635 1113,655 1125,679 1123,685 1115,675 1109,679 1087,661 1089,663 1085,665 1075,649 1071,653 1063,647 1065,641 1067,643 1051,627 1041,621 1029,605 1013,597 1011,585 1003,583 1001,575 983,557 965,523",
        "1067,657 1071,655 1073,659 1069,661",
        "1413,499 1407,519 1409,527 1407,517 1413,519 1427,559 1463,599 1495,649 1505,655 1483,593 1437,533 1441,531 1433,519 1429,521",
        "1223,479 1275,521 1277,513 1285,517 1281,525 1289,521 1295,531 1311,529 1289,497 1307,527 1295,525 1253,495 1277,513 1271,515 1237,489 1235,481 1233,485",
        "897,449 897,469 905,497 909,501 913,519 917,523 925,545 939,569 943,585 945,583 947,585 951,603 975,637 1011,671 1013,665 997,633 995,623 997,633 993,637 961,605 961,599 955,587 949,585 945,565 933,553 937,551 931,547 933,543 927,539 929,535 925,531 921,515 913,497 909,495 909,485 905,483 905,471 905,483 903,485 901,483 901,461 897,457",
        "983,645 987,641 993,645 991,647",
        "971,621 979,627 977,635 969,625",
        "963,617 967,615 971,621 969,623",
        "1103,441 1109,453 1143,493 1181,525 1187,533 1191,533 1199,541 1203,541 1211,549 1243,569 1271,583 1285,583 1269,567 1265,571 1255,567 1253,563 1247,563 1223,547 1213,535 1209,533 1207,535 1201,521 1193,519 1181,505 1171,499 1151,479 1143,475 1137,467 1133,469 1117,453 1113,445 1107,447",
        "1233,559 1237,557 1249,565 1243,567 1235,563",
        "1217,547 1221,545 1235,557 1229,559 1219,553",
        "1241,437 1289,485 1313,517 1323,527 1329,529 1355,557 1367,581 1375,587 1383,601 1395,611 1399,621 1407,627 1409,633 1419,641 1417,645 1423,649 1427,647 1433,649 1435,643 1433,625 1435,623 1431,607 1429,617 1421,609 1417,599 1405,589 1409,587 1395,583 1393,567 1391,571 1387,567 1385,555 1383,557 1381,555 1381,549 1373,541 1373,537 1367,535 1369,531 1363,529 1365,525 1347,511 1345,507 1347,505 1345,507 1329,491 1333,495 1331,501 1299,469 1301,471 1297,473 1287,463 1289,461 1285,457 1279,457 1277,451 1273,453 1271,451 1273,449 1267,443 1263,445 1261,441 1257,441 1253,437 1255,435 1243,439",
        "707,427 689,467 685,469 683,475 685,477 679,489 679,499 669,527 669,543 665,561 665,581 667,583 665,619 669,621 667,627 677,661 677,671 685,689 685,697 691,705 695,729 705,751 721,773 729,769 733,773 733,765 729,763 731,761 731,731 727,701 729,633 733,603 737,607 737,633 733,657 739,675 745,683 743,695 747,697 747,709 749,707 753,715 751,721 753,717 757,721 755,729 759,735 759,741 763,743 763,749 765,747 767,749 767,755 769,753 783,769 783,773 791,775 799,787 795,777 805,763 807,751 805,745 807,727 805,725 809,709 809,691 813,689 817,675 819,655 817,651 821,629 819,625 823,617 825,619 823,613 827,609 825,601 829,595 827,587 829,585 827,517 827,555 829,557 827,569 825,571 821,565 823,563 821,553 821,575 819,585 815,587 819,589 813,591 813,597 807,609 809,621 803,647 805,655 797,691 799,711 793,715 787,701 775,685 777,683 769,667 763,643 765,635 759,627 759,619 755,613 757,603 753,589 753,565 751,563 751,541 753,539 755,549 753,519 751,525 749,519 747,523 751,527 747,533 745,529 743,535 747,539 741,545 741,559 737,565 735,577 729,579 727,575 727,585 723,587 725,597 719,611 719,643 715,655 709,651 703,615 697,607 697,595 695,597 691,595 691,563 689,561 691,489 693,477 701,469 701,461 705,457 705,447 701,445 701,439",
        "885,425 883,499 885,487 891,485",
        "683,395 671,415 665,413 647,431 631,457 629,475 623,473 599,545 591,609 603,585 611,589 609,601 629,547 635,545 657,495 703,419 685,427 649,467 645,465",
        "1407,377 1441,427 1433,423 1453,441 1465,467 1543,561 1545,555 1543,559 1537,549 1541,533 1539,539 1523,497 1501,473 1497,457 1453,407",
        "1497,373 1499,401 1515,421 1519,393 1527,429 1527,419 1533,419 1533,423 1527,395",
        "1501,375 1517,385 1513,419 1501,393 1505,385",
        "653,331 635,335 621,329 657,351 621,357 653,353 667,365 581,407 551,437 549,429 543,441 561,435 611,401 661,389 671,375",
        "569,321 583,323 569,327 581,333 573,335 605,341 601,335 605,333 619,339 595,325",
        "1533,305 1531,323 1533,337 1541,343 1543,375 1571,429 1557,443 1559,459 1551,485 1559,499 1581,599 1607,665 1607,681 1617,689 1615,699 1621,697 1623,721 1625,713 1629,717 1631,745 1653,799 1717,913 1781,1007 1833,1063 1857,1063 1863,1053 1847,1033 1849,1027 1831,1005 1841,1019 1819,999 1823,993 1815,985 1813,989 1779,949 1777,937 1727,869 1723,853 1715,849 1713,839 1707,839 1705,827 1699,827 1651,737 1655,735 1611,637 1613,627 1669,713 1673,711 1671,717 1693,755 1701,757 1709,777 1757,833 1757,825 1751,827 1747,817 1753,815 1757,821 1745,813 1745,801 1725,771 1727,765 1725,769 1715,749 1711,751 1667,673 1649,653 1635,651 1635,585 1625,555 1623,563 1617,557 1625,539 1635,557 1635,539 1559,395 1561,385 1551,369 1551,355 1545,355 1549,351",
        "1603,515 1611,539 1603,529",
        "731,249 725,279 719,279 721,301 711,337 719,329 721,335 719,303 725,305 737,253 727,281",
        "1467,229 1467,251 1463,241 1453,263 1445,265 1455,265 1457,271 1467,255",
        "871,175 849,189 857,191 859,209 863,199 867,207",
        "849,107 785,167 771,189 791,189 783,185 819,147 813,155 811,149 823,131",
        "975,53 1011,57 995,75 991,93 975,97 993,97 1031,115 1031,111 1055,111 1033,111 1031,103 1063,105 1037,105 1041,95 1033,89 1037,79 1013,91 1003,89 1013,71 1031,57 1021,63 1019,55",
        "1009,65 1011,75 1001,85 1001,71 1005,73",
        "1277,41 1303,55 1321,49"
    ]),
    asukaInk(248.0, 155.0, 84.0, 0, [
        "375,1955 399,1979 405,1977 407,1963 397,1947 387,1947",
        "885,1459 885,1473 897,1503 935,1545 921,1527 917,1507 905,1491 907,1483 893,1463",
        "1585,885 1595,909 1605,915 1691,1021 1693,1017 1679,995 1681,991 1795,1063 1769,1035 1767,1023 1689,921 1721,981 1743,1011 1741,1015 1671,961 1609,901 1637,935 1633,939",
        "1665,873 1727,959 1729,951 1713,937 1713,923 1709,929 1701,921 1687,895",
        "1661,359 1657,365 1671,411 1679,411 1665,369 1661,369",
        "771,325 721,377 759,343",
        "899,301 901,345 919,405",
        "809,297 785,323 757,383 745,427 737,495 775,431 825,371 829,379 815,429 815,447 819,445 823,417 849,349 851,333 829,349 765,423 759,425 779,355 791,325",
        "1001,273 1021,353 1051,415 1023,311 1027,309 1065,351 1067,343 1057,325 1025,301",
        "905,273 925,337 947,385 981,443 1019,491 983,401 967,325 961,321 969,387 909,273",
        "1053,269 1113,333 1177,391 1181,389 1129,297 1135,291 1213,311 1271,335 1325,367 1277,301 1191,229 1201,227 1239,235 1303,257 1305,253 1281,229 1239,203 1243,199 1273,207 1331,235 1287,205 1293,203 1329,215 1297,197 1253,185 1191,177 1267,233 1189,217 1169,217 1199,241 1261,307 1257,311 1215,293 1103,265 1125,309 1125,319 1083,285",
        "1269,63 1263,65 1261,59 1251,59 1257,61 1233,65"
    ]),
    asukaInk(18.0, 2.0, 2.0, 0, [
        "379,2223 371,2233 373,2253 367,2255 367,2241 353,2269 349,2301 359,2283 363,2295 349,2317 349,2367 369,2367",
        "985,2041 967,2055 965,2065 979,2075 991,2059 979,2053",
        "393,2021 377,2023 377,2035 365,2049 365,2057 383,2039 393,2045 361,2097 329,2209 321,2221 269,2223 257,2203 285,2213 319,2213 339,2103 359,2065 347,2071 337,2067 341,2065 321,2069 319,2083 283,2145 275,2131 275,2105 261,2093 273,2115 271,2161 253,2175 249,2171 263,2115 255,2109 255,2101 255,2137 243,2169 243,2193 263,2229 329,2221 357,2119 373,2081 395,2055",
        "1331,1863 1317,1855 1295,1855 1265,1865 1239,1887 1231,1907 1235,1923 1265,1927 1299,1911 1301,1915 1281,1929 1291,1925 1327,1889",
        "1327,1867 1323,1881 1313,1869 1263,1893 1247,1907 1259,1915 1265,1899 1293,1883 1309,1881 1311,1893 1289,1913 1269,1921 1249,1921 1235,1905 1237,1895 1273,1867 1295,1859 1319,1859",
        "795,1751 791,1757 797,1753 815,1759 837,1777 857,1813 857,1831 843,1841 827,1793 813,1777 795,1771 787,1785 799,1815 827,1843 853,1847 861,1837 855,1791 825,1757",
        "801,1777 827,1803 831,1817 825,1821 809,1793 813,1815 837,1837 835,1841 823,1837 805,1817 797,1793",
        "1629,1449 1629,1461 1595,1501 1567,1523 1551,1549 1549,1595 1557,1691 1553,1881 1571,1891 1593,1887 1593,1877 1561,1881 1557,1873 1561,1675 1555,1549 1559,1533 1585,1515 1623,1473",
        "79,1415 75,1459 83,1493 101,1513 151,1545 139,1531 135,1507 111,1457",
        "1713,1351 1695,1371 1693,1393 1693,1383 1715,1357 1729,1353 1745,1363 1701,1433 1689,1425 1687,1395 1687,1425 1703,1447 1729,1451 1753,1429 1757,1405 1755,1417 1737,1439 1721,1447 1707,1441 1749,1365 1741,1351",
        "1597,1327 1565,1331 1559,1343 1547,1417 1525,1491 1517,1489 1517,1503 1511,1509 1507,1595 1511,1637 1495,1693 1467,1733 1437,1763 1403,1783 1407,1787 1399,1799 1409,1787 1413,1791 1405,1857 1395,1889 1401,1897 1395,1933 1393,1925 1403,1993 1401,2035 1349,2135 1371,2367 1393,2367 1395,2205 1415,2113 1431,2069 1459,2029 1479,2011 1459,1933 1471,1825 1519,1669 1547,1495 1567,1435 1591,1407 1591,1397 1585,1397 1567,1417 1563,1415 1581,1379 1557,1397 1561,1349 1571,1335",
        "755,1161 717,1131 633,1155 617,1171 573,1245 551,1261 345,1275 257,1289 249,1277 249,1261 247,1265 243,1261 241,1241 233,1239 233,1227 225,1227 135,1285 115,1321 137,1291 187,1269 219,1243 169,1267 223,1231 233,1241 245,1283 257,1295 381,1279 537,1271 537,1277 263,1397 217,1399 153,1389 171,1407 223,1431 185,1433 155,1425 163,1435 231,1455 297,1453 281,1465 199,1477 319,1507 309,1473 311,1453 307,1461 307,1433 321,1423 363,1411 453,1371 465,1375 697,1263 737,1319 755,1187 739,1235 727,1227 703,1177 675,1179 669,1201 657,1213 589,1243 585,1239 641,1161 659,1151 717,1139 751,1167",
        "897,1103 879,1173 887,1201 889,1197 919,1217 915,1221 933,1225 935,1233 987,1259 983,1261 989,1259 1043,1289 1075,1327 1087,1361 1099,1369 1131,1415 1173,1413 1169,1411 1205,1389 1209,1379 1231,1365 1255,1333 1279,1319 1345,1309 1419,1287 1451,1285 1453,1277 1457,1285 1461,1173 1457,1163 1443,1163 1409,1179 1335,1195 1317,1207 1243,1227 1203,1285 1173,1313 1159,1317 1141,1301 1101,1215 1049,1185 1027,1163 1031,1175 975,1137 913,1077",
        "881,1171 891,1153 899,1113 907,1105 1095,1219 1113,1247 1135,1307 1153,1327 1167,1327 1181,1317 1247,1235 1453,1169 1459,1173 1459,1253 1449,1267 1417,1281 1261,1317 1181,1393 1149,1411 1113,1379 1061,1291 933,1219 903,1197",
        "1327,1073 1287,1097 1279,1117 1297,1121 1329,1101 1297,1119 1283,1117 1287,1103",
        "1031,1035 1033,1045 1027,1051 1031,1089 1087,1125 1093,1115 1085,1099",
        "609,1033 581,1031 567,1037 551,1055 543,1101 555,1117 581,1121 603,1109 605,1103 585,1109 587,1041",
        "581,1039 581,1111 563,1115 551,1101 551,1077 561,1053",
        "943,935 971,959 975,965 975,971 971,977 975,971 983,967 1007,981 993,969 967,955 947,935",
        "913,897 915,903 933,925",
        "1087,839 1083,857 1091,867 1103,875 1089,855",
        "979,777 953,783 961,783",
        "815,777 819,801 825,807 817,793",
        "825,767 829,779 841,797 855,809 867,815 875,829 867,813 859,811 839,793",
        "923,721 927,735 937,747 937,743 929,737",
        "817,703 815,753 817,753 815,741 817,731 827,741 835,761 845,773 847,783 859,799 817,719 819,707",
        "1149,701 1169,741 1165,745 1149,737 1181,755 1165,733",
        "1033,691 1035,699 1029,701 1053,719 1037,701",
        "853,657 871,703 869,711 861,711 871,719 871,723 867,727 857,725 855,727 865,731 893,753 879,729 881,719 889,707 913,687 921,689 919,717 921,697 931,685 943,681 953,687 951,717 953,709 961,725 971,719 961,715 953,701 953,689 957,685 965,685 973,689 987,703 995,705 1005,717 999,701 989,691 967,679 951,675 947,671 921,671 911,675 887,691 879,705 873,705 869,695 869,685 867,687 863,683",
        "1411,647 1409,717 1419,663 1439,701 1423,721 1427,725 1433,713 1443,709 1447,725 1449,701 1439,701 1423,661",
        "1317,643 1305,655 1311,659 1313,673 1305,695 1297,703 1281,711 1269,707 1263,701 1263,695 1259,699 1263,705 1269,709 1281,711 1297,705 1305,697 1313,681",
        "1483,639 1499,667 1499,677 1495,679 1475,709 1475,713 1447,757 1431,771 1411,771 1405,767 1403,781 1395,795 1395,801 1379,843 1343,905 1299,957 1233,1023 1209,1043 1175,1061 1151,1059 1079,1019 1051,1007 1045,1001 1015,983 1011,983 1021,999 1027,1021 1029,1013 1043,1027 1047,1027 1049,1031 1131,1079 1143,1091 1145,1101 1157,1121 1169,1133 1177,1135 1185,1133 1217,1077 1255,1059 1271,1047 1275,1047 1277,1043 1293,1037 1307,1027 1335,1001 1341,999 1375,951 1377,945 1385,947 1387,943 1385,941 1385,903 1377,883 1369,873 1369,865 1393,817 1395,803 1403,781 1409,775 1433,775 1441,771 1453,757 1455,751 1463,747 1463,739 1475,715 1499,681 1507,689 1503,671",
        "1347,903 1351,907 1351,915 1335,945 1297,987 1249,1019 1245,1015 1293,967 1301,955 1323,933 1339,909",
        "1381,903 1381,925 1373,947 1335,991 1327,1005 1315,1017 1285,1037 1217,1071 1209,1079 1197,1107 1183,1125 1169,1125 1159,1113 1155,1101 1141,1081 1137,1081 1127,1071 1061,1033 1043,1019 1031,1005 1035,1001 1063,1021 1099,1035 1139,1059 1163,1067 1181,1067 1199,1059 1233,1033 1265,1017 1301,989 1325,965 1341,943 1353,917 1357,893 1365,883 1369,883 1375,889",
        "869,627 871,635 869,647 869,641 877,637 899,641 959,667 963,667 953,661 937,657 935,653 949,651 953,655 969,659 949,651 927,647 921,643 909,643 903,639 875,637 869,633",
        "1207,625 1165,655 1165,659 1171,651",
        "1369,641 1361,643 1345,631 1347,627 1357,625 1361,621 1349,627 1341,627 1331,619 1327,619 1293,581 1305,597 1303,601 1273,587 1287,597 1307,603 1315,611 1313,613 1259,611 1253,615 1247,615 1235,623 1215,643 1201,669 1239,633 1245,635 1259,623 1275,625 1277,637 1275,645 1279,661 1293,655 1277,643 1277,627 1283,621 1301,621 1313,631 1315,639 1313,629 1315,627 1325,629 1345,643 1351,651 1351,663 1345,677 1351,673 1361,651",
        "1269,585 1255,581 1249,587 1229,595 1161,645 1173,639 1231,597 1259,585",
        "1139,565 1143,591 1147,597 1153,621",
        "1289,535 1295,541 1311,549 1315,553 1311,557 1319,555 1325,557 1339,567 1319,551 1311,549",
        "655,231 655,275 663,287 663,301 665,279 659,281 661,247",
        "715,151 703,151 695,177",
        "1435,69 1449,71 1471,93 1487,151 1491,213 1489,197 1497,197 1497,147 1483,91 1457,63",
        "1369,27 1377,27 1379,31 1371,33 1395,45 1393,39 1405,33 1397,19"
    ]),
    asukaInk(82.0, 86.0, 101.0, 0, [
        "1531,2029 1523,2033 1513,2057 1493,2083 1493,2219 1465,2325 1459,2367 1467,2367 1507,2227 1515,2177 1515,2083 1523,2045",
        "1547,1979 1527,2005 1493,2037 1493,2043 1531,2009 1543,1993",
        "1309,1885 1297,1885 1267,1901 1263,1917 1277,1915 1299,1903 1307,1895",
        "1325,1869 1311,1861 1275,1869 1241,1895 1239,1907 1243,1911 1267,1887 1313,1865 1323,1873",
        "801,1781 805,1811 817,1829 827,1835 811,1817 805,1791 813,1793 817,1809 825,1819 829,1815 815,1791",
        "821,1803 825,1817 819,1811",
        "799,1759 795,1767 811,1773 833,1797 843,1835 849,1837 855,1829 855,1817 847,1797 825,1769 813,1761",
        "237,1489 289,1569 325,1657 379,1747 319,1617 303,1561 287,1525 267,1497",
        "145,1401 167,1417 187,1419 171,1417 171,1411",
        "1749,1371 1745,1371 1737,1393 1709,1435 1711,1443 1727,1443 1743,1429 1751,1405",
        "1747,1373 1751,1375 1749,1385 1745,1381",
        "1735,1357 1717,1359 1699,1383 1695,1399 1699,1431 1741,1367 1741,1361",
        "231,1245 217,1261 137,1309 117,1329 233,1265",
        "581,1043 561,1057 553,1081 553,1099 567,1113 579,1109",
        "605,1037 589,1041 589,1107 599,1103 615,1077 615,1047",
        "1297,965 1249,1015 1257,1013 1289,989 1255,1013 1251,1011",
        "1301,951 1227,1025 1205,1043 1179,1057 1171,1059 1155,1057 1099,1029 1081,1017 1081,1019 1149,1055 1161,1059 1173,1059 1205,1043 1237,1017",
        "1339,933 1325,953 1293,987 1329,949",
        "1367,885 1363,891 1355,927 1337,955 1335,967 1315,993 1295,1013 1299,1017 1297,1023 1319,1009 1367,951 1367,947 1371,945 1369,935 1373,933 1375,899",
        "1297,1015 1299,1013 1303,1015 1301,1017",
        "991,771 977,775 981,779",
        "1257,723 1259,727 1267,727 1267,725",
        "883,723 883,733 897,755 895,757 903,763 883,733",
        "907,707 891,723 889,731",
        "1327,705 1325,707 1327,709 1323,713 1319,711 1321,709 1317,715 1327,711",
        "885,719 891,709 907,693 915,691 917,693 915,713 927,741 937,751 945,743 949,747 943,757 949,763 961,767 947,761 943,755 949,751 953,757 965,763 973,763 981,757 987,747 989,737 985,715 989,707 995,719 993,749 981,765 973,769 965,769 979,767 989,757 995,745 995,717 991,709 995,707 1005,719 995,707 987,705 981,697 987,707 985,711 975,715 963,713 959,709 957,697 959,687 973,691 977,695 963,687 957,689 959,709 977,719 965,733 959,733 947,723 943,713 947,689 945,687 939,691 933,691 927,707 929,723 941,745 935,749 927,741 915,711 917,689 903,695",
        "1241,637 1237,637 1201,673 1199,669 1201,675 1235,639 1239,639 1241,643 1237,647 1235,657 1239,675 1235,657",
        "1313,637 1313,645 1305,653 1295,653 1279,641 1279,631 1279,641 1297,655 1289,673 1279,681 1265,669 1263,645 1267,633 1255,639 1249,651 1249,669 1257,685 1253,695 1241,679 1261,707 1277,715 1285,713 1277,715 1267,711 1257,701 1257,697 1263,691 1267,695 1267,701 1273,705 1291,703 1301,695 1307,685 1307,667 1301,655 1313,645",
        "1263,683 1265,687 1257,693 1255,691",
        "1319,629 1337,643 1335,647 1339,653 1335,645 1337,643 1343,645 1347,653 1347,649 1339,641 1317,629 1319,665 1313,689 1299,707 1289,711 1299,707 1315,685 1319,669 1319,639 1317,637",
        "1249,613 1233,621 1209,647 1201,665 1207,651 1219,635 1239,617",
        "1311,599 1323,613 1343,625 1349,625 1343,625 1323,613",
        "1257,597 1261,599 1257,601 1271,599 1271,597",
        "1277,593 1305,607 1295,609 1311,611 1305,605"
    ]),
    asukaInk(112.0, 20.0, 24.0, 0, [
        "1109,2363 1109,2367 1129,2365 1123,2359",
        "1103,2361 1087,2361 1081,2367 1103,2367",
        "923,2367 1025,2365 1021,2355 1005,2357 989,2345 939,2349",
        "781,2367 873,2367 875,2361 859,2337 843,2331 845,2323 833,2329 817,2317 807,2329 801,2325 801,2335",
        "547,2005 541,2011 537,2003 475,2077 425,2121 411,2123 409,2131 389,2141 371,2137 371,2115 365,2125 365,2161 351,2195 355,2219 367,2209 369,2213 369,2191 379,2169 409,2143 423,2121 433,2119 479,2071 483,2073 453,2131 439,2143 435,2165 429,2167 399,2223 387,2293 387,2367 393,2355 393,2309 409,2221 433,2181 437,2155 445,2151 499,2057",
        "1377,1991 1343,2117 1357,2061 1375,2053 1391,2017 1393,2031 1393,2007 1385,1999 1379,2001",
        "547,1917 519,1947 517,1957 483,1975 429,1985 415,1971 417,1979 419,1971 425,1989 447,1991 471,1981 477,1985 451,2001 439,2019 415,2031 407,2053 383,2079 377,2095 375,2091 373,2107 393,2067 457,2007 465,1993 479,1989 513,1961 533,1971 521,1955 543,1923 549,1925",
        "1205,1897 1165,1909 1103,1917 1089,1929 1067,1935 1053,1951 1033,1999 1029,2019 1035,2029 1029,2035 1059,2043 1015,2047 1021,2055 1071,2049 1069,2057 1077,2061 1061,2081 997,2107 997,2125 979,2151 981,2185 969,2239 973,2247 957,2261 951,2289 959,2299 949,2297 949,2303 971,2295 1039,2299 1045,2291 1055,2291 1057,2299 1065,2297 1075,2287 1079,2269 1069,2261 1065,2269 1073,2275 1061,2277 1059,2269 1047,2271 1037,2259 1041,2267 1029,2269 1025,2263 1031,2259 1025,2253 1047,2255 1065,2243 1071,2245 1071,2237 1079,2235 1077,2255 1093,2263 1105,2251 1111,2259 1121,2257 1175,2203 1201,2145 1203,2153 1189,2181 1199,2189 1175,2233 1175,2249 1159,2279 1163,2291 1151,2305 1155,2345 1163,2351 1173,2341 1179,2343 1155,2367 1169,2367 1185,2353 1181,2347 1189,2335 1177,2337 1167,2331 1173,2279 1193,2203 1217,2149 1213,2143 1211,2159 1201,2161 1213,2129 1209,2125 1217,2083 1231,2049 1233,2057 1231,2043 1235,2037 1237,2045 1239,2017 1251,1999 1219,2041 1195,2055 1193,2063 1179,2069 1163,2061 1179,2045 1197,2039 1207,2023 1227,2017 1247,1993 1231,2011 1227,2007 1267,1957 1221,1957 1205,1935",
        "1081,2043 1049,2053 1027,2047",
        "1325,1823 1311,1813 1281,1809 1247,1845 1259,1845 1267,1835 1291,1827 1325,1831",
        "901,1801 885,1803 881,1821 879,1813 877,1879 849,1889 843,1901 837,1897 837,1903 829,1905 853,1945 853,1955 845,1957 843,1965 821,1961 793,1927 791,1905 783,1893 787,1889 795,1899 815,1901 819,1855 781,1811 785,1841 799,1861 797,1891 791,1891 777,1869 777,1855 779,1903 767,1909 765,1917 753,1905 739,1903 701,1943 677,1951 675,2009 683,2091 687,2099 691,2095 693,2141 699,2143 707,2195 735,2271 737,2307 733,2309 693,2263 687,2241 677,2233 669,2207 657,2195 655,2253 675,2297 681,2299 683,2315 691,2317 691,2331 715,2367 723,2367 707,2335 693,2329 691,2309 671,2267 665,2265 657,2233 661,2225 671,2241 669,2231 675,2231 693,2275 743,2349 757,2357 759,2339 701,2153 681,2027 677,1951 683,1951 685,1963 697,1967 701,1963 705,1967 701,1975 713,1981 699,1989 701,1997 695,1999 715,2039 713,2047 705,2049 707,2057 725,2065 719,2085 707,2099 709,2133 701,2107 713,2173 739,2199 749,2235 769,2259 793,2269 789,2283 797,2285 793,2291 807,2305 837,2295 849,2299 867,2285 877,2285 891,2265 887,2249 895,2237 887,2231 891,2209 883,2201 889,2191 921,2173 929,2089 947,2071 943,2067 947,2063 921,2043 933,2039 917,2025 905,2025 895,2015 891,2019 887,2005 897,1989 913,1987 937,2001 973,2007 987,1997 999,1955 999,1925 975,1907 939,1857 919,1851 899,1835 907,1825",
        "721,1943 729,1949 723,1965 715,1959",
        "121,1763 111,1771 119,1791 129,1797",
        "771,1727 777,1747 791,1733 797,1735 793,1741 821,1731 789,1713 779,1713",
        "1193,1673 1183,1683 1165,1675 1153,1681 1151,1675 1151,1689 1173,1691 1191,1701",
        "1019,1645 1021,1661 1033,1665 1047,1657 1047,1663 989,1719 965,1731 969,1735 963,1741 931,1751 923,1765 929,1785 941,1797 971,1797 993,1787 1013,1793 1029,1809 1031,1833 1027,1827 1019,1837 1013,1825 995,1825 981,1831 979,1843 989,1859 1011,1871 1015,1905 1035,1919 1073,1901 1085,1887 1125,1879 1139,1869 1137,1859 1115,1839 1115,1819 1121,1823 1125,1815 1177,1849 1199,1843 1227,1805 1221,1791 1179,1753 1157,1699 1165,1747 1147,1763 1067,1759 1019,1737 1011,1729 1011,1717 1057,1651",
        "81,1569 87,1581 85,1615 81,1615 87,1621 91,1591",
        "97,1533 95,1545 111,1573 115,1597 145,1631 199,1719 283,1815 337,1901 339,1917 327,1931 325,1951 335,1955 361,1945 369,1949 371,1943 379,1945 357,1945 347,1939 351,1897 243,1739 213,1711 177,1653 165,1643 137,1585 139,1547",
        "497,1393 469,1447 475,1445 473,1439",
        "19,1385 15,1401 51,1453 57,1451 67,1421 57,1411 55,1417",
        "1623,1343 1639,1465 1567,1549 1575,1627 1569,1861 1577,1863 1599,1805 1609,1741 1613,1749 1605,1809 1613,1809 1627,1789 1615,1817 1633,1781 1623,1783 1619,1777 1617,1741 1629,1717 1643,1715 1651,1723 1657,1707 1653,1715 1653,1695 1639,1711 1635,1701 1625,1717 1621,1709 1611,1735 1615,1673 1635,1659 1675,1663 1683,1637 1677,1617 1689,1545 1733,1489 1743,1469 1737,1467 1763,1431 1743,1455 1751,1453 1723,1473 1727,1477 1717,1475 1713,1481 1699,1479 1681,1459 1681,1453 1687,1457 1693,1453 1681,1437 1675,1445 1667,1437 1673,1449 1655,1463 1641,1457 1645,1453 1637,1449",
        "1801,1327 1801,1363 1795,1379 1799,1391",
        "1457,1317 1459,1327 1467,1329 1463,1335 1469,1349 1475,1345 1471,1353 1489,1405 1487,1417 1479,1409 1473,1419 1495,1473 1491,1485 1497,1487 1497,1507 1497,1463 1485,1427 1489,1405 1473,1353 1479,1353 1503,1415 1513,1419 1519,1435 1539,1413 1545,1371 1535,1411 1529,1417 1513,1417 1489,1353 1485,1355 1493,1367 1491,1375",
        "855,1219 817,1247 793,1277 801,1253 827,1227 781,1275 767,1253 763,1201 759,1207 759,1283 771,1293 781,1281 783,1287 789,1275 793,1277 789,1285 799,1271 803,1275 787,1305 791,1317 787,1349 759,1399 755,1425 747,1437 751,1445 755,1419 759,1415 761,1421 771,1389 773,1393 783,1363 785,1369 783,1357 791,1349 793,1353 791,1343 801,1327 797,1287 821,1251",
        "309,1191 245,1229 249,1231 245,1235 303,1199 313,1209",
        "383,1173 375,1185 403,1201 403,1181 401,1189 391,1177 379,1183",
        "379,1135 363,1151 375,1149 367,1157 371,1161 379,1155 373,1153 381,1145 375,1139",
        "1447,1083 1451,1141 1443,1159 1455,1153",
        "1553,1053 1549,1083 1543,1065 1557,1141 1557,1187 1559,1133 1563,1141 1567,1197 1563,1305 1575,1319 1611,1319 1621,1339 1613,1319 1581,1317 1565,1297 1567,1173 1559,1115 1559,1129 1553,1131 1553,1107 1559,1111 1555,1087 1555,1103 1549,1101 1549,1083 1557,1053 1577,1057",
        "661,1141 619,1153 615,1143 629,1123 617,1129 607,1119 589,1131 599,1135 595,1139 577,1141 615,1135 601,1145 563,1147 549,1141 531,1121 529,1097 533,1077 535,1087 537,1057 551,1037 535,1061 539,1065 535,1071 533,1067 529,1083 531,1125 551,1147 557,1145 569,1157 593,1149 613,1157 561,1241 529,1255 371,1263 273,1279 391,1263 497,1261 561,1247 611,1169 609,1163 639,1145",
        "1327,1021 1317,1033 1309,1035 1311,1039 1301,1047 1239,1083 1227,1095 1209,1123 1207,1117 1207,1127 1199,1141 1181,1151 1165,1149 1141,1125 1137,1107 1133,1109 1125,1099 1113,1091 1105,1095 1103,1103 1109,1119 1105,1125 1107,1131 1097,1143 1091,1145 1087,1141 1065,1135 1041,1117 1023,1119 1021,1129 1027,1143 1039,1153 1037,1157 1043,1157 1051,1165 1069,1173 1079,1183 1089,1185 1101,1191 1113,1203 1119,1203 1121,1205 1119,1207 1129,1213 1139,1227 1145,1225 1149,1229 1151,1223 1155,1221 1159,1223 1157,1225 1155,1281 1163,1293 1173,1295 1177,1289 1181,1289 1177,1273 1175,1277 1173,1275 1173,1237 1165,1231 1169,1227 1163,1227 1147,1209 1149,1207 1149,1187 1159,1177 1173,1177 1163,1175 1169,1169 1177,1169 1191,1159 1199,1157 1201,1159 1205,1149 1227,1125 1233,1123 1241,1115 1245,1107 1265,1089 1267,1083 1289,1063 1293,1065 1293,1061 1301,1055",
        "993,1015 979,1019 981,1021 977,1025 969,1021 971,1029 965,1033 967,1039 965,1043 969,1045 957,1049 959,1055 953,1059 955,1061 951,1063 947,1059 949,1063 947,1065 943,1063 937,1071 937,1081 943,1093 979,1115 985,1115 991,1107 991,1101 1005,1093 1011,1085 1011,1033 1007,1029 1009,1025 1005,1031 999,1029 1003,1023 997,1017 993,1019 991,1017",
        "987,1023 989,1017 995,1021 991,1025",
        "1453,1011 1459,1031 1457,1051 1453,1035 1451,1041 1455,1075 1455,1061 1461,1063 1469,1111",
        "577,969 539,999 551,995 515,1031 505,1033 495,1051",
        "1383,963 1385,969 1389,971 1391,983 1391,977 1393,975 1395,977 1399,995 1419,1013 1425,1023 1427,1033 1435,1039 1443,1065 1435,1045 1435,1031 1431,1027 1431,1021 1427,1017 1421,999 1397,981 1393,967 1387,969",
        "923,943 909,947 899,961 895,959 897,965 889,973 887,969 885,971 887,973 847,1013 843,1029 837,1035 839,1041 827,1051 823,1049 819,1055 833,1057 845,1067 863,1087 863,1093 873,1105 871,1109 881,1125 877,1131 871,1163 881,1131 879,1127 881,1125 883,1127 877,1117 881,1103 881,1095 877,1089 881,1083 881,1077 897,1057 897,1047 907,1029 905,1017 913,1013 911,1007 913,999 919,997 917,995 925,983 939,973 937,949 927,947",
        "659,925 679,927 687,923 729,921 743,923 753,929 759,937 759,973 761,967 765,971 769,989 779,999 777,1001 783,1005 785,1013 799,1033 799,1055 791,1081 781,1095 781,1103 777,1107 775,1103 779,1111 775,1117 771,1117 775,1123 767,1129 767,1135 761,1139 757,1147 725,1123 715,1125 699,1123 661,1137 671,1137 673,1133 681,1133 701,1125 719,1125 731,1133 737,1133 755,1147 765,1147 771,1143 775,1131 779,1133 779,1141 781,1133 777,1131 777,1123 781,1121 783,1129 785,1123 781,1121 781,1111 785,1109 785,1101 789,1099 789,1093 793,1089 795,1101 795,1095 805,1077 801,1083 797,1081 797,1075 801,1073 809,1027 817,1023 819,1005 825,1001 829,985 839,975 839,969 849,965 847,961 857,953 859,947 857,939 851,937 843,939 841,935 821,935 807,927 801,929 775,921 759,921 745,915 725,917 721,915 713,919 687,919",
        "641,573 629,579 621,597 609,655",
        "765,477 747,531 753,517 757,601 757,515",
        "721,391 697,431 699,441",
        "691,203 669,247 679,277 687,285 697,285 675,261 669,245",
        "779,155 769,153 773,157 769,163 775,167 749,197 775,169",
        "1465,101 1455,135 1443,137 1433,149 1417,139 1427,149 1459,153 1467,169 1473,131",
        "1317,63 1359,95 1351,99 1389,117 1417,145 1393,117 1379,107 1375,111 1373,103 1323,69 1327,65 1321,59 1327,53"
    ]),
    asukaInk(187.0, 35.0, 36.0, 0, [
        "621,2309 621,2367 639,2367 633,2359 641,2363 639,2349 629,2343",
        "597,2279 581,2367 593,2367",
        "597,2245 611,2289 605,2257 623,2259",
        "609,2223 603,2237 617,2245",
        "1247,2027 1233,2065 1225,2119 1249,2103 1251,2107 1225,2137 1185,2255 1175,2323 1187,2329 1209,2311 1215,2315 1183,2367 1293,2367 1273,2299 1269,2333 1233,2335 1213,2303 1201,2309 1193,2305 1189,2289 1205,2201 1213,2195 1229,2143 1239,2135 1239,2121 1247,2113 1257,2157 1253,2209 1259,2219 1261,2279 1271,2295 1261,2277 1259,2177 1251,2107 1257,2105 1267,2171 1265,2077 1257,2033",
        "1261,2095 1265,2099 1261,2109 1249,2103",
        "1245,2069 1251,2081 1247,2103 1237,2097 1239,2075",
        "525,1975 463,2013 437,2041 443,2051 437,2057 407,2059 387,2085 375,2129 387,2131 411,2119 481,2063 527,2009 531,1985",
        "515,1989 521,2001 483,2053 433,2099 409,2111 409,2119 389,2121 385,2107 397,2083 423,2057 441,2055 453,2031 475,2011 495,2001 501,1991",
        "667,1955 625,1965 565,1995 493,2075 461,2133 429,2215 405,2309 401,2367 409,2367 411,2301 435,2211 445,2199 479,2109 501,2075 521,2059 533,2035 573,1999 573,1993 643,1963 659,1973 629,2117 631,2215 627,2221 617,2217 641,2249 649,2273 637,2267 665,2297 675,2339 691,2359 685,2367 703,2367 651,2257 637,2193 645,2053 651,2051 653,2013 669,1967",
        "541,1915 515,1877 495,1871 433,1907 485,1883 509,1881 531,1907 529,1925 495,1947 445,1967 431,1967 409,1933 377,1927 413,1907 429,1909 425,1905 431,1895 389,1913 383,1907 359,1929 367,1939 403,1929 423,1969 445,1975 507,1943",
        "761,1827 753,1827 707,1879 705,1875 697,1881 701,1885 719,1877 721,1885 689,1935 651,1935 645,1921 645,1927 609,1955 615,1949 615,1955 653,1941 689,1943 743,1867 757,1891 763,1891 765,1879 773,1877",
        "749,1843 759,1855 751,1867 737,1857",
        "1481,1685 1473,1691 1443,1677 1417,1677 1355,1709 1317,1721 1265,1717 1205,1687 1205,1703 1223,1729 1263,1761 1305,1775 1353,1779 1397,1769 1427,1751 1457,1725",
        "153,1559 147,1565 179,1645 285,1779 367,1893 411,1883 415,1887 411,1895 453,1871 463,1861 447,1857 403,1769 359,1765 337,1757 291,1707 205,1591 187,1573",
        "163,1573 177,1573 219,1611 255,1659 269,1693 303,1729 307,1727 307,1735 327,1759 351,1769 379,1769 403,1785 429,1835 435,1833 437,1849 449,1865 423,1883 375,1881 347,1861 289,1771 181,1641 179,1623 165,1605 159,1581",
        "1721,1531 1709,1543 1703,1573 1707,1567 1713,1571 1715,1555 1725,1541",
        "745,1483 747,1489 735,1503 731,1561 739,1597 759,1641 785,1663 785,1669 843,1701 897,1707 961,1689 989,1671 1009,1649 1011,1621 965,1569 1011,1623 1009,1647 973,1659 891,1661 849,1643 755,1569 743,1553 747,1483 763,1455",
        "97,1323 81,1323 81,1329 69,1331 49,1351 37,1353 27,1367 27,1381 57,1405 71,1403 83,1363 93,1349",
        "71,1351 75,1363 65,1383 53,1387 39,1377 43,1363",
        "767,1415 769,1425 781,1427 823,1405 857,1401 887,1417 891,1401 901,1393 921,1407 949,1451 951,1475 941,1495 941,1509 951,1537 1017,1617 1023,1641 1073,1619 1061,1659 1023,1723 1031,1735 1067,1747 1111,1753 1151,1751 1157,1745 1157,1731 1143,1679 1153,1647 1175,1669 1187,1671 1213,1639 1281,1603 1343,1537 1361,1497 1337,1527 1333,1541 1323,1545 1265,1607 1207,1637 1185,1659 1159,1651 1145,1635 1139,1669 1151,1731 1145,1745 1137,1749 1087,1745 1041,1735 1035,1723 1037,1711 1075,1645 1075,1617 1027,1625 965,1547 947,1517 947,1483 953,1469 949,1445 925,1411 901,1393 889,1403 837,1395 821,1399 805,1415 775,1413 777,1395 797,1355 837,1317 835,1301 821,1295 819,1275 869,1223 893,1225 903,1237 945,1253 955,1265 987,1283 1011,1289 1013,1297 1043,1319 1069,1363 1075,1359 1077,1373 1103,1417 1097,1429 1077,1437 1061,1483 1063,1521 1081,1537 1137,1541 1165,1555 1191,1553 1197,1535 1185,1515 1203,1505 1205,1481 1209,1491 1213,1483 1201,1447 1183,1437 1191,1419 1221,1401 1261,1359 1257,1355 1277,1341 1313,1329 1351,1327 1407,1309 1431,1309 1459,1339 1467,1367 1467,1389 1453,1399 1451,1411 1473,1457 1487,1515 1479,1519 1437,1485 1409,1481 1401,1473 1453,1505 1483,1543 1495,1541 1491,1495 1455,1403 1457,1397 1471,1401 1475,1397 1475,1371 1449,1307 1439,1301 1275,1337 1169,1431 1135,1437 1097,1397 1039,1305 893,1217 869,1213 847,1229 813,1269 813,1307 817,1305 817,1311 835,1303 803,1343",
        "1077,1443 1087,1437 1117,1435 1137,1449 1141,1465 1133,1487 1133,1517 1155,1483 1147,1479 1147,1465 1157,1453 1175,1449 1201,1457 1203,1497 1169,1517 1173,1525 1193,1533 1193,1543 1143,1545 1137,1521 1107,1535 1079,1531 1065,1513 1067,1475 1071,1469 1073,1473",
        "381,1197 367,1193 371,1181 355,1181 353,1177 361,1173 347,1167 315,1191 315,1215 297,1219 291,1211 263,1229 261,1239 267,1241 261,1245 287,1231 373,1207",
        "345,1177 363,1195 355,1207 331,1213 323,1195",
        "1347,1111 1299,1135 1273,1139 1267,1133 1265,1109 1211,1161 1161,1185 1157,1191 1161,1219 1187,1225 1189,1279 1201,1273 1233,1223 1309,1199 1367,1161 1371,1143",
        "1353,1131 1359,1157 1341,1179 1237,1217 1237,1223 1223,1227 1203,1255 1201,1267 1187,1217 1181,1221 1167,1215 1161,1205 1167,1189 1215,1167 1255,1131 1265,1131 1271,1141 1291,1141 1335,1121",
        "1615,1075 1625,1085 1619,1087 1641,1097 1661,1097 1663,1103 1657,1105 1665,1105 1681,1119 1663,1139 1663,1157 1671,1175 1723,1241 1737,1247 1757,1241 1739,1245 1703,1213 1683,1185 1667,1147 1667,1133 1677,1123 1689,1123 1733,1149 1721,1131 1687,1099",
        "825,1065 809,1075 771,1187 769,1229 777,1255 787,1263 823,1225 835,1223 845,1211 849,1215 863,1187 873,1119",
        "825,1079 847,1099 863,1131 859,1175 851,1201 791,1249 777,1237 773,1205 801,1103 809,1087",
        "1563,1065 1563,1111 1577,1185 1579,1305 1595,1311 1611,1307 1625,1323 1639,1381 1643,1441 1657,1441 1651,1399 1663,1363 1681,1343 1661,1379 1661,1401 1675,1411 1679,1381 1695,1351 1683,1349 1693,1337 1681,1343 1715,1319 1729,1319 1729,1325 1763,1349 1773,1371 1777,1409 1795,1363 1793,1291 1777,1193 1773,1197 1747,1165 1761,1195 1759,1237 1765,1221 1777,1215 1787,1259 1791,1323 1781,1369 1771,1365 1739,1319 1721,1315 1705,1319 1647,1375 1639,1367 1627,1319 1613,1307 1589,1307 1581,1289 1581,1189 1569,1119 1569,1081 1583,1069 1605,1079 1583,1065",
        "645,1051 639,1075 619,1109 629,1101 627,1113 643,1093",
        "1339,1031 1327,1033 1307,1061 1329,1055 1333,1045 1339,1043",
        "1477,1017 1463,1019 1461,1041 1477,1127 1473,1313 1493,1351 1511,1405 1521,1407 1539,1379 1547,1337 1545,1131 1525,1035 1505,1023",
        "1479,1027 1523,1035 1543,1133 1539,1205 1547,1241 1541,1281 1543,1321 1535,1381 1523,1397 1513,1393 1479,1309 1485,1187 1479,1095 1469,1039",
        "1371,979 1359,991 1349,1017 1345,1019 1345,1043 1351,1049 1357,1063 1357,1073 1353,1083 1353,1103 1361,1119 1385,1147 1385,1151 1371,1169 1375,1173 1391,1173 1399,1169 1401,1171 1405,1167 1413,1167 1419,1161 1439,1157 1437,1153 1443,1143 1443,1091 1439,1083 1441,1073 1437,1069 1439,1067 1433,1047 1421,1033 1397,1013 1387,985 1379,979",
        "1375,991 1395,1011 1399,1025 1415,1035 1415,1041 1423,1047 1435,1073 1435,1121 1437,1123 1435,1135 1437,1137 1435,1147 1429,1153 1431,1157 1429,1159 1395,1161 1389,1153 1391,1151 1371,1125 1361,1107 1359,1097 1361,1061 1353,1047 1351,1033 1363,1001",
        "751,947 745,941 739,941 735,937 699,933 721,939 733,953 729,959 719,967 695,977 677,981 655,981 643,973 643,967 661,947 673,939 669,939 665,931 651,931 649,935 631,943 615,957 611,957 603,965 593,969 591,973 577,981 553,1001 501,1053 493,1067 491,1063 473,1093 461,1105 457,1103 459,1097 447,1097 425,1109 417,1107 419,1109 415,1113 409,1113 407,1117 403,1117 405,1119 401,1121 401,1153 409,1187 409,1199 405,1205 397,1209 387,1209 381,1213 371,1213 365,1217 355,1217 351,1221 329,1225 313,1233 295,1237 263,1253 265,1255 261,1267 265,1271 291,1271 299,1267 315,1267 325,1263 343,1263 355,1259 379,1259 399,1255 515,1251 539,1247 557,1237 597,1175 593,1169 593,1163 563,1165 549,1161 531,1149 519,1133 517,1103 537,1047 551,1031 577,1015 587,1011 611,1011 615,1015 609,1019 617,1019 641,1039 643,1045 637,1033 621,1021 623,1017 619,1017 607,1007 577,1007 573,1011 567,1011 561,1019 555,1011 559,1007 561,1009 557,1003 567,991 579,987 583,981 593,977 599,969 613,965 615,961 631,951 643,957 643,975 657,985 691,983 697,979 711,977 717,969 723,967 737,969 749,989 753,987 755,989 759,1009 767,1015 773,1029 781,1035 783,1059 775,1073 773,1087 753,1127 749,1123 747,1125 739,1123 725,1113 711,1111 689,1115 667,1123 663,1127 657,1127 653,1131 645,1131 641,1121 653,1097 655,1063 651,1041 643,1033 653,1047 653,1085 641,1115 629,1129 629,1139 637,1143 677,1125 695,1119 703,1119 709,1115 721,1115 745,1133 753,1135 757,1131 763,1131 775,1087 791,1051 789,1043 791,1041 759,997 749,967",
        "521,1053 511,1097 515,1137 533,1159 549,1161 553,1169 581,1179 561,1225 525,1243 507,1245 481,1243 299,1259 293,1253 303,1241 337,1225 375,1221 409,1209 415,1203 415,1187 405,1153 407,1127 427,1109 463,1105 479,1093 503,1053",
        "671,187 645,187 647,211 657,213 671,197",
        "747,183 713,183 695,203 691,217 679,229 675,249 687,265 697,269 711,253 713,257 737,203 745,197",
        "695,213 699,219 709,219 711,227 703,245 691,251 685,245",
        "725,193 727,201 715,207 713,199",
        "1333,67 1431,141 1459,105 1457,93 1395,57 1349,69 1351,55",
        "1377,71 1397,67 1419,73 1419,79 1449,97 1451,111 1435,135 1421,135 1421,129 1381,95 1373,81",
        "1447,41 1467,59 1481,61 1489,45 1489,35 1481,27 1465,27"
    ]),
    asukaInk(30.0, 32.0, 44.0, 0, [
        "1545,1563 1537,1573 1509,1721 1469,1847 1461,1933 1481,2011 1461,2029 1433,2069 1401,2183 1393,2263 1399,2351 1411,2347 1417,2353 1451,2353 1459,2359 1491,2219 1491,2083 1521,2033 1531,2027 1517,2083 1517,2177 1509,2227 1473,2349 1501,2313 1519,2251 1531,2171 1535,2073 1571,1895 1561,1897 1561,1891 1549,1883 1549,1855 1545,1863 1547,1767 1539,1653",
        "1547,1977 1551,1981 1533,2009 1493,2045 1491,2037",
        "1597,1343 1575,1347 1567,1355 1565,1375 1563,1369 1563,1387 1579,1375 1583,1379 1563,1417 1585,1395 1593,1397 1593,1407 1565,1445 1543,1535 1557,1513 1613,1455 1607,1377",
        "229,1267 127,1325 125,1333 119,1331 117,1355 91,1431 113,1457 143,1523 149,1521 171,1541 211,1557 303,1671 311,1691 353,1733 371,1739 323,1657 287,1569 235,1489 263,1493 277,1505 297,1541 321,1617 377,1739 381,1715 373,1697 369,1659 365,1663 333,1559 313,1511 277,1495 203,1481 195,1475 281,1463 295,1453 285,1459 231,1457 163,1437 155,1423 185,1431 221,1431 171,1409 151,1389 167,1387 217,1397 263,1395 537,1275 303,1291 295,1299 275,1303 255,1299",
        "143,1401 149,1399 171,1409 171,1415 189,1419 167,1419",
        "227,1249 217,1249 153,1291 145,1291 139,1297 145,1293 151,1297 139,1307",
        "753,1173 725,1149 721,1153 687,1147 689,1153 673,1151 681,1153 651,1159 633,1175 587,1241 657,1211 667,1201 673,1179 693,1173 705,1177 729,1227 737,1231 739,1199 749,1173 753,1185",
        "1369,885 1377,899 1375,933 1371,935 1373,943 1379,925 1379,903",
        "1365,885 1359,893 1351,927 1327,965 1277,1011 1251,1025 1245,1031 1233,1035 1191,1065 1181,1069 1155,1067 1139,1061 1099,1037 1051,1019 1063,1031 1073,1035 1077,1041 1141,1079 1149,1087 1161,1113 1169,1123 1183,1123 1191,1113 1195,1101 1201,1095 1203,1085 1217,1069 1265,1047 1309,1017 1297,1025 1295,1021 1301,1015 1295,1017 1293,1013 1313,993 1333,967 1333,959 1353,927 1361,891",
        "945,755 947,759 951,761 955,759 957,761 955,763 963,767 973,767 971,765 963,767 961,765 963,763 953,759 949,753",
        "945,755 949,753 951,757 947,759",
        "991,713 989,717 987,713 991,727 989,747 983,757 975,763 979,761 981,763 989,753 987,749 989,747 991,749 993,743",
        "945,683 931,687 923,697 923,715 919,719 921,725 923,719 927,729 925,731 923,729 925,733 927,729 931,733 929,739 927,737 931,743 929,741 931,737 937,741 927,723 925,705 933,689 939,689 945,685 949,689 945,713 949,723 955,729 965,731 975,719 965,715 973,719 961,727 955,721 953,711 953,717 951,719 949,717 951,687",
        "1303,655 1309,667 1309,683 1311,673 1309,659",
        "1273,625 1259,625 1245,637 1239,635 1243,637 1245,647 1243,649 1241,645 1239,649 1243,655 1239,669 1241,677 1245,683 1247,679 1255,689 1247,669 1247,651 1259,633 1265,631 1269,633 1265,645 1265,661 1267,669 1279,679 1283,677 1295,655 1279,663 1273,645 1275,637",
        "1243,669 1245,671 1243,679 1241,677"
    ]),
    asukaInk(101.0, 42.0, 34.0, 0, [
        "225,2171 223,2189 247,2217 249,2235 261,2251 319,2253 291,2245 295,2237 327,2229 261,2233 235,2187 241,2167 227,2185",
        "1355,2119 1341,2143 1337,2129 1347,2159 1351,2255 1363,2353 1345,2143",
        "969,2071 953,2107 947,2171 897,2347 899,2367 951,2187 949,2165 955,2163 953,2155 959,2149 957,2133 973,2079",
        "981,2037 969,2035 967,2045 959,2049 971,2051",
        "373,2007 381,2019 419,2007 383,2009 387,2001",
        "317,1963 315,1977 309,1979 337,2023 339,2017 315,1979",
        "1393,1939 1387,1969 1395,1973",
        "1035,1937 1013,1979 1007,2011 1015,2005 1013,1995",
        "1359,1855 1349,1861 1343,1855 1341,1861 1339,1843 1333,1843 1335,1851 1299,1847 1249,1867 1229,1893 1223,1929 1261,1931 1239,1931 1227,1915 1229,1899 1243,1877 1271,1859 1317,1851 1333,1861 1335,1881 1303,1921 1277,1935 1287,1941",
        "1409,1793 1319,1927 1361,1901 1379,1899 1375,1897 1395,1885",
        "1223,1767 1255,1789 1247,1793 1237,1785 1249,1797 1243,1807 1259,1787",
        "779,1763 781,1787 793,1817 813,1845 831,1849 803,1825 785,1799",
        "811,1749 833,1759 849,1775 865,1807 867,1829 857,1773 833,1755",
        "1191,1727 1225,1755 1203,1729 1197,1733",
        "1017,1673 1005,1681 1011,1669 985,1695 1013,1681",
        "111,1613 123,1657 129,1659 121,1721 121,1757 131,1791 127,1811 109,1777 113,1759 105,1741 105,1691 99,1677 99,1689 93,1693 91,1669 85,1685 85,1653 85,1707 109,1793 117,1797 113,1803 125,1813 121,1817 127,1819 125,1825 153,1865 171,1879 141,1825 143,1815 139,1807 135,1809 135,1791 129,1783 131,1757 129,1767 125,1729 129,1713 131,1719 135,1667 139,1679 143,1661",
        "129,1813 141,1821 135,1829 125,1817",
        "1717,1601 1679,1703 1697,1667 1699,1671 1699,1651 1715,1621",
        "1779,1593 1745,1667 1691,1721 1711,1711 1743,1673 1745,1677 1755,1661 1749,1659 1763,1643 1773,1611 1779,1609",
        "1775,1567 1763,1601 1739,1631 1723,1661 1721,1657 1721,1667 1717,1665 1693,1709 1723,1681 1751,1643 1779,1577",
        "1561,1547 1565,1785 1567,1593 1565,1585 1561,1589 1565,1563",
        "1535,1439 1521,1459 1523,1477",
        "1755,1429 1729,1455 1715,1457 1699,1447 1711,1457 1705,1459 1715,1461 1699,1463 1725,1465 1719,1463 1729,1461 1723,1459",
        "1807,1399 1717,1595 1725,1575 1729,1577 1773,1495 1785,1483 1795,1483 1799,1477 1795,1475 1813,1455",
        "681,1391 661,1469 659,1573 659,1555 663,1549 665,1559 671,1545 677,1459 687,1445 681,1417 689,1407",
        "665,1369 665,1381 637,1435 647,1559 647,1473 651,1473 649,1585 651,1589 653,1579 659,1599 657,1621 661,1615 669,1637 651,1559 655,1461 663,1421 679,1387 675,1385 679,1379",
        "759,1349 743,1357 741,1349 745,1403",
        "1189,1293 1171,1307 1161,1307 1153,1299 1153,1307 1165,1313",
        "697,1267 521,1351 525,1353 511,1373 521,1363 537,1365 541,1357 533,1353 557,1349 565,1353 575,1341 625,1319 637,1323 645,1313 649,1319 623,1339 631,1337 623,1351 583,1367 585,1375 573,1381 563,1409 493,1471 477,1475 475,1481 469,1469 463,1475 467,1481 455,1499 439,1571 441,1587 445,1551 451,1569 481,1505 529,1445 635,1345 673,1287 681,1291 649,1333 657,1331 651,1343 669,1321 673,1303 691,1293 703,1307 703,1333 711,1343 713,1369 723,1389 723,1431 701,1463 691,1515 699,1601 729,1661 727,1675 735,1701 731,1709 711,1705 755,1759 739,1641 723,1613 711,1569 715,1493 737,1427 731,1313",
        "667,1289 657,1311 647,1315 651,1303",
        "1783,1175 1785,1187 1795,1197 1795,1185",
        "1025,1157 1061,1189 1105,1215 1145,1297 1147,1283 1143,1289 1105,1213",
        "941,1103 975,1133 1007,1153 1009,1149 1027,1169 1007,1139 991,1143",
        "1681,1083 1731,1111 1709,1091",
        "1047,1045 1095,1111 1075,1079 1073,1057 1121,1077 1139,1095 1109,1069 1057,1043",
        "1339,1003 1319,1019 1309,1031 1299,1035 1295,1041 1271,1051 1265,1059 1259,1059 1257,1063 1247,1065 1221,1079 1209,1097 1233,1075 1237,1075 1251,1065 1265,1061 1271,1053 1273,1055 1285,1049 1295,1041 1299,1041 1303,1033 1313,1031 1319,1025 1317,1023 1331,1015 1335,1007 1337,1009",
        "1769,987 1785,1015 1833,1063 1815,1033 1779,991",
        "1023,1023 1023,1027 1019,1009 1011,991 1001,981 981,973 941,1031 947,1029 945,1027 957,1005 969,993 971,995 977,993 973,989 983,981 1001,983 1005,989 1011,991 1013,1005",
        "855,973 851,971 847,975 839,997 849,981 847,975 851,971 853,975",
        "1381,951 1375,955 1357,981 1373,959 1381,955",
        "933,931 925,931 933,939 937,937 945,943 943,945 945,943 953,949 959,959 957,965 963,961 965,967 947,991 941,1005 919,1041 921,1043 915,1047 917,1051 915,1053 913,1051 915,1053 911,1055 913,1059 911,1061 909,1059 911,1061 907,1067 905,1065 907,1069 905,1071 903,1069 901,1073 903,1075 899,1083 897,1081 895,1087 897,1089 893,1091 885,1113 885,1123 887,1121 889,1123 889,1129 889,1119 895,1099 911,1067 927,1041 941,1011 969,971 969,965",
        "867,953 879,941 883,945 891,939 895,931 887,931 881,943 875,931 865,929 877,939 877,943",
        "627,925 591,945 623,937 619,933",
        "1699,879 1721,919 1727,915 1723,905 1697,883",
        "1459,751 1449,767 1437,777 1407,781 1389,839 1373,869 1389,903 1389,943 1393,953 1409,973 1431,975 1471,997 1475,997 1477,991 1491,1005 1493,1003 1491,997 1479,985 1475,977 1479,971 1487,985 1511,1013 1527,1015 1521,1013 1523,1011 1497,979 1493,979 1487,973 1483,975 1475,965 1477,963 1473,961 1477,959 1465,941 1463,945 1461,941 1469,961 1467,963 1463,959 1451,937 1451,931 1447,927 1443,913 1439,909 1439,903 1435,899 1435,893 1431,889 1431,881 1427,877 1429,865 1441,899 1445,903 1445,909 1461,937 1463,929 1459,911 1449,899 1449,891 1445,885 1447,867 1441,861 1443,851 1439,841 1429,835 1431,821 1425,819 1427,815 1425,811 1435,803 1435,797 1445,789 1447,783 1459,777 1465,801 1471,809 1471,817 1477,827 1475,831 1479,841 1477,843 1479,853 1483,855 1481,857 1483,873 1495,889 1505,917 1515,927 1515,931 1517,929 1523,939 1527,965 1537,979 1535,981 1545,997 1555,1001 1553,1007 1555,1009 1557,1005 1559,1013 1561,1011 1567,1017 1543,981 1521,937 1523,935 1515,921 1511,905 1507,901 1507,893 1503,889 1495,859 1491,857 1493,855 1475,805 1475,797 1467,777 1463,753",
        "1397,859 1409,869 1409,875 1415,883 1413,893 1419,897 1417,901 1421,899 1425,901 1427,897 1431,901 1429,913 1431,909 1435,911 1433,917 1439,919 1465,971 1463,975 1459,973 1447,949 1443,947 1445,945 1441,937 1443,939 1439,941 1443,945 1441,947 1439,945 1443,965 1437,969 1411,967 1409,965 1411,961 1405,957 1403,943 1399,947 1397,945 1397,903 1395,899 1399,893 1403,895 1395,891 1395,883 1391,879 1393,865",
        "1383,861 1387,859 1389,863 1385,867",
        "1397,857 1403,855 1405,859 1401,863",
        "1395,841 1399,833 1407,835 1409,833 1413,837 1407,843",
        "1421,809 1423,827 1417,839 1415,823",
        "689,731 695,747 693,757 699,759 697,765 701,763 703,765 701,793 703,789 701,787 707,783 709,785 707,797 695,823 711,785 709,783 713,781 719,789 721,805 729,811 741,833 761,843 759,861 755,865 755,875 733,893 725,893 717,897 717,899 733,899 735,901 733,903 705,903 697,907 695,905 689,907 691,909 711,903 735,903 747,893 747,889 757,881 779,839 787,817 789,829 785,835 785,841 769,871 745,903 767,903 769,905 791,905 793,903 799,909 833,915 847,899 851,885 855,881 857,891 845,911 847,919 875,923 923,921 911,901 905,897 907,895 893,869 877,859 883,857 865,841 879,855 875,857 865,851 865,859 861,865 859,863 861,845 839,829 833,821 837,825 837,829 833,831 827,821 829,815 831,817 825,813 825,819 835,837 837,833 841,835 839,847 835,851 789,805 787,799 775,787 763,769 763,765 751,749 741,727 741,753 745,759 745,791 749,801 749,813 755,827 751,831 735,813 735,809 731,807 703,765",
        "799,899 801,901 795,905 793,903",
        "881,875 889,879 891,883 893,881 901,897 899,905 881,907 875,901 873,891 875,889 877,891 875,883 879,881",
        "859,863 861,873 857,881 855,869",
        "785,847 787,849 783,855 781,849",
        "827,845 831,847 829,855 825,851",
        "787,837 789,839 787,847 785,845",
        "835,855 827,869 829,871 823,875 815,889 803,901 799,899 819,875 817,877 815,873 813,879 811,877 815,881 797,899 787,905 747,901 763,883 767,883 765,877 767,875 771,877 769,871 773,869 775,871 773,873 789,849 789,841 799,833 813,839 819,837 825,843 823,851 827,853 825,859 823,857 821,867 833,853",
        "791,823 793,825 791,837 789,835",
        "781,815 783,817 781,825 779,823",
        "795,809 799,815 797,819 793,817",
        "789,807 791,809 789,817 787,815",
        "1021,689 1019,697 1021,695 1031,697 1029,693",
        "1499,687 1469,733 1469,763 1525,931 1573,1013 1573,983 1539,931 1541,923 1545,927 1513,869 1515,857 1497,835 1489,779 1479,769 1485,733 1507,715",
        "989,661 991,665 989,667 985,665 987,667 985,669 991,673 989,675 981,673 983,675 981,677 983,679 981,677 983,675 989,675 999,683 1005,683 1015,691 1013,693 1015,695 1013,693 1017,691 1015,689 1017,687 995,675",
        "1517,631 1515,721 1529,715 1527,721 1545,737 1541,733 1545,729 1551,743 1549,733 1553,731 1557,739 1525,677 1521,651 1517,659",
        "595,631 593,661 599,669 601,647",
        "965,623 987,653 1017,681 1027,687 1009,671 1003,655 1001,657 1005,661 1003,665 981,645",
        "867,603 867,631 855,637 849,635 849,633 851,643 853,639 865,641 867,671 867,643 857,637 867,633",
        "987,597 993,605 991,609 993,607 999,617 995,611 999,607 995,601",
        "1259,599 1245,601 1231,609 1225,607 1245,593 1197,623 1189,635 1203,623 1219,615 1223,617 1209,627 1239,607",
        "1227,609 1219,615 1215,613 1223,607",
        "1097,579 1095,581 1121,615 1119,619 1113,615 1115,623 1121,617 1153,657 1167,669 1169,663 1171,665 1169,661 1167,665 1161,655 1169,649 1167,651 1163,649 1165,647 1161,651 1157,649 1161,641 1159,637 1157,639 1159,643 1149,651 1125,619 1121,617 1105,591 1095,581",
        "1155,657 1157,651 1161,655 1157,659",
        "983,575 1013,619 1067,675 1071,675 1095,699 1137,727 1163,739 1139,691 1135,677 1131,673 1127,659 1129,657 1135,659 1129,655 1127,657 1123,655 1119,639 1095,591 1095,597 1099,599 1097,601 1107,617 1107,625 1109,623 1111,625 1111,633 1113,631 1123,651 1121,661 1127,673 1125,677 1129,679 1127,681 1131,687 1131,693 1139,697 1141,707 1137,715 1127,713 1137,717 1145,725 1143,729 1131,723 1123,715 1119,715 1113,709 1117,707 1115,703 1075,679 1073,671 1049,649 1047,651 1041,645 1041,641 1021,617 1013,615 1013,611 1009,609 1011,607 1009,601 1011,605 1007,607 989,583 985,573",
        "1125,669 1127,667 1131,673 1129,675",
        "1017,619 1019,617 1025,625 1023,627",
        "1245,569 1251,575 1267,583 1279,585 1291,591 1287,587 1273,585",
        "1431,567 1471,613 1511,681 1509,623 1513,643 1509,679 1501,661 1503,651 1493,649 1485,627 1461,599 1459,587",
        "831,565 829,567 831,585 829,587 827,583 823,587 825,589 821,599 819,645 813,647 811,655 813,657 811,681 807,691 803,723 805,733 797,759 791,763 785,759 779,761 771,753 767,741 761,735 759,741 757,739 757,731 753,729 755,709 749,685 751,681 747,671 745,647 737,641 735,653 737,665 731,667 731,671 733,669 737,673 737,683 741,689 745,713 749,717 749,725 753,729 761,751 783,787 813,819 817,827 825,833 821,823 819,827 809,813 813,811 819,819 811,783 811,723 815,687 819,675 819,657 827,629 827,619 831,611 833,595",
        "817,651 819,667 813,691 811,689 811,667",
        "829,587 831,589 829,597 827,595",
        "1523,547 1515,579 1517,615 1521,615 1517,583 1523,577 1525,585 1533,581 1543,589 1541,583 1549,583",
        "919,535 949,601 949,595 945,591 947,585 941,579 939,569 923,537",
        "663,511 633,563 635,569 649,565 651,571 649,565 657,563",
        "1483,497 1511,581 1515,535",
        "1237,497 1239,495 1249,507 1265,519 1325,549 1339,563 1337,561 1341,559 1345,563 1341,569 1343,571 1341,569 1343,567 1355,569 1397,619 1415,647 1419,649 1443,697 1443,675 1439,667 1439,647 1437,645 1439,637 1433,611 1435,619 1435,641 1433,643 1431,631 1423,639 1415,633 1401,615 1399,617 1395,605 1385,597 1381,587 1373,583 1373,577 1367,569 1369,567 1363,561 1365,559 1363,561 1349,549 1341,535 1335,535 1329,527 1323,527 1321,523 1315,521 1351,561 1349,565 1329,549 1309,521 1307,521 1313,529 1311,531 1307,529 1297,531 1295,527 1297,525 1301,527 1297,525 1291,529 1287,525 1289,523 1287,525 1281,521 1275,523 1257,511 1261,509 1263,511 1249,501 1247,503 1239,495",
        "1479,487 1551,571 1547,551 1547,567 1537,555 1533,531 1527,539 1521,523 1515,523",
        "689,461 665,537 665,623 677,653 675,673 681,677 701,747 743,807 735,775 727,665 723,713 731,757 721,763 709,757 689,711 691,697 689,693 685,697 687,687 681,685 677,671 677,637 665,571 669,527 687,469 689,477",
        "1109,455 1143,495 1177,527 1187,531 1191,537 1203,545 1211,547 1215,553 1217,551 1209,543 1207,545 1203,543 1199,535 1185,527 1181,521 1175,519 1169,511 1147,495 1137,485 1139,483 1137,479 1127,475 1125,469 1123,471",
        "1541,409 1545,475 1605,683 1641,769 1645,767 1641,749 1631,735 1631,719 1621,707 1601,645 1601,623 1589,607 1591,581 1597,579 1621,585 1635,609 1635,579 1619,535 1609,541 1595,519 1599,527 1581,545 1579,533 1563,515 1573,505 1589,505 1583,501 1585,487 1581,493 1575,475 1581,481 1577,469 1563,463 1569,453 1565,433",
        "657,401 545,467 525,487 519,509 531,503 561,457 619,429 625,437 629,423 623,419 635,417 637,427",
        "1525,391 1523,421 1513,423 1503,409 1523,431 1525,459 1537,479 1549,527 1553,567 1555,553 1563,567 1537,469 1535,405",
        "691,371 645,429 613,489 613,507 609,501 599,551 597,545 595,575 593,565 591,615 603,585 611,589 609,601 679,467 677,461 687,453 657,481 627,557 619,561 615,577 605,581 601,559 617,497",
        "649,511 651,517 639,533",
        "1461,345 1489,385 1499,371 1517,385",
        "1531,335 1539,353 1539,371 1549,387 1541,349",
        "599,331 619,341 613,347 633,345 617,333",
        "653,327 669,363 667,379 655,387 659,389 611,395 617,399 561,437 545,445 541,441 529,473 595,423 661,391 675,377",
        "725,263 693,343 689,327 701,289 697,299 683,301 673,277 669,285 667,267 685,341 691,345 691,361 715,339 713,319",
        "629,261 629,295 633,279 643,307 635,295 631,305 647,313",
        "633,211 641,273 657,321 679,361 651,281 649,235 645,241 633,241",
        "1503,47 1493,75 1473,73 1485,79 1481,81 1501,135 1501,201 1507,195 1513,151 1507,97 1511,75"
    ]),
    asukaInk(219.0, 32.0, 27.0, 0, [
        "623,2275 627,2291 637,2293 639,2309 649,2309 651,2297",
        "501,2009 457,2041 449,2067 475,2053 483,2035 497,2025",
        "639,1997 631,2003 631,2011 609,1997 593,1997 571,2011 543,2039 533,2069 491,2103 465,2165 459,2199 439,2233 423,2287 425,2311 447,2305 567,2311 581,2305 587,2285 575,2235 577,2225 589,2217 585,2185 591,2185 591,2175 599,2185 603,2181 619,2189 623,2179 625,2189 625,2177 619,2173 617,2123 623,2117 625,2125 627,2059",
        "523,1917 513,1897 493,1891 439,1919 423,1915 415,1927 435,1953 453,1955 519,1925",
        "309,1765 307,1773 317,1793 331,1807 339,1833 361,1861 379,1867 403,1865 417,1873 433,1869 433,1855 383,1785 341,1781",
        "201,1625 201,1639 217,1669 239,1685 245,1671 241,1653 235,1653 217,1631",
        "177,1593 183,1609 195,1615 193,1603",
        "783,1401 783,1413 799,1413 793,1409 827,1385 865,1385 875,1391 911,1385 957,1431 963,1455 961,1483 951,1509 957,1507 971,1541 987,1555 1015,1603 1039,1617 1075,1609 1083,1619 1073,1665 1045,1717 1051,1727 1047,1733 1123,1741 1141,1737 1145,1727 1137,1673 1135,1683 1129,1675 1139,1635 1147,1629 1173,1649 1185,1651 1223,1617 1253,1605 1329,1531 1333,1515 1377,1467 1397,1463 1413,1471 1411,1477 1441,1481 1469,1495 1473,1485 1469,1463 1445,1427 1443,1415 1449,1395 1457,1393 1461,1381 1457,1345 1453,1351 1427,1317 1399,1319 1357,1335 1311,1339 1267,1355 1271,1359 1253,1381 1207,1419 1203,1433 1217,1455 1219,1497 1199,1515 1205,1555 1199,1561 1161,1563 1143,1559 1137,1547 1079,1545 1057,1527 1053,1505 1065,1441 1091,1417 1073,1375 1065,1371 1037,1327 997,1291 981,1289 885,1235 871,1237 831,1275 827,1285 845,1293 853,1311 843,1331 845,1339 811,1353",
        "1349,1143 1337,1131 1285,1149 1267,1147 1265,1141 1253,1143 1229,1169 1171,1195 1169,1209 1181,1217 1191,1213 1203,1237 1227,1213 1285,1195 1339,1169 1349,1159",
        "825,1091 809,1097 795,1135 781,1207 781,1225 791,1239 809,1225 825,1221 823,1215 843,1197 847,1169 839,1153 843,1127 837,1103",
        "1579,1083 1575,1109 1589,1185 1591,1301 1621,1303 1631,1313 1649,1359 1703,1309 1739,1303 1777,1347 1781,1323 1777,1237 1749,1261 1751,1273 1743,1261 1717,1251 1649,1153 1663,1121 1659,1109 1647,1103 1651,1099 1627,1103 1623,1095 1589,1079",
        "569,1183 539,1173 511,1147 503,1123 503,1079 471,1113 445,1115 419,1129 415,1143 425,1195 417,1213 403,1223 363,1227 339,1243 367,1247 465,1233 533,1233 553,1221 557,1211 561,1213",
        "1483,1033 1475,1051 1487,1111 1493,1193 1487,1305 1517,1381 1525,1385 1533,1365 1537,1255 1531,1209 1531,1107 1521,1043 1507,1039 1513,1035",
        "1375,1005 1359,1025 1357,1033 1359,1045 1367,1059 1371,1073 1369,1101 1375,1115 1395,1139 1399,1157 1423,1157 1417,1153 1427,1145 1429,1137 1425,1115 1423,1069 1405,1041 1405,1035 1399,1035 1395,1031 1393,1019 1389,1019 1379,1009 1381,1007",
        "601,985 601,991 607,991 633,1017 643,1023 643,1027 639,1029 653,1031 659,1039 661,1085 659,1103 655,1105 657,1111 655,1117 663,1117 691,1107 725,1105 741,1115 747,1115 755,1109 765,1089 763,1087 769,1077 777,1047 773,1041 773,1035 765,1029 753,1005 745,1001 733,987 729,985 705,989 699,993 685,995 681,999 669,999 659,995 649,997 643,991 639,991 625,973 621,975 619,971 615,977"
    ]),
    asukaInk(255.0, 139.0, 123.0, 0, [
        "593,2183 619,2245 613,2247 589,2229 579,2227 599,2279 595,2367 619,2367 621,2311 607,2287 595,2245 601,2243 645,2273 647,2267 611,2205",
        "1253,2107 1263,2209 1263,2277 1271,2285 1295,2367 1301,2367 1295,2329 1285,2313 1271,2269 1267,2181 1257,2107",
        "599,1973 579,1981 563,1995",
        "657,1953 645,1953 605,1971",
        "509,1865 521,1879 533,1907 541,1907 531,1879 529,1883 527,1877 523,1879",
        "503,1865 485,1859 477,1861 427,1907",
        "399,1761 407,1769 449,1857 465,1857 451,1843 409,1763",
        "1489,1669 1475,1687 1487,1677",
        "193,1575 253,1651 209,1587",
        "1501,1603 1483,1559 1463,1539 1465,1535 1459,1535 1457,1525 1433,1501 1411,1497 1405,1505 1399,1503 1359,1543 1351,1543 1291,1607 1245,1635 1297,1605 1325,1573 1353,1557 1387,1521 1407,1507 1427,1511 1459,1553 1487,1577 1499,1611 1497,1651",
        "911,1483 907,1491 919,1507 927,1535 975,1583 943,1549 947,1547 939,1545 937,1541 941,1539 935,1537 935,1527 925,1519 929,1517 923,1515 921,1501 913,1497",
        "1411,1485 1395,1469 1381,1473 1363,1495 1345,1533 1373,1503 1383,1501 1391,1491 1395,1493",
        "831,1417 789,1435 763,1457 779,1443",
        "837,1415 861,1415 871,1421 881,1435 885,1457 895,1463 907,1481 905,1469 899,1467 889,1449 885,1451 877,1423 871,1417 857,1413",
        "901,1395 893,1401 889,1415 937,1503 949,1475 947,1451 919,1407",
        "1709,1329 1683,1351 1707,1347 1701,1335",
        "1715,1327 1725,1329 1731,1339 1751,1349 1737,1329",
        "1677,1125 1669,1133 1669,1147 1685,1185 1729,1237 1739,1243 1753,1243 1761,1225 1761,1207 1749,1173 1717,1139 1695,1127",
        "1587,1067 1623,1085 1613,1075",
        "1533,1043 1553,1175 1553,1223 1555,1171 1551,1125 1541,1099 1545,1091 1539,1077 1543,1075",
        "613,1023 627,1033 631,1051 637,1037",
        "1731,953 1729,961 1755,987",
        "731,953 713,937 683,937 661,949 645,967 645,973 655,979 695,975 715,967",
        "1717,931 1715,937 1727,951 1729,947",
        "1651,333 1659,361 1659,347",
        "1371,61 1355,61 1365,51 1349,65 1357,67"
    ]),
    asukaInk(38.0, 84.0, 49.0, 0, [
        "885,1169 885,1177 921,1209 1061,1289 1115,1379 1149,1409 1181,1391 1261,1315 1371,1289 1347,1291 1337,1297 1259,1315 1189,1383 1155,1407 1147,1407 1113,1375 1063,1289 923,1209 885,1175 889,1163 899,1159 945,1171 989,1187 1029,1195 1065,1211 1095,1235 1117,1285 1143,1325 1151,1329 1169,1329 1181,1321 1213,1287 1229,1261 1247,1249 1307,1225 1335,1225 1309,1219 1353,1209 1431,1181 1455,1187 1455,1257 1441,1269 1421,1277 1375,1287 1439,1271 1457,1253 1457,1179 1439,1177 1359,1205 1307,1217 1295,1229 1281,1231 1277,1227 1297,1223 1287,1223 1247,1237 1181,1319 1167,1329 1153,1329 1133,1307 1111,1247 1095,1223 979,1155 909,1109 903,1115"
    ]),
    asukaInk(131.0, 7.0, 9.0, 0, [
        "1213,2313 1183,2333 1191,2337 1183,2357 1171,2367 1181,2367 1199,2345",
        "657,2261 705,2367 713,2367 689,2331 689,2317 681,2315 679,2299 673,2297",
        "1199,2193 1183,2241 1169,2321",
        "1263,2099 1255,2099 1217,2137 1215,2161 1203,2191 1223,2137 1251,2103 1263,2105",
        "457,2089 379,2137 389,2139 409,2129 411,2121 425,2119",
        "491,2075 447,2151 439,2155 435,2181 411,2221 395,2309 393,2367 399,2367 403,2309 427,2215 459,2133",
        "1243,2017 1239,2045 1235,2039 1233,2043 1235,2057 1231,2051 1219,2083 1213,2131 1227,2103",
        "669,1971 655,2013 653,2051 647,2053 639,2193 655,2257 657,2193 675,2211 695,2263 735,2307 733,2271 689,2135 691,2107 689,2115 681,2091 673,2001 671,2027 665,2017",
        "691,2245 697,2241 709,2251 715,2245 721,2253 717,2259 699,2261",
        "533,1973 513,1963 479,1991 465,1995 459,2015 443,2021 413,2051 437,2055 441,2051 433,2041 463,2011 499,1991 509,1979",
        "685,1947 653,1943 597,1965 601,1969 605,1961 609,1965 623,1955 657,1947",
        "543,1921 443,1979 483,1973 509,1961",
        "767,1879 769,1907 777,1903 777,1895",
        "743,1869 691,1945 701,1941 731,1905 745,1901 759,1909 755,1885",
        "471,1861 385,1911 435,1895 449,1883 447,1877 453,1881 451,1875",
        "789,1849 795,1877 797,1861",
        "763,1819 777,1881 773,1871 777,1853 783,1873 773,1827 769,1835",
        "1651,1719 1643,1731 1639,1721 1633,1721 1621,1739 1617,1765 1623,1781 1635,1777 1633,1765",
        "139,1561 139,1585 167,1643 179,1653 215,1711 245,1739 353,1897 349,1939 379,1941 379,1947 375,1947 399,1939 413,1969 415,1963 425,1975 403,1931 365,1943 359,1941 365,1935 357,1931 379,1907 413,1887 395,1887 373,1897 363,1893 271,1763 175,1643",
        "1343,1539 1281,1605 1213,1641 1193,1661 1187,1677 1151,1651 1145,1679 1161,1743 1145,1755 1057,1747 1021,1729 1019,1723 1059,1659 1071,1619 1021,1645 1015,1617 961,1555 967,1563 961,1561 1013,1621 1013,1643 1017,1631 1021,1645 1059,1649 1015,1713 1013,1729 1043,1749 1067,1757 1133,1763 1157,1757 1163,1747 1149,1675 1157,1679 1165,1673 1183,1681 1193,1671 1195,1679 1199,1663 1211,1651 1293,1601 1337,1555 1333,1553",
        "1749,1465 1691,1545 1679,1617 1685,1627 1707,1543 1743,1489",
        "827,1409 799,1417 773,1435 785,1429 779,1439 797,1427 795,1421 807,1423 827,1415 809,1417",
        "831,1407 863,1405 867,1409 863,1411 881,1417 865,1405",
        "1457,1399 1495,1505 1493,1473 1471,1419 1477,1409",
        "23,1385 47,1409 63,1415 45,1395",
        "1545,1359 1533,1397 1513,1415 1533,1411",
        "1745,1335 1769,1373 1763,1437 1773,1409 1773,1381 1765,1355",
        "1729,1321 1703,1325 1665,1363 1653,1399 1663,1453 1671,1449 1667,1435 1675,1443 1675,1433 1681,1439 1671,1409 1659,1401 1659,1379 1683,1343 1709,1325",
        "1665,1417 1673,1423 1671,1435",
        "1597,1313 1619,1323 1623,1341 1619,1315 1611,1309",
        "561,1235 529,1253 357,1261 277,1275 371,1261 529,1253",
        "767,1229 769,1253 779,1271",
        "833,1223 823,1227 787,1269",
        "1159,1221 1169,1225 1167,1231 1175,1237 1175,1275 1177,1271 1181,1285 1185,1225",
        "875,1207 869,1211 869,1205 853,1223 847,1221 851,1223 805,1275 799,1287 803,1327 793,1343 795,1353 785,1357 775,1393 769,1393 763,1421 757,1419 757,1433 795,1353 833,1303 813,1317 807,1313 811,1267 849,1225",
        "407,1187 403,1203 397,1201 399,1195 385,1205 287,1233 257,1249 259,1253 305,1231 405,1203",
        "367,1149 299,1193 309,1189 311,1201 297,1217 315,1213 311,1193 349,1163 355,1165 353,1171 367,1163 357,1161",
        "875,1135 861,1199 839,1219 867,1193",
        "681,1127 725,1121 745,1137 721,1117",
        "1349,1099 1347,1107 1373,1143 1373,1153 1345,1183 1367,1171 1383,1151",
        "1469,1085 1475,1233 1467,1311 1485,1351 1491,1353 1507,1403 1503,1381 1471,1313 1477,1173",
        "531,1069 519,1103 519,1125 527,1143 563,1163 603,1157 607,1153 593,1151 569,1159 533,1131 527,1115",
        "1557,1063 1555,1085 1569,1173 1567,1297 1577,1311 1575,1185 1561,1083 1557,1093",
        "487,1063 459,1103 471,1093",
        "823,1057 877,1119 855,1079 833,1059",
        "1319,1033 1295,1065 1283,1069 1223,1131 1201,1161 1165,1175 1173,1179 1155,1183 1177,1179 1221,1151",
        "641,1033 649,1055 645,1093 619,1127 609,1121 625,1125 625,1131 639,1115 651,1085 651,1047",
        "1343,1013 1339,1019 1341,1049 1351,1057 1343,1049",
        "613,1015 577,1017 541,1047 579,1017",
        "1389,979 1389,987 1399,1013 1411,1025 1417,1027 1423,1035 1427,1035 1433,1043 1433,1039 1425,1033 1423,1023 1417,1013 1405,1003 1403,1005 1393,977 1391,985",
        "681,927 685,929 681,933 669,935 669,937 689,931 705,931 735,935 739,939 745,939 753,947 751,967 761,997 789,1037 797,1041 797,1047 777,1087 763,1137 765,1129 773,1123 769,1117 775,1115 779,1095 785,1089 783,1087 791,1075 797,1055 797,1033 783,1013 781,1005 775,1001 777,999 767,989 763,971 761,969 759,975 757,973 757,937 753,931 743,925 729,923 703,923",
        "713,841 701,879 685,903 707,877 705,863",
        "661,835 629,887 591,925 613,905 629,899 651,869 647,865 657,859",
        "1749,817 1785,857 1781,859 1753,831 1795,871 1761,823",
        "1531,749 1577,807 1595,823 1591,815 1599,819 1629,865 1601,813 1599,817 1575,797",
        "1517,747 1531,823 1565,901 1591,935 1615,953 1611,957 1615,967 1643,991 1639,995 1667,1019 1667,1027 1743,1095 1663,1015 1613,951 1537,813",
        "1551,617 1549,629 1547,621 1537,623 1559,675",
        "759,595 757,613 759,617 761,607 763,609 763,631 767,635 767,651 771,667 779,683 777,685 785,697 773,669 763,625 761,595",
        "947,567 951,585 953,583 957,587 963,599 963,605 981,623 967,605",
        "821,547 801,629 797,689 803,655 801,653 801,633 805,629 805,609 811,597 811,591 817,589 813,587 817,585",
        "975,537 985,557 1003,575 1003,581 1007,583 1009,581 1013,585 1015,597 1017,595 1025,603 1029,603 1041,619 1051,625 1071,647 1077,649 1079,655 1109,677 1113,673 1105,665 1071,641 1011,583",
        "743,531 721,587 719,609 721,587 727,573 733,577",
        "1203,521 1207,533 1209,531 1233,553 1237,553 1247,561 1253,561 1255,565 1265,569 1267,567 1261,561 1241,551",
        "1329,483 1367,525 1367,529 1371,531 1375,541 1383,549 1383,555 1385,553 1387,555 1389,567 1391,569 1393,565 1395,567 1397,583 1407,585 1367,525",
        "941,481 955,531 953,525 961,525 963,519",
        "1061,461 1089,541 1093,561 1115,583 1119,583 1127,593 1099,547",
        "705,459 695,477 691,541 693,595 699,595 703,613 695,531",
        "1373,449 1389,475 1393,489 1405,511 1405,517 1405,507 1411,501 1413,493 1419,503 1425,507 1423,509 1425,515 1429,519 1433,517 1435,523 1443,531 1439,533 1451,543 1449,547 1453,553 1457,551 1463,559 1463,565 1471,571 1471,575 1475,577 1475,583 1479,585 1461,555 1429,511 1399,475",
        "1381,461 1401,479 1391,481",
        "1203,405 1227,429 1243,437 1255,433 1297,467 1255,433",
        "1087,401 1103,439 1179,503 1123,451",
        "735,371 679,431 693,419 699,421 721,389 715,413",
        "1385,349 1411,379 1453,405 1477,437 1483,435 1521,497 1511,471 1479,429",
        "1597,333 1635,409 1645,411 1625,367",
        "865,201 859,211 857,207 863,233",
        "761,175 713,179 753,181",
        "1425,173 1375,209 1389,211 1423,187 1415,183",
        "1461,105 1433,147 1443,135 1457,131",
        "1087,57 1063,75 1049,71 1075,61 1033,77 1039,79 1035,89 1039,87 1043,95",
        "1451,31 1481,25 1487,33 1493,29 1495,37 1493,41 1495,27 1481,19"
    ]),
    asukaInk(50.0, 156.0, 78.0, 0, [
        "897,1175 907,1189 947,1213 949,1221 967,1225 971,1231 1061,1277 1063,1285 1077,1295 1079,1311 1085,1311 1095,1337 1113,1365 1143,1397 1159,1397 1185,1379 1257,1307 1337,1287 1379,1285 1375,1283 1377,1279 1433,1265 1449,1251 1447,1199 1439,1191 1419,1191 1399,1197 1395,1203 1351,1215 1339,1225 1349,1229 1327,1241 1293,1245 1237,1267 1215,1295 1207,1299 1203,1309 1175,1333 1153,1335 1143,1331 1127,1313 1129,1309 1123,1305 1121,1293 1111,1287 1113,1283 1081,1231 1083,1227 1069,1225 1039,1203 987,1191 959,1177 911,1165 899,1169"
    ]),
    asukaInk(243.0, 72.0, 24.0, 0, [
        "1483,1609 1457,1559 1419,1527 1399,1527 1361,1563 1339,1571 1297,1619 1223,1661 1219,1679 1275,1709 1317,1709 1403,1671 1463,1671 1473,1665 1481,1647",
        "759,1475 749,1515 751,1549 771,1573 801,1589 843,1629 865,1639 859,1641 889,1649 937,1651 985,1649 997,1637 989,1611 895,1525 857,1437 845,1431 815,1435"
    ]),
    asukaInk(134.0, 42.0, 8.0, 0, [
        "399,1983 373,1957 335,1973 335,1989 343,1997 395,1991",
        "1205,1705 1205,1717 1211,1717 1237,1749 1271,1771 1309,1783 1385,1781 1429,1753 1373,1779 1305,1777 1263,1763 1229,1737",
        "731,1563 737,1605 759,1647 779,1669 823,1699 867,1709 911,1709 965,1693 993,1669 961,1691 897,1709 843,1703 785,1671 783,1663 757,1641 737,1597",
        "1717,957 1731,967 1729,973 1791,1053 1793,1047 1787,1047 1789,1041 1765,1007",
        "1681,903 1701,935 1707,935",
        "713,841 701,875 683,903 691,901 707,877 705,863",
        "661,835 619,897 553,951 613,905 629,899 651,869 647,865 657,859",
        "1693,757 1731,809 1811,891 1765,827 1749,817 1759,829 1763,827 1783,859 1747,825",
        "1529,749 1551,781 1635,873 1597,803 1599,817",
        "1517,747 1531,823 1565,901 1591,935 1615,953 1611,957 1615,967 1643,991 1639,995 1667,1019 1667,1027 1793,1133 1789,1137 1795,1141 1787,1125 1709,1063 1631,975 1579,893",
        "1537,621 1563,683 1551,617 1549,629 1547,621 1543,625",
        "759,595 757,613 759,617 761,607 763,609 763,631 767,635 767,651 771,667 779,683 777,685 785,697 771,657 771,647 763,615 763,595",
        "947,567 951,585 953,583 957,587 963,599 963,605 981,623",
        "821,547 819,547 813,575 809,581 809,591 801,619 795,669 797,689 803,655 801,653 801,633 805,629 805,609 811,597 811,591 817,589 813,587 817,585",
        "1073,545 1071,551 1077,561 1075,555 1077,553 1081,559",
        "937,471 953,531 955,531 953,529 955,523 961,525 965,521 971,533 975,535 985,557 1003,575 1003,581 1007,583 1009,581 1013,585 1015,597 1017,595 1025,603 1029,603 1041,619 1051,625 1071,647 1077,649 1079,655 1109,677 1113,673 1105,663 1073,641 1053,619 1007,577 965,521 943,477",
        "905,467 907,483 911,485 911,495 915,497 927,525 927,531 943,561 943,555 915,499",
        "1305,459 1305,463 1315,473 1317,471 1321,473 1317,477 1319,479 1323,475 1367,525 1367,529 1371,531 1375,541 1383,549 1383,555 1385,553 1387,555 1389,567 1391,569 1393,565 1395,567 1397,583 1407,585 1407,581 1387,549 1341,493",
        "1057,457 1061,463 1091,559 1127,593 1091,527 1065,463",
        "775,449 769,455 769,461 757,487 757,493 749,509 741,537 729,557 725,577 717,597 717,609 723,597 721,587 725,585 725,575 727,573 729,577 733,577 733,571 739,559 741,535 755,501 759,483 763,479 765,481 761,503 761,515 763,515 763,497",
        "1373,445 1371,449 1381,463 1393,487 1395,497 1401,503 1405,519 1405,507 1411,501 1413,493 1419,503 1425,507 1423,509 1425,515 1429,519 1433,517 1435,523 1443,531 1439,533 1451,543 1449,547 1453,553 1457,551 1463,559 1463,565 1471,571 1471,575 1475,577 1475,583 1483,591 1463,555 1431,511",
        "1379,453 1399,481 1389,479",
        "1179,429 1203,465 1191,447 1209,457",
        "1199,403 1237,443 1229,427 1243,437 1255,433 1309,477 1269,441",
        "1209,411 1227,417 1229,427",
        "1069,373 1079,399 1075,393 1077,387 1087,399 1095,415 1093,421 1103,435 1103,439 1105,437 1113,443 1133,467 1137,465 1143,473 1151,477 1171,497 1181,503 1193,517 1201,519 1205,523 1207,533 1209,531 1213,533 1223,545 1247,561 1253,561 1255,565 1265,569 1267,567 1263,561 1241,549 1193,513 1141,467 1103,423 1073,375",
        "739,367 679,431 693,419 699,421 721,387 717,415 705,437 707,457 693,489 693,595 699,595 703,613 697,569 699,487 723,413 721,403",
        "1549,349 1563,385 1561,395 1635,537 1583,433",
        "1373,341 1389,363 1381,347 1411,379 1453,405 1477,437 1483,435 1521,497 1511,469 1479,427 1449,397",
        "877,327 883,403 887,379",
        "1593,325 1633,409 1647,411 1627,367",
        "1375,279 1415,305 1429,321 1425,317 1431,311 1489,347 1425,301",
        "1619,269 1645,315 1635,287 1655,313",
        "1425,173 1375,209 1387,213 1423,187 1415,183",
        "877,173 867,241 861,229 863,217 867,225 865,201 859,211 857,207 869,249",
        "1233,69 1251,75 1273,71",
        "1091,57 1039,73 1031,79 1039,79 1035,89 1039,87 1043,95",
        "1083,61 1063,75 1049,71"
    ]),
    asukaInk(216.0, 156.0, 146.0, 0, [
        "487,1857 495,1863 511,1863 523,1877 529,1877 523,1865 521,1869 511,1863 519,1861 501,1863 489,1859 495,1857",
        "1703,1337 1707,1345 1733,1341 1721,1329 1711,1329 1721,1331",
        "1339,931 1333,939 1331,935 1327,937 1325,935 1305,959 1253,1011 1263,1005 1261,1003 1291,973 1295,977 1309,963 1311,967 1291,987 1311,967",
        "1305,957 1307,955 1309,959 1307,961",
        "1311,951 1313,955 1309,957 1307,955",
        "1319,951 1321,949 1323,953 1321,955",
        "1081,819 1081,825 1069,845 1065,861 1077,873 1091,877 1075,861 1075,845 1079,827 1083,821 1087,821",
        "823,785 825,795 837,813 883,853 879,847 877,849 873,845 877,843 875,839 873,845 869,841 873,835 871,831 869,835 867,833 869,825 867,823 865,825 861,817 857,815 853,817 851,815 853,813 835,799 837,797 829,789 827,783 825,787",
        "829,789 831,791 827,797 825,791",
        "917,777 929,783 935,783 937,779 933,777 935,781 929,783 925,779 927,777",
        "825,753 833,773 835,771 829,765 831,763",
        "1031,721 1053,731 1041,721 1049,727 1045,729",
        "911,699 891,719 889,717 891,713 885,721 885,733 891,743 889,739 893,729 909,711",
        "907,705 909,709 889,733 885,727 885,721 887,719 889,725 897,713",
        "915,665 921,667 927,665",
        "901,669 895,667 897,665 889,671",
        "1139,667 1141,675 1143,669 1167,691 1145,667 1147,663",
        "933,663 947,667 947,665",
        "1229,649 1201,677 1197,675 1197,671 1197,675 1203,677 1209,687 1221,663 1221,657",
        "1209,669 1211,671 1205,677 1203,675",
        "833,653 833,665 831,667 829,665 829,657 827,667 829,677 829,711 827,713 825,711 825,683 825,711 823,713 825,723 827,717 829,719 827,727 829,731 831,727 833,729 831,737 839,753 845,757 843,759 857,783 859,781 861,783 859,787 869,807 871,805 873,807 871,811 881,831 883,827 885,829 883,835 889,845 891,843 893,845 891,849 893,853 895,849 897,851 895,857 901,867 903,863 905,865 903,871 909,873 907,877 913,887 915,883 917,885 915,891 925,905 927,903 929,905 927,909 933,915 935,913 937,915 935,919 955,937 959,935 961,937 959,941 963,939 971,951 973,951 969,949 975,947 981,955 993,957 995,961 991,963 999,963 1001,965 997,967 1007,969 1003,971 1013,971 1015,973 1009,975 1013,977 1019,975 1021,977 1017,979 1025,979 1027,981 1023,983 1031,983 1033,987 1039,989 1035,991 1045,997 1051,995 1053,997 1049,999 1089,1019 1099,1027 1103,1027 1145,1051 1163,1057 1171,1057 1155,1055 1153,1053 1159,1051 1155,1049 1145,1051 1143,1049 1149,1047 1147,1045 1137,1047 1135,1045 1141,1043 1135,1041 1125,1033 1121,1033 1111,1025 1087,1013 1045,983 989,949 973,937 927,889 911,863 869,769 867,757 863,751 863,741 849,727 851,721 857,721 849,717 853,713 857,715 853,705 853,689 847,673 849,659 847,655 845,661 843,659 845,649 841,651 839,649 841,651 839,653",
        "1113,1033 1115,1031 1119,1033 1117,1035",
        "1105,1029 1107,1027 1113,1029 1111,1031",
        "1091,1021 1093,1019 1097,1021 1095,1023",
        "1077,1013 1079,1011 1083,1013 1081,1015",
        "1069,1009 1071,1007 1075,1009 1073,1011",
        "1061,1005 1063,1003 1067,1005 1065,1007",
        "1053,1001 1055,999 1061,1001 1059,1003",
        "1039,993 1041,991 1045,993 1043,995",
        "929,909 931,907 933,911 931,913",
        "921,899 923,897 925,901 923,903",
        "917,893 919,891 921,895 919,897",
        "909,879 911,877 913,881 911,883",
        "899,855 901,857 899,863 897,861",
        "885,837 887,835 889,839 887,841",
        "891,829 893,827 895,831 893,833",
        "877,821 879,819 881,823 879,825",
        "889,817 891,819 889,825 887,823",
        "873,813 875,811 877,815 875,817",
        "885,807 887,809 885,817 883,815",
        "865,799 867,797 869,801 867,803",
        "861,791 863,789 865,793 863,795",
        "1479,643 1475,675 1485,677 1491,667 1495,669 1487,665 1489,661",
        "881,643 875,645 875,699 879,699 875,697 875,673 879,661 879,651 875,645",
        "1461,639 1451,639 1447,645 1451,693 1461,685 1469,667 1465,649 1459,645",
        "1323,633 1331,639 1337,657 1345,659 1345,665 1343,655 1345,653 1347,655 1343,647 1337,645",
        "1335,643 1341,649 1339,655 1333,647",
        "1003,619 1009,633 1011,629 1015,633 1011,637 1013,643 1015,635 1019,639 1015,647 1017,651 1015,647 1019,645 1031,667 1083,717 1123,747 1173,775 1131,735 1133,733 1129,729 1107,717 1075,693 1021,641",
        "1125,731 1127,729 1131,731 1129,733",
        "1111,723 1117,721 1125,727 1119,729",
        "1091,715 1093,713 1097,715 1095,717",
        "1081,713 1087,711 1093,719 1091,721",
        "1089,707 1091,705 1095,707 1093,709",
        "1243,609 1231,617 1235,615 1237,617 1235,619 1243,613",
        "1237,613 1239,611 1243,613 1241,615",
        "1157,595 1155,607 1157,603 1163,607 1161,615 1167,627 1167,617 1161,611 1163,603 1161,599 1159,603 1157,601",
        "1273,597 1273,599 1279,597 1285,599 1275,593 1277,595",
        "1317,567 1315,575 1335,597 1359,615 1355,621 1361,615 1373,621 1373,627 1377,631 1375,637 1377,641 1373,645 1375,643 1379,645 1393,675 1403,687 1403,651 1405,649 1395,631 1377,607 1349,577 1345,579 1339,575 1343,573 1339,571 1333,573 1331,571 1335,569 1323,563 1325,565 1323,567",
        "1379,621 1381,619 1385,623 1381,625",
        "1349,581 1351,579 1355,583 1351,585",
        "1345,579 1347,577 1351,579 1349,581",
        "1323,567 1325,565 1331,567 1329,569",
        "1263,531 1287,563 1307,553 1299,551 1267,529 1271,533 1269,535",
        "1285,559 1287,557 1291,561 1287,563",
        "897,499 899,503 895,505 897,513 895,515 893,513 889,541 881,569 875,625 883,627 887,625 895,593 897,569 901,565 925,607 951,635 959,639 945,617 949,613 933,591 917,557",
        "877,621 879,619 881,623 879,625",
        "943,611 945,609 947,613 945,615",
        "879,601 881,603 879,617 877,615",
        "1131,493 1135,499 1133,501 1127,499 1133,515 1133,523 1133,517 1135,515 1137,517 1135,529 1137,527 1141,529 1139,543 1151,589 1157,587 1159,591 1157,583 1155,587 1149,585 1151,573 1153,571 1155,575 1153,567 1151,573 1145,569 1147,561 1143,559 1141,553 1145,541 1147,545 1149,535 1163,547 1197,567 1223,579 1231,579 1203,559 1209,557 1223,567 1205,555 1201,557 1199,551 1195,553 1193,547 1165,527",
        "1185,557 1187,555 1191,557 1189,559",
        "1139,509 1147,515 1141,523 1137,521",
        "621,201 617,223 621,223",
        "1385,45 1375,43 1367,51 1369,55 1357,61 1373,59 1367,57 1373,53 1367,51 1379,43",
        "1237,25 1269,35 1249,25",
        "1079,23 1073,27 1057,25 1067,29 1053,33 1049,29 1053,33 1047,37",
        "1491,17 1485,13 1469,15 1451,27 1429,27 1451,27 1471,15"
    ]),
    asukaInk(80.0, 8.0, 6.0, 0, [
        "1181,2339 1145,2367 1153,2367",
        "1329,2321 1327,2359 1321,2367 1329,2367 1329,2351 1335,2345 1329,2341",
        "661,2227 665,2255 689,2303 687,2285 713,2325 705,2331 725,2367 757,2367 699,2291 673,2231 671,2243",
        "717,2323 733,2349 723,2345",
        "223,2189 247,2217 249,2235 261,2251 319,2253 291,2245 295,2237 327,2229 261,2233 245,2211 235,2179 233,2187",
        "1201,2177 1161,2241 1047,2367 1149,2257 1145,2269 1059,2367 1081,2337 1167,2243",
        "947,2147 937,2209 915,2273 905,2329 893,2357 889,2345 885,2367 889,2359 893,2367 893,2357 899,2353 899,2367 909,2367 919,2327 909,2355 907,2327 951,2187 955,2161 947,2175 943,2171",
        "1355,2119 1341,2143 1337,2129 1339,2145 1347,2151 1351,2255 1363,2353 1345,2143",
        "969,2071 963,2075 965,2083 949,2123 949,2137 949,2125 959,2119 959,2143 963,2105 973,2079 967,2081 963,2075",
        "483,2069 437,2123 457,2103 451,2121",
        "995,2053 1003,2045 995,2055 1015,2059 1011,2061 1015,2067 1001,2073 1005,2075 1071,2055 1071,2051 1051,2057",
        "897,1993 935,2019 973,2033 959,2049 923,2041 959,2073 959,2059 947,2051 971,2051 981,2037 965,2027 977,2027 943,2017",
        "1267,1971 1227,2019 1165,2063 1175,2063 1215,2035 1263,1985",
        "679,1951 683,2027 703,2153 749,2289 765,2367 773,2367 747,2261 707,2157",
        "317,1963 315,1977 309,1979 317,1995 325,1997 321,2003 331,2017 327,2019 335,2023 323,2007 325,2001 337,2017 349,2019 353,2011 377,2007 385,2019 431,2001 439,2003 401,2023 407,2029 401,2033 399,2053 401,2035 431,2021 431,2017 419,2023 413,2019 439,2009 475,1985 461,1985 419,2007 381,2007 421,1987 419,1973 413,1985 351,2009 335,2005 349,2011 337,2015 321,1991 317,1967 323,1967 333,2001 323,1969 337,1963 331,1961 337,1957 349,1959 377,1945",
        "1303,1925 1285,1939 1279,1935 1295,1925 1277,1935 1285,1943 1273,1959",
        "547,1923 523,1955 539,1979 541,2009 559,1991 543,1989 533,1963 537,1951 533,1961 525,1951 539,1933 543,1943 539,1945 547,1935 541,1929 547,1931",
        "1169,1885 1151,1891 1149,1885 1075,1909 1041,1935 1057,1921 1061,1923 1049,1939 1077,1915",
        "783,1885 803,1923 829,1951",
        "949,1847 999,1895 1013,1919 1013,1961 1017,1949 1021,1957 997,2029 1003,2029 1011,2017 1015,2037 1009,2039 1057,2043 1011,2031 1035,1963 1027,1979 1025,1969 1035,1947 1027,1945 1039,1921 1029,1929 1021,1949 1007,1895 955,1845 999,1893",
        "1013,1989 1017,2003 1003,2023 1001,2011",
        "1025,1977 1027,1987 1019,2001 1017,1989",
        "1029,1949 1031,1957 1019,1979 1019,1963",
        "875,1843 849,1865 857,1867 869,1859",
        "1339,1843 1327,1833 1291,1829 1239,1853 1213,1885 1209,1899 1213,1933 1227,1943 1253,1941 1231,1943 1219,1935 1261,1931 1239,1931 1227,1915 1235,1887 1255,1865 1235,1883 1227,1899 1229,1929 1219,1933 1213,1923 1215,1891 1223,1875 1253,1847 1277,1835 1323,1835 1337,1849 1333,1859 1319,1851 1293,1851 1261,1863 1295,1851 1317,1851 1333,1861 1335,1875 1341,1869",
        "1117,1825 1161,1867 1159,1873 1167,1873 1157,1883 1167,1873 1139,1843 1169,1863",
        "1241,1811 1195,1859 1209,1851 1183,1877 1187,1887 1175,1885 1189,1891 1183,1879 1243,1819 1225,1833",
        "1017,1801 975,1807 993,1809 975,1815",
        "1625,1789 1597,1855 1601,1847 1603,1851",
        "1401,1781 1361,1793 1319,1793 1285,1785 1311,1793 1365,1797 1317,1801 1267,1793 1247,1815 1269,1793 1319,1803 1349,1803 1393,1793 1389,1809 1399,1789 1393,1793 1383,1787",
        "897,1755 917,1799 915,1787 923,1799 907,1757 905,1767",
        "763,1755 761,1775 757,1759 767,1817",
        "811,1749 833,1759 849,1775 865,1807 867,1829 857,1773",
        "1611,1741 1605,1789 1581,1867 1589,1851 1587,1877 1595,1861 1589,1861 1589,1839 1595,1841 1593,1849 1605,1803",
        "777,1749 773,1783 793,1827 825,1851 831,1849 815,1841 787,1807 779,1759 787,1755 783,1749 795,1735",
        "817,1733 839,1745 865,1771 877,1791 881,1819 883,1799 863,1761 835,1737",
        "411,1729 415,1751 409,1755 439,1809 435,1785 433,1791 425,1779 423,1757 421,1761",
        "1679,1695 1673,1707 1669,1701 1671,1713 1665,1713 1655,1751 1655,1741 1659,1743",
        "1155,1689 1177,1731 1217,1771 1251,1795 1243,1807 1259,1787 1213,1759 1209,1763 1177,1731 1169,1713 1183,1719",
        "1193,1679 1193,1707 1203,1729 1223,1751 1219,1753 1191,1727 1229,1761 1239,1759 1203,1719 1193,1697",
        "149,1673 293,1859 295,1855 299,1859 295,1863 303,1867 301,1873 311,1879 307,1881 327,1915 315,1925 323,1923 319,1935 303,1951 301,1945 309,1935 297,1953 303,1953 307,1973 303,1955 335,1913 263,1805 183,1709 163,1677 165,1689",
        "1655,1683 1631,1683 1619,1675 1625,1669 1633,1671 1619,1673 1611,1733 1619,1713 1621,1683 1625,1679 1631,1683 1625,1715 1637,1683 1639,1709 1647,1685 1657,1687 1653,1713 1661,1693",
        "677,1659 681,1675 709,1709 707,1713 749,1759 695,1685 697,1695 689,1687 693,1681 683,1677",
        "99,1643 89,1711 85,1699 97,1773 87,1743 85,1751 97,1779 99,1771 103,1775 101,1791 103,1781 115,1807 93,1747",
        "1049,1657 993,1693 989,1689 1017,1659 1015,1641 1009,1661 979,1689 983,1691 979,1695 975,1691 935,1709 953,1705 951,1711 963,1707 965,1699 973,1703 989,1693 999,1693 997,1701 917,1731 925,1737 913,1739 965,1725 957,1721 1007,1695",
        "617,1591 621,1619 623,1615 641,1653 673,1689 641,1649",
        "1561,1547 1565,1785 1567,1583",
        "1795,1529 1769,1603 1775,1599 1773,1607",
        "723,1501 717,1529 719,1571 713,1553 725,1617 739,1641 743,1669 739,1631 753,1649 745,1647 745,1653 757,1663 763,1683 767,1677 813,1711 871,1735 857,1729 867,1723 847,1719 903,1717 859,1717 811,1699 817,1705 809,1707 761,1669 751,1655 753,1649 795,1689 755,1653 739,1627 733,1631 735,1619 731,1625 725,1615 723,1593 733,1615 717,1553",
        "1073,1493 1075,1521 1093,1527 1117,1525 1121,1507 1117,1523 1115,1517 1105,1517 1107,1511 1103,1517 1093,1515 1091,1505 1093,1517 1079,1517",
        "1151,1501 1143,1515 1145,1535 1187,1541 1177,1531 1161,1529 1155,1517 1161,1509 1181,1503 1175,1499 1189,1499 1171,1491 1169,1497",
        "1155,1461 1159,1471 1177,1467 1167,1463 1193,1461 1197,1473 1197,1463 1177,1459 1185,1457",
        "1681,1455 1699,1471 1723,1471 1749,1453 1729,1465 1717,1465 1713,1459 1727,1455 1715,1457 1703,1449 1711,1457 1705,1459 1713,1463",
        "473,1445 449,1497 433,1573 437,1655 435,1603 443,1539",
        "1119,1445 1083,1445 1079,1459 1083,1493 1087,1493 1083,1469 1087,1473 1089,1455 1097,1451 1109,1457 1101,1453",
        "1535,1439 1531,1455 1521,1459 1523,1477",
        "771,1439 739,1463 735,1457 729,1473 737,1469 737,1475",
        "1797,1381 1767,1467 1771,1473 1767,1477 1765,1471 1757,1485 1759,1497 1753,1495 1755,1505 1751,1509 1749,1503 1721,1565 1723,1577 1717,1575 1709,1593 1711,1607 1707,1611 1705,1607 1697,1625 1699,1641 1693,1639 1695,1651 1691,1655 1689,1651 1685,1683 1723,1573 1799,1417 1787,1429 1789,1409 1805,1395 1807,1401 1807,1389 1795,1397",
        "17,1367 5,1385 5,1405 13,1421 19,1417 17,1431 93,1573 89,1591 93,1581 101,1587 109,1609 141,1657 135,1637 147,1653 95,1561 97,1579 77,1551 75,1531 91,1557 11,1401",
        "9,1379 9,1403 5,1399",
        "1475,1353 1497,1435 1501,1529 1499,1429 1509,1453 1513,1445 1519,1453 1507,1415 1507,1433 1499,1425 1495,1395",
        "763,1343 757,1355 743,1357 741,1349 745,1403 743,1391 749,1389 751,1369",
        "1587,1319 1583,1323 1609,1321 1619,1337 1633,1449 1619,1333 1611,1321",
        "691,1273 681,1273 683,1279 645,1333 593,1387 653,1329",
        "819,1251 789,1287 765,1337 773,1323 775,1331 797,1279",
        "1157,1223 1151,1225 1149,1281 1143,1297 1149,1287 1151,1295",
        "1025,1157 1061,1189 1101,1211 1109,1223 1087,1197",
        "1559,1135 1555,1331 1567,1319 1577,1325 1569,1323 1561,1305 1565,1197",
        "759,1151 719,1127 701,1127 639,1147 625,1159 633,1151 701,1127 719,1127 755,1159",
        "387,1125 373,1143 387,1139 375,1153 385,1151 387,1159 375,1169 387,1161 391,1169 379,1181 391,1175 401,1187 395,1155 391,1157 393,1125",
        "533,1079 533,1121 549,1139 563,1145 591,1145 613,1135 587,1143 559,1135 563,1131 537,1111",
        "1021,1057 1027,1087 995,1115 1007,1137 1003,1143 991,1143 941,1103 975,1133 1019,1157 1009,1143 1013,1141 1023,1153 1003,1117 1029,1087",
        "1047,1045 1095,1111 1073,1077 1073,1057 1121,1077 1139,1095 1109,1069 1057,1043",
        "1305,1033 1265,1059 1227,1075 1209,1097 1227,1079",
        "1331,1011 1319,1019 1309,1031 1313,1033 1317,1031",
        "557,989 521,1017 517,1013 511,1029 487,1057",
        "1431,985 1449,1013 1457,1049 1455,1021 1443,995 1449,993 1443,991 1441,997",
        "1023,1023 1023,1027 1019,1009 1011,991 1001,981 981,973 941,1031 947,1029 945,1027 957,1005 969,993 971,995 977,993 973,989 983,981 1001,983 1005,989 1011,991 1013,1005",
        "1431,977 1459,993 1453,995 1507,1019 1523,1019 1539,1035 1537,1041 1545,1039 1539,1049 1545,1049 1553,1103 1551,1053 1561,1051 1669,1085 1721,1113 1759,1151 1777,1177 1789,1213 1791,1205 1793,1209 1795,1203 1789,1199 1795,1197 1775,1165 1731,1115 1695,1093 1617,1065 1583,1033 1565,1005 1561,1007 1609,1057 1607,1061 1549,1041 1497,997 1509,1011 1497,1015 1493,1001 1489,1005 1471,989 1475,987 1461,965 1457,967 1479,997",
        "1389,939 1397,961 1395,963 1391,957 1383,955 1381,951 1387,967 1389,967 1387,961 1391,959 1397,971 1425,999 1425,1007 1437,1031 1437,1045 1447,1069 1447,1081 1451,1089 1453,1131 1457,1139 1457,1155 1453,1159 1457,1157 1461,1159 1457,1087 1453,1075 1451,1045 1447,1039 1447,1029 1443,1025 1439,1005 1437,1005 1439,1015 1435,1017 1433,1011 1431,1013 1429,1011 1429,1003 1425,995 1397,971 1395,967 1397,961 1405,971 1413,975 1423,975 1413,975 1401,967 1393,953",
        "933,931 925,931 933,939 937,937 945,943 943,945 945,943 957,953 959,963 951,971 949,979 935,997 905,1059 897,1069 889,1089 883,1095 885,1097 879,1117 883,1123 883,1119 887,1115 889,1117 889,1129 891,1113 889,1117 887,1107 893,1097 897,1079 915,1047 913,1049 911,1045 931,1005 945,987 949,977 963,961 965,967 945,993 941,1003 943,1001 945,1007 941,1011 939,1007 937,1009 941,1013 925,1043 941,1011 951,997 945,1003 943,1001 947,991 959,977 961,971 969,965",
        "921,929 907,933 869,971 911,931 919,933",
        "895,931 887,931 881,943 875,931 865,929 877,935 875,937 877,943 847,975 837,1003 805,1055 803,1073 799,1075 799,1081 791,1093 791,1099 787,1101 787,1109 783,1111 783,1121 779,1123 779,1131 775,1133 775,1139 769,1145 769,1151 763,1161 763,1165 767,1157 771,1159 769,1171 771,1157 777,1143 777,1133 781,1131 785,1113 789,1111 789,1105 793,1103 793,1091 797,1089 797,1083 805,1075 805,1069 809,1067 811,1059 827,1031 819,1047 815,1049 813,1043 823,1023 833,1011 835,1015 829,1027 831,1021 847,997 867,975 849,995 845,993 847,985 857,971 877,953 875,947 879,943 881,947 895,935",
        "845,993 847,997 839,1007 837,1003",
        "887,937 889,931 895,933 893,937 889,939",
        "923,919 899,923 897,921 883,923 861,921 875,923 893,921 901,923 903,921 905,923 923,921",
        "711,913 691,915 691,909 651,925",
        "861,857 857,863 853,889 841,905 851,893 853,897 857,889 859,871 863,865",
        "843,831 839,829 833,835 835,837 837,833 841,835 839,845 835,849 827,841 833,847 833,853 813,885 791,905 767,905 793,905 795,907 797,901 799,903 805,899 819,883 835,857",
        "827,863 829,867 825,871 823,867",
        "1397,809 1397,817 1373,869 1385,893 1375,869 1389,841 1389,835 1397,817",
        "789,803 785,825 781,831 785,833 785,837 793,807",
        "707,783 649,893 603,945 581,949 569,959 583,955 579,953 583,949 595,951 597,959 625,935 647,927 615,935 671,869 669,861 673,857 675,861 689,825 691,831 695,823 693,811 697,805 699,813",
        "1413,779 1417,835 1429,873 1425,881 1421,871 1437,929 1455,963 1459,961 1451,957 1441,937 1443,931 1447,935 1427,893 1429,881 1445,921 1451,921 1423,847 1417,779",
        "1625,733 1633,765 1635,761 1685,869 1689,867 1693,883 1695,879 1701,887 1701,897 1703,893 1713,907 1713,915 1709,899 1645,789",
        "1477,721 1467,739 1465,765 1485,835 1487,827 1515,901 1477,787 1475,795 1471,785 1475,779 1467,739",
        "671,661 681,711 681,703 687,703",
        "985,591 989,607 995,611",
        "1515,577 1519,697 1509,715 1503,695 1509,723 1513,703 1519,701 1593,807 1547,717 1529,657 1531,677 1523,683 1519,679",
        "1537,567 1559,593 1553,561 1543,573",
        "635,559 627,573 629,561 609,609 601,653 607,647 597,687 589,667 589,683 591,675 597,695 605,665 607,671 611,623",
        "1417,543 1425,573 1429,571 1429,593 1433,577 1437,583 1431,573 1439,575",
        "959,531 957,533 977,569 981,583 983,577 989,585 967,541",
        "965,547 967,545 971,551 969,553",
        "1299,529 1309,537 1305,541 1303,539 1321,549 1325,545 1327,551 1333,553 1317,533 1319,535 1313,537",
        "833,497 829,509 831,573",
        "831,507 833,509 833,553 831,555 829,553 829,509",
        "1201,455 1237,507 1231,493 1249,507 1215,473 1225,475",
        "1239,439 1247,451 1289,493 1311,523 1309,521 1311,517 1351,561 1349,567 1355,569 1363,579 1343,551 1311,517 1287,485",
        "701,431 673,477 681,467 677,487",
        "891,429 887,459 893,463 893,485",
        "607,417 593,423 589,419 595,415 575,425 565,435 575,435 567,443",
        "1541,409 1543,473 1537,457 1537,417 1535,461 1547,505 1545,491 1551,497 1543,467",
        "637,409 547,465 527,483 519,509 585,457 607,445 615,447 611,445 615,441 623,443 619,441 629,429 623,419",
        "1487,369 1491,379 1481,375 1495,393 1493,401 1495,397 1497,409 1499,405 1505,425 1503,411 1523,433 1523,441 1519,395 1515,427 1495,397 1495,377",
        "703,363 677,385 681,389 669,415",
        "1429,319 1475,365 1465,347 1503,373 1507,369 1467,341 1443,333",
        "1481,355 1489,355 1505,369 1495,369",
        "525,319 583,319 633,343 623,347 627,353 659,353 625,331 617,333 619,329 585,317",
        "627,349 639,345 653,349",
        "1519,281 1525,323 1529,313 1529,347 1521,345 1537,353 1537,365 1539,343 1531,345 1529,323 1533,309 1527,291 1521,301",
        "667,267 691,353 699,333 691,343 689,327 703,285 687,287 673,269 671,287",
        "1505,243 1501,259 1499,247 1499,309 1489,305 1499,311 1501,287 1505,321 1503,247 1511,249",
        "647,161 625,193 625,231 627,193 641,273 657,321 679,361 651,281 649,235 645,241 633,241 633,213 641,215 633,187",
        "873,159 873,167 853,181 859,183 847,187 855,187 877,169",
        "1579,149 1545,179 1513,191 1545,183 1547,177 1551,183",
        "1271,141 1331,179 1371,213 1383,231 1357,223 1385,237 1391,233 1395,241 1397,237 1337,181",
        "1553,123 1533,139 1523,159",
        "1393,119 1433,161 1435,157 1439,161 1437,165 1461,169 1445,175 1423,217 1425,223 1443,181 1453,171 1475,179 1479,189 1475,185 1479,189 1483,185 1483,159 1479,183 1459,165 1459,155 1427,151",
        "1035,107 1171,107 1227,119 1253,133 1245,125 1197,109",
        "907,71 895,69 863,87 789,161 783,151 743,151 773,151 785,157 749,199 705,281 713,271 715,285 731,247 729,279 747,215 765,203 759,201 789,191 767,195 763,191 775,175 847,107 839,109 847,101 851,105 883,83 871,85 879,77 891,79 887,73",
        "927,57 933,61 939,53 949,57 957,51 1013,51 1025,61 1033,55 969,47",
        "1503,33 1481,75 1483,83 1459,61 1485,85 1497,117 1501,201 1507,195 1515,151 1509,137 1513,81",
        "1365,99 1319,71 1315,61 1341,41 1369,35 1351,33 1357,35 1353,39 1347,35 1311,57 1277,43 1275,47 1285,45 1289,49 1283,51 1289,49 1297,59 1295,53 1313,57 1315,63 1309,67 1325,79 1291,77 1313,79 1359,101"
    ]),
    asukaInk(5.0, 7.0, 18.0, 0, [
        "363,2293 349,2317 353,2351 363,2335",
        "351,2083 339,2079 319,2083 283,2145 273,2127 271,2161 251,2179 255,2195 269,2209 285,2213 319,2209 339,2103",
        "1287,1887 1277,1885 1251,1903 1255,1907 1251,1903 1257,1901 1261,1911 1265,1899",
        "1283,1887 1261,1897 1277,1885",
        "1519,1663 1511,1697 1505,1695 1495,1721 1431,1783 1423,1799 1425,1815 1409,1891 1417,2029 1411,2051 1399,2061 1395,2081 1363,2135 1371,2283 1381,2333 1393,2347 1391,2263 1399,2183 1431,2069 1459,2029 1479,2011 1463,1963 1459,1903 1471,1825 1507,1721",
        "309,1505 297,1453 291,1461 255,1471 197,1475",
        "89,1431 87,1451 99,1491 115,1509 137,1519 111,1457",
        "1579,1377 1559,1399 1563,1423 1527,1513 1525,1629 1547,1495 1567,1435 1591,1407 1591,1397 1585,1397 1567,1417 1563,1415",
        "737,1235 727,1227 703,1177 677,1177 669,1201 657,1213 585,1241 563,1265 535,1271 537,1277 379,1349 319,1369 255,1399 217,1399 153,1389 171,1407 221,1429 221,1435 155,1427 173,1439 231,1455 285,1457 291,1453 287,1449 291,1433 301,1433 343,1401 475,1353 501,1349 515,1337 575,1313 669,1261 695,1255 725,1269",
        "1139,1081 1143,1095 1169,1125 1183,1125 1193,1117 1205,1089 1183,1125 1169,1125",
        "1039,1061 1037,1079 1043,1093 1075,1105 1073,1093",
        "1377,891 1375,891 1381,903 1381,925 1377,939 1363,961 1335,991 1337,993 1343,983 1345,985 1353,975 1353,971 1361,965 1377,943 1377,935 1381,931 1381,903",
        "1373,887 1369,883 1359,885 1359,889 1347,903 1353,909 1353,917 1351,919 1349,917 1347,921 1349,927 1343,929 1345,933 1341,935 1341,941 1339,943 1337,941 1339,943 1333,949 1329,959 1323,957 1327,959 1297,991 1267,1011 1265,1015 1259,1017 1255,1015 1253,1021 1247,1017 1233,1031 1225,1033 1217,1043 1209,1047 1207,1043 1205,1051 1183,1063 1179,1063 1177,1059 1175,1065 1161,1065 1159,1063 1161,1061 1157,1059 1149,1061 1147,1055 1143,1059 1101,1035 1087,1031 1085,1027 1055,1015 1155,1065 1181,1067 1191,1063 1233,1033 1245,1029 1251,1023 1277,1009 1301,989 1325,965 1341,943 1353,917 1353,907 1359,889 1365,883",
        "1309,691 1297,703 1281,711 1269,707 1263,701 1263,695 1261,697 1263,701 1261,703 1259,701 1263,705 1265,703 1269,709 1271,707 1275,711 1281,711 1293,707 1295,703 1297,705",
        "919,687 921,689 919,717 921,697 931,685 945,681 953,687 951,717 953,709 961,725 971,719 967,721 963,715 961,717 955,711 957,707 953,701 953,689 959,685 953,679 929,677",
        "1317,643 1315,643 1317,651 1313,655 1309,653 1311,655 1309,657 1305,655 1311,659 1313,673 1309,687 1313,681 1311,675 1317,659",
        "1333,635 1335,637 1341,635 1347,641 1343,643 1339,639 1343,643 1349,643 1341,635 1341,631 1335,637",
        "1293,655 1281,651 1283,647 1275,643 1277,639 1275,625 1281,623 1279,621 1281,615 1267,615 1263,619 1247,621 1223,641 1223,643 1229,637 1231,641 1237,635 1235,633 1237,631 1245,635 1259,623 1273,623 1279,661"
    ]),
    asukaInk(244.0, 93.0, 90.0, 0, [
        "593,2183 619,2245 613,2247 589,2229 579,2227 599,2279 595,2367 619,2367 621,2311 607,2287 595,2245 601,2243 645,2273 647,2267 611,2205",
        "597,2257 599,2265 595,2269",
        "1253,2107 1263,2209 1263,2277 1271,2285 1295,2367 1301,2367 1295,2329 1285,2313 1271,2269 1269,2215 1267,2229 1261,2201 1263,2169 1267,2193 1257,2107",
        "657,1953 645,1953 629,1963",
        "467,1885 435,1903 439,1895 427,1907",
        "1489,1669 1475,1687 1487,1677",
        "201,1583 245,1641 213,1593",
        "1471,1563 1495,1591 1499,1611 1497,1651 1501,1611 1495,1589 1485,1573",
        "947,1557 975,1583 959,1563",
        "1363,1545 1345,1563 1337,1559 1281,1615 1245,1635 1297,1605 1325,1573 1343,1565",
        "1395,1469 1403,1481 1395,1469 1381,1473 1363,1495 1347,1527 1369,1487 1383,1473 1393,1477 1387,1471",
        "831,1417 789,1435 763,1457 779,1443",
        "893,1401 891,1417 893,1401 907,1397 943,1445 909,1397 901,1395",
        "1695,1337 1683,1351 1699,1347 1693,1343",
        "1677,1125 1669,1133 1671,1151 1669,1135 1679,1125 1693,1127 1729,1151 1751,1177 1759,1203 1759,1227 1751,1243 1727,1235 1685,1185 1729,1237 1739,1243 1753,1243 1761,1225 1761,1207 1749,1173 1717,1139 1695,1127",
        "1587,1067 1623,1085 1613,1075",
        "613,1023 627,1033 631,1051 637,1037",
        "673,941 645,967 647,975 655,979 685,977 659,979 645,973 649,963",
        "679,939 701,937 697,945 725,953 727,957 713,967 731,953 713,937 695,935"
    ]),
    asukaInk(50.0, 4.0, 5.0, 0, [
        "377,2271 371,2367 375,2349 379,2365",
        "237,2179 247,2211 263,2231 325,2227 331,2221 325,2227 263,2231 241,2193 241,2173",
        "435,2131 369,2233 369,2255 369,2233 377,2225 383,2241 399,2197 433,2147",
        "259,2091 253,2091 253,2137 253,2101 265,2111",
        "993,2023 987,2031 979,2031 983,2035 979,2045 961,2055 961,2067 975,2073 975,2083 987,2069 997,2069 993,2053 1007,2037 997,2033",
        "985,2039 981,2053 993,2059 979,2077 963,2065 965,2055",
        "1295,1915 1283,1925 1281,1921 1265,1929 1241,1929 1231,1919 1239,1929 1263,1931 1239,1935 1263,1937 1281,1931 1279,1927",
        "1161,1883 1179,1883 1189,1869 1177,1871 1163,1863 1169,1877",
        "919,1799 925,1817 929,1813 949,1821 937,1829 927,1821 923,1829 935,1829 955,1849 941,1827 959,1815 935,1817",
        "1405,1785 1399,1783 1403,1787 1395,1805 1399,1807 1391,1811 1363,1859 1331,1891 1333,1865 1333,1881 1325,1893 1329,1889 1331,1893 1305,1927 1319,1921 1339,1885 1343,1891 1341,1883 1351,1881 1403,1797 1399,1803 1397,1799 1403,1791 1411,1793 1409,1807 1411,1791 1405,1793",
        "1287,1787 1257,1775 1261,1791 1237,1821 1265,1791",
        "869,1719 885,1723 901,1753 899,1741 905,1737 897,1729 905,1725 899,1723 915,1719",
        "1629,1677 1663,1683 1675,1679 1677,1693 1685,1673 1671,1679 1637,1675 1655,1673",
        "1761,1629 1743,1661 1701,1707 1741,1667",
        "153,1545 163,1545 171,1557 177,1555 179,1561 199,1567 231,1597 231,1605 243,1611 247,1629 257,1633 263,1649 277,1661 279,1673 285,1673 291,1689 309,1705 311,1717 315,1713 327,1733 347,1747 343,1749 359,1757 409,1753 413,1743 397,1721 395,1703 391,1707 403,1735 395,1749 365,1753 335,1735 309,1707 291,1675 281,1669 265,1639 215,1575 173,1547",
        "1091,1491 1089,1499 1079,1493 1079,1509 1085,1511 1093,1499",
        "1531,1461 1525,1479 1517,1471 1511,1501 1507,1493 1509,1569 1509,1509 1515,1503 1515,1489 1523,1491",
        "1117,1457 1103,1479 1111,1477 1115,1483 1111,1509 1119,1487 1121,1499 1125,1461",
        "1229,1367 1175,1407 1173,1415 1135,1417 1141,1419 1135,1425 1165,1421 1159,1419 1173,1415",
        "1087,1363 1127,1417 1105,1379",
        "1749,1355 1747,1367 1755,1371 1749,1421 1751,1415 1755,1425 1753,1403 1759,1403 1759,1385",
        "1583,1325 1597,1325 1611,1337 1627,1441 1621,1467 1629,1447 1631,1461 1617,1347 1605,1323",
        "115,1323 103,1341 101,1361 95,1361 97,1371 93,1375 91,1371 93,1381 87,1383 81,1415",
        "1425,1293 1409,1291 1347,1309",
        "747,1269 743,1307 735,1321 739,1431 755,1401 751,1405 749,1397 755,1397 773,1355 765,1361 763,1351 745,1407 737,1369 737,1321",
        "881,1179 883,1201 917,1219 897,1203 885,1201",
        "1345,1067 1333,1063 1319,1073 1341,1071 1329,1103 1297,1123 1283,1123 1277,1115 1279,1125 1301,1125 1303,1119 1309,1121 1327,1109 1341,1093",
        "1023,1015 1029,1029 1029,1037 1031,1033 1043,1049 1075,1081 1081,1091 1045,1045 1057,1041 1059,1045 1065,1045 1091,1061 1107,1067 1045,1031 1029,1015 1027,1023",
        "1341,1001 1335,1003 1305,1031 1249,1063 1257,1061 1259,1057 1265,1057 1271,1049 1295,1039 1299,1033 1309,1029 1335,1003",
        "1387,945 1385,949 1379,947 1363,969 1379,949 1385,949 1389,953",
        "945,937 971,963 971,971 943,1013 927,1049 937,1029 953,1007 953,1003 967,989 981,969 999,977 1009,985 1013,981 1009,979 1007,983 1001,979 1005,977 997,971 1003,975 1001,979 983,969 975,973 969,959",
        "973,971 975,977 971,979 969,975",
        "865,925 879,929 883,935 885,929 901,931 885,949 905,929 911,927 909,925",
        "847,903 833,919 853,923 843,919 843,911",
        "707,909 769,909 771,907 783,909 745,907 741,903 735,907 715,909 709,907",
        "823,835 835,845 837,843 831,837",
        "819,785 817,801 821,807 821,819 827,829 823,821 823,811 827,807 823,809 817,801",
        "759,749 757,753 759,759 783,791 775,777 769,773 771,771 763,757 761,759 757,755 759,751 761,753",
        "813,733 813,775 817,777 815,759 821,755 819,739 821,737 825,743 821,735 817,733 819,753 815,755 813,753",
        "739,697 735,731 743,797 737,727 741,725 749,739 753,735 745,731 747,721 745,725 741,721 743,709 739,717",
        "821,681 815,703 815,727 815,703 817,701 819,705",
        "1515,659 1513,681 1509,683 1505,673 1507,685 1499,683 1483,707 1499,685 1509,709 1515,697",
        "989,657 997,673 1013,681",
        "997,671 1001,669 1005,673 1001,675",
        "871,641 869,649 869,675 871,677",
        "827,635 821,661 823,677 825,657 823,651 827,645 831,645 827,643",
        "843,627 847,641 845,643 839,641 841,643 847,641 849,651 851,645 845,639 847,631",
        "1013,621 1013,625 1077,687 1013,625 1015,623",
        "835,585 835,601 839,605 835,609 833,605 833,617 829,623 831,633 833,613 839,607 841,609",
        "1327,539 1333,549 1341,553 1337,555 1343,559 1341,553",
        "673,485 651,523 665,507 663,533",
        "707,281 693,339 709,293",
        "663,221 653,231 651,271 683,359 677,365 671,357 679,377 661,395 645,401 661,399 639,431 691,365 663,269",
        "655,229 663,247 661,281 667,279 663,303 663,285 659,289 653,275",
        "687,187 713,171 711,167 717,161 719,165 719,157 727,151 763,149 713,145 737,147 705,149 717,151 697,179 693,173",
        "1485,95 1499,147 1499,197 1493,199 1485,185 1485,151 1479,133 1485,153 1483,189 1485,201 1491,197 1487,205 1489,211 1493,205 1493,217 1501,205 1499,145",
        "1391,43 1433,69 1455,65 1439,51 1415,49 1407,33"
    ]),
    asukaInk(118.0, 107.0, 103.0, 0, [
        "1749,1371 1711,1435 1715,1443 1731,1439 1747,1421 1751,1405",
        "1747,1373 1751,1375 1749,1385 1745,1381",
        "1737,1359 1717,1361 1701,1379 1695,1399 1697,1429 1723,1395 1741,1363",
        "579,1045 563,1057 557,1071 555,1097 565,1111 577,1109",
        "605,1039 591,1043 589,1107 607,1093 615,1077 615,1047",
        "1367,921 1361,925 1353,945 1333,975 1335,979 1333,981 1331,979 1333,983 1325,995 1347,973 1361,953 1369,929",
        "941,739 941,747 945,743 949,747 947,751 951,749 959,759 971,761 981,753 981,749 979,753 975,753 973,747 965,743 965,735 959,735 961,741 959,745 953,745 949,739",
        "961,749 963,747 965,751 963,753",
        "985,711 975,715 965,713 979,715",
        "907,707 891,723 889,731",
        "1305,671 1301,669 1301,663 1299,663 1299,671 1293,681 1285,685 1275,683 1271,685 1269,679 1261,679 1257,689 1261,683 1265,687 1255,695 1249,693 1255,697 1261,691 1267,691 1269,701 1285,703 1301,691 1305,683",
        "1331,637 1337,643 1335,647 1339,653 1335,645 1337,643 1341,645",
        "1257,597 1261,599 1257,601 1271,599 1271,597"
    ]),
    asukaInk(192.0, 96.0, 53.0, 0, [
        "493,1381 477,1381 459,1393 423,1481 411,1541 415,1553 409,1557 409,1611 411,1605 417,1621 439,1499 445,1495 471,1425 497,1385 493,1389",
        "473,1397 477,1405 439,1473 437,1447 445,1449 455,1411",
        "1749,1001 1791,1057 1809,1063 1785,1049 1775,1029",
        "1785,941 1881,1063 1855,1015 1845,1011 1837,995",
        "613,901 521,967 569,939",
        "643,861 637,859 617,883 617,897",
        "1557,843 1581,893 1641,985 1723,1075 1795,1131 1789,1119 1767,1107 1717,1061 1713,1047 1653,997 1651,985 1613,939 1603,915 1593,909 1583,887 1587,883 1579,883 1569,865 1571,861 1575,865 1561,841",
        "707,833 699,839 695,835 693,849 651,907 665,911 687,897 687,889 679,883 685,869 691,869 695,881 691,891 707,853",
        "1751,803 1813,885 1803,865",
        "1525,749 1543,813 1553,827 1541,791 1553,789 1571,803",
        "1645,687 1645,701 1647,697 1653,705 1653,725 1681,783 1781,937 1737,851 1719,837 1709,805 1723,809 1783,865 1709,785",
        "1539,635 1547,655 1545,661 1541,657 1541,681 1543,677 1569,747 1617,833 1605,815 1593,775 1589,781 1589,761 1561,709 1559,687",
        "1563,623 1559,633 1555,629 1561,667 1565,671 1571,659 1581,673 1587,669 1595,725 1613,761 1631,779 1639,801 1651,807 1651,821 1671,859 1675,879 1699,907 1651,821 1651,807 1643,803 1589,683 1587,665",
        "1075,517 1077,519 1077,547 1081,553 1085,549 1089,559 1083,535",
        "953,491 955,493 953,497 975,533 1001,567 1017,581 1017,585 1079,643 1107,663 1101,657 1109,651 1101,629 1097,625 1097,619 1089,603 1085,587 1079,577 1081,571 1075,567 1077,563 1069,555 1071,553 1069,555 1075,563 1077,581 1091,619 1089,621 1091,629 1089,631 1083,629 1081,635 1077,633 1077,629 1039,601 1013,575 1009,563 1005,563 997,555 997,551 993,549 981,529 973,521 969,511 957,501 957,493",
        "1321,471 1377,533 1411,585 1417,579 1411,557 1411,539 1409,541 1407,539 1409,533 1395,499 1397,533 1403,543 1401,547 1403,551 1399,555 1393,539 1389,539 1377,523 1365,517 1363,509 1343,487 1333,483",
        "831,465 823,477 819,533 817,535 815,533 813,537 811,557 803,575 803,589 799,595 799,607 795,611 795,629 791,637 793,647 787,657 777,647 771,607 773,583 769,581 767,569 769,565 767,545 775,481 773,471 769,477 765,497 765,515 761,535 761,573 765,595 765,615 777,669 781,679 783,675 785,677 783,683 789,681 791,685 793,685 799,619 807,591 807,581 811,575 811,567 821,535 819,517 823,511 825,513",
        "1385,457 1435,515 1407,471",
        "1203,411 1221,431 1231,455 1209,455 1259,497 1285,509 1283,505 1289,505",
        "1225,409 1311,471 1283,443",
        "1573,403 1635,529 1603,465 1599,445 1589,439",
        "731,387 701,487 699,569 705,611 707,605 715,611 727,557 763,467 757,473 755,489 745,495 727,551 713,573 703,559 703,517",
        "1069,383 1067,391 1071,399 1075,401 1077,429 1083,441 1083,447 1103,483 1105,491 1103,495 1107,505 1105,517 1103,519 1097,513 1081,489 1079,493 1077,489 1101,543 1125,585 1125,579 1129,575 1119,535 1121,523 1113,511 1111,495 1091,453 1089,431 1081,409 1075,405 1077,399",
        "1079,377 1077,381 1105,423 1141,465 1193,511 1241,547 1259,557 1263,555 1265,559 1265,555 1259,557 1255,553 1257,551 1255,543 1245,533 1241,523 1229,513 1217,493 1219,491 1203,473 1203,467 1193,453 1191,453 1193,469 1199,481 1203,483 1205,491 1203,503 1173,485 1151,467 1147,467 1127,445 1121,443 1121,439 1105,421 1105,415 1099,409 1101,407 1095,401 1087,383",
        "649,363 633,361 601,383 649,369",
        "877,355 875,367 871,373 873,377 869,385 873,423 871,495 867,499 869,505 859,529 863,531 863,557 857,563 853,561 849,551 849,529 853,525 849,521 849,511 845,501 847,481 843,463 839,477 839,519 841,521 841,565 839,567 841,573 845,575 845,581 853,599 857,601 863,593 863,577 867,569 871,531 879,497 881,399 877,377",
        "1377,353 1379,367 1393,387 1399,401 1415,419 1415,425 1425,435 1429,445 1439,451 1447,467 1453,473 1457,471 1459,473 1463,497 1475,519 1475,531 1479,535 1477,543 1467,545 1453,527 1441,519 1439,521 1465,555 1485,591 1487,585 1489,587 1493,585 1489,553 1471,497 1459,479 1459,469 1447,447 1431,427 1431,423 1423,417 1425,415 1419,413 1409,393 1403,391 1389,365",
        "885,353 885,369 889,379 891,411 895,419 897,439 905,465 909,469 917,499 921,503 923,513 957,581 971,603 969,601 971,595 977,603 979,601 977,587 971,581 963,565 965,563 955,545 947,515 947,535 945,537 939,531 943,525 929,509 927,499 919,487 905,441 901,417 897,413 899,407 897,379 893,373 891,361",
        "965,591 967,589 971,595 969,597",
        "1399,301 1459,365 1479,395 1477,407 1443,391 1505,455 1505,439 1487,401 1415,307",
        "1627,287 1659,375 1641,325 1649,323",
        "1575,219 1595,241 1619,249 1657,289 1659,301 1655,303 1631,275 1667,321 1663,323 1713,371 1713,357 1695,321 1649,267 1595,227 1589,229",
        "1333,219 1351,243 1395,265 1409,265 1409,271 1433,291 1415,295 1399,281 1387,279 1405,291 1407,287 1503,349 1497,333 1457,289 1371,235",
        "849,207 793,203 757,217 743,239 721,349 695,381 679,421 727,375 715,373 727,349 731,309 757,219 819,213 863,245",
        "1417,195 1387,215 1393,213 1391,221 1401,229 1417,219 1417,203 1407,203",
        "1715,225 1683,203 1635,189 1631,183 1561,187 1515,203 1509,225 1525,251 1531,277 1527,281 1533,283 1535,303 1567,387 1515,221 1521,209 1517,203 1543,193 1627,187 1671,201 1675,215 1671,219 1623,207 1589,211 1629,215 1697,239 1723,241",
        "1461,183 1445,193 1441,211 1427,229 1425,245 1439,259 1451,255 1459,243 1465,205",
        "1455,201 1457,225 1451,209",
        "1061,125 1075,131 1081,121 1107,117 1173,117 1209,125 1223,135 1245,137 1245,143 1265,149 1331,199 1329,205 1353,211 1329,183 1325,185 1289,155 1283,157 1253,137 1229,133 1219,123 1207,125 1191,121 1189,115 1077,117",
        "1621,111 1601,111 1563,129 1537,151 1531,169 1527,159 1527,173 1543,171 1581,135 1593,133",
        "1067,135 1039,129 1035,123 1023,125 1011,115 957,107 927,109 885,163 885,175 877,183 873,237 885,169 925,117 951,111",
        "1253,79 1301,89 1397,137 1411,151 1411,173 1391,195 1425,169 1407,139 1383,119 1287,81",
        "1055,85 1059,97 1179,99 1179,103 1231,111 1261,123 1273,135 1273,131 1283,135 1297,149 1303,147 1303,153 1309,151 1315,161 1341,175 1359,197 1377,203 1383,199 1367,199 1325,157 1281,135 1267,121 1229,105 1173,93 1095,95 1077,87 1075,77 1081,69",
        "997,63 969,61 907,77 839,123 803,177 855,171 919,91 937,85 985,91",
        "901,99 869,147 841,165 829,161 833,139 883,97",
        "1037,73 1077,57 1079,45 1129,35 1187,37 1245,53 1239,63 1255,61 1251,57 1273,63 1255,55 1261,51 1221,37 1129,29 1067,45 1037,63 1043,69"
    ]),
    asukaInk(199.0, 93.0, 36.0, 0, [
        "1681,993 1695,1017 1693,1023 1727,1047 1763,1093 1795,1115 1795,1067",
        "1633,953 1641,971 1645,969 1661,995 1677,1007",
        "1757,867 1771,891 1783,931 1787,929 1799,943 1809,965 1821,969 1851,1003 1861,1007 1891,1059 1909,1063 1907,1037 1849,951 1847,933 1857,941 1815,881 1821,899",
        "1565,815 1569,835 1587,849 1589,833",
        "1585,737 1609,809 1623,823 1643,877 1639,883 1647,887 1643,897 1637,893 1639,901 1617,891 1615,901 1611,893 1601,901 1621,917 1619,921 1623,919 1611,907 1615,901 1671,959 1747,1019 1711,963 1703,965 1689,953 1687,941 1673,925 1677,901 1663,875 1667,871 1649,819 1643,821 1629,791 1605,765 1601,745",
        "1585,679 1583,685 1571,685 1567,705 1583,727 1587,725",
        "857,549 853,549 855,561 859,557",
        "1441,481 1435,493 1445,501",
        "1619,443 1611,453 1635,507 1635,457",
        "1289,205 1325,227 1321,221 1325,217",
        "1539,203 1525,219 1527,257 1529,245 1547,311 1593,423 1607,435 1613,427 1623,427 1623,419 1589,347 1589,319 1605,317 1625,333 1625,315 1613,307 1615,297 1605,279 1609,271 1601,261 1601,249 1571,223 1563,205",
        "1243,201 1281,227 1307,255 1301,259 1239,237 1193,229 1279,301 1327,367 1213,313 1135,293 1131,297 1183,389 1167,395 1161,387 1145,393 1109,385 1107,401 1143,455 1163,471 1183,475 1185,461 1175,441 1175,427 1187,423 1199,431 1187,415 1187,405 1201,391 1213,393 1281,427 1299,453 1345,477 1373,507 1379,507 1363,437 1385,437 1397,449 1391,439 1395,425 1383,407 1383,397 1351,363 1359,359 1355,355 1363,347 1361,339 1375,331 1393,333 1399,345 1431,371 1453,379 1425,343 1401,325 1397,311 1375,305 1359,285 1347,283 1347,269 1341,269 1331,253 1331,237 1283,213",
        "931,123 925,129 923,127 921,133 911,143 891,179 887,177 883,239 881,247 875,249 873,255 855,253 845,245 839,247 833,239 829,237 827,239 817,229 821,227 817,223 815,225 773,223 759,229 757,243 747,267 743,297 739,303 739,317 731,363 765,325 771,323 773,327 761,343 737,365 743,367 739,375 745,383 739,399 733,443 727,457 723,459 725,461 723,485 719,487 715,507 719,511 735,495 743,427 747,419 751,395 767,353 791,311 807,295 811,299 793,325 781,355 761,425 775,405 813,363 809,367 803,365 793,373 787,369 785,363 783,365 781,363 781,357 787,355 785,345 789,343 791,335 805,329 821,331 825,341 821,349 825,351 821,355 849,331 853,333 853,343 845,359 845,365 825,417 821,445 815,449 813,447 813,429 819,397 827,379 825,373 809,389 759,457 761,463 759,465 757,461 749,473 751,471 755,473 753,471 755,465 761,467 761,463 765,461 765,457 771,453 775,445 777,447 775,465 777,459 783,467 783,483 779,485 779,507 785,519 783,521 785,525 781,527 781,531 785,535 785,541 791,547 789,549 795,553 789,565 793,569 795,565 793,563 799,557 797,553 803,545 803,539 797,539 793,531 795,529 801,531 815,509 817,519 817,497 815,495 817,483 815,479 823,461 821,459 825,447 831,441 835,443 843,439 847,441 849,437 851,441 853,437 859,435 857,427 859,425 855,423 855,409 845,407 851,401 849,399 851,397 847,395 851,385 847,381 853,379 863,359 865,363 861,357 863,355 861,349 871,337 873,341 873,329 877,325 887,333 887,341 889,339 893,341 897,335 899,337 903,357 895,319 895,303 899,299 903,301 909,343 917,373 917,385 921,391 921,407 919,409 915,403 911,407 915,443 925,463 929,463 933,469 937,465 941,469 945,465 951,469 955,461 951,459 951,441 947,439 949,431 943,417 943,409 949,403 957,413 961,411 963,417 961,419 959,417 967,421 967,423 959,407 957,411 953,407 957,403 945,385 923,337 907,283 903,279 903,273 909,271 933,321 969,385 963,363 963,351 959,343 959,321 963,319 971,331 977,357 977,369 985,391 985,401 1009,467 1021,489 1017,493 1007,483 991,459 985,461 981,457 985,453 989,455 983,447 981,463 973,455 961,461 961,467 969,475 973,471 979,475 981,473 993,485 993,503 989,507 997,509 995,505 1003,503 1005,505 1003,507 1013,509 1015,517 1011,519 1009,525 1001,523 1009,525 999,527 995,537 1013,555 1015,563 1019,561 1015,559 1017,555 1027,557 1021,573 1027,577 1027,581 1043,583 1049,595 1059,591 1061,603 1065,609 1075,607 1079,615 1077,607 1079,603 1075,599 1073,581 1069,583 1065,577 1065,569 1063,567 1059,569 1055,565 1055,561 1061,559 1059,541 1063,535 1065,537 1069,523 1067,525 1065,517 1055,511 1057,507 1055,501 1051,499 1055,493 1051,491 1053,489 1047,487 1047,481 1041,483 1039,481 1039,469 1035,467 1037,463 1043,463 1057,445 1061,449 1065,447 1063,419 1057,413 1059,411 1051,407 1059,395 1057,381 1065,375 1067,369 1073,369 1079,361 1081,363 1087,359 1083,355 1085,347 1089,347 1093,351 1091,353 1093,351 1097,353 1103,361 1111,363 1113,367 1119,363 1123,369 1127,371 1129,369 1131,373 1135,373 1137,369 1143,371 1149,369 1151,373 1155,373 1165,381 1113,335 1051,273 1051,269 1055,267 1077,279 1125,317 1107,281 1107,275 1101,267 1103,263 1109,263 1115,267 1127,267 1133,271 1143,271 1147,275 1157,275 1161,279 1169,279 1189,287 1215,291 1219,295 1227,295 1257,309 1259,307 1207,251 1167,217 1169,215 1189,215 1211,219 1217,223 1229,223 1235,227 1245,227 1265,233 1265,231 1207,189 1191,181 1189,177 1199,175 1271,187 1277,191 1285,191 1317,203 1309,187 1303,181 1295,179 1293,175 1243,149 1221,143 1217,139 1207,139 1185,129 1179,131 1173,127 1161,125 1093,127 1085,133 1079,133 1083,137 1081,141 1075,139 1069,143 1063,143 1061,141 1063,139 1053,139 1049,135 1033,137 1029,133 1031,131 1023,133 1011,127 991,127 983,123 953,119 949,123 947,121",
        "1043,567 1045,573 1039,577 1037,573",
        "1001,271 1025,299 1059,325 1069,343 1065,353 1025,311 1051,417 1019,353 999,283",
        "885,107 875,107 849,135 849,147 877,125 881,129",
        "1269,101 1291,133 1313,139 1335,159 1355,167 1371,189 1391,181 1397,159 1389,149 1381,153 1373,135 1301,99",
        "1079,53 1095,57 1083,75 1101,89 1191,85 1243,95 1253,103 1263,99 1235,81 1239,75 1227,69 1243,55 1203,43 1105,41"
    ]),
    asukaInk(140.0, 177.0, 209.0, 0, [
        "1367,921 1361,925 1353,945 1333,975 1335,979 1333,981 1331,979 1333,983 1325,995 1347,973 1361,953 1369,929",
        "941,739 941,747 945,743 949,747 947,751 951,749 959,759 971,761 981,753 981,749 979,753 975,753 973,747 965,743 965,735 959,735 961,741 959,745 953,745 949,739",
        "961,749 963,747 965,751 963,753",
        "985,711 975,715 967,713 979,715",
        "1305,671 1301,669 1301,663 1299,663 1299,671 1293,681 1285,685 1275,683 1271,685 1269,679 1261,679 1257,689 1261,683 1265,687 1255,695 1249,693 1255,697 1261,691 1267,691 1269,701 1285,703 1301,691 1305,683",
        "1335,641 1337,643 1335,647 1339,653"
    ]),
    asukaInk(38.0, 0.0, 2.0, 0, [
        "1369,2327 1371,2367 1385,2367 1373,2349",
        "373,2291 371,2353 365,2351 357,2363 349,2361 349,2367 369,2367",
        "379,2223 371,2233 373,2253 367,2255 367,2241 365,2255 357,2259 357,2265 359,2259 363,2265 373,2265 375,2287",
        "255,2101 255,2137 243,2169 243,2193 263,2229 325,2225 341,2173 343,2179 343,2159 321,2221 269,2223 255,2203 249,2205 245,2171 251,2173 263,2115 255,2109",
        "985,2041 967,2055 965,2065 979,2075 991,2059 979,2053",
        "393,2021 377,2023 375,2037 383,2029 395,2039 385,2039 393,2047 373,2081 395,2055",
        "1403,1959 1399,1981 1405,2025 1409,1991",
        "859,1801 857,1831 847,1841 823,1839 807,1825 831,1845 851,1841 853,1847 835,1847 853,1847 859,1841",
        "1509,1571 1511,1637 1495,1693 1473,1727 1435,1765 1403,1783 1407,1787 1399,1801 1409,1787 1413,1795 1413,1785 1459,1747 1459,1739 1471,1733 1497,1693 1513,1627",
        "1629,1449 1629,1461 1595,1501 1567,1523 1551,1549 1555,1575 1549,1595 1559,1691 1557,1737 1561,1737 1553,1869 1561,1803 1555,1549 1559,1533 1585,1515 1623,1473",
        "79,1415 75,1427 79,1485 101,1513 81,1475",
        "1687,1395 1687,1425 1707,1449 1715,1445 1707,1437 1703,1447 1695,1435 1701,1433 1689,1425",
        "431,1381 375,1399 351,1413",
        "1237,1353 1165,1415 1197,1389 1205,1389 1203,1385 1231,1365",
        "1719,1351 1707,1355 1709,1359 1695,1371 1693,1393 1693,1383",
        "1597,1327 1565,1331 1555,1355 1551,1391 1563,1341",
        "495,1267 371,1273 441,1277 443,1269",
        "745,1253 743,1293 731,1309 735,1319 741,1307",
        "201,1241 225,1231 237,1259 241,1241 233,1239 233,1227 217,1229",
        "665,1145 669,1149 693,1137 713,1137 737,1145 749,1157 717,1131",
        "1093,1119 1087,1103 1081,1119 1065,1113 1087,1125",
        "911,1077 907,1083 911,1089 921,1089 919,1093 951,1117",
        "1327,1073 1287,1097 1279,1117 1297,1121 1329,1101 1297,1119 1283,1117 1287,1103",
        "1031,1035 1027,1065 1033,1077 1031,1089 1041,1097 1033,1089 1029,1051 1037,1045 1059,1065",
        "1011,985 1015,987 1021,999 1027,1021 1029,1013 1045,1027 1027,1009 1027,1005 1033,1001 1021,993 1025,989 1021,991 1015,987 1017,985",
        "947,935 967,957 973,957 967,957 965,951",
        "819,721 815,729 815,753 817,753 815,733 817,731 821,733 827,741 823,737 825,733 819,729",
        "1313,549 1317,557 1325,555 1329,561 1325,555",
        "655,231 655,275 663,287 663,301 665,279 659,281 661,247",
        "715,151 703,151 705,161 695,177",
        "1435,69 1449,71 1471,93 1489,161 1491,213 1489,197 1497,197 1497,147 1483,91 1457,63",
        "1373,27 1379,31 1371,33 1395,45 1393,39 1405,33 1397,19"
    ]),
    asukaInk(134.0, 66.0, 61.0, 0, [
        "249,2095 243,2143 229,2167 227,2183 241,2163",
        "423,1655 425,1683 451,1719 441,1695 439,1699 427,1681",
        "1637,1451 1635,1465 1565,1547 1633,1471",
        "537,1073 541,1111 561,1127 599,1123 601,1117 585,1125 559,1125 543,1111 537,1097 539,1071 547,1055",
        "811,881 799,893 791,895 789,899 775,899 771,895 763,895 761,893 765,885 763,885 749,901 787,903 797,897",
        "1115,709 1143,727 1131,715",
        "817,653 813,667 813,689",
        "987,647 1003,663 993,649",
        "853,641 859,663 853,643 855,641 863,643 865,671 863,673 861,669 863,673 865,671 867,673 865,677 867,679 865,645 863,641",
        "1113,633 1113,639 1117,643 1121,657 1121,651",
        "997,631 995,635 1009,663 1007,665 1023,683",
        "963,615 967,625 983,645 985,641 975,633",
        "1247,593 1215,615 1227,607 1249,599 1245,597",
        "1101,583 1123,617 1127,619 1145,645 1151,649 1157,643 1155,637 1153,641 1147,633 1141,615 1139,615 1141,617 1139,623 1131,619 1117,599 1113,597 1111,591",
        "1145,645 1147,643 1155,645 1153,647",
        "1257,573 1273,583 1287,585 1297,593 1285,577 1283,579 1277,573 1281,579 1275,581",
        "987,571 991,583 1003,601 1009,605 995,583 991,581",
        "1555,555 1557,579 1569,605",
        "639,335 661,351 653,331"
    ]),
    asukaInk(170.0, 84.0, 63.0, 0, [
        "423,1605 419,1631 411,1607 409,1613 423,1673",
        "97,1589 95,1607 99,1601 101,1611 91,1617 91,1653 91,1629 97,1627 105,1603",
        "1821,1537 1789,1615 1791,1623 1789,1615 1823,1559",
        "609,1507 613,1565 615,1553 617,1581 635,1627 661,1669 703,1707 673,1677 645,1623 647,1635 639,1625 623,1581 627,1567 627,1571 617,1515 621,1545 615,1545 615,1529 609,1537",
        "509,1367 487,1369 465,1383 471,1377 475,1379 467,1387 483,1377 493,1379 501,1371 499,1383",
        "1753,993 1791,1041 1789,1047 1811,1063 1795,1047 1797,1041 1817,1063 1795,1039 1789,1039 1791,1033 1767,1001 1765,1005",
        "591,957 565,965 563,973",
        "681,905 657,915 649,907 657,895 645,915 625,931 653,919 649,917 653,913 657,917",
        "713,795 695,829 697,837 705,831 713,809 713,831",
        "687,737 657,823 653,821 645,839 617,871 617,881 643,851 679,775 687,773 691,755",
        "793,697 789,701 795,709",
        "1617,637 1647,709 1641,695 1645,681 1659,701",
        "987,611 991,623 987,625 981,619 995,633",
        "1137,607 1153,639 1143,607 1141,609",
        "1547,589 1551,611 1557,601 1557,613 1571,629",
        "843,585 851,631 861,631 865,595 863,595 865,607 861,619 859,601 857,603 853,601 849,593 847,605",
        "963,553 967,563 965,565 973,581 977,583",
        "1263,549 1267,559 1265,561 1261,559 1273,565 1285,579",
        "1283,493 1295,517 1279,511 1307,525",
        "1507,435 1505,459 1521,487 1517,469 1523,469 1523,473 1519,461 1515,465 1517,457 1511,443 1509,449 1505,443",
        "693,383 683,399 687,403 679,405 651,459 687,419 659,449 661,439 675,427",
        "1501,377 1513,417 1515,385",
        "643,355 615,361 623,363 609,365 603,375 597,373 587,389 609,383 597,385 629,363 625,357",
        "1503,343 1505,349 1497,351 1535,389 1535,383 1539,387 1523,359",
        "565,311 587,311 633,329 621,321 625,317 651,331 641,323 645,321 597,303 571,305 579,309",
        "1507,251 1509,323 1523,341 1515,273 1515,295 1509,295 1511,257 1507,265",
        "1477,199 1475,257 1479,217 1479,271 1487,289 1493,235 1483,203 1483,209 1477,209",
        "853,191 781,201 791,203 765,205 751,215 757,209 767,211 765,205 779,209 813,197 845,201 847,193 855,211",
        "723,165 765,157 739,155 751,157 745,161 731,157",
        "1609,103 1637,101 1633,107 1623,107 1621,113 1629,117 1637,115 1631,111 1661,109 1657,101"
    ]),
    asukaInk(179.0, 49.0, 18.0, 0, [
        "1481,1685 1473,1691 1443,1677 1417,1677 1355,1709 1317,1721 1265,1717 1205,1687 1205,1703 1223,1729 1263,1761 1305,1775 1353,1779 1397,1769 1427,1751 1457,1725",
        "749,1477 731,1525 735,1583 759,1641 785,1663 785,1669 843,1701 897,1707 957,1691 993,1667 1003,1649 973,1659 891,1661 849,1643 749,1563 741,1543"
    ]),
    asukaInk(164.0, 60.0, 26.0, 0, [
        "399,1983 373,1957 367,1957 373,1963 359,1961 335,1973 335,1989 343,1997 391,1991",
        "1205,1705 1207,1717 1237,1749 1271,1771 1309,1783 1385,1781 1429,1753 1373,1779 1305,1777 1263,1763 1229,1737",
        "731,1563 737,1605 759,1647 779,1669 823,1699 867,1709 911,1709 965,1693 993,1669 961,1691 897,1709 843,1703 785,1671 783,1663 757,1641 737,1597",
        "1533,755 1635,873 1623,845 1629,867 1593,815 1595,825",
        "1519,749 1539,813 1611,943 1555,843",
        "739,367 689,417 703,403 705,409 705,399 735,369 711,425 715,431 709,451 723,413 721,403",
        "1423,301 1461,333 1477,341 1461,329 1465,327 1489,345"
    ]),
    asukaInk(85.0, 35.0, 41.0, 0, [
        "223,2189 247,2217 249,2235 261,2251 319,2253 291,2245 295,2237 327,2229 261,2233 245,2211 235,2179 233,2187",
        "951,2169 941,2181 921,2263 925,2259 927,2265 917,2269 897,2349 901,2355 951,2187",
        "1355,2119 1341,2143 1337,2129 1339,2145 1347,2151 1351,2255 1363,2353 1345,2143",
        "969,2071 963,2075 965,2085 953,2109 951,2123 957,2117 959,2131 973,2079",
        "981,2037 969,2035 961,2051 971,2051",
        "377,2007 381,2019 409,2009",
        "1357,1857 1345,1873 1339,1871 1341,1861 1319,1851 1293,1851 1249,1867 1227,1899 1227,1931 1261,1931 1239,1931 1227,1915 1235,1887 1261,1863 1295,1851 1317,1851 1335,1865 1331,1889 1303,1921 1277,1935 1285,1939 1309,1919",
        "797,1821 811,1839 831,1849",
        "1409,1793 1393,1819 1401,1819 1405,1831",
        "811,1749 833,1759 849,1775 865,1807 867,1829 857,1773",
        "1561,1569 1565,1785 1567,1675",
        "1535,1439 1531,1455 1521,1459 1523,1477",
        "741,1349 745,1403 755,1363 753,1367",
        "681,1273 683,1277 695,1273 715,1289 699,1267 689,1275",
        "1113,1225 1141,1293 1139,1275 1129,1265 1133,1263 1117,1241",
        "755,1223 741,1325 749,1299",
        "1029,1161 1061,1189 1101,1211 1109,1223 1087,1197",
        "941,1103 975,1133 1007,1153 1009,1149 1027,1169 1005,1141 991,1143",
        "1047,1045 1095,1111 1073,1077 1073,1057 1121,1077 1139,1095 1109,1069 1057,1043",
        "1331,1011 1319,1019 1309,1031 1299,1035 1295,1041 1271,1051 1265,1059 1259,1059 1257,1063 1247,1065 1221,1079 1209,1097 1233,1075 1237,1075 1251,1065 1265,1061 1271,1053 1273,1055 1295,1041 1299,1041 1303,1033 1315,1029 1317,1023",
        "953,1013 957,1005 979,983 993,981 1001,983 1005,989 1011,991 1013,1005 1021,1017 1023,1027 1019,1009 1011,991 1001,981 985,973 977,977",
        "951,947 949,947 957,953 959,961 965,963 965,967 949,989 951,997 945,1003 943,999 945,997 941,1003 943,1001 945,1007 941,1011 939,1007 937,1009 941,1011 925,1043 941,1011 969,971 969,965",
        "957,979 959,983 951,991 949,989",
        "895,931 887,931 883,943 891,939",
        "865,929 875,933 879,941 879,935 875,931",
        "915,907 921,915 917,921 899,923 897,921 883,923 871,921 875,923 893,921 901,923 903,921 905,923 923,921",
        "1373,869 1385,893 1379,875",
        "837,829 833,835 835,837 839,833 841,837 843,831",
        "1417,779 1407,781 1399,805 1403,803 1405,795 1411,793 1411,781 1413,779 1417,785 1415,783",
        "1155,721 1157,729 1155,731 1159,733 1151,735 1163,739",
        "989,661 991,665 989,667 985,665 987,667 985,669 991,673 989,675 981,673 983,675 981,677 983,679 981,677 983,675 991,675 999,683 1005,683 1011,687 1015,695 1013,693 1017,691 1007,685 1011,683 995,675",
        "1259,599 1245,601 1231,609 1225,607 1245,593 1197,623 1189,635 1203,623 1219,615 1223,617 1209,627 1239,607",
        "1227,609 1219,615 1215,613 1223,607",
        "1303,539 1325,549 1339,563 1337,561 1339,559 1345,563 1329,549 1317,533 1319,535 1313,545 1307,541 1311,539 1307,541",
        "677,307 685,341 691,345 691,361 699,355 695,359 691,355 699,333 691,343 689,323",
        "649,235 637,243 637,257 657,321 679,361 651,281",
        "1501,141 1503,201 1511,165 1509,143 1507,147"
    ]),
    asukaInk(90.0, 1.0, 2.0, 0, [
        "1181,2339 1145,2367 1153,2367",
        "727,2331 733,2349 739,2351 739,2365 757,2367",
        "661,2227 665,2255 669,2243 681,2265 687,2263 685,2275 689,2269 695,2283 673,2231 671,2243",
        "1201,2177 1173,2221 1181,2211 1177,2227",
        "483,2069 453,2103 465,2093 459,2109",
        "1017,2033 1023,2037 1017,2039 1027,2043 1057,2043",
        "1253,1987 1227,2019 1177,2055 1195,2051 1215,2035 1205,2043 1199,2041 1237,2015",
        "679,1951 693,2105 713,2191 745,2283 745,2275 751,2275 711,2173 697,2091 699,2099 693,2105 695,2067 687,1995 679,1981 683,1977",
        "1337,1841 1327,1833 1291,1829 1239,1853 1213,1885 1209,1899 1213,1933 1217,1937 1211,1929 1215,1891 1223,1875 1253,1847 1277,1835 1323,1835",
        "1611,1741 1605,1789 1593,1831 1599,1825 1597,1833",
        "795,1735 777,1749 773,1771",
        "1617,1679 1611,1733 1619,1713",
        "1187,1541 1177,1531 1145,1535",
        "1101,1445 1083,1445 1079,1459 1083,1453 1087,1457 1087,1469 1089,1455 1099,1453 1091,1449",
        "1475,1353 1489,1403 1495,1395 1493,1423 1493,1409 1499,1409 1499,1417 1493,1389",
        "819,1251 789,1287 783,1311 797,1279",
        "1157,1223 1151,1225 1153,1275",
        "395,1155 393,1169 379,1181 391,1175 401,1187",
        "1559,1135 1561,1257 1555,1323 1571,1319 1561,1305 1565,1197",
        "533,1079 533,1121 549,1139 563,1145 591,1145 613,1135 587,1143 549,1139 537,1119 533,1121",
        "809,1049 769,1145 771,1167 769,1147 775,1149 793,1091 809,1067 805,1063",
        "1449,1041 1449,1063 1445,1047 1439,1049 1441,1055 1445,1051 1443,1063 1449,1069 1457,1157 1459,1109 1457,1135 1453,1123 1457,1087",
        "1543,1061 1549,1067 1553,1103 1551,1053 1573,1049 1573,1055 1591,1061 1595,1057 1599,1061 1595,1063 1609,1063 1607,1067 1615,1069 1621,1065 1619,1071 1649,1081 1653,1077 1719,1107 1617,1065 1573,1017 1569,1017 1609,1059 1557,1045 1565,1049 1553,1051",
        "557,989 537,1001 525,1019 517,1013 513,1017 517,1021 489,1055 513,1025 515,1029",
        "1551,733 1555,741 1549,743 1593,807 1587,791 1585,795 1581,791 1585,787 1571,769 1571,759 1563,753 1563,743 1559,745 1561,739",
        "621,433 611,433 565,457 533,499 585,457 619,441",
        "673,269 679,291 689,301 701,287 687,287",
        "741,215 723,247 725,253 719,255 723,263 733,249 727,279 739,223 745,221",
        "783,159 747,203 785,165 777,169",
        "1429,151 1473,175 1459,165 1459,155",
        "1315,63 1315,71 1325,79 1317,81 1319,85 1323,81 1331,85 1323,87 1365,99 1335,85",
        "1499,35 1485,73 1497,69 1499,51 1505,47"
    ]),
    asukaInk(124.0, 20.0, 25.0, 0, [
        "693,2331 717,2367 705,2335 703,2339",
        "1167,2323 1161,2335 1171,2341 1177,2337 1167,2331",
        "453,2135 439,2149 435,2171 427,2175 403,2225 393,2279 389,2367 393,2309 409,2221 433,2181 437,2155",
        "369,2145 389,2149 415,2127 383,2141 371,2137 371,2121",
        "693,2115 693,2141 699,2143 707,2173 707,2195 735,2271 739,2303 735,2309 693,2263 691,2249 665,2207 693,2273 735,2335 755,2351 753,2315 711,2195",
        "1233,2033 1203,2083 1207,2085 1195,2121 1203,2137 1213,2121 1217,2083",
        "481,1975 431,1985 425,1979 427,1985 439,1981 455,1985",
        "675,1973 683,2091 687,2099 691,2095 691,2105",
        "779,1883 779,1903 767,1909 765,1917 761,1911 757,1915 753,1905 739,1903 685,1953 699,1949 735,1913 755,1925 769,1925 787,1903",
        "783,1819 785,1841 799,1861 795,1893 785,1877 795,1893 807,1883 809,1861",
        "1633,1711 1617,1723 1611,1801 1623,1787 1615,1765 1617,1741",
        "1157,1681 1163,1687 1187,1687 1187,1679 1183,1683 1163,1675",
        "1003,1719 1013,1743 1057,1765 1145,1771 1169,1753 1157,1701 1165,1747 1147,1763 1067,1759 1019,1737 1011,1729 1011,1717 1045,1667",
        "119,1561 119,1575 131,1601 203,1713 307,1835 313,1857 347,1907 335,1941 345,1949 357,1947 347,1939 351,1897 243,1739 213,1711 177,1653 165,1643 137,1585 139,1551 137,1559 131,1555",
        "1745,1461 1693,1509 1687,1503 1691,1493 1675,1487 1685,1467 1669,1451 1649,1463 1641,1457 1637,1439 1643,1487 1571,1545 1571,1565 1579,1569 1581,1641 1575,1645 1577,1671 1575,1665 1579,1673 1575,1845 1581,1841 1585,1847 1603,1779 1609,1669 1627,1653 1677,1655 1683,1637 1677,1617 1689,1545 1733,1489 1743,1469 1737,1467",
        "1681,1437 1677,1445 1685,1453 1689,1447",
        "1479,1409 1473,1419 1495,1473 1497,1493 1495,1463",
        "23,1391 43,1417 57,1423 57,1417",
        "799,1285 791,1303 795,1305 791,1345 801,1327",
        "765,1243 767,1269 777,1283 785,1271 781,1275 773,1269",
        "1161,1225 1159,1271 1173,1287 1173,1237 1165,1231 1169,1227",
        "1125,1121 1119,1141 1133,1149 1139,1145 1139,1135",
        "529,1115 535,1131 569,1157 593,1149 607,1151 605,1157 613,1157 603,1173 613,1157 627,1153 619,1153 615,1141 589,1149 563,1149 543,1137",
        "1243,1097 1189,1159 1163,1163 1151,1173 1165,1173 1201,1157 1247,1105 1241,1103",
        "1293,1057 1259,1079 1253,1099",
        "819,1055 825,1053 845,1067 875,1109 865,1075 853,1059",
        "1393,969 1399,995 1419,1013 1425,1023 1425,1029 1433,1033 1429,1029 1429,1021 1425,1019 1425,1015 1423,1019 1413,999 1397,985",
        "661,925 679,927 687,923 729,921 743,923 753,929 759,937 759,973 761,967 765,971 769,989 779,999 777,1001 783,1005 785,1013 795,1025 801,1043 803,1035 801,1019 805,1017 803,1015 805,1011 795,1003 793,991 787,1001 783,995 787,991 785,985 779,985 771,977 769,967 777,957 775,953 777,949 771,945 773,941 771,933 765,927 751,921 717,919 693,923 677,921 671,925",
        "639,577 627,587 615,639 621,623 617,621 641,583"
    ]),
    asukaInk(190.0, 48.0, 49.0, 0, [
        "1181,2281 1175,2323 1187,2329 1203,2317 1195,2321 1181,2317",
        "641,2203 645,2245 641,2251 649,2269 659,2273 687,2337 651,2257",
        "1253,2105 1259,2107 1263,2123 1261,2139 1261,2129 1267,2131 1267,2149 1263,2149 1267,2171 1267,2109",
        "423,2055 409,2057 387,2085 375,2129 393,2127 379,2119 381,2103 395,2075 411,2057",
        "1247,2027 1237,2055 1249,2049 1255,2053 1257,2095 1265,2099 1257,2033",
        "565,1995 503,2061 469,2121 489,2083",
        "525,1975 513,1981 529,1987 527,2003 503,2029 499,2041 435,2103 481,2063 527,2009 531,1985",
        "633,1943 627,1943 627,1937 609,1955 615,1949 615,1955 627,1951",
        "385,1907 359,1929 365,1933 369,1919 383,1915",
        "349,1871 367,1893 393,1887 367,1887",
        "1143,1667 1143,1695 1155,1725 1149,1751 1059,1745 1055,1739 1031,1733 1031,1709 1025,1729 1067,1747 1111,1753 1151,1751 1157,1745",
        "147,1565 151,1579 157,1567 169,1565 205,1591 177,1567 153,1559",
        "1721,1531 1709,1543 1703,1573 1707,1567 1713,1571 1715,1555 1725,1541",
        "1347,1523 1339,1541 1287,1593 1251,1619 1281,1603 1343,1537",
        "1067,1477 1069,1525 1085,1535 1129,1531 1139,1537 1137,1521 1107,1535 1079,1531 1065,1513",
        "1407,1481 1441,1495 1483,1543 1493,1545 1493,1507 1481,1467 1491,1499 1489,1531 1479,1531 1435,1489",
        "767,1415 769,1425 779,1427 797,1417 775,1421 769,1413 773,1401",
        "1639,1383 1643,1441 1655,1443 1651,1395 1649,1413",
        "1695,1349 1681,1351 1665,1373 1667,1377 1673,1371 1679,1381 1673,1411 1685,1363",
        "1487,1341 1511,1405 1521,1407 1513,1401",
        "1461,1339 1475,1387 1465,1399 1471,1401 1475,1371",
        "1795,1325 1791,1373 1775,1409 1791,1383",
        "97,1323 81,1323 81,1329 69,1331 49,1351 37,1353 27,1367 27,1381 37,1387 29,1369 39,1355 75,1333 87,1335 91,1349 71,1397 57,1401 43,1391 57,1405 71,1403 83,1363 93,1349",
        "1459,1335 1449,1307 1431,1301 1285,1333 1267,1343 1201,1407 1155,1437 1131,1435 1109,1413 1077,1365 1117,1423 1113,1433 1089,1437 1117,1435 1137,1449 1141,1465 1133,1487 1133,1517 1155,1483 1147,1479 1147,1465 1157,1453 1189,1451 1203,1461 1189,1449 1161,1445 1143,1461 1137,1445 1145,1437 1153,1441 1197,1413 1273,1339 1305,1327 1433,1303",
        "811,1303 819,1307 817,1311 823,1305 813,1295 813,1277 821,1259 855,1225 877,1215 905,1225 917,1237 1009,1287 893,1217 869,1213 847,1229 813,1269",
        "321,1217 317,1211 297,1219 291,1211 263,1229 261,1239 267,1241 261,1245 283,1235 285,1221 293,1231",
        "1747,1165 1761,1205 1763,1197 1769,1203 1777,1201 1779,1211 1777,1193 1773,1197",
        "597,1175 593,1163 561,1165 589,1169 591,1185 557,1233 537,1247 383,1255 273,1269 265,1259 287,1241 263,1253 261,1267 291,1271 355,1259 539,1247 561,1233",
        "1371,1169 1391,1173 1423,1161 1391,1169 1383,1163 1383,1153",
        "707,1117 679,1123 647,1139 629,1133 637,1119 629,1139 637,1143",
        "1265,1109 1249,1123 1261,1123 1265,1117 1267,1127",
        "797,1103 769,1199 771,1237 777,1255 787,1263 793,1255 777,1253 769,1205",
        "773,1097 767,1117 755,1131 745,1131 727,1119 745,1133 763,1131",
        "1615,1075 1655,1095 1677,1097 1677,1103 1703,1119 1697,1127 1733,1149 1687,1099",
        "847,1089 825,1065 809,1075 799,1099 821,1069 829,1069",
        "645,1051 639,1075 619,1109 629,1101 627,1113 643,1093",
        "1339,1031 1327,1033 1307,1061 1329,1055 1333,1045 1339,1043",
        "1411,1029 1425,1039 1439,1075 1441,1139 1433,1159 1429,1159 1439,1157 1443,1143 1441,1073 1433,1047",
        "1479,1017 1463,1019 1461,1041 1475,1097 1475,1123 1477,1101 1465,1047 1469,1027 1487,1021 1517,1031",
        "1379,979 1371,979 1359,991 1349,1017 1345,1019 1345,1043 1351,1049 1357,1063 1357,1073 1353,1083 1353,1103 1357,1111 1357,1099 1353,1093 1357,1083 1357,1059 1347,1043 1347,1025 1361,993 1373,983 1381,985 1391,1001 1387,985",
        "699,933 721,939 729,949 727,939 743,941 749,967 751,947 745,941",
        "741,199 723,223 701,267 687,265 697,269 711,253 713,257",
        "671,187 645,187 647,211 657,213 671,197",
        "665,187 669,197 653,207 645,197 653,187",
        "1333,67 1351,85 1413,131 1349,71 1367,71 1349,69 1351,55",
        "1447,41 1467,59 1481,61 1489,35 1479,57 1459,49 1461,31"
    ]),
    asukaInk(123.0, 39.0, 17.0, 0, [
        "1815,1487 1803,1523 1801,1563 1781,1603 1779,1629 1769,1645 1811,1557 1819,1523",
        "625,1421 617,1499 623,1533 629,1539 631,1571 635,1569 633,1585 663,1653 653,1637 655,1629 649,1627 649,1615 645,1619 649,1609 637,1575 639,1555 625,1483",
        "501,1395 477,1441 483,1435 487,1439 503,1421 503,1413 493,1413",
        "1617,1033 1619,1041 1639,1045 1633,1043 1639,1037",
        "1811,991 1821,1003 1819,1009 1821,1005 1827,1011 1845,1063 1861,1061 1863,1053 1847,1033 1849,1027 1831,1005 1843,1019 1841,1025",
        "817,843 809,841 799,843 801,845 799,857 795,863 795,871 793,873 791,871 793,873 791,875 785,875 791,881 795,881 811,869 811,857 817,855",
        "717,821 709,877 691,903 703,901 701,895 723,873 725,845",
        "691,767 663,833 663,851 631,899 487,995 489,989 499,991 527,977 523,969 549,963 545,959 553,961 577,947 645,893 633,901 689,803",
        "1521,733 1587,803 1561,767 1547,757 1545,747",
        "1513,731 1509,761 1523,807 1525,841 1535,861 1533,871 1597,983 1605,985 1599,993 1611,1007 1643,1015 1651,1023 1653,1043 1681,1053 1727,1093 1729,1089 1747,1113 1771,1131 1795,1165 1795,1143 1787,1137 1793,1135 1741,1097 1665,1027 1665,1019 1637,995 1641,991 1613,967 1609,957 1613,953 1589,935 1563,901 1529,823",
        "1619,657 1631,679 1627,689 1661,763 1657,767 1667,787 1667,803 1719,859 1723,877 1749,917 1767,935 1771,949 1779,951 1779,963 1791,967 1787,973 1797,975 1797,985 1809,987 1755,913 1757,907 1727,869 1723,853 1715,851 1713,839 1709,841 1705,827 1699,827 1651,737 1655,735",
        "1619,625 1629,651 1669,713 1673,711 1671,717 1685,743 1757,833 1757,825 1751,827 1747,817 1755,817 1757,821 1745,813 1745,801 1703,733 1699,731 1701,743 1685,729 1635,651 1633,633 1625,623",
        "1535,599 1533,611 1541,625 1547,619 1549,627 1547,601 1545,613",
        "1095,567 1123,601 1133,607 1121,587 1115,585 1109,577 1103,575",
        "937,557 943,573 947,575 951,591 957,595 965,613 987,637 991,637 989,631 961,605 961,599 955,587 949,585 945,565",
        "821,553 821,575 819,585 815,587 819,589 813,591 813,597 807,609 809,621 805,631 803,647 805,655 797,701 799,701 805,677 805,657 807,655 805,647 809,639 809,623 813,619 813,601 819,595",
        "955,529 959,527 975,543 981,557 995,573 997,581 1007,587 1007,591 1013,597 1015,607 1021,607 1033,619 1035,625 1047,631 1049,637 1053,637 1057,645 1067,655 1071,655 1079,663 1077,665 1079,669 1083,667 1091,679 1097,681 1115,697 1121,699 1125,697 1125,691 1115,675 1109,679 1087,661 1089,663 1085,665 1075,649 1071,653 1063,647 1065,641 1067,643 1051,627 1041,621 1029,605 1013,597 1011,585 1003,583 1001,575 983,557 965,523",
        "749,519 747,523 751,527 747,533 745,529 743,535 747,539 741,545 741,559 737,565 735,577 729,579 727,575 727,585 723,587 725,597 719,611 719,639 725,635 723,631 727,625 725,619 731,613 733,591 737,585 739,569 741,571 741,591 747,593 747,601 755,603 755,621 759,633 757,661 763,677 763,685 767,691 767,705 773,707 773,711 765,719 771,731 775,727 785,729 789,725 787,723 791,719 791,711 787,701 775,685 777,683 769,667 763,643 765,635 759,627 759,619 755,613 757,603 753,589 753,565 751,563 751,541 753,539 755,541 755,549 753,519 751,525",
        "1413,499 1407,507 1409,527 1409,515 1421,541 1425,537 1439,547 1483,613 1495,619 1497,629 1473,577",
        "905,471 915,519 933,545 909,495",
        "1111,445 1115,449 1111,453 1117,453 1155,495 1177,509 1183,517 1189,519 1197,527 1201,527 1207,537 1251,567 1271,575 1273,573 1269,567 1265,571 1233,555 1209,533 1207,535 1201,521 1193,519 1181,505 1171,499 1151,479 1143,475 1137,467 1133,469",
        "1241,437 1259,453 1277,459 1275,461 1277,459 1281,461 1327,513 1341,519 1345,517 1347,521 1349,519 1355,531 1373,551 1371,553 1379,559 1385,581 1397,587 1395,591 1399,601 1409,605 1417,613 1415,615 1421,615 1421,607 1417,599 1405,589 1409,587 1395,583 1393,567 1391,571 1387,567 1385,555 1383,557 1381,555 1381,549 1373,541 1373,537 1367,535 1369,531 1363,529 1365,525 1347,511 1345,507 1347,505 1345,507 1329,491 1333,495 1331,501 1299,469 1301,471 1297,473 1287,463 1289,461 1285,457 1279,457 1277,451 1273,453 1271,451 1273,449 1267,443 1263,445 1261,441 1257,441 1253,437 1255,435 1243,439",
        "707,427 701,451 693,459 691,499 677,531 675,577 693,635 695,705 697,701 705,725 717,737 703,691 699,657 709,647 697,595 691,595 689,561 691,489 705,457 701,439",
        "703,417 685,427 659,455 665,457 675,445 691,439",
        "1407,377 1455,423 1455,433 1447,433 1461,457 1503,493 1519,517 1529,519 1523,497 1501,473 1497,457 1467,427 1469,423 1439,395",
        "661,371 641,375 623,387 653,381",
        "1551,355 1553,383 1607,513 1635,541 1559,395 1561,385 1551,369",
        "819,147 787,175 791,177",
        "1013,91 1027,107 1023,109 1039,111 1029,107 1039,105 1035,101 1041,93 1033,89 1037,79"
    ]),
    asukaInk(17.0, 36.0, 71.0, 0, [
        "1375,897 1377,917 1375,933 1371,935 1371,939 1379,923 1379,905",
        "1361,893 1357,899 1355,917 1351,927 1335,953 1331,965 1325,967 1313,981 1277,1011 1251,1025 1245,1031 1233,1035 1201,1061 1187,1065 1183,1069 1163,1069 1125,1055 1107,1043 1099,1043 1093,1039 1093,1035 1083,1033 1077,1037 1085,1041 1089,1037 1093,1041 1089,1045 1105,1053 1113,1061 1117,1061 1137,1075 1149,1087 1165,1119 1171,1123 1181,1123 1195,1105 1195,1099 1193,1103 1191,1097 1201,1083 1203,1085 1199,1093 1201,1095 1207,1077 1229,1061 1235,1061 1267,1045 1269,1041 1273,1041 1281,1033 1293,1029 1299,1023 1297,1025 1295,1021 1301,1015 1295,1017 1293,1013 1313,993 1333,967 1333,959 1353,927",
        "949,753 953,759 951,761 955,759 959,765 963,763 953,759",
        "987,713 991,727 989,747 983,757 975,763 979,761 981,763 989,753 987,749 993,743 991,739 993,719",
        "1307,687 1303,695 1291,705 1273,707 1267,703 1281,709 1297,701",
        "945,683 935,685 927,691 923,697 923,715 919,719 925,721 935,741 937,741 927,723 925,707 933,689 939,689 945,685 949,689 945,713 949,723 955,729 965,731 975,719 971,717 973,719 961,727 955,721 953,711 953,717 951,719 949,717 949,687",
        "1303,655 1309,667 1309,683 1311,673 1309,659",
        "1273,625 1259,625 1245,637 1243,635 1245,647 1239,649 1243,655 1239,669 1245,671 1243,679 1245,681 1247,679 1255,689 1247,669 1247,651 1259,633 1265,631 1269,633 1265,645 1265,661 1267,669 1279,679 1283,677 1295,655 1279,663 1273,645 1275,637",
        "1269,651 1271,649 1273,653 1271,655"
    ]),
    asukaInk(152.0, 14.0, 15.0, 0, [
        "1213,2313 1195,2327 1207,2329 1179,2367 1199,2345",
        "459,2135 447,2165 439,2167 435,2199 425,2207 407,2269 411,2273 403,2299 397,2363 411,2271",
        "1263,2099 1255,2099 1231,2119 1225,2135 1251,2103 1263,2105",
        "669,1971 655,2013 653,2051 647,2053 639,2193 647,2229 641,2197 647,2179 673,2189 685,2203 697,2241 711,2251 715,2243 695,2199 689,2127 665,2099",
        "523,1973 507,1971 489,1993 443,2025 435,2039 463,2011",
        "445,1877 385,1911 435,1895 433,1887",
        "743,1869 717,1911 731,1889 753,1885 755,1891",
        "1643,1731 1629,1737 1625,1757 1629,1769 1645,1737",
        "1153,1649 1145,1667 1147,1683 1149,1671 1177,1671",
        "177,1645 263,1753 335,1861 363,1891",
        "1071,1619 1033,1639 1065,1629 1065,1643",
        "1267,1613 1243,1625 1239,1635 1219,1647 1213,1643 1237,1629 1213,1641 1193,1661 1189,1673 1211,1651 1253,1625 1245,1629 1247,1623",
        "967,1561 975,1571 965,1567 1013,1621 1013,1639 1015,1623 1019,1631 1015,1617",
        "1719,1527 1701,1547 1697,1581 1707,1543",
        "1745,1335 1769,1373 1773,1409 1767,1359",
        "1729,1321 1703,1325 1665,1363 1653,1399 1659,1443 1657,1413 1667,1427 1665,1417 1673,1427 1671,1409 1659,1401 1659,1379 1667,1363 1693,1335",
        "399,1205 385,1209 379,1205 287,1233 263,1251 305,1231",
        "1473,1111 1469,1123 1477,1203",
        "1353,1107 1357,1113 1349,1111 1373,1143 1369,1161 1355,1175 1377,1147 1383,1147 1369,1167 1383,1147",
        "525,1085 519,1125 527,1143 563,1163 593,1161 549,1159 549,1153 525,1137 521,1103",
        "1561,1083 1571,1165 1577,1303 1575,1185",
        "641,1033 649,1055 649,1079 641,1101 625,1121 639,1111 629,1127 651,1085 651,1047",
        "1343,1021 1343,1027 1341,1029 1339,1023 1343,1043",
        "1389,985 1399,1013 1411,1025 1417,1027 1417,1023 1405,1013 1403,1007 1399,1009",
        "693,931 735,935 739,939 745,939 753,947 751,967 761,997 775,1019 793,1039 773,1009 773,1005 765,1001 765,997 761,995 761,989 757,987 753,945 741,935 735,935 733,929",
        "1451,31 1465,25 1481,25 1487,33 1493,29 1485,23 1463,23"
    ]),
    asukaInk(197.0, 68.0, 70.0, 0, [
        "1269,2163 1271,2249 1277,2267",
        "1651,1727 1639,1757 1639,1773",
        "257,1659 311,1729 349,1761 309,1725 273,1673",
        "1707,1569 1691,1615 1697,1615 1709,1583",
        "1495,1519 1497,1541 1493,1547 1485,1545 1495,1557 1499,1551",
        "1739,1501 1721,1529 1727,1537 1741,1511",
        "1203,1463 1203,1491 1195,1501 1167,1511 1163,1523 1171,1525 1167,1517 1201,1497",
        "1111,1437 1135,1455 1121,1527 1139,1519 1143,1503 1169,1481 1151,1487 1133,1519 1129,1503 1139,1459 1127,1441",
        "777,1427 765,1421 759,1439",
        "1789,1387 1781,1403 1779,1399 1759,1451 1757,1475",
        "1475,1377 1473,1403 1481,1407 1483,1393",
        "1703,1349 1697,1349 1683,1369 1677,1425 1685,1375",
        "1303,1327 1263,1341 1221,1387 1155,1433 1127,1427 1077,1359 1099,1397 1131,1433 1155,1435 1201,1405 1275,1335",
        "99,1313 85,1321 97,1321 101,1327 93,1347 105,1325",
        "261,1231 247,1241 257,1247 265,1241 259,1239",
        "907,1225 1039,1303 1075,1355 1049,1311 1031,1295",
        "1779,1199 1795,1269 1795,1345 1793,1247",
        "869,1189 867,1201 813,1247 867,1205",
        "1549,1165 1551,1285 1545,1353 1555,1261",
        "361,1145 335,1157 335,1163 321,1165 315,1177 311,1173 301,1177 305,1187",
        "1691,1103 1723,1131 1727,1141 1723,1143 1749,1171 1747,1163 1761,1177 1761,1163 1759,1167 1747,1143 1725,1121",
        "1335,1019 1331,1029 1323,1033 1317,1043 1327,1031 1335,1029 1337,1031",
        "597,1019 615,1027 629,1043 629,1083 617,1109 627,1097 629,1071 633,1081 643,1047 639,1039 631,1053 625,1033 611,1023 617,1021",
        "559,991 501,1047 493,1065 501,1047",
        "1383,971 1375,969 1359,987 1371,977 1379,977 1385,983"
    ]),
    asukaInk(104.0, 0.0, 0.0, 0, [
        "967,2363 959,2365 953,2359 937,2367 967,2367",
        "795,2367 833,2367 809,2357 799,2359",
        "1189,2335 1173,2341 1179,2345 1157,2365 1167,2357 1169,2367 1181,2357",
        "1173,2285 1161,2327 1173,2305",
        "657,2195 655,2253 675,2297 661,2259 659,2227 673,2229 677,2237",
        "1217,2143 1197,2179 1199,2189 1179,2237 1177,2279 1185,2229",
        "441,2019 425,2027 417,2039",
        "547,2005 541,2011 537,2003 477,2073 483,2075 453,2133 495,2067 493,2055 499,2059",
        "523,1959 515,1957 467,1983 477,1985 461,1995",
        "1019,1645 1019,1653 1047,1657 1043,1667 1057,1651",
        "497,1393 469,1447 475,1445 473,1439",
        "855,1219 839,1227 811,1255 815,1259 809,1267 805,1265 809,1259 801,1267 803,1275 793,1293 821,1251",
        "309,1191 245,1235 301,1199 313,1209",
        "385,1189 399,1191 403,1201 403,1181 401,1189 397,1181",
        "1151,1175 1145,1183 1149,1221 1159,1225 1147,1209 1149,1185 1159,1177 1173,1177",
        "661,1137 705,1123 727,1127 747,1141 725,1123 699,1123",
        "1559,1115 1557,1151 1559,1133 1563,1141 1567,1197 1563,1221 1567,1311 1567,1173",
        "801,1065 769,1143 775,1131 779,1141 777,1123 781,1121 783,1129 781,1111 793,1089 795,1101 803,1077 797,1081",
        "765,477 747,531 753,517 757,601 757,515",
        "721,391 697,431 699,441",
        "671,251 679,277 687,285 693,283",
        "1467,119 1461,111 1459,131 1443,137 1433,149 1417,139 1427,149 1453,151 1461,157 1469,141",
        "1341,83 1359,95 1355,99 1389,117 1417,145 1393,117 1379,107 1375,111 1373,103"
    ]),
    asukaInk(204.0, 42.0, 42.0, 0, [
        "637,2267 659,2285 673,2327 677,2315 657,2273 645,2275",
        "629,2173 633,2219 637,2195",
        "1245,2117 1231,2131 1223,2147 1225,2157",
        "1241,2057 1231,2093 1233,2111 1245,2103 1237,2097 1239,2075 1245,2069 1249,2079",
        "545,2023 515,2065 491,2083 467,2125 417,2263 407,2325 409,2319 413,2331 411,2301 435,2211 445,2199 473,2121 501,2075 515,2067",
        "523,1983 511,1983 507,1989 521,1995 509,2025 525,2003",
        "661,1963 649,1963 659,1973 651,2015 665,1975",
        "493,1947 445,1967 429,1965 435,1971 449,1969",
        "413,1907 371,1919 371,1929",
        "761,1837 749,1835 731,1859 731,1853 707,1879 705,1875 697,1881 701,1885 719,1877 721,1885 689,1935 651,1935 649,1921 627,1941 639,1945 689,1937 721,1899 735,1873 737,1855 749,1843 759,1855 749,1867 755,1879 761,1879 767,1869",
        "381,1771 403,1785 429,1835 433,1827 429,1831 401,1779",
        "307,1729 327,1759 345,1765 335,1761",
        "1141,1683 1151,1731 1145,1745 1109,1747 1051,1737 1091,1749 1149,1749 1153,1725",
        "259,1671 269,1693 303,1729 305,1723 293,1717",
        "1073,1623 1059,1669 1031,1711 1033,1733 1047,1735 1039,1733 1035,1719 1075,1645",
        "157,1569 151,1575 171,1625 179,1629 181,1645 307,1803 323,1835 355,1877 375,1887 395,1881 425,1887 453,1865 423,1883 375,1881 347,1861 289,1771 181,1641 179,1623 165,1605 159,1581 167,1571 187,1581 173,1571",
        "1347,1515 1333,1541 1323,1545 1265,1607 1219,1629 1181,1661 1157,1649 1173,1665 1189,1663 1213,1637 1289,1593 1337,1541",
        "947,1495 951,1531 1015,1611 1023,1629 1039,1633 1065,1619 1035,1627 1021,1619 1011,1599 949,1525",
        "1205,1489 1201,1505 1175,1515 1193,1529 1195,1543 1183,1553 1161,1547 1151,1551 1187,1555 1195,1549 1197,1535 1185,1515 1203,1505",
        "1075,1443 1061,1483 1061,1515 1067,1527 1091,1541 1149,1545 1141,1545 1137,1535 1085,1537 1067,1525 1063,1487",
        "1453,1405 1487,1505 1487,1515 1479,1519 1461,1507 1461,1513 1479,1529 1489,1529 1489,1499 1479,1459 1459,1429",
        "941,1435 907,1393 893,1397 889,1405 855,1395 825,1397 805,1411 843,1397 881,1409 905,1393",
        "1077,1373 1103,1417 1097,1429 1077,1439 1113,1431 1113,1419",
        "1667,1371 1661,1391 1671,1403 1677,1381",
        "1461,1351 1467,1367 1467,1389 1461,1393 1465,1397 1473,1387",
        "85,1335 75,1335 41,1355 31,1369 33,1381 57,1399 71,1393 81,1353 89,1349",
        "71,1351 75,1363 65,1383 53,1387 39,1377 43,1363",
        "1695,1329 1711,1319 1729,1317 1759,1343 1739,1319 1727,1315 1709,1317",
        "1619,1311 1627,1323 1649,1411 1651,1387 1669,1351 1647,1375 1639,1367 1629,1323",
        "1457,1331 1433,1305 1287,1335 1259,1353 1243,1375 1197,1415 1155,1443 1145,1439 1139,1449 1143,1459 1159,1443 1189,1447 1203,1455 1201,1447 1183,1437 1191,1419 1221,1401 1261,1359 1259,1353 1297,1333 1351,1327 1407,1309 1437,1313 1459,1345",
        "835,1305 821,1329 803,1345 779,1393 797,1355 835,1321",
        "1005,1289 1043,1319 1069,1363 1073,1355 1063,1349 1047,1319",
        "1189,1225 1187,1265 1201,1269 1217,1239 1203,1255 1201,1267",
        "815,1277 815,1295 825,1303 831,1297 821,1295 821,1271 865,1225 881,1223 1001,1287 901,1227 885,1223 883,1217 855,1227 823,1259",
        "1765,1201 1759,1237 1765,1221 1777,1215 1789,1283 1787,1357 1779,1371 1773,1367 1777,1393 1789,1373 1793,1317 1777,1203",
        "371,1195 357,1185 363,1193 357,1205 331,1213 323,1195 343,1177 339,1175 321,1189 319,1221 369,1207",
        "1575,1155 1581,1297 1595,1309 1613,1307 1589,1307 1581,1289 1581,1189",
        "1359,1127 1351,1119 1331,1123 1345,1123 1359,1145 1359,1157 1341,1179 1237,1219 1329,1187 1357,1169 1367,1157",
        "1301,1137 1275,1141 1267,1135 1265,1119 1261,1125 1251,1125 1221,1159 1189,1179 1163,1187 1159,1209 1179,1219 1165,1213 1161,1195 1215,1167 1247,1135 1265,1131 1271,1141",
        "561,1225 525,1243 299,1259 295,1247 337,1225 403,1213 415,1203 405,1133 421,1115 405,1131 411,1179 407,1205 299,1237 273,1251 267,1261 285,1267 383,1253 537,1245",
        "1617,1085 1633,1095 1661,1097 1663,1103 1657,1105 1665,1105 1681,1119 1667,1133 1667,1145 1667,1133 1677,1123 1699,1125 1701,1119 1673,1099 1655,1097 1621,1081 1625,1085",
        "829,1071 821,1071 805,1089 783,1153 773,1199 779,1253 793,1253 825,1223 791,1249 777,1237 773,1225 785,1151 801,1103 819,1079 829,1081 847,1099 863,1131 855,1193 829,1219 859,1197 869,1123",
        "1565,1073 1573,1151 1569,1081 1581,1071",
        "1471,1047 1483,1183 1477,1309 1511,1393 1521,1405 1537,1381 1545,1331 1543,1161 1539,1205 1547,1249 1539,1359 1533,1385 1517,1397 1479,1309 1485,1187",
        "1467,1039 1469,1043 1479,1027 1507,1031 1475,1023",
        "607,1007 577,1007 561,1019 557,1005 503,1053 521,1053 511,1097 517,1141 533,1159 549,1161 553,1169 581,1179 575,1201 565,1213 571,1213 581,1199 589,1171 561,1167 533,1153 515,1125 515,1103 541,1035 575,1013",
        "1373,985 1363,993 1359,1001 1359,1009 1355,1011 1355,1019 1349,1025 1349,1043 1359,1057 1359,1089 1357,1091 1359,1111 1381,1141 1387,1145 1383,1159 1387,1165 1407,1165 1409,1161 1415,1161 1395,1161 1389,1153 1391,1151 1371,1125 1361,1107 1359,1097 1361,1061 1353,1047 1351,1033 1353,1023 1361,1011 1361,1005 1371,993 1375,991 1395,1011 1399,1025 1415,1035 1415,1041 1423,1047 1435,1073 1435,1121 1437,1123 1435,1135 1437,1137 1435,1147 1429,1153 1431,1157 1433,1157 1433,1151 1439,1139 1439,1107 1441,1105 1437,1091 1437,1075 1431,1053 1421,1043 1423,1039 1417,1033 1413,1033 1397,1017 1393,1003 1387,999 1381,987",
        "743,943 737,943 739,947 735,957 733,949 729,947 733,953 727,961 731,957 733,961 725,969 737,969 749,989 753,987 755,989 759,1009 767,1015 773,1029 781,1035 783,1041 783,1059 779,1063 773,1087 753,1127 749,1123 747,1125 739,1123 725,1113 711,1111 689,1115 667,1123 663,1127 657,1127 653,1131 645,1131 641,1121 653,1097 653,1081 653,1091 645,1107 647,1109 639,1117 639,1123 635,1129 631,1131 633,1135 647,1137 649,1133 657,1133 679,1121 687,1121 691,1117 713,1113 729,1117 745,1129 755,1129 757,1123 765,1117 765,1109 769,1107 769,1097 773,1093 773,1087 785,1061 787,1045 785,1035 773,1023 763,1003 757,997 753,981 749,979 747,957 741,945",
        "719,197 699,215 695,205 697,217 711,221 705,237 727,203 721,207 711,203",
        "1355,75 1395,107 1381,95 1373,75 1385,67 1407,71 1389,63"
    ]),
    asukaInk(168.0, 95.0, 84.0, 0, [
        "653,1649 651,1655 661,1669 703,1707",
        "591,957 565,965 563,973",
        "713,795 699,823 713,809 715,813",
        "687,737 665,805 679,775 687,773 691,755",
        "1139,607 1153,639 1143,607 1141,609",
        "843,585 851,631 861,631 863,629 863,609 863,617 857,623 845,603",
        "1501,377 1513,417 1515,407 1509,401 1515,385",
        "1515,357 1519,365 1515,371 1539,387 1523,359",
        "1507,251 1509,323 1523,341 1515,273 1515,295 1509,295 1511,257 1507,265",
        "1477,199 1475,257 1479,217 1481,231 1483,225 1493,237 1483,203 1479,211",
        "853,191 781,201 847,193 853,197",
        "723,165 765,157 739,155 751,157 745,161 731,157",
        "1609,103 1637,101 1643,113 1661,109 1657,101"
    ]),
    asukaInk(232.0, 125.0, 72.0, 0, [
        "375,1955 399,1979 405,1977 407,1963 397,1947",
        "1719,995 1775,1045 1755,1039 1795,1063 1751,1005 1765,1027 1755,1025 1737,1005 1743,1011 1739,1015",
        "1585,885 1595,909 1635,953 1617,927 1621,925 1637,943 1639,939 1633,939",
        "1665,873 1681,899 1701,915"
    ]),
    asukaInk(114.0, 42.0, 32.0, 0, [
        "1393,1849 1377,1857 1369,1883 1339,1917 1361,1901 1381,1895 1377,1879 1387,1867 1393,1877",
        "111,1613 123,1657 129,1659 121,1721 121,1757 131,1791 127,1811 109,1777 113,1759 105,1741 107,1709 99,1677 97,1747 119,1809 139,1819 129,1783 131,1757 129,1767 125,1749 135,1661 133,1647",
        "1717,1601 1687,1683 1699,1667 1699,1651 1715,1621",
        "1775,1567 1763,1601 1715,1673 1753,1633 1771,1593",
        "1811,1435 1809,1443 1771,1479 1717,1595 1725,1575 1729,1577 1773,1495 1785,1483 1795,1483 1799,1477 1795,1475 1811,1459",
        "683,1393 681,1433 671,1449 663,1485 665,1559 671,1545 671,1515 677,1507 677,1459 687,1445 681,1417 689,1407",
        "667,1369 641,1421 643,1431 637,1433 647,1559 647,1473 651,1441 655,1437 657,1443 649,1427 663,1395 669,1399 679,1379",
        "615,1351 583,1367 585,1375 573,1381 563,1409 493,1471 477,1475 475,1481 469,1469 453,1511 443,1563 447,1549 451,1569 469,1519 475,1517 469,1507 479,1497 481,1503 493,1483 589,1385 583,1381",
        "663,1289 649,1303 643,1301 549,1353 557,1349 565,1353 575,1341 625,1319 637,1323",
        "687,1285 655,1329 651,1343 669,1321 673,1303 691,1293 703,1307 703,1333 711,1343 713,1369 723,1389 723,1431 701,1463 693,1497 691,1531 697,1561 693,1571 699,1573 699,1601 729,1661 727,1675 735,1701 731,1709 711,1705 741,1739 747,1733 741,1671 733,1637 715,1601 713,1571 703,1545 707,1541 701,1533 709,1475 721,1439 731,1429 729,1377 723,1373 723,1333 705,1295",
        "1681,1083 1731,1111 1709,1091",
        "1769,987 1833,1063 1815,1033 1779,991",
        "1465,941 1475,967 1515,1013 1527,1015 1497,979 1477,969 1473,961 1477,959",
        "1531,917 1533,925 1527,929 1541,939 1543,963 1555,961 1561,967 1561,979 1555,983 1573,1013 1573,983 1539,937",
        "1703,883 1721,917 1727,915",
        "871,867 869,871 873,875 863,877 863,885 859,887 861,893 859,895 863,903 867,905 867,909 869,905 873,913 885,911 889,915 901,911 901,899 899,905 881,907 873,897 873,891 875,889 877,891 875,883 879,881 881,875 889,879 891,883 891,877 881,867 877,867 877,873 873,875",
        "865,889 869,895 867,901 863,897",
        "869,879 871,883 865,887 863,883",
        "851,863 841,861 839,865 837,863 835,867 833,865 831,867 833,871 827,873 829,877 823,879 819,885 821,887 817,893 815,891 813,895 815,903 821,901 823,897 829,903 835,901 839,887 843,883 847,887 845,891 849,889 847,885",
        "819,891 821,897 817,899 815,897",
        "825,843 823,851 827,853 825,859 823,857 821,861 823,863 827,857",
        "817,835 813,837 803,827 797,827 791,823 793,835 791,837 789,831 787,835 789,845 787,847 785,843 783,847 787,849 781,859 775,863 777,869 775,871 773,867 771,869 775,871 773,873 787,853 789,841 793,837 803,833 815,839",
        "1399,821 1393,849 1387,859 1389,863 1385,867 1383,865 1397,905 1399,957 1403,959 1403,965 1421,969 1425,973 1433,973 1461,989 1465,983 1445,953 1441,941 1439,941 1443,945 1441,947 1439,945 1443,965 1437,969 1411,967 1409,965 1411,961 1405,957 1403,943 1399,947 1397,945 1397,903 1395,899 1399,893 1403,895 1395,891 1395,883 1391,879 1393,865 1397,859 1409,869 1409,875 1415,883 1413,893 1419,897 1417,901 1421,899 1425,901 1419,877 1413,867 1411,859 1413,855 1407,849 1405,841 1403,843 1395,841 1399,833 1407,835 1409,833 1413,837 1413,819 1403,829 1399,827 1401,823",
        "1397,857 1403,855 1405,859 1401,863",
        "769,789 767,791 759,785 755,789 757,799 753,801 755,805 751,807 755,809 757,815 755,833 749,833 745,827 743,829 741,823 739,827 731,817 733,815 731,817 741,833 761,843 759,861 755,865 755,875 733,893 725,893 717,899 737,899 745,893 755,881 765,861 763,857 765,855 767,857 769,853 767,849 771,845 769,843 771,839 777,837 775,829 777,827 779,831 781,827 779,817 781,815 783,819 785,807 781,805 777,797 775,799 769,793",
        "1455,763 1447,777 1431,779 1439,783 1421,799 1427,847 1461,937 1459,911 1445,885 1443,851 1429,835 1431,821 1425,819 1425,811 1445,785 1459,777 1477,827 1483,873 1505,917 1523,939 1535,981 1567,1017 1525,951 1495,879 1487,843 1483,847 1483,829 1467,775",
        "1623,713 1623,721 1625,713 1631,723 1631,743 1641,769 1645,767 1641,749 1631,735 1631,719",
        "1127,681 1131,687 1131,693 1139,697 1141,707 1137,715 1127,713 1131,713 1145,723 1143,721 1145,713 1141,711 1139,695",
        "727,665 723,713 731,757 721,763 711,759 699,737 721,773 729,769 733,773 725,707",
        "737,641 737,669 755,719 745,647",
        "821,627 819,627 819,645 813,647 811,655 813,657 811,681 807,691 803,723 805,733 801,749 797,753 799,757 791,763 785,759 779,761 771,753 767,741 761,735 759,741 765,743 765,747 783,769 783,773 791,775 795,779 793,781 795,779 797,781 797,787 799,783 795,777 805,763 807,751 805,745 807,727 805,725 809,709 813,657 819,649",
        "1013,611 1013,615 1025,623 1023,627 1019,623 1031,637 1035,635 1037,637 1035,641 1039,639 1041,641 1039,645 1085,689 1087,687 1091,693 1103,701 1105,699 1113,709 1117,707 1115,703 1075,679 1073,671 1049,649 1047,651 1021,617 1013,615",
        "827,583 823,587 825,589 821,599 821,623 823,613 827,609 825,607",
        "1531,563 1531,569 1523,571 1525,585 1533,581 1543,589 1545,581",
        "653,545 647,543 635,569 655,563",
        "1513,521 1537,549 1533,531 1527,539 1521,523",
        "1317,521 1329,529 1355,557 1367,581 1377,587 1383,601 1387,599 1389,601 1387,605 1389,607 1391,605 1401,623 1403,621 1409,627 1409,633 1411,631 1419,641 1417,645 1423,649 1427,647 1433,649 1435,641 1433,643 1431,641 1431,631 1425,639 1417,635 1401,615 1399,617 1395,605 1385,597 1381,587 1373,583 1373,577 1367,569 1369,567 1363,561 1365,559 1363,561 1349,549 1341,535 1335,535 1329,527 1323,527",
        "1125,469 1151,501 1199,541 1203,539 1147,495",
        "689,463 669,527 665,617 681,683 665,571 669,527 687,469 689,477",
        "1561,435 1551,485 1559,499 1581,599 1607,665 1607,681 1617,689 1615,699 1617,689 1601,645 1601,623 1589,607 1591,581 1621,585 1635,609 1635,585 1625,557 1623,563 1617,557 1619,535 1615,533 1621,547 1617,551 1595,519 1599,527 1581,545 1579,533 1563,517 1573,505 1589,505 1583,501 1585,487 1581,493 1575,475 1581,481 1577,469 1563,463 1569,447",
        "655,421 631,457 629,475 615,489 597,557 591,609 603,585 611,589 609,601 633,533 639,533 635,545 641,521 653,511 657,495 679,465 681,455 657,481 627,557 619,561 615,577 605,581 601,559 609,521 629,473 659,423",
        "1523,393 1527,429 1527,419 1533,423",
        "653,391 611,395 617,401"
    ]),
    asukaInk(72.0, 0.0, 3.0, 0, [
        "713,2325 709,2337 725,2365 735,2367",
        "667,2245 689,2301 687,2285 705,2301 701,2305 707,2305 705,2311 717,2321 689,2271 683,2275 685,2263 681,2267",
        "735,2239 761,2331 755,2291",
        "1063,2055 1011,2061 1015,2067 1003,2073 1013,2075",
        "933,2047 959,2063 947,2053 957,2049",
        "901,1995 967,2031 971,2031 967,2025 973,2027 935,2015",
        "1033,1927 1023,1951 1015,1927 1019,1963",
        "311,1887 327,1907 319,1933 333,1913",
        "1155,1889 1149,1891 1151,1885 1079,1909 1093,1911 1117,1903 1111,1901 1115,1897 1121,1901",
        "1235,1827 1227,1835 1225,1831 1229,1827 1203,1859",
        "1391,1791 1383,1787 1381,1795 1357,1793 1363,1793 1363,1799 1299,1799 1345,1803",
        "1213,1759 1219,1771 1245,1789 1247,1785",
        "833,1739 865,1769 877,1793 863,1763",
        "951,1721 917,1731 925,1737 913,1739 941,1735 953,1729 929,1729",
        "179,1703 181,1713 211,1743 207,1745 263,1807 261,1813 269,1815",
        "1013,1687 1005,1689 1011,1683 995,1693 979,1689 983,1691 965,1699 973,1703 985,1691 1005,1695",
        "777,1683 807,1707 871,1735 857,1729 867,1723 847,1719 865,1717 831,1719 839,1713 825,1715 829,1709 815,1711 821,1705 809,1707",
        "1075,1511 1077,1521 1087,1523 1083,1525 1117,1523 1115,1517 1095,1521 1097,1517 1079,1517",
        "59,1499 61,1513 71,1519 65,1521 75,1525 73,1537 77,1531 91,1557",
        "1187,1499 1171,1493 1151,1503 1143,1519 1145,1533 1173,1531 1159,1531 1151,1515 1165,1503",
        "1495,1409 1497,1453 1501,1429 1503,1445 1509,1453 1513,1445 1519,1455 1513,1433 1509,1431 1507,1439",
        "537,1109 535,1121 537,1117 541,1129 563,1141 557,1135 561,1131 551,1129",
        "1701,1099 1747,1133 1787,1191 1783,1193 1789,1195 1789,1207 1795,1203 1789,1201 1793,1197 1753,1139 1721,1109",
        "1023,1093 997,1113 1011,1145 1015,1143 1003,1117",
        "1539,1047 1545,1049 1545,1057 1553,1049 1563,1049 1547,1045 1545,1039",
        "919,1031 903,1065 897,1071 885,1095 883,1105 885,1111 887,1107 885,1095 887,1093 891,1095 895,1081 913,1049 911,1045",
        "1443,1023 1439,1047 1443,1043 1449,1061",
        "847,987 845,989 843,987 845,991 827,1021 833,1011 835,1015 829,1025 839,1007 853,991 847,995 845,993",
        "845,993 847,997 839,1007 837,1003",
        "879,943 849,975 851,977 849,983 857,971 877,953 875,947",
        "665,877 611,935 637,913",
        "621,579 603,647 625,581",
        "1579,149 1541,183 1553,179 1553,171"
    ]),
    asukaInk(167.0, 60.0, 67.0, 0, [
        "1255,1997 1245,2013 1257,2017",
        "775,1805 773,1823 779,1831 781,1815",
        "1709,1585 1699,1615 1689,1615 1677,1657 1681,1663",
        "1103,1457 1093,1457 1089,1479 1105,1469",
        "1771,1447 1763,1469 1749,1479 1741,1495 1743,1511 1733,1531",
        "1327,1061 1297,1083 1283,1085 1283,1093 1269,1101 1271,1133 1277,1103 1273,1099",
        "1335,1013 1321,1031 1329,1029 1331,1021 1335,1017 1337,1019",
        "1453,1005 1459,1023 1463,1009 1475,1009 1465,1003",
        "1381,963 1379,967 1369,969 1359,981 1347,1001 1345,1011 1353,993 1375,967 1383,969"
    ]),
    asukaInk(251.0, 226.0, 215.0, 0, [
        "1127,1029 1139,1039 1137,1033",
        "1091,1009 1119,1027 1123,1025",
        "1317,957 1295,979 1291,975 1261,1005 1289,987",
        "1345,911 1327,935 1331,933 1333,937 1341,925",
        "1095,827 1093,829 1093,851 1111,875 1111,879 1113,873 1109,869 1111,863 1103,849 1105,843 1097,837",
        "1153,747 1163,757 1185,763",
        "1025,707 1051,723 1035,711 1031,711 1029,707",
        "1401,695 1397,699 1401,729 1403,723 1403,697",
        "1429,693 1425,703 1419,697 1415,729 1421,731 1417,719 1431,703",
        "865,739 871,755 873,751 899,769 903,769 905,773 935,775 939,779 935,785 929,785 923,781 917,783 941,791 945,789 951,793 969,793 987,785 999,775 1011,757 1013,741 1011,717 1013,715 1007,705 1011,721 1005,723 995,711 999,725 997,747 993,755 975,771 961,771 949,765 941,757 941,753 947,747 945,745 939,753 935,753 929,747 913,715 915,695 913,693 901,701 887,721 887,727 887,721 905,701 911,697 913,699 911,711 897,725 891,739 897,751 907,761 903,767",
        "995,769 991,777 973,785 951,789 947,785 949,779 977,773 989,767",
        "959,691 961,705 965,711 975,713 983,709 983,703 977,697 965,691",
        "857,685 857,693 861,699 859,705 865,707 867,705",
        "1147,679 1147,685 1173,737 1191,759 1189,747 1181,741 1181,735 1177,731 1179,725 1173,721 1175,715 1169,705 1169,699 1161,691 1155,689",
        "1035,679 1043,699 1063,721 1049,701 1043,697 1041,687",
        "1491,677 1473,693 1471,687 1473,693 1469,697 1467,693 1469,699 1459,715 1459,721 1455,723 1453,737 1447,743 1441,737 1441,723 1437,715 1435,727 1437,725 1439,727 1439,741 1433,747 1423,749 1419,747 1415,753 1411,751 1413,749 1397,761 1395,773 1387,777 1389,783 1383,789 1379,819 1367,847 1343,875 1341,883 1333,893 1331,905 1323,907 1323,913 1315,919 1315,925 1299,939 1295,949 1285,959 1281,957 1275,961 1279,965 1269,967 1261,975 1261,979 1253,981 1249,989 1229,1007 1225,1007 1211,1017 1209,1015 1205,1017 1185,1039 1173,1047 1153,1045 1147,1041 1153,1047 1145,1049 1159,1047 1161,1051 1155,1053 1173,1055 1203,1041 1241,1009 1309,939 1353,881 1375,837 1401,763 1407,761 1415,767 1425,767 1437,761",
        "1157,673 1181,699 1173,687",
        "917,667 901,671 881,687 879,683 877,697 893,679",
        "883,647 897,649 905,657 923,659 923,657 889,645",
        "1127,639 1135,655 1137,651",
        "889,629 893,633 909,635 965,651 951,643 945,635 943,639 933,639 929,635",
        "1373,635 1373,631 1367,625 1353,631 1361,637",
        "1287,625 1281,635 1283,641 1295,651 1307,649 1311,643 1309,633 1305,629",
        "1173,661 1191,699 1201,693 1205,703 1213,705 1215,711 1229,713 1231,717 1265,737 1287,739 1295,737 1319,721 1331,719 1333,711 1339,709 1345,695 1361,677 1375,645 1367,651 1357,673 1347,683 1341,685 1339,677 1345,655 1339,661 1335,657 1329,639 1319,633 1321,637 1321,673 1315,691 1297,711 1283,717 1273,717 1265,713 1253,701 1253,697 1243,689 1233,667 1233,651 1239,641 1223,657 1223,663 1209,689 1203,687 1201,691 1199,689 1203,679 1199,679 1195,671 1201,655 1209,643 1241,613 1223,623 1195,651 1183,669 1177,665 1179,655 1175,655",
        "1305,719 1303,725 1287,731 1263,731 1253,727 1257,719 1281,721 1297,715",
        "1331,705 1331,709 1323,717 1313,715 1325,703",
        "1299,605 1279,599 1255,605 1245,611 1265,605 1285,603 1299,607",
        "1257,593 1275,595 1269,591",
        "1163,633 1167,635 1199,609 1237,585 1217,589 1211,587 1205,589 1197,585 1193,591 1189,589 1187,591 1183,585 1173,593 1165,589 1165,583 1159,577 1159,571 1165,603 1173,625 1169,631 1165,631 1163,625",
        "1293,573 1307,587 1319,605 1331,615 1347,623 1357,617 1329,595 1319,591 1311,579 1313,583 1311,587 1299,577 1303,569 1309,567"
    ]),
    asukaInk(99.0, 29.0, 34.0, 0, [
        "751,2267 757,2297 765,2307 765,2283",
        "1165,2247 1061,2367 1109,2329 1113,2315 1137,2293",
        "1163,2235 1147,2245 1135,2263 1123,2267 1093,2305 1043,2343 1039,2367 1063,2349",
        "933,2169 917,2199 903,2285 891,2297 883,2337 885,2359",
        "435,2149 389,2229 381,2269 383,2357 383,2271 389,2229",
        "1337,2145 1343,2217 1333,2243 1335,2285 1347,2293 1347,2305 1329,2313 1331,2341 1337,2341 1331,2359 1345,2341 1363,2367 1349,2255 1345,2159",
        "361,2125 339,2215 323,2235 301,2237 293,2245 335,2257 339,2253 343,2261 351,2247 349,2239 341,2237 343,2203",
        "441,2115 389,2179 371,2223",
        "1041,2065 1015,2077 997,2073 979,2087 957,2201 915,2349 931,2333 933,2289 957,2233 967,2143 981,2115 981,2099 997,2083 1023,2079",
        "1391,2039 1355,2109 1343,2123 1341,2119 1341,2141 1393,2045",
        "939,2021 953,2033 947,2047 965,2045 971,2033",
        "377,2009 353,2013 353,2021 341,2017 339,2023 351,2023",
        "439,1995 417,1991 383,2007 419,2005",
        "1387,1959 1383,1981 1393,1979 1395,1993 1395,1975 1385,1969",
        "1011,1953 995,2005 973,2023 979,2027 991,2017",
        "1283,1941 1275,1937 1241,1945 1265,1941 1277,1949",
        "1183,1889 1171,1885 1145,1895",
        "1159,1851 1171,1863 1187,1863 1199,1853 1193,1859",
        "1137,1845 1151,1859 1149,1877 1139,1887 1159,1879 1159,1867",
        "1225,1841 1185,1881 1189,1885",
        "1333,1845 1305,1839 1237,1863 1219,1891 1217,1927 1225,1931 1221,1929 1227,1893 1249,1865 1289,1847 1335,1849",
        "917,1835 947,1849 991,1899 1003,1903 937,1837",
        "957,1823 955,1843 1003,1889 1001,1879 975,1863 963,1843 973,1823 999,1809",
        "1293,1799 1261,1803 1231,1835 1257,1817 1269,1801",
        "1389,1795 1349,1805 1373,1801 1375,1815 1361,1837 1341,1843 1341,1859 1343,1853 1349,1859 1363,1849 1387,1813",
        "921,1791 939,1811 997,1801 951,1807 927,1799",
        "1229,1781 1239,1791 1227,1825 1247,1799",
        "791,1747 781,1767 793,1747 813,1747 833,1753 859,1773 869,1819 865,1841 851,1855 825,1853 831,1861 847,1865 869,1847 875,1795 871,1783 831,1743",
        "925,1741 907,1741 905,1753 911,1765 909,1759",
        "839,1737 865,1761 879,1785 881,1777 869,1769 875,1759 885,1765 887,1761 897,1781 911,1793 895,1751 881,1739 865,1735 871,1739 869,1751 863,1753 851,1747 851,1739",
        "1173,1707 1209,1737 1199,1719",
        "757,1667 753,1681 769,1797 773,1785 761,1693 775,1687 811,1711 767,1679 763,1685",
        "1629,1667 1671,1671 1657,1665",
        "1569,1625 1563,1863 1567,1873 1579,1873 1581,1865 1577,1869 1565,1865",
        "69,1435 65,1493 73,1501 69,1505 65,1501 67,1507 79,1507 135,1543 91,1511 77,1493",
        "1541,1415 1535,1433 1519,1443 1521,1457 1533,1443",
        "781,1323 771,1345 779,1353",
        "755,1249 741,1341 745,1357 755,1353 753,1365 771,1315 761,1329 753,1317",
        "1017,1143 1029,1159 1107,1213 1143,1287 1147,1267 1111,1211 1031,1159",
        "1141,1109 1153,1129 1173,1143 1189,1141 1205,1117 1205,1109 1203,1121 1187,1139 1167,1139",
        "1015,1109 1033,1107 1077,1133 1091,1131 1067,1123 1027,1097",
        "1073,1059 1077,1079 1087,1089 1097,1117 1097,1101 1087,1085 1093,1073 1137,1097 1139,1105 1137,1091 1133,1095 1121,1079",
        "1309,1033 1227,1081 1207,1099 1209,1109 1231,1081 1297,1045",
        "839,987 837,999 831,1003 829,1011 823,1015 819,1029 841,991",
        "983,983 959,1005 947,1027 949,1029 941,1033 921,1073 923,1083 953,1113 977,1129 979,1133 985,1133 991,1141 993,1139 1003,1141 1005,1137 1001,1133 1003,1131 999,1123 995,1129 977,1127 957,1109 951,1109 941,1097 933,1093 933,1087 927,1075 929,1065 937,1057 939,1047 947,1039 949,1027 955,1025 957,1015 981,993 997,989 1007,997 1009,995 1011,997 1013,1017 1019,1027 1019,1033 1023,1035 1019,1037 1019,1049 1015,1053 1019,1083 1009,1103 1007,1101 1003,1109 1023,1091 1025,1085 1021,1077 1019,1051 1025,1039 1025,1033 1011,1005 1011,995 1001,985",
        "973,991 977,989 979,993 975,995",
        "943,981 939,989 931,995 925,1007 925,1015 917,1023 917,1029",
        "947,947 949,957 955,965 949,969 949,973 955,967 957,959 955,953",
        "923,931 919,935 911,933 877,963 849,997 821,1045 829,1039 841,1009 883,965 885,957 899,949 913,935 929,937",
        "781,915 787,919 819,923 823,927 829,925 849,931 859,931 871,941 865,951 875,943 875,939 863,929 851,929 841,925 817,923",
        "593,611 589,615 593,641 595,629 601,645 603,623",
        "635,217 635,241 645,239 647,227"
    ]),
    asukaInk(124.0, 84.0, 79.0, 0, [
        "539,1099 541,1111 561,1127 587,1125 559,1125 543,1111",
        "811,813 821,827 819,821",
        "1013,667 1013,673 1023,683",
        "965,661 969,667 975,667 979,671 977,667 973,665 971,667",
        "1505,657 1509,677 1509,657",
        "1197,645 1191,647 1193,649",
        "853,641 859,663 853,643 855,641 863,643 865,671 863,673 861,669 863,673 865,671 867,673 865,677 867,679 863,655 865,645 863,641",
        "1155,639 1151,643 1155,645 1149,649 1157,643",
        "1247,593 1215,615 1227,607 1249,599 1245,597",
        "1285,577 1287,583 1283,585 1287,585 1297,593"
    ]),
    asukaInk(188.0, 96.0, 60.0, 0, [
        "431,1547 417,1583 409,1571 409,1611 411,1605 417,1621",
        "493,1381 477,1381 461,1393 471,1385 483,1387 481,1411 497,1385 493,1389",
        "611,903 527,963 569,939",
        "643,861 637,859 617,883 617,897",
        "707,833 699,839 695,835 693,849 651,907 665,911 681,903 667,905 665,893 693,851 695,839 703,855 707,853",
        "1525,749 1531,775 1543,773",
        "1645,687 1645,701 1647,697 1653,705 1653,725 1685,789 1685,777 1677,773 1685,765 1707,781",
        "1589,679 1601,719 1627,769",
        "773,649 773,657 781,679 783,675 785,677 783,683 789,681 793,685 795,655 791,667 785,671",
        "1539,635 1547,655 1545,661 1541,657 1541,681 1543,677 1557,721 1587,777 1549,687 1551,665",
        "1563,623 1555,633 1575,639 1569,641 1583,663",
        "701,587 705,611 707,605 715,611 717,591 713,595",
        "807,583 803,595 803,607 799,615 797,641",
        "1077,569 1079,581 1085,587 1083,589 1091,607 1103,651 1099,653 1093,649 1087,649 1083,641 1075,637 1073,631 1055,619 1077,641 1107,663 1101,657 1109,651 1101,629 1097,625 1097,619 1089,603 1085,587 1079,577 1081,571",
        "1389,551 1397,563 1395,555",
        "815,551 807,579 811,575",
        "967,521 993,557 1011,577 1011,573 995,559 987,549 981,535",
        "931,529 971,603 969,601 971,595 977,603 979,601 977,587 971,581 963,565 965,563 955,545 949,521 951,545 959,557 951,563 945,547",
        "965,591 967,589 971,595 969,597",
        "1397,501 1399,517 1403,519 1403,529 1409,543 1409,555 1413,561 1409,571 1401,565 1401,569 1411,585 1417,579 1411,557 1411,539 1409,541 1407,539 1409,533",
        "767,493 761,535 765,615",
        "1461,481 1487,547 1481,565 1465,557 1485,591 1493,585 1489,553",
        "879,477 873,507 873,525 869,531 863,585 857,593 851,591 851,585 847,581 843,567 841,549 843,525 839,489 839,519 841,521 841,565 839,567 841,573 845,575 845,581 853,599 857,601 863,593 863,577 867,569 871,531 879,497",
        "1203,467 1205,479 1215,491 1219,505 1223,507 1221,509 1239,523 1237,525 1249,539 1247,549 1259,557 1263,555 1265,559 1265,555 1259,557 1255,553 1257,551 1255,543 1245,533 1241,523 1229,513 1217,493 1219,491 1203,473",
        "1227,433 1247,459 1253,481 1241,479 1211,457 1259,497 1285,509 1283,505 1289,505",
        "1077,407 1079,419 1085,427 1083,429 1087,447 1105,481 1113,513 1119,525 1119,541 1123,555 1119,563 1115,561 1117,557 1113,555 1099,531 1097,535 1125,585 1125,579 1129,575 1119,535 1121,523 1113,511 1111,495 1091,453 1089,445 1091,439 1081,409",
        "1461,369 1487,405 1493,425 1485,429 1477,423 1505,455 1505,439 1487,401",
        "1387,363 1399,389 1455,463",
        "649,363 633,361 601,383 649,369",
        "1671,327 1713,371 1713,357 1703,337 1701,347",
        "725,317 721,349 695,381 679,421 707,395 703,389 711,365 725,345",
        "1345,221 1353,231 1405,261 1423,265 1449,285 1473,311 1483,333 1475,333 1503,349 1497,333 1457,289",
        "1443,203 1425,239 1429,253 1439,259 1457,247 1453,243 1445,253 1437,253 1429,243",
        "1673,201 1705,227 1703,233 1679,233 1723,241 1715,225",
        "859,231 855,213 843,203 793,203 757,217 819,207 843,213",
        "1417,195 1387,215 1393,213 1391,221 1401,229 1417,219 1417,203 1407,203",
        "1263,145 1327,185 1347,205 1341,211 1353,211 1313,171",
        "875,143 855,167 839,175 819,175 813,169 825,145 803,177 855,171",
        "1579,137 1553,155 1545,149 1557,133 1537,151 1531,169 1527,159 1527,173 1543,171",
        "1621,111 1601,111 1571,125 1585,119 1587,135 1583,135",
        "989,77 971,87 907,77 859,107 829,137 869,101 907,81 919,79 923,89 895,117 927,87 985,91",
        "1055,85 1059,97 1087,99 1073,99 1063,89 1073,71",
        "997,63 969,61 921,73 951,65 967,67 971,61 985,61 993,71",
        "1065,49 1037,63 1043,69 1037,73 1061,63 1057,61"
    ]),
    asukaInk(107.0, 51.0, 47.0, 0, [
        "957,2119 947,2173 957,2147",
        "1353,1857 1349,1861 1343,1855 1343,1869 1321,1903 1281,1935 1299,1927 1323,1903",
        "127,1819 141,1847 167,1875 141,1819 139,1835",
        "1409,1793 1339,1905 1391,1835 1397,1851 1389,1887 1393,1885",
        "1735,1679 1691,1721 1711,1711 1719,1701 1715,1699",
        "1745,1645 1713,1685 1735,1665",
        "721,1465 707,1505 709,1561 709,1509",
        "683,1275 535,1349 521,1351 525,1353 517,1361 527,1351 545,1349 623,1305 649,1301",
        "697,1267 691,1281 703,1283 727,1325 729,1375 731,1319",
        "969,967 963,971 961,977 949,991 941,1009 937,1011 937,1015 925,1031 897,1087 885,1123 897,1091 943,1007 943,1003 951,995 951,991",
        "845,913 847,917 881,921 885,919 899,921 901,919 921,919 913,909 905,917 857,915 855,899",
        "845,893 841,901 833,907 811,905 809,903 811,897 797,907 809,907 817,911 833,913 839,907",
        "1513,885 1529,927 1529,913",
        "1381,879 1389,899 1391,917 1389,937 1395,949 1393,903",
        "843,833 839,859 847,851 853,861 853,869 859,845",
        "793,809 793,821 795,819 797,825 803,825 811,831 797,813 799,817 797,819 793,817 795,809",
        "769,781 769,785 777,793 783,805 787,805",
        "1411,779 1407,781 1403,791 1399,817 1403,807 1407,803 1409,805",
        "723,775 739,801 733,775 731,779",
        "761,743 761,749 785,787 811,815 809,813 813,811 817,817 811,791 809,763 807,761 809,765 807,797 803,799 787,783 771,757 765,755 765,749 763,751 761,749",
        "741,729 747,789 751,761 767,775",
        "1139,691 1143,709 1151,723 1149,725 1143,723 1145,725 1143,729 1133,723 1159,739 1163,739",
        "1499,687 1483,713 1501,705",
        "815,685 815,689 811,691 811,709 807,725 809,731",
        "985,675 1007,683 1017,691 1013,685 1009,685 999,677 995,679 991,673",
        "1123,653 1123,661 1125,659 1127,661 1127,667 1131,671 1129,675 1135,685",
        "1169,649 1159,653 1161,655 1157,659 1155,653 1155,657 1165,667 1159,657 1163,651",
        "1435,625 1435,649 1419,649 1441,693",
        "827,621 823,621 819,653",
        "1259,599 1245,601 1231,609 1225,607 1245,593 1197,623 1189,635 1209,619 1227,611 1229,613 1219,621 1239,607",
        "1227,609 1219,615 1215,613 1223,607",
        "831,593 827,601 829,609 825,617 827,617",
        "1329,553 1339,563 1337,561 1339,559",
        "1521,549 1519,581 1529,565",
        "1489,515 1509,563 1513,537 1495,515 1497,523",
        "715,289 693,359 711,339 707,325"
    ]),
    asukaInk(11.0, 30.0, 6.0, 0, [
        "1013,1265 1057,1289 1069,1313 1073,1309 1061,1291"
    ]),
    asukaInk(47.0, 85.0, 127.0, 0, [
        "1373,895 1363,893 1355,927 1337,955 1335,967 1315,993 1295,1013 1299,1017 1297,1023 1323,997 1323,993 1333,979 1331,975 1351,945 1359,925 1365,919 1371,925 1367,939 1369,941 1369,935 1373,933 1375,917",
        "1297,1015 1299,1013 1303,1015 1301,1017",
        "933,691 927,707 929,723 939,743 941,737 949,737 953,743 959,743 957,735 965,733 967,743 973,745 975,751 979,751 981,747 983,753 971,763 961,761 973,763 981,757 987,747 989,727 985,713 979,717 973,717 977,719 965,733 959,733 947,723 943,713 947,689 945,687 939,691",
        "949,733 953,731 957,735 951,737",
        "973,725 975,723 977,727 975,729",
        "1265,633 1255,639 1249,651 1249,669 1257,685 1261,677 1269,677 1271,683 1273,681 1285,683 1293,679 1299,661 1303,663 1303,669 1307,671 1307,683 1303,691 1285,705 1269,703 1267,693 1265,693 1267,701 1273,705 1291,703 1301,695 1307,685 1307,667 1301,655 1297,655 1289,673 1279,681 1265,669 1263,661 1263,645 1267,635"
    ]),
    asukaInk(189.0, 174.0, 179.0, 0, [
        "1049,999 1145,1051 1163,1057 1171,1057 1155,1055 1153,1053 1159,1051 1155,1049 1145,1051 1143,1049 1149,1047 1147,1045 1137,1047 1135,1045 1141,1043 1135,1041 1125,1033 1115,1031 1111,1025 1093,1015 1091,1017 1085,1013 1079,1015 1077,1013 1079,1011 1075,1009 1071,1011 1069,1009 1071,1007 1065,1003 1055,1003 1053,1001 1057,999",
        "1113,1033 1115,1031 1119,1033 1117,1035",
        "1105,1029 1107,1027 1113,1029 1111,1031",
        "1091,1021 1093,1019 1097,1021 1095,1023",
        "1061,1005 1063,1003 1067,1005 1065,1007",
        "1339,931 1333,939 1331,935 1327,937 1325,935 1305,959 1253,1011 1263,1005 1261,1003 1291,973 1295,977 1309,963 1311,967 1291,987 1311,967",
        "1305,957 1307,955 1309,959 1307,961",
        "1311,951 1313,955 1309,957 1307,955",
        "1319,951 1321,949 1323,953 1321,955",
        "917,777 929,783 935,783 937,779 933,777 935,781 929,783 925,779 927,777",
        "911,699 891,719 889,717 891,713 885,721 885,733 891,743 889,739 893,729 909,711",
        "907,705 909,709 889,733 885,727 885,721 887,719 889,725 897,713",
        "915,665 921,667 927,665",
        "933,663 947,667 947,665",
        "1229,649 1201,677 1197,675 1197,671 1197,675 1203,677 1209,687 1221,663 1221,657",
        "1209,669 1211,671 1205,677 1203,675",
        "1323,633 1331,639 1337,657 1345,659 1345,665 1343,655 1345,653 1347,655 1343,647 1337,645",
        "1335,643 1341,649 1339,655 1333,647",
        "1243,609 1231,617 1235,615 1237,617 1235,619 1243,613",
        "1237,613 1239,611 1243,613 1241,615",
        "1273,597 1273,599 1279,597 1285,599 1275,593 1277,595"
    ]),
    asukaInk(103.0, 31.0, 17.0, 0, [
        "1813,1457 1797,1475 1801,1487 1813,1477",
        "583,1373 573,1373 557,1351 533,1355 541,1355 543,1361 527,1369 521,1365 511,1375 511,1369 497,1391 499,1395 507,1385 553,1401 553,1411 561,1409 571,1381",
        "1713,1093 1693,1077 1689,1083 1699,1091 1667,1081 1705,1097 1701,1089",
        "881,877 877,885 881,889 877,893 875,891 877,901 885,905 883,903 885,895 891,893 893,897 889,903 899,903 893,883 891,885 889,881",
        "1403,857 1399,857 1395,865 1393,879 1397,875 1403,877 1407,873 1407,869 1399,863",
        "1395,843 1401,839 1407,841 1411,837 1399,835",
        "1669,829 1703,889 1707,885 1717,895 1725,885 1717,859 1687,829 1679,847",
        "693,807 635,897 637,903 591,939 603,939 647,893",
        "719,803 719,829 737,847 749,839",
        "1513,715 1511,725 1507,717 1487,733 1481,769 1491,779 1499,835 1517,857 1515,869 1543,921 1537,923 1565,971 1585,991 1547,925 1545,903 1531,875 1505,741 1511,735",
        "1641,653 1679,709 1667,673 1649,653",
        "1113,645 1117,661 1125,675",
        "1605,629 1603,645 1645,757 1625,673",
        "819,619 815,623 817,635 813,639 817,637",
        "1517,617 1519,659 1521,649 1529,677 1533,667 1531,659 1527,667 1529,653 1527,643 1523,653 1525,637 1523,625 1519,637 1521,617",
        "611,525 603,559 605,567 613,569 629,541",
        "691,443 685,451 683,443 669,455 661,475",
        "1571,431 1565,435 1571,447 1565,463 1579,469 1577,483 1581,491 1587,487 1595,511 1573,507 1565,517 1581,533 1581,543 1601,523 1615,547 1611,527 1611,539 1603,529 1601,517 1607,519",
        "665,413 641,467 669,417",
        "633,391 625,387 599,397 547,437 561,435 613,401 611,393",
        "1531,311 1533,337 1539,347 1545,343 1545,351",
        "731,249 715,319 717,331",
        "1031,57 1025,63 1011,61 999,73 993,93 999,103 1015,93 999,91 1005,83 999,83 1001,71 1011,67 1007,79"
    ]),
    asukaInk(68.0, 65.0, 66.0, 0, [
        "1467,2319 1459,2367 1467,2367 1479,2323 1469,2351 1463,2343",
        "1309,1885 1297,1885 1267,1901 1263,1917 1299,1903",
        "1325,1869 1311,1861 1275,1869 1241,1895 1239,1907 1243,1911 1267,1887 1313,1865 1323,1873",
        "801,1781 805,1811 827,1835 811,1817 805,1791 813,1793 817,1809 815,1797 821,1799",
        "799,1759 803,1765 797,1767 811,1773 833,1797 843,1835 849,1837 855,1817 847,1797 825,1769"
    ]),
    asukaInk(69.0, 30.0, 40.0, 0, [
        "249,1621 313,1713 351,1747 309,1707",
        "1029,1015 1041,1045 1075,1081 1045,1045 1057,1041 1059,1045 1065,1045 1091,1061 1099,1063 1045,1031"
    ]),
    asukaInk(60.0, 117.0, 67.0, 0, [
        "1339,1211 1311,1217 1295,1229 1281,1231 1275,1227 1257,1233 1239,1247 1223,1269 1247,1249 1307,1225 1335,1225 1309,1219",
        "1443,1177 1417,1185 1439,1181 1455,1187 1455,1257 1443,1267 1453,1261 1457,1245 1455,1179",
        "887,1167 893,1159 1039,1199 979,1183 981,1175 963,1171 957,1163 941,1159 907,1163 905,1159 913,1153 905,1159 891,1159"
    ]),
    asukaInk(210.0, 144.0, 133.0, 0, [
        "1733,1341 1725,1331 1703,1337 1707,1345 1717,1343 1709,1341 1713,1337",
        "929,893 927,899 929,897 933,901 931,905 933,901 937,905 935,909 943,915 945,921 949,921 953,929 961,927 947,915 949,913 933,901",
        "839,805 841,811 851,821 847,823 837,813 849,825 851,821 855,825 853,827 855,825 863,829",
        "839,655 835,659 835,673 831,683 831,713 833,715 831,721 835,727 835,735 841,749 859,775 887,833 901,847 899,841 895,839 897,837 895,831 893,833 891,831 893,827 891,823 889,825 887,823 889,817 887,813 885,817 883,815 885,807 867,769 861,741 849,731 851,729 847,721 851,707 849,679 845,675 845,665",
        "1023,649 1035,667 1059,691 1065,693 1083,715 1081,713 1087,711 1093,717 1091,721 1089,719 1091,721 1093,719 1095,723 1099,719 1105,721 1103,717 1075,699",
        "1457,643 1447,645 1451,687 1461,677 1463,681 1469,667 1463,645 1461,651",
        "1321,577 1355,609 1365,609 1373,615 1381,639 1381,649 1399,679 1401,651 1397,641 1399,639 1401,641 1395,639 1395,631 1383,615 1375,611 1377,607 1371,601 1377,607 1373,609 1353,587 1341,579",
        "1275,537 1287,557 1293,561 1297,559 1293,557 1295,555 1301,557 1293,545 1287,545 1281,537 1279,537 1283,539 1277,541",
        "893,513 891,523 893,535 891,537 889,533 883,561 885,583 883,585 881,583 881,569 879,589 883,591 881,593 883,613 885,615 889,611 897,567 903,565 917,593 925,599 923,601 939,621 939,617 929,605 929,599 931,597 933,599 927,587 927,577 925,579 923,577 925,571 923,567 921,571 919,569 921,563 919,559 917,563 915,561 917,553 915,549 913,553 911,551 913,543 911,537 909,543 905,535 909,533 903,515 901,521 899,513 895,523",
        "887,549 889,551 887,559 885,557",
        "1133,503 1137,519 1139,509 1147,515 1139,523 1141,529 1141,523 1143,521 1145,523 1145,533 1141,535 1149,533 1183,557 1197,561 1199,565 1211,569"
    ]),
    asukaInk(232.0, 180.0, 172.0, 0, [
        "1079,807 1079,821 1065,849 1063,863 1087,881 1099,883 1103,881 1097,881 1095,879 1097,877 1091,875 1077,859 1077,853 1077,861 1093,877 1091,879 1077,875 1063,861 1067,845 1079,825 1081,833 1079,809 1083,807",
        "907,775 915,781 921,779",
        "1127,731 1139,739 1175,775 1171,777 1153,765 1173,779 1179,779 1149,747 1153,745 1145,745 1143,739 1141,741",
        "1013,711 1025,721 1057,735 1057,731 1051,727 1053,723 1051,725 1047,723 1055,731 1049,733 1019,717",
        "1013,701 1031,713 1029,711 1033,709 1029,711 1023,707 1027,705 1017,699",
        "853,683 857,707 859,701",
        "1147,665 1167,689 1165,691 1143,671 1145,681 1149,677 1155,685 1181,705 1189,701 1189,699 1187,701 1177,699 1155,673 1157,671 1161,675 1157,671 1155,673",
        "1379,649 1379,655 1403,695 1405,651 1405,687 1403,689 1391,675",
        "883,645 877,645 881,651 877,687 879,681 881,685 893,673 899,671 895,673 887,671 895,665 889,669 883,667 885,655 881,647",
        "1011,631 1025,665 1027,663 1029,665 1027,669 1029,673 1031,669 1039,679 1039,683 1047,685 1083,719 1117,745 1149,763 1123,749 1099,729 1093,727 1045,683 1025,661 1019,647 1015,645 1017,639",
        "891,613 889,625 883,629 875,627 877,631 887,631 883,629 889,625",
        "933,619 953,641 957,641 969,651 973,649 981,659 971,647 969,649 967,647 969,643 955,629 957,627 953,625 945,611 955,631 961,637 959,641 951,637",
        "1165,607 1169,617 1169,627 1167,629 1161,617 1159,619 1161,629 1163,623 1165,629 1171,627",
        "1297,569 1303,567 1305,573 1301,575 1307,583 1309,573 1319,585 1357,615 1335,599 1313,575 1313,569 1317,565 1329,567 1315,563 1309,565 1311,567 1309,569 1303,567",
        "1149,537 1149,547 1151,539 1155,545 1159,545 1219,581 1239,585 1235,575 1233,577 1229,571 1209,559 1205,559 1233,579 1223,581 1163,549",
        "1471,11 1447,11 1427,25 1451,25"
    ]),
    asukaInk(102.0, 72.0, 65.0, 0, [
        "1339,1871 1321,1903 1297,1927 1323,1903",
        "1409,1793 1397,1815 1403,1829",
        "697,1267 693,1273 713,1287",
        "1155,723 1157,729 1155,731 1159,733 1153,735 1163,739",
        "985,675 991,675 993,679 1005,683 999,677 995,679 991,673",
        "1259,599 1245,601 1231,609 1225,607 1245,593 1197,623 1189,635 1209,619 1227,611 1229,613 1219,621 1239,607",
        "1227,609 1219,615 1215,613 1223,607",
        "1329,553 1339,563 1337,561 1339,559"
    ]),
    asukaInk(195.0, 95.0, 35.0, 0, [
        "1805,947 1809,965 1835,979 1867,1021 1891,1023 1881,997 1867,1009 1855,999 1867,995 1851,991 1853,979 1867,987 1863,969 1853,973 1847,963 1837,971 1827,963 1831,957",
        "1635,923 1671,959 1747,1019 1711,963 1717,983 1705,969 1681,967 1655,941 1659,935 1651,925 1655,939",
        "1585,737 1609,809 1621,821 1625,819 1619,797 1631,799 1629,791 1605,765 1601,745",
        "1567,699 1585,727 1587,709 1577,711",
        "857,549 853,549 855,561 859,557",
        "1047,485 1037,485 1037,491 1029,493 1027,501 1021,497 1019,505 1011,505 1015,507 1013,509 1015,517 1011,519 1009,525 1001,523 1009,525 999,527 995,535 997,539 1003,541 1005,547 1009,543 1013,545 1015,563 1019,561 1015,559 1017,555 1027,557 1021,573 1031,583 1043,581 1041,577 1037,579 1033,577 1041,567 1047,573 1059,575 1053,569 1055,565 1053,563 1059,559 1057,549 1061,545 1059,541 1063,535 1065,537 1069,529 1069,523 1067,525 1065,523 1065,517 1055,511 1057,507 1055,501 1051,499 1055,493",
        "1151,459 1163,471 1183,475 1183,469",
        "743,431 739,467 725,485 735,495",
        "1293,425 1295,435 1289,437 1307,443 1307,429",
        "1589,401 1593,423 1607,427 1603,409",
        "1341,371 1341,379 1349,381 1345,403 1355,403 1383,423 1387,419 1383,397 1367,377 1357,381 1355,373 1345,377",
        "855,329 823,339 821,355 843,335 853,333 821,445 813,447 813,429 825,373 749,473 755,473 755,465 761,467 775,445 775,465 777,459 783,467 779,485 783,515 801,507 817,511 815,479 825,447 859,435 855,409 845,407 851,401 847,381 863,359 865,363 861,349 869,339 867,335 859,339",
        "805,307 781,355 761,425 813,363 793,373 781,363 789,337 809,329",
        "1131,295 1181,387 1187,385 1177,381 1181,377 1177,369 1191,359 1189,379 1199,383 1203,375 1225,403 1247,413 1255,397 1265,395 1255,353 1275,341 1285,345 1189,305",
        "1193,229 1261,283 1313,345 1311,329 1301,329 1303,319 1295,311 1291,315 1291,307 1287,311 1255,277 1261,269 1257,255 1267,253 1281,263 1285,259 1299,263 1291,259 1299,257 1239,237",
        "1229,255 1239,253 1247,265 1241,267",
        "1531,227 1527,243 1535,253 1535,275 1545,295 1547,273 1563,257 1557,257 1549,269 1547,257 1555,249 1545,257 1547,233 1539,247",
        "975,233 961,225 951,233 945,229 945,239 963,243 975,239",
        "1259,307 1173,221 1183,231 1173,237 1179,241 1175,245 1165,241 1169,247 1163,253 1149,249 1139,261 1099,265 1099,257 1111,249 1087,245 1093,255 1085,253 1075,265 1069,261 1055,267 1045,261 1039,273 1025,277 1017,263 1015,273 995,273 999,283 993,291 987,287 993,285 987,269 941,261 927,241 913,245 909,259 899,263 903,265 897,271 885,269 885,279 899,293 889,299 893,297 895,305 901,299 921,399 923,393 947,399 967,423 959,407 957,411 953,407 957,403 923,337 903,273 911,273 969,385 959,321 969,325 985,401 1005,457 1007,447 1001,447 1003,435 997,431 1007,427 1017,391 1025,387 1029,391 1023,393 1039,397 1003,301 1001,271 1025,299 1059,325 1069,343 1065,353 1025,311 1049,405 1049,399 1059,395 1057,381 1085,347 1113,367 1119,363 1131,373 1149,369 1165,381 1051,273 1053,267 1083,283 1125,317 1103,263",
        "989,299 999,305 995,313 981,309",
        "973,287 981,289 977,301 971,297",
        "1039,275 1035,289 1023,281",
        "1565,215 1553,233 1557,237 1553,243 1559,243 1571,223 1563,223",
        "1289,205 1325,227 1317,221 1325,219 1319,213",
        "1241,203 1281,227 1307,253 1303,261 1309,261 1309,253 1317,247 1331,247 1331,237 1317,231 1323,235 1317,241 1309,235 1313,229 1283,213",
        "1167,215 1211,219 1265,233 1207,189 1211,199 1205,195 1201,205 1195,201",
        "1093,185 1089,195 1103,199 1103,189",
        "1201,177 1271,187 1317,203 1303,181 1281,169 1281,177 1243,183 1251,165 1225,161 1233,165 1233,175 1243,167 1243,177 1217,179 1221,173",
        "949,203 957,205 957,215 975,219 981,231 987,225 1005,227 1007,217 1015,227 1023,205 1011,193 1019,191 1015,185 1021,179 1035,179 1043,191 1055,195 1047,191 1051,185 1045,189 1035,179 1045,159 1069,163 1083,159 1093,165 1085,175 1089,171 1095,175 1101,159 1127,159 1129,167 1139,167 1151,159 1147,141 1153,135 1157,139 1167,135 1167,129 1093,127 1079,133 1083,139 1071,141 1073,147 1065,147 1063,139 1033,137 1031,131 947,121 945,165 949,175 961,177 957,185 961,189 949,197",
        "1273,101 1283,109 1279,121 1291,133 1313,139 1351,167 1353,163 1367,167 1371,153 1379,151 1373,135 1301,99",
        "1079,53 1095,57 1087,63 1085,79 1109,91 1133,85 1179,85 1185,75 1197,71 1235,81 1239,75 1223,71 1239,55 1243,57 1171,39 1105,41"
    ]),
]

// The irises, sclera, lashes and both reflections use colours sampled from the eyes themselves.
// At native 4.3-inch size several pigments share a display pixel. The second
// swatch is matched to the original 200-pixel portrait after that coverage is applied.
private struct AsukaEyeInk {
    let color: DashColor
    let compactColor: DashColor
    let path: DashPath
}

private func asukaEyeInk(_ color: DashColor, _ compactColor: DashColor, _ outlines: [String]) -> AsukaEyeInk {
    return AsukaEyeInk(color: color, compactColor: compactColor, path: asukaOutlines(0, outlines)[0])
}

private let asukaEyes = [
    asukaEyeInk(rgba(123.0, 127.0, 137.0), rgba(120.0, 128.0, 157.0), [
        "872,698 872,702 864,710 864,734 882,752 886,752 898,764 902,764 906,760 916,770 916,772 912,774 914,780 922,780 926,784 934,784 936,778 938,776 942,780 946,776 948,778 950,788 962,788 966,784 978,784 986,776 990,776 996,770 996,762 1000,758 1000,754 1004,750 1004,730 1012,722 1012,718 1008,714 1010,712 1014,712 1018,716 1024,714 1020,710 1020,706 1006,692 1002,692 986,676 982,676 978,672 974,672 970,668 966,668 962,664 954,664 950,660 930,660 926,664 918,664 910,672 906,672 902,676 898,676 894,680 890,680",
        "916,772 918,772 920,774 918,776",
        "1242,604 1234,612 1230,612 1216,626 1216,630 1204,642 1204,646 1200,650 1204,654 1200,658 1200,666 1196,670 1196,674 1204,682 1204,690 1218,704 1222,704 1224,706 1226,712 1234,712 1238,716 1242,716 1246,720 1250,720 1252,722 1254,728 1266,728 1270,732 1282,732 1286,728 1298,728 1314,712 1318,716 1322,716 1332,706 1332,694 1342,684 1346,684 1356,674 1356,670 1360,666 1360,662 1368,654 1368,642 1346,620 1342,620 1338,616 1334,616 1330,612 1322,612 1318,608 1306,608 1302,604 1278,604 1274,600 1254,600 1250,604"
    ]),
    asukaEyeInk(rgba(254.0, 253.0, 255.0), rgba(255.0, 255.0, 255.0), [
        "948,784 950,788 964,786 952,788",
        "980,780 972,784 978,784",
        "892,758 898,764 900,764",
        "880,748 882,752 884,752",
        "1268,730 1270,732 1284,730",
        "1300,726 1294,728 1298,728",
        "1006,704 1006,708 1008,712 1014,712 1008,704",
        "886,722 886,734 888,724 894,716 906,702 908,704 908,710 896,726 890,736 890,740 904,760 906,760 916,770 916,772 912,774 912,778 922,780 926,784 930,784 922,778 930,774 936,778 938,776 942,780 946,776 948,780 966,774 974,774 992,768 994,770 990,776 996,770 996,762 1000,758 1000,754 1004,750 1004,730 1012,722 1012,718 1010,716 1010,720 1008,722 1004,722 994,710 998,724 996,746 990,758 976,770 960,770 942,758 942,754 948,748 948,744 946,742 942,744 942,748 938,752 932,748 924,738 916,720 914,710 916,696 914,692 910,694 898,704",
        "916,772 918,772 920,774 918,776",
        "958,690 962,710 972,714 982,712 984,708 984,702 978,698 964,690",
        "988,684 998,694 1004,698 1006,696 1016,704 1008,694 1004,694 992,686",
        "1266,682 1262,680 1260,684 1256,692 1258,694 1268,688",
        "894,680 890,680 876,694 876,698 878,698 882,690",
        "900,676 898,676 896,680",
        "1356,672 1344,684 1346,684 1356,674",
        "912,670 916,668 924,666 916,666",
        "1368,650 1362,660 1368,654",
        "1346,652 1342,646 1338,646 1324,634 1318,632 1322,640 1322,658 1316,684 1310,698 1304,704 1292,712 1282,716 1274,716 1266,712 1254,702 1254,698 1250,696 1244,688 1234,668 1234,650 1238,644 1238,640 1218,660 1220,662 1220,666 1216,676 1212,680 1208,678 1210,670 1216,664 1216,662 1214,662 1214,664 1200,678 1204,682 1204,690 1218,704 1222,704 1224,706 1226,712 1234,712 1238,716 1242,716 1246,720 1250,720 1252,722 1254,728 1256,728 1254,722 1258,720 1264,722 1276,722 1302,716 1304,718 1302,724 1314,712 1326,704 1328,704 1330,708 1332,706 1332,694 1340,684 1338,682 1342,674 1346,660",
        "1336,646 1340,648 1342,654 1340,656 1336,652",
        "1352,630 1352,632 1364,638 1356,630",
        "1284,626 1282,630 1282,642 1294,652 1300,652 1306,650 1310,646 1312,640 1310,634 1306,630 1298,626",
        "1326,612 1344,622 1348,622 1346,620 1342,620 1338,616 1334,616 1330,612",
        "1302,606 1278,604 1274,600 1256,604 1250,608 1244,608 1218,626 1216,630 1204,642 1204,646 1200,650 1204,652 1208,646 1232,620 1244,612 1260,606 1290,604 1294,606"
    ]),
    asukaEyeInk(rgba(0.0, 0.0, 30.0), rgba(0.0, 0.0, 0.0), [
        "986,774 982,774 974,778 966,778 960,780 954,780 952,782 954,784 970,782 974,780 980,778",
        "1300,720 1298,720 1282,724 1262,726 1268,728 1284,728 1298,724",
        "1326,708 1320,710 1320,712 1326,710",
        "864,710 864,714 868,718 870,720 868,724 864,726 864,732 898,760 900,758 896,754 884,738 882,730 882,726 888,712 904,694 914,688 920,692 918,698 918,716 926,736 932,746 938,748 938,742 934,736 934,734 928,720 930,702 932,702 934,704 940,704 944,696 946,702 942,704 942,708 946,722 956,730 966,732 974,720 978,718 982,722 982,718 976,718 966,716 962,714 956,704 954,690 958,686 964,686 970,690 974,690 990,706 988,712 988,722 990,732 988,750 974,764 964,764 956,760 950,752 946,754 946,758 952,762 962,766 968,768 976,766 990,754 994,744 994,724 990,714 990,708 994,706 1006,718 1008,718 1000,698 984,686 978,684 968,678 962,676 946,670 938,668 922,670 902,678 886,692 878,702 874,702 872,698 872,702 870,704 870,708",
        "940,660 970,672 974,674 978,674 992,682 986,676 982,676 978,672 974,672 970,668 966,668 962,664 954,664 950,660",
        "1350,624 1342,626 1326,616 1318,608 1260,610 1248,614 1234,622 1210,648 1202,664 1200,672 1202,672 1212,660 1220,654 1236,636 1240,636 1242,640 1242,646 1238,652 1238,668 1242,674 1242,678 1250,690 1254,692 1256,686 1248,666 1250,650 1254,646 1254,642 1258,642 1260,638 1264,642 1262,658 1266,668 1276,680 1280,680 1288,674 1292,666 1292,660 1296,656 1292,654 1280,644 1278,638 1280,626 1286,622 1302,624 1312,632 1314,640 1312,648 1306,654 1302,656 1308,668 1308,682 1306,690 1298,698 1284,706 1270,704 1266,700 1264,694 1262,694 1258,698 1258,700 1270,710 1278,714 1290,710 1294,706 1298,706 1306,698 1314,682 1314,674 1318,664 1318,638 1316,636 1316,630 1318,628 1338,640 1348,650 1350,658 1344,680 1346,680 1352,672 1362,652 1368,646 1368,642 1362,642 1354,638 1348,630 1350,628 1352,628"
    ]),
    asukaEyeInk(rgba(44.0, 104.0, 181.0), rgba(6.0, 66.0, 143.0), [
        "934,688 930,692 926,702 926,716 934,736 940,742 940,744 944,740 946,740 950,744 948,750 956,758 964,762 974,762 986,750 990,734 986,722 986,714 984,712 972,716 980,718 974,720 966,730 958,730 952,726 952,728 948,724 946,716 948,692 946,688",
        "1264,628 1254,634 1248,646 1246,656 1248,672 1250,680 1252,680 1256,686 1262,680 1268,682 1268,702 1270,704 1284,706 1298,698 1304,690 1308,682 1308,664 1306,664 1306,662 1304,662 1300,656 1298,656 1294,660 1292,660 1290,666 1284,674 1280,676 1270,670 1266,658 1268,632 1266,628"
    ]),
    asukaEyeInk(rgba(7.0, 1.0, 3.0), rgba(0.0, 0.0, 0.0), [
        "986,774 982,774 974,778 966,778 960,780 954,780 952,782 954,784 970,782 974,780 980,778",
        "946,754 946,758 948,758 948,754",
        "934,744 932,746 936,748 938,744",
        "926,732 926,736 928,736 928,732",
        "1300,720 1298,720 1282,724 1262,726 1268,728 1284,728 1298,724",
        "1326,708 1320,710 1320,712 1326,710",
        "1290,708 1284,710 1288,710",
        "956,708 956,712 964,720 970,720 960,712 958,708",
        "1298,704 1294,704 1292,706 1296,706",
        "1302,700 1300,700 1300,702",
        "1260,698 1258,700 1264,706 1272,712 1272,710 1274,710 1268,708 1262,698 1262,696",
        "1250,688 1250,690 1252,692 1254,688",
        "1310,686 1308,688 1308,692",
        "1000,698 984,686 978,684 968,678 962,676 946,670 928,668 918,670 902,678 886,692 878,702 874,702 872,698 872,702 870,704 870,708 864,710 864,714 868,718 870,720 868,724 864,726 864,732 898,760 900,758 896,754 884,738 882,730 882,726 884,718 890,708 908,692 916,688 922,694 924,694 926,688 934,682 948,682 952,684 964,686 970,690 974,690 990,706 988,708 990,714 990,708 994,706 1006,718 1008,716 1002,708",
        "940,660 970,672 974,674 978,674 992,682 986,676 982,676 978,672 974,672 970,668 966,668 962,664 954,664 950,660",
        "1276,640 1276,644 1278,646 1280,652 1288,656 1292,656 1288,650 1278,644 1280,642",
        "1200,668 1200,672 1202,672 1212,660 1220,654 1236,636 1254,622 1264,620 1272,620 1276,622 1276,632 1278,630 1280,626 1286,622 1302,624 1312,632 1314,642 1312,648 1306,654 1306,656 1312,658 1312,682 1314,680 1316,668 1314,668 1318,664 1318,638 1316,636 1316,630 1318,628 1338,640 1348,650 1350,658 1344,680 1346,680 1354,670 1362,652 1368,646 1368,642 1362,642 1354,638 1348,630 1350,628 1352,628 1350,624 1342,626 1326,616 1318,608 1260,610 1248,614 1234,622 1210,648"
    ]),
    asukaEyeInk(rgba(196.0, 179.0, 180.0), rgba(234.0, 216.0, 206.0), [
        "984,778 980,780 970,784 980,780",
        "940,776 942,780 944,778",
        "912,774 914,780 922,780 926,784 936,782 936,776 918,776 916,772",
        "926,778 930,776 934,778 934,780 930,782",
        "996,768 990,768 984,772 980,772 972,776 964,776 954,780 950,780 948,786 960,788 964,786 952,786 948,782 952,780 966,776 974,776 982,772 992,770 988,776 990,776 996,770",
        "892,756 900,764 902,764",
        "876,744 878,748 884,752",
        "864,718 866,724 866,720",
        "1304,720 1302,718 1298,716 1294,720 1286,720 1272,724 1256,720 1254,722 1254,728 1258,728 1256,726 1258,722 1264,724 1274,724 1300,718 1302,722 1290,728 1294,728 1302,724",
        "1332,706 1330,704 1326,704 1316,712 1326,704 1330,706 1328,708",
        "884,728 894,748 904,760 894,748 890,738 896,724 910,710 912,698 910,698 910,700 906,702 890,720 888,716 902,698 910,692 914,692 916,720 924,738 932,746 932,748 938,752 940,752 942,744 946,742 948,744 948,748 944,752 944,760 950,764 956,766 958,768 972,770 978,768 988,758 996,744 996,718 992,710 994,710 1004,722 1010,724 1012,718 1010,716 1008,720 1004,720 994,708 992,710 996,722 996,744 988,760 978,768 972,770 960,768 944,758 944,754 948,748 948,744 946,742 944,742 940,744 940,748 938,752 934,750 928,742 920,728 916,716 916,692 910,692 900,700 886,720",
        "888,720 888,724 886,728 884,724",
        "896,718 898,720 890,730 890,726",
        "958,690 960,706 962,712 972,716 984,712 986,710 986,706 978,696 964,688",
        "958,690 964,688 966,692 976,696 984,704 984,712 976,714 964,712 960,708 960,694 958,692",
        "972,678 986,684 1000,696 1004,702 1004,708 1008,712 1004,706 1006,704 1008,704 1018,716 1024,714 1016,712 1010,704 1012,704 1020,708 1020,706 1012,700 1012,698 1006,692 1002,692 994,686 978,678",
        "992,688 994,688 1000,692 998,694",
        "900,676 888,684 878,698 876,698 876,696 874,698 878,700 884,690",
        "908,672 906,672 904,676",
        "948,666 932,662 930,664 918,664 912,672 920,668 924,668 932,664 942,668",
        "1204,656 1200,660 1200,662",
        "1368,650 1360,660 1364,656",
        "1356,672 1344,684 1340,682 1346,662 1346,650 1342,646 1330,636 1318,630 1318,634 1320,640 1320,658 1316,682 1312,692 1302,704 1292,712 1282,716 1276,716 1266,712 1256,702 1256,696 1262,690 1266,692 1268,686 1266,682 1262,680 1256,688 1256,694 1252,696 1248,692 1240,680 1236,668 1236,650 1240,644 1238,638 1210,666 1202,676 1198,674 1198,668 1196,674 1204,682 1204,690 1210,696 1216,674 1222,662 1222,656 1238,640 1240,644 1236,648 1236,670 1238,674 1240,680 1248,692 1256,698 1256,702 1262,708 1276,716 1280,716 1298,708 1308,698 1316,684 1316,680 1320,668 1320,632 1322,632 1330,638 1338,660 1342,658 1344,654 1346,654 1344,674 1340,680 1340,684 1348,682 1356,674",
        "1264,682 1266,684 1266,688 1258,694 1256,688",
        "1208,670 1208,674 1206,676 1206,672",
        "1214,662 1216,662 1216,664 1214,664",
        "1350,630 1354,634 1364,638 1354,634 1350,630 1354,628",
        "1284,624 1280,630 1282,642 1286,648 1298,654 1308,650 1312,646 1312,634 1308,630 1298,624",
        "1286,624 1298,624 1302,628 1306,628 1310,634 1312,646 1306,652 1294,652 1282,642 1280,632",
        "1326,612 1344,624 1348,624 1344,624",
        "1302,606 1294,604 1254,608 1252,606 1256,604 1274,600 1264,600 1252,604 1236,612 1216,626 1216,630 1224,622 1234,616 1236,616 1212,640 1204,654 1218,634 1234,620 1246,612 1260,608 1284,606 1302,608",
        "1244,610 1248,608 1252,608 1246,612",
        "1294,606 1300,604 1300,606 1296,608"
    ]),
    asukaEyeInk(rgba(20.0, 48.0, 117.0), rgba(1.0, 10.0, 79.0), [
        "932,690 926,696 924,702 924,716 930,734 940,744 930,724 930,712 934,716 934,718 938,720 938,714 942,712 944,714 944,720 958,732 966,732 974,720 978,720 982,722 986,718 988,728 988,746 984,752 976,760 972,764 966,764 956,760 950,752 954,758 962,762 972,764 976,762 986,750 990,736 990,728 986,714 986,718 972,716 974,720 970,724 964,730 960,730 952,726 948,722 948,686 944,686",
        "1266,626 1256,630 1246,642 1244,654 1246,672 1248,678 1254,682 1256,686 1256,682 1252,678 1248,666 1248,656 1250,652 1252,654 1254,662 1260,660 1264,668 1276,680 1280,680 1288,674 1294,662 1296,658 1304,660 1308,668 1308,674 1308,684 1302,694 1294,702 1284,706 1270,704 1268,702 1272,706 1286,706 1296,700 1304,692 1308,682 1308,666 1302,656 1296,654 1296,656 1280,670 1274,664 1270,664 1268,660 1270,632"
    ]),
    asukaEyeInk(rgba(75.0, 153.0, 214.0), rgba(76.0, 156.0, 214.0), [
        "938,736 942,740 942,746 944,742 946,742 948,744 948,750 950,750 956,758 966,762 972,762 982,754 984,748 984,744 976,750 974,746 970,746 964,742 964,734 958,734 950,730 948,730 950,734 948,738 940,736",
        "976,724 974,724 974,726 976,726",
        "984,712 972,714 978,716",
        "1300,662 1298,662 1300,670 1298,670 1296,678 1288,682 1272,682 1270,678 1264,678 1258,680 1260,682 1258,688 1262,682 1266,684 1266,688 1260,692 1264,690 1268,690 1268,698 1270,702 1284,704 1290,702 1302,692 1306,682 1306,670"
    ]),
    asukaEyeInk(rgba(71.0, 55.0, 43.0), rgba(109.0, 93.0, 81.0), [
        "930,778 928,780 930,780 932,778",
        "988,772 984,772 976,776 964,778 950,782 952,784 968,784 988,774",
        "980,776 978,780 974,780 966,784 954,784 952,782 954,780 960,780 970,776",
        "946,752 944,758 948,760 944,756",
        "1300,720 1290,720 1280,724 1258,726 1264,728 1288,728 1300,722",
        "1300,722 1286,728 1268,726 1268,724 1282,724 1296,720",
        "864,716 868,720 868,722 864,726 868,724 870,720 868,716",
        "1328,706 1322,708 1318,714 1320,714 1326,710",
        "1324,708 1326,710 1322,712 1320,710",
        "958,706 958,710 962,714 970,716 962,714",
        "870,704 870,706 866,710 870,708",
        "916,688 910,692 906,692 898,698 884,718 880,728 884,738 886,740 892,750 896,754 894,756 892,756 878,744 874,742 864,734 876,744 900,760 900,756 892,750 884,734 882,724 890,710 904,694 914,690 918,692 920,690",
        "896,758 898,756 900,758 898,760",
        "872,698 872,702 878,704 882,696 898,680 908,676 910,674 918,672 924,668 944,668 950,672 958,674 960,676 968,676 972,680 976,682 978,684 982,684 986,688 990,690 990,692 994,692 1000,698 1000,702 1008,716 1006,718 996,706 986,704 986,700 976,692 970,690 964,686 958,686 956,688 958,686 962,686 974,692 984,700 988,706 988,710 992,714 990,710 994,706 1006,720 1008,718 1008,714 1004,710 1002,704 998,696 984,686 972,680 970,676 964,676 958,672 954,672 946,668 928,668 918,670 896,682 886,690 878,702 874,702",
        "936,660 948,664 952,668 958,668 964,672 968,672 972,676 978,676 982,678 978,676 974,676 962,668 954,668 940,660",
        "1346,630 1358,640 1366,640 1362,640 1350,634 1348,630 1352,628 1348,628",
        "1316,628 1316,636 1318,638 1318,668 1316,668 1314,680 1318,662 1318,638 1316,634 1318,628 1338,640 1348,650 1348,662 1342,682 1346,680 1356,670 1360,658 1368,646 1360,656 1360,662 1356,666 1354,670 1346,680 1344,678 1348,666 1348,648 1338,640 1328,634 1326,632",
        "1280,626 1278,630 1284,622 1296,622 1306,626 1312,634 1314,644 1306,652 1312,648 1314,640 1312,632 1308,628 1302,624 1286,622",
        "1234,612 1230,612 1224,618",
        "1318,608 1332,620 1338,622 1340,624 1350,624 1342,624",
        "1314,610 1304,608 1300,610 1290,608 1258,610 1242,616 1234,622 1212,644 1202,662 1200,672 1202,674 1210,662 1220,654 1236,638 1240,636 1242,640 1242,638 1238,636 1208,664 1202,672 1200,670 1202,664 1204,662 1206,656 1210,648 1228,626 1234,622 1238,620 1242,616 1262,610 1272,608 1302,610 1306,612 1314,612",
        "1248,604 1242,604 1236,610"
    ]),
    asukaEyeInk(rgba(28.0, 77.0, 176.0), rgba(32.0, 83.0, 183.0), [
        "946,690 934,694 926,708 930,722 932,720 938,728 948,724",
        "1292,670 1284,678 1288,676",
        "1266,634 1256,638 1248,650 1248,666 1252,674 1254,670 1260,672 1262,668 1264,672 1268,674 1266,662"
    ]),
    asukaEyeInk(rgba(8.0, 25.0, 77.0), rgba(0.0, 0.0, 59.0), [
        "988,714 992,728 992,736 988,750 976,762 986,754 992,740 992,722",
        "950,692 948,712 948,720 954,728 958,730 966,730 974,718 966,722 964,726 958,726 954,718 952,722 950,720",
        "932,686 926,692 922,698 922,710 926,726 934,740 938,742 934,738 926,724 924,716 924,702 932,690 940,686 946,684",
        "1304,656 1310,666 1308,684 1310,678 1310,666 1308,658",
        "1268,624 1256,628 1248,634 1248,638 1244,638 1242,640 1246,642 1246,646 1242,650 1242,668 1244,670 1246,678 1252,686 1254,684 1250,680 1246,672 1244,656 1246,646 1250,638 1258,630 1266,628 1270,632 1268,658 1270,670 1280,676 1284,674 1294,656 1280,664 1274,658 1274,648 1274,656 1272,658 1270,648 1272,644 1274,646 1274,630 1272,626"
    ]),
    asukaEyeInk(rgba(157.0, 111.0, 94.0), rgba(195.0, 149.0, 119.0), [
        "926,778 930,782 934,780 934,778 930,776",
        "992,770 984,772 988,774 980,780 974,780 970,784 954,786 950,782 952,780 950,782 952,786 970,784 988,776",
        "864,734 874,744 900,762 904,762 898,754 900,758 898,760",
        "1256,724 1258,728 1284,728 1262,728 1260,726 1262,724 1268,724 1260,722",
        "1302,720 1300,718 1300,724 1286,728 1300,724",
        "864,716 868,720 868,722 864,724 866,724 868,720",
        "1328,706 1326,706 1320,708 1316,714 1322,714 1328,710",
        "1328,708 1326,710 1322,714 1318,712 1320,708 1326,706",
        "870,706 866,708 868,708",
        "1010,704 1016,710 1024,714",
        "872,698 874,702 878,702 880,696 890,686 910,672 928,668 946,668 950,672 968,676 992,692 1000,698 1004,708 1008,716 1006,720 1002,716 1004,720 1008,718 1002,698 986,686 972,678 978,676 996,686 994,684 986,680 982,680 978,676 974,676 970,672 954,668 938,660 930,660 928,664 930,664 932,660 934,660 940,664 946,664 950,668 942,668 932,666 924,668 920,668 902,676 884,690 878,700 876,700 874,696",
        "962,674 968,672 970,674 964,676",
        "952,670 958,668 960,670 954,672",
        "1368,646 1364,652 1354,672 1346,680 1342,680 1344,676 1342,682 1346,680 1356,670",
        "1352,634 1354,636 1366,640",
        "1270,608 1254,610 1234,620 1210,646 1200,664 1198,674 1202,674 1210,664 1202,674 1200,672 1200,664 1208,648 1234,620 1248,612 1260,608",
        "1250,604 1242,604 1234,612 1230,612 1220,622",
        "1252,604 1262,600 1254,600"
    ]),
    asukaEyeInk(rgba(34.0, 75.0, 121.0), rgba(21.0, 57.0, 93.0), [
        "936,736 934,738 940,744 940,740",
        "950,724 950,728 952,730 960,732 954,730",
        "986,714 978,716 972,716 974,720 970,724 970,728 974,722 980,722 978,720 982,718 986,726 986,742 982,754 972,762 966,762 956,758 950,750 950,754 958,760 966,764 974,762 982,758 986,750 990,736 990,728",
        "938,688 946,686 948,690 948,686 946,686",
        "1254,680 1252,682 1256,686 1258,680",
        "1302,656 1296,654 1294,664 1300,660 1306,668 1306,682 1302,692 1290,702 1284,704 1276,704 1268,702 1270,704 1278,706 1286,706 1296,700 1304,692 1308,682 1308,666"
    ]),
    asukaEyeInk(rgba(86.0, 59.0, 63.0), rgba(87.0, 48.0, 51.0), [
        "930,778 928,780 930,780 932,778",
        "1258,726 1262,726 1262,724 1268,724",
        "1320,710 1318,714 1322,714 1318,712",
        "954,672 964,676 958,672",
        "958,668 964,672 968,672 972,676 978,676 982,678 978,676 974,676 970,672",
        "1234,612 1230,612 1224,618",
        "1248,604 1242,604 1236,610"
    ]),
    asukaEyeInk(rgba(224.0, 193.0, 185.0), rgba(232.0, 179.0, 170.0), [
        "948,784 950,788 962,786 952,788",
        "940,776 942,780 944,778",
        "912,774 914,780 922,780 926,784 930,784 922,778 928,776 918,776 916,772",
        "996,768 990,768 994,770 990,776 996,770",
        "1256,720 1254,722 1254,728 1256,728 1254,722",
        "1012,722 1010,716 1008,722 1004,722 1002,720 1010,724",
        "1322,706 1326,704 1328,704 1330,708 1332,706 1330,704 1326,704",
        "1006,704 1014,712 1008,704",
        "988,684 998,694 1004,698 1006,696 1016,704 1008,694 1004,694 992,686",
        "992,688 994,688 1000,692 998,694",
        "894,680 888,684 880,694",
        "1212,666 1206,672 1204,676 1200,678 1204,682 1204,690 1210,696 1216,676 1212,680 1208,678",
        "1208,670 1208,674 1206,676 1206,672",
        "912,670 916,668 924,666 916,666",
        "1274,600 1256,604 1250,608 1244,608 1216,628 1216,630 1220,626 1234,616 1236,618 1220,632 1232,620 1242,612 1258,608 1254,608 1252,606 1254,604",
        "1244,610 1248,608 1252,608 1246,612"
    ]),
    asukaEyeInk(rgba(38.0, 43.0, 56.0), rgba(0.0, 5.0, 21.0), [
        "984,702 988,706 986,712 990,706",
        "1264,692 1256,698 1256,700 1262,706 1268,710 1256,700 1256,698 1262,692 1266,694 1268,700 1266,692",
        "914,690 918,692 916,714 916,698 918,692",
        "1242,638 1236,638 1230,644 1236,638 1240,638 1242,640"
    ]),
    asukaEyeInk(rgba(50.0, 136.0, 212.0), rgba(70.0, 161.0, 242.0), [
        "938,736 940,740 942,738 948,738 952,744 958,746 962,754 966,756 974,756 978,754 978,756 978,754 984,748 984,744 976,750 974,746 970,746 964,742 964,734 958,734 950,730 948,730 950,734 948,738 940,736",
        "976,724 974,724 974,726 976,726",
        "1306,670 1302,664 1298,662 1298,664 1300,670 1298,670 1296,678 1288,682 1272,682 1270,678 1264,678 1258,680 1262,678 1266,678 1270,686 1274,684 1284,690 1288,686 1288,688 1298,682 1304,674 1306,678"
    ]),
    asukaEyeInk(rgba(130.0, 136.0, 148.0), rgba(121.0, 139.0, 149.0), [
        "906,706 904,706 890,722 888,728 890,734 894,726 906,710",
        "896,718 898,720 890,730 890,726",
        "1262,692 1258,694 1256,692 1254,696 1248,692 1254,696 1256,700 1256,696",
        "1338,648 1336,650 1340,654 1340,650"
    ]),
    asukaEyeInk(rgba(175.0, 184.0, 203.0), rgba(137.0, 146.0, 169.0), [
        "944,742 942,744 942,748 944,742 946,744 948,748 946,750 948,748 948,744",
        "888,726 886,728 886,726 886,734",
        "984,706 982,712 976,714 964,712 976,714 982,712",
        "914,698 912,700 910,698 910,700 906,702 890,720 888,718 886,720 888,724 902,706 906,702 908,704 908,710 898,722 890,736 892,742 890,738 894,730 910,710 912,700 914,714",
        "1266,682 1262,680 1260,684 1258,688 1262,682 1266,684 1266,686 1258,692 1256,692 1258,694 1268,688",
        "1216,662 1214,662 1214,664 1210,668 1212,666 1212,668",
        "1214,662 1216,662 1216,664 1214,664",
        "1230,648 1218,660 1220,662 1220,666 1216,674 1222,662 1222,656",
        "1330,638 1338,660 1342,658 1344,654 1346,654 1344,664 1346,652 1342,646 1338,646",
        "1336,646 1340,648 1342,654 1340,656 1336,652"
    ]),
    asukaEyeInk(rgba(184.0, 132.0, 123.0), rgba(211.0, 132.0, 117.0), [
        "924,778 930,784 936,780 936,778 932,776 934,778 932,782 930,782 926,778 928,776",
        "990,688 1002,698 1004,704 1008,702 1016,712 1020,716 1024,714 1016,712 1010,704 1012,704 1020,708 1018,704 1006,698 1004,698",
        "972,678 988,688 986,684 992,684 986,682 986,684 982,684 980,682 984,680 978,678",
        "1198,672 1200,676 1204,676 1200,676",
        "918,664 924,664 924,668 922,668 932,664 940,666 938,666 940,664 946,664 948,666 942,668 948,668 946,664 940,664 934,662 932,662 930,664",
        "1254,604 1236,612 1216,626 1244,608"
    ]),
    asukaEyeInk(rgba(0.0, 14.0, 77.0), rgba(0.0, 0.0, 59.0), [
        "952,726 958,730 966,730 968,726 964,730 960,730",
        "928,694 924,702 924,716 926,726 932,736 924,716 924,702",
        "1268,642 1268,658 1270,670 1280,676 1286,672 1292,660 1280,670 1274,664 1270,664 1268,660",
        "1266,626 1256,630 1246,642 1244,654 1244,664 1246,676 1250,678 1246,672 1244,660 1246,646 1254,634 1264,628 1268,628"
    ]),
    asukaEyeInk(rgba(20.0, 41.0, 68.0), rgba(0.0, 12.0, 44.0), [
        "1262,694 1258,698 1258,700 1258,698 1264,694 1266,696 1264,698 1268,704 1266,700 1266,694",
        "1240,636 1242,638 1242,640 1242,636"
    ]),
    asukaEyeInk(rgba(250.0, 252.0, 252.0), rgba(253.0, 255.0, 255.0), [
        "924,772 938,774 932,770",
        "894,742 894,746 906,760 908,760 910,756 914,756 918,760 924,758 924,760 932,768 936,768 940,764 944,768 942,770 942,772 946,774 948,778 956,778 958,774 974,774 994,764 998,756 1002,752 1002,726 1006,724 1002,722 996,714 998,718 998,748 994,750 994,754 980,770 972,772 954,770 954,766 950,766 946,762 942,762 942,752 946,748 946,744 944,744 940,754 934,754 918,732 918,726 914,722 912,712 910,716 910,722 908,718 906,718 904,722 906,728 904,730 900,726 898,728 904,732 906,728 908,730 908,736 910,736 908,738 902,736 898,736 898,738 902,742 902,746 904,746 910,752 910,754 906,756 904,752 900,750 900,748 896,746 896,742",
        "950,770 952,770 956,774 952,774",
        "914,694 910,694 912,696",
        "960,690 962,696 964,710 982,710 982,704 978,698 974,698 972,694 966,694 964,690",
        "964,698 968,696 970,698 970,700 978,702 980,706 978,708 972,706 966,708",
        "1264,684 1258,688 1258,692 1264,686",
        "1342,664 1338,670 1334,666 1332,654 1330,652 1328,646 1324,644 1324,636 1320,634 1322,638 1322,672 1318,678 1318,686 1314,690 1314,694 1310,700 1294,714 1288,714 1282,718 1274,718 1260,710 1254,704 1254,698 1250,698 1246,694 1238,682 1238,678 1234,672 1232,658 1234,646 1226,654 1228,658 1218,676 1216,694 1220,700 1222,702 1226,706 1236,712 1242,714 1246,714 1248,720 1260,718 1266,722 1274,722 1286,718 1294,718 1298,714 1304,714 1306,720 1318,706 1322,706 1324,702 1330,702 1330,692 1338,682 1338,678 1342,674",
        "1248,700 1252,702 1250,706 1248,704",
        "1232,680 1234,680 1236,682 1234,684",
        "1218,632 1216,632 1208,640 1204,646 1200,650 1202,652 1206,650 1206,646",
        "1354,630 1356,634 1360,634",
        "1286,626 1282,630 1282,640 1286,642 1288,646 1292,646 1294,650 1300,650 1306,650 1306,648 1310,646 1310,634 1304,630 1302,630 1298,626",
        "1302,636 1306,642 1302,646 1300,646 1298,644 1302,642 1300,640",
        "1284,634 1290,632 1298,640 1290,642 1290,636 1288,638",
        "1336,616 1340,618 1338,616",
        "1276,604 1274,602 1258,606 1270,606"
    ]),
    asukaEyeInk(rgba(59.0, 34.0, 32.0), rgba(77.0, 30.0, 22.0), [
        "896,754 894,756 898,758",
        "958,664 962,666 960,668 968,670 974,674 978,674 982,678 986,678 992,682 986,676 982,676 978,672 974,672 970,668 966,668 964,666",
        "1314,612 1314,610 1312,608 1312,610 1310,612 1304,610 1306,612"
    ]),
    asukaEyeInk(rgba(28.0, 60.0, 150.0), rgba(50.0, 82.0, 169.0), [
        "946,690 934,694 926,708 928,718 930,702 932,702 934,704 940,704 944,696 946,702 942,704 942,708 946,722",
        "1264,634 1252,642 1248,650 1248,654 1250,650 1254,646 1254,642 1260,638 1264,642 1262,658 1268,670 1266,634"
    ]),
    asukaEyeInk(rgba(191.0, 195.0, 212.0), rgba(153.0, 157.0, 200.0), [
        "982,710 976,714 966,712 976,714",
        "910,694 908,696 908,700 898,708 896,708 896,712 890,714 890,720 886,724 886,728 888,722 906,700 908,700 910,696 912,698 912,708 896,728 892,738 892,742 894,732 896,730 896,726 906,714 912,710 914,712 914,696 912,698 910,696",
        "1264,682 1258,690 1262,682 1266,684 1266,686 1258,692 1258,694 1266,688",
        "1228,650 1224,656 1224,662 1216,676 1226,658 1224,656",
        "1324,636 1330,640 1326,642 1330,644 1334,652 1338,664 1342,660 1344,666 1344,654 1344,656 1338,660 1332,646 1332,644 1330,638"
    ]),
    asukaEyeInk(rgba(142.0, 196.0, 238.0), rgba(161.0, 223.0, 255.0), [
        "944,742 942,746 944,742 946,742 948,744 948,750 948,744",
        "1264,680 1258,688 1262,682 1266,684 1266,688 1260,692 1268,688 1266,682"
    ]),
    asukaEyeInk(rgba(249.0, 229.0, 222.0), rgba(255.0, 255.0, 238.0), [
        "996,764 994,766 992,766 996,768",
        "908,760 920,774 948,776 946,774 926,774 924,772 930,770 920,762 916,762 910,756",
        "1000,754 998,760 1000,758",
        "1002,720 1006,724 1006,726 1002,726 1002,752 1004,726 1006,726 1006,728 1008,724",
        "1256,720 1252,720 1252,726 1252,722",
        "1236,714 1238,716 1242,716 1246,720 1248,720 1246,714 1242,716",
        "1006,706 1006,708 1012,712 1008,706",
        "1338,680 1332,692 1330,702 1324,704 1326,702 1330,702 1332,704 1332,694 1340,686",
        "892,680 890,680 882,688 880,694",
        "1218,672 1210,696 1218,704 1222,704 1224,706 1226,712 1234,712 1228,710 1228,708 1218,700 1216,694 1214,684",
        "1234,616 1220,626 1204,644 1216,632 1218,630 1218,634 1214,638",
        "1222,626 1222,628 1220,630 1218,628",
        "1226,624 1224,626 1222,626",
        "1272,602 1256,604 1254,606 1258,606 1256,606"
    ]),
    asukaEyeInk(rgba(56.0, 0.0, 0.0), rgba(73.0, 0.0, 0.0), [
        "958,664 962,666 960,668 968,670 974,674 978,674 982,678 986,678 992,682 986,676 982,676 978,672 974,672 970,668 966,668 964,666"
    ]),
    asukaEyeInk(rgba(72.0, 113.0, 173.0), rgba(45.0, 79.0, 150.0), [
        "936,736 940,742 940,738",
        "980,722 974,722 970,728 974,722",
        "986,720 984,722 986,726 986,748 982,754 974,762 986,750 988,738",
        "986,714 974,716 986,716",
        "1304,662 1296,660 1294,664 1300,660 1306,668 1306,682 1302,692 1290,702 1284,704 1270,704 1268,702 1270,704 1284,704 1294,700 1300,694 1306,684 1308,674"
    ]),
    asukaEyeInk(rgba(22.0, 54.0, 100.0), rgba(38.0, 69.0, 125.0), [
        "980,718 974,718 974,720 970,724 974,720",
        "988,716 990,732 988,748 990,736 990,728",
        "1304,690 1298,698 1290,704 1296,700",
        "938,688 946,686 948,690 948,686 946,686",
        "1252,680 1252,682 1256,686",
        "1302,656 1308,668 1308,684 1308,666",
        "1296,654 1294,660 1296,656"
    ]),
    asukaEyeInk(rgba(44.0, 130.0, 215.0), rgba(77.0, 155.0, 247.0), [
        "966,734 966,742 970,746 974,746 976,750 982,744 982,740 978,746 972,742 974,738 974,732 970,734",
        "938,732 940,736 940,734",
        "946,728 948,734 948,728",
        "978,724 976,728 974,728 978,728",
        "1258,678 1270,678 1272,682 1272,680 1266,676",
        "1298,664 1294,672 1286,682 1296,678 1298,670 1300,668"
    ]),
    asukaEyeInk(rgba(69.0, 90.0, 114.0), rgba(67.0, 91.0, 116.0), [
        "1266,692 1262,692 1256,698 1256,700 1256,698 1262,692 1266,694 1268,700"
    ]),
    asukaEyeInk(rgba(3.0, 40.0, 113.0), rgba(0.0, 73.0, 151.0), [
        "1268,668 1274,676 1282,678 1290,668 1292,660 1286,672 1280,676 1270,670 1268,658",
        "1266,628 1254,634 1248,646 1246,660 1250,680 1246,660 1248,648 1254,636 1264,630 1268,632 1268,648 1268,632"
    ]),
    asukaEyeInk(rgba(183.0, 214.0, 239.0), rgba(188.0, 228.0, 255.0), [
        "1264,682 1258,688 1262,682 1266,684 1266,686 1258,694 1266,688"
    ]),
    asukaEyeInk(rgba(93.0, 165.0, 214.0), rgba(115.0, 190.0, 233.0), [
        "954,748 956,756 962,758 956,754 956,750",
        "942,740 942,742 946,740 950,744 948,750 950,746 950,742 948,740",
        "1290,696 1290,698 1294,696",
        "1264,680 1268,686 1268,692 1270,700 1272,702 1282,702 1274,698 1272,690 1268,682"
    ]),
    asukaEyeInk(rgba(6.0, 9.0, 47.0), rgba(39.0, 47.0, 85.0), [
        "990,718 992,724 992,740 990,746 992,740 992,722",
        "950,722 954,722 956,726 964,726 972,718 964,726 958,726 954,718 952,722 950,720",
        "946,684 944,684 936,686",
        "1242,650 1242,668 1244,670 1242,666",
        "1272,662 1274,660 1278,666 1282,666 1294,656 1280,664 1274,658 1274,648 1274,656 1272,658 1270,656",
        "1272,626 1268,624 1258,626 1248,634 1248,638 1244,638 1242,642 1246,642 1254,630 1260,626 1266,624 1272,632 1270,638 1270,648 1272,644 1274,646"
    ]),
    asukaEyeInk(rgba(129.0, 151.0, 174.0), rgba(91.0, 113.0, 136.0), [
        "1262,692 1258,694 1256,692 1254,696 1250,694 1254,696 1256,700 1256,696"
    ]),
    asukaEyeInk(rgba(196.0, 252.0, 255.0), rgba(158.0, 240.0, 244.0), [
        "944,744 942,748 944,746 946,748 946,744",
        "1264,684 1258,688 1258,692 1264,686"
    ]),
    asukaEyeInk(rgba(229.0, 235.0, 243.0), rgba(255.0, 255.0, 255.0), [
        "950,770 950,772 954,772",
        "898,728 898,732 896,734 902,736 902,732",
        "898,726 900,726 904,728 906,730 906,724 904,726 902,724 904,720",
        "912,712 914,712 912,712 908,716 910,718 910,722 910,716",
        "970,710 974,712 982,710",
        "966,702 966,706 980,706 978,708 974,702 968,706",
        "1250,702 1248,702 1248,704",
        "1328,644 1330,648 1330,652 1334,654 1334,664 1334,652",
        "1286,634 1286,636 1292,636 1292,642 1292,636 1290,632"
    ]),
    asukaEyeInk(rgba(2.0, 8.0, 43.0), rgba(0.0, 0.0, 5.0), [
        "958,762 960,766 964,764",
        "980,760 976,764 980,764",
        "994,724 992,740 990,746 994,740",
        "990,716 990,718 992,720",
        "922,710 922,716 918,716 922,720 924,720 922,718",
        "1274,708 1280,710 1286,708 1282,710",
        "956,704 952,708 952,716 950,714 952,720 954,718 958,726 964,726 966,722 968,722 960,724 956,720 954,712 954,708 956,706",
        "944,684 938,684 930,686 922,698 922,706 922,698 926,692 932,686",
        "1238,666 1242,672 1244,672",
        "1244,648 1240,648 1238,652",
        "1274,632 1274,646 1274,648 1272,646 1270,656 1272,658 1274,648 1276,660 1282,662 1290,658 1280,660 1278,658 1276,648 1274,646 1274,638 1276,636 1278,638 1278,634 1276,636",
        "1274,626 1270,624 1258,624 1244,636 1248,638 1248,634 1258,626 1268,624 1272,626 1274,628"
    ]),
    asukaEyeInk(rgba(29.0, 90.0, 184.0), rgba(43.0, 103.0, 198.0), [
        "930,714 930,722 932,720 938,728 948,724 944,720 942,712 940,714 940,718 938,720 934,718",
        "1250,654 1250,666 1252,674 1254,670 1260,672 1262,668 1264,672 1268,674 1264,668 1260,662 1254,662"
    ]),
    asukaEyeInk(rgba(36.0, 110.0, 198.0), rgba(61.0, 148.0, 236.0), [
        "978,728 972,730 970,734 972,732 976,734 976,738 974,742 978,744 982,736 982,732",
        "932,722 938,734 938,730 944,734 948,734 944,728 948,726 946,724 938,728",
        "1268,674 1264,674 1262,670 1260,674 1256,674 1256,672 1252,674 1256,678 1264,674",
        "1294,668 1292,670 1286,680"
    ]),
    asukaEyeInk(rgba(0.0, 34.0, 131.0), rgba(0.0, 11.0, 113.0), [
        "946,702 944,708 946,718",
        "1266,638 1264,644 1264,658 1268,670"
    ]),
    asukaEyeInk(rgba(45.0, 121.0, 186.0), rgba(11.0, 87.0, 148.0), [
        "984,744 980,748 972,756 964,754 962,748 960,748 962,754 966,756 974,756 978,754 978,756 978,754 984,748",
        "938,736 940,740 942,738 948,738 952,744 958,746 958,738 952,736 948,736 948,738 940,736",
        "950,730 950,732 960,734",
        "976,724 974,724 974,726",
        "1266,678 1272,686 1274,684 1280,684 1282,686 1282,684 1274,682 1270,682",
        "1298,662 1298,664 1300,662 1306,670 1306,678 1306,670 1302,664"
    ]),
    asukaEyeInk(rgba(97.0, 152.0, 201.0), rgba(59.0, 114.0, 163.0), [
        "966,760 966,762 972,762 970,760",
        "954,754 956,758 964,758 962,756 962,758 958,758",
        "1302,686 1300,684 1302,688 1300,690 1300,686 1298,692 1294,694 1290,694 1294,696 1292,698 1290,698 1288,696 1284,700 1278,700 1274,694 1274,698 1282,700 1282,702 1272,702 1286,702 1294,698 1302,690",
        "1298,692 1298,694 1296,696 1294,694"
    ]),
]
