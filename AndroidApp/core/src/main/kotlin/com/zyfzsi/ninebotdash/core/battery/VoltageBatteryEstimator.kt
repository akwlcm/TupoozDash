// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.battery

import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Exact 1:1 Kotlin port of Swift `VoltageBatteryEstimator`.
 * Hybrid voltage + Ah capacity SOC estimator for Ninebot vehicles without a metering module.
 */
class VoltageBatteryEstimator {
    data class Estimate(
        val percent: Int,
        val exactPercent: Double,
        val nominalVoltage: Int,
        val filteredVoltage: Double,
        val compensatedVoltage: Double
    )

    private var lockedAutoNominalVoltage: Int? = null
    private var estimatedSoc: Double? = null
    private var filteredVoltage: Double? = null
    private var lastUpdateUptime: Double = 0.0
    private var restSinceUptime: Double? = null
    private var lastChemistry: BatteryChemistry? = null
    private var lastPlatform: BatteryVoltagePlatform? = null

    val detectedNominalVoltage: Int? get() = lockedAutoNominalVoltage

    fun reset() {
        lockedAutoNominalVoltage = null
        estimatedSoc = null
        filteredVoltage = null
        lastUpdateUptime = 0.0
        restSinceUptime = null
    }

    fun update(
        voltageVolts: Double,
        powerWatts: Double?,
        config: BatterySettingsConfig,
        uptimeSec: Double
    ): Estimate {
        if (lastPlatform != config.voltagePlatform || lastChemistry != config.batteryChemistry) {
            reset()
            lastPlatform = config.voltagePlatform
            lastChemistry = config.batteryChemistry
        }

        val clampedV = voltageVolts.coerceIn(20.0, 120.0)
        val dt = if (lastUpdateUptime > 0.0) (uptimeSec - lastUpdateUptime).coerceIn(0.0, 2.5) else 0.0
        lastUpdateUptime = uptimeSec

        val absPower = abs(powerWatts ?: 0.0)
        val isLowLoad = powerWatts == null || absPower < 80.0
        if (isLowLoad) {
            if (restSinceUptime == null) restSinceUptime = uptimeSec
        } else {
            restSinceUptime = null
        }
        val restDuration = restSinceUptime?.let { uptimeSec - it } ?: 0.0

        val nominal = resolveNominalVoltage(clampedV, config.voltagePlatform, config.batteryChemistry, isLowLoad)

        val prevV = filteredVoltage
        val filtV = if (prevV != null && dt > 0.0) {
            val vTau = if (powerWatts == null) 6.0 else 1.2
            val alpha = 1.0 - exp(-dt / vTau)
            prevV + (clampedV - prevV) * alpha
        } else {
            clampedV
        }
        filteredVoltage = filtV

        val capAh = config.batteryCapacityAh.coerceIn(5.0, 300.0)
        val compV = if (powerWatts != null && abs(powerWatts) >= 20.0) {
            val currentA = powerWatts / max(28.0, clampedV)
            val rInt = estimatedInternalResistanceOhms(nominal, config.batteryChemistry, capAh)
            val maxComp = nominal * 0.125
            val sagDelta = (currentA * rInt).coerceIn(-maxComp, maxComp)
            clampedV + sagDelta
        } else {
            filtV
        }

        val ocvSoc = lookupOCVSocPercent(compV, nominal, config.batteryChemistry)

        val currentSoc = estimatedSoc
        var soc = if (currentSoc != null && dt > 0.0) {
            var next = currentSoc
            val totalWh = max(120.0, nominal.toDouble() * capAh)
            if (powerWatts != null) {
                val effectiveWatts = if (powerWatts >= 0.0) (powerWatts / 0.94) else (powerWatts * 0.80)
                val deltaWh = effectiveWatts * (dt / 3600.0)
                val deltaSoc = -(deltaWh / totalWh) * 100.0
                next = (next + deltaSoc).coerceIn(0.0, 100.0)

                if (isLowLoad && restDuration >= 4.0) {
                    val restOcv = lookupOCVSocPercent(filtV, nominal, config.batteryChemistry)
                    val diff = restOcv - next
                    val tau = if (diff > 8.0) 2.5 else 22.0
                    val alpha = 1.0 - exp(-dt / tau)
                    next += diff * alpha
                } else {
                    val alpha = 1.0 - exp(-dt / 180.0)
                    next += (ocvSoc - next) * alpha
                }
            } else {
                val alpha = 1.0 - exp(-dt / 8.0)
                next += (ocvSoc - next) * alpha
            }
            next
        } else {
            ocvSoc
        }

        soc = soc.coerceIn(0.0, 100.0)
        estimatedSoc = soc

        return Estimate(
            percent = soc.roundToInt(),
            exactPercent = soc,
            nominalVoltage = nominal,
            filteredVoltage = filtV,
            compensatedVoltage = compV
        )
    }

