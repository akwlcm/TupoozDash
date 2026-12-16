// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.stream

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import java.net.Inet4Address
import java.net.NetworkInterface

/**
 * Android network interface & Wi-Fi Network discovery utilities.
 *
 * Critical for dual-link Ninebot streaming:
 * - Wi-Fi Direct (P2P): dashboard is Group Owner (typically 192.168.49.1) on `p2p*` interface.
 * - Manual Wi-Fi AP: dashboard AP (typically 192.168.1.1) has NO internet, so Android 10+
 *   would route unbound UDP sockets over 4G/5G unless bound via `ConnectivityManager` Wi-Fi `Network`.
 */
object AndroidNetworkAddress {

    data class InterfaceIPv4(val name: String, val ip: String)

    data class NetworkCandidate(
        val interfaceName: String?,
        val ipv4Addresses: List<String>,
        val isWifiTransport: Boolean
    )

    fun allInterfaceIPv4(): List<InterfaceIPv4> {
        val result = mutableListOf<InterfaceIPv4>()
        runCatching {
            val ifaces = NetworkInterface.getNetworkInterfaces() ?: return@runCatching
            while (ifaces.hasMoreElements()) {
                val iface = ifaces.nextElement()
                if (!iface.isUp || iface.isLoopback) continue
                val addrs = iface.inetAddresses
                while (addrs.hasMoreElements()) {
                    val addr = addrs.nextElement()
                    if (addr is Inet4Address && !addr.isLoopbackAddress) {
                        val ip = addr.hostAddress ?: continue
                        result.add(InterfaceIPv4(iface.name, ip))
                    }
                }
            }
        }
        return result
    }

    fun allIPv4Summary(): List<String> = allInterfaceIPv4().map { "${it.name}=${it.ip}" }

    fun p2pIPv4(): String? = allInterfaceIPv4()
        .firstOrNull { it.name.startsWith("p2p", ignoreCase = true) }?.ip

    fun wifiIPv4(): String? = allInterfaceIPv4()
        .firstOrNull { it.name.startsWith("wlan", ignoreCase = true) }?.ip

    fun preferredIPv4(): String {
        val all = allInterfaceIPv4()
        return all.firstOrNull { it.name.startsWith("wlan", ignoreCase = true) }?.ip
            ?: all.firstOrNull { it.name.startsWith("p2p", ignoreCase = true) }?.ip
            ?: all.firstOrNull { it.name.startsWith("eth", ignoreCase = true) }?.ip
            ?: all.firstOrNull()?.ip
            ?: "127.0.0.1"
    }

    /**
     * Checks whether two IPv4 addresses belong to the same `/24` subnet.
     */
    fun isSameSubnet24(ipA: String?, ipB: String?): Boolean {
        val a = ipv4Prefix24(ipA) ?: return false
        val b = ipv4Prefix24(ipB) ?: return false
        return a == b
    }

    private fun ipv4Prefix24(ip: String?): String? {
        val parts = ip?.trim()?.split(".") ?: return null
        if (parts.size != 4) return null
        for (p in parts) {
            val v = p.toIntOrNull() ?: return null
            if (v !in 0..255) return null
        }
        return "${parts[0]}.${parts[1]}.${parts[2]}"
    }

    /**
     * Pure local-interface selection logic (JVM unit-testable) when talking to [targetIp]:
     * 1. Loopback target (`127.x.x.x`) -> `127.0.0.1`
     * 2. Exact interface name match if [preferredInterfaceName] is known (e.g. `group.interface` = `p2p-wlan0-0`)
     * 3. Exact /24 subnet match (e.g., `p2p-wlan0-0` on `192.168.49.x` for GO `192.168.49.1`,
     *    or `wlan0` on `192.168.1.x` for AP `192.168.1.1`)
     * 4. `p2p*` ONLY if [preferP2p] (never falling back to an unrelated off-subnet `wlan*`),
     *    otherwise `wlan*` for manual Wi-Fi AP / custom-routed IP mode.
     */
    fun selectLocalIPv4(
        interfaces: List<InterfaceIPv4>,
        targetIp: String,
        preferP2p: Boolean,
        preferredInterfaceName: String? = null
    ): String? {
        if (targetIp.startsWith("127.")) return "127.0.0.1"
        if (!preferredInterfaceName.isNullOrBlank()) {
            interfaces.firstOrNull { it.name.equals(preferredInterfaceName, ignoreCase = true) }?.ip?.let { return it }
        }
        val prefix24 = ipv4Prefix24(targetIp)
        if (prefix24 != null) {
            val sameSubnet = interfaces.filter { it.ip.startsWith("$prefix24.") }
            if (sameSubnet.isNotEmpty()) {
                val preferred = if (preferP2p) {
                    sameSubnet.firstOrNull { it.name.startsWith("p2p", ignoreCase = true) }
                } else {
                    sameSubnet.firstOrNull { it.name.startsWith("wlan", ignoreCase = true) }
                }
                return (preferred ?: sameSubnet.first()).ip
            }
        }
        return if (preferP2p) {
            interfaces.firstOrNull { it.name.startsWith("p2p", ignoreCase = true) }?.ip
        } else {
            interfaces.firstOrNull { it.name.startsWith("wlan", ignoreCase = true) }?.ip
        }
    }

