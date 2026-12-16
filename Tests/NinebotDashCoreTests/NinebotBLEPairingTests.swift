// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import XCTest
@testable import NinebotDashCore

final class NinebotBLEPairingTests: XCTestCase {
    private static let vecSN = "N4GSD2412A0001"
    private static let vecOldKey16 = "00112233445566778899aabbccddeeff"
    private static let vecNewKey32 = Data((0..<32).map { UInt8(0xA0 ^ $0) })
    private static let vecAuthParam = Data([
        0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17,
        0x18, 0x19, 0x1A, 0x1B, 0x1C, 0x1D, 0x1E, 0x1F
    ])
    private static let forbiddenUITerms = [
        "0x5B", "0x5C", "0x5D", "SET_PWD", "PRE_COMM", "AUTH",
        "V2", "V3", "NUS", "GATT", "UUID", "MTU", "BLE_KEY", "AES"
    ]

    private func makeFastTiming(
        maxPreReadyProbes: Int = 4,
        buttonTimeout: TimeInterval = 2.0,
        maxRecoveries: Int = 2
    ) -> NinebotBLEPairingClient.TimingConfig {
        NinebotBLEPairingClient.TimingConfig(
            connectTimeoutSec: 1.0,
            preCommRetrySec: 0.06,
            maxPreCommAttempts: 3,
            pairingProbeIntervalSec: 0.05,
            maxPreReadyProbes: maxPreReadyProbes,
            buttonConfirmTimeoutSec: buttonTimeout,
            authRetrySec: 0.06,
            maxAuthAttempts: 3,
            reconnectDelaySec: 0.05,
            maxRecoveryAttempts: maxRecoveries,
            maxPostAckVerifyRecoveries: 1
        )
    }

    private func withChecksum(_ payload: [UInt8]) -> [UInt8] {
        var sum: UInt8 = 0
        for b in payload { sum &+= b }
        return payload + [~sum]
    }

    // MARK: - 1. Advertisement Parser & Discovery Evidence

    func testAdvertisementParsingAllThreeFormatsAndEvidenceMerging() throws {
        // 0x4E42 ("NB" / LE 0x424E), kind=51, v2, power bit set
        let nbPayload = withChecksum([51, 2, 0x04])
        let nbRaw = Data([0x4E, 0x42] + nbPayload)
        let nbParsed = try XCTUnwrap(NinebotBLEAdvertisement.parse(rawManufacturerData: nbRaw))
        XCTAssertEqual(nbParsed.manufacturerIDOnAir, 0x4E42)
        XCTAssertEqual(nbParsed.protocolVersion, 2)
        XCTAssertEqual(nbParsed.modelCode, 51)
        XCTAssertTrue(nbParsed.isPowerConnected)
        XCTAssertTrue(nbParsed.supportsLocalPairing)
        XCTAssertEqual(
            NinebotBLEAdvertisement.parse(companyIDLittleEndian: 0x424E, payloadWithChecksum: Data(nbPayload)),
            nbParsed
        )

        // 0x4E42 bad checksum rejected
        var badNB = nbRaw
        badNB[badNB.count - 1] ^= 0x01
        XCTAssertNil(NinebotBLEAdvertisement.parse(rawManufacturerData: badNB))

        // 0x4E43 ("NC" / LE 0x434E), v3 supported, v4 unsupported
        let ncPayloadV3 = withChecksum([0x12, 0x34, 3])
        let ncV3 = try XCTUnwrap(NinebotBLEAdvertisement.parse(rawManufacturerData: Data([0x4E, 0x43] + ncPayloadV3)))
        XCTAssertEqual(ncV3.modelCode, 0x1234)
        XCTAssertEqual(ncV3.protocolVersion, 3)
        XCTAssertTrue(ncV3.supportsLocalPairing)
        XCTAssertEqual(
            NinebotBLEAdvertisement.parse(companyIDLittleEndian: 0x434E, payloadWithChecksum: Data(ncPayloadV3)),
            ncV3
        )

        let ncPayloadV4 = withChecksum([0x12, 0x34, 4])
        let ncV4 = try XCTUnwrap(NinebotBLEAdvertisement.parse(rawManufacturerData: Data([0x4E, 0x43] + ncPayloadV4)))
        XCTAssertFalse(ncV4.supportsLocalPairing)

        // 0x1F0F / LE 0x0F1F TLV format: v3, type=0 model (2B), type=1 SN (14B), type=2 PN (16B -> last wins)
        var tlvBody: [UInt8] = [0x83] // version = 3
        tlvBody.append(contentsOf: [UInt8((0 << 5) | 2), 0x05, 0x20])
        tlvBody.append(UInt8((1 << 5) | 14))
        tlvBody.append(contentsOf: Array(Self.vecSN.utf8))
        tlvBody.append(UInt8((2 << 5) | 16))
        tlvBody.append(contentsOf: Array("PN1234567890ABCD".utf8))
        let tlvWithCsum = withChecksum(tlvBody)
        let tlvAdv = try XCTUnwrap(NinebotBLEAdvertisement.parse(rawManufacturerData: Data([0x1F, 0x0F] + tlvWithCsum)))
        XCTAssertEqual(tlvAdv.protocolVersion, 3)
        XCTAssertEqual(tlvAdv.modelCode, 0x0520)
        XCTAssertEqual(tlvAdv.advertisedSNLength, 16)
        XCTAssertTrue(tlvAdv.supportsLocalPairing)
        XCTAssertEqual(
            NinebotBLEAdvertisement.parse(companyIDLittleEndian: 0x0F1F, payloadWithChecksum: Data(tlvWithCsum)),
            tlvAdv
        )

        // Split Advertisement + Scan Response merging
        var ev = NinebotDiscoveryEvidence()
        ev.merge(localName: "", advertisesNUS: false, advertisement: tlvAdv, isConnectable: nil)
        XCTAssertEqual(ev.localName, "")
        XCTAssertTrue(ev.isConnectable)
        XCTAssertEqual(ev.advertisement, tlvAdv)

        ev.merge(localName: "Ninebot_E300", advertisesNUS: false, advertisement: nil, isConnectable: true)
        XCTAssertEqual(ev.localName, "Ninebot_E300")
        XCTAssertEqual(ev.advertisement, tlvAdv)

        let eligibleDev = BLEDiscoveredDevice(
            id: "dev-1",
            name: ev.localName,
            rssi: -58,
            advertisesNUS: false,
            ninebotAdvertisement: ev.advertisement,
            isConnectable: ev.isConnectable
        )
        XCTAssertTrue(eligibleDev.isNinebotCandidate)
        XCTAssertTrue(eligibleDev.supportsOneClickPairing)

        let unsupportedDev = BLEDiscoveredDevice(
            id: "dev-2",
            name: "Ninebot_V4",
            rssi: -60,
            advertisesNUS: true,
            ninebotAdvertisement: ncV4,
            isConnectable: true
        )
        XCTAssertTrue(unsupportedDev.isNinebotCandidate)
        XCTAssertFalse(unsupportedDev.supportsOneClickPairing)

        let unnamedDev = BLEDiscoveredDevice(
            id: "dev-3",
            name: "Ninebot BLE",
            rssi: -60,
            advertisesNUS: true,
            ninebotAdvertisement: tlvAdv,
            isConnectable: true
        )
        XCTAssertFalse(unnamedDev.supportsOneClickPairing)
    }

    // MARK: - 2. V2 Pairing Crypto Security Gates & Counter Transition

