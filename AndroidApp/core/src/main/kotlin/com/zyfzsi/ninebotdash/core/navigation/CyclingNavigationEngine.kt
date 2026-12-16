// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.navigation

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

data class NavigationTileAlignment(
    val zoom: Int,
    val centerWorldPx: GeoCoordMath.MercatorPixel,
    val token: Int,
    val tileSizePx: Int = 512
)

/**
 * Real-time cycling turn-by-turn matcher, step progressor, off-route detector, and unified Mercator projector.
 * Algorithmic twin of Swift `CyclingNavigationEngine.swift`.
 */
class CyclingNavigationEngine {
    data class UpdateOutput(
        val hudState: NavigationHUDState,
        val shouldRequestReroute: Boolean,
        val currentGcj02: NavigationGeoPoint?
    )

    private data class FlattenedVertex(
        val point: NavigationGeoPoint,
        val cumulativeMeters: Double,
        val stepIndex: Int,
        var segBearingDeg: Double
    )

    private val lock = Any()

    var offRouteThresholdMeters: Double = 45.0
    var offRouteSustainSeconds: Double = 4.0
    var rerouteCooldownSeconds: Double = 15.0
    var arrivalRadiusMeters: Double = 25.0
    var maxFreshFixAgeSeconds: Double = 5.0

    private var activeRoute: NavigationRoute? = null
    private var pendingDestinationName: String = ""
    private val flattened = ArrayList<FlattenedVertex>()
    private val stepEndCumulativeMeters = ArrayList<Double>()
    private val stepEndVertexIndex = ArrayList<Int>()

    private var status: NavigationStatus = NavigationStatus.IDLE
    private var travelMode: NavigationTravelMode = NavigationTravelMode.ELECTROBIKE
    private var matchedVertexIndex: Int = 0
    private var matchedCumulativeMeters: Double = 0.0
    private var offRouteSinceUptime: Double? = null
    private var lastRerouteUptime: Double = Double.NEGATIVE_INFINITY
    /** North-up camera orientation flag (off = heading-up). */
    private var northUpEnabled: Boolean = false
    private var smoothedHeadingDeg: Double = 0.0
    private var hasHeadingInit: Boolean = false
    private var hasMovingHeading: Boolean = false
    private var smoothedSnapWeight: Double = 0.0
    private var hasSnapInit: Boolean = false
    private var smoothedMetersPerPx: Double = 1.60
    private var hasZoomInit: Boolean = false
    private var lastUpdateUptime: Double = Double.NEGATIVE_INFINITY
    private var lastAcceptedFixUptime: Double = Double.NEGATIVE_INFINITY
    private var lastGcj02: NavigationGeoPoint? = null
    // Cached full-route off-route recovery to avoid scanning 10k+ segments at 30 Hz between 1 Hz GPS fixes
    private var lastFullRecoveryPoint: NavigationGeoPoint? = null
    private var lastFullRecoveryHadCourse: Boolean = false
    private var lastFullRecoveryHeadingDeg: Double = 0.0
    private var lastFullRecoverySegIdx: Int = 0
    private var lastFullRecoveryDist: Double = Double.POSITIVE_INFINITY
    private var lastFullRecoveryFrac: Double = 0.0
    private var lastFullRecoveryProj: NavigationGeoPoint? = null

    val currentRoute: NavigationRoute? get() = synchronized(lock) { activeRoute }
    val currentStatus: NavigationStatus get() = synchronized(lock) { status }

    fun setTravelMode(mode: NavigationTravelMode) = synchronized(lock) {
        travelMode = mode
    }

    /** Sets north-up camera orientation. Next update() honors it. */
    fun setNorthUp(enabled: Boolean) = synchronized(lock) {
        northUpEnabled = enabled
    }

    fun markPlanning(destinationName: String, mode: NavigationTravelMode) = synchronized(lock) {
        travelMode = mode
        pendingDestinationName = destinationName
        status = NavigationStatus.PLANNING
        offRouteSinceUptime = null
    }

    fun startRoute(route: NavigationRoute, uptime: Double = 0.0, isReroute: Boolean = false) = synchronized(lock) {
        activeRoute = route
        pendingDestinationName = ""
        travelMode = route.travelMode
        status = NavigationStatus.NAVIGATING
        matchedVertexIndex = 0
        matchedCumulativeMeters = 0.0
        offRouteSinceUptime = null
        smoothedSnapWeight = 0.0
        hasSnapInit = false
        clearFullRecoveryCacheLocked()
        if (isReroute && uptime > 0.0) {
            lastRerouteUptime = uptime
        } else if (!isReroute) {
            lastRerouteUptime = Double.NEGATIVE_INFINITY
            hasHeadingInit = false
            hasMovingHeading = false
        }
        rebuildFlattenedRouteLocked(route)
    }

    fun markRerouteFailed() = synchronized(lock) {
        pendingDestinationName = ""
        status = if (activeRoute != null && flattened.isNotEmpty()) {
            NavigationStatus.NAVIGATING
        } else {
            NavigationStatus.ERROR
        }
    }

    fun markPlanningFailed() = synchronized(lock) {
        pendingDestinationName = ""
        status = if (activeRoute != null && flattened.isNotEmpty()) {
            NavigationStatus.NAVIGATING
        } else {
            NavigationStatus.ERROR
        }
    }

