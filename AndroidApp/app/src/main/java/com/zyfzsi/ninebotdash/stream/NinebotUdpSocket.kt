// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.stream

import android.net.Network
import android.os.SystemClock
import java.io.IOException
import java.net.BindException
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.PortUnreachableException
import java.net.SocketException
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Low-latency UDP socket tailored for Ninebot 5-inch TFT streaming (ports 5012 & 5013).
 *
 * Matches iOS `NinebotUDPSocket.swift`:
 * - Exclusive local port bind (`reuseAddress = false`) to detect official Ninebot App port conflict
 * - Automatic ephemeral fallback (`port = 0`) if occupied, exposing [fellBackToEphemeralPort]
 * - `64 KB` SO_SNDBUF + DSCP AF41 (`trafficClass = 0x88`) for responsive Wi-Fi QoS
 * - Optional Android `Network.bindSocket` pinning so offline Ninebot Wi-Fi AP isn't hijacked by 4G/5G
 * - Event-driven background receiver thread stamping monotonic seconds via `elapsedRealtimeNanos`
 */
class NinebotUdpSocket(
    localIp: String?,
    localPort: Int,
    remoteIp: String,
    remotePort: Int,
    wifiNetwork: Network? = null,
    allowEphemeralFallback: Boolean = true,
    sendBufferBytes: Int = 65_536
) {
    private val socket: DatagramSocket
    private val remoteAddress: InetAddress = InetAddress.getByName(remoteIp)
    private val remotePortNum: Int = remotePort
    private val closed = AtomicBoolean(false)
    @Volatile
    private var receiverThread: Thread? = null

    val boundPort: Int
    val fellBackToEphemeralPort: Boolean

    init {
        val bindAddr = if (!localIp.isNullOrBlank()) InetAddress.getByName(localIp) else null
        fun configureSocket(s: DatagramSocket) {
            // Exclusive bind to detect official Ninebot App holding 5012/5013 in background
            s.reuseAddress = false
            runCatching { s.sendBufferSize = sendBufferBytes.coerceAtLeast(32_768) }
            runCatching { s.receiveBufferSize = sendBufferBytes.coerceAtLeast(65_536) }
            runCatching { s.trafficClass = 0x88 } // DSCP AF41
            if (wifiNetwork != null && !remoteIp.startsWith("127.")) {
                runCatching { wifiNetwork.bindSocket(s) }
            }
        }

        fun bindSocket(s: DatagramSocket, port: Int) {
            if (bindAddr != null) {
                s.bind(InetSocketAddress(bindAddr, port))
            } else {
                s.bind(InetSocketAddress(port))
            }
        }

        fun isAddressUnavailable(e: BindException): Boolean {
            val msg = (e.message ?: "").lowercase()
            return msg.contains("cannot assign") || msg.contains("eaddrnotavail")
        }

        var activeSock = DatagramSocket(null)
        var usedEphemeral = false
        try {
            var bound = false
            var lastBindError: BindException? = null
            // Mirrors iOS NinebotUDPSocket.swift: retry once after 50ms on EADDRINUSE so our own
            // freshly closed socket's fd teardown never falsely triggers a port-conflict fallback.
            val maxAttempts = if (localPort != 0) 2 else 1
            for (attempt in 0 until maxAttempts) {
                configureSocket(activeSock)
                try {
                    bindSocket(activeSock, localPort)
                    bound = true
                    break
                } catch (e: BindException) {
                    lastBindError = e
                    val canRetry = attempt + 1 < maxAttempts && !isAddressUnavailable(e)
                    if (canRetry) {
                        runCatching { activeSock.close() }
                        try {
                            Thread.sleep(50L)
                        } catch (_: InterruptedException) {
                            Thread.currentThread().interrupt()
                            break
                        }
                        activeSock = DatagramSocket(null)
                    } else {
                        break
                    }
                }
            }

            if (!bound) {
                val bindErr = lastBindError ?: BindException("Bind failed")
                if (!allowEphemeralFallback || localPort == 0 || isAddressUnavailable(bindErr)) {
                    throw bindErr
                }
                // Android's libcore closes a DatagramSocket when bind() throws BindException,
                // so we must allocate a fresh socket before falling back to an ephemeral port.
                runCatching { activeSock.close() }
                activeSock = DatagramSocket(null)
                configureSocket(activeSock)
                usedEphemeral = true
                bindSocket(activeSock, 0)
            }
            socket = activeSock
            boundPort = activeSock.localPort
            fellBackToEphemeralPort = usedEphemeral
        } catch (t: Throwable) {
            runCatching { activeSock.close() }
            throw t
        }
    }

    @Throws(IOException::class)
    fun send(payload: ByteArray) {
        if (closed.get()) throw SocketException("Socket closed")
        val packet = DatagramPacket(payload, payload.size, remoteAddress, remotePortNum)
        socket.send(packet)
    }

    fun startReading(threadName: String, onPacket: (ByteArray, Double) -> Unit) {
        val t = Thread({
            val buf = ByteArray(2048)
            val pkt = DatagramPacket(buf, buf.size)
            while (!closed.get() && !socket.isClosed) {
                try {
                    pkt.length = buf.size
                    socket.receive(pkt)
                    val nowSec = SystemClock.elapsedRealtimeNanos() / 1_000_000_000.0
                    val copy = buf.copyOf(pkt.length)
                    onPacket(copy, nowSec)
                } catch (_: PortUnreachableException) {
                    // ICMP port unreachable while dashboard hasn't opened cast receiver yet — ignore
                } catch (_: SocketException) {
                    if (closed.get() || socket.isClosed) break
                } catch (_: IOException) {
                    if (closed.get() || socket.isClosed) break
                }
            }
        }, threadName).apply {
            isDaemon = true
            start()
        }
        receiverThread = t
    }

    fun close() {
        if (closed.compareAndSet(false, true)) {
            val rx = receiverThread
            receiverThread = null
            runCatching { socket.close() }
            rx?.interrupt()
            if (rx != null && rx !== Thread.currentThread()) {
                runCatching { rx.join(60L) }
            }
        }
    }

    companion object {
        fun isTransientError(e: Throwable): Boolean {
            if (e is PortUnreachableException) return true
            val msg = (e.message ?: "").lowercase()
            return msg.contains("unreachable") ||
                msg.contains("enobufs") ||
                msg.contains("eagain") ||
                msg.contains("try again") ||
                msg.contains("no buffer space") ||
                msg.contains("host is down") ||
                msg.contains("eperm") ||
                isLinkBrokenError(e)
        }

        /**
         * Returns true when the underlying Wi-Fi / P2P route or interface broke
         * (e.g. P2P re-negotiation, Wi-Fi switch, or stale bound Network) so the streamer
         * should rebuild its UDP sockets on the refreshed interface.
         */
        fun isLinkBrokenError(e: Throwable): Boolean {
            val msg = (e.message ?: "").lowercase()
            return msg.contains("enetdown") ||
                msg.contains("enetunreach") ||
                msg.contains("ehostunreach") ||
                msg.contains("ehostdown") ||
                msg.contains("eaddrnotavail") ||
                msg.contains("network is unreachable") ||
                msg.contains("no route to host") ||
                msg.contains("network is down") ||
                msg.contains("cannot assign requested address") ||
                msg.contains("epipe") ||
                msg.contains("socket closed") ||
                msg.contains("bad file descriptor")
        }
    }
}
