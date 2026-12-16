// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Hybrid voltage + Ah capacity SOC estimator for Ninebot vehicles without a BMS/metering module
/// (where `0x01:0xB5` reports `0%` while `0x01:0x33` / `0x01:0xB1` exposes live pack voltage).
///
/// Design:
/// 1. Automatically classifies `48V` / `60V` / `72V` (chemistry-aware thresholds) with hysteresis
///    and load guard so full-throttle sag never flips a locked platform; also honors manual `48V/60V/72V`.
/// 2. Computes sag-compensated open-circuit voltage (`V_ocv ≈ V + I * R_int(V_nom, Ah)`) using
///    live motor power `0xBD` and the user's entered battery capacity (`Ah`).
/// 3. Integrates net energy (`Wh = ∫ P dt`) against total pack energy (`V_nom * Ah`) so simulated
///    SOC stays rock-solid smooth during hard acceleration instead of swinging with voltage sag.
/// 4. Gently re-anchors to settled rest OCV when parked/coasting (`|P| < 80W`), and snaps upward
///    quickly if the pack voltage rises significantly after charging.
public final class VoltageBatteryEstimator {
    public struct Estimate: Sendable, Equatable {
        public let percent: Int
        public let exactPercent: Double
        public let nominalVoltage: Int
        public let filteredVoltage: Double
        public let compensatedVoltage: Double
    }

    private var lockedAutoNominalVoltage: Int?
    private var estimatedSoc: Double?
    private var filteredVoltage: Double?
    private var lastUpdateUptime: TimeInterval = 0
    private var restSinceUptime: TimeInterval?
    private var lastChemistry: BatteryChemistry?
    private var lastPlatform: BatteryVoltagePlatform?
    private var lastCapacityAh: Double?

    public var detectedNominalVoltage: Int? {
        lockedAutoNominalVoltage
    }

    public init() {}

    public func reset() {
        lockedAutoNominalVoltage = nil
        estimatedSoc = nil
        filteredVoltage = nil
        lastUpdateUptime = 0
        restSinceUptime = nil
    }

