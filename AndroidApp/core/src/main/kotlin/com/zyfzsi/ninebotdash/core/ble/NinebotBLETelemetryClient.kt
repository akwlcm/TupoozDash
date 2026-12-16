// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.ble

import com.zyfzsi.ninebotdash.core.telemetry.ThemeCapabilities
import com.zyfzsi.ninebotdash.core.telemetry.TirePressureReading
import com.zyfzsi.ninebotdash.core.telemetry.VehicleGearReading
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit
import kotlin.math.min
import kotlin.math.pow

/**
 * Demand-driven read-only polling policy for Ninebot factory gear (`DIS 0x01:0x09`).
 * Defaults to [OFF] so non-gear themes spend zero BLE airtime and trigger zero timeouts on older models.
 */
enum class NinebotGearPollingMode {
    OFF,
    STANDARD,
    FAST
}

sealed class NinebotBLEConnectionState {
    data object Disconnected : NinebotBLEConnectionState()
    data object Connecting : NinebotBLEConnectionState()
    data object Authenticating : NinebotBLEConnectionState()
    data class Connected(val sn: String, val pn: String) : NinebotBLEConnectionState()
    data class Reconnecting(val attempt: Int, val reason: String) : NinebotBLEConnectionState()
    data class KeyInvalid(val message: String) : NinebotBLEConnectionState()
    data class Error(val message: String) : NinebotBLEConnectionState()

    val isConnected: Boolean get() = this is Connected

    val isActive: Boolean
        get() = when (this) {
            is Connecting, is Authenticating, is Connected, is Reconnecting -> true
            is Disconnected, is KeyInvalid, is Error -> false
        }

    val statusText: String
        get() = when (this) {
            is Disconnected -> "未连接"
            is Connecting -> "正在连接蓝牙…"
            is Authenticating -> "正在验证车辆连接…"
            is Connected -> "已连接（$sn）"
            is Reconnecting -> "重连中（第 $attempt 次：$reason）"
            is KeyInvalid -> message
            is Error -> message
        }
}

/**
 * Serial (max 1 in-flight request) Ninebot BLE telemetry client with strictly read-only telemetry
 * (`cmd = 0x01`) and an opt-in, strictly whitelisted TFT projection channel (`dst = 0x23, cmd = 0x71`).
 * Exact 1:1 state-machine port of iOS `NinebotBLETelemetryClient.swift`.
 */
