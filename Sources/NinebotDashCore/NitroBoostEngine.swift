// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Trigger source mode for global Nitro Boost (`氮气加速`).
public enum NitroTriggerMode: String, CaseIterable, Codable, Sendable, Identifiable {
    /// Prefers genuine vehicle BLE `DIS 0x01:0x5E` (`rNos`) when supported; seamlessly falls back
    /// to cross-power algorithmic boost on non-NOS vehicles, external controllers, GPS+IMU, and Demo mode.
    case auto = "auto"
    /// Always uses the cross-power algorithmic boost engine regardless of factory `0x01:0x5E` state.
    case algorithmOnly = "algorithm"
    /// Only triggers when authenticated Ninebot BLE `DIS 0x01:0x5E` reports active NOS discharge.
    case factoryOnly = "factory"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .auto: return "自动（原厂优先 / 算法兜底）"
        case .algorithmOnly: return "算法模拟（全车型通用）"
        case .factoryOnly: return "仅原厂直读（0x5E）"
        }
    }

    public var shortLabel: String {
        switch self {
        case .auto: return "自动"
        case .algorithmOnly: return "算法"
        case .factoryOnly: return "原厂"
        }
    }

    public static func fromRaw(_ raw: String?) -> NitroTriggerMode {
        guard let key = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            return .auto
        }
        return NitroTriggerMode(rawValue: key) ?? .auto
    }
}

/// Throttle / acceleration sensitivity preset for algorithmic Nitro mode.
public enum NitroSensitivity: String, CaseIterable, Codable, Sendable, Identifiable {
    case conservative = "conservative"
    case standard = "standard"
    case aggressive = "aggressive"
    case realtime = "realtime"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .conservative: return "轻度（满把触发）"
        case .standard: return "标准"
        case .aggressive: return "激进（灵敏）"
        case .realtime: return "实时（只要加速即触发）"
        }
    }

    public var shortLabel: String {
        switch self {
        case .conservative: return "轻度"
        case .standard: return "标准"
        case .aggressive: return "激进"
        case .realtime: return "实时"
        }
    }

    public static func fromRaw(_ raw: String?) -> NitroSensitivity {
        guard let key = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            return .standard
        }
        return NitroSensitivity(rawValue: key) ?? .standard
    }
}

/// Visual color palette preset for Nitro strobe, shuttle warp streaks, and pure Nitro HUD.
public enum NitroColorPreset: String, CaseIterable, Codable, Sendable, Identifiable {
    case purple = "purple"
    case cyan = "cyan"
    case crimson = "crimson"
    case gold = "gold"
    case emerald = "emerald"
    case pink = "pink"
    case ice = "ice"
    case prism = "prism"

    public var id: String { rawValue }

    public var shortLabel: String {
        switch self {
        case .purple: return "幻影紫"
        case .cyan: return "液氮蓝"
        case .crimson: return "赤焰红"
        case .gold: return "流金焰"
        case .emerald: return "量子绿"
        case .pink: return "霓虹粉"
        case .ice: return "极光银"
        case .prism: return "幻彩光"
        }
    }

    public var displayName: String {
        switch self {
        case .purple: return "幻影紫（默认 · 经典 NOS 电浆紫）"
        case .cyan: return "液氮蓝（高纯 N₂O 极寒冰蓝）"
        case .crimson: return "赤焰红（双涡扇加力喷射尾焰）"
        case .gold: return "流金焰（黑金熔岩 24K 超频）"
        case .emerald: return "量子绿（赛博毒液高能反应堆）"
        case .pink: return "霓虹粉（午夜合成波粉青双色）"
        case .ice: return "极光银（星际跃迁氙气银白）"
        case .prism: return "幻彩光（全光谱 RGB 棱镜超频）"
        }
    }

    public var swatchRGB: (r: Double, g: Double, b: Double) {
        switch self {
        case .purple: return (176, 84, 255)
        case .cyan: return (34, 211, 255)
        case .crimson: return (255, 59, 92)
        case .gold: return (255, 190, 36)
        case .emerald: return (46, 242, 132)
        case .pink: return (255, 76, 188)
        case .ice: return (216, 238, 255)
        case .prism: return (232, 121, 249)
        }
    }

