// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.telemetry

import java.util.Locale
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min

/** Trigger source mode for global Nitro Boost (`氮气加速`). */
enum class NitroTriggerMode(val rawValue: String, val displayName: String, val shortLabel: String) {
    AUTO("auto", "自动（原厂优先 / 算法兜底）", "自动"),
    ALGORITHM_ONLY("algorithm", "算法模拟（全车型通用）", "算法"),
    FACTORY_ONLY("factory", "仅原厂直读（0x5E）", "原厂");

    companion object {
        fun fromRaw(raw: String?): NitroTriggerMode {
            val key = raw?.trim()?.lowercase(Locale.US) ?: return AUTO
            return entries.firstOrNull { it.rawValue == key } ?: AUTO
        }
    }
}

/** Throttle / acceleration sensitivity preset for algorithmic Nitro mode. */
enum class NitroSensitivity(val rawValue: String, val displayName: String, val shortLabel: String) {
    CONSERVATIVE("conservative", "轻度（满把触发）", "轻度"),
    STANDARD("standard", "标准", "标准"),
    AGGRESSIVE("aggressive", "激进（灵敏）", "激进"),
    REALTIME("realtime", "实时（只要加速即触发）", "实时");

    companion object {
        fun fromRaw(raw: String?): NitroSensitivity {
            val key = raw?.trim()?.lowercase(Locale.US) ?: return STANDARD
            return entries.firstOrNull { it.rawValue == key } ?: STANDARD
        }
    }
}

/** Visual color palette preset for Nitro strobe, shuttle warp streaks, and pure Nitro HUD. */
enum class NitroColorPreset(
    val rawValue: String,
    val shortLabel: String,
    val displayName: String,
    val swatchArgb: Long,
    val isRainbow: Boolean = false
) {
    PURPLE("purple", "幻影紫", "幻影紫（默认 · 经典 NOS 电浆紫）", 0xFFB054FFL),
    CYAN("cyan", "液氮蓝", "液氮蓝（高纯 N₂O 极寒冰蓝）", 0xFF22D3FFL),
    CRIMSON("crimson", "赤焰红", "赤焰红（双涡扇加力喷射尾焰）", 0xFFFF3B5CL),
    GOLD("gold", "流金焰", "流金焰（黑金熔岩 24K 超频）", 0xFFFFBE24L),
    EMERALD("emerald", "量子绿", "量子绿（赛博毒液高能反应堆）", 0xFF2EF284L),
    PINK("pink", "霓虹粉", "霓虹粉（午夜合成波粉青双色）", 0xFFFF4CBCL),
    ICE("ice", "极光银", "极光银（星际跃迁氙气银白）", 0xFFD8EEFFL),
    PRISM("prism", "幻彩光", "幻彩光（全光谱 RGB 棱镜超频）", 0xFFE879F9L, isRainbow = true);

    companion object {
        fun fromRaw(raw: String?): NitroColorPreset {
            val key = raw?.trim()?.lowercase(Locale.US) ?: return PURPLE
            return entries.firstOrNull { it.rawValue == key } ?: PURPLE
        }
    }
}

/** User-facing global configuration for Nitro Boost. */
data class NitroBoostConfig(
    val enabled: Boolean = false,
    val mode: NitroTriggerMode = NitroTriggerMode.AUTO,
    val sensitivity: NitroSensitivity = NitroSensitivity.STANDARD,
    val algorithmCooldownEnabled: Boolean = true,
    val colorPreset: NitroColorPreset = NitroColorPreset.PURPLE,
    val strobeDelaySec: Double = DEFAULT_STROBE_DELAY_SEC
) {
    companion object {
        const val MIN_STROBE_DELAY_SEC = 0.0
        const val MAX_STROBE_DELAY_SEC = 3.0
        const val DEFAULT_STROBE_DELAY_SEC = 2.0
        val DEFAULT = NitroBoostConfig()
    }
}

/**
 * Dual-path Nitro Boost detector & virtual tank state machine (exact twin of Swift `NitroBoostEngine`).
 */
