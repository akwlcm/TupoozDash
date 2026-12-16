// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Demand-driven read-only polling policy for Ninebot factory gear (`DIS 0x01:0x09`).
/// Defaults to `.off` so non-gear themes spend zero BLE airtime and trigger zero timeouts on older models.
public enum NinebotGearPollingMode: String, Equatable, Sendable {
    /// Theme does not read gear (or an external controller already supplies live gear) -> 0 BLE reads.
    case off
    /// Standard responsive polling (~0.42s + 3.0s post-shift burst 0.15s/0.20s) for general gear themes & BLE diagnostics.
    case standard
    /// Dedicated gear-FX dynamic themes (e.g. `gearshift`): ~0.20s riding / ~0.15s stationary while keeping speed priority intact.
    case fast
}

public enum NinebotBLEConnectionState: Equatable, Sendable {
    case disconnected
    case connecting
    case authenticating
    case connected(sn: String, pn: String)
    case reconnecting(attempt: Int, reason: String)
    case keyInvalid(message: String)
    case error(message: String)

    public var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }

    public var statusText: String {
        switch self {
        case .disconnected: return "未连接"
        case .connecting: return "正在连接蓝牙…"
        case .authenticating: return "正在验证车辆连接…"
        case .connected(let sn, _): return "已连接（\(sn)）"
        case .reconnecting(let attempt, let reason): return "重连中（第 \(attempt) 次：\(reason)）"
        case .keyInvalid(let message): return message
        case .error(let message): return message
        }
    }
}

/// Serial (max 1 in-flight request) Ninebot BLE telemetry client with strictly read-only V2 telemetry
/// (`0x5B PRE_COMM -> 0x5D AUTH -> cmd = 0x01`) and an opt-in, strictly whitelisted TFT projection channel (`dst = 0x23, cmd = 0x71`).
///
/// Guarantees:
/// - Default mode (TFT projection trigger OFF) ONLY transmits `0x5B` / `0x5D` auth frames and `cmd = 0x01` reads.
/// - NEVER implements or transmits `SET_PWD (0x5C)` or any vehicle-control / parameter-write command.
/// - Opt-in TFT projection mode ONLY transmits closed-whitelist `0x23:0x71` screen frames (`00/30/FF`),
///   never touching DIS/BLE/VCU control registers.
/// - Enforces at most 1 in-flight request at all times so V2 rolling session serials never reorder.
/// - High-frequency polling (speed + power) interleaved with low-frequency registers.
/// - Single register timeout/failure degrades only that field to `nil` (`--`) with cooldown.
/// - Consecutive global timeouts or MAC errors trigger clean disconnect + counter reset + reconnect.
/// - Unpaired vehicle (`0x5B idx=0`) or rejected key (`0x5D idx!=1`) immediately halts auto-reconnect.
public final class NinebotBLETelemetryClient {
    public struct TimingConfig: Sendable {
        public var authTimeoutSec: TimeInterval
        public var requestTimeoutSec: TimeInterval
        public var pollIntervalSec: TimeInterval
        public var backgroundStandbyPollIntervalSec: TimeInterval
        public var externalControllerYieldPollIntervalSec: TimeInterval
        public var tirePressureRefreshIntervalSec: TimeInterval
        public var tirePressureRetryCooldownSec: TimeInterval
        public var registerCooldownSec: TimeInterval
        public var maxRegisterCooldownSec: TimeInterval
        public var maxConsecutiveTimeouts: Int
        public var maxConsecutiveMACErrors: Int
        public var reconnectBaseDelaySec: TimeInterval
        public var reconnectMaxDelaySec: TimeInterval
        public var tftCommandTimeoutSec: TimeInterval
        public var tftRetryDelaySec: TimeInterval
        public var tftMaxStartAttempts: Int
        public var tftBootSettleDelaySec: TimeInterval

        public static let standard = TimingConfig(
            authTimeoutSec: 2.5,
            requestTimeoutSec: 0.45,
            pollIntervalSec: 0.040,
            backgroundStandbyPollIntervalSec: 2.0,
            externalControllerYieldPollIntervalSec: 1.2,
            tirePressureRefreshIntervalSec: 30.0,
            tirePressureRetryCooldownSec: 8.0,
            registerCooldownSec: 15.0,
            maxRegisterCooldownSec: 300.0,
            maxConsecutiveTimeouts: 4,
            maxConsecutiveMACErrors: 2,
            reconnectBaseDelaySec: 2.0,
            reconnectMaxDelaySec: 15.0,
            tftCommandTimeoutSec: 1.5,
            tftRetryDelaySec: 1.5,
            tftMaxStartAttempts: 3,
            tftBootSettleDelaySec: NinebotVehicleBootGuard.defaultSettleDelaySec
        )

        public init(
            authTimeoutSec: TimeInterval = 2.5,
            requestTimeoutSec: TimeInterval = 0.45,
            pollIntervalSec: TimeInterval = 0.040,
            backgroundStandbyPollIntervalSec: TimeInterval = 2.0,
            externalControllerYieldPollIntervalSec: TimeInterval = 1.2,
            tirePressureRefreshIntervalSec: TimeInterval = 30.0,
            tirePressureRetryCooldownSec: TimeInterval = 8.0,
            registerCooldownSec: TimeInterval = 15.0,
            maxRegisterCooldownSec: TimeInterval = 300.0,
            maxConsecutiveTimeouts: Int = 4,
            maxConsecutiveMACErrors: Int = 2,
            reconnectBaseDelaySec: TimeInterval = 2.0,
            reconnectMaxDelaySec: TimeInterval = 15.0,
            tftCommandTimeoutSec: TimeInterval = 1.5,
            tftRetryDelaySec: TimeInterval = 1.5,
            tftMaxStartAttempts: Int = 3,
            tftBootSettleDelaySec: TimeInterval = NinebotVehicleBootGuard.defaultSettleDelaySec
        ) {
            self.authTimeoutSec = authTimeoutSec
            self.requestTimeoutSec = requestTimeoutSec
            self.pollIntervalSec = pollIntervalSec
            self.backgroundStandbyPollIntervalSec = max(pollIntervalSec, backgroundStandbyPollIntervalSec)
            self.externalControllerYieldPollIntervalSec = max(pollIntervalSec, externalControllerYieldPollIntervalSec)
            self.tirePressureRefreshIntervalSec = max(pollIntervalSec, tirePressureRefreshIntervalSec)
            self.tirePressureRetryCooldownSec = max(pollIntervalSec, tirePressureRetryCooldownSec)
            self.registerCooldownSec = registerCooldownSec
            self.maxRegisterCooldownSec = max(registerCooldownSec, maxRegisterCooldownSec)
            self.maxConsecutiveTimeouts = maxConsecutiveTimeouts
            self.maxConsecutiveMACErrors = maxConsecutiveMACErrors
            self.reconnectBaseDelaySec = reconnectBaseDelaySec
            self.reconnectMaxDelaySec = reconnectMaxDelaySec
            self.tftCommandTimeoutSec = max(0.05, tftCommandTimeoutSec)
            self.tftRetryDelaySec = max(0.05, tftRetryDelaySec)
            self.tftMaxStartAttempts = max(1, tftMaxStartAttempts)
            self.tftBootSettleDelaySec = max(0, tftBootSettleDelaySec)
        }
    }

    private struct InFlightRequest {
        let field: NinebotTelemetryField
        let spec: NinebotRegisterSpec
        let counter: UInt32
        let sentAt: TimeInterval
        let voltageScale: Double
        let voltageLabel: String?
        let voltageCandidateIndex: Int?
    }

    private struct InFlightProjectionCommand {
        let command: NinebotTFTProjectionCommand
        let tftBoard: UInt8
        let counter: UInt32
        let attempt: Int
        let maxAttempts: Int
        let sentAt: TimeInterval
        let sessionEpoch: UInt64
    }

    private enum InFlightTask {
        case telemetryRead(InFlightRequest)
        case projectionCommand(InFlightProjectionCommand)
    }

    private enum V2Fallback {
        case afterShortRejection
        case afterShortTimeout
        case retryOnNextLink
        case onFreshLink
    }

    private enum HandshakePhase {
        case idle
        case awaitingShortHandshake
        case awaitingPreComm
        case awaitingAuth
        case authenticated
    }

    private struct PendingProjectionCommand {
        let command: NinebotTFTProjectionCommand
        let attempt: Int
        let maxAttempts: Int
        let sessionEpoch: UInt64
    }

    private struct PendingTFTNaviTheme {
        let appearance: NinebotTFTNaviThemeAppearance
        let isPostOpenRefresh: Bool
    }

    private let transport: BLETransport
    private let sessionFactory: (NinebotBLECredentials) throws -> NinebotReadOnlySessionProtocol
    private let timing: TimingConfig
    private let queue = DispatchQueue(label: "NinebotDash.ble.client", qos: .userInitiated)
    private let stateLock = NSLock()

    private let framer = NinebotFrameAccumulator()
    private var session: NinebotReadOnlySessionProtocol?
    private var credentialCandidates: [NinebotBLECredentialCandidate] = []
    private var activeCandidateIndex: Int = 0
    private var activeCredentials: NinebotBLECredentials?
    private var activeProfile: NinebotVehicleProfile = .defaultTwoWheeler

    private var userWantsConnection = false
    private var handshakePhase: HandshakePhase = .idle
    private var isReconnectingDisconnect = false
    private var inFlight: InFlightTask?
    private var timeoutWorkItem: DispatchWorkItem?
    private var nextPollWorkItem: DispatchWorkItem?
    private var reconnectWorkItem: DispatchWorkItem?
    private var tftRetryWorkItem: DispatchWorkItem?
    private var tftBootDeferWorkItem: DispatchWorkItem?
    private var tftBootDeferScheduledUntil: TimeInterval = -.infinity
    private var tftBootGuard: NinebotVehicleBootGuard

    // Opt-in experimental BLE TFT projection trigger (`0x23:0x71`) state (default OFF -> 100% read-only)
    private var tftProjectionEnabled = false
    private var tftProjectionDefaultMode: NinebotTFTProjectionMode = .simpleNavi
    private var activeProjectionMode: NinebotTFTProjectionMode?
    private var tftProjectionSessionEpoch: UInt64 = 0
    private var activeSessionKeepaliveReplies = 0
    private var dashboardExitedProjection = false
    private var pendingProjectionCommands: [PendingProjectionCommand] = []

    // Opt-in whitelisted 5-inch / 7-inch TFT overlay font color (`0x23:0x06 idx=0xF7`, `writeNR`, default OFF -> 100% read-only)
    // `_desiredTFTNaviTheme`, `_naviThemeEpoch`, `_connectionGeneration`, and `_isConnectionRequested` are synchronized
    // under `stateLock` so synchronous revocation (`configureTFTNaviTheme(nil)` / `disconnect()`) immediately blocks
    // any concurrent in-flight auth completion from emitting stale writes.
    private var _desiredTFTNaviTheme: NinebotTFTNaviThemeAppearance?
    private var _naviThemeEpoch: UInt64 = 0
    private var _connectionGeneration: UInt64 = 0
    private var _isConnectionRequested = false
    private var activeConnectionGeneration: UInt64 = 0
    private var pendingTFTNaviTheme: PendingTFTNaviTheme?
    private var lastFireAndForgetTxUptime: TimeInterval = -.infinity

    private var consecutiveTimeouts = 0
    private var consecutiveMACErrors = 0
    private var consecutivePreCommMACErrors = 0
    private var consecutiveAuthMACErrors = 0
    private var consecutiveAuthTimeouts = 0
    private var v2Fallback: V2Fallback?
    private var shortHandshakeExplicitlyRejected = false
    private var shortHandshakeKeyExpired = false
    private var consecutiveShortHandshakeTimeouts = 0
    private var reconnectAttempt = 0
    private var highFreqStep = 0
    private var lowFreqIndex = 0
    private var yieldLowFreqIndex = 0
    private var yieldLastPolledOverlay = false
    private var lastYieldLowFreqUptime: TimeInterval = 0
    private var pollsSinceLastLowFreq = 0
    private var externalControllerYieldMode = false
    private var backgroundStandbyMode = false
    private var standbyPollStep = 0
    private var hasEverReceivedTireSamples = false
    private var consecutiveEmptyTireReads = 0
    private var nitroPollingEnabled = false
    private var lastNosPollUptime: TimeInterval = 0
    private var consecutiveZeroNosReads: Int = 0
    private var loggedFactoryNosDetected = false
    private var lastGearPollUptime: TimeInterval = 0
    private var lastGearChangeUptime: TimeInterval = 0
    private var lastKnownSpeedKmh: Double = 0
    private var gearPollingMode: NinebotGearPollingMode = .off
    private var lastLoggedGearRaw: Int?

    /// Pure cross-platform policy resolving the required Ninebot `DIS 0x01:0x09` polling mode from
    /// active theme capabilities and BLE advanced diagnostic visibility.
    /// Vehicle gear is strictly sourced from Ninebot BLE (never overridden by external controllers).
    public static func resolveGearPollingMode(
        themeCapabilities: ThemeCapabilities,
        diagnosticProbeActive: Bool
    ) -> NinebotGearPollingMode {
        if diagnosticProbeActive {
            return (themeCapabilities.usesGear && themeCapabilities.requiresNinebotBLE)
                ? .fast
                : .standard
        }
        guard themeCapabilities.usesGear else {
            return .off
        }
        return themeCapabilities.requiresNinebotBLE ? .fast : .standard
    }

    /// Configures demand-driven read-only polling of factory gear (`DIS 0x01:0x09`).
    /// When `.off` (default), `.gear` consumes zero BLE airtime and clears cached gear telemetry
    /// while preserving unsupported-scooter cooldowns across theme switches.
    public func setGearPollingMode(_ mode: NinebotGearPollingMode) {
        queue.async { [weak self] in
            guard let self, self.gearPollingMode != mode else { return }
            let previousMode = self.gearPollingMode
            self.gearPollingMode = mode
            if mode == .off {
                self.lastGearPollUptime = 0
                self.lastGearChangeUptime = 0
                self.lastLoggedGearRaw = nil
                let updated = self.stateLock.withLock { () -> VehicleBLETelemetry in
                    self._telemetry.clearField(.gear)
                    return self._telemetry
                }
                self.onTelemetryUpdated?(updated)
            } else if previousMode == .off {
                self.lastGearPollUptime = 0
                self.lastGearChangeUptime = 0
                if self.externalControllerYieldMode && !self.backgroundStandbyMode && self.userWantsConnection && self.session?.isAuthenticated == true && self.inFlight == nil {
                    self.scheduleNextPollOnQueue(delayOverride: self.timing.pollIntervalSec)
                }
            }
        }
    }

    /// Enables or disables read-only polling of factory NOS (`DIS 0x01:0x5E`).
    /// When disabled, `.nos` consumes zero BLE radio airtime.
    public func setNitroPollingEnabled(_ enabled: Bool) {
        queue.async { [weak self] in
            guard let self, self.nitroPollingEnabled != enabled else { return }
            self.nitroPollingEnabled = enabled
            self.lastNosPollUptime = 0
            self.consecutiveZeroNosReads = 0
            if !enabled {
                self.loggedFactoryNosDetected = false
                let updated = self.stateLock.withLock { () -> VehicleBLETelemetry in
                    self._telemetry.clearField(.nos)
                    return self._telemetry
                }
                self.onTelemetryUpdated?(updated)
            }
        }
    }