    public var isRainbow: Bool {
        self == .prism
    }

    public static func fromRaw(_ raw: String?) -> NitroColorPreset {
        guard let key = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            return .purple
        }
        return NitroColorPreset(rawValue: key) ?? .purple
    }
}

/// User-facing global configuration for Nitro Boost.
public struct NitroBoostConfig: Equatable, Codable, Sendable {
    public static let `default` = NitroBoostConfig()
    public static let minStrobeDelaySec: Double = 0.0
    public static let maxStrobeDelaySec: Double = 3.0
    public static let defaultStrobeDelaySec: Double = 2.0

    public var enabled: Bool
    public var mode: NitroTriggerMode
    public var sensitivity: NitroSensitivity
    /// When `true` (default), algorithmic Nitro uses an urban-tuned `0~100%` virtual NOS tank (~12.8s full cycle:
    /// pre-strobe + 0.72s warp + pure Nitro), sustains through top-speed throttle hold and brief (`1.6s`)
    /// lane-weaving lifts, pauses `3.0s` before recharging, and enforces a `10.0s` cooldown + `60%` unlock threshold.
    /// When `false`, algorithmic Nitro runs in unlimited mode (with a `3.0s` inter-burst gap, or `0s` in `.realtime`).
    public var algorithmCooldownEnabled: Bool
    public var colorPreset: NitroColorPreset
    /// Pre-entry left/right strobe hold duration (`0.0 ... 3.0` s). `0.0` enters Pure Nitro immediately on trigger.
    public var strobeDelaySec: Double

    public init(
        enabled: Bool = false,
        mode: NitroTriggerMode = .auto,
        sensitivity: NitroSensitivity = .standard,
        algorithmCooldownEnabled: Bool = true,
        colorPreset: NitroColorPreset = .purple,
        strobeDelaySec: Double = 2.0
    ) {
        self.enabled = enabled
        self.mode = mode
        self.sensitivity = sensitivity
        self.algorithmCooldownEnabled = algorithmCooldownEnabled
        self.colorPreset = colorPreset
        self.strobeDelaySec = min(max(strobeDelaySec, Self.minStrobeDelaySec), Self.maxStrobeDelaySec)
    }
}

/// Dual-path Nitro Boost detector & virtual tank state machine (exact twin of Kotlin `NitroBoostEngine`).
///
/// Supports:
/// 1. **Factory Native NOS (`DIS 0x01:0x5E`)**:
///    Applies the official `smoothed = 0.2 * newVal + 0.8 * old` (`smoothed < old && nosOpen`) decay detector
///    stepped strictly per fresh BLE `.nos` packet, guarded against standstill / regen / flat-tail stickiness.
/// 2. **Cross-Power Algorithmic NOS**:
///    Learns the active vehicle's real sustained power envelope above a voltage-aware floor (`48V` 650W,
///    `60V` 1200W, `72V+` 1800W, scaling automatically up to `20 kW+` modified controllers) or falls back
///    to longitudinal `G` + speed climb rate on pure GPS+IMU vehicles, with optional virtual tank cooldown.
public final class NitroBoostEngine {
    public static let unlockThresholdPercent: Double = 60.0
    public static let drainPercentPerSec: Double = 7.8
    public static let holdDropGraceLimitSec: Double = 1.60
    public static let rechargeDelaySec: Double = 3.0
    public static let postBurstCooldownSec: Double = 10.0
    public static let unlimitedRefractorySec: Double = 3.0
    public static let cruiseRechargePercentPerSec: Double = 3.2
    public static let regenRechargePercentPerSec: Double = 8.5

    // Factory path state
    private var sessionFactorySupported: Bool = false
    private var factorySmoothed: Double = -1.0
    private var lastRawFactoryPct: Int = -1
    private var lastProcessedFactoryUptime: TimeInterval = -1.0
    private var factoryFlatPollCount: Int = 0
    private var factoryAccelerating: Bool = false

