// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core

import com.zyfzsi.ninebotdash.core.battery.BatteryChemistry
import com.zyfzsi.ninebotdash.core.battery.BatterySettingsConfig
import com.zyfzsi.ninebotdash.core.battery.BatterySourceKind
import com.zyfzsi.ninebotdash.core.battery.BatteryTelemetryResolver
import com.zyfzsi.ninebotdash.core.battery.BatteryVoltagePlatform
import com.zyfzsi.ninebotdash.core.battery.XiaohaBatteryReading
import com.zyfzsi.ninebotdash.core.ble.BLEDiscoveredDevice
import com.zyfzsi.ninebotdash.core.ble.VehicleBLETelemetry
import com.zyfzsi.ninebotdash.core.bms.ANTBMSDriver
import com.zyfzsi.ninebotdash.core.bms.AutoDetectBMSDriver
import com.zyfzsi.ninebotdash.core.bms.BMSBLECharacteristic
import com.zyfzsi.ninebotdash.core.bms.BMSBLEEndpoints
import com.zyfzsi.ninebotdash.core.bms.BMSChecksum
import com.zyfzsi.ninebotdash.core.bms.BMSConfig
import com.zyfzsi.ninebotdash.core.bms.BMSConnectionState
import com.zyfzsi.ninebotdash.core.bms.BMSDriverRegistry
import com.zyfzsi.ninebotdash.core.bms.BMSKind
import com.zyfzsi.ninebotdash.core.bms.BMSTelemetry
import com.zyfzsi.ninebotdash.core.bms.DalyBMSDriver
import com.zyfzsi.ninebotdash.core.bms.JBDBMSDriver
import com.zyfzsi.ninebotdash.core.bms.JikongBMSDriver
import com.zyfzsi.ninebotdash.core.bms.LanbaoBMSDriver
import com.zyfzsi.ninebotdash.core.bms.LuxingBMSDriver
import com.zyfzsi.ninebotdash.core.bms.MockBMSBLETransport
import com.zyfzsi.ninebotdash.core.bms.SmartBMSBLEClient
import com.zyfzsi.ninebotdash.core.bms.TianPowerBMSDriver
import com.zyfzsi.ninebotdash.core.bms.YanyangBMSDriver
import com.zyfzsi.ninebotdash.core.controller.ExternalControllerTelemetry
import com.zyfzsi.ninebotdash.core.controller.TelemetrySourceArbiter
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySnapshot
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.min
import kotlin.math.roundToInt

class SmartBMSTest {

    private fun putUInt16LE(b: ByteArray, i: Int, v: Int) {
        b[i] = (v and 0xFF).toByte()
        b[i + 1] = ((v ushr 8) and 0xFF).toByte()
    }

    private fun putUInt32LE(b: ByteArray, i: Int, v: Long) {
        b[i] = (v and 0xFF).toByte()
        b[i + 1] = ((v ushr 8) and 0xFF).toByte()
        b[i + 2] = ((v ushr 16) and 0xFF).toByte()
        b[i + 3] = ((v ushr 24) and 0xFF).toByte()
    }

    private fun putUInt16BE(b: ByteArray, i: Int, v: Int) {
        b[i] = ((v ushr 8) and 0xFF).toByte()
        b[i + 1] = (v and 0xFF).toByte()
    }

    private fun putUInt32BE(b: ByteArray, i: Int, v: Long) {
        b[i] = ((v ushr 24) and 0xFF).toByte()
        b[i + 1] = ((v ushr 16) and 0xFF).toByte()
        b[i + 2] = ((v ushr 8) and 0xFF).toByte()
        b[i + 3] = (v and 0xFF).toByte()
    }

    private fun makeJKDeviceInfoFrame(model: String, swVersion: String): ByteArray {
        val f = ByteArray(300)
        f[0] = 0x55; f[1] = 0xAA.toByte(); f[2] = 0xEB.toByte(); f[3] = 0x90.toByte(); f[4] = 0x03
        model.toByteArray().take(16).forEachIndexed { idx, b -> f[6 + idx] = b }
        swVersion.toByteArray().take(8).forEachIndexed { idx, b -> f[30 + idx] = b }
        f[299] = BMSChecksum.sum8(f, 0, 299).toByte()
        return f
    }

    private fun makeJKCellFrame(
        is32S: Boolean,
        cellsMv: List<Int>,
        voltageMv: Long,
        currentMa: Int,
        soc: Int,
        remainingMah: Long,
        designMah: Long,
        cycles: Long,
        mosTempDeciC: Int,
        cellTempDeciC: Int,
        problemCode: Long = 0L
    ): ByteArray {
        val f = ByteArray(300)
        f[0] = 0x55; f[1] = 0xAA.toByte(); f[2] = 0xEB.toByte(); f[3] = 0x90.toByte(); f[4] = 0x02
        val off = if (is32S) 0 else -32
        val halfOff = off / 2
        var mask = 0L
        cellsMv.take(32).forEachIndexed { idx, mv ->
            putUInt16LE(f, 6 + idx * 2, mv)
            mask = mask or (1L shl idx)
        }
        putUInt32LE(f, 70 + halfOff, mask)
        val delta = (cellsMv.maxOrNull() ?: 0) - (cellsMv.minOrNull() ?: 0)
        putUInt16LE(f, 76 + halfOff, delta)

        putUInt32LE(f, 150 + off, voltageMv)
        putUInt32LE(f, 158 + off, currentMa.toLong() and 0xFFFFFFFFL)
        putUInt32LE(f, 166 + off, if (is32S) problemCode else (problemCode shl 16))
        f[172 + off] = 1
        f[173 + off] = soc.toByte()
        putUInt32LE(f, 174 + off, remainingMah)
        putUInt32LE(f, 178 + off, designMah)
        putUInt32LE(f, 182 + off, cycles)
        f[198 + off] = 1
        f[199 + off] = 1

        if (is32S) {
            f[214] = 0b0011
            putUInt16LE(f, 144, mosTempDeciC and 0xFFFF)
            putUInt16LE(f, 162, cellTempDeciC and 0xFFFF)
        } else {
            f[214 - 32] = 0b0101
            putUInt16LE(f, 130, cellTempDeciC and 0xFFFF)
            putUInt16LE(f, 134, mosTempDeciC and 0xFFFF)
        }
        f[299] = BMSChecksum.sum8(f, 0, 299).toByte()
        return f
    }

    private fun makeJBDBasicFrame(
        voltageCentiV: Int,
        currentRaw: Int,
        remainingRaw: Int,
        designRaw: Int,
        cycles: Int,
        soc: Int,
        cellCount: Int,
        tempsC: List<Double>,
        deciScale: Boolean = false
    ): ByteArray {
        val payload = ByteArray(23 + tempsC.size * 2 + if (deciScale) 1 else 0)
        putUInt16BE(payload, 0, voltageCentiV)
        putUInt16BE(payload, 2, currentRaw and 0xFFFF)
        putUInt16BE(payload, 4, remainingRaw)
        putUInt16BE(payload, 6, designRaw)
        putUInt16BE(payload, 8, cycles)
        payload[18] = 0x24
        payload[19] = soc.toByte()
        payload[20] = 0x03
        payload[21] = cellCount.toByte()
        payload[22] = tempsC.size.toByte()
        tempsC.forEachIndexed { i, t ->
            putUInt16BE(payload, 23 + i * 2, (t * 10.0 + 2731.0).roundToInt())
        }
        if (deciScale) payload[23 + tempsC.size * 2] = 0x80.toByte()
        val head = byteArrayOf(0xDD.toByte(), 0x03, 0x00, payload.size.toByte())
        val body = head + payload
        val crc = BMSChecksum.jbdChecksum(body, 2, body.size)
        return body + byteArrayOf(((crc ushr 8) and 0xFF).toByte(), (crc and 0xFF).toByte(), 0x77)
    }

    @Test
    fun testJikongJK02_24S_And_32S_Decoding() {
        val d24 = JikongBMSDriver()
        var tel24 = BMSTelemetry()
        val dev24 = makeJKDeviceInfoFrame("JK-B2A20S20P", "10.08")
        val cell24 = makeJKCellFrame(
            is32S = false,
            cellsMv = List(20) { 3810 + (it % 10) },
            voltageMv = 76297L,
            currentMa = -24500,
            soc = 74,
            remainingMah = 37000L,
            designMah = 50000L,
            cycles = 48L,
            mosTempDeciC = 345,
            cellTempDeciC = 268
        )
        val stream = byteArrayOf(0x41, 0x54, 0x0D, 0x0A) + dev24 + cell24
        var valid = 0
        var off = 0
        while (off < stream.size) {
            val end = min(off + 20, stream.size)
            val pair = d24.ingestNotification(stream.copyOfRange(off, end), tel24, 1000L, 10.0)
            tel24 = pair.first
            valid += pair.second.validFrames
            off = end
        }
        assertEquals(2, valid)
        assertEquals(74, tel24.socPercent)
        assertEquals(76.297, tel24.packVoltageVolts ?: 0.0, 0.005)
        assertEquals(-24.5, tel24.currentAmps ?: 0.0, 0.01)
        assertEquals(76.297 * 24.5, tel24.dischargePowerWatts ?: 0.0, 1.0)
        assertEquals(20, tel24.cellCount)
        assertEquals(9, tel24.deltaCellMillivolts)
        assertTrue(tel24.detectedProtocolLabel?.contains("24S") == true)

        val d32 = JikongBMSDriver()
        var tel32 = BMSTelemetry()
        tel32 = d32.ingestNotification(makeJKDeviceInfoFrame("JK-PB2A16S20P", "15.10"), tel32, 2000L, 20.0).first
        val cell32 = makeJKCellFrame(
            is32S = true,
            cellsMv = listOf(3320, 3325, 3318, 3322),
            voltageMv = 53120L,
            currentMa = 5200,
            soc = 88,
            remainingMah = 88000L,
            designMah = 100000L,
            cycles = 12L,
            mosTempDeciC = 310,
            cellTempDeciC = 245,
            problemCode = 1L shl 13
        )
        val r32 = d32.ingestNotification(cell32, tel32, 2100L, 21.0)
        tel32 = r32.first
        assertEquals(1, r32.second.validFrames)
        assertEquals(88, tel32.socPercent)
        assertEquals("放电过流", tel32.faultSummary)
        assertTrue(tel32.detectedProtocolLabel?.contains("32S") == true)
    }

    @Test
    fun testJBDStandardAndHighCurrentDecoding() {
        val driver = JBDBMSDriver()
        var tel = BMSTelemetry()
        val basic = makeJBDBasicFrame(7560, -1850, 2560, 3200, 42, 80, 20, listOf(24.5, 25.1))
        val p1 = driver.ingestNotification(basic.copyOfRange(0, 20), tel, 1000L, 5.0)
        assertEquals(0, p1.second.validFrames)
        val p2 = driver.ingestNotification(basic.copyOfRange(20, basic.size), p1.first, 1100L, 5.1)
        tel = p2.first
        assertEquals(1, p2.second.validFrames)
        assertEquals(80, tel.socPercent)
        assertEquals(75.60, tel.packVoltageVolts ?: 0.0, 0.01)
        assertEquals(-18.50, tel.currentAmps ?: 0.0, 0.01)

        val deci = makeJBDBasicFrame(7200, -650, 450, 600, 10, 75, 20, listOf(28.0), deciScale = true)
        val pd = driver.ingestNotification(deci, tel, 2000L, 6.0)
        assertEquals(1, pd.second.validFrames)
        assertEquals(-65.0, pd.first.currentAmps ?: 0.0, 0.1)
        assertEquals(45.0, pd.first.remainingCapacityAh ?: 0.0, 0.1)
    }

    @Test
    fun testANTModernAndLegacyDecoding() {
        // Modern 7E A1
        val modern = ANTBMSDriver()
        val cells = 4
        val temps = 2
        val dyn = (cells + temps) * 2
        val payloadLen = 84 + dyn - 6
        val totalLen = payloadLen + 10
        val f = ByteArray(totalLen)
        f[0] = 0x7E; f[1] = 0xA1.toByte(); f[2] = 0x11; f[5] = payloadLen.toByte()
        f[8] = temps.toByte(); f[9] = cells.toByte()
        for (i in 0 until cells) putUInt16LE(f, 34 + i * 2, 3800 + i * 5)
        val tBase = 34 + cells * 2
        putUInt16LE(f, tBase, 26); putUInt16LE(f, tBase + 2, 27); putUInt16LE(f, tBase + 4, 33)
        putUInt16LE(f, dyn + 38, 7640)
        putUInt16LE(f, dyn + 40, 152) // +15.2A raw (ANT discharge-positive -> -15.2A normalized)
        putUInt16LE(f, dyn + 42, 68)
        f[dyn + 46] = 1; f[dyn + 47] = 1
        putUInt32LE(f, dyn + 50, 60_000_000L)
        putUInt32LE(f, dyn + 54, 40_800_000L)
        putUInt16LE(f, dyn + 82, 15)
        val crc = BMSChecksum.crc16Modbus(f, 1, totalLen - 4)
        putUInt16LE(f, totalLen - 4, crc)
        f[totalLen - 2] = 0xAA.toByte(); f[totalLen - 1] = 0x55
        val pm = modern.ingestNotification(f, BMSTelemetry(), 1000L, 10.0)
        assertEquals(1, pm.second.validFrames)
        assertEquals(68, pm.first.socPercent)
        assertEquals(76.40, pm.first.packVoltageVolts ?: 0.0, 0.01)
        assertEquals(-15.2, pm.first.currentAmps ?: 0.0, 0.05)
        assertEquals(76.40 * 15.2, pm.first.dischargePowerWatts ?: 0.0, 1.0)

        // Modern ANT regen / charging frame: raw negative current (-45 -> +4.5A charging, negative discharge power)
        putUInt16LE(f, dyn + 40, (-45) and 0xFFFF)
        putUInt16LE(f, totalLen - 4, BMSChecksum.crc16Modbus(f, 1, totalLen - 4))
        val pmRegen = modern.ingestNotification(f, pm.first, 1500L, 11.0)
        assertEquals(1, pmRegen.second.validFrames)
        assertEquals(4.5, pmRegen.first.currentAmps ?: 0.0, 0.05)
        assertEquals(-(76.40 * 4.5), pmRegen.first.dischargePowerWatts ?: 0.0, 1.0)

        // Legacy 140B AA 55 AA FF
        val legacy = ANTBMSDriver()
        val lf = makeLegacyAntFrame()
        val pl = legacy.ingestNotification(lf, BMSTelemetry(), 2000L, 12.0)
        assertEquals(1, pl.second.validFrames)
        assertEquals(41, pl.first.socPercent)
        assertEquals(54.2, pl.first.packVoltageVolts ?: 0.0, 0.05)
        assertEquals(-8.0, pl.first.currentAmps ?: 0.0, 0.05)
        assertEquals(-4.0, pl.first.temperaturesC.last(), 0.05)
    }

