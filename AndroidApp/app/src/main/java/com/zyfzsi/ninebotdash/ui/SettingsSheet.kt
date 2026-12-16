// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.ui

import android.os.Build
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.BatteryAlert
import androidx.compose.material.icons.filled.BatteryChargingFull
import androidx.compose.material.icons.filled.BatterySaver
import androidx.compose.material.icons.filled.Bluetooth
import androidx.compose.material.icons.filled.Bolt
import androidx.compose.material.icons.filled.Image
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.ContentCopy
import androidx.compose.material.icons.filled.CropFree
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.Language
import androidx.compose.material.icons.filled.LocalFireDepartment
import androidx.compose.material.icons.filled.LocationOn
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Memory
import androidx.compose.material.icons.filled.Navigation
import androidx.compose.material.icons.automirrored.filled.OpenInNew
import androidx.compose.material.icons.filled.PhonelinkLock
import androidx.compose.material.icons.filled.PlayCircle
import androidx.compose.material.icons.filled.Sensors
import androidx.compose.material.icons.filled.Shield
import androidx.compose.material.icons.filled.SystemUpdate
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.zyfzsi.ninebotdash.core.stream.NinebotDashboardModel
import com.zyfzsi.ninebotdash.core.telemetry.DashboardBrand
import com.zyfzsi.ninebotdash.core.telemetry.NitroBoostConfig
import com.zyfzsi.ninebotdash.core.telemetry.NitroColorPreset
import com.zyfzsi.ninebotdash.core.telemetry.NitroSensitivity
import com.zyfzsi.ninebotdash.core.telemetry.NitroTriggerMode
import com.zyfzsi.ninebotdash.core.whatsnew.WhatsNewCatalog
import com.zyfzsi.ninebotdash.service.DashboardUiState
import java.util.Locale
import kotlin.math.roundToInt

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SettingsSheet(
    state: DashboardUiState,
    onDismiss: () -> Unit,
    onOpenBleSettings: () -> Unit,
    onOpenControllerSettings: () -> Unit,
    onOpenBatterySettings: () -> Unit,
    onOpenNavigationSettings: () -> Unit,
    onOpenWallpaperSettings: () -> Unit,
    onManualTargetIpChange: (String) -> Unit,
    onDashboardModelChange: (NinebotDashboardModel) -> Unit,
    onTargetFpsChange: (Int) -> Unit,
    onKeepAliveChange: (Boolean) -> Unit,
    onPowerSavingChange: (Boolean) -> Unit,
    onAntiPreemptChange: (Boolean) -> Unit,
    onAutoCastOnP2pChange: (Boolean) -> Unit,
    onImuFusionChange: (Boolean) -> Unit,
    onGpsLagChange: (Double) -> Unit,
    onMaxScaleChange: (Double) -> Unit,
    onPreferBleChange: (Boolean) -> Unit,
    onKeepoutGuidesChange: (Boolean) -> Unit,
    onWeatherAlertChange: (Boolean) -> Unit,
    onNitroEnabledChange: (Boolean) -> Unit,
    onNitroModeChange: (NitroTriggerMode) -> Unit,
    onNitroSensitivityChange: (NitroSensitivity) -> Unit,
    onNitroCooldownChange: (Boolean) -> Unit,
    onNitroColorChange: (NitroColorPreset) -> Unit,
    onNitroStrobeDelayChange: (Double) -> Unit,
    onToggleHttpPreview: (Boolean) -> Unit,
    onCopyHttpPreviewUrl: () -> Unit,
    onOpenHttpPreviewLocal: () -> Unit,
    onHttpPortChange: (Int) -> Unit,
    onRestartHttp: () -> Unit,
    onRequestBackgroundLocation: () -> Unit,
    onOpenBatteryOptimization: () -> Unit,
    onCheckForUpdates: () -> Unit,
    onOpenReleasesPage: () -> Unit,
    onShowWhatsNew: () -> Unit,
    onShowWelcomeNotice: () -> Unit
) {
    var ipDraft by remember(state.manualTargetIp) { mutableStateOf(state.manualTargetIp) }
    var portDraft by remember(state.httpPort) { mutableStateOf(state.httpPort.toString()) }
    var showDashboardModelPicker by remember { mutableStateOf(false) }
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val isZeeho = state.dashboardModel.brand == DashboardBrand.ZEEHO
    val isTupooz = state.dashboardModel.brand == DashboardBrand.TUPOOZ

    if (showDashboardModelPicker) {
        DashboardModelPickerDialog(
            selected = state.dashboardModel,
            onSelect = { model ->
                showDashboardModelPicker = false
                onDashboardModelChange(model)
            },
            onDismiss = { showDashboardModelPicker = false }
        )
    }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = DashColors.BgObsidian
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 16.dp)
                .navigationBarsPadding(),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Text(
                "设置",
                color = DashColors.TextPrimary,
                fontWeight = FontWeight.Bold,
                fontSize = 22.sp,
                modifier = Modifier.padding(start = 4.dp, bottom = 4.dp)
            )

            // ── Feature hubs ────────────────────────────────────────────────
            SectionHeader("功能")
            GroupCard {
                ListRow(
                    title = "高德骑行导航",
                    subtitle = if (state.amapKeyConfigured) "已配置 Key，${state.navTravelMode.displayName}" else "尚未配置高德 Key",
                    icon = Icons.Default.Navigation,
                    iconTint = DashColors.Cyan,
                    onClick = onOpenNavigationSettings
                )
                RowDivider()
                ListRow(
                    title = "电量与电压",
                    subtitle = state.resolvedBattery.summaryText,
                    icon = Icons.Default.BatteryChargingFull,
                    iconTint = DashColors.Green,
                    onClick = onOpenBatterySettings
                )
                if (!isZeeho && !isTupooz) {
                    RowDivider()
                    ListRow(
                        title = "九号车辆蓝牙",
                        subtitle = if (state.hasValidBleCredentials) "已保存凭证，${state.bleState.statusText}" else "按车上 P 键配对，或导入已有凭证",
                        icon = Icons.Default.Bluetooth,
                        iconTint = DashColors.Blue,
                        onClick = onOpenBleSettings
                    )
                }
                RowDivider()
                ListRow(
                    title = "外接控制器",
                    subtitle = if (state.externalControllerConfig.enabled) {
                        "${state.externalControllerConfig.kind.displayName}，${state.controllerState.statusText}"
                    } else if (isZeeho) {
                        "未启用"
                    } else {
                        "未启用（可与九号蓝牙同时连接）"
                    },
                    icon = Icons.Default.Memory,
                    iconTint = DashColors.Purple,
                    onClick = onOpenControllerSettings
                )
            }

            // ── Dashboard & streaming ───────────────────────────────────────
            SectionHeader("仪表与投屏")
            GroupCard {
                ListRow(
                    title = "仪表尺寸",
                    subtitle = state.dashboardModel.pickerSubtitle,
                    icon = Icons.Default.CropFree,
                    iconTint = DashColors.Cyan,
                    onClick = { showDashboardModelPicker = true },
                    showChevron = false
                ) {
                    Text(
                        text = state.dashboardModel.compactTitle,
                        color = DashColors.Cyan,
                        fontSize = 13.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 1
                    )
                    Icon(
                        imageVector = Icons.Default.ExpandMore,
                        contentDescription = "选择仪表尺寸",
                        tint = DashColors.TextTertiary,
                        modifier = Modifier.size(18.dp)
                    )
                }
                RowDivider()
                LabeledBlock(
                    label = when {
                        isZeeho -> "极核仪表地址"
                        isTupooz -> "突破者车机地址"
                        else -> "热点模式仪表地址"
                    },
                    hint = when {
                        isZeeho -> "默认 ${state.dashboardModel.defaultIp}，连上极核 Wi-Fi 或直连后支持自动查找，一般无需修改"
                        isTupooz -> "默认 ${state.dashboardModel.defaultIp}（车机热点网关），一般无需修改"
                        else -> "默认 ${state.dashboardModel.defaultIp}，一般无需修改"
                    }
                ) {
                    OutlinedTextField(
                        value = ipDraft,
                        onValueChange = {
                            ipDraft = it
                            onManualTargetIpChange(it)
                        },
                        singleLine = true,
                        textStyle = androidx.compose.ui.text.TextStyle(fontFamily = FontFamily.Monospace, fontSize = 15.sp, color = DashColors.TextPrimary),
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                        shape = DashShapes.Small,
                        colors = dashTextFieldColors(),
                        modifier = Modifier.fillMaxWidth()
                    )
                }
                RowDivider(startInset = 16.dp)
                LabeledBlock(
                    label = "画面帧率",
                    hint = when (state.dashboardModel) {
                        NinebotDashboardModel.FOUR_THREE_INCH -> "4.3 寸仪表最高自动限制为 10 FPS"
                        NinebotDashboardModel.SEVEN_INCH -> "7 寸仪表最高自动限制为 25 FPS"
                        NinebotDashboardModel.FIVE_INCH -> "推荐 15 FPS，延迟最低"
                        NinebotDashboardModel.ZEEHO_SIX_TWO_INCH -> "极核 6.2 寸支持最高 60 FPS（常用 25 / 30 FPS，可切换 60 FPS 测试）"
                        NinebotDashboardModel.ZEEHO_AE3_FIVE_INCH -> "极核 AE3 支持最高 60 FPS（推荐 30 FPS，1600×770 原生渲染）"
                        NinebotDashboardModel.TUPOOZ_M12_PRO -> "突破者 M12 Pro 推荐 20 FPS（1024×512 原生画质），实测 22 FPS 左右较稳"
                    }
                ) {
                    ChipRow(
                        options = state.dashboardModel.availableFpsOptions.map { it to "$it" },
                        selected = state.targetFps,
                        onSelect = onTargetFpsChange
                    )
                    if (isZeeho) {
                        if (state.targetFps >= 60) {
                            InlineWarning("60 FPS 为极核实验高帧率，实际帧率取决于仪表拉帧上限与 Wi-Fi 稳定性。")
                        }
                    } else if (state.targetFps > 15) {
                        InlineWarning("高于 15 FPS 会明显增加仪表画面与车速显示延迟，建议切回 15。")
                    }
                }
                RowDivider(startInset = 16.dp)
                SwitchRow(
                    title = "锁屏后台保活",
                    subtitle = "息屏装兜骑行时保持仪表画面不断连",
                    icon = Icons.Default.PhonelinkLock,
                    iconTint = DashColors.Cyan,
                    checked = state.keepAliveEnabled,
                    onCheckedChange = onKeepAliveChange
                )
                RowDivider()
                SwitchRow(
                    title = "省电模式",
                    subtitle = "无心跳回应时自动暂停渲染与 H.264 编码，未推流退后台蓝牙自动降频待机（推荐开启）",
                    icon = Icons.Default.BatterySaver,
                    iconTint = DashColors.Green,
                    accent = DashColors.Green,
                    checked = state.powerSavingEnabled,
                    onCheckedChange = onPowerSavingChange
                )
                if (isZeeho || state.hasEverConnectedBle) {
                    RowDivider()
                    SwitchRow(
                        title = "自动连接车辆并投屏",
                        subtitle = if (isZeeho) {
                            "仪表直连模式下，打开 App 自动重连上次仪表并投屏；首次需手动直连一次，无需九号蓝牙凭证，手动停止后暂停自动触发"
                        } else if (state.hasValidBleCredentials) {
                            "打开应用后自动连接车辆蓝牙与仪表并开始投屏（手动停止后本次不再触发）"
                        } else {
                            "需先在蓝牙设置中导入有效离线凭证"
                        },
                        icon = Icons.Default.PlayCircle,
                        iconTint = DashColors.Green,
                        accent = DashColors.Green,
                        checked = state.autoConnectAndCastOnP2p,
                        onCheckedChange = onAutoCastOnP2pChange
                    )
                }
                RowDivider()
                SwitchRow(
                    title = "防官方投屏抢屏",
                    subtitle = "停车时保持画面持续刷新，避免后台「九号出行」抢回画面",
                    icon = Icons.Default.Shield,
                    iconTint = DashColors.Amber,
                    checked = state.antiPreemptKeepalive,
                    onCheckedChange = onAntiPreemptChange
                )
                RowDivider()
                ListRow(
                    title = "后台定位权限",
                    subtitle = when {
                        state.hasBackgroundLocationPermission -> "已授予「始终允许」，锁屏骑行 GPS 持续稳定"
                        state.hasFineLocationPermission -> "当前仅「使用时允许」，点此设为「始终允许」防止锁屏断流"
                        else -> "尚未授予定位权限，点此按步骤开启「始终允许」"
                    },
                    icon = Icons.Default.LocationOn,
                    iconTint = if (state.hasBackgroundLocationPermission) DashColors.Green else DashColors.Amber,
                    onClick = onRequestBackgroundLocation,
                    showChevron = false
                ) {
                    Text(
                        text = if (state.hasBackgroundLocationPermission) "已始终允许" else "去设置",
                        color = if (state.hasBackgroundLocationPermission) DashColors.Green else DashColors.Amber,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                }
                RowDivider()
                val isXiaomiRom = Build.MANUFACTURER.equals("Xiaomi", ignoreCase = true) ||
                    Build.BRAND.equals("Redmi", ignoreCase = true) ||
                    Build.BRAND.equals("POCO", ignoreCase = true)
                ListRow(
                    title = "关闭电池优化",
                    subtitle = if (state.ignoringBatteryOptimizations) {
                        if (isXiaomiRom) {
                            "已开免电池优化；小米/澎湃OS建议点此确认「省电策略」已选「无限制」"
                        } else {
                            "已设为后台「无限制」，防止锁屏装兜骑行时画面被冻结"
                        }
                    } else {
                        "当前受系统后台省电限制，锁屏骑行易被冻结卡住，点此设为「无限制」"
                    },
                    icon = Icons.Default.BatteryAlert,
                    iconTint = if (state.ignoringBatteryOptimizations) DashColors.Green else DashColors.Amber,
                    onClick = onOpenBatteryOptimization,
                    showChevron = false
                ) {
                    Text(
                        text = if (state.ignoringBatteryOptimizations) "已无限制" else "去开启",
                        color = if (state.ignoringBatteryOptimizations) DashColors.Green else DashColors.Amber,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                }
            }

            // ── Data source & gauge ─────────────────────────────────────────
            SectionHeader("测速与表盘")
            GroupCard {
                if (!isZeeho && !isTupooz) {
                    SwitchRow(
                        title = "优先使用车辆蓝牙数据",
                        subtitle = "连上车辆蓝牙后，用车辆车速与电量替代手机测速",
                        icon = Icons.Default.Bluetooth,
                        iconTint = DashColors.Blue,
                        checked = state.preferBleTelemetry,
                        onCheckedChange = onPreferBleChange
                    )
                    RowDivider()
                }
                SwitchRow(
                    title = "车速灵敏度优化",
                    subtitle = "融合手机惯导，让起步、刹车时车速更跟手（推荐）",
                    icon = Icons.Default.Sensors,
                    iconTint = DashColors.Cyan,
                    checked = state.imuFusionEnabled,
                    onCheckedChange = onImuFusionChange
                )
                if (state.imuFusionEnabled) {
                    LabeledBlock(label = "加速跟手度", hint = null, startPadding = 64.dp) {
                        ChipRow(
                            options = listOf(0.8 to "轻度", 1.4 to "标准", 2.0 to "激进"),
                            selected = state.gpsLagCompensationSec,
                            onSelect = onGpsLagChange
                        )
                    }
                }
                RowDivider(startInset = 16.dp)
                LabeledBlock(
                    label = "速度表满刻度（km/h）",
                    hint = if (state.maxScaleKmh == 25.0) "25 档量程为 0–25 km/h，超过 25 km/h 时仪表实时车速上限显示 25。" else null
                ) {
                    ChipRow(
                        options = listOf(25.0 to "25", 60.0 to "60", 80.0 to "80", 100.0 to "100", 120.0 to "120"),
                        selected = state.maxScaleKmh,
                        onSelect = onMaxScaleChange
                    )
                }
                RowDivider(startInset = 16.dp)
                SwitchRow(
                    title = "下雨天气提醒",
                    subtitle = "填了高德 Key 时，每 15 分钟用当前位置查一次高德天气，要下雨时仪表顶部弹提示",
                    icon = Icons.Default.Warning,
                    iconTint = DashColors.Cyan,
                    checked = state.weatherAlertEnabled,
                    onCheckedChange = onWeatherAlertChange
                )
                RowDivider(startInset = 16.dp)
                val supportedWallpapers = state.allThemeDescriptors.filter { it.capabilities.supportsCustomWallpaper }
                val supportedWallpaperCount = supportedWallpapers.count()
                val activeWallpaperCount = supportedWallpapers.count { d ->
                    d.id in state.wallpaperThemeIdsWithImage && (state.wallpaperConfigsById[d.id]?.isEnabled != false)
                }
                val activeDesc = state.activeThemeDescriptor
                val currentWallpaperActive = activeDesc.capabilities.supportsCustomWallpaper &&
                    activeDesc.id in state.wallpaperThemeIdsWithImage &&
                    (state.wallpaperConfigsById[activeDesc.id]?.isEnabled != false)
                val wallpaperSubtitle = when {
                    activeDesc.capabilities.supportsCustomWallpaper && currentWallpaperActive ->
                        "当前「${activeDesc.displayName}」已启用壁纸 · 共 $activeWallpaperCount 款主题生效"
                    activeDesc.capabilities.supportsCustomWallpaper ->
                        "为「${activeDesc.displayName}」等 $supportedWallpaperCount 款暗色主题分别设置静态照片壁纸"
                    activeWallpaperCount > 0 ->
                        "已为 $activeWallpaperCount 款暗色主题配置壁纸（当前主题使用专属背景）"
                    else ->
                        "支持为 $supportedWallpaperCount 款暗色主题独立配置静态壁纸，带避让框裁切与骑行护读遮罩"
                }
                ListRow(
                    title = "主题自定义壁纸",
                    subtitle = wallpaperSubtitle,
                    icon = Icons.Default.Image,
                    iconTint = if (activeWallpaperCount > 0) DashColors.Green else DashColors.Cyan,
                    onClick = onOpenWallpaperSettings
                )
                RowDivider(startInset = 16.dp)
                val nitroAccent = Color(state.nitroColorPreset.swatchArgb)
                var nitroStrobeDelayDraft by remember(state.nitroStrobeDelaySec) {
                    mutableFloatStateOf(state.nitroStrobeDelaySec.toFloat())
                }
                val displayDelaySec = ((nitroStrobeDelayDraft * 10f).roundToInt() / 10.0)
                    .coerceIn(NitroBoostConfig.MIN_STROBE_DELAY_SEC, NitroBoostConfig.MAX_STROBE_DELAY_SEC)
                val nitroImmediate = displayDelaySec <= 0.01
                val nitroDelayBrief = if (activeDesc.capabilities.hasCustomNitroEffect) {
                    "当前主题内置专属氮气特效（其他主题使用默认氮气）"
                } else if (nitroImmediate) {
                    "检测到触发立即进入纯氮气"
                } else {
                    String.format(Locale.US, "双侧先爆闪 %.1f 秒再穿梭进入纯氮气", displayDelaySec)
                }
                SwitchRow(
                    title = "氮气加速特效",
                    subtitle = "触发原厂氮气或爆发加速时，$nitroDelayBrief",
                    icon = Icons.Default.Bolt,
                    iconTint = nitroAccent,
                    accent = nitroAccent,
                    checked = state.nitroEnabled,
                    onCheckedChange = onNitroEnabledChange
                )
                if (state.nitroEnabled) {
                    LabeledBlock(label = "氮气特效配色", hint = state.nitroColorPreset.displayName, startPadding = 64.dp) {
                        NitroColorGrid(
                            selected = state.nitroColorPreset,
                            onSelect = onNitroColorChange
                        )
                    }
                    LabeledBlock(label = "氮气触发方式", hint = state.nitroMode.displayName, startPadding = 64.dp) {
                        ChipRow(
                            options = NitroTriggerMode.entries.map { it to it.shortLabel },
                            selected = state.nitroMode,
                            onSelect = onNitroModeChange
                        )
                    }
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(start = 64.dp, end = 16.dp, top = 6.dp, bottom = 10.dp)
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Text(
                                text = "爆闪延迟",
                                color = DashColors.TextPrimary,
                                fontSize = 15.sp,
                                fontWeight = FontWeight.Medium,
                                modifier = Modifier.weight(1f)
                            )
                            Text(
                                text = if (nitroImmediate) {
                                    "0.0 秒 · 立即进入"
                                } else {
                                    String.format(Locale.US, "%.1f 秒", displayDelaySec)
                                },
                                color = nitroAccent,
                                fontSize = 13.sp,
                                fontWeight = FontWeight.SemiBold,
                                fontFamily = FontFamily.Monospace
                            )
                        }
                        Slider(
                            value = nitroStrobeDelayDraft,
                            onValueChange = { nitroStrobeDelayDraft = it },
                            onValueChangeFinished = {
                                val snapped = ((nitroStrobeDelayDraft * 10f).roundToInt() / 10.0)
                                    .coerceIn(NitroBoostConfig.MIN_STROBE_DELAY_SEC, NitroBoostConfig.MAX_STROBE_DELAY_SEC)
                                nitroStrobeDelayDraft = snapped.toFloat()
                                onNitroStrobeDelayChange(snapped)
                            },
                            valueRange = NitroBoostConfig.MIN_STROBE_DELAY_SEC.toFloat()..NitroBoostConfig.MAX_STROBE_DELAY_SEC.toFloat(),
                            steps = 29,
                            colors = SliderDefaults.colors(
                                thumbColor = nitroAccent,
                                activeTrackColor = nitroAccent
                            )
                        )
                        Text(
                            text = if (nitroImmediate) {
                                "0 秒：检测到触发立即切入纯氮气穿梭画面，跳过双侧爆闪"
                            } else {
                                String.format(
                                    Locale.US,
                                    "触发后先双侧爆闪 %.1f 秒再穿梭进入纯氮气（拉至 0 秒立即进入）",
                                    displayDelaySec
                                )
                            },
                            color = DashColors.TextSecondary,
                            fontSize = 11.5.sp,
                            lineHeight = 16.sp
                        )
                    }
                    if (state.nitroMode != NitroTriggerMode.FACTORY_ONLY) {
                        SwitchRow(
                            title = "算法氮气蓄力冷却",
                            subtitle = if (state.nitroAlgorithmCooldownEnabled) {
                                if (nitroImmediate) {
                                    "触发立即进纯氮气，静置 3 秒后回充"
                                } else {
                                    String.format(Locale.US, "先爆闪 %.1f 秒再进纯氮气，静置 3 秒后回充", displayDelaySec)
                                }
                            } else {
                                if (nitroImmediate) {
                                    "已关闭冷却：加速触发后立即进入纯氮气"
                                } else {
                                    String.format(Locale.US, "已关闭冷却：持续加速爆闪 %.1f 秒后进入纯氮气", displayDelaySec)
                                }
                            },
                            icon = Icons.Default.LocalFireDepartment,
                            iconTint = nitroAccent,
                            accent = nitroAccent,
                            checked = state.nitroAlgorithmCooldownEnabled,
                            onCheckedChange = onNitroCooldownChange
                        )
                        LabeledBlock(
                            label = "算法触发灵敏度",
                            hint = state.nitroSensitivity.displayName,
                            startPadding = 64.dp
                        ) {
                            ChipRow(
                                options = NitroSensitivity.entries.map { it to it.shortLabel },
                                selected = state.nitroSensitivity,
                                onSelect = onNitroSensitivityChange
                            )
                        }
                    }
                }
                RowDivider(startInset = 16.dp)
                SwitchRow(
                    title = "显示遮挡区参考框",
                    subtitle = "用于核对仪表顶部与右上角原生状态栏的避让区域",
                    icon = Icons.Default.CropFree,
                    iconTint = DashColors.TextSecondary,
                    checked = state.drawKeepoutGuides,
                    onCheckedChange = onKeepoutGuidesChange
                )
            }

            // ── Web preview ─────────────────────────────────────────────────
            SectionHeader("网页预览服务")
            GroupCard {
                SwitchRow(
                    title = "网页预览",
                    subtitle = if (state.isPreviewServerRunning) {
                        "同一局域网浏览器可查看画面与导出日志"
                    } else {
                        "默认关闭，调试时开启局域网浏览器预览与日志下载"
                    },
                    icon = Icons.Default.Language,
                    iconTint = DashColors.Cyan,
                    checked = state.isPreviewServerRunning,
                    onCheckedChange = onToggleHttpPreview
                )
                AnimatedVisibility(
                    visible = state.isPreviewServerRunning,
                    enter = expandVertically() + fadeIn(),
                    exit = shrinkVertically() + fadeOut()
                ) {
                    Column {
                        RowDivider()
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(start = 16.dp, end = 8.dp, top = 12.dp, bottom = 8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(4.dp)
                        ) {
                            Text(
                                state.httpPreviewUrl,
                                color = DashColors.Cyan,
                                fontFamily = FontFamily.Monospace,
                                fontSize = 13.sp,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier
                                    .weight(1f)
                                    .clip(DashShapes.Small)
                                    .background(DashColors.BgObsidian)
                                    .padding(horizontal = 10.dp, vertical = 8.dp)
                            )
                            IconButton(onClick = onCopyHttpPreviewUrl) {
                                Icon(
                                    Icons.Default.ContentCopy,
                                    contentDescription = "复制地址",
                                    tint = DashColors.TextSecondary,
                                    modifier = Modifier.size(20.dp)
                                )
                            }
                            IconButton(onClick = onOpenHttpPreviewLocal) {
                                Icon(
                                    Icons.AutoMirrored.Filled.OpenInNew,
                                    contentDescription = "本机打开",
                                    tint = DashColors.TextSecondary,
                                    modifier = Modifier.size(20.dp)
                                )
                            }
                        }
                        RowDivider()
                        Row(
                            modifier = Modifier.fillMaxWidth().padding(16.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(10.dp)
                        ) {
                            OutlinedTextField(
                                value = portDraft,
                                onValueChange = { portDraft = it.filter { ch -> ch.isDigit() }.take(5) },
                                label = { Text("服务端口") },
                                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                                singleLine = true,
                                shape = DashShapes.Small,
                                colors = dashTextFieldColors(),
                                modifier = Modifier.weight(1f)
                            )
                            PillButton(
                                text = "应用并重启",
                                onClick = {
                                    portDraft.toIntOrNull()?.let { onHttpPortChange(it) }
                                    onRestartHttp()
                                }
                            )
                        }
                    }
                }
            }

            // ── About ───────────────────────────────────────────────────────
            SectionHeader("关于")
            GroupCard {
                ListRow(
                    title = "版本",
                    icon = Icons.Default.Info,
                    iconTint = DashColors.TextSecondary,
                    showChevron = false
                ) {
                    Text(state.appVersionLabel, color = DashColors.TextSecondary, fontSize = 13.sp)
                }
                RowDivider()
                ListRow(
                    title = "检查更新",
                    subtitle = state.updateCheck.statusText,
                    subtitleColor = if (state.updateCheck.isUpdateAvailable) DashColors.Cyan else DashColors.TextSecondary,
                    icon = Icons.Default.SystemUpdate,
                    iconTint = DashColors.Cyan,
                    onClick = if (state.updateCheck.isChecking) null else onCheckForUpdates,
                    showChevron = false
                ) {
                    if (state.updateCheck.isUpdateAvailable) {
                        PillButton("下载", onOpenReleasesPage)
                    } else {
                        PillButton(
                            if (state.updateCheck.isChecking) "检查中…" else "检查",
                            onCheckForUpdates,
                            filled = false,
                            enabled = !state.updateCheck.isChecking
                        )
                    }
                }
                RowDivider()
                ListRow(
                    title = "GitHub 发布页",
                    icon = Icons.AutoMirrored.Filled.OpenInNew,
                    iconTint = DashColors.TextSecondary,
                    onClick = onOpenReleasesPage
                )
                RowDivider()
                ListRow(
                    title = "本次更新内容",
                    subtitle = "${WhatsNewCatalog.current.versionBadge} 社区致谢与新功能",
                    icon = Icons.Default.AutoAwesome,
                    iconTint = DashColors.Purple,
                    onClick = onShowWhatsNew
                )
                RowDivider()
                ListRow(
                    title = "免费声明与使用步骤",
                    icon = Icons.Default.Lock,
                    iconTint = DashColors.Amber,
                    onClick = onShowWelcomeNotice
                )
                RowDivider()
                ListRow(
                    title = "本机地址",
                    icon = Icons.Default.Sensors,
                    iconTint = DashColors.TextSecondary,
                    showChevron = false
                ) {
                    Text(state.localIp, color = DashColors.TextSecondary, fontFamily = FontFamily.Monospace, fontSize = 13.sp)
                }
            }
            Spacer(Modifier.height(28.dp))
        }
    }
}

