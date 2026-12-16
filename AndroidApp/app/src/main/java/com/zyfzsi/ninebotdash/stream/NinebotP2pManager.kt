// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.stream

import android.Manifest
import android.annotation.SuppressLint
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.net.NetworkInfo
import android.net.wifi.WpsInfo
import android.net.wifi.p2p.WifiP2pConfig
import android.net.wifi.p2p.WifiP2pDevice
import android.net.wifi.p2p.WifiP2pGroup
import android.net.wifi.p2p.WifiP2pInfo
import android.net.wifi.p2p.WifiP2pManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.content.ContextCompat
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

data class P2pPeerItem(
    val deviceName: String,
    val deviceAddress: String,
    val status: Int,
    val looksLikeNinebot: Boolean,
    val matchedVehicleBleMac: Boolean = false
) {
    val statusLabel: String
        get() = when (status) {
            WifiP2pDevice.CONNECTED -> "已连接"
            WifiP2pDevice.INVITED -> "邀请中"
            WifiP2pDevice.AVAILABLE -> "可连接"
            WifiP2pDevice.UNAVAILABLE -> "不可用"
            WifiP2pDevice.FAILED -> "连接失败"
            else -> "未知"
        }
}

data class SavedP2pDashboard(
    val name: String,
    val address: String
)

data class P2pGroupConflict(
    val existingNetworkName: String,
    val existingOwnerName: String,
    val targetPeer: P2pPeerItem
)

data class P2pState(
    val wifiP2pEnabled: Boolean = false,
    val isDiscovering: Boolean = false,
    val isConnecting: Boolean = false,
    val isGroupFormed: Boolean = false,
    val isGroupOwner: Boolean = false,
    val isVerifiedNinebotGo: Boolean = false,
    val groupOwnerAddress: String? = null,
    val interfaceName: String? = null,
    val connectedDeviceName: String? = null,
    val connectedDeviceMac: String? = null,
    val showAllDevices: Boolean = false,
    val allPeers: List<P2pPeerItem> = emptyList(),
    val savedDashboard: SavedP2pDashboard? = null,
    val pendingGroupConflict: P2pGroupConflict? = null,
    val statusText: String = "未连接九号仪表"
) {
    val visiblePeers: List<P2pPeerItem>
        get() = if (showAllDevices) allPeers else allPeers.filter { it.looksLikeNinebot }
}

/**
 * Android-native Wi-Fi Direct (`WifiP2pManager`) manager for Ninebot 5-inch TFT dashboards.
 *
 * Incorporates key practical safeguards learned from `xmz28/ninebot_pro`:
 * - Sets `groupOwnerIntent = 0` + `WpsInfo.PBC` so the Ninebot dashboard remains Group Owner (`192.168.49.1`).
 * - Verifies Group Owner identity & non-GO phone role before allowing H.264 UDP streaming.
 * - Preserves unrelated existing P2P groups (e.g., Miracast) and asks for user confirmation before removing them.
 * - Provides a "Show all P2P devices" toggle in case firmware advertises a non-standard name.
 * - Persists the last connected Ninebot dashboard `{name, address}` for one-tap reconnect.
 */
class NinebotP2pManager(private val appContext: Context) {

    companion object {
        private const val PREFS_NAME = "ninebotdash_p2p"
        private const val KEY_SAVED_NAME = "last_p2p_name"
        private const val KEY_SAVED_MAC = "last_p2p_mac"
        private const val CONNECT_TIMEOUT_MS = 30_000L
        private const val IP_READY_RETRY_DELAY_MS = 500L
        private const val IP_READY_MAX_ATTEMPTS = 10
        private const val BUSY_RETRY_MAX_ATTEMPTS = 2
        private const val BUSY_RETRY_FIRST_DELAY_MS = 800L
        private const val BUSY_RETRY_DISCOVER_DELAY_MS = 1_500L
        private const val AUTO_CONNECT_SCAN_TIMEOUT_MS = 35_000L
        private const val AUTO_CONNECT_DISCOVER_BUSY_RETRY_MS = 1_200L
        private const val PEER_POLL_INTERVAL_MS = 2_500L
        private const val AUTO_CONNECT_DISCOVER_REFRESH_MS = 10_000L
        private const val MANUAL_DISCOVER_REFRESH_MS = 12_000L
        private const val CHANNEL_REINIT_DELAY_MS = 1_500L
        private const val CHANNEL_REINIT_MAX_ATTEMPTS = 3

        /**
         * Stepped delay before attempting automatic Wi-Fi Direct reconnect when the P2P group drops
         * mid-stream: starts with a 1.5s settle delay so Android's `WifiP2pService` finishes tearing
         * down the previous group cleanly without returning `BUSY`, then backs off up to 20s.
         */
        fun streamRecoveryDelayMs(attempt: Int): Long = when {
            attempt <= 0 -> 1_500L
            attempt == 1 -> 3_000L
            attempt == 2 -> 6_000L
            attempt == 3 -> 12_000L
            else -> 20_000L
        }

        /**
         * Pure JVM-testable guard deciding whether active Ninebot P2P streaming should automatically
         * scan & reconnect to the saved dashboard after an unexpected Wi-Fi Direct drop.
         */
        fun shouldAutoRecoverDuringStream(
            isNinebotBrand: Boolean,
            isStreamingToNinebot: Boolean,
            isP2pLinkMode: Boolean,
            isGroupFormed: Boolean,
            isStreamHeartbeatConnected: Boolean,
            isP2pConnecting: Boolean,
            hasSavedDashboard: Boolean,
            hasP2pPermissions: Boolean,
            vehiclePoweredOn: Boolean?,
            userCancelledRecovery: Boolean
        ): Boolean {
            if (!isNinebotBrand || !isStreamingToNinebot || !isP2pLinkMode) return false
            if (isGroupFormed || isStreamHeartbeatConnected || isP2pConnecting) return false
            if (!hasSavedDashboard || !hasP2pPermissions) return false
            if (vehiclePoweredOn == false || userCancelledRecovery) return false
            return true
        }

        fun requiredPermissions(): Array<String> =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                arrayOf(Manifest.permission.NEARBY_WIFI_DEVICES)
            } else {
                arrayOf(Manifest.permission.ACCESS_FINE_LOCATION)
            }

        fun hasPermissions(context: Context): Boolean = requiredPermissions().all { perm ->
            ContextCompat.checkSelfPermission(context, perm) == PackageManager.PERMISSION_GRANTED
        }