    // Algorithmic path state
    private var virtualTankPercent: Double = 100.0
    private var algoCooldownLocked: Bool = false
    private var algoActive: Bool = false
    private var rechargeDelayRemainingSec: Double = 0.0
    private var reigniteCooldownRemainingSec: Double = 0.0
    private var triggerHoldSec: Double = 0.0
    private var holdDropGraceSec: Double = 0.0
    private var learnedPeakWatts: Double = 0.0
    private var fastPowerWatts: Double = 0.0
    private var hasPowerHistory: Bool = false
    private var smoothedSpeedKmh: Double = 0.0
    private var hasSpeedHistory: Bool = false
    private var smoothedAccelKmhPerSec: Double = 0.0

    // Link / mode transition tracking
    private var wasBleConnected: Bool = false
    private var wasSimulated: Bool = false

    public init() {}

    public func reset() {
        sessionFactorySupported = false
        factorySmoothed = -1.0
        lastRawFactoryPct = -1
        lastProcessedFactoryUptime = -1.0
        factoryFlatPollCount = 0
        factoryAccelerating = false

        virtualTankPercent = 100.0
        algoCooldownLocked = false
        algoActive = false
        rechargeDelayRemainingSec = 0.0
        reigniteCooldownRemainingSec = 0.0
        triggerHoldSec = 0.0
        holdDropGraceSec = 0.0
        learnedPeakWatts = 0.0
        fastPowerWatts = 0.0
        hasPowerHistory = false
        smoothedSpeedKmh = 0.0
        hasSpeedHistory = false
        smoothedAccelKmhPerSec = 0.0
        wasBleConnected = false
        wasSimulated = false
    }

