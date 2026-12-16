// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.telemetry

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * Delay-compensated 50 Hz 2D horizontal IMU + 1 Hz GNSS speed fusion engine.
 * Exact 1:1 port of iOS `SpeedFusionEngine.swift` (Smith Predictor + ZUPT + riding-aware gyro gate).
 */
class SpeedFusionEngine {
    data class Diagnostics(
        var preFusionKmh: Double = 0.0,
        var postFusionKmh: Double = 0.0,
        var targetKmh: Double = 0.0,
        var imuDeltaKmhOverTau: Double = 0.0,
        var effectiveLagSec: Double = 0.0,
        var lastForwardAccelMps2: Double = 0.0,
        var imuSampleCount: Long = 0L,
        var isStationaryLocked: Boolean = false
    )

    var speedKmh: Double = 0.0
        private set

    var forwardG: Double = 0.0
        private set

    var diagnostics: Diagnostics = Diagnostics()
        private set

    var fusionEnabled: Boolean = true
    var gpsInternalLagSeconds: Double = 1.4

    private var vx: Double = 0.0
    private var vy: Double = 0.0
    private var directionLocked: Boolean = false
    private var pendingCorrectionMps: Double = 0.0

    private var filtAx: Double = 0.0
    private var filtAy: Double = 0.0
    private var biasX: Double = 0.0
    private var biasY: Double = 0.0
    private var lastFwdMps2: Double = 0.0

    private var lastIMUTimestamp: Double = 0.0
    private var lastGPSTimestamp: Double = 0.0
    private var lastGPSSpeedMps: Double = 0.0
    private var prevGPSSpeedMps: Double = 0.0
    private var hasValidGPS: Boolean = false
    private var lowMotionSince: Double? = null
    private var calmCruiseSince: Double? = null
    private var launchUnconfirmedSince: Double? = null

    private var recentDeltaVx: Double = 0.0
    private var recentDeltaVy: Double = 0.0

    private var worldNorthOffsetRad: Double? = null
    private var lastGPSCourseDeg: Double? = null
    private var lastGPSCourseUptime: Double = 0.0
    private var recentTurnRad: Double = 0.0

    private data class AccelSample(val t: Double, val a: Double)
    private val fwdAccelTrace = ArrayList<AccelSample>(300)

    fun reset() {
        speedKmh = 0.0
        forwardG = 0.0
        diagnostics = Diagnostics()
        vx = 0.0
        vy = 0.0
        directionLocked = false
        pendingCorrectionMps = 0.0
        filtAx = 0.0
        filtAy = 0.0
        biasX = 0.0
        biasY = 0.0
        lastFwdMps2 = 0.0
        lastIMUTimestamp = 0.0
        lastGPSTimestamp = 0.0
        lastGPSSpeedMps = 0.0
        prevGPSSpeedMps = 0.0
        hasValidGPS = false
        lowMotionSince = null
        calmCruiseSince = null
        launchUnconfirmedSince = null
        recentDeltaVx = 0.0
        recentDeltaVy = 0.0
        worldNorthOffsetRad = null
        lastGPSCourseDeg = null
        lastGPSCourseUptime = 0.0
        recentTurnRad = 0.0
        fwdAccelTrace.clear()
    }

