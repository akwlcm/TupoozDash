// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Supported Ninebot BLE read-only authentication protocol modes.
/// Both modes operate strictly read-only (`cmd = 0x01` + whitelisted TFT frames) and never transmit `SET_PWD (0x5C)`.
public enum NinebotBLEProtocolKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case v2Auth = "v2_5b5d"
    case shortFrameAuth = "v2_short"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .v2Auth: return "标准模式（默认）"
        case .shortFrameAuth: return "兼容离线模式"
        }
    }

    public var shortLogTag: String {
        switch self {
        case .v2Auth: return "0x5B/0x5D"
        case .shortFrameAuth: return "0x60/0x05"
        }
    }

    public var isImplemented: Bool {
        switch self {
        case .v2Auth, .shortFrameAuth: return true
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self)) ?? Self.v2Auth.rawValue
        self = NinebotBLEProtocolKind(rawValue: raw) ?? .v2Auth
    }
}

/// Verified ScreenCastType payload values for Ninebot TFT `0x23:0x71` (`index = 0x00`).
/// Real-scooter verified: `0x01` opens the H.264 video projection layer directly;
/// `0x02` (`MapNavi`) opens Ninebot's navigation container on some firmware and is kept as fallback.
public enum NinebotTFTProjectionMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case simpleNavi = "simple_navi"
    case mapNavi = "map_navi"

    public var id: String { rawValue }

    public var payloadByte: UInt8 {
        switch self {
        case .simpleNavi: return 0x01
        case .mapNavi: return 0x02
        }
    }

    public var displayName: String {
        switch self {
        case .simpleNavi: return "标准投屏模式（推荐默认）"
        case .mapNavi: return "兼容导航模式（备用）"
        }
    }

    public var shortName: String {
        switch self {
        case .simpleNavi: return "标准模式"
        case .mapNavi: return "兼容模式"
        }
    }
}

/// Closed whitelist of TFT screen projection frames (`dst = 0x23, cmd = 0x71`).
/// Compile-time closed enum ensures NO arbitrary write register or vehicle control command can be built.
public enum NinebotTFTProjectionCommand: Equatable, Sendable {
    /// `idx = 0x00, data = [0x01 | 0x02]` -> Open TFT projection screen.
    case start(NinebotTFTProjectionMode)
    /// `idx = 0x00, data = [0x00]` -> Gracefully exit TFT projection screen.
    case stop
    /// `idx = 0x30, data = [0x01]` -> Reply to scooter's unsolicited `0x71/0x30` keepalive inquiry.
    case keepaliveReply
    /// `idx = 0xFF, data = []` -> Empty-payload ACK to scooter's unsolicited `0x71/0xFF [0x00]` dashboard exit.
    case exitAck

    public var indexByte: UInt8 {
        switch self {
        case .start, .stop: return 0x00
        case .keepaliveReply: return 0x30
        case .exitAck: return 0xFF
        }
    }

    public var payloadBytes: [UInt8] {
        switch self {
        case .start(let mode): return [mode.payloadByte]
        case .stop: return [0x00]
        case .keepaliveReply: return [0x01]
        case .exitAck: return []
        }
    }

    /// Only app-initiated `start`/`stop` (`idx = 0x00`) expect an encrypted ACK from TFT `0x23`.
    /// `keepaliveReply` (`0x30`) and `exitAck` (`0xFF`) are replies to scooter-initiated notifications.
    public var expectsAck: Bool {
        switch self {
        case .start, .stop: return true
        case .keepaliveReply, .exitAck: return false
        }
    }

    public var logDescription: String {
        switch self {
        case .start(let mode):
            return String(format: "开屏(%@, idx=0x00 data=%02X)", mode.shortName, mode.payloadByte)
        case .stop:
            return "优雅退屏(idx=0x00 data=00)"
        case .keepaliveReply:
            return "探活应答(idx=0x30 data=01)"
        case .exitAck:
            return "退屏确认ACK(idx=0xFF data=<空>)"
        }
    }
}

