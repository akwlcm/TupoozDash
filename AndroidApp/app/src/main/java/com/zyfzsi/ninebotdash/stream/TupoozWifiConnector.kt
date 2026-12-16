// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.stream

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.ScanResult
import android.net.wifi.WifiManager
import android.net.wifi.WifiNetworkSpecifier
import android.net.wifi.WifiNetworkSuggestion
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.core.content.ContextCompat
import java.net.Inet4Address

/**
 * Connects to the Tupooz / 突破者 head-unit SoftAP (`CARLINK-xxxxxx`).
 *
 * Android does not let a normal app silently join a brand-new Wi-Fi network, so this uses
 * [WifiNetworkSpecifier]: the system displays its own one-tap confirmation and then keeps the
 * requested network alive for as long as this callback is registered. The existing
 * [AndroidTupoozStreamer] already binds its TCP socket to the network that owns 192.168.10.0/24,
 * so once DHCP finishes the stream can start immediately on 192.168.10.1:4334.
 *
 * The head unit hotspot is normally a hidden 5 GHz WPA2 AP. [WifiNetworkSpecifier.Builder.setIsHiddenSsid]
 * and [WifiNetworkSpecifier.Builder.setBand] are only available on Android 10 (API 29) and newer;
 * on older releases we return a clear error instead of pretending the connection worked.
 */
class TupoozWifiConnector(context: Context) {

    data class Config(
        val ssid: String,
        val password: String,
        val hidden: Boolean = true,
        /** `auto`, `5g`, or `2.4g`. */
        val band: String = BAND_5G
    )

    data class State(
        val isConnecting: Boolean = false,
        val isConnected: Boolean = false,
        val message: String = "未连接车机热点"
    )

    interface Listener {
        fun onStateChanged(state: State)
        fun onConnected() {}
        fun onLost() {}
    }

    private val appContext = context.applicationContext
    private val mainHandler = Handler(Looper.getMainLooper())
    private val connectivityManager =
        appContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager

    private var activeCallback: ConnectivityManager.NetworkCallback? = null
    private var activeNetwork: Network? = null
    private var activeConfig: Config? = null
    private var generation: Long = 0L
    private var connected = false
    private var listener: Listener? = null
    private var activeSuggestionKey: String? = null

    val currentState: State
        get() = if (connected) State(isConnected = true, message = "已连接车机热点") else State()

    fun connect(config: Config, listener: Listener) {
        val cleanedSsid = config.ssid.trim()
        if (cleanedSsid.isEmpty()) {
            listener.onStateChanged(State(message = "热点名称为空，请先在热点设置中填写"))
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            listener.onStateChanged(State(message = "Android 10 以下不支持隐藏热点直连，请先在系统 Wi-Fi 设置中手动添加网络"))
            return
        }
        val cm = connectivityManager
        if (cm == null) {
            listener.onStateChanged(State(message = "系统 ConnectivityManager 不可用"))
            return
        }
        if (!hasPermissions(appContext)) {
            listener.onStateChanged(State(message = "缺少附近 Wi-Fi / 定位权限，请先授予权限"))
            return
        }
        val password = config.password
        if (password.isNotEmpty() && password.length < 8) {
            listener.onStateChanged(State(message = "WPA2 热点密码至少 8 位，请检查密码"))
            return
        }

        disconnectInternal(notify = false)
        val gen = ++generation
        this.listener = listener
        activeConfig = config.copy(ssid = cleanedSsid)

        mainHandler.post {
            if (gen != generation) return@post
            listener.onStateChanged(State(isConnecting = true, message = "正在请求连接 $cleanedSsid…"))
        }

        val specifier = buildSpecifier(config.copy(ssid = cleanedSsid)) ?: run {
            listener.onStateChanged(State(message = "热点参数无效，无法发起连接"))
            return
        }
        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            // This is an offline dashboard AP: do not require validated internet access.
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .setNetworkSpecifier(specifier)
            .build()

        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                if (gen != generation) return
                activeNetwork = network
                maybeComplete(network, gen)
            }

            override fun onCapabilitiesChanged(network: Network, networkCapabilities: NetworkCapabilities) {
                if (gen != generation) return
                maybeComplete(network, gen)
            }

            override fun onLinkPropertiesChanged(network: Network, linkProperties: android.net.LinkProperties) {
                if (gen != generation) return
                maybeComplete(network, gen)
            }

            override fun onUnavailable() {
                if (gen != generation) return
                activeCallback = null
                activeNetwork = null
                connected = false
                val ssid = activeConfig?.ssid ?: cleanedSsid
                val msg = "连接失败：未找到 $ssid。请确认车机已进入投屏模式、热点在附近，且密码正确"
                mainHandler.post {
                    if (gen != generation) return@post
                    listener.onStateChanged(State(message = msg))
                }
            }

