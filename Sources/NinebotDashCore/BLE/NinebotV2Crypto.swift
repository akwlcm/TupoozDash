// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import CommonCrypto
import CryptoKit
import Foundation
#if canImport(Security)
import Security
#endif

// MARK: - Errors

public enum NinebotV2CryptoError: LocalizedError, Equatable, Sendable {
    case invalidKeyLength(Int)
    case invalidAuthParamLength(Int)
    case invalidNonceLength(Int)
    case invalidTagLength(Int)
    case invalidBlockLength(Int)
    case cryptoOperationFailed(Int32)
    case invalidFrameHeader
    case checksumMismatch
    case malformedHandshakeTLV
    case invalidPreCommPayload(Int)
    case vehicleNotPaired
    case authRejected(index: UInt8)
    case credentialExpiredOrMismatch(state: UInt8)
    case shortHandshakeRejected(status: UInt8)
    case missingHandshakeSignature
    case handshakeSignatureMismatch
    case invalidSNLength(Int)
    case counterZeroDowngrade
    case staleSerial
    case serialExhausted
    case macVerificationFailed
    case frameTooShort(Int)
    case payloadTooLarge(Int)
    case forbiddenTargetBoard(UInt8)
    case forbiddenPairingBoard(UInt8)
    case invalidPairingState
    case notAuthenticated

    public var errorDescription: String? {
        switch self {
        case .invalidKeyLength(let n): return "蓝牙密钥长度无效（实际 \(n) 字节）"
        case .invalidAuthParamLength(let n): return "车辆认证随机数长度无效（实际 \(n) 字节）"
        case .invalidNonceLength(let n): return "会话随机数长度无效（实际 \(n) 字节）"
        case .invalidTagLength(let n): return "校验标签长度无效（实际 \(n) 字节）"
        case .invalidBlockLength(let n): return "AES 块长度无效（实际 \(n) 字节）"
        case .cryptoOperationFailed(let code): return "AES-ECB 执行失败 (\(code))"
        case .invalidFrameHeader: return "无效的九号蓝牙帧头或指令码"
        case .checksumMismatch: return "握手帧校验和不匹配"
        case .malformedHandshakeTLV: return "握手应答字段格式损坏"
        case .invalidPreCommPayload(let n): return "0x5B 预通信负载长度无效（实际 \(n) 字节）"
        case .vehicleNotPaired: return "车辆尚未完成蓝牙配对（0x5B index=0）"
        case .authRejected(let idx): return "车辆拒绝了 0x5D 认证（index=\(idx)）"
        case .credentialExpiredOrMismatch(let state):
            return "离线蓝牙凭证已过期或与车辆不匹配（state=\(state)）"
        case .shortHandshakeRejected(let status):
            return "车辆拒绝了离线握手验证（status=\(status)）"
        case .missingHandshakeSignature: return "握手应答缺少校验签名字段"
        case .handshakeSignatureMismatch: return "握手应答签名校验不匹配"
        case .invalidSNLength(let n): return "车辆 SN 长度无效（实际 \(n) 字节）"
        case .counterZeroDowngrade: return "检测到 serial=0 降级异常帧，已拒绝"
        case .staleSerial: return "检测到过期或重放会话序号，已拒绝"
        case .serialExhausted: return "会话序号已达上限，需重新连接"
        case .macVerificationFailed: return "密文会话帧 MAC 校验失败"
        case .frameTooShort(let n): return "帧长度过短（\(n) 字节）"
        case .payloadTooLarge(let n): return "帧负载超长（\(n) 字节）"
        case .forbiddenTargetBoard(let board):
            return String(format: "安全拦截：禁止向非 TFT 板地址 0x%02X 发送投屏指令（仅允许 TFT 屏幕板）", board)
        case .forbiddenPairingBoard(let board):
            return String(format: "安全拦截：禁止向非蓝牙板地址 0x%02X 发送配对指令", board)
        case .invalidPairingState: return "当前蓝牙会话未处于配对阶段，禁止发送配对写密帧"
        case .notAuthenticated: return "蓝牙会话尚未通过认证"
        }
    }
}

// MARK: - Native CommonCrypto AES-128-ECB Primitive

enum NinebotAES128ECB {
    static func encryptBlock(_ block: [UInt8], key: [UInt8]) throws -> [UInt8] {
        guard key.count == kCCKeySizeAES128 else {
            throw NinebotV2CryptoError.invalidKeyLength(key.count)
        }
        guard block.count == kCCBlockSizeAES128 else {
            throw NinebotV2CryptoError.invalidBlockLength(block.count)
        }
        var out = [UInt8](repeating: 0, count: kCCBlockSizeAES128)
        var outLen = 0
        let status = CCCrypt(
            CCOperation(kCCEncrypt),
            CCAlgorithm(kCCAlgorithmAES),
            CCOptions(kCCOptionECBMode),
            key,
            kCCKeySizeAES128,
            nil,
            block,
            kCCBlockSizeAES128,
            &out,
            kCCBlockSizeAES128,
            &outLen
        )
        guard status == kCCSuccess, outLen == kCCBlockSizeAES128 else {
            throw NinebotV2CryptoError.cryptoOperationFailed(status)
        }
        return out
    }
}

private func constantTimeEqual(_ a: [UInt8], _ b: [UInt8]) -> Bool {
    guard a.count == b.count else { return false }
    var diff: UInt8 = 0
    for i in 0..<a.count {
        diff |= a[i] ^ b[i]
    }
    return diff == 0
}

// MARK: - V2 Handshake Info

public struct NinebotV2HandshakeInfo: Sendable, Equatable {
    public let sn: String
    public let preCommIndex: UInt8
    public let authIndex: UInt8
    public let diagnosticSummary: String

    public init(
        sn: String,
        preCommIndex: UInt8,
        authIndex: UInt8,
        diagnosticSummary: String = ""
    ) {
        self.sn = sn
        self.preCommIndex = preCommIndex
        self.authIndex = authIndex
        self.diagnosticSummary = diagnosticSummary
    }
}

// MARK: - V2 Session Cipher (0x5B PRE_COMM -> 0x5D AUTH -> 5A A5 Encrypted Read-Only Session)

/// Strictly read-only Ninebot V2 BLE encryption primitive & frame builder.
/// - Implements the standard Ninebot V2 framing (`5A A5 LEN`, 13-byte overhead, `LEN <= 242`):
///   - `serial == 0` (`0x5B PRE_COMM` only): seed-masked XOR + 16-bit inverted sum checksum over body.
///   - `serial > 0` (`0x5D AUTH` and session reads): AES-128-CTR body + 4-byte CBC-MAC + 16-bit rolling serial.
/// - Deliberately omits `SET_PWD (0x5C)` and all vehicle-control/parameter-write commands by design.
public final class NinebotV2SessionCipher {
    public static let maxPayloadLength = 242

    static let seedConstant: [UInt8] = [
        0x97, 0xCF, 0xB8, 0x02, 0x84, 0x41, 0x43, 0xDE,
        0x56, 0x00, 0x2B, 0x3B, 0x34, 0x78, 0x0A, 0x5D
    ]

    public private(set) var aesKey: Data
    private var aesKeyBytes: [UInt8]
    private var authPrefix8: [UInt8] = [UInt8](repeating: 0, count: 8)
    private var isAuthSessionActive: Bool = false
    private var isPairingSessionActive: Bool = false
    public private(set) var txCounter: UInt32 = 0
    public private(set) var rxCounter: UInt32 = 0

