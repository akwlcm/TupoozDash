// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.stream

import java.io.ByteArrayOutputStream
import java.util.Locale
import kotlin.math.min
import kotlin.random.Random

/** Live streaming metrics mirrored to Compose UI & HTTP preview API. */
data class NinebotStreamStats(
    val isRunning: Boolean = false,
    val isConnected: Boolean = false,
    val statusText: String = "未启动",
    val dashboardModel: NinebotDashboardModel = NinebotDashboardModel.FIVE_INCH,
    val suggestedDashboardModel: NinebotDashboardModel? = null,
    val framesSent: Long = 0L,
    val packetsSent: Long = 0L,
    val bytesSent: Long = 0L,
    val droppedStaleFrames: Long = 0L,
    val skippedCongestionFrames: Long = 0L,
    val dashboardLossReports: Long = 0L,
    val congestionLevel: Int = 0,
    val activeBitrateKbps: Int = 0,
    val portConflictDetected: Boolean = false,
    val portConflictMessage: String? = null,
    val unsupportedDashboardDetected: Boolean = false,
    val unsupportedDashboardMessage: String? = null,
    val socketRecoveryCount: Int = 0,
    val lastControlReport: String? = null,
    val currentFps: Double = 0.0,
    val currentKbps: Double = 0.0,
    val currentRttMs: Double = 0.0,
    val targetIP: String = "192.168.1.1",
    val localIP: String = ""
)

/**
 * Packet framing & control helpers for Ninebot 5-inch TFT dashboard projection
 * (UDP 5012 video / UDP 5013 heartbeat & RTCP feedback).
 * Byte-for-byte identical to iOS `NinebotProtocol.swift` and `xmz28/CarWithin`.
 */
class NinebotPacketizer {
    private val lock = Any()
    private var sequenceNumber: Int = 0

    private fun nextSequence(): Int = synchronized(lock) {
        val value = sequenceNumber and 0xFFFF
        sequenceNumber = (sequenceNumber + 1) and 0xFFFF
        value
    }

    /** Splits an Annex-B H.264 access unit into Ninebot UDP 5012 datagrams. */
    fun makeVideoPackets(
        annexB: ByteArray,
        timestampMs: Long,
        isKeyframe: Boolean,
        repeatKeyframe: Boolean = false,
        maxPayloadSize: Int = MAX_PAYLOAD_SIZE
    ): List<ByteArray> {
        if (annexB.isEmpty()) return emptyList()
        val effectiveMaxPayload = maxPayloadSize.coerceIn(128, MAX_PAYLOAD_SIZE)
        val passes = if (isKeyframe && repeatKeyframe) 2 else 1
        val estCount = ((annexB.size + effectiveMaxPayload - 1) / effectiveMaxPayload) * passes
        val packets = ArrayList<ByteArray>(estCount)
        val ts32 = (timestampMs and 0xFFFF_FFFFL).toInt()
        val tsExt = ((ts32 and 0x03FF) or 0x0400)

        for (pass in 0 until passes) {
            var offset = 0
            while (offset < annexB.size) {
                val sliceLen = min(effectiveMaxPayload, annexB.size - offset)
                val isFirst = (offset == 0)
                val isLast = (offset + sliceLen == annexB.size)

                val datagram = ByteArray(HEADER_SIZE + sliceLen)
                datagram[0] = 0x90.toByte()
                datagram[1] = (0x20 or (if (isLast) 0x80 else 0)).toByte()
                val seq = nextSequence()
                datagram[2] = ((seq ushr 8) and 0xFF).toByte()
                datagram[3] = (seq and 0xFF).toByte()
                datagram[4] = ((ts32 ushr 24) and 0xFF).toByte()
                datagram[5] = ((ts32 ushr 16) and 0xFF).toByte()
                datagram[6] = ((ts32 ushr 8) and 0xFF).toByte()
                datagram[7] = (ts32 and 0xFF).toByte()
                datagram[15] = 0x01
                datagram[17] = ((if (isKeyframe) 0x01 else 0x02) or
                    (if (isFirst) 0x10 else 0) or
                    (if (isLast) 0x08 else 0)).toByte()
                datagram[18] = (tsExt and 0xFF).toByte()
                datagram[19] = ((tsExt ushr 8) and 0xFF).toByte()

                System.arraycopy(annexB, offset, datagram, HEADER_SIZE, sliceLen)
                packets.add(datagram)
                offset += sliceLen
            }
        }
        return packets
    }

