// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.stream

import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer

/**
 * Reverse-engineered 突破者 (Tupooz / `com.szats.breakthrough`) Wi-Fi projection protocol for the
 * M12 Pro 1440×720 head unit (`192.168.10.1:4334`).
 *
 * Wire format (big-endian, 19-byte header):
 * ```
 * 0  magic       uint16  0x3BB3
 * 2  totalLen    uint32  header + payload length
 * 6  seq         uint32  monotonically increasing message counter
 * 10 a           uint32  message family
 * 14 c           uint32  message command
 * 18 checksum    uint8   XOR of the first 18 header bytes
 * 19 payload...
 * ```
 * Observed message pairs:
 * - c2s (1,1) hello (empty), (3,6) 6×uint32 local datetime, (1,3) Annex-B SPS+PPS,
 *   (1,7) video `{u32 flags=0, u32 timestampMs, u32 nalLen, Annex-B NAL}`, (3,5) 1 Hz heartbeat.
 * - s2c (2,1) 4×uint32 capabilities, (2,3) config ack, (4,6) 1 Hz heartbeat.
 */
object TupoozProtocol {
    const val DEFAULT_IP = "192.168.10.1"
    const val PORT = 4334

    const val MAGIC = 0x3BB3
    const val HEADER_SIZE = 19

    const val FAMILY_MEDIA = 1
    const val CMD_HELLO = 1
    const val CMD_CONFIG = 3
    const val CMD_VIDEO = 7

    const val FAMILY_LINK = 2
    const val CMD_DEVICE_INFO = 1
    const val CMD_CONFIG_ACK = 3

    const val FAMILY_CONTROL = 3
    const val CMD_HEARTBEAT = 5
    const val CMD_TIME_SYNC = 6

    const val FAMILY_SESSION = 4
    const val CMD_SESSION_TICK = 6

    data class Message(
        val seq: Int,
        val a: Int,
        val c: Int,
        val payload: ByteArray
    )

    fun checksum(header: ByteArray, length: Int = 18): Byte {
        var x = 0
        for (i in 0 until minOf(length, header.size)) x = x xor (header[i].toInt() and 0xFF)
        return x.toByte()
    }

    /** Builds a complete framed message with the trailing XOR checksum byte. */
    fun encode(a: Int, c: Int, seq: Int, payload: ByteArray = ByteArray(0)): ByteArray {
        val total = HEADER_SIZE + payload.size
        val buf = ByteBuffer.allocate(total)
        buf.putShort(MAGIC.toShort())
        buf.putInt(total)
        buf.putInt(seq)
        buf.putInt(a)
        buf.putInt(c)
        val header = ByteArray(18)
        System.arraycopy(buf.array(), 0, header, 0, 18)
        buf.put(checksum(header))
        buf.put(payload)
        return buf.array()
    }

    fun hello(seq: Int): ByteArray = encode(FAMILY_MEDIA, CMD_HELLO, seq)

    fun timeSync(
        seq: Int,
        year: Int,
        month: Int,
        day: Int,
        hour: Int,
        minute: Int,
        second: Int
    ): ByteArray {
        val payload = ByteBuffer.allocate(24)
            .putInt(year).putInt(month).putInt(day)
            .putInt(hour).putInt(minute).putInt(second)
            .array()
        return encode(FAMILY_CONTROL, CMD_TIME_SYNC, seq, payload)
    }

    /** SPS+PPS config message (Annex-B with start codes), e.g. `00 00 00 01 67 ... 00 00 00 01 68 ...`. */
    fun config(seq: Int, spsPpsAnnexB: ByteArray): ByteArray =
        encode(FAMILY_MEDIA, CMD_CONFIG, seq, spsPpsAnnexB)

    /** Single H.264 access unit / NAL message with the observed `{0, timestampMs, nalLen}` prefix. */
    fun video(seq: Int, timestampMs: Int, nalAnnexB: ByteArray): ByteArray {
        val payload = ByteBuffer.allocate(12 + nalAnnexB.size)
            .putInt(0)
            .putInt(timestampMs)
            .putInt(nalAnnexB.size)
            .put(nalAnnexB)
            .array()
        return encode(FAMILY_MEDIA, CMD_VIDEO, seq, payload)
    }

    fun heartbeat(seq: Int): ByteArray = encode(FAMILY_CONTROL, CMD_HEARTBEAT, seq)

    /**
     * Decodes one framed message from [data] at [offset]. Returns null when the buffer does not yet
     * hold a complete, checksum-valid message (caller keeps accumulating bytes).
     */
    fun decode(data: ByteArray, offset: Int = 0, length: Int = data.size - offset): Message? {
        if (length < HEADER_SIZE) return null
        val magic = ((data[offset].toInt() and 0xFF) shl 8) or (data[offset + 1].toInt() and 0xFF)
        if (magic != MAGIC) return null
        val buf = ByteBuffer.wrap(data, offset, HEADER_SIZE)
        buf.short // magic
        val total = buf.int
        if (total < HEADER_SIZE || total > 8 * 1024 * 1024) return null
        if (total > length) return null
        val seq = buf.int
        val a = buf.int
        val c = buf.int
        val header = data.copyOfRange(offset, offset + 18)
        val expected = checksum(header)
        if (expected != data[offset + 18]) return null
        val payload = data.copyOfRange(offset + HEADER_SIZE, offset + total)
        return Message(seq = seq, a = a, c = c, payload = payload)
    }

    /** Splits an Annex-B stream into individual NAL units, each retaining its 4-byte start code. */
    fun splitAnnexB(annexB: ByteArray): List<ByteArray> {
        val starts = ArrayList<Int>()
        var i = 0
        while (i + 3 < annexB.size) {
            if (annexB[i].toInt() == 0 && annexB[i + 1].toInt() == 0) {
                if (annexB[i + 2].toInt() == 1) {
                    starts.add(i)
                    i += 3
                    continue
                } else if (annexB[i + 2].toInt() == 0 && annexB[i + 3].toInt() == 1) {
                    starts.add(i)
                    i += 4
                    continue
                }
            }
            i += 1
        }
        if (starts.isEmpty()) return listOf(annexB)
        val out = ArrayList<ByteArray>(starts.size)
        for (idx in starts.indices) {
            val from = starts[idx]
            val to = if (idx + 1 < starts.size) starts[idx + 1] else annexB.size
            if (to > from) out.add(annexB.copyOfRange(from, to))
        }
        return out
    }

    fun nalType(nalWithStartCode: ByteArray): Int {
        var i = 0
        if (nalWithStartCode.size >= 4 &&
            nalWithStartCode[0].toInt() == 0 && nalWithStartCode[1].toInt() == 0 &&
            nalWithStartCode[2].toInt() == 0 && nalWithStartCode[3].toInt() == 1
        ) {
            i = 4
        } else if (nalWithStartCode.size >= 3 &&
            nalWithStartCode[0].toInt() == 0 && nalWithStartCode[1].toInt() == 0 &&
            nalWithStartCode[2].toInt() == 1
        ) {
            i = 3
        }
        if (i >= nalWithStartCode.size) return 0
        return nalWithStartCode[i].toInt() and 0x1F
    }

    /** Concatenates SPS (7) + PPS (8) NAL units into one Annex-B config blob. */
    fun extractSpsPps(annexB: ByteArray): ByteArray? {
        val out = ByteArrayOutputStream()
        var found = false
        for (nal in splitAnnexB(annexB)) {
            val t = nalType(nal)
            if (t == 7 || t == 8) {
                out.write(nal)
                found = true
            }
        }
        return if (found) out.toByteArray() else null
    }
}