@Composable
private fun NitroColorGrid(
    selected: NitroColorPreset,
    onSelect: (NitroColorPreset) -> Unit
) {
    val rainbowBrush = remember {
        Brush.sweepGradient(
            listOf(
                Color(0xFF22D3FF),
                Color(0xFFA855F7),
                Color(0xFFFF3B8B),
                Color(0xFFFFBE24),
                Color(0xFF2EF284),
                Color(0xFF22D3FF)
            )
        )
    }
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        NitroColorPreset.entries.chunked(4).forEach { rowPresets ->
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                rowPresets.forEach { preset ->
                    val isSel = preset == selected
                    val swatch = Color(preset.swatchArgb)
                    val cellShape = RoundedCornerShape(9.dp)
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .clip(cellShape)
                            .background(if (isSel) swatch.copy(alpha = 0.18f) else DashColors.BgObsidian)
                            .border(
                                width = 1.dp,
                                color = if (isSel) swatch.copy(alpha = 0.85f) else DashColors.CardBorder,
                                shape = cellShape
                            )
                            .clickable { onSelect(preset) }
                            .padding(vertical = 8.dp, horizontal = 4.dp),
                        contentAlignment = Alignment.Center
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(5.dp)
                        ) {
                            Box(
                                modifier = Modifier
                                    .size(9.dp)
                                    .clip(CircleShape)
                                    .then(
                                        if (preset.isRainbow) Modifier.background(rainbowBrush)
                                        else Modifier.background(swatch)
                                    )
                            )
                            Text(
                                text = preset.shortLabel,
                                color = if (isSel) DashColors.TextPrimary else DashColors.TextSecondary,
                                fontWeight = if (isSel) FontWeight.SemiBold else FontWeight.Medium,
                                fontSize = 11.5.sp,
                                maxLines = 1
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun DashboardModelPickerDialog(
    selected: NinebotDashboardModel,
    onSelect: (NinebotDashboardModel) -> Unit,
    onDismiss: () -> Unit
) {
    ModalCardDialog(
        onDismissRequest = onDismiss,
        dismissOnBackPress = true,
        dismissOnClickOutside = true,
        footer = {
            OutlinedButton(
                onClick = onDismiss,
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 44.dp),
                shape = RoundedCornerShape(12.dp),
                contentPadding = PaddingValues(horizontal = 16.dp, vertical = 10.dp),
                border = BorderStroke(1.dp, DashColors.CardBorder)
            ) {
                Text(
                    "关闭",
                    color = DashColors.TextSecondary,
                    fontWeight = FontWeight.Medium,
                    fontSize = 14.sp
                )
            }
        }
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            IconTile(icon = Icons.Default.CropFree, tint = DashColors.Cyan, size = 36.dp)
            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    "选择仪表尺寸",
                    color = DashColors.TextPrimary,
                    fontWeight = FontWeight.Bold,
                    fontSize = 18.sp
                )
                Text(
                    "切换后自动匹配对应分辨率与推荐帧率",
                    color = DashColors.TextSecondary,
                    fontSize = 12.sp,
                    lineHeight = 16.sp
                )
            }
            IconButton(
                onClick = onDismiss,
                modifier = Modifier.size(32.dp)
            ) {
                Icon(
                    imageVector = Icons.Default.Close,
                    contentDescription = "关闭",
                    tint = DashColors.TextTertiary,
                    modifier = Modifier.size(18.dp)
                )
            }
        }

        NinebotDashboardModel.groupedByBrand.forEach { group ->
            Column(
                modifier = Modifier.fillMaxWidth(),
                verticalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                Text(
                    text = group.brand.displayName,
                    color = DashColors.TextSecondary,
                    fontSize = 12.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    letterSpacing = 0.4.sp,
                    modifier = Modifier.padding(start = 4.dp)
                )
                Surface(
                    modifier = Modifier.fillMaxWidth(),
                    color = DashColors.BgObsidian,
                    shape = RoundedCornerShape(16.dp),
                    border = BorderStroke(1.dp, DashColors.CardBorder)
                ) {
                    Column(modifier = Modifier.fillMaxWidth()) {
                        group.models.forEachIndexed { index, model ->
                            val isSelected = model == selected
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .background(
                                        if (isSelected) DashColors.Cyan.copy(alpha = 0.10f)
                                        else Color.Transparent
                                    )
                                    .clickable { onSelect(model) }
                                    .heightIn(min = 56.dp)
                                    .padding(horizontal = 14.dp, vertical = 11.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(12.dp)
                            ) {
                                Column(
                                    modifier = Modifier.weight(1f),
                                    verticalArrangement = Arrangement.spacedBy(2.dp)
                                ) {
                                    Text(
                                        text = model.compactTitle,
                                        color = if (isSelected) DashColors.Cyan else DashColors.TextPrimary,
                                        fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Medium,
                                        fontSize = 15.sp,
                                        maxLines = 1
                                    )
                                    Text(
                                        text = model.pickerSubtitle,
                                        color = DashColors.TextSecondary,
                                        fontSize = 12.sp,
                                        lineHeight = 16.sp
                                    )
                                }
                                if (isSelected) {
                                    Icon(
                                        imageVector = Icons.Default.Check,
                                        contentDescription = "已选中",
                                        tint = DashColors.Cyan,
                                        modifier = Modifier.size(20.dp)
                                    )
                                }
                            }
                            if (index < group.models.lastIndex) {
                                Box(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .padding(start = 14.dp)
                                        .height(1.dp)
                                        .background(DashColors.Separator)
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

/** A titled block inside a [GroupCard] for controls that don't fit a single row. */
@Composable
private fun LabeledBlock(
    label: String,
    hint: String?,
    startPadding: androidx.compose.ui.unit.Dp = 16.dp,
    content: @Composable ColumnScope.() -> Unit
) {
    Column(
        modifier = Modifier.fillMaxWidth().padding(start = startPadding, end = 16.dp, top = 14.dp, bottom = 14.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Text(label, color = DashColors.TextPrimary, fontSize = 15.sp, fontWeight = FontWeight.Medium)
        content()
        if (!hint.isNullOrBlank()) {
            Text(hint, color = DashColors.TextSecondary, fontSize = 12.sp, lineHeight = 16.sp)
        }
    }
}

@Composable
private fun InlineWarning(text: String) {
    Surface(
        color = DashColors.Amber.copy(alpha = 0.12f),
        shape = DashShapes.Small,
        border = BorderStroke(1.dp, DashColors.Amber.copy(alpha = 0.35f)),
        modifier = Modifier.fillMaxWidth()
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 10.dp, vertical = 8.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Icon(Icons.Default.Warning, null, tint = DashColors.Amber, modifier = Modifier.size(16.dp))
            Text(text, color = DashColors.Amber, fontSize = 12.sp, lineHeight = 16.sp)
        }
    }
}

@Composable
internal fun dashTextFieldColors() = OutlinedTextFieldDefaults.colors(
    focusedBorderColor = DashColors.Cyan,
    unfocusedBorderColor = androidx.compose.ui.graphics.Color(0x26FFFFFF),
    focusedContainerColor = DashColors.BgObsidian,
    unfocusedContainerColor = DashColors.BgObsidian,
    cursorColor = DashColors.Cyan,
    focusedLabelColor = DashColors.Cyan,
    unfocusedLabelColor = DashColors.TextSecondary
)
