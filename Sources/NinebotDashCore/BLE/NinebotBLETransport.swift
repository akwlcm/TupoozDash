// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).
// Modified 2026-12-04 by chang797 for upstream review.

import Foundation

/// Standard Nordic UART Service (NUS) UUIDs used by Ninebot BLE modules.
public enum NinebotNUSConstants {
    public static let serviceUUID = "6E400001-B5A3-F393-E0A9-E50E24DCCA9E"
    public static let writeCharacteristicUUID = "6E400002-B5A3-F393-E0A9-E50E24DCCA9E"
    public static let notifyCharacteristicUUID = "6E400003-B5A3-F393-E0A9-E50E24DCCA9E"
}

public enum BLEAdapterState: String, Sendable, Equatable {
    case unknown
    case poweredOn
    case poweredOff
    case unauthorized
    case unsupported
}

public struct BLEDiscoveredDevice: Identifiable, Sendable, Equatable {
    public enum NameSource: Int, Sendable {
        case placeholder, cached, advertised
    }

    public let id: String
    public let name: String
    public let rssi: Int
    public let advertisesNUS: Bool
    public let advertisedServiceUUIDs: [String]
    public let manufacturerIDs: [UInt16]
    public let manufacturerDataHex: String?
    public let ninebotAdvertisement: NinebotBLEAdvertisement?
    public let isConnectable: Bool
    public let nameSource: NameSource

    public init(
        id: String,
        name: String,
        rssi: Int,
        advertisesNUS: Bool,
        advertisedServiceUUIDs: [String] = [],
        manufacturerIDs: [UInt16] = [],
        manufacturerDataHex: String? = nil,
        ninebotAdvertisement: NinebotBLEAdvertisement? = nil,
        isConnectable: Bool = true,
        nameSource: NameSource = .advertised
    ) {
        self.id = id
        self.name = name
        self.rssi = rssi
        self.advertisesNUS = advertisesNUS
        self.advertisedServiceUUIDs = advertisedServiceUUIDs
        self.manufacturerIDs = manufacturerIDs
        let trimmedMfg = manufacturerDataHex?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        self.manufacturerDataHex = (trimmedMfg?.isEmpty == false) ? trimmedMfg : nil
        self.ninebotAdvertisement = ninebotAdvertisement
        self.isConnectable = isConnectable
        self.nameSource = nameSource
    }

    private static let nonNinebot14CharPrefixes: [String] = [
        "BLUETOOTH",
        "JKBMS", "JIKONG",
        "JBDBMS", "JIABAIDA", "XIAOXIANG",
        "ANTBMS", "ANTBLE",
        "DALY", "100BALANCE",
        "TIANPWR",
        "YYBMS", "YANYANG", "YYBCU", "HELTEC",
        "FARDRIVER", "LINGBO", "LBMC",
        "APTA8", "APTAUSI", "APTNEO",
        "AUSI", "SUNIU",
        "VITMC", "BLEVIT", "YANXIN"
    ]

    private static func isKnownNonNinebot14CharName(_ upper14: String) -> Bool {
        if XiaohaAdvertisementParser.parse(name: upper14, deviceID: "", rssi: 0) != nil {
            return true
        }
        if LanbaoBMSDriver.looksLikeLanbaoDeviceName(upper14) {
            return true
        }
        if LuxingBMSDriver.looksLikeLuxingDeviceName(upper14) {
            return true
        }
        return nonNinebot14CharPrefixes.contains { upper14.hasPrefix($0) }
    }

    private var hasNonNinebotAccessoryAdvertisementEvidence: Bool {
        if advertisedServiceUUIDs.contains(where: { raw in
            BMSDriverRegistry.allCandidateServiceUUIDs.contains { BMSChecksum.uuidMatches(raw, expected: $0) }
                || ExternalControllerRegistry.allCandidateServiceUUIDs.contains { BMSChecksum.uuidMatches(raw, expected: $0) }
        }) {
            return true
        }
        if YanxinBLEConstants.hasManufacturerSignature(manufacturerDataHex) {
            return true
        }
        return manufacturerIDs.contains { AutoDetectBMSDriver.bleProfileStatic.manufacturerIDs.contains($0) }
    }

    /// Heuristic check for Ninebot 14-char uppercase alphanumeric SN broadcast names
    /// (e.g. `N4GSD2501A1234`, `01GX1234567890`).
    ///
    /// Real Ninebot vehicle SNs are strictly uppercase ASCII letters + digits (containing both),
    /// excluding mixed-case accessory names such as `BlueBabeQC6977` / `FarDriver12345` as well
    /// as known 14-char uppercase BMS/controller/Xiaoha broadcast prefixes.
    public var looksLikeNinebotSN: Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count == 14 else { return false }
        var hasUpperLetter = false
        var hasDigit = false
        for scalar in trimmed.unicodeScalars {
            let v = scalar.value
            if v >= 65 && v <= 90 { // 'A'...'Z'
                hasUpperLetter = true
            } else if v >= 48 && v <= 57 { // '0'...'9'
                hasDigit = true
            } else {
                return false
            }
        }
        guard hasUpperLetter && hasDigit else { return false }
        return !Self.isKnownNonNinebot14CharName(trimmed)
    }

    /// True if this scan entry has verified Ninebot manufacturer data, NUS service,
    /// or a 14-char Ninebot SN name without conflicting non-NUS accessory service/manufacturer evidence.
    public var isNinebotCandidate: Bool {
        if ninebotAdvertisement != nil || advertisesNUS {
            return true
        }
        guard looksLikeNinebotSN else { return false }
        return !hasNonNinebotAccessoryAdvertisementEvidence
    }

    /// True if this device has a real broadcast name (not a generic unnamed placeholder) and can attempt local pairing.
    public var supportsOneClickPairing: Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.hasPrefix("Ninebot BLE"),
              !trimmed.hasPrefix("BMS"),
              !trimmed.hasPrefix("外接控制器"),
              !trimmed.hasPrefix("Controller BLE"),
              isConnectable else {
            return false
        }
        if let adv = ninebotAdvertisement {
            return adv.supportsLocalPairing
        }
        return isNinebotCandidate
    }

    /// Parsed Xiaoha lithium battery reading if this advertisement matches `HBB...SOCxxx`.
    public var xiaohaReading: XiaohaBatteryReading? {
        XiaohaAdvertisementParser.parse(
            name: name,
            deviceID: id,
            rssi: rssi,
            advertisedServiceUUIDs: advertisedServiceUUIDs
        )
    }
}

