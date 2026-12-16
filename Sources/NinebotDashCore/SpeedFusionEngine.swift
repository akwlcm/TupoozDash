// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Delay-compensated 50 Hz 2D horizontal IMU + 1 Hz GNSS speed fusion engine.
///
/// Key design principles:
/// 1. **Magnetometer-free 2D horizontal inertial velocity `(vx, vy)`** in CoreMotion's
///    gyro-stabilized horizontal plane (`.xArbitraryZVertical`). Immune to electric scooter
///    motor/battery magnetic interference and works in any phone mount/pocket orientation.
/// 2. **Zero launch deadlock + riding-aware gyro gate**: Integrates 2D acceleration directly
///    from 0 km/h without waiting for GPS `course`, uses a strict hand-pickup rotation gate
///    when parked (< 6.5 km/h), and relaxes the gate once riding so full-throttle handlebar
///    vibrations/bumps never cut out IMU acceleration.
/// 3. **Overshoot-proof Smith Predictor (`v_target = v_gps + ∫_{t-τ}^{t} a_fwd dt`)**:
///    Computes real-time target speed directly from incoming GNSS Doppler speed plus the
///    actual IMU forward velocity change over the last `τ` seconds (`fixAge + gpsInternalLag`).
///    This eliminates double-counted historical error overshoots (e.g. sudden 26 -> 45+ jumps)
///    while preserving ~100 ms responsiveness.
/// 4. **Smooth 50 Hz GPS Correction Slew**: Never teleports speed on a 1 Hz GPS tick —
///    instead bleeds any residual GPS correction smoothly at 50 Hz (~0.25s time constant,
///    rate-limited to physical acceleration bounds) so speed climbs and settles naturally.
/// 5. **Braking Zero-Crossing Clamp + ZUPT + Online Bias Calibration**: Hard stops clamp cleanly
///    at 0 km/h without reverse bounce and hold 0 while lagged iOS GPS finishes coasting down.
public final class SpeedFusionEngine {
    /// Current best-estimate speed in km/h (smoothly updated at 50 Hz).
    public private(set) var speedKmh: Double = 0

    /// Filtered signed longitudinal acceleration along travel direction in g (+accel, -brake).
    public private(set) var forwardG: Double = 0

    /// Latest diagnostic telemetry from the last GPS fusion step.
    public struct Diagnostics: Sendable {
        public var preFusionKmh: Double = 0
        public var postFusionKmh: Double = 0
        public var targetKmh: Double = 0
        public var imuDeltaKmhOverTau: Double = 0
        public var effectiveLagSec: Double = 0
        public var lastForwardAccelMps2: Double = 0
        public var imuSampleCount: UInt64 = 0
        public var isStationaryLocked: Bool = false
    }

    public private(set) var diagnostics = Diagnostics()

    /// Enables 50 Hz IMU prediction + Smith Predictor; when false, behaves as direct low-lag GPS.
    public var fusionEnabled: Bool = true

    /// Assumed iOS CoreLocation internal velocity filter group delay (seconds).
    /// Tunable in UI: 0.8s (light), 1.4s (recommended default), 2.0s (aggressive).
    public var gpsInternalLagSeconds: Double = 1.4

    // 2D velocity in gyro-stabilized horizontal world plane (m/s)
    private var vx: Double = 0
    private var vy: Double = 0
    private var directionLocked: Bool = false

    // Pending GPS residual velocity correction (m/s), smoothly bled at 50 Hz so 1 Hz GPS
    // ticks never cause a jarring single-frame jump.
    private var pendingCorrectionMps: Double = 0

    // Filtered horizontal acceleration & online zero-velocity bias (m/s²)
    private var filtAx: Double = 0
    private var filtAy: Double = 0
    private var biasX: Double = 0
    private var biasY: Double = 0
    private var lastFwdMps2: Double = 0

    // Timestamps & motion state
    private var lastIMUTimestamp: TimeInterval = 0
    private var lastGPSTimestamp: TimeInterval = 0
    private var lastGPSSpeedMps: Double = 0
    private var prevGPSSpeedMps: Double = 0
    private var hasValidGPS: Bool = false
    private var lowMotionSince: TimeInterval?
    private var calmCruiseSince: TimeInterval?
    private var launchUnconfirmedSince: TimeInterval?

