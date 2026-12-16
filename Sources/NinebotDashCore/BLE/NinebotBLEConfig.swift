// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// User-supplied Ninebot BLE credentials persisted securely in Keychain (never hardcoded).
public struct NinebotBLECredentials: Codable, Sendable, Equatable {
    public var sn: String
    public var bleKeyHex: String
    public var protocolKind: NinebotBLEProtocolKind
    public var preferredPeripheralID: String?
    public var preferredDeviceName: String?
    public var advertisedSNLength: Int?
    public var issuedAtEpochSec: TimeInterval?
    public var validityDurationRaw: Double?
    public var refreshWindowMinutes: Double?

    public init(
        sn: String,
        bleKeyHex: String,
        protocolKind: NinebotBLEProtocolKind = .v2Auth,
        preferredPeripheralID: String? = nil,
        preferredDeviceName: String? = nil,
        advertisedSNLength: Int? = nil,
        issuedAtEpochSec: TimeInterval? = nil,
        validityDurationRaw: Double? = nil,
        refreshWindowMinutes: Double? = nil
    ) {
        self.sn = sn.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        self.bleKeyHex = bleKeyHex.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self.protocolKind = protocolKind
        self.preferredPeripheralID = preferredPeripheralID
        let trimmedName = preferredDeviceName?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.preferredDeviceName = (trimmedName?.isEmpty == false) ? trimmedName : nil
        if let len = advertisedSNLength, (1...64).contains(len) {
            self.advertisedSNLength = len
        } else {
            self.advertisedSNLength = nil
        }
        self.issuedAtEpochSec = issuedAtEpochSec
        self.validityDurationRaw = validityDurationRaw
        self.refreshWindowMinutes = refreshWindowMinutes
    }

    /// Exact BLE broadcast name used for `0x5B PRE_COMM` key derivation (falls back to `sn`).
    public var effectiveBLEName: String {
        if let preferredDeviceName, !preferredDeviceName.isEmpty {
            return preferredDeviceName
        }
        return sn
    }

    public var snData: Data? {
        guard !sn.isEmpty else { return nil }
        return sn.data(using: .ascii)
    }

    public var bleKeyData: Data? {
        Data(ninebotHexString: bleKeyHex)
    }

    public var isConfigured: Bool {
        let keyLen = bleKeyData?.count ?? 0
        switch protocolKind {
        case .v2Auth:
            return sn.count >= 4 && (keyLen == 16 || keyLen == 32)
        case .shortFrameAuth:
            return sn.count >= 8 && keyLen == 16
        }
    }

    /// Selects the initial handshake mode for a manually imported offline credential slot:
    /// - 64-HEX (32B) keys or short broadcast identifiers strictly use `0x5B/0x5D` (`v2Auth`).
    /// - 32-HEX (16B) keys with a standard vehicle SN start with the short-frame offline handshake (`0x60/0x05`)
    ///   and automatically fall back to `0x5B/0x5D` on the same link if needed.
    public static func preferredManualOfflineProtocol(sn: String, bleKeyHex: String) -> NinebotBLEProtocolKind {
        let cleanedSN = sn.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let cleanedKey = bleKeyHex.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if cleanedSN.count >= 8 && cleanedKey.count == 32 && Data(ninebotHexString: cleanedKey)?.count == 16 {
            return .shortFrameAuth
        }
        return .v2Auth
    }

    /// Convenience builder for manually imported offline credentials (`manualOffline` slot).
    public static func manualOffline(
        sn: String,
        bleKeyHex: String,
        preferredPeripheralID: String? = nil,
        preferredDeviceName: String? = nil,
        advertisedSNLength: Int? = nil,
        issuedAtEpochSec: TimeInterval? = nil,
        validityDurationRaw: Double? = nil,
        refreshWindowMinutes: Double? = nil
    ) -> NinebotBLECredentials {
        let proto = preferredManualOfflineProtocol(sn: sn, bleKeyHex: bleKeyHex)
        return NinebotBLECredentials(
            sn: sn,
            bleKeyHex: bleKeyHex,
            protocolKind: proto,
            preferredPeripheralID: preferredPeripheralID,
            preferredDeviceName: preferredDeviceName,
            advertisedSNLength: advertisedSNLength,
            issuedAtEpochSec: issuedAtEpochSec,
            validityDurationRaw: validityDurationRaw,
            refreshWindowMinutes: refreshWindowMinutes
        )
    }

    public var expiresAt: Date? {
        guard protocolKind == .shortFrameAuth,
              let issued = issuedAtEpochSec,
              let validity = validityDurationRaw,
              issued > 0, validity > 0 else { return nil }
        let durationSec = validity > 2_000_000 ? validity : (validity * 60.0)
        return Date(timeIntervalSince1970: issued + durationSec)
    }

