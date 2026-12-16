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

data class TupoozP2pPeer(
    val deviceName: String,
    val deviceAddress: String,
    val status: Int,
    val looksLikeTupooz: Boolean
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

data class TupoozSavedPeer(
    val name: String,
    val address: String
)

data class TupoozP2pState(
    val wifiP2pEnabled: Boolean = false,
    val isDiscovering: Boolean = false,
    val isConnecting: Boolean = false,
    val isConnected: Boolean = false,
    val isGroupOwner: Boolean = false,
    val groupOwnerAddress: String? = null,
    val interfaceName: String? = null,
    val connectedDeviceName: String? = null,
    val connectedDeviceMac: String? = null,
    val allPeers: List<TupoozP2pPeer> = emptyList(),
    val showAllDevices: Boolean = false,
    val savedPeer: TupoozSavedPeer? = null,
    val statusText: String = "未连接突破者车机"
) {
    val visiblePeers: List<TupoozP2pPeer>
        get() = if (showAllDevices) allPeers else allPeers.filter { it.looksLikeTupooz }
}

/**
 * Wi-Fi Direct connector for the Tupooz / 突破者 head unit.
 *
 * The official app does NOT join the head unit's `CARLINK-xxxxxx` SoftAP directly. It forms a
 * Wi-Fi Direct (P2P) group with the head unit first, reads `WifiP2pInfo.groupOwnerAddress`, and
 * only then opens TCP 4334 to that address. That P2P handshake is also what makes the head unit
 * switch its video source to "WIFI视频" / start its decoder.
 *
 * This connector mirrors that flow:
 *  - discovers P2P peers,
 *  - connects with `groupOwnerIntent = 0` and PBC so the head unit stays Group Owner,
 *  - waits for `groupOwnerAddress` and reports it to [AndroidTupoozStreamer],
 *  - remembers the last head-unit P2P device for one-tap / auto-cast reconnects.
 */
class TupoozP2pConnector(context: Context) {

    companion object {
        private const val PREFS_NAME = "ninebotdash_tupooz_p2p"
        private const val KEY_SAVED_NAME = "last_peer_name"
        private const val KEY_SAVED_MAC = "last_peer_mac"
        private const val CONNECT_TIMEOUT_MS = 25_000L
        private const val DISCOVERY_TIMEOUT_MS = 15_000L
        private const val BUSY_RETRY_DELAY_MS = 1_500L

        fun requiredPermissions(): Array<String> =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                arrayOf(Manifest.permission.NEARBY_WIFI_DEVICES)
            } else {
                arrayOf(Manifest.permission.ACCESS_FINE_LOCATION)
            }

        fun hasPermissions(context: Context): Boolean = requiredPermissions().all { perm ->
            ContextCompat.checkSelfPermission(context, perm) == PackageManager.PERMISSION_GRANTED
        }

        /**
         * Broad name matching for the first scan. If the head unit advertises an unexpected name,
         * the scanner sheet lists every P2P peer and the user can tap it manually.
         */
        fun looksLikeTupoozPeer(name: String): Boolean {
            val u = name.trim().uppercase()
            if (u.isEmpty()) return false
            return u.contains("CARLINK") ||
                u.contains("TUPOOZ") ||
                u.contains("BREAKTHROUGH") ||
                u.contains("SUNXI") ||
                u.contains("M12") ||
                u.contains("M2 PRO") ||
                u.contains("M2 MAX") ||
                u.contains("M2 QR") ||
                name.contains("突破者")
        }
    }

    private val appContext = context.applicationContext
    private val mainHandler = Handler(Looper.getMainLooper())
    private val prefs = appContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    private val manager: WifiP2pManager? =
        appContext.getSystemService(Context.WIFI_P2P_SERVICE) as? WifiP2pManager

    private var channel: WifiP2pManager.Channel? = null
    private var receiverRegistered = false
    private var autoConnectWanted = false
    private var pendingTarget: TupoozP2pPeer? = null
    private var notifiedConnectedKey: String? = null
    private var retryRunnable: Runnable? = null
    private var timeoutRunnable: Runnable? = null
    private var discoveryTimeoutRunnable: Runnable? = null
    private var ipReadyRunnable: Runnable? = null

    private val _state = MutableStateFlow(TupoozP2pState(savedPeer = loadSavedPeer()))
    val state: StateFlow<TupoozP2pState> = _state.asStateFlow()

    var onLog: ((String) -> Unit)? = null
    var onConnected: ((groupOwnerIp: String, deviceName: String) -> Unit)? = null
    var onDisconnected: (() -> Unit)? = null

    val hasSavedPeer: Boolean
        get() = loadSavedPeer() != null

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            when (intent?.action) {
                WifiP2pManager.WIFI_P2P_STATE_CHANGED_ACTION -> {
                    val enabled = intent.getIntExtra(
                        WifiP2pManager.EXTRA_WIFI_STATE,
                        WifiP2pManager.WIFI_P2P_STATE_DISABLED
                    ) == WifiP2pManager.WIFI_P2P_STATE_ENABLED
                    _state.value = _state.value.copy(
                        wifiP2pEnabled = enabled,
                        statusText = if (enabled) _state.value.statusText else "系统 Wi-Fi Direct 未开启"
                    )
                    if (enabled && autoConnectWanted) startDiscoveryInternal()
                }
                WifiP2pManager.WIFI_P2P_PEERS_CHANGED_ACTION -> requestPeers()
                WifiP2pManager.WIFI_P2P_CONNECTION_CHANGED_ACTION -> refreshConnectionInfo()
            }
        }
    }

    private fun ensureStarted() {
        val mgr = manager ?: run {
            _state.value = _state.value.copy(statusText = "当前设备不支持 Wi-Fi Direct")
            onLog?.invoke("当前设备不支持 Wi-Fi Direct")
            return
        }
        if (channel == null) {
            channel = mgr.initialize(appContext, Looper.getMainLooper(), object : WifiP2pManager.ChannelListener {
                override fun onChannelDisconnected() {
                    channel = null
                    onLog?.invoke("Wi-Fi Direct 通道已断开")
                }
            })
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
        _state.value = _state.value.copy(
            wifiP2pEnabled = (appContext.getSystemService(Context.WIFI_SERVICE) as? android.net.wifi.WifiManager)
                ?.isWifiEnabled == true
        )
    }

    fun start() {
        ensureStarted()
        refreshConnectionInfo()
    }

    fun stop() {
        cancelTimers()
        if (receiverRegistered) {
            runCatching { appContext.unregisterReceiver(receiver) }
            receiverRegistered = false
        }
    }

    fun setShowAllDevices(showAll: Boolean) {
        _state.value = _state.value.copy(showAllDevices = showAll)
    }

    fun startDiscovery() {
        ensureStarted()
        autoConnectWanted = true
        startDiscoveryInternal()
    }

    private fun startDiscoveryInternal() {
        val mgr = manager ?: return
        val ch = channel ?: return
        if (!hasPermissions(appContext)) {
            _state.value = _state.value.copy(statusText = "缺少附近 Wi-Fi / 定位权限，请先授予权限")
            onLog?.invoke("缺少附近 Wi-Fi / 定位权限")
            return
        }
        if (_state.value.isConnected || _state.value.isConnecting) return
        _state.value = _state.value.copy(
            isDiscovering = true,
            statusText = if (_state.value.allPeers.isEmpty()) "正在搜索车机 Wi-Fi Direct 信号…" else _state.value.statusText
        )
        cancelDiscoveryTimeout()
        discoveryTimeoutRunnable = Runnable {
            if (!_state.value.isConnected && !_state.value.isConnecting) {
                _state.value = _state.value.copy(
                    isDiscovering = false,
                    statusText = if (_state.value.allPeers.isEmpty()) "未发现车机，请确认车机已打开「WIFI视频」界面" else _state.value.statusText
                )
            }
            discoveryTimeoutRunnable = null
        }.also { mainHandler.postDelayed(it, DISCOVERY_TIMEOUT_MS) }
        try {
            mgr.discoverPeers(ch, object : WifiP2pManager.ActionListener {
                override fun onSuccess() {
                    onLog?.invoke("开始搜索附近 Wi-Fi Direct 设备")
                }

                override fun onFailure(reason: Int) {
                    onLog?.invoke("搜索 Wi-Fi Direct 设备失败：${reasonText(reason)}")
                    if (reason == WifiP2pManager.BUSY && autoConnectWanted) {
                        scheduleRetry { startDiscoveryInternal() }
                    } else {
                        _state.value = _state.value.copy(isDiscovering = false)
                    }
                }
            })
        } catch (e: SecurityException) {
            _state.value = _state.value.copy(isDiscovering = false, statusText = "缺少 Wi-Fi Direct 权限")
            onLog?.invoke("缺少 Wi-Fi Direct 权限：${e.message}")
        }
    }

    fun stopDiscovery() {
        cancelDiscoveryTimeout()
        val mgr = manager ?: return
        val ch = channel ?: return
        try {
            mgr.stopPeerDiscovery(ch, object : WifiP2pManager.ActionListener {
                override fun onSuccess() {}
                override fun onFailure(reason: Int) {}
            })
        } catch (_: SecurityException) {
        }
        _state.value = _state.value.copy(isDiscovering = false)
    }

    fun requestPeers() {
        val mgr = manager ?: return
        val ch = channel ?: return
        if (!hasPermissions(appContext)) return
        try {
            @Suppress("DEPRECATION")
            mgr.requestPeers(ch) { deviceList ->
                val peers = deviceList.deviceList
                    .filter { it.deviceAddress.isNotBlank() }
                    .map {
                        TupoozP2pPeer(
                            deviceName = it.deviceName?.trim().orEmpty().ifEmpty { it.deviceAddress },
                            deviceAddress = it.deviceAddress,
                            status = it.status,
                            looksLikeTupooz = looksLikeTupoozPeer(it.deviceName.orEmpty())
                        )
                    }
                    .sortedWith(
                        compareByDescending<TupoozP2pPeer> { it.looksLikeTupooz }
                            .thenByDescending { it.status == WifiP2pDevice.CONNECTED }
                            .thenBy { it.deviceName.lowercase() }
                    )
                _state.value = _state.value.copy(allPeers = peers)
                if (autoConnectWanted && !_state.value.isConnected && !_state.value.isConnecting) {
                    val target = chooseTarget(peers)
                    if (target != null) {
                        onLog?.invoke("发现目标车机：${target.deviceName} (${target.deviceAddress})")
                        connectToPeer(target)
                    }
                }
            }
        } catch (e: SecurityException) {
            onLog?.invoke("读取 Wi-Fi Direct 设备列表失败：${e.message}")
        }
    }

    private fun chooseTarget(peers: List<TupoozP2pPeer>): TupoozP2pPeer? {
        if (peers.isEmpty()) return null
        pendingTarget?.let { wanted ->
            peers.firstOrNull { it.deviceAddress.equals(wanted.deviceAddress, ignoreCase = true) }?.let { return it }
            peers.firstOrNull { it.deviceName.equals(wanted.deviceName, ignoreCase = true) }?.let { return it }
        }
        val saved = loadSavedPeer()
        if (saved != null) {
            peers.firstOrNull { it.deviceAddress.equals(saved.address, ignoreCase = true) }?.let { return it }
            peers.firstOrNull { it.deviceName.equals(saved.name, ignoreCase = true) }?.let { return it }
        }
        val matches = peers.filter { it.looksLikeTupooz }
        return if (matches.size == 1) matches.first() else null
    }

    fun connectSavedOrDiscover() {
        ensureStarted()
        if (!hasPermissions(appContext)) {
            _state.value = _state.value.copy(statusText = "缺少附近 Wi-Fi / 定位权限，请先授予权限")
            onLog?.invoke("连接突破者车机需要附近 Wi-Fi 与定位权限")
            return
        }
        if (_state.value.isConnected) {
            _state.value.groupOwnerAddress?.let { ip ->
                _state.value.connectedDeviceName?.let { name -> onConnected?.invoke(ip, name) }
            }
            return
        }
        autoConnectWanted = true
        loadSavedPeer()?.let { saved ->
            pendingTarget = TupoozP2pPeer(saved.name, saved.address, WifiP2pDevice.AVAILABLE, true)
        }
        startDiscoveryInternal()
    }

    fun connectToPeer(peer: TupoozP2pPeer) {
        ensureStarted()
        val mgr = manager ?: return
        val ch = channel ?: return
        if (!hasPermissions(appContext)) {
            _state.value = _state.value.copy(statusText = "缺少附近 Wi-Fi / 定位权限，请先授予权限")
            return
        }
        if (_state.value.isConnecting || _state.value.isConnected) return
        cancelConnectTimeout()
        pendingTarget = peer
        val config = WifiP2pConfig().apply {
            deviceAddress = peer.deviceAddress
            wps.setup = WpsInfo.PBC
        }
        _state.value = _state.value.copy(
            isDiscovering = false,
            isConnecting = true,
            statusText = "正在连接 ${peer.deviceName}…"
        )
        onLog?.invoke("请求 Wi-Fi Direct 连接：${peer.deviceName} (${peer.deviceAddress})")
        timeoutRunnable = Runnable {
            if (_state.value.isConnecting) {
                _state.value = _state.value.copy(
                    isConnecting = false,
                    statusText = "连接车机超时，请确认车机已打开「WIFI视频」界面"
                )
                onLog?.invoke("连接车机超时（${CONNECT_TIMEOUT_MS / 1000} 秒）")
            }
            timeoutRunnable = null
        }.also { mainHandler.postDelayed(it, CONNECT_TIMEOUT_MS) }
        try {
            mgr.connect(ch, config, object : WifiP2pManager.ActionListener {
                override fun onSuccess() {
                    onLog?.invoke("Wi-Fi Direct 连接请求已接受，等待组网…")
                }

                override fun onFailure(reason: Int) {
                    cancelConnectTimeout()
                    _state.value = _state.value.copy(
                        isConnecting = false,
                        statusText = "连接车机失败：${reasonText(reason)}"
                    )
                    onLog?.invoke("Wi-Fi Direct 连接失败：${reasonText(reason)}")
                    if (reason == WifiP2pManager.BUSY && autoConnectWanted) {
                        scheduleRetry { startDiscoveryInternal() }
                    }
                }
            })
        } catch (e: SecurityException) {
            cancelConnectTimeout()
            _state.value = _state.value.copy(isConnecting = false, statusText = "缺少 Wi-Fi Direct 权限")
            onLog?.invoke("Wi-Fi Direct 连接权限不足：${e.message}")
        }
    }

    @SuppressLint("MissingPermission")
    fun refreshConnectionInfo() {
        val mgr = manager ?: return
        val ch = channel ?: run {
            ensureStarted()
            channel
        } ?: return
        if (!hasPermissions(appContext)) return
        try {
            mgr.requestConnectionInfo(ch) { info: WifiP2pInfo? ->
                if (info == null || !info.groupFormed) {
                    handleDisconnected()
                    return@requestConnectionInfo
                }
                if (info.isGroupOwner) {
                    _state.value = _state.value.copy(
                        isConnected = false,
                        isConnecting = false,
                        isDiscovering = false,
                        isGroupOwner = true,
                        statusText = "连接方向异常：手机成了组长，请断开后重试"
                    )
                    onLog?.invoke("⚠️ Wi-Fi Direct 角色异常：手机成为 Group Owner")
                    return@requestConnectionInfo
                }
                val goIp = info.groupOwnerAddress?.hostAddress
                if (goIp.isNullOrBlank()) {
                    onLog?.invoke("Wi-Fi Direct 已组网但未拿到车机 IP")
                    return@requestConnectionInfo
                }
                mgr.requestGroupInfo(ch) { group: WifiP2pGroup? ->
                    val owner = group?.owner
                    val fallback = pendingTarget
                    val ownerName = owner?.deviceName?.ifBlank { null }
                        ?: fallback?.deviceName
                        ?: group?.networkName
                        ?: "突破者车机"
                    val ownerMac = owner?.deviceAddress?.ifBlank { null }
                        ?: fallback?.deviceAddress
                        ?: ""
                    val ifaceName = group?.getInterface()?.takeIf { it.isNotBlank() }
                    val key = "$goIp|$ownerMac|$ownerName"
                    cancelConnectTimeout()
                    cancelDiscoveryTimeout()
                    cancelRetry()
                    _state.value = _state.value.copy(
                        isConnected = true,
                        isConnecting = false,
                        isDiscovering = false,
                        isGroupOwner = false,
                        groupOwnerAddress = goIp,
                        interfaceName = ifaceName,
                        connectedDeviceName = ownerName,
                        connectedDeviceMac = ownerMac,
                        savedPeer = TupoozSavedPeer(ownerName, ownerMac).also { savePeer(it) },
                        statusText = "已通过 Wi-Fi Direct 连接 $ownerName"
                    )
                    onLog?.invoke("Wi-Fi Direct 组网就绪：GO=$ownerName ($ownerMac) IP=$goIp 网卡=${ifaceName ?: "auto"}")
                    notifyWhenIpReady(key, goIp, ownerName, ifaceName, attempt = 0)
                }
            }
        } catch (e: SecurityException) {
            onLog?.invoke("查询 Wi-Fi Direct 连接信息失败：${e.message}")
        }
    }

    private fun notifyWhenIpReady(
        key: String,
        goIp: String,
        ownerName: String,
        ifaceName: String?,
        attempt: Int
    ) {
        if (notifiedConnectedKey == key) return
        val ready = AndroidNetworkAddress.hasReadyLocalIPv4ForTarget(goIp, ifaceName)
        if (!ready && attempt < 16) {
            cancelIpReadyWait()
            ipReadyRunnable = Runnable {
                ipReadyRunnable = null
                notifyWhenIpReady(key, goIp, ownerName, ifaceName, attempt + 1)
            }.also { mainHandler.postDelayed(it, 300L) }
            return
        }
        cancelIpReadyWait()
        notifiedConnectedKey = key
        if (ready) {
            onLog?.invoke("P2P 本机网卡 IPv4 已就绪：" + (ifaceName ?: "p2p"))
        } else {
            onLog?.invoke("⚠️ 等待 P2P 网卡 IPv4 超时（4.8s），仍尝试开始投屏")
        }
        onConnected?.invoke(goIp, ownerName)
    }

    private fun cancelIpReadyWait() {
        ipReadyRunnable?.let { mainHandler.removeCallbacks(it) }
        ipReadyRunnable = null
    }

    private fun handleDisconnected() {
        val wasConnected = _state.value.isConnected || notifiedConnectedKey != null
        val wasConnecting = _state.value.isConnecting
        if (!wasConnected && !wasConnecting) return
        cancelConnectTimeout()
        cancelIpReadyWait()
        notifiedConnectedKey = null
        _state.value = _state.value.copy(
            isConnected = false,
            isConnecting = false,
            isGroupOwner = false,
            groupOwnerAddress = null,
            interfaceName = null,
            connectedDeviceName = null,
            connectedDeviceMac = null,
            statusText = "车机 Wi-Fi Direct 已断开"
        )
        onLog?.invoke("车机 Wi-Fi Direct 已断开")
        if (wasConnected) onDisconnected?.invoke()
    }

    fun disconnect() {
        autoConnectWanted = false
        pendingTarget = null
        cancelTimers()
        notifiedConnectedKey = null
        val mgr = manager
        val ch = channel
        if (mgr != null && ch != null) {
            try {
                mgr.removeGroup(ch, object : WifiP2pManager.ActionListener {
                    override fun onSuccess() {
                        onLog?.invoke("已断开 Wi-Fi Direct 组")
                    }

                    override fun onFailure(reason: Int) {
                        onLog?.invoke("断开 Wi-Fi Direct 组返回：${reasonText(reason)}")
                    }
                })
            } catch (e: SecurityException) {
                onLog?.invoke("断开 Wi-Fi Direct 失败：${e.message}")
            }
        }
        _state.value = _state.value.copy(
            isConnected = false,
            isConnecting = false,
            isDiscovering = false,
            isGroupOwner = false,
            groupOwnerAddress = null,
            interfaceName = null,
            connectedDeviceName = null,
            connectedDeviceMac = null,
            statusText = "未连接突破者车机"
        )
    }

    private fun scheduleRetry(block: () -> Unit) {
        cancelRetry()
        retryRunnable = Runnable {
            retryRunnable = null
            if (autoConnectWanted && !_state.value.isConnected && !_state.value.isConnecting) block()
        }.also { mainHandler.postDelayed(it, BUSY_RETRY_DELAY_MS) }
    }

    private fun cancelRetry() {
        retryRunnable?.let { mainHandler.removeCallbacks(it) }
        retryRunnable = null
    }

    private fun cancelConnectTimeout() {
        timeoutRunnable?.let { mainHandler.removeCallbacks(it) }
        timeoutRunnable = null
    }

    private fun cancelDiscoveryTimeout() {
        discoveryTimeoutRunnable?.let { mainHandler.removeCallbacks(it) }
        discoveryTimeoutRunnable = null
    }

    private fun cancelTimers() {
        cancelRetry()
        cancelIpReadyWait()
        cancelConnectTimeout()
        cancelDiscoveryTimeout()
    }

    private fun loadSavedPeer(): TupoozSavedPeer? {
        val name = prefs.getString(KEY_SAVED_NAME, "").orEmpty().trim()
        val mac = prefs.getString(KEY_SAVED_MAC, "").orEmpty().trim()
        if (name.isEmpty() && mac.isEmpty()) return null
        return TupoozSavedPeer(name, mac)
    }

    private fun savePeer(peer: TupoozSavedPeer) {
        prefs.edit()
            .putString(KEY_SAVED_NAME, peer.name)
            .putString(KEY_SAVED_MAC, peer.address)
            .apply()
    }

    private fun reasonText(reason: Int): String = when (reason) {
        WifiP2pManager.P2P_UNSUPPORTED -> "设备不支持 Wi-Fi Direct"
        WifiP2pManager.BUSY -> "系统 Wi-Fi Direct 正忙"
        WifiP2pManager.ERROR -> "系统返回错误"
        else -> "未知错误($reason)"
    }
}
