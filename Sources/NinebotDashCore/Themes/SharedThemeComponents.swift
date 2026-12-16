// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// MARK: - Shared Theme Components (Cross-Platform Theme Source)
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.

public struct SourceIndicatorInfo: Equatable, Sendable {
    public let color: DashColor
    public let label: String
}

public struct BatteryPresentation: Equatable, Sendable {
    public let hasData: Bool
    public let percent: Int?
    public let voltageVolts: Double?
    public let isEstimated: Bool
    public let tag: String
    public let percentText: String
    public let voltageText: String?
    public let compactLabel: String
}

public func resolveBatteryPresentation(s: TelemetrySnapshot) -> BatteryPresentation {
    let pct: Int?
    if let p = s.vehicleBatteryPercent {
        pct = iClamp(p, 0, 100)
    } else {
        pct = nil
    }

    let volt: Double?
    if let v = s.vehicleBatteryVoltage {
        if v >= 10.0 && v <= 130.0 {
            volt = v
        } else {
            volt = nil
        }
    } else {
        volt = nil
    }

    let estimated = s.batteryIsEstimated || s.batterySourceKind == BatterySourceKind.voltageEstimated

    let tag: String
    if s.batterySourceKind == BatterySourceKind.smartBMS {
        tag = estimated ? "估算" : "BMS"
    } else if s.batterySourceKind == BatterySourceKind.xiaohaBLE {
        tag = "小哈"
    } else if s.batterySourceKind == BatterySourceKind.voltageEstimated {
        tag = "估算"
    } else if s.batterySourceKind == BatterySourceKind.vehicleBLE || s.batterySourceKind == BatterySourceKind.demo {
        tag = "电量"
    } else if pct != nil {
        tag = "电量"
    } else if volt != nil {
        tag = "电压"
    } else {
        tag = "电量"
    }

    let pctText: String
    if let p = pct {
        pctText = estimated ? "~\(p)%" : "\(p)%"
    } else {
        pctText = "--"
    }

    let voltText: String?
    if let v = volt {
        voltText = "\(fmt1(v))V"
    } else {
        voltText = nil
    }

    let compact: String
    if let p = pct {
        if estimated {
            compact = "估 \(p)%"
        } else {
            compact = "\(tag) \(p)%"
        }
    } else {
        if let vt = voltText {
            compact = vt
        } else {
            compact = "电量 --"
        }
    }

    return BatteryPresentation(
        hasData: pct != nil || volt != nil,
        percent: pct,
        voltageVolts: volt,
        isEstimated: estimated,
        tag: tag,
        percentText: pctText,
        voltageText: voltText,
        compactLabel: compact
    )
}

public func sourceIndicator(s: TelemetrySnapshot, darkStyle: Bool) -> SourceIndicatorInfo {
    if s.telemetrySource == TelemetrySource.externalController && s.bleConnected {
        let c = darkStyle ? rgba(132.0, 232.0, 32.0) : rgba(16.0, 175.0, 90.0)
        return SourceIndicatorInfo(color: c, label: "外控实时")
    } else if s.telemetrySource == TelemetrySource.vehicleBLE && s.bleConnected {
        let c = darkStyle ? rgba(132.0, 232.0, 32.0) : rgba(16.0, 175.0, 90.0)
        return SourceIndicatorInfo(color: c, label: "BLE 实时")
    } else if s.isSimulated {
        return SourceIndicatorInfo(color: rgba(168.0, 120.0, 255.0), label: "模拟骑行")
    } else if s.hasGPSFix {
        let c = darkStyle ? rgba(0.0, 230.0, 140.0) : rgba(16.0, 175.0, 90.0)
        return SourceIndicatorInfo(color: c, label: "GPS ±\(fmt0(dMax(1.0, s.gpsAccuracyMeters)))m")
    } else {
        return SourceIndicatorInfo(color: rgba(245.0, 165.0, 25.0), label: "GPS 定位中")
    }
}

public func drawSubTopStatusPill(canvas: DashCanvas, rect: DashRect, s: TelemetrySnapshot, darkStyle: Bool) {
    let fill = darkStyle ? rgba(255.0, 255.0, 255.0, 0.06) : rgba(242.0, 245.0, 250.0)
    let stroke = darkStyle ? rgba(110.0, 175.0, 255.0, 0.28) : rgba(210.0, 220.0, 235.0)
    canvas.drawPill(rect: rect, fill: fill, stroke: stroke, radius: rect.height * 0.5)

    let info = sourceIndicator(s: s, darkStyle: darkStyle)
    let primaryText = darkStyle ? rgba(238.0, 246.0, 255.0) : rgba(18.0, 26.0, 40.0)
    let secondaryText = darkStyle ? rgba(155.0, 210.0, 255.0) : rgba(60.0, 82.0, 118.0)

    canvas.fillCircle(cx: rect.minX + 15.0, cy: rect.midY, radius: 4.2, color: info.color)
    canvas.drawText(
        text: info.label, x: rect.minX + 25.0, y: rect.midY,
        size: 12.5, weight: DashFontWeight.bold, color: primaryText,
        align: DashTextAlign.left, monoDigits: true
    )

    let compass = "\(s.compassLabel) \(fmtDeg3(s.headingDegrees))°"
    canvas.drawText(
        text: compass, x: rect.maxX - 14.0, y: rect.midY,
        size: 12.5, weight: DashFontWeight.bold, color: secondaryText,
        align: DashTextAlign.right, monoDigits: true
    )
}

