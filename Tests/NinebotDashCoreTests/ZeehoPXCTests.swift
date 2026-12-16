// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import CoreMedia
import CoreVideo
import Foundation
import XCTest
@testable import NinebotDashCore

final class ZeehoPXCTests: XCTestCase {

    func testZeehoSixTwoInchModelSpecsAnd60FpsOption() {
        let model = NinebotDashboardModel.zeehoSixTwoInch
        XCTAssertEqual(model.brand, .zeeho)
        XCTAssertTrue(DashboardBrand.zeeho.isCastingSupported)
        XCTAssertEqual(model.screenSize, .sixTwoInch)
        XCTAssertEqual(model.width, 1024)
        XCTAssertEqual(model.height, 480)
        XCTAssertEqual(model.codec, .h264ZeehoTCP)
        XCTAssertEqual(model.defaultIP, "192.168.0.1")
        XCTAssertEqual(model.maxFps, 60)
        XCTAssertEqual(model.availableFpsOptions, [12, 15, 20, 25, 30, 60])
        XCTAssertTrue(NinebotDashboardModel.isKnownDefaultIP("192.168.0.1"))
        XCTAssertEqual(model.recommendedBitrate(forFps: 25), 2_500_000)
        XCTAssertEqual(model.recommendedBitrate(forFps: 30), 3_000_000)
        XCTAssertEqual(model.recommendedBitrate(forFps: 60), 6_000_000)

        // Ninebot models must keep original 12..30 selectable options (without 60)
        for nb in [NinebotDashboardModel.fiveInch, .fourThreeInch, .sevenInch] {
            XCTAssertEqual(nb.brand, .ninebot)
            XCTAssertEqual(nb.availableFpsOptions, [12, 15, 20, 25, 30])
            XCTAssertFalse(nb.availableFpsOptions.contains(60))
        }

        // All themes render cleanly at 1024x480 for temporary testing
        let renderer = DashboardRenderer()
        let snap = TelemetrySnapshot(
            speedKmh: 62.5, maxSpeedKmh: 78.0, avgSpeedKmh: 41.2,
            tripDistanceKm: 14.3, tripDurationSec: 1200,
            longitudinalG: 0.25, telemetrySource: .gpsIMU,
            batteryLevel: 0.85, timestamp: Date(), isSimulated: true,
            dashboardConnected: true, maxScaleKmh: 80
        )
        for theme in DashboardTheme.allCases {
            if theme.capabilities.isReactiveLayout && theme.compatibility.supports(brand: .zeeho) {
                XCTAssertTrue(theme.compatibility.supports(model: model), "\(theme.rawValue) should support ZEEHO 6.2\"")
            }
            let pb = renderer.renderPixelBuffer(snapshot: snap, theme: theme, screenProfile: model.screenProfile)
            XCTAssertNotNil(pb, "\(theme.rawValue) failed to render at 1024x480")
            if let pb {
                XCTAssertEqual(CVPixelBufferGetWidth(pb), 1024)
                XCTAssertEqual(CVPixelBufferGetHeight(pb), 480)
            }
        }
        XCTAssertFalse(DashboardTheme.gearShift.compatibility.supports(model: model), "gearshift is Ninebot BLE exclusive and must not support ZEEHO 6.2\"")
    }