    private fun makeLegacyAntFrame(): ByteArray {
        val lf = ByteArray(140)
        lf[0] = 0xAA.toByte(); lf[1] = 0x55; lf[2] = 0xAA.toByte(); lf[3] = 0xFF.toByte()
        putUInt16BE(lf, 4, 542)
        for (i in 0 until 4) putUInt16BE(lf, 6 + i * 2, 3380 + i * 10)
        putUInt32BE(lf, 70, 80L)
        lf[74] = 41
        putUInt32BE(lf, 75, 50_000_000L)
        putUInt32BE(lf, 79, 20_500_000L)
        putUInt16BE(lf, 91, 25)
        putUInt16BE(lf, 101, (-4) and 0xFFFF)
        lf[103] = 1; lf[104] = 1; lf[123] = 4
        putUInt16BE(lf, 138, BMSChecksum.sum16(lf, 4, 138))
        return lf
    }

    @Test
    fun testDalyTriGenerationAndTianPowerDecoding() {
        val daly = DalyBMSDriver()
        val f = ByteArray(129)
        f[0] = 0xD2.toByte(); f[1] = 0x03; f[2] = 124
        putUInt16BE(f, 3 + 80, 745)
        putUInt16BE(f, 3 + 82, 29850)
        putUInt16BE(f, 3 + 84, 865)
        putUInt16BE(f, 3 + 98, 2)
        putUInt16BE(f, 3 + 112, 10)
        putUInt16LE(f, 127, BMSChecksum.crc16Modbus(f, 0, 127))
        val pd2 = daly.ingestNotification(f, BMSTelemetry(), 1000L, 10.0)
        assertEquals(1, pd2.second.validFrames)
        assertEquals(87, pd2.first.socPercent)
        assertEquals(74.5, pd2.first.packVoltageVolts ?: 0.0, 0.05)
        assertEquals(-15.0, pd2.first.currentAmps ?: 0.0, 0.05)

        val a5 = ByteArray(13)
        a5[0] = 0xA5.toByte(); a5[1] = 0x01; a5[2] = 0x90.toByte(); a5[3] = 0x08
        putUInt16BE(a5, 4, 524)
        putUInt16BE(a5, 8, 29900)
        putUInt16BE(a5, 10, 640)
        a5[12] = BMSChecksum.sum8(a5, 0, 12).toByte()
        val pa5 = DalyBMSDriver().ingestNotification(a5, BMSTelemetry(), 1000L, 11.0)
        assertEquals(64, pa5.first.socPercent)

        val tp = ByteArray(20)
        tp[0] = 0x55; tp[2] = 0x83.toByte(); tp[19] = 0xAA.toByte()
        putUInt16BE(tp, 3, 92)
        putUInt16BE(tp, 5, 5340)
        putUInt16BE(tp, 13, (-1200) and 0xFFFF)
        val ptp = TianPowerBMSDriver().ingestNotification(tp, BMSTelemetry(), 1000L, 12.0)
        assertEquals(92, ptp.first.socPercent)
        assertEquals(53.40, ptp.first.packVoltageVolts ?: 0.0, 0.01)
        assertEquals(-12.0, ptp.first.currentAmps ?: 0.0, 0.01)
    }

    @Test
    fun testSmartBMSClientAutoDetectWriteFallbackReadOnlyAndResolverPriority() {
        val renamedJK = BLEDiscoveredDevice(
            id = "AA:BB:CC:DD:EE:FF",
            name = "我的72V电池",
            rssi = -58,
            advertisesNUS = false,
            advertisedServiceUUIDs = listOf("FFE0"),
            manufacturerIds = listOf(0x0B65)
        )
        assertEquals(BMSKind.JIKONG, BMSDriverRegistry.inferKind(renamedJK)?.first)

        val transport = MockBMSBLETransport().apply {
            simulatedDeviceName = "MyRenamedPack"
            simulatedServiceUUID = "FF00"
        }
        var nowSec = 100.0
        val client = SmartBMSBLEClient(
            transport = transport,
            timing = SmartBMSBLEClient.TimingConfig(
                watchdogTickSec = 0.05,
                staleFrameMinTimeoutSec = 5.0,
                writeModeFlipTimeoutSec = 0.2,
                reconnectBaseDelaySec = 0.1,
                reconnectMaxDelaySec = 0.3
            ),
            clockSec = { nowSec }
        )

        transport.onWriteHook = { frame, preferWithResp ->
            if (preferWithResp && frame.contentEquals(JBDBMSDriver.BASIC_INFO_COMMAND)) {
                transport.simulateNotification(makeJBDBasicFrame(7620, -1000, 3000, 3600, 15, 83, 20, listOf(25.0)))
            }
        }

        client.connect(BMSConfig(enabled = true, kind = BMSKind.AUTO, deviceNameHint = "MyRenamedPack", pollIntervalSec = 1.5))
        client.syncBarrier()
        client.syncBarrier()
        assertTrue(client.state.isConnected)

        nowSec += 0.35
        val deadline = System.currentTimeMillis() + 1500L
        while (System.currentTimeMillis() < deadline && client.telemetry.socPercent == null) {
            Thread.sleep(20)
        }
        client.syncBarrier()

        assertTrue(transport.writtenModes.contains(true))
        assertEquals(83, client.telemetry.socPercent)
        assertEquals(BMSKind.JBD, client.telemetry.detectedKind)

        val whitelist = listOf(
            JikongBMSDriver.DEVICE_INFO_COMMAND,
            JikongBMSDriver.CELL_INFO_COMMAND,
            JBDBMSDriver.BASIC_INFO_COMMAND,
            JBDBMSDriver.CELL_VOLTAGES_COMMAND,
            ANTBMSDriver.MODERN_STATUS_COMMAND,
            ANTBMSDriver.LEGACY_STATUS_COMMAND,
            DalyBMSDriver.MODBUS_D2_COMMAND,
            DalyBMSDriver.MODBUS_81_COMMAND,
            DalyBMSDriver.CLASSIC_A5_COMMAND,
            TianPowerBMSDriver.STATUS_COMMAND,
            TianPowerBMSDriver.CAPACITY_COMMAND,
            YanyangBMSDriver.PACK_COMMAND,
            YanyangBMSDriver.SOC_TEMP_CAP_COMMAND,
            YanyangBMSDriver.TEMPS_ONLY_COMMAND,
            YanyangBMSDriver.CAP_SOC_ONLY_COMMAND,
            YanyangBMSDriver.STATUS_FAULT_COMMAND,
            YanyangBMSDriver.RUN_STATE_ONLY_COMMAND,
            YanyangBMSDriver.WARNINGS_ONLY_COMMAND,
            YanyangBMSDriver.BALANCING_COMMAND,
            YanyangBMSDriver.HW_TYPE_COMMAND
        )
        assertTrue(transport.writtenFrames.isNotEmpty())
        for (frame in transport.writtenFrames) {
            assertTrue("Non-read-only frame emitted!", whitelist.any { it.contentEquals(frame) })
        }

        val resolver = BatteryTelemetryResolver(bmsStaleTimeoutSec = 15.0)
        val xh = XiaohaBatteryReading(75, "HBB01", "HBB01SOC075", "X1", -60, observedUptimeSec = nowSec)
        val resolved = resolver.resolve(
            isDemoMode = false,
            demoPercent = null,
            demoVoltage = null,
            bleConnected = true,
            bleBatteryPercent = 60,
            bleVoltageVolts = 75.0,
            blePowerWatts = 900.0,
            xiaohaReading = xh,
            config = BatterySettingsConfig(xiaohaEnabled = true),
            uptimeSec = nowSec + 2.0,
            bmsEnabled = true,
            bmsConnected = true,
            bmsTelemetry = client.telemetry,
            bmsDeviceName = "MyRenamedPack"
        )
        assertEquals(BatterySourceKind.SMART_BMS, resolved.sourceKind)
        assertEquals(83, resolved.percent)
        assertEquals(76.2, resolved.voltageVolts ?: 0.0, 0.01)
        assertFalse(resolved.isEstimated)

        val hist = mutableListOf<Double>()
        val arbNoVeh = TelemetrySourceArbiter.merge(
            baseGpsSnapshot = TelemetrySnapshot(),
            nowUptimeSec = nowSec + 2.0,
            preferNinebotBLE = true,
            ninebotConnected = false,
            ninebotTelemetry = VehicleBLETelemetry(),
            ninebotSpeedHz = 0.0,
            controllerEnabled = false,
            useControllerSpeed = true,
            controllerConnected = false,
            controllerTelemetry = ExternalControllerTelemetry(),
            controllerSpeedHz = 0.0,
            bmsPowerFallbackWatts = client.telemetry.dischargePowerWatts,
            speedHistory = hist,
            lastHistoryUptimeSec = 0.0
        )
        assertEquals(76.2 * 10.0, arbNoVeh.snapshot.vehiclePowerWatts ?: 0.0, 1.0)

        // Live toggle invertCurrentDirection on connected client must flip cleanly without double-inversion
        client.updateConfig(
            BMSConfig(
                enabled = true,
                kind = BMSKind.AUTO,
                deviceNameHint = "MyRenamedPack",
                preferredDeviceID = "AA:BB:CC:DD:EE:FF",
                invertCurrentDirection = true
            )
        )
        client.syncBarrier()
        assertEquals(10.0, client.telemetry.currentAmps ?: 0.0, 0.05)
        assertEquals(-(76.2 * 10.0), client.telemetry.dischargePowerWatts ?: 0.0, 1.0)

        // Follow-up JBD 0x04 cell frame (no current field) must preserve polarity without double-flipping
        val cellPayload = ByteArray(8)
        for (i in 0 until 4) putUInt16BE(cellPayload, i * 2, 3810 + i * 2)
        val cellFrame = ByteArray(4 + cellPayload.size + 3)
        cellFrame[0] = 0xDD.toByte(); cellFrame[1] = 0x04; cellFrame[2] = 0x00; cellFrame[3] = cellPayload.size.toByte()
        System.arraycopy(cellPayload, 0, cellFrame, 4, cellPayload.size)
        putUInt16BE(cellFrame, 4 + cellPayload.size, BMSChecksum.jbdChecksum(cellFrame, 2, 4 + cellPayload.size))
        cellFrame[cellFrame.size - 1] = 0x77
        transport.simulateNotification(cellFrame)
        client.syncBarrier()
        assertEquals(10.0, client.telemetry.currentAmps ?: 0.0, 0.05)
        assertEquals(-(76.2 * 10.0), client.telemetry.dischargePowerWatts ?: 0.0, 1.0)
        assertEquals(-(76.2 * 10.0), client.telemetry.peakRegenWatts, 1.0)

        // Flip back to normal polarity, verify peak power persists across lower draw and clears on resetTripPeaks()
        client.updateConfig(
            BMSConfig(
                enabled = true,
                kind = BMSKind.AUTO,
                deviceNameHint = "MyRenamedPack",
                preferredDeviceID = "AA:BB:CC:DD:EE:FF",
                invertCurrentDirection = false
            )
        )
        client.syncBarrier()
        assertEquals(76.2 * 10.0, client.telemetry.peakPowerWatts, 1.0)

        val lowerDraw = makeJBDBasicFrame(7620, -200, 2550, 3000, 15, 83, 20, listOf(25.0))
        transport.simulateNotification(lowerDraw)
        client.syncBarrier()
        assertEquals(76.2 * 2.0, client.telemetry.dischargePowerWatts ?: 0.0, 1.0)
        assertEquals(76.2 * 10.0, client.telemetry.peakPowerWatts, 1.0)

        val arbPeak = TelemetrySourceArbiter.merge(
            baseGpsSnapshot = TelemetrySnapshot(),
            nowUptimeSec = nowSec + 4.0,
            preferNinebotBLE = true,
            ninebotConnected = false,
            ninebotTelemetry = VehicleBLETelemetry(),
            ninebotSpeedHz = 0.0,
            controllerEnabled = false,
            useControllerSpeed = true,
            controllerConnected = false,
            controllerTelemetry = ExternalControllerTelemetry(),
            controllerSpeedHz = 0.0,
            bmsPowerFallbackWatts = client.telemetry.dischargePowerWatts,
            bmsPeakPowerWatts = client.telemetry.peakPowerWatts,
            bmsPeakRegenWatts = client.telemetry.peakRegenWatts,
            speedHistory = hist,
            lastHistoryUptimeSec = 0.0
        )
        assertEquals(76.2 * 10.0, arbPeak.snapshot.peakPowerWatts, 1.0)

        client.resetTripPeaks()
        client.syncBarrier()
        assertEquals(0.0, client.telemetry.peakPowerWatts, 0.01)
        assertEquals(0.0, client.telemetry.peakRegenWatts, 0.01)

        client.shutdown()
    }

    private fun makeYanyangModbusReply(payload: ByteArray, slaveId: Int = 0x01): ByteArray {
        val frame = ByteArray(payload.size + 5)
        frame[0] = (slaveId and 0xFF).toByte()
        frame[1] = 0x03
        frame[2] = (payload.size and 0xFF).toByte()
        System.arraycopy(payload, 0, frame, 3, payload.size)
        val crc = BMSChecksum.crc16Modbus(frame, 0, frame.size - 2)
        frame[frame.size - 2] = (crc and 0xFF).toByte()
        frame[frame.size - 1] = ((crc ushr 8) and 0xFF).toByte()
        return frame
    }

    private fun makeYanyangModbusException(code: Int, slaveId: Int = 0x01): ByteArray {
        val frame = ByteArray(5)
        frame[0] = (slaveId and 0xFF).toByte()
        frame[1] = 0x83.toByte()
        frame[2] = (code and 0xFF).toByte()
        val crc = BMSChecksum.crc16Modbus(frame, 0, 3)
        frame[3] = (crc and 0xFF).toByte()
        frame[4] = ((crc ushr 8) and 0xFF).toByte()
        return frame
    }

    private fun makeYanyangPackReply(
        cellCount: Int,
        batteryType: Int = 0,
        voltageMv: Long,
        rawCurrentCentiADischargePos: Int,
        powerW: Int = 0
    ): ByteArray {
        val p = ByteArray(12)
        p[0] = (cellCount and 0xFF).toByte()
        p[1] = (batteryType and 0xFF).toByte()
        putUInt32LE(p, 2, voltageMv)
        putUInt32LE(p, 6, rawCurrentCentiADischargePos.toLong() and 0xFFFF_FFFFL)
        putUInt16LE(p, 10, powerW)
        return makeYanyangModbusReply(p)
    }

    private fun makeYanyangSocTempCapReply(
        balTempC: Int,
        mosTempC: Int,
        temp1C: Int,
        temp2C: Int,
        designDeciAh: Int,
        actualDeciAh: Int,
        soc: Int,
        soh: Int = 99
    ): ByteArray {
        val p = ByteArray(18)
        p[0] = ((balTempC + 40) and 0xFF).toByte()
        p[1] = ((mosTempC + 40) and 0xFF).toByte()
        p[2] = ((temp2C + 40) and 0xFF).toByte()
        p[3] = ((temp1C + 40) and 0xFF).toByte()
        putUInt16LE(p, 12, designDeciAh)
        putUInt16LE(p, 14, actualDeciAh)
        p[16] = (soc and 0xFF).toByte()
        p[17] = (soh and 0xFF).toByte()
        return makeYanyangModbusReply(p)
    }