    public init() {
        let initial = Self.deriveKey(first: nil, second: nil)
        self.aesKeyBytes = initial
        self.aesKey = Data(initial)
    }

    /// Internal initializer for deterministic serial-rollover unit tests.
    init(txCounter: UInt32, rxCounter: UInt32) {
        let initial = Self.deriveKey(first: nil, second: nil)
        self.aesKeyBytes = initial
        self.aesKey = Data(initial)
        self.txCounter = txCounter
        self.rxCounter = rxCounter
    }

    /// Extracts the last 16 UTF-8 bytes of a vehicle's BLE broadcast name for `0x5B PRE_COMM` key derivation.
    public static func bleNameKeyMaterial(_ bleName: String) -> Data {
        Data(bleName.utf8.suffix(16))
    }

    /// Derives the 16-byte V2 AES key: `SHA1(pad16(first) || pad16(second))[0..<16]`.
    /// A `nil` operand substitutes the fixed 16-byte V2 seed constant.
    public static func deriveKey(first: Data?, second: Data?) -> [UInt8] {
        func pad16(_ value: Data?) -> [UInt8] {
            guard let value else { return seedConstant }
            var out = Array(value.prefix(16))
            if out.count < 16 {
                out.append(contentsOf: repeatElement(0, count: 16 - out.count))
            }
            return out
        }
        var material = [UInt8]()
        material.reserveCapacity(32)
        material.append(contentsOf: pad16(first))
        material.append(contentsOf: pad16(second))
        let digest = Insecure.SHA1.hash(data: material)
        return Array(digest.prefix(16))
    }

    /// 16-bit bitwise-inverted byte sum over encrypted-frame plaintext body (`SRC .. end`), little-endian on wire.
    static func preCommChecksum(_ body: [UInt8]) -> UInt16 {
        var total: UInt16 = 0
        for b in body {
            total &+= UInt16(b)
        }
        return ~total
    }

    public func reset() {
        txCounter = 0
        rxCounter = 0
        isAuthSessionActive = false
        isPairingSessionActive = false
        authPrefix8 = [UInt8](repeating: 0, count: 8)
        setDerivedKey(first: nil, second: nil)
    }

    /// Configures `serial == 0` key state for `0x5B PRE_COMM` using the vehicle's BLE name (last 16 UTF-8 bytes).
    public func configurePreComm(bleName: String) {
        reset()
        setDerivedKey(first: Self.bleNameKeyMaterial(bleName), second: nil)
    }

    /// Transitions from `0x5B PRE_COMM` into explicit owner-confirmed pairing mode (`0x5C SET_PWD`),
    /// deriving the session key from `(bleNameSuffix16, authParam)` with rolling serials starting at `2`.
    /// Read-only sessions (`NinebotV2ReadOnlySession`) never call this method.
    public func activatePairingSession(bleName: String, authParam: Data) throws {
        guard authParam.count == 16 else {
            throw NinebotV2CryptoError.invalidAuthParamLength(authParam.count)
        }
        authPrefix8 = Array(authParam.prefix(8))
        txCounter = 1
        rxCounter = 1
        isAuthSessionActive = false
        isPairingSessionActive = true
        setDerivedKey(first: Self.bleNameKeyMaterial(bleName), second: authParam)
    }

    /// Transitions an active pairing session directly into `0x5D AUTH` after receiving vehicle confirmation
    /// (`0x5C index == 1`), switching the AES key to `deriveKey(newKey, authParam)` while preserving the
    /// active rolling `txCounter`/`rxCounter` sequence.
    public func transitionPairingToAuthSession(bleKey: Data, authParam: Data) throws {
        guard isPairingSessionActive else {
            throw NinebotV2CryptoError.invalidPairingState
        }
        guard bleKey.count == 32 else {
            throw NinebotV2CryptoError.invalidKeyLength(bleKey.count)
        }
        guard authParam.count == 16 else {
            throw NinebotV2CryptoError.invalidAuthParamLength(authParam.count)
        }
        authPrefix8 = Array(authParam.prefix(8))
        isPairingSessionActive = false
        isAuthSessionActive = true
        setDerivedKey(first: bleKey, second: authParam)
    }

    /// Transitions from `0x5B PRE_COMM` into `serial >= 2` authenticated V2 session mode (`0x5D AUTH` and reads).
    /// Accepts 16-byte or 32-byte user-supplied V2 key material (first 16 bytes participate in SHA-1 derivation).
    public func activateAuthSession(bleKey: Data, authParam: Data) throws {
        guard bleKey.count == 16 || bleKey.count == 32 else {
            throw NinebotV2CryptoError.invalidKeyLength(bleKey.count)
        }
        guard authParam.count == 16 else {
            throw NinebotV2CryptoError.invalidAuthParamLength(authParam.count)
        }
        authPrefix8 = Array(authParam.prefix(8))
        txCounter = 1
        rxCounter = 1
        isPairingSessionActive = false
        isAuthSessionActive = true
        setDerivedKey(first: bleKey, second: authParam)
    }

    /// Internal setter used by unit tests (e.g., rollover vectors) to configure key & nonce without resetting counters.
    func setKeyAndAuthParamForTesting(first: Data?, second: Data?, authParam: Data) throws {
        guard authParam.count == 16 else {
            throw NinebotV2CryptoError.invalidAuthParamLength(authParam.count)
        }
        authPrefix8 = Array(authParam.prefix(8))
        setDerivedKey(first: first, second: second)
    }

    private func setDerivedKey(first: Data?, second: Data?) {
        let derived = Self.deriveKey(first: first, second: second)
        aesKeyBytes = derived
        aesKey = Data(derived)
    }

    // MARK: - Strictly Read-Only & Whitelisted Outbound Frame Builders (NO 0x5C SET_PWD)

    /// Builds a `serial == 0` `0x5B PRE_COMM` challenge frame (`3E -> bleBoard, cmd=0x5B, idx=0x00, len=0`).
    public func encryptPreComm(bleBoard: UInt8 = 0x04) throws -> (wire: Data, counter: UInt32) {
        let plain = Data([0x5A, 0xA5, 0x00, 0x3E, bleBoard, 0x5B, 0x00])
        return try encryptFrameInternal(plain)
    }

    /// Builds an encrypted `0x5C SET_PWD` frame (`3E -> bleBoard, cmd=0x5C, idx=0x00, payload=32B random key`).
    /// Strictly gated to explicit owner-confirmed pairing sessions (`isPairingSessionActive && !isAuthSessionActive`)
    /// targeting only a BLE board (never DIS/VCU/TFT/App boards).
    public func encryptSetPassword(bleBoard: UInt8 = 0x04, newKey: Data) throws -> (wire: Data, counter: UInt32) {
        guard isPairingSessionActive && !isAuthSessionActive else {
            throw NinebotV2CryptoError.invalidPairingState
        }
        guard bleBoard != 0x01,
              bleBoard != 0x09,
              bleBoard != 0x16,
              bleBoard != 0x23,
              bleBoard != 0x3E else {
            throw NinebotV2CryptoError.forbiddenPairingBoard(bleBoard)
        }
        guard newKey.count == 32 else {
            throw NinebotV2CryptoError.invalidKeyLength(newKey.count)
        }
        var plain = Data(capacity: 7 + newKey.count)
        plain.append(contentsOf: [0x5A, 0xA5, UInt8(newKey.count), 0x3E, bleBoard, 0x5C, 0x00])
        plain.append(newKey)
        return try encryptFrameInternal(plain)
    }

