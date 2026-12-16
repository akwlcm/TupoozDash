// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).
// Modified 2026-12-04 by chang797 for upstream review.

import Foundation

/// Generic, controller-agnostic BLE telemetry client managing connection lifecycle,
/// active read-only polling, write-mode auto-fallback, silent-disconnect watchdog,
/// atomic reconfiguration, exponential backoff reconnect, trip integration,
/// speed refresh rate measurement, and automatic read-only parameter writeback.
public final class ExternalControllerBLEClient {
    public struct TimingConfig: Sendable {
        public var staleFrameTimeoutSec: TimeInterval
        public var watchdogTickSec: TimeInterval
        public var reconnectBaseDelaySec: TimeInterval
        public var reconnectMaxDelaySec: TimeInterval
        public var writeModeFlipTimeoutSec: TimeInterval

        public static let standard = TimingConfig(
            staleFrameTimeoutSec: 5.0,
            watchdogTickSec: 0.5,
            reconnectBaseDelaySec: 2.0,
            reconnectMaxDelaySec: 15.0,
            writeModeFlipTimeoutSec: 3.6
        )

        public init(
            staleFrameTimeoutSec: TimeInterval = 5.0,
            watchdogTickSec: TimeInterval = 0.5,
            reconnectBaseDelaySec: TimeInterval = 2.0,
            reconnectMaxDelaySec: TimeInterval = 15.0,
            writeModeFlipTimeoutSec: TimeInterval = 3.6
        ) {
            self.staleFrameTimeoutSec = max(0.2, staleFrameTimeoutSec)
            self.watchdogTickSec = max(0.05, watchdogTickSec)
            self.reconnectBaseDelaySec = max(0.05, reconnectBaseDelaySec)
            self.reconnectMaxDelaySec = max(self.reconnectBaseDelaySec, reconnectMaxDelaySec)
            self.writeModeFlipTimeoutSec = max(0.15, writeModeFlipTimeoutSec)
        }
    }

    private let transport: ControllerBLETransport
    private let timing: TimingConfig
    private let uptimeProvider: () -> TimeInterval
    private let queue = DispatchQueue(label: "NinebotDash.controller.client", qos: .userInitiated)
    private let stateLock = NSLock()

    private var driver: ExternalControllerDriver = ExternalControllerRegistry.makeDriver(for: .fardriver)
    private var activeConfig: ExternalControllerConfig = .default

    private var userWantsConnection = false
    private var backgroundStandbyMode = false
    private var deferredReconnectAfterStandby = false
    private var hasSentInitialReadOnlyFrames = false
    private var isReconnectingDisconnect = false
    private var reconnectAttempt = 0
    private var connectedAtUptime: TimeInterval = 0
    /// Monotonic uptime of the last USABLE realtime telemetry update (separate from diagnostic `_validFrames`).
    private var lastRealtimeUptime: TimeInterval?
    private var lastWriteUptime: TimeInterval?
    private var preferWriteWithResponse = false
    private var hasFlippedWriteModeInSession = false
    private var lastTripSpeedUptime: TimeInterval = 0
    private var tripActiveDurationSec: TimeInterval = 0
    private var speedWindowStart: TimeInterval = 0
    private var speedWindowCount: Int = 0
    private var watchdogTimer: DispatchSourceTimer?
    private var reconnectWorkItem: DispatchWorkItem?
    private var sessionToken: UInt64 = 0
    private var connectionAttemptToken: UInt64 = 0
    private var nextBurstToken: UInt64 = 0
    private var pendingBurstWorkItems: [UInt64: DispatchWorkItem] = [:]
    private var lastEmittedAutoParams: ExternalControllerAutoParams?
    private var forceNextAutoParamSync = false

    private var _state: ExternalControllerConnectionState = .disconnected
    private var _telemetry = ExternalControllerTelemetry()
    private var _validFrames: UInt64 = 0
    private var _droppedBytes: UInt64 = 0
    private var _measuredSpeedHz: Double = 0

    public var onStateChanged: ((ExternalControllerConnectionState) -> Void)?
    public var onTelemetryUpdated: ((ExternalControllerTelemetry) -> Void)?
    public var onAutoParamsDetected: ((ExternalControllerAutoParams, Bool) -> Void)? // (params, forceOverwriteManual)
    public var onConnectedDeviceUpdated: ((String, String) -> Void)? // (deviceName, deviceID)
    public var onLog: ((String) -> Void)?