    func testV2PairingCryptoSecurityGatesAndRollingSerialTransition() throws {
        let cipher = NinebotV2SessionCipher()

        // Must reject 0x5C before pairing session activation
        XCTAssertThrowsError(try cipher.encryptSetPassword(bleBoard: 0x04, newKey: Self.vecNewKey32)) { err in
            XCTAssertEqual(err as? NinebotV2CryptoError, .invalidPairingState)
        }

        // Must reject 0x5C in an authenticated read-only session
        try cipher.activateAuthSession(bleKey: Self.vecNewKey32, authParam: Self.vecAuthParam)
        XCTAssertThrowsError(try cipher.encryptSetPassword(bleBoard: 0x04, newKey: Self.vecNewKey32)) { err in
            XCTAssertEqual(err as? NinebotV2CryptoError, .invalidPairingState)
        }

        // Activate pairing session cleanly
        cipher.configurePreComm(bleName: "Ninebot_Test")
        try cipher.activatePairingSession(bleName: "Ninebot_Test", authParam: Self.vecAuthParam)

        // Must reject forbidden non-BLE boards & non-32B keys
        for badBoard: UInt8 in [0x01, 0x09, 0x16, 0x23, 0x3E] {
            XCTAssertThrowsError(try cipher.encryptSetPassword(bleBoard: badBoard, newKey: Self.vecNewKey32)) { err in
                XCTAssertEqual(err as? NinebotV2CryptoError, .forbiddenPairingBoard(badBoard))
            }
        }
        XCTAssertThrowsError(try cipher.encryptSetPassword(bleBoard: 0x04, newKey: Data(repeating: 0x11, count: 16))) { err in
            XCTAssertEqual(err as? NinebotV2CryptoError, .invalidKeyLength(16))
        }

        // 0x5C starts at serial=2 and uses deriveKey(bleName, authParam)
        let setPwd = try cipher.encryptSetPassword(bleBoard: 0x04, newKey: Self.vecNewKey32)
        XCTAssertEqual(setPwd.counter, 2)
        XCTAssertEqual(setPwd.wire.count, 32 + 13)

        // Independent verifier decrypts 0x5C using deriveKey(bleName, authParam)
        let vehicleVerifier = NinebotV2SessionCipher()
        try vehicleVerifier.activatePairingSession(bleName: "Ninebot_Test", authParam: Self.vecAuthParam)
        let (decSetPwd, decCtr) = try vehicleVerifier.decryptFrame(setPwd.wire)
        XCTAssertEqual(decCtr, 2)
        XCTAssertEqual(decSetPwd[5], 0x5C)
        XCTAssertEqual(Data(decSetPwd.dropFirst(7)), Self.vecNewKey32)

        // Transition pairing -> auth preserves rolling serials (next frame = serial 3!)
        try cipher.transitionPairingToAuthSession(bleKey: Self.vecNewKey32, authParam: Self.vecAuthParam)
        try vehicleVerifier.transitionPairingToAuthSession(bleKey: Self.vecNewKey32, authParam: Self.vecAuthParam)
        let authFrame = try cipher.encryptAuth(bleBoard: 0x04, vehicleSN: Data(Self.vecSN.utf8))
        XCTAssertEqual(authFrame.counter, 3)

        let (decAuth, authCtr) = try vehicleVerifier.decryptFrame(authFrame.wire)
        XCTAssertEqual(authCtr, 3)
        XCTAssertEqual(decAuth[5], 0x5D)
        XCTAssertEqual(Data(decAuth.dropFirst(7)), Data(Self.vecSN.utf8))
    }

    // MARK: - 3. End-to-End One-Click Pairing + Immediate Telemetry Handshake

    func testEndToEndOneClickPairingAndImmediateTelemetryAuth() throws {
        let mixedBleName = "Ninebot_F90_ab"
        let transport = MockBLETransport()
        let vehicle = try MockNinebotV2VehicleResponder(
            sn: Self.vecSN,
            bleKeyHex: Self.vecOldKey16,
            bleName: mixedBleName
        )
        vehicle.preCommIndexToReturn = 0 // Unpaired vehicle
        vehicle.preCommExtraTrailingBytes = Data([0x00, 0xFF]) // Verify advSNLen bounds SN extraction
        vehicle.enablePairingSimulation = true
        vehicle.pairingReadyDelayProbes = 2
        vehicle.autoConfirmButtonAfterReadyProbes = nil // Require explicit P-button press!
        vehicle.setRegister(board: 0x01, register: 0x26, uint16LE: 365) // 36.5 km/h
        vehicle.attach(to: transport)

        let pairingSwitch = NinebotBLETransportSwitch(underlying: transport)
        pairingSwitch.setActiveMode(.pairing)

        let pairingClient = NinebotBLEPairingClient(
            transport: pairingSwitch.pairingPort,
            timing: makeFastTiming(),
            keyGenerator: { Self.vecNewKey32 }
        )
        pairingClient.connectedDeviceIDProvider = { "MOCK-UUID-9999" }

        var logs: [String] = []
        var readyCount = 0
        var pairedCreds: NinebotBLECredentials?
        let readyExp = expectation(description: "Scooter enters ready-for-P-button state")
        let doneExp = expectation(description: "One-click pairing succeeds")

        pairingClient.onLog = { logs.append($0) }
        pairingClient.onReadyForButtonPress = {
            readyCount += 1
            if readyCount == 1 {
                readyExp.fulfill()
            }
        }
        pairingClient.onPairingSucceeded = { creds in
            pairedCreds = creds
            doneExp.fulfill()
        }

        pairingClient.startPairing(target: NinebotBLEPairingTarget(
            deviceID: "INITIAL-UUID",
            bleName: mixedBleName,
            fallbackSN: nil,
            bleBoard: 0x04,
            advertisedSNLength: Self.vecSN.count
        ))

        wait(for: [readyExp], timeout: 3.0)
        XCTAssertTrue(pairingClient.state.isReadyForButtonPress)
        XCTAssertEqual(readyCount, 1)

        // Simulate owner pressing the scooter's physical P button!
        vehicle.triggerPButtonPress()

        wait(for: [doneExp], timeout: 3.0)
        pairingClient.syncBarrier()

        let creds = try XCTUnwrap(pairedCreds)
        XCTAssertEqual(creds.sn, Self.vecSN)
        XCTAssertEqual(creds.bleKeyHex, Self.vecNewKey32.ninebotHexString)
        XCTAssertEqual(creds.preferredPeripheralID, "MOCK-UUID-9999")
        XCTAssertEqual(creds.preferredDeviceName, mixedBleName)
        XCTAssertEqual(creds.advertisedSNLength, Self.vecSN.count)
        XCTAssertEqual(vehicle.committedPairingKey, Self.vecNewKey32)

        // Strictly zero secret key bytes or authParam bytes in logs!
        let joinedLogs = logs.joined(separator: "\n").lowercased()
        XCTAssertFalse(joinedLogs.contains(Self.vecNewKey32.ninebotHexString))
        XCTAssertFalse(joinedLogs.contains(Self.vecAuthParam.ninebotHexString))

        // Immediately switch to telemetry mode and authenticate with the freshly paired credentials!
        pairingSwitch.setActiveMode(.telemetry)
        vehicle.enablePairingSimulation = false
        let prevReqCount = vehicle.auditedRequests.count

        let telTiming = NinebotBLETelemetryClient.TimingConfig(
            authTimeoutSec: 1.0,
            requestTimeoutSec: 0.05,
            pollIntervalSec: 0.01
        )
        let telClient = NinebotBLETelemetryClient(transport: pairingSwitch.telemetryPort, timing: telTiming)
        let speedExp = expectation(description: "Telemetry authenticates with newly paired credentials")
        telClient.onTelemetryUpdated = { [weak telClient] snap in
            if let spd = snap.speedKmh, abs(spd - 36.5) < 0.01 {
                telClient?.onTelemetryUpdated = nil
                speedExp.fulfill()
            }
        }
        telClient.connect(credentials: creds, profile: .defaultTwoWheeler)
        wait(for: [speedExp], timeout: 3.0)
        telClient.disconnect()
        telClient.syncBarrier()

        // Telemetry session sent ZERO 0x5C frames
        let telRequests = vehicle.auditedRequests.dropFirst(prevReqCount)
        XCTAssertFalse(telRequests.isEmpty)
        XCTAssertFalse(telRequests.contains { $0.command == 0x5C })
    }

