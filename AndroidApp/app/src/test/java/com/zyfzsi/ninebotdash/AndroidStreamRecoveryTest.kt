// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash

import com.zyfzsi.ninebotdash.core.stream.NinebotTransportCodec
import com.zyfzsi.ninebotdash.stream.AndroidNetworkAddress
import com.zyfzsi.ninebotdash.stream.AndroidNetworkAddress.InterfaceIPv4
import com.zyfzsi.ninebotdash.stream.AndroidNetworkAddress.NetworkCandidate
import com.zyfzsi.ninebotdash.stream.AndroidNinebotStreamer
import com.zyfzsi.ninebotdash.stream.NinebotUdpSocket
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.net.DatagramSocket
import java.net.InetAddress

class AndroidStreamRecoveryTest {

    @Test
    fun testP2pDisconnectedNeverFallsBackToUnrelatedWlan() {
        // Exact Issue #8 post-disconnect interface table: p2p0 vanished, ordinary Wi-Fi wlan0 & VPN tun0 present
        val afterDrop1 = listOf(
            InterfaceIPv4("wlan0", "192.168.0.130"),
            InterfaceIPv4("tun0", "172.19.0.1"),
            InterfaceIPv4("rmnet_data3", "10.65.80.235")
        )
        assertNull(
            AndroidNetworkAddress.selectLocalIPv4(
                interfaces = afterDrop1,
                targetIp = "192.168.1.1",
                preferP2p = true,
                preferredInterfaceName = "p2p0"
            )
        )

        val afterDrop2 = listOf(
            InterfaceIPv4("wlan0", "172.18.136.239"),
            InterfaceIPv4("rmnet_data5", "10.105.129.233")
        )
        assertNull(
            AndroidNetworkAddress.selectLocalIPv4(
                interfaces = afterDrop2,
                targetIp = "192.168.1.1",
                preferP2p = true,
                preferredInterfaceName = "p2p0"
            )
        )
    }

    @Test
    fun testWorkingP2pAndManualWifiSelectionUnchanged() {
        // S1: Standard P2P with simultaneous ordinary Wi-Fi
        val dualInterfaces = listOf(
            InterfaceIPv4("wlan0", "192.168.0.130"),
            InterfaceIPv4("p2p0", "192.168.1.2"),
            InterfaceIPv4("tun0", "172.19.0.1")
        )
        assertEquals(
            "192.168.1.2",
            AndroidNetworkAddress.selectLocalIPv4(dualInterfaces, "192.168.1.1", preferP2p = true, preferredInterfaceName = "p2p0")
        )

        // S2: Non-standard P2P interface name on same /24 subnet (e.g. swlan0 or wlan1)
        val quirkyRom = listOf(
            InterfaceIPv4("wlan0", "192.168.0.130"),
            InterfaceIPv4("swlan0", "192.168.49.12")
        )
        assertEquals(
            "192.168.49.12",
            AndroidNetworkAddress.selectLocalIPv4(quirkyRom, "192.168.49.1", preferP2p = true, preferredInterfaceName = null)
        )

        // S5: P2P mode when device is actually on dashboard 192.168.1.x Wi-Fi
        val manualDashOnP2pMode = listOf(InterfaceIPv4("wlan0", "192.168.1.2"))
        assertEquals(
            "192.168.1.2",
            AndroidNetworkAddress.selectLocalIPv4(manualDashOnP2pMode, "192.168.1.1", preferP2p = true, preferredInterfaceName = null)
        )

        // P2P active on a different /24 still resolves via p2p* fallback
        val p2pDifferentSubnet = listOf(
            InterfaceIPv4("wlan0", "192.168.0.130"),
            InterfaceIPv4("p2p-wlan0-0", "192.168.49.15")
        )
        assertEquals(
            "192.168.49.15",
            AndroidNetworkAddress.selectLocalIPv4(p2pDifferentSubnet, "192.168.50.1", preferP2p = true, preferredInterfaceName = null)
        )

        // S4: Manual Wi-Fi AP / custom-routed cross-subnet IP still resolves wlan0
        val routedManual = listOf(
            InterfaceIPv4("wlan0", "192.168.0.130"),
            InterfaceIPv4("rmnet_data5", "10.105.129.233")
        )
        assertEquals(
            "192.168.0.130",
            AndroidNetworkAddress.selectLocalIPv4(routedManual, "10.0.0.5", preferP2p = false, preferredInterfaceName = null)
        )

        // S7: Loopback target
        assertEquals(
            "127.0.0.1",
            AndroidNetworkAddress.selectLocalIPv4(routedManual, "127.0.0.1", preferP2p = true, preferredInterfaceName = "p2p0")
        )
    }

