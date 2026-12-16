// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.stream

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.net.Network
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import com.zyfzsi.ninebotdash.core.stream.NinebotDashboardModel
import com.zyfzsi.ninebotdash.core.stream.NinebotStreamStats
import com.zyfzsi.ninebotdash.core.stream.TupoozProtocol
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.Socket
import java.util.Calendar
import java.util.Locale
import java.util.concurrent.atomic.AtomicLong
import kotlin.math.max
import kotlin.math.min

/**
 * 突破者 (Tupooz) M12 Pro 1024×512 WiFi projection streamer.
 *
 * Connects to the head unit's TCP endpoint ([TupoozProtocol.PORT] on 192.168.10.1), performs the
 * observed hello + time-sync handshake, sends SPS/PPS as a (1,3) config message, then pushes each
 * encoded H.264 NAL as a (1,7) video message while keeping a 1 Hz (3,5) heartbeat alive.
 */
class AndroidTupoozStreamer(private val appContext: Context) {

    private val mainHandler = Handler(Looper.getMainLooper())
    private val stateLock = Any()
    private val frameLock = Object()
    private val wakeLock = Object()
    private val writeLock = Any()
    private val generationCounter = AtomicLong(0L)

    @Volatile private var active = false
    private var activeModel: NinebotDashboardModel = NinebotDashboardModel.TUPOOZ_M12_PRO
    private var targetFps: Int = 20
    private var bitrateOverride: Int? = null
    private var encoderNeedsRebuild = false
    private var configuredTargetIp: String = TupoozProtocol.DEFAULT_IP
    private var explicitLocalIp: String? = null
    private var preferP2pInterface: Boolean = false
    private var preferredInterfaceName: String? = null
    private var allowP2pInterfaceFallback: Boolean = true
    @Volatile private var activeSocket: Socket? = null

    private var stagingBitmap: Bitmap? = null
    private var stagingCanvas: Canvas? = null
    private var hasFrame = false
    private var activeFrameOwnerGen: Long = 0L
    private var frameSessionSeq: Long = 0L
    private var activeFrameSessionGen: Long = 0L
    private var latestFrameGen: Long = 0L

    private var currentStats = NinebotStreamStats(dashboardModel = NinebotDashboardModel.TUPOOZ_M12_PRO)
    @Volatile private var acceptsFrames = false

    /** Set by the RX thread when the head unit re-requests stream configuration via (2,1). */
    @Volatile private var configResendRequested = false
    @Volatile private var configSentOnce = false

    var onStats: ((NinebotStreamStats) -> Unit)? = null
    var onLog: ((String) -> Unit)? = null
    var onVideoDemandChanged: ((Boolean) -> Unit)? = null

    val stats: NinebotStreamStats
        get() = synchronized(stateLock) { currentStats }

    val acceptsVideoFrames: Boolean
        get() = acceptsFrames

    fun start(
        targetIP: String,
        localIP: String? = null,
        preferP2pInterface: Boolean = false,
        preferredInterfaceName: String? = null,
        allowP2pInterfaceFallback: Boolean = true,
        model: NinebotDashboardModel = NinebotDashboardModel.TUPOOZ_M12_PRO,
        fps: Int = 20,
        bitrate: Int? = null
    ) {
        val clampedFps = fps.coerceIn(8, model.maxFps)
        val cleanedIp = targetIP.trim().ifEmpty { model.defaultIp }
        val gen: Long
        val prevSocket: Socket?
        val demandChanged: Boolean
        synchronized(stateLock) {
            gen = generationCounter.incrementAndGet()
            active = true
            demandChanged = acceptsFrames
            acceptsFrames = false
            activeModel = model
            targetFps = clampedFps
            bitrateOverride = bitrate
            encoderNeedsRebuild = false
            configuredTargetIp = cleanedIp
            explicitLocalIp = localIP
            this.preferP2pInterface = preferP2pInterface
            this.preferredInterfaceName = preferredInterfaceName
            this.allowP2pInterfaceFallback = allowP2pInterfaceFallback
            prevSocket = activeSocket
            activeSocket = null
            val initBps = bitrate ?: model.recommendedBitrate(clampedFps)
            currentStats = NinebotStreamStats(
                isRunning = true,
                isConnected = false,
                statusText = "正在连接${model.shortActionTitle}…",
                dashboardModel = model,
                activeBitrateKbps = initBps / 1000,
                targetIP = cleanedIp,
                localIP = localIP ?: AndroidNetworkAddress.wifiIPv4() ?: "auto"
            )
        }
        runCatching { prevSocket?.close() }
        synchronized(frameLock) {
            if (gen > activeFrameOwnerGen) {
                activeFrameOwnerGen = gen
                activeFrameSessionGen = 0L
                hasFrame = false
                latestFrameGen = 0L
            }
            frameLock.notifyAll()
        }
        wakeAll()
        if (demandChanged) notifyVideoDemand(false)
        publishStats()

        Thread({ runSessionLoop(gen) }, "NinebotDash-Tupooz-$gen").apply {
            isDaemon = true
            start()
        }
    }

