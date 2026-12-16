// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Protocol constants for APT / Anpei motor controllers:
/// - Legacy binary V6.0- (`FD 48 55`) and V6.0+ (`FD 48 60`)
/// - AUSI custom binary (`FD 48 56`)
/// - New A8 binary stream (`0xA8 | payload... | SUM_R[sum] | SUM_T[255-sum]`) with CSV text fallback
public enum APTBLEConstants {
    /// Prioritize `FFE0` and `FF00` ahead of `FFF0` (matches Habe `apt-a8` service rank 3 > 2 and `apt-legacy`/`apt-ausi` lists)
    /// so dual-service BLE chips (with an auxiliary `FFF0` OTA/config service alongside `FFE0`/`FF00` UART) bind the real UART service.
    public static let preferredServiceUUIDs = [
        "0000FFE0-0000-1000-8000-00805F9B34FB",
        "0000FF00-0000-1000-8000-00805F9B34FB",
        "0000FFF0-0000-1000-8000-00805F9B34FB",
        "FE400001-B5A3-F393-E0A9-E50E24DCCA9E"
    ]
    /// Explicitly excludes Ninebot's Nordic UART (`6E400001`) so the controller channel can never write to a Ninebot vehicle.
    public static let fallbackServiceUUIDs = [
        "0000FF01-0000-1000-8000-00805F9B34FB",
        "0000FFE5-0000-1000-8000-00805F9B34FB"
    ]
    public static let preferredNotifyUUIDs = [
        "0000FFE1-0000-1000-8000-00805F9B34FB",
        "0000FF01-0000-1000-8000-00805F9B34FB",
        "0000FFF1-0000-1000-8000-00805F9B34FB",
        "FE400003-B5A3-F393-E0A9-E50E24DCCA9E",
        "0000FFE2-0000-1000-8000-00805F9B34FB"
    ]
    public static let preferredWriteUUIDs = [
        "0000FFE2-0000-1000-8000-00805F9B34FB",
        "0000FFE1-0000-1000-8000-00805F9B34FB",
        "0000FF02-0000-1000-8000-00805F9B34FB",
        "0000FF01-0000-1000-8000-00805F9B34FB",
        "0000FFF2-0000-1000-8000-00805F9B34FB",
        "0000FFF1-0000-1000-8000-00805F9B34FB",
        "FE400002-B5A3-F393-E0A9-E50E24DCCA9E"
    ]

    public static let legacyFrameLength: Int = 32
    public static let legacyWarmupFrameCount: Int = 3
    /// Confirmed realtime response header for `FD4855` / `FD4860` / `FD4856` queries.
    /// Non-realtime parameter table headers (`FB/F0/F2/D2/F6/FE/D5/D6/D7`) are excluded from realtime decode.
    public static let legacyRealtimeHead: UInt8 = 0xDF

    /// Strictly read-only 3-byte realtime query commands for binary APT variants.
    public static let cmdRealtimeV5 = Data([0xFD, 0x48, 0x55])
    public static let cmdRealtimeV6 = Data([0xFD, 0x48, 0x60])
    public static let cmdRealtimeAusi = Data([0xFD, 0x48, 0x56])

    public static let a8FrameMagic: UInt8 = 0xA8
    public static let a8PollIntervalSec: TimeInterval = 0.08

    /// Legacy plain CSV representation kept for diagnostic/CSV compatibility (`A8,02,01,22,0A,2A,59,A6`).
    public static let a8InitFrameString: String = APTA8Codec.buildFrame(fields: ["02", "01", "22", "0A", "2A"])
    /// Strictly read-only binary A8 controller-info handshake (`02,01,22,0A,2A` -> `A8 02 01 22 0A 2A 95 8A`).
    public static let a8InitPacket: Data = APTA8Codec.buildBinaryFrame(payload: [0x02, 0x01, 0x22, 0x0A, 0x2A])
    /// Strictly read-only binary A8 realtime poll (`02,01,24,01,1B` -> `A8 02 01 24 01 1B 8C 95`, 80 ms).
    public static let a8RealtimePacket: Data = APTA8Codec.buildBinaryFrame(payload: [0x02, 0x01, 0x24, 0x01, 0x1B])

    public static let knownNameKeywords: [String] = [
        "APT", "ANPEI", "安沛", "NEOPOLO"
    ]

    public static let excludedNameKeywords: [String] = [
        "NINEBOT", "SEGWAY", "YUANQU", "FARDRIVER", "CONTROLDM",
        "LINGBO", "LBMC", "SUNIU", "速牛", "HW_", "HOBBYWING", "好盈",
        "ANT@", "ANT-", "ANT_", "JK-", "JK_", "JBD", "DALY", "HBB", "LEDDMX", "APPLE", "AIRPOD"
    ]

    /// 256-entry substitution table `SUM_R` used by real APT A8 firmware (`26424326.js`).
    public static let a8SumR: [UInt8] = [
        179, 165, 196, 51, 108, 98, 15, 10, 5, 127, 69, 2, 141, 217, 157, 12,
        127, 19, 253, 0, 162, 232, 5, 146, 46, 191, 79, 131, 48, 128, 245, 20,
        47, 167, 84, 192, 16, 151, 16, 42, 55, 48, 89, 85, 239, 163, 108, 19,
        12, 133, 92, 192, 207, 35, 18, 47, 9, 22, 146, 229, 131, 23, 129, 133,
        158, 20, 228, 140, 55, 131, 43, 62, 205, 246, 110, 225, 230, 239, 246, 40,
        174, 246, 255, 242, 226, 234, 188, 53, 236, 149, 156, 52, 80, 130, 204, 249,
        70, 19, 253, 255, 168, 206, 103, 47, 15, 248, 14, 13, 58, 101, 68, 52,
        175, 142, 111, 0, 164, 228, 12, 138, 31, 100, 244, 217, 93, 108, 222, 86,
        113, 205, 38, 129, 45, 33, 205, 227, 69, 95, 192, 67, 178, 172, 93, 29,
        85, 116, 51, 80, 221, 186, 9, 23, 234, 172, 34, 58, 114, 123, 192, 134,
        101, 105, 231, 122, 140, 36, 99, 67, 183, 82, 13, 235, 23, 109, 73, 205,
        233, 209, 211, 76, 84, 19, 188, 196, 149, 149, 175, 193, 89, 87, 121, 111,
        106, 16, 200, 82, 142, 126, 51, 55, 173, 250, 123, 107, 49, 79, 17, 42,
        178, 204, 216, 90, 211, 152, 43, 122, 103, 70, 34, 213, 217, 169, 17, 251,
        202, 234, 82, 113, 251, 215, 69, 168, 110, 126, 148, 44, 200, 251, 188, 30,
        250, 142, 201, 228, 32, 241, 96, 31, 169, 232, 3, 221, 185, 25, 145, 17
    ]

    /// 256-entry substitution table `SUM_T` used by real APT A8 firmware (`26424326.js`).
    public static let a8SumT: [UInt8] = [
        39, 203, 5, 153, 7, 109, 150, 188, 87, 140, 74, 173, 160, 158, 143, 175,
        104, 32, 188, 79, 86, 45, 81, 153, 151, 79, 128, 139, 127, 149, 237, 202,
        116, 230, 179, 148, 8, 148, 167, 246, 101, 52, 224, 63, 238, 174, 119, 180,
        35, 144, 139, 133, 197, 168, 136, 0, 59, 209, 169, 5, 53, 13, 188, 186,
        143, 212, 38, 127, 120, 172, 38, 37, 211, 250, 94, 90, 221, 24, 143, 104,
        17, 167, 164, 32, 73, 39, 242, 16, 37, 197, 190, 253, 176, 115, 255, 141,
        65, 62, 102, 67, 160, 220, 156, 176, 106, 133, 203, 232, 183, 5, 95, 52,
        249, 14, 14, 6, 40, 210, 21, 50, 28, 209, 197, 90, 58, 240, 63, 170,
        82, 204, 124, 198, 200, 77, 144, 1, 242, 126, 47, 208, 194, 156, 112, 126,
        165, 109, 209, 33, 170, 210, 123, 204, 231, 160, 200, 6, 25, 172, 3, 123,
        138, 37, 111, 242, 56, 39, 138, 127, 51, 140, 146, 250, 71, 6, 73, 175,
        219, 107, 246, 87, 25, 79, 172, 72, 79, 216, 206, 232, 149, 206, 211, 103,
        177, 242, 71, 174, 55, 145, 18, 146, 245, 88, 253, 78, 141, 106, 114, 48,
        100, 176, 131, 146, 187, 112, 47, 12, 28, 34, 224, 232, 248, 127, 55, 214,
        142, 218, 12, 225, 14, 179, 177, 162, 255, 138, 119, 180, 222, 241, 116, 104,
        8, 229, 131, 185, 218, 94, 139, 130, 22, 37, 5, 238, 136, 230, 184, 48
    ]
}