    func testZeeho62MediaSizeNegotiation() {
        XCTAssertEqual(
            ZeehoFrameSize.negotiateSixTwoInch(reported: ZeehoFrameSize(width: 1024, height: 480)),
            ZeehoFrameSize(width: 1024, height: 480)
        )
        XCTAssertEqual(
            ZeehoFrameSize.negotiateSixTwoInch(reported: ZeehoFrameSize(width: 1024, height: 488)),
            ZeehoFrameSize(width: 1024, height: 480)
        )
        XCTAssertEqual(
            ZeehoFrameSize.negotiateSixTwoInch(reported: ZeehoFrameSize(width: 1024, height: 484)),
            ZeehoFrameSize(width: 1024, height: 484)
        )
        XCTAssertEqual(
            ZeehoFrameSize.negotiateSixTwoInch(reported: ZeehoFrameSize(width: 2048, height: 968)),
            ZeehoFrameSize(width: 2048, height: 968)
        )
        XCTAssertEqual(
            ZeehoFrameSize.negotiateSixTwoInch(reported: ZeehoFrameSize(width: 1600, height: 770)),
            ZeehoFrameSize(width: 1600, height: 770)
        )
        XCTAssertNil(ZeehoFrameSize.negotiateSixTwoInch(reported: ZeehoFrameSize(width: 1023, height: 480)))
        XCTAssertNil(ZeehoFrameSize.negotiateSixTwoInch(reported: ZeehoFrameSize(width: 480, height: 1024)))
        XCTAssertNil(ZeehoFrameSize.negotiateSixTwoInch(reported: ZeehoFrameSize(width: 200, height: 100)))
    }

    func testZeehoWireFramingAndDiscoveryCandidates() throws {
        // Control frame + trailing NUL JSON + identifier preservation
        var rawJson = try ZeehoPXCProtocol.encodeJSON(["status": true])
        rawJson.append(0x00)
        let encodedCtrl = try ZeehoPXCProtocol.encodeControl(0x7000_0011, identifier: 42, payload: rawJson)
        var offset = 0
        let decodedCtrl = try ZeehoPXCProtocol.readControl { count in
            let slice = encodedCtrl[offset..<(offset + count)]
            offset += count
            return Data(slice)
        }
        XCTAssertEqual(decodedCtrl.command, 0x7000_0011)
        XCTAssertEqual(decodedCtrl.identifier, 42)
        let obj = try ZeehoPXCProtocol.decodeJSONObject(decodedCtrl.payload)
        XCTAssertEqual(obj["status"] as? Bool, true)

        // Bad XOR checksum must throw
        var corrupted = encodedCtrl
        corrupted[8] ^= 0xFF
        var badOffset = 0
        XCTAssertThrowsError(try ZeehoPXCProtocol.readControl { count in
            let slice = corrupted[badOffset..<(badOffset + count)]
            badOffset += count
            return Data(slice)
        })

        // Auxiliary + media config
        let cfgPayload = ZeehoPXCProtocol.encodeMediaConfiguration(size: ZeehoFrameSize(width: 1024, height: 480))
        XCTAssertEqual(cfgPayload.count, 8)
        XCTAssertEqual(ZeehoPXCProtocol.uint32LE(cfgPayload, 0), 2)
        XCTAssertEqual(ZeehoPXCProtocol.uint16LE(cfgPayload, 4), 1024)
        XCTAssertEqual(ZeehoPXCProtocol.uint16LE(cfgPayload, 6), 480)

        let auxBytes = try ZeehoPXCProtocol.encodeAuxiliary(0x11, token: 99, payload: cfgPayload)
        var auxOff = 0
        let auxDecoded = try ZeehoPXCProtocol.readAuxiliary { count in
            let slice = auxBytes[auxOff..<(auxOff + count)]
            auxOff += count
            return Data(slice)
        }
        XCTAssertEqual(auxDecoded.command, 0x11)
        XCTAssertEqual(auxDecoded.token, 99)
        XCTAssertEqual(auxDecoded.payload, cfgPayload)

        // H.264 pull packet first-frame 8-byte zero prefix vs subsequent frames
        let fakeAnnexB = Data([0x00, 0x00, 0x00, 0x01, 0x67, 0x42, 0x00, 0x1F])
        let firstPkt = try ZeehoPXCProtocol.encodeH264Frame(fakeAnnexB, includePrefix: true)
        XCTAssertEqual(firstPkt.prefix(8), Data(repeating: 0, count: 8))
        XCTAssertEqual(ZeehoPXCProtocol.uint32LE(firstPkt, 8), UInt32(fakeAnnexB.count))
        XCTAssertEqual(firstPkt.suffix(fakeAnnexB.count), fakeAnnexB)

        let nextPkt = try ZeehoPXCProtocol.encodeH264Frame(fakeAnnexB, includePrefix: false)
        XCTAssertEqual(nextPkt.count, 4 + fakeAnnexB.count)
        XCTAssertEqual(ZeehoPXCProtocol.uint32LE(nextPkt, 0), UInt32(fakeAnnexB.count))

        // MotoPlay extension ack
        let extAck = try ZeehoPXCProtocol.extensionAckReply(for: .init(command: 0x103b0, identifier: 7))
        XCTAssertNotNil(extAck)

        // Subnet discovery candidates order
        let cands = ZeehoPXCDiscovery.candidates(
            localIP: "192.168.43.105",
            netmask: "255.255.255.0",
            preferredIP: "192.168.43.20",
            previousIP: "192.168.43.10"
        )
        XCTAssertFalse(cands.contains("192.168.43.105"))
        XCTAssertEqual(cands[0], "192.168.43.20")
        XCTAssertEqual(cands[1], "192.168.43.10")
        XCTAssertEqual(cands[2], "192.168.43.1")
        XCTAssertEqual(cands[3], "192.168.43.254")
        XCTAssertEqual(cands.count, 253)
    }

