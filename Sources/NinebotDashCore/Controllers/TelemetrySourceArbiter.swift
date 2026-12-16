// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).
// Modified 2026-12-04 by chang797 for upstream review.

import Foundation

/// Inputs and output for stateless telemetry arbitration across Phone GPS+IMU,
/// Ninebot vehicle BLE, and an independent External Motor Controller BLE link.
public enum TelemetrySourceArbiter {
    public struct Result: Sendable {
        public var snapshot: TelemetrySnapshot
        public var rawDirectSpeedForDiag: Double?
        public var compensatedDirectSpeedForDiag: Double?
        public var directSpeedAgeSec: TimeInterval?
        public var activeDirectSpeedHz: Double
        public var sourceSwitchReason: String?
        public var controllerOwnsSpeedAndPower: Bool
        public var effectiveBleConnectedForBattery: Bool
        public var effectiveBleBatteryPercent: Int?
        public var effectiveBleVoltageVolts: Double?
        public var effectiveBlePowerWatts: Double?
    }

    /// Default short-window IMU lead horizon (seconds) compensating for FarDriver's ~200 ms BLE
    /// poll cadence plus internal RPM filter lag without overshoot.
    public static let defaultControllerBaseLagSec: TimeInterval = 0.55

    public static func merge(
        baseGpsSnapshot: TelemetrySnapshot,
        nowUptime: TimeInterval,
        preferNinebotBLE: Bool,
        ninebotConnected: Bool,
        ninebotTelemetry: VehicleBLETelemetry,
        ninebotSpeedHz: Double,
        ninebotRangeMode: NinebotRangeMode = .standard,
        controllerEnabled: Bool,
        useControllerSpeed: Bool,
        controllerConnected: Bool,
        controllerTelemetry: ExternalControllerTelemetry,
        controllerSpeedHz: Double,
        controllerImuDeltaKmh: Double = 0,
        bmsPowerFallbackWatts: Double? = nil,
        bmsPeakPowerWatts: Double = 0,
        bmsPeakRegenWatts: Double = 0,
        speedHistory: inout [Double],
        lastHistoryUptime: inout TimeInterval
    ) -> Result {
        var snap = baseGpsSnapshot
        let activeControllerConnected = controllerEnabled && controllerConnected
        snap.bleConnected = activeControllerConnected || ninebotConnected

        let freshNinebot = ninebotConnected ? ninebotTelemetry.freshReadings(at: nowUptime) : VehicleBLETelemetry()

        // Preserve Ninebot-specific vehicle metadata (main power/lock state, preferred range, TPMS,
        // and Gen2 original vehicle trip distance 0xB9 & running time 0xBA) even when GPS+IMU or an
        // external controller drives live speed!
        if ninebotConnected {
            snap.vehicleRangeKm = freshNinebot.preferredRangeKm(mode: ninebotRangeMode)
            snap.vehicleMainPowerOn = freshNinebot.effectiveVehiclePoweredOn
            snap.tirePressure = freshNinebot.tirePressure
            snap.vehicleTripDistanceKm = freshNinebot.tripDistanceKm
            snap.vehicleRunningTimeSec = freshNinebot.tripDurationSec
            if !activeControllerConnected, let gen2Dist = freshNinebot.tripDistanceKm {
                snap.tripDistanceKm = gen2Dist
            }
            if !activeControllerConnected, let gen2Dur = freshNinebot.tripDurationSec {
                snap.tripDurationSec = gen2Dur
            }
        }

        // Gear is strictly read from Ninebot vehicle BLE `DIS 0x01:0x09` — never from external motor controllers.
        if ninebotConnected {
            snap.vehicleGear = freshNinebot.gearReading
        } else {
            snap.vehicleGear = VehicleGearReading()
        }

        // Power priority: External Controller (accurate modified high-power & regen) > Ninebot BLE > Smart BMS fallback
        if activeControllerConnected, let ctrlWatts = controllerTelemetry.powerWatts {
            snap.vehiclePowerWatts = ctrlWatts
            snap.peakPowerWatts = max(controllerTelemetry.peakPowerWatts, ninebotTelemetry.peakPowerWatts)
            snap.peakRegenWatts = min(controllerTelemetry.peakRegenWatts, ninebotTelemetry.peakRegenWatts)
        } else if ninebotConnected, let nbWatts = freshNinebot.powerWatts {
            snap.vehiclePowerWatts = nbWatts
            snap.peakPowerWatts = ninebotTelemetry.peakPowerWatts
            snap.peakRegenWatts = ninebotTelemetry.peakRegenWatts
        } else if let bmsWatts = bmsPowerFallbackWatts {
            snap.vehiclePowerWatts = bmsWatts
            snap.peakPowerWatts = max(snap.peakPowerWatts, max(bmsPeakPowerWatts, max(0.0, bmsWatts)))
            snap.peakRegenWatts = min(snap.peakRegenWatts, min(bmsPeakRegenWatts, min(0.0, bmsWatts)))
        } else if ninebotConnected {
            snap.vehiclePowerWatts = freshNinebot.powerWatts
            snap.peakPowerWatts = ninebotTelemetry.peakPowerWatts
            snap.peakRegenWatts = ninebotTelemetry.peakRegenWatts
        }

        // Freshness checks (6.0s monotonic window)
        let now = Date()
        let ctrlSpeedAge = activeControllerConnected ? controllerTelemetry.speedAge(at: nowUptime, now: now) : nil

        let nbSpeedAge: TimeInterval? = ninebotConnected
            ? (ninebotTelemetry.lastSpeedUpdatedUptime.map { max(0, nowUptime - $0) }
                ?? ninebotTelemetry.lastSpeedUpdatedAt.map { max(0, Date().timeIntervalSince($0)) })
            : nil
        let nbSpeedFresh = nbSpeedAge.map { $0 < 6.0 } ?? false

        var rawDirectSpeed: Double?
        var compensatedDirectSpeed: Double?
        var directSpeedAge: TimeInterval?
        var activeHz: Double = 0
        var switchReason: String?
        var ctrlOwnsSpeed = false

        // Speed priority:
        // 1. External Controller live speed (if enabled, connected, useControllerSpeed, fresh)
        // 2. Ninebot BLE live speed (if connected, preferNinebotBLE, fresh)
        // 3. Phone GPS+IMU (baseGpsSnapshot)
        if activeControllerConnected, useControllerSpeed,
           let ctrlSpeed = controllerTelemetry.freshSpeedKmh(at: nowUptime, now: now) {
            let appliedImuDelta = computeSafeControllerLeadDelta(
                rawSpeedKmh: ctrlSpeed,
                powerWatts: controllerTelemetry.powerWatts,
                rawImuDeltaKmh: controllerImuDeltaKmh
            )
            var effectiveSpeed = max(0.0, ctrlSpeed + appliedImuDelta)
            if ctrlSpeed < 0.8 && appliedImuDelta < 0 {
                effectiveSpeed = 0.0
            }

            snap.telemetrySource = .externalController
            snap.speedKmh = effectiveSpeed
            rawDirectSpeed = ctrlSpeed
            compensatedDirectSpeed = effectiveSpeed
            directSpeedAge = ctrlSpeedAge
            activeHz = controllerSpeedHz
            ctrlOwnsSpeed = true

            snap.maxSpeedKmh = max(controllerTelemetry.tripMaxSpeedKmh, max(ctrlSpeed, effectiveSpeed))
            if controllerTelemetry.tripDurationSec >= 1.0 {
                snap.avgSpeedKmh = controllerTelemetry.tripAvgSpeedKmh
                snap.tripDistanceKm = controllerTelemetry.tripDistanceKm
                snap.tripDurationSec = controllerTelemetry.tripDurationSec
            }
            appendHistory(&speedHistory, lastAt: &lastHistoryUptime, speed: effectiveSpeed, now: nowUptime)
            snap.speedHistory = speedHistory
            switchReason = "已切换为外接控制器实时车速"
        } else if ninebotConnected, preferNinebotBLE, nbSpeedFresh, let nbSpeed = ninebotTelemetry.speedKmh {
            snap.telemetrySource = .vehicleBLE
            snap.speedKmh = nbSpeed
            rawDirectSpeed = nbSpeed
            compensatedDirectSpeed = nbSpeed
            directSpeedAge = nbSpeedAge
            activeHz = ninebotSpeedHz

            if let maxV = freshNinebot.tripMaxSpeedKmh {
                snap.maxSpeedKmh = max(maxV, nbSpeed)
            } else {
                snap.maxSpeedKmh = max(snap.maxSpeedKmh, nbSpeed)
            }
            if let avgV = freshNinebot.tripAvgSpeedKmh { snap.avgSpeedKmh = avgV }
            if let distKm = freshNinebot.tripDistanceKm { snap.tripDistanceKm = distKm }
            if let durSec = freshNinebot.tripDurationSec { snap.tripDurationSec = durSec }
            appendHistory(&speedHistory, lastAt: &lastHistoryUptime, speed: nbSpeed, now: nowUptime)
            snap.speedHistory = speedHistory
            switchReason = "已切换为九号蓝牙实时车速"
        } else if activeControllerConnected && !useControllerSpeed {
            switchReason = "外接控制器已关闭车速接管，使用手机测速（保留控制器实时功率与电压）"
        } else if activeControllerConnected, let age = ctrlSpeedAge, age >= ExternalControllerTelemetry.speedFreshnessInterval {
            switchReason = String(format: "控制器车速超过 %.1fs 未更新，临时回退手机测速", age)
        } else if ninebotConnected && !preferNinebotBLE {
            switchReason = "已切换为 GPS+IMU（设置中关闭了蓝牙优先）"
        } else if ninebotConnected, let age = nbSpeedAge, age >= 6.0 {
            switchReason = String(format: "BLE 车速超过 %.1fs 未更新，临时回退 GPS+IMU", age)
        } else if activeControllerConnected || ninebotConnected {
            switchReason = "等待蓝牙首个车速回包，暂用 GPS+IMU"
        } else {
            switchReason = "蓝牙未连接，使用 GPS+IMU"
        }

        // Battery resolver inputs:
        // Prefer external controller's direct pack voltage & power when online (especially on modified bikes);
        // fall back cleanly to Ninebot BLE values when controller is offline or field is missing.
        let ctrlVoltage = activeControllerConnected ? controllerTelemetry.packVoltageVolts : nil
        let nbVoltage = ninebotConnected ? freshNinebot.packVoltageVolts : nil
        let effectiveVoltage = ctrlVoltage ?? nbVoltage

        let ctrlPower = activeControllerConnected ? controllerTelemetry.powerWatts : nil
        let nbPower = ninebotConnected ? freshNinebot.powerWatts : nil
        let effectivePower = ctrlPower ?? nbPower

        let ctrlSoc = activeControllerConnected ? controllerTelemetry.batteryPercent.flatMap({ $0 > 0 ? $0 : nil }) : nil
        let nbSoc = ninebotConnected ? freshNinebot.batteryPercent.flatMap({ $0 > 0 ? $0 : nil }) : nil
        let effectiveSoc = ctrlSoc ?? nbSoc

        return Result(
            snapshot: snap,
            rawDirectSpeedForDiag: rawDirectSpeed,
            compensatedDirectSpeedForDiag: compensatedDirectSpeed,
            directSpeedAgeSec: directSpeedAge,
            activeDirectSpeedHz: activeHz,
            sourceSwitchReason: switchReason,
            controllerOwnsSpeedAndPower: ctrlOwnsSpeed && controllerTelemetry.powerWatts != nil,
            effectiveBleConnectedForBattery: activeControllerConnected || ninebotConnected,
            effectiveBleBatteryPercent: effectiveSoc,
            effectiveBleVoltageVolts: effectiveVoltage,
            effectiveBlePowerWatts: effectivePower
        )
    }

    private static func computeSafeControllerLeadDelta(
        rawSpeedKmh: Double,
        powerWatts: Double?,
        rawImuDeltaKmh: Double
    ) -> Double {
        guard abs(rawImuDeltaKmh) >= 0.35 else { return 0 }
        let clamped = min(max(rawImuDeltaKmh, -18.0), 18.0)
        let activeDrivePower = (powerWatts ?? 0) >= 120.0
        // Parked / hand-jiggle guard: never invent positive speed while wheel is stopped and motor is idle.
        if rawSpeedKmh < 0.4 {
            if clamped > 0 && activeDrivePower && clamped >= 0.6 {
                return min(clamped, 8.0)
            }
            return 0
        }
        if rawSpeedKmh < 2.0 && !activeDrivePower {
            return clamped * (rawSpeedKmh / 2.0)
        }
        return clamped
    }

    private static func appendHistory(
        _ history: inout [Double],
        lastAt: inout TimeInterval,
        speed: Double,
        now: TimeInterval
    ) {
        if now - lastAt >= 0.4 || history.isEmpty {
            lastAt = now
            history.append(speed)
            if history.count > 60 {
                history.removeFirst(history.count - 60)
            }
        }
    }
}
