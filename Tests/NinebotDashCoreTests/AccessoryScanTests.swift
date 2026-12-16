// Copyright (c) 2026 chang797 <https://github.com/chang797>
// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Contribution to NinebotDash under the additional terms in NOTICE.

import XCTest
@testable import NinebotDashCore

final class AccessoryScanTests: XCTestCase {
    private func device(
        _ id: String, _ name: String, rssi: Int = -68,
        source: BLEDiscoveredDevice.NameSource = .advertised,
        services: [String] = [], manufacturers: [UInt16] = []
    ) -> BLEDiscoveredDevice {
        BLEDiscoveredDevice(
            id: id, name: name, rssi: rssi, advertisesNUS: false,
            advertisedServiceUUIDs: services, manufacturerIDs: manufacturers, nameSource: source
        )
    }

    func testSplitBMSAdvertisementsKeepRowsAndIdentity() {
        var scan = AccessoryScanResults { BMSDriverRegistry.inferKind(for: $0) != nil }
        scan.record(device("a", "未命名", rssi: 127, source: .placeholder))
        scan.record(device("b", "ANT-BLE-01"))
        scan.record(device("unrelated", "Headphones"))
        XCTAssertEqual(scan.matchingDevices.map(\.id), ["b"])

        scan.record(device("a", "BT05", rssi: 0, source: .cached))
        scan.record(device("a", "ANT-BLE-01", services: ["FFE0"]))
        scan.record(device("a", "未命名", rssi: -50, source: .placeholder, manufacturers: [0x1234]))
        scan.record(device("b", "ANT-BLE-01", rssi: -92))
        XCTAssertEqual(scan.devices.map(\.id), ["a", "b", "unrelated"])
        XCTAssertEqual(scan.matchingDevices.map(\.id), ["b", "a"])
        XCTAssertEqual(scan.devices.first?.name, "ANT-BLE-01")
        XCTAssertEqual(scan.devices.first?.advertisedServiceUUIDs, ["FFE0"])
        XCTAssertEqual(scan.devices.first?.manufacturerIDs, [0x1234])
    }

    func testSmallSignalChangesAndMissingRSSIDoNotRefreshTheList() {
        var scan = AccessoryScanResults()
        XCTAssertTrue(scan.record(device("a", "BT05", rssi: 0, source: .cached)))
        XCTAssertTrue(scan.record(device("a", "BT05", rssi: -62)))
        for rssi in [-63, -59, 0, 127, -62] {
            XCTAssertFalse(scan.record(device("a", "BT05", rssi: rssi)))
        }
        XCTAssertTrue(scan.record(device("a", "BT05", rssi: -77)))
        XCTAssertEqual(scan.devices.map(\.rssi), [-77])
    }

    func testControllerNamesWithExplicitProtocolAndGenericRetailNames() {
        XCTAssertEqual(ExternalControllerRegistry.matchedKind(for: device("a", "APTA8-F400")), .aptA8)
        XCTAssertEqual(ExternalControllerRegistry.matchedKind(for: device("a2", "APTNeoPolo")), .aptA8)
        XCTAssertEqual(ExternalControllerRegistry.matchedKind(for: device("a3", "AP-T400")), .aptLegacy)
        XCTAssertEqual(ExternalControllerRegistry.matchedKind(for: device("b", "aptAUSI_01")), .aptAusi)
        XCTAssertEqual(ExternalControllerRegistry.matchedKind(for: device("b2", "AUSI-P400")), .ausi)
        XCTAssertEqual(ExternalControllerRegistry.matchedKind(for: device("b3", "AI-720")), .ausi)
        XCTAssertEqual(ExternalControllerRegistry.matchedKind(for: device("b4", "AI7260")), .ausi)
        XCTAssertEqual(ExternalControllerRegistry.matchedKind(for: device("sn1", "SUNIU-72100")), .suniu)
        XCTAssertEqual(ExternalControllerRegistry.matchedKind(for: device("sn2", "速牛_F120")), .suniu)
        XCTAssertEqual(ExternalControllerRegistry.matchedKind(for: device("sp1", "HW_72150A")), .spd)
        XCTAssertEqual(ExternalControllerRegistry.matchedKind(for: device("sp2", "SPD-72100")), .spd)
        XCTAssertEqual(ExternalControllerRegistry.matchedKind(for: device("sp3", "未命名", source: .placeholder, services: ["F1F0"])), .spd)
        XCTAssertNil(ExternalControllerRegistry.matchedKind(for: device("sp4", "HIGH_SPEED_BLE")))
        XCTAssertNil(ExternalControllerRegistry.matchedKind(for: device("sp5", "HUAWEI-Watch")))
        XCTAssertNil(ExternalControllerRegistry.matchedKind(for: device("b5", "AIMA-EBike")))
        XCTAssertNil(ExternalControllerRegistry.matchedKind(for: device("b6", "AirPods Pro")))
        XCTAssertNil(APTControllerDriver.explicitVariant(forDeviceName: "APT-F400"))
        XCTAssertEqual(ExternalControllerRegistry.scannerBadgeText(for: device("c", "APT-F400")), "APT 控制器")
        XCTAssertEqual(ExternalControllerRegistry.scannerBadgeText(for: device("c2", "AUSI-W500")), "AUSI 控制器")
        XCTAssertEqual(ExternalControllerRegistry.scannerBadgeText(for: device("c3", "SUNIU-72100")), "速牛控制器")
        XCTAssertEqual(ExternalControllerRegistry.scannerBadgeText(for: device("c4", "HW_SPD72")), "SPD 控制器")
        XCTAssertNil(ExternalControllerRegistry.matchedKind(for: device("d", "USB Adapter A8")))
        let retail = device("e", "APT-F750")
        XCTAssertEqual(ExternalControllerRegistry.selectionKind(for: retail, current: .fardriver), .aptAuto)
        XCTAssertEqual(ExternalControllerRegistry.selectionKind(for: retail, current: .aptAusi), .aptAusi)
        XCTAssertEqual(ExternalControllerRegistry.selectionKind(for: device("f", "APTA8-F300"), current: .aptAuto), .aptA8)
        XCTAssertEqual(ExternalControllerRegistry.selectionKind(for: device("g", "AUSI_V1000"), current: .fardriver), .ausi)
        XCTAssertEqual(ExternalControllerRegistry.selectionKind(for: device("h", "SUNIU-84"), current: .fardriver), .suniu)
        XCTAssertEqual(ExternalControllerRegistry.selectionKind(for: device("i", "HW_84200"), current: .fardriver), .spd)
    }