    // MARK: - 4. Early P-Button MAC Error & Unresponsive Pre-Ready Auto-Recovery

    func testPairingEarlyPButtonMacErrorAndUnresponsiveAutoRecovery() throws {
        // Part A: Bad MAC before ready (early P press) triggers auto-reconnect and succeeds
        let t1 = MockBLETransport()
        let v1 = try MockNinebotV2VehicleResponder(sn: Self.vecSN, bleKeyHex: Self.vecOldKey16)
        v1.enablePairingSimulation = true
        v1.corruptPreReadyPairingReplyCount = 1
        v1.autoConfirmButtonAfterReadyProbes = 1
        v1.attach(to: t1)

        let c1 = NinebotBLEPairingClient(
            transport: t1,
            timing: makeFastTiming(),
            keyGenerator: { Self.vecNewKey32 }
        )
        var sawReconnect1 = false
        let exp1 = expectation(description: "Recovers after pre-ready MAC failure")
        c1.onStateChanged = { st in
            if case .reconnecting = st { sawReconnect1 = true }
            if case .succeeded = st { exp1.fulfill() }
        }
        c1.startPairing(target: NinebotBLEPairingTarget(deviceID: "d1", bleName: Self.vecSN))
        wait(for: [exp1], timeout: 3.0)
        XCTAssertTrue(sawReconnect1)
        XCTAssertGreaterThanOrEqual(t1.connectCount, 2)

        // Part B: Unresponsive pre-ready probes exhaust maxPreReadyProbes -> auto-reconnects & succeeds
        let t2 = MockBLETransport()
        let v2 = try MockNinebotV2VehicleResponder(sn: Self.vecSN, bleKeyHex: Self.vecOldKey16)
        v2.enablePairingSimulation = true
        v2.dropAllPairingProbesForSessions = 1
        v2.autoConfirmButtonAfterReadyProbes = 1
        v2.attach(to: t2)

        let c2 = NinebotBLEPairingClient(
            transport: t2,
            timing: makeFastTiming(maxPreReadyProbes: 2),
            keyGenerator: { Self.vecNewKey32 }
        )
        var sawReconnect2 = false
        let exp2 = expectation(description: "Recovers after unresponsive pre-ready probes")
        c2.onStateChanged = { st in
            if case .reconnecting = st { sawReconnect2 = true }
            if case .succeeded = st { exp2.fulfill() }
        }
        c2.startPairing(target: NinebotBLEPairingTarget(deviceID: "d2", bleName: Self.vecSN))
        wait(for: [exp2], timeout: 3.0)
        XCTAssertTrue(sawReconnect2)
        XCTAssertGreaterThanOrEqual(t2.connectCount, 2)
    }

    // MARK: - 5. Transient Disconnect After 0x5C idx=1 Resumes Directly via 0x5B -> 0x5D

    func testPairingDisconnectAfterSetPwdAckRecoversDirectlyViaAuth() throws {
        let transport = MockBLETransport()
        let vehicle = try MockNinebotV2VehicleResponder(sn: Self.vecSN, bleKeyHex: Self.vecOldKey16)
        vehicle.enablePairingSimulation = true
        vehicle.autoConfirmButtonAfterReadyProbes = 1
        vehicle.disconnectAfterSetPwdAckOnce = true
        vehicle.attach(to: transport)

        let client = NinebotBLEPairingClient(
            transport: transport,
            timing: makeFastTiming(),
            keyGenerator: { Self.vecNewKey32 }
        )
        var readyCount = 0
        let exp = expectation(description: "Post-ack disconnect recovers via 0x5B -> 0x5D without re-pressing P")
        client.onReadyForButtonPress = { readyCount += 1 }
        client.onPairingSucceeded = { _ in exp.fulfill() }

        client.startPairing(target: NinebotBLEPairingTarget(deviceID: "d3", bleName: Self.vecSN))
        wait(for: [exp], timeout: 3.0)
        client.syncBarrier()

        // Connected twice (initial pairing + post-ack reconnect), but rider was only prompted ONCE!
        XCTAssertEqual(transport.connectCount, 2)
        XCTAssertEqual(readyCount, 1)
        // Session #2 had NO 0x5C command at all — went straight from 0x5B to 0x5D!
        let lastPreCommIndex = try XCTUnwrap(vehicle.auditedRequests.lastIndex { $0.command == 0x5B })
        let secondSessionRequests = vehicle.auditedRequests[(lastPreCommIndex + 1)...]
        XCTAssertFalse(secondSessionRequests.contains { $0.command == 0x5C })
        XCTAssertTrue(secondSessionRequests.contains { $0.command == 0x5D })
    }

    // MARK: - 6. Timeout, Cancellation & Zero Protocol Jargon in UI Strings

    func testPairingButtonTimeoutCancellationAndZeroProtocolJargonInUI() throws {
        // Part A: P-button timeout -> plain Chinese UI message with zero protocol terms
        let t1 = MockBLETransport()
        let v1 = try MockNinebotV2VehicleResponder(sn: Self.vecSN, bleKeyHex: Self.vecOldKey16)
        v1.enablePairingSimulation = true
        v1.autoConfirmButtonAfterReadyProbes = nil
        v1.attach(to: t1)

        var observedStates: [NinebotBLEPairingState] = []
        let failExp = expectation(description: "P-button timeout triggers failure")
        let c1 = NinebotBLEPairingClient(
            transport: t1,
            timing: makeFastTiming(buttonTimeout: 0.35),
            keyGenerator: { Self.vecNewKey32 }
        )
        c1.onStateChanged = { st in
            observedStates.append(st)
            if case .failed = st { failExp.fulfill() }
        }
        c1.startPairing(target: NinebotBLEPairingTarget(deviceID: "d4", bleName: Self.vecSN))
        wait(for: [failExp], timeout: 3.0)
        c1.syncBarrier()

        if case .failed(let msg) = c1.state {
            XCTAssertTrue(msg.contains("P 键"))
            XCTAssertTrue(msg.contains("超时"))
        } else {
            XCTFail("Expected .failed, got \(c1.state)")
        }
        for st in observedStates {
            let text = st.statusText
            for forbidden in Self.forbiddenUITerms {
                XCTAssertFalse(text.contains(forbidden), "UI text must not contain protocol term '\(forbidden)': \(text)")
            }
        }

        // Part B: User cancel during readyForButtonPress cleanly resets to .idle
        let t2 = MockBLETransport()
        let v2 = try MockNinebotV2VehicleResponder(sn: Self.vecSN, bleKeyHex: Self.vecOldKey16)
        v2.enablePairingSimulation = true
        v2.autoConfirmButtonAfterReadyProbes = nil
        v2.attach(to: t2)

        let readyExp = expectation(description: "Ready before cancel")
        var succeededCalled = false
        let c2 = NinebotBLEPairingClient(
            transport: t2,
            timing: makeFastTiming(buttonTimeout: 5.0),
            keyGenerator: { Self.vecNewKey32 }
        )
        c2.onReadyForButtonPress = { readyExp.fulfill() }
        c2.onPairingSucceeded = { _ in succeededCalled = true }
        c2.startPairing(target: NinebotBLEPairingTarget(deviceID: "d5", bleName: Self.vecSN))
        wait(for: [readyExp], timeout: 3.0)

        c2.cancelPairing()
        c2.syncBarrier()
        XCTAssertEqual(c2.state, .idle)
        XCTAssertFalse(succeededCalled)
        XCTAssertFalse(t2.isConnected)
    }

