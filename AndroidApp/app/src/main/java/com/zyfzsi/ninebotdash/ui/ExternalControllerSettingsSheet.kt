// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.ui

import android.os.SystemClock
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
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
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.zyfzsi.ninebotdash.core.ble.BLEDiscoveredDevice
import com.zyfzsi.ninebotdash.core.controller.ExternalControllerConfig
import com.zyfzsi.ninebotdash.core.controller.ExternalControllerConnectionState
import com.zyfzsi.ninebotdash.core.controller.ExternalControllerKind
import com.zyfzsi.ninebotdash.core.controller.ExternalControllerRegistry
import com.zyfzsi.ninebotdash.core.controller.ExternalControllerWheelPreset
import com.zyfzsi.ninebotdash.core.controller.YanxinBLEConstants
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySnapshot
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySource
import com.zyfzsi.ninebotdash.service.DashboardUiState
import kotlinx.coroutines.delay
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt

/**
 * Dedicated settings sheet for external motor controllers (FarDriver, and future Votol/VESC/Lingbo...).
 * Independent from Ninebot vehicle BLE so both connections stay online simultaneously.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ExternalControllerSettingsSheet(
    state: DashboardUiState,
    onDismiss: () -> Unit,
    onUpdateConfig: (ExternalControllerConfig) -> Unit,
    onSelectDevice: (BLEDiscoveredDevice) -> Unit,
    onToggleConnection: () -> Unit,
    onDisconnect: () -> Unit,
    onRequestReSyncParams: () -> Unit,
    onStartScan: () -> Unit,
    onStopScan: () -> Unit
) {
    val cfg = state.externalControllerConfig

    var deviceNameDraft by remember { mutableStateOf(cfg.deviceNameHint) }
    var lingboPasswordDraft by remember { mutableStateOf(cfg.lingboBondPassword) }
    var yanxinPasswordDraft by remember { mutableStateOf(cfg.yanxinPassword) }
    var wheelCircDraft by remember { mutableStateOf(String.format(Locale.US, "%.2f", cfg.wheelCircumferenceMeters)) }
    var polePairsDraft by remember { mutableStateOf(cfg.motorPolePairs.toString()) }
    var gearRatioDraft by remember { mutableStateOf(String.format(Locale.US, "%.2f", cfg.gearRatio)) }
    var calibrationPercent by remember { mutableFloatStateOf((cfg.speedCalibrationFactor * 100.0).roundToInt().toFloat()) }
    var feedbackText by remember { mutableStateOf<String?>(null) }
    var feedbackError by remember { mutableStateOf(false) }
    var pinFeedbackText by remember { mutableStateOf<String?>(null) }
    var pinFeedbackError by remember { mutableStateOf(false) }
    var showScannerDialog by remember { mutableStateOf(false) }
    var showAllScannerDevices by remember { mutableStateOf(false) }
    var showGuide by remember { mutableStateOf(false) }
    var freshnessTickMs by remember { mutableLongStateOf(System.currentTimeMillis()) }

    LaunchedEffect(state.controllerState.isConnected) {
        while (state.controllerState.isConnected) {
            freshnessTickMs = System.currentTimeMillis()
            delay(1_000L)
        }
    }

    LaunchedEffect(cfg) {
        deviceNameDraft = cfg.deviceNameHint
        lingboPasswordDraft = cfg.lingboBondPassword
        yanxinPasswordDraft = cfg.yanxinPassword
        wheelCircDraft = String.format(Locale.US, "%.2f", cfg.wheelCircumferenceMeters)
        polePairsDraft = cfg.motorPolePairs.toString()
        gearRatioDraft = String.format(Locale.US, "%.2f", cfg.gearRatio)
        calibrationPercent = (cfg.speedCalibrationFactor * 100.0).roundToInt().toFloat()
    }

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
                "外接控制器",
                color = Color.White,
                fontWeight = FontWeight.Bold,
                fontSize = 18.sp
            )

            // 1. Enable & Controller brand
            DashCard {
                Text("基础开关", color = DashColors.Cyan, fontWeight = FontWeight.Bold, fontSize = 13.sp)
                Spacer(Modifier.height(6.dp))
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text("启用外接控制器连接", color = Color.White, fontSize = 14.sp, fontWeight = FontWeight.Medium)
                        Text(
                            "与九号车辆蓝牙完全独立，可同时连接互不冲突",
                            color = DashColors.TextSecondary,
                            fontSize = 11.5.sp
                        )
                    }
                    Switch(
                        checked = cfg.enabled,
                        onCheckedChange = { enabled ->
                            onUpdateConfig(cfg.copy(enabled = enabled))
                        }
                    )
                }

                if (!cfg.enabled) {
                    Spacer(Modifier.height(6.dp))
                    Text(
                        "适用于加装或改装第三方控制器（如远驱、凌博、速牛、SPD、AUSI、APT、雁鑫 等）的车辆；关闭后不会扫描或占用蓝牙资源。",
                        color = DashColors.TextSecondary,
                        fontSize = 11.5.sp
                    )
                } else {
                    Spacer(Modifier.height(10.dp))
                    Text("控制器品牌", color = Color.White, fontSize = 13.sp)
                    Spacer(Modifier.height(6.dp))
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        ExternalControllerKind.entries.chunked(2).forEach { rowKinds ->
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(6.dp)
                            ) {
                                rowKinds.forEach { kind ->
                                    val isSel = cfg.kind == kind
                                    Surface(
                                        modifier = Modifier.weight(1f),
                                        onClick = { onUpdateConfig(cfg.copy(kind = kind)) },
                                        color = if (isSel) DashColors.CyanMuted else Color(0x0AFFFFFF),
                                        border = BorderStroke(1.dp, if (isSel) DashColors.Cyan else DashColors.CardBorder),
                                        shape = RoundedCornerShape(8.dp)
                                    ) {
                                        Text(
                                            kind.displayName,
                                            color = if (isSel) DashColors.Cyan else Color.White,
                                            fontWeight = if (isSel) FontWeight.Bold else FontWeight.Medium,
                                            fontSize = 12.sp,
                                            modifier = Modifier.padding(vertical = 8.dp, horizontal = 10.dp),
                                            maxLines = 1
                                        )
                                    }
                                }
                                if (rowKinds.size == 1) {
                                    Spacer(Modifier.weight(1f))
                                }
                            }
                        }
                    }
                    Spacer(Modifier.height(4.dp))
                    Text(cfg.kind.subtitle, color = DashColors.TextSecondary, fontSize = 11.5.sp)
                    if (cfg.kind.isAPTVariant) {
                        Spacer(Modifier.height(4.dp))
                        Text(
                            "F300、F750 等销售型号可能只显示 APT。协议不明时请选择「APT 自动识别」，也可手动指定已知协议。",
                            color = DashColors.TextSecondary,
                            fontSize = 11.5.sp
                        )
                    } else if (cfg.kind == ExternalControllerKind.AUSI) {
                        Spacer(Modifier.height(4.dp))
                        Text(
                            "部分早期或安沛代工的 AUSI 型号使用 APT 协议；若连接后无车速，可切换至「APT（AUSI 版）」尝试。",
                            color = DashColors.TextSecondary,
                            fontSize = 11.5.sp
                        )
                    }

                    if (cfg.kind == ExternalControllerKind.LINGBO) {
                        Spacer(Modifier.height(10.dp))
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            OutlinedTextField(
                                value = lingboPasswordDraft,
                                onValueChange = { raw ->
                                    lingboPasswordDraft = raw.take(16)
                                },
                                label = { Text("连接密码（可选，6 位数字）") },
                                placeholder = { Text("无密码留空") },
                                visualTransformation = PasswordVisualTransformation(),
                                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword),
                                singleLine = true,
                                modifier = Modifier.weight(1f)
                            )
                            OutlinedButton(
                                onClick = {
                                    val trimmed = lingboPasswordDraft.trim()
                                    val isExactSixDigits = trimmed.length == 6 && trimmed.all { it in '0'..'9' }
                                    if (trimmed.isNotEmpty() && !isExactSixDigits) {
                                        pinFeedbackText = "密码必须为精确 6 位数字（当前输入 ${trimmed.length} 位），或留空表示无密码"
                                        pinFeedbackError = true
                                    } else {
                                        onUpdateConfig(cfg.copy(lingboBondPassword = trimmed))
                                        pinFeedbackText = if (trimmed.isEmpty()) "已清除凌博连接密码" else "已保存凌博连接密码"
                                        pinFeedbackError = false
                                    }
                                },
                                border = BorderStroke(1.dp, DashColors.Cyan.copy(alpha = 0.6f))
                            ) {
                                Text("保存密码", color = DashColors.Cyan, fontSize = 12.sp)
                            }
                        }
                        Spacer(Modifier.height(4.dp))
                        Text(
                            if (cfg.lingboBondPassword.length == 6) {
                                "已设置 6 位连接密码（无密码车型清空保存即可）"
                            } else {
                                "无密码车型留空即可，填好后在连接时自动校验"
                            },
                            color = if (cfg.lingboBondPassword.length == 6) DashColors.Green else DashColors.TextSecondary,
                            fontSize = 11.sp
                        )
                        if (pinFeedbackText != null) {
                            Spacer(Modifier.height(4.dp))
                            Text(
                                pinFeedbackText!!,
                                color = if (pinFeedbackError) DashColors.Red else DashColors.Green,
                                fontSize = 11.5.sp
                            )
                        }
                    } else if (cfg.kind == ExternalControllerKind.YANXIN) {
                        Spacer(Modifier.height(10.dp))
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            OutlinedTextField(
                                value = yanxinPasswordDraft,
                                onValueChange = { raw ->
                                    yanxinPasswordDraft = raw.take(16)
                                },
                                label = { Text("连接密码（可选，4 位字符）") },
                                placeholder = { Text("无密码留空") },
                                visualTransformation = PasswordVisualTransformation(),
                                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Ascii),
                                singleLine = true,
                                modifier = Modifier.weight(1f)
                            )
                            OutlinedButton(
                                onClick = {
                                    val trimmed = yanxinPasswordDraft.trim()
                                    val sanitized = YanxinBLEConstants.sanitizePassword(trimmed)
                                    if (trimmed.isNotEmpty() && sanitized.length != 4) {
                                        pinFeedbackText = "密码必须为精确 4 位可见 ASCII 字符（当前输入 ${trimmed.length} 位），或留空表示无密码"
                                        pinFeedbackError = true
                                    } else {
                                        onUpdateConfig(cfg.copy(yanxinPassword = sanitized))
                                        pinFeedbackText = if (sanitized.isEmpty()) "已清除雁鑫连接密码" else "已保存雁鑫连接密码"
                                        pinFeedbackError = false
                                    }
                                },
                                border = BorderStroke(1.dp, DashColors.Cyan.copy(alpha = 0.6f))
                            ) {
                                Text("保存密码", color = DashColors.Cyan, fontSize = 12.sp)
                            }
                        }
                        Spacer(Modifier.height(4.dp))
                        Text(
                            if (cfg.yanxinPassword.length == 4) {
                                "已设置 4 位连接密码（无密码车型清空保存即可）"
                            } else {
                                "无密码车型留空即可，填好后在连接握手时自动校验"
                            },
                            color = if (cfg.yanxinPassword.length == 4) DashColors.Green else DashColors.TextSecondary,
                            fontSize = 11.sp
                        )
                        if (pinFeedbackText != null) {
                            Spacer(Modifier.height(4.dp))
                            Text(
                                pinFeedbackText!!,
                                color = if (pinFeedbackError) DashColors.Red else DashColors.Green,
                                fontSize = 11.5.sp
                            )
                        }
                    }
                }
            }

            if (cfg.enabled) {
                // 2. Connection status & telemetry options
                val statusDot = when (state.controllerState) {
                    is ExternalControllerConnectionState.Connected -> DashColors.Green
                    is ExternalControllerConnectionState.Scanning,
                    is ExternalControllerConnectionState.Connecting,
                    is ExternalControllerConnectionState.Reconnecting -> DashColors.Amber
                    is ExternalControllerConnectionState.Error -> DashColors.Red
                    ExternalControllerConnectionState.Disconnected -> Color.Gray
                }
                DashCard {
                    Text("连接状态（仅读取数据，绝不改参数）", color = DashColors.Cyan, fontWeight = FontWeight.Bold, fontSize = 13.sp)
                    Spacer(Modifier.height(8.dp))
                    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                        Box(Modifier.size(10.dp).clip(CircleShape).background(statusDot))
                        Spacer(Modifier.width(8.dp))
                        Text(
                            state.controllerState.statusText,
                            color = Color.White,
                            fontWeight = FontWeight.SemiBold,
                            fontSize = 13.5.sp,
                            modifier = Modifier.weight(1f),
                            maxLines = 2
                        )
                        Button(
                            onClick = onToggleConnection,
                            enabled = cfg.isDeviceConfigured || state.isControllerActive,
                            contentPadding = PaddingValues(horizontal = 14.dp, vertical = 6.dp),
                            shape = RoundedCornerShape(10.dp),
                            colors = ButtonDefaults.buttonColors(
                                containerColor = if (state.isControllerActive) DashColors.Red else DashColors.Cyan,
                                contentColor = if (state.isControllerActive) Color.White else Color.Black
                            )
                        ) {
                            Text(if (state.isControllerActive) "断开" else "连接控制器", fontWeight = FontWeight.Bold, fontSize = 12.sp)
                        }
                    }

                    val speedSourceName = when (state.activeTelemetrySource) {
                        TelemetrySource.EXTERNAL_CONTROLLER -> "外接控制器"
                        TelemetrySource.VEHICLE_BLE -> "九号车辆蓝牙"
                        TelemetrySource.GPS_IMU -> "手机 GPS / IMU"
                        TelemetrySource.DEMO -> "模拟骑行"
                    }
                    Spacer(Modifier.height(8.dp))
                    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                        Text("仪表当前车速来源", color = DashColors.TextSecondary, fontSize = 12.5.sp, modifier = Modifier.weight(1f))
                        Text(speedSourceName, color = Color.White, fontSize = 12.5.sp, fontWeight = FontWeight.Medium)
                    }

                    if (state.controllerState.isConnected) {
                        val t = state.controllerTelemetry
                        val nowUptimeSec = SystemClock.elapsedRealtimeNanos() / 1_000_000_000.0
                        val freshSpeed = t.freshSpeedKmh(uptimeSec = nowUptimeSec, nowWallMs = freshnessTickMs)
                        val spd = freshSpeed?.let { String.format(Locale.US, "%.1f km/h", it) } ?: "等待车速"
                        val pwr = TelemetrySnapshot.formatPower(t.powerWatts)
                        val volt = t.packVoltageVolts?.let { String.format(Locale.US, "%.1fV", it) } ?: "--"
                        Spacer(Modifier.height(6.dp))
                        Text(
                            "控制器 $spd | 功率 $pwr | 电压 $volt",
                            color = DashColors.Cyan,
                            fontSize = 12.sp,
                            fontFamily = FontFamily.Monospace
                        )
                        if (cfg.kind == ExternalControllerKind.APT_AUTO && freshSpeed != null && t.detectedProtocolLabel != null) {
                            Text(
                                "实时协议 ${t.detectedProtocolLabel}",
                                color = DashColors.Cyan,
                                fontSize = 11.5.sp,
                                fontFamily = FontFamily.Monospace
                            )
                        }
                    }

                    Spacer(Modifier.height(8.dp))
                    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text("使用控制器实时车速", color = Color.White, fontSize = 13.5.sp)
                            Text(
                                "关闭后车速改用九号蓝牙或手机测速，仍保留实时功率与电压",
                                color = DashColors.TextSecondary,
                                fontSize = 11.5.sp
                            )
                        }
                        Switch(
                            checked = cfg.useControllerSpeed,
                            onCheckedChange = { onUpdateConfig(cfg.copy(useControllerSpeed = it)) }
                        )
                    }

                    if (cfg.useControllerSpeed) {
                        Spacer(Modifier.height(6.dp))
                        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                            Column(modifier = Modifier.weight(1f)) {
                                Text("加速防延迟补偿", color = Color.White, fontSize = 13.5.sp)
                                Text(
                                    "默认关闭。仅在感觉起步或刹车明显滞后时开启，正常情况下开启可能导致急加速表显偏高",
                                    color = DashColors.TextSecondary,
                                    fontSize = 11.5.sp
                                )
                            }
                            Switch(
                                checked = cfg.imuLeadCompensationEnabled,
                                onCheckedChange = { onUpdateConfig(cfg.copy(imuLeadCompensationEnabled = it)) }
                            )
                        }
                    }

                    Spacer(Modifier.height(6.dp))
                    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                        Text("开始投屏时自动连接控制器", color = Color.White, fontSize = 13.5.sp, modifier = Modifier.weight(1f))
                        Switch(
                            checked = cfg.autoConnectOnStream,
                            onCheckedChange = { onUpdateConfig(cfg.copy(autoConnectOnStream = it)) }
                        )
                    }
                }

                // 3. Target device selection
                DashCard {
                    Text("目标控制器设备", color = DashColors.Cyan, fontWeight = FontWeight.Bold, fontSize = 13.sp)
                    Spacer(Modifier.height(8.dp))
                    OutlinedTextField(
                        value = deviceNameDraft,
                        onValueChange = { deviceNameDraft = it },
                        label = { Text("控制器名称（扫描自动填入或手动输入）") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth()
                    )
                    Spacer(Modifier.height(8.dp))
                    OutlinedButton(
                        onClick = {
                            onStartScan()
                            showScannerDialog = true
                        },
                        modifier = Modifier.fillMaxWidth(),
                        border = BorderStroke(1.dp, DashColors.Cyan.copy(alpha = 0.6f))
                    ) {
                        Text("扫描附近控制器并选择", color = DashColors.Cyan, fontWeight = FontWeight.SemiBold)
                    }
                    Spacer(Modifier.height(8.dp))
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Button(
                            onClick = {
                                val trimmed = deviceNameDraft.trim()
                                if (trimmed.isEmpty()) {
                                    feedbackText = "请输入控制器蓝牙名称，或点击上方扫描选择"
                                    feedbackError = true
                                } else if (BLEDiscoveredDevice(id = "", name = trimmed, rssi = 0, advertisesNUS = false).looksLikeNinebotSN) {
                                    feedbackText = "不可将九号车辆主蓝牙 SN 作为外接控制器设备"
                                    feedbackError = true
                                } else {
                                    val changed = !cfg.deviceNameHint.equals(trimmed, ignoreCase = true)
                                    onUpdateConfig(
                                        cfg.copy(
                                            deviceNameHint = trimmed,
                                            preferredDeviceID = if (changed) null else cfg.preferredDeviceID,
                                            lingboBondPassword = if (changed) "" else cfg.lingboBondPassword,
                                            yanxinPassword = if (changed) "" else cfg.yanxinPassword,
                                            lastAutoSyncedSummary = if (changed) null else cfg.lastAutoSyncedSummary
                                        )
                                    )
                                    if (changed) {
                                        lingboPasswordDraft = ""
                                        yanxinPasswordDraft = ""
                                    }
                                    feedbackText = "已保存控制器名称：$trimmed"
                                    feedbackError = false
                                }
                            },
                            modifier = Modifier.weight(1f),
                            colors = ButtonDefaults.buttonColors(containerColor = DashColors.Cyan, contentColor = Color.Black)
                        ) {
                            Text("保存设备名", fontWeight = FontWeight.Bold)
                        }
                        if (cfg.isDeviceConfigured) {
                            OutlinedButton(
                                onClick = {
                                    onDisconnect()
                                    onUpdateConfig(
                                        cfg.copy(
                                            deviceNameHint = "",
                                            preferredDeviceID = null,
                                            lingboBondPassword = "",
                                            yanxinPassword = "",
                                            lastAutoSyncedSummary = null
                                        )
                                    )
                                    deviceNameDraft = ""
                                    lingboPasswordDraft = ""
                                    yanxinPasswordDraft = ""
                                    pinFeedbackText = null
                                    feedbackText = "已清除已保存的控制器设备"
                                    feedbackError = false
                                },
                                border = BorderStroke(1.dp, DashColors.Red.copy(alpha = 0.6f))
                            ) {
                                Text("清除设备", color = DashColors.Red)
                            }
                        }
                    }
                    Spacer(Modifier.height(6.dp))
                    Text(
                        "部分控制器每次重新通电都会更换地址，按名称保存即可在通电后自动识别重连。",
                        color = DashColors.TextSecondary,
                        fontSize = 11.5.sp
                    )
                }

                // 4. Auto parameter sync & speed calibration
                DashCard {
                    Text("参数自动同步与车速校准", color = DashColors.Cyan, fontWeight = FontWeight.Bold, fontSize = 13.sp)
                    Spacer(Modifier.height(6.dp))

                    if (cfg.kind.supportsAutoReadParams) {
                        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                            Column(modifier = Modifier.weight(1f)) {
                                Text("连上后自动读取并写入参数", color = Color.White, fontSize = 13.5.sp)
                                Text(
                                    "自动从控制器读取轮胎周长、传动比等规格并保存，手动微调后不会被覆盖",
                                    color = DashColors.TextSecondary,
                                    fontSize = 11.5.sp
                                )
                            }
                            Switch(
                                checked = cfg.autoSyncParamsOnConnect,
                                onCheckedChange = { onUpdateConfig(cfg.copy(autoSyncParamsOnConnect = it)) }
                            )
                        }

                        if (!cfg.lastAutoSyncedSummary.isNullOrEmpty()) {
                            Spacer(Modifier.height(6.dp))
                            Text(
                                "已自动读取：${cfg.lastAutoSyncedSummary}",
                                color = DashColors.Green,
                                fontSize = 12.sp,
                                fontWeight = FontWeight.Medium
                            )
                        }

                        if (state.controllerState.isConnected) {
                            Spacer(Modifier.height(8.dp))
                            OutlinedButton(
                                onClick = {
                                    onRequestReSyncParams()
                                    feedbackText = "已重新从控制器读取并写入最新参数"
                                    feedbackError = false
                                },
                                modifier = Modifier.fillMaxWidth(),
                                border = BorderStroke(1.dp, DashColors.Green.copy(alpha = 0.6f))
                            ) {
                                Text("重新读取控制器参数并覆盖", color = DashColors.Green, fontSize = 12.5.sp)
                            }
                        }
                        Spacer(Modifier.height(10.dp))
                    }

                    Text("常用轮径快捷选择", color = DashColors.TextSecondary, fontSize = 12.sp)
                    Spacer(Modifier.height(6.dp))
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                        ExternalControllerWheelPreset.entries.forEach { preset ->
                            val isSel = ExternalControllerWheelPreset.matching(cfg.wheelCircumferenceMeters) == preset
                            Surface(
                                modifier = Modifier.weight(1f),
                                onClick = {
                                    onUpdateConfig(
                                        cfg.copy(
                                            wheelCircumferenceMeters = preset.circumferenceMeters,
                                            manualOverrideWheelCircumference = true
                                        )
                                    )
                                    wheelCircDraft = String.format(Locale.US, "%.2f", preset.circumferenceMeters)
                                    feedbackText = String.format(
                                        Locale.US,
                                        "已设为 %s（周长 %.2f 米）",
                                        preset.displayName,
                                        preset.circumferenceMeters
                                    )
                                    feedbackError = false
                                },
                                color = if (isSel) DashColors.CyanMuted else Color(0x0AFFFFFF),
                                border = BorderStroke(1.dp, if (isSel) DashColors.Cyan else DashColors.CardBorder),
                                shape = RoundedCornerShape(8.dp)
                            ) {
                                Text(
                                    preset.displayName,
                                    color = if (isSel) DashColors.Cyan else Color.White,
                                    fontWeight = if (isSel) FontWeight.Bold else FontWeight.Medium,
                                    fontSize = 11.5.sp,
                                    modifier = Modifier.padding(vertical = 7.dp, horizontal = 4.dp),
                                    maxLines = 1
                                )
                            }
                        }
                    }

                    Spacer(Modifier.height(10.dp))
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedTextField(
                            value = wheelCircDraft,
                            onValueChange = { wheelCircDraft = it },
                            label = { Text("轮胎周长(米)") },
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                            singleLine = true,
                            modifier = Modifier.weight(1f)
                        )
                        if (cfg.kind.usesPolePairsForSpeed) {
                            OutlinedTextField(
                                value = polePairsDraft,
                                onValueChange = { polePairsDraft = it.filter { ch -> ch.isDigit() } },
                                label = { Text("电机极对数") },
                                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                                singleLine = true,
                                modifier = Modifier.weight(1f)
                            )
                        }
                        OutlinedTextField(
                            value = gearRatioDraft,
                            onValueChange = { gearRatioDraft = it },
                            label = { Text("传动比") },
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                            singleLine = true,
                            modifier = Modifier.weight(1f)
                        )
                    }
                    Spacer(Modifier.height(4.dp))
                    Text(
                        if (cfg.kind.usesPolePairsForSpeed) {
                            "直驱轮毂电机传动比保持 1.0，中置电机按实际减速比填写"
                        } else {
                            "当前控制器直接输出电机转速，无需设置极对数；直驱轮毂电机传动比保持 1.0"
                        },
                        color = DashColors.TextSecondary,
                        fontSize = 11.sp
                    )

                    Spacer(Modifier.height(10.dp))
                    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                        Text("车速微调比例", color = Color.White, fontSize = 13.sp, modifier = Modifier.weight(1f))
                        Text(
                            "${calibrationPercent.roundToInt()}%",
                            color = DashColors.Cyan,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace,
                            fontSize = 13.5.sp
                        )
                    }
                    Slider(
                        value = calibrationPercent,
                        onValueChange = { calibrationPercent = it },
                        onValueChangeFinished = {
                            onUpdateConfig(cfg.copy(speedCalibrationFactor = calibrationPercent.roundToInt() / 100.0))
                        },
                        valueRange = 70f..130f,
                        steps = 59,
                        colors = SliderDefaults.colors(
                            thumbColor = DashColors.Cyan,
                            activeTrackColor = DashColors.Cyan
                        )
                    )

                    if (feedbackText != null) {
                        Text(
                            feedbackText!!,
                            color = if (feedbackError) DashColors.Red else DashColors.Green,
                            fontSize = 12.sp
                        )
                        Spacer(Modifier.height(6.dp))
                    }

                    Button(
                        onClick = {
                            val circ = wheelCircDraft.trim().toDoubleOrNull()
                            val poles = if (cfg.kind.usesPolePairsForSpeed) polePairsDraft.trim().toIntOrNull() else cfg.motorPolePairs
                            val ratio = gearRatioDraft.trim().toDoubleOrNull()
                            when {
                                circ == null || circ !in 0.50..3.00 -> {
                                    feedbackText = "请输入 0.50 ~ 3.00 米之间的有效轮胎周长"
                                    feedbackError = true
                                }
                                cfg.kind.usesPolePairsForSpeed && (poles == null || poles !in 1..64) -> {
                                    feedbackText = "请输入 1 ~ 64 之间的有效电机极对数"
                                    feedbackError = true
                                }
                                ratio == null || ratio !in 0.2..20.0 -> {
                                    feedbackText = "请输入 0.2 ~ 20.0 之间的有效传动比"
                                    feedbackError = true
                                }
                                else -> {
                                    val finalPoles = poles ?: cfg.motorPolePairs
                                    val next = cfg.copy(
                                        wheelCircumferenceMeters = circ,
                                        motorPolePairs = finalPoles,
                                        gearRatio = ratio,
                                        speedCalibrationFactor = calibrationPercent.roundToInt() / 100.0,
                                        manualOverrideWheelCircumference = cfg.manualOverrideWheelCircumference || abs(cfg.wheelCircumferenceMeters - circ) >= 0.005,
                                        manualOverridePolePairs = cfg.manualOverridePolePairs || cfg.motorPolePairs != finalPoles,
                                        manualOverrideGearRatio = cfg.manualOverrideGearRatio || abs(cfg.gearRatio - ratio) >= 0.01
                                    )
                                    onUpdateConfig(next)
                                    feedbackText = "车速换算参数已保存并生效"
                                    feedbackError = false
                                }
                            }
                        },
                        modifier = Modifier.fillMaxWidth(),
                        colors = ButtonDefaults.buttonColors(containerColor = DashColors.Cyan, contentColor = Color.Black)
                    ) {
                        Text("保存车速换算参数", fontWeight = FontWeight.Bold)
                    }
                    Spacer(Modifier.height(4.dp))
                    Text(
                        "首次骑行若车速与手机测速有偏差，可按比例微调一次即可精准对齐。",
                        color = DashColors.TextSecondary,
                        fontSize = 11.5.sp
                    )
                }

                // 5. Usage guide & safety notes
                DashCard {
                    Row(
                        modifier = Modifier.fillMaxWidth().clickable { showGuide = !showGuide },
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            "外接控制器使用说明与安全提示",
                            color = DashColors.Cyan,
                            fontWeight = FontWeight.Bold,
                            fontSize = 13.sp,
                            modifier = Modifier.weight(1f)
                        )
                        Text(if (showGuide) "收起" else "展开", color = DashColors.TextSecondary, fontSize = 12.sp)
                    }
                    AnimatedVisibility(visible = showGuide) {
                        Column(
                            modifier = Modifier.padding(top = 8.dp),
                            verticalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            Text(
                                "1. 支持与九号蓝牙同时在线：九号蓝牙负责仪表自动开屏与车辆状态，外接控制器负责同步实时车速、实时功率与电池电压。",
                                color = Color.White.copy(alpha = 0.9f),
                                fontSize = 12.sp
                            )
                            Text(
                                "2. 严格只读安全保障：本应用仅读取控制器发出的实时运行数据与基础规格，绝不修改任何限流、弱磁或保护参数。",
                                color = Color.White.copy(alpha = 0.9f),
                                fontSize = 12.sp
                            )
                            Text(
                                "3. 防抢连提醒：多数控制器同一时间仅允许一台手机连接，骑行使用前请彻底关闭官方控制器 App 后台。",
                                color = Color.White.copy(alpha = 0.9f),
                                fontSize = 12.sp
                            )
                            Text(
                                "4. 电量显示说明：若控制器未接电池电量信息，会自动联动「电量源与电压模拟」里的实时电压模拟或小哈锂电显示电量。",
                                color = DashColors.TextSecondary,
                                fontSize = 12.sp
                            )
                        }
                    }
                }
            }

            Spacer(Modifier.height(24.dp))
        }
    }

    if (showScannerDialog) {
        val allDevices = state.controllerScanSnapshot.devices
        val visibleDevices = if (showAllScannerDevices) allDevices else state.controllerScanSnapshot.matchingDevices
        AlertDialog(
            onDismissRequest = {
                onStopScan()
                showScannerDialog = false
            },
            title = { Text("扫描附近控制器", fontWeight = FontWeight.Bold) },
            text = {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                        Text("显示未识别的设备", fontSize = 12.sp, modifier = Modifier.weight(1f))
                        Switch(checked = showAllScannerDevices, onCheckedChange = { showAllScannerDevices = it })
                    }
                    if (visibleDevices.isEmpty()) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            CircularProgressIndicator(modifier = Modifier.size(18.dp), strokeWidth = 2.dp, color = DashColors.Cyan)
                            Text(
                                if (allDevices.isEmpty()) {
                                    "正在扫描附近控制器…（请确保车辆已通电，并关闭官方控制器 App）"
                                } else {
                                    "尚未识别到控制器，可打开上方「显示未识别的设备」查看。"
                                },
                                fontSize = 12.5.sp
                            )
                        }
                    } else {
                        visibleDevices.forEach { dev ->
                            val badgeText = ExternalControllerRegistry.scannerBadgeText(dev)
                            Surface(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clickable {
                                        onStopScan()
                                        onSelectDevice(dev)
                                        deviceNameDraft = if (dev.nameSource == BLEDiscoveredDevice.NameSource.PLACEHOLDER) "" else dev.name
                                        feedbackText = "已选择控制器：${dev.name}"
                                        feedbackError = false
                                        showScannerDialog = false
                                    },
                                color = Color(0x14FFFFFF),
                                shape = RoundedCornerShape(10.dp),
                                border = BorderStroke(1.dp, if (badgeText != null) DashColors.Cyan.copy(alpha = 0.55f) else DashColors.CardBorder)
                            ) {
                                Row(
                                    modifier = Modifier.fillMaxWidth().padding(10.dp),
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Column(modifier = Modifier.weight(1f)) {
                                        Text(dev.name, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace, fontSize = 13.sp)
                                        if (badgeText != null) {
                                            Text(badgeText, color = DashColors.Cyan, fontSize = 11.sp, fontWeight = FontWeight.Bold)
                                        }
                                    }
                                    val signalText = when {
                                        dev.rssi == 0 -> "系统已连"
                                        dev.rssi == 127 -> "—"
                                        dev.rssi >= -65 -> "信号强"
                                        dev.rssi >= -80 -> "信号中"
                                        else -> "信号弱"
                                    }
                                    Text(
                                        signalText,
                                        color = if (dev.rssi == 0) DashColors.Cyan else DashColors.TextSecondary,
                                        fontSize = 11.5.sp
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
                }) {
                    Text("关闭")
                }
            }
        )
    }
}