    fun ingestHorizontalWorldAccel(
        axMps2: Double,
        ayMps2: Double,
        rotationRateMag: Double,
        uptime: Double
    ) {
        diagnostics.imuSampleCount += 1L
        val dt = if (lastIMUTimestamp > 0.0) min(max(uptime - lastIMUTimestamp, 0.0), 0.12) else 0.0
        lastIMUTimestamp = uptime
        if (dt <= 0.0) return

        val lpAlpha = dt / (0.07 + dt)
        filtAx += (axMps2 - filtAx) * lpAlpha
        filtAy += (ayMps2 - filtAy) * lpAlpha

        val corrAx = filtAx - biasX
        val corrAy = filtAy - biasY
        val corrMag = hypot(corrAx, corrAy)

        val isStillSample = corrMag < 0.34 && rotationRateMag < 0.22
        if (isStillSample) {
            if (lowMotionSince == null) lowMotionSince = uptime
        } else {
            lowMotionSince = null
        }

        if (corrMag < 0.42 && rotationRateMag < 0.65) {
            if (calmCruiseSince == null) calmCruiseSince = uptime
        } else {
            calmCruiseSince = null
        }

        val stillDuration = lowMotionSince?.let { uptime - it } ?: 0.0
        val calmDuration = calmCruiseSince?.let { uptime - it } ?: 0.0
        val curSpeed = hypot(vx, vy)

        if (stillDuration > 0.60 && curSpeed < 0.6 && (!hasValidGPS || lastGPSSpeedMps < 1.2)) {
            val biasRate = min(0.06, dt * 0.6)
            biasX += (filtAx - biasX) * biasRate
            biasY += (filtAy - biasY) * biasRate
            biasX = min(max(biasX, -1.2), 1.2)
            biasY = min(max(biasY, -1.2), 1.2)
        }

        val gyroGate = if (curSpeed < 1.8) {
            when {
                rotationRateMag > 2.2 -> 0.0
                rotationRateMag > 1.2 -> (2.2 - rotationRateMag) / 1.0
                else -> 1.0
            }
        } else {
            when {
                rotationRateMag > 5.5 -> 0.0
                rotationRateMag > 3.5 -> (5.5 - rotationRateMag) / 2.0
                else -> 1.0
            }
        }

        val deadband = if (curSpeed < 0.8) 0.34 else 0.18
        var cleanAx = 0.0
        var cleanAy = 0.0
        if (corrMag > deadband && gyroGate > 0.0) {
            val scale = ((corrMag - deadband) / corrMag) * gyroGate
            cleanAx = min(max(corrAx * scale, -10.5), 10.5)
            cleanAy = min(max(corrAy * scale, -10.5), 10.5)
        }

        if (calmDuration > 0.80 && curSpeed > 1.5) {
            val calmFade = max(0.0, 1.0 - (calmDuration - 0.80) / 0.60)
            cleanAx *= calmFade
            cleanAy *= calmFade
        }

        val signedFwd = when {
            curSpeed > 0.35 && directionLocked -> (cleanAx * vx + cleanAy * vy) / curSpeed
            hypot(cleanAx, cleanAy) > 0.05 -> hypot(cleanAx, cleanAy)
            else -> 0.0
        }
        lastFwdMps2 = signedFwd
        diagnostics.lastForwardAccelMps2 = signedFwd
        forwardG = forwardG * 0.65 + (signedFwd / 9.80665) * 0.35
        recordForwardAccel(uptime, signedFwd)

        val decay = max(0.0, 1.0 - dt * 0.8)
        recentDeltaVx = recentDeltaVx * decay + cleanAx * dt
        recentDeltaVy = recentDeltaVy * decay + cleanAy * dt

        val turnDecay = max(0.0, 1.0 - dt * 0.14)
        val activeGyro = max(0.0, rotationRateMag - 0.18)
        recentTurnRad = min(6.28, recentTurnRad * turnDecay + activeGyro * dt)

        if (!fusionEnabled) {
            applyPendingCorrection(dt)
            return
        }

        val prevVx = vx
        val prevVy = vy
        var nextVx = prevVx + cleanAx * dt
        var nextVy = prevVy + cleanAy * dt

        if (curSpeed > 0.25 && (prevVx * nextVx + prevVy * nextVy) < 0.0) {
            nextVx = 0.0
            nextVy = 0.0
            pendingCorrectionMps = 0.0
        }

        var nextSpeed = hypot(nextVx, nextVy)

        if (!directionLocked && curSpeed < 0.35 && nextSpeed >= 0.45) {
            directionLocked = true
            launchUnconfirmedSince = uptime
        }

        val unconfirmedAt = launchUnconfirmedSince
        if (unconfirmedAt != null) {
            if (hasValidGPS && lastGPSSpeedMps > 0.8) {
                launchUnconfirmedSince = null
            } else if (uptime - unconfirmedAt > 3.0 && stillDuration > 0.35) {
                nextVx *= 0.82
                nextVy *= 0.82
                nextSpeed = hypot(nextVx, nextVy)
                if (nextSpeed < 0.25) {
                    nextVx = 0.0
                    nextVy = 0.0
                    nextSpeed = 0.0
                    launchUnconfirmedSince = null
                }
            }
        }

        val gpsDeceleratingOrSlow = !hasValidGPS || lastGPSSpeedMps < 1.2 ||
            (lastGPSSpeedMps < 4.5 && lastGPSSpeedMps <= prevGPSSpeedMps + 0.15)
        val zuptActive = (stillDuration > 0.45 && nextSpeed < 1.6) ||
            (stillDuration > 0.80 && gpsDeceleratingOrSlow && nextSpeed < 3.5)

        diagnostics.isStationaryLocked = zuptActive
        if (zuptActive) {
            pendingCorrectionMps = 0.0
            val bleed = max(0.0, 1.0 - dt * 8.0)
            nextVx *= bleed
            nextVy *= bleed
            nextSpeed = hypot(nextVx, nextVy)
            if (nextSpeed < 0.25) {
                nextVx = 0.0
                nextVy = 0.0
                directionLocked = false
            }
        }

        if (hasValidGPS && (uptime - lastGPSTimestamp) > 4.0 && stillDuration > 0.8) {
            nextVx *= 0.90
            nextVy *= 0.90
        }

        vx = nextVx
        vy = nextVy

        if (!zuptActive) {
            applyPendingCorrection(dt)
        } else {
            val kmh = hypot(vx, vy) * 3.6
            speedKmh = if (kmh < 0.8) 0.0 else kmh
        }
    }