    // MARK: - 7. Transport Switch Isolation

    func testTransportSwitchIsolatesTelemetryAndPairing() {
        let underlying = MockBLETransport()
        let sw = NinebotBLETransportSwitch(underlying: underlying)

        var telEvents: [String] = []
        var pairEvents: [String] = []
        sw.telemetryPort.onConnected = { telEvents.append("connected") }
        sw.telemetryPort.onDisconnected = { _ in telEvents.append("disconnected") }
        sw.telemetryPort.onNotification = { _ in telEvents.append("notify") }
        sw.pairingPort.onConnected = { pairEvents.append("connected") }
        sw.pairingPort.onDisconnected = { _ in pairEvents.append("disconnected") }
        sw.pairingPort.onNotification = { _ in pairEvents.append("notify") }

        // Default mode = telemetry
        XCTAssertEqual(sw.activeMode, .telemetry)
        sw.pairingPort.connect(deviceID: "p", snHint: "SN")
        XCTAssertEqual(underlying.connectCount, 0) // Ignored while in telemetry mode!

        sw.telemetryPort.connect(deviceID: "t", snHint: "SN")
        underlying.simulateNotification(Data([0x01]))
        XCTAssertEqual(telEvents, ["connected", "notify"])
        XCTAssertTrue(pairEvents.isEmpty)

        // Switching to pairing disconnects telemetry WITHOUT leaking disconnect into pairingPort!
        sw.setActiveMode(.pairing)
        XCTAssertEqual(sw.activeMode, .pairing)
        XCTAssertEqual(telEvents, ["connected", "notify", "disconnected"])
        XCTAssertTrue(pairEvents.isEmpty)

        // Pairing port now owns connect & notifications; telemetry port writes are ignored
        sw.telemetryPort.writeWithoutResponse(Data([0xAA]))
        XCTAssertTrue(underlying.writtenFrames.isEmpty)

        sw.pairingPort.connect(deviceID: "p", snHint: "SN")
        sw.pairingPort.writeWithoutResponse(Data([0xBB]))
        underlying.simulateNotification(Data([0x02]))
        XCTAssertEqual(underlying.writtenFrames, [Data([0xBB])])
        XCTAssertEqual(pairEvents, ["connected", "notify"])
        XCTAssertEqual(telEvents, ["connected", "notify", "disconnected"])
    }

    // MARK: - 8. Credential Priority Resolver & Dual-Slot Store Isolation

    func testCredentialPriorityResolverAndDualSlotStoreIsolation() throws {
        let manual = NinebotBLECredentials(sn: Self.vecSN, bleKeyHex: Self.vecOldKey16)
        let paired = NinebotBLECredentials(sn: Self.vecSN, bleKeyHex: Self.vecNewKey32.ninebotHexString)

        // Both present -> manualOffline MUST precede oneClickPaired
        let both = NinebotBLECredentialPriorityResolver.orderedCandidates(manual: manual, paired: paired)
        XCTAssertEqual(both.map(\.source), [.manualOffline, .oneClickPaired])
        XCTAssertEqual(both[0].credentials, manual)
        XCTAssertEqual(both[1].credentials, paired)
        XCTAssertEqual(NinebotBLECredentialPriorityResolver.primaryCandidate(manual: manual, paired: paired)?.source, .manualOffline)

        // Identical (sn, bleKeyHex) -> deduplicated to manualOffline only
        let dupPaired = NinebotBLECredentials(sn: Self.vecSN, bleKeyHex: Self.vecOldKey16)
        let dedup = NinebotBLECredentialPriorityResolver.orderedCandidates(manual: manual, paired: dupPaired)
        XCTAssertEqual(dedup.map(\.source), [.manualOffline])

        // Only paired -> [oneClickPaired]
        let pairedOnly = NinebotBLECredentialPriorityResolver.orderedCandidates(manual: nil, paired: paired)
        XCTAssertEqual(pairedOnly.map(\.source), [.oneClickPaired])

        // Unconfigured manual ignored -> [oneClickPaired]
        let invalidManual = NinebotBLECredentials(sn: "AB", bleKeyHex: "1234")
        let fallbackOnly = NinebotBLECredentialPriorityResolver.orderedCandidates(manual: invalidManual, paired: paired)
        XCTAssertEqual(fallbackOnly.map(\.source), [.oneClickPaired])

        // Dual-slot store isolation (deleting paired never touches manual, and vice versa)
        let store = InMemoryNinebotCredentialStore()
        try store.saveCredentials(manual)
        try store.savePairedCredentials(paired)
        XCTAssertEqual(try store.loadCredentials(), manual)
        XCTAssertEqual(try store.loadPairedCredentials(), paired)

        try store.deletePairedCredentials()
        XCTAssertEqual(try store.loadCredentials(), manual)
        XCTAssertNil(try store.loadPairedCredentials())

        try store.savePairedCredentials(paired)
        try store.deleteCredentials()
        XCTAssertNil(try store.loadCredentials())
        XCTAssertEqual(try store.loadPairedCredentials(), paired)
    }

    // MARK: - 9. Offline-First Telemetry Priority & Automatic Fallback to Paired Key