    /// Builds an encrypted `0x5D AUTH` frame (`3E -> bleBoard, cmd=0x5D, idx=0x00, payload=vehicleSN`).
    public func encryptAuth(bleBoard: UInt8 = 0x04, vehicleSN: Data) throws -> (wire: Data, counter: UInt32) {
        guard !vehicleSN.isEmpty, vehicleSN.count <= 64 else {
            throw NinebotV2CryptoError.invalidSNLength(vehicleSN.count)
        }
        var plain = Data(capacity: 7 + vehicleSN.count)
        plain.append(contentsOf: [0x5A, 0xA5, UInt8(vehicleSN.count), 0x3E, bleBoard, 0x5D, 0x00])
        plain.append(vehicleSN)
        return try encryptFrameInternal(plain)
    }

    /// Strictly read-only register query (`cmd = 0x01` hardcoded; write/control commands are prohibited by design).
    public func encryptRead(board: UInt8, register: UInt8, readLength: UInt8) throws -> (wire: Data, counter: UInt32) {
        let plain = Data([0x5A, 0xA5, 0x01, 0x3E, board, 0x01, register, readLength])
        return try encryptFrameInternal(plain)
    }

    /// Strictly whitelisted TFT projection command (`cmd = 0x71`, closed enum `NinebotTFTProjectionCommand` only).
    /// Explicitly rejects vehicle control / telemetry boards (`0x01` DIS, `0x04` BLE, `0x09` VCU, `0x16` Scooter VCU, `0x3E` App).
    public func encryptTFTProjectionCommand(
        tftBoard: UInt8 = 0x23,
        command: NinebotTFTProjectionCommand
    ) throws -> (wire: Data, counter: UInt32) {
        guard tftBoard != 0x01,
              tftBoard != 0x04,
              tftBoard != 0x09,
              tftBoard != 0x16,
              tftBoard != 0x3E else {
            throw NinebotV2CryptoError.forbiddenTargetBoard(tftBoard)
        }
        let payload = command.payloadBytes
        var plain = Data(capacity: 7 + payload.count)
        plain.append(contentsOf: [0x5A, 0xA5, UInt8(payload.count), 0x3E, tftBoard, 0x71, command.indexByte])
        plain.append(contentsOf: payload)
        return try encryptFrameInternal(plain)
    }

    /// Strictly whitelisted 5-inch / 7-inch TFT projection overlay font appearance command (`cmd = 0x06 writeNR, idx = 0xF7`).
    /// Closed enum `NinebotTFTNaviThemeAppearance` restricts payload to `[01 00 01 00]` (night/white) or `[01 00 00 00]` (day/black).
    /// Enforces a strict single-board whitelist (`tftBoard == 0x23` ONLY) and requires an active encrypted session (`serial >= 2`)
    /// before consuming a rolling counter or constructing any ciphertext.
    public func encryptTFTNaviThemeCommand(
        tftBoard: UInt8 = 0x23,
        appearance: NinebotTFTNaviThemeAppearance
    ) throws -> (wire: Data, counter: UInt32) {
        guard tftBoard == 0x23 else {
            throw NinebotV2CryptoError.forbiddenTargetBoard(tftBoard)
        }
        guard isAuthSessionActive && txCounter >= 1 else {
            throw NinebotV2CryptoError.notAuthenticated
        }
        let payload = appearance.payloadBytes
        var plain = Data(capacity: 7 + payload.count)
        plain.append(contentsOf: [0x5A, 0xA5, UInt8(payload.count), 0x3E, 0x23, 0x06, 0xF7])
        plain.append(contentsOf: payload)
        return try encryptFrameInternal(plain)
    }

    // MARK: - Inbound Decryption

    /// Decrypts a received `5A A5` V2 wire frame (`LEN + 13` bytes), validating checksum (`serial == 0`)
    /// or 4-byte CBC-MAC + monotonically increasing 32-bit rolling serial (`serial > 0`).
    public func decryptFrame(_ frame: Data) throws -> (plain: Data, counter: UInt32) {
        let bytes = [UInt8](frame)
        guard bytes.count >= 13 else {
            throw NinebotV2CryptoError.frameTooShort(bytes.count)
        }
        guard bytes[0] == 0x5A, bytes[1] == 0xA5 else {
            throw NinebotV2CryptoError.invalidFrameHeader
        }
        let payloadLen = Int(bytes[2])
        guard payloadLen <= Self.maxPayloadLength else {
            throw NinebotV2CryptoError.payloadTooLarge(payloadLen)
        }
        guard bytes.count == payloadLen + 13 else {
            throw NinebotV2CryptoError.invalidFrameHeader
        }

        let tailOffset = bytes.count - 6
        let header = Array(bytes[0..<3])
        let encBody = Array(bytes[3..<tailOffset])
        let lowSerial = (UInt32(bytes[tailOffset + 4]) << 8) | UInt32(bytes[tailOffset + 5])

        var highSerial = rxCounter & 0xFFFF_0000
        if (lowSerial & 0x8000) == 0 && (rxCounter & 0x8000) != 0 {
            guard highSerial < 0xFFFF_0000 else {
                throw NinebotV2CryptoError.serialExhausted
            }
            highSerial &+= 0x1_0000
        }
        let serial = highSerial | lowSerial

        if serial == 0 {
            // Reject downgrade/replayed serial=0 frames once serial mode has begun.
            guard rxCounter == 0 && txCounter == 0 else {
                throw NinebotV2CryptoError.counterZeroDowngrade
            }
            let mask = try NinebotAES128ECB.encryptBlock(Self.seedConstant, key: aesKeyBytes)
            var body = [UInt8](repeating: 0, count: encBody.count)
            for i in 0..<encBody.count {
                body[i] = encBody[i] ^ mask[i % 16]
            }
            let rxSum = UInt16(bytes[tailOffset + 2]) | (UInt16(bytes[tailOffset + 3]) << 8)
            guard Self.preCommChecksum(body) == rxSum else {
                throw NinebotV2CryptoError.checksumMismatch
            }
            return (Data(header + body), 0)
        }

        guard serial > rxCounter else {
            throw NinebotV2CryptoError.staleSerial
        }

        let nonce12 = makeNonce12(serial: serial)
        let decBody = try ctrXOR(encBody, nonce12: nonce12)
        let expectedTag = try cbcMACTag(header: header, body: decBody, nonce12: nonce12)
        let receivedTag = Array(bytes[tailOffset..<(tailOffset + 4)])
        guard constantTimeEqual(receivedTag, expectedTag) else {
            throw NinebotV2CryptoError.macVerificationFailed
        }

        rxCounter = serial
        return (Data(header + decBody), serial)
    }

    // MARK: - Internal Encryption & Offline Mock Vehicle Helpers

