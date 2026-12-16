// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.sensor

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.HandlerThread
import android.os.SystemClock
import androidx.core.content.ContextCompat
import com.zyfzsi.ninebotdash.core.navigation.GeoCoordMath
import com.zyfzsi.ninebotdash.core.navigation.NavigationGeoPoint
import com.zyfzsi.ninebotdash.core.telemetry.SpeedFusionEngine
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySnapshot
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySource
import java.util.Locale
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/**
 * Pure Android 10+/11+ (API 29+/30+) incremental location permission rules.
 *
 * Per Android 11+ (`targetSdk >= 30`) platform rules, `ACCESS_FINE_LOCATION` and
 * `ACCESS_BACKGROUND_LOCATION` MUST NEVER be requested in the same runtime prompt — doing so
 * causes the OS to silently ignore the entire request. Step 1 requests foreground location (+
 * notification permission on API 33+); Step 2 requests `ACCESS_BACKGROUND_LOCATION` separately
 * only after foreground location is granted.
 */
object LocationPermissionPolicy {
    fun foregroundPermissions(sdkInt: Int): List<String> = buildList {
        add(Manifest.permission.ACCESS_FINE_LOCATION)
        add(Manifest.permission.ACCESS_COARSE_LOCATION)
        if (sdkInt >= Build.VERSION_CODES.TIRAMISU) {
            add(Manifest.permission.POST_NOTIFICATIONS)
        }
    }

    fun missingForegroundPermissions(sdkInt: Int, grantedPermissions: Set<String>): List<String> =
        foregroundPermissions(sdkInt).filter { it !in grantedPermissions }

    fun isBackgroundLocationGranted(
        sdkInt: Int,
        hasFineLocation: Boolean,
        hasRawBackgroundLocation: Boolean
    ): Boolean = if (sdkInt < Build.VERSION_CODES.Q) {
        hasFineLocation
    } else {
        hasFineLocation && hasRawBackgroundLocation
    }

    fun needsSeparateBackgroundRequest(
        sdkInt: Int,
        hasFineLocation: Boolean,
        hasRawBackgroundLocation: Boolean
    ): Boolean = sdkInt >= Build.VERSION_CODES.Q && hasFineLocation && !hasRawBackgroundLocation

    fun shouldPromptBackgroundUpgrade(
        sdkInt: Int,
        hasFineLocation: Boolean,
        hasRawBackgroundLocation: Boolean,
        alreadyPrompted: Boolean
    ): Boolean = !alreadyPrompted && needsSeparateBackgroundRequest(
        sdkInt = sdkInt,
        hasFineLocation = hasFineLocation,
        hasRawBackgroundLocation = hasRawBackgroundLocation
    )
}

/**
 * Pure Android `LocationManager.GPS_PROVIDER` + 50 Hz magnetometer-free 6-axis IMU provider
 * (zero Google Play Services dependency).
 *
 * Uses `TYPE_GAME_ROTATION_VECTOR` (6-axis gyro+accel, immune to electric motor magnetic interference)
 * + `TYPE_LINEAR_ACCELERATION` (already physical m/s², rotated via `getRotationMatrixFromVector`)
 * + `TYPE_GYROSCOPE` fed into `:core`'s [SpeedFusionEngine] (Smith Predictor + ZUPT).
 */
class AndroidLocationMotionProvider(private val appContext: Context) : SensorEventListener, LocationListener {

    private val lock = Any()
    private val lifecycleLock = Any()
    private val fusion = SpeedFusionEngine()
    private val sensorManager = appContext.getSystemService(Context.SENSOR_SERVICE) as? SensorManager
    private val locationManager = appContext.getSystemService(Context.LOCATION_SERVICE) as? LocationManager

    private var sensorThread: HandlerThread? = null
    @Volatile
    private var started = false
    @Volatile
    private var pausedForBackground = false
    @Volatile
    private var imuListening = false
    @Volatile
    private var locationListening = false

    private val rotMatrix = FloatArray(9)
    private val orientation = FloatArray(3)
    private var hasRotationMatrix = false
    private var latestGyroMag = 0.0

    data class LiveGpsCoordinate(
        val latitude: Double,
        val longitude: Double,
        val accuracyMeters: Double,
        val bearingDegrees: Double?,
        val fixUptimeSec: Double
    )