    func testTelemetryClientOfflineFirstPriorityAndPairedFallback() throws {
        let offlineCreds = NinebotBLECredentials(sn: Self.vecSN, bleKeyHex: Self.vecOldKey16)
        let pairedCreds = NinebotBLECredentials(sn: Self.vecSN, bleKeyHex: Self.vecNewKey32.ninebotHexString)
        let candidates = NinebotBLECredentialPriorityResolver.orderedCandidates(manual: offlineCreds, paired: pairedCreds)
        let fastTelemetryTiming = NinebotBLETelemetryClient.TimingConfig(
            authTimeoutSec: 0.25,
            requestTimeoutSec: 0.25,
            pollIntervalSec: 0.02,
            reconnectBaseDelaySec: 0.05,
            reconnectMaxDelaySec: 0.2
        )

        // Case A: Bike holds offline key -> offline authenticates immediately on attempt 1
        do {
            let transport = MockBLETransport()
            let vehicle = try MockNinebotV2VehicleResponder(sn: Self.vecSN, bleKeyHex: Self.vecOldKey16)
            vehicle.setRegister(board: 0x01, register: 0x26, uint16LE: 420)
            vehicle.attach(to: transport)

            let client = NinebotBLETelemetryClient(transport: transport, timing: fastTelemetryTiming)
            let connectedExp = expectation(description: "Offline key connects first")
            client.onStateChanged = { st in
                if st.isConnected { connectedExp.fulfill() }
            }
            client.connect(candidates: candidates, profile: .defaultTwoWheeler)
            wait(for: [connectedExp], timeout: 3.0)
            client.syncBarrier()

            XCTAssertEqual(transport.connectCount, 1)
            XCTAssertEqual(client.activeCredentialSource, .manualOffline)
            XCTAssertTrue(vehicle.auditedRequests.allSatisfy { $0.command != 0x5C })
            client.disconnect()
            client.syncBarrier()
            XCTAssertNil(client.activeCredentialSource)
        }

        // Case B: Bike holds paired key (offline rejected) -> tries offline first, then auto-falls back to paired key
        do {
            let transport = MockBLETransport()
            let vehicle = try MockNinebotV2VehicleResponder(sn: Self.vecSN, bleKeyHex: Self.vecNewKey32.ninebotHexString)
            vehicle.setRegister(board: 0x01, register: 0x26, uint16LE: 515)
            vehicle.attach(to: transport)

            let client = NinebotBLETelemetryClient(transport: transport, timing: fastTelemetryTiming)
            var observedSources: [NinebotBLECredentialSource] = []
            let sourceLock = NSLock()
            let connectedExp = expectation(description: "Falls back to paired key")
            client.onActiveCredentialSourceChanged = { src in
                if let src {
                    sourceLock.withLock { observedSources.append(src) }
                }
            }
            client.onStateChanged = { st in
                if st.isConnected { connectedExp.fulfill() }
            }
            client.connect(candidates: candidates, profile: .defaultTwoWheeler)
            wait(for: [connectedExp], timeout: 4.0)
            client.syncBarrier()

            XCTAssertEqual(sourceLock.withLock { observedSources }, [.manualOffline, .oneClickPaired])
            XCTAssertEqual(client.activeCredentialSource, .oneClickPaired)
            XCTAssertGreaterThanOrEqual(transport.connectCount, 2)
            XCTAssertTrue(vehicle.auditedRequests.allSatisfy { $0.command != 0x5C })
            client.disconnect()
            client.syncBarrier()
        }

        // Case C: Bike holds neither key -> tries offline, falls back to paired, then halts cleanly with .keyInvalid
        do {
            let thirdKey = String(repeating: "7c", count: 16)
            let transport = MockBLETransport()
            let vehicle = try MockNinebotV2VehicleResponder(sn: Self.vecSN, bleKeyHex: thirdKey)
            vehicle.attach(to: transport)

            let client = NinebotBLETelemetryClient(transport: transport, timing: fastTelemetryTiming)
            var observedSources: [NinebotBLECredentialSource] = []
            let sourceLock = NSLock()
            let invalidExp = expectation(description: "Both candidates exhausted")
            client.onActiveCredentialSourceChanged = { src in
                if let src {
                    sourceLock.withLock { observedSources.append(src) }
                }
            }
            client.onStateChanged = { st in
                if case .keyInvalid = st { invalidExp.fulfill() }
            }
            client.connect(candidates: candidates, profile: .defaultTwoWheeler)
            wait(for: [invalidExp], timeout: 4.0)
            client.syncBarrier()

            XCTAssertEqual(sourceLock.withLock { observedSources }, [.manualOffline, .oneClickPaired])
            XCTAssertNil(client.activeCredentialSource)
            if case .keyInvalid(let msg) = client.state {
                XCTAssertTrue(msg.contains("不匹配"))
                for forbidden in Self.forbiddenUITerms {
                    XCTAssertFalse(msg.contains(forbidden), "KeyInvalid message must not contain '\(forbidden)': \(msg)")
                }
            } else {
                XCTFail("Expected .keyInvalid, got \(client.state)")
            }
            let connectsAtStop = transport.connectCount
            Thread.sleep(forTimeInterval: 0.2)
            XCTAssertEqual(transport.connectCount, connectsAtStop, "Must stop auto-reconnect after all candidates exhausted")
        }
    }

    // MARK: - 10. Paired Credential Persistence Guard & Terminal State Cleanup

    private final class FailingPairedSaveCredentialStore: NinebotCredentialStoreProtocol {
        let base = InMemoryNinebotCredentialStore()
        var failPairedSave: Bool = false

        struct MockKeychainLockedError: LocalizedError {
            var errorDescription: String? { "errSecInteractionNotAllowed (-25308)" }
        }

        func loadCredentials() throws -> NinebotBLECredentials? { try base.loadCredentials() }
        func saveCredentials(_ credentials: NinebotBLECredentials) throws { try base.saveCredentials(credentials) }
        func deleteCredentials() throws { try base.deleteCredentials() }
        func loadPairedCredentials() throws -> NinebotBLECredentials? { try base.loadPairedCredentials() }
        func savePairedCredentials(_ credentials: NinebotBLECredentials) throws {
            if failPairedSave {
                throw MockKeychainLockedError()
            }
            try base.savePairedCredentials(credentials)
        }
        func deletePairedCredentials() throws { try base.deletePairedCredentials() }
        func loadProfile() throws -> NinebotVehicleProfile? { try base.loadProfile() }
        func saveProfile(_ profile: NinebotVehicleProfile) throws { try base.saveProfile(profile) }
    }

    func testPairedCredentialPersistenceGuardsFailureAndTerminalClear() throws {
        let store = FailingPairedSaveCredentialStore()
        let manual = NinebotBLECredentials(sn: Self.vecSN, bleKeyHex: Self.vecOldKey16)
        let oldPaired = NinebotBLECredentials(sn: Self.vecSN, bleKeyHex: String(repeating: "22", count: 32))
        let newSameBike = NinebotBLECredentials(sn: Self.vecSN, bleKeyHex: Self.vecNewKey32.ninebotHexString)
        let otherBike = NinebotBLECredentials(sn: "N2GTR2500B9999", bleKeyHex: String(repeating: "33", count: 32))

        try store.saveCredentials(manual)
        try store.savePairedCredentials(oldPaired)

        // 1. Keychain/Keystore write failure preserves both existing paired and manual credentials
        store.failPairedSave = true
        let failMsg = "车辆已确认配对，但 iPhone 未能将蓝牙凭证存入钥匙串。请解锁 iPhone 后重新配对。"
        let failed = NinebotBLEPairingPersistence.commitPairedCredentials(
            otherBike,
            previousPaired: oldPaired,
            to: store,
            platformFailureMessage: failMsg
        )
        if case .failed(let userMessage, let detail) = failed {
            XCTAssertEqual(userMessage, failMsg)
            XCTAssertTrue(detail.contains("-25308"))
            for forbidden in Self.forbiddenUITerms {
                XCTAssertFalse(userMessage.contains(forbidden))
            }
        } else {
            XCTFail("Expected persistence failure, got \(failed)")
        }
        XCTAssertEqual(try store.loadPairedCredentials(), oldPaired)
        XCTAssertEqual(try store.loadCredentials(), manual)

        // 2. Same-vehicle re-pair succeeds with switchedVehicle == false
        store.failPairedSave = false
        let sameSaved = NinebotBLEPairingPersistence.commitPairedCredentials(
            newSameBike,
            previousPaired: oldPaired,
            to: store,
            platformFailureMessage: failMsg
        )
        XCTAssertEqual(sameSaved, .saved(credentials: newSameBike, switchedVehicle: false))
        XCTAssertEqual(try store.loadPairedCredentials(), newSameBike)

        // 3. Different-vehicle pair succeeds with switchedVehicle == true
        let switchedSaved = NinebotBLEPairingPersistence.commitPairedCredentials(
            otherBike,
            previousPaired: newSameBike,
            to: store,
            platformFailureMessage: failMsg
        )
        XCTAssertEqual(switchedSaved, .saved(credentials: otherBike, switchedVehicle: true))
        XCTAssertEqual(try store.loadPairedCredentials(), otherBike)

        // 4. Terminal .succeeded state clears synchronously via clearTerminalState() so stale credentials never linger
        let transport = MockBLETransport()
        let vehicle = try MockNinebotV2VehicleResponder(sn: Self.vecSN, bleKeyHex: Self.vecOldKey16)
        vehicle.enablePairingSimulation = true
        vehicle.autoConfirmButtonAfterReadyProbes = 1
        vehicle.attach(to: transport)

        let client = NinebotBLEPairingClient(
            transport: transport,
            timing: makeFastTiming(),
            keyGenerator: { Self.vecNewKey32 }
        )
        let doneExp = expectation(description: "Pairing succeeded")
        client.onPairingSucceeded = { _ in doneExp.fulfill() }
        client.startPairing(target: NinebotBLEPairingTarget(deviceID: "d-persist", bleName: Self.vecSN))
        wait(for: [doneExp], timeout: 3.0)
        if case .succeeded = client.state {
            // expected
        } else {
            XCTFail("Expected .succeeded, got \(client.state)")
        }
        client.clearTerminalState()
        XCTAssertEqual(client.state, .idle, "clearTerminalState must immediately clear terminal credentials")
        client.syncBarrier()
        XCTAssertEqual(client.state, .idle)
    }