    fun stopNavigation() = synchronized(lock) {
        stopNavigationLocked()
    }

    private fun stopNavigationLocked() {
        activeRoute = null
        pendingDestinationName = ""
        flattened.clear()
        stepEndCumulativeMeters.clear()
        stepEndVertexIndex.clear()
        status = NavigationStatus.IDLE
        matchedVertexIndex = 0
        matchedCumulativeMeters = 0.0
        offRouteSinceUptime = null
        lastRerouteUptime = Double.NEGATIVE_INFINITY
        smoothedSnapWeight = 0.0
        hasSnapInit = false
        hasHeadingInit = false
        hasMovingHeading = false
        clearFullRecoveryCacheLocked()
    }

    private fun clearFullRecoveryCacheLocked() {
        lastFullRecoveryPoint = null
        lastFullRecoveryHadCourse = false
        lastFullRecoveryHeadingDeg = 0.0
        lastFullRecoverySegIdx = 0
        lastFullRecoveryDist = Double.POSITIVE_INFINITY
        lastFullRecoveryFrac = 0.0
        lastFullRecoveryProj = null
    }

    fun update(
        wgs84Point: NavigationGeoPoint?,
        gpsAccuracyMeters: Double,
        headingDegrees: Double,
        speedKmh: Double,
        uptime: Double,
        tileAlignment: NavigationTileAlignment? = null,
        fixUptime: Double? = null,
        simpleMode: Boolean = false,
        hasValidCourse: Boolean = true,
        northUp: Boolean = false
    ): UpdateOutput = synchronized(lock) {
        val dt = if (lastUpdateUptime.isFinite() && uptime > lastUpdateUptime) {
            min(max(uptime - lastUpdateUptime, 0.005), 1.0)
        } else {
            0.05
        }
        lastUpdateUptime = uptime

        val gcjPoint: NavigationGeoPoint?
        val isFreshFix: Boolean
        if (wgs84Point != null) {
            val converted = GeoCoordMath.wgs84ToGcj02(wgs84Point)
            lastGcj02 = converted
            gcjPoint = converted
            if (fixUptime != null) {
                val fixAge = uptime - fixUptime
                val isNewer = fixUptime > lastAcceptedFixUptime + 1e-4
                val withinAge = fixAge >= -1.0 && fixAge <= maxFreshFixAgeSeconds
                if (isNewer && withinAge) {
                    lastAcceptedFixUptime = fixUptime
                    isFreshFix = true
                } else {
                    isFreshFix = false
                }
            } else {
                isFreshFix = true
            }
        } else {
            gcjPoint = lastGcj02
            isFreshFix = false
        }

        val fixAgeValid = if (fixUptime != null) {
            val age = uptime - fixUptime
            age >= -1.0 && age <= maxFreshFixAgeSeconds
        } else {
            wgs84Point != null
        }
        val hasReliableFreshFix = isFreshFix && gpsAccuracyMeters >= 0.0 && gpsAccuracyMeters <= 35.0
        val hasValidCurrentFix = fixAgeValid && wgs84Point != null && gpsAccuracyMeters >= 0.0 && gpsAccuracyMeters <= 35.0

        val rawHead = GeoCoordMath.normalizeDegrees(if (headingDegrees.isFinite()) headingDegrees else 0.0)
        if (hasValidCourse && speedKmh >= 3.0) {
            if (!hasMovingHeading) {
                smoothedHeadingDeg = rawHead
                hasHeadingInit = true
                hasMovingHeading = true
            } else {
                val delta = GeoCoordMath.shortestAngleDeltaDeg(smoothedHeadingDeg, rawHead)
                val alpha = 1.0 - exp(-dt / 0.18)
                smoothedHeadingDeg = GeoCoordMath.normalizeDegrees(smoothedHeadingDeg + delta * alpha)
            }
        } else if (!hasHeadingInit) {
            smoothedHeadingDeg = rawHead
            hasHeadingInit = true
        }

        val effectiveNorthUp = northUp || northUpEnabled
        if (status == NavigationStatus.PLANNING && (activeRoute == null || flattened.isEmpty())) {
            val hud = makeIdleOrFreeRideHudLocked(
                gcjPoint = gcjPoint,
                speedKmh = speedKmh,
                dt = dt,
                tileAlignment = if (simpleMode) null else tileAlignment,
                overrideStatus = NavigationStatus.PLANNING,
                destinationName = pendingDestinationName,
                simpleMode = simpleMode,
                northUp = effectiveNorthUp
            )
            return@synchronized UpdateOutput(hud, false, gcjPoint)
        }

        val route = activeRoute
        if (route == null || flattened.isEmpty()) {
            val hud = makeIdleOrFreeRideHudLocked(
                gcjPoint = gcjPoint,
                speedKmh = speedKmh,
                dt = dt,
                tileAlignment = if (simpleMode) null else tileAlignment,
                overrideStatus = if (status == NavigationStatus.ERROR) NavigationStatus.ERROR else NavigationStatus.IDLE,
                destinationName = "",
                simpleMode = simpleMode,
                northUp = effectiveNorthUp
            )
            return@synchronized UpdateOutput(hud, false, gcjPoint)
        }

        val riderGcj = gcjPoint ?: route.origin
        val totalRouteLen = max(1.0, flattened.lastOrNull()?.cumulativeMeters ?: route.totalDistanceMeters)
        val hasReliableCourse = speedKmh >= 4.0 && hasMovingHeading
        val effectiveOffRouteThreshold = if (route.travelMode == NavigationTravelMode.MOTORCYCLE) {
            offRouteThresholdMeters * 1.25
        } else {
            offRouteThresholdMeters
        }

        val searchStart = max(0, matchedVertexIndex - 6)
        val searchEnd = min(flattened.size - 2, matchedVertexIndex + 65)
        var bestSegIdx = min(matchedVertexIndex, max(0, flattened.size - 2))
        var bestDist = Double.POSITIVE_INFINITY
        var bestScore = Double.POSITIVE_INFINITY
        var bestFrac = 0.0
        var bestProj = flattened[bestSegIdx].point

        if (flattened.size >= 2) {
            val cosRiderLat = max(0.05, cos(riderGcj.latitude * PI / 180.0))
            fun evaluateRange(lo: Int, hi: Int, applyProgressBias: Boolean, pruneByBestScore: Boolean) {
                if (lo > hi) return
                var padLat = 0.0
                var padLng = 0.0
                var pruneActive = pruneByBestScore && bestScore.isFinite() && bestScore < 50_000.0
                if (pruneActive) {
                    padLat = bestScore / 110_000.0 + 0.0005
                    padLng = bestScore / (110_000.0 * cosRiderLat) + 0.0005
                }
                for (i in lo..hi) {
                    val a = flattened[i].point
                    val b = flattened[i + 1].point
                    if (pruneActive) {
                        val minLat = min(a.latitude, b.latitude)
                        val maxLat = max(a.latitude, b.latitude)
                        if (riderGcj.latitude < minLat - padLat || riderGcj.latitude > maxLat + padLat) {
                            continue
                        }
                        if (abs(a.longitude - b.longitude) < 180.0) {
                            val minLng = min(a.longitude, b.longitude)
                            val maxLng = max(a.longitude, b.longitude)
                            if (riderGcj.longitude < minLng - padLng || riderGcj.longitude > maxLng + padLng) {
                                continue
                            }
                        }
                    }
                    val res = GeoCoordMath.projectPointToSegment(riderGcj, a, b)
                    val sStart = flattened[i].cumulativeMeters
                    val sEnd = flattened[i + 1].cumulativeMeters
                    val candCum = sStart + (sEnd - sStart) * res.alongFraction

                    var score = res.crossTrackMeters
                    if (hasReliableCourse) {
                        val ang = abs(GeoCoordMath.shortestAngleDeltaDeg(smoothedHeadingDeg, flattened[i].segBearingDeg))
                        if (ang > 55.0) {
                            score += min(55.0, (ang - 55.0) * 0.75)
                        }
                    }
                    if (applyProgressBias) {
                        if (candCum < matchedCumulativeMeters - 18.0) {
                            score += 45.0 + min(60.0, (matchedCumulativeMeters - 18.0 - candCum) * 0.5)
                        } else if (candCum > matchedCumulativeMeters + 85.0) {
                            score += min(45.0, (candCum - matchedCumulativeMeters - 85.0) * 0.35)
                        }
                    } else if (candCum < matchedCumulativeMeters - 25.0) {
                        score += 18.0
                    }

                    if (score < bestScore) {
                        bestScore = score
                        bestDist = res.crossTrackMeters
                        bestSegIdx = i
                        bestFrac = res.alongFraction
                        bestProj = res.projectedPoint
                        if (pruneByBestScore && bestScore < 50_000.0) {
                            pruneActive = true
                            padLat = bestScore / 110_000.0 + 0.0005
                            padLng = bestScore / (110_000.0 * cosRiderLat) + 0.0005
                        }
                    }
                }
            }
            evaluateRange(searchStart, searchEnd, applyProgressBias = true, pruneByBestScore = false)
            if (bestDist > effectiveOffRouteThreshold) {
                val cachedPt = lastFullRecoveryPoint
                val cachedProj = lastFullRecoveryProj
                val canReuseCache = cachedPt != null &&
                    cachedProj != null &&
                    lastFullRecoverySegIdx < flattened.size - 1 &&
                    abs(cachedPt.latitude - riderGcj.latitude) < 1e-6 &&
                    abs(cachedPt.longitude - riderGcj.longitude) < 1e-6 &&
                    lastFullRecoveryHadCourse == hasReliableCourse &&
                    (!hasReliableCourse || abs(GeoCoordMath.shortestAngleDeltaDeg(lastFullRecoveryHeadingDeg, smoothedHeadingDeg)) < 8.0)
                if (canReuseCache) {
                    bestSegIdx = lastFullRecoverySegIdx
                    bestDist = lastFullRecoveryDist
                    bestFrac = lastFullRecoveryFrac
                    bestProj = cachedProj!!
                } else {
                    evaluateRange(0, flattened.size - 2, applyProgressBias = false, pruneByBestScore = true)
                    lastFullRecoveryPoint = riderGcj
                    lastFullRecoveryHadCourse = hasReliableCourse
                    lastFullRecoveryHeadingDeg = smoothedHeadingDeg
                    lastFullRecoverySegIdx = bestSegIdx
                    lastFullRecoveryDist = bestDist
                    lastFullRecoveryFrac = bestFrac
                    lastFullRecoveryProj = bestProj
                }
            } else {
                clearFullRecoveryCacheLocked()
            }
        } else {
            bestDist = GeoCoordMath.haversineMeters(riderGcj, flattened[0].point)
            bestProj = flattened[0].point
        }

        val segStartCum = flattened[bestSegIdx].cumulativeMeters
        val segEndCum = if (bestSegIdx + 1 < flattened.size) flattened[bestSegIdx + 1].cumulativeMeters else segStartCum
        val newCum = segStartCum + (segEndCum - segStartCum) * bestFrac

        if (bestDist <= effectiveOffRouteThreshold) {
            matchedVertexIndex = bestSegIdx
            matchedCumulativeMeters = max(matchedCumulativeMeters - 10.0, newCum)
            offRouteSinceUptime = null
            if (status == NavigationStatus.REROUTING) {
                status = NavigationStatus.NAVIGATING
            }
        }

        val remainingMeters = max(0.0, totalRouteLen - matchedCumulativeMeters)
        val directToDest = GeoCoordMath.haversineMeters(riderGcj, route.destination)
        val roadEndPoint = flattened.lastOrNull()?.point ?: route.destination
        val distToRoadEnd = GeoCoordMath.haversineMeters(riderGcj, roadEndPoint)
        val progress = min(1.0, max(0.0, matchedCumulativeMeters / totalRouteLen))

        if (hasValidCurrentFix) {
            val reachedPin = directToDest <= arrivalRadiusMeters && (progress >= 0.78 || (totalRouteLen <= 80.0 && progress >= 0.55))
            val reachedRoadEndpoint = remainingMeters <= 15.0 && distToRoadEnd <= arrivalRadiusMeters && progress >= 0.80
            if (reachedPin || reachedRoadEndpoint) {
                status = NavigationStatus.ARRIVED
                offRouteSinceUptime = null
            }
        }

        var shouldReroute = false
        if (status != NavigationStatus.ARRIVED) {
            if (!hasValidCurrentFix) {
                offRouteSinceUptime = null
            } else if (bestDist <= effectiveOffRouteThreshold) {
                offRouteSinceUptime = null
            } else if (hasReliableFreshFix) {
                val since = offRouteSinceUptime
                if (since != null) {
                    if ((uptime - since) >= offRouteSustainSeconds && (uptime - lastRerouteUptime) >= rerouteCooldownSeconds) {
                        status = NavigationStatus.REROUTING
                        lastRerouteUptime = uptime
                        shouldReroute = true
                    }
                } else {
                    offRouteSinceUptime = uptime
                }
            }
        }

        val matchedStepIndex = flattened[min(matchedVertexIndex, flattened.size - 1)].stepIndex
        val activeStepIdx = resolveActiveStepIndexLocked(matchedCumulativeMeters, matchedStepIndex, route.steps.size)
        val curStep = route.steps[activeStepIdx]
        val stepEndCum = stepEndCumulativeMeters[activeStepIdx]
        val distToTurn = max(0.0, stepEndCum - matchedCumulativeMeters)
        val nextStep = if (activeStepIdx + 1 < route.steps.size) route.steps[activeStepIdx + 1] else null

        val displayManeuver: NavigationManeuver
        val nextRoad: String
        val instr: String
        if (status == NavigationStatus.ARRIVED) {
            displayManeuver = NavigationManeuver.ARRIVE
            nextRoad = route.destinationName
            instr = "已到达目的地"
        } else if (nextStep == null && distToTurn < 60.0) {
            displayManeuver = NavigationManeuver.ARRIVE
            nextRoad = route.destinationName
            instr = "即将到达目的地"
        } else {
            displayManeuver = if (curStep.maneuver == NavigationManeuver.UNKNOWN) NavigationManeuver.STRAIGHT else curStep.maneuver
            nextRoad = when {
                nextStep != null && nextStep.roadName.isNotEmpty() -> nextStep.roadName
                curStep.roadName.isNotEmpty() -> curStep.roadName
                else -> route.destinationName
            }
            instr = curStep.instruction.ifEmpty { displayManeuver.shortChineseAction }
        }

        val amapRemDur = computeRemainingAmapDurationLocked(route, activeStepIdx, distToTurn, remainingMeters, totalRouteLen)
        val remDur = if (speedKmh >= 8.0 && remainingMeters > 100.0) {
            val maxLiveSpeedMps = when (route.travelMode) {
                NavigationTravelMode.MOTORCYCLE -> 33.3
                NavigationTravelMode.ELECTROBIKE -> 20.0
                NavigationTravelMode.BICYCLING -> 11.0
            }
            val speedMps = max(2.2, min(maxLiveSpeedMps, speedKmh / 3.6))
            amapRemDur * 0.65 + (remainingMeters / speedMps) * 0.35
        } else {
            amapRemDur
        }

        val targetMpp = selectHudMetersPerPx(speedKmh, distToTurn)
        if (!hasZoomInit) {
            smoothedMetersPerPx = targetMpp
            hasZoomInit = true
        } else {
            smoothedMetersPerPx += (targetMpp - smoothedMetersPerPx) * (1.0 - exp(-dt / 0.45))
        }

        val riderHeading = if (hasMovingHeading) {
            smoothedHeadingDeg
        } else {
            lookaheadRouteBearingLocked(bestSegIdx, smoothedHeadingDeg)
        }
        val cameraHeading = if (effectiveNorthUp) 0.0 else riderHeading

        // Lane-faithful soft road snapping:
        // Only absorb small single-lane GPS jitter (<= 3.5 m full, tapering to 0 at 7.5 m) while moving along
        // the route with an aligned GNSS course. Never teleport a stationary rider or a rider on the left side
        // / opposite non-motorized lane across a wide road onto Amap's right-side route centerline.
        val segBearing = flattened[min(bestSegIdx, flattened.size - 1)].segBearingDeg
        val targetSnapWeight = computeRouteSnapWeight(
            crossTrackMeters = bestDist,
            speedKmh = speedKmh,
            gpsAccuracyMeters = gpsAccuracyMeters,
            hasValidCurrentFix = hasValidCurrentFix,
            hasReliableCourse = hasReliableCourse,
            headingDegrees = riderHeading,
            segmentBearingDegrees = segBearing
        )
        if (!hasSnapInit) {
            smoothedSnapWeight = targetSnapWeight
            hasSnapInit = true
        } else {
            val snapAlpha = 1.0 - exp(-dt / 0.35)
            smoothedSnapWeight += (targetSnapWeight - smoothedSnapWeight) * snapAlpha
        }
        val snapW = min(1.0, max(0.0, smoothedSnapWeight))
        val cameraGcj = when {
            snapW <= 1e-4 -> riderGcj
            snapW >= 1.0 - 1e-4 -> bestProj
            else -> {
                var snapLng = riderGcj.longitude + GeoCoordMath.shortestLngDeltaDeg(riderGcj.longitude, bestProj.longitude) * snapW
                if (snapLng > 180.0) snapLng -= 360.0
                if (snapLng < -180.0) snapLng += 360.0
                NavigationGeoPoint(
                    latitude = riderGcj.latitude + (bestProj.latitude - riderGcj.latitude) * snapW,
                    longitude = snapLng
                )
            }
        }

        val projZoom = tileAlignment?.zoom ?: 16
        val tileMpp = GeoCoordMath.metersPerPixel(cameraGcj.latitude, projZoom)
        val effectiveScale = min(2.2, max(0.65, tileMpp / max(0.5, smoothedMetersPerPx)))
        val effectiveMpp = tileMpp / effectiveScale
        val cameraWorld = GeoCoordMath.latLngToWorldPx(cameraGcj, projZoom)

        val (passedPts, upcomingPts) = projectRoutePolylinesMercatorLocked(
            cameraWorld = cameraWorld,
            projZoom = projZoom,
            effectiveScale = effectiveScale,
            cameraHeadingDeg = cameraHeading,
            effectiveMetersPerPx = effectiveMpp,
            matchedIndex = bestSegIdx,
            projectedRoadPoint = bestProj
        )
        val turnVertexIdx = stepEndVertexIndex[activeStepIdx]
        val turnPt = projectMercatorPoint(flattened[turnVertexIdx].point, cameraWorld, projZoom, effectiveScale, cameraHeading)
        val isFullScreenTile = (tileAlignment?.tileSizePx ?: 512) >= 900
        val turnBoundX = if (isFullScreenTile) 460.0 else 135.0
        val turnBoundY = if (isFullScreenTile) 420.0 else 185.0
        val hasTurnPt = abs(turnPt.x) <= turnBoundX && abs(turnPt.y) <= turnBoundY && status != NavigationStatus.ARRIVED

        val destPt = projectMercatorPoint(route.destination, cameraWorld, projZoom, effectiveScale, cameraHeading)
        val hasDestPt = abs(destPt.x) <= turnBoundX && abs(destPt.y) <= turnBoundY

        val tileProj = if (simpleMode) {
            TileProj(false, 0.0, 0.0, 1.0, 512.0, 0)
        } else {
            computeTileProjection(cameraWorld, effectiveScale, tileAlignment)
        }

        val hud = NavigationHUDState(
            status = status,
            travelMode = route.travelMode,
            destinationName = route.destinationName,
            maneuver = displayManeuver,
            nextTurnDistanceMeters = distToTurn,
            nextRoadName = nextRoad,
            instructionText = instr,
            remainingDistanceMeters = remainingMeters,
            remainingDurationSeconds = if (remDur.isFinite()) max(0.0, remDur) else 0.0,
            routeProgress = progress,
            offRouteMeters = if (bestDist.isFinite()) bestDist else 0.0,
            hasMapBackdrop = tileProj.hasTile,
            mapBackdropOffsetX = tileProj.offX,
            mapBackdropOffsetY = tileProj.offY,
            mapBackdropScale = tileProj.scale,
            mapBackdropTilePx = tileProj.tilePx,
            mapBackdropToken = tileProj.token,
            mapHeadingDeg = cameraHeading,
            riderHeadingDeg = riderHeading,
            isNorthUp = effectiveNorthUp,
            mapScaleMetersPerPx = effectiveMpp,
            upcomingPoints = upcomingPts,
            passedPoints = passedPts,
            hasNextTurnPoint = hasTurnPt,
            nextTurnX = turnPt.x,
            nextTurnY = turnPt.y,
            hasDestPoint = hasDestPt,
            destX = destPt.x,
            destY = destPt.y,
            isDemoRoute = false,
            simpleMode = simpleMode
        )
        // Emit one-shot ARRIVED event for callers, then immediately clear active route & stop navigation.
        if (status == NavigationStatus.ARRIVED) {
            stopNavigationLocked()
        }
        UpdateOutput(hud, shouldReroute, gcjPoint)
    }