    private var maxSpeedKmh = 0.0
    private var tripDistanceMeters = 0.0
    private var tripStartedMs: Long? = null
    private var lastValidLocation: Location? = null
    private var lastCourseAnchorLocation: Location? = null
    private var latestValidCoordinate: LiveGpsCoordinate? = null
    private var altitudeMeters = 0.0
    private var headingDegrees = 0.0
    private var gpsAccuracyMeters = -1.0
    private var hasGpsFix = false

    private var rawRollDeg = 0.0
    private var rollZeroOffsetDeg = 0.0
    private var smoothedLeanDeg = 0.0
    private var maxLeftLeanDeg = 0.0
    private var maxRightLeanDeg = 0.0

    private val speedHistory = ArrayList<Double>(64)
    private var lastHistoryRecordedSec = 0.0
    private var lastGpsDiagLogSec = 0.0

    private var loggedFirstImuSample = false
    private var imuRateWindowStartSec = 0.0
    private var imuRateWindowCount = 0
    private var measuredImuHz = 0.0

    var onLog: ((String) -> Unit)? = null

    var imuFusionEnabled: Boolean
        get() = synchronized(lock) { fusion.fusionEnabled }
        set(value) = synchronized(lock) { fusion.fusionEnabled = value }

    var gpsInternalLagSeconds: Double
        get() = synchronized(lock) { fusion.gpsInternalLagSeconds }
        set(value) = synchronized(lock) { fusion.gpsInternalLagSeconds = value }

    val latestCoordinate: LiveGpsCoordinate?
        get() = synchronized(lock) { latestValidCoordinate }

