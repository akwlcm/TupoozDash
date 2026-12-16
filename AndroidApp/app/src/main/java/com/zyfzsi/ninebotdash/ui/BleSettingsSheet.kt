// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.SwipeToDismissBox
import androidx.compose.material3.SwipeToDismissBoxValue
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberSwipeToDismissBoxState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.zyfzsi.ninebotdash.core.ble.BLEDiscoveredDevice
import com.zyfzsi.ninebotdash.core.ble.NinebotBLEConnectionState
import com.zyfzsi.ninebotdash.core.ble.NinebotBLECredentialParser
import com.zyfzsi.ninebotdash.core.ble.NinebotBLECredentialSource
import com.zyfzsi.ninebotdash.core.ble.NinebotBLECredentials
import com.zyfzsi.ninebotdash.core.ble.NinebotBLEPairingState
import com.zyfzsi.ninebotdash.core.ble.NinebotBLEProtocolKind
import com.zyfzsi.ninebotdash.core.ble.NinebotPowerDecodingMode
import com.zyfzsi.ninebotdash.core.ble.NinebotRegisterSpec
import com.zyfzsi.ninebotdash.core.ble.NinebotTFTNaviThemeAppearance
import com.zyfzsi.ninebotdash.core.ble.NinebotTFTNaviThemeMode
import com.zyfzsi.ninebotdash.core.ble.NinebotTFTProjectionMode
import com.zyfzsi.ninebotdash.core.ble.NinebotVehicleProfile
import com.zyfzsi.ninebotdash.core.stream.NinebotDashboardModel
import com.zyfzsi.ninebotdash.core.telemetry.NinebotRangeMode
import com.zyfzsi.ninebotdash.service.DashboardUiState
import java.util.Locale

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun BleSettingsSheet(
    state: DashboardUiState,
    openPairingScannerInitially: Boolean = false,
    onDismiss: () -> Unit,
    onToggleBle: () -> Unit,
    onStartOneClickPair: (BLEDiscoveredDevice) -> Unit,
    onRePairSavedVehicle: () -> Unit,
    onCancelPairing: () -> Unit,
    onPreferBleChange: (Boolean) -> Unit,
    onBleProjectionTriggerChange: (Boolean) -> Unit,
    onBleProjectionModeChange: (NinebotTFTProjectionMode) -> Unit,
    onBleTFTNaviThemeModeChange: (NinebotTFTNaviThemeMode) -> Unit,
    onManualTftNaviThemeSync: () -> Unit,
    onManualTftStart: () -> Unit,
    onManualTftStop: () -> Unit,
    onSaveCredentials: (NinebotBLECredentials) -> Unit,
    onClearCredentials: () -> Unit,
    onClearPairedCredentials: () -> Unit,
    onUpdateProfile: (NinebotVehicleProfile) -> Unit,
    onStartScan: () -> Unit,
    onStopScan: () -> Unit,
    onGearDiagnosticProbeChange: (Boolean) -> Unit = {}
) {
    val haptic = LocalHapticFeedback.current
    var snInput by remember(state.bleCredentials) { mutableStateOf(state.bleCredentials?.sn ?: "") }
    var credInput by remember { mutableStateOf("") }
    var selectedMac by remember(state.bleCredentials) { mutableStateOf(state.bleCredentials?.preferredDeviceAddress) }
    var selectedDeviceName by remember(state.bleCredentials) { mutableStateOf(state.bleCredentials?.preferredDeviceName) }
    var feedback by remember { mutableStateOf<String?>(null) }
    var feedbackError by remember { mutableStateOf(false) }

    var showScannerDialog by remember { mutableStateOf(false) }
    var showOneClickPairScannerDialog by remember { mutableStateOf(openPairingScannerInitially) }
    var showDeletePairedKeyDialog by remember { mutableStateOf(false) }

    LaunchedEffect(openPairingScannerInitially) {
        if (openPairingScannerInitially) {
            onStartScan()
        }
    }

    LaunchedEffect(state.blePairingState.isReadyForButtonPress) {
        if (state.blePairingState.isReadyForButtonPress) {
            haptic.performHapticFeedback(HapticFeedbackType.LongPress)
        }
    }
    var showAdvancedBoards by remember { mutableStateOf(false) }
    DisposableEffect(showAdvancedBoards) {
        onGearDiagnosticProbeChange(showAdvancedBoards)
        onDispose {
            if (showAdvancedBoards) {
                onGearDiagnosticProbeChange(false)
            }
        }
    }
    var showUsageGuide by remember { mutableStateOf(false) }

    var bleHex by remember(state.vehicleProfile) { mutableStateOf(String.format(Locale.US, "%02X", state.vehicleProfile.bleBoard)) }
    var disHex by remember(state.vehicleProfile) { mutableStateOf(String.format(Locale.US, "%02X", state.vehicleProfile.disBoard)) }
    var vcuHex by remember(state.vehicleProfile) { mutableStateOf(String.format(Locale.US, "%02X", state.vehicleProfile.vcuBoard)) }
    var tftHex by remember(state.vehicleProfile) { mutableStateOf(String.format(Locale.US, "%02X", state.vehicleProfile.tftBoard)) }
    var voltBoardHex by remember(state.vehicleProfile) { mutableStateOf(String.format(Locale.US, "%02X", state.vehicleProfile.voltageReg.board)) }
    var voltRegHex by remember(state.vehicleProfile) { mutableStateOf(String.format(Locale.US, "%02X", state.vehicleProfile.voltageReg.register)) }
    var nosBoardHex by remember(state.vehicleProfile) { mutableStateOf(String.format(Locale.US, "%02X", state.vehicleProfile.nosReg.board)) }
    var nosRegHex by remember(state.vehicleProfile) { mutableStateOf(String.format(Locale.US, "%02X", state.vehicleProfile.nosReg.register)) }
    var gearBoardHex by remember(state.vehicleProfile) { mutableStateOf(String.format(Locale.US, "%02X", state.vehicleProfile.gearReg.board)) }
    var gearRegHex by remember(state.vehicleProfile) { mutableStateOf(String.format(Locale.US, "%02X", state.vehicleProfile.gearReg.register)) }
    var autoProbeVoltage by remember(state.vehicleProfile) { mutableStateOf(state.vehicleProfile.autoProbeVoltageRegister) }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        containerColor = DashColors.BgObsidian
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 16.dp, vertical = 8.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Text(
                "九号蓝牙连接",
                color = Color.White,
                fontWeight = FontWeight.Bold,
                fontSize = 18.sp
            )

            // Status & priority card
            DashCard {
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text(state.bleState.statusText, color = Color.White, fontWeight = FontWeight.SemiBold, fontSize = 14.sp)
                        Text(
                            run {
                                val proj = state.hasEverConnectedBle && state.bleProjectionTriggerEnabled
                                val naviTheme = state.effectiveTFTNaviThemeAppearance != null
                                when {
                                    proj && naviTheme -> "数据读取 + 自动开屏与字体颜色，绝不控车"
                                    proj -> "数据读取 + 自动开屏，绝不控车"
                                    naviTheme -> "数据读取 + 仪表字体颜色，绝不控车"
                                    else -> "仅读取车辆数据，绝不控车"
                                }
                            },
                            color = DashColors.TextSecondary,
                            fontSize = 11.5.sp
                        )
                    }
                    val needsPairing = !state.hasValidBleCredentials && !state.isBleActive
                    Button(
                        onClick = {
                            if (needsPairing) {
                                onStartScan()
                                showOneClickPairScannerDialog = true
                            } else {
                                onToggleBle()
                            }
                        },
                        enabled = !state.isBlePairingActive,
                        colors = ButtonDefaults.buttonColors(
                            containerColor = if (state.isBleActive) DashColors.Red else DashColors.Cyan,
                            contentColor = if (state.isBleActive) Color.White else Color.Black
                        )
                    ) {
                        Text(
                            when {
                                needsPairing -> "配对"
                                state.isBleActive -> "断开"
                                else -> "连接车辆"
                            },
                            fontWeight = FontWeight.Bold
                        )
                    }
                }
                Spacer(Modifier.height(8.dp))
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                    Text("优先使用车辆蓝牙数据（断连自动改用手机测速）", color = Color.White, fontSize = 13.sp, modifier = Modifier.weight(1f))
                    Switch(checked = state.preferBleTelemetry, onCheckedChange = onPreferBleChange)
                }
                val candidates = state.orderedBleCandidates
                if (candidates.isNotEmpty()) {
                    Spacer(Modifier.height(6.dp))
                    val keyInvalidMsg = (state.bleState as? NinebotBLEConnectionState.KeyInvalid)?.message
                    val headline = when {
                        keyInvalidMsg != null -> keyInvalidMsg
                        state.bleState.isConnected && state.activeBleCredentialSource != null ->
                            "当前生效：${state.activeBleCredentialSource.displayName}"
                        candidates.size > 1 -> "密钥读取顺序：优先离线凭证 → 本机配对密钥"
                        else -> "${candidates.first().source.displayName}${candidates.first().credentials.authorizationStatusSummary()}"
                    }
                    val detail = if (state.bleCredentials?.isConfigured == true && state.pairedBleCredentials?.isConfigured == true) {
                        "离线 ${state.bleCredentials.normalizedSN} ｜ 配对 ${state.pairedBleCredentials.normalizedSN} · 离线未通过时自动尝试配对密钥"
                    } else {
                        "车辆 SN：${candidates.first().credentials.normalizedSN} · 已加密保存在本机"
                    }
                    Text(
                        headline,
                        color = if (keyInvalidMsg != null) DashColors.Red else DashColors.Green,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                    Text(
                        detail,
                        color = DashColors.TextSecondary,
                        fontSize = 11.5.sp,
                        fontFamily = FontFamily.Monospace
                    )
                }
            }

            // One-click owner-confirmed BLE pairing card (press P button to pair)
            DashCard {
                Text("一键蓝牙配对（推荐 · 按 P 键确认）", color = DashColors.Cyan, fontWeight = FontWeight.Bold, fontSize = 14.sp)
                Spacer(Modifier.height(4.dp))
                Text(
                    "无需第三方工具：车辆通电靠近车头并关闭官方「九号出行」，等待提示「车机已就绪」后短按车上 P 键即可自动建立本机安全连接。",
                    color = DashColors.TextSecondary,
                    fontSize = 11.5.sp,
                    lineHeight = 17.sp
                )

                val pairingState = state.blePairingState
                if (pairingState != NinebotBLEPairingState.Idle) {
                    Spacer(Modifier.height(8.dp))
                    val accentColor = when (pairingState) {
                        is NinebotBLEPairingState.ReadyForButtonPress,
                        is NinebotBLEPairingState.Succeeded -> DashColors.Green
                        is NinebotBLEPairingState.Failed -> DashColors.Red
                        is NinebotBLEPairingState.Reconnecting -> DashColors.Amber
                        else -> DashColors.Cyan
                    }
                    val isReady = pairingState.isReadyForButtonPress
                    Surface(
                        color = accentColor.copy(alpha = if (isReady) 0.18f else 0.12f),
                        shape = RoundedCornerShape(10.dp),
                        border = BorderStroke(1.dp, accentColor.copy(alpha = if (isReady) 0.55f else 0.30f))
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth().padding(10.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            if (pairingState.isActive && !isReady) {
                                CircularProgressIndicator(
                                    modifier = Modifier.size(16.dp),
                                    strokeWidth = 2.dp,
                                    color = accentColor
                                )
                                Spacer(Modifier.width(10.dp))
                            }
                            Text(
                                pairingState.statusText,
                                color = if (isReady) DashColors.Green else Color.White,
                                fontWeight = if (isReady) FontWeight.Bold else FontWeight.Medium,
                                fontSize = if (isReady) 13.sp else 12.sp,
                                lineHeight = 18.sp
                            )
                        }
                    }
                    if (pairingState.isActive) {
                        Spacer(Modifier.height(8.dp))
                        OutlinedButton(
                            onClick = onCancelPairing,
                            modifier = Modifier.fillMaxWidth(),
                            border = BorderStroke(1.dp, DashColors.Red.copy(alpha = 0.7f))
                        ) {
                            Text("取消配对", color = DashColors.Red, fontWeight = FontWeight.SemiBold)
                        }
                    }
                }

                state.pairedBleCredentials?.let { paired ->
                    Spacer(Modifier.height(10.dp))
                    val isPairedActive = state.bleState.isConnected &&
                        state.activeBleCredentialSource == NinebotBLECredentialSource.ONE_CLICK_PAIRED
                    val hasOfflineHigherPriority = state.bleCredentials?.isConfigured == true
                    val badgeText = when {
                        isPairedActive -> "当前使用中"
                        hasOfflineHigherPriority -> "备用 · 离线优先"
                        else -> "已配对"
                    }
                    val badgeColor = when {
                        isPairedActive -> DashColors.Green
                        hasOfflineHigherPriority -> DashColors.Amber
                        else -> DashColors.Cyan
                    }
                    val dismissState = rememberSwipeToDismissBoxState(
                        confirmValueChange = { targetValue ->
                            if (targetValue == SwipeToDismissBoxValue.EndToStart) {
                                showDeletePairedKeyDialog = true
                            }
                            false
                        }
                    )
                    SwipeToDismissBox(
                        state = dismissState,
                        enableDismissFromStartToEnd = false,
                        enableDismissFromEndToStart = true,
                        backgroundContent = {
                            Box(
                                modifier = Modifier
                                    .fillMaxSize()
                                    .clip(RoundedCornerShape(10.dp))
                                    .background(DashColors.Red),
                                contentAlignment = Alignment.CenterEnd
                            ) {
                                Row(
                                    modifier = Modifier.padding(horizontal = 16.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                                ) {
                                    Icon(
                                        imageVector = Icons.Default.Delete,
                                        contentDescription = "删除密钥",
                                        tint = Color.White,
                                        modifier = Modifier.size(18.dp)
                                    )
                                    Text(
                                        "删除密钥",
                                        color = Color.White,
                                        fontWeight = FontWeight.Bold,
                                        fontSize = 13.sp
                                    )
                                }
                            }
                        }
                    ) {
                        Surface(
                            modifier = Modifier.fillMaxWidth(),
                            color = DashColors.CardSurfaceHigh,
                            shape = RoundedCornerShape(10.dp),
                            border = BorderStroke(1.dp, badgeColor.copy(alpha = 0.35f))
                        ) {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(horizontal = 12.dp, vertical = 10.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Column(modifier = Modifier.weight(1f)) {
                                    Row(
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                                    ) {
                                        Text(
                                            "本机配对密钥",
                                            color = Color.White,
                                            fontWeight = FontWeight.SemiBold,
                                            fontSize = 13.sp
                                        )
                                        Surface(
                                            color = badgeColor.copy(alpha = 0.16f),
                                            shape = RoundedCornerShape(999.dp)
                                        ) {
                                            Text(
                                                badgeText,
                                                color = badgeColor,
                                                fontSize = 10.5.sp,
                                                fontWeight = FontWeight.Bold,
                                                modifier = Modifier.padding(horizontal = 7.dp, vertical = 2.dp)
                                            )
                                        }
                                    }
                                    Spacer(Modifier.height(3.dp))
                                    Text(
                                        "车辆 SN：${paired.normalizedSN} · 左滑删除密钥",
                                        color = DashColors.TextSecondary,
                                        fontSize = 11.5.sp,
                                        fontFamily = FontFamily.Monospace
                                    )
                                }
                            }
                        }
                    }
                }

                Spacer(Modifier.height(10.dp))
                Button(
                    onClick = {
                        onStartScan()
                        showOneClickPairScannerDialog = true
                    },
                    enabled = !state.isBlePairingActive,
                    modifier = Modifier.fillMaxWidth(),
                    colors = ButtonDefaults.buttonColors(containerColor = DashColors.Cyan, contentColor = Color.Black)
                ) {
                    Text("扫描附近九号车辆并一键配对", fontWeight = FontWeight.Bold)
                }

                val rePairTarget = state.pairedBleCredentials ?: state.bleCredentials
                rePairTarget?.let { creds ->
                    Spacer(Modifier.height(6.dp))
                    val isKeyInvalid = state.bleState is NinebotBLEConnectionState.KeyInvalid
                    val rePairColor = if (isKeyInvalid) DashColors.Red else DashColors.Amber
                    OutlinedButton(
                        onClick = onRePairSavedVehicle,
                        enabled = !state.isBlePairingActive,
                        modifier = Modifier.fillMaxWidth(),
                        border = BorderStroke(1.dp, rePairColor.copy(alpha = 0.75f))
                    ) {
                        Text(
                            "一键重新配对 ${creds.normalizedSN}（按 P 键）",
                            color = rePairColor,
                            fontWeight = FontWeight.SemiBold,
                            fontSize = 12.5.sp
                        )
                    }
                    Spacer(Modifier.height(4.dp))
                    Text(
                        "切回官方「九号出行」连过蓝牙导致本机验证失败时，直接点此按钮重配即可，无需删除重扫。已配对密钥支持左滑删除；同时存在离线凭证时始终优先离线凭证。",
                        color = DashColors.TextSecondary,
                        fontSize = 11.sp,
                        lineHeight = 16.sp
                    )
                }
            }

            // Experimental whitelisted TFT projection trigger (0x23:0x71) — unlocked only after first successful BLE connection
            if (state.hasEverConnectedBle) {
            DashCard {
                Text("实验功能：自动唤醒仪表投屏", color = DashColors.Cyan, fontWeight = FontWeight.Bold, fontSize = 13.sp)
                Spacer(Modifier.height(6.dp))
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text("投屏时自动开启仪表画面", color = Color.White, fontSize = 13.5.sp)
                        Text(
                            "免开官方 App：开始投屏时自动唤醒仪表，仪表退出时自动停止投屏；停止投屏后保留蓝牙连接",
                            color = DashColors.TextSecondary,
                            fontSize = 11.5.sp
                        )
                    }
                    Switch(checked = state.bleProjectionTriggerEnabled, onCheckedChange = onBleProjectionTriggerChange)
                }
                AnimatedVisibility(visible = state.bleProjectionTriggerEnabled) {
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Spacer(Modifier.height(4.dp))
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                            NinebotTFTProjectionMode.entries.forEach { mode ->
                                val selected = state.bleProjectionMode == mode
                                OutlinedButton(
                                    onClick = { onBleProjectionModeChange(mode) },
                                    modifier = Modifier.weight(1f),
                                    border = BorderStroke(1.dp, if (selected) DashColors.Cyan else DashColors.CardBorder)
                                ) {
                                    Text(
                                        mode.shortName,
                                        color = if (selected) DashColors.Cyan else Color.White,
                                        fontSize = 12.sp,
                                        fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium
                                    )
                                }
                            }
                        }
                        Text(
                            "当前状态：${state.tftProjectionState.statusText}",
                            color = if (state.tftProjectionState.isActiveOrStarting) DashColors.Cyan else DashColors.TextSecondary,
                            fontSize = 12.sp
                        )
                        if (state.bleState.isConnected) {
                            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                                Button(
                                    onClick = onManualTftStart,
                                    modifier = Modifier.weight(1f),
                                    colors = ButtonDefaults.buttonColors(containerColor = DashColors.Cyan, contentColor = Color.Black)
                                ) {
                                    Text("手动测试开屏", fontWeight = FontWeight.Bold, fontSize = 12.sp)
                                }
                                OutlinedButton(
                                    onClick = onManualTftStop,
                                    modifier = Modifier.weight(1f),
                                    border = BorderStroke(1.dp, DashColors.Amber.copy(alpha = 0.7f))
                                ) {
                                    Text("手动退出投屏", color = DashColors.Amber, fontSize = 12.sp)
                                }
                            }
                        }
                        Text(
                            "仅用于自动开启或退出仪表投屏界面，绝不触碰任何车辆控制设置。",
                            color = DashColors.TextSecondary,
                            fontSize = 11.sp
                        )
                    }
                }
            }

            if (state.dashboardModel.supportsTFTNaviTheme) {
                val isStandardScreenBoard = (state.vehicleProfile.tftBoard and 0xFF) == 0x23
                DashCard {
                    Text("实验功能：仪表投屏字体颜色", color = DashColors.Cyan, fontWeight = FontWeight.Bold, fontSize = 13.sp)
                    Spacer(Modifier.height(4.dp))
                    Text(
                        "调整九号 4.3 寸 / 5 寸 / 7 寸仪表投屏时顶部状态栏与悬浮卡片的文字颜色，解决黑底黑字或白底白字看不清的问题；退出投屏后不影响日常仪表显示，也不涉及车辆控制。",
                        color = DashColors.TextSecondary,
                        fontSize = 11.5.sp
                    )
                    if (!isStandardScreenBoard) {
                        Spacer(Modifier.height(6.dp))
                        Text(
                            "已自定义屏幕模块地址，为确保安全已自动停用字体颜色同步。",
                            color = DashColors.Amber,
                            fontSize = 11.5.sp
                        )
                    }
                    Spacer(Modifier.height(8.dp))
                    val modeRows = listOf(
                        listOf(NinebotTFTNaviThemeMode.OFF, NinebotTFTNaviThemeMode.FOLLOW_THEME),
                        listOf(NinebotTFTNaviThemeMode.NIGHT_WHITE, NinebotTFTNaviThemeMode.DAY_BLACK)
                    )
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.fillMaxWidth()) {
                        modeRows.forEach { rowModes ->
                            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                                rowModes.forEach { mode ->
                                    val selected = state.bleTFTNaviThemeMode == mode
                                    val label = when (mode) {
                                        NinebotTFTNaviThemeMode.OFF -> "不控制（默认）"
                                        NinebotTFTNaviThemeMode.FOLLOW_THEME -> "跟随主题（推荐）"
                                        NinebotTFTNaviThemeMode.NIGHT_WHITE -> "固定夜间白字"
                                        NinebotTFTNaviThemeMode.DAY_BLACK -> "固定白天黑字"
                                    }
                                    OutlinedButton(
                                        onClick = { onBleTFTNaviThemeModeChange(mode) },
                                        enabled = isStandardScreenBoard,
                                        modifier = Modifier.weight(1f),
                                        border = BorderStroke(1.dp, if (selected && isStandardScreenBoard) DashColors.Cyan else DashColors.CardBorder)
                                    ) {
                                        Text(
                                            label,
                                            color = if (selected && isStandardScreenBoard) DashColors.Cyan else if (isStandardScreenBoard) Color.White else DashColors.TextSecondary,
                                            fontSize = 12.sp,
                                            fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium
                                        )
                                    }
                                }
                            }
                        }
                    }
                    state.effectiveTFTNaviThemeAppearance?.let { appearance ->
                        Spacer(Modifier.height(8.dp))
                        val statusColor = if (appearance == NinebotTFTNaviThemeAppearance.NIGHT_WHITE) {
                            DashColors.Cyan
                        } else {
                            DashColors.Amber
                        }
                        Text(
                            if (state.bleTFTNaviThemeMode == NinebotTFTNaviThemeMode.FOLLOW_THEME) {
                                "当前自动匹配：${appearance.displayName}（跟随「${state.activeThemeDescriptor.displayName}」）"
                            } else {
                                "当前设定：${appearance.displayName}"
                            },
                            color = statusColor,
                            fontSize = 12.sp
                        )
                        if (state.bleState.isConnected) {
                            Spacer(Modifier.height(6.dp))
                            OutlinedButton(
                                onClick = onManualTftNaviThemeSync,
                                modifier = Modifier.fillMaxWidth(),
                                border = BorderStroke(1.dp, DashColors.Cyan.copy(alpha = 0.7f))
                            ) {
                                Text("立即同步字体颜色", color = DashColors.Cyan, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                            }
                        }
                    }
                }
            }
            }

            // Credentials input card
            DashCard {
                Text("手动离线凭证（优先读取 · 仅加密存于本机）", color = Color.White, fontWeight = FontWeight.SemiBold, fontSize = 14.sp)
                Spacer(Modifier.height(4.dp))
                Text(
                    "若同时存在本机配对密钥，连接车辆时始终优先使用此处保存的离线凭证，仅在验证不通过时自动回退至本机配对密钥。",
                    color = DashColors.TextSecondary,
                    fontSize = 11.5.sp,
                    lineHeight = 17.sp
                )
                Spacer(Modifier.height(8.dp))
                OutlinedTextField(
                    value = snInput,
                    onValueChange = { snInput = it.uppercase() },
                    label = { Text("车辆 SN（14 位车架号 / 蓝牙名）") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
                Spacer(Modifier.height(6.dp))
                OutlinedButton(
                    onClick = {
                        onStartScan()
                        showScannerDialog = true
                    },
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Text("扫描附近九号车辆自动填入 SN", color = DashColors.Cyan)
                }
                Spacer(Modifier.height(8.dp))
                OutlinedTextField(
                    value = credInput,
                    onValueChange = { credInput = it },
                    label = { Text("离线蓝牙凭证（粘贴离线凭证文本或 32 / 64 位十六进制）") },
                    minLines = 3,
                    maxLines = 5,
                    modifier = Modifier.fillMaxWidth()
                )
                if (feedback != null) {
                    Spacer(Modifier.height(6.dp))
                    Text(feedback!!, color = if (feedbackError) DashColors.Red else DashColors.Green, fontSize = 12.sp)
                }
                Spacer(Modifier.height(8.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                    Button(
                        onClick = {
                            try {
                                val parsed = NinebotBLECredentialParser.parseManualCredentialInput(credInput)
                                val trimmedSn = snInput.trim()
                                val extractedSn = parsed.extractedSN
                                val candidateSn = if (!extractedSn.isNullOrEmpty() &&
                                    (trimmedSn.isEmpty() || trimmedSn.uppercase(Locale.US) == state.bleCredentials?.normalizedSN)
                                ) {
                                    extractedSn
                                } else {
                                    trimmedSn
                                }
                                val validSn = NinebotBLECredentialParser.validateSN(candidateSn)
                                if (parsed.wasStructuredPayload && validSn.length < 8) {
                                    throw com.zyfzsi.ninebotdash.core.ble.NinebotBLEConfigException.InvalidSN()
                                }
                                val inheritedMac = if (state.bleCredentials?.normalizedSN == validSn) {
                                    state.bleCredentials.preferredDeviceAddress
                                } else {
                                    null
                                }
                                val inheritedDeviceName = if (state.bleCredentials?.normalizedSN == validSn) {
                                    state.bleCredentials.preferredDeviceName
                                } else {
                                    null
                                }
                                val inheritedAdvSnLen = if (state.bleCredentials?.normalizedSN == validSn) {
                                    state.bleCredentials.advertisedSNLength
                                } else {
                                    null
                                }
                                val matchedSelectedName = selectedDeviceName?.takeIf {
                                    it.uppercase(Locale.US) == validSn
                                }
                                val creds = NinebotBLECredentials.manualOffline(
                                    sn = validSn,
                                    bleKeyHex = parsed.bleKeyHex,
                                    preferredDeviceAddress = selectedMac ?: inheritedMac,
                                    preferredDeviceName = matchedSelectedName ?: inheritedDeviceName,
                                    advertisedSNLength = inheritedAdvSnLen,
                                    issuedAtEpochSec = parsed.issuedAtEpochSec,
                                    validityDurationRaw = parsed.validityDurationRaw,
                                    refreshWindowMinutes = parsed.refreshWindowMinutes
                                )
                                onSaveCredentials(creds)
                                snInput = creds.normalizedSN
                                credInput = ""
                                feedback = "已加密保存离线蓝牙凭证（SN：${creds.normalizedSN}，${creds.authorizationStatusSummary()}）"
                                feedbackError = false
                            } catch (e: Exception) {
                                feedback = e.message ?: "输入格式无效"
                                feedbackError = true
                            }
                        },
                        modifier = Modifier.weight(1f),
                        colors = ButtonDefaults.buttonColors(containerColor = DashColors.Cyan, contentColor = Color.Black)
                    ) {
                        Text("保存到本机", fontWeight = FontWeight.Bold)
                    }
                    if (state.bleCredentials != null) {
                        OutlinedButton(onClick = {
                            onClearCredentials()
                            snInput = ""
                            credInput = ""
                            selectedMac = null
                            selectedDeviceName = null
                            feedback = "已清除手动离线凭证"
                            feedbackError = false
                        }) {
                            Text("清除离线", color = DashColors.Red)
                        }
                    }
                }
            }

            // Vehicle board profile card
            DashCard {
                Text("车型配置", color = Color.White, fontWeight = FontWeight.SemiBold, fontSize = 14.sp)
                Spacer(Modifier.height(8.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                    val is2w = state.vehicleProfile.preset == NinebotVehicleProfile.Preset.MAINSTREAM_TWO_WHEELER
                    val isGt3 = state.vehicleProfile.preset == NinebotVehicleProfile.Preset.SCOOTER_GT3_SERIES
                    OutlinedButton(
                        onClick = {
                            onUpdateProfile(
                                NinebotVehicleProfile.DEFAULT_TWO_WHEELER.copy(
                                    powerDecodingMode = state.vehicleProfile.powerDecodingMode,
                                    rangeMode = state.vehicleProfile.rangeMode
                                )
                            )
                        },
                        modifier = Modifier.weight(1f),
                        border = BorderStroke(1.dp, if (is2w) DashColors.Cyan else DashColors.CardBorder)
                    ) {
                        Text("二轮默认", color = if (is2w) DashColors.Cyan else Color.White, fontSize = 12.sp)
                    }
                    OutlinedButton(
                        onClick = {
                            onUpdateProfile(
                                NinebotVehicleProfile.SCOOTER_GT3.copy(
                                    powerDecodingMode = state.vehicleProfile.powerDecodingMode,
                                    rangeMode = state.vehicleProfile.rangeMode
                                )
                            )
                        },
                        modifier = Modifier.weight(1f),
                        border = BorderStroke(1.dp, if (isGt3) DashColors.Cyan else DashColors.CardBorder)
                    ) {
                        Text("滑板车系列", color = if (isGt3) DashColors.Cyan else Color.White, fontSize = 12.sp)
                    }
                }
                Spacer(Modifier.height(10.dp))
                Text("剩余续航模式", color = Color.White, fontSize = 13.5.sp)
                Spacer(Modifier.height(6.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                    val isStandardRange = state.vehicleProfile.rangeMode == NinebotRangeMode.STANDARD
                    val isPreciseRange = state.vehicleProfile.rangeMode == NinebotRangeMode.PRECISE
                    OutlinedButton(
                        onClick = {
                            onUpdateProfile(state.vehicleProfile.copy(rangeMode = NinebotRangeMode.STANDARD))
                        },
                        modifier = Modifier.weight(1f),
                        border = BorderStroke(1.dp, if (isStandardRange) DashColors.Cyan else DashColors.CardBorder)
                    ) {
                        Text("标准预估 (0x25)", color = if (isStandardRange) DashColors.Cyan else Color.White, fontSize = 12.sp)
                    }
                    OutlinedButton(
                        onClick = {
                            onUpdateProfile(state.vehicleProfile.copy(rangeMode = NinebotRangeMode.PRECISE))
                        },
                        modifier = Modifier.weight(1f),
                        border = BorderStroke(1.dp, if (isPreciseRange) DashColors.Cyan else DashColors.CardBorder)
                    ) {
                        Text("动态精准 (0xAF)", color = if (isPreciseRange) DashColors.Cyan else Color.White, fontSize = 12.sp)
                    }
                }
                Spacer(Modifier.height(4.dp))
                Text(
                    "优先显示对应模式的车辆剩余续航，车型未返回时自动回退另一项",
                    color = DashColors.TextSecondary,
                    fontSize = 11.5.sp
                )
                Spacer(Modifier.height(10.dp))
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                    Column(modifier = Modifier.weight(1f).padding(end = 8.dp)) {
                        Text("第三方控制器功率兼容（SPD 等）", color = Color.White, fontSize = 13.5.sp)
                        Text(
                            "原厂车辆请保持关闭；改装 SPD 等控制器后若功率偏大或加速显示负数再开启",
                            color = DashColors.TextSecondary,
                            fontSize = 11.5.sp
                        )
                    }
                    Switch(
                        checked = state.vehicleProfile.powerDecodingMode == NinebotPowerDecodingMode.UNSIGNED_TENTH_WATT,
                        onCheckedChange = { enabled ->
                            onUpdateProfile(
                                state.vehicleProfile.copy(
                                    powerDecodingMode = if (enabled) {
                                        NinebotPowerDecodingMode.UNSIGNED_TENTH_WATT
                                    } else {
                                        NinebotPowerDecodingMode.STANDARD
                                    }
                                )
                            )
                        }
                    )
                }
                TextButton(onClick = { showAdvancedBoards = !showAdvancedBoards }) {
                    Text(if (showAdvancedBoards) "收起高级车型参数" else "展开高级车型参数（特殊车型调试用）", color = DashColors.Cyan, fontSize = 12.5.sp)
                }
                AnimatedVisibility(visible = showAdvancedBoards) {
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            OutlinedTextField(value = bleHex, onValueChange = { bleHex = it.uppercase() }, label = { Text("蓝牙参数 (04)") }, singleLine = true, modifier = Modifier.weight(1f))
                            OutlinedTextField(value = disHex, onValueChange = { disHex = it.uppercase() }, label = { Text("仪表参数 (01)") }, singleLine = true, modifier = Modifier.weight(1f))
                        }
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            OutlinedTextField(value = vcuHex, onValueChange = { vcuHex = it.uppercase() }, label = { Text("控制器 (09/16)") }, singleLine = true, modifier = Modifier.weight(1f))
                            OutlinedTextField(value = tftHex, onValueChange = { tftHex = it.uppercase() }, label = { Text("屏幕参数 (23)") }, singleLine = true, modifier = Modifier.weight(1f))
                        }
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            OutlinedTextField(value = voltBoardHex, onValueChange = { voltBoardHex = it.uppercase() }, label = { Text("电压模块 (01)") }, singleLine = true, modifier = Modifier.weight(1f))
                            OutlinedTextField(value = voltRegHex, onValueChange = { voltRegHex = it.uppercase() }, label = { Text("电压项 (33/B1)") }, singleLine = true, modifier = Modifier.weight(1f))
                        }
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            OutlinedTextField(value = nosBoardHex, onValueChange = { nosBoardHex = it.uppercase() }, label = { Text("氮气模块 (01)") }, singleLine = true, modifier = Modifier.weight(1f))
                            OutlinedTextField(value = nosRegHex, onValueChange = { nosRegHex = it.uppercase() }, label = { Text("氮气项 (5E)") }, singleLine = true, modifier = Modifier.weight(1f))
                        }
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            OutlinedTextField(value = gearBoardHex, onValueChange = { gearBoardHex = it.uppercase() }, label = { Text("档位模块 (01)") }, singleLine = true, modifier = Modifier.weight(1f))
                            OutlinedTextField(value = gearRegHex, onValueChange = { gearRegHex = it.uppercase() }, label = { Text("档位项 (09)") }, singleLine = true, modifier = Modifier.weight(1f))
                        }
                        val liveGear = state.bleTelemetry.gearReading
                        if (liveGear.hasData && liveGear.rawValue != null) {
                            Text("当前读取档位：${liveGear.label}（原始值 ${liveGear.rawValue}）", color = DashColors.Cyan, fontSize = 11.5.sp)
                        }
                        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                            Text("自动匹配车辆电压读取方式", color = Color.White, fontSize = 12.sp, modifier = Modifier.weight(1f))
                            Switch(checked = autoProbeVoltage, onCheckedChange = { autoProbeVoltage = it })
                        }
                        if (state.bleTelemetry.activeVoltageSourceDesc != null) {
                            Text("已自动匹配车辆实时电压来源", color = DashColors.Cyan, fontSize = 11.5.sp)
                        }
                        Button(onClick = {
                            val b = bleHex.trim().toIntOrNull(16)
                            val d = disHex.trim().toIntOrNull(16)
                            val v = vcuHex.trim().toIntOrNull(16)
                            val t = tftHex.trim().toIntOrNull(16)
                            val vb = voltBoardHex.trim().toIntOrNull(16)
                            val vr = voltRegHex.trim().toIntOrNull(16)
                            val nb = nosBoardHex.trim().toIntOrNull(16)
                            val nr = nosRegHex.trim().toIntOrNull(16)
                            val gb = gearBoardHex.trim().toIntOrNull(16)
                            val gr = gearRegHex.trim().toIntOrNull(16)
                            if (b != null && d != null && v != null && t != null && vb != null && vr != null && nb != null && nr != null && gb != null && gr != null) {
                                val nextProfile = state.vehicleProfile
                                    .withBoardOverrides(b, d, v, t)
                                    .copy(
                                        voltageReg = NinebotRegisterSpec(vb and 0xFF, vr and 0xFF, 2),
                                        nosReg = NinebotRegisterSpec(nb and 0xFF, nr and 0xFF, 2),
                                        gearReg = NinebotRegisterSpec(gb and 0xFF, gr and 0xFF, 2),
                                        autoProbeVoltageRegister = autoProbeVoltage
                                    )
                                onUpdateProfile(nextProfile)
                                feedback = "自定义车型参数已保存"
                                feedbackError = false
                            } else {
                                feedback = "请输入 2 位有效参数（如 01、09、33、5E）"
                                feedbackError = true
                            }
                        }) {
                            Text("应用自定义参数")
                        }
                    }
                }
            }

            // Safety guide
            DashCard {
                Text(
                    if (showUsageGuide) "收起蓝牙连接使用说明与安全提示" else "展开蓝牙连接使用说明与安全提示",
                    color = DashColors.Cyan,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.clickable { showUsageGuide = !showUsageGuide }
                )
                AnimatedVisibility(visible = showUsageGuide) {
                    Text(
                        "\n1. 一键蓝牙配对（推荐）：车辆通电靠近车头并彻底关闭官方「九号出行」，点「扫描附近九号车辆并一键配对」，等提示「车机已就绪」后短按车上 P 键即可自动保存、自动开启「投屏时自动开启仪表画面」并直连。\n" +
                            "2. 或手动导入离线凭证（优先读取）：若已备好本车离线凭证并希望与官方 App 共用，也可在上方手动粘贴保存；同时存在离线凭证和本机配对密钥时始终优先离线凭证，配对密钥可左滑单独删除。\n" +
                            "3. 安全提醒：蓝牙连接仅用于读取骑行数据与可选的仪表画面联动，绝不修改任何车辆控制参数；切回「九号出行」后若连接失效，点「一键重新配对」即可恢复。",
                        color = DashColors.TextSecondary,
                        fontSize = 12.sp,
                        lineHeight = 18.sp
                    )
                }
            }
            Spacer(Modifier.height(24.dp))
        }
    }

    if (showOneClickPairScannerDialog) {
        val candidates = state.discoveredBleDevices.filter { it.isNinebotCandidate }
        AlertDialog(
            onDismissRequest = {
                onStopScan()
                showOneClickPairScannerDialog = false
            },
            title = { Text("选择九号车辆一键配对", fontWeight = FontWeight.Bold) },
            text = {
                Column(
                    modifier = Modifier.verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Text(
                        "请确保车辆已通电、靠近车头，且已彻底关闭官方「九号出行」。点选车辆后请等待提示「车机已就绪」再按车上的 P 键。",
                        fontSize = 11.5.sp,
                        lineHeight = 17.sp,
                        color = DashColors.TextSecondary
                    )
                    if (candidates.isEmpty()) {
                        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(vertical = 6.dp)) {
                            CircularProgressIndicator(modifier = Modifier.size(18.dp), strokeWidth = 2.dp)
                            Spacer(Modifier.width(10.dp))
                            Text("正在扫描附近九号车辆…", fontSize = 12.5.sp)
                        }
                    } else {
                        candidates.take(12).forEach { dev ->
                            val eligible = dev.supportsOneClickPairing
                            val detail = when {
                                dev.ninebotAdvertisement != null && !dev.ninebotAdvertisement!!.supportsLocalPairing ->
                                    "当前车辆广播暂不支持本机一键配对"
                                !dev.isConnectable -> "已识别广播，等待车辆进入可连接状态"
                                dev.name.startsWith("Ninebot BLE") -> "已识别九号广播，等待车辆上报蓝牙名称…"
                                eligible -> "点击发起配对，随后按提示短按 P 键"
                                else -> "等待完整车辆蓝牙名称…"
                            }
                            Surface(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clickable(enabled = eligible) {
                                        onStopScan()
                                        showOneClickPairScannerDialog = false
                                        onStartOneClickPair(dev)
                                    },
                                color = if (eligible) Color(0x1800E5FF) else Color(0x0FFFFFFF),
                                shape = RoundedCornerShape(8.dp),
                                border = BorderStroke(
                                    1.dp,
                                    if (eligible) DashColors.Cyan.copy(alpha = 0.35f) else DashColors.CardBorder
                                )
                            ) {
                                Row(modifier = Modifier.padding(10.dp), verticalAlignment = Alignment.CenterVertically) {
                                    Column(modifier = Modifier.weight(1f)) {
                                        Text(
                                            dev.name,
                                            fontWeight = FontWeight.Bold,
                                            fontFamily = FontFamily.Monospace,
                                            fontSize = 13.sp,
                                            color = if (eligible) Color.White else DashColors.TextSecondary
                                        )
                                        Text(detail, fontSize = 11.sp, color = DashColors.TextSecondary)
                                    }
                                    Spacer(Modifier.width(8.dp))
                                    Text(
                                        when {
                                            !eligible -> "不可配对"
                                            dev.rssi == 0 -> "系统已连"
                                            dev.rssi >= -65 -> "信号强"
                                            dev.rssi >= -80 -> "信号中"
                                            else -> "信号弱"
                                        },
                                        fontSize = 11.5.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        color = if (eligible) DashColors.Green else DashColors.Amber
                                    )
                                }
                            }
                        }
                    }
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    onStopScan()
                    showOneClickPairScannerDialog = false
                }) { Text("关闭") }
            }
        )
    }

    if (showScannerDialog) {
        AlertDialog(
            onDismissRequest = {
                onStopScan()
                showScannerDialog = false
            },
            title = { Text("扫描附近九号车辆 SN", fontWeight = FontWeight.Bold) },
            text = {
                Column(
                    modifier = Modifier.verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    if (state.discoveredBleDevices.isEmpty()) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            CircularProgressIndicator(modifier = Modifier.size(18.dp), strokeWidth = 2.dp)
                            Spacer(Modifier.width(10.dp))
                            Text("正在扫描附近蓝牙设备…（请确保车辆已通电）", fontSize = 12.5.sp)
                        }
                    } else {
                        state.discoveredBleDevices.take(10).forEach { dev ->
                            Surface(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clickable {
                                        val rawName = dev.name.trim()
                                        val candidate = rawName.uppercase(Locale.US)
                                        if (dev.looksLikeNinebotSN || snInput.isBlank()) {
                                            snInput = candidate
                                        }
                                        selectedDeviceName = rawName.takeIf { it.isNotEmpty() }
                                        selectedMac = dev.id
                                        onStopScan()
                                        showScannerDialog = false
                                    },
                                color = Color(0x14FFFFFF),
                                shape = RoundedCornerShape(8.dp)
                            ) {
                                Row(modifier = Modifier.padding(10.dp), verticalAlignment = Alignment.CenterVertically) {
                                    Column(modifier = Modifier.weight(1f)) {
                                        Text(dev.name, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace, fontSize = 13.sp)
                                    }
                                    Text(
                                        when {
                                            dev.rssi == 0 -> "系统已连"
                                            dev.rssi >= -65 -> "信号强"
                                            dev.rssi >= -80 -> "信号中"
                                            else -> "信号弱"
                                        },
                                        fontSize = 11.5.sp,
                                        color = DashColors.Cyan
                                    )
                                }
                            }
                        }
                    }
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    onStopScan()
                    showScannerDialog = false
                }) { Text("关闭") }
            }
        )
    }

    if (showDeletePairedKeyDialog) {
        val hasManualOffline = state.bleCredentials?.isConfigured == true
        AlertDialog(
            onDismissRequest = { showDeletePairedKeyDialog = false },
            title = { Text("删除本机配对密钥？", fontWeight = FontWeight.Bold) },
            text = {
                Text(
                    if (hasManualOffline) {
                        "仅删除通过一键配对生成的本机密钥，保留已导入的手动离线凭证；后续如需使用可重新一键配对。"
                    } else {
                        "删除后将断开当前车辆蓝牙连接；如需继续使用可重新一键配对或导入手动离线凭证。"
                    },
                    fontSize = 13.sp,
                    lineHeight = 19.sp
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    showDeletePairedKeyDialog = false
                    onClearPairedCredentials()
                }) {
                    Text("确认删除", color = DashColors.Red, fontWeight = FontWeight.Bold)
                }
            },
            dismissButton = {
                TextButton(onClick = { showDeletePairedKeyDialog = false }) {
                    Text("取消")
                }
            }
        )
    }
}
