// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Packet framing & control helpers for Ninebot 5-inch TFT dashboard projection
/// (UDP 5012 video / UDP 5013 heartbeat).
public final class NinebotPacketizer {
    public static let videoPort: UInt16 = 5012
    public static let controlPort: UInt16 = 5013
    public static let headerSize = 20
    public static let maxPayloadSize = 1380
    /// 7-inch KCP (`MTU = 1400`, `OVERHEAD = 24`, `MSS = 1376`): keep RTP datagram `20 + 1356 = 1376B`
    /// so every RTP packet maps to exactly 1 KCP segment (`frg = 0`) with zero 24-byte tail fragmentation.
    public static let kcpMaxPayloadSize = NinebotKCP.mss - headerSize // 1356

    private let lock = NSLock()
    private var sequenceNumber: UInt16 = 0

    public init() {}

    private func nextSequence() -> UInt16 {
        lock.lock()
        defer { lock.unlock() }
        let value = sequenceNumber
        sequenceNumber &+= 1
        return value
    }

    /// Splits an Annex-B H.264 access unit into Ninebot UDP 5012 datagrams.
    public func makeVideoPackets(
        annexB: Data,
        timestampMs: UInt32,
        isKeyframe: Bool,
        repeatKeyframe: Bool = false,
        maxPayloadSize: Int = NinebotPacketizer.maxPayloadSize
    ) -> [Data] {
        guard !annexB.isEmpty else { return [] }
        let effectiveMaxPayload = max(128, min(Self.maxPayloadSize, maxPayloadSize))
        var packets: [Data] = []
        let passes = (isKeyframe && repeatKeyframe) ? 2 : 1
        packets.reserveCapacity(((annexB.count + effectiveMaxPayload - 1) / effectiveMaxPayload) * passes)

        for _ in 0..<passes {
            var offset = 0
            while offset < annexB.count {
                let sliceLen = min(effectiveMaxPayload, annexB.count - offset)
                let isFirst = (offset == 0)
                let isLast = (offset + sliceLen == annexB.count)

                var header = [UInt8](repeating: 0, count: Self.headerSize)
                header[0] = 0x90
                header[1] = 0x20 | (isLast ? 0x80 : 0)
                header.putBE16(nextSequence(), at: 2)
                header.putBE32(timestampMs, at: 4)
                header[15] = 0x01
                header[17] = (isKeyframe ? 0x01 : 0x02)
                    | (isFirst ? 0x10 : 0)
                    | (isLast ? 0x08 : 0)
                let tsExt = UInt16(timestampMs & 0x03FF) | 0x0400
                header.putLE16(tsExt, at: 18)

                var datagram = Data(capacity: Self.headerSize + sliceLen)
                datagram.append(contentsOf: header)
                datagram.append(annexB[offset..<(offset + sliceLen)])
                packets.append(datagram)

                offset += sliceLen
            }
        }
        return packets
    }

    /// Builds the 20-byte UDP 5013 keep-alive probe sent once per second.
    public static func makeHeartbeat(counter: UInt32) -> Data {
        var bytes = [UInt8](repeating: 0, count: 20)
        bytes[0] = 0x85
        bytes[1] = 0xCC
        bytes[3] = 0x04
        bytes.putLE32(counter, at: 12)
        bytes[16] = 0x02
        return Data(bytes)
    }

    /// 4-byte disconnect signal sent to UDP 5013 when stopping projection.
    public static let byePacket = Data([0x80, 0xCB, 0x00, 0x00])

    /// Decoded UDP 5013 control/feedback packet from the Ninebot dashboard.
    public enum ControlMessage: Equatable, Sendable {
        case heartbeatReply(counter: UInt32, byteCount: Int)
        case sevenInchHeartbeatReply(counter: UInt32, conversation: UInt32, byteCount: Int)
        case fourThreeHeartbeatReply(counter: UInt32, byteCount: Int)
        case appLossReport(value: UInt32)
        case appRequestFps(fps: UInt32)
        case appRequestBitrate(bps: UInt32)
        case appModeChange(mode: UInt32)
        case receiverReport(fractionLost: UInt8, cumulativeLost: Int32)
        case unknown(length: Int, hexPreview: String)
    }

