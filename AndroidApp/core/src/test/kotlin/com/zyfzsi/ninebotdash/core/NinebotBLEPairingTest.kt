// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core

import com.zyfzsi.ninebotdash.core.ble.BLEDiscoveredDevice
import com.zyfzsi.ninebotdash.core.ble.InMemoryNinebotCredentialStore
import com.zyfzsi.ninebotdash.core.ble.MockBLETransport
import com.zyfzsi.ninebotdash.core.ble.MockNinebotShortFrameVehicleResponder
import com.zyfzsi.ninebotdash.core.ble.MockNinebotV2VehicleResponder
import com.zyfzsi.ninebotdash.core.ble.NinebotBLEAdvertisement
import com.zyfzsi.ninebotdash.core.ble.NinebotBLEConnectionState
import com.zyfzsi.ninebotdash.core.ble.NinebotBLECredentialPriorityResolver
import com.zyfzsi.ninebotdash.core.ble.NinebotBLECredentialSource
import com.zyfzsi.ninebotdash.core.ble.NinebotBLECredentials
import com.zyfzsi.ninebotdash.core.ble.NinebotBLEPairingClient
import com.zyfzsi.ninebotdash.core.ble.NinebotBLEPairingState
import com.zyfzsi.ninebotdash.core.ble.NinebotBLEPairingTarget
import com.zyfzsi.ninebotdash.core.ble.NinebotBLEProtocolKind
import com.zyfzsi.ninebotdash.core.ble.NinebotBLETelemetryClient
import com.zyfzsi.ninebotdash.core.ble.NinebotBLETransportSwitch
import com.zyfzsi.ninebotdash.core.ble.NinebotDiscoveryEvidence
import com.zyfzsi.ninebotdash.core.ble.NinebotHex
import com.zyfzsi.ninebotdash.core.ble.NinebotV2CryptoException
import com.zyfzsi.ninebotdash.core.ble.NinebotV2SessionCipher
import com.zyfzsi.ninebotdash.core.ble.NinebotVehicleProfile
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicReference
import kotlin.math.abs

class NinebotBLEPairingTest {

    companion object {
        private const val VEC_SN = "N4GSD2412A0001"
        private const val VEC_OLD_KEY_16 = "00112233445566778899aabbccddeeff"
        private val VEC_NEW_KEY_32 = ByteArray(32) { i -> (0xA0 xor i).toByte() }
        private val VEC_AUTH_PARAM = byteArrayOf(
            0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17,
            0x18, 0x19, 0x1A, 0x1B, 0x1C, 0x1D, 0x1E, 0x1F
        )
        private val FORBIDDEN_UI_TERMS = listOf(
            "0x5B", "0x5C", "0x5D", "SET_PWD", "PRE_COMM", "AUTH",
            "V2", "V3", "NUS", "GATT", "UUID", "MTU", "BLE_KEY", "AES"
        )
    }

    private fun fastTiming(
        maxPreReadyProbes: Int = 4,
        buttonTimeoutSec: Double = 2.0,
        maxRecoveries: Int = 2
    ) = NinebotBLEPairingClient.TimingConfig(
        connectTimeoutSec = 1.0,
        preCommRetrySec = 0.06,
        maxPreCommAttempts = 3,
        pairingProbeIntervalSec = 0.05,
        maxPreReadyProbes = maxPreReadyProbes,
        buttonConfirmTimeoutSec = buttonTimeoutSec,
        authRetrySec = 0.06,
        maxAuthAttempts = 3,
        reconnectDelaySec = 0.05,
        maxRecoveryAttempts = maxRecoveries,
        maxPostAckVerifyRecoveries = 1
    )

    private fun withChecksum(payload: ByteArray): ByteArray {
        var sum = 0
        for (b in payload) sum = (sum + (b.toInt() and 0xFF)) and 0xFF
        return payload + byteArrayOf((sum.inv() and 0xFF).toByte())
    }

    @Test
    fun testAdvertisementParsingAllThreeFormatsAndEvidenceMerging() {
        val nbPayload = withChecksum(byteArrayOf(51, 2, 0x04))
        val nbRaw = byteArrayOf(0x4E, 0x42) + nbPayload
        val nbParsed = NinebotBLEAdvertisement.parseRawManufacturerData(nbRaw)
        assertNotNull(nbParsed)
        assertEquals(0x4E42, nbParsed!!.manufacturerIDOnAir)
        assertEquals(2, nbParsed.protocolVersion)
        assertEquals(51, nbParsed.modelCode)
        assertTrue(nbParsed.isPowerConnected)
        assertTrue(nbParsed.supportsLocalPairing)
        assertEquals(nbParsed, NinebotBLEAdvertisement.parse(0x424E, nbPayload))

        val badNb = nbRaw.copyOf().apply { this[lastIndex] = (this[lastIndex].toInt() xor 1).toByte() }
        assertNull(NinebotBLEAdvertisement.parseRawManufacturerData(badNb))

        val ncPayloadV3 = withChecksum(byteArrayOf(0x12, 0x34, 3))
        val ncV3 = NinebotBLEAdvertisement.parse(0x434E, ncPayloadV3)
        assertNotNull(ncV3)
        assertEquals(0x1234, ncV3!!.modelCode)
        assertEquals(3, ncV3.protocolVersion)
        assertTrue(ncV3.supportsLocalPairing)

        val ncV4 = NinebotBLEAdvertisement.parse(0x434E, withChecksum(byteArrayOf(0x12, 0x34, 4)))
        assertNotNull(ncV4)
        assertFalse(ncV4!!.supportsLocalPairing)

        val tlvBody = byteArrayOf(0x83.toByte()) +
            byteArrayOf(((0 shl 5) or 2).toByte(), 0x05, 0x20) +
            byteArrayOf(((1 shl 5) or 14).toByte()) + VEC_SN.toByteArray(Charsets.US_ASCII) +
            byteArrayOf(((2 shl 5) or 16).toByte()) + "PN1234567890ABCD".toByteArray(Charsets.US_ASCII)
        val tlvWithCsum = withChecksum(tlvBody)
        val tlvAdv = NinebotBLEAdvertisement.parse(0x0F1F, tlvWithCsum)
        assertNotNull(tlvAdv)
        assertEquals(3, tlvAdv!!.protocolVersion)
        assertEquals(0x0520, tlvAdv.modelCode)
        assertEquals(16, tlvAdv.advertisedSNLength)
        assertTrue(tlvAdv.supportsLocalPairing)
        assertEquals(tlvAdv, NinebotBLEAdvertisement.parseRawManufacturerData(byteArrayOf(0x1F, 0x0F) + tlvWithCsum))

        var ev = NinebotDiscoveryEvidence()
        ev = ev.merged(localName = "", advertisesNUS = false, advertisement = tlvAdv, isConnectable = null)
        assertTrue(ev.isConnectable)
        assertEquals(tlvAdv, ev.advertisement)
        ev = ev.merged(localName = "Ninebot_E300", advertisesNUS = false, advertisement = null, isConnectable = true)
        assertEquals("Ninebot_E300", ev.localName)

        val eligibleDev = BLEDiscoveredDevice(
            id = "AA:BB:CC:DD:EE:01",
            name = ev.localName,
            rssi = -58,
            advertisesNUS = false,
            ninebotAdvertisement = ev.advertisement,
            isConnectable = ev.isConnectable
        )
        assertTrue(eligibleDev.isNinebotCandidate)
        assertTrue(eligibleDev.supportsOneClickPairing)

        val unsupportedDev = BLEDiscoveredDevice(
            id = "AA:BB:CC:DD:EE:02",
            name = "Ninebot_V4",
            rssi = -60,
            advertisesNUS = true,
            ninebotAdvertisement = ncV4,
            isConnectable = true
        )
        assertTrue(unsupportedDev.isNinebotCandidate)
        assertFalse(unsupportedDev.supportsOneClickPairing)
    }