    fun ingestGPSSpeed(
        gpsSpeedMps: Double,
        speedAccuracyMps: Double,
        fixAgeSeconds: Double,
        uptime: Double,
        courseDegrees: Double? = null,
        courseAccuracyDeg: Double = -1.0
    ) {
        val clampedGPS = max(0.0, gpsSpeedMps)
        val curSpeed = hypot(vx, vy)
        diagnostics.preFusionKmh = curSpeed * 3.6

        val validCourseDeg: Double? = if (
            courseDegrees != null &&
            courseDegrees >= 0.0 &&
            courseDegrees <= 360.0 &&
            (courseAccuracyDeg < 0.0 || courseAccuracyDeg <= 25.0)
        ) {
            courseDegrees
        } else {
            null
        }
        val prevCourse = lastGPSCourseDeg
        val courseStepDeg = if (validCourseDeg != null && prevCourse != null && (uptime - lastGPSCourseUptime) <= 3.0) {
            var d = abs(validCourseDeg - prevCourse) % 360.0
            if (d > 180.0) d = 360.0 - d
            d
        } else {
            999.0
        }

        val imuIsUpdating = lastIMUTimestamp > 0.0 && (uptime - lastIMUTimestamp) < 0.25
        if (!fusionEnabled) {
            val target = if (clampedGPS < 0.28) 0.0 else clampedGPS
            if (!hasValidGPS || !imuIsUpdating) {
                setVelocityMagnitude(target)
                pendingCorrectionMps = 0.0
            } else {
                pendingCorrectionMps = target - curSpeed
            }
            diagnostics.targetKmh = target * 3.6
            diagnostics.imuDeltaKmhOverTau = 0.0
            diagnostics.effectiveLagSec = max(0.0, fixAgeSeconds)
            diagnostics.postFusionKmh = hypot(vx, vy) * 3.6
            prevGPSSpeedMps = lastGPSSpeedMps
            lastGPSSpeedMps = clampedGPS
            lastGPSTimestamp = uptime
            recordGPSCourse(validCourseDeg, uptime)
            hasValidGPS = true
            val kmh = hypot(vx, vy) * 3.6
            speedKmh = if (kmh < 0.8) 0.0 else kmh
            return
        }

        if (!hasValidGPS) {
            val initSpeed = if (clampedGPS < 0.28) 0.0 else clampedGPS
            if (curSpeed < 0.35 && initSpeed > 0.0) {
                setVelocityMagnitude(initSpeed)
            }
            diagnostics.targetKmh = initSpeed * 3.6
            diagnostics.imuDeltaKmhOverTau = 0.0
            diagnostics.effectiveLagSec = 0.0
            diagnostics.postFusionKmh = hypot(vx, vy) * 3.6
            prevGPSSpeedMps = clampedGPS
            lastGPSSpeedMps = clampedGPS
            lastGPSTimestamp = uptime
            recordGPSCourse(validCourseDeg, uptime)
            hasValidGPS = true
            val kmh = hypot(vx, vy) * 3.6
            speedKmh = if (kmh < 0.8) 0.0 else kmh
            return
        }

        val gpsDelta = clampedGPS - lastGPSSpeedMps
        val deltaMag = hypot(recentDeltaVx, recentDeltaVy)
        var headingRealigned = false

        if (!directionLocked && clampedGPS >= 1.5) {
            if (deltaMag >= 0.70 && abs(gpsDelta) >= 0.65) {
                val sign = if (gpsDelta >= 0.0) 1.0 else -1.0
                val ux = sign * recentDeltaVx / deltaMag
                val uy = sign * recentDeltaVy / deltaMag
                val mag = max(curSpeed, clampedGPS)
                vx = ux * mag
                vy = uy * mag
                directionLocked = true
            }
        }

        if (validCourseDeg != null && clampedGPS >= 3.0 && courseStepDeg < 18.0 &&
            deltaMag >= 0.75 && abs(gpsDelta) >= 0.70
        ) {
            val sign = if (gpsDelta >= 0.0) 1.0 else -1.0
            val travelAngle = atan2(sign * recentDeltaVy, sign * recentDeltaVx)
            updateWorldNorthOffset(travelAngle, validCourseDeg * PI / 180.0)
        }

        val northOffset = worldNorthOffsetRad
        if (northOffset != null && validCourseDeg != null && clampedGPS >= 2.5) {
            val targetTheta = wrapAngle(northOffset - validCourseDeg * PI / 180.0)
            val speedNow = hypot(vx, vy)
            if (speedNow > 0.25) {
                val curTheta = atan2(vy, vx)
                val angleErr = abs(wrapAngle(targetTheta - curTheta))
                if (angleErr > 0.61) {
                    val weight = if (angleErr > 0.85) 1.0 else 0.75
                    rotateVelocity(targetTheta, weight)
                    directionLocked = true
                    headingRealigned = true
                } else if (angleErr > 0.14) {
                    rotateVelocity(targetTheta, 0.35)
                    directionLocked = true
                }
            }
        }

        if (!headingRealigned && directionLocked && clampedGPS >= 2.0 && deltaMag >= 0.75 && abs(gpsDelta) >= 1.0) {
            val speedNow = hypot(vx, vy)
            if (speedNow > 0.35) {
                val sign = if (gpsDelta >= 0.0) 1.0 else -1.0
                val ex = sign * recentDeltaVx / deltaMag
                val ey = sign * recentDeltaVy / deltaMag
                val cosAlign = (vx * ex + vy * ey) / speedNow
                val isPerpendicularDrift = abs(cosAlign) < 0.45
                val isPersistentOppositeAfterUTurn = cosAlign <= -0.45 &&
                    recentTurnRad >= 1.4 &&
                    gpsDelta >= 1.0 &&
                    clampedGPS > speedNow + 1.0 &&
                    (lastGPSSpeedMps >= prevGPSSpeedMps - 0.1 || gpsDelta >= 1.8)
                if (isPerpendicularDrift || isPersistentOppositeAfterUTurn) {
                    vx = ex * speedNow
                    vy = ey * speedNow
                    headingRealigned = true
                }
            }
        }

        if (headingRealigned) {
            fwdAccelTrace.clear()
            recentTurnRad = 0.0
            if (lastFwdMps2 < 0.0 && gpsDelta > 0.0) {
                lastFwdMps2 = 0.0
                diagnostics.lastForwardAccelMps2 = 0.0
            }
        }

        val tau = effectiveLag(fixAgeSeconds)
        val stillDuration = lowMotionSince?.let { uptime - it } ?: 0.0

        if (stillDuration > 0.65 && curSpeed < 0.35 && clampedGPS < 6.0 && clampedGPS <= lastGPSSpeedMps + 0.35) {
            pendingCorrectionMps = 0.0
            diagnostics.targetKmh = 0.0
            diagnostics.imuDeltaKmhOverTau = 0.0
            diagnostics.effectiveLagSec = tau
            diagnostics.postFusionKmh = 0.0
            prevGPSSpeedMps = lastGPSSpeedMps
            lastGPSSpeedMps = clampedGPS
            lastGPSTimestamp = uptime
            recordGPSCourse(validCourseDeg, uptime)
            speedKmh = 0.0
            return
        }

        val calmDuration = calmCruiseSince?.let { uptime - it } ?: 0.0
        val rawDeltaV = integrateForwardAccel(uptime - tau, uptime)
        val maxAccelDelta = min(7.5, 4.6 * tau)
        val maxBrakeDelta = min(9.5, 6.2 * tau)
        var clampedDeltaV = if (calmDuration > 1.6) {
            0.0
        } else {
            min(max(rawDeltaV, -maxBrakeDelta), maxAccelDelta)
        }
        if (gpsDelta >= 1.0 && clampedDeltaV < 0.0 && lastFwdMps2 > -1.5) {
            clampedDeltaV = 0.0
        }

        val targetSpeed = if (clampedGPS < 0.30 && stillDuration > 0.40 && abs(lastFwdMps2) < 0.45) {
            0.0
        } else {
            max(0.0, clampedGPS + clampedDeltaV)
        }

        val alignedSpeed = hypot(vx, vy)
        var gain = when {
            abs(targetSpeed - alignedSpeed) >= 2.2 -> 0.88
            calmDuration > 1.5 -> 0.85
            abs(lastFwdMps2) > 0.65 -> 0.55
            else -> 0.70
        }
        if (speedAccuracyMps > 2.5) {
            gain *= 0.78
        }

        val residual = (targetSpeed - alignedSpeed) * gain

        if (imuIsUpdating) {
            pendingCorrectionMps = residual
        } else {
            val fallbackSpeed = max(0.0, alignedSpeed + residual)
            setVelocityMagnitude(fallbackSpeed)
            pendingCorrectionMps = 0.0
        }

        diagnostics.targetKmh = targetSpeed * 3.6
        diagnostics.imuDeltaKmhOverTau = clampedDeltaV * 3.6
        diagnostics.effectiveLagSec = tau
        diagnostics.postFusionKmh = hypot(vx, vy) * 3.6

        prevGPSSpeedMps = lastGPSSpeedMps
        lastGPSSpeedMps = clampedGPS
        lastGPSTimestamp = uptime
        recordGPSCourse(validCourseDeg, uptime)
        hasValidGPS = true

        val kmh = hypot(vx, vy) * 3.6
        speedKmh = if (kmh < 0.8) 0.0 else kmh
    }