    public func isExpired(relativeTo now: Date = Date()) -> Bool {
        guard let exp = expiresAt else { return false }
        return now >= exp
    }

    public func daysUntilExpiry(relativeTo now: Date = Date()) -> Int? {
        guard let exp = expiresAt else { return nil }
        return Int(floor(exp.timeIntervalSince(now) / 86_400.0))
    }

    /// Safe masked representation for internal diagnostics (`0011****eeff`); never logs full key.
    public var maskedBLEKey: String {
        guard bleKeyHex.count >= 8 else { return "****" }
        return "\(bleKeyHex.prefix(4))****\(bleKeyHex.suffix(4))"
    }

    /// User-facing status summary that avoids exposing any underlying key material or internal attribute names.
    public func authorizationStatusSummary(relativeTo now: Date = Date()) -> String {
        guard isConfigured else { return "未配置" }
        if protocolKind == .shortFrameAuth {
            if isExpired(relativeTo: now) {
                return "已过期"
            }
            if let days = daysUntilExpiry(relativeTo: now) {
                return "有效（剩余约 \(max(0, days)) 天）"
            }
        }
        return "已配置"
    }
}

public struct ParsedBLEKeyPayload: Sendable, Equatable {
    public let bleKeyHex: String

    public init(bleKeyHex: String) {
        self.bleKeyHex = bleKeyHex
    }
}

public struct ParsedManualCredentialPayload: Sendable, Equatable {
    public let bleKeyHex: String
    public let issuedAtEpochSec: TimeInterval?
    public let validityDurationRaw: Double?
    public let refreshWindowMinutes: Double?
    public let extractedSN: String?
    public let wasStructuredPayload: Bool

    public init(
        bleKeyHex: String,
        issuedAtEpochSec: TimeInterval? = nil,
        validityDurationRaw: Double? = nil,
        refreshWindowMinutes: Double? = nil,
        extractedSN: String? = nil,
        wasStructuredPayload: Bool = false
    ) {
        self.bleKeyHex = bleKeyHex
        self.issuedAtEpochSec = issuedAtEpochSec
        self.validityDurationRaw = validityDurationRaw
        self.refreshWindowMinutes = refreshWindowMinutes
        self.extractedSN = extractedSN
        self.wasStructuredPayload = wasStructuredPayload
    }
}

public enum NinebotBLEConfigError: LocalizedError, Equatable, Sendable {
    case emptyInput
    case invalidHexKey
    case malformedCredentialPayload
    case missingKeyInPayload
    case invalidSN

    public var errorDescription: String? {
        switch self {
        case .emptyInput: return "请输入有效的离线蓝牙凭证内容"
        case .invalidHexKey: return "离线凭证必须是 32 位或 64 位十六进制字符"
        case .malformedCredentialPayload: return "离线凭证文本格式无效，请检查粘贴内容是否完整"
        case .missingKeyInPayload: return "未在粘贴内容中找到有效的离线凭证字段"
        case .invalidSN: return "车辆 SN 格式无效，请输入车辆编号或蓝牙名"
        }
    }
}

/// Parses and validates either structured offline credential text or bare 32/64-char HEX offline keys.
public enum NinebotBLECredentialParser {
    private static let fieldHashKey: UInt32 = 0x0799_8474
    private static let fieldHashIssuedAt: UInt32 = 0xAA59_2A6A
    private static let fieldHashValidity: UInt32 = 0xD4DA_BF01
    private static let fieldHashRefreshLead: UInt32 = 0x1CF4_39E9
    private static let fieldHashSN: UInt32 = 0x4152_1284

    public static func validateSN(_ raw: String) throws -> String {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard cleaned.count >= 4, cleaned.count <= 32,
              cleaned.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else {
            throw NinebotBLEConfigError.invalidSN
        }
        return cleaned
    }

