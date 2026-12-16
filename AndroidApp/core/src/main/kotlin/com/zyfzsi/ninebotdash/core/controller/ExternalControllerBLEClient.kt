// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.controller

import com.zyfzsi.ninebotdash.core.ble.BLEDiscoveredDevice
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToLong

/**
 * Controller-agnostic BLE telemetry client managing lifecycle, active polling, write-mode fallback,
 * atomic reconfiguration, silent-disconnect watchdog, backoff reconnect, trip integration,
 * refresh-rate tracking, and automatic parameter writeback.
 * Exact 1:1 Kotlin port of Swift `ExternalControllerBLEClient.swift`.
 */
class ExternalControllerBLEClient(
    private val transport: ControllerBLETransport,
    private val timing: TimingConfig = TimingConfig.STANDARD,
    private val clockSec: () -> Double = { System.nanoTime() / 1_000_000_000.0 }
) {
    data class TimingConfig(
        val staleFrameTimeoutSec: Double = 5.0,
        val watchdogTickSec: Double = 0.5,
        val reconnectBaseDelaySec: Double = 2.0,
        val reconnectMaxDelaySec: Double = 15.0,
        val writeModeFlipTimeoutSec: Double = 3.6
    ) {
        companion object {
            val STANDARD = TimingConfig()
        }
    }

    private val worker = Executors.newSingleThreadScheduledExecutor { r ->
        Thread(r, "NinebotDash-CtrlClient").apply { isDaemon = true }
    }
    private val stateLock = Any()

    private var driver: ExternalControllerDriver = ExternalControllerRegistry.makeDriver(ExternalControllerKind.FARDRIVER)
    private var activeConfig: ExternalControllerConfig = ExternalControllerConfig.DEFAULT

    private var userWantsConnection = false
    private var backgroundStandbyMode = false
    private var deferredReconnectAfterStandby = false
    private var hasSentInitialReadOnlyFrames = false
    private var isReconnectingDisconnect = false
    private var reconnectAttempt = 0
    private var connectedAtUptimeSec = 0.0
    private var lastRealtimeUptimeSec: Double? = null
    private var lastWriteUptimeSec: Double? = null
    private var preferWriteWithResponse = false
    private var hasFlippedWriteModeInSession = false
    private var lastTripSpeedUptimeSec = 0.0
    private var tripActiveDurationSec = 0.0
    private var speedWindowStartSec = 0.0
    private var speedWindowCount = 0
    private var watchdogFuture: ScheduledFuture<*>? = null
    private var reconnectFuture: ScheduledFuture<*>? = null
    private var sessionToken = 0L
    private var connectionAttemptToken = 0L
    private var nextBurstToken = 0L
    private val pendingBurstFutures = LinkedHashMap<Long, ScheduledFuture<*>>()
    private var lastEmittedAutoParams: ExternalControllerAutoParams? = null
    private var forceNextAutoParamSync = false

    private var _state: ExternalControllerConnectionState = ExternalControllerConnectionState.Disconnected
    private var _telemetry = ExternalControllerTelemetry()
    private var _validFrames: Long = 0L
    private var _droppedBytes: Long = 0L
    private var _measuredSpeedHz: Double = 0.0

    var onStateChanged: ((ExternalControllerConnectionState) -> Unit)? = null
    var onTelemetryUpdated: ((ExternalControllerTelemetry) -> Unit)? = null
    var onAutoParamsDetected: ((params: ExternalControllerAutoParams, forceOverwriteManual: Boolean) -> Unit)? = null
    var onConnectedDeviceUpdated: ((deviceName: String, deviceID: String) -> Unit)? = null
    var onLog: ((String) -> Unit)? = null

    val state: ExternalControllerConnectionState get() = synchronized(stateLock) { _state }
    val telemetry: ExternalControllerTelemetry get() = synchronized(stateLock) { _telemetry }
    val frameStats: Pair<Long, Long> get() = synchronized(stateLock) { _validFrames to _droppedBytes }
    val speedPollHz: Double get() = synchronized(stateLock) { _measuredSpeedHz }

    init {
        wireTransportCallbacks()
    }

    fun updateConfig(config: ExternalControllerConfig) {
        worker.execute {
            val prev = activeConfig
            val normalized = config.normalized()
            val kindChanged = prev.kind != normalized.kind
            val targetChanged = prev.preferredDeviceID != normalized.preferredDeviceID ||
                !prev.deviceNameHint.equals(normalized.deviceNameHint, ignoreCase = true)
            val pinChanged = (normalized.kind == ExternalControllerKind.LINGBO &&
                prev.lingboBondPassword != normalized.lingboBondPassword) ||
                (normalized.kind == ExternalControllerKind.YANXIN &&
                    prev.yanxinPassword != normalized.yanxinPassword)

            if (userWantsConnection) {
                if (!normalized.enabled || !normalized.isDeviceConfigured) {
                    activeConfig = normalized
                    disconnectOnWorker("已关闭外接控制器连接并断开链路")
                    return@execute
                }
                if (kindChanged || targetChanged || pinChanged) {
                    startConnectSessionOnWorker(normalized)
                    return@execute
                }
                activeConfig = normalized
                val updated = synchronized(stateLock) {
                    _telemetry = driver.recomputeDerivedMetrics(_telemetry, normalized)
                    _telemetry
                }
                onTelemetryUpdated?.invoke(updated)
            } else {
                activeConfig = normalized
                if (kindChanged) {
                    driver = ExternalControllerRegistry.makeDriver(normalized.kind)
                    lastEmittedAutoParams = null
                }
                val updated = synchronized(stateLock) {
                    _telemetry = driver.recomputeDerivedMetrics(_telemetry, normalized)
                    _telemetry
                }
                onTelemetryUpdated?.invoke(updated)
            }
        }
    }

    fun connect(config: ExternalControllerConfig) {
        worker.execute {
            startConnectSessionOnWorker(config.normalized())
        }
    }

    fun disconnect() {
        worker.execute {
            disconnectOnWorker("已主动断开外接控制器连接")
        }
    }

    fun requestReSyncAutoParams() {
        worker.execute {
            val currentParams = synchronized(stateLock) { _telemetry.autoParams }
            if (currentParams.hasAnyValue) {
                lastEmittedAutoParams = currentParams
                forceNextAutoParamSync = false
                emitLog("已触发重新同步控制器参数：${currentParams.userSummaryText}")
                onAutoParamsDetected?.invoke(currentParams, true)
            } else {
                forceNextAutoParamSync = true
                lastEmittedAutoParams = null
                emitLog("正在等待控制器下一轮只读参数帧…")
            }
        }
    }

    fun resetTripAndPeaks() {
        worker.execute {
            lastTripSpeedUptimeSec = 0.0
            tripActiveDurationSec = 0.0
            val updated = synchronized(stateLock) {
                _telemetry = _telemetry.resetTripAndPeaks()
                _telemetry
            }
            onTelemetryUpdated?.invoke(updated)
        }
    }

    fun syncBarrier() {
        worker.submit {}.get()
    }

    fun shutdown() {
        disconnect()
        syncBarrier()
        worker.shutdown()
    }

    private fun startConnectSessionOnWorker(normalized: ExternalControllerConfig) {
        if (!normalized.isDeviceConfigured) {
            setState(ExternalControllerConnectionState.Error("请先扫描并选择外接控制器"))
            return
        }
        val probeDevice = BLEDiscoveredDevice(
            id = normalized.preferredDeviceID ?: "",
            name = normalized.deviceNameHint,
            rssi = 0,
            advertisesNUS = false
        )
        if (probeDevice.looksLikeNinebotSN) {
            if (userWantsConnection) {
                disconnectOnWorker("已拦截九号车辆主蓝牙目标并断开旧外接控制器链路")
            }
            setState(ExternalControllerConnectionState.Error("不可将九号车辆主蓝牙作为外接控制器连接"))
            emitLog("已拦截外接控制器连接目标（${normalized.deviceNameHint} 属于九号车辆 SN）")
            return
        }

        cancelTimers()
        sessionToken += 1L
        connectionAttemptToken += 1L
        val attempt = connectionAttemptToken
        activeConfig = normalized
        driver = ExternalControllerRegistry.makeDriver(normalized.kind)
        driver.reset()
        userWantsConnection = true
        isReconnectingDisconnect = false
        reconnectAttempt = 0
        connectedAtUptimeSec = 0.0
        lastRealtimeUptimeSec = null
        lastWriteUptimeSec = null
        preferWriteWithResponse = false
        hasFlippedWriteModeInSession = false
        lastTripSpeedUptimeSec = 0.0
        speedWindowStartSec = 0.0
        speedWindowCount = 0
        lastEmittedAutoParams = null
        forceNextAutoParamSync = false

        val cleared = synchronized(stateLock) {
            _telemetry = _telemetry.clearLiveReadings().copy(
                autoParams = ExternalControllerAutoParams(),
                detectedProtocolLabel = null
            )
            _measuredSpeedHz = 0.0
            _telemetry
        }
        onTelemetryUpdated?.invoke(cleared)

        setState(ExternalControllerConnectionState.Connecting)
        val label = normalized.deviceNameHint.ifEmpty {
            normalized.preferredDeviceID ?: normalized.kind.displayName
        }
        emitLog("正在连接外接控制器（${normalized.kind.displayName} · 目标=$label）")
        transport.connect(normalized.preferredDeviceID, normalized.deviceNameHint, driver.bleProfile(normalized), attempt)
    }

    /**
     * Suspends high-frequency watchdog/poll timers and background reconnect backoff while the app
     * is backgrounded without active projection or HTTP preview clients (Scheme A power saving).
     */
    fun setBackgroundStandbyMode(enabled: Boolean) {
        worker.execute {
            if (backgroundStandbyMode == enabled) return@execute
            backgroundStandbyMode = enabled
            if (enabled) {
                val hadPendingReconnect = (reconnectFuture != null)
                cancelTimers()
                if (userWantsConnection && !state.isConnected && hadPendingReconnect) {
                    deferredReconnectAfterStandby = true
                }
                if (userWantsConnection) {
                    emitLog("未推流退入后台，外接控制器蓝牙已进入低功耗待机（暂停轮询与后台重连）")
                }
            } else {
                if (!userWantsConnection) {
                    deferredReconnectAfterStandby = false
                    return@execute
                }
                val now = clockSec()
                if (state.isConnected) {
                    connectedAtUptimeSec = now
                    if (lastRealtimeUptimeSec != null) {
                        lastRealtimeUptimeSec = now
                    }
                    emitLog("回到前台或开始推流，外接控制器蓝牙已恢复实时遥测")
                    if (!hasSentInitialReadOnlyFrames || lastRealtimeUptimeSec == null) {
                        driver.reset()
                        hasFlippedWriteModeInSession = false
                        hasSentInitialReadOnlyFrames = true
                        val initFrames = driver.initialReadOnlyFrames(activeConfig)
                        if (initFrames.isNotEmpty()) {
                            sendFramesOnWorker(initFrames, now)
                        }
                    }
                    startWatchdogOnWorker()
                } else if (deferredReconnectAfterStandby || reconnectFuture == null) {
                    deferredReconnectAfterStandby = false
                    if (state is ExternalControllerConnectionState.Connecting) return@execute
                    reconnectAttempt = 0
                    isReconnectingDisconnect = false
                    connectionAttemptToken += 1L
                    val attempt = connectionAttemptToken
                    setState(ExternalControllerConnectionState.Connecting)
                    emitLog("回到前台或开始推流，外接控制器蓝牙恢复重连…")
                    transport.connect(
                        activeConfig.preferredDeviceID,
                        activeConfig.deviceNameHint,
                        driver.bleProfile(activeConfig),
                        attempt
                    )
                }
            }
        }
    }

    private fun disconnectOnWorker(logMessage: String) {
        userWantsConnection = false
        deferredReconnectAfterStandby = false
        hasSentInitialReadOnlyFrames = false
        isReconnectingDisconnect = false
        sessionToken += 1L
        connectionAttemptToken += 1L
        cancelTimers()
        driver.reset()
        lastRealtimeUptimeSec = null
        lastWriteUptimeSec = null
        lastTripSpeedUptimeSec = 0.0
        speedWindowStartSec = 0.0
        speedWindowCount = 0
        val cleared = synchronized(stateLock) {
            _telemetry = _telemetry.clearLiveReadings()
            _measuredSpeedHz = 0.0
            _telemetry
        }
        onTelemetryUpdated?.invoke(cleared)
        transport.disconnect()
        setState(ExternalControllerConnectionState.Disconnected)
        emitLog(logMessage)
    }

    private fun wireTransportCallbacks() {
        transport.onConnected = { attemptToken, name, id ->
            worker.execute {
                if (attemptToken != connectionAttemptToken) return@execute
                handleConnectedOnWorker(name, id)
            }
        }
        transport.onDisconnected = { attemptToken, reason ->
            worker.execute {
                if (attemptToken != connectionAttemptToken) return@execute
                handleDisconnectedOnWorker(reason)
            }
        }
        transport.onNotification = { attemptToken, chunk ->
            worker.execute {
                if (attemptToken != connectionAttemptToken) return@execute
                handleNotificationOnWorker(chunk)
            }
        }
        transport.onLog = { msg ->
            emitLog(msg)
        }
    }

    private fun handleConnectedOnWorker(deviceName: String, deviceID: String) {
        if (!userWantsConnection || state.isConnected) return
        cancelTimers()
        sessionToken += 1L
        driver.reset()
        isReconnectingDisconnect = false
        reconnectAttempt = 0
        val now = clockSec()
        connectedAtUptimeSec = now
        lastRealtimeUptimeSec = null
        lastWriteUptimeSec = null
        preferWriteWithResponse = false
        hasFlippedWriteModeInSession = false
        lastTripSpeedUptimeSec = 0.0
        speedWindowStartSec = 0.0
        speedWindowCount = 0

        val trimmedId = deviceID.trim()
        if (trimmedId.isNotEmpty() && activeConfig.preferredDeviceID.isNullOrEmpty()) {
            // Immediately pin the resolved device ID in activeConfig so automatic reconnects bind any
            // saved LingBo PIN strictly to this device (never a second same-name peer).
            activeConfig = activeConfig.copy(preferredDeviceID = trimmedId)
        }
        val displayLabel = deviceName.ifEmpty {
            activeConfig.deviceNameHint.ifEmpty { activeConfig.kind.displayName }
        }
        setState(ExternalControllerConnectionState.Connected(displayLabel))
        emitLog("外接控制器已建链（${activeConfig.kind.displayName} · $displayLabel），等待实时只读数据流…")
        onConnectedDeviceUpdated?.invoke(deviceName.trim(), deviceID)

        hasSentInitialReadOnlyFrames = false
        if (!backgroundStandbyMode) {
            hasSentInitialReadOnlyFrames = true
            val initFrames = driver.initialReadOnlyFrames(activeConfig)
            if (initFrames.isNotEmpty()) {
                sendFramesOnWorker(initFrames, now)
            }
            startWatchdogOnWorker()
        }
    }

    private fun handleDisconnectedOnWorker(reason: String?) {
        if (isReconnectingDisconnect) {
            isReconnectingDisconnect = false
            return
        }
        sessionToken += 1L
        cancelTimers()
        driver.reset()
        hasSentInitialReadOnlyFrames = false
        lastRealtimeUptimeSec = null
        lastWriteUptimeSec = null
        lastTripSpeedUptimeSec = 0.0
        speedWindowStartSec = 0.0
        speedWindowCount = 0

        val cleared = synchronized(stateLock) {
            _telemetry = _telemetry.clearLiveReadings()
            _measuredSpeedHz = 0.0
            _telemetry
        }
        onTelemetryUpdated?.invoke(cleared)

        if (!userWantsConnection) {
            if (state != ExternalControllerConnectionState.Disconnected) {
                setState(ExternalControllerConnectionState.Disconnected)
            }
            return
        }
        scheduleReconnectOnWorker(reason ?: "连接中断")
    }

    private fun handleNotificationOnWorker(chunk: ByteArray) {
        if (!userWantsConnection || !state.isConnected || backgroundStandbyMode) return
        val nowUptime = clockSec()
        val nowMs = System.currentTimeMillis()
        var snapshot: ExternalControllerTelemetry? = null
        var autoToEmit: Pair<ExternalControllerAutoParams, Boolean>? = null

        val res = synchronized(stateLock) {
            val decoded = driver.ingestNotification(chunk, _telemetry, activeConfig, nowMs, nowUptime)
            _telemetry = decoded.telemetry
            if (decoded.validFrames > 0) _validFrames += decoded.validFrames.toLong()
            if (decoded.droppedBytes > 0) _droppedBytes += decoded.droppedBytes.toLong()
            if (decoded.speedUpdated && _telemetry.speedKmh != null) {
                updateTripMetricsLocked(_telemetry.speedKmh!!, nowUptime)
            }
            if (decoded.telemetryUpdated) {
                snapshot = _telemetry
            }
            if (decoded.autoParamsUpdated && _telemetry.autoParams.hasAnyValue) {
                val cand = _telemetry.autoParams
                if (forceNextAutoParamSync || cand != lastEmittedAutoParams) {
                    val force = forceNextAutoParamSync
                    forceNextAutoParamSync = false
                    lastEmittedAutoParams = cand
                    autoToEmit = cand to force
                }
            }
            decoded
        }

        res.diagnosticMessage?.let { emitLog(it) }
        val receivedUsableTelemetry = res.telemetryUpdated ||
            res.speedUpdated ||
            (driver.kind == ExternalControllerKind.FARDRIVER && res.autoParamsUpdated)
        if (receivedUsableTelemetry) {
            lastRealtimeUptimeSec = nowUptime
        }
        if (res.speedUpdated) {
            if (speedWindowStartSec == 0.0) {
                speedWindowStartSec = nowUptime
                speedWindowCount = 0
            } else {
                speedWindowCount += 1
                val elapsed = nowUptime - speedWindowStartSec
                if (elapsed >= 1.5) {
                    val hz = speedWindowCount.toDouble() / elapsed
                    synchronized(stateLock) { _measuredSpeedHz = hz }
                    speedWindowStartSec = nowUptime
                    speedWindowCount = 0
                }
            }
        }

        snapshot?.let { onTelemetryUpdated?.invoke(it) }
        autoToEmit?.let { (params, force) ->
            emitLog("已从控制器自动读取参数：${params.userSummaryText}")
            onAutoParamsDetected?.invoke(params, force)
        }
    }

    private fun updateTripMetricsLocked(speedKmh: Double, uptimeSec: Double) {
        var t = _telemetry
        if (speedKmh > t.tripMaxSpeedKmh) {
            t = t.copy(tripMaxSpeedKmh = speedKmh)
        }
        if (lastTripSpeedUptimeSec > 0.0) {
            val dt = (uptimeSec - lastTripSpeedUptimeSec).coerceIn(0.0, 2.0)
            if (speedKmh >= 0.8) {
                val nextDist = t.tripDistanceKm + (speedKmh / 3600.0) * dt
                tripActiveDurationSec += dt
                val nextAvg = if (tripActiveDurationSec >= 1.0) {
                    nextDist / (tripActiveDurationSec / 3600.0)
                } else {
                    t.tripAvgSpeedKmh
                }
                t = t.copy(
                    tripDistanceKm = nextDist,
                    tripDurationSec = tripActiveDurationSec,
                    tripAvgSpeedKmh = nextAvg
                )
            }
        }
        lastTripSpeedUptimeSec = uptimeSec
        _telemetry = t
    }

    private fun sendFramesOnWorker(frames: List<ControllerOutboundFrame>, now: Double) {
        if (frames.isEmpty() || backgroundStandbyMode) return
        val expectedSession = sessionToken
        var cumulativeDelayMs = 0L

        frames.forEachIndexed { idx, frame ->
            if (idx == 0) {
                lastWriteUptimeSec = now
                transport.write(frame.data, preferWriteWithResponse)
            } else {
                val delayMs = cumulativeDelayMs
                val payload = frame.data
                nextBurstToken += 1L
                val token = nextBurstToken
                val future = worker.schedule({
                    pendingBurstFutures.remove(token)
                    if (!userWantsConnection || !state.isConnected || backgroundStandbyMode || sessionToken != expectedSession) {
                        return@schedule
                    }
                    lastWriteUptimeSec = clockSec()
                    transport.write(payload, preferWriteWithResponse)
                }, delayMs, TimeUnit.MILLISECONDS)
                pendingBurstFutures[token] = future
            }
            cumulativeDelayMs += max(20, frame.delayAfterMs).toLong()
        }
    }

    private fun startWatchdogOnWorker() {
        watchdogFuture?.cancel(false)
        val effectiveTickSec = min(timing.watchdogTickSec, driver.preferredTickIntervalSec)
        val intervalMs = max(20L, (effectiveTickSec * 1000.0).roundToLong())
        watchdogFuture = worker.scheduleAtFixedRate(
            { runCatching { handleWatchdogTickOnWorker() } },
            intervalMs,
            intervalMs,
            TimeUnit.MILLISECONDS
        )
    }

    private fun handleWatchdogTickOnWorker() {
        if (!userWantsConnection || !state.isConnected) return
        val now = clockSec()

        // 1. Optional one-shot BLE write-mode auto-fallback when no usable realtime telemetry has arrived
        if (driver.supportsWriteModeAutoFlip &&
            lastRealtimeUptimeSec == null &&
            !hasFlippedWriteModeInSession &&
            connectedAtUptimeSec > 0.0 &&
            (now - connectedAtUptimeSec) >= max(timing.writeModeFlipTimeoutSec, driver.minimumWriteModeProbeSec)
        ) {
            hasFlippedWriteModeInSession = true
            preferWriteWithResponse = !preferWriteWithResponse
            cancelPendingBursts()
            driver.onWriteModeFlipped(now)
            emitLog("外接控制器暂未收到实时数据，自动切换 BLE 写入模式为「${if (preferWriteWithResponse) "Write With Response" else "Write Without Response"}」重试…")
            val retryInit = driver.initialReadOnlyFrames(activeConfig)
            if (retryInit.isNotEmpty()) {
                sendFramesOnWorker(retryInit, now)
                return
            }
        }

        // 2. Driver periodic strictly read-only poll / tier-switch / keepalive (suppressed while burst is draining)
        if (pendingBurstFutures.isEmpty()) {
            val currentTel = synchronized(stateLock) { _telemetry }
            val plan = driver.nextReadOnlyFrames(
                uptimeSec = now,
                connectedAtUptimeSec = connectedAtUptimeSec,
                lastValidFrameUptimeSec = lastRealtimeUptimeSec,
                lastWriteUptimeSec = lastWriteUptimeSec,
                currentTelemetry = currentTel,
                config = activeConfig
            )
            plan.diagnosticMessage?.let { emitLog(it) }
            if (plan.frames.isNotEmpty()) {
                sendFramesOnWorker(plan.frames, now)
            }
        }

        // 3. Detect silent power-off / link drop (driven strictly by usable realtime telemetry)
        val extraGrace = if (lastRealtimeUptimeSec == null && timing.staleFrameTimeoutSec >= 2.0) {
            driver.extraHandshakeGraceSec
        } else {
            0.0
        }
        val effectiveTimeout = timing.staleFrameTimeoutSec + extraGrace
        val reference = lastRealtimeUptimeSec ?: connectedAtUptimeSec
        if (reference > 0.0 && (now - reference) >= effectiveTimeout) {
            val msg = if (lastRealtimeUptimeSec == null) "未收到控制器实时数据" else "控制器数据中断"
            emitLog(String.format(Locale.US, "外接控制器超过 %.1fs 无有效实时帧，主动断开重连（%s）", effectiveTimeout, msg))
            forceReconnectOnWorker(msg)
        }
    }

    private fun forceReconnectOnWorker(reason: String) {
        sessionToken += 1L
        connectionAttemptToken += 1L
        cancelTimers()
        isReconnectingDisconnect = true
        transport.disconnect()
        val cleared = synchronized(stateLock) {
            _telemetry = _telemetry.clearLiveReadings()
            _measuredSpeedHz = 0.0
            _telemetry
        }
        onTelemetryUpdated?.invoke(cleared)
        scheduleReconnectOnWorker(reason)
    }

    private fun scheduleReconnectOnWorker(reason: String) {
        reconnectFuture?.cancel(false)
        if (!userWantsConnection) return
        if (backgroundStandbyMode) {
            deferredReconnectAfterStandby = true
            setState(ExternalControllerConnectionState.Reconnecting(reconnectAttempt, "后台低功耗待机暂停重连"))
            return
        }
        reconnectAttempt += 1
        val expFactor = 1.6.pow(min(reconnectAttempt - 1, 6).toDouble())
        val delaySec = min(timing.reconnectMaxDelaySec, timing.reconnectBaseDelaySec * expFactor)
        setState(ExternalControllerConnectionState.Reconnecting(reconnectAttempt, reason))
        emitLog(String.format(Locale.US, "外接控制器将在 %.1fs 后尝试第 %d 次自动重连（原因：%s）", delaySec, reconnectAttempt, reason))

        val expectedSession = sessionToken
        val delayMs = max(50L, (delaySec * 1000.0).roundToLong())
        reconnectFuture = worker.schedule({
            if (!userWantsConnection || sessionToken != expectedSession) return@schedule
            isReconnectingDisconnect = false
            connectionAttemptToken += 1L
            val attempt = connectionAttemptToken
            setState(ExternalControllerConnectionState.Connecting)
            transport.connect(activeConfig.preferredDeviceID, activeConfig.deviceNameHint, driver.bleProfile(activeConfig), attempt)
        }, delayMs, TimeUnit.MILLISECONDS)
    }

    private fun cancelPendingBursts() {
        pendingBurstFutures.values.forEach { it.cancel(false) }
        pendingBurstFutures.clear()
    }

    private fun cancelTimers() {
        watchdogFuture?.cancel(false)
        watchdogFuture = null
        reconnectFuture?.cancel(false)
        reconnectFuture = null
        cancelPendingBursts()
    }

    private fun setState(newState: ExternalControllerConnectionState) {
        val changed = synchronized(stateLock) {
            if (_state == newState) false else {
                _state = newState
                true
            }
        }
        if (changed) {
            onStateChanged?.invoke(newState)
        }
    }

    private fun emitLog(msg: String) {
        onLog?.invoke(msg)
    }
}