    public func step(
        config: NitroBoostConfig,
        dt rawDt: TimeInterval,
        speedKmh: Double,
        vehiclePowerWatts: Double?,
        longitudinalG: Double,
        batteryNominalVoltage: Int?,
        batteryVoltageVolts: Double?,
        bleConnected: Bool,
        factoryNosPercent: Int?,
        factoryNosOpen: Bool?,
        factoryNosUpdatedUptime: TimeInterval?,
        isSimulated: Bool
    ) -> NitroReading {
        let simChanged = wasSimulated != isSimulated
        if wasBleConnected != bleConnected || simChanged {
            wasBleConnected = bleConnected
            wasSimulated = isSimulated
            resetFactoryState()
            if simChanged {
                hasSpeedHistory = false
                hasPowerHistory = false
            }
        }

        let colorKey = config.colorPreset.rawValue
        let strobeDelay = min(max(config.strobeDelaySec, NitroBoostConfig.minStrobeDelaySec), NitroBoostConfig.maxStrobeDelaySec)
        guard config.enabled else {
            factoryAccelerating = false
            algoActive = false
            triggerHoldSec = 0.0
            holdDropGraceSec = 0.0
            return NitroReading(colorId: colorKey, strobeDelaySec: strobeDelay)
        }

        let dt = min(max(rawDt, 0.001), 0.25)
        let speed = max(0.0, speedKmh)

        // Update two-stage smoothed speed climb rate (km/h/s) so 1 km/h BLE integer quantization steps
        // at 15-30 FPS never spike the derivative into false braking cutoffs.
        if hasSpeedHistory {
            let prevSmoothed = smoothedSpeedKmh
            let sAlpha = 1.0 - exp(-dt / 0.20)
            smoothedSpeedKmh += (speed - smoothedSpeedKmh) * sAlpha
            let rawAccel = min(max((smoothedSpeedKmh - prevSmoothed) / dt, -45.0), 45.0)
            let aAlpha = 1.0 - exp(-dt / 0.20)
            smoothedAccelKmhPerSec += (rawAccel - smoothedAccelKmhPerSec) * aAlpha
        } else {
            hasSpeedHistory = true
            smoothedSpeedKmh = speed
            smoothedAccelKmhPerSec = 0.0
        }

        // Detect whether the connected Ninebot vehicle genuinely supports factory `rNos` (`0x01:0x5E`).
        // Non-NOS vehicles either omit `0x5E` or return `[0x00, 0x00]` (`open=false, pct=0`).
        if !isSimulated && bleConnected,
           let pct = factoryNosPercent,
           let open = factoryNosOpen,
           (open || pct > 0) {
            sessionFactorySupported = true
        }

        let useFactory: Bool = !isSimulated && bleConnected && (
            config.mode == .factoryOnly || (config.mode == .auto && sessionFactorySupported)
        )

        if config.mode == .factoryOnly && !useFactory {
            resetFactoryState()
            return NitroReading(
                isEnabled: true,
                hasTank: false,
                isOpen: false,
                isActive: false,
                levelPercent: 0.0,
                intensity: 0.0,
                isFactorySource: true,
                colorId: colorKey,
                strobeDelaySec: strobeDelay
            )
        }

        if useFactory {
            // Keep algorithmic tank gently recharged in background in case mode switches mid-ride
            algoActive = false
            triggerHoldSec = 0.0
            holdDropGraceSec = 0.0
            reigniteCooldownRemainingSec = max(0.0, reigniteCooldownRemainingSec - dt)
            if config.algorithmCooldownEnabled {
                if rechargeDelayRemainingSec > 0.0 {
                    rechargeDelayRemainingSec = max(0.0, rechargeDelayRemainingSec - dt)
                } else {
                    virtualTankPercent = min(100.0, virtualTankPercent + Self.cruiseRechargePercentPerSec * dt)
                    if virtualTankPercent >= Self.unlockThresholdPercent {
                        algoCooldownLocked = false
                    }
                }
            } else {
                virtualTankPercent = 100.0
                algoCooldownLocked = false
                rechargeDelayRemainingSec = 0.0
            }
            var factoryOut = stepFactory(
                speed: speed,
                powerWatts: vehiclePowerWatts,
                nosPercent: factoryNosPercent,
                nosOpen: factoryNosOpen,
                nosUpdatedUptime: factoryNosUpdatedUptime
            )
            factoryOut.colorId = colorKey
            factoryOut.strobeDelaySec = strobeDelay
            return factoryOut
        }

        var algoOut = stepAlgorithm(
            config: config,
            dt: dt,
            speed: speed,
            powerWatts: vehiclePowerWatts,
            longitudinalG: longitudinalG,
            nominalVoltage: batteryNominalVoltage,
            voltageVolts: batteryVoltageVolts
        )
        algoOut.colorId = colorKey
        algoOut.strobeDelaySec = strobeDelay
        return algoOut
    }

    private func resetFactoryState() {
        sessionFactorySupported = false
        factorySmoothed = -1.0
        lastRawFactoryPct = -1
        lastProcessedFactoryUptime = -1.0
        factoryFlatPollCount = 0
        factoryAccelerating = false
    }

    // MARK: - Path 1: Factory Ninebot BLE `DIS 0x01:0x5E` (`0.2 * newVal + 0.8 * old`)