    func encryptFrameInternal(_ plain: Data, forcedCounter: UInt32? = nil) throws -> (wire: Data, counter: UInt32) {
        let pt = [UInt8](plain)
        guard pt.count >= 7 else {
            throw NinebotV2CryptoError.frameTooShort(pt.count)
        }
        guard pt[0] == 0x5A, pt[1] == 0xA5 else {
            throw NinebotV2CryptoError.invalidFrameHeader
        }
        let payloadLen = Int(pt[2])
        guard payloadLen <= Self.maxPayloadLength else {
            throw NinebotV2CryptoError.payloadTooLarge(payloadLen)
        }
        guard pt.count == payloadLen + 7 else {
            throw NinebotV2CryptoError.invalidFrameHeader
        }

        let header = Array(pt[0..<3])
        let body = Array(pt[3..<pt.count])

        let serial: UInt32
        if let forcedCounter {
            serial = forcedCounter
        } else {
            let previous = max(txCounter, rxCounter)
            if previous == 0 {
                serial = 0
            } else {
                guard previous < UInt32.max else {
                    throw NinebotV2CryptoError.serialExhausted
                }
                serial = previous + 1
            }
        }

        if serial == 0 {
            let mask = try NinebotAES128ECB.encryptBlock(Self.seedConstant, key: aesKeyBytes)
            var encBody = [UInt8](repeating: 0, count: body.count)
            for i in 0..<body.count {
                encBody[i] = body[i] ^ mask[i % 16]
            }
            let sum = Self.preCommChecksum(body)
            var wire = Data(capacity: pt.count + 6)
            wire.append(contentsOf: header)
            wire.append(contentsOf: encBody)
            wire.append(contentsOf: [0x00, 0x00, UInt8(sum & 0xFF), UInt8((sum >> 8) & 0xFF), 0x00, 0x00])
            return (wire, 0)
        }

        let nonce12 = makeNonce12(serial: serial)
        let encBody = try ctrXOR(body, nonce12: nonce12)
        let tag = try cbcMACTag(header: header, body: body, nonce12: nonce12)

        var wire = Data(capacity: pt.count + 6)
        wire.append(contentsOf: header)
        wire.append(contentsOf: encBody)
        wire.append(contentsOf: tag)
        wire.append(UInt8((serial >> 8) & 0xFF))
        wire.append(UInt8(serial & 0xFF))
        if forcedCounter == nil {
            txCounter = serial
        }
        return (wire, serial)
    }

    /// Synthesizes a vehicle-to-app `0x5B PRE_COMM` response (`serial == 0`) for offline Mock Transport tests.
    public func encryptMockVehiclePreCommResponse(
        sourceBoard: UInt8 = 0x04,
        pairedIndex: UInt8 = 0x01,
        authParam: Data,
        vehicleSN: Data
    ) throws -> Data {
        guard authParam.count == 16 else {
            throw NinebotV2CryptoError.invalidAuthParamLength(authParam.count)
        }
        var payload = Data(capacity: authParam.count + vehicleSN.count)
        payload.append(authParam)
        payload.append(vehicleSN)
        var plain = Data(capacity: 7 + payload.count)
        plain.append(contentsOf: [0x5A, 0xA5, UInt8(payload.count), sourceBoard, 0x3E, 0x5B, pairedIndex])
        plain.append(payload)
        return try encryptFrameInternal(plain, forcedCounter: 0).wire
    }

    /// Synthesizes a vehicle-to-app `0x5C SET_PWD` response (`dst = 0x3E, cmd = 0x5C, idx = statusIndex`) for offline tests.
    /// `statusIndex == 0` indicates vehicle ready / awaiting P button; `statusIndex == 1` indicates P button confirmed.
    public func encryptMockVehicleSetPasswordResponse(
        sourceBoard: UInt8 = 0x04,
        statusIndex: UInt8,
        counter: UInt32
    ) throws -> Data {
        let plain = Data([0x5A, 0xA5, 0x00, sourceBoard, 0x3E, 0x5C, statusIndex])
        return try encryptFrameInternal(plain, forcedCounter: counter).wire
    }

    /// Synthesizes a vehicle-to-app `0x5D AUTH` response (`dst = 0x3E, cmd = 0x5D, idx = authIndex`) for offline tests.
    public func encryptMockVehicleAuthResponse(
        sourceBoard: UInt8 = 0x04,
        authIndex: UInt8 = 0x01,
        counter: UInt32
    ) throws -> Data {
        let plain = Data([0x5A, 0xA5, 0x00, sourceBoard, 0x3E, 0x5D, authIndex])
        return try encryptFrameInternal(plain, forcedCounter: counter).wire
    }

    /// Synthesizes a vehicle-to-app encrypted read response (`dst = 0x3E, cmd = 0x04`) for offline Mock Transport tests.
    public func encryptMockVehicleReadResponse(
        sourceBoard: UInt8,
        register: UInt8,
        payload: Data,
        counter: UInt32
    ) throws -> Data {
        var plain = Data(capacity: 7 + payload.count)
        plain.append(contentsOf: [0x5A, 0xA5, UInt8(payload.count), sourceBoard, 0x3E, 0x04, register])
        plain.append(payload)
        return try encryptFrameInternal(plain, forcedCounter: counter).wire
    }

    /// Synthesizes a TFT-to-app encrypted projection frame (`src = tftBoard, dst = 0x3E, cmd = 0x71`) for offline tests.
    public func encryptMockVehicleTFTFrame(
        sourceBoard: UInt8 = 0x23,
        index: UInt8,
        payload: Data,
        counter: UInt32
    ) throws -> Data {
        var plain = Data(capacity: 7 + payload.count)
        plain.append(contentsOf: [0x5A, 0xA5, UInt8(payload.count), sourceBoard, 0x3E, 0x71, index])
        plain.append(payload)
        return try encryptFrameInternal(plain, forcedCounter: counter).wire
    }

    private func makeNonce12(serial: UInt32) -> [UInt8] {
        [
            UInt8((serial >> 24) & 0xFF),
            UInt8((serial >> 16) & 0xFF),
            UInt8((serial >> 8) & 0xFF),
            UInt8(serial & 0xFF)
        ] + authPrefix8
    }

    private func cbcMACTag(header: [UInt8], body: [UInt8], nonce12: [UInt8]) throws -> [UInt8] {
        guard body.count <= 255 else {
            throw NinebotV2CryptoError.payloadTooLarge(body.count)
        }
        let b0: [UInt8] = [0x59] + nonce12 + [0x00, 0x00, UInt8(body.count)]
        var x = try NinebotAES128ECB.encryptBlock(b0, key: aesKeyBytes)

        var aad = [UInt8](repeating: 0, count: 16)
        aad[0] = header[0]
        aad[1] = header[1]
        aad[2] = header[2]
        for i in 0..<16 { x[i] ^= aad[i] }
        x = try NinebotAES128ECB.encryptBlock(x, key: aesKeyBytes)

        for off in stride(from: 0, to: body.count, by: 16) {
            let end = min(off + 16, body.count)
            for j in 0..<(end - off) {
                x[j] ^= body[off + j]
            }
            x = try NinebotAES128ECB.encryptBlock(x, key: aesKeyBytes)
        }

        let s0 = try NinebotAES128ECB.encryptBlock([0x01] + nonce12 + [0x00, 0x00, 0x00], key: aesKeyBytes)
        return (0..<4).map { x[$0] ^ s0[$0] }
    }

    private func ctrXOR(_ data: [UInt8], nonce12: [UInt8]) throws -> [UInt8] {
        guard !data.isEmpty else { return [] }
        var out = [UInt8](repeating: 0, count: data.count)
        var blockIndex: UInt8 = 1
        for off in stride(from: 0, to: data.count, by: 16) {
            let ks = try NinebotAES128ECB.encryptBlock([0x01] + nonce12 + [0x00, 0x00, blockIndex], key: aesKeyBytes)
            let end = min(off + 16, data.count)
            for j in 0..<(end - off) {
                out[off + j] = data[off + j] ^ ks[j]
            }
            blockIndex &+= 1
        }
        return out
    }
}