    @Test
    fun testV2PairingCryptoSecurityGatesAndRollingSerialTransition() {
        val cipher = NinebotV2SessionCipher()

        try {
            cipher.encryptSetPassword(0x04, VEC_NEW_KEY_32)
            fail("Expected InvalidPairingState before pairing activation")
        } catch (_: NinebotV2CryptoException.InvalidPairingState) {
            // expected
        }

        cipher.activateAuthSession(VEC_NEW_KEY_32, VEC_AUTH_PARAM)
        try {
            cipher.encryptSetPassword(0x04, VEC_NEW_KEY_32)
            fail("Expected InvalidPairingState during authenticated session")
        } catch (_: NinebotV2CryptoException.InvalidPairingState) {
            // expected
        }

        cipher.configurePreComm("Ninebot_Test")
        cipher.activatePairingSession("Ninebot_Test", VEC_AUTH_PARAM)

        for (badBoard in listOf(0x01, 0x09, 0x16, 0x23, 0x3E)) {
            try {
                cipher.encryptSetPassword(badBoard, VEC_NEW_KEY_32)
                fail("Expected ForbiddenPairingBoard for board $badBoard")
            } catch (_: NinebotV2CryptoException.ForbiddenPairingBoard) {
                // expected
            }
        }

        try {
            cipher.encryptSetPassword(0x04, ByteArray(16) { 0x11 })
            fail("Expected InvalidKeyLength for 16B key")
        } catch (_: NinebotV2CryptoException.InvalidKeyLength) {
            // expected
        }

        val setPwd = cipher.encryptSetPassword(0x04, VEC_NEW_KEY_32)
        assertEquals(2L, setPwd.counter)
        assertEquals(32 + 13, setPwd.wire.size)

        val verifier = NinebotV2SessionCipher()
        verifier.activatePairingSession("Ninebot_Test", VEC_AUTH_PARAM)
        val decSetPwd = verifier.decryptFrame(setPwd.wire)
        assertEquals(2L, decSetPwd.counter)
        assertEquals(0x5C, decSetPwd.plain[5].toInt() and 0xFF)
        assertArrayEquals(VEC_NEW_KEY_32, decSetPwd.plain.copyOfRange(7, decSetPwd.plain.size))

        cipher.transitionPairingToAuthSession(VEC_NEW_KEY_32, VEC_AUTH_PARAM)
        verifier.transitionPairingToAuthSession(VEC_NEW_KEY_32, VEC_AUTH_PARAM)
        val authFrame = cipher.encryptAuth(0x04, VEC_SN.toByteArray(Charsets.US_ASCII))
        assertEquals(3L, authFrame.counter)

        val decAuth = verifier.decryptFrame(authFrame.wire)
        assertEquals(3L, decAuth.counter)
        assertEquals(0x5D, decAuth.plain[5].toInt() and 0xFF)
        assertArrayEquals(VEC_SN.toByteArray(Charsets.US_ASCII), decAuth.plain.copyOfRange(7, decAuth.plain.size))
    }

    @Test
    fun testEndToEndOneClickPairingAndImmediateTelemetryAuth() {
        val mixedBleName = "Ninebot_F90_ab"
        val transport = MockBLETransport()
        val vehicle = MockNinebotV2VehicleResponder(VEC_SN, VEC_OLD_KEY_16, bleName = mixedBleName).apply {
            preCommIndexToReturn = 0
            preCommExtraTrailingBytes = byteArrayOf(0x00, 0xFF.toByte())
            enablePairingSimulation = true
            pairingReadyDelayProbes = 2
            autoConfirmButtonAfterReadyProbes = null
            setRegisterUInt16LE(0x01, 0x26, 365) // 36.5 km/h
        }
        vehicle.attach(transport)

        val sw = NinebotBLETransportSwitch(transport)
        sw.setActiveMode(NinebotBLETransportSwitch.Mode.PAIRING)

        val pairingClient = NinebotBLEPairingClient(
            transport = sw.pairingPort,
            timing = fastTiming(),
            keyGenerator = { VEC_NEW_KEY_32.copyOf() }
        )
        pairingClient.connectedDeviceIDProvider = { "AA:BB:CC:DD:EE:99" }

        val logs = CopyOnWriteArrayList<String>()
        val readyCount = AtomicInteger(0)
        val readyLatch = CountDownLatch(1)
        val doneLatch = CountDownLatch(1)
        val credsRef = AtomicReference<NinebotBLECredentials?>(null)

        pairingClient.onLog = { logs.add(it) }
        pairingClient.onReadyForButtonPress = {
            if (readyCount.incrementAndGet() == 1) readyLatch.countDown()
        }
        pairingClient.onPairingSucceeded = { creds ->
            credsRef.set(creds)
            doneLatch.countDown()
        }

        pairingClient.startPairing(
            NinebotBLEPairingTarget(
                deviceID = "INITIAL-MAC",
                bleName = mixedBleName,
                bleBoard = 0x04,
                advertisedSNLength = VEC_SN.length
            )
        )

        assertTrue("Expected readyForButtonPress", readyLatch.await(3, TimeUnit.SECONDS))
        assertTrue(pairingClient.state.isReadyForButtonPress)
        assertEquals(1, readyCount.get())

        vehicle.triggerPButtonPress()

        assertTrue("Expected pairing success", doneLatch.await(3, TimeUnit.SECONDS))
        pairingClient.syncBarrier()

        val creds = credsRef.get()!!
        assertEquals(VEC_SN, creds.normalizedSN)
        assertEquals(NinebotHex.encode(VEC_NEW_KEY_32), creds.normalizedBLEKeyHex)
        assertEquals("AA:BB:CC:DD:EE:99", creds.preferredDeviceAddress)
        assertEquals(mixedBleName, creds.preferredDeviceName)
        assertEquals(VEC_SN.length, creds.advertisedSNLength)
        assertArrayEquals(VEC_NEW_KEY_32, vehicle.committedPairingKey)

        val joinedLogs = logs.joinToString("\n").lowercase()
        assertFalse(joinedLogs.contains(NinebotHex.encode(VEC_NEW_KEY_32)))
        assertFalse(joinedLogs.contains(NinebotHex.encode(VEC_AUTH_PARAM)))

        // Immediately switch to telemetry mode and authenticate with the freshly paired credentials
        sw.setActiveMode(NinebotBLETransportSwitch.Mode.TELEMETRY)
        vehicle.enablePairingSimulation = false
        val prevReqCount = vehicle.auditedRequests.size

        val telClient = NinebotBLETelemetryClient(
            transport = sw.telemetryPort,
            timing = NinebotBLETelemetryClient.TimingConfig(
                authTimeoutSec = 1.0,
                requestTimeoutSec = 0.05,
                pollIntervalSec = 0.01
            )
        )
        val speedLatch = CountDownLatch(1)
        telClient.onTelemetryUpdated = { snap ->
            val spd = snap.speedKmh
            if (spd != null && abs(spd - 36.5) < 0.01) {
                speedLatch.countDown()
            }
        }
        telClient.connect(creds, NinebotVehicleProfile.DEFAULT_TWO_WHEELER)
        assertTrue("Expected telemetry speed after pairing", speedLatch.await(3, TimeUnit.SECONDS))
        telClient.disconnect()
        telClient.syncBarrier()
        telClient.shutdown()
        pairingClient.shutdown()

        val telRequests = vehicle.auditedRequests.drop(prevReqCount)
        assertTrue(telRequests.isNotEmpty())
        assertFalse(telRequests.any { it.command == 0x5C })
    }

