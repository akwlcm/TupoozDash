// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Pure-Swift, zero-dependency KCP ARQ session wire-compatible with `skywind3000/kcp` (`ikcp.c`)
/// and `xmz28/CarWithin` (`NinebotKCPVideo.swift`) for Ninebot 7-inch TFT projection over UDP 5012.
///
/// Configured identically to CarWithin:
/// - `MTU = 1400` (`MSS = 1376`, `OVERHEAD = 24`)
/// - `wndsize(256, 256)`
/// - `nodelay(1, 10, 2, 1)` (fast resend=2, no congestion window throttle, 10 ms tick)
/// - Message mode (`stream = 0`): each private RTP packet is enqueued as one KCP message.
public final class NinebotKCP {
    public static let mtu = 1400
    public static let overhead = 24
    public static let mss = mtu - overhead // 1376
    public static let maxPendingSegments = 256
    public static let throttleSegments = 64
    public static let responseTimeoutSec: Double = 8.0

    private static let cmdPush: UInt8 = 81
    private static let cmdAck: UInt8 = 82
    private static let cmdWask: UInt8 = 83
    private static let cmdWins: UInt8 = 84

    private static let askSend: UInt32 = 1
    private static let askTell: UInt32 = 2

    private static let rtoMinNodelay: UInt32 = 30
    private static let rtoDefault: UInt32 = 200
    private static let rtoMax: UInt32 = 60_000
    private static let probeInitMs: UInt32 = 5_000
    private static let probeLimitMs: UInt32 = 120_000
    private static let fastAckLimit: UInt32 = 5

    private final class Segment {
        var conv: UInt32 = 0
        var cmd: UInt8 = 0
        var frg: UInt8 = 0
        var wnd: UInt16 = 0
        var ts: UInt32 = 0
        var sn: UInt32 = 0
        var una: UInt32 = 0
        var resendts: UInt32 = 0
        var rto: UInt32 = 0
        var fastack: UInt32 = 0
        var xmit: UInt32 = 0
        var data: Data

        init(data: Data = Data()) {
            self.data = data
        }
    }

    public let conversation: UInt32
    private let outputHandler: (Data) -> Void

    private let sndWnd: UInt32 = 256
    private let rcvWnd: UInt32 = 256
    private var rmtWnd: UInt32 = 128

    private var sndUna: UInt32 = 0
    private var sndNxt: UInt32 = 0
    private var rcvNxt: UInt32 = 0

    private var rxSrtt: Int32 = 0
    private var rxRttval: Int32 = 0
    private var rxRto: UInt32 = rtoDefault
    private let rxMinRto: UInt32 = rtoMinNodelay

    private var currentMs: UInt32 = 0
    private var intervalMs: UInt32 = 10
    private var tsFlush: UInt32 = 10
    private var updated = false

    private var probe: UInt32 = 0
    private var tsProbe: UInt32 = 0
    private var probeWait: UInt32 = 0

    private let fastResend: UInt32 = 2
    private var sndQueue: [Segment] = []
    private var sndBuf: [Segment] = []
    private var rcvBuf: [Segment] = []
    private var rcvQueue: [Segment] = []
    private var ackList: [(sn: UInt32, ts: UInt32)] = []

    private var waitingSinceUptime: Double?
    private var acknowledgedAnySegment = false
    public private(set) var lastPeerCmd: UInt8 = 0
    public private(set) var lastPeerSn: UInt32 = 0
    public private(set) var lastPeerUna: UInt32 = 0
    public private(set) var lastPeerWnd: UInt16 = 0
    public private(set) var peerUnaResyncCount: Int = 0
    private var pendingResync: (fromSn: UInt32, toUna: UInt32)?

    public init(conversation: UInt32, output: @escaping (Data) -> Void) {
        self.conversation = conversation
        self.outputHandler = output
    }

    /// Consumes the latest peer-`una` forward resync event (if the remote 7-inch dashboard's `rcv_nxt`
    /// was already ahead from a previous session on the same `conv`), so the caller can immediately emit a fresh IDR.
    public func consumePendingResync() -> (fromSn: UInt32, toUna: UInt32)? {
        defer { pendingResync = nil }
        return pendingResync
    }