    func testZeehoRSAIdentitySignAndVerify() throws {
        let identity = try ZeehoPXCIdentity.generate()
        let pub = try identity.publicKeySPKIDER()
        // DER SEQUENCE tag + non-empty SPKI blob
        XCTAssertEqual(pub.first, 0x30)
        XCTAssertGreaterThan(pub.count, 250)

        let huid = "ZEEHO-TEST-HUID-123456"
        let sig = try identity.signHUID(huid)
        XCTAssertEqual(sig.count, 256)
        XCTAssertNoThrow(try identity.verifyHUIDSignature(sig, huid: huid))
        XCTAssertThrowsError(try identity.verifyHUIDSignature(sig, huid: "WRONG-HUID"))
    }

    func testZeehoLoopbackHandshakeAndPullVideoFlow() throws {
        let identity = try ZeehoPXCIdentity.generate()
        for (reported, expected) in [
            (ZeehoFrameSize(width: 1024, height: 480), ZeehoFrameSize(width: 1024, height: 480)),
            (ZeehoFrameSize(width: 1024, height: 488), ZeehoFrameSize(width: 1024, height: 480)),
            (ZeehoFrameSize(width: 1024, height: 484), ZeehoFrameSize(width: 1024, height: 484)),
            (ZeehoFrameSize(width: 1600, height: 770), ZeehoFrameSize(width: 1600, height: 770))
        ] {
            try runSimulatedInstrumentCase(
                identity: identity,
                reported: reported,
                expected: expected
            )
        }
    }