    sealed class ControlMessage {
        data class HeartbeatReply(val counter: Long, val byteCount: Int) : ControlMessage()
        data class SevenInchHeartbeatReply(val counter: Long, val conversation: Long, val byteCount: Int) : ControlMessage()
        data class FourThreeHeartbeatReply(val counter: Long, val byteCount: Int) : ControlMessage()
        data class AppLossReport(val value: Long) : ControlMessage()
        data class AppRequestFps(val fps: Long) : ControlMessage()
        data class AppRequestBitrate(val bps: Long) : ControlMessage()
        data class AppModeChange(val mode: Long) : ControlMessage()
        data class ReceiverReport(val fractionLost: Int, val cumulativeLost: Int) : ControlMessage()
        data class Unknown(val length: Int, val hexPreview: String) : ControlMessage()
    }

    companion object {
        const val VIDEO_PORT = 5012
        const val CONTROL_PORT = 5013
        const val HEADER_SIZE = 20
        const val MAX_PAYLOAD_SIZE = 1380
        /**
         * 7-inch KCP (`MTU = 1400`, `OVERHEAD = 24`, `MSS = 1376`): keep RTP datagram `20 + 1356 = 1376B`
         * so every RTP packet maps to exactly 1 KCP segment (`frg = 0`) with zero 24-byte tail fragmentation.
         */
        const val KCP_MAX_PAYLOAD_SIZE = NinebotKCP.MSS - HEADER_SIZE // 1356

        val BYE_PACKET = byteArrayOf(0x80.toByte(), 0xCB.toByte(), 0x00, 0x00)

        /** Low-latency bitrate matched to target FPS for Ninebot 5-inch TFT 2.4 GHz link. */
        fun recommendedBitrate(fps: Int): Int = when {
            fps <= 13 -> 550_000
            fps <= 17 -> 700_000
            fps <= 22 -> 900_000
            fps <= 27 -> 1_050_000
            else -> 1_200_000
        }

        /** Builds the 20-byte UDP 5013 keep-alive probe sent once per second. */
        fun makeHeartbeat(counter: Long): ByteArray {
            val bytes = ByteArray(20)
            bytes[0] = 0x85.toByte()
            bytes[1] = 0xCC.toByte()
            bytes[3] = 0x04
            putLE32(bytes, 12, counter)
            bytes[16] = 0x02
            return bytes
        }

        /** Validates a 20-byte heartbeat reply from the 5-inch dashboard and extracts its counter. */
        fun parseHeartbeatReply(data: ByteArray): Long? {
            if (data.size != 20) return null
            if (u8(data[0]) != 0x85 || u8(data[1]) != 0xCC || u8(data[2]) != 0x00 || u8(data[3]) != 0x04) return null
            if (u8(data[4]) != 0x00 || u8(data[5]) != 0x00 || u8(data[6]) != 0x00 || u8(data[7]) != 0x01) return null
            if (u8(data[8]) != 0x00 || u8(data[9]) != 0x00 || u8(data[10]) != 0x00 || u8(data[11]) != 0x00) return null
            if (u8(data[16]) != 0x02 || u8(data[17]) != 0x00 || u8(data[18]) != 0x00 || u8(data[19]) != 0x00) return null
            return getLE32(data, 12)
        }

        /** Validates a 24-byte 7-inch KCP heartbeat reply (`85 CC 00 05 ...`) and extracts `(counter, conversation)`. */
        fun parseSevenInchHeartbeatReply(data: ByteArray): Pair<Long, Long>? {
            if (data.size != 24) return null
            if (u8(data[0]) != 0x85 || u8(data[1]) != 0xCC || u8(data[2]) != 0x00 || u8(data[3]) != 0x05) return null
            if (getBE32(data, 4) == 0L) return null
            if (u8(data[8]) != 0x00 || u8(data[9]) != 0x00 || u8(data[10]) != 0x00 || u8(data[11]) != 0x00) return null
            if (getLE32(data, 16) != 2L) return null
            return getLE32(data, 12) to getLE32(data, 20)
        }

        /** Parses any UDP 5013 reply/feedback packet (5-inch 20B pong, 7-inch 24B conv pong, 4.3-inch 16B "mpv" pong, RTCP APP 1..5, RTCP RR, or unknown). */
        fun parseControlMessage(data: ByteArray): ControlMessage {
            parseHeartbeatReply(data)?.let {
                return ControlMessage.HeartbeatReply(counter = it, byteCount = data.size)
            }
            parseSevenInchHeartbeatReply(data)?.let { (counter, conv) ->
                return ControlMessage.SevenInchHeartbeatReply(counter = counter, conversation = conv, byteCount = data.size)
            }
            // Relaxed 7-inch KCP 24-byte reply (85 CC 00 05 ... SSRC != 0)
            if (data.size == 24 && u8(data[0]) == 0x85 && u8(data[1]) == 0xCC &&
                u8(data[2]) == 0x00 && u8(data[3]) == 0x05 && getBE32(data, 4) != 0L
            ) {
                return ControlMessage.SevenInchHeartbeatReply(
                    counter = getLE32(data, 12),
                    conversation = getLE32(data, 20),
                    byteCount = data.size
                )
            }
            // 4.3-inch JPEG/mpv dashboard 16-byte reply (85 CC 00 03 ... "mpv")
            if (data.size == 16 && u8(data[0]) == 0x85 && u8(data[1]) == 0xCC &&
                u8(data[2]) == 0x00 && u8(data[3]) == 0x03 &&
                u8(data[8]) == 0x6D && u8(data[9]) == 0x70 && u8(data[10]) == 0x76
            ) {
                return ControlMessage.FourThreeHeartbeatReply(
                    counter = getLE32(data, 12),
                    byteCount = data.size
                )
            }
            if (data.size >= 8 && (u8(data[0]) ushr 6) == 2 && u8(data[1]) == 0xCC) {
                val subtype = u8(data[0]) and 0x1F
                when (subtype) {
                    5 -> {
                        val ssrc = getBE32(data, 4)
                        if (ssrc != 0L && data.size == 20) {
                            return ControlMessage.HeartbeatReply(counter = getLE32(data, 12), byteCount = data.size)
                        }
                    }
                    1 -> if (data.size >= 16) return ControlMessage.AppLossReport(getLE32(data, 12))
                    2 -> if (data.size >= 16) return ControlMessage.AppRequestFps(getLE32(data, 12))
                    3 -> if (data.size >= 16) return ControlMessage.AppRequestBitrate(getLE32(data, 12))
                    4 -> if (data.size >= 16) return ControlMessage.AppModeChange(getLE32(data, 12))
                }
            }
            if (data.size >= 32 && (u8(data[0]) ushr 6) == 2 && (u8(data[0]) and 0x1F) >= 1 && u8(data[1]) == 0xC9) {
                val fractionLost = u8(data[12])
                val raw24 = (u8(data[13]) shl 16) or (u8(data[14]) shl 8) or u8(data[15])
                val cumulativeLost = if ((raw24 and 0x0080_0000) != 0) (raw24 or -0x0100_0000) else raw24
                return ControlMessage.ReceiverReport(fractionLost = fractionLost, cumulativeLost = cumulativeLost)
            }
            val previewLen = min(24, data.size)
            val preview = (0 until previewLen).joinToString(" ") { String.format(Locale.US, "%02x", u8(data[it])) }
            return ControlMessage.Unknown(length = data.size, hexPreview = preview)
        }

        private fun u8(b: Byte): Int = b.toInt() and 0xFF

        private fun putLE32(buf: ByteArray, offset: Int, v: Long) {
            buf[offset] = (v and 0xFF).toByte()
            buf[offset + 1] = ((v ushr 8) and 0xFF).toByte()
            buf[offset + 2] = ((v ushr 16) and 0xFF).toByte()
            buf[offset + 3] = ((v ushr 24) and 0xFF).toByte()
        }

        private fun getLE32(buf: ByteArray, offset: Int): Long =
            (u8(buf[offset]).toLong()) or
                (u8(buf[offset + 1]).toLong() shl 8) or
                (u8(buf[offset + 2]).toLong() shl 16) or
                (u8(buf[offset + 3]).toLong() shl 24)

        private fun getBE32(buf: ByteArray, offset: Int): Long =
            (u8(buf[offset]).toLong() shl 24) or
                (u8(buf[offset + 1]).toLong() shl 16) or
                (u8(buf[offset + 2]).toLong() shl 8) or
                (u8(buf[offset + 3]).toLong())
    }
}

