// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core

import com.zyfzsi.ninebotdash.core.battery.*
import com.zyfzsi.ninebotdash.core.ble.*
import com.zyfzsi.ninebotdash.core.controller.*
import com.zyfzsi.ninebotdash.core.navigation.*
import com.zyfzsi.ninebotdash.core.stream.*
import com.zyfzsi.ninebotdash.core.telemetry.*
import com.zyfzsi.ninebotdash.core.update.*
import org.junit.Assert.*
import org.junit.Test
import java.io.File
import java.util.concurrent.atomic.AtomicReference
import kotlin.math.abs

class NinebotDashCoreTest {
    companion object {
        private const val VEC_SN = "TEST0000000001"
        private const val VEC_BLE_KEY_HEX_16 = "00112233445566778899aabbccddeeff"
        private const val VEC_BLE_KEY_HEX_32 = "00112233445566778899aabbccddeeff112233445566778899aabbccddeeff00"
        private val VEC_AUTH_PARAM = byteArrayOf(
            0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17,
            0x18, 0x19, 0x1A, 0x1B, 0x1C, 0x1D, 0x1E, 0x1F
        )
    }

    @Test
    fun testHeartbeatPacketAndReplyParsing() {
        val hb = NinebotPacketizer.makeHeartbeat(42L)
        assertEquals(20, hb.size)
        assertEquals(0x85, hb[0].toInt() and 0xFF)
        assertEquals(0xCC, hb[1].toInt() and 0xFF)
        assertEquals(0x04, hb[3].toInt() and 0xFF)
        assertEquals(42, hb[12].toInt() and 0xFF)
        assertEquals(0x02, hb[16].toInt() and 0xFF)

        val reply = hb.copyOf()
        reply[7] = 0x01
        assertEquals(42L, NinebotPacketizer.parseHeartbeatReply(reply))
        reply[7] = 0x00
        assertNull(NinebotPacketizer.parseHeartbeatReply(reply))
    }

    @Test
    fun testAVCCLengthBetween256And511ConvertsCleanlyAndKeyframeSpsPpsPrepend() {
        val payload = ByteArray(300) { 0x41 }
        val avcc = byteArrayOf(0x00, 0x00, 0x01, 0x2C) + payload
        val annexB = AnnexBHelper.avccToAnnexB(avcc)
        assertEquals(304, annexB.size)
        assertArrayEquals(byteArrayOf(0, 0, 0, 1), annexB.copyOfRange(0, 4))
        assertEquals(0x41, annexB[4].toInt())

        val csd = byteArrayOf(0, 0, 0, 1, 0x67, 0x42, 0, 0, 0, 1, 0x68, 0xCE.toByte())
        val idrOnly = byteArrayOf(0, 0, 0, 1, 0x65, 0x88.toByte())
        val merged = AnnexBHelper.ensureKeyframeConfig(idrOnly, isKeyframe = true, cachedSpsPps = csd)
        assertTrue(AnnexBHelper.containsNalType(7, merged))
        assertTrue(AnnexBHelper.containsNalType(8, merged))
        assertTrue(AnnexBHelper.containsNalType(5, merged))

        // Critical Android MediaCodec bugfix test: extracting SPS/PPS from an inline [SPS][PPS][IDR]
        // buffer MUST retain ONLY NAL type 7 & 8 and strip the entire IDR slice!
        val bigInlineIdr = csd + byteArrayOf(0, 0, 0, 1, 0x65) + ByteArray(2048) { 0x33 }
        val extracted = AnnexBHelper.extractSpsPps(bigInlineIdr)
        assertNotNull(extracted)
        assertTrue(AnnexBHelper.containsNalType(7, extracted!!))
        assertTrue(AnnexBHelper.containsNalType(8, extracted))
        assertFalse("extractSpsPps must NEVER include IDR slice NAL 5", AnnexBHelper.containsNalType(5, extracted))
        assertEquals(csd.size, extracted.size)

        // Separate SPS-only and PPS-only buffers merge cleanly
        val spsOnly = byteArrayOf(0, 0, 1, 0x67, 0x42, 0x00, 0x1F)
        val ppsOnly = byteArrayOf(0, 0, 0, 1, 0x68, 0xCE.toByte(), 0x3C)
        val step1 = AnnexBHelper.mergeSpsPps(null, spsOnly)
        val step2 = AnnexBHelper.mergeSpsPps(step1, ppsOnly)
        assertNotNull(step2)
        assertTrue(AnnexBHelper.containsNalType(7, step2!!))
        assertTrue(AnnexBHelper.containsNalType(8, step2))
        assertFalse(AnnexBHelper.containsNalType(5, step2))
    }

    @Test
    fun testVideoPacketizerFragmentationAndFlags() {
        val packetizer = NinebotPacketizer()
        val fakeFrame = ByteArray(3000) { 0x65 }
        val packets = packetizer.makeVideoPackets(fakeFrame, timestampMs = 12345L, isKeyframe = true)
        assertEquals(3, packets.size)
        assertEquals(1400, packets[0].size)
        assertEquals(260, packets[2].size)
        assertEquals(0x90, packets[0][0].toInt() and 0xFF)
        assertEquals(0x20, packets[0][1].toInt() and 0xFF)
        assertEquals(0x11, packets[0][17].toInt() and 0xFF)
        assertEquals(0x01, packets[1][17].toInt() and 0xFF)
        assertEquals(0xA0, packets[2][1].toInt() and 0xFF)
        assertEquals(0x09, packets[2][17].toInt() and 0xFF)
    }

    @Test
    fun testControlMessageParsingAllVariants() {
        val pong20 = NinebotPacketizer.makeHeartbeat(99L).apply { this[7] = 0x01 }
        assertEquals(NinebotPacketizer.ControlMessage.HeartbeatReply(99L, 20), NinebotPacketizer.parseControlMessage(pong20))

        val pong24 = pong20 + byteArrayOf(0x78, 0x56, 0x34, 0x12)
        pong24[3] = 0x05
        assertEquals(
            NinebotPacketizer.ControlMessage.SevenInchHeartbeatReply(99L, 0x1234_5678L, 24),
            NinebotPacketizer.parseControlMessage(pong24)
        )

        val pong16 = ByteArray(16).apply {
            this[0] = 0x85.toByte(); this[1] = 0xCC.toByte(); this[3] = 0x03; this[7] = 0x01
            this[8] = 0x6D; this[9] = 0x70; this[10] = 0x76; this[12] = 7 // "mpv"
        }
        assertEquals(
            NinebotPacketizer.ControlMessage.FourThreeHeartbeatReply(7L, 16),
            NinebotPacketizer.parseControlMessage(pong16)
        )

        val ownProbe = NinebotPacketizer.makeHeartbeat(99L)
        assertFalse(NinebotPacketizer.parseControlMessage(ownProbe) is NinebotPacketizer.ControlMessage.HeartbeatReply)

        val appLoss = ByteArray(16).apply { this[0] = 0x81.toByte(); this[1] = 0xCC.toByte(); this[12] = 7 }
        assertEquals(NinebotPacketizer.ControlMessage.AppLossReport(7L), NinebotPacketizer.parseControlMessage(appLoss))

        val appFps = ByteArray(16).apply { this[0] = 0x82.toByte(); this[1] = 0xCC.toByte(); this[12] = 15 }
        assertEquals(NinebotPacketizer.ControlMessage.AppRequestFps(15L), NinebotPacketizer.parseControlMessage(appFps))

        val bps = 600_000
        val appBitrate = ByteArray(16).apply {
            this[0] = 0x83.toByte(); this[1] = 0xCC.toByte()
            this[12] = (bps and 0xFF).toByte()
            this[13] = ((bps ushr 8) and 0xFF).toByte()
            this[14] = ((bps ushr 16) and 0xFF).toByte()
            this[15] = ((bps ushr 24) and 0xFF).toByte()
        }
        assertEquals(NinebotPacketizer.ControlMessage.AppRequestBitrate(600_000L), NinebotPacketizer.parseControlMessage(appBitrate))

        val appMode = ByteArray(16).apply { this[0] = 0x84.toByte(); this[1] = 0xCC.toByte(); this[12] = 2 }
        assertEquals(NinebotPacketizer.ControlMessage.AppModeChange(2L), NinebotPacketizer.parseControlMessage(appMode))

        val rr = ByteArray(32).apply {
            this[0] = 0x81.toByte(); this[1] = 0xC9.toByte()
            this[12] = 26; this[13] = 0x00; this[14] = 0x01; this[15] = 0x05
        }
        assertEquals(NinebotPacketizer.ControlMessage.ReceiverReport(26, 261), NinebotPacketizer.parseControlMessage(rr))
        rr[13] = 0xFF.toByte(); rr[14] = 0xFF.toByte(); rr[15] = 0xFF.toByte()
        assertEquals(NinebotPacketizer.ControlMessage.ReceiverReport(26, -1), NinebotPacketizer.parseControlMessage(rr))

        val unk = NinebotPacketizer.parseControlMessage(byteArrayOf(0xDE.toByte(), 0xAD.toByte(), 0xBE.toByte(), 0xEF.toByte()))
        assertEquals(NinebotPacketizer.ControlMessage.Unknown(4, "de ad be ef"), unk)
    }

    @Test
    fun testCongestionGovernorEscalationDrainAndRecovery() {
        val gov = NinebotCongestionGovernor(900_000)
        assertEquals(0, gov.level)
        assertEquals(900_000, gov.effectiveBitrate)
        assertFalse(gov.isDrainingQueue)

        assertNull(gov.recordRtt(95.0, 10.0))
        val adj1 = gov.recordRtt(100.0, 11.0)
        assertEquals(1, adj1?.level)
        assertEquals(738_000, adj1?.targetBitrate)

        // Lone transient 220ms wireless jitter spike at L1 stays at L1 (never triggers half-FPS drain)
        assertNull(gov.recordRtt(220.0, 14.0))
        assertEquals(1, gov.level)
        assertFalse(gov.isDrainingQueue)
        assertNull(gov.recordRtt(55.0, 14.5))

        val adj2 = gov.recordRtt(280.0, 15.0)
        assertEquals(2, adj2?.level)
        assertEquals(585_000, adj2?.targetBitrate)
        assertEquals(true, adj2?.drainingQueue)

        assertFalse(gov.shouldSkipFrameForDrain(isKeyframe = true))
        assertTrue(gov.shouldSkipFrameForDrain(isKeyframe = false))
        assertFalse(gov.shouldSkipFrameForDrain(isKeyframe = false))
        assertTrue(gov.shouldSkipFrameForDrain(isKeyframe = false))

        val capAdj = gov.applyDashboardBitrateRequest(520_000, 16.0)
        assertEquals(520_000, capAdj?.targetBitrate)

        val lossAdj = gov.recordLossReport(18.0, "test loss")
        assertEquals(3, lossAdj?.level)
        assertEquals(450_000, lossAdj?.targetBitrate)

        assertNull(gov.recordRtt(55.0, 20.5))
        assertEquals(2, gov.recordRtt(55.0, 21.6)?.level) // 3.6s >= 3.5s fast drain exit
        assertEquals(1, gov.recordRtt(52.0, 25.2)?.level) // exits half-FPS drain
        assertFalse(gov.isDrainingQueue)
        assertNull(gov.recordRtt(48.0, 29.0)) // L1->L0 still waits full 6.0s
        assertEquals(0, gov.recordRtt(48.0, 31.3)?.level)
        assertEquals(900_000, gov.effectiveBitrate)
        assertFalse(gov.isDrainingQueue)

        // L0->L1 still reacts to a single >=180ms spike and L1->L2 reacts to 2x consecutive >=120ms
        val gov2 = NinebotCongestionGovernor(900_000)
        assertEquals(1, gov2.recordRtt(185.0, 1.0)?.level)
        assertNull(gov2.recordRtt(130.0, 4.0))
        assertEquals(2, gov2.recordRtt(125.0, 5.0)?.level)

        // Stale dashboard bitrate cap applied while already at level 0 expires cleanly
        assertEquals(550_000, gov.applyDashboardBitrateRequest(550_000, 40.0)?.targetBitrate)
        assertNull(gov.recordRtt(50.0, 46.0))
        val capCleared = gov.recordRtt(50.0, 50.5)
        assertEquals(0, capCleared?.level)
        assertEquals(900_000, capCleared?.targetBitrate)
        assertNull(gov.dashboardBitrateCap)
    }

    @Test
    fun testDashboardFrameGateKeepsRainBannerSmoothWhenParked() {
        val gate = DashboardFrameGate(0.5)
        val alert = WeatherReading(conditionText = "小雨", rainAlert = WeatherReading.ALERT_RAINING_NOW, alertText = "正在下小雨 · 注意路滑", alertSinceSec = 1000.0)
        val parked = TelemetrySnapshot(speedKmh = 0.0, longitudinalG = 0.01, vehiclePowerWatts = 0.0, isSimulated = false, timestampMs = 1_000_000L, weather = alert)
        assertTrue(gate.shouldSend(parked, DashboardTheme.HYPERDRIVE, 50.0))
        // Banner window (0..12.5 s after alertSinceSec): every frame goes out, no 2 FPS throttle.
        assertTrue(gate.shouldSend(parked.copy(timestampMs = 1_000_070L), DashboardTheme.HYPERDRIVE, 50.07))
        assertTrue(gate.shouldSend(parked.copy(timestampMs = 1_011_800L), DashboardTheme.HYPERDRIVE, 50.14))
        // Outside the window: back to idle throttling.
        assertFalse(gate.shouldSend(parked.copy(timestampMs = 1_030_000L), DashboardTheme.HYPERDRIVE, 50.21))
        // Next repeat 10 minutes later is smooth again.
        assertTrue(gate.shouldSend(parked.copy(timestampMs = 1_600_200L), DashboardTheme.HYPERDRIVE, 50.28))
    }

    @Test
    fun testDashboardFrameGatePreservesMotionAndFXWhileThrottlingIdle() {
        val gate = DashboardFrameGate(0.5)
        var snap = TelemetrySnapshot(
            speedKmh = 0.0, longitudinalG = 0.02, telemetrySource = TelemetrySource.VEHICLE_BLE,
            vehiclePowerWatts = 0.0, peakPowerWatts = 2500.0, vehicleBatteryPercent = 85,
            vehicleRangeKm = 52.0, bleConnected = true, isSimulated = false, dashboardConnected = true, maxScaleKmh = 80.0
        )
        assertTrue(gate.shouldSend(snap, DashboardTheme.HYPERDRIVE, 100.0))
        snap = snap.copy(longitudinalG = -0.03)
        assertFalse(gate.shouldSend(snap, DashboardTheme.HYPERDRIVE, 100.07))
        assertFalse(gate.shouldSend(snap, DashboardTheme.HYPERDRIVE, 100.25))
        assertTrue(gate.shouldSend(snap, DashboardTheme.HYPERDRIVE, 100.51))
        assertTrue(gate.shouldSend(snap, DashboardTheme.MOTO_SPORT, 100.58))

        snap = snap.copy(vehiclePowerWatts = 650.0)
        assertTrue(gate.shouldSend(snap, DashboardTheme.MOTO_SPORT, 100.65))
        assertTrue(gate.shouldSend(snap, DashboardTheme.MOTO_SPORT, 100.72))

        snap = snap.copy(vehiclePowerWatts = 0.0)
        assertTrue(gate.shouldSend(snap, DashboardTheme.MOTO_SPORT, 101.20))
        assertTrue(gate.shouldSend(snap, DashboardTheme.MOTO_SPORT, 102.60))
        assertFalse(gate.shouldSend(snap, DashboardTheme.MOTO_SPORT, 102.67))
        assertEquals(DashboardTheme.MOTO_SPORT, DashboardTheme.fromRaw("bmw"))
        assertEquals(DashboardTheme.MOTO_SPORT, DashboardTheme.fromRaw("motosport"))
        assertEquals(DashboardTheme.WARP_TUNNEL, DashboardTheme.fromRaw("warp"))
        assertTrue(DashboardTheme.WARP_TUNNEL.isContinuousDynamic)
        assertTrue(DashboardTheme.FIREFLY.isContinuousDynamic)
        assertTrue(DashboardTheme.AURORA_CHORD.isContinuousDynamic)
        assertTrue(DashboardTheme.PURE_MAP.isContinuousDynamic)
        assertTrue(DashboardTheme.PURE_MAP.isLightAppearance)
        assertTrue(DashboardTheme.PURE_MAP.capabilities.usesFullScreenMap)
        assertTrue(DashboardTheme.GEAR_SHIFT.isContinuousDynamic)
        assertTrue(DashboardTheme.GEAR_SHIFT.capabilities.requiresNinebotBLE)
        assertTrue(DashboardTheme.GEAR_SHIFT.compatibility.supports(DashboardBrand.NINEBOT))
        assertFalse(DashboardTheme.GEAR_SHIFT.compatibility.supports(DashboardBrand.ZEEHO))
        assertFalse(DashboardTheme.NAV_HUD.capabilities.usesFullScreenMap)
        assertFalse(DashboardTheme.HYPERDRIVE.isContinuousDynamic)
        assertEquals(DashboardTheme.FIREFLY, DashboardTheme.fromRaw("firefly"))
        assertEquals(DashboardTheme.PURE_MAP, DashboardTheme.fromRaw("puremap"))
        assertEquals(DashboardTheme.GEAR_SHIFT, DashboardTheme.fromRaw("gearshift"))

        snap = snap.copy(speedKmh = 18.5)
        assertTrue(gate.shouldSend(snap, DashboardTheme.HYPERDRIVE, 102.74))
        assertTrue(gate.shouldSend(snap, DashboardTheme.HYPERDRIVE, 102.81))

        // Anti-preempt mode tightens standstill keepalive from 0.5s (2 FPS) to 0.2s (5 FPS)
        val antiGate = DashboardFrameGate(0.5)
        val parked = TelemetrySnapshot(speedKmh = 0.0, longitudinalG = 0.01, vehiclePowerWatts = 0.0, isSimulated = false)
        assertTrue(antiGate.shouldSend(parked, DashboardTheme.CYBER_SPORT, 200.0, antiPreempt = true))
        assertFalse(antiGate.shouldSend(parked, DashboardTheme.CYBER_SPORT, 200.10, antiPreempt = true))
        assertTrue(antiGate.shouldSend(parked, DashboardTheme.CYBER_SPORT, 200.21, antiPreempt = true))

        // 4.3-inch JPEG anti-preempt uses gentler 0.30s (~3.3 FPS) standstill interval
        val jpegAntiGate = DashboardFrameGate(0.5)
        assertTrue(jpegAntiGate.shouldSend(parked, DashboardTheme.CYBER_SPORT, 250.0, antiPreempt = true, antiPreemptInterval = 0.30))
        assertFalse(jpegAntiGate.shouldSend(parked, DashboardTheme.CYBER_SPORT, 250.22, antiPreempt = true, antiPreemptInterval = 0.30))
        assertTrue(jpegAntiGate.shouldSend(parked, DashboardTheme.CYBER_SPORT, 250.31, antiPreempt = true, antiPreemptInterval = 0.30))

        // Continuous dynamic theme keeps smooth ~12.5 FPS idle cadence when parked
        val dynamicGate = DashboardFrameGate(0.5)
        assertTrue(dynamicGate.shouldSend(parked, DashboardTheme.WARP_TUNNEL, 300.0))
        assertFalse(dynamicGate.shouldSend(parked, DashboardTheme.WARP_TUNNEL, 300.04))
        assertTrue(dynamicGate.shouldSend(parked, DashboardTheme.WARP_TUNNEL, 300.09))
    }

    @Test
    fun testFourThreeJpegCongestionQualityLadder() {
        val gov = NinebotCongestionGovernor(900_000)
        assertEquals(60, gov.effectiveJpegQuality)
        assertFalse(gov.shouldSkipFrameForDrain(isKeyframe = false))

        val adj1 = gov.recordRtt(240.0, 10.0)
        assertEquals(1, adj1?.level)
        assertEquals(50, gov.effectiveJpegQuality)
        assertFalse(gov.isDrainingQueue)

        val adj2 = gov.recordLossReport(12.0, "发送缓冲拥塞")
        assertEquals(2, adj2?.level)
        assertEquals(42, gov.effectiveJpegQuality)
        assertTrue(gov.isDrainingQueue)
        assertTrue(gov.shouldSkipFrameForDrain(isKeyframe = false))
        assertFalse(gov.shouldSkipFrameForDrain(isKeyframe = false))

        val adj3 = gov.recordRtt(420.0, 15.0)
        assertEquals(3, adj3?.level)
        assertEquals(34, gov.effectiveJpegQuality)

        assertNull(gov.recordRtt(25.0, 16.0))
        val down2 = gov.recordRtt(25.0, 20.0)
        assertEquals(2, down2?.level)
        assertEquals(42, gov.effectiveJpegQuality)
    }

    @Test
    fun testSpeedFusionSmithPredictorAndZUPTAndDisplayAnimator() {
        val fusion = SpeedFusionEngine().apply { gpsInternalLagSeconds = 1.4 }
        var t = 10.0
        fusion.ingestGPSSpeed(0.0, 0.4, 0.08, t)
        repeat(100) {
            t += 0.02
            fusion.ingestHorizontalWorldAccel(0.0, 0.0, 0.02, t)
        }
        repeat(25) {
            t += 0.02
            fusion.ingestHorizontalWorldAccel(4.0, -2.0, 3.0, t)
        }
        assertEquals(0.0, fusion.speedKmh, 1e-6)

        val launchStart = t
        for (step in 1..150) {
            t += 0.02
            val elapsed = t - launchStart
            fusion.ingestHorizontalWorldAccel(2.5, 0.0, 0.08, t)
            if (step % 50 == 0) {
                val delayedGPS = maxOf(0.0, (elapsed - 1.5) * 2.5)
                fusion.ingestGPSSpeed(delayedGPS, 0.9, 0.08, t)
                if (step == 50) assertTrue(fusion.speedKmh > 6.5)
                if (step == 100) assertTrue(fusion.speedKmh > 14.0)
            }
        }

        val brakeStart = t
        for (step in 1..150) {
            t += 0.02
            val elapsed = t - brakeStart
            val accel = if (elapsed < 1.5) -5.0 else 0.0
            fusion.ingestHorizontalWorldAccel(accel, 0.0, 0.05, t)
            if (step % 50 == 0) {
                val staleGPS = maxOf(0.0, 7.5 - maxOf(0.0, elapsed - 1.2) * 3.5)
                fusion.ingestGPSSpeed(staleGPS, 0.9, 0.08, t)
            }
        }
        assertEquals(0.0, fusion.speedKmh, 1e-6)

        val animator = DisplayTelemetryAnimator()
        animator.step(TelemetrySnapshot(speedKmh = 26.0), 1.0 / 30.0)
        var prev = 26.0
        var maxStep = 0.0
        repeat(24) {
            val out = animator.step(TelemetrySnapshot(speedKmh = 45.0), 1.0 / 30.0)
            val d = out.speedKmh - prev
            assertTrue(d >= -0.001)
            maxStep = maxOf(maxStep, d)
            prev = out.speedKmh
        }
        assertTrue(maxStep <= 1.8)
        assertTrue(prev in 44.0..45.05)

        val bleAnim = DisplayTelemetryAnimator()
        bleAnim.step(TelemetrySnapshot(speedKmh = 0.0, telemetrySource = TelemetrySource.VEHICLE_BLE, bleConnected = true), 1.0 / 30.0)
        var bleLatest = 0.0
        repeat(6) {
            bleLatest = bleAnim.step(
                TelemetrySnapshot(speedKmh = 50.0, telemetrySource = TelemetrySource.VEHICLE_BLE, bleConnected = true),
                1.0 / 30.0
            ).speedKmh
        }
        assertTrue(bleLatest in 48.0..50.01)
    }

    @Test
    fun testSwitchToSlowerSpeedSourceDropsImmediately() {
        for (fallback in listOf(TelemetrySource.GPS_IMU, TelemetrySource.VEHICLE_BLE)) {
            val animator = DisplayTelemetryAnimator()
            val dt = 1.0 / 30.0
            fun step(speed: Double, source: TelemetrySource): Double =
                animator.step(TelemetrySnapshot(speedKmh = speed, telemetrySource = source), dt).speedKmh

            step(10.0, TelemetrySource.EXTERNAL_CONTROLLER)
            var previous = step(30.0, TelemetrySource.EXTERNAL_CONTROLLER)
            repeat(40) {
                val speed = step(12.0, fallback)
                assertTrue("Expected monotonic drop without upward overshoot ($speed <= $previous)", speed <= previous + 0.0001)
                assertTrue("Expected no undershoot below target ($speed >= 12.0)", speed >= 12.0 - 0.0001)
                previous = speed
            }
            assertEquals(12.0, previous, 0.01)
        }
    }

    @Test
    fun testV2PreCommAndAuthHandshakeAndRejections() {
        val snData = VEC_SN.toByteArray(Charsets.US_ASCII)
        val key16 = NinebotHex.decodeOrNull(VEC_BLE_KEY_HEX_16)!!
        val key32 = NinebotHex.decodeOrNull(VEC_BLE_KEY_HEX_32)!!

        // 1. Key derivation parity: 16B & 32B V2 keys produce identical session AES key
        assertArrayEquals(
            NinebotV2SessionCipher.deriveKey(key16, VEC_AUTH_PARAM),
            NinebotV2SessionCipher.deriveKey(key32, VEC_AUTH_PARAM)
        )
        assertArrayEquals(
            "0123456789ABCDEF".toByteArray(Charsets.UTF_8),
            NinebotV2SessionCipher.bleNameKeyMaterial("NINEBOT_0123456789ABCDEF")
        )

        // 2. 0x5B PRE_COMM round-trip & checksum rejection
        val session = NinebotV2ReadOnlySession(VEC_SN, VEC_SN, key16)
        val preComm5B = session.makePreCommChallenge(0x04)
        assertEquals(13, preComm5B.size)
        assertEquals(0x5A, preComm5B[0].toInt() and 0xFF)
        assertEquals(0xA5, preComm5B[1].toInt() and 0xFF)
        assertEquals(0x00, preComm5B[2].toInt() and 0xFF)

        val vehiclePre = NinebotV2SessionCipher().apply { configurePreComm(VEC_SN) }
        val dec5B = vehiclePre.decryptFrame(preComm5B)
        assertEquals(0L, dec5B.counter)
        assertArrayEquals(byteArrayOf(0x5A, 0xA5.toByte(), 0x00, 0x3E, 0x04, 0x5B, 0x00), dec5B.plain)

        val paired5B = vehiclePre.encryptMockVehiclePreCommResponse(0x04, 1, VEC_AUTH_PARAM, snData)
        val badCrc5B = paired5B.copyOf().apply { this[size - 3] = (this[size - 3].toInt() xor 0x01).toByte() }
        assertThrows(NinebotV2CryptoException.ChecksumMismatch::class.java) {
            session.handlePreCommResponse(badCrc5B, 0x04)
        }

        // 3. Unpaired vehicle (`0x5B idx == 0`) rejected immediately without ever generating 0x5C
        val unpaired5B = vehiclePre.encryptMockVehiclePreCommResponse(0x04, 0, VEC_AUTH_PARAM, snData)
        assertThrows(NinebotV2CryptoException.VehicleNotPaired::class.java) {
            session.handlePreCommResponse(unpaired5B, 0x04)
        }
        assertFalse(session.isAuthenticated)

        // 4. Valid 0x5B -> encrypted 0x5D AUTH (serial=2)
        session.reset()
        session.makePreCommChallenge(0x04)
        val auth5D = session.handlePreCommResponse(paired5B, 0x04)

        val vehicleSession = NinebotV2SessionCipher().apply { activateAuthSession(key16, VEC_AUTH_PARAM) }
        val dec5D = vehicleSession.decryptFrame(auth5D)
        assertEquals(2L, dec5D.counter)
        assertEquals(0x5D, dec5D.plain[5].toInt() and 0xFF)
        assertArrayEquals(snData, dec5D.plain.copyOfRange(7, 7 + snData.size))

        val wrongKeyVehicle = NinebotV2SessionCipher().apply {
            activateAuthSession(ByteArray(16) { 0xAA.toByte() }, VEC_AUTH_PARAM)
        }
        assertThrows(NinebotV2CryptoException.MacVerificationFailed::class.java) {
            wrongKeyVehicle.decryptFrame(auth5D)
        }

        // 5. Rejected 0x5D (`idx != 1`) throws AuthRejected
        val rej5D = vehicleSession.encryptMockVehicleAuthResponse(0x04, 0, 2L)
        val authErr = assertThrows(NinebotV2CryptoException.AuthRejected::class.java) {
            session.handleAuthResponse(rej5D, 0x04)
        }
        assertEquals(0, authErr.index)
        assertFalse(session.isAuthenticated)

        // 6. Accepted 0x5D (`idx == 1`) authenticates session
        session.reset()
        session.makePreCommChallenge(0x04)
        session.handlePreCommResponse(paired5B, 0x04)
        val ok5D = vehicleSession.encryptMockVehicleAuthResponse(0x04, 1, 2L)
        val info = session.handleAuthResponse(ok5D, 0x04)
        assertTrue(session.isAuthenticated)
        assertEquals(VEC_SN, info.sn)
        assertEquals(1, info.preCommIndex)
        assertEquals(1, info.authIndex)
    }

    @Test
    fun testV2SessionCipherRoundTripRolloverAndRejections() {
        val key16 = NinebotHex.decodeOrNull(VEC_BLE_KEY_HEX_16)!!
        val client = NinebotV2SessionCipher().apply { activateAuthSession(key16, VEC_AUTH_PARAM) }
        val vehicle = NinebotV2SessionCipher().apply { activateAuthSession(key16, VEC_AUTH_PARAM) }
        assertArrayEquals(client.aesKey, vehicle.aesKey)
        assertEquals(16, client.aesKey.size)

        val txSpeed = client.encryptRead(0x01, 0x26, 2)
        assertEquals(2L, txSpeed.counter)
        val vehDecSpeed = vehicle.decryptFrame(txSpeed.wire)
        assertEquals(2L, vehDecSpeed.counter)
        assertArrayEquals(byteArrayOf(0x5A, 0xA5.toByte(), 0x01, 0x3E, 0x01, 0x01, 0x26, 0x02), vehDecSpeed.plain)

        val rxWire = vehicle.encryptMockVehicleReadResponse(0x01, 0x26, byteArrayOf(0xFF.toByte(), 0x00), 2L)
        val dec = client.decryptFrame(rxWire)
        assertEquals(2L, dec.counter)
        assertEquals("5aa502013e0426ff00", NinebotHex.encode(dec.plain))

        val txPower = client.encryptRead(0x01, 0xBD, 2)
        assertEquals(3L, txPower.counter)
        val vehDecPower = vehicle.decryptFrame(txPower.wire)
        assertEquals(3L, vehDecPower.counter)
        assertArrayEquals(byteArrayOf(0x5A, 0xA5.toByte(), 0x01, 0x3E, 0x01, 0x01, 0xBD.toByte(), 0x02), vehDecPower.plain)

        val badMac = vehicle.encryptMockVehicleReadResponse(0x01, 0xBD, byteArrayOf(0x94.toByte(), 0xFD.toByte()), 3L)
            .also { it[it.size - 3] = (it[it.size - 3].toInt() xor 0x01).toByte() }
        assertThrows(NinebotV2CryptoException.MacVerificationFailed::class.java) { client.decryptFrame(badMac) }

        val preCommWire = NinebotV2SessionCipher().apply { configurePreComm(VEC_SN) }.encryptPreComm(0x04).wire
        assertThrows(NinebotV2CryptoException.CounterZeroDowngrade::class.java) { client.decryptFrame(preCommWire) }

        assertThrows(NinebotV2CryptoException.StaleSerial::class.java) { client.decryptFrame(rxWire) }

        // 16-bit serial rollover (0xFFFF -> 0x10000) across TX & RX
        val rolloverTx = NinebotV2SessionCipher(0x0000_FFFEL, 0x0000_FFFEL).apply {
            setKeyAndAuthParamForTesting(key16, VEC_AUTH_PARAM, VEC_AUTH_PARAM)
        }
        val rolloverRx = NinebotV2SessionCipher(0x0000_FFFEL, 0x0000_FFFEL).apply {
            setKeyAndAuthParamForTesting(key16, VEC_AUTH_PARAM, VEC_AUTH_PARAM)
        }
        val encFFFF = rolloverTx.encryptRead(0x01, 0x26, 2)
        assertEquals(0x0000_FFFFL, encFFFF.counter)
        assertEquals(0x0000_FFFFL, rolloverRx.decryptFrame(encFFFF.wire).counter)

        val enc10000 = rolloverTx.encryptRead(0x01, 0x26, 2)
        assertEquals(0x0001_0000L, enc10000.counter)
        assertEquals(0x00, enc10000.wire[enc10000.wire.size - 2].toInt() and 0xFF)
        assertEquals(0x00, enc10000.wire[enc10000.wire.size - 1].toInt() and 0xFF)
        assertEquals(0x0001_0000L, rolloverRx.decryptFrame(enc10000.wire).counter)

        val exhausted = NinebotV2SessionCipher(0xFFFF_FFFFL, 0xFFFF_FFFFL).apply {
            setKeyAndAuthParamForTesting(key16, VEC_AUTH_PARAM, VEC_AUTH_PARAM)
        }
        assertThrows(NinebotV2CryptoException.SerialExhausted::class.java) { exhausted.encryptRead(0x01, 0x26, 2) }

        val rawRegen = (-620).toShort().toInt() and 0xFFFF
        val (ok, tel) = VehicleBLETelemetry().applyDecodedPayload(
            byteArrayOf((rawRegen and 0xFF).toByte(), ((rawRegen ushr 8) and 0xFF).toByte()),
            NinebotTelemetryField.POWER
        )
        assertTrue(ok)
        assertEquals(-620.0, tel.powerWatts!!, 1e-6)
        assertEquals(-620.0, tel.peakRegenWatts, 1e-6)
    }

    @Test
    fun testFrameAccumulatorSplitCoalescedAndFalseSyncResync() {
        val snData = VEC_SN.toByteArray(Charsets.US_ASCII)
        val key16 = NinebotHex.decodeOrNull(VEC_BLE_KEY_HEX_16)!!
        val preCipher = NinebotV2SessionCipher().apply { configurePreComm(VEC_SN) }
        val frame5B = preCipher.encryptMockVehiclePreCommResponse(0x04, 1, VEC_AUTH_PARAM, snData)
        val sessCipher = NinebotV2SessionCipher().apply { activateAuthSession(key16, VEC_AUTH_PARAM) }
        val rxWire = sessCipher.encryptMockVehicleReadResponse(0x01, 0x26, byteArrayOf(0xFF.toByte(), 0x00), 2L)
        val acc = NinebotFrameAccumulator()

        // Leading noise + false sync with LEN=250 (>242) must resync cleanly
        val stream = byteArrayOf(0x00, 0xFF.toByte(), 0x5A, 0x5A, 0xA5.toByte(), 0xFA.toByte()) + frame5B + rxWire
        acc.append(stream.copyOfRange(0, 16))
        assertNull(acc.extractNextFrame())
        acc.append(stream.copyOfRange(16, 42))
        assertNull(acc.extractNextFrame())
        acc.append(stream.copyOfRange(42, stream.size))

        assertArrayEquals(frame5B, acc.extractNextFrame())
        assertArrayEquals(rxWire, acc.extractNextFrame())
        assertNull(acc.extractNextFrame())
    }

    @Test
    fun testMockTransportSerialPollingReadOnlyAuditAndReconnectAndKeyInvalid() {
        val transport = MockBLETransport()
        val vehicle = MockNinebotV2VehicleResponder(VEC_SN, VEC_BLE_KEY_HEX_16).apply {
            splitAuthIntoChunks = 3
            setRegisterUInt16LE(0x01, 0x26, 432)
            setRegisterInt16LE(0x01, 0xBD, -540)
            setRegisterUInt16LE(0x01, 0xB5, 84)
            setRegisterUInt16LE(0x01, 0x25, 615)
            dropRegister(0x09, 0x03)
            attach(transport)
        }
        val fastTiming = NinebotBLETelemetryClient.TimingConfig(
            authTimeoutSec = 1.0, requestTimeoutSec = 0.05, pollIntervalSec = 0.01,
            registerCooldownSec = 10.0, maxConsecutiveTimeouts = 4, maxConsecutiveMACErrors = 2,
            reconnectBaseDelaySec = 0.06, reconnectMaxDelaySec = 0.12
        )
        val client = NinebotBLETelemetryClient(transport, fastTiming)
        client.connect(NinebotBLECredentials(VEC_SN, VEC_BLE_KEY_HEX_16), NinebotVehicleProfile.DEFAULT_TWO_WHEELER)

        val deadline = System.currentTimeMillis() + 2500L
        while (System.currentTimeMillis() < deadline) {
            val tel = client.telemetry
            if (tel.speedKmh != null && tel.powerWatts != null && tel.batteryPercent != null &&
                tel.remainingRangeKm != null && client.readStats.first >= 12
            ) break
            Thread.sleep(15)
        }
        assertTrue(client.state.isConnected)
        assertEquals(43.2, client.telemetry.speedKmh!!, 0.01)
        assertEquals(-540.0, client.telemetry.powerWatts!!, 0.01)
        assertEquals(84, client.telemetry.batteryPercent)
        assertEquals(61.5, client.telemetry.remainingRangeKm!!, 0.01)
        assertNull(client.telemetry.mainPowerRaw)

        assertTrue(vehicle.auditedRequests.isNotEmpty())
        for (req in vehicle.auditedRequests) {
            assertNotEquals("SET_PWD (0x5C) must NEVER be sent", 0x5C, req.command)
            if (!req.isHandshake) assertEquals(0x01, req.command)
        }
        val ctrs = vehicle.seenCountersPerSession.first()
        assertEquals(2L, ctrs.first())
        for (i in 1 until ctrs.size) {
            assertEquals(ctrs[i - 1] + 1L, ctrs[i])
        }
        client.shutdown()

        // MAC error auto-reconnect resets 0x5D counter cleanly to 2
        val macTransport = MockBLETransport()
        val macVehicle = MockNinebotV2VehicleResponder(VEC_SN, VEC_BLE_KEY_HEX_16).apply {
            setRegisterUInt16LE(0x01, 0x26, 255)
            corruptNextMACCount = 2
            attach(macTransport)
        }
        val macClient = NinebotBLETelemetryClient(macTransport, fastTiming)
        macClient.connect(NinebotBLECredentials(VEC_SN, VEC_BLE_KEY_HEX_16), NinebotVehicleProfile.DEFAULT_TWO_WHEELER)
        val d2 = System.currentTimeMillis() + 2500L
        while (System.currentTimeMillis() < d2) {
            if (macTransport.connectCount >= 2 && macClient.state.isConnected && macClient.telemetry.speedKmh != null) break
            Thread.sleep(15)
        }
        assertTrue(macTransport.connectCount >= 2)
        assertTrue(macVehicle.seenCountersPerSession.size >= 2)
        assertEquals(2L, macVehicle.seenCountersPerSession[1].first())
        assertEquals(25.5, macClient.telemetry.speedKmh!!, 0.01)
        macClient.shutdown()

        // Unpaired vehicle (`0x5B idx == 0`) halts immediately with zero 0x5C
        val unpairedTransport = MockBLETransport()
        val unpairedVehicle = MockNinebotV2VehicleResponder(VEC_SN, VEC_BLE_KEY_HEX_16).apply {
            preCommIndexToReturn = 0
            attach(unpairedTransport)
        }
        val unpairedClient = NinebotBLETelemetryClient(unpairedTransport, fastTiming)
        unpairedClient.connect(NinebotBLECredentials(VEC_SN, VEC_BLE_KEY_HEX_16), NinebotVehicleProfile.DEFAULT_TWO_WHEELER)
        Thread.sleep(250)
        unpairedClient.syncBarrier()
        val unpairedState = unpairedClient.state
        assertTrue("Expected KeyInvalid, got $unpairedState", unpairedState is NinebotBLEConnectionState.KeyInvalid)
        assertTrue((unpairedState as NinebotBLEConnectionState.KeyInvalid).message.contains("配对"))
        assertFalse(unpairedState.message.contains("0x5B"))
        assertEquals(1, unpairedTransport.connectCount)
        assertFalse(unpairedVehicle.auditedRequests.any { it.command == 0x5C })
        unpairedClient.shutdown()

        // `0x5D idx != 1` auth rejection halts immediately
        val badTransport = MockBLETransport()
        MockNinebotV2VehicleResponder(VEC_SN, VEC_BLE_KEY_HEX_16).apply {
            authIndexToReturn = 0
            attach(badTransport)
        }
        val badClient = NinebotBLETelemetryClient(badTransport, fastTiming)
        badClient.connect(NinebotBLECredentials(VEC_SN, VEC_BLE_KEY_HEX_16), NinebotVehicleProfile.DEFAULT_TWO_WHEELER)
        Thread.sleep(250)
        badClient.syncBarrier()
        val st = badClient.state
        assertTrue("Expected KeyInvalid, got $st", st is NinebotBLEConnectionState.KeyInvalid)
        assertTrue((st as NinebotBLEConnectionState.KeyInvalid).message.contains("不匹配"))
        assertFalse(st.message.contains("0x5D"))
        assertEquals(1, badTransport.connectCount)
        badClient.shutdown()

        // Consecutive `0x5D` MAC errors (wrong key) halt after 2 attempts
        val authMacTransport = MockBLETransport()
        MockNinebotV2VehicleResponder(VEC_SN, VEC_BLE_KEY_HEX_16).apply {
            corruptAuthMAC = true
            attach(authMacTransport)
        }
        val authMacClient = NinebotBLETelemetryClient(authMacTransport, fastTiming)
        authMacClient.connect(NinebotBLECredentials(VEC_SN, VEC_BLE_KEY_HEX_16), NinebotVehicleProfile.DEFAULT_TWO_WHEELER)
        val d3 = System.currentTimeMillis() + 1500L
        while (System.currentTimeMillis() < d3 && authMacClient.state !is NinebotBLEConnectionState.KeyInvalid) {
            Thread.sleep(20)
        }
        authMacClient.syncBarrier()
        val amSt = authMacClient.state
        assertTrue("Expected KeyInvalid after 2x 0x5D MAC errors, got $amSt", amSt is NinebotBLEConnectionState.KeyInvalid)
        assertFalse((amSt as NinebotBLEConnectionState.KeyInvalid).message.contains("MAC"))
        assertEquals(2, authMacTransport.connectCount)
        authMacClient.shutdown()
    }

    @Test
    fun testCredentialParserStoreAndDiagnosticLogExport() {
        val raw16 = NinebotBLECredentialParser.parseKeyInput(" 0x0011 2233-4455:6677 8899AABBCCDDEEFF ")
        assertEquals(VEC_BLE_KEY_HEX_16, raw16.bleKeyHex)

        val raw32 = NinebotBLECredentialParser.parseKeyInput(" ${VEC_BLE_KEY_HEX_32.uppercase()} ")
        assertEquals(VEC_BLE_KEY_HEX_32, raw32.bleKeyHex)

        val creds = NinebotBLECredentials(
            sn = VEC_SN,
            bleKeyHex = raw16.bleKeyHex,
            preferredDeviceName = "Test0000000001"
        )
        assertTrue(creds.isConfigured)
        assertEquals("0011****eeff", creds.maskedBLEKey)
        assertEquals("Test0000000001", creds.effectiveBLEName)
        assertEquals("已配置", creds.authorizationStatusSummary())

        val creds32 = NinebotBLECredentials(sn = VEC_SN, bleKeyHex = raw32.bleKeyHex)
        assertTrue(creds32.isConfigured)
        assertEquals(VEC_SN, creds32.effectiveBLEName)

        val store = InMemoryNinebotCredentialStore()
        store.saveCredentials(creds)
        store.saveProfile(NinebotVehicleProfile.SCOOTER_GT3)
        assertEquals(creds, store.loadCredentials())
        assertEquals(0x16, store.loadProfile()?.vcuBoard)
        store.deleteCredentials()
        assertNull(store.loadCredentials())

        assertEquals(NinebotBLEProtocolKind.V2_AUTH, NinebotBLEProtocolKind.fromRaw("unknown_old"))

        assertThrows(NinebotBLEConfigException.EmptyInput::class.java) {
            NinebotBLECredentialParser.parseKeyInput("   ")
        }
        assertThrows(NinebotBLEConfigException.InvalidHexKey::class.java) {
            NinebotBLECredentialParser.parseKeyInput("bad-key")
        }
        assertThrows(NinebotBLEConfigException.InvalidHexKey::class.java) {
            NinebotBLECredentialParser.parseKeyInput("""{"key":"00112233445566778899aabbccddeeff"}""")
        }

        // UI-facing BLE error messages must not expose internal protocol or field identifiers
        val errTransport = MockBLETransport()
        val errClient = NinebotBLETelemetryClient(errTransport)
        errClient.connect(NinebotBLECredentials("BAD", "bad"), NinebotVehicleProfile.DEFAULT_TWO_WHEELER)
        errClient.syncBarrier()
        val cfgErr = errClient.state as? NinebotBLEConnectionState.Error
        assertNotNull(cfgErr)
        assertFalse(cfgErr!!.message.lowercase().contains("hex"))
        assertFalse(cfgErr.message.contains("0x5B"))
        assertFalse(cfgErr.message.contains("0x5D"))
        assertFalse(cfgErr.message.contains("V2"))
        errClient.shutdown()

        val logs = DiagnosticLogStore()
        logs.append("测试日志条目", "TEST")
        val tmpDir = File(System.getProperty("java.io.tmpdir"), "ninebotdash_test_logs")
        val out = logs.writeExportFile(tmpDir, listOf("模式" to "自测"))
        val content = out.readText(Charsets.UTF_8)
        assertTrue(content.contains("NinebotDash 诊断日志") && content.contains("[TEST] 测试日志条目"))
        out.delete()
    }

    @Test
    fun testXiaohaAdvertisementParserAndBinding() {
        val real = XiaohaAdvertisementParser.parse(
            name = "HBB1000000001SOC046",
            deviceID = "AA:BB:CC:DD:EE:01",
            rssi = -62,
            advertisedServiceUUIDs = listOf("FFE0"),
            uptimeSec = 120.0
        )
        assertNotNull(real)
        assertEquals(46, real!!.percent)
        assertEquals("HBB1000000001", real.devicePrefix)
        assertEquals(listOf("FFE0"), real.advertisedServiceUUIDs)

        assertEquals(51, XiaohaAdvertisementParser.parse("HBB12345SOC051", "A", -70, uptimeSec = 1.0)?.percent)
        assertEquals(0, XiaohaAdvertisementParser.parse("  hbb999soc000 ", "A", -70, uptimeSec = 1.0)?.percent)
        assertEquals(100, XiaohaAdvertisementParser.parse("HBB999SOC100", "A", -70, uptimeSec = 1.0)?.percent)

        assertNull(XiaohaAdvertisementParser.parse("HBB999SOC150", "A", -70, uptimeSec = 1.0))
        assertNull(XiaohaAdvertisementParser.parse("NINEBOT_1234", "A", -70, uptimeSec = 1.0))
        assertNull(XiaohaAdvertisementParser.parse("HBB_NO_SOC", "A", -70, uptimeSec = 1.0))

        val neighbor = XiaohaAdvertisementParser.parse("HBB1111111111SOC088", "AA:BB:CC:DD:EE:02", -55, uptimeSec = 121.0)!!
        assertTrue(XiaohaAdvertisementParser.matchesBinding(real, null, null))
        assertTrue(XiaohaAdvertisementParser.matchesBinding(real, "HBB1000000001", null))
        assertFalse(XiaohaAdvertisementParser.matchesBinding(neighbor, "HBB1000000001", null))
        assertTrue(XiaohaAdvertisementParser.matchesBinding(real, null, "AA:BB:CC:DD:EE:01"))
        assertFalse(XiaohaAdvertisementParser.matchesBinding(neighbor, null, "AA:BB:CC:DD:EE:01"))
    }

    @Test
    fun testVoltageBatteryEstimatorAutoPlatformSagHysteresisAndAhRate() {
        val est72 = VoltageBatteryEstimator()
        val cfg = BatterySettingsConfig(
            voltagePlatform = BatteryVoltagePlatform.AUTO_48_OR_72,
            batteryChemistry = BatteryChemistry.TERNARY_LITHIUM,
            batteryCapacityAh = 50.0
        )
        val r72 = est72.update(73.89, 0.0, cfg, 10.0)
        assertEquals(72, r72.nominalVoltage)
        assertTrue("Expected ~45% for 73.89V 20S NCM, got ${r72.percent}", r72.percent in 40..52)

        // Heavy load sag must not flip 72V to 48V
        val sagged = est72.update(58.5, 2500.0, cfg, 12.0)
        assertEquals(72, sagged.nominalVoltage)

        // Auto-detect 60V pack (NCM, LFP, Lead-Acid) + load-sag lock
        val est60 = VoltageBatteryEstimator()
        val r60 = est60.update(61.5, 0.0, cfg, 10.0)
        assertEquals(60, r60.nominalVoltage)
        assertTrue("Expected ~65% for 61.5V 16S NCM, got ${r60.percent}", r60.percent in 55..75)
        val sag60 = est60.update(49.0, 2000.0, cfg, 12.0)
        assertEquals(60, sag60.nominalVoltage)
        assertEquals(60, VoltageBatteryEstimator.detectNominalVoltage(69.5, BatteryChemistry.LFP))
        assertEquals(60, VoltageBatteryEstimator.detectNominalVoltage(60.5, BatteryChemistry.LEAD_ACID))

        val est48 = VoltageBatteryEstimator()
        val r48 = est48.update(51.2, 0.0, cfg, 10.0)
        assertEquals(48, r48.nominalVoltage)
        assertTrue(r48.percent in 60..85)

        val estSmall = VoltageBatteryEstimator()
        val estLarge = VoltageBatteryEstimator()
        val cfg20 = BatterySettingsConfig(voltagePlatform = BatteryVoltagePlatform.V72, batteryChemistry = BatteryChemistry.TERNARY_LITHIUM, batteryCapacityAh = 20.0)
        val cfg60 = BatterySettingsConfig(voltagePlatform = BatteryVoltagePlatform.V72, batteryChemistry = BatteryChemistry.TERNARY_LITHIUM, batteryCapacityAh = 60.0)
        estSmall.update(79.0, 0.0, cfg20, 0.0)
        estLarge.update(79.0, 0.0, cfg60, 0.0)
        var t = 0.0
        var lastSmall = estSmall.update(79.0, 0.0, cfg20, 0.0)
        var lastLarge = estLarge.update(79.0, 0.0, cfg60, 0.0)
        for (step in 1..600) {
            t += 1.0
            val frac = step / 600.0
            val vSmall = 79.0 - 3.2 * frac - 3.3
            val vLarge = 79.0 - 1.1 * frac - 1.1
            lastSmall = estSmall.update(vSmall, 1440.0, cfg20, t)
            lastLarge = estLarge.update(vLarge, 1440.0, cfg60, t)
        }
        assertTrue(lastSmall.percent < lastLarge.percent)
        assertTrue(lastLarge.percent - lastSmall.percent > 7)

        var recharged = lastSmall
        repeat(15) {
            t += 1.0
            recharged = estSmall.update(83.2, 0.0, cfg20, t)
        }
        assertTrue(recharged.percent > 90)
    }

    @Test
    fun testBatteryTelemetryResolverMatrixAndBLEVoltageFallbackProbe() {
        val resolver = BatteryTelemetryResolver()
        val baseCfg = BatterySettingsConfig(
            xiaohaEnabled = true,
            voltagePlatform = BatteryVoltagePlatform.AUTO_48_OR_72,
            batteryChemistry = BatteryChemistry.TERNARY_LITHIUM,
            batteryCapacityAh = 50.0
        )

        // Pure GPS -> NONE, never phone battery
        val disconnected = resolver.resolve(false, null, null, false, null, null, null, null, baseCfg, 100.0)
        assertEquals(BatterySourceKind.NONE, disconnected.sourceKind)
        assertNull(disconnected.percent)
        assertNull(disconnected.voltageVolts)
        assertFalse(disconnected.hasAnyData)

        // Xiaoha only (BLE disconnected)
        val xiaoha = XiaohaAdvertisementParser.parse("HBB1000000001SOC051", "X1", -60, uptimeSec = 95.0)!!
        val xOnly = resolver.resolve(false, null, null, false, null, null, null, xiaoha, baseCfg, 100.0)
        assertEquals(BatterySourceKind.XIAOHA_BLE, xOnly.sourceKind)
        assertEquals(51, xOnly.percent)
        assertNull(xOnly.voltageVolts)

        // Stale Xiaoha expires
        val xStale = resolver.resolve(false, null, null, false, null, null, null, xiaoha, baseCfg, 500.0)
        assertEquals(BatterySourceKind.NONE, xStale.sourceKind)
        assertNull(xStale.percent)

        // BLE no metering module (0%) + 73.89V -> VOLTAGE_ESTIMATED + alwaysShowVoltage
        val noXiaoCfg = baseCfg.copy(xiaohaEnabled = false)
        val noMeter = resolver.resolve(false, null, null, true, 0, 73.89, 0.0, null, noXiaoCfg, 110.0)
        assertEquals(BatterySourceKind.VOLTAGE_ESTIMATED, noMeter.sourceKind)
        assertTrue(noMeter.isEstimated)
        assertTrue(noMeter.alwaysShowVoltage)
        assertEquals(73.89, noMeter.voltageVolts!!, 0.01)
        assertEquals(72, noMeter.nominalVoltage)
        assertNotNull(noMeter.percent)

        // BLE + Xiaoha combo -> Xiaoha SOC + BLE live voltage
        val combo = resolver.resolve(false, null, null, true, 0, 73.89, 0.0, xiaoha, baseCfg, 110.0)
        assertEquals(BatterySourceKind.XIAOHA_BLE, combo.sourceKind)
        assertEquals(51, combo.percent)
        assertEquals(73.89, combo.voltageVolts!!, 0.01)
        assertFalse(combo.isEstimated)

        // BLE voltage polling: primary DIS 0x01:0x33 and fallback to DIS 0x01:0xB1 without probing DIS 0x01:0x1A
        val fastTiming = NinebotBLETelemetryClient.TimingConfig(
            authTimeoutSec = 1.0, requestTimeoutSec = 0.05, pollIntervalSec = 0.01,
            registerCooldownSec = 10.0, maxConsecutiveTimeouts = 4, maxConsecutiveMACErrors = 2,
            reconnectBaseDelaySec = 0.06, reconnectMaxDelaySec = 0.12
        )

        val t1 = MockBLETransport()
        MockNinebotV2VehicleResponder(VEC_SN, VEC_BLE_KEY_HEX_16).apply {
            setRegisterUInt16LE(0x01, 0x26, 120)
            setRegisterUInt16LE(0x01, 0xB5, 0)
            setRegisterUInt16LE(0x01, 0x33, 7390)
            attach(t1)
        }
        val c1 = NinebotBLETelemetryClient(t1, fastTiming)
        c1.connect(NinebotBLECredentials(VEC_SN, VEC_BLE_KEY_HEX_16), NinebotVehicleProfile.DEFAULT_TWO_WHEELER)
        val d1 = System.currentTimeMillis() + 2500L
        while (System.currentTimeMillis() < d1) {
            if (c1.telemetry.packVoltageVolts != null && c1.telemetry.batteryPercent != null) break
            Thread.sleep(15)
        }
        assertTrue(c1.state.isConnected)
        assertEquals(73.90, c1.telemetry.packVoltageVolts!!, 0.01)
        assertEquals(0, c1.telemetry.batteryPercent)
        assertTrue(c1.telemetry.activeVoltageSourceDesc?.contains("0x01:0x33") == true)
        c1.shutdown()

        val t2 = MockBLETransport()
        val v2 = MockNinebotV2VehicleResponder(VEC_SN, VEC_BLE_KEY_HEX_16).apply {
            setRegisterUInt16LE(0x01, 0x26, 200)
            setRegisterUInt16LE(0x01, 0xB5, 0)
            dropRegister(0x01, 0x33)
            dropRegister(0x07, 0x1A)
            dropRegister(0x06, 0x1A)
            dropRegister(0x05, 0x1A)
            setRegisterUInt16LE(0x01, 0xB1, 7141)
            attach(t2)
        }
        val c2 = NinebotBLETelemetryClient(t2, fastTiming)
        c2.connect(NinebotBLECredentials(VEC_SN, VEC_BLE_KEY_HEX_16), NinebotVehicleProfile.DEFAULT_TWO_WHEELER)
        val d2 = System.currentTimeMillis() + 3500L
        while (System.currentTimeMillis() < d2) {
            if ((c2.telemetry.packVoltageVolts ?: 0.0) > 70.0) break
            Thread.sleep(20)
        }
        assertTrue(c2.state.isConnected)
        assertEquals(1, t2.connectCount)
        assertEquals(71.41, c2.telemetry.packVoltageVolts!!, 0.01)
        assertTrue(c2.telemetry.activeVoltageSourceDesc?.contains("0x01:0xB1") == true)
        for (req in v2.auditedRequests) {
            if (!req.isHandshake) {
                assertEquals(0x01, req.command)
                assertFalse("Must never probe DIS 0x01:0x1A", req.board == 0x01 && req.register == 0x1A)
            }
        }
        c2.shutdown()
    }

    @Test
    fun testMultiScreenModelsJpegPacketizerAndKcpLoopbackWithPacketLoss() {
        // 1. Model presets & AspectFit geometry
        assertEquals("192.168.1.1", NinebotDashboardModel.FIVE_INCH.defaultIp)
        assertEquals("192.168.169.1", NinebotDashboardModel.FOUR_THREE_INCH.defaultIp)
        assertEquals(10, NinebotDashboardModel.FOUR_THREE_INCH.maxFps)
        assertEquals(1024, NinebotDashboardModel.SEVEN_INCH.width)
        assertEquals(600, NinebotDashboardModel.SEVEN_INCH.height)
        assertTrue(NinebotDashboardModel.isKnownDefaultIp("192.168.1.1"))
        assertTrue(NinebotDashboardModel.isKnownDefaultIp("192.168.169.1"))
        assertFalse(NinebotDashboardModel.isKnownDefaultIp("192.168.50.99"))

        val brandGroups = NinebotDashboardModel.groupedByBrand
        assertEquals(
            listOf(
                com.zyfzsi.ninebotdash.core.telemetry.DashboardBrand.NINEBOT,
                com.zyfzsi.ninebotdash.core.telemetry.DashboardBrand.ZEEHO
            ),
            brandGroups.map { it.brand }
        )
        assertEquals(
            listOf(
                NinebotDashboardModel.FIVE_INCH,
                NinebotDashboardModel.FOUR_THREE_INCH,
                NinebotDashboardModel.SEVEN_INCH
            ),
            brandGroups[0].models
        )
        assertEquals(
            listOf(
                NinebotDashboardModel.ZEEHO_SIX_TWO_INCH,
                NinebotDashboardModel.ZEEHO_AE3_FIVE_INCH
            ),
            brandGroups[1].models
        )
        assertEquals(NinebotDashboardModel.entries, brandGroups.flatMap { it.models })
        for (m in NinebotDashboardModel.entries) {
            assertTrue(m.compactTitle.isNotBlank())
            assertTrue(m.pickerSubtitle.startsWith(m.resolutionText))
        }

        val fit43 = NinebotDashboardModel.aspectFitRect(848, 480, 480, 272)
        assertEquals(480f, fit43.width, 0.5f)
        assertEquals(271.7f, fit43.height, 0.5f)

        val fit7 = NinebotDashboardModel.aspectFitRect(848, 480, 1024, 600)
        assertEquals(1024f, fit7.width, 0.5f)
        assertEquals(579.6f, fit7.height, 0.5f)
        assertEquals(10.2f, fit7.y, 0.5f)

        // 2. 4.3-inch JPEG RTP packetizer
        val jpegPkt = NinebotJPEGPacketizer(ssrc = 0x1122_3344L)
        assertThrows(NinebotJpegException::class.java) {
            jpegPkt.makeVideoPackets(byteArrayOf(0, 1, 2, 3), 100L)
        }
        val fakeJpeg = byteArrayOf(0xFF.toByte(), 0xD8.toByte()) +
            ByteArray(2996) { 0x5A } +
            byteArrayOf(0xFF.toByte(), 0xD9.toByte())
        val jPackets = jpegPkt.makeVideoPackets(fakeJpeg, 1234L)
        assertEquals(3, jPackets.size)
        assertEquals(1420, jPackets[0].size)
        assertEquals(220, jPackets[2].size)
        assertEquals(0x90, jPackets[0][0].toInt() and 0xFF)
        assertEquals(0x20, jPackets[0][1].toInt() and 0xFF)
        assertEquals(0xA0, jPackets[2][1].toInt() and 0xFF)
        assertArrayEquals(byteArrayOf(0x11, 0x22, 0x33, 0x44), jPackets[0].copyOfRange(8, 12))
        assertEquals(0x01, jPackets[0][15].toInt() and 0xFF)
        assertEquals(0x01, jPackets[0][17].toInt() and 0xFF)

        val hb43 = NinebotJPEGPacketizer.makeHeartbeat(0L)
        assertEquals(16, hb43.size)
        assertEquals(0x85, hb43[0].toInt() and 0xFF)
        assertEquals(0xCC, hb43[1].toInt() and 0xFF)
        assertEquals(0x03, hb43[3].toInt() and 0xFF)
        assertArrayEquals(byteArrayOf(0x6D, 0x70, 0x76), hb43.copyOfRange(8, 11))

        val bye72 = jpegPkt.makeBye(1234L, 1_700_000_000_500L)
        assertEquals(72, bye72.size)
        assertEquals(0x80, bye72[0].toInt() and 0xFF)
        assertEquals(200, bye72[1].toInt() and 0xFF)
        assertEquals(0x81, bye72[28].toInt() and 0xFF)
        assertEquals(203, bye72[29].toInt() and 0xFF)
        assertEquals("jlibrtp says bye bye!", String(bye72.copyOfRange(37, 58), Charsets.UTF_8))

        // 3. Pure-Kotlin KCP loopback with 1400B fragmentation & dropped first datagram recovery
        val c2s = ArrayDeque<ByteArray>()
        val s2c = ArrayDeque<ByteArray>()
        var droppedFirst = false
        val kcpClient = NinebotKCP(77L) { dgram ->
            if (!droppedFirst) {
                droppedFirst = true
                return@NinebotKCP
            }
            c2s.addLast(dgram)
        }
        val kcpServer = NinebotKCP(77L) { s2c.addLast(it) }

        val msg1 = ByteArray(1400) { (it and 0xFF).toByte() }
        val msg2 = ByteArray(800) { ((255 - it) and 0xFF).toByte() }
        assertTrue(kcpClient.enqueueFrame(listOf(msg1, msg2)))

        var simTime = 1.0
        val received = ArrayList<ByteArray>()
        for (i in 0 until 40) {
            simTime += 0.015
            kcpClient.update(simTime)
            while (c2s.isNotEmpty()) {
                val d = c2s.removeFirst()
                assertTrue(d.size <= NinebotKCP.MTU)
                kcpServer.input(d, simTime)
            }
            while (true) {
                val m = kcpServer.receive() ?: break
                received.add(m)
            }
            kcpServer.update(simTime)
            while (s2c.isNotEmpty()) {
                kcpClient.input(s2c.removeFirst(), simTime)
            }
            if (received.size == 2 && kcpClient.waitSendCount == 0) break
        }
        assertEquals(2, received.size)
        assertArrayEquals(msg1, received[0])
        assertArrayEquals(msg2, received[1])
        assertEquals(0, kcpClient.waitSendCount)
        assertTrue(kcpClient.hasReceivedAck)

        // 4. Stale peer `rcv_nxt` (`una > sndNxt`) auto-alignment on reused conv=0
        val c2sStale = ArrayDeque<ByteArray>()
        val freshClient = NinebotKCP(0L) { c2sStale.addLast(it) }
        freshClient.update(10.0)
        val probeMsg = ByteArray(400) { (it and 0xFF).toByte() }
        assertTrue(freshClient.enqueueFrame(listOf(probeMsg)))
        freshClient.flush(10.01)
        assertEquals(1, c2sStale.size)

        val staleAck = ByteArray(24)
        staleAck[4] = 82 // CMD_ACK
        staleAck[6] = 0x00; staleAck[7] = 0x28 // wnd = 10240
        val remoteUna = 5000
        staleAck[16] = (remoteUna and 0xFF).toByte()
        staleAck[17] = ((remoteUna ushr 8) and 0xFF).toByte()
        staleAck[18] = ((remoteUna ushr 16) and 0xFF).toByte()
        staleAck[19] = ((remoteUna ushr 24) and 0xFF).toByte()
        assertTrue(freshClient.input(staleAck, 10.02))
        val resync = freshClient.consumePendingResync()
        assertEquals(1L to 5000L, resync)
        assertEquals(0, freshClient.waitSendCount)
        assertEquals(5000L, freshClient.lastPeerUna)
        assertEquals(10240, freshClient.lastPeerWnd)

        c2sStale.clear()
        assertTrue(freshClient.enqueueFrame(listOf(probeMsg)))
        freshClient.flush(10.03)
        assertEquals(1, c2sStale.size)
        val nextHdr = c2sStale.first()
        val nextSn = (nextHdr[12].toInt() and 0xFF) or
            ((nextHdr[13].toInt() and 0xFF) shl 8) or
            ((nextHdr[14].toInt() and 0xFF) shl 16) or
            ((nextHdr[15].toInt() and 0xFF) shl 24)
        assertEquals(5000, nextSn)

        // 5. 7-inch KCP single-segment RTP framing: every RTP packet <= MSS (1376B) => frg == 0, 1:1 segment count
        val kcpPkt = NinebotPacketizer()
        val bigIdr = ByteArray(21_569) { 0x65 }
        val rtpForKcp = kcpPkt.makeVideoPackets(
            annexB = bigIdr,
            timestampMs = 42L,
            isKeyframe = true,
            maxPayloadSize = NinebotPacketizer.KCP_MAX_PAYLOAD_SIZE
        )
        assertEquals(16, rtpForKcp.size)
        for (pkt in rtpForKcp) {
            assertTrue(pkt.size <= NinebotKCP.MSS)
        }
        val kcpDgrams = ArrayList<ByteArray>()
        val singleSegKcp = NinebotKCP(3L) { kcpDgrams.add(it) }
        singleSegKcp.update(1.0)
        assertTrue(singleSegKcp.enqueueFrame(rtpForKcp))
        assertEquals(rtpForKcp.size, singleSegKcp.waitSendCount)
        singleSegKcp.flush(1.01)
        assertEquals(rtpForKcp.size, kcpDgrams.size)
        for (d in kcpDgrams) {
            assertTrue(d.size <= NinebotKCP.MTU)
            assertEquals(0, d[5].toInt() and 0xFF)
        }
    }

    @Test
    fun testTFTProjectionWhitelistCryptoSerialKeepaliveExitAndFallback() {
        // 1. Whitelisted 0x23:0x71 encryption/decryption (including 0-byte 0xFF ACK) + forbidden-board rejection
        val keyData = NinebotHex.decodeOrNull(VEC_BLE_KEY_HEX_16)!!
        val txCipher = NinebotV2SessionCipher().apply { activateAuthSession(keyData, VEC_AUTH_PARAM) }
        val rxCipher = NinebotV2SessionCipher().apply { activateAuthSession(keyData, VEC_AUTH_PARAM) }

        val encStart = txCipher.encryptTFTProjectionCommand(0x23, NinebotTFTProjectionCommand.Start(NinebotTFTProjectionMode.MAP_NAVI))
        val decStart = rxCipher.decryptFrame(encStart.wire)
        assertEquals(encStart.counter, decStart.counter)
        assertArrayEquals(
            byteArrayOf(0x5A, 0xA5.toByte(), 0x01, 0x3E, 0x23, 0x71, 0x00, 0x02),
            decStart.plain
        )

        val encSimple = txCipher.encryptTFTProjectionCommand(0x23, NinebotTFTProjectionCommand.Start(NinebotTFTProjectionMode.SIMPLE_NAVI))
        assertArrayEquals(
            byteArrayOf(0x5A, 0xA5.toByte(), 0x01, 0x3E, 0x23, 0x71, 0x00, 0x01),
            rxCipher.decryptFrame(encSimple.wire).plain
        )

        val encStop = txCipher.encryptTFTProjectionCommand(0x23, NinebotTFTProjectionCommand.Stop)
        assertArrayEquals(
            byteArrayOf(0x5A, 0xA5.toByte(), 0x01, 0x3E, 0x23, 0x71, 0x00, 0x00),
            rxCipher.decryptFrame(encStop.wire).plain
        )

        val encKeepalive = txCipher.encryptTFTProjectionCommand(0x23, NinebotTFTProjectionCommand.KeepaliveReply)
        assertArrayEquals(
            byteArrayOf(0x5A, 0xA5.toByte(), 0x01, 0x3E, 0x23, 0x71, 0x30, 0x01),
            rxCipher.decryptFrame(encKeepalive.wire).plain
        )

        // 0-byte payload exit ACK (`5A A5 00 3E 23 71 FF`, 13 bytes total on wire)
        val encExitAck = txCipher.encryptTFTProjectionCommand(0x23, NinebotTFTProjectionCommand.ExitAck)
        assertEquals(13, encExitAck.wire.size)
        assertArrayEquals(
            byteArrayOf(0x5A, 0xA5.toByte(), 0x00, 0x3E, 0x23, 0x71, 0xFF.toByte()),
            rxCipher.decryptFrame(encExitAck.wire).plain
        )

        for (forbidden in listOf(0x01, 0x04, 0x09, 0x16, 0x3E)) {
            assertThrows(NinebotV2CryptoException.ForbiddenTargetBoard::class.java) {
                txCipher.encryptTFTProjectionCommand(forbidden, NinebotTFTProjectionCommand.Start(NinebotTFTProjectionMode.MAP_NAVI))
            }
        }
        assertTrue(NinebotDashboardModel.isKnownDefaultIp("192.168.49.1"))

        // Verify DIS 0x01:0xB9 single-trip distance unit is 0.1 km (raw 68 -> 6.8 km on Mz330 / Mmax90)
        val (tripOk, tripTel) = VehicleBLETelemetry().applyDecodedPayload(byteArrayOf(68, 0), NinebotTelemetryField.TRIP_DISTANCE)
        assertTrue(tripOk)
        assertEquals(6.8, tripTel.tripDistanceKm!!, 0.001)

        // 2. Full serial client state machine: default OFF read-only, opt-in ON empty ACK, 0x30 keepalive, 0xFF exit ACK, fallback
        val transport = MockBLETransport()
        val vehicle = MockNinebotV2VehicleResponder(VEC_SN, VEC_BLE_KEY_HEX_16)
        vehicle.setRegisterUInt16LE(0x01, 0x26, 365) // 36.5 km/h
        vehicle.setRegisterInt16LE(0x01, 0xBD, 120)  // 1200 W
        vehicle.attach(transport)

        val timing = NinebotBLETelemetryClient.TimingConfig(
            authTimeoutSec = 1.0,
            requestTimeoutSec = 0.12,
            pollIntervalSec = 0.01,
            registerCooldownSec = 5.0,
            maxRegisterCooldownSec = 30.0,
            maxConsecutiveTimeouts = 4,
            maxConsecutiveMACErrors = 2,
            reconnectBaseDelaySec = 0.1,
            reconnectMaxDelaySec = 0.2,
            tftCommandTimeoutSec = 0.06,
            tftRetryDelaySec = 0.06,
            tftMaxStartAttempts = 2
        )
        val client = NinebotBLETelemetryClient(transport = transport, timing = timing)
        var exitNotifiedCount = 0
        client.onTFTDashboardExited = { exitNotifiedCount += 1 }

        client.connect(NinebotBLECredentials(sn = VEC_SN, bleKeyHex = VEC_BLE_KEY_HEX_16), NinebotVehicleProfile.DEFAULT_TWO_WHEELER)
        val waitConn = System.currentTimeMillis() + 2000L
        while (System.currentTimeMillis() < waitConn && !(client.state.isConnected && (client.telemetry.speedKmh ?: 0.0) > 30.0)) {
            Thread.sleep(10)
        }
        assertTrue(client.state.isConnected)

        // Default OFF -> requesting start emits zero 0x71 frames (100% read-only)
        client.requestTFTProjectionStart(NinebotTFTProjectionMode.MAP_NAVI)
        Thread.sleep(50)
        client.syncBarrier()
        assertTrue(vehicle.auditedRequests.filter { !it.isHandshake }.all { it.command == 0x01 })

        // Opt-in ON -> MapNavi (0x02) -> receives Mz330 empty-payload ACK
        client.configureTFTProjection(enabled = true, mode = NinebotTFTProjectionMode.MAP_NAVI)
        client.requestTFTProjectionStart(NinebotTFTProjectionMode.MAP_NAVI, resetDashboardExit = true)
        val waitActive = System.currentTimeMillis() + 1500L
        while (System.currentTimeMillis() < waitActive &&
            client.tftProjectionState != NinebotTFTProjectionState.Active(NinebotTFTProjectionMode.MAP_NAVI, 0)
        ) {
            Thread.sleep(10)
        }
        assertEquals(NinebotTFTProjectionState.Active(NinebotTFTProjectionMode.MAP_NAVI, 0), client.tftProjectionState)
        assertTrue(vehicle.auditedRequests.any {
            it.board == 0x23 && it.command == 0x71 && it.register == 0x00 && it.payload.contentEquals(byteArrayOf(0x02))
        })

        // Inject unsolicited 0x71/0x30 keepalive inquiry -> auto-reply [0x01]
        vehicle.injectTFTKeepaliveInquiry(transport)
        val waitKa = System.currentTimeMillis() + 1500L
        while (System.currentTimeMillis() < waitKa && client.tftProjectionStats.keepaliveRepliesSent < 1L) {
            Thread.sleep(10)
        }
        assertEquals(1L, client.tftProjectionStats.keepaliveRepliesSent)
        assertEquals(NinebotTFTProjectionState.Active(NinebotTFTProjectionMode.MAP_NAVI, 1), client.tftProjectionState)
        assertTrue(vehicle.auditedRequests.any {
            it.board == 0x23 && it.command == 0x71 && it.register == 0x30 && it.payload.contentEquals(byteArrayOf(0x01))
        })

        // Graceful stop -> sends [0x00], returns to Idle while keeping BLE connected
        client.requestTFTProjectionStop()
        val waitStop = System.currentTimeMillis() + 1500L
        while (System.currentTimeMillis() < waitStop && client.tftProjectionState != NinebotTFTProjectionState.Idle) {
            Thread.sleep(10)
        }
        assertEquals(NinebotTFTProjectionState.Idle, client.tftProjectionState)
        assertTrue(client.state.isConnected)
        assertTrue(vehicle.auditedRequests.any {
            it.board == 0x23 && it.command == 0x71 && it.register == 0x00 && it.payload.contentEquals(byteArrayOf(0x00))
        })

        // Re-start then inject dashboard-initiated exit (0xFF [0x00]) -> empty 0xFF ACK + callback
        client.requestTFTProjectionStart(NinebotTFTProjectionMode.MAP_NAVI, resetDashboardExit = true)
        val waitRestart = System.currentTimeMillis() + 1500L
        while (System.currentTimeMillis() < waitRestart && !client.tftProjectionState.isActiveOrStarting) {
            Thread.sleep(10)
        }
        vehicle.injectTFTDashboardExit(transport)
        val waitExit = System.currentTimeMillis() + 1500L
        while (System.currentTimeMillis() < waitExit && (client.tftProjectionStats.exitAcksSent < 1L || exitNotifiedCount < 1)) {
            Thread.sleep(10)
        }
        assertEquals(NinebotTFTProjectionState.DashboardExited, client.tftProjectionState)
        assertEquals(1, exitNotifiedCount)
        assertEquals(1L, client.tftProjectionStats.exitAcksSent)
        assertTrue(vehicle.auditedRequests.any {
            it.board == 0x23 && it.command == 0x71 && it.register == 0xFF && it.payload.isEmpty()
        })

        // Strict monotonic counter verification across telemetry + 0x71
        val ctrs = vehicle.seenCountersPerSession.last()
        assertTrue(ctrs.size > 8)
        for (i in 1 until ctrs.size) {
            assertTrue("V2 counter must stay strictly monotonic", ctrs[i] > ctrs[i - 1])
        }

        // Timeout fallback: drop 0x71 replies -> 2 attempts -> NoAckFallback while BLE remains connected
        vehicle.dropTFTProjectionCommands = true
        client.requestTFTProjectionStart(NinebotTFTProjectionMode.SIMPLE_NAVI, resetDashboardExit = true)
        val waitFallback = System.currentTimeMillis() + 1500L
        while (System.currentTimeMillis() < waitFallback && client.tftProjectionState !is NinebotTFTProjectionState.NoAckFallback) {
            Thread.sleep(15)
        }
        assertTrue(client.tftProjectionState is NinebotTFTProjectionState.NoAckFallback)
        assertTrue(client.state.isConnected)
        client.shutdown()
    }

    @Test
    fun testTFTNaviThemeWhitelistCryptoAutoSendSwitchAndPostOpenRefresh() {
        // 1. Whitelisted 0x23:0x06 idx=0xF7 encryption/decryption + forbidden-board rejection
        val keyData = NinebotHex.decodeOrNull(VEC_BLE_KEY_HEX_16)!!
        val txCipher = NinebotV2SessionCipher().apply { activateAuthSession(keyData, VEC_AUTH_PARAM) }
        val rxCipher = NinebotV2SessionCipher().apply { activateAuthSession(keyData, VEC_AUTH_PARAM) }

        val encNight = txCipher.encryptTFTNaviThemeCommand(0x23, NinebotTFTNaviThemeAppearance.NIGHT_WHITE)
        val decNight = rxCipher.decryptFrame(encNight.wire)
        assertEquals(encNight.counter, decNight.counter)
        assertArrayEquals(
            byteArrayOf(0x5A, 0xA5.toByte(), 0x04, 0x3E, 0x23, 0x06, 0xF7.toByte(), 0x01, 0x00, 0x01, 0x00),
            decNight.plain
        )

        val encDay = txCipher.encryptTFTNaviThemeCommand(0x23, NinebotTFTNaviThemeAppearance.DAY_BLACK)
        val decDay = rxCipher.decryptFrame(encDay.wire)
        assertEquals(encDay.counter, decDay.counter)
        assertArrayEquals(
            byteArrayOf(0x5A, 0xA5.toByte(), 0x04, 0x3E, 0x23, 0x06, 0xF7.toByte(), 0x01, 0x00, 0x00, 0x00),
            decDay.plain
        )

        // Strict single-board whitelist: ONLY 0x23 is allowed (all 255 other addresses including 0x07 BMS must fail without consuming txCounter)
        val counterBeforeInvalid = txCipher.txCounter
        for (boardInt in 0..255) {
            if (boardInt == 0x23) continue
            assertThrows(NinebotV2CryptoException.ForbiddenTargetBoard::class.java) {
                txCipher.encryptTFTNaviThemeCommand(boardInt, NinebotTFTNaviThemeAppearance.NIGHT_WHITE)
            }
        }
        assertEquals(counterBeforeInvalid, txCipher.txCounter)

        // Unauthenticated / pre-comm cipher must NEVER build a serial=0 0x06/0xF7 frame
        val unauthCipher = NinebotV2SessionCipher()
        assertThrows(NinebotV2CryptoException.NotAuthenticated::class.java) {
            unauthCipher.encryptTFTNaviThemeCommand(0x23, NinebotTFTNaviThemeAppearance.NIGHT_WHITE)
        }
        unauthCipher.configurePreComm(VEC_SN)
        assertThrows(NinebotV2CryptoException.NotAuthenticated::class.java) {
            unauthCipher.encryptTFTNaviThemeCommand(0x23, NinebotTFTNaviThemeAppearance.DAY_BLACK)
        }
        assertEquals(0L, unauthCipher.txCounter)

        // 2. Mode resolution against theme isLightAppearance metadata & hardware model capability (5-inch + 7-inch)
        assertTrue(NinebotDashboardModel.FIVE_INCH.supportsTFTNaviTheme)
        assertTrue(NinebotDashboardModel.SEVEN_INCH.supportsTFTNaviTheme)
        assertTrue(NinebotDashboardModel.FOUR_THREE_INCH.supportsTFTNaviTheme)
        assertFalse(NinebotDashboardModel.ZEEHO_SIX_TWO_INCH.supportsTFTNaviTheme)
        assertFalse(NinebotDashboardModel.ZEEHO_AE3_FIVE_INCH.supportsTFTNaviTheme)
        assertNull(NinebotTFTNaviThemeMode.OFF.resolvedAppearance(false))
        assertNull(NinebotTFTNaviThemeMode.OFF.resolvedAppearance(true))
        assertEquals(
            NinebotTFTNaviThemeAppearance.NIGHT_WHITE,
            NinebotTFTNaviThemeMode.FOLLOW_THEME.resolvedAppearance(DashboardTheme.CYBER_SPORT.isLightAppearance)
        )
        assertEquals(
            NinebotTFTNaviThemeAppearance.DAY_BLACK,
            NinebotTFTNaviThemeMode.FOLLOW_THEME.resolvedAppearance(DashboardTheme.DAYLIGHT_CLEAN.isLightAppearance)
        )
        assertEquals(NinebotTFTNaviThemeAppearance.NIGHT_WHITE, NinebotTFTNaviThemeMode.NIGHT_WHITE.resolvedAppearance(true))
        assertEquals(NinebotTFTNaviThemeAppearance.DAY_BLACK, NinebotTFTNaviThemeMode.DAY_BLACK.resolvedAppearance(false))

        // 3. Full serial flow: pre-connect auto-send -> live switch -> no dup -> post-0x71 ACK refresh -> OFF stops writes
        val transport = MockBLETransport()
        val vehicle = MockNinebotV2VehicleResponder(VEC_SN, VEC_BLE_KEY_HEX_16)
        vehicle.setRegisterUInt16LE(0x01, 0x26, 295) // 29.5 km/h
        vehicle.attach(transport)

        val timing = NinebotBLETelemetryClient.TimingConfig(
            authTimeoutSec = 1.0,
            requestTimeoutSec = 0.12,
            pollIntervalSec = 0.01,
            registerCooldownSec = 5.0,
            maxRegisterCooldownSec = 30.0,
            maxConsecutiveTimeouts = 4,
            maxConsecutiveMACErrors = 2,
            reconnectBaseDelaySec = 0.1,
            reconnectMaxDelaySec = 0.2,
            tftCommandTimeoutSec = 0.06,
            tftRetryDelaySec = 0.06,
            tftMaxStartAttempts = 2
        )
        val client = NinebotBLETelemetryClient(transport = transport, timing = timing)
        client.configureTFTNaviTheme(NinebotTFTNaviThemeAppearance.NIGHT_WHITE)
        client.connect(NinebotBLECredentials(sn = VEC_SN, bleKeyHex = VEC_BLE_KEY_HEX_16), NinebotVehicleProfile.DEFAULT_TWO_WHEELER)

        val waitAuth = System.currentTimeMillis() + 2000L
        while (System.currentTimeMillis() < waitAuth &&
            !(client.state.isConnected && client.tftNaviThemeStats.sentCount >= 1L && (client.telemetry.speedKmh ?: 0.0) > 25.0)
        ) {
            Thread.sleep(10)
        }
        assertTrue(client.state.isConnected)
        assertEquals(1L, client.tftNaviThemeStats.sentCount)
        assertEquals(NinebotTFTNaviThemeAppearance.NIGHT_WHITE, client.tftNaviThemeStats.lastSentAppearance)

        client.configureTFTNaviTheme(NinebotTFTNaviThemeAppearance.DAY_BLACK)
        val waitDay = System.currentTimeMillis() + 1500L
        while (System.currentTimeMillis() < waitDay && client.tftNaviThemeStats.sentCount < 2L) {
            Thread.sleep(10)
        }
        assertEquals(2L, client.tftNaviThemeStats.sentCount)
        assertEquals(NinebotTFTNaviThemeAppearance.DAY_BLACK, client.tftNaviThemeStats.lastSentAppearance)

        client.configureTFTNaviTheme(NinebotTFTNaviThemeAppearance.DAY_BLACK, forceSend = false)
        Thread.sleep(50)
        client.syncBarrier()
        assertEquals(2L, client.tftNaviThemeStats.sentCount)

        client.configureTFTProjection(enabled = true, mode = NinebotTFTProjectionMode.SIMPLE_NAVI)
        client.requestTFTProjectionStart(NinebotTFTProjectionMode.SIMPLE_NAVI, resetDashboardExit = true)
        val waitPostOpen = System.currentTimeMillis() + 1500L
        while (System.currentTimeMillis() < waitPostOpen &&
            (client.tftProjectionState != NinebotTFTProjectionState.Active(NinebotTFTProjectionMode.SIMPLE_NAVI, 0) ||
                client.tftNaviThemeStats.sentCount < 3L)
        ) {
            Thread.sleep(10)
        }
        assertEquals(NinebotTFTProjectionState.Active(NinebotTFTProjectionMode.SIMPLE_NAVI, 0), client.tftProjectionState)
        assertEquals(3L, client.tftNaviThemeStats.sentCount)

        val naviFrames = vehicle.auditedRequests.filter { it.board == 0x23 && it.command == 0x06 && it.register == 0xF7 }
        assertEquals(3, naviFrames.size)
        assertArrayEquals(byteArrayOf(0x01, 0x00, 0x01, 0x00), naviFrames[0].payload)
        assertArrayEquals(byteArrayOf(0x01, 0x00, 0x00, 0x00), naviFrames[1].payload)
        assertArrayEquals(byteArrayOf(0x01, 0x00, 0x00, 0x00), naviFrames[2].payload)

        val startFrames = vehicle.auditedRequests.filter {
            it.board == 0x23 && it.command == 0x71 && it.register == 0x00 && it.payload.contentEquals(byteArrayOf(0x01))
        }
        assertEquals(1, startFrames.size)
        assertTrue(naviFrames[2].counter > startFrames[0].counter)

        // Turning OFF (`null`) prevents any further 0x06 frames even on another confirmed 0x71 start
        client.configureTFTNaviTheme(null)
        client.requestTFTProjectionStart(NinebotTFTProjectionMode.MAP_NAVI, resetDashboardExit = true)
        val waitOff = System.currentTimeMillis() + 1500L
        while (System.currentTimeMillis() < waitOff &&
            client.tftProjectionState != NinebotTFTProjectionState.Active(NinebotTFTProjectionMode.MAP_NAVI, 0)
        ) {
            Thread.sleep(10)
        }
        assertEquals(NinebotTFTProjectionState.Active(NinebotTFTProjectionMode.MAP_NAVI, 0), client.tftProjectionState)
        Thread.sleep(50)
        client.syncBarrier()
        assertEquals(3L, client.tftNaviThemeStats.sentCount)

        val ctrs = vehicle.seenCountersPerSession.last()
        assertTrue(ctrs.size > 8)
        for (i in 1 until ctrs.size) {
            assertTrue("V2 counter must stay strictly monotonic", ctrs[i] > ctrs[i - 1])
        }

        client.shutdown()
    }

    @Test
    fun testTFTNaviThemeSecurityRevocationPacingDelayedAckAndExitRecovery() {
        // A. Custom non-0x23 tftBoard profile (e.g. 0x07 BMS) must never transmit 0x06/0xF7
        run {
            val transport = MockBLETransport()
            val vehicle = MockNinebotV2VehicleResponder(VEC_SN, VEC_BLE_KEY_HEX_16)
            vehicle.setRegisterUInt16LE(0x01, 0x26, 150)
            vehicle.attach(transport)
            val timing = NinebotBLETelemetryClient.TimingConfig(
                authTimeoutSec = 1.0, requestTimeoutSec = 0.12, pollIntervalSec = 0.01,
                registerCooldownSec = 5.0, maxRegisterCooldownSec = 30.0,
                maxConsecutiveTimeouts = 4, maxConsecutiveMACErrors = 2,
                reconnectBaseDelaySec = 0.1, reconnectMaxDelaySec = 0.2,
                tftCommandTimeoutSec = 0.06, tftRetryDelaySec = 0.06, tftMaxStartAttempts = 2
            )
            val client = NinebotBLETelemetryClient(transport = transport, timing = timing)
            val badProfile = NinebotVehicleProfile.DEFAULT_TWO_WHEELER.copy(tftBoard = 0x07)
            client.configureTFTNaviTheme(NinebotTFTNaviThemeAppearance.NIGHT_WHITE)
            client.connect(NinebotBLECredentials(sn = VEC_SN, bleKeyHex = VEC_BLE_KEY_HEX_16), badProfile)
            val deadline = System.currentTimeMillis() + 1500L
            while (System.currentTimeMillis() < deadline && !(client.state.isConnected && (client.telemetry.speedKmh ?: 0.0) > 10.0)) {
                Thread.sleep(10)
            }
            assertTrue(client.state.isConnected)
            assertEquals(0L, client.tftNaviThemeStats.sentCount)
            assertTrue(vehicle.auditedRequests.none { it.command == 0x06 })
            client.shutdown()
        }

        // B. Synchronous revocation inside onStateChanged(Connected) must execute and emit ZERO 0x06 frames
        run {
            val transport = MockBLETransport()
            val vehicle = MockNinebotV2VehicleResponder(VEC_SN, VEC_BLE_KEY_HEX_16)
            vehicle.attach(transport)
            val timing = NinebotBLETelemetryClient.TimingConfig(
                authTimeoutSec = 1.0, requestTimeoutSec = 0.12, pollIntervalSec = 0.01,
                registerCooldownSec = 5.0, maxRegisterCooldownSec = 30.0,
                maxConsecutiveTimeouts = 4, maxConsecutiveMACErrors = 2,
                reconnectBaseDelaySec = 0.1, reconnectMaxDelaySec = 0.2,
                tftCommandTimeoutSec = 0.06, tftRetryDelaySec = 0.06, tftMaxStartAttempts = 2
            )
            val client = NinebotBLETelemetryClient(transport = transport, timing = timing)
            client.configureTFTNaviTheme(NinebotTFTNaviThemeAppearance.NIGHT_WHITE)
            val revocationTriggered = java.util.concurrent.atomic.AtomicBoolean(false)
            client.onStateChanged = { st ->
                if (st.isConnected) {
                    client.configureTFTNaviTheme(null)
                    client.disconnect()
                    revocationTriggered.set(true)
                }
            }
            client.connect(NinebotBLECredentials(sn = VEC_SN, bleKeyHex = VEC_BLE_KEY_HEX_16), NinebotVehicleProfile.DEFAULT_TWO_WHEELER)
            val deadline = System.currentTimeMillis() + 2000L
            while (System.currentTimeMillis() < deadline &&
                !(revocationTriggered.get() && client.state == NinebotBLEConnectionState.Disconnected)
            ) {
                Thread.sleep(10)
            }
            client.syncBarrier()
            assertTrue("Connected callback must actually fire before asserting revocation", revocationTriggered.get())
            assertEquals(NinebotBLEConnectionState.Disconnected, client.state)
            assertEquals(0L, client.tftNaviThemeStats.sentCount)
            assertTrue("Revoked session must emit zero 0x06 frames", vehicle.auditedRequests.none { it.command == 0x06 })
            client.shutdown()
        }

        // C. Minimum inter-frame pacing + delayed 0x71 ACK in Starting retry window + 0xFF exit without telemetry stall
        run {
            val transport = MockBLETransport()
            val vehicle = MockNinebotV2VehicleResponder(VEC_SN, VEC_BLE_KEY_HEX_16)
            vehicle.setRegisterUInt16LE(0x01, 0x26, 220)
            vehicle.attach(transport)
            val timing = NinebotBLETelemetryClient.TimingConfig(
                authTimeoutSec = 1.0, requestTimeoutSec = 0.15, pollIntervalSec = 0.07,
                registerCooldownSec = 5.0, maxRegisterCooldownSec = 30.0,
                maxConsecutiveTimeouts = 4, maxConsecutiveMACErrors = 2,
                reconnectBaseDelaySec = 0.1, reconnectMaxDelaySec = 0.2,
                tftCommandTimeoutSec = 0.07, tftRetryDelaySec = 0.50, tftMaxStartAttempts = 2
            )
            val client = NinebotBLETelemetryClient(transport = transport, timing = timing)
            client.configureTFTProjection(enabled = true, mode = NinebotTFTProjectionMode.SIMPLE_NAVI)
            client.configureTFTNaviTheme(NinebotTFTNaviThemeAppearance.NIGHT_WHITE)
            client.onStateChanged = { st ->
                if (st.isConnected) {
                    client.requestTFTProjectionStart(NinebotTFTProjectionMode.SIMPLE_NAVI, resetDashboardExit = true)
                }
            }
            client.connect(NinebotBLECredentials(sn = VEC_SN, bleKeyHex = VEC_BLE_KEY_HEX_16), NinebotVehicleProfile.DEFAULT_TWO_WHEELER)
            val waitPacing = System.currentTimeMillis() + 2000L
            while (System.currentTimeMillis() < waitPacing &&
                (client.tftProjectionState != NinebotTFTProjectionState.Active(NinebotTFTProjectionMode.SIMPLE_NAVI, 0) ||
                    client.tftNaviThemeStats.sentCount < 2L)
            ) {
                Thread.sleep(10)
            }
            assertEquals(NinebotTFTProjectionState.Active(NinebotTFTProjectionMode.SIMPLE_NAVI, 0), client.tftProjectionState)
            val reqsAfterPacing = vehicle.auditedRequests
            val firstNavi = reqsAfterPacing.firstOrNull { it.command == 0x06 && it.register == 0xF7 }
            val firstStart = firstNavi?.let { n ->
                reqsAfterPacing.firstOrNull { it.command == 0x71 && it.register == 0x00 && it.counter > n.counter }
            }
            assertNotNull("Expected auth 0x06/0xF7 followed by 0x71 start", firstStart)
            val gap = firstStart!!.receivedAtUptimeSec - firstNavi!!.receivedAtUptimeSec
            assertTrue("Must enforce minimum spacing between fire-and-forget 0x06 and next 0x71 (got ${gap}s)", gap >= timing.pollIntervalSec * 0.7)

            // Delayed 0x71 ACK during Starting retry window
            val countBeforeDelayed = client.tftNaviThemeStats.sentCount
            vehicle.dropTFTProjectionCommands = true
            client.requestTFTProjectionStart(NinebotTFTProjectionMode.MAP_NAVI, resetDashboardExit = true)
            Thread.sleep(160)
            val stRetry = client.tftProjectionState
            assertTrue("Expected Starting retry window state, got $stRetry", stRetry is NinebotTFTProjectionState.Starting && stRetry.mode == NinebotTFTProjectionMode.MAP_NAVI)
            vehicle.dropTFTProjectionCommands = false
            vehicle.injectTFTStartAck(transport)
            val waitDelayedAck = System.currentTimeMillis() + 1500L
            while (System.currentTimeMillis() < waitDelayedAck &&
                (client.tftProjectionState != NinebotTFTProjectionState.Active(NinebotTFTProjectionMode.MAP_NAVI, 0) ||
                    client.tftNaviThemeStats.sentCount <= countBeforeDelayed)
            ) {
                Thread.sleep(10)
            }
            assertEquals(NinebotTFTProjectionState.Active(NinebotTFTProjectionMode.MAP_NAVI, 0), client.tftProjectionState)
            assertTrue(client.tftNaviThemeStats.sentCount > countBeforeDelayed)

            // 0xFF exit while tftProjectionEnabled toggled OFF mid-flight must NOT stall telemetry polling
            vehicle.dropTFTProjectionCommands = true
            client.requestTFTProjectionStart(NinebotTFTProjectionMode.SIMPLE_NAVI, resetDashboardExit = true)
            val waitInFlightStart = System.currentTimeMillis() + 1500L
            while (System.currentTimeMillis() < waitInFlightStart) {
                val st = client.tftProjectionState
                if (st is NinebotTFTProjectionState.Starting && st.mode == NinebotTFTProjectionMode.SIMPLE_NAVI) break
                Thread.sleep(5)
            }
            val inFlightSt = client.tftProjectionState
            assertTrue(
                "Expected in-flight Starting(SIMPLE_NAVI) before injecting 0xFF, got $inFlightSt",
                inFlightSt is NinebotTFTProjectionState.Starting && inFlightSt.mode == NinebotTFTProjectionMode.SIMPLE_NAVI
            )
            client.configureTFTProjection(enabled = false, mode = NinebotTFTProjectionMode.SIMPLE_NAVI)
            vehicle.injectTFTDashboardExit(transport)
            val readsAfterExit = client.readStats.first
            val waitPollingAlive = System.currentTimeMillis() + 1500L
            while (System.currentTimeMillis() < waitPollingAlive && client.readStats.first <= readsAfterExit + 1L) {
                Thread.sleep(15)
            }
            assertTrue("Telemetry polling must continue after 0xFF clears in-flight start", client.readStats.first > readsAfterExit + 1L)

            // Back-to-back same-appearance update must NOT swallow the first pending transition
            val beforeRapid = client.tftNaviThemeStats.sentCount
            client.configureTFTNaviTheme(NinebotTFTNaviThemeAppearance.DAY_BLACK, forceSend = false)
            client.configureTFTNaviTheme(NinebotTFTNaviThemeAppearance.DAY_BLACK, forceSend = false)
            val waitRapid = System.currentTimeMillis() + 1500L
            while (System.currentTimeMillis() < waitRapid && client.tftNaviThemeStats.sentCount <= beforeRapid) {
                Thread.sleep(10)
            }
            assertEquals(beforeRapid + 1L, client.tftNaviThemeStats.sentCount)
            assertEquals(NinebotTFTNaviThemeAppearance.DAY_BLACK, client.tftNaviThemeStats.lastSentAppearance)
            client.shutdown()
        }
    }

    @Test
    fun testVehicleBootGuardAndBLEBootSettleDelay() {
        // 1. Default 3.0s settle delay constants
        assertEquals(3.0, NinebotVehicleBootGuard.DEFAULT_SETTLE_DELAY_SEC, 0.001)
        assertEquals(3.0, NinebotBLETelemetryClient.TimingConfig.STANDARD.tftBootSettleDelaySec, 0.001)

        // 2. Pure NinebotVehicleBootGuard state transitions
        run {
            val guardState = NinebotVehicleBootGuard()
            assertEquals(0.0, guardState.remainingDelay(10.0), 0.001)
            assertFalse(guardState.isConfirmedPoweredOff)

            assertEquals(NinebotVehicleBootGuard.PowerTransition.InitialPowerOn, guardState.observeVehiclePowerState(true, 10.0))
            assertEquals(0.0, guardState.remainingDelay(10.0), 0.001)
            assertEquals(NinebotVehicleBootGuard.PowerTransition.Unchanged, guardState.observeVehiclePowerState(true, 11.0))

            assertEquals(NinebotVehicleBootGuard.PowerTransition.PoweredOff, guardState.observeVehiclePowerState(false, 20.0))
            assertTrue(guardState.isConfirmedPoweredOff)
            assertEquals(NinebotVehicleBootGuard.PowerTransition.Booted(28.0), guardState.observeVehiclePowerState(true, 25.0))
            assertFalse(guardState.isConfirmedPoweredOff)
            assertEquals(2.5, guardState.remainingDelay(25.5), 0.001)
            assertEquals(0.0, guardState.remainingDelay(28.0), 0.001)

            assertTrue(guardState.observeDashboardLink("192.168.49.1|p2p0", 30.0))
            assertEquals(3.0, guardState.remainingDelay(30.0), 0.001)
            assertFalse(guardState.observeDashboardLink("192.168.49.1|p2p0", 31.5))
            assertEquals(1.5, guardState.remainingDelay(31.5), 0.001)

            assertFalse(guardState.observeDashboardLink(null, 35.0))
            assertTrue(guardState.observeDashboardLink("192.168.49.1|p2p0", 36.0, armSettleIfNew = false))
            assertEquals(0.0, guardState.remainingDelay(36.0), 0.001)

            guardState.armBootSettle(40.0)
            assertEquals(2.0, guardState.remainingDelay(41.0), 0.001)
        }

        // 3. Explicit delaySec + deferTFTWrites holds BOTH 0x23:0x71 and 0x23:0x06/0xF7 while telemetry keeps polling
        run {
            val transport = MockBLETransport()
            val vehicle = MockNinebotV2VehicleResponder(VEC_SN, VEC_BLE_KEY_HEX_16)
            vehicle.setRegisterUInt16LE(0x01, 0x26, 185)
            vehicle.attach(transport)
            val timing = NinebotBLETelemetryClient.TimingConfig(
                authTimeoutSec = 1.0, requestTimeoutSec = 0.15, pollIntervalSec = 0.015,
                registerCooldownSec = 5.0, maxRegisterCooldownSec = 30.0,
                maxConsecutiveTimeouts = 4, maxConsecutiveMACErrors = 2,
                reconnectBaseDelaySec = 0.1, reconnectMaxDelaySec = 0.2,
                tftCommandTimeoutSec = 0.15, tftRetryDelaySec = 0.15, tftMaxStartAttempts = 2,
                tftBootSettleDelaySec = 0.28
            )
            val client = NinebotBLETelemetryClient(transport = transport, timing = timing)
            client.configureTFTProjection(enabled = true, mode = NinebotTFTProjectionMode.SIMPLE_NAVI)
            client.configureTFTNaviTheme(NinebotTFTNaviThemeAppearance.NIGHT_WHITE)
            client.deferTFTWrites(0.28, reason = "测试启动缓冲")
            client.connect(NinebotBLECredentials(sn = VEC_SN, bleKeyHex = VEC_BLE_KEY_HEX_16), NinebotVehicleProfile.DEFAULT_TWO_WHEELER)
            val waitAuth = System.currentTimeMillis() + 2000L
            while (System.currentTimeMillis() < waitAuth && !client.state.isConnected) {
                Thread.sleep(10)
            }
            assertTrue(client.state.isConnected)
            val requestIssuedAt = System.nanoTime() / 1_000_000_000.0
            client.requestTFTProjectionStart(NinebotTFTProjectionMode.SIMPLE_NAVI, resetDashboardExit = true, delaySec = 0.28)
            client.syncBarrier()

            Thread.sleep(110)
            assertTrue("Read-only telemetry polling must remain active during TFT boot settle", client.readStats.first > 0L)
            assertEquals(NinebotTFTProjectionState.Idle, client.tftProjectionState)
            assertTrue("Zero 0x23 writes allowed during boot settle window", vehicle.auditedRequests.none { it.board == 0x23 })

            val waitFlush = System.currentTimeMillis() + 2000L
            while (System.currentTimeMillis() < waitFlush &&
                (client.tftProjectionState != NinebotTFTProjectionState.Active(NinebotTFTProjectionMode.SIMPLE_NAVI, 0) ||
                    client.tftNaviThemeStats.sentCount < 1L)
            ) {
                Thread.sleep(10)
            }
            assertEquals(NinebotTFTProjectionState.Active(NinebotTFTProjectionMode.SIMPLE_NAVI, 0), client.tftProjectionState)
            assertTrue(client.tftNaviThemeStats.sentCount >= 1L)
            val firstStart = vehicle.auditedRequests.firstOrNull { it.board == 0x23 && it.command == 0x71 && it.register == 0x00 }
            assertNotNull(firstStart)
            assertTrue(
                "0x23:0x71 start must wait for boot settle delay",
                firstStart!!.receivedAtUptimeSec - requestIssuedAt >= 0.22
            )

            // Cancelling a deferred start before wire transmission emits ZERO 0x71 frames
            client.requestTFTProjectionStop()
            val waitStop = System.currentTimeMillis() + 1500L
            while (System.currentTimeMillis() < waitStop && client.tftProjectionState != NinebotTFTProjectionState.Idle) {
                Thread.sleep(10)
            }
            val tftCountAfterStop = vehicle.auditedRequests.count { it.board == 0x23 && it.command == 0x71 }
            client.requestTFTProjectionStart(NinebotTFTProjectionMode.MAP_NAVI, resetDashboardExit = true, delaySec = 0.40)
            client.syncBarrier()
            client.cancelPendingOrStopTFTProjection()
            client.syncBarrier()
            Thread.sleep(120)
            val tftCountAfterDeferredCancel = vehicle.auditedRequests.count { it.board == 0x23 && it.command == 0x71 }
            assertEquals(tftCountAfterStop, tftCountAfterDeferredCancel)
            client.shutdown()
        }

        // 4. Observed DIS 0x01:0xB2 OFF -> ON transition auto-arms boot settle delay inside BLE client,
        //    and flipping back to OFF cancels pending deferred 0x23:0x71 start
        run {
            val transport = MockBLETransport()
            val vehicle = MockNinebotV2VehicleResponder(VEC_SN, VEC_BLE_KEY_HEX_16)
            vehicle.setRegisterUInt16LE(0x01, 0x26, 0)
            vehicle.setRegisterUInt16LE(0x01, 0xB2, 0xD803) // locked / powered off
            vehicle.attach(transport)
            val timing = NinebotBLETelemetryClient.TimingConfig(
                authTimeoutSec = 1.0, requestTimeoutSec = 0.15, pollIntervalSec = 0.012,
                backgroundStandbyPollIntervalSec = 0.02,
                registerCooldownSec = 5.0, maxRegisterCooldownSec = 30.0,
                maxConsecutiveTimeouts = 4, maxConsecutiveMACErrors = 2,
                reconnectBaseDelaySec = 0.1, reconnectMaxDelaySec = 0.2,
                tftCommandTimeoutSec = 0.15, tftRetryDelaySec = 0.15, tftMaxStartAttempts = 2,
                tftBootSettleDelaySec = 0.28
            )
            val client = NinebotBLETelemetryClient(transport = transport, timing = timing)
            client.configureTFTProjection(enabled = true, mode = NinebotTFTProjectionMode.SIMPLE_NAVI)
            client.setBackgroundStandbyMode(true)
            client.connect(NinebotBLECredentials(sn = VEC_SN, bleKeyHex = VEC_BLE_KEY_HEX_16), NinebotVehicleProfile.DEFAULT_TWO_WHEELER)
            val waitOff = System.currentTimeMillis() + 2000L
            while (System.currentTimeMillis() < waitOff && client.telemetry.effectiveVehiclePoweredOn != false) {
                Thread.sleep(10)
            }
            assertEquals(false, client.telemetry.effectiveVehiclePoweredOn)

            val bootTriggeredAt = System.nanoTime() / 1_000_000_000.0
            vehicle.setRegisterUInt16LE(0x01, 0xB2, 0xD801) // unlocked / powered on
            val waitOn = System.currentTimeMillis() + 2000L
            while (System.currentTimeMillis() < waitOn && client.telemetry.effectiveVehiclePoweredOn != true) {
                Thread.sleep(5)
            }
            assertEquals(true, client.telemetry.effectiveVehiclePoweredOn)

            client.requestTFTProjectionStart(NinebotTFTProjectionMode.SIMPLE_NAVI, resetDashboardExit = true, delaySec = 0.0)
            client.syncBarrier()
            Thread.sleep(100)
            assertTrue("Internal OFF->ON boot guard must defer 0x23:0x71", vehicle.auditedRequests.none { it.board == 0x23 && it.command == 0x71 })

            val waitActive = System.currentTimeMillis() + 2000L
            while (System.currentTimeMillis() < waitActive &&
                client.tftProjectionState != NinebotTFTProjectionState.Active(NinebotTFTProjectionMode.SIMPLE_NAVI, 0)
            ) {
                Thread.sleep(10)
            }
            assertEquals(NinebotTFTProjectionState.Active(NinebotTFTProjectionMode.SIMPLE_NAVI, 0), client.tftProjectionState)
            val bootStart = vehicle.auditedRequests.firstOrNull { it.board == 0x23 && it.command == 0x71 && it.register == 0x00 }
            assertNotNull(bootStart)
            assertTrue(
                "Boot-guarded 0x23:0x71 must fire only after settle window",
                bootStart!!.receivedAtUptimeSec - bootTriggeredAt >= 0.22
            )

            // Powering OFF during a deferred start cancels it cleanly
            val countBeforeOffCancel = vehicle.auditedRequests.count { it.board == 0x23 && it.command == 0x71 }
            client.requestTFTProjectionStart(NinebotTFTProjectionMode.MAP_NAVI, resetDashboardExit = true, delaySec = 0.45)
            client.syncBarrier()
            vehicle.setRegisterUInt16LE(0x01, 0xB2, 0xD803)
            val waitBackOff = System.currentTimeMillis() + 2000L
            while (System.currentTimeMillis() < waitBackOff && client.telemetry.effectiveVehiclePoweredOn != false) {
                Thread.sleep(10)
            }
            Thread.sleep(500)
            val countAfterOffCancel = vehicle.auditedRequests.count { it.board == 0x23 && it.command == 0x71 }
            assertEquals(countBeforeOffCancel, countAfterOffCancel)
            client.shutdown()
        }
    }

    @Test
    fun testSpeedFusionTurnRealignmentConflictGuardAndCalmCruiseBias() {
        // Part A: 90° right turn + acceleration WITH GPS course in an arbitrarily rotated horizontal IMU plane
        run {
            val fusion = SpeedFusionEngine()
            fusion.gpsInternalLagSeconds = 1.4
            val northAngle = 1.1
            val eastAngle = northAngle - kotlin.math.PI / 2.0

            var t = 10.0
            fusion.ingestGPSSpeed(0.0, 0.5, 0.05, t, courseDegrees = 0.0, courseAccuracyDeg = 8.0)

            for (step in 1..150) {
                t += 0.02
                fusion.ingestHorizontalWorldAccel(
                    axMps2 = kotlin.math.cos(northAngle) * 2.4,
                    ayMps2 = kotlin.math.sin(northAngle) * 2.4,
                    rotationRateMag = 0.08,
                    uptime = t
                )
                if (step % 50 == 0) {
                    val gpsMps = (step / 50) * 2.2
                    fusion.ingestGPSSpeed(gpsMps, 0.6, 0.05, t, courseDegrees = 0.0, courseAccuracyDeg = 8.0)
                }
            }

            val exitGps = listOf(3.6, 5.8, 7.8, 9.0)
            for ((idx, gpsMps) in exitGps.withIndex()) {
                repeat(50) {
                    t += 0.02
                    val aMag = if (idx == 0) 0.5 else 2.2
                    fusion.ingestHorizontalWorldAccel(
                        axMps2 = kotlin.math.cos(eastAngle) * aMag,
                        ayMps2 = kotlin.math.sin(eastAngle) * aMag,
                        rotationRateMag = if (idx == 0) 0.85 else 0.12,
                        uptime = t
                    )
                }
                fusion.ingestGPSSpeed(gpsMps, 0.7, 0.05, t, courseDegrees = 90.0, courseAccuracyDeg = 10.0)
                if (idx >= 1) {
                    assertTrue(
                        "Turn exit acceleration must not produce negative ΔIMU (${fusion.diagnostics.imuDeltaKmhOverTau})",
                        fusion.diagnostics.imuDeltaKmhOverTau >= -0.01
                    )
                }
            }
            repeat(25) {
                t += 0.02
                fusion.ingestHorizontalWorldAccel(0.0, 0.0, 0.05, t)
            }
            assertTrue("Post-turn speed must track 32.4 km/h (got ${fusion.speedKmh})", fusion.speedKmh > 29.0)
        }

        // Part B: 90° turn + acceleration WITHOUT GPS course
        run {
            val fusion = SpeedFusionEngine()
            var t = 20.0
            fusion.ingestGPSSpeed(0.0, 0.6, 0.05, t)
            for (step in 1..100) {
                t += 0.02
                fusion.ingestHorizontalWorldAccel(2.5, 0.0, 0.08, t)
                if (step % 50 == 0) {
                    fusion.ingestGPSSpeed((step / 50) * 2.2, 0.6, 0.05, t)
                }
            }
            val climbGps = listOf(3.8, 6.8, 8.5)
            for ((idx, gpsMps) in climbGps.withIndex()) {
                repeat(50) {
                    t += 0.02
                    fusion.ingestHorizontalWorldAccel(0.0, 2.5, 0.15, t)
                }
                fusion.ingestGPSSpeed(gpsMps, 0.8, 0.05, t)
                if (idx >= 1) {
                    assertTrue(fusion.diagnostics.imuDeltaKmhOverTau >= -0.01)
                }
            }
            repeat(25) {
                t += 0.02
                fusion.ingestHorizontalWorldAccel(0.0, 0.0, 0.05, t)
            }
            assertTrue("Course-free 90° turn exit must catch up smoothly (got ${fusion.speedKmh})", fusion.speedKmh > 26.0)
        }

        // Part C: Steady cruise with -0.25 m/s² pitch bias must not continuously leak downward
        run {
            val fusion = SpeedFusionEngine()
            var t = 30.0
            val cruiseMps = 25.0 / 3.6
            fusion.ingestGPSSpeed(cruiseMps, 0.5, 0.05, t)
            for (step in 1..250) {
                t += 0.02
                fusion.ingestHorizontalWorldAccel(-0.25, 0.0, 0.05, t)
                if (step % 50 == 0) {
                    fusion.ingestGPSSpeed(cruiseMps, 0.5, 0.05, t)
                }
            }
            assertTrue("Cruise speed leaked too low: ${fusion.speedKmh}", fusion.speedKmh in 23.8..25.8)
            assertTrue(kotlin.math.abs(fusion.diagnostics.imuDeltaKmhOverTau) < 0.5)
        }
    }

    @Test
    fun testBatteryTelemetryResolverBackgroundXiaohaHoldAndBLEYield() {
        val resolver = BatteryTelemetryResolver(xiaohaStaleTimeoutSec = 180.0, xiaohaBackgroundHoldTimeoutSec = 1800.0)
        val cfg = BatterySettingsConfig(xiaohaEnabled = true)
        val xiaoha = XiaohaAdvertisementParser.parse("HBB1000000002SOC078", "XH-1", -62, uptimeSec = 100.0)!!

        val expiredDefault = resolver.resolve(false, null, null, false, null, null, null, xiaoha, cfg, 600.0)
        assertEquals(BatterySourceKind.NONE, expiredDefault.sourceKind)
        assertNull(expiredDefault.percent)

        val held = resolver.resolve(false, null, null, false, null, null, null, xiaoha, cfg, 600.0, allowStaleXiaohaHold = true)
        assertEquals(BatterySourceKind.XIAOHA_BLE, held.sourceKind)
        assertEquals(78, held.percent)
        assertEquals(500.0, held.xiaohaAgeSec!!, 0.1)

        val bleWins = resolver.resolve(false, null, null, true, 82, 76.5, 300.0, xiaoha, cfg, 600.0, allowStaleXiaohaHold = true)
        assertEquals(BatterySourceKind.VEHICLE_BLE, bleWins.sourceKind)
        assertEquals(82, bleWins.percent)

        val expiredHold = resolver.resolve(false, null, null, false, null, null, null, xiaoha, cfg, 2000.0, allowStaleXiaohaHold = true)
        assertEquals(BatterySourceKind.NONE, expiredHold.sourceKind)
        assertNull(expiredHold.percent)
    }

    @Test
    fun testHeartbeatPacerSpacingAndBacklogAutoDrain() {
        val pacer = NinebotHeartbeatPacer()

        // 1. Spacing guard blocks double-sends inside 0.85s (e.g. recovery + periodic timer overlap)
        assertTrue(pacer.consumePeriodicTick(10.0))
        pacer.recordSent(10.0)
        assertFalse(pacer.canSendImmediateRecovery(10.2))
        assertFalse(pacer.consumePeriodicTick(10.5))
        assertEquals(0.65, pacer.remainingDelayUntilNextSend(10.2), 0.01)
        assertTrue(pacer.canSendImmediateRecovery(10.9))

        // 2. Normal healthy replies (lag=0, low RTT) feed congestion governor and never trigger drain
        val ok = pacer.recordReply(echoed = 5L, currentCounter = 5L, rttMs = 42.0, now = 15.0)
        assertTrue(ok.feedCongestionGovernor)
        assertEquals(0, ok.startedDrainSkipTicks)
        assertFalse(ok.finishedDrain)
        assertFalse(pacer.isDraining)

        // 3. Simulate dashboard 5013 RX queue lagging by 2 packets (~2050 ms RTT) for 3 consecutive replies
        val b1 = pacer.recordReply(echoed = 18L, currentCounter = 20L, rttMs = 2030.0, now = 20.0)
        assertEquals(0, b1.startedDrainSkipTicks)
        assertTrue(b1.feedCongestionGovernor)

        val b2 = pacer.recordReply(echoed = 19L, currentCounter = 21L, rttMs = 2045.0, now = 21.0)
        assertEquals(0, b2.startedDrainSkipTicks)
        assertTrue(b2.feedCongestionGovernor)

        val b3 = pacer.recordReply(echoed = 20L, currentCounter = 22L, rttMs = 2060.0, now = 22.0)
        assertEquals(2, b3.startedDrainSkipTicks)
        assertEquals(2, b3.lagPackets)
        assertFalse(b3.feedCongestionGovernor)
        assertTrue(pacer.isDraining)

        // 4. While draining, next 2 periodic ticks are skipped and stale flushing pongs do NOT poison governor
        assertFalse(pacer.consumePeriodicTick(23.0))
        val flush1 = pacer.recordReply(echoed = 21L, currentCounter = 22L, rttMs = 1050.0, now = 23.1)
        assertFalse(flush1.feedCongestionGovernor)
        assertFalse(flush1.finishedDrain)

        assertFalse(pacer.consumePeriodicTick(24.0))
        assertTrue(pacer.consumePeriodicTick(25.0))
        pacer.recordSent(25.0)

        // 5. Fresh reply (lag=0, 45ms) exits drain cleanly and requests smoothed RTT snap
        val recovered = pacer.recordReply(echoed = 23L, currentCounter = 23L, rttMs = 45.0, now = 25.05)
        assertTrue(recovered.feedCongestionGovernor)
        assertTrue(recovered.snapSmoothedRtt)
        assertTrue(recovered.finishedDrain)
        assertFalse(pacer.isDraining)

        // 6. Drain cooldown (12s) prevents immediate re-triggering before t=34s
        pacer.recordReply(echoed = 24L, currentCounter = 26L, rttMs = 2000.0, now = 26.0)
        pacer.recordReply(echoed = 25L, currentCounter = 27L, rttMs = 2000.0, now = 27.0)
        val cooled = pacer.recordReply(echoed = 26L, currentCounter = 28L, rttMs = 2000.0, now = 28.0)
        assertEquals(0, cooled.startedDrainSkipTicks)

        // 7. Deep backlog (e.g. 7-inch 11-packet queue) chains rapid continuation drains without 12s stall
        val deepPacer = NinebotHeartbeatPacer()
        deepPacer.recordReply(echoed = 10L, currentCounter = 21L, rttMs = 11_050.0, now = 100.0)
        deepPacer.recordReply(echoed = 11L, currentCounter = 22L, rttMs = 11_050.0, now = 101.0)
        val d1 = deepPacer.recordReply(echoed = 12L, currentCounter = 23L, rttMs = 11_050.0, now = 102.0)
        assertEquals(3, d1.startedDrainSkipTicks)
        assertFalse(d1.feedCongestionGovernor)
        assertFalse(deepPacer.consumePeriodicTick(103.0))
        assertFalse(deepPacer.consumePeriodicTick(104.0))
        assertFalse(deepPacer.consumePeriodicTick(105.0))
        val cont1 = deepPacer.recordReply(echoed = 15L, currentCounter = 23L, rttMs = 8_050.0, now = 106.8)
        assertEquals(0, cont1.startedDrainSkipTicks)
        assertFalse(cont1.feedCongestionGovernor)
        val cont2 = deepPacer.recordReply(echoed = 16L, currentCounter = 24L, rttMs = 8_050.0, now = 107.8)
        assertEquals(3, cont2.startedDrainSkipTicks)
        assertFalse(cont2.feedCongestionGovernor)

        // 8. Edge-triggered (`EPOLLET`) 5-inch dashboard fixed 3-packet pipeline:
        // zero replies arrive while paused, and resuming TX pops counter-3 in ~25ms without shrinking lag.
        val epollPacer = NinebotHeartbeatPacer()
        for (c in 1L..4L) {
            val t = c.toDouble()
            assertTrue(epollPacer.consumePeriodicTick(t))
            epollPacer.recordSent(t, c)
        }
        epollPacer.recordReply(echoed = 1L, currentCounter = 4L, rttMs = 3020.0, now = 4.02)
        assertTrue(epollPacer.consumePeriodicTick(5.0))
        epollPacer.recordSent(5.0, 5L)
        epollPacer.recordReply(echoed = 2L, currentCounter = 5L, rttMs = 3020.0, now = 5.02)
        assertTrue(epollPacer.consumePeriodicTick(6.0))
        epollPacer.recordSent(6.0, 6L)
        val probeStart = epollPacer.recordReply(echoed = 3L, currentCounter = 6L, rttMs = 3060.0, now = 6.06)
        assertEquals(3, probeStart.startedDrainSkipTicks)

        assertFalse(epollPacer.consumePeriodicTick(7.0))
        assertFalse(epollPacer.consumePeriodicTick(8.0))
        assertFalse(epollPacer.consumePeriodicTick(9.0))

        assertTrue(epollPacer.consumePeriodicTick(10.0))
        epollPacer.recordSent(10.0, 7L)
        val afterProbe1 = epollPacer.recordReply(echoed = 4L, currentCounter = 7L, rttMs = 6025.0, now = 10.025)
        assertFalse(afterProbe1.newlyPinnedPipelineLag)
        assertEquals(0, afterProbe1.pinnedPipelineLag)

        var lastProbe2Trigger: NinebotHeartbeatPacer.ReplyDecision? = null
        for (step in 0 until 9) {
            val sendT = 11.0 + step.toDouble()
            val ctr = 8L + step.toLong()
            assertTrue(epollPacer.consumePeriodicTick(sendT))
            epollPacer.recordSent(sendT, ctr)
            lastProbe2Trigger = epollPacer.recordReply(echoed = ctr - 3L, currentCounter = ctr, rttMs = 3020.0, now = sendT + 0.02)
            assertFalse(lastProbe2Trigger?.feedCongestionGovernor ?: true)
        }
        assertEquals(3, lastProbe2Trigger?.startedDrainSkipTicks)
        assertFalse(epollPacer.consumePeriodicTick(20.0))
        assertFalse(epollPacer.consumePeriodicTick(21.0))
        assertFalse(epollPacer.consumePeriodicTick(22.0))

        assertTrue(epollPacer.consumePeriodicTick(23.0))
        epollPacer.recordSent(23.0, 17L)
        val pinned = epollPacer.recordReply(echoed = 14L, currentCounter = 17L, rttMs = 6025.0, now = 23.025)
        assertTrue(pinned.newlyPinnedPipelineLag)
        assertEquals(3, pinned.pinnedPipelineLag)
        assertTrue(pinned.snapSmoothedRtt)
        assertEquals(25.0, pinned.effectiveRttMs, 0.5)
        assertFalse(epollPacer.isDraining)

        for (step in 0 until 15) {
            val sendT = 24.0 + step.toDouble()
            val ctr = 18L + step.toLong()
            assertTrue(epollPacer.consumePeriodicTick(sendT))
            epollPacer.recordSent(sendT, ctr)
            val dec = epollPacer.recordReply(echoed = ctr - 3L, currentCounter = ctr, rttMs = 3020.0, now = sendT + 0.02)
            assertEquals(0, dec.startedDrainSkipTicks)
            assertEquals(20.0, dec.effectiveRttMs, 0.5)
            assertTrue(dec.feedCongestionGovernor)
        }

        // Real Wi-Fi congestion adding 2 excess packets atop pinned lag=3 reports ~2040ms and drains only 2 packets
        epollPacer.recordSent(50.0, 44L)
        epollPacer.recordSent(51.0, 45L)
        epollPacer.recordSent(52.0, 46L)
        val realCong1 = epollPacer.recordReply(echoed = 41L, currentCounter = 46L, rttMs = 5040.0, now = 52.04)
        assertEquals(2040.0, realCong1.effectiveRttMs, 1.0)
        epollPacer.recordSent(53.0, 47L)
        epollPacer.recordReply(echoed = 42L, currentCounter = 47L, rttMs = 5040.0, now = 53.04)
        epollPacer.recordSent(54.0, 48L)
        val realCong3 = epollPacer.recordReply(echoed = 43L, currentCounter = 48L, rttMs = 5040.0, now = 54.04)
        assertEquals(2, realCong3.startedDrainSkipTicks)
    }

    @Test
    fun testBLEClientUsesInjectedBootTimeClockForSpeedFreshness() {
        // Simulates Android CLOCK_BOOTTIME (elapsedRealtimeNanos) being 100,000s ahead of CLOCK_MONOTONIC (System.nanoTime)
        val sleepOffsetSec = 100_000.0
        val bootTimeClock: () -> Double = { System.nanoTime() / 1_000_000_000.0 + sleepOffsetSec }

        val transport = MockBLETransport()
        val vehicle = MockNinebotV2VehicleResponder(VEC_SN, VEC_BLE_KEY_HEX_16)
        vehicle.setRegisterUInt16LE(0x01, 0x26, 325) // 32.5 km/h
        vehicle.attach(transport)

        val fastTiming = NinebotBLETelemetryClient.TimingConfig(
            authTimeoutSec = 1.0,
            requestTimeoutSec = 0.2,
            pollIntervalSec = 0.01
        )
        val client = NinebotBLETelemetryClient(
            transport = transport,
            timing = fastTiming,
            clockSec = bootTimeClock
        )
        client.connect(
            credentials = NinebotBLECredentials(sn = VEC_SN, bleKeyHex = VEC_BLE_KEY_HEX_16),
            profile = NinebotVehicleProfile.DEFAULT_TWO_WHEELER
        )

        val deadline = System.currentTimeMillis() + 2_000L
        while (System.currentTimeMillis() < deadline) {
            if (client.state.isConnected && client.telemetry.speedKmh != null && client.telemetry.lastSpeedUpdatedUptimeSec != null) {
                break
            }
            Thread.sleep(15)
        }
        val snap = client.telemetry
        assertTrue(client.state.isConnected)
        assertEquals(32.5, snap.speedKmh ?: -1.0, 0.01)
        val stampedUptime = snap.lastSpeedUpdatedUptimeSec
        assertNotNull(stampedUptime)
        val ageSec = bootTimeClock() - stampedUptime!!
        assertTrue("Speed freshness age must match injected boot-time clock (< 2s, got $ageSec)", ageSec in -0.1..2.0)
        client.shutdown()
    }

    @Test
    fun testDISStatus0xB2LockBitDecodingAndPowerCyclePolling() {
        // 1. Direct decoding of real mzmix25 DIS 0x01:0xB2 values (0xD801 unlocked/on <-> 0xD803 locked/off)
        var tel = VehicleBLETelemetry()
        val (okPower, t1) = tel.applyDecodedPayload(byteArrayOf(0x7E, 0x05), NinebotTelemetryField.MAIN_POWER)
        assertTrue(okPower)
        tel = t1
        assertEquals(true, tel.effectiveVehiclePoweredOn)

        val (okOn, t2) = tel.applyDecodedPayload(byteArrayOf(0x01, 0xD8.toByte()), NinebotTelemetryField.DIS_STATUS)
        assertTrue(okOn)
        tel = t2
        assertEquals(0xD801, tel.disStatusRaw)
        assertEquals(false, tel.isVehicleLocked)
        assertEquals(true, tel.effectiveVehiclePoweredOn)

        val (okOff, t3) = tel.applyDecodedPayload(byteArrayOf(0x03, 0xD8.toByte()), NinebotTelemetryField.DIS_STATUS)
        assertTrue(okOff)
        tel = t3
        assertEquals(0xD803, tel.disStatusRaw)
        assertTrue(tel.disStatusSupported)
        assertEquals(true, tel.isVehicleLocked)
        assertEquals(false, tel.effectiveVehiclePoweredOn)

        // Transient DIS 0x01:0xB2 timeout degradation must NOT fall back to constantly non-zero VCU 0x03
        val degraded = tel.clearField(NinebotTelemetryField.DIS_STATUS)
        assertNull(degraded.disStatusRaw)
        assertTrue(degraded.disStatusSupported)
        assertEquals(0x057E, degraded.mainPowerRaw)
        assertNull(degraded.effectiveVehiclePoweredOn)

        // Transient BLE reconnect clears live readings while keeping disStatusSupported so early VCU 0x03 cannot fabricate ON
        val cleared = tel.clearLiveReadings()
        assertNull(cleared.disStatusRaw)
        assertNull(cleared.mainPowerRaw)
        assertTrue(cleared.disStatusSupported)
        assertNull(cleared.effectiveVehiclePoweredOn)
        val (okPostReconnectPower, afterReconnectPower) = cleared.applyDecodedPayload(
            byteArrayOf(0x5E, 0x05),
            NinebotTelemetryField.MAIN_POWER
        )
        assertTrue(okPostReconnectPower)
        assertNull(afterReconnectPower.effectiveVehiclePoweredOn)

        // Explicit new-session reset clears vehicle capability memory so non-0xB2 models fall back to VCU 0x03 cleanly
        val resetCap = tel.clearLiveReadings(resetVehicleCapabilities = true)
        assertFalse(resetCap.disStatusSupported)
        val (okLegacyPower, legacyTel) = resetCap.applyDecodedPayload(
            byteArrayOf(0x01, 0x00),
            NinebotTelemetryField.MAIN_POWER
        )
        assertTrue(okLegacyPower)
        assertEquals(true, legacyTel.effectiveVehiclePoweredOn)

        // 2. End-to-end read-only BLE polling catches 0xD801 -> 0xD803 -> 0xD801 transition
        val transport = MockBLETransport()
        val vehicle = MockNinebotV2VehicleResponder(VEC_SN, VEC_BLE_KEY_HEX_16)
        vehicle.setRegisterUInt16LE(0x01, 0x26, 0)
        vehicle.setRegisterUInt16LE(0x01, 0xB2, 0xD801)
        vehicle.setRegisterUInt16LE(0x09, 0x03, 0x057E)
        vehicle.attach(transport)

        val fastTiming = NinebotBLETelemetryClient.TimingConfig(
            authTimeoutSec = 1.0,
            requestTimeoutSec = 0.2,
            pollIntervalSec = 0.005
        )
        val client = NinebotBLETelemetryClient(transport = transport, timing = fastTiming)
        client.connect(
            credentials = NinebotBLECredentials(sn = VEC_SN, bleKeyHex = VEC_BLE_KEY_HEX_16),
            profile = NinebotVehicleProfile.DEFAULT_TWO_WHEELER
        )

        fun waitFor(timeoutMs: Long = 2_000L, predicate: () -> Boolean): Boolean {
            val deadline = System.currentTimeMillis() + timeoutMs
            while (System.currentTimeMillis() < deadline) {
                if (predicate()) return true
                Thread.sleep(10)
            }
            return predicate()
        }

        assertTrue(waitFor { client.telemetry.disStatusRaw == 0xD801 })
        assertEquals(true, client.telemetry.effectiveVehiclePoweredOn)

        vehicle.setRegisterUInt16LE(0x01, 0xB2, 0xD803)
        assertTrue(waitFor { client.telemetry.disStatusRaw == 0xD803 })
        assertEquals(true, client.telemetry.isVehicleLocked)
        assertEquals(false, client.telemetry.effectiveVehiclePoweredOn)

        vehicle.setRegisterUInt16LE(0x01, 0xB2, 0xD801)
        assertTrue(waitFor { client.telemetry.disStatusRaw == 0xD801 })
        assertEquals(false, client.telemetry.isVehicleLocked)
        assertEquals(true, client.telemetry.effectiveVehiclePoweredOn)

        for (req in vehicle.auditedRequests) {
            if (!req.isHandshake) assertEquals(0x01, req.command)
        }
        client.shutdown()

        // 3. Regression (real-log 14:16:39): once DIS 0x01:0xB2 confirms locked while VCU 0x03=1374 stays non-zero,
        //    dropping DIS 0x01:0xB2 (timeout degradation) must NEVER fabricate a false OFF->ON power-on transition.
        val dropTransport = MockBLETransport()
        val dropVehicle = MockNinebotV2VehicleResponder(VEC_SN, VEC_BLE_KEY_HEX_16)
        dropVehicle.setRegisterUInt16LE(0x01, 0x26, 0)
        dropVehicle.setRegisterUInt16LE(0x01, 0xB2, 0x9842) // locked/off
        dropVehicle.setRegisterUInt16LE(0x09, 0x03, 1374)   // non-zero even when locked
        dropVehicle.attach(dropTransport)

        val dropTiming = NinebotBLETelemetryClient.TimingConfig(
            authTimeoutSec = 1.0,
            requestTimeoutSec = 0.04,
            pollIntervalSec = 0.008,
            backgroundStandbyPollIntervalSec = 0.015,
            registerCooldownSec = 0.12,
            maxRegisterCooldownSec = 0.25,
            maxConsecutiveTimeouts = 10
        )
        val dropClient = NinebotBLETelemetryClient(transport = dropTransport, timing = dropTiming)
        val dropLogLock = Any()
        var observedTrueDuringDrop = false
        var disDropped = false
        val dropLogs = mutableListOf<String>()
        dropClient.onLog = { msg -> synchronized(dropLogLock) { dropLogs.add(msg) } }
        dropClient.onTelemetryUpdated = { snap ->
            synchronized(dropLogLock) {
                if (disDropped && snap.effectiveVehiclePoweredOn == true) {
                    observedTrueDuringDrop = true
                }
            }
        }
        dropClient.setBackgroundStandbyMode(true)
        dropClient.connect(
            credentials = NinebotBLECredentials(sn = VEC_SN, bleKeyHex = VEC_BLE_KEY_HEX_16),
            profile = NinebotVehicleProfile.DEFAULT_TWO_WHEELER
        )
        assertTrue(waitFor(3_000L) { dropClient.telemetry.disStatusRaw == 0x9842 })
        assertEquals(false, dropClient.telemetry.effectiveVehiclePoweredOn)
        assertTrue(dropClient.telemetry.disStatusSupported)

        synchronized(dropLogLock) { disDropped = true }
        dropVehicle.dropRegister(0x01, 0xB2)
        assertTrue(waitFor(3_000L) { dropClient.telemetry.disStatusRaw == null && dropClient.telemetry.mainPowerRaw == 1374 })
        assertTrue(dropClient.telemetry.disStatusSupported)
        assertNull(dropClient.telemetry.effectiveVehiclePoweredOn)
        assertFalse(synchronized(dropLogLock) { observedTrueDuringDrop })
        assertFalse(synchronized(dropLogLock) { dropLogs.any { it.contains("检测到车辆开机") } })

        synchronized(dropLogLock) { disDropped = false }
        dropVehicle.restoreRegister(0x01, 0xB2)
        dropVehicle.setRegisterUInt16LE(0x01, 0xB2, 0xD841)
        assertTrue(waitFor(3_000L) { dropClient.telemetry.disStatusRaw == 0xD841 })
        assertEquals(true, dropClient.telemetry.effectiveVehiclePoweredOn)
        dropClient.shutdown()
    }

    @Test
    fun testAppUpdateCheckerSemVerAndParsersAndUrlPinning() {
        // 1. Semantic version parsing & comparison
        val v135 = AppSemanticVersion.parse("v1.3.5")
        val v1310 = AppSemanticVersion.parse("1.3.10")
        val v135Beta2 = AppSemanticVersion.parse("v1.3.5-beta.2")
        val v135Beta10 = AppSemanticVersion.parse("v1.3.5-beta.10")
        val v167 = AppSemanticVersion.parse("1.6.7")
        val v1671 = AppSemanticVersion.parse("v1.6.7.1")
        val v1672 = AppSemanticVersion.parse("1.6.7.2")
        val v168 = AppSemanticVersion.parse("1.6.8")
        assertNotNull(v135)
        assertNotNull(v1310)
        assertNotNull(v135Beta2)
        assertNotNull(v135Beta10)
        assertNotNull(v167)
        assertNotNull(v1671)
        assertNotNull(v1672)
        assertNotNull(v168)
        assertTrue(v1310!! > v135!!)
        assertTrue(v135 > v135Beta10!!)
        assertTrue(v135Beta10 > v135Beta2!!)
        assertTrue(v1671!! > v167!!)
        assertTrue(v1672!! > v1671)
        assertTrue(v168!! > v1672)
        assertEquals("1.6.7.1", v1671.coreString)
        assertEquals("v1.6.7.1", v1671.normalizedTag)
        assertTrue(AppUpdateChecker.isNewer(v1671, "1.6.7"))
        assertFalse(AppUpdateChecker.isNewer(v1671, "1.6.7.1"))
        assertFalse(AppUpdateChecker.isNewer(v135, "1.3.5"))
        assertTrue(AppUpdateChecker.isNewer(v1310, "1.3.5"))
        assertNull(AppSemanticVersion.parse("404"))
        assertNull(AppSemanticVersion.parse(""))
        assertNull(AppSemanticVersion.parse("not-a-version"))

        // 2. jsDelivr parser ignores prerelease for stable installs and picks highest version
        val jsDelivrJson = """
            {
              "type": "gh",
              "name": "zyfzsi/NinebotDash",
              "versions": [
                { "version": "1.3.6-beta.1" },
                { "version": "1.3.4" },
                { "version": "1.3.5" }
              ]
            }
        """.trimIndent()
        val stableParsed = AppUpdateChecker.parseJsDelivrVersions(jsDelivrJson, allowPrerelease = false)
        assertEquals(v135, stableParsed?.version)
        assertEquals(AppUpdateChecker.DEFAULT_RELEASES_PAGE_URL, stableParsed?.releaseUrl)

        val betaParsed = AppUpdateChecker.parseJsDelivrVersions(jsDelivrJson, allowPrerelease = true)
        assertEquals("v1.3.6-beta.1", betaParsed?.tagName)

        // 3. GitHub Releases Atom parser extracts tag, title, and pinned URL
        val atomXml = """
            <?xml version="1.0" encoding="UTF-8"?>
            <feed xmlns="http://www.w3.org/2005/Atom">
              <entry>
                <id>tag:github.com,2008:Repository/1/v1.3.7-beta.1</id>
                <link rel="alternate" type="text/html" href="https://github.com/zyfzsi/NinebotDash/releases/tag/v1.3.7-beta.1"/>
                <title>NinebotDash v1.3.7-beta.1</title>
              </entry>
              <entry>
                <id>tag:github.com,2008:Repository/1/v1.3.6</id>
                <link rel="alternate" type="text/html" href="https://github.com/zyfzsi/NinebotDash/releases/tag/v1.3.6"/>
                <title>NinebotDash v1.3.6 (Build 15)</title>
              </entry>
            </feed>
        """.trimIndent()
        val atomParsed = AppUpdateChecker.parseGitHubReleasesAtom(atomXml, allowPrerelease = false, sourceName = "gh-proxy.com")
        assertEquals("v1.3.6", atomParsed?.tagName)
        assertEquals("NinebotDash v1.3.6 (Build 15)", atomParsed?.title)
        assertEquals("https://github.com/zyfzsi/NinebotDash/releases/tag/v1.3.6", atomParsed?.releaseUrl)
        assertEquals("gh-proxy.com", atomParsed?.sourceName)

        // 4. Shields JSON parser
        val shieldsJson = """{"label":"release","message":"v1.3.6","value":"v1.3.6"}"""
        val shieldsParsed = AppUpdateChecker.parseShieldsReleaseJson(shieldsJson, allowPrerelease = false)
        assertEquals("v1.3.6", shieldsParsed?.tagName)
        assertEquals(AppUpdateChecker.DEFAULT_RELEASES_PAGE_URL, shieldsParsed?.releaseUrl)

        // 5. GitHub Latest Release JSON parser + strict URL pinning against proxy hijack
        val ghHijackedJson = """
            {
              "tag_name": "v1.3.6",
              "name": "NinebotDash v1.3.6",
              "html_url": "https://evil.example.com/phishing.apk",
              "draft": false,
              "prerelease": false
            }
        """.trimIndent()
        val ghParsed = AppUpdateChecker.parseGitHubLatestReleaseJson(ghHijackedJson, allowPrerelease = false)
        assertEquals("v1.3.6", ghParsed?.tagName)
        assertEquals(AppUpdateChecker.DEFAULT_RELEASES_PAGE_URL, ghParsed?.releaseUrl)

        val ghDraftJson = """{"tag_name":"v1.4.0","draft":true,"prerelease":false}"""
        assertNull(AppUpdateChecker.parseGitHubLatestReleaseJson(ghDraftJson, allowPrerelease = true))
    }

    @Test
    fun testV2HandshakeDiagnosticsRedaction32ByteKeyAndMixedCaseBLEName() {
        val fastTiming = NinebotBLETelemetryClient.TimingConfig(
            authTimeoutSec = 1.0,
            requestTimeoutSec = 0.05,
            pollIntervalSec = 0.01,
            registerCooldownSec = 10.0,
            maxConsecutiveTimeouts = 4,
            maxConsecutiveMACErrors = 2,
            reconnectBaseDelaySec = 0.06,
            reconnectMaxDelaySec = 0.12
        )

        // 1. 32-byte (64-HEX) V2 key + mixed-case BLE name connects & reads telemetry with sanitized logs
        val mixedBleName = "Ninebot_Test01"
        val okTransport = MockBLETransport()
        val okVehicle = MockNinebotV2VehicleResponder(VEC_SN, VEC_BLE_KEY_HEX_32, mixedBleName).apply {
            setRegisterUInt16LE(0x01, 0x26, 325) // 32.5 km/h
            attach(okTransport)
        }
        val okLogs = java.util.Collections.synchronizedList(ArrayList<String>())
        val okClient = NinebotBLETelemetryClient(okTransport, fastTiming).apply {
            onLog = { okLogs.add(it) }
        }
        okClient.connect(
            NinebotBLECredentials(VEC_SN, VEC_BLE_KEY_HEX_32, preferredDeviceName = mixedBleName),
            NinebotVehicleProfile.DEFAULT_TWO_WHEELER
        )

        val deadline = System.currentTimeMillis() + 2000L
        while (System.currentTimeMillis() < deadline) {
            val spd = okClient.telemetry.speedKmh
            if (okClient.state.isConnected && spd != null && abs(spd - 32.5) < 0.01) break
            Thread.sleep(15)
        }
        okClient.syncBarrier()
        assertTrue(okClient.state.isConnected)
        assertEquals(32.5, okClient.telemetry.speedKmh!!, 0.01)

        val joinedOkLogs = okLogs.joinToString("\n").lowercase()
        assertTrue(okLogs.any { it.contains("0x5B") && it.contains("0x5D") })
        assertFalse(joinedOkLogs.contains(VEC_BLE_KEY_HEX_16))
        assertFalse(joinedOkLogs.contains(VEC_BLE_KEY_HEX_32))
        assertFalse(joinedOkLogs.contains(NinebotHex.encode(VEC_AUTH_PARAM)))
        for (req in okVehicle.auditedRequests) {
            assertNotEquals("SET_PWD (0x5C) must NEVER be sent", 0x5C, req.command)
            if (!req.isHandshake) assertEquals(0x01, req.command)
        }
        okClient.shutdown()

        // 2. Rejected 0x5D logs sanitized diagnostic summary while UI message stays plain Chinese
        val rejTransport = MockBLETransport()
        MockNinebotV2VehicleResponder(VEC_SN, VEC_BLE_KEY_HEX_16).apply {
            authIndexToReturn = 2
            attach(rejTransport)
        }
        val rejLogs = java.util.Collections.synchronizedList(ArrayList<String>())
        val rejClient = NinebotBLETelemetryClient(rejTransport, fastTiming).apply {
            onLog = { rejLogs.add(it) }
        }
        rejClient.connect(NinebotBLECredentials(VEC_SN, VEC_BLE_KEY_HEX_16), NinebotVehicleProfile.DEFAULT_TWO_WHEELER)
        Thread.sleep(250)
        rejClient.syncBarrier()

        val st = rejClient.state
        assertTrue("Expected KeyInvalid, got $st", st is NinebotBLEConnectionState.KeyInvalid)
        val uiMsg = (st as NinebotBLEConnectionState.KeyInvalid).message
        assertTrue(uiMsg.contains("不匹配"))
        assertFalse(uiMsg.contains("0x5B"))
        assertFalse(uiMsg.contains("0x5D"))
        assertFalse(uiMsg.contains("0x5C"))
        assertFalse(uiMsg.contains("V2"))
        assertEquals(1, rejTransport.connectCount)
        assertTrue(rejLogs.any { it.contains("0x5D摘要：") && it.contains("idx=2") })
        assertFalse(rejLogs.joinToString("\n").lowercase().contains(VEC_BLE_KEY_HEX_16))
        rejClient.shutdown()
    }

    @Test
    fun testAmapGeoMathAndNavigationParsers() {
        val beijingWgs = NavigationGeoPoint(39.9087, 116.3975)
        val beijingGcj = GeoCoordMath.wgs84ToGcj02(beijingWgs)
        val shift = GeoCoordMath.haversineMeters(beijingWgs, beijingGcj)
        assertTrue("Expected China GCJ-02 shift in 200..900m, got $shift", shift in 200.0..900.0)

        val nyWgs = NavigationGeoPoint(40.7128, -74.0060)
        assertEquals(nyWgs, GeoCoordMath.wgs84ToGcj02(nyWgs))

        val px = GeoCoordMath.latLngToWorldPx(beijingGcj, 16)
        val back = GeoCoordMath.worldPxToLatLng(px, 16)
        assertEquals(beijingGcj.latitude, back.latitude, 1e-6)
        assertEquals(beijingGcj.longitude, back.longitude, 1e-6)

        assertEquals("abcd****wxyz", AmapKeyRedactor.mask("abcdef1234567890wxyz"))
        assertEquals("(未配置)", AmapKeyRedactor.mask(""))

        val tipsJson = """
            {"status":"1","info":"OK","infocode":"10000","tips":[
              {"id":"B01","name":"天安门","district":"北京市东城区","location":"116.397463,39.909187","address":"长安街北侧","city":[]},
              {"id":"B02","name":"朝阳区","district":"北京市","location":"","address":[]}
            ]}
        """.trimIndent()
        val tips = AmapWebServiceClient.parseInputTipsResponse(tipsJson, beijingGcj)
        assertEquals(1, tips.size)
        assertEquals("天安门", tips[0].name)
        assertNotNull(tips[0].distanceMeters)

        val placeJson = """
            {"status":"1","info":"OK","infocode":"10000","pois":[
              {"id":"P1","name":"三里屯","address":"工体北路","cityname":"北京市","adname":"朝阳区","location":"116.455294,39.937492"}
            ]}
        """.trimIndent()
        val pois = AmapWebServiceClient.parsePlaceTextResponse(placeJson, beijingGcj)
        assertEquals(1, pois.size)
        assertEquals("北京市朝阳区", pois[0].district)

        val dirJson = """
            {"status":"1","info":"OK","infocode":"10000","route":{
              "origin":"116.481028,39.989643","destination":"116.480000,39.992000",
              "paths":[{"distance":"320","duration":"62","steps":[
                {"instruction":"向北骑行120米左转","orientation":"北","road_name":"阜荣街","step_distance":120,
                 "cost":{"duration":"24"},"navi":{"action":"左转","assistant_action":""},
                 "polyline":"116.481028,39.989643;116.481028,39.990723"},
                {"instruction":"沿望京街向西骑行200米到达目的地","orientation":"西","road_name":"望京街","step_distance":"200",
                 "cost":{"duration":"38"},"navi":{"action":"","assistant_action":"到达目的地"},
                 "polyline":"116.481028,39.990723;116.478700,39.990723"}
              ]}]
            }}
        """.trimIndent()
        val route = AmapWebServiceClient.parseDirectionV5Response(
            dirJson,
            NavigationTravelMode.ELECTROBIKE,
            beijingGcj,
            beijingGcj,
            "望京SOHO"
        )
        assertEquals(2, route.steps.size)
        assertEquals(320.0, route.totalDistanceMeters, 0.1)
        assertEquals(62.0, route.totalDurationSeconds, 0.1)
        assertEquals(NavigationManeuver.LEFT, route.steps[0].maneuver)
        assertEquals(NavigationManeuver.ARRIVE, route.steps[1].maneuver)

        val errJson = """{"status":"0","info":"USERKEY_PLAT_NOMATCH","infocode":"10009"}"""
        val err = assertThrows(AmapNavigationException::class.java) {
            AmapWebServiceClient.parseInputTipsResponse(errJson)
        }
        assertTrue(err.message.contains("Web服务"))
    }

    @Test
    fun testCyclingNavigationEngineAndFrameGateNavSensitivity() {
        val p0 = NavigationGeoPoint(35.0000, 139.0000)
        val p1 = NavigationGeoPoint(35.0020, 139.0000)
        val p2 = NavigationGeoPoint(35.0020, 138.9980)

        val route = NavigationRoute(
            travelMode = NavigationTravelMode.ELECTROBIKE,
            origin = p0,
            destination = p2,
            destinationName = "测试目的地",
            totalDistanceMeters = 404.0,
            totalDurationSeconds = 80.0,
            steps = listOf(
                NavigationRouteStep("向北骑行222米左转", "主干道", "北", 222.0, 44.0, NavigationManeuver.LEFT, "左转", listOf(p0, p1)),
                NavigationRouteStep("向西骑行182米到达目的地", "西街", "西", 182.0, 36.0, NavigationManeuver.ARRIVE, "到达目的地", listOf(p1, p2))
            )
        )

        val engine = CyclingNavigationEngine()
        engine.startRoute(route, uptime = 10.0)

        val mid1 = NavigationGeoPoint(35.0010, 139.0000)
        val out1 = engine.update(mid1, 5.0, 0.0, 28.0, 12.0)
        assertEquals(NavigationStatus.NAVIGATING, out1.hudState.status)
        assertEquals(NavigationManeuver.LEFT, out1.hudState.maneuver)
        assertEquals("西街", out1.hudState.nextRoadName)
        assertTrue(out1.hudState.nextTurnDistanceMeters in 90.0..130.0)
        assertEquals(0.0, out1.hudState.nextTurnX, 2.0)
        assertTrue(out1.hudState.nextTurnY < -40.0)
        assertFalse(out1.shouldRequestReroute)

        val offPt = NavigationGeoPoint(35.0010, 139.0013)
        assertFalse(engine.update(offPt, 6.0, 90.0, 20.0, 26.0).shouldRequestReroute)
        val off2 = engine.update(offPt, 6.0, 90.0, 20.0, 30.5)
        assertTrue(off2.shouldRequestReroute)
        assertEquals(NavigationStatus.REROUTING, off2.hudState.status)
        assertFalse(engine.update(offPt, 6.0, 90.0, 20.0, 35.0).shouldRequestReroute)

        val back = engine.update(NavigationGeoPoint(35.0020, 138.9990), 5.0, 270.0, 20.0, 38.0)
        assertEquals(NavigationStatus.NAVIGATING, back.hudState.status)
        val arrived = engine.update(p2, 5.0, 270.0, 5.0, 45.0)
        assertEquals(NavigationStatus.ARRIVED, arrived.hudState.status)
        assertNull(engine.currentRoute)
        assertEquals(NavigationStatus.IDLE, engine.currentStatus)

        val afterArrival = engine.update(p2, 5.0, 270.0, 0.0, 46.0)
        assertEquals(NavigationStatus.IDLE, afterArrival.hudState.status)
        assertEquals("", afterArrival.hudState.destinationName)
        assertFalse(afterArrival.shouldRequestReroute)

        val gate = DashboardFrameGate(0.5)
        val parked1 = TelemetrySnapshot(
            speedKmh = 0.0, longitudinalG = 0.0, vehiclePowerWatts = 0.0, isSimulated = false,
            navigation = NavigationHUDState(status = NavigationStatus.NAVIGATING, maneuver = NavigationManeuver.LEFT, nextTurnDistanceMeters = 120.0, nextRoadName = "阜荣街", mapBackdropToken = 1)
        )
        assertTrue(gate.shouldSend(parked1, DashboardTheme.NAV_HUD, 50.0))
        assertFalse(gate.shouldSend(parked1, DashboardTheme.NAV_HUD, 50.1))
        val parked2 = parked1.copy(navigation = parked1.navigation!!.copy(mapBackdropToken = 2))
        assertTrue(gate.shouldSend(parked2, DashboardTheme.NAV_HUD, 50.15))
        val parked3 = parked2.copy(navigation = parked2.navigation!!.copy(nextRoadName = "望京街"))
        assertTrue(gate.shouldSend(parked3, DashboardTheme.NAV_HUD, 50.2))
        val parked4 = parked3.copy(navigation = parked3.navigation!!.copy(simpleMode = true))
        assertTrue(gate.shouldSend(parked4, DashboardTheme.NAV_HUD, 50.25))

        val simpleEngine = CyclingNavigationEngine()
        val simpleOut = simpleEngine.update(
            wgs84Point = NavigationGeoPoint(39.9087, 116.3975),
            gpsAccuracyMeters = 5.0,
            headingDegrees = 0.0,
            speedKmh = 20.0,
            uptime = 1.0,
            tileAlignment = NavigationTileAlignment(zoom = 16, centerWorldPx = GeoCoordMath.MercatorPixel(0.0, 0.0), token = 7),
            simpleMode = true
        )
        assertTrue(simpleOut.hudState.simpleMode)
        assertFalse(simpleOut.hudState.hasMapBackdrop)
    }

    @Test
    fun testNavigationEdgeCasesStrictJsonUTurnStaleFixAndMercatorAlignment() {
        // 1. GCJ-02 excludes Seoul & Hanoi while keeping Beijing & Mohe inside mainland bounds
        assertTrue(GeoCoordMath.isOutOfChina(37.5665, 126.9780))
        assertTrue(GeoCoordMath.isOutOfChina(21.0285, 105.8542))
        assertFalse(GeoCoordMath.isOutOfChina(39.9042, 116.4074))
        assertFalse(GeoCoordMath.isOutOfChina(53.4500, 122.3600))

        // 2. Sanitized unknown error NEVER echoes raw provider text or key fragments
        val secretErr = assertThrows(AmapNavigationException::class.java) {
            AmapWebServiceClient.parseInputTipsResponse("""{"status":"0","info":"ECHO_SECRET_KEY_123456","infocode":"99999"}""")
        }
        assertFalse(secretErr.message.contains("ECHO_SECRET_KEY"))
        assertFalse(secretErr.message.contains("HTTP"))

        // 3. Strict MiniJsonParser rejects trailing junk, leading zero, leading dot, invalid escape, lone surrogate, bad exponent
        val malformedPayloads = listOf(
            """{"status":"1"} trailing""",
            """{"status":01}""",
            """{"status":.4}""",
            """{"status":"1","info":"\q"}""",
            """{"status":"1","info":"\uD83D"}""",
            """{"status":"1","count":1e+}"""
        )
        for (bad in malformedPayloads) {
            val ex = assertThrows(AmapNavigationException::class.java) {
                AmapWebServiceClient.parseInputTipsResponse(bad)
            }
            assertEquals("PARSE_ERROR", ex.code)
        }
        // Valid escaped emoji surrogate pair still parses cleanly
        val emojiTips = AmapWebServiceClient.parseInputTipsResponse(
            """{"status":"1","infocode":"10000","tips":[{"id":"E1","name":"咖啡\uD83D\uDE00","district":"朝阳区","location":"116.45,39.93","address":[]}]}"""
        )
        assertEquals(1, emojiTips.size)
        assertTrue(emojiTips[0].name.startsWith("咖啡"))

        // 4. Out-and-back U-turn holds 掉头 3 m before junction and advances monotonically on return leg
        val a = NavigationGeoPoint(35.0000, 139.0000)
        val b = NavigationGeoPoint(35.0020, 139.0000)
        val uTurnRoute = NavigationRoute(
            travelMode = NavigationTravelMode.ELECTROBIKE,
            origin = a,
            destination = a,
            destinationName = "折返终点",
            totalDistanceMeters = 444.0,
            totalDurationSeconds = 90.0,
            steps = listOf(
                NavigationRouteStep("向北222米掉头", "中轴路", "北", 222.0, 45.0, NavigationManeuver.U_TURN, "掉头", listOf(a, b)),
                NavigationRouteStep("向南222米到达", "中轴路", "南", 222.0, 45.0, NavigationManeuver.ARRIVE, "到达目的地", listOf(b, a))
            )
        )
        val uEngine = CyclingNavigationEngine()
        uEngine.startRoute(uTurnRoute, uptime = 10.0)
        val atStart = uEngine.update(a, 5.0, 0.0, 15.0, 11.0, fixUptime = 11.0)
        assertEquals(NavigationStatus.NAVIGATING, atStart.hudState.status)
        assertEquals(NavigationManeuver.U_TURN, atStart.hudState.maneuver)

        val beforeTurn = uEngine.update(NavigationGeoPoint(35.001973, 139.0000), 4.0, 0.0, 16.0, 20.0, fixUptime = 20.0)
        assertEquals(NavigationManeuver.U_TURN, beforeTurn.hudState.maneuver)

        val ret1 = uEngine.update(NavigationGeoPoint(35.0015, 139.0000), 4.0, 180.0, 18.0, 26.0, fixUptime = 26.0)
        val ret2 = uEngine.update(NavigationGeoPoint(35.0008, 139.0000), 4.0, 180.0, 18.0, 32.0, fixUptime = 32.0)
        assertTrue(ret1.hudState.routeProgress > 0.55)
        assertTrue(ret2.hudState.routeProgress > ret1.hudState.routeProgress)

        // 5. Stale GPS fix (unchanged fixUptime for 6s) must NOT trigger reroute
        val offPt = NavigationGeoPoint(35.0010, 139.0015)
        assertFalse(uEngine.update(offPt, 5.0, 90.0, 15.0, 40.0, fixUptime = 40.0).shouldRequestReroute)
        assertFalse(uEngine.update(offPt, 5.0, 90.0, 15.0, 46.0, fixUptime = 40.0).shouldRequestReroute)

        // 6. Road-endpoint arrival fires cleanly even if destination pin is 46 m off-road
        val offRoadDest = NavigationGeoPoint(35.0020, 139.00051)
        val offRoadRoute = NavigationRoute(
            travelMode = NavigationTravelMode.ELECTROBIKE,
            origin = a,
            destination = offRoadDest,
            destinationName = "园区内部",
            totalDistanceMeters = 222.0,
            totalDurationSeconds = 45.0,
            steps = listOf(NavigationRouteStep("直行", "园区路", "北", 222.0, 45.0, NavigationManeuver.ARRIVE, "到达", listOf(a, b)))
        )
        val endEngine = CyclingNavigationEngine()
        endEngine.startRoute(offRoadRoute, uptime = 10.0)
        endEngine.update(NavigationGeoPoint(35.0012, 139.0000), 4.0, 0.0, 20.0, 15.0, fixUptime = 15.0)
        val atRoadEnd = endEngine.update(b, 4.0, 0.0, 6.0, 22.0, fixUptime = 22.0)
        assertEquals(NavigationStatus.ARRIVED, atRoadEnd.hudState.status)

        // 7. Standstill compass jitter does NOT rotate free-ride camera
        val idleEngine = CyclingNavigationEngine()
        val h1 = idleEngine.update(a, 5.0, 10.0, 0.0, 10.0, fixUptime = 10.0)
        val h2 = idleEngine.update(a, 5.0, 185.0, 0.0, 12.0, fixUptime = 12.0)
        assertEquals(h1.hudState.mapHeadingDeg, h2.hudState.mapHeadingDeg, 0.1)

        // 8. Unified Mercator alignment at high latitude (53.45 N) & off-route projected split
        val hiStart = NavigationGeoPoint(53.4500, 139.0000)
        val hiEnd = NavigationGeoPoint(53.45225, 139.0000)
        val hiRoute = NavigationRoute(
            travelMode = NavigationTravelMode.ELECTROBIKE,
            origin = hiStart,
            destination = hiEnd,
            destinationName = "北极点",
            totalDistanceMeters = 250.0,
            totalDurationSeconds = 45.0,
            steps = listOf(NavigationRouteStep("直行", "北纬路", "北", 250.0, 45.0, NavigationManeuver.STRAIGHT, "直行", listOf(hiStart, hiEnd)))
        )
        val hiEngine = CyclingNavigationEngine()
        hiEngine.startRoute(hiRoute, uptime = 10.0)
        val cell = GeoCoordMath.quantizedTileCell(hiStart, 16, 128.0)
        val align = NavigationTileAlignment(16, cell.centerWorldPx, 1)
        val hiOut = hiEngine.update(hiStart, 4.0, 0.0, 45.0, 12.0, align, fixUptime = 12.0)
        val expectedEndY = (GeoCoordMath.latLngToWorldPx(hiEnd, 16).y - GeoCoordMath.latLngToWorldPx(hiStart, 16).y) * hiOut.hudState.mapBackdropScale
        assertEquals(expectedEndY, hiOut.hudState.destY, 0.05)

        val offOut = hiEngine.update(NavigationGeoPoint(53.4505, 139.00041), 4.0, 0.0, 20.0, 14.0, align, fixUptime = 14.0)
        assertTrue(offOut.hudState.upcomingPoints.first().x < -10.0)
    }

    @Test
    fun testNavigationLaneAccuracyHeadingGuardAndBorderBounds() {
        // 1. Border cities inside mainland China MUST still receive GCJ-02 offset (while excluding Seoul/Hanoi/Taipei)
        assertFalse(GeoCoordMath.isOutOfChina(22.01, 100.79)) // Xishuangbanna / Jinghong
        assertFalse(GeoCoordMath.isOutOfChina(21.48, 101.56)) // Mengla
        assertFalse(GeoCoordMath.isOutOfChina(21.54, 107.97)) // Dongxing
        assertFalse(GeoCoordMath.isOutOfChina(39.95, 124.35)) // Dandong
        assertTrue(GeoCoordMath.isOutOfChina(37.5665, 126.9780)) // Seoul
        assertTrue(GeoCoordMath.isOutOfChina(21.0285, 105.8542)) // Hanoi
        assertTrue(GeoCoordMath.isOutOfChina(25.0330, 121.5654)) // Taipei

        // 2. Lane-faithful positioning on a wide road (route runs North along right carriageway; rider is 14 m West on left side)
        val rStart = NavigationGeoPoint(35.0000, 139.0000)
        val rEnd = NavigationGeoPoint(35.0040, 139.0000)
        val northRoute = NavigationRoute(
            travelMode = NavigationTravelMode.ELECTROBIKE,
            origin = rStart,
            destination = rEnd,
            destinationName = "北向主干道",
            totalDistanceMeters = 444.0,
            totalDurationSeconds = 80.0,
            steps = listOf(NavigationRouteStep("向北直行", "主干道", "北", 444.0, 80.0, NavigationManeuver.STRAIGHT, "直行", listOf(rStart, rEnd)))
        )
        val engine = CyclingNavigationEngine()
        engine.startRoute(northRoute, uptime = 10.0)

        val metersPerDegLng = 111_319.49 * kotlin.math.cos(35.0010 * kotlin.math.PI / 180.0)
        val leftSide14m = NavigationGeoPoint(35.0010, 139.0000 - 14.0 / metersPerDegLng)

        // 2a. Stationary on left side: must NOT teleport rider across road onto right-side route centerline
        val parkedLeft = engine.update(
            wgs84Point = leftSide14m,
            gpsAccuracyMeters = 4.0,
            headingDegrees = 0.0,
            speedKmh = 0.0,
            uptime = 11.0,
            fixUptime = 11.0,
            hasValidCourse = false
        )
        assertTrue(parkedLeft.hudState.upcomingPoints.first().x > 5.0)
        assertFalse(parkedLeft.shouldRequestReroute)

        // 2b. Moving North at 25 km/h on left side (14 m >= 7.5 m): must preserve true left-side lane position
        val movingLeft = engine.update(
            wgs84Point = leftSide14m,
            gpsAccuracyMeters = 4.0,
            headingDegrees = 0.0,
            speedKmh = 25.0,
            uptime = 12.0,
            fixUptime = 12.0,
            hasValidCourse = true
        )
        assertTrue(movingLeft.hudState.upcomingPoints.first().x > 5.0)
        assertTrue(movingLeft.hudState.offRouteMeters < 20.0)

        // 2c. Moving North inside planned lane (2.5 m <= 3.5 m): soft snap absorbs minor single-lane GPS jitter
        val sameLane2_5m = NavigationGeoPoint(35.0015, 139.0000 - 2.5 / metersPerDegLng)
        var lastInLane = movingLeft
        for (step in 0 until 8) {
            val t = 13.0 + step * 0.5
            lastInLane = engine.update(
                wgs84Point = sameLane2_5m,
                gpsAccuracyMeters = 4.0,
                headingDegrees = 0.0,
                speedKmh = 25.0,
                uptime = t,
                fixUptime = t,
                hasValidCourse = true
            )
        }
        assertEquals(0.0, lastInLane.hudState.upcomingPoints.first().x, 0.5)

        // 2d. North-Up mode while moving Southbound: map stays at 0° North, riderHeadingDeg tracks ~180° South,
        // road snapping STILL works (uses true riderHeading, NOT cameraHeading=0°), and idle cruise honors northUp!
        val southNorthUpRoute = NavigationRoute(
            travelMode = NavigationTravelMode.ELECTROBIKE,
            origin = rEnd,
            destination = rStart,
            destinationName = "北向朝上南行测试",
            totalDistanceMeters = 444.0,
            totalDurationSeconds = 80.0,
            steps = listOf(NavigationRouteStep("向南直行", "主干道", "南", 444.0, 80.0, NavigationManeuver.STRAIGHT, "直行", listOf(rEnd, rStart)))
        )
        val northUpEngine = CyclingNavigationEngine()
        northUpEngine.setNorthUp(true)
        val idleNorthUp = northUpEngine.update(
            wgs84Point = rEnd,
            gpsAccuracyMeters = 4.0,
            headingDegrees = 135.0,
            speedKmh = 20.0,
            uptime = 1.0,
            fixUptime = 1.0,
            hasValidCourse = true
        )
        assertTrue(idleNorthUp.hudState.isNorthUp)
        assertEquals(0.0, idleNorthUp.hudState.mapHeadingDeg, 0.001)
        assertEquals(135.0, idleNorthUp.hudState.riderHeadingDeg, 1.0)

        northUpEngine.startRoute(southNorthUpRoute, uptime = 10.0, isReroute = false)
        val southLane2m = NavigationGeoPoint(35.0025, 139.0000 - 2.0 / metersPerDegLng)
        var lastSouthNorthUp = idleNorthUp
        for (step in 0 until 8) {
            val t = 11.0 + step * 0.5
            lastSouthNorthUp = northUpEngine.update(
                wgs84Point = southLane2m,
                gpsAccuracyMeters = 4.0,
                headingDegrees = 180.0,
                speedKmh = 25.0,
                uptime = t,
                fixUptime = t,
                hasValidCourse = true
            )
        }
        assertTrue(lastSouthNorthUp.hudState.isNorthUp)
        assertEquals(0.0, lastSouthNorthUp.hudState.mapHeadingDeg, 0.001)
        assertEquals(180.0, lastSouthNorthUp.hudState.riderHeadingDeg, 1.5)
        assertEquals(0.0, lastSouthNorthUp.hudState.upcomingPoints.first().x, 0.6)

        // 3. BLE wheel speed without valid GNSS course must NOT latch default 0° North on a Southbound route
        val southRoute = NavigationRoute(
            travelMode = NavigationTravelMode.ELECTROBIKE,
            origin = rEnd,
            destination = rStart,
            destinationName = "南向主干道",
            totalDistanceMeters = 444.0,
            totalDurationSeconds = 80.0,
            steps = listOf(NavigationRouteStep("向南直行", "主干道", "南", 444.0, 80.0, NavigationManeuver.STRAIGHT, "直行", listOf(rEnd, rStart)))
        )
        engine.startRoute(southRoute, uptime = 30.0, isReroute = false)
        val bleOnlySouth = engine.update(
            wgs84Point = NavigationGeoPoint(35.0030, 139.0000),
            gpsAccuracyMeters = 5.0,
            headingDegrees = 0.0,
            speedKmh = 18.0,
            uptime = 31.0,
            fixUptime = 31.0,
            hasValidCourse = false
        )
        assertEquals(180.0, bleOnlySouth.hudState.mapHeadingDeg, 2.0)

        val gnssLockedSouth = engine.update(
            wgs84Point = NavigationGeoPoint(35.0025, 139.0000),
            gpsAccuracyMeters = 5.0,
            headingDegrees = 182.0,
            speedKmh = 18.0,
            uptime = 32.0,
            fixUptime = 32.0,
            hasValidCourse = true
        )
        assertEquals(182.0, gnssLockedSouth.hudState.mapHeadingDeg, 0.5)
    }

    @Test
    fun testAmapLongDistanceFallbackAndMotorcycleRouting() {
        // 1. Corrected Amap infocode messages (20800 = OUT_OF_SERVICE, 20803 = OVER_DIRECTION_RANGE, 30001 = engine timeout)
        assertTrue(AmapWebServiceClient.friendlyErrorMessage("20800").contains("中国大陆"))
        assertTrue(AmapWebServiceClient.friendlyErrorMessage("20803").contains("距离过远"))
        assertFalse(AmapWebServiceClient.friendlyErrorMessage("20803").contains("过近"))
        assertTrue(AmapWebServiceClient.friendlyErrorMessage("30001").contains("超时"))

        // 2. Motorcycle mode metadata & v5 direction request builder
        assertEquals("motorcycle", NavigationTravelMode.MOTORCYCLE.rawValue)
        assertEquals("摩托车", NavigationTravelMode.MOTORCYCLE.shortLabel)
        assertEquals("摩托车导航", NavigationTravelMode.MOTORCYCLE.displayName)
        assertEquals(NavigationTravelMode.MOTORCYCLE, NavigationTravelMode.fromRaw("motorcycle"))

        val bj = NavigationGeoPoint(39.9042, 116.4074)
        val tj = NavigationGeoPoint(39.1256, 117.1909) // ~110 km SE
        val nearBj = NavigationGeoPoint(39.9300, 116.4074) // ~2.9 km N

        val motoNoHwy = AmapWebServiceClient.buildDirectionRequest("testkey1234567890", bj, tj, NavigationTravelMode.MOTORCYCLE, avoidHighwayForMotorcycle = true)
        assertEquals("/v5/direction/driving", motoNoHwy.path)
        assertEquals("35", motoNoHwy.params["strategy"])
        assertEquals("cost,navi,polyline", motoNoHwy.params["show_fields"])

        val motoAllowHwy = AmapWebServiceClient.buildDirectionRequest("testkey1234567890", bj, tj, NavigationTravelMode.MOTORCYCLE, avoidHighwayForMotorcycle = false)
        assertEquals("/v5/direction/driving", motoAllowHwy.path)
        assertEquals("32", motoAllowHwy.params["strategy"])

        // 3. Driving v5 parser handles nested path.cost.duration, step.cost.navi, and instruction fallback
        val drivingJson = """
        {"status":"1","info":"OK","infocode":"10000","route":{
          "origin":"116.407400,39.904200","destination":"117.190900,39.125600",
          "paths":[{"distance":"125000","cost":{"duration":"9600"},"steps":[
            {"instruction":"沿京津公路向东南行驶50000米右转进入主路","orientation":"东南","road_name":"京津公路","step_distance":"50000",
             "cost":{"duration":"3800","navi":{"action":"","assistant_action":"进入主路"}},
             "polyline":"116.407400,39.904200;116.800000,39.500000"},
            {"instruction":"沿津京线行驶75000米左转到达天津站","orientation":"东南","road_name":"津京线","step_distance":"75000",
             "cost":{"duration":"5800"},"navi":{"action":"2","assistant_action":""},
             "polyline":"116.800000,39.500000;117.190900,39.125600"}
          ]}]
        }}
        """.trimIndent()
        val parsedMoto = AmapWebServiceClient.parseDirectionV5Response(
            drivingJson, NavigationTravelMode.MOTORCYCLE, bj, tj, "天津站"
        )
        assertEquals(NavigationTravelMode.MOTORCYCLE, parsedMoto.travelMode)
        assertEquals(125_000.0, parsedMoto.totalDistanceMeters, 0.1)
        assertEquals(9_600.0, parsedMoto.totalDurationSeconds, 0.1)
        assertEquals(2, parsedMoto.steps.size)
        assertEquals(NavigationManeuver.RIGHT, parsedMoto.steps[0].maneuver)
        assertEquals(NavigationManeuver.ARRIVE, parsedMoto.steps[1].maneuver)
        assertFalse(parsedMoto.usedLongDistanceFallback)

        // 4. End-to-end long-distance fallback: electrobike 20803 -> /v5/direction/driving?strategy=35
        val calledRequests = ArrayList<Pair<String, Map<String, String>>>()
        val overRangeJson = """{"status":"0","info":"OVER_DIRECTION_RANGE","infocode":"20803"}"""
        val fallbackClient = AmapWebServiceClient(customTextLoader = { path, params ->
            calledRequests.add(path to LinkedHashMap(params))
            if (path == "/v5/direction/electrobike") overRangeJson else drivingJson
        })
        val fallbackRoute = fallbackClient.planCyclingRoute(
            "testkey1234567890", bj, tj, "天津站", NavigationTravelMode.ELECTROBIKE
        )
        assertTrue(fallbackRoute.usedLongDistanceFallback)
        assertEquals(NavigationTravelMode.ELECTROBIKE, fallbackRoute.travelMode)
        assertEquals(125_000.0, fallbackRoute.totalDistanceMeters, 0.1)
        assertEquals(listOf("/v5/direction/electrobike", "/v5/direction/driving"), calledRequests.map { it.first })
        assertEquals("35", calledRequests[1].second["strategy"])

        // 5. Short-distance 20802 does NOT fall back; long-distance (>30 km) 20802 DOES fall back
        val routeFailJson = """{"status":"0","info":"ROUTE_FAIL","infocode":"20802"}"""
        val strictClient = AmapWebServiceClient(customTextLoader = { path, _ ->
            if (path == "/v5/direction/electrobike") routeFailJson else drivingJson
        })
        val shortErr = assertThrows(AmapNavigationException::class.java) {
            strictClient.planCyclingRoute("testkey1234567890", bj, nearBj, "近处测试", NavigationTravelMode.ELECTROBIKE)
        }
        assertEquals("infocode_20802", shortErr.diagnosticCategory)

        val long20802Route = strictClient.planCyclingRoute("testkey1234567890", bj, tj, "天津站", NavigationTravelMode.ELECTROBIKE)
        assertTrue(long20802Route.usedLongDistanceFallback)

        // Direct motorcycle mode hits /v5/direction/driving once without fallback
        val motoRequests = ArrayList<Pair<String, Map<String, String>>>()
        val motoClient = AmapWebServiceClient(customTextLoader = { path, params ->
            motoRequests.add(path to LinkedHashMap(params))
            drivingJson
        })
        val directMoto = motoClient.planCyclingRoute(
            "testkey1234567890", bj, tj, "天津站", NavigationTravelMode.MOTORCYCLE, avoidHighwayForMotorcycle = false
        )
        assertFalse(directMoto.usedLongDistanceFallback)
        assertEquals(NavigationTravelMode.MOTORCYCLE, directMoto.travelMode)
        assertEquals(1, motoRequests.size)
        assertEquals("/v5/direction/driving", motoRequests[0].first)
        assertEquals("32", motoRequests[0].second["strategy"])

        // 6. CyclingNavigationEngine handles a 200 km / 2,000-vertex motorcycle route cleanly
        val longPts = (0..2000).map { i -> NavigationGeoPoint(35.0 + i * 0.0009, 139.0) }
        val longRoute = NavigationRoute(
            travelMode = NavigationTravelMode.MOTORCYCLE,
            origin = longPts.first(),
            destination = longPts.last(),
            destinationName = "长途摩旅终点",
            totalDistanceMeters = 200_000.0,
            totalDurationSeconds = 10_000.0,
            steps = listOf(
                NavigationRouteStep(
                    instruction = "沿国道向北行驶200公里到达终点",
                    roadName = "G108国道",
                    orientation = "北",
                    distanceMeters = 200_000.0,
                    durationSeconds = 10_000.0,
                    maneuver = NavigationManeuver.ARRIVE,
                    rawAction = "到达目的地",
                    polyline = longPts
                )
            )
        )
        val motoEngine = CyclingNavigationEngine()
        motoEngine.startRoute(longRoute, uptime = 10.0)
        val midPt = longPts[1000]
        val midOut = motoEngine.update(midPt, 5.0, 0.0, 90.0, 12.0, fixUptime = 12.0)
        assertEquals(NavigationStatus.NAVIGATING, midOut.hudState.status)
        assertEquals(NavigationTravelMode.MOTORCYCLE, midOut.hudState.travelMode)
        assertEquals(0.5, midOut.hudState.routeProgress, 0.02)
        assertTrue(midOut.hudState.mapScaleMetersPerPx > 2.3)

        // 50 m East of road stays on-route for motorcycle (effective threshold = 45 * 1.25 = 56.25 m)
        val slightlyWide = NavigationGeoPoint(midPt.latitude, midPt.longitude + 0.00055)
        val wideOut = motoEngine.update(slightlyWide, 5.0, 0.0, 85.0, 14.0, fixUptime = 14.0)
        assertFalse(wideOut.shouldRequestReroute)
        assertEquals(NavigationStatus.NAVIGATING, wideOut.hudState.status)

        // 150 m East sustained 4.5s triggers reroute once
        val farOff = NavigationGeoPoint(midPt.latitude, midPt.longitude + 0.00165)
        assertFalse(motoEngine.update(farOff, 5.0, 90.0, 60.0, 20.0, fixUptime = 20.0).shouldRequestReroute)
        assertFalse(motoEngine.update(farOff, 5.0, 90.0, 60.0, 22.0, fixUptime = 22.0).shouldRequestReroute)
        val offC = motoEngine.update(farOff, 5.0, 90.0, 60.0, 24.5, fixUptime = 24.5)
        assertTrue(offC.shouldRequestReroute)
        assertEquals(NavigationStatus.REROUTING, offC.hudState.status)
    }

    @Test
    fun testAmapMultiRouteSelectionParsingFallbackAndLabels() {
        val bj = NavigationGeoPoint(39.989643, 116.481028)
        val dest = NavigationGeoPoint(39.937492, 116.455294)

        // 1. buildDirectionRequest includes alternative_route=3 only when > 1
        val ebikeMulti = AmapWebServiceClient.buildDirectionRequest("testkey1234567890", bj, dest, NavigationTravelMode.ELECTROBIKE, alternativeRouteCount = 3)
        assertEquals("3", ebikeMulti.params["alternative_route"])
        val ebikeSingle = AmapWebServiceClient.buildDirectionRequest("testkey1234567890", bj, dest, NavigationTravelMode.ELECTROBIKE, alternativeRouteCount = 1)
        assertNull(ebikeSingle.params["alternative_route"])
        val motoMulti = AmapWebServiceClient.buildDirectionRequest("testkey1234567890", bj, dest, NavigationTravelMode.MOTORCYCLE, avoidHighwayForMotorcycle = true, alternativeRouteCount = 3)
        assertEquals("/v5/direction/driving", motoMulti.path)
        assertEquals("35", motoMulti.params["strategy"])
        assertEquals("3", motoMulti.params["alternative_route"])

        // 2. parseDirectionV5Routes returns up to 3 distinct routes, deduplicating exact duplicates & filtering numeric strategy
        val multiJson = """
        {"status":"1","info":"OK","infocode":"10000","count":"4","route":{
          "origin":"116.481028,39.989643","destination":"116.455294,39.937492",
          "paths":[
            {"distance":"7800","strategy":"0","cost":{"duration":"1320","traffic_lights":"14","tolls":"0"},"steps":[
              {"instruction":"沿望京街行驶","road_name":"望京街","step_distance":"2600","cost":{"duration":"440"},"navi":{"action":"直行"},"polyline":"116.481028,39.989643;116.475000,39.970000"},
              {"instruction":"沿无名道路行驶","road_name":"无名道路","step_distance":"1200","cost":{"duration":"200"},"navi":{"action":"左转"},"polyline":"116.475000,39.970000;116.468000,39.955000"},
              {"instruction":"沿三里屯路行驶","road_name":"三里屯路","step_distance":"4000","cost":{"duration":"680"},"navi":{"action":"到达目的地"},"polyline":"116.468000,39.955000;116.455294,39.937492"}
            ]},
            {"distance":"7800","strategy":"0","cost":{"duration":"1320","traffic_lights":"14","tolls":"0"},"steps":[
              {"instruction":"沿望京街行驶","road_name":"望京街","step_distance":"2600","cost":{"duration":"440"},"navi":{"action":"直行"},"polyline":"116.481028,39.989643;116.475000,39.970000"},
              {"instruction":"沿无名道路行驶","road_name":"无名道路","step_distance":"1200","cost":{"duration":"200"},"navi":{"action":"左转"},"polyline":"116.475000,39.970000;116.468000,39.955000"},
              {"instruction":"沿三里屯路行驶","road_name":"三里屯路","step_distance":"4000","cost":{"duration":"680"},"navi":{"action":"到达目的地"},"polyline":"116.468000,39.955000;116.455294,39.937492"}
            ]},
            {"distance":"7100","strategy":"","cost":{"duration":"1440","traffic_lights":"16","tolls":"0"},"steps":[
              {"instruction":"沿酒仙桥路行驶","road_name":"酒仙桥路","step_distance":"7100","cost":{"duration":"1440"},"navi":{"action":"到达目的地"},"polyline":"116.481028,39.989643;116.485000,39.960000;116.455294,39.937492"}
            ]},
            {"distance":"8300","strategy":"","cost":{"duration":"1380","traffic_lights":"8","tolls":"12"},"steps":[
              {"instruction":"沿东四环辅路行驶","road_name":"东四环辅路","step_distance":"8300","cost":{"duration":"1380"},"navi":{"action":"到达目的地"},"polyline":"116.481028,39.989643;116.492000,39.960000;116.455294,39.937492"}
            ]},
            {"distance":"9500","strategy":"备选四","cost":{"duration":"1700","traffic_lights":"20"},"steps":[
              {"instruction":"沿东五环行驶","road_name":"东五环","step_distance":"9500","cost":{"duration":"1700"},"navi":{"action":"到达目的地"},"polyline":"116.481028,39.989643;116.510000,39.960000;116.455294,39.937492"}
            ]}
          ]
        }}
        """.trimIndent()

        val parsed = AmapWebServiceClient.parseDirectionV5Routes(
            multiJson, NavigationTravelMode.ELECTROBIKE, bj, dest, "三里屯", maxRoutes = 3
        )
        assertEquals(3, parsed.size)
        assertEquals("", parsed[0].strategyLabel)
        assertEquals(listOf("望京街", "三里屯路"), parsed[0].viaRoads)
        assertEquals(14, parsed[0].trafficLightsCount)
        assertEquals(8, parsed[2].trafficLightsCount)
        assertEquals(12.0, parsed[2].tollsYuan!!, 0.01)

        // 3. Candidate labels differentiate recommended, shortest distance, fewest traffic lights
        val labels = NavigationRoute.assignCandidateLabels(parsed)
        assertEquals(listOf("推荐路线", "距离最短", "红绿灯最少"), labels)

        // 4. Overview downsampling preserves endpoints
        val densePts = (0..400).map { i -> NavigationGeoPoint(39.9 + i * 0.0005, 116.4) }
        val denseRoute = NavigationRoute(
            travelMode = NavigationTravelMode.MOTORCYCLE, origin = densePts.first(), destination = densePts.last(), destinationName = "终点",
            totalDistanceMeters = 22_000.0, totalDurationSeconds = 1800.0,
            steps = listOf(NavigationRouteStep("直行", "京密路", "北", 22_000.0, 1800.0, NavigationManeuver.ARRIVE, "到达", densePts))
        )
        val sampled = denseRoute.sampledOverviewPoints(maxPoints = 60)
        assertEquals(60, sampled.size)
        assertEquals(densePts.first(), sampled.first())
        assertEquals(densePts.last(), sampled.last())

        // 5. Defensive retry on 20000 when alternative_route=3 is rejected + long-distance 20803 fallback returning 3 routes
        val retryCalls = ArrayList<Pair<String, Map<String, String>>>()
        val invalidParamJson = """{"status":"0","info":"INVALID_PARAMS","infocode":"20000"}"""
        val retryClient = AmapWebServiceClient(customTextLoader = { path, params ->
            retryCalls.add(path to LinkedHashMap(params))
            if (params["alternative_route"] == "3") invalidParamJson else multiJson
        })
        val recovered = retryClient.planRouteOptions(
            "testkey1234567890", bj, dest, "三里屯", NavigationTravelMode.MOTORCYCLE, maxAlternatives = 3
        )
        assertEquals(3, recovered.size)
        assertEquals(2, retryCalls.size)
        assertEquals("3", retryCalls[0].second["alternative_route"])
        assertNull(retryCalls[1].second["alternative_route"])

        val fbCalls = ArrayList<Pair<String, Map<String, String>>>()
        val overRangeJson = """{"status":"0","info":"OVER_DIRECTION_RANGE","infocode":"20803"}"""
        val fbClient = AmapWebServiceClient(customTextLoader = { path, params ->
            fbCalls.add(path to LinkedHashMap(params))
            if (path == "/v5/direction/electrobike") overRangeJson else multiJson
        })
        val fbRoutes = fbClient.planRouteOptions(
            "testkey1234567890", bj, NavigationGeoPoint(39.1256, 117.1909),
            "天津站", NavigationTravelMode.ELECTROBIKE, maxAlternatives = 3
        )
        assertEquals(3, fbRoutes.size)
        assertTrue(fbRoutes.all { it.usedLongDistanceFallback && it.travelMode == NavigationTravelMode.ELECTROBIKE })
        assertEquals(listOf("/v5/direction/electrobike", "/v5/direction/driving"), fbCalls.map { it.first })
        assertEquals("3", fbCalls[1].second["alternative_route"])
    }

    @Test
    fun testPowerDecodingModeStandardVsUnsignedTenthWattAndLiveSwitch() {
        assertEquals(NinebotPowerDecodingMode.STANDARD, NinebotVehicleProfile.DEFAULT_TWO_WHEELER.powerDecodingMode)
        assertEquals(NinebotPowerDecodingMode.STANDARD, NinebotVehicleProfile.SCOOTER_GT3.powerDecodingMode)
        assertEquals(NinebotPowerDecodingMode.STANDARD, NinebotPowerDecodingMode.fromRaw(null))
        assertEquals(NinebotPowerDecodingMode.STANDARD, NinebotPowerDecodingMode.fromRaw("unknown"))
        assertEquals(NinebotPowerDecodingMode.UNSIGNED_TENTH_WATT, NinebotPowerDecodingMode.fromRaw("unsigned_tenth_watt"))

        // Standard mode preserves signed Int16 * 1 W (positive and negative regen)
        var stdTel = VehicleBLETelemetry()
        stdTel = stdTel.applyDecodedPayload(byteArrayOf(0xB0.toByte(), 0x04), NinebotTelemetryField.POWER, powerDecodingMode = NinebotPowerDecodingMode.STANDARD).second
        assertEquals(1200.0, stdTel.powerWatts!!, 0.01)
        stdTel = stdTel.applyDecodedPayload(byteArrayOf(0xE4.toByte(), 0xFD.toByte()), NinebotTelemetryField.POWER, powerDecodingMode = NinebotPowerDecodingMode.STANDARD).second
        assertEquals(-540.0, stdTel.powerWatts!!, 0.01)
        assertEquals(-540.0, stdTel.peakRegenWatts, 0.01)

        // Opt-in SPD mode decodes unsigned UInt16 * 0.1 W without wraparound
        var spdTel = VehicleBLETelemetry()
        spdTel = spdTel.applyDecodedPayload(byteArrayOf(0x60, 0x6D), NinebotTelemetryField.POWER, powerDecodingMode = NinebotPowerDecodingMode.UNSIGNED_TENTH_WATT).second
        assertEquals(2800.0, spdTel.powerWatts!!, 0.01)
        spdTel = spdTel.applyDecodedPayload(byteArrayOf(0xA8.toByte(), 0x99.toByte()), NinebotTelemetryField.POWER, powerDecodingMode = NinebotPowerDecodingMode.UNSIGNED_TENTH_WATT).second
        assertEquals(3933.6, spdTel.powerWatts!!, 0.01)
        spdTel = spdTel.applyDecodedPayload(byteArrayOf(0x48, 0xC2.toByte()), NinebotTelemetryField.POWER, powerDecodingMode = NinebotPowerDecodingMode.UNSIGNED_TENTH_WATT).second
        assertEquals(4973.6, spdTel.powerWatts!!, 0.01)
        assertEquals(4973.6, spdTel.peakPowerWatts, 0.01)
        assertEquals(0.0, spdTel.peakRegenWatts, 0.01)

        // Switching mode live clears stale negative peak and re-decodes next register read
        val transport = MockBLETransport()
        val vehicle = MockNinebotV2VehicleResponder(VEC_SN, VEC_BLE_KEY_HEX_16).apply {
            setRegisterUInt16LE(0x01, 0x26, 320)
            setRegisterUInt16LE(0x01, 0xBD, 39336)
            attach(transport)
        }
        val fastTiming = NinebotBLETelemetryClient.TimingConfig(
            authTimeoutSec = 1.0, requestTimeoutSec = 0.05, pollIntervalSec = 0.01,
            registerCooldownSec = 10.0, maxConsecutiveTimeouts = 4, maxConsecutiveMACErrors = 2,
            reconnectBaseDelaySec = 0.06, reconnectMaxDelaySec = 0.12
        )
        val client = NinebotBLETelemetryClient(transport, fastTiming)
        client.connect(NinebotBLECredentials(VEC_SN, VEC_BLE_KEY_HEX_16), NinebotVehicleProfile.DEFAULT_TWO_WHEELER)

        val d1 = System.currentTimeMillis() + 2000L
        while (System.currentTimeMillis() < d1) {
            if (client.telemetry.powerWatts != null) break
            Thread.sleep(15)
        }
        assertEquals(-26200.0, client.telemetry.powerWatts!!, 0.1)

        client.updateProfile(NinebotVehicleProfile.DEFAULT_TWO_WHEELER.copy(powerDecodingMode = NinebotPowerDecodingMode.UNSIGNED_TENTH_WATT))
        val d2 = System.currentTimeMillis() + 2000L
        while (System.currentTimeMillis() < d2) {
            if ((client.telemetry.powerWatts ?: -1.0) > 0.0) break
            Thread.sleep(15)
        }
        assertEquals(3933.6, client.telemetry.powerWatts!!, 0.1)
        assertEquals(0.0, client.telemetry.peakRegenWatts, 0.01)
        client.shutdown()
    }

    @Test
    fun testBLEHighFrequencyPollingPrioritizesSpeedTwoToOneAndTightAnimatorTau() {
        val animator = DisplayTelemetryAnimator()
        assertEquals(0.040, animator.bleSpeedTau, 1e-6)
        animator.step(TelemetrySnapshot(speedKmh = 0.0, telemetrySource = TelemetrySource.VEHICLE_BLE, bleConnected = true), 1.0 / 30.0)
        val after50ms = animator.step(TelemetrySnapshot(speedKmh = 15.0, telemetrySource = TelemetrySource.VEHICLE_BLE, bleConnected = true), 0.05)
        assertTrue("40ms BLE tau should reach >10 km/h in 50ms, got ${after50ms.speedKmh}", after50ms.speedKmh > 10.0)

        val transport = MockBLETransport()
        val vehicle = MockNinebotV2VehicleResponder(VEC_SN, VEC_BLE_KEY_HEX_16).apply {
            setRegisterUInt16LE(0x01, 0x26, 140)
            setRegisterInt16LE(0x01, 0xBD, 850)
            setRegisterUInt16LE(0x01, 0xB5, 92)
            attach(transport)
        }
        val fastTiming = NinebotBLETelemetryClient.TimingConfig(
            authTimeoutSec = 1.0, requestTimeoutSec = 0.05, pollIntervalSec = 0.008,
            registerCooldownSec = 10.0, maxConsecutiveTimeouts = 4, maxConsecutiveMACErrors = 2,
            reconnectBaseDelaySec = 0.06, reconnectMaxDelaySec = 0.12
        )
        val client = NinebotBLETelemetryClient(transport, fastTiming)
        client.connect(NinebotBLECredentials(VEC_SN, VEC_BLE_KEY_HEX_16), NinebotVehicleProfile.DEFAULT_TWO_WHEELER)

        val deadline = System.currentTimeMillis() + 2500L
        while (System.currentTimeMillis() < deadline) {
            if (client.readStats.first >= 24 && client.telemetry.batteryPercent != null) break
            Thread.sleep(15)
        }
        client.shutdown()

        val speedPolls = vehicle.auditedRequests.count { !it.isHandshake && it.board == 0x01 && it.register == 0x26 }
        val powerPolls = vehicle.auditedRequests.count { !it.isHandshake && it.board == 0x01 && it.register == 0xBD }
        assertTrue(powerPolls >= 3)
        assertTrue("Speed polls ($speedPolls) should outnumber power polls ($powerPolls)", speedPolls > powerPolls)
        val ratio = speedPolls.toDouble() / powerPolls.coerceAtLeast(1).toDouble()
        assertTrue("Expected ~2:1 speed:power ratio, got $speedPolls:$powerPolls", ratio in 1.5..2.6)
    }

    // MARK: - External Motor Controller (FarDriver Dual-Format, Auto-Params & Dual-BLE Arbiter)

    @Test
    fun testFarDriverDualFormatChecksumsResyncAndSpeedPowerDecoding() {
        // 1. New-format CRC-16 (seed 0x7F3C) & corruption rejection
        val speedFrame = MockFarDriverFrameBuilder.newSpeedFrame(rawRpm = 2000, gear = 3, brake = true)
        assertEquals(16, speedFrame.size)
        assertTrue(FarDriverChecksum.isNewFormat(speedFrame))
        assertTrue(FarDriverChecksum.isValidFrame(speedFrame))
        val badNew = speedFrame.copyOf().also { it[8] = (it[8].toInt() xor 0x04).toByte() }
        assertFalse(FarDriverChecksum.isValidFrame(badNew))

        // 2. Legacy-format 16-bit Sum & corruption rejection
        val legacySpeed = MockFarDriverFrameBuilder.buildLegacyFrame(index = 0) { f ->
            f[4] = 0x02
            f[6] = 0x07; f[7] = 0xD0.toByte()
            f[9] = 0x80.toByte()
        }
        assertTrue(FarDriverChecksum.isLegacyFormat(legacySpeed))
        assertTrue(FarDriverChecksum.isValidFrame(legacySpeed))
        val badLegacy = legacySpeed.copyOf().also { it[7] = (it[7].toInt() xor 0x01).toByte() }
        assertFalse(FarDriverChecksum.isValidFrame(badLegacy))

        // 3. Stream accumulator: AT+VERSION detection + spurious 0xAA + split chunks + coalesced frames
        val elecFrame = MockFarDriverFrameBuilder.newElectricalFrame(voltageVolts = 72.5, lineCurrentAmps = 50.0)
        val acc = FarDriverFrameAccumulator()
        val atRes = acc.feed("AT+VERSION\r\n".toByteArray(Charsets.US_ASCII))
        assertTrue(atRes.frames.isEmpty())
        assertTrue(atRes.sawATVersion)

        val stream = byteArrayOf(0x00, 0xAA.toByte(), 0x99.toByte(), 0x11) + speedFrame + elecFrame
        val r1 = acc.feed(stream.copyOfRange(0, 9))
        val r2 = acc.feed(stream.copyOfRange(9, 25))
        val r3 = acc.feed(stream.copyOfRange(25, stream.size))
        val extracted = r1.frames + r2.frames + r3.frames
        assertEquals(2, extracted.size)
        assertTrue(FarDriverChecksum.isNewFormat(extracted[0]))
        assertTrue(FarDriverChecksum.isNewFormat(extracted[1]))
        assertTrue(r1.droppedBytes + r2.droppedBytes + r3.droppedBytes > 0)

        // 4. Hub motor (20 pole pairs) speed, drive power, regen power, temps, SOC=0 -> null
        val driver = FarDriverControllerDriver()
        val hubCfg = ExternalControllerConfig(
            enabled = true,
            kind = ExternalControllerKind.FARDRIVER,
            deviceNameHint = "YuanQu680",
            wheelCircumferenceMeters = 1.42,
            motorPolePairs = 20,
            gearRatio = 1.0,
            speedCalibrationFactor = 1.0
        )
        val batch1 = speedFrame + elecFrame +
            MockFarDriverFrameBuilder.newMosTempFrame(48) +
            MockFarDriverFrameBuilder.newSocAndMotorTempFrame(soc = 0, motorTempC = 62)
        val res1 = driver.ingestNotification(batch1, ExternalControllerTelemetry(), hubCfg, 1_000L, 100.0)
        var tel = res1.telemetry
        assertEquals(4, res1.validFrames)
        assertTrue(res1.speedUpdated)
        assertEquals(400.0, tel.motorRpm!!, 0.01)
        assertEquals(34.08, tel.speedKmh!!, 0.02)
        assertEquals(3, tel.gear)
        assertEquals(true, tel.brakeActive)
        assertEquals(72.5, tel.packVoltageVolts!!, 0.05)
        assertEquals(50.0, tel.lineCurrentAmps!!, 0.05)
        assertEquals(3625.0, tel.powerWatts!!, 1.0)
        assertEquals(3625.0, tel.peakPowerWatts, 1.0)
        assertEquals(48, tel.controllerTempC)
        assertEquals(62, tel.motorTempC)
        assertNull(tel.batteryPercent)

        val batch2 = MockFarDriverFrameBuilder.newElectricalFrame(74.0, -12.5) +
            MockFarDriverFrameBuilder.newSpeedFrame(-150, gear = 1, brake = true) +
            MockFarDriverFrameBuilder.newSocAndMotorTempFrame(soc = 78, motorTempC = 64)
        val res2 = driver.ingestNotification(batch2, tel, hubCfg, 2_000L, 101.0)
        tel = res2.telemetry
        assertEquals(0.0, tel.speedKmh!!, 0.001)
        assertEquals(-925.0, tel.powerWatts!!, 1.0)
        assertEquals(-925.0, tel.peakRegenWatts, 1.0)
        assertEquals(3625.0, tel.peakPowerWatts, 1.0)
        assertEquals(78, tel.batteryPercent)

        // 5. Mid-drive (<16 pole pairs, gearRatio=4.0) + live calibration recompute
        val midCfg = hubCfg.copy(motorPolePairs = 5, gearRatio = 4.0, speedCalibrationFactor = 1.05)
        val midRes = driver.ingestNotification(speedFrame, ExternalControllerTelemetry(), midCfg, 3_000L, 102.0)
        assertEquals(44.73, midRes.telemetry.speedKmh!!, 0.02)
        val recomputed = driver.recomputeDerivedMetrics(midRes.telemetry, midCfg.copy(speedCalibrationFactor = 1.0))
        assertEquals(42.60, recomputed.speedKmh!!, 0.02)

        // 6. Legacy format decoding
        val legacyDriver = FarDriverControllerDriver()
        val legacyElec = MockFarDriverFrameBuilder.buildLegacyFrame(index = 1) { f ->
            val v = 720
            val a = 80
            f[2] = ((v ushr 8) and 0xFF).toByte(); f[3] = (v and 0xFF).toByte()
            f[4] = ((a ushr 8) and 0xFF).toByte(); f[5] = (a and 0xFF).toByte()
        }
        val legacyPoles = MockFarDriverFrameBuilder.buildLegacyFrame(index = 8) { f ->
            f[10] = 28
        }
        val lRes = legacyDriver.ingestNotification(legacySpeed + legacyElec + legacyPoles, ExternalControllerTelemetry(), hubCfg, 4_000L, 105.0)
        assertEquals(3, lRes.validFrames)
        assertEquals(34.08, lRes.telemetry.speedKmh!!, 0.02)
        assertEquals(1440.0, lRes.telemetry.powerWatts!!, 1.0)
        assertEquals(28, lRes.telemetry.autoParams.motorPolePairs)
    }

    @Test
    fun testFarDriverAutoReadParametersWritebackAndManualOverrideProtection() {
        val driver = FarDriverControllerDriver()
        val baseCfg = ExternalControllerConfig(
            enabled = true,
            kind = ExternalControllerKind.FARDRIVER,
            deviceNameHint = "YuanQu72680",
            autoSyncParamsOnConnect = true,
            wheelCircumferenceMeters = 1.42,
            motorPolePairs = 20,
            gearRatio = 1.0
        )

        val paramChunk = MockFarDriverFrameBuilder.newMotorParamsFrame(polePairs = 24, ratedVoltageVolts = 72.0) +
            MockFarDriverFrameBuilder.newWheelParamsFrame(rimInches = 12, widthMm = 90, aspectRatioPercent = 90, rateRatio = 1000) +
            MockFarDriverFrameBuilder.newModelNameFrame("ND72680")
        val res = driver.ingestNotification(paramChunk, ExternalControllerTelemetry(), baseCfg, 1_000L, 10.0)
        assertTrue(res.autoParamsUpdated)
        assertEquals("ND72680", res.telemetry.autoParams.controllerModel)
        assertEquals(24, res.telemetry.autoParams.motorPolePairs)
        assertEquals("90/90-12", res.telemetry.autoParams.tireSpecText)
        assertEquals(1.4665, res.telemetry.autoParams.wheelCircumferenceMeters!!, 0.005)
        assertNull(res.telemetry.autoParams.gearRatio)

        val (autoApplied, changed1) = baseCfg.applyingAutoParams(res.telemetry.autoParams)
        assertEquals(24, autoApplied.motorPolePairs)
        assertEquals(1.47, autoApplied.wheelCircumferenceMeters, 0.005)
        assertEquals(2, changed1.size)
        assertTrue(autoApplied.lastAutoSyncedSummary?.contains("ND72680") == true)

        val manualCfg = baseCfg.copy(wheelCircumferenceMeters = 1.55, manualOverrideWheelCircumference = true)
        val (protectedCfg, changed2) = manualCfg.applyingAutoParams(res.telemetry.autoParams, forceOverwriteManual = false)
        assertEquals(24, protectedCfg.motorPolePairs)
        assertEquals(1.55, protectedCfg.wheelCircumferenceMeters, 0.001)
        assertEquals(1, changed2.size)

        val (forcedCfg, _) = protectedCfg.applyingAutoParams(res.telemetry.autoParams, forceOverwriteManual = true)
        assertEquals(1.47, forcedCfg.wheelCircumferenceMeters, 0.005)
        assertFalse(forcedCfg.manualOverrideWheelCircumference)

        val zeroDriver = FarDriverControllerDriver()
        val invalidChunk = MockFarDriverFrameBuilder.newMotorParamsFrame(0, 0.0) +
            MockFarDriverFrameBuilder.newWheelParamsFrame(0, 0, 0, 0)
        val invalidRes = zeroDriver.ingestNotification(invalidChunk, ExternalControllerTelemetry(), baseCfg, 2_000L, 12.0)
        assertFalse(invalidRes.autoParamsUpdated)
        assertFalse(invalidRes.telemetry.autoParams.hasAnyValue)

        val midDriver = FarDriverControllerDriver()
        val midChunk = MockFarDriverFrameBuilder.newMotorParamsFrame(5, 72.0) +
            MockFarDriverFrameBuilder.newWheelParamsFrame(14, 80, 90, rateRatio = 4500)
        val midRes = midDriver.ingestNotification(midChunk, ExternalControllerTelemetry(), baseCfg, 3_000L, 14.0)
        assertEquals(5, midRes.telemetry.autoParams.motorPolePairs)
        assertEquals(4.5, midRes.telemetry.autoParams.gearRatio!!, 0.01)
    }

    @Test
    fun testExternalControllerBLEClientEndToEndWatchdogAndReadOnlyAudit() {
        val transport = MockControllerBLETransport()
        val clockLock = Any()
        var mockClock = 100.0
        val timing = ExternalControllerBLEClient.TimingConfig(
            staleFrameTimeoutSec = 0.25,
            watchdogTickSec = 0.04,
            reconnectBaseDelaySec = 0.05,
            reconnectMaxDelaySec = 0.12
        )
        val client = ExternalControllerBLEClient(
            transport = transport,
            timing = timing,
            clockSec = { synchronized(clockLock) { mockClock } }
        )

        val detectedAutoEvents = java.util.Collections.synchronizedList(ArrayList<Pair<ExternalControllerAutoParams, Boolean>>())
        client.onAutoParamsDetected = { params, force ->
            detectedAutoEvents.add(params to force)
        }

        val cfg = ExternalControllerConfig(
            enabled = true,
            kind = ExternalControllerKind.FARDRIVER,
            deviceNameHint = "YuanQuND72680",
            wheelCircumferenceMeters = 1.42,
            motorPolePairs = 20
        )
        client.connect(cfg)
        client.syncBarrier()
        client.syncBarrier()
        assertTrue(client.state.isConnected)
        assertEquals(1, transport.connectCount)

        transport.simulateNotification(
            MockFarDriverFrameBuilder.newMotorParamsFrame(20, 72.0) +
                MockFarDriverFrameBuilder.newModelNameFrame("ND72680")
        )
        for (step in 0 until 3) {
            synchronized(clockLock) { mockClock = 100.0 + step.toDouble() }
            transport.simulateNotification(
                MockFarDriverFrameBuilder.newSpeedFrame(2500) +
                    MockFarDriverFrameBuilder.newElectricalFrame(75.0, 40.0)
            )
            client.syncBarrier()
        }

        assertEquals(1, detectedAutoEvents.size)
        assertEquals("ND72680", detectedAutoEvents.first().first.controllerModel)
        assertEquals(false, detectedAutoEvents.first().second)
        assertTrue((client.telemetry.speedKmh ?: 0.0) > 40.0)
        assertEquals(3000.0, client.telemetry.powerWatts!!, 1.0)
        assertTrue(client.telemetry.tripDistanceKm > 0.02)
        assertTrue(client.telemetry.tripMaxSpeedKmh > 40.0)

        client.requestReSyncAutoParams()
        client.syncBarrier()
        assertEquals(2, detectedAutoEvents.size)
        assertEquals(true, detectedAutoEvents.last().second)

        synchronized(clockLock) { mockClock += 1.0 }
        val deadline = System.currentTimeMillis() + 1500L
        while (System.currentTimeMillis() < deadline && transport.connectCount < 2) {
            Thread.sleep(20)
        }
        assertTrue("Stale frame watchdog must auto-reconnect", transport.connectCount >= 2)

        for (frame in transport.writtenFrames) {
            assertArrayEquals(FarDriverBLEConstants.READ_ONLY_KEEPALIVE_PACKET, frame)
        }

        client.shutdown()
        assertEquals(ExternalControllerConnectionState.Disconnected, client.state)
        assertNull(client.telemetry.speedKmh)
    }

    @Test
    fun testDualBLETelemetrySourceArbiterBatteryIntegrationAndAnimator() {
        val baseGps = TelemetrySnapshot(
            speedKmh = 18.0,
            maxSpeedKmh = 22.0,
            avgSpeedKmh = 15.0,
            tripDistanceKm = 1.2,
            tripDurationSec = 280.0,
            telemetrySource = TelemetrySource.GPS_IMU,
            bleConnected = false
        )
        val nbTel = VehicleBLETelemetry(
            speedKmh = 32.0,
            powerWatts = 1100.0,
            peakPowerWatts = 1500.0,
            peakRegenWatts = -200.0,
            batteryPercent = 82,
            packVoltageVolts = 75.0,
            remainingRangeKm = 54.0,
            disStatusRaw = 0xD801,
            lastSpeedUpdatedUptimeSec = 99.8
        )
        val ctrlTel = ExternalControllerTelemetry(
            speedKmh = 58.4,
            powerWatts = 3850.0,
            peakPowerWatts = 4200.0,
            peakRegenWatts = -850.0,
            packVoltageVolts = 76.2,
            batteryPercent = null,
            tripDistanceKm = 6.4,
            tripMaxSpeedKmh = 62.0,
            tripAvgSpeedKmh = 41.0,
            tripDurationSec = 560.0,
            lastSpeedUpdatedUptimeSec = 99.9
        )

        val history = ArrayList<Double>()
        var lastHist = 0.0

        val dual = TelemetrySourceArbiter.merge(
            baseGpsSnapshot = baseGps,
            nowUptimeSec = 100.0,
            preferNinebotBLE = true,
            ninebotConnected = true,
            ninebotTelemetry = nbTel,
            ninebotSpeedHz = 10.0,
            controllerEnabled = true,
            useControllerSpeed = true,
            controllerConnected = true,
            controllerTelemetry = ctrlTel,
            controllerSpeedHz = 16.0,
            speedHistory = history,
            lastHistoryUptimeSec = lastHist
        )
        lastHist = dual.updatedLastHistoryUptimeSec
        assertEquals(TelemetrySource.EXTERNAL_CONTROLLER, dual.snapshot.telemetrySource)
        assertEquals(58.4, dual.snapshot.speedKmh, 0.01)
        assertEquals(3850.0, dual.snapshot.vehiclePowerWatts!!, 0.1)
        assertEquals(true, dual.snapshot.vehicleMainPowerOn)
        assertEquals(54.0, dual.snapshot.vehicleRangeKm!!, 0.01)
        assertEquals(76.2, dual.effectiveBleVoltageVolts!!, 0.01)
        assertEquals(82, dual.effectiveBleBatteryPercent)
        assertEquals(16.0, dual.activeDirectSpeedHz, 0.01)

        val nbFallback = TelemetrySourceArbiter.merge(
            baseGpsSnapshot = baseGps,
            nowUptimeSec = 101.0,
            preferNinebotBLE = true,
            ninebotConnected = true,
            ninebotTelemetry = nbTel,
            ninebotSpeedHz = 10.0,
            controllerEnabled = true,
            useControllerSpeed = true,
            controllerConnected = false,
            controllerTelemetry = ExternalControllerTelemetry(),
            controllerSpeedHz = 0.0,
            speedHistory = history,
            lastHistoryUptimeSec = lastHist
        )
        lastHist = nbFallback.updatedLastHistoryUptimeSec
        assertEquals(TelemetrySource.VEHICLE_BLE, nbFallback.snapshot.telemetrySource)
        assertEquals(32.0, nbFallback.snapshot.speedKmh, 0.01)
        assertEquals(1100.0, nbFallback.snapshot.vehiclePowerWatts!!, 0.1)

        val hybrid = TelemetrySourceArbiter.merge(
            baseGpsSnapshot = baseGps,
            nowUptimeSec = 101.5,
            preferNinebotBLE = true,
            ninebotConnected = true,
            ninebotTelemetry = nbTel,
            ninebotSpeedHz = 10.0,
            controllerEnabled = true,
            useControllerSpeed = false,
            controllerConnected = true,
            controllerTelemetry = ctrlTel,
            controllerSpeedHz = 16.0,
            speedHistory = history,
            lastHistoryUptimeSec = lastHist
        )
        lastHist = hybrid.updatedLastHistoryUptimeSec
        assertEquals(TelemetrySource.VEHICLE_BLE, hybrid.snapshot.telemetrySource)
        assertEquals(32.0, hybrid.snapshot.speedKmh, 0.01)
        assertEquals(3850.0, hybrid.snapshot.vehiclePowerWatts!!, 0.1)
        assertEquals(76.2, hybrid.effectiveBleVoltageVolts!!, 0.01)

        val fdOnly = TelemetrySourceArbiter.merge(
            baseGpsSnapshot = baseGps,
            nowUptimeSec = 102.0,
            preferNinebotBLE = true,
            ninebotConnected = false,
            ninebotTelemetry = VehicleBLETelemetry(),
            ninebotSpeedHz = 0.0,
            controllerEnabled = true,
            useControllerSpeed = true,
            controllerConnected = true,
            controllerTelemetry = ctrlTel,
            controllerSpeedHz = 16.0,
            speedHistory = history,
            lastHistoryUptimeSec = lastHist
        )
        val resolver = BatteryTelemetryResolver()
        val batEst = resolver.resolve(
            isDemoMode = false,
            demoPercent = null,
            demoVoltage = null,
            bleConnected = fdOnly.effectiveBleConnectedForBattery,
            bleBatteryPercent = fdOnly.effectiveBleBatteryPercent,
            bleVoltageVolts = fdOnly.effectiveBleVoltageVolts,
            blePowerWatts = fdOnly.effectiveBlePowerWatts,
            xiaohaReading = null,
            config = BatterySettingsConfig(xiaohaEnabled = false, voltagePlatform = BatteryVoltagePlatform.AUTO_48_OR_72),
            uptimeSec = 102.0
        )
        assertEquals(BatterySourceKind.VOLTAGE_ESTIMATED, batEst.sourceKind)
        assertEquals(72, batEst.nominalVoltage)
        assertEquals(76.2, batEst.voltageVolts!!, 0.01)

        val anim = DisplayTelemetryAnimator()
        anim.step(TelemetrySnapshot(speedKmh = 0.0, telemetrySource = TelemetrySource.EXTERNAL_CONTROLLER, bleConnected = true), 1.0 / 30.0)
        var tracked = 0.0
        repeat(6) {
            tracked = anim.step(
                TelemetrySnapshot(speedKmh = 50.0, telemetrySource = TelemetrySource.EXTERNAL_CONTROLLER, bleConnected = true),
                1.0 / 30.0
            ).speedKmh
        }
        assertTrue("External controller must use low-latency direct-BLE tracking (got $tracked)", tracked > 48.0)
    }

    @Test
    fun testFarDriverScannerFilteringImuLeadCompensationAndNinebotYieldMode() {
        // 1. Scanner false-positive filtering
        val fdDevice = BLEDiscoveredDevice("1", "CONTROLDM359", -68, advertisesNUS = false, advertisedServiceUUIDs = listOf("FFE0"))
        val yqDevice = BLEDiscoveredDevice("2", "YuanQuFOC680", -60, advertisesNUS = false, advertisedServiceUUIDs = emptyList())
        val antBms = BLEDiscoveredDevice("3", "ANT@BLE24AAUB-NC28", -65, advertisesNUS = false, advertisedServiceUUIDs = listOf("FFE0"))
        val aptCtrl = BLEDiscoveredDevice("4", "APTNeoPolo", -78, advertisesNUS = false, advertisedServiceUUIDs = listOf("FFE0"))
        val ledStrip = BLEDiscoveredDevice("5", "LEDDMX-00-126D", -55, advertisesNUS = false, advertisedServiceUUIDs = listOf("FFE0"))
        val yadea = BLEDiscoveredDevice("6", "YD_2353", -70, advertisesNUS = false, advertisedServiceUUIDs = listOf("FFE0"))
        assertEquals(ExternalControllerKind.FARDRIVER, ExternalControllerRegistry.matchedKind(fdDevice))
        assertEquals(ExternalControllerKind.FARDRIVER, ExternalControllerRegistry.matchedKind(yqDevice))
        assertFalse(FarDriverControllerDriver().matchesDiscoveredDevice(aptCtrl))
        assertEquals(ExternalControllerKind.APT_A8, ExternalControllerRegistry.matchedKind(aptCtrl))
        assertNull(ExternalControllerRegistry.matchedKind(antBms))
        assertNull(ExternalControllerRegistry.matchedKind(ledStrip))
        assertNull(ExternalControllerRegistry.matchedKind(yadea))
        assertFalse(ExternalControllerConfig.DEFAULT.imuLeadCompensationEnabled)
        assertEquals(2.5, NinebotBLETelemetryClient.TimingConfig.STANDARD.authTimeoutSec, 0.001)

        // 2. SpeedFusionEngine trailing IMU delta & Arbiter lead compensation + parked zero-guard
        val fusion = SpeedFusionEngine()
        var t = 10.0
        fusion.ingestGPSSpeed(4.0, 0.5, 0.05, t)
        repeat(40) {
            t += 0.02
            fusion.ingestHorizontalWorldAccel(3.0, 0.0, 0.05, t)
        }
        val deltaKmh = fusion.recentForwardDeltaKmh(0.6, t)
        assertTrue("Expected strong positive IMU lead delta (got $deltaKmh)", deltaKmh > 4.5)
        fusion.fusionEnabled = false
        assertEquals(0.0, fusion.recentForwardDeltaKmh(0.6, t), 1e-9)

        val hist = ArrayList<Double>()
        val ctrlMoving = ExternalControllerTelemetry(
            speedKmh = 20.3,
            powerWatts = 4000.0,
            lastSpeedUpdatedUptimeSec = 100.0
        )
        val ledRes = TelemetrySourceArbiter.merge(
            baseGpsSnapshot = TelemetrySnapshot(speedKmh = 21.0, telemetrySource = TelemetrySource.GPS_IMU),
            nowUptimeSec = 100.05,
            preferNinebotBLE = true,
            ninebotConnected = true,
            ninebotTelemetry = VehicleBLETelemetry(),
            ninebotSpeedHz = 0.0,
            controllerEnabled = true,
            useControllerSpeed = true,
            controllerConnected = true,
            controllerTelemetry = ctrlMoving,
            controllerSpeedHz = 5.5,
            controllerImuDeltaKmh = 6.5,
            speedHistory = hist,
            lastHistoryUptimeSec = 0.0
        )
        assertEquals(20.3, ledRes.rawDirectSpeedForDiag!!, 0.01)
        assertEquals(26.8, ledRes.compensatedDirectSpeedForDiag!!, 0.01)
        assertEquals(26.8, ledRes.snapshot.speedKmh, 0.01)
        assertTrue(ledRes.controllerOwnsSpeedAndPower)

        val ctrlParked = ExternalControllerTelemetry(speedKmh = 0.0, powerWatts = 0.0, lastSpeedUpdatedUptimeSec = 101.0)
        val parkedRes = TelemetrySourceArbiter.merge(
            baseGpsSnapshot = TelemetrySnapshot(speedKmh = 0.0, telemetrySource = TelemetrySource.GPS_IMU),
            nowUptimeSec = 101.05,
            preferNinebotBLE = true,
            ninebotConnected = false,
            ninebotTelemetry = VehicleBLETelemetry(),
            ninebotSpeedHz = 0.0,
            controllerEnabled = true,
            useControllerSpeed = true,
            controllerConnected = true,
            controllerTelemetry = ctrlParked,
            controllerSpeedHz = 5.0,
            controllerImuDeltaKmh = 4.2,
            speedHistory = hist,
            lastHistoryUptimeSec = ledRes.updatedLastHistoryUptimeSec
        )
        assertEquals(0.0, parkedRes.snapshot.speedKmh, 0.001)

        // 3. DisplayTelemetryAnimator 22ms tracking
        val anim = DisplayTelemetryAnimator()
        anim.step(TelemetrySnapshot(speedKmh = 0.0, telemetrySource = TelemetrySource.EXTERNAL_CONTROLLER, bleConnected = true), 1.0 / 30.0)
        var fast = 0.0
        repeat(3) {
            fast = anim.step(
                TelemetrySnapshot(speedKmh = 50.0, telemetrySource = TelemetrySource.EXTERNAL_CONTROLLER, bleConnected = true),
                1.0 / 30.0
            ).speedKmh
        }
        assertTrue("22ms externalController tau should reach >48 km/h in 3 frames (got $fast)", fast > 48.0)

        // 4. Ninebot BLE yield mode skips speed/power polling
        val transport = MockBLETransport()
        val vehicle = MockNinebotV2VehicleResponder(VEC_SN, VEC_BLE_KEY_HEX_16).apply {
            setRegisterUInt16LE(0x01, 0x26, 250)
            setRegisterUInt16LE(0x01, 0xB5, 65)
            setRegisterUInt16LE(0x01, 0xB2, 0xD801)
            attach(transport)
        }
        val fastTiming = NinebotBLETelemetryClient.TimingConfig(
            authTimeoutSec = 1.0,
            requestTimeoutSec = 0.1,
            pollIntervalSec = 0.01,
            registerCooldownSec = 5.0,
            maxConsecutiveTimeouts = 4,
            maxConsecutiveMACErrors = 2,
            reconnectBaseDelaySec = 0.1,
            reconnectMaxDelaySec = 0.2
        )
        val nbClient = NinebotBLETelemetryClient(transport, fastTiming)
        nbClient.setExternalControllerYieldMode(true)
        nbClient.connect(NinebotBLECredentials(VEC_SN, VEC_BLE_KEY_HEX_16), NinebotVehicleProfile.DEFAULT_TWO_WHEELER)
        val deadline = System.currentTimeMillis() + 2000L
        while (System.currentTimeMillis() < deadline && !(nbClient.state.isConnected && nbClient.readStats.first >= 1L)) {
            Thread.sleep(15)
        }
        nbClient.syncBarrier()
        assertTrue(nbClient.state.isConnected)
        val readReqs = vehicle.auditedRequests.filter { !it.isHandshake && it.command == 0x01 }
        assertTrue(readReqs.isNotEmpty())
        assertFalse(readReqs.any { it.board == 0x01 && (it.register == 0x26 || it.register == 0xBD) })
        nbClient.shutdown()
    }

    @Test
    fun testExternalControllerYieldModePreservesTPMSWithoutNosStarvationOrTransientDrop() {
        // 1. Regression for Issue #85: Yield mode + active NOS + active gear must NEVER starve TPMS (0x04:0x8A)
        val transport = MockBLETransport()
        val vehicle = MockNinebotV2VehicleResponder(VEC_SN, VEC_BLE_KEY_HEX_16)
        vehicle.setRegisterUInt16LE(0x01, 0xB2, 0)
        vehicle.setRegisterUInt16LE(0x01, 0xB5, 82)
        vehicle.setRegisterUInt16LE(0x01, 0x33, 7420)
        vehicle.setRegisterUInt16LE(0x01, 0x5E, 0x0132) // 50% NOS open
        vehicle.setRegisterUInt16LE(0x01, 0x09, 2)      // Gear D
        vehicle.setRawRegister(0x04, 0x8A, byteArrayOf(1, 0, 130.toByte(), 120, 70, 65, 0, 0, 0, 0)) // F=2.4 R=2.6
        vehicle.attach(transport)

        val fastTiming = NinebotBLETelemetryClient.TimingConfig(
            authTimeoutSec = 1.0,
            requestTimeoutSec = 0.05,
            pollIntervalSec = 0.01,
            backgroundStandbyPollIntervalSec = 0.05,
            externalControllerYieldPollIntervalSec = 0.015,
            tirePressureRefreshIntervalSec = 0.06,
            tirePressureRetryCooldownSec = 0.16,
            registerCooldownSec = 0.40,
            maxRegisterCooldownSec = 2.0,
            maxConsecutiveTimeouts = 4,
            maxConsecutiveMACErrors = 2,
            reconnectBaseDelaySec = 0.1,
            reconnectMaxDelaySec = 0.2
        )
        val client = NinebotBLETelemetryClient(transport, fastTiming)
        client.setExternalControllerYieldMode(true)
        client.setNitroPollingEnabled(true)
        client.setGearPollingMode(NinebotGearPollingMode.STANDARD)
        client.connect(NinebotBLECredentials(VEC_SN, VEC_BLE_KEY_HEX_16), NinebotVehicleProfile.DEFAULT_TWO_WHEELER)

        val d1 = System.currentTimeMillis() + 2500L
        while (System.currentTimeMillis() < d1 && !(client.telemetry.tirePressure.hasSamples &&
                client.telemetry.nosPercent == 50 &&
                client.telemetry.gearRaw == 2 &&
                client.telemetry.batteryPercent == 82)
        ) {
            Thread.sleep(10)
        }
        client.syncBarrier()
        assertTrue(client.telemetry.tirePressure.hasSamples)
        assertEquals(2.4, client.telemetry.tirePressure.frontPressureBar ?: -1.0, 0.001)
        assertEquals(2.6, client.telemetry.tirePressure.rearPressureBar ?: -1.0, 0.001)
        assertEquals(50, client.telemetry.nosPercent)
        assertEquals(2, client.telemetry.gearRaw)
        val readReqs = vehicle.auditedRequests.filter { !it.isHandshake && it.command == 0x01 }
        assertFalse(readReqs.any { it.board == 0x01 && (it.register == 0x26 || it.register == 0xBD) })
        assertFalse(readReqs.any { it.board == 0x01 && (it.register == 0xB9 || it.register == 0xBA) })

        // 2. Single transient TPMS timeout must preserve existing reading and recover on fast retry cooldown
        val failsBefore = client.readStats.second
        vehicle.dropRegister(0x04, 0x8A)
        val dTimeout = System.currentTimeMillis() + 1500L
        while (System.currentTimeMillis() < dTimeout && client.readStats.second <= failsBefore) {
            Thread.sleep(10)
        }
        assertTrue(client.readStats.second > failsBefore)
        assertTrue(client.telemetry.tirePressure.hasSamples)
        assertEquals(2.4, client.telemetry.tirePressure.frontPressureBar ?: -1.0, 0.001)

        vehicle.setRawRegister(0x04, 0x8A, byteArrayOf(1, 0, 135.toByte(), 125, 72, 66, 0, 0, 0, 0)) // F=2.5 R=2.7
        vehicle.restoreRegister(0x04, 0x8A)
        val dRecover = System.currentTimeMillis() + 2000L
        while (System.currentTimeMillis() < dRecover && kotlin.math.abs((client.telemetry.tirePressure.frontPressureBar ?: 0.0) - 2.5) > 0.005) {
            Thread.sleep(10)
        }
        assertEquals(2.5, client.telemetry.tirePressure.frontPressureBar ?: -1.0, 0.001)
        assertEquals(2.7, client.telemetry.tirePressure.rearPressureBar ?: -1.0, 0.001)

        // Single transient all-zero TPMS payload must also preserve existing reading until verified
        val tpReqsBeforeZero = vehicle.auditedRequests.count { !it.isHandshake && it.board == 0x04 && it.register == 0x8A }
        vehicle.setRawRegister(0x04, 0x8A, ByteArray(10))
        val dZero = System.currentTimeMillis() + 1500L
        while (System.currentTimeMillis() < dZero &&
            vehicle.auditedRequests.count { !it.isHandshake && it.board == 0x04 && it.register == 0x8A } <= tpReqsBeforeZero
        ) {
            Thread.sleep(10)
        }
        client.syncBarrier()
        assertEquals(2.5, client.telemetry.tirePressure.frontPressureBar ?: -1.0, 0.001)
        client.shutdown()

        // 3. Cold-boot all-zero TPMS fast retry + standby wake clears stale TPMS cooldown immediately
        val t2 = MockBLETransport()
        val v2 = MockNinebotV2VehicleResponder(VEC_SN, VEC_BLE_KEY_HEX_16)
        v2.setRegisterUInt16LE(0x01, 0xB2, 0)
        v2.setRegisterUInt16LE(0x01, 0xB5, 80)
        v2.setRegisterUInt16LE(0x01, 0x33, 7300)
        v2.setRawRegister(0x04, 0x8A, ByteArray(10))
        v2.attach(t2)

        val longRefreshTiming = NinebotBLETelemetryClient.TimingConfig(
            authTimeoutSec = 1.0,
            requestTimeoutSec = 0.05,
            pollIntervalSec = 0.01,
            backgroundStandbyPollIntervalSec = 0.05,
            externalControllerYieldPollIntervalSec = 0.015,
            tirePressureRefreshIntervalSec = 5.0,
            tirePressureRetryCooldownSec = 0.04,
            registerCooldownSec = 0.2,
            maxRegisterCooldownSec = 2.0,
            maxConsecutiveTimeouts = 4,
            maxConsecutiveMACErrors = 2,
            reconnectBaseDelaySec = 0.1,
            reconnectMaxDelaySec = 0.2
        )
        val c2 = NinebotBLETelemetryClient(t2, longRefreshTiming)
        c2.setExternalControllerYieldMode(true)
        c2.connect(NinebotBLECredentials(VEC_SN, VEC_BLE_KEY_HEX_16), NinebotVehicleProfile.DEFAULT_TWO_WHEELER)

        val dFirstZero = System.currentTimeMillis() + 1500L
        while (System.currentTimeMillis() < dFirstZero &&
            v2.auditedRequests.none { !it.isHandshake && it.board == 0x04 && it.register == 0x8A }
        ) {
            Thread.sleep(10)
        }
        assertTrue(v2.auditedRequests.any { !it.isHandshake && it.board == 0x04 && it.register == 0x8A })

        v2.setRawRegister(0x04, 0x8A, byteArrayOf(1, 0, 125, 115, 68, 63, 0, 0, 0, 0)) // F=2.3 R=2.5
        val dWakeSample = System.currentTimeMillis() + 1500L
        while (System.currentTimeMillis() < dWakeSample && kotlin.math.abs((c2.telemetry.tirePressure.frontPressureBar ?: 0.0) - 2.3) > 0.005) {
            Thread.sleep(10)
        }
        assertEquals(2.3, c2.telemetry.tirePressure.frontPressureBar ?: -1.0, 0.001)

        v2.setRawRegister(0x04, 0x8A, byteArrayOf(1, 0, 120, 110, 66, 61, 0, 0, 0, 0)) // F=2.2 R=2.4
        c2.setBackgroundStandbyMode(true)
        c2.syncBarrier()
        c2.setBackgroundStandbyMode(false)
        val dStandbyWake = System.currentTimeMillis() + 1500L
        while (System.currentTimeMillis() < dStandbyWake && kotlin.math.abs((c2.telemetry.tirePressure.frontPressureBar ?: 0.0) - 2.2) > 0.005) {
            Thread.sleep(10)
        }
        assertEquals(2.2, c2.telemetry.tirePressure.frontPressureBar ?: -1.0, 0.001)
        c2.shutdown()
    }

    @Test
    fun testFactoryTPMSRealVehicleSentinelGuardsAndGen2TripSync() {
        assertNull(TirePressureReading.decode(byteArrayOf(0, 0, 130.toByte(), 120, 70, 65)))
        val emptyTp = TirePressureReading.decode(ByteArray(10))!!
        assertFalse(emptyTp.hasSamples)

        val rawTp = byteArrayOf(1, 0, 130.toByte(), 120, 70, 65, 0, 0, 0, 0)
        val tp = TirePressureReading.decode(rawTp)!!
        assertTrue(tp.hasSamples)
        assertEquals(2.4, tp.frontPressureBar!!, 0.001)
        assertEquals(2.6, tp.rearPressureBar!!, 0.001)
        assertEquals(25.0, tp.frontTemperatureC!!, 0.001)
        assertEquals(30.0, tp.rearTemperatureC!!, 0.001)

        var veh = VehicleBLETelemetry()
        val ffff = byteArrayOf(0xFF.toByte(), 0xFF.toByte())
        assertFalse(veh.applyDecodedPayload(ffff, NinebotTelemetryField.REMAINING_RANGE, uptimeSec = 10.0).first)
        assertFalse(veh.applyDecodedPayload(ffff, NinebotTelemetryField.ESTIMATED_RANGE, uptimeSec = 10.0).first)
        assertFalse(veh.applyDecodedPayload(ffff, NinebotTelemetryField.TRIP_DISTANCE, uptimeSec = 10.0).first)
        assertFalse(veh.applyDecodedPayload(ffff, NinebotTelemetryField.TRIP_DURATION, uptimeSec = 10.0).first)
        assertFalse(veh.applyDecodedPayload(byteArrayOf(0xBB.toByte(), 0x0B), NinebotTelemetryField.SPEED, uptimeSec = 10.0).first)
        assertFalse(veh.applyDecodedPayload(byteArrayOf(0xFF.toByte(), 0x00), NinebotTelemetryField.BATTERY, uptimeSec = 10.0).first)

        val batRes = veh.applyDecodedPayload(byteArrayOf(88), NinebotTelemetryField.BATTERY, uptimeSec = 10.0)
        assertTrue(batRes.first)
        veh = batRes.second
        assertEquals(88, veh.batteryPercent)

        veh = veh.applyDecodedPayload(byteArrayOf(0xFC.toByte(), 0x01), NinebotTelemetryField.REMAINING_RANGE, uptimeSec = 10.0).second
        veh = veh.applyDecodedPayload(byteArrayOf(0xAC.toByte(), 0x01), NinebotTelemetryField.ESTIMATED_RANGE, uptimeSec = 10.0).second
        assertEquals(50.8, veh.preferredRangeKm(NinebotRangeMode.STANDARD)!!, 0.01)
        assertEquals(42.8, veh.preferredRangeKm(NinebotRangeMode.PRECISE)!!, 0.01)

        veh = veh.applyDecodedPayload(byteArrayOf(186.toByte(), 0), NinebotTelemetryField.TRIP_DISTANCE, uptimeSec = 10.0).second
        veh = veh.applyDecodedPayload(byteArrayOf(0x8C.toByte(), 0x05), NinebotTelemetryField.TRIP_DURATION, uptimeSec = 10.0).second
        veh = veh.applyDecodedPayload(rawTp, NinebotTelemetryField.TIRE_PRESSURE, uptimeSec = 10.0).second
        veh = veh.applyDecodedPayload(byteArrayOf(0xFA.toByte(), 0x00), NinebotTelemetryField.SPEED, uptimeSec = 10.0).second

        val hist = ArrayList<Double>()
        val baseGps = TelemetrySnapshot(
            speedKmh = 31.5, tripDistanceKm = 4.2, tripDurationSec = 320.0,
            telemetrySource = TelemetrySource.GPS_IMU
        )
        val merged = TelemetrySourceArbiter.merge(
            baseGpsSnapshot = baseGps,
            nowUptimeSec = 12.0,
            preferNinebotBLE = false,
            ninebotConnected = true,
            ninebotTelemetry = veh,
            ninebotSpeedHz = 4.5,
            ninebotRangeMode = NinebotRangeMode.PRECISE,
            controllerEnabled = false,
            useControllerSpeed = false,
            controllerConnected = false,
            controllerTelemetry = ExternalControllerTelemetry(),
            controllerSpeedHz = 0.0,
            speedHistory = hist,
            lastHistoryUptimeSec = 0.0
        )
        assertEquals(TelemetrySource.GPS_IMU, merged.snapshot.telemetrySource)
        assertEquals(31.5, merged.snapshot.speedKmh, 0.01)
        assertEquals(42.8, merged.snapshot.vehicleRangeKm!!, 0.01)
        assertEquals(18.6, merged.snapshot.displayedTripDistanceKm, 0.01)
        assertEquals(1420.0, merged.snapshot.displayedTripDurationSec, 0.01)
        assertTrue(merged.snapshot.usesVehicleTripDistance)
        assertTrue(merged.snapshot.usesVehicleRunningTime)
        assertEquals(2.4, merged.snapshot.tirePressure.frontPressureBar!!, 0.001)
        assertEquals(2.6, merged.snapshot.tirePressure.rearPressureBar!!, 0.001)

        val expired = TelemetrySourceArbiter.merge(
            baseGpsSnapshot = baseGps,
            nowUptimeSec = 90.0,
            preferNinebotBLE = false,
            ninebotConnected = true,
            ninebotTelemetry = veh,
            ninebotSpeedHz = 0.0,
            ninebotRangeMode = NinebotRangeMode.PRECISE,
            controllerEnabled = false,
            useControllerSpeed = false,
            controllerConnected = false,
            controllerTelemetry = ExternalControllerTelemetry(),
            controllerSpeedHz = 0.0,
            speedHistory = hist,
            lastHistoryUptimeSec = merged.updatedLastHistoryUptimeSec
        )
        assertEquals(4.2, expired.snapshot.displayedTripDistanceKm, 0.01)
        assertEquals(320.0, expired.snapshot.displayedTripDurationSec, 0.01)
        assertFalse(expired.snapshot.tirePressure.hasSamples)
    }

    @Test
    fun testDiagnosticLogDefaultRedactionAndOptOut() {
        val store = DiagnosticLogStore()
        assertTrue(store.isRedactionEnabled)

        store.append("正在连接九号 BLE：SN=N3GTC2345A1234 · 密钥=ab••cd · 协议=V2(0x5B/0x5D)", "BLE")
        store.append("扫描命中目标车辆 N3GTC2345A1234 (RSSI=-62 dBm, AA:BB:CC:DD:EE:FF)，正在建链…", "BLE")
        store.append("高德骑行规划成功：望京SOHO T1 | 总距=3200m | 耗时=620s | 分段=8", "NAV")
        store.append("检测到偏航，自动重新规划至「我家小区东门」", "NAV")
        store.append("已到达终点「我家小区东门」，已自动停止导航", "NAV")
        store.append("暗黑街道底图加载降级（cell=15_26982_12415, code=timeout）", "NAV")
        store.append("小哈锂电广播更新：HBB1000000001SOC046 -> 46% (RSSI=-65 dBm)", "BAT")
        store.append("外设 UUID=550E8400-E29B-41D4-A716-446655440000 | NUS=6E400001-B5A3-F393-E0A9-E50E24DCCA9E | SIG=0000FFE0-0000-1000-8000-00805F9B34FB", "BLE")
        store.append("极核仪表报告 HUName=ZEEHO_AE8_998877 | P2P=DIRECT-AB-Ninebot1234 | api_key=a1b2c3d4e5f6g7h8 | lat=39.904211, lon=116.407394", "SYS")

        val report = store.buildExportText(
            listOf(
                "本机活跃网卡" to "wlan0=192.168.31.108, rmnet0=223.104.55.12",
                "连接模式与目标" to "Wi-Fi Direct -> 192.168.49.1 (UDP 5012/5013)",
                "蓝牙只读遥测" to "已连接 | SN=N3GTC2345A1234 | 读成功=10/失败=0"
            )
        )

        assertTrue(report.contains("隐私脱敏: 已开启"))

        assertFalse(report.contains("N3GTC2345A1234"))
        assertFalse(report.contains("AA:BB:CC:DD:EE:FF"))
        assertFalse(report.contains("望京SOHO"))
        assertFalse(report.contains("我家小区东门"))
        assertFalse(report.contains("15_26982_12415"))
        assertFalse(report.contains("HBB1000000001SOC046"))
        assertFalse(report.contains("550E8400-E29B-41D4-A716-446655440000"))
        assertFalse(report.contains("ZEEHO_AE8_998877"))
        assertFalse(report.contains("a1b2c3d4e5f6g7h8"))
        assertFalse(report.contains("39.904211"))
        assertFalse(report.contains("192.168.31.108"))
        assertFalse(report.contains("223.104.55.12"))

        assertTrue(report.contains("SN=N3G***34"))
        assertTrue(report.contains("AA:BB:**:**:**:FF"))
        assertTrue(report.contains("高德骑行规划成功：<已脱敏目的地> | 总距=3200m"))
        assertTrue(report.contains("cell=15_*_*"))
        assertTrue(report.contains("6E400001-B5A3-F393-E0A9-E50E24DCCA9E"))
        assertTrue(report.contains("0000FFE0-0000-1000-8000-00805F9B34FB"))
        assertTrue(report.contains("192.168.31.*"))
        assertTrue(report.contains("223.*.*.*"))
        assertTrue(report.contains("192.168.49.1"))

        assertEquals(report, DiagnosticLogSanitizer.redact(report))

        val rawReport = store.buildExportText(
            listOf("蓝牙只读遥测" to "SN=N3GTC2345A1234"),
            redacted = false
        )
        assertTrue(rawReport.contains("隐私脱敏: 未开启"))
        assertTrue(rawReport.contains("N3GTC2345A1234"))
        assertTrue(rawReport.contains("AA:BB:CC:DD:EE:FF"))
    }

    @Test
    fun gpsOnlySpeedFollowsFixesWithoutMotionSamples() {
        val fusion = SpeedFusionEngine()
        fusion.fusionEnabled = false

        listOf(54.0, 63.0, 0.0).forEachIndexed { index, kmh ->
            fusion.ingestGPSSpeed(
                gpsSpeedMps = kmh / 3.6,
                speedAccuracyMps = 0.4,
                fixAgeSeconds = 0.0,
                uptime = 100.0 + index
            )
            assertEquals(kmh, fusion.speedKmh, 0.001)
        }
    }

    @Test
    fun gpsOnlySpeedDiscardsPendingCorrectionAfterMotionSamplesStop() {
        val fusion = SpeedFusionEngine()
        fusion.fusionEnabled = false

        fusion.ingestGPSSpeed(gpsSpeedMps = 15.0, speedAccuracyMps = 0.4, fixAgeSeconds = 0.0, uptime = 100.0)
        fusion.ingestHorizontalWorldAccel(axMps2 = 0.0, ayMps2 = 0.0, rotationRateMag = 0.0, uptime = 100.98)
        fusion.ingestGPSSpeed(gpsSpeedMps = 20.0, speedAccuracyMps = 0.4, fixAgeSeconds = 0.0, uptime = 101.0)
        assertEquals(54.0, fusion.speedKmh, 0.001)
        fusion.ingestHorizontalWorldAccel(axMps2 = 0.0, ayMps2 = 0.0, rotationRateMag = 0.0, uptime = 101.02)
        assertTrue(fusion.speedKmh > 54.0)
        assertTrue(fusion.speedKmh < 72.0)

        fusion.ingestGPSSpeed(gpsSpeedMps = 10.0, speedAccuracyMps = 0.4, fixAgeSeconds = 0.0, uptime = 102.0)
        assertEquals(36.0, fusion.speedKmh, 0.001)
        fusion.ingestHorizontalWorldAccel(axMps2 = 0.0, ayMps2 = 0.0, rotationRateMag = 0.0, uptime = 102.02)
        assertEquals(36.0, fusion.speedKmh, 0.001)
    }

    @Test
    fun testFactoryNosRegisterDecodingAndFreshness() {
        assertEquals(NinebotRegisterSpec(0x01, 0x5E), NinebotVehicleProfile.DEFAULT_TWO_WHEELER.nosReg)
        assertEquals(NinebotRegisterSpec(0x01, 0x5E), NinebotVehicleProfile.SCOOTER_GT3.nosReg)

        var tel = VehicleBLETelemetry()
        val (ok1, t1) = tel.applyDecodedPayload(byteArrayOf(85, 1), NinebotTelemetryField.NOS, uptimeSec = 100.0)
        assertTrue(ok1)
        tel = t1
        assertEquals(85, tel.nosPercent)
        assertEquals(true, tel.nosOpen)

        assertEquals(85, tel.freshReadings(105.5).nosPercent)
        assertNull(tel.freshReadings(106.5).nosPercent)

        val (okZero, tZero) = tel.applyDecodedPayload(byteArrayOf(0, 0), NinebotTelemetryField.NOS, uptimeSec = 108.0)
        assertTrue(okZero)
        assertEquals(0, tZero.nosPercent)
        assertEquals(false, tZero.nosOpen)

        assertFalse(tel.applyDecodedPayload(byteArrayOf(0xFF.toByte(), 0xFF.toByte()), NinebotTelemetryField.NOS).first)
        assertFalse(tel.applyDecodedPayload(byteArrayOf(105, 1), NinebotTelemetryField.NOS).first)
        assertFalse(tel.applyDecodedPayload(byteArrayOf(80, 2), NinebotTelemetryField.NOS).first)
    }

    @Test
    fun testFactoryAndAlgorithmicNitroBoostEngineParity() {
        val defaultCfg = NitroBoostConfig.DEFAULT
        assertFalse(defaultCfg.enabled)
        assertEquals(NitroTriggerMode.AUTO, defaultCfg.mode)
        assertEquals(NitroSensitivity.STANDARD, defaultCfg.sensitivity)
        assertTrue(defaultCfg.algorithmCooldownEnabled)
        assertEquals(NitroColorPreset.PURPLE, defaultCfg.colorPreset)
        assertEquals(8, NitroColorPreset.entries.size)
        assertEquals(NitroColorPreset.PURPLE, NitroColorPreset.fromRaw(null))
        assertEquals(NitroColorPreset.PRISM, NitroColorPreset.fromRaw("PRISM"))

        val enabledCfg = NitroBoostConfig(enabled = true, colorPreset = NitroColorPreset.CYAN)

        // 0. Default disabled config stays inactive
        val fEngine = NitroBoostEngine()
        val offRead = fEngine.step(
            config = defaultCfg, dt = 1.0 / 30.0, speedKmh = 48.0, vehiclePowerWatts = 2900.0,
            longitudinalG = 0.40, batteryNominalVoltage = 72, batteryVoltageVolts = 75.5,
            bleConnected = true, factoryNosPercent = 90, factoryNosOpen = true,
            factoryNosUpdatedUptime = 9.5, isSimulated = false
        )
        assertFalse(offRead.isEnabled)
        assertFalse(offRead.isActive)

        // 1. Factory 0.2/0.8 EMA per BLE packet + regen cutoff
        val seed = fEngine.step(
            config = enabledCfg, dt = 1.0 / 30.0, speedKmh = 38.0, vehiclePowerWatts = 1900.0,
            longitudinalG = 0.22, batteryNominalVoltage = 72, batteryVoltageVolts = 76.4,
            bleConnected = true, factoryNosPercent = 100, factoryNosOpen = true,
            factoryNosUpdatedUptime = 10.0, isSimulated = false
        )
        assertTrue(seed.isFactorySource)
        assertTrue(seed.hasTank)
        assertFalse(seed.isActive)

        val fire = fEngine.step(
            config = enabledCfg, dt = 1.0 / 30.0, speedKmh = 42.0, vehiclePowerWatts = 2450.0,
            longitudinalG = 0.30, batteryNominalVoltage = 72, batteryVoltageVolts = 75.8,
            bleConnected = true, factoryNosPercent = 94, factoryNosOpen = true,
            factoryNosUpdatedUptime = 10.42, isSimulated = false
        )
        assertTrue(fire.isActive)
        assertTrue(fire.isFactorySource)
        assertEquals("cyan", fire.colorId)

        repeat(10) {
            val mid = fEngine.step(
                config = enabledCfg, dt = 1.0 / 30.0, speedKmh = 44.0, vehiclePowerWatts = 2500.0,
                longitudinalG = 0.28, batteryNominalVoltage = 72, batteryVoltageVolts = 75.6,
                bleConnected = true, factoryNosPercent = 94, factoryNosOpen = true,
                factoryNosUpdatedUptime = 10.42, isSimulated = false
            )
            assertTrue(mid.isActive)
        }

        val brakeCut = fEngine.step(
            config = enabledCfg, dt = 1.0 / 30.0, speedKmh = 40.0, vehiclePowerWatts = -180.0,
            longitudinalG = -0.25, batteryNominalVoltage = 72, batteryVoltageVolts = 76.5,
            bleConnected = true, factoryNosPercent = 94, factoryNosOpen = true,
            factoryNosUpdatedUptime = 10.42, isSimulated = false
        )
        assertFalse(brakeCut.isActive)

        // 2. Auto fallback on non-NOS [0,0] 48V commuter e-bike + urban throttle weaving & cooldown
        val e48 = NitroBoostEngine()
        var r48 = NitroReading()
        for (i in 0 until 22) {
            r48 = e48.step(
                config = enabledCfg, dt = 0.05, speedKmh = 14.0 + i * 0.9,
                vehiclePowerWatts = 680.0, longitudinalG = 0.18,
                batteryNominalVoltage = 48, batteryVoltageVolts = 51.0,
                bleConnected = true, factoryNosPercent = 0, factoryNosOpen = false,
                factoryNosUpdatedUptime = 20.0 + i * 0.05, isSimulated = false
            )
        }
        assertTrue(r48.isActive)
        assertFalse(r48.isFactorySource)

        // Cooldown depletion (~12.8s drain = 2s strobe + 0.72s warp + ~10.1s pure Nitro), 3s idle pause & regen + 10s cooldown unlock past 60%
        val eCool = NitroBoostEngine()
        val coolCfg = NitroBoostConfig(enabled = true, mode = NitroTriggerMode.ALGORITHM_ONLY, sensitivity = NitroSensitivity.STANDARD, algorithmCooldownEnabled = true)
        var coolState = NitroReading()
        var activeSteps = 0
        var hadIgnited = false
        for (i in 0 until 320) {
            val toppedOut = i * 0.05 >= 3.2
            coolState = eCool.step(
                config = coolCfg, dt = 0.05, speedKmh = kotlin.math.min(48.0, 20.0 + i * 0.45),
                vehiclePowerWatts = if (toppedOut) 260.0 else 2800.0, longitudinalG = if (toppedOut) 0.0 else 0.34,
                batteryNominalVoltage = 72, batteryVoltageVolts = 75.0,
                bleConnected = false, factoryNosPercent = null, factoryNosOpen = null,
                factoryNosUpdatedUptime = null, isSimulated = false
            )
            if (coolState.isActive) {
                hadIgnited = true
                activeSteps += 1
            } else if (hadIgnited) {
                break
            }
        }
        val pureNitroSec = activeSteps * 0.05 - 2.72
        assertTrue(pureNitroSec in 9.9..10.4)
        assertFalse(coolState.isActive)
        assertFalse(coolState.isOpen)
        assertEquals(0.0, coolState.levelPercent, 0.01)
        // Inside 3s idle pause (2.9s): stays locked at 0%
        repeat(58) {
            coolState = eCool.step(
                config = coolCfg, dt = 0.05, speedKmh = 42.0, vehiclePowerWatts = -450.0,
                longitudinalG = -0.22, batteryNominalVoltage = 72, batteryVoltageVolts = 77.5,
                bleConnected = false, factoryNosPercent = null, factoryNosOpen = null,
                factoryNosUpdatedUptime = null, isSimulated = false
            )
        }
        assertFalse(coolState.isOpen)
        assertEquals(0.0, coolState.levelPercent, 0.01)
        // +0.5s crosses 3.0s idle pause -> starts recharging immediately
        repeat(10) {
            coolState = eCool.step(
                config = coolCfg, dt = 0.05, speedKmh = 40.0, vehiclePowerWatts = -450.0,
                longitudinalG = -0.22, batteryNominalVoltage = 72, batteryVoltageVolts = 77.5,
                bleConnected = false, factoryNosPercent = null, factoryNosOpen = null,
                factoryNosUpdatedUptime = null, isSimulated = false
            )
        }
        assertTrue(coolState.levelPercent > 1.5)
        // Additional 7.5s regen clears 10s cooldown and >=60% unlock threshold
        repeat(150) {
            coolState = eCool.step(
                config = coolCfg, dt = 0.05, speedKmh = 38.0, vehiclePowerWatts = -450.0,
                longitudinalG = -0.22, batteryNominalVoltage = 72, batteryVoltageVolts = 77.5,
                bleConnected = false, factoryNosPercent = null, factoryNosOpen = null,
                factoryNosUpdatedUptime = null, isSimulated = false
            )
        }
        assertTrue(coolState.isOpen)
        assertTrue(coolState.levelPercent >= NitroBoostEngine.UNLOCK_THRESHOLD_PERCENT)

        // Urban frequent-throttle blips ignored, 1.0s pump-throttle weaving sustained, instant regen brake cut, and 12s cooldown
        val eRide = NitroBoostEngine()
        val dt15 = 1.0 / 15.0
        var rideRead = NitroReading()
        var rideSpeed = 20.0
        repeat(3) {
            repeat(6) { // 0.4s urban blip
                rideSpeed += 0.7
                rideRead = eRide.step(
                    config = coolCfg, dt = dt15, speedKmh = rideSpeed, vehiclePowerWatts = 3600.0,
                    longitudinalG = 0.28, batteryNominalVoltage = 72, batteryVoltageVolts = 75.2,
                    bleConnected = true, factoryNosPercent = 0, factoryNosOpen = false,
                    factoryNosUpdatedUptime = 1.0, isSimulated = false
                )
                assertFalse(rideRead.isActive)
            }
            repeat(9) { // 0.6s coast
                rideRead = eRide.step(
                    config = coolCfg, dt = dt15, speedKmh = rideSpeed, vehiclePowerWatts = 250.0,
                    longitudinalG = 0.0, batteryNominalVoltage = 72, batteryVoltageVolts = 76.0,
                    bleConnected = true, factoryNosPercent = 0, factoryNosOpen = false,
                    factoryNosUpdatedUptime = 1.5, isSimulated = false
                )
                assertFalse(rideRead.isActive)
            }
        }
        // Committed ~1.1s pull ignites
        repeat(17) {
            rideSpeed += 0.9
            rideRead = eRide.step(
                config = coolCfg, dt = dt15, speedKmh = rideSpeed, vehiclePowerWatts = 3650.0,
                longitudinalG = 0.30, batteryNominalVoltage = 72, batteryVoltageVolts = 74.8,
                bleConnected = true, factoryNosPercent = 0, factoryNosOpen = false,
                factoryNosUpdatedUptime = 2.0, isSimulated = false
            )
        }
        assertTrue(rideRead.isActive)
        // 1.0s pump-throttle roll-off (< 1.6s grace, no braking) then re-apply keeps Nitro active!
        repeat(15) {
            rideRead = eRide.step(
                config = coolCfg, dt = dt15, speedKmh = rideSpeed, vehiclePowerWatts = 0.0,
                longitudinalG = -0.03, batteryNominalVoltage = 72, batteryVoltageVolts = 76.0,
                bleConnected = true, factoryNosPercent = 0, factoryNosOpen = false,
                factoryNosUpdatedUptime = 3.0, isSimulated = false
            )
            assertTrue(rideRead.isActive)
        }
        repeat(15) {
            rideSpeed += 0.5
            rideRead = eRide.step(
                config = coolCfg, dt = dt15, speedKmh = rideSpeed, vehiclePowerWatts = 2200.0,
                longitudinalG = 0.16, batteryNominalVoltage = 72, batteryVoltageVolts = 75.4,
                bleConnected = true, factoryNosPercent = 0, factoryNosOpen = false,
                factoryNosUpdatedUptime = 4.0, isSimulated = false
            )
            assertTrue(rideRead.isActive)
        }
        // Real regen brake cuts immediately on the next frame
        rideRead = eRide.step(
            config = coolCfg, dt = dt15, speedKmh = rideSpeed - 0.5, vehiclePowerWatts = -280.0,
            longitudinalG = -0.22, batteryNominalVoltage = 72, batteryVoltageVolts = 76.8,
            bleConnected = true, factoryNosPercent = 0, factoryNosOpen = false,
            factoryNosUpdatedUptime = 5.0, isSimulated = false
        )
        assertFalse(rideRead.isActive)
        assertFalse(rideRead.isOpen)
        val exitLevel = rideRead.levelPercent
        // Inside 3s idle pause (2.8s): no immediate recharge
        repeat(42) {
            rideRead = eRide.step(
                config = coolCfg, dt = dt15, speedKmh = 36.0, vehiclePowerWatts = 400.0,
                longitudinalG = 0.0, batteryNominalVoltage = 72, batteryVoltageVolts = 76.2,
                bleConnected = true, factoryNosPercent = 0, factoryNosOpen = false,
                factoryNosUpdatedUptime = 6.0, isSimulated = false
            )
        }
        assertEquals(exitLevel, rideRead.levelPercent, 0.05)
        // +0.8s crosses 3s idle pause -> starts recharging
        repeat(12) {
            rideRead = eRide.step(
                config = coolCfg, dt = dt15, speedKmh = 36.0, vehiclePowerWatts = 400.0,
                longitudinalG = 0.0, batteryNominalVoltage = 72, batteryVoltageVolts = 76.2,
                bleConnected = true, factoryNosPercent = 0, factoryNosOpen = false,
                factoryNosUpdatedUptime = 6.5, isSimulated = false
            )
        }
        assertTrue(rideRead.levelPercent > exitLevel + 1.0)
        // Inside 10s cooldown: hard pull does not re-ignite
        var earlyPunch = 36.0
        repeat(20) {
            earlyPunch += 0.9
            rideRead = eRide.step(
                config = coolCfg, dt = dt15, speedKmh = earlyPunch, vehiclePowerWatts = 3650.0,
                longitudinalG = 0.32, batteryNominalVoltage = 72, batteryVoltageVolts = 74.8,
                bleConnected = true, factoryNosPercent = 0, factoryNosOpen = false,
                factoryNosUpdatedUptime = 7.0, isSimulated = false
            )
            assertFalse(rideRead.isActive)
        }

        // Unlimited zero-cooldown mode
        val eUnlimited = NitroBoostEngine()
        val noCoolCfg = coolCfg.copy(algorithmCooldownEnabled = false)
        var unlimState = NitroReading()
        for (i in 0 until 200) {
            unlimState = eUnlimited.step(
                config = noCoolCfg, dt = 0.05, speedKmh = 22.0 + kotlin.math.min(60.0, i * 0.5),
                vehiclePowerWatts = 2800.0, longitudinalG = 0.34,
                batteryNominalVoltage = 72, batteryVoltageVolts = 75.0,
                bleConnected = false, factoryNosPercent = null, factoryNosOpen = null,
                factoryNosUpdatedUptime = null, isSimulated = false
            )
        }
        assertTrue(unlimState.isActive)
        assertTrue(unlimState.isOpen)
        assertEquals(100.0, unlimState.levelPercent, 0.01)

        // FrameGate keeps full FPS during Nitro & 0.65s fade-out tail
        val gate = DashboardFrameGate(idleKeepaliveInterval = 0.5)
        val nitroSnap = TelemetrySnapshot(
            speedKmh = 0.0, longitudinalG = 0.0, vehiclePowerWatts = 0.0, isSimulated = false,
            nitro = NitroReading(isEnabled = true, hasTank = true, isOpen = true, isActive = true, levelPercent = 80.0, intensity = 1.0, isFactorySource = true)
        )
        assertTrue(gate.shouldSend(nitroSnap, DashboardTheme.CYBER_SPORT, 50.0))
        assertTrue(gate.shouldSend(nitroSnap, DashboardTheme.CYBER_SPORT, 50.04))
        val fadingSnap = nitroSnap.copy(nitro = nitroSnap.nitro.copy(isActive = false))
        assertTrue(gate.shouldSend(fadingSnap, DashboardTheme.CYBER_SPORT, 50.35))
        assertTrue(gate.shouldSend(fadingSnap, DashboardTheme.CYBER_SPORT, 50.80))
        assertFalse(gate.shouldSend(fadingSnap, DashboardTheme.CYBER_SPORT, 51.05))
    }

    @Test
    fun testNitroStrobeDelayConfigAndRealtimeSensitivityParity() {
        assertEquals(2.0, NitroBoostConfig.DEFAULT.strobeDelaySec, 1e-6)
        assertEquals(0.0, NitroBoostConfig.MIN_STROBE_DELAY_SEC, 1e-6)
        assertEquals(3.0, NitroBoostConfig.MAX_STROBE_DELAY_SEC, 1e-6)
        assertEquals(4, NitroSensitivity.entries.size)
        assertEquals(NitroSensitivity.REALTIME, NitroSensitivity.fromRaw("realtime"))
        assertEquals(NitroSensitivity.REALTIME, NitroSensitivity.fromRaw("REALTIME"))

        val clampEngine = NitroBoostEngine()
        val lowOut = clampEngine.step(
            config = NitroBoostConfig(enabled = true, strobeDelaySec = -1.5),
            dt = 0.05, speedKmh = 0.0, vehiclePowerWatts = 0.0, longitudinalG = 0.0,
            batteryNominalVoltage = 72, batteryVoltageVolts = 76.0, bleConnected = false,
            factoryNosPercent = null, factoryNosOpen = null, factoryNosUpdatedUptime = null, isSimulated = false
        )
        assertEquals(0.0, lowOut.strobeDelaySec, 1e-6)
        val highOut = clampEngine.step(
            config = NitroBoostConfig(enabled = true, strobeDelaySec = 8.0),
            dt = 0.05, speedKmh = 0.0, vehiclePowerWatts = 0.0, longitudinalG = 0.0,
            batteryNominalVoltage = 72, batteryVoltageVolts = 76.0, bleConnected = false,
            factoryNosPercent = null, factoryNosOpen = null, factoryNosUpdatedUptime = null, isSimulated = false
        )
        assertEquals(3.0, highOut.strobeDelaySec, 1e-6)

        val rtBle = NitroBoostEngine()
        val rtCfg = NitroBoostConfig(
            enabled = true,
            mode = NitroTriggerMode.ALGORITHM_ONLY,
            sensitivity = NitroSensitivity.REALTIME,
            algorithmCooldownEnabled = false,
            strobeDelaySec = 0.0
        )
        val idleRead = rtBle.step(
            config = rtCfg, dt = 0.05, speedKmh = 1.5, vehiclePowerWatts = 180.0, longitudinalG = 0.08,
            batteryNominalVoltage = 72, batteryVoltageVolts = 76.0, bleConnected = true,
            factoryNosPercent = null, factoryNosOpen = null, factoryNosUpdatedUptime = null, isSimulated = false
        )
        assertFalse(idleRead.isActive)

        rtBle.reset()
        var rtRead = NitroReading()
        for (i in 0 until 8) {
            rtRead = rtBle.step(
                config = rtCfg, dt = 0.05, speedKmh = 6.0 + i * 0.4,
                vehiclePowerWatts = 340.0 + i * 20.0, longitudinalG = 0.07,
                batteryNominalVoltage = 72, batteryVoltageVolts = 75.8, bleConnected = true,
                factoryNosPercent = null, factoryNosOpen = null, factoryNosUpdatedUptime = null, isSimulated = false
            )
        }
        assertTrue(rtRead.isActive)
        assertEquals(0.0, rtRead.strobeDelaySec, 1e-6)

        // Steady cruise exits promptly within ~1.2s
        for (i in 0 until 24) {
            rtRead = rtBle.step(
                config = rtCfg, dt = 0.05, speedKmh = 8.8,
                vehiclePowerWatts = 220.0, longitudinalG = 0.0,
                batteryNominalVoltage = 72, batteryVoltageVolts = 75.8, bleConnected = true,
                factoryNosPercent = null, factoryNosOpen = null, factoryNosUpdatedUptime = null, isSimulated = false
            )
        }
        assertFalse(rtRead.isActive)

        // Renewed gentle acceleration re-ignites immediately with zero refractory wait
        for (i in 1..4) {
            rtRead = rtBle.step(
                config = rtCfg, dt = 0.05, speedKmh = 8.8 + i * 0.5,
                vehiclePowerWatts = 420.0 + i * 35.0, longitudinalG = 0.09,
                batteryNominalVoltage = 72, batteryVoltageVolts = 75.5, bleConnected = true,
                factoryNosPercent = null, factoryNosOpen = null, factoryNosUpdatedUptime = null, isSimulated = false
            )
        }
        assertTrue(rtRead.isActive)

        // Regen braking cuts off immediately
        val brakeRead = rtBle.step(
            config = rtCfg, dt = 0.05, speedKmh = 11.0,
            vehiclePowerWatts = -120.0, longitudinalG = -0.18,
            batteryNominalVoltage = 72, batteryVoltageVolts = 76.2, bleConnected = true,
            factoryNosPercent = null, factoryNosOpen = null, factoryNosUpdatedUptime = null, isSimulated = false
        )
        assertFalse(brakeRead.isActive)

        // Pure GPS+IMU fallback triggers on gentle acceleration
        val rtGps = NitroBoostEngine()
        var gpsRead = NitroReading()
        for (i in 0 until 10) {
            gpsRead = rtGps.step(
                config = rtCfg, dt = 0.05, speedKmh = 8.0 + i * 0.35,
                vehiclePowerWatts = null, longitudinalG = 0.09,
                batteryNominalVoltage = null, batteryVoltageVolts = null, bleConnected = false,
                factoryNosPercent = null, factoryNosOpen = null, factoryNosUpdatedUptime = null, isSimulated = false
            )
        }
        assertTrue(gpsRead.isActive)
    }

    @Test
    fun testLingBoControllerProtocolBondingAdaptivePollAndReverseSpeed() {
        assertTrue(LingBoChecksum.isValidFrame(LingBoBLEConstants.READ_PARAM_SLOT_PACKET))
        assertTrue(LingBoChecksum.isValidFrame(LingBoBLEConstants.READ_MOTOR_COEFF_PACKET))
        assertTrue(LingBoChecksum.isValidFrame(LingBoBLEConstants.READ_REALTIME_PACKET))

        val driver = LingBoControllerDriver()
        val noPwdProfile = driver.bleProfile(ExternalControllerConfig(enabled = true, kind = ExternalControllerKind.LINGBO, lingboBondPassword = ""))
        assertNull(noPwdProfile.preSubscribeAuxiliaryPayload)
        assertTrue(noPwdProfile.auxiliaryWriteServiceUUIDs.isEmpty())

        val pwdCfg = ExternalControllerConfig(
            enabled = true,
            kind = ExternalControllerKind.LINGBO,
            deviceNameHint = "LingBo_72182",
            wheelCircumferenceMeters = 1.42,
            gearRatio = 1.0,
            speedCalibrationFactor = 1.0,
            lingboBondPassword = "123456"
        )
        val bondProfile = driver.bleProfile(pwdCfg)
        assertEquals(listOf(LingBoBLEConstants.AT_BOND_SERVICE_UUID), bondProfile.auxiliaryWriteServiceUUIDs)
        assertArrayEquals("AT+BOND=123456\r\n".toByteArray(Charsets.US_ASCII), bondProfile.preSubscribeAuxiliaryPayload)

        val coeffFrame = MockLingBoFrameBuilder.motorCoeffReply(iBase = 640)
        val errFrame = MockLingBoFrameBuilder.buildReplyFrame(0x22, ByteArray(18), errorFlag = true)
        val longRealtime = MockLingBoFrameBuilder.realtimeReply(
            rpm = 500,
            phaseCurrentSq = 10_000L,
            voltageVolts = 73.25,
            busCurrentAmps = 42.5,
            mosTempC = 46,
            motorTempC = 68,
            faultBits = 0x0001_0004L,
            gear = 3,
            longFrame = true
        )
        val mixed = byteArrayOf(0x11, 0xAA.toByte(), 0x00, 0xFF.toByte()) + errFrame + coeffFrame + longRealtime

        val r1 = driver.ingestNotification(mixed.copyOfRange(0, 15), ExternalControllerTelemetry(), pwdCfg, 1000L, 10.0)
        val r2 = driver.ingestNotification(mixed.copyOfRange(15, mixed.size), r1.telemetry, pwdCfg, 1100L, 10.1)
        assertEquals(2, r1.validFrames + r2.validFrames)
        assertTrue(r2.speedUpdated)
        val tel = r2.telemetry
        assertEquals(500.0, tel.motorRpm!!, 0.01)
        assertEquals(42.60, tel.speedKmh!!, 0.02)
        assertEquals(73.25, tel.packVoltageVolts!!, 0.02)
        assertEquals(42.5, tel.lineCurrentAmps!!, 0.05)
        assertEquals(73.25 * 42.5, tel.powerWatts!!, 2.0)
        assertEquals(62.5, tel.phaseACurrentAmps!!, 0.1)
        assertEquals(46, tel.controllerTempC)
        assertEquals(68, tel.motorTempC)
        assertEquals(3, tel.gear)
        assertEquals(0x8004, tel.faultFlags)

        // Short frame + reverse negative RPM displays positive speed magnitude
        val shortReverse = MockLingBoFrameBuilder.realtimeReply(
            rpm = -120,
            phaseCurrentSq = 2_500L,
            voltageVolts = 74.0,
            busCurrentAmps = -10.0,
            mosTempC = -5,
            motorTempC = 30,
            faultBits = 0L,
            gear = null,
            longFrame = false
        )
        val revRes = driver.ingestNotification(shortReverse, tel, pwdCfg, 2000L, 11.0)
        assertEquals(1, revRes.validFrames)
        assertEquals(120.0, revRes.telemetry.motorRpm!!, 0.01)
        assertEquals(120.0 * 1.42 * 60.0 / 1000.0, revRes.telemetry.speedKmh!!, 0.02)
        assertEquals(-740.0, revRes.telemetry.powerWatts!!, 1.0)
        assertEquals(-5, revRes.telemetry.controllerTempC)

        // Adaptive poll cadence: 100 ms moving vs 300 ms idle
        val idlePlanEarly = driver.nextReadOnlyFrames(11.15, 10.0, 11.0, 11.0, ExternalControllerTelemetry(), pwdCfg)
        assertTrue(idlePlanEarly.frames.isEmpty())
        val idlePlanDue = driver.nextReadOnlyFrames(11.30, 10.0, 11.0, 11.0, ExternalControllerTelemetry(), pwdCfg)
        assertArrayEquals(LingBoBLEConstants.READ_REALTIME_PACKET, idlePlanDue.frames.first().data)
        val movingPlanDue = driver.nextReadOnlyFrames(11.10, 10.0, 11.0, 11.0, revRes.telemetry, pwdCfg)
        assertArrayEquals(LingBoBLEConstants.READ_REALTIME_PACKET, movingPlanDue.frames.first().data)

        // End-to-end client initial burst + write-mode auto-flip
        val transport = MockControllerBLETransport()
        val mockClock = AtomicReference(50.0)
        val client = ExternalControllerBLEClient(
            transport = transport,
            timing = ExternalControllerBLEClient.TimingConfig(
                staleFrameTimeoutSec = 5.0,
                watchdogTickSec = 0.05,
                reconnectBaseDelaySec = 0.1,
                reconnectMaxDelaySec = 0.2,
                writeModeFlipTimeoutSec = 0.2
            ),
            clockSec = { mockClock.get() }
        )
        client.connect(pwdCfg)
        client.syncBarrier()
        client.syncBarrier()
        assertArrayEquals("AT+BOND=123456\r\n".toByteArray(Charsets.US_ASCII), transport.lastConnectedProfile?.preSubscribeAuxiliaryPayload)
        assertArrayEquals(LingBoBLEConstants.READ_PARAM_SLOT_PACKET, transport.writtenFrames.first())
        assertEquals(false, transport.writtenPreferWithResponseModes.first())

        mockClock.set(50.35)
        val deadline = System.currentTimeMillis() + 1000L
        while (System.currentTimeMillis() < deadline && !transport.writtenPreferWithResponseModes.contains(true)) {
            Thread.sleep(20L)
        }
        assertTrue(transport.writtenPreferWithResponseModes.contains(true))
        client.shutdown()
    }

    @Test
    fun testAPTAllVariantsLegacyAusiA8CSVAndRegressionChecks() {
        // 1. APT Legacy (FD4855 / FD4860)
        val legacyCfg = ExternalControllerConfig(
            enabled = true,
            kind = ExternalControllerKind.APT_LEGACY,
            deviceNameHint = "APTNeoPolo",
            wheelCircumferenceMeters = 1.42,
            gearRatio = 1.0,
            speedCalibrationFactor = 1.0
        )
        val legacyDriver = APTControllerDriver(ExternalControllerKind.APT_LEGACY)
        assertArrayEquals(APTBLEConstants.CMD_REALTIME_V5, legacyDriver.initialReadOnlyFrames(legacyCfg).first().data)
        val switchPlan = legacyDriver.nextReadOnlyFrames(11.9, 10.0, null, 11.8, ExternalControllerTelemetry(), legacyCfg)
        assertArrayEquals(APTBLEConstants.CMD_REALTIME_V6, switchPlan.frames.first().data)

        val sampleLegacy = MockAPTFrameBuilder.buildLegacyRealtimeFrame(
            head = 0xDF,
            voltageVolts = 72.45,
            busCurrentAmps = -18.5,
            rpm = -400,
            mosTempC = 42,
            motorTempC = 64,
            brakeInControl = true,
            nowError = 0x0010,
            iqAct = -120,
            gear = 3
        )
        val warmChunk = byteArrayOf(0x01, 0x02, 0xDF.toByte(), 0xFF.toByte(), 0xFF.toByte()) +
            sampleLegacy + sampleLegacy + sampleLegacy
        val warmRes = legacyDriver.ingestNotification(warmChunk, ExternalControllerTelemetry(), legacyCfg, 1000L, 12.0)
        assertEquals(3, warmRes.validFrames)
        assertFalse(warmRes.telemetryUpdated)
        assertNull(warmRes.telemetry.speedKmh)

        val liveRes = legacyDriver.ingestNotification(sampleLegacy, warmRes.telemetry, legacyCfg, 1100L, 12.1)
        assertEquals(1, liveRes.validFrames)
        assertTrue(liveRes.speedUpdated)
        val lt = liveRes.telemetry
        assertEquals(72.45, lt.packVoltageVolts!!, 0.02)
        assertEquals(-18.5, lt.lineCurrentAmps!!, 0.05)
        assertEquals(72.45 * -18.5, lt.powerWatts!!, 2.0)
        assertEquals(400.0, lt.motorRpm!!, 0.01)
        assertEquals(400.0 * 1.42 * 60.0 / 1000.0, lt.speedKmh!!, 0.02)
        assertEquals(42, lt.controllerTempC)
        assertEquals(64, lt.motorTempC)
        assertEquals(true, lt.brakeActive)
        assertEquals(0x0010, lt.faultFlags)
        assertEquals(120.0, lt.phaseACurrentAmps!!, 0.1)
        assertEquals(3, lt.gear)

        // 2. APT AUSI (FD4856)
        val ausiCfg = ExternalControllerConfig(enabled = true, kind = ExternalControllerKind.APT_AUSI, deviceNameHint = "APT_AUSI_01")
        val ausiDriver = APTControllerDriver(ExternalControllerKind.APT_AUSI)
        assertArrayEquals(APTBLEConstants.CMD_REALTIME_AUSI, ausiDriver.initialReadOnlyFrames(ausiCfg).first().data)
        val ausiFallback = ausiDriver.nextReadOnlyFrames(21.9, 20.0, null, 21.8, ExternalControllerTelemetry(), ausiCfg)
        assertArrayEquals(APTBLEConstants.CMD_REALTIME_V5, ausiFallback.frames.first().data)

        // 3. APT New (A8 CSV) + apt.mjs bug regressions
        assertEquals("A8,02,01,22,0A,2A,59,A6", APTBLEConstants.A8_INIT_FRAME_STRING)
        val a8Cfg = ExternalControllerConfig(
            enabled = true,
            kind = ExternalControllerKind.APT_A8,
            deviceNameHint = "APT_A8_01",
            wheelCircumferenceMeters = 1.42,
            gearRatio = 1.0,
            speedCalibrationFactor = 1.0
        )
        val a8Driver = APTControllerDriver(ExternalControllerKind.APT_A8)
        assertArrayEquals(APTBLEConstants.A8_INIT_PACKET, a8Driver.initialReadOnlyFrames(a8Cfg).first().data)

        val a8Frame1 = MockAPTFrameBuilder.buildA8RealtimeFrame(
            prefixBytes = byteArrayOf(0x01, 0x02, 0x24, 0x01, 0x00, 0x00),
            littleEndian = false,
            voltageVolts = 76.8,
            busCurrentAmps = 52.0,
            rpm = 600,
            mosTempC = 48,
            motorTempC = 72,
            phasePeakAmps = 0.0,
            throttleVolts = 2.15,
            gear = 3,
            statusBits = (1 shl 4),
            faultBits = (1 shl 2),
            portBits = 0,
            iqRefRaw = 900,
            iqActRaw = -855,
            idRefRaw = -120,
            idActRaw = -115,
            appendNewline = false
        )
        val a8Frame2 = MockAPTFrameBuilder.buildA8RealtimeFrame(
            prefixBytes = byteArrayOf(0x24, 0x01),
            littleEndian = true,
            voltageVolts = 75.5,
            busCurrentAmps = -12.0,
            rpm = -250,
            mosTempC = 49,
            motorTempC = 73,
            phasePeakAmps = 112.5,
            throttleVolts = 0.85,
            gear = 1,
            statusBits = 0,
            faultBits = 0,
            portBits = (1 shl 5),
            appendNewline = true
        )

        val parsed1 = APTA8Codec.parseFrame(String(a8Frame1, Charsets.UTF_8))!!
        val sample1 = APTA8Codec.parseRealtimePayload(parsed1.payload)!!
        assertEquals(6, sample1.offset)
        assertFalse(sample1.isLittleEndian)
        assertEquals(76.8, sample1.voltageVolts, 0.05)
        assertEquals(-855, sample1.iqActRaw)
        assertEquals(-120, sample1.idRefRaw)
        assertEquals(-115, sample1.idActRaw)
        assertEquals(85.5, sample1.phaseCurrentAmps, 0.05)

        // Short < 12B payload safely returns null
        assertNull(APTA8Codec.parseRealtimePayload(byteArrayOf(0x24, 0x01, 0x02, 0xBC.toByte(), 0x00, 0x64, 0x01, 0x90.toByte())))

        // Literal 0xA8 data byte inside CSV payload (42.4V -> 0x01A8 -> ",01,A8,") must NOT false-split
        val a8WithLiteralA8Byte = MockAPTFrameBuilder.buildA8RealtimeFrame(
            prefixBytes = byteArrayOf(0x24, 0x01),
            littleEndian = false,
            voltageVolts = 42.4,
            busCurrentAmps = 15.0,
            rpm = 300,
            mosTempC = 35,
            motorTempC = 45,
            phasePeakAmps = 42.4,
            appendNewline = true
        )
        val litRes = APTA8FrameAccumulator().feed(a8WithLiteralA8Byte)
        assertEquals(1, litRes.frames.size)
        assertEquals(42.4, APTA8Codec.parseRealtimePayload(litRes.frames[0].payload)!!.voltageVolts, 0.05)

        // Verify BE off=6 frame in its own session
        val a8BeDriver = APTControllerDriver(ExternalControllerKind.APT_A8)
        val beRes = a8BeDriver.ingestNotification(a8Frame1 + "\r\n".toByteArray(), ExternalControllerTelemetry(), a8Cfg, 2900L, 29.0)
        assertEquals(1, beRes.validFrames)
        assertEquals(76.8, beRes.telemetry.packVoltageVolts!!, 0.05)
        assertEquals(85.5, beRes.telemetry.phaseACurrentAmps!!, 0.05)

        // Stream two concatenated same-layout (LE off=2) frames across 20B BLE chunks
        val a8Frame1LE = MockAPTFrameBuilder.buildA8RealtimeFrame(
            prefixBytes = byteArrayOf(0x24, 0x01),
            littleEndian = true,
            voltageVolts = 76.2,
            busCurrentAmps = 28.0,
            rpm = 480,
            mosTempC = 46,
            motorTempC = 68,
            phasePeakAmps = 75.0,
            throttleVolts = 1.95,
            gear = 2,
            appendNewline = false
        )
        val combinedA8 = a8Frame1LE + a8Frame2
        var a8Tel = ExternalControllerTelemetry()
        var totalA8Frames = 0
        var offset = 0
        while (offset < combinedA8.size) {
            val end = kotlin.math.min(offset + 20, combinedA8.size)
            val r = a8Driver.ingestNotification(combinedA8.copyOfRange(offset, end), a8Tel, a8Cfg, 3000L, 30.0)
            a8Tel = r.telemetry
            totalA8Frames += r.validFrames
            offset = end
        }
        assertEquals(2, totalA8Frames)
        assertEquals(75.5, a8Tel.packVoltageVolts!!, 0.05)
        assertEquals(-12.0, a8Tel.lineCurrentAmps!!, 0.05)
        assertEquals(250.0, a8Tel.motorRpm!!, 0.01)
        assertEquals(250.0 * 1.42 * 60.0 / 1000.0, a8Tel.speedKmh!!, 0.02)
        assertEquals(112.5, a8Tel.phaseACurrentAmps!!, 0.05)
        assertEquals(true, a8Tel.brakeActive)

        // Active A8 mode MUST poll A8_REALTIME_PACKET (`A8 02 01 24 01 1B 8C 95`) every 80 ms!
        assertArrayEquals(
            byteArrayOf(0xA8.toByte(), 0x02, 0x01, 0x22, 0x0A, 0x2A, 0x95.toByte(), 0x8A.toByte()),
            APTBLEConstants.A8_INIT_PACKET
        )
        assertArrayEquals(
            byteArrayOf(0xA8.toByte(), 0x02, 0x01, 0x24, 0x01, 0x1B, 0x8C.toByte(), 0x95.toByte()),
            APTBLEConstants.A8_REALTIME_PACKET
        )
        val activePlan = a8Driver.nextReadOnlyFrames(31.0, 29.0, 30.0, 30.90, a8Tel, a8Cfg)
        assertArrayEquals(APTBLEConstants.A8_REALTIME_PACKET, activePlan.frames.first().data)
        val throttledPlan = a8Driver.nextReadOnlyFrames(30.95, 29.0, 30.0, 30.90, a8Tel, a8Cfg)
        assertTrue(throttledPlan.frames.isEmpty())

        // Binary A8 `24 01 1B` 30-byte payload (with embedded 0xA8 byte: 42.4V = 0x01A8) split across 20B BLE chunks
        val binA8Frame = MockAPTFrameBuilder.buildA8BinaryRealtimeFrame(
            prefixBytes = byteArrayOf(0x24, 0x01, 0x1B),
            littleEndian = false,
            voltageVolts = 42.4,
            busCurrentAmps = 25.0,
            rpm = 500,
            mosTempC = 41,
            motorTempC = 56,
            phasePeakAmps = 68.5,
            throttleVolts = 1.85,
            gear = 3,
            statusBits = (1 shl 4)
        )
        val binA8Driver = APTControllerDriver(ExternalControllerKind.APT_A8)
        val binHalf1 = binA8Driver.ingestNotification(binA8Frame.copyOfRange(0, 20), ExternalControllerTelemetry(), a8Cfg, 3200L, 32.0)
        assertNull(binHalf1.telemetry.speedKmh)
        val binHalf2 = binA8Driver.ingestNotification(binA8Frame.copyOfRange(20, binA8Frame.size), binHalf1.telemetry, a8Cfg, 3250L, 32.05)
        assertTrue(binHalf2.speedUpdated)
        assertEquals(42.4, binHalf2.telemetry.packVoltageVolts!!, 0.05)
        assertEquals(25.0, binHalf2.telemetry.lineCurrentAmps!!, 0.05)
        assertEquals(500.0 * 1.42 * 60.0 / 1000.0, binHalf2.telemetry.speedKmh!!, 0.02)
        assertEquals(68.5, binHalf2.telemetry.phaseACurrentAmps!!, 0.05)
        assertEquals(3, binHalf2.telemetry.gear)
        assertEquals(true, binHalf2.telemetry.brakeActive)

        // Parked 72V scooter tie-break: 77.0V (0x0302) / 0A / 0RPM withholds first 2 frames then resolves BE on 3rd frame
        val parkedBE = MockAPTFrameBuilder.buildA8BinaryRealtimeFrame(
            prefixBytes = byteArrayOf(0x24, 0x01, 0x1B),
            littleEndian = false,
            voltageVolts = 77.0,
            busCurrentAmps = 0.0,
            rpm = 0,
            mosTempC = 28,
            motorTempC = 30,
            phasePeakAmps = 0.0,
            throttleVolts = 0.0
        )
        val parkedDriver = APTControllerDriver(ExternalControllerKind.APT_A8)
        val p1 = parkedDriver.ingestNotification(parkedBE, ExternalControllerTelemetry(), a8Cfg, 4000L, 40.0)
        assertFalse(p1.speedUpdated)
        val p2 = parkedDriver.ingestNotification(parkedBE, p1.telemetry, a8Cfg, 4080L, 40.08)
        assertFalse(p2.speedUpdated)
        val p3 = parkedDriver.ingestNotification(parkedBE, p2.telemetry, a8Cfg, 4160L, 40.16)
        assertTrue(p3.speedUpdated)
        assertEquals(77.0, p3.telemetry.packVoltageVolts!!, 0.05)
        assertEquals(0.0, p3.telemetry.speedKmh!!, 0.01)

        // 4. Discovery & Ninebot NUS isolation
        val lbDev = BLEDiscoveredDevice("lb", "LingBo_72182", -62, advertisesNUS = false, advertisedServiceUUIDs = listOf("FFF0"))
        val aptA8Dev = BLEDiscoveredDevice("a8", "APT_A8_Controller", -64, advertisesNUS = false, advertisedServiceUUIDs = listOf("FFF0"))
        val aptAusiDev = BLEDiscoveredDevice("au", "APT_AUSI_72", -65, advertisesNUS = false, advertisedServiceUUIDs = listOf("FFF0"))
        val ninebotNUS = BLEDiscoveredDevice("nb", "N4GSD2501A1234", -55, advertisesNUS = true, advertisedServiceUUIDs = listOf(NinebotNUSConstants.SERVICE_UUID))
        assertEquals(ExternalControllerKind.LINGBO, ExternalControllerRegistry.matchedKind(lbDev))
        assertEquals(ExternalControllerKind.APT_A8, ExternalControllerRegistry.matchedKind(aptA8Dev))
        assertEquals(ExternalControllerKind.APT_AUSI, ExternalControllerRegistry.matchedKind(aptAusiDev))
        assertNull(ExternalControllerRegistry.matchedKind(ninebotNUS))
        assertFalse(ExternalControllerRegistry.allCandidateServiceUUIDs.contains(NinebotNUSConstants.SERVICE_UUID.uppercase()))
    }

    @Test
    fun testLingBoAndAPTCodexReviewRegressions() {
        // P1 #1: Ambiguous cold-start LE frame withheld; session lock confirms layout and unlocks identical frame
        val a8Cfg = ExternalControllerConfig(
            enabled = true,
            kind = ExternalControllerKind.APT_A8,
            deviceNameHint = "APT_A8_LE",
            wheelCircumferenceMeters = 1.42,
            gearRatio = 1.0,
            speedCalibrationFactor = 1.0
        )
        val ambiguousParkedLE = MockAPTFrameBuilder.buildA8RealtimeFrame(
            prefixBytes = byteArrayOf(0x24, 0x01),
            littleEndian = true,
            voltageVolts = 77.0,
            busCurrentAmps = 0.0,
            rpm = 0,
            mosTempC = 30,
            motorTempC = 35,
            phasePeakAmps = 0.0,
            throttleVolts = 0.0,
            appendNewline = true
        )
        val ambParsed = APTA8Codec.parseFrame(String(ambiguousParkedLE, Charsets.UTF_8))!!
        assertNull(APTA8Codec.parseRealtimePayload(ambParsed.payload))

        val codexLE = MockAPTFrameBuilder.buildA8RealtimeFrame(
            prefixBytes = byteArrayOf(0x24, 0x01),
            littleEndian = true,
            voltageVolts = 77.0,
            busCurrentAmps = 1.0,
            rpm = 5,
            mosTempC = 30,
            motorTempC = 35,
            phasePeakAmps = 0.0,
            throttleVolts = 0.0,
            appendNewline = true
        )
        val codexParsed = APTA8Codec.parseFrame(String(codexLE, Charsets.UTF_8))!!
        APTA8Codec.parseRealtimePayload(codexParsed.payload)?.let { sample ->
            assertTrue(sample.isLittleEndian)
            assertEquals(77.0, sample.voltageVolts, 0.05)
            assertEquals(1.0, sample.busCurrentAmps, 0.05)
            assertEquals(5, sample.rawRpm)
        }

        val lockDriver = APTControllerDriver(ExternalControllerKind.APT_A8)
        val withheldRes = lockDriver.ingestNotification(ambiguousParkedLE, ExternalControllerTelemetry(), a8Cfg, 1000L, 1.0)
        assertFalse(withheldRes.telemetryUpdated)
        assertNull(withheldRes.telemetry.packVoltageVolts)

        val unambiguousLE = MockAPTFrameBuilder.buildA8RealtimeFrame(
            prefixBytes = byteArrayOf(0x24, 0x01),
            littleEndian = true,
            voltageVolts = 76.5,
            busCurrentAmps = 14.0,
            rpm = 180,
            mosTempC = 34,
            motorTempC = 42,
            phasePeakAmps = 45.0,
            throttleVolts = 1.25,
            appendNewline = true
        )
        val lockedRes = lockDriver.ingestNotification(unambiguousLE, withheldRes.telemetry, a8Cfg, 1100L, 1.1)
        assertTrue(lockedRes.telemetryUpdated)
        assertEquals(76.5, lockedRes.telemetry.packVoltageVolts!!, 0.05)

        val afterConfirm = lockDriver.ingestNotification(ambiguousParkedLE, lockedRes.telemetry, a8Cfg, 1200L, 1.2)
        assertTrue(afterConfirm.telemetryUpdated)
        assertEquals(77.0, afterConfirm.telemetry.packVoltageVolts!!, 0.05)
        assertEquals(0.0, afterConfirm.telemetry.lineCurrentAmps!!, 0.05)

        // P1 #2: Exhaustive split invariance across EVERY split index
        val earlyPrefixBytes = intArrayOf(0x02, 0x01, 0x22, 0x0A, 0x2A, 0x59, 0xA6, 0x11, 0x22, 0x33)
        val earlyPrefixFrame = (APTA8Codec.buildFrame(earlyPrefixBytes.map { String.format("%02X", it) }) + "\r\n").toByteArray(Charsets.US_ASCII)
        val literalA8Frame = MockAPTFrameBuilder.buildA8RealtimeFrame(
            prefixBytes = byteArrayOf(0x24, 0x01),
            littleEndian = false,
            voltageVolts = 42.4,
            busCurrentAmps = 15.0,
            rpm = 300,
            mosTempC = 35,
            motorTempC = 45,
            phasePeakAmps = 42.4,
            appendNewline = true
        )
        val truncatedThenReal = "A8,24,01,02,FF,".toByteArray(Charsets.US_ASCII) + literalA8Frame

        for ((label, stream) in listOf("earlyPrefix" to earlyPrefixFrame, "literalA8" to literalA8Frame, "truncatedComma" to truncatedThenReal)) {
            val baseline = APTA8FrameAccumulator().feed(stream).frames
            assertEquals("Baseline for $label", 1, baseline.size)
            for (splitAt in 1 until stream.size) {
                val acc = APTA8FrameAccumulator()
                val r1 = acc.feed(stream.copyOfRange(0, splitAt))
                val r2 = acc.feed(stream.copyOfRange(splitAt, stream.size))
                val combined = r1.frames + r2.frames
                assertEquals("Split at $splitAt for $label", baseline.size, combined.size)
                assertArrayEquals("Payload at $splitAt for $label", baseline[0].payload, combined[0].payload)
                assertEquals(baseline[0].isRealtime, combined[0].isRealtime)
            }
        }

        // P1 #3: Strict 0xDF legacy framing, misaligned 0xF2 recovery, warmup does not prematurely lock tier
        val legacyCfg = ExternalControllerConfig(enabled = true, kind = ExternalControllerKind.APT_LEGACY, deviceNameHint = "APTNeoPolo")
        val paramF2 = MockAPTFrameBuilder.buildLegacyRealtimeFrame(head = 0xF2, voltageVolts = 72.0, busCurrentAmps = 10.0, rpm = 300, mosTempC = 40, motorTempC = 55)
        val paramF0 = MockAPTFrameBuilder.buildLegacyRealtimeFrame(head = 0xF0, voltageVolts = 72.0, busCurrentAmps = 10.0, rpm = 300, mosTempC = 40, motorTempC = 55)
        val accLegacy = APTLegacyFrameAccumulator()
        assertTrue(accLegacy.feed(paramF2 + paramF0).frames.isEmpty())

        val goodDF = MockAPTFrameBuilder.buildLegacyRealtimeFrame(
            head = 0xDF,
            voltageVolts = 72.0,
            busCurrentAmps = 24.2,
            rpm = 300,
            mosTempC = 40,
            motorTempC = 55
        )
        val misaligned = goodDF.copyOfRange(4, goodDF.size) + goodDF + goodDF
        val resynced = accLegacy.feed(misaligned)
        assertEquals(2, resynced.frames.size)
        assertTrue(resynced.frames.all { (it[0].toInt() and 0xFF) == 0xDF })

        val tierDriver = APTControllerDriver(ExternalControllerKind.APT_LEGACY)
        tierDriver.initialReadOnlyFrames(legacyCfg)
        val warmOnly = tierDriver.ingestNotification(goodDF + goodDF, ExternalControllerTelemetry(), legacyCfg, 1000L, 10.2)
        val tierSwitch = tierDriver.nextReadOnlyFrames(12.1, 10.0, null, 12.0, warmOnly.telemetry, legacyCfg)
        assertArrayEquals(APTBLEConstants.CMD_REALTIME_V6, tierSwitch.frames.first().data)

        // P1 #7: Ninebot NUS isolation
        val aptWithNus = BLEDiscoveredDevice("fake-apt", "APT-72V", -60, advertisesNUS = true, advertisedServiceUUIDs = listOf(NinebotNUSConstants.SERVICE_UUID))
        assertNull(ExternalControllerRegistry.matchedKind(aptWithNus))
        val nbTransport = MockControllerBLETransport()
        val nbClient = ExternalControllerBLEClient(nbTransport)
        nbClient.connect(ExternalControllerConfig(enabled = true, kind = ExternalControllerKind.APT_LEGACY, deviceNameHint = "N4GSD2501A1234"))
        nbClient.syncBarrier()
        assertEquals(0, nbTransport.connectCount)
        assertTrue(nbClient.state is ExternalControllerConnectionState.Error)
        nbClient.shutdown()

        // P1 #8: Info-only A8 frame increments validFrames without suppressing write-mode flip
        val a8SilentTransport = MockControllerBLETransport()
        val a8Clock = AtomicReference(100.0)
        val a8Client = ExternalControllerBLEClient(
            transport = a8SilentTransport,
            timing = ExternalControllerBLEClient.TimingConfig(
                staleFrameTimeoutSec = 6.0,
                watchdogTickSec = 0.04,
                reconnectBaseDelaySec = 0.2,
                reconnectMaxDelaySec = 0.4,
                writeModeFlipTimeoutSec = 0.2
            ),
            clockSec = { a8Clock.get() }
        )
        a8Client.connect(a8Cfg)
        a8Client.syncBarrier()
        a8Client.syncBarrier()
        a8SilentTransport.simulateNotification((APTBLEConstants.A8_INIT_FRAME_STRING + "\r\n").toByteArray(Charsets.US_ASCII))
        a8Client.syncBarrier()
        assertTrue(a8Client.frameStats.first >= 1L)
        a8Clock.set(101.6)
        val flipDeadline = System.currentTimeMillis() + 1000L
        while (System.currentTimeMillis() < flipDeadline && !a8SilentTransport.writtenPreferWithResponseModes.contains(true)) {
            Thread.sleep(20L)
        }
        assertTrue(a8SilentTransport.writtenPreferWithResponseModes.contains(true))
        a8Client.shutdown()

        // P1 #9: Atomic updateConfig switching kind/target reconnects cleanly
        val switchTransport = MockControllerBLETransport()
        val switchClient = ExternalControllerBLEClient(switchTransport)
        switchClient.connect(ExternalControllerConfig(enabled = true, kind = ExternalControllerKind.APT_LEGACY, deviceNameHint = "APT_OLD"))
        switchClient.syncBarrier()
        switchClient.syncBarrier()
        assertEquals(1, switchTransport.connectCount)
        assertEquals("APT_OLD", switchTransport.lastConnectedNameHint)
        switchTransport.clearRecordedWrites()
        switchClient.updateConfig(ExternalControllerConfig(enabled = true, kind = ExternalControllerKind.LINGBO, deviceNameHint = "LingBo_NEW", lingboBondPassword = "012345"))
        switchClient.syncBarrier()
        switchClient.syncBarrier()
        assertEquals(2, switchTransport.connectCount)
        assertEquals("LingBo_NEW", switchTransport.lastConnectedNameHint)
        assertArrayEquals("AT+BOND=012345\r\n".toByteArray(Charsets.US_ASCII), switchTransport.lastConnectedProfile?.preSubscribeAuxiliaryPayload)
        switchClient.shutdown()

        // P2 #11: APT write-mode flip resets tier dwell
        val flipTierDriver = APTControllerDriver(ExternalControllerKind.APT_LEGACY)
        flipTierDriver.initialReadOnlyFrames(legacyCfg)
        flipTierDriver.nextReadOnlyFrames(10.1, 10.0, null, 10.0, ExternalControllerTelemetry(), legacyCfg)
        flipTierDriver.onWriteModeFlipped(11.5)
        val afterFlip = flipTierDriver.nextReadOnlyFrames(12.2, 10.0, null, 11.5, ExternalControllerTelemetry(), legacyCfg)
        assertArrayEquals(APTBLEConstants.CMD_REALTIME_V5, afterFlip.frames.first().data)

        // P2 #12: LingBo iBase=0 keeps default 512 & retries 0x20; out-of-range fields & short frame clear stale values
        val lbCfg = ExternalControllerConfig(enabled = true, kind = ExternalControllerKind.LINGBO, deviceNameHint = "LingBo_72")
        val lbDriver = LingBoControllerDriver()
        val zeroIBase = MockLingBoFrameBuilder.motorCoeffReply(iBase = 0)
        val rZero = lbDriver.ingestNotification(zeroIBase, ExternalControllerTelemetry(), lbCfg, 1000L, 10.0)
        val retryCoeff = lbDriver.nextReadOnlyFrames(13.5, 10.0, 10.0, 10.0, rZero.telemetry, lbCfg)
        assertArrayEquals(LingBoBLEConstants.READ_MOTOR_COEFF_PACKET, retryCoeff.frames.first().data)

        val validLong = MockLingBoFrameBuilder.realtimeReply(rpm = 400, phaseCurrentSq = 10_000L, voltageVolts = 72.0, busCurrentAmps = 20.0, mosTempC = 40, motorTempC = 55, gear = 3, longFrame = true)
        val rLong = lbDriver.ingestNotification(validLong, rZero.telemetry, lbCfg, 2000L, 14.0)
        assertEquals(3, rLong.telemetry.gear)
        val badShort = MockLingBoFrameBuilder.realtimeReply(rpm = 400, phaseCurrentSq = 10_000L, voltageVolts = 155.0, busCurrentAmps = 25.0, mosTempC = 170, motorTempC = 55, gear = null, longFrame = false)
        val rBad = lbDriver.ingestNotification(badShort, rLong.telemetry, lbCfg, 2100L, 14.1)
        assertNull(rBad.telemetry.packVoltageVolts)
        assertNull(rBad.telemetry.powerWatts)
        assertNull(rBad.telemetry.controllerTempC)
        assertNull(rBad.telemetry.gear)

        // P2 #13: Strict APT token matching & neutral scanner badge
        val usbAdapter = BLEDiscoveredDevice("usb", "USB Adapter", -60, advertisesNUS = false)
        val hexSuffixAPT = BLEDiscoveredDevice("hex", "APT-72-7FA8", -60, advertisesNUS = false)
        val realA8 = BLEDiscoveredDevice("a8", "APT_A8_72", -60, advertisesNUS = false)
        assertNull(ExternalControllerRegistry.matchedKind(usbAdapter))
        assertNull(ExternalControllerRegistry.scannerBadgeText(usbAdapter))
        assertEquals(ExternalControllerKind.APT_LEGACY, ExternalControllerRegistry.matchedKind(hexSuffixAPT))
        assertFalse(APTControllerDriver.hasExplicitVariantHint(hexSuffixAPT.name))
        assertEquals("APT 控制器", ExternalControllerRegistry.scannerBadgeText(hexSuffixAPT))
        assertTrue(APTControllerDriver.hasExplicitVariantHint(realA8.name))
        assertEquals("APT 新版控制器", ExternalControllerRegistry.scannerBadgeText(realA8))

        // P2 #14: Strict 6-digit LingBo PIN normalization
        assertEquals("012345", ExternalControllerConfig(lingboBondPassword = "012345").normalized().lingboBondPassword)
        assertEquals("", ExternalControllerConfig(lingboBondPassword = "1234567").normalized().lingboBondPassword)
        assertEquals("", ExternalControllerConfig(lingboBondPassword = "12ab56").normalized().lingboBondPassword)
        assertNull(LingBoBLEConstants.makeBondPayload("12ab3456"))

        // --- Codex Round-2 Repro Regression Guards ---

        // Repro #1: Valid 25.8V / 5 RPM LE frame must NEVER lock BE (51.3V / 1280 RPM / 109.1 km/h)
        val lowVolt5RpmLE = MockAPTFrameBuilder.buildA8RealtimeFrame(
            prefixBytes = byteArrayOf(0x24, 0x01),
            littleEndian = true,
            voltageVolts = 25.8,
            busCurrentAmps = 0.0,
            rpm = 5,
            mosTempC = 30,
            motorTempC = 35,
            phasePeakAmps = 0.0,
            throttleVolts = 0.0,
            appendNewline = true
        )
        val r2Driver = APTControllerDriver(ExternalControllerKind.APT_A8)
        val r2First = r2Driver.ingestNotification(lowVolt5RpmLE, ExternalControllerTelemetry(), a8Cfg, 5000L, 50.0)
        assertFalse(r2First.telemetryUpdated)
        assertNull(r2First.telemetry.speedKmh)
        val r2Confirm = r2Driver.ingestNotification(unambiguousLE, r2First.telemetry, a8Cfg, 5100L, 50.1)
        assertTrue(r2Confirm.telemetryUpdated)
        assertEquals(76.5, r2Confirm.telemetry.packVoltageVolts!!, 0.05)
        val r2Second = r2Driver.ingestNotification(lowVolt5RpmLE, r2Confirm.telemetry, a8Cfg, 5200L, 50.2)
        assertTrue(r2Second.telemetryUpdated)
        assertEquals(25.8, r2Second.telemetry.packVoltageVolts!!, 0.05)
        assertEquals(5.0, r2Second.telemetry.motorRpm!!, 0.01)

        // Repro #2: Truncated `A8,02,01,` prefix + 3 valid frames WITHOUT newlines recovers & emits 2 immediately
        val nf1 = MockAPTFrameBuilder.buildA8RealtimeFrame(prefixBytes = byteArrayOf(0x24, 0x01), littleEndian = true, voltageVolts = 72.1, busCurrentAmps = 10.0, rpm = 100, mosTempC = 30, motorTempC = 35, phasePeakAmps = 20.0, throttleVolts = 1.0, appendNewline = false)
        val nf2 = MockAPTFrameBuilder.buildA8RealtimeFrame(prefixBytes = byteArrayOf(0x24, 0x01), littleEndian = true, voltageVolts = 72.2, busCurrentAmps = 11.0, rpm = 110, mosTempC = 30, motorTempC = 35, phasePeakAmps = 22.0, throttleVolts = 1.1, appendNewline = false)
        val nf3 = MockAPTFrameBuilder.buildA8RealtimeFrame(prefixBytes = byteArrayOf(0x24, 0x01), littleEndian = true, voltageVolts = 72.3, busCurrentAmps = 12.0, rpm = 120, mosTempC = 30, motorTempC = 35, phasePeakAmps = 24.0, throttleVolts = 1.2, appendNewline = false)
        val nfAcc = APTA8FrameAccumulator()
        val nfRes = nfAcc.feed("A8,02,01,".toByteArray(Charsets.US_ASCII) + nf1 + nf2 + nf3)
        assertEquals(2, nfRes.frames.size)
        assertEquals(1, nfAcc.feed("\n".toByteArray(Charsets.US_ASCII)).frames.size)

        // Repro #3: Legacy APT boundary confirmation is chunk-size invariant
        val badSecondFrame = ByteArray(32) { idx -> if (idx == 0) 0xDF.toByte() else 0xFF.toByte() }
        val legacyStreamBad2 = byteArrayOf(0x01, 0x02, 0x03) + goodDF + badSecondFrame
        val wholeBadCount = APTLegacyFrameAccumulator().feed(legacyStreamBad2).frames.size
        assertEquals(0, wholeBadCount)
        val splitAtNextHead = 3 + 32 + 1
        val splitBadAcc = APTLegacyFrameAccumulator()
        val splitBadCount = splitBadAcc.feed(legacyStreamBad2.copyOfRange(0, splitAtNextHead)).frames.size +
            splitBadAcc.feed(legacyStreamBad2.copyOfRange(splitAtNextHead, legacyStreamBad2.size)).frames.size
        assertEquals(wholeBadCount, splitBadCount)

        // Repro #6: Stale `onConnected` from replaced attemptToken is dropped
        val staleTransport = MockControllerBLETransport()
        val staleClient = ExternalControllerBLEClient(staleTransport)
        val reportedIds = java.util.Collections.synchronizedList(ArrayList<String>())
        staleClient.onConnectedDeviceUpdated = { _, devId -> reportedIds.add(devId) }
        staleClient.connect(ExternalControllerConfig(enabled = true, kind = ExternalControllerKind.APT_LEGACY, deviceNameHint = "APT_OLD", preferredDeviceID = "OLD-ID"))
        staleClient.syncBarrier()
        staleClient.syncBarrier()
        val oldAttempt = staleTransport.lastAttemptToken
        staleTransport.clearRecordedWrites()
        staleClient.updateConfig(ExternalControllerConfig(enabled = true, kind = ExternalControllerKind.APT_A8, deviceNameHint = "APT_A8_NEW", preferredDeviceID = "NEW-ID"))
        staleTransport.simulateStaleConnected(oldAttempt, "APT_OLD", "OLD-ID")
        staleClient.syncBarrier()
        staleClient.syncBarrier()
        assertEquals(listOf("OLD-ID", "NEW-ID"), reportedIds.toList())
        assertEquals(1, staleTransport.writtenFrames.count { it.contentEquals(APTBLEConstants.A8_INIT_PACKET) })
        staleClient.shutdown()

        // Repro #7 & #11: No Ninebot NUS UUID in APT/LingBo/Suniu profiles + 20ms APT tick for 80ms/100ms/120ms
        assertFalse(APTBLEConstants.FALLBACK_SERVICE_UUIDS.contains(NinebotNUSConstants.SERVICE_UUID))
        assertFalse(LingBoBLEConstants.FALLBACK_SERVICE_UUIDS.contains(NinebotNUSConstants.SERVICE_UUID))
        assertFalse(SuniuBLEConstants.FALLBACK_SERVICE_UUIDS.contains(NinebotNUSConstants.SERVICE_UUID))
        assertEquals(0.02, APTControllerDriver(ExternalControllerKind.APT_LEGACY).preferredTickIntervalSec, 0.001)
        assertEquals(0.02, APTControllerDriver(ExternalControllerKind.APT_AUSI).preferredTickIntervalSec, 0.001)
        assertEquals(0.02, APTControllerDriver(ExternalControllerKind.APT_A8).preferredTickIntervalSec, 0.001)

        // --- Codex Round-3 Repro Regression Guards ---

        // Repro #1b: Valid LE frame (37.8V, 2.3A, -77 RPM) at offset 6 with prefix [01,02,24,01,03,02]
        // must NEVER lock onto offset 4 (51.5V, 37.8A, 23 RPM)
        val offsetAmbiguousLE = MockAPTFrameBuilder.buildA8RealtimeFrame(
            prefixBytes = byteArrayOf(0x01, 0x02, 0x24, 0x01, 0x03, 0x02),
            littleEndian = true,
            voltageVolts = 37.8,
            busCurrentAmps = 2.3,
            rpm = -77,
            mosTempC = 35,
            motorTempC = 40,
            phasePeakAmps = 45.0,
            throttleVolts = 0.90,
            appendNewline = true
        )
        val offParsed = APTA8Codec.parseFrame(String(offsetAmbiguousLE, Charsets.UTF_8))!!
        APTA8Codec.parseRealtimePayload(offParsed.payload)?.let { sample ->
            assertEquals(6, sample.offset)
            assertEquals(37.8, sample.voltageVolts, 0.05)
        }

        // Repro #14b: Name-only LingBo connection pins resolved device ID in activeConfig before automatic reconnect
        val pinTransport = MockControllerBLETransport()
        pinTransport.simulatedDeviceID = "LB-RESOLVED-01"
        val pinClient = ExternalControllerBLEClient(
            transport = pinTransport,
            timing = ExternalControllerBLEClient.TimingConfig(
                staleFrameTimeoutSec = 5.0,
                watchdogTickSec = 0.05,
                reconnectBaseDelaySec = 0.05,
                reconnectMaxDelaySec = 0.1,
                writeModeFlipTimeoutSec = 2.0
            )
        )
        pinClient.connect(
            ExternalControllerConfig(
                enabled = true,
                kind = ExternalControllerKind.LINGBO,
                deviceNameHint = "LingBo_Generic",
                preferredDeviceID = null,
                lingboBondPassword = "012345"
            )
        )
        pinClient.syncBarrier()
        pinClient.syncBarrier()
        assertNull(pinTransport.lastConnectedDeviceID)
        pinTransport.simulateUnexpectedDisconnect("瞬断")
        val pinDeadline = System.currentTimeMillis() + 1000L
        while (System.currentTimeMillis() < pinDeadline && pinTransport.connectCount < 2) {
            Thread.sleep(20L)
        }
        assertTrue(pinTransport.connectCount >= 2)
        assertEquals("LB-RESOLVED-01", pinTransport.lastConnectedDeviceID)
        pinClient.shutdown()
    }

    @Test
    fun testBackgroundPowerPolicyAndBleStandbyMode() {
        // 1. BackgroundPowerPolicy render loop, BLE standby, and sensor pause rules
        assertTrue(
            BackgroundPowerPolicy.shouldRunRenderLoop(
                appForeground = true,
                isStreaming = false,
                streamerAcceptsVideoFrames = false,
                hasHttpStreamClients = false
            )
        )
        assertFalse(
            BackgroundPowerPolicy.shouldRunRenderLoop(
                appForeground = false,
                isStreaming = false,
                streamerAcceptsVideoFrames = false,
                hasHttpStreamClients = false
            )
        )
        assertFalse(
            BackgroundPowerPolicy.shouldRunRenderLoop(
                appForeground = false,
                isStreaming = true,
                streamerAcceptsVideoFrames = false,
                hasHttpStreamClients = false
            )
        )
        assertTrue(
            BackgroundPowerPolicy.shouldRunRenderLoop(
                appForeground = false,
                isStreaming = true,
                streamerAcceptsVideoFrames = true,
                hasHttpStreamClients = false
            )
        )
        assertTrue(
            BackgroundPowerPolicy.shouldRunRenderLoop(
                appForeground = false,
                isStreaming = false,
                streamerAcceptsVideoFrames = false,
                hasHttpStreamClients = true
            )
        )

        assertTrue(
            BackgroundPowerPolicy.shouldUseBleBackgroundStandby(
                appForeground = false,
                isStreaming = false,
                hasHttpStreamClients = false,
                powerSavingEnabled = true
            )
        )
        assertFalse(
            BackgroundPowerPolicy.shouldUseBleBackgroundStandby(
                appForeground = false,
                isStreaming = false,
                hasHttpStreamClients = false,
                powerSavingEnabled = false
            )
        )
        assertFalse(
            BackgroundPowerPolicy.shouldUseBleBackgroundStandby(
                appForeground = true,
                isStreaming = false,
                hasHttpStreamClients = false,
                powerSavingEnabled = true
            )
        )
        assertFalse(
            BackgroundPowerPolicy.shouldUseBleBackgroundStandby(
                appForeground = false,
                isStreaming = true,
                hasHttpStreamClients = false,
                powerSavingEnabled = true
            )
        )
        assertFalse(
            BackgroundPowerPolicy.shouldUseBleBackgroundStandby(
                appForeground = false,
                isStreaming = false,
                hasHttpStreamClients = true,
                powerSavingEnabled = true
            )
        )
        assertTrue(BackgroundPowerPolicy.shouldPauseSensorsInBackground(appForeground = false, isStreaming = false))
        assertFalse(BackgroundPowerPolicy.shouldPauseSensorsInBackground(appForeground = false, isStreaming = true))
        assertFalse(BackgroundPowerPolicy.shouldPauseSensorsInBackground(appForeground = true, isStreaming = false))
        assertFalse(
            BackgroundPowerPolicy.shouldPauseSensorsInBackground(
                appForeground = false,
                isStreaming = false,
                hasHttpStreamClients = true,
                powerSavingEnabled = true
            )
        )
        assertFalse(
            BackgroundPowerPolicy.shouldPauseSensorsInBackground(
                appForeground = false,
                isStreaming = false,
                hasHttpStreamClients = false,
                powerSavingEnabled = false
            )
        )

        // 2. NinebotBLETelemetryClient Scheme-A background standby mode
        assertEquals(2.0, NinebotBLETelemetryClient.TimingConfig.STANDARD.backgroundStandbyPollIntervalSec, 0.001)

        val transport = MockBLETransport()
        val vehicle = MockNinebotV2VehicleResponder(VEC_SN, VEC_BLE_KEY_HEX_16)
        vehicle.setRegisterUInt16LE(0x01, 0x26, 280)    // 28.0 km/h
        vehicle.setRegisterInt16LE(0x01, 0xBD, 90)      // 900 W
        vehicle.setRegisterUInt16LE(0x01, 0xB2, 0xD803) // locked (bit1 = 1 -> poweredOff)
        vehicle.setRegisterUInt16LE(0x09, 0x03, 1)      // mainPower = ON fallback
        vehicle.attach(transport)

        val timing = NinebotBLETelemetryClient.TimingConfig(
            authTimeoutSec = 1.0,
            requestTimeoutSec = 0.08,
            pollIntervalSec = 0.01,
            backgroundStandbyPollIntervalSec = 0.22,
            registerCooldownSec = 5.0,
            maxRegisterCooldownSec = 30.0,
            maxConsecutiveTimeouts = 4,
            maxConsecutiveMACErrors = 2,
            reconnectBaseDelaySec = 0.1,
            reconnectMaxDelaySec = 0.2
        )
        val client = NinebotBLETelemetryClient(transport = transport, timing = timing)
        client.connect(
            NinebotBLECredentials(sn = VEC_SN, bleKeyHex = VEC_BLE_KEY_HEX_16),
            NinebotVehicleProfile.DEFAULT_TWO_WHEELER
        )
        val waitConn = System.currentTimeMillis() + 2000L
        while (System.currentTimeMillis() < waitConn && !(client.state.isConnected && (client.telemetry.speedKmh ?: 0.0) > 20.0)) {
            Thread.sleep(10)
        }
        assertTrue(client.state.isConnected)

        client.setBackgroundStandbyMode(true)
        client.syncBarrier()
        Thread.sleep(50)
        val standbyBaselineCount = vehicle.auditedRequests.size

        // Vehicle powers on (bit1 = 0) during standby -> must still be observed for auto-cast!
        vehicle.setRegisterUInt16LE(0x01, 0xB2, 0xD801)
        Thread.sleep(350)
        client.syncBarrier()
        val standbyReads = vehicle.auditedRequests.drop(standbyBaselineCount).filter { !it.isHandshake && it.command == 0x01 }
        assertTrue("Standby must keep polling power/lock register", standbyReads.isNotEmpty())
        assertTrue("Standby must throttle cadence instead of 25Hz polling", standbyReads.size <= 4)
        assertTrue(
            "Standby must only poll power/battery registers",
            standbyReads.all {
                (it.board == 0x01 && it.register == 0xB2) ||
                    (it.board == 0x09 && it.register == 0x03) ||
                    (it.board == 0x01 && it.register == 0xB5)
            }
        )
        assertFalse(
            "Standby must never poll high-frequency speed or power registers",
            standbyReads.any { (it.board == 0x01 && it.register == 0x26) || (it.board == 0x01 && it.register == 0xBD) }
        )
        assertEquals(true, client.telemetry.effectiveVehiclePoweredOn)

        val resumeBaseline = vehicle.auditedRequests.size
        client.setBackgroundStandbyMode(false)
        val waitResume = System.currentTimeMillis() + 1000L
        var sawSpeedAfterResume = false
        while (System.currentTimeMillis() < waitResume) {
            val resumed = vehicle.auditedRequests.drop(resumeBaseline)
            if (resumed.any { !it.isHandshake && it.command == 0x01 && it.board == 0x01 && it.register == 0x26 }) {
                sawSpeedAfterResume = true
                break
            }
            Thread.sleep(10)
        }
        assertTrue("Exiting standby must immediately resume speed polling", sawSpeedAfterResume)
        client.shutdown()

        // 3. Model without 0x01:0xB2 immediately alternates to VCU 0x09:0x03 in standby
        val noB2Transport = MockBLETransport()
        val noB2Vehicle = MockNinebotV2VehicleResponder(VEC_SN, VEC_BLE_KEY_HEX_16)
        noB2Vehicle.setRegisterUInt16LE(0x01, 0x26, 120)
        noB2Vehicle.dropRegister(0x01, 0xB2)
        noB2Vehicle.setRegisterUInt16LE(0x09, 0x03, 1)
        noB2Vehicle.attach(noB2Transport)
        val noB2Timing = NinebotBLETelemetryClient.TimingConfig(
            authTimeoutSec = 1.0,
            requestTimeoutSec = 0.04,
            pollIntervalSec = 0.01,
            backgroundStandbyPollIntervalSec = 0.08,
            registerCooldownSec = 5.0,
            maxRegisterCooldownSec = 30.0,
            maxConsecutiveTimeouts = 4,
            maxConsecutiveMACErrors = 2,
            reconnectBaseDelaySec = 0.1,
            reconnectMaxDelaySec = 0.2
        )
        val noB2Client = NinebotBLETelemetryClient(transport = noB2Transport, timing = noB2Timing)
        noB2Client.connect(
            NinebotBLECredentials(sn = VEC_SN, bleKeyHex = VEC_BLE_KEY_HEX_16),
            NinebotVehicleProfile.DEFAULT_TWO_WHEELER
        )
        val waitNoB2 = System.currentTimeMillis() + 2000L
        while (System.currentTimeMillis() < waitNoB2 && !noB2Client.state.isConnected) {
            Thread.sleep(10)
        }
        assertTrue(noB2Client.state.isConnected)
        noB2Client.setBackgroundStandbyMode(true)
        val waitMainPower = System.currentTimeMillis() + 1000L
        while (System.currentTimeMillis() < waitMainPower && noB2Client.telemetry.mainPowerRaw == null) {
            Thread.sleep(20)
        }
        noB2Client.syncBarrier()
        assertEquals(1, noB2Client.telemetry.mainPowerRaw)
        assertEquals(true, noB2Client.telemetry.effectiveVehiclePoweredOn)
        noB2Client.shutdown()

        // 4. ExternalControllerBLEClient standby pauses writes and defers reconnect
        val ctrlTransport = MockControllerBLETransport()
        val ctrlClient = ExternalControllerBLEClient(
            transport = ctrlTransport,
            timing = ExternalControllerBLEClient.TimingConfig(
                staleFrameTimeoutSec = 5.0,
                watchdogTickSec = 0.04,
                reconnectBaseDelaySec = 0.04,
                reconnectMaxDelaySec = 0.08,
                writeModeFlipTimeoutSec = 2.0
            )
        )
        ctrlClient.connect(
            ExternalControllerConfig(
                enabled = true,
                kind = ExternalControllerKind.LINGBO,
                deviceNameHint = "LingBo_Standby",
                preferredDeviceID = "LB-STANDBY-01",
                lingboBondPassword = "012345"
            )
        )
        ctrlClient.syncBarrier()
        Thread.sleep(120)
        ctrlClient.syncBarrier()
        assertTrue(ctrlTransport.writtenFrames.isNotEmpty())

        ctrlClient.setBackgroundStandbyMode(true)
        ctrlClient.syncBarrier()
        val writesAtStandby = ctrlTransport.writtenFrames.size
        Thread.sleep(200)
        ctrlClient.syncBarrier()
        assertEquals("Controller must not emit BLE writes in standby", writesAtStandby, ctrlTransport.writtenFrames.size)

        val connectsBeforeDrop = ctrlTransport.connectCount
        ctrlTransport.simulateUnexpectedDisconnect("后台断链")
        Thread.sleep(180)
        ctrlClient.syncBarrier()
        assertEquals("Controller must defer reconnect during standby", connectsBeforeDrop, ctrlTransport.connectCount)

        ctrlClient.setBackgroundStandbyMode(false)
        val waitCtrlReconn = System.currentTimeMillis() + 1000L
        while (System.currentTimeMillis() < waitCtrlReconn && ctrlTransport.connectCount <= connectsBeforeDrop) {
            Thread.sleep(20)
        }
        assertTrue("Exiting standby must trigger deferred reconnect", ctrlTransport.connectCount > connectsBeforeDrop)
        ctrlClient.shutdown()

        // 5. ExternalControllerBLEClient connecting while ALREADY in standby must defer initialReadOnlyFrames until wake
        val standbyCtrlTransport = MockControllerBLETransport()
        val standbyCtrlClient = ExternalControllerBLEClient(
            transport = standbyCtrlTransport,
            timing = ExternalControllerBLEClient.TimingConfig(
                staleFrameTimeoutSec = 5.0,
                watchdogTickSec = 0.04,
                reconnectBaseDelaySec = 0.04,
                reconnectMaxDelaySec = 0.08,
                writeModeFlipTimeoutSec = 2.0
            )
        )
        standbyCtrlClient.setBackgroundStandbyMode(true)
        standbyCtrlClient.connect(
            ExternalControllerConfig(
                enabled = true,
                kind = ExternalControllerKind.LINGBO,
                deviceNameHint = "LingBo_BgConnect",
                preferredDeviceID = "LB-BG-01",
                lingboBondPassword = "012345"
            )
        )
        standbyCtrlClient.syncBarrier()
        Thread.sleep(120)
        standbyCtrlClient.syncBarrier()
        assertTrue(standbyCtrlClient.state.isConnected)
        assertEquals("Connected-in-standby controller must not emit initial frames yet", 0, standbyCtrlTransport.writtenFrames.size)

        standbyCtrlClient.setBackgroundStandbyMode(false)
        standbyCtrlClient.syncBarrier()
        Thread.sleep(50)
        standbyCtrlClient.syncBarrier()
        assertTrue(
            "Exiting standby after background connect must immediately send initialReadOnlyFrames (readParamSlotPacket)",
            standbyCtrlTransport.writtenFrames.any { it.contentEquals(LingBoBLEConstants.READ_PARAM_SLOT_PACKET) }
        )
        standbyCtrlClient.shutdown()
    }

    @Test
    fun diagnosticLogStoreCachesPerEntryRedactionAndPreservesRawMode() {
        val store = com.zyfzsi.ninebotdash.core.telemetry.DiagnosticLogStore(maxEntries = 1200)
        for (i in 0 until 1200) {
            store.append("SN=23DFB2625J0862 MAC=FD:CC:11:22:33:C0 IP=192.168.1.42 frame=$i", "BLE")
        }
        val redactedFirst = store.allEntries(redacted = true)
        assertEquals(1200, redactedFirst.size)
        assertTrue(redactedFirst[0].contains("SN=23D***62"))
        assertTrue(redactedFirst[0].contains("FD:CC:**:**:**:C0"))
        assertTrue(redactedFirst[0].contains("192.168.1.*"))

        // Cached pass must remain fast (<30ms for 1,200 entries) and preserve raw toggle
        val startNs = System.nanoTime()
        repeat(20) {
            assertEquals(1200, store.allEntries(redacted = true).size)
        }
        val elapsedMs = (System.nanoTime() - startNs) / 1_000_000.0
        assertTrue("Expected cached 20x1200 redaction reads under 250ms, took ${elapsedMs}ms", elapsedMs < 250.0)

        val unredacted = store.allEntries(redacted = false)
        assertTrue(unredacted[0].contains("SN=23DFB2625J0862"))
        assertTrue(unredacted[0].contains("192.168.1.42"))
    }

    @Test
    fun testVehicleGearProfileDecodeMappingArbiterAndFrameGate() {
        // 1. Default profile & board override remap
        assertEquals(NinebotRegisterSpec(0x01, 0x09, 2), NinebotVehicleProfile.DEFAULT_TWO_WHEELER.gearReg)
        assertEquals(NinebotRegisterSpec(0x01, 0x09, 2), NinebotVehicleProfile.SCOOTER_GT3.gearReg)
        assertEquals(NinebotRegisterSpec(0x01, 0x09, 2), NinebotVehicleProfile.DEFAULT_TWO_WHEELER.spec(NinebotTelemetryField.GEAR))
        val remapped = NinebotVehicleProfile.DEFAULT_TWO_WHEELER.withBoardOverrides(0x04, 0x11, 0x09, 0x23)
        assertEquals(0x11, remapped.gearReg.board)
        assertEquals(0x09, remapped.gearReg.register)

        // 2. Payload decode, sentinel rejection, and 15s freshness window
        var tel = VehicleBLETelemetry()
        assertFalse(tel.gearReading.hasData)
        val (ok5, t5) = tel.applyDecodedPayload(byteArrayOf(0x05, 0x00), NinebotTelemetryField.GEAR, uptimeSec = 100.0)
        assertTrue(ok5)
        tel = t5
        assertEquals(5, tel.gearRaw)
        assertEquals("X1", tel.gearReading.label)
        assertEquals(VehicleGearSource.NINEBOT_BLE, tel.gearReading.source)

        val (ok0, t0) = tel.applyDecodedPayload(byteArrayOf(0x00), NinebotTelemetryField.GEAR, uptimeSec = 101.0)
        assertTrue(ok0)
        tel = t0
        assertEquals(0, tel.gearRaw)
        assertEquals("A", tel.gearReading.label)

        val (ok6, t6) = tel.applyDecodedPayload(byteArrayOf(0x06, 0x00), NinebotTelemetryField.GEAR, uptimeSec = 104.0)
        assertTrue(ok6)
        tel = t6
        assertEquals("X2", tel.gearReading.label)

        assertFalse(tel.applyDecodedPayload(byteArrayOf(), NinebotTelemetryField.GEAR, uptimeSec = 105.0).first)
        assertFalse(tel.applyDecodedPayload(byteArrayOf(0xFF.toByte(), 0xFF.toByte()), NinebotTelemetryField.GEAR, uptimeSec = 105.0).first)
        assertFalse(tel.applyDecodedPayload(byteArrayOf(0x02, 0x01), NinebotTelemetryField.GEAR, uptimeSec = 105.0).first)
        assertFalse(tel.applyDecodedPayload(byteArrayOf(0x10, 0x00), NinebotTelemetryField.GEAR, uptimeSec = 105.0).first)

        assertEquals(6, tel.freshReadings(118.0).gearRaw)
        assertNull(tel.freshReadings(119.5).gearRaw)
        assertNull(tel.clearField(NinebotTelemetryField.GEAR).gearRaw)

        // 3. External controller gear mapping & DemoRideSimulator emission
        assertEquals("R", VehicleGearReading.fromExternalControllerRaw(-1).label)
        assertEquals("N", VehicleGearReading.fromExternalControllerRaw(0).label)
        assertEquals("3", VehicleGearReading.fromExternalControllerRaw(3).label)
        assertFalse(VehicleGearReading.fromExternalControllerRaw(-2).hasData)

        val demoSnap = DemoRideSimulator().advance(dt = 0.05, dashboardConnected = true)
        assertTrue(demoSnap.vehicleGear.hasData)
        assertEquals(VehicleGearSource.DEMO, demoSnap.vehicleGear.source)

        // 4. Arbiter gear policy: strictly Ninebot BLE `DIS 0x01:0x09` only (never overridden by external controller)
        val nb = VehicleBLETelemetry().applyDecodedPayload(byteArrayOf(0x02, 0x00), NinebotTelemetryField.GEAR, uptimeSec = 50.0).second
        val hist = mutableListOf<Double>()
        val nbOnly = TelemetrySourceArbiter.merge(
            baseGpsSnapshot = TelemetrySnapshot(),
            nowUptimeSec = 51.0,
            preferNinebotBLE = true,
            ninebotConnected = true,
            ninebotTelemetry = nb,
            ninebotSpeedHz = 6.0,
            controllerEnabled = false,
            useControllerSpeed = false,
            controllerConnected = false,
            controllerTelemetry = ExternalControllerTelemetry(),
            controllerSpeedHz = 0.0,
            speedHistory = hist,
            lastHistoryUptimeSec = 0.0
        )
        assertEquals("D", nbOnly.snapshot.vehicleGear.label)
        assertEquals(VehicleGearSource.NINEBOT_BLE, nbOnly.snapshot.vehicleGear.source)

        val nbStillWins = TelemetrySourceArbiter.merge(
            baseGpsSnapshot = TelemetrySnapshot(),
            nowUptimeSec = 51.0,
            preferNinebotBLE = true,
            ninebotConnected = true,
            ninebotTelemetry = nb,
            ninebotSpeedHz = 6.0,
            controllerEnabled = true,
            useControllerSpeed = true,
            controllerConnected = true,
            controllerTelemetry = ExternalControllerTelemetry(gear = 4),
            controllerSpeedHz = 10.0,
            speedHistory = hist,
            lastHistoryUptimeSec = 0.0
        )
        assertEquals("D", nbStillWins.snapshot.vehicleGear.label)
        assertEquals(VehicleGearSource.NINEBOT_BLE, nbStillWins.snapshot.vehicleGear.source)

        val ctrlAloneNoGear = TelemetrySourceArbiter.merge(
            baseGpsSnapshot = TelemetrySnapshot(),
            nowUptimeSec = 51.0,
            preferNinebotBLE = true,
            ninebotConnected = false,
            ninebotTelemetry = VehicleBLETelemetry(),
            ninebotSpeedHz = 0.0,
            controllerEnabled = true,
            useControllerSpeed = true,
            controllerConnected = true,
            controllerTelemetry = ExternalControllerTelemetry(gear = 4),
            controllerSpeedHz = 10.0,
            speedHistory = hist,
            lastHistoryUptimeSec = 0.0
        )
        assertFalse(ctrlAloneNoGear.snapshot.vehicleGear.hasData)
        assertEquals(VehicleGearSource.NONE, ctrlAloneNoGear.snapshot.vehicleGear.source)

        // 5. Frame gate wakes immediately and holds full FPS for 0.90s on a parked gear transition
        val gate = DashboardFrameGate(0.5)
        val parkedD = TelemetrySnapshot(speedKmh = 0.0, vehicleGear = VehicleGearReading.fromNinebotRaw(2))
        assertTrue(gate.shouldSend(parkedD, DashboardTheme.CYBER_SPORT, 10.0))
        assertFalse(gate.shouldSend(parkedD, DashboardTheme.CYBER_SPORT, 10.1))
        val parkedX1 = parkedD.copy(vehicleGear = VehicleGearReading.fromNinebotRaw(5))
        assertTrue(gate.shouldSend(parkedX1, DashboardTheme.CYBER_SPORT, 10.15))
        assertTrue(gate.shouldSend(parkedX1, DashboardTheme.CYBER_SPORT, 10.20))
        assertTrue(gate.shouldSend(parkedX1, DashboardTheme.CYBER_SPORT, 10.95))
        assertFalse(gate.shouldSend(parkedX1, DashboardTheme.CYBER_SPORT, 11.10))

        // Gear-cinema themes (`requiresNinebotBLE`, e.g. `GEAR_SHIFT`) hold full FPS across their full 1.18s shift animation (1.25s gate)
        val gearGate = DashboardFrameGate(0.5)
        val parkedGsD = TelemetrySnapshot(speedKmh = 0.0, vehicleGear = VehicleGearReading.fromNinebotRaw(2))
        assertTrue(gearGate.shouldSend(parkedGsD, DashboardTheme.GEAR_SHIFT, 20.0))
        val parkedGsS = parkedGsD.copy(vehicleGear = VehicleGearReading.fromNinebotRaw(3))
        assertTrue(gearGate.shouldSend(parkedGsS, DashboardTheme.GEAR_SHIFT, 20.10))
        assertTrue(gearGate.shouldSend(parkedGsS, DashboardTheme.GEAR_SHIFT, 21.20))
        assertTrue(gearGate.shouldSend(parkedGsS, DashboardTheme.GEAR_SHIFT, 21.33))
        assertFalse(gearGate.shouldSend(parkedGsS, DashboardTheme.GEAR_SHIFT, 21.38))
    }

    @Test
    fun testVehicleGearBLEClientPollingTransitionLogsAndNitroCoexistence() {
        val transport = MockBLETransport()
        val vehicle = MockNinebotV2VehicleResponder(VEC_SN, VEC_BLE_KEY_HEX_16).apply {
            setRegisterUInt16LE(0x01, 0x26, 280)
            setRegisterInt16LE(0x01, 0xBD, 950)
            setRegisterUInt16LE(0x01, 0x09, 5) // X1
            setRegisterUInt16LE(0x01, 0x5E, 80 or (1 shl 8)) // NOS 80% open
            attach(transport)
        }
        val fastTiming = NinebotBLETelemetryClient.TimingConfig(
            authTimeoutSec = 1.0,
            requestTimeoutSec = 0.08,
            pollIntervalSec = 0.01,
            registerCooldownSec = 5.0,
            maxRegisterCooldownSec = 60.0,
            maxConsecutiveTimeouts = 4,
            maxConsecutiveMACErrors = 2,
            reconnectBaseDelaySec = 0.06,
            reconnectMaxDelaySec = 0.12
        )
        val client = NinebotBLETelemetryClient(transport, fastTiming)
        val logs = java.util.Collections.synchronizedList(mutableListOf<String>())
        client.onLog = { logs.add(it) }
        client.setNitroPollingEnabled(true)
        client.setGearPollingMode(NinebotGearPollingMode.FAST)
        client.connect(NinebotBLECredentials(VEC_SN, VEC_BLE_KEY_HEX_16), NinebotVehicleProfile.DEFAULT_TWO_WHEELER)

        val d1 = System.currentTimeMillis() + 2500L
        while (System.currentTimeMillis() < d1) {
            val t = client.telemetry
            if (t.speedKmh != null && t.nosPercent == 80 && t.nosOpen == true && t.gearRaw == 5) break
            Thread.sleep(15)
        }
        assertEquals(5, client.telemetry.gearRaw)
        assertEquals("X1", client.telemetry.gearReading.label)
        assertEquals(80, client.telemetry.nosPercent)
        assertEquals(true, client.telemetry.nosOpen)

        val shiftStartMs = System.currentTimeMillis()
        vehicle.setRegisterUInt16LE(0x01, 0x09, 3)
        val d2 = System.currentTimeMillis() + 1200L
        while (System.currentTimeMillis() < d2 && client.telemetry.gearRaw != 3) {
            Thread.sleep(15)
        }
        assertEquals(3, client.telemetry.gearRaw)
        assertEquals("S", client.telemetry.gearReading.label)

        vehicle.setRegisterUInt16LE(0x01, 0x09, 0)
        val d3 = System.currentTimeMillis() + 1200L
        while (System.currentTimeMillis() < d3 && client.telemetry.gearRaw != 0) {
            Thread.sleep(15)
        }
        val twoShiftsMs = System.currentTimeMillis() - shiftStartMs
        assertEquals(0, client.telemetry.gearRaw)
        assertEquals("A", client.telemetry.gearReading.label)
        assertTrue("Fast gear polling should surface two shifts well under 1000ms, took ${twoShiftsMs}ms", twoShiftsMs < 1000L)
        val speedPolls = vehicle.auditedRequests.count { !it.isHandshake && it.board == 0x01 && it.register == 0x26 }
        val gearPolls = vehicle.auditedRequests.count { !it.isHandshake && it.board == 0x01 && it.register == 0x09 }
        assertTrue(gearPolls >= 3)
        assertTrue("Fast gear polling must never starve live speed polls ($speedPolls vs $gearPolls)", speedPolls > gearPolls)

        val snapshotLogs = synchronized(logs) { logs.toList() }
        assertTrue(snapshotLogs.any { it.contains("原厂档位 (0x01:0x09) 已识别：raw=5 -> X1") })
        assertTrue(snapshotLogs.any { it.contains("原厂档位切换 (0x01:0x09)：raw=5(X1) -> raw=3(S)") })
        assertTrue(snapshotLogs.any { it.contains("原厂档位切换 (0x01:0x09)：raw=3(S) -> raw=0(A)") })

        client.disconnect()
        client.syncBarrier()
        assertNull(client.telemetry.gearRaw)
        client.shutdown()
    }

    @Test
    fun testDz110PMk2GearLabelsAndBLEClientLogs() {
        assertEquals(
            listOf("E", "C", "F", "x1", "x2"),
            listOf(1, 2, 3, 5, 6).map { VehicleGearReading.ninebotLabel(it, usesDz110PMk2GearLabels = true) }
        )
        val transport = MockBLETransport()
        val vehicle = MockNinebotV2VehicleResponder("N4DI0000000000", VEC_BLE_KEY_HEX_16).apply {
            setRegisterUInt16LE(0x01, 0x26, 280)
            setRegisterInt16LE(0x01, 0xBD, 950)
            setRegisterUInt16LE(0x01, 0x09, 5) // x1
            attach(transport)
        }
        val fastTiming = NinebotBLETelemetryClient.TimingConfig(
            authTimeoutSec = 1.0,
            requestTimeoutSec = 0.08,
            pollIntervalSec = 0.01,
            registerCooldownSec = 5.0,
            maxRegisterCooldownSec = 60.0,
            maxConsecutiveTimeouts = 4,
            maxConsecutiveMACErrors = 2,
            reconnectBaseDelaySec = 0.06,
            reconnectMaxDelaySec = 0.12
        )
        val client = NinebotBLETelemetryClient(transport, fastTiming)
        val logs = java.util.Collections.synchronizedList(mutableListOf<String>())
        client.onLog = { logs.add(it) }
        client.setGearPollingMode(NinebotGearPollingMode.FAST)
        client.connect(NinebotBLECredentials("N4DI0000000000", VEC_BLE_KEY_HEX_16), NinebotVehicleProfile.DEFAULT_TWO_WHEELER)

        val d1 = System.currentTimeMillis() + 2500L
        while (System.currentTimeMillis() < d1 && client.telemetry.gearRaw != 5) {
            Thread.sleep(15)
        }
        assertEquals("x1", client.telemetry.gearReading.label)

        vehicle.setRegisterUInt16LE(0x01, 0x09, 3) // F
        val d2 = System.currentTimeMillis() + 1200L
        while (System.currentTimeMillis() < d2 && client.telemetry.gearRaw != 3) {
            Thread.sleep(15)
        }
        assertEquals("F", client.telemetry.gearReading.label)

        vehicle.setRegisterUInt16LE(0x01, 0x09, 2) // C
        val d3 = System.currentTimeMillis() + 1200L
        while (System.currentTimeMillis() < d3 && client.telemetry.gearRaw != 2) {
            Thread.sleep(15)
        }
        assertEquals("C", client.telemetry.gearReading.label)

        val snapshotLogs = synchronized(logs) { logs.toList() }
        assertTrue(snapshotLogs.any { it.contains("原厂档位 (0x01:0x09) 已识别：raw=5 -> x1") })
        assertTrue(snapshotLogs.any { it.contains("原厂档位切换 (0x01:0x09)：raw=5(x1) -> raw=3(F)") })
        assertTrue(snapshotLogs.any { it.contains("原厂档位切换 (0x01:0x09)：raw=3(F) -> raw=2(C)") })

        client.disconnect()
        client.syncBarrier()
        assertNull(client.telemetry.gearRaw)
        client.shutdown()
    }

    @Test
    fun testDemandDrivenGearPollingPolicyZeroReadsWhenOffAndDynamicToggle() {
        // 1. Declarative `usesGear` theme capability contract: only gear-aware themes opt into DIS 0x01:0x09 polling
        assertTrue(DashboardTheme.GEAR_SHIFT.capabilities.usesGear)
        assertTrue(DashboardTheme.GEAR_SHIFT.capabilities.requiresNinebotBLE)
        assertTrue(DashboardTheme.MOTO_SPORT.capabilities.usesGear)
        assertFalse(DashboardTheme.MOTO_SPORT.capabilities.requiresNinebotBLE)
        val gearAwareThemes = setOf(DashboardTheme.GEAR_SHIFT, DashboardTheme.MOTO_SPORT, DashboardTheme.FREEDOM, DashboardTheme.STUDIO_4580012345, DashboardTheme.PAPAYA_720, DashboardTheme.OUT_PROUD, DashboardTheme.SIX_STARS)
        for (theme in DashboardTheme.entries) {
            if (theme !in gearAwareThemes) {
                assertFalse("${theme.rawValue} does not render gear and must stay usesGear=false", theme.capabilities.usesGear)
            }
        }

        // 2. Policy truth table
        val nonGearCaps = DashboardTheme.CYBER_SPORT.capabilities
        val gearBadgeCaps = DashboardTheme.MOTO_SPORT.capabilities
        val gearCinemaCaps = DashboardTheme.GEAR_SHIFT.capabilities

        assertEquals(NinebotGearPollingMode.OFF, NinebotBLETelemetryClient.resolveGearPollingMode(nonGearCaps, false))
        assertEquals(NinebotGearPollingMode.STANDARD, NinebotBLETelemetryClient.resolveGearPollingMode(nonGearCaps, true))
        assertEquals(NinebotGearPollingMode.STANDARD, NinebotBLETelemetryClient.resolveGearPollingMode(gearBadgeCaps, false))
        assertEquals(NinebotGearPollingMode.STANDARD, NinebotBLETelemetryClient.resolveGearPollingMode(gearBadgeCaps, true))
        assertEquals(NinebotGearPollingMode.FAST, NinebotBLETelemetryClient.resolveGearPollingMode(gearCinemaCaps, false))
        assertEquals(NinebotGearPollingMode.FAST, NinebotBLETelemetryClient.resolveGearPollingMode(gearCinemaCaps, true))

        // 3. Default OFF mode MUST send ZERO `0x01:0x09` reads even on a scooter that supports gear
        val transport = MockBLETransport()
        val vehicle = MockNinebotV2VehicleResponder(VEC_SN, VEC_BLE_KEY_HEX_16).apply {
            setRegisterUInt16LE(0x01, 0x26, 220)
            setRegisterInt16LE(0x01, 0xBD, 650)
            setRegisterUInt16LE(0x01, 0xB5, 88)
            setRegisterUInt16LE(0x01, 0x09, 3) // S
            attach(transport)
        }
        val fastTiming = NinebotBLETelemetryClient.TimingConfig(
            authTimeoutSec = 1.0,
            requestTimeoutSec = 0.08,
            pollIntervalSec = 0.008,
            registerCooldownSec = 5.0,
            maxRegisterCooldownSec = 60.0,
            maxConsecutiveTimeouts = 4,
            maxConsecutiveMACErrors = 2,
            reconnectBaseDelaySec = 0.06,
            reconnectMaxDelaySec = 0.12
        )
        val client = NinebotBLETelemetryClient(transport, fastTiming)
        client.connect(NinebotBLECredentials(VEC_SN, VEC_BLE_KEY_HEX_16), NinebotVehicleProfile.DEFAULT_TWO_WHEELER)

        val dOff = System.currentTimeMillis() + 2000L
        while (System.currentTimeMillis() < dOff && client.readStats.first < 20) {
            Thread.sleep(15)
        }
        assertTrue(client.readStats.first >= 20)
        val gearPollsWhileOff = vehicle.auditedRequests.count { !it.isHandshake && it.board == 0x01 && it.register == 0x09 }
        assertEquals("Default OFF mode must emit ZERO 0x01:0x09 gear reads", 0, gearPollsWhileOff)
        assertNull(client.telemetry.gearRaw)

        // 4. Mid-session switch OFF -> FAST immediately reads gear
        client.setGearPollingMode(NinebotGearPollingMode.FAST)
        val dFast = System.currentTimeMillis() + 1000L
        while (System.currentTimeMillis() < dFast && client.telemetry.gearRaw != 3) {
            Thread.sleep(15)
        }
        assertEquals(3, client.telemetry.gearRaw)
        assertEquals("S", client.telemetry.gearReading.label)

        // 5. Switching back FAST -> OFF immediately clears cached gear AND stops future `0x01:0x09` reads
        client.setGearPollingMode(NinebotGearPollingMode.OFF)
        client.syncBarrier()
        assertNull(client.telemetry.gearRaw)
        val countRightAfterOff = vehicle.auditedRequests.count { !it.isHandshake && it.board == 0x01 && it.register == 0x09 }
        val readsBefore = client.readStats.first
        val dQuiet = System.currentTimeMillis() + 1500L
        while (System.currentTimeMillis() < dQuiet && (client.readStats.first - readsBefore) < 16) {
            Thread.sleep(15)
        }
        val countLaterAfterOff = vehicle.auditedRequests.count { !it.isHandshake && it.board == 0x01 && it.register == 0x09 }
        assertEquals(0, countLaterAfterOff - countRightAfterOff)
        assertNull(client.telemetry.gearRaw)

        client.disconnect()
        client.syncBarrier()
        client.shutdown()
    }

    @Test
    fun customWallpaperCapabilityMatrixConfigClampingAndFrameGate() {
        val expectedSupported = setOf(
            DashboardTheme.APEX_DIAL,
            DashboardTheme.BLADE_SPORT,
            DashboardTheme.CYBER_SPORT,
            DashboardTheme.HYPERDRIVE,
            DashboardTheme.KINETIK_RACE,
            DashboardTheme.MOTO_SPORT,
            DashboardTheme.NAV_HUD,
            DashboardTheme.TRACK_PRO,
            DashboardTheme.VIRTUAL_COCKPIT
        )
        val actualSupported = DashboardTheme.entries
            .filter { it.capabilities.supportsCustomWallpaper }
            .toSet()
        assertEquals(expectedSupported, actualSupported)
        for (theme in actualSupported) {
            assertFalse(theme.isLightAppearance)
            assertFalse(theme.capabilities.usesFullScreenMap)
        }

        val clamped = CustomWallpaperConfig(
            isEnabled = true,
            zoom = 9.0,
            offsetX = -3.0,
            offsetY = Double.NaN,
            dimStrength = -0.25,
            dynamicRidingVeil = true,
            imageLuminance = 2.0,
            revision = -2
        ).clamped()
        assertEquals(CustomWallpaperConfig.MAX_ZOOM, clamped.zoom, 1e-6)
        assertEquals(-1.0, clamped.offsetX, 1e-6)
        assertEquals(0.0, clamped.offsetY, 1e-6)
        assertEquals(CustomWallpaperConfig.MIN_DIM_STRENGTH, clamped.dimStrength, 1e-6)
        assertEquals(0.0, CustomWallpaperConfig.MIN_DIM_STRENGTH, 1e-6)
        assertEquals(0.0, CustomWallpaperConfig(dimStrength = 0.0).clamped().dimStrength, 1e-6)
        assertEquals(1.0, clamped.imageLuminance, 1e-6)
        assertEquals(0, clamped.revision)

        val gate = DashboardFrameGate(idleKeepaliveInterval = 0.5)
        var wpSnap = TelemetrySnapshot(
            speedKmh = 0.0,
            wallpaper = WallpaperPresentation(
                hasWallpaper = true,
                dimStrength = 0.55,
                dynamicRidingVeil = true,
                imageLuminance = 0.5,
                revision = 1
            )
        )
        assertTrue(gate.shouldSend(wpSnap, DashboardTheme.CYBER_SPORT, uptime = 10.0))
        assertFalse(gate.shouldSend(wpSnap, DashboardTheme.CYBER_SPORT, uptime = 10.1))
        wpSnap = wpSnap.copy(wallpaper = wpSnap.wallpaper.copy(revision = 2))
        assertTrue(gate.shouldSend(wpSnap, DashboardTheme.CYBER_SPORT, uptime = 10.12))

        wpSnap = wpSnap.copy(speedKmh = 20.0)
        assertTrue(gate.shouldSend(wpSnap, DashboardTheme.CYBER_SPORT, uptime = 11.0))
        wpSnap = wpSnap.copy(speedKmh = 0.0)
        assertTrue(gate.shouldSend(wpSnap, DashboardTheme.CYBER_SPORT, uptime = 12.0))
        assertTrue(gate.shouldSend(wpSnap, DashboardTheme.CYBER_SPORT, uptime = 12.1))
        assertTrue(gate.shouldSend(wpSnap, DashboardTheme.CYBER_SPORT, uptime = 15.0))
        assertFalse(gate.shouldSend(wpSnap, DashboardTheme.CYBER_SPORT, uptime = 15.1))
    }
}