    @Test
    fun testPairingEarlyPButtonMacErrorAndUnresponsiveAutoRecovery() {
        // Part A: Bad MAC before ready triggers auto-reconnect and succeeds
        val t1 = MockBLETransport()
        val v1 = MockNinebotV2VehicleResponder(VEC_SN, VEC_OLD_KEY_16).apply {
            enablePairingSimulation = true
            corruptPreReadyPairingReplyCount = 1
            autoConfirmButtonAfterReadyProbes = 1
        }
        v1.attach(t1)

        val c1 = NinebotBLEPairingClient(t1, fastTiming(), keyGenerator = { VEC_NEW_KEY_32.copyOf() })
        val sawReconnect1 = AtomicBoolean(false)
        val done1 = CountDownLatch(1)
        c1.onStateChanged = { st ->
            if (st is NinebotBLEPairingState.Reconnecting) sawReconnect1.set(true)
            if (st is NinebotBLEPairingState.Succeeded) done1.countDown()
        }
        c1.startPairing(NinebotBLEPairingTarget("d1", VEC_SN))
        assertTrue(done1.await(3, TimeUnit.SECONDS))
        assertTrue(sawReconnect1.get())
        assertTrue(t1.connectCount >= 2)
        c1.shutdown()

        // Part B: Unresponsive pre-ready probes exhaust maxPreReadyProbes -> auto-reconnects & succeeds
        val t2 = MockBLETransport()
        val v2 = MockNinebotV2VehicleResponder(VEC_SN, VEC_OLD_KEY_16).apply {
            enablePairingSimulation = true
            dropAllPairingProbesForSessions = 1
            autoConfirmButtonAfterReadyProbes = 1
        }
        v2.attach(t2)

        val c2 = NinebotBLEPairingClient(t2, fastTiming(maxPreReadyProbes = 2), keyGenerator = { VEC_NEW_KEY_32.copyOf() })
        val sawReconnect2 = AtomicBoolean(false)
        val done2 = CountDownLatch(1)
        c2.onStateChanged = { st ->
            if (st is NinebotBLEPairingState.Reconnecting) sawReconnect2.set(true)
            if (st is NinebotBLEPairingState.Succeeded) done2.countDown()
        }
        c2.startPairing(NinebotBLEPairingTarget("d2", VEC_SN))
        assertTrue(done2.await(3, TimeUnit.SECONDS))
        assertTrue(sawReconnect2.get())
        assertTrue(t2.connectCount >= 2)
        c2.shutdown()
    }

    @Test
    fun testPairingDisconnectAfterSetPwdAckRecoversDirectlyViaAuth() {
        val transport = MockBLETransport()
        val vehicle = MockNinebotV2VehicleResponder(VEC_SN, VEC_OLD_KEY_16).apply {
            enablePairingSimulation = true
            autoConfirmButtonAfterReadyProbes = 1
            disconnectAfterSetPwdAckOnce = true
        }
        vehicle.attach(transport)

        val client = NinebotBLEPairingClient(transport, fastTiming(), keyGenerator = { VEC_NEW_KEY_32.copyOf() })
        val readyCount = AtomicInteger(0)
        val done = CountDownLatch(1)
        client.onReadyForButtonPress = { readyCount.incrementAndGet() }
        client.onPairingSucceeded = { done.countDown() }

        client.startPairing(NinebotBLEPairingTarget("d3", VEC_SN))
        assertTrue(done.await(3, TimeUnit.SECONDS))
        client.syncBarrier()

        assertEquals(2, transport.connectCount)
        assertEquals(1, readyCount.get())
        val lastPreComm = vehicle.auditedRequests.indexOfLast { it.command == 0x5B }
        assertTrue(lastPreComm >= 0)
        val secondSession = vehicle.auditedRequests.drop(lastPreComm + 1)
        assertFalse(secondSession.any { it.command == 0x5C })
        assertTrue(secondSession.any { it.command == 0x5D })
        client.shutdown()
    }

    @Test
    fun testPairingButtonTimeoutCancellationAndZeroProtocolJargonInUI() {
        val t1 = MockBLETransport()
        val v1 = MockNinebotV2VehicleResponder(VEC_SN, VEC_OLD_KEY_16).apply {
            enablePairingSimulation = true
            autoConfirmButtonAfterReadyProbes = null
        }
        v1.attach(t1)

        val states = CopyOnWriteArrayList<NinebotBLEPairingState>()
        val failLatch = CountDownLatch(1)
        val c1 = NinebotBLEPairingClient(t1, fastTiming(buttonTimeoutSec = 0.35), keyGenerator = { VEC_NEW_KEY_32.copyOf() })
        c1.onStateChanged = { st ->
            states.add(st)
            if (st is NinebotBLEPairingState.Failed) failLatch.countDown()
        }
        c1.startPairing(NinebotBLEPairingTarget("d4", VEC_SN))
        assertTrue(failLatch.await(3, TimeUnit.SECONDS))
        c1.syncBarrier()

        val failedState = c1.state as? NinebotBLEPairingState.Failed
        assertNotNull(failedState)
        assertTrue(failedState!!.message.contains("P 键"))
        assertTrue(failedState.message.contains("超时"))
        for (st in states) {
            val txt = st.statusText
            for (forbidden in FORBIDDEN_UI_TERMS) {
                assertFalse("UI text must not contain '$forbidden': $txt", txt.contains(forbidden))
            }
        }
        c1.shutdown()

        val t2 = MockBLETransport()
        val v2 = MockNinebotV2VehicleResponder(VEC_SN, VEC_OLD_KEY_16).apply {
            enablePairingSimulation = true
            autoConfirmButtonAfterReadyProbes = null
        }
        v2.attach(t2)

        val readyLatch = CountDownLatch(1)
        val succeededCalled = AtomicBoolean(false)
        val c2 = NinebotBLEPairingClient(t2, fastTiming(buttonTimeoutSec = 5.0), keyGenerator = { VEC_NEW_KEY_32.copyOf() })
        c2.onReadyForButtonPress = { readyLatch.countDown() }
        c2.onPairingSucceeded = { succeededCalled.set(true) }
        c2.startPairing(NinebotBLEPairingTarget("d5", VEC_SN))
        assertTrue(readyLatch.await(3, TimeUnit.SECONDS))

        c2.cancelPairing()
        c2.syncBarrier()
        assertEquals(NinebotBLEPairingState.Idle, c2.state)
        assertFalse(succeededCalled.get())
        assertFalse(t2.isConnected)
        c2.shutdown()
    }