    public var state: ExternalControllerConnectionState {
        stateLock.withLock { _state }
    }

    public var telemetry: ExternalControllerTelemetry {
        stateLock.withLock { _telemetry }
    }

    public var frameStats: (valid: UInt64, dropped: UInt64) {
        stateLock.withLock { (_validFrames, _droppedBytes) }
    }

    public var speedPollHz: Double {
        stateLock.withLock { _measuredSpeedHz }
    }

    public init(
        transport: ControllerBLETransport,
        timing: TimingConfig = .standard,
        uptimeProvider: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.transport = transport
        self.timing = timing
        self.uptimeProvider = uptimeProvider
        wireTransportCallbacks()
    }

    deinit {
        disconnect()
    }

    /// Atomically applies config changes on the client queue:
    /// - Calibration-only changes update derived speed/power live without dropping the link.
    /// - Device, kind, or LingBo PIN changes while active atomically replace the session so the new
    ///   driver never sends frames to the previous peripheral.
    public func updateConfig(_ config: ExternalControllerConfig) {
        queue.async { [weak self] in
            guard let self else { return }
            let prev = self.activeConfig
            let normalized = config.normalized()
            let kindChanged = prev.kind != normalized.kind
            let targetChanged = prev.preferredDeviceID != normalized.preferredDeviceID
                || prev.deviceNameHint.caseInsensitiveCompare(normalized.deviceNameHint) != .orderedSame
            let pinChanged = (normalized.kind == .lingbo && prev.lingboBondPassword != normalized.lingboBondPassword)
                || (normalized.kind == .yanxin && prev.yanxinPassword != normalized.yanxinPassword)

            if self.userWantsConnection {
                if !normalized.enabled || !normalized.isDeviceConfigured {
                    self.activeConfig = normalized
                    self.disconnectOnQueue(logMessage: "已关闭外接控制器连接并断开链路")
                    return
                }
                if kindChanged || targetChanged || pinChanged {
                    self.startConnectSessionOnQueue(normalized)
                    return
                }
                self.activeConfig = normalized
                let updated = self.stateLock.withLock { () -> ExternalControllerTelemetry in
                    self.driver.recomputeDerivedMetrics(into: &self._telemetry, config: normalized)
                    return self._telemetry
                }
                self.onTelemetryUpdated?(updated)
            } else {
                self.activeConfig = normalized
                if kindChanged {
                    self.driver = ExternalControllerRegistry.makeDriver(for: normalized.kind)
                    self.lastEmittedAutoParams = nil
                }
                let updated = self.stateLock.withLock { () -> ExternalControllerTelemetry in
                    self.driver.recomputeDerivedMetrics(into: &self._telemetry, config: normalized)
                    return self._telemetry
                }
                self.onTelemetryUpdated?(updated)
            }
        }
    }

    public func connect(config: ExternalControllerConfig) {
        queue.async { [weak self] in
            guard let self else { return }
            self.startConnectSessionOnQueue(config.normalized())
        }
    }

    public func disconnect() {
        queue.async { [weak self] in
            self?.disconnectOnQueue(logMessage: "已主动断开外接控制器连接")
        }
    }

    /// Forces immediate re-emission of currently read controller parameters (or latches next arrival)
    /// so user can tap "重新读取控制器参数" to overwrite any prior manual overrides.
    public func requestReSyncAutoParams() {
        queue.async { [weak self] in
            guard let self else { return }
            let currentParams = self.stateLock.withLock { self._telemetry.autoParams }
            if currentParams.hasAnyValue {
                self.lastEmittedAutoParams = currentParams
                self.forceNextAutoParamSync = false
                self.emitLog("已触发重新同步控制器参数：\(currentParams.userSummaryText)")
                self.onAutoParamsDetected?(currentParams, true)
            } else {
                self.forceNextAutoParamSync = true
                self.lastEmittedAutoParams = nil
                self.emitLog("正在等待控制器下一轮只读参数帧…")
            }
        }
    }

