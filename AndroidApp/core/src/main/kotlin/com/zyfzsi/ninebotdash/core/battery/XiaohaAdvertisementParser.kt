// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.battery

/**
 * Parses Xiaoha lithium battery BLE advertisements whose local name starts with `HBB`
 * and ends with `SOC0XX` / `SOC100` (e.g. `HBB1000000001SOC046` -> 46%, `...SOC051` -> 51%).
 */
object XiaohaAdvertisementParser {
    fun parse(
        name: String,
        deviceID: String,
        rssi: Int,
        advertisedServiceUUIDs: List<String> = emptyList(),
        nowMs: Long = System.currentTimeMillis(),
        uptimeSec: Double = System.nanoTime() / 1_000_000_000.0
    ): XiaohaBatteryReading? {
        val trimmed = name.trim()
        if (trimmed.length < 8) return null
        val upper = trimmed.uppercase()
        if (!upper.startsWith("HBB")) return null

        val socIdx = upper.lastIndexOf("SOC")
        if (socIdx < 3) return null

        val digits = upper.substring(socIdx + 3)
        if (digits.length != 2 && digits.length != 3) return null
        if (!digits.all { it in '0'..'9' }) return null
        val pct = digits.toIntOrNull() ?: return null
        if (pct !in 0..100) return null

        val rawPrefix = upper.substring(0, socIdx).trim('-', '_', ' ')
        if (!rawPrefix.startsWith("HBB")) return null

        return XiaohaBatteryReading(
            percent = pct,
            devicePrefix = rawPrefix,
            rawName = trimmed,
            deviceID = deviceID,
            rssi = rssi,
            advertisedServiceUUIDs = advertisedServiceUUIDs,
            observedAtMs = nowMs,
            observedUptimeSec = uptimeSec
        )
    }

    fun matchesBinding(
        reading: XiaohaBatteryReading,
        boundPrefix: String?,
        boundDeviceID: String?
    ): Boolean {
        val p = boundPrefix?.trim()?.uppercase() ?: ""
        val d = boundDeviceID?.trim()?.uppercase() ?: ""
        if (p.isEmpty() && d.isEmpty()) return true
        if (p.isNotEmpty() && reading.devicePrefix.uppercase() == p) return true
        if (d.isNotEmpty() && reading.deviceID.uppercase() == d) return true
        return false
    }
}
