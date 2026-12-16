// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Darwin
import Foundation
import Security
#if canImport(UIKit)
import UIKit
#endif

/// Errors emitted by the ZEEHO PXC / MotoPlay reverse-TCP casting stack.
/// Wire protocol framing, handshake command IDs, RSA HUID challenge, and 6.2-inch media size negotiation
/// reference the open-source `xmz28/CarWithin` (GPL-3.0-or-later) protocol research.
public enum ZeehoPXCError: LocalizedError {
    case protocolFailure(String)
    case timeout(String)
    case closed
    case portInUse(UInt16)
    case system(String, Int32)
    case channel(String, Error)

    public var isPortInUse: Bool {
        switch self {
        case .portInUse:
            return true
        case .system(_, let code):
            return code == EADDRINUSE
        case .channel(_, let underlying):
            return (underlying as? ZeehoPXCError)?.isPortInUse == true
        default:
            return false
        }
    }

    public var errorDescription: String? {
        switch self {
        case .protocolFailure(let text):
            return "极核协议错误：\(text)"
        case .timeout(let text):
            return "极核连接超时：\(text)"
        case .closed:
            return "极核投屏会话已关闭"
        case .portInUse(let port):
            return "本地 TCP \(port) 端口被占用，请彻底关闭官方极核 App 后重试"
        case .system(let op, let code):
            return "\(op)失败：\(String(cString: strerror(code))) (errno \(code))"
        case .channel(let name, let error):
            return "\(name)：\(error.localizedDescription)"
        }
    }
}

/// Negotiated video frame dimensions for a ZEEHO instrument cluster.
public struct ZeehoFrameSize: Equatable, Hashable, Sendable, CustomStringConvertible {
    public let width: Int
    public let height: Int

    public static let standard62 = ZeehoFrameSize(width: 1024, height: 480)

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    public var description: String { "\(width)×\(height)" }

    /// Resolves the output H.264 encoder & media-reply dimensions for ZEEHO 6.2-inch instruments.
    /// - 1024×480 and 1024×488 dashboards keep the standard 1024×480 macroblock-aligned output.
    /// - AE6 1024×484 keeps native 1024×484 output.
    /// - Newer high-res 6.2-inch panels (e.g. AE4i Pro+ reporting 2048×968) or other valid even landscape
    ///   resolutions (480...2048 × 272...1080) are accepted verbatim for broad temporary test compatibility.
    public static func negotiateSixTwoInch(reported: ZeehoFrameSize) -> ZeehoFrameSize? {
        if reported.width == 1024 {
            switch reported.height {
            case 480, 488:
                return .standard62
            case 484:
                return ZeehoFrameSize(width: 1024, height: 484)
            default:
                break
            }
        }
        guard (480...2048).contains(reported.width),
              (272...1080).contains(reported.height),
              reported.width >= reported.height,
              reported.width.isMultiple(of: 2),
              reported.height.isMultiple(of: 2) else {
            return nil
        }
        return reported
    }
}

/// TCP port layout for the PXC / MotoPlay reverse-connect protocol.
public struct ZeehoPXCPorts: Equatable, Sendable {
    public let control: UInt16
    public let auxiliary: UInt16
    public let video: UInt16
    public let announcement: UInt16

    public init(control: UInt16, auxiliary: UInt16, video: UInt16, announcement: UInt16) {
        self.control = control
        self.auxiliary = auxiliary
        self.video = video
        self.announcement = announcement
    }

    /// Verified iOS reverse-connect ports (phone announces `"phoneType": "iOS"` on TCP 10930).
    public static let ios = ZeehoPXCPorts(control: 10922, auxiliary: 10711, video: 10710, announcement: 10930)
}

/// Phone metadata advertised during PXC handshake (`0x70000010` / `0x10011` / `0x20020` / `0x20030`).
public struct ZeehoPhoneInfo: Equatable, Sendable {
    public let packageName: String
    public let versionCode: Int
    public let model: String
    public let systemVersion: String
    public let width: Int
    public let height: Int
    public let rotation: Int

    public init(
        packageName: String,
        versionCode: Int = 1,
        model: String = "iPhone",
        systemVersion: String = "17.0",
        width: Int = 1024,
        height: Int = 480,
        rotation: Int = 0
    ) {
        self.packageName = packageName
        self.versionCode = versionCode
        self.model = model
        self.systemVersion = systemVersion
        self.width = width
        self.height = height
        self.rotation = rotation
    }

    public func displayObject(mode: Int) -> [String: Any] {
        [
            "displayRotation": mode == 2 ? 0 : rotation,
            "width": mode == 2 ? min(width, height) : width,
            "height": mode == 2 ? max(width, height) : height,
            "enableAccessibility": false,
            "enableAOAHid": false,
            "mode": mode
        ]
    }