    @Test
    fun testTransportSwitchIsolatesTelemetryAndPairing() {
        val underlying = MockBLETransport()
        val sw = NinebotBLETransportSwitch(underlying)

        val telEvents = ArrayList<String>()
        val pairEvents = ArrayList<String>()
        sw.telemetryPort.onConnected = { telEvents.add("connected") }
        sw.telemetryPort.onDisconnected = { telEvents.add("disconnected") }
        sw.telemetryPort.onNotification = { telEvents.add("notify") }
        sw.pairingPort.onConnected = { pairEvents.add("connected") }
        sw.pairingPort.onDisconnected = { pairEvents.add("disconnected") }
        sw.pairingPort.onNotification = { pairEvents.add("notify") }

        assertEquals(NinebotBLETransportSwitch.Mode.TELEMETRY, sw.activeMode)
        sw.pairingPort.connect("p", "SN")
        assertEquals(0, underlying.connectCount)

        sw.telemetryPort.connect("t", "SN")
        underlying.simulateNotification(byteArrayOf(0x01))
        assertEquals(listOf("connected", "notify"), telEvents)
        assertTrue(pairEvents.isEmpty())

        sw.setActiveMode(NinebotBLETransportSwitch.Mode.PAIRING)
        assertEquals(NinebotBLETransportSwitch.Mode.PAIRING, sw.activeMode)
        assertEquals(listOf("connected", "notify", "disconnected"), telEvents)
        assertTrue(pairEvents.isEmpty())

        sw.telemetryPort.writeWithoutResponse(byteArrayOf(0xAA.toByte()))
        assertTrue(underlying.writtenFrames.isEmpty())

        sw.pairingPort.connect("p", "SN")
        sw.pairingPort.writeWithoutResponse(byteArrayOf(0xBB.toByte()))
        underlying.simulateNotification(byteArrayOf(0x02))
        assertEquals(1, underlying.writtenFrames.size)
        assertArrayEquals(byteArrayOf(0xBB.toByte()), underlying.writtenFrames[0])
        assertEquals(listOf("connected", "notify"), pairEvents)
    }

    @Test
    fun testCredentialPriorityResolverAndDualSlotStoreIsolation() {
        val manual = NinebotBLECredentials(sn = VEC_SN, bleKeyHex = VEC_OLD_KEY_16)
        val paired = NinebotBLECredentials(sn = VEC_SN, bleKeyHex = NinebotHex.encode(VEC_NEW_KEY_32))

        val both = NinebotBLECredentialPriorityResolver.orderedCandidates(manual, paired)
        assertEquals(
            listOf(NinebotBLECredentialSource.MANUAL_OFFLINE, NinebotBLECredentialSource.ONE_CLICK_PAIRED),
            both.map { it.source }
        )
        assertEquals(manual, both[0].credentials)
        assertEquals(paired, both[1].credentials)
        assertEquals(
            NinebotBLECredentialSource.MANUAL_OFFLINE,
            NinebotBLECredentialPriorityResolver.primaryCandidate(manual, paired)?.source
        )

        val dupPaired = NinebotBLECredentials(sn = VEC_SN, bleKeyHex = VEC_OLD_KEY_16)
        val dedup = NinebotBLECredentialPriorityResolver.orderedCandidates(manual, dupPaired)
        assertEquals(listOf(NinebotBLECredentialSource.MANUAL_OFFLINE), dedup.map { it.source })

        val pairedOnly = NinebotBLECredentialPriorityResolver.orderedCandidates(null, paired)
        assertEquals(listOf(NinebotBLECredentialSource.ONE_CLICK_PAIRED), pairedOnly.map { it.source })

        val invalidManual = NinebotBLECredentials(sn = "AB", bleKeyHex = "1234")
        val fallbackOnly = NinebotBLECredentialPriorityResolver.orderedCandidates(invalidManual, paired)
        assertEquals(listOf(NinebotBLECredentialSource.ONE_CLICK_PAIRED), fallbackOnly.map { it.source })

        val store = InMemoryNinebotCredentialStore()
        store.saveCredentials(manual)
        store.savePairedCredentials(paired)
        assertEquals(manual, store.loadCredentials())
        assertEquals(paired, store.loadPairedCredentials())

        store.deletePairedCredentials()
        assertEquals(manual, store.loadCredentials())
        assertNull(store.loadPairedCredentials())

        store.savePairedCredentials(paired)
        store.deleteCredentials()
        assertNull(store.loadCredentials())
        assertEquals(paired, store.loadPairedCredentials())
    }

    @Test
    fun testTelemetryClientOfflineFirstPriorityAndPairedFallback() {
        val offlineCreds = NinebotBLECredentials(sn = VEC_SN, bleKeyHex = VEC_OLD_KEY_16)
        val pairedCreds = NinebotBLECredentials(sn = VEC_SN, bleKeyHex = NinebotHex.encode(VEC_NEW_KEY_32))
        val candidates = NinebotBLECredentialPriorityResolver.orderedCandidates(offlineCreds, pairedCreds)
        val fastTelemetryTiming = NinebotBLETelemetryClient.TimingConfig(
            authTimeoutSec = 0.25,
            requestTimeoutSec = 0.25,
            pollIntervalSec = 0.02,
            reconnectBaseDelaySec = 0.05,
            reconnectMaxDelaySec = 0.2
        )

        // Case A: Bike holds offline key -> offline authenticates on attempt 1
        run {
            val transport = MockBLETransport()
            val vehicle = MockNinebotV2VehicleResponder(VEC_SN, VEC_OLD_KEY_16).apply {
                setRegisterUInt16LE(0x01, 0x26, 420)
            }
            vehicle.attach(transport)

            val client = NinebotBLETelemetryClient(transport, fastTelemetryTiming)
            val connectedLatch = CountDownLatch(1)
            client.onStateChanged = { if (it.isConnected) connectedLatch.countDown() }
            client.connect(candidates, NinebotVehicleProfile.DEFAULT_TWO_WHEELER)
            assertTrue("Expected offline key connect", connectedLatch.await(3, TimeUnit.SECONDS))
            client.syncBarrier()

            assertEquals(1, transport.connectCount)
            assertEquals(NinebotBLECredentialSource.MANUAL_OFFLINE, client.activeCredentialSource)
            assertTrue(vehicle.auditedRequests.all { it.command != 0x5C })
            client.disconnect()
            client.syncBarrier()
            assertNull(client.activeCredentialSource)
            client.shutdown()
        }

        // Case B: Bike holds paired key (offline rejected) -> offline tried first, auto-falls back to paired
        run {
            val transport = MockBLETransport()
            val vehicle = MockNinebotV2VehicleResponder(VEC_SN, NinebotHex.encode(VEC_NEW_KEY_32)).apply {
                setRegisterUInt16LE(0x01, 0x26, 515)
            }
            vehicle.attach(transport)

            val client = NinebotBLETelemetryClient(transport, fastTelemetryTiming)
            val observedSources = CopyOnWriteArrayList<NinebotBLECredentialSource>()
            val connectedLatch = CountDownLatch(1)
            client.onActiveCredentialSourceChanged = { src -> if (src != null) observedSources.add(src) }
            client.onStateChanged = { if (it.isConnected) connectedLatch.countDown() }
            client.connect(candidates, NinebotVehicleProfile.DEFAULT_TWO_WHEELER)
            assertTrue("Expected fallback to paired key", connectedLatch.await(4, TimeUnit.SECONDS))
            client.syncBarrier()

            assertEquals(
                listOf(NinebotBLECredentialSource.MANUAL_OFFLINE, NinebotBLECredentialSource.ONE_CLICK_PAIRED),
                observedSources.toList()
            )
            assertEquals(NinebotBLECredentialSource.ONE_CLICK_PAIRED, client.activeCredentialSource)
            assertTrue(transport.connectCount >= 2)
            assertTrue(vehicle.auditedRequests.all { it.command != 0x5C })
            client.shutdown()
        }

        // Case C: Bike holds neither key -> offline tried, paired tried, halts cleanly with KeyInvalid
        run {
            val thirdKey = "7c".repeat(16)
            val transport = MockBLETransport()
            val vehicle = MockNinebotV2VehicleResponder(VEC_SN, thirdKey)
            vehicle.attach(transport)

            val client = NinebotBLETelemetryClient(transport, fastTelemetryTiming)
            val observedSources = CopyOnWriteArrayList<NinebotBLECredentialSource>()
            val invalidLatch = CountDownLatch(1)
            client.onActiveCredentialSourceChanged = { src -> if (src != null) observedSources.add(src) }
            client.onStateChanged = { if (it is NinebotBLEConnectionState.KeyInvalid) invalidLatch.countDown() }
            client.connect(candidates, NinebotVehicleProfile.DEFAULT_TWO_WHEELER)
            assertTrue("Expected KeyInvalid after exhausting candidates", invalidLatch.await(4, TimeUnit.SECONDS))
            client.syncBarrier()

            assertEquals(
                listOf(NinebotBLECredentialSource.MANUAL_OFFLINE, NinebotBLECredentialSource.ONE_CLICK_PAIRED),
                observedSources.toList()
            )
            assertNull(client.activeCredentialSource)
            val st = client.state as? NinebotBLEConnectionState.KeyInvalid
            assertNotNull("Expected KeyInvalid, got ${client.state}", st)
            assertTrue(st!!.message.contains("不匹配"))
            for (forbidden in FORBIDDEN_UI_TERMS) {
                assertFalse("KeyInvalid UI text must not contain '$forbidden': ${st.message}", st.message.contains(forbidden))
            }
            val connectsAtStop = transport.connectCount
            Thread.sleep(200)
            assertEquals("Must stop auto-reconnect after all candidates exhausted", connectsAtStop, transport.connectCount)
            client.shutdown()
        }
    }