    private fun applyPendingCorrection(dt: Double) {
        var cur = hypot(vx, vy)
        if (abs(pendingCorrectionMps) > 0.005) {
            val alpha = 1.0 - exp(-dt / 0.14)
            val desiredStep = pendingCorrectionMps * alpha
            val maxStep = 11.0 * dt
            val applied = min(max(desiredStep, -maxStep), maxStep)
            pendingCorrectionMps -= applied
            cur = max(0.0, cur + applied)
            if (cur < 0.22 && lastGPSSpeedMps < 0.40 && abs(pendingCorrectionMps) < 0.2) {
                cur = 0.0
                pendingCorrectionMps = 0.0
                directionLocked = false
            }
            setVelocityMagnitude(cur)
        }
        val kmh = cur * 3.6
        speedKmh = if (kmh < 0.8) 0.0 else kmh
    }

    private fun wrapAngle(rad: Double): Double = atan2(sin(rad), cos(rad))

    private fun recordGPSCourse(courseDeg: Double?, uptime: Double) {
        if (courseDeg != null) {
            lastGPSCourseDeg = courseDeg
            lastGPSCourseUptime = uptime
        }
    }

    private fun updateWorldNorthOffset(travelAngleRad: Double, courseRad: Double) {
        val measuredNorth = wrapAngle(travelAngleRad + courseRad)
        val existing = worldNorthOffsetRad
        worldNorthOffsetRad = if (existing != null) {
            val diff = wrapAngle(measuredNorth - existing)
            val alpha = if (abs(diff) > 0.9) 0.65 else 0.35
            wrapAngle(existing + diff * alpha)
        } else {
            measuredNorth
        }
    }