public func drawGForceMiniBar(canvas: DashCanvas, centerX: Double, y: Double, width: Double, g: Double, dark: Bool) {
    let half = width * 0.5
    let barH = 10.0
    let barRect = DashRect(x: centerX - half, y: y - barH * 0.5, width: width, height: barH)
    let bg = dark ? rgba(255.0, 255.0, 255.0, 0.10) : rgba(226.0, 232.0, 242.0)
    canvas.drawPill(rect: barRect, fill: bg, stroke: bg, radius: barH * 0.5)

    let clamped = dClamp(g, -1.0, 1.0)
    let fillW = dAbs(clamped) * half
    if fillW > 2.0 {
        let color = clamped >= 0.0 ? rgba(0.0, 225.0, 145.0) : rgba(255.0, 72.0, 78.0)
        let fx = clamped >= 0.0 ? centerX : centerX - fillW
        canvas.drawPill(
            rect: DashRect(x: fx, y: barRect.minY, width: fillW, height: barH),
            fill: color, stroke: color, radius: barH * 0.5
        )
    }
    canvas.drawLine(
        x1: centerX, y1: y - 8.0, x2: centerX, y2: y + 8.0,
        color: dark ? rgba(255.0, 255.0, 255.0, 0.7) : rgba(30.0, 40.0, 58.0, 0.6),
        width: 2.0
    )

    let labelColor = dark ? rgba(135.0, 155.0, 185.0) : rgba(85.0, 98.0, 120.0)
    canvas.drawText(
        text: "BRK", x: barRect.minX - 6.0, y: y,
        size: 11.0, weight: DashFontWeight.bold, color: labelColor, align: DashTextAlign.right
    )
    canvas.drawText(
        text: "ACC", x: barRect.maxX + 6.0, y: y,
        size: 11.0, weight: DashFontWeight.bold, color: labelColor, align: DashTextAlign.left
    )
}

public func speedZoneColor(_ t: Double) -> DashColor {
    if t < 0.45 {
        return rgba(0.0, 228.0, 255.0)
    } else if t < 0.72 {
        return rgba(40.0, 145.0, 255.0)
    } else if t < 0.86 {
        return rgba(255.0, 185.0, 25.0)
    } else {
        return rgba(255.0, 62.0, 82.0)
    }
}

public func drawKeepoutDebugOverlay(canvas: DashCanvas) {
    let sp = canvas.screen
    let fill = rgba(255.0, 60.0, 80.0, 0.28)
    let stroke = rgba(255.0, 80.0, 100.0, 0.90)
    let labelCol = rgba(255.0, 230.0, 235.0)

    if sp.topInset > 0.5 {
        let topRect = DashRect(x: 0.0, y: 0.0, width: sp.width, height: sp.topInset)
        canvas.drawPill(rect: topRect, fill: fill, stroke: stroke, radius: 6.0)
        canvas.drawText(
            text: "TOP KEEP-OUT (\(roundInt(sp.width))×\(roundInt(sp.topInset)))",
            x: topRect.midX, y: topRect.midY,
            size: dClamp(sp.topInset * 0.34, 9.5, 13.5), weight: DashFontWeight.bold, color: labelCol,
            align: DashTextAlign.center
        )
    }
    if sp.bottomInset > 0.5 {
        let botRect = DashRect(x: 0.0, y: sp.height - sp.bottomInset, width: sp.width, height: sp.bottomInset)
        canvas.drawPill(rect: botRect, fill: fill, stroke: stroke, radius: 6.0)
        canvas.drawText(
            text: "BOTTOM KEEP-OUT (\(roundInt(sp.width))×\(roundInt(sp.bottomInset)))",
            x: botRect.midX, y: botRect.midY,
            size: dClamp(sp.bottomInset * 0.36, 9.5, 13.0), weight: DashFontWeight.bold, color: labelCol,
            align: DashTextAlign.center
        )
    }
    if sp.leftInset > 0.5 {
        let lRect = DashRect(x: 0.0, y: sp.topInset, width: sp.leftInset, height: dMax(0.0, sp.height - sp.topInset - sp.bottomInset))
        canvas.drawPill(rect: lRect, fill: fill, stroke: stroke, radius: 6.0)
    }
    if sp.rightInset > 0.5 {
        let rRect = DashRect(x: sp.width - sp.rightInset, y: sp.topInset, width: sp.rightInset, height: dMax(0.0, sp.height - sp.topInset - sp.bottomInset))
        canvas.drawPill(rect: rRect, fill: fill, stroke: stroke, radius: 6.0)
    }
    if let fk = sp.floatingKeepout {
        canvas.drawPill(rect: fk, fill: fill, stroke: stroke, radius: 8.0)
        canvas.drawText(
            text: "NATIVE OVERLAY",
            x: fk.midX, y: fk.midY - 8.0,
            size: dClamp(fk.width * 0.058, 9.5, 13.5), weight: DashFontWeight.bold, color: labelCol,
            align: DashTextAlign.center
        )
        canvas.drawText(
            text: "\(roundInt(fk.width))×\(roundInt(fk.height))",
            x: fk.midX, y: fk.midY + 9.0,
            size: dClamp(fk.width * 0.052, 9.0, 12.0), weight: DashFontWeight.semibold, color: labelCol,
            align: DashTextAlign.center, monoDigits: true
        )
    }
    for extra in sp.extraKeepouts {
        canvas.drawPill(rect: extra, fill: fill, stroke: stroke, radius: 6.0)
    }
}