    /// Total segments currently queued or awaiting acknowledgement.
    public var waitSendCount: Int {
        sndBuf.count + sndQueue.count
    }

    /// True when queue depth is below the backpressure throttle watermark (64 segments).
    public var canAcceptFrame: Bool {
        waitSendCount < Self.throttleSegments
    }

    /// True once the remote 7-inch dashboard has acknowledged at least one KCP segment.
    public var hasReceivedAck: Bool {
        acknowledgedAnySegment
    }

    /// Atomically enqueues a full frame's RTP packets if total segments stay within `maxPendingSegments`.
    /// Returns `false` (dropping the entire frame cleanly) when the link is congested.
    public func enqueueFrame(_ packets: [Data]) -> Bool {
        guard !packets.isEmpty else { return true }
        let neededSegments = packets.reduce(0) { acc, pkt in
            acc + max(1, (pkt.count + Self.mss - 1) / Self.mss)
        }
        guard waitSendCount + neededSegments <= Self.maxPendingSegments else { return false }
        for pkt in packets {
            _ = send(pkt)
        }
        return true
    }

    /// Enqueues a single message in KCP message mode (`stream = 0`, `frg` counts down to `0`).
    @discardableResult
    public func send(_ message: Data) -> Int {
        let count = message.isEmpty ? 1 : ((message.count + Self.mss - 1) / Self.mss)
        guard count <= Int(rcvWnd), count <= 255 else { return -2 }
        var offset = 0
        for i in 0..<count {
            let chunkLen = min(Self.mss, message.count - offset)
            let chunk = chunkLen > 0 ? message.subdata(in: offset..<(offset + chunkLen)) : Data()
            let seg = Segment(data: chunk)
            seg.frg = UInt8(count - i - 1)
            sndQueue.append(seg)
            offset += chunkLen
        }
        return message.count
    }

    /// Receives the next reassembled message (primarily used for peer/loopback verification).
    public func receive() -> Data? {
        guard !rcvQueue.isEmpty else { return nil }
        var msgLen = 0
        var complete = false
        var count = 0
        for seg in rcvQueue {
            msgLen += seg.data.count
            count += 1
            if seg.frg == 0 {
                complete = true
                break
            }
        }
        guard complete else { return nil }
        var out = Data(capacity: msgLen)
        for _ in 0..<count {
            let seg = rcvQueue.removeFirst()
            out.append(seg.data)
        }
        moveReadyReceiveBuffer()
        return out
    }