    public static func current(width: Int = 1024, height: Int = 480) -> ZeehoPhoneInfo {
        let bundleId = Bundle.main.bundleIdentifier ?? "com.zyfzsi.NinebotDash"
        let buildStr = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        let versionCode = Int(buildStr) ?? 1
        let osVer = ProcessInfo.processInfo.operatingSystemVersion
        let osText = "\(osVer.majorVersion).\(osVer.minorVersion)"
        var model = "iPhone"
        var sysinfo = utsname()
        if uname(&sysinfo) == 0 {
            let mirror = Mirror(reflecting: sysinfo.machine)
            let id = mirror.children.reduce(into: "") { acc, el in
                guard let v = el.value as? Int8, v != 0 else { return }
                acc.append(Character(UnicodeScalar(UInt8(v))))
            }
            if !id.isEmpty { model = id }
        }
        return ZeehoPhoneInfo(
            packageName: bundleId,
            versionCode: versionCode,
            model: model,
            systemVersion: osText,
            width: width,
            height: height,
            rotation: 0
        )
    }
}

/// Wire framing helpers for ZEEHO PXC / MotoPlay TCP control, auxiliary, and pull-mode H.264 video channels.
public enum ZeehoPXCProtocol {
    public static let maxControlLength = 65_536
    public static let maxAuxiliaryPayload = 8_192
    public static let maxVideoFrameBytes = 8 * 1_024 * 1_024

    public struct ControlFrame: Equatable, Sendable {
        public let command: UInt32
        public let identifier: UInt32
        public let payload: Data

        public init(command: UInt32, identifier: UInt32 = 0, payload: Data = Data()) {
            self.command = command
            self.identifier = identifier
            self.payload = payload
        }
    }

    public struct AuxiliaryFrame: Equatable, Sendable {
        public let command: UInt16
        public let token: UInt32
        public let payload: Data

        public init(command: UInt16, token: UInt32 = 0, payload: Data = Data()) {
            self.command = command
            self.token = token
            self.payload = payload
        }
    }

    /// 16-byte little-endian header: `[command, size, command ^ size, identifier]` + payload.
    public static func encodeControl(
        _ command: UInt32,
        identifier: UInt32 = 0,
        payload: Data = Data()
    ) throws -> Data {
        guard payload.count <= maxControlLength - 16 else {
            throw ZeehoPXCError.protocolFailure("控制帧过长 (\(payload.count)B)")
        }
        let size = UInt32(16 + payload.count)
        var data = Data(capacity: Int(size))
        appendLE(&data, command)
        appendLE(&data, size)
        appendLE(&data, command ^ size)
        appendLE(&data, identifier)
        data.append(payload)
        return data
    }

    public static func readControl(_ read: (Int) throws -> Data) throws -> ControlFrame {
        let head = try read(16)
        guard head.count == 16 else {
            throw ZeehoPXCError.protocolFailure("控制头截断")
        }
        let command = uint32LE(head, 0)
        let length = Int(uint32LE(head, 4))
        let checksum = uint32LE(head, 8)
        let identifier = uint32LE(head, 12)
        guard (16...maxControlLength).contains(length), checksum == (command ^ UInt32(length)) else {
            throw ZeehoPXCError.protocolFailure(
                String(format: "控制帧长度或异或校验错误 (cmd=0x%08x, len=%d)", command, length)
            )
        }
        let payloadLen = length - 16
        let payload = payloadLen > 0 ? try read(payloadLen) : Data()
        guard payload.count == payloadLen else {
            throw ZeehoPXCError.protocolFailure("控制载荷截断")
        }
        return ControlFrame(command: command, identifier: identifier, payload: payload)
    }

    /// Empty identifier-preserving acknowledgement for optional MotoPlay extension notifications.
    public static func extensionAckReply(for request: ControlFrame) throws -> Data? {
        switch request.command {
        case 0x103b0, 0x103a0, 0x10470, 0x104a0, 0x10020:
            return try encodeControl(request.command &+ 1, identifier: request.identifier)
        default:
            return nil
        }
    }

    /// 8-byte little-endian header: `[uint16 command, uint16 payloadLength, uint32 token]` + payload.
    public static func encodeAuxiliary(
        _ command: UInt16,
        token: UInt32 = 0,
        payload: Data = Data()
    ) throws -> Data {
        guard payload.count <= maxAuxiliaryPayload else {
            throw ZeehoPXCError.protocolFailure("媒体控制帧过长 (\(payload.count)B)")
        }
        var data = Data(capacity: 8 + payload.count)
        appendLE(&data, command)
        appendLE(&data, UInt16(payload.count))
        appendLE(&data, token)
        data.append(payload)
        return data
    }

