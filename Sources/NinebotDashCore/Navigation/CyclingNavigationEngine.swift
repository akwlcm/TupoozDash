// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Raster tile placement metadata provided by `DarkMapTileProcessor` so the vector route
/// and dark street map align pixel-for-pixel under the same Web Mercator transform & heading rotation.
public struct NavigationTileAlignment: Equatable, Sendable {
    public let zoom: Int
    public let centerWorldPx: GeoCoordMath.MercatorPixel
    public let token: Int
    public let tileSizePx: Int

    public init(zoom: Int, centerWorldPx: GeoCoordMath.MercatorPixel, token: Int, tileSizePx: Int = 512) {
        self.zoom = zoom
        self.centerWorldPx = centerWorldPx
        self.token = token
        self.tileSizePx = tileSizePx
    }
}

/// Real-time cycling turn-by-turn matcher, step progressor, off-route detector, and unified Mercator projector.
/// Zero third-party dependencies; algorithmic twin of Kotlin `CyclingNavigationEngine.kt`.
public final class CyclingNavigationEngine {
    public struct UpdateOutput: Sendable {
        public let hudState: NavigationHUDState
        public let shouldRequestReroute: Bool
        public let currentGcj02: NavigationGeoPoint?

        public init(hudState: NavigationHUDState, shouldRequestReroute: Bool, currentGcj02: NavigationGeoPoint?) {
            self.hudState = hudState
            self.shouldRequestReroute = shouldRequestReroute
            self.currentGcj02 = currentGcj02
        }
    }

    private struct FlattenedVertex {
        let point: NavigationGeoPoint
        let cumulativeMeters: Double
        let stepIndex: Int
        var segBearingDeg: Double
    }

    private let lock = NSLock()

    // Configurable thresholds
    public var offRouteThresholdMeters: Double = 45.0
    public var offRouteSustainSeconds: Double = 4.0
    public var rerouteCooldownSeconds: Double = 15.0
    public var arrivalRadiusMeters: Double = 25.0
    public var maxFreshFixAgeSeconds: Double = 5.0

    // Active route & pending planning state (kept strictly separate — never fabricates a (0,0) route)
    private var activeRoute: NavigationRoute?
    private var pendingDestinationName: String = ""
    private var flattened: [FlattenedVertex] = []
    private var stepEndCumulativeMeters: [Double] = []
    private var stepEndVertexIndex: [Int] = []

    // Dynamic matching & smoothing state
    private var status: NavigationStatus = .idle
    private var travelMode: NavigationTravelMode = .electrobike
    private var matchedVertexIndex: Int = 0
    private var matchedCumulativeMeters: Double = 0.0
    private var offRouteSinceUptime: Double?
    private var lastRerouteUptime: Double = -.infinity
    /// North-up camera orientation flag (off = heading-up).
    private var northUpEnabled: Bool = false
    private var smoothedHeadingDeg: Double = 0.0
    private var hasHeadingInit: Bool = false
    private var hasMovingHeading: Bool = false
    private var smoothedSnapWeight: Double = 0.0
    private var hasSnapInit: Bool = false
    private var smoothedMetersPerPx: Double = 1.60
    private var hasZoomInit: Bool = false
    private var lastUpdateUptime: Double = -.infinity
    private var lastAcceptedFixUptime: Double = -.infinity
    private var lastGcj02: NavigationGeoPoint?
    // Cached full-route off-route recovery to avoid scanning 10k+ segments at 30 Hz between 1 Hz GPS fixes
    private var lastFullRecoveryPoint: NavigationGeoPoint?
    private var lastFullRecoveryHadCourse: Bool = false
    private var lastFullRecoveryHeadingDeg: Double = 0.0
    private var lastFullRecoverySegIdx: Int = 0
    private var lastFullRecoveryDist: Double = .infinity
    private var lastFullRecoveryFrac: Double = 0.0
    private var lastFullRecoveryProj: NavigationGeoPoint?

    public init() {}

    public var currentRoute: NavigationRoute? {
        lock.withLock { activeRoute }
    }

    public var currentStatus: NavigationStatus {
        lock.withLock { status }
    }

    public func setTravelMode(_ mode: NavigationTravelMode) {
        lock.withLock { travelMode = mode }
    }

    /// Sets north-up camera orientation. Next update() honors it.
    public func setNorthUp(_ enabled: Bool) {
        lock.withLock { northUpEnabled = enabled }
    }

    public func markPlanning(destinationName: String, mode: NavigationTravelMode) {
        lock.withLock {
            travelMode = mode
            pendingDestinationName = destinationName
            status = .planning
            offRouteSinceUptime = nil
        }
    }

    public func startRoute(_ route: NavigationRoute, at uptime: Double = 0.0, isReroute: Bool = false) {
        lock.withLock {
            activeRoute = route
            pendingDestinationName = ""
            travelMode = route.travelMode
            status = .navigating
            matchedVertexIndex = 0
            matchedCumulativeMeters = 0.0
            offRouteSinceUptime = nil
            smoothedSnapWeight = 0.0
            hasSnapInit = false
            clearFullRecoveryCacheLocked()
            if isReroute && uptime > 0 {
                lastRerouteUptime = uptime
            } else if !isReroute {
                lastRerouteUptime = -.infinity
                hasHeadingInit = false
                hasMovingHeading = false
            }
            rebuildFlattenedRouteLocked(route)
        }
    }

    public func markRerouteFailed() {
        lock.withLock {
            pendingDestinationName = ""
            if activeRoute != nil && !flattened.isEmpty {
                status = .navigating
            } else {
                status = .error
            }
        }
    }

    public func markPlanningFailed() {
        lock.withLock {
            pendingDestinationName = ""
            if activeRoute != nil && !flattened.isEmpty {
                status = .navigating
            } else {
                status = .error
            }
        }
    }