    public func resetTripAndPeaks() {
        queue.async { [weak self] in
            guard let self else { return }
            self.lastTripSpeedUptime = 0
            self.tripActiveDurationSec = 0
            let updated = self.stateLock.withLock { () -> ExternalControllerTelemetry in
                self._telemetry.resetTripAndPeaks()
                return self._telemetry
            }
            self.onTelemetryUpdated?(updated)
        }
    }

    /// Suspends high-frequency watchdog/poll timers and background reconnect backoff while the app
    /// is backgrounded without active projection or HTTP preview clients (Scheme A power saving).
    public func setBackgroundStandbyMode(_ enabled: Bool) {
        queue.async { [weak self] in
            guard let self, self.backgroundStandbyMode != enabled else { return }
            self.backgroundStandbyMode = enabled
            if enabled {
                let hadPendingReconnect = (self.reconnectWorkItem != nil)
                self.cancelTimers()
                if self.userWantsConnection && !self.state.isConnected && hadPendingReconnect {
                    self.deferredReconnectAfterStandby = true
                }
                if self.userWantsConnection {
                    self.emitLog("未推流退入后台，外接控制器蓝牙已进入低功耗待机（暂停轮询与后台重连）")
                }
            } else {
                guard self.userWantsConnection else {
                    self.deferredReconnectAfterStandby = false
                    return
                }
                let now = self.uptimeProvider()
                if self.state.isConnected {
                    self.connectedAtUptime = now
                    if self.lastRealtimeUptime != nil {
                        self.lastRealtimeUptime = now
                    }
                    self.emitLog("回到前台或开始推流，外接控制器蓝牙已恢复实时遥测")
                    if !self.hasSentInitialReadOnlyFrames || self.lastRealtimeUptime == nil {
                        self.driver.reset()
                        self.hasFlippedWriteModeInSession = false
                        self.hasSentInitialReadOnlyFrames = true
                        let initFrames = self.driver.initialReadOnlyFrames(config: self.activeConfig)
                        if !initFrames.isEmpty {
                            self.sendFramesOnQueue(initFrames, now: now)
                        }
                    }
                    self.startWatchdogTimerOnQueue()
                } else if self.deferredReconnectAfterStandby || self.reconnectWorkItem == nil {
                    self.deferredReconnectAfterStandby = false
                    if case .connecting = self.state {
                        return
                    }
                    self.reconnectAttempt = 0
                    self.isReconnectingDisconnect = false
                    self.connectionAttemptToken &+= 1
                    let attempt = self.connectionAttemptToken
                    self.setState(.connecting)
                    self.emitLog("回到前台或开始推流，外接控制器蓝牙恢复重连…")
                    self.transport.connect(
                        deviceID: self.activeConfig.preferredDeviceID,
                        nameHint: self.activeConfig.deviceNameHint,
                        profile: self.driver.bleProfile(for: self.activeConfig),
                        attemptToken: attempt
                    )
                }
            }
        }
    }

    public func syncBarrier() {
        queue.sync {}
    }

    // MARK: - Internal Session Transitions

    private func startConnectSessionOnQueue(_ normalized: ExternalControllerConfig) {
        guard normalized.isDeviceConfigured else {
            setState(.error(message: "请先扫描并选择外接控制器"))
            return
        }
        let probeDevice = BLEDiscoveredDevice(
            id: normalized.preferredDeviceID ?? "",
            name: normalized.deviceNameHint,
            rssi: 0,
            advertisesNUS: false
        )
        if probeDevice.looksLikeNinebotSN {
            if userWantsConnection {
                disconnectOnQueue(logMessage: "已拦截九号车辆主蓝牙目标并断开旧外接控制器链路")
            }
            setState(.error(message: "不可将九号车辆主蓝牙作为外接控制器连接"))
            emitLog("已拦截外接控制器连接目标（\(normalized.deviceNameHint) 属于九号车辆 SN）")
            return
        }

        cancelTimers()
        sessionToken &+= 1
        connectionAttemptToken &+= 1
        let attempt = connectionAttemptToken
        activeConfig = normalized
        driver = ExternalControllerRegistry.makeDriver(for: normalized.kind)
        driver.reset()
        userWantsConnection = true
        isReconnectingDisconnect = false
        reconnectAttempt = 0
        connectedAtUptime = 0
        lastRealtimeUptime = nil
        lastWriteUptime = nil
        preferWriteWithResponse = false
        hasFlippedWriteModeInSession = false
        lastTripSpeedUptime = 0
        speedWindowStart = 0
        speedWindowCount = 0
        lastEmittedAutoParams = nil
        forceNextAutoParamSync = false

        let cleared = stateLock.withLock { () -> ExternalControllerTelemetry in
            _telemetry.clearLiveReadings()
            _telemetry.autoParams = ExternalControllerAutoParams()
            _telemetry.detectedProtocolLabel = nil
            _measuredSpeedHz = 0
            return _telemetry
        }
        onTelemetryUpdated?(cleared)

        setState(.connecting)
        let label = normalized.deviceNameHint.isEmpty
            ? (normalized.preferredDeviceID ?? normalized.kind.displayName)
            : normalized.deviceNameHint
        emitLog("正在连接外接控制器（\(normalized.kind.displayName) · 目标=\(label)）")
        transport.connect(
            deviceID: normalized.preferredDeviceID,
            nameHint: normalized.deviceNameHint,
            profile: driver.bleProfile(for: normalized),
            attemptToken: attempt
        )
    }