    // MARK: - 11. Manual Offline 16-Byte Short-Frame Handshake, Same-Link Fallback & Dual-Slot Priority

    func testRetriesSilentV2FallbackOnFreshLink() throws {
        let manual = NinebotBLECredentials.manualOffline(sn: Self.vecSN, bleKeyHex: Self.vecOldKey16)
        let transport = MockBLETransport()
        let short = try MockNinebotShortFrameVehicleResponder(sn: manual.sn, bleKeyHex: manual.bleKeyHex)
        short.keyStateToReturn = 3
        short.includeTLV18InResponse = false
        let v2 = try MockNinebotV2VehicleResponder(sn: manual.sn, bleKeyHex: manual.bleKeyHex)
        short.attach(to: transport, fallbackV2Responder: v2)
        let respond = try XCTUnwrap(transport.onWriteHook)
        var probedLink = 0
        var ignoredWrites = 0
        transport.onWriteHook = { frame in
            // The vehicle ignores V2 for the rest of a link after rejecting the short probe.
            if probedLink == transport.connectCount {
                ignoredWrites += 1
                return
            }
            let before = short.auditedRequests.count
            respond(frame)
            if short.auditedRequests.count > before, short.auditedRequests.last?.isShortHandshake == true {
                probedLink = transport.connectCount
            }
        }

        let timing = NinebotBLETelemetryClient.TimingConfig(authTimeoutSec: 0.15, reconnectBaseDelaySec: 0.05)
        let client = NinebotBLETelemetryClient(transport: transport, timing: timing)
        defer {
            client.disconnect()
            client.syncBarrier()
        }
        var resolvedOnLinks: [Int] = []
        client.onCredentialProtocolResolved = { source, kind in
            XCTAssertEqual(source, .manualOffline)
            XCTAssertEqual(kind, .v2Auth)
            resolvedOnLinks.append(transport.connectCount)
        }
        let connected = expectation(description: "V2 authenticated on a fresh link")
        client.onStateChanged = { if $0.isConnected { connected.fulfill() } }
        client.connect(credentials: manual, profile: .defaultTwoWheeler)
        wait(for: [connected], timeout: 3)
        client.syncBarrier()

        XCTAssertEqual(transport.connectCount, 2)
        XCTAssertEqual(probedLink, 1)
        XCTAssertEqual(ignoredWrites, 1)
        XCTAssertEqual(v2.auditedRequests.filter(\.isHandshake).map(\.command), [0x5B, 0x5D])

        let reconnected = expectation(description: "Reconnected using the verified V2 protocol")
        client.onStateChanged = { if $0.isConnected { reconnected.fulfill() } }
        transport.simulateUnexpectedDisconnect()
        wait(for: [reconnected], timeout: 3)
        client.syncBarrier()
        XCTAssertEqual(transport.connectCount, 3)
        XCTAssertEqual(probedLink, 1)
        XCTAssertEqual(v2.auditedRequests.filter(\.isHandshake).map(\.command), [0x5B, 0x5D, 0x5B, 0x5D])
        XCTAssertEqual(resolvedOnLinks, [2])
    }

    func testUnconfirmedV2RetryReturnsToShortFrame() throws {
        func check(rejectShort: Bool, refreshWindow: Double? = nil, shortRecoversOnLink: Int) throws {
            let manual = NinebotBLECredentials.manualOffline(
                sn: Self.vecSN, bleKeyHex: Self.vecOldKey16, refreshWindowMinutes: refreshWindow
            )
            let transport = MockBLETransport()
            let short = try MockNinebotShortFrameVehicleResponder(sn: manual.sn, bleKeyHex: manual.bleKeyHex)
            short.attach(to: transport) // V2 remains silent on every link.
            let timing = NinebotBLETelemetryClient.TimingConfig(authTimeoutSec: 0.15, reconnectBaseDelaySec: 0.05)
            let client = NinebotBLETelemetryClient(transport: transport, timing: timing)
            defer {
                client.disconnect()
                client.syncBarrier()
            }
            let onConnected = transport.onConnected
            transport.onConnected = {
                let recovering = transport.connectCount >= shortRecoversOnLink
                short.keyStateToReturn = recovering ? 0 : 3
                short.dropAllShortHandshakes = !recovering && !rejectShort
                onConnected?()
            }
            client.onCredentialProtocolResolved = { _, _ in XCTFail("Unconfirmed V2 was persisted") }
            let connected = expectation(description: "Short-frame authentication recovers")
            client.onStateChanged = { if $0.isConnected { connected.fulfill() } }
            client.connect(credentials: manual, profile: .defaultTwoWheeler)
            wait(for: [connected], timeout: 3)
            client.syncBarrier()
            XCTAssertEqual(transport.connectCount, shortRecoversOnLink)
            XCTAssertEqual(short.auditedRequests.filter(\.isShortHandshake).count, 2)
            XCTAssertEqual(client.activeProtocolKind, .shortFrameAuth)
        }

        try check(rejectShort: true, shortRecoversOnLink: 3)
        try check(rejectShort: false, shortRecoversOnLink: 2)
        try check(rejectShort: true, refreshWindow: 5, shortRecoversOnLink: 2)
    }