    private func runSimulatedInstrumentCase(
        identity: ZeehoPXCIdentity,
        reported: ZeehoFrameSize,
        expected: ZeehoFrameSize
    ) throws {
        // Reserve an ephemeral announcement port for the mock instrument and pick unused ports for reverse channels.
        let announceServer = try ZeehoTCPSocket.create()
        defer { announceServer.close() }
        try announceServer.listen(localIP: "127.0.0.1", port: 0)
        let announcePort = try announceServer.localPort

        // Grab 3 free local ports then release them immediately before ZeehoPXCConnection binds them.
        func reserveFreePort() throws -> UInt16 {
            let s = try ZeehoTCPSocket.create()
            defer { s.close() }
            try s.listen(localIP: "127.0.0.1", port: 0)
            return try s.localPort
        }
        let ctrlPort = try reserveFreePort()
        let auxPort = try reserveFreePort()
        let vidPort = try reserveFreePort()
        let ports = ZeehoPXCPorts(control: ctrlPort, auxiliary: auxPort, video: vidPort, announcement: announcePort)

        let firstFramePayload = Data([0x00, 0x00, 0x00, 0x01, 0x67, 0x42, 0x00, 0x1F, 0x00, 0x00, 0x00, 0x01, 0x68, 0xCE, 0x3C, 0x80, 0x00, 0x00, 0x00, 0x01, 0x65, 0x88, 0x84])
        let secondFramePayload = Data([0x00, 0x00, 0x00, 0x01, 0x41, 0x9A, 0x22, 0x11])

        let instrumentDone = expectation(description: "mock instrument finished \(reported)")
        var instrumentError: Error?
        var observedStopControl = false

        DispatchQueue.global(qos: .userInitiated).async {
            var ctrlSock: ZeehoTCPSocket?
            var revCtrlSock: ZeehoTCPSocket?
            var auxSock: ZeehoTCPSocket?
            var vidSock: ZeehoTCPSocket?
            defer {
                ctrlSock?.close()
                revCtrlSock?.close()
                auxSock?.close()
                vidSock?.close()
                instrumentDone.fulfill()
            }
            do {
                // 1. Accept TCP 10930 announcement from phone
                let ann = try announceServer.accept(expectedRemoteIP: "127.0.0.1")
                defer { ann.close() }
                let annReq = try ZeehoPXCProtocol.readControl { try ann.readExactly($0, timeout: 5) }
                guard annReq.command == 0x7000_0010 else {
                    throw ZeehoPXCError.protocolFailure("unexpected announce cmd \(annReq.command)")
                }
                let annReply = try ZeehoPXCProtocol.encodeControl(0x7000_0011, payload: ZeehoPXCProtocol.encodeJSON(["status": true]))
                try ann.write(annReply)

                // 2. Reverse-connect control channel and perform 0x10000 + 0x10010 RSA challenge
                let c1 = try ZeehoTCPSocket.create()
                ctrlSock = c1
                try c1.connect(localIP: "127.0.0.1", remoteIP: "127.0.0.1", port: ctrlPort, timeout: 5)
                try c1.write(ZeehoPXCProtocol.encodeControl(0x10000, identifier: 1))
                let r10001 = try ZeehoPXCProtocol.readControl { try c1.readExactly($0, timeout: 5) }
                guard r10001.command == 0x10001, r10001.identifier == 1 else {
                    throw ZeehoPXCError.protocolFailure("bad 0x10001")
                }

                let huid = "MOCK-ZEEHO-HUID-\(reported.height)"
                let infoReq = try ZeehoPXCProtocol.encodeControl(
                    0x10010,
                    identifier: 2,
                    payload: ZeehoPXCProtocol.encodeJSON([
                        "HUName": "ZEEHO-A1B2C3",
                        "HUID": huid,
                        "supportScreenMirroring": true
                    ])
                )
                try c1.write(infoReq)
                let infoReply = try ZeehoPXCProtocol.readControl { try c1.readExactly($0, timeout: 5) }
                guard infoReply.command == 0x10011, infoReply.identifier == 2 else {
                    throw ZeehoPXCError.protocolFailure("bad 0x10011")
                }
                let infoObj = try ZeehoPXCProtocol.decodeJSONObject(infoReply.payload)
                guard let encryptedHuidB64 = infoObj["encryptedHUID"] as? String,
                      let sigBytes = Data(base64Encoded: encryptedHuidB64) else {
                    throw ZeehoPXCError.protocolFailure("missing encryptedHUID")
                }
                try identity.verifyHUIDSignature(sigBytes, huid: huid)

                // 3. Reverse-connect auxiliary channel: 0x10 media config + 0x70 start
                let a1 = try ZeehoTCPSocket.create()
                auxSock = a1
                try a1.connect(localIP: "127.0.0.1", remoteIP: "127.0.0.1", port: auxPort, timeout: 5)
                var mediaReqPayload = Data(count: 32)
                mediaReqPayload[0] = UInt8(reported.width & 0xFF)
                mediaReqPayload[1] = UInt8((reported.width >> 8) & 0xFF)
                mediaReqPayload[2] = UInt8(reported.height & 0xFF)
                mediaReqPayload[3] = UInt8((reported.height >> 8) & 0xFF)
                mediaReqPayload.append(Data(encryptedHuidB64.utf8))
                try a1.write(ZeehoPXCProtocol.encodeAuxiliary(0x10, token: 11, payload: mediaReqPayload))
                let mediaReply = try ZeehoPXCProtocol.readAuxiliary { try a1.readExactly($0, timeout: 5) }
                guard mediaReply.command == 0x11,
                      mediaReply.token == 11,
                      mediaReply.payload.count == 8,
                      ZeehoPXCProtocol.uint32LE(mediaReply.payload, 0) == 2,
                      Int(ZeehoPXCProtocol.uint16LE(mediaReply.payload, 4)) == expected.width,
                      Int(ZeehoPXCProtocol.uint16LE(mediaReply.payload, 6)) == expected.height else {
                    throw ZeehoPXCError.protocolFailure("unexpected 0x11 reply")
                }

                try a1.write(ZeehoPXCProtocol.encodeAuxiliary(0x70, token: 12))
                let startReply = try ZeehoPXCProtocol.readAuxiliary { try a1.readExactly($0, timeout: 5) }
                guard startReply.command == 0x71, startReply.token == 12 else {
                    throw ZeehoPXCError.protocolFailure("bad 0x71")
                }

                // 4. Reverse-connect 2nd control socket for 0x20000 -> verify 0x20590 {"control": 1}
                let c2 = try ZeehoTCPSocket.create()
                revCtrlSock = c2
                try c2.connect(localIP: "127.0.0.1", remoteIP: "127.0.0.1", port: ctrlPort, timeout: 5)
                try c2.write(ZeehoPXCProtocol.encodeControl(0x20000, identifier: 3))
                var sawStartMirror = false
                for _ in 0..<8 {
                    let msg = try ZeehoPXCProtocol.readControl { try c2.readExactly($0, timeout: 5) }
                    if msg.command == 0x20590 {
                        let o = try ZeehoPXCProtocol.decodeJSONObject(msg.payload)
                        if (o["control"] as? Int) == 1 {
                            sawStartMirror = true
                            break
                        }
                    }
                }
                guard sawStartMirror else {
                    throw ZeehoPXCError.protocolFailure("did not receive 0x20590 control=1")
                }

                // 5. Reverse-connect video socket and pull two H.264 frames with 0x0072
                let v1 = try ZeehoTCPSocket.create()
                vidSock = v1
                try v1.connect(localIP: "127.0.0.1", remoteIP: "127.0.0.1", port: vidPort, timeout: 5)

                // Pull frame 1 (must include 8 zero prefix bytes)
                try v1.write(ZeehoPXCProtocol.encodeAuxiliary(0x72, token: 0))
                let prefix = try v1.readExactly(8, timeout: 5)
                guard prefix == Data(repeating: 0, count: 8) else {
                    throw ZeehoPXCError.protocolFailure("first frame missing 8-byte zero prefix")
                }
                let len1 = Int(ZeehoPXCProtocol.uint32LE(try v1.readExactly(4, timeout: 5), 0))
                let data1 = try v1.readExactly(len1, timeout: 5)
                guard data1 == firstFramePayload else {
                    throw ZeehoPXCError.protocolFailure("frame 1 payload mismatch")
                }

                // Pull frame 2 (must NOT include 8 zero prefix bytes)
                try v1.write(ZeehoPXCProtocol.encodeAuxiliary(0x72, token: 0))
                let len2 = Int(ZeehoPXCProtocol.uint32LE(try v1.readExactly(4, timeout: 5), 0))
                let data2 = try v1.readExactly(len2, timeout: 5)
                guard data2 == secondFramePayload else {
                    throw ZeehoPXCError.protocolFailure("frame 2 payload mismatch")
                }

                // 6. Wait for graceful 0x20590 {"control": 0} on close
                for _ in 0..<4 {
                    let msg = try ZeehoPXCProtocol.readControl { try c2.readExactly($0, timeout: 5) }
                    if msg.command == 0x20590 {
                        let o = try ZeehoPXCProtocol.decodeJSONObject(msg.payload)
                        if (o["control"] as? Int) == 0 {
                            observedStopControl = true
                            break
                        }
                    }
                }
            } catch {
                instrumentError = error
            }
        }

        let conn = ZeehoPXCConnection(
            localIP: "127.0.0.1",
            targetIP: "127.0.0.1",
            ports: ports,
            phone: ZeehoPhoneInfo(packageName: "com.zyfzsi.NinebotDash.test"),
            identityProvider: { identity },
            autoDiscoverOnSubnet: false,
            log: { _ in }
        )
        defer { conn.close() }

        let negotiated = try conn.start()
        XCTAssertEqual(negotiated.targetIP, "127.0.0.1")
        XCTAssertEqual(negotiated.mediaSize, expected)
        XCTAssertEqual(negotiated.huName, "ZEEHO-A1B2C3")

        _ = try conn.waitForH264Request(timeout: 5)
        _ = try conn.sendH264(firstFramePayload)

        _ = try conn.waitForH264Request(timeout: 5)
        _ = try conn.sendH264(secondFramePayload)

        conn.close()
        wait(for: [instrumentDone], timeout: 10.0)
        if let instrumentError {
            XCTFail("Mock instrument failed: \(instrumentError)")
        }
        XCTAssertTrue(observedStopControl, "Expected graceful 0x20590 control=0 on close")
    }

