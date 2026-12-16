// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.stream

import java.io.ByteArrayOutputStream
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/**
 * Pure-Kotlin, zero-dependency KCP ARQ session wire-compatible with `skywind3000/kcp` (`ikcp.c`),
 * iOS `NinebotKCP.swift`, and `xmz28/CarWithin` (`NinebotKCPVideo.swift`) for Ninebot 7-inch TFT over UDP 5012.
 *
 * Configured identically to CarWithin:
 * - `MTU = 1400` (`MSS = 1376`, `OVERHEAD = 24`)
 * - `wndsize(256, 256)`
 * - `nodelay(1, 10, 2, 1)` (fast resend=2, no congestion window throttle, 10 ms tick)
 * - Message mode (`stream = 0`): each private RTP packet is enqueued as one KCP message.
 */
class NinebotKCP(
    val conversation: Long,
    private val outputHandler: (ByteArray) -> Unit
) {
    companion object {
        const val MTU = 1400
        const val OVERHEAD = 24
        const val MSS = MTU - OVERHEAD // 1376
        const val MAX_PENDING_SEGMENTS = 256
        const val THROTTLE_SEGMENTS = 64
        const val RESPONSE_TIMEOUT_SEC = 8.0

        private const val CMD_PUSH = 81
        private const val CMD_ACK = 82
        private const val CMD_WASK = 83
        private const val CMD_WINS = 84

        private const val ASK_SEND = 1
        private const val ASK_TELL = 2

        private const val RTO_MIN_NODELAY = 30
        private const val RTO_DEFAULT = 200
        private const val RTO_MAX = 60_000
        private const val PROBE_INIT_MS = 5_000
        private const val PROBE_LIMIT_MS = 120_000
        private const val FAST_ACK_LIMIT = 5
    }

    private class Segment(var data: ByteArray = ByteArray(0)) {
        var conv: Int = 0
        var cmd: Int = 0
        var frg: Int = 0
        var wnd: Int = 0
        var ts: Int = 0
        var sn: Int = 0
        var una: Int = 0
        var resendts: Int = 0
        var rto: Int = 0
        var fastack: Int = 0
        var xmit: Int = 0
    }

    private val conv32: Int = (conversation and 0xFFFF_FFFFL).toInt()
    private val sndWnd = 256
    private val rcvWnd = 256
    private var rmtWnd = 128

    private var sndUna = 0
    private var sndNxt = 0
    private var rcvNxt = 0

    private var rxSrtt = 0
    private var rxRttval = 0
    private var rxRto = RTO_DEFAULT
    private val rxMinRto = RTO_MIN_NODELAY

    private var currentMs = 0
    private val intervalMs = 10
    private var tsFlush = 10
    private var updated = false

    private var probe = 0
    private var tsProbe = 0
    private var probeWait = 0

    private val fastResend = 2
    private val sndQueue = ArrayDeque<Segment>()
    private val sndBuf = ArrayList<Segment>()
    private val rcvBuf = ArrayList<Segment>()
    private val rcvQueue = ArrayDeque<Segment>()
    private val ackList = ArrayList<Pair<Int, Int>>()

    private var waitingSinceUptime: Double? = null
    private var acknowledgedAnySegment = false
    var lastPeerCmd: Int = 0
        private set
    var lastPeerSn: Long = 0L
        private set
    var lastPeerUna: Long = 0L
        private set
    var lastPeerWnd: Int = 0
        private set
    var peerUnaResyncCount: Int = 0
        private set
    private var pendingResync: Pair<Long, Long>? = null

    val waitSendCount: Int get() = sndBuf.size + sndQueue.size
    val canAcceptFrame: Boolean get() = waitSendCount < THROTTLE_SEGMENTS
    val hasReceivedAck: Boolean get() = acknowledgedAnySegment

    /** Consumes the latest peer-`una` forward resync event (`fromSn to toUna`) so caller can emit a fresh IDR. */
    fun consumePendingResync(): Pair<Long, Long>? {
        val current = pendingResync
        pendingResync = null
        return current
    }

    /**
     * Atomically enqueues a full frame's RTP packets if total segments stay within [MAX_PENDING_SEGMENTS].
     * Returns `false` (dropping the entire frame cleanly) when the link is backed up.
     */
    fun enqueueFrame(packets: List<ByteArray>): Boolean {
        if (packets.isEmpty()) return true
        var needed = 0
        for (pkt in packets) {
            needed += max(1, (pkt.size + MSS - 1) / MSS)
        }
        if (waitSendCount + needed > MAX_PENDING_SEGMENTS) return false
        for (pkt in packets) {
            send(pkt)
        }
        return true
    }

    /** Enqueues a single message in KCP message mode (`stream = 0`, `frg` counts down to `0`). */
    fun send(message: ByteArray): Int {
        val count = if (message.isEmpty()) 1 else ((message.size + MSS - 1) / MSS)
        if (count > rcvWnd || count > 255) return -2
        var offset = 0
        for (i in 0 until count) {
            val chunkLen = min(MSS, message.size - offset)
            val chunk = if (chunkLen > 0) message.copyOfRange(offset, offset + chunkLen) else ByteArray(0)
            val seg = Segment(chunk).apply { frg = count - i - 1 }
            sndQueue.addLast(seg)
            offset += chunkLen
        }
        return message.size
    }

    /** Receives the next reassembled message (primarily used for peer/loopback verification). */
    fun receive(): ByteArray? {
        if (rcvQueue.isEmpty()) return null
        var msgLen = 0
        var complete = false
        var count = 0
        for (seg in rcvQueue) {
            msgLen += seg.data.size
            count += 1
            if (seg.frg == 0) {
                complete = true
                break
            }
        }
        if (!complete) return null
        val out = ByteArrayOutputStream(msgLen)
        repeat(count) {
            val seg = rcvQueue.removeFirst()
            out.write(seg.data)
        }
        moveReadyReceiveBuffer()
        return out.toByteArray()
    }

    /** Feeds one raw UDP datagram from port 5012 into KCP. Returns `true` if any segment was ACKed. */
    fun input(datagram: ByteArray, uptimeSec: Double): Boolean {
        if (datagram.size < OVERHEAD) return false
        val beforeWait = waitSendCount
        var offset = 0
        var sawAck = false
        var didResync = false
        var maxAck = 0
        var latestTs = 0

        while (offset + OVERHEAD <= datagram.size) {
            val conv = readLE32(datagram, offset)
            if (conv != conv32) return false
            val cmd = datagram[offset + 4].toInt() and 0xFF
            val frg = datagram[offset + 5].toInt() and 0xFF
            val wnd = readLE16(datagram, offset + 6)
            val ts = readLE32(datagram, offset + 8)
            val sn = readLE32(datagram, offset + 12)
            val una = readLE32(datagram, offset + 16)
            val len = readLE32(datagram, offset + 20)
            offset += OVERHEAD
            if (len < 0 || offset + len > datagram.size) break
            if (cmd != CMD_PUSH && cmd != CMD_ACK && cmd != CMD_WASK && cmd != CMD_WINS) return false

            lastPeerCmd = cmd
            lastPeerSn = sn.toLong() and 0xFFFF_FFFFL
            lastPeerUna = una.toLong() and 0xFFFF_FFFFL
            lastPeerWnd = wnd
            rmtWnd = wnd

            // If the dashboard reused the same `conv` (e.g. conv=0) with an already-advanced `rcv_nxt`,
            // ikcp_input still returns CMD_ACK(una = rcv_nxt) while silently dropping payloads with sn < rcv_nxt.
            if (timeDiff(una, sndNxt) > 0) {
                val oldSndNxt = sndNxt.toLong() and 0xFFFF_FFFFL
                sndBuf.clear()
                sndQueue.clear()
                sndUna = una
                sndNxt = una
                pendingResync = oldSndNxt to (una.toLong() and 0xFFFF_FFFFL)
                peerUnaResyncCount += 1
                didResync = true
            } else {
                parseUna(una)
                shrinkBuf()
            }

            when (cmd) {
                CMD_ACK -> {
                    val rtt = timeDiff(currentMs, ts)
                    if (rtt >= 0) updateRto(rtt)
                    if (!didResync) {
                        parseAck(sn)
                        shrinkBuf()
                    }
                    if (!sawAck) {
                        sawAck = true
                        maxAck = sn
                        latestTs = ts
                    } else if (timeDiff(sn, maxAck) > 0) {
                        maxAck = sn
                        latestTs = ts
                    }
                }

                CMD_PUSH -> {
                    if (timeDiff(sn, rcvNxt + rcvWnd) < 0) {
                        ackList.add(sn to ts)
                        if (timeDiff(sn, rcvNxt) >= 0) {
                            val payload = if (len > 0) datagram.copyOfRange(offset, offset + len) else ByteArray(0)
                            val seg = Segment(payload).apply {
                                this.conv = conv
                                this.cmd = cmd
                                this.frg = frg
                                this.wnd = wnd
                                this.ts = ts
                                this.sn = sn
                                this.una = una
                            }
                            parseData(seg)
                        }
                    }
                }

                CMD_WASK -> probe = probe or ASK_TELL
                CMD_WINS -> Unit
            }
            offset += len
        }

        if (sawAck && !didResync) {
            parseFastAck(maxAck, latestTs)
        }

        val acked = waitSendCount < beforeWait || sawAck || didResync
        if (acked) {
            acknowledgedAnySegment = true
            waitingSinceUptime = if (waitSendCount > 0) uptimeSec else null
        }
        return acked
    }

    /**
     * Drives KCP timers, retransmits, and outgoing flushing.
     * Returns `true` if 8s passed with unacknowledged segments still pending.
     */
    fun update(uptimeSec: Double): Boolean {
        val nowMs = (uptimeSec * 1_000.0).toLong().toInt()
        currentMs = nowMs
        if (!updated) {
            updated = true
            tsFlush = currentMs
        }
        var slap = timeDiff(currentMs, tsFlush)
        if (slap >= 10_000 || slap < -10_000) {
            tsFlush = currentMs
            slap = 0
        }
        if (slap >= 0) {
            tsFlush += intervalMs
            if (timeDiff(currentMs, tsFlush) >= 0) {
                tsFlush = currentMs + intervalMs
            }
            flush()
        }

        if (waitSendCount == 0) {
            waitingSinceUptime = null
            return false
        }
        if (waitingSinceUptime == null) {
            waitingSinceUptime = uptimeSec
        }
        val since = waitingSinceUptime
        return since != null && (uptimeSec - since) >= RESPONSE_TIMEOUT_SEC
    }

    fun flush(uptimeSec: Double) {
        currentMs = (uptimeSec * 1_000.0).toLong().toInt()
        if (!updated) {
            updated = true
            tsFlush = currentMs + intervalMs
        }
        flush()
    }

    fun flush() {
        if (!updated) return
        val buffer = ByteArrayOutputStream(MTU)

        fun emitIfFull(nextSize: Int) {
            if (buffer.size() > 0 && buffer.size() + nextSize > MTU) {
                outputHandler(buffer.toByteArray())
                buffer.reset()
            }
        }

        val wnd = wndUnused()

        // 1. Flush pending ACKs
        if (ackList.isNotEmpty()) {
            for ((ackSn, ackTs) in ackList) {
                emitIfFull(OVERHEAD)
                writeHeader(buffer, CMD_ACK, 0, wnd, ackTs, ackSn, rcvNxt, 0)
            }
            ackList.clear()
        }

        // 2. Zero-window probe
        if (rmtWnd == 0) {
            if (probeWait == 0) {
                probeWait = PROBE_INIT_MS
                tsProbe = currentMs + probeWait
            } else if (timeDiff(currentMs, tsProbe) >= 0) {
                if (probeWait < PROBE_INIT_MS) probeWait = PROBE_INIT_MS
                probeWait = min(PROBE_LIMIT_MS, probeWait + probeWait / 2)
                tsProbe = currentMs + probeWait
                probe = probe or ASK_SEND
            }
        } else {
            tsProbe = 0
            probeWait = 0
        }

        // 3. Flush window probes
        if ((probe and ASK_SEND) != 0) {
            emitIfFull(OVERHEAD)
            writeHeader(buffer, CMD_WASK, 0, wnd, 0, 0, rcvNxt, 0)
        }
        if ((probe and ASK_TELL) != 0) {
            emitIfFull(OVERHEAD)
            writeHeader(buffer, CMD_WINS, 0, wnd, 0, 0, rcvNxt, 0)
        }
        probe = 0

        // 4. Move segments from sndQueue into sndBuf (nocwnd = 1)
        val cwnd = min(sndWnd, rmtWnd)
        while (sndQueue.isNotEmpty() && timeDiff(sndNxt, sndUna + cwnd) < 0) {
            val seg = sndQueue.removeFirst()
            seg.conv = conv32
            seg.cmd = CMD_PUSH
            seg.wnd = wnd
            seg.ts = currentMs
            seg.sn = sndNxt
            sndNxt += 1
            seg.una = rcvNxt
            seg.resendts = currentMs
            seg.rto = rxRto
            seg.fastack = 0
            seg.xmit = 0
            sndBuf.add(seg)
        }

        // 5. Transmit new, timed-out, or fast-retransmit segments
        for (seg in sndBuf) {
            var needSend = false
            if (seg.xmit == 0) {
                needSend = true
                seg.xmit = 1
                seg.rto = rxRto
                seg.resendts = currentMs + seg.rto
            } else if (timeDiff(currentMs, seg.resendts) >= 0) {
                needSend = true
                seg.xmit += 1
                seg.rto = min(RTO_MAX, seg.rto + max(seg.rto / 2, rxMinRto))
                seg.resendts = currentMs + seg.rto
            } else if (seg.fastack >= fastResend && seg.xmit <= FAST_ACK_LIMIT) {
                needSend = true
                seg.xmit += 1
                seg.fastack = 0
                seg.resendts = currentMs + seg.rto
            }

            if (needSend) {
                seg.ts = currentMs
                seg.wnd = wnd
                seg.una = rcvNxt
                emitIfFull(OVERHEAD + seg.data.size)
                writeHeader(buffer, seg.cmd, seg.frg, seg.wnd, seg.ts, seg.sn, seg.una, seg.data.size)
                if (seg.data.isNotEmpty()) {
                    buffer.write(seg.data)
                }
            }
        }

        if (buffer.size() > 0) {
            outputHandler(buffer.toByteArray())
        }
    }

    private fun wndUnused(): Int = (rcvWnd - rcvQueue.size).coerceIn(0, 0xFFFF)

    private fun timeDiff(later: Int, earlier: Int): Int = later - earlier

    private fun updateRto(rtt: Int) {
        if (rxSrtt == 0) {
            rxSrtt = rtt
            rxRttval = rtt / 2
        } else {
            val delta = abs(rtt - rxSrtt)
            rxRttval = (3 * rxRttval + delta) / 4
            rxSrtt = (7 * rxSrtt + rtt) / 8
            if (rxSrtt < 1) rxSrtt = 1
        }
        val rto = rxSrtt + max(intervalMs, 4 * rxRttval)
        rxRto = rto.coerceIn(rxMinRto, RTO_MAX)
    }

    private fun shrinkBuf() {
        sndUna = sndBuf.firstOrNull()?.sn ?: sndNxt
    }

    private fun parseUna(una: Int) {
        sndBuf.removeAll { timeDiff(it.sn, una) < 0 }
    }

    private fun parseAck(sn: Int) {
        if (timeDiff(sn, sndUna) < 0 || timeDiff(sn, sndNxt) >= 0) return
        val idx = sndBuf.indexOfFirst { it.sn == sn }
        if (idx >= 0) sndBuf.removeAt(idx)
    }

    private fun parseFastAck(maxAck: Int, ts: Int) {
        if (timeDiff(maxAck, sndUna) < 0 || timeDiff(maxAck, sndNxt) >= 0) return
        for (seg in sndBuf) {
            if (timeDiff(maxAck, seg.sn) < 0) {
                break
            } else if (maxAck != seg.sn) {
                if (timeDiff(ts, seg.ts) >= 0) {
                    seg.fastack += 1
                }
            }
        }
    }

    private fun parseData(newSeg: Segment) {
        val sn = newSeg.sn
        if (timeDiff(sn, rcvNxt + rcvWnd) >= 0 || timeDiff(sn, rcvNxt) < 0) return
        var insertIdx = rcvBuf.size
        for (i in rcvBuf.size - 1 downTo 0) {
            if (rcvBuf[i].sn == sn) return
            if (timeDiff(sn, rcvBuf[i].sn) > 0) {
                insertIdx = i + 1
                break
            }
            insertIdx = i
        }
        rcvBuf.add(insertIdx, newSeg)
        moveReadyReceiveBuffer()
    }

    private fun moveReadyReceiveBuffer() {
        while (rcvBuf.isNotEmpty() && rcvBuf[0].sn == rcvNxt && rcvQueue.size < rcvWnd) {
            rcvQueue.addLast(rcvBuf.removeAt(0))
            rcvNxt += 1
        }
    }

    private fun writeHeader(
        out: ByteArrayOutputStream,
        cmd: Int,
        frg: Int,
        wnd: Int,
        ts: Int,
        sn: Int,
        una: Int,
        len: Int
    ) {
        val hdr = ByteArray(OVERHEAD)
        writeLE32(hdr, 0, conv32)
        hdr[4] = (cmd and 0xFF).toByte()
        hdr[5] = (frg and 0xFF).toByte()
        writeLE16(hdr, 6, wnd)
        writeLE32(hdr, 8, ts)
        writeLE32(hdr, 12, sn)
        writeLE32(hdr, 16, una)
        writeLE32(hdr, 20, len)
        out.write(hdr)
    }

    private fun writeLE16(buf: ByteArray, offset: Int, v: Int) {
        buf[offset] = (v and 0xFF).toByte()
        buf[offset + 1] = ((v ushr 8) and 0xFF).toByte()
    }

    private fun writeLE32(buf: ByteArray, offset: Int, v: Int) {
        buf[offset] = (v and 0xFF).toByte()
        buf[offset + 1] = ((v ushr 8) and 0xFF).toByte()
        buf[offset + 2] = ((v ushr 16) and 0xFF).toByte()
        buf[offset + 3] = ((v ushr 24) and 0xFF).toByte()
    }

    private fun readLE16(buf: ByteArray, offset: Int): Int =
        (buf[offset].toInt() and 0xFF) or ((buf[offset + 1].toInt() and 0xFF) shl 8)

    private fun readLE32(buf: ByteArray, offset: Int): Int =
        (buf[offset].toInt() and 0xFF) or
            ((buf[offset + 1].toInt() and 0xFF) shl 8) or
            ((buf[offset + 2].toInt() and 0xFF) shl 16) or
            ((buf[offset + 3].toInt() and 0xFF) shl 24)
}