/// Live state of the optional experimental BLE TFT projection trigger (`0x23:0x71`).
public enum NinebotTFTProjectionState: Equatable, Sendable {
    case idle
    case starting(mode: NinebotTFTProjectionMode, attempt: Int, maxAttempts: Int)
    case active(mode: NinebotTFTProjectionMode, keepaliveReplies: Int)
    case stopping
    case dashboardExited
    case noAckFallback(message: String)

    public var isActiveOrStarting: Bool {
        switch self {
        case .starting, .active: return true
        case .idle, .stopping, .dashboardExited, .noAckFallback: return false
        }
    }

    public var statusText: String {
        switch self {
        case .idle:
            return "待命"
        case .starting(_, let attempt, let maxAttempts):
            return "正在唤醒仪表投屏（第 \(attempt)/\(maxAttempts) 次）…"
        case .active(_, let keepaliveReplies):
            return keepaliveReplies > 0
                ? "仪表已开屏（运行中）"
                : "仪表已开屏"
        case .stopping:
            return "正在退出仪表投屏…"
        case .dashboardExited:
            return "仪表已主动退出投屏"
        case .noAckFallback(let message):
            return message
        }
    }
}

public struct NinebotTFTProjectionStats: Equatable, Sendable {
    public var startAttempts: UInt64 = 0
    public var acksReceived: UInt64 = 0
    public var keepaliveInquiriesReceived: UInt64 = 0
    public var keepaliveRepliesSent: UInt64 = 0
    public var dashboardExitsReceived: UInt64 = 0
    public var exitAcksSent: UInt64 = 0
    public var lastEventSummary: String?

    public init() {}
}

/// Compile-time closed whitelist of Ninebot 5-inch / 7-inch TFT projection overlay font appearances
/// (`dst = 0x23, cmd = 0x06 writeNR, idx = 0xF7`, official `setDashNaviTheme`).
/// Payload is 16-bit LE mask (`0x0001`) + 16-bit LE value (`0x0001` night/white text, `0x0000` day/black text).
/// Affects only the TFT projection/navigation overlay layer and never alters vehicle control or normal instrument appearance.
public enum NinebotTFTNaviThemeAppearance: String, CaseIterable, Codable, Sendable, Identifiable {
    case nightWhite = "night_white"
    case dayBlack = "day_black"

    public var id: String { rawValue }

    /// Strictly fixed 4-byte little-endian `(mask=1, value=1|0)` payload.
    public var payloadBytes: [UInt8] {
        switch self {
        case .nightWhite: return [0x01, 0x00, 0x01, 0x00]
        case .dayBlack: return [0x01, 0x00, 0x00, 0x00]
        }
    }

    public var displayName: String {
        switch self {
        case .nightWhite: return "夜间白字"
        case .dayBlack: return "白天黑字"
        }
    }

    public var logDescription: String {
        switch self {
        case .nightWhite: return "夜间白字(idx=0xF7 data=01 00 01 00)"
        case .dayBlack: return "白天黑字(idx=0xF7 data=01 00 00 00)"
        }
    }

    /// Resolves high-contrast overlay font color for a dashboard theme backdrop:
    /// dark backdrop -> white overlay text; bright/light backdrop -> black overlay text.
    public static func matching(isLightTheme: Bool) -> NinebotTFTNaviThemeAppearance {
        isLightTheme ? .dayBlack : .nightWhite
    }
}

/// User-facing preference for Ninebot 5-inch / 7-inch TFT overlay font color control (`default = .off` -> 100% read-only BLE).
public enum NinebotTFTNaviThemeMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case off = "off"
    case followTheme = "follow_theme"
    case nightWhite = "night_white"
    case dayBlack = "day_black"

    public var id: String { rawValue }

    public var isEnabled: Bool {
        self != .off
    }

    public var displayName: String {
        switch self {
        case .off: return "不控制（默认）"
        case .followTheme: return "跟随当前主题自动切换（推荐）"
        case .nightWhite: return "固定夜间白字"
        case .dayBlack: return "固定白天黑字"
        }
    }

    public var shortName: String {
        switch self {
        case .off: return "不控制"
        case .followTheme: return "跟随主题"
        case .nightWhite: return "白字"
        case .dayBlack: return "黑字"
        }
    }

    public func resolvedAppearance(forLightTheme isLightTheme: Bool) -> NinebotTFTNaviThemeAppearance? {
        switch self {
        case .off: return nil
        case .followTheme: return .matching(isLightTheme: isLightTheme)
        case .nightWhite: return .nightWhite
        case .dayBlack: return .dayBlack
        }
    }
}

