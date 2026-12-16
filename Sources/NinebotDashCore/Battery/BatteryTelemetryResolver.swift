// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Single source of truth arbitrating all vehicle battery sources:
/// 1. Demo ride simulator (when `isDemoMode == true`)
/// 2. Direct Bluetooth Smart BMS (JK / JBD / ANT / Daly / TianPower, coulomb-counted SOC + pack voltage)
/// 3. Xiaoha lithium BLE broadcast (`HBB...SOCxxx`, works with or without Ninebot BLE)
/// 4. Ninebot BLE without metering module (`0xB5 == 0` / unavailable + live pack voltage -> mandatory voltage + Ah-simulated SOC)
/// 5. Ninebot BLE native SOC (`0xB5 > 0`, optionally accompanied by live pack voltage)
/// 6. Disconnected & no independent battery -> `.none` (`percent == nil`, `voltage == nil`; NEVER falls back to phone battery!)
public final class BatteryTelemetryResolver {
    public let xiaohaStaleTimeoutSec: TimeInterval
    public let xiaohaBackgroundHoldTimeoutSec: TimeInterval
    public let bmsStaleTimeoutSec: TimeInterval
    private let estimator = VoltageBatteryEstimator()
    private var wasLiveSourceConnected = false

    public init(
        xiaohaStaleTimeoutSec: TimeInterval = 180.0,
        xiaohaBackgroundHoldTimeoutSec: TimeInterval = 1800.0,
        bmsStaleTimeoutSec: TimeInterval = 15.0
    ) {
        self.xiaohaStaleTimeoutSec = max(30.0, xiaohaStaleTimeoutSec)
        self.xiaohaBackgroundHoldTimeoutSec = max(self.xiaohaStaleTimeoutSec, xiaohaBackgroundHoldTimeoutSec)
        self.bmsStaleTimeoutSec = max(5.0, bmsStaleTimeoutSec)
    }

    public func resetEstimator() {
        estimator.reset()
    }

