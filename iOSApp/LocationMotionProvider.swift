// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

#if os(iOS)
import CoreLocation
import CoreMotion
import Foundation
import UIKit

#if canImport(NinebotDashCore)
import NinebotDashCore
#endif

/// Collects vehicular GNSS speed/distance/heading/altitude fused with 50 Hz 6-axis
/// magnetometer-free horizontal IMU acceleration (`.xArbitraryZVertical`) via
/// `SpeedFusionEngine` (Smith Predictor delay compensation + ZUPT).
final class LocationMotionProvider: NSObject, CLLocationManagerDelegate {
    private let lock = NSLock()
    private let locationManager = CLLocationManager()
    private let motionManager = CMMotionManager()
    private let fusion = SpeedFusionEngine()
    private let motionQueue: OperationQueue = {
        let q = OperationQueue()
        q.name = "NinebotDash.motion"
        q.maxConcurrentOperationCount = 1
        q.qualityOfService = .userInteractive
        return q
    }()

    struct LiveGPSCoordinate: Sendable {
        let latitude: Double
        let longitude: Double
        let accuracyMeters: Double
        let courseDegrees: Double?
        let fixUptime: Double
    }

    private var maxSpeedKmh: Double = 0
    private var tripDistanceMeters: Double = 0
    private var tripStartedAt: Date?
    private var lastValidLocation: CLLocation?
    private var lastCourseAnchorLocation: CLLocation?
    private var latestValidCoordinate: LiveGPSCoordinate?
    private var altitudeMeters: Double = 0
    private var headingDegrees: Double = 0
    private var gpsAccuracyMeters: Double = -1
    private var hasGPSFix: Bool = false

    private var rawRollDeg: Double = 0
    private var rollZeroOffsetDeg: Double = 0
    private var smoothedLeanDeg: Double = 0
    private var maxLeftLeanDeg: Double = 0
    private var maxRightLeanDeg: Double = 0

    private var speedHistory: [Double] = []
    private var lastHistoryRecordedAt: TimeInterval = 0
    private var lastGPSDiagLogAt: TimeInterval = 0

    private var loggedFirstIMUSample: Bool = false
    private var imuRateWindowStart: TimeInterval = 0
    private var imuRateWindowCount: Int = 0
    private var measuredIMUHZ: Double = 0

    // Main-thread-only lifecycle state
    private var isStarted: Bool = false
    private var isPausedForBackground: Bool = false
    private var backgroundLocationEnabled: Bool = false
    private var isLocationUpdating: Bool = false
    private var isMotionUpdating: Bool = false
    private var hasLoggedAuthReady: Bool = false
    private var hasLoggedMotionStart: Bool = false

    var onLog: ((String) -> Void)?

    var imuFusionEnabled: Bool {
        get { lock.withLock { fusion.fusionEnabled } }
        set { lock.withLock { fusion.fusionEnabled = newValue } }
    }

    var gpsInternalLagSeconds: Double {
        get { lock.withLock { fusion.gpsInternalLagSeconds } }
        set { lock.withLock { fusion.gpsInternalLagSeconds = newValue } }
    }

    var latestCoordinate: LiveGPSCoordinate? {
        lock.withLock { latestValidCoordinate }
    }

    override init() {
        super.init()
        locationManager.delegate = self
        // `.otherNavigation` + `BestForNavigation` retains Apple's high-frequency GNSS Doppler tracking
        // for two-wheelers while disabling `.automotiveNavigation`'s car-lane road-snapping that pulls
        // riders in non-motorized / left-side lanes onto motorized carriageways.
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.activityType = .otherNavigation
        locationManager.distanceFilter = kCLDistanceFilterNone
        locationManager.pausesLocationUpdatesAutomatically = false
        // Keep background location OFF by default; only enabled while Ninebot projection is active.
        locationManager.allowsBackgroundLocationUpdates = false
        locationManager.showsBackgroundLocationIndicator = false
    }