    // Short-window acceleration integral for auto-aligning direction if app opens mid-cruise
    private var recentDeltaVx: Double = 0
    private var recentDeltaVy: Double = 0

    // Learned true-North azimuth offset in the arbitrary horizontal IMU plane (radians):
    //   theta_travel = wrapAngle(worldNorthOffsetRad - courseRad)
    // Allows instant heading re-alignment after leaning turns without needing a magnetometer.
    private var worldNorthOffsetRad: Double?
    private var lastGPSCourseDeg: Double?
    private var lastGPSCourseUptime: TimeInterval = 0
    // Decaying integrated gyro turn magnitude (rad) so course-free 180° reversal only fires after an actual turn
    // and never misclassifies straight-line hard braking right after a lagged GPS rise.
    private var recentTurnRad: Double = 0

    // 4-second ring buffer of (uptime, signedForwardAccelMps2) for stateless overshoot-proof Smith Predictor
    private var fwdAccelTrace: [(t: TimeInterval, a: Double)] = []

    public init() {}

    public func reset() {
        speedKmh = 0
        forwardG = 0
        diagnostics = Diagnostics()
        vx = 0
        vy = 0
        directionLocked = false
        pendingCorrectionMps = 0
        filtAx = 0
        filtAy = 0
        biasX = 0
        biasY = 0
        lastFwdMps2 = 0
        lastIMUTimestamp = 0
        lastGPSTimestamp = 0
        lastGPSSpeedMps = 0
        prevGPSSpeedMps = 0
        hasValidGPS = false
        lowMotionSince = nil
        calmCruiseSince = nil
        launchUnconfirmedSince = nil
        recentDeltaVx = 0
        recentDeltaVy = 0
        worldNorthOffsetRad = nil
        lastGPSCourseDeg = nil
        lastGPSCourseUptime = 0
        recentTurnRad = 0
        fwdAccelTrace.removeAll()
    }