    func testZeehoFullRangeEncoderAt1024x484SixtyFpsAndIsotropicViewport() throws {
        // 1. Verify isotropic 848x432 -> 942x480 viewport keeps pure-black left/right side margins
        let renderer = DashboardRenderer()
        var snap = TelemetrySnapshot()
        snap.speedKmh = 42
        snap.maxScaleKmh = 100
        guard let rendered = renderer.renderPixelBuffer(
            snapshot: snap,
            theme: .motoSport,
            screenProfile: .zeehoSixTwoInch
        ) else {
            return XCTFail("Failed to render MotoSport for ZEEHO 6.2-inch")
        }
        XCTAssertEqual(CVPixelBufferGetWidth(rendered), 1024)
        XCTAssertEqual(CVPixelBufferGetHeight(rendered), 480)
        CVPixelBufferLockBaseAddress(rendered, .readOnly)
        if let base = CVPixelBufferGetBaseAddress(rendered) {
            let ptr = base.assumingMemoryBound(to: UInt8.self)
            let bpr = CVPixelBufferGetBytesPerRow(rendered)
            // Far-left margin x=10, y=240 must be pure black (0,0,0)
            let leftOff = 240 * bpr + 10 * 4
            XCTAssertEqual(Int(ptr[leftOff]) + Int(ptr[leftOff + 1]) + Int(ptr[leftOff + 2]), 0)
            // Far-right margin x=1014, y=240 must be pure black (0,0,0)
            let rightOff = 240 * bpr + 1014 * 4
            XCTAssertEqual(Int(ptr[rightOff]) + Int(ptr[rightOff + 1]) + Int(ptr[rightOff + 2]), 0)
        }
        CVPixelBufferUnlockBaseAddress(rendered, .readOnly)

        // 2. Scale 1024x480 -> AE6 1024x484 and encode with ZEEHO full-range 60 FPS encoder
        let scaler = NinebotFrameScaler()
        guard let ae6Buf = scaler.scalePixelBuffer(rendered, toWidth: 1024, height: 484) else {
            return XCTFail("Failed to scale 1024x480 -> 1024x484")
        }
        var frames: [EncodedH264Frame] = []
        let lock = NSLock()
        let encoder = try NinebotH264Encoder(
            width: 1024,
            height: 484,
            fps: 60,
            bitrate: 6_000_000,
            fullRangeYUV: true,
            prioritizeSpeed: true,
            keyframeIntervalSec: 1.0
        ) { res in
            if case .success(let f) = res {
                lock.withLock { frames.append(f) }
            }
        }
        defer { encoder.invalidate() }

        for idx in 0..<3 {
            try encoder.encode(
                ae6Buf,
                pts: CMTime(value: CMTimeValue(idx), timescale: 60),
                forceKeyframe: idx == 0,
                frameDurationSec: nil
            )
            encoder.flush()
        }
        let collected = lock.withLock { frames }
        XCTAssertGreaterThanOrEqual(collected.count, 3)
        XCTAssertTrue(collected[0].isKeyframe)
        XCTAssertTrue(AnnexBConverter.containsNALType(7, in: collected[0].annexB))
        XCTAssertTrue(AnnexBConverter.containsNALType(8, in: collected[0].annexB))
    }