    @Test
    fun testPairedCredentialPersistenceGuardsFailureAndTerminalClear() {
        val baseStore = InMemoryNinebotCredentialStore()
        var failPairedSave = false
        val store = object : com.zyfzsi.ninebotdash.core.ble.NinebotCredentialStoreProtocol {
            override fun loadCredentials() = baseStore.loadCredentials()
            override fun saveCredentials(credentials: NinebotBLECredentials) = baseStore.saveCredentials(credentials)
            override fun deleteCredentials() = baseStore.deleteCredentials()
            override fun loadPairedCredentials() = baseStore.loadPairedCredentials()
            override fun savePairedCredentials(credentials: NinebotBLECredentials) {
                if (failPairedSave) throw IllegalStateException("KeystoreUserNotAuthenticated")
                baseStore.savePairedCredentials(credentials)
            }
            override fun deletePairedCredentials() = baseStore.deletePairedCredentials()
            override fun loadProfile() = baseStore.loadProfile()
            override fun saveProfile(profile: NinebotVehicleProfile) = baseStore.saveProfile(profile)
        }

        val manual = NinebotBLECredentials(sn = VEC_SN, bleKeyHex = VEC_OLD_KEY_16)
        val oldPaired = NinebotBLECredentials(sn = VEC_SN, bleKeyHex = "22".repeat(32))
        val newSameBike = NinebotBLECredentials(sn = VEC_SN, bleKeyHex = NinebotHex.encode(VEC_NEW_KEY_32))
        val otherBike = NinebotBLECredentials(sn = "N2GTR2500B9999", bleKeyHex = "33".repeat(32))

        store.saveCredentials(manual)
        store.savePairedCredentials(oldPaired)

        // 1. Keystore failure preserves old paired + manual credentials
        failPairedSave = true
        val failMsg = "车辆已确认配对，但未能将蓝牙凭证存入系统安全存储。请解锁手机后重新配对。"
        val failed = com.zyfzsi.ninebotdash.core.ble.NinebotBLEPairingPersistence.commitPairedCredentials(
            credentials = otherBike,
            previousPaired = oldPaired,
            store = store,
            platformFailureMessage = failMsg
        )
        assertTrue("Expected Failed result, got $failed", failed is com.zyfzsi.ninebotdash.core.ble.NinebotBLEPairingPersistenceResult.Failed)
        val failCast = failed as com.zyfzsi.ninebotdash.core.ble.NinebotBLEPairingPersistenceResult.Failed
        assertEquals(failMsg, failCast.userMessage)
        assertTrue(failCast.underlyingErrorDescription.contains("KeystoreUserNotAuthenticated"))
        for (forbidden in FORBIDDEN_UI_TERMS) {
            assertFalse(failCast.userMessage.contains(forbidden))
        }
        assertEquals(oldPaired, store.loadPairedCredentials())
        assertEquals(manual, store.loadCredentials())

        // 2. Same-vehicle re-pair succeeds with switchedVehicle == false
        failPairedSave = false
        val sameSaved = com.zyfzsi.ninebotdash.core.ble.NinebotBLEPairingPersistence.commitPairedCredentials(
            credentials = newSameBike,
            previousPaired = oldPaired,
            store = store,
            platformFailureMessage = failMsg
        )
        assertEquals(
            com.zyfzsi.ninebotdash.core.ble.NinebotBLEPairingPersistenceResult.Saved(newSameBike, false),
            sameSaved
        )
        assertEquals(newSameBike, store.loadPairedCredentials())

        // 3. Different-vehicle pair succeeds with switchedVehicle == true
        val switchedSaved = com.zyfzsi.ninebotdash.core.ble.NinebotBLEPairingPersistence.commitPairedCredentials(
            credentials = otherBike,
            previousPaired = newSameBike,
            store = store,
            platformFailureMessage = failMsg
        )
        assertEquals(
            com.zyfzsi.ninebotdash.core.ble.NinebotBLEPairingPersistenceResult.Saved(otherBike, true),
            switchedSaved
        )
        assertEquals(otherBike, store.loadPairedCredentials())

        // 4. clearTerminalState immediately clears terminal Succeeded state
        val transport = MockBLETransport()
        val vehicle = MockNinebotV2VehicleResponder(VEC_SN, VEC_OLD_KEY_16).apply {
            enablePairingSimulation = true
            autoConfirmButtonAfterReadyProbes = 1
        }
        vehicle.attach(transport)

        val doneLatch = CountDownLatch(1)
        val client = NinebotBLEPairingClient(transport, fastTiming(), keyGenerator = { VEC_NEW_KEY_32.copyOf() })
        client.onPairingSucceeded = { doneLatch.countDown() }
        client.startPairing(NinebotBLEPairingTarget("d-persist", VEC_SN))
        assertTrue(doneLatch.await(3, TimeUnit.SECONDS))
        assertTrue(client.state is NinebotBLEPairingState.Succeeded)

        client.clearTerminalState()
        assertEquals(NinebotBLEPairingState.Idle, client.state)
        client.syncBarrier()
        assertEquals(NinebotBLEPairingState.Idle, client.state)
        client.shutdown()
    }

