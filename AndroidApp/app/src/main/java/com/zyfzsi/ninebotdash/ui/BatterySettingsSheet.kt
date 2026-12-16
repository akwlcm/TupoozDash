// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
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
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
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
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.zyfzsi.ninebotdash.core.battery.BatteryChemistry
import com.zyfzsi.ninebotdash.core.battery.BatterySettingsConfig
import com.zyfzsi.ninebotdash.core.battery.BatterySourceKind
import com.zyfzsi.ninebotdash.core.battery.BatteryVoltagePlatform
import com.zyfzsi.ninebotdash.core.battery.XiaohaBatteryReading
import com.zyfzsi.ninebotdash.core.ble.BLEDiscoveredDevice
import com.zyfzsi.ninebotdash.core.bms.BMSConfig
import com.zyfzsi.ninebotdash.core.bms.BMSConnectionState
import com.zyfzsi.ninebotdash.core.bms.BMSDriverRegistry
import com.zyfzsi.ninebotdash.core.bms.BMSKind
import com.zyfzsi.ninebotdash.core.bms.LanbaoBMSDriver
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySnapshot
import com.zyfzsi.ninebotdash.service.DashboardUiState
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun BatterySettingsSheet(
    state: DashboardUiState,
    onDismiss: () -> Unit,
    onUpdateSettings: (BatterySettingsConfig, Boolean) -> Unit,
    onBindXiaoha: (XiaohaBatteryReading) -> Unit,
    onUnbindXiaoha: () -> Unit,
    onTriggerXiaohaScanNow: () -> Unit,
    onStartScan: () -> Unit,
    onStopScan: () -> Unit,
    onUpdateBmsConfig: (BMSConfig) -> Unit,
    onSelectBmsDevice: (BLEDiscoveredDevice) -> Unit,
    onToggleBmsConnection: () -> Unit,
    onDisconnectBms: () -> Unit,
    onStartBmsScan: () -> Unit,
    onStopBmsScan: () -> Unit
) {
    val cfg = state.batterySettings
    val bmsCfg = state.bmsConfig
    var capDraft by remember(cfg.batteryCapacityAh) {
        val rounded = cfg.batteryCapacityAh.roundToInt().toDouble()
        mutableStateOf(
            if (abs(rounded - cfg.batteryCapacityAh) < 0.05) rounded.toInt().toString()
            else String.format(Locale.US, "%.1f", cfg.batteryCapacityAh)
        )
    }
    var lanbaoMatchDraft by remember(bmsCfg.lanbaoMatchCode) {
        mutableStateOf(bmsCfg.lanbaoMatchCode)
    }
    val shouldShowLanbaoMatchCode = bmsCfg.kind == BMSKind.LANBAO ||
        state.bmsTelemetry.detectedKind == BMSKind.LANBAO ||
        LanbaoBMSDriver.looksLikeLanbaoDeviceName(bmsCfg.deviceNameHint)
    var showBmsPicker by remember { mutableStateOf(false) }
    var showAllBmsDevices by remember { mutableStateOf(false) }
    var showXiaohaPicker by remember { mutableStateOf(false) }

    ModalBottomSheet(
        onDismissRequest = {
            onStopScan()
            onStopBmsScan()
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
            Text("电量源与 BMS / 计量模块设置", color = Color.White, fontWeight = FontWeight.Bold, fontSize = 18.sp)

            // Live resolved battery summary
            DashCard {
                Text("当前生效电量", color = DashColors.Cyan, fontWeight = FontWeight.Bold, fontSize = 13.sp)
                Spacer(Modifier.height(6.dp))
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Text(
                        state.resolvedBattery.summaryText,
                        color = if (state.resolvedBattery.hasAnyData) DashColors.Cyan else DashColors.TextSecondary,
                        fontWeight = FontWeight.Bold,
                        fontSize = 15.sp,
                        fontFamily = FontFamily.Monospace
                    )
                    if (state.resolvedBattery.isEstimated) {
                        Pill("估算", DashColors.Amber)
                    }
                }
                Spacer(Modifier.height(4.dp))
                val (subtitle, subtitleColor) = when {
                    state.resolvedBattery.sourceKind == BatterySourceKind.SMART_BMS -> {
                        val proto = state.resolvedBattery.bmsProtocolLabel ?: bmsCfg.kind.displayName
                        if (state.resolvedBattery.isEstimated) {
                            "已改用 App 能量积分估算电量（$proto，保留 BMS 电压/电流/单体）" to DashColors.Amber
                        } else {
                            "蓝牙 BMS / 计量模块直连真电量（$proto）" to DashColors.TextSecondary
                        }
                    }
                    state.bleTelemetry.activeVoltageSourceDesc != null ->
                        "已读取车机实时电压" to DashColors.TextSecondary
                    state.bleState.isConnected ->
                        "车机已连接，正在等待电压数据…" to DashColors.TextSecondary
                    bmsCfg.enabled ->
                        "蓝牙 BMS / 计量模块状态：${state.bmsState.statusText}" to DashColors.TextSecondary
                    cfg.xiaohaEnabled ->
                        "未连车机蓝牙，正按每 ${cfg.xiaohaScanIntervalSec.toInt()} 秒扫描小哈电量" to DashColors.TextSecondary
                    else ->
                        "未连车机蓝牙且未开启独立电量源，仪表将显示无电量（--）" to DashColors.TextSecondary
                }
                Text(subtitle, color = subtitleColor, fontSize = 11.5.sp)
                state.latestXiaohaReading?.let { xh ->
                    Spacer(Modifier.height(4.dp))
                    Text(
                        "最近小哈电量：${xh.percent}%",
                        color = DashColors.Green,
                        fontSize = 11.5.sp
                    )
                }
            }

            // Bluetooth Smart BMS & metering module section (JK / JBD / ANT / Daly / TianPower / Yanyang / Lanbao / LuXing)
            DashCard {
                Text("蓝牙 BMS / 计量模块（独立通道 · 仅只读）", color = DashColors.Cyan, fontWeight = FontWeight.Bold, fontSize = 13.sp)
                Spacer(Modifier.height(6.dp))
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text("启用蓝牙 BMS / 计量模块直连", color = Color.White, fontSize = 14.sp)
                        Text("极空 / 嘉佰达 / 蚂蚁 / 达锂 / 天邦达 / 彦阳 / 蓝宝 / 陆行电量计", color = DashColors.TextSecondary, fontSize = 11.5.sp)
                    }
                    Switch(
                        checked = bmsCfg.enabled,
                        onCheckedChange = { onUpdateBmsConfig(bmsCfg.copy(enabled = it)) }
                    )
                }

                if (bmsCfg.enabled) {
                    Spacer(Modifier.height(10.dp))
                    Text("BMS / 计量模块协议", color = Color.White, fontSize = 12.5.sp)
                    Spacer(Modifier.height(4.dp))
                    BatteryChipRow(
                        options = listOf(
                            BMSKind.AUTO to "自动★",
                            BMSKind.JIKONG to "极空",
                            BMSKind.JBD to "嘉佰达"
                        ),
                        selected = bmsCfg.kind,
                        onSelect = { onUpdateBmsConfig(bmsCfg.copy(kind = it)) }
                    )
                    Spacer(Modifier.height(4.dp))
                    BatteryChipRow(
                        options = listOf(
                            BMSKind.ANT to "蚂蚁",
                            BMSKind.DALY to "达锂",
                            BMSKind.TIANPOWER to "天邦达"
                        ),
                        selected = bmsCfg.kind,
                        onSelect = { onUpdateBmsConfig(bmsCfg.copy(kind = it)) }
                    )
                    Spacer(Modifier.height(4.dp))
                    BatteryChipRow(
                        options = listOf(
                            BMSKind.YANYANG to "彦阳",
                            BMSKind.LANBAO to "蓝宝",
                            BMSKind.LUXING to "陆行"
                        ),
                        selected = bmsCfg.kind,
                        onSelect = { onUpdateBmsConfig(bmsCfg.copy(kind = it)) }
                    )
                    Spacer(Modifier.height(4.dp))
                    Text(bmsCfg.kind.subtitle, color = DashColors.TextSecondary, fontSize = 11.sp, lineHeight = 15.sp)

                    if (shouldShowLanbaoMatchCode) {
                        val isMatchCodeValid = LanbaoBMSDriver.isValidMatchCodeInput(lanbaoMatchDraft)
                        Spacer(Modifier.height(10.dp))
                        Row(
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            OutlinedTextField(
                                value = lanbaoMatchDraft,
                                onValueChange = { lanbaoMatchDraft = it.take(18) },
                                label = { Text("蓝宝匹配码（默认 666666）") },
                                isError = !isMatchCodeValid,
                                singleLine = true,
                                modifier = Modifier.weight(1f)
                            )
                            Button(
                                onClick = {
                                    val cleaned = lanbaoMatchDraft.trim()
                                    if (LanbaoBMSDriver.isValidMatchCodeInput(cleaned)) {
                                        val stored = if (cleaned == "666666") "" else cleaned
                                        lanbaoMatchDraft = stored
                                        onUpdateBmsConfig(bmsCfg.copy(lanbaoMatchCode = stored))
                                    }
                                },
                                enabled = isMatchCodeValid,
                                colors = ButtonDefaults.buttonColors(containerColor = DashColors.Cyan, contentColor = Color.Black)
                            ) {
                                Text("应用", fontWeight = FontWeight.Bold)
                            }
                        }
                        Spacer(Modifier.height(3.dp))
                        Text(
                            "留空或填 666666 使用出厂默认匹配码；改过匹配码可输入 6 位数字或 12 位十六进制。",
                            color = if (isMatchCodeValid) DashColors.TextSecondary else DashColors.Red,
                            fontSize = 10.5.sp,
                            lineHeight = 14.sp
                        )
                    }

                    Spacer(Modifier.height(10.dp))
                    val bmsDotColor = when (state.bmsState) {
                        is BMSConnectionState.Connected -> DashColors.Green
                        is BMSConnectionState.Scanning,
                        is BMSConnectionState.Connecting,
                        is BMSConnectionState.Reconnecting -> DashColors.Amber
                        is BMSConnectionState.Error -> DashColors.Red
                        BMSConnectionState.Disconnected -> Color.Gray
                    }
                    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                        Box(Modifier.size(10.dp).clip(CircleShape).background(bmsDotColor))
                        Spacer(Modifier.width(8.dp))
                        Column(modifier = Modifier.weight(1f)) {
                            Text(state.bmsState.statusText, color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                            if (bmsCfg.deviceNameHint.isNotEmpty()) {
                                Text(
                                    "目标：${bmsCfg.deviceNameHint}",
                                    color = DashColors.TextSecondary,
                                    fontSize = 11.sp,
                                    fontFamily = FontFamily.Monospace
                                )
                            }
                        }
                        Button(
                            onClick = onToggleBmsConnection,
                            enabled = bmsCfg.isDeviceConfigured || state.isBmsActive,
                            colors = ButtonDefaults.buttonColors(
                                containerColor = if (state.isBmsActive) DashColors.Red else DashColors.Cyan,
                                contentColor = if (state.isBmsActive) Color.White else Color.Black
                            )
                        ) {
                            Text(if (state.isBmsActive) "断开" else "连接", fontWeight = FontWeight.Bold, fontSize = 12.sp)
                        }
                    }

                    Spacer(Modifier.height(8.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                        Button(
                            onClick = {
                                onStartBmsScan()
                                showBmsPicker = true
                            },
                            modifier = Modifier.weight(1f),
                            colors = ButtonDefaults.buttonColors(containerColor = DashColors.Cyan, contentColor = Color.Black)
                        ) {
                            Text(
                                if (bmsCfg.isDeviceConfigured) "重新扫描 BMS / 计量模块" else "扫描并选择 BMS / 计量模块",
                                fontWeight = FontWeight.Bold,
                                fontSize = 12.5.sp
                            )
                        }
                        if (bmsCfg.isDeviceConfigured) {
                            OutlinedButton(onClick = {
                                onDisconnectBms()
                                onUpdateBmsConfig(bmsCfg.copy(deviceNameHint = "", preferredDeviceID = null))
                            }) {
                                Text("清除", color = DashColors.Red, fontSize = 12.5.sp)
                            }
                        }
                    }

                    Spacer(Modifier.height(10.dp))
                    Text("轮询刷新周期", color = Color.White, fontSize = 12.5.sp)
                    Spacer(Modifier.height(4.dp))
                    BatteryChipRow(
                        options = listOf(2.0 to "2s", 3.0 to "3s★", 5.0 to "5s", 10.0 to "10s"),
                        selected = bmsCfg.pollIntervalSec,
                        onSelect = { onUpdateBmsConfig(bmsCfg.copy(pollIntervalSec = it)) }
                    )

                    Spacer(Modifier.height(8.dp))
                    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text("投屏时自动连接 BMS / 计量模块", color = Color.White, fontSize = 13.sp)
                            Text("与九号车机及远驱控制器蓝牙独立共存", color = DashColors.TextSecondary, fontSize = 11.sp)
                        }
                        Switch(
                            checked = bmsCfg.autoConnectOnStream,
                            onCheckedChange = { onUpdateBmsConfig(bmsCfg.copy(autoConnectOnStream = it)) }
                        )
                    }

                    Spacer(Modifier.height(4.dp))
                    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text("无车机/控制器时用 BMS / 计量电流算功率", color = Color.White, fontSize = 13.sp)
                            Text("已连远驱或九号车机时保持原高帧率功率", color = DashColors.TextSecondary, fontSize = 11.sp)
                        }
                        Switch(
                            checked = bmsCfg.usePowerFallbackWhenNoVehicleOrController,
                            onCheckedChange = { onUpdateBmsConfig(bmsCfg.copy(usePowerFallbackWhenNoVehicleOrController = it)) }
                        )
                    }

                    Spacer(Modifier.height(4.dp))
                    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text("反转电流 / 功率方向", color = Color.White, fontSize = 13.sp)
                            Text("若加速显示回收或回收显示输出可开启", color = DashColors.TextSecondary, fontSize = 11.sp)
                        }
                        Switch(
                            checked = bmsCfg.invertCurrentDirection,
                            onCheckedChange = { onUpdateBmsConfig(bmsCfg.copy(invertCurrentDirection = it)) }
                        )
                    }

                    Spacer(Modifier.height(4.dp))
                    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text("用 App 能量积分估算电量", color = Color.White, fontSize = 13.sp)
                            Text(
                                "仅适合 BMS 电量靠电压查表易跳变时开启（如铁锂平台区）；保留 BMS 单体/温度/电流，库仑计型 BMS 请保持关闭",
                                color = DashColors.TextSecondary,
                                fontSize = 11.sp,
                                lineHeight = 15.sp
                            )
                        }
                        Switch(
                            checked = cfg.preferIntegratedSOC,
                            onCheckedChange = { onUpdateSettings(cfg.copy(preferIntegratedSOC = it), false) }
                        )
                    }
                    if (cfg.preferIntegratedSOC) {
                        val capLabel = if (abs(cfg.batteryCapacityAh.roundToInt().toDouble() - cfg.batteryCapacityAh) < 0.05) {
                            "${cfg.batteryCapacityAh.roundToInt()}"
                        } else {
                            String.format(Locale.US, "%.1f", cfg.batteryCapacityAh)
                        }
                        Text(
                            "当前估算参数：${cfg.voltagePlatform.displayName} · ${cfg.batteryChemistry.displayName} · ${capLabel}Ah（可在下方调整）",
                            color = DashColors.Amber,
                            fontSize = 11.sp,
                            lineHeight = 15.sp
                        )
                    }

                    if (state.bmsState.isConnected && state.bmsTelemetry.hasValidBatteryData) {
                        val t = state.bmsTelemetry
                        Spacer(Modifier.height(8.dp))
                        Surface(
                            color = Color(0x1400E5FF),
                            shape = RoundedCornerShape(10.dp),
                            border = BorderStroke(1.dp, DashColors.Cyan.copy(alpha = 0.35f))
                        ) {
                            Column(modifier = Modifier.fillMaxWidth().padding(10.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                Text(
                                    "已识别协议：${t.detectedProtocolLabel ?: bmsCfg.kind.displayName}",
                                    color = DashColors.Cyan,
                                    fontWeight = FontWeight.Bold,
                                    fontSize = 11.5.sp
                                )
                                val soc = t.socPercent?.let { "$it%" } ?: "--"
                                val socLabel = if (cfg.preferIntegratedSOC && state.resolvedBattery.isEstimated) "BMS原始" else "电量"
                                val volt = t.packVoltageVolts?.let { String.format(Locale.US, "%.2fV", it) } ?: "--"
                                val cur = t.currentAmps?.let { String.format(Locale.US, "%+.1fA", it) } ?: "--"
                                val pwr = TelemetrySnapshot.formatPower(t.dischargePowerWatts)
                                Text(
                                    "$socLabel $soc | 总压 $volt | 电流 $cur | 功率 $pwr",
                                    color = DashColors.Green,
                                    fontSize = 12.sp,
                                    fontFamily = FontFamily.Monospace
                                )
                                val parts = buildList {
                                    t.cellCount?.let { add("${it}串") }
                                    if (t.minCellVolts != null && t.maxCellVolts != null) {
                                        add(String.format(Locale.US, "单体 %.3f~%.3fV", t.minCellVolts, t.maxCellVolts))
                                    }
                                    t.deltaCellMillivolts?.let { add("压差 ${it}mV") }
                                    t.remainingCapacityAh?.let { rem ->
                                        val des = t.designCapacityAh
                                        if (des != null && des > 0) add(String.format(Locale.US, "余量 %.1f/%.0fAh", rem, des))
                                        else add(String.format(Locale.US, "余量 %.1fAh", rem))
                                    }
                                    t.cycleCount?.takeIf { it > 0 }?.let { add("循环 ${it}次") }
                                }
                                if (parts.isNotEmpty()) {
                                    Text(
                                        parts.joinToString(" · "),
                                        color = DashColors.TextSecondary,
                                        fontSize = 11.sp,
                                        fontFamily = FontFamily.Monospace
                                    )
                                }
                                val extra = buildList {
                                    t.temperaturesC.maxOrNull()?.let {
                                        val label = if (t.detectedKind == BMSKind.LANBAO || t.detectedKind == BMSKind.LUXING) "温度" else "电芯"
                                        add(String.format(Locale.US, "%s %.1f°C", label, it))
                                    }
                                    t.mosfetTempC?.let { add(String.format(Locale.US, "MOS %.1f°C", it)) }
                                    if (t.faultSummary != null) {
                                        add("告警：${t.faultSummary}")
                                    } else if (t.detectedKind != BMSKind.LANBAO && t.detectedKind != BMSKind.LUXING) {
                                        add("保护状态正常")
                                    }
                                }
                                if (extra.isNotEmpty()) {
                                    Text(
                                        extra.joinToString(" · "),
                                        color = if (t.faultSummary == null) DashColors.TextSecondary else DashColors.Amber,
                                        fontSize = 11.sp
                                    )
                                }
                            }
                        }
                    }
                }
            }

            // Xiaoha lithium BLE broadcast section
            DashCard {
                Text("小哈锂电（独立于车机蓝牙）", color = DashColors.Cyan, fontWeight = FontWeight.Bold, fontSize = 13.sp)
                Spacer(Modifier.height(6.dp))
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text("启用小哈锂电定时蓝牙扫描", color = Color.White, fontSize = 14.sp)
                        Text("自动识别附近小哈锂电的实时电量信号", color = DashColors.TextSecondary, fontSize = 11.5.sp)
                    }
                    Switch(
                        checked = cfg.xiaohaEnabled,
                        onCheckedChange = { onUpdateSettings(cfg.copy(xiaohaEnabled = it), false) }
                    )
                }

                if (cfg.xiaohaEnabled) {
                    Spacer(Modifier.height(8.dp))
                    Text("定时扫描周期", color = Color.White, fontSize = 12.5.sp)
                    Spacer(Modifier.height(4.dp))
                    BatteryChipRow(
                        options = listOf(15.0 to "15s", 20.0 to "20s★", 30.0 to "30s", 60.0 to "60s"),
                        selected = cfg.xiaohaScanIntervalSec,
                        onSelect = { onUpdateSettings(cfg.copy(xiaohaScanIntervalSec = it), false) }
                    )
                    Spacer(Modifier.height(8.dp))
                    val boundPrefix = cfg.xiaohaBoundPrefix
                    if (boundPrefix != null) {
                        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                            Column(modifier = Modifier.weight(1f)) {
                                Text("已绑定小哈电池（锁屏保持更新）", color = DashColors.TextSecondary, fontSize = 11.sp)
                                Text(boundPrefix, color = DashColors.Green, fontFamily = FontFamily.Monospace, fontWeight = FontWeight.Bold, fontSize = 13.sp)
                            }
                            TextButton(onClick = onUnbindXiaoha) {
                                Text("解绑", color = DashColors.Red)
                            }
                        }
                    } else {
                        Text("未绑定特定电池（自动匹配信号最强的小哈电池）", color = DashColors.TextSecondary, fontSize = 11.5.sp)
                    }
                    Spacer(Modifier.height(6.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                        Button(
                            onClick = {
                                onStartScan()
                                showXiaohaPicker = true
                            },
                            modifier = Modifier.weight(1f),
                            colors = ButtonDefaults.buttonColors(containerColor = DashColors.Cyan, contentColor = Color.Black)
                        ) {
                            Text("扫描绑定小哈", fontWeight = FontWeight.Bold, fontSize = 12.5.sp)
                        }
                        OutlinedButton(onClick = onTriggerXiaohaScanNow) {
                            Text("立即扫一次", color = Color.White, fontSize = 12.5.sp)
                        }
                    }
                }
            }

            // No-metering-module voltage + Ah simulated SOC section
            DashCard {
                Text("无原厂电量显示：实时电压估算电量", color = DashColors.Cyan, fontWeight = FontWeight.Bold, fontSize = 13.sp)
                Spacer(Modifier.height(6.dp))
                Text(
                    "车辆无原厂电量显示（始终为 0%）时，自动读取实车电压并在仪表显示；自动识别 48V / 60V / 72V 平台（亦可手动指定），结合电池容量智能估算平滑电量。若在上方 BMS 中开启「用 App 能量积分估算电量」，也会使用这里的平台、类型与容量参数。",
                    color = DashColors.TextSecondary,
                    fontSize = 11.5.sp,
                    lineHeight = 16.sp
                )
                Spacer(Modifier.height(10.dp))

                Text("电压平台", color = Color.White, fontSize = 12.5.sp)
                Spacer(Modifier.height(4.dp))
                BatteryChipRow(
                    options = listOf(
                        BatteryVoltagePlatform.AUTO_48_OR_72 to "自动",
                        BatteryVoltagePlatform.V48 to "48V",
                        BatteryVoltagePlatform.V60 to "60V",
                        BatteryVoltagePlatform.V72 to "72V"
                    ),
                    selected = cfg.voltagePlatform,
                    onSelect = { onUpdateSettings(cfg.copy(voltagePlatform = it), true) }
                )

                Spacer(Modifier.height(10.dp))
                Text("电池化学曲线", color = Color.White, fontSize = 12.5.sp)
                Spacer(Modifier.height(4.dp))
                BatteryChipRow(
                    options = listOf(
                        BatteryChemistry.TERNARY_LITHIUM to "三元锂",
                        BatteryChemistry.LFP to "磷酸铁锂",
                        BatteryChemistry.LEAD_ACID to "铅酸电池"
                    ),
                    selected = cfg.batteryChemistry,
                    onSelect = { onUpdateSettings(cfg.copy(batteryChemistry = it), true) }
                )

                Spacer(Modifier.height(10.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    OutlinedTextField(
                        value = capDraft,
                        onValueChange = { capDraft = it.filter { ch -> ch.isDigit() || ch == '.' } },
                        label = { Text("电池容量 (Ah / 安时)") },
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                        singleLine = true,
                        modifier = Modifier.weight(1f)
                    )
                    Button(
                        onClick = {
                            capDraft.toDoubleOrNull()?.let { v ->
                                onUpdateSettings(cfg.copy(batteryCapacityAh = v.coerceIn(5.0, 300.0)), false)
                            }
                        },
                        colors = ButtonDefaults.buttonColors(containerColor = DashColors.Cyan, contentColor = Color.Black)
                    ) {
                        Text("应用", fontWeight = FontWeight.Bold)
                    }
                }
                Spacer(Modifier.height(6.dp))
                BatteryChipRow(
                    options = listOf(20.0 to "20Ah", 24.0 to "24Ah", 32.0 to "32Ah", 45.0 to "45Ah", 50.0 to "50Ah", 60.0 to "60Ah", 100.0 to "100Ah"),
                    selected = cfg.batteryCapacityAh,
                    onSelect = { ah ->
                        capDraft = ah.toInt().toString()
                        onUpdateSettings(cfg.copy(batteryCapacityAh = ah), false)
                    }
                )

                Spacer(Modifier.height(10.dp))
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text("始终优先使用电压估算电量", color = Color.White, fontSize = 13.5.sp)
                        Text("关闭时仅在车辆无原厂电量显示时自动启用", color = DashColors.TextSecondary, fontSize = 11.5.sp)
                    }
                    Switch(
                        checked = cfg.forceVoltageSimulation,
                        onCheckedChange = { onUpdateSettings(cfg.copy(forceVoltageSimulation = it), false) }
                    )
                }
            }
            Spacer(Modifier.height(24.dp))
        }
    }

    if (showBmsPicker) {
        val allDevices = state.bmsScanSnapshot.devices
        val visibleDevices = if (showAllBmsDevices) allDevices else state.bmsScanSnapshot.matchingDevices
        AlertDialog(
            onDismissRequest = {
                onStopBmsScan()
                showBmsPicker = false
            },
            title = { Text("扫描并选择蓝牙 BMS / 计量模块", fontWeight = FontWeight.Bold) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                        Text("显示全部 BLE 设备（改名设备开启）", fontSize = 11.5.sp, modifier = Modifier.weight(1f))
                        Switch(checked = showAllBmsDevices, onCheckedChange = { showAllBmsDevices = it })
                    }
                    if (visibleDevices.isEmpty()) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            CircularProgressIndicator(modifier = Modifier.size(18.dp), strokeWidth = 2.dp)
                            Spacer(Modifier.width(10.dp))
                            Text(
                                if (allDevices.isEmpty()) {
                                    "正在搜索附近蓝牙 BMS / 计量模块…"
                                } else {
                                    "尚未识别到 BMS，可打开上方「显示全部 BLE 设备」查看。"
                                },
                                fontSize = 12.5.sp
                            )
                        }
                    } else {
                        Column(
                            modifier = Modifier.verticalScroll(rememberScrollState()),
                            verticalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            visibleDevices.take(12).forEach { dev ->
                                val inferred = BMSDriverRegistry.inferKind(dev)
                                Surface(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clickable {
                                            onSelectBmsDevice(dev)
                                            onStopBmsScan()
                                            showBmsPicker = false
                                        },
                                    color = Color(0x14FFFFFF),
                                    shape = RoundedCornerShape(8.dp)
                                ) {
                                    Row(modifier = Modifier.padding(10.dp), verticalAlignment = Alignment.CenterVertically) {
                                        Column(modifier = Modifier.weight(1f)) {
                                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                                Text(dev.name, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace, fontSize = 13.sp)
                                                if (inferred != null) {
                                                    Surface(
                                                        color = DashColors.CyanMuted,
                                                        shape = RoundedCornerShape(4.dp)
                                                    ) {
                                                        Text(
                                                            inferred.first.shortBadge,
                                                            color = DashColors.Cyan,
                                                            fontSize = 10.sp,
                                                            fontWeight = FontWeight.Bold,
                                                            modifier = Modifier.padding(horizontal = 5.dp, vertical = 1.dp)
                                                        )
                                                    }
                                                }
                                            }
                                            Text(dev.id, fontSize = 10.5.sp, color = DashColors.TextSecondary, fontFamily = FontFamily.Monospace)
                                        }
                                        Text(
                                            when (dev.rssi) {
                                                0 -> "已连"
                                                127 -> "—"
                                                else -> "${dev.rssi}dBm"
                                            },
                                            fontSize = 11.sp,
                                            color = DashColors.Cyan
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    onStopBmsScan()
                    showBmsPicker = false
                }) { Text("关闭") }
            }
        )
    }

    if (showXiaohaPicker) {
        AlertDialog(
            onDismissRequest = {
                onStopScan()
                showXiaohaPicker = false
            },
            title = { Text("扫描并绑定小哈锂电", fontWeight = FontWeight.Bold) },
            text = {
                Column(
                    modifier = Modifier.verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    if (state.discoveredXiaohaReadings.isEmpty()) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            CircularProgressIndicator(modifier = Modifier.size(18.dp), strokeWidth = 2.dp)
                            Spacer(Modifier.width(10.dp))
                            Text("正在搜索附近小哈锂电…", fontSize = 12.5.sp)
                        }
                    } else {
                        state.discoveredXiaohaReadings.take(8).forEach { item ->
                            Surface(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clickable {
                                        onBindXiaoha(item)
                                        onStopScan()
                                        showXiaohaPicker = false
                                    },
                                color = Color(0x14FFFFFF),
                                shape = RoundedCornerShape(8.dp)
                            ) {
                                Row(modifier = Modifier.padding(10.dp), verticalAlignment = Alignment.CenterVertically) {
                                    Column(modifier = Modifier.weight(1f)) {
                                        Text(item.devicePrefix, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace, fontSize = 13.sp)
                                        Text("当前电量 ${item.percent}%", fontSize = 11.sp, color = DashColors.Green)
                                    }
                                    Text(
                                        when {
                                            item.rssi >= -65 -> "信号强"
                                            item.rssi >= -80 -> "信号中"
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
                    showXiaohaPicker = false
                }) { Text("关闭") }
            }
        )
    }
}

@Composable
private fun <T> BatteryChipRow(
    options: List<Pair<T, String>>,
    selected: T,
    onSelect: (T) -> Unit
) {
    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        options.forEach { (value, label) ->
            val isSel = value == selected
            Surface(
                modifier = Modifier.weight(1f),
                onClick = { onSelect(value) },
                color = if (isSel) DashColors.CyanMuted else Color(0x0AFFFFFF),
                border = BorderStroke(1.dp, if (isSel) DashColors.Cyan else DashColors.CardBorder),
                shape = RoundedCornerShape(8.dp)
            ) {
                Text(
                    label,
                    color = if (isSel) DashColors.Cyan else Color.White,
                    fontWeight = if (isSel) FontWeight.Bold else FontWeight.Medium,
                    fontSize = 11.sp,
                    modifier = Modifier.padding(vertical = 7.dp, horizontal = 2.dp),
                    maxLines = 1
                )
            }
        }
    }
}