class NinebotJpegException(message: String) : Exception(message)

/**
 * RTP/UDP 5012 + RTCP/UDP 5013 packetizer for Ninebot 4.3-inch JPEG dashboards
 * (byte-for-byte identical to iOS `NinebotJPEGPacketizer` and `xmz28/CarWithin`).
 */
class NinebotJPEGPacketizer(ssrc: Long = Random.nextLong(1L, 0x1_0000_0000L)) {
    val ssrc: Long = (ssrc and 0xFFFF_FFFFL).let { if (it == 0L) 1L else it }

    private val lock = Any()
    private var sequenceNumber: Int = 0
    private var packetCount: Long = 0L
    private var octetCount: Long = 0L

    @Throws(NinebotJpegException::class)
    fun makeVideoPackets(jpeg: ByteArray, timestampMs: Long): List<ByteArray> {
        if (jpeg.size < 4 ||
            (jpeg[0].toInt() and 0xFF) != 0xFF || (jpeg[1].toInt() and 0xFF) != 0xD8 ||
            (jpeg[jpeg.size - 2].toInt() and 0xFF) != 0xFF || (jpeg[jpeg.size - 1].toInt() and 0xFF) != 0xD9
        ) {
            throw NinebotJpegException("JPEG 帧数据不完整（缺少 SOI/EOI 标记）")
        }

        return synchronized(lock) {
            val packets = ArrayList<ByteArray>((jpeg.size + CHUNK_SIZE - 1) / CHUNK_SIZE)
            val ts32 = (timestampMs and 0xFFFF_FFFFL).toInt()
            val ssrc32 = ssrc.toInt()
            var offset = 0
            while (offset < jpeg.size) {
                val count = min(CHUNK_SIZE, jpeg.size - offset)
                val isLast = (offset + count == jpeg.size)
                val datagram = ByteArray(HEADER_SIZE + count)
                datagram[0] = 0x90.toByte()
                datagram[1] = (0x20 or (if (isLast) 0x80 else 0)).toByte()
                val seq = sequenceNumber and 0xFFFF
                sequenceNumber = (sequenceNumber + 1) and 0xFFFF
                datagram[2] = ((seq ushr 8) and 0xFF).toByte()
                datagram[3] = (seq and 0xFF).toByte()
                putBE32(datagram, 4, ts32.toLong())
                putBE32(datagram, 8, ssrc32.toLong())
                datagram[15] = 0x01
                datagram[17] = 0x01
                System.arraycopy(jpeg, offset, datagram, HEADER_SIZE, count)
                packets.add(datagram)

                packetCount = (packetCount + 1L) and 0xFFFF_FFFFL
                octetCount = (octetCount + count.toLong()) and 0xFFFF_FFFFL
                offset += count
            }
            packets
        }
    }