    /// Feeds one raw UDP datagram from port 5012 into KCP. Returns `true` if any queued segment was ACKed.
    @discardableResult
    public func input(_ datagram: Data, at uptime: Double) -> Bool {
        let bytes = [UInt8](datagram)
        guard bytes.count >= Self.overhead else { return false }

        let beforeWait = waitSendCount
        var offset = 0
        var sawAck = false
        var didResync = false
        var maxAck: UInt32 = 0
        var latestTs: UInt32 = 0

        while offset + Self.overhead <= bytes.count {
            let conv = bytes.kcpReadLE32(at: offset)
            guard conv == conversation else { return false }
            let cmd = bytes[offset + 4]
            let frg = bytes[offset + 5]
            let wnd = bytes.kcpReadLE16(at: offset + 6)
            let ts = bytes.kcpReadLE32(at: offset + 8)
            let sn = bytes.kcpReadLE32(at: offset + 12)
            let una = bytes.kcpReadLE32(at: offset + 16)
            let len = Int(bytes.kcpReadLE32(at: offset + 20))
            offset += Self.overhead
            guard len >= 0, offset + len <= bytes.count else { break }
            guard cmd == Self.cmdPush || cmd == Self.cmdAck || cmd == Self.cmdWask || cmd == Self.cmdWins else {
                return false
            }

            lastPeerCmd = cmd
            lastPeerSn = sn
            lastPeerUna = una
            lastPeerWnd = wnd
            rmtWnd = UInt32(wnd)

            // If the dashboard reused the same `conv` (e.g. conv=0) with an already-advanced `rcv_nxt`,
            // ikcp_input on the dashboard still sends CMD_ACK(una = rcv_nxt) while silently dropping all
            // payloads with `sn < rcv_nxt`. Fast-forward our send sequence to `una` so the next IDR lands in-window.
            if timeDiff(una, sndNxt) > 0 {
                let oldSndNxt = sndNxt
                sndBuf.removeAll(keepingCapacity: true)
                sndQueue.removeAll(keepingCapacity: true)
                sndUna = una
                sndNxt = una
                pendingResync = (fromSn: oldSndNxt, toUna: una)
                peerUnaResyncCount += 1
                didResync = true
            } else {
                parseUna(una)
                shrinkBuf()
            }

            switch cmd {
            case Self.cmdAck:
                let rtt = timeDiff(currentMs, ts)
                if rtt >= 0 {
                    updateRto(rtt: rtt)
                }
                if !didResync {
                    parseAck(sn)
                    shrinkBuf()
                }
                if !sawAck {
                    sawAck = true
                    maxAck = sn
                    latestTs = ts
                } else if timeDiff(sn, maxAck) > 0 {
                    maxAck = sn
                    latestTs = ts
                }

            case Self.cmdPush:
                if timeDiff(sn, rcvNxt &+ rcvWnd) < 0 {
                    ackList.append((sn, ts))
                    if timeDiff(sn, rcvNxt) >= 0 {
                        let seg = Segment(data: len > 0 ? Data(bytes[offset..<(offset + len)]) : Data())
                        seg.conv = conv
                        seg.cmd = cmd
                        seg.frg = frg
                        seg.wnd = wnd
                        seg.ts = ts
                        seg.sn = sn
                        seg.una = una
                        parseData(seg)
                    }
                }

            case Self.cmdWask:
                probe |= Self.askTell

            case Self.cmdWins:
                break

            default:
                break
            }
            offset += len
        }

        if sawAck && !didResync {
            parseFastAck(maxAck: maxAck, ts: latestTs)
        }

        let acked = waitSendCount < beforeWait || sawAck || didResync
        if acked {
            acknowledgedAnySegment = true
            waitingSinceUptime = waitSendCount > 0 ? uptime : nil
        }
        return acked
    }

    /// Drives KCP timers, retransmits, and outgoing packet flushing.
    /// Returns `true` if 8s passed with unacknowledged segments still pending (caller should recover/report).
    @discardableResult
    public func update(at uptime: Double) -> Bool {
        let nowMs = UInt32(truncatingIfNeeded: Int64(uptime * 1_000.0))
        currentMs = nowMs
        if !updated {
            updated = true
            tsFlush = currentMs
        }
        var slap = timeDiff(currentMs, tsFlush)
        if slap >= 10_000 || slap < -10_000 {
            tsFlush = currentMs
            slap = 0
        }
        if slap >= 0 {
            tsFlush = tsFlush &+ intervalMs
            if timeDiff(currentMs, tsFlush) >= 0 {
                tsFlush = currentMs &+ intervalMs
            }
            flush()
        }

        if waitSendCount == 0 {
            waitingSinceUptime = nil
            return false
        }
        if waitingSinceUptime == nil {
            waitingSinceUptime = uptime
        }
        if let since = waitingSinceUptime, (uptime - since) >= Self.responseTimeoutSec {
            return true
        }
        return false
    }

    /// Refreshes `currentMs` to `uptime` and immediately flushes pending KCP segments.
    public func flush(at uptime: Double) {
        currentMs = UInt32(truncatingIfNeeded: Int64(uptime * 1_000.0))
        if !updated {
            updated = true
            tsFlush = currentMs &+ intervalMs
        }
        flush()
    }