public struct NinebotTFTNaviThemeStats: Equatable, Sendable {
    public var sentCount: UInt64 = 0
    public var lastSentAppearance: NinebotTFTNaviThemeAppearance?
    public var lastEventSummary: String?

    public init() {}
}

/// Cross-platform boot settle guard preventing premature auto-cast / BLE `0x23` TFT wake commands
/// while a Ninebot dashboard SoC is still booting after unlock/power-on (which can crash/reboot the TFT).
public struct NinebotVehicleBootGuard: Equatable, Sendable {
    /// Default settle delay (seconds) after vehicle boot / dashboard link wake before auto-launching projection.
    public static let defaultSettleDelaySec: TimeInterval = 3.0

    public enum PowerTransition: Equatable, Sendable {
        case unchanged
        case initialPowerOn
        case poweredOff
        case booted(readyAt: TimeInterval)
    }

    public let settleDelaySec: TimeInterval
    public private(set) var lastObservedPowerOn: Bool?
    public private(set) var activeLinkSessionKey: String?
    public private(set) var bootReadyAtUptime: TimeInterval = -.infinity

    public init(settleDelaySec: TimeInterval = defaultSettleDelaySec) {
        self.settleDelaySec = max(0, settleDelaySec)
    }

    /// Feeds observed vehicle power state (`DIS 0x01:0xB2` bit 1 == 0 or `VCU 0x09:0x03 != 0`).
    /// Only a confirmed `false -> true` boot transition arms a fresh settle window.
    @discardableResult
    public mutating func observeVehiclePowerState(isOn: Bool, now: TimeInterval) -> PowerTransition {
        let prev = lastObservedPowerOn
        lastObservedPowerOn = isOn
        if !isOn {
            return .poweredOff
        }
        if prev == false {
            if settleDelaySec > 0 {
                bootReadyAtUptime = max(bootReadyAtUptime, now + settleDelaySec)
            }
            return .booted(readyAt: bootReadyAtUptime)
        }
        if prev == nil {
            return .initialPowerOn
        }
        return .unchanged
    }

    /// Feeds the currently detected dashboard Wi-Fi / P2P link session key.
    /// When a brand-new link appears (`armSettleIfNew == true`), arms the settle window once
    /// without re-arming on periodic polls of the same active link.
    @discardableResult
    public mutating func observeDashboardLink(
        sessionKey: String?,
        now: TimeInterval,
        armSettleIfNew: Bool = true
    ) -> Bool {
        let normalized = (sessionKey?.isEmpty == true) ? nil : sessionKey
        guard let normalized else {
            activeLinkSessionKey = nil
            return false
        }
        if activeLinkSessionKey != normalized {
            activeLinkSessionKey = normalized
            if armSettleIfNew && settleDelaySec > 0 {
                bootReadyAtUptime = max(bootReadyAtUptime, now + settleDelaySec)
            }
            return true
        }
        return false
    }

    /// Explicitly arms or extends the boot settle window (e.g. 5013 idle probe `false -> true` recovery).
    public mutating func armBootSettle(now: TimeInterval, delayOverrideSec: TimeInterval? = nil) {
        let delay = max(0, delayOverrideSec ?? settleDelaySec)
        guard delay > 0 else { return }
        bootReadyAtUptime = max(bootReadyAtUptime, now + delay)
    }

    /// Seconds remaining until the dashboard is considered settled (`0` when ready).
    public func remainingDelay(now: TimeInterval) -> TimeInterval {
        guard bootReadyAtUptime.isFinite, now < bootReadyAtUptime else { return 0 }
        return bootReadyAtUptime - now
    }