/// A manual scan keeps its first-seen order. Separate advertisement and scan-response
/// packets can contribute different pieces of identification for the same peripheral.
public struct AccessoryScanResults {
    public private(set) var devices: [BLEDiscoveredDevice] = []
    public var matchingDevices: [BLEDiscoveredDevice] { matchingIndices.map { devices[$0] } }
    private var indices: [String: Int] = [:]
    private var matchingIndices: [Int] = []
    private let matches: (BLEDiscoveredDevice) -> Bool

    public init(matching: @escaping (BLEDiscoveredDevice) -> Bool = { _ in false }) {
        matches = matching
    }

    @discardableResult
    public mutating func record(_ device: BLEDiscoveredDevice) -> Bool {
        guard let index = indices[device.id] else {
            let index = devices.count
            indices[device.id] = index
            devices.append(device)
            if matches(device) { matchingIndices.append(index) }
            return true
        }
        let previous = devices[index]
        let replaceName = !device.name.isEmpty &&
            (previous.name.isEmpty || device.nameSource == .advertised || device.nameSource.rawValue > previous.nameSource.rawValue)
        // 0 is a system-connected lookup and 127 is an unavailable RSSI.
        // Preserve a real signal reading across either, and ignore small radio fluctuations.
        let rssi: Int
        if previous.rssi == 127 {
            rssi = device.rssi
        } else if device.rssi != 127 && device.rssi != 0 &&
                    (previous.rssi == 0 || abs(device.rssi - previous.rssi) >= 5) {
            rssi = device.rssi
        } else {
            rssi = previous.rssi
        }
        let combined = BLEDiscoveredDevice(
            id: previous.id,
            name: replaceName ? device.name : previous.name,
            rssi: rssi,
            advertisesNUS: previous.advertisesNUS || device.advertisesNUS,
            advertisedServiceUUIDs: previous.advertisedServiceUUIDs + device.advertisedServiceUUIDs.filter {
                !previous.advertisedServiceUUIDs.contains($0)
            },
            manufacturerIDs: previous.manufacturerIDs + device.manufacturerIDs.filter {
                !previous.manufacturerIDs.contains($0)
            },
            manufacturerDataHex: device.manufacturerDataHex ?? previous.manufacturerDataHex,
            ninebotAdvertisement: device.ninebotAdvertisement ?? previous.ninebotAdvertisement,
            isConnectable: device.isConnectable,
            nameSource: replaceName ? device.nameSource : previous.nameSource
        )
        guard combined != previous else { return false }
        devices[index] = combined
        let identificationChanged = previous.name != combined.name
            || previous.advertisedServiceUUIDs != combined.advertisedServiceUUIDs
            || previous.manufacturerIDs != combined.manufacturerIDs
            || previous.manufacturerDataHex != combined.manufacturerDataHex
            || previous.isNinebotCandidate != combined.isNinebotCandidate
        if identificationChanged {
            if matches(combined) {
                if !matchingIndices.contains(index) {
                    matchingIndices.append(index)
                }
            } else {
                matchingIndices.removeAll { $0 == index }
            }
        }
        return true
    }
}

/// Platform-agnostic BLE transport protocol so all V2 framing, serialization, timeout,
/// and reconnect logic can be verified 100% offline with `MockBLETransport` in CI/Harness.
public protocol BLETransport: AnyObject {
    var adapterState: BLEAdapterState { get }
    var onAdapterStateChanged: ((BLEAdapterState) -> Void)? { get set }
    var onDiscoveredDevice: ((BLEDiscoveredDevice) -> Void)? { get set }
    var onConnected: (() -> Void)? { get set }
    var onDisconnected: ((String?) -> Void)? { get set }
    var onNotification: ((Data) -> Void)? { get set }
    var onLog: ((String) -> Void)? { get set }

    func startScan()
    func stopScan()
    func connect(deviceID: String?, snHint: String)
    func disconnect()
    func writeWithoutResponse(_ data: Data)
}

/// Deterministic offline mock transport for unit tests and Harness CI verification.
public final class MockBLETransport: BLETransport {
    public var adapterState: BLEAdapterState = .poweredOn
    public var onAdapterStateChanged: ((BLEAdapterState) -> Void)?
    public var onDiscoveredDevice: ((BLEDiscoveredDevice) -> Void)?
    public var onConnected: (() -> Void)?
    public var onDisconnected: ((String?) -> Void)?
    public var onNotification: ((Data) -> Void)?
    public var onLog: ((String) -> Void)?

    private let lock = NSLock()
    public private(set) var writtenFrames: [Data] = []
    public private(set) var connectCount: Int = 0
    public private(set) var disconnectCount: Int = 0
    public private(set) var isConnected: Bool = false

    /// Optional hook invoked whenever the client writes a frame (`writeWithoutResponse`).
    public var onWriteHook: ((Data) -> Void)?

    public init() {}

    public func startScan() {}
    public func stopScan() {}

