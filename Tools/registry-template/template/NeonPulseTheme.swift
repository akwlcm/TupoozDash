// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

// @ninebot-theme
// id: neon_pulse
// name: 霓虹脉冲
// shortTag: NEON
// subtitle: 响应式赛博霓虹热加载示例主题
// author: NinebotDash Community
// entry: drawNeonPulseTheme
// tags: scifi, navigation
// reactive: true
// navigation: true
// mapBackdrop: true

private let neonPalette = DashThemePalette(
    isDark: true,
    bgPrimary: rgba(7.0, 10.0, 20.0),
    surfaceFill: rgba(16.0, 22.0, 36.0),
    surfaceStroke: rgba(0.0, 232.0, 255.0, 0.35),
    trackFill: rgba(38.0, 48.0, 69.0),
    textPrimary: rgba(246.0, 250.0, 255.0),
    textSecondary: rgba(180.0, 210.0, 235.0),
    textMuted: rgba(120.0, 145.0, 175.0),
    accentPrimary: rgba(0.0, 232.0, 255.0),
    accentSecondary: rgba(255.0, 62.0, 154.0),
    accentWarn: rgba(255.0, 187.0, 64.0),
    accentDanger: rgba(255.0, 75.0, 70.0),
    accentRegen: rgba(129.0, 239.0, 181.0)
)

func drawNeonPulseTheme(
    canvas: DashCanvas,
    powerFX: PowerFXState,
    reactiveFX: ReactiveThemeState,
    snapshot: TelemetrySnapshot
) {
    let ctx = beginReactiveThemeFrame(
        themeKey: "neon_pulse",
        canvas: canvas,
        state: reactiveFX,
        powerFX: powerFX,
        s: snapshot
    )
    let stage = resolveResponsiveStage(ctx: ctx, policy: UpperLayoutPolicy.expandHeroWhenNoNav)
    let w = ctx.screen.width
    let h = ctx.screen.height
    let bg = DashRect(x: 0.0, y: 0.0, width: w, height: h)

    // Deep obsidian cockpit gradient background
    canvas.fillLinearGradient(
        rect: bg,
        x1: 0.0,
        y1: 0.0,
        x2: w,
        y2: h,
        colors: [rgba(7.0, 10.0, 20.0), rgba(14.0, 18.0, 34.0), rgba(6.0, 9.0, 16.0)]
    )

    let maxScale = dMax(40.0, snapshot.maxScaleKmh)
    let speedFrac = dClamp(snapshot.speedKmh / maxScale, 0.0, 1.0)
    let watts = snapshot.vehiclePowerWatts ?? 0.0
    let powerFrac = dClamp(watts / 3000.0, 0.0, 1.0)

    let cyan = neonPalette.accentPrimary
    let magenta = neonPalette.accentSecondary
    let accent = mixColor(cyan, magenta, speedFrac)

    // Primary hero gauge inside keepout-aware responsive upperHeroSlot
    let g = stage.upperHeroSlot.rect
    let cx = g.midX
    let cy = g.midY + 6.0
    let radius = dMin(g.width, g.height) * 0.44
    canvas.drawRadialGlow(
        cx: cx,
        cy: cy,
        radius: radius * 1.35,
        innerColor: withAlpha(accent, 0.24),
        outerColor: withAlpha(accent, 0.0)
    )

    canvas.drawArc(
        cx: cx,
        cy: cy,
        radius: radius,
        startDeg: 138.0,
        endDeg: 402.0,
        color: rgba(255.0, 255.0, 255.0, 0.12),
        lineWidth: mLine(ctx.metrics, 14.0),
        cap: DashLineCap.round
    )
    if speedFrac > 0.005 {
        canvas.drawArc(
            cx: cx,
            cy: cy,
            radius: radius,
            startDeg: 138.0,
            endDeg: 138.0 + 264.0 * speedFrac,
            color: accent,
            lineWidth: mLine(ctx.metrics, 14.0),
            cap: DashLineCap.round
        )
    }

    canvas.drawText(
        text: dashboardSpeedText(snapshot),
        x: cx,
        y: cy + radius * 0.18,
        size: dMax(44.0, radius * 0.78),
        weight: DashFontWeight.heavy,
        color: neonPalette.textPrimary,
        align: DashTextAlign.center
    )
    canvas.drawText(
        text: "KM/H",
        x: cx,
        y: cy + radius * 0.56,
        size: mSp(ctx.metrics, 14.0),
        weight: DashFontWeight.bold,
        color: accent,
        align: DashTextAlign.center
    )

    // Bottom HUD strip: power + battery + trip
    let work = stage.workRect
    let stripH = mHy(ctx.metrics, 42.0)
    let stripRect = DashRect(x: work.x + 12.0, y: work.maxY - stripH - 8.0, width: work.width - 24.0, height: stripH)
    canvas.drawSolidCard(
        rect: stripRect,
        fill: rgba(16.0, 22.0, 36.0, 0.85),
        stroke: withAlpha(accent, 0.35),
        radius: 12.0
    )

    let batText: String
    if let pct = snapshot.vehicleBatteryPercent {
        batText = "BAT " + fmt0(toDouble(pct)) + "%"
    } else {
        batText = "BAT --"
    }
    let pwrText = "PWR " + formatPowerCompact(snapshot.vehiclePowerWatts)
    let tripText = "TRIP " + fmt1(snapshot.tripDistanceKm) + " km"

    canvas.drawText(
        text: pwrText,
        x: stripRect.x + 16.0,
        y: stripRect.midY + 6.0,
        size: mSp(ctx.metrics, 15.0),
        weight: DashFontWeight.bold,
        color: mixColor(cyan, neonPalette.accentWarn, powerFrac),
        align: DashTextAlign.left
    )
    canvas.drawText(
        text: batText,
        x: stripRect.midX,
        y: stripRect.midY + 6.0,
        size: mSp(ctx.metrics, 15.0),
        weight: DashFontWeight.bold,
        color: neonPalette.accentRegen,
        align: DashTextAlign.center
    )
    canvas.drawText(
        text: tripText,
        x: stripRect.maxX - 16.0,
        y: stripRect.midY + 6.0,
        size: mSp(ctx.metrics, 15.0),
        weight: DashFontWeight.semibold,
        color: neonPalette.textSecondary,
        align: DashTextAlign.right
    )

    // Hot-pluggable navigation viewport when Amap cycling navigation is active
    drawNavViewportWidget(
        canvas: canvas,
        slot: stage.navSlot,
        slideOffsetX: stage.navSlideOffsetX,
        ctx: ctx,
        pal: neonPalette,
        frameStyle: NavFrameStyle.sportBezel
    )
}