        private val DIRECT_SHORT_NAME_REGEX = Regex("^DIRECT-[A-Za-z0-9]{6,12}$", RegexOption.IGNORE_CASE)

        fun looksLikeNinebotDirectName(name: String): Boolean =
            DIRECT_SHORT_NAME_REGEX.matches(name.trim())

        fun looksLikeNinebotDirectSoftAp(name: String, goIp: String?): Boolean =
            goIp?.trim() == "192.168.1.1" && looksLikeNinebotDirectName(name)

        /**
         * Parses a 6-byte MAC address (`XX:XX:XX:XX:XX:XX` or `XX-XX-...`), rejecting null/placeholder
         * values such as Android's anonymized `02:00:00:00:00:00` and all-zero addresses.
         */
        fun parseMacBytes(mac: String?): ByteArray? {
            val cleaned = mac?.trim()?.takeIf { it.isNotEmpty() } ?: return null
            val parts = cleaned.split(":", "-")
            if (parts.size != 6) return null
            val bytes = ByteArray(6)
            for (i in 0 until 6) {
                val v = parts[i].toIntOrNull(16) ?: return null
                if (v !in 0..0xFF) return null
                bytes[i] = v.toByte()
            }
            val allZero = bytes.all { it.toInt() == 0 }
            val androidPlaceholder = (bytes[0].toInt() and 0xFF) == 0x02 &&
                bytes[1].toInt() == 0 && bytes[2].toInt() == 0 &&
                bytes[3].toInt() == 0 && bytes[4].toInt() == 0 && bytes[5].toInt() == 0
            if (allZero || androidPlaceholder) return null
            return bytes
        }

        /**
         * Matches a Ninebot dashboard's Wi-Fi Direct MAC against the scooter's BLE MAC.
         * Combo Wi-Fi/BLE chips on Ninebot dashboards share the lower 32-bit MAC block with a small offset
         * (e.g. BLE `FD:CC:01:10:20:30` vs P2P `3c:cb:01:10:20:33`, delta = 3).
         */
        fun macMatchesVehicleBle(p2pMac: String?, bleMac: String?, maxLow32Delta: Long = 16L): Boolean {
            val a = parseMacBytes(p2pMac) ?: return false
            val b = parseMacBytes(bleMac) ?: return false
            if (a.contentEquals(b)) return true
            fun low32(bytes: ByteArray): Long =
                ((bytes[2].toLong() and 0xFFL) shl 24) or
                    ((bytes[3].toLong() and 0xFFL) shl 16) or
                    ((bytes[4].toLong() and 0xFFL) shl 8) or
                    (bytes[5].toLong() and 0xFFL)
            return kotlin.math.abs(low32(a) - low32(b)) <= maxLow32Delta
        }

        /**
         * Finds the best matching peer in a live P2P scan result for one-tap reconnect:
         * 1) exact saved P2P MAC, 2) same-chip BLE MAC proximity, 3) exact saved `DIRECT-` name.
         */
        fun findReconnectTarget(
            peers: List<P2pPeerItem>,
            saved: SavedP2pDashboard,
            knownVehicleBleMac: String? = null
        ): P2pPeerItem? {
            if (peers.isEmpty()) return null
            val savedMac = saved.address.trim()
            if (savedMac.isNotEmpty()) {
                peers.firstOrNull { it.deviceAddress.equals(savedMac, ignoreCase = true) }?.let { return it }
            }
            if (!knownVehicleBleMac.isNullOrBlank()) {
                peers.firstOrNull { macMatchesVehicleBle(it.deviceAddress, knownVehicleBleMac) }?.let { return it }
            }
            val savedName = saved.name.trim()
            if (savedName.isNotEmpty()) {
                peers.firstOrNull { it.deviceName.equals(savedName, ignoreCase = true) }?.let { return it }
            }
            return null
        }