    @Test
    fun retriesSilentV2FallbackOnFreshLink() {
        val manual = NinebotBLECredentials.manualOffline(VEC_SN, VEC_OLD_KEY_16)
        val transport = MockBLETransport()
        val short = MockNinebotShortFrameVehicleResponder(VEC_SN, VEC_OLD_KEY_16).apply {
            keyStateToReturn = 3
            includeTLV18InResponse = false
        }
        val v2 = MockNinebotV2VehicleResponder(VEC_SN, VEC_OLD_KEY_16)
        short.attach(transport, fallbackV2Responder = v2)
        val respond = checkNotNull(transport.onWriteHook)
        var probedLink = 0
        var ignoredWrites = 0
        transport.onWriteHook = { frame ->
            // The vehicle ignores V2 for the rest of a link after rejecting the short probe.
            if (probedLink == transport.connectCount) {
                ignoredWrites++
            } else {
                val before = short.auditedRequests.size
                respond(frame)
                if (short.auditedRequests.size > before && short.auditedRequests.last().isShortHandshake) {
                    probedLink = transport.connectCount
                }
            }
        }

        val timing = NinebotBLETelemetryClient.TimingConfig(authTimeoutSec = 0.15, reconnectBaseDelaySec = 0.05)
        val client = NinebotBLETelemetryClient(transport, timing)
        try {
            val resolvedOnLinks = mutableListOf<Int>()
            client.onCredentialProtocolResolved = { source, kind ->
                assertEquals(NinebotBLECredentialSource.MANUAL_OFFLINE, source)
                assertEquals(NinebotBLEProtocolKind.V2_AUTH, kind)
                resolvedOnLinks.add(transport.connectCount)
            }
            val connected = CountDownLatch(1)
            client.onStateChanged = { if (it.isConnected) connected.countDown() }
            client.connect(manual, NinebotVehicleProfile.DEFAULT_TWO_WHEELER)
            assertTrue(connected.await(3, TimeUnit.SECONDS))
            client.syncBarrier()

            assertEquals(2, transport.connectCount)
            assertEquals(1, probedLink)
            assertEquals(1, ignoredWrites)
            assertEquals(listOf(0x5B, 0x5D), v2.auditedRequests.filter { it.isHandshake }.map { it.command })

            val reconnected = CountDownLatch(1)
            client.onStateChanged = { if (it.isConnected) reconnected.countDown() }
            transport.simulateUnexpectedDisconnect()
            assertTrue(reconnected.await(3, TimeUnit.SECONDS))
            client.syncBarrier()
            assertEquals(3, transport.connectCount)
            assertEquals(1, probedLink)
            assertEquals(listOf(0x5B, 0x5D, 0x5B, 0x5D), v2.auditedRequests.filter { it.isHandshake }.map { it.command })
            assertEquals(listOf(2), resolvedOnLinks)
        } finally {
            client.shutdown()
        }
    }

    @Test
    fun unconfirmedV2RetryReturnsToShortFrame() {
        fun checkRecovery(rejectShort: Boolean, refreshWindow: Double? = null, shortRecoversOnLink: Int) {
            val manual = NinebotBLECredentials.manualOffline(VEC_SN, VEC_OLD_KEY_16, refreshWindowMinutes = refreshWindow)
            val transport = MockBLETransport()
            val short = MockNinebotShortFrameVehicleResponder(VEC_SN, VEC_OLD_KEY_16)
            short.attach(transport) // V2 remains silent on every link.
            val timing = NinebotBLETelemetryClient.TimingConfig(authTimeoutSec = 0.15, reconnectBaseDelaySec = 0.05)
            val client = NinebotBLETelemetryClient(transport, timing)
            try {
                val onConnected = transport.onConnected
                transport.onConnected = {
                    val recovering = transport.connectCount >= shortRecoversOnLink
                    short.keyStateToReturn = if (recovering) 0 else 3
                    short.dropAllShortHandshakes = !recovering && !rejectShort
                    onConnected?.invoke()
                }
                val resolved = AtomicBoolean(false)
                client.onCredentialProtocolResolved = { _, _ -> resolved.set(true) }
                val connected = CountDownLatch(1)
                client.onStateChanged = { if (it.isConnected) connected.countDown() }
                client.connect(manual, NinebotVehicleProfile.DEFAULT_TWO_WHEELER)
                assertTrue(connected.await(3, TimeUnit.SECONDS))
                client.syncBarrier()
                assertEquals(shortRecoversOnLink, transport.connectCount)
                assertEquals(2, short.auditedRequests.count { it.isShortHandshake })
                assertEquals(NinebotBLEProtocolKind.SHORT_FRAME_AUTH, client.activeProtocolKind)
                assertFalse("Unconfirmed V2 was persisted", resolved.get())
            } finally {
                client.shutdown()
            }
        }

        checkRecovery(rejectShort = true, shortRecoversOnLink = 3)
        checkRecovery(rejectShort = false, shortRecoversOnLink = 2)
        checkRecovery(rejectShort = true, refreshWindow = 5.0, shortRecoversOnLink = 2)
    }