    fun makeBye(timestampMs: Long, unixMilliseconds: Long): ByteArray {
        val (pkts, octs) = synchronized(lock) { packetCount to octetCount }
        val reason = "jlibrtp says bye bye!".toByteArray(Charsets.UTF_8)
        val byeLength = 44
        val bytes = ByteArray(28 + byeLength)
        bytes[0] = 0x80.toByte()
        bytes[1] = 200.toByte()
        bytes[3] = 6
        putBE32(bytes, 4, ssrc)
        putBE32(bytes, 8, (unixMilliseconds / 1_000L + 2_208_988_800L) and 0xFFFF_FFFFL)
        val ms = unixMilliseconds % 1_000L
        val fraction = ((ms.toDouble() * 4_294_967_296.0) / 1_000.0).toLong() and 0xFFFF_FFFFL
        putBE32(bytes, 12, fraction)
        putBE32(bytes, 16, timestampMs and 0xFFFF_FFFFL)
        putBE32(bytes, 20, pkts)
        putBE32(bytes, 24, octs)
        bytes[28] = 0x81.toByte()
        bytes[29] = 203.toByte()
        val byeWords = byeLength / 4 - 1
        bytes[30] = ((byeWords ushr 8) and 0xFF).toByte()
        bytes[31] = (byeWords and 0xFF).toByte()
        putBE32(bytes, 32, ssrc)
        bytes[36] = reason.size.toByte()
        System.arraycopy(reason, 0, bytes, 37, reason.size)
        return bytes
    }