// MARK: - Short-Frame Offline Handshake (`0x60/0x05 -> 0x60/0x06`) & SN-Bound Session Cipher

enum NinebotShortFrameCCM {
    static func encrypt(
        key: Data,
        nonce: Data,
        plaintext: Data,
        aad: Data = Data(),
        tagLength: Int = 16
    ) throws -> Data {
        let keyBytes = [UInt8](key)
        let nonceBytes = [UInt8](nonce)
        let ptBytes = [UInt8](plaintext)
        let aadBytes = [UInt8](aad)

        try validateParams(keyCount: keyBytes.count, nonceCount: nonceBytes.count, tagLength: tagLength)
        let L = 15 - nonceBytes.count

        let rawTag = try computeCBCMAC(
            key: keyBytes,
            nonce: nonceBytes,
            plaintext: ptBytes,
            aad: aadBytes,
            tagLength: tagLength,
            L: L
        )
        let s0 = try NinebotAES128ECB.encryptBlock(makeCounterBlock(nonce: nonceBytes, counter: 0, L: L), key: keyBytes)
        var encTag = [UInt8](repeating: 0, count: tagLength)
        for i in 0..<tagLength {
            encTag[i] = rawTag[i] ^ s0[i]
        }

        let ct = try ctrCrypt(key: keyBytes, nonce: nonceBytes, input: ptBytes, L: L)
        var out = Data(capacity: ct.count + tagLength)
        out.append(contentsOf: ct)
        out.append(contentsOf: encTag)
        return out
    }

    static func decrypt(
        key: Data,
        nonce: Data,
        ciphertextAndTag: Data,
        aad: Data = Data(),
        tagLength: Int = 16
    ) throws -> Data? {
        let keyBytes = [UInt8](key)
        let nonceBytes = [UInt8](nonce)
        let aadBytes = [UInt8](aad)

        try validateParams(keyCount: keyBytes.count, nonceCount: nonceBytes.count, tagLength: tagLength)
        guard ciphertextAndTag.count >= tagLength else { return nil }

        let L = 15 - nonceBytes.count
        let allBytes = [UInt8](ciphertextAndTag)
        let ctCount = allBytes.count - tagLength
        let ctBytes = Array(allBytes[0..<ctCount])
        let rxEncTag = Array(allBytes[ctCount..<allBytes.count])

        let ptBytes = try ctrCrypt(key: keyBytes, nonce: nonceBytes, input: ctBytes, L: L)
        let s0 = try NinebotAES128ECB.encryptBlock(makeCounterBlock(nonce: nonceBytes, counter: 0, L: L), key: keyBytes)
        var rxRawTag = [UInt8](repeating: 0, count: tagLength)
        for i in 0..<tagLength {
            rxRawTag[i] = rxEncTag[i] ^ s0[i]
        }

        let expectedTag = try computeCBCMAC(
            key: keyBytes,
            nonce: nonceBytes,
            plaintext: ptBytes,
            aad: aadBytes,
            tagLength: tagLength,
            L: L
        )
        guard constantTimeEqual(rxRawTag, expectedTag) else { return nil }
        return Data(ptBytes)
    }

    private static func validateParams(keyCount: Int, nonceCount: Int, tagLength: Int) throws {
        guard keyCount == 16 else { throw NinebotV2CryptoError.invalidKeyLength(keyCount) }
        guard (7...13).contains(nonceCount) else { throw NinebotV2CryptoError.invalidNonceLength(nonceCount) }
        guard (4...16).contains(tagLength), tagLength % 2 == 0 else {
            throw NinebotV2CryptoError.invalidTagLength(tagLength)
        }
    }

    private static func makeCounterBlock(nonce: [UInt8], counter: UInt64, L: Int) -> [UInt8] {
        var blk = [UInt8](repeating: 0, count: 16)
        blk[0] = UInt8(L - 1)
        for i in 0..<nonce.count {
            blk[1 + i] = nonce[i]
        }
        var c = counter
        for i in 0..<L {
            blk[15 - i] = UInt8(c & 0xFF)
            c >>= 8
        }
        return blk
    }

    private static func computeCBCMAC(
        key: [UInt8],
        nonce: [UInt8],
        plaintext: [UInt8],
        aad: [UInt8],
        tagLength: Int,
        L: Int
    ) throws -> [UInt8] {
        var b0 = [UInt8](repeating: 0, count: 16)
        let aadFlag: UInt8 = aad.isEmpty ? 0x00 : 0x40
        let mPrime = UInt8((tagLength - 2) / 2)
        let lPrime = UInt8(L - 1)
        b0[0] = aadFlag | (mPrime << 3) | lPrime
        for i in 0..<nonce.count {
            b0[1 + i] = nonce[i]
        }
        var msgLen = UInt64(plaintext.count)
        for i in 0..<L {
            b0[15 - i] = UInt8(msgLen & 0xFF)
            msgLen >>= 8
        }

        var x = try NinebotAES128ECB.encryptBlock(b0, key: key)

        if !aad.isEmpty {
            guard aad.count < 0xFF00 else { throw NinebotV2CryptoError.payloadTooLarge(aad.count) }
            var aadPadded: [UInt8] = []
            aadPadded.reserveCapacity(2 + aad.count + 16)
            aadPadded.append(UInt8((aad.count >> 8) & 0xFF))
            aadPadded.append(UInt8(aad.count & 0xFF))
            aadPadded.append(contentsOf: aad)
            let rem = aadPadded.count % 16
            if rem != 0 {
                aadPadded.append(contentsOf: repeatElement(0, count: 16 - rem))
            }
            for off in stride(from: 0, to: aadPadded.count, by: 16) {
                for j in 0..<16 { x[j] ^= aadPadded[off + j] }
                x = try NinebotAES128ECB.encryptBlock(x, key: key)
            }
        }

        if !plaintext.isEmpty {
            for off in stride(from: 0, to: plaintext.count, by: 16) {
                let end = min(off + 16, plaintext.count)
                for j in 0..<(end - off) {
                    x[j] ^= plaintext[off + j]
                }
                x = try NinebotAES128ECB.encryptBlock(x, key: key)
            }
        }
        return Array(x[0..<tagLength])
    }

    private static func ctrCrypt(key: [UInt8], nonce: [UInt8], input: [UInt8], L: Int) throws -> [UInt8] {
        guard !input.isEmpty else { return [] }
        var out = [UInt8](repeating: 0, count: input.count)
        var blockIndex: UInt64 = 1
        for off in stride(from: 0, to: input.count, by: 16) {
            let ks = try NinebotAES128ECB.encryptBlock(makeCounterBlock(nonce: nonce, counter: blockIndex, L: L), key: key)
            let end = min(off + 16, input.count)
            for j in 0..<(end - off) {
                out[off + j] = input[off + j] ^ ks[j]
            }
            blockIndex += 1
        }
        return out
    }
}

public struct NinebotShortHandshakeInfo: Sendable, Equatable {
    public let keyState: UInt8
    public let authOK: UInt8
    public let sn: String
    public let pn: String
    public let diagnosticSummary: String