    /// Updates the hybrid estimator with a live voltage measurement (and optional real-time power).
    public func update(
        voltageVolts: Double,
        powerWatts: Double?,
        config: BatterySettingsConfig,
        uptime: TimeInterval
    ) -> Estimate {
        // Re-anchor cleanly when user changes platform or chemistry in settings
        if lastPlatform != config.voltagePlatform || lastChemistry != config.batteryChemistry {
            reset()
            lastPlatform = config.voltagePlatform
            lastChemistry = config.batteryChemistry
        }
        lastCapacityAh = config.batteryCapacityAh

        let clampedV = min(max(voltageVolts, 20.0), 120.0)
        let dt: Double
        if lastUpdateUptime > 0 {
            dt = min(max(uptime - lastUpdateUptime, 0.0), 2.5)
        } else {
            dt = 0.0
        }
        lastUpdateUptime = uptime

        let absPower = abs(powerWatts ?? 0.0)
        let isLowLoad = powerWatts == nil || absPower < 80.0
        if isLowLoad {
            if restSinceUptime == nil { restSinceUptime = uptime }
        } else {
            restSinceUptime = nil
        }
        let restDuration = restSinceUptime.map { uptime - $0 } ?? 0.0

        // 1. Determine nominal voltage (48V / 60V / 72V)
        let nominal = resolveNominalVoltage(
            voltage: clampedV,
            platform: config.voltagePlatform,
            chemistry: config.batteryChemistry,
            isLowLoad: isLowLoad
        )

        // 2. Smooth filtered voltage for clean display stability & non-power fallback
        let filtV: Double
        if let prevV = filteredVoltage, dt > 0 {
            let vTau = powerWatts == nil ? 6.0 : 1.2
            let alpha = 1.0 - exp(-dt / vTau)
            filtV = prevV + (clampedV - prevV) * alpha
        } else {
            filtV = clampedV
        }
        filteredVoltage = filtV

        // 3. Sag-compensated open-circuit voltage using capacity-scaled internal resistance
        let capAh = min(max(config.batteryCapacityAh, 5.0), 300.0)
        let compV: Double
        if let p = powerWatts, abs(p) >= 20.0 {
            let currentA = p / max(28.0, clampedV)
            let rInt = Self.estimatedInternalResistanceOhms(
                nominalVoltage: nominal,
                chemistry: config.batteryChemistry,
                capacityAh: capAh
            )
            let maxComp = Double(nominal) * 0.125 // cap <= ~6V on 48V, ~9V on 72V
            let sagDelta = min(max(currentA * rInt, -maxComp), maxComp)
            compV = clampedV + sagDelta
        } else {
            compV = filtV
        }

        let ocvSoc = Self.lookupOCVSocPercent(
            voltage: compV,
            nominalVoltage: nominal,
            chemistry: config.batteryChemistry
        )

        // 4. Hybrid Coulomb/energy integration + rest OCV drift correction
        var soc: Double
        if let currentSoc = estimatedSoc, dt > 0 {
            soc = currentSoc
            let totalWh = max(120.0, Double(nominal) * capAh)

            if let p = powerWatts {
                // Discharge draws slightly more chemical Wh due to conversion efficiency; regen recovers ~80%
                let effectiveWatts = p >= 0 ? (p / 0.94) : (p * 0.80)
                let deltaWh = effectiveWatts * (dt / 3600.0)
                let deltaSoc = -(deltaWh / totalWh) * 100.0
                soc = min(max(soc + deltaSoc, 0.0), 100.0)

                if isLowLoad && restDuration >= 4.0 {
                    // Settled at rest: fast upward snap if battery was charged, gentle drift correction otherwise
                    let restOcv = Self.lookupOCVSocPercent(
                        voltage: filtV,
                        nominalVoltage: nominal,
                        chemistry: config.batteryChemistry
                    )
                    let diff = restOcv - soc
                    let tau = diff > 8.0 ? 2.5 : 22.0
                    let alpha = 1.0 - exp(-dt / tau)
                    soc += diff * alpha
                } else {
                    // Under load: very gentle anchor toward sag-compensated OCV to prevent long-term drift
                    let alpha = 1.0 - exp(-dt / 180.0)
                    soc += (ocvSoc - soc) * alpha
                }
            } else {
                // Voltage-only fallback (no power register): strongly smoothed OCV tracking
                let alpha = 1.0 - exp(-dt / 8.0)
                soc += (ocvSoc - soc) * alpha
            }
        } else {
            soc = ocvSoc
        }

        soc = min(max(soc, 0.0), 100.0)
        estimatedSoc = soc

        return Estimate(
            percent: Int(soc.rounded()),
            exactPercent: soc,
            nominalVoltage: nominal,
            filteredVoltage: filtV,
            compensatedVoltage: compV
        )
    }

    /// Pure deterministic OCV -> SOC% (0...100) lookup for a given nominal voltage & chemistry.
    public static func lookupOCVSocPercent(
        voltage: Double,
        nominalVoltage: Int,
        chemistry: BatteryChemistry
    ) -> Double {
        let curve = voltageBreakpoints(nominalVoltage: nominalVoltage, chemistry: chemistry)
        guard curve.count == 11 else { return 0.0 }
        if voltage <= curve[0] { return 0.0 }
        if voltage >= curve[10] { return 100.0 }

        for idx in 0..<10 {
            let v0 = curve[idx]
            let v1 = curve[idx + 1]
            if voltage <= v1 {
                let frac = (voltage - v0) / max(0.0001, v1 - v0)
                return Double(idx) * 10.0 + frac * 10.0
            }
        }
        return 100.0
    }

    /// Static helper for chemistry-aware 48V / 60V / 72V nominal voltage classification.
    public static func detectNominalVoltage(
        voltage: Double,
        chemistry: BatteryChemistry = .ternaryLithium
    ) -> Int {
        let (lowCut, highCut) = autoThresholds(for: chemistry)
        if voltage < lowCut { return 48 }
        if voltage < highCut { return 60 }
        return 72
    }

    /// Backwards-compatible alias forwarding to 3-tier `detectNominalVoltage`.
    public static func detectNominal48Or72(voltage: Double) -> Int {
        detectNominalVoltage(voltage: voltage, chemistry: .ternaryLithium)
    }

    private static func autoThresholds(for chemistry: BatteryChemistry) -> (lowCut: Double, highCut: Double) {
        switch chemistry {
        case .ternaryLithium:
            // 13S (41.6..54.6V) | 16S (51.2..67.2V) | 20S (64.0..84.0V)
            return (55.8, 68.5)
        case .lfp:
            // 16S (45.6..56.0V) | 20S (57.0..70.0V) | 24S (68.4..84.0V)
            return (56.8, 71.0)
        case .leadAcid:
            // 4-block (42.0..52.8V) | 5-block (52.5..66.0V) | 6-block (63.0..79.2V)
            return (55.2, 67.8)
        }
    }