    companion object {
        const val HEADER_SIZE = 20
        const val CHUNK_SIZE = 1400

        fun makeHeartbeat(counter: Long): ByteArray {
            val bytes = ByteArray(16)
            bytes[0] = 0x85.toByte()
            bytes[1] = 0xCC.toByte()
            bytes[3] = 0x03
            bytes[7] = 0x01
            bytes[8] = 0x6D // 'm'
            bytes[9] = 0x70 // 'p'
            bytes[10] = 0x76 // 'v'
            bytes[12] = (counter and 0xFF).toByte()
            bytes[13] = ((counter ushr 8) and 0xFF).toByte()
            bytes[14] = ((counter ushr 16) and 0xFF).toByte()
            bytes[15] = ((counter ushr 24) and 0xFF).toByte()
            return bytes
        }

        private fun putBE32(buf: ByteArray, offset: Int, v: Long) {
            buf[offset] = ((v ushr 24) and 0xFF).toByte()
            buf[offset + 1] = ((v ushr 16) and 0xFF).toByte()
            buf[offset + 2] = ((v ushr 8) and 0xFF).toByte()
            buf[offset + 3] = (v and 0xFF).toByte()
        }
    }
}

class AnnexBException(message: String) : Exception(message)

object AnnexBHelper {
    private val START_CODE_4 = byteArrayOf(0x00, 0x00, 0x00, 0x01)

    /** Strictly converts 4-byte length-prefixed AVCC data into Annex-B start codes. */
    @Throws(AnnexBException::class)
    fun avccToAnnexB(avcc: ByteArray): ByteArray {
        if (avcc.isEmpty()) return ByteArray(0)
        val out = ByteArrayOutputStream(avcc.size + 16)
        var cursor = 0
        while (cursor < avcc.size) {
            if (avcc.size - cursor < 4) throw AnnexBException("H.264 AVCC 长度字段不完整")
            val naluLen = ((avcc[cursor].toInt() and 0xFF) shl 24) or
                ((avcc[cursor + 1].toInt() and 0xFF) shl 16) or
                ((avcc[cursor + 2].toInt() and 0xFF) shl 8) or
                (avcc[cursor + 3].toInt() and 0xFF)
            cursor += 4
            if (naluLen <= 0 || naluLen > avcc.size - cursor) {
                throw AnnexBException("H.264 AVCC NAL 长度越界")
            }
            out.write(START_CODE_4)
            out.write(avcc, cursor, naluLen)
            cursor += naluLen
        }
        return out.toByteArray()
    }

