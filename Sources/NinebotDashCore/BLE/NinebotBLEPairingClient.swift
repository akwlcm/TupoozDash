// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation
#if canImport(Security)
import Security
#endif

// MARK: - Pairing Target & Live UI State

/// Target descriptor for an explicit, owner-confirmed Ninebot BLE one-click pairing session.
public struct NinebotBLEPairingTarget: Equatable, Sendable {
    /// Optional platform peripheral identifier (iOS CoreBluetooth UUID / Android MAC) for direct connect.
    public let deviceID: String?
    /// Exact raw BLE broadcast name (case-sensitive UTF-8; used for `0x5B`/`0x5C` key derivation).
    public let bleName: String
    /// Optional fallback SN if the vehicle's `0x5B` SN bytes are non-ASCII.
    public let fallbackSN: String?
    /// BLE board address (default `0x04`).
    public let bleBoard: UInt8
    /// Optional SN byte length extracted from `0x1F0F` manufacturer TLV advertisement.
    public let advertisedSNLength: Int?

    public init(
        deviceID: String?,
        bleName: String,
        fallbackSN: String? = nil,
        bleBoard: UInt8 = 0x04,
        advertisedSNLength: Int? = nil
    ) {
        let trimmedID = deviceID?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.deviceID = (trimmedID?.isEmpty == false) ? trimmedID : nil
        self.bleName = bleName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedFallback = fallbackSN?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        self.fallbackSN = (trimmedFallback?.isEmpty == false) ? trimmedFallback : nil
        self.bleBoard = bleBoard
        if let len = advertisedSNLength, (1...64).contains(len) {
            self.advertisedSNLength = len
        } else {
            self.advertisedSNLength = nil
        }
    }

    public var displayName: String {
        if !bleName.isEmpty { return bleName }
        return fallbackSN ?? "九号车辆"
    }
}

/// User-facing live state for Ninebot one-click BLE pairing (zero protocol jargon in UI messages).
public enum NinebotBLEPairingState: Equatable, Sendable {
    case idle
    case connecting(vehicleName: String)
    case handshaking(vehicleName: String)
    case waitingVehicleReady(vehicleName: String, message: String)
    case readyForButtonPress(vehicleName: String, remainingSeconds: Int)
    case verifying(vehicleName: String)
    case reconnecting(vehicleName: String, attempt: Int, maxAttempts: Int, message: String)
    case succeeded(credentials: NinebotBLECredentials)
    case failed(message: String)

    public var isActive: Bool {
        switch self {
        case .connecting, .handshaking, .waitingVehicleReady, .readyForButtonPress, .verifying, .reconnecting:
            return true
        case .idle, .succeeded, .failed:
            return false
        }
    }

    public var isReadyForButtonPress: Bool {
        if case .readyForButtonPress = self { return true }
        return false
    }

    public var statusText: String {
        switch self {
        case .idle:
            return "未在配对"
        case .connecting(let name):
            return "正在连接 \(name)…"
        case .handshaking:
            return "蓝牙已连接，正在与车辆握手准备配对…"
        case .waitingVehicleReady(_, let message):
            return message
        case .readyForButtonPress(_, let remaining):
            return "车机已就绪！请立即短按一下车上的 P 键确认配对（剩余 \(max(1, remaining)) 秒）"
        case .verifying:
            return "已收到按 P 键确认，正在完成最终验证…"
        case .reconnecting(_, let attempt, let maxAttempts, let message):
            return "\(message)（第 \(attempt)/\(maxAttempts) 次重试）"
        case .succeeded(let creds):
            return "配对完成（\(creds.sn)），本机安全凭证已加密保存"
        case .failed(let message):
            return message
        }
    }
}

// MARK: - Dedicated One-Click Pairing State Machine

/// Explicit, owner-confirmed Ninebot BLE one-click pairing client (`0x5B -> 0x5C -> P button -> 0x5D`).
///
/// Safety guarantees:
/// - Completely isolated from `NinebotBLETelemetryClient` (telemetry sessions NEVER send `0x5C`).
/// - Only runs when explicitly triggered by user action (`startPairing(target:)`).
/// - Generates a fresh cryptographic 32-byte key locally on-device; never writes vehicle control registers.
/// - Handles real-scooter quirks automatically:
///   - `0x5B` retries on initial connect
///   - Pre-ready `0x5C` polling while waiting for vehicle `idx=0` (~5–8s), auto-recovering if unresponsive
///   - Early P-button press / stale session MAC error detection -> clean auto-reconnect & resume
///   - 60s P-button confirmation window with once-per-ready callback for tactile haptics
///   - Post-`0x5C idx=1` disconnect resilience: automatically reconnects once and verifies the already-accepted key
///     via `0x5B -> 0x5D` without asking the rider to press P again
///   - Zero raw key or authParam bytes ever written to logs or UI messages.
public final class NinebotBLEPairingClient {
    public struct TimingConfig: Sendable {
        public var connectTimeoutSec: TimeInterval
        public var preCommRetrySec: TimeInterval
        public var maxPreCommAttempts: Int
        public var pairingProbeIntervalSec: TimeInterval
        public var maxPreReadyProbes: Int
        public var buttonConfirmTimeoutSec: TimeInterval
        public var authRetrySec: TimeInterval
        public var maxAuthAttempts: Int
        public var reconnectDelaySec: TimeInterval
        public var maxRecoveryAttempts: Int
        public var maxPostAckVerifyRecoveries: Int