    fun updateRoute(
        targetIP: String,
        preferP2pInterface: Boolean,
        preferredInterfaceName: String?,
        allowP2pInterfaceFallback: Boolean = true
    ) {
        val cleaned = targetIP.trim()
        val socketToClose: Socket? = synchronized(stateLock) {
            if (!active) return
            if (configuredTargetIp == cleaned &&
                this.preferP2pInterface == preferP2pInterface &&
                this.preferredInterfaceName == preferredInterfaceName &&
                this.allowP2pInterfaceFallback == allowP2pInterfaceFallback
            ) {
                return
            }
            configuredTargetIp = cleaned
            this.preferP2pInterface = preferP2pInterface
            this.preferredInterfaceName = preferredInterfaceName
            this.allowP2pInterfaceFallback = allowP2pInterfaceFallback
            activeSocket
        }
        runCatching { socketToClose?.close() }
        wakeAll()
    }

    fun updateFps(fps: Int, bitrate: Int? = null) {
        val updated: Pair<Int, Int>? = synchronized(stateLock) {
            if (!active) return@synchronized null
            val clamped = fps.coerceIn(8, activeModel.maxFps)
            if (targetFps == clamped && bitrateOverride == bitrate) return@synchronized null
            targetFps = clamped
            bitrateOverride = bitrate
            encoderNeedsRebuild = true
            val bps = bitrate ?: activeModel.recommendedBitrate(clamped)
            currentStats = currentStats.copy(activeBitrateKbps = bps / 1000)
            clamped to bps
        }
        if (updated != null) {
            emitLog("突破者推流参数已实时更新：${updated.first} FPS，目标码率 ${updated.second / 1000} kbps")
            publishStats()
        }
    }