    private fun resolveNominalVoltage(
        voltage: Double,
        platform: BatteryVoltagePlatform,
        chemistry: BatteryChemistry,
        isLowLoad: Boolean
    ): Int {
        platform.fixedNominalVoltage?.let { fixed ->
            lockedAutoNominalVoltage = fixed
            return fixed
        }
        val (lowCut, highCut) = autoThresholds(chemistry)
        val locked = lockedAutoNominalVoltage
        if (locked != null) {
            if (isLowLoad) {
                when (locked) {
                    48 -> when {
                        voltage >= highCut + 1.5 -> lockedAutoNominalVoltage = 72
                        voltage >= lowCut + 1.5 -> lockedAutoNominalVoltage = 60
                    }
                    60 -> when {
                        voltage >= highCut + 1.5 -> lockedAutoNominalVoltage = 72
                        voltage <= lowCut - 5.5 -> lockedAutoNominalVoltage = 48
                    }
                    else -> when {
                        voltage <= lowCut - 1.5 -> lockedAutoNominalVoltage = 48
                        voltage <= highCut - 7.0 -> lockedAutoNominalVoltage = 60
                    }
                }
            }
            return lockedAutoNominalVoltage ?: locked
        }
        val detected = detectNominalVoltage(voltage, chemistry)
        lockedAutoNominalVoltage = detected
        return detected
    }

    companion object {
        private fun autoThresholds(chemistry: BatteryChemistry): Pair<Double, Double> = when (chemistry) {
            BatteryChemistry.TERNARY_LITHIUM -> 55.8 to 68.5
            BatteryChemistry.LFP -> 56.8 to 71.0
            BatteryChemistry.LEAD_ACID -> 55.2 to 67.8
        }

        fun detectNominalVoltage(
            voltage: Double,
            chemistry: BatteryChemistry = BatteryChemistry.TERNARY_LITHIUM
        ): Int {
            val (lowCut, highCut) = autoThresholds(chemistry)
            return when {
                voltage < lowCut -> 48
                voltage < highCut -> 60
                else -> 72
            }
        }

        fun detectNominal48Or72(voltage: Double): Int =
            detectNominalVoltage(voltage, BatteryChemistry.TERNARY_LITHIUM)

        fun lookupOCVSocPercent(
            voltage: Double,
            nominalVoltage: Int,
            chemistry: BatteryChemistry
        ): Double {
            val curve = voltageBreakpoints(nominalVoltage, chemistry)
            if (curve.size != 11) return 0.0
            if (voltage <= curve[0]) return 0.0
            if (voltage >= curve[10]) return 100.0
            for (idx in 0 until 10) {
                val v0 = curve[idx]
                val v1 = curve[idx + 1]
                if (voltage <= v1) {
                    val frac = (voltage - v0) / max(0.0001, v1 - v0)
                    return idx * 10.0 + frac * 10.0
                }
            }
            return 100.0
        }

        private fun estimatedInternalResistanceOhms(
            nominalVoltage: Int,
            chemistry: BatteryChemistry,
            capacityAh: Double
        ): Double {
            val baseAt24Ah = when (chemistry) {
                BatteryChemistry.TERNARY_LITHIUM -> when {
                    nominalVoltage <= 52 -> 0.095
                    nominalVoltage <= 64 -> 0.120
                    else -> 0.145
                }
                BatteryChemistry.LFP -> when {
                    nominalVoltage <= 52 -> 0.085
                    nominalVoltage <= 64 -> 0.105
                    else -> 0.130
                }
                BatteryChemistry.LEAD_ACID -> when {
                    nominalVoltage <= 52 -> 0.180
                    nominalVoltage <= 64 -> 0.225
                    else -> 0.270
                }
            }
            return baseAt24Ah * (24.0 / max(10.0, capacityAh))
        }

        private fun voltageBreakpoints(nominalVoltage: Int, chemistry: BatteryChemistry): DoubleArray {
            return when (chemistry) {
                BatteryChemistry.TERNARY_LITHIUM -> {
                    val cells = when {
                        nominalVoltage <= 52 -> 13.0
                        nominalVoltage <= 64 -> 16.0
                        else -> 20.0
                    }
                    doubleArrayOf(3.20, 3.48, 3.58, 3.63, 3.67, 3.72, 3.78, 3.86, 3.95, 4.06, 4.20)
                        .map { it * cells }.toDoubleArray()
                }
                BatteryChemistry.LFP -> {
                    val cells = when {
                        nominalVoltage <= 52 -> 16.0
                        nominalVoltage <= 64 -> 20.0
                        else -> 24.0
                    }
                    doubleArrayOf(2.85, 3.12, 3.20, 3.23, 3.25, 3.27, 3.29, 3.31, 3.33, 3.36, 3.50)
                        .map { it * cells }.toDoubleArray()
                }
                BatteryChemistry.LEAD_ACID -> {
                    val blocks = when {
                        nominalVoltage <= 52 -> 4.0
                        nominalVoltage <= 64 -> 5.0
                        else -> 6.0
                    }
                    doubleArrayOf(10.50, 11.40, 11.75, 11.98, 12.16, 12.32, 12.48, 12.64, 12.80, 12.98, 13.20)
                        .map { it * blocks }.toDoubleArray()
                }
            }
        }
    }
}
