// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.ui

import android.graphics.Paint
import android.graphics.Typeface
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.ExpandLess
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material.icons.filled.Flag
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.Key
import androidx.compose.material.icons.filled.Map
import androidx.compose.material.icons.filled.Navigation
import androidx.compose.material.icons.filled.Place
import androidx.compose.material.icons.filled.RadioButtonUnchecked
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Visibility
import androidx.compose.material.icons.filled.VisibilityOff
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.material3.Slider
import com.zyfzsi.ninebotdash.core.navigation.NavigationGeoPoint
import com.zyfzsi.ninebotdash.core.navigation.NavigationPOI
import com.zyfzsi.ninebotdash.core.navigation.NavigationRoute
import com.zyfzsi.ninebotdash.core.navigation.NavigationStatus
import com.zyfzsi.ninebotdash.core.navigation.NavigationTravelMode
import com.zyfzsi.ninebotdash.core.navigation.VoiceAnnounceDensity
import com.zyfzsi.ninebotdash.core.telemetry.DashboardTheme
import com.zyfzsi.ninebotdash.service.DashboardUiState
import kotlinx.coroutines.delay
import java.util.Locale
import kotlin.math.PI
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun NavigationSheet(
    state: DashboardUiState,
    onDismiss: () -> Unit,
    onSaveAndValidateKey: (String, (Boolean) -> Unit) -> Unit,
    onClearKey: () -> Unit,
    onTravelModeChange: (NavigationTravelMode) -> Unit,
    onMotorcycleAvoidHighwayChange: (Boolean) -> Unit = {},
    onSimpleModeChange: (Boolean) -> Unit,
    onDarkMapBackdropChange: (Boolean) -> Unit,
    onNorthUpChange: (Boolean) -> Unit = {},
    onDemoNavigationChange: (Boolean) -> Unit = {},
    onSearchSuggestions: (String) -> Unit,
    onSearchPlaces: (String) -> Unit,
    onClearSearch: (Boolean) -> Unit,
    onPreviewRoutes: (NavigationPOI) -> Unit = {},
    onSelectCandidateRoute: (Int) -> Unit = {},
    onClearCandidateRoutes: () -> Unit = {},
    onConfirmCandidateRoute: () -> Boolean = { false },
    onStartNavigation: (NavigationPOI, Boolean) -> Unit,
    onStopNavigation: () -> Unit,
    onClearRecentDestinations: () -> Unit,
    onVoiceEnabledChange: (Boolean) -> Unit = {},
    onVoiceVolumeChange: (Float) -> Unit = {},
    onVoiceRateChange: (Float) -> Unit = {},
    onVoiceDensityChange: (VoiceAnnounceDensity) -> Unit = {},
    onPlayVoiceSample: () -> Unit = {},
    onSwitchToNavTheme: () -> Unit,
    onOpenAmapConsole: () -> Unit
) {
    var searchQuery by remember { mutableStateOf("") }
    var keyDraft by remember { mutableStateOf("") }
    var showKeyPlain by remember { mutableStateOf(false) }
    var expandKeySection by remember { mutableStateOf(!state.amapKeyConfigured) }

    var lastSubmittedQuery by remember { mutableStateOf("") }

    LaunchedEffect(searchQuery, state.amapKeyConfigured) {
        val cleaned = searchQuery.trim()
        if (cleaned.isEmpty()) {
            lastSubmittedQuery = ""
            onClearSearch(true)
            return@LaunchedEffect
        }
        if (!state.amapKeyConfigured || cleaned.length < 2) {
            onClearSearch(false)
            return@LaunchedEffect
        }
        if (cleaned == lastSubmittedQuery) return@LaunchedEffect
        delay(380L)
        onSearchSuggestions(cleaned)
    }

    ModalBottomSheet(
        onDismissRequest = {
            onClearSearch(false)
            if (state.isLoadingCandidateRoutes) {
                onClearCandidateRoutes()
            }
            onDismiss()
        },
        containerColor = DashColors.BgObsidian
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 16.dp, vertical = 8.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                Text("高德骑行导航", color = Color.White, fontWeight = FontWeight.Bold, fontSize = 18.sp, modifier = Modifier.weight(1f))
                TextButton(onClick = onDismiss) {
                    Text("完成", color = DashColors.Cyan, fontWeight = FontWeight.Bold)
                }
            }

            if (state.isDemoMode) {
                DashCard {
                    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text("模拟导航路线演示", color = DashColors.Cyan, fontWeight = FontWeight.Bold, fontSize = 13.5.sp)
                            Text("离线实时预览组件动态插拔与整页弹性重排", color = DashColors.TextSecondary, fontSize = 12.sp)
                        }
                        Switch(
                            checked = state.demoNavigationEnabled,
                            onCheckedChange = onDemoNavigationChange
                        )
                    }
                }
            }

            if (state.isNavigationActive) {
                DashCard {
                    Text("当前导航", color = DashColors.Cyan, fontWeight = FontWeight.Bold, fontSize = 13.sp)
                    Spacer(Modifier.height(6.dp))
                    Text(
                        state.navHudState.destinationName.ifEmpty { "目的地" },
                        color = Color.White,
                        fontWeight = FontWeight.Bold,
                        fontSize = 15.sp
                    )
                    Spacer(Modifier.height(2.dp))
                    Text(
                        state.navigationSummaryLine,
                        color = if (state.navHudState.status == NavigationStatus.REROUTING) DashColors.Amber else DashColors.TextSecondary,
                        fontSize = 12.5.sp,
                        fontFamily = FontFamily.Monospace
                    )
                    Spacer(Modifier.height(10.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                        if (!state.activeThemeDescriptor.capabilities.supportsNavigation) {
                            Button(
                                onClick = {
                                    onSwitchToNavTheme()
                                    onDismiss()
                                },
                                colors = ButtonDefaults.buttonColors(containerColor = DashColors.Cyan, contentColor = Color.Black),
                                modifier = Modifier.weight(1f)
                            ) {
                                Icon(Icons.Default.Map, contentDescription = null, modifier = Modifier.size(16.dp))
                                Spacer(Modifier.width(4.dp))
                                Text("切换战机导航", fontWeight = FontWeight.Bold, fontSize = 12.5.sp)
                            }
                        }
                        OutlinedButton(
                            onClick = onStopNavigation,
                            modifier = Modifier.weight(1f)
                        ) {
                            Text("结束导航", color = DashColors.Red, fontWeight = FontWeight.Bold, fontSize = 12.5.sp)
                        }
                    }
                }
            }

            // Multi-route comparison & selection card (up to 3 options)
            state.navCandidateDestination?.let { dest ->
                DashCard {
                    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                        Text(
                            if (state.navCandidateRoutes.size > 1) {
                                "选择路线方案（共 ${state.navCandidateRoutes.size} 条）"
                            } else {
                                "路线方案确认"
                            },
                            color = DashColors.Cyan,
                            fontWeight = FontWeight.Bold,
                            fontSize = 13.sp,
                            modifier = Modifier.weight(1f)
                        )
                        TextButton(onClick = onClearCandidateRoutes) {
                            Text("重新选点", color = DashColors.TextSecondary, fontSize = 12.sp)
                        }
                    }

                    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                        Icon(Icons.Default.Flag, contentDescription = null, tint = DashColors.Cyan, modifier = Modifier.size(18.dp))
                        Spacer(Modifier.width(8.dp))
                        Column(modifier = Modifier.weight(1f)) {
                            Text(dest.name, color = Color.White, fontWeight = FontWeight.Bold, fontSize = 14.5.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Text(dest.subtitle, color = DashColors.TextSecondary, fontSize = 11.5.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        }
                        Spacer(Modifier.width(8.dp))
                        Pill(state.navTravelMode.shortLabel, DashColors.Cyan)
                    }

                    Spacer(Modifier.height(10.dp))

                    if (state.isLoadingCandidateRoutes) {
                        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(vertical = 8.dp)) {
                            CircularProgressIndicator(modifier = Modifier.size(18.dp), strokeWidth = 2.dp, color = DashColors.Cyan)
                            Spacer(Modifier.width(10.dp))
                            Text(
                                "正在规划${state.navTravelMode.displayName}路线（最多 3 条方案）…",
                                color = DashColors.TextSecondary,
                                fontSize = 12.5.sp
                            )
                        }
                    } else if (state.navCandidateRoutes.isNotEmpty()) {
                        val routes = state.navCandidateRoutes
                        val selectedIdx = state.navSelectedCandidateIndex.coerceIn(0, routes.lastIndex)
                        val labels = remember(routes) { NavigationRoute.assignCandidateLabels(routes) }

                        if (routes[selectedIdx].usedLongDistanceFallback) {
                            Text(
                                "超出${state.navTravelMode.shortLabel}单次规划上限，已自动切换为不走高速远距离路线（请注意限行标志）",
                                color = DashColors.Amber,
                                fontSize = 11.5.sp
                            )
                            Spacer(Modifier.height(8.dp))
                        }

                        RouteOptionsOverviewMap(
                            routes = routes,
                            selectedIndex = selectedIdx,
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(152.dp)
                        )

                        Spacer(Modifier.height(10.dp))

                        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            routes.forEachIndexed { idx, route ->
                                val isSel = idx == selectedIdx
                                val borderColor = if (isSel) DashColors.Cyan.copy(alpha = 0.7f) else DashColors.CardBorder
                                val bgColor = if (isSel) DashColors.Cyan.copy(alpha = 0.10f) else DashColors.BgObsidian.copy(alpha = 0.65f)
                                val metaLine = formatRouteMetaLine(route)

                                Row(
                                    verticalAlignment = Alignment.Top,
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clip(RoundedCornerShape(10.dp))
                                        .background(bgColor)
                                        .border(1.dp, borderColor, RoundedCornerShape(10.dp))
                                        .clickable { onSelectCandidateRoute(idx) }
                                        .padding(horizontal = 10.dp, vertical = 9.dp)
                                ) {
                                    Box(
                                        contentAlignment = Alignment.Center,
                                        modifier = Modifier
                                            .padding(top = 1.dp)
                                            .size(22.dp)
                                            .clip(CircleShape)
                                            .background(if (isSel) DashColors.Cyan else Color.White.copy(alpha = 0.14f))
                                    ) {
                                        Text(
                                            "${idx + 1}",
                                            color = if (isSel) Color.Black else Color.White,
                                            fontWeight = FontWeight.Bold,
                                            fontSize = 11.5.sp,
                                            fontFamily = FontFamily.Monospace
                                        )
                                    }
                                    Spacer(Modifier.width(10.dp))
                                    Column(modifier = Modifier.weight(1f)) {
                                        Row(
                                            verticalAlignment = Alignment.CenterVertically,
                                            horizontalArrangement = Arrangement.spacedBy(6.dp)
                                        ) {
                                            Box(
                                                modifier = Modifier
                                                    .clip(RoundedCornerShape(5.dp))
                                                    .background(
                                                        if (isSel) DashColors.Cyan.copy(alpha = 0.20f)
                                                        else Color.White.copy(alpha = 0.10f)
                                                    )
                                                    .padding(horizontal = 6.dp, vertical = 2.dp)
                                            ) {
                                                Text(
                                                    labels[idx],
                                                    color = if (isSel) DashColors.Cyan else DashColors.TextSecondary,
                                                    fontWeight = FontWeight.SemiBold,
                                                    fontSize = 11.sp
                                                )
                                            }
                                            Text(
                                                formatNavDuration(route.totalDurationSeconds),
                                                color = Color.White,
                                                fontWeight = FontWeight.Bold,
                                                fontSize = 14.sp,
                                                fontFamily = FontFamily.Monospace
                                            )
                                            Text(
                                                "· ${formatNavMeters(route.totalDistanceMeters)}",
                                                color = DashColors.TextSecondary,
                                                fontSize = 12.sp,
                                                fontFamily = FontFamily.Monospace
                                            )
                                        }
                                        if (metaLine.isNotEmpty()) {
                                            Spacer(Modifier.height(4.dp))
                                            Text(
                                                metaLine,
                                                color = DashColors.TextSecondary,
                                                fontSize = 11.5.sp,
                                                maxLines = 2,
                                                overflow = TextOverflow.Ellipsis
                                            )
                                        }
                                    }
                                    Spacer(Modifier.width(6.dp))
                                    Icon(
                                        if (isSel) Icons.Default.CheckCircle else Icons.Default.RadioButtonUnchecked,
                                        contentDescription = null,
                                        tint = if (isSel) DashColors.Cyan else DashColors.TextSecondary.copy(alpha = 0.55f),
                                        modifier = Modifier.padding(top = 2.dp).size(19.dp)
                                    )
                                }
                            }
                        }

                        Spacer(Modifier.height(10.dp))

                        Button(
                            onClick = {
                                if (onConfirmCandidateRoute()) {
                                    onDismiss()
                                }
                            },
                            colors = ButtonDefaults.buttonColors(containerColor = DashColors.Cyan, contentColor = Color.Black),
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            Icon(Icons.Default.Navigation, contentDescription = null, modifier = Modifier.size(16.dp))
                            Spacer(Modifier.width(6.dp))
                            Text(
                                if (routes.size > 1) "开始导航（方案 ${selectedIdx + 1}）" else "开始导航",
                                fontWeight = FontWeight.Bold
                            )
                        }
                    }
                }
            }

            // Search Destination Card
            DashCard {
                Text("搜索目的地", color = DashColors.Cyan, fontWeight = FontWeight.Bold, fontSize = 13.sp)
                Spacer(Modifier.height(8.dp))
                OutlinedTextField(
                    value = searchQuery,
                    onValueChange = {
                        searchQuery = it
                        if (it.trim().isNotEmpty() && state.navCandidateDestination != null) {
                            onClearCandidateRoutes()
                        }
                    },
                    label = { Text("输入目的地名称，如 望京SOHO") },
                    singleLine = true,
                    leadingIcon = { Icon(Icons.Default.Search, contentDescription = null, tint = DashColors.Cyan) },
                    trailingIcon = {
                        if (searchQuery.isNotEmpty()) {
                            IconButton(onClick = {
                                searchQuery = ""
                                lastSubmittedQuery = ""
                                onClearSearch(true)
                            }) {
                                Icon(Icons.Default.Close, contentDescription = "清除", tint = DashColors.TextSecondary)
                            }
                        }
                    },
                    keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                    keyboardActions = KeyboardActions(onSearch = {
                        val q = searchQuery.trim()
                        if (q.isNotEmpty() && state.amapKeyConfigured) {
                            lastSubmittedQuery = q
                            onClearCandidateRoutes()
                            onSearchPlaces(q)
                        }
                    }),
                    modifier = Modifier.fillMaxWidth()
                )
                Spacer(Modifier.height(8.dp))
                Button(
                    onClick = {
                        val q = searchQuery.trim()
                        if (q.isNotEmpty()) {
                            lastSubmittedQuery = q
                            onClearCandidateRoutes()
                            onSearchPlaces(q)
                        }
                    },
                    enabled = state.amapKeyConfigured && searchQuery.trim().isNotEmpty() && !state.isSearchingNavPoi && !state.isPlanningNavRoute && !state.isLoadingCandidateRoutes,
                    colors = ButtonDefaults.buttonColors(containerColor = DashColors.Cyan, contentColor = Color.Black),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    if (state.isSearchingNavPoi || state.isPlanningNavRoute || state.isLoadingCandidateRoutes) {
                        CircularProgressIndicator(modifier = Modifier.size(16.dp), strokeWidth = 2.dp, color = Color.Black)
                        Spacer(Modifier.width(8.dp))
                    }
                    Text(
                        if (state.isPlanningNavRoute || state.isLoadingCandidateRoutes) "正在规划${state.navTravelMode.displayName}路线…" else "搜索地点",
                        fontWeight = FontWeight.Bold
                    )
                }

                if (!state.amapKeyConfigured) {
                    Spacer(Modifier.height(6.dp))
                    Text("请先在下方配置您自己的高德地图 Key，即可搜索地点并开始导航。", color = DashColors.Amber, fontSize = 12.sp)
                }
                state.navErrorMessage?.let { err ->
                    Spacer(Modifier.height(6.dp))
                    Text(err, color = DashColors.Red, fontSize = 12.sp)
                }
                state.navInfoMessage?.let { info ->
                    Spacer(Modifier.height(6.dp))
                    Text(info, color = DashColors.Green, fontSize = 12.sp)
                }

                if (state.navSearchResults.isNotEmpty() && state.navCandidateDestination == null) {
                    Spacer(Modifier.height(10.dp))
                    Text("搜索结果（点击查看路线方案）", color = DashColors.TextSecondary, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                    Spacer(Modifier.height(4.dp))
                    state.navSearchResults.forEachIndexed { idx, poi ->
                        if (idx > 0) HorizontalDivider(color = Color.White.copy(alpha = 0.08f))
                        PoiResultRow(
                            poi = poi,
                            enabled = !state.isPlanningNavRoute && !state.isLoadingCandidateRoutes,
                            isRecent = false,
                            onClick = { onPreviewRoutes(poi) }
                        )
                    }
                } else if (state.navRecentDestinations.isNotEmpty() && state.navCandidateDestination == null && searchQuery.isBlank()) {
                    Spacer(Modifier.height(10.dp))
                    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                        Text("最近目的地", color = DashColors.TextSecondary, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
                        TextButton(onClick = onClearRecentDestinations) {
                            Text("清空", color = DashColors.TextSecondary, fontSize = 12.sp)
                        }
                    }
                    state.navRecentDestinations.forEachIndexed { idx, poi ->
                        if (idx > 0) HorizontalDivider(color = Color.White.copy(alpha = 0.08f))
                        PoiResultRow(
                            poi = poi,
                            enabled = state.amapKeyConfigured && !state.isPlanningNavRoute && !state.isLoadingCandidateRoutes,
                            isRecent = true,
                            onClick = { onPreviewRoutes(poi) }
                        )
                    }
                }
            }

            // Route & Map Backdrop Preferences
            DashCard {
                Text("路线与显示偏好", color = DashColors.Cyan, fontWeight = FontWeight.Bold, fontSize = 13.sp)
                Spacer(Modifier.height(8.dp))
                Text("导航路线档位", color = Color.White, fontSize = 13.sp)
                Spacer(Modifier.height(6.dp))
                ChipRow(
                    options = listOf(
                        NavigationTravelMode.ELECTROBIKE to "电动车★",
                        NavigationTravelMode.MOTORCYCLE to "摩托车",
                        NavigationTravelMode.BICYCLING to "自行车"
                    ),
                    selected = state.navTravelMode,
                    onSelect = onTravelModeChange
                )
                if (state.navTravelMode == NavigationTravelMode.MOTORCYCLE) {
                    Spacer(Modifier.height(10.dp))
                    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text("摩托车避开高速", color = Color.White, fontSize = 13.5.sp)
                            Text(
                                "默认不走高速公路、优先国道/省道并支持长途跨城算路；使用高德机动车道规划，请注意当地禁摩与限行标志",
                                color = DashColors.TextSecondary,
                                fontSize = 11.5.sp
                            )
                        }
                        Switch(
                            checked = state.navMotorcycleAvoidHighway,
                            onCheckedChange = onMotorcycleAvoidHighwayChange
                        )
                    }
                } else {
                    Spacer(Modifier.height(6.dp))
                    Text(
                        "电动车/自行车档位若遇超远距离超出高德单次骑行上限，将自动切换为不走高速远距离路线",
                        color = DashColors.TextSecondary,
                        fontSize = 11.5.sp
                    )
                }
                Spacer(Modifier.height(10.dp))
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text("简易导航模式", color = Color.White, fontSize = 13.5.sp)
                        Text("仅显示超大转向箭头与剩余距离，适合小屏或强光下快速查看", color = DashColors.TextSecondary, fontSize = 11.5.sp)
                    }
                    Switch(checked = state.navSimpleModeEnabled, onCheckedChange = onSimpleModeChange)
                }
                Spacer(Modifier.height(10.dp))
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            "显示暗黑街道底图",
                            color = if (state.navSimpleModeEnabled) DashColors.TextSecondary else Color.White,
                            fontSize = 13.5.sp
                        )
                        Text(
                            if (state.navSimpleModeEnabled) "关闭简易导航模式后可显示街道底图" else "联网时加载暗黑风格实时街道底图，断网或信号弱时自动切换为路线图",
                            color = DashColors.TextSecondary,
                            fontSize = 11.5.sp
                        )
                    }
                    Switch(
                        checked = state.navDarkMapBackdropEnabled,
                        onCheckedChange = onDarkMapBackdropChange,
                        enabled = !state.navSimpleModeEnabled
                    )
                }
                Spacer(Modifier.height(10.dp))
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text("北向朝上", color = Color.White, fontSize = 13.5.sp)
                        Text(
                            if (state.navNorthUp) "地图固定正北朝上，自车箭头随实际骑行方向旋转" else "车头朝上（默认）：地图随骑行方向旋转，前进方向始终朝上",
                            color = DashColors.TextSecondary,
                            fontSize = 11.5.sp
                        )
                    }
                    Switch(
                        checked = state.navNorthUp,
                        onCheckedChange = onNorthUpChange
                    )
                }
            }

            // Navigation Voice Settings
            DashCard {
                Text("导航语音播报", color = Color.White, fontWeight = FontWeight.Bold, fontSize = 13.5.sp)
                Spacer(Modifier.height(8.dp))

                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text("语音播报", color = Color.White, fontSize = 13.5.sp)
                        Text(
                            "转向与到达提示，默认关闭",
                            color = DashColors.TextSecondary,
                            fontSize = 11.5.sp
                        )
                    }
                    Switch(checked = state.navVoiceEnabled, onCheckedChange = onVoiceEnabledChange)
                }

                if (state.navVoiceEnabled) {
                    Spacer(Modifier.height(12.dp))
                    Column {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text("播报音量", color = DashColors.TextSecondary, fontSize = 12.sp)
                            Spacer(Modifier.weight(1f))
                            Text("${(state.navVoiceVolume * 100).toInt()}%",
                                color = DashColors.Cyan, fontSize = 12.sp)
                        }
                        Slider(
                            value = state.navVoiceVolume,
                            onValueChange = onVoiceVolumeChange,
                            valueRange = 0.3f..1.0f
                        )
                    }

                    Spacer(Modifier.height(6.dp))
                    Column {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text("播报语速", color = DashColors.TextSecondary, fontSize = 12.sp)
                            Spacer(Modifier.weight(1f))
                            Text(
                                String.format(Locale.US, "%.2fx", state.navVoiceRate * 2f),
                                color = DashColors.Cyan,
                                fontSize = 12.sp
                            )
                        }
                        Slider(
                            value = state.navVoiceRate,
                            onValueChange = onVoiceRateChange,
                            valueRange = 0.42f..0.60f
                        )
                    }

                    Spacer(Modifier.height(10.dp))
                    Text("播报密度", color = DashColors.TextSecondary, fontSize = 12.sp)
                    Spacer(Modifier.height(4.dp))
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        VoiceAnnounceDensity.entries.forEach { density ->
                            val selected = state.navVoiceDensity == density
                            val bg = if (selected) DashColors.Cyan.copy(alpha = 0.18f) else Color.Transparent
                            val border = if (selected) DashColors.Cyan else DashColors.TextSecondary.copy(alpha = 0.3f)
                            Box(
                                modifier = Modifier
                                    .weight(1f)
                                    .background(bg, RoundedCornerShape(8.dp))
                                    .border(1.dp, border, RoundedCornerShape(8.dp))
                                    .clickable { onVoiceDensityChange(density) }
                                    .padding(vertical = 8.dp),
                                contentAlignment = Alignment.Center
                            ) {
                                Text(
                                    density.displayName,
                                    color = if (selected) DashColors.Cyan else DashColors.TextSecondary,
                                    fontSize = 12.sp
                                )
                            }
                        }
                    }
                    Spacer(Modifier.height(4.dp))
                    Text(
                        state.navVoiceDensity.summary,
                        color = DashColors.TextSecondary,
                        fontSize = 11.5.sp
                    )

                    Spacer(Modifier.height(10.dp))
                    TextButton(onClick = onPlayVoiceSample) {
                        Text("试听播报", color = DashColors.Cyan, fontSize = 13.sp)
                    }
                }
            }

            // User-Provided Amap Key Setup
            DashCard {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable { expandKeySection = !expandKeySection }
                ) {
                    Icon(Icons.Default.Key, contentDescription = null, tint = DashColors.Cyan, modifier = Modifier.size(18.dp))
                    Spacer(Modifier.width(8.dp))
                    Column(modifier = Modifier.weight(1f)) {
                        Text("高德地图 Key 配置", color = Color.White, fontWeight = FontWeight.Bold, fontSize = 13.5.sp)
                        Text(
                            if (state.amapKeyConfigured) "已配置（${state.amapKeyMasked}）" else "尚未配置，点击展开填写",
                            color = if (state.amapKeyConfigured) DashColors.Green else DashColors.Amber,
                            fontSize = 12.sp,
                            fontFamily = FontFamily.Monospace
                        )
                    }
                    Icon(
                        if (expandKeySection) Icons.Default.ExpandLess else Icons.Default.ExpandMore,
                        contentDescription = null,
                        tint = DashColors.TextSecondary
                    )
                }

                if (expandKeySection) {
                    Spacer(Modifier.height(10.dp))
                    OutlinedTextField(
                        value = keyDraft,
                        onValueChange = { keyDraft = it },
                        label = { Text("粘贴您的高德地图 Key") },
                        singleLine = true,
                        visualTransformation = if (showKeyPlain) VisualTransformation.None else PasswordVisualTransformation(),
                        trailingIcon = {
                            IconButton(onClick = { showKeyPlain = !showKeyPlain }) {
                                Icon(
                                    if (showKeyPlain) Icons.Default.VisibilityOff else Icons.Default.Visibility,
                                    contentDescription = "显示或隐藏",
                                    tint = DashColors.TextSecondary
                                )
                            }
                        },
                        modifier = Modifier.fillMaxWidth()
                    )
                    Spacer(Modifier.height(8.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                        Button(
                            onClick = {
                                val toSave = keyDraft
                                onSaveAndValidateKey(toSave) { ok ->
                                    if (ok) {
                                        keyDraft = ""
                                        expandKeySection = false
                                    }
                                }
                            },
                            enabled = keyDraft.trim().isNotEmpty() && !state.isValidatingAmapKey,
                            colors = ButtonDefaults.buttonColors(containerColor = DashColors.Cyan, contentColor = Color.Black),
                            modifier = Modifier.weight(1f)
                        ) {
                            if (state.isValidatingAmapKey) {
                                CircularProgressIndicator(modifier = Modifier.size(15.dp), strokeWidth = 2.dp, color = Color.Black)
                                Spacer(Modifier.width(6.dp))
                            }
                            Text(if (state.isValidatingAmapKey) "验证中…" else "保存并验证 Key", fontWeight = FontWeight.Bold, fontSize = 12.5.sp)
                        }
                        if (state.amapKeyConfigured) {
                            OutlinedButton(onClick = {
                                onClearKey()
                                keyDraft = ""
                            }) {
                                Text("清除", color = DashColors.Red, fontSize = 12.5.sp)
                            }
                        }
                    }

                    Spacer(Modifier.height(10.dp))
                    Text("如何准备自己的高德地图 Key（免费）：", color = Color.White, fontWeight = FontWeight.SemiBold, fontSize = 12.sp)
                    Spacer(Modifier.height(4.dp))
                    Text(
                        "1. 前往高德开放平台控制台，完成个人实名认证并创建应用；\n" +
                            "2. 点击添加 Key，服务平台务必选择「Web服务」；\n" +
                            "3. 复制生成的 Key 粘贴到上方保存即可（密钥加密保存在本机，仅在使用高德地图服务时发送给高德）。",
                        color = DashColors.TextSecondary,
                        fontSize = 11.5.sp,
                        lineHeight = 17.sp
                    )
                    Spacer(Modifier.height(6.dp))
                    OutlinedButton(onClick = onOpenAmapConsole, modifier = Modifier.fillMaxWidth()) {
                        Text("打开高德开放平台控制台", color = DashColors.Cyan, fontSize = 12.5.sp)
                    }
                }
            }

            Spacer(Modifier.height(20.dp))
        }
    }
}