class NitroBoostEngine {
    companion object {
        const val UNLOCK_THRESHOLD_PERCENT = 60.0
        const val DRAIN_PERCENT_PER_SEC = 7.8
        const val HOLD_DROP_GRACE_LIMIT_SEC = 1.60
        const val RECHARGE_DELAY_SEC = 3.0
        const val POST_BURST_COOLDOWN_SEC = 10.0
        const val UNLIMITED_REFRACTORY_SEC = 3.0
        const val CRUISE_RECHARGE_PERCENT_PER_SEC = 3.2
        const val REGEN_RECHARGE_PERCENT_PER_SEC = 8.5

        fun inferReferencePowerFloor(nominalVoltage: Int?, voltageVolts: Double?): Double {
            if (nominalVoltage != null && nominalVoltage > 0) {
                if (nominalVoltage <= 48) return 650.0
                if (nominalVoltage <= 64) return 1200.0
                return 1800.0
            }
            if (voltageVolts != null && voltageVolts >= 20.0) {
                if (voltageVolts <= 57.5) return 650.0
                if (voltageVolts <= 69.5) return 1200.0
                return 1800.0
            }
            return 800.0
        }
    }

    // Factory path state
    private var sessionFactorySupported = false
    private var factorySmoothed = -1.0
    private var lastRawFactoryPct = -1
    private var lastProcessedFactoryUptime = -1.0
    private var factoryFlatPollCount = 0
    private var factoryAccelerating = false

    // Algorithmic path state
    private var virtualTankPercent = 100.0
    private var algoCooldownLocked = false
    private var algoActive = false
    private var rechargeDelayRemainingSec = 0.0
    private var reigniteCooldownRemainingSec = 0.0
    private var triggerHoldSec = 0.0
    private var holdDropGraceSec = 0.0
    private var learnedPeakWatts = 0.0
    private var fastPowerWatts = 0.0
    private var hasPowerHistory = false
    private var smoothedSpeedKmh = 0.0
    private var hasSpeedHistory = false
    private var smoothedAccelKmhPerSec = 0.0

    private var wasBleConnected = false
    private var wasSimulated = false