    private data class TileProj(
        val hasTile: Boolean,
        val offX: Double,
        val offY: Double,
        val scale: Double,
        val tilePx: Double,
        val token: Int
    )

    private fun rebuildFlattenedRouteLocked(route: NavigationRoute) {
        flattened.clear()
        stepEndCumulativeMeters.clear()
        stepEndVertexIndex.clear()

        var cum = 0.0
        for ((stepIdx, step) in route.steps.withIndex()) {
            for (pt in step.polyline) {
                val prev = flattened.lastOrNull()
                if (prev != null) {
                    val seg = GeoCoordMath.haversineMeters(prev.point, pt)
                    if (seg < 0.25) continue
                    cum += seg
                }
                flattened.add(FlattenedVertex(pt, cum, stepIdx, 0.0))
            }
            stepEndCumulativeMeters.add(cum)
            stepEndVertexIndex.add(max(0, flattened.size - 1))
        }
        if (flattened.size >= 2) {
            for (i in 0 until flattened.size - 1) {
                flattened[i].segBearingDeg = GeoCoordMath.initialBearingDeg(flattened[i].point, flattened[i + 1].point)
            }
            flattened[flattened.size - 1].segBearingDeg = flattened[flattened.size - 2].segBearingDeg
        }
    }

    private fun lookaheadRouteBearingLocked(fromIndex: Int, fallback: Double): Double {
        if (flattened.size < 2) return fallback
        val startIdx = min(max(0, fromIndex), flattened.size - 2)
        val baseCum = flattened[startIdx].cumulativeMeters
        var targetIdx = startIdx + 1
        while (targetIdx < flattened.size - 1 && (flattened[targetIdx].cumulativeMeters - baseCum) < 25.0) {
            targetIdx++
        }
        val dist = GeoCoordMath.haversineMeters(flattened[startIdx].point, flattened[targetIdx].point)
        if (dist < 1.0) return flattened[startIdx].segBearingDeg
        return GeoCoordMath.initialBearingDeg(flattened[startIdx].point, flattened[targetIdx].point)
    }