    /// When an external motor controller actively owns real-time speed & power, throttle Ninebot
    /// BLE polling to low-frequency background keepalive (~1.2s, skipping speed/power reads) so
    /// 2.4 GHz BLE airtime is freed for the external controller while preserving TFT auto-open,
    /// lock/power state, BMS SOC, and range.
    public func setExternalControllerYieldMode(_ enabled: Bool) {
        queue.async { [weak self] in
            guard let self, self.externalControllerYieldMode != enabled else { return }
            self.externalControllerYieldMode = enabled
            if enabled {
                self.yieldLastPolledOverlay = false
                self.lastYieldLowFreqUptime = 0
                self.emitLog("外接控制器已接管车速与功率，九号蓝牙自动降频保活（保留自动开屏、锁车状态、原厂胎压、原厂档位与原车电量/续航）")
            } else {
                self.emitLog("外接控制器已离线或关闭车速接管，九号蓝牙恢复高频遥测轮询")
                if !self.backgroundStandbyMode && self.userWantsConnection && self.session?.isAuthenticated == true && self.inFlight == nil {
                    self.nextPollWorkItem?.cancel()
                    self.nextPollWorkItem = nil
                    self.sendNextPollIfIdleOnQueue()
                }
            }
        }
    }

    /// Low-power background standby mode (Scheme A): when the app is backgrounded without active
    /// streaming or HTTP preview clients, keep the BLE link alive for vehicle power-on auto-cast
    /// detection while throttling polling from 25 Hz to 0.5 Hz (~2.0s) on power/lock registers only.
    public func setBackgroundStandbyMode(_ enabled: Bool) {
        queue.async { [weak self] in
            guard let self, self.backgroundStandbyMode != enabled else { return }
            self.backgroundStandbyMode = enabled
            let isAuthed = self.userWantsConnection && self.isCurrentGenerationConnectedOnQueue() && self.session?.isAuthenticated == true
            if enabled {
                if isAuthed {
                    self.emitLog("未推流退入后台，九号蓝牙已切换低功耗待机（2.0s 仅监测车辆开关机，保留上电自动投屏）")
                    if self.inFlight == nil && self.pendingProjectionCommands.isEmpty && self.pendingTFTNaviTheme == nil {
                        self.scheduleNextPollOnQueue()
                    }
                }
            } else {
                // Clear stale TPMS cooldown/fail state left over from power-off standby so auto-cast wake probes immediately.
                self.perFieldCooldownUntil.removeValue(forKey: .tirePressure)
                self.perFieldFailCounts[.tirePressure] = 0
                self.consecutiveEmptyTireReads = 0
                self.yieldLastPolledOverlay = false
                self.lastYieldLowFreqUptime = 0
                if isAuthed {
                    self.emitLog("回到前台或开始推流，九号蓝牙已恢复正常遥测轮询")
                    if self.inFlight == nil {
                        self.nextPollWorkItem?.cancel()
                        self.nextPollWorkItem = nil
                        self.sendNextPollIfIdleOnQueue()
                    }
                }
            }
        }
    }

    private var perFieldFailCounts: [NinebotTelemetryField: Int] = [:]
    private var perFieldCooldownUntil: [NinebotTelemetryField: TimeInterval] = [:]
    private var everSucceededFields: Set<NinebotTelemetryField> = []
    private var voltageProbeIndex: Int = 0
    private var lockedVoltageCandidateIndex: Int?
    private var lastSpeedSuccessUptime: TimeInterval = 0
    private var speedWindowStart: TimeInterval = 0
    private var speedWindowCount: Int = 0

    private let lowFreqOrder: [NinebotTelemetryField] = [
        .battery, .voltage, .disStatus, .remainingRange, .estimatedRange,
        .tripDistance, .tripDuration, .tirePressure, .tripMaxSpeed, .tripAvgSpeed, .mainPower
    ]

    /// Focused low-frequency rotation while an external controller owns live speed/power/trip metrics:
    /// skips controller-owned trip statistics so lock state, battery/voltage, factory TPMS, and range stay fresh.
    private let yieldLowFreqOrder: [NinebotTelemetryField] = [
        .disStatus, .battery, .voltage, .tirePressure, .remainingRange, .estimatedRange, .mainPower
    ]

    private var _state: NinebotBLEConnectionState = .disconnected
    private var _activeCredentialSource: NinebotBLECredentialSource?
    private var _activeProtocolKind: NinebotBLEProtocolKind?
    private var _telemetry = VehicleBLETelemetry()
    private var _tftProjectionState: NinebotTFTProjectionState = .idle
    private var _tftProjectionStats = NinebotTFTProjectionStats()
    private var _tftNaviThemeStats = NinebotTFTNaviThemeStats()
    private var _successfulReads: UInt64 = 0
    private var _failedReads: UInt64 = 0
    private var _measuredSpeedHz: Double = 0

    public var onStateChanged: ((NinebotBLEConnectionState) -> Void)?
    public var onActiveCredentialSourceChanged: ((NinebotBLECredentialSource?) -> Void)?
    public var onCredentialProtocolResolved: ((NinebotBLECredentialSource, NinebotBLEProtocolKind) -> Void)?
    public var onTelemetryUpdated: ((VehicleBLETelemetry) -> Void)?
    public var onTFTProjectionStateChanged: ((NinebotTFTProjectionState) -> Void)?
    public var onTFTDashboardExited: (() -> Void)?
    public var onLog: ((String) -> Void)?

    public var state: NinebotBLEConnectionState {
        stateLock.withLock { _state }
    }

    public var activeCredentialSource: NinebotBLECredentialSource? {
        stateLock.withLock { _activeCredentialSource }
    }

    public var activeProtocolKind: NinebotBLEProtocolKind? {
        stateLock.withLock { _activeProtocolKind }
    }

    public var telemetry: VehicleBLETelemetry {
        stateLock.withLock { _telemetry }
    }

    public var tftProjectionState: NinebotTFTProjectionState {
        stateLock.withLock { _tftProjectionState }
    }

    public var tftProjectionStats: NinebotTFTProjectionStats {
        stateLock.withLock { _tftProjectionStats }
    }

    public var tftNaviThemeStats: NinebotTFTNaviThemeStats {
        stateLock.withLock { _tftNaviThemeStats }
    }

    public var isConnectionRequested: Bool {
        stateLock.withLock { _isConnectionRequested }
    }

    public var readStats: (ok: UInt64, fail: UInt64) {
        stateLock.withLock { (_successfulReads, _failedReads) }
    }

    public var speedPollHz: Double {
        stateLock.withLock { _measuredSpeedHz }
    }

    public init(
        transport: BLETransport,
        timing: TimingConfig = .standard,
        sessionFactory: @escaping (NinebotBLECredentials) throws -> NinebotReadOnlySessionProtocol = { creds in
            switch creds.protocolKind {
            case .v2Auth:
                guard let bleKey = creds.bleKeyData else {
                    throw NinebotV2CryptoError.invalidKeyLength(0)
                }
                return try NinebotV2ReadOnlySession(
                    bleName: creds.effectiveBLEName,
                    sn: creds.sn,
                    bleKey: bleKey,
                    advertisedSNLength: creds.advertisedSNLength
                )
            case .shortFrameAuth:
                guard let sn = creds.snData, let key = creds.bleKeyData, key.count == 16 else {
                    throw NinebotV2CryptoError.invalidKeyLength(creds.bleKeyData?.count ?? 0)
                }
                return try NinebotShortFrameReadOnlySession(sn: sn, key: key)
            }
        }
    ) {
        self.transport = transport
        self.timing = timing
        self.sessionFactory = sessionFactory
        self.tftBootGuard = NinebotVehicleBootGuard(settleDelaySec: timing.tftBootSettleDelaySec)
        wireTransportCallbacks()
    }

    deinit {
        disconnect()
    }

    public func updateProfile(_ profile: NinebotVehicleProfile) {
        queue.async { [weak self] in
            guard let self else { return }
            let powerModeChanged = self.activeProfile.powerDecodingMode != profile.powerDecodingMode
            let disStatusRegChanged = self.activeProfile.disStatusReg != profile.disStatusReg
            self.activeProfile = profile
            self.perFieldFailCounts.removeAll()
            self.perFieldCooldownUntil.removeAll()
            self.everSucceededFields.removeAll()
            self.voltageProbeIndex = 0
            self.lockedVoltageCandidateIndex = nil
            self.yieldLowFreqIndex = 0
            self.yieldLastPolledOverlay = false
            self.lastYieldLowFreqUptime = 0
            self.hasEverReceivedTireSamples = false
            self.consecutiveEmptyTireReads = 0
            self.lastGearPollUptime = 0
            self.lastGearChangeUptime = 0
            self.lastKnownSpeedKmh = 0
            self.lastLoggedGearRaw = nil
            if powerModeChanged || disStatusRegChanged {
                let updated = self.stateLock.withLock { () -> VehicleBLETelemetry in
                    if powerModeChanged {
                        self._telemetry.clearPowerReadings()
                    }
                    if disStatusRegChanged {
                        self._telemetry.disStatusRaw = nil
                        self._telemetry.disStatusSupported = false
                    }
                    return self._telemetry
                }
                self.onTelemetryUpdated?(updated)
            }
        }
    }

    /// Updates the in-memory preferred peripheral UUID / MAC after authentication succeeds so
    /// subsequent auto-reconnects in the same session also skip scanning.
    public func updatePreferredPeripheralID(_ peripheralID: String?) {
        queue.async { [weak self] in
            guard let self, var creds = self.activeCredentials else { return }
            creds.preferredPeripheralID = peripheralID
            self.activeCredentials = creds
            if self.credentialCandidates.indices.contains(self.activeCandidateIndex) {
                let source = self.credentialCandidates[self.activeCandidateIndex].source
                self.credentialCandidates[self.activeCandidateIndex] = NinebotBLECredentialCandidate(
                    source: source,
                    credentials: creds
                )
            }
        }
    }

    public func connect(credentials: NinebotBLECredentials, profile: NinebotVehicleProfile) {
        connect(
            candidates: [NinebotBLECredentialCandidate(source: .manualOffline, credentials: credentials)],
            profile: profile
        )
    }

    /// Connects using an ordered list of credential candidates (strictly offline-first, falling back to
    /// one-click paired credentials if the higher-priority candidate is rejected by the vehicle).
    public func connect(candidates: [NinebotBLECredentialCandidate], profile: NinebotVehicleProfile) {
        let targetGeneration: UInt64 = stateLock.withLock {
            _connectionGeneration &+= 1
            _isConnectionRequested = true
            return _connectionGeneration
        }
        queue.async { [weak self] in
            guard let self else { return }
            guard self.stateLock.withLock({ self._connectionGeneration == targetGeneration && self._isConnectionRequested }) else {
                return
            }
            self.activeConnectionGeneration = targetGeneration

            let configuredCandidates = candidates.filter {
                $0.credentials.protocolKind.isImplemented && $0.credentials.isConfigured
            }
            let validCandidates = configuredCandidates.filter { !$0.credentials.isExpired() }
            if configuredCandidates.count > validCandidates.count && !validCandidates.isEmpty {
                self.emitLog("检测到手动离线凭证已到期，自动切换使用下一顺位凭证")
            }
            guard !validCandidates.isEmpty else {
                self.clearConnectionRequestIfCurrentGenerationOnQueue()
                self.setActiveCredentialSource(nil)
                self.setActiveProtocolKind(nil)
                if !configuredCandidates.isEmpty && configuredCandidates.allSatisfy({ $0.credentials.isExpired() }) {
                    self.setState(.keyInvalid(message: "离线蓝牙凭证已过期，请重新导入有效凭证"))
                    self.emitLog("检测到本地离线凭证已到期，已停止连接")
                } else if candidates.contains(where: { !$0.credentials.protocolKind.isImplemented }) {
                    self.setState(.error(message: "当前连接模式暂未开放，请使用标准模式"))
                } else {
                    self.setState(.error(message: "请先配对车辆或配置有效的车辆 SN 和离线蓝牙凭证"))
                }
                return
            }

            self.cancelTimers()
            self.credentialCandidates = validCandidates
            self.activeCandidateIndex = 0
            self.activeProfile = profile
            self.userWantsConnection = true
            self.reconnectAttempt = 0
            self.consecutiveTimeouts = 0
            self.consecutiveMACErrors = 0
            self.consecutivePreCommMACErrors = 0
            self.consecutiveAuthMACErrors = 0
            self.consecutiveAuthTimeouts = 0
            self.v2Fallback = nil
            self.shortHandshakeExplicitlyRejected = false
            self.shortHandshakeKeyExpired = false
            self.consecutiveShortHandshakeTimeouts = 0
            self.perFieldFailCounts.removeAll()
            self.perFieldCooldownUntil.removeAll()
            self.everSucceededFields.removeAll()
            self.voltageProbeIndex = 0
            self.lockedVoltageCandidateIndex = nil
            self.yieldLowFreqIndex = 0
            self.yieldLastPolledOverlay = false
            self.lastYieldLowFreqUptime = 0
            self.hasEverReceivedTireSamples = false
            self.consecutiveEmptyTireReads = 0
            self.lastSpeedSuccessUptime = 0
            self.speedWindowStart = 0
            self.speedWindowCount = 0
            self.lastNosPollUptime = 0
            self.consecutiveZeroNosReads = 0
            self.loggedFactoryNosDetected = false
            self.lastGearPollUptime = 0
            self.lastGearChangeUptime = 0
            self.lastKnownSpeedKmh = 0
            self.lastLoggedGearRaw = nil
            let cleared = self.stateLock.withLock { () -> VehicleBLETelemetry in
                self._telemetry.clearLiveReadings(resetVehicleCapabilities: true)
                self._measuredSpeedHz = 0
                return self._telemetry
            }
            self.onTelemetryUpdated?(cleared)

            var initializedCandidate: NinebotBLECredentialCandidate?
            var lastSessionError: Error?
            for idx in validCandidates.indices {
                let candidate = validCandidates[idx]
                do {
                    self.session = try self.sessionFactory(candidate.credentials)
                    self.activeCandidateIndex = idx
                    self.activeCredentials = candidate.credentials
                    self.setActiveCredentialSource(candidate.source)
                    self.setActiveProtocolKind(candidate.credentials.protocolKind)
                    initializedCandidate = candidate
                    break
                } catch {
                    lastSessionError = error
                    self.emitLog("创建 BLE 会话失败（\(candidate.source.displayName)）：\(error.localizedDescription)")
                }
            }
            guard let activeCandidate = initializedCandidate else {
                self.userWantsConnection = false
                self.clearConnectionRequestIfCurrentGenerationOnQueue()
                self.credentialCandidates = []
                self.activeCandidateIndex = 0
                self.activeCredentials = nil
                self.setActiveCredentialSource(nil)
                self.setActiveProtocolKind(nil)
                self.setState(.error(message: "蓝牙会话初始化失败，请检查车辆凭证"))
                if let lastSessionError {
                    self.emitLog("所有候选 BLE 会话均初始化失败：\(lastSessionError.localizedDescription)")
                }
                return
            }

            let credentials = activeCandidate.credentials
            self.framer.reset(isEncryptedMode: self.session?.usesEncryptedFramingDuringHandshake ?? true)
            self.inFlight = nil
            self.handshakePhase = .idle
            self.isReconnectingDisconnect = false
            self.tftBootGuard.resetPowerMemory()
            self.resetTFTProjectionSessionOnQueue()
            self.setState(.connecting)
            if validCandidates.count > 1 {
                let orderText = validCandidates.map(\.source.displayName).joined(separator: " → ")
                self.emitLog("正在连接九号 BLE（读取顺序：\(orderText)）：优先尝试\(activeCandidate.source.displayName) · SN=\(credentials.sn) · 密钥=\(credentials.maskedBLEKey) · 握手=\(credentials.protocolKind.shortLogTag)")
            } else {
                self.emitLog("正在连接九号 BLE（\(activeCandidate.source.displayName)）：SN=\(credentials.sn) · 密钥=\(credentials.maskedBLEKey) · 握手=\(credentials.protocolKind.shortLogTag)")
            }
            self.transport.connect(deviceID: credentials.preferredPeripheralID, snHint: credentials.sn)
        }
    }

