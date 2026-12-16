// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).
// Modified 2026-12-04 by chang797 for upstream review.

import Foundation

/// BMS-agnostic BLE client managing connection lifecycle, read-only polling,
/// automatic write-mode fallback (writeWithoutResponse <-> writeWithResponse),
/// silent-disconnect watchdog, and exponential-backoff reconnection.
public final class SmartBMSBLEClient {
    public struct TimingConfig: Sendable {
        public var watchdogTickSec: TimeInterval
        public var staleFrameMinTimeoutSec: TimeInterval
        public var writeModeFlipTimeoutSec: TimeInterval
        public var reconnectBaseDelaySec: TimeInterval
        public var reconnectMaxDelaySec: TimeInterval

        public static let standard = TimingConfig()

        public init(
            watchdogTickSec: TimeInterval = 0.5,
            staleFrameMinTimeoutSec: TimeInterval = 15.0,
            writeModeFlipTimeoutSec: TimeInterval = 4.5,
            reconnectBaseDelaySec: TimeInterval = 2.0,
            reconnectMaxDelaySec: TimeInterval = 20.0
        ) {
            self.watchdogTickSec = max(0.05, watchdogTickSec)
            self.staleFrameMinTimeoutSec = max(0.5, staleFrameMinTimeoutSec)
            self.writeModeFlipTimeoutSec = max(0.2, writeModeFlipTimeoutSec)
            self.reconnectBaseDelaySec = max(0.05, reconnectBaseDelaySec)
            self.reconnectMaxDelaySec = max(self.reconnectBaseDelaySec, reconnectMaxDelaySec)
        }
    }

    private let transport: BMSBLETransport
    private let timing: TimingConfig
    private let uptimeProvider: () -> TimeInterval
    private let queue = DispatchQueue(label: "NinebotDash.bms.client", qos: .userInitiated)
    private let stateLock = NSLock()

    private var driver: BMSDriver = BMSDriverRegistry.makeDriver(for: .auto)
    private var activeConfig: BMSConfig = .default

    private var userWantsConnection = false
    private var backgroundStandbyMode = false
    private var deferredReconnectAfterStandby = false
    private var hasSentInitialHandshake = false
    private var isReconnectingDisconnect = false
    private var reconnectAttempt = 0
    private var connectedAtUptime: TimeInterval = 0
    private var lastValidFrameUptime: TimeInterval?
    private var lastPollUptime: TimeInterval?
    private var channelGeneration: UInt64 = 0
    private var preferWriteWithResponse = false
    private var hasFlippedWriteModeInSession = false
    private var watchdogTimer: DispatchSourceTimer?
    private var reconnectWorkItem: DispatchWorkItem?
    private var pendingTailWorkItems: [UInt64: DispatchWorkItem] = [:]
    private var tailWriteSeq: UInt64 = 0

    private var _state: BMSConnectionState = .disconnected
    private var _rawTelemetry = BMSTelemetry()
    private var _telemetry = BMSTelemetry()
    private var _peakPowerWatts: Double = 0.0
    private var _peakRegenWatts: Double = 0.0
    private var _validFrames: UInt64 = 0
    private var _droppedBytes: UInt64 = 0

    public var onStateChanged: ((BMSConnectionState) -> Void)?
    public var onTelemetryUpdated: ((BMSTelemetry) -> Void)?
    public var onConnectedDeviceUpdated: ((String, String) -> Void)? // (deviceName, deviceID)
    public var onLog: ((String) -> Void)?

    public var state: BMSConnectionState {
        stateLock.withLock { _state }
    }

    public var telemetry: BMSTelemetry {
        stateLock.withLock { _telemetry }
    }

    public var frameStats: (valid: UInt64, dropped: UInt64) {
        stateLock.withLock { (_validFrames, _droppedBytes) }
    }