    private fun resolveActiveStepIndexLocked(cumulativeMeters: Double, matchedStepIndex: Int, count: Int): Int {
        if (count <= 0) return 0
        for (idx in 0 until count) {
            val endCum = stepEndCumulativeMeters[idx]
            if (cumulativeMeters < endCum - 1.5) {
                if (idx < matchedStepIndex && cumulativeMeters >= endCum - 4.0) {
                    continue
                }
                return idx
            }
        }
        return count - 1
    }

    private fun computeRemainingAmapDurationLocked(
        route: NavigationRoute,
        activeStepIdx: Int,
        distRemainingInStep: Double,
        remainingMeters: Double,
        totalRouteLen: Double
    ): Double {
        if (activeStepIdx >= route.steps.size) return 0.0
        val cur = route.steps[activeStepIdx]
        val stepStartCum = if (activeStepIdx == 0) 0.0 else stepEndCumulativeMeters[activeStepIdx - 1]
        val stepGeoLen = max(0.0, stepEndCumulativeMeters[activeStepIdx] - stepStartCum)
        val denom = if (stepGeoLen > 1.0) stepGeoLen else cur.distanceMeters
        val curFrac = if (denom > 1.0) min(1.0, max(0.0, distRemainingInStep / denom)) else 0.0
        var total = max(0.0, cur.durationSeconds) * curFrac
        for (i in (activeStepIdx + 1) until route.steps.size) {
            total += max(0.0, route.steps[i].durationSeconds)
        }
        if (total <= 0.1 && route.totalDurationSeconds > 0.0 && totalRouteLen > 1.0) {
            return max(0.0, route.totalDurationSeconds * (remainingMeters / totalRouteLen))
        }
        return max(0.0, total)
    }