    public func connect(deviceID: String?, snHint: String) {
        lock.withLock {
            connectCount += 1
            isConnected = true
        }
        onConnected?()
    }

    public func disconnect() {
        let wasConnected: Bool = lock.withLock {
            let prev = isConnected
            isConnected = false
            disconnectCount += 1
            return prev
        }
        if wasConnected {
            onDisconnected?("主动断开")
        }
    }

    public func writeWithoutResponse(_ data: Data) {
        lock.withLock {
            writtenFrames.append(data)
        }
        onWriteHook?(data)
    }

    public func simulateNotification(_ chunk: Data) {
        onNotification?(chunk)
    }

    public func simulateUnexpectedDisconnect(reason: String = "模拟蓝牙断链") {
        lock.withLock { isConnected = false }
        onDisconnected?(reason)
    }

    public func clearRecordedWrites() {
        lock.withLock { writtenFrames.removeAll() }
    }
}

/// Offline mock Ninebot V2 scooter responder for Harness/CI verification.
/// Validates `0x5B PRE_COMM -> 0x5D AUTH` handshakes and strictly read-only (`cmd = 0x01`)
/// encrypted requests, replying with authentic V2 frames.
public final class MockNinebotV2VehicleResponder {
    public struct AuditedRequest: Sendable, Equatable {
        public let board: UInt8
        public let command: UInt8
        public let register: UInt8
        public let counter: UInt32
        public let payload: Data
        public let receivedAtUptime: TimeInterval

        public var isHandshake: Bool {
            command == 0x5B || command == 0x5D
        }

        public init(
            board: UInt8,
            command: UInt8,
            register: UInt8,
            counter: UInt32,
            payload: Data = Data(),
            receivedAtUptime: TimeInterval = ProcessInfo.processInfo.systemUptime
        ) {
            self.board = board
            self.command = command
            self.register = register
            self.counter = counter
            self.payload = payload
            self.receivedAtUptime = receivedAtUptime
        }
    }

    private let bleName: String
    private let snData: Data
    private var bleKeyData: Data
    private let lock = NSLock()
    private let txLock = NSLock()
    private var sessionCipher: NinebotV2SessionCipher?
    private var pairingCipher: NinebotV2SessionCipher?
    private var lastVehicleCounter: UInt32 = 1
    private var currentSessionAuthParam: Data?
    private var pairingProbeCountInSession: Int = 0
    private var pairingReadyEmittedInSession: Bool = false
    private var pairingReadyProbesInSession: Int = 0
    private var dropAllPairingProbesInCurrentSession: Bool = false
    private var manualPButtonPressed: Bool = false

    public var authParamToReturn: Data = Data([
        0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17,
        0x18, 0x19, 0x1A, 0x1B, 0x1C, 0x1D, 0x1E, 0x1F
    ])
    public var preCommIndexToReturn: UInt8 = 1
    public var preCommExtraTrailingBytes: Data = Data()
    public var authIndexToReturn: UInt8 = 1
    public var corruptAuthMAC: Bool = false
    public var splitAuthIntoChunks: Int = 1
    public var dropRegisters: Set<UInt16> = [] // (UInt16(board) << 8) | UInt16(register)
    public var dropAllRequests: Bool = false
    public var dropTFTProjectionCommands: Bool = false
    public var tftAckPayload: Data = Data()
    public var corruptNextMACCount: Int = 0
    public var registerValues: [UInt16: Data] = [:] // (board<<8)|reg -> payload

    /// Opt-in simulation for explicit `0x5C SET_PWD` pairing tests (default OFF so read-only tests never accept `0x5C`).
    public var enablePairingSimulation: Bool = false
    /// Number of `0x5C` probes to ignore before replying `0x5C idx=0` (simulates 5-8s vehicle prep).
    public var pairingReadyDelayProbes: Int = 0
    /// Auto-confirm P button (`0x5C idx=1`) after this many probes once ready; `nil` requires `triggerPButtonPress()`.
    public var autoConfirmButtonAfterReadyProbes: Int? = 1
    /// When > 0, replies once with a corrupted 13-byte frame at serial=2 before ready (simulates early P press).
    public var corruptPreReadyPairingReplyCount: Int = 0
    /// When > 0, silently drops all `0x5C` probes for that many sessions to test pre-ready auto-reconnect recovery.
    public var dropAllPairingProbesForSessions: Int = 0
    /// When true, simulates an unexpected BLE disconnect right after sending `0x5C idx=1` (before `0x5D`).
    public var disconnectAfterSetPwdAckOnce: Bool = false
    public private(set) var committedPairingKey: Data?

    private var _auditedRequests: [AuditedRequest] = []
    private var _seenCountersPerSession: [[UInt32]] = []
    public private(set) var maxConcurrentInFlightObserved: Int = 0

    public func triggerPButtonPress() {
        lock.withLock {
            manualPButtonPressed = true
        }
    }

    public var auditedRequests: [AuditedRequest] {
        lock.withLock { _auditedRequests }
    }

    public var seenCountersPerSession: [[UInt32]] {
        lock.withLock { _seenCountersPerSession }
    }

    public init(sn: String, bleKeyHex: String, bleName: String? = nil) throws {
        guard let snBytes = sn.data(using: .ascii),
              let keyBytes = Data(ninebotHexString: bleKeyHex),
              (keyBytes.count == 16 || keyBytes.count == 32) else {
            throw NinebotV2CryptoError.invalidKeyLength(0)
        }
        self.bleName = bleName ?? sn
        self.snData = snBytes
        self.bleKeyData = keyBytes
    }

