// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Parsed Ninebot / Segway BLE manufacturer advertisement packet.
///
/// Supports all three on-air manufacturer headers observed on Ninebot two-wheelers and scooters:
/// - `0x4E42` ("NB", Bluetooth SIG LE company ID `0x424E`)
/// - `0x4E43` ("NC", Bluetooth SIG LE company ID `0x434E`)
/// - `0x1F0F` (TLV format, Bluetooth SIG LE company ID `0x0F1F`)
///
/// Both advertised protocol versions `v2` and `v3` expose the local `0x5B -> 0x5C -> 0x5D`
/// handshake over Nordic UART Service (`6E400001-...`), with physical owner confirmation
/// required on the scooter's P button during `0x5C`.
public struct NinebotBLEAdvertisement: Equatable, Sendable {
    public struct TLV: Equatable, Sendable {
        public let type: UInt8
        public let value: Data

        public init(type: UInt8, value: Data) {
            self.type = type
            self.value = value
        }
    }

    /// Raw two-byte manufacturer prefix in on-air byte order (`0x4E42`, `0x4E43`, or `0x1F0F`).
    public let manufacturerIDOnAir: UInt16
    /// Advertised Ninebot BLE protocol version (`2` or `3` support local pairing/authentication).
    public let protocolVersion: UInt8
    /// Optional 16-bit vehicle model code extracted from the manufacturer payload.
    public let modelCode: UInt16?
    /// Last TLV identity payload (types 1/2/3 in `0x1F0F` advertisements), used to bound `0x5B` SN slicing.
    public let advertisedSNBytes: Data?
    public let rawTLVs: [TLV]
    public let isPowerConnected: Bool

    public var advertisedSNLength: Int? {
        advertisedSNBytes?.count
    }

    /// True when the advertised protocol version supports the local V2 pairing & authentication handshake.
    public var supportsLocalPairing: Bool {
        Self.supportsLocalPairing(version: protocolVersion)
    }

    public static func supportsLocalPairing(version: UInt8) -> Bool {
        version == 2 || version == 3
    }

    public static func isKnownOnAirManufacturerID(_ id: UInt16) -> Bool {
        id == 0x4E42 || id == 0x4E43 || id == 0x1F0F
    }

    public static func isKnownLittleEndianCompanyID(_ id: UInt16) -> Bool {
        id == 0x424E || id == 0x434E || id == 0x0F1F
    }

    public init(
        manufacturerIDOnAir: UInt16,
        protocolVersion: UInt8,
        modelCode: UInt16? = nil,
        advertisedSNBytes: Data? = nil,
        rawTLVs: [TLV] = [],
        isPowerConnected: Bool = false
    ) {
        self.manufacturerIDOnAir = manufacturerIDOnAir
        self.protocolVersion = protocolVersion
        self.modelCode = modelCode
        self.advertisedSNBytes = advertisedSNBytes
        self.rawTLVs = rawTLVs
        self.isPowerConnected = isPowerConnected
    }

    /// Parses CoreBluetooth's `CBAdvertisementDataManufacturerDataKey` value,
    /// which begins with the 2 manufacturer bytes in raw on-air order.
    public static func parse(rawManufacturerData: Data) -> NinebotBLEAdvertisement? {
        let raw = [UInt8](rawManufacturerData)
        guard raw.count >= 4 else { return nil }
        let onAirID = (UInt16(raw[0]) << 8) | UInt16(raw[1])
        guard isKnownOnAirManufacturerID(onAirID) else { return nil }
        let payloadWithChecksum = Array(raw[2..<raw.count])
        return parseBody(onAirID: onAirID, payloadWithChecksum: payloadWithChecksum)
    }

    /// Parses Android / Bluetooth SIG little-endian company ID (`0x424E`, `0x434E`, `0x0F1F`)
    /// paired with the manufacturer payload bytes (excluding the 2-byte company ID prefix).
    public static func parse(companyIDLittleEndian: UInt16, payloadWithChecksum: Data) -> NinebotBLEAdvertisement? {
        let onAirID: UInt16
        switch companyIDLittleEndian {
        case 0x424E: onAirID = 0x4E42
        case 0x434E: onAirID = 0x4E43
        case 0x0F1F: onAirID = 0x1F0F
        default: return nil
        }
        return parseBody(onAirID: onAirID, payloadWithChecksum: [UInt8](payloadWithChecksum))
    }