    public static func readAuxiliary(_ read: (Int) throws -> Data) throws -> AuxiliaryFrame {
        let head = try read(8)
        guard head.count == 8 else {
            throw ZeehoPXCError.protocolFailure("媒体控制头截断")
        }
        let command = uint16LE(head, 0)
        let length = Int(uint16LE(head, 2))
        let token = uint32LE(head, 4)
        guard length <= maxAuxiliaryPayload else {
            throw ZeehoPXCError.protocolFailure("媒体控制载荷过长 (\(length)B)")
        }
        let payload = length > 0 ? try read(length) : Data()
        guard payload.count == length else {
            throw ZeehoPXCError.protocolFailure("媒体控制载荷截断")
        }
        return AuxiliaryFrame(command: command, token: token, payload: payload)
    }

    /// 8-byte media config reply (`0x11`): `uint32LE(2 = H.264) + uint16LE(width) + uint16LE(height)`.
    public static func encodeMediaConfiguration(size: ZeehoFrameSize) -> Data {
        var payload = Data(capacity: 8)
        appendLE(&payload, UInt32(2))
        appendLE(&payload, UInt16(size.width))
        appendLE(&payload, UInt16(size.height))
        return payload
    }

    /// Pull-mode H.264 Annex-B frame packet: optional 8 zero bytes on the very first frame + `uint32LE(len)` + `annexB`.
    public static func encodeH264Frame(_ annexB: Data, includePrefix: Bool) throws -> Data {
        guard annexB.count > 4,
              annexB.count <= maxVideoFrameBytes,
              annexB.starts(with: [0x00, 0x00, 0x00, 0x01]) else {
            throw ZeehoPXCError.protocolFailure("H.264 Annex-B 帧无效或过长 (\(annexB.count)B)")
        }
        var data = Data(count: includePrefix ? 8 : 0)
        data.reserveCapacity((includePrefix ? 12 : 4) + annexB.count)
        appendLE(&data, UInt32(annexB.count))
        data.append(annexB)
        return data
    }

    public static func encodeJSON(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }

    public static func decodeJSONObject(_ data: Data) throws -> [String: Any] {
        var trimmed = data
        while trimmed.last == 0 {
            trimmed.removeLast()
        }
        guard let obj = try JSONSerialization.jsonObject(with: trimmed) as? [String: Any] else {
            throw ZeehoPXCError.protocolFailure("控制 JSON 格式无效")
        }
        return obj
    }

    @inline(__always)
    public static func appendLE<T: FixedWidthInteger>(_ data: inout Data, _ value: T) {
        var little = value.littleEndian
        withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
    }

    @inline(__always)
    public static func uint16LE(_ data: Data, _ offset: Int) -> UInt16 {
        let base = data.startIndex + offset
        return UInt16(data[base]) | (UInt16(data[base + 1]) << 8)
    }

    @inline(__always)
    public static func uint32LE(_ data: Data, _ offset: Int) -> UInt32 {
        UInt32(uint16LE(data, offset)) | (UInt32(uint16LE(data, offset + 2)) << 16)
    }
}

/// Local RSA-2048 identity used for PXC HUID challenge-response (`0x10010` <-> `0x10`).
public struct ZeehoPXCIdentity: @unchecked Sendable {
    public let privateKey: SecKey
    public let phoneID: String

    public init(privateKey: SecKey, phoneID: String) {
        self.privateKey = privateKey
        self.phoneID = phoneID
    }

    /// Loads the persisted device-local RSA-2048 identity from Keychain, generating and storing one on first use.
    /// Falls back cleanly to an ephemeral in-memory identity when running in unsigned/headless test environments.
    public static func loadOrGenerate() throws -> ZeehoPXCIdentity {
        let service = (Bundle.main.bundleIdentifier ?? "com.zyfzsi.NinebotDash") + ".zeeho.pxc.identity.v1"
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "identity"
        ]
        var lookup = baseQuery
        lookup[kSecReturnData as String] = true
        lookup[kSecMatchLimit as String] = kSecMatchLimitOne

