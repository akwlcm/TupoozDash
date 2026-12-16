// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.controller

import com.zyfzsi.ninebotdash.core.ble.VehicleBLETelemetry
import com.zyfzsi.ninebotdash.core.telemetry.NinebotRangeMode
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySnapshot
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySource
import com.zyfzsi.ninebotdash.core.telemetry.VehicleGearReading
import java.util.Locale
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/**
 * Stateless telemetry arbitration across Phone GPS+IMU, Ninebot BLE, and External Controller BLE.
 * Exact 1:1 Kotlin port of Swift `TelemetrySourceArbiter.swift`.
 */
object TelemetrySourceArbiter {
    const val DEFAULT_CONTROLLER_BASE_LAG_SEC = 0.55

    data class Result(
        val snapshot: TelemetrySnapshot,
        val rawDirectSpeedForDiag: Double?,
        val compensatedDirectSpeedForDiag: Double?,
        val directSpeedAgeSec: Double?,
        val activeDirectSpeedHz: Double,
        val sourceSwitchReason: String?,
        val controllerOwnsSpeedAndPower: Boolean,
        val effectiveBleConnectedForBattery: Boolean,
        val effectiveBleBatteryPercent: Int?,
        val effectiveBleVoltageVolts: Double?,
        val effectiveBlePowerWatts: Double?,
        val updatedLastHistoryUptimeSec: Double
    )