    private fun computeRouteSnapWeight(
        crossTrackMeters: Double,
        speedKmh: Double,
        gpsAccuracyMeters: Double,
        hasValidCurrentFix: Boolean,
        hasReliableCourse: Boolean,
        headingDegrees: Double,
        segmentBearingDegrees: Double
    ): Double {
        if (!hasValidCurrentFix ||
            gpsAccuracyMeters < 0.0 ||
            gpsAccuracyMeters > 25.0 ||
            !hasReliableCourse ||
            speedKmh < 5.0 ||
            !crossTrackMeters.isFinite() ||
            crossTrackMeters >= 7.5
        ) {
            return 0.0
        }
        val ang = abs(GeoCoordMath.shortestAngleDeltaDeg(headingDegrees, segmentBearingDegrees))
        if (ang >= 40.0) return 0.0
        val distFactor = if (crossTrackMeters <= 3.5) 1.0 else (7.5 - crossTrackMeters) / 4.0
        val speedFactor = if (speedKmh >= 8.0) 1.0 else (speedKmh - 5.0) / 3.0
        val angleFactor = if (ang <= 25.0) 1.0 else (40.0 - ang) / 15.0
        return min(1.0, max(0.0, distFactor * speedFactor * angleFactor))
    }

    private fun selectHudMetersPerPx(speedKmh: Double, distToTurnMeters: Double): Double = when {
        distToTurnMeters > 0.0 && distToTurnMeters < 110.0 -> 1.25
        speedKmh >= 65.0 -> 2.65
        speedKmh >= 42.0 -> 2.30
        speedKmh >= 24.0 -> 1.80
        else -> 1.45
    }