    public func setRegister(board: UInt8, register: UInt8, uint16LE value: UInt16) {
        let key = (UInt16(board) << 8) | UInt16(register)
        lock.withLock {
            registerValues[key] = Data([UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF)])
        }
    }

    public func setRegister(board: UInt8, register: UInt8, int16LE value: Int16) {
        setRegister(board: board, register: register, uint16LE: UInt16(bitPattern: value))
    }

    public func setRawRegister(board: UInt8, register: UInt8, data: Data) {
        let key = (UInt16(board) << 8) | UInt16(register)
        lock.withLock {
            registerValues[key] = data
        }
    }

    public func dropRegister(board: UInt8, register: UInt8) {
        let key = (UInt16(board) << 8) | UInt16(register)
        _ = lock.withLock { dropRegisters.insert(key) }
    }

    public func restoreRegister(board: UInt8, register: UInt8) {
        let key = (UInt16(board) << 8) | UInt16(register)
        _ = lock.withLock { dropRegisters.remove(key) }
    }

    public func attach(to transport: MockBLETransport) {
        transport.onWriteHook = { [weak self, weak transport] wire in
            guard let self, let transport else { return }
            self.handleIncomingWire(wire, transport: transport)
        }
    }

    /// Injects an unsolicited TFT `0x23:0x71 idx=0x30` keepalive inquiry from the mock vehicle.
    public func injectTFTKeepaliveInquiry(
        to transport: MockBLETransport,
        board: UInt8 = 0x23,
        payload: Data = Data()
    ) {
        txLock.withLock {
            let pair: (NinebotV2SessionCipher, UInt32)? = lock.withLock {
                guard let c = sessionCipher else { return nil }
                let nextCtr = max(c.rxCounter, max(c.txCounter, lastVehicleCounter)) + 1
                lastVehicleCounter = nextCtr
                return (c, nextCtr)
            }
            guard let (activeCipher, ctr) = pair,
                  let wire = try? activeCipher.encryptMockVehicleTFTFrame(
                    sourceBoard: board,
                    index: 0x30,
                    payload: payload,
                    counter: ctr
                  ) else { return }
            transport.simulateNotification(wire)
        }
    }

    /// Injects a delayed TFT `0x23:0x71 idx=0x00` open-screen ACK notification for offline tests.
    public func injectTFTStartAck(
        to transport: MockBLETransport,
        board: UInt8 = 0x23,
        payload: Data = Data()
    ) {
        txLock.withLock {
            let pair: (NinebotV2SessionCipher, UInt32)? = lock.withLock {
                guard let c = sessionCipher else { return nil }
                let nextCtr = max(c.rxCounter, max(c.txCounter, lastVehicleCounter)) + 1
                lastVehicleCounter = nextCtr
                return (c, nextCtr)
            }
            guard let (activeCipher, ctr) = pair,
                  let wire = try? activeCipher.encryptMockVehicleTFTFrame(
                    sourceBoard: board,
                    index: 0x00,
                    payload: payload,
                    counter: ctr
                  ) else { return }
            transport.simulateNotification(wire)
        }
    }

    /// Injects an unsolicited TFT `0x23:0x71 idx=0xFF data=[0x00]` dashboard exit notification.
    public func injectTFTDashboardExit(
        to transport: MockBLETransport,
        board: UInt8 = 0x23,
        payload: Data = Data([0x00])
    ) {
        txLock.withLock {
            let pair: (NinebotV2SessionCipher, UInt32)? = lock.withLock {
                guard let c = sessionCipher else { return nil }
                let nextCtr = max(c.rxCounter, max(c.txCounter, lastVehicleCounter)) + 1
                lastVehicleCounter = nextCtr
                return (c, nextCtr)
            }
            guard let (activeCipher, ctr) = pair,
                  let wire = try? activeCipher.encryptMockVehicleTFTFrame(
                    sourceBoard: board,
                    index: 0xFF,
                    payload: payload,
                    counter: ctr
                  ) else { return }
            transport.simulateNotification(wire)
        }
    }

    private func deliver(_ frame: Data, chunks: Int, to transport: MockBLETransport) {
        let count = max(1, chunks)
        let step = max(1, frame.count / count)
        var idx = 0
        while idx < frame.count {
            let end = (idx + step >= frame.count || idx / step == count - 1) ? frame.count : (idx + step)
            transport.simulateNotification(Data(frame[idx..<end]))
            idx = end
        }
    }

    private func handleIncomingWire(_ wire: Data, transport: MockBLETransport) {
        let bytes = [UInt8](wire)
        guard bytes.count >= 13, bytes[0] == 0x5A, bytes[1] == 0xA5 else { return }
        let lowSerial = (UInt16(bytes[bytes.count - 2]) << 8) | UInt16(bytes[bytes.count - 1])

        // 0x5B PRE_COMM (`serial == 0`)
        if lowSerial == 0 {
            let preCommCipher = NinebotV2SessionCipher()
            preCommCipher.configurePreComm(bleName: bleName)
            guard let (plain, _) = try? preCommCipher.decryptFrame(wire) else { return }
            let p = [UInt8](plain)
            guard p.count >= 7, p[5] == 0x5B else { return }

            let (pairedIdx, authParam, chunks, trailingBytes): (UInt8, Data, Int, Data) = lock.withLock {
                _auditedRequests.append(AuditedRequest(board: p[4], command: p[5], register: p[6], counter: 0))
                _seenCountersPerSession.append([])
                let nextCipher = NinebotV2SessionCipher()
                try? nextCipher.activateAuthSession(bleKey: bleKeyData, authParam: authParamToReturn)
                sessionCipher = nextCipher
                if enablePairingSimulation {
                    let nextPairCipher = NinebotV2SessionCipher()
                    try? nextPairCipher.activatePairingSession(bleName: bleName, authParam: authParamToReturn)
                    pairingCipher = nextPairCipher
                } else {
                    pairingCipher = nil
                }
                currentSessionAuthParam = authParamToReturn
                pairingProbeCountInSession = 0
                pairingReadyEmittedInSession = false
                pairingReadyProbesInSession = 0
                if dropAllPairingProbesForSessions > 0 {
                    dropAllPairingProbesForSessions -= 1
                    dropAllPairingProbesInCurrentSession = true
                } else {
                    dropAllPairingProbesInCurrentSession = false
                }
                lastVehicleCounter = 1
                return (preCommIndexToReturn, authParamToReturn, splitAuthIntoChunks, preCommExtraTrailingBytes)
            }

            var snPayload = snData
            if !trailingBytes.isEmpty {
                snPayload.append(trailingBytes)
            }
            guard let resp5B = try? preCommCipher.encryptMockVehiclePreCommResponse(
                sourceBoard: p[4],
                pairedIndex: pairedIdx,
                authParam: authParam,
                vehicleSN: snPayload
            ) else { return }
            deliver(resp5B, chunks: chunks, to: transport)
            return
        }

        // Opt-in `0x5C SET_PWD` pairing simulation (only when `enablePairingSimulation == true`)
        let maybePairingCipher: NinebotV2SessionCipher? = lock.withLock {
            enablePairingSimulation ? pairingCipher : nil
        }
        if let activePairCipher = maybePairingCipher,
           let (pairPlain, pairCtr) = try? activePairCipher.decryptFrame(wire) {
            let pp = [UInt8](pairPlain)
            if pp.count >= 7, pp[5] == 0x5C {
                let lenByte = Int(pp[2])
                guard 7 + lenByte <= pp.count else { return }
                let reqPayload = Data(pp[7..<(7 + lenByte)])
                let board = pp[4]
                let reg = pp[6]
                txLock.withLock {
                    enum PairAction {
                        case drop
                        case corruptPreReady(UInt32)
                        case replyStatus(UInt8, UInt32, Bool)
                    }
                    let action: PairAction = lock.withLock {
                        _auditedRequests.append(AuditedRequest(board: board, command: 0x5C, register: reg, counter: pairCtr, payload: reqPayload))
                        if !_seenCountersPerSession.isEmpty {
                            _seenCountersPerSession[_seenCountersPerSession.count - 1].append(pairCtr)
                        }
                        if dropAllPairingProbesInCurrentSession {
                            pairingProbeCountInSession += 1
                            return .drop
                        }
                        pairingProbeCountInSession += 1
                        if !pairingReadyEmittedInSession && corruptPreReadyPairingReplyCount > 0 {
                            corruptPreReadyPairingReplyCount -= 1
                            let rc = max(pairCtr, lastVehicleCounter + 1)
                            lastVehicleCounter = rc
                            return .corruptPreReady(rc)
                        }
                        if pairingProbeCountInSession <= pairingReadyDelayProbes {
                            return .drop
                        }
                        let rc = max(pairCtr, lastVehicleCounter + 1)
                        lastVehicleCounter = rc
                        if !pairingReadyEmittedInSession {
                            pairingReadyEmittedInSession = true
                            pairingReadyProbesInSession = 0
                            return .replyStatus(0, rc, false)
                        }
                        pairingReadyProbesInSession += 1
                        let confirmedByAuto = autoConfirmButtonAfterReadyProbes.map { pairingReadyProbesInSession >= $0 } ?? false
                        if (manualPButtonPressed || confirmedByAuto), reqPayload.count == 32, let authParam = currentSessionAuthParam {
                            manualPButtonPressed = false
                            bleKeyData = reqPayload
                            committedPairingKey = reqPayload
                            preCommIndexToReturn = 1
                            // Switch session cipher in-place preserving rolling serials for immediate 0x5D AUTH!
                            try? activePairCipher.transitionPairingToAuthSession(bleKey: reqPayload, authParam: authParam)
                            sessionCipher = activePairCipher
                            pairingCipher = nil
                            let shouldDisconnect = disconnectAfterSetPwdAckOnce
                            disconnectAfterSetPwdAckOnce = false
                            return .replyStatus(1, rc, shouldDisconnect)
                        }
                        return .replyStatus(0, rc, false)
                    }
                    switch action {
                    case .drop:
                        return
                    case .corruptPreReady(let rc):
                        if var bad = try? activePairCipher.encryptMockVehicleSetPasswordResponse(
                            sourceBoard: board,
                            statusIndex: 0,
                            counter: rc
                        ), bad.count >= 6 {
                            bad[bad.count - 4] ^= 0xFF
                            transport.simulateNotification(bad)
                        }
                    case .replyStatus(let statusIdx, let rc, let shouldDisconnectAfter):
                        // Note: for idx=1, encrypt using the PRE-transition pairing key!
                        let replyCipher: NinebotV2SessionCipher
                        if statusIdx == 1, let authParam = lock.withLock({ currentSessionAuthParam }) {
                            let c = NinebotV2SessionCipher(txCounter: rc - 1, rxCounter: rc - 1)
                            try? c.setKeyAndAuthParamForTesting(
                                first: NinebotV2SessionCipher.bleNameKeyMaterial(bleName),
                                second: authParam,
                                authParam: authParam
                            )
                            replyCipher = c
                        } else {
                            replyCipher = activePairCipher
                        }
                        if let resp5C = try? replyCipher.encryptMockVehicleSetPasswordResponse(
                            sourceBoard: board,
                            statusIndex: statusIdx,
                            counter: rc
                        ) {
                            transport.simulateNotification(resp5C)
                            if shouldDisconnectAfter {
                                transport.simulateUnexpectedDisconnect(reason: "模拟 P 键确认后瞬断")
                            }
                        }
                    }
                }
                return
            }
        }

        // Serial > 0: 0x5D AUTH, 0x01 telemetry read, or 0x71 TFT projection
        let activeCipher: NinebotV2SessionCipher? = lock.withLock { sessionCipher }
        guard let activeCipher, let (plain, ctr) = try? activeCipher.decryptFrame(wire) else { return }
        let p = [UInt8](plain)
        guard p.count >= 7 else { return }
        let lenByte = Int(p[2])
        guard 7 + lenByte <= p.count else { return }
        let reqPayload = Data(p[7..<(7 + lenByte)])
        let board = p[4]
        let cmd = p[5]
        let reg = p[6]

        if cmd == 0x5D {
            txLock.withLock {
                let (authIdx, badMAC, chunks, replyCtr): (UInt8, Bool, Int, UInt32) = lock.withLock {
                    _auditedRequests.append(AuditedRequest(board: board, command: cmd, register: reg, counter: ctr, payload: reqPayload))
                    if !_seenCountersPerSession.isEmpty {
                        _seenCountersPerSession[_seenCountersPerSession.count - 1].append(ctr)
                    }
                    let rc = max(ctr, lastVehicleCounter + 1)
                    lastVehicleCounter = rc
                    return (authIndexToReturn, corruptAuthMAC, splitAuthIntoChunks, rc)
                }
                guard var resp5D = try? activeCipher.encryptMockVehicleAuthResponse(
                    sourceBoard: board,
                    authIndex: authIdx,
                    counter: replyCtr
                ) else { return }
                if badMAC && resp5D.count >= 6 {
                    resp5D[resp5D.count - 4] ^= 0xFF
                }
                deliver(resp5D, chunks: chunks, to: transport)
            }
            return
        }

        let key = (UInt16(board) << 8) | UInt16(reg)

        if cmd == 0x71 {
            txLock.withLock {
                let tftDecision: (reply: Bool, ackPayload: Data, corruptMAC: Bool, replyCtr: UInt32) = lock.withLock {
                    _auditedRequests.append(AuditedRequest(
                        board: board,
                        command: cmd,
                        register: reg,
                        counter: ctr,
                        payload: reqPayload
                    ))
                    if !_seenCountersPerSession.isEmpty {
                        _seenCountersPerSession[_seenCountersPerSession.count - 1].append(ctr)
                    }
                    maxConcurrentInFlightObserved = max(maxConcurrentInFlightObserved, 1)
                    guard reg == 0x00, !dropAllRequests, !dropTFTProjectionCommands else {
                        return (false, Data(), false, ctr)
                    }
                    let corrupt: Bool
                    if corruptNextMACCount > 0 {
                        corruptNextMACCount -= 1
                        corrupt = true
                    } else {
                        corrupt = false
                    }
                    let rc = max(ctr, lastVehicleCounter + 1)
                    lastVehicleCounter = rc
                    return (true, tftAckPayload, corrupt, rc)
                }
                guard tftDecision.reply,
                      var respWire = try? activeCipher.encryptMockVehicleTFTFrame(
                        sourceBoard: board,
                        index: reg,
                        payload: tftDecision.ackPayload,
                        counter: tftDecision.replyCtr
                      ) else { return }
                if tftDecision.corruptMAC && respWire.count >= 6 {
                    respWire[respWire.count - 4] ^= 0xFF
                }
                transport.simulateNotification(respWire)
            }
            return
        }

        if cmd == 0x06 {
            // writeNR (no ACK) — record audited frame & monotonic counter without sending any reply
            lock.withLock {
                _auditedRequests.append(AuditedRequest(
                    board: board,
                    command: cmd,
                    register: reg,
                    counter: ctr,
                    payload: reqPayload
                ))
                if !_seenCountersPerSession.isEmpty {
                    _seenCountersPerSession[_seenCountersPerSession.count - 1].append(ctr)
                }
                maxConcurrentInFlightObserved = max(maxConcurrentInFlightObserved, 1)
            }
            return
        }

        txLock.withLock {
            let decision: (drop: Bool, corruptMAC: Bool, payload: Data, replyCtr: UInt32) = lock.withLock {
                _auditedRequests.append(AuditedRequest(
                    board: board,
                    command: cmd,
                    register: reg,
                    counter: ctr,
                    payload: reqPayload
                ))
                if !_seenCountersPerSession.isEmpty {
                    _seenCountersPerSession[_seenCountersPerSession.count - 1].append(ctr)
                }
                maxConcurrentInFlightObserved = max(maxConcurrentInFlightObserved, 1)
                if dropAllRequests || dropRegisters.contains(key) {
                    return (true, false, Data(), ctr)
                }
                let corrupt: Bool
                if corruptNextMACCount > 0 {
                    corruptNextMACCount -= 1
                    corrupt = true
                } else {
                    corrupt = false
                }
                let rc = max(ctr, lastVehicleCounter + 1)
                lastVehicleCounter = rc
                let requestedLen = max(2, Int(reqPayload.first ?? 2))
                let val = registerValues[key] ?? Data(repeating: 0x00, count: requestedLen)
                return (false, corrupt, val, rc)
            }

            if decision.drop { return }
            guard var respWire = try? activeCipher.encryptMockVehicleReadResponse(
                sourceBoard: board,
                register: reg,
                payload: decision.payload,
                counter: decision.replyCtr
            ) else { return }

            if decision.corruptMAC && respWire.count >= 6 {
                respWire[respWire.count - 4] ^= 0xFF
            }
            transport.simulateNotification(respWire)
        }
    }
}

