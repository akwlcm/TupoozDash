// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash

import com.zyfzsi.ninebotdash.ble.AndroidBleTransport
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AndroidBleTransportFallbackTest {

    @Test
    fun sameMacStaticRandomAddressIsAcceptedDuringFallbackScan() {
        // Synthetic case: saved static-random BLE MAC FD:CC:01:AA:BB:10 stalls under direct
        // connectGatt(false) before scan populates address type; live ScanResult for the SAME MAC
        // must be accepted to close the stalled handle and reconnect immediately.
        assertTrue(
            AndroidBleTransport.shouldAcceptScanCandidateForConnect(
                hasActiveGatt = true,
                isGattConnected = false,
                fallbackScanWhileConnecting = true,
                reconnectPendingAfterClose = false,
                advName = "4LDAG0000A1234",
                devName = "",
                devAddress = "FD:CC:01:AA:BB:10",
                targetSnHint = "4LDAG0000A1234",
                targetSavedMac = "FD:CC:01:AA:BB:10"
            )
        )

        // Nameless advertisement carrying only the saved MAC is also accepted during fallback
        assertTrue(
            AndroidBleTransport.shouldAcceptScanCandidateForConnect(
                hasActiveGatt = true,
                isGattConnected = false,
                fallbackScanWhileConnecting = true,
                reconnectPendingAfterClose = false,
                advName = "",
                devName = "",
                devAddress = "fd:cc:01:aa:bb:10",
                targetSnHint = "4LDAG0000A1234",
                targetSavedMac = "FD:CC:01:AA:BB:10"
            )
        )
    }

    @Test
    fun blocksDuplicateOrUnrelatedScanResults() {
        // Already connected GATT must ignore scan results
        assertFalse(
            AndroidBleTransport.shouldAcceptScanCandidateForConnect(
                hasActiveGatt = true,
                isGattConnected = true,
                fallbackScanWhileConnecting = true,
                reconnectPendingAfterClose = false,
                advName = "4LDAG0000A1234",
                devName = "",
                devAddress = "FD:CC:01:AA:BB:10",
                targetSnHint = "4LDAG0000A1234",
                targetSavedMac = "FD:CC:01:AA:BB:10"
            )
        )

        // Deferred 150ms HCI-cancel reconnect window must ignore duplicate scan packets
        assertFalse(
            AndroidBleTransport.shouldAcceptScanCandidateForConnect(
                hasActiveGatt = false,
                isGattConnected = false,
                fallbackScanWhileConnecting = false,
                reconnectPendingAfterClose = true,
                advName = "4LDAG0000A1234",
                devName = "",
                devAddress = "FD:CC:01:AA:BB:10",
                targetSnHint = "4LDAG0000A1234",
                targetSavedMac = "FD:CC:01:AA:BB:10"
            )
        )

        // Active GATT outside fallback mode must not be interrupted
        assertFalse(
            AndroidBleTransport.shouldAcceptScanCandidateForConnect(
                hasActiveGatt = true,
                isGattConnected = false,
                fallbackScanWhileConnecting = false,
                reconnectPendingAfterClose = false,
                advName = "4LDAG0000A1234",
                devName = "",
                devAddress = "FD:CC:01:AA:BB:10",
                targetSnHint = "4LDAG0000A1234",
                targetSavedMac = "FD:CC:01:AA:BB:10"
            )
        )

        // Unrelated nearby scooter must never match
        assertFalse(
            AndroidBleTransport.shouldAcceptScanCandidateForConnect(
                hasActiveGatt = true,
                isGattConnected = false,
                fallbackScanWhileConnecting = true,
                reconnectPendingAfterClose = false,
                advName = "4LDAG9999X9999",
                devName = "",
                devAddress = "AA:BB:CC:DD:EE:FF",
                targetSnHint = "4LDAG0000A1234",
                targetSavedMac = "FD:CC:01:AA:BB:10"
            )
        )
    }
}