    /**
     * Resolves the best local interface IPv4 to bind when talking to [targetIp].
     */
    fun resolveLocalIPv4(
        targetIp: String,
        preferP2p: Boolean,
        preferredInterfaceName: String? = null
    ): String? = selectLocalIPv4(
        interfaces = allInterfaceIPv4(),
        targetIp = targetIp,
        preferP2p = preferP2p,
        preferredInterfaceName = preferredInterfaceName
    )

    /**
     * Checks whether a local IPv4 on [preferredInterfaceName] or in [targetIp]'s `/24` subnet is ready.
     */
    fun hasReadyLocalIPv4ForTarget(targetIp: String, preferredInterfaceName: String? = null): Boolean {
        if (targetIp.startsWith("127.")) return true
        val all = allInterfaceIPv4()
        if (!preferredInterfaceName.isNullOrBlank() &&
            all.any { it.name.equals(preferredInterfaceName, ignoreCase = true) }
        ) {
            return true
        }
        val prefix24 = targetIp.split(".").takeIf { it.size == 4 }?.take(3)?.joinToString(".") ?: return false
        return all.any { it.ip.startsWith("$prefix24.") }
    }

    /**
     * Detects when an ordinary `wlan*` interface and a `p2p*` dashboard link share the exact same `/24`
     * subnet as [targetIp] (e.g. home router `192.168.1.x` overlapping Ninebot `192.168.1.1`), which can
     * confuse kernel routing or send manual-mode packets to the home router instead of the dashboard.
     */
    fun detectSameSubnetConflict(
        interfaces: List<InterfaceIPv4>,
        targetIp: String,
        preferP2p: Boolean
    ): String? {
        val prefix24 = ipv4Prefix24(targetIp) ?: return null
        val sameSubnet = interfaces.filter { it.ip.startsWith("$prefix24.") }
        val p2pIface = sameSubnet.firstOrNull { it.name.startsWith("p2p", ignoreCase = true) } ?: return null
        val wlanIface = sameSubnet.firstOrNull { it.name.startsWith("wlan", ignoreCase = true) } ?: return null
        return if (preferP2p) {
            "检测到普通 Wi-Fi (${wlanIface.name}=${wlanIface.ip}) 与仪表直连 (${p2pIface.name}=${p2pIface.ip}) 处于同一 $prefix24.x 网段，可能引起系统路由冲突；若无画面请先在系统设置中断开普通 Wi-Fi（保持 Wi-Fi 开关开启）"
        } else {
            "检测到已通过 Wi-Fi Direct 直连仪表 (${p2pIface.name}=${p2pIface.ip})，但当前处于「仪表 Wi-Fi 热点」模式且普通 Wi-Fi (${wlanIface.name}=${wlanIface.ip}) 同在 $prefix24.x 网段，数据包可能发往路由器；建议切回「仪表直连」模式并断开同网段普通 Wi-Fi"
        }
    }