    /** Returns true if an Annex-B bitstream contains at least one NALU with the given type (e.g. 7=SPS, 8=PPS, 5=IDR). */
    fun containsNalType(nalType: Int, annexB: ByteArray): Boolean {
        if (annexB.size < 4) return false
        var i = 0
        while (i < annexB.size - 3) {
            if (annexB[i].toInt() == 0 && annexB[i + 1].toInt() == 0) {
                if (annexB[i + 2].toInt() == 1 && i + 3 < annexB.size) {
                    if ((annexB[i + 3].toInt() and 0x1F) == nalType) return true
                    i += 3
                    continue
                } else if (annexB[i + 2].toInt() == 0 && i + 3 < annexB.size && annexB[i + 3].toInt() == 1 && i + 4 < annexB.size) {
                    if ((annexB[i + 4].toInt() and 0x1F) == nalType) return true
                    i += 4
                    continue
                }
            }
            i += 1
        }
        return false
    }

    /**
     * Extracts ONLY SPS (NAL type 7) and PPS (NAL type 8) units from an Annex-B bitstream,
     * stripping any inline IDR/VCL slices so `cachedSpsPps` can never be polluted by a full keyframe.
     */
    fun extractSpsPps(annexB: ByteArray): ByteArray? {
        if (annexB.size < 4) return null
        val starts = ArrayList<Pair<Int, Int>>(4) // (startCodeOffset, startCodeLen)
        var i = 0
        while (i <= annexB.size - 4) {
            if (annexB[i].toInt() == 0 && annexB[i + 1].toInt() == 0) {
                if (annexB[i + 2].toInt() == 1) {
                    starts.add(i to 3)
                    i += 3
                    continue
                } else if (annexB[i + 2].toInt() == 0 && annexB[i + 3].toInt() == 1) {
                    starts.add(i to 4)
                    i += 4
                    continue
                }
            }
            i += 1
        }
        if (starts.isEmpty()) return null

        var sps: ByteArray? = null
        var pps: ByteArray? = null
        for (idx in starts.indices) {
            val (scPos, scLen) = starts[idx]
            val nalStart = scPos + scLen
            val nalEnd = if (idx + 1 < starts.size) starts[idx + 1].first else annexB.size
            if (nalStart >= nalEnd) continue
            when (annexB[nalStart].toInt() and 0x1F) {
                7 -> sps = annexB.copyOfRange(nalStart, nalEnd)
                8 -> pps = annexB.copyOfRange(nalStart, nalEnd)
            }
        }
        if (sps == null && pps == null) return null
        val out = ByteArrayOutputStream((sps?.size ?: 0) + (pps?.size ?: 0) + 16)
        if (sps != null) {
            out.write(START_CODE_4)
            out.write(sps)
        }
        if (pps != null) {
            out.write(START_CODE_4)
            out.write(pps)
        }
        return out.toByteArray()
    }

    /** Merges newly extracted SPS/PPS with previously cached parameter sets, never retaining VCL slices. */
    fun mergeSpsPps(existing: ByteArray?, incoming: ByteArray): ByteArray? {
        val inc = extractSpsPps(incoming) ?: return existing
        if (existing == null || existing.isEmpty()) return inc
        val combined = ByteArray(existing.size + inc.size)
        System.arraycopy(existing, 0, combined, 0, existing.size)
        System.arraycopy(inc, 0, combined, existing.size, inc.size)
        return extractSpsPps(combined) ?: inc
    }

    /** Ensures Annex-B output starts with a 4-byte start code; if `isKeyframe` and SPS/PPS missing, prepends cached `csd`. */
    fun ensureKeyframeConfig(frameAnnexB: ByteArray, isKeyframe: Boolean, cachedSpsPps: ByteArray?): ByteArray {
        if (!isKeyframe || cachedSpsPps == null || cachedSpsPps.isEmpty()) return frameAnnexB
        if (containsNalType(7, frameAnnexB) && containsNalType(8, frameAnnexB)) return frameAnnexB
        val combined = ByteArray(cachedSpsPps.size + frameAnnexB.size)
        System.arraycopy(cachedSpsPps, 0, combined, 0, cachedSpsPps.size)
        System.arraycopy(frameAnnexB, 0, combined, cachedSpsPps.size, frameAnnexB.size)
        return combined
    }
}