        public static let standard = TimingConfig(
            connectTimeoutSec: 15.0,
            preCommRetrySec: 2.0,
            maxPreCommAttempts: 3,
            pairingProbeIntervalSec: 1.5,
            maxPreReadyProbes: 8,
            buttonConfirmTimeoutSec: 60.0,
            authRetrySec: 2.0,
            maxAuthAttempts: 3,
            reconnectDelaySec: 1.5,
            maxRecoveryAttempts: 2,
            maxPostAckVerifyRecoveries: 1
        )

        public init(
            connectTimeoutSec: TimeInterval = 15.0,
            preCommRetrySec: TimeInterval = 2.0,
            maxPreCommAttempts: Int = 3,
            pairingProbeIntervalSec: TimeInterval = 1.5,
            maxPreReadyProbes: Int = 8,
            buttonConfirmTimeoutSec: TimeInterval = 60.0,
            authRetrySec: TimeInterval = 2.0,
            maxAuthAttempts: Int = 3,
            reconnectDelaySec: TimeInterval = 1.5,
            maxRecoveryAttempts: Int = 2,
            maxPostAckVerifyRecoveries: Int = 1
        ) {
            self.connectTimeoutSec = max(0.2, connectTimeoutSec)
            self.preCommRetrySec = max(0.05, preCommRetrySec)
            self.maxPreCommAttempts = max(1, maxPreCommAttempts)
            self.pairingProbeIntervalSec = max(0.05, pairingProbeIntervalSec)
            self.maxPreReadyProbes = max(1, maxPreReadyProbes)
            self.buttonConfirmTimeoutSec = max(0.3, buttonConfirmTimeoutSec)
            self.authRetrySec = max(0.05, authRetrySec)
            self.maxAuthAttempts = max(1, maxAuthAttempts)
            self.reconnectDelaySec = max(0.05, reconnectDelaySec)
            self.maxRecoveryAttempts = max(0, maxRecoveryAttempts)
            self.maxPostAckVerifyRecoveries = max(0, maxPostAckVerifyRecoveries)
        }
    }

    private enum Phase {
        case idle
        case connecting
        case awaitingPreComm
        case pairingWaitingReady
        case pairingReadyForButton
        case verifyingAuth
        case reconnecting
    }

    private let transport: BLETransport
    private let timing: TimingConfig
    private let keyGenerator: () throws -> Data
    private let clockUptime: () -> TimeInterval
    private let queue = DispatchQueue(label: "NinebotDash.ble.pairing", qos: .userInitiated)
    private let stateLock = NSLock()

    private let framer = NinebotFrameAccumulator()
    private let cipher = NinebotV2SessionCipher()

    private var _state: NinebotBLEPairingState = .idle
    private var phase: Phase = .idle
    private var generation: UInt64 = 0
    private var requestedGeneration: UInt64 = 0
    private var activeTarget: NinebotBLEPairingTarget?
    private var resolvedDeviceID: String?
    private var candidateKey: Data?
    private var writeAcknowledged = false
    private var authParam: Data?
    private var vehicleSNBytes: Data?
    private var resolvedSNLen: Int?

    private var preCommAttempts = 0
    private var preReadyProbeCount = 0
    private var authAttempts = 0
    private var authMacErrors = 0
    private var recoveryCount = 0
    private var postAckVerifyRecoveryCount = 0
    private var buttonDeadlineUptime: TimeInterval = 0
    private var expectingIntentionalDisconnect = false

    private var stepTimer: DispatchWorkItem?
    private var countdownTimer: DispatchWorkItem?
    private var reconnectTimer: DispatchWorkItem?

    public var state: NinebotBLEPairingState {
        stateLock.withLock { _state }
    }

    /// Optional provider returning the actually connected peripheral UUID/MAC on the underlying transport.
    public var connectedDeviceIDProvider: (() -> String?)?
    public var onStateChanged: ((NinebotBLEPairingState) -> Void)?
    /// Fired exactly once each time the scooter enters `0x5C idx=0` ready state (for UI haptics).
    public var onReadyForButtonPress: (() -> Void)?
    /// Fired on verified `0x5D idx=1` completion with ready-to-save credentials.
    public var onPairingSucceeded: ((NinebotBLECredentials) -> Void)?
    public var onLog: ((String) -> Void)?

    public init(
        transport: BLETransport,
        timing: TimingConfig = .standard,
        keyGenerator: @escaping () throws -> Data = NinebotBLEPairingClient.generateRandomKey32,
        clockUptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.transport = transport
        self.timing = timing
        self.keyGenerator = keyGenerator
        self.clockUptime = clockUptime
        wireTransportCallbacks()
    }

    deinit {
        cancelPairing()
    }