    private fun makeYanyangCellsReply(cellsMv: List<Int>): ByteArray {
        val p = ByteArray(cellsMv.size * 2)
        cellsMv.forEachIndexed { idx, mv -> putUInt16LE(p, idx * 2, mv) }
        return makeYanyangModbusReply(p)
    }

    private fun makeYanyangStatusFaultReply(runState1: Long, warnings: Long): ByteArray {
        val p = ByteArray(12)
        putUInt32LE(p, 0, runState1)
        putUInt32LE(p, 8, warnings)
        return makeYanyangModbusReply(p)
    }

    @Test
    fun testYanyangDecodingPollingExceptionFallbackAndAutoDetect() {
        assertEquals("FFE2", YanyangBMSDriver.BLE_PROFILE.preferredWriteUUIDs.first())
        val yyNamed = BLEDiscoveredDevice(
            id = "AA:BB:CC:11:22:33",
            name = "YY-BCU20S100A",
            rssi = -55,
            advertisesNUS = false,
            advertisedServiceUUIDs = listOf("FFE0")
        )
        assertEquals(BMSKind.YANYANG, BMSDriverRegistry.inferKind(yyNamed)?.first)

        val yyDxBt24 = BLEDiscoveredDevice(
            id = "48:87:2D:11:22:33",
            name = "MyScooterPack",
            rssi = -62,
            advertisesNUS = false,
            advertisedServiceUUIDs = listOf("FFE0")
        )
        assertEquals(BMSKind.YANYANG, BMSDriverRegistry.inferKind(yyDxBt24)?.first)

        val driver = YanyangBMSDriver()
        var tel = BMSTelemetry()

        val hs = driver.initialHandshakeFrames()
        assertEquals(1, hs.size)
        assertTrue(hs[0].contentEquals(YanyangBMSDriver.PACK_COMMAND))

        val noisyPrefix = byteArrayOf(0xAA.toByte(), 0xBB.toByte(), 0x01, 0x03, 0x04, 0, 0, 0, 0, 0xFF.toByte(), 0xFF.toByte())
        val packFrame = makeYanyangPackReply(20, 0, 76_420L, 1850, 1414)
        val combined = noisyPrefix + packFrame
        val (t1, rPack) = driver.ingestNotification(combined, tel, 1000L, 1.0)
        tel = t1
        assertEquals(1, rPack.validFrames)
        assertEquals(BMSKind.YANYANG, rPack.detectedKind)
        assertEquals(20, tel.cellCount)
        assertEquals(76.42, tel.packVoltageVolts ?: 0.0, 0.005)
        assertEquals(-18.5, tel.currentAmps ?: 0.0, 0.01)
        assertEquals(76.42 * 18.5, tel.dischargePowerWatts ?: 0.0, 1.0)

        val f2 = driver.nextPollFrames(1.5, 0.0, 1.0, 0.0, 3.0)
        assertEquals(1, f2.size)
        assertTrue(f2[0].contentEquals(YanyangBMSDriver.SOC_TEMP_CAP_COMMAND))
        val (t2, rSoc) = driver.ingestNotification(
            makeYanyangSocTempCapReply(32, 39, 26, 28, 400, 336, 84, 98),
            tel,
            1600L,
            1.6
        )
        tel = t2
        assertEquals(1, rSoc.validFrames)
        assertEquals(84, tel.socPercent)
        assertEquals(39.0, tel.mosfetTempC ?: 0.0, 0.1)
        assertEquals(listOf(26.0, 28.0), tel.temperaturesC)
        assertEquals(40.0, tel.designCapacityAh ?: 0.0, 0.05)
        assertEquals(33.6, tel.remainingCapacityAh ?: 0.0, 0.05)

        val f3 = driver.nextPollFrames(2.0, 0.0, 1.6, 1.5, 3.0)
        assertEquals(1, f3.size)
        assertTrue(f3[0].contentEquals(YanyangBMSDriver.makeCellsCommand(20)))
        val cellsFrame = makeYanyangCellsReply((0 until 20).map { 3810 + (it % 5) * 4 })
        var cellValid = 0
        var offset = 0
        while (offset < cellsFrame.size) {
            val end = min(offset + 20, cellsFrame.size)
            val (tChunk, rChunk) = driver.ingestNotification(cellsFrame.copyOfRange(offset, end), tel, 2100L, 2.1)
            tel = tChunk
            cellValid += rChunk.validFrames
            offset = end
        }
        assertEquals(1, cellValid)
        assertEquals(20, tel.cellVoltagesVolts.size)
        assertEquals(16, tel.deltaCellMillivolts)

        val f4 = driver.nextPollFrames(2.5, 0.0, 2.1, 2.0, 3.0)
        assertTrue(f4[0].contentEquals(YanyangBMSDriver.STATUS_FAULT_COMMAND))
        val (t4, rStatus) = driver.ingestNotification(
            makeYanyangStatusFaultReply(0x2000_0000L, (1L shl 7) or (1L shl 13) or (1L shl 15)),
            tel,
            2600L,
            2.6
        )
        tel = t4
        assertEquals(1, rStatus.validFrames)
        assertEquals(true, tel.chargeMosfetOn)
        assertEquals(false, tel.dischargeMosfetOn)
        assertEquals("放电过流 / MOS 过温", tel.faultSummary)
        assertEquals(null, YanyangBMSDriver.formatFaultSummary(1L shl 15))

        val f5 = driver.nextPollFrames(3.0, 0.0, 2.6, 2.5, 3.0)
        assertTrue(f5[0].contentEquals(YanyangBMSDriver.BALANCING_COMMAND))
        val balPayload = ByteArray(4)
        putUInt32LE(balPayload, 0, 0x0000_0004L)
        val (t5, rBal) = driver.ingestNotification(makeYanyangModbusReply(balPayload), tel, 3100L, 3.1)
        tel = t5
        assertEquals(1, rBal.validFrames)
        assertEquals(true, tel.balancingActive)

        val f6 = driver.nextPollFrames(3.5, 0.0, 3.1, 3.0, 3.0)
        assertTrue(f6[0].contentEquals(YanyangBMSDriver.HW_TYPE_COMMAND))
        val hwPayload = ByteArray(26)
        "YY-BCU20S100A".toByteArray().forEachIndexed { i, b -> hwPayload[i] = b }
        val (t6, rHw) = driver.ingestNotification(makeYanyangModbusReply(hwPayload), tel, 3600L, 3.6)
        tel = t6
        assertEquals(1, rHw.validFrames)
        assertEquals("YY-BCU20S100A", tel.deviceModel)
        assertEquals("彦阳 YYBMS (YY-BCU20S100A)", tel.detectedProtocolLabel)

        // Modbus 0x83 exception fallback
        val exDriver = YanyangBMSDriver()
        var exTel = BMSTelemetry()
        exDriver.initialHandshakeFrames()
        exTel = exDriver.ingestNotification(makeYanyangPackReply(16, 0, 53_200L, -650), exTel, 1000L, 1.0).first
        assertEquals(6.5, exTel.currentAmps ?: 0.0, 0.01)
        assertEquals(-(53.2 * 6.5), exTel.dischargePowerWatts ?: 0.0, 1.0)

        assertTrue(exDriver.nextPollFrames(1.5, 0.0, 1.0, 0.0, 3.0)[0].contentEquals(YanyangBMSDriver.SOC_TEMP_CAP_COMMAND))
        val exPair = exDriver.ingestNotification(makeYanyangModbusException(0x02), exTel, 1600L, 1.6)
        exTel = exPair.first
        assertTrue(exPair.second.diagnosticMessage != null)

        assertTrue(exDriver.nextPollFrames(2.0, 0.0, 1.6, 1.5, 3.0)[0].contentEquals(YanyangBMSDriver.TEMPS_ONLY_COMMAND))
        exTel = exDriver.ingestNotification(makeYanyangModbusReply(byteArrayOf(70, 74, 65, 63)), exTel, 2100L, 2.1).first
        assertEquals(34.0, exTel.mosfetTempC ?: 0.0, 0.1)
        assertEquals(listOf(23.0, 25.0), exTel.temperaturesC)

        assertTrue(exDriver.nextPollFrames(2.5, 0.0, 2.1, 2.0, 3.0)[0].contentEquals(YanyangBMSDriver.CAP_SOC_ONLY_COMMAND))
        val capSocPayload = ByteArray(6)
        putUInt16LE(capSocPayload, 0, 500)
        putUInt16LE(capSocPayload, 2, 0)
        capSocPayload[4] = 72
        capSocPayload[5] = 100
        exTel = exDriver.ingestNotification(makeYanyangModbusReply(capSocPayload), exTel, 2600L, 2.6).first
        assertEquals(72, exTel.socPercent)
        assertEquals(36.0, exTel.remainingCapacityAh ?: 0.0, 0.05)

        // End-to-end AutoDetect on FFE0 with renamed Yanyang pack + strict read-only audit
        val transport = MockBMSBLETransport()
        transport.simulatedDeviceName = "MyCustom72V"
        transport.simulatedServiceUUID = "FFE0"
        val clockLock = Any()
        var nowSec = 50.0
        val client = SmartBMSBLEClient(
            transport = transport,
            timing = SmartBMSBLEClient.TimingConfig(
                watchdogTickSec = 0.05,
                staleFrameMinTimeoutSec = 20.0,
                writeModeFlipTimeoutSec = 5.0,
                reconnectBaseDelaySec = 0.2,
                reconnectMaxDelaySec = 1.0
            ),
            clockSec = { synchronized(clockLock) { nowSec } }
        )
        transport.onWriteHook = { frame, _ ->
            if (frame.contentEquals(YanyangBMSDriver.PACK_COMMAND)) {
                transport.simulateNotification(makeYanyangPackReply(20, 0, 75_600L, 1200))
            } else if (frame.contentEquals(YanyangBMSDriver.SOC_TEMP_CAP_COMMAND)) {
                transport.simulateNotification(makeYanyangSocTempCapReply(30, 33, 25, 26, 450, 360, 80))
            }
        }
        client.connect(BMSConfig(enabled = true, kind = BMSKind.AUTO, deviceNameHint = "MyCustom72V", pollIntervalSec = 3.0))
        client.syncBarrier()
        client.syncBarrier()

        fun advanceAndWait(delta: Double, ready: () -> Boolean) {
            synchronized(clockLock) { nowSec += delta }
            val deadlineMs = System.currentTimeMillis() + 2500L
            while (System.currentTimeMillis() < deadlineMs) {
                client.syncBarrier()
                if (ready()) break
                Thread.sleep(20)
            }
            client.syncBarrier()
        }

        advanceAndWait(2.1) { transport.writtenFrames.any { it.contentEquals(ANTBMSDriver.MODERN_STATUS_COMMAND) } }
        advanceAndWait(2.1) { transport.writtenFrames.any { it.contentEquals(DalyBMSDriver.MODBUS_D2_COMMAND) } }
        advanceAndWait(2.1) { client.telemetry.detectedKind == BMSKind.YANYANG && client.telemetry.packVoltageVolts != null }
        advanceAndWait(0.6) { client.telemetry.socPercent == 80 }
        assertEquals(BMSKind.YANYANG, client.telemetry.detectedKind)
        assertEquals(80, client.telemetry.socPercent)
        assertEquals(75.6, client.telemetry.packVoltageVolts ?: 0.0, 0.01)
        assertEquals(-12.0, client.telemetry.currentAmps ?: 0.0, 0.05)

        val allowedStatic = listOf(
            JikongBMSDriver.DEVICE_INFO_COMMAND,
            JikongBMSDriver.CELL_INFO_COMMAND,
            ANTBMSDriver.MODERN_STATUS_COMMAND,
            ANTBMSDriver.LEGACY_STATUS_COMMAND,
            DalyBMSDriver.MODBUS_D2_COMMAND,
            DalyBMSDriver.MODBUS_81_COMMAND,
            DalyBMSDriver.CLASSIC_A5_COMMAND,
            YanyangBMSDriver.PACK_COMMAND,
            YanyangBMSDriver.SOC_TEMP_CAP_COMMAND,
            YanyangBMSDriver.TEMPS_ONLY_COMMAND,
            YanyangBMSDriver.CAP_SOC_ONLY_COMMAND,
            YanyangBMSDriver.STATUS_FAULT_COMMAND,
            YanyangBMSDriver.RUN_STATE_ONLY_COMMAND,
            YanyangBMSDriver.WARNINGS_ONLY_COMMAND,
            YanyangBMSDriver.BALANCING_COMMAND,
            YanyangBMSDriver.HW_TYPE_COMMAND
        )
        assertTrue(transport.writtenFrames.isNotEmpty())
        for (frame in transport.writtenFrames) {
            val isDynamicCells = frame.size == 8 &&
                (frame[0].toInt() and 0xFF) == YanyangBMSDriver.DEFAULT_SLAVE_ID &&
                (frame[1].toInt() and 0xFF) == 0x03 &&
                BMSChecksum.readUInt16BE(frame, 2) == 81 &&
                BMSChecksum.readUInt16BE(frame, 4) in 3..32 &&
                BMSChecksum.crc16Modbus(frame, 0, 6) == BMSChecksum.readUInt16LE(frame, 6)
            assertTrue("Non-read-only frame emitted!", allowedStatic.any { it.contentEquals(frame) } || isDynamicCells)
        }
        client.shutdown()
    }

    private fun makeLanbaoFrame(payload: ByteArray, command: Int): ByteArray {
        val frame = ByteArray(16 + payload.size + 3)
        frame[0] = 0xFA.toByte()
        frame[1] = 0x50
        frame[2] = 0x28
        frame[3] = 0xA0.toByte()
        frame[4] = 0x15
        frame[13] = command.toByte()
        frame[15] = payload.size.toByte()
        payload.copyInto(frame, destinationOffset = 16)
        val crc = BMSChecksum.crc16Reflected(frame, LanbaoBMSDriver.CRC_POLYNOMIAL, 0, 16 + payload.size)
        frame[16 + payload.size] = ((crc ushr 8) and 0xFF).toByte()
        frame[16 + payload.size + 1] = (crc and 0xFF).toByte()
        frame[16 + payload.size + 2] = 0xE5.toByte()
        return frame
    }

    private fun makeLanbaoMainFrame(
        voltageCentiV: Int,
        currentCentiA: Int,
        socDeciPct: Int,
        tempC: Int,
        remainingMicro10Ah: Long,
        powerW: Int,
        relayBrand: Int,
        relayName: String,
        maxCellMv: Int,
        minCellMv: Int,
        deltaMv: Int
    ): ByteArray {
        val d = ByteArray(LanbaoBMSDriver.MAIN_DATA_LENGTH)
        putUInt16BE(d, 0, voltageCentiV)
        putUInt32BE(d, 2, currentCentiA.toLong() and 0xFFFF_FFFFL)
        putUInt16BE(d, 6, socDeciPct)
        d[14] = tempC.toByte()
        putUInt32BE(d, 15, remainingMicro10Ah)
        putUInt32BE(d, 19, powerW.toLong() and 0xFFFF_FFFFL)
        d[50] = relayBrand.toByte()
        relayName.toByteArray().take(25).forEachIndexed { idx, b -> d[57 + idx] = b }
        putUInt16BE(d, 82, maxCellMv)
        putUInt16BE(d, 84, minCellMv)
        putUInt16BE(d, 86, deltaMv)
        return makeLanbaoFrame(d, LanbaoBMSDriver.MAIN_COMMAND_CODE)
    }