    fun hasLocationPermission(): Boolean =
        ContextCompat.checkSelfPermission(appContext, Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED

    fun hasBackgroundLocationPermission(): Boolean {
        val hasRawBg = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ContextCompat.checkSelfPermission(appContext, Manifest.permission.ACCESS_BACKGROUND_LOCATION) ==
                PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
        return LocationPermissionPolicy.isBackgroundLocationGranted(
            sdkInt = Build.VERSION.SDK_INT,
            hasFineLocation = hasLocationPermission(),
            hasRawBackgroundLocation = hasRawBg
        )
    }

    fun start() {
        var missingPermLog = false
        synchronized(lifecycleLock) {
            if (started) {
                if (!pausedForBackground && !locationListening && hasLocationPermission()) {
                    startGpsUpdates()
                }
                return
            }
            started = true
            val thread = HandlerThread("NinebotDash-Sensors").apply { start() }
            sensorThread = thread
            if (!pausedForBackground) {
                startImuSensors(thread)
                if (hasLocationPermission()) {
                    startGpsUpdates()
                } else {
                    missingPermLog = true
                }
            }
        }
        if (missingPermLog) {
            onLog?.invoke("尚未授予精确定位权限，暂无法读取 GPS 车速（可在设置或首页授权）")
        }
    }

    fun onPermissionGranted() {
        var startedNow = false
        synchronized(lifecycleLock) {
            if (started && !pausedForBackground && !locationListening && hasLocationPermission()) {
                startGpsUpdates()
                startedNow = locationListening
            }
        }
        if (startedNow) {
            val bgHint = if (hasBackgroundLocationPermission()) {
                "后台始终允许已就绪"
            } else {
                "当前仅前台允许，锁屏骑行建议在设置中开启「后台定位权限 → 始终允许」"
            }
            onLog?.invoke("GPS 定位权限已就绪（原生 GNSS 多普勒 + 50Hz Smith Predictor 延迟补偿；$bgHint）")
        }
    }

    /**
     * Pauses GPS and 50 Hz IMU sensor collection when entering background without active streaming,
     * preserving trip totals while clearing transient fusion state.
     */
    fun pauseForBackground() {
        var didPauseActiveSensors = false
        synchronized(lifecycleLock) {
            if (pausedForBackground) return
            pausedForBackground = true
            if (imuListening) {
                runCatching { sensorManager?.unregisterListener(this) }
                imuListening = false
                didPauseActiveSensors = true
            }
            if (locationListening) {
                runCatching { locationManager?.removeUpdates(this) }
                locationListening = false
                didPauseActiveSensors = true
            }
        }
        synchronized(lock) {
            fusion.reset()
            lastValidLocation = null
            lastCourseAnchorLocation = null
            hasGpsFix = false
            gpsAccuracyMeters = -1.0
            hasRotationMatrix = false
            latestGyroMag = 0.0
            imuRateWindowStartSec = 0.0
            imuRateWindowCount = 0
            measuredImuHz = 0.0
        }
        if (didPauseActiveSensors) {
            onLog?.invoke("未开启投屏，退入后台已暂停 GPS 与惯导采集")
        }
    }

    /** Resumes GPS and 50 Hz IMU when returning to foreground or starting projection. */
    fun resumeFromBackgroundIfNeeded() {
        var didResume = false
        synchronized(lifecycleLock) {
            if (!pausedForBackground) return
            pausedForBackground = false
            if (!started) return
            var thread = sensorThread
            if (thread == null || !thread.isAlive) {
                thread = HandlerThread("NinebotDash-Sensors").apply { start() }
                sensorThread = thread
            }
            if (!imuListening) {
                startImuSensors(thread)
            }
            if (!locationListening && hasLocationPermission()) {
                startGpsUpdates()
            }
            didResume = true
        }
        if (didResume) {
            onLog?.invoke("回到前台或开始投屏，已恢复 GPS 与惯导采集")
        }
    }

    fun stop() {
        synchronized(lifecycleLock) {
            if (!started) return
            started = false
            pausedForBackground = false
            if (imuListening) {
                runCatching { sensorManager?.unregisterListener(this) }
                imuListening = false
            }
            if (locationListening) {
                runCatching { locationManager?.removeUpdates(this) }
                locationListening = false
            }
            sensorThread?.quitSafely()
            sensorThread = null
        }
    }

    fun zeroLeanAngle() {
        synchronized(lock) {
            rollZeroOffsetDeg = rawRollDeg
            smoothedLeanDeg = 0.0
        }
        onLog?.invoke("压弯倾角已归零校准")
    }

    fun resetTrip() {
        synchronized(lock) {
            maxSpeedKmh = 0.0
            tripDistanceMeters = 0.0
            tripStartedMs = System.currentTimeMillis()
            lastValidLocation = null
            lastCourseAnchorLocation = null
            maxLeftLeanDeg = 0.0
            maxRightLeanDeg = 0.0
            speedHistory.clear()
        }
        onLog?.invoke("本次骑行里程与极速记录已清零")
    }

    data class ControllerLeadDiag(
        val imuDeltaKmh: Double,
        val rawGpsSpeedKmh: Double,
        val forwardAccelMps2: Double
    )

    fun controllerLeadDiagnostics(windowSec: Double, nowUptime: Double): ControllerLeadDiag =
        synchronized(lock) {
            ControllerLeadDiag(
                imuDeltaKmh = fusion.recentForwardDeltaKmh(windowSec, nowUptime),
                rawGpsSpeedKmh = fusion.latestRawGpsSpeedKmh,
                forwardAccelMps2 = fusion.forwardG * 9.80665
            )
        }

    fun currentSnapshot(
        dashboardConnected: Boolean,
        maxScaleKmh: Double,
        batteryLevel: Double,
        isCharging: Boolean
    ): TelemetrySnapshot = synchronized(lock) {
        val nowMs = System.currentTimeMillis()
        val durationSec = tripStartedMs?.let { max(0.0, (nowMs - it) / 1000.0) } ?: 0.0
        val tripKm = tripDistanceMeters / 1000.0
        val avgKmh = if (durationSec >= 5.0) (tripKm / (durationSec / 3600.0)) else 0.0
        val currentSpeed = fusion.speedKmh
        if (currentSpeed > maxSpeedKmh) maxSpeedKmh = currentSpeed

        TelemetrySnapshot(
            speedKmh = currentSpeed,
            maxSpeedKmh = maxSpeedKmh,
            avgSpeedKmh = avgKmh,
            tripDistanceKm = tripKm,
            tripDurationSec = durationSec,
            altitudeMeters = altitudeMeters,
            headingDegrees = headingDegrees,
            gpsAccuracyMeters = gpsAccuracyMeters,
            hasGPSFix = hasGpsFix,
            leanAngleDeg = smoothedLeanDeg,
            maxLeftLeanDeg = maxLeftLeanDeg,
            maxRightLeanDeg = maxRightLeanDeg,
            longitudinalG = fusion.forwardG,
            batteryLevel = batteryLevel,
            isCharging = isCharging,
            speedHistory = speedHistory.toList(),
            timestampMs = nowMs,
            isSimulated = false,
            dashboardConnected = dashboardConnected,
            maxScaleKmh = maxScaleKmh,
            telemetrySource = TelemetrySource.GPS_IMU
        )
    }

    @SuppressLint("MissingPermission")
    private fun startGpsUpdates() {
        val lm = locationManager ?: return
        val looper = sensorThread?.looper ?: appContext.mainLooper
        try {
            if (lm.isProviderEnabled(LocationManager.GPS_PROVIDER)) {
                lm.requestLocationUpdates(LocationManager.GPS_PROVIDER, 200L, 0f, this, looper)
                locationListening = true
            } else {
                onLog?.invoke("系统 GPS 开关未开启，请在下拉菜单开启位置信息")
            }
        } catch (t: Throwable) {
            onLog?.invoke("启动 GPS 监听失败：${t.message}")
        }
    }

    private fun startImuSensors(thread: HandlerThread) {
        val sm = sensorManager ?: return
        val handler = android.os.Handler(thread.looper)
        val rotSensor = sm.getDefaultSensor(Sensor.TYPE_GAME_ROTATION_VECTOR)
            ?: sm.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
        val linAcc = sm.getDefaultSensor(Sensor.TYPE_LINEAR_ACCELERATION)
        val gyro = sm.getDefaultSensor(Sensor.TYPE_GYROSCOPE)

        if (rotSensor == null || linAcc == null) {
            onLog?.invoke("设备缺少 6 轴惯导传感器，将退化为纯 GPS 测速")
            return
        }
        val periodUs = 20_000 // 50 Hz
        sm.registerListener(this, rotSensor, periodUs, handler)
        sm.registerListener(this, linAcc, periodUs, handler)
        if (gyro != null) {
            sm.registerListener(this, gyro, periodUs, handler)
        }
        imuListening = true
        onLog?.invoke("50Hz 六轴惯导已启动（GAME_ROTATION_VECTOR，免电机磁干扰）")
    }

    override fun onSensorChanged(event: SensorEvent) {
        if (pausedForBackground) return
        when (event.sensor.type) {
            Sensor.TYPE_GAME_ROTATION_VECTOR, Sensor.TYPE_ROTATION_VECTOR -> {
                SensorManager.getRotationMatrixFromVector(rotMatrix, event.values)
                SensorManager.getOrientation(rotMatrix, orientation)
                val rollDeg = Math.toDegrees(orientation[2].toDouble())
                synchronized(lock) {
                    if (pausedForBackground) return
                    hasRotationMatrix = true
                    rawRollDeg = rollDeg
                    val rel = (rollDeg - rollZeroOffsetDeg).coerceIn(-65.0, 65.0)
                    smoothedLeanDeg = smoothedLeanDeg * 0.65 + rel * 0.35
                }
            }

            Sensor.TYPE_GYROSCOPE -> {
                val gx = event.values[0].toDouble()
                val gy = event.values[1].toDouble()
                val gz = event.values[2].toDouble()
                val mag = sqrt(gx * gx + gy * gy + gz * gz)
                synchronized(lock) {
                    if (pausedForBackground) return
                    latestGyroMag = mag
                }
            }

            Sensor.TYPE_LINEAR_ACCELERATION -> {
                val uptimeSec = event.timestamp / 1_000_000_000.0
                // Android TYPE_LINEAR_ACCELERATION is already physical acceleration (m/s^2) in device frame.
                val ax = event.values[0].toDouble()
                val ay = event.values[1].toDouble()
                val az = event.values[2].toDouble()

                var firstLog: String? = null
                synchronized(lock) {
                    if (pausedForBackground || !hasRotationMatrix) return
                    val worldX = rotMatrix[0] * ax + rotMatrix[1] * ay + rotMatrix[2] * az
                    val worldY = rotMatrix[3] * ax + rotMatrix[4] * ay + rotMatrix[5] * az
                    val rotMag = latestGyroMag
                    if (!loggedFirstImuSample) {
                        loggedFirstImuSample = true
                        imuRateWindowStartSec = uptimeSec
                        imuRateWindowCount = 0
                        firstLog = String.format(
                            Locale.US,
                            "50Hz 惯导传感器首帧就绪（延迟补偿 τ=%.1fs）",
                            fusion.gpsInternalLagSeconds
                        )
                    } else {
                        imuRateWindowCount += 1
                        val elapsed = uptimeSec - imuRateWindowStartSec
                        if (elapsed >= 2.0) {
                            measuredImuHz = imuRateWindowCount / elapsed
                            imuRateWindowStartSec = uptimeSec
                            imuRateWindowCount = 0
                        }
                    }

                    fusion.ingestHorizontalWorldAccel(
                        axMps2 = worldX,
                        ayMps2 = worldY,
                        rotationRateMag = rotMag,
                        uptime = uptimeSec
                    )
                    if (fusion.speedKmh >= 8.0 && rotMag < 2.8) {
                        if (smoothedLeanDeg < 0.0) {
                            maxLeftLeanDeg = max(maxLeftLeanDeg, -smoothedLeanDeg)
                        } else {
                            maxRightLeanDeg = max(maxRightLeanDeg, smoothedLeanDeg)
                        }
                    }
                }
                firstLog?.let { onLog?.invoke(it) }
            }
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    override fun onLocationChanged(loc: Location) {
        if (pausedForBackground) return
        val acc = if (loc.hasAccuracy()) loc.accuracy.toDouble() else -1.0
        val validFix = acc >= 0.0 && acc <= 65.0
        val uptimeSec = SystemClock.elapsedRealtimeNanos() / 1_000_000_000.0
        val fixAgeSec = max(0.0, (SystemClock.elapsedRealtimeNanos() - loc.elapsedRealtimeNanos) / 1_000_000_000.0)

        var diagLog: String? = null
        synchronized(lock) {
            if (pausedForBackground) return
            gpsAccuracyMeters = acc
            hasGpsFix = validFix
            if (!validFix) return

            if (tripStartedMs == null) tripStartedMs = System.currentTimeMillis()

            var measuredSpeedMps: Double? = null
            var fallbackSpeedAccuracyMps: Double? = null
            if (loc.hasSpeed() && loc.speed >= 0f) {
                measuredSpeedMps = loc.speed.toDouble()
            } else {
                val prev = lastValidLocation
                if (prev != null && acc <= 35.0 && prev.accuracy <= 35f) {
                    val dt = (loc.elapsedRealtimeNanos - prev.elapsedRealtimeNanos) / 1_000_000_000.0
                    if (dt in 0.4..3.0) {
                        val dist = loc.distanceTo(prev).toDouble()
                        if (dist in 2.0..90.0) {
                            measuredSpeedMps = dist / dt
                            fallbackSpeedAccuracyMps = max(3.0, max(acc, prev.accuracy.toDouble()) / 5.0)
                        } else if (dist < 1.2 && acc <= 20.0 && prev.accuracy <= 20f) {
                            measuredSpeedMps = 0.0
                            fallbackSpeedAccuracyMps = 1.5
                        }
                    }
                }
            }

            if (measuredSpeedMps != null) {
                val spdAcc = fallbackSpeedAccuracyMps
                    ?: if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && loc.hasSpeedAccuracy()) {
                        loc.speedAccuracyMetersPerSecond.toDouble()
                    } else {
                        1.0
                    }
                val courseDeg = if (loc.hasBearing()) loc.bearing.toDouble() else null
                val courseAccDeg = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && loc.hasBearingAccuracy()) {
                    loc.bearingAccuracyDegrees.toDouble()
                } else {
                    -1.0
                }
                fusion.ingestGPSSpeed(
                    gpsSpeedMps = measuredSpeedMps,
                    speedAccuracyMps = spdAcc,
                    fixAgeSeconds = fixAgeSec,
                    uptime = uptimeSec,
                    courseDegrees = courseDeg,
                    courseAccuracyDeg = courseAccDeg
                )
            }

            val fusedKmh = fusion.speedKmh
            maxSpeedKmh = max(maxSpeedKmh, fusedKmh)
            if (loc.hasAltitude()) altitudeMeters = loc.altitude

            // Only emit a movement bearing when GNSS reports a valid, accurate bearing while actually moving,
            // falling back to verified displacement bearing (>= 4.5 m) so stale standstill 0° bearings never skew the map.
            val gnssSpeedMps = measuredSpeedMps ?: 0.0
            val bearingAccOk = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && loc.hasBearingAccuracy()) {
                loc.bearingAccuracyDegrees in 0f..45f
            } else {
                true
            }
            var reliableBearingDeg: Double? = null
            if (loc.hasBearing() && bearingAccOk && gnssSpeedMps >= 1.2) {
                reliableBearingDeg = loc.bearing.toDouble()
                if (acc <= 25.0) {
                    lastCourseAnchorLocation = loc
                }
            } else if (acc <= 25.0) {
                val anchor = lastCourseAnchorLocation
                if (anchor != null) {
                    val dt = (loc.elapsedRealtimeNanos - anchor.elapsedRealtimeNanos) / 1_000_000_000.0
                    if (dt < 0.0 || dt > 6.0) {
                        lastCourseAnchorLocation = loc
                    } else if (dt >= 0.4) {
                        val disp = loc.distanceTo(anchor).toDouble()
                        if (disp >= 4.5 && (disp / dt) >= 1.2) {
                            reliableBearingDeg = GeoCoordMath.initialBearingDeg(
                                from = NavigationGeoPoint(anchor.latitude, anchor.longitude),
                                to = NavigationGeoPoint(loc.latitude, loc.longitude)
                            )
                            lastCourseAnchorLocation = loc
                        }
                    }
                } else {
                    lastCourseAnchorLocation = loc
                }
            }
            if (reliableBearingDeg != null) {
                headingDegrees = reliableBearingDeg
            }

            val prev = lastValidLocation
            if (prev != null && acc <= 35.0) {
                val delta = loc.distanceTo(prev).toDouble()
                if (delta in 1.2..120.0) tripDistanceMeters += delta
            }
            lastValidLocation = loc
            latestValidCoordinate = LiveGpsCoordinate(
                latitude = loc.latitude,
                longitude = loc.longitude,
                accuracyMeters = acc,
                bearingDegrees = reliableBearingDeg,
                fixUptimeSec = max(0.0, uptimeSec - max(0.0, fixAgeSec))
            )

            if (uptimeSec - lastHistoryRecordedSec >= 0.4 || speedHistory.isEmpty()) {
                lastHistoryRecordedSec = uptimeSec
                speedHistory.add(fusedKmh)
                if (speedHistory.size > 60) speedHistory.removeAt(0)
            }

            val diag = fusion.diagnostics
            val isActive = fusedKmh >= 1.5 || (measuredSpeedMps ?: 0.0) >= 0.5 || abs(diag.lastForwardAccelMps2) >= 0.6
            if (uptimeSec - lastGpsDiagLogSec >= 2.0 && isActive) {
                lastGpsDiagLogSec = uptimeSec
                val rawText = measuredSpeedMps?.let { String.format(Locale.US, "%.1f", it * 3.6) } ?: "--"
                val curText = String.format(Locale.US, "%.1f", if (measuredSpeedMps != null) diag.preFusionKmh else fusedKmh)
                val targetText = if (measuredSpeedMps != null) String.format(Locale.US, "%.1f", diag.targetKmh) else "--"
                val deltaText = if (measuredSpeedMps != null) String.format(Locale.US, "%+.1f", diag.imuDeltaKmhOverTau) else "--"
                val zuptTag = if (diag.isStationaryLocked) " · ZUPT锁0" else ""
                diagLog = String.format(
                    Locale.US,
                    "GPS 采样：原始=%s | 当前=%s -> 目标=%s km/h (ΔIMU=%s, τ=%.1fs) | IMU=%.0fHz aFwd=%+.2fm/s² | 精度=±%.0fm 延迟=%.0fms%s",
                    rawText,
                    curText,
                    targetText,
                    deltaText,
                    diag.effectiveLagSec,
                    measuredImuHz,
                    diag.lastForwardAccelMps2,
                    acc,
                    fixAgeSec * 1000.0,
                    zuptTag
                )
            }
        }
        diagLog?.let { onLog?.invoke(it) }
    }

    @Deprecated("Deprecated in Android API 29")
    override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
    override fun onProviderEnabled(provider: String) {}
    override fun onProviderDisabled(provider: String) {}
}