/// Unified full-bleed theme backdrop + riding-safety readability scrim for themes declaring
/// `// customWallpaper: true`.
///
/// - When no custom wallpaper is bound on `canvas`: paints `fallbackOuterColor` across `0..W x 0..H`
///   (preserving bit-identical Spec v3.3 pure-black keepouts) and returns `false`.
/// - When a custom wallpaper IS bound on `canvas`: draws the cropped wallpaper edge-to-edge across
///   `0..W x 0..H`, applies user-controlled darkening (`0%..85%`) with luminance compensation and
///   edge/central HUD vignettes that smoothly scale to zero below 38% so 0% shows the raw photo,
///   and smoothly transitions between parked showcase and riding protection (`ctx.fx.wallpaperRideMix`).
///   Returns `true` so callers with an opaque secondary `workRect` gradient can skip covering the photo.
public func drawThemeBackdrop(
    canvas: DashCanvas,
    ctx: DashThemeContext,
    fallbackOuterColor: DashColor
) -> Bool {
    let sp = ctx.screen
    let fullRect = DashRect(x: 0.0, y: 0.0, width: sp.width, height: sp.height)
    if !canvas.hasCustomWallpaper {
        canvas.fillRect(rect: fullRect, color: fallbackOuterColor)
        return false
    }

    canvas.drawCustomWallpaper(rect: fullRect)

    let wp = ctx.s.wallpaper
    let dim = dClamp(wp.dimStrength, 0.0, 0.85)
    let veilScale = dClamp(dim / 0.38, 0.0, 1.0)
    let lumaBoost = dClamp((wp.imageLuminance - 0.35) / 0.65, 0.0, 1.0) * 0.18 * veilScale
    let rideAlpha = dClamp(dim + lumaBoost, 0.0, 0.88)
    let parkedAlpha = dClamp(rideAlpha - 0.20 * veilScale, 0.0, 0.72)
    let rideEase = wp.dynamicRidingVeil ? smoothstep(dClamp(ctx.fx.wallpaperRideMix, 0.0, 1.0)) : 1.0
    let baseAlpha = dLerp(parkedAlpha, rideAlpha, rideEase)

    // Layer 1: Uniform neutral dark veil calibrated for glanceable white/neon typography
    if baseAlpha > 0.004 {
        canvas.fillRect(rect: fullRect, color: rgba(4.0, 6.0, 12.0, baseAlpha))
    }

    // Layer 2: Soft top & bottom edge vignettes (protects native Ninebot top icons & lower telemetry strip;
    // scaled down smoothly below 38% so 0% renders an unmodified photo)
    if veilScale > 0.01 {
        let topH = dMax(24.0, sp.height * 0.20)
        canvas.fillLinearGradient(
            rect: DashRect(x: 0.0, y: 0.0, width: sp.width, height: topH),
            x1: sp.width * 0.5, y1: 0.0,
            x2: sp.width * 0.5, y2: topH,
            colors: [
                rgba(2.0, 4.0, 10.0, (0.26 + 0.10 * rideEase) * veilScale),
                rgba(2.0, 4.0, 10.0, 0.0)
            ]
        )
        let botH = dMax(32.0, sp.height * 0.28)
        let botY = sp.height - botH
        canvas.fillLinearGradient(
            rect: DashRect(x: 0.0, y: botY, width: sp.width, height: botH),
            x1: sp.width * 0.5, y1: botY,
            x2: sp.width * 0.5, y2: sp.height,
            colors: [
                rgba(2.0, 4.0, 10.0, 0.0),
                rgba(2.0, 4.0, 10.0, (0.28 + 0.14 * rideEase) * veilScale)
            ]
        )
    }

    // Layer 3: Gentle central HUD legibility cushion when moving (or on bright photos)
    let centerVeil = (0.16 * rideEase + 0.08 * lumaBoost) * veilScale
    if centerVeil > 0.01 {
        let rad = dMax(sp.width, sp.height) * 0.48
        canvas.drawRadialGradient(
            cx: sp.width * 0.5,
            cy: sp.height * 0.48,
            radius: rad,
            colors: [
                rgba(4.0, 6.0, 12.0, centerVeil),
                rgba(4.0, 6.0, 12.0, centerVeil * 0.45),
                rgba(4.0, 6.0, 12.0, 0.0)
            ],
            locations: [0.0, 0.55, 1.0]
        )
    }

    return true
}