    @Test
    fun testSameSubnet24Matching() {
        assertTrue(AndroidNetworkAddress.isSameSubnet24("192.168.1.2", "192.168.1.1"))
        assertTrue(AndroidNetworkAddress.isSameSubnet24(" 192.168.49.23 ", "192.168.49.1"))
        assertFalse(AndroidNetworkAddress.isSameSubnet24("192.168.0.130", "192.168.1.1"))
        assertFalse(AndroidNetworkAddress.isSameSubnet24("172.18.136.239", "192.168.1.1"))
        assertFalse(AndroidNetworkAddress.isSameSubnet24(null, "192.168.1.1"))
        assertFalse(AndroidNetworkAddress.isSameSubnet24("auto", "192.168.1.1"))
        assertFalse(AndroidNetworkAddress.isSameSubnet24("192.168.1.999", "192.168.1.1"))
    }

    @Test
    fun testSteppedRecoveryCooldown() {
        assertEquals(2.0, AndroidNinebotStreamer.recoveryCooldownSec(inStartupHandshake = true, consecutiveNoReplyRecoveries = 0), 0.001)
        assertEquals(2.0, AndroidNinebotStreamer.recoveryCooldownSec(inStartupHandshake = true, consecutiveNoReplyRecoveries = 10), 0.001)
        assertEquals(6.0, AndroidNinebotStreamer.recoveryCooldownSec(inStartupHandshake = false, consecutiveNoReplyRecoveries = 0), 0.001)
        assertEquals(6.0, AndroidNinebotStreamer.recoveryCooldownSec(inStartupHandshake = false, consecutiveNoReplyRecoveries = 1), 0.001)
        assertEquals(6.0, AndroidNinebotStreamer.recoveryCooldownSec(inStartupHandshake = false, consecutiveNoReplyRecoveries = 2), 0.001)
        assertEquals(15.0, AndroidNinebotStreamer.recoveryCooldownSec(inStartupHandshake = false, consecutiveNoReplyRecoveries = 3), 0.001)
        assertEquals(30.0, AndroidNinebotStreamer.recoveryCooldownSec(inStartupHandshake = false, consecutiveNoReplyRecoveries = 4), 0.001)
        assertEquals(30.0, AndroidNinebotStreamer.recoveryCooldownSec(inStartupHandshake = false, consecutiveNoReplyRecoveries = 50), 0.001)
    }

    @Test
    fun testUdpSocketCloseAndImmediateExclusiveRebindHasNoSelfRace() {
        // Reserve a free loopback port, close probe socket, then rapidly close+rebind 20 times with active reader thread
        val probe = DatagramSocket(0, InetAddress.getByName("127.0.0.1"))
        val testPort = probe.localPort
        probe.close()

        var sock = NinebotUdpSocket(
            localIp = "127.0.0.1",
            localPort = testPort,
            remoteIp = "127.0.0.1",
            remotePort = testPort,
            allowEphemeralFallback = true
        )
        try {
            assertFalse(sock.fellBackToEphemeralPort)
            assertEquals(testPort, sock.boundPort)
            for (i in 0 until 20) {
                sock.startReading("Test-Rx-$i") { _, _ -> }
                // Give receiver thread a brief moment to enter blocking socket.receive()
                Thread.sleep(2L)
                sock.close()
                sock = NinebotUdpSocket(
                    localIp = "127.0.0.1",
                    localPort = testPort,
                    remoteIp = "127.0.0.1",
                    remotePort = testPort,
                    allowEphemeralFallback = true
                )
                assertFalse("Iteration $i falsely fell back to ephemeral port", sock.fellBackToEphemeralPort)
                assertEquals(testPort, sock.boundPort)
            }
        } finally {
            sock.close()
        }
    }

    @Test
    fun testUdpSocketStillDetectsGenuineExternalPortConflict() {
        val holder = DatagramSocket(0, InetAddress.getByName("127.0.0.1"))
        val busyPort = holder.localPort
        val conflictSock = NinebotUdpSocket(
            localIp = "127.0.0.1",
            localPort = busyPort,
            remoteIp = "127.0.0.1",
            remotePort = busyPort,
            allowEphemeralFallback = true
        )
        try {
            assertTrue(conflictSock.fellBackToEphemeralPort)
            assertNotEquals(busyPort, conflictSock.boundPort)
        } finally {
            conflictSock.close()
            holder.close()
        }
    }