    private func stepFactory(
        speed: Double,
        powerWatts: Double?,
        nosPercent: Int?,
        nosOpen: Bool?,
        nosUpdatedUptime: TimeInterval?
    ) -> NitroReading {
        guard let pct = nosPercent, let open = nosOpen else {
            factoryAccelerating = false
            return NitroReading(
                isEnabled: true,
                hasTank: sessionFactorySupported,
                isOpen: false,
                isActive: false,
                levelPercent: 0.0,
                intensity: 0.0,
                isFactorySource: true
            )
        }

        let clampedPct = min(max(pct, 0), 100)
        let level = Double(clampedPct)

        // Immediate frame-rate safety cutoff when NOS is disabled, empty, parked, or regen-braking
        if !open || clampedPct <= 0 || speed < 2.0 || (powerWatts ?? 0.0) < -35.0 {
            factoryAccelerating = false
            if clampedPct <= 0 {
                factorySmoothed = -1.0
                lastRawFactoryPct = 0
            } else if factorySmoothed > level {
                factorySmoothed = level
            }
            factoryFlatPollCount = 0
            if let up = nosUpdatedUptime {
                lastProcessedFactoryUptime = up
            }
            return NitroReading(
                isEnabled: true,
                hasTank: true,
                isOpen: open,
                isActive: false,
                levelPercent: level,
                intensity: 0.0,
                isFactorySource: true
            )
        }

        // Step the official 0.2 / 0.8 EMA strictly once per fresh BLE `.nos` packet
        let isNewPacket: Bool
        if let up = nosUpdatedUptime {
            isNewPacket = abs(up - lastProcessedFactoryUptime) > 1e-6
            if isNewPacket {
                lastProcessedFactoryUptime = up
            }
        } else {
            isNewPacket = (clampedPct != lastRawFactoryPct)
        }

        if isNewPacket {
            if factorySmoothed < 0.0 {
                // Seed initial sample directly to prevent cold-start jump false negatives
                factorySmoothed = level
                factoryAccelerating = false
                factoryFlatPollCount = 0
            } else if clampedPct > lastRawFactoryPct && lastRawFactoryPct >= 0 {
                // Tank is actively recharging -> immediately exit boost and align EMA
                factorySmoothed = 0.2 * level + 0.8 * factorySmoothed
                factoryAccelerating = false
                factoryFlatPollCount = 0
            } else {
                if clampedPct == lastRawFactoryPct {
                    factoryFlatPollCount += 1
                } else {
                    factoryFlatPollCount = 0
                }
                let old = factorySmoothed
                let smoothed = 0.2 * level + 0.8 * old
                factorySmoothed = smoothed

                if factoryFlatPollCount >= 2 {
                    // Tank stopped draining for >= 2 consecutive BLE polls (~0.85s) -> prevent asymptotic tail
                    factoryAccelerating = false
                    factorySmoothed = level
                } else {
                    factoryAccelerating = (old - smoothed) >= 0.05 && open
                }
            }
            lastRawFactoryPct = clampedPct
        }

        return NitroReading(
            isEnabled: true,
            hasTank: true,
            isOpen: open,
            isActive: factoryAccelerating,
            levelPercent: level,
            intensity: factoryAccelerating ? 1.0 : 0.0,
            isFactorySource: true
        )
    }

    private func exitAlgoBurst(depleted: Bool, cooldownEnabled: Bool, isRealtime: Bool) {
        algoActive = false
        triggerHoldSec = 0.0
        holdDropGraceSec = 0.0
        if cooldownEnabled {
            let locked = depleted || virtualTankPercent < Self.unlockThresholdPercent
            if isRealtime && !locked {
                rechargeDelayRemainingSec = 0.5
                reigniteCooldownRemainingSec = 0.35
            } else {
                rechargeDelayRemainingSec = Self.rechargeDelaySec
                reigniteCooldownRemainingSec = Self.postBurstCooldownSec
            }
            if locked {
                algoCooldownLocked = true
            }
        } else {
            rechargeDelayRemainingSec = 0.0
            reigniteCooldownRemainingSec = isRealtime ? 0.0 : Self.unlimitedRefractorySec
            algoCooldownLocked = false
        }
    }

    // MARK: - Path 2: Cross-Power Vehicle Adaptive Algorithmic Boost