    private fun rotateVelocity(targetAngle: Double, weight: Double) {
        val cur = hypot(vx, vy)
        if (cur <= 0.12) return
        val curAngle = atan2(vy, vx)
        val err = wrapAngle(targetAngle - curAngle)
        val newAngle = curAngle + err * min(max(weight, 0.0), 1.0)
        vx = cos(newAngle) * cur
        vy = sin(newAngle) * cur
    }

    private fun effectiveLag(fixAge: Double): Double {
        val clampedFixAge = min(max(fixAge, 0.0), 1.5)
        val clampedInternal = min(max(gpsInternalLagSeconds, 0.0), 2.5)
        return clampedFixAge + clampedInternal
    }

    private fun setVelocityMagnitude(targetMag: Double) {
        val mag = max(0.0, targetMag)
        if (mag <= 0.001) {
            vx = 0.0
            vy = 0.0
            return
        }
        val cur = hypot(vx, vy)
        if (cur > 0.12) {
            val ratio = mag / cur
            vx *= ratio
            vy *= ratio
        } else {
            val rMag = hypot(recentDeltaVx, recentDeltaVy)
            if (rMag > 0.2) {
                vx = (recentDeltaVx / rMag) * mag
                vy = (recentDeltaVy / rMag) * mag
            } else {
                vx = mag
                vy = 0.0
            }
        }
    }

