// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// 30 FPS critically-damped display-layer animator for dashboard gauges, progress bars,
/// digital speed readouts, G-meters, and lean arcs.
///
/// Separates raw/fused sensor state from visual presentation so:
/// - Smooth real acceleration tracks in ~70 ms (feels completely instantaneous)
/// - Any abrupt GPS step correction (e.g. exiting a tunnel or +20 km/h jump) glides
///   fluidly across 8–14 frames instead of teleporting the 808px progress bar in 1 frame.
public final class DisplayTelemetryAnimator {
    private var initialized = false
    private var displayedSpeedKmh: Double = 0
    private var speedVelocityKmhPerSec: Double = 0
    private var displayedG: Double = 0
    private var displayedPowerWatts: Double?
    private var displayedLeanDeg: Double = 0
    private var lastTelemetrySource: TelemetrySource?
    private var sourceBlendRemaining: TimeInterval = 0

    /// Natural angular frequency (rad/s) for critically-damped GPS+IMU speed spring (zeta = 1.0 -> zero overshoot).
    /// Used for GPS+IMU & demo modes so abrupt 1 Hz GPS jumps glide smoothly across frames.
    public var speedSpringOmega: Double = 14.5

    /// Physical visual sweep ceiling (km/h per second) for GPS+IMU mode so even a huge tunnel-exit
    /// GPS jump animates smoothly across multiple 30 FPS frames instead of teleporting across the bar.
    public var maxSpeedSlewUpKmhPerSec: Double = 46.0
    public var maxSpeedSlewDownKmhPerSec: Double = 60.0

    /// Low-latency first-order smoothing time constant (seconds) for real-time vehicle BLE speed.
    /// Real Ninebot BLE speed updates at ~6 Hz (~160 ms) in 1 km/h steps: 40 ms reaches ~81% on the first
    /// 15 FPS frame and ~96% on the second frame, eliminating low-speed launch lag while remaining silky.
    public var bleSpeedTau: Double = 0.040

    /// Ultra-crisp first-order smoothing time constant (seconds) for IMU-lead-compensated
    /// external motor controllers (22 ms reaches >95% in 1–2 frames at 15–30 FPS).
    public var externalControllerSpeedTau: Double = 0.022

    /// Motor power smoothing time constants (seconds): rising load vs falling load.
    public var powerAttackTau: Double = 0.035
    public var powerReleaseTau: Double = 0.16

    public init() {}

    public func reset() {
        initialized = false
        displayedSpeedKmh = 0
        speedVelocityKmhPerSec = 0
        displayedG = 0
        displayedPowerWatts = nil
        displayedLeanDeg = 0
        lastTelemetrySource = nil
        sourceBlendRemaining = 0
    }