    @Test
    fun manualOfflineShortFrameHandshakeAndSameLinkV2Fallback() {
        val shortKeyHex = "11223344556677889900aabbccddeeff"
        val v2KeyHex16 = "fedcba98765432100123456789abcdef"
        val v2KeyHex32 = NinebotHex.encode(VEC_NEW_KEY_32)

        // 1. Slot tagging: 32-HEX + standard SN -> SHORT_FRAME_AUTH; 64-HEX -> V2_AUTH; short SN -> V2_AUTH
        val manual16 = NinebotBLECredentials.manualOffline(VEC_SN, shortKeyHex)
        val manual32 = NinebotBLECredentials.manualOffline(VEC_SN, v2KeyHex32)
        val shortSnManual = NinebotBLECredentials.manualOffline("NB01", shortKeyHex)
        assertEquals(com.zyfzsi.ninebotdash.core.ble.NinebotBLEProtocolKind.SHORT_FRAME_AUTH, manual16.protocolKind)
        assertTrue(manual16.isConfigured)
        assertEquals(com.zyfzsi.ninebotdash.core.ble.NinebotBLEProtocolKind.V2_AUTH, manual32.protocolKind)
        assertEquals(com.zyfzsi.ninebotdash.core.ble.NinebotBLEProtocolKind.V2_AUTH, shortSnManual.protocolKind)

        val fastTelTiming = NinebotBLETelemetryClient.TimingConfig(
            authTimeoutSec = 0.15,
            requestTimeoutSec = 0.20,
            pollIntervalSec = 0.02,
            reconnectBaseDelaySec = 0.05,
            reconnectMaxDelaySec = 0.20
        )

        // 2. Direct short-frame (`0x60/0x05 -> 0x60/0x06`) connect + SN-bound reads + TFT 0x71 & 0x06/0xF7 + log sanitization
        run {
            val transport = MockBLETransport()
            val responder = com.zyfzsi.ninebotdash.core.ble.MockNinebotShortFrameVehicleResponder(VEC_SN, shortKeyHex).apply {
                splitHandshakeIntoChunks = 3
                setRegister(0x01, 0x26, 368)
            }
            responder.attach(transport)

            val client = NinebotBLETelemetryClient(transport, fastTelTiming)
            client.configureTFTProjection(true, com.zyfzsi.ninebotdash.core.ble.NinebotTFTProjectionMode.SIMPLE_NAVI)
            client.configureTFTNaviTheme(com.zyfzsi.ninebotdash.core.ble.NinebotTFTNaviThemeAppearance.NIGHT_WHITE)

            val logs = CopyOnWriteArrayList<String>()
            client.onLog = { logs.add(it) }
            val speedLatch = CountDownLatch(1)
            client.onTelemetryUpdated = { snap ->
                val spd = snap.speedKmh
                if (spd != null && kotlin.math.abs(spd - 36.8) < 0.05) {
                    speedLatch.countDown()
                }
            }
            client.connect(manual16, NinebotVehicleProfile.DEFAULT_TWO_WHEELER)
            assertTrue(speedLatch.await(3, TimeUnit.SECONDS))
            client.requestTFTProjectionStart()
            Thread.sleep(120)
            client.syncBarrier()

            assertEquals(1, transport.connectCount)
            assertEquals(com.zyfzsi.ninebotdash.core.ble.NinebotBLEProtocolKind.SHORT_FRAME_AUTH, client.activeProtocolKind)
            assertTrue(responder.auditedRequests.any { it.isShortHandshake && it.command == 0x60 && it.register == 0x05 })
            assertTrue(responder.auditedRequests.any { !it.isShortHandshake && it.command == 0x71 && it.register == 0x00 })
            assertTrue(responder.auditedRequests.any { !it.isShortHandshake && it.command == 0x06 && it.register == 0xF7 })
            assertFalse(responder.auditedRequests.any { it.command == 0x5C })
            assertFalse(logs.joinToString("\n").lowercase().contains(shortKeyHex))
            client.shutdown()
        }

        // 3a. 32-HEX V2 key in manual slot on dual-stack firmware -> 0x60/0x06 rejects, same-link 0x5B/0x5D succeeds & resolves V2_AUTH
        run {
            val transport = MockBLETransport()
            val shortResponder = com.zyfzsi.ninebotdash.core.ble.MockNinebotShortFrameVehicleResponder(VEC_SN, shortKeyHex)
            val v2Responder = MockNinebotV2VehicleResponder(VEC_SN, v2KeyHex16).apply {
                setRegisterUInt16LE(0x01, 0x26, 285)
            }
            shortResponder.attach(transport, v2Responder)

            val manualV2As16 = NinebotBLECredentials.manualOffline(VEC_SN, v2KeyHex16)
            val client = NinebotBLETelemetryClient(transport, fastTelTiming)
            var resolved: Pair<NinebotBLECredentialSource, com.zyfzsi.ninebotdash.core.ble.NinebotBLEProtocolKind>? = null
            val connectedLatch = CountDownLatch(1)
            client.onCredentialProtocolResolved = { src, kind -> resolved = src to kind }
            client.onStateChanged = { st -> if (st.isConnected) connectedLatch.countDown() }
            client.connect(manualV2As16, NinebotVehicleProfile.DEFAULT_TWO_WHEELER)
            assertTrue(connectedLatch.await(3, TimeUnit.SECONDS))
            client.syncBarrier()

            assertEquals(1, transport.connectCount)
            assertEquals(com.zyfzsi.ninebotdash.core.ble.NinebotBLEProtocolKind.V2_AUTH, client.activeProtocolKind)
            assertEquals(NinebotBLECredentialSource.MANUAL_OFFLINE to com.zyfzsi.ninebotdash.core.ble.NinebotBLEProtocolKind.V2_AUTH, resolved)
            client.shutdown()
        }

        // 3b. 32-HEX V2 key in manual slot on V2-only firmware (drops 0x60/0x05) -> timeout falls back on same link
        run {
            val transport = MockBLETransport()
            val v2Only = MockNinebotV2VehicleResponder(VEC_SN, v2KeyHex16).apply {
                setRegisterUInt16LE(0x01, 0x26, 310)
            }
            v2Only.attach(transport)

            val manualV2As16 = NinebotBLECredentials.manualOffline(VEC_SN, v2KeyHex16)
            val client = NinebotBLETelemetryClient(transport, fastTelTiming)
            var resolvedKind: com.zyfzsi.ninebotdash.core.ble.NinebotBLEProtocolKind? = null
            val connectedLatch = CountDownLatch(1)
            client.onCredentialProtocolResolved = { _, kind -> resolvedKind = kind }
            client.onStateChanged = { st -> if (st.isConnected) connectedLatch.countDown() }
            client.connect(manualV2As16, NinebotVehicleProfile.DEFAULT_TWO_WHEELER)
            assertTrue(connectedLatch.await(3, TimeUnit.SECONDS))
            client.syncBarrier()

            assertEquals(1, transport.connectCount)
            assertEquals(com.zyfzsi.ninebotdash.core.ble.NinebotBLEProtocolKind.V2_AUTH, resolvedKind)
            client.shutdown()
        }

        // 4. Packet-loss immunity: single dropped 0x60/0x05 on unpaired vehicle retries cleanly without false KeyInvalid
        run {
            val transport = MockBLETransport()
            val shortResponder = com.zyfzsi.ninebotdash.core.ble.MockNinebotShortFrameVehicleResponder(VEC_SN, shortKeyHex).apply {
                dropShortHandshakeCount = 1
            }
            val unpairedV2 = MockNinebotV2VehicleResponder(VEC_SN, v2KeyHex16).apply {
                preCommIndexToReturn = 0
            }
            shortResponder.attach(transport, unpairedV2)

            val client = NinebotBLETelemetryClient(transport, fastTelTiming)
            val sawInvalid = AtomicBoolean(false)
            val connectedLatch = CountDownLatch(1)
            client.onStateChanged = { st ->
                if (st is NinebotBLEConnectionState.KeyInvalid) sawInvalid.set(true)
                if (st.isConnected) connectedLatch.countDown()
            }
            client.connect(manual16, NinebotVehicleProfile.DEFAULT_TWO_WHEELER)
            assertTrue(connectedLatch.await(3, TimeUnit.SECONDS))
            client.syncBarrier()

            assertFalse(sawInvalid.get())
            assertEquals(com.zyfzsi.ninebotdash.core.ble.NinebotBLEProtocolKind.SHORT_FRAME_AUTH, client.activeProtocolKind)
            client.shutdown()
        }

        // 5. Expired manual short-frame key falls back to oneClickPaired; standalone halts with clean message
        run {
            val transport = MockBLETransport()
            val expiredShort = com.zyfzsi.ninebotdash.core.ble.MockNinebotShortFrameVehicleResponder(VEC_SN, shortKeyHex).apply {
                keyStateToReturn = 2
            }
            val pairedV2 = MockNinebotV2VehicleResponder(VEC_SN, v2KeyHex32)
            expiredShort.attach(transport, pairedV2)

            val pairedCreds = NinebotBLECredentials(sn = VEC_SN, bleKeyHex = v2KeyHex32)
            val candidates = NinebotBLECredentialPriorityResolver.orderedCandidates(manual16, pairedCreds)
            val client = NinebotBLETelemetryClient(transport, fastTelTiming)
            val connectedLatch = CountDownLatch(1)
            client.onStateChanged = { st -> if (st.isConnected) connectedLatch.countDown() }
            client.connect(candidates, NinebotVehicleProfile.DEFAULT_TWO_WHEELER)
            assertTrue(connectedLatch.await(3, TimeUnit.SECONDS))
            client.syncBarrier()

            assertEquals(NinebotBLECredentialSource.ONE_CLICK_PAIRED, client.activeCredentialSource)
            assertEquals(com.zyfzsi.ninebotdash.core.ble.NinebotBLEProtocolKind.V2_AUTH, client.activeProtocolKind)
            client.shutdown()

            val soloTransport = MockBLETransport()
            val soloShort = com.zyfzsi.ninebotdash.core.ble.MockNinebotShortFrameVehicleResponder(VEC_SN, shortKeyHex).apply {
                keyStateToReturn = 2
            }
            val soloUnpaired = MockNinebotV2VehicleResponder(VEC_SN, v2KeyHex16).apply {
                preCommIndexToReturn = 0
            }
            soloShort.attach(soloTransport, soloUnpaired)

            val soloClient = NinebotBLETelemetryClient(soloTransport, fastTelTiming)
            val invalidLatch = CountDownLatch(1)
            soloClient.onStateChanged = { st -> if (st is NinebotBLEConnectionState.KeyInvalid) invalidLatch.countDown() }
            soloClient.connect(manual16, NinebotVehicleProfile.DEFAULT_TWO_WHEELER)
            assertTrue(invalidLatch.await(3, TimeUnit.SECONDS))
            soloClient.syncBarrier()

            val st = soloClient.state
            assertTrue("Expected KeyInvalid, got $st", st is NinebotBLEConnectionState.KeyInvalid)
            val msg = (st as NinebotBLEConnectionState.KeyInvalid).message
            assertTrue(msg.contains("过期"))
            for (forbidden in FORBIDDEN_UI_TERMS) {
                assertFalse(msg.contains(forbidden))
            }
            soloClient.shutdown()
        }
    }