    /// Validates a 20-byte heartbeat reply from the 5-inch / 4.3-inch dashboard and extracts its counter.
    public static func parseHeartbeatReply(_ data: Data) -> UInt32? {
        guard data.count == 20 else { return nil }
        let b = [UInt8](data)
        guard b[0] == 0x85, b[1] == 0xCC, b[2] == 0x00, b[3] == 0x04,
              b[4] == 0x00, b[5] == 0x00, b[6] == 0x00, b[7] == 0x01,
              b[8] == 0x00, b[9] == 0x00, b[10] == 0x00, b[11] == 0x00,
              b[16] == 0x02, b[17] == 0x00, b[18] == 0x00, b[19] == 0x00 else {
            return nil
        }
        return b.getLE32(at: 12)
    }

    /// Validates a 24-byte 7-inch KCP heartbeat reply (`85 CC 00 05 ...`) and extracts `(counter, conversation)`.
    public static func parseSevenInchHeartbeatReply(_ data: Data) -> (counter: UInt32, conversation: UInt32)? {
        guard data.count == 24 else { return nil }
        let b = [UInt8](data)
        guard b[0] == 0x85, b[1] == 0xCC, b[2] == 0x00, b[3] == 0x05,
              b.getBE32(at: 4) != 0,
              b[8] == 0x00, b[9] == 0x00, b[10] == 0x00, b[11] == 0x00,
              b.getLE32(at: 16) == 2 else {
            return nil
        }
        return (b.getLE32(at: 12), b.getLE32(at: 20))
    }

    /// Parses any UDP 5013 reply/feedback packet from the dashboard (5-inch 20B pong, 7-inch 24B KCP conv pong,
    /// 4.3-inch 16B "mpv" pong, RTCP APP 1/2/3/4/5, RTCP RR, or unknown).
    public static func parseControlMessage(_ data: Data) -> ControlMessage {
        let b = [UInt8](data)
        // 1. Exact 5-inch (and 4.3-inch RTCP) 20-byte pong
        if let counter = parseHeartbeatReply(data) {
            return .heartbeatReply(counter: counter, byteCount: b.count)
        }
        // 2. 7-inch KCP dashboard 24-byte reply (85 CC 00 05 ... SSRC!=0 + LE32 conversation at 20..23)
        if let seven = parseSevenInchHeartbeatReply(data) {
            return .sevenInchHeartbeatReply(counter: seven.counter, conversation: seven.conversation, byteCount: b.count)
        }
        if b.count == 24, b[0] == 0x85, b[1] == 0xCC, b[2] == 0x00, b[3] == 0x05, b.getBE32(at: 4) != 0 {
            return .sevenInchHeartbeatReply(counter: b.getLE32(at: 12), conversation: b.getLE32(at: 20), byteCount: b.count)
        }
        // 3. 4.3-inch JPEG/mpv dashboard 16-byte reply (85 CC 00 03 ... "mpv")
        if b.count == 16, b[0] == 0x85, b[1] == 0xCC, b[2] == 0x00, b[3] == 0x03,
           b[8] == 0x6D, b[9] == 0x70, b[10] == 0x76 {
            return .fourThreeHeartbeatReply(counter: b.getLE32(at: 12), byteCount: b.count)
        }
        // 4. Relaxed RTCP APP (V=2, PT=204 / 0xCC)
        if b.count >= 8, (b[0] >> 6) == 2, b[1] == 0xCC {
            let subtype = b[0] & 0x1F
            switch subtype {
            case 5:
                // Accept 20-byte 5-inch pong variants (SSRC != 0 avoids echoing own probe)
                let ssrc = b.getBE32(at: 4)
                if ssrc != 0, b.count == 20 {
                    let counter = b.getLE32(at: 12)
                    return .heartbeatReply(counter: counter, byteCount: b.count)
                }
            case 1 where b.count >= 16:
                return .appLossReport(value: b.getLE32(at: 12))
            case 2 where b.count >= 16:
                return .appRequestFps(fps: b.getLE32(at: 12))
            case 3 where b.count >= 16:
                return .appRequestBitrate(bps: b.getLE32(at: 12))
            case 4 where b.count >= 16:
                return .appModeChange(mode: b.getLE32(at: 12))
            default:
                break
            }
        }
        // 3. Standard RTCP Receiver Report (V=2, PT=201 / 0xC9, RC >= 1, >= 32 bytes)
        if b.count >= 32, (b[0] >> 6) == 2, (b[0] & 0x1F) >= 1, b[1] == 0xC9 {
            let fractionLost = b[12]
            let raw24 = (Int32(b[13]) << 16) | (Int32(b[14]) << 8) | Int32(b[15])
            // Sign-extend 24-bit signed cumulative packets lost per RFC 3550
            let cumulativeLost = (raw24 & 0x0080_0000) != 0 ? (raw24 | Int32(bitPattern: 0xFF00_0000)) : raw24
            return .receiverReport(fractionLost: fractionLost, cumulativeLost: cumulativeLost)
        }
        let preview = b.prefix(24).map { String(format: "%02x", $0) }.joined(separator: " ")
        return .unknown(length: b.count, hexPreview: preview)
    }
}