    func testAutomaticAPTWaitsForLiveDataAndAcceptsLateSplitA8() throws {
        let cfg = ExternalControllerConfig(enabled: true, kind: .aptAuto, wheelCircumferenceMeters: 1.5)
        let driver = ExternalControllerRegistry.makeDriver(for: .aptAuto)
        var telemetry = ExternalControllerTelemetry()
        let now = Date()
        func next(at time: TimeInterval) -> Data? {
            driver.nextReadOnlyFrames(uptime: time, connectedAtUptime: 10, lastValidFrameUptime: nil,
                                      lastWriteUptime: nil, currentTelemetry: telemetry, config: cfg).frames.first?.data
        }
        let initial = driver.initialReadOnlyFrames(config: cfg)
        XCTAssertEqual(initial.first?.data, APTBLEConstants.a8InitPacket)
        XCTAssertEqual(initial.last?.data, APTBLEConstants.a8RealtimePacket)
        let echo = driver.ingestNotification(APTBLEConstants.a8InitPacket, into: &telemetry, config: cfg, now: now, uptime: 11)
        XCTAssertFalse(echo.speedUpdated)
        XCTAssertNil(telemetry.speedKmh)
        XCTAssertEqual(next(at: 11.5), APTBLEConstants.a8InitPacket)
        XCTAssertEqual(next(at: 12.0), APTBLEConstants.a8RealtimePacket)
        let frame = MockAPTFrameBuilder.buildA8BinaryRealtimeFrame(
            prefixBytes: [0x24, 0x01, 0x1B],
            voltageVolts: 72, busCurrentAmps: 3, rpm: 400, mosTempC: 30, motorTempC: 40, phasePeakAmps: 8
        )
        _ = driver.ingestNotification(frame.prefix(12), into: &telemetry, config: cfg, now: now, uptime: 12.3)
        XCTAssertEqual(next(at: 12.5), APTBLEConstants.cmdRealtimeV5)
        let received = driver.ingestNotification(frame.dropFirst(12), into: &telemetry, config: cfg, now: now, uptime: 12.6)
        XCTAssertTrue(received.speedUpdated)
        XCTAssertEqual(try XCTUnwrap(telemetry.speedKmh), 36, accuracy: 0.01)
        XCTAssertTrue(telemetry.detectedProtocolLabel?.contains("A8") == true)
        XCTAssertEqual(next(at: 20), APTBLEConstants.a8RealtimePacket)
    }

    func testAutomaticAPTTriesEachBinaryQueryAndRepeatsAfterWriteModeChange() throws {
        let cfg = ExternalControllerConfig(enabled: true, kind: .aptAuto)
        let queries = [APTBLEConstants.cmdRealtimeV5, APTBLEConstants.cmdRealtimeV6, APTBLEConstants.cmdRealtimeAusi]
        let sample = MockAPTFrameBuilder.buildLegacyRealtimeFrame(
            voltageVolts: 72, busCurrentAmps: 3, rpm: 400, mosTempC: 30, motorTempC: 40
        )
        for target in queries.indices {
            let driver = APTControllerDriver(kind: .aptAuto)
            var telemetry = ExternalControllerTelemetry()
            func next(at time: TimeInterval) -> Data? {
                driver.nextReadOnlyFrames(uptime: time, connectedAtUptime: 10, lastValidFrameUptime: nil,
                                          lastWriteUptime: nil, currentTelemetry: telemetry, config: cfg).frames.first?.data
            }
            for index in 0...target {
                XCTAssertEqual(next(at: 12.5 + Double(index) * 1.9), queries[index])
            }
            let now = Date()
            let receivedAt = 12.6 + Double(target) * 1.9
            for _ in 0..<3 {
                let warmup = driver.ingestNotification(sample, into: &telemetry, config: cfg, now: now, uptime: receivedAt)
                XCTAssertFalse(warmup.speedUpdated)
            }
            let live = driver.ingestNotification(sample, into: &telemetry, config: cfg, now: now, uptime: receivedAt)
            XCTAssertTrue(live.speedUpdated)
            XCTAssertEqual(try XCTUnwrap(telemetry.speedKmh), 400 * cfg.wheelCircumferenceMeters * 0.06, accuracy: 0.01)
            XCTAssertEqual(next(at: 21), queries[target])
            driver.reset()
            XCTAssertEqual(driver.initialReadOnlyFrames(config: cfg).first?.data, APTBLEConstants.a8InitPacket)
            XCTAssertEqual(next(at: 23.5), queries.first)
            driver.onWriteModeFlipped(uptime: 24)
            XCTAssertEqual(driver.initialReadOnlyFrames(config: cfg).first?.data, APTBLEConstants.a8InitPacket)
            XCTAssertEqual(next(at: 25), APTBLEConstants.a8RealtimePacket)
            XCTAssertEqual(next(at: 26.5), queries.first)
            XCTAssertGreaterThan(driver.minimumWriteModeProbeSec, 2.4 + 3 * 1.8)
        }
    }

    func testControllerSpeedReachesDashboardAndExpiresAtSixSeconds() throws {
        let config = ExternalControllerConfig(
            enabled: true, kind: .aptLegacy, wheelCircumferenceMeters: 1.5,
            gearRatio: 2, speedCalibrationFactor: 1
        )
        let driver = APTControllerDriver(kind: .aptLegacy)
        var telemetry = ExternalControllerTelemetry()
        let now = Date(timeIntervalSince1970: 100)
        func feed(rpm: Int, uptime: TimeInterval) {
            let frame = MockAPTFrameBuilder.buildLegacyRealtimeFrame(
                voltageVolts: 72, busCurrentAmps: 2, rpm: rpm, mosTempC: 30, motorTempC: 32
            )
            _ = driver.ingestNotification(frame, into: &telemetry, config: config, now: now, uptime: uptime)
        }
        func snapshot(at uptime: TimeInterval, useSpeed: Bool = true) -> TelemetrySnapshot {
            var history: [Double] = []
            var historyTime: TimeInterval = 0
            return TelemetrySourceArbiter.merge(
                baseGpsSnapshot: TelemetrySnapshot(speedKmh: 9, telemetrySource: .gpsIMU),
                nowUptime: uptime, preferNinebotBLE: false, ninebotConnected: false,
                ninebotTelemetry: VehicleBLETelemetry(), ninebotSpeedHz: 0,
                controllerEnabled: true, useControllerSpeed: useSpeed, controllerConnected: true,
                controllerTelemetry: telemetry, controllerSpeedHz: 5,
                speedHistory: &history, lastHistoryUptime: &historyTime
            ).snapshot
        }

        for second in 1...4 { feed(rpm: 600, uptime: Double(second)) }
        let moving = snapshot(at: 5)
        XCTAssertEqual(moving.telemetrySource, .externalController)
        XCTAssertEqual(moving.speedKmh, 27, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(telemetry.freshSpeedKmh(at: 5, now: now)), moving.speedKmh, accuracy: 0.01)
        XCTAssertEqual(snapshot(at: 5, useSpeed: false).telemetrySource, .gpsIMU)

        feed(rpm: 0, uptime: 6)
        XCTAssertEqual(snapshot(at: 11.9).telemetrySource, .externalController)
        XCTAssertEqual(telemetry.freshSpeedKmh(at: 11.9, now: now), 0)
        XCTAssertNil(telemetry.freshSpeedKmh(at: 12, now: now))
        XCTAssertEqual(snapshot(at: 12).telemetrySource, .gpsIMU)
        XCTAssertEqual(snapshot(at: 12).speedKmh, 9)
    }