    public static func generateRandomKey32() throws -> Data {
        var bytes = [UInt8](repeating: 0, count: 32)
        #if canImport(Security)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status == errSecSuccess {
            return Data(bytes)
        }
        #endif
        var rng = SystemRandomNumberGenerator()
        for i in 0..<bytes.count {
            bytes[i] = UInt8.random(in: 0...255, using: &rng)
        }
        return Data(bytes)
    }

    /// Starts an explicit one-click pairing session against the chosen Ninebot scooter.
    public func startPairing(target: NinebotBLEPairingTarget) {
        let targetGen: UInt64 = stateLock.withLock {
            requestedGeneration &+= 1
            return requestedGeneration
        }
        queue.async { [weak self] in
            guard let self else { return }
            let isLatest = self.stateLock.withLock { self.requestedGeneration == targetGen }
            guard isLatest else { return }
            self.generation = targetGen
            guard !target.bleName.isEmpty else {
                self.setState(.failed(message: "未获取到车辆蓝牙名称，请重新扫描后重试"))
                return
            }

            self.cancelAllTimersOnQueue()
            self.framer.reset()
            self.cipher.reset()

            self.activeTarget = target
            self.resolvedDeviceID = target.deviceID
            self.candidateKey = nil
            self.writeAcknowledged = false
            self.authParam = nil
            self.vehicleSNBytes = nil
            self.resolvedSNLen = target.advertisedSNLength
            self.preCommAttempts = 0
            self.preReadyProbeCount = 0
            self.authAttempts = 0
            self.authMacErrors = 0
            self.recoveryCount = 0
            self.postAckVerifyRecoveryCount = 0
            self.buttonDeadlineUptime = 0

            self.emitLog("启动九号一键蓝牙配对：target=\(target.displayName) · bleBoard=0x\(String(format: "%02X", target.bleBoard)) · advSNLen=\(target.advertisedSNLength.map(String.init) ?? "auto")")
            self.beginConnectAttemptOnQueue()
        }
    }

    /// Cancels an active pairing attempt and cleanly disconnects the BLE link.
    public func cancelPairing() {
        let cancelGen: UInt64 = stateLock.withLock {
            requestedGeneration &+= 1
            if _state.isActive {
                _state = .idle
            }
            return requestedGeneration
        }
        queue.async { [weak self] in
            guard let self else { return }
            let wasActive = self.phase != .idle
            self.cancelAllTimersOnQueue()
            let stillCurrent = self.stateLock.withLock { self.requestedGeneration == cancelGen }
            if stillCurrent {
                self.generation = cancelGen
            }
            self.phase = .idle
            self.framer.reset()
            self.cipher.reset()
            self.activeTarget = nil
            self.candidateKey = nil
            self.writeAcknowledged = false
            self.authParam = nil
            self.vehicleSNBytes = nil
            self.expectingIntentionalDisconnect = true
            self.transport.disconnect()
            if wasActive {
                self.emitLog("用户已取消九号一键配对")
                if stillCurrent {
                    self.setState(.idle)
                }
            }
        }
    }

    /// Resets a terminal `.succeeded` / `.failed` state back to `.idle` without disrupting an active attempt.
    public func clearTerminalState() {
        let clearedGen: UInt64? = stateLock.withLock {
            guard !_state.isActive && _state != .idle else { return nil }
            requestedGeneration &+= 1
            _state = .idle
            return requestedGeneration
        }
        guard let clearedGen else { return }
        queue.async { [weak self] in
            guard let self, self.phase == .idle else { return }
            let stillCurrent = self.stateLock.withLock { self.requestedGeneration == clearedGen }
            if stillCurrent {
                self.generation = clearedGen
                self.setState(.idle)
            }
        }
    }

    /// Synchronous queue barrier for deterministic unit tests.
    public func syncBarrier() {
        queue.sync {}
    }

    // MARK: - Transport Wiring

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

    // MARK: - Connection & Handshake Flow

    private func beginConnectAttemptOnQueue() {
        guard let target = activeTarget else { return }
        cancelAllTimersOnQueue()
        framer.reset()
        cipher.reset()
        authParam = nil
        vehicleSNBytes = nil
        preCommAttempts = 0
        preReadyProbeCount = 0
        authAttempts = 0
        authMacErrors = 0
        expectingIntentionalDisconnect = false
        phase = .connecting
        setState(.connecting(vehicleName: target.displayName))

        let capturedGen = generation
        let timeout = DispatchWorkItem { [weak self] in
            guard let self, self.generation == capturedGen, self.phase == .connecting else { return }
            self.emitLog("配对阶段蓝牙建链超时（\(Int(self.timing.connectTimeoutSec))s）")
            if self.recoveryCount < self.timing.maxRecoveryAttempts {
                self.scheduleRecoveryOnQueue(
                    reason: "蓝牙连接超时，正在重新尝试连接车辆",
                    logDetail: "connect_timeout"
                )
            } else {
                self.finishFailureOnQueue("连接车辆蓝牙超时，请确认车辆已通电、靠近车头且未在「九号出行」中保持连接")
            }
        }
        stepTimer = timeout
        queue.asyncAfter(deadline: .now() + timing.connectTimeoutSec, execute: timeout)

        transport.connect(deviceID: target.deviceID, snHint: target.bleName)
    }

    private func handleConnectedOnQueue() {
        guard let target = activeTarget, phase == .connecting else { return }
        cancelAllTimersOnQueue()
        if let connectedID = connectedDeviceIDProvider?(), !connectedID.isEmpty {
            resolvedDeviceID = connectedID
        }
        framer.reset()
        cipher.configurePreComm(bleName: target.bleName)
        phase = .awaitingPreComm
        preCommAttempts = 0
        setState(.handshaking(vehicleName: target.displayName))
        sendPreCommProbeOnQueue()
    }

    private func sendPreCommProbeOnQueue() {
        guard let target = activeTarget, phase == .awaitingPreComm else { return }
        preCommAttempts += 1
        do {
            let wire = try cipher.encryptPreComm(bleBoard: target.bleBoard).wire
            emitLog("配对发送 0x5B 预通信请求（第 \(preCommAttempts)/\(timing.maxPreCommAttempts) 次，\(wire.count)B）")
            transport.writeWithoutResponse(wire)
        } catch {
            finishFailureOnQueue("启动车辆握手失败，请重试配对")
            return
        }

        let capturedGen = generation
        let retry = DispatchWorkItem { [weak self] in
            guard let self, self.generation == capturedGen, self.phase == .awaitingPreComm else { return }
            if self.preCommAttempts < self.timing.maxPreCommAttempts {
                self.sendPreCommProbeOnQueue()
            } else if self.recoveryCount < self.timing.maxRecoveryAttempts {
                self.scheduleRecoveryOnQueue(
                    reason: "车辆握手暂未响应，正在重新连接重试",
                    logDetail: "precomm_timeout"
                )
            } else {
                self.finishFailureOnQueue("车辆握手超时，请确认车辆已通电且未在「九号出行」中保持连接")
            }
        }
        stepTimer = retry
        queue.asyncAfter(deadline: .now() + timing.preCommRetrySec, execute: retry)
    }

    private func handleNotificationOnQueue(_ chunk: Data) {
        guard phase != .idle && phase != .connecting && phase != .reconnecting else { return }
        framer.append(chunk)
        let capturedGen = generation
        while let wire = framer.extractNextFrame() {
            guard generation == capturedGen else { return }
            processWireFrameOnQueue(wire)
        }
    }

    private func processWireFrameOnQueue(_ wire: Data) {
        guard let target = activeTarget else { return }
        do {
            let (plain, serial) = try cipher.decryptFrame(wire)
            let bytes = [UInt8](plain)
            guard bytes.count >= 7 else { return }
            let payloadLen = Int(bytes[2])
            guard 7 + payloadLen == bytes.count else { return }
            let src = bytes[3]
            let dst = bytes[4]
            let cmd = bytes[5]
            let idx = bytes[6]
            let payload = Data(bytes[7..<(7 + payloadLen)])

            guard dst == 0x3E, src == target.bleBoard else { return }
            handleDecryptedBoardFrameOnQueue(cmd: cmd, index: idx, payload: payload, serial: serial)
        } catch let err as NinebotV2CryptoError {
            if case .staleSerial = err {
                // Duplicate or already-consumed serial on this link; ignore harmlessly.
                return
            }
            let wireSerial: UInt16 = wire.count >= 2
                ? ((UInt16(wire[wire.count - 2]) << 8) | UInt16(wire[wire.count - 1]))
                : 0
            emitLog("配对阶段解包/校验异常：phase=\(phase) · wireLen=\(wire.count) · wireSerial=\(wireSerial) · err=\(err.localizedDescription)")

            if phase == .pairingWaitingReady {
                // Real-scooter heuristic: bad MAC / decrypt failure before receiving `0x5C idx=0`
                // commonly indicates an early P-button press or stale BLE session on the scooter.
                if recoveryCount < timing.maxRecoveryAttempts {
                    scheduleRecoveryOnQueue(
                        reason: "检测到提前按了 P 键或旧连接未释放，正在自动重连重试；请等提示「车机已就绪」后再按 P 键",
                        logDetail: "pre_ready_mac_or_early_p"
                    )
                } else {
                    finishFailureOnQueue("车机尚未进入配对状态，请重新发起配对，并等提示「车机已就绪」后再按 P 键")
                }
            } else if phase == .verifyingAuth {
                authMacErrors += 1
                if authMacErrors >= 2 {
                    finishFailureOnQueue("车机未能通过最终安全验证，请重试一键配对")
                }
            }
        } catch {
            emitLog("配对阶段收到异常蓝牙数据：\(error.localizedDescription)")
        }
    }

    private func handleDecryptedBoardFrameOnQueue(cmd: UInt8, index: UInt8, payload: Data, serial: UInt32) {
        guard let target = activeTarget else { return }

        switch (phase, cmd) {
        case (.awaitingPreComm, 0x5B):
            let remaining = payload.count - 16
            let snLen: Int
            if let advLen = target.advertisedSNLength, (1...64).contains(advLen), remaining >= advLen {
                snLen = advLen
            } else if (1...64).contains(remaining) {
                snLen = remaining
            } else {
                emitLog("0x5B 预通信回包长度异常：payloadLen=\(payload.count)")
                finishFailureOnQueue("车辆返回的握手信息格式异常，请确认当前设备为受支持的九号车辆")
                return
            }

            cancelAllTimersOnQueue()
            let receivedAuthParam = Data(payload.prefix(16))
            let receivedSN = Data(payload.dropFirst(16).prefix(snLen))
            authParam = receivedAuthParam
            vehicleSNBytes = receivedSN
            resolvedSNLen = snLen

            emitLog("配对收到 0x5B 预通信参数：idx=\(index) · payload=\(payload.count)B · snLen=\(snLen) · postAck=\(writeAcknowledged)")

            if writeAcknowledged, let existingKey = candidateKey {
                // Scooter already accepted our key on P-button press before a transient disconnect:
                // verify directly with 0x5B -> 0x5D without asking the rider to press P again!
                do {
                    try cipher.activateAuthSession(bleKey: existingKey, authParam: receivedAuthParam)
                    beginAuthVerificationOnQueue()
                } catch {
                    finishFailureOnQueue("恢复配对验证失败，请重试一键配对")
                }
                return
            }

            do {
                let keyToWrite: Data
                if let existing = candidateKey, existing.count == 32 {
                    keyToWrite = existing
                } else {
                    let generated = try keyGenerator()
                    guard generated.count == 32 else {
                        throw NinebotV2CryptoError.invalidKeyLength(generated.count)
                    }
                    candidateKey = generated
                    keyToWrite = generated
                }
                try cipher.activatePairingSession(bleName: target.bleName, authParam: receivedAuthParam)
                phase = .pairingWaitingReady
                preReadyProbeCount = 0
                setState(.waitingVehicleReady(
                    vehicleName: target.displayName,
                    message: "正在等待车机进入配对状态（约 5–8 秒），请先不要按 P 键…"
                ))
                sendSetPasswordProbeOnQueue(key: keyToWrite)
            } catch {
                emitLog("初始化配对加密会话失败：\(error.localizedDescription)")
                finishFailureOnQueue("初始化本机配对会话失败，请重试")
            }

        case (.pairingWaitingReady, 0x5C):
            if index == 0 {
                // Scooter has entered owner-confirmation window!
                cancelAllTimersOnQueue()
                phase = .pairingReadyForButton
                buttonDeadlineUptime = clockUptime() + timing.buttonConfirmTimeoutSec
                let remainingSec = max(1, Int(ceil(timing.buttonConfirmTimeoutSec)))
                emitLog("车机已进入配对就绪状态（0x5C idx=0，serial=\(serial)），等待车主短按 P 键")
                setState(.readyForButtonPress(vehicleName: target.displayName, remainingSeconds: remainingSec))
                onReadyForButtonPress?()
                scheduleButtonCountdownTickOnQueue()
                scheduleNextPairingProbeOnQueue()
            } else if index == 1 {
                handleSetPasswordConfirmedOnQueue(serial: serial)
            }

        case (.pairingReadyForButton, 0x5C):
            if index == 1 {
                handleSetPasswordConfirmedOnQueue(serial: serial)
            } else if index == 0 {
                // Repeated idx=0 means scooter is still waiting for P button press.
                emitLog("车机持续等待 P 键确认（0x5C idx=0，serial=\(serial)）")
            }

        case (.verifyingAuth, 0x5D):
            cancelAllTimersOnQueue()
            if index == 1 {
                handleAuthVerifiedSuccessOnQueue(serial: serial)
            } else {
                emitLog("配对阶段 0x5D 最终认证被车端拒绝：idx=\(index)")
                finishFailureOnQueue("车辆未接受本次配对凭证，请重新发起一键配对")
            }

        default:
            break
        }
    }

    private func sendSetPasswordProbeOnQueue(key: Data) {
        guard let target = activeTarget,
              phase == .pairingWaitingReady || phase == .pairingReadyForButton else { return }

        if phase == .pairingWaitingReady {
            preReadyProbeCount += 1
            if preReadyProbeCount > timing.maxPreReadyProbes {
                if recoveryCount < timing.maxRecoveryAttempts {
                    scheduleRecoveryOnQueue(
                        reason: "车机暂未进入配对状态，正在自动重连重试（请先不要按 P 键）",
                        logDetail: "pre_ready_probes_exhausted"
                    )
                } else {
                    finishFailureOnQueue("车机未响应配对请求，请确认车辆已通电且「九号出行」已彻底关闭后重试")
                }
                return
            }
        } else if phase == .pairingReadyForButton {
            if clockUptime() >= buttonDeadlineUptime {
                finishFailureOnQueue("等待 P 键确认超时，请重新点击配对，等提示「车机已就绪」后再短按车上的 P 键")
                return
            }
        }

        do {
            let (wire, ctr) = try cipher.encryptSetPassword(bleBoard: target.bleBoard, newKey: key)
            let stageTag = (phase == .pairingReadyForButton) ? "等待P键" : "等待就绪(\(preReadyProbeCount)/\(timing.maxPreReadyProbes))"
            emitLog("发送 0x5C 配对帧（\(stageTag)，serial=\(ctr)，\(wire.count)B）")
            transport.writeWithoutResponse(wire)
        } catch {
            emitLog("发送 0x5C 配对帧失败：\(error.localizedDescription)")
            finishFailureOnQueue("发送配对请求失败，请重新尝试")
            return
        }

        scheduleNextPairingProbeOnQueue()
    }

    private func scheduleNextPairingProbeOnQueue() {
        stepTimer?.cancel()
        let capturedGen = generation
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.generation == capturedGen else { return }
            guard self.phase == .pairingWaitingReady || self.phase == .pairingReadyForButton,
                  let key = self.candidateKey else { return }
            self.sendSetPasswordProbeOnQueue(key: key)
        }
        stepTimer = work
        queue.asyncAfter(deadline: .now() + timing.pairingProbeIntervalSec, execute: work)
    }

    private func scheduleButtonCountdownTickOnQueue() {
        countdownTimer?.cancel()
        let capturedGen = generation
        let tick = DispatchWorkItem { [weak self] in
            guard let self, self.generation == capturedGen, self.phase == .pairingReadyForButton,
                  let target = self.activeTarget else { return }
            let remaining = self.buttonDeadlineUptime - self.clockUptime()
            if remaining <= 0 {
                self.finishFailureOnQueue("等待 P 键确认超时，请重新点击配对，等提示「车机已就绪」后再短按车上的 P 键")
                return
            }
            self.setState(.readyForButtonPress(
                vehicleName: target.displayName,
                remainingSeconds: max(1, Int(ceil(remaining)))
            ))
            self.scheduleButtonCountdownTickOnQueue()
        }
        countdownTimer = tick
        queue.asyncAfter(deadline: .now() + 1.0, execute: tick)
    }

    private func handleSetPasswordConfirmedOnQueue(serial: UInt32) {
        guard let key = candidateKey, let authParam else {
            finishFailureOnQueue("配对会话状态异常，请重新配对")
            return
        }
        cancelAllTimersOnQueue()
        writeAcknowledged = true
        emitLog("收到 0x5C 车主 P 键确认（idx=1，serial=\(serial)），切换新密钥执行 0x5D 最终验证")
        do {
            try cipher.transitionPairingToAuthSession(bleKey: key, authParam: authParam)
            beginAuthVerificationOnQueue()
        } catch {
            emitLog("切换配对新密钥失败：\(error.localizedDescription)")
            finishFailureOnQueue("切换本机配对凭证失败，请重新配对")
        }
    }

    private func beginAuthVerificationOnQueue() {
        guard let target = activeTarget else { return }
        phase = .verifyingAuth
        authAttempts = 0
        authMacErrors = 0
        setState(.verifying(vehicleName: target.displayName))
        sendAuthVerifyProbeOnQueue()
    }

    private func sendAuthVerifyProbeOnQueue() {
        guard let target = activeTarget, phase == .verifyingAuth, let snBytes = vehicleSNBytes else { return }
        authAttempts += 1
        do {
            let (wire, ctr) = try cipher.encryptAuth(bleBoard: target.bleBoard, vehicleSN: snBytes)
            emitLog("发送 0x5D 最终验证帧（第 \(authAttempts)/\(timing.maxAuthAttempts) 次，serial=\(ctr)，\(wire.count)B）")
            transport.writeWithoutResponse(wire)
        } catch {
            emitLog("构造 0x5D 最终验证帧失败：\(error.localizedDescription)")
            finishFailureOnQueue("发送最终验证请求失败，请重新配对")
            return
        }

        let capturedGen = generation
        let retry = DispatchWorkItem { [weak self] in
            guard let self, self.generation == capturedGen, self.phase == .verifyingAuth else { return }
            if self.authAttempts < self.timing.maxAuthAttempts {
                self.sendAuthVerifyProbeOnQueue()
            } else if self.writeAcknowledged && self.postAckVerifyRecoveryCount < self.timing.maxPostAckVerifyRecoveries {
                self.schedulePostAckVerifyReconnectOnQueue(logDetail: "auth_timeout_after_ack")
            } else {
                self.finishFailureOnQueue("最终验证超时，请重试一键配对")
            }
        }
        stepTimer = retry
        queue.asyncAfter(deadline: .now() + timing.authRetrySec, execute: retry)
    }

    private func handleAuthVerifiedSuccessOnQueue(serial: UInt32) {
        guard let target = activeTarget, let key = candidateKey, key.count == 32 else {
            finishFailureOnQueue("配对密钥异常，请重新配对")
            return
        }
        if let liveID = connectedDeviceIDProvider?(), !liveID.isEmpty {
            resolvedDeviceID = liveID
        }
        let decodedSN = vehicleSNBytes.flatMap(Self.printableASCII)
            ?? target.fallbackSN
            ?? target.bleName.uppercased()
        let finalSN = decodedSN.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let credentials = NinebotBLECredentials(
            sn: finalSN,
            bleKeyHex: key.ninebotHexString,
            protocolKind: .v2Auth,
            preferredPeripheralID: resolvedDeviceID,
            preferredDeviceName: target.bleName,
            advertisedSNLength: resolvedSNLen ?? target.advertisedSNLength
        )

        cancelAllTimersOnQueue()
        let completedGen: UInt64 = stateLock.withLock {
            guard generation == requestedGeneration else { return generation }
            requestedGeneration &+= 1
            return requestedGeneration
        }
        generation = completedGen
        phase = .idle
        framer.reset()
        cipher.reset()
        activeTarget = nil
        candidateKey = nil
        writeAcknowledged = false
        authParam = nil
        vehicleSNBytes = nil
        expectingIntentionalDisconnect = true
        transport.disconnect()

        emitLog("九号一键配对成功！SN=\(credentials.sn) · 密钥=\(credentials.maskedBLEKey) · serial=\(serial)")
        if setState(.succeeded(credentials: credentials)) {
            onPairingSucceeded?(credentials)
        }
    }

    // MARK: - Disconnection & Automatic Recovery

    private func handleDisconnectedOnQueue(reason: String?) {
        if expectingIntentionalDisconnect {
            expectingIntentionalDisconnect = false
            return
        }
        guard phase != .idle && phase != .reconnecting else { return }
        let detail = reason ?? "连接中断"
        emitLog("配对阶段意外断链：phase=\(phase) · postAck=\(writeAcknowledged) · reason=\(detail)")

        if writeAcknowledged && phase == .verifyingAuth {
            if postAckVerifyRecoveryCount < timing.maxPostAckVerifyRecoveries {
                schedulePostAckVerifyReconnectOnQueue(logDetail: "disconnect_after_ack")
            } else {
                finishFailureOnQueue("确认后蓝牙断开且自动验证未完成，请重新点击一键配对")
            }
            return
        }

        if (phase == .connecting || phase == .awaitingPreComm || phase == .pairingWaitingReady),
           recoveryCount < timing.maxRecoveryAttempts {
            scheduleRecoveryOnQueue(
                reason: "蓝牙连接中断，正在自动重连并继续准备配对",
                logDetail: "unexpected_disconnect_\(phase)"
            )
            return
        }

        if phase == .pairingReadyForButton {
            finishFailureOnQueue("等待按 P 键期间蓝牙连接断开，请确认车辆未熄火后重新点击配对")
            return
        }

        finishFailureOnQueue("车辆蓝牙连接已断开，请确认车辆已通电且未在「九号出行」中保持连接后重试")
    }

    private func scheduleRecoveryOnQueue(reason: String, logDetail: String) {
        guard let target = activeTarget else { return }
        cancelAllTimersOnQueue()
        recoveryCount += 1
        phase = .reconnecting
        framer.reset()
        cipher.reset()
        expectingIntentionalDisconnect = true
        transport.disconnect()

        emitLog("配对自动重连恢复（\(recoveryCount)/\(timing.maxRecoveryAttempts) · \(logDetail)）")
        setState(.reconnecting(
            vehicleName: target.displayName,
            attempt: recoveryCount,
            maxAttempts: timing.maxRecoveryAttempts,
            message: reason
        ))

        let capturedGen = generation
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.generation == capturedGen, self.phase == .reconnecting else { return }
            self.beginConnectAttemptOnQueue()
        }
        reconnectTimer = work
        queue.asyncAfter(deadline: .now() + timing.reconnectDelaySec, execute: work)
    }

    private func schedulePostAckVerifyReconnectOnQueue(logDetail: String) {
        guard let target = activeTarget else { return }
        cancelAllTimersOnQueue()
        postAckVerifyRecoveryCount += 1
        phase = .reconnecting
        framer.reset()
        cipher.reset()
        expectingIntentionalDisconnect = true
        transport.disconnect()

        emitLog("P 键确认后瞬断，自动重连并用待确认密钥验证 0x5D（\(postAckVerifyRecoveryCount)/\(timing.maxPostAckVerifyRecoveries) · \(logDetail)）")
        setState(.reconnecting(
            vehicleName: target.displayName,
            attempt: postAckVerifyRecoveryCount,
            maxAttempts: timing.maxPostAckVerifyRecoveries,
            message: "已收到 P 键确认，正在重新连接完成最终验证"
        ))

        let capturedGen = generation
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.generation == capturedGen, self.phase == .reconnecting else { return }
            self.beginConnectAttemptOnQueue()
        }
        reconnectTimer = work
        queue.asyncAfter(deadline: .now() + timing.reconnectDelaySec, execute: work)
    }

    private func finishFailureOnQueue(_ message: String) {
        cancelAllTimersOnQueue()
        let failedGen: UInt64 = stateLock.withLock {
            guard generation == requestedGeneration else { return generation }
            requestedGeneration &+= 1
            return requestedGeneration
        }
        generation = failedGen
        phase = .idle
        framer.reset()
        cipher.reset()
        activeTarget = nil
        candidateKey = nil
        writeAcknowledged = false
        authParam = nil
        vehicleSNBytes = nil
        expectingIntentionalDisconnect = true
        transport.disconnect()
        emitLog("九号一键配对结束（失败）：\(message)")
        setState(.failed(message: message))
    }

    private func cancelAllTimersOnQueue() {
        stepTimer?.cancel()
        stepTimer = nil
        countdownTimer?.cancel()
        countdownTimer = nil
        reconnectTimer?.cancel()
        reconnectTimer = nil
    }

    @discardableResult
    private func setState(_ newState: NinebotBLEPairingState) -> Bool {
        let accepted: Bool = stateLock.withLock {
            guard generation == requestedGeneration else { return false }
            _state = newState
            return true
        }
        guard accepted else { return false }
        onStateChanged?(newState)
        return true
    }

    private func emitLog(_ msg: String) {
        onLog?(msg)
    }

    private static func printableASCII(_ data: Data) -> String? {
        guard !data.isEmpty, data.count <= 64 else { return nil }
        for b in data {
            guard b >= 0x20 && b <= 0x7E else { return nil }
        }
        return String(data: data, encoding: .ascii)
    }
}