    private func resolveNominalVoltage(
        voltage: Double,
        platform: BatteryVoltagePlatform,
        chemistry: BatteryChemistry,
        isLowLoad: Bool
    ) -> Int {
        if let fixed = platform.fixedNominalVoltage {
            lockedAutoNominalVoltage = fixed
            return fixed
        }
        let (lowCut, highCut) = Self.autoThresholds(for: chemistry)
        if let locked = lockedAutoNominalVoltage {
            if isLowLoad {
                switch locked {
                case 48:
                    if voltage >= highCut + 1.5 {
                        lockedAutoNominalVoltage = 72
                    } else if voltage >= lowCut + 1.5 {
                        lockedAutoNominalVoltage = 60
                    }
                case 60:
                    if voltage >= highCut + 1.5 {
                        lockedAutoNominalVoltage = 72
                    } else if voltage <= lowCut - 5.5 {
                        lockedAutoNominalVoltage = 48
                    }
                default: // 72V
                    if voltage <= lowCut - 1.5 {
                        lockedAutoNominalVoltage = 48
                    } else if voltage <= highCut - 7.0 {
                        lockedAutoNominalVoltage = 60
                    }
                }
            }
            return lockedAutoNominalVoltage ?? locked
        }
        let detected = Self.detectNominalVoltage(voltage: voltage, chemistry: chemistry)
        lockedAutoNominalVoltage = detected
        return detected
    }

    private static func estimatedInternalResistanceOhms(
        nominalVoltage: Int,
        chemistry: BatteryChemistry,
        capacityAh: Double
    ) -> Double {
        let baseAt24Ah: Double
        switch (nominalVoltage, chemistry) {
        case (48, .ternaryLithium): baseAt24Ah = 0.095
        case (60, .ternaryLithium): baseAt24Ah = 0.120
        case (_, .ternaryLithium):  baseAt24Ah = 0.145
        case (48, .lfp):            baseAt24Ah = 0.085
        case (60, .lfp):            baseAt24Ah = 0.105
        case (_, .lfp):             baseAt24Ah = 0.130
        case (48, .leadAcid):       baseAt24Ah = 0.180
        case (60, .leadAcid):       baseAt24Ah = 0.225
        case (_, .leadAcid):        baseAt24Ah = 0.270
        }
        // Larger Ah packs have more parallel cells -> proportionally lower internal resistance
        return baseAt24Ah * (24.0 / max(10.0, capacityAh))
    }

    /// 11-point piecewise linear OCV curve at 0%, 10%, 20%, ..., 100% SOC.
    private static func voltageBreakpoints(nominalVoltage: Int, chemistry: BatteryChemistry) -> [Double] {
        switch chemistry {
        case .ternaryLithium:
            // Standard e-bike NCM series counts: 48V = 13S, 60V = 16S, 72V = 20S
            // Calibrated against real-vehicle 20S pack measurements (73.89V @ ~46% SOC).
            let cells: Double = nominalVoltage <= 52 ? 13.0 : (nominalVoltage <= 64 ? 16.0 : 20.0)
            let perCell: [Double] = [3.20, 3.48, 3.58, 3.63, 3.67, 3.72, 3.78, 3.86, 3.95, 4.06, 4.20]
            return perCell.map { $0 * cells }

        case .lfp:
            // Standard e-bike LiFePO4 series counts: 48V = 16S, 60V = 20S, 72V = 24S
            let cells: Double = nominalVoltage <= 52 ? 16.0 : (nominalVoltage <= 64 ? 20.0 : 24.0)
            let perCell: [Double] = [2.85, 3.12, 3.20, 3.23, 3.25, 3.27, 3.29, 3.31, 3.33, 3.36, 3.50]
            return perCell.map { $0 * cells }

        case .leadAcid:
            // Standard 12V VRLA blocks: 48V = 4 blocks, 60V = 5 blocks, 72V = 6 blocks
            let blocks: Double = nominalVoltage <= 52 ? 4.0 : (nominalVoltage <= 64 ? 5.0 : 6.0)
            let perBlock: [Double] = [10.50, 11.40, 11.75, 11.98, 12.16, 12.32, 12.48, 12.64, 12.80, 12.98, 13.20]
            return perBlock.map { $0 * blocks }
        }
    }
}
