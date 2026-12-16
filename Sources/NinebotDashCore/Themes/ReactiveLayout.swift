// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// MARK: - Keepout-Aware & Component-Aware Responsive Slot Solver
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.
//
// Solves safe slot geometry dynamically from:
//   1) `ctx.screen` (arbitrary WxH resolution, edge insets, and floating keepout placement —
//      including automatic Left <-> Right mirroring when a vehicle places its native overlay on the left!)
//   2) `ctx.fx.navMix` (smoothly mounting/unmounting the navigation viewport and reflowing the hero stage).

public enum UpperLayoutPolicy: String, Equatable, Sendable {
    case expandHeroWhenNoNav
    case swapUpperLeftWidget
}

public struct SlotPlacement: Equatable, Sendable {
    public let rect: DashRect
    public let alpha: Double
    public let scale: Double

    public var isVisible: Bool { alpha > 0.01 && rect.width > 2.0 && rect.height > 2.0 }
}

public struct ResponsiveStage: Equatable, Sendable {
    public let workRect: DashRect
    public let upperFreeRect: DashRect
    public let navMixEase: Double
    public let navDockedLeft: Bool
    public let navSlideOffsetX: Double
    public let navSlot: SlotPlacement
    public let upperAltSlot: SlotPlacement
    public let upperHeroSlot: SlotPlacement
    public let midLoadSlot: SlotPlacement
    public let lowerLeftSlot: SlotPlacement
    public let lowerRightSlot: SlotPlacement
}

public func slotX(_ slot: SlotPlacement, _ u: Double) -> Double {
    return slot.rect.x + slot.rect.width * u
}

public func slotY(_ slot: SlotPlacement, _ v: Double) -> Double {
    return slot.rect.y + slot.rect.height * v
}