    private func disconnectOnQueue(logMessage: String) {
        userWantsConnection = false
        deferredReconnectAfterStandby = false
        hasSentInitialReadOnlyFrames = false
        isReconnectingDisconnect = false
        sessionToken &+= 1
        connectionAttemptToken &+= 1
        cancelTimers()
        driver.reset()
        lastRealtimeUptime = nil
        lastWriteUptime = nil
        lastTripSpeedUptime = 0
        speedWindowStart = 0
        speedWindowCount = 0
        let cleared = stateLock.withLock { () -> ExternalControllerTelemetry in
            _telemetry.clearLiveReadings()
            _measuredSpeedHz = 0
            return _telemetry
        }
        onTelemetryUpdated?(cleared)
        transport.disconnect()
        setState(.disconnected)
        emitLog(logMessage)
    }

    // MARK: - Transport Wiring

    private func wireTransportCallbacks() {
        transport.onConnected = { [weak self] attemptToken, name, id in
            guard let self else { return }
            self.queue.async { [weak self] in
                guard let self, attemptToken == self.connectionAttemptToken else { return }
                self.handleConnectedOnQueue(deviceName: name, deviceID: id)
            }
        }
        transport.onDisconnected = { [weak self] attemptToken, reason in
            guard let self else { return }
            self.queue.async { [weak self] in
                guard let self, attemptToken == self.connectionAttemptToken else { return }
                self.handleDisconnectedOnQueue(reason: reason)
            }
        }
        transport.onNotification = { [weak self] attemptToken, chunk in
            guard let self else { return }
            self.queue.async { [weak self] in
                guard let self, attemptToken == self.connectionAttemptToken else { return }
                self.handleNotificationOnQueue(chunk)
            }
        }
        transport.onLog = { [weak self] msg in
            self?.emitLog(msg)
        }
    }

    private func handleConnectedOnQueue(deviceName: String, deviceID: String) {
        guard userWantsConnection, !state.isConnected else { return }
        cancelTimers()
        sessionToken &+= 1
        driver.reset()
        isReconnectingDisconnect = false
        reconnectAttempt = 0
        let now = uptimeProvider()
        connectedAtUptime = now
        lastRealtimeUptime = nil
        lastWriteUptime = nil
        preferWriteWithResponse = false
        hasFlippedWriteModeInSession = false
        lastTripSpeedUptime = 0
        speedWindowStart = 0
        speedWindowCount = 0

        let trimmedID = deviceID.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedID.isEmpty && (activeConfig.preferredDeviceID?.isEmpty ?? true) {
            // Immediately pin the resolved peripheral ID in activeConfig so any subsequent automatic
            // reconnect binds any saved LingBo PIN strictly to this device (never a second same-name peer).
            activeConfig.preferredDeviceID = trimmedID
        }
        let displayLabel = deviceName.isEmpty
            ? (activeConfig.deviceNameHint.isEmpty ? activeConfig.kind.displayName : activeConfig.deviceNameHint)
            : deviceName
        setState(.connected(deviceName: displayLabel))
        emitLog("外接控制器已建链（\(activeConfig.kind.displayName) · \(displayLabel)），等待实时只读数据流…")
        onConnectedDeviceUpdated?(deviceName.trimmingCharacters(in: .whitespacesAndNewlines), deviceID)

        hasSentInitialReadOnlyFrames = false
        if !backgroundStandbyMode {
            hasSentInitialReadOnlyFrames = true
            let initFrames = driver.initialReadOnlyFrames(config: activeConfig)
            if !initFrames.isEmpty {
                sendFramesOnQueue(initFrames, now: now)
            }
            startWatchdogTimerOnQueue()
        }
    }