    func testZeehoAE3FiveInchModelRenderAllThemesAndEncode60Fps() throws {
        let model = NinebotDashboardModel.zeehoAE3FiveInch
        XCTAssertEqual(model.brand, .zeeho)
        XCTAssertEqual(model.screenSize, .sixTwoInch)
        XCTAssertEqual(model.width, 1600)
        XCTAssertEqual(model.height, 770)
        XCTAssertEqual(model.codec, .h264ZeehoTCP)
        XCTAssertEqual(model.defaultIP, "192.168.49.1")
        XCTAssertEqual(model.recommendedFps, 30)
        XCTAssertEqual(model.maxFps, 60)
        XCTAssertEqual(model.availableFpsOptions, [12, 15, 20, 25, 30, 60])
        XCTAssertEqual(DashScreenProfile.fromKey("zeehoae3"), .zeehoAE3FiveInch)
        XCTAssertEqual(DashScreenProfile.fromKey("1600x770"), .zeehoAE3FiveInch)
        XCTAssertEqual(model.screenProfile, .zeehoAE3FiveInch)

        let renderer = DashboardRenderer()
        let snap = TelemetrySnapshot(
            speedKmh: 54.0, maxSpeedKmh: 76.0, avgSpeedKmh: 38.5,
            tripDistanceKm: 11.2, tripDurationSec: 960,
            longitudinalG: 0.2, telemetrySource: .gpsIMU,
            batteryLevel: 0.82, timestamp: Date(), isSimulated: true,
            dashboardConnected: true, maxScaleKmh: 80
        )
        var sampleBuffer: CVPixelBuffer?
        for theme in DashboardTheme.allCases {
            if theme.capabilities.isReactiveLayout && theme.compatibility.supports(brand: .zeeho) {
                XCTAssertTrue(theme.compatibility.supports(model: model), "\(theme.rawValue) should support ZEEHO AE3")
            }
            let pb = renderer.renderPixelBuffer(snapshot: snap, theme: theme, screenProfile: model.screenProfile)
            XCTAssertNotNil(pb, "\(theme.rawValue) failed to render at 1600x770")
            if let pb {
                XCTAssertEqual(CVPixelBufferGetWidth(pb), 1600)
                XCTAssertEqual(CVPixelBufferGetHeight(pb), 770)
                if sampleBuffer == nil { sampleBuffer = pb }
            }
        }
        XCTAssertFalse(DashboardTheme.gearShift.compatibility.supports(model: model), "gearshift is Ninebot BLE exclusive and must not support ZEEHO AE3")

        let pb = try XCTUnwrap(sampleBuffer)
        var frames: [EncodedH264Frame] = []
        let lock = NSLock()
        let encoder = try NinebotH264Encoder(
            width: 1600,
            height: 770,
            fps: 60,
            bitrate: 15_000_000,
            fullRangeYUV: true,
            prioritizeSpeed: true,
            keyframeIntervalSec: 1.0
        ) { res in
            if case .success(let f) = res {
                lock.withLock { frames.append(f) }
            }
        }
        defer { encoder.invalidate() }

        for idx in 0..<2 {
            try encoder.encode(
                pb,
                pts: CMTime(value: CMTimeValue(idx), timescale: 60),
                forceKeyframe: idx == 0,
                frameDurationSec: nil
            )
            encoder.flush()
        }
        let collected = lock.withLock { frames }
        XCTAssertGreaterThanOrEqual(collected.count, 2)
        XCTAssertTrue(collected[0].isKeyframe)
        XCTAssertTrue(AnnexBConverter.containsNALType(7, in: collected[0].annexB))
        XCTAssertTrue(AnnexBConverter.containsNALType(8, in: collected[0].annexB))
    }
}