        fun looksLikeNinebotDashboard(name: String): Boolean {
            val u = name.uppercase()
            return u.contains("NINEBOT") ||
                u.contains("SEGWAY") ||
                u.contains("ZEEHO") ||
                u.startsWith("NB") ||
                u.contains("TFT") ||
                u.contains("DASH") ||
                u.contains("SCOOTER") ||
                u.contains("M95") ||
                u.contains("MMAX") ||
                u.contains("MZ") ||
                u.contains("E300") ||
                u.contains("E200") ||
                u.contains("F2") ||
                u.contains("N70") ||
                u.contains("N90") ||
                u.contains("Q90") ||
                u.contains("C90") ||
                u.contains("V30") ||
                u.contains("MECHANICAL")
        }
    }

    private val prefs = appContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val manager: WifiP2pManager? =
        appContext.getSystemService(Context.WIFI_P2P_SERVICE) as? WifiP2pManager
    private var channel: WifiP2pManager.Channel? = null
    private var receiverRegistered = false
    private var requestedTargetPeer: P2pPeerItem? = null
    @Volatile
    private var pendingAutoConnectSaved: SavedP2pDashboard? = null

    val hasPendingAutoReconnect: Boolean
        get() = pendingAutoConnectSaved != null || (_state.value.isConnecting && !_state.value.isGroupFormed)
    private var errorDiscoverRetriedForMac: String? = null
    private var connectTimeoutRunnable: Runnable? = null
    private var ipReadyRunnable: Runnable? = null
    private var busyRetryRunnable: Runnable? = null
    private var autoConnectScanTimeoutRunnable: Runnable? = null
    private var autoConnectDiscoverRetryRunnable: Runnable? = null
    private var peerPollRunnable: Runnable? = null
    private var discoverRefreshRunnable: Runnable? = null
    private var channelReinitRunnable: Runnable? = null
    private var channelReinitAttempts: Int = 0
    private var lastLoggedPeerSummary: String? = null
    private var lastNotifiedGoKey: String? = null
    @Volatile
    private var knownVehicleBleMac: String? = null

    private val _state = MutableStateFlow(
        P2pState(savedDashboard = loadSavedDashboard())
    )
    val state: StateFlow<P2pState> = _state.asStateFlow()

    var onLog: ((String) -> Unit)? = null
    var onGoReady: ((groupOwnerIp: String, deviceName: String, interfaceName: String?) -> Unit)? = null
    var onDisconnected: (() -> Unit)? = null
    var onReconnectFailed: ((reason: String) -> Unit)? = null

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (intent.action) {
                WifiP2pManager.WIFI_P2P_STATE_CHANGED_ACTION -> {
                    val enabled = intent.getIntExtra(
                        WifiP2pManager.EXTRA_WIFI_STATE,
                        WifiP2pManager.WIFI_P2P_STATE_DISABLED
                    ) == WifiP2pManager.WIFI_P2P_STATE_ENABLED
                    _state.value = _state.value.copy(
                        wifiP2pEnabled = enabled,
                        statusText = if (enabled) _state.value.statusText else "请先在系统设置中开启 Wi-Fi"
                    )
                    if (enabled && hasPermissions(appContext)) {
                        refreshConnectionInfo()
                    }
                }

                WifiP2pManager.WIFI_P2P_PEERS_CHANGED_ACTION -> {
                    requestPeers()
                }

                WifiP2pManager.WIFI_P2P_CONNECTION_CHANGED_ACTION -> {
                    val p2pInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        intent.getParcelableExtra(WifiP2pManager.EXTRA_WIFI_P2P_INFO, WifiP2pInfo::class.java)
                    } else {
                        @Suppress("DEPRECATION")
                        intent.getParcelableExtra(WifiP2pManager.EXTRA_WIFI_P2P_INFO)
                    }
                    if (p2pInfo != null) {
                        if (p2pInfo.groupFormed) {
                            refreshConnectionInfo()
                        } else {
                            handleDisconnected()
                        }
                    } else {
                        // Fallback when EXTRA_WIFI_P2P_INFO is omitted by an OEM ROM: query live state
                        // authoritatively instead of trusting deprecated NetworkInfo blindly.
                        @Suppress("DEPRECATION")
                        val netInfo = intent.getParcelableExtra<NetworkInfo>(WifiP2pManager.EXTRA_NETWORK_INFO)
                        if (netInfo != null && !netInfo.isConnected && !hasPermissions(appContext)) {
                            handleDisconnected()
                        } else {
                            refreshConnectionInfo()
                        }
                    }
                }
            }
        }
    }

    private fun initChannel(mgr: WifiP2pManager): WifiP2pManager.Channel? {
        return mgr.initialize(appContext, Looper.getMainLooper()) {
            channel = null
            if (!receiverRegistered) return@initialize
            if (channelReinitAttempts < CHANNEL_REINIT_MAX_ATTEMPTS) {
                channelReinitAttempts += 1
                val attempt = channelReinitAttempts
                onLog?.invoke("Wi-Fi Direct 通道已断开，${CHANNEL_REINIT_DELAY_MS}ms 后自动重新初始化（第 $attempt/$CHANNEL_REINIT_MAX_ATTEMPTS 次）")
                channelReinitRunnable?.let { mainHandler.removeCallbacks(it) }
                val task = Runnable {
                    channelReinitRunnable = null
                    if (!receiverRegistered || channel != null) return@Runnable
                    channel = initChannel(mgr)
                    if (channel != null && hasPermissions(appContext)) {
                        refreshConnectionInfo(forceRenotify = true)
                    }
                }
                channelReinitRunnable = task
                mainHandler.postDelayed(task, CHANNEL_REINIT_DELAY_MS)
            } else {
                onLog?.invoke("⚠️ Wi-Fi Direct 系统通道多次断开，等待下次连接/刷新时再初始化")
            }
        }
    }

    fun start() {
        val mgr = manager ?: run {
            _state.value = _state.value.copy(statusText = "当前设备不支持 Wi-Fi Direct")
            return
        }
        channelReinitRunnable?.let { mainHandler.removeCallbacks(it) }
        channelReinitRunnable = null
        if (channel == null) {
            channel = initChannel(mgr)
        }
        if (!receiverRegistered) {
            val filter = IntentFilter().apply {
                addAction(WifiP2pManager.WIFI_P2P_STATE_CHANGED_ACTION)
                addAction(WifiP2pManager.WIFI_P2P_PEERS_CHANGED_ACTION)
                addAction(WifiP2pManager.WIFI_P2P_CONNECTION_CHANGED_ACTION)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                appContext.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                appContext.registerReceiver(receiver, filter)
            }
            receiverRegistered = true
        }
        if (hasPermissions(appContext)) {
            refreshConnectionInfo()
        }
    }

    fun stop() {
        cancelConnectTimeout()
        cancelIpReadyWait()
        cancelBusyRetry()
        clearPendingAutoConnect()
        channelReinitRunnable?.let { mainHandler.removeCallbacks(it) }
        channelReinitRunnable = null
        channelReinitAttempts = 0
        errorDiscoverRetriedForMac = null
        stopDiscovery()
        if (receiverRegistered) {
            runCatching { appContext.unregisterReceiver(receiver) }
            receiverRegistered = false
        }
    }

    fun setShowAllDevices(showAll: Boolean) {
        _state.value = _state.value.copy(showAllDevices = showAll)
    }

    fun dismissGroupConflict() {
        _state.value = _state.value.copy(pendingGroupConflict = null)
    }

    /**
     * Supplies the paired/connected scooter's BLE MAC so random-named `DIRECT-xxxxxxxx` P2P groups
     * from the same dashboard chip are automatically verified and prioritized in scan results.
     */
    fun setKnownVehicleBleMac(mac: String?) {
        val normalized = mac?.trim()?.uppercase()?.takeIf { parseMacBytes(it) != null }
        if (knownVehicleBleMac == normalized) return
        knownVehicleBleMac = normalized
        if (normalized != null) {
            val cur = _state.value
            if (cur.isGroupFormed && !cur.isGroupOwner && !cur.isVerifiedNinebotGo &&
                macMatchesVehicleBle(cur.connectedDeviceMac, normalized)
            ) {
                trustCurrentGroup(reason = "蓝牙 MAC 同号段自动核验通过")
            }
        }
    }

    /**
     * Marks the currently joined non-GO Wi-Fi Direct group as a verified Ninebot dashboard,
     * saves it for one-tap reconnect, and fires the local-IP / `onGoReady` handoff.
     */
    fun trustCurrentGroup(reason: String = "用户手动信任") {
        val cur = _state.value
        if (!cur.isGroupFormed || cur.isGroupOwner) return
        val name = cur.connectedDeviceName?.ifBlank { "Ninebot-P2P" } ?: "Ninebot-P2P"
        val mac = cur.connectedDeviceMac ?: ""
        val goIp = cur.groupOwnerAddress
        if (parseMacBytes(mac) != null) {
            saveDashboard(SavedP2pDashboard(name, mac))
        }
        val alreadyVerified = cur.isVerifiedNinebotGo
        _state.value = cur.copy(
            isVerifiedNinebotGo = true,
            savedDashboard = loadSavedDashboard(),
            statusText = "已直连仪表：$name"
        )
        if (!alreadyVerified) {
            onLog?.invoke("✅ 已确认九号 P2P 仪表组：$name (${mac.ifBlank { "--" }}) | 依据：$reason")
        }
        if (!goIp.isNullOrBlank()) {
            waitForLocalIpAndNotify(goIp, name, cur.interfaceName, attempt = 0)
        }
    }

    @SuppressLint("MissingPermission")
    fun startDiscovery() {
        val mgr = manager ?: return
        val ch = channel ?: run { start(); channel } ?: return
        if (!hasPermissions(appContext)) {
            _state.value = _state.value.copy(statusText = "缺少附近设备 / 位置权限，无法扫描附近仪表")
            onLog?.invoke("Wi-Fi Direct 扫描缺少必要权限")
            return
        }
        clearPendingAutoConnect()
        stopPeerPolling()
        lastLoggedPeerSummary = null
        _state.value = _state.value.copy(isDiscovering = true, statusText = "正在扫描附近九号仪表…")
        mgr.discoverPeers(ch, object : WifiP2pManager.ActionListener {
            override fun onSuccess() {
                onLog?.invoke("已启动 Wi-Fi Direct 仪表扫描")
                requestPeers()
                startPeerPolling()
                scheduleDiscoverRefresh(MANUAL_DISCOVER_REFRESH_MS, isAutoConnect = false)
            }

            override fun onFailure(reason: Int) {
                stopPeerPolling()
                _state.value = _state.value.copy(
                    isDiscovering = false,
                    statusText = "扫描失败 (${reasonText(reason)})"
                )
                onLog?.invoke("Wi-Fi Direct 扫描失败：${reasonText(reason)}")
            }
        })
    }

    @SuppressLint("MissingPermission")
    fun stopDiscovery() {
        stopPeerPolling()
        val mgr = manager ?: return
        val ch = channel ?: return
        if (_state.value.isDiscovering) {
            runCatching {
                mgr.stopPeerDiscovery(ch, object : WifiP2pManager.ActionListener {
                    override fun onSuccess() {}
                    override fun onFailure(reason: Int) {}
                })
            }
            _state.value = _state.value.copy(isDiscovering = false)
        }
    }

    @SuppressLint("MissingPermission")
    fun cancelPendingReconnect(statusText: String = "未连接九号仪表") {
        val hadPending = pendingAutoConnectSaved != null || (_state.value.isConnecting && !_state.value.isGroupFormed)
        clearPendingAutoConnect()
        cancelConnectTimeout()
        cancelBusyRetry()
        errorDiscoverRetriedForMac = null
        requestedTargetPeer = null
        stopDiscovery()
        if (!_state.value.isGroupFormed) {
            val mgr = manager
            val ch = channel
            if (mgr != null && ch != null) {
                runCatching { mgr.cancelConnect(ch, null) }
            }
            if (hadPending || _state.value.isConnecting || _state.value.isDiscovering) {
                _state.value = _state.value.copy(
                    isDiscovering = false,
                    isConnecting = false,
                    statusText = statusText
                )
            }
        }
    }

    @SuppressLint("MissingPermission")
    fun requestPeers() {
        val mgr = manager ?: return
        val ch = channel ?: return
        if (!hasPermissions(appContext)) return
        mgr.requestPeers(ch) { peerList ->
            val items = peerList.deviceList.map { dev ->
                val name = dev.deviceName?.ifBlank { dev.deviceAddress } ?: dev.deviceAddress
                val matchedBle = macMatchesVehicleBle(dev.deviceAddress, knownVehicleBleMac)
                val matchedSaved = _state.value.savedDashboard?.address.equals(dev.deviceAddress, ignoreCase = true)
                P2pPeerItem(
                    deviceName = name,
                    deviceAddress = dev.deviceAddress,
                    status = dev.status,
                    looksLikeNinebot = matchedBle ||
                        matchedSaved ||
                        looksLikeNinebotDashboard(name) ||
                        looksLikeNinebotDirectName(name),
                    matchedVehicleBleMac = matchedBle
                )
            }.sortedWith(
                compareByDescending<P2pPeerItem> { it.matchedVehicleBleMac }
                    .thenByDescending { it.looksLikeNinebot }
                    .thenBy { it.deviceName }
            )
            _state.value = _state.value.copy(allPeers = items)

            if (_state.value.isDiscovering || pendingAutoConnectSaved != null) {
                val ninebotPeers = items.filter { it.looksLikeNinebot }
                val summary = if (items.isEmpty()) {
                    "0"
                } else {
                    "${items.size}|" + ninebotPeers.joinToString(",") { "${it.deviceName}[${it.deviceAddress}]" }
                }
                if (summary != lastLoggedPeerSummary) {
                    lastLoggedPeerSummary = summary
                    if (ninebotPeers.isNotEmpty()) {
                        val listText = ninebotPeers.take(3).joinToString(", ") { "${it.deviceName} (${it.deviceAddress})" }
                        onLog?.invoke("P2P 扫描列表更新：共 ${items.size} 台设备，命中九号仪表：$listText")
                    } else if (items.isNotEmpty()) {
                        onLog?.invoke("P2P 扫描列表更新：发现 ${items.size} 台其他直连设备，暂未见九号仪表")
                    }
                }
            }

            val pending = pendingAutoConnectSaved
            if (pending != null && !_state.value.isGroupFormed) {
                val matched = findReconnectTarget(items, pending, knownVehicleBleMac)
                if (matched != null) {
                    clearPendingAutoConnect()
                    errorDiscoverRetriedForMac = matched.deviceAddress.uppercase()
                    onLog?.invoke("一键重连扫描已发现仪表：${matched.deviceName} (${matched.deviceAddress})，自动发起直连…")
                    connectToPeer(matched)
                }
            }
        }
    }

    /**
     * Connects to [peer], safely checking whether an unrelated P2P group is currently active.
     */
    @SuppressLint("MissingPermission")
    fun connectToPeer(peer: P2pPeerItem, forceReplaceExistingGroup: Boolean = false) {
        val mgr = manager ?: return
        val ch = channel ?: run { start(); channel } ?: return
        if (!hasPermissions(appContext)) {
            _state.value = _state.value.copy(statusText = "缺少附近设备权限")
            onReconnectFailed?.invoke("缺少附近设备权限")
            return
        }
        cancelBusyRetry()
        stopPeerPolling()
        if (pendingAutoConnectSaved != null &&
            !pendingAutoConnectSaved!!.address.equals(peer.deviceAddress, ignoreCase = true)
        ) {
            clearPendingAutoConnect()
        }

        mgr.requestGroupInfo(ch) { existingGroup ->
            if (existingGroup != null) {
                val owner = existingGroup.owner
                val sameTarget = owner != null && (
                    owner.deviceAddress.equals(peer.deviceAddress, ignoreCase = true) ||
                        owner.deviceName.equals(peer.deviceName, ignoreCase = true)
                    )
                if (sameTarget) {
                    onLog?.invoke("已复用当前九号仪表 P2P 组：${existingGroup.networkName}")
                    requestedTargetPeer = peer
                    lastNotifiedGoKey = null
                    refreshConnectionInfo()
                    return@requestGroupInfo
                }
                if (!forceReplaceExistingGroup) {
                    _state.value = _state.value.copy(
                        pendingGroupConflict = P2pGroupConflict(
                            existingNetworkName = existingGroup.networkName ?: "未知 P2P 组",
                            existingOwnerName = owner?.deviceName ?: "其他设备",
                            targetPeer = peer
                        )
                    )
                    onLog?.invoke("检测到已有其他 Wi-Fi Direct 组 (${existingGroup.networkName})，等待用户确认切换")
                    return@requestGroupInfo
                }
                // User confirmed replacing the unrelated P2P group
                mgr.removeGroup(ch, object : WifiP2pManager.ActionListener {
                    override fun onSuccess() {
                        initiatePeerConnect(mgr, ch, peer)
                    }

                    override fun onFailure(reason: Int) {
                        onLog?.invoke("断开旧 P2P 组失败 (${reasonText(reason)})，仍尝试直连仪表")
                        initiatePeerConnect(mgr, ch, peer)
                    }
                })
            } else {
                initiatePeerConnect(mgr, ch, peer)
            }
        }
    }

    @SuppressLint("MissingPermission")
    fun reconnectLastSaved(forceFreshDiscover: Boolean = false) {
        val saved = _state.value.savedDashboard ?: return
        val cur = _state.value
        if (cur.isGroupFormed && !cur.isGroupOwner && cur.isVerifiedNinebotGo) {
            refreshConnectionInfo(forceRenotify = true)
            return
        }
        if (!hasPermissions(appContext)) {
            _state.value = cur.copy(statusText = "缺少附近设备权限")
            onReconnectFailed?.invoke("缺少附近设备权限")
            return
        }
        if (pendingAutoConnectSaved != null && cur.isConnecting && !cur.isGroupFormed) {
            onLog?.invoke("已在自动搜索并重连 ${saved.name}，继续等待仪表上线…")
            requestPeers()
            return
        }
        if (!forceFreshDiscover) {
            val cachedHit = findReconnectTarget(cur.allPeers, saved, knownVehicleBleMac)
            if (cachedHit != null) {
                errorDiscoverRetriedForMac = null
                connectToPeer(cachedHit)
                return
            }
        }
        // Cold-start / evicted / post-disconnect peer cache: Android's WifiP2pService rejects or hangs
        // connect() unless the peer is present in live discovery cache. Discover first, then connect!
        errorDiscoverRetriedForMac = saved.address.uppercase()
        startDiscoverThenConnect(
            saved = saved,
            reason = if (forceFreshDiscover) "组网断开后刷新扫描并自动重连" else "未命中实时扫描缓存，先扫描刷新设备"
        )
    }

    @SuppressLint("MissingPermission")
    private fun startDiscoverThenConnect(
        saved: SavedP2pDashboard,
        reason: String,
        discoverBusyRetried: Boolean = false
    ) {
        val mgr = manager ?: return
        val ch = channel ?: run { start(); channel } ?: return
        cancelConnectTimeout()
        cancelBusyRetry()
        clearPendingAutoConnect()
        lastLoggedPeerSummary = null

        pendingAutoConnectSaved = saved
        _state.value = _state.value.copy(
            pendingGroupConflict = null,
            isDiscovering = true,
            isConnecting = true,
            statusText = "正在搜索已保存的仪表…"
        )
        onLog?.invoke("一键重连：启动 Wi-Fi Direct 扫描以查找 ${saved.name} (${saved.address})（$reason）")

        val timeoutTask = Runnable {
            autoConnectScanTimeoutRunnable = null
            if (pendingAutoConnectSaved == null || _state.value.isGroupFormed) return@Runnable
            clearPendingAutoConnect()
            errorDiscoverRetriedForMac = null
            stopDiscovery()
            _state.value = _state.value.copy(
                isDiscovering = false,
                isConnecting = false,
                statusText = "未搜索到附近仪表，请确认车辆已开机后重试"
            )
            onLog?.invoke("⚠️ 一键重连扫描超时（${AUTO_CONNECT_SCAN_TIMEOUT_MS / 1000} 秒未发现 ${saved.name} / ${saved.address}）")
            onReconnectFailed?.invoke("未搜索到附近仪表")
        }
        autoConnectScanTimeoutRunnable = timeoutTask
        mainHandler.postDelayed(timeoutTask, AUTO_CONNECT_SCAN_TIMEOUT_MS)

        mgr.discoverPeers(ch, object : WifiP2pManager.ActionListener {
            override fun onSuccess() {
                onLog?.invoke("一键重连扫描已启动（最长等待 ${AUTO_CONNECT_SCAN_TIMEOUT_MS / 1000} 秒，自动轮询并续扫）…")
                requestPeers()
                startPeerPolling()
                scheduleDiscoverRefresh(AUTO_CONNECT_DISCOVER_REFRESH_MS, isAutoConnect = true)
            }

            override fun onFailure(reasonCode: Int) {
                if (reasonCode == WifiP2pManager.BUSY && !discoverBusyRetried) {
                    onLog?.invoke("一键重连扫描暂时忙碌（BUSY），清理残留状态后 ${AUTO_CONNECT_DISCOVER_BUSY_RETRY_MS}ms 重试…")
                    runCatching { mgr.stopPeerDiscovery(ch, null) }
                    runCatching { mgr.cancelConnect(ch, null) }
                    val retry = Runnable {
                        autoConnectDiscoverRetryRunnable = null
                        val activeTarget = pendingAutoConnectSaved ?: return@Runnable
                        if (_state.value.isGroupFormed) return@Runnable
                        startDiscoverThenConnect(activeTarget, reason = "扫描忙碌后重试", discoverBusyRetried = true)
                    }
                    autoConnectDiscoverRetryRunnable = retry
                    mainHandler.postDelayed(retry, AUTO_CONNECT_DISCOVER_BUSY_RETRY_MS)
                    return
                }
                clearPendingAutoConnect()
                errorDiscoverRetriedForMac = null
                _state.value = _state.value.copy(
                    isDiscovering = false,
                    isConnecting = false,
                    statusText = "搜索仪表失败，请确认已开启 Wi-Fi 与定位后重试"
                )
                onLog?.invoke("一键重连扫描失败：${reasonText(reasonCode)}")
                onReconnectFailed?.invoke(reasonText(reasonCode))
            }
        })
    }

    private fun startPeerPolling() {
        peerPollRunnable?.let { mainHandler.removeCallbacks(it) }
        val task = object : Runnable {
            override fun run() {
                if (_state.value.isGroupFormed || (pendingAutoConnectSaved == null && !_state.value.isDiscovering)) {
                    peerPollRunnable = null
                    return
                }
                requestPeers()
                mainHandler.postDelayed(this, PEER_POLL_INTERVAL_MS)
            }
        }
        peerPollRunnable = task
        mainHandler.postDelayed(task, PEER_POLL_INTERVAL_MS)
    }

    @SuppressLint("MissingPermission")
    private fun scheduleDiscoverRefresh(intervalMs: Long, isAutoConnect: Boolean) {
        discoverRefreshRunnable?.let { mainHandler.removeCallbacks(it) }
        val task = object : Runnable {
            override fun run() {
                val stillActive = if (isAutoConnect) {
                    pendingAutoConnectSaved != null && !_state.value.isGroupFormed
                } else {
                    _state.value.isDiscovering && !_state.value.isGroupFormed
                }
                if (!stillActive) {
                    discoverRefreshRunnable = null
                    return
                }
                val mgr = manager
                val ch = channel
                if (mgr != null && ch != null && hasPermissions(appContext)) {
                    mgr.discoverPeers(ch, object : WifiP2pManager.ActionListener {
                        override fun onSuccess() {
                            onLog?.invoke(
                                if (isAutoConnect) {
                                    "一键重连自动续扫 Wi-Fi Direct（等待仪表完成开机广播…）"
                                } else {
                                    "已自动续扫附近 Wi-Fi Direct 仪表…"
                                }
                            )
                            requestPeers()
                        }

                        override fun onFailure(reason: Int) {
                            // Keep polling existing peer list even if refresh returned BUSY
                            requestPeers()
                        }
                    })
                }
                mainHandler.postDelayed(this, intervalMs)
            }
        }
        discoverRefreshRunnable = task
        mainHandler.postDelayed(task, intervalMs)
    }

    private fun stopPeerPolling() {
        peerPollRunnable?.let { mainHandler.removeCallbacks(it) }
        peerPollRunnable = null
        discoverRefreshRunnable?.let { mainHandler.removeCallbacks(it) }
        discoverRefreshRunnable = null
    }

    private fun clearPendingAutoConnect() {
        pendingAutoConnectSaved = null
        autoConnectScanTimeoutRunnable?.let { mainHandler.removeCallbacks(it) }
        autoConnectScanTimeoutRunnable = null
        autoConnectDiscoverRetryRunnable?.let { mainHandler.removeCallbacks(it) }
        autoConnectDiscoverRetryRunnable = null
        stopPeerPolling()
    }

    @SuppressLint("MissingPermission")
    private fun initiatePeerConnect(
        mgr: WifiP2pManager,
        ch: WifiP2pManager.Channel,
        peer: P2pPeerItem,
        busyAttempt: Int = 0
    ) {
        cancelConnectTimeout()
        cancelIpReadyWait()
        cancelBusyRetry()
        lastNotifiedGoKey = null
        requestedTargetPeer = peer
        _state.value = _state.value.copy(
            pendingGroupConflict = null,
            isConnecting = true,
            statusText = if (busyAttempt == 0) "正在连接 ${peer.deviceName}…" else "正在重试连接 ${peer.deviceName}…"
        )
        val config = WifiP2pConfig().apply {
            deviceAddress = peer.deviceAddress
            wps.setup = WpsInfo.PBC
            // Force dashboard to be Group Owner (typically 192.168.49.1)
            groupOwnerIntent = 0
        }
        if (busyAttempt == 0) {
            onLog?.invoke("发起 Wi-Fi Direct 连接：${peer.deviceName} (${peer.deviceAddress}), groupOwnerIntent=0")
        } else {
            onLog?.invoke("第 $busyAttempt 次自动重试 Wi-Fi Direct 连接：${peer.deviceName} (${peer.deviceAddress})")
        }
        scheduleConnectTimeout(mgr, ch, peer)
        mgr.connect(ch, config, object : WifiP2pManager.ActionListener {
            override fun onSuccess() {
                onLog?.invoke("Wi-Fi Direct 邀请已发出，等待仪表接受并建立组网（30 秒超时保护）…")
            }

            override fun onFailure(reason: Int) {
                cancelConnectTimeout()
                if (reason == WifiP2pManager.BUSY && busyAttempt < BUSY_RETRY_MAX_ATTEMPTS) {
                    scheduleBusyRetry(mgr, ch, peer, busyAttempt)
                    return
                }
                if (reason == WifiP2pManager.ERROR &&
                    !errorDiscoverRetriedForMac.equals(peer.deviceAddress, ignoreCase = true)
                ) {
                    errorDiscoverRetriedForMac = peer.deviceAddress.uppercase()
                    onLog?.invoke("Wi-Fi Direct 直连返回内部错误（目标可能不在系统实时缓存中），自动先扫描刷新再连接…")
                    startDiscoverThenConnect(
                        saved = SavedP2pDashboard(peer.deviceName, peer.deviceAddress),
                        reason = "直连返回 ERROR 自动刷新扫描"
                    )
                    return
                }
                cancelBusyRetry()
                errorDiscoverRetriedForMac = null
                val uiStatus = if (reason == WifiP2pManager.BUSY) {
                    "连接忙碌，请点「扫描附近仪表」或开关手机 Wi-Fi 后重试"
                } else {
                    "连接失败，请确认车辆已开机并开启手机 Wi-Fi 与定位后重试"
                }
                _state.value = _state.value.copy(
                    isConnecting = false,
                    statusText = uiStatus
                )
                if (reason == WifiP2pManager.BUSY && busyAttempt > 0) {
                    onLog?.invoke("Wi-Fi Direct 连接失败（已自动重试 $busyAttempt 次仍 BUSY）：${reasonText(reason)}，可能正处于普通 Wi-Fi 自动连接/切换中")
                } else {
                    onLog?.invoke("Wi-Fi Direct 连接失败：${reasonText(reason)}")
                }
                onReconnectFailed?.invoke(reasonText(reason))
            }
        })
    }

    @SuppressLint("MissingPermission")
    private fun scheduleBusyRetry(
        mgr: WifiP2pManager,
        ch: WifiP2pManager.Channel,
        peer: P2pPeerItem,
        currentAttempt: Int
    ) {
        cancelBusyRetry()
        val nextAttempt = currentAttempt + 1
        val delayMs = if (currentAttempt == 0) BUSY_RETRY_FIRST_DELAY_MS else BUSY_RETRY_DISCOVER_DELAY_MS
        _state.value = _state.value.copy(
            isConnecting = true,
            statusText = "正在重试连接 ${peer.deviceName}…"
        )
        if (currentAttempt == 0) {
            onLog?.invoke("Wi-Fi Direct 系统忙碌（BUSY），正在清理残留状态并在 ${delayMs}ms 后自动重试（第 $nextAttempt/$BUSY_RETRY_MAX_ATTEMPTS 次）…")
            runCatching { mgr.stopPeerDiscovery(ch, null) }
            runCatching { mgr.cancelConnect(ch, null) }
        } else {
            onLog?.invoke("Wi-Fi Direct 仍处于忙碌状态，正在刷新设备扫描并在 ${delayMs}ms 后最后一次重试（第 $nextAttempt/$BUSY_RETRY_MAX_ATTEMPTS 次）…")
            runCatching { mgr.cancelConnect(ch, null) }
            runCatching {
                mgr.discoverPeers(ch, object : WifiP2pManager.ActionListener {
                    override fun onSuccess() {}
                    override fun onFailure(reason: Int) {}
                })
            }
        }
        val task = Runnable {
            busyRetryRunnable = null
            if (requestedTargetPeer?.deviceAddress != peer.deviceAddress || _state.value.isGroupFormed) {
                return@Runnable
            }
            val activeChannel = channel ?: return@Runnable
            initiatePeerConnect(mgr, activeChannel, peer, busyAttempt = nextAttempt)
        }
        busyRetryRunnable = task
        mainHandler.postDelayed(task, delayMs)
    }

    @SuppressLint("MissingPermission")
    private fun scheduleConnectTimeout(mgr: WifiP2pManager, ch: WifiP2pManager.Channel, peer: P2pPeerItem) {
        cancelConnectTimeout()
        val task = Runnable {
            connectTimeoutRunnable = null
            cancelBusyRetry()
            if (_state.value.isConnecting && !_state.value.isGroupFormed) {
                runCatching { mgr.cancelConnect(ch, null) }
                errorDiscoverRetriedForMac = null
                _state.value = _state.value.copy(
                    isConnecting = false,
                    statusText = "连接 ${peer.deviceName} 超时，请确认仪表已开机后重试"
                )
                onLog?.invoke("⚠️ Wi-Fi Direct 连接超时（30 秒未完成握手），已自动取消挂载")
                onReconnectFailed?.invoke("连接超时")
            }
        }
        connectTimeoutRunnable = task
        mainHandler.postDelayed(task, CONNECT_TIMEOUT_MS)
    }

    private fun cancelConnectTimeout() {
        connectTimeoutRunnable?.let { mainHandler.removeCallbacks(it) }
        connectTimeoutRunnable = null
    }

    private fun cancelIpReadyWait() {
        ipReadyRunnable?.let { mainHandler.removeCallbacks(it) }
        ipReadyRunnable = null
    }

    private fun cancelBusyRetry() {
        busyRetryRunnable?.let { mainHandler.removeCallbacks(it) }
        busyRetryRunnable = null
    }

    @SuppressLint("MissingPermission")
    fun disconnectGroup() {
        val mgr = manager ?: return
        val ch = channel ?: return
        cancelConnectTimeout()
        cancelIpReadyWait()
        cancelBusyRetry()
        clearPendingAutoConnect()
        errorDiscoverRetriedForMac = null
        requestedTargetPeer = null
        mgr.cancelConnect(ch, null)
        mgr.removeGroup(ch, object : WifiP2pManager.ActionListener {
            override fun onSuccess() {
                onLog?.invoke("已主动断开 Wi-Fi Direct 组网")
                handleDisconnected()
            }

            override fun onFailure(reason: Int) {
                onLog?.invoke("断开 Wi-Fi Direct 组返回：${reasonText(reason)}")
                handleDisconnected()
            }
        })
    }

    @SuppressLint("MissingPermission")
    fun refreshConnectionInfo(forceRenotify: Boolean = false) {
        val mgr = manager ?: return
        val ch = channel ?: run {
            if (!receiverRegistered) return
            channel = initChannel(mgr)
            channel
        } ?: return
        if (!hasPermissions(appContext)) return
        mgr.requestConnectionInfo(ch) { info: WifiP2pInfo? ->
            channelReinitAttempts = 0
            if (info == null || !info.groupFormed) {
                handleDisconnected()
                return@requestConnectionInfo
            }
            cancelConnectTimeout()
            cancelBusyRetry()
            clearPendingAutoConnect()
            errorDiscoverRetriedForMac = null
            if (forceRenotify) {
                lastNotifiedGoKey = null
            }
            val goIp = info.groupOwnerAddress?.hostAddress
            if (info.isGroupOwner) {
                cancelIpReadyWait()
                _state.value = _state.value.copy(
                    isConnecting = false,
                    isGroupFormed = true,
                    isGroupOwner = true,
                    isVerifiedNinebotGo = false,
                    groupOwnerAddress = goIp,
                    interfaceName = null,
                    statusText = "连接方向异常，请点断开后重新连接仪表"
                )
                onLog?.invoke("⚠️ Wi-Fi Direct 角色异常：手机成为 Group Owner ($goIp)，请断开重连让仪表做组长")
                return@requestConnectionInfo
            }

            mgr.requestGroupInfo(ch) { group: WifiP2pGroup? ->
                val owner = group?.owner
                val ifaceName = group?.getInterface()?.takeIf { it.isNotBlank() }
                val ownerName = owner?.deviceName?.ifBlank { group.networkName }
                    ?: requestedTargetPeer?.deviceName
                    ?: group?.networkName
                    ?: "Ninebot-P2P"
                val ownerMac = owner?.deviceAddress ?: requestedTargetPeer?.deviceAddress ?: ""
                val matchesRequested = requestedTargetPeer != null && (
                    requestedTargetPeer?.deviceAddress.equals(ownerMac, ignoreCase = true) ||
                        requestedTargetPeer?.deviceName.equals(ownerName, ignoreCase = true)
                    )
                val matchesSaved = _state.value.savedDashboard != null &&
                    _state.value.savedDashboard?.address.equals(ownerMac, ignoreCase = true)
                val matchesBleMac = macMatchesVehicleBle(ownerMac, knownVehicleBleMac)
                val matchesDirectSoftAp = looksLikeNinebotDirectSoftAp(ownerName, goIp)
                val matchesKeyword = looksLikeNinebotDashboard(ownerName)
                val verified = matchesRequested || matchesSaved || matchesBleMac || matchesDirectSoftAp || matchesKeyword
                val verifyTag = when {
                    matchesBleMac -> "通过 (BLE-MAC匹配)"
                    matchesDirectSoftAp -> "通过 (DIRECT 192.168.1.1)"
                    matchesRequested -> "通过 (手动选中)"
                    matchesSaved -> "通过 (已保存仪表)"
                    matchesKeyword -> "通过"
                    else -> "未识别"
                }

                if (verified && parseMacBytes(ownerMac) != null) {
                    saveDashboard(SavedP2pDashboard(ownerName, ownerMac))
                }
                _state.value = _state.value.copy(
                    isConnecting = false,
                    isGroupFormed = true,
                    isGroupOwner = false,
                    isVerifiedNinebotGo = verified,
                    groupOwnerAddress = goIp,
                    interfaceName = ifaceName,
                    connectedDeviceName = ownerName,
                    connectedDeviceMac = ownerMac,
                    savedDashboard = loadSavedDashboard(),
                    statusText = if (verified) {
                        "已直连仪表：$ownerName"
                    } else {
                        "已连接设备：$ownerName（未识别为九号仪表，请核对）"
                    }
                )
                onLog?.invoke("Wi-Fi Direct 组网就绪：GO=$ownerName ($ownerMac) IP=$goIp 网卡=${ifaceName ?: "auto"} | 身份校验=$verifyTag")
                if (verified && !goIp.isNullOrBlank()) {
                    waitForLocalIpAndNotify(goIp, ownerName, ifaceName, attempt = 0)
                }
            }
        }
    }

    private fun waitForLocalIpAndNotify(
        goIp: String,
        ownerName: String,
        ifaceName: String?,
        attempt: Int
    ) {
        cancelIpReadyWait()
        val goKey = "$goIp|${ifaceName ?: ""}"
        if (lastNotifiedGoKey == goKey) return

        val ready = AndroidNetworkAddress.hasReadyLocalIPv4ForTarget(goIp, ifaceName)
        if (ready || attempt >= IP_READY_MAX_ATTEMPTS) {
            val localIp = AndroidNetworkAddress.resolveLocalIPv4(goIp, preferP2p = true, preferredInterfaceName = ifaceName)
            if (ready) {
                onLog?.invoke("P2P 本机网卡 IPv4 已就绪：${ifaceName ?: "p2p"}=${localIp ?: "auto"} -> GO=$goIp")
            } else {
                onLog?.invoke("⚠️ 等待 P2P 网卡 IPv4 超时（5s，${ifaceName ?: "p2p"}），仍尝试继续推流")
            }
            _state.value = _state.value.copy(statusText = "已直连仪表：$ownerName")
            lastNotifiedGoKey = goKey
            onGoReady?.invoke(goIp, ownerName, ifaceName)
            return
        }

        if (attempt == 0) {
            _state.value = _state.value.copy(statusText = "已连仪表，正在准备投屏通道…")
            onLog?.invoke("Wi-Fi Direct 组已建立，正在等待网卡 ${ifaceName ?: "p2p"} 获取 DHCP IPv4…")
        }
        val retry = Runnable {
            ipReadyRunnable = null
            if (!_state.value.isGroupFormed || _state.value.isGroupOwner) return@Runnable
            waitForLocalIpAndNotify(goIp, ownerName, ifaceName, attempt + 1)
        }
        ipReadyRunnable = retry
        mainHandler.postDelayed(retry, IP_READY_RETRY_DELAY_MS)
    }

    private fun handleDisconnected() {
        val wasFormed = _state.value.isGroupFormed
        val retryingBusy = !wasFormed && (busyRetryRunnable != null || pendingAutoConnectSaved != null)
        cancelConnectTimeout()
        cancelIpReadyWait()
        lastNotifiedGoKey = null
        _state.value = _state.value.copy(
            isConnecting = retryingBusy,
            isGroupFormed = false,
            isGroupOwner = false,
            isVerifiedNinebotGo = false,
            groupOwnerAddress = null,
            interfaceName = null,
            connectedDeviceName = null,
            connectedDeviceMac = null,
            statusText = if (retryingBusy) _state.value.statusText else "未连接九号仪表"
        )
        if (wasFormed) {
            onLog?.invoke("Wi-Fi Direct 组网已断开")
            onDisconnected?.invoke()
        }
    }

    private fun loadSavedDashboard(): SavedP2pDashboard? {
        val name = prefs.getString(KEY_SAVED_NAME, null)
        val mac = prefs.getString(KEY_SAVED_MAC, null)
        return if (!name.isNullOrBlank() && !mac.isNullOrBlank()) SavedP2pDashboard(name, mac) else null
    }

    private fun saveDashboard(dash: SavedP2pDashboard) {
        prefs.edit()
            .putString(KEY_SAVED_NAME, dash.name)
            .putString(KEY_SAVED_MAC, dash.address)
            .apply()
    }

    private fun reasonText(reason: Int): String = when (reason) {
        WifiP2pManager.P2P_UNSUPPORTED -> "设备不支持 P2P"
        WifiP2pManager.BUSY -> "系统 Wi-Fi 忙碌，请稍后重试"
        WifiP2pManager.ERROR -> "内部错误（请确认已开启 Wi-Fi 与定位开关）"
        else -> "错误码 $reason"
    }
}