    /// Advances the display animation by `dt` seconds toward `target` and returns the animated snapshot.
    public func step(target: TelemetrySnapshot, dt rawDt: TimeInterval) -> TelemetrySnapshot {
        let dt = min(max(rawDt, 0.004), 0.12)

        if !initialized {
            initialized = true
            displayedSpeedKmh = max(0, target.speedKmh)
            speedVelocityKmhPerSec = 0
            displayedG = target.longitudinalG
            displayedPowerWatts = target.vehiclePowerWatts
            displayedLeanDeg = target.leanAngleDeg
            lastTelemetrySource = target.telemetrySource
            sourceBlendRemaining = 0
            return target
        }

        let targetSpeed = max(0, target.speedKmh)
        let prevDisplayed = displayedSpeedKmh

        if let prevSource = lastTelemetrySource, prevSource != target.telemetrySource {
            // The previous source's rate of change does not describe the new sample.
            // Keep the displayed speed continuous and start blending toward the new reading.
            speedVelocityKmhPerSec = 0
            // Brief blend only when switching sources with a noticeable jump (e.g. GPS <-> BLE mid-ride).
            if abs(targetSpeed - displayedSpeedKmh) > 2.5 {
                sourceBlendRemaining = 0.22
            } else {
                sourceBlendRemaining = 0
            }
        }
        lastTelemetrySource = target.telemetrySource

        // 1. Speed tracking:
        //    - Real-time vehicle BLE: ultra-fast 25 ms first-order tracking (no 46/60 km/h/s cap!)
        //      so displayed digits & bar stay locked to real wheel speed with ~1 frame visual polish.
        //    - GPS+IMU / Demo / brief source handoff: critically-damped anti-jump spring.
        if target.telemetrySource.isDirectBLE && sourceBlendRemaining <= 0 {
            let tau = target.telemetrySource == .externalController ? externalControllerSpeedTau : bleSpeedTau
            let alpha = 1.0 - exp(-dt / max(0.005, tau))
            displayedSpeedKmh = max(0, displayedSpeedKmh + (targetSpeed - displayedSpeedKmh) * alpha)
            speedVelocityKmhPerSec = (displayedSpeedKmh - prevDisplayed) / dt

            // Crisp zero snap on real-time BLE stop so display drops to 0 immediately.
            if targetSpeed < 0.4 && displayedSpeedKmh < 1.5 {
                displayedSpeedKmh = 0
                speedVelocityKmhPerSec = 0
            }
        } else {
            if sourceBlendRemaining > 0 {
                sourceBlendRemaining = max(0, sourceBlendRemaining - dt)
                if abs(targetSpeed - displayedSpeedKmh) < 1.0 {
                    sourceBlendRemaining = 0
                }
            }

            let error = targetSpeed - displayedSpeedKmh
            let w = speedSpringOmega
            // Exact analytical critically-damped step (unconditionally stable for any dt!)
            let expFactor = exp(-w * dt)
            let c1 = -error
            let c2 = speedVelocityKmhPerSec - w * error
            let newError = -(c1 + c2 * dt) * expFactor
            var proposedSpeed = targetSpeed - newError
            var proposedVel = (c2 - w * (c1 + c2 * dt)) * expFactor

            // Enforce smooth slew ceiling so large discrete GPS jumps sweep across multiple frames
            let delta = proposedSpeed - displayedSpeedKmh
            let maxUp = maxSpeedSlewUpKmhPerSec * dt
            let maxDown = maxSpeedSlewDownKmhPerSec * dt
            if delta > maxUp {
                proposedSpeed = displayedSpeedKmh + maxUp
                proposedVel = maxSpeedSlewUpKmhPerSec
            } else if delta < -maxDown {
                proposedSpeed = displayedSpeedKmh - maxDown
                proposedVel = -maxSpeedSlewDownKmhPerSec
            }

            displayedSpeedKmh = max(0, proposedSpeed)
            speedVelocityKmhPerSec = proposedVel

            // Crisp zero snap when stopped so display never lingers at 1 km/h
            if targetSpeed < 0.6 && displayedSpeedKmh < 0.9 {
                displayedSpeedKmh = 0
                speedVelocityKmhPerSec = 0
            }
        }

        // 2. Smooth exponential tracking for G-meter, motor power & optional lean (~65 ms)
        let gAlpha = 1.0 - exp(-dt / 0.07)
        displayedG += (target.longitudinalG - displayedG) * gAlpha

        if let targetPower = target.vehiclePowerWatts {
            if let currentPower = displayedPowerWatts {
                // Fast attack (~35 ms) when throttle load rises, softer release (~160 ms) when it drops:
                // power "punches" up instantly and the gauge falls back gracefully.
                let tau = targetPower > currentPower ? powerAttackTau : powerReleaseTau
                let pAlpha = 1.0 - exp(-dt / tau)
                displayedPowerWatts = currentPower + (targetPower - currentPower) * pAlpha
            } else {
                displayedPowerWatts = targetPower
            }
        } else {
            displayedPowerWatts = nil
        }

        let leanAlpha = 1.0 - exp(-dt / 0.06)
        displayedLeanDeg += (target.leanAngleDeg - displayedLeanDeg) * leanAlpha

        var out = target
        out.speedKmh = displayedSpeedKmh
        out.longitudinalG = displayedG
        out.vehiclePowerWatts = displayedPowerWatts
        out.leanAngleDeg = displayedLeanDeg
        return out
    }
}
