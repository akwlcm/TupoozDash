// Copyright (c) 2026 Nice-Ljn <https://github.com/Nice-Ljn>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.service

import com.zyfzsi.ninebotdash.stream.P2pState

/** Startup policy independent of Ninebot BLE credentials and power telemetry. */
internal object ZeehoAutoCastPolicy {
    enum class Action { NONE, RECONNECT, START }

    fun decide(
        isZeeho: Boolean,
        enabled: Boolean,
        foreground: Boolean,
        isDirectMode: Boolean,
        isDemoMode: Boolean,
        manuallyStopped: Boolean,
        isStreaming: Boolean,
        hasPermissions: Boolean,
        reconnectPending: Boolean,
        p2p: P2pState
    ): Action {
        if (!isZeeho || !enabled || !foreground || !isDirectMode || isDemoMode ||
            manuallyStopped || isStreaming || !hasPermissions || !p2p.wifiP2pEnabled
        ) return Action.NONE
        if (p2p.isGroupFormed) {
            return if (!p2p.isGroupOwner && p2p.isVerifiedNinebotGo &&
                !p2p.groupOwnerAddress.isNullOrBlank()
            ) Action.START else Action.NONE
        }
        if (p2p.isConnecting || reconnectPending || p2p.savedDashboard == null) return Action.NONE
        return Action.RECONNECT
    }
}