    @Test
    fun testSelectNetworkCandidateNeverPinsP2pToSameSubnetWlan() {
        // Exact Xiaomi/HyperOS ZM25 scenario: ROM hides p2p0 from ConnectivityManager, while home router
        // wlan0=192.168.1.127 shares 192.168.1.x with Ninebot GO 192.168.1.1.
        val xiaomiCandidates = listOf(
            NetworkCandidate("wlan0", listOf("192.168.1.127"), isWifiTransport = true),
            NetworkCandidate("rmnet_data1", listOf("10.3.35.208"), isWifiTransport = false)
        )
        assertNull(
            AndroidNetworkAddress.selectNetworkCandidateIndex(
                candidates = xiaomiCandidates,
                preferredInterfaceName = "p2p0",
                targetIp = "192.168.1.1",
                preferP2p = true,
                resolvedLocalIp = "192.168.1.5"
            )
        )
        assertNull(
            AndroidNetworkAddress.selectNetworkCandidateIndex(
                candidates = xiaomiCandidates,
                preferredInterfaceName = null,
                targetIp = "192.168.1.1",
                preferP2p = true,
                resolvedLocalIp = "192.168.1.5"
            )
        )

        // S5 preservation: user left P2P mode enabled while connected directly to dashboard Wi-Fi hotspot
        // (wlan0=192.168.1.2, no p2p0). Since wlan0 owns resolvedLocalIp=192.168.1.2, it MUST still pin wlan0.
        val dashHotspotOnWlan = listOf(
            NetworkCandidate("wlan0", listOf("192.168.1.2"), isWifiTransport = true),
            NetworkCandidate("rmnet_data1", listOf("10.3.35.208"), isWifiTransport = false)
        )
        assertEquals(
            0,
            AndroidNetworkAddress.selectNetworkCandidateIndex(
                candidates = dashHotspotOnWlan,
                preferredInterfaceName = null,
                targetIp = "192.168.1.1",
                preferP2p = true,
                resolvedLocalIp = "192.168.1.2"
            )
        )

        // When ROM exposes p2p0 alongside same-subnet wlan0, preferP2p picks p2p0 while manual mode picks wlan0
        val bothExposed = listOf(
            NetworkCandidate("wlan0", listOf("192.168.1.127"), isWifiTransport = true),
            NetworkCandidate("p2p0", listOf("192.168.1.5"), isWifiTransport = true)
        )
        assertEquals(
            1,
            AndroidNetworkAddress.selectNetworkCandidateIndex(bothExposed, "p2p0", "192.168.1.1", preferP2p = true)
        )
        assertEquals(
            1,
            AndroidNetworkAddress.selectNetworkCandidateIndex(bothExposed, null, "192.168.1.1", preferP2p = true)
        )
        assertEquals(
            0,
            AndroidNetworkAddress.selectNetworkCandidateIndex(bothExposed, null, "192.168.1.1", preferP2p = false)
        )

        // Quirky ROM using non-wlan P2P interface name (e.g. swlan0 on 192.168.49.x) still matches
        val quirkyRom = listOf(
            NetworkCandidate("wlan0", listOf("192.168.0.130"), isWifiTransport = true),
            NetworkCandidate("swlan0", listOf("192.168.49.12"), isWifiTransport = true)
        )
        assertEquals(
            1,
            AndroidNetworkAddress.selectNetworkCandidateIndex(quirkyRom, null, "192.168.49.1", preferP2p = true)
        )

        // Loopback never pins to a ConnectivityManager network
        assertNull(
            AndroidNetworkAddress.selectNetworkCandidateIndex(bothExposed, "p2p0", "127.0.0.1", preferP2p = true)
        )
    }