    fun submitFrame(bitmap: Bitmap) {
        val w = bitmap.width
        val h = bitmap.height
        if (w <= 0 || h <= 0) return
        synchronized(frameLock) {
            val sessionGen = activeFrameSessionGen
            if (sessionGen == 0L) return
            val sb = stagingBitmap?.takeIf { it.width == w && it.height == h }
                ?: Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888).also {
                    stagingBitmap = it
                    stagingCanvas = Canvas(it)
                }
            stagingCanvas?.drawBitmap(bitmap, 0f, 0f, null)
            hasFrame = true
            latestFrameGen = sessionGen
            frameLock.notifyAll()
        }
    }

    fun retryNow() {
        val socket = synchronized(stateLock) { activeSocket }
        runCatching { socket?.close() }
        wakeAll()
    }

    fun stop() {
        val stopGen: Long
        val socket: Socket?
        val wasActive: Boolean
        val demandChanged: Boolean
        synchronized(stateLock) {
            stopGen = generationCounter.incrementAndGet()
            wasActive = active
            active = false
            demandChanged = acceptsFrames
            acceptsFrames = false
            socket = activeSocket
            activeSocket = null
            currentStats = currentStats.copy(
                isRunning = false,
                isConnected = false,
                currentFps = 0.0,
                currentKbps = 0.0,
                currentRttMs = 0.0,
                statusText = if (currentStats.statusText.startsWith("推流失败")) currentStats.statusText else "已停止"
            )
        }
        synchronized(frameLock) {
            if (stopGen > activeFrameOwnerGen) {
                activeFrameOwnerGen = stopGen
                activeFrameSessionGen = 0L
                hasFrame = false
                latestFrameGen = 0L
            }
            frameLock.notifyAll()
        }
        runCatching { socket?.close() }
        wakeAll()
        if (demandChanged) notifyVideoDemand(false)
        if (wasActive) publishStats()
    }

    private fun isCurrent(gen: Long): Boolean = active && generationCounter.get() == gen

    private fun wakeAll() {
        synchronized(wakeLock) { wakeLock.notifyAll() }
        synchronized(frameLock) { frameLock.notifyAll() }
    }

    private fun waitRetry(ms: Long, gen: Long) {
        val deadline = SystemClock.elapsedRealtime() + ms
        synchronized(wakeLock) {
            while (isCurrent(gen)) {
                val rem = deadline - SystemClock.elapsedRealtime()
                if (rem <= 0L) break
                runCatching { wakeLock.wait(rem) }
            }
        }
    }

    private fun resolveLocalIp(
        targetIp: String,
        preferP2p: Boolean,
        preferredIface: String?
    ): String? {
        if (targetIp.startsWith("127.")) return "127.0.0.1"
        if (!preferP2p && !allowP2pInterfaceFallback) {
            val nonP2p = AndroidNetworkAddress.allInterfaceIPv4()
                .filterNot { it.name.startsWith("p2p", ignoreCase = true) }
            val matched = AndroidNetworkAddress.selectLocalIPv4(
                interfaces = nonP2p,
                targetIp = targetIp,
                preferP2p = false,
                preferredInterfaceName = null
            )
            return matched ?: nonP2p.firstOrNull { it.name.startsWith("wlan", ignoreCase = true) }?.ip
        }
        val resolved = AndroidNetworkAddress.resolveLocalIPv4(
            targetIp = targetIp,
            preferP2p = preferP2p,
            preferredInterfaceName = preferredIface
        )
        if (resolved != null) return resolved
        return AndroidNetworkAddress.wifiIPv4() ?: if (allowP2pInterfaceFallback) AndroidNetworkAddress.p2pIPv4() else null
    }

    private fun runSessionLoop(gen: Long) {
        var attempt = 0
        while (isCurrent(gen)) {
            attempt += 1
            val params = synchronized(stateLock) {
                SessionParams(
                    targetIp = configuredTargetIp,
                    localIp = explicitLocalIp,
                    preferP2p = preferP2pInterface,
                    preferredIface = preferredInterfaceName,
                    allowP2pFallback = allowP2pInterfaceFallback,
                    model = activeModel
                )
            }
            val cfgTarget = params.targetIp
            val model = params.model
            val expLocal = params.localIp
            val preferP2p = params.preferP2p
            val prefIface = params.preferredIface

            val resolvedLocal = expLocal ?: resolveLocalIp(cfgTarget, preferP2p, prefIface)
            if (resolvedLocal.isNullOrBlank()) {
                updateStatus(
                    gen = gen,
                    isConnected = false,
                    statusText = "未检测到车机热点 · 请点首页「一键连接车机热点」…",
                    localIp = "未连接"
                )
                if (attempt == 1 || attempt % 5 == 0) {
                    emitLog("突破者投屏等待 Wi-Fi 就绪：未找到活跃 Wi-Fi IPv4，请点首页「一键连接车机热点」，或先手动连接 CARLINK-xxxxxx")
                }
                waitRetry(2000L, gen)
                continue
            }

            updateStatus(
                gen = gen,
                isConnected = false,
                statusText = if (attempt == 1) "正在连接${model.shortActionTitle}…" else "正在重新连接突破者车机（第 $attempt 次）…",
                localIp = resolvedLocal
            )

            val localIsP2p = preferP2p || AndroidNetworkAddress.allInterfaceIPv4().any {
                it.ip == resolvedLocal && it.name.startsWith("p2p", ignoreCase = true)
            }
            val network = if (!cfgTarget.startsWith("127.")) {
                AndroidNetworkAddress.findNetworkForTarget(
                    context = appContext,
                    preferredInterfaceName = prefIface,
                    targetIp = cfgTarget,
                    preferP2p = localIsP2p,
                    resolvedLocalIp = resolvedLocal
                ) ?: if (localIsP2p) null else AndroidNetworkAddress.findWifiNetwork(appContext)
            } else {
                null
            }

            var socket: Socket? = null
            try {
                socket = openSocket(resolvedLocal, network, cfgTarget)
                synchronized(stateLock) {
                    if (!isCurrent(gen)) return
                    activeSocket = socket
                }
                attempt = 0
                streamSession(socket, resolvedLocal, model, gen)
            } catch (t: Throwable) {
                if (!isCurrent(gen)) return
                val msg = t.message ?: t.javaClass.simpleName
                emitLog("突破者投屏会话中断：$msg")
                updateStatus(
                    gen = gen,
                    isConnected = false,
                    statusText = "突破者未就绪：$msg",
                    localIp = resolvedLocal
                )
                waitRetry(2000L, gen)
            } finally {
                runCatching { socket?.close() }
                synchronized(stateLock) {
                    if (activeSocket === socket) activeSocket = null
                }
            }
        }
    }

    private fun openSocket(localIp: String, network: Network?, remoteIp: String): Socket {
        val s = Socket()
        return try {
            if (network != null && !remoteIp.startsWith("127.")) {
                network.bindSocket(s)
            }
            s.bind(InetSocketAddress(InetAddress.getByName(localIp), 0))
            s.tcpNoDelay = true
            s.connect(InetSocketAddress(InetAddress.getByName(remoteIp), TupoozProtocol.PORT), 4000)
            s.soTimeout = 0
            s
        } catch (t: Throwable) {
            runCatching { s.close() }
            throw t
        }
    }

    private fun streamSession(
        socket: Socket,
        localIp: String,
        model: NinebotDashboardModel,
        gen: Long
    ) {
        val output = socket.getOutputStream()
        val input = socket.getInputStream()
        configSentOnce = false
        configResendRequested = false
        var seq = 0
        val nextSeq = { seq += 1; seq }

        fun writeMsg(bytes: ByteArray) {
            synchronized(writeLock) {
                output.write(bytes)
                output.flush()
            }
        }

        writeMsg(TupoozProtocol.hello(nextSeq()))
        val now = Calendar.getInstance()
        writeMsg(
            TupoozProtocol.timeSync(
                seq = nextSeq(),
                year = now.get(Calendar.YEAR),
                month = now.get(Calendar.MONTH) + 1,
                day = now.get(Calendar.DAY_OF_MONTH),
                hour = now.get(Calendar.HOUR_OF_DAY),
                minute = now.get(Calendar.MINUTE),
                second = now.get(Calendar.SECOND)
            )
        )
        emitLog("突破者协议握手已发送：hello + 时间同步 -> ${socket.remoteSocketAddress}")

        val sessionGen = synchronized(frameLock) {
            if (activeFrameOwnerGen != gen) return
            frameSessionSeq += 1L
            activeFrameSessionGen = frameSessionSeq
            hasFrame = false
            latestFrameGen = 0L
            frameSessionSeq
        }
        synchronized(stateLock) {
            if (isCurrent(gen)) {
                currentStats = currentStats.copy(
                    isConnected = true,
                    targetIP = socket.inetAddress?.hostAddress ?: configuredTargetIp,
                    localIP = localIp,
                    statusText = "突破者已连接 (${model.width}×${model.height}) · 准备推流"
                )
            }
        }
        publishStats()

        // Drain inbound messages (capability banner, config ack, 1 Hz ticks) so the socket never stalls.
        val reader = Thread({ drainInput(input, gen) }, "NinebotDash-Tupooz-rx-$gen").apply {
            isDaemon = true
            start()
        }

        val demandActivated = synchronized(stateLock) {
            if (isCurrent(gen) && !acceptsFrames) {
                acceptsFrames = true
                true
            } else false
        }
        if (demandActivated) notifyVideoDemand(true)

        val sessionStartNs = SystemClock.elapsedRealtimeNanos()
        var nextHeartbeatMs = SystemClock.elapsedRealtime() + 1000L
        var lastSentTsMs = -1
        var nextFrameDeadlineNs = sessionStartNs
        var statsWindowStartSec = uptimeSec()
        var windowFrames = 0L
        var windowBytes = 0L
        var lastSummaryLogSec = statsWindowStartSec
        var lastKeyframeSec = Double.NEGATIVE_INFINITY
        var sentFirstFrame = false
        var lastConfig: ByteArray? = null
        var configSentCount = 0
        var secondConfigDueMs = Long.MAX_VALUE
        var encoder: AndroidH264Encoder? = null
        var sessionEncodeBitmap: Bitmap? = null
        var sessionEncodeCanvas: Canvas? = null

        try {
            while (isCurrent(gen)) {
                val nowMs = SystemClock.elapsedRealtime()
                if (nowMs >= nextHeartbeatMs) {
                    writeMsg(TupoozProtocol.heartbeat(nextSeq()))
                    nextHeartbeatMs = nowMs + 1000L
                }

                val cfg = lastConfig
                if (cfg != null && configSentCount == 1 &&
                    (configResendRequested || nowMs >= secondConfigDueMs)
                ) {
                    writeMsg(TupoozProtocol.config(nextSeq(), cfg))
                    configSentCount = 2
                    configResendRequested = false
                    emitLog("突破者 SPS/PPS 配置已复送（车机请求配置确认）")
                }

                val nowNs = SystemClock.elapsedRealtimeNanos()
                if (nowNs < nextFrameDeadlineNs) {
                    val sleepMs = min((nextFrameDeadlineNs - nowNs) / 1_000_000L, 20L)
                    if (sleepMs > 0) Thread.sleep(sleepMs) else Thread.yield()
                    continue
                }

                val frameBitmap = waitAndSnapshotLatestBitmap(gen, sessionGen) { w, h ->
                    val existing = sessionEncodeBitmap
                    if (existing != null && existing.width == w && existing.height == h) {
                        existing to sessionEncodeCanvas!!
                    } else {
                        val created = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                        val canvas = Canvas(created)
                        sessionEncodeBitmap = created
                        sessionEncodeCanvas = canvas
                        created to canvas
                    }
                } ?: continue
                if (!isCurrent(gen)) break

                val nowSec = uptimeSec()
                val (curFps, curOverride, needsRebuild) = synchronized(stateLock) {
                    val rb = encoderNeedsRebuild
                    encoderNeedsRebuild = false
                    Triple(targetFps, bitrateOverride, rb)
                }
                val intervalNs = (1_000_000_000.0 / max(1, curFps)).toLong().coerceAtLeast(1_000_000L)
                nextFrameDeadlineNs = if (nextFrameDeadlineNs + intervalNs < nowNs - intervalNs) {
                    nowNs + intervalNs
                } else {
                    nextFrameDeadlineNs + intervalNs
                }

                val bps = curOverride ?: model.recommendedBitrate(curFps)
                if (needsRebuild && encoder != null) {
                    runCatching { encoder?.release() }
                    encoder = null
                }
                val forceIdr = !sentFirstFrame || !lastKeyframeSec.isFinite() || (nowSec - lastKeyframeSec) >= 1.0

                var encoded: EncodedH264Frame? = null
                for (attempt in 0 until 6) {
                    if (!isCurrent(gen)) break
                    try {
                        if (encoder == null) {
                            encoder = AndroidH264Encoder(
                                width = model.width,
                                height = model.height,
                                fps = curFps,
                                bitrate = bps,
                                fullRangeColor = true,
                                iFrameIntervalSec = 1,
                                onDiagnostic = { emitLog("突破者编码器：$it") }
                            )
                            emitLog("突破者 H.264 编码器已就绪：${encoder.activeCodecDescription} @ $curFps FPS / ${bps / 1000} kbps")
                            lastKeyframeSec = Double.NEGATIVE_INFINITY
                            synchronized(stateLock) {
                                currentStats = currentStats.copy(activeBitrateKbps = bps / 1000)
                            }
                        }
                        val ptsUs = max(0L, (SystemClock.elapsedRealtimeNanos() - sessionStartNs) / 1000L)
                        val out = encoder!!.encodeBitmap(frameBitmap, ptsUs, forceKeyframe = forceIdr || attempt > 0)
                        if (out != null && out.annexB.size > 4) {
                            encoded = out
                            break
                        }
                        Thread.sleep(8)
                    } catch (t: Throwable) {
                        emitLog("突破者 H.264 编码恢复：${t.message ?: t.javaClass.simpleName}")
                        runCatching { encoder?.release() }
                        encoder = null
                        Thread.sleep(20)
                    }
                }
                if (!isCurrent(gen)) break
                val frameOut = encoded ?: throw IOException("突破者 H.264 编码器未能产出有效帧")

                val nals = TupoozProtocol.splitAnnexB(frameOut.annexB)
                val configBytes = TupoozProtocol.extractSpsPps(frameOut.annexB)
                if (configBytes != null && (lastConfig == null || !configBytes.contentEquals(lastConfig))) {
                    writeMsg(TupoozProtocol.config(nextSeq(), configBytes))
                    lastConfig = configBytes
                    if (configSentCount == 0) {
                        configSentCount = 1
                        configSentOnce = true
                        configResendRequested = false
                        secondConfigDueMs = SystemClock.elapsedRealtime() + 150L
                    }
                    emitLog("突破者 SPS/PPS 配置已发送（${configBytes.size}B）")
                }

                val tsMs = max(lastSentTsMs + 1, ((SystemClock.elapsedRealtimeNanos() - sessionStartNs) / 1_000_000L).toInt())
                lastSentTsMs = tsMs
                var sentBytes = 0L
                var sentMessages = 0
                for (nal in nals) {
                    val type = TupoozProtocol.nalType(nal)
                    if (type == 7 || type == 8 || type == 9) continue
                    val msg = TupoozProtocol.video(nextSeq(), tsMs, nal)
                    writeMsg(msg)
                    sentBytes += msg.size.toLong()
                    sentMessages += 1
                }
                if (sentMessages == 0) continue

                if (frameOut.isKeyframe) lastKeyframeSec = nowSec
                if (!sentFirstFrame) {
                    sentFirstFrame = true
                    emitLog(
                        "突破者首帧 H.264 已发出：${model.width}×${model.height} @ 目标 $curFps FPS，${bps / 1000} kbps，" +
                            "${frameOut.annexB.size}B (keyframe=${frameOut.isKeyframe})"
                    )
                }

                windowFrames += 1L
                windowBytes += sentBytes
                val elapsed = nowSec - statsWindowStartSec
                var summaryLine: String? = null
                synchronized(stateLock) {
                    if (isCurrent(gen)) {
                        var next = currentStats.copy(
                            isConnected = true,
                            framesSent = currentStats.framesSent + 1L,
                            packetsSent = currentStats.packetsSent + sentMessages.toLong(),
                            bytesSent = currentStats.bytesSent + sentBytes,
                            activeBitrateKbps = bps / 1000,
                            statusText = "突破者 ${model.width}×${model.height} · 正在推流 ($curFps FPS)"
                        )
                        if (elapsed >= 1.0) {
                            val fpsVal = windowFrames.toDouble() / elapsed
                            val kbpsVal = (windowBytes.toDouble() * 8.0 / 1000.0) / elapsed
                            next = next.copy(currentFps = fpsVal, currentKbps = kbpsVal, currentRttMs = 0.0)
                            statsWindowStartSec = nowSec
                            windowFrames = 0L
                            windowBytes = 0L
                            if (nowSec - lastSummaryLogSec >= 30.0) {
                                lastSummaryLogSec = nowSec
                                summaryLine = String.format(
                                    Locale.US,
                                    "推流统计[突破者 M12 Pro]：%.1f / %d FPS | %.0f kbps (目标%dk) | 累计 %d 帧 (%d KB)",
                                    fpsVal, curFps, kbpsVal, next.activeBitrateKbps, next.framesSent, next.bytesSent / 1024L
                                )
                            }
                        }
                        currentStats = next
                    }
                }
                summaryLine?.let { emitLog(it) }
                publishStats()
            }
        } finally {
            runCatching { encoder?.release() }
            runCatching { socket.close() }
            runCatching { reader.interrupt() }
            synchronized(frameLock) {
                if (activeFrameSessionGen == sessionGen) activeFrameSessionGen = 0L
                if (latestFrameGen == sessionGen) {
                    hasFrame = false
                    latestFrameGen = 0L
                }
                frameLock.notifyAll()
            }
            val demandCleared = synchronized(stateLock) {
                if (generationCounter.get() == gen && acceptsFrames) {
                    acceptsFrames = false
                    true
                } else false
            }
            if (demandCleared) notifyVideoDemand(false)
        }
    }

    private fun drainInput(input: InputStream, gen: Long) {
        val buffer = ByteArray(8192)
        var pending = ByteArrayOutputStream()
        try {
            while (isCurrent(gen)) {
                val n = input.read(buffer)
                if (n < 0) break
                if (n == 0) continue
                pending.write(buffer, 0, n)
                var data = pending.toByteArray()
                var offset = 0
                while (true) {
                    val msg = TupoozProtocol.decode(data, offset, data.size - offset) ?: break
                    offset += TupoozProtocol.HEADER_SIZE + msg.payload.size
                    when {
                        msg.a == TupoozProtocol.FAMILY_LINK && msg.c == TupoozProtocol.CMD_DEVICE_INFO -> {
                            val caps = (0 until msg.payload.size / 4).map { i ->
                                val o = i * 4
                                ((msg.payload[o].toInt() and 0xFF) shl 24) or
                                    ((msg.payload[o + 1].toInt() and 0xFF) shl 16) or
                                    ((msg.payload[o + 2].toInt() and 0xFF) shl 8) or
                                    (msg.payload[o + 3].toInt() and 0xFF)
                            }
                            emitLog("突破者车机能力上报：$caps")
                            if (configSentOnce && !configResendRequested) {
                                configResendRequested = true
                            }
                        }
                        msg.a == TupoozProtocol.FAMILY_LINK && msg.c == TupoozProtocol.CMD_CONFIG_ACK -> {
                            emitLog("突破者车机已确认 SPS/PPS 配置")
                        }
                    }
                }
                if (offset > 0) {
                    data = data.copyOfRange(offset, data.size)
                    pending = ByteArrayOutputStream()
                    pending.write(data)
                }
            }
        } catch (_: Throwable) {
            // Socket closed or reset; session loop handles reconnect.
        }
    }

    private fun waitAndSnapshotLatestBitmap(
        gen: Long,
        sessionGen: Long,
        acquireSessionBuffer: (width: Int, height: Int) -> Pair<Bitmap, Canvas>
    ): Bitmap? {
        val deadlineMs = SystemClock.elapsedRealtime() + 1500L
        while (isCurrent(gen) && SystemClock.elapsedRealtime() < deadlineMs) {
            synchronized(frameLock) {
                val sb = stagingBitmap
                if (hasFrame && latestFrameGen == sessionGen && sb != null) {
                    val (eb, canvas) = acquireSessionBuffer(sb.width, sb.height)
                    canvas.drawBitmap(sb, 0f, 0f, null)
                    return eb
                }
                val waitMs = min(100L, max(1L, deadlineMs - SystemClock.elapsedRealtime()))
                runCatching { frameLock.wait(waitMs) }
                val sbAfter = stagingBitmap
                if (isCurrent(gen) && hasFrame && latestFrameGen == sessionGen && sbAfter != null) {
                    val (eb, canvas) = acquireSessionBuffer(sbAfter.width, sbAfter.height)
                    canvas.drawBitmap(sbAfter, 0f, 0f, null)
                    return eb
                }
            }
        }
        return null
    }

    private fun updateStatus(
        gen: Long,
        isConnected: Boolean,
        statusText: String,
        localIp: String
    ) {
        var demandCleared = false
        val changed = synchronized(stateLock) {
            if (!isCurrent(gen)) return@synchronized false
            if (!isConnected && acceptsFrames) {
                acceptsFrames = false
                demandCleared = true
            }
            currentStats = currentStats.copy(
                isConnected = isConnected,
                statusText = statusText,
                localIP = localIp,
                currentFps = if (isConnected) currentStats.currentFps else 0.0,
                currentKbps = if (isConnected) currentStats.currentKbps else 0.0
            )
            true
        }
        if (demandCleared) notifyVideoDemand(false)
        if (changed) publishStats()
    }

    private fun notifyVideoDemand(accepts: Boolean) {
        mainHandler.post { onVideoDemandChanged?.invoke(accepts) }
    }

    private fun publishStats() {
        val snap = stats
        mainHandler.post { onStats?.invoke(snap) }
    }

    private fun emitLog(msg: String) {
        mainHandler.post { onLog?.invoke(msg) }
    }

    private fun uptimeSec(): Double = SystemClock.elapsedRealtimeNanos() / 1_000_000_000.0

    private data class SessionParams(
        val targetIp: String,
        val localIp: String?,
        val preferP2p: Boolean,
        val preferredIface: String?,
        val allowP2pFallback: Boolean,
        val model: NinebotDashboardModel
    )
}