// MARK: - Exclusive Telemetry / Pairing Transport Switch

/// Safely multiplexes a single underlying Ninebot NUS `BLETransport` exclusively between
/// `NinebotBLETelemetryClient` (`.telemetry`) and `NinebotBLEPairingClient` (`.pairing`) so
/// callbacks and writes can never cross-contaminate across sessions.
public final class NinebotBLETransportSwitch {
    public enum Mode: Equatable, Sendable {
        case telemetry
        case pairing
    }

    private final class Port: BLETransport {
        private unowned let owner: NinebotBLETransportSwitch
        private let mode: Mode

        init(owner: NinebotBLETransportSwitch, mode: Mode) {
            self.owner = owner
            self.mode = mode
        }

        var adapterState: BLEAdapterState { owner.underlying.adapterState }
        var onAdapterStateChanged: ((BLEAdapterState) -> Void)?
        var onDiscoveredDevice: ((BLEDiscoveredDevice) -> Void)?
        var onConnected: (() -> Void)?
        var onDisconnected: ((String?) -> Void)?
        var onNotification: ((Data) -> Void)?
        var onLog: ((String) -> Void)?

        func startScan() {
            owner.underlying.startScan()
        }

        func stopScan() {
            owner.underlying.stopScan()
        }

        func connect(deviceID: String?, snHint: String) {
            guard owner.activeMode == mode else { return }
            owner.underlying.connect(deviceID: deviceID, snHint: snHint)
        }