    func testManualOfflineShortFrameHandshakeAndSameLinkV2Fallback() throws {
        let shortKeyHex = "11223344556677889900aabbccddeeff"
        let v2KeyHex16 = "fedcba98765432100123456789abcdef"
        let v2KeyHex32 = Self.vecNewKey32.ninebotHexString

        // 1. Slot tagging: 32-HEX + standard SN -> .shortFrameAuth; 64-HEX -> .v2Auth; short SN -> .v2Auth
        let manual16 = NinebotBLECredentials.manualOffline(sn: Self.vecSN, bleKeyHex: shortKeyHex)
        let manual32 = NinebotBLECredentials.manualOffline(sn: Self.vecSN, bleKeyHex: v2KeyHex32)
        let shortSNManual = NinebotBLECredentials.manualOffline(sn: "NB01", bleKeyHex: shortKeyHex)
        XCTAssertEqual(manual16.protocolKind, .shortFrameAuth)
        XCTAssertTrue(manual16.isConfigured)
        XCTAssertEqual(manual32.protocolKind, .v2Auth)
        XCTAssertEqual(shortSNManual.protocolKind, .v2Auth)

        let fastTiming = NinebotBLETelemetryClient.TimingConfig(
            authTimeoutSec: 0.15,
            requestTimeoutSec: 0.20,
            pollIntervalSec: 0.02,
            reconnectBaseDelaySec: 0.05,
            reconnectMaxDelaySec: 0.20
        )

        // 2. Direct short-frame (`0x60/0x05 -> 0x60/0x06`) connect + SN-bound telemetry + TFT 0x71 & 0x06/0xF7 + log sanitization
        do {
            let transport = MockBLETransport()
            let responder = try MockNinebotShortFrameVehicleResponder(sn: Self.vecSN, bleKeyHex: shortKeyHex)
            responder.splitHandshakeIntoChunks = 3
            responder.setRegister(board: 0x01, register: 0x26, uint16LE: 368) // 36.8 km/h
            responder.setRegister(board: 0x01, register: 0xBD, int16LE: 720)  // 720 W
            responder.attach(to: transport)

            let client = NinebotBLETelemetryClient(transport: transport, timing: fastTiming)
            client.configureTFTProjection(enabled: true, mode: .simpleNavi)
            client.configureTFTNaviTheme(.nightWhite)

            var logs: [String] = []
            let logLock = NSLock()
            client.onLog = { msg in logLock.withLock { logs.append(msg) } }

            let speedExp = expectation(description: "Short-frame telemetry speed read")
            var fulfilled = false
            client.onTelemetryUpdated = { snap in
                if !fulfilled, let spd = snap.speedKmh, abs(spd - 36.8) < 0.05 {
                    fulfilled = true
                    speedExp.fulfill()
                }
            }
            client.connect(credentials: manual16, profile: .defaultTwoWheeler)
            wait(for: [speedExp], timeout: 3.0)
            client.requestTFTProjectionStart()
            Thread.sleep(forTimeInterval: 0.12)
            client.syncBarrier()

            XCTAssertEqual(transport.connectCount, 1)
            XCTAssertEqual(client.activeProtocolKind, .shortFrameAuth)
            XCTAssertTrue(responder.auditedRequests.contains { $0.isShortHandshake && $0.command == 0x60 && $0.register == 0x05 })
            XCTAssertTrue(responder.auditedRequests.contains { !$0.isShortHandshake && $0.command == 0x71 && $0.register == 0x00 })
            XCTAssertTrue(responder.auditedRequests.contains { !$0.isShortHandshake && $0.command == 0x06 && $0.register == 0xF7 })
            XCTAssertFalse(responder.auditedRequests.contains { $0.command == 0x5C })
            let combinedLogs = logLock.withLock { logs.joined(separator: "\n") }
            XCTAssertFalse(combinedLogs.lowercased().contains(shortKeyHex), "Logs must never leak raw offline key")

            client.disconnect()
            client.syncBarrier()
        }

        // 3a. User pastes 32-HEX V2 key into manual slot on dual-stack firmware -> 0x60/0x06 rejects, same-link 0x5B/0x5D succeeds & resolves .v2Auth
        do {
            let transport = MockBLETransport()
            let shortResponder = try MockNinebotShortFrameVehicleResponder(sn: Self.vecSN, bleKeyHex: shortKeyHex)
            let v2Responder = try MockNinebotV2VehicleResponder(sn: Self.vecSN, bleKeyHex: v2KeyHex16)
            v2Responder.setRegister(board: 0x01, register: 0x26, uint16LE: 285)
            shortResponder.attach(to: transport, fallbackV2Responder: v2Responder)

            let manualV2As16 = NinebotBLECredentials.manualOffline(sn: Self.vecSN, bleKeyHex: v2KeyHex16)
            XCTAssertEqual(manualV2As16.protocolKind, .shortFrameAuth)

            let client = NinebotBLETelemetryClient(transport: transport, timing: fastTiming)
            var resolvedProto: (NinebotBLECredentialSource, NinebotBLEProtocolKind)?
            let connectedExp = expectation(description: "Same-link V2 fallback on dual-stack")
            client.onCredentialProtocolResolved = { src, kind in
                resolvedProto = (src, kind)
            }
            client.onStateChanged = { st in
                if st.isConnected { connectedExp.fulfill() }
            }
            client.connect(credentials: manualV2As16, profile: .defaultTwoWheeler)
            wait(for: [connectedExp], timeout: 3.0)
            client.syncBarrier()

            XCTAssertEqual(transport.connectCount, 1, "Fallback to 0x5B/0x5D must happen on the same BLE link without disconnecting")
            XCTAssertEqual(client.activeProtocolKind, .v2Auth)
            XCTAssertEqual(resolvedProto?.0, .manualOffline)
            XCTAssertEqual(resolvedProto?.1, .v2Auth)
            client.disconnect()
            client.syncBarrier()
        }

        // 3b. User pastes 32-HEX V2 key into manual slot on V2-only firmware (drops 0x60/0x05) -> timeout falls back on same link & resolves .v2Auth
        do {
            let transport = MockBLETransport()
            let v2Only = try MockNinebotV2VehicleResponder(sn: Self.vecSN, bleKeyHex: v2KeyHex16)
            v2Only.setRegister(board: 0x01, register: 0x26, uint16LE: 310)
            v2Only.attach(to: transport)

            let manualV2As16 = NinebotBLECredentials.manualOffline(sn: Self.vecSN, bleKeyHex: v2KeyHex16)
            let client = NinebotBLETelemetryClient(transport: transport, timing: fastTiming)
            var resolvedKind: NinebotBLEProtocolKind?
            let connectedExp = expectation(description: "Same-link V2 fallback after short-frame timeout")
            client.onCredentialProtocolResolved = { _, kind in resolvedKind = kind }
            client.onStateChanged = { st in
                if st.isConnected { connectedExp.fulfill() }
            }
            client.connect(credentials: manualV2As16, profile: .defaultTwoWheeler)
            wait(for: [connectedExp], timeout: 3.0)
            client.syncBarrier()

            XCTAssertEqual(transport.connectCount, 1)
            XCTAssertEqual(resolvedKind, .v2Auth)
            client.disconnect()
            client.syncBarrier()
        }

        // 4. Packet-loss immunity: single dropped 0x60/0x05 on an unpaired V2-slot vehicle retries cleanly and connects
        do {
            let transport = MockBLETransport()
            let shortResponder = try MockNinebotShortFrameVehicleResponder(sn: Self.vecSN, bleKeyHex: shortKeyHex)
            shortResponder.dropShortHandshakeCount = 1
            let unpairedV2 = try MockNinebotV2VehicleResponder(sn: Self.vecSN, bleKeyHex: v2KeyHex16)
            unpairedV2.preCommIndexToReturn = 0
            shortResponder.attach(to: transport, fallbackV2Responder: unpairedV2)

            let client = NinebotBLETelemetryClient(transport: transport, timing: fastTiming)
            var sawKeyInvalid = false
            let connectedExp = expectation(description: "Recovers from single dropped 0x60/0x05")
            client.onStateChanged = { st in
                if case .keyInvalid = st { sawKeyInvalid = true }
                if st.isConnected { connectedExp.fulfill() }
            }
            client.connect(credentials: manual16, profile: .defaultTwoWheeler)
            wait(for: [connectedExp], timeout: 3.0)
            client.syncBarrier()

            XCTAssertFalse(sawKeyInvalid, "Transient 0x60/0x05 packet loss must not trigger false .keyInvalid")
            XCTAssertEqual(client.activeProtocolKind, .shortFrameAuth)
            client.disconnect()
            client.syncBarrier()
        }

        // 5. Expired manual short-frame key falls back to oneClickPaired slot; and halts cleanly without jargon if standalone
        do {
            let transport = MockBLETransport()
            let expiredShort = try MockNinebotShortFrameVehicleResponder(sn: Self.vecSN, bleKeyHex: shortKeyHex)
            expiredShort.keyStateToReturn = 2
            let pairedV2 = try MockNinebotV2VehicleResponder(sn: Self.vecSN, bleKeyHex: v2KeyHex32)
            expiredShort.attach(to: transport, fallbackV2Responder: pairedV2)

            let pairedCreds = NinebotBLECredentials(sn: Self.vecSN, bleKeyHex: v2KeyHex32)
            let candidates = NinebotBLECredentialPriorityResolver.orderedCandidates(manual: manual16, paired: pairedCreds)
            let client = NinebotBLETelemetryClient(transport: transport, timing: fastTiming)
            let connectedExp = expectation(description: "Expired manual falls back to paired V2")
            client.onStateChanged = { st in
                if st.isConnected { connectedExp.fulfill() }
            }
            client.connect(candidates: candidates, profile: .defaultTwoWheeler)
            wait(for: [connectedExp], timeout: 3.0)
            client.syncBarrier()

            XCTAssertEqual(client.activeCredentialSource, .oneClickPaired)
            XCTAssertEqual(client.activeProtocolKind, .v2Auth)
            client.disconnect()
            client.syncBarrier()

            // Standalone expired manual credential halts with clean message
            let soloTransport = MockBLETransport()
            let soloShort = try MockNinebotShortFrameVehicleResponder(sn: Self.vecSN, bleKeyHex: shortKeyHex)
            soloShort.keyStateToReturn = 2
            let soloUnpaired = try MockNinebotV2VehicleResponder(sn: Self.vecSN, bleKeyHex: v2KeyHex16)
            soloUnpaired.preCommIndexToReturn = 0
            soloShort.attach(to: soloTransport, fallbackV2Responder: soloUnpaired)

            let soloClient = NinebotBLETelemetryClient(transport: soloTransport, timing: fastTiming)
            let invalidExp = expectation(description: "Standalone expired manual halts with .keyInvalid")
            soloClient.onStateChanged = { st in
                if case .keyInvalid = st { invalidExp.fulfill() }
            }
            soloClient.connect(credentials: manual16, profile: .defaultTwoWheeler)
            wait(for: [invalidExp], timeout: 3.0)
            soloClient.syncBarrier()

            if case .keyInvalid(let msg) = soloClient.state {
                XCTAssertTrue(msg.contains("过期"))
                for forbidden in Self.forbiddenUITerms {
                    XCTAssertFalse(msg.contains(forbidden), "Message must not contain '\(forbidden)': \(msg)")
                }
            } else {
                XCTFail("Expected .keyInvalid, got \(soloClient.state)")
            }
        }
    }

