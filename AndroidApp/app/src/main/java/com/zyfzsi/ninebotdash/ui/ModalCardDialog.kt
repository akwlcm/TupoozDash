// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.systemBars
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.isSpecified
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties

/**
 * Live root viewport size of [MainActivity]'s edge-to-edge content view.
 * Provided at the Activity root so modal dialogs always know the real window bounds even in
 * split-screen, freeform/floating windows, foldables, and Android 15 edge-to-edge mode.
 */
internal val LocalHostWindowSize = compositionLocalOf { DpSize.Unspecified }

/**
 * Computed safe card dimensions for full-custom [Dialog] cards (`usePlatformDefaultWidth = false`).
 */
internal data class ModalDialogBounds(
    val maxWidth: Dp,
    val maxHeight: Dp,
    val contentPadding: Dp
)

/**
 * Pure layout math for sizing custom Compose [Dialog] cards safely inside the host Activity's
 * unobstructed viewport across Android 8–15+, OEM ROMs (MagicOS / HyperOS / HarmonyOS), 3-button
 * and gesture navigation, display cutouts, landscape, split-screen, foldables, and large fonts.
 *
 * Why this exists: in Compose UI 1.7.x, `Dialog(usePlatformDefaultWidth = false)` measures its
 * subtree against `Configuration.screenHeightDp`, which on Android 15 (`targetSdk = 35`) includes
 * system bars even when WindowManager frames or overlays the floating dialog behind the status bar
 * and 3-button navigation bar. Bounding the card explicitly from the edge-to-edge Activity's real
 * viewport and insets prevents off-screen clipping and ensures internal scrolling always engages.
 */
internal object ModalDialogLayoutPolicy {
    const val MAX_CARD_WIDTH_DP = 520f
    private const val MAX_SYSTEM_BAR_SHARE = 0.25f
    private const val MIN_USABLE_HEIGHT_SHARE = 0.25f

    fun computeBounds(
        windowWidthDp: Float,
        windowHeightDp: Float,
        systemBarTopDp: Float,
        systemBarBottomDp: Float,
        systemBarStartDp: Float,
        systemBarEndDp: Float,
        imeBottomDp: Float
    ): ModalDialogBounds {
        val safeW = sanitizeDimension(windowWidthDp)
        val safeH = sanitizeDimension(windowHeightDp)
        val barTop = sanitizeDimension(systemBarTopDp).coerceAtMost(safeH * MAX_SYSTEM_BAR_SHARE)
        val barBottom = sanitizeDimension(systemBarBottomDp).coerceAtMost(safeH * MAX_SYSTEM_BAR_SHARE)
        val barStart = sanitizeDimension(systemBarStartDp).coerceAtMost(safeW * MAX_SYSTEM_BAR_SHARE)
        val barEnd = sanitizeDimension(systemBarEndDp).coerceAtMost(safeW * MAX_SYSTEM_BAR_SHARE)
        val maxAllowedIme = (safeH - barTop - safeH * MIN_USABLE_HEIGHT_SHARE).coerceAtLeast(0f)
        val imeBottom = sanitizeDimension(imeBottomDp).coerceAtMost(maxAllowedIme)

        // Horizontal: avoid side cutouts and side 3-button nav bars (landscape) under both
        // safe-area centering and full-display centering.
        val usableWidth = (safeW - barStart - barEnd).coerceAtLeast(0f)
        val symmetricWidth = (safeW - maxOf(barStart, barEnd) * 2f).coerceAtLeast(0f)
        val availableWidth = minOf(usableWidth, symmetricWidth)
        val horizontalMarginEach = when {
            availableWidth < 240f -> 8f
            availableWidth < 320f -> 12f
            availableWidth < 360f -> 16f
            else -> 20f
        }
        val maxWidth = (availableWidth - horizontalMarginEach * 2f)
            .coerceAtMost(MAX_CARD_WIDTH_DP)
            .coerceAtLeast(0f)

        // Vertical:
        // 1. Subtract top status bar/cutout and bottom nav bar or IME.
        // 2. Also guard against asymmetric top vs bottom bars (e.g. tall 3-button nav bar) when a
        //    ROM centers a floating Dialog window in the full display frame.
        val effectiveBottom = maxOf(barBottom, imeBottom)
        val usableHeight = (safeH - barTop - effectiveBottom).coerceAtLeast(0f)
        val barSymmetricHeight = (safeH - maxOf(barTop, barBottom) * 2f).coerceAtLeast(0f)
        val availableHeight = minOf(usableHeight, barSymmetricHeight)

        val verticalMarginEach = when {
            availableHeight < 280f -> 8f
            availableHeight < 420f -> 12f
            else -> 16f
        }
        val candidateHeight = (availableHeight - verticalMarginEach * 2f).coerceAtLeast(0f)

        // Conservative fallback cap if a ROM/environment fails to report system-bar insets on a
        // full-height phone window.
        val fallbackCap = if (barTop == 0f && barBottom == 0f && imeBottom == 0f && safeH >= 500f) {
            safeH * 0.85f
        } else {
            safeH * 0.92f
        }
        val maxHeight = minOf(candidateHeight, fallbackCap)
            .coerceAtMost(availableHeight)
            .coerceAtLeast(0f)

        val contentPadding = if (maxWidth < 310f || maxHeight < 420f) 16f else 20f

        return ModalDialogBounds(
            maxWidth = maxWidth.dp,
            maxHeight = maxHeight.dp,
            contentPadding = contentPadding.dp
        )
    }