    fun reset() {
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

    fun step(
        config: NitroBoostConfig,
        dt: Double,
        speedKmh: Double,
        vehiclePowerWatts: Double?,
        longitudinalG: Double,
        batteryNominalVoltage: Int?,
        batteryVoltageVolts: Double?,
        bleConnected: Boolean,
        factoryNosPercent: Int?,
        factoryNosOpen: Boolean?,
        factoryNosUpdatedUptime: Double?,
        isSimulated: Boolean
    ): NitroReading {
        val simChanged = wasSimulated != isSimulated
        if (wasBleConnected != bleConnected || simChanged) {
            wasBleConnected = bleConnected
            wasSimulated = isSimulated
            resetFactoryState()
            if (simChanged) {
                hasSpeedHistory = false
                hasPowerHistory = false
            }
        }

        val colorKey = config.colorPreset.rawValue
        val strobeDelay = config.strobeDelaySec.coerceIn(
            NitroBoostConfig.MIN_STROBE_DELAY_SEC,
            NitroBoostConfig.MAX_STROBE_DELAY_SEC
        )
        if (!config.enabled) {
            factoryAccelerating = false
            algoActive = false
            triggerHoldSec = 0.0
            holdDropGraceSec = 0.0
            return NitroReading(colorId = colorKey, strobeDelaySec = strobeDelay)
        }

        val clampedDt = min(max(dt, 0.001), 0.25)
        val speed = max(0.0, speedKmh)

        if (hasSpeedHistory) {
            val prevSmoothed = smoothedSpeedKmh
            val sAlpha = 1.0 - exp(-clampedDt / 0.20)
            smoothedSpeedKmh += (speed - smoothedSpeedKmh) * sAlpha
            val rawAccel = min(max((smoothedSpeedKmh - prevSmoothed) / clampedDt, -45.0), 45.0)
            val aAlpha = 1.0 - exp(-clampedDt / 0.20)
            smoothedAccelKmhPerSec += (rawAccel - smoothedAccelKmhPerSec) * aAlpha
        } else {
            hasSpeedHistory = true
            smoothedSpeedKmh = speed
            smoothedAccelKmhPerSec = 0.0
        }

        if (!isSimulated && bleConnected && factoryNosPercent != null && factoryNosOpen != null) {
            if (factoryNosOpen || factoryNosPercent > 0) {
                sessionFactorySupported = true
            }
        }

        val useFactory = !isSimulated && bleConnected && (
            config.mode == NitroTriggerMode.FACTORY_ONLY ||
                (config.mode == NitroTriggerMode.AUTO && sessionFactorySupported)
            )

        if (config.mode == NitroTriggerMode.FACTORY_ONLY && !useFactory) {
            resetFactoryState()
            return NitroReading(
                isEnabled = true,
                hasTank = false,
                isOpen = false,
                isActive = false,
                levelPercent = 0.0,
                intensity = 0.0,
                isFactorySource = true,
                colorId = colorKey,
                strobeDelaySec = strobeDelay
            )
        }

        if (useFactory) {
            algoActive = false
            triggerHoldSec = 0.0
            holdDropGraceSec = 0.0
            reigniteCooldownRemainingSec = max(0.0, reigniteCooldownRemainingSec - clampedDt)
            if (config.algorithmCooldownEnabled) {
                if (rechargeDelayRemainingSec > 0.0) {
                    rechargeDelayRemainingSec = max(0.0, rechargeDelayRemainingSec - clampedDt)
                } else {
                    virtualTankPercent = min(100.0, virtualTankPercent + CRUISE_RECHARGE_PERCENT_PER_SEC * clampedDt)
                    if (virtualTankPercent >= UNLOCK_THRESHOLD_PERCENT) {
                        algoCooldownLocked = false
                    }
                }
            } else {
                virtualTankPercent = 100.0
                algoCooldownLocked = false
                rechargeDelayRemainingSec = 0.0
            }
            return stepFactory(
                speed = speed,
                powerWatts = vehiclePowerWatts,
                nosPercent = factoryNosPercent,
                nosOpen = factoryNosOpen,
                nosUpdatedUptime = factoryNosUpdatedUptime
            ).copy(colorId = colorKey, strobeDelaySec = strobeDelay)
        }

        return stepAlgorithm(
            config = config,
            dt = clampedDt,
            speed = speed,
            powerWatts = vehiclePowerWatts,
            longitudinalG = longitudinalG,
            nominalVoltage = batteryNominalVoltage,
            voltageVolts = batteryVoltageVolts
        ).copy(colorId = colorKey, strobeDelaySec = strobeDelay)
    }

    private fun resetFactoryState() {
        sessionFactorySupported = false
        factorySmoothed = -1.0
        lastRawFactoryPct = -1
        lastProcessedFactoryUptime = -1.0
        factoryFlatPollCount = 0
        factoryAccelerating = false
    }

    private fun stepFactory(
        speed: Double,
        powerWatts: Double?,
        nosPercent: Int?,
        nosOpen: Boolean?,
        nosUpdatedUptime: Double?
    ): NitroReading {
        if (nosPercent == null || nosOpen == null) {
            factoryAccelerating = false
            return NitroReading(
                isEnabled = true,
                hasTank = sessionFactorySupported,
                isOpen = false,
                isActive = false,
                levelPercent = 0.0,
                intensity = 0.0,
                isFactorySource = true
            )
        }

        val clampedPct = nosPercent.coerceIn(0, 100)
        val level = clampedPct.toDouble()

        if (!nosOpen || clampedPct <= 0 || speed < 2.0 || (powerWatts ?: 0.0) < -35.0) {
            factoryAccelerating = false
            if (clampedPct <= 0) {
                factorySmoothed = -1.0
                lastRawFactoryPct = 0
            } else if (factorySmoothed > level) {
                factorySmoothed = level
            }
            factoryFlatPollCount = 0
            if (nosUpdatedUptime != null) {
                lastProcessedFactoryUptime = nosUpdatedUptime
            }
            return NitroReading(
                isEnabled = true,
                hasTank = true,
                isOpen = nosOpen,
                isActive = false,
                levelPercent = level,
                intensity = 0.0,
                isFactorySource = true
            )
        }

        val isNewPacket = if (nosUpdatedUptime != null) {
            val fresh = abs(nosUpdatedUptime - lastProcessedFactoryUptime) > 1e-6
            if (fresh) lastProcessedFactoryUptime = nosUpdatedUptime
            fresh
        } else {
            clampedPct != lastRawFactoryPct
        }

        if (isNewPacket) {
            if (factorySmoothed < 0.0) {
                factorySmoothed = level
                factoryAccelerating = false
                factoryFlatPollCount = 0
            } else if (clampedPct > lastRawFactoryPct && lastRawFactoryPct >= 0) {
                factorySmoothed = 0.2 * level + 0.8 * factorySmoothed
                factoryAccelerating = false
                factoryFlatPollCount = 0
            } else {
                if (clampedPct == lastRawFactoryPct) {
                    factoryFlatPollCount += 1
                } else {
                    factoryFlatPollCount = 0
                }
                val old = factorySmoothed
                val smoothed = 0.2 * level + 0.8 * old
                factorySmoothed = smoothed
                if (factoryFlatPollCount >= 2) {
                    factoryAccelerating = false
                    factorySmoothed = level
                } else {
                    factoryAccelerating = (old - smoothed) >= 0.05 && nosOpen
                }
            }
            lastRawFactoryPct = clampedPct
        }

        return NitroReading(
            isEnabled = true,
            hasTank = true,
            isOpen = nosOpen,
            isActive = factoryAccelerating,
            levelPercent = level,
            intensity = if (factoryAccelerating) 1.0 else 0.0,
            isFactorySource = true
        )
    }

    private fun exitAlgoBurst(depleted: Boolean, cooldownEnabled: Boolean, isRealtime: Boolean) {
        algoActive = false
        triggerHoldSec = 0.0
        holdDropGraceSec = 0.0
        if (cooldownEnabled) {
            val locked = depleted || virtualTankPercent < UNLOCK_THRESHOLD_PERCENT
            if (isRealtime && !locked) {
                rechargeDelayRemainingSec = 0.5
                reigniteCooldownRemainingSec = 0.35
            } else {
                rechargeDelayRemainingSec = RECHARGE_DELAY_SEC
                reigniteCooldownRemainingSec = POST_BURST_COOLDOWN_SEC
            }
            if (locked) {
                algoCooldownLocked = true
            }
        } else {
            rechargeDelayRemainingSec = 0.0
            reigniteCooldownRemainingSec = if (isRealtime) 0.0 else UNLIMITED_REFRACTORY_SEC
            algoCooldownLocked = false
        }
    }

    private fun stepAlgorithm(
        config: NitroBoostConfig,
        dt: Double,
        speed: Double,
        powerWatts: Double?,
        longitudinalG: Double,
        nominalVoltage: Int?,
        voltageVolts: Double?
    ): NitroReading {
        val voltageFloor = inferReferencePowerFloor(nominalVoltage, voltageVolts)

        var dPowerDt = 0.0
        if (powerWatts != null) {
            if (hasPowerHistory) {
                val prevFast = fastPowerWatts
                val pAlpha = 1.0 - exp(-dt / 0.10)
                fastPowerWatts += (powerWatts - fastPowerWatts) * pAlpha
                dPowerDt = (fastPowerWatts - prevFast) / dt
            } else {
                hasPowerHistory = true
                fastPowerWatts = powerWatts
            }

            val basePeak = max(learnedPeakWatts, voltageFloor)
            learnedPeakWatts = if (fastPowerWatts > basePeak) {
                val upAlpha = 1.0 - exp(-dt / 0.22)
                basePeak + (fastPowerWatts - basePeak) * upAlpha
            } else {
                max(voltageFloor, basePeak * (1.0 - 0.00025 * dt))
            }
        } else {
            hasPowerHistory = false
        }

        val effectiveRefPower = max(voltageFloor, learnedPeakWatts)

        val isRealtime = (config.sensitivity == NitroSensitivity.REALTIME)
        val entryPowerRatio: Double
        val holdPowerRatio: Double
        val entryMinAccelForPower: Double
        val entryG: Double
        val entryAccel: Double
        val debounceSec: Double
        when (config.sensitivity) {
            NitroSensitivity.REALTIME -> {
                entryPowerRatio = 0.0
                holdPowerRatio = 0.0
                entryMinAccelForPower = 0.65
                entryG = 0.06
                entryAccel = 0.90
                debounceSec = 0.0
            }
            NitroSensitivity.AGGRESSIVE -> {
                entryPowerRatio = 0.74
                holdPowerRatio = 0.45
                entryMinAccelForPower = 2.4
                entryG = 0.16
                entryAccel = 4.5
                debounceSec = 0.50
            }
            NitroSensitivity.STANDARD -> {
                entryPowerRatio = 0.82
                holdPowerRatio = 0.50
                entryMinAccelForPower = 3.2
                entryG = 0.20
                entryAccel = 5.5
                debounceSec = 0.70
            }
            NitroSensitivity.CONSERVATIVE -> {
                entryPowerRatio = 0.88
                holdPowerRatio = 0.56
                entryMinAccelForPower = 4.2
                entryG = 0.25
                entryAccel = 6.8
                debounceSec = 0.90
            }
        }

        val minActiveSpeed = if (isRealtime) 3.0 else 6.0
        val brakingOrStopped: Boolean
        val isRegen: Boolean
        if (powerWatts != null) {
            isRegen = powerWatts < -40.0
            brakingOrStopped = speed < minActiveSpeed ||
                powerWatts < -35.0 ||
                (powerWatts < 120.0 && longitudinalG < -0.18) ||
                (powerWatts < 120.0 && smoothedAccelKmhPerSec < -4.5) ||
                smoothedAccelKmhPerSec < -7.0
        } else {
            isRegen = longitudinalG < -0.12
            brakingOrStopped = speed < minActiveSpeed ||
                smoothedAccelKmhPerSec < -4.2 ||
                longitudinalG < -0.18
        }

        val rawTrigger: Boolean
        val rawHold: Boolean
        val rawIntensity: Double

        if (isRealtime) {
            if (powerWatts != null) {
                val ratio = powerWatts / max(300.0, effectiveRefPower)
                rawTrigger = !brakingOrStopped &&
                    speed >= 3.0 &&
                    powerWatts > 60.0 &&
                    (smoothedAccelKmhPerSec >= entryMinAccelForPower ||
                        (dPowerDt >= 120.0 && powerWatts >= 120.0) ||
                        (longitudinalG >= 0.05 && powerWatts >= 120.0))
                rawHold = !brakingOrStopped &&
                    speed >= 3.0 &&
                    powerWatts > 60.0 &&
                    (smoothedAccelKmhPerSec >= 0.55 || dPowerDt >= 80.0 || longitudinalG >= 0.04)
                rawIntensity = min(1.0, max(0.80, 0.80 + min(1.0, max(0.0, ratio)) * 0.20))
            } else {
                rawTrigger = !brakingOrStopped &&
                    speed >= 4.0 &&
                    (smoothedAccelKmhPerSec >= entryAccel ||
                        (longitudinalG >= 0.07 && smoothedAccelKmhPerSec >= 0.30))
                rawHold = !brakingOrStopped &&
                    speed >= 3.5 &&
                    (smoothedAccelKmhPerSec >= 0.55 || longitudinalG >= 0.05)
                rawIntensity = min(1.0, max(0.80, 0.80 + min(1.0, max(0.0, longitudinalG) / 0.25) * 0.20))
            }
        } else if (powerWatts != null) {
            val ratio = powerWatts / max(300.0, effectiveRefPower)
            val highOutputTrigger = speed >= 12.0 &&
                ratio >= entryPowerRatio &&
                smoothedAccelKmhPerSec >= entryMinAccelForPower
            val punchTrigger = speed >= 10.0 &&
                ratio >= max(0.88, entryPowerRatio) &&
                dPowerDt >= 0.65 * effectiveRefPower &&
                smoothedAccelKmhPerSec >= max(4.8, entryMinAccelForPower + 1.6)
            rawTrigger = !brakingOrStopped && powerWatts > 100.0 && (highOutputTrigger || punchTrigger)
            val holdMinWatts = if (config.algorithmCooldownEnabled) {
                min(180.0, max(100.0, effectiveRefPower * 0.15))
            } else {
                max(100.0, effectiveRefPower * holdPowerRatio)
            }
            rawHold = !brakingOrStopped &&
                speed >= 10.0 &&
                powerWatts >= holdMinWatts &&
                smoothedAccelKmhPerSec >= -1.5
            val norm = max(0.0, (ratio - holdPowerRatio) / max(0.20, 1.0 - holdPowerRatio))
            rawIntensity = min(1.0, max(0.78, 0.78 + norm * 0.22))
        } else {
            rawTrigger = !brakingOrStopped &&
                speed >= 14.0 &&
                (smoothedAccelKmhPerSec >= entryAccel ||
                    (longitudinalG >= entryG && smoothedAccelKmhPerSec >= entryAccel * 0.60))
            rawHold = if (config.algorithmCooldownEnabled) {
                !brakingOrStopped &&
                    speed >= 12.0 &&
                    smoothedAccelKmhPerSec >= -1.2
            } else {
                !brakingOrStopped &&
                    speed >= 9.0 &&
                    (smoothedAccelKmhPerSec >= max(1.2, entryAccel * 0.25) ||
                        (longitudinalG >= max(0.07, entryG * 0.40) && smoothedAccelKmhPerSec >= 0.4))
            }
            rawIntensity = min(1.0, max(0.78, longitudinalG / max(0.20, entryG * 1.6)))
        }

        val graceLimitSec = if (isRealtime) 0.25 else HOLD_DROP_GRACE_LIMIT_SEC

        return if (config.algorithmCooldownEnabled) {
            if (!algoActive) {
                reigniteCooldownRemainingSec = max(0.0, reigniteCooldownRemainingSec - dt)
                if (algoCooldownLocked && virtualTankPercent >= UNLOCK_THRESHOLD_PERCENT) {
                    algoCooldownLocked = false
                }
                val canIgnite = !algoCooldownLocked &&
                    virtualTankPercent >= UNLOCK_THRESHOLD_PERCENT &&
                    reigniteCooldownRemainingSec <= 0.0

                if (canIgnite && rawTrigger) {
                    triggerHoldSec += dt
                    if (triggerHoldSec >= debounceSec) {
                        algoActive = true
                        holdDropGraceSec = 0.0
                        rechargeDelayRemainingSec = 0.0
                    }
                } else {
                    triggerHoldSec = max(0.0, triggerHoldSec - dt * 1.8)
                }

                if (!algoActive) {
                    if (rechargeDelayRemainingSec > 0.0) {
                        rechargeDelayRemainingSec = max(0.0, rechargeDelayRemainingSec - dt)
                    } else {
                        val rate = if (isRegen) REGEN_RECHARGE_PERCENT_PER_SEC else CRUISE_RECHARGE_PERCENT_PER_SEC
                        virtualTankPercent = min(100.0, virtualTankPercent + rate * dt)
                        if (algoCooldownLocked && virtualTankPercent >= UNLOCK_THRESHOLD_PERCENT) {
                            algoCooldownLocked = false
                        }
                    }
                }
            } else {
                virtualTankPercent = max(0.0, virtualTankPercent - DRAIN_PERCENT_PER_SEC * dt)
                if (virtualTankPercent <= 0.01) {
                    virtualTankPercent = 0.0
                    exitAlgoBurst(depleted = true, cooldownEnabled = true, isRealtime = isRealtime)
                } else if (brakingOrStopped) {
                    exitAlgoBurst(depleted = false, cooldownEnabled = true, isRealtime = isRealtime)
                } else if (!rawHold) {
                    holdDropGraceSec += dt
                    if (holdDropGraceSec >= graceLimitSec) {
                        exitAlgoBurst(depleted = false, cooldownEnabled = true, isRealtime = isRealtime)
                    }
                } else {
                    holdDropGraceSec = max(0.0, holdDropGraceSec - dt * 3.0)
                }
            }

            val isReadyOrOpen = algoActive || (
                !algoCooldownLocked &&
                    reigniteCooldownRemainingSec <= 0.0 &&
                    virtualTankPercent >= UNLOCK_THRESHOLD_PERCENT
                )
            NitroReading(
                isEnabled = true,
                hasTank = true,
                isOpen = isReadyOrOpen,
                isActive = algoActive,
                levelPercent = virtualTankPercent,
                intensity = if (algoActive) rawIntensity else 0.0,
                isFactorySource = false
            )
        } else {
            algoCooldownLocked = false
            rechargeDelayRemainingSec = 0.0
            virtualTankPercent = 100.0

            if (!algoActive) {
                reigniteCooldownRemainingSec = max(0.0, reigniteCooldownRemainingSec - dt)
                if (reigniteCooldownRemainingSec <= 0.0 && rawTrigger) {
                    triggerHoldSec += dt
                    if (triggerHoldSec >= debounceSec) {
                        algoActive = true
                        holdDropGraceSec = 0.0
                    }
                } else {
                    triggerHoldSec = max(0.0, triggerHoldSec - dt * 1.8)
                }
            } else if (brakingOrStopped) {
                exitAlgoBurst(depleted = false, cooldownEnabled = false, isRealtime = isRealtime)
            } else if (!rawHold) {
                holdDropGraceSec += dt
                if (holdDropGraceSec >= graceLimitSec) {
                    exitAlgoBurst(depleted = false, cooldownEnabled = false, isRealtime = isRealtime)
                }
            } else {
                holdDropGraceSec = max(0.0, holdDropGraceSec - dt * 3.0)
            }

            NitroReading(
                isEnabled = true,
                hasTank = true,
                isOpen = true,
                isActive = algoActive,
                levelPercent = 100.0,
                intensity = if (algoActive) rawIntensity else 0.0,
                isFactorySource = false
            )
        }
    }
}