    public func resolve(
        isDemoMode: Bool,
        demoPercent: Int?,
        demoVoltage: Double?,
        bleConnected: Bool,
        bleBatteryPercent: Int?,
        bleVoltageVolts: Double?,
        blePowerWatts: Double?,
        xiaohaReading: XiaohaBatteryReading?,
        config: BatterySettingsConfig,
        uptime: TimeInterval,
        allowStaleXiaohaHold: Bool = false,
        bmsEnabled: Bool = false,
        bmsConnected: Bool = false,
        bmsTelemetry: BMSTelemetry? = nil,
        bmsDeviceName: String? = nil
    ) -> ResolvedBatteryState {
        if isDemoMode {
            return ResolvedBatteryState(
                percent: demoPercent,
                voltageVolts: demoVoltage,
                sourceKind: .demo,
                nominalVoltage: demoVoltage.map { VoltageBatteryEstimator.detectNominalVoltage(voltage: $0, chemistry: config.batteryChemistry) },
                isEstimated: false,
                alwaysShowVoltage: false
            )
        }

        let bmsActive = bmsEnabled && bmsConnected
        let hasLiveSource = bleConnected || bmsActive
        if wasLiveSourceConnected && !hasLiveSource {
            estimator.reset()
        }
        wasLiveSourceConnected = hasLiveSource

        // Validate fresh Smart BMS telemetry upfront so it can serve both Priority 1 display
        // and the voltage/power fallback chain feeding VoltageBatteryEstimator.
        let freshBms: BMSTelemetry?
        if bmsActive, let bms = bmsTelemetry, bms.hasValidBatteryData {
            let age = bms.lastUpdatedUptime.map { max(0.0, uptime - $0) } ?? 0.0
            freshBms = (age <= bmsStaleTimeoutSec) ? bms : nil
        } else {
            freshBms = nil
        }

        // Validate real traction-pack voltage (25V..125V filters out 0V / 12V aux noise while covering 48V-96V packs)
        let validBleVoltage: Double?
        if bleConnected, let v = bleVoltageVolts, v >= 25.0 && v <= 125.0 {
            validBleVoltage = v
        } else {
            validBleVoltage = nil
        }
        let validBlePower: Double? = (bleConnected && blePowerWatts?.isFinite == true) ? blePowerWatts : nil

        let validBmsVoltage: Double? = freshBms?.packVoltageVolts.flatMap { ($0 >= 10.0 && $0 <= 130.0) ? $0 : nil }
        let validBmsEstimatorVoltage: Double? = validBmsVoltage.flatMap { ($0 >= 25.0 && $0 <= 125.0) ? $0 : nil }
        let bmsPowerWatts: Double? = freshBms.flatMap { bms -> Double? in
            if let p = bms.dischargePowerWatts, p.isFinite {
                return p
            }
            if let v = validBmsVoltage, let i = bms.currentAmps, i.isFinite {
                let p = -(v * i)
                return abs(p) < 0.05 ? 0.0 : p
            }
            return nil
        }

        // Keep estimator warm whenever live BLE or fresh Smart BMS traction voltage is available.
        // Fallback chain: Vehicle/Controller BLE voltage & power -> Smart BMS pack voltage & discharge power.
        let estimatorVoltage = validBleVoltage ?? validBmsEstimatorVoltage
        let estimatorPower = validBlePower ?? bmsPowerWatts
        let voltageEstimate: VoltageBatteryEstimator.Estimate? = estimatorVoltage.map { v in
            estimator.update(voltageVolts: v, powerWatts: estimatorPower, config: config, uptime: uptime)
        }

        // Priority 1: Direct Smart BMS (coulomb-counted SOC by default, or App energy-integrated SOC
        // when `config.preferIntegratedSOC` is enabled for voltage-lookup BMS boards).
        if let bms = freshBms {
            let resolvedVoltage = validBmsVoltage ?? validBleVoltage
            let useIntegratedSoc = config.preferIntegratedSOC && voltageEstimate != nil
            let resolvedPercent = useIntegratedSoc ? voltageEstimate?.percent : bms.socPercent
            let nominal: Int?
            if useIntegratedSoc, let est = voltageEstimate {
                nominal = est.nominalVoltage
            } else {
                nominal = resolvedVoltage.map {
                    VoltageBatteryEstimator.detectNominalVoltage(voltage: $0, chemistry: config.batteryChemistry)
                } ?? voltageEstimate?.nominalVoltage
            }
            return ResolvedBatteryState(
                percent: resolvedPercent,
                voltageVolts: resolvedVoltage,
                sourceKind: .smartBMS,
                nominalVoltage: nominal,
                isEstimated: useIntegratedSoc,
                alwaysShowVoltage: resolvedVoltage != nil,
                bmsDeviceName: bmsDeviceName,
                bmsProtocolLabel: bms.detectedProtocolLabel,
                bmsCurrentAmps: bms.currentAmps,
                bmsDeltaCellMv: bms.deltaCellMillivolts
            )
        }

        // Check Xiaoha reading freshness
        var xiaohaAgeSec: TimeInterval?
        var freshXiaoha: (reading: XiaohaBatteryReading, age: TimeInterval)?
        if config.xiaohaEnabled, let xh = xiaohaReading {
            let age = max(0.0, uptime - xh.observedUptime)
            xiaohaAgeSec = age
            if age <= xiaohaStaleTimeoutSec {
                freshXiaoha = (xh, age)
            }
        }

        // Priority 1: Xiaoha lithium battery broadcast (works whether Ninebot BLE is connected or not;
        // if Ninebot BLE is also connected and provides voltage, keep displaying live voltage too!)
        if let xh = freshXiaoha {
            return ResolvedBatteryState(
                percent: xh.reading.percent,
                voltageVolts: validBleVoltage,
                sourceKind: .xiaohaBLE,
                nominalVoltage: voltageEstimate?.nominalVoltage,
                isEstimated: false,
                alwaysShowVoltage: validBleVoltage != nil,
                xiaohaDeviceName: xh.reading.rawName,
                xiaohaAgeSec: xh.age
            )
        }

        // Priority 2: Connected Ninebot BLE without metering module (0xB5 == 0 or nil) or forced voltage simulation
        if bleConnected, let v = validBleVoltage, let est = voltageEstimate {
            let missingMeteringModule = (bleBatteryPercent == nil || bleBatteryPercent == 0)
            if config.forceVoltageSimulation || missingMeteringModule {
                return ResolvedBatteryState(
                    percent: est.percent,
                    voltageVolts: v,
                    sourceKind: .voltageEstimated,
                    nominalVoltage: est.nominalVoltage,
                    isEstimated: true,
                    alwaysShowVoltage: true
                )
            }
        }

        // Priority 3: Connected Ninebot BLE with working metering module (0xB5 > 0)
        if bleConnected, let blePct = bleBatteryPercent, blePct > 0 {
            return ResolvedBatteryState(
                percent: min(max(blePct, 0), 100),
                voltageVolts: validBleVoltage,
                sourceKind: .vehicleBLE,
                nominalVoltage: voltageEstimate?.nominalVoltage,
                isEstimated: false,
                alwaysShowVoltage: validBleVoltage != nil
            )
        }

        // Priority 3.5: Graceful background hold when OS suspends unfiltered Xiaoha BLE scanning
        // (e.g. iOS lock-screen with no advertised Service UUID) and no live vehicle BLE battery exists.
        if allowStaleXiaohaHold,
           config.xiaohaEnabled,
           let xh = xiaohaReading,
           let age = xiaohaAgeSec,
           age <= xiaohaBackgroundHoldTimeoutSec {
            return ResolvedBatteryState(
                percent: xh.percent,
                voltageVolts: validBleVoltage,
                sourceKind: .xiaohaBLE,
                nominalVoltage: voltageEstimate?.nominalVoltage,
                isEstimated: false,
                alwaysShowVoltage: validBleVoltage != nil,
                xiaohaDeviceName: xh.rawName,
                xiaohaAgeSec: age
            )
        }

        // Priority 4: No BLE & no fresh Xiaoha -> cleanly report NO battery (never phone battery!)
        return ResolvedBatteryState(
            percent: nil,
            voltageVolts: nil,
            sourceKind: .none,
            nominalVoltage: nil,
            isEstimated: false,
            alwaysShowVoltage: false
        )
    }
}