    private fun projectMercatorPoint(
        target: NavigationGeoPoint,
        cameraWorld: GeoCoordMath.MercatorPixel,
        projZoom: Int,
        effectiveScale: Double,
        cameraHeadingDeg: Double
    ): NavigationMapPoint {
        val tw = GeoCoordMath.latLngToWorldPx(target, projZoom)
        val dxPx = (tw.x - cameraWorld.x) * effectiveScale
        val dyPx = (tw.y - cameraWorld.y) * effectiveScale
        val rad = cameraHeadingDeg * PI / 180.0
        val cosH = cos(rad)
        val sinH = sin(rad)
        val rx = dxPx * cosH + dyPx * sinH
        val ry = -dxPx * sinH + dyPx * cosH
        return NavigationMapPoint(rx, ry)
    }

    private fun projectRoutePolylinesMercatorLocked(
        cameraWorld: GeoCoordMath.MercatorPixel,
        projZoom: Int,
        effectiveScale: Double,
        cameraHeadingDeg: Double,
        effectiveMetersPerPx: Double,
        matchedIndex: Int,
        projectedRoadPoint: NavigationGeoPoint
    ): Pair<List<NavigationMapPoint>, List<NavigationMapPoint>> {
        if (flattened.isEmpty()) return emptyList<NavigationMapPoint>() to emptyList()

        val backLimitMeters = 180.0
        val aheadLimitMeters = max(560.0, effectiveMetersPerPx * 340.0)
        val safeIdx = min(matchedIndex, flattened.size - 1)
        val baseCum = flattened[safeIdx].cumulativeMeters

        val splitPt = projectMercatorPoint(projectedRoadPoint, cameraWorld, projZoom, effectiveScale, cameraHeadingDeg)

        val passed = ArrayList<NavigationMapPoint>(18)
        var backIdx = safeIdx
        while (backIdx > 0 && (baseCum - flattened[backIdx].cumulativeMeters) < backLimitMeters) {
            backIdx--
        }
        for (i in backIdx..safeIdx) {
            val p = projectMercatorPoint(flattened[i].point, cameraWorld, projZoom, effectiveScale, cameraHeadingDeg)
            val last = passed.lastOrNull()
            if (last != null) {
                val d2 = (p.x - last.x) * (p.x - last.x) + (p.y - last.y) * (p.y - last.y)
                if (d2 < 9.0 && i < safeIdx) continue
            }
            passed.add(p)
        }
        passed.add(splitPt)

        val upcoming = ArrayList<NavigationMapPoint>(64)
        upcoming.add(splitPt)
        var idx = min(safeIdx + 1, flattened.size - 1)
        while (idx < flattened.size) {
            val p = projectMercatorPoint(flattened[idx].point, cameraWorld, projZoom, effectiveScale, cameraHeadingDeg)
            val last = upcoming.lastOrNull()
            if (last != null) {
                val d2 = (p.x - last.x) * (p.x - last.x) + (p.y - last.y) * (p.y - last.y)
                if (d2 < 6.0 && idx < flattened.size - 1) {
                    idx++
                    continue
                }
            }
            upcoming.add(p)
            if ((flattened[idx].cumulativeMeters - baseCum) > aheadLimitMeters || upcoming.size >= 96) {
                break
            }
            idx++
        }
        return passed to upcoming
    }