    /// Feeds a 50 Hz gravity-removed horizontal acceleration sample `(ax, ay)` (m/s²) in the
    /// gyro-stabilized horizontal plane together with total gyro angular speed `rotationRateMag` (rad/s).
    public func ingestHorizontalWorldAccel(
        axMps2: Double,
        ayMps2: Double,
        rotationRateMag: Double,
        uptime: TimeInterval
    ) {
        diagnostics.imuSampleCount &+= 1
        let dt = lastIMUTimestamp > 0 ? min(max(uptime - lastIMUTimestamp, 0.0), 0.12) : 0.0
        lastIMUTimestamp = uptime
        guard dt > 0 else { return }

        // 1. Low-pass filter raw horizontal accel (tau ~ 0.07s) to suppress handlebar motor buzz
        //    while keeping real throttle / braking response under ~80 ms.
        let lpAlpha = dt / (0.07 + dt)
        filtAx += (axMps2 - filtAx) * lpAlpha
        filtAy += (ayMps2 - filtAy) * lpAlpha

        // Subtract learned static horizontal bias
        let corrAx = filtAx - biasX
        let corrAy = filtAy - biasY
        let corrMag = hypot(corrAx, corrAy)

        // 2. Stationary & calm-cruise detectors
        let isStillSample = corrMag < 0.34 && rotationRateMag < 0.22
        if isStillSample {
            if lowMotionSince == nil { lowMotionSince = uptime }
        } else {
            lowMotionSince = nil
        }

        if corrMag < 0.42 && rotationRateMag < 0.65 {
            if calmCruiseSince == nil { calmCruiseSince = uptime }
        } else {
            calmCruiseSince = nil
        }

        let stillDuration = lowMotionSince.map { uptime - $0 } ?? 0
        let calmDuration = calmCruiseSince.map { uptime - $0 } ?? 0
        let curSpeed = hypot(vx, vy)

        // Online bias learning only when truly parked (still > 0.6s and speed near zero)
        if stillDuration > 0.60 && curSpeed < 0.6 && (!hasValidGPS || lastGPSSpeedMps < 1.2) {
            let biasRate = min(0.06, dt * 0.6)
            biasX += (filtAx - biasX) * biasRate
            biasY += (filtAy - biasY) * biasRate
            biasX = min(max(biasX, -1.2), 1.2)
            biasY = min(max(biasY, -1.2), 1.2)
        }

        // 3. Riding-aware gyro gate:
        //    - When parked/slow (< 6.5 km/h), reject phone-in-hand pickup shakes (> 1.2–2.2 rad/s)
        //    - Once riding (>= 6.5 km/h), relax to 3.5–5.5 rad/s so full-throttle bumps & quick leans
        //      never drop IMU acceleration!
        let gyroGate: Double
        if curSpeed < 1.8 {
            if rotationRateMag > 2.2 {
                gyroGate = 0.0
            } else if rotationRateMag > 1.2 {
                gyroGate = (2.2 - rotationRateMag) / 1.0
            } else {
                gyroGate = 1.0
            }
        } else {
            if rotationRateMag > 5.5 {
                gyroGate = 0.0
            } else if rotationRateMag > 3.5 {
                gyroGate = (5.5 - rotationRateMag) / 2.0
            } else {
                gyroGate = 1.0
            }
        }

        // Adaptive deadband: slightly stricter from standstill to ignore parked micro-bumps,
        // lighter once moving so gentle throttle/braking responds immediately.
        let deadband = curSpeed < 0.8 ? 0.34 : 0.18
        var cleanAx = 0.0
        var cleanAy = 0.0
        if corrMag > deadband && gyroGate > 0 {
            let scale = ((corrMag - deadband) / corrMag) * gyroGate
            cleanAx = min(max(corrAx * scale, -10.5), 10.5)
            cleanAy = min(max(corrAy * scale, -10.5), 10.5)
        }

        // Suppress steady-cruise tiny pitch/mount bias integration so calm cruising never leaks downward.
        if calmDuration > 0.80 && curSpeed > 1.5 {
            let calmFade = max(0.0, 1.0 - (calmDuration - 0.80) / 0.60)
            cleanAx *= calmFade
            cleanAy *= calmFade
        }

        // Track signed forward acceleration for dashboard G-meter & Smith Predictor integral
        let signedFwd: Double
        if curSpeed > 0.35 && directionLocked {
            signedFwd = (cleanAx * vx + cleanAy * vy) / curSpeed
        } else if hypot(cleanAx, cleanAy) > 0.05 {
            signedFwd = hypot(cleanAx, cleanAy)
        } else {
            signedFwd = 0
        }
        lastFwdMps2 = signedFwd
        diagnostics.lastForwardAccelMps2 = signedFwd
        forwardG = forwardG * 0.65 + (signedFwd / 9.80665) * 0.35
        recordForwardAccel(uptime: uptime, accelMps2: signedFwd)

        // Accumulate short-term acceleration vector for mid-cruise direction locking
        let decay = max(0, 1.0 - dt * 0.8)
        recentDeltaVx = recentDeltaVx * decay + cleanAx * dt
        recentDeltaVy = recentDeltaVy * decay + cleanAy * dt

        // Track recent cumulative turn angle (deadbanding straight-line handlebar micro-vibration)
        let turnDecay = max(0.0, 1.0 - dt * 0.14)
        let activeGyro = max(0.0, rotationRateMag - 0.18)
        recentTurnRad = min(6.28, recentTurnRad * turnDecay + activeGyro * dt)

        guard fusionEnabled else {
            // Even in direct GPS mode, smoothly bleed any pending GPS correction at 50 Hz
            applyPendingCorrection(dt: dt)
            return
        }

        // 4. Integrate 2D horizontal velocity vector directly (works immediately from 0 km/h!)
        let prevVx = vx
        let prevVy = vy
        var nextVx = prevVx + cleanAx * dt
        var nextVy = prevVy + cleanAy * dt

        // Braking zero-crossing clamp: hard braking stops cleanly at 0 without reverse bounce
        if curSpeed > 0.25 && (prevVx * nextVx + prevVy * nextVy) < 0 {
            nextVx = 0
            nextVy = 0
            pendingCorrectionMps = 0
        }

        var nextSpeed = hypot(nextVx, nextVy)

        // Launching organically from rest locks travel direction automatically
        if !directionLocked && curSpeed < 0.35 && nextSpeed >= 0.45 {
            directionLocked = true
            launchUnconfirmedSince = uptime
        }

        // Guard against isolated hand-swing while parked (no GPS rise within 3.0s)
        if let unconfirmedAt = launchUnconfirmedSince {
            if hasValidGPS && lastGPSSpeedMps > 0.8 {
                launchUnconfirmedSince = nil
            } else if uptime - unconfirmedAt > 3.0 && stillDuration > 0.35 {
                nextVx *= 0.82
                nextVy *= 0.82
                nextSpeed = hypot(nextVx, nextVy)
                if nextSpeed < 0.25 {
                    nextVx = 0
                    nextVy = 0
                    nextSpeed = 0
                    launchUnconfirmedSince = nil
                }
            }
        }

        // 5. ZUPT (Zero-Velocity Update): instant clean stop detection even while iOS GPS coasts
        let gpsDeceleratingOrSlow = !hasValidGPS || lastGPSSpeedMps < 1.2 || (lastGPSSpeedMps < 4.5 && lastGPSSpeedMps <= prevGPSSpeedMps + 0.15)
        let zuptActive = (stillDuration > 0.45 && nextSpeed < 1.6)
            || (stillDuration > 0.80 && gpsDeceleratingOrSlow && nextSpeed < 3.5)

        diagnostics.isStationaryLocked = zuptActive
        if zuptActive {
            pendingCorrectionMps = 0
            let bleed = max(0, 1.0 - dt * 8.0)
            nextVx *= bleed
            nextVy *= bleed
            nextSpeed = hypot(nextVx, nextVy)
            if nextSpeed < 0.25 {
                nextVx = 0
                nextVy = 0
                nextSpeed = 0
                directionLocked = false
            }
        }

        // Safety decay if GPS hasn't reported in > 4s (tunnel / lost signal)
        if hasValidGPS && (uptime - lastGPSTimestamp) > 4.0 && stillDuration > 0.8 {
            nextVx *= 0.90
            nextVy *= 0.90
            nextSpeed = hypot(nextVx, nextVy)
        }

        vx = nextVx
        vy = nextVy

        // 6. Smoothly bleed any pending 1 Hz GPS residual correction at 50 Hz (zero step jumps!)
        if !zuptActive {
            applyPendingCorrection(dt: dt)
        } else {
            let kmh = hypot(vx, vy) * 3.6
            speedKmh = kmh < 0.8 ? 0.0 : kmh
        }
    }