    /// True when BLE has explicitly confirmed the vehicle is currently powered off / locked.
    public var isConfirmedPoweredOff: Bool {
        lastObservedPowerOn == false
    }

    /// Clears remembered power state (call only on explicit disconnect or vehicle SN change).
    public mutating func resetPowerMemory() {
        lastObservedPowerOn = nil
    }

    /// Resets all remembered power, link, and boot settle state.
    public mutating func resetAll() {
        lastObservedPowerOn = nil
        activeLinkSessionKey = nil
        bootReadyAtUptime = -.infinity
    }
}

/// Decoded response to a read-only (`cmd = 0x01`) register query or TFT frame.
public struct NinebotRegisterResponse: Sendable, Equatable {
    public let sourceBoard: UInt8
    public let destinationBoard: UInt8
    public let command: UInt8
    public let register: UInt8
    public let payload: Data
    public let counter: UInt32

    public init(
        sourceBoard: UInt8,
        destinationBoard: UInt8,
        command: UInt8,
        register: UInt8,
        payload: Data,
        counter: UInt32
    ) {
        self.sourceBoard = sourceBoard
        self.destinationBoard = destinationBoard
        self.command = command
        self.register = register
        self.payload = payload
        self.counter = counter
    }
}

/// Strictly read-only BLE protocol abstraction (`cmd = 0x01` reads + whitelisted `0x23:0x71` / `0x23:0x06`).
/// Deliberately omits `SET_PWD (0x5C)` and all vehicle-control / parameter-write operations.
public protocol NinebotReadOnlySessionProtocol: AnyObject {
    var kind: NinebotBLEProtocolKind { get }
    var isAuthenticated: Bool { get }
    var usesEncryptedFramingDuringHandshake: Bool { get }
    var lastAuthDiagnosticSummary: String? { get }

    func reset()
    func makePreCommChallenge(bleBoard: UInt8) throws -> Data
    func handlePreCommResponse(_ frame: Data, bleBoard: UInt8) throws -> Data
    func handleAuthResponse(_ frame: Data, bleBoard: UInt8) throws -> NinebotV2HandshakeInfo
    func makeShortHandshakeChallenge(bleBoard: UInt8) throws -> Data
    func handleShortHandshakeResponse(_ frame: Data) throws -> NinebotShortHandshakeInfo
    /// Strictly read-only register read frame (`cmd = 0x01`). Write/control commands are intentionally omitted.
    func makeReadRegisterFrame(board: UInt8, register: UInt8, readLength: UInt8) throws -> (wire: Data, counter: UInt32)
    /// Strictly whitelisted TFT screen projection command (`dst = 0x23, cmd = 0x71` only).
    func makeTFTProjectionFrame(tftBoard: UInt8, command: NinebotTFTProjectionCommand) throws -> (wire: Data, counter: UInt32)
    /// Strictly whitelisted 5-inch / 7-inch TFT overlay font color command (`dst = 0x23, cmd = 0x06 writeNR, idx = 0xF7` only).
    func makeTFTNaviThemeFrame(tftBoard: UInt8, appearance: NinebotTFTNaviThemeAppearance) throws -> (wire: Data, counter: UInt32)
    func parseEncryptedResponse(_ frame: Data) throws -> NinebotRegisterResponse
}

public extension NinebotReadOnlySessionProtocol {
    var usesEncryptedFramingDuringHandshake: Bool { true }
    var lastAuthDiagnosticSummary: String? { nil }

    func makeShortHandshakeChallenge(bleBoard: UInt8) throws -> Data {
        throw NinebotV2CryptoError.invalidFrameHeader
    }

    func handleShortHandshakeResponse(_ frame: Data) throws -> NinebotShortHandshakeInfo {
        throw NinebotV2CryptoError.invalidFrameHeader
    }
}