    public func stopNavigation() {
        lock.withLock {
            stopNavigationLocked()
        }
    }

    private func stopNavigationLocked() {
        activeRoute = nil
        pendingDestinationName = ""
        flattened.removeAll()
        stepEndCumulativeMeters.removeAll()
        stepEndVertexIndex.removeAll()
        status = .idle
        matchedVertexIndex = 0
        matchedCumulativeMeters = 0.0
        offRouteSinceUptime = nil
        lastRerouteUptime = -.infinity
        smoothedSnapWeight = 0.0
        hasSnapInit = false
        hasHeadingInit = false
        hasMovingHeading = false
        clearFullRecoveryCacheLocked()
    }

    private func clearFullRecoveryCacheLocked() {
        lastFullRecoveryPoint = nil
        lastFullRecoveryHadCourse = false
        lastFullRecoveryHeadingDeg = 0.0
        lastFullRecoverySegIdx = 0
        lastFullRecoveryDist = .infinity
        lastFullRecoveryFrac = 0.0
        lastFullRecoveryProj = nil
    }

    /// Advances navigation state from a GPS/telemetry sample and builds a render-ready `NavigationHUDState`.
    /// Pass `fixUptime` from the location provider so stale cached fixes hold the map without triggering false reroutes,
    /// and pass `hasValidCourse: false` when `headingDegrees` is only a fallback (e.g. standstill compass / default 0°)
    /// so BLE wheel speed never locks a bogus map orientation before GNSS course converges.
    public func update(
        wgs84Point: NavigationGeoPoint?,
        gpsAccuracyMeters: Double,
        headingDegrees: Double,
        speedKmh: Double,
        uptime: Double,
        tileAlignment: NavigationTileAlignment? = nil,
        fixUptime: Double? = nil,
        simpleMode: Bool = false,
        hasValidCourse: Bool = true,
        northUp: Bool = false
    ) -> UpdateOutput {
        return lock.withLock {
            let dt = lastUpdateUptime.isFinite && uptime > lastUpdateUptime
                ? min(max(uptime - lastUpdateUptime, 0.005), 1.0)
                : 0.05
            lastUpdateUptime = uptime

            let gcjPoint: NavigationGeoPoint?
            let isFreshFix: Bool
            if let wgs = wgs84Point {
                let converted = GeoCoordMath.wgs84ToGcj02(wgs)
                lastGcj02 = converted
                gcjPoint = converted
                if let fu = fixUptime {
                    let fixAge = uptime - fu
                    let isNewer = fu > lastAcceptedFixUptime + 1e-4
                    let withinAge = fixAge >= -1.0 && fixAge <= maxFreshFixAgeSeconds
                    if isNewer && withinAge {
                        lastAcceptedFixUptime = fu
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

            let fixAgeValid: Bool
            if let fu = fixUptime {
                let age = uptime - fu
                fixAgeValid = age >= -1.0 && age <= maxFreshFixAgeSeconds
            } else {
                fixAgeValid = wgs84Point != nil
            }
            let hasReliableFreshFix = isFreshFix && gpsAccuracyMeters >= 0.0 && gpsAccuracyMeters <= 35.0
            let hasValidCurrentFix = fixAgeValid && wgs84Point != nil && gpsAccuracyMeters >= 0.0 && gpsAccuracyMeters <= 35.0

            // Smooth heading-up camera rotation ONLY while moving (>= 3 km/h) with a genuine GNSS movement course;
            // freeze at standstill and never latch fallback 0°/magnetometer headings when BLE wheel speed rises early.
            let rawHead = GeoCoordMath.normalizeDegrees(headingDegrees.isFinite ? headingDegrees : 0.0)
            if hasValidCourse && speedKmh >= 3.0 {
                if !hasMovingHeading {
                    smoothedHeadingDeg = rawHead
                    hasHeadingInit = true
                    hasMovingHeading = true
                } else {
                    let delta = GeoCoordMath.shortestAngleDeltaDeg(from: smoothedHeadingDeg, to: rawHead)
                    let alpha = 1.0 - exp(-dt / 0.18)
                    smoothedHeadingDeg = GeoCoordMath.normalizeDegrees(smoothedHeadingDeg + delta * alpha)
                }
            } else if !hasHeadingInit {
                smoothedHeadingDeg = rawHead
                hasHeadingInit = true
            }

            // Planning before first route arrives (no fake route!)
            let effectiveNorthUp = northUp || northUpEnabled
            if status == .planning && (activeRoute == nil || flattened.isEmpty) {
                let hud = makeIdleOrFreeRideHUDLocked(
                    gcjPoint: gcjPoint,
                    speedKmh: speedKmh,
                    dt: dt,
                    tileAlignment: simpleMode ? nil : tileAlignment,
                    overrideStatus: .planning,
                    destinationName: pendingDestinationName,
                    simpleMode: simpleMode,
                    northUp: effectiveNorthUp
                )
                return UpdateOutput(hudState: hud, shouldRequestReroute: false, currentGcj02: gcjPoint)
            }

            guard let route = activeRoute, !flattened.isEmpty else {
                let hud = makeIdleOrFreeRideHUDLocked(
                    gcjPoint: gcjPoint,
                    speedKmh: speedKmh,
                    dt: dt,
                    tileAlignment: simpleMode ? nil : tileAlignment,
                    overrideStatus: status == .error ? .error : .idle,
                    destinationName: "",
                    simpleMode: simpleMode,
                    northUp: effectiveNorthUp
                )
                return UpdateOutput(hudState: hud, shouldRequestReroute: false, currentGcj02: gcjPoint)
            }

            let riderGcj = gcjPoint ?? route.origin
            let totalRouteLen = max(1.0, flattened.last?.cumulativeMeters ?? route.totalDistanceMeters)
            let hasReliableCourse = speedKmh >= 4.0 && hasMovingHeading
            let effectiveOffRouteThreshold = route.travelMode == .motorcycle
                ? offRouteThresholdMeters * 1.25
                : offRouteThresholdMeters

            // 1. Direction- & progress-aware segment matching (prevents U-turn & crossing leg jumps)
            let searchStart = max(0, matchedVertexIndex - 6)
            let searchEnd = min(flattened.count - 2, matchedVertexIndex + 65)
            var bestSegIdx = min(matchedVertexIndex, max(0, flattened.count - 2))
            var bestDist = Double.infinity
            var bestScore = Double.infinity
            var bestFrac = 0.0
            var bestProj = flattened[bestSegIdx].point

            if flattened.count >= 2 {
                let cosRiderLat = max(0.05, cos(riderGcj.latitude * .pi / 180.0))
                func evaluateRange(_ lo: Int, _ hi: Int, applyProgressBias: Bool, pruneByBestScore: Bool) {
                    guard lo <= hi else { return }
                    var padLat = 0.0
                    var padLng = 0.0
                    var pruneActive = pruneByBestScore && bestScore.isFinite && bestScore < 50_000.0
                    if pruneActive {
                        padLat = bestScore / 110_000.0 + 0.0005
                        padLng = bestScore / (110_000.0 * cosRiderLat) + 0.0005
                    }
                    for i in lo...hi {
                        let a = flattened[i].point
                        let b = flattened[i + 1].point
                        if pruneActive {
                            let minLat = min(a.latitude, b.latitude)
                            let maxLat = max(a.latitude, b.latitude)
                            if riderGcj.latitude < minLat - padLat || riderGcj.latitude > maxLat + padLat {
                                continue
                            }
                            if abs(a.longitude - b.longitude) < 180.0 {
                                let minLng = min(a.longitude, b.longitude)
                                let maxLng = max(a.longitude, b.longitude)
                                if riderGcj.longitude < minLng - padLng || riderGcj.longitude > maxLng + padLng {
                                    continue
                                }
                            }
                        }
                        let res = GeoCoordMath.projectPointToSegment(
                            p: riderGcj,
                            a: a,
                            b: b
                        )
                        let sStart = flattened[i].cumulativeMeters
                        let sEnd = flattened[i + 1].cumulativeMeters
                        let candCum = sStart + (sEnd - sStart) * res.alongFraction

                        var score = res.crossTrackMeters
                        if hasReliableCourse {
                            let ang = abs(GeoCoordMath.shortestAngleDeltaDeg(from: smoothedHeadingDeg, to: flattened[i].segBearingDeg))
                            if ang > 55.0 {
                                score += min(55.0, (ang - 55.0) * 0.75)
                            }
                        }
                        if applyProgressBias {
                            if candCum < matchedCumulativeMeters - 18.0 {
                                score += 45.0 + min(60.0, (matchedCumulativeMeters - 18.0 - candCum) * 0.5)
                            } else if candCum > matchedCumulativeMeters + 85.0 {
                                score += min(45.0, (candCum - matchedCumulativeMeters - 85.0) * 0.35)
                            }
                        } else {
                            // Full-route recovery still gently prefers forward legs over already-passed outbound legs
                            if candCum < matchedCumulativeMeters - 25.0 {
                                score += 18.0
                            }
                        }

                        if score < bestScore {
                            bestScore = score
                            bestDist = res.crossTrackMeters
                            bestSegIdx = i
                            bestFrac = res.alongFraction
                            bestProj = res.projectedPoint
                            if pruneByBestScore && bestScore < 50_000.0 {
                                pruneActive = true
                                padLat = bestScore / 110_000.0 + 0.0005
                                padLng = bestScore / (110_000.0 * cosRiderLat) + 0.0005
                            }
                        }
                    }
                }
                evaluateRange(searchStart, searchEnd, applyProgressBias: true, pruneByBestScore: false)
                // Full-route recovery triggers at effectiveOffRouteThreshold so no gap exists before reroute
                if bestDist > effectiveOffRouteThreshold {
                    let canReuseCache: Bool
                    if let cachedPt = lastFullRecoveryPoint,
                       let cachedProj = lastFullRecoveryProj,
                       lastFullRecoverySegIdx < flattened.count - 1,
                       abs(cachedPt.latitude - riderGcj.latitude) < 1e-6,
                       abs(cachedPt.longitude - riderGcj.longitude) < 1e-6,
                       lastFullRecoveryHadCourse == hasReliableCourse,
                       (!hasReliableCourse || abs(GeoCoordMath.shortestAngleDeltaDeg(from: lastFullRecoveryHeadingDeg, to: smoothedHeadingDeg)) < 8.0) {
                        bestSegIdx = lastFullRecoverySegIdx
                        bestDist = lastFullRecoveryDist
                        bestFrac = lastFullRecoveryFrac
                        bestProj = cachedProj
                        canReuseCache = true
                    } else {
                        canReuseCache = false
                    }
                    if !canReuseCache {
                        evaluateRange(0, flattened.count - 2, applyProgressBias: false, pruneByBestScore: true)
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

            let segStartCum = flattened[bestSegIdx].cumulativeMeters
            let segEndCum = (bestSegIdx + 1 < flattened.count) ? flattened[bestSegIdx + 1].cumulativeMeters : segStartCum
            let newCum = segStartCum + (segEndCum - segStartCum) * bestFrac

            if bestDist <= effectiveOffRouteThreshold {
                matchedVertexIndex = bestSegIdx
                matchedCumulativeMeters = max(matchedCumulativeMeters - 10.0, newCum)
                offRouteSinceUptime = nil
                if status == .rerouting {
                    status = .navigating
                }
            }

            let remainingMeters = max(0.0, totalRouteLen - matchedCumulativeMeters)
            let directToDest = GeoCoordMath.haversineMeters(riderGcj, route.destination)
            let roadEndPoint = flattened.last?.point ?? route.destination
            let distToRoadEnd = GeoCoordMath.haversineMeters(riderGcj, roadEndPoint)
            let progress = min(1.0, max(0.0, matchedCumulativeMeters / totalRouteLen))

            // 2. Arrival check — requires reliable current fix and genuine progress along route (never triggers at origin!)
            if hasValidCurrentFix {
                let reachedPin = directToDest <= arrivalRadiusMeters && (progress >= 0.78 || (totalRouteLen <= 80.0 && progress >= 0.55))
                let reachedRoadEndpoint = remainingMeters <= 15.0 && distToRoadEnd <= arrivalRadiusMeters && progress >= 0.80
                if reachedPin || reachedRoadEndpoint {
                    status = .arrived
                    offRouteSinceUptime = nil
                }
            }

            // 3. Off-route sustain & reroute trigger — advances ONLY on fresh reliable GPS fixes
            var shouldReroute = false
            if status != .arrived {
                if !hasValidCurrentFix {
                    // Stale or low-accuracy GPS must clear the timer so one old fix never triggers rerouting
                    offRouteSinceUptime = nil
                } else if bestDist <= effectiveOffRouteThreshold {
                    offRouteSinceUptime = nil
                } else if hasReliableFreshFix {
                    if let since = offRouteSinceUptime {
                        if (uptime - since) >= offRouteSustainSeconds && (uptime - lastRerouteUptime) >= rerouteCooldownSeconds {
                            status = .rerouting
                            lastRerouteUptime = uptime
                            shouldReroute = true
                        }
                    } else {
                        offRouteSinceUptime = uptime
                    }
                }
            }

            // 4. Step progression & turn guidance (holds turn cue until junction within 1.5 m)
            let matchedStepIndex = flattened[min(matchedVertexIndex, flattened.count - 1)].stepIndex
            let activeStepIdx = resolveActiveStepIndexLocked(
                cumulativeMeters: matchedCumulativeMeters,
                matchedStepIndex: matchedStepIndex,
                count: route.steps.count
            )
            let curStep = route.steps[activeStepIdx]
            let stepEndCum = stepEndCumulativeMeters[activeStepIdx]
            let distToTurn = max(0.0, stepEndCum - matchedCumulativeMeters)
            let nextStep = (activeStepIdx + 1 < route.steps.count) ? route.steps[activeStepIdx + 1] : nil

            let displayManeuver: NavigationManeuver
            let nextRoad: String
            let instr: String
            if status == .arrived {
                displayManeuver = .arrive
                nextRoad = route.destinationName
                instr = "已到达目的地"
            } else if nextStep == nil && distToTurn < 60.0 {
                displayManeuver = .arrive
                nextRoad = route.destinationName
                instr = "即将到达目的地"
            } else {
                displayManeuver = curStep.maneuver == .unknown ? .straight : curStep.maneuver
                if let next = nextStep, !next.roadName.isEmpty {
                    nextRoad = next.roadName
                } else if !curStep.roadName.isEmpty {
                    nextRoad = curStep.roadName
                } else {
                    nextRoad = route.destinationName
                }
                instr = curStep.instruction.isEmpty ? displayManeuver.shortChineseAction : curStep.instruction
            }

            // 5. Geometric step progress ETA blended with live riding speed
            let amapRemDur = computeRemainingAmapDurationLocked(
                route: route,
                activeStepIdx: activeStepIdx,
                distRemainingInStep: distToTurn,
                remainingMeters: remainingMeters,
                totalRouteLen: totalRouteLen
            )
            let remDur: Double
            if speedKmh >= 8.0 && remainingMeters > 100.0 {
                let maxLiveSpeedMps: Double
                switch route.travelMode {
                case .motorcycle: maxLiveSpeedMps = 33.3
                case .electrobike: maxLiveSpeedMps = 20.0
                case .bicycling: maxLiveSpeedMps = 11.0
                }
                let speedMps = max(2.2, min(maxLiveSpeedMps, speedKmh / 3.6))
                let liveEst = remainingMeters / speedMps
                remDur = amapRemDur * 0.65 + liveEst * 0.35
            } else {
                remDur = amapRemDur
            }

            // 6. Smooth dynamic zoom & unified Web Mercator projection for BOTH tile raster and vector route
            let targetMpp = selectHudMetersPerPx(speedKmh: speedKmh, distToTurnMeters: distToTurn)
            if !hasZoomInit {
                smoothedMetersPerPx = targetMpp
                hasZoomInit = true
            } else {
                let zoomAlpha = 1.0 - exp(-dt / 0.45)
                smoothedMetersPerPx += (targetMpp - smoothedMetersPerPx) * zoomAlpha
            }

            let riderHeading: Double
            if hasMovingHeading {
                riderHeading = smoothedHeadingDeg
            } else {
                riderHeading = lookaheadRouteBearingLocked(fromIndex: bestSegIdx, fallback: smoothedHeadingDeg)
            }
            let cameraHeading: Double = effectiveNorthUp ? 0.0 : riderHeading

            // Lane-faithful soft road snapping:
            // Only absorb small single-lane GPS jitter (<= 3.5 m full, tapering to 0 at 7.5 m) while moving along
            // the route with an aligned GNSS course. Never teleport a stationary rider or a rider on the left side
            // / opposite non-motorized lane across a wide road onto Amap's right-side route centerline.
            let segBearing = flattened[min(bestSegIdx, flattened.count - 1)].segBearingDeg
            let targetSnapWeight = computeRouteSnapWeight(
                crossTrackMeters: bestDist,
                speedKmh: speedKmh,
                gpsAccuracyMeters: gpsAccuracyMeters,
                hasValidCurrentFix: hasValidCurrentFix,
                hasReliableCourse: hasReliableCourse,
                headingDegrees: riderHeading,
                segmentBearingDegrees: segBearing
            )
            if !hasSnapInit {
                smoothedSnapWeight = targetSnapWeight
                hasSnapInit = true
            } else {
                let snapAlpha = 1.0 - exp(-dt / 0.35)
                smoothedSnapWeight += (targetSnapWeight - smoothedSnapWeight) * snapAlpha
            }
            let snapW = min(1.0, max(0.0, smoothedSnapWeight))
            let cameraGcj: NavigationGeoPoint
            if snapW <= 1e-4 {
                cameraGcj = riderGcj
            } else if snapW >= 1.0 - 1e-4 {
                cameraGcj = bestProj
            } else {
                var snapLng = riderGcj.longitude + GeoCoordMath.shortestLngDeltaDeg(from: riderGcj.longitude, to: bestProj.longitude) * snapW
                if snapLng > 180.0 { snapLng -= 360.0 }
                if snapLng < -180.0 { snapLng += 360.0 }
                cameraGcj = NavigationGeoPoint(
                    latitude: riderGcj.latitude + (bestProj.latitude - riderGcj.latitude) * snapW,
                    longitude: snapLng
                )
            }

            let projZoom = tileAlignment?.zoom ?? 16
            let tileMpp = GeoCoordMath.metersPerPixel(latitude: cameraGcj.latitude, zoom: projZoom)
            let effectiveScale = min(2.2, max(0.65, tileMpp / max(0.5, smoothedMetersPerPx)))
            let effectiveMpp = tileMpp / effectiveScale
            let cameraWorld = GeoCoordMath.latLngToWorldPx(cameraGcj, zoom: projZoom)

            let (passedPts, upcomingPts) = projectRoutePolylinesMercatorLocked(
                cameraWorld: cameraWorld,
                projZoom: projZoom,
                effectiveScale: effectiveScale,
                cameraHeadingDeg: cameraHeading,
                effectiveMetersPerPx: effectiveMpp,
                matchedIndex: bestSegIdx,
                projectedRoadPoint: bestProj
            )

            let turnVertexIdx = stepEndVertexIndex[activeStepIdx]
            let turnPt = projectMercatorPoint(
                flattened[turnVertexIdx].point,
                cameraWorld: cameraWorld,
                projZoom: projZoom,
                effectiveScale: effectiveScale,
                cameraHeadingDeg: cameraHeading
            )
            let isFullScreenTile = (tileAlignment?.tileSizePx ?? 512) >= 900
            let turnBoundX = isFullScreenTile ? 460.0 : 135.0
            let turnBoundY = isFullScreenTile ? 420.0 : 185.0
            let hasTurnPt = abs(turnPt.x) <= turnBoundX && abs(turnPt.y) <= turnBoundY && status != .arrived

            let destPt = projectMercatorPoint(
                route.destination,
                cameraWorld: cameraWorld,
                projZoom: projZoom,
                effectiveScale: effectiveScale,
                cameraHeadingDeg: cameraHeading
            )
            let hasDestPt = abs(destPt.x) <= turnBoundX && abs(destPt.y) <= turnBoundY

            let tileProj = simpleMode
                ? (hasTile: false, offX: 0.0, offY: 0.0, scale: 1.0, tilePx: 512.0, token: 0)
                : computeTileProjection(
                    cameraWorld: cameraWorld,
                    effectiveScale: effectiveScale,
                    tileAlignment: tileAlignment
                )

            let hud = NavigationHUDState(
                status: status,
                travelMode: route.travelMode,
                destinationName: route.destinationName,
                maneuver: displayManeuver,
                nextTurnDistanceMeters: distToTurn,
                nextRoadName: nextRoad,
                instructionText: instr,
                remainingDistanceMeters: remainingMeters,
                remainingDurationSeconds: remDur.isFinite ? max(0.0, remDur) : 0.0,
                routeProgress: progress,
                offRouteMeters: bestDist.isFinite ? bestDist : 0.0,
                hasMapBackdrop: tileProj.hasTile,
                mapBackdropOffsetX: tileProj.offX,
                mapBackdropOffsetY: tileProj.offY,
                mapBackdropScale: tileProj.scale,
                mapBackdropTilePx: tileProj.tilePx,
                mapBackdropToken: tileProj.token,
                mapHeadingDeg: cameraHeading,
                riderHeadingDeg: riderHeading,
                isNorthUp: effectiveNorthUp,
                mapScaleMetersPerPx: effectiveMpp,
                upcomingPoints: upcomingPts,
                passedPoints: passedPts,
                hasNextTurnPoint: hasTurnPt,
                nextTurnX: turnPt.x,
                nextTurnY: turnPt.y,
                hasDestPoint: hasDestPt,
                destX: destPt.x,
                destY: destPt.y,
                isDemoRoute: false,
                simpleMode: simpleMode
            )
            // Emit one-shot `.arrived` event for callers, then immediately clear active route & stop navigation.
            if status == .arrived {
                stopNavigationLocked()
            }
            return UpdateOutput(hudState: hud, shouldRequestReroute: shouldReroute, currentGcj02: gcjPoint)
        }
    }

    // MARK: - Demo Preview Helper

    public static func makeDemoHUDState(
        elapsedSec: Double,
        speedKmh: Double,
        headingDegrees: Double,
        simpleMode: Bool = false
    ) -> NavigationHUDState {
        let cycleSec = 42.0
        let phase = elapsedSec.truncatingRemainder(dividingBy: cycleSec)
        let normPhase = phase < 0 ? phase + cycleSec : phase
        let cycleDist = 420.0
        let turnDist = max(18.0, cycleDist * (1.0 - normPhase / cycleSec))
        let remDist = max(320.0, 3_420.0 - normPhase * 18.0)
        let remDur = max(75.0, remDist / 6.2)
        let progress = min(0.92, max(0.18, 1.0 - remDist / 4_800.0))

        let legIndex = Int(floor(elapsedSec / cycleSec)) % 3
        let maneuver: NavigationManeuver
        let roadName: String
        let turnDir: Double
        switch (legIndex < 0 ? legIndex + 3 : legIndex) {
        case 0:
            maneuver = .left
            roadName = "望京街"
            turnDir = -1.0
        case 1:
            maneuver = .right
            roadName = "阜通东大街"
            turnDir = 1.0
        default:
            maneuver = .slightRight
            roadName = "滨河骑行道"
            turnDir = 0.55
        }

        let mPerPx = 1.65
        let turnY = -min(108.0, max(20.0, turnDist / mPerPx))
        let passed: [NavigationMapPoint] = [
            NavigationMapPoint(x: 0.0, y: 58.0),
            NavigationMapPoint(x: 0.0, y: 28.0),
            NavigationMapPoint(x: 0.0, y: 0.0)
        ]
        var upcoming: [NavigationMapPoint] = [
            NavigationMapPoint(x: 0.0, y: 0.0),
            NavigationMapPoint(x: 0.0, y: turnY * 0.5),
            NavigationMapPoint(x: 0.0, y: turnY)
        ]
        if abs(turnDir) > 0.7 {
            upcoming.append(NavigationMapPoint(x: turnDir * 24.0, y: turnY - 6.0))
            upcoming.append(NavigationMapPoint(x: turnDir * 68.0, y: turnY - 8.0))
            upcoming.append(NavigationMapPoint(x: turnDir * 98.0, y: turnY - 22.0))
        } else {
            upcoming.append(NavigationMapPoint(x: turnDir * 28.0, y: turnY - 26.0))
            upcoming.append(NavigationMapPoint(x: turnDir * 56.0, y: turnY - 62.0))
        }

        return NavigationHUDState(
            status: .navigating,
            travelMode: .electrobike,
            destinationName: "奥林匹克森林公园",
            maneuver: maneuver,
            nextTurnDistanceMeters: turnDist,
            nextRoadName: roadName,
            instructionText: "前方\(Int(turnDist.rounded()))米\(maneuver.shortChineseAction)进入\(roadName)",
            remainingDistanceMeters: remDist,
            remainingDurationSeconds: remDur,
            routeProgress: progress,
            offRouteMeters: 0.0,
            hasMapBackdrop: false,
            mapBackdropOffsetX: 0.0,
            mapBackdropOffsetY: 0.0,
            mapBackdropScale: 1.0,
            mapBackdropToken: 0,
            mapHeadingDeg: GeoCoordMath.normalizeDegrees(headingDegrees),
            mapScaleMetersPerPx: mPerPx,
            upcomingPoints: upcoming,
            passedPoints: passed,
            hasNextTurnPoint: true,
            nextTurnX: 0.0,
            nextTurnY: turnY,
            hasDestPoint: false,
            destX: 0.0,
            destY: 0.0,
            isDemoRoute: true,
            simpleMode: simpleMode
        )
    }

    // MARK: - Internal Projection & Route Flattening

    private func rebuildFlattenedRouteLocked(_ route: NavigationRoute) {
        flattened.removeAll(keepingCapacity: true)
        stepEndCumulativeMeters.removeAll(keepingCapacity: true)
        stepEndVertexIndex.removeAll(keepingCapacity: true)

        var cum = 0.0
        for (stepIdx, step) in route.steps.enumerated() {
            for pt in step.polyline {
                if let prev = flattened.last {
                    let seg = GeoCoordMath.haversineMeters(prev.point, pt)
                    if seg < 0.25 {
                        continue
                    }
                    cum += seg
                }
                flattened.append(FlattenedVertex(point: pt, cumulativeMeters: cum, stepIndex: stepIdx, segBearingDeg: 0.0))
            }
            stepEndCumulativeMeters.append(cum)
            stepEndVertexIndex.append(max(0, flattened.count - 1))
        }

        if flattened.count >= 2 {
            for i in 0..<(flattened.count - 1) {
                flattened[i].segBearingDeg = GeoCoordMath.initialBearingDeg(from: flattened[i].point, to: flattened[i + 1].point)
            }
            flattened[flattened.count - 1].segBearingDeg = flattened[flattened.count - 2].segBearingDeg
        }
    }

    private func lookaheadRouteBearingLocked(fromIndex idx: Int, fallback: Double) -> Double {
        guard flattened.count >= 2 else { return fallback }
        let startIdx = min(max(0, idx), flattened.count - 2)
        let baseCum = flattened[startIdx].cumulativeMeters
        var targetIdx = startIdx + 1
        while targetIdx < flattened.count - 1 && (flattened[targetIdx].cumulativeMeters - baseCum) < 25.0 {
            targetIdx += 1
        }
        let dist = GeoCoordMath.haversineMeters(flattened[startIdx].point, flattened[targetIdx].point)
        if dist < 1.0 {
            return flattened[startIdx].segBearingDeg
        }
        return GeoCoordMath.initialBearingDeg(from: flattened[startIdx].point, to: flattened[targetIdx].point)
    }

    private func resolveActiveStepIndexLocked(cumulativeMeters: Double, matchedStepIndex: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        for idx in 0..<count {
            let endCum = stepEndCumulativeMeters[idx]
            if cumulativeMeters < endCum - 1.5 {
                if idx < matchedStepIndex && cumulativeMeters >= endCum - 4.0 {
                    continue
                }
                return idx
            }
        }
        return count - 1
    }

    private func computeRemainingAmapDurationLocked(
        route: NavigationRoute,
        activeStepIdx: Int,
        distRemainingInStep: Double,
        remainingMeters: Double,
        totalRouteLen: Double
    ) -> Double {
        guard activeStepIdx < route.steps.count else { return 0.0 }
        let cur = route.steps[activeStepIdx]
        let stepStartCum = activeStepIdx == 0 ? 0.0 : stepEndCumulativeMeters[activeStepIdx - 1]
        let stepGeoLen = max(0.0, stepEndCumulativeMeters[activeStepIdx] - stepStartCum)
        let denom = stepGeoLen > 1.0 ? stepGeoLen : cur.distanceMeters
        let curFrac = denom > 1.0 ? min(1.0, max(0.0, distRemainingInStep / denom)) : 0.0
        var total = max(0.0, cur.durationSeconds) * curFrac
        if activeStepIdx + 1 < route.steps.count {
            for i in (activeStepIdx + 1)..<route.steps.count {
                total += max(0.0, route.steps[i].durationSeconds)
            }
        }
        if total <= 0.1 && route.totalDurationSeconds > 0.0 && totalRouteLen > 1.0 {
            return max(0.0, route.totalDurationSeconds * (remainingMeters / totalRouteLen))
        }
        return max(0.0, total)
    }

    private func computeRouteSnapWeight(
        crossTrackMeters: Double,
        speedKmh: Double,
        gpsAccuracyMeters: Double,
        hasValidCurrentFix: Bool,
        hasReliableCourse: Bool,
        headingDegrees: Double,
        segmentBearingDegrees: Double
    ) -> Double {
        guard hasValidCurrentFix,
              gpsAccuracyMeters >= 0.0,
              gpsAccuracyMeters <= 25.0,
              hasReliableCourse,
              speedKmh >= 5.0,
              crossTrackMeters.isFinite,
              crossTrackMeters < 7.5 else {
            return 0.0
        }
        let ang = abs(GeoCoordMath.shortestAngleDeltaDeg(from: headingDegrees, to: segmentBearingDegrees))
        guard ang < 40.0 else {
            return 0.0
        }
        let distFactor: Double
        if crossTrackMeters <= 3.5 {
            distFactor = 1.0
        } else {
            distFactor = (7.5 - crossTrackMeters) / 4.0
        }
        let speedFactor = speedKmh >= 8.0 ? 1.0 : (speedKmh - 5.0) / 3.0
        let angleFactor = ang <= 25.0 ? 1.0 : (40.0 - ang) / 15.0
        return min(1.0, max(0.0, distFactor * speedFactor * angleFactor))
    }

    private func selectHudMetersPerPx(speedKmh: Double, distToTurnMeters: Double) -> Double {
        if distToTurnMeters > 0.0 && distToTurnMeters < 110.0 {
            return 1.25
        }
        if speedKmh >= 65.0 {
            return 2.65
        }
        if speedKmh >= 42.0 {
            return 2.30
        }
        if speedKmh >= 24.0 {
            return 1.80
        }
        return 1.45
    }

    private func projectMercatorPoint(
        _ target: NavigationGeoPoint,
        cameraWorld: GeoCoordMath.MercatorPixel,
        projZoom: Int,
        effectiveScale: Double,
        cameraHeadingDeg: Double
    ) -> NavigationMapPoint {
        let tw = GeoCoordMath.latLngToWorldPx(target, zoom: projZoom)
        let dxPx = (tw.x - cameraWorld.x) * effectiveScale
        let dyPx = (tw.y - cameraWorld.y) * effectiveScale
        let rad = cameraHeadingDeg * .pi / 180.0
        let cosH = cos(rad)
        let sinH = sin(rad)
        // Rotate by -heading so cameraHeading points straight up (-Y)
        let rx = dxPx * cosH + dyPx * sinH
        let ry = -dxPx * sinH + dyPx * cosH
        return NavigationMapPoint(x: rx, y: ry)
    }

    private func projectRoutePolylinesMercatorLocked(
        cameraWorld: GeoCoordMath.MercatorPixel,
        projZoom: Int,
        effectiveScale: Double,
        cameraHeadingDeg: Double,
        effectiveMetersPerPx: Double,
        matchedIndex: Int,
        projectedRoadPoint: NavigationGeoPoint
    ) -> (passed: [NavigationMapPoint], upcoming: [NavigationMapPoint]) {
        guard !flattened.isEmpty else { return ([], []) }

        let backLimitMeters = 180.0
        let aheadLimitMeters = max(560.0, effectiveMetersPerPx * 340.0)
        let safeIdx = min(matchedIndex, flattened.count - 1)
        let baseCum = flattened[safeIdx].cumulativeMeters

        // Exact split point on the road in Mercator screen space (stays glued to road even when rider is off-route!)
        let splitPt = projectMercatorPoint(
            projectedRoadPoint,
            cameraWorld: cameraWorld,
            projZoom: projZoom,
            effectiveScale: effectiveScale,
            cameraHeadingDeg: cameraHeadingDeg
        )

        var passed: [NavigationMapPoint] = []
        passed.reserveCapacity(18)
        var backIdx = safeIdx
        while backIdx > 0 && (baseCum - flattened[backIdx].cumulativeMeters) < backLimitMeters {
            backIdx -= 1
        }
        for i in backIdx...safeIdx {
            let p = projectMercatorPoint(
                flattened[i].point,
                cameraWorld: cameraWorld,
                projZoom: projZoom,
                effectiveScale: effectiveScale,
                cameraHeadingDeg: cameraHeadingDeg
            )
            if let last = passed.last {
                let d2 = (p.x - last.x) * (p.x - last.x) + (p.y - last.y) * (p.y - last.y)
                if d2 < 9.0 && i < safeIdx { continue }
            }
            passed.append(p)
        }
        passed.append(splitPt)

        var upcoming: [NavigationMapPoint] = [splitPt]
        upcoming.reserveCapacity(64)
        var idx = min(safeIdx + 1, flattened.count - 1)
        while idx < flattened.count {
            let p = projectMercatorPoint(
                flattened[idx].point,
                cameraWorld: cameraWorld,
                projZoom: projZoom,
                effectiveScale: effectiveScale,
                cameraHeadingDeg: cameraHeadingDeg
            )
            if let last = upcoming.last {
                let d2 = (p.x - last.x) * (p.x - last.x) + (p.y - last.y) * (p.y - last.y)
                if d2 < 6.0 && idx < flattened.count - 1 {
                    idx += 1
                    continue
                }
            }
            upcoming.append(p)
            if (flattened[idx].cumulativeMeters - baseCum) > aheadLimitMeters || upcoming.count >= 96 {
                break
            }
            idx += 1
        }
        return (passed, upcoming)
    }

    private func computeTileProjection(
        cameraWorld: GeoCoordMath.MercatorPixel,
        effectiveScale: Double,
        tileAlignment: NavigationTileAlignment?
    ) -> (hasTile: Bool, offX: Double, offY: Double, scale: Double, tilePx: Double, token: Int) {
        guard let tile = tileAlignment else {
            return (false, 0.0, 0.0, 1.0, 512.0, 0)
        }
        let safeTilePx = Double(max(256, tile.tileSizePx))
        let halfTilePx = safeTilePx * 0.5
        let offX = cameraWorld.x - tile.centerWorldPx.x
        let offY = cameraWorld.y - tile.centerWorldPx.y
        // Check rotated viewport reach from rider anchor against tile half-size (256 px for 512x512, 512 px for 1024x1024)
        let maxReachSrcPx = (safeTilePx >= 900.0 ? 340.0 : 198.0) / max(0.65, effectiveScale)
        let maxAllowedOffset = max(96.0, halfTilePx - maxReachSrcPx * 0.55)
        if abs(offX) > maxAllowedOffset || abs(offY) > maxAllowedOffset {
            return (false, 0.0, 0.0, 1.0, safeTilePx, 0)
        }
        return (true, offX, offY, effectiveScale, safeTilePx, tile.token)
    }

    private func makeIdleOrFreeRideHUDLocked(
        gcjPoint: NavigationGeoPoint?,
        speedKmh: Double,
        dt: Double,
        tileAlignment: NavigationTileAlignment?,
        overrideStatus: NavigationStatus,
        destinationName: String,
        simpleMode: Bool,
        northUp: Bool
    ) -> NavigationHUDState {
        let targetMpp = speedKmh >= 35.0 ? 2.1 : 1.6
        if !hasZoomInit {
            smoothedMetersPerPx = targetMpp
            hasZoomInit = true
        } else {
            smoothedMetersPerPx += (targetMpp - smoothedMetersPerPx) * (1.0 - exp(-dt / 0.45))
        }
        let tileProj: (hasTile: Bool, offX: Double, offY: Double, scale: Double, tilePx: Double, token: Int)
        let effectiveMpp: Double
        if !simpleMode, let gcj = gcjPoint {
            let projZoom = tileAlignment?.zoom ?? 16
            let tileMpp = GeoCoordMath.metersPerPixel(latitude: gcj.latitude, zoom: projZoom)
            let effScale = min(2.2, max(0.65, tileMpp / max(0.5, smoothedMetersPerPx)))
            effectiveMpp = tileMpp / effScale
            let camWorld = GeoCoordMath.latLngToWorldPx(gcj, zoom: projZoom)
            tileProj = computeTileProjection(cameraWorld: camWorld, effectiveScale: effScale, tileAlignment: tileAlignment)
        } else {
            effectiveMpp = smoothedMetersPerPx
            tileProj = (false, 0.0, 0.0, 1.0, 512.0, 0)
        }
        return NavigationHUDState(
            status: overrideStatus,
            travelMode: travelMode,
            destinationName: destinationName,
            maneuver: .straight,
            nextTurnDistanceMeters: 0.0,
            nextRoadName: "",
            instructionText: overrideStatus == .planning ? "正在规划\(travelMode.displayName)路线…" : "",
            remainingDistanceMeters: 0.0,
            remainingDurationSeconds: 0.0,
            routeProgress: 0.0,
            offRouteMeters: 0.0,
            hasMapBackdrop: tileProj.hasTile,
            mapBackdropOffsetX: tileProj.offX,
            mapBackdropOffsetY: tileProj.offY,
            mapBackdropScale: tileProj.scale,
            mapBackdropTilePx: tileProj.tilePx,
            mapBackdropToken: tileProj.token,
            mapHeadingDeg: northUp ? 0.0 : smoothedHeadingDeg,
            riderHeadingDeg: smoothedHeadingDeg,
            isNorthUp: northUp,
            mapScaleMetersPerPx: effectiveMpp,
            upcomingPoints: [],
            passedPoints: [],
            hasNextTurnPoint: false,
            nextTurnX: 0.0,
            nextTurnY: 0.0,
            hasDestPoint: false,
            destX: 0.0,
            destY: 0.0,
            isDemoRoute: false,
            simpleMode: simpleMode
        )
    }
}