    /// Backwards-compatible wrapper for world East/North acceleration callers.
    public func ingestWorldHorizontalAccel(
        eastMps2: Double,
        northMps2: Double,
        travelHeadingDeg: Double?,
        uptime: TimeInterval
    ) {
        ingestHorizontalWorldAccel(
            axMps2: eastMps2,
            ayMps2: northMps2,
            rotationRateMag: 0.0,
            uptime: uptime
        )
    }

    /// Anchors the 2D velocity estimator with a fresh GNSS speed fix using a stateless,
    /// overshoot-proof Smith Predictor (`v_target = max(0, v_gps + ∫_{t-τ}^{t} a_fwd dt)`)
    /// and schedules smooth 50 Hz residual slew so 1 Hz GPS ticks NEVER cause sudden jumps.
    public func ingestGPSSpeed(
        gpsSpeedMps: Double,
        speedAccuracyMps: Double,
        fixAgeSeconds: TimeInterval,
        uptime: TimeInterval,
        courseDegrees: Double? = nil,
        courseAccuracyDeg: Double = -1.0
    ) {
        let clampedGPS = max(0, gpsSpeedMps)
        let curSpeed = hypot(vx, vy)
        diagnostics.preFusionKmh = curSpeed * 3.6

        let validCourseDeg: Double?
        if let c = courseDegrees, c >= 0, c <= 360, (courseAccuracyDeg < 0 || courseAccuracyDeg <= 25.0) {
            validCourseDeg = c
        } else {
            validCourseDeg = nil
        }
        let courseStepDeg: Double
        if let c = validCourseDeg, let prevC = lastGPSCourseDeg, (uptime - lastGPSCourseUptime) <= 3.0 {
            var d = abs(c - prevC).truncatingRemainder(dividingBy: 360.0)
            if d > 180.0 { d = 360.0 - d }
            courseStepDeg = d
        } else {
            courseStepDeg = 999.0
        }

        let imuIsUpdating = lastIMUTimestamp > 0 && (uptime - lastIMUTimestamp) < 0.25
        if !fusionEnabled {
            let target = clampedGPS < 0.28 ? 0.0 : clampedGPS
            if !hasValidGPS || !imuIsUpdating {
                setVelocityMagnitude(target)
                pendingCorrectionMps = 0
            } else {
                pendingCorrectionMps = target - curSpeed
            }
            diagnostics.targetKmh = target * 3.6
            diagnostics.imuDeltaKmhOverTau = 0
            diagnostics.effectiveLagSec = max(0, fixAgeSeconds)
            diagnostics.postFusionKmh = hypot(vx, vy) * 3.6
            prevGPSSpeedMps = lastGPSSpeedMps
            lastGPSSpeedMps = clampedGPS
            lastGPSTimestamp = uptime
            recordGPSCourse(validCourseDeg, uptime: uptime)
            hasValidGPS = true
            let kmh = hypot(vx, vy) * 3.6
            speedKmh = kmh < 0.8 ? 0.0 : kmh
            return
        }

        // First-ever valid GPS fix initializes magnitude cleanly
        if !hasValidGPS {
            let initSpeed = clampedGPS < 0.28 ? 0.0 : clampedGPS
            if curSpeed < 0.35 && initSpeed > 0 {
                setVelocityMagnitude(initSpeed)
            }
            diagnostics.targetKmh = initSpeed * 3.6
            diagnostics.imuDeltaKmhOverTau = 0
            diagnostics.effectiveLagSec = 0
            diagnostics.postFusionKmh = hypot(vx, vy) * 3.6
            prevGPSSpeedMps = clampedGPS
            lastGPSSpeedMps = clampedGPS
            lastGPSTimestamp = uptime
            recordGPSCourse(validCourseDeg, uptime: uptime)
            hasValidGPS = true
            let kmh = hypot(vx, vy) * 3.6
            speedKmh = kmh < 0.8 ? 0.0 : kmh
            return
        }

        // Auto-align 2D direction if the app was opened mid-cruise with unknown direction
        let gpsDelta = clampedGPS - lastGPSSpeedMps
        let deltaMag = hypot(recentDeltaVx, recentDeltaVy)
        var headingRealigned = false

        if !directionLocked && clampedGPS >= 1.5 {
            if deltaMag >= 0.70 && abs(gpsDelta) >= 0.65 {
                let sign: Double = gpsDelta >= 0 ? 1.0 : -1.0
                let ux = sign * recentDeltaVx / deltaMag
                let uy = sign * recentDeltaVy / deltaMag
                let mag = max(curSpeed, clampedGPS)
                vx = ux * mag
                vy = uy * mag
                directionLocked = true
            }
        }

        // Calibrate magnetometer-free world-North offset on straight-line accel/decel segments
        if let c = validCourseDeg, clampedGPS >= 3.0, courseStepDeg < 18.0,
           deltaMag >= 0.75, abs(gpsDelta) >= 0.70 {
            let sign: Double = gpsDelta >= 0 ? 1.0 : -1.0
            let travelAngle = atan2(sign * recentDeltaVy, sign * recentDeltaVx)
            updateWorldNorthOffset(travelAngleRad: travelAngle, courseRad: c * .pi / 180.0)
        }

        // Align 2D velocity heading to live GNSS road course after leaning turns
        if let northOffset = worldNorthOffsetRad, let c = validCourseDeg, clampedGPS >= 2.5 {
            let targetTheta = wrapAngle(northOffset - c * .pi / 180.0)
            let speedNow = hypot(vx, vy)
            if speedNow > 0.25 {
                let curTheta = atan2(vy, vx)
                let angleErr = abs(wrapAngle(targetTheta - curTheta))
                if angleErr > 0.61 {
                    let weight = angleErr > 0.85 ? 1.0 : 0.75
                    rotateVelocity(toAngle: targetTheta, weight: weight)
                    directionLocked = true
                    headingRealigned = true
                } else if angleErr > 0.14 {
                    rotateVelocity(toAngle: targetTheta, weight: 0.35)
                    directionLocked = true
                }
            }
        }

        // Course-free fallback: detect severe heading drift (e.g. 90°/180° turn without valid course)
        // while never mistaking straight-line hard braking for a heading flip.
        if !headingRealigned && directionLocked && clampedGPS >= 2.0 && deltaMag >= 0.75 && abs(gpsDelta) >= 1.0 {
            let speedNow = hypot(vx, vy)
            if speedNow > 0.35 {
                let sign: Double = gpsDelta >= 0 ? 1.0 : -1.0
                let ex = sign * recentDeltaVx / deltaMag
                let ey = sign * recentDeltaVy / deltaMag
                let cosAlign = (vx * ex + vy * ey) / speedNow
                let isPerpendicularDrift = abs(cosAlign) < 0.45
                let isPersistentOppositeAfterUTurn = cosAlign <= -0.45
                    && recentTurnRad >= 1.4
                    && gpsDelta >= 1.0
                    && clampedGPS > speedNow + 1.0
                    && (lastGPSSpeedMps >= prevGPSSpeedMps - 0.1 || gpsDelta >= 1.8)
                if isPerpendicularDrift || isPersistentOppositeAfterUTurn {
                    vx = ex * speedNow
                    vy = ey * speedNow
                    headingRealigned = true
                }
            }
        }

        if headingRealigned {
            fwdAccelTrace.removeAll()
            recentTurnRad = 0
            if lastFwdMps2 < 0 && gpsDelta > 0 {
                lastFwdMps2 = 0
                diagnostics.lastForwardAccelMps2 = 0
            }
        }

        let tau = effectiveLag(fixAge: fixAgeSeconds)
        let stillDuration = lowMotionSince.map { uptime - $0 } ?? 0

        // If ZUPT already proved the scooter is dead stopped, ignore stale coasting GPS
        if stillDuration > 0.65 && curSpeed < 0.35 && clampedGPS < 6.0 && clampedGPS <= lastGPSSpeedMps + 0.35 {
            pendingCorrectionMps = 0
            diagnostics.targetKmh = 0
            diagnostics.imuDeltaKmhOverTau = 0
            diagnostics.effectiveLagSec = tau
            diagnostics.postFusionKmh = 0
            prevGPSSpeedMps = lastGPSSpeedMps
            lastGPSSpeedMps = clampedGPS
            lastGPSTimestamp = uptime
            recordGPSCourse(validCourseDeg, uptime: uptime)
            speedKmh = 0
            return
        }

        // Stateless overshoot-proof Smith Predictor target:
        //   v_target(t) = max(0, v_gps + ∫_{t-τ}^{t} a_fwd(u) du)
        // Because it uses ONLY the true IMU acceleration integral over the last `tau` seconds,
        // it can NEVER double-count stale historical errors or overshoot 26 -> 45+ on full throttle!
        let calmDuration = calmCruiseSince.map { uptime - $0 } ?? 0
        let rawDeltaV = integrateForwardAccel(from: uptime - tau, to: uptime)
        // Bound physical velocity delta over tau (realistic e-motorcycle max accel/braking)
        let maxAccelDelta = min(7.5, 4.6 * tau)
        let maxBrakeDelta = min(9.5, 6.2 * tau)
        var clampedDeltaV = calmDuration > 1.6
            ? 0.0
            : min(max(rawDeltaV, -maxBrakeDelta), maxAccelDelta)
        // Trend-conflict guard: when GPS is clearly accelerating (+1.0 m/s ≈ +3.6 km/h) and IMU is not
        // in genuine hard braking (< -1.5 m/s²), never let misaligned negative ΔIMU drag target below GPS.
        if gpsDelta >= 1.0 && clampedDeltaV < 0 && lastFwdMps2 > -1.5 {
            clampedDeltaV = 0.0
        }

        let targetSpeed: Double
        if clampedGPS < 0.30 && stillDuration > 0.40 && abs(lastFwdMps2) < 0.45 {
            targetSpeed = 0.0
        } else {
            targetSpeed = max(0.0, clampedGPS + clampedDeltaV)
        }

        // Compute residual between target and current IMU velocity; trust GNSS strongly when calm
        // or catching up from a large lag/turn residual, moderately when actively accelerating/braking,
        // and slightly softer when GPS speedAccuracy is poor.
        let alignedSpeed = hypot(vx, vy)
        var gain: Double
        if abs(targetSpeed - alignedSpeed) >= 2.2 {
            gain = 0.88
        } else if calmDuration > 1.5 {
            gain = 0.85
        } else if abs(lastFwdMps2) > 0.65 {
            gain = 0.55
        } else {
            gain = 0.70
        }
        if speedAccuracyMps > 2.5 {
            gain *= 0.78
        }

        let residual = (targetSpeed - alignedSpeed) * gain

        // Schedule residual for smooth 50 Hz slew (NO single-frame jump!)
        // If IMU hasn't ticked recently (e.g. device without IMU), fall back to gentle immediate step.
        if imuIsUpdating {
            pendingCorrectionMps = residual
        } else {
            let fallbackSpeed = max(0, alignedSpeed + residual)
            setVelocityMagnitude(fallbackSpeed)
            pendingCorrectionMps = 0
        }

        diagnostics.targetKmh = targetSpeed * 3.6
        diagnostics.imuDeltaKmhOverTau = clampedDeltaV * 3.6
        diagnostics.effectiveLagSec = tau
        diagnostics.postFusionKmh = hypot(vx, vy) * 3.6

        prevGPSSpeedMps = lastGPSSpeedMps
        lastGPSSpeedMps = clampedGPS
        lastGPSTimestamp = uptime
        recordGPSCourse(validCourseDeg, uptime: uptime)
        hasValidGPS = true

        let kmh = hypot(vx, vy) * 3.6
        speedKmh = kmh < 0.8 ? 0.0 : kmh
    }