// MARK: - APT Legacy / AUSI 32-Byte Binary Framing

public enum APTLegacyCodec {
    /// Sign-magnitude 16-bit little-endian: bit15 = sign, low 15 bits = magnitude.
    public static func sm16LE(_ b: [UInt8], _ offset: Int) -> Int {
        let v = u16LE(b, offset)
        return (v & 0x8000) != 0 ? -Int(v & 0x7FFF) : Int(v)
    }

    public static func u16LE(_ b: [UInt8], _ offset: Int) -> UInt16 {
        UInt16(b[offset]) | (UInt16(b[offset + 1]) << 8)
    }

    /// Strict realtime frame plausibility check: requires confirmed `0xDF` realtime head plus value bounds.
    public static func isPlausibleRealtimeFrame(_ f: [UInt8]) -> Bool {
        guard f.count == APTBLEConstants.legacyFrameLength,
              f[0] == APTBLEConstants.legacyRealtimeHead else {
            return false
        }
        let volts = Double(u16LE(f, 2)) * 0.01
        let amps = Double(sm16LE(f, 4)) * 0.1
        let rpm = sm16LE(f, 6)
        let mosTemp = Int(f[8]) - 10
        let motorTemp = Int(f[12]) * 2
        let gearRaw = Int(f[30])
        return volts >= 10.0 && volts <= 220.0
            && abs(amps) <= 1000.0
            && abs(rpm) <= 15_000
            && mosTemp >= -40 && mosTemp <= 160
            && motorTemp >= 0 && motorTemp <= 240
            && gearRaw >= 0 && gearRaw <= 10
    }
}

/// Resynchronizing byte-stream extractor for checksum-less 32-byte APT `0xDF` realtime frames.
/// After any loss of alignment (dropped bytes), requires verifying the next `0xDF` frame boundary
/// before locking onto a candidate offset so shifted payload bytes cannot poison live telemetry.
public final class APTLegacyFrameAccumulator {
    private var buffer: [UInt8] = []
    private let maxBufferBytes: Int
    private var needsBoundaryConfirmation = false

    public init(maxBufferBytes: Int = 1024) {
        self.maxBufferBytes = max(128, maxBufferBytes)
    }

    public func reset() {
        buffer.removeAll(keepingCapacity: true)
        needsBoundaryConfirmation = false
    }

    public func feed(_ chunk: Data) -> (frames: [[UInt8]], droppedBytes: Int) {
        guard !chunk.isEmpty else { return ([], 0) }
        buffer.append(contentsOf: chunk)
        if buffer.count > maxBufferBytes {
            buffer.removeFirst(buffer.count - maxBufferBytes)
            needsBoundaryConfirmation = true
        }

        var frames: [[UInt8]] = []
        var dropped = 0
        var i = 0
        let frameLen = APTBLEConstants.legacyFrameLength

        while buffer.count - i >= frameLen {
            if buffer[i] == APTBLEConstants.legacyRealtimeHead {
                let candidate = Array(buffer[i..<(i + frameLen)])
                if APTLegacyCodec.isPlausibleRealtimeFrame(candidate) {
                    if needsBoundaryConfirmation {
                        if buffer.count - i < frameLen * 2 {
                            break
                        }
                        let nextCand = Array(buffer[(i + frameLen)..<(i + frameLen * 2)])
                        if APTLegacyCodec.isPlausibleRealtimeFrame(nextCand) {
                            needsBoundaryConfirmation = false
                            frames.append(candidate)
                            i += frameLen
                            continue
                        }
                    } else {
                        frames.append(candidate)
                        i += frameLen
                        continue
                    }
                }
            }
            needsBoundaryConfirmation = true
            dropped += 1
            i += 1
        }

        if i > 0 {
            buffer.removeFirst(i)
        }
        if buffer.count < frameLen {
            if let firstSync = buffer.firstIndex(of: APTBLEConstants.legacyRealtimeHead) {
                if firstSync > 0 {
                    needsBoundaryConfirmation = true
                    dropped += firstSync
                    buffer.removeFirst(firstSync)
                }
            } else if !buffer.isEmpty {
                needsBoundaryConfirmation = true
                dropped += buffer.count
                buffer.removeAll(keepingCapacity: true)
            }
        }
        return (frames, dropped)
    }
}

// MARK: - APT New A8 Binary + CSV Framing & Payload Decoder

public struct APTA8Frame: Sendable, Equatable {
    public let payload: [UInt8]
    public let isRealtime: Bool
}

public struct APTA8Layout: Sendable, Equatable {
    public let offset: Int
    public let isLittleEndian: Bool

    public init(offset: Int, isLittleEndian: Bool) {
        self.offset = offset
        self.isLittleEndian = isLittleEndian
    }
}

public struct APTA8RealtimeSample: Sendable, Equatable {
    public let offset: Int
    public let isLittleEndian: Bool
    public let voltageVolts: Double
    public let busCurrentAmps: Double
    public let rawRpm: Int
    public let mosfetTempC: Int
    public let motorTempC: Int
    public let phaseCurrentPeakAmps: Double
    public let throttleVoltageVolts: Double
    public let gear: Int?
    public let statusBits: UInt16
    public let faultBits: UInt16
    public let portBits: UInt16
    public let iqRefRaw: Int
    public let iqActRaw: Int
    public let idRefRaw: Int
    public let idActRaw: Int
    public let brakeActive: Bool
    public let phaseCurrentAmps: Double
}

public enum APTA8Codec {
    /// Unscrambled plain `(sum, 255 - sum)` checksum used by legacy CSV test fixtures.
    public static func checksum(_ bytes: [UInt8]) -> (UInt8, UInt8) {
        var sum: UInt32 = 0
        for b in bytes {
            sum &+= UInt32(b)
        }
        let s = UInt8(sum & 0xFF)
        return (s, UInt8((0xFF - Int(s)) & 0xFF))
    }

    /// Real-hardware A8 substitution-box checksum `(SUM_R[sum], SUM_T[255 - sum])`.
    public static func tableChecksum<S: Sequence>(_ bytes: S) -> (UInt8, UInt8) where S.Element == UInt8 {
        var sum: UInt32 = 0
        for b in bytes {
            sum &+= UInt32(b)
        }
        let idx = Int(sum & 0xFF)
        return (APTBLEConstants.a8SumR[idx], APTBLEConstants.a8SumT[(0xFF - idx) & 0xFF])
    }

    /// Builds a real-hardware binary A8 packet (`0xA8 | payload | SUM_R[sum] | SUM_T[255-sum]`).
    public static func buildBinaryFrame(payload: [UInt8]) -> Data {
        let (r, t) = tableChecksum(payload)
        var out: [UInt8] = [APTBLEConstants.a8FrameMagic]
        out.reserveCapacity(payload.count + 3)
        out.append(contentsOf: payload)
        out.append(r)
        out.append(t)
        return Data(out)
    }

    public static func parseBinaryFrame(_ raw: [UInt8]) -> APTA8Frame? {
        guard raw.count >= 9, raw[0] == APTBLEConstants.a8FrameMagic else { return nil }
        let payload = Array(raw[1..<(raw.count - 2)])
        let sumA = raw[raw.count - 2]
        let sumB = raw[raw.count - 1]
        let (expR, expT) = tableChecksum(payload)
        guard sumA == expR && sumB == expT else { return nil }
        return APTA8Frame(payload: payload, isRealtime: containsRealtimeMarker(payload))
    }