    private fun makeLanbaoAuxFrame(
        serial: String,
        hwVersion: String,
        swVersion: String,
        cellCount: Int,
        designMilliAh: Long,
        cycles: Int
    ): ByteArray {
        val d = ByteArray(LanbaoBMSDriver.AUX_DATA_LENGTH)
        serial.toByteArray().take(16).forEachIndexed { idx, b -> d[idx] = b }
        hwVersion.toByteArray().take(8).forEachIndexed { idx, b -> d[16 + idx] = b }
        swVersion.toByteArray().take(8).forEachIndexed { idx, b -> d[24 + idx] = b }
        d[47] = cellCount.toByte()
        putUInt32BE(d, 48, designMilliAh)
        putUInt16BE(d, 57, cycles)
        return makeLanbaoFrame(d, LanbaoBMSDriver.AUX_COMMAND_CODE)
    }

    @Test
    fun lanbaoDecodingPollingMatchCodeAndAutoDetect() {
        // 1. Profile & advertisement inference
        assertEquals(listOf("FFE0"), LanbaoBMSDriver.BLE_PROFILE.preferredServiceUUIDs)
        assertEquals(listOf("FFE1"), LanbaoBMSDriver.BLE_PROFILE.preferredNotifyUUIDs)
        assertEquals("FFE2", LanbaoBMSDriver.BLE_PROFILE.preferredWriteUUIDs.first())

        val lbBrand = BLEDiscoveredDevice("11:22:33:44:55:01", "BLUEBABE-72V", -52, false, listOf("FFE0"))
        assertEquals(BMSKind.LANBAO, BMSDriverRegistry.inferKind(lbBrand)?.first)
        assertTrue((BMSDriverRegistry.inferKind(lbBrand)?.second ?: 0) >= 95)

        val lbShort = BLEDiscoveredDevice("11:22:33:44:55:02", "LB-A1B2C3", -60, false, listOf("FFE0"))
        assertEquals(BMSKind.LANBAO, BMSDriverRegistry.inferKind(lbShort)?.first)

        val lbBlue = BLEDiscoveredDevice("11:22:33:44:55:03", "BLUE8899", -58, false, listOf("FFE0"))
        assertEquals(BMSKind.LANBAO, BMSDriverRegistry.inferKind(lbBlue)?.first)

        val btSpeaker = BLEDiscoveredDevice("11:22:33:44:55:04", "Bluetooth Speaker", -50, false, emptyList())
        assertEquals(null, BMSDriverRegistry.inferKind(btSpeaker))

        // 2. Match code parsing & validation
        assertTrue(LanbaoBMSDriver.parseMatchCode("").contentEquals(byteArrayOf(6, 6, 6, 6, 6, 6)))
        assertTrue(LanbaoBMSDriver.parseMatchCode("666666").contentEquals(byteArrayOf(6, 6, 6, 6, 6, 6)))
        assertTrue(LanbaoBMSDriver.parseMatchCode("123456").contentEquals(byteArrayOf(1, 2, 3, 4, 5, 6)))
        assertTrue(LanbaoBMSDriver.parseMatchCode("0A 1B 2C 3D 4E 5F").contentEquals(byteArrayOf(0x0A, 0x1B, 0x2C, 0x3D, 0x4E, 0x5F)))
        assertTrue(LanbaoBMSDriver.parseMatchCode("bad").contentEquals(byteArrayOf(6, 6, 6, 6, 6, 6)))
        assertTrue(LanbaoBMSDriver.isValidMatchCodeInput(""))
        assertTrue(LanbaoBMSDriver.isValidMatchCodeInput("123456"))
        assertTrue(LanbaoBMSDriver.isValidMatchCodeInput("060606060606"))
        assertFalse(LanbaoBMSDriver.isValidMatchCodeInput("12345"))

        // 3. Strictly read-only request builder + boundary whitelist
        val reqMain = LanbaoBMSDriver.DEFAULT_MAIN_COMMAND
        val reqAux = LanbaoBMSDriver.DEFAULT_AUX_COMMAND
        assertEquals(19, reqMain.size)
        assertEquals(19, reqAux.size)
        assertTrue(LanbaoBMSDriver.isPermittedReadOnlyCommand(reqMain))
        assertTrue(LanbaoBMSDriver.isPermittedReadOnlyCommand(reqAux))
        val tampered = reqMain.copyOf().apply { this[13] = 0x03 }
        assertFalse(LanbaoBMSDriver.isPermittedReadOnlyCommand(tampered))
        val badCrc = reqMain.copyOf().apply { this[16] = (this[16].toInt() xor 0xFF).toByte() }
        assertFalse(LanbaoBMSDriver.isPermittedReadOnlyCommand(badCrc))

        // 4. Fragmented 20B BLE notifications: noise + 130B main frame + 153B aux frame
        val driver = LanbaoBMSDriver()
        var tel = BMSTelemetry()
        assertTrue(driver.initialHandshakeFrames()[0].contentEquals(LanbaoBMSDriver.DEFAULT_MAIN_COMMAND))

        val mainFrame = makeLanbaoMainFrame(
            voltageCentiV = 7685,
            currentCentiA = -1425,
            socDeciPct = 864,
            tempC = 27,
            remainingMicro10Ah = 3_456_000L,
            powerW = -1095,
            relayBrand = 1,
            relayName = "ANT-BLE20S",
            maxCellMv = 3852,
            minCellMv = 3838,
            deltaMv = 14
        )
        assertEquals(130, mainFrame.size)
        val noisyStream = byteArrayOf(0x00, 0x11, 0xFA.toByte(), 0x50, 0x00, 0x00, 0x15) + mainFrame
        var mainValid = 0
        var offset = 0
        while (offset < noisyStream.size) {
            val end = min(offset + 20, noisyStream.size)
            val (tChunk, rChunk) = driver.ingestNotification(noisyStream.copyOfRange(offset, end), tel, 1000L, 1.0)
            tel = tChunk
            mainValid += rChunk.validFrames
            offset = end
        }
        assertEquals(1, mainValid)
        assertEquals(BMSKind.LANBAO, tel.detectedKind)
        assertEquals("蓝宝 FA50（中继：ANT）", tel.detectedProtocolLabel)
        assertEquals("ANT-BLE20S", tel.deviceModel)
        assertEquals(76.85, tel.packVoltageVolts ?: 0.0, 0.005)
        assertEquals(-14.25, tel.currentAmps ?: 0.0, 0.01)
        assertEquals(76.85 * 14.25, tel.dischargePowerWatts ?: 0.0, 1.0)
        assertEquals(86, tel.socPercent)
        assertEquals(listOf(27.0), tel.temperaturesC)
        assertEquals(34.56, tel.remainingCapacityAh ?: 0.0, 0.01)
        assertEquals(3.852, tel.maxCellVolts ?: 0.0, 0.001)
        assertEquals(3.838, tel.minCellVolts ?: 0.0, 0.001)
        assertEquals(14, tel.deltaCellMillivolts)
        assertTrue(tel.cellVoltagesVolts.isEmpty())

        val auxPoll = driver.nextPollFrames(1.5, 0.0, 1.0, 0.0, 3.0)
        assertEquals(1, auxPoll.size)
        assertTrue(auxPoll[0].contentEquals(LanbaoBMSDriver.DEFAULT_AUX_COMMAND))

        val auxFrame = makeLanbaoAuxFrame("LB20261202", "HW2.1", "SW3.4", 20, 40_000L, 128)
        assertEquals(153, auxFrame.size)
        var auxValid = 0
        offset = 0
        while (offset < auxFrame.size) {
            val end = min(offset + 20, auxFrame.size)
            val (tChunk, rChunk) = driver.ingestNotification(auxFrame.copyOfRange(offset, end), tel, 1700L, 1.7)
            tel = tChunk
            auxValid += rChunk.validFrames
            offset = end
        }
        assertEquals(1, auxValid)
        assertEquals(20, tel.cellCount)
        assertEquals(40.0, tel.designCapacityAh ?: 0.0, 0.05)
        assertEquals(128, tel.cycleCount)
        assertEquals("SW3.4 / HW HW2.1", tel.firmwareVersion)

        // Standalone shunt mode (no relay)
        val standaloneMain = makeLanbaoMainFrame(7200, 500, 910, 24, 3_640_000L, 360, 0, "", 0, 0, 0)
        val (tStand, rStand) = driver.ingestNotification(standaloneMain, tel, 4500L, 4.5)
        tel = tStand
        assertEquals(1, rStand.validFrames)
        assertEquals("蓝宝 FA50", tel.detectedProtocolLabel)
        assertEquals(5.0, tel.currentAmps ?: 0.0, 0.01)
        assertEquals(-360.0, tel.dischargePowerWatts ?: 0.0, 1.0)
        assertEquals(null, tel.minCellVolts)
        assertEquals(null, tel.maxCellVolts)
        assertEquals(null, tel.deltaCellMillivolts)

        // 5. AutoDetect with named BLUEBABE prefers FFE2 write and locks immediately
        val namedTransport = MockBMSBLETransport()
        namedTransport.simulatedDeviceName = "BLUEBABE-888"
        namedTransport.simulatedServiceUUID = "FFE0"
        val namedClient = SmartBMSBLEClient(
            transport = namedTransport,
            timing = SmartBMSBLEClient.TimingConfig(0.05, 20.0, 5.0, 0.2, 1.0),
            clockSec = { 10.0 }
        )
        namedTransport.onWriteHook = { frame, _ ->
            if (frame.contentEquals(LanbaoBMSDriver.DEFAULT_MAIN_COMMAND)) {
                namedTransport.simulateNotification(mainFrame)
            }
        }
        namedClient.connect(BMSConfig(enabled = true, kind = BMSKind.AUTO, deviceNameHint = "BLUEBABE-888", pollIntervalSec = 3.0))
        namedClient.syncBarrier()
        namedClient.syncBarrier()
        namedClient.syncBarrier()
        assertEquals("FFE2", namedTransport.lastConnectedProfile?.preferredWriteUUIDs?.first())
        assertEquals(BMSKind.LANBAO, namedClient.telemetry.detectedKind)
        assertEquals(86, namedClient.telemetry.socPercent)
        namedClient.shutdown()

        // 6. AutoDetect on FFE0 with renamed Lanbao + custom match code "123456" + strict read-only audit
        val customCode = "123456"
        val customMainCmd = LanbaoBMSDriver.makeReadCommand(LanbaoBMSDriver.MAIN_COMMAND_CODE, byteArrayOf(1, 2, 3, 4, 5, 6))
        val customAuxCmd = LanbaoBMSDriver.makeReadCommand(LanbaoBMSDriver.AUX_COMMAND_CODE, byteArrayOf(1, 2, 3, 4, 5, 6))
        assertFalse(customMainCmd.contentEquals(LanbaoBMSDriver.DEFAULT_MAIN_COMMAND))

        val transport = MockBMSBLETransport()
        transport.simulatedDeviceName = "MyCustomMeter72V"
        transport.simulatedServiceUUID = "FFE0"
        val clockLock = Any()
        var nowSec = 80.0
        val client = SmartBMSBLEClient(
            transport = transport,
            timing = SmartBMSBLEClient.TimingConfig(0.05, 25.0, 5.0, 0.2, 1.0),
            clockSec = { synchronized(clockLock) { nowSec } }
        )
        transport.onWriteHook = { frame, _ ->
            if (frame.contentEquals(customMainCmd)) {
                transport.simulateNotification(mainFrame)
            } else if (frame.contentEquals(customAuxCmd)) {
                transport.simulateNotification(auxFrame)
            }
        }
        client.connect(
            BMSConfig(
                enabled = true,
                kind = BMSKind.AUTO,
                deviceNameHint = "MyCustomMeter72V",
                pollIntervalSec = 3.0,
                lanbaoMatchCode = customCode
            )
        )
        client.syncBarrier()
        client.syncBarrier()

        fun advanceAndWait(delta: Double, ready: () -> Boolean) {
            synchronized(clockLock) { nowSec += delta }
            val deadlineMs = System.currentTimeMillis() + 2500L
            while (System.currentTimeMillis() < deadlineMs) {
                client.syncBarrier()
                if (ready()) break
                Thread.sleep(20)
            }
            client.syncBarrier()
        }

        advanceAndWait(2.1) { transport.writtenFrames.any { it.contentEquals(ANTBMSDriver.MODERN_STATUS_COMMAND) } }
        advanceAndWait(2.1) { transport.writtenFrames.any { it.contentEquals(DalyBMSDriver.MODBUS_D2_COMMAND) } }
        advanceAndWait(2.1) { transport.writtenFrames.any { it.contentEquals(YanyangBMSDriver.PACK_COMMAND) } }
        advanceAndWait(2.1) { client.telemetry.detectedKind == BMSKind.LANBAO && client.telemetry.socPercent == 86 }
        advanceAndWait(0.6) { client.telemetry.designCapacityAh != null }

        assertEquals(BMSKind.LANBAO, client.telemetry.detectedKind)
        assertEquals(86, client.telemetry.socPercent)
        assertEquals(76.85, client.telemetry.packVoltageVolts ?: 0.0, 0.01)
        assertEquals(40.0, client.telemetry.designCapacityAh ?: 0.0, 0.05)

        client.updateConfig(
            BMSConfig(
                enabled = true,
                kind = BMSKind.AUTO,
                deviceNameHint = "MyCustomMeter72V",
                pollIntervalSec = 3.0,
                invertCurrentDirection = true,
                lanbaoMatchCode = customCode
            )
        )
        client.syncBarrier()
        assertEquals(14.25, client.telemetry.currentAmps ?: 0.0, 0.01)
        assertEquals(-(76.85 * 14.25), client.telemetry.dischargePowerWatts ?: 0.0, 1.0)

        val allowedStatic = listOf(
            JikongBMSDriver.DEVICE_INFO_COMMAND,
            JikongBMSDriver.CELL_INFO_COMMAND,
            ANTBMSDriver.MODERN_STATUS_COMMAND,
            ANTBMSDriver.LEGACY_STATUS_COMMAND,
            DalyBMSDriver.MODBUS_D2_COMMAND,
            DalyBMSDriver.MODBUS_81_COMMAND,
            DalyBMSDriver.CLASSIC_A5_COMMAND,
            YanyangBMSDriver.PACK_COMMAND
        )
        assertTrue(transport.writtenFrames.isNotEmpty())
        for (frame in transport.writtenFrames) {
            assertTrue(
                "Non-read-only frame emitted during Lanbao auto-detect!",
                allowedStatic.any { it.contentEquals(frame) } || LanbaoBMSDriver.isPermittedReadOnlyCommand(frame)
            )
        }
        client.shutdown()
    }

    private fun hexBytes(hex: String): ByteArray =
        hex.trim().split(Regex("\\s+")).filter { it.isNotEmpty() }.map { it.toInt(16).toByte() }.toByteArray()