/// Offline mock vehicle responder for short-frame (`0x60/0x05 -> 0x60/0x06`) + SN-bound session verification.
/// Can be attached standalone or alongside `MockNinebotV2VehicleResponder` to simulate dual-stack firmware.
public final class MockNinebotShortFrameVehicleResponder {
    public struct AuditedRequest: Sendable, Equatable {
        public let isShortHandshake: Bool
        public let board: UInt8
        public let command: UInt8
        public let register: UInt8
        public let counter: UInt16
        public let payload: Data

        public init(
            isShortHandshake: Bool,
            board: UInt8,
            command: UInt8,
            register: UInt8,
            counter: UInt16,
            payload: Data = Data()
        ) {
            self.isShortHandshake = isShortHandshake
            self.board = board
            self.command = command
            self.register = register
            self.counter = counter
            self.payload = payload
        }
    }

    private let snData: Data
    private let keyData: Data
    private let lock = NSLock()
    private var cipher: NinebotSNModeSessionCipher?
    private var unsolicitedCounter: UInt16 = 5000

    public var keyStateToReturn: UInt8 = 0
    public var authOKToReturn: UInt8 = 1
    public var dropShortHandshakeCount: Int = 0
    public var dropAllShortHandshakes: Bool = false
    public var includeTLV18InResponse: Bool = true
    public var corruptTLV18InResponse: Bool = false
    public var splitHandshakeIntoChunks: Int = 1
    public var dropRegisters: Set<UInt16> = []
    public var dropAllRequests: Bool = false
    public var dropTFTProjectionCommands: Bool = false
    public var tftAckPayload: Data = Data()
    public var corruptNextMACCount: Int = 0
    public var registerValues: [UInt16: Data] = [:]
    public private(set) var auditedRequests: [AuditedRequest] = []
    public private(set) var seenCountersPerSession: [[UInt16]] = []