public func resolveResponsiveStage(
    ctx: DashThemeContext,
    policy: UpperLayoutPolicy
) -> ResponsiveStage {
    let sp = ctx.screen
    let m = ctx.metrics
    let navRaw = dClamp(ctx.fx.navMix, 0.0, 1.0)
    let ease = smoothstep(navRaw)

    let workX0 = sp.leftInset
    let workX1 = dMax(workX0 + 120.0, sp.width - sp.rightInset)
    let workY0 = sp.topInset
    let workY1 = dMax(workY0 + 100.0, sp.height - sp.bottomInset)
    let workW = workX1 - workX0
    let workH = workY1 - workY0
    let workRect = DashRect(x: workX0, y: workY0, width: workW, height: workH)

    // 1. Vertical Banding (aligns with top floating keepout bottom edge when present, e.g. y=260 on 5")
    var upperBotY = workY0 + workH * 0.509
    if sp.floatingAnchor == KeepoutAnchor.topRight || sp.floatingAnchor == KeepoutAnchor.topLeft {
        if let fk = sp.floatingKeepout {
            upperBotY = dClamp(fk.maxY, workY0 + workH * 0.42, workY0 + workH * 0.62)
        }
    }
    let navH = dMax(64.0, upperBotY - workY0)
    let midTopY = upperBotY + mHy(m, 6.0)
    let midBotY = workY0 + workH * 0.772
    let lowTopY = midBotY + mHy(m, 4.0)
    let lowBotY = workY1 - mHy(m, 6.0)

    // 2. Upper Horizontal Keepout Topology & Automatic Symmetry Mirroring
    let padX = mWx(m, 18.0)
    let edgePad = mWx(m, 4.0)
    let gapX = mWx(m, 12.0)

    var upFreeX0 = workX0
    var upFreeX1 = workX1
    var navDockedLeft = true
    var navW = dClamp(workW * 0.269, mWx(m, 196.0), mWx(m, 268.0))

    if sp.floatingAnchor == KeepoutAnchor.topRight {
        if let fk = sp.floatingKeepout {
            upFreeX1 = dMin(workX1, fk.minX)
            navW = dClamp(fk.width, workW * 0.23, (upFreeX1 - upFreeX0) * 0.42)
        }
        navDockedLeft = true
    } else if sp.floatingAnchor == KeepoutAnchor.topLeft {
        if let fk = sp.floatingKeepout {
            upFreeX0 = dMax(workX0, fk.maxX)
            navW = dClamp(fk.width, workW * 0.23, (upFreeX1 - upFreeX0) * 0.42)
        }
        // Mirror navigation viewport to Top-Right when vehicle's native card occupies Top-Left!
        navDockedLeft = false
    } else {
        navW = dClamp(workW * 0.268, mWx(m, 200.0), mWx(m, 276.0))
        navDockedLeft = true
    }

    let upperFreeRect = DashRect(
        x: upFreeX0,
        y: workY0,
        width: dMax(80.0, upFreeX1 - upFreeX0),
        height: navH
    )

    let navDockX = navDockedLeft ? (upFreeX0 + edgePad) : (upFreeX1 - edgePad - navW)
    let navDockRect = DashRect(x: navDockX, y: workY0, width: navW, height: navH)
    let slideSign = navDockedLeft ? -1.0 : 1.0
    let navSlideOffsetX = slideSign * mWx(m, 16.0) * (1.0 - ease)

    let navSlot = SlotPlacement(
        rect: navDockRect,
        alpha: ease,
        scale: 0.96 + 0.04 * ease
    )

    // Hero span when Nav is mounted vs when Nav is collapsed
    let heroNavX0 = navDockedLeft ? (navDockRect.maxX + gapX) : (upFreeX0 + mWx(m, 10.0))
    let heroNavX1 = navDockedLeft ? (upFreeX1 - mWx(m, 10.0)) : (navDockRect.minX - gapX)
    let heroNavRect = DashRect(
        x: heroNavX0,
        y: workY0,
        width: dMax(80.0, heroNavX1 - heroNavX0),
        height: navH
    )

    let heroExpandedX0 = upFreeX0 + padX
    let heroExpandedX1 = upFreeX1 - padX
    let heroExpandedRect = DashRect(
        x: heroExpandedX0,
        y: workY0,
        width: dMax(80.0, heroExpandedX1 - heroExpandedX0),
        height: navH
    )

    let upperAltSlot: SlotPlacement
    let upperHeroSlot: SlotPlacement

    if policy == UpperLayoutPolicy.swapUpperLeftWidget {
        let altW = dMax(80.0, navW - mWx(m, 14.0))
        let altX = navDockedLeft ? (upFreeX0 + padX) : (upFreeX1 - padX - altW)
        let altRect = DashRect(
            x: altX,
            y: workY0 + mHy(m, 8.0),
            width: altW,
            height: dMax(48.0, navH - mHy(m, 14.0))
        )
        let altAlpha = dClamp(1.0 - navRaw * 1.25, 0.0, 1.0)
        upperAltSlot = SlotPlacement(
            rect: altRect,
            alpha: altAlpha,
            scale: 0.96 + 0.04 * altAlpha
        )
        // Subtle breathing expansion when swapping to borderless alt wing
        let heroCruiseSwapX0 = navDockedLeft ? (altRect.maxX + gapX) : (upFreeX0 + mWx(m, 12.0))
        let heroCruiseSwapX1 = navDockedLeft ? (upFreeX1 - mWx(m, 12.0)) : (altRect.minX - gapX)
        let heroCruiseSwapRect = DashRect(
            x: heroCruiseSwapX0,
            y: workY0,
            width: dMax(80.0, heroCruiseSwapX1 - heroCruiseSwapX0),
            height: navH
        )
        upperHeroSlot = SlotPlacement(
            rect: lerpRect(heroCruiseSwapRect, heroNavRect, ease),
            alpha: 1.0,
            scale: dLerp(1.04, 1.0, ease)
        )
    } else {
        upperAltSlot = SlotPlacement(
            rect: DashRect(x: navDockRect.x, y: navDockRect.y, width: 0.0, height: 0.0),
            alpha: 0.0,
            scale: 1.0
        )
        upperHeroSlot = SlotPlacement(
            rect: lerpRect(heroExpandedRect, heroNavRect, ease),
            alpha: 1.0,
            scale: dLerp(1.08, 1.0, ease)
        )
    }

    // 3. Mid Load Band & Lower Telemetry Deck (with automatic Bottom-Left / Bottom-Right keepout avoidance!)
    var midX0 = workX0 + padX
    var midX1 = workX1 - padX
    var lowX0 = workX0 + padX
    var lowX1 = workX1 - padX

    if sp.floatingAnchor == KeepoutAnchor.bottomRight {
        if let fk = sp.floatingKeepout {
            lowX1 = dMin(lowX1, fk.minX - gapX)
            if fk.minY < midBotY {
                midX1 = dMin(midX1, fk.minX - gapX)
            }
        }
    } else if sp.floatingAnchor == KeepoutAnchor.bottomLeft {
        if let fk = sp.floatingKeepout {
            lowX0 = dMax(lowX0, fk.maxX + gapX)
            if fk.minY < midBotY {
                midX0 = dMax(midX0, fk.maxX + gapX)
            }
        }
    }

    let midLoadSlot = SlotPlacement(
        rect: DashRect(
            x: midX0,
            y: midTopY,
            width: dMax(80.0, midX1 - midX0),
            height: dMax(32.0, midBotY - midTopY)
        ),
        alpha: 1.0,
        scale: 1.0
    )

    let lowSpanW = dMax(120.0, lowX1 - lowX0)
    let lowCenterGap = mWx(m, 36.0)
    let wingW = dMax(50.0, (lowSpanW - lowCenterGap) * 0.5)
    let lowH = dMax(28.0, lowBotY - lowTopY)

    let lowerLeftSlot = SlotPlacement(
        rect: DashRect(x: lowX0, y: lowTopY, width: wingW, height: lowH),
        alpha: 1.0,
        scale: 1.0
    )
    let lowerRightSlot = SlotPlacement(
        rect: DashRect(x: lowX1 - wingW, y: lowTopY, width: wingW, height: lowH),
        alpha: 1.0,
        scale: 1.0
    )

    return ResponsiveStage(
        workRect: workRect,
        upperFreeRect: upperFreeRect,
        navMixEase: ease,
        navDockedLeft: navDockedLeft,
        navSlideOffsetX: navSlideOffsetX,
        navSlot: navSlot,
        upperAltSlot: upperAltSlot,
        upperHeroSlot: upperHeroSlot,
        midLoadSlot: midLoadSlot,
        lowerLeftSlot: lowerLeftSlot,
        lowerRightSlot: lowerRightSlot
    )
}