    public func disconnect() {
        stateLock.withLock {
            _connectionGeneration &+= 1
            _isConnectionRequested = false
        }
        queue.async { [weak self] in
            guard let self else { return }
            self.userWantsConnection = false
            self.cancelTimers()
            self.framer.reset()
            self.session?.reset()
            self.inFlight = nil
            self.handshakePhase = .idle
            self.consecutivePreCommMACErrors = 0
            self.consecutiveAuthMACErrors = 0
            self.consecutiveAuthTimeouts = 0
            self.v2Fallback = nil
            self.shortHandshakeExplicitlyRejected = false
            self.shortHandshakeKeyExpired = false
            self.consecutiveShortHandshakeTimeouts = 0
            self.credentialCandidates = []
            self.activeCandidateIndex = 0
            self.activeCredentials = nil
            self.setActiveCredentialSource(nil)
            self.setActiveProtocolKind(nil)
            self.isReconnectingDisconnect = false
            self.tftBootGuard.resetAll()
            self.resetTFTProjectionSessionOnQueue()
            self.lastSpeedSuccessUptime = 0
            self.speedWindowStart = 0
            self.speedWindowCount = 0
            self.everSucceededFields.removeAll()
            self.voltageProbeIndex = 0
            self.lockedVoltageCandidateIndex = nil
            self.lastNosPollUptime = 0
            self.consecutiveZeroNosReads = 0
            self.loggedFactoryNosDetected = false
            self.yieldLowFreqIndex = 0
            self.yieldLastPolledOverlay = false
            self.lastYieldLowFreqUptime = 0
            self.hasEverReceivedTireSamples = false
            self.consecutiveEmptyTireReads = 0
            self.lastGearPollUptime = 0
            self.lastGearChangeUptime = 0
            self.lastKnownSpeedKmh = 0
            self.lastLoggedGearRaw = nil
            let cleared = self.stateLock.withLock { () -> VehicleBLETelemetry in
                self._telemetry.clearLiveReadings(resetVehicleCapabilities: true)
                self._measuredSpeedHz = 0
                return self._telemetry
            }
            self.onTelemetryUpdated?(cleared)
            self.transport.disconnect()
            self.setState(.disconnected)
            self.emitLog("已主动断开九号 BLE 连接")
        }
    }

    /// Configures the opt-in experimental BLE TFT projection trigger (`0x23:0x71`, default OFF).
    public func configureTFTProjection(enabled: Bool, mode: NinebotTFTProjectionMode) {
        queue.async { [weak self] in
            guard let self else { return }
            self.tftProjectionEnabled = enabled
            self.tftProjectionDefaultMode = mode
            if !enabled {
                self.tftRetryWorkItem?.cancel()
                self.tftRetryWorkItem = nil
                self.pendingProjectionCommands.removeAll()
                self.dashboardExitedProjection = false
                self.activeProjectionMode = nil
                self.activeSessionKeepaliveReplies = 0
                if self.stateLock.withLock({ self._tftProjectionState }) != .idle {
                    self.setTFTProjectionState(.idle)
                }
            }
        }
    }

    /// Defers all outgoing writes to the TFT board `0x23` (`0x23:0x71` start & `0x23:0x06/0xF7` font color)
    /// for at least `seconds` so a booting dashboard SoC is never disturbed mid-startup.
    public func deferTFTWrites(for seconds: TimeInterval, reason: String? = nil) {
        guard seconds > 0 else { return }
        queue.async { [weak self] in
            guard let self else { return }
            let now = ProcessInfo.processInfo.systemUptime
            let prevUntil = self.tftBootGuard.bootReadyAtUptime
            self.tftBootGuard.armBootSettle(now: now, delayOverrideSec: seconds)
            if self.tftBootGuard.bootReadyAtUptime > prevUntil + 0.05, let reason, !reason.isEmpty {
                let remaining = self.tftBootGuard.remainingDelay(now: now)
                self.emitLog(String(format: "TFT 0x23 写指令静默保护 %.1fs（%@）", remaining, reason))
            }
            if !self.pendingProjectionCommands.isEmpty || self.pendingTFTNaviTheme != nil {
                self.scheduleTFTBootFlushIfNeededOnQueue(now: now)
            }
        }
    }

    /// Enqueues a whitelisted TFT projection start command (`0x23:0x71 idx=0x00 data=[0x02|0x01]`).
    /// Safe to call anytime; only transmits when `tftProjectionEnabled == true` and V2 session is authenticated.
    /// If `delaySec > 0` or the client is inside a post-boot settle window, the command is deferred while
    /// keeping read-only telemetry polling active.
    public func requestTFTProjectionStart(
        mode: NinebotTFTProjectionMode? = nil,
        resetDashboardExit: Bool = true,
        delaySec: TimeInterval = 0
    ) {
        queue.async { [weak self] in
            guard let self else { return }
            guard self.tftProjectionEnabled else {
                self.emitLog("BLE 0x23:0x71 实验开屏开关未开启，已跳过开屏指令")
                return
            }
            if resetDashboardExit {
                self.dashboardExitedProjection = false
            } else if self.dashboardExitedProjection {
                self.emitLog("本轮车机端已手动退出投屏，不再自动重发 0x23:0x71 开屏")
                return
            }
            guard self.userWantsConnection, self.session?.isAuthenticated == true else {
                self.emitLog("BLE 尚未完成 V2 认证，待认证通过后再下发 0x23:0x71 开屏")
                return
            }
            let targetMode = mode ?? self.tftProjectionDefaultMode
            let now = ProcessInfo.processInfo.systemUptime
            if delaySec > 0 {
                self.tftBootGuard.armBootSettle(now: now, delayOverrideSec: delaySec)
            }
            let remaining = self.tftBootGuard.remainingDelay(now: now)
            if remaining > 0.01 {
                self.emitLog(String(
                    format: "车机启动缓冲中，将在 %.1fs 后下发 0x23:0x71 开屏指令（%@）",
                    remaining, targetMode.shortName
                ))
            }
            self.tftProjectionSessionEpoch &+= 1
            self.tftRetryWorkItem?.cancel()
            self.tftRetryWorkItem = nil
            self.enqueueProjectionCommandOnQueue(
                .start(targetMode),
                front: false,
                attempt: 1,
                maxAttempts: self.timing.tftMaxStartAttempts
            )
        }
    }

    /// Enqueues a whitelisted TFT projection graceful stop command (`0x23:0x71 idx=0x00 data=[0x00]`).
    public func requestTFTProjectionStop() {
        queue.async { [weak self] in
            guard let self else { return }
            self.tftProjectionSessionEpoch &+= 1
            self.activeProjectionMode = nil
            self.tftRetryWorkItem?.cancel()
            self.tftRetryWorkItem = nil
            self.pendingProjectionCommands.removeAll { pending in
                if case .start = pending.command { return true }
                return false
            }
            guard self.tftProjectionEnabled else { return }
            guard self.userWantsConnection, self.session?.isAuthenticated == true else {
                self.setTFTProjectionState(.idle)
                return
            }
            self.enqueueProjectionCommandOnQueue(.stop, front: false, attempt: 1, maxAttempts: 1)
        }
    }

    /// Cancels any queued `0x23:0x71` start command even while `tftProjectionState` is still `.idle`
    /// (e.g. queued behind an in-flight telemetry read), and only transmits a wire `[0x00]` stop
    /// command if a start is already in-flight or active.
    public func cancelPendingOrStopTFTProjection() {
        queue.async { [weak self] in
            guard let self else { return }
            self.tftProjectionSessionEpoch &+= 1
            self.tftRetryWorkItem?.cancel()
            self.tftRetryWorkItem = nil
            self.pendingProjectionCommands.removeAll { pending in
                if case .start = pending.command { return true }
                return false
            }
            let isStartInFlight: Bool = {
                if case .projectionCommand(let req) = self.inFlight, case .start = req.command { return true }
                return false
            }()
            let needsWireStop = self.tftProjectionState.isActiveOrStarting || isStartInFlight || self.activeProjectionMode != nil
            self.activeProjectionMode = nil
            guard self.tftProjectionEnabled, self.userWantsConnection, self.session?.isAuthenticated == true else {
                self.setTFTProjectionState(.idle)
                return
            }
            if needsWireStop {
                self.enqueueProjectionCommandOnQueue(.stop, front: false, attempt: 1, maxAttempts: 1)
            } else {
                self.setTFTProjectionState(.idle)
            }
        }
    }

    /// Configures the opt-in whitelisted 5-inch / 7-inch TFT overlay font color (`0x23:0x06 idx=0xF7`, `writeNR`, default `nil` / OFF).
    /// Updates desired state synchronously under `stateLock` so disabling (`nil`) immediately blocks any concurrent
    /// in-flight auth completion from emitting stale frames. Same-value non-forced updates return early without bumping
    /// `_naviThemeEpoch` so an already-queued theme transition is never swallowed.
    public func configureTFTNaviTheme(_ appearance: NinebotTFTNaviThemeAppearance?, forceSend: Bool = false) {
        let decision: (shouldDispatch: Bool, epoch: UInt64) = stateLock.withLock {
            let didChange = _desiredTFTNaviTheme != appearance
            if appearance != nil && !forceSend && !didChange {
                return (false, _naviThemeEpoch)
            }
            _desiredTFTNaviTheme = appearance
            _naviThemeEpoch &+= 1
            return (true, _naviThemeEpoch)
        }
        guard decision.shouldDispatch else { return }
        let epoch = decision.epoch
        queue.async { [weak self] in
            guard let self else { return }
            guard let appearance else {
                self.pendingTFTNaviTheme = nil
                return
            }
            let stillValid = self.stateLock.withLock {
                self._naviThemeEpoch == epoch && self._desiredTFTNaviTheme == appearance && self._isConnectionRequested
            }
            guard stillValid, self.userWantsConnection, self.session?.isAuthenticated == true else { return }
            self.pendingTFTNaviTheme = PendingTFTNaviTheme(appearance: appearance, isPostOpenRefresh: false)
            self.sendNextPollIfIdleOnQueue()
        }
    }

    /// Enqueues a single whitelisted `0x23:0x06 idx=0xF7` refresh using the currently configured appearance (if non-nil & connected).
    public func resendTFTNaviThemeIfConfigured(reason: String? = nil) {
        queue.async { [weak self] in
            guard let self else { return }
            let (stillWanted, appearance) = self.stateLock.withLock {
                (self._isConnectionRequested && self._connectionGeneration == self.activeConnectionGeneration, self._desiredTFTNaviTheme)
            }
            guard stillWanted,
                  let appearance,
                  self.userWantsConnection,
                  self.session?.isAuthenticated == true else { return }
            if let reason, !reason.isEmpty {
                self.emitLog("排队补发 TFT 仪表字体颜色（\(appearance.displayName) · \(reason)）")
            }
            self.pendingTFTNaviTheme = PendingTFTNaviTheme(appearance: appearance, isPostOpenRefresh: false)
            self.sendNextPollIfIdleOnQueue()
        }
    }

    private func clearConnectionRequestIfCurrentGenerationOnQueue() {
        let gen = activeConnectionGeneration
        stateLock.withLock {
            if _connectionGeneration == gen {
                _isConnectionRequested = false
            }
        }
    }

    private func isCurrentGenerationConnectedOnQueue() -> Bool {
        let gen = activeConnectionGeneration
        return stateLock.withLock {
            _isConnectionRequested && _connectionGeneration == gen
        }
    }

    public func resetTripPeaks() {
        stateLock.withLock {
            _telemetry.peakPowerWatts = 0
            _telemetry.peakRegenWatts = 0
        }
    }

    /// Synchronous barrier used by unit tests to flush queued state-machine events deterministically.
    public func syncBarrier() {
        queue.sync {}
    }

    // MARK: - Transport Callbacks

