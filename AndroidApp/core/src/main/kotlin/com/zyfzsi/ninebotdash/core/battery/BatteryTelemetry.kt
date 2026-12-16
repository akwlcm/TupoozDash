// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.battery

import java.util.Locale

/** Active resolved source supplying the dashboard's vehicle battery readout. */
enum class BatterySourceKind(val rawValue: String, val shortTag: String) {
    NONE("none", "电量"),
    DEMO("demo", "电量"),
    VEHICLE_BLE("vehicle_ble", "电量"),
    SMART_BMS("smart_bms", "BMS"),
    XIAOHA_BLE("xiaoha_ble", "小哈"),
    VOLTAGE_ESTIMATED("voltage_estimated", "估算");

    companion object {
        fun fromRaw(raw: String?): BatterySourceKind =
            entries.firstOrNull { it.rawValue == raw } ?: NONE
    }
}

/** Nominal voltage platform selection for voltage-based SOC simulation. */
enum class BatteryVoltagePlatform(val rawValue: String, val displayName: String, val fixedNominalVoltage: Int?) {
    AUTO_48_OR_72("auto_48_72", "自动判断 (48V / 60V / 72V)", null),
    V48("48v", "48V", 48),
    V60("60v", "60V", 60),
    V72("72v", "72V", 72);

    companion object {
        fun fromRaw(raw: String?): BatteryVoltagePlatform =
            entries.firstOrNull { it.rawValue == raw } ?: AUTO_48_OR_72
    }
}

/** Battery chemistry curve used when simulating SOC from live voltage + Ah capacity. */
enum class BatteryChemistry(val rawValue: String, val displayName: String) {
    TERNARY_LITHIUM("ncm", "三元锂 (NCM)"),
    LFP("lfp", "磷酸铁锂 (LFP)"),
    LEAD_ACID("lead_acid", "铅酸电池");

    companion object {
        fun fromRaw(raw: String?): BatteryChemistry =
            entries.firstOrNull { it.rawValue == raw } ?: TERNARY_LITHIUM
    }
}

/** Persisted user settings for abstracted battery telemetry. */
data class BatterySettingsConfig(
    val xiaohaEnabled: Boolean = false,
    val xiaohaBoundPrefix: String? = null,
    val xiaohaBoundDeviceID: String? = null,
    val xiaohaScanIntervalSec: Double = 20.0,
    val voltagePlatform: BatteryVoltagePlatform = BatteryVoltagePlatform.AUTO_48_OR_72,
    val batteryChemistry: BatteryChemistry = BatteryChemistry.TERNARY_LITHIUM,
    val batteryCapacityAh: Double = 32.0,
    val forceVoltageSimulation: Boolean = false,
    val preferIntegratedSOC: Boolean = false
) {
    fun normalized(): BatterySettingsConfig = copy(
        xiaohaBoundPrefix = xiaohaBoundPrefix?.trim()?.uppercase()?.takeIf { it.isNotEmpty() },
        xiaohaBoundDeviceID = xiaohaBoundDeviceID?.trim()?.takeIf { it.isNotEmpty() },
        xiaohaScanIntervalSec = xiaohaScanIntervalSec.coerceIn(15.0, 60.0),
        batteryCapacityAh = batteryCapacityAh.coerceIn(5.0, 300.0)
    )

    companion object {
        val DEFAULT = BatterySettingsConfig()
    }
}

/** Parsed Xiaoha lithium battery BLE broadcast sample (e.g. `HBB1000000001SOC046`). */
data class XiaohaBatteryReading(
    val percent: Int,
    val devicePrefix: String,
    val rawName: String,
    val deviceID: String,
    val rssi: Int,
    val advertisedServiceUUIDs: List<String> = emptyList(),
    val observedAtMs: Long = System.currentTimeMillis(),
    val observedUptimeSec: Double = System.nanoTime() / 1_000_000_000.0
)

/** Unified battery telemetry output consumed by `TelemetrySnapshot`, UI status cards, and HTTP preview. */
data class ResolvedBatteryState(
    val percent: Int? = null,
    val voltageVolts: Double? = null,
    val sourceKind: BatterySourceKind = BatterySourceKind.NONE,
    val nominalVoltage: Int? = null,
    val isEstimated: Boolean = false,
    val alwaysShowVoltage: Boolean = false,
    val xiaohaDeviceName: String? = null,
    val xiaohaAgeSec: Double? = null,
    val bmsDeviceName: String? = null,
    val bmsProtocolLabel: String? = null,
    val bmsCurrentAmps: Double? = null,
    val bmsDeltaCellMv: Int? = null
) {
    val hasAnyData: Boolean get() = percent != null || voltageVolts != null

    val summaryText: String
        get() {
            val pctPart = percent?.let { if (isEstimated) "~$it%" else "$it%" }
            val voltPart = voltageVolts?.let { String.format(Locale.US, "%.1fV", it) }
            return when (sourceKind) {
                BatterySourceKind.NONE -> "无电量（未连接蓝牙）"
                BatterySourceKind.DEMO -> when {
                    voltPart != null && pctPart != null -> "模拟 $pctPart ($voltPart)"
                    else -> "模拟 ${pctPart ?: "--"}"
                }
                BatterySourceKind.SMART_BMS -> {
                    val prefix = if (isEstimated) "BMS 估算" else "BMS"
                    when {
                        voltPart != null && pctPart != null -> "$prefix $pctPart | 电压 $voltPart"
                        pctPart != null -> "$prefix $pctPart"
                        voltPart != null -> "BMS 电压 $voltPart"
                        else -> "BMS --"
                    }
                }
                BatterySourceKind.XIAOHA_BLE -> when {
                    voltPart != null && pctPart != null -> "小哈 $pctPart | 电压 $voltPart"
                    else -> "小哈 ${pctPart ?: "--"}"
                }
                BatterySourceKind.VEHICLE_BLE -> when {
                    voltPart != null && pctPart != null -> "电量 $pctPart | 电压 $voltPart"
                    else -> "电量 ${pctPart ?: "--"}"
                }
                BatterySourceKind.VOLTAGE_ESTIMATED -> {
                    val nomTag = nominalVoltage?.let { "${it}V" } ?: ""
                    when {
                        voltPart != null && pctPart != null ->
                            if (nomTag.isEmpty()) "电压 $voltPart | 估算 $pctPart"
                            else "电压 $voltPart ($nomTag) | 估算 $pctPart"
                        voltPart != null -> "电压 $voltPart"
                        else -> "无电量"
                    }
                }
            }
        }
}