    private fun makeLuxingModbusReply(payload: ByteArray): ByteArray {
        val frame = ByteArray(payload.size + 5)
        frame[0] = LuxingBMSDriver.DEFAULT_SLAVE_ID.toByte()
        frame[1] = 0x03
        frame[2] = payload.size.toByte()
        payload.copyInto(frame, destinationOffset = 3)
        val crc = BMSChecksum.crc16Modbus(frame, 0, frame.size - 2)
        frame[frame.size - 2] = (crc and 0xFF).toByte()
        frame[frame.size - 1] = ((crc ushr 8) and 0xFF).toByte()
        return frame
    }

    private fun makeLuxingRelayFrame(
        relayVoltageMv: Long,
        brandCode: Int,
        relayName: String
    ): ByteArray {
        val d = ByteArray(LuxingBMSDriver.RELAY_BYTE_COUNT)
        d[0] = 1
        d[1] = 1
        putUInt32LE(d, 18, relayVoltageMv)
        d[50] = brandCode.toByte()
        relayName.toByteArray().forEachIndexed { idx, b -> if (idx < 33) d[51 + idx] = b }
        return makeLuxingModbusReply(d)
    }

    private fun makeLuxingCyclesFrame(cycles: Int): ByteArray {
        val d = ByteArray(LuxingBMSDriver.CYCLES_BYTE_COUNT)
        putUInt16LE(d, 0, cycles)
        return makeLuxingModbusReply(d)
    }