    private func wireTransportCallbacks() {
        transport.onConnected = { [weak self] in
            self?.queue.async { self?.handleConnectedOnQueue() }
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

    private func handleConnectedOnQueue() {
        guard userWantsConnection, let creds = activeCredentials else { return }
        cancelTimers()
        let retryV2 = v2Fallback == .retryOnNextLink
        if !retryV2, session?.kind != creds.protocolKind {
            if let restored = try? sessionFactory(creds) {
                session = restored
                setActiveProtocolKind(restored.kind)
            }
        }
        guard let session else { return }
        framer.reset(isEncryptedMode: session.usesEncryptedFramingDuringHandshake)
        session.reset()
        inFlight = nil
        v2Fallback = retryV2 ? .onFreshLink : nil
        isReconnectingDisconnect = false
        consecutiveTimeouts = 0
        consecutiveMACErrors = 0
        lastSpeedSuccessUptime = 0
        speedWindowStart = 0
        speedWindowCount = 0
        lastGearPollUptime = 0
        lastGearChangeUptime = 0
        lastKnownSpeedKmh = 0
        lastLoggedGearRaw = nil

        do {
            if session.kind == .shortFrameAuth {
                handshakePhase = .awaitingShortHandshake
                let req = try session.makeShortHandshakeChallenge(bleBoard: activeProfile.bleBoard)
                setState(.authenticating)
                emitLog("蓝牙已建链，发送 0x60/0x05 握手请求帧（\(req.count)B，bleBoard=0x\(String(format: "%02X", activeProfile.bleBoard))）")
                transport.writeWithoutResponse(req)
                let probeTimeout = min(0.8, timing.authTimeoutSec)
                scheduleTimeout(seconds: probeTimeout) { [weak self] in
                    self?.handleAuthTimeoutOnQueue()
                }
            } else {
                handshakePhase = .awaitingPreComm
                let preComm5B = try session.makePreCommChallenge(bleBoard: activeProfile.bleBoard)
                setState(.authenticating)
                emitLog("蓝牙已建链，发送 V2 0x5B 预通信请求帧（\(preComm5B.count)B，bleBoard=0x\(String(format: "%02X", activeProfile.bleBoard))）")
                transport.writeWithoutResponse(preComm5B)
                scheduleTimeout(seconds: timing.authTimeoutSec) { [weak self] in
                    self?.handleAuthTimeoutOnQueue()
                }
            }
        } catch {
            emitLog("构造握手帧失败：\(error.localizedDescription)")
            userWantsConnection = false
            clearConnectionRequestIfCurrentGenerationOnQueue()
            handshakePhase = .idle
            setState(.error(message: "连接验证启动失败，请检查离线凭证"))
            transport.disconnect()
        }
    }

    private func handleDisconnectedOnQueue(reason: String?) {
        if isReconnectingDisconnect {
            isReconnectingDisconnect = false
            return
        }
        cancelTimers()
        framer.reset()
        session?.reset()
        inFlight = nil
        handshakePhase = .idle
        resetTFTProjectionSessionOnQueue()
        lastSpeedSuccessUptime = 0
        speedWindowStart = 0
        speedWindowCount = 0
        yieldLastPolledOverlay = false
        lastYieldLowFreqUptime = 0
        hasEverReceivedTireSamples = false
        consecutiveEmptyTireReads = 0
        perFieldCooldownUntil.removeValue(forKey: .tirePressure)
        perFieldFailCounts[.tirePressure] = 0
        lastGearPollUptime = 0
        lastGearChangeUptime = 0
        lastKnownSpeedKmh = 0
        lastLoggedGearRaw = nil
        let cleared = stateLock.withLock { () -> VehicleBLETelemetry in
            _telemetry.clearLiveReadings()
            _measuredSpeedHz = 0
            return _telemetry
        }
        onTelemetryUpdated?(cleared)

        let cur = state
        if case .keyInvalid = cur {
            return
        }
        guard userWantsConnection else {
            if cur != .disconnected {
                setState(.disconnected)
            }
            return
        }
        scheduleReconnectOnQueue(reason: reason ?? "连接中断")
    }

    private func handleNotificationOnQueue(_ chunk: Data) {
        framer.append(chunk)
        while let frame = framer.extractNextFrame() {
            switch handshakePhase {
            case .awaitingShortHandshake:
                handleShortHandshakeFrameOnQueue(frame)
            case .awaitingPreComm:
                handlePreCommFrameOnQueue(frame)
            case .awaitingAuth:
                handleAuthFrameOnQueue(frame)
            case .authenticated:
                handleEncryptedFrameOnQueue(frame)
            case .idle:
                break
            }
        }
    }

    private func handleShortHandshakeFrameOnQueue(_ frame: Data) {
        guard let session else { return }
        cancelTimeoutTimer()

        do {
            guard isCurrentGenerationConnectedOnQueue() else { return }
            let info = try session.handleShortHandshakeResponse(frame)
            framer.isEncryptedMode = true
            handshakePhase = .authenticated
            reconnectAttempt = 0
            consecutiveTimeouts = 0
            consecutiveMACErrors = 0
            consecutivePreCommMACErrors = 0
            consecutiveAuthMACErrors = 0
            consecutiveAuthTimeouts = 0
            v2Fallback = nil
            shortHandshakeExplicitlyRejected = false
            shortHandshakeKeyExpired = false
            consecutiveShortHandshakeTimeouts = 0
            setActiveProtocolKind(.shortFrameAuth)
            let sourceName = activeCredentialSource?.displayName ?? NinebotBLECredentialSource.manualOffline.displayName
            let displaySN = info.sn.isEmpty ? (activeCredentials?.sn ?? "") : info.sn
            setState(.connected(sn: displaySN, pn: info.pn))
            let diagSuffix = info.diagnosticSummary.isEmpty ? "" : " | \(info.diagnosticSummary)"
            emitLog("0x60/0x06 握手通过（\(sourceName)）！SN=\(displaySN)，已切换加密只读会话\(diagSuffix)")
            let gen = activeConnectionGeneration
            let (stillWanted, liveAppearance) = stateLock.withLock {
                (_isConnectionRequested && _connectionGeneration == gen, _desiredTFTNaviTheme)
            }
            guard stillWanted else { return }
            if let appearance = liveAppearance {
                pendingTFTNaviTheme = PendingTFTNaviTheme(appearance: appearance, isPostOpenRefresh: false)
            }
            sendNextPollIfIdleOnQueue()
        } catch let err as NinebotV2CryptoError {
            let diagSuffix = session.lastAuthDiagnosticSummary.map { " | 0x60/0x06摘要：\($0)" } ?? ""
            switch err {
            case .credentialExpiredOrMismatch:
                shortHandshakeExplicitlyRejected = true
                shortHandshakeKeyExpired = true
                if beginSameLinkV2FallbackOnQueue(.afterShortRejection, reason: "0x60/0x06 未通过，尝试 0x5B/0x5D 兼容握手", diagSuffix: diagSuffix) {
                    return
                }
            case .shortHandshakeRejected, .missingHandshakeSignature, .handshakeSignatureMismatch:
                shortHandshakeExplicitlyRejected = true
                if beginSameLinkV2FallbackOnQueue(.afterShortRejection, reason: "0x60/0x06 未匹配，尝试 0x5B/0x5D 兼容握手", diagSuffix: diagSuffix) {
                    return
                }
            default:
                break
            }
            emitLog("0x60/0x06 握手校验失败：\(err.localizedDescription)\(diagSuffix)")
            forceReconnectOnQueue(reason: "车辆验证未通过")
        } catch {
            let diagSuffix = session.lastAuthDiagnosticSummary.map { " | 0x60/0x06摘要：\($0)" } ?? ""
            emitLog("0x60/0x06 握手异常：\(error.localizedDescription)\(diagSuffix)")
            forceReconnectOnQueue(reason: "车辆验证异常")
        }
    }

    private func beginSameLinkV2FallbackOnQueue(_ fallback: V2Fallback, reason: String, diagSuffix: String) -> Bool {
        guard v2Fallback == nil,
              let creds = activeCredentials,
              let bleKey = creds.bleKeyData,
              let v2Session = try? NinebotV2ReadOnlySession(
                bleName: creds.effectiveBLEName,
                sn: creds.sn,
                bleKey: bleKey,
                advertisedSNLength: creds.advertisedSNLength
              ) else {
            return false
        }
        do {
            let preComm5B = try v2Session.makePreCommChallenge(bleBoard: activeProfile.bleBoard)
            self.session = v2Session
            self.setActiveProtocolKind(.v2Auth)
            self.v2Fallback = fallback
            self.framer.reset(isEncryptedMode: true)
            self.handshakePhase = .awaitingPreComm
            emitLog("\(reason)\(diagSuffix)，同链发送 0x5B 预通信请求帧（\(preComm5B.count)B）")
            transport.writeWithoutResponse(preComm5B)
            scheduleTimeout(seconds: timing.authTimeoutSec) { [weak self] in
                self?.handleAuthTimeoutOnQueue()
            }
            return true
        } catch {
            emitLog("切换 0x5B 兼容握手失败：\(error.localizedDescription)")
            return false
        }
    }

    private func handlePreCommFrameOnQueue(_ frame: Data) {
        guard let session else { return }
        cancelTimeoutTimer()

        do {
            let auth5D = try session.handlePreCommResponse(frame, bleBoard: activeProfile.bleBoard)
            handshakePhase = .awaitingAuth
            let diagSuffix = session.lastAuthDiagnosticSummary.map { " | \($0)" } ?? ""
            emitLog("收到 V2 0x5B 预通信参数，发送 0x5D 认证帧（\(auth5D.count)B）\(diagSuffix)")
            transport.writeWithoutResponse(auth5D)
            scheduleTimeout(seconds: timing.authTimeoutSec) { [weak self] in
                self?.handleAuthTimeoutOnQueue()
            }
        } catch let err as NinebotV2CryptoError {
            let diagSuffix = session.lastAuthDiagnosticSummary.map { " | 0x5B摘要：\($0)" } ?? ""
            if case .vehicleNotPaired = err {
                if v2Fallback != nil {
                    if !shortHandshakeExplicitlyRejected && consecutiveShortHandshakeTimeouts < 2 {
                        emitLog("0x60/0x05 首轮无应答且 0x5B 未配对\(diagSuffix)，重连重试短帧验证")
                        forceReconnectOnQueue(
                            reason: "重试连接验证",
                            overrideDelaySec: min(0.35, timing.reconnectBaseDelaySec)
                        )
                        return
                    }
                    if shortHandshakeExplicitlyRejected {
                        if tryAdvanceCredentialCandidateOnQueue(reason: "离线凭证未通过验证", diagSuffix: diagSuffix) {
                            return
                        }
                        userWantsConnection = false
                        clearConnectionRequestIfCurrentGenerationOnQueue()
                        handshakePhase = .idle
                        cancelTimers()
                        let msg = keyInvalidMessageForExhaustedCandidatesOnQueue()
                        setActiveCredentialSource(nil)
                        setActiveProtocolKind(nil)
                        setState(.keyInvalid(message: msg))
                        emitLog("离线凭证经 0x60/0x06 与 0x5B 双重验证未通过\(diagSuffix)，已停止自动重连")
                        transport.disconnect()
                        return
                    }
                }
                // Vehicle reports no V2 key paired (`idx == 0`); never send 0x5C and never loop retries.
                userWantsConnection = false
                clearConnectionRequestIfCurrentGenerationOnQueue()
                handshakePhase = .idle
                cancelTimers()
                setActiveCredentialSource(nil)
                setActiveProtocolKind(nil)
                let msg = "车辆尚未完成蓝牙配对，无法进行只读验证"
                setState(.keyInvalid(message: msg))
                emitLog("0x5B 预通信拒绝：\(err.localizedDescription)\(diagSuffix)，已停止自动重连")
                transport.disconnect()
                return
            }
            if case .macVerificationFailed = err {
                consecutivePreCommMACErrors += 1
                if consecutivePreCommMACErrors >= 2 &&
                    tryAdvanceCredentialCandidateOnQueue(reason: "车辆标识与当前候选不匹配", diagSuffix: diagSuffix) {
                    return
                }
            }
            emitLog("0x5B 预通信校验失败：\(err.localizedDescription)\(diagSuffix)")
            forceReconnectOnQueue(reason: "车辆验证未通过")
        } catch {
            let diagSuffix = session.lastAuthDiagnosticSummary.map { " | 0x5B摘要：\($0)" } ?? ""
            emitLog("0x5B 预通信异常：\(error.localizedDescription)\(diagSuffix)")
            forceReconnectOnQueue(reason: "车辆验证异常")
        }
    }

    private func handleAuthFrameOnQueue(_ frame: Data) {
        guard let session else { return }
        cancelTimeoutTimer()

        do {
            guard isCurrentGenerationConnectedOnQueue() else { return }
            let info = try session.handleAuthResponse(frame, bleBoard: activeProfile.bleBoard)
            handshakePhase = .authenticated
            reconnectAttempt = 0
            consecutiveTimeouts = 0
            consecutiveMACErrors = 0
            consecutivePreCommMACErrors = 0
            consecutiveAuthMACErrors = 0
            consecutiveAuthTimeouts = 0
            let resolvedFromFallback = v2Fallback != nil
            v2Fallback = nil
            shortHandshakeExplicitlyRejected = false
            shortHandshakeKeyExpired = false
            consecutiveShortHandshakeTimeouts = 0
            setActiveProtocolKind(.v2Auth)
            if resolvedFromFallback, var creds = activeCredentials, creds.protocolKind != .v2Auth {
                creds.protocolKind = .v2Auth
                activeCredentials = creds
                if credentialCandidates.indices.contains(activeCandidateIndex) {
                    let src = credentialCandidates[activeCandidateIndex].source
                    credentialCandidates[activeCandidateIndex] = NinebotBLECredentialCandidate(source: src, credentials: creds)
                    onCredentialProtocolResolved?(src, .v2Auth)
                }
            }
            let sourceName = activeCredentialSource?.displayName ?? NinebotBLECredentialSource.manualOffline.displayName
            setState(.connected(sn: info.sn.isEmpty ? (activeCredentials?.sn ?? "") : info.sn, pn: ""))
            let diagSuffix = info.diagnosticSummary.isEmpty ? "" : " | \(info.diagnosticSummary)"
            emitLog("V2 0x5D 认证通过（\(sourceName)）！SN=\(info.sn)，已切换加密只读会话\(diagSuffix)")
            let gen = activeConnectionGeneration
            let (stillWanted, liveAppearance) = stateLock.withLock {
                (_isConnectionRequested && _connectionGeneration == gen, _desiredTFTNaviTheme)
            }
            guard stillWanted else { return }
            if let appearance = liveAppearance {
                pendingTFTNaviTheme = PendingTFTNaviTheme(appearance: appearance, isPostOpenRefresh: false)
            }
            sendNextPollIfIdleOnQueue()
        } catch let err as NinebotV2CryptoError {
            let diagSuffix = session.lastAuthDiagnosticSummary.map { " | 0x5D摘要：\($0)" } ?? ""
            if case .authRejected = err {
                if v2Fallback != nil && !shortHandshakeExplicitlyRejected && consecutiveShortHandshakeTimeouts < 2 {
                    emitLog("0x60/0x05 首轮无应答且 0x5D 未匹配\(diagSuffix)，重连重试短帧验证")
                    forceReconnectOnQueue(
                        reason: "重试连接验证",
                        overrideDelaySec: min(0.35, timing.reconnectBaseDelaySec)
                    )
                    return
                }
                if tryAdvanceCredentialCandidateOnQueue(reason: "车辆拒绝该密钥", diagSuffix: diagSuffix) {
                    return
                }
                userWantsConnection = false
                clearConnectionRequestIfCurrentGenerationOnQueue()
                handshakePhase = .idle
                cancelTimers()
                let msg = keyInvalidMessageForExhaustedCandidatesOnQueue()
                setActiveCredentialSource(nil)
                setActiveProtocolKind(nil)
                setState(.keyInvalid(message: msg))
                emitLog("0x5D 认证拒绝：\(err.localizedDescription)\(diagSuffix)，已停止自动重连")
                transport.disconnect()
                return
            }
            if case .macVerificationFailed = err {
                consecutiveAuthMACErrors += 1
                if consecutiveAuthMACErrors >= 2 {
                    if tryAdvanceCredentialCandidateOnQueue(reason: "连续校验不匹配", diagSuffix: diagSuffix) {
                        return
                    }
                    userWantsConnection = false
                    clearConnectionRequestIfCurrentGenerationOnQueue()
                    handshakePhase = .idle
                    cancelTimers()
                    let msg = keyInvalidMessageForExhaustedCandidatesOnQueue()
                    setActiveCredentialSource(nil)
                    setActiveProtocolKind(nil)
                    setState(.keyInvalid(message: msg))
                    emitLog("0x5D 连续 MAC 校验失败（第 \(consecutiveAuthMACErrors) 次），判定凭证不匹配并停止重连\(diagSuffix)")
                    transport.disconnect()
                    return
                }
            }
            emitLog("0x5D 认证校验失败：\(err.localizedDescription)\(diagSuffix)")
            forceReconnectOnQueue(reason: "车辆验证未通过")
        } catch {
            let diagSuffix = session.lastAuthDiagnosticSummary.map { " | 0x5D摘要：\($0)" } ?? ""
            emitLog("0x5D 认证异常：\(error.localizedDescription)\(diagSuffix)")
            forceReconnectOnQueue(reason: "车辆验证异常")
        }
    }

    private func handleEncryptedFrameOnQueue(_ frame: Data) {
        guard let session else { return }
        do {
            let resp = try session.parseEncryptedResponse(frame)
            consecutiveMACErrors = 0

            // Intercept TFT projection frames (`src == tftBoard && cmd == 0x71`) BEFORE normal telemetry matching
            // so unsolicited 0x30 keepalive inquiries, 0xFF dashboard exits, and 0x00 empty ACKs are never dropped.
            if resp.sourceBoard == activeProfile.tftBoard && resp.command == 0x71 {
                handleTFTProjectionFrameOnQueue(resp)
                return
            }

            guard case .telemetryRead(let current) = inFlight else { return }
            // Match response to current in-flight serial request (board + register)
            guard resp.sourceBoard == current.spec.board && resp.register == current.spec.register else {
                return
            }

            cancelTimeoutTimer()
            inFlight = nil
            consecutiveTimeouts = 0

            // Discard late in-flight gear replies if demand-driven gear polling was turned `.off` mid-request.
            if current.field == .gear && gearPollingMode == .off {
                scheduleNextPollOnQueue()
                return
            }

            let nowUptime = ProcessInfo.processInfo.systemUptime
            let hadPriorTireSamples = stateLock.withLock { _telemetry.tirePressure.hasSamples }
            var preservedTransientEmptyTire = false
            var updatedTelemetry: VehicleBLETelemetry?
            let decodedOK = stateLock.withLock { () -> Bool in
                if current.field == .tirePressure {
                    guard let decoded = TirePressureReading.decode(resp.payload) else {
                        _failedReads += 1
                        if !hasEverReceivedTireSamples || (perFieldFailCounts[.tirePressure] ?? 0) >= 1 {
                            _telemetry.clearField(.tirePressure)
                            updatedTelemetry = _telemetry
                        }
                        return false
                    }
                    _successfulReads += 1
                    if decoded.hasSamples {
                        _telemetry.tirePressure = decoded
                        _telemetry.lastTireUpdatedUptime = nowUptime
                        _telemetry.lastUpdatedAt = Date()
                        updatedTelemetry = _telemetry
                    } else if hasEverReceivedTireSamples && hadPriorTireSamples && consecutiveEmptyTireReads == 0 {
                        // Preserve last valid TPMS reading across a single transient all-zero frame;
                        // a fast follow-up poll confirms whether sensors actually went offline.
                        preservedTransientEmptyTire = true
                    } else {
                        _telemetry.tirePressure = decoded
                        _telemetry.lastTireUpdatedUptime = nowUptime
                        _telemetry.lastUpdatedAt = Date()
                        updatedTelemetry = _telemetry
                    }
                    return true
                }
                let ok = _telemetry.applyDecodedPayload(
                    resp.payload,
                    for: current.field,
                    voltageScale: current.voltageScale,
                    voltageSourceDesc: current.voltageLabel,
                    powerDecodingMode: activeProfile.powerDecodingMode,
                    uptime: nowUptime,
                    vehicleSN: activeCredentials?.sn
                )
                if ok {
                    _successfulReads += 1
                    updatedTelemetry = _telemetry
                } else {
                    _failedReads += 1
                    if current.field != .voltage {
                        _telemetry.clearField(current.field)
                        updatedTelemetry = _telemetry
                    }
                }
                return ok
            }
            if decodedOK {
                perFieldFailCounts[current.field] = 0
                if current.field == .tirePressure {
                    let hasNow = stateLock.withLock { _telemetry.tirePressure.hasSamples }
                    if hasNow && !preservedTransientEmptyTire {
                        hasEverReceivedTireSamples = true
                        consecutiveEmptyTireReads = 0
                        // TPMS sensors report slowly; poll every 30s so 5-6 Hz speed/power stays uncontested.
                        perFieldCooldownUntil[.tirePressure] = nowUptime + timing.tirePressureRefreshIntervalSec
                        if !hadPriorTireSamples {
                            emitLog("原厂胎压与胎温 (0x04:0x8A) 已收到有效回包")
                        }
                    } else {
                        consecutiveEmptyTireReads = min(consecutiveEmptyTireReads + 1, 100)
                        let emptyCooldown: TimeInterval
                        if preservedTransientEmptyTire || (!hasEverReceivedTireSamples && consecutiveEmptyTireReads <= 3) {
                            // Cold-boot grace window & single transient-zero recheck
                            emptyCooldown = timing.tirePressureRetryCooldownSec
                        } else if consecutiveEmptyTireReads >= 6 {
                            emptyCooldown = max(60.0, timing.tirePressureRefreshIntervalSec * 2.0)
                        } else {
                            emptyCooldown = timing.tirePressureRefreshIntervalSec
                        }
                        perFieldCooldownUntil[.tirePressure] = nowUptime + emptyCooldown
                    }
                } else {
                    perFieldCooldownUntil.removeValue(forKey: current.field)
                }
                everSucceededFields.insert(current.field)
                if current.field == .voltage, let candIdx = current.voltageCandidateIndex {
                    if lockedVoltageCandidateIndex != candIdx {
                        lockedVoltageCandidateIndex = candIdx
                        let vStr = stateLock.withLock { _telemetry.packVoltageVolts }.map { String(format: "%.2fV", $0) } ?? "--"
                        emitLog("已锁定电池电压寄存器：\(current.voltageLabel ?? "") -> \(vStr)")
                    }
                } else if current.field == .speed {
                    lastSpeedSuccessUptime = nowUptime
                    lastKnownSpeedKmh = updatedTelemetry?.speedKmh ?? 0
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
                } else if current.field == .nos {
                    let (pct, open) = stateLock.withLock { (_telemetry.nosPercent, _telemetry.nosOpen) }
                    if open == true || (pct ?? 0) > 0 {
                        consecutiveZeroNosReads = 0
                        if !loggedFactoryNosDetected {
                            loggedFactoryNosDetected = true
                            emitLog(String(
                                format: "原厂氮气状态 (0x%02X:0x%02X) 已识别：余量 %d%% · %@",
                                current.spec.board, current.spec.register, pct ?? 0, open == true ? "允许释放" : "未允许"
                            ))
                        }
                    } else {
                        consecutiveZeroNosReads = min(consecutiveZeroNosReads + 1, 100)
                    }
                } else if current.field == .gear {
                    if let raw = updatedTelemetry?.gearRaw, let telemetry = updatedTelemetry {
                        let label = telemetry.gearReading.label
                        if let prev = lastLoggedGearRaw {
                            if prev != raw {
                                lastGearChangeUptime = nowUptime
                                let prevLabel = VehicleGearReading.ninebotLabel(forRaw: prev, usesDz110PMk2GearLabels: telemetry.usesDz110PMk2GearLabels) ?? "G\(prev)"
                                emitLog(String(
                                    format: "原厂档位切换 (0x%02X:0x%02X)：raw=%d(%@) -> raw=%d(%@)",
                                    current.spec.board, current.spec.register, prev, prevLabel, raw, label
                                ))
                            }
                        } else {
                            emitLog(String(
                                format: "原厂档位 (0x%02X:0x%02X) 已识别：raw=%d -> %@",
                                current.spec.board, current.spec.register, raw, label
                            ))
                        }
                        lastLoggedGearRaw = raw
                    }
                } else if current.field == .disStatus || current.field == .mainPower {
                    if let powerOn = stateLock.withLock({ _telemetry.effectiveVehiclePoweredOn }) {
                        handleObservedPowerStateOnQueue(isOn: powerOn, now: nowUptime)
                    }
                }
            } else if current.field == .voltage {
                advanceVoltageProbeCandidateOnQueue(reason: "返回值不在主电瓶区间 (25V..115V)")
            } else if current.field == .tirePressure {
                let fails = (perFieldFailCounts[.tirePressure] ?? 0) + 1
                perFieldFailCounts[.tirePressure] = fails
                let cd: TimeInterval
                if hasEverReceivedTireSamples {
                    cd = fails == 1
                        ? timing.tirePressureRetryCooldownSec
                        : min(60.0, timing.registerCooldownSec * pow(2.0, Double(min(fails - 2, 2))))
                } else {
                    cd = fails == 1
                        ? timing.registerCooldownSec
                        : (fails == 2 ? max(60.0, timing.registerCooldownSec) : min(timing.maxRegisterCooldownSec, 300.0))
                }
                perFieldCooldownUntil[.tirePressure] = nowUptime + cd
                if !hasEverReceivedTireSamples || fails >= 2 {
                    emitLog("寄存器 \(current.field.displayName) 返回无效值或长度不足（\(resp.payload.count)B），已降级显示 --")
                } else {
                    emitLog("原厂胎压回包异常（\(resp.payload.count)B），保留当前读数并在 \(Int(cd))s 后重试")
                }
            } else {
                let fails = (perFieldFailCounts[current.field] ?? 0) + 1
                perFieldFailCounts[current.field] = fails
                if fails >= 2 {
                    perFieldCooldownUntil[current.field] = nowUptime + timing.registerCooldownSec
                }
                emitLog("寄存器 \(current.field.displayName) 返回无效值或长度不足（\(resp.payload.count)B），已降级显示 --")
            }
            if let snap = updatedTelemetry {
                onTelemetryUpdated?(snap)
            }
            scheduleNextPollOnQueue()
        } catch let err as NinebotV2CryptoError {
            consecutiveMACErrors += 1
            stateLock.withLock { _failedReads += 1 }
            emitLog("密文响应校验失败（第 \(consecutiveMACErrors) 次）：\(err.localizedDescription)")
            if consecutiveMACErrors >= timing.maxConsecutiveMACErrors {
                forceReconnectOnQueue(reason: "数据校验异常，请关闭官方「九号出行」后台")
            }
        } catch {
            consecutiveMACErrors += 1
            emitLog("密文响应解析异常（第 \(consecutiveMACErrors) 次）：\(error.localizedDescription)")
            if consecutiveMACErrors >= timing.maxConsecutiveMACErrors {
                forceReconnectOnQueue(reason: "数据校验异常")
            }
        }
    }

    // MARK: - Serial Dual-Rate Polling Scheduler (Max 1 In-Flight)

    private func scheduleNextPollOnQueue(delayOverride: TimeInterval? = nil) {
        nextPollWorkItem?.cancel()
        guard userWantsConnection,
              isCurrentGenerationConnectedOnQueue(),
              session?.isAuthenticated == true else { return }
        let interval: TimeInterval
        if let delayOverride {
            interval = max(0.001, delayOverride)
        } else {
            let now = ProcessInfo.processInfo.systemUptime
            let hasReadyTFT = hasReadyTFTWritesOnQueue(now: now)
            if backgroundStandbyMode && !hasReadyTFT {
                interval = max(timing.pollIntervalSec, timing.backgroundStandbyPollIntervalSec)
            } else if externalControllerYieldMode && !hasReadyTFT {
                if gearPollingMode != .off && isFieldReadyOnQueue(.gear, now: now) {
                    interval = yieldGearPollIntervalOnQueue(now: now)
                } else {
                    interval = max(timing.pollIntervalSec, timing.externalControllerYieldPollIntervalSec)
                }
            } else {
                interval = timing.pollIntervalSec
            }
        }
        let item = DispatchWorkItem { [weak self] in
            self?.sendNextPollIfIdleOnQueue()
        }
        nextPollWorkItem = item
        queue.asyncAfter(deadline: .now() + interval, execute: item)
    }

    private func sendNextPollIfIdleOnQueue() {
        guard userWantsConnection,
              isCurrentGenerationConnectedOnQueue(),
              let session,
              session.isAuthenticated,
              inFlight == nil,
              handshakePhase == .authenticated else { return }

        // Enforce minimum inter-frame gap after any fire-and-forget (`writeWithoutResponse`) TFT frame
        // so consecutive writes (e.g. `0x06/0xF7` followed immediately by `0x71`) never collide back-to-back.
        let now = ProcessInfo.processInfo.systemUptime
        let elapsedSinceFireAndForget = now - lastFireAndForgetTxUptime
        if elapsedSinceFireAndForget >= 0 && elapsedSinceFireAndForget < timing.pollIntervalSec {
            scheduleNextPollOnQueue(delayOverride: timing.pollIntervalSec - elapsedSinceFireAndForget)
            return
        }

        let isTFTDeferred = tftBootGuard.remainingDelay(now: now) > 0

        // Priority 1: Whitelisted TFT projection commands (`0x23:0x71`) execute strictly serialized
        // ahead of normal telemetry polling so `txCounter` stays monotonic with zero race.
        // `.start` commands are held until the vehicle boot settle window completes; `.stop`/`.keepaliveReply`/`.exitAck` never block.
        if let readyIdx = pendingProjectionCommands.firstIndex(where: { item in
            if case .start = item.command { return !isTFTDeferred }
            return true
        }) {
            let pending = pendingProjectionCommands.remove(at: readyIdx)
            sendProjectionCommandOnQueue(pending, session: session)
            return
        }

        // Priority 2: Whitelisted 5-inch / 7-inch TFT overlay font color (`0x23:0x06 idx=0xF7`, `writeNR`).
        if !isTFTDeferred, let pending = pendingTFTNaviTheme {
            pendingTFTNaviTheme = nil
            sendTFTNaviThemeOnQueue(pending.appearance, session: session)
            return
        }

        if isTFTDeferred && (!pendingProjectionCommands.isEmpty || pendingTFTNaviTheme != nil) {
            scheduleTFTBootFlushIfNeededOnQueue(now: now)
        }

        guard let nextField = selectNextField(now: now) else {
            // All fields currently cooling down -> retry shortly
            scheduleNextPollOnQueue()
            return
        }
        var spec = activeProfile.spec(for: nextField)
        var voltageScale = activeProfile.voltageScale
        var voltageLabel: String?
        var voltageCandIdx: Int?
        if nextField == .voltage {
            let candidates = activeProfile.voltageProbeCandidates
            if !candidates.isEmpty {
                let idx = min(lockedVoltageCandidateIndex ?? voltageProbeIndex, candidates.count - 1)
                let chosen = candidates[idx]
                spec = chosen.spec
                voltageScale = chosen.scale
                voltageLabel = chosen.label
                voltageCandIdx = idx
            }
        }

        do {
            let (wire, ctr) = try session.makeReadRegisterFrame(
                board: spec.board,
                register: spec.register,
                readLength: spec.length
            )
            inFlight = .telemetryRead(InFlightRequest(
                field: nextField,
                spec: spec,
                counter: ctr,
                sentAt: now,
                voltageScale: voltageScale,
                voltageLabel: voltageLabel,
                voltageCandidateIndex: voltageCandIdx
            ))
            transport.writeWithoutResponse(wire)
            scheduleTimeout(seconds: timing.requestTimeoutSec) { [weak self] in
                self?.handleRequestTimeoutOnQueue(expectedCounter: ctr)
            }
        } catch {
            emitLog("构造只读帧失败（\(nextField.displayName)）：\(error.localizedDescription)")
            forceReconnectOnQueue(reason: "蓝牙通信异常")
        }
    }

    // MARK: - Opt-in Whitelisted TFT Projection (`0x23:0x71`) Serial Handlers

    private func enqueueProjectionCommandOnQueue(
        _ command: NinebotTFTProjectionCommand,
        front: Bool,
        attempt: Int,
        maxAttempts: Int
    ) {
        switch command {
        case .start:
            pendingProjectionCommands.removeAll { item in
                if case .start = item.command { return true }
                if case .stop = item.command { return true }
                return false
            }
        case .stop:
            pendingProjectionCommands.removeAll { item in
                if case .start = item.command { return true }
                if case .stop = item.command { return true }
                return false
            }
        case .keepaliveReply:
            pendingProjectionCommands.removeAll { $0.command == .keepaliveReply }
        case .exitAck:
            pendingProjectionCommands.removeAll { $0.command == .exitAck }
        }
        let item = PendingProjectionCommand(
            command: command,
            attempt: attempt,
            maxAttempts: maxAttempts,
            sessionEpoch: tftProjectionSessionEpoch
        )
        if front {
            pendingProjectionCommands.insert(item, at: 0)
        } else {
            pendingProjectionCommands.append(item)
        }
        sendNextPollIfIdleOnQueue()
    }

    private func sendProjectionCommandOnQueue(
        _ pending: PendingProjectionCommand,
        session: NinebotReadOnlySessionProtocol
    ) {
        let tftBoard = activeProfile.tftBoard
        do {
            let (wire, ctr) = try session.makeTFTProjectionFrame(tftBoard: tftBoard, command: pending.command)
            let dataDesc = pending.command.payloadBytes.isEmpty
                ? "<空>"
                : pending.command.payloadBytes.map { String(format: "%02X", $0) }.joined(separator: " ")
            emitLog(String(
                format: "TX TFT 0x71 %@：3E -> 0x%02X cmd=0x71 idx=0x%02X data=%@ (ctr=%u)",
                pending.command.logDescription, tftBoard, pending.command.indexByte, dataDesc, ctr
            ))

            if pending.command.expectsAck {
                let now = ProcessInfo.processInfo.systemUptime
                inFlight = .projectionCommand(InFlightProjectionCommand(
                    command: pending.command,
                    tftBoard: tftBoard,
                    counter: ctr,
                    attempt: pending.attempt,
                    maxAttempts: pending.maxAttempts,
                    sentAt: now,
                    sessionEpoch: pending.sessionEpoch
                ))
                switch pending.command {
                case .start(let mode):
                    activeProjectionMode = mode
                    stateLock.withLock {
                        _tftProjectionStats.startAttempts += 1
                        _tftProjectionStats.lastEventSummary = "已发开屏(\(mode.shortName) 第\(pending.attempt)/\(pending.maxAttempts)次)"
                    }
                    setTFTProjectionState(.starting(mode: mode, attempt: pending.attempt, maxAttempts: pending.maxAttempts))
                case .stop:
                    stateLock.withLock {
                        _tftProjectionStats.lastEventSummary = "已发优雅退屏(0x00)"
                    }
                    setTFTProjectionState(.stopping)
                case .keepaliveReply, .exitAck:
                    break
                }
                transport.writeWithoutResponse(wire)
                scheduleTimeout(seconds: timing.tftCommandTimeoutSec) { [weak self] in
                    self?.handleProjectionTimeoutOnQueue(expectedCounter: ctr)
                }
            } else {
                // Scooter does not send an ACK for our replies (`0x30` keepalive reply / `0xFF` exit ACK)
                transport.writeWithoutResponse(wire)
                lastFireAndForgetTxUptime = ProcessInfo.processInfo.systemUptime
                switch pending.command {
                case .keepaliveReply:
                    activeSessionKeepaliveReplies += 1
                    stateLock.withLock {
                        _tftProjectionStats.keepaliveRepliesSent += 1
                        _tftProjectionStats.lastEventSummary = "已回 0x71/0x30 探活应答 [01]（累计 \(_tftProjectionStats.keepaliveRepliesSent) 次）"
                    }
                    if let mode = activeProjectionMode {
                        setTFTProjectionState(.active(mode: mode, keepaliveReplies: activeSessionKeepaliveReplies))
                    }
                case .exitAck:
                    stateLock.withLock {
                        _tftProjectionStats.exitAcksSent += 1
                        _tftProjectionStats.lastEventSummary = "已回 0x71/0xFF 空载荷退出 ACK"
                    }
                case .start, .stop:
                    break
                }
                scheduleNextPollOnQueue()
            }
        } catch {
            emitLog("发送 TFT 0x71 指令被拦截或失败：\(error.localizedDescription)")
            if case .start = pending.command {
                setTFTProjectionState(.noAckFallback(message: "自动开屏未生效，已继续普通投屏"))
            }
            scheduleNextPollOnQueue()
        }
    }

    private func sendTFTNaviThemeOnQueue(
        _ appearance: NinebotTFTNaviThemeAppearance,
        session: NinebotReadOnlySessionProtocol
    ) {
        let gen = activeConnectionGeneration
        // Check authorization before encrypting or consuming txCounter (no callbacks between check and write).
        guard userWantsConnection,
              session.isAuthenticated,
              stateLock.withLock({ _isConnectionRequested && _connectionGeneration == gen && _desiredTFTNaviTheme == appearance }) else {
            scheduleNextPollOnQueue()
            return
        }
        let tftBoard = activeProfile.tftBoard
        guard tftBoard == 0x23 else {
            emitLog(String(format: "安全拦截：TFT 仪表字体颜色仅允许目标板址 0x23，已跳过自定义板址 0x%02X", tftBoard))
            scheduleNextPollOnQueue()
            return
        }
        do {
            let (wire, ctr) = try session.makeTFTNaviThemeFrame(tftBoard: tftBoard, appearance: appearance)
            // Final lock check immediately prior to transport handoff (emitLog runs strictly AFTER write).
            let stillAuthorizedBeforeWrite = stateLock.withLock {
                _isConnectionRequested && _connectionGeneration == gen && _desiredTFTNaviTheme == appearance
            }
            guard stillAuthorizedBeforeWrite else {
                scheduleNextPollOnQueue()
                return
            }
            transport.writeWithoutResponse(wire)
            lastFireAndForgetTxUptime = ProcessInfo.processInfo.systemUptime
            stateLock.withLock {
                _tftNaviThemeStats.sentCount += 1
                _tftNaviThemeStats.lastSentAppearance = appearance
                _tftNaviThemeStats.lastEventSummary = "已提交\(appearance.displayName)（累计 \(_tftNaviThemeStats.sentCount) 次）"
            }
            let dataDesc = appearance.payloadBytes.map { String(format: "%02X", $0) }.joined(separator: " ")
            emitLog(String(
                format: "TX TFT 0x06 %@：3E -> 0x%02X cmd=0x06 idx=0xF7 data=%@ (ctr=%u)",
                appearance.logDescription, tftBoard, dataDesc, ctr
            ))
        } catch {
            emitLog("发送 TFT 0x06/0xF7 昼夜字色指令被拦截或失败：\(error.localizedDescription)")
        }
        scheduleNextPollOnQueue()
    }

    private func handleTFTProjectionFrameOnQueue(_ resp: NinebotRegisterResponse) {
        let hexStr = formatHex(resp.payload)
        switch resp.register {
        case 0x00:
            emitLog(String(
                format: "RX TFT 0x71 ACK：0x%02X -> 3E cmd=0x71 idx=0x00 data=%@ (ctr=%u)",
                resp.sourceBoard, hexStr, resp.counter
            ))
            stateLock.withLock {
                _tftProjectionStats.acksReceived += 1
            }
            if case .projectionCommand(let proj) = inFlight, proj.command.indexByte == 0x00 {
                cancelTimeoutTimer()
                inFlight = nil
                consecutiveTimeouts = 0
                let rttMs = max(0, (ProcessInfo.processInfo.systemUptime - proj.sentAt) * 1000.0)
                switch proj.command {
                case .start(let mode):
                    guard proj.sessionEpoch == tftProjectionSessionEpoch else {
                        emitLog("忽略已取消会话的延迟 TFT 0x71 开屏应答（即将发送退屏）")
                        break
                    }
                    tftRetryWorkItem?.cancel()
                    tftRetryWorkItem = nil
                    dashboardExitedProjection = false
                    activeProjectionMode = mode
                    activeSessionKeepaliveReplies = 0
                    stateLock.withLock {
                        _tftProjectionStats.lastEventSummary = String(format: "0x23 毫秒级开屏应答 (%.0fms · data=%@)", rttMs, hexStr)
                    }
                    setTFTProjectionState(.active(mode: mode, keepaliveReplies: 0))
                    emitLog(String(format: "✅ TFT 开屏成功（%@，%.0f ms 收到 0x23 加密应答 data=%@）", mode.shortName, rttMs, hexStr))
                    if let appearance = stateLock.withLock({ _desiredTFTNaviTheme }) {
                        pendingTFTNaviTheme = PendingTFTNaviTheme(appearance: appearance, isPostOpenRefresh: true)
                        emitLog("0x71 开屏成功，已排队补发 TFT 仪表字体颜色（\(appearance.displayName)）")
                    }
                case .stop:
                    tftRetryWorkItem?.cancel()
                    tftRetryWorkItem = nil
                    activeProjectionMode = nil
                    activeSessionKeepaliveReplies = 0
                    stateLock.withLock {
                        _tftProjectionStats.lastEventSummary = String(format: "0x23 优雅退屏应答 (%.0fms)", rttMs)
                    }
                    setTFTProjectionState(.idle)
                    emitLog(String(format: "✅ TFT 优雅退屏成功（%.0f ms 收到 0x23 加密应答 data=%@）", rttMs, hexStr))
                case .keepaliveReply, .exitAck:
                    break
                }
                scheduleNextPollOnQueue()
            } else if tftProjectionEnabled && !dashboardExitedProjection {
                // Late ACK arrived during retry gap (`.starting`) or after fallback (`.noAckFallback`) ->
                // promote state cleanly, cancel retries (`attempt > 1`) WITHOUT deleting a newer user-requested `attempt == 1` start,
                // and queue post-open font color refresh.
                let curState = stateLock.withLock { _tftProjectionState }
                let awaitingStartAck: Bool = {
                    switch curState {
                    case .starting, .noAckFallback: return true
                    default: return false
                    }
                }()
                if awaitingStartAck && activeProjectionMode != nil {
                    tftRetryWorkItem?.cancel()
                    tftRetryWorkItem = nil
                    pendingProjectionCommands.removeAll { item in
                        if case .start = item.command, item.attempt > 1 { return true }
                        return false
                    }
                    let mode = activeProjectionMode ?? tftProjectionDefaultMode
                    activeProjectionMode = mode
                    setTFTProjectionState(.active(mode: mode, keepaliveReplies: activeSessionKeepaliveReplies))
                    emitLog("✅ 收到延迟到达的 0x23:0x71 开屏应答，TFT 投屏状态已更新为激活")
                    if let appearance = stateLock.withLock({ _desiredTFTNaviTheme }) {
                        pendingTFTNaviTheme = PendingTFTNaviTheme(appearance: appearance, isPostOpenRefresh: true)
                        emitLog("0x71 延迟开屏应答生效，已排队补发 TFT 仪表字体颜色（\(appearance.displayName)）")
                        if inFlight == nil {
                            scheduleNextPollOnQueue()
                        }
                    }
                }
            }

        case 0x30:
            emitLog(String(
                format: "RX TFT 0x71 探活询问：0x%02X -> 3E cmd=0x71 idx=0x30 data=%@ (ctr=%u)",
                resp.sourceBoard, hexStr, resp.counter
            ))
            stateLock.withLock {
                _tftProjectionStats.keepaliveInquiriesReceived += 1
            }
            if tftProjectionEnabled && !dashboardExitedProjection {
                enqueueProjectionCommandOnQueue(.keepaliveReply, front: true, attempt: 1, maxAttempts: 1)
            }

        case 0xFF:
            emitLog(String(
                format: "RX TFT 0x71 车机退出通知：0x%02X -> 3E cmd=0x71 idx=0xFF data=%@ (ctr=%u)",
                resp.sourceBoard, hexStr, resp.counter
            ))
            stateLock.withLock {
                _tftProjectionStats.dashboardExitsReceived += 1
            }
            if resp.payload.isEmpty || resp.payload.first == 0x00 {
                tftRetryWorkItem?.cancel()
                tftRetryWorkItem = nil
                pendingProjectionCommands.removeAll { pending in
                    if case .start = pending.command { return true }
                    return false
                }
                // Drop any queued post-open font color refresh belonging to the exited projection session
                // while preserving an explicit/manual user sync and retaining `_desiredTFTNaviTheme` for the next session.
                if pendingTFTNaviTheme?.isPostOpenRefresh == true {
                    pendingTFTNaviTheme = nil
                }
                var clearedInFlight = false
                if case .projectionCommand(let proj) = inFlight, case .start = proj.command {
                    cancelTimeoutTimer()
                    inFlight = nil
                    clearedInFlight = true
                }
                dashboardExitedProjection = true
                tftProjectionSessionEpoch &+= 1
                activeProjectionMode = nil
                activeSessionKeepaliveReplies = 0
                setTFTProjectionState(.dashboardExited)
                if tftProjectionEnabled {
                    enqueueProjectionCommandOnQueue(.exitAck, front: true, attempt: 1, maxAttempts: 1)
                } else if clearedInFlight {
                    scheduleNextPollOnQueue()
                }
                onTFTDashboardExited?()
            }

        default:
            emitLog(String(
                format: "RX TFT 0x71 通知：0x%02X -> 3E cmd=0x71 idx=0x%02X data=%@ (ctr=%u)",
                resp.sourceBoard, resp.register, hexStr, resp.counter
            ))
        }
    }

    private func handleProjectionTimeoutOnQueue(expectedCounter: UInt32) {
        guard case .projectionCommand(let proj) = inFlight, proj.counter == expectedCounter else { return }
        inFlight = nil
        // Never increment `consecutiveTimeouts` so an unresponsive/locked TFT board can never drop BLE telemetry.
        switch proj.command {
        case .start(let mode):
            guard proj.sessionEpoch == tftProjectionSessionEpoch else {
                // This start was already cancelled/stopped while in-flight; never schedule a retry or overwrite state.
                break
            }
            if proj.attempt < proj.maxAttempts && tftProjectionEnabled && !dashboardExitedProjection {
                emitLog(String(
                    format: "⚠️ TFT 0x23:0x71 开屏应答超时（第 %d/%d 次），%.1fs 后重试（期间正常轮询车速/电量）",
                    proj.attempt, proj.maxAttempts, timing.tftRetryDelaySec
                ))
                tftRetryWorkItem?.cancel()
                let nextAttempt = proj.attempt + 1
                let expectedEpoch = proj.sessionEpoch
                let retry = DispatchWorkItem { [weak self] in
                    guard let self,
                          self.tftProjectionSessionEpoch == expectedEpoch,
                          self.userWantsConnection,
                          self.session?.isAuthenticated == true,
                          self.tftProjectionEnabled,
                          !self.dashboardExitedProjection else { return }
                    self.enqueueProjectionCommandOnQueue(
                        .start(mode),
                        front: false,
                        attempt: nextAttempt,
                        maxAttempts: proj.maxAttempts
                    )
                }
                tftRetryWorkItem = retry
                queue.asyncAfter(deadline: .now() + timing.tftRetryDelaySec, execute: retry)
            } else {
                let uiMsg = "自动开屏暂无回应（可能未开机或车型不支持），已继续正常投屏"
                stateLock.withLock {
                    _tftProjectionStats.lastEventSummary = "开屏 \(proj.maxAttempts) 次无应答，已回退纯 UDP"
                }
                setTFTProjectionState(.noAckFallback(message: uiMsg))
                emitLog("⚠️ 0x23:0x71 无应答（可能锁车未开机或固件不支持，已继续纯 UDP 推流）")
                if let appearance = stateLock.withLock({ _desiredTFTNaviTheme }) {
                    pendingTFTNaviTheme = PendingTFTNaviTheme(appearance: appearance, isPostOpenRefresh: true)
                }
            }
        case .stop:
            activeProjectionMode = nil
            activeSessionKeepaliveReplies = 0
            setTFTProjectionState(.idle)
            emitLog("⚠️ TFT 0x23:0x71 优雅退屏应答超时（仪表可能已退屏）")
        case .keepaliveReply, .exitAck:
            break
        }
        scheduleNextPollOnQueue()
    }

    private func hasReadyTFTWritesOnQueue(now: TimeInterval) -> Bool {
        let deferred = tftBootGuard.remainingDelay(now: now) > 0
        if pendingProjectionCommands.contains(where: { item in
            if case .start = item.command { return !deferred }
            return true
        }) {
            return true
        }
        return pendingTFTNaviTheme != nil && !deferred
    }

    private func handleObservedPowerStateOnQueue(isOn: Bool, now: TimeInterval) {
        switch tftBootGuard.observeVehiclePowerState(isOn: isOn, now: now) {
        case .booted:
            let wait = tftBootGuard.remainingDelay(now: now)
            if wait > 0.01 {
                emitLog(String(
                    format: "检测到车辆开机，TFT 0x23 写指令静默保护 %.1fs（等待车机完成启动）",
                    wait
                ))
                if !pendingProjectionCommands.isEmpty || pendingTFTNaviTheme != nil {
                    scheduleTFTBootFlushIfNeededOnQueue(now: now)
                }
            }
        case .poweredOff:
            let hadPendingStart = pendingProjectionCommands.contains { item in
                if case .start = item.command { return true }
                return false
            }
            let hadRetry = tftRetryWorkItem != nil
            if hadPendingStart || hadRetry {
                tftProjectionSessionEpoch &+= 1
                tftRetryWorkItem?.cancel()
                tftRetryWorkItem = nil
                pendingProjectionCommands.removeAll { item in
                    if case .start = item.command { return true }
                    return false
                }
                emitLog("检测到车辆关机/锁车，已取消待下发的 0x23:0x71 开屏指令")
            }
            if pendingTFTNaviTheme?.isPostOpenRefresh == true {
                pendingTFTNaviTheme = nil
            }
            if pendingProjectionCommands.isEmpty && pendingTFTNaviTheme == nil {
                tftBootDeferWorkItem?.cancel()
                tftBootDeferWorkItem = nil
                tftBootDeferScheduledUntil = -.infinity
            }
        case .initialPowerOn, .unchanged:
            break
        }
    }

    private func scheduleTFTBootFlushIfNeededOnQueue(now: TimeInterval) {
        let remaining = tftBootGuard.remainingDelay(now: now)
        guard remaining > 0 else { return }
        let targetUntil = tftBootGuard.bootReadyAtUptime
        if tftBootDeferWorkItem != nil && abs(tftBootDeferScheduledUntil - targetUntil) <= 0.02 {
            return
        }
        tftBootDeferWorkItem?.cancel()
        tftBootDeferScheduledUntil = targetUntil
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.tftBootDeferWorkItem = nil
            self.tftBootDeferScheduledUntil = -.infinity
            guard self.userWantsConnection,
                  self.isCurrentGenerationConnectedOnQueue(),
                  self.session?.isAuthenticated == true else { return }
            if self.inFlight == nil {
                self.nextPollWorkItem?.cancel()
                self.nextPollWorkItem = nil
                self.sendNextPollIfIdleOnQueue()
            }
        }
        tftBootDeferWorkItem = item
        queue.asyncAfter(deadline: .now() + remaining + 0.015, execute: item)
    }

    private func resetTFTProjectionSessionOnQueue() {
        tftProjectionSessionEpoch &+= 1
        tftRetryWorkItem?.cancel()
        tftRetryWorkItem = nil
        tftBootDeferWorkItem?.cancel()
        tftBootDeferWorkItem = nil
        tftBootDeferScheduledUntil = -.infinity
        pendingProjectionCommands.removeAll()
        pendingTFTNaviTheme = nil
        lastFireAndForgetTxUptime = -.infinity
        dashboardExitedProjection = false
        activeProjectionMode = nil
        activeSessionKeepaliveReplies = 0
        if stateLock.withLock({ _tftProjectionState }) != .idle {
            setTFTProjectionState(.idle)
        }
    }

    private func setTFTProjectionState(_ newState: NinebotTFTProjectionState) {
        stateLock.withLock { _tftProjectionState = newState }
        onTFTProjectionStateChanged?(newState)
    }

    private func formatHex(_ data: Data) -> String {
        guard !data.isEmpty else { return "<空>" }
        return data.map { String(format: "%02X", $0) }.joined(separator: " ")
    }

    private func isFieldReadyOnQueue(_ field: NinebotTelemetryField, now: TimeInterval) -> Bool {
        let spec = activeProfile.spec(for: field)
        guard spec.enabled else { return false }
        if let until = perFieldCooldownUntil[field], now < until { return false }
        return true
    }

    private func yieldGearPollIntervalOnQueue(now: TimeInterval) -> TimeInterval {
        let baseYieldInterval = max(timing.pollIntervalSec, timing.externalControllerYieldPollIntervalSec)
        let inShiftBurst = lastGearChangeUptime > 0 && (now - lastGearChangeUptime) < 3.0
        let target: TimeInterval = (everSucceededFields.contains(.gear) && (gearPollingMode == .fast || inShiftBurst))
            ? 0.25
            : 0.45
        return max(timing.pollIntervalSec, min(baseYieldInterval, target))
    }

    private func selectNextField(now: TimeInterval) -> NinebotTelemetryField? {
        func isReady(_ field: NinebotTelemetryField) -> Bool {
            isFieldReadyOnQueue(field, now: now)
        }

        if backgroundStandbyMode {
            // Scheme A low-power background standby: poll power/lock status registers so auto-cast
            // on vehicle power-on still triggers within ~2s with minimal radio wakeups.
            // If DIS (0x01:0xB2) has not yet been confirmed on this scooter, alternate DIS & VCU
            // mainPower so models without 0x01:0xB2 hit VCU immediately instead of waiting for cooldown.
            let step = standbyPollStep
            standbyPollStep &+= 1
            let standbyOrder: [NinebotTelemetryField]
            if everSucceededFields.contains(.disStatus) {
                standbyOrder = (step % 6 == 5)
                    ? [.battery, .disStatus, .mainPower]
                    : [.disStatus, .mainPower, .battery]
            } else {
                standbyOrder = (step % 2 == 0)
                    ? [.disStatus, .mainPower, .battery]
                    : [.mainPower, .disStatus, .battery]
            }
            for candidate in standbyOrder where isReady(candidate) {
                return candidate
            }
            return nil
        }

        if externalControllerYieldMode {
            // Yield BLE radio airtime to the external motor controller: skip high-frequency
            // speed/power and controller-owned trip reads while fairly cycling essential vehicle
            // metadata (DIS lock/power, battery, voltage, factory TPMS, range, main power) alongside
            // optional NOS / gear overlays so overlays can NEVER starve low-frequency metadata.
            func nextReadyYieldLowFreq() -> (index: Int, field: NinebotTelemetryField)? {
                for offset in 0..<yieldLowFreqOrder.count {
                    let idx = (yieldLowFreqIndex + offset) % yieldLowFreqOrder.count
                    let candidate = yieldLowFreqOrder[idx]
                    if isReady(candidate) {
                        return (idx, candidate)
                    }
                }
                return nil
            }

            let baseYieldInterval = max(timing.pollIntervalSec, timing.externalControllerYieldPollIntervalSec)
            let nosInterval = (!loggedFactoryNosDetected && consecutiveZeroNosReads >= 6)
                ? max(5.0, baseYieldInterval * 4.0)
                : max(baseYieldInterval * 2.0, timing.pollIntervalSec)
            let gearInterval = yieldGearPollIntervalOnQueue(now: now)
            let lowFreqDue = (lastYieldLowFreqUptime == 0 || (now - lastYieldLowFreqUptime) >= baseYieldInterval)

            let readyLowFreq = nextReadyYieldLowFreq()
            if yieldLastPolledOverlay && lowFreqDue, let chosen = readyLowFreq {
                yieldLastPolledOverlay = false
                lastYieldLowFreqUptime = now
                yieldLowFreqIndex = (chosen.index + 1) % yieldLowFreqOrder.count
                pollsSinceLastLowFreq = 0
                return chosen.field
            }
            let nosDue = nitroPollingEnabled && isReady(.nos) && (lastNosPollUptime == 0 || now - lastNosPollUptime >= nosInterval)
            let gearDue = gearPollingMode != .off && isReady(.gear) && (lastGearPollUptime == 0 || now - lastGearPollUptime >= gearInterval)
            if nosDue && gearDue {
                if lastGearPollUptime < lastNosPollUptime {
                    lastGearPollUptime = now
                    yieldLastPolledOverlay = true
                    return .gear
                } else {
                    lastNosPollUptime = now
                    yieldLastPolledOverlay = true
                    return .nos
                }
            } else if nosDue {
                lastNosPollUptime = now
                yieldLastPolledOverlay = true
                return .nos
            } else if gearDue {
                lastGearPollUptime = now
                yieldLastPolledOverlay = true
                return .gear
            }
            if let chosen = readyLowFreq {
                yieldLastPolledOverlay = false
                lastYieldLowFreqUptime = now
                yieldLowFreqIndex = (chosen.index + 1) % yieldLowFreqOrder.count
                pollsSinceLastLowFreq = 0
                return chosen.field
            }
            return nil
        }

        // Anti-stall speed priority: if speed hasn't refreshed in >= 300 ms (e.g. right after
        // connecting or after any non-speed register timeout), ALWAYS read speed next so
        // unsupported/slow registers can never starve real-time speed back-to-back.
        if isReady(.speed) && (lastSpeedSuccessUptime == 0 || now - lastSpeedSuccessUptime >= 0.30) {
            highFreqStep = 1
            pollsSinceLastLowFreq += 1
            return .speed
        }

        // Reserve one low-frequency turn after eight high-frequency reads.
        // Speed recovery stays first, but due NOS or gear reads must not delay this turn.
        if pollsSinceLastLowFreq >= 8 {
            // Fast-track remaining voltage fallback probe candidates without starving speed/power
            if lockedVoltageCandidateIndex == nil && voltageProbeIndex > 0 && isReady(.voltage) {
                pollsSinceLastLowFreq = 0
                return .voltage
            }
            for offset in 0..<lowFreqOrder.count {
                let idx = (lowFreqIndex + offset) % lowFreqOrder.count
                let candidate = lowFreqOrder[idx]
                if isReady(candidate) {
                    lowFreqIndex = (idx + 1) % lowFreqOrder.count
                    pollsSinceLastLowFreq = 0
                    return candidate
                }
            }
        }

        // Smart factory NOS (`DIS 0x01:0x5E`) polling when global Nitro is enabled:
        // - Active NOS vehicles poll every ~0.42s (~2.4 Hz) to catch real-time `nos_value` decay;
        // - Non-NOS vehicles returning `0x0000` >= 6 times automatically demote to a gentle 5.0s check.
        if nitroPollingEnabled && isReady(.nos) {
            let nosInterval = (!loggedFactoryNosDetected && consecutiveZeroNosReads >= 6) ? 5.0 : 0.42
            if lastNosPollUptime == 0 || (now - lastNosPollUptime) >= nosInterval {
                lastNosPollUptime = now
                pollsSinceLastLowFreq += 1
                return .nos
            }
        }

        // Demand-driven adaptive gear polling (`DIS 0x01:0x09`):
        // - `.off` (default for non-gear themes): 0 BLE reads!
        // - `.standard`: ~0.42s (~2.3 Hz) + 3.0s post-shift burst (0.15s stationary / 0.20s riding);
        // - `.fast` (gear-FX themes like `gearshift`): 0.15s stationary / 0.20s riding (~3.5–5.5 Hz).
        // Speed anti-stall priority (>= 0.30s) always runs ahead of `.gear`; unsupported scooters enter exponential cooldown (15s..300s).
        if gearPollingMode != .off,
           isReady(.gear),
           (everSucceededFields.contains(.gear) || everSucceededFields.contains(.speed) || pollsSinceLastLowFreq >= 3) {
            let inShiftBurst = lastGearChangeUptime > 0 && (now - lastGearChangeUptime) < 3.0
            let gearInterval: TimeInterval
            if everSucceededFields.contains(.gear) && (gearPollingMode == .fast || inShiftBurst) {
                gearInterval = lastKnownSpeedKmh < 0.5 ? 0.15 : 0.20
            } else {
                gearInterval = 0.42
            }
            if lastGearPollUptime == 0 || (now - lastGearPollUptime) >= gearInterval {
                lastGearPollUptime = now
                pollsSinceLastLowFreq += 1
                return .gear
            }
        }

        // 2:1 speed:power ratio boosts live speed polling (~6.3 Hz vs ~4.6 Hz) without increasing total BLE radio traffic.
        let highOrder: [NinebotTelemetryField] = (highFreqStep % 3 != 2) ? [.speed, .power] : [.power, .speed]
        highFreqStep &+= 1
        pollsSinceLastLowFreq += 1
        for candidate in highOrder where isReady(candidate) {
            return candidate
        }

        // Fallback to any ready low-frequency field if both high-frequency fields are disabled/cooling
        for offset in 0..<lowFreqOrder.count {
            let idx = (lowFreqIndex + offset) % lowFreqOrder.count
            let candidate = lowFreqOrder[idx]
            if isReady(candidate) {
                lowFreqIndex = (idx + 1) % lowFreqOrder.count
                pollsSinceLastLowFreq = 0
                return candidate
            }
        }
        return nil
    }

    // MARK: - Timeout & Reconnect Handling

    private func handleAuthTimeoutOnQueue() {
        guard handshakePhase == .awaitingShortHandshake ||
              handshakePhase == .awaitingPreComm ||
              handshakePhase == .awaitingAuth else { return }
        let timedOutPhase = handshakePhase
        if timedOutPhase == .awaitingShortHandshake {
            handshakePhase = .idle
            consecutiveShortHandshakeTimeouts += 1
            if beginSameLinkV2FallbackOnQueue(.afterShortTimeout, reason: "0x60/0x05 握手无应答，尝试 0x5B/0x5D 兼容握手", diagSuffix: "") {
                return
            }
            emitLog("0x60/0x05 握手应答超时，准备断连重连")
            forceReconnectOnQueue(reason: "认证超时")
            return
        }
        let stage = timedOutPhase == .awaitingPreComm ? "0x5B 预通信" : "0x5D 认证"
        handshakePhase = .idle

        // Some dashboards only answer V2 on a link that has not seen a short-frame probe.
        if timedOutPhase == .awaitingPreComm, v2Fallback == .afterShortRejection,
           activeCredentialSource == .manualOffline, let creds = activeCredentials,
           creds.issuedAtEpochSec == nil, creds.validityDurationRaw == nil, creds.refreshWindowMinutes == nil {
            v2Fallback = .retryOnNextLink
            emitLog("短帧未通过且同链 0x5B 无应答，下一条连接将直接重试 V2")
        }

        if timedOutPhase == .awaitingAuth && (credentialCandidates.count > 1 || shortHandshakeExplicitlyRejected) {
            consecutiveAuthTimeouts += 1
            // When 0x5B already succeeded on the live BLE link, a silent 0x5D drop means the scooter's
            // AES-CCM MAC verification rejected the current candidate key.
            if activeCandidateIndex + 1 < credentialCandidates.count {
                if tryAdvanceCredentialCandidateOnQueue(reason: "验证无应答", diagSuffix: "") {
                    return
                }
            } else if consecutiveAuthTimeouts >= 2 {
                userWantsConnection = false
                clearConnectionRequestIfCurrentGenerationOnQueue()
                cancelTimers()
                let msg = keyInvalidMessageForExhaustedCandidatesOnQueue()
                setActiveCredentialSource(nil)
                setActiveProtocolKind(nil)
                setState(.keyInvalid(message: msg))
                emitLog("V2 0x5D 认证连续无应答（第 \(consecutiveAuthTimeouts) 次），所有候选密钥均未通过验证，已停止自动重连")
                transport.disconnect()
                return
            }
        }

        emitLog("V2 \(stage)应答超时（\(String(format: "%.1fs", timing.authTimeoutSec))），准备断连重连")
        forceReconnectOnQueue(reason: "认证超时")
    }

    private func handleRequestTimeoutOnQueue(expectedCounter: UInt32) {
        guard case .telemetryRead(let current) = inFlight, current.counter == expectedCounter else { return }
        inFlight = nil
        stateLock.withLock { _failedReads += 1 }

        // While auto-probing optional voltage registers (e.g. BMS 0x07/0x06/0x05 on bikes without BMS),
        // an unsupported board timeout should smoothly advance to the next candidate without tripping
        // global link-loss reconnect!
        if current.field == .voltage && lockedVoltageCandidateIndex == nil {
            let candidates = activeProfile.voltageProbeCandidates
            if voltageProbeIndex + 1 < candidates.count {
                advanceVoltageProbeCandidateOnQueue(reason: "无应答")
                scheduleNextPollOnQueue()
                return
            }
        }

        consecutiveTimeouts += 1

        let fieldFails = (perFieldFailCounts[current.field] ?? 0) + 1
        perFieldFailCounts[current.field] = fieldFails

        // Never put `.speed` on long cooldown once it has already worked on this vehicle:
        // transient timeouts under 2.4GHz Wi-Fi+BLE coexistence should retry immediately,
        // while truly dead links still reconnect via `consecutiveTimeouts >= maxConsecutiveTimeouts`.
        var degradedSnap: VehicleBLETelemetry?
        if current.field == .speed && everSucceededFields.contains(.speed) {
            if fieldFails == 2 {
                emitLog("实时车速寄存器偶发超时，保持高优先重试（不降级冷却）")
            }
        } else if current.field == .tirePressure {
            let cooldown: TimeInterval
            let shouldClear: Bool
            if hasEverReceivedTireSamples {
                if fieldFails == 1 {
                    cooldown = timing.tirePressureRetryCooldownSec
                    shouldClear = false
                } else {
                    let expPower = Double(min(fieldFails - 2, 2))
                    cooldown = min(60.0, timing.registerCooldownSec * pow(2.0, expPower))
                    shouldClear = fieldFails >= 3
                }
            } else {
                if fieldFails == 1 {
                    cooldown = timing.registerCooldownSec
                } else if fieldFails == 2 {
                    cooldown = max(60.0, timing.registerCooldownSec)
                } else {
                    cooldown = min(timing.maxRegisterCooldownSec, 300.0)
                }
                shouldClear = true
            }
            perFieldCooldownUntil[.tirePressure] = ProcessInfo.processInfo.systemUptime + cooldown
            if shouldClear {
                degradedSnap = stateLock.withLock {
                    _telemetry.clearField(.tirePressure)
                    return _telemetry
                }
                emitLog("寄存器 \(current.field.displayName) (0x\(String(format: "%02X", current.spec.board)):0x\(String(format: "%02X", current.spec.register))) 连续超时，已降级为 -- 并冷却 \(Int(cooldown))s")
            } else {
                emitLog("原厂胎压偶发超时（第 \(fieldFails) 次），保留当前读数并在 \(Int(cooldown))s 后重试")
            }
        } else if fieldFails >= 2 {
            // Exponential cooldown backoff (e.g. 15s -> 30s -> 60s -> 120s -> 240s -> 300s)
            // so unsupported registers on a given model stop stalling the serial bus.
            let expPower = Double(min(fieldFails - 2, 5))
            let cooldown = min(timing.maxRegisterCooldownSec, timing.registerCooldownSec * pow(2.0, expPower))
            perFieldCooldownUntil[current.field] = ProcessInfo.processInfo.systemUptime + cooldown
            if current.field == .voltage {
                voltageProbeIndex = 0
                lockedVoltageCandidateIndex = nil
            }
            degradedSnap = stateLock.withLock {
                _telemetry.clearField(current.field)
                return _telemetry
            }
            emitLog("寄存器 \(current.field.displayName) (0x\(String(format: "%02X", current.spec.board)):0x\(String(format: "%02X", current.spec.register))) 连续超时，已降级为 -- 并冷却 \(Int(cooldown))s")
        }
        if let snap = degradedSnap {
            onTelemetryUpdated?(snap)
        }

        if consecutiveTimeouts >= timing.maxConsecutiveTimeouts {
            forceReconnectOnQueue(reason: "连续超时，请关闭官方「九号出行」后台")
        } else if backgroundStandbyMode && current.field == .disStatus && !everSucceededFields.contains(.disStatus) {
            // Model may not expose DIS 0x01:0xB2: immediately try VCU 0x09:0x03 instead of sleeping a full standby cycle.
            scheduleNextPollOnQueue(delayOverride: min(0.05, timing.pollIntervalSec))
        } else {
            scheduleNextPollOnQueue()
        }
    }

    private func advanceVoltageProbeCandidateOnQueue(reason: String) {
        let candidates = activeProfile.voltageProbeCandidates
        guard !candidates.isEmpty else { return }
        if lockedVoltageCandidateIndex != nil {
            lockedVoltageCandidateIndex = nil
        }
        let nextIdx = voltageProbeIndex + 1
        if nextIdx < candidates.count {
            let prevLabel = candidates[min(voltageProbeIndex, candidates.count - 1)].label
            voltageProbeIndex = nextIdx
            emitLog("电压探测：\(prevLabel) \(reason)，尝试候选 \(candidates[nextIdx].label)")
        } else {
            // All candidates exhausted -> cool down voltage field gracefully without stalling speed/power
            voltageProbeIndex = 0
            perFieldCooldownUntil[.voltage] = ProcessInfo.processInfo.systemUptime + timing.registerCooldownSec
            let cleared = stateLock.withLock { () -> VehicleBLETelemetry in
                _telemetry.clearField(.voltage)
                return _telemetry
            }
            onTelemetryUpdated?(cleared)
            emitLog("电池电压候选寄存器均未命中，冷却 \(Int(timing.registerCooldownSec))s 后重试")
        }
    }

    private func tryAdvanceCredentialCandidateOnQueue(reason: String, diagSuffix: String) -> Bool {
        guard activeCandidateIndex + 1 < credentialCandidates.count else { return false }
        let failedSource = credentialCandidates[activeCandidateIndex].source
        var nextIndex = activeCandidateIndex + 1
        while nextIndex < credentialCandidates.count {
            let nextCandidate = credentialCandidates[nextIndex]
            do {
                self.session = try self.sessionFactory(nextCandidate.credentials)
                self.activeCandidateIndex = nextIndex
                self.activeCredentials = nextCandidate.credentials
                self.setActiveCredentialSource(nextCandidate.source)
                self.setActiveProtocolKind(nextCandidate.credentials.protocolKind)
                self.consecutivePreCommMACErrors = 0
                self.consecutiveAuthMACErrors = 0
                self.consecutiveAuthTimeouts = 0
                self.v2Fallback = nil
                self.shortHandshakeExplicitlyRejected = false
                self.shortHandshakeKeyExpired = false
                self.consecutiveShortHandshakeTimeouts = 0
                self.consecutiveMACErrors = 0
                self.consecutiveTimeouts = 0
                self.reconnectAttempt = 0
                self.emitLog("\(failedSource.displayName)未通过车辆验证（\(reason)）\(diagSuffix)，自动切换尝试下一顺位：\(nextCandidate.source.displayName)（SN=\(nextCandidate.credentials.sn) · 密钥=\(nextCandidate.credentials.maskedBLEKey)）")
                self.forceReconnectOnQueue(
                    reason: "切换尝试\(nextCandidate.source.displayName)",
                    overrideDelaySec: min(0.35, timing.reconnectBaseDelaySec)
                )
                return true
            } catch {
                self.emitLog("切换候选\(nextCandidate.source.displayName)失败：\(error.localizedDescription)")
                nextIndex += 1
            }
        }
        return false
    }

    private func keyInvalidMessageForExhaustedCandidatesOnQueue() -> String {
        if credentialCandidates.count > 1 {
            return "离线凭证与本机配对密钥均与车辆不匹配，请重新配对或核对离线凭证"
        }
        if activeCredentialSource == .oneClickPaired {
            return "本机配对密钥与车辆不匹配，请重新配对或左滑删除"
        }
        if shortHandshakeKeyExpired {
            return "离线蓝牙凭证已过期或与车辆不匹配，请核对后重新导入"
        }
        return "离线蓝牙凭证与车辆不匹配，请核对后重新导入"
    }

    private func forceReconnectOnQueue(reason: String, overrideDelaySec: TimeInterval? = nil) {
        cancelTimers()
        framer.reset()
        session?.reset()
        inFlight = nil
        handshakePhase = .idle
        resetTFTProjectionSessionOnQueue()
        isReconnectingDisconnect = true
        lastSpeedSuccessUptime = 0
        speedWindowStart = 0
        speedWindowCount = 0
        yieldLastPolledOverlay = false
        lastYieldLowFreqUptime = 0
        hasEverReceivedTireSamples = false
        consecutiveEmptyTireReads = 0
        perFieldCooldownUntil.removeValue(forKey: .tirePressure)
        perFieldFailCounts[.tirePressure] = 0
        lastGearPollUptime = 0
        lastGearChangeUptime = 0
        lastKnownSpeedKmh = 0
        lastLoggedGearRaw = nil
        let cleared = stateLock.withLock { () -> VehicleBLETelemetry in
            _telemetry.clearLiveReadings()
            _measuredSpeedHz = 0
            return _telemetry
        }
        onTelemetryUpdated?(cleared)
        transport.disconnect()
        guard userWantsConnection else {
            isReconnectingDisconnect = false
            return
        }
        scheduleReconnectOnQueue(reason: reason, overrideDelaySec: overrideDelaySec)
    }

    private func scheduleReconnectOnQueue(reason: String, overrideDelaySec: TimeInterval? = nil) {
        reconnectWorkItem?.cancel()
        reconnectAttempt += 1
        let delay = overrideDelaySec ?? min(
            timing.reconnectMaxDelaySec,
            timing.reconnectBaseDelaySec * pow(2.0, Double(min(reconnectAttempt - 1, 4)))
        )
        setState(.reconnecting(attempt: reconnectAttempt, reason: reason))
        emitLog("BLE 断开（\(reason)），\(String(format: "%.1fs", delay)) 后自动重连（将重置 counter 并重新握手）")

        let item = DispatchWorkItem { [weak self] in
            guard let self, self.userWantsConnection, let creds = self.activeCredentials else { return }
            self.isReconnectingDisconnect = false
            self.setState(.connecting)
            self.transport.connect(deviceID: creds.preferredPeripheralID, snHint: creds.sn)
        }
        reconnectWorkItem = item
        queue.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func scheduleTimeout(seconds: TimeInterval, block: @escaping () -> Void) {
        timeoutWorkItem?.cancel()
        let item = DispatchWorkItem(block: block)
        timeoutWorkItem = item
        queue.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    private func cancelTimeoutTimer() {
        timeoutWorkItem?.cancel()
        timeoutWorkItem = nil
    }

    private func cancelTimers() {
        timeoutWorkItem?.cancel()
        timeoutWorkItem = nil
        nextPollWorkItem?.cancel()
        nextPollWorkItem = nil
        reconnectWorkItem?.cancel()
        reconnectWorkItem = nil
        tftRetryWorkItem?.cancel()
        tftRetryWorkItem = nil
        tftBootDeferWorkItem?.cancel()
        tftBootDeferWorkItem = nil
        tftBootDeferScheduledUntil = -.infinity
    }

    private func setState(_ newState: NinebotBLEConnectionState) {
        stateLock.withLock { _state = newState }
        onStateChanged?(newState)
    }

    private func setActiveCredentialSource(_ newSource: NinebotBLECredentialSource?) {
        let changed = stateLock.withLock { () -> Bool in
            guard _activeCredentialSource != newSource else { return false }
            _activeCredentialSource = newSource
            return true
        }
        if changed {
            onActiveCredentialSourceChanged?(newSource)
        }
    }

    private func setActiveProtocolKind(_ newKind: NinebotBLEProtocolKind?) {
        stateLock.withLock {
            _activeProtocolKind = newKind
        }
    }

    private func emitLog(_ msg: String) {
        onLog?(msg)
    }
}
