// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.telemetry

import com.zyfzsi.ninebotdash.core.battery.BatterySourceKind
import com.zyfzsi.ninebotdash.core.navigation.CyclingNavigationEngine
import com.zyfzsi.ninebotdash.core.navigation.NavigationHUDState
import java.util.Locale
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

/** Active primary speed/telemetry source feeding the dashboard. */
enum class TelemetrySource(val rawValue: String, val shortLabel: String) {
    DEMO("demo", "模拟"),
    GPS_IMU("gps_imu", "GPS"),
    VEHICLE_BLE("vehicle_ble", "BLE"),
    EXTERNAL_CONTROLLER("external_controller", "外控");

    val isDirectBLE: Boolean
        get() = this == VEHICLE_BLE || this == EXTERNAL_CONTROLLER

    companion object {
        fun fromRaw(raw: String?): TelemetrySource? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** Distribution source tier of a registered [DashboardTheme]. */
enum class ThemeTier(val rawValue: String, val displayName: String, val shortBadge: String) {
    OFFICIAL("official", "官方内置", "官方"),
    COMMUNITY("community", "社区主题", "社区")
}

/** Visual style or primary purpose tags declared by a [DashboardTheme] for gallery filtering. */
enum class ThemeStyleTag(val rawValue: String, val displayName: String) {
    RACING("racing", "竞速"),
    MECHANICAL("mechanical", "机械"),
    SCIFI("scifi", "科幻"),
    MINIMAL("minimal", "极简"),
    PIXEL("pixel", "像素"),
    NAVIGATION("navigation", "导航")
}

/** Extensible vehicle dashboard brand identifiers for explicit theme compatibility declarations. */
enum class DashboardBrand(
    val rawValue: String,
    val displayName: String,
    val isCastingSupported: Boolean
) {
    NINEBOT("ninebot", "九号", true),
    ZEEHO("zeeho", "极核", true),
    TUPOOZ("tupooz", "突破者", true);

    val badgeLabel: String
        get() = if (isCastingSupported) displayName else "${displayName}（预适配）"
}

/** Extensible physical screen size classes for explicit theme compatibility declarations. */
enum class DashboardScreenSize(
    val rawValue: String,
    val displayName: String,
    val shortLabel: String
) {
    FOUR_THREE_INCH("4.3inch", "4.3 寸", "4.3\""),
    FIVE_INCH("5inch", "5 寸", "5\""),
    SIX_TWO_INCH("6.2inch", "6.2 寸", "6.2\""),
    SEVEN_INCH("7inch", "7 寸", "7\"")
}

/** Explicit brand & screen-size compatibility matrix advertised by each [DashboardTheme]. */
data class ThemeCompatibility(
    val brands: List<DashboardBrand> = DashboardBrand.entries,
    val screens: List<DashboardScreenSize> = DashboardScreenSize.entries,
    val supportsAllBrands: Boolean = true,
    val supportsAllScreens: Boolean = true
) {
    fun supports(brand: DashboardBrand): Boolean =
        supportsAllBrands || brands.contains(brand)

    fun supports(screen: DashboardScreenSize): Boolean =
        supportsAllScreens || screens.contains(screen)

    fun supports(model: com.zyfzsi.ninebotdash.core.stream.NinebotDashboardModel): Boolean =
        supports(model.brand) && supports(model.screenSize)

    val compactBrandsSummary: String
        get() = if (supportsAllBrands) {
            "全品牌（${DashboardBrand.entries.joinToString("/") { it.displayName }}等）"
        } else {
            brands.joinToString(" · ") { it.badgeLabel }
        }

    val compactScreensSummary: String
        get() {
            val list = screens.joinToString(" / ") { it.shortLabel }
            return if (supportsAllScreens) "$list 全尺寸" else list
        }
}

/** Declarative runtime capabilities advertised by each [DashboardTheme]. */
data class ThemeCapabilities(
    val isReactiveLayout: Boolean = false,
    val supportsNavigation: Boolean = false,
    val usesMapBackdrop: Boolean = false,
    val isContinuousDynamic: Boolean = false,
    val usesFullScreenMap: Boolean = false,
    val requiresNinebotBLE: Boolean = false,
    val usesGear: Boolean = false,
    val hasCustomNitroEffect: Boolean = false,
    val nitroOpaqueTakeover: Boolean = false,
    val supportsCustomWallpaper: Boolean = false
)

// NOTE: `DashboardTheme` is auto-generated in `GeneratedThemeRegistry.kt` by `Tools/sync_themes.py`.

/** Factory Ninebot TPMS (`0x04:0x8A`, 10-byte M5 P layout) front/rear tire pressure & temperature snapshot. */
data class TirePressureReading(
    val frontPressureBar: Double? = null,
    val frontTemperatureC: Double? = null,
    val rearPressureBar: Double? = null,
    val rearTemperatureC: Double? = null,
    val isSamplePreview: Boolean = false
) {
    val hasSamples: Boolean
        get() = frontPressureBar != null || frontTemperatureC != null ||
            rearPressureBar != null || rearTemperatureC != null

    companion object {
        const val PAYLOAD_LENGTH = 10
        val SAMPLE_PREVIEW = TirePressureReading(
            frontPressureBar = 2.4,
            frontTemperatureC = 25.0,
            rearPressureBar = 2.6,
            rearTemperatureC = 30.0,
            isSamplePreview = true
        )

        /**
         * Decodes a 10-byte `rTirePressureRealTimeInfo` payload from BLE board `0x04` register `0x8A`.
         * Each word stores rear in the low byte and front in the high byte; `0` means no sensor sample.
         */
        fun decode(payload: ByteArray): TirePressureReading? {
            if (payload.size < PAYLOAD_LENGTH) return null
            fun sample(idx: Int): Double? {
                val v = payload[idx].toInt() and 0xFF
                return if (v == 0) null else v.toDouble()
            }
            return TirePressureReading(
                frontPressureBar = sample(3)?.let { it / 50.0 },
                frontTemperatureC = sample(5)?.let { it - 40.0 },
                rearPressureBar = sample(2)?.let { it / 50.0 },
                rearTemperatureC = sample(4)?.let { it - 40.0 },
                isSamplePreview = false
            )
        }
    }
}

/** Range register preference on authenticated Ninebot V2 vehicles (`0x25` standard vs `0xAF` precise). */
enum class NinebotRangeMode(val rawValue: String, val displayName: String, val shortLabel: String) {
    STANDARD("standard", "常规续航 (0x25)", "常规"),
    PRECISE("precise", "精准续航 (0xAF)", "精准");

    companion object {
        fun fromRaw(raw: String?): NinebotRangeMode =
            entries.firstOrNull { it.rawValue == raw } ?: STANDARD
    }
}

/**
 * Amap weather + rain alert (Spec §5.2). Empty (`hasData == false`, `rainAlert == 0`) until the rider
 * has an Amap Key and a GPS fix. Exact twin of Swift `WeatherReading`.
 *
 * - `rainAlert`: 0 = none, 1 = rain expected later today, 2 = raining now.
 * - `alertSinceSec`: `snapshotClockSec` value when the current alert level/wording first appeared.
 */
data class WeatherReading(
    val conditionText: String = "",
    val temperatureC: Double? = null,
    val rainAlert: Int = 0,
    val alertText: String = "",
    val alertSinceSec: Double = 0.0
) {
    val hasData: Boolean
        get() = conditionText.isNotEmpty() || temperatureC != null

    /**
     * True while the shared rain banner is on screen or fading (same window as
     * `weatherAlertBannerAlpha` in `Themes/WeatherAlertBanner.swift`), so the frame gate keeps a
     * smooth cadence at a standstill. [clockSec] is the snapshot clock (epoch seconds on Android).
     */
    fun bannerActive(clockSec: Double): Boolean {
        if (rainAlert <= 0 || alertSinceSec <= 0.0 || alertText.isEmpty()) return false
        val age = clockSec - alertSinceSec
        if (age < 0.0) return false
        return age % BANNER_REPEAT_SEC < BANNER_SHOW_SEC + 0.5
    }

    companion object {
        const val ALERT_NONE = 0
        const val ALERT_RAIN_LATER = 1
        const val ALERT_RAINING_NOW = 2
        /** Keep in sync with `weatherBannerShowSec` / `weatherBannerRepeatSec` (Spec §3.4). */
        const val BANNER_SHOW_SEC = 12.0
        const val BANNER_REPEAT_SEC = 600.0
    }
}

/**
 * Live Nitro Boost (`氮气模式`) state carried in `TelemetrySnapshot` (exact twin of Swift `NitroReading`).
 */
data class NitroReading(
    val isEnabled: Boolean = false,
    val hasTank: Boolean = false,
    val isOpen: Boolean = false,
    val isActive: Boolean = false,
    val levelPercent: Double = 0.0,
    val intensity: Double = 0.0,
    val isFactorySource: Boolean = false,
    val colorId: String = "purple",
    val strobeDelaySec: Double = 2.0
)

/** Origin of the active [VehicleGearReading] snapshot (exact twin of Swift `VehicleGearSource`). */
enum class VehicleGearSource(val rawValue: String) {
    NONE("none"),
    NINEBOT_BLE("ninebot_ble"),
    EXTERNAL_CONTROLLER("external_controller"),
    DEMO("demo");

    companion object {
        fun fromRaw(raw: String?): VehicleGearSource =
            entries.firstOrNull { it.rawValue == raw } ?: NONE
    }
}

/**
 * Unified live vehicle gear / riding-mode snapshot carried in [TelemetrySnapshot]
 * (exact twin of Swift `VehicleGearReading`).
 *
 * Sources:
 * - Ninebot BLE `DIS 0x01:0x09` (`set_gear`, verified on Mz330 / DIS_3.1.5 / DIS_v601).
 * - External motor controllers (FarDriver / LingBo / Suniu / SPD / AUSI / APT `gear` field).
 * - Built-in [DemoRideSimulator].
 */
data class VehicleGearReading(
    val rawValue: Int? = null,
    val label: String = "",
    val source: VehicleGearSource = VehicleGearSource.NONE,
    val isSamplePreview: Boolean = false
) {
    val hasData: Boolean
        get() = rawValue != null && label.isNotEmpty() && source != VehicleGearSource.NONE

    companion object {
        val SAMPLE_PREVIEW = VehicleGearReading(
            rawValue = 3,
            label = "S",
            source = VehicleGearSource.DEMO,
            isSamplePreview = true
        )

        /**
         * Maps Ninebot `DIS 0x01:0x09` (`set_gear`) raw byte to a compact gear label.
         *
         * Verified on real Mz330 + firmware (`MZ3_30_original`, `DIS_WMDLB25FKA0960`, `DIS_3.1.5`):
         * - `0` -> `"A"` (Assist / walk mode; firmware auto-resets to default riding gear on power-off)
         * - `1` -> `"E"` (Eco / Gear 1; skipped in enabled-gear bitmask on A/D/S/X1/X2 models)
         * - `2` -> `"D"` (Drive / Gear 2; verified power-off default reset `0 -> 2` on Mz330)
         * - `3` -> `"S"` (Sport / Gear 3; verified in live shift capture)
         * - `5` -> `"X1"` (Custom 1; firmware remaps `set_gear 5 -> report_gear 4`)
         * - `6` -> `"X2"` (Custom 2; firmware remaps `set_gear 6 -> report_gear 5`)
         * - `4` -> `"4"` (Reserved / extended slot; firmware remaps `set_gear 4 -> report_gear 6`, pending full-sweep confirmation)
         */
        fun ninebotLabel(raw: Int, usesDz110PMk2GearLabels: Boolean = false): String? {
            if (raw !in 0..15) return null
            return when (raw) {
                0 -> "A"
                1 -> "E"
                2 -> if (usesDz110PMk2GearLabels) "C" else "D"
                3 -> if (usesDz110PMk2GearLabels) "F" else "S"
                4 -> "4"
                5 -> if (usesDz110PMk2GearLabels) "x1" else "X1"
                6 -> if (usesDz110PMk2GearLabels) "x2" else "X2"
                else -> "G$raw"
            }
        }

        fun fromNinebotRaw(raw: Int, usesDz110PMk2GearLabels: Boolean = false): VehicleGearReading {
            val label = ninebotLabel(raw, usesDz110PMk2GearLabels) ?: return VehicleGearReading()
            return VehicleGearReading(
                rawValue = raw,
                label = label,
                source = VehicleGearSource.NINEBOT_BLE,
                isSamplePreview = false
            )
        }

        fun externalControllerLabel(raw: Int): String? {
            if (raw == -1) return "R"
            if (raw == 0) return "N"
            if (raw !in 1..15) return null
            return raw.toString()
        }

        fun fromExternalControllerRaw(raw: Int): VehicleGearReading {
            val label = externalControllerLabel(raw) ?: return VehicleGearReading()
            return VehicleGearReading(
                rawValue = raw,
                label = label,
                source = VehicleGearSource.EXTERNAL_CONTROLLER,
                isSamplePreview = false
            )
        }
    }
}

/**
 * Per-theme persisted static wallpaper framing and riding-safety scrim configuration
 * (exact twin of Swift `CustomWallpaperConfig`).
 */
data class CustomWallpaperConfig(
    val isEnabled: Boolean = true,
    val zoom: Double = 1.0,
    val offsetX: Double = 0.0,
    val offsetY: Double = 0.0,
    val dimStrength: Double = DEFAULT_DIM_STRENGTH,
    val dynamicRidingVeil: Boolean = true,
    val imageLuminance: Double = DEFAULT_IMAGE_LUMINANCE,
    val revision: Int = 0
) {
    fun clamped(): CustomWallpaperConfig = CustomWallpaperConfig(
        isEnabled = isEnabled,
        zoom = if (zoom.isFinite()) zoom.coerceIn(MIN_ZOOM, MAX_ZOOM) else MIN_ZOOM,
        offsetX = if (offsetX.isFinite()) offsetX.coerceIn(-1.0, 1.0) else 0.0,
        offsetY = if (offsetY.isFinite()) offsetY.coerceIn(-1.0, 1.0) else 0.0,
        dimStrength = if (dimStrength.isFinite()) dimStrength.coerceIn(MIN_DIM_STRENGTH, MAX_DIM_STRENGTH) else DEFAULT_DIM_STRENGTH,
        dynamicRidingVeil = dynamicRidingVeil,
        imageLuminance = if (imageLuminance.isFinite()) imageLuminance.coerceIn(0.0, 1.0) else DEFAULT_IMAGE_LUMINANCE,
        revision = max(0, revision)
    )

    fun toPresentation(hasImage: Boolean): WallpaperPresentation {
        val c = clamped()
        return WallpaperPresentation(
            hasWallpaper = hasImage && c.isEnabled,
            dimStrength = c.dimStrength,
            dynamicRidingVeil = c.dynamicRidingVeil,
            imageLuminance = c.imageLuminance,
            revision = c.revision
        )
    }

    companion object {
        const val MIN_ZOOM = 1.0
        const val MAX_ZOOM = 4.0
        const val MIN_DIM_STRENGTH = 0.0
        const val RECOMMENDED_SAFE_DIM_STRENGTH = 0.38
        const val MAX_DIM_STRENGTH = 0.85
        const val DEFAULT_DIM_STRENGTH = 0.55
        const val DEFAULT_IMAGE_LUMINANCE = 0.45
    }
}

/**
 * Lightweight per-frame static wallpaper readability state carried in [TelemetrySnapshot]
 * (exact twin of Swift `WallpaperPresentation`).
 */
data class WallpaperPresentation(
    val hasWallpaper: Boolean = false,
    val dimStrength: Double = CustomWallpaperConfig.DEFAULT_DIM_STRENGTH,
    val dynamicRidingVeil: Boolean = true,
    val imageLuminance: Double = CustomWallpaperConfig.DEFAULT_IMAGE_LUMINANCE,
    val revision: Int = 0
)

/** Immutable telemetry frame consumed by the offscreen renderer. */
data class TelemetrySnapshot(
    val speedKmh: Double = 0.0,
    val maxSpeedKmh: Double = 0.0,
    val avgSpeedKmh: Double = 0.0,
    val tripDistanceKm: Double = 0.0,
    val tripDurationSec: Double = 0.0,
    val altitudeMeters: Double = 0.0,
    val headingDegrees: Double = 0.0,
    val gpsAccuracyMeters: Double = -1.0,
    val hasGPSFix: Boolean = false,
    val leanAngleDeg: Double = 0.0,
    val maxLeftLeanDeg: Double = 0.0,
    val maxRightLeanDeg: Double = 0.0,
    val longitudinalG: Double = 0.0,
    val telemetrySource: TelemetrySource = TelemetrySource.GPS_IMU,
    val vehiclePowerWatts: Double? = null,
    val peakPowerWatts: Double = 0.0,
    val peakRegenWatts: Double = 0.0,
    val vehicleBatteryPercent: Int? = null,
    val vehicleBatteryVoltage: Double? = null,
    val batterySourceKind: BatterySourceKind = BatterySourceKind.NONE,
    val batteryNominalVoltage: Int? = null,
    val batteryIsEstimated: Boolean = false,
    val vehicleRangeKm: Double? = null,
    val vehicleMainPowerOn: Boolean? = null,
    val bleConnected: Boolean = false,
    val batteryLevel: Double = -1.0,
    val isCharging: Boolean = false,
    val speedHistory: List<Double> = emptyList(),
    val timestampMs: Long = System.currentTimeMillis(),
    val isSimulated: Boolean = false,
    val dashboardConnected: Boolean = false,
    val maxScaleKmh: Double = 80.0,
    val navigation: NavigationHUDState? = null,
    val tirePressure: TirePressureReading = TirePressureReading(),
    val vehicleTripDistanceKm: Double? = null,
    val vehicleRunningTimeSec: Double? = null,
    val weather: WeatherReading = WeatherReading(),
    val nitro: NitroReading = NitroReading(),
    val vehicleGear: VehicleGearReading = VehicleGearReading(),
    val wallpaper: WallpaperPresentation = WallpaperPresentation()
) {
    val displayedTripDistanceKm: Double
        get() = if (!isSimulated && vehicleTripDistanceKm != null) max(0.0, vehicleTripDistanceKm) else max(0.0, tripDistanceKm)

    val usesVehicleTripDistance: Boolean
        get() = !isSimulated && vehicleTripDistanceKm != null

    val displayedTripDurationSec: Double
        get() = if (!isSimulated && vehicleRunningTimeSec != null) max(0.0, vehicleRunningTimeSec) else max(0.0, tripDurationSec)

    val usesVehicleRunningTime: Boolean
        get() = !isSimulated && vehicleRunningTimeSec != null

    val rideDurationLabel: String
        get() = if (usesVehicleRunningTime) "运行时长" else "骑行时长"

    val compassLabel: String
        get() {
            val normalized = ((headingDegrees % 360.0) + 360.0) % 360.0
            val dirs = arrayOf("N", "NE", "E", "SE", "S", "SW", "W", "NW")
            val idx = ((normalized + 22.5) / 45.0).toInt() % 8
            return dirs[idx]
        }

    val formattedDuration: String
        get() {
            val total = max(0, displayedTripDurationSec.toInt())
            val hours = total / 3600
            val minutes = (total % 3600) / 60
            val seconds = total % 60
            return if (hours > 0) {
                String.format(Locale.US, "%d:%02d:%02d", hours, minutes, seconds)
            } else {
                String.format(Locale.US, "%02d:%02d", minutes, seconds)
            }
        }

    companion object {
        fun formatPower(watts: Double?, compact: Boolean = false): String {
            if (watts == null) return if (compact) "--" else "-- W"
            val rounded = watts.roundToInt()
            return if (abs(rounded) >= 1000) {
                val kw = rounded / 1000.0
                if (compact) String.format(Locale.US, "%.1fkW", kw)
                else String.format(Locale.US, "%.1f kW", kw)
            } else {
                if (compact) "${rounded}W" else "$rounded W"
            }
        }
    }
}

/** Deterministic, smooth ride telemetry simulator for desk debugging & previewing. */
class DemoRideSimulator {
    private var elapsed: Double = 0.0
    private var distanceKm: Double = 4.28
    private var maxSpeed: Double = 58.6
    private var peakPower: Double = 2860.0
    private var peakRegen: Double = -580.0
    private var lastSpeed: Double = 36.0
    private val history = ArrayList<Double>(64)
    private var lastHistoryTick: Double = -1.0

    init {
        for (i in 0 until 60) {
            val t = -(59 - i) * 0.35
            history.add(speedAt(t))
        }
        lastSpeed = history.lastOrNull() ?: 36.0
    }

    fun reset() {
        elapsed = 0.0
        distanceKm = 0.0
        maxSpeed = 0.0
        peakPower = 0.0
        peakRegen = 0.0
        lastSpeed = 0.0
        history.clear()
        lastHistoryTick = -1.0
    }

    fun advance(
        dt: Double,
        dashboardConnected: Boolean,
        batteryLevel: Double = 0.84,
        nowMs: Long = System.currentTimeMillis(),
        navSimpleMode: Boolean = false,
        includeNavigation: Boolean = true,
        includeTirePressure: Boolean = true
    ): TelemetrySnapshot {
        val step = min(max(dt, 0.001), 0.25)
        elapsed += step

        val speed = speedAt(elapsed)
        val accelMps2 = ((speed - lastSpeed) / 3.6) / step
        val gForce = min(max(accelMps2 / 9.81 * 2.2, -1.0), 1.0)
        lastSpeed = speed

        val cruiseWatts = if (speed > 1.0) (140.0 + speed * 14.5 + speed * speed * 0.14) else 0.0
        val rawWatts = if (accelMps2 < -0.25 && speed > 4.0) {
            max(-1100.0, accelMps2 * 460.0)
        } else {
            min(3600.0, max(0.0, cruiseWatts + accelMps2 * 920.0))
        }
        if (rawWatts > peakPower) peakPower = rawWatts
        if (rawWatts < peakRegen) peakRegen = rawWatts

        distanceKm += (speed / 3600.0) * step
        maxSpeed = max(maxSpeed, speed)

        val headingRaw = (42.0 + elapsed * 4.5 + 35.0 * sin(elapsed * 0.18)) % 360.0
        val heading = if (headingRaw < 0.0) headingRaw + 360.0 else headingRaw
        val altitude = 38.0 + 14.0 * sin(elapsed * 0.07)

        if (elapsed - lastHistoryTick >= 0.35 || history.isEmpty()) {
            lastHistoryTick = elapsed
            history.add(speed)
            while (history.size > 60) {
                history.removeAt(0)
            }
        }

        val avg = if (elapsed > 1.0) {
            min(maxSpeed, max(28.4, distanceKm / ((elapsed + 510.0) / 3600.0)))
        } else {
            speed
        }
        val demoGearRaw = when {
            speed >= 58.0 -> 5
            speed >= 32.0 -> 3
            else -> 2
        }
        val demoGear = VehicleGearReading(
            rawValue = demoGearRaw,
            label = VehicleGearReading.ninebotLabel(demoGearRaw) ?: "D",
            source = VehicleGearSource.DEMO,
            isSamplePreview = true
        )

        return TelemetrySnapshot(
            speedKmh = speed,
            maxSpeedKmh = maxSpeed,
            avgSpeedKmh = avg,
            tripDistanceKm = distanceKm,
            tripDurationSec = elapsed + 510.0,
            altitudeMeters = altitude,
            headingDegrees = heading,
            gpsAccuracyMeters = 3.8,
            hasGPSFix = true,
            longitudinalG = gForce,
            telemetrySource = TelemetrySource.DEMO,
            vehiclePowerWatts = rawWatts,
            peakPowerWatts = peakPower,
            peakRegenWatts = peakRegen,
            vehicleBatteryPercent = 86,
            vehicleBatteryVoltage = 79.4,
            batterySourceKind = BatterySourceKind.DEMO,
            batteryNominalVoltage = 72,
            batteryIsEstimated = false,
            vehicleRangeKm = max(12.0, 58.5 - distanceKm * 0.8),
            vehicleMainPowerOn = true,
            bleConnected = false,
            batteryLevel = batteryLevel,
            isCharging = false,
            speedHistory = history.toList(),
            timestampMs = nowMs,
            isSimulated = true,
            dashboardConnected = dashboardConnected,
            maxScaleKmh = 80.0,
            navigation = if (includeNavigation) {
                CyclingNavigationEngine.makeDemoHUDState(
                    elapsedSec = elapsed,
                    speedKmh = speed,
                    headingDegrees = heading,
                    simpleMode = navSimpleMode
                )
            } else {
                null
            },
            tirePressure = if (includeTirePressure) {
                TirePressureReading(
                    frontPressureBar = 2.4,
                    frontTemperatureC = 25.0 + min(4.0, elapsed * 0.02),
                    rearPressureBar = 2.6,
                    rearTemperatureC = 30.0 + min(5.0, elapsed * 0.025),
                    isSamplePreview = true
                )
            } else {
                TirePressureReading()
            },
            vehicleGear = demoGear
        )
    }

    companion object {
        private fun speedAt(t: Double): Double {
            val wave1 = sin(t * 0.22 + 0.5)
            val wave2 = sin(t * 0.57 + 1.2)
            val wave3 = cos(t * 0.13)
            val raw = 38.0 + 21.0 * wave1 + 9.5 * wave2 + 6.0 * wave3
            return min(max(raw, 0.0), 76.0)
        }
    }
}