    @Test
    fun testLuxingDecodingPollingSafetyAndAutoDetect() {
        // 1. BLE profile & advertisement inference (EM2APP match, CJ01 explicit exclusion, no bare-FFE0 match)
        assertEquals(listOf("FFE0"), LuxingBMSDriver.BLE_PROFILE.preferredServiceUUIDs)
        assertEquals(listOf("FFE1"), LuxingBMSDriver.BLE_PROFILE.preferredNotifyUUIDs)
        assertEquals("FFE2", LuxingBMSDriver.BLE_PROFILE.preferredWriteUUIDs.first())

        val emDev = BLEDiscoveredDevice("AA:BB:CC:DD:EE:10", "EM2APP-E005", -55, false, listOf("FFE0"))
        assertEquals(BMSKind.LUXING, BMSDriverRegistry.inferKind(emDev)?.first)
        assertEquals(100, BMSDriverRegistry.inferKind(emDev)?.second)

        val emLower = BLEDiscoveredDevice("AA:BB:CC:DD:EE:11", "em2app-a581", -60, false, emptyList())
        assertEquals(BMSKind.LUXING, BMSDriverRegistry.inferKind(emLower)?.first)
        assertEquals(95, BMSDriverRegistry.inferKind(emLower)?.second)

        val em02Dev = BLEDiscoveredDevice("AA:BB:CC:DD:EE:14", "EM02-1234", -58, false, listOf("FFE0"))
        assertEquals(BMSKind.LUXING, BMSDriverRegistry.inferKind(em02Dev)?.first)
        assertEquals(100, BMSDriverRegistry.inferKind(em02Dev)?.second)
        assertTrue(LuxingBMSDriver.looksLikeLuxingDeviceName("EM02-1234"))

        val cj01 = BLEDiscoveredDevice("AA:BB:CC:DD:EE:12", "CJ01-8899", -58, false, listOf("FFE0"))
        assertEquals(0, LuxingBMSDriver().matchConfidence(cj01))
        assertTrue(BMSDriverRegistry.inferKind(cj01)?.first != BMSKind.LUXING)

        val bareFFE0 = BLEDiscoveredDevice("AA:BB:CC:DD:EE:13", "GenericUART", -65, false, listOf("FFE0"))
        assertEquals(0, LuxingBMSDriver().matchConfidence(bareFFE0))

        // 2. Exact 4 Modbus FC03 read commands & strict read-only whitelist
        assertTrue(LuxingBMSDriver.INFO_COMMAND.contentEquals(hexBytes("01 03 0F A0 00 59 86 C6")))
        assertTrue(LuxingBMSDriver.REALTIME_COMMAND.contentEquals(hexBytes("01 03 0F FC 00 36 06 F8")))
        assertTrue(LuxingBMSDriver.RELAY_COMMAND.contentEquals(hexBytes("01 03 10 68 00 2D 00 CB")))
        assertTrue(LuxingBMSDriver.CYCLES_COMMAND.contentEquals(hexBytes("01 03 10 38 00 30 C0 D3")))

        for (cmd in LuxingBMSDriver.ALL_COMMANDS) {
            assertTrue(LuxingBMSDriver.isPermittedReadOnlyCommand(cmd))
        }
        // Reject FC06 write register command (even with valid Modbus CRC)
        val fc06Body = byteArrayOf(0x01, 0x06, 0x0F, 0xFC.toByte(), 0x00, 0x01)
        val fc06Crc = BMSChecksum.crc16Modbus(fc06Body)
        val fc06 = fc06Body + byteArrayOf((fc06Crc and 0xFF).toByte(), ((fc06Crc ushr 8) and 0xFF).toByte())
        assertFalse(LuxingBMSDriver.isPermittedReadOnlyCommand(fc06))

        val badCrc = LuxingBMSDriver.REALTIME_COMMAND.copyOf().also { it[7] = (it[7].toInt() xor 0xFF).toByte() }
        assertFalse(LuxingBMSDriver.isPermittedReadOnlyCommand(badCrc))

        // Defensive immutability: mutating returned command arrays must NOT corrupt internal whitelist
        val mutatedCmd = LuxingBMSDriver.REALTIME_COMMAND
        mutatedCmd[2] = 0x99.toByte()
        assertFalse(LuxingBMSDriver.isPermittedReadOnlyCommand(mutatedCmd))
        assertTrue(LuxingBMSDriver.isPermittedReadOnlyCommand(LuxingBMSDriver.REALTIME_COMMAND))
        assertTrue(LuxingBMSDriver.REALTIME_COMMAND.contentEquals(hexBytes("01 03 0F FC 00 36 06 F8")))

        // 3. Authentic EM2APP-A581 hardware capture frame (20S, 79.67V, raw +0.10A discharge -> -0.10A, 83%, 113.0Ah -> 93.79Ah, 24°C)
        val realFrame = hexBytes(
            "01 03 6C 14 00 00 00 00 00 00 04 40 40 40 40 00 00 00 00 00 00 40 40 07 00 36 37 01 00 0A 00 00 00 8D 0F 93 0F " +
                "8E 0F 8E 0F 8E 0F 8F 0F 93 0F 94 0F 8F 0F 8E 0F 8E 0F 90 0F 92 0F 8F 0F 90 0F 8E 0F 8F 0F 8E 0F 8E 0F 93 0F 00 " +
                "00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 07 94 0F 8D 0F 00 00 00 00 00 00 6A 04 6A 04 53 64 96 0F"
        )
        assertEquals(113, realFrame.size)

        val driver = LuxingBMSDriver()
        var tel = BMSTelemetry()
        val hs = driver.initialHandshakeFrames()
        assertEquals(1, hs.size)
        assertTrue(hs[0].contentEquals(LuxingBMSDriver.REALTIME_COMMAND))

        val noisyStream = byteArrayOf(0xAA.toByte(), 0x55, 0x01, 0x03, 0x6C, 0xFF.toByte(), 0xFF.toByte()) + realFrame
        var validCount = 0
        var offset = 0
        while (offset < noisyStream.size) {
            val end = min(offset + 20, noisyStream.size)
            val (tNext, r) = driver.ingestNotification(noisyStream.copyOfRange(offset, end), tel, 1000L, 1.0)
            tel = tNext
            validCount += r.validFrames
            offset = end
        }
        assertEquals(1, validCount)
        assertEquals(BMSKind.LUXING, tel.detectedKind)
        assertEquals("陆行电量计", tel.detectedProtocolLabel)
        assertEquals(79.67, tel.packVoltageVolts ?: 0.0, 0.005)
        assertEquals(-0.10, tel.currentAmps ?: 0.0, 0.005)
        assertEquals(7.967, tel.dischargePowerWatts ?: 0.0, 0.1)
        assertEquals(83, tel.socPercent)
        assertEquals(113.0, tel.designCapacityAh ?: 0.0, 0.05)
        assertEquals(93.79, tel.remainingCapacityAh ?: 0.0, 0.05)
        assertEquals(20, tel.cellCount)
        assertEquals(20, tel.cellVoltagesVolts.size)
        assertEquals(3.981, tel.minCellVolts ?: 0.0, 0.001)
        assertEquals(3.988, tel.maxCellVolts ?: 0.0, 0.001)
        assertEquals(7, tel.deltaCellMillivolts)
        assertEquals(listOf(24.0, 24.0, 24.0, 24.0), tel.temperaturesC)

        // 4. Adaptive rotation: Relay (90B) follows realtime #1; relay voltage MUST NOT overwrite pack voltage
        //    and metadata-only frames must NOT refresh live timestamps or watchdog validFrames.
        val relayReq = driver.nextPollFrames(1.5, 0.0, 1.0, 0.0, 3.0)
        assertEquals(1, relayReq.size)
        assertTrue(relayReq[0].contentEquals(LuxingBMSDriver.RELAY_COMMAND))

        val relayFrame = makeLuxingRelayFrame(79_177L, 4, "JK-BD6A24S10P")
        assertEquals(95, relayFrame.size)
        val (tRelay, rRelay) = driver.ingestNotification(relayFrame, tel, 1700L, 1.7)
        tel = tRelay
        assertEquals(0, rRelay.validFrames)
        assertTrue(rRelay.telemetryUpdated)
        assertEquals(1.0, tel.lastUpdatedUptimeSec ?: 0.0, 1e-6)
        assertEquals(79.67, tel.packVoltageVolts ?: 0.0, 0.005)
        assertEquals("陆行电量计（中继：极空）", tel.detectedProtocolLabel)
        assertEquals("JK-BD6A24S10P", tel.deviceModel)
        assertEquals("达锂", LuxingBMSDriver.relayBrandName(6))
        assertEquals("美顺", LuxingBMSDriver.relayBrandName(34))

        assertTrue(driver.nextPollFrames(3.5, 0.0, 1.0, 1.5, 3.0).isEmpty())
        val rtReq2 = driver.nextPollFrames(4.1, 0.0, 1.0, 1.5, 3.0)
        assertEquals(1, rtReq2.size)
        assertTrue(rtReq2[0].contentEquals(LuxingBMSDriver.REALTIME_COMMAND))

        tel = driver.ingestNotification(realFrame, tel, 4300L, 4.3).first
        val cycReq = driver.nextPollFrames(4.7, 0.0, 4.3, 4.1, 3.0)
        assertEquals(1, cycReq.size)
        assertTrue(cycReq[0].contentEquals(LuxingBMSDriver.CYCLES_COMMAND))

        val cyclesFrame = makeLuxingCyclesFrame(128)
        assertEquals(101, cyclesFrame.size)
        val (tCyc, rCyc) = driver.ingestNotification(cyclesFrame, tel, 4900L, 4.9)
        tel = tCyc
        assertEquals(0, rCyc.validFrames)
        assertTrue(rCyc.telemetryUpdated)
        assertEquals(4.3, tel.lastUpdatedUptimeSec ?: 0.0, 1e-6)
        assertEquals(128, tel.cycleCount)

        // Cycle count 128 -> 0 must update cleanly; 0xFFFF clears cycleCount
        tel = driver.ingestNotification(makeLuxingCyclesFrame(0), tel, 4950L, 4.95).first
        assertEquals(0, tel.cycleCount)
        tel = driver.ingestNotification(makeLuxingCyclesFrame(0xFFFF), tel, 4960L, 4.96).first
        assertNull(tel.cycleCount)
        tel = driver.ingestNotification(cyclesFrame, tel, 4970L, 4.97).first
        assertEquals(128, tel.cycleCount)

        // Info frame (178B) is consumed cleanly without altering telemetry or watchdog liveness
        val infoFrame = makeLuxingModbusReply(ByteArray(LuxingBMSDriver.INFO_BYTE_COUNT) { 0x22 })
        assertEquals(183, infoFrame.size)
        val prevTel = tel
        val (tInfo, rInfo) = driver.ingestNotification(infoFrame, tel, 5000L, 5.0)
        assertEquals(0, rInfo.validFrames)
        assertFalse(rInfo.telemetryUpdated)
        assertEquals(prevTel, tInfo)

        // 5. Charging/discharging sign, signed Int8-40 temp (0x80 rejected), partial cells + explicit extremes,
        //    500/5500 mV boundary alignment, stale-field clearing & out-of-range capacity parity
        val synth = ByteArray(LuxingBMSDriver.REALTIME_BYTE_COUNT)
        synth[0] = 4 // 4S pack with only 1 connected cell + explicit min/max summary
        synth[2] = 2
        synth[3] = 82 // 42°C
        synth[4] = 1
        synth[5] = 0x80.toByte() // signed Int8(-128) - 40 -> invalid (must NOT decode as +88°C)
        synth[7] = 3
        synth[8] = 66 // 26°C
        synth[9] = 0x80.toByte()
        synth[10] = 0xFF.toByte()
        putUInt32LE(synth, 22, 78_890L)
        putUInt32LE(synth, 26, (-1250).toLong() and 0xFFFF_FFFFL) // raw -12.50A (charging) -> +12.50A in BMSTelemetry
        putUInt16LE(synth, 30, 4200)
        putUInt16LE(synth, 32, 500)  // boundary excluded (strictly 501..5499)
        putUInt16LE(synth, 34, 5500) // boundary excluded
        putUInt16LE(synth, 36, 0xFFFF)
        putUInt16LE(synth, 92, 4200)
        putUInt16LE(synth, 94, 3050)
        putUInt16LE(synth, 102, 780)
        synth[106] = 63
        val (tCharge, rCharge) = driver.ingestNotification(makeLuxingModbusReply(synth), tel, 8000L, 8.0)
        tel = tCharge
        assertEquals(1, rCharge.validFrames)
        assertEquals(12.50, tel.currentAmps ?: 0.0, 0.01)
        assertEquals(-(78.89 * 12.50), tel.dischargePowerWatts ?: 0.0, 1.0)
        assertEquals(42.0, tel.mosfetTempC ?: 0.0, 0.1)
        assertEquals(listOf(26.0), tel.temperaturesC)
        assertEquals(listOf(4.2), tel.cellVoltagesVolts)
        assertEquals(3.050, tel.minCellVolts ?: 0.0, 0.001)
        assertEquals(4.200, tel.maxCellVolts ?: 0.0, 0.001)
        assertEquals(1150, tel.deltaCellMillivolts)

        // Polarity inversion must ONLY flip current & power and preserve partial-cell explicit extremes
        val invertedTel = tel.withCurrentPolarity(true)
        assertEquals(-12.50, invertedTel.currentAmps ?: 0.0, 0.01)
        assertEquals(78.89 * 12.50, invertedTel.dischargePowerWatts ?: 0.0, 1.0)
        assertEquals(3.050, invertedTel.minCellVolts ?: 0.0, 0.001)
        assertEquals(4.200, invertedTel.maxCellVolts ?: 0.0, 0.001)
        assertEquals(1150, invertedTel.deltaCellMillivolts)

        // Single-sided valid explicit cell extreme (max valid, min 0xFFFF) preserves maxCellVolts
        val oneSide = ByteArray(LuxingBMSDriver.REALTIME_BYTE_COUNT)
        putUInt32LE(oneSide, 22, 74_000L)
        putUInt32LE(oneSide, 26, 0L)
        putUInt16LE(oneSide, 92, 4180)
        putUInt16LE(oneSide, 94, 0xFFFF)
        oneSide[106] = 70
        val (tOneSide, rOneSide) = driver.ingestNotification(makeLuxingModbusReply(oneSide), tel, 8100L, 8.1)
        tel = tOneSide
        assertEquals(1, rOneSide.validFrames)
        assertEquals(4.180, tel.maxCellVolts ?: 0.0, 0.001)
        assertNull(tel.minCellVolts)
        assertNull(tel.deltaCellMillivolts)

        // Invalid/sentinel transitions MUST clear stale cellCount, temps, MOS temp, current, power, capacity & remainingAh
        val degraded = ByteArray(LuxingBMSDriver.REALTIME_BYTE_COUNT)
        degraded[0] = 0
        putUInt32LE(degraded, 22, 76_000L)
        putUInt32LE(degraded, 26, Int.MAX_VALUE.toLong())
        putUInt16LE(degraded, 92, 0xFFFF)
        putUInt16LE(degraded, 94, 0xFFFF)
        putUInt16LE(degraded, 102, 20_001) // 2000.1Ah out of range -> null
        degraded[106] = 60
        val (tDeg, rDeg) = driver.ingestNotification(makeLuxingModbusReply(degraded), tel, 8200L, 8.2)
        tel = tDeg
        assertEquals(1, rDeg.validFrames)
        assertNull(tel.cellCount)
        assertTrue(tel.cellVoltagesVolts.isEmpty())
        assertNull(tel.minCellVolts)
        assertNull(tel.maxCellVolts)
        assertNull(tel.deltaCellMillivolts)
        assertTrue(tel.temperaturesC.isEmpty())
        assertNull(tel.mosfetTempC)
        assertNull(tel.currentAmps)
        assertNull(tel.dischargePowerWatts)
        assertNull(tel.designCapacityAh)
        assertNull(tel.remainingCapacityAh)
        assertEquals(60, tel.socPercent)

        // Coalesced notification: realtime frame with only current + relay frame must keep telemetryUpdated == true
        val curOnly = ByteArray(LuxingBMSDriver.REALTIME_BYTE_COUNT)
        putUInt32LE(curOnly, 22, 0xFFFF_FFFFL)
        putUInt32LE(curOnly, 26, 500L)
        putUInt16LE(curOnly, 102, 0xFFFF)
        curOnly[106] = 0xFF.toByte()
        val coalesced = makeLuxingModbusReply(curOnly) + makeLuxingRelayFrame(0L, 0, "")
        val (tCoal, rCoal) = driver.ingestNotification(coalesced, tel, 8400L, 8.4)
        tel = tCoal
        assertEquals(1, rCoal.validFrames)
        assertTrue(rCoal.telemetryUpdated)
        assertEquals("陆行电量计", tel.detectedProtocolLabel)
        assertNull(tel.deviceModel)

        // False long-frame header `01 03 B2` (183B) ahead of authentic 113B realtime frame must resync immediately
        val blockedStream = hexBytes("01 03 B2") + realFrame
        val (resyncTel, rResync) = LuxingBMSDriver().ingestNotification(blockedStream, BMSTelemetry(), 1000L, 1.0)
        assertEquals(1, rResync.validFrames)
        assertEquals(79.67, resyncTel.packVoltageVolts ?: 0.0, 0.005)

        // Legitimate fragmented 108B frame matching pending realtime request must NOT be truncated even if its
        // payload happens to embed a CRC-valid 95B relay frame sequence.
        val fragDriver = LuxingBMSDriver()
        fragDriver.initialHandshakeFrames()
        val craftedRelayPayload = ByteArray(LuxingBMSDriver.RELAY_BYTE_COUNT)
        putUInt32LE(craftedRelayPayload, 11, 72_000L) // aligns to outer payload[8 + 3 + 11 = 22] -> 72.0V
        putUInt32LE(craftedRelayPayload, 15, 0L)      // aligns to outer payload[8 + 3 + 15 = 26] -> 0.0A
        val craftedRelayFrame = makeLuxingModbusReply(craftedRelayPayload)
        val decoyPayload = ByteArray(LuxingBMSDriver.REALTIME_BYTE_COUNT)
        craftedRelayFrame.copyInto(decoyPayload, destinationOffset = 8)
        decoyPayload[106] = 75
        val fullDecoyFrame = makeLuxingModbusReply(decoyPayload)
        assertEquals(113, fullDecoyFrame.size)
        var fragTel = BMSTelemetry()
        val (f1, rFrag1) = fragDriver.ingestNotification(fullDecoyFrame.copyOfRange(0, 106), fragTel, 1000L, 1.0)
        fragTel = f1
        assertEquals(0, rFrag1.validFrames)
        val (f2, rFrag2) = fragDriver.ingestNotification(fullDecoyFrame.copyOfRange(106, 113), fragTel, 1100L, 1.1)
        fragTel = f2
        assertEquals(1, rFrag2.validFrames)
        assertEquals(72.0, fragTel.packVoltageVolts ?: 0.0, 0.005)
        assertEquals(75, fragTel.socPercent)

        // Rated-capacity-only 108B frame after lock clears live fields without refreshing watchdog (`validFrames == 0`)
        val capOnlyPayload = ByteArray(LuxingBMSDriver.REALTIME_BYTE_COUNT)
        putUInt32LE(capOnlyPayload, 22, 0xFFFF_FFFFL)
        putUInt32LE(capOnlyPayload, 26, Int.MAX_VALUE.toLong())
        putUInt16LE(capOnlyPayload, 102, 1130) // 113.0Ah static only
        capOnlyPayload[106] = 0xFF.toByte()
        val capOnlyFrame = makeLuxingModbusReply(capOnlyPayload)
        val prevUptime = fragTel.lastUpdatedUptimeSec
        val (fCap, rCapOnly) = fragDriver.ingestNotification(capOnlyFrame, fragTel, 9000L, 9.0)
        assertEquals(0, rCapOnly.validFrames)
        assertTrue(rCapOnly.telemetryUpdated)
        assertNull(fCap.packVoltageVolts)
        assertNull(fCap.currentAmps)
        assertNull(fCap.socPercent)
        assertEquals(113.0, fCap.designCapacityAh ?: 0.0, 0.05)
        assertEquals(prevUptime, fCap.lastUpdatedUptimeSec)

        // AutoDetect on generic FFE0 must NOT lock LuXing during another candidate's probe window (e.g. JK at t=0s)
        val autoProbeOrder = AutoDetectBMSDriver()
        autoProbeOrder.onConnected("GenericFFE0", "FFE0")
        autoProbeOrder.initialHandshakeFrames() // sends JK handshake, NOT LuXing
        val (_, rEarly) = autoProbeOrder.ingestNotification(realFrame, BMSTelemetry(), 500L, 0.5)
        assertEquals(0, rEarly.validFrames)
        assertNull(rEarly.detectedKind)

        // All-sentinel & all-zero 108B frames and pre-realtime 90B/96B frames must be rejected (no false AutoDetect lock)
        val sentinelPayload = ByteArray(LuxingBMSDriver.REALTIME_BYTE_COUNT)
        putUInt32LE(sentinelPayload, 22, 0xFFFF_FFFFL)
        putUInt32LE(sentinelPayload, 26, Int.MAX_VALUE.toLong())
        putUInt16LE(sentinelPayload, 102, 0xFFFF)
        sentinelPayload[106] = 0xFF.toByte()
        val allZero108 = makeLuxingModbusReply(ByteArray(LuxingBMSDriver.REALTIME_BYTE_COUNT))
        val allZero90 = makeLuxingModbusReply(ByteArray(LuxingBMSDriver.RELAY_BYTE_COUNT))
        val allZero96 = makeLuxingModbusReply(ByteArray(LuxingBMSDriver.CYCLES_BYTE_COUNT))
        for (bogus in listOf(makeLuxingModbusReply(sentinelPayload), allZero108, allZero90, allZero96)) {
            val (_, rBogus) = LuxingBMSDriver().ingestNotification(bogus, BMSTelemetry(), 1000L, 1.0)
            assertEquals(0, rBogus.validFrames)
            assertFalse(rBogus.telemetryUpdated)
        }

        // 6. Modbus 0x83 exception BEFORE valid live data must NOT count as valid frame or hijack AutoDetect;
        //    CJ01 devices must exclude LuXing from AutoDetect candidates entirely.
        val exFrame = hexBytes("01 83 02 C0 F1")
        val exDriver = LuxingBMSDriver()
        exDriver.initialHandshakeFrames()
        val (_, rExBefore) = exDriver.ingestNotification(exFrame, BMSTelemetry(), 1000L, 1.0)
        assertEquals(0, rExBefore.validFrames)
        assertTrue(rExBefore.diagnosticMessage != null)

        val autoGuard = AutoDetectBMSDriver()
        autoGuard.onConnected("CJ01-Test", "FFE0")
        for (probeFrame in listOf(exFrame, allZero90, allZero96, allZero108, realFrame)) {
            val (_, rAutoCJ) = autoGuard.ingestNotification(probeFrame, BMSTelemetry(), 1000L, 1.0)
            assertTrue(rAutoCJ.detectedKind != BMSKind.LUXING)
        }

        val (_, rExAfter) = driver.ingestNotification(exFrame, tel, 8500L, 8.5)
        assertEquals(0, rExAfter.validFrames)

        // End-to-end watchdog test: after 1 valid realtime frame, persistent 0x83 + metadata must still trigger reconnect
        val staleTransport = MockBMSBLETransport().apply {
            simulatedDeviceName = "EM2APP-STALE"
            simulatedServiceUUID = "FFE0"
        }
        val staleClockLock = Any()
        var staleNow = 50.0
        var sentRealtimeOnce = false
        val staleClient = SmartBMSBLEClient(
            transport = staleTransport,
            timing = SmartBMSBLEClient.TimingConfig(0.05, 3.0, 5.0, 10.0, 20.0),
            clockSec = { synchronized(staleClockLock) { staleNow } }
        )
        staleTransport.onWriteHook = { frame, _ ->
            when {
                frame.contentEquals(LuxingBMSDriver.REALTIME_COMMAND) -> {
                    if (!sentRealtimeOnce) {
                        sentRealtimeOnce = true
                        staleTransport.simulateNotification(realFrame)
                    } else {
                        staleTransport.simulateNotification(capOnlyFrame)
                        staleTransport.simulateNotification(exFrame)
                    }
                }
                frame.contentEquals(LuxingBMSDriver.RELAY_COMMAND) -> staleTransport.simulateNotification(relayFrame)
                frame.contentEquals(LuxingBMSDriver.CYCLES_COMMAND) -> staleTransport.simulateNotification(cyclesFrame)
            }
        }
        staleClient.connect(BMSConfig(enabled = true, kind = BMSKind.LUXING, deviceNameHint = "EM2APP-STALE", pollIntervalSec = 1.5))
        staleClient.syncBarrier()
        staleClient.syncBarrier()
        staleClient.syncBarrier()
        assertEquals(83, staleClient.telemetry.socPercent)

        repeat(8) {
            synchronized(staleClockLock) { staleNow += 1.0 }
            Thread.sleep(60)
            staleClient.syncBarrier()
        }
        assertTrue(
            "Expected stale watchdog reconnect when realtime stops, got state=${staleClient.state}",
            staleClient.state is BMSConnectionState.Reconnecting
        )
        assertNull(staleClient.telemetry.socPercent)
        staleClient.shutdown()

        // 7. AutoDetect with named EM2APP-E005 prefers FFE2 write and locks on first request
        val namedTransport = MockBMSBLETransport().apply {
            simulatedDeviceName = "EM2APP-E005"
            simulatedServiceUUID = "FFE0"
        }
        val namedClient = SmartBMSBLEClient(
            transport = namedTransport,
            timing = SmartBMSBLEClient.TimingConfig(0.05, 20.0, 5.0, 0.2, 1.0),
            clockSec = { 10.0 }
        )
        namedTransport.onWriteHook = { frame, _ ->
            if (frame.contentEquals(LuxingBMSDriver.REALTIME_COMMAND)) {
                namedTransport.simulateNotification(realFrame)
            }
        }
        namedClient.connect(BMSConfig(enabled = true, kind = BMSKind.AUTO, deviceNameHint = "EM2APP-E005", pollIntervalSec = 3.0))
        namedClient.syncBarrier()
        namedClient.syncBarrier()
        namedClient.syncBarrier()
        assertEquals("FFE2", namedTransport.lastConnectedProfile?.preferredWriteUUIDs?.first())
        assertEquals(BMSKind.LUXING, namedClient.telemetry.detectedKind)
        assertEquals(83, namedClient.telemetry.socPercent)
        namedClient.shutdown()

        // 8. End-to-end AutoDetect on generic FFE0 with renamed LuXing + polarity inversion + strict read-only audit
        val transport = MockBMSBLETransport().apply {
            simulatedDeviceName = "MyCustomMeterEM"
            simulatedServiceUUID = "FFE0"
        }
        val clockLock = Any()
        var nowSec = 120.0
        val client = SmartBMSBLEClient(
            transport = transport,
            timing = SmartBMSBLEClient.TimingConfig(0.05, 25.0, 5.0, 0.2, 1.0),
            clockSec = { synchronized(clockLock) { nowSec } }
        )
        transport.onWriteHook = { frame, _ ->
            when {
                frame.contentEquals(LuxingBMSDriver.REALTIME_COMMAND) -> transport.simulateNotification(realFrame)
                frame.contentEquals(LuxingBMSDriver.RELAY_COMMAND) -> transport.simulateNotification(relayFrame)
                frame.contentEquals(LuxingBMSDriver.CYCLES_COMMAND) -> transport.simulateNotification(cyclesFrame)
            }
        }
        client.connect(BMSConfig(enabled = true, kind = BMSKind.AUTO, deviceNameHint = "MyCustomMeterEM", pollIntervalSec = 3.0))
        client.syncBarrier()
        client.syncBarrier()

        fun advanceAndWait(delta: Double, ready: () -> Boolean) {
            synchronized(clockLock) { nowSec += delta }
            val deadlineMs = System.currentTimeMillis() + 2500L
            while (System.currentTimeMillis() < deadlineMs) {
                client.syncBarrier()
                if (ready()) break
                Thread.sleep(20)
            }
            client.syncBarrier()
        }

        advanceAndWait(2.1) { transport.writtenFrames.any { it.contentEquals(ANTBMSDriver.MODERN_STATUS_COMMAND) } }
        advanceAndWait(2.1) { transport.writtenFrames.any { it.contentEquals(DalyBMSDriver.MODBUS_D2_COMMAND) } }
        advanceAndWait(2.1) { transport.writtenFrames.any { it.contentEquals(YanyangBMSDriver.PACK_COMMAND) } }
        advanceAndWait(2.1) { transport.writtenFrames.any { it.contentEquals(LanbaoBMSDriver.DEFAULT_MAIN_COMMAND) } }
        advanceAndWait(2.1) { client.telemetry.detectedKind == BMSKind.LUXING && client.telemetry.socPercent == 83 }
        advanceAndWait(0.5) { client.telemetry.detectedProtocolLabel == "陆行电量计（中继：极空）" }

        assertEquals(BMSKind.LUXING, client.telemetry.detectedKind)
        assertEquals(83, client.telemetry.socPercent)
        assertEquals(79.67, client.telemetry.packVoltageVolts ?: 0.0, 0.01)
        assertEquals(-0.10, client.telemetry.currentAmps ?: 0.0, 0.01)
        assertEquals("陆行电量计（中继：极空）", client.telemetry.detectedProtocolLabel)

        client.updateConfig(
            BMSConfig(
                enabled = true,
                kind = BMSKind.AUTO,
                deviceNameHint = "MyCustomMeterEM",
                pollIntervalSec = 3.0,
                invertCurrentDirection = true
            )
        )
        client.syncBarrier()
        assertEquals(0.10, client.telemetry.currentAmps ?: 0.0, 0.01)
        assertEquals(-7.967, client.telemetry.dischargePowerWatts ?: 0.0, 0.1)

        val allowedStatic = listOf(
            JikongBMSDriver.DEVICE_INFO_COMMAND,
            JikongBMSDriver.CELL_INFO_COMMAND,
            ANTBMSDriver.MODERN_STATUS_COMMAND,
            ANTBMSDriver.LEGACY_STATUS_COMMAND,
            DalyBMSDriver.MODBUS_D2_COMMAND,
            DalyBMSDriver.MODBUS_81_COMMAND,
            DalyBMSDriver.CLASSIC_A5_COMMAND,
            YanyangBMSDriver.PACK_COMMAND,
            LanbaoBMSDriver.DEFAULT_MAIN_COMMAND
        )
        assertTrue(transport.writtenFrames.isNotEmpty())
        for (frame in transport.writtenFrames) {
            assertTrue(
                "Non-read-only frame emitted during LuXing auto-detect!",
                allowedStatic.any { it.contentEquals(frame) } || LuxingBMSDriver.isPermittedReadOnlyCommand(frame)
            )
        }
        client.shutdown()
    }

