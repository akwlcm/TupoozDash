// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.ui

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.BatterySaver
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Navigation
import androidx.compose.material.icons.filled.Star
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.zyfzsi.ninebotdash.core.navigation.NavigationStatus
import com.zyfzsi.ninebotdash.core.hottheme.AnyThemeDescriptor
import com.zyfzsi.ninebotdash.core.telemetry.DashboardTheme
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySource
import com.zyfzsi.ninebotdash.renderer.DashScreenProfile
import com.zyfzsi.ninebotdash.service.DashboardRuntime
import com.zyfzsi.ninebotdash.service.DashboardUiState
import kotlinx.coroutines.delay

/**
 * Dedicated landscape full-screen dashboard overlay turning the mounted Android phone
 * directly into an edge-to-edge riding instrument cluster (zero vehicle keepout boxes
 * when not casting to a scooter TFT).
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun PhoneFullScreenDashboard(
    runtime: DashboardRuntime,
    state: DashboardUiState,
    navigationSheetOpen: Boolean,
    onOpenNavigation: () -> Unit,
    onExit: () -> Unit
) {
    val bmp by runtime.previewBitmap.collectAsState()
    val haptic = LocalHapticFeedback.current
    val density = LocalDensity.current
    val layoutDirection = LocalLayoutDirection.current

    var showControls by remember { mutableStateOf(true) }
    var isTouchLocked by remember { mutableStateOf(false) }
    var showLockHint by remember { mutableStateOf(false) }
    var interactionTick by remember { mutableIntStateOf(0) }

    val orderedThemes: List<AnyThemeDescriptor> = remember(state.allThemeDescriptors, state.favoriteThemeIds) {
        val favs = state.allThemeDescriptors.filter { it.id in state.favoriteThemeIds }
        val rest = state.allThemeDescriptors.filterNot { it.id in state.favoriteThemeIds }
        favs + rest
    }
    val favoriteIdSet = state.favoriteThemeIds

    val isNavigating = state.navHudState.status == NavigationStatus.PLANNING ||
        state.navHudState.status == NavigationStatus.NAVIGATING ||
        state.navHudState.status == NavigationStatus.REROUTING

    val (sourceLabel, sourceColor) = when {
        state.isDemoMode -> "模拟骑行" to DashColors.Purple
        state.activeTelemetrySource == TelemetrySource.EXTERNAL_CONTROLLER && state.controllerState.isConnected ->
            state.externalControllerConfig.kind.shortBadge to DashColors.Cyan
        state.activeTelemetrySource == TelemetrySource.VEHICLE_BLE && state.bleState.isConnected ->
            "车辆蓝牙" to DashColors.Cyan
        else -> "手机定位" to DashColors.Green
    }

    BackHandler(enabled = true) {
        if (isTouchLocked) {
            showLockHint = true
            interactionTick++
        } else {
            onExit()
        }
    }

    LaunchedEffect(showControls, isTouchLocked, navigationSheetOpen, interactionTick) {
        if (showControls && !isTouchLocked && !navigationSheetOpen) {
            delay(3500L)
            showControls = false
        }
    }

    LaunchedEffect(showLockHint, isTouchLocked, interactionTick) {
        if (showLockHint && isTouchLocked) {
            delay(2600L)
            showLockHint = false
        }
    }

    val cutoutInsets = WindowInsets.displayCutout
    val navBarInsets = WindowInsets.navigationBars

    BoxWithConstraints(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black)
    ) {
        val fullW = with(density) { maxWidth.toPx() }.toDouble().coerceAtLeast(1.0)
        val fullH = with(density) { maxHeight.toPx() }.toDouble().coerceAtLeast(1.0)
        val cutoutLeft = cutoutInsets.getLeft(density, layoutDirection).toDouble()
        val cutoutRight = cutoutInsets.getRight(density, layoutDirection).toDouble()
        val cutoutTop = cutoutInsets.getTop(density).toDouble()
        val cutoutBottom = maxOf(
            cutoutInsets.getBottom(density).toDouble(),
            navBarInsets.getBottom(density).toDouble() * 0.5
        )

        LaunchedEffect(fullW, fullH, cutoutLeft, cutoutRight, cutoutTop, cutoutBottom, state.phoneDashboardHiDPIEnabled) {
            val landscapeW = maxOf(fullW, fullH)
            val landscapeH = minOf(fullW, fullH)
            val isLandscape = fullW >= fullH
            val profile = DashScreenProfile.phoneFullScreen(
                aspectRatio = landscapeW / landscapeH.coerceAtLeast(1.0),
                leftSafeFraction = if (isLandscape) cutoutLeft / landscapeW else 0.0,
                rightSafeFraction = if (isLandscape) cutoutRight / landscapeW else 0.0,
                topSafeFraction = if (isLandscape) cutoutTop / landscapeH else 0.0,
                bottomSafeFraction = if (isLandscape) cutoutBottom / landscapeH else 0.0,
                targetPixelHeight = if (state.phoneDashboardHiDPIEnabled) landscapeH else null
            )
            runtime.updatePhoneDashboardProfile(profile)
        }

        Box(
            modifier = Modifier
                .fillMaxSize()
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null
                ) {
                    if (isTouchLocked) {
                        showLockHint = true
                        interactionTick++
                    } else {
                        showControls = !showControls
                        if (showControls) interactionTick++
                    }
                },
            contentAlignment = Alignment.Center
        ) {
            val current = bmp
            if (current != null) {
                Image(
                    bitmap = current.asImageBitmap(),
                    contentDescription = "手机全屏仪表",
                    contentScale = ContentScale.Fit,
                    filterQuality = FilterQuality.High,
                    modifier = Modifier.fillMaxSize()
                )
            } else {
                CircularProgressIndicator(
                    color = DashColors.Cyan,
                    strokeWidth = 2.5.dp,
                    modifier = Modifier.size(30.dp)
                )
            }
        }

        AnimatedVisibility(
            visible = showControls && !isTouchLocked,
            enter = fadeIn(),
            exit = fadeOut(),
            modifier = Modifier
                .fillMaxSize()
                .safeDrawingPadding()
        ) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(horizontal = 14.dp, vertical = 10.dp)
            ) {
                // Top riding HUD bar
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .align(Alignment.TopCenter),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    HudPillButton(
                        onClick = onExit,
                        content = {
                            Icon(
                                Icons.Default.Close,
                                contentDescription = "退出全屏",
                                tint = Color.White,
                                modifier = Modifier.size(15.dp)
                            )
                            Text(
                                "退出全屏",
                                color = Color.White,
                                fontSize = 13.sp,
                                fontWeight = FontWeight.SemiBold
                            )
                        }
                    )

                    Surface(
                        shape = DashShapes.Pill,
                        color = Color.Black.copy(alpha = 0.58f)
                    ) {
                        Row(
                            modifier = Modifier.padding(horizontal = 11.dp, vertical = 7.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            Box(
                                modifier = Modifier
                                    .size(7.dp)
                                    .clip(CircleShape)
                                    .background(sourceColor)
                            )
                            Text(
                                sourceLabel,
                                color = Color.White.copy(alpha = 0.92f),
                                fontSize = 12.sp,
                                fontWeight = FontWeight.SemiBold
                            )
                            if (state.isStreamingToNinebot) {
                                Text(
                                    "· 投屏中",
                                    color = DashColors.Cyan,
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.SemiBold
                                )
                            }
                        }
                    }

                    Spacer(modifier = Modifier.weight(1f))

                    if (!state.isStreamingToNinebot) {
                        val hiDpi = state.phoneDashboardHiDPIEnabled
                        HudPillButton(
                            onClick = {
                                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                runtime.setPhoneDashboardHiDPIEnabled(!hiDpi)
                                interactionTick++
                            },
                            content = {
                                Icon(
                                    if (hiDpi) Icons.Default.AutoAwesome else Icons.Default.BatterySaver,
                                    contentDescription = if (hiDpi) "原生高清" else "1x 省电",
                                    tint = if (hiDpi) DashColors.Cyan else Color.White,
                                    modifier = Modifier.size(15.dp)
                                )
                                Text(
                                    if (hiDpi) "原生高清" else "1x 省电",
                                    color = if (hiDpi) DashColors.Cyan else Color.White,
                                    fontSize = 13.sp,
                                    fontWeight = FontWeight.SemiBold
                                )
                            }
                        )
                    }

                    HudPillButton(
                        onClick = {
                            interactionTick++
                            onOpenNavigation()
                        },
                        content = {
                            Icon(
                                Icons.Default.Navigation,
                                contentDescription = "导航",
                                tint = if (isNavigating) DashColors.Cyan else Color.White,
                                modifier = Modifier.size(15.dp)
                            )
                            Text(
                                if (isNavigating) "导航中" else "导航",
                                color = if (isNavigating) DashColors.Cyan else Color.White,
                                fontSize = 13.sp,
                                fontWeight = FontWeight.SemiBold
                            )
                        }
                    )

                    HudPillButton(
                        onClick = {
                            haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                            isTouchLocked = true
                            showControls = false
                            showLockHint = true
                            interactionTick++
                        },
                        content = {
                            Icon(
                                Icons.Default.Lock,
                                contentDescription = "防误触",
                                tint = Color.White,
                                modifier = Modifier.size(15.dp)
                            )
                            Text(
                                "防误触",
                                color = Color.White,
                                fontSize = 13.sp,
                                fontWeight = FontWeight.SemiBold
                            )
                        }
                    )
                }

                // Bottom quick theme switcher bar
                val listState = rememberLazyListState()
                val activeId = state.activeThemeDescriptor.id
                val selectedIndex = orderedThemes.indexOfFirst { it.id == activeId }.coerceAtLeast(0)
                LaunchedEffect(selectedIndex) {
                    listState.animateScrollToItem(selectedIndex)
                }

                fun stepTheme(delta: Int) {
                    if (orderedThemes.isEmpty()) return
                    val nextIdx = (selectedIndex + delta + orderedThemes.size) % orderedThemes.size
                    haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                    runtime.selectThemeSelection(orderedThemes[nextIdx].selection)
                    interactionTick++
                }

                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .align(Alignment.BottomCenter),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Surface(
                        shape = CircleShape,
                        color = Color.Black.copy(alpha = 0.66f),
                        border = BorderStroke(0.8.dp, Color.White.copy(alpha = 0.22f)),
                        modifier = Modifier
                            .size(34.dp)
                            .clip(CircleShape)
                            .clickable { stepTheme(-1) }
                    ) {
                        Box(contentAlignment = Alignment.Center, modifier = Modifier.fillMaxSize()) {
                            Icon(
                                Icons.AutoMirrored.Filled.KeyboardArrowLeft,
                                contentDescription = "上一个主题",
                                tint = Color.White,
                                modifier = Modifier.size(18.dp)
                            )
                        }
                    }

                    LazyRow(
                        state = listState,
                        modifier = Modifier.weight(1f),
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        items(orderedThemes, key = { it.id }) { item ->
                            val selected = item.id == activeId
                            val isFav = item.id in favoriteIdSet
                            Row(
                                modifier = Modifier
                                    .clip(DashShapes.Pill)
                                    .background(if (selected) DashColors.Cyan else Color.Black.copy(alpha = 0.64f))
                                    .border(
                                        width = 0.8.dp,
                                        color = if (selected) DashColors.Cyan else Color.White.copy(alpha = 0.20f),
                                        shape = DashShapes.Pill
                                    )
                                    .clickable {
                                        haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                        runtime.selectThemeSelection(item.selection)
                                        interactionTick++
                                    }
                                    .padding(horizontal = 11.dp, vertical = 7.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(4.dp)
                            ) {
                                if (isFav) {
                                    Icon(
                                        Icons.Default.Star,
                                        contentDescription = null,
                                        tint = if (selected) Color.Black else DashColors.Amber,
                                        modifier = Modifier.size(11.dp)
                                    )
                                }
                                Text(
                                    item.displayName,
                                    color = if (selected) Color.Black else Color.White.copy(alpha = 0.92f),
                                    fontSize = 12.5.sp,
                                    fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium,
                                    maxLines = 1
                                )
                            }
                        }
                    }

                    Surface(
                        shape = CircleShape,
                        color = Color.Black.copy(alpha = 0.66f),
                        border = BorderStroke(0.8.dp, Color.White.copy(alpha = 0.22f)),
                        modifier = Modifier
                            .size(34.dp)
                            .clip(CircleShape)
                            .clickable { stepTheme(1) }
                    ) {
                        Box(contentAlignment = Alignment.Center, modifier = Modifier.fillMaxSize()) {
                            Icon(
                                Icons.AutoMirrored.Filled.KeyboardArrowRight,
                                contentDescription = "下一个主题",
                                tint = Color.White,
                                modifier = Modifier.size(18.dp)
                            )
                        }
                    }
                }
            }
        }

        AnimatedVisibility(
            visible = isTouchLocked && showLockHint,
            enter = fadeIn(),
            exit = fadeOut(),
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .safeDrawingPadding()
                .padding(bottom = 14.dp)
        ) {
            Row(
                modifier = Modifier
                    .clip(DashShapes.Pill)
                    .background(Color.Black.copy(alpha = 0.78f))
                    .border(1.dp, DashColors.Amber.copy(alpha = 0.55f), DashShapes.Pill)
                    .combinedClickable(
                        onClick = { interactionTick++ },
                        onLongClick = {
                            haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                            isTouchLocked = false
                            showLockHint = false
                            showControls = true
                            interactionTick++
                        }
                    )
                    .padding(horizontal = 16.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(7.dp)
            ) {
                Icon(
                    Icons.Default.Lock,
                    contentDescription = "长按解锁",
                    tint = DashColors.Amber,
                    modifier = Modifier.size(14.dp)
                )
                Text(
                    "防误触已锁定 · 长按此处解锁",
                    color = Color.White,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.SemiBold
                )
            }
        }
    }
}

@Composable
private fun HudPillButton(
    onClick: () -> Unit,
    content: @Composable () -> Unit
) {
    Row(
        modifier = Modifier
            .clip(DashShapes.Pill)
            .background(Color.Black.copy(alpha = 0.66f))
            .border(0.8.dp, Color.White.copy(alpha = 0.22f), DashShapes.Pill)
            .clickable(onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        content()
    }
}
