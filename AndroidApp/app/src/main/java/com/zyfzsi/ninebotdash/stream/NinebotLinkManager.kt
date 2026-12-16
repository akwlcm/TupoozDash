// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.stream

import android.content.Context
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

enum class LinkMode(val id: String, val displayName: String, val shortTag: String) {
    WIFI_DIRECT_P2P("p2p", "仪表直连", "免切热点"),
    WIFI_MANUAL_IP("wifi", "仪表 Wi-Fi 热点", "连热点后投屏");

    companion object {
        fun fromId(id: String?): LinkMode = entries.firstOrNull { it.id == id } ?: WIFI_DIRECT_P2P
    }
}

data class ResolvedStreamEndpoint(
    val mode: LinkMode,
    val targetIp: String,
    val preferP2pInterface: Boolean,
    val interfaceName: String? = null,
    val ready: Boolean,
    val warningMessage: String? = null
)

/**
 * Coordinates Android's dual dashboard connection modes:
 * 1. [LinkMode.WIFI_DIRECT_P2P] — Android native P2P (`groupOwnerAddress`, typically `192.168.49.1`)
 * 2. [LinkMode.WIFI_MANUAL_IP]  — Manual Wi-Fi AP / custom IP (`192.168.1.1` + `Network.bindSocket`)
 */
class NinebotLinkManager(context: Context) {
    private val prefs = context.applicationContext.getSharedPreferences("ninebotdash_prefs", Context.MODE_PRIVATE)
    val p2pManager = NinebotP2pManager(context.applicationContext)

    private val _mode = MutableStateFlow(LinkMode.fromId(prefs.getString("nd_link_mode", LinkMode.WIFI_DIRECT_P2P.id)))
    val mode: StateFlow<LinkMode> = _mode.asStateFlow()

    private val _manualTargetIp = MutableStateFlow(prefs.getString("nd_target_ip", "192.168.1.1") ?: "192.168.1.1")
    val manualTargetIp: StateFlow<String> = _manualTargetIp.asStateFlow()

    fun setMode(newMode: LinkMode) {
        _mode.value = newMode
        prefs.edit().putString("nd_link_mode", newMode.id).apply()
    }

    fun setManualTargetIp(ip: String) {
        val cleaned = ip.trim()
        _manualTargetIp.value = cleaned
        prefs.edit().putString("nd_target_ip", cleaned).apply()
    }

    fun resolveEndpoint(): ResolvedStreamEndpoint {
        val curMode = _mode.value
        return when (curMode) {
            LinkMode.WIFI_DIRECT_P2P -> {
                val p2p = p2pManager.state.value
                val goIp = p2p.groupOwnerAddress
                if (p2p.isGroupFormed && !p2p.isGroupOwner && !goIp.isNullOrBlank()) {
                    ResolvedStreamEndpoint(
                        mode = curMode,
                        targetIp = goIp,
                        preferP2pInterface = true,
                        interfaceName = p2p.interfaceName,
                        ready = p2p.isVerifiedNinebotGo,
                        warningMessage = if (p2p.isVerifiedNinebotGo) null else "当前连接的设备（${p2p.connectedDeviceName}）未识别为九号仪表，请确认后再推流"
                    )
                } else {
                    ResolvedStreamEndpoint(
                        mode = curMode,
                        targetIp = goIp ?: "192.168.49.1",
                        preferP2pInterface = true,
                        interfaceName = p2p.interfaceName,
                        ready = false,
                        warningMessage = "请先扫描并直连九号仪表，或切换为「仪表 Wi-Fi 热点」模式"
                    )
                }
            }

            LinkMode.WIFI_MANUAL_IP -> {
                val ip = _manualTargetIp.value.ifBlank { "192.168.1.1" }
                ResolvedStreamEndpoint(
                    mode = curMode,
                    targetIp = ip,
                    preferP2pInterface = false,
                    ready = true
                )
            }
        }
    }
}