    @Test
    fun testSmartBmsBackgroundStandbyPausesPollingAndDefersReconnect() {
        val transport = MockBMSBLETransport().apply {
            simulatedDeviceName = "JK-BMS-Standby"
            simulatedServiceUUID = "FFE0"
        }
        val clockLock = Any()
        var nowSec = 10.0
        val client = SmartBMSBLEClient(
            transport = transport,
            timing = SmartBMSBLEClient.TimingConfig(0.04, 20.0, 5.0, 0.04, 0.08),
            clockSec = { synchronized(clockLock) { nowSec } }
        )
        client.connect(BMSConfig(enabled = true, kind = BMSKind.JIKONG, deviceNameHint = "JK-BMS-Standby", pollIntervalSec = 0.2))
        client.syncBarrier()
        Thread.sleep(100)
        client.syncBarrier()
        assertTrue(transport.writtenFrames.isNotEmpty())

        client.setBackgroundStandbyMode(true)
        client.syncBarrier()
        val writesAtStandby = transport.writtenFrames.size
        synchronized(clockLock) { nowSec += 10.0 }
        Thread.sleep(180)
        client.syncBarrier()
        assertEquals("BMS must not emit poll writes in standby", writesAtStandby, transport.writtenFrames.size)

        val connectsBeforeDrop = transport.connectCount
        transport.simulateUnexpectedDisconnect("后台断链")
        Thread.sleep(180)
        client.syncBarrier()
        assertEquals("BMS must defer reconnect during standby", connectsBeforeDrop, transport.connectCount)

        client.setBackgroundStandbyMode(false)
        val waitReconn = System.currentTimeMillis() + 1000L
        while (System.currentTimeMillis() < waitReconn && transport.connectCount <= connectsBeforeDrop) {
            Thread.sleep(20)
        }
        assertTrue("Exiting BMS standby must resume deferred reconnect", transport.connectCount > connectsBeforeDrop)
        client.shutdown()

        // Connecting while already in standby must defer initial 0x97 handshake until wake
        val bgTransport = MockBMSBLETransport().apply {
            simulatedDeviceName = "JK-BMS-BgConnect"
            simulatedServiceUUID = "FFE0"
        }
        val bgClient = SmartBMSBLEClient(
            transport = bgTransport,
            timing = SmartBMSBLEClient.TimingConfig(0.04, 20.0, 5.0, 0.04, 0.08),
            clockSec = { synchronized(clockLock) { nowSec } }
        )
        bgClient.setBackgroundStandbyMode(true)
        bgClient.connect(BMSConfig(enabled = true, kind = BMSKind.JIKONG, deviceNameHint = "JK-BMS-BgConnect", pollIntervalSec = 0.5))
        bgClient.syncBarrier()
        Thread.sleep(100)
        bgClient.syncBarrier()
        assertTrue(bgClient.state.isConnected)
        assertEquals("Connected-in-standby BMS must not write handshake while suspended", 0, bgTransport.writtenFrames.size)

        bgClient.setBackgroundStandbyMode(false)
        bgClient.syncBarrier()
        assertTrue(
            "Exiting standby after background connect must immediately emit JK 0x97 initialHandshakeFrames",
            bgTransport.writtenFrames.any { it.contentEquals(JikongBMSDriver.DEVICE_INFO_COMMAND) }
        )
        bgClient.shutdown()
    }

    @Test
    fun testAntEndpointsFragmentAlignmentAutoServicesAndSilentChannelAdvance() {
        for (profile in listOf(ANTBMSDriver.BLE_PROFILE, AutoDetectBMSDriver.BLE_PROFILE)) {
            for ((first, second) in listOf("FFE2" to "FFE3", "FFE4" to "FFE5")) {
                val writer = BMSBLECharacteristic(uuid = first, canWrite = true, canNotify = false)
                val reader = BMSBLECharacteristic(uuid = second, canWrite = false, canNotify = true)
                assertEquals(
                    listOf(BMSBLEEndpoints(write = 1, notify = 0)),
                    profile.endpoints("FFE0", listOf(reader, writer))
                )
                val reverse = listOf(
                    BMSBLECharacteristic(uuid = first, canWrite = false, canNotify = true),
                    BMSBLECharacteristic(uuid = second, canWrite = true, canNotify = false)
                )
                assertEquals(
                    listOf(BMSBLEEndpoints(write = 1, notify = 0)),
                    profile.endpoints("FFE0", reverse)
                )
                val duplex = BMSBLECharacteristic(
                    uuid = BMSChecksum.normalizeUUID(second).lowercase(),
                    canWrite = true,
                    canNotify = true
                )
                assertEquals(
                    listOf(BMSBLEEndpoints(write = 0, notify = 0)),
                    profile.endpoints(BMSChecksum.normalizeUUID(first), listOf(duplex))
                )
                assertTrue(profile.endpoints(first, listOf(reader)).isEmpty())
                assertTrue(profile.endpoints("180F", listOf(reader, writer)).isEmpty())
                val legacy = listOf(
                    BMSBLECharacteristic(uuid = "FFE1", canWrite = true, canNotify = false),
                    BMSBLECharacteristic(uuid = "FFE1", canWrite = false, canNotify = true)
                )
                assertEquals(
                    listOf(BMSBLEEndpoints(write = 0, notify = 1), BMSBLEEndpoints(write = 3, notify = 2)),
                    profile.endpoints("FFE0", legacy + listOf(reader, writer))
                )
            }
            val incomplete = listOf(
                BMSBLECharacteristic(uuid = "FFE2", canWrite = true, canNotify = false),
                BMSBLECharacteristic(uuid = "FFE5", canWrite = false, canNotify = true)
            )
            assertTrue(profile.endpoints("FFE0", incomplete).isEmpty())
        }
        assertEquals(listOf("FFE0", "FFE2", "FFE4", "FFF0", "FFF3"), ANTBMSDriver.BLE_PROFILE.allCandidateServiceUUIDs)
        val ffe2Preferred = AutoDetectBMSDriver().bleProfileForDeviceNameHint("BLUE-ANT")
        assertEquals(listOf("FFE0", "FF00", "FFF0", "FFE2", "FFE4", "FFF3"), ffe2Preferred.allCandidateServiceUUIDs)
        assertEquals(
            listOf(BMSBLEEndpoints(write = 1, notify = 0)),
            ffe2Preferred.endpoints(
                "FFE0",
                listOf(
                    BMSBLECharacteristic(uuid = "FFE1", canWrite = true, canNotify = true),
                    BMSBLECharacteristic(uuid = "FFE2", canWrite = true, canNotify = false)
                )
            )
        )
        assertTrue(
            ANTBMSDriver.BLE_PROFILE.endpoints(
                "FFE0",
                listOf(
                    BMSBLECharacteristic(uuid = "2A05", canWrite = false, canNotify = true),
                    BMSBLECharacteristic(uuid = "2B29", canWrite = true, canNotify = false)
                )
            ).isEmpty()
        )
        val anonymous = BLEDiscoveredDevice(
            id = "AA:BB:CC:11:22:33",
            name = "",
            rssi = -58,
            advertisesNUS = false,
            advertisedServiceUUIDs = listOf("FFE4")
        )
        assertNull(BMSDriverRegistry.inferKind(anonymous))
        assertFalse(JikongBMSDriver.BLE_PROFILE.allCandidateServiceUUIDs.contains("FFE4"))

        // FFF0 / FFF3 alternate FFF3-FFF4 channel resolution & fallback ordering (Issue #116)
        for (profile in listOf(ANTBMSDriver.BLE_PROFILE, AutoDetectBMSDriver.BLE_PROFILE)) {
            val fff3Write = BMSBLECharacteristic(uuid = "FFF3", canWrite = true, canNotify = false)
            val fff4Notify = BMSBLECharacteristic(uuid = "FFF4", canWrite = false, canNotify = true)
            assertEquals(
                listOf(BMSBLEEndpoints(write = 1, notify = 0)),
                profile.endpoints("FFF0", listOf(fff4Notify, fff3Write))
            )
            val fff3Notify = BMSBLECharacteristic(uuid = "FFF3", canWrite = false, canNotify = true)
            val fff4Write = BMSBLECharacteristic(uuid = "FFF4", canWrite = true, canNotify = false)
            assertEquals(
                listOf(BMSBLEEndpoints(write = 1, notify = 0)),
                profile.endpoints("FFF0", listOf(fff3Notify, fff4Write))
            )
            val fff4Duplex = BMSBLECharacteristic(uuid = "FFF4", canWrite = true, canNotify = true)
            assertEquals(
                listOf(BMSBLEEndpoints(write = 0, notify = 0)),
                profile.endpoints("FFF3", listOf(fff4Duplex))
            )
            assertEquals(
                listOf(BMSBLEEndpoints(write = 0, notify = 1)),
                profile.endpoints("FFF3", listOf(fff3Write, fff4Notify))
            )
        }
        val fff0Combined = listOf(
            BMSBLECharacteristic(uuid = "FFF1", canWrite = false, canNotify = true),
            BMSBLECharacteristic(uuid = "FFF2", canWrite = true, canNotify = false),
            BMSBLECharacteristic(uuid = "FFF3", canWrite = true, canNotify = false),
            BMSBLECharacteristic(uuid = "FFF4", canWrite = false, canNotify = true)
        )
        assertEquals(
            listOf(BMSBLEEndpoints(write = 1, notify = 0), BMSBLEEndpoints(write = 2, notify = 3)),
            AutoDetectBMSDriver.BLE_PROFILE.endpoints("FFF0", fff0Combined)
        )
        assertTrue(ANTBMSDriver.looksLikeAntDeviceName("ANT-BLE24PHUB"))
        assertTrue(ANTBMSDriver.looksLikeAntDeviceName("ANT-24S100A"))
        assertTrue(ANTBMSDriver.looksLikeAntDeviceName("ANT24P"))
        assertTrue(ANTBMSDriver.looksLikeAntDeviceName("蚂蚁保护板"))
        assertFalse(ANTBMSDriver.looksLikeAntDeviceName("ANTENNA"))
        assertFalse(ANTBMSDriver.looksLikeAntDeviceName("PLANT-01"))
        assertFalse(ANTBMSDriver.looksLikeAntDeviceName(""))
        val antFFF0Device = BLEDiscoveredDevice(
            id = "AA:BB:CC:11:22:44",
            name = "ANT24S-BT",
            rssi = -62,
            advertisesNUS = false,
            advertisedServiceUUIDs = listOf("FFF0")
        )
        assertEquals(BMSKind.ANT, BMSDriverRegistry.inferKind(antFFF0Device)?.first)

        val autoNamedFFF0 = AutoDetectBMSDriver()
        autoNamedFFF0.onConnected("ANT24S-BT", "FFF0")
        assertTrue(autoNamedFFF0.initialHandshakeFrames().single().contentEquals(ANTBMSDriver.MODERN_STATUS_COMMAND))

        val autoFFF3 = AutoDetectBMSDriver()
        autoFFF3.onConnected("", "FFF3")
        assertTrue(autoFFF3.initialHandshakeFrames().single().contentEquals(ANTBMSDriver.MODERN_STATUS_COMMAND))

        val autoRenamedFFF0 = AutoDetectBMSDriver()
        autoRenamedFFF0.onConnected("CustomScreen", "FFF0")
        var probedAnt = false
        var t = 2.5
        while (t <= 14.0) {
            val frames = autoRenamedFFF0.nextPollFrames(t, 0.0, null, t - 2.1, 1.5)
            if (frames.any { it.contentEquals(ANTBMSDriver.MODERN_STATUS_COMMAND) }) {
                probedAnt = true
                break
            }
            t += 2.1
        }
        assertTrue("AutoDetect on FFF0 must probe ANT even when renamed", probedAnt)
        val (fff0Tel, fff0Res) = autoRenamedFFF0.ingestNotification(makeLegacyAntFrame(), BMSTelemetry(), 15_000L, 15.0)
        assertEquals(1, fff0Res.validFrames)
        assertEquals(BMSKind.ANT, fff0Tel.detectedKind)
        assertEquals(41, fff0Tel.socPercent)

        // Split notification chunk starting with header bytes preserves pending 140B frame
        val fragFrame = makeLegacyAntFrame()
        fragFrame[20] = 0xAA.toByte(); fragFrame[21] = 0x55; fragFrame[22] = 0xAA.toByte(); fragFrame[23] = 0xFF.toByte()
        putUInt16BE(fragFrame, 138, BMSChecksum.sum16(fragFrame, 4, 138))
        val fragDriver = ANTBMSDriver()
        val p1 = fragDriver.ingestNotification(fragFrame.copyOfRange(0, 20), BMSTelemetry(), 1000L, 1.0)
        assertEquals(0, p1.second.validFrames)
        val p2 = fragDriver.ingestNotification(fragFrame.copyOfRange(20, fragFrame.size), p1.first, 2000L, 2.0)
        assertEquals(1, p2.second.validFrames)
        assertEquals(41, p2.first.socPercent)

        // Dedicated FFE2 / FFE4 services lock directly onto ANT and ignore command echoes
        for (service in listOf("FFE2", "FFE4")) {
            val auto = AutoDetectBMSDriver()
            auto.onConnected("", service)
            assertTrue(auto.initialHandshakeFrames().single().contentEquals(ANTBMSDriver.MODERN_STATUS_COMMAND))
            val poll = auto.nextPollFrames(103.0, 100.0, null, 100.0, 1.0)
            assertTrue(poll.single().contentEquals(ANTBMSDriver.LEGACY_STATUS_COMMAND))

            val bad = makeLegacyAntFrame().also { it[50] = (it[50].toInt() xor 1).toByte() }
            val ignored = auto.ingestNotification(ANTBMSDriver.MODERN_STATUS_COMMAND + bad, BMSTelemetry(), 3000L, 104.0)
            assertEquals(0, ignored.second.validFrames)
            assertNull(ignored.first.socPercent)

            var cur = BMSTelemetry()
            for (b in makeLegacyAntFrame()) {
                cur = auto.ingestNotification(byteArrayOf(b), cur, 4000L, 105.0).first
            }
            assertEquals(BMSKind.ANT, cur.detectedKind)
            assertEquals(listOf(3.38, 3.39, 3.40, 3.41), cur.cellVoltagesVolts)
            assertEquals(-4.0, cur.temperaturesC.last(), 0.05)
        }

        // Silent channel advances once, resets write mode to WriteWithoutResponse, and normal reconnects on confirmed data loss
        val clockLock = Any()
        var nowSec = 100.0
        val transport = MockBMSBLETransport()
        val client = SmartBMSBLEClient(
            transport = transport,
            timing = SmartBMSBLEClient.TimingConfig(0.05, 5.0, 2.0, 5.0, 5.0),
            clockSec = { synchronized(clockLock) { nowSec } }
        )
        val didFlip = java.util.concurrent.atomic.AtomicBoolean(false)
        val didAdvance = java.util.concurrent.atomic.AtomicBoolean(false)
        val didReconnect = java.util.concurrent.atomic.AtomicBoolean(false)
        transport.onWriteHook = { _, preferWithResp ->
            if (preferWithResp) didFlip.set(true)
        }
        transport.onTryNextReadChannel = {
            transport.clearRecordedWrites()
            transport.onConnected?.invoke("ANT-BLE", transport.simulatedDeviceID, "FFE4")
            didAdvance.set(true)
            true
        }
        client.onStateChanged = { st ->
            if (st is BMSConnectionState.Reconnecting) didReconnect.set(true)
        }
        client.connect(BMSConfig(enabled = true, kind = BMSKind.ANT, deviceNameHint = "ANT-BLE", pollIntervalSec = 1.0))
        client.syncBarrier()
        client.syncBarrier()
        transport.simulateNotification(ANTBMSDriver.MODERN_STATUS_COMMAND)
        client.syncBarrier()
        assertEquals(0L, client.frameStats.first)

        synchronized(clockLock) { nowSec = 103.0 }
        val flipDeadline = System.currentTimeMillis() + 2000L
        while (System.currentTimeMillis() < flipDeadline && !didFlip.get()) Thread.sleep(20)
        assertTrue(didFlip.get())

        synchronized(clockLock) { nowSec = 110.0 }
        val advDeadline = System.currentTimeMillis() + 2000L
        while (System.currentTimeMillis() < advDeadline && !didAdvance.get()) Thread.sleep(20)
        assertTrue(didAdvance.get())
        client.syncBarrier()
        assertEquals(false, transport.writtenModes.firstOrNull())

        transport.simulateNotification(makeLegacyAntFrame())
        client.syncBarrier()
        assertEquals(1, transport.connectCount)
        assertEquals(41, client.telemetry.socPercent)
        assertEquals(1L, client.frameStats.first)

        synchronized(clockLock) { nowSec = 120.0 }
        val recDeadline = System.currentTimeMillis() + 2000L
        while (System.currentTimeMillis() < recDeadline && !didReconnect.get()) Thread.sleep(20)
        assertTrue(didReconnect.get())
        client.syncBarrier()
        assertNull(client.telemetry.socPercent)
        client.shutdown()
    }