    public init(
        keyState: UInt8,
        authOK: UInt8,
        sn: String,
        pn: String = "",
        diagnosticSummary: String = ""
    ) {
        self.keyState = keyState
        self.authOK = authOK
        self.sn = sn
        self.pn = pn
        self.diagnosticSummary = diagnosticSummary
    }
}

public enum NinebotShortFrameHandshake {
    /// Standard Ninebot short-frame checksum: `(~sum(data)) & 0xFFFF`, little-endian 2 bytes over `LEN .. payloadEnd`.
    public static func checksum(_ data: Data) -> Data {
        var total: UInt32 = 0
        for byte in data {
            total &+= UInt32(byte)
        }
        let inv = UInt16((~total) & 0xFFFF)
        return Data([UInt8(inv & 0xFF), UInt8((inv >> 8) & 0xFF)])
    }

    public static func randomNonce8() -> Data {
        var bytes = [UInt8](repeating: 0, count: 8)
        #if canImport(Security)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status != errSecSuccess {
            for i in 0..<bytes.count {
                bytes[i] = UInt8.random(in: 0...255)
            }
        }
        #else
        for i in 0..<bytes.count {
            bytes[i] = UInt8.random(in: 0...255)
        }
        #endif
        return Data(bytes)
    }

    /// Builds a read-only `0x60/0x05` short-frame offline authentication challenge (`LEN + 9` bytes).
    public static func buildChallenge(
        key: Data,
        unixSec: UInt32 = UInt32(truncatingIfNeeded: Int64(Date().timeIntervalSince1970)),
        nonce8: Data? = nil,
        bleBoard: UInt8 = 0x04
    ) throws -> (frame: Data, nonce8: Data) {
        guard key.count == 16 else { throw NinebotV2CryptoError.invalidKeyLength(key.count) }
        let chosenNonce = nonce8 ?? randomNonce8()
        guard chosenNonce.count == 8 else { throw NinebotV2CryptoError.invalidNonceLength(chosenNonce.count) }

        let plain6 = Data([
            0x0C, 0x04,
            UInt8(unixSec & 0xFF),
            UInt8((unixSec >> 8) & 0xFF),
            UInt8((unixSec >> 16) & 0xFF),
            UInt8((unixSec >> 24) & 0xFF)
        ])
        let sealed = try NinebotShortFrameCCM.encrypt(
            key: key,
            nonce: chosenNonce,
            plaintext: plain6,
            aad: Data(),
            tagLength: 16
        )

        var payload = Data(capacity: 2 + sealed.count + 2 + chosenNonce.count)
        payload.append(contentsOf: [0x13, UInt8(sealed.count)])
        payload.append(sealed)
        payload.append(contentsOf: [0x02, UInt8(chosenNonce.count)])
        payload.append(chosenNonce)

        var body = Data(capacity: 5 + payload.count)
        body.append(contentsOf: [UInt8(payload.count), 0x3E, bleBoard, 0x60, 0x05])
        body.append(payload)

        var frame = Data(capacity: 2 + body.count + 2)
        frame.append(contentsOf: [0x5A, 0xA5])
        frame.append(body)
        frame.append(checksum(body))
        return (frame, chosenNonce)
    }

    public static func parseTLVEntries(_ buf: Data) throws -> [(tag: UInt8, value: Data)] {
        let bytes = [UInt8](buf)
        var out: [(tag: UInt8, value: Data)] = []
        var i = 0
        while i < bytes.count {
            guard i + 2 <= bytes.count else {
                throw NinebotV2CryptoError.malformedHandshakeTLV
            }
            let t = bytes[i]
            let l = Int(bytes[i + 1])
            guard i + 2 + l <= bytes.count else {
                throw NinebotV2CryptoError.malformedHandshakeTLV
            }
            out.append((tag: t, value: Data(bytes[(i + 2)..<(i + 2 + l)])))
            i += 2 + l
        }
        return out
    }

    public static func parseTLV(_ buf: Data) throws -> [UInt8: Data] {
        let entries = try parseTLVEntries(buf)
        var out: [UInt8: Data] = [:]
        out.reserveCapacity(entries.count)
        for entry in entries {
            out[entry.tag] = entry.value
        }
        return out
    }

    /// Produces a strictly sanitized diagnostic summary of a `0x60/0x06` response frame for logs.
    /// Never includes key material, session keys, `nonce8`, `TLV 0x18` ciphertext, or unknown TLVs > 4 bytes.
    public static func inspectDiagnostics(
        frame: Data,
        sn: Data,
        key: Data,
        nonce8: Data
    ) -> String {
        let bytes = [UInt8](frame)
        guard bytes.count >= 9,
              bytes[0] == 0x5A,
              bytes[1] == 0xA5,
              bytes[5] == 0x60,
              bytes[6] == 0x06 else {
            return "len=\(bytes.count)B invalid_header"
        }
        let bodyForCRC = Data(bytes[2..<(bytes.count - 2)])
        let crcOK = checksum(bodyForCRC) == Data(bytes[(bytes.count - 2)..<bytes.count])
        let srcHex = String(format: "0x%02X", bytes[3])
        let dstHex = String(format: "0x%02X", bytes[4])

        guard let entries = try? parseTLVEntries(Data(bytes[7..<(bytes.count - 2)])) else {
            return "len=\(bytes.count)B src=\(srcHex) dst=\(dstHex) crc=\(crcOK ? "ok" : "fail") malformed_tlv"
        }
        let tlvs = Dictionary(entries.map { ($0.tag, $0.value) }, uniquingKeysWith: { _, latest in latest })
        let tlv18 = tlvs[0x18]
        var decryptedSN: Data?
        var tlv18Verified = false
        if let tlv18, key.count == 16, nonce8.count == 8 {
            if let plain = try? NinebotShortFrameCCM.decrypt(
                key: key,
                nonce: nonce8,
                ciphertextAndTag: tlv18,
                aad: sn,
                tagLength: 16
            ) {
                decryptedSN = plain
                tlv18Verified = (plain == sn)
            }
        }
        return buildDiagnosticSummary(
            bytes: bytes,
            crcOK: crcOK,
            entries: entries,
            sn: sn,
            nonce8: nonce8,
            tlv18Present: tlv18 != nil,
            tlv18Count: tlv18?.count ?? 0,
            tlv18DecryptedCount: decryptedSN?.count,
            tlv18Valid: tlv18Verified,
            canVerifyCrypto: key.count == 16 && nonce8.count == 8
        )
    }

    /// Verifies a `0x60/0x06` response frame (`key_state <= 1`, `auth_ok == 1`, and `TLV 0x18` AES-128-CCM over `sn` AAD).
    public static func verifyResponse(
        frame: Data,
        sn: Data,
        key: Data,
        nonce8: Data
    ) throws -> NinebotShortHandshakeInfo {
        let bytes = [UInt8](frame)
        guard bytes.count >= 9,
              bytes[0] == 0x5A,
              bytes[1] == 0xA5,
              bytes[5] == 0x60,
              bytes[6] == 0x06 else {
            throw NinebotV2CryptoError.invalidFrameHeader
        }
        let bodyForCRC = Data(bytes[2..<(bytes.count - 2)])
        let expectedCRC = checksum(bodyForCRC)
        let actualCRC = Data(bytes[(bytes.count - 2)..<bytes.count])
        guard expectedCRC == actualCRC else {
            throw NinebotV2CryptoError.checksumMismatch
        }

        let entries = try parseTLVEntries(Data(bytes[7..<(bytes.count - 2)]))
        let tlvs = Dictionary(entries.map { ($0.tag, $0.value) }, uniquingKeysWith: { _, latest in latest })
        let keyState = tlvs[0x0F]?.first ?? 0xFF
        let authOK = tlvs[0x01]?.first ?? 0x00
        let tlv18 = tlvs[0x18]

        guard keyState <= 1 else {
            throw NinebotV2CryptoError.credentialExpiredOrMismatch(state: keyState)
        }
        guard authOK == 1 else {
            throw NinebotV2CryptoError.shortHandshakeRejected(status: authOK)
        }
        guard let tlv18 else {
            throw NinebotV2CryptoError.missingHandshakeSignature
        }
        guard let decryptedSN = try NinebotShortFrameCCM.decrypt(
            key: key,
            nonce: nonce8,
            ciphertextAndTag: tlv18,
            aad: sn,
            tagLength: 16
        ), decryptedSN == sn else {
            throw NinebotV2CryptoError.handshakeSignatureMismatch
        }

        let summary = buildDiagnosticSummary(
            bytes: bytes,
            crcOK: true,
            entries: entries,
            sn: sn,
            nonce8: nonce8,
            tlv18Present: true,
            tlv18Count: tlv18.count,
            tlv18DecryptedCount: decryptedSN.count,
            tlv18Valid: true,
            canVerifyCrypto: true
        )
        let snStr = tlvs[0x14].flatMap { String(data: $0, encoding: .ascii) } ?? ""
        let pnStr = tlvs[0x16].flatMap { String(data: $0, encoding: .ascii) } ?? ""
        return NinebotShortHandshakeInfo(
            keyState: keyState,
            authOK: authOK,
            sn: snStr,
            pn: pnStr,
            diagnosticSummary: summary
        )
    }

    private static func buildDiagnosticSummary(
        bytes: [UInt8],
        crcOK: Bool,
        entries: [(tag: UInt8, value: Data)],
        sn: Data,
        nonce8: Data,
        tlv18Present: Bool,
        tlv18Count: Int,
        tlv18DecryptedCount: Int?,
        tlv18Valid: Bool,
        canVerifyCrypto: Bool
    ) -> String {
        let srcHex = String(format: "0x%02X", bytes[3])
        let dstHex = String(format: "0x%02X", bytes[4])
        let tlvs = Dictionary(entries.map { ($0.tag, $0.value) }, uniquingKeysWith: { _, latest in latest })
        let keyStateDesc = tlvs[0x0F]?.first.map { "\($0)" } ?? "missing"
        let authOKDesc = tlvs[0x01]?.first.map { "\($0)" } ?? "missing"
        let tlv18Desc: String
        if !tlv18Present {
            tlv18Desc = "absent"
        } else if !canVerifyCrypto {
            tlv18Desc = "unverified(\(tlv18Count)B)"
        } else if tlv18Valid {
            tlv18Desc = "ok(\(tlv18Count)B)"
        } else if let ptLen = tlv18DecryptedCount {
            tlv18Desc = "sn_mismatch(\(tlv18Count)B,pt=\(ptLen)B)"
        } else {
            tlv18Desc = "fail(\(tlv18Count)B)"
        }

        let formattedTLVs: [String] = entries.map { entry in
            let tagHex = String(format: "%02X", entry.tag)
            let val = entry.value
            switch entry.tag {
            case 0x02:
                return "\(tagHex)(\(val.count)B)=\(val == nonce8 ? "nonce_match" : "nonce_diff")"
            case 0x14, 0x17:
                if val == sn {
                    return "\(tagHex)(\(val.count)B)=sn_match"
                } else if let ascii = safePrintableASCII(val, maxLength: 24) {
                    return "\(tagHex)(\(val.count)B)=sn_diff(\(ascii))"
                } else {
                    return "\(tagHex)(\(val.count)B)=sn_diff(<redacted>)"
                }
            case 0x16:
                if let ascii = safePrintableASCII(val, maxLength: 32) {
                    return "\(tagHex)(\(val.count)B)=\(ascii)"
                }
                return "\(tagHex)(\(val.count)B)=<redacted>"
            case 0x18:
                let tagStatus = canVerifyCrypto ? (tlv18Valid ? "ccm_ok" : "ccm_fail") : "unverified"
                return "\(tagHex)(\(val.count)B)=\(tagStatus)"
            default:
                if val.count <= 4 {
                    let hex = val.map { String(format: "%02x", $0) }.joined()
                    return "\(tagHex)(\(val.count)B)=\(hex)"
                }
                return "\(tagHex)(\(val.count)B)=<redacted>"
            }
        }

        return "len=\(bytes.count)B src=\(srcHex) dst=\(dstHex) crc=\(crcOK ? "ok" : "fail") state=\(keyStateDesc) ok=\(authOKDesc) sig=\(tlv18Desc) tlvs=[\(formattedTLVs.joined(separator: ", "))]"
    }

    private static func safePrintableASCII(_ data: Data, maxLength: Int) -> String? {
        guard !data.isEmpty, data.count <= maxLength else { return nil }
        for b in data {
            guard b >= 0x20 && b <= 0x7E else { return nil }
        }
        return String(data: data, encoding: .ascii)
    }
}