    public static func buildFrame(fields: [String], useSubstitutionTable: Bool = false) -> String {
        let tokens = fields
            .flatMap { $0.split(separator: ",") }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
            .filter { !$0.isEmpty }
        let bytes = tokens.compactMap { parseStrictHexByte($0) }
        let (a, b) = useSubstitutionTable ? tableChecksum(bytes) : checksum(bytes)
        let parts = ["A8"] + tokens + [String(format: "%02X", a), String(format: "%02X", b)]
        return parts.joined(separator: ",")
    }

    public static func parseStrictHexByte(_ token: String) -> UInt8? {
        guard !token.isEmpty, token.count <= 2 else { return nil }
        var value: UInt8 = 0
        for scalar in token.unicodeScalars {
            let v: UInt8
            switch scalar.value {
            case 48...57: v = UInt8(scalar.value - 48)
            case 65...70: v = UInt8(scalar.value - 55)
            case 97...102: v = UInt8(scalar.value - 87)
            default: return nil
            }
            value = (value << 4) | v
        }
        return value
    }

    public static func parseFrame(_ rawLine: String) -> APTA8Frame? {
        let compact = rawLine
            .filter { !$0.isWhitespace }
            .uppercased()
        guard !compact.isEmpty, !compact.hasPrefix(","), !compact.hasSuffix(",") else { return nil }
        let tokens = compact.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        guard tokens.count >= 5, tokens[0] == "A8" else { return nil }

        let payloadTokens = Array(tokens[1..<(tokens.count - 2)])
        var payload: [UInt8] = []
        payload.reserveCapacity(payloadTokens.count)
        for tok in payloadTokens {
            guard let b = parseStrictHexByte(tok) else { return nil }
            payload.append(b)
        }
        guard let sumA = parseStrictHexByte(tokens[tokens.count - 2]),
              let sumB = parseStrictHexByte(tokens[tokens.count - 1]) else {
            return nil
        }
        let (plainA, plainB) = checksum(payload)
        let (tableA, tableB) = tableChecksum(payload)
        guard (sumA == tableA && sumB == tableB) || (sumA == plainA && sumB == plainB) else {
            return nil
        }
        return APTA8Frame(payload: payload, isRealtime: containsRealtimeMarker(payload))
    }

    private static func containsRealtimeMarker(_ payload: [UInt8]) -> Bool {
        guard payload.count >= 2 else { return false }
        for idx in 0..<(payload.count - 1) {
            if payload[idx] == 0x24 && payload[idx + 1] == 0x01 {
                return true
            }
        }
        return false
    }

    /// Decodes an A8 binary realtime payload.
    /// - Skips the optional `0x1B` length byte right after `24 01` (matching `C56D7E67.pretty.js` line 551).
    /// - When `confirmedLayout` is supplied (already locked for this session), decodes directly at that layout.
    /// - When `allowDefaultBigEndianOnTie` is true (after 3+ consecutive parked symmetric frames), breaks a pure
    ///   BE/LE tie at `postMarkerStart` in favor of Big-Endian so a stationary 77V scooter never starves the watchdog.
    public static func parseRealtimePayload(
        _ b: [UInt8],
        confirmedLayout: APTA8Layout? = nil,
        allowDefaultBigEndianOnTie: Bool = false
    ) -> APTA8RealtimeSample? {
        guard b.count >= 12 else { return nil }

        if let layout = confirmedLayout {
            guard layout.offset >= 0, layout.offset + 12 <= b.count else { return nil }
            return decodeCandidate(b, off: layout.offset, le: layout.isLittleEndian)
        }

        var markerEnd: Int?
        for i in 0..<(b.count - 1) {
            if b[i] == 0x24 && b[i + 1] == 0x01 {
                var start = i + 2
                if start < b.count && b[start] == 0x1B && (b.count - (start + 1)) == 27 {
                    start += 1
                }
                markerEnd = start
                break
            }
        }

        var allCandidates: [APTA8RealtimeSample] = []
        for off in 0...(b.count - 12) {
            for le in [false, true] {
                if let sample = decodeCandidate(b, off: off, le: le) {
                    allCandidates.append(sample)
                }
            }
        }
        guard !allCandidates.isEmpty else { return nil }

        let domain: [APTA8RealtimeSample]
        if let mEnd = markerEnd {
            let postMarkerFull = allCandidates.filter { $0.offset >= mEnd && ($0.offset + 27 <= b.count) }
            if !postMarkerFull.isEmpty {
                domain = postMarkerFull
            } else {
                let postMarker = allCandidates.filter { $0.offset >= mEnd }
                domain = postMarker.isEmpty ? allCandidates : postMarker
            }
        } else {
            let fullOnly = allCandidates.filter { $0.offset + 27 <= b.count }
            domain = fullOnly.isEmpty ? allCandidates : fullOnly
        }

        if domain.count == 1, let unique = domain.first {
            return unique
        }
        if allowDefaultBigEndianOnTie,
           let firstOff = domain.first?.offset,
           domain.allSatisfy({ $0.offset == firstOff }),
           let beFirst = domain.first(where: { !$0.isLittleEndian }) {
            return beFirst
        }
        return nil
    }

    private static func decodeCandidate(_ b: [UInt8], off: Int, le: Bool) -> APTA8RealtimeSample? {
        let voltage = Double(rd16(b, off, le)) / 10.0
        let busCurrent = Double(rdS16(b, off + 2, le)) / 10.0
        let rpm = Int(rdS16(b, off + 4, le))
        let mosT = Int(b[off + 6]) - 55
        let motT = Int(b[off + 7]) - 55
        let peak = Double(rd16(b, off + 8, le)) / 10.0
        let thrV = Double(rd16(b, off + 10, le)) / 100.0

        guard voltage >= 10.0 && voltage <= 320.0,
              busCurrent >= -100.0 && busCurrent <= 1000.0,
              rpm >= -8000 && rpm <= 8000,
              mosT >= -45 && mosT <= 165,
              motT >= -45 && motT <= 200,
              peak >= 0.0 && peak <= 3200.0,
              thrV >= 0.0 && thrV <= 6.5 else {
            return nil
        }

        let hasEnd: (Int) -> Bool = { end in end <= b.count }
        let gearByte: UInt8? = hasEnd(off + 13) ? b[off + 12] : nil
        let statusBits: UInt16 = hasEnd(off + 15) ? rd16(b, off + 13, le) : 0
        let faultBits: UInt16 = hasEnd(off + 17) ? rd16(b, off + 15, le) : 0
        let portBits: UInt16 = hasEnd(off + 19) ? rd16(b, off + 17, le) : 0
        let iqRefRaw: Int = hasEnd(off + 21) ? Int(rdS16(b, off + 19, le)) : 0
        let iqActRaw: Int = hasEnd(off + 23) ? Int(rdS16(b, off + 21, le)) : 0
        let idRefRaw: Int = hasEnd(off + 25) ? Int(rdS16(b, off + 23, le)) : 0
        let idActRaw: Int = hasEnd(off + 27) ? Int(rdS16(b, off + 25, le)) : 0
        let brake = ((statusBits & (1 << 4)) != 0)
            || ((portBits & (1 << 5)) != 0)
            || ((portBits & (1 << 6)) != 0)
        let phaseAmps = peak > 0.0 ? peak : (Double(abs(iqActRaw)) / 10.0)
        if phaseAmps > 0.0 && abs(busCurrent) > phaseAmps * 2.0 + 20.0 {
            return nil
        }
        if phaseAmps == 0.0 && hasEnd(off + 23) && abs(busCurrent) > 40.0 {
            return nil
        }

        return APTA8RealtimeSample(
            offset: off,
            isLittleEndian: le,
            voltageVolts: voltage,
            busCurrentAmps: busCurrent,
            rawRpm: rpm,
            mosfetTempC: mosT,
            motorTempC: motT,
            phaseCurrentPeakAmps: peak,
            throttleVoltageVolts: thrV,
            gear: gearByte.map { Int($0 & 0x0F) },
            statusBits: statusBits,
            faultBits: faultBits,
            portBits: portBits,
            iqRefRaw: iqRefRaw,
            iqActRaw: iqActRaw,
            idRefRaw: idRefRaw,
            idActRaw: idActRaw,
            brakeActive: brake,
            phaseCurrentAmps: phaseAmps
        )
    }