    @Test
    fun batteryResolverPreferIntegratedSocWithSmartBmsAndFallbackChain() {
        val resolver = BatteryTelemetryResolver(bmsStaleTimeoutSec = 15.0)
        val bms = BMSTelemetry(
            socPercent = 55,
            packVoltageVolts = 79.44, // 24S LFP 70% OCV (3.31V * 24)
            currentAmps = 0.0,
            deltaCellMillivolts = 12,
            detectedKind = BMSKind.DALY,
            detectedProtocolLabel = "达锂 / 百衡",
            lastUpdatedUptimeSec = 100.0
        ).withRefreshedDerivedMetrics()

        // 1. Default preferIntegratedSOC == false: even with forceVoltageSimulation == true, BMS returns native SOC
        val forceOnlyCfg = BatterySettingsConfig(
            voltagePlatform = BatteryVoltagePlatform.V72,
            batteryChemistry = BatteryChemistry.LFP,
            batteryCapacityAh = 78.0,
            forceVoltageSimulation = true,
            preferIntegratedSOC = false
        )
        val nativeBmsRes = resolver.resolve(
            isDemoMode = false,
            demoPercent = null,
            demoVoltage = null,
            bleConnected = false,
            bleBatteryPercent = null,
            bleVoltageVolts = null,
            blePowerWatts = null,
            xiaohaReading = null,
            config = forceOnlyCfg,
            uptimeSec = 101.0,
            bmsEnabled = true,
            bmsConnected = true,
            bmsTelemetry = bms,
            bmsDeviceName = "LFP-78Ah"
        )
        assertEquals(BatterySourceKind.SMART_BMS, nativeBmsRes.sourceKind)
        assertEquals(55, nativeBmsRes.percent)
        assertFalse(nativeBmsRes.isEstimated)
        assertEquals("BMS 55% | 电压 79.4V", nativeBmsRes.summaryText)

        // 2. Orthogonal semantics: preferIntegratedSOC == true must NOT override vehicle BLE native SOC when BMS is offline
        val integratedCfg = BatterySettingsConfig(
            voltagePlatform = BatteryVoltagePlatform.V72,
            batteryChemistry = BatteryChemistry.LFP,
            batteryCapacityAh = 78.0,
            forceVoltageSimulation = false,
            preferIntegratedSOC = true
        )
        val bleNativeRes = resolver.resolve(
            isDemoMode = false,
            demoPercent = null,
            demoVoltage = null,
            bleConnected = true,
            bleBatteryPercent = 80,
            bleVoltageVolts = 78.5,
            blePowerWatts = 500.0,
            xiaohaReading = null,
            config = integratedCfg,
            uptimeSec = 102.0,
            bmsEnabled = false,
            bmsConnected = false,
            bmsTelemetry = null,
            bmsDeviceName = null
        )
        assertEquals(BatterySourceKind.VEHICLE_BLE, bleNativeRes.sourceKind)
        assertEquals(80, bleNativeRes.percent)
        assertFalse(bleNativeRes.isEstimated)

        // 3. BMS-only 72V 24S LFP 78Ah with preferIntegratedSOC == true
        val bmsResolver = BatteryTelemetryResolver(bmsStaleTimeoutSec = 15.0)
        val freshInitialBms = bms.copy(lastUpdatedUptimeSec = 200.0)
        val initialRes = bmsResolver.resolve(
            isDemoMode = false,
            demoPercent = null,
            demoVoltage = null,
            bleConnected = false,
            bleBatteryPercent = null,
            bleVoltageVolts = null,
            blePowerWatts = null,
            xiaohaReading = null,
            config = integratedCfg,
            uptimeSec = 200.0,
            bmsEnabled = true,
            bmsConnected = true,
            bmsTelemetry = freshInitialBms,
            bmsDeviceName = "LFP-78Ah"
        )
        assertEquals(BatterySourceKind.SMART_BMS, initialRes.sourceKind)
        assertTrue(initialRes.isEstimated)
        assertEquals(70, initialRes.percent)
        assertEquals(72, initialRes.nominalVoltage)
        assertEquals(79.44, initialRes.voltageVolts ?: 0.0, 0.01)
        assertEquals("LFP-78Ah", initialRes.bmsDeviceName)
        assertEquals("达锂 / 百衡", initialRes.bmsProtocolLabel)
        assertEquals(0.0, initialRes.bmsCurrentAmps ?: 99.0, 0.01)
        assertEquals(12, initialRes.bmsDeltaCellMv)
        assertEquals("BMS 估算 ~70% | 电压 79.4V", initialRes.summaryText)

        // Heavy discharge with dischargePowerWatts = null verifies -(V * I) derivation and smooth downward integration
        var lastLoadRes = initialRes
        for (sec in 1..30) {
            val loadBms = bms.copy(
                socPercent = 22,
                packVoltageVolts = 77.0,
                currentAmps = -45.0,
                dischargePowerWatts = null,
                lastUpdatedUptimeSec = 200.0 + sec
            )
            lastLoadRes = bmsResolver.resolve(
                isDemoMode = false,
                demoPercent = null,
                demoVoltage = null,
                bleConnected = false,
                bleBatteryPercent = null,
                bleVoltageVolts = null,
                blePowerWatts = null,
                xiaohaReading = null,
                config = integratedCfg,
                uptimeSec = 200.0 + sec,
                bmsEnabled = true,
                bmsConnected = true,
                bmsTelemetry = loadBms,
                bmsDeviceName = "LFP-78Ah"
            )
        }
        assertTrue(lastLoadRes.isEstimated)
        assertEquals(BatterySourceKind.SMART_BMS, lastLoadRes.sourceKind)
        assertEquals(12, lastLoadRes.bmsDeltaCellMv)
        assertEquals(-45.0, lastLoadRes.bmsCurrentAmps ?: 0.0, 0.01)
        assertTrue(
            "Heavy discharge should stay smooth and drop gently below 70%, got ${lastLoadRes.percent}",
            (lastLoadRes.percent ?: -1) in 60..69
        )

        // Regen / charging (positive current -> negative dischargePowerWatts) must not decrease SOC
        var lastRegenRes = lastLoadRes
        for (sec in 31..60) {
            val regenBms = bms.copy(
                socPercent = 95,
                packVoltageVolts = 80.0,
                currentAmps = 25.0,
                lastUpdatedUptimeSec = 200.0 + sec
            ).withRefreshedDerivedMetrics()
            lastRegenRes = bmsResolver.resolve(
                isDemoMode = false,
                demoPercent = null,
                demoVoltage = null,
                bleConnected = false,
                bleBatteryPercent = null,
                bleVoltageVolts = null,
                blePowerWatts = null,
                xiaohaReading = null,
                config = integratedCfg,
                uptimeSec = 200.0 + sec,
                bmsEnabled = true,
                bmsConnected = true,
                bmsTelemetry = regenBms,
                bmsDeviceName = "LFP-78Ah"
            )
        }
        assertTrue((lastRegenRes.percent ?: 0) >= (lastLoadRes.percent ?: 100))

        // 4. Full BMS disconnect resets estimator so a reconnected charged pack snaps to 100%
        bmsResolver.resolve(
            isDemoMode = false,
            demoPercent = null,
            demoVoltage = null,
            bleConnected = false,
            bleBatteryPercent = null,
            bleVoltageVolts = null,
            blePowerWatts = null,
            xiaohaReading = null,
            config = integratedCfg,
            uptimeSec = 270.0,
            bmsEnabled = true,
            bmsConnected = false,
            bmsTelemetry = null,
            bmsDeviceName = null
        )
        val chargedBms = bms.copy(
            socPercent = 98,
            packVoltageVolts = 84.0,
            currentAmps = 0.0,
            lastUpdatedUptimeSec = 300.0
        ).withRefreshedDerivedMetrics()
        val reconnectedRes = bmsResolver.resolve(
            isDemoMode = false,
            demoPercent = null,
            demoVoltage = null,
            bleConnected = false,
            bleBatteryPercent = null,
            bleVoltageVolts = null,
            blePowerWatts = null,
            xiaohaReading = null,
            config = integratedCfg,
            uptimeSec = 301.0,
            bmsEnabled = true,
            bmsConnected = true,
            bmsTelemetry = chargedBms,
            bmsDeviceName = "LFP-78Ah"
        )
        assertTrue(reconnectedRes.isEstimated)
        assertEquals(100, reconnectedRes.percent)

        // 5. BLE -> BMS input fallback chain: BLE takes priority when connected; dropping BLE keeps BMS estimate warm
        val comboResolver = BatteryTelemetryResolver(bmsStaleTimeoutSec = 15.0)
        val comboBms = bms.copy(
            socPercent = 40,
            packVoltageVolts = 78.48,
            currentAmps = -15.0,
            lastUpdatedUptimeSec = 400.0
        ).withRefreshedDerivedMetrics()
        val bleFirstRes = comboResolver.resolve(
            isDemoMode = false,
            demoPercent = null,
            demoVoltage = null,
            bleConnected = true,
            bleBatteryPercent = 50,
            bleVoltageVolts = 80.64,
            blePowerWatts = 0.0,
            xiaohaReading = null,
            config = integratedCfg,
            uptimeSec = 400.0,
            bmsEnabled = true,
            bmsConnected = true,
            bmsTelemetry = comboBms,
            bmsDeviceName = "LFP-78Ah"
        )
        assertTrue(bleFirstRes.isEstimated)
        assertEquals(90, bleFirstRes.percent)
        assertEquals(78.48, bleFirstRes.voltageVolts ?: 0.0, 0.01)

        val bleDroppedRes = comboResolver.resolve(
            isDemoMode = false,
            demoPercent = null,
            demoVoltage = null,
            bleConnected = false,
            bleBatteryPercent = null,
            bleVoltageVolts = null,
            blePowerWatts = null,
            xiaohaReading = null,
            config = integratedCfg,
            uptimeSec = 401.0,
            bmsEnabled = true,
            bmsConnected = true,
            bmsTelemetry = comboBms.copy(lastUpdatedUptimeSec = 401.0),
            bmsDeviceName = "LFP-78Ah"
        )
        assertTrue(bleDroppedRes.isEstimated)
        assertTrue((bleDroppedRes.percent ?: 0) >= 85)

        // 6. Out-of-traction-range BMS voltage (e.g. 12V aux pack) gracefully falls back to BMS native SOC
        val lowVoltBms = BMSTelemetry(
            socPercent = 88,
            packVoltageVolts = 13.2,
            lastUpdatedUptimeSec = 500.0
        )
        val fallbackNativeRes = BatteryTelemetryResolver().resolve(
            isDemoMode = false,
            demoPercent = null,
            demoVoltage = null,
            bleConnected = false,
            bleBatteryPercent = null,
            bleVoltageVolts = null,
            blePowerWatts = null,
            xiaohaReading = null,
            config = integratedCfg,
            uptimeSec = 501.0,
            bmsEnabled = true,
            bmsConnected = true,
            bmsTelemetry = lowVoltBms,
            bmsDeviceName = "Aux-12V"
        )
        assertEquals(BatterySourceKind.SMART_BMS, fallbackNativeRes.sourceKind)
        assertEquals(88, fallbackNativeRes.percent)
        assertFalse(fallbackNativeRes.isEstimated)
    }
}