    func testProvisionalFFE0MatchIsPrunedWhenScanResponseRevealsExcludedDevice() {
        var scan = AccessoryScanResults { ExternalControllerRegistry.matchedKind(for: $0) != nil }
        scan.record(device("led", "外接控制器", rssi: -64, source: .placeholder, services: ["FFE0"]))
        scan.record(device("apt", "外接控制器 (系统已连)", rssi: 0, source: .placeholder, services: ["FFE0"]))
        XCTAssertEqual(scan.matchingDevices.map(\.id), ["led", "apt"])

        // Scan response reveals LED strip -> must be removed from matching controller list while keeping raw devices order.
        scan.record(device("led", "LEDDMX-01", rssi: -63, source: .advertised))
        scan.record(device("apt", "APT-F750", rssi: -58, source: .advertised))
        XCTAssertEqual(scan.devices.map(\.id), ["led", "apt"])
        XCTAssertEqual(scan.matchingDevices.map(\.id), ["apt"])
        XCTAssertEqual(ExternalControllerRegistry.scannerBadgeText(for: scan.matchingDevices[0]), "APT 控制器")
    }

    func testConnectedCallbackReportsRawDeviceNameAndStandbyWakeResetsAPTAutoProbe() {
        let transport = MockControllerBLETransport()
        transport.simulatedDeviceName = ""
        transport.simulatedDeviceID = "UUID-NAMELESS-APT"
        var fakeNow: TimeInterval = 10.0
        let client = ExternalControllerBLEClient(
            transport: transport,
            timing: .init(staleFrameTimeoutSec: 5.0, watchdogTickSec: 10.0, writeModeFlipTimeoutSec: 3.6),
            uptimeProvider: { fakeNow }
        )
        var reportedName: String?
        client.onConnectedDeviceUpdated = { name, _ in reportedName = name }

        let cfg = ExternalControllerConfig(enabled: true, kind: .aptAuto, preferredDeviceID: "UUID-NAMELESS-APT")
        client.connect(config: cfg)
        client.syncBarrier()
        client.syncBarrier()

        XCTAssertEqual(reportedName, "")
        XCTAssertEqual(transport.writtenFrames.first, APTBLEConstants.a8InitPacket)

        // Enter standby, advance past A8 window without locking realtime data, then wake: must restart from A8 init.
        client.setBackgroundStandbyMode(true)
        client.syncBarrier()
        transport.clearRecordedWrites()
        fakeNow = 50.0
        client.setBackgroundStandbyMode(false)
        client.syncBarrier()
        XCTAssertEqual(transport.writtenFrames.first, APTBLEConstants.a8InitPacket)
        client.disconnect()
        client.syncBarrier()
    }

    func testAUSIHandshakeHeartbeatFramingAndFragmentReassembly() throws {
        // 1. Exact byte-for-byte parity with reference handshake & zero-seq heartbeat
        XCTAssertTrue(AUSIChecksum.isValidFrame(Array(AUSIBLEConstants.handshakePacket)))
        XCTAssertEqual(
            AUSIChecksum.crc16Modbus([0x0C, 0x00, 0x31, 0x01, 0x1F, 0x01, 0x41, 0x55, 0x02, 0x00, 0x07]),
            0x3883
        )
        XCTAssertEqual(AUSIChecksum.makeHeartbeatPacket(seq: 0, ack: 0), AUSIBLEConstants.zeroSeqHeartbeatPacket)

        // 2. Handshake quiet window (200 ms) -> incrementing seq/ack heartbeat @ 120 ms -> 2.0s retry
        let cfg = ExternalControllerConfig(enabled: true, kind: .ausi, wheelCircumferenceMeters: 1.50)
        let driver = AUSIControllerDriver()
        var tel = ExternalControllerTelemetry()
        XCTAssertEqual(driver.initialReadOnlyFrames(config: cfg).first?.data, AUSIBLEConstants.handshakePacket)
        XCTAssertTrue(
            driver.nextReadOnlyFrames(
                uptime: 10.15, connectedAtUptime: 10.0, lastValidFrameUptime: nil,
                lastWriteUptime: 10.0, currentTelemetry: tel, config: cfg
            ).frames.isEmpty
        )
        let hb1 = try XCTUnwrap(
            driver.nextReadOnlyFrames(
                uptime: 10.21, connectedAtUptime: 10.0, lastValidFrameUptime: nil,
                lastWriteUptime: 10.0, currentTelemetry: tel, config: cfg
            ).frames.first?.data
        )
        XCTAssertEqual(hb1, AUSIChecksum.makeHeartbeatPacket(seq: 1, ack: 0))
        let hb2 = try XCTUnwrap(
            driver.nextReadOnlyFrames(
                uptime: 10.34, connectedAtUptime: 10.0, lastValidFrameUptime: nil,
                lastWriteUptime: 10.21, currentTelemetry: tel, config: cfg
            ).frames.first?.data
        )
        XCTAssertEqual(hb2, AUSIChecksum.makeHeartbeatPacket(seq: 2, ack: 1))

        // At 2.0s without valid realtime telemetry, retries handshake once and waits 200ms again
        let retry = try XCTUnwrap(
            driver.nextReadOnlyFrames(
                uptime: 12.05, connectedAtUptime: 10.0, lastValidFrameUptime: nil,
                lastWriteUptime: 11.90, currentTelemetry: tel, config: cfg
            ).frames.first?.data
        )
        XCTAssertEqual(retry, AUSIBLEConstants.handshakePacket)
        XCTAssertTrue(
            driver.nextReadOnlyFrames(
                uptime: 12.18, connectedAtUptime: 10.0, lastValidFrameUptime: nil,
                lastWriteUptime: 12.05, currentTelemetry: tel, config: cfg
            ).frames.isEmpty
        )

        // 3. Spurious 0xAA noise + out-of-order fragment rejection + 3-fragment 0x33/0x33/0x31 decode across 7-byte BLE chunks
        let frags = MockAUSIFrameBuilder.buildFragmentedRealtimeFrames(
            faultState: (1 << 3) | (1 << 17), // overVoltage + motorOverheat
            voltageVolts: 72.0,
            busCurrentAmps: -12.5,            // regen
            rpm: -800,                        // reverse / negative hall phase -> positive speed magnitude
            phaseCurrentAmps: 65.0,
            mosTempC: 41.2,
            motorTempC: 53.8,
            gear: 3,
            brake: true
        )
        XCTAssertEqual(frags.count, 3)
        XCTAssertEqual(frags[0][3], 0x33)
        XCTAssertEqual(frags[1][3], 0x33)
        XCTAssertEqual(frags[2][3], 0x31)

        // Feed orphan seq=1 fragment first -> must be discarded cleanly without poisoning subsequent seq=0..2
        let now = Date()
        let orphanRes = driver.ingestNotification(frags[1], into: &tel, config: cfg, now: now, uptime: 12.30)
        XCTAssertFalse(orphanRes.speedUpdated)
        XCTAssertNil(tel.speedKmh)

        var wireStream = Data([0xAA, 0x02, 0xFF]) // leading garbage with spurious 0xAA
        wireStream.append(MockAUSIFrameBuilder.buildHandshakeAckFrame())
        for f in frags { wireStream.append(f) }

        var idx = 0
        var lastRes = ControllerDecodeResult()
        while idx < wireStream.count {
            let end = min(wireStream.count, idx + 7)
            let res = driver.ingestNotification(wireStream.subdata(in: idx..<end), into: &tel, config: cfg, now: now, uptime: 12.40)
            if res.speedUpdated { lastRes = res }
            idx = end
        }

        XCTAssertTrue(lastRes.speedUpdated)
        XCTAssertEqual(try XCTUnwrap(tel.packVoltageVolts), 72.0, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(tel.lineCurrentAmps), -12.5, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(tel.powerWatts), -900.0, accuracy: 0.1)
        XCTAssertEqual(tel.peakRegenWatts, -900.0, accuracy: 0.1)
        XCTAssertEqual(try XCTUnwrap(tel.speedKmh), 72.0, accuracy: 0.01)
        XCTAssertEqual(tel.controllerTempC, 41)
        XCTAssertEqual(tel.motorTempC, 54)
        XCTAssertEqual(try XCTUnwrap(tel.phaseACurrentAmps), 65.0, accuracy: 0.1)
        XCTAssertEqual(tel.gear, 3)
        XCTAssertEqual(tel.brakeActive, true)
        XCTAssertNotEqual(tel.faultFlags ?? 0, 0)
    }

