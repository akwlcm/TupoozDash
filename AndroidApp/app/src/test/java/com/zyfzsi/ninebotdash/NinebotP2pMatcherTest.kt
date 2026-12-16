// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash

import com.zyfzsi.ninebotdash.stream.NinebotP2pManager
import com.zyfzsi.ninebotdash.stream.P2pPeerItem
import com.zyfzsi.ninebotdash.stream.SavedP2pDashboard
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class NinebotP2pMatcherTest {

    @Test
    fun testRealScooterBleAndP2pMacProximityMatching() {
        // Synthetic combo-chip sample: BLE FD:CC:01:10:20:30 vs P2P GO 3c:cb:01:10:20:33 (delta = 3)
        assertTrue(NinebotP2pManager.macMatchesVehicleBle("3c:cb:01:10:20:33", "FD:CC:01:10:20:30"))
        assertTrue(NinebotP2pManager.macMatchesVehicleBle("FD:CC:01:10:20:30", "FD:CC:01:10:20:30"))
        // Lower-32-bit wrap across last octet boundary (0xFE -> 0x02, delta = 4)
        assertTrue(NinebotP2pManager.macMatchesVehicleBle("3c:cb:01:10:21:02", "FD:CC:01:10:20:FE"))
        // Unrelated nearby vehicle / device MAC must not match
        assertFalse(NinebotP2pManager.macMatchesVehicleBle("02:0a:f5:00:11:22", "FD:CC:01:10:20:30"))
        assertFalse(NinebotP2pManager.macMatchesVehicleBle("3c:cb:01:10:20:ff", "FD:CC:01:10:20:30"))
    }

    @Test
    fun testRejectsAnonymizedAndInvalidMacs() {
        assertNull(NinebotP2pManager.parseMacBytes("02:00:00:00:00:00"))
        assertNull(NinebotP2pManager.parseMacBytes("00:00:00:00:00:00"))
        assertNull(NinebotP2pManager.parseMacBytes("invalid"))
        assertNotNull(NinebotP2pManager.parseMacBytes("3c:cb:01:10:20:33"))
        assertFalse(NinebotP2pManager.macMatchesVehicleBle("02:00:00:00:00:00", "02:00:00:00:00:00"))
    }

    @Test
    fun testDirectSoftApVerificationAcceptsNinebotAndRejectsMiracastTv() {
        assertTrue(NinebotP2pManager.looksLikeNinebotDirectName("DIRECT-9c4hDemo1"))
        assertTrue(NinebotP2pManager.looksLikeNinebotDirectSoftAp("DIRECT-9c4hDemo1", "192.168.1.1"))
        // Standard Miracast TVs use a second hyphen and 192.168.49.1
        assertFalse(NinebotP2pManager.looksLikeNinebotDirectName("DIRECT-AB-SamsungTV"))
        assertFalse(NinebotP2pManager.looksLikeNinebotDirectSoftAp("DIRECT-AB-SamsungTV", "192.168.49.1"))
        assertFalse(NinebotP2pManager.looksLikeNinebotDirectSoftAp("DIRECT-9c4hDemo1", "192.168.49.1"))
        // Unrelated car infotainment P2P
        assertFalse(NinebotP2pManager.looksLikeNinebotDashboard("CAR-INFOTAINMENT-001"))
        assertFalse(NinebotP2pManager.looksLikeNinebotDirectName("CAR-INFOTAINMENT-001"))
    }

    @Test
    fun testFindReconnectTargetPriorityAndIsolation() {
        val saved = SavedP2pDashboard(name = "DIRECT-9c4hDemo2", address = "3c:cb:01:aa:bb:13")
        val exactMacPeer = P2pPeerItem(
            deviceName = "DIRECT-9c4hNew99",
            deviceAddress = "3C:CB:01:AA:BB:13",
            status = 3,
            looksLikeNinebot = true
        )
        val bleProxPeer = P2pPeerItem(
            deviceName = "DIRECT-9c4hOther",
            deviceAddress = "3c:cb:01:aa:bb:14", // delta=4 from BLE FD:CC:01:AA:BB:10
            status = 3,
            looksLikeNinebot = true,
            matchedVehicleBleMac = true
        )
        val nameOnlyPeer = P2pPeerItem(
            deviceName = "DIRECT-9c4hDemo2",
            deviceAddress = "3c:cb:01:99:88:77",
            status = 3,
            looksLikeNinebot = true
        )
        val unrelatedPeer = P2pPeerItem(
            deviceName = "DIRECT-AB-SamsungTV",
            deviceAddress = "02:0a:f5:00:11:22",
            status = 3,
            looksLikeNinebot = false
        )

        // 1. Exact saved MAC takes top priority
        assertEquals(
            exactMacPeer,
            NinebotP2pManager.findReconnectTarget(
                peers = listOf(unrelatedPeer, nameOnlyPeer, bleProxPeer, exactMacPeer),
                saved = saved,
                knownVehicleBleMac = "FD:CC:01:AA:BB:10"
            )
        )

        // 2. When saved P2P MAC is absent, same-chip BLE MAC proximity wins over name-only
        assertEquals(
            bleProxPeer,
            NinebotP2pManager.findReconnectTarget(
                peers = listOf(unrelatedPeer, nameOnlyPeer, bleProxPeer),
                saved = saved,
                knownVehicleBleMac = "FD:CC:01:AA:BB:10"
            )
        )

        // 3. When BLE MAC is unavailable, exact saved DIRECT name matches
        assertEquals(
            nameOnlyPeer,
            NinebotP2pManager.findReconnectTarget(
                peers = listOf(unrelatedPeer, nameOnlyPeer),
                saved = saved,
                knownVehicleBleMac = null
            )
        )

        // 4. Unrelated nearby P2P devices are never matched
        assertNull(
            NinebotP2pManager.findReconnectTarget(
                peers = listOf(unrelatedPeer),
                saved = saved,
                knownVehicleBleMac = "FD:CC:01:AA:BB:10"
            )
        )
    }

    @Test
    fun testStreamP2pAutoRecoveryPolicyAndBackoff() {
        assertEquals(1_500L, NinebotP2pManager.streamRecoveryDelayMs(0))
        assertEquals(3_000L, NinebotP2pManager.streamRecoveryDelayMs(1))
        assertEquals(6_000L, NinebotP2pManager.streamRecoveryDelayMs(2))
        assertEquals(12_000L, NinebotP2pManager.streamRecoveryDelayMs(3))
        assertEquals(20_000L, NinebotP2pManager.streamRecoveryDelayMs(4))
        assertEquals(20_000L, NinebotP2pManager.streamRecoveryDelayMs(25))

        // Mid-stream P2P drop while vehicle is ON (or power unknown) MUST auto-recover
        assertTrue(
            NinebotP2pManager.shouldAutoRecoverDuringStream(
                isNinebotBrand = true,
                isStreamingToNinebot = true,
                isP2pLinkMode = true,
                isGroupFormed = false,
                isStreamHeartbeatConnected = false,
                isP2pConnecting = false,
                hasSavedDashboard = true,
                hasP2pPermissions = true,
                vehiclePoweredOn = true,
                userCancelledRecovery = false
            )
        )
        assertTrue(
            NinebotP2pManager.shouldAutoRecoverDuringStream(
                isNinebotBrand = true,
                isStreamingToNinebot = true,
                isP2pLinkMode = true,
                isGroupFormed = false,
                isStreamHeartbeatConnected = false,
                isP2pConnecting = false,
                hasSavedDashboard = true,
                hasP2pPermissions = true,
                vehiclePoweredOn = null,
                userCancelledRecovery = false
            )
        )
        // Confirmed parked / powered OFF pauses auto-reconnect to save battery
        assertFalse(
            NinebotP2pManager.shouldAutoRecoverDuringStream(
                isNinebotBrand = true,
                isStreamingToNinebot = true,
                isP2pLinkMode = true,
                isGroupFormed = false,
                isStreamHeartbeatConnected = false,
                isP2pConnecting = false,
                hasSavedDashboard = true,
                hasP2pPermissions = true,
                vehiclePoweredOn = false,
                userCancelledRecovery = false
            )
        )
        // Live S5 dashboard Wi-Fi hotspot heartbeat skips unnecessary P2P scan
        assertFalse(
            NinebotP2pManager.shouldAutoRecoverDuringStream(
                isNinebotBrand = true,
                isStreamingToNinebot = true,
                isP2pLinkMode = true,
                isGroupFormed = false,
                isStreamHeartbeatConnected = true,
                isP2pConnecting = false,
                hasSavedDashboard = true,
                hasP2pPermissions = true,
                vehiclePoweredOn = true,
                userCancelledRecovery = false
            )
        )
        // User manual disconnect or non-P2P mode disables stream auto-recovery
        assertFalse(
            NinebotP2pManager.shouldAutoRecoverDuringStream(
                isNinebotBrand = true,
                isStreamingToNinebot = true,
                isP2pLinkMode = true,
                isGroupFormed = false,
                isStreamHeartbeatConnected = false,
                isP2pConnecting = false,
                hasSavedDashboard = true,
                hasP2pPermissions = true,
                vehiclePoweredOn = true,
                userCancelledRecovery = true
            )
        )
        assertFalse(
            NinebotP2pManager.shouldAutoRecoverDuringStream(
                isNinebotBrand = true,
                isStreamingToNinebot = true,
                isP2pLinkMode = false,
                isGroupFormed = false,
                isStreamHeartbeatConnected = false,
                isP2pConnecting = false,
                hasSavedDashboard = true,
                hasP2pPermissions = true,
                vehiclePoweredOn = true,
                userCancelledRecovery = false
            )
        )
    }
}