    private func handleDisconnectedOnQueue(reason: String?) {
        if isReconnectingDisconnect {
            isReconnectingDisconnect = false
            return
        }
        sessionToken &+= 1
        cancelTimers()
        driver.reset()
        hasSentInitialReadOnlyFrames = false
        lastRealtimeUptime = nil
        lastWriteUptime = nil
        lastTripSpeedUptime = 0
        speedWindowStart = 0
        speedWindowCount = 0

        let cleared = stateLock.withLock { () -> ExternalControllerTelemetry in
            _telemetry.clearLiveReadings()
            _measuredSpeedHz = 0
            return _telemetry
        }
        onTelemetryUpdated?(cleared)

        guard userWantsConnection else {
            if state != .disconnected {
                setState(.disconnected)
            }
            return
        }
        scheduleReconnectOnQueue(reason: reason ?? "连接中断")
    }

    private func handleNotificationOnQueue(_ chunk: Data) {
        guard userWantsConnection, state.isConnected, !backgroundStandbyMode else { return }
        let nowUptime = uptimeProvider()
        let nowDate = Date()
        var decodedResult = ControllerDecodeResult()
        var snapshot: ExternalControllerTelemetry?
        var autoParamsToEmit: (ExternalControllerAutoParams, Bool)?

        stateLock.withLock {
            decodedResult = driver.ingestNotification(
                chunk,
                into: &_telemetry,
                config: activeConfig,
                now: nowDate,
                uptime: nowUptime
            )
            if decodedResult.validFrames > 0 {
                _validFrames &+= UInt64(decodedResult.validFrames)
            }
            if decodedResult.droppedBytes > 0 {
                _droppedBytes &+= UInt64(decodedResult.droppedBytes)
            }
            if decodedResult.speedUpdated, let spd = _telemetry.speedKmh {
                updateTripMetricsLocked(speedKmh: spd, uptime: nowUptime)
            }
            if decodedResult.telemetryUpdated {
                snapshot = _telemetry
            }
            if decodedResult.autoParamsUpdated && _telemetry.autoParams.hasAnyValue {
                let candidate = _telemetry.autoParams
                if forceNextAutoParamSync || candidate != lastEmittedAutoParams {
                    let force = forceNextAutoParamSync
                    forceNextAutoParamSync = false
                    lastEmittedAutoParams = candidate
                    autoParamsToEmit = (candidate, force)
                }
            }
        }

        if let diag = decodedResult.diagnosticMessage {
            emitLog(diag)
        }

        // Only usable realtime telemetry (or FarDriver passive stream updates) satisfies retry/watchdog liveness.
        // Non-realtime info/coeff replies still count in `_validFrames` for diagnostics without masking absent telemetry.
        let receivedUsableTelemetry = decodedResult.telemetryUpdated
            || decodedResult.speedUpdated
            || (driver.kind == .fardriver && decodedResult.autoParamsUpdated)
        if receivedUsableTelemetry {
            lastRealtimeUptime = nowUptime
        }

        if decodedResult.speedUpdated {
            if speedWindowStart == 0 {
                speedWindowStart = nowUptime
                speedWindowCount = 0
            } else {
                speedWindowCount += 1
                let elapsed = nowUptime - speedWindowStart
                if elapsed >= 1.5 {
                    let hz = Double(speedWindowCount) / elapsed
                    stateLock.withLock { _measuredSpeedHz = hz }
                    speedWindowStart = nowUptime
                    speedWindowCount = 0
                }
            }
        }

        if let snap = snapshot {
            onTelemetryUpdated?(snap)
        }
        if let (params, force) = autoParamsToEmit {
            emitLog("已从控制器自动读取参数：\(params.userSummaryText)")
            onAutoParamsDetected?(params, force)
        }
    }