    private static func rd16(_ b: [UInt8], _ i: Int, _ le: Bool) -> UInt16 {
        le ? (UInt16(b[i]) | (UInt16(b[i + 1]) << 8)) : ((UInt16(b[i]) << 8) | UInt16(b[i + 1]))
    }

    private static func rdS16(_ b: [UInt8], _ i: Int, _ le: Bool) -> Int16 {
        Int16(bitPattern: rd16(b, i, le))
    }
}

/// Dual-format streaming extractor for APT A8 BLE notifications:
/// - Primary: real-hardware binary `0xA8` frames verified with `SUM_R` / `SUM_T` substitution tables
///   (handles split 20B BLE chunks, coalesced packets, and embedded `0xA8` data bytes).
/// - Fallback: chunk-boundary-invariant ASCII CSV `A8,...` extractor.
public final class APTA8FrameAccumulator {
    private enum LockedMode {
        case binary
        case csv
    }

    private var lockedMode: LockedMode?
    private var binaryBuffer: [UInt8] = []
    private var csvBuffer: [UInt8] = []
    private let maxBufferBytes: Int

    public init(maxBufferChars: Int = 4096) {
        self.maxBufferBytes = max(256, maxBufferChars)
    }

    public func reset() {
        lockedMode = nil
        binaryBuffer.removeAll(keepingCapacity: true)
        csvBuffer.removeAll(keepingCapacity: true)
    }

    public func feed(_ chunk: Data) -> (frames: [APTA8Frame], droppedBytes: Int) {
        guard !chunk.isEmpty else { return ([], 0) }

        switch lockedMode {
        case .binary:
            return feedBinary(chunk)
        case .csv:
            return feedCSV(chunk)
        case .none:
            let binRes = feedBinary(chunk)
            if !binRes.frames.isEmpty {
                lockedMode = .binary
                csvBuffer.removeAll(keepingCapacity: true)
                return binRes
            }
            let csvRes = feedCSV(chunk)
            if !csvRes.frames.isEmpty {
                lockedMode = .csv
                binaryBuffer.removeAll(keepingCapacity: true)
                return csvRes
            }
            return ([], min(binRes.droppedBytes, csvRes.droppedBytes))
        }
    }

    // MARK: - Binary 0xA8 Stream Extractor

    private func feedBinary(_ chunk: Data) -> (frames: [APTA8Frame], droppedBytes: Int) {
        binaryBuffer.append(contentsOf: chunk)
        var dropped = 0
        if binaryBuffer.count > maxBufferBytes {
            let excess = binaryBuffer.count - maxBufferBytes
            binaryBuffer.removeFirst(excess)
            dropped += excess
        }

        var frames: [APTA8Frame] = []
        var i = 0

        while binaryBuffer.count - i >= 9 {
            guard binaryBuffer[i] == APTBLEConstants.a8FrameMagic else {
                dropped += 1
                i += 1
                continue
            }

            let avail = binaryBuffer.count - i
            let maxCheckLen = min(64, avail)

            // Detect `24 01 [1B]` realtime header near start of frame to avoid premature short match across 20B splits
            var markerRelOffset: Int?
            var has1BLengthByte = false
            let headerScanEnd = min(i + 7, binaryBuffer.count - 1)
            if i + 1 < headerScanEnd {
                for pos in (i + 1)..<headerScanEnd {
                    if binaryBuffer[pos] == 0x24 && binaryBuffer[pos + 1] == 0x01 {
                        markerRelOffset = pos - i
                        if pos + 2 < binaryBuffer.count && binaryBuffer[pos + 2] == 0x1B {
                            has1BLengthByte = true
                        }
                        break
                    }
                }
            }

            let minValidLen: Int
            let preferredExactLen: Int?
            if let mRel = markerRelOffset {
                if has1BLengthByte {
                    // `A8 ... 24 01 1B <17..27B struct> <2B sum>` -> min 23..25B, standard 27B struct = mRel + 32
                    minValidLen = mRel + 3 + 17 + 2
                    preferredExactLen = mRel + 3 + 27 + 2
                } else {
                    minValidLen = mRel + 2 + 17 + 2
                    preferredExactLen = mRel + 2 + 27 + 2
                }
            } else {
                minValidLen = 9
                preferredExactLen = nil
            }

            if avail < minValidLen {
                break // Wait for next BLE notification chunk
            }

            var matchedLen: Int?
            // 1. Check preferred exact 27-byte realtime struct length first when available
            if let pref = preferredExactLen, pref >= minValidLen, pref <= maxCheckLen {
                let cand = Array(binaryBuffer[i..<(i + pref)])
                if APTA8Codec.parseBinaryFrame(cand) != nil {
                    matchedLen = pref
                }
            }

            // 2. Otherwise scan candidate lengths [minValidLen ... maxCheckLen]
            if matchedLen == nil {
                // If `24 01 1B` is present and we haven't yet received all `preferredExactLen` bytes (and no trailing 0xA8),
                // wait for the rest of the 27-byte struct before accepting shorter lengths.
                if let pref = preferredExactLen, has1BLengthByte, avail < pref {
                    break
                }
                for candLen in minValidLen...maxCheckLen {
                    let cand = Array(binaryBuffer[i..<(i + candLen)])
                    if APTA8Codec.parseBinaryFrame(cand) != nil {
                        matchedLen = candLen
                        break
                    }
                }
            }

            if let hitLen = matchedLen,
               let parsed = APTA8Codec.parseBinaryFrame(Array(binaryBuffer[i..<(i + hitLen)])) {
                frames.append(parsed)
                i += hitLen
                continue
            }

            // If buffer tail is still short (< 40B), wait in case this 0xA8 frame is split across BLE chunks
            if avail < 40 {
                break
            }

            // Spurious 0xA8 byte -> advance 1 byte to resync
            dropped += 1
            i += 1
        }

        if i > 0 {
            binaryBuffer.removeFirst(i)
        }
        if binaryBuffer.count < 9 {
            if let sync = binaryBuffer.firstIndex(of: APTBLEConstants.a8FrameMagic) {
                if sync > 0 {
                    dropped += sync
                    binaryBuffer.removeFirst(sync)
                }
            } else if !binaryBuffer.isEmpty {
                dropped += binaryBuffer.count
                binaryBuffer.removeAll(keepingCapacity: true)
            }
        }
        return (frames, dropped)
    }

    // MARK: - ASCII CSV Fallback Extractor

    private func feedCSV(_ chunk: Data) -> (frames: [APTA8Frame], droppedBytes: Int) {
        var dropped = 0
        for raw in chunk {
            if (raw >= 48 && raw <= 57) || (raw >= 65 && raw <= 70) || raw == 44 {
                csvBuffer.append(raw)
            } else if raw >= 97 && raw <= 102 {
                csvBuffer.append(raw - 32)
            } else if raw == 10 || raw == 13 {
                if csvBuffer.last != 10 {
                    csvBuffer.append(10)
                }
            } else {
                dropped += 1
            }
        }
        if csvBuffer.count > maxBufferBytes {
            let excess = csvBuffer.count - maxBufferBytes
            csvBuffer.removeFirst(excess)
            dropped += excess
        }

        var frames: [APTA8Frame] = []

        while let nlIdx = csvBuffer.firstIndex(of: 10) {
            let lineBytes = Array(csvBuffer[0..<nlIdx])
            csvBuffer.removeFirst(nlIdx + 1)
            if lineBytes.isEmpty { continue }
            let lineStr = String(decoding: lineBytes, as: UTF8.self)
            let (lineFrames, lineDropped) = extractFromTerminatedLine(lineStr)
            frames.append(contentsOf: lineFrames)
            dropped += lineDropped
        }

        if !csvBuffer.isEmpty {
            let tailStr = String(decoding: csvBuffer, as: UTF8.self)
            let (tailFrames, consumedPrefixLen, tailDropped) = extractClosedPrefixesFromTail(tailStr)
            if !tailFrames.isEmpty || consumedPrefixLen > 0 {
                frames.append(contentsOf: tailFrames)
                dropped += tailDropped
                if consumedPrefixLen > 0 {
                    csvBuffer.removeFirst(min(consumedPrefixLen, csvBuffer.count))
                }
            }
        }

        return (frames, dropped)
    }