    @Test
    fun testDetectSameSubnetConflictWarnings() {
        val conflictIfaces = listOf(
            InterfaceIPv4("p2p0", "192.168.1.5"),
            InterfaceIPv4("wlan0", "192.168.1.127"),
            InterfaceIPv4("rmnet_data1", "10.3.35.208")
        )
        val p2pWarn = AndroidNetworkAddress.detectSameSubnetConflict(conflictIfaces, "192.168.1.1", preferP2p = true)
        assertNotNull(p2pWarn)
        assertTrue(p2pWarn!!.contains("wlan0=192.168.1.127"))
        assertTrue(p2pWarn.contains("p2p0=192.168.1.5"))

        val manualWarn = AndroidNetworkAddress.detectSameSubnetConflict(conflictIfaces, "192.168.1.1", preferP2p = false)
        assertNotNull(manualWarn)
        assertTrue(manualWarn!!.contains("仪表直连"))

        // No conflict when wlan0 is on a different /24 subnet
        val cleanIfaces = listOf(
            InterfaceIPv4("p2p0", "192.168.1.5"),
            InterfaceIPv4("wlan0", "192.168.0.130")
        )
        assertNull(AndroidNetworkAddress.detectSameSubnetConflict(cleanIfaces, "192.168.1.1", preferP2p = true))
        assertNull(AndroidNetworkAddress.detectSameSubnetConflict(cleanIfaces, "192.168.1.1", preferP2p = false))
    }

    @Test
    fun testFourThreeInchHeartbeatGatePolicy() {
        // 1. Reply validation: requires matching unconsumed sentAt, monotonic order, and < 4.0s age
        assertFalse(AndroidNinebotStreamer.isValidFourThreeHeartbeatReply(null, Double.NEGATIVE_INFINITY, 10.0))
        assertFalse(AndroidNinebotStreamer.isValidFourThreeHeartbeatReply(Double.NaN, Double.NEGATIVE_INFINITY, 10.0))
        assertTrue(AndroidNinebotStreamer.isValidFourThreeHeartbeatReply(10.0, Double.NEGATIVE_INFINITY, 10.02))
        assertFalse(AndroidNinebotStreamer.isValidFourThreeHeartbeatReply(10.0, Double.NEGATIVE_INFINITY, 14.0))
        assertFalse(AndroidNinebotStreamer.isValidFourThreeHeartbeatReply(10.0, Double.NEGATIVE_INFINITY, 14.5))
        assertFalse(AndroidNinebotStreamer.isValidFourThreeHeartbeatReply(10.0, 11.0, 11.05))
        assertTrue(AndroidNinebotStreamer.isValidFourThreeHeartbeatReply(12.0, 11.0, 12.03))

        // 2. Video frame gate: blocks before first reply, allows within 4.0s, pauses at >= 4.0s or on model mismatch
        assertFalse(AndroidNinebotStreamer.canSendFourThreeJpegFrame(null, 10.0, false))
        assertTrue(AndroidNinebotStreamer.canSendFourThreeJpegFrame(10.0, 10.5, false))
        assertTrue(AndroidNinebotStreamer.canSendFourThreeJpegFrame(10.0, 13.99, false))
        assertFalse(AndroidNinebotStreamer.canSendFourThreeJpegFrame(10.0, 14.0, false))
        assertFalse(AndroidNinebotStreamer.canSendFourThreeJpegFrame(10.0, 10.5, true))

        // 3. Conditional 72B BYE: only sent while heartbeat session is live
        assertFalse(AndroidNinebotStreamer.shouldSendFourThreeBye(null, 10.0))
        assertTrue(AndroidNinebotStreamer.shouldSendFourThreeBye(10.0, 12.5))
        assertFalse(AndroidNinebotStreamer.shouldSendFourThreeBye(10.0, 14.0))
    }