/// Concrete short-frame (`0x60/0x05 -> 0x60/0x06 -> 5A A5` SN-bound session) strictly read-only implementation.
public final class NinebotShortFrameReadOnlySession: NinebotReadOnlySessionProtocol {
    public let kind: NinebotBLEProtocolKind = .shortFrameAuth
    public let usesEncryptedFramingDuringHandshake: Bool = false
    public private(set) var isAuthenticated: Bool = false
    public private(set) var lastAuthDiagnosticSummary: String?

    private let snData: Data
    private let keyData: Data
    private let nonceProvider: () -> Data
    private let unixSecProvider: () -> UInt32

    private var pendingNonce8: Data?
    private var cipher: NinebotSNModeSessionCipher?

    public init(
        sn: Data,
        key: Data,
        nonceProvider: @escaping () -> Data = { NinebotShortFrameHandshake.randomNonce8() },
        unixSecProvider: @escaping () -> UInt32 = { UInt32(truncatingIfNeeded: Int64(Date().timeIntervalSince1970)) }
    ) throws {
        guard !sn.isEmpty else { throw NinebotV2CryptoError.invalidSNLength(0) }
        guard key.count == 16 else { throw NinebotV2CryptoError.invalidKeyLength(key.count) }
        self.snData = sn
        self.keyData = key
        self.nonceProvider = nonceProvider
        self.unixSecProvider = unixSecProvider
    }

    public func reset() {
        isAuthenticated = false
        lastAuthDiagnosticSummary = nil
        pendingNonce8 = nil
        cipher = nil
    }

    public func makePreCommChallenge(bleBoard: UInt8) throws -> Data {
        throw NinebotV2CryptoError.invalidFrameHeader
    }

    public func handlePreCommResponse(_ frame: Data, bleBoard: UInt8) throws -> Data {
        throw NinebotV2CryptoError.invalidFrameHeader
    }

    public func handleAuthResponse(_ frame: Data, bleBoard: UInt8) throws -> NinebotV2HandshakeInfo {
        throw NinebotV2CryptoError.invalidFrameHeader
    }

    public func makeShortHandshakeChallenge(bleBoard: UInt8) throws -> Data {
        reset()
        let nonce8 = nonceProvider()
        let (frame, usedNonce) = try NinebotShortFrameHandshake.buildChallenge(
            key: keyData,
            unixSec: unixSecProvider(),
            nonce8: nonce8,
            bleBoard: bleBoard
        )
        pendingNonce8 = usedNonce
        return frame
    }

    public func handleShortHandshakeResponse(_ frame: Data) throws -> NinebotShortHandshakeInfo {
        guard let nonce8 = pendingNonce8 else {
            lastAuthDiagnosticSummary = nil
            throw NinebotV2CryptoError.invalidFrameHeader
        }
        do {
            let info = try NinebotShortFrameHandshake.verifyResponse(
                frame: frame,
                sn: snData,
                key: keyData,
                nonce8: nonce8
            )
            lastAuthDiagnosticSummary = info.diagnosticSummary
            cipher = try NinebotSNModeSessionCipher(sn: snData, key: keyData)
            isAuthenticated = true
            return info
        } catch {
            lastAuthDiagnosticSummary = NinebotShortFrameHandshake.inspectDiagnostics(
                frame: frame,
                sn: snData,
                key: keyData,
                nonce8: nonce8
            )
            throw error
        }
    }

    public func makeReadRegisterFrame(board: UInt8, register: UInt8, readLength: UInt8) throws -> (wire: Data, counter: UInt32) {
        guard isAuthenticated, let cipher else {
            throw NinebotV2CryptoError.notAuthenticated
        }
        let (wire, ctr) = try cipher.encryptRead(board: board, register: register, readLength: readLength)
        return (wire, UInt32(ctr))
    }

    public func makeTFTProjectionFrame(tftBoard: UInt8, command: NinebotTFTProjectionCommand) throws -> (wire: Data, counter: UInt32) {
        guard isAuthenticated, let cipher else {
            throw NinebotV2CryptoError.notAuthenticated
        }
        let (wire, ctr) = try cipher.encryptTFTProjectionCommand(tftBoard: tftBoard, command: command)
        return (wire, UInt32(ctr))
    }