    private func findAllA8HeaderOffsets(in bytes: [UInt8]) -> [Int] {
        guard bytes.count >= 3 else { return [] }
        var offsets: [Int] = []
        var i = 0
        while i <= bytes.count - 3 {
            if bytes[i] == 65 && bytes[i + 1] == 56 && bytes[i + 2] == 44 {
                offsets.append(i)
                i += 3
            } else {
                i += 1
            }
        }
        return offsets
    }

    private func extractFromTerminatedLine(_ line: String) -> (frames: [APTA8Frame], dropped: Int) {
        let bytes = Array(line.utf8)
        let headers = findAllA8HeaderOffsets(in: bytes)
        guard !headers.isEmpty else {
            return ([], bytes.count)
        }

        var frames: [APTA8Frame] = []
        var dropped = headers[0]
        var hIdx = 0

        while hIdx < headers.count {
            let start = headers[hIdx]
            let fullSlice = String(decoding: bytes[start..<bytes.count], as: UTF8.self)
            if let parsed = APTA8Codec.parseFrame(fullSlice) {
                frames.append(parsed)
                return (frames, dropped)
            }

            var matchedNextIdx: Int?
            if hIdx + 1 < headers.count {
                for nextIdx in (hIdx + 1)..<headers.count {
                    let end = headers[nextIdx]
                    let slice = String(decoding: bytes[start..<end], as: UTF8.self)
                    if let parsed = APTA8Codec.parseFrame(slice) {
                        frames.append(parsed)
                        matchedNextIdx = nextIdx
                        break
                    }
                }
            }

            if let next = matchedNextIdx {
                hIdx = next
            } else if hIdx + 1 < headers.count {
                dropped += headers[hIdx + 1] - start
                hIdx += 1
            } else {
                dropped += bytes.count - start
                break
            }
        }

        return (frames, dropped)
    }

    private func extractClosedPrefixesFromTail(_ tail: String) -> (frames: [APTA8Frame], consumed: Int, dropped: Int) {
        let bytes = Array(tail.utf8)
        let headers = findAllA8HeaderOffsets(in: bytes)
        if headers.isEmpty {
            if bytes.count >= 2 && bytes[bytes.count - 2] == 65 && bytes[bytes.count - 1] == 56 {
                let dropCount = bytes.count - 2
                return ([], dropCount, dropCount)
            }
            if bytes.last == 65 {
                let dropCount = bytes.count - 1
                return ([], dropCount, dropCount)
            }
            return ([], bytes.count, bytes.count)
        }

        var frames: [APTA8Frame] = []
        var consumed = headers[0]
        var dropped = headers[0]
        var hIdx = 0

        while hIdx + 1 < headers.count {
            let start = headers[hIdx]
            var matchedNextIdx: Int?
            for nextIdx in (hIdx + 1)..<headers.count {
                let end = headers[nextIdx]
                if end > start && bytes[end - 1] == 44 { continue }
                let slice = String(decoding: bytes[start..<end], as: UTF8.self)
                if let parsed = APTA8Codec.parseFrame(slice) {
                    frames.append(parsed)
                    matchedNextIdx = nextIdx
                    break
                }
            }
            if let next = matchedNextIdx {
                consumed = headers[next]
                hIdx = next
                continue
            }

            var recovered: (startIdx: Int, endIdx: Int, frame: APTA8Frame)?
            if hIdx + 2 < headers.count {
                outer: for candStartIdx in (hIdx + 1)..<(headers.count - 1) {
                    let candStart = headers[candStartIdx]
                    for candEndIdx in (candStartIdx + 1)..<headers.count {
                        let candEnd = headers[candEndIdx]
                        if candEnd > candStart && bytes[candEnd - 1] == 44 { continue }
                        let slice = String(decoding: bytes[candStart..<candEnd], as: UTF8.self)
                        if let parsed = APTA8Codec.parseFrame(slice) {
                            recovered = (candStartIdx, candEndIdx, parsed)
                            break outer
                        }
                    }
                }
            }
            if let rec = recovered {
                dropped += headers[rec.startIdx] - start
                frames.append(rec.frame)
                consumed = headers[rec.endIdx]
                hIdx = rec.endIdx
            } else {
                break
            }
        }

        return (frames, consumed, dropped)
    }
}

// MARK: - Unified Strictly Read-Only APT Driver

public final class APTControllerDriver: ExternalControllerDriver {
    private struct BinaryPollTier {
        let command: Data
        let intervalSec: TimeInterval
        let label: String
    }

    public let kind: ExternalControllerKind
    /// 20 ms tick cleanly divides 80 ms (A8 `24,01,1B`), 100 ms (`FD4855`/`FD4856`), and 120 ms (`FD4860`).
    public let preferredTickIntervalSec: TimeInterval = 0.02
    public let supportsWriteModeAutoFlip: Bool = true
    private static let autoA8Window: TimeInterval = 2.4
    private static let binaryTierWindow: TimeInterval = 1.8

    public var minimumWriteModeProbeSec: TimeInterval {
        guard kind == .aptAuto else { return 0 }
        return Self.autoA8Window + Double(binaryTiers.count) * Self.binaryTierWindow + 0.5
    }

    public var extraHandshakeGraceSec: TimeInterval {
        switch kind {
        case .aptAuto: return 2 * minimumWriteModeProbeSec
        case .aptA8: return 2.5
        case .aptLegacy: return 3.5
        case .aptAusi: return 4.5
        default: return 2.5
        }
    }

    public static let bleProfileStatic = ControllerBLEProfile(
        preferredServiceUUIDs: APTBLEConstants.preferredServiceUUIDs,
        fallbackServiceUUIDs: APTBLEConstants.fallbackServiceUUIDs,
        preferredNotifyUUIDs: APTBLEConstants.preferredNotifyUUIDs,
        preferredWriteUUIDs: APTBLEConstants.preferredWriteUUIDs,
        nameHintPrefixes: APTBLEConstants.knownNameKeywords,
        skipMtuRequest: false,
        usesRandomAddressPerBoot: true,
        allowAnyNotifyCharacteristicFallback: true
    )

    public var bleProfile: ControllerBLEProfile { Self.bleProfileStatic }

    private let legacyAccumulator = APTLegacyFrameAccumulator()
    private let a8Accumulator = APTA8FrameAccumulator()
    private let binaryTiers: [BinaryPollTier]
    private var autoTryingA8 = true
    private var usesA8: Bool { kind == .aptA8 || (kind == .aptAuto && autoTryingA8) }

    private var activeTierIndex: Int = 0
    private var tierStartedUptime: TimeInterval = 0
    private var tierLocked = false
    private var warmupFramesRemaining: Int = APTBLEConstants.legacyWarmupFrameCount
    private var confirmedA8Layout: APTA8Layout?
    private var confirmedA8FrameCount: Int = 0
    private var consecutiveA8LayoutMisses: Int = 0
    private var consecutiveAmbiguousA8Frames: Int = 0
    private var a8InitRetried = false
    private var lastDetectedLabel: String?

    public init(kind: ExternalControllerKind = .aptLegacy) {
        self.kind = kind
        let legacyV5 = BinaryPollTier(command: APTBLEConstants.cmdRealtimeV5, intervalSec: 0.10, label: "APT 旧版(FD4855)")
        let legacyV6 = BinaryPollTier(command: APTBLEConstants.cmdRealtimeV6, intervalSec: 0.12, label: "APT 旧版(FD4860)")
        let ausi = BinaryPollTier(command: APTBLEConstants.cmdRealtimeAusi, intervalSec: 0.10, label: "APT AUSI(FD4856)")
        switch kind {
        case .aptAuto:
            self.binaryTiers = [legacyV5, legacyV6, ausi]
        case .aptAusi:
            self.binaryTiers = [ausi, legacyV5, legacyV6]
        default:
            self.binaryTiers = [legacyV5, legacyV6]
        }
    }

    public func reset() {
        autoTryingA8 = true
        legacyAccumulator.reset()
        a8Accumulator.reset()
        activeTierIndex = 0
        tierStartedUptime = 0
        tierLocked = false
        warmupFramesRemaining = APTBLEConstants.legacyWarmupFrameCount
        confirmedA8Layout = nil
        confirmedA8FrameCount = 0
        consecutiveA8LayoutMisses = 0
        consecutiveAmbiguousA8Frames = 0
        a8InitRetried = false
        lastDetectedLabel = nil
    }