public enum NinebotJPEGError: LocalizedError, Equatable {
    case invalidJPEG

    public var errorDescription: String? {
        switch self {
        case .invalidJPEG: return "JPEG 帧数据不完整（缺少 SOI/EOI 标记）"
        }
    }
}

/// RTP/UDP 5012 + RTCP/UDP 5013 packetizer for Ninebot 4.3-inch JPEG dashboards (aligned byte-for-byte with `xmz28/CarWithin`).
public final class NinebotJPEGPacketizer {
    public static let headerSize = 20
    public static let chunkSize = 1400

    public let ssrc: UInt32
    private let lock = NSLock()
    private var sequenceNumber: UInt16 = 0
    private var packetCount: UInt32 = 0
    private var octetCount: UInt32 = 0

    public init(ssrc: UInt32 = UInt32.random(in: 1...UInt32.max)) {
        self.ssrc = ssrc == 0 ? 1 : ssrc
    }

    /// Splits a valid `FF D8 ... FF D9` JPEG image into 20B-header + 1400B-payload UDP 5012 datagrams.
    public func makeVideoPackets(jpeg: Data, timestampMs: UInt32) throws -> [Data] {
        let bytes = [UInt8](jpeg)
        guard bytes.count >= 4,
              bytes[0] == 0xFF, bytes[1] == 0xD8,
              bytes[bytes.count - 2] == 0xFF, bytes[bytes.count - 1] == 0xD9 else {
            throw NinebotJPEGError.invalidJPEG
        }

        return lock.withLock {
            var packets: [Data] = []
            packets.reserveCapacity((jpeg.count + Self.chunkSize - 1) / Self.chunkSize)
            var offset = 0
            while offset < jpeg.count {
                let count = min(Self.chunkSize, jpeg.count - offset)
                let isLast = (offset + count == jpeg.count)

                var header = [UInt8](repeating: 0, count: Self.headerSize)
                header[0] = 0x90
                header[1] = 0x20 | (isLast ? 0x80 : 0)
                header.putBE16(sequenceNumber, at: 2)
                sequenceNumber &+= 1
                header.putBE32(timestampMs, at: 4)
                header.putBE32(ssrc, at: 8)
                header[15] = 0x01
                header[17] = 0x01

                var datagram = Data(capacity: Self.headerSize + count)
                datagram.append(contentsOf: header)
                datagram.append(jpeg[offset..<(offset + count)])
                packets.append(datagram)

                packetCount &+= 1
                octetCount &+= UInt32(count)
                offset += count
            }
            return packets
        }
    }

    /// Builds the 16-byte 4.3-inch `"mpv"` keep-alive packet sent to UDP 5013 once per second.
    public static func makeHeartbeat(counter: UInt32) -> Data {
        var bytes = [UInt8](repeating: 0, count: 16)
        bytes[0] = 0x85
        bytes[1] = 0xCC
        bytes[3] = 0x03
        bytes[7] = 0x01
        bytes[8] = 0x6D // 'm'
        bytes[9] = 0x70 // 'p'
        bytes[10] = 0x76 // 'v'
        bytes.putLE32(counter, at: 12)
        return Data(bytes)
    }

    /// Builds the 72-byte compound RTCP SR + BYE (`"jlibrtp says bye bye!"`) packet sent on clean stop.
    public func makeBye(timestampMs: UInt32, unixMilliseconds: UInt64) -> Data {
        let (pkts, octs) = lock.withLock { (packetCount, octetCount) }
        let reason = Array("jlibrtp says bye bye!".utf8)
        let byeLength = 44
        var bytes = [UInt8](repeating: 0, count: 28 + byeLength)
        bytes[0] = 0x80
        bytes[1] = 200
        bytes[3] = 6
        bytes.putBE32(ssrc, at: 4)
        bytes.putBE32(UInt32(truncatingIfNeeded: unixMilliseconds / 1_000 + 2_208_988_800), at: 8)
        let ms = unixMilliseconds % 1_000
        let fraction = UInt32(Double(ms) * 4_294_967_296.0 / 1_000.0)
        bytes.putBE32(fraction, at: 12)
        bytes.putBE32(timestampMs, at: 16)
        bytes.putBE32(pkts, at: 20)
        bytes.putBE32(octs, at: 24)
        bytes[28] = 0x81
        bytes[29] = 203
        bytes.putBE16(UInt16(byeLength / 4 - 1), at: 30)
        bytes.putBE32(ssrc, at: 32)
        bytes[36] = UInt8(reason.count)
        bytes.replaceSubrange(37..<(37 + reason.count), with: reason)
        return Data(bytes)
    }
}