    public func makeTFTNaviThemeFrame(tftBoard: UInt8, appearance: NinebotTFTNaviThemeAppearance) throws -> (wire: Data, counter: UInt32) {
        guard isAuthenticated, let cipher else {
            throw NinebotV2CryptoError.notAuthenticated
        }
        let (wire, ctr) = try cipher.encryptTFTNaviThemeCommand(tftBoard: tftBoard, appearance: appearance)
        return (wire, UInt32(ctr))
    }

    public func parseEncryptedResponse(_ frame: Data) throws -> NinebotRegisterResponse {
        guard isAuthenticated, let cipher else {
            throw NinebotV2CryptoError.notAuthenticated
        }
        let (plain, ctr) = try cipher.decryptFrame(frame)
        let bytes = [UInt8](plain)
        guard bytes.count >= 7 else {
            throw NinebotV2CryptoError.frameTooShort(bytes.count)
        }
        let payloadLen = Int(bytes[2])
        guard 7 + payloadLen <= bytes.count else {
            throw NinebotV2CryptoError.frameTooShort(bytes.count)
        }
        return NinebotRegisterResponse(
            sourceBoard: bytes[3],
            destinationBoard: bytes[4],
            command: bytes[5],
            register: bytes[6],
            payload: Data(bytes[7..<(7 + payloadLen)]),
            counter: UInt32(ctr)
        )
    }
}

/// Concrete V2 (`0x5B PRE_COMM -> 0x5D AUTH -> 5A A5` encrypted session) strictly read-only protocol implementation.
public final class NinebotV2ReadOnlySession: NinebotReadOnlySessionProtocol {
    public let kind: NinebotBLEProtocolKind = .v2Auth
    public private(set) var isAuthenticated: Bool = false
    public private(set) var lastAuthDiagnosticSummary: String?

    private let bleName: String
    private let fallbackSN: String
    private let bleKeyData: Data
    private let advertisedSNLength: Int?
    private let cipher = NinebotV2SessionCipher()

    private var pendingPreCommIndex: UInt8 = 0
    private var pendingVehicleSN: Data?
    private var preCommCompleted: Bool = false

    public init(bleName: String, sn: String, bleKey: Data, advertisedSNLength: Int? = nil) throws {
        let cleanedName = bleName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedSN = sn.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleanedName.isEmpty, !cleanedSN.isEmpty else {
            throw NinebotV2CryptoError.invalidSNLength(0)
        }
        guard bleKey.count == 16 || bleKey.count == 32 else {
            throw NinebotV2CryptoError.invalidKeyLength(bleKey.count)
        }
        self.bleName = cleanedName
        self.fallbackSN = cleanedSN
        self.bleKeyData = bleKey
        self.advertisedSNLength = advertisedSNLength.flatMap { (1...64).contains($0) ? $0 : nil }
    }

    public func reset() {
        isAuthenticated = false
        lastAuthDiagnosticSummary = nil
        pendingPreCommIndex = 0
        pendingVehicleSN = nil
        preCommCompleted = false
        cipher.reset()
    }

    public func makePreCommChallenge(bleBoard: UInt8) throws -> Data {
        reset()
        cipher.configurePreComm(bleName: bleName)
        return try cipher.encryptPreComm(bleBoard: bleBoard).wire
    }