    func testSuniuStartupMultiRatePollingAndBigEndianTelemetryDecode() throws {
        // 1. Exact wire bytes for all 4 read-only Suniu commands (`suniu.pretty.js`)
        XCTAssertEqual(SuniuBLEConstants.cmdConnect, Data([0x28, 0x01, 0xD0, 0xD1, 0x29]))
        XCTAssertEqual(SuniuBLEConstants.cmdFaults, Data([0x28, 0x02, 0xD3, 0xF0, 0x21, 0x29]))
        XCTAssertEqual(SuniuBLEConstants.cmdFuncGear, Data([0x28, 0x02, 0xD3, 0xF1, 0x20, 0x29]))
        XCTAssertEqual(SuniuBLEConstants.cmdRunRealtime, Data([0x28, 0x02, 0xD3, 0xF3, 0x22, 0x29]))

        let cfg = ExternalControllerConfig(enabled: true, kind: .suniu, wheelCircumferenceMeters: 1.50)
        let driver = SuniuControllerDriver()
        var tel = ExternalControllerTelemetry()

        // 2. Startup burst (`D0` -> `D3 F3` -> `D3 F0`) & multi-rate scheduling
        let initFrames = driver.initialReadOnlyFrames(config: cfg)
        XCTAssertEqual(initFrames.map(\.data), [
            SuniuBLEConstants.cmdConnect,
            SuniuBLEConstants.cmdRunRealtime,
            SuniuBLEConstants.cmdFaults
        ])

        let p1 = driver.nextReadOnlyFrames(
            uptime: 10.10, connectedAtUptime: 10.0, lastValidFrameUptime: nil,
            lastWriteUptime: 10.0, currentTelemetry: tel, config: cfg
        )
        XCTAssertEqual(p1.frames.first?.data, SuniuBLEConstants.cmdRunRealtime)

        let p2 = driver.nextReadOnlyFrames(
            uptime: 10.13, connectedAtUptime: 10.0, lastValidFrameUptime: nil,
            lastWriteUptime: 10.10, currentTelemetry: tel, config: cfg
        )
        XCTAssertEqual(p2.frames.first?.data, SuniuBLEConstants.cmdFuncGear)

        let p3 = driver.nextReadOnlyFrames(
            uptime: 10.31, connectedAtUptime: 10.0, lastValidFrameUptime: nil,
            lastWriteUptime: 10.25, currentTelemetry: tel, config: cfg
        )
        XCTAssertEqual(p3.frames.first?.data, SuniuBLEConstants.cmdConnect)

        // 3. Big-endian 0x93 F0 + F1 + F3 decode across 9-byte chunks (including embedded 0x28/0x29 payload values: 4.0A = 40 = 0x0028, 4.1C = 41 = 0x0029)
        let f0 = MockSuniuFrameBuilder.buildFaultReply(b1: 0x02, b2: 0x40, b3: 0x00, b4: 0x00) // fault + brake (0x40)
        let f1 = MockSuniuFrameBuilder.buildFuncGearReply(gearIndex: 2) // 0=L->1, 1=M->2, 2=H->3
        let f3 = MockSuniuFrameBuilder.buildRunRealtimeReply(
            voltageVolts: 76.5,
            busCurrentAmps: -4.0,   // -40 -> regen, and 40 = 0x28 tests length-based framing
            phaseCurrentAmps: 4.0,  // +40 = 0x0028 (embedded 0x28 head byte inside payload!)
            mosTempC: 4.1,          // +41 = 0x0029 (embedded 0x29 tail byte inside payload!)
            motorTempC: 52.3,
            rpm: -600               // negative hall direction -> positive speed magnitude
        )
        var wire = Data([0x28, 0xFF, 0x00]) // spurious 0x28 noise
        wire.append(f0)
        wire.append(f1)
        wire.append(f3)

        let now = Date()
        var idx = 0
        var gotSpeed = false
        while idx < wire.count {
            let end = min(wire.count, idx + 9)
            let res = driver.ingestNotification(wire.subdata(in: idx..<end), into: &tel, config: cfg, now: now, uptime: 10.5)
            gotSpeed = gotSpeed || res.speedUpdated
            idx = end
        }
        XCTAssertTrue(gotSpeed)
        XCTAssertEqual(try XCTUnwrap(tel.packVoltageVolts), 76.5, accuracy: 0.05)
        XCTAssertEqual(try XCTUnwrap(tel.lineCurrentAmps), -4.0, accuracy: 0.05)
        XCTAssertEqual(try XCTUnwrap(tel.powerWatts), -306.0, accuracy: 0.5)
        XCTAssertEqual(try XCTUnwrap(tel.phaseACurrentAmps), 4.0, accuracy: 0.05)
        XCTAssertEqual(tel.controllerTempC, 4)
        XCTAssertEqual(tel.motorTempC, 52)
        XCTAssertEqual(try XCTUnwrap(tel.speedKmh), 54.0, accuracy: 0.02)
        XCTAssertEqual(tel.gear, 3)
        XCTAssertEqual(tel.brakeActive, true)
        XCTAssertNotEqual(tel.faultFlags ?? 0, 0)
    }