    @Test
    fun testVideoDemandGateMatrix() {
        // Stopped / awaitingLink / unsupportedDashboard always block
        assertFalse(
            AndroidNinebotStreamer.shouldAcceptVideoFrame(
                active = false, codec = NinebotTransportCodec.H264_UDP, awaitingLink = false,
                unsupportedDashboardDetected = false, isConnected = true, portConflictDetected = false,
                powerSavingEnabled = true, elapsedSinceStartSec = 1.0, hasKcpSession = false, zeehoConnected = false
            )
        )
        assertFalse(
            AndroidNinebotStreamer.shouldAcceptVideoFrame(
                active = true, codec = NinebotTransportCodec.H264_UDP, awaitingLink = true,
                unsupportedDashboardDetected = false, isConnected = true, portConflictDetected = false,
                powerSavingEnabled = false, elapsedSinceStartSec = 1.0, hasKcpSession = false, zeehoConnected = false
            )
        )
        assertFalse(
            AndroidNinebotStreamer.shouldAcceptVideoFrame(
                active = true, codec = NinebotTransportCodec.H264_UDP, awaitingLink = false,
                unsupportedDashboardDetected = true, isConnected = true, portConflictDetected = false,
                powerSavingEnabled = false, elapsedSinceStartSec = 1.0, hasKcpSession = false, zeehoConnected = false
            )
        )

        // 5-inch H.264/UDP: 5.0s startup grace, then heartbeat-gated when powerSaving ON, open on portConflict or powerSaving OFF
        assertTrue(
            AndroidNinebotStreamer.shouldAcceptVideoFrame(
                active = true, codec = NinebotTransportCodec.H264_UDP, awaitingLink = false,
                unsupportedDashboardDetected = false, isConnected = false, portConflictDetected = false,
                powerSavingEnabled = true, elapsedSinceStartSec = 4.9, hasKcpSession = false, zeehoConnected = false
            )
        )
        assertFalse(
            AndroidNinebotStreamer.shouldAcceptVideoFrame(
                active = true, codec = NinebotTransportCodec.H264_UDP, awaitingLink = false,
                unsupportedDashboardDetected = false, isConnected = false, portConflictDetected = false,
                powerSavingEnabled = true, elapsedSinceStartSec = 5.0, hasKcpSession = false, zeehoConnected = false
            )
        )
        assertTrue(
            AndroidNinebotStreamer.shouldAcceptVideoFrame(
                active = true, codec = NinebotTransportCodec.H264_UDP, awaitingLink = false,
                unsupportedDashboardDetected = false, isConnected = true, portConflictDetected = false,
                powerSavingEnabled = true, elapsedSinceStartSec = 10.0, hasKcpSession = false, zeehoConnected = false
            )
        )
        assertTrue(
            AndroidNinebotStreamer.shouldAcceptVideoFrame(
                active = true, codec = NinebotTransportCodec.H264_UDP, awaitingLink = false,
                unsupportedDashboardDetected = false, isConnected = false, portConflictDetected = true,
                powerSavingEnabled = true, elapsedSinceStartSec = 10.0, hasKcpSession = false, zeehoConnected = false
            )
        )
        assertTrue(
            AndroidNinebotStreamer.shouldAcceptVideoFrame(
                active = true, codec = NinebotTransportCodec.H264_UDP, awaitingLink = false,
                unsupportedDashboardDetected = false, isConnected = false, portConflictDetected = false,
                powerSavingEnabled = false, elapsedSinceStartSec = 10.0, hasKcpSession = false, zeehoConnected = false
            )
        )

        // 4.3-inch JPEG/UDP, 7-inch KCP, Zeeho TCP always require readiness even when powerSaving OFF
        assertFalse(
            AndroidNinebotStreamer.shouldAcceptVideoFrame(
                active = true, codec = NinebotTransportCodec.JPEG_UDP, awaitingLink = false,
                unsupportedDashboardDetected = false, isConnected = false, portConflictDetected = false,
                powerSavingEnabled = false, elapsedSinceStartSec = 0.5, hasKcpSession = false, zeehoConnected = false
            )
        )
        assertTrue(
            AndroidNinebotStreamer.shouldAcceptVideoFrame(
                active = true, codec = NinebotTransportCodec.JPEG_UDP, awaitingLink = false,
                unsupportedDashboardDetected = false, isConnected = true, portConflictDetected = false,
                powerSavingEnabled = true, elapsedSinceStartSec = 10.0, hasKcpSession = false, zeehoConnected = false
            )
        )
        assertFalse(
            AndroidNinebotStreamer.shouldAcceptVideoFrame(
                active = true, codec = NinebotTransportCodec.H264_KCP, awaitingLink = false,
                unsupportedDashboardDetected = false, isConnected = false, portConflictDetected = false,
                powerSavingEnabled = false, elapsedSinceStartSec = 0.5, hasKcpSession = false, zeehoConnected = false
            )
        )
        assertTrue(
            AndroidNinebotStreamer.shouldAcceptVideoFrame(
                active = true, codec = NinebotTransportCodec.H264_KCP, awaitingLink = false,
                unsupportedDashboardDetected = false, isConnected = false, portConflictDetected = false,
                powerSavingEnabled = true, elapsedSinceStartSec = 10.0, hasKcpSession = true, zeehoConnected = false
            )
        )
        assertFalse(
            AndroidNinebotStreamer.shouldAcceptVideoFrame(
                active = true, codec = NinebotTransportCodec.H264_ZEEHO_TCP, awaitingLink = false,
                unsupportedDashboardDetected = false, isConnected = false, portConflictDetected = false,
                powerSavingEnabled = false, elapsedSinceStartSec = 0.5, hasKcpSession = false, zeehoConnected = false
            )
        )
        assertTrue(
            AndroidNinebotStreamer.shouldAcceptVideoFrame(
                active = true, codec = NinebotTransportCodec.H264_ZEEHO_TCP, awaitingLink = false,
                unsupportedDashboardDetected = false, isConnected = false, portConflictDetected = false,
                powerSavingEnabled = true, elapsedSinceStartSec = 10.0, hasKcpSession = false, zeehoConnected = true
            )
        )

        // Round-2 gates: missing videoSocket blocks UDP/KCP; explicit 5" grace overrides elapsed; 7" KCP unacked pauses at 2.0s
        assertFalse(
            AndroidNinebotStreamer.shouldAcceptVideoFrame(
                active = true, codec = NinebotTransportCodec.H264_UDP, awaitingLink = false,
                unsupportedDashboardDetected = false, isConnected = true, portConflictDetected = false,
                powerSavingEnabled = false, elapsedSinceStartSec = 1.0, hasKcpSession = false,
                zeehoConnected = false, hasVideoSocket = false
            )
        )
        assertFalse(
            AndroidNinebotStreamer.shouldAcceptVideoFrame(
                active = true, codec = NinebotTransportCodec.JPEG_UDP, awaitingLink = false,
                unsupportedDashboardDetected = false, isConnected = true, portConflictDetected = false,
                powerSavingEnabled = false, elapsedSinceStartSec = 1.0, hasKcpSession = false,
                zeehoConnected = false, hasVideoSocket = false
            )
        )
        assertFalse(
            AndroidNinebotStreamer.shouldAcceptVideoFrame(
                active = true, codec = NinebotTransportCodec.H264_KCP, awaitingLink = false,
                unsupportedDashboardDetected = false, isConnected = false, portConflictDetected = false,
                powerSavingEnabled = false, elapsedSinceStartSec = 1.0, hasKcpSession = true,
                zeehoConnected = false, hasVideoSocket = false
            )
        )
        assertTrue(
            AndroidNinebotStreamer.shouldAcceptVideoFrame(
                active = true, codec = NinebotTransportCodec.H264_UDP, awaitingLink = false,
                unsupportedDashboardDetected = false, isConnected = false, portConflictDetected = false,
                powerSavingEnabled = true, elapsedSinceStartSec = 25.0, hasKcpSession = false,
                zeehoConnected = false, hasVideoSocket = true, inFiveInchGraceWindow = true
            )
        )
        assertFalse(
            AndroidNinebotStreamer.shouldAcceptVideoFrame(
                active = true, codec = NinebotTransportCodec.H264_UDP, awaitingLink = false,
                unsupportedDashboardDetected = false, isConnected = false, portConflictDetected = false,
                powerSavingEnabled = true, elapsedSinceStartSec = 1.0, hasKcpSession = false,
                zeehoConnected = false, hasVideoSocket = true, inFiveInchGraceWindow = false
            )
        )
        assertTrue(
            AndroidNinebotStreamer.shouldAcceptVideoFrame(
                active = true, codec = NinebotTransportCodec.H264_KCP, awaitingLink = false,
                unsupportedDashboardDetected = false, isConnected = false, portConflictDetected = false,
                powerSavingEnabled = true, elapsedSinceStartSec = 10.0, hasKcpSession = true,
                zeehoConnected = false, hasVideoSocket = true, kcpAcknowledged = false, kcpElapsedSec = 1.5
            )
        )
        assertFalse(
            AndroidNinebotStreamer.shouldAcceptVideoFrame(
                active = true, codec = NinebotTransportCodec.H264_KCP, awaitingLink = false,
                unsupportedDashboardDetected = false, isConnected = false, portConflictDetected = false,
                powerSavingEnabled = true, elapsedSinceStartSec = 10.0, hasKcpSession = true,
                zeehoConnected = false, hasVideoSocket = true, kcpAcknowledged = false, kcpElapsedSec = 2.0
            )
        )
        assertTrue(
            AndroidNinebotStreamer.shouldAcceptVideoFrame(
                active = true, codec = NinebotTransportCodec.H264_KCP, awaitingLink = false,
                unsupportedDashboardDetected = false, isConnected = false, portConflictDetected = false,
                powerSavingEnabled = true, elapsedSinceStartSec = 10.0, hasKcpSession = true,
                zeehoConnected = false, hasVideoSocket = true, kcpAcknowledged = true, kcpElapsedSec = 12.0
            )
        )
    }
}