    /**
     * Pure JVM-testable selection of the Android `ConnectivityManager` [Network] candidate for [targetIp].
     *
     * Critical invariant: when [preferP2p] is `true`, NEVER pin a P2P-bound socket to an ordinary `wlan*`
     * network even if both share the same `/24` subnet (e.g. home router `192.168.1.x` + Ninebot P2P `192.168.1.1`).
     * ROMs such as Xiaomi/HyperOS hide `p2p0` from `ConnectivityManager`; falling back to `wlan0` there would
     * fwmark-pin a `p2p0`-bound socket onto `wlan0` and blackhole every UDP packet.
     */
    fun selectNetworkCandidateIndex(
        candidates: List<NetworkCandidate>,
        preferredInterfaceName: String?,
        targetIp: String,
        preferP2p: Boolean = false,
        resolvedLocalIp: String? = null
    ): Int? {
        if (targetIp.startsWith("127.")) return null
        val localIp = resolvedLocalIp?.trim()?.takeIf { it.isNotEmpty() }

        // 0. Exact local IPv4 ownership match: if a ConnectivityManager Network owns the exact local IP
        //    we are binding the socket to, it is guaranteed to be the matching interface (works for P2P,
        //    offline Wi-Fi AP, and P2P-mode fallback onto a dashboard wlan0 hotspot alike).
        if (localIp != null) {
            val ownerIndices = candidates.indices.filter { localIp in candidates[it].ipv4Addresses }
            if (ownerIndices.isNotEmpty()) {
                if (!preferredInterfaceName.isNullOrBlank()) {
                    ownerIndices.firstOrNull {
                        candidates[it].interfaceName.equals(preferredInterfaceName, ignoreCase = true)
                    }?.let { return it }
                }
                return ownerIndices.first()
            }
        }

        // Helper: never pin a socket bound to `localIp` onto a Network whose known IPv4s do NOT include `localIp`.
        fun isCompatibleWithLocalIp(idx: Int): Boolean {
            if (localIp == null) return true
            val addrs = candidates[idx].ipv4Addresses
            return addrs.isEmpty() || localIp in addrs
        }

        // 1. Exact LinkProperties.interfaceName match (critical for p2p0 / p2p-wlan0-0 on Android 10-16)
        if (!preferredInterfaceName.isNullOrBlank()) {
            val idx = candidates.indexOfFirst {
                it.interfaceName.equals(preferredInterfaceName, ignoreCase = true)
            }
            if (idx >= 0 && isCompatibleWithLocalIp(idx)) return idx
        }

        // 2. Exact /24 subnet match on LinkProperties.linkAddresses
        val prefix24 = ipv4Prefix24(targetIp)
        if (prefix24 != null) {
            val sameSubnet = candidates.indices.filter { i ->
                isCompatibleWithLocalIp(i) && candidates[i].ipv4Addresses.any { it.startsWith("$prefix24.") }
            }
            if (sameSubnet.isNotEmpty()) {
                if (preferP2p) {
                    val p2pMatch = sameSubnet.firstOrNull {
                        candidates[it].interfaceName?.startsWith("p2p", ignoreCase = true) == true
                    }
                    if (p2pMatch != null) return p2pMatch
                    val expectingP2pName = preferredInterfaceName?.startsWith("p2p", ignoreCase = true) == true
                    if (!expectingP2pName) {
                        val nonWlanMatch = sameSubnet.firstOrNull {
                            candidates[it].interfaceName?.startsWith("wlan", ignoreCase = true) != true
                        }
                        if (nonWlanMatch != null) return nonWlanMatch
                    }
                } else {
                    val nonP2pMatch = sameSubnet.firstOrNull {
                        candidates[it].interfaceName?.startsWith("p2p", ignoreCase = true) != true
                    }
                    return nonP2pMatch ?: sameSubnet.first()
                }
            }
        }

        // 3. Transport fallback: never pin a P2P socket to regular wlan0 if ROM hides P2P from ConnectivityManager
        return if (preferP2p) {
            candidates.indices.firstOrNull { idx ->
                isCompatibleWithLocalIp(idx) &&
                    candidates[idx].interfaceName?.startsWith("p2p", ignoreCase = true) == true
            }
        } else {
            val wifiIndices = candidates.indices.filter { idx ->
                isCompatibleWithLocalIp(idx) && candidates[idx].isWifiTransport
            }
            wifiIndices.firstOrNull {
                candidates[it].interfaceName?.startsWith("p2p", ignoreCase = true) != true
            } ?: wifiIndices.firstOrNull()
        }
    }

    /**
     * Finds the exact Android [Network] for both Wi-Fi Direct (`p2p*`) and offline Wi-Fi AP (`wlan*`),
     * preventing Android 10-16 from silently blackholing UDP packets onto cellular 4G/5G or the wrong interface.
     */
    @Suppress("DEPRECATION")
    fun findNetworkForTarget(
        context: Context,
        preferredInterfaceName: String?,
        targetIp: String,
        preferP2p: Boolean = false,
        resolvedLocalIp: String? = null
    ): Network? {
        if (targetIp.startsWith("127.")) return null
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return null
        return runCatching {
            val networks = cm.allNetworks
            val candidates = networks.map { net ->
                val lp = cm.getLinkProperties(net)
                val caps = cm.getNetworkCapabilities(net)
                val ipv4s = lp?.linkAddresses
                    ?.mapNotNull { (it.address as? Inet4Address)?.hostAddress }
                    ?: emptyList()
                NetworkCandidate(
                    interfaceName = lp?.interfaceName,
                    ipv4Addresses = ipv4s,
                    isWifiTransport = caps?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
                )
            }
            val selected = selectNetworkCandidateIndex(
                candidates = candidates,
                preferredInterfaceName = preferredInterfaceName,
                targetIp = targetIp,
                preferP2p = preferP2p,
                resolvedLocalIp = resolvedLocalIp
            )
            if (selected != null) networks[selected] else null
        }.getOrNull()
    }

    /**
     * Finds an active Android Wi-Fi [Network] WITHOUT requiring `NET_CAPABILITY_VALIDATED`,
     * so sockets can be pinned to Ninebot's offline dashboard AP even when mobile data is active.
     */
    @Suppress("DEPRECATION")
    fun findWifiNetwork(context: Context): Network? {
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return null
        return runCatching {
            val wifiNets = cm.allNetworks.filter { net ->
                val caps = cm.getNetworkCapabilities(net) ?: return@filter false
                caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
            }
            wifiNets.firstOrNull { net ->
                cm.getLinkProperties(net)?.interfaceName?.startsWith("p2p", ignoreCase = true) != true
            } ?: wifiNets.firstOrNull()
        }.getOrNull()
    }
}