    private fun computeTileProjection(
        cameraWorld: GeoCoordMath.MercatorPixel,
        effectiveScale: Double,
        tileAlignment: NavigationTileAlignment?
    ): TileProj {
        val tile = tileAlignment ?: return TileProj(false, 0.0, 0.0, 1.0, 512.0, 0)
        val safeTilePx = max(256, tile.tileSizePx).toDouble()
        val halfTilePx = safeTilePx * 0.5
        val offX = cameraWorld.x - tile.centerWorldPx.x
        val offY = cameraWorld.y - tile.centerWorldPx.y
        val maxReachSrcPx = (if (safeTilePx >= 900.0) 340.0 else 198.0) / max(0.65, effectiveScale)
        val maxAllowedOffset = max(96.0, halfTilePx - maxReachSrcPx * 0.55)
        if (abs(offX) > maxAllowedOffset || abs(offY) > maxAllowedOffset) {
            return TileProj(false, 0.0, 0.0, 1.0, safeTilePx, 0)
        }
        return TileProj(true, offX, offY, effectiveScale, safeTilePx, tile.token)
    }

    private fun makeIdleOrFreeRideHudLocked(
        gcjPoint: NavigationGeoPoint?,
        speedKmh: Double,
        dt: Double,
        tileAlignment: NavigationTileAlignment?,
        overrideStatus: NavigationStatus,
        destinationName: String,
        simpleMode: Boolean,
        northUp: Boolean
    ): NavigationHUDState {
        val targetMpp = if (speedKmh >= 35.0) 2.1 else 1.6
        if (!hasZoomInit) {
            smoothedMetersPerPx = targetMpp
            hasZoomInit = true
        } else {
            smoothedMetersPerPx += (targetMpp - smoothedMetersPerPx) * (1.0 - exp(-dt / 0.45))
        }
        val tileProj: TileProj
        val effectiveMpp: Double
        if (!simpleMode && gcjPoint != null) {
            val projZoom = tileAlignment?.zoom ?: 16
            val tileMpp = GeoCoordMath.metersPerPixel(gcjPoint.latitude, projZoom)
            val effScale = min(2.2, max(0.65, tileMpp / max(0.5, smoothedMetersPerPx)))
            effectiveMpp = tileMpp / effScale
            val camWorld = GeoCoordMath.latLngToWorldPx(gcjPoint, projZoom)
            tileProj = computeTileProjection(camWorld, effScale, tileAlignment)
        } else {
            effectiveMpp = smoothedMetersPerPx
            tileProj = TileProj(false, 0.0, 0.0, 1.0, 512.0, 0)
        }
        return NavigationHUDState(
            status = overrideStatus,
            travelMode = travelMode,
            destinationName = destinationName,
            maneuver = NavigationManeuver.STRAIGHT,
            instructionText = if (overrideStatus == NavigationStatus.PLANNING) "正在规划${travelMode.displayName}路线…" else "",
            hasMapBackdrop = tileProj.hasTile,
            mapBackdropOffsetX = tileProj.offX,
            mapBackdropOffsetY = tileProj.offY,
            mapBackdropScale = tileProj.scale,
            mapBackdropTilePx = tileProj.tilePx,
            mapBackdropToken = tileProj.token,
            mapHeadingDeg = if (northUp) 0.0 else smoothedHeadingDeg,
            riderHeadingDeg = smoothedHeadingDeg,
            isNorthUp = northUp,
            mapScaleMetersPerPx = effectiveMpp,
            simpleMode = simpleMode
        )
    }