    private fun sanitizeDimension(value: Float): Float =
        if (value.isFinite() && value > 0f) value else 0f
}

/**
 * Computes [ModalDialogBounds] from the host Activity's real viewport and live [WindowInsets].
 * Must be called from the Activity composition (before entering [Dialog]) so edge-to-edge insets
 * are read accurately across all Android versions and OEM ROMs.
 */
@Composable
internal fun rememberModalDialogBounds(): ModalDialogBounds {
    val hostWindowSize = LocalHostWindowSize.current
    val configuration = LocalConfiguration.current
    val layoutDirection = LocalLayoutDirection.current
    val barInsets = WindowInsets.systemBars.union(WindowInsets.displayCutout).asPaddingValues()
    val imeInsets = WindowInsets.ime.asPaddingValues()

    val effectiveWidthDp = if (hostWindowSize.isSpecified && hostWindowSize.width > 0.dp) {
        hostWindowSize.width.value
    } else {
        configuration.screenWidthDp.toFloat()
    }
    val effectiveHeightDp = if (hostWindowSize.isSpecified && hostWindowSize.height > 0.dp) {
        hostWindowSize.height.value
    } else {
        configuration.screenHeightDp.toFloat()
    }

    return ModalDialogLayoutPolicy.computeBounds(
        windowWidthDp = effectiveWidthDp,
        windowHeightDp = effectiveHeightDp,
        systemBarTopDp = barInsets.calculateTopPadding().value,
        systemBarBottomDp = barInsets.calculateBottomPadding().value,
        systemBarStartDp = barInsets.calculateStartPadding(layoutDirection).value,
        systemBarEndDp = barInsets.calculateEndPadding(layoutDirection).value,
        imeBottomDp = imeInsets.calculateBottomPadding().value
    )
}

/**
 * Shared modal card dialog with:
 * - Safe max width/height bounded inside the host Activity's unobstructed viewport.
 * - Independently scrollable body (`weight(1f, fill = false)`).
 * - Always-visible pinned [footer] outside the scroll area so primary actions can never be pushed
 *   off-screen under large system fonts, 3-button navigation, landscape, or split-screen.
 * - Subtle edge fades and hairline divider when content overflows vertically.
 */
@Composable
internal fun ModalCardDialog(
    onDismissRequest: () -> Unit,
    dismissOnBackPress: Boolean = true,
    dismissOnClickOutside: Boolean = true,
    footer: @Composable () -> Unit,
    content: @Composable ColumnScope.() -> Unit
) {
    // Read Activity viewport & insets BEFORE entering Dialog's separate Window composition.
    val bounds = rememberModalDialogBounds()
    val scrollState = rememberScrollState()
    val isOverflowing = scrollState.maxValue in 1 until Int.MAX_VALUE
    val pad = bounds.contentPadding

    Dialog(
        onDismissRequest = onDismissRequest,
        properties = DialogProperties(
            dismissOnBackPress = dismissOnBackPress,
            dismissOnClickOutside = dismissOnClickOutside,
            usePlatformDefaultWidth = false
        )
    ) {
        Surface(
            modifier = Modifier
                .widthIn(max = bounds.maxWidth)
                .fillMaxWidth()
                .heightIn(max = bounds.maxHeight),
            color = DashColors.CardSurface,
            shape = RoundedCornerShape(24.dp),
            border = BorderStroke(1.dp, DashColors.CardBorder)
        ) {
            Column(modifier = Modifier.fillMaxWidth()) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .weight(1f, fill = false)
                ) {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .verticalScroll(scrollState)
                            .padding(
                                start = pad,
                                end = pad,
                                top = pad,
                                bottom = 8.dp
                            ),
                        verticalArrangement = Arrangement.spacedBy(14.dp),
                        content = content
                    )

                    if (isOverflowing && scrollState.canScrollBackward) {
                        Box(
                            modifier = Modifier
                                .align(Alignment.TopCenter)
                                .fillMaxWidth()
                                .height(18.dp)
                                .background(
                                    Brush.verticalGradient(
                                        0f to DashColors.CardSurface,
                                        1f to DashColors.CardSurface.copy(alpha = 0f)
                                    )
                                )
                        )
                    }

                    if (isOverflowing && scrollState.canScrollForward) {
                        Box(
                            modifier = Modifier
                                .align(Alignment.BottomCenter)
                                .fillMaxWidth()
                                .height(24.dp)
                                .background(
                                    Brush.verticalGradient(
                                        0f to DashColors.CardSurface.copy(alpha = 0f),
                                        1f to DashColors.CardSurface
                                    )
                                )
                        )
                    }
                }

                // Keep a constant 1dp slot whose color toggles so layout height never shifts on first frame.
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(1.dp)
                        .background(if (isOverflowing) DashColors.Separator else Color.Transparent)
                )

                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(
                            start = pad,
                            end = pad,
                            top = 8.dp,
                            bottom = pad
                        )
                ) {
                    footer()
                }
            }
        }
    }
}