    func testStructuredManualCredentialPayloadAndLocalExpiryFallback() throws {
        let kKey = String(bytes: [0x61, 0x70, 0x70, 0x45, 0x6E, 0x63], encoding: .utf8)!
        let kIssued = String(bytes: [0x65, 0x66, 0x54, 0x69, 0x6D, 0x65, 0x73, 0x74, 0x61, 0x6D, 0x70], encoding: .utf8)!
        let kValidity = String(bytes: [0x65, 0x78, 0x54, 0x69, 0x6D, 0x65], encoding: .utf8)!
        let kRefresh = String(bytes: [0x72, 0x65, 0x54, 0x69, 0x6D, 0x65], encoding: .utf8)!
        let sampleHex = "11223344556677889900aabbccddeeff"

        let nestedJSON = """
        {"code":0,"data":{"\(kKey)":"\(sampleHex.uppercased())","\(kIssued)":1800000000000,"\(kValidity)":43200,"\(kRefresh)":1440,"sn":"n4gsd2412a0099"}}
        """
        let parsed = try NinebotBLECredentialParser.parseManualCredentialInput(nestedJSON)
        XCTAssertTrue(parsed.wasStructuredPayload)
        XCTAssertEqual(parsed.bleKeyHex, sampleHex)
        XCTAssertEqual(parsed.extractedSN, "N4GSD2412A0099")
        XCTAssertEqual(parsed.issuedAtEpochSec ?? 0, 1_800_000_000.0, accuracy: 0.001)
        XCTAssertEqual(parsed.validityDurationRaw, 43200)
        XCTAssertEqual(parsed.refreshWindowMinutes, 1440)

        let creds = NinebotBLECredentials.manualOffline(
            sn: parsed.extractedSN ?? "",
            bleKeyHex: parsed.bleKeyHex,
            issuedAtEpochSec: parsed.issuedAtEpochSec,
            validityDurationRaw: parsed.validityDurationRaw,
            refreshWindowMinutes: parsed.refreshWindowMinutes
        )
        XCTAssertEqual(creds.protocolKind, .shortFrameAuth)
        let activeNow = Date(timeIntervalSince1970: 1_800_086_400) // +1 day (29 days remaining)
        XCTAssertFalse(creds.isExpired(relativeTo: activeNow))
        XCTAssertEqual(creds.daysUntilExpiry(relativeTo: activeNow), 29)
        XCTAssertTrue(creds.authorizationStatusSummary(relativeTo: activeNow).contains("29"))

        let expiredNow = Date(timeIntervalSince1970: 1_803_000_000)
        XCTAssertTrue(creds.isExpired(relativeTo: expiredNow))
        XCTAssertEqual(creds.authorizationStatusSummary(relativeTo: expiredNow), "已过期")

        // Unrecognized JSON object keys or truncated JSON must throw cleanly
        XCTAssertThrowsError(try NinebotBLECredentialParser.parseManualCredentialInput(#"{"key":"11223344556677889900aabbccddeeff"}"#)) { err in
            XCTAssertEqual(err as? NinebotBLEConfigError, .missingKeyInPayload)
        }
        XCTAssertThrowsError(try NinebotBLECredentialParser.parseManualCredentialInput(#"{"data":{"broken""#)) { err in
            XCTAssertEqual(err as? NinebotBLEConfigError, .malformedCredentialPayload)
        }

        // Locally expired manual JSON credential skips radio when standalone, and falls back to oneClickPaired when present
        let pastCreds = NinebotBLECredentials.manualOffline(
            sn: Self.vecSN,
            bleKeyHex: sampleHex,
            issuedAtEpochSec: 1_700_000_000,
            validityDurationRaw: 60
        )
        let soloTransport = MockBLETransport()
        let soloClient = NinebotBLETelemetryClient(transport: soloTransport)
        let invalidExp = expectation(description: "Locally expired standalone halts immediately")
        soloClient.onStateChanged = { st in
            if case .keyInvalid = st { invalidExp.fulfill() }
        }
        soloClient.connect(credentials: pastCreds, profile: .defaultTwoWheeler)
        wait(for: [invalidExp], timeout: 1.5)
        soloClient.syncBarrier()
        XCTAssertEqual(soloTransport.connectCount, 0)

        let fallbackTransport = MockBLETransport()
        let v2KeyHex = Self.vecNewKey32.ninebotHexString
        let pairedV2 = try MockNinebotV2VehicleResponder(sn: Self.vecSN, bleKeyHex: v2KeyHex)
        pairedV2.attach(to: fallbackTransport)
        let pairedCreds = NinebotBLECredentials(sn: Self.vecSN, bleKeyHex: v2KeyHex)
        let candidates = NinebotBLECredentialPriorityResolver.orderedCandidates(manual: pastCreds, paired: pairedCreds)
        let fallbackClient = NinebotBLETelemetryClient(transport: fallbackTransport)
        let connectedExp = expectation(description: "Locally expired manual skips directly to paired V2")
        fallbackClient.onStateChanged = { st in
            if st.isConnected { connectedExp.fulfill() }
        }
        fallbackClient.connect(candidates: candidates, profile: .defaultTwoWheeler)
        wait(for: [connectedExp], timeout: 2.0)
        fallbackClient.syncBarrier()
        XCTAssertEqual(fallbackTransport.connectCount, 1)
        XCTAssertEqual(fallbackClient.activeCredentialSource, .oneClickPaired)
        fallbackClient.disconnect()
        fallbackClient.syncBarrier()
    }
}