class NinebotBLETelemetryClient(
    private val transport: BLETransport,
    private val timing: TimingConfig = TimingConfig.STANDARD,
    private val clockSec: () -> Double = { System.nanoTime() / 1_000_000_000.0 },
    private val sessionFactory: (NinebotBLECredentials) -> NinebotReadOnlySessionProtocol = { creds ->
        when (creds.protocolKind) {
            NinebotBLEProtocolKind.V2_AUTH -> {
                val bleKey = creds.bleKeyData ?: throw NinebotV2CryptoException.InvalidKeyLength(0)
                NinebotV2ReadOnlySession(creds.effectiveBLEName, creds.normalizedSN, bleKey, creds.advertisedSNLength)
            }
            NinebotBLEProtocolKind.SHORT_FRAME_AUTH -> {
                val sn = creds.snData ?: throw NinebotV2CryptoException.InvalidSNLength(0)
                val key = creds.bleKeyData ?: throw NinebotV2CryptoException.InvalidKeyLength(0)
                if (key.size != 16) throw NinebotV2CryptoException.InvalidKeyLength(key.size)
                NinebotShortFrameReadOnlySession(sn, key)
            }
        }
    }
) {
    companion object {
        /**
         * Pure cross-platform policy resolving the required Ninebot `DIS 0x01:0x09` polling mode from
         * active theme capabilities and BLE advanced diagnostic visibility.
         * Vehicle gear is strictly sourced from Ninebot BLE (never overridden by external controllers).
         */
        fun resolveGearPollingMode(
            themeCapabilities: ThemeCapabilities,
            diagnosticProbeActive: Boolean
        ): NinebotGearPollingMode {
            if (diagnosticProbeActive) {
                return if (themeCapabilities.usesGear && themeCapabilities.requiresNinebotBLE) {
                    NinebotGearPollingMode.FAST
                } else {
                    NinebotGearPollingMode.STANDARD
                }
            }
            if (!themeCapabilities.usesGear) {
                return NinebotGearPollingMode.OFF
            }
            return if (themeCapabilities.requiresNinebotBLE) {
                NinebotGearPollingMode.FAST
            } else {
                NinebotGearPollingMode.STANDARD
            }
        }
    }

    data class TimingConfig(
        val authTimeoutSec: Double = 2.5,
        val requestTimeoutSec: Double = 0.45,
        val pollIntervalSec: Double = 0.040,
        val backgroundStandbyPollIntervalSec: Double = 2.0,
        val externalControllerYieldPollIntervalSec: Double = 1.2,
        val tirePressureRefreshIntervalSec: Double = 30.0,
        val tirePressureRetryCooldownSec: Double = 8.0,
        val registerCooldownSec: Double = 15.0,
        val maxRegisterCooldownSec: Double = 300.0,
        val maxConsecutiveTimeouts: Int = 4,
        val maxConsecutiveMACErrors: Int = 2,
        val reconnectBaseDelaySec: Double = 2.0,
        val reconnectMaxDelaySec: Double = 15.0,
        val tftCommandTimeoutSec: Double = 1.5,
        val tftRetryDelaySec: Double = 1.5,
        val tftMaxStartAttempts: Int = 3,
        val tftBootSettleDelaySec: Double = NinebotVehicleBootGuard.DEFAULT_SETTLE_DELAY_SEC
    ) {
        companion object {
            val STANDARD = TimingConfig()
        }
    }

    private enum class V2Fallback {
        AFTER_SHORT_REJECTION, AFTER_SHORT_TIMEOUT, RETRY_ON_NEXT_LINK, ON_FRESH_LINK
    }

    private enum class HandshakePhase {
        IDLE,
        AWAITING_SHORT_HANDSHAKE,
        AWAITING_PRE_COMM,
        AWAITING_AUTH,
        AUTHENTICATED
    }

    private data class InFlightRequest(
        val field: NinebotTelemetryField,
        val spec: NinebotRegisterSpec,
        val counter: Long,
        val sentAt: Double,
        val voltageScale: Double = 0.01,
        val voltageLabel: String? = null,
        val voltageCandidateIndex: Int? = null
    )

    private data class InFlightProjectionCommand(
        val command: NinebotTFTProjectionCommand,
        val tftBoard: Int,
        val counter: Long,
        val attempt: Int,
        val maxAttempts: Int,
        val sentAt: Double,
        val sessionEpoch: Long
    )

    private sealed class InFlightTask {
        data class TelemetryRead(val req: InFlightRequest) : InFlightTask()
        data class ProjectionCommand(val cmd: InFlightProjectionCommand) : InFlightTask()
    }

    private data class PendingProjectionCommand(
        val command: NinebotTFTProjectionCommand,
        val attempt: Int,
        val maxAttempts: Int,
        val sessionEpoch: Long
    )

    private data class PendingTFTNaviTheme(
        val appearance: NinebotTFTNaviThemeAppearance,
        val isPostOpenRefresh: Boolean
    )

    private val executor = Executors.newSingleThreadScheduledExecutor { r ->
        Thread(r, "NinebotDash-BLE-Client").apply { isDaemon = true }
    }
    private val stateLock = Any()

    private val framer = NinebotFrameAccumulator()
    private var session: NinebotReadOnlySessionProtocol? = null
    private var credentialCandidates: MutableList<NinebotBLECredentialCandidate> = mutableListOf()
    private var activeCandidateIndex: Int = 0
    private var activeCredentials: NinebotBLECredentials? = null
    private var activeProfile: NinebotVehicleProfile = NinebotVehicleProfile.DEFAULT_TWO_WHEELER

    private var userWantsConnection = false
    private var handshakePhase = HandshakePhase.IDLE
    private var isReconnectingDisconnect = false
    private var inFlight: InFlightTask? = null
    private var timeoutFuture: ScheduledFuture<*>? = null
    private var nextPollFuture: ScheduledFuture<*>? = null
    private var reconnectFuture: ScheduledFuture<*>? = null
    private var tftRetryFuture: ScheduledFuture<*>? = null
    private var tftBootDeferFuture: ScheduledFuture<*>? = null
    private var tftBootDeferScheduledUntil: Double = Double.NEGATIVE_INFINITY
    private val tftBootGuard = NinebotVehicleBootGuard(settleDelaySec = timing.tftBootSettleDelaySec)

    private var tftProjectionEnabled = false
    private var tftProjectionDefaultMode = NinebotTFTProjectionMode.SIMPLE_NAVI
    private var activeProjectionMode: NinebotTFTProjectionMode? = null
    private var tftProjectionSessionEpoch: Long = 0L
    private var activeSessionKeepaliveReplies = 0
    private var dashboardExitedProjection = false
    private val pendingProjectionCommands = ArrayDeque<PendingProjectionCommand>()

    private var _desiredTFTNaviTheme: NinebotTFTNaviThemeAppearance? = null
    private var _naviThemeEpoch: Long = 0L
    private var _connectionGeneration: Long = 0L
    private var _isConnectionRequested: Boolean = false
    private var activeConnectionGeneration: Long = 0L
    private var pendingTFTNaviTheme: PendingTFTNaviTheme? = null
    private var lastFireAndForgetTxUptime: Double = Double.NEGATIVE_INFINITY

    private var consecutiveTimeouts = 0
    private var consecutiveMACErrors = 0
    private var consecutivePreCommMACErrors = 0
    private var consecutiveAuthMACErrors = 0
    private var consecutiveAuthTimeouts = 0
    private var v2Fallback: V2Fallback? = null
    private var shortHandshakeExplicitlyRejected = false
    private var shortHandshakeKeyExpired = false
    private var consecutiveShortHandshakeTimeouts = 0
    private var reconnectAttempt = 0
    private var highFreqStep = 0
    private var lowFreqIndex = 0
    private var yieldLowFreqIndex = 0
    private var yieldLastPolledOverlay = false
    private var lastYieldLowFreqUptime = 0.0
    private var pollsSinceLastLowFreq = 0
    private var externalControllerYieldMode = false
    private var backgroundStandbyMode = false
    private var standbyPollStep = 0
    private var hasEverReceivedTireSamples = false
    private var consecutiveEmptyTireReads = 0
    private var nitroPollingEnabled = false
    private var lastNosPollUptime = 0.0
    private var consecutiveZeroNosReads = 0
    private var loggedFactoryNosDetected = false
    private var lastGearPollUptime = 0.0
    private var lastGearChangeUptime = 0.0
    private var lastKnownSpeedKmh = 0.0
    private var gearPollingMode = NinebotGearPollingMode.OFF
    private var lastLoggedGearRaw: Int? = null

    /**
     * Configures demand-driven read-only polling of factory gear (`DIS 0x01:0x09`).
     * When [NinebotGearPollingMode.OFF] (default), `.gear` consumes zero BLE airtime and clears cached gear telemetry
     * while preserving unsupported-scooter cooldowns across theme switches.
     */
    fun setGearPollingMode(mode: NinebotGearPollingMode) {
        executor.execute {
            if (gearPollingMode == mode) return@execute
            val previousMode = gearPollingMode
            gearPollingMode = mode
            if (mode == NinebotGearPollingMode.OFF) {
                lastGearPollUptime = 0.0
                lastGearChangeUptime = 0.0
                lastLoggedGearRaw = null
                val updated = synchronized(stateLock) {
                    _telemetry = _telemetry.clearField(NinebotTelemetryField.GEAR)
                    _telemetry
                }
                onTelemetryUpdated?.invoke(updated)
            } else if (previousMode == NinebotGearPollingMode.OFF) {
                lastGearPollUptime = 0.0
                lastGearChangeUptime = 0.0
                if (externalControllerYieldMode && !backgroundStandbyMode && userWantsConnection && session?.isAuthenticated == true && inFlight == null) {
                    scheduleNextPoll(delayOverrideSec = timing.pollIntervalSec)
                }
            }
        }
    }

    /** Enables or disables read-only polling of factory NOS (`DIS 0x01:0x5E`). */
    fun setNitroPollingEnabled(enabled: Boolean) {
        executor.execute {
            if (nitroPollingEnabled == enabled) return@execute
            nitroPollingEnabled = enabled
            lastNosPollUptime = 0.0
            consecutiveZeroNosReads = 0
            if (!enabled) {
                loggedFactoryNosDetected = false
                val updated = synchronized(stateLock) {
                    _telemetry = _telemetry.clearField(NinebotTelemetryField.NOS)
                    _telemetry
                }
                onTelemetryUpdated?.invoke(updated)
            }
        }
    }

    fun setExternalControllerYieldMode(enabled: Boolean) {
        executor.execute {
            if (externalControllerYieldMode == enabled) return@execute
            externalControllerYieldMode = enabled
            if (enabled) {
                yieldLastPolledOverlay = false
                lastYieldLowFreqUptime = 0.0
                emitLog("外接控制器已接管车速与功率，九号蓝牙自动降频保活（保留自动开屏、锁车状态、原厂胎压、原厂档位与原车电量/续航）")
            } else {
                emitLog("外接控制器已离线或关闭车速接管，九号蓝牙恢复高频遥测轮询")
                if (!backgroundStandbyMode && userWantsConnection && session?.isAuthenticated == true && inFlight == null) {
                    nextPollFuture?.cancel(false)
                    nextPollFuture = null
                    sendNextPollIfIdle()
                }
            }
        }
    }

    /**
     * Low-power background standby mode (Scheme A): when the app is backgrounded without active
     * streaming or HTTP preview clients, keep the BLE link alive for vehicle power-on auto-cast
     * detection while throttling polling from 25 Hz to 0.5 Hz (~2.0s) on power/lock registers only.
     */
    fun setBackgroundStandbyMode(enabled: Boolean) {
        executor.execute {
            if (backgroundStandbyMode == enabled) return@execute
            backgroundStandbyMode = enabled
            val isAuthed = userWantsConnection && isCurrentGenerationConnected() && session?.isAuthenticated == true
            if (enabled) {
                if (isAuthed) {
                    emitLog("未推流退入后台，九号蓝牙已切换低功耗待机（2.0s 仅监测车辆开关机，保留上电自动投屏）")
                    if (inFlight == null && pendingProjectionCommands.isEmpty() && pendingTFTNaviTheme == null) {
                        scheduleNextPoll()
                    }
                }
            } else {
                // Clear stale TPMS cooldown/fail state left over from power-off standby so auto-cast wake probes immediately.
                perFieldCooldownUntil.remove(NinebotTelemetryField.TIRE_PRESSURE)
                perFieldFailCounts[NinebotTelemetryField.TIRE_PRESSURE] = 0
                consecutiveEmptyTireReads = 0
                yieldLastPolledOverlay = false
                lastYieldLowFreqUptime = 0.0
                if (isAuthed) {
                    emitLog("回到前台或开始推流，九号蓝牙已恢复正常遥测轮询")
                    if (inFlight == null) {
                        nextPollFuture?.cancel(false)
                        nextPollFuture = null
                        sendNextPollIfIdle()
                    }
                }
            }
        }
    }

    private val perFieldFailCounts = HashMap<NinebotTelemetryField, Int>()
    private val perFieldCooldownUntil = HashMap<NinebotTelemetryField, Double>()
    private val everSucceededFields = HashSet<NinebotTelemetryField>()
    private var voltageProbeIndex = 0
    private var lockedVoltageCandidateIndex: Int? = null
    private var lastSpeedSuccessUptime = 0.0
    private var speedWindowStart = 0.0
    private var speedWindowCount = 0

    private val lowFreqOrder = listOf(
        NinebotTelemetryField.BATTERY,
        NinebotTelemetryField.VOLTAGE,
        NinebotTelemetryField.DIS_STATUS,
        NinebotTelemetryField.REMAINING_RANGE,
        NinebotTelemetryField.ESTIMATED_RANGE,
        NinebotTelemetryField.TRIP_DISTANCE,
        NinebotTelemetryField.TRIP_DURATION,
        NinebotTelemetryField.TIRE_PRESSURE,
        NinebotTelemetryField.TRIP_MAX_SPEED,
        NinebotTelemetryField.TRIP_AVG_SPEED,
        NinebotTelemetryField.MAIN_POWER
    )

    private val yieldLowFreqOrder = listOf(
        NinebotTelemetryField.DIS_STATUS,
        NinebotTelemetryField.BATTERY,
        NinebotTelemetryField.VOLTAGE,
        NinebotTelemetryField.TIRE_PRESSURE,
        NinebotTelemetryField.REMAINING_RANGE,
        NinebotTelemetryField.ESTIMATED_RANGE,
        NinebotTelemetryField.MAIN_POWER
    )

    private var _state: NinebotBLEConnectionState = NinebotBLEConnectionState.Disconnected
    private var _activeCredentialSource: NinebotBLECredentialSource? = null
    private var _activeProtocolKind: NinebotBLEProtocolKind? = null
    private var _telemetry = VehicleBLETelemetry()
    private var _tftProjectionState: NinebotTFTProjectionState = NinebotTFTProjectionState.Idle
    private var _tftProjectionStats = NinebotTFTProjectionStats()
    private var _tftNaviThemeStats = NinebotTFTNaviThemeStats()
    private var _successfulReads = 0L
    private var _failedReads = 0L
    private var _measuredSpeedHz = 0.0

    var onStateChanged: ((NinebotBLEConnectionState) -> Unit)? = null
    var onActiveCredentialSourceChanged: ((NinebotBLECredentialSource?) -> Unit)? = null
    var onCredentialProtocolResolved: ((NinebotBLECredentialSource, NinebotBLEProtocolKind) -> Unit)? = null
    var onTelemetryUpdated: ((VehicleBLETelemetry) -> Unit)? = null
    var onTFTProjectionStateChanged: ((NinebotTFTProjectionState) -> Unit)? = null
    var onTFTDashboardExited: (() -> Unit)? = null
    var onLog: ((String) -> Unit)? = null

    val state: NinebotBLEConnectionState get() = synchronized(stateLock) { _state }
    val activeCredentialSource: NinebotBLECredentialSource? get() = synchronized(stateLock) { _activeCredentialSource }
    val activeProtocolKind: NinebotBLEProtocolKind? get() = synchronized(stateLock) { _activeProtocolKind }
    val telemetry: VehicleBLETelemetry get() = synchronized(stateLock) { _telemetry }
    val tftProjectionState: NinebotTFTProjectionState get() = synchronized(stateLock) { _tftProjectionState }
    val tftProjectionStats: NinebotTFTProjectionStats get() = synchronized(stateLock) { _tftProjectionStats }
    val tftNaviThemeStats: NinebotTFTNaviThemeStats get() = synchronized(stateLock) { _tftNaviThemeStats }
    val isConnectionRequested: Boolean get() = synchronized(stateLock) { _isConnectionRequested }
    val readStats: Pair<Long, Long> get() = synchronized(stateLock) { _successfulReads to _failedReads }
    val speedPollHz: Double get() = synchronized(stateLock) { _measuredSpeedHz }

    init {
        wireTransportCallbacks()
    }

    fun updateProfile(profile: NinebotVehicleProfile) {
        executor.execute {
            val powerModeChanged = activeProfile.powerDecodingMode != profile.powerDecodingMode
            val disStatusRegChanged = activeProfile.disStatusReg != profile.disStatusReg
            activeProfile = profile
            perFieldFailCounts.clear()
            perFieldCooldownUntil.clear()
            everSucceededFields.clear()
            voltageProbeIndex = 0
            lockedVoltageCandidateIndex = null
            yieldLowFreqIndex = 0
            yieldLastPolledOverlay = false
            lastYieldLowFreqUptime = 0.0
            hasEverReceivedTireSamples = false
            consecutiveEmptyTireReads = 0
            lastGearPollUptime = 0.0
            lastGearChangeUptime = 0.0
            lastKnownSpeedKmh = 0.0
            lastLoggedGearRaw = null
            if (powerModeChanged || disStatusRegChanged) {
                val updated = synchronized(stateLock) {
                    if (powerModeChanged) {
                        _telemetry = _telemetry.clearPowerReadings()
                    }
                    if (disStatusRegChanged) {
                        _telemetry = _telemetry.copy(disStatusRaw = null, disStatusSupported = false)
                    }
                    _telemetry
                }
                onTelemetryUpdated?.invoke(updated)
            }
        }
    }

    /** Updates the in-memory preferred BLE MAC after authentication succeeds so in-session reconnects skip scanning. */
    fun updatePreferredDeviceAddress(address: String?) {
        executor.execute {
            val cur = activeCredentials ?: return@execute
            val updated = cur.copy(preferredDeviceAddress = address)
            activeCredentials = updated
            if (activeCandidateIndex in credentialCandidates.indices) {
                val src = credentialCandidates[activeCandidateIndex].source
                credentialCandidates[activeCandidateIndex] = NinebotBLECredentialCandidate(src, updated)
            }
        }
    }

    fun connect(credentials: NinebotBLECredentials, profile: NinebotVehicleProfile) {
        connect(
            candidates = listOf(NinebotBLECredentialCandidate(NinebotBLECredentialSource.MANUAL_OFFLINE, credentials)),
            profile = profile
        )
    }

    /**
     * Connects using an ordered list of credential candidates (strictly offline-first, falling back to
     * one-click paired credentials if the higher-priority candidate is rejected by the vehicle).
     */
    fun connect(candidates: List<NinebotBLECredentialCandidate>, profile: NinebotVehicleProfile) {
        val targetGeneration = synchronized(stateLock) {
            _connectionGeneration += 1L
            _isConnectionRequested = true
            _connectionGeneration
        }
        executor.execute {
            val stillValid = synchronized(stateLock) {
                _connectionGeneration == targetGeneration && _isConnectionRequested
            }
            if (!stillValid) return@execute
            activeConnectionGeneration = targetGeneration

            val configuredCandidates = candidates.filter {
                it.credentials.protocolKind.isImplemented && it.credentials.isConfigured
            }
            val validCandidates = configuredCandidates.filter { !it.credentials.isExpired() }
            if (configuredCandidates.size > validCandidates.size && validCandidates.isNotEmpty()) {
                emitLog("检测到手动离线凭证已到期，自动切换使用下一顺位凭证")
            }
            if (validCandidates.isEmpty()) {
                clearConnectionRequestIfCurrentGeneration()
                setActiveCredentialSource(null)
                setActiveProtocolKind(null)
                if (configuredCandidates.isNotEmpty() && configuredCandidates.all { it.credentials.isExpired() }) {
                    setState(NinebotBLEConnectionState.KeyInvalid("离线蓝牙凭证已过期，请重新导入有效凭证"))
                    emitLog("检测到本地离线凭证已到期，已停止连接")
                } else if (candidates.any { !it.credentials.protocolKind.isImplemented }) {
                    setState(NinebotBLEConnectionState.Error("当前连接模式暂未开放，请使用标准模式"))
                } else {
                    setState(NinebotBLEConnectionState.Error("请先配对车辆或配置有效的车辆 SN 和离线蓝牙凭证"))
                }
                return@execute
            }

            cancelTimers()
            credentialCandidates = validCandidates.toMutableList()
            activeCandidateIndex = 0
            activeProfile = profile
            userWantsConnection = true
            reconnectAttempt = 0
            consecutiveTimeouts = 0
            consecutiveMACErrors = 0
            consecutivePreCommMACErrors = 0
            consecutiveAuthMACErrors = 0
            consecutiveAuthTimeouts = 0
            v2Fallback = null
            shortHandshakeExplicitlyRejected = false
            shortHandshakeKeyExpired = false
            consecutiveShortHandshakeTimeouts = 0
            perFieldFailCounts.clear()
            perFieldCooldownUntil.clear()
            everSucceededFields.clear()
            voltageProbeIndex = 0
            lockedVoltageCandidateIndex = null
            yieldLowFreqIndex = 0
            yieldLastPolledOverlay = false
            lastYieldLowFreqUptime = 0.0
            hasEverReceivedTireSamples = false
            consecutiveEmptyTireReads = 0
            lastSpeedSuccessUptime = 0.0
            speedWindowStart = 0.0
            speedWindowCount = 0
            lastNosPollUptime = 0.0
            consecutiveZeroNosReads = 0
            loggedFactoryNosDetected = false
            lastGearPollUptime = 0.0
            lastGearChangeUptime = 0.0
            lastKnownSpeedKmh = 0.0
            lastLoggedGearRaw = null

            val cleared = synchronized(stateLock) {
                _telemetry = _telemetry.clearLiveReadings(resetVehicleCapabilities = true)
                _measuredSpeedHz = 0.0
                _telemetry
            }
            onTelemetryUpdated?.invoke(cleared)

            var initializedCandidate: NinebotBLECredentialCandidate? = null
            var lastSessionError: Exception? = null
            for (idx in validCandidates.indices) {
                val candidate = validCandidates[idx]
                try {
                    session = sessionFactory(candidate.credentials)
                    activeCandidateIndex = idx
                    activeCredentials = candidate.credentials
                    setActiveCredentialSource(candidate.source)
                    setActiveProtocolKind(candidate.credentials.protocolKind)
                    initializedCandidate = candidate
                    break
                } catch (e: Exception) {
                    lastSessionError = e
                    emitLog("创建 BLE 会话失败（${candidate.source.displayName}）：${e.message}")
                }
            }
            val activeCandidate = initializedCandidate
            if (activeCandidate == null) {
                userWantsConnection = false
                clearConnectionRequestIfCurrentGeneration()
                credentialCandidates.clear()
                activeCandidateIndex = 0
                activeCredentials = null
                setActiveCredentialSource(null)
                setActiveProtocolKind(null)
                setState(NinebotBLEConnectionState.Error("蓝牙会话初始化失败，请检查车辆凭证"))
                lastSessionError?.let { emitLog("所有候选 BLE 会话均初始化失败：${it.message}") }
                return@execute
            }

            val credentials = activeCandidate.credentials
            framer.reset(isEncryptedMode = session?.usesEncryptedFramingDuringHandshake ?: true)
            inFlight = null
            handshakePhase = HandshakePhase.IDLE
            isReconnectingDisconnect = false
            tftBootGuard.resetPowerMemory()
            resetTFTProjectionSession()
            setState(NinebotBLEConnectionState.Connecting)
            if (validCandidates.size > 1) {
                val orderText = validCandidates.joinToString(" → ") { it.source.displayName }
                emitLog("正在连接九号 BLE（读取顺序：$orderText）：优先尝试${activeCandidate.source.displayName} · SN=${credentials.normalizedSN} · 密钥=${credentials.maskedBLEKey} · 握手=${credentials.protocolKind.shortLogTag}")
            } else {
                emitLog("正在连接九号 BLE（${activeCandidate.source.displayName}）：SN=${credentials.normalizedSN} · 密钥=${credentials.maskedBLEKey} · 握手=${credentials.protocolKind.shortLogTag}")
            }
            transport.connect(credentials.preferredDeviceAddress, credentials.normalizedSN)
        }
    }

    fun disconnect() {
        synchronized(stateLock) {
            _connectionGeneration += 1L
            _isConnectionRequested = false
        }
        executor.execute {
            userWantsConnection = false
            cancelTimers()
            framer.reset()
            session?.reset()
            inFlight = null
            handshakePhase = HandshakePhase.IDLE
            consecutivePreCommMACErrors = 0
            consecutiveAuthMACErrors = 0
            consecutiveAuthTimeouts = 0
            v2Fallback = null
            shortHandshakeExplicitlyRejected = false
            shortHandshakeKeyExpired = false
            consecutiveShortHandshakeTimeouts = 0
            credentialCandidates.clear()
            activeCandidateIndex = 0
            activeCredentials = null
            setActiveCredentialSource(null)
            setActiveProtocolKind(null)
            isReconnectingDisconnect = false
            tftBootGuard.resetAll()
            resetTFTProjectionSession()
            lastSpeedSuccessUptime = 0.0
            speedWindowStart = 0.0
            speedWindowCount = 0
            everSucceededFields.clear()
            voltageProbeIndex = 0
            lockedVoltageCandidateIndex = null
            lastNosPollUptime = 0.0
            consecutiveZeroNosReads = 0
            loggedFactoryNosDetected = false
            yieldLowFreqIndex = 0
            yieldLastPolledOverlay = false
            lastYieldLowFreqUptime = 0.0
            hasEverReceivedTireSamples = false
            consecutiveEmptyTireReads = 0
            lastGearPollUptime = 0.0
            lastGearChangeUptime = 0.0
            lastKnownSpeedKmh = 0.0
            lastLoggedGearRaw = null
            val cleared = synchronized(stateLock) {
                _telemetry = _telemetry.clearLiveReadings(resetVehicleCapabilities = true)
                _measuredSpeedHz = 0.0
                _telemetry
            }
            onTelemetryUpdated?.invoke(cleared)
            transport.disconnect()
            setState(NinebotBLEConnectionState.Disconnected)
            emitLog("已主动断开九号 BLE 连接")
        }
    }

    fun configureTFTProjection(enabled: Boolean, mode: NinebotTFTProjectionMode) {
        executor.execute {
            tftProjectionEnabled = enabled
            tftProjectionDefaultMode = mode
            if (!enabled) {
                tftRetryFuture?.cancel(false); tftRetryFuture = null
                pendingProjectionCommands.clear()
                dashboardExitedProjection = false
                activeProjectionMode = null
                activeSessionKeepaliveReplies = 0
                if (synchronized(stateLock) { _tftProjectionState } != NinebotTFTProjectionState.Idle) {
                    setTFTProjectionState(NinebotTFTProjectionState.Idle)
                }
            }
        }
    }

    /**
     * Defers all outgoing writes to the TFT board `0x23` (`0x23:0x71` start & `0x23:0x06/0xF7` font color)
     * for at least [delaySec] so a booting dashboard SoC is never disturbed mid-startup.
     */
    fun deferTFTWrites(delaySec: Double, reason: String? = null) {
        if (delaySec <= 0.0) return
        executor.execute {
            val now = uptimeSec()
            val prevUntil = tftBootGuard.bootReadyAtUptime
            tftBootGuard.armBootSettle(now, delayOverrideSec = delaySec)
            if (tftBootGuard.bootReadyAtUptime > prevUntil + 0.05 && !reason.isNullOrBlank()) {
                val remaining = tftBootGuard.remainingDelay(now)
                emitLog(String.format(Locale.US, "TFT 0x23 写指令静默保护 %.1fs（%s）", remaining, reason))
            }
            if (pendingProjectionCommands.isNotEmpty() || pendingTFTNaviTheme != null) {
                scheduleTFTBootFlushIfNeeded(now)
            }
        }
    }

    fun requestTFTProjectionStart(
        mode: NinebotTFTProjectionMode? = null,
        resetDashboardExit: Boolean = true,
        delaySec: Double = 0.0
    ) {
        executor.execute {
            if (!tftProjectionEnabled) {
                emitLog("BLE 0x23:0x71 实验开屏开关未开启，已跳过开屏指令")
                return@execute
            }
            if (resetDashboardExit) {
                dashboardExitedProjection = false
            } else if (dashboardExitedProjection) {
                emitLog("本轮车机端已手动退出投屏，不再自动重发 0x23:0x71 开屏")
                return@execute
            }
            if (!userWantsConnection || session?.isAuthenticated != true) {
                emitLog("BLE 尚未完成 V2 认证，待认证通过后再下发 0x23:0x71 开屏")
                return@execute
            }
            val targetMode = mode ?: tftProjectionDefaultMode
            val now = uptimeSec()
            if (delaySec > 0.0) {
                tftBootGuard.armBootSettle(now, delayOverrideSec = delaySec)
            }
            val remaining = tftBootGuard.remainingDelay(now)
            if (remaining > 0.01) {
                emitLog(
                    String.format(
                        Locale.US,
                        "车机启动缓冲中，将在 %.1fs 后下发 0x23:0x71 开屏指令（%s）",
                        remaining,
                        targetMode.shortName
                    )
                )
            }
            tftProjectionSessionEpoch += 1L
            tftRetryFuture?.cancel(false); tftRetryFuture = null
            enqueueProjectionCommand(
                command = NinebotTFTProjectionCommand.Start(targetMode),
                front = false,
                attempt = 1,
                maxAttempts = timing.tftMaxStartAttempts.coerceAtLeast(1)
            )
        }
    }

    fun requestTFTProjectionStop() {
        executor.execute {
            tftProjectionSessionEpoch += 1L
            activeProjectionMode = null
            tftRetryFuture?.cancel(false); tftRetryFuture = null
            pendingProjectionCommands.removeAll { it.command is NinebotTFTProjectionCommand.Start }
            if (!tftProjectionEnabled) return@execute
            if (!userWantsConnection || session?.isAuthenticated != true) {
                setTFTProjectionState(NinebotTFTProjectionState.Idle)
                return@execute
            }
            enqueueProjectionCommand(
                command = NinebotTFTProjectionCommand.Stop,
                front = false,
                attempt = 1,
                maxAttempts = 1
            )
        }
    }

    /**
     * Cancels any queued `0x23:0x71` start command even while [tftProjectionState] is still `Idle`
     * (e.g. queued behind an in-flight telemetry read), and only transmits a wire `[0x00]` stop
     * command if a start is already in-flight or active.
     */
    fun cancelPendingOrStopTFTProjection() {
        executor.execute {
            tftProjectionSessionEpoch += 1L
            tftRetryFuture?.cancel(false); tftRetryFuture = null
            pendingProjectionCommands.removeAll { it.command is NinebotTFTProjectionCommand.Start }
            val isStartInFlight = (inFlight as? InFlightTask.ProjectionCommand)?.cmd?.command is NinebotTFTProjectionCommand.Start
            val needsWireStop = tftProjectionState.isActiveOrStarting || isStartInFlight || activeProjectionMode != null
            activeProjectionMode = null
            if (!tftProjectionEnabled || !userWantsConnection || session?.isAuthenticated != true) {
                setTFTProjectionState(NinebotTFTProjectionState.Idle)
                return@execute
            }
            if (needsWireStop) {
                enqueueProjectionCommand(
                    command = NinebotTFTProjectionCommand.Stop,
                    front = false,
                    attempt = 1,
                    maxAttempts = 1
                )
            } else {
                setTFTProjectionState(NinebotTFTProjectionState.Idle)
            }
        }
    }

    /**
     * Configures the opt-in whitelisted 5-inch / 7-inch TFT overlay font color (`0x23:0x06 idx=0xF7`, `writeNR`, default null / OFF).
     * Updates desired state synchronously under `stateLock` so disabling (`null`) immediately blocks any concurrent
     * in-flight auth completion from emitting stale frames. Same-value non-forced updates return early without bumping
     * `_naviThemeEpoch` so an already-queued theme transition is never swallowed.
     */
    fun configureTFTNaviTheme(appearance: NinebotTFTNaviThemeAppearance?, forceSend: Boolean = false) {
        val dispatchAndEpoch = synchronized(stateLock) {
            val didChange = _desiredTFTNaviTheme != appearance
            if (appearance != null && !forceSend && !didChange) {
                return@synchronized false to _naviThemeEpoch
            }
            _desiredTFTNaviTheme = appearance
            _naviThemeEpoch += 1L
            true to _naviThemeEpoch
        }
        val (shouldDispatch, epoch) = dispatchAndEpoch
        if (!shouldDispatch) return
        executor.execute {
            if (appearance == null) {
                pendingTFTNaviTheme = null
                return@execute
            }
            val stillValid = synchronized(stateLock) {
                _naviThemeEpoch == epoch && _desiredTFTNaviTheme == appearance && _isConnectionRequested
            }
            if (!stillValid || !userWantsConnection || session?.isAuthenticated != true) return@execute
            pendingTFTNaviTheme = PendingTFTNaviTheme(appearance, isPostOpenRefresh = false)
            sendNextPollIfIdle()
        }
    }

    /** Enqueues a single whitelisted `0x23:0x06 idx=0xF7` refresh using the currently configured appearance. */
    fun resendTFTNaviThemeIfConfigured(reason: String? = null) {
        executor.execute {
            val gen = activeConnectionGeneration
            val (stillWanted, appearance) = synchronized(stateLock) {
                (_isConnectionRequested && _connectionGeneration == gen) to _desiredTFTNaviTheme
            }
            if (!stillWanted || appearance == null || !userWantsConnection || session?.isAuthenticated != true) {
                return@execute
            }
            if (!reason.isNullOrBlank()) {
                emitLog("排队补发 TFT 仪表字体颜色（${appearance.displayName} · $reason）")
            }
            pendingTFTNaviTheme = PendingTFTNaviTheme(appearance, isPostOpenRefresh = false)
            sendNextPollIfIdle()
        }
    }

    private fun clearConnectionRequestIfCurrentGeneration() {
        val gen = activeConnectionGeneration
        synchronized(stateLock) {
            if (_connectionGeneration == gen) {
                _isConnectionRequested = false
            }
        }
    }

    private fun isCurrentGenerationConnected(): Boolean {
        val gen = activeConnectionGeneration
        return synchronized(stateLock) {
            _isConnectionRequested && _connectionGeneration == gen
        }
    }

    fun resetTripPeaks() {
        synchronized(stateLock) {
            _telemetry = _telemetry.copy(peakPowerWatts = 0.0, peakRegenWatts = 0.0)
        }
    }

    fun syncBarrier() {
        executor.submit {}.get()
    }

    fun shutdown() {
        disconnect()
        executor.shutdown()
    }

    private fun wireTransportCallbacks() {
        transport.onConnected = { executor.execute { handleConnected() } }
        transport.onDisconnected = { reason -> executor.execute { handleDisconnected(reason) } }
        transport.onNotification = { chunk -> executor.execute { handleNotification(chunk) } }
        transport.onLog = { msg -> emitLog(msg) }
    }

    private fun handleConnected() {
        val creds = activeCredentials ?: return
        if (!userWantsConnection) return
        cancelTimers()
        val retryV2 = v2Fallback == V2Fallback.RETRY_ON_NEXT_LINK
        if (!retryV2 && session?.kind != creds.protocolKind) {
            try {
                val restored = sessionFactory(creds)
                session = restored
                setActiveProtocolKind(restored.kind)
            } catch (_: Exception) {
            }
        }
        val s = session ?: return
        framer.reset(isEncryptedMode = s.usesEncryptedFramingDuringHandshake)
        s.reset()
        inFlight = null
        v2Fallback = if (retryV2) V2Fallback.ON_FRESH_LINK else null
        isReconnectingDisconnect = false
        consecutiveTimeouts = 0
        consecutiveMACErrors = 0
        lastSpeedSuccessUptime = 0.0
        speedWindowStart = 0.0
        speedWindowCount = 0
        lastGearPollUptime = 0.0
        lastGearChangeUptime = 0.0
        lastKnownSpeedKmh = 0.0
        lastLoggedGearRaw = null

        try {
            if (s.kind == NinebotBLEProtocolKind.SHORT_FRAME_AUTH) {
                handshakePhase = HandshakePhase.AWAITING_SHORT_HANDSHAKE
                val req = s.makeShortHandshakeChallenge(activeProfile.bleBoard)
                setState(NinebotBLEConnectionState.Authenticating)
                emitLog(
                    String.format(
                        Locale.US,
                        "蓝牙已建链，发送 0x60/0x05 握手请求帧（%dB，bleBoard=0x%02X）",
                        req.size, activeProfile.bleBoard
                    )
                )
                transport.writeWithoutResponse(req)
                val probeTimeout = min(0.8, timing.authTimeoutSec)
                scheduleTimeout(probeTimeout) { handleAuthTimeout() }
            } else {
                handshakePhase = HandshakePhase.AWAITING_PRE_COMM
                val preComm5B = s.makePreCommChallenge(activeProfile.bleBoard)
                setState(NinebotBLEConnectionState.Authenticating)
                emitLog(
                    String.format(
                        Locale.US,
                        "蓝牙已建链，发送 V2 0x5B 预通信请求帧（%dB，bleBoard=0x%02X）",
                        preComm5B.size, activeProfile.bleBoard
                    )
                )
                transport.writeWithoutResponse(preComm5B)
                scheduleTimeout(timing.authTimeoutSec) { handleAuthTimeout() }
            }
        } catch (e: Exception) {
            emitLog("构造握手帧失败：${e.message}")
            userWantsConnection = false
            clearConnectionRequestIfCurrentGeneration()
            handshakePhase = HandshakePhase.IDLE
            setState(NinebotBLEConnectionState.Error("连接验证启动失败，请检查离线凭证"))
            transport.disconnect()
        }
    }

    private fun handleDisconnected(reason: String?) {
        if (isReconnectingDisconnect) {
            isReconnectingDisconnect = false
            return
        }
        cancelTimers()
        framer.reset()
        session?.reset()
        inFlight = null
        handshakePhase = HandshakePhase.IDLE
        resetTFTProjectionSession()
        lastSpeedSuccessUptime = 0.0
        speedWindowStart = 0.0
        speedWindowCount = 0
        yieldLastPolledOverlay = false
        lastYieldLowFreqUptime = 0.0
        hasEverReceivedTireSamples = false
        consecutiveEmptyTireReads = 0
        perFieldCooldownUntil.remove(NinebotTelemetryField.TIRE_PRESSURE)
        perFieldFailCounts[NinebotTelemetryField.TIRE_PRESSURE] = 0
        lastGearPollUptime = 0.0
        lastGearChangeUptime = 0.0
        lastKnownSpeedKmh = 0.0
        lastLoggedGearRaw = null
        val cleared = synchronized(stateLock) {
            _telemetry = _telemetry.clearLiveReadings()
            _measuredSpeedHz = 0.0
            _telemetry
        }
        onTelemetryUpdated?.invoke(cleared)

        val cur = state
        if (cur is NinebotBLEConnectionState.KeyInvalid) return
        if (!userWantsConnection) {
            if (cur !is NinebotBLEConnectionState.Disconnected) {
                setState(NinebotBLEConnectionState.Disconnected)
            }
            return
        }
        scheduleReconnect(reason ?: "连接中断")
    }

    private fun handleNotification(chunk: ByteArray) {
        framer.append(chunk)
        while (true) {
            val frame = framer.extractNextFrame() ?: break
            when (handshakePhase) {
                HandshakePhase.AWAITING_SHORT_HANDSHAKE -> handleShortHandshakeFrame(frame)
                HandshakePhase.AWAITING_PRE_COMM -> handlePreCommFrame(frame)
                HandshakePhase.AWAITING_AUTH -> handleAuthFrame(frame)
                HandshakePhase.AUTHENTICATED -> handleEncryptedFrame(frame)
                HandshakePhase.IDLE -> Unit
            }
        }
    }

    private fun handleShortHandshakeFrame(frame: ByteArray) {
        val s = session ?: return
        cancelTimeoutTimer()

        try {
            if (!isCurrentGenerationConnected()) return
            val info = s.handleShortHandshakeResponse(frame)
            framer.isEncryptedMode = true
            handshakePhase = HandshakePhase.AUTHENTICATED
            reconnectAttempt = 0
            consecutiveTimeouts = 0
            consecutiveMACErrors = 0
            consecutivePreCommMACErrors = 0
            consecutiveAuthMACErrors = 0
            consecutiveAuthTimeouts = 0
            v2Fallback = null
            shortHandshakeExplicitlyRejected = false
            shortHandshakeKeyExpired = false
            consecutiveShortHandshakeTimeouts = 0
            setActiveProtocolKind(NinebotBLEProtocolKind.SHORT_FRAME_AUTH)
            val sourceName = activeCredentialSource?.displayName ?: NinebotBLECredentialSource.MANUAL_OFFLINE.displayName
            val snDisplay = info.sn.ifEmpty { activeCredentials?.normalizedSN ?: "" }
            setState(NinebotBLEConnectionState.Connected(snDisplay, info.pn))
            val diagSuffix = if (info.diagnosticSummary.isNotEmpty()) " | ${info.diagnosticSummary}" else ""
            emitLog("0x60/0x06 握手通过（$sourceName）！SN=$snDisplay，已切换加密只读会话$diagSuffix")
            val gen = activeConnectionGeneration
            val (stillWanted, liveAppearance) = synchronized(stateLock) {
                (_isConnectionRequested && _connectionGeneration == gen) to _desiredTFTNaviTheme
            }
            if (!stillWanted) return
            liveAppearance?.let { pendingTFTNaviTheme = PendingTFTNaviTheme(it, isPostOpenRefresh = false) }
            sendNextPollIfIdle()
        } catch (e: NinebotV2CryptoException.CredentialExpiredOrMismatch) {
            val diagSuffix = s.lastAuthDiagnosticSummary?.let { " | 0x60/0x06摘要：$it" } ?: ""
            shortHandshakeExplicitlyRejected = true
            shortHandshakeKeyExpired = true
            if (beginSameLinkV2Fallback(V2Fallback.AFTER_SHORT_REJECTION, "0x60/0x06 未通过，尝试 0x5B/0x5D 兼容握手", diagSuffix)) {
                return
            }
            emitLog("0x60/0x06 握手校验失败：${e.message}$diagSuffix")
            forceReconnect("车辆验证未通过")
        } catch (e: NinebotV2CryptoException) {
            val diagSuffix = s.lastAuthDiagnosticSummary?.let { " | 0x60/0x06摘要：$it" } ?: ""
            if (e is NinebotV2CryptoException.ShortHandshakeRejected ||
                e is NinebotV2CryptoException.MissingHandshakeSignature ||
                e is NinebotV2CryptoException.HandshakeSignatureMismatch
            ) {
                shortHandshakeExplicitlyRejected = true
                if (beginSameLinkV2Fallback(V2Fallback.AFTER_SHORT_REJECTION, "0x60/0x06 未匹配，尝试 0x5B/0x5D 兼容握手", diagSuffix)) {
                    return
                }
            }
            emitLog("0x60/0x06 握手校验失败：${e.message}$diagSuffix")
            forceReconnect("车辆验证未通过")
        } catch (e: Exception) {
            val diagSuffix = s.lastAuthDiagnosticSummary?.let { " | 0x60/0x06摘要：$it" } ?: ""
            emitLog("0x60/0x06 握手异常：${e.message}$diagSuffix")
            forceReconnect("车辆验证异常")
        }
    }

    private fun beginSameLinkV2Fallback(fallback: V2Fallback, reason: String, diagSuffix: String): Boolean {
        if (v2Fallback != null) return false
        val creds = activeCredentials ?: return false
        val bleKey = creds.bleKeyData ?: return false
        val v2Session = try {
            NinebotV2ReadOnlySession(creds.effectiveBLEName, creds.normalizedSN, bleKey, creds.advertisedSNLength)
        } catch (_: Exception) {
            return false
        }
        return try {
            val preComm5B = v2Session.makePreCommChallenge(activeProfile.bleBoard)
            session = v2Session
            setActiveProtocolKind(NinebotBLEProtocolKind.V2_AUTH)
            v2Fallback = fallback
            framer.reset(isEncryptedMode = true)
            handshakePhase = HandshakePhase.AWAITING_PRE_COMM
            emitLog("$reason$diagSuffix，同链发送 0x5B 预通信请求帧（${preComm5B.size}B）")
            transport.writeWithoutResponse(preComm5B)
            scheduleTimeout(timing.authTimeoutSec) { handleAuthTimeout() }
            true
        } catch (e: Exception) {
            emitLog("切换 0x5B 兼容握手失败：${e.message}")
            false
        }
    }

    private fun handlePreCommFrame(frame: ByteArray) {
        val s = session ?: return
        cancelTimeoutTimer()

        try {
            val auth5D = s.handlePreCommResponse(frame, activeProfile.bleBoard)
            handshakePhase = HandshakePhase.AWAITING_AUTH
            val diagSuffix = s.lastAuthDiagnosticSummary?.let { " | $it" } ?: ""
            emitLog("收到 V2 0x5B 预通信参数，发送 0x5D 认证帧（${auth5D.size}B）$diagSuffix")
            transport.writeWithoutResponse(auth5D)
            scheduleTimeout(timing.authTimeoutSec) { handleAuthTimeout() }
        } catch (e: NinebotV2CryptoException.VehicleNotPaired) {
            val diagSuffix = s.lastAuthDiagnosticSummary?.let { " | 0x5B摘要：$it" } ?: ""
            if (v2Fallback != null) {
                if (!shortHandshakeExplicitlyRejected && consecutiveShortHandshakeTimeouts < 2) {
                    emitLog("0x60/0x05 首轮无应答且 0x5B 未配对$diagSuffix，重连重试短帧验证")
                    forceReconnect("重试连接验证", min(0.35, timing.reconnectBaseDelaySec))
                    return
                }
                if (shortHandshakeExplicitlyRejected) {
                    if (tryAdvanceCredentialCandidate("离线凭证未通过验证", diagSuffix)) {
                        return
                    }
                    userWantsConnection = false
                    clearConnectionRequestIfCurrentGeneration()
                    handshakePhase = HandshakePhase.IDLE
                    cancelTimers()
                    val msg = keyInvalidMessageForExhaustedCandidates()
                    setActiveCredentialSource(null)
                    setActiveProtocolKind(null)
                    setState(NinebotBLEConnectionState.KeyInvalid(msg))
                    emitLog("离线凭证经 0x60/0x06 与 0x5B 双重验证未通过$diagSuffix，已停止自动重连")
                    transport.disconnect()
                    return
                }
            }
            // Vehicle reports no V2 key paired (`idx == 0`); never send 0x5C and never loop retries.
            userWantsConnection = false
            clearConnectionRequestIfCurrentGeneration()
            handshakePhase = HandshakePhase.IDLE
            cancelTimers()
            setActiveCredentialSource(null)
            setActiveProtocolKind(null)
            val msg = "车辆尚未完成蓝牙配对，无法进行只读验证"
            setState(NinebotBLEConnectionState.KeyInvalid(msg))
            emitLog("0x5B 预通信拒绝：${e.message}$diagSuffix，已停止自动重连")
            transport.disconnect()
        } catch (e: NinebotV2CryptoException.MacVerificationFailed) {
            val diagSuffix = s.lastAuthDiagnosticSummary?.let { " | 0x5B摘要：$it" } ?: ""
            consecutivePreCommMACErrors += 1
            if (consecutivePreCommMACErrors >= 2 &&
                tryAdvanceCredentialCandidate("车辆标识与当前候选不匹配", diagSuffix)
            ) {
                return
            }
            emitLog("0x5B 预通信校验失败：${e.message}$diagSuffix")
            forceReconnect("车辆验证未通过")
        } catch (e: NinebotV2CryptoException) {
            val diagSuffix = s.lastAuthDiagnosticSummary?.let { " | 0x5B摘要：$it" } ?: ""
            emitLog("0x5B 预通信校验失败：${e.message}$diagSuffix")
            forceReconnect("车辆验证未通过")
        } catch (e: Exception) {
            val diagSuffix = s.lastAuthDiagnosticSummary?.let { " | 0x5B摘要：$it" } ?: ""
            emitLog("0x5B 预通信异常：${e.message}$diagSuffix")
            forceReconnect("车辆验证异常")
        }
    }

    private fun handleAuthFrame(frame: ByteArray) {
        val s = session ?: return
        cancelTimeoutTimer()

        try {
            if (!isCurrentGenerationConnected()) return
            val info = s.handleAuthResponse(frame, activeProfile.bleBoard)
            handshakePhase = HandshakePhase.AUTHENTICATED
            reconnectAttempt = 0
            consecutiveTimeouts = 0
            consecutiveMACErrors = 0
            consecutivePreCommMACErrors = 0
            consecutiveAuthMACErrors = 0
            consecutiveAuthTimeouts = 0
            val resolvedFromFallback = v2Fallback != null
            v2Fallback = null
            shortHandshakeExplicitlyRejected = false
            shortHandshakeKeyExpired = false
            consecutiveShortHandshakeTimeouts = 0
            setActiveProtocolKind(NinebotBLEProtocolKind.V2_AUTH)
            if (resolvedFromFallback) {
                val cur = activeCredentials
                if (cur != null && cur.protocolKind != NinebotBLEProtocolKind.V2_AUTH) {
                    val updated = cur.copy(protocolKind = NinebotBLEProtocolKind.V2_AUTH)
                    activeCredentials = updated
                    if (activeCandidateIndex in credentialCandidates.indices) {
                        val src = credentialCandidates[activeCandidateIndex].source
                        credentialCandidates[activeCandidateIndex] = NinebotBLECredentialCandidate(src, updated)
                        onCredentialProtocolResolved?.invoke(src, NinebotBLEProtocolKind.V2_AUTH)
                    }
                }
            }
            val sourceName = activeCredentialSource?.displayName ?: NinebotBLECredentialSource.MANUAL_OFFLINE.displayName
            val snDisplay = info.sn.ifEmpty { activeCredentials?.normalizedSN ?: "" }
            setState(NinebotBLEConnectionState.Connected(snDisplay, ""))
            val diagSuffix = if (info.diagnosticSummary.isNotEmpty()) " | ${info.diagnosticSummary}" else ""
            emitLog("V2 0x5D 认证通过（$sourceName）！SN=${info.sn}，已切换加密只读会话$diagSuffix")
            val gen = activeConnectionGeneration
            val (stillWanted, liveAppearance) = synchronized(stateLock) {
                (_isConnectionRequested && _connectionGeneration == gen) to _desiredTFTNaviTheme
            }
            if (!stillWanted) return
            liveAppearance?.let { pendingTFTNaviTheme = PendingTFTNaviTheme(it, isPostOpenRefresh = false) }
            sendNextPollIfIdle()
        } catch (e: NinebotV2CryptoException.AuthRejected) {
            val diagSuffix = s.lastAuthDiagnosticSummary?.let { " | 0x5D摘要：$it" } ?: ""
            if (v2Fallback != null && !shortHandshakeExplicitlyRejected && consecutiveShortHandshakeTimeouts < 2) {
                emitLog("0x60/0x05 首轮无应答且 0x5D 未匹配$diagSuffix，重连重试短帧验证")
                forceReconnect("重试连接验证", min(0.35, timing.reconnectBaseDelaySec))
                return
            }
            if (tryAdvanceCredentialCandidate("车辆拒绝该密钥", diagSuffix)) {
                return
            }
            userWantsConnection = false
            clearConnectionRequestIfCurrentGeneration()
            handshakePhase = HandshakePhase.IDLE
            cancelTimers()
            val msg = keyInvalidMessageForExhaustedCandidates()
            setActiveCredentialSource(null)
            setActiveProtocolKind(null)
            setState(NinebotBLEConnectionState.KeyInvalid(msg))
            emitLog("0x5D 认证拒绝：${e.message}$diagSuffix，已停止自动重连")
            transport.disconnect()
        } catch (e: NinebotV2CryptoException.MacVerificationFailed) {
            val diagSuffix = s.lastAuthDiagnosticSummary?.let { " | 0x5D摘要：$it" } ?: ""
            consecutiveAuthMACErrors += 1
            if (consecutiveAuthMACErrors >= 2) {
                if (tryAdvanceCredentialCandidate("连续校验不匹配", diagSuffix)) {
                    return
                }
                userWantsConnection = false
                clearConnectionRequestIfCurrentGeneration()
                handshakePhase = HandshakePhase.IDLE
                cancelTimers()
                val msg = keyInvalidMessageForExhaustedCandidates()
                setActiveCredentialSource(null)
                setActiveProtocolKind(null)
                setState(NinebotBLEConnectionState.KeyInvalid(msg))
                emitLog("0x5D 连续 MAC 校验失败（第 $consecutiveAuthMACErrors 次），判定凭证不匹配并停止重连$diagSuffix")
                transport.disconnect()
                return
            }
            emitLog("0x5D 认证校验失败：${e.message}$diagSuffix")
            forceReconnect("车辆验证未通过")
        } catch (e: NinebotV2CryptoException) {
            val diagSuffix = s.lastAuthDiagnosticSummary?.let { " | 0x5D摘要：$it" } ?: ""
            emitLog("0x5D 认证校验失败：${e.message}$diagSuffix")
            forceReconnect("车辆验证未通过")
        } catch (e: Exception) {
            val diagSuffix = s.lastAuthDiagnosticSummary?.let { " | 0x5D摘要：$it" } ?: ""
            emitLog("0x5D 认证异常：${e.message}$diagSuffix")
            forceReconnect("车辆验证异常")
        }
    }

    private fun handleEncryptedFrame(frame: ByteArray) {
        val s = session ?: return
        try {
            val resp = s.parseEncryptedResponse(frame)
            consecutiveMACErrors = 0

            // Intercept TFT projection frames (`src == tftBoard && cmd == 0x71`) BEFORE normal telemetry matching.
            if (resp.sourceBoard == (activeProfile.tftBoard and 0xFF) && resp.command == 0x71) {
                handleTFTProjectionFrame(resp)
                return
            }

            val currentTask = inFlight as? InFlightTask.TelemetryRead ?: return
            val current = currentTask.req
            if (resp.sourceBoard != (current.spec.board and 0xFF) || resp.register != current.spec.register) return

            cancelTimeoutTimer()
            inFlight = null
            consecutiveTimeouts = 0

            // Discard late in-flight gear replies if demand-driven gear polling was turned OFF mid-request.
            if (current.field == NinebotTelemetryField.GEAR && gearPollingMode == NinebotGearPollingMode.OFF) {
                scheduleNextPoll()
                return
            }

            val nowUptime = uptimeSec()
            val hadPriorTireSamples = synchronized(stateLock) { _telemetry.tirePressure.hasSamples }
            var preservedTransientEmptyTire = false
            var updatedSnap: VehicleBLETelemetry? = null
            val decodedOK = synchronized(stateLock) {
                if (current.field == NinebotTelemetryField.TIRE_PRESSURE) {
                    val decoded = TirePressureReading.decode(resp.payload)
                    if (decoded == null) {
                        _failedReads += 1
                        if (!hasEverReceivedTireSamples || (perFieldFailCounts[NinebotTelemetryField.TIRE_PRESSURE] ?: 0) >= 1) {
                            _telemetry = _telemetry.clearField(NinebotTelemetryField.TIRE_PRESSURE)
                            updatedSnap = _telemetry
                        }
                        false
                    } else {
                        _successfulReads += 1
                        if (decoded.hasSamples) {
                            _telemetry = _telemetry.copy(
                                tirePressure = decoded,
                                lastTireUpdatedUptimeSec = nowUptime,
                                lastUpdatedMs = System.currentTimeMillis()
                            )
                            updatedSnap = _telemetry
                        } else if (hasEverReceivedTireSamples && hadPriorTireSamples && consecutiveEmptyTireReads == 0) {
                            preservedTransientEmptyTire = true
                        } else {
                            _telemetry = _telemetry.copy(
                                tirePressure = decoded,
                                lastTireUpdatedUptimeSec = nowUptime,
                                lastUpdatedMs = System.currentTimeMillis()
                            )
                            updatedSnap = _telemetry
                        }
                        true
                    }
                } else {
                    val (ok, nextTel) = _telemetry.applyDecodedPayload(
                        payload = resp.payload,
                        field = current.field,
                        voltageScale = current.voltageScale,
                        voltageSourceDesc = current.voltageLabel,
                        powerDecodingMode = activeProfile.powerDecodingMode,
                        uptimeSec = nowUptime,
                        vehicleSN = activeCredentials?.normalizedSN
                    )
                    if (ok) {
                        _telemetry = nextTel
                        _successfulReads += 1
                        updatedSnap = _telemetry
                    } else {
                        _failedReads += 1
                        if (current.field != NinebotTelemetryField.VOLTAGE) {
                            _telemetry = _telemetry.clearField(current.field)
                            updatedSnap = _telemetry
                        }
                    }
                    ok
                }
            }
            if (decodedOK) {
                perFieldFailCounts[current.field] = 0
                if (current.field == NinebotTelemetryField.TIRE_PRESSURE) {
                    val hasNow = synchronized(stateLock) { _telemetry.tirePressure.hasSamples }
                    val refreshSec = maxOf(timing.pollIntervalSec, timing.tirePressureRefreshIntervalSec)
                    val retrySec = maxOf(timing.pollIntervalSec, timing.tirePressureRetryCooldownSec)
                    if (hasNow && !preservedTransientEmptyTire) {
                        hasEverReceivedTireSamples = true
                        consecutiveEmptyTireReads = 0
                        perFieldCooldownUntil[NinebotTelemetryField.TIRE_PRESSURE] = nowUptime + refreshSec
                        if (!hadPriorTireSamples) {
                            emitLog("原厂胎压与胎温 (0x04:0x8A) 已收到有效回包")
                        }
                    } else {
                        consecutiveEmptyTireReads = min(consecutiveEmptyTireReads + 1, 100)
                        val emptyCooldown = when {
                            preservedTransientEmptyTire || (!hasEverReceivedTireSamples && consecutiveEmptyTireReads <= 3) -> retrySec
                            consecutiveEmptyTireReads >= 6 -> maxOf(60.0, refreshSec * 2.0)
                            else -> refreshSec
                        }
                        perFieldCooldownUntil[NinebotTelemetryField.TIRE_PRESSURE] = nowUptime + emptyCooldown
                    }
                } else {
                    perFieldCooldownUntil.remove(current.field)
                }
                everSucceededFields.add(current.field)
                if (current.field == NinebotTelemetryField.VOLTAGE && current.voltageCandidateIndex != null) {
                    if (lockedVoltageCandidateIndex != current.voltageCandidateIndex) {
                        lockedVoltageCandidateIndex = current.voltageCandidateIndex
                        val vStr = synchronized(stateLock) { _telemetry.packVoltageVolts }
                            ?.let { String.format(Locale.US, "%.2fV", it) } ?: "--"
                        emitLog("已锁定电池电压寄存器：${current.voltageLabel ?: ""} -> $vStr")
                    }
                } else if (current.field == NinebotTelemetryField.SPEED) {
                    lastSpeedSuccessUptime = nowUptime
                    lastKnownSpeedKmh = updatedSnap?.speedKmh ?: 0.0
                    if (speedWindowStart == 0.0) {
                        speedWindowStart = nowUptime
                        speedWindowCount = 0
                    } else {
                        speedWindowCount += 1
                        val elapsed = nowUptime - speedWindowStart
                        if (elapsed >= 1.5) {
                            val hz = speedWindowCount / elapsed
                            synchronized(stateLock) { _measuredSpeedHz = hz }
                            speedWindowStart = nowUptime
                            speedWindowCount = 0
                        }
                    }
                } else if (current.field == NinebotTelemetryField.NOS) {
                    val (pct, open) = synchronized(stateLock) { _telemetry.nosPercent to _telemetry.nosOpen }
                    if (open == true || (pct ?: 0) > 0) {
                        consecutiveZeroNosReads = 0
                        if (!loggedFactoryNosDetected) {
                            loggedFactoryNosDetected = true
                            emitLog(
                                String.format(
                                    Locale.US,
                                    "原厂氮气状态 (0x%02X:0x%02X) 已识别：余量 %d%% · %s",
                                    current.spec.board, current.spec.register, pct ?: 0,
                                    if (open == true) "允许释放" else "未允许"
                                )
                            )
                        }
                    } else {
                        consecutiveZeroNosReads = min(consecutiveZeroNosReads + 1, 100)
                    }
                } else if (current.field == NinebotTelemetryField.GEAR) {
                    val telemetry = updatedSnap
                    val raw = telemetry?.gearRaw
                    if (telemetry != null && raw != null) {
                        val label = telemetry.gearReading.label
                        val prev = lastLoggedGearRaw
                        if (prev != null) {
                            if (prev != raw) {
                                lastGearChangeUptime = nowUptime
                                val prevLabel = VehicleGearReading.ninebotLabel(prev, telemetry.usesDz110PMk2GearLabels) ?: "G$prev"
                                emitLog(
                                    String.format(
                                        Locale.US,
                                        "原厂档位切换 (0x%02X:0x%02X)：raw=%d(%s) -> raw=%d(%s)",
                                        current.spec.board, current.spec.register, prev, prevLabel, raw, label
                                    )
                                )
                            }
                        } else {
                            emitLog(
                                String.format(
                                    Locale.US,
                                    "原厂档位 (0x%02X:0x%02X) 已识别：raw=%d -> %s",
                                    current.spec.board, current.spec.register, raw, label
                                )
                            )
                        }
                        lastLoggedGearRaw = raw
                    }
                } else if (current.field == NinebotTelemetryField.DIS_STATUS || current.field == NinebotTelemetryField.MAIN_POWER) {
                    val powerOn = synchronized(stateLock) { _telemetry.effectiveVehiclePoweredOn }
                    if (powerOn != null) {
                        handleObservedPowerState(isOn = powerOn, now = nowUptime)
                    }
                }
            } else if (current.field == NinebotTelemetryField.VOLTAGE) {
                advanceVoltageProbeCandidate("返回值不在主电瓶区间 (25V..115V)")
            } else if (current.field == NinebotTelemetryField.TIRE_PRESSURE) {
                val fails = (perFieldFailCounts[NinebotTelemetryField.TIRE_PRESSURE] ?: 0) + 1
                perFieldFailCounts[NinebotTelemetryField.TIRE_PRESSURE] = fails
                val retrySec = maxOf(timing.pollIntervalSec, timing.tirePressureRetryCooldownSec)
                val cd = if (hasEverReceivedTireSamples) {
                    if (fails == 1) {
                        retrySec
                    } else {
                        min(60.0, timing.registerCooldownSec * 2.0.pow(min(fails - 2, 2).toDouble()))
                    }
                } else {
                    when (fails) {
                        1 -> timing.registerCooldownSec
                        2 -> maxOf(60.0, timing.registerCooldownSec)
                        else -> min(timing.maxRegisterCooldownSec, 300.0)
                    }
                }
                perFieldCooldownUntil[NinebotTelemetryField.TIRE_PRESSURE] = nowUptime + cd
                if (!hasEverReceivedTireSamples || fails >= 2) {
                    emitLog("寄存器 ${current.field.displayName} 返回无效值或长度不足（${resp.payload.size}B），已降级显示 --")
                } else {
                    emitLog("原厂胎压回包异常（${resp.payload.size}B），保留当前读数并在 ${cd.toInt()}s 后重试")
                }
            } else {
                val fails = (perFieldFailCounts[current.field] ?: 0) + 1
                perFieldFailCounts[current.field] = fails
                if (fails >= 2) {
                    perFieldCooldownUntil[current.field] = nowUptime + timing.registerCooldownSec
                }
                emitLog("寄存器 ${current.field.displayName} 返回无效值或长度不足（${resp.payload.size}B），已降级显示 --")
            }
            updatedSnap?.let { onTelemetryUpdated?.invoke(it) }
            scheduleNextPoll()
        } catch (e: NinebotV2CryptoException) {
            consecutiveMACErrors += 1
            synchronized(stateLock) { _failedReads += 1 }
            emitLog("密文响应校验失败（第 $consecutiveMACErrors 次）：${e.message}")
            if (consecutiveMACErrors >= timing.maxConsecutiveMACErrors) {
                forceReconnect("数据校验异常，请关闭官方「九号出行」后台")
            }
        } catch (e: Exception) {
            consecutiveMACErrors += 1
            emitLog("密文响应解析异常（第 $consecutiveMACErrors 次）：${e.message}")
            if (consecutiveMACErrors >= timing.maxConsecutiveMACErrors) {
                forceReconnect("数据校验异常")
            }
        }
    }

    private fun scheduleNextPoll(delayOverrideSec: Double? = null) {
        nextPollFuture?.cancel(false)
        if (!userWantsConnection || !isCurrentGenerationConnected() || session?.isAuthenticated != true) return
        val intervalSec = if (delayOverrideSec != null) {
            delayOverrideSec.coerceAtLeast(0.001)
        } else {
            val now = uptimeSec()
            val hasReadyTFT = hasReadyTFTWrites(now)
            when {
                backgroundStandbyMode && !hasReadyTFT ->
                    maxOf(timing.pollIntervalSec, timing.backgroundStandbyPollIntervalSec)
                externalControllerYieldMode && !hasReadyTFT ->
                    if (gearPollingMode != NinebotGearPollingMode.OFF && isFieldReady(NinebotTelemetryField.GEAR, now)) {
                        yieldGearPollInterval(now)
                    } else {
                        maxOf(timing.pollIntervalSec, timing.externalControllerYieldPollIntervalSec)
                    }
                else -> timing.pollIntervalSec
            }
        }
        val delayMs = (intervalSec * 1000.0).toLong().coerceAtLeast(1L)
        nextPollFuture = executor.schedule({ sendNextPollIfIdle() }, delayMs, TimeUnit.MILLISECONDS)
    }

    private fun sendNextPollIfIdle() {
        val s = session ?: return
        if (!userWantsConnection ||
            !isCurrentGenerationConnected() ||
            !s.isAuthenticated ||
            inFlight != null ||
            handshakePhase != HandshakePhase.AUTHENTICATED
        ) return

        // Enforce minimum inter-frame gap after any fire-and-forget (`writeWithoutResponse`) TFT frame
        // so consecutive writes (e.g. `0x06/0xF7` followed immediately by `0x71`) never collide back-to-back.
        val now = uptimeSec()
        val elapsedSinceFireAndForget = now - lastFireAndForgetTxUptime
        if (elapsedSinceFireAndForget >= 0.0 && elapsedSinceFireAndForget < timing.pollIntervalSec) {
            scheduleNextPoll(delayOverrideSec = timing.pollIntervalSec - elapsedSinceFireAndForget)
            return
        }

        val isTFTDeferred = tftBootGuard.remainingDelay(now) > 0.0

        // Priority 1: Whitelisted TFT projection commands (`0x23:0x71`) execute strictly serialized ahead of polling.
        // Start commands are held until the vehicle boot settle window completes; stop/keepaliveReply/exitAck never block.
        val readyIdx = pendingProjectionCommands.indexOfFirst { item ->
            if (item.command is NinebotTFTProjectionCommand.Start) !isTFTDeferred else true
        }
        if (readyIdx >= 0) {
            val pending = pendingProjectionCommands.removeAt(readyIdx)
            sendProjectionCommand(pending, s)
            return
        }

        // Priority 2: Whitelisted 5-inch / 7-inch TFT overlay font color (`0x23:0x06 idx=0xF7`, `writeNR`).
        if (!isTFTDeferred) {
            pendingTFTNaviTheme?.let { pending ->
                pendingTFTNaviTheme = null
                sendTFTNaviTheme(pending.appearance, s)
                return
            }
        }

        if (isTFTDeferred && (pendingProjectionCommands.isNotEmpty() || pendingTFTNaviTheme != null)) {
            scheduleTFTBootFlushIfNeeded(now)
        }

        val nextField = selectNextField(now)
        if (nextField == null) {
            scheduleNextPoll()
            return
        }
        var spec = activeProfile.spec(nextField)
        var voltageScale = activeProfile.voltageScale
        var voltageLabel: String? = null
        var voltageCandIdx: Int? = null
        if (nextField == NinebotTelemetryField.VOLTAGE) {
            val candidates = activeProfile.voltageProbeCandidates
            if (candidates.isNotEmpty()) {
                val idx = min(lockedVoltageCandidateIndex ?: voltageProbeIndex, candidates.size - 1)
                val chosen = candidates[idx]
                spec = chosen.spec
                voltageScale = chosen.scale
                voltageLabel = chosen.label
                voltageCandIdx = idx
            }
        }
        try {
            val enc = s.makeReadRegisterFrame(spec.board, spec.register, spec.length)
            inFlight = InFlightTask.TelemetryRead(
                InFlightRequest(
                    field = nextField,
                    spec = spec,
                    counter = enc.counter,
                    sentAt = now,
                    voltageScale = voltageScale,
                    voltageLabel = voltageLabel,
                    voltageCandidateIndex = voltageCandIdx
                )
            )
            transport.writeWithoutResponse(enc.wire)
            scheduleTimeout(timing.requestTimeoutSec) { handleRequestTimeout(enc.counter) }
        } catch (e: Exception) {
            emitLog("构造只读帧失败（${nextField.displayName}）：${e.message}")
            forceReconnect("蓝牙通信异常")
        }
    }

    private fun enqueueProjectionCommand(
        command: NinebotTFTProjectionCommand,
        front: Boolean,
        attempt: Int,
        maxAttempts: Int
    ) {
        when (command) {
            is NinebotTFTProjectionCommand.Start, NinebotTFTProjectionCommand.Stop -> {
                pendingProjectionCommands.removeAll {
                    it.command is NinebotTFTProjectionCommand.Start || it.command is NinebotTFTProjectionCommand.Stop
                }
            }
            NinebotTFTProjectionCommand.KeepaliveReply -> {
                pendingProjectionCommands.removeAll { it.command is NinebotTFTProjectionCommand.KeepaliveReply }
            }
            NinebotTFTProjectionCommand.ExitAck -> {
                pendingProjectionCommands.removeAll { it.command is NinebotTFTProjectionCommand.ExitAck }
            }
        }
        val item = PendingProjectionCommand(command, attempt, maxAttempts, tftProjectionSessionEpoch)
        if (front) pendingProjectionCommands.addFirst(item) else pendingProjectionCommands.addLast(item)
        sendNextPollIfIdle()
    }

    private fun sendProjectionCommand(pending: PendingProjectionCommand, session: NinebotReadOnlySessionProtocol) {
        val tftBoard = activeProfile.tftBoard and 0xFF
        try {
            val enc = session.makeTFTProjectionFrame(tftBoard, pending.command)
            val dataDesc = formatHex(pending.command.payloadBytes)
            emitLog(
                String.format(
                    Locale.US,
                    "TX TFT 0x71 %s：3E -> 0x%02X cmd=0x71 idx=0x%02X data=%s (ctr=%d)",
                    pending.command.logDescription, tftBoard, pending.command.indexByte, dataDesc, enc.counter
                )
            )
            if (pending.command.expectsAck) {
                val now = uptimeSec()
                inFlight = InFlightTask.ProjectionCommand(
                    InFlightProjectionCommand(
                        command = pending.command,
                        tftBoard = tftBoard,
                        counter = enc.counter,
                        attempt = pending.attempt,
                        maxAttempts = pending.maxAttempts,
                        sentAt = now,
                        sessionEpoch = pending.sessionEpoch
                    )
                )
                when (val cmd = pending.command) {
                    is NinebotTFTProjectionCommand.Start -> {
                        activeProjectionMode = cmd.mode
                        synchronized(stateLock) {
                            _tftProjectionStats = _tftProjectionStats.copy(
                                startAttempts = _tftProjectionStats.startAttempts + 1,
                                lastEventSummary = "已发开屏(${cmd.mode.shortName} 第${pending.attempt}/${pending.maxAttempts}次)"
                            )
                        }
                        setTFTProjectionState(NinebotTFTProjectionState.Starting(cmd.mode, pending.attempt, pending.maxAttempts))
                    }
                    NinebotTFTProjectionCommand.Stop -> {
                        synchronized(stateLock) {
                            _tftProjectionStats = _tftProjectionStats.copy(lastEventSummary = "已发优雅退屏(0x00)")
                        }
                        setTFTProjectionState(NinebotTFTProjectionState.Stopping)
                    }
                    else -> Unit
                }
                transport.writeWithoutResponse(enc.wire)
                scheduleTimeout(timing.tftCommandTimeoutSec.coerceAtLeast(0.05)) {
                    handleProjectionTimeout(enc.counter)
                }
            } else {
                transport.writeWithoutResponse(enc.wire)
                lastFireAndForgetTxUptime = uptimeSec()
                when (pending.command) {
                    NinebotTFTProjectionCommand.KeepaliveReply -> {
                        activeSessionKeepaliveReplies += 1
                        synchronized(stateLock) {
                            val nextCount = _tftProjectionStats.keepaliveRepliesSent + 1
                            _tftProjectionStats = _tftProjectionStats.copy(
                                keepaliveRepliesSent = nextCount,
                                lastEventSummary = "已回 0x71/0x30 探活应答 [01]（累计 $nextCount 次）"
                            )
                        }
                        activeProjectionMode?.let { mode ->
                            setTFTProjectionState(NinebotTFTProjectionState.Active(mode, activeSessionKeepaliveReplies))
                        }
                    }
                    NinebotTFTProjectionCommand.ExitAck -> {
                        synchronized(stateLock) {
                            _tftProjectionStats = _tftProjectionStats.copy(
                                exitAcksSent = _tftProjectionStats.exitAcksSent + 1,
                                lastEventSummary = "已回 0x71/0xFF 空载荷退出 ACK"
                            )
                        }
                    }
                    else -> Unit
                }
                scheduleNextPoll()
            }
        } catch (e: Exception) {
            emitLog("发送 TFT 0x71 指令被拦截或失败：${e.message}")
            if (pending.command is NinebotTFTProjectionCommand.Start) {
                setTFTProjectionState(NinebotTFTProjectionState.NoAckFallback("自动开屏未生效，已继续普通投屏"))
            }
            scheduleNextPoll()
        }
    }

    private fun sendTFTNaviTheme(
        appearance: NinebotTFTNaviThemeAppearance,
        session: NinebotReadOnlySessionProtocol
    ) {
        val gen = activeConnectionGeneration
        // Check authorization before encrypting or consuming txCounter (no callbacks between check and write).
        val stillAuthorized = synchronized(stateLock) {
            _isConnectionRequested && _connectionGeneration == gen && _desiredTFTNaviTheme == appearance
        }
        if (!stillAuthorized || !userWantsConnection || !session.isAuthenticated) {
            scheduleNextPoll()
            return
        }
        val tftBoard = activeProfile.tftBoard and 0xFF
        if (tftBoard != 0x23) {
            emitLog(String.format(Locale.US, "安全拦截：TFT 仪表字体颜色仅允许目标板址 0x23，已跳过自定义板址 0x%02X", tftBoard))
            scheduleNextPoll()
            return
        }
        try {
            val enc = session.makeTFTNaviThemeFrame(tftBoard, appearance)
            // Final lock check immediately prior to transport handoff (emitLog runs strictly AFTER write).
            val stillAuthorizedBeforeWrite = synchronized(stateLock) {
                _isConnectionRequested && _connectionGeneration == gen && _desiredTFTNaviTheme == appearance
            }
            if (!stillAuthorizedBeforeWrite) {
                scheduleNextPoll()
                return
            }
            transport.writeWithoutResponse(enc.wire)
            lastFireAndForgetTxUptime = uptimeSec()
            synchronized(stateLock) {
                val nextCount = _tftNaviThemeStats.sentCount + 1
                _tftNaviThemeStats = _tftNaviThemeStats.copy(
                    sentCount = nextCount,
                    lastSentAppearance = appearance,
                    lastEventSummary = "已提交${appearance.displayName}（累计 $nextCount 次）"
                )
            }
            val dataDesc = formatHex(appearance.payloadBytes)
            emitLog(
                String.format(
                    Locale.US,
                    "TX TFT 0x06 %s：3E -> 0x%02X cmd=0x06 idx=0xF7 data=%s (ctr=%d)",
                    appearance.logDescription, tftBoard, dataDesc, enc.counter
                )
            )
        } catch (e: Exception) {
            emitLog("发送 TFT 0x06/0xF7 昼夜字色指令被拦截或失败：${e.message}")
        }
        scheduleNextPoll()
    }

    private fun handleTFTProjectionFrame(resp: NinebotRegisterResponse) {
        val hexStr = formatHex(resp.payload)
        when (resp.register) {
            0x00 -> {
                emitLog(
                    String.format(
                        Locale.US,
                        "RX TFT 0x71 ACK：0x%02X -> 3E cmd=0x71 idx=0x00 data=%s (ctr=%d)",
                        resp.sourceBoard, hexStr, resp.counter
                    )
                )
                synchronized(stateLock) {
                    _tftProjectionStats = _tftProjectionStats.copy(acksReceived = _tftProjectionStats.acksReceived + 1)
                }
                val projTask = inFlight as? InFlightTask.ProjectionCommand
                if (projTask != null && projTask.cmd.command.indexByte == 0x00) {
                    val proj = projTask.cmd
                    cancelTimeoutTimer()
                    inFlight = null
                    consecutiveTimeouts = 0
                    val rttMs = ((uptimeSec() - proj.sentAt) * 1000.0).coerceAtLeast(0.0)
                    when (val cmd = proj.command) {
                        is NinebotTFTProjectionCommand.Start -> {
                            if (proj.sessionEpoch != tftProjectionSessionEpoch) {
                                emitLog("忽略已取消会话的延迟 TFT 0x71 开屏应答（即将发送退屏）")
                            } else {
                                tftRetryFuture?.cancel(false); tftRetryFuture = null
                                dashboardExitedProjection = false
                                activeProjectionMode = cmd.mode
                                activeSessionKeepaliveReplies = 0
                                synchronized(stateLock) {
                                    _tftProjectionStats = _tftProjectionStats.copy(
                                        lastEventSummary = String.format(Locale.US, "0x23 毫秒级开屏应答 (%.0fms · data=%s)", rttMs, hexStr)
                                    )
                                }
                                setTFTProjectionState(NinebotTFTProjectionState.Active(cmd.mode, 0))
                                emitLog(String.format(Locale.US, "✅ TFT 开屏成功（%s，%.0f ms 收到 0x23 加密应答 data=%s）", cmd.mode.shortName, rttMs, hexStr))
                                synchronized(stateLock) { _desiredTFTNaviTheme }?.let { appearance ->
                                    pendingTFTNaviTheme = PendingTFTNaviTheme(appearance, isPostOpenRefresh = true)
                                    emitLog("0x71 开屏成功，已排队补发 TFT 仪表字体颜色（${appearance.displayName}）")
                                }
                            }
                        }
                        NinebotTFTProjectionCommand.Stop -> {
                            tftRetryFuture?.cancel(false); tftRetryFuture = null
                            activeProjectionMode = null
                            activeSessionKeepaliveReplies = 0
                            synchronized(stateLock) {
                                _tftProjectionStats = _tftProjectionStats.copy(
                                    lastEventSummary = String.format(Locale.US, "0x23 优雅退屏应答 (%.0fms)", rttMs)
                                )
                            }
                            setTFTProjectionState(NinebotTFTProjectionState.Idle)
                            emitLog(String.format(Locale.US, "✅ TFT 优雅退屏成功（%.0f ms 收到 0x23 加密应答 data=%s）", rttMs, hexStr))
                        }
                        else -> Unit
                    }
                    scheduleNextPoll()
                } else if (tftProjectionEnabled && !dashboardExitedProjection) {
                    val curState = synchronized(stateLock) { _tftProjectionState }
                    if ((curState is NinebotTFTProjectionState.Starting || curState is NinebotTFTProjectionState.NoAckFallback) &&
                        activeProjectionMode != null
                    ) {
                        tftRetryFuture?.cancel(false); tftRetryFuture = null
                        // Cancel retries (`attempt > 1`) WITHOUT deleting a newer user-requested `attempt == 1` start.
                        pendingProjectionCommands.removeAll { it.command is NinebotTFTProjectionCommand.Start && it.attempt > 1 }
                        val mode = activeProjectionMode ?: tftProjectionDefaultMode
                        activeProjectionMode = mode
                        setTFTProjectionState(NinebotTFTProjectionState.Active(mode, activeSessionKeepaliveReplies))
                        emitLog("✅ 收到延迟到达的 0x23:0x71 开屏应答，TFT 投屏状态已更新为激活")
                        synchronized(stateLock) { _desiredTFTNaviTheme }?.let { appearance ->
                            pendingTFTNaviTheme = PendingTFTNaviTheme(appearance, isPostOpenRefresh = true)
                            emitLog("0x71 延迟开屏应答生效，已排队补发 TFT 仪表字体颜色（${appearance.displayName}）")
                            if (inFlight == null) {
                                scheduleNextPoll()
                            }
                        }
                    }
                }
            }

            0x30 -> {
                emitLog(
                    String.format(
                        Locale.US,
                        "RX TFT 0x71 探活询问：0x%02X -> 3E cmd=0x71 idx=0x30 data=%s (ctr=%d)",
                        resp.sourceBoard, hexStr, resp.counter
                    )
                )
                synchronized(stateLock) {
                    _tftProjectionStats = _tftProjectionStats.copy(
                        keepaliveInquiriesReceived = _tftProjectionStats.keepaliveInquiriesReceived + 1
                    )
                }
                if (tftProjectionEnabled && !dashboardExitedProjection) {
                    enqueueProjectionCommand(NinebotTFTProjectionCommand.KeepaliveReply, front = true, attempt = 1, maxAttempts = 1)
                }
            }

            0xFF -> {
                emitLog(
                    String.format(
                        Locale.US,
                        "RX TFT 0x71 车机退出通知：0x%02X -> 3E cmd=0x71 idx=0xFF data=%s (ctr=%d)",
                        resp.sourceBoard, hexStr, resp.counter
                    )
                )
                synchronized(stateLock) {
                    _tftProjectionStats = _tftProjectionStats.copy(
                        dashboardExitsReceived = _tftProjectionStats.dashboardExitsReceived + 1
                    )
                }
                if (resp.payload.isEmpty() || (resp.payload[0].toInt() and 0xFF) == 0x00) {
                    tftRetryFuture?.cancel(false); tftRetryFuture = null
                    pendingProjectionCommands.removeAll { it.command is NinebotTFTProjectionCommand.Start }
                    // Drop any queued post-open font color refresh belonging to the exited projection session
                    // while preserving an explicit/manual user sync and retaining `_desiredTFTNaviTheme` for the next session.
                    if (pendingTFTNaviTheme?.isPostOpenRefresh == true) {
                        pendingTFTNaviTheme = null
                    }
                    var clearedInFlight = false
                    val curTask = inFlight as? InFlightTask.ProjectionCommand
                    if (curTask != null && curTask.cmd.command is NinebotTFTProjectionCommand.Start) {
                        cancelTimeoutTimer()
                        inFlight = null
                        clearedInFlight = true
                    }
                    dashboardExitedProjection = true
                    tftProjectionSessionEpoch += 1L
                    activeProjectionMode = null
                    activeSessionKeepaliveReplies = 0
                    setTFTProjectionState(NinebotTFTProjectionState.DashboardExited)
                    if (tftProjectionEnabled) {
                        enqueueProjectionCommand(NinebotTFTProjectionCommand.ExitAck, front = true, attempt = 1, maxAttempts = 1)
                    } else if (clearedInFlight) {
                        scheduleNextPoll()
                    }
                    onTFTDashboardExited?.invoke()
                }
            }

            else -> {
                emitLog(
                    String.format(
                        Locale.US,
                        "RX TFT 0x71 通知：0x%02X -> 3E cmd=0x71 idx=0x%02X data=%s (ctr=%d)",
                        resp.sourceBoard, resp.register, hexStr, resp.counter
                    )
                )
            }
        }
    }

    private fun handleProjectionTimeout(expectedCounter: Long) {
        val projTask = inFlight as? InFlightTask.ProjectionCommand ?: return
        val proj = projTask.cmd
        if (proj.counter != expectedCounter) return
        inFlight = null

        when (val cmd = proj.command) {
            is NinebotTFTProjectionCommand.Start -> {
                if (proj.sessionEpoch != tftProjectionSessionEpoch) {
                    // This start was already cancelled/stopped while in-flight; never schedule a retry or overwrite state.
                } else if (proj.attempt < proj.maxAttempts && tftProjectionEnabled && !dashboardExitedProjection) {
                    emitLog(
                        String.format(
                            Locale.US,
                            "⚠️ TFT 0x23:0x71 开屏应答超时（第 %d/%d 次），%.1fs 后重试（期间正常轮询车速/电量）",
                            proj.attempt, proj.maxAttempts, timing.tftRetryDelaySec
                        )
                    )
                    tftRetryFuture?.cancel(false)
                    val nextAttempt = proj.attempt + 1
                    val expectedEpoch = proj.sessionEpoch
                    val delayMs = (timing.tftRetryDelaySec.coerceAtLeast(0.05) * 1000.0).toLong().coerceAtLeast(10L)
                    tftRetryFuture = executor.schedule({
                        if (tftProjectionSessionEpoch == expectedEpoch &&
                            userWantsConnection &&
                            session?.isAuthenticated == true &&
                            tftProjectionEnabled &&
                            !dashboardExitedProjection
                        ) {
                            enqueueProjectionCommand(
                                command = NinebotTFTProjectionCommand.Start(cmd.mode),
                                front = false,
                                attempt = nextAttempt,
                                maxAttempts = proj.maxAttempts
                            )
                        }
                    }, delayMs, TimeUnit.MILLISECONDS)
                } else {
                    val uiMsg = "自动开屏暂无回应（可能未开机或车型不支持），已继续正常投屏"
                    synchronized(stateLock) {
                        _tftProjectionStats = _tftProjectionStats.copy(
                            lastEventSummary = "开屏 ${proj.maxAttempts} 次无应答，已回退纯 UDP"
                        )
                    }
                    setTFTProjectionState(NinebotTFTProjectionState.NoAckFallback(uiMsg))
                    emitLog("⚠️ 0x23:0x71 无应答（可能锁车未开机或固件不支持，已继续纯 UDP 推流）")
                    synchronized(stateLock) { _desiredTFTNaviTheme }?.let { appearance ->
                        pendingTFTNaviTheme = PendingTFTNaviTheme(appearance, isPostOpenRefresh = true)
                    }
                }
            }
            NinebotTFTProjectionCommand.Stop -> {
                activeProjectionMode = null
                activeSessionKeepaliveReplies = 0
                setTFTProjectionState(NinebotTFTProjectionState.Idle)
                emitLog("⚠️ TFT 0x23:0x71 优雅退屏应答超时（仪表可能已退屏）")
            }
            else -> Unit
        }
        scheduleNextPoll()
    }

    private fun hasReadyTFTWrites(now: Double): Boolean {
        val deferred = tftBootGuard.remainingDelay(now) > 0.0
        if (pendingProjectionCommands.any { item ->
                if (item.command is NinebotTFTProjectionCommand.Start) !deferred else true
            }
        ) {
            return true
        }
        return pendingTFTNaviTheme != null && !deferred
    }

    private fun handleObservedPowerState(isOn: Boolean, now: Double) {
        when (tftBootGuard.observeVehiclePowerState(isOn, now)) {
            is NinebotVehicleBootGuard.PowerTransition.Booted -> {
                val wait = tftBootGuard.remainingDelay(now)
                if (wait > 0.01) {
                    emitLog(String.format(Locale.US, "检测到车辆开机，TFT 0x23 写指令静默保护 %.1fs（等待车机完成启动）", wait))
                    if (pendingProjectionCommands.isNotEmpty() || pendingTFTNaviTheme != null) {
                        scheduleTFTBootFlushIfNeeded(now)
                    }
                }
            }
            NinebotVehicleBootGuard.PowerTransition.PoweredOff -> {
                val hadPendingStart = pendingProjectionCommands.any { it.command is NinebotTFTProjectionCommand.Start }
                val hadRetry = tftRetryFuture != null
                if (hadPendingStart || hadRetry) {
                    tftProjectionSessionEpoch += 1L
                    tftRetryFuture?.cancel(false); tftRetryFuture = null
                    pendingProjectionCommands.removeAll { it.command is NinebotTFTProjectionCommand.Start }
                    emitLog("检测到车辆关机/锁车，已取消待下发的 0x23:0x71 开屏指令")
                }
                if (pendingTFTNaviTheme?.isPostOpenRefresh == true) {
                    pendingTFTNaviTheme = null
                }
                if (pendingProjectionCommands.isEmpty() && pendingTFTNaviTheme == null) {
                    tftBootDeferFuture?.cancel(false); tftBootDeferFuture = null
                    tftBootDeferScheduledUntil = Double.NEGATIVE_INFINITY
                }
            }
            NinebotVehicleBootGuard.PowerTransition.InitialPowerOn,
            NinebotVehicleBootGuard.PowerTransition.Unchanged -> Unit
        }
    }

    private fun scheduleTFTBootFlushIfNeeded(now: Double) {
        val remaining = tftBootGuard.remainingDelay(now)
        if (remaining <= 0.0) return
        val targetUntil = tftBootGuard.bootReadyAtUptime
        if (tftBootDeferFuture != null && kotlin.math.abs(tftBootDeferScheduledUntil - targetUntil) <= 0.02) {
            return
        }
        tftBootDeferFuture?.cancel(false)
        tftBootDeferScheduledUntil = targetUntil
        val delayMs = ((remaining + 0.015) * 1000.0).toLong().coerceAtLeast(15L)
        tftBootDeferFuture = executor.schedule({
            tftBootDeferFuture = null
            tftBootDeferScheduledUntil = Double.NEGATIVE_INFINITY
            if (!userWantsConnection || !isCurrentGenerationConnected() || session?.isAuthenticated != true) {
                return@schedule
            }
            if (inFlight == null) {
                nextPollFuture?.cancel(false); nextPollFuture = null
                sendNextPollIfIdle()
            }
        }, delayMs, TimeUnit.MILLISECONDS)
    }

    private fun resetTFTProjectionSession() {
        tftProjectionSessionEpoch += 1L
        tftRetryFuture?.cancel(false); tftRetryFuture = null
        tftBootDeferFuture?.cancel(false); tftBootDeferFuture = null
        tftBootDeferScheduledUntil = Double.NEGATIVE_INFINITY
        pendingProjectionCommands.clear()
        pendingTFTNaviTheme = null
        lastFireAndForgetTxUptime = Double.NEGATIVE_INFINITY
        dashboardExitedProjection = false
        activeProjectionMode = null
        activeSessionKeepaliveReplies = 0
        if (synchronized(stateLock) { _tftProjectionState } != NinebotTFTProjectionState.Idle) {
            setTFTProjectionState(NinebotTFTProjectionState.Idle)
        }
    }

    private fun setTFTProjectionState(newState: NinebotTFTProjectionState) {
        synchronized(stateLock) { _tftProjectionState = newState }
        onTFTProjectionStateChanged?.invoke(newState)
    }

    private fun formatHex(data: ByteArray): String =
        if (data.isEmpty()) "<空>" else data.joinToString(" ") { String.format(Locale.US, "%02X", it.toInt() and 0xFF) }

    private fun isFieldReady(field: NinebotTelemetryField, now: Double): Boolean {
        val spec = activeProfile.spec(field)
        if (!spec.enabled) return false
        val until = perFieldCooldownUntil[field]
        if (until != null && now < until) return false
        return true
    }

    private fun yieldGearPollInterval(now: Double): Double {
        val baseYieldInterval = maxOf(timing.pollIntervalSec, timing.externalControllerYieldPollIntervalSec)
        val inShiftBurst = lastGearChangeUptime > 0.0 && (now - lastGearChangeUptime) < 3.0
        val target = if (everSucceededFields.contains(NinebotTelemetryField.GEAR) &&
            (gearPollingMode == NinebotGearPollingMode.FAST || inShiftBurst)
        ) {
            0.25
        } else {
            0.45
        }
        return maxOf(timing.pollIntervalSec, minOf(baseYieldInterval, target))
    }

    private fun selectNextField(now: Double): NinebotTelemetryField? {
        fun isReady(field: NinebotTelemetryField): Boolean = isFieldReady(field, now)

        if (backgroundStandbyMode) {
            // Scheme A low-power background standby: poll power/lock status registers so auto-cast
            // on vehicle power-on still triggers within ~2s with minimal radio wakeups.
            // If DIS (0x01:0xB2) has not yet succeeded on this scooter, alternate DIS & VCU mainPower
            // so models without 0x01:0xB2 hit VCU immediately instead of waiting for cooldown.
            val step = standbyPollStep
            standbyPollStep += 1
            val standbyOrder = if (everSucceededFields.contains(NinebotTelemetryField.DIS_STATUS)) {
                if (step % 6 == 5) {
                    listOf(
                        NinebotTelemetryField.BATTERY,
                        NinebotTelemetryField.DIS_STATUS,
                        NinebotTelemetryField.MAIN_POWER
                    )
                } else {
                    listOf(
                        NinebotTelemetryField.DIS_STATUS,
                        NinebotTelemetryField.MAIN_POWER,
                        NinebotTelemetryField.BATTERY
                    )
                }
            } else {
                if (step % 2 == 0) {
                    listOf(
                        NinebotTelemetryField.DIS_STATUS,
                        NinebotTelemetryField.MAIN_POWER,
                        NinebotTelemetryField.BATTERY
                    )
                } else {
                    listOf(
                        NinebotTelemetryField.MAIN_POWER,
                        NinebotTelemetryField.DIS_STATUS,
                        NinebotTelemetryField.BATTERY
                    )
                }
            }
            for (candidate in standbyOrder) {
                if (isReady(candidate)) return candidate
            }
            return null
        }

        if (externalControllerYieldMode) {
            fun nextReadyYieldLowFreq(): Pair<Int, NinebotTelemetryField>? {
                for (offset in yieldLowFreqOrder.indices) {
                    val idx = (yieldLowFreqIndex + offset) % yieldLowFreqOrder.size
                    val candidate = yieldLowFreqOrder[idx]
                    if (isReady(candidate)) {
                        return idx to candidate
                    }
                }
                return null
            }

            val baseYieldInterval = maxOf(timing.pollIntervalSec, timing.externalControllerYieldPollIntervalSec)
            val nosInterval = if (!loggedFactoryNosDetected && consecutiveZeroNosReads >= 6) {
                maxOf(5.0, baseYieldInterval * 4.0)
            } else {
                maxOf(baseYieldInterval * 2.0, timing.pollIntervalSec)
            }
            val gearInterval = yieldGearPollInterval(now)
            val lowFreqDue = (lastYieldLowFreqUptime == 0.0 || (now - lastYieldLowFreqUptime) >= baseYieldInterval)

            val readyLowFreq = nextReadyYieldLowFreq()
            if (yieldLastPolledOverlay && lowFreqDue && readyLowFreq != null) {
                yieldLastPolledOverlay = false
                lastYieldLowFreqUptime = now
                yieldLowFreqIndex = (readyLowFreq.first + 1) % yieldLowFreqOrder.size
                pollsSinceLastLowFreq = 0
                return readyLowFreq.second
            }
            val nosDue = nitroPollingEnabled && isReady(NinebotTelemetryField.NOS) && (lastNosPollUptime == 0.0 || now - lastNosPollUptime >= nosInterval)
            val gearDue = gearPollingMode != NinebotGearPollingMode.OFF && isReady(NinebotTelemetryField.GEAR) && (lastGearPollUptime == 0.0 || now - lastGearPollUptime >= gearInterval)
            if (nosDue && gearDue) {
                if (lastGearPollUptime < lastNosPollUptime) {
                    lastGearPollUptime = now
                    yieldLastPolledOverlay = true
                    return NinebotTelemetryField.GEAR
                } else {
                    lastNosPollUptime = now
                    yieldLastPolledOverlay = true
                    return NinebotTelemetryField.NOS
                }
            } else if (nosDue) {
                lastNosPollUptime = now
                yieldLastPolledOverlay = true
                return NinebotTelemetryField.NOS
            } else if (gearDue) {
                lastGearPollUptime = now
                yieldLastPolledOverlay = true
                return NinebotTelemetryField.GEAR
            }
            if (readyLowFreq != null) {
                yieldLastPolledOverlay = false
                lastYieldLowFreqUptime = now
                yieldLowFreqIndex = (readyLowFreq.first + 1) % yieldLowFreqOrder.size
                pollsSinceLastLowFreq = 0
                return readyLowFreq.second
            }
            return null
        }

        if (isReady(NinebotTelemetryField.SPEED) && (lastSpeedSuccessUptime == 0.0 || now - lastSpeedSuccessUptime >= 0.30)) {
            highFreqStep = 1
            pollsSinceLastLowFreq += 1
            return NinebotTelemetryField.SPEED
        }

        // Reserve one low-frequency turn after eight high-frequency reads.
        // Speed recovery stays first, but due NOS or gear reads must not delay this turn.
        if (pollsSinceLastLowFreq >= 8) {
            if (lockedVoltageCandidateIndex == null && voltageProbeIndex > 0 && isReady(NinebotTelemetryField.VOLTAGE)) {
                pollsSinceLastLowFreq = 0
                return NinebotTelemetryField.VOLTAGE
            }
            for (offset in lowFreqOrder.indices) {
                val idx = (lowFreqIndex + offset) % lowFreqOrder.size
                val candidate = lowFreqOrder[idx]
                if (isReady(candidate)) {
                    lowFreqIndex = (idx + 1) % lowFreqOrder.size
                    pollsSinceLastLowFreq = 0
                    return candidate
                }
            }
        }

        if (nitroPollingEnabled && isReady(NinebotTelemetryField.NOS)) {
            val nosInterval = if (!loggedFactoryNosDetected && consecutiveZeroNosReads >= 6) 5.0 else 0.42
            if (lastNosPollUptime == 0.0 || (now - lastNosPollUptime) >= nosInterval) {
                lastNosPollUptime = now
                pollsSinceLastLowFreq += 1
                return NinebotTelemetryField.NOS
            }
        }

        // Demand-driven adaptive gear polling (`DIS 0x01:0x09`):
        // - OFF (default for non-gear themes): 0 BLE reads!
        // - STANDARD: ~0.42s (~2.3 Hz) + 3.0s post-shift burst (0.15s stationary / 0.20s riding);
        // - FAST (gear-FX themes like `gearshift`): 0.15s stationary / 0.20s riding (~3.5–5.5 Hz).
        if (gearPollingMode != NinebotGearPollingMode.OFF &&
            isReady(NinebotTelemetryField.GEAR) &&
            (everSucceededFields.contains(NinebotTelemetryField.GEAR) ||
                everSucceededFields.contains(NinebotTelemetryField.SPEED) ||
                pollsSinceLastLowFreq >= 3)
        ) {
            val inShiftBurst = lastGearChangeUptime > 0.0 && (now - lastGearChangeUptime) < 3.0
            val gearInterval = if (everSucceededFields.contains(NinebotTelemetryField.GEAR) &&
                (gearPollingMode == NinebotGearPollingMode.FAST || inShiftBurst)
            ) {
                if (lastKnownSpeedKmh < 0.5) 0.15 else 0.20
            } else {
                0.42
            }
            if (lastGearPollUptime == 0.0 || (now - lastGearPollUptime) >= gearInterval) {
                lastGearPollUptime = now
                pollsSinceLastLowFreq += 1
                return NinebotTelemetryField.GEAR
            }
        }

        // 2:1 speed:power ratio boosts live speed polling (~6.3 Hz vs ~4.6 Hz) without increasing total BLE radio traffic.
        val highOrder = if (highFreqStep % 3 != 2) {
            listOf(NinebotTelemetryField.SPEED, NinebotTelemetryField.POWER)
        } else {
            listOf(NinebotTelemetryField.POWER, NinebotTelemetryField.SPEED)
        }
        highFreqStep += 1
        pollsSinceLastLowFreq += 1
        for (candidate in highOrder) {
            if (isReady(candidate)) return candidate
        }

        for (offset in lowFreqOrder.indices) {
            val idx = (lowFreqIndex + offset) % lowFreqOrder.size
            val candidate = lowFreqOrder[idx]
            if (isReady(candidate)) {
                lowFreqIndex = (idx + 1) % lowFreqOrder.size
                pollsSinceLastLowFreq = 0
                return candidate
            }
        }
        return null
    }

    private fun handleAuthTimeout() {
        if (handshakePhase != HandshakePhase.AWAITING_SHORT_HANDSHAKE &&
            handshakePhase != HandshakePhase.AWAITING_PRE_COMM &&
            handshakePhase != HandshakePhase.AWAITING_AUTH
        ) return
        val timedOutPhase = handshakePhase
        if (timedOutPhase == HandshakePhase.AWAITING_SHORT_HANDSHAKE) {
            handshakePhase = HandshakePhase.IDLE
            consecutiveShortHandshakeTimeouts += 1
            if (beginSameLinkV2Fallback(V2Fallback.AFTER_SHORT_TIMEOUT, "0x60/0x05 握手无应答，尝试 0x5B/0x5D 兼容握手", "")) {
                return
            }
            emitLog("0x60/0x05 握手应答超时，准备断连重连")
            forceReconnect("认证超时")
            return
        }
        val stage = if (timedOutPhase == HandshakePhase.AWAITING_PRE_COMM) "0x5B 预通信" else "0x5D 认证"
        handshakePhase = HandshakePhase.IDLE

        // Some dashboards only answer V2 on a link that has not seen a short-frame probe.
        val creds = activeCredentials
        if (timedOutPhase == HandshakePhase.AWAITING_PRE_COMM && v2Fallback == V2Fallback.AFTER_SHORT_REJECTION &&
            activeCredentialSource == NinebotBLECredentialSource.MANUAL_OFFLINE && creds != null &&
            creds.issuedAtEpochSec == null && creds.validityDurationRaw == null && creds.refreshWindowMinutes == null
        ) {
            v2Fallback = V2Fallback.RETRY_ON_NEXT_LINK
            emitLog("短帧未通过且同链 0x5B 无应答，下一条连接将直接重试 V2")
        }

        if (timedOutPhase == HandshakePhase.AWAITING_AUTH && (credentialCandidates.size > 1 || shortHandshakeExplicitlyRejected)) {
            consecutiveAuthTimeouts += 1
            if (activeCandidateIndex + 1 < credentialCandidates.size) {
                if (tryAdvanceCredentialCandidate("验证无应答", "")) {
                    return
                }
            } else if (consecutiveAuthTimeouts >= 2) {
                userWantsConnection = false
                clearConnectionRequestIfCurrentGeneration()
                cancelTimers()
                val msg = keyInvalidMessageForExhaustedCandidates()
                setActiveCredentialSource(null)
                setActiveProtocolKind(null)
                setState(NinebotBLEConnectionState.KeyInvalid(msg))
                emitLog("V2 0x5D 认证连续无应答（第 $consecutiveAuthTimeouts 次），所有候选密钥均未通过验证，已停止自动重连")
                transport.disconnect()
                return
            }
        }

        emitLog(String.format(Locale.US, "V2 %s应答超时（%.1fs），准备断连重连", stage, timing.authTimeoutSec))
        forceReconnect("认证超时")
    }

    private fun handleRequestTimeout(expectedCounter: Long) {
        val currentTask = inFlight as? InFlightTask.TelemetryRead ?: return
        val current = currentTask.req
        if (current.counter != expectedCounter) return
        inFlight = null
        synchronized(stateLock) { _failedReads += 1 }

        if (current.field == NinebotTelemetryField.VOLTAGE && lockedVoltageCandidateIndex == null) {
            val candidates = activeProfile.voltageProbeCandidates
            if (voltageProbeIndex + 1 < candidates.size) {
                advanceVoltageProbeCandidate("无应答")
                scheduleNextPoll()
                return
            }
        }

        consecutiveTimeouts += 1

        val fieldFails = (perFieldFailCounts[current.field] ?: 0) + 1
        perFieldFailCounts[current.field] = fieldFails

        var degradedSnap: VehicleBLETelemetry? = null
        if (current.field == NinebotTelemetryField.SPEED && everSucceededFields.contains(NinebotTelemetryField.SPEED)) {
            if (fieldFails == 2) {
                emitLog("实时车速寄存器偶发超时，保持高优先重试（不降级冷却）")
            }
        } else if (current.field == NinebotTelemetryField.TIRE_PRESSURE) {
            val retrySec = maxOf(timing.pollIntervalSec, timing.tirePressureRetryCooldownSec)
            val cooldown: Double
            val shouldClear: Boolean
            if (hasEverReceivedTireSamples) {
                if (fieldFails == 1) {
                    cooldown = retrySec
                    shouldClear = false
                } else {
                    val expPower = min(fieldFails - 2, 2).toDouble()
                    cooldown = min(60.0, timing.registerCooldownSec * 2.0.pow(expPower))
                    shouldClear = fieldFails >= 3
                }
            } else {
                cooldown = when (fieldFails) {
                    1 -> timing.registerCooldownSec
                    2 -> maxOf(60.0, timing.registerCooldownSec)
                    else -> min(timing.maxRegisterCooldownSec, 300.0)
                }
                shouldClear = true
            }
            perFieldCooldownUntil[NinebotTelemetryField.TIRE_PRESSURE] = uptimeSec() + cooldown
            if (shouldClear) {
                degradedSnap = synchronized(stateLock) {
                    _telemetry = _telemetry.clearField(NinebotTelemetryField.TIRE_PRESSURE)
                    _telemetry
                }
                emitLog(
                    String.format(
                        Locale.US,
                        "寄存器 %s (0x%02X:0x%02X) 连续超时，已降级为 -- 并冷却 %ds",
                        current.field.displayName, current.spec.board, current.spec.register, cooldown.toInt()
                    )
                )
            } else {
                emitLog("原厂胎压偶发超时（第 $fieldFails 次），保留当前读数并在 ${cooldown.toInt()}s 后重试")
            }
        } else if (fieldFails >= 2) {
            val expPower = min(fieldFails - 2, 5).toDouble()
            val cooldown = min(timing.maxRegisterCooldownSec, timing.registerCooldownSec * 2.0.pow(expPower))
            perFieldCooldownUntil[current.field] = uptimeSec() + cooldown
            if (current.field == NinebotTelemetryField.VOLTAGE) {
                voltageProbeIndex = 0
                lockedVoltageCandidateIndex = null
            }
            degradedSnap = synchronized(stateLock) {
                _telemetry = _telemetry.clearField(current.field)
                _telemetry
            }
            emitLog(
                String.format(
                    Locale.US,
                    "寄存器 %s (0x%02X:0x%02X) 连续超时，已降级为 -- 并冷却 %ds",
                    current.field.displayName, current.spec.board, current.spec.register, cooldown.toInt()
                )
            )
        }
        degradedSnap?.let { onTelemetryUpdated?.invoke(it) }

        if (consecutiveTimeouts >= timing.maxConsecutiveTimeouts) {
            forceReconnect("连续超时，请关闭官方「九号出行」后台")
        } else if (backgroundStandbyMode &&
            current.field == NinebotTelemetryField.DIS_STATUS &&
            !everSucceededFields.contains(NinebotTelemetryField.DIS_STATUS)
        ) {
            // Model may not expose DIS 0x01:0xB2: immediately try VCU 0x09:0x03 instead of sleeping a full standby cycle.
            scheduleNextPoll(delayOverrideSec = min(0.05, timing.pollIntervalSec))
        } else {
            scheduleNextPoll()
        }
    }

    private fun advanceVoltageProbeCandidate(reason: String) {
        val candidates = activeProfile.voltageProbeCandidates
        if (candidates.isEmpty()) return
        lockedVoltageCandidateIndex = null
        val nextIdx = voltageProbeIndex + 1
        if (nextIdx < candidates.size) {
            val prevLabel = candidates[min(voltageProbeIndex, candidates.size - 1)].label
            voltageProbeIndex = nextIdx
            emitLog("电压探测：$prevLabel $reason，尝试候选 ${candidates[nextIdx].label}")
        } else {
            voltageProbeIndex = 0
            perFieldCooldownUntil[NinebotTelemetryField.VOLTAGE] = uptimeSec() + timing.registerCooldownSec
            val cleared = synchronized(stateLock) {
                _telemetry = _telemetry.clearField(NinebotTelemetryField.VOLTAGE)
                _telemetry
            }
            onTelemetryUpdated?.invoke(cleared)
            emitLog("电池电压候选寄存器均未命中，冷却 ${timing.registerCooldownSec.toInt()}s 后重试")
        }
    }

    private fun tryAdvanceCredentialCandidate(reason: String, diagSuffix: String): Boolean {
        if (activeCandidateIndex + 1 >= credentialCandidates.size) return false
        val failedSource = credentialCandidates[activeCandidateIndex].source
        var nextIndex = activeCandidateIndex + 1
        while (nextIndex < credentialCandidates.size) {
            val nextCandidate = credentialCandidates[nextIndex]
            try {
                session = sessionFactory(nextCandidate.credentials)
                activeCandidateIndex = nextIndex
                activeCredentials = nextCandidate.credentials
                setActiveCredentialSource(nextCandidate.source)
                setActiveProtocolKind(nextCandidate.credentials.protocolKind)
                consecutivePreCommMACErrors = 0
                consecutiveAuthMACErrors = 0
                consecutiveAuthTimeouts = 0
                v2Fallback = null
                shortHandshakeExplicitlyRejected = false
                shortHandshakeKeyExpired = false
                consecutiveShortHandshakeTimeouts = 0
                consecutiveMACErrors = 0
                consecutiveTimeouts = 0
                reconnectAttempt = 0
                emitLog("${failedSource.displayName}未通过车辆验证（$reason）$diagSuffix，自动切换尝试下一顺位：${nextCandidate.source.displayName}（SN=${nextCandidate.credentials.normalizedSN} · 密钥=${nextCandidate.credentials.maskedBLEKey}）")
                forceReconnect(
                    reason = "切换尝试${nextCandidate.source.displayName}",
                    overrideDelaySec = min(0.35, timing.reconnectBaseDelaySec)
                )
                return true
            } catch (e: Exception) {
                emitLog("切换候选${nextCandidate.source.displayName}失败：${e.message}")
                nextIndex += 1
            }
        }
        return false
    }

    private fun keyInvalidMessageForExhaustedCandidates(): String = when {
        credentialCandidates.size > 1 -> "离线凭证与本机配对密钥均与车辆不匹配，请重新配对或核对离线凭证"
        activeCredentialSource == NinebotBLECredentialSource.ONE_CLICK_PAIRED -> "本机配对密钥与车辆不匹配，请重新配对或左滑删除"
        shortHandshakeKeyExpired -> "离线蓝牙凭证已过期或与车辆不匹配，请核对后重新导入"
        else -> "离线蓝牙凭证与车辆不匹配，请核对后重新导入"
    }

    private fun forceReconnect(reason: String, overrideDelaySec: Double? = null) {
        cancelTimers()
        framer.reset()
        session?.reset()
        inFlight = null
        handshakePhase = HandshakePhase.IDLE
        resetTFTProjectionSession()
        isReconnectingDisconnect = true
        lastSpeedSuccessUptime = 0.0
        speedWindowStart = 0.0
        speedWindowCount = 0
        yieldLastPolledOverlay = false
        lastYieldLowFreqUptime = 0.0
        hasEverReceivedTireSamples = false
        consecutiveEmptyTireReads = 0
        perFieldCooldownUntil.remove(NinebotTelemetryField.TIRE_PRESSURE)
        perFieldFailCounts[NinebotTelemetryField.TIRE_PRESSURE] = 0
        lastGearPollUptime = 0.0
        lastGearChangeUptime = 0.0
        lastKnownSpeedKmh = 0.0
        lastLoggedGearRaw = null
        val cleared = synchronized(stateLock) {
            _telemetry = _telemetry.clearLiveReadings()
            _measuredSpeedHz = 0.0
            _telemetry
        }
        onTelemetryUpdated?.invoke(cleared)
        transport.disconnect()
        if (!userWantsConnection) {
            isReconnectingDisconnect = false
            return
        }
        scheduleReconnect(reason, overrideDelaySec)
    }

    private fun scheduleReconnect(reason: String, overrideDelaySec: Double? = null) {
        reconnectFuture?.cancel(false)
        reconnectAttempt += 1
        val delay = overrideDelaySec ?: min(
            timing.reconnectMaxDelaySec,
            timing.reconnectBaseDelaySec * 2.0.pow(min(reconnectAttempt - 1, 4).toDouble())
        )
        setState(NinebotBLEConnectionState.Reconnecting(reconnectAttempt, reason))
        emitLog(String.format(Locale.US, "BLE 断开（%s），%.1fs 后自动重连（将重置 counter 并重新握手）", reason, delay))

        val delayMs = (delay * 1000.0).toLong().coerceAtLeast(10L)
        reconnectFuture = executor.schedule({
            val creds = activeCredentials
            if (!userWantsConnection || creds == null) return@schedule
            isReconnectingDisconnect = false
            setState(NinebotBLEConnectionState.Connecting)
            transport.connect(creds.preferredDeviceAddress, creds.normalizedSN)
        }, delayMs, TimeUnit.MILLISECONDS)
    }

    private fun scheduleTimeout(seconds: Double, block: () -> Unit) {
        timeoutFuture?.cancel(false)
        val ms = (seconds * 1000.0).toLong().coerceAtLeast(1L)
        timeoutFuture = executor.schedule(block, ms, TimeUnit.MILLISECONDS)
    }

    private fun cancelTimeoutTimer() {
        timeoutFuture?.cancel(false)
        timeoutFuture = null
    }

    private fun cancelTimers() {
        timeoutFuture?.cancel(false); timeoutFuture = null
        nextPollFuture?.cancel(false); nextPollFuture = null
        reconnectFuture?.cancel(false); reconnectFuture = null
        tftRetryFuture?.cancel(false); tftRetryFuture = null
        tftBootDeferFuture?.cancel(false); tftBootDeferFuture = null
        tftBootDeferScheduledUntil = Double.NEGATIVE_INFINITY
    }

    private fun setState(newState: NinebotBLEConnectionState) {
        synchronized(stateLock) { _state = newState }
        onStateChanged?.invoke(newState)
    }

    private fun setActiveCredentialSource(newSource: NinebotBLECredentialSource?) {
        val changed = synchronized(stateLock) {
            if (_activeCredentialSource == newSource) false
            else {
                _activeCredentialSource = newSource
                true
            }
        }
        if (changed) {
            onActiveCredentialSourceChanged?.invoke(newSource)
        }
    }

    private fun setActiveProtocolKind(newKind: NinebotBLEProtocolKind?) {
        synchronized(stateLock) {
            _activeProtocolKind = newKind
        }
    }

    private fun emitLog(msg: String) {
        onLog?.invoke(msg)
    }

    private fun uptimeSec(): Double = clockSec()
}
