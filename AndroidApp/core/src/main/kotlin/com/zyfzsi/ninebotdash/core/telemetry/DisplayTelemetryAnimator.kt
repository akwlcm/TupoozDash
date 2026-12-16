// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.telemetry

import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min

/**
 * 30 FPS critically-damped display-layer animator for dashboard gauges, progress bars,
 * digital speed readouts, G-meters, and motor power.
 * Exact 1:1 port of iOS `DisplayTelemetryAnimator.swift`.
 */
class DisplayTelemetryAnimator {
    private var initialized = false
    private var displayedSpeedKmh = 0.0
    private var speedVelocityKmhPerSec = 0.0
    private var displayedG = 0.0
    private var displayedPowerWatts: Double? = null
    private var displayedLeanDeg = 0.0
    private var lastTelemetrySource: TelemetrySource? = null
    private var sourceBlendRemaining = 0.0

    var speedSpringOmega = 14.5
    var maxSpeedSlewUpKmhPerSec = 46.0
    var maxSpeedSlewDownKmhPerSec = 60.0
    var bleSpeedTau = 0.040
    var externalControllerSpeedTau = 0.022
    var powerAttackTau = 0.035
    var powerReleaseTau = 0.16

    fun reset() {
        initialized = false
        displayedSpeedKmh = 0.0
        speedVelocityKmhPerSec = 0.0
        displayedG = 0.0
        displayedPowerWatts = null
        displayedLeanDeg = 0.0
        lastTelemetrySource = null
        sourceBlendRemaining = 0.0
    }

    fun step(target: TelemetrySnapshot, rawDt: Double): TelemetrySnapshot {
        val dt = min(max(rawDt, 0.004), 0.12)

        if (!initialized) {
            initialized = true
            displayedSpeedKmh = max(0.0, target.speedKmh)
            speedVelocityKmhPerSec = 0.0
            displayedG = target.longitudinalG
            displayedPowerWatts = target.vehiclePowerWatts
            displayedLeanDeg = target.leanAngleDeg
            lastTelemetrySource = target.telemetrySource
            sourceBlendRemaining = 0.0
            return target
        }

        val targetSpeed = max(0.0, target.speedKmh)
        val prevDisplayed = displayedSpeedKmh

        val prevSource = lastTelemetrySource
        if (prevSource != null && prevSource != target.telemetrySource) {
            // The previous source's rate of change does not describe the new sample.
            // Keep the displayed speed continuous and start blending toward the new reading.
            speedVelocityKmhPerSec = 0.0
            sourceBlendRemaining = if (abs(targetSpeed - displayedSpeedKmh) > 2.5) 0.22 else 0.0
        }
        lastTelemetrySource = target.telemetrySource

        if (target.telemetrySource.isDirectBLE && sourceBlendRemaining <= 0.0) {
            val tau = if (target.telemetrySource == TelemetrySource.EXTERNAL_CONTROLLER) externalControllerSpeedTau else bleSpeedTau
            val alpha = 1.0 - exp(-dt / max(0.005, tau))
            displayedSpeedKmh = max(0.0, displayedSpeedKmh + (targetSpeed - displayedSpeedKmh) * alpha)
            speedVelocityKmhPerSec = (displayedSpeedKmh - prevDisplayed) / dt
            if (targetSpeed < 0.4 && displayedSpeedKmh < 1.5) {
                displayedSpeedKmh = 0.0
                speedVelocityKmhPerSec = 0.0
            }
        } else {
            if (sourceBlendRemaining > 0.0) {
                sourceBlendRemaining = max(0.0, sourceBlendRemaining - dt)
                if (abs(targetSpeed - displayedSpeedKmh) < 1.0) {
                    sourceBlendRemaining = 0.0
                }
            }

            val error = targetSpeed - displayedSpeedKmh
            val w = speedSpringOmega
            val expFactor = exp(-w * dt)
            val c1 = -error
            val c2 = speedVelocityKmhPerSec - w * error
            val newError = -(c1 + c2 * dt) * expFactor
            var proposedSpeed = targetSpeed - newError
            var proposedVel = (c2 - w * (c1 + c2 * dt)) * expFactor

            val delta = proposedSpeed - displayedSpeedKmh
            val maxUp = maxSpeedSlewUpKmhPerSec * dt
            val maxDown = maxSpeedSlewDownKmhPerSec * dt
            if (delta > maxUp) {
                proposedSpeed = displayedSpeedKmh + maxUp
                proposedVel = maxSpeedSlewUpKmhPerSec
            } else if (delta < -maxDown) {
                proposedSpeed = displayedSpeedKmh - maxDown
                proposedVel = -maxSpeedSlewDownKmhPerSec
            }

            displayedSpeedKmh = max(0.0, proposedSpeed)
            speedVelocityKmhPerSec = proposedVel

            if (targetSpeed < 0.6 && displayedSpeedKmh < 0.9) {
                displayedSpeedKmh = 0.0
                speedVelocityKmhPerSec = 0.0
            }
        }

        val gAlpha = 1.0 - exp(-dt / 0.07)
        displayedG += (target.longitudinalG - displayedG) * gAlpha

        val targetPower = target.vehiclePowerWatts
        if (targetPower != null) {
            val curPower = displayedPowerWatts
            displayedPowerWatts = if (curPower != null) {
                val tau = if (targetPower > curPower) powerAttackTau else powerReleaseTau
                val pAlpha = 1.0 - exp(-dt / tau)
                curPower + (targetPower - curPower) * pAlpha
            } else {
                targetPower
            }
        } else {
            displayedPowerWatts = null
        }

        val leanAlpha = 1.0 - exp(-dt / 0.06)
        displayedLeanDeg += (target.leanAngleDeg - displayedLeanDeg) * leanAlpha

        return target.copy(
            speedKmh = displayedSpeedKmh,
            longitudinalG = displayedG,
            vehiclePowerWatts = displayedPowerWatts,
            leanAngleDeg = displayedLeanDeg
        )
    }
}