    /// Immediately flushes pending ACKs, probes, new segments, and retransmissions into MTU-bounded datagrams.
    public func flush() {
        guard updated else { return }

        var buffer = Data()
        buffer.reserveCapacity(Self.mtu)

        func emitIfFull(nextSize: Int) {
            if !buffer.isEmpty && buffer.count + nextSize > Self.mtu {
                outputHandler(buffer)
                buffer.removeAll(keepingCapacity: true)
            }
        }

        let wnd = wndUnused()

        // 1. Flush pending ACKs
        if !ackList.isEmpty {
            for ack in ackList {
                emitIfFull(nextSize: Self.overhead)
                appendHeader(
                    to: &buffer,
                    cmd: Self.cmdAck,
                    frg: 0,
                    wnd: wnd,
                    ts: ack.ts,
                    sn: ack.sn,
                    una: rcvNxt,
                    len: 0
                )
            }
            ackList.removeAll(keepingCapacity: true)
        }

        // 2. Zero-window probe
        if rmtWnd == 0 {
            if probeWait == 0 {
                probeWait = Self.probeInitMs
                tsProbe = currentMs &+ probeWait
            } else if timeDiff(currentMs, tsProbe) >= 0 {
                if probeWait < Self.probeInitMs { probeWait = Self.probeInitMs }
                probeWait = min(Self.probeLimitMs, probeWait &+ probeWait / 2)
                tsProbe = currentMs &+ probeWait
                probe |= Self.askSend
            }
        } else {
            tsProbe = 0
            probeWait = 0
        }

        // 3. Flush window probes
        if (probe & Self.askSend) != 0 {
            emitIfFull(nextSize: Self.overhead)
            appendHeader(to: &buffer, cmd: Self.cmdWask, frg: 0, wnd: wnd, ts: 0, sn: 0, una: rcvNxt, len: 0)
        }
        if (probe & Self.askTell) != 0 {
            emitIfFull(nextSize: Self.overhead)
            appendHeader(to: &buffer, cmd: Self.cmdWins, frg: 0, wnd: wnd, ts: 0, sn: 0, una: rcvNxt, len: 0)
        }
        probe = 0

        // 4. Move segments from sndQueue into sndBuf up to effective send window (nocwnd = 1)
        let cwnd = min(sndWnd, rmtWnd)
        while !sndQueue.isEmpty && timeDiff(sndNxt, sndUna &+ cwnd) < 0 {
            let seg = sndQueue.removeFirst()
            seg.conv = conversation
            seg.cmd = Self.cmdPush
            seg.wnd = wnd
            seg.ts = currentMs
            seg.sn = sndNxt
            sndNxt &+= 1
            seg.una = rcvNxt
            seg.resendts = currentMs
            seg.rto = rxRto
            seg.fastack = 0
            seg.xmit = 0
            sndBuf.append(seg)
        }

        // 5. Transmit new, timed-out, or fast-retransmit segments
        for seg in sndBuf {
            var needSend = false
            if seg.xmit == 0 {
                needSend = true
                seg.xmit = 1
                seg.rto = rxRto
                seg.resendts = currentMs &+ seg.rto
            } else if timeDiff(currentMs, seg.resendts) >= 0 {
                needSend = true
                seg.xmit &+= 1
                // nodelay = 1 uses 1.5x RTO backoff (rto += max(rto/2, rxMinRto))
                seg.rto = min(Self.rtoMax, seg.rto &+ max(seg.rto / 2, rxMinRto))
                seg.resendts = currentMs &+ seg.rto
            } else if seg.fastack >= fastResend && seg.xmit <= Self.fastAckLimit {
                needSend = true
                seg.xmit &+= 1
                seg.fastack = 0
                seg.resendts = currentMs &+ seg.rto
            }

            if needSend {
                seg.ts = currentMs
                seg.wnd = wnd
                seg.una = rcvNxt
                let need = Self.overhead + seg.data.count
                emitIfFull(nextSize: need)
                appendHeader(
                    to: &buffer,
                    cmd: seg.cmd,
                    frg: seg.frg,
                    wnd: seg.wnd,
                    ts: seg.ts,
                    sn: seg.sn,
                    una: seg.una,
                    len: UInt32(seg.data.count)
                )
                if !seg.data.isEmpty {
                    buffer.append(seg.data)
                }
            }
        }

        if !buffer.isEmpty {
            outputHandler(buffer)
        }
    }

    // MARK: - Helpers

    private func wndUnused() -> UInt16 {
        let unused = Int(rcvWnd) - rcvQueue.count
        return UInt16(max(0, min(0xFFFF, unused)))
    }

    private func timeDiff(_ later: UInt32, _ earlier: UInt32) -> Int32 {
        Int32(bitPattern: later &- earlier)
    }