/// Strictly read-only SN-derived session cipher (`SHA1(pad16(sn) || key16)[0..<16]`, 13-byte nonce).
/// Never implements `SET_PWD (0x5C)` or any vehicle-control/parameter-write command.
public final class NinebotSNModeSessionCipher {
    public let aesKey: Data
    private let aesKeyBytes: [UInt8]
    private let authPrefix8: [UInt8]
    public private(set) var txCounter: UInt16 = 1

    public init(sn: Data, key: Data) throws {
        guard !sn.isEmpty else { throw NinebotV2CryptoError.invalidSNLength(0) }
        guard key.count == 16 else { throw NinebotV2CryptoError.invalidKeyLength(key.count) }

        var paddedSN = Data(capacity: 16)
        paddedSN.append(sn.prefix(16))
        if paddedSN.count < 16 {
            paddedSN.append(Data(repeating: 0, count: 16 - paddedSN.count))
        }
        var material = Data(capacity: 32)
        material.append(paddedSN)
        material.append(key)

        let digest = Insecure.SHA1.hash(data: material)
        let keyBytes = Array(digest.prefix(16))
        self.aesKey = Data(keyBytes)
        self.aesKeyBytes = keyBytes
        self.authPrefix8 = Array([UInt8](key).prefix(8))
    }

    public func resetCounter() {
        txCounter = 1
    }

    public func encryptRead(board: UInt8, register: UInt8, readLength: UInt8) throws -> (wire: Data, counter: UInt16) {
        let plain = Data([0x5A, 0xA5, 0x01, 0x3E, board, 0x01, register, readLength])
        return try encryptFrameInternal(plain)
    }

    public func encryptTFTProjectionCommand(
        tftBoard: UInt8 = 0x23,
        command: NinebotTFTProjectionCommand
    ) throws -> (wire: Data, counter: UInt16) {
        guard tftBoard != 0x01,
              tftBoard != 0x04,
              tftBoard != 0x09,
              tftBoard != 0x16,
              tftBoard != 0x3E else {
            throw NinebotV2CryptoError.forbiddenTargetBoard(tftBoard)
        }
        let payload = command.payloadBytes
        var plain = Data(capacity: 7 + payload.count)
        plain.append(contentsOf: [0x5A, 0xA5, UInt8(payload.count), 0x3E, tftBoard, 0x71, command.indexByte])
        plain.append(contentsOf: payload)
        return try encryptFrameInternal(plain)
    }