    public init(
        transport: BMSBLETransport,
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

    public func updateConfig(_ config: BMSConfig) {
        queue.async { [weak self] in
            guard let self else { return }
            let normalized = config.normalized()
            let kindChanged = self.activeConfig.kind != normalized.kind
            let matchCodeChanged = self.activeConfig.lanbaoMatchCode != normalized.lanbaoMatchCode
            let polarityChanged = self.activeConfig.invertCurrentDirection != normalized.invertCurrentDirection
            self.activeConfig = normalized
            if (kindChanged || matchCodeChanged) && !self.userWantsConnection {
                self.driver = BMSDriverRegistry.makeDriver(for: normalized.kind, lanbaoMatchCode: normalized.lanbaoMatchCode)
            }
            if polarityChanged {
                let updated: BMSTelemetry? = self.stateLock.withLock {
                    self._peakPowerWatts = 0.0
                    self._peakRegenWatts = 0.0
                    guard self._rawTelemetry.hasValidBatteryData else {
                        self._telemetry.peakPowerWatts = 0.0
                        self._telemetry.peakRegenWatts = 0.0
                        return nil
                    }
                    var next = self._rawTelemetry.applyingCurrentPolarity(
                        invert: normalized.invertCurrentDirection
                    )
                    if let p = next.dischargePowerWatts {
                        if p > self._peakPowerWatts { self._peakPowerWatts = p }
                        if p < self._peakRegenWatts { self._peakRegenWatts = p }
                    }
                    next.peakPowerWatts = self._peakPowerWatts
                    next.peakRegenWatts = self._peakRegenWatts
                    self._telemetry = next
                    return self._telemetry
                }
                if let updated {
                    self.onTelemetryUpdated?(updated)
                }
            }
        }
    }

    public func connect(config: BMSConfig) {
        queue.async { [weak self] in
            guard let self else { return }
            let normalized = config.normalized()
            guard normalized.isDeviceConfigured else {
                self.setState(.error(message: "请先扫描并选择蓝牙 BMS / 计量模块"))
                return
            }

            self.cancelTimers()
            self.activeConfig = normalized
            self.driver = BMSDriverRegistry.makeDriver(for: normalized.kind, lanbaoMatchCode: normalized.lanbaoMatchCode)
            self.driver.reset()
            self.userWantsConnection = true
            self.isReconnectingDisconnect = false
            self.reconnectAttempt = 0
            self.connectedAtUptime = 0
            self.lastValidFrameUptime = nil
            self.lastPollUptime = nil
            self.preferWriteWithResponse = false
            self.hasFlippedWriteModeInSession = false

            let cleared = self.stateLock.withLock { () -> BMSTelemetry in
                self._peakPowerWatts = 0.0
                self._peakRegenWatts = 0.0
                self._rawTelemetry.clearLiveReadings()
                self._rawTelemetry.detectedKind = nil
                self._rawTelemetry.detectedProtocolLabel = nil
                self._rawTelemetry.deviceModel = nil
                self._rawTelemetry.firmwareVersion = nil
                self._telemetry = self._rawTelemetry
                return self._telemetry
            }
            self.onTelemetryUpdated?(cleared)

            self.setState(.connecting)
            let label = normalized.deviceNameHint.isEmpty
                ? (normalized.preferredDeviceID ?? normalized.kind.displayName)
                : normalized.deviceNameHint
            self.emitLog("正在连接蓝牙 BMS / 计量模块（\(normalized.kind.displayName) · 目标=\(label)）")
            self.transport.connect(
                deviceID: normalized.preferredDeviceID,
                nameHint: normalized.deviceNameHint,
                profile: self.driver.bleProfile(forDeviceNameHint: normalized.deviceNameHint)
            )
        }
    }

    public func disconnect() {
        queue.async { [weak self] in
            guard let self else { return }
            self.userWantsConnection = false
            self.deferredReconnectAfterStandby = false
            self.hasSentInitialHandshake = false
            self.isReconnectingDisconnect = false
            self.cancelTimers()
            self.driver.reset()
            self.lastValidFrameUptime = nil
            self.lastPollUptime = nil
            let cleared = self.stateLock.withLock { () -> BMSTelemetry in
                self._peakPowerWatts = 0.0
                self._peakRegenWatts = 0.0
                self._rawTelemetry.clearLiveReadings()
                self._telemetry = self._rawTelemetry
                return self._telemetry
            }
            self.onTelemetryUpdated?(cleared)
            self.transport.disconnect()
            self.setState(.disconnected)
            self.emitLog("已主动断开蓝牙 BMS 连接")
        }
    }

    public func resetTripPeaks() {
        queue.async { [weak self] in
            guard let self else { return }
            let updated: BMSTelemetry = self.stateLock.withLock {
                self._peakPowerWatts = 0.0
                self._peakRegenWatts = 0.0
                self._telemetry.peakPowerWatts = 0.0
                self._telemetry.peakRegenWatts = 0.0
                return self._telemetry
            }
            self.onTelemetryUpdated?(updated)
        }
    }

    /// Suspends periodic BMS polling, watchdog timers, and reconnect loops while the app is
    /// backgrounded without active projection or HTTP preview clients.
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
                    self.emitLog("未推流退入后台，蓝牙 BMS 已进入低功耗待机（暂停轮询与后台重连）")
                }
            } else {
                guard self.userWantsConnection else {
                    self.deferredReconnectAfterStandby = false
                    return
                }
                let now = self.uptimeProvider()
                if self.state.isConnected {
                    self.connectedAtUptime = now
                    if self.lastValidFrameUptime != nil {
                        self.lastValidFrameUptime = now
                    }
                    self.lastPollUptime = nil
                    self.emitLog("回到前台或开始推流，蓝牙 BMS 已恢复电量采集")
                    self.startWatchdogTimerOnQueue()
                    if !self.hasSentInitialHandshake || self.lastValidFrameUptime == nil {
                        self.hasSentInitialHandshake = true
                        let handshake = self.driver.initialHandshakeFrames()
                        if !handshake.isEmpty {
                            self.sendFramesOnQueue(handshake, now: now)
                        }
                    } else {
                        let pollFrames = self.driver.nextPollFrames(
                            uptime: now,
                            connectedAtUptime: self.connectedAtUptime,
                            lastValidFrameUptime: self.lastValidFrameUptime,
                            lastPollUptime: nil,
                            pollIntervalSec: self.activeConfig.pollIntervalSec
                        )
                        if !pollFrames.isEmpty {
                            self.sendFramesOnQueue(pollFrames, now: now)
                        }
                    }
                } else if self.deferredReconnectAfterStandby || self.reconnectWorkItem == nil {
                    self.deferredReconnectAfterStandby = false
                    if case .connecting = self.state {
                        return
                    }
                    self.reconnectAttempt = 0
                    self.isReconnectingDisconnect = false
                    self.setState(.connecting)
                    self.emitLog("回到前台或开始推流，蓝牙 BMS 恢复重连…")
                    self.transport.connect(
                        deviceID: self.activeConfig.preferredDeviceID,
                        nameHint: self.activeConfig.deviceNameHint,
                        profile: self.driver.bleProfile(forDeviceNameHint: self.activeConfig.deviceNameHint)
                    )
                }
            }
        }
    }

    public func syncBarrier() {
        queue.sync {}
    }

    // MARK: - Transport Wiring

    private func wireTransportCallbacks() {
        transport.onConnected = { [weak self] name, id, serviceUUID in
            self?.queue.async {
                self?.handleConnectedOnQueue(deviceName: name, deviceID: id, activeServiceUUID: serviceUUID)
            }
        }
        transport.onDisconnected = { [weak self] reason in
            self?.queue.async { self?.handleDisconnectedOnQueue(reason: reason) }
        }
        transport.onNotification = { [weak self] chunk in
            self?.queue.async { self?.handleNotificationOnQueue(chunk) }
        }
        transport.onLog = { [weak self] msg in
            self?.emitLog(msg)
        }
    }

    private func handleConnectedOnQueue(deviceName: String, deviceID: String, activeServiceUUID: String?) {
        guard userWantsConnection else { return }
        cancelTimers()
        driver.reset()
        driver.onConnected(deviceName: deviceName, activeServiceUUID: activeServiceUUID)
        channelGeneration &+= 1
        isReconnectingDisconnect = false
        reconnectAttempt = 0
        let now = uptimeProvider()
        connectedAtUptime = now
        lastValidFrameUptime = nil
        lastPollUptime = nil
        preferWriteWithResponse = false
        hasFlippedWriteModeInSession = false

        let displayLabel = deviceName.isEmpty
            ? (activeConfig.deviceNameHint.isEmpty ? activeConfig.kind.displayName : activeConfig.deviceNameHint)
            : deviceName
        setState(.connected(deviceName: displayLabel))
        emitLog("蓝牙 BMS 已建链（\(displayLabel) · 服务=\(activeServiceUUID ?? "默认")），开始只读采集电量…")
        onConnectedDeviceUpdated?(deviceName.trimmingCharacters(in: .whitespacesAndNewlines), deviceID)

        hasSentInitialHandshake = false
        if !backgroundStandbyMode {
            hasSentInitialHandshake = true
            let handshake = driver.initialHandshakeFrames()
            sendFramesOnQueue(handshake, now: now)
            startWatchdogTimerOnQueue()
        }
    }

    private func handleDisconnectedOnQueue(reason: String?) {
        if isReconnectingDisconnect {
            isReconnectingDisconnect = false
            return
        }
        cancelTimers()
        driver.reset()
        hasSentInitialHandshake = false
        lastValidFrameUptime = nil
        lastPollUptime = nil

        let cleared = stateLock.withLock { () -> BMSTelemetry in
            _peakPowerWatts = 0.0
            _peakRegenWatts = 0.0
            _rawTelemetry.clearLiveReadings()
            _telemetry = _rawTelemetry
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
        var decodeResult = BMSDecodeResult()
        var snapshot: BMSTelemetry?

        let invertPolarity = activeConfig.invertCurrentDirection
        stateLock.withLock {
            decodeResult = driver.ingestNotification(chunk, into: &_rawTelemetry, now: nowDate, uptime: nowUptime)
            if decodeResult.validFrames > 0 {
                _validFrames &+= UInt64(decodeResult.validFrames)
            }
            if decodeResult.droppedBytes > 0 {
                _droppedBytes &+= UInt64(decodeResult.droppedBytes)
            }
            if decodeResult.telemetryUpdated {
                var next = _rawTelemetry.applyingCurrentPolarity(invert: invertPolarity)
                if let p = next.dischargePowerWatts {
                    if p > _peakPowerWatts { _peakPowerWatts = p }
                    if p < _peakRegenWatts { _peakRegenWatts = p }
                }
                next.peakPowerWatts = _peakPowerWatts
                next.peakRegenWatts = _peakRegenWatts
                _telemetry = next
                snapshot = _telemetry
            }
        }

        if let diag = decodeResult.diagnosticMessage {
            emitLog(diag)
        }
        if decodeResult.validFrames > 0 {
            let wasFirst = (lastValidFrameUptime == nil)
            lastValidFrameUptime = nowUptime
            if wasFirst, let label = decodeResult.protocolLabel {
                emitLog("BMS 协议数据就绪：\(label)")
            }
        }
        if let snap = snapshot {
            onTelemetryUpdated?(snap)
        }
    }

    private func sendFramesOnQueue(_ frames: [Data], now: TimeInterval) {
        guard !frames.isEmpty, !backgroundStandbyMode else { return }
        lastPollUptime = now
        let mode = preferWriteWithResponse
        let generation = channelGeneration
        for (idx, frame) in frames.enumerated() {
            if idx == 0 {
                transport.write(frame, preferWithResponse: mode)
            } else {
                let delayMs = idx * 140
                tailWriteSeq &+= 1
                let seq = tailWriteSeq
                let item = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.pendingTailWorkItems.removeValue(forKey: seq)
                    guard self.userWantsConnection, self.state.isConnected, !self.backgroundStandbyMode,
                          self.channelGeneration == generation else { return }
                    self.transport.write(frame, preferWithResponse: self.preferWriteWithResponse)
                }
                pendingTailWorkItems[seq] = item
                queue.asyncAfter(deadline: .now() + .milliseconds(delayMs), execute: item)
            }
        }
    }

    // MARK: - Watchdog, Write-Mode Auto-Fallback & Reconnect

    private func startWatchdogTimerOnQueue() {
        watchdogTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        let intervalMs = max(50, Int((timing.watchdogTickSec * 1000.0).rounded()))
        timer.schedule(deadline: .now() + .milliseconds(intervalMs), repeating: .milliseconds(intervalMs), leeway: .milliseconds(50))
        timer.setEventHandler { [weak self] in
            self?.handleWatchdogTickOnQueue()
        }
        watchdogTimer = timer
        timer.resume()
    }

    private func handleWatchdogTickOnQueue() {
        guard userWantsConnection, state.isConnected else { return }
        let now = uptimeProvider()

        // 1. Write-mode auto-fallback: if no valid frame arrived after initial handshake,
        //    flip between WriteWithoutResponse and WriteWithResponse once (handles picky HM-10/Telink chips).
        if lastValidFrameUptime == nil,
           !hasFlippedWriteModeInSession,
           connectedAtUptime > 0,
           (now - connectedAtUptime) >= timing.writeModeFlipTimeoutSec {
            hasFlippedWriteModeInSession = true
            preferWriteWithResponse.toggle()
            emitLog("BMS 暂未收到回包，自动切换 BLE 写入模式为「\(preferWriteWithResponse ? "Write With Response" : "Write Without Response")」重试…")
            let retryFrames = driver.initialHandshakeFrames()
            if !retryFrames.isEmpty {
                sendFramesOnQueue(retryFrames, now: now)
            }
            return
        }

        // Try unused read channels only until the first valid frame on this connection.
        let staleTimeout = max(timing.staleFrameMinTimeoutSec, activeConfig.pollIntervalSec * 4.0)
        let ref = lastValidFrameUptime ?? connectedAtUptime
        if ref > 0 && (now - ref) >= staleTimeout {
            if lastValidFrameUptime == nil, transport.tryNextReadChannel() {
                cancelTimers()
                hasSentInitialHandshake = false
                channelGeneration &+= 1
                setState(.connecting)
                emitLog("当前 BMS 通道未收到有效回包，正在尝试下一蓝牙通道")
                return
            }
            let reason = lastValidFrameUptime == nil ? "未收到 BMS 数据回包" : "BMS 数据超时中断"
            emitLog("蓝牙 BMS 超过 \(String(format: "%.0f", staleTimeout))s 无有效帧，主动断开重连（\(reason)）")
            forceReconnectOnQueue(reason: reason)
            return
        }

        // Driver periodic read-only poll
        let pollFrames = driver.nextPollFrames(
            uptime: now,
            connectedAtUptime: connectedAtUptime,
            lastValidFrameUptime: lastValidFrameUptime,
            lastPollUptime: lastPollUptime,
            pollIntervalSec: activeConfig.pollIntervalSec
        )
        if !pollFrames.isEmpty {
            sendFramesOnQueue(pollFrames, now: now)
        }
    }

    private func forceReconnectOnQueue(reason: String) {
        cancelTimers()
        isReconnectingDisconnect = true
        transport.disconnect()
        let cleared = stateLock.withLock { () -> BMSTelemetry in
            _peakPowerWatts = 0.0
            _peakRegenWatts = 0.0
            _rawTelemetry.clearLiveReadings()
            _telemetry = _rawTelemetry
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
        emitLog(String(format: "蓝牙 BMS 将在 %.1fs 后尝试第 %d 次自动重连（原因：%@）", delay, reconnectAttempt, reason))

        let item = DispatchWorkItem { [weak self] in
            guard let self, self.userWantsConnection else { return }
            self.isReconnectingDisconnect = false
            self.setState(.connecting)
            self.transport.connect(
                deviceID: self.activeConfig.preferredDeviceID,
                nameHint: self.activeConfig.deviceNameHint,
                profile: self.driver.bleProfile(forDeviceNameHint: self.activeConfig.deviceNameHint)
            )
        }
        reconnectWorkItem = item
        queue.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func cancelTimers() {
        watchdogTimer?.cancel()
        watchdogTimer = nil
        reconnectWorkItem?.cancel()
        reconnectWorkItem = nil
        for item in pendingTailWorkItems.values {
            item.cancel()
        }
        pendingTailWorkItems.removeAll()
    }

    private func setState(_ newState: BMSConnectionState) {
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