    public func onWriteModeFlipped(uptime: TimeInterval) {
        if kind == .aptAuto { reset() }
        tierStartedUptime = uptime
        a8InitRetried = false
    }

    // MARK: - Word-Boundary Brand & Variant Inference

    private static func alphanumericTokens(_ upper: String) -> [String] {
        var tokens: [String] = []
        var cur = ""
        for scalar in upper.unicodeScalars {
            let isAlnum = (scalar.value >= 48 && scalar.value <= 57) || (scalar.value >= 65 && scalar.value <= 90)
            if isAlnum {
                cur.unicodeScalars.append(scalar)
            } else if !cur.isEmpty {
                tokens.append(cur)
                cur.removeAll(keepingCapacity: true)
            }
        }
        if !cur.isEmpty { tokens.append(cur) }
        return tokens
    }

    /// True if the BLE device name clearly belongs to an APT / Anpei motor controller (with strict brand boundary).
    public static func looksLikeAPTBrand(deviceName: String) -> Bool {
        let upper = deviceName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !upper.isEmpty else { return false }
        if APTBLEConstants.excludedNameKeywords.contains(where: { upper.contains($0) }) {
            return false
        }
        if upper.contains("ANPEI") || upper.contains("安沛") || upper.contains("NEOPOLO") {
            return true
        }
        let tokens = alphanumericTokens(upper)
        if let first = tokens.first, first == "AP" || first == "APL" || first == "AS" {
            return true
        }
        for tok in tokens {
            if tok == "APT" { return true }
            if tok.hasPrefix("APT") && !tok.hasPrefix("APTER") && !tok.hasPrefix("APTOR") {
                return true
            }
        }
        return false
    }

    public static func explicitVariant(forDeviceName deviceName: String) -> ExternalControllerKind? {
        guard looksLikeAPTBrand(deviceName: deviceName) else { return nil }
        let upper = deviceName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if upper.contains("NEOPOLO") {
            return .aptA8
        }
        let tokens = alphanumericTokens(upper)
        if tokens.contains("AUSI") || tokens.contains("APTAUSI") {
            return .aptAusi
        }
        if tokens.contains("A8") || tokens.contains("APTA8") || tokens.contains("NEW") || upper.contains("新版") {
            return .aptA8
        }
        return nil
    }

    public static func hasExplicitVariantHint(deviceName: String) -> Bool {
        explicitVariant(forDeviceName: deviceName) != nil
    }

    public func matchesDiscoveredDevice(_ device: BLEDiscoveredDevice) -> Bool {
        if device.isNinebotCandidate {
            return false
        }
        guard Self.looksLikeAPTBrand(deviceName: device.name) else {
            return false
        }
        let explicit = Self.explicitVariant(forDeviceName: device.name)
        switch kind {
        case .aptAuto:
            return true
        case .aptAusi:
            return explicit == .aptAusi
        case .aptA8:
            return explicit == .aptA8
        case .aptLegacy:
            return explicit == nil
        default:
            return false
        }
    }

    public static func computeSpeed(rawRpm: Int, config: ExternalControllerConfig) -> (motorRpm: Double, speedKmh: Double) {
        let motorRpm = Double(abs(rawRpm))
        let wheelRpm = motorRpm / max(0.2, config.gearRatio)
        let speedKmh = (wheelRpm * config.wheelCircumferenceMeters * 60.0 / 1000.0) * config.speedCalibrationFactor
        return (motorRpm, max(0.0, speedKmh))
    }

    public func recomputeDerivedMetrics(
        into telemetry: inout ExternalControllerTelemetry,
        config: ExternalControllerConfig
    ) {
        if let raw = telemetry.rawRpm {
            let (rpm, kmh) = Self.computeSpeed(rawRpm: raw, config: config)
            telemetry.motorRpm = rpm
            telemetry.speedKmh = kmh
        }
        if let v = telemetry.packVoltageVolts, let a = telemetry.lineCurrentAmps {
            let watts = v * a
            telemetry.powerWatts = watts
            if watts > telemetry.peakPowerWatts { telemetry.peakPowerWatts = watts }
            if watts < telemetry.peakRegenWatts { telemetry.peakRegenWatts = watts }
        }
    }

    public func initialReadOnlyFrames(config: ExternalControllerConfig) -> [ControllerOutboundFrame] {
        if usesA8 {
            return [
                ControllerOutboundFrame(data: APTBLEConstants.a8InitPacket, delayAfterMs: 120),
                ControllerOutboundFrame(data: APTBLEConstants.a8RealtimePacket, delayAfterMs: 0)
            ]
        }
        return [ControllerOutboundFrame(data: binaryTiers[activeTierIndex].command, delayAfterMs: 0)]
    }

    public func makeReadOnlyKeepaliveIfNeeded(
        uptime: TimeInterval,
        connectedAtUptime: TimeInterval,
        lastValidFrameUptime: TimeInterval?,
        lastKeepaliveUptime: TimeInterval?
    ) -> Data? {
        if usesA8 {
            if let lastTx = lastKeepaliveUptime, (uptime - lastTx) < (APTBLEConstants.a8PollIntervalSec - 0.005) {
                return nil
            }
            return APTBLEConstants.a8RealtimePacket
        }
        let tier = binaryTiers[activeTierIndex]
        if let lastTx = lastKeepaliveUptime, (uptime - lastTx) < (tier.intervalSec - 0.015) {
            return nil
        }
        return tier.command
    }

    public func nextReadOnlyFrames(
        uptime: TimeInterval,
        connectedAtUptime: TimeInterval,
        lastValidFrameUptime: TimeInterval?,
        lastWriteUptime: TimeInterval?,
        currentTelemetry: ExternalControllerTelemetry,
        config: ExternalControllerConfig
    ) -> ControllerTickPlan {
        if tierStartedUptime == 0 {
            tierStartedUptime = connectedAtUptime > 0 ? connectedAtUptime : uptime
        }
        let elapsed = uptime - tierStartedUptime
        if usesA8 {
            if kind == .aptAuto && !tierLocked && lastValidFrameUptime == nil && elapsed >= Self.autoA8Window {
                autoTryingA8 = false
                tierStartedUptime = uptime
                return ControllerTickPlan(
                    frames: initialReadOnlyFrames(config: config),
                    diagnosticMessage: "APT 新版(A8)暂未收到车速，切换尝试旧版/AUSI 二进制协议…"
                )
            }
            if lastValidFrameUptime == nil,
               !a8InitRetried,
               connectedAtUptime > 0,
               !tierLocked,
               elapsed >= 1.4 {
                a8InitRetried = true
                return ControllerTickPlan(
                    frames: [
                        ControllerOutboundFrame(data: APTBLEConstants.a8InitPacket, delayAfterMs: 120),
                        ControllerOutboundFrame(data: APTBLEConstants.a8RealtimePacket, delayAfterMs: 0)
                    ],
                    diagnosticMessage: "APT 新版暂未收到应答，重发 A8 初始化与实时轮询指令…"
                )
            }
            // Active 80 ms realtime polling (`A8 02 01 24 01 1B 8C 95`) after 120 ms initial handshake window
            if connectedAtUptime > 0 && (uptime - connectedAtUptime) < 0.115 {
                return .none
            }
            if let lastTx = lastWriteUptime, (uptime - lastTx) < (APTBLEConstants.a8PollIntervalSec - 0.005) {
                return .none
            }
            return ControllerTickPlan(frames: [ControllerOutboundFrame(data: APTBLEConstants.a8RealtimePacket, delayAfterMs: 0)])
        }

        if !tierLocked && lastValidFrameUptime == nil && binaryTiers.count > 1 {
            if elapsed >= Self.binaryTierWindow {
                activeTierIndex = (activeTierIndex + 1) % binaryTiers.count
                tierStartedUptime = uptime
                if kind == .aptAuto {
                    legacyAccumulator.reset()
                    warmupFramesRemaining = APTBLEConstants.legacyWarmupFrameCount
                }
                let nextTier = binaryTiers[activeTierIndex]
                return ControllerTickPlan(
                    frames: [ControllerOutboundFrame(data: nextTier.command, delayAfterMs: 0)],
                    diagnosticMessage: "APT 1.8s 无有效实时帧，自动切换查询档位：\(nextTier.label)"
                )
            }
        }

        let tier = binaryTiers[activeTierIndex]
        if let lastTx = lastWriteUptime, (uptime - lastTx) < (tier.intervalSec - 0.005) {
            return .none
        }
        return ControllerTickPlan(frames: [ControllerOutboundFrame(data: tier.command, delayAfterMs: 0)])
    }