    func testSPDProtocolCRC16InterleavedPollingAndChunkedDecode() throws {
        // 1. Exact CRC16/MODBUS LE reference vectors from Hobbywing/SPD mini-program (`utils/bluetooth.js` & `pages/index/index.js`)
        XCTAssertTrue(SPDChecksum.isValidReplyFrame([0x0A, 0x55, 0x10, 0x05, 0x01, 0x01, 0xD4, 0xB5]))
        XCTAssertTrue(SPDChecksum.isValidReplyFrame([0x0A, 0x55, 0x10, 0x0C, 0x01, 0x00, 0xC5, 0x77]))
        XCTAssertEqual(SPDBLEConstants.cmdRealtimeCore, Data([0x0A, 0x55, 0x01, 0x01, 0x02, 0x01, 0x06, 0x38, 0x6E]))
        XCTAssertEqual(SPDBLEConstants.cmdRealtimeFaultTemp, Data([0x0A, 0x55, 0x01, 0x01, 0x02, 0x07, 0x03, 0xFB, 0xCD]))
        XCTAssertEqual(SPDBLEConstants.cmdRealtimeStatusGear, Data([0x0A, 0x55, 0x01, 0x01, 0x02, 0x0C, 0x03, 0xFC, 0xFD]))
        XCTAssertEqual(SPDBLEConstants.cmdInfoModel, Data([0x0A, 0x55, 0x01, 0x06, 0x0C, 0x01, 0x25, 0x19]))
        XCTAssertEqual(SPDBLEConstants.cmdInfoSoftVersion, Data([0x0A, 0x55, 0x01, 0x06, 0x08, 0x04, 0xE7, 0xDA]))
        XCTAssertFalse(SPDBLEConstants.fallbackServiceUUIDs.contains(NinebotNUSConstants.serviceUUID))

        let cfg = ExternalControllerConfig(enabled: true, kind: .spd, wheelCircumferenceMeters: 1.50, speedCalibrationFactor: 1.0)
        let driver = SPDControllerDriver()
        var tel = ExternalControllerTelemetry()

        // 2. Startup info + realtime burst, followed by 4-slot interleaved 100ms rotation
        XCTAssertEqual(driver.initialReadOnlyFrames(config: cfg).map(\.data), [
            SPDBLEConstants.cmdInfoModel,
            SPDBLEConstants.cmdInfoSoftVersion,
            SPDBLEConstants.cmdRealtimeCore
        ])
        XCTAssertTrue(
            driver.nextReadOnlyFrames(
                uptime: 10.15, connectedAtUptime: 10.0, lastValidFrameUptime: nil,
                lastWriteUptime: 10.0, currentTelemetry: tel, config: cfg
            ).frames.isEmpty
        )
        let r0 = driver.nextReadOnlyFrames(uptime: 10.30, connectedAtUptime: 10.0, lastValidFrameUptime: nil, lastWriteUptime: 10.10, currentTelemetry: tel, config: cfg).frames.first?.data
        let r1 = driver.nextReadOnlyFrames(uptime: 10.42, connectedAtUptime: 10.0, lastValidFrameUptime: nil, lastWriteUptime: 10.30, currentTelemetry: tel, config: cfg).frames.first?.data
        let r2 = driver.nextReadOnlyFrames(uptime: 10.54, connectedAtUptime: 10.0, lastValidFrameUptime: nil, lastWriteUptime: 10.42, currentTelemetry: tel, config: cfg).frames.first?.data
        let r3 = driver.nextReadOnlyFrames(uptime: 10.66, connectedAtUptime: 10.0, lastValidFrameUptime: nil, lastWriteUptime: 10.54, currentTelemetry: tel, config: cfg).frames.first?.data
        XCTAssertEqual([r0, r1, r2, r3], [
            SPDBLEConstants.cmdRealtimeCore,
            SPDBLEConstants.cmdRealtimeStatusGear,
            SPDBLEConstants.cmdRealtimeCore,
            SPDBLEConstants.cmdRealtimeFaultTemp
        ])

        // 3. Error ACK ignoring + chunked stream with embedded `0x0A 0x55` payload bytes (21770 = 0x550A -> LE 0A 55!)
        let errAck = Data([0x0A, 0x55, 0x10, 0x05, 0x01, 0x01, 0xD4, 0xB5])
        let modelReply = MockSPDFrameBuilder.buildInfoReply(featureId: 0x01, asciiText: "SPD7215000A1")
        let fwReply = MockSPDFrameBuilder.buildInfoReply(featureId: 0x04, asciiText: "V1.08 ")
        let faultTempReply = MockSPDFrameBuilder.buildFaultTempReply(motorTempC: 63, faultBits32: (1 << 25)) // high-word fault bit
        let statusGearReply = MockSPDFrameBuilder.buildStatusGearReply(statusBits: (1 << 4) | 0x01, gear: 3, throttlePercent: 45)
        let coreReply = MockSPDFrameBuilder.buildCoreRealtimeReply(
            rpm: 0x550A,            // 21770 -> LE bytes [0x0A, 0x55] right inside payload!
            speedKmh: 58,           // native mid-drive speed from register 0x02
            voltageVolts: 76.4,
            busCurrentAmps: -15.2,  // two's complement regen current
            phaseCurrentAmps: 88.5,
            mosTempC: 44
        )

        var wire = Data([0x0A, 0x55, 0x99]) // spurious header garbage
        wire.append(errAck)
        wire.append(modelReply)
        wire.append(fwReply)
        wire.append(faultTempReply)
        wire.append(statusGearReply)
        wire.append(coreReply)

        let now = Date()
        var idx = 0
        var sawAuto = false
        var sawSpeed = false
        while idx < wire.count {
            let end = min(wire.count, idx + 7)
            let res = driver.ingestNotification(wire.subdata(in: idx..<end), into: &tel, config: cfg, now: now, uptime: 11.0)
            sawAuto = sawAuto || res.autoParamsUpdated
            sawSpeed = sawSpeed || res.speedUpdated
            idx = end
        }

        XCTAssertTrue(sawAuto)
        XCTAssertTrue(sawSpeed)
        XCTAssertEqual(tel.autoParams.controllerModel, "SPD-7215000-A1")
        XCTAssertEqual(tel.autoParams.firmwareVersion, "V1.08")
        XCTAssertEqual(try XCTUnwrap(tel.speedKmh), 58.0, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(tel.packVoltageVolts), 76.4, accuracy: 0.05)
        XCTAssertEqual(try XCTUnwrap(tel.lineCurrentAmps), -15.2, accuracy: 0.05)
        XCTAssertEqual(try XCTUnwrap(tel.powerWatts), 76.4 * -15.2, accuracy: 1.0)
        XCTAssertEqual(try XCTUnwrap(tel.phaseACurrentAmps), 88.5, accuracy: 0.05)
        XCTAssertEqual(tel.controllerTempC, 44)
        XCTAssertEqual(tel.motorTempC, 63)
        XCTAssertEqual(tel.gear, 3)
        XCTAssertEqual(tel.brakeActive, true)
        XCTAssertNotEqual(tel.faultFlags ?? 0, 0)

        // Manual gear/wheel override switches `recomputeDerivedMetrics` onto RPM-derived speed
        var manualCfg = cfg
        manualCfg.manualOverrideGearRatio = true
        manualCfg.gearRatio = 21.77 // 21770 / 21.77 = 1000 wheel RPM -> 1000 * 1.50 * 0.06 = 90.0 km/h
        driver.recomputeDerivedMetrics(into: &tel, config: manualCfg)
        XCTAssertEqual(try XCTUnwrap(tel.speedKmh), 90.0, accuracy: 0.05)
    }

