// Copyright (c) 2026 Nice-Ljn <https://github.com/Nice-Ljn>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash

import com.zyfzsi.ninebotdash.service.ZeehoAutoCastPolicy
import com.zyfzsi.ninebotdash.service.ZeehoAutoCastPolicy.Action
import com.zyfzsi.ninebotdash.stream.P2pState
import com.zyfzsi.ninebotdash.stream.SavedP2pDashboard
import org.junit.Assert.assertEquals
import org.junit.Test

class ZeehoAutoCastPolicyTest {
    private val saved = SavedP2pDashboard("ZEEHO-test", "12:34:56:78:9a:bc")
    private val idle = P2pState(wifiP2pEnabled = true, savedDashboard = saved)
    private val connected = idle.copy(
        isGroupFormed = true, isVerifiedNinebotGo = true,
        groupOwnerAddress = "192.168.49.1", interfaceName = "p2p0"
    )

    private fun decide(
        p2p: P2pState = idle,
        isZeeho: Boolean = true,
        enabled: Boolean = true,
        foreground: Boolean = true,
        direct: Boolean = true,
        demo: Boolean = false,
        stopped: Boolean = false,
        streaming: Boolean = false,
        permissions: Boolean = true,
        pending: Boolean = false
    ) = ZeehoAutoCastPolicy.decide(
        isZeeho, enabled, foreground, direct, demo, stopped, streaming, permissions, pending, p2p
    )

    @Test fun reconnectsRememberedDashboardWithoutAnyBleState() {
        assertEquals(Action.RECONNECT, decide())
    }

    @Test fun startsWhenAlreadyConnectedOnForeground() {
        assertEquals(Action.START, decide(connected))
    }

    @Test fun pendingReconnectCanAdvanceToStart() {
        assertEquals(Action.START, decide(connected, pending = true))
        assertEquals(Action.NONE, decide(pending = true))
    }

    @Test fun firstLaunchWaitsForManualDashboardConnection() {
        assertEquals(Action.NONE, decide(idle.copy(savedDashboard = null)))
        assertEquals(Action.START, decide(connected.copy(savedDashboard = null)))
    }

    @Test fun honorsOptOutAndManualStopBeforeAndAfterConnecting() {
        for (state in listOf(idle, connected)) {
            assertEquals(Action.NONE, decide(state, enabled = false))
            assertEquals(Action.NONE, decide(state, stopped = true))
            assertEquals(Action.NONE, decide(state, streaming = true))
        }
    }

    @Test fun waitsForForegroundDirectModeAndRealVehicleMode() {
        for (state in listOf(idle, connected)) {
            assertEquals(Action.NONE, decide(state, foreground = false))
            assertEquals(Action.NONE, decide(state, direct = false))
            assertEquals(Action.NONE, decide(state, demo = true))
            assertEquals(Action.NONE, decide(state, isZeeho = false))
        }
    }

    @Test fun waitsForWifiAndPermissions() {
        assertEquals(Action.NONE, decide(permissions = false))
        assertEquals(Action.NONE, decide(idle.copy(wifiP2pEnabled = false)))
        assertEquals(Action.NONE, decide(idle.copy(isConnecting = true)))
    }

    @Test fun refusesUnverifiedGroupsWrongRoleAndMissingAddress() {
        assertEquals(Action.NONE, decide(connected.copy(isVerifiedNinebotGo = false)))
        assertEquals(Action.NONE, decide(connected.copy(isGroupOwner = true)))
        assertEquals(Action.NONE, decide(connected.copy(groupOwnerAddress = null)))
        assertEquals(Action.NONE, decide(connected.copy(groupOwnerAddress = " ")))
    }
}