    private fun recordForwardAccel(uptime: Double, accelMps2: Double) {
        fwdAccelTrace.add(AccelSample(uptime, accelMps2))
        val cutoff = uptime - 4.5
        if (fwdAccelTrace.size > 280) {
            val idx = fwdAccelTrace.indexOfFirst { it.t >= cutoff }
            if (idx > 0) {
                fwdAccelTrace.subList(0, idx).clear()
            }
        }
    }

    /**
     * Integrates recorded 50 Hz forward acceleration over the trailing [windowSec] seconds (in km/h)
     * for low-latency micro-lead compensation of 4–6 Hz external motor controller telemetry.
     * Returns 0 when IMU fusion is disabled, stationary-locked, or IMU data is stale.
     */
    fun recentForwardDeltaKmh(windowSec: Double, nowUptime: Double): Double {
        if (!fusionEnabled || diagnostics.isStationaryLocked || fwdAccelTrace.isEmpty() ||
            lastIMUTimestamp <= 0.0 || (nowUptime - lastIMUTimestamp) > 0.35
        ) {
            return 0.0
        }
        val w = windowSec.coerceIn(0.0, 1.2)
        if (w <= 0.02) return 0.0
        val deltaKmh = integrateForwardAccel(nowUptime - w, nowUptime) * 3.6
        if (abs(deltaKmh) < 0.35) return 0.0
        return deltaKmh.coerceIn(-18.0, 18.0)
    }

    val latestRawGpsSpeedKmh: Double
        get() = if (hasValidGPS) max(0.0, lastGPSSpeedMps * 3.6) else 0.0

    private fun integrateForwardAccel(startTime: Double, endTime: Double): Double {
        if (endTime <= startTime || fwdAccelTrace.isEmpty()) return 0.0
        var total = 0.0
        var prevT = startTime
        for (sample in fwdAccelTrace) {
            if (sample.t in startTime..endTime) {
                val step = min(max(sample.t - prevT, 0.0), 0.10)
                total += sample.a * step
                prevT = sample.t
            }
        }
        return total
    }
}