    fun merge(
        baseGpsSnapshot: TelemetrySnapshot,
        nowUptimeSec: Double,
        nowWallMs: Long = System.currentTimeMillis(),
        preferNinebotBLE: Boolean,
        ninebotConnected: Boolean,
        ninebotTelemetry: VehicleBLETelemetry,
        ninebotSpeedHz: Double,
        ninebotRangeMode: NinebotRangeMode = NinebotRangeMode.STANDARD,
        controllerEnabled: Boolean,
        useControllerSpeed: Boolean,
        controllerConnected: Boolean,
        controllerTelemetry: ExternalControllerTelemetry,
        controllerSpeedHz: Double,
        controllerImuDeltaKmh: Double = 0.0,
        bmsPowerFallbackWatts: Double? = null,
        bmsPeakPowerWatts: Double = 0.0,
        bmsPeakRegenWatts: Double = 0.0,
        speedHistory: MutableList<Double>,
        lastHistoryUptimeSec: Double
    ): Result {
        val activeControllerConnected = controllerEnabled && controllerConnected
        var snap = baseGpsSnapshot.copy(bleConnected = activeControllerConnected || ninebotConnected)
        var nextHistoryUptime = lastHistoryUptimeSec
        val freshNinebot = if (ninebotConnected) ninebotTelemetry.freshReadings(nowUptimeSec) else VehicleBLETelemetry()

        if (ninebotConnected) {
            snap = snap.copy(
                vehicleRangeKm = freshNinebot.preferredRangeKm(ninebotRangeMode),
                vehicleMainPowerOn = freshNinebot.effectiveVehiclePoweredOn,
                tirePressure = freshNinebot.tirePressure,
                vehicleTripDistanceKm = freshNinebot.tripDistanceKm,
                vehicleRunningTimeSec = freshNinebot.tripDurationSec,
                tripDistanceKm = if (!activeControllerConnected && freshNinebot.tripDistanceKm != null) freshNinebot.tripDistanceKm else snap.tripDistanceKm,
                tripDurationSec = if (!activeControllerConnected && freshNinebot.tripDurationSec != null) freshNinebot.tripDurationSec else snap.tripDurationSec
            )
        }

        // Gear is strictly read from Ninebot vehicle BLE `DIS 0x01:0x09` — never from external motor controllers.
        val resolvedGear = if (ninebotConnected) {
            freshNinebot.gearReading
        } else {
            VehicleGearReading()
        }
        snap = snap.copy(vehicleGear = resolvedGear)

        if (activeControllerConnected && controllerTelemetry.powerWatts != null) {
            snap = snap.copy(
                vehiclePowerWatts = controllerTelemetry.powerWatts,
                peakPowerWatts = max(controllerTelemetry.peakPowerWatts, ninebotTelemetry.peakPowerWatts),
                peakRegenWatts = min(controllerTelemetry.peakRegenWatts, ninebotTelemetry.peakRegenWatts)
            )
        } else if (ninebotConnected && freshNinebot.powerWatts != null) {
            snap = snap.copy(
                vehiclePowerWatts = freshNinebot.powerWatts,
                peakPowerWatts = ninebotTelemetry.peakPowerWatts,
                peakRegenWatts = ninebotTelemetry.peakRegenWatts
            )
        } else if (bmsPowerFallbackWatts != null) {
            snap = snap.copy(
                vehiclePowerWatts = bmsPowerFallbackWatts,
                peakPowerWatts = max(snap.peakPowerWatts, max(bmsPeakPowerWatts, max(0.0, bmsPowerFallbackWatts))),
                peakRegenWatts = min(snap.peakRegenWatts, min(bmsPeakRegenWatts, min(0.0, bmsPowerFallbackWatts)))
            )
        } else if (ninebotConnected) {
            snap = snap.copy(
                vehiclePowerWatts = freshNinebot.powerWatts,
                peakPowerWatts = ninebotTelemetry.peakPowerWatts,
                peakRegenWatts = ninebotTelemetry.peakRegenWatts
            )
        }

        val ctrlSpeedAge: Double? = if (activeControllerConnected) {
            controllerTelemetry.speedAgeSec(nowUptimeSec, nowWallMs)
        } else {
            null
        }
        val freshCtrlSpeed: Double? = if (activeControllerConnected && useControllerSpeed) {
            controllerTelemetry.freshSpeedKmh(nowUptimeSec, nowWallMs)
        } else {
            null
        }

        val nbSpeedAge: Double? = if (ninebotConnected) {
            ninebotTelemetry.lastSpeedUpdatedUptimeSec?.let { max(0.0, nowUptimeSec - it) }
                ?: ninebotTelemetry.lastSpeedUpdatedMs?.let { max(0.0, (nowWallMs - it) / 1000.0) }
        } else {
            null
        }
        val nbSpeedFresh = nbSpeedAge != null && nbSpeedAge < 6.0

        var rawDirectSpeed: Double? = null
        var compensatedDirectSpeed: Double? = null
        var directSpeedAge: Double? = null
        var activeHz = 0.0
        val switchReason: String
        var ctrlOwnsSpeed = false

        if (freshCtrlSpeed != null) {
            val ctrlSpeed = freshCtrlSpeed
            val appliedImuDelta = computeSafeControllerLeadDelta(
                rawSpeedKmh = ctrlSpeed,
                powerWatts = controllerTelemetry.powerWatts,
                rawImuDeltaKmh = controllerImuDeltaKmh
            )
            var effectiveSpeed = max(0.0, ctrlSpeed + appliedImuDelta)
            if (ctrlSpeed < 0.8 && appliedImuDelta < 0.0) {
                effectiveSpeed = 0.0
            }

            rawDirectSpeed = ctrlSpeed
            compensatedDirectSpeed = effectiveSpeed
            directSpeedAge = ctrlSpeedAge
            activeHz = controllerSpeedHz
            ctrlOwnsSpeed = true
            nextHistoryUptime = appendHistory(speedHistory, nextHistoryUptime, effectiveSpeed, nowUptimeSec)
            snap = snap.copy(
                telemetrySource = TelemetrySource.EXTERNAL_CONTROLLER,
                speedKmh = effectiveSpeed,
                maxSpeedKmh = max(controllerTelemetry.tripMaxSpeedKmh, max(ctrlSpeed, effectiveSpeed)),
                avgSpeedKmh = if (controllerTelemetry.tripDurationSec >= 1.0) controllerTelemetry.tripAvgSpeedKmh else snap.avgSpeedKmh,
                tripDistanceKm = if (controllerTelemetry.tripDurationSec >= 1.0) controllerTelemetry.tripDistanceKm else snap.tripDistanceKm,
                tripDurationSec = if (controllerTelemetry.tripDurationSec >= 1.0) controllerTelemetry.tripDurationSec else snap.tripDurationSec,
                speedHistory = speedHistory.toList()
            )
            switchReason = "已切换为外接控制器实时车速"
        } else if (ninebotConnected && preferNinebotBLE && nbSpeedFresh && freshNinebot.speedKmh != null) {
            val nbSpeed = freshNinebot.speedKmh
            rawDirectSpeed = nbSpeed
            compensatedDirectSpeed = nbSpeed
            directSpeedAge = nbSpeedAge
            activeHz = ninebotSpeedHz
            nextHistoryUptime = appendHistory(speedHistory, nextHistoryUptime, nbSpeed, nowUptimeSec)
            snap = snap.copy(
                telemetrySource = TelemetrySource.VEHICLE_BLE,
                speedKmh = nbSpeed,
                maxSpeedKmh = max(freshNinebot.tripMaxSpeedKmh ?: snap.maxSpeedKmh, nbSpeed),
                avgSpeedKmh = freshNinebot.tripAvgSpeedKmh ?: snap.avgSpeedKmh,
                tripDistanceKm = freshNinebot.tripDistanceKm ?: snap.tripDistanceKm,
                tripDurationSec = freshNinebot.tripDurationSec ?: snap.tripDurationSec,
                speedHistory = speedHistory.toList()
            )
            switchReason = "已切换为九号蓝牙实时车速"
        } else if (activeControllerConnected && !useControllerSpeed) {
            switchReason = "外接控制器已关闭车速接管，使用手机测速（保留控制器实时功率与电压）"
        } else if (activeControllerConnected && ctrlSpeedAge != null && ctrlSpeedAge >= ExternalControllerTelemetry.SPEED_FRESHNESS_SEC) {
            switchReason = String.format(Locale.US, "控制器车速超过 %.1fs 未更新，临时回退手机测速", ctrlSpeedAge)
        } else if (ninebotConnected && !preferNinebotBLE) {
            switchReason = "已切换为 GPS+IMU（设置中关闭了蓝牙优先）"
        } else if (ninebotConnected && nbSpeedAge != null && nbSpeedAge >= 6.0) {
            switchReason = String.format(Locale.US, "BLE 车速超过 %.1fs 未更新，临时回退 GPS+IMU", nbSpeedAge)
        } else if (activeControllerConnected || ninebotConnected) {
            switchReason = "等待蓝牙首个车速回包，暂用 GPS+IMU"
        } else {
            switchReason = "蓝牙未连接，使用 GPS+IMU"
        }

        val ctrlVoltage = if (activeControllerConnected) controllerTelemetry.packVoltageVolts else null
        val nbVoltage = if (ninebotConnected) freshNinebot.packVoltageVolts else null
        val effectiveVoltage = ctrlVoltage ?: nbVoltage

        val ctrlPower = if (activeControllerConnected) controllerTelemetry.powerWatts else null
        val nbPower = if (ninebotConnected) freshNinebot.powerWatts else null
        val effectivePower = ctrlPower ?: nbPower

        val ctrlSoc = if (activeControllerConnected) controllerTelemetry.batteryPercent?.takeIf { it > 0 } else null
        val nbSoc = if (ninebotConnected) freshNinebot.batteryPercent?.takeIf { it > 0 } else null
        val effectiveSoc = ctrlSoc ?: nbSoc

        return Result(
            snapshot = snap,
            rawDirectSpeedForDiag = rawDirectSpeed,
            compensatedDirectSpeedForDiag = compensatedDirectSpeed,
            directSpeedAgeSec = directSpeedAge,
            activeDirectSpeedHz = activeHz,
            sourceSwitchReason = switchReason,
            controllerOwnsSpeedAndPower = ctrlOwnsSpeed && controllerTelemetry.powerWatts != null,
            effectiveBleConnectedForBattery = activeControllerConnected || ninebotConnected,
            effectiveBleBatteryPercent = effectiveSoc,
            effectiveBleVoltageVolts = effectiveVoltage,
            effectiveBlePowerWatts = effectivePower,
            updatedLastHistoryUptimeSec = nextHistoryUptime
        )
    }

    private fun computeSafeControllerLeadDelta(
        rawSpeedKmh: Double,
        powerWatts: Double?,
        rawImuDeltaKmh: Double
    ): Double {
        if (abs(rawImuDeltaKmh) < 0.35) return 0.0
        val clamped = rawImuDeltaKmh.coerceIn(-18.0, 18.0)
        val activeDrivePower = (powerWatts ?: 0.0) >= 120.0
        if (rawSpeedKmh < 0.4) {
            return if (clamped > 0.0 && activeDrivePower && clamped >= 0.6) min(clamped, 8.0) else 0.0
        }
        if (rawSpeedKmh < 2.0 && !activeDrivePower) {
            return clamped * (rawSpeedKmh / 2.0)
        }
        return clamped
    }

    private fun appendHistory(
        history: MutableList<Double>,
        lastAt: Double,
        speed: Double,
        now: Double
    ): Double {
        if (now - lastAt >= 0.4 || history.isEmpty()) {
            history.add(speed)
            while (history.size > 60) history.removeAt(0)
            return now
        }
        return lastAt
    }
}