    // MARK: - Helpers

    /// Smoothly bleeds `pendingCorrectionMps` into `(vx, vy)` at 50 Hz with a physically smooth
    /// exponential time constant (`0.14s`) and acceleration-rate ceiling (`11.0 m/s²` ≈ 40 km/h/s)
    /// so GPS corrections feel fluid and catch up briskly without abrupt jumps.
    private func applyPendingCorrection(dt: TimeInterval) {
        var cur = hypot(vx, vy)
        if abs(pendingCorrectionMps) > 0.005 {
            let alpha = 1.0 - exp(-dt / 0.14)
            let desiredStep = pendingCorrectionMps * alpha
            let maxStep = 11.0 * dt
            let applied = min(max(desiredStep, -maxStep), maxStep)
            pendingCorrectionMps -= applied
            cur = max(0.0, cur + applied)
            if cur < 0.22 && lastGPSSpeedMps < 0.40 && abs(pendingCorrectionMps) < 0.2 {
                cur = 0
                pendingCorrectionMps = 0
                directionLocked = false
            }
            setVelocityMagnitude(cur)
        }
        let kmh = cur * 3.6
        speedKmh = kmh < 0.8 ? 0.0 : kmh
    }

    private func wrapAngle(_ rad: Double) -> Double {
        atan2(sin(rad), cos(rad))
    }