            override fun onLost(network: Network) {
                if (gen != generation) return
                val wasConnected = connected
                activeNetwork = null
                connected = false
                activeCallback = null
                mainHandler.post {
                    if (gen != generation) return@post
                    listener.onStateChanged(State(isConnected = false, message = "车机热点已断开"))
                    if (wasConnected) listener.onLost()
                }
            }
        }

        activeCallback = callback
        runCatching {
            cm.requestNetwork(request, callback, REQUEST_TIMEOUT_MS)
        }.onFailure { error ->
            Log.w(TAG, "requestNetwork failed", error)
            if (gen == generation) {
                activeCallback = null
                activeNetwork = null
                connected = false
                mainHandler.post {
                    if (gen == generation) {
                        listener.onStateChanged(State(message = "系统拒绝连接请求：${error.message ?: "未知错误"}"))
                    }
                }
            }
        }
    }

    fun disconnect() = disconnectInternal(notify = true)

    /** Returns the currently associated Wi-Fi SSID, or null when Android redacts it. */
    fun currentSsid(): String? {
        if (!hasPermissions(appContext)) return null
        val wifiManager = appContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager ?: return null
        val raw = runCatching { wifiManager.connectionInfo?.ssid }.getOrNull() ?: return null
        val ssid = raw.trim('"')
        return ssid.takeIf { it.isNotEmpty() && it != "<unknown ssid>" }
    }

    /**
     * Registers (or removes) a system Wi-Fi suggestion so Android can join the dashboard AP
     * automatically when the phone gets close to the vehicle. A suggestion never shows the
     * per-connection system dialog; the trade-off is that Android decides the exact join moment.
     */
    fun syncAutoConnectSuggestion(config: Config, enabled: Boolean) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return
        val wifiManager = appContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager ?: return
        if (!hasPermissions(appContext)) return
        val ssid = config.ssid.trim()
        val password = config.password
        val missingPassword = password.isNotEmpty() && password.length < 8
        if (!enabled || ssid.isEmpty() || missingPassword) {
            clearSuggestions(wifiManager)
            return
        }
        if (config.hidden && Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            clearSuggestions(wifiManager)
            return
        }
        val key = "$ssid|$password|${config.hidden}"
        if (key == activeSuggestionKey) return
        clearSuggestions(wifiManager)
        val suggestion = runCatching {
            val builder = WifiNetworkSuggestion.Builder().setSsid(ssid)
            if (password.isNotEmpty()) builder.setWpa2Passphrase(password)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                builder.setIsHiddenSsid(config.hidden)
            }
            builder.build()
        }.onFailure { error ->
            Log.w(TAG, "buildNetworkSuggestion failed", error)
        }.getOrNull() ?: return
        val status = runCatching { wifiManager.addNetworkSuggestions(listOf(suggestion)) }
            .onFailure { error -> Log.w(TAG, "addNetworkSuggestions failed", error) }
            .getOrDefault(-1)
        if (status == WifiManager.STATUS_NETWORK_SUGGESTIONS_SUCCESS) {
            activeSuggestionKey = key
        } else {
            Log.w(TAG, "addNetworkSuggestions rejected: status=$status")
        }
    }

    private fun clearSuggestions(wifiManager: WifiManager) {
        activeSuggestionKey = null
        val existing = runCatching { wifiManager.networkSuggestions }.getOrNull().orEmpty()
        if (existing.isNotEmpty()) {
            runCatching { wifiManager.removeNetworkSuggestions(existing) }
                .onFailure { error -> Log.w(TAG, "removeNetworkSuggestions failed", error) }
        }
    }

    /** Releases the requested network without calling back into a runtime that is switching models. */
    fun disconnectQuietly() {
        listener = null
        disconnectInternal(notify = false)
    }

    private fun disconnectInternal(notify: Boolean) {
        val callback = activeCallback
        val wasConnected = connected
        activeCallback = null
        activeNetwork = null
        connected = false
        generation++
        if (callback != null) {
            runCatching { connectivityManager?.unregisterNetworkCallback(callback) }
        }
        if (notify) {
            val l = listener
            mainHandler.post {
                l?.onStateChanged(State(message = "未连接车机热点"))
                if (wasConnected) l?.onLost()
            }
        }
    }

    private fun maybeComplete(network: Network, gen: Long) {
        if (connected || gen != generation) return
        val lp = runCatching { connectivityManager?.getLinkProperties(network) }.getOrNull() ?: return
        val hasIpv4 = lp.linkAddresses.any { it.address is Inet4Address && !it.address.isLoopbackAddress }
        if (!hasIpv4) return
        connected = true
        activeNetwork = network
        val l = listener
        mainHandler.post {
            if (gen != generation) return@post
            l?.onStateChanged(State(isConnected = true, message = "已连接车机热点"))
            l?.onConnected()
        }
    }

    @Suppress("DEPRECATION")
    private fun buildSpecifier(config: Config): android.net.NetworkSpecifier? {
        if (config.ssid.isEmpty()) return null
        val builder = WifiNetworkSpecifier.Builder().setSsid(config.ssid)
        if (config.password.isNotEmpty()) {
            builder.setWpa2Passphrase(config.password)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            builder.setIsHiddenSsid(config.hidden)
            when (config.band.lowercase()) {
                BAND_5G -> builder.setBand(ScanResult.WIFI_BAND_5_GHZ)
                BAND_2_4G -> builder.setBand(ScanResult.WIFI_BAND_24_GHZ)
                else -> Unit
            }
        }
        return builder.build()
    }

    companion object {
        private const val TAG = "TupoozWifiConnector"
        private const val REQUEST_TIMEOUT_MS = 60_000

        const val BAND_AUTO = "auto"
        const val BAND_5G = "5g"
        const val BAND_2_4G = "2.4g"

        const val DEFAULT_SSID = "CARLINK-575623"
        const val DEFAULT_PASSWORD = "12345678"

        fun requiredPermissions(): Array<String> {
            val permissions = mutableListOf<String>()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                permissions += Manifest.permission.NEARBY_WIFI_DEVICES
            }
            // WifiNetworkSpecifier still checks location access on many OEM builds.
            permissions += Manifest.permission.ACCESS_FINE_LOCATION
            return permissions.distinct().toTypedArray()
        }

        fun hasPermissions(context: Context): Boolean = requiredPermissions().all { permission ->
            ContextCompat.checkSelfPermission(context, permission) == PackageManager.PERMISSION_GRANTED
        }
    }
}
