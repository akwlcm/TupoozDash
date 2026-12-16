// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.bms

import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToLong

/**
 * BMS-agnostic BLE client managing connection lifecycle, read-only polling,
 * automatic write-mode fallback (writeWithoutResponse <-> writeWithResponse),
 * silent-disconnect watchdog, and exponential-backoff reconnection.
 * Exact 1:1 Kotlin port of Swift `SmartBMSBLEClient.swift`.
 */
class SmartBMSBLEClient(
    private val transport: BMSBLETransport,
    private val timing: TimingConfig = TimingConfig.STANDARD,
    private val clockSec: () -> Double = { System.nanoTime() / 1_000_000_000.0 }
) {
    data class TimingConfig(
        val watchdogTickSec: Double = 0.5,
        val staleFrameMinTimeoutSec: Double = 15.0,
        val writeModeFlipTimeoutSec: Double = 4.5,
        val reconnectBaseDelaySec: Double = 2.0,
        val reconnectMaxDelaySec: Double = 20.0
    ) {
        companion object {
            val STANDARD = TimingConfig()
        }
    }

    private val worker = Executors.newSingleThreadScheduledExecutor { r ->
        Thread(r, "NinebotDash-BMSClient").apply { isDaemon = true }
    }
    private val stateLock = Any()

    private var driver: BMSDriver = BMSDriverRegistry.makeDriver(BMSKind.AUTO)
    private var activeConfig: BMSConfig = BMSConfig.DEFAULT

    private var userWantsConnection = false
    private var backgroundStandbyMode = false
    private var deferredReconnectAfterStandby = false
    private var hasSentInitialHandshake = false
    private var isReconnectingDisconnect = false
    private var reconnectAttempt = 0
    private var connectedAtUptimeSec = 0.0
    private var lastValidFrameUptimeSec: Double? = null
    private var lastPollUptimeSec: Double? = null
    private var channelGeneration: Long = 0L
    private var preferWriteWithResponse = false
    private var hasFlippedWriteModeInSession = false
    private var watchdogFuture: ScheduledFuture<*>? = null
    private var reconnectFuture: ScheduledFuture<*>? = null
    private val pendingTailFutures = ArrayList<ScheduledFuture<*>>()

    private var _state: BMSConnectionState = BMSConnectionState.Disconnected
    private var _rawTelemetry = BMSTelemetry()
    private var _telemetry = BMSTelemetry()
    private var _peakPowerWatts: Double = 0.0
    private var _peakRegenWatts: Double = 0.0
    private var _validFrames: Long = 0L
    private var _droppedBytes: Long = 0L

    var onStateChanged: ((BMSConnectionState) -> Unit)? = null
    var onTelemetryUpdated: ((BMSTelemetry) -> Unit)? = null
    var onConnectedDeviceUpdated: ((deviceName: String, deviceID: String) -> Unit)? = null
    var onLog: ((String) -> Unit)? = null

    val state: BMSConnectionState get() = synchronized(stateLock) { _state }
    val telemetry: BMSTelemetry get() = synchronized(stateLock) { _telemetry }
    val frameStats: Pair<Long, Long> get() = synchronized(stateLock) { _validFrames to _droppedBytes }

    init {
        wireTransportCallbacks()
    }

    fun updateConfig(config: BMSConfig) {
        worker.execute {
            val normalized = config.normalized()
            val kindChanged = activeConfig.kind != normalized.kind
            val matchCodeChanged = activeConfig.lanbaoMatchCode != normalized.lanbaoMatchCode
            val polarityChanged = activeConfig.invertCurrentDirection != normalized.invertCurrentDirection
            activeConfig = normalized
            if ((kindChanged || matchCodeChanged) && !userWantsConnection) {
                driver = BMSDriverRegistry.makeDriver(normalized.kind, normalized.lanbaoMatchCode)
            }
            if (polarityChanged) {
                val updated = synchronized(stateLock) {
                    _peakPowerWatts = 0.0
                    _peakRegenWatts = 0.0
                    if (!_rawTelemetry.hasValidBatteryData) {
                        _telemetry = _telemetry.copy(peakPowerWatts = 0.0, peakRegenWatts = 0.0)
                        return@synchronized null
                    }
                    val polarized = _rawTelemetry.withCurrentPolarity(normalized.invertCurrentDirection)
                    polarized.dischargePowerWatts?.let { p ->
                        if (p > _peakPowerWatts) _peakPowerWatts = p
                        if (p < _peakRegenWatts) _peakRegenWatts = p
                    }
                    _telemetry = polarized.copy(
                        peakPowerWatts = _peakPowerWatts,
                        peakRegenWatts = _peakRegenWatts
                    )
                    _telemetry
                }
                updated?.let { onTelemetryUpdated?.invoke(it) }
            }
        }
    }

    fun connect(config: BMSConfig) {
        worker.execute {
            val normalized = config.normalized()
            if (!normalized.isDeviceConfigured) {
                setState(BMSConnectionState.Error("请先扫描并选择蓝牙 BMS / 计量模块"))
                return@execute
            }

            cancelTimers()
            activeConfig = normalized
            driver = BMSDriverRegistry.makeDriver(normalized.kind, normalized.lanbaoMatchCode)
            driver.reset()
            userWantsConnection = true
            isReconnectingDisconnect = false
            reconnectAttempt = 0
            connectedAtUptimeSec = 0.0
            lastValidFrameUptimeSec = null
            lastPollUptimeSec = null
            preferWriteWithResponse = false
            hasFlippedWriteModeInSession = false

            val cleared = synchronized(stateLock) {
                _peakPowerWatts = 0.0
                _peakRegenWatts = 0.0
                _rawTelemetry = _rawTelemetry.clearLiveReadings().copy(
                    detectedKind = null,
                    detectedProtocolLabel = null,
                    deviceModel = null,
                    firmwareVersion = null
                )
                _telemetry = _rawTelemetry
                _telemetry
            }
            onTelemetryUpdated?.invoke(cleared)

            setState(BMSConnectionState.Connecting)
            val label = normalized.deviceNameHint.ifEmpty {
                normalized.preferredDeviceID ?: normalized.kind.displayName
            }
            emitLog("正在连接蓝牙 BMS / 计量模块（${normalized.kind.displayName} · 目标=$label）")
            transport.connect(
                deviceID = normalized.preferredDeviceID,
                nameHint = normalized.deviceNameHint,
                profile = driver.bleProfileForDeviceNameHint(normalized.deviceNameHint)
            )
        }
    }

    fun disconnect() {
        worker.execute {
            userWantsConnection = false
            deferredReconnectAfterStandby = false
            hasSentInitialHandshake = false
            isReconnectingDisconnect = false
            cancelTimers()
            driver.reset()
            lastValidFrameUptimeSec = null
            lastPollUptimeSec = null
            val cleared = synchronized(stateLock) {
                _peakPowerWatts = 0.0
                _peakRegenWatts = 0.0
                _rawTelemetry = _rawTelemetry.clearLiveReadings()
                _telemetry = _rawTelemetry
                _telemetry
            }
            onTelemetryUpdated?.invoke(cleared)
            transport.disconnect()
            setState(BMSConnectionState.Disconnected)
            emitLog("已主动断开蓝牙 BMS 连接")
        }
    }

    fun resetTripPeaks() {
        worker.execute {
            val updated = synchronized(stateLock) {
                _peakPowerWatts = 0.0
                _peakRegenWatts = 0.0
                _telemetry = _telemetry.copy(peakPowerWatts = 0.0, peakRegenWatts = 0.0)
                _telemetry
            }
            onTelemetryUpdated?.invoke(updated)
        }
    }

    fun shutdown() {
        disconnect()
        worker.shutdown()
    }

    /**
     * Suspends periodic BMS polling, watchdog timers, and reconnect loops while the app is
     * backgrounded without active projection or HTTP preview clients.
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
                    emitLog("未推流退入后台，蓝牙 BMS 已进入低功耗待机（暂停轮询与后台重连）")
                }
            } else {
                if (!userWantsConnection) {
                    deferredReconnectAfterStandby = false
                    return@execute
                }
                val now = clockSec()
                if (state.isConnected) {
                    connectedAtUptimeSec = now
                    if (lastValidFrameUptimeSec != null) {
                        lastValidFrameUptimeSec = now
                    }
                    lastPollUptimeSec = null
                    emitLog("回到前台或开始推流，蓝牙 BMS 已恢复电量采集")
                    startWatchdogOnWorker()
                    if (!hasSentInitialHandshake || lastValidFrameUptimeSec == null) {
                        hasSentInitialHandshake = true
                        val handshake = driver.initialHandshakeFrames()
                        if (handshake.isNotEmpty()) {
                            sendFramesOnWorker(handshake, now)
                        }
                    } else {
                        val pollFrames = driver.nextPollFrames(
                            uptimeSec = now,
                            connectedAtUptimeSec = connectedAtUptimeSec,
                            lastValidFrameUptimeSec = lastValidFrameUptimeSec,
                            lastPollUptimeSec = null,
                            pollIntervalSec = activeConfig.pollIntervalSec
                        )
                        if (pollFrames.isNotEmpty()) {
                            sendFramesOnWorker(pollFrames, now)
                        }
                    }
                } else if (deferredReconnectAfterStandby || reconnectFuture == null) {
                    deferredReconnectAfterStandby = false
                    if (state is BMSConnectionState.Connecting) return@execute
                    reconnectAttempt = 0
                    isReconnectingDisconnect = false
                    setState(BMSConnectionState.Connecting)
                    emitLog("回到前台或开始推流，蓝牙 BMS 恢复重连…")
                    transport.connect(
                        deviceID = activeConfig.preferredDeviceID,
                        nameHint = activeConfig.deviceNameHint,
                        profile = driver.bleProfileForDeviceNameHint(activeConfig.deviceNameHint)
                    )
                }
            }
        }
    }

    fun syncBarrier() {
        runCatching { worker.submit {}.get(3, TimeUnit.SECONDS) }
    }

    private fun wireTransportCallbacks() {
        transport.onConnected = { name, id, serviceUUID ->
            worker.execute { handleConnectedOnWorker(name, id, serviceUUID) }
        }
        transport.onDisconnected = { reason ->
            worker.execute { handleDisconnectedOnWorker(reason) }
        }
        transport.onNotification = { chunk ->
            worker.execute { handleNotificationOnWorker(chunk) }
        }
        transport.onLog = { msg -> emitLog(msg) }
    }

    private fun handleConnectedOnWorker(deviceName: String, deviceID: String, activeServiceUUID: String?) {
        if (!userWantsConnection) return
        cancelTimers()
        driver.reset()
        driver.onConnected(deviceName, activeServiceUUID)
        channelGeneration += 1L
        isReconnectingDisconnect = false
        reconnectAttempt = 0
        val now = clockSec()
        connectedAtUptimeSec = now
        lastValidFrameUptimeSec = null
        lastPollUptimeSec = null
        preferWriteWithResponse = false
        hasFlippedWriteModeInSession = false

        val displayLabel = deviceName.ifEmpty {
            activeConfig.deviceNameHint.ifEmpty { activeConfig.kind.displayName }
        }
        setState(BMSConnectionState.Connected(displayLabel))
        emitLog("蓝牙 BMS 已建链（$displayLabel · 服务=${activeServiceUUID ?: "默认"}），开始只读采集电量…")
        onConnectedDeviceUpdated?.invoke(deviceName.trim(), deviceID)

        hasSentInitialHandshake = false
        if (!backgroundStandbyMode) {
            hasSentInitialHandshake = true
            val handshake = driver.initialHandshakeFrames()
            sendFramesOnWorker(handshake, now)
            startWatchdogOnWorker()
        }
    }

    private fun handleDisconnectedOnWorker(reason: String?) {
        if (isReconnectingDisconnect) {
            isReconnectingDisconnect = false
            return
        }
        cancelTimers()
        driver.reset()
        hasSentInitialHandshake = false
        lastValidFrameUptimeSec = null
        lastPollUptimeSec = null

        val cleared = synchronized(stateLock) {
            _peakPowerWatts = 0.0
            _peakRegenWatts = 0.0
            _rawTelemetry = _rawTelemetry.clearLiveReadings()
            _telemetry = _rawTelemetry
            _telemetry
        }
        onTelemetryUpdated?.invoke(cleared)

        if (!userWantsConnection) {
            if (state != BMSConnectionState.Disconnected) {
                setState(BMSConnectionState.Disconnected)
            }
            return
        }
        scheduleReconnectOnWorker(reason ?: "连接中断")
    }

    private fun handleNotificationOnWorker(chunk: ByteArray) {
        if (!userWantsConnection || !state.isConnected || backgroundStandbyMode) return
        val nowUptime = clockSec()
        val nowWall = System.currentTimeMillis()
        var decodeResult = BMSDecodeResult()
        var snapshot: BMSTelemetry? = null

        val invertPolarity = activeConfig.invertCurrentDirection
        synchronized(stateLock) {
            val pair = driver.ingestNotification(chunk, _rawTelemetry, nowWall, nowUptime)
            _rawTelemetry = pair.first
            decodeResult = pair.second
            if (decodeResult.validFrames > 0) _validFrames += decodeResult.validFrames
            if (decodeResult.droppedBytes > 0) _droppedBytes += decodeResult.droppedBytes
            if (decodeResult.telemetryUpdated) {
                val polarized = _rawTelemetry.withCurrentPolarity(invertPolarity)
                polarized.dischargePowerWatts?.let { p ->
                    if (p > _peakPowerWatts) _peakPowerWatts = p
                    if (p < _peakRegenWatts) _peakRegenWatts = p
                }
                _telemetry = polarized.copy(
                    peakPowerWatts = _peakPowerWatts,
                    peakRegenWatts = _peakRegenWatts
                )
                snapshot = _telemetry
            }
        }

        decodeResult.diagnosticMessage?.let { emitLog(it) }
        if (decodeResult.validFrames > 0) {
            val wasFirst = (lastValidFrameUptimeSec == null)
            lastValidFrameUptimeSec = nowUptime
            if (wasFirst && decodeResult.protocolLabel != null) {
                emitLog("BMS 协议数据就绪：${decodeResult.protocolLabel}")
            }
        }
        snapshot?.let { onTelemetryUpdated?.invoke(it) }
    }

    private fun sendFramesOnWorker(frames: List<ByteArray>, now: Double) {
        if (frames.isEmpty() || backgroundStandbyMode) return
        lastPollUptimeSec = now
        val mode = preferWriteWithResponse
        val generation = channelGeneration
        frames.forEachIndexed { idx, frame ->
            if (idx == 0) {
                transport.write(frame, mode)
            } else {
                var scheduledRef: ScheduledFuture<*>? = null
                val fut = worker.schedule({
                    scheduledRef?.let { pendingTailFutures.remove(it) }
                    if (userWantsConnection && state.isConnected && !backgroundStandbyMode && channelGeneration == generation) {
                        transport.write(frame, preferWriteWithResponse)
                    }
                }, idx * 140L, TimeUnit.MILLISECONDS)
                scheduledRef = fut
                pendingTailFutures.add(fut)
            }
        }
    }

    private fun startWatchdogOnWorker() {
        watchdogFuture?.cancel(false)
        val intervalMs = max(50L, (timing.watchdogTickSec * 1000.0).roundToLong())
        watchdogFuture = worker.scheduleAtFixedRate(
            { handleWatchdogTickOnWorker() },
            intervalMs,
            intervalMs,
            TimeUnit.MILLISECONDS
        )
    }

    private fun handleWatchdogTickOnWorker() {
        if (!userWantsConnection || !state.isConnected) return
        val now = clockSec()

        // 1. Auto-flip BLE write mode once if no valid reply after initial handshake
        if (lastValidFrameUptimeSec == null &&
            !hasFlippedWriteModeInSession &&
            connectedAtUptimeSec > 0.0 &&
            (now - connectedAtUptimeSec) >= timing.writeModeFlipTimeoutSec
        ) {
            hasFlippedWriteModeInSession = true
            preferWriteWithResponse = !preferWriteWithResponse
            val modeName = if (preferWriteWithResponse) "Write With Response" else "Write Without Response"
            emitLog("BMS 暂未收到回包，自动切换 BLE 写入模式为「$modeName」重试…")
            val retryFrames = driver.initialHandshakeFrames()
            if (retryFrames.isNotEmpty()) {
                sendFramesOnWorker(retryFrames, now)
            }
            return
        }

        // 2. Try unused read channels only until the first valid frame on this connection,
        //    otherwise trigger silent-disconnect watchdog reconnect.
        val staleTimeout = max(timing.staleFrameMinTimeoutSec, activeConfig.pollIntervalSec * 4.0)
        val ref = lastValidFrameUptimeSec ?: connectedAtUptimeSec
        if (ref > 0.0 && (now - ref) >= staleTimeout) {
            if (lastValidFrameUptimeSec == null && transport.tryNextReadChannel()) {
                cancelTimers()
                hasSentInitialHandshake = false
                channelGeneration += 1L
                setState(BMSConnectionState.Connecting)
                emitLog("当前 BMS 通道未收到有效回包，正在尝试下一蓝牙通道")
                return
            }
            val reason = if (lastValidFrameUptimeSec == null) "未收到 BMS 数据回包" else "BMS 数据超时中断"
            emitLog(String.format(Locale.US, "蓝牙 BMS 超过 %.0fs 无有效帧，主动断开重连（%s）", staleTimeout, reason))
            forceReconnectOnWorker(reason)
            return
        }

        // 3. Periodic read-only poll
        val pollFrames = driver.nextPollFrames(
            uptimeSec = now,
            connectedAtUptimeSec = connectedAtUptimeSec,
            lastValidFrameUptimeSec = lastValidFrameUptimeSec,
            lastPollUptimeSec = lastPollUptimeSec,
            pollIntervalSec = activeConfig.pollIntervalSec
        )
        if (pollFrames.isNotEmpty()) {
            sendFramesOnWorker(pollFrames, now)
        }
    }

    private fun forceReconnectOnWorker(reason: String) {
        cancelTimers()
        isReconnectingDisconnect = true
        transport.disconnect()
        val cleared = synchronized(stateLock) {
            _peakPowerWatts = 0.0
            _peakRegenWatts = 0.0
            _rawTelemetry = _rawTelemetry.clearLiveReadings()
            _telemetry = _rawTelemetry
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
            setState(BMSConnectionState.Reconnecting(reconnectAttempt, "后台低功耗待机暂停重连"))
            return
        }
        reconnectAttempt += 1
        val expFactor = 1.6.pow(min(reconnectAttempt - 1, 6))
        val delaySec = min(timing.reconnectMaxDelaySec, timing.reconnectBaseDelaySec * expFactor)
        setState(BMSConnectionState.Reconnecting(reconnectAttempt, reason))
        emitLog(String.format(Locale.US, "蓝牙 BMS 将在 %.1fs 后尝试第 %d 次自动重连（原因：%s）", delaySec, reconnectAttempt, reason))

        reconnectFuture = worker.schedule({
            if (!userWantsConnection) return@schedule
            isReconnectingDisconnect = false
            setState(BMSConnectionState.Connecting)
            transport.connect(
                deviceID = activeConfig.preferredDeviceID,
                nameHint = activeConfig.deviceNameHint,
                profile = driver.bleProfileForDeviceNameHint(activeConfig.deviceNameHint)
            )
        }, (delaySec * 1000.0).roundToLong(), TimeUnit.MILLISECONDS)
    }

    private fun cancelTimers() {
        watchdogFuture?.cancel(false)
        watchdogFuture = null
        reconnectFuture?.cancel(false)
        reconnectFuture = null
        for (fut in pendingTailFutures) {
            fut.cancel(false)
        }
        pendingTailFutures.clear()
    }

    private fun setState(newState: BMSConnectionState) {
        val changed = synchronized(stateLock) {
            if (_state == newState) false
            else {
                _state = newState
                true
            }
        }
        if (changed) onStateChanged?.invoke(newState)
    }

    private fun emitLog(message: String) {
        onLog?.invoke(message)
    }
}