    private func recordGPSCourse(_ courseDeg: Double?, uptime: TimeInterval) {
        if let courseDeg {
            lastGPSCourseDeg = courseDeg
            lastGPSCourseUptime = uptime
        }
    }

    private func updateWorldNorthOffset(travelAngleRad: Double, courseRad: Double) {
        let measuredNorth = wrapAngle(travelAngleRad + courseRad)
        if let existing = worldNorthOffsetRad {
            let diff = wrapAngle(measuredNorth - existing)
            let alpha = abs(diff) > 0.9 ? 0.65 : 0.35
            worldNorthOffsetRad = wrapAngle(existing + diff * alpha)
        } else {
            worldNorthOffsetRad = measuredNorth
        }
    }

    private func rotateVelocity(toAngle targetAngle: Double, weight: Double) {
        let cur = hypot(vx, vy)
        guard cur > 0.12 else { return }
        let curAngle = atan2(vy, vx)
        let err = wrapAngle(targetAngle - curAngle)
        let newAngle = curAngle + err * min(max(weight, 0.0), 1.0)
        vx = cos(newAngle) * cur
        vy = sin(newAngle) * cur
    }

    private func effectiveLag(fixAge: TimeInterval) -> Double {
        let clampedFixAge = min(max(fixAge, 0), 1.5)
        let clampedInternal = min(max(gpsInternalLagSeconds, 0), 2.5)
        return clampedFixAge + clampedInternal
    }