    public init(sn: String, bleKeyHex: String) throws {
        guard let snBytes = sn.data(using: .ascii),
              let keyBytes = Data(ninebotHexString: bleKeyHex),
              keyBytes.count == 16 else {
            throw NinebotV2CryptoError.invalidKeyLength(0)
        }
        self.snData = snBytes
        self.keyData = keyBytes
    }

    public func setRegister(board: UInt8, register: UInt8, uint16LE value: UInt16) {
        let regKey = (UInt16(board) << 8) | UInt16(register)
        lock.withLock {
            registerValues[regKey] = Data([UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF)])
        }
    }

    public func setRegister(board: UInt8, register: UInt8, int16LE value: Int16) {
        setRegister(board: board, register: register, uint16LE: UInt16(bitPattern: value))
    }

    public func attach(to transport: MockBLETransport, fallbackV2Responder: MockNinebotV2VehicleResponder? = nil) {
        var v2BridgeTransport: MockBLETransport?
        if let fallbackV2Responder {
            let bridge = MockBLETransport()
            fallbackV2Responder.attach(to: bridge)
            v2BridgeTransport = bridge
        }
        transport.onWriteHook = { [weak self, weak transport] wire in
            guard let self, let transport else { return }
            let handled = self.handleIncomingWire(wire, transport: transport)
            if !handled, let bridge = v2BridgeTransport {
                bridge.clearRecordedWrites()
                bridge.onNotification = { [weak transport] chunk in
                    transport?.simulateNotification(chunk)
                }
                bridge.writeWithoutResponse(wire)
            }
        }
    }

    public static func buildMock6006(
        sn: Data,
        key: Data,
        nonce8: Data,
        keyState: UInt8 = 0,
        authOK: UInt8 = 1,
        bleBoard: UInt8 = 0x04,
        includeTLV18: Bool = true,
        corruptTLV18: Bool = false
    ) throws -> Data {
        var payload = Data()
        payload.append(contentsOf: [0x0F, 0x01, keyState])
        payload.append(contentsOf: [0x01, 0x01, authOK])
        payload.append(contentsOf: [0x14, UInt8(sn.count)])
        payload.append(sn)
        if includeTLV18 {
            var tlv18 = try NinebotShortFrameCCM.encrypt(
                key: key,
                nonce: nonce8,
                plaintext: sn,
                aad: sn,
                tagLength: 16
            )
            if corruptTLV18, !tlv18.isEmpty {
                tlv18[tlv18.count - 1] ^= 0xFF
            }
            payload.append(contentsOf: [0x18, UInt8(tlv18.count)])
            payload.append(tlv18)
        }
        payload.append(contentsOf: [0x02, UInt8(nonce8.count)])
        payload.append(nonce8)
        payload.append(contentsOf: [0x17, UInt8(sn.count)])
        payload.append(sn)

        var body = Data([UInt8(payload.count), bleBoard, 0x3E, 0x60, 0x06])
        body.append(payload)

        var frame = Data([0x5A, 0xA5])
        frame.append(body)
        frame.append(NinebotShortFrameHandshake.checksum(body))
        return frame
    }

    @discardableResult
    private func handleIncomingWire(_ wire: Data, transport: MockBLETransport) -> Bool {
        let bytes = [UInt8](wire)
        guard bytes.count >= 9, bytes[0] == 0x5A, bytes[1] == 0xA5 else { return false }

        // Short-frame `0x60/0x05` handshake (`LEN + 9` bytes)
        let declaredShortLen = Int(bytes[2]) + 9
        if bytes.count == declaredShortLen && bytes[5] == 0x60 && bytes[6] == 0x05 {
            let tlvData = Data(bytes[7..<(bytes.count - 2)])
            guard let tlvs = try? NinebotShortFrameHandshake.parseTLV(tlvData),
                  let nonce8 = tlvs[0x02], nonce8.count == 8,
                  let tlv13 = tlvs[0x13] else { return true }

            let challengeKeyMatches: Bool = {
                guard let pt = try? NinebotShortFrameCCM.decrypt(
                    key: keyData,
                    nonce: nonce8,
                    ciphertextAndTag: tlv13,
                    aad: Data(),
                    tagLength: 16
                ) else { return false }
                return pt.count == 6 && pt[0] == 0x0C && pt[1] == 0x04
            }()

            let action: (drop: Bool, keyState: UInt8, authOK: UInt8, includeTLV18: Bool, corruptTLV18: Bool, chunks: Int) = lock.withLock {
                auditedRequests.append(AuditedRequest(isShortHandshake: true, board: bytes[4], command: 0x60, register: 0x05, counter: 0))
                if dropAllShortHandshakes {
                    return (true, 0, 0, false, false, 1)
                }
                if dropShortHandshakeCount > 0 {
                    dropShortHandshakeCount -= 1
                    return (true, 0, 0, false, false, 1)
                }
                let effectiveAuthOK: UInt8 = challengeKeyMatches ? authOKToReturn : 0
                if challengeKeyMatches && keyStateToReturn <= 1 && effectiveAuthOK == 1 && includeTLV18InResponse && !corruptTLV18InResponse {
                    seenCountersPerSession.append([])
                    cipher = try? NinebotSNModeSessionCipher(sn: snData, key: keyData)
                } else {
                    cipher = nil
                }
                return (false, keyStateToReturn, effectiveAuthOK, includeTLV18InResponse, corruptTLV18InResponse, max(1, splitHandshakeIntoChunks))
            }
            if action.drop { return true }

            guard let resp6006 = try? Self.buildMock6006(
                sn: snData,
                key: keyData,
                nonce8: nonce8,
                keyState: action.keyState,
                authOK: action.authOK,
                bleBoard: bytes[4],
                includeTLV18: action.includeTLV18,
                corruptTLV18: action.corruptTLV18
            ) else { return true }

            let step = max(1, resp6006.count / action.chunks)
            var idx = 0
            while idx < resp6006.count {
                let end = (idx + step >= resp6006.count || idx / step == action.chunks - 1) ? resp6006.count : (idx + step)
                transport.simulateNotification(Data(resp6006[idx..<end]))
                idx = end
            }
            return true
        }

        // Encrypted SN-mode session request (`LEN + 13` bytes)
        let activeCipher: NinebotSNModeSessionCipher? = lock.withLock { cipher }
        guard let activeCipher, let (plain, ctr) = try? activeCipher.decryptFrame(wire) else { return false }
        let p = [UInt8](plain)
        guard p.count >= 7 else { return true }
        let lenByte = Int(p[2])
        guard 7 + lenByte <= p.count else { return true }
        let reqPayload = Data(p[7..<(7 + lenByte)])
        let board = p[4]
        let cmd = p[5]
        let reg = p[6]
        let regKey = (UInt16(board) << 8) | UInt16(reg)

        if cmd == 0x71 {
            let tftDecision: (reply: Bool, ackPayload: Data, corruptMAC: Bool) = lock.withLock {
                auditedRequests.append(AuditedRequest(
                    isShortHandshake: false,
                    board: board,
                    command: cmd,
                    register: reg,
                    counter: ctr,
                    payload: reqPayload
                ))
                if !seenCountersPerSession.isEmpty {
                    seenCountersPerSession[seenCountersPerSession.count - 1].append(ctr)
                }
                guard reg == 0x00, !dropAllRequests, !dropTFTProjectionCommands else {
                    return (false, Data(), false)
                }
                let corrupt: Bool
                if corruptNextMACCount > 0 {
                    corruptNextMACCount -= 1
                    corrupt = true
                } else {
                    corrupt = false
                }
                return (true, tftAckPayload, corrupt)
            }
            guard tftDecision.reply,
                  var respWire = try? activeCipher.encryptMockVehicleTFTFrame(
                    sourceBoard: board,
                    index: reg,
                    payload: tftDecision.ackPayload,
                    counter: ctr
                  ) else { return true }
            if tftDecision.corruptMAC && respWire.count >= 6 {
                respWire[respWire.count - 4] ^= 0xFF
            }
            transport.simulateNotification(respWire)
            return true
        }

        if cmd == 0x06 {
            lock.withLock {
                auditedRequests.append(AuditedRequest(
                    isShortHandshake: false,
                    board: board,
                    command: cmd,
                    register: reg,
                    counter: ctr,
                    payload: reqPayload
                ))
                if !seenCountersPerSession.isEmpty {
                    seenCountersPerSession[seenCountersPerSession.count - 1].append(ctr)
                }
            }
            return true
        }

        let decision: (drop: Bool, corruptMAC: Bool, payload: Data) = lock.withLock {
            auditedRequests.append(AuditedRequest(
                isShortHandshake: false,
                board: board,
                command: cmd,
                register: reg,
                counter: ctr,
                payload: reqPayload
            ))
            if !seenCountersPerSession.isEmpty {
                seenCountersPerSession[seenCountersPerSession.count - 1].append(ctr)
            }
            if dropAllRequests || dropRegisters.contains(regKey) {
                return (true, false, Data())
            }
            let corrupt: Bool
            if corruptNextMACCount > 0 {
                corruptNextMACCount -= 1
                corrupt = true
            } else {
                corrupt = false
            }
            let requestedLen = max(2, Int(reqPayload.first ?? 2))
            let val = registerValues[regKey] ?? Data(repeating: 0x00, count: requestedLen)
            return (false, corrupt, val)
        }

        if decision.drop { return true }
        guard var respWire = try? activeCipher.encryptMockVehicleReadResponse(
            sourceBoard: board,
            register: reg,
            payload: decision.payload,
            counter: ctr
        ) else { return true }

        if decision.corruptMAC && respWire.count >= 6 {
            respWire[respWire.count - 4] ^= 0xFF
        }
        transport.simulateNotification(respWire)
        return true
    }
}
