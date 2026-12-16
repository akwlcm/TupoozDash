// Copyright (c) 2026 chang797 <https://github.com/chang797>
// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core

import com.zyfzsi.ninebotdash.core.ble.AccessoryScanResults
import com.zyfzsi.ninebotdash.core.ble.BLEDiscoveredDevice
import com.zyfzsi.ninebotdash.core.ble.NinebotBLEAdvertisement
import com.zyfzsi.ninebotdash.core.ble.NinebotNUSConstants
import com.zyfzsi.ninebotdash.core.ble.VehicleBLETelemetry
import com.zyfzsi.ninebotdash.core.bms.BMSDriverRegistry
import com.zyfzsi.ninebotdash.core.bms.BMSKind
import com.zyfzsi.ninebotdash.core.controller.APTBLEConstants
import com.zyfzsi.ninebotdash.core.controller.APTControllerDriver
import com.zyfzsi.ninebotdash.core.controller.AUSIBLEConstants
import com.zyfzsi.ninebotdash.core.controller.AUSIChecksum
import com.zyfzsi.ninebotdash.core.controller.AUSIControllerDriver
import com.zyfzsi.ninebotdash.core.controller.ControllerDecodeResult
import com.zyfzsi.ninebotdash.core.controller.ExternalControllerBLEClient
import com.zyfzsi.ninebotdash.core.controller.ExternalControllerConfig
import com.zyfzsi.ninebotdash.core.controller.ExternalControllerKind
import com.zyfzsi.ninebotdash.core.controller.ExternalControllerRegistry
import com.zyfzsi.ninebotdash.core.controller.ExternalControllerTelemetry
import com.zyfzsi.ninebotdash.core.controller.MockAPTFrameBuilder
import com.zyfzsi.ninebotdash.core.controller.MockAUSIFrameBuilder
import com.zyfzsi.ninebotdash.core.controller.MockControllerBLETransport
import com.zyfzsi.ninebotdash.core.controller.MockSPDFrameBuilder
import com.zyfzsi.ninebotdash.core.controller.MockSuniuFrameBuilder
import com.zyfzsi.ninebotdash.core.controller.SPDBLEConstants
import com.zyfzsi.ninebotdash.core.controller.SPDChecksum
import com.zyfzsi.ninebotdash.core.controller.FarDriverControllerDriver
import com.zyfzsi.ninebotdash.core.controller.MockYanxinFrameBuilder
import com.zyfzsi.ninebotdash.core.controller.SPDControllerDriver
import com.zyfzsi.ninebotdash.core.controller.YanxinBLEConstants
import com.zyfzsi.ninebotdash.core.controller.YanxinChecksum
import com.zyfzsi.ninebotdash.core.controller.YanxinControllerDriver
import com.zyfzsi.ninebotdash.core.controller.SuniuBLEConstants
import com.zyfzsi.ninebotdash.core.controller.SuniuControllerDriver
import com.zyfzsi.ninebotdash.core.controller.TelemetrySourceArbiter
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySnapshot
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySource
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AccessoryScanTest {
    private fun device(
        id: String,
        name: String,
        rssi: Int = -68,
        source: BLEDiscoveredDevice.NameSource = BLEDiscoveredDevice.NameSource.ADVERTISED,
        services: List<String> = emptyList(),
        manufacturers: List<Int> = emptyList()
    ) = BLEDiscoveredDevice(
        id = id,
        name = name,
        rssi = rssi,
        advertisesNUS = false,
        advertisedServiceUUIDs = services,
        manufacturerIds = manufacturers,
        nameSource = source
    )

    @Test
    fun splitBmsAdvertisementsKeepRowsAndIdentity() {
        val scan = AccessoryScanResults { BMSDriverRegistry.inferKind(it) != null }
        scan.record(device("a", "未命名", rssi = 127, source = BLEDiscoveredDevice.NameSource.PLACEHOLDER))
        scan.record(device("b", "ANT-BLE-01"))
        scan.record(device("unrelated", "Headphones"))
        assertEquals(listOf("b"), scan.matchingDevices.map { it.id })

        scan.record(device("a", "BT05", rssi = 0, source = BLEDiscoveredDevice.NameSource.CACHED))
        scan.record(device("a", "ANT-BLE-01", services = listOf("FFE0")))
        scan.record(device("a", "未命名", rssi = -50, source = BLEDiscoveredDevice.NameSource.PLACEHOLDER, manufacturers = listOf(0x1234)))
        scan.record(device("b", "ANT-BLE-01", rssi = -92))

        assertEquals(listOf("a", "b", "unrelated"), scan.devices.map { it.id })
        assertEquals(listOf("b", "a"), scan.matchingDevices.map { it.id })
        assertEquals("ANT-BLE-01", scan.devices.first().name)
        assertEquals(listOf("FFE0"), scan.devices.first().advertisedServiceUUIDs)
        assertEquals(listOf(0x1234), scan.devices.first().manufacturerIds)
    }

    @Test
    fun smallSignalChangesAndMissingRssiDoNotRefreshList() {
        val scan = AccessoryScanResults()
        assertTrue(scan.record(device("a", "BT05", rssi = 0, source = BLEDiscoveredDevice.NameSource.CACHED)))
        assertTrue(scan.record(device("a", "BT05", rssi = -62)))
        for (rssi in listOf(-63, -59, 0, 127, -62)) {
            assertFalse(scan.record(device("a", "BT05", rssi = rssi)))
        }
        assertTrue(scan.record(device("a", "BT05", rssi = -77)))
        assertEquals(listOf(-77), scan.devices.map { it.rssi })
    }

    @Test
    fun provisionalFfe0MatchIsPrunedWhenScanResponseRevealsExcludedDevice() {
        val scan = AccessoryScanResults { ExternalControllerRegistry.matchedKind(it) != null }
        scan.record(device("led", "Controller BLE", rssi = -64, source = BLEDiscoveredDevice.NameSource.PLACEHOLDER, services = listOf("FFE0")))
        scan.record(device("apt", "外接控制器 (系统已连)", rssi = 0, source = BLEDiscoveredDevice.NameSource.PLACEHOLDER, services = listOf("FFE0")))
        assertEquals(listOf("led", "apt"), scan.matchingDevices.map { it.id })

        scan.record(device("led", "LEDDMX-01", rssi = -63, source = BLEDiscoveredDevice.NameSource.ADVERTISED))
        scan.record(device("apt", "APT-F750", rssi = -58, source = BLEDiscoveredDevice.NameSource.ADVERTISED))
        assertEquals(listOf("led", "apt"), scan.devices.map { it.id })
        assertEquals(listOf("apt"), scan.matchingDevices.map { it.id })
        assertEquals("APT 控制器", ExternalControllerRegistry.scannerBadgeText(scan.matchingDevices.single()))
    }

    @Test
    fun controllerNamesWithExplicitProtocolAndGenericRetailNames() {
        assertEquals(ExternalControllerKind.APT_A8, ExternalControllerRegistry.matchedKind(device("a", "APTA8-F400")))
        assertEquals(ExternalControllerKind.APT_A8, ExternalControllerRegistry.matchedKind(device("a2", "APTNeoPolo")))
        assertEquals(ExternalControllerKind.APT_LEGACY, ExternalControllerRegistry.matchedKind(device("a3", "AP-T400")))
        assertEquals(ExternalControllerKind.APT_AUSI, ExternalControllerRegistry.matchedKind(device("b", "aptAUSI_01")))
        assertEquals(ExternalControllerKind.AUSI, ExternalControllerRegistry.matchedKind(device("b2", "AUSI-P400")))
        assertEquals(ExternalControllerKind.AUSI, ExternalControllerRegistry.matchedKind(device("b3", "AI-720")))
        assertEquals(ExternalControllerKind.AUSI, ExternalControllerRegistry.matchedKind(device("b4", "AI7260")))
        assertEquals(ExternalControllerKind.SUNIU, ExternalControllerRegistry.matchedKind(device("sn1", "SUNIU-72100")))
        assertEquals(ExternalControllerKind.SUNIU, ExternalControllerRegistry.matchedKind(device("sn2", "速牛_F120")))
        assertEquals(ExternalControllerKind.SPD, ExternalControllerRegistry.matchedKind(device("sp1", "HW_72150A")))
        assertEquals(ExternalControllerKind.SPD, ExternalControllerRegistry.matchedKind(device("sp2", "SPD-72100")))
        assertEquals(
            ExternalControllerKind.SPD,
            ExternalControllerRegistry.matchedKind(
                device("sp3", "未命名", source = BLEDiscoveredDevice.NameSource.PLACEHOLDER, services = listOf("F1F0"))
            )
        )
        assertNull(ExternalControllerRegistry.matchedKind(device("sp4", "HIGH_SPEED_BLE")))
        assertNull(ExternalControllerRegistry.matchedKind(device("sp5", "HUAWEI-Watch")))
        assertNull(ExternalControllerRegistry.matchedKind(device("b5", "AIMA-EBike")))
        assertNull(ExternalControllerRegistry.matchedKind(device("b6", "AirPods Pro")))
        assertNull(APTControllerDriver.explicitVariant("APT-F400"))
        assertEquals("APT 控制器", ExternalControllerRegistry.scannerBadgeText(device("c", "APT-F400")))
        assertEquals("AUSI 控制器", ExternalControllerRegistry.scannerBadgeText(device("c2", "AUSI-W500")))
        assertEquals("速牛控制器", ExternalControllerRegistry.scannerBadgeText(device("c3", "SUNIU-72100")))
        assertEquals("SPD 控制器", ExternalControllerRegistry.scannerBadgeText(device("c4", "HW_SPD72")))
        assertNull(ExternalControllerRegistry.matchedKind(device("d", "USB Adapter A8")))

        val retail = device("e", "APT-F750")
        assertEquals(
            ExternalControllerKind.APT_AUTO,
            ExternalControllerRegistry.selectionKind(retail, ExternalControllerKind.FARDRIVER)
        )
        assertEquals(
            ExternalControllerKind.APT_AUSI,
            ExternalControllerRegistry.selectionKind(retail, ExternalControllerKind.APT_AUSI)
        )
        assertEquals(
            ExternalControllerKind.APT_A8,
            ExternalControllerRegistry.selectionKind(device("f", "APTA8-F300"), ExternalControllerKind.APT_AUTO)
        )
        assertEquals(
            ExternalControllerKind.SUNIU,
            ExternalControllerRegistry.selectionKind(device("h", "SUNIU-84"), ExternalControllerKind.FARDRIVER)
        )
        assertEquals(
            ExternalControllerKind.SPD,
            ExternalControllerRegistry.selectionKind(device("i", "HW_84200"), ExternalControllerKind.FARDRIVER)
        )
    }

    @Test
    fun automaticAptWaitsForLiveDataAndAcceptsLateSplitA8() {
        val cfg = ExternalControllerConfig(enabled = true, kind = ExternalControllerKind.APT_AUTO, wheelCircumferenceMeters = 1.5)
        val driver = ExternalControllerRegistry.makeDriver(ExternalControllerKind.APT_AUTO)
        var telemetry = ExternalControllerTelemetry()
        val nowMs = 100_000L

        fun next(timeSec: Double): ByteArray? =
            driver.nextReadOnlyFrames(
                uptimeSec = timeSec,
                connectedAtUptimeSec = 10.0,
                lastValidFrameUptimeSec = null,
                lastWriteUptimeSec = null,
                currentTelemetry = telemetry,
                config = cfg
            ).frames.firstOrNull()?.data

        val initial = driver.initialReadOnlyFrames(cfg)
        assertArrayEquals(APTBLEConstants.A8_INIT_PACKET, initial.first().data)
        assertArrayEquals(APTBLEConstants.A8_REALTIME_PACKET, initial.last().data)
        val echo = driver.ingestNotification(APTBLEConstants.A8_INIT_PACKET, telemetry, cfg, nowMs, 11.0)
        telemetry = echo.telemetry
        assertFalse(echo.speedUpdated)
        assertNull(telemetry.speedKmh)
        assertArrayEquals(APTBLEConstants.A8_INIT_PACKET, next(11.5))
        assertArrayEquals(APTBLEConstants.A8_REALTIME_PACKET, next(12.0))

        val frame = MockAPTFrameBuilder.buildA8BinaryRealtimeFrame(
            prefixBytes = byteArrayOf(0x24, 0x01, 0x1B),
            voltageVolts = 72.0,
            busCurrentAmps = 3.0,
            rpm = 400,
            mosTempC = 30,
            motorTempC = 40,
            phasePeakAmps = 8.0
        )
        telemetry = driver.ingestNotification(frame.copyOfRange(0, 12), telemetry, cfg, nowMs, 12.3).telemetry
        assertArrayEquals(APTBLEConstants.CMD_REALTIME_V5, next(12.5))

        val received = driver.ingestNotification(frame.copyOfRange(12, frame.size), telemetry, cfg, nowMs, 12.6)
        telemetry = received.telemetry
        assertTrue(received.speedUpdated)
        assertEquals(36.0, telemetry.speedKmh ?: -1.0, 0.01)
        assertTrue(telemetry.detectedProtocolLabel?.contains("A8") == true)
        assertArrayEquals(APTBLEConstants.A8_REALTIME_PACKET, next(20.0))
    }

    @Test
    fun automaticAptTriesEachBinaryQueryAndRepeatsAfterWriteModeChange() {
        val cfg = ExternalControllerConfig(enabled = true, kind = ExternalControllerKind.APT_AUTO)
        val queries = listOf(
            APTBLEConstants.CMD_REALTIME_V5,
            APTBLEConstants.CMD_REALTIME_V6,
            APTBLEConstants.CMD_REALTIME_AUSI
        )
        val sample = MockAPTFrameBuilder.buildLegacyRealtimeFrame(
            voltageVolts = 72.0,
            busCurrentAmps = 3.0,
            rpm = 400,
            mosTempC = 30,
            motorTempC = 40
        )

        for (target in queries.indices) {
            val driver = APTControllerDriver(ExternalControllerKind.APT_AUTO)
            var telemetry = ExternalControllerTelemetry()
            fun next(timeSec: Double): ByteArray? =
                driver.nextReadOnlyFrames(
                    uptimeSec = timeSec,
                    connectedAtUptimeSec = 10.0,
                    lastValidFrameUptimeSec = null,
                    lastWriteUptimeSec = null,
                    currentTelemetry = telemetry,
                    config = cfg
                ).frames.firstOrNull()?.data

            for (index in 0..target) {
                assertArrayEquals(queries[index], next(12.5 + index * 1.9))
            }
            val nowMs = 200_000L
            val receivedAt = 12.6 + target * 1.9
            repeat(3) {
                val warmup = driver.ingestNotification(sample, telemetry, cfg, nowMs, receivedAt)
                telemetry = warmup.telemetry
                assertFalse(warmup.speedUpdated)
            }
            val live = driver.ingestNotification(sample, telemetry, cfg, nowMs, receivedAt)
            telemetry = live.telemetry
            assertTrue(live.speedUpdated)
            assertEquals(400 * cfg.wheelCircumferenceMeters * 0.06, telemetry.speedKmh ?: -1.0, 0.01)
            assertArrayEquals(queries[target], next(21.0))

            driver.reset()
            assertArrayEquals(APTBLEConstants.A8_INIT_PACKET, driver.initialReadOnlyFrames(cfg).first().data)
            assertArrayEquals(queries.first(), next(23.5))

            driver.onWriteModeFlipped(24.0)
            assertArrayEquals(APTBLEConstants.A8_INIT_PACKET, driver.initialReadOnlyFrames(cfg).first().data)
            assertArrayEquals(APTBLEConstants.A8_REALTIME_PACKET, next(25.0))
            assertArrayEquals(queries.first(), next(26.5))
            assertTrue(driver.minimumWriteModeProbeSec > 2.4 + 3.0 * 1.8)
        }
    }

    @Test
    fun controllerSpeedReachesDashboardAndExpiresAtSixSeconds() {
        val config = ExternalControllerConfig(
            enabled = true,
            kind = ExternalControllerKind.APT_LEGACY,
            wheelCircumferenceMeters = 1.5,
            gearRatio = 2.0,
            speedCalibrationFactor = 1.0
        )
        val driver = APTControllerDriver(ExternalControllerKind.APT_LEGACY)
        var telemetry = ExternalControllerTelemetry()
        val nowMs = 100_000L

        fun feed(rpm: Int, uptimeSec: Double) {
            val frame = MockAPTFrameBuilder.buildLegacyRealtimeFrame(
                voltageVolts = 72.0,
                busCurrentAmps = 2.0,
                rpm = rpm,
                mosTempC = 30,
                motorTempC = 32
            )
            telemetry = driver.ingestNotification(frame, telemetry, config, nowMs, uptimeSec).telemetry
        }

        fun snapshot(uptimeSec: Double, useSpeed: Boolean = true): TelemetrySnapshot {
            val history = ArrayList<Double>()
            return TelemetrySourceArbiter.merge(
                baseGpsSnapshot = TelemetrySnapshot(speedKmh = 9.0, telemetrySource = TelemetrySource.GPS_IMU),
                nowUptimeSec = uptimeSec,
                nowWallMs = nowMs,
                preferNinebotBLE = false,
                ninebotConnected = false,
                ninebotTelemetry = VehicleBLETelemetry(),
                ninebotSpeedHz = 0.0,
                controllerEnabled = true,
                useControllerSpeed = useSpeed,
                controllerConnected = true,
                controllerTelemetry = telemetry,
                controllerSpeedHz = 5.0,
                speedHistory = history,
                lastHistoryUptimeSec = 0.0
            ).snapshot
        }

        for (second in 1..4) feed(rpm = 600, uptimeSec = second.toDouble())
        val moving = snapshot(5.0)
        assertEquals(TelemetrySource.EXTERNAL_CONTROLLER, moving.telemetrySource)
        assertEquals(27.0, moving.speedKmh, 0.01)
        val fresh = telemetry.freshSpeedKmh(5.0, nowMs)
        assertNotNull(fresh)
        assertEquals(moving.speedKmh, fresh!!, 0.01)
        assertEquals(TelemetrySource.GPS_IMU, snapshot(5.0, useSpeed = false).telemetrySource)

        feed(rpm = 0, uptimeSec = 6.0)
        assertEquals(TelemetrySource.EXTERNAL_CONTROLLER, snapshot(11.9).telemetrySource)
        assertEquals(0.0, telemetry.freshSpeedKmh(11.9, nowMs) ?: -1.0, 0.001)
        assertNull(telemetry.freshSpeedKmh(12.0, nowMs))
        assertEquals(TelemetrySource.GPS_IMU, snapshot(12.0).telemetrySource)
        assertEquals(9.0, snapshot(12.0).speedKmh, 0.01)
    }

    @Test
    fun connectedCallbackReportsRawDeviceNameAndStandbyWakeResetsAptAutoProbe() {
        val transport = MockControllerBLETransport()
        transport.simulatedDeviceName = ""
        transport.simulatedDeviceID = "AA:BB:CC:DD:EE:FF"
        var fakeNow = 10.0
        val client = ExternalControllerBLEClient(
            transport = transport,
            timing = ExternalControllerBLEClient.TimingConfig(
                staleFrameTimeoutSec = 5.0,
                watchdogTickSec = 10.0,
                writeModeFlipTimeoutSec = 3.6
            ),
            clockSec = { fakeNow }
        )
        var reportedName: String? = null
        client.onConnectedDeviceUpdated = { name, _ -> reportedName = name }

        val cfg = ExternalControllerConfig(
            enabled = true,
            kind = ExternalControllerKind.APT_AUTO,
            preferredDeviceID = "AA:BB:CC:DD:EE:FF"
        )
        client.connect(cfg)
        client.syncBarrier()
        client.syncBarrier()

        assertEquals("", reportedName)
        assertArrayEquals(APTBLEConstants.A8_INIT_PACKET, transport.writtenFrames.first())

        client.setBackgroundStandbyMode(true)
        client.syncBarrier()
        transport.clearRecordedWrites()
        fakeNow = 50.0
        client.setBackgroundStandbyMode(false)
        client.syncBarrier()
        assertArrayEquals(APTBLEConstants.A8_INIT_PACKET, transport.writtenFrames.first())
        client.shutdown()
    }

    @Test
    fun ausiHandshakeHeartbeatFramingAndFragmentReassembly() {
        assertTrue(AUSIChecksum.isValidFrame(AUSIBLEConstants.HANDSHAKE_PACKET))
        assertEquals(
            0x3883,
            AUSIChecksum.crc16Modbus(
                byteArrayOf(0x0C, 0x00, 0x31, 0x01, 0x1F, 0x01, 0x41, 0x55, 0x02, 0x00, 0x07)
            )
        )
        assertArrayEquals(AUSIBLEConstants.ZERO_SEQ_HEARTBEAT_PACKET, AUSIChecksum.makeHeartbeatPacket(seq = 0, ack = 0))

        val cfg = ExternalControllerConfig(
            enabled = true,
            kind = ExternalControllerKind.AUSI,
            wheelCircumferenceMeters = 1.50
        )
        val driver = AUSIControllerDriver()
        var tel = ExternalControllerTelemetry()
        assertArrayEquals(AUSIBLEConstants.HANDSHAKE_PACKET, driver.initialReadOnlyFrames(cfg).first().data)
        assertTrue(driver.nextReadOnlyFrames(10.15, 10.0, null, 10.0, tel, cfg).frames.isEmpty())

        val hb1 = driver.nextReadOnlyFrames(10.21, 10.0, null, 10.0, tel, cfg).frames.first().data
        assertArrayEquals(AUSIChecksum.makeHeartbeatPacket(seq = 1, ack = 0), hb1)
        val hb2 = driver.nextReadOnlyFrames(10.34, 10.0, null, 10.21, tel, cfg).frames.first().data
        assertArrayEquals(AUSIChecksum.makeHeartbeatPacket(seq = 2, ack = 1), hb2)

        val retry = driver.nextReadOnlyFrames(12.05, 10.0, null, 11.90, tel, cfg).frames.first().data
        assertArrayEquals(AUSIBLEConstants.HANDSHAKE_PACKET, retry)
        assertTrue(driver.nextReadOnlyFrames(12.18, 10.0, null, 12.05, tel, cfg).frames.isEmpty())

        val frags = MockAUSIFrameBuilder.buildFragmentedRealtimeFrames(
            faultState = (1L shl 3) or (1L shl 17),
            voltageVolts = 72.0,
            busCurrentAmps = -12.5,
            rpm = -800,
            phaseCurrentAmps = 65.0,
            mosTempC = 41.2,
            motorTempC = 53.8,
            gear = 3,
            brake = true
        )
        assertEquals(3, frags.size)
        assertEquals(0x33, frags[0][3].toInt() and 0xFF)
        assertEquals(0x33, frags[1][3].toInt() and 0xFF)
        assertEquals(0x31, frags[2][3].toInt() and 0xFF)

        val nowMs = 100_000L
        val orphanRes = driver.ingestNotification(frags[1], tel, cfg, nowMs, 12.30)
        assertFalse(orphanRes.speedUpdated)
        assertNull(orphanRes.telemetry.speedKmh)

        val ack = MockAUSIFrameBuilder.buildHandshakeAckFrame()
        val garbage = byteArrayOf(0xAA.toByte(), 0x02, 0xFF.toByte())
        val stream = garbage + ack + frags[0] + frags[1] + frags[2]
        var idx = 0
        var lastRes: ControllerDecodeResult? = null
        while (idx < stream.size) {
            val end = minOf(stream.size, idx + 7)
            val res = driver.ingestNotification(stream.copyOfRange(idx, end), tel, cfg, nowMs, 12.40)
            tel = res.telemetry
            if (res.speedUpdated) lastRes = res
            idx = end
        }

        assertNotNull(lastRes)
        assertEquals(72.0, tel.packVoltageVolts ?: 0.0, 0.01)
        assertEquals(-12.5, tel.lineCurrentAmps ?: 0.0, 0.01)
        assertEquals(-900.0, tel.powerWatts ?: 0.0, 0.1)
        assertEquals(-900.0, tel.peakRegenWatts, 0.1)
        assertEquals(72.0, tel.speedKmh ?: 0.0, 0.01)
        assertEquals(41, tel.controllerTempC)
        assertEquals(54, tel.motorTempC)
        assertEquals(65.0, tel.phaseACurrentAmps ?: 0.0, 0.1)
        assertEquals(3, tel.gear)
        assertEquals(true, tel.brakeActive)
        assertTrue((tel.faultFlags ?: 0) != 0)
    }

    @Test
    fun suniuStartupMultiRatePollingAndBigEndianTelemetryDecode() {
        assertArrayEquals(byteArrayOf(0x28, 0x01, 0xD0.toByte(), 0xD1.toByte(), 0x29), SuniuBLEConstants.CMD_CONNECT)
        assertArrayEquals(byteArrayOf(0x28, 0x02, 0xD3.toByte(), 0xF0.toByte(), 0x21, 0x29), SuniuBLEConstants.CMD_FAULTS)
        assertArrayEquals(byteArrayOf(0x28, 0x02, 0xD3.toByte(), 0xF1.toByte(), 0x20, 0x29), SuniuBLEConstants.CMD_FUNC_GEAR)
        assertArrayEquals(byteArrayOf(0x28, 0x02, 0xD3.toByte(), 0xF3.toByte(), 0x22, 0x29), SuniuBLEConstants.CMD_RUN_REALTIME)

        val cfg = ExternalControllerConfig(
            enabled = true,
            kind = ExternalControllerKind.SUNIU,
            wheelCircumferenceMeters = 1.50
        )
        val driver = SuniuControllerDriver()
        var tel = ExternalControllerTelemetry()

        val initFrames = driver.initialReadOnlyFrames(cfg)
        assertEquals(3, initFrames.size)
        assertArrayEquals(SuniuBLEConstants.CMD_CONNECT, initFrames[0].data)
        assertArrayEquals(SuniuBLEConstants.CMD_RUN_REALTIME, initFrames[1].data)
        assertArrayEquals(SuniuBLEConstants.CMD_FAULTS, initFrames[2].data)

        val p1 = driver.nextReadOnlyFrames(10.10, 10.0, null, 10.0, tel, cfg)
        assertArrayEquals(SuniuBLEConstants.CMD_RUN_REALTIME, p1.frames.first().data)
        val p2 = driver.nextReadOnlyFrames(10.13, 10.0, null, 10.10, tel, cfg)
        assertArrayEquals(SuniuBLEConstants.CMD_FUNC_GEAR, p2.frames.first().data)
        val p3 = driver.nextReadOnlyFrames(10.31, 10.0, null, 10.25, tel, cfg)
        assertArrayEquals(SuniuBLEConstants.CMD_CONNECT, p3.frames.first().data)

        val f0 = MockSuniuFrameBuilder.buildFaultReply(b1 = 0x02, b2 = 0x40, b3 = 0x00, b4 = 0x00)
        val f1 = MockSuniuFrameBuilder.buildFuncGearReply(gearIndex = 2)
        val f3 = MockSuniuFrameBuilder.buildRunRealtimeReply(
            voltageVolts = 76.5,
            busCurrentAmps = -4.0,
            phaseCurrentAmps = 4.0, // +40 = 0x0028 (embedded head byte)
            mosTempC = 4.1,         // +41 = 0x0029 (embedded tail byte)
            motorTempC = 52.3,
            rpm = -600
        )
        val wire = byteArrayOf(0x28, 0xFF.toByte(), 0x00) + f0 + f1 + f3
        val nowMs = 100_000L
        var idx = 0
        var gotSpeed = false
        while (idx < wire.size) {
            val end = minOf(wire.size, idx + 9)
            val res = driver.ingestNotification(wire.copyOfRange(idx, end), tel, cfg, nowMs, 10.5)
            tel = res.telemetry
            gotSpeed = gotSpeed || res.speedUpdated
            idx = end
        }
        assertTrue(gotSpeed)
        assertEquals(76.5, tel.packVoltageVolts ?: 0.0, 0.05)
        assertEquals(-4.0, tel.lineCurrentAmps ?: 0.0, 0.05)
        assertEquals(-306.0, tel.powerWatts ?: 0.0, 0.5)
        assertEquals(4.0, tel.phaseACurrentAmps ?: 0.0, 0.05)
        assertEquals(4, tel.controllerTempC)
        assertEquals(52, tel.motorTempC)
        assertEquals(54.0, tel.speedKmh ?: 0.0, 0.02)
        assertEquals(3, tel.gear)
        assertEquals(true, tel.brakeActive)
        assertTrue((tel.faultFlags ?: 0) != 0)
    }

    @Test
    fun spdProtocolCrc16InterleavedPollingAndChunkedDecode() {
        assertTrue(
            SPDChecksum.isValidReplyFrame(
                byteArrayOf(0x0A, 0x55, 0x10, 0x05, 0x01, 0x01, 0xD4.toByte(), 0xB5.toByte())
            )
        )
        assertTrue(
            SPDChecksum.isValidReplyFrame(
                byteArrayOf(0x0A, 0x55, 0x10, 0x0C, 0x01, 0x00, 0xC5.toByte(), 0x77)
            )
        )
        assertArrayEquals(byteArrayOf(0x0A, 0x55, 0x01, 0x01, 0x02, 0x01, 0x06, 0x38, 0x6E), SPDBLEConstants.CMD_REALTIME_CORE)
        assertArrayEquals(byteArrayOf(0x0A, 0x55, 0x01, 0x01, 0x02, 0x07, 0x03, 0xFB.toByte(), 0xCD.toByte()), SPDBLEConstants.CMD_REALTIME_FAULT_TEMP)
        assertArrayEquals(byteArrayOf(0x0A, 0x55, 0x01, 0x01, 0x02, 0x0C, 0x03, 0xFC.toByte(), 0xFD.toByte()), SPDBLEConstants.CMD_REALTIME_STATUS_GEAR)
        assertArrayEquals(byteArrayOf(0x0A, 0x55, 0x01, 0x06, 0x0C, 0x01, 0x25, 0x19), SPDBLEConstants.CMD_INFO_MODEL)
        assertArrayEquals(byteArrayOf(0x0A, 0x55, 0x01, 0x06, 0x08, 0x04, 0xE7.toByte(), 0xDA.toByte()), SPDBLEConstants.CMD_INFO_SOFT_VERSION)

        val cfg = ExternalControllerConfig(
            enabled = true,
            kind = ExternalControllerKind.SPD,
            wheelCircumferenceMeters = 1.50,
            speedCalibrationFactor = 1.0
        )
        val driver = SPDControllerDriver()
        var tel = ExternalControllerTelemetry()

        val initFrames = driver.initialReadOnlyFrames(cfg)
        assertEquals(3, initFrames.size)
        assertArrayEquals(SPDBLEConstants.CMD_INFO_MODEL, initFrames[0].data)
        assertArrayEquals(SPDBLEConstants.CMD_INFO_SOFT_VERSION, initFrames[1].data)
        assertArrayEquals(SPDBLEConstants.CMD_REALTIME_CORE, initFrames[2].data)

        assertTrue(driver.nextReadOnlyFrames(10.15, 10.0, null, 10.0, tel, cfg).frames.isEmpty())
        val r0 = driver.nextReadOnlyFrames(10.30, 10.0, null, 10.10, tel, cfg).frames.first().data
        val r1 = driver.nextReadOnlyFrames(10.42, 10.0, null, 10.30, tel, cfg).frames.first().data
        val r2 = driver.nextReadOnlyFrames(10.54, 10.0, null, 10.42, tel, cfg).frames.first().data
        val r3 = driver.nextReadOnlyFrames(10.66, 10.0, null, 10.54, tel, cfg).frames.first().data
        assertArrayEquals(SPDBLEConstants.CMD_REALTIME_CORE, r0)
        assertArrayEquals(SPDBLEConstants.CMD_REALTIME_STATUS_GEAR, r1)
        assertArrayEquals(SPDBLEConstants.CMD_REALTIME_CORE, r2)
        assertArrayEquals(SPDBLEConstants.CMD_REALTIME_FAULT_TEMP, r3)

        val errAck = byteArrayOf(0x0A, 0x55, 0x10, 0x05, 0x01, 0x01, 0xD4.toByte(), 0xB5.toByte())
        val modelReply = MockSPDFrameBuilder.buildInfoReply(featureId = 0x01, asciiText = "SPD7215000A1")
        val fwReply = MockSPDFrameBuilder.buildInfoReply(featureId = 0x04, asciiText = "V1.08 ")
        val faultTempReply = MockSPDFrameBuilder.buildFaultTempReply(motorTempC = 63, faultBits32 = 1L shl 25)
        val statusGearReply = MockSPDFrameBuilder.buildStatusGearReply(statusBits = (1 shl 4) or 0x01, gear = 3, throttlePercent = 45)
        val coreReply = MockSPDFrameBuilder.buildCoreRealtimeReply(
            rpm = 0x550A, // LE bytes 0A 55 inside payload!
            speedKmh = 58,
            voltageVolts = 76.4,
            busCurrentAmps = -15.2,
            phaseCurrentAmps = 88.5,
            mosTempC = 44
        )
        val wire = byteArrayOf(0x0A, 0x55, 0x99.toByte()) + errAck + modelReply + fwReply + faultTempReply + statusGearReply + coreReply
        val nowMs = 100_000L
        var idx = 0
        var sawAuto = false
        var sawSpeed = false
        while (idx < wire.size) {
            val end = minOf(wire.size, idx + 7)
            val res = driver.ingestNotification(wire.copyOfRange(idx, end), tel, cfg, nowMs, 11.0)
            tel = res.telemetry
            sawAuto = sawAuto || res.autoParamsUpdated
            sawSpeed = sawSpeed || res.speedUpdated
            idx = end
        }

        assertTrue(sawAuto)
        assertTrue(sawSpeed)
        assertEquals("SPD-7215000-A1", tel.autoParams.controllerModel)
        assertEquals("V1.08", tel.autoParams.firmwareVersion)
        assertEquals(58.0, tel.speedKmh ?: 0.0, 0.01)
        assertEquals(76.4, tel.packVoltageVolts ?: 0.0, 0.05)
        assertEquals(-15.2, tel.lineCurrentAmps ?: 0.0, 0.05)
        assertEquals(76.4 * -15.2, tel.powerWatts ?: 0.0, 1.0)
        assertEquals(88.5, tel.phaseACurrentAmps ?: 0.0, 0.05)
        assertEquals(44, tel.controllerTempC)
        assertEquals(63, tel.motorTempC)
        assertEquals(3, tel.gear)
        assertEquals(true, tel.brakeActive)
        assertTrue((tel.faultFlags ?: 0) != 0)

        val manualCfg = cfg.copy(manualOverrideGearRatio = true, gearRatio = 21.77)
        tel = driver.recomputeDerivedMetrics(tel, manualCfg)
        assertEquals(90.0, tel.speedKmh ?: 0.0, 0.05)
    }

    @Test
    fun lanbaoAnd14CharAccessoryNamesAreNeverFilteredAsNinebotVehicles() {
        val realLanbaoNoSvc = device("lb-real-1", "BlueBabeQC6977")
        val realLanbaoWithFFE0 = device("lb-real-2", "BlueBabeQC6977", services = listOf("FFE0"))
        for (dev in listOf(realLanbaoNoSvc, realLanbaoWithFFE0)) {
            assertFalse("BlueBabeQC6977 must not match Ninebot SN heuristic", dev.looksLikeNinebotSN)
            assertFalse("BlueBabeQC6977 must pass BMS/accessory scan gate", dev.isNinebotCandidate)
            assertFalse(dev.supportsOneClickPairing)
            assertEquals(BMSKind.LANBAO, BMSDriverRegistry.inferKind(dev)?.first)
        }

        val bmsScan = AccessoryScanResults { BMSDriverRegistry.inferKind(it) != null }
        for (cand in listOf(realLanbaoNoSvc, device("nb-real", "N4GSD2501A1234"))) {
            if (!cand.isNinebotCandidate) bmsScan.record(cand)
        }
        assertEquals(listOf("lb-real-1"), bmsScan.matchingDevices.map { it.id })

        val nonNinebot14CharNames = listOf(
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
        )
        for (rawName in nonNinebot14CharNames) {
            val dev = device("non-$rawName", rawName)
            assertFalse("$rawName must not be treated as a Ninebot SN", dev.looksLikeNinebotSN)
            assertFalse("$rawName must not be treated as a Ninebot candidate", dev.isNinebotCandidate)
        }

        val renamedFFE0 = device("ren-1", "MYMETER1234567", services = listOf("FFE0"))
        assertFalse(renamedFFE0.isNinebotCandidate)
        assertFalse(renamedFFE0.supportsOneClickPairing)

        val renamedJKMfg = device("ren-2", "CUSTOMPACK1234", manufacturers = listOf(0x0B65))
        assertFalse(renamedJKMfg.isNinebotCandidate)
        assertFalse(renamedJKMfg.supportsOneClickPairing)

        val genuineNinebotSNs = listOf("N4GSD2501A1234", "N2GTR2500B9999", "N3GTC2345A1234", "01GX1234567890", "B2GTC2401A1234")
        for (sn in genuineNinebotSNs) {
            val dev = device("nb-$sn", sn)
            assertTrue("$sn must remain recognized as Ninebot SN", dev.looksLikeNinebotSN)
            assertTrue("$sn must remain a Ninebot candidate", dev.isNinebotCandidate)
            assertTrue(dev.supportsOneClickPairing)
            assertNull(ExternalControllerRegistry.matchedKind(dev))
        }

        val nusRenamed = BLEDiscoveredDevice(
            id = "nb-nus",
            name = "BlueBabeQC6977",
            rssi = -58,
            advertisesNUS = true,
            advertisedServiceUUIDs = listOf(NinebotNUSConstants.SERVICE_UUID)
        )
        assertTrue(nusRenamed.isNinebotCandidate)

        val mfgOnly = BLEDiscoveredDevice(
            id = "nb-mfg",
            name = "APT-F750",
            rssi = -58,
            advertisesNUS = false,
            ninebotAdvertisement = NinebotBLEAdvertisement(manufacturerIDOnAir = 0x4E42, protocolVersion = 2)
        )
        assertTrue(mfgOnly.isNinebotCandidate)
        assertNull(ExternalControllerRegistry.matchedKind(mfgOnly))
    }

    @Test
    fun yanxinDriverProtocolFramingHandshakeMultiFragmentAndAutoParams() {
        // 1. Device matching (names, VIT manufacturer data, exclusions, FarDriver isolation)
        assertEquals(ExternalControllerKind.YANXIN, ExternalControllerRegistry.matchedKind(device("yx1", "VITMC1024")))
        assertEquals(ExternalControllerKind.YANXIN, ExternalControllerRegistry.matchedKind(device("yx2", "X800")))
        assertEquals(ExternalControllerKind.YANXIN, ExternalControllerRegistry.matchedKind(device("yx3", "Y500S_01")))
        assertEquals(ExternalControllerKind.YANXIN, ExternalControllerRegistry.matchedKind(device("yx4", "YX7280")))
        assertEquals(ExternalControllerKind.YANXIN, ExternalControllerRegistry.matchedKind(device("yx5", "BLE_VIT_01")))
        assertEquals(ExternalControllerKind.YANXIN, ExternalControllerRegistry.matchedKind(device("yx6", "YANXIN_84")))
        assertEquals(ExternalControllerKind.YANXIN, ExternalControllerRegistry.matchedKind(device("yx7", "雁鑫X800")))
        assertNull(ExternalControllerRegistry.matchedKind(device("yd1", "YD_2353")))

        val renamedWithVitMfg = BLEDiscoveredDevice(
            id = "yx-mfg-1",
            name = "MyCustomBike",
            rssi = -58,
            advertisesNUS = false,
            advertisedServiceUUIDs = listOf("FFE0"),
            manufacturerDataHex = "56495459585A4E0102"
        )
        assertEquals(ExternalControllerKind.YANXIN, ExternalControllerRegistry.matchedKind(renamedWithVitMfg))
        assertEquals(2, YanxinBLEConstants.detectCustomerId(renamedWithVitMfg.manufacturerDataHex))
        assertFalse(FarDriverControllerDriver().matchesDiscoveredDevice(renamedWithVitMfg))

        val unnamedVitFFE0 = BLEDiscoveredDevice(
            id = "yx-mfg-2",
            name = "Controller BLE",
            rssi = -60,
            advertisesNUS = false,
            advertisedServiceUUIDs = listOf("FFE0"),
            manufacturerDataHex = "56495400",
            nameSource = BLEDiscoveredDevice.NameSource.PLACEHOLDER
        )
        assertEquals(ExternalControllerKind.YANXIN, ExternalControllerRegistry.matchedKind(unnamedVitFFE0))
        assertFalse(FarDriverControllerDriver().matchesDiscoveredDevice(unnamedVitFFE0))

        val scan = AccessoryScanResults { ExternalControllerRegistry.matchedKind(it) != null }
        scan.record(BLEDiscoveredDevice(id = "yx-split", name = "MyBike", rssi = -65, advertisesNUS = false))
        assertTrue(scan.matchingDevices.isEmpty())
        scan.record(BLEDiscoveredDevice(id = "yx-split", name = "MyBike", rssi = -63, advertisesNUS = false, manufacturerDataHex = "56495459585A4E"))
        assertEquals(listOf("yx-split"), scan.matchingDevices.map { it.id })

        val vit14 = device("yx-14", "VITMC123456789")
        assertFalse(vit14.looksLikeNinebotSN)
        assertFalse(vit14.isNinebotCandidate)
        assertEquals(ExternalControllerKind.YANXIN, ExternalControllerRegistry.matchedKind(vit14))

        // 2. Wire framing & CRC16/MODBUS
        assertFalse(YanxinBLEConstants.FALLBACK_SERVICE_UUIDS.contains(NinebotNUSConstants.SERVICE_UUID))
        val hsFrame = YanxinChecksum.buildHandshakeFrame(password = "A1b!", customerId = 2, commandByte = 0x1F)
        assertEquals(14, hsFrame.size)
        assertTrue(YanxinChecksum.isValidWireFrame(hsFrame))
        assertEquals(0xAA, hsFrame[0].toInt() and 0xFF)
        assertEquals(12, hsFrame[1].toInt() and 0xFF)
        assertEquals(0x31, hsFrame[3].toInt() and 0xFF)
        assertArrayEquals(
            byteArrayOf(0x01, 0x1F, 0x41, 0x31, 0x62, 0x21, 0x00, 0x02),
            hsFrame.copyOfRange(4, 12)
        )

        // 3. Handshake fallback (err_code 5 -> 0x0F), multi-fragment heartbeat, power stage gate, auto-params
        val cfg = ExternalControllerConfig(
            enabled = true,
            kind = ExternalControllerKind.YANXIN,
            wheelCircumferenceMeters = 1.50,
            gearRatio = 1.0
        )
        val driver = YanxinControllerDriver()
        var tel = ExternalControllerTelemetry()
        val initFrames = driver.initialReadOnlyFrames(cfg)
        assertEquals(1, initFrames.size)
        assertEquals(0x1F, initFrames[0].data[5].toInt() and 0xFF)

        val nowMs = 100_000L
        tel = driver.ingestNotification(MockYanxinFrameBuilder.errorReply(0x1F, 5), tel, cfg, nowMs, 10.05).telemetry
        val fallbackPlan = driver.nextReadOnlyFrames(10.10, 10.0, null, 10.0, tel, cfg)
        assertEquals(1, fallbackPlan.frames.size)
        assertEquals(0x0F, fallbackPlan.frames[0].data[5].toInt() and 0xFF)

        val hsRes = driver.ingestNotification(MockYanxinFrameBuilder.handshakeReply(0x0F), tel, cfg, nowMs, 10.15)
        tel = hsRes.telemetry
        assertEquals(1, hsRes.validFrames)
        assertFalse(hsRes.speedUpdated)

        val hbPlan = driver.nextReadOnlyFrames(10.20, 10.0, null, 10.10, tel, cfg)
        assertEquals(1, hbPlan.frames.size)
        assertEquals(0x01, hbPlan.frames[0].data[5].toInt() and 0xFF)

        val hbFragments = MockYanxinFrameBuilder.heartbeatReply(
            busVoltageVolts = 74.2,
            busCurrentAmps = -12.5,
            motorSpeedRpm = -800,
            phaseCurrentAmps = 65.4,
            mosTempC = 41.3,
            motorTempC = -60.0,
            gearRaw = 5,
            brakeActive = true,
            powerStageEnabled = true,
            faultState32 = 1L shl 20,
            maxFragmentPayload = 18
        )
        assertEquals(3, hbFragments.size)
        var wire = byteArrayOf(0xAA.toByte(), 0x05, 0xFF.toByte())
        for (f in hbFragments) wire += f
        var idx = 0
        var sawSpeed = false
        while (idx < wire.size) {
            val end = minOf(wire.size, idx + 7)
            val res = driver.ingestNotification(wire.copyOfRange(idx, end), tel, cfg, nowMs, 10.30)
            tel = res.telemetry
            sawSpeed = sawSpeed || res.speedUpdated
            idx = end
        }
        assertTrue(sawSpeed)
        assertEquals(74.2, tel.packVoltageVolts ?: 0.0, 0.05)
        assertEquals(-12.5, tel.lineCurrentAmps ?: 0.0, 0.05)
        assertEquals(74.2 * -12.5, tel.powerWatts ?: 0.0, 1.0)
        assertEquals(65.4, tel.phaseACurrentAmps ?: 0.0, 0.05)
        assertEquals(72.0, tel.speedKmh ?: 0.0, 0.05)
        assertEquals(41, tel.controllerTempC)
        assertNull(tel.motorTempC)
        assertEquals(4, tel.gear)
        assertEquals(true, tel.brakeActive)
        assertTrue((tel.faultFlags ?: 0) != 0)

        var idleWire = ByteArray(0)
        for (f in MockYanxinFrameBuilder.heartbeatReply(
            busVoltageVolts = 72.0,
            busCurrentAmps = 1.8,
            motorSpeedRpm = 0,
            phaseCurrentAmps = 3.2,
            mosTempC = 28.0,
            motorTempC = 35.0,
            gearRaw = 0,
            brakeActive = false,
            powerStageEnabled = false
        )) idleWire += f
        tel = driver.ingestNotification(idleWire, tel, cfg, nowMs, 10.50).telemetry
        assertEquals(0.0, tel.lineCurrentAmps ?: -1.0, 0.001)
        assertEquals(0.0, tel.phaseACurrentAmps ?: -1.0, 0.001)
        assertEquals(0.0, tel.powerWatts ?: -1.0, 0.001)
        assertEquals(35, tel.motorTempC)
        assertEquals(0, tel.gear)
        assertEquals(false, tel.brakeActive)

        // 4. Read-only MultiRead + Model + Firmware
        val metaPlan1 = driver.nextReadOnlyFrames(10.62, 10.0, 10.50, 10.50, tel, cfg)
        assertEquals(1, metaPlan1.frames.size)
        assertEquals(YanxinBLEConstants.CMD_MULTI_READ, metaPlan1.frames[0].data[5].toInt() and 0xFF)
        var multiWire = ByteArray(0)
        for (f in MockYanxinFrameBuilder.multiReadReply(intArrayOf(30, 1485, 1600, 72, 1200))) multiWire += f
        val multiRes = driver.ingestNotification(multiWire, tel, cfg, nowMs, 10.65)
        tel = multiRes.telemetry
        assertTrue(multiRes.autoParamsUpdated)
        assertEquals(30, tel.autoParams.motorPolePairs)
        assertEquals(1.485, tel.autoParams.wheelCircumferenceMeters ?: 0.0, 0.001)
        assertEquals(4.0, tel.autoParams.gearRatio ?: 0.0, 0.001)
        assertEquals(72.0, tel.autoParams.ratedVoltageVolts ?: 0.0, 0.1)
        assertEquals(120.0, tel.autoParams.maxLineCurrentAmps ?: 0.0, 0.1)

        val metaPlan2 = driver.nextReadOnlyFrames(10.80, 10.0, 10.50, 10.62, tel, cfg)
        assertEquals(YanxinBLEConstants.CMD_READ, metaPlan2.frames.first().data[5].toInt() and 0xFF)
        var modelWire = ByteArray(0)
        for (f in MockYanxinFrameBuilder.readStringReply(YanxinBLEConstants.REG_CONTROLLER_MODEL, "YX-X800")) modelWire += f
        tel = driver.ingestNotification(modelWire, tel, cfg, nowMs, 10.82).telemetry
        assertEquals("YX-X800", tel.autoParams.controllerModel)

        val metaPlan3 = driver.nextReadOnlyFrames(10.96, 10.0, 10.50, 10.80, tel, cfg)
        assertEquals(YanxinBLEConstants.CMD_READ, metaPlan3.frames.first().data[5].toInt() and 0xFF)
        var fwWire = ByteArray(0)
        for (f in MockYanxinFrameBuilder.readStringReply(YanxinBLEConstants.REG_FIRMWARE_VERSION, "v2.3.1.0")) fwWire += f
        tel = driver.ingestNotification(fwWire, tel, cfg, nowMs, 10.98).telemetry
        assertEquals("v2.3.1.0", tel.autoParams.firmwareVersion)

        val (appliedCfg, changedFields) = cfg.applyingAutoParams(tel.autoParams)
        assertTrue(changedFields.isNotEmpty())
        assertEquals(1.485, appliedCfg.wheelCircumferenceMeters, 0.006)
        assertEquals(4.0, appliedCfg.gearRatio, 0.01)

        // 5. Session expiration re-handshake
        val expRes = driver.ingestNotification(MockYanxinFrameBuilder.errorReply(0x01, 6), tel, cfg, nowMs, 11.20)
        tel = expRes.telemetry
        assertTrue(expRes.diagnosticMessage != null)
        val reHsPlan = driver.nextReadOnlyFrames(11.45, 10.0, 10.50, 11.10, tel, cfg)
        assertEquals(1, reHsPlan.frames.size)
        assertEquals(0x0F, reHsPlan.frames[0].data[5].toInt() and 0xFF)

        // 6. Password rejection & sanitization
        val pwDriver = YanxinControllerDriver()
        var pwTel = ExternalControllerTelemetry()
        pwDriver.initialReadOnlyFrames(cfg)
        val pwErr = pwDriver.ingestNotification(MockYanxinFrameBuilder.errorReply(0x1F, 6), pwTel, cfg, nowMs, 12.0)
        assertTrue(pwErr.diagnosticMessage?.contains("密码") == true)

        assertEquals("Ab1!", ExternalControllerConfig(yanxinPassword = "Ab1!").normalized().yanxinPassword)
        assertEquals("", ExternalControllerConfig(yanxinPassword = "123").normalized().yanxinPassword)
        assertEquals("", ExternalControllerConfig(yanxinPassword = "12345").normalized().yanxinPassword)
        assertEquals("", ExternalControllerConfig(yanxinPassword = "中文密码").normalized().yanxinPassword)

        // 7. Atomic reconnect on yanxinPassword change in ExternalControllerBLEClient
        val transport = MockControllerBLETransport()
        val client = ExternalControllerBLEClient(transport, ExternalControllerBLEClient.TimingConfig(staleFrameTimeoutSec = 5.0, watchdogTickSec = 0.2))
        client.connect(ExternalControllerConfig(enabled = true, kind = ExternalControllerKind.YANXIN, deviceNameHint = "X800", yanxinPassword = ""))
        client.syncBarrier()
        assertEquals(1, transport.connectCount)
        client.updateConfig(ExternalControllerConfig(enabled = true, kind = ExternalControllerKind.YANXIN, deviceNameHint = "X800", yanxinPassword = "1234"))
        client.syncBarrier()
        assertEquals(2, transport.connectCount)
        client.disconnect()
        client.syncBarrier()
    }
}