@Composable
private fun PoiResultRow(
    poi: NavigationPOI,
    enabled: Boolean,
    isRecent: Boolean,
    onClick: () -> Unit
) {
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier
            .fillMaxWidth()
            .clickable(enabled = enabled, onClick = onClick)
            .padding(vertical = 10.dp)
    ) {
        Icon(
            if (isRecent) Icons.Default.History else Icons.Default.Place,
            contentDescription = null,
            tint = if (isRecent) DashColors.TextSecondary else DashColors.Cyan,
            modifier = Modifier.size(20.dp)
        )
        Spacer(Modifier.width(10.dp))
        Column(modifier = Modifier.weight(1f)) {
            Text(poi.name, color = Color.White, fontWeight = FontWeight.SemiBold, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(poi.subtitle, color = DashColors.TextSecondary, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        poi.distanceMeters?.let { d ->
            Spacer(Modifier.width(8.dp))
            val label = if (d < 1000.0) "${d.roundToInt()}m" else String.format(Locale.US, "%.1fkm", d / 1000.0)
            Text(label, color = DashColors.Cyan, fontSize = 12.sp, fontFamily = FontFamily.Monospace)
        }
    }
}

private fun formatNavMeters(meters: Double): String =
    if (meters < 1000.0) "${meters.roundToInt()}m" else String.format(Locale.US, "%.1fkm", meters / 1000.0)

private fun formatNavDuration(seconds: Double): String {
    val mins = max(1, ceil(max(0.0, seconds) / 60.0).toInt())
    if (mins >= 60) {
        val h = mins / 60
        val m = mins % 60
        return if (m == 0) "${h}小时" else "${h}小时${m}分"
    }
    return "${mins}分钟"
}

private fun formatRouteMetaLine(route: NavigationRoute): String {
    val parts = ArrayList<String>(3)
    val lights = route.trafficLightsCount
    if (lights != null && lights > 0) {
        parts.add("红绿灯 $lights 个")
    }
    val tolls = route.tollsYuan
    if (tolls != null && tolls >= 0.5) {
        parts.add("约收费 ¥${tolls.roundToInt()}")
    }
    if (route.viaRoadsSummary.isNotEmpty()) {
        parts.add("途经 ${route.viaRoadsSummary}")
    }
    return parts.joinToString(" · ")
}

/** Lightweight zero-API-cost vector comparison preview for up to 3 Amap candidate routes. */
@Composable
private fun RouteOptionsOverviewMap(
    routes: List<NavigationRoute>,
    selectedIndex: Int,
    modifier: Modifier = Modifier
) {
    val sampled = remember(routes) { routes.map { it.sampledOverviewPoints(maxPoints = 140) } }
    Canvas(
        modifier = modifier
            .clip(RoundedCornerShape(12.dp))
            .background(Color(0xFF0D121C))
            .border(1.dp, Color.White.copy(alpha = 0.12f), RoundedCornerShape(12.dp))
    ) {
        val w = size.width
        val h = size.height
        val gridColor = Color.White.copy(alpha = 0.06f)
        for (i in 1 until 6) {
            val x = w * i / 6f
            drawLine(gridColor, Offset(x, 0f), Offset(x, h), strokeWidth = 1f)
        }
        for (j in 1 until 4) {
            val y = h * j / 4f
            drawLine(gridColor, Offset(0f, y), Offset(w, y), strokeWidth = 1f)
        }

        val allPoints = sampled.flatten()
        val firstPt = allPoints.firstOrNull() ?: return@Canvas
        var minLat = firstPt.latitude
        var maxLat = firstPt.latitude
        var minLng = firstPt.longitude
        var maxLng = firstPt.longitude
        for (p in allPoints) {
            if (p.latitude < minLat) minLat = p.latitude
            if (p.latitude > maxLat) maxLat = p.latitude
            if (p.longitude < minLng) minLng = p.longitude
            if (p.longitude > maxLng) maxLng = p.longitude
        }

        val midLat = (minLat + maxLat) * 0.5
        val cosLat = max(0.15, cos(midLat * PI / 180.0))
        val spanX = max(1e-5, (maxLng - minLng) * cosLat)
        val spanY = max(1e-5, maxLat - minLat)
        val pad = 22.dp.toPx()
        val availW = max(10f, w - pad * 2f)
        val availH = max(10f, h - pad * 2f)
        val scale = min(availW / spanX.toFloat(), availH / spanY.toFloat())
        val usedW = spanX.toFloat() * scale
        val usedH = spanY.toFloat() * scale
        val offsetX = (w - usedW) * 0.5f
        val offsetY = (h - usedH) * 0.5f

        fun project(pt: NavigationGeoPoint): Offset {
            val x = offsetX + ((pt.longitude - minLng) * cosLat).toFloat() * scale
            val y = offsetY + (maxLat - pt.latitude).toFloat() * scale
            return Offset(x, y)
        }

        val projected = sampled.map { list -> list.map(::project) }
        val safeSel = selectedIndex.coerceIn(0, max(0, projected.lastIndex))

        fun buildPath(pts: List<Offset>): Path {
            val path = Path()
            pts.forEachIndexed { i, p ->
                if (i == 0) path.moveTo(p.x, p.y) else path.lineTo(p.x, p.y)
            }
            return path
        }

        // Draw unselected routes first
        projected.forEachIndexed { idx, pts ->
            if (idx != safeSel && pts.size >= 2) {
                drawPath(
                    path = buildPath(pts),
                    color = Color(0xFF8FAAC9).copy(alpha = 0.45f),
                    style = Stroke(width = 2.8.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round)
                )
            }
        }

        // Draw selected route on top with subtle glow
        if (safeSel in projected.indices && projected[safeSel].size >= 2) {
            val selPath = buildPath(projected[safeSel])
            drawPath(
                path = selPath,
                color = DashColors.Cyan.copy(alpha = 0.28f),
                style = Stroke(width = 8.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round)
            )
            drawPath(
                path = selPath,
                color = DashColors.Cyan,
                style = Stroke(width = 3.4.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round)
            )
        }

        val labelPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            textAlign = Paint.Align.CENTER
            typeface = Typeface.DEFAULT_BOLD
        }

        // Draw numbered route pills when multiple routes exist
        if (projected.size > 1) {
            val order = projected.indices.filter { it != safeSel } + listOf(safeSel)
            for (idx in order) {
                val pts = projected[idx]
                if (pts.size < 2) continue
                val anchor = bestSeparatedPoint(idx, projected)
                val isSel = idx == safeSel
                val radius = (if (isSel) 9.5f else 8.0f).dp.toPx()
                drawCircle(
                    color = if (isSel) DashColors.Cyan else Color(0xFF28384D),
                    radius = radius,
                    center = anchor
                )
                drawCircle(
                    color = Color.White.copy(alpha = if (isSel) 0.95f else 0.45f),
                    radius = radius,
                    center = anchor,
                    style = Stroke(width = 1.2.dp.toPx())
                )
                labelPaint.color = (if (isSel) Color.Black else Color.White.copy(alpha = 0.85f)).toArgb()
                labelPaint.textSize = (if (isSel) 10f else 9f).sp.toPx()
                val fm = labelPaint.fontMetrics
                val baseline = anchor.y - (fm.ascent + fm.descent) * 0.5f
                drawContext.canvas.nativeCanvas.drawText("${idx + 1}", anchor.x, baseline, labelPaint)
            }
        }

        // Draw origin (green) and destination (coral-red) markers
        val selPts = projected.getOrNull(safeSel) ?: projected.firstOrNull()
        if (selPts != null && selPts.size >= 2) {
            val drawEndpoint = { pt: Offset, fillColor: Color, glyph: String ->
                val r = 9.dp.toPx()
                drawCircle(color = fillColor, radius = r, center = pt)
                drawCircle(color = Color.White, radius = r, center = pt, style = Stroke(width = 1.6.dp.toPx()))
                labelPaint.color = Color.White.toArgb()
                labelPaint.textSize = 9.sp.toPx()
                val fm = labelPaint.fontMetrics
                val baseline = pt.y - (fm.ascent + fm.descent) * 0.5f
                drawContext.canvas.nativeCanvas.drawText(glyph, pt.x, baseline, labelPaint)
            }
            drawEndpoint(selPts.first(), Color(0xFF29C770), "起")
            drawEndpoint(selPts.last(), Color(0xFFF05248), "终")
        }
    }
}

private fun bestSeparatedPoint(routeIdx: Int, all: List<List<Offset>>): Offset {
    val pts = all[routeIdx]
    val lo = max(1, pts.size / 5)
    val hi = max(lo, min(pts.size - 2, (pts.size * 4) / 5))
    var bestPt = pts[pts.size / 2]
    var bestMinDistSq = -1f
    for (i in lo..hi) {
        val p = pts[i]
        var minDistSq = Float.MAX_VALUE
        for (otherIdx in all.indices) {
            if (otherIdx == routeIdx) continue
            val otherPts = all[otherIdx]
            val step = max(1, otherPts.size / 28)
            var j = 0
            while (j < otherPts.size) {
                val q = otherPts[j]
                val dx = p.x - q.x
                val dy = p.y - q.y
                val d2 = dx * dx + dy * dy
                if (d2 < minDistSq) minDistSq = d2
                j += step
            }
        }
        if (minDistSq > bestMinDistSq) {
            bestMinDistSq = minDistSq
            bestPt = p
        }
    }
    return bestPt
}