    private func updateTripMetricsLocked(speedKmh: Double, uptime: TimeInterval) {
        if speedKmh > _telemetry.tripMaxSpeedKmh {
            _telemetry.tripMaxSpeedKmh = speedKmh
        }
        if lastTripSpeedUptime > 0 {
            let dt = min(max(uptime - lastTripSpeedUptime, 0.0), 2.0)
            if speedKmh >= 0.8 {
                _telemetry.tripDistanceKm += (speedKmh / 3600.0) * dt
                tripActiveDurationSec += dt
                _telemetry.tripDurationSec = tripActiveDurationSec
                if tripActiveDurationSec >= 1.0 {
                    _telemetry.tripAvgSpeedKmh = _telemetry.tripDistanceKm / (tripActiveDurationSec / 3600.0)
                }
            }
        }
        lastTripSpeedUptime = uptime
    }

    // MARK: - Outbound Write Scheduler, Watchdog & Reconnect

    private func sendFramesOnQueue(_ frames: [ControllerOutboundFrame], now: TimeInterval) {
        guard !frames.isEmpty, !backgroundStandbyMode else { return }
        let expectedSession = sessionToken
        var cumulativeDelayMs = 0

        for (idx, frame) in frames.enumerated() {
            if idx == 0 {
                lastWriteUptime = now
                transport.write(frame.data, preferWithResponse: preferWriteWithResponse)
            } else {
                let delayMs = cumulativeDelayMs
                let payload = frame.data
                nextBurstToken &+= 1
                let token = nextBurstToken
                // Capture only scalar `token` and `expectedSession` (never the DispatchWorkItem itself) -> zero retain cycle.
                let item = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.pendingBurstWorkItems.removeValue(forKey: token)
                    guard self.userWantsConnection,
                          self.state.isConnected,
                          !self.backgroundStandbyMode,
                          self.sessionToken == expectedSession else { return }
                    self.lastWriteUptime = self.uptimeProvider()
                    self.transport.write(payload, preferWithResponse: self.preferWriteWithResponse)
                }
                pendingBurstWorkItems[token] = item
                queue.asyncAfter(deadline: .now() + .milliseconds(delayMs), execute: item)
            }
            cumulativeDelayMs += max(20, frame.delayAfterMs)
        }
    }

    private func startWatchdogTimerOnQueue() {
        watchdogTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        let effectiveTickSec = min(timing.watchdogTickSec, driver.preferredTickIntervalSec)
        let intervalMs = max(20, Int((effectiveTickSec * 1000.0).rounded()))
        let leewayMs = min(10, max(2, intervalMs / 4))
        timer.schedule(
            deadline: .now() + .milliseconds(intervalMs),
            repeating: .milliseconds(intervalMs),
            leeway: .milliseconds(leewayMs)
        )
        timer.setEventHandler { [weak self] in
            self?.handleWatchdogTickOnQueue()
        }
        watchdogTimer = timer
        timer.resume()
    }

    private func handleWatchdogTickOnQueue() {
        guard userWantsConnection, state.isConnected else { return }
        let now = uptimeProvider()

        // 1. Optional one-shot BLE write-mode auto-fallback when no usable realtime telemetry has arrived
        if driver.supportsWriteModeAutoFlip,
           lastRealtimeUptime == nil,
           !hasFlippedWriteModeInSession,
           connectedAtUptime > 0,
           (now - connectedAtUptime) >= max(timing.writeModeFlipTimeoutSec, driver.minimumWriteModeProbeSec) {
            hasFlippedWriteModeInSession = true
            preferWriteWithResponse.toggle()
            cancelPendingBursts()
            driver.onWriteModeFlipped(uptime: now)
            emitLog("外接控制器暂未收到实时数据，自动切换 BLE 写入模式为「\(preferWriteWithResponse ? "Write With Response" : "Write Without Response")」重试…")
            let retryInit = driver.initialReadOnlyFrames(config: activeConfig)
            if !retryInit.isEmpty {
                sendFramesOnQueue(retryInit, now: now)
                return
            }
        }

        // 2. Driver periodic strictly read-only poll / tier-switch / keepalive
        //    Suppress periodic polls while a multi-frame initialization/retry burst is still draining.
        if pendingBurstWorkItems.isEmpty {
            let currentTel = stateLock.withLock { _telemetry }
            let plan = driver.nextReadOnlyFrames(
                uptime: now,
                connectedAtUptime: connectedAtUptime,
                lastValidFrameUptime: lastRealtimeUptime,
                lastWriteUptime: lastWriteUptime,
                currentTelemetry: currentTel,
                config: activeConfig
            )
            if let diag = plan.diagnosticMessage {
                emitLog(diag)
            }
            if !plan.frames.isEmpty {
                sendFramesOnQueue(plan.frames, now: now)
            }
        }

        // 3. Detect silent power-off / link drop (driven strictly by usable realtime telemetry)
        let extraGrace = (lastRealtimeUptime == nil && timing.staleFrameTimeoutSec >= 2.0)
            ? driver.extraHandshakeGraceSec
            : 0.0
        let effectiveTimeout = timing.staleFrameTimeoutSec + extraGrace
        let reference = lastRealtimeUptime ?? connectedAtUptime
        if reference > 0 && (now - reference) >= effectiveTimeout {
            let msg = lastRealtimeUptime == nil ? "未收到控制器实时数据" : "控制器数据中断"
            emitLog("外接控制器超过 \(String(format: "%.1f", effectiveTimeout))s 无有效实时帧，主动断开重连（\(msg)）")
            forceReconnectOnQueue(reason: msg)
        }
    }

    private func forceReconnectOnQueue(reason: String) {
        sessionToken &+= 1
        connectionAttemptToken &+= 1
        cancelTimers()
        isReconnectingDisconnect = true
        transport.disconnect()
        let cleared = stateLock.withLock { () -> ExternalControllerTelemetry in
            _telemetry.clearLiveReadings()
            _measuredSpeedHz = 0
            return _telemetry
        }
        onTelemetryUpdated?(cleared)
        scheduleReconnectOnQueue(reason: reason)
    }

    private func scheduleReconnectOnQueue(reason: String) {
        reconnectWorkItem?.cancel()
        guard userWantsConnection else { return }
        if backgroundStandbyMode {
            deferredReconnectAfterStandby = true
            setState(.reconnecting(attempt: reconnectAttempt, reason: "后台低功耗待机暂停重连"))
            return
        }
        reconnectAttempt += 1
        let expFactor = pow(1.6, Double(min(reconnectAttempt - 1, 6)))
        let delay = min(timing.reconnectMaxDelaySec, timing.reconnectBaseDelaySec * expFactor)
        setState(.reconnecting(attempt: reconnectAttempt, reason: reason))
        emitLog(String(format: "外接控制器将在 %.1fs 后尝试第 %d 次自动重连（原因：%@）", delay, reconnectAttempt, reason))

        let expectedSession = sessionToken
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.userWantsConnection, self.sessionToken == expectedSession else { return }
            self.isReconnectingDisconnect = false
            self.connectionAttemptToken &+= 1
            let attempt = self.connectionAttemptToken
            self.setState(.connecting)
            self.transport.connect(
                deviceID: self.activeConfig.preferredDeviceID,
                nameHint: self.activeConfig.deviceNameHint,
                profile: self.driver.bleProfile(for: self.activeConfig),
                attemptToken: attempt
            )
        }
        reconnectWorkItem = item
        queue.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func cancelPendingBursts() {
        for (_, item) in pendingBurstWorkItems {
            item.cancel()
        }
        pendingBurstWorkItems.removeAll(keepingCapacity: true)
    }

    private func cancelTimers() {
        watchdogTimer?.cancel()
        watchdogTimer = nil
        reconnectWorkItem?.cancel()
        reconnectWorkItem = nil
        cancelPendingBursts()
    }

    private func setState(_ newState: ExternalControllerConnectionState) {
        let changed = stateLock.withLock { () -> Bool in
            guard _state != newState else { return false }
            _state = newState
            return true
        }
        if changed {
            onStateChanged?(newState)
        }
    }

    private func emitLog(_ message: String) {
        onLog?(message)
    }
}