        func disconnect() {
            guard owner.activeMode == mode else { return }
            owner.underlying.disconnect()
        }

        func writeWithoutResponse(_ data: Data) {
            guard owner.activeMode == mode else { return }
            owner.underlying.writeWithoutResponse(data)
        }
    }

    private let underlying: BLETransport
    private let lock = NSLock()
    private var _activeMode: Mode = .telemetry

    private var _telemetryPort: Port!
    private var _pairingPort: Port!

    public var telemetryPort: BLETransport { _telemetryPort }
    public var pairingPort: BLETransport { _pairingPort }

    public var activeMode: Mode {
        lock.withLock { _activeMode }
    }

    public init(underlying: BLETransport) {
        self.underlying = underlying
        _telemetryPort = Port(owner: self, mode: .telemetry)
        _pairingPort = Port(owner: self, mode: .pairing)

        underlying.onConnected = { [weak self] in
            self?.currentPort().onConnected?()
        }
        underlying.onDisconnected = { [weak self] reason in
            self?.currentPort().onDisconnected?(reason)
        }
        underlying.onNotification = { [weak self] chunk in
            self?.currentPort().onNotification?(chunk)
        }
        underlying.onLog = { [weak self] msg in
            self?.currentPort().onLog?(msg)
        }
    }

    /// Switches active ownership cleanly, disconnecting any in-flight link on the previous owner first.
    public func setActiveMode(_ mode: Mode) {
        let shouldSwitch: Bool = lock.withLock { _activeMode != mode }
        guard shouldSwitch else { return }
        // Disconnect while still bound to the previous owner so any synchronous disconnect callback
        // is never delivered to the newly activated owner.
        underlying.disconnect()
        lock.withLock { _activeMode = mode }
    }

    private func currentPort() -> Port {
        switch activeMode {
        case .telemetry: return _telemetryPort
        case .pairing: return _pairingPort
        }
    }
}

// MARK: - Paired Credential Persistence Helper

public enum NinebotBLEPairingPersistenceResult: Equatable, Sendable {
    case saved(credentials: NinebotBLECredentials, switchedVehicle: Bool)
    case failed(userMessage: String, underlyingErrorDescription: String)
}

public enum NinebotBLEPairingPersistence {
    public static func commitPairedCredentials(
        _ credentials: NinebotBLECredentials,
        previousPaired: NinebotBLECredentials?,
        to store: NinebotCredentialStoreProtocol,
        platformFailureMessage: String
    ) -> NinebotBLEPairingPersistenceResult {
        let prevSN = previousPaired?.sn.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let switchedVehicle = !prevSN.isEmpty && prevSN.caseInsensitiveCompare(credentials.sn) != .orderedSame
        do {
            try store.savePairedCredentials(credentials)
            return .saved(credentials: credentials, switchedVehicle: switchedVehicle)
        } catch {
            return .failed(
                userMessage: platformFailureMessage,
                underlyingErrorDescription: error.localizedDescription
            )
        }
    }
}