    companion object {
        fun makeDemoHUDState(
            elapsedSec: Double,
            speedKmh: Double,
            headingDegrees: Double,
            simpleMode: Boolean = false
        ): NavigationHUDState {
            val cycleSec = 42.0
            val phaseRaw = elapsedSec % cycleSec
            val normPhase = if (phaseRaw < 0.0) phaseRaw + cycleSec else phaseRaw
            val cycleDist = 420.0
            val turnDist = max(18.0, cycleDist * (1.0 - normPhase / cycleSec))
            val remDist = max(320.0, 3_420.0 - normPhase * 18.0)
            val remDur = max(75.0, remDist / 6.2)
            val progress = min(0.92, max(0.18, 1.0 - remDist / 4_800.0))

            val legIndex = floor(elapsedSec / cycleSec).toInt() % 3
            val maneuver: NavigationManeuver
            val roadName: String
            val turnDir: Double
            when (if (legIndex < 0) legIndex + 3 else legIndex) {
                0 -> {
                    maneuver = NavigationManeuver.LEFT
                    roadName = "望京街"
                    turnDir = -1.0
                }
                1 -> {
                    maneuver = NavigationManeuver.RIGHT
                    roadName = "阜通东大街"
                    turnDir = 1.0
                }
                else -> {
                    maneuver = NavigationManeuver.SLIGHT_RIGHT
                    roadName = "滨河骑行道"
                    turnDir = 0.55
                }
            }

            val mPerPx = 1.65
            val turnY = -min(108.0, max(20.0, turnDist / mPerPx))
            val passed = listOf(
                NavigationMapPoint(0.0, 58.0),
                NavigationMapPoint(0.0, 28.0),
                NavigationMapPoint(0.0, 0.0)
            )
            val upcoming = ArrayList<NavigationMapPoint>(6)
            upcoming.add(NavigationMapPoint(0.0, 0.0))
            upcoming.add(NavigationMapPoint(0.0, turnY * 0.5))
            upcoming.add(NavigationMapPoint(0.0, turnY))
            if (abs(turnDir) > 0.7) {
                upcoming.add(NavigationMapPoint(turnDir * 24.0, turnY - 6.0))
                upcoming.add(NavigationMapPoint(turnDir * 68.0, turnY - 8.0))
                upcoming.add(NavigationMapPoint(turnDir * 98.0, turnY - 22.0))
            } else {
                upcoming.add(NavigationMapPoint(turnDir * 28.0, turnY - 26.0))
                upcoming.add(NavigationMapPoint(turnDir * 56.0, turnY - 62.0))
            }

            return NavigationHUDState(
                status = NavigationStatus.NAVIGATING,
                travelMode = NavigationTravelMode.ELECTROBIKE,
                destinationName = "奥林匹克森林公园",
                maneuver = maneuver,
                nextTurnDistanceMeters = turnDist,
                nextRoadName = roadName,
                instructionText = "前方${turnDist.roundToInt()}米${maneuver.shortChineseAction}进入$roadName",
                remainingDistanceMeters = remDist,
                remainingDurationSeconds = remDur,
                routeProgress = progress,
                mapHeadingDeg = GeoCoordMath.normalizeDegrees(headingDegrees),
                mapScaleMetersPerPx = mPerPx,
                upcomingPoints = upcoming,
                passedPoints = passed,
                hasNextTurnPoint = true,
                nextTurnX = 0.0,
                nextTurnY = turnY,
                isDemoRoute = true,
                simpleMode = simpleMode
            )
        }
    }
}