    @Test
    fun structuredManualCredentialPayloadAndLocalExpiryFallback() {
        val kKey = byteArrayOf(0x61, 0x70, 0x70, 0x45, 0x6E, 0x63).toString(Charsets.UTF_8)
        val kIssued = byteArrayOf(0x65, 0x66, 0x54, 0x69, 0x6D, 0x65, 0x73, 0x74, 0x61, 0x6D, 0x70).toString(Charsets.UTF_8)
        val kValidity = byteArrayOf(0x65, 0x78, 0x54, 0x69, 0x6D, 0x65).toString(Charsets.UTF_8)
        val kRefresh = byteArrayOf(0x72, 0x65, 0x54, 0x69, 0x6D, 0x65).toString(Charsets.UTF_8)
        val sampleHex = "11223344556677889900aabbccddeeff"

        val nestedJson = """
            {"code":0,"extra":[1,true,null],"data":{"$kKey":"${sampleHex.uppercase()}","$kIssued":1800000000000,"$kValidity":43200,"$kRefresh":1440,"sn":"n4gsd2412a0099"}}
        """.trimIndent()
        val parsed = com.zyfzsi.ninebotdash.core.ble.NinebotBLECredentialParser.parseManualCredentialInput(nestedJson)
        assertTrue(parsed.wasStructuredPayload)
        assertEquals(sampleHex, parsed.bleKeyHex)
        assertEquals("N4GSD2412A0099", parsed.extractedSN)
        assertEquals(1_800_000_000.0, parsed.issuedAtEpochSec ?: 0.0, 0.001)
        assertEquals(43200.0, parsed.validityDurationRaw ?: 0.0, 0.001)
        assertEquals(1440.0, parsed.refreshWindowMinutes ?: 0.0, 0.001)

        val creds = NinebotBLECredentials.manualOffline(
            sn = parsed.extractedSN.orEmpty(),
            bleKeyHex = parsed.bleKeyHex,
            issuedAtEpochSec = parsed.issuedAtEpochSec,
            validityDurationRaw = parsed.validityDurationRaw,
            refreshWindowMinutes = parsed.refreshWindowMinutes
        )
        assertEquals(com.zyfzsi.ninebotdash.core.ble.NinebotBLEProtocolKind.SHORT_FRAME_AUTH, creds.protocolKind)
        val activeNow = 1_800_086_400.0
        assertFalse(creds.isExpired(activeNow))
        assertEquals(29, creds.daysUntilExpiry(activeNow))
        assertTrue(creds.authorizationStatusSummary(activeNow).contains("29"))

        val expiredNow = 1_803_000_000.0
        assertTrue(creds.isExpired(expiredNow))
        assertEquals("已过期", creds.authorizationStatusSummary(expiredNow))

        try {
            com.zyfzsi.ninebotdash.core.ble.NinebotBLECredentialParser.parseManualCredentialInput("""{"key":"11223344556677889900aabbccddeeff"}""")
            org.junit.Assert.fail("Expected MissingKeyInPayload")
        } catch (e: com.zyfzsi.ninebotdash.core.ble.NinebotBLEConfigException.MissingKeyInPayload) {
            // expected
        }

        try {
            com.zyfzsi.ninebotdash.core.ble.NinebotBLECredentialParser.parseManualCredentialInput("""{"data":{"broken"""")
            org.junit.Assert.fail("Expected MalformedCredentialPayload")
        } catch (e: com.zyfzsi.ninebotdash.core.ble.NinebotBLEConfigException.MalformedCredentialPayload) {
            // expected
        }

        // Locally expired manual JSON credential skips radio when standalone, and falls back to oneClickPaired when present
        val pastCreds = NinebotBLECredentials.manualOffline(
            sn = VEC_SN,
            bleKeyHex = sampleHex,
            issuedAtEpochSec = 1_700_000_000.0,
            validityDurationRaw = 60.0
        )
        val soloTransport = MockBLETransport()
        val soloClient = NinebotBLETelemetryClient(soloTransport)
        val invalidLatch = CountDownLatch(1)
        soloClient.onStateChanged = { st -> if (st is NinebotBLEConnectionState.KeyInvalid) invalidLatch.countDown() }
        soloClient.connect(pastCreds, NinebotVehicleProfile.DEFAULT_TWO_WHEELER)
        assertTrue(invalidLatch.await(2, TimeUnit.SECONDS))
        soloClient.syncBarrier()
        assertEquals(0, soloTransport.connectCount)
        soloClient.shutdown()

        val fallbackTransport = MockBLETransport()
        val v2KeyHex = NinebotHex.encode(VEC_NEW_KEY_32)
        val pairedV2 = MockNinebotV2VehicleResponder(VEC_SN, v2KeyHex)
        pairedV2.attach(fallbackTransport)
        val pairedCreds = NinebotBLECredentials(sn = VEC_SN, bleKeyHex = v2KeyHex)
        val candidates = NinebotBLECredentialPriorityResolver.orderedCandidates(pastCreds, pairedCreds)
        val fallbackClient = NinebotBLETelemetryClient(fallbackTransport)
        val connectedLatch = CountDownLatch(1)
        fallbackClient.onStateChanged = { st -> if (st.isConnected) connectedLatch.countDown() }
        fallbackClient.connect(candidates, NinebotVehicleProfile.DEFAULT_TWO_WHEELER)
        assertTrue(connectedLatch.await(2, TimeUnit.SECONDS))
        fallbackClient.syncBarrier()
        assertEquals(1, fallbackTransport.connectCount)
        assertEquals(NinebotBLECredentialSource.ONE_CLICK_PAIRED, fallbackClient.activeCredentialSource)
        fallbackClient.shutdown()
    }
}