        var stored: CFTypeRef?
        let status = SecItemCopyMatching(lookup as CFDictionary, &stored)
        if status == errSecSuccess,
           let data = stored as? Data,
           let dict = try? JSONSerialization.jsonObject(with: data) as? [String: String],
           let id = dict["phoneID"], UUID(uuidString: id) != nil,
           let encoded = dict["key"], let keyData = Data(base64Encoded: encoded) {
            var cfErr: Unmanaged<CFError>?
            if let key = SecKeyCreateWithData(
                keyData as CFData,
                [
                    kSecAttrKeyType: kSecAttrKeyTypeRSA,
                    kSecAttrKeyClass: kSecAttrKeyClassPrivate
                ] as CFDictionary,
                &cfErr
            ) {
                return ZeehoPXCIdentity(privateKey: key, phoneID: id)
            }
        }

        let created = try generate()
        var cfErr: Unmanaged<CFError>?
        if let rawKey = SecKeyCopyExternalRepresentation(created.privateKey, &cfErr) as Data?,
           let blob = try? ZeehoPXCProtocol.encodeJSON([
               "phoneID": created.phoneID,
               "key": rawKey.base64EncodedString()
           ]) {
            var item = baseQuery
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            item[kSecValueData as String] = blob
            let saved = SecItemAdd(item as CFDictionary, nil)
            if saved == errSecDuplicateItem {
                // Another concurrent session stored an identity first; reload to stay consistent.
                if let reloaded = try? loadExisting(query: lookup) {
                    return reloaded
                }
            }
        }
        return created
    }

    private static func loadExisting(query: [String: Any]) throws -> ZeehoPXCIdentity? {
        var stored: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &stored) == errSecSuccess,
              let data = stored as? Data,
              let dict = try JSONSerialization.jsonObject(with: data) as? [String: String],
              let id = dict["phoneID"], UUID(uuidString: id) != nil,
              let encoded = dict["key"], let keyData = Data(base64Encoded: encoded) else {
            return nil
        }
        var cfErr: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(
            keyData as CFData,
            [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPrivate] as CFDictionary,
            &cfErr
        ) else {
            return nil
        }
        return ZeehoPXCIdentity(privateKey: key, phoneID: id)
    }

    public static func generate() throws -> ZeehoPXCIdentity {
        var cfErr: Unmanaged<CFError>?
        guard let key = SecKeyCreateRandomKey(
            [
                kSecAttrKeyType: kSecAttrKeyTypeRSA,
                kSecAttrKeySizeInBits: 2048
            ] as CFDictionary,
            &cfErr
        ) else {
            throw cfErr?.takeRetainedValue() ?? ZeehoPXCError.protocolFailure("无法生成 RSA-2048 本机身份")
        }
        return ZeehoPXCIdentity(privateKey: key, phoneID: UUID().uuidString)
    }

    /// Exports the public key wrapped in X.509 SubjectPublicKeyInfo (DER), matching PXC wire format.
    public func publicKeySPKIDER() throws -> Data {
        var cfErr: Unmanaged<CFError>?
        guard let pubKey = SecKeyCopyPublicKey(privateKey),
              let pkcs1 = SecKeyCopyExternalRepresentation(pubKey, &cfErr) as Data? else {
            throw ZeehoPXCError.protocolFailure("无法导出本机 RSA 公钥")
        }
        // OID 1.2.840.113549.1.1.1 (rsaEncryption) + NULL
        let algorithm = Data([0x30, 0x0d, 0x06, 0x09, 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x01, 0x05, 0x00])
        let bitString = Self.derWrap(tag: 0x03, payload: Data([0x00]) + pkcs1)
        return Self.derWrap(tag: 0x30, payload: algorithm + bitString)
    }

    /// Signs the raw UTF-8 HUID bytes using PKCS#1 v1.5 type-1 padding (not hashed).
    public func signHUID(_ huid: String) throws -> Data {
        let message = Data(huid.utf8)
        let blockSize = SecKeyGetBlockSize(privateKey)
        guard !message.isEmpty, message.count <= blockSize - 11 else {
            throw ZeehoPXCError.protocolFailure("仪表 HUID 长度异常 (\(message.count)B)")
        }
        var cfErr: Unmanaged<CFError>?
        guard let sig = SecKeyCreateSignature(
            privateKey,
            .rsaSignatureDigestPKCS1v15Raw,
            message as CFData,
            &cfErr
        ) as Data? else {
            throw cfErr?.takeRetainedValue() ?? ZeehoPXCError.protocolFailure("RSA 签名 HUID 失败")
        }
        return sig
    }

    public func verifyHUIDSignature(_ signature: Data, huid: String) throws {
        guard let pubKey = SecKeyCopyPublicKey(privateKey) else {
            throw ZeehoPXCError.protocolFailure("本机公钥缺失")
        }
        let message = Data(huid.utf8)
        var cfErr: Unmanaged<CFError>?
        guard SecKeyVerifySignature(
            pubKey,
            .rsaSignatureDigestPKCS1v15Raw,
            message as CFData,
            signature as CFData,
            &cfErr
        ) else {
            throw ZeehoPXCError.protocolFailure("媒体通道身份回显校验失败")
        }
    }

    private static func derWrap(tag: UInt8, payload: Data) -> Data {
        var header = Data([tag])
        if payload.count < 128 {
            header.append(UInt8(payload.count))
        } else if payload.count < 256 {
            header.append(contentsOf: [0x81, UInt8(payload.count)])
        } else {
            header.append(contentsOf: [0x82, UInt8(payload.count >> 8), UInt8(payload.count & 0xFF)])
        }
        return header + payload
    }
}