    public func handlePreCommResponse(_ frame: Data, bleBoard: UInt8) throws -> Data {
        let (plain, _) = try cipher.decryptFrame(frame)
        let bytes = [UInt8](plain)
        guard bytes.count >= 7,
              bytes[3] == bleBoard,
              bytes[4] == 0x3E,
              bytes[5] == 0x5B else {
            lastAuthDiagnosticSummary = "precomm_invalid_frame len=\(bytes.count)"
            throw NinebotV2CryptoError.invalidFrameHeader
        }
        let payloadLen = Int(bytes[2])
        guard 7 + payloadLen == bytes.count else {
            lastAuthDiagnosticSummary = "precomm_len_mismatch len=\(bytes.count) declared=\(payloadLen)"
            throw NinebotV2CryptoError.invalidFrameHeader
        }
        let idx = bytes[6]
        let payload = Data(bytes[7..<(7 + payloadLen)])
        let snLen = payload.count - 16
        lastAuthDiagnosticSummary = String(
            format: "0x5B src=0x%02X idx=%u payload=%dB snLen=%d paired=%@",
            bytes[3], idx, payload.count, snLen, idx != 0 ? "yes" : "no"
        )
        guard payload.count > 16, payload.count <= 80 else {
            throw NinebotV2CryptoError.invalidPreCommPayload(payload.count)
        }
        guard idx != 0 else {
            throw NinebotV2CryptoError.vehicleNotPaired
        }

        let authParam = Data(payload.prefix(16))
        let remainingSN = payload.count - 16
        let effectiveSNLen: Int
        if let advLen = advertisedSNLength, (1...64).contains(advLen), remainingSN >= advLen {
            effectiveSNLen = advLen
        } else {
            effectiveSNLen = remainingSN
        }
        let vehicleSN = Data(payload.dropFirst(16).prefix(effectiveSNLen))
        pendingPreCommIndex = idx
        pendingVehicleSN = vehicleSN
        preCommCompleted = true

        try cipher.activateAuthSession(bleKey: bleKeyData, authParam: authParam)
        return try cipher.encryptAuth(bleBoard: bleBoard, vehicleSN: vehicleSN).wire
    }

    public func handleAuthResponse(_ frame: Data, bleBoard: UInt8) throws -> NinebotV2HandshakeInfo {
        guard preCommCompleted, let vehicleSN = pendingVehicleSN else {
            throw NinebotV2CryptoError.invalidFrameHeader
        }
        let (plain, serial) = try cipher.decryptFrame(frame)
        let bytes = [UInt8](plain)
        guard bytes.count >= 7,
              bytes[3] == bleBoard,
              bytes[4] == 0x3E,
              bytes[5] == 0x5D else {
            lastAuthDiagnosticSummary = "auth_invalid_frame len=\(bytes.count) serial=\(serial)"
            throw NinebotV2CryptoError.invalidFrameHeader
        }
        let authIdx = bytes[6]
        let summary = String(
            format: "0x5D src=0x%02X idx=%u serial=%u preCommIdx=%u",
            bytes[3], authIdx, serial, pendingPreCommIndex
        )
        lastAuthDiagnosticSummary = summary
        guard authIdx == 1 else {
            throw NinebotV2CryptoError.authRejected(index: authIdx)
        }
        isAuthenticated = true
        let decodedSN = Self.printableASCII(vehicleSN) ?? fallbackSN
        return NinebotV2HandshakeInfo(
            sn: decodedSN,
            preCommIndex: pendingPreCommIndex,
            authIndex: authIdx,
            diagnosticSummary: summary
        )
    }

    public func makeReadRegisterFrame(board: UInt8, register: UInt8, readLength: UInt8) throws -> (wire: Data, counter: UInt32) {
        guard isAuthenticated else {
            throw NinebotV2CryptoError.notAuthenticated
        }
        return try cipher.encryptRead(board: board, register: register, readLength: readLength)
    }

    public func makeTFTProjectionFrame(tftBoard: UInt8, command: NinebotTFTProjectionCommand) throws -> (wire: Data, counter: UInt32) {
        guard isAuthenticated else {
            throw NinebotV2CryptoError.notAuthenticated
        }
        return try cipher.encryptTFTProjectionCommand(tftBoard: tftBoard, command: command)
    }

    public func makeTFTNaviThemeFrame(tftBoard: UInt8, appearance: NinebotTFTNaviThemeAppearance) throws -> (wire: Data, counter: UInt32) {
        guard isAuthenticated else {
            throw NinebotV2CryptoError.notAuthenticated
        }
        return try cipher.encryptTFTNaviThemeCommand(tftBoard: tftBoard, appearance: appearance)
    }

