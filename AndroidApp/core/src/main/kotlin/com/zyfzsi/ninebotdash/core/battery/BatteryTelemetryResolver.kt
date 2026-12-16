// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.battery

import com.zyfzsi.ninebotdash.core.bms.BMSTelemetry
import kotlin.math.abs
import kotlin.math.max

/**
 * Exact 1:1 Kotlin port of Swift `BatteryTelemetryResolver`.
 * Arbitrates Demo, Smart BMS, Xiaoha BLE broadcast, Ninebot BLE native SOC, and voltage + Ah simulated SOC.
 * Never falls back to phone battery when disconnected!
 */
class BatteryTelemetryResolver(
    xiaohaStaleTimeoutSec: Double = 180.0,
    xiaohaBackgroundHoldTimeoutSec: Double = 1800.0,
    bmsStaleTimeoutSec: Double = 15.0
) {
    val xiaohaStaleTimeoutSec: Double = max(30.0, xiaohaStaleTimeoutSec)
    val xiaohaBackgroundHoldTimeoutSec: Double = max(this.xiaohaStaleTimeoutSec, xiaohaBackgroundHoldTimeoutSec)
    val bmsStaleTimeoutSec: Double = max(5.0, bmsStaleTimeoutSec)
    private val estimator = VoltageBatteryEstimator()
    private var wasLiveSourceConnected = false

    fun resetEstimator() {
        estimator.reset()
    }

    fun resolve(
        isDemoMode: Boolean,
        demoPercent: Int?,
        demoVoltage: Double?,
        bleConnected: Boolean,
        bleBatteryPercent: Int?,
        bleVoltageVolts: Double?,
        blePowerWatts: Double?,
        xiaohaReading: XiaohaBatteryReading?,
        config: BatterySettingsConfig,
        uptimeSec: Double,
        allowStaleXiaohaHold: Boolean = false,
        bmsEnabled: Boolean = false,
        bmsConnected: Boolean = false,
        bmsTelemetry: BMSTelemetry? = null,
        bmsDeviceName: String? = null
    ): ResolvedBatteryState {
        if (isDemoMode) {
            return ResolvedBatteryState(
                percent = demoPercent?.coerceIn(0, 100),
                voltageVolts = demoVoltage,
                sourceKind = BatterySourceKind.DEMO,
                nominalVoltage = demoVoltage?.let { VoltageBatteryEstimator.detectNominalVoltage(it, config.batteryChemistry) },
                isEstimated = false,
                alwaysShowVoltage = false
            )
        }

        val bmsActive = bmsEnabled && bmsConnected
        val hasLiveSource = bleConnected || bmsActive
        if (wasLiveSourceConnected && !hasLiveSource) {
            estimator.reset()
        }
        wasLiveSourceConnected = hasLiveSource

        // Validate fresh Smart BMS telemetry upfront so it can serve both Priority 1 display
        // and the voltage/power fallback chain feeding VoltageBatteryEstimator.
        val freshBms: BMSTelemetry? = if (bmsActive && bmsTelemetry != null && bmsTelemetry.hasValidBatteryData) {
            val age = bmsTelemetry.lastUpdatedUptimeSec?.let { max(0.0, uptimeSec - it) } ?: 0.0
            if (age <= bmsStaleTimeoutSec) bmsTelemetry else null
        } else {
            null
        }

        val validBleVoltage = if (bleConnected && bleVoltageVolts != null && bleVoltageVolts in 25.0..125.0) {
            bleVoltageVolts
        } else {
            null
        }
        val validBlePower = if (bleConnected && blePowerWatts != null && blePowerWatts.isFinite()) {
            blePowerWatts
        } else {
            null
        }

        val validBmsVoltage = freshBms?.packVoltageVolts?.takeIf { it in 10.0..130.0 }
        val validBmsEstimatorVoltage = validBmsVoltage?.takeIf { it in 25.0..125.0 }
        val bmsPowerWatts: Double? = freshBms?.let { bms ->
            val derived = bms.dischargePowerWatts?.takeIf { it.isFinite() }
            if (derived != null) {
                derived
            } else {
                val cur = bms.currentAmps?.takeIf { it.isFinite() }
                if (validBmsVoltage != null && cur != null) {
                    val p = -(validBmsVoltage * cur)
                    if (abs(p) < 0.05) 0.0 else p
                } else {
                    null
                }
            }
        }

        // Keep estimator warm whenever live BLE or fresh Smart BMS traction voltage is available.
        // Fallback chain: Vehicle/Controller BLE voltage & power -> Smart BMS pack voltage & discharge power.
        val estimatorVoltage = validBleVoltage ?: validBmsEstimatorVoltage
        val estimatorPower = validBlePower ?: bmsPowerWatts
        val voltageEstimate = estimatorVoltage?.let { v ->
            estimator.update(v, estimatorPower, config, uptimeSec)
        }

        // Priority 1: Direct Smart BMS (coulomb-counted SOC by default, or App energy-integrated SOC
        // when `config.preferIntegratedSOC` is enabled for voltage-lookup BMS boards).
        if (freshBms != null) {
            val resolvedVoltage = validBmsVoltage ?: validBleVoltage
            val integratedEstimate = if (config.preferIntegratedSOC) voltageEstimate else null
            val resolvedPercent = if (integratedEstimate != null) {
                integratedEstimate.percent.coerceIn(0, 100)
            } else {
                freshBms.socPercent?.coerceIn(0, 100)
            }
            val nominal = if (integratedEstimate != null) {
                integratedEstimate.nominalVoltage
            } else {
                resolvedVoltage?.let {
                    VoltageBatteryEstimator.detectNominalVoltage(it, config.batteryChemistry)
                } ?: voltageEstimate?.nominalVoltage
            }
            return ResolvedBatteryState(
                percent = resolvedPercent,
                voltageVolts = resolvedVoltage,
                sourceKind = BatterySourceKind.SMART_BMS,
                nominalVoltage = nominal,
                isEstimated = integratedEstimate != null,
                alwaysShowVoltage = resolvedVoltage != null,
                bmsDeviceName = bmsDeviceName,
                bmsProtocolLabel = freshBms.detectedProtocolLabel,
                bmsCurrentAmps = freshBms.currentAmps,
                bmsDeltaCellMv = freshBms.deltaCellMillivolts
            )
        }

        val xiaohaAgeSec: Double? = if (config.xiaohaEnabled && xiaohaReading != null) {
            max(0.0, uptimeSec - xiaohaReading.observedUptimeSec)
        } else {
            null
        }
        val freshXiaoha: Pair<XiaohaBatteryReading, Double>? = if (xiaohaReading != null && xiaohaAgeSec != null && xiaohaAgeSec <= xiaohaStaleTimeoutSec) {
            xiaohaReading to xiaohaAgeSec
        } else {
            null
        }

        if (freshXiaoha != null) {
            return ResolvedBatteryState(
                percent = freshXiaoha.first.percent.coerceIn(0, 100),
                voltageVolts = validBleVoltage,
                sourceKind = BatterySourceKind.XIAOHA_BLE,
                nominalVoltage = voltageEstimate?.nominalVoltage,
                isEstimated = false,
                alwaysShowVoltage = validBleVoltage != null,
                xiaohaDeviceName = freshXiaoha.first.rawName,
                xiaohaAgeSec = freshXiaoha.second
            )
        }

        if (bleConnected && validBleVoltage != null && voltageEstimate != null) {
            val missingMeteringModule = (bleBatteryPercent == null || bleBatteryPercent == 0)
            if (config.forceVoltageSimulation || missingMeteringModule) {
                return ResolvedBatteryState(
                    percent = voltageEstimate.percent.coerceIn(0, 100),
                    voltageVolts = validBleVoltage,
                    sourceKind = BatterySourceKind.VOLTAGE_ESTIMATED,
                    nominalVoltage = voltageEstimate.nominalVoltage,
                    isEstimated = true,
                    alwaysShowVoltage = true
                )
            }
        }

        if (bleConnected && bleBatteryPercent != null && bleBatteryPercent > 0) {
            return ResolvedBatteryState(
                percent = bleBatteryPercent.coerceIn(0, 100),
                voltageVolts = validBleVoltage,
                sourceKind = BatterySourceKind.VEHICLE_BLE,
                nominalVoltage = voltageEstimate?.nominalVoltage,
                isEstimated = false,
                alwaysShowVoltage = validBleVoltage != null
            )
        }

        // Priority 3.5: Graceful background hold when OS suspends unfiltered Xiaoha BLE scanning
        // and no live vehicle BLE battery exists.
        if (allowStaleXiaohaHold &&
            config.xiaohaEnabled &&
            xiaohaReading != null &&
            xiaohaAgeSec != null &&
            xiaohaAgeSec <= xiaohaBackgroundHoldTimeoutSec
        ) {
            return ResolvedBatteryState(
                percent = xiaohaReading.percent.coerceIn(0, 100),
                voltageVolts = validBleVoltage,
                sourceKind = BatterySourceKind.XIAOHA_BLE,
                nominalVoltage = voltageEstimate?.nominalVoltage,
                isEstimated = false,
                alwaysShowVoltage = validBleVoltage != null,
                xiaohaDeviceName = xiaohaReading.rawName,
                xiaohaAgeSec = xiaohaAgeSec
            )
        }

        return ResolvedBatteryState(
            percent = null,
            voltageVolts = null,
            sourceKind = BatterySourceKind.NONE,
            nominalVoltage = null,
            isEstimated = false,
            alwaysShowVoltage = false
        )
    }
}