    private static func parseBody(onAirID: UInt16, payloadWithChecksum: [UInt8]) -> NinebotBLEAdvertisement? {
        guard payloadWithChecksum.count >= 2 else { return nil }
        let payloadEnd = payloadWithChecksum.count - 1
        var sum: UInt8 = 0
        for i in 0..<payloadEnd {
            sum &+= payloadWithChecksum[i]
        }
        guard (~sum) == payloadWithChecksum[payloadEnd] else { return nil }

        let payload = Array(payloadWithChecksum[0..<payloadEnd])
        var version: UInt8 = 0
        var model: UInt16?
        var serialBytes: Data?
        var tlvs: [TLV] = []
        var powerConnected = false

        switch onAirID {
        case 0x4E42:
            guard payload.count >= 2 else { return nil }
            let kind = payload[0]
            version = payload[1]
            if (1...15).contains(kind) {
                guard payload.count >= 4 else { return nil }
                model = (UInt16(kind) << 8) | UInt16(payload[3])
            } else {
                model = UInt16(kind)
            }
            if kind == 51, payload.count >= 3 {
                powerConnected = (payload[2] & 0x04) != 0
            }

        case 0x4E43:
            guard payload.count >= 3 else { return nil }
            model = (UInt16(payload[0]) << 8) | UInt16(payload[1])
            version = payload[2]

        case 0x1F0F:
            guard !payload.isEmpty else { return nil }
            version = payload[0] & 0x0F
            var pos = 1
            while pos < payload.count {
                let marker = payload[pos]
                pos += 1
                let tlvType = marker >> 5
                let tlvLen = Int(marker & 0x1F)
                guard pos + tlvLen <= payload.count else { return nil }
                let value = Array(payload[pos..<(pos + tlvLen)])
                pos += tlvLen
                tlvs.append(TLV(type: tlvType, value: Data(value)))
                switch tlvType {
                case 0:
                    guard tlvLen == 2 else { return nil }
                    model = (UInt16(value[0]) << 8) | UInt16(value[1])
                case 1, 2, 3:
                    guard tlvLen > 0 else { return nil }
                    // Keep the last identity TLV to mirror the scooter firmware's SN length convention.
                    serialBytes = Data(value)
                default:
                    break
                }
            }

        default:
            return nil
        }

        return NinebotBLEAdvertisement(
            manufacturerIDOnAir: onAirID,
            protocolVersion: version,
            modelCode: model,
            advertisedSNBytes: serialBytes,
            rawTLVs: tlvs,
            isPowerConnected: powerConnected
        )
    }
}

/// Accumulates split BLE Advertisement + Scan Response packets for one peripheral during a scan round.
/// CoreBluetooth and Android BLE frequently deliver local name and manufacturer data in separate callbacks.
public struct NinebotDiscoveryEvidence: Equatable, Sendable {
    public private(set) var advertisement: NinebotBLEAdvertisement?
    public private(set) var localName: String = ""
    public private(set) var advertisesNUS: Bool = false
    public private(set) var isConnectable: Bool = false

    public init() {}

    public mutating func merge(
        localName: String?,
        advertisesNUS: Bool,
        advertisement: NinebotBLEAdvertisement?,
        isConnectable: Bool?
    ) {
        if let localName {
            let trimmed = localName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                self.localName = trimmed
            }
        }
        if advertisesNUS {
            self.advertisesNUS = true
        }
        if isConnectable == true {
            self.isConnectable = true
        }
        if let verified = advertisement {
            if isConnectable == nil {
                self.isConnectable = true
            }
            // Never let a later packet downgrade a known-unsupported protocol into a supported one.
            if self.advertisement == nil
                || self.advertisement?.supportsLocalPairing == true
                || !verified.supportsLocalPairing {
                self.advertisement = verified
            }
        }
    }
}