    /// Strict bare 32/64-char HEX parser kept for low-level key validation.
    public static func parseKeyInput(_ raw: String) throws -> ParsedBLEKeyPayload {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw NinebotBLEConfigError.emptyInput }
        let hex = try normalizeHexKey(trimmed)
        return ParsedBLEKeyPayload(bleKeyHex: hex)
    }

    /// Parses manual credential input from either structured object text or bare 32/64-char HEX.
    public static func parseManualCredentialInput(_ raw: String) throws -> ParsedManualCredentialPayload {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw NinebotBLEConfigError.emptyInput }
        if trimmed.hasPrefix("{") {
            return try parseStructuredObject(trimmed)
        }
        do {
            let hex = try normalizeHexKey(trimmed)
            return ParsedManualCredentialPayload(bleKeyHex: hex, wasStructuredPayload: false)
        } catch {
            if let openIdx = trimmed.firstIndex(of: "{"),
               let closeIdx = trimmed.lastIndex(of: "}"),
               openIdx < closeIdx {
                return try parseStructuredObject(String(trimmed[openIdx...closeIdx]))
            }
            throw error
        }
    }

    public static func normalizeHexKey(_ raw: String) throws -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.lowercased().hasPrefix("0x") {
            s = String(s.dropFirst(2))
        }
        let cleaned = s.replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: ":", with: "")
            .replacingOccurrences(of: "-", with: "")
            .lowercased()
        guard (cleaned.count == 32 || cleaned.count == 64),
              let decoded = Data(ninebotHexString: cleaned),
              (decoded.count == 16 || decoded.count == 32) else {
            throw NinebotBLEConfigError.invalidHexKey
        }
        return cleaned
    }

    private static func normalize16ByteHexKey(_ raw: String) throws -> String {
        let cleaned = try normalizeHexKey(raw)
        guard cleaned.count == 32, Data(ninebotHexString: cleaned)?.count == 16 else {
            throw NinebotBLEConfigError.invalidHexKey
        }
        return cleaned
    }

    private static func parseStructuredObject(_ text: String) throws -> ParsedManualCredentialPayload {
        guard let data = text.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NinebotBLEConfigError.malformedCredentialPayload
        }

        var rawKey: String?
        var rawIssued: Double?
        var rawValidity: Double?
        var rawRefresh: Double?
        var rawSN: String?

        func inspect(_ dict: [String: Any], depth: Int) {
            guard depth <= 4 else { return }
            for (k, v) in dict {
                let h = fnv1a32NormalizedKey(k)
                switch h {
                case fieldHashKey:
                    if let s = v as? String, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        rawKey = s
                    }
                case fieldHashIssuedAt:
                    if let d = extractDouble(v) { rawIssued = d }
                case fieldHashValidity:
                    if let d = extractDouble(v) { rawValidity = d }
                case fieldHashRefreshLead:
                    if let d = extractDouble(v) { rawRefresh = d }
                case fieldHashSN:
                    if let s = v as? String {
                        let cleaned = s.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                        if !cleaned.isEmpty { rawSN = cleaned }
                    }
                default:
                    break
                }
                if let nested = v as? [String: Any] {
                    inspect(nested, depth: depth + 1)
                }
            }
        }

        inspect(root, depth: 0)
        guard let foundKey = rawKey else {
            throw NinebotBLEConfigError.missingKeyInPayload
        }
        let hex = try normalize16ByteHexKey(foundKey)
        let issuedSec = rawIssued.map { $0 > 10_000_000_000 ? ($0 / 1000.0) : $0 }

        return ParsedManualCredentialPayload(
            bleKeyHex: hex,
            issuedAtEpochSec: issuedSec,
            validityDurationRaw: rawValidity,
            refreshWindowMinutes: rawRefresh,
            extractedSN: rawSN,
            wasStructuredPayload: true
        )
    }

    private static func fnv1a32NormalizedKey(_ key: String) -> UInt32 {
        var h: UInt32 = 0x811C_9DC5
        for scalar in key.unicodeScalars {
            if scalar == "_" { continue }
            let v = scalar.value
            if v >= 0x41 && v <= 0x5A {
                h = (h ^ UInt32(v + 32)) &* 0x0100_0193
            } else if v <= 0x7F {
                h = (h ^ UInt32(v)) &* 0x0100_0193
            } else {
                for b in String(scalar).lowercased().utf8 {
                    h = (h ^ UInt32(b)) &* 0x0100_0193
                }
            }
        }
        return h
    }

    private static func extractDouble(_ value: Any?) -> Double? {
        if let n = value as? NSNumber { return n.doubleValue }
        if let d = value as? Double { return d }
        if let i = value as? Int { return Double(i) }
        if let s = value as? String { return Double(s.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return nil
    }
}

/// Origin of a stored Ninebot BLE credential, defining strict read priority (`manualOffline` > `oneClickPaired`).
public enum NinebotBLECredentialSource: String, Codable, Sendable, Equatable {
    case manualOffline = "manual_offline"
    case oneClickPaired = "one_click_paired"

    public var displayName: String {
        switch self {
        case .manualOffline: return "离线凭证"
        case .oneClickPaired: return "本机配对密钥"
        }
    }
}

/// Paired source + credentials entry fed in strict priority order to `NinebotBLETelemetryClient`.
public struct NinebotBLECredentialCandidate: Equatable, Sendable {
    public let source: NinebotBLECredentialSource
    public let credentials: NinebotBLECredentials

    public init(source: NinebotBLECredentialSource, credentials: NinebotBLECredentials) {
        self.source = source
        self.credentials = credentials
    }
}

/// Resolves the deterministic BLE credential read order:
/// 1. User-imported offline credential (`manualOffline`) ALWAYS takes top priority.
/// 2. One-click paired credential (`oneClickPaired`) is tried as fallback if offline credential is absent or rejected.
public enum NinebotBLECredentialPriorityResolver {
    public static func orderedCandidates(
        manual: NinebotBLECredentials?,
        paired: NinebotBLECredentials?
    ) -> [NinebotBLECredentialCandidate] {
        var result: [NinebotBLECredentialCandidate] = []
        if let manual, manual.isConfigured {
            result.append(NinebotBLECredentialCandidate(source: .manualOffline, credentials: manual))
        }
        if let paired, paired.isConfigured {
            let duplicateOfManual = result.contains { existing in
                existing.credentials.sn == paired.sn && existing.credentials.bleKeyHex == paired.bleKeyHex
            }
            if !duplicateOfManual {
                result.append(NinebotBLECredentialCandidate(source: .oneClickPaired, credentials: paired))
            }
        }
        return result
    }

    public static func primaryCandidate(
        manual: NinebotBLECredentials?,
        paired: NinebotBLECredentials?
    ) -> NinebotBLECredentialCandidate? {
        orderedCandidates(manual: manual, paired: paired).first
    }
}

/// Abstract credential & profile persistence store (implemented by Security Keychain on iOS and in-memory in tests).
public protocol NinebotCredentialStoreProtocol: AnyObject {
    func loadCredentials() throws -> NinebotBLECredentials?
    func saveCredentials(_ credentials: NinebotBLECredentials) throws
    func deleteCredentials() throws

    func loadPairedCredentials() throws -> NinebotBLECredentials?
    func savePairedCredentials(_ credentials: NinebotBLECredentials) throws
    func deletePairedCredentials() throws

    func loadProfile() throws -> NinebotVehicleProfile?
    func saveProfile(_ profile: NinebotVehicleProfile) throws
}

public extension NinebotCredentialStoreProtocol {
    func loadPairedCredentials() throws -> NinebotBLECredentials? { nil }
    func savePairedCredentials(_ credentials: NinebotBLECredentials) throws {}
    func deletePairedCredentials() throws {}
}

/// Thread-safe in-memory credential store for headless tests and macOS CLI preview.
public final class InMemoryNinebotCredentialStore: NinebotCredentialStoreProtocol {
    private let lock = NSLock()
    private var credentials: NinebotBLECredentials?
    private var pairedCredentials: NinebotBLECredentials?
    private var profile: NinebotVehicleProfile?

    public init(
        credentials: NinebotBLECredentials? = nil,
        pairedCredentials: NinebotBLECredentials? = nil,
        profile: NinebotVehicleProfile? = nil
    ) {
        self.credentials = credentials
        self.pairedCredentials = pairedCredentials
        self.profile = profile
    }

    public func loadCredentials() throws -> NinebotBLECredentials? {
        lock.withLock { credentials }
    }

    public func saveCredentials(_ credentials: NinebotBLECredentials) throws {
        lock.withLock { self.credentials = credentials }
    }

    public func deleteCredentials() throws {
        lock.withLock { self.credentials = nil }
    }

    public func loadPairedCredentials() throws -> NinebotBLECredentials? {
        lock.withLock { pairedCredentials }
    }

    public func savePairedCredentials(_ credentials: NinebotBLECredentials) throws {
        lock.withLock { self.pairedCredentials = credentials }
    }

    public func deletePairedCredentials() throws {
        lock.withLock { self.pairedCredentials = nil }
    }

    public func loadProfile() throws -> NinebotVehicleProfile? {
        lock.withLock { profile }
    }

    public func saveProfile(_ profile: NinebotVehicleProfile) throws {
        lock.withLock { self.profile = profile }
    }
}

// MARK: - Hex Data Helpers

public extension Data {
    init?(ninebotHexString hex: String) {
        let chars = Array(hex)
        guard chars.count % 2 == 0 else { return nil }
        var out = Data(capacity: chars.count / 2)
        var i = 0
        while i < chars.count {
            guard let hi = hexNibble(chars[i]), let lo = hexNibble(chars[i + 1]) else {
                return nil
            }
            out.append((hi << 4) | lo)
            i += 2
        }
        self = out
    }

    var ninebotHexString: String {
        map { String(format: "%02x", $0) }.joined()
    }
}

private func hexNibble(_ c: Character) -> UInt8? {
    switch c {
    case "0"..."9": return UInt8(c.asciiValue! - Character("0").asciiValue!)
    case "a"..."f": return UInt8(c.asciiValue! - Character("a").asciiValue! + 10)
    case "A"..."F": return UInt8(c.asciiValue! - Character("A").asciiValue! + 10)
    default: return nil
    }
}