    public func ingestNotification(
        _ chunk: Data,
        into telemetry: inout ExternalControllerTelemetry,
        config: ExternalControllerConfig,
        now: Date,
        uptime: TimeInterval
    ) -> ControllerDecodeResult {
        if usesA8 || (kind == .aptAuto && !tierLocked) {
            let result = ingestA8(chunk, into: &telemetry, config: config, now: now, uptime: uptime)
            if result.speedUpdated {
                autoTryingA8 = true
                tierLocked = true
            }
            if usesA8 { return result }
        }
        return ingestLegacyBinary(chunk, into: &telemetry, config: config, now: now, uptime: uptime)
    }

    // MARK: - New APT (A8 Binary + CSV) Decode Path

    private func ingestA8(
        _ chunk: Data,
        into telemetry: inout ExternalControllerTelemetry,
        config: ExternalControllerConfig,
        now: Date,
        uptime: TimeInterval
    ) -> ControllerDecodeResult {
        let (frames, dropped) = a8Accumulator.feed(chunk)
        guard !frames.isEmpty else {
            return ControllerDecodeResult(validFrames: 0, droppedBytes: dropped)
        }

        let label = "APT 新版(A8)"
        var validCount = 0
        var speedUpdated = false
        var telUpdated = false

        for frame in frames {
            validCount += 1
            guard frame.isRealtime else { continue }

            let resolvedSample: APTA8RealtimeSample?
            if let locked = confirmedA8Layout {
                if let direct = APTA8Codec.parseRealtimePayload(frame.payload, confirmedLayout: locked) {
                    consecutiveA8LayoutMisses = 0
                    confirmedA8FrameCount += 1
                    resolvedSample = direct
                } else if let recovered = APTA8Codec.parseRealtimePayload(frame.payload, confirmedLayout: nil) {
                    consecutiveA8LayoutMisses += 1
                    if consecutiveA8LayoutMisses >= 2 || confirmedA8FrameCount <= 1 {
                        confirmedA8Layout = APTA8Layout(offset: recovered.offset, isLittleEndian: recovered.isLittleEndian)
                        confirmedA8FrameCount = 1
                        consecutiveA8LayoutMisses = 0
                        resolvedSample = recovered
                    } else {
                        resolvedSample = nil
                    }
                } else {
                    consecutiveA8LayoutMisses += 1
                    if consecutiveA8LayoutMisses >= 3 {
                        confirmedA8Layout = nil
                        confirmedA8FrameCount = 0
                        consecutiveA8LayoutMisses = 0
                    }
                    resolvedSample = nil
                }
            } else if let discovered = APTA8Codec.parseRealtimePayload(frame.payload, confirmedLayout: nil) {
                confirmedA8Layout = APTA8Layout(offset: discovered.offset, isLittleEndian: discovered.isLittleEndian)
                confirmedA8FrameCount = 1
                consecutiveA8LayoutMisses = 0
                consecutiveAmbiguousA8Frames = 0
                resolvedSample = discovered
            } else {
                consecutiveAmbiguousA8Frames += 1
                if consecutiveAmbiguousA8Frames >= 3,
                   let fallbackBE = APTA8Codec.parseRealtimePayload(
                       frame.payload,
                       confirmedLayout: nil,
                       allowDefaultBigEndianOnTie: true
                   ) {
                    confirmedA8Layout = APTA8Layout(offset: fallbackBE.offset, isLittleEndian: fallbackBE.isLittleEndian)
                    confirmedA8FrameCount = 1
                    consecutiveA8LayoutMisses = 0
                    consecutiveAmbiguousA8Frames = 0
                    resolvedSample = fallbackBE
                } else {
                    resolvedSample = nil
                }
            }
            guard let sample = resolvedSample else { continue }

            telemetry.detectedProtocolLabel = label
            telemetry.packVoltageVolts = sample.voltageVolts
            telemetry.lineCurrentAmps = sample.busCurrentAmps
            let watts = sample.voltageVolts * sample.busCurrentAmps
            telemetry.powerWatts = watts
            if watts > telemetry.peakPowerWatts { telemetry.peakPowerWatts = watts }
            if watts < telemetry.peakRegenWatts { telemetry.peakRegenWatts = watts }

            telemetry.rawRpm = sample.rawRpm
            let (rpm, kmh) = Self.computeSpeed(rawRpm: sample.rawRpm, config: config)
            telemetry.motorRpm = rpm
            telemetry.speedKmh = kmh
            telemetry.lastSpeedUpdatedAt = now
            telemetry.lastSpeedUpdatedUptime = uptime

            telemetry.controllerTempC = sample.mosfetTempC
            telemetry.motorTempC = sample.motorTempC
            telemetry.phaseACurrentAmps = sample.phaseCurrentAmps
            if let g = sample.gear {
                telemetry.gear = g
            }
            telemetry.brakeActive = sample.brakeActive
            telemetry.faultFlags = sample.faultBits & 0x07FF
            telemetry.lastUpdatedAt = now

            speedUpdated = true
            telUpdated = true
        }

        var diagMsg: String?
        if telUpdated && lastDetectedLabel != label {
            lastDetectedLabel = label
            diagMsg = "APT 协议识别为：\(label)"
        }

        return ControllerDecodeResult(
            validFrames: validCount,
            droppedBytes: dropped,
            speedUpdated: speedUpdated,
            telemetryUpdated: telUpdated,
            autoParamsUpdated: false,
            protocolLabel: telUpdated ? label : nil,
            diagnosticMessage: diagMsg
        )
    }

    // MARK: - Legacy / AUSI APT 32-Byte Binary Decode Path

    private func ingestLegacyBinary(
        _ chunk: Data,
        into telemetry: inout ExternalControllerTelemetry,
        config: ExternalControllerConfig,
        now: Date,
        uptime: TimeInterval
    ) -> ControllerDecodeResult {
        let (frames, dropped) = legacyAccumulator.feed(chunk)
        guard !frames.isEmpty else {
            return ControllerDecodeResult(validFrames: 0, droppedBytes: dropped)
        }

        let tierLabel = binaryTiers[activeTierIndex].label
        var validCount = 0
        var speedUpdated = false
        var telUpdated = false

        for f in frames {
            validCount += 1
            if warmupFramesRemaining > 0 {
                warmupFramesRemaining -= 1
                continue
            }

            tierLocked = true
            telemetry.detectedProtocolLabel = tierLabel
            let volts = Double(APTLegacyCodec.u16LE(f, 2)) * 0.01
            let amps = Double(APTLegacyCodec.sm16LE(f, 4)) * 0.1
            let rawRpm = APTLegacyCodec.sm16LE(f, 6)
            let mosTemp = Int(f[8]) - 10
            let motorTemp = Int(f[12]) * 2
            let brakeActive = ((f[9] & 0x08) != 0) || ((f[17] & 0x06) != 0)
            let nowError = APTLegacyCodec.u16LE(f, 19)
            let iqAct = APTLegacyCodec.sm16LE(f, 21)
            let gear = Int(f[30]) - 2

            telemetry.packVoltageVolts = volts
            telemetry.lineCurrentAmps = amps
            let watts = volts * amps
            telemetry.powerWatts = watts
            if watts > telemetry.peakPowerWatts { telemetry.peakPowerWatts = watts }
            if watts < telemetry.peakRegenWatts { telemetry.peakRegenWatts = watts }

            telemetry.rawRpm = rawRpm
            let (rpm, kmh) = Self.computeSpeed(rawRpm: rawRpm, config: config)
            telemetry.motorRpm = rpm
            telemetry.speedKmh = kmh
            telemetry.lastSpeedUpdatedAt = now
            telemetry.lastSpeedUpdatedUptime = uptime

            telemetry.controllerTempC = mosTemp
            telemetry.motorTempC = motorTemp
            telemetry.brakeActive = brakeActive
            telemetry.faultFlags = nowError
            telemetry.phaseACurrentAmps = Double(abs(iqAct))
            telemetry.gear = gear
            telemetry.lastUpdatedAt = now

            speedUpdated = true
            telUpdated = true
        }

        var diagMsg: String?
        if telUpdated && lastDetectedLabel != tierLabel {
            lastDetectedLabel = tierLabel
            diagMsg = "APT 协议已锁定：\(tierLabel)"
        }

        return ControllerDecodeResult(
            validFrames: validCount,
            droppedBytes: dropped,
            speedUpdated: speedUpdated,
            telemetryUpdated: telUpdated,
            autoParamsUpdated: false,
            protocolLabel: telUpdated ? tierLabel : nil,
            diagnosticMessage: diagMsg
        )
    }
}