    private func stepAlgorithm(
        config: NitroBoostConfig,
        dt: Double,
        speed: Double,
        powerWatts: Double?,
        longitudinalG: Double,
        nominalVoltage: Int?,
        voltageVolts: Double?
    ) -> NitroReading {
        let voltageFloor = Self.inferReferencePowerFloor(
            nominalVoltage: nominalVoltage,
            voltageVolts: voltageVolts
        )

        var dPowerDt = 0.0
        if let w = powerWatts {
            if hasPowerHistory {
                let prevFast = fastPowerWatts
                let pAlpha = 1.0 - exp(-dt / 0.10)
                fastPowerWatts += (w - fastPowerWatts) * pAlpha
                dPowerDt = (fastPowerWatts - prevFast) / dt
            } else {
                hasPowerHistory = true
                fastPowerWatts = w
            }

            let basePeak = max(learnedPeakWatts, voltageFloor)
            if fastPowerWatts > basePeak {
                let upAlpha = 1.0 - exp(-dt / 0.22)
                learnedPeakWatts = basePeak + (fastPowerWatts - basePeak) * upAlpha
            } else {
                // Slow envelope decay (~1.5%/min) so city red lights never erode the learned peak power.
                learnedPeakWatts = max(voltageFloor, basePeak * (1.0 - 0.00025 * dt))
            }
        } else {
            hasPowerHistory = false
        }

        let effectiveRefPower = max(voltageFloor, learnedPeakWatts)

        let isRealtime = (config.sensitivity == .realtime)
        let entryPowerRatio: Double
        let holdPowerRatio: Double
        let entryMinAccelForPower: Double
        let entryG: Double
        let entryAccel: Double
        let debounceSec: Double
        switch config.sensitivity {
        case .realtime:
            entryPowerRatio = 0.0
            holdPowerRatio = 0.0
            entryMinAccelForPower = 0.65
            entryG = 0.06
            entryAccel = 0.90
            debounceSec = 0.0
        case .aggressive:
            entryPowerRatio = 0.74
            holdPowerRatio = 0.45
            entryMinAccelForPower = 2.4
            entryG = 0.16
            entryAccel = 4.5
            debounceSec = 0.50
        case .standard:
            entryPowerRatio = 0.82
            holdPowerRatio = 0.50
            entryMinAccelForPower = 3.2
            entryG = 0.20
            entryAccel = 5.5
            debounceSec = 0.70
        case .conservative:
            entryPowerRatio = 0.88
            holdPowerRatio = 0.56
            entryMinAccelForPower = 4.2
            entryG = 0.25
            entryAccel = 6.8
            debounceSec = 0.90
        }

        // Power-aware braking & regen detection: immediate cutoff on real braking/regen or stopping,
        // while coasting/feathering throttle stays non-braking so urban riders get the 1.6s pump-throttle grace.
        let minActiveSpeed = isRealtime ? 3.0 : 6.0
        let brakingOrStopped: Bool
        let isRegen: Bool
        if let watts = powerWatts {
            isRegen = watts < -40.0
            brakingOrStopped = speed < minActiveSpeed
                || watts < -35.0
                || (watts < 120.0 && longitudinalG < -0.18)
                || (watts < 120.0 && smoothedAccelKmhPerSec < -4.5)
                || smoothedAccelKmhPerSec < -7.0
        } else {
            isRegen = longitudinalG < -0.12
            brakingOrStopped = speed < minActiveSpeed
                || smoothedAccelKmhPerSec < -4.2
                || longitudinalG < -0.18
        }

        let rawTrigger: Bool
        let rawHold: Bool
        let rawIntensity: Double

        if isRealtime {
            if let watts = powerWatts {
                let ratio = watts / max(300.0, effectiveRefPower)
                rawTrigger = !brakingOrStopped
                    && speed >= 3.0
                    && watts > 60.0
                    && (smoothedAccelKmhPerSec >= entryMinAccelForPower
                        || (dPowerDt >= 120.0 && watts >= 120.0)
                        || (longitudinalG >= 0.05 && watts >= 120.0))
                rawHold = !brakingOrStopped
                    && speed >= 3.0
                    && watts > 60.0
                    && (smoothedAccelKmhPerSec >= 0.55 || dPowerDt >= 80.0 || longitudinalG >= 0.04)
                rawIntensity = min(1.0, max(0.80, 0.80 + min(1.0, max(0.0, ratio)) * 0.20))
            } else {
                rawTrigger = !brakingOrStopped
                    && speed >= 4.0
                    && (smoothedAccelKmhPerSec >= entryAccel
                        || (longitudinalG >= 0.07 && smoothedAccelKmhPerSec >= 0.30))
                rawHold = !brakingOrStopped
                    && speed >= 3.5
                    && (smoothedAccelKmhPerSec >= 0.55 || longitudinalG >= 0.05)
                rawIntensity = min(1.0, max(0.80, 0.80 + min(1.0, max(0.0, longitudinalG) / 0.25) * 0.20))
            }
        } else if let watts = powerWatts {
            let ratio = watts / max(300.0, effectiveRefPower)
            // Sustained hard pull commitment filters out short 0.2-0.5s urban traffic throttle blips.
            let highOutputTrigger = speed >= 12.0
                && ratio >= entryPowerRatio
                && smoothedAccelKmhPerSec >= entryMinAccelForPower
            let punchTrigger = speed >= 10.0
                && ratio >= max(0.88, entryPowerRatio)
                && dPowerDt >= 0.65 * effectiveRefPower
                && smoothedAccelKmhPerSec >= max(4.8, entryMinAccelForPower + 1.6)
            rawTrigger = !brakingOrStopped && watts > 100.0 && (highOutputTrigger || punchTrigger)
            // Once ignited in tank-bounded mode, keep active through top-speed steady throttle cruise so Pure Nitro
            // can run its full ~10s duration; brief throttle lifts (< 1.6s) are bridged by `holdDropGraceLimitSec`.
            let holdMinWatts = config.algorithmCooldownEnabled
                ? min(180.0, max(100.0, effectiveRefPower * 0.15))
                : max(100.0, effectiveRefPower * holdPowerRatio)
            rawHold = !brakingOrStopped
                && speed >= 10.0
                && watts >= holdMinWatts
                && smoothedAccelKmhPerSec >= -1.5
            let norm = max(0.0, (ratio - holdPowerRatio) / max(0.20, 1.0 - holdPowerRatio))
            rawIntensity = min(1.0, max(0.78, 0.78 + norm * 0.22))
        } else {
            rawTrigger = !brakingOrStopped
                && speed >= 14.0
                && (smoothedAccelKmhPerSec >= entryAccel
                    || (longitudinalG >= entryG && smoothedAccelKmhPerSec >= entryAccel * 0.60))
            if config.algorithmCooldownEnabled {
                rawHold = !brakingOrStopped
                    && speed >= 12.0
                    && smoothedAccelKmhPerSec >= -1.2
            } else {
                rawHold = !brakingOrStopped
                    && speed >= 9.0
                    && (smoothedAccelKmhPerSec >= max(1.2, entryAccel * 0.25)
                        || (longitudinalG >= max(0.07, entryG * 0.40) && smoothedAccelKmhPerSec >= 0.4))
            }
            rawIntensity = min(1.0, max(0.78, longitudinalG / max(0.20, entryG * 1.6)))
        }

        let graceLimitSec = isRealtime ? 0.25 : Self.holdDropGraceLimitSec

        if config.algorithmCooldownEnabled {
            if !algoActive {
                reigniteCooldownRemainingSec = max(0.0, reigniteCooldownRemainingSec - dt)
                if algoCooldownLocked && virtualTankPercent >= Self.unlockThresholdPercent {
                    algoCooldownLocked = false
                }
                let canIgnite = !algoCooldownLocked
                    && virtualTankPercent >= Self.unlockThresholdPercent
                    && reigniteCooldownRemainingSec <= 0.0

                if canIgnite && rawTrigger {
                    triggerHoldSec += dt
                    if triggerHoldSec >= debounceSec {
                        algoActive = true
                        holdDropGraceSec = 0.0
                        rechargeDelayRemainingSec = 0.0
                    }
                } else {
                    triggerHoldSec = max(0.0, triggerHoldSec - dt * 1.8)
                }

                if !algoActive {
                    // Wait out the post-burst cooling pause before beginning to recharge the tank.
                    if rechargeDelayRemainingSec > 0.0 {
                        rechargeDelayRemainingSec = max(0.0, rechargeDelayRemainingSec - dt)
                    } else {
                        let rate = isRegen ? Self.regenRechargePercentPerSec : Self.cruiseRechargePercentPerSec
                        virtualTankPercent = min(100.0, virtualTankPercent + rate * dt)
                        if algoCooldownLocked && virtualTankPercent >= Self.unlockThresholdPercent {
                            algoCooldownLocked = false
                        }
                    }
                }
            } else {
                virtualTankPercent = max(0.0, virtualTankPercent - Self.drainPercentPerSec * dt)
                if virtualTankPercent <= 0.01 {
                    virtualTankPercent = 0.0
                    exitAlgoBurst(depleted: true, cooldownEnabled: true, isRealtime: isRealtime)
                } else if brakingOrStopped {
                    exitAlgoBurst(depleted: false, cooldownEnabled: true, isRealtime: isRealtime)
                } else if !rawHold {
                    holdDropGraceSec += dt
                    if holdDropGraceSec >= graceLimitSec {
                        exitAlgoBurst(depleted: false, cooldownEnabled: true, isRealtime: isRealtime)
                    }
                } else {
                    holdDropGraceSec = max(0.0, holdDropGraceSec - dt * 3.0)
                }
            }

            let isReadyOrOpen = algoActive || (
                !algoCooldownLocked
                    && reigniteCooldownRemainingSec <= 0.0
                    && virtualTankPercent >= Self.unlockThresholdPercent
            )
            return NitroReading(
                isEnabled: true,
                hasTank: true,
                isOpen: isReadyOrOpen,
                isActive: algoActive,
                levelPercent: virtualTankPercent,
                intensity: algoActive ? rawIntensity : 0.0,
                isFactorySource: false
            )
        } else {
            // Unlimited mode (still bridges 1.6s urban throttle feathering and keeps a 3.0s inter-burst gap, or 0s in realtime)
            algoCooldownLocked = false
            rechargeDelayRemainingSec = 0.0
            virtualTankPercent = 100.0

            if !algoActive {
                reigniteCooldownRemainingSec = max(0.0, reigniteCooldownRemainingSec - dt)
                if reigniteCooldownRemainingSec <= 0.0 && rawTrigger {
                    triggerHoldSec += dt
                    if triggerHoldSec >= debounceSec {
                        algoActive = true
                        holdDropGraceSec = 0.0
                    }
                } else {
                    triggerHoldSec = max(0.0, triggerHoldSec - dt * 1.8)
                }
            } else if brakingOrStopped {
                exitAlgoBurst(depleted: false, cooldownEnabled: false, isRealtime: isRealtime)
            } else if !rawHold {
                holdDropGraceSec += dt
                if holdDropGraceSec >= graceLimitSec {
                    exitAlgoBurst(depleted: false, cooldownEnabled: false, isRealtime: isRealtime)
                }
            } else {
                holdDropGraceSec = max(0.0, holdDropGraceSec - dt * 3.0)
            }

            return NitroReading(
                isEnabled: true,
                hasTank: true,
                isOpen: true,
                isActive: algoActive,
                levelPercent: 100.0,
                intensity: algoActive ? rawIntensity : 0.0,
                isFactorySource: false
            )
        }
    }

    /// Infers a sensible cold-start full-throttle reference power floor from pack voltage so:
    /// - 48V commuter e-bikes (~600–900 W peak) trigger effortlessly on full throttle (`650 W` floor),
    /// - 60V / 72V+ e-motorcycles (`1200 W` / `1800 W` floor) never false-trigger on gentle 600 W garage rollouts,
    /// - Higher-power vehicles (`3 kW – 20 kW+`) automatically scale `learnedPeakWatts` upward on the first real pull.
    public static func inferReferencePowerFloor(nominalVoltage: Int?, voltageVolts: Double?) -> Double {
        if let nom = nominalVoltage, nom > 0 {
            if nom <= 48 { return 650.0 }
            if nom <= 64 { return 1200.0 }
            return 1800.0
        }
        if let v = voltageVolts, v >= 20.0 {
            if v <= 57.5 { return 650.0 }
            if v <= 69.5 { return 1200.0 }
            return 1800.0
        }
        return 800.0
    }
}