    func start() {
        performOnMain {
            self.isStarted = true
            let inBackground = UIApplication.shared.applicationState == .background
            self.isPausedForBackground = inBackground && !self.backgroundLocationEnabled

            let status = self.locationManager.authorizationStatus
            if status == .notDetermined {
                self.locationManager.requestWhenInUseAuthorization()
            }
            guard !self.isPausedForBackground else { return }
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                self.applyLocationTrackingState()
            }
            self.startMotionTrackingIfNeeded()
        }
    }

    /// Enables or disables background GPS updates and iOS's blue background-location indicator.
    /// Should only be enabled while Ninebot dashboard projection is running.
    func setBackgroundLocationEnabled(_ enabled: Bool) {
        performOnMain {
            let changed = self.backgroundLocationEnabled != enabled
            self.backgroundLocationEnabled = enabled

            if enabled {
                self.isPausedForBackground = false
                let status = self.locationManager.authorizationStatus
                if status == .notDetermined {
                    self.locationManager.requestWhenInUseAuthorization()
                } else if status == .authorizedWhenInUse {
                    self.locationManager.requestAlwaysAuthorization()
                }
                if status == .authorizedWhenInUse || status == .authorizedAlways {
                    self.applyLocationTrackingState()
                }
                if self.isStarted {
                    self.startMotionTrackingIfNeeded()
                }
                if changed {
                    self.onLog?("已开启后台定位（投屏期间生效）")
                }
            } else {
                self.locationManager.allowsBackgroundLocationUpdates = false
                self.locationManager.showsBackgroundLocationIndicator = false
                if UIApplication.shared.applicationState == .background {
                    self.pauseForBackgroundOnMain()
                } else if changed {
                    self.onLog?("已关闭后台定位（仅前台活跃，退后台自动暂停）")
                }
            }
        }
    }

    /// Pauses GPS, heading, and 50 Hz IMU when entering background without active projection,
    /// preserving trip totals while clearing transient filter state.
    func pauseForBackground() {
        performOnMain {
            self.pauseForBackgroundOnMain()
        }
    }

    /// Resumes foreground GPS, heading, and 50 Hz IMU when returning from an idle background pause.
    func resumeFromBackgroundIfNeeded() {
        performOnMain {
            guard self.isStarted, self.isPausedForBackground else { return }
            self.isPausedForBackground = false
            let status = self.locationManager.authorizationStatus
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                self.applyLocationTrackingState()
            }
            self.startMotionTrackingIfNeeded()
            self.onLog?("回到前台，已恢复 GPS 与惯导采集")
        }
    }

    func stop() {
        performOnMain {
            self.isStarted = false
            self.backgroundLocationEnabled = false
            self.isPausedForBackground = false
            self.locationManager.allowsBackgroundLocationUpdates = false
            self.locationManager.showsBackgroundLocationIndicator = false
            self.locationManager.stopUpdatingLocation()
            if CLLocationManager.headingAvailable() {
                self.locationManager.stopUpdatingHeading()
            }
            self.isLocationUpdating = false
            self.motionManager.stopDeviceMotionUpdates()
            self.isMotionUpdating = false
        }
    }

    func zeroLeanAngle() {
        lock.withLock {
            rollZeroOffsetDeg = rawRollDeg
            smoothedLeanDeg = 0
        }
        onLog?("压弯倾角已归零校准")
    }

    func resetTrip() {
        lock.withLock {
            maxSpeedKmh = 0
            tripDistanceMeters = 0
            tripStartedAt = Date()
            lastValidLocation = nil
            lastCourseAnchorLocation = nil
            maxLeftLeanDeg = 0
            maxRightLeanDeg = 0
            speedHistory.removeAll()
        }
        onLog?("本次骑行里程与极速记录已清零")
    }

    func controllerLeadDiagnostics(
        windowSec: TimeInterval,
        nowUptime: TimeInterval
    ) -> (imuDeltaKmh: Double, rawGpsSpeedKmh: Double, forwardAccelMps2: Double) {
        lock.withLock {
            let delta = fusion.recentForwardDeltaKmh(windowSec: windowSec, nowUptime: nowUptime)
            let gps = fusion.latestRawGpsSpeedKmh
            let aFwd = fusion.forwardG * 9.80665
            return (delta, gps, aFwd)
        }
    }

    func currentSnapshot(
        dashboardConnected: Bool,
        maxScaleKmh: Double,
        batteryLevel: Double,
        isCharging: Bool
    ) -> TelemetrySnapshot {
        return lock.withLock {
            let now = Date()
            let duration = tripStartedAt.map { now.timeIntervalSince($0) } ?? 0
            let tripKm = tripDistanceMeters / 1000.0
            let avgKmh = duration >= 5 ? (tripKm / (duration / 3600.0)) : 0
            let currentSpeed = fusion.speedKmh
            if currentSpeed > maxSpeedKmh {
                maxSpeedKmh = currentSpeed
            }

            return TelemetrySnapshot(
                speedKmh: currentSpeed,
                maxSpeedKmh: maxSpeedKmh,
                avgSpeedKmh: avgKmh,
                tripDistanceKm: tripKm,
                tripDurationSec: duration,
                altitudeMeters: altitudeMeters,
                headingDegrees: headingDegrees,
                gpsAccuracyMeters: gpsAccuracyMeters,
                hasGPSFix: hasGPSFix,
                leanAngleDeg: smoothedLeanDeg,
                maxLeftLeanDeg: maxLeftLeanDeg,
                maxRightLeanDeg: maxRightLeanDeg,
                longitudinalG: fusion.forwardG,
                batteryLevel: batteryLevel,
                isCharging: isCharging,
                speedHistory: speedHistory,
                timestamp: now,
                isSimulated: false,
                dashboardConnected: dashboardConnected,
                maxScaleKmh: maxScaleKmh
            )
        }
    }

    // MARK: - CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        if status == .authorizedWhenInUse || status == .authorizedAlways {
            if isStarted && (!isPausedForBackground || backgroundLocationEnabled) {
                isPausedForBackground = false
                applyLocationTrackingState()
            }
            if !hasLoggedAuthReady {
                hasLoggedAuthReady = true
                onLog?("GPS 定位权限已就绪（骑行高精度定位 + 50Hz Smith Predictor 延迟补偿）")
            }
        } else if status == .denied || status == .restricted {
            hasLoggedAuthReady = false
            onLog?("未获得定位权限，请在系统设置中开启位置权限以读取 GPS 速度")
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard !isPausedForBackground || backgroundLocationEnabled else { return }
        guard let loc = locations.last else { return }
        let acc = loc.horizontalAccuracy
        let validFix = acc >= 0 && acc <= 65
        let uptime = ProcessInfo.processInfo.systemUptime
        let fixAge = max(0, Date().timeIntervalSince(loc.timestamp))

        var diagLog: String?

        lock.withLock {
            gpsAccuracyMeters = acc
            hasGPSFix = validFix
            guard validFix else { return }

            if tripStartedAt == nil {
                tripStartedAt = loc.timestamp
            }

            // Primary: hardware GNSS Doppler `loc.speed` (>= 0)
            // Fallback when `loc.speed < 0` (e.g. startup or weak sky view): coordinate delta / dt
            var measuredSpeedMps: Double?
            var effectiveSpeedAccuracyMps: Double = loc.speedAccuracy
            if loc.speed >= 0 {
                measuredSpeedMps = loc.speed
            } else if let prev = lastValidLocation, acc <= 35, prev.horizontalAccuracy <= 35 {
                let dt = loc.timestamp.timeIntervalSince(prev.timestamp)
                if dt >= 0.4 && dt <= 3.0 {
                    let dist = loc.distance(from: prev)
                    if dist >= 2.0 && dist <= 90 {
                        measuredSpeedMps = dist / dt
                        effectiveSpeedAccuracyMps = max(3.0, max(acc, prev.horizontalAccuracy) / 5.0)
                    } else if dist < 1.2 && acc <= 20 && prev.horizontalAccuracy <= 20 {
                        measuredSpeedMps = 0
                        effectiveSpeedAccuracyMps = 1.5
                    }
                }
            }

            if let speedMps = measuredSpeedMps {
                let courseDeg: Double? = loc.course >= 0 ? loc.course : nil
                fusion.ingestGPSSpeed(
                    gpsSpeedMps: speedMps,
                    speedAccuracyMps: effectiveSpeedAccuracyMps,
                    fixAgeSeconds: fixAge,
                    uptime: uptime,
                    courseDegrees: courseDeg,
                    courseAccuracyDeg: loc.courseAccuracy
                )
            }

            let fusedKmh = fusion.speedKmh
            maxSpeedKmh = max(maxSpeedKmh, fusedKmh)

            if loc.verticalAccuracy >= 0 {
                altitudeMeters = loc.altitude
            }

            // Only emit a movement course when GNSS reports a valid, accurate heading while actually moving,
            // falling back to verified displacement bearing (>= 4.5 m) so stale standstill courses never skew the map.
            let gnssSpeedMps = measuredSpeedMps ?? 0.0
            let courseAccOk = loc.courseAccuracy >= 0.0 && loc.courseAccuracy <= 45.0
            var reliableCourseDeg: Double?
            if loc.course >= 0.0 && courseAccOk && gnssSpeedMps >= 1.2 {
                reliableCourseDeg = loc.course
                if acc <= 25.0 {
                    lastCourseAnchorLocation = loc
                }
            } else if acc <= 25.0 {
                if let anchor = lastCourseAnchorLocation {
                    let dt = loc.timestamp.timeIntervalSince(anchor.timestamp)
                    if dt < 0.0 || dt > 6.0 {
                        lastCourseAnchorLocation = loc
                    } else if dt >= 0.4 {
                        let disp = loc.distance(from: anchor)
                        if disp >= 4.5 && (disp / dt) >= 1.2 {
                            reliableCourseDeg = GeoCoordMath.initialBearingDeg(
                                from: NavigationGeoPoint(latitude: anchor.coordinate.latitude, longitude: anchor.coordinate.longitude),
                                to: NavigationGeoPoint(latitude: loc.coordinate.latitude, longitude: loc.coordinate.longitude)
                            )
                            lastCourseAnchorLocation = loc
                        }
                    }
                } else {
                    lastCourseAnchorLocation = loc
                }
            }
            if let reliableCourseDeg {
                headingDegrees = reliableCourseDeg
            }

            if let prev = lastValidLocation, acc <= 35 {
                let delta = loc.distance(from: prev)
                if delta >= 1.2 && delta <= 120 {
                    tripDistanceMeters += delta
                }
            }
            lastValidLocation = loc
            latestValidCoordinate = LiveGPSCoordinate(
                latitude: loc.coordinate.latitude,
                longitude: loc.coordinate.longitude,
                accuracyMeters: acc,
                courseDegrees: reliableCourseDeg,
                fixUptime: max(0.0, uptime - max(0.0, fixAge))
            )

            if uptime - lastHistoryRecordedAt >= 0.4 || speedHistory.isEmpty {
                lastHistoryRecordedAt = uptime
                speedHistory.append(fusedKmh)
                if speedHistory.count > 60 {
                    speedHistory.removeFirst(speedHistory.count - 60)
                }
            }

            let diag = fusion.diagnostics
            let isActiveMotion = fusedKmh >= 1.5 || (measuredSpeedMps ?? 0) >= 0.5 || abs(diag.lastForwardAccelMps2) >= 0.6
            if uptime - lastGPSDiagLogAt >= 2.0 && isActiveMotion {
                lastGPSDiagLogAt = uptime
                let rawText = measuredSpeedMps.map { String(format: "%.1f", $0 * 3.6) } ?? "--"
                let curText = String(format: "%.1f", measuredSpeedMps != nil ? diag.preFusionKmh : fusedKmh)
                let targetText = measuredSpeedMps != nil ? String(format: "%.1f", diag.targetKmh) : "--"
                let deltaText = measuredSpeedMps != nil ? String(format: "%+.1f", diag.imuDeltaKmhOverTau) : "--"
                let zuptTag = diag.isStationaryLocked ? " · ZUPT锁0" : ""
                diagLog = String(
                    format: "GPS 采样：原始=%@ | 当前=%@ -> 目标=%@ km/h (ΔIMU=%@, τ=%.1fs) | IMU=%.0fHz aFwd=%+.2fm/s² | 精度=±%.0fm 延迟=%.0fms%@",
                    rawText,
                    curText,
                    targetText,
                    deltaText,
                    diag.effectiveLagSec,
                    measuredIMUHZ,
                    diag.lastForwardAccelMps2,
                    acc,
                    fixAge * 1000.0,
                    zuptTag
                )
            }
        }

        if let diagLog {
            onLog?(diagLog)
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        guard !isPausedForBackground || backgroundLocationEnabled else { return }
        guard newHeading.headingAccuracy >= 0 && newHeading.headingAccuracy <= 35.0 else { return }
        let deg = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        lock.withLock {
            if fusion.speedKmh < 4.0 {
                headingDegrees = deg
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        onLog?("定位回调提示：\(error.localizedDescription)")
    }

    // MARK: - Private

    private func performOnMain(_ block: @escaping () -> Void) {
        if Thread.isMainThread {
            block()
        } else {
            DispatchQueue.main.async(execute: block)
        }
    }

    private func pauseForBackgroundOnMain() {
        guard !backgroundLocationEnabled else { return }
        let wasActive = isLocationUpdating || isMotionUpdating || !isPausedForBackground
        isPausedForBackground = true
        locationManager.allowsBackgroundLocationUpdates = false
        locationManager.showsBackgroundLocationIndicator = false
        if isLocationUpdating {
            locationManager.stopUpdatingLocation()
            if CLLocationManager.headingAvailable() {
                locationManager.stopUpdatingHeading()
            }
            isLocationUpdating = false
        }
        if isMotionUpdating {
            motionManager.stopDeviceMotionUpdates()
            isMotionUpdating = false
        }
        lock.withLock {
            lastValidLocation = nil
            lastCourseAnchorLocation = nil
            imuRateWindowStart = 0
            imuRateWindowCount = 0
            measuredIMUHZ = 0
            fusion.reset()
        }
        if wasActive {
            onLog?("未开启投屏，退入后台已暂停 GPS 与惯导采集")
        }
    }

    private func applyLocationTrackingState() {
        locationManager.allowsBackgroundLocationUpdates = backgroundLocationEnabled
        locationManager.showsBackgroundLocationIndicator = backgroundLocationEnabled
        if !isLocationUpdating {
            locationManager.startUpdatingLocation()
            if CLLocationManager.headingAvailable() {
                locationManager.startUpdatingHeading()
            }
            isLocationUpdating = true
        }
    }

    private func startMotionTrackingIfNeeded() {
        guard !isMotionUpdating else { return }
        guard motionManager.isDeviceMotionAvailable else {
            if !hasLoggedMotionStart {
                hasLoggedMotionStart = true
                onLog?("设备不支持 CoreMotion 惯导，将退化为纯 GPS 测速")
            }
            return
        }

        // Use 6-axis `.xArbitraryZVertical` (gyro + accel, NO magnetometer):
        // - Zero compass calibration stalls near electric scooter motors & batteries
        // - Instant rock-solid 50 Hz callbacks in any phone mount/pocket orientation
        let frame: CMAttitudeReferenceFrame = .xArbitraryZVertical
        motionManager.deviceMotionUpdateInterval = 1.0 / 50.0
        isMotionUpdating = true
        if !hasLoggedMotionStart {
            hasLoggedMotionStart = true
            onLog?("50Hz 六轴惯导已启动（.xArbitraryZVertical，免电机磁干扰）")
        }

        motionManager.startDeviceMotionUpdates(using: frame, to: motionQueue) { [weak self] motion, _ in
            guard let self, let motion else { return }
            let uptime = ProcessInfo.processInfo.systemUptime
            let rollDeg = motion.attitude.roll * 180.0 / .pi
            let rotMag = sqrt(
                motion.rotationRate.x * motion.rotationRate.x
                    + motion.rotationRate.y * motion.rotationRate.y
                    + motion.rotationRate.z * motion.rotationRate.z
            )

            // Convert CoreMotion userAcceleration -> physical acceleration in m/s²
            let axDev = -motion.userAcceleration.x * 9.80665
            let ayDev = -motion.userAcceleration.y * 9.80665
            let azDev = -motion.userAcceleration.z * 9.80665

            // Rotate device -> horizontal world plane using rotationMatrix, self-verified against gravity == (0,0,-1)
            let m = motion.attitude.rotationMatrix
            let g = motion.gravity
            let gzTranspose = m.m13 * g.x + m.m23 * g.y + m.m33 * g.z
            let gzDirect = m.m31 * g.x + m.m32 * g.y + m.m33 * g.z
            let useTranspose = abs(gzTranspose + 1.0) <= abs(gzDirect + 1.0)

            let worldX: Double
            let worldY: Double
            if useTranspose {
                worldX = m.m11 * axDev + m.m21 * ayDev + m.m31 * azDev
                worldY = m.m12 * axDev + m.m22 * ayDev + m.m32 * azDev
            } else {
                worldX = m.m11 * axDev + m.m12 * ayDev + m.m13 * azDev
                worldY = m.m21 * axDev + m.m22 * ayDev + m.m23 * azDev
            }

            var firstSampleLog: String?

            self.lock.withLock {
                if !self.loggedFirstIMUSample {
                    self.loggedFirstIMUSample = true
                    self.imuRateWindowStart = uptime
                    self.imuRateWindowCount = 0
                    firstSampleLog = "50Hz 惯导传感器首帧就绪（延迟补偿 τ=\(String(format: "%.1fs", self.fusion.gpsInternalLagSeconds))）"
                } else if self.imuRateWindowStart == 0 {
                    self.imuRateWindowStart = uptime
                    self.imuRateWindowCount = 0
                } else {
                    self.imuRateWindowCount += 1
                    let elapsed = uptime - self.imuRateWindowStart
                    if elapsed >= 2.0 {
                        self.measuredIMUHZ = Double(self.imuRateWindowCount) / elapsed
                        self.imuRateWindowStart = uptime
                        self.imuRateWindowCount = 0
                    }
                }

                self.rawRollDeg = rollDeg
                let relative = min(max(rollDeg - self.rollZeroOffsetDeg, -65), 65)
                self.smoothedLeanDeg = self.smoothedLeanDeg * 0.65 + relative * 0.35

                self.fusion.ingestHorizontalWorldAccel(
                    axMps2: worldX,
                    ayMps2: worldY,
                    rotationRateMag: rotMag,
                    uptime: uptime
                )

                // Record peak lean angles only while smoothly riding (>= 8 km/h and not being picked up/shaken)
                if self.fusion.speedKmh >= 8.0 && rotMag < 2.8 {
                    if self.smoothedLeanDeg < 0 {
                        self.maxLeftLeanDeg = max(self.maxLeftLeanDeg, -self.smoothedLeanDeg)
                    } else {
                        self.maxRightLeanDeg = max(self.maxRightLeanDeg, self.smoothedLeanDeg)
                    }
                }
            }

            if let firstSampleLog {
                self.onLog?(firstSampleLog)
            }
        }
    }
}
#endif