/// Subnet IPv4 candidate generator & unicast TCP 10930 discovery for ZEEHO instruments.
public enum ZeehoPXCDiscovery {
    public static let savedAddressKey = "nd_zeeho_last_discovered_ip"

    /// Produces prioritized unicast IPv4 candidates in the current Wi-Fi subnet:
    /// `preferredIP` (if in subnet) -> `previousIP` -> `.1` gateway -> `.254` -> rest of `/24`.
    public static func candidates(
        localIP: String,
        netmask: String,
        preferredIP: String? = nil,
        previousIP: String? = nil
    ) -> [String] {
        guard let ip = ipv4Number(localIP),
              let mask = ipv4Number(netmask),
              mask > 0,
              mask != UInt32.max else {
            return []
        }
        let hostMask = ~mask
        guard hostMask & (hostMask + 1) == 0 else { return [] }
        let network = ip & mask
        let broadcast = network | hostMask
        let scanMask = max(mask, 0xFFFF_FF00)
        let scanNetwork = ip & scanMask
        let scanBroadcast = scanNetwork | ~scanMask
        let first = hostMask == 1 ? network : network + 1
        let last = hostMask == 1 ? broadcast : broadcast - 1

        var addresses: [UInt32] = []
        var seen = Set<UInt32>()
        func add(_ candidate: UInt32) {
            guard candidate >= first,
                  candidate <= last,
                  candidate != ip,
                  seen.insert(candidate).inserted else { return }
            addresses.append(candidate)
        }

        if let preferredIP, let pref = ipv4Number(preferredIP) { add(pref) }
        if let previousIP, let prev = ipv4Number(previousIP) { add(prev) }
        add(first)
        add(scanNetwork + 1)
        if scanBroadcast > scanNetwork { add(scanBroadcast - 1) }
        add(last)

        let scanFirst = hostMask == 1 ? scanNetwork : scanNetwork + 1
        let scanLast = hostMask == 1 ? scanBroadcast : scanBroadcast - 1
        if scanFirst <= scanLast {
            for candidate in scanFirst...scanLast {
                add(candidate)
            }
        }
        return addresses.map(ipv4String)
    }

    public static func isSameSubnet(_ ipA: String, _ ipB: String, netmask: String) -> Bool {
        guard let a = ipv4Number(ipA), let b = ipv4Number(ipB), let m = ipv4Number(netmask), m > 0 else {
            return false
        }
        return (a & m) == (b & m)
    }

    public static func netmask(forLocalIP localIP: String) -> String? {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0, let head = first else { return nil }
        defer { freeifaddrs(head) }
        var current: UnsafeMutablePointer<ifaddrs>? = head
        while let entry = current {
            defer { current = entry.pointee.ifa_next }
            guard let addr = entry.pointee.ifa_addr,
                  addr.pointee.sa_family == UInt8(AF_INET),
                  let mask = entry.pointee.ifa_netmask,
                  (entry.pointee.ifa_flags & UInt32(IFF_UP)) != 0,
                  (entry.pointee.ifa_flags & UInt32(IFF_LOOPBACK)) == 0 else { continue }
            let ipNum = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                UInt32(bigEndian: $0.pointee.sin_addr.s_addr)
            }
            guard ipv4String(ipNum) == localIP else { continue }
            return mask.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                ipv4String(UInt32(bigEndian: $0.pointee.sin_addr.s_addr))
            }
        }
        return nil
    }

    public static func ipv4Number(_ address: String) -> UInt32? {
        let parts = address.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var result: UInt32 = 0
        for part in parts {
            guard !part.isEmpty, part.allSatisfy({ $0 >= "0" && $0 <= "9" }),
                  let byte = UInt8(part) else { return nil }
            result = (result << 8) | UInt32(byte)
        }
        return result
    }

    public static func ipv4String(_ value: UInt32) -> String {
        "\(value >> 24).\((value >> 16) & 255).\((value >> 8) & 255).\(value & 255)"
    }
}