    public func parseEncryptedResponse(_ frame: Data) throws -> NinebotRegisterResponse {
        guard isAuthenticated else {
            throw NinebotV2CryptoError.notAuthenticated
        }
        let (plain, ctr) = try cipher.decryptFrame(frame)
        let bytes = [UInt8](plain)
        guard bytes.count >= 7 else {
            throw NinebotV2CryptoError.frameTooShort(bytes.count)
        }
        let payloadLen = Int(bytes[2])
        guard 7 + payloadLen <= bytes.count else {
            throw NinebotV2CryptoError.frameTooShort(bytes.count)
        }
        return NinebotRegisterResponse(
            sourceBoard: bytes[3],
            destinationBoard: bytes[4],
            command: bytes[5],
            register: bytes[6],
            payload: Data(bytes[7..<(7 + payloadLen)]),
            counter: ctr
        )
    }

    private static func printableASCII(_ data: Data) -> String? {
        guard !data.isEmpty, data.count <= 64 else { return nil }
        for b in data {
            guard b >= 0x20 && b <= 0x7E else { return nil }
        }
        return String(data: data, encoding: .ascii)
    }
}

// MARK: - BLE Notification Stream Reassembler (Short-Frame LEN+9 <-> Encrypted LEN+13)

/// Reassembles fragmented or coalesced `5A A5` frames from BLE NUS notifications.
/// Supports both short-frame handshake responses (`isEncryptedMode == false`, `LEN + 9` bytes)
/// and encrypted session frames (`isEncryptedMode == true`, `LEN + 13` bytes, `LEN <= 242`).
public final class NinebotFrameAccumulator {
    public var isEncryptedMode: Bool
    private var buffer = Data()
    private let maxBufferBytes: Int

    public init(maxBufferBytes: Int = 2048, isEncryptedMode: Bool = true) {
        self.maxBufferBytes = maxBufferBytes
        self.isEncryptedMode = isEncryptedMode
    }

    public func reset(isEncryptedMode: Bool = true) {
        self.isEncryptedMode = isEncryptedMode
        buffer.removeAll(keepingCapacity: true)
    }

    public func append(_ chunk: Data) {
        guard !chunk.isEmpty else { return }
        buffer.append(chunk)
        if buffer.count > maxBufferBytes {
            buffer.removeFirst(buffer.count - maxBufferBytes)
        }
    }

    /// Extracts at most one complete `5A A5` wire frame according to `isEncryptedMode`.
    public func extractNextFrame() -> Data? {
        while buffer.count >= 3 {
            guard let syncIndex = findSyncHeader(in: buffer) else {
                // Keep trailing 0x5A in case the next chunk starts with 0xA5
                if buffer.last == 0x5A {
                    buffer = Data([0x5A])
                } else {
                    buffer.removeAll(keepingCapacity: true)
                }
                return nil
            }
            if syncIndex > 0 {
                buffer.removeFirst(syncIndex)
            }
            guard buffer.count >= 3 else { return nil }
            let lenByte = Int(buffer[buffer.startIndex + 2])
            if isEncryptedMode && lenByte > NinebotV2SessionCipher.maxPayloadLength {
                // False 0x5A 0xA5 sync inside noise -> advance past 0x5A and resync
                buffer.removeFirst(1)
                continue
            }
            let totalLength = lenByte + (isEncryptedMode ? 13 : 9)
            guard buffer.count >= totalLength else {
                return nil
            }
            let frame = Data(buffer.prefix(totalLength))
            buffer.removeFirst(totalLength)
            return frame
        }
        return nil
    }

    public func feed(_ chunk: Data) -> [Data] {
        append(chunk)
        var frames: [Data] = []
        while let f = extractNextFrame() {
            frames.append(f)
        }
        return frames
    }

    private func findSyncHeader(in data: Data) -> Int? {
        let bytes = [UInt8](data)
        guard bytes.count >= 2 else { return nil }
        for i in 0..<(bytes.count - 1) {
            if bytes[i] == 0x5A && bytes[i + 1] == 0xA5 {
                return i
            }
        }
        return nil
    }
}