    public func encryptTFTNaviThemeCommand(
        tftBoard: UInt8 = 0x23,
        appearance: NinebotTFTNaviThemeAppearance
    ) throws -> (wire: Data, counter: UInt16) {
        guard tftBoard == 0x23 else {
            throw NinebotV2CryptoError.forbiddenTargetBoard(tftBoard)
        }
        let payload = appearance.payloadBytes
        var plain = Data(capacity: 7 + payload.count)
        plain.append(contentsOf: [0x5A, 0xA5, UInt8(payload.count), 0x3E, 0x23, 0x06, 0xF7])
        plain.append(contentsOf: payload)
        return try encryptFrameInternal(plain)
    }

    public func decryptFrame(_ frame: Data) throws -> (plain: Data, counter: UInt16) {
        let bytes = [UInt8](frame)
        guard bytes.count >= 13 else {
            throw NinebotV2CryptoError.frameTooShort(bytes.count)
        }
        guard bytes[0] == 0x5A, bytes[1] == 0xA5 else {
            throw NinebotV2CryptoError.invalidFrameHeader
        }
        let payloadLen = Int(bytes[2])
        guard payloadLen <= NinebotV2SessionCipher.maxPayloadLength else {
            throw NinebotV2CryptoError.payloadTooLarge(payloadLen)
        }
        guard bytes.count == payloadLen + 13 else {
            throw NinebotV2CryptoError.invalidFrameHeader
        }
        let tailOffset = bytes.count - 6
        let ctr = (UInt16(bytes[tailOffset + 4]) << 8) | UInt16(bytes[tailOffset + 5])
        guard ctr != 0 else {
            throw NinebotV2CryptoError.counterZeroDowngrade
        }

        let nonce13 = makeNonce13(counter: UInt32(ctr))
        let hdr = Array(bytes[0..<3])
        let encBody = Array(bytes[3..<tailOffset])
        let decBody = try ctrXOR(encBody, nonce13: nonce13)
        let pt = hdr + decBody

        let a0 = try NinebotAES128ECB.encryptBlock([0x01] + nonce13 + [0x00, 0x00], key: aesKeyBytes)
        var rtag = [UInt8](repeating: 0, count: 4)
        for i in 0..<4 {
            rtag[i] = bytes[tailOffset + i] ^ a0[i]
        }
        let etag = try cbcMAC(plain: pt, nonce13: nonce13)
        guard constantTimeEqual(rtag, etag) else {
            throw NinebotV2CryptoError.macVerificationFailed
        }
        return (Data(pt), ctr)
    }

    func encryptFrameInternal(_ plain: Data, forcedCounter: UInt16? = nil) throws -> (wire: Data, counter: UInt16) {
        let pt = [UInt8](plain)
        guard pt.count >= 7 else { throw NinebotV2CryptoError.frameTooShort(pt.count) }
        guard pt.count - 7 <= NinebotV2SessionCipher.maxPayloadLength else {
            throw NinebotV2CryptoError.payloadTooLarge(pt.count - 7)
        }

        let ctr: UInt16
        if let forcedCounter {
            ctr = forcedCounter
        } else {
            txCounter = txCounter == UInt16.max ? 1 : (txCounter &+ 1)
            ctr = txCounter
        }
        let nonce13 = makeNonce13(counter: UInt32(ctr))
        let rawTag = try cbcMAC(plain: pt, nonce13: nonce13)
        let ct = try ctrXOR(Array(pt[3..<pt.count]), nonce13: nonce13)
        let a0 = try NinebotAES128ECB.encryptBlock([0x01] + nonce13 + [0x00, 0x00], key: aesKeyBytes)

        var wire = Data(capacity: pt.count + 6)
        wire.append(contentsOf: pt[0..<3])
        wire.append(contentsOf: ct)
        for i in 0..<4 {
            wire.append(rawTag[i] ^ a0[i])
        }
        wire.append(UInt8((ctr >> 8) & 0xFF))
        wire.append(UInt8(ctr & 0xFF))
        return (wire, ctr)
    }

    public func encryptMockVehicleReadResponse(
        sourceBoard: UInt8,
        register: UInt8,
        payload: Data,
        counter: UInt16
    ) throws -> Data {
        var plain = Data(capacity: 7 + payload.count)
        plain.append(contentsOf: [0x5A, 0xA5, UInt8(payload.count), sourceBoard, 0x3E, 0x04, register])
        plain.append(payload)
        return try encryptFrameInternal(plain, forcedCounter: counter).wire
    }

    public func encryptMockVehicleTFTFrame(
        sourceBoard: UInt8 = 0x23,
        index: UInt8,
        payload: Data,
        counter: UInt16
    ) throws -> Data {
        var plain = Data(capacity: 7 + payload.count)
        plain.append(contentsOf: [0x5A, 0xA5, UInt8(payload.count), sourceBoard, 0x3E, 0x71, index])
        plain.append(payload)
        return try encryptFrameInternal(plain, forcedCounter: counter).wire
    }

    private func makeNonce13(counter: UInt32) -> [UInt8] {
        [
            UInt8((counter >> 24) & 0xFF),
            UInt8((counter >> 16) & 0xFF),
            UInt8((counter >> 8) & 0xFF),
            UInt8(counter & 0xFF)
        ] + authPrefix8 + [0x00]
    }

    private func cbcMAC(plain pt: [UInt8], nonce13: [UInt8]) throws -> [UInt8] {
        guard pt.count >= 3, pt.count - 3 <= 255 else {
            throw NinebotV2CryptoError.payloadTooLarge(pt.count)
        }
        let b0: [UInt8] = [0x59] + nonce13 + [0x00, UInt8(pt.count - 3)]
        var x = try NinebotAES128ECB.encryptBlock(b0, key: aesKeyBytes)

        var aad = [UInt8](repeating: 0, count: 16)
        aad[0] = pt[0]
        aad[1] = pt[1]
        aad[2] = pt[2]
        for i in 0..<16 { x[i] ^= aad[i] }
        x = try NinebotAES128ECB.encryptBlock(x, key: aesKeyBytes)

        let bodyLen = pt.count - 3
        for off in stride(from: 0, to: bodyLen, by: 16) {
            let end = min(off + 16, bodyLen)
            for j in 0..<(end - off) {
                x[j] ^= pt[3 + off + j]
            }
            x = try NinebotAES128ECB.encryptBlock(x, key: aesKeyBytes)
        }
        return Array(x[0..<4])
    }

    private func ctrXOR(_ data: [UInt8], nonce13: [UInt8]) throws -> [UInt8] {
        guard !data.isEmpty else { return [] }
        var out = [UInt8](repeating: 0, count: data.count)
        var blockIndex: UInt8 = 1
        for off in stride(from: 0, to: data.count, by: 16) {
            let ks = try NinebotAES128ECB.encryptBlock([0x01] + nonce13 + [0x00, blockIndex], key: aesKeyBytes)
            let end = min(off + 16, data.count)
            for j in 0..<(end - off) {
                out[off + j] = data[off + j] ^ ks[j]
            }
            blockIndex &+= 1
        }
        return out
    }
}