public enum AnnexBError: LocalizedError {
    case truncatedLengthPrefix
    case invalidNALULength

    public var errorDescription: String? {
        switch self {
        case .truncatedLengthPrefix: return "H.264 AVCC 长度字段不完整"
        case .invalidNALULength: return "H.264 AVCC NAL 长度越界"
        }
    }
}

public enum AnnexBConverter {
    /// Strictly converts 4-byte length-prefixed AVCC data from VideoToolbox into Annex-B start codes.
    public static func avccToAnnexB(_ avcc: Data) throws -> Data {
        guard !avcc.isEmpty else { return Data() }
        let bytes = [UInt8](avcc)
        var out = Data()
        out.reserveCapacity(bytes.count + 16)
        var cursor = 0
        while cursor < bytes.count {
            guard bytes.count - cursor >= 4 else { throw AnnexBError.truncatedLengthPrefix }
            let naluLen = Int(bytes.getBE32(at: cursor))
            cursor += 4
            guard naluLen > 0, naluLen <= bytes.count - cursor else {
                throw AnnexBError.invalidNALULength
            }
            out.append(contentsOf: [0x00, 0x00, 0x00, 0x01])
            out.append(contentsOf: bytes[cursor..<(cursor + naluLen)])
            cursor += naluLen
        }
        return out
    }

    public static func containsNALType(_ nalType: UInt8, in annexB: Data) -> Bool {
        let bytes = [UInt8](annexB)
        guard bytes.count >= 4 else { return false }
        var i = 0
        while i < bytes.count - 3 {
            if bytes[i] == 0 && bytes[i + 1] == 0 {
                if bytes[i + 2] == 1, i + 3 < bytes.count {
                    if (bytes[i + 3] & 0x1F) == nalType { return true }
                    i += 3
                    continue
                } else if bytes[i + 2] == 0, i + 3 < bytes.count, bytes[i + 3] == 1, i + 4 < bytes.count {
                    if (bytes[i + 4] & 0x1F) == nalType { return true }
                    i += 4
                    continue
                }
            }
            i += 1
        }
        return false
    }
}

private extension Array where Element == UInt8 {
    mutating func putBE16(_ v: UInt16, at i: Int) {
        self[i] = UInt8((v >> 8) & 0xFF)
        self[i + 1] = UInt8(v & 0xFF)
    }

    mutating func putBE32(_ v: UInt32, at i: Int) {
        self[i] = UInt8((v >> 24) & 0xFF)
        self[i + 1] = UInt8((v >> 16) & 0xFF)
        self[i + 2] = UInt8((v >> 8) & 0xFF)
        self[i + 3] = UInt8(v & 0xFF)
    }

    mutating func putLE16(_ v: UInt16, at i: Int) {
        self[i] = UInt8(v & 0xFF)
        self[i + 1] = UInt8((v >> 8) & 0xFF)
    }

    mutating func putLE32(_ v: UInt32, at i: Int) {
        self[i] = UInt8(v & 0xFF)
        self[i + 1] = UInt8((v >> 8) & 0xFF)
        self[i + 2] = UInt8((v >> 16) & 0xFF)
        self[i + 3] = UInt8((v >> 24) & 0xFF)
    }

    func getBE32(at i: Int) -> UInt32 {
        (UInt32(self[i]) << 24)
            | (UInt32(self[i + 1]) << 16)
            | (UInt32(self[i + 2]) << 8)
            | UInt32(self[i + 3])
    }

    func getLE32(at i: Int) -> UInt32 {
        UInt32(self[i])
            | (UInt32(self[i + 1]) << 8)
            | (UInt32(self[i + 2]) << 16)
            | (UInt32(self[i + 3]) << 24)
    }
}