    private func updateRto(rtt: Int32) {
        if rxSrtt == 0 {
            rxSrtt = rtt
            rxRttval = rtt / 2
        } else {
            let delta = abs(rtt - rxSrtt)
            rxRttval = (3 * rxRttval + delta) / 4
            rxSrtt = (7 * rxSrtt + rtt) / 8
            if rxSrtt < 1 { rxSrtt = 1 }
        }
        let rto = UInt32(max(0, rxSrtt + max(Int32(intervalMs), 4 * rxRttval)))
        rxRto = min(Self.rtoMax, max(rxMinRto, rto))
    }

    private func shrinkBuf() {
        sndUna = sndBuf.first?.sn ?? sndNxt
    }

    private func parseUna(_ una: UInt32) {
        sndBuf.removeAll { timeDiff($0.sn, una) < 0 }
    }

    private func parseAck(_ sn: UInt32) {
        guard timeDiff(sn, sndUna) >= 0 && timeDiff(sn, sndNxt) < 0 else { return }
        if let idx = sndBuf.firstIndex(where: { $0.sn == sn }) {
            sndBuf.remove(at: idx)
        }
    }

    private func parseFastAck(maxAck: UInt32, ts: UInt32) {
        guard timeDiff(maxAck, sndUna) >= 0 && timeDiff(maxAck, sndNxt) < 0 else { return }
        for seg in sndBuf {
            if timeDiff(maxAck, seg.sn) < 0 {
                break
            } else if maxAck != seg.sn {
                // IKCP_FASTACK_CONSERVE: only count if segment was sent at or before ACKed ts
                if timeDiff(ts, seg.ts) >= 0 {
                    seg.fastack &+= 1
                }
            }
        }
    }

    private func parseData(_ newSeg: Segment) {
        let sn = newSeg.sn
        guard timeDiff(sn, rcvNxt &+ rcvWnd) < 0 && timeDiff(sn, rcvNxt) >= 0 else { return }
        var insertIdx = rcvBuf.count
        for i in stride(from: rcvBuf.count - 1, through: 0, by: -1) {
            if rcvBuf[i].sn == sn { return } // duplicate
            if timeDiff(sn, rcvBuf[i].sn) > 0 {
                insertIdx = i + 1
                break
            }
            insertIdx = i
        }
        rcvBuf.insert(newSeg, at: insertIdx)
        moveReadyReceiveBuffer()
    }

    private func moveReadyReceiveBuffer() {
        while let first = rcvBuf.first, first.sn == rcvNxt && rcvQueue.count < Int(rcvWnd) {
            rcvBuf.removeFirst()
            rcvQueue.append(first)
            rcvNxt &+= 1
        }
    }

    private func appendHeader(
        to buffer: inout Data,
        cmd: UInt8,
        frg: UInt8,
        wnd: UInt16,
        ts: UInt32,
        sn: UInt32,
        una: UInt32,
        len: UInt32
    ) {
        var hdr = [UInt8](repeating: 0, count: Self.overhead)
        hdr.kcpWriteLE32(conversation, at: 0)
        hdr[4] = cmd
        hdr[5] = frg
        hdr.kcpWriteLE16(wnd, at: 6)
        hdr.kcpWriteLE32(ts, at: 8)
        hdr.kcpWriteLE32(sn, at: 12)
        hdr.kcpWriteLE32(una, at: 16)
        hdr.kcpWriteLE32(len, at: 20)
        buffer.append(contentsOf: hdr)
    }
}

private extension Array where Element == UInt8 {
    mutating func kcpWriteLE16(_ v: UInt16, at i: Int) {
        self[i] = UInt8(v & 0xFF)
        self[i + 1] = UInt8((v >> 8) & 0xFF)
    }

    mutating func kcpWriteLE32(_ v: UInt32, at i: Int) {
        self[i] = UInt8(v & 0xFF)
        self[i + 1] = UInt8((v >> 8) & 0xFF)
        self[i + 2] = UInt8((v >> 16) & 0xFF)
        self[i + 3] = UInt8((v >> 24) & 0xFF)
    }

    func kcpReadLE16(at i: Int) -> UInt16 {
        UInt16(self[i]) | (UInt16(self[i + 1]) << 8)
    }

    func kcpReadLE32(at i: Int) -> UInt32 {
        UInt32(self[i])
            | (UInt32(self[i + 1]) << 8)
            | (UInt32(self[i + 2]) << 16)
            | (UInt32(self[i + 3]) << 24)
    }
}
