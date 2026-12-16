// Copyright (c) 2026 shaun071212-cell <https://github.com/shaun071212-cell>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// MARK: - Shared Rain Alert Banner (Cross-Platform Theme Source, Spec §3.4)
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.
// Drawn by BOTH renderers right after the active theme, so every theme gets the same alert
// without touching theme files. Stateless: visibility is derived from the snapshot clock.

/// Banner shows for `weatherBannerShowSec` when an alert first appears (or changes wording),
/// then repeats every `weatherBannerRepeatSec` while the alert is still active.
private let weatherBannerShowSec: Double = 12.0
private let weatherBannerRepeatSec: Double = 600.0

public func weatherAlertBannerAlpha(s: TelemetrySnapshot) -> Double {
    if s.weather.rainAlert <= 0 || s.weather.alertSinceSec <= 0.0 || strLen(s.weather.alertText) == 0 {
        return 0.0
    }
    let age = snapshotClockSec(s) - s.weather.alertSinceSec
    if age < 0.0 {
        return 0.0
    }
    let cycle = dRem(age, weatherBannerRepeatSec)
    if cycle >= weatherBannerShowSec {
        return 0.0
    }
    let fadeIn = dClamp(cycle / 0.35, 0.0, 1.0)
    let fadeOut = dClamp((weatherBannerShowSec - cycle) / 0.6, 0.0, 1.0)
    return dMin(fadeIn, fadeOut)
}

private func drawRainDrop(canvas: DashCanvas, cx: Double, cy: Double, r: Double, color: DashColor) {
    let drop = DashPath()
    drop.moveTo(cx, cy - r * 2.1)
    drop.quadTo(cx + r * 0.35, cy - r * 0.9, cx + r, cy)
    drop.lineTo(cx - r, cy)
    drop.quadTo(cx - r * 0.35, cy - r * 0.9, cx, cy - r * 2.1)
    drop.close()
    canvas.fillPath(path: drop, color: color)
    canvas.fillCircle(cx: cx, cy: cy, radius: r, color: color)
}

/// Full-width-ish alert strip at the top of the work area, kept clear of the floating keep-out box
/// and, while navigating, of the navigation viewport (turn arrow + distance live there).
/// No four-edge frame (Spec §3.1): dark translucent band + single left accent edge.
public func drawWeatherAlertBanner(canvas: DashCanvas, s: TelemetrySnapshot) {
    let a = weatherAlertBannerAlpha(s: s)
    if a <= 0.01 {
        return
    }
    let sp = canvas.screen
    let h = dClamp(sp.height * 0.096, 30.0, 52.0)
    let top = sp.topInset + dMax(6.0, h * 0.18)
    var left = sp.leftInset + 10.0
    var right = sp.width - sp.rightInset - 10.0
    if let fk = sp.floatingKeepout {
        if fk.minY < top + h + 4.0 && fk.maxY > top {
            if fk.midX > sp.width * 0.5 {
                right = dMin(right, fk.minX - 10.0)
            } else {
                left = dMax(left, fk.maxX + 10.0)
            }
        }
    }
    // Navigation viewport docks on the left (mirrored to the right when the native card sits top-left);
    // never cover the turn arrow, it matters more than the rain notice.
    if isNavigationSessionActive(s.navigation) {
        let workW = sp.width - sp.leftInset - sp.rightInset
        let navReserve = workW * 0.30 + 12.0
        if sp.floatingAnchor == KeepoutAnchor.topLeft {
            right = dMin(right, sp.width - sp.rightInset - navReserve)
        } else {
            left = dMax(left, sp.leftInset + navReserve)
        }
    }
    let avail = right - left
    if avail < h * 4.0 {
        return
    }
    let w = dMin(avail, h * 11.0)
    let x = left + (avail - w) * 0.5
    let raining = s.weather.rainAlert >= 2
    let accent = raining ? rgba(255.0, 150.0, 40.0) : rgba(80.0, 170.0, 255.0)

    // Belt and braces: zero pixels inside any keep-out.
    canvas.save()
    canvas.clipOutKeepouts()

    canvas.fillRect(rect: DashRect(x: x, y: top, width: w, height: h), color: rgba(8.0, 12.0, 22.0, 0.88 * a))
    canvas.fillRect(rect: DashRect(x: x, y: top, width: dMax(4.0, h * 0.1), height: h), color: withAlpha(accent, a))

    let dropR = h * 0.12
    let iconX = x + h * 0.62
    let iconY = top + h * 0.64
    drawRainDrop(canvas: canvas, cx: iconX - dropR * 1.5, cy: iconY - dropR * 0.6, r: dropR * 0.8, color: withAlpha(accent, a))
    drawRainDrop(canvas: canvas, cx: iconX + dropR * 0.9, cy: iconY, r: dropR, color: withAlpha(accent, a))

    canvas.drawText(
        text: s.weather.alertText,
        x: x + h * 1.12, y: top + h * 0.5,
        size: dClamp(h * 0.46, 14.0, 24.0), weight: DashFontWeight.bold,
        color: rgba(255.0, 255.0, 255.0, a),
        align: DashTextAlign.left
    )
    canvas.restore()
}