    func testLanbaoAnd14CharAccessoryNamesAreNeverFilteredAsNinebotVehicles() {
        // Real-world Lanbao metering module name from Issue #29/#112 (14-char mixed case)
        let realLanbaoNoSvc = device("lb-real-1", "BlueBabeQC6977")
        let realLanbaoWithFFE0 = device("lb-real-2", "BlueBabeQC6977", services: ["FFE0"])
        for dev in [realLanbaoNoSvc, realLanbaoWithFFE0] {
            XCTAssertFalse(dev.looksLikeNinebotSN, "BlueBabeQC6977 must not match Ninebot SN heuristic")
            XCTAssertFalse(dev.isNinebotCandidate, "BlueBabeQC6977 must pass BMS/accessory scan gate")
            XCTAssertFalse(dev.supportsOneClickPairing)
            XCTAssertEqual(BMSDriverRegistry.inferKind(for: dev)?.kind, .lanbao)
        }

        // Simulate transport `!device.isNinebotCandidate` gate feeding BMS AccessoryScanResults
        var bmsScan = AccessoryScanResults { BMSDriverRegistry.inferKind(for: $0) != nil }
        for cand in [realLanbaoNoSvc, device("nb-real", "N4GSD2501A1234")] where !cand.isNinebotCandidate {
            bmsScan.record(cand)
        }
        XCTAssertEqual(bmsScan.matchingDevices.map(\.id), ["lb-real-1"])

        // Other 14-char uppercase/mixed-case BMS, controller, Xiaoha, and pure-alpha/digit names
        let nonNinebot14CharNames = [
            "BLUEBABEQC6977",
            "BLUEBABE123456",
            "BLUE1234567890",
            "LB010203040506",
            "JKBMS123456789",
            "JIKONG12345678",
            "ANTBMS12345678",
            "YYBMS123456789",
            "DALY0102030405",
            "JIABAIDA123456",
            "TIANPWR1234567",
            "EM2APP12345678",
            "EM020102030405",
            "HBB12345SOC085",
            "FarDriver12345",
            "FARDRIVER12345",
            "APTNeoPolo1234",
            "APTA8123456789",
            "LBMC0102030405",
            "BLUETOOTH00001",
            "ABCDEFGHIJKLMN",
            "12345678901234"
        ]
        for rawName in nonNinebot14CharNames {
            let dev = device("non-\(rawName)", rawName)
            XCTAssertFalse(dev.looksLikeNinebotSN, "\(rawName) must not be treated as a Ninebot SN")
            XCTAssertFalse(dev.isNinebotCandidate, "\(rawName) must not be treated as a Ninebot candidate")
        }

        // Arbitrary 14-char uppercase renamed accessory advertising non-NUS BMS/controller service or BMS mfg ID
        let renamedFFE0 = device("ren-1", "MYMETER1234567", services: ["FFE0"])
        XCTAssertFalse(renamedFFE0.isNinebotCandidate)
        XCTAssertFalse(renamedFFE0.supportsOneClickPairing)

        let renamedJKMfg = device("ren-2", "CUSTOMPACK1234", manufacturers: [0x0B65])
        XCTAssertFalse(renamedJKMfg.isNinebotCandidate)
        XCTAssertFalse(renamedJKMfg.supportsOneClickPairing)

        // Genuine 14-char uppercase Ninebot vehicle SNs remain recognized and excluded from accessory pickers
        let genuineNinebotSNs = ["N4GSD2501A1234", "N2GTR2500B9999", "N3GTC2345A1234", "01GX1234567890", "B2GTC2401A1234"]
        for sn in genuineNinebotSNs {
            let dev = device("nb-\(sn)", sn)
            XCTAssertTrue(dev.looksLikeNinebotSN, "\(sn) must remain recognized as Ninebot SN")
            XCTAssertTrue(dev.isNinebotCandidate, "\(sn) must remain a Ninebot candidate")
            XCTAssertTrue(dev.supportsOneClickPairing)
            XCTAssertNil(ExternalControllerRegistry.matchedKind(for: dev))
        }

        // Verified NUS or Ninebot manufacturer advertisement always marks Ninebot regardless of device name
        let nusRenamed = BLEDiscoveredDevice(
            id: "nb-nus",
            name: "BlueBabeQC6977",
            rssi: -58,
            advertisesNUS: true,
            advertisedServiceUUIDs: [NinebotNUSConstants.serviceUUID]
        )
        XCTAssertTrue(nusRenamed.isNinebotCandidate)
        let mfgOnly = BLEDiscoveredDevice(
            id: "nb-mfg",
            name: "APT-F750",
            rssi: -58,
            advertisesNUS: false,
            ninebotAdvertisement: NinebotBLEAdvertisement(manufacturerIDOnAir: 0x4E42, protocolVersion: 2)
        )
        XCTAssertTrue(mfgOnly.isNinebotCandidate)
        XCTAssertNil(ExternalControllerRegistry.matchedKind(for: mfgOnly))
    }