    private func setVelocityMagnitude(_ targetMag: Double) {
        let mag = max(0, targetMag)
        if mag <= 0.001 {
            vx = 0
            vy = 0
            return
        }
        let cur = hypot(vx, vy)
        if cur > 0.12 {
            let ratio = mag / cur
            vx *= ratio
            vy *= ratio
        } else {
            let rMag = hypot(recentDeltaVx, recentDeltaVy)
            if rMag > 0.2 {
                vx = (recentDeltaVx / rMag) * mag
                vy = (recentDeltaVy / rMag) * mag
            } else {
                vx = mag
                vy = 0
            }
        }
    }

    private func recordForwardAccel(uptime: TimeInterval, accelMps2: Double) {
        fwdAccelTrace.append((t: uptime, a: accelMps2))
        let cutoff = uptime - 4.5
        if fwdAccelTrace.count > 280, let idx = fwdAccelTrace.firstIndex(where: { $0.t >= cutoff }), idx > 0 {
            fwdAccelTrace.removeFirst(idx)
        }
    }

    /// Integrates recorded 50 Hz forward acceleration over the trailing `windowSec` seconds (in km/h)
    /// for low-latency micro-lead compensation of 4–6 Hz external motor controller telemetry.
    /// Returns 0 when IMU fusion is disabled, stationary-locked, or IMU data is stale.
    public func recentForwardDeltaKmh(windowSec: TimeInterval, nowUptime: TimeInterval) -> Double {
        guard fusionEnabled,
              !diagnostics.isStationaryLocked,
              !fwdAccelTrace.isEmpty,
              lastIMUTimestamp > 0,
              (nowUptime - lastIMUTimestamp) <= 0.35 else {
            return 0
        }
        let w = min(max(windowSec, 0.0), 1.2)
        guard w > 0.02 else { return 0 }
        let deltaKmh = integrateForwardAccel(from: nowUptime - w, to: nowUptime) * 3.6
        if abs(deltaKmh) < 0.35 { return 0 }
        return min(max(deltaKmh, -18.0), 18.0)
    }

    /// Latest raw GNSS speed in km/h (0 if no valid GPS fix yet), used for diagnostic comparison.
    public var latestRawGpsSpeedKmh: Double {
        hasValidGPS ? max(0, lastGPSSpeedMps * 3.6) : 0
    }

    /// Integrates recorded 50 Hz forward acceleration over `[startTime, endTime]`.
    private func integrateForwardAccel(from startTime: TimeInterval, to endTime: TimeInterval) -> Double {
        guard endTime > startTime, !fwdAccelTrace.isEmpty else { return 0 }
        var total = 0.0
        var prevT = startTime
        for sample in fwdAccelTrace where sample.t >= startTime && sample.t <= endTime {
            let step = min(max(sample.t - prevT, 0), 0.10)
            total += sample.a * step
            prevT = sample.t
        }
        return total
    }
}