/// Offline mock APT frame builders (Legacy 32B binary + New A8 Binary & CSV) for unit tests.
public enum MockAPTFrameBuilder {
    public static func buildLegacyRealtimeFrame(
        head: UInt8 = 0xDF,
        voltageVolts: Double,
        busCurrentAmps: Double,
        rpm: Int,
        mosTempC: Int,
        motorTempC: Int,
        brakeInControl: Bool = false,
        brakeInIO: Bool = false,
        nowError: UInt16 = 0,
        iqAct: Int = 0,
        gear: Int = 2
    ) -> Data {
        var f = [UInt8](repeating: 0, count: 32)
        f[0] = head
        let vRaw = UInt16(max(0, min(65535, Int((voltageVolts * 100.0).rounded()))))
        f[2] = UInt8(vRaw & 0xFF); f[3] = UInt8((vRaw >> 8) & 0xFF)
        let aRaw = encodeSM16(Int((busCurrentAmps * 10.0).rounded()))
        f[4] = UInt8(aRaw & 0xFF); f[5] = UInt8((aRaw >> 8) & 0xFF)
        let rRaw = encodeSM16(rpm)
        f[6] = UInt8(rRaw & 0xFF); f[7] = UInt8((rRaw >> 8) & 0xFF)
        f[8] = UInt8(max(0, min(255, mosTempC + 10)))
        if brakeInControl { f[9] |= 0x08 }
        f[12] = UInt8(max(0, min(255, motorTempC / 2)))
        if brakeInIO { f[17] |= 0x04 }
        f[19] = UInt8(nowError & 0xFF); f[20] = UInt8((nowError >> 8) & 0xFF)
        let iqRaw = encodeSM16(iqAct)
        f[21] = UInt8(iqRaw & 0xFF); f[22] = UInt8((iqRaw >> 8) & 0xFF)
        f[30] = UInt8(max(0, min(10, gear + 2)))
        return Data(f)
    }

    public static func buildA8RealtimePayloadBytes(
        prefixBytes: [UInt8] = [0x01, 0x02, 0x24, 0x01, 0x1B],
        littleEndian: Bool = false,
        voltageVolts: Double,
        busCurrentAmps: Double,
        rpm: Int,
        mosTempC: Int,
        motorTempC: Int,
        phasePeakAmps: Double,
        throttleVolts: Double = 1.25,
        gear: UInt8 = 2,
        statusBits: UInt16 = 0,
        faultBits: UInt16 = 0,
        portBits: UInt16 = 0,
        iqRefRaw: Int16 = 0,
        iqActRaw: Int16 = 0,
        idRefRaw: Int16 = 0,
        idActRaw: Int16 = 0
    ) -> [UInt8] {
        var payload = prefixBytes
        func put16(_ v: UInt16) {
            if littleEndian {
                payload.append(UInt8(v & 0xFF))
                payload.append(UInt8((v >> 8) & 0xFF))
            } else {
                payload.append(UInt8((v >> 8) & 0xFF))
                payload.append(UInt8(v & 0xFF))
            }
        }
        put16(UInt16(max(0, min(65535, Int((voltageVolts * 10.0).rounded())))))
        put16(UInt16(bitPattern: Int16(max(-32768, min(32767, Int((busCurrentAmps * 10.0).rounded()))))))
        put16(UInt16(bitPattern: Int16(max(-32768, min(32767, rpm)))))
        payload.append(UInt8(max(0, min(255, mosTempC + 55))))
        payload.append(UInt8(max(0, min(255, motorTempC + 55))))
        put16(UInt16(max(0, min(65535, Int((phasePeakAmps * 10.0).rounded())))))
        put16(UInt16(max(0, min(65535, Int((throttleVolts * 100.0).rounded())))))
        payload.append(gear & 0x0F)
        put16(statusBits)
        put16(faultBits)
        put16(portBits)
        put16(UInt16(bitPattern: iqRefRaw))
        put16(UInt16(bitPattern: iqActRaw))
        put16(UInt16(bitPattern: idRefRaw))
        put16(UInt16(bitPattern: idActRaw))
        return payload
    }

    /// Builds a real-hardware binary `0xA8` realtime frame signed with `SUM_R` / `SUM_T`.
    public static func buildA8BinaryRealtimeFrame(
        prefixBytes: [UInt8] = [0x01, 0x02, 0x24, 0x01, 0x1B],
        littleEndian: Bool = false,
        voltageVolts: Double,
        busCurrentAmps: Double,
        rpm: Int,
        mosTempC: Int,
        motorTempC: Int,
        phasePeakAmps: Double,
        throttleVolts: Double = 1.25,
        gear: UInt8 = 2,
        statusBits: UInt16 = 0,
        faultBits: UInt16 = 0,
        portBits: UInt16 = 0,
        iqRefRaw: Int16 = 0,
        iqActRaw: Int16 = 0,
        idRefRaw: Int16 = 0,
        idActRaw: Int16 = 0
    ) -> Data {
        let payload = buildA8RealtimePayloadBytes(
            prefixBytes: prefixBytes,
            littleEndian: littleEndian,
            voltageVolts: voltageVolts,
            busCurrentAmps: busCurrentAmps,
            rpm: rpm,
            mosTempC: mosTempC,
            motorTempC: motorTempC,
            phasePeakAmps: phasePeakAmps,
            throttleVolts: throttleVolts,
            gear: gear,
            statusBits: statusBits,
            faultBits: faultBits,
            portBits: portBits,
            iqRefRaw: iqRefRaw,
            iqActRaw: iqActRaw,
            idRefRaw: idRefRaw,
            idActRaw: idActRaw
        )
        return APTA8Codec.buildBinaryFrame(payload: payload)
    }

    public static func buildA8RealtimeFrame(
        prefixBytes: [UInt8] = [0x24, 0x01],
        littleEndian: Bool = false,
        voltageVolts: Double,
        busCurrentAmps: Double,
        rpm: Int,
        mosTempC: Int,
        motorTempC: Int,
        phasePeakAmps: Double,
        throttleVolts: Double = 1.25,
        gear: UInt8 = 2,
        statusBits: UInt16 = 0,
        faultBits: UInt16 = 0,
        portBits: UInt16 = 0,
        iqRefRaw: Int16 = 0,
        iqActRaw: Int16 = 0,
        idRefRaw: Int16 = 0,
        idActRaw: Int16 = 0,
        appendNewline: Bool = true
    ) -> Data {
        let payload = buildA8RealtimePayloadBytes(
            prefixBytes: prefixBytes,
            littleEndian: littleEndian,
            voltageVolts: voltageVolts,
            busCurrentAmps: busCurrentAmps,
            rpm: rpm,
            mosTempC: mosTempC,
            motorTempC: motorTempC,
            phasePeakAmps: phasePeakAmps,
            throttleVolts: throttleVolts,
            gear: gear,
            statusBits: statusBits,
            faultBits: faultBits,
            portBits: portBits,
            iqRefRaw: iqRefRaw,
            iqActRaw: iqActRaw,
            idRefRaw: idRefRaw,
            idActRaw: idActRaw
        )
        let tokens = payload.map { String(format: "%02X", $0) }
        let line = APTA8Codec.buildFrame(fields: tokens) + (appendNewline ? "\r\n" : "")
        return Data(line.utf8)
    }

    private static func encodeSM16(_ value: Int) -> UInt16 {
        let mag = UInt16(min(0x7FFF, abs(value)))
        return value < 0 ? (0x8000 | mag) : mag
    }
}