    func testYanxinDriverProtocolFramingHandshakeMultiFragmentAndAutoParams() throws {
        // 1. Device discovery matching: official names, VIT manufacturer signature (even when renamed/unnamed), exclusions
        XCTAssertEqual(ExternalControllerRegistry.matchedKind(for: device("yx1", "VITMC1024")), .yanxin)
        XCTAssertEqual(ExternalControllerRegistry.matchedKind(for: device("yx2", "X800")), .yanxin)
        XCTAssertEqual(ExternalControllerRegistry.matchedKind(for: device("yx3", "Y500S_01")), .yanxin)
        XCTAssertEqual(ExternalControllerRegistry.matchedKind(for: device("yx4", "YX7280")), .yanxin)
        XCTAssertEqual(ExternalControllerRegistry.matchedKind(for: device("yx5", "BLE_VIT_01")), .yanxin)
        XCTAssertEqual(ExternalControllerRegistry.matchedKind(for: device("yx6", "YANXIN_84")), .yanxin)
        XCTAssertEqual(ExternalControllerRegistry.matchedKind(for: device("yx7", "雁鑫X800")), .yanxin)
        XCTAssertNil(ExternalControllerRegistry.matchedKind(for: device("yd1", "YD_2353")))

        // Renamed Yanxin controller still matched via "VIT" ("564954") + "YXZN" ("59585A4E") manufacturer data
        let renamedWithVitMfg = BLEDiscoveredDevice(
            id: "yx-mfg-1",
            name: "MyCustomBike",
            rssi: -58,
            advertisesNUS: false,
            advertisedServiceUUIDs: ["FFE0"],
            manufacturerDataHex: "56495459585A4E0102"
        )
        XCTAssertEqual(ExternalControllerRegistry.matchedKind(for: renamedWithVitMfg), .yanxin)
        XCTAssertEqual(YanxinBLEConstants.detectCustomerID(fromManufacturerDataHex: renamedWithVitMfg.manufacturerDataHex), 2)
        XCTAssertFalse(FarDriverControllerDriver().matchesDiscoveredDevice(renamedWithVitMfg))

        // Unnamed FFE0 with VIT manufacturer signature must match Yanxin, never FarDriver
        let unnamedVitFFE0 = BLEDiscoveredDevice(
            id: "yx-mfg-2",
            name: "外接控制器",
            rssi: -60,
            advertisesNUS: false,
            advertisedServiceUUIDs: ["FFE0"],
            manufacturerDataHex: "56495400",
            nameSource: .placeholder
        )
        XCTAssertEqual(ExternalControllerRegistry.matchedKind(for: unnamedVitFFE0), .yanxin)
        XCTAssertFalse(FarDriverControllerDriver().matchesDiscoveredDevice(unnamedVitFFE0))

        // Split adv (name only) + scan response (VIT mfg) merge in AccessoryScanResults
        var scan = AccessoryScanResults { ExternalControllerRegistry.matchedKind(for: $0) != nil }
        scan.record(BLEDiscoveredDevice(id: "yx-split", name: "MyBike", rssi: -65, advertisesNUS: false))
        XCTAssertTrue(scan.matchingDevices.isEmpty)
        scan.record(BLEDiscoveredDevice(id: "yx-split", name: "MyBike", rssi: -63, advertisesNUS: false, manufacturerDataHex: "56495459585A4E"))
        XCTAssertEqual(scan.matchingDevices.map(\.id), ["yx-split"])

        // 14-char VITMC uppercase name is never misclassified as Ninebot SN
        let vit14 = device("yx-14", "VITMC123456789")
        XCTAssertFalse(vit14.looksLikeNinebotSN)
        XCTAssertFalse(vit14.isNinebotCandidate)
        XCTAssertEqual(ExternalControllerRegistry.matchedKind(for: vit14), .yanxin)

        // 2. Wire framing & CRC16/MODBUS verification + no Ninebot NUS in fallback services
        XCTAssertFalse(YanxinBLEConstants.fallbackServiceUUIDs.contains(NinebotNUSConstants.serviceUUID))
        let hsFrame = YanxinChecksum.buildHandshakeFrame(password: "A1b!", customerId: 2, commandByte: 0x1F)
        XCTAssertEqual(hsFrame.count, 14)
        XCTAssertTrue(YanxinChecksum.isValidWireFrame(Array(hsFrame)))
        XCTAssertEqual(hsFrame[0], 0xAA)
        XCTAssertEqual(hsFrame[1], 12)
        XCTAssertEqual(hsFrame[3], 0x31)
        XCTAssertEqual(Array(hsFrame[4..<12]), [0x01, 0x1F, 0x41, 0x31, 0x62, 0x21, 0x00, 0x02])

        // 3. Handshake fallback (err_code 5 -> 0x0F), then heartbeat + multi-fragment reassembly + auto-params
        let cfg = ExternalControllerConfig(enabled: true, kind: .yanxin, wheelCircumferenceMeters: 1.50, gearRatio: 1.0)
        let driver = YanxinControllerDriver()
        var tel = ExternalControllerTelemetry()
        let initFrames = driver.initialReadOnlyFrames(config: cfg)
        XCTAssertEqual(initFrames.count, 1)
        XCTAssertEqual(initFrames[0].data[5], 0x1F)

        // Controller rejects 0x1F with err_code=5 -> next tick immediately falls back to 0x0F (cust=2)
        let now = Date()
        _ = driver.ingestNotification(MockYanxinFrameBuilder.errorReply(errCmd: 0x1F, errCode: 5), into: &tel, config: cfg, now: now, uptime: 10.05)
        let fallbackPlan = driver.nextReadOnlyFrames(uptime: 10.10, connectedAtUptime: 10.0, lastValidFrameUptime: nil, lastWriteUptime: 10.0, currentTelemetry: tel, config: cfg)
        XCTAssertEqual(fallbackPlan.frames.count, 1)
        XCTAssertEqual(fallbackPlan.frames[0].data[5], 0x0F)

        // Handshake succeeds on 0x0F -> next tick immediately sends Heartbeat
        let hsRes = driver.ingestNotification(MockYanxinFrameBuilder.handshakeReply(commandByte: 0x0F), into: &tel, config: cfg, now: now, uptime: 10.15)
        XCTAssertEqual(hsRes.validFrames, 1)
        XCTAssertFalse(hsRes.speedUpdated)
        let hbPlan = driver.nextReadOnlyFrames(uptime: 10.20, connectedAtUptime: 10.0, lastValidFrameUptime: nil, lastWriteUptime: 10.10, currentTelemetry: tel, config: cfg)
        XCTAssertEqual(hbPlan.frames.count, 1)
        XCTAssertEqual(hbPlan.frames[0].data[5], 0x01)

        // Multi-fragment 40-byte heartbeat (MTU=23 / 18B chunks) sliced into arbitrary 7-byte BLE chunks with garbage prefix
        let hbFragments = MockYanxinFrameBuilder.heartbeatReply(
            busVoltageVolts: 74.2,
            busCurrentAmps: -12.5,
            motorSpeedRpm: -800,
            phaseCurrentAmps: 65.4,
            mosTempC: 41.3,
            motorTempC: -60.0, // raw 0 = no motor NTC -> must decode as nil
            gearRaw: 5,        // S gear -> 4
            brakeActive: true,
            powerStageEnabled: true,
            faultState32: 1 << 20, // high-word fault bit
            maxFragmentPayload: 18
        )
        XCTAssertEqual(hbFragments.count, 3)
        var wire = Data([0xAA, 0x05, 0xFF]) // corrupt garbage prefix
        for f in hbFragments { wire.append(f) }
        var idx = 0
        var sawSpeed = false
        while idx < wire.count {
            let end = min(wire.count, idx + 7)
            let res = driver.ingestNotification(wire.subdata(in: idx..<end), into: &tel, config: cfg, now: now, uptime: 10.30)
            sawSpeed = sawSpeed || res.speedUpdated
            idx = end
        }
        XCTAssertTrue(sawSpeed)
        XCTAssertEqual(try XCTUnwrap(tel.packVoltageVolts), 74.2, accuracy: 0.05)
        XCTAssertEqual(try XCTUnwrap(tel.lineCurrentAmps), -12.5, accuracy: 0.05)
        XCTAssertEqual(try XCTUnwrap(tel.powerWatts), 74.2 * -12.5, accuracy: 1.0)
        XCTAssertEqual(try XCTUnwrap(tel.phaseACurrentAmps), 65.4, accuracy: 0.05)
        XCTAssertEqual(try XCTUnwrap(tel.speedKmh), 72.0, accuracy: 0.05) // 800 * 1.50 * 0.06 = 72.0
        XCTAssertEqual(tel.controllerTempC, 41)
        XCTAssertNil(tel.motorTempC)
        XCTAssertEqual(tel.gear, 4)
        XCTAssertEqual(tel.brakeActive, true)
        XCTAssertNotEqual(tel.faultFlags ?? 0, 0)

        // Power stage disabled (chip_io_state bit 22 == 0) zeroes resting bus & phase current offsets
        var idleWire = Data()
        for f in MockYanxinFrameBuilder.heartbeatReply(
            busVoltageVolts: 72.0,
            busCurrentAmps: 1.8,
            motorSpeedRpm: 0,
            phaseCurrentAmps: 3.2,
            mosTempC: 28.0,
            motorTempC: 35.0,
            gearRaw: 0,
            brakeActive: false,
            powerStageEnabled: false
        ) { idleWire.append(f) }
        _ = driver.ingestNotification(idleWire, into: &tel, config: cfg, now: now, uptime: 10.50)
        XCTAssertEqual(try XCTUnwrap(tel.lineCurrentAmps), 0.0, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(tel.phaseACurrentAmps), 0.0, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(tel.powerWatts), 0.0, accuracy: 0.001)
        XCTAssertEqual(tel.motorTempC, 35)
        XCTAssertEqual(tel.gear, 0)
        XCTAssertEqual(tel.brakeActive, false)

        // 4. Read-only MultiRead + Model + Firmware metadata queries
        let metaPlan1 = driver.nextReadOnlyFrames(uptime: 10.62, connectedAtUptime: 10.0, lastValidFrameUptime: 10.50, lastWriteUptime: 10.50, currentTelemetry: tel, config: cfg)
        XCTAssertEqual(metaPlan1.frames.count, 1)
        XCTAssertEqual(metaPlan1.frames[0].data[5], YanxinBLEConstants.cmdMultiRead)
        var multiWire = Data()
        // [polePairs=30, wheelCircMm=1485, gearRatioRaw=1600 (->4.0), ratedV=72, maxBusRaw=1200 (->120A)]
        for f in MockYanxinFrameBuilder.multiReadReply(values: [30, 1485, 1600, 72, 1200]) { multiWire.append(f) }
        let multiRes = driver.ingestNotification(multiWire, into: &tel, config: cfg, now: now, uptime: 10.65)
        XCTAssertTrue(multiRes.autoParamsUpdated)
        XCTAssertEqual(tel.autoParams.motorPolePairs, 30)
        XCTAssertEqual(try XCTUnwrap(tel.autoParams.wheelCircumferenceMeters), 1.485, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(tel.autoParams.gearRatio), 4.0, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(tel.autoParams.ratedVoltageVolts), 72.0, accuracy: 0.1)
        XCTAssertEqual(try XCTUnwrap(tel.autoParams.maxLineCurrentAmps), 120.0, accuracy: 0.1)

        // Model & Firmware reads
        let metaPlan2 = driver.nextReadOnlyFrames(uptime: 10.80, connectedAtUptime: 10.0, lastValidFrameUptime: 10.50, lastWriteUptime: 10.62, currentTelemetry: tel, config: cfg)
        XCTAssertEqual(metaPlan2.frames.first?.data[5], YanxinBLEConstants.cmdRead)
        var modelWire = Data()
        for f in MockYanxinFrameBuilder.readStringReply(address: YanxinBLEConstants.regControllerModel, text: "YX-X800") { modelWire.append(f) }
        _ = driver.ingestNotification(modelWire, into: &tel, config: cfg, now: now, uptime: 10.82)
        XCTAssertEqual(tel.autoParams.controllerModel, "YX-X800")

        let metaPlan3 = driver.nextReadOnlyFrames(uptime: 10.96, connectedAtUptime: 10.0, lastValidFrameUptime: 10.50, lastWriteUptime: 10.80, currentTelemetry: tel, config: cfg)
        XCTAssertEqual(metaPlan3.frames.first?.data[5], YanxinBLEConstants.cmdRead)
        var fwWire = Data()
        for f in MockYanxinFrameBuilder.readStringReply(address: YanxinBLEConstants.regFirmwareVersion, text: "v2.3.1.0") { fwWire.append(f) }
        _ = driver.ingestNotification(fwWire, into: &tel, config: cfg, now: now, uptime: 10.98)
        XCTAssertEqual(tel.autoParams.firmwareVersion, "v2.3.1.0")

        // Auto-params writeback into ExternalControllerConfig
        let (appliedCfg, changedFields) = cfg.applyingAutoParams(tel.autoParams)
        XCTAssertFalse(changedFields.isEmpty)
        XCTAssertEqual(appliedCfg.wheelCircumferenceMeters, 1.49, accuracy: 0.005)
        XCTAssertEqual(appliedCfg.gearRatio, 4.0, accuracy: 0.01)

        // 5. Session expiration (err_code 6 on heartbeat) triggers automatic re-handshake
        let expiredRes = driver.ingestNotification(MockYanxinFrameBuilder.errorReply(errCmd: 0x01, errCode: 6), into: &tel, config: cfg, now: now, uptime: 11.20)
        XCTAssertNotNil(expiredRes.diagnosticMessage)
        let reHsPlan = driver.nextReadOnlyFrames(uptime: 11.45, connectedAtUptime: 10.0, lastValidFrameUptime: 10.50, lastWriteUptime: 11.10, currentTelemetry: tel, config: cfg)
        XCTAssertEqual(reHsPlan.frames.count, 1)
        XCTAssertEqual(reHsPlan.frames[0].data[5], 0x0F) // reuses locked handshake cmd

        // 6. Password rejection diagnostic & password sanitization + JSON backward compatibility
        let pwDriver = YanxinControllerDriver()
        var pwTel = ExternalControllerTelemetry()
        _ = pwDriver.initialReadOnlyFrames(config: cfg)
        let pwErr = pwDriver.ingestNotification(MockYanxinFrameBuilder.errorReply(errCmd: 0x1F, errCode: 6), into: &pwTel, config: cfg, now: now, uptime: 12.0)
        XCTAssertTrue(pwErr.diagnosticMessage?.contains("密码") == true)

        XCTAssertEqual(ExternalControllerConfig(yanxinPassword: "Ab1!").normalized().yanxinPassword, "Ab1!")
        XCTAssertEqual(ExternalControllerConfig(yanxinPassword: "123").normalized().yanxinPassword, "")
        XCTAssertEqual(ExternalControllerConfig(yanxinPassword: "12345").normalized().yanxinPassword, "")
        XCTAssertEqual(ExternalControllerConfig(yanxinPassword: "中文密码").normalized().yanxinPassword, "")

        let legacyJson = #"{"enabled":true,"kind":"yanxin","deviceNameHint":"X800"}"#.data(using: .utf8)!
        let decodedLegacy = try JSONDecoder().decode(ExternalControllerConfig.self, from: legacyJson)
        XCTAssertEqual(decodedLegacy.kind, .yanxin)
        XCTAssertEqual(decodedLegacy.yanxinPassword, "")

        // 7. End-to-end ExternalControllerBLEClient atomic reconnect when yanxinPassword changes
        let mockTransport = MockControllerBLETransport()
        let client = ExternalControllerBLEClient(transport: mockTransport, timing: .init(staleFrameTimeoutSec: 5.0, watchdogTickSec: 0.2))
        let yxClientCfg = ExternalControllerConfig(enabled: true, kind: .yanxin, deviceNameHint: "X800", yanxinPassword: "")
        client.connect(config: yxClientCfg)
        client.syncBarrier()
        XCTAssertEqual(mockTransport.connectCount, 1)
        client.updateConfig(ExternalControllerConfig(enabled: true, kind: .yanxin, deviceNameHint: "X800", yanxinPassword: "1234"))
        client.syncBarrier()
        XCTAssertEqual(mockTransport.connectCount, 2)
        client.disconnect()
        client.syncBarrier()
    }
}
