// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.stream

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import com.zyfzsi.ninebotdash.core.stream.AnnexBHelper
import com.zyfzsi.ninebotdash.core.stream.NinebotCongestionGovernor
import com.zyfzsi.ninebotdash.core.stream.NinebotDashboardModel
import com.zyfzsi.ninebotdash.core.stream.NinebotHeartbeatPacer
import com.zyfzsi.ninebotdash.core.stream.NinebotJPEGPacketizer
import com.zyfzsi.ninebotdash.core.stream.NinebotKCP
import com.zyfzsi.ninebotdash.core.stream.NinebotPacketizer
import com.zyfzsi.ninebotdash.core.stream.NinebotStreamStats
import com.zyfzsi.ninebotdash.core.stream.NinebotTransportCodec
import java.io.ByteArrayOutputStream
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit
import java.util.concurrent.locks.LockSupport
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Android multi-screen Ninebot dashboard streamer (5" H.264/UDP, 4.3" JPEG/UDP, 7" H.264/KCP-UDP)
 * + UDP 5013 event-driven heartbeat/RTCP feedback.
 *
 * Mirrors iOS `NinebotStreamer.swift` 1:1 while adding Android Wi-Fi `Network.bindSocket` and
 * Wi-Fi Direct (`p2p*`) interface affinity.
 */
class AndroidNinebotStreamer(private val appContext: Context) {

    companion object {
        const val WIDTH = 848
        const val HEIGHT = 480

        fun recommendedBitrate(
            fps: Int,
            model: NinebotDashboardModel = NinebotDashboardModel.FIVE_INCH
        ): Int = model.recommendedBitrate(fps)

        /** 4.3-inch JPEG/RTP dashboard heartbeat validity window (aligned with CarWithin PR #78). */
        const val JPEG_REPLY_TIMEOUT_SEC: Double = 4.0

        /** Startup grace window during which 5-inch H.264/UDP may send initial frames before the first 5013 reply. */
        const val FIVE_INCH_STARTUP_GRACE_SEC: Double = 5.0

        /** 5-inch H.264/UDP video-pause heartbeat silence tolerance (6.0s avoids transient jitter pauses). */
        const val FIVE_INCH_VIDEO_SILENCE_PAUSE_SEC: Double = 6.0

        /** 7-inch KCP initial unacked probe window before pausing video demand until peer ACK arrives. */
        const val SEVEN_INCH_KCP_UNACKED_GRACE_SEC: Double = 2.0

        /** Pure decision function governing whether the streamer currently needs rendered video frames. */
        fun shouldAcceptVideoFrame(
            active: Boolean,
            codec: NinebotTransportCodec,
            awaitingLink: Boolean,
            unsupportedDashboardDetected: Boolean,
            isConnected: Boolean,
            portConflictDetected: Boolean,
            powerSavingEnabled: Boolean,
            elapsedSinceStartSec: Double,
            hasKcpSession: Boolean,
            zeehoConnected: Boolean = false,
            tupoozConnected: Boolean = false,
            hasVideoSocket: Boolean = true,
            inFiveInchGraceWindow: Boolean? = null,
            kcpAcknowledged: Boolean = true,
            kcpElapsedSec: Double = 0.0
        ): Boolean {
            if (!active || awaitingLink || unsupportedDashboardDetected) return false
            return when (codec) {
                NinebotTransportCodec.H264_ZEEHO_TCP -> zeehoConnected
                NinebotTransportCodec.H264_TUPOOZ_TCP -> tupoozConnected
                NinebotTransportCodec.JPEG_UDP -> hasVideoSocket && isConnected
                NinebotTransportCodec.H264_KCP ->
                    hasVideoSocket && hasKcpSession && (kcpAcknowledged || (kcpElapsedSec >= 0.0 && kcpElapsedSec < SEVEN_INCH_KCP_UNACKED_GRACE_SEC))
                NinebotTransportCodec.H264_UDP -> {
                    if (!hasVideoSocket) false
                    else if (!powerSavingEnabled) true
                    else if (isConnected || portConflictDetected) true
                    else inFiveInchGraceWindow ?: (elapsedSinceStartSec >= 0.0 && elapsedSinceStartSec < FIVE_INCH_STARTUP_GRACE_SEC)
                }
            }
        }

        /**
         * Stepped cooldown for proactive UDP socket recovery during prolonged silence:
         * - Startup handshake (<15s without first reply): 2.0s
         * - First 3 recoveries: 6.0s (matches existing fast recovery for transient hiccups)
         * - 4th recovery: 15.0s
         * - 5th+ recoveries: 30.0s (resets immediately on heartbeat reply, local IP change, or route switch)
         */
        fun recoveryCooldownSec(inStartupHandshake: Boolean, consecutiveNoReplyRecoveries: Int): Double {
            if (inStartupHandshake) return 2.0
            return when {
                consecutiveNoReplyRecoveries < 3 -> 6.0
                consecutiveNoReplyRecoveries == 3 -> 15.0
                else -> 30.0
            }
        }

        /**
         * Validates that a 4.3-inch UDP 5013 reply matches a recent, unconsumed probe sent in the current
         * session and is not older than an already accepted reply (prevents duplicate/stale replays from
         * opening the video gate or prolonging a timed-out session).
         */
        fun isValidFourThreeHeartbeatReply(
            sentAt: Double?,
            lastAcceptedSentAt: Double,
            now: Double
        ): Boolean {
            if (sentAt == null || !sentAt.isFinite()) return false
            return sentAt >= lastAcceptedSentAt && (now - sentAt) < JPEG_REPLY_TIMEOUT_SEC
        }

        /**
         * Returns true only when the 4.3-inch dashboard has acknowledged a recent 5013 heartbeat within
         * [JPEG_REPLY_TIMEOUT_SEC] and no model mismatch has been detected.
         */
        fun canSendFourThreeJpegFrame(
            lastHeartbeatReply: Double?,
            now: Double,
            unsupportedDashboardDetected: Boolean
        ): Boolean {
            if (unsupportedDashboardDetected || lastHeartbeatReply == null) return false
            return (now - lastHeartbeatReply) < JPEG_REPLY_TIMEOUT_SEC
        }

        /** Sends the 72-byte 4.3-inch RTCP SR+BYE teardown packet only when a live heartbeat session is active. */
        fun shouldSendFourThreeBye(
            lastHeartbeatReply: Double?,
            now: Double
        ): Boolean {
            if (lastHeartbeatReply == null) return false
            return (now - lastHeartbeatReply) < JPEG_REPLY_TIMEOUT_SEC
        }
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor { r ->
        Thread(r, "NinebotDash-Streamer").apply { isDaemon = true }
    }
    private val scheduler = Executors.newSingleThreadScheduledExecutor { r ->
        Thread(r, "NinebotDash-Heartbeat").apply { isDaemon = true }
    }

    private val lock = Any()
    private val packetizer = NinebotPacketizer()
    private var jpegPacketizer = NinebotJPEGPacketizer()
    private val congestionGovernor = NinebotCongestionGovernor(baseBitrate = 900_000)
    private val heartbeatPacer = NinebotHeartbeatPacer()

    private var videoSocket: NinebotUdpSocket? = null
    private var controlSocket: NinebotUdpSocket? = null
    private var heartbeatTask: ScheduledFuture<*>? = null
    private var kcpTask: ScheduledFuture<*>? = null
    private var kcpSession: NinebotKCP? = null
    private var kcpAcknowledged = false
    private var kcpSessionStartedAt: Double = Double.NEGATIVE_INFINITY
    private var kcpFirstFrameEnqueuedAt: Double? = null
    private var kcpLastProbeWindowAt: Double = Double.NEGATIVE_INFINITY
    private var kcpRapidResyncWindowStart: Double = Double.NEGATIVE_INFINITY
    private var kcpRapidResyncCount: Int = 0
    private var lastKcpConcurrentWarnTime: Double = Double.NEGATIVE_INFINITY
    private var encoder: AndroidH264Encoder? = null

    private var active = false
    private var isProcessingFrame = false
    // Reusable staging/encoding/JPEG bitmaps without per-frame heap allocation
    private var stagingBitmap: Bitmap? = null
    private var stagingCanvas: Canvas? = null
    private var encodeBitmap: Bitmap? = null
    private var encodeCanvas: Canvas? = null
    private var jpegScaledBitmap: Bitmap? = null
    private var jpegScaledCanvas: Canvas? = null
    private val jpegScalePaint = Paint(Paint.FILTER_BITMAP_FLAG)
    private val jpegSrcRect = Rect()
    private val jpegDstRectF = RectF()
    private val jpegOutStream = ByteArrayOutputStream(32_768)
    private var hasPendingFrame = false

    private var droppedStaleFrames: Long = 0
    private var skippedCongestionFrames: Long = 0
    private var dashboardLossReports: Long = 0
    private var startedAtSec: Double = 0.0
    private var heartbeatCounter: Long = 0L
    private val heartbeatSentAt = LinkedHashMap<Long, Double>()
    private var lastHeartbeatReply: Double? = null
    private var lastAcceptedJpegHeartbeatSentAt: Double = Double.NEGATIVE_INFINITY
    private var smoothedRttMs: Double = 0.0
    private var windowPeakRttMs: Double = 0.0
    private var lastKeyframeTime: Double = Double.NEGATIVE_INFINITY
    private var framesSinceLastKeyframe: Int = 0
    private var pendingLossRecoveryIDR: Boolean = false
    private var lastJpegSendTime: Double = Double.NEGATIVE_INFINITY
    private var lastJpegBackoffUntil: Double = Double.NEGATIVE_INFINITY
    private var lastJpegTimestampMs: Long = 0L
    private var lastEncoderErrorTime: Double = Double.NEGATIVE_INFINITY
    private var lastEncoderErrorLogTime: Double = Double.NEGATIVE_INFINITY
    private var consecutiveEncoderErrors: Int = 0
    private var encoderProducedFrame: Boolean = false
    private val failedEncoderCandidateKeys = LinkedHashSet<String>()
    private val candidateCrashCounts = HashMap<String, Int>()
    private val encoderStallTracker = H264CodecSelectionPolicy.EncoderStallTracker()
    private var encoderCreatedAtUptime: Double = Double.NEGATIVE_INFINITY
    private var lastMtkBitrateRebuildUptime: Double = Double.NEGATIVE_INFINITY
    private var consecutiveMtkOvershootSeconds: Int = 0
    private var mtkVbrScaleStep: Int = 0

    private var activeModel: NinebotDashboardModel = NinebotDashboardModel.FIVE_INCH
    private var targetFps: Int = 15
    private var baseBitrate: Int = 900_000
    private var activeBitrate: Int = 900_000
    private var activeTargetIP: String = "192.168.1.1"
    private var explicitLocalIP: String? = null
    private var activePreferP2p: Boolean = false
    private var activePreferredInterfaceName: String? = null
    private var activeVideoPort: Int = NinebotPacketizer.VIDEO_PORT
    private var activeControlPort: Int = NinebotPacketizer.CONTROL_PORT

    private var statsWindowStart: Double = 0.0
    private var windowFrames: Long = 0
    private var windowBytes: Long = 0
    private var lastSummaryLogTime: Double = 0.0
    private var lastTransientErrorLogTime: Double = Double.NEGATIVE_INFINITY
    private var lastNonTransientErrorLogTime: Double = Double.NEGATIVE_INFINITY
    private var lastLossLogTime: Double = Double.NEGATIVE_INFINITY
    private var lastUnknownControlLogTime: Double = Double.NEGATIVE_INFINITY
    private var lastUnsupportedLogTime: Double = Double.NEGATIVE_INFINITY
    private var unknownControlLogCount: Int = 0
    private var unsupportedDashboardDetected = false
    private var unsupportedDashboardMessage: String? = null
    private var suggestedDashboardModel: NinebotDashboardModel? = null
    private var consecutiveLinkErrors: Int = 0
    private var lastSocketRecoveryTime: Double = Double.NEGATIVE_INFINITY
    private var socketRecoveryCount: Int = 0
    private var p2pGroupFormed: Boolean = true
    private var awaitingP2pLink: Boolean = false
    private var lastP2pWaitProbeTime: Double = Double.NEGATIVE_INFINITY
    private var lastP2pMissingNotifyTime: Double = Double.NEGATIVE_INFINITY
    private var consecutiveNoReplyRecoveries: Int = 0
    private var lastSubnetMismatchLogTime: Double = Double.NEGATIVE_INFINITY
    private var loggedFirstFrame = false
    private var loggedNoReplyHint = false

    private var currentStats = NinebotStreamStats()
    private val zeehoStreamer = AndroidZeehoStreamer(appContext)
    private val tupoozStreamer = AndroidTupoozStreamer(appContext)
    @Volatile private var usingZeeho = false
    @Volatile private var usingTupooz = false
    @Volatile private var powerSavingEnabled = true
    @Volatile private var acceptsFrames = false
    private var loggedFiveInchPowerPause = false
    private var fiveInchGraceUntil: Double = Double.NEGATIVE_INFINITY
    private var startGeneration: Long = 0L

    var onStats: ((NinebotStreamStats) -> Unit)? = null
    var onLog: ((String) -> Unit)? = null
    var onVideoDemandChanged: ((Boolean) -> Unit)? = null
    var onFatalStartFailure: ((Long, String) -> Unit)? = null
    var onP2pLinkMissing: (() -> Unit)? = null

    init {
        zeehoStreamer.onStats = { stats ->
            val forward = synchronized(lock) {
                if (!usingZeeho) {
                    false
                } else {
                    currentStats = stats
                    true
                }
            }
            if (forward) {
                onStats?.invoke(stats)
            }
        }
        zeehoStreamer.onLog = { msg ->
            onLog?.invoke(msg)
        }
        zeehoStreamer.onVideoDemandChanged = { accepts ->
            if (usingZeeho) {
                onVideoDemandChanged?.invoke(accepts)
            }
        }
        tupoozStreamer.onStats = { stats ->
            val forward = synchronized(lock) {
                if (!usingTupooz) {
                    false
                } else {
                    currentStats = stats
                    true
                }
            }
            if (forward) {
                onStats?.invoke(stats)
            }
        }
        tupoozStreamer.onLog = { msg ->
            onLog?.invoke(msg)
        }
        tupoozStreamer.onVideoDemandChanged = { accepts ->
            if (usingTupooz) {
                onVideoDemandChanged?.invoke(accepts)
            }
        }
    }

    val stats: NinebotStreamStats
        get() = when {
            usingZeeho -> zeehoStreamer.stats
            usingTupooz -> tupoozStreamer.stats
            else -> synchronized(lock) { currentStats.copy(droppedStaleFrames = droppedStaleFrames) }
        }

    /** True only while this streamer is actively able to encode & transmit frames to the dashboard. */
    val acceptsVideoFrames: Boolean
        get() = when {
            usingZeeho -> zeehoStreamer.acceptsVideoFrames
            usingTupooz -> tupoozStreamer.acceptsVideoFrames
            else -> acceptsFrames
        }

    fun notifyExternalWakeTrigger() {
        worker.execute {
            if (!synchronized(lock) { active && !usingZeeho }) return@execute
            val now = uptimeSec()
            fiveInchGraceUntil = max(fiveInchGraceUntil, now + 4.0)
            lastKeyframeTime = Double.NEGATIVE_INFINITY
            framesSinceLastKeyframe = 0
            syncVideoDemandOnWorker(now)
        }
    }

    fun setPowerSavingEnabled(enabled: Boolean) {
        if (powerSavingEnabled == enabled) return
        powerSavingEnabled = enabled
        worker.execute { syncVideoDemandOnWorker(uptimeSec()) }
    }

    fun start(
        targetIP: String = "192.168.1.1",
        localIP: String? = null,
        preferP2pInterface: Boolean = false,
        preferredInterfaceName: String? = null,
        allowP2pInterfaceFallback: Boolean = true,
        model: NinebotDashboardModel = NinebotDashboardModel.FIVE_INCH,
        fps: Int = 15,
        bitrate: Int? = null,
        videoPort: Int = NinebotPacketizer.VIDEO_PORT,
        controlPort: Int = NinebotPacketizer.CONTROL_PORT,
        sessionGeneration: Long? = null
    ): Long {
        val clampedFps = fps.coerceIn(8, model.maxFps)
        if (model.codec == NinebotTransportCodec.H264_ZEEHO_TCP ||
            model.codec == NinebotTransportCodec.H264_TUPOOZ_TCP
        ) {
            val isTupooz = model.codec == NinebotTransportCodec.H264_TUPOOZ_TCP
            val (myGen, hadNinebotDemand) = synchronized(lock) {
                startGeneration += 1L
                active = false
                val prev = acceptsFrames
                acceptsFrames = false
                usingZeeho = !isTupooz
                usingTupooz = isTupooz
                startGeneration to prev
            }
            if (hadNinebotDemand) notifyVideoDemand(false)
            worker.execute { stopOnWorker(publishFinalStats = false) }
            if (isTupooz) {
                zeehoStreamer.stop()
                tupoozStreamer.start(
                    targetIP = targetIP.ifBlank { model.defaultIp },
                    localIP = localIP,
                    preferP2pInterface = preferP2pInterface,
                    preferredInterfaceName = preferredInterfaceName,
                    allowP2pInterfaceFallback = allowP2pInterfaceFallback,
                    model = model,
                    fps = clampedFps,
                    bitrate = bitrate
                )
            } else {
                tupoozStreamer.stop()
                zeehoStreamer.start(
                    targetIP = targetIP,
                    localIP = localIP,
                    preferP2pInterface = preferP2pInterface,
                    preferredInterfaceName = preferredInterfaceName,
                    allowP2pInterfaceFallback = allowP2pInterfaceFallback,
                    model = model,
                    fps = clampedFps,
                    bitrate = bitrate
                )
            }
            return sessionGeneration ?: myGen
        }

        val resolvedBitrate = bitrate ?: model.recommendedBitrate(clampedFps)
        val (myGen, wasZeeho, wasTupooz) = synchronized(lock) {
            startGeneration += 1L
            active = false
            val prev = usingZeeho
            val prevTupooz = usingTupooz
            usingZeeho = false
            usingTupooz = false
            Triple(startGeneration, prev, prevTupooz)
        }
        val callbackGen = sessionGeneration ?: myGen
        if (wasZeeho) {
            zeehoStreamer.stop()
        }
        if (wasTupooz) {
            tupoozStreamer.stop()
        }
        worker.execute {
            if (!synchronized(lock) { startGeneration == myGen }) return@execute
            stopOnWorker(publishFinalStats = false)
            startOnWorker(
                expectedGen = myGen,
                callbackGen = callbackGen,
                targetIP = targetIP,
                localIP = localIP,
                preferP2pInterface = preferP2pInterface,
                preferredInterfaceName = preferredInterfaceName,
                model = model,
                fps = clampedFps,
                bitrate = resolvedBitrate,
                videoPort = videoPort,
                controlPort = controlPort
            )
        }
        return callbackGen
    }

    /**
     * Rebuilds sockets without sending BYE, attempting to reclaim exclusive ports
     * after the official app releases them or when local routing changes.
     */
    fun retryExclusivePortRebind() {
        if (usingZeeho) {
            zeehoStreamer.retryNow()
            return
        }
        if (usingTupooz) {
            tupoozStreamer.retryNow()
            return
        }
        worker.execute {
            if (!synchronized(lock) { active }) return@execute
            attemptSocketRecoveryOnWorker(
                reason = "用户手动触发抢回 5012/5013 端口",
                now = uptimeSec(),
                force = true,
                bypassDebounce = false
            )
        }
    }

    /**
     * Syncs OS Wi-Fi Direct group state so the streamer can enter low-power standby when BOTH
     * `WifiP2pManager` and the kernel confirm no P2P/same-subnet interface is available, instead
     * of falling back to an unrelated ordinary Wi-Fi (`wlan0`) interface.
     */
    fun setP2pGroupFormed(formed: Boolean) {
        worker.execute {
            val prev = p2pGroupFormed
            p2pGroupFormed = formed
            if (!synchronized(lock) { active } || !activePreferP2p) return@execute
            val now = uptimeSec()
            if (!formed) {
                val localIp = explicitLocalIP ?: AndroidNetworkAddress.resolveLocalIPv4(
                    targetIp = activeTargetIP,
                    preferP2p = true,
                    preferredInterfaceName = activePreferredInterfaceName
                )
                if (localIp == null) {
                    enterAwaitingP2pLinkOnWorker(reason = "Wi-Fi Direct 组网已断开", now = now)
                }
            } else if (awaitingP2pLink || !prev) {
                val isHealthy = !awaitingP2pLink &&
                    videoSocket != null &&
                    controlSocket != null &&
                    lastHeartbeatReply != null &&
                    (now - lastHeartbeatReply!!) < 4.0
                if (!isHealthy) {
                    attemptSocketRecoveryOnWorker(
                        reason = "Wi-Fi Direct 组网已恢复",
                        now = now,
                        force = true,
                        bypassDebounce = true
                    )
                }
            }
        }
    }

    /**
     * Seamlessly switches the active target IP / interface affinity (e.g. Manual AP <-> Wi-Fi Direct)
     * while streaming, rebuilding sockets WITHOUT sending BYE so the dashboard stays in projection mode.
     * When [forceReconnectIfDisconnected] is true, an unchanged P2P route will still trigger an immediate
     * rebuild if the stream is currently waiting/disconnected, while leaving a healthy stream untouched.
     */
    fun updateRoute(
        targetIP: String,
        preferP2pInterface: Boolean,
        preferredInterfaceName: String?,
        forceReconnectIfDisconnected: Boolean = false,
        allowP2pInterfaceFallback: Boolean = true
    ) {
        val cleaned = targetIP.trim()
        if (usingZeeho) {
            zeehoStreamer.updateRoute(cleaned, preferP2pInterface, preferredInterfaceName, allowP2pInterfaceFallback)
            return
        }
        if (usingTupooz) {
            tupoozStreamer.updateRoute(cleaned, preferP2pInterface, preferredInterfaceName, allowP2pInterfaceFallback)
            return
        }
        if (cleaned.isEmpty()) return
        worker.execute {
            if (!synchronized(lock) { active }) return@execute
            val now = uptimeSec()
            if (preferP2pInterface && forceReconnectIfDisconnected) {
                p2pGroupFormed = true
            }
            val unchanged = activeTargetIP == cleaned &&
                activePreferP2p == preferP2pInterface &&
                activePreferredInterfaceName == preferredInterfaceName
            val isHealthy = !awaitingP2pLink &&
                videoSocket != null &&
                controlSocket != null &&
                lastHeartbeatReply != null &&
                (now - lastHeartbeatReply!!) < 4.0
            if (unchanged && (!forceReconnectIfDisconnected || isHealthy)) return@execute

            activeTargetIP = cleaned
            activePreferP2p = preferP2pInterface
            activePreferredInterfaceName = preferredInterfaceName
            if (!preferP2pInterface) {
                awaitingP2pLink = false
            }
            consecutiveNoReplyRecoveries = 0
            synchronized(lock) {
                currentStats = currentStats.copy(targetIP = cleaned)
            }
            val linkTag = if (preferP2pInterface) "Wi-Fi Direct/${preferredInterfaceName ?: "p2p"}" else "Wi-Fi AP"
            val reason = if (unchanged) {
                "Wi-Fi Direct 已重新就绪 ($linkTag -> $cleaned)"
            } else {
                "切换投屏连接模式 ($linkTag -> $cleaned)"
            }
            attemptSocketRecoveryOnWorker(
                reason = reason,
                now = now,
                force = true,
                bypassDebounce = true
            )
        }
    }

    fun updateFps(fps: Int, bitrate: Int? = null) {
        if (usingZeeho) {
            zeehoStreamer.updateFps(fps, bitrate)
            return
        }
        if (usingTupooz) {
            tupoozStreamer.updateFps(fps, bitrate)
            return
        }
        worker.execute {
            val clampedFps = fps.coerceIn(8, activeModel.maxFps)
            val resolvedBitrate = bitrate ?: activeModel.recommendedBitrate(clampedFps)
            if (targetFps == clampedFps && baseBitrate == resolvedBitrate) return@execute
            targetFps = clampedFps
            baseBitrate = resolvedBitrate
            if (activeModel.codec != NinebotTransportCodec.JPEG_UDP) {
                congestionGovernor.reset(newBase = resolvedBitrate.coerceAtLeast(450_000))
                activeBitrate = congestionGovernor.effectiveBitrate
            } else {
                activeBitrate = 0
            }
            synchronized(lock) {
                currentStats = currentStats.copy(
                    congestionLevel = 0,
                    activeBitrateKbps = activeBitrate / 1000
                )
            }
            if (encoder != null) {
                encoder?.release()
                encoder = null
                lastKeyframeTime = Double.NEGATIVE_INFINITY
                framesSinceLastKeyframe = 0
                pendingLossRecoveryIDR = false
                consecutiveEncoderErrors = 0
                encoderProducedFrame = false
                encoderStallTracker.reset()
                consecutiveMtkOvershootSeconds = 0
                mtkVbrScaleStep = 0
                emitLog("推流参数已实时更新：$clampedFps FPS，${resolvedBitrate / 1000} kbps")
            } else if (activeModel.codec == NinebotTransportCodec.JPEG_UDP) {
                emitLog("4.3 寸 JPEG 帧率上限已更新：$clampedFps FPS")
            }
            publishStats()
        }
    }

    fun stop() {
        val (wasZeeho, wasTupooz, hadDemand) = synchronized(lock) {
            startGeneration += 1L
            active = false
            val prevZeeho = usingZeeho
            val prevTupooz = usingTupooz
            val prevDemand = when {
                prevZeeho -> zeehoStreamer.acceptsVideoFrames
                prevTupooz -> tupoozStreamer.acceptsVideoFrames
                else -> acceptsFrames
            }
            acceptsFrames = false
            usingZeeho = false
            usingTupooz = false
            Triple(prevZeeho, prevTupooz, prevDemand)
        }
        if (wasZeeho) {
            zeehoStreamer.stop()
            synchronized(lock) { currentStats = zeehoStreamer.stats }
            if (hadDemand) notifyVideoDemand(false)
            publishStats()
            return
        }
        if (wasTupooz) {
            tupoozStreamer.stop()
            synchronized(lock) { currentStats = tupoozStreamer.stats }
            if (hadDemand) notifyVideoDemand(false)
            publishStats()
            return
        }
        if (hadDemand) notifyVideoDemand(false)
        worker.execute { stopOnWorker(publishFinalStats = true) }
    }

    fun shutdown() {
        stop()
        zeehoStreamer.stop()
        tupoozStreamer.stop()
        scheduler.shutdownNow()
        worker.shutdown()
    }

    /**
     * Latest-frame-wins frame submission. Copies [bitmap] into the reusable staging buffer
     * synchronously so the caller can keep reusing its render bitmap without races.
     */
    fun submitFrame(bitmap: Bitmap) {
        if (usingZeeho) {
            zeehoStreamer.submitFrame(bitmap)
            return
        }
        if (usingTupooz) {
            tupoozStreamer.submitFrame(bitmap)
            return
        }
        if (!acceptsFrames) return
        val srcW = bitmap.width
        val srcH = bitmap.height
        if (srcW <= 0 || srcH <= 0) return
        val dispatchGen: Long? = synchronized(lock) {
            if (!active || !acceptsFrames) return
            val sb = stagingBitmap?.takeIf { it.width == srcW && it.height == srcH }
                ?: Bitmap.createBitmap(srcW, srcH, Bitmap.Config.ARGB_8888).also {
                    stagingBitmap = it
                    stagingCanvas = Canvas(it)
                }
            stagingCanvas?.drawBitmap(bitmap, 0f, 0f, null)
            if (isProcessingFrame) {
                if (hasPendingFrame) droppedStaleFrames += 1
                hasPendingFrame = true
                null
            } else {
                isProcessingFrame = true
                hasPendingFrame = true
                startGeneration
            }
        }
        if (dispatchGen != null) {
            dispatchDrainOneFrame(dispatchGen)
        }
    }

    private fun dispatchDrainOneFrame(expectedGen: Long) {
        try {
            worker.execute { drainOneFrameOnWorker(expectedGen) }
        } catch (_: RejectedExecutionException) {
            synchronized(lock) {
                if (startGeneration == expectedGen) {
                    hasPendingFrame = false
                    isProcessingFrame = false
                }
            }
        }
    }

    /**
     * Processes at most ONE video frame per `worker` turn and re-enqueues to the tail of the FIFO
     * executor when newer frames are waiting. This prevents slow or stalled encoders from starving
     * 1Hz UDP 5013 heartbeats, incoming control replies, route updates, or `stop()` (Issues #106/#109).
     */
    private fun drainOneFrameOnWorker(expectedGen: Long) {
        val frameToEncode: Bitmap? = synchronized(lock) {
            if (startGeneration != expectedGen) {
                return@synchronized null
            }
            if (!active || !acceptsFrames || !hasPendingFrame) {
                hasPendingFrame = false
                isProcessingFrame = false
                return@synchronized null
            }
            val sb = stagingBitmap
            if (sb == null) {
                hasPendingFrame = false
                isProcessingFrame = false
                return@synchronized null
            }
            val eb = encodeBitmap?.takeIf { it.width == sb.width && it.height == sb.height }
                ?: Bitmap.createBitmap(sb.width, sb.height, Bitmap.Config.ARGB_8888).also {
                    encodeBitmap = it
                    encodeCanvas = Canvas(it)
                }
            encodeCanvas?.drawBitmap(sb, 0f, 0f, null)
            hasPendingFrame = false
            eb
        }
        if (frameToEncode == null) return
        try {
            processFrameOnWorker(frameToEncode)
        } finally {
            val shouldReenqueue = synchronized(lock) {
                if (startGeneration != expectedGen) {
                    false
                } else if (active && acceptsFrames && hasPendingFrame) {
                    true
                } else {
                    hasPendingFrame = false
                    isProcessingFrame = false
                    false
                }
            }
            if (shouldReenqueue) {
                dispatchDrainOneFrame(expectedGen)
            }
        }
    }

    private data class OpenedSockets(
        val videoSocket: NinebotUdpSocket,
        val controlSocket: NinebotUdpSocket,
        val resolvedLocalIp: String?,
        val pinnedNetwork: Boolean,
        val portConflict: Boolean,
        val conflictMessage: String?
    )

    private fun openSocketsOnWorker(
        targetIP: String,
        localIP: String?,
        preferP2pInterface: Boolean,
        preferredInterfaceName: String?,
        videoPort: Int,
        controlPort: Int
    ): OpenedSockets {
        val resolvedLocal = localIP ?: AndroidNetworkAddress.resolveLocalIPv4(
            targetIp = targetIP,
            preferP2p = preferP2pInterface,
            preferredInterfaceName = preferredInterfaceName
        )
        // Pin to the exact ConnectivityManager Network for BOTH Wi-Fi Direct (p2p*) and Wi-Fi AP (wlan*)
        val targetNetwork = if (!targetIP.startsWith("127.")) {
            AndroidNetworkAddress.findNetworkForTarget(
                context = appContext,
                preferredInterfaceName = preferredInterfaceName,
                targetIp = targetIP,
                preferP2p = preferP2pInterface,
                resolvedLocalIp = resolvedLocal
            )
        } else {
            null
        }

        val videoBuf = when (activeModel.codec) {
            NinebotTransportCodec.H264_KCP -> 262_144
            NinebotTransportCodec.H264_UDP -> 131_072
            else -> 65_536
        }
        val vSock = NinebotUdpSocket(
            localIp = resolvedLocal,
            localPort = videoPort,
            remoteIp = targetIP,
            remotePort = videoPort,
            wifiNetwork = targetNetwork,
            allowEphemeralFallback = true,
            sendBufferBytes = videoBuf
        )
        val cSock = try {
            NinebotUdpSocket(
                localIp = resolvedLocal,
                localPort = controlPort,
                remoteIp = targetIP,
                remotePort = controlPort,
                wifiNetwork = targetNetwork,
                allowEphemeralFallback = true
            )
        } catch (t: Throwable) {
            vSock.close()
            throw t
        }

        val conflict = vSock.fellBackToEphemeralPort || cSock.fellBackToEphemeralPort
        val conflictMsg = if (conflict) {
            val occupied = buildList {
                if (vSock.fellBackToEphemeralPort) add("$videoPort")
                if (cSock.fellBackToEphemeralPort) add("$controlPort")
            }
            "检测到端口 ${occupied.joinToString("/")} 被占用（九号出行仍在后台），已临时改用随机端口 ${vSock.boundPort}/${cSock.boundPort}；请划掉「九号出行」后点「抢回端口」，或按推荐顺序重新投屏"
        } else {
            null
        }

        return OpenedSockets(
            videoSocket = vSock,
            controlSocket = cSock,
            resolvedLocalIp = resolvedLocal,
            pinnedNetwork = targetNetwork != null,
            portConflict = conflict,
            conflictMessage = conflictMsg
        )
    }

    private fun startSocketReadersOnWorker(vSock: NinebotUdpSocket, cSock: NinebotUdpSocket) {
        cSock.startReading("NinebotDash-CtrlRx") { packet, receivedAt ->
            worker.execute {
                if (!synchronized(lock) { active } || controlSocket !== cSock) return@execute
                handleControlPacketOnWorker(packet, receivedAt)
                refreshConnectionStateOnWorker(receivedAt)
            }
        }
        vSock.startReading("NinebotDash-VidRx") { packet, receivedAt ->
            worker.execute {
                if (!synchronized(lock) { active } || videoSocket !== vSock) return@execute
                if (activeModel.codec == NinebotTransportCodec.H264_KCP) {
                    handleKcpVideoPacketOnWorker(packet, receivedAt)
                } else {
                    handleControlPacketOnWorker(packet, receivedAt)
                    refreshConnectionStateOnWorker(receivedAt)
                }
            }
        }
    }

    private fun startOnWorker(
        expectedGen: Long,
        callbackGen: Long,
        targetIP: String,
        localIP: String?,
        preferP2pInterface: Boolean,
        preferredInterfaceName: String?,
        model: NinebotDashboardModel,
        fps: Int,
        bitrate: Int,
        videoPort: Int,
        controlPort: Int
    ) {
        if (!synchronized(lock) { startGeneration == expectedGen }) return
        activeModel = model
        targetFps = fps.coerceIn(8, model.maxFps)
        baseBitrate = bitrate
        activeTargetIP = targetIP
        explicitLocalIP = localIP
        activePreferP2p = preferP2pInterface
        activePreferredInterfaceName = preferredInterfaceName
        activeVideoPort = videoPort
        activeControlPort = controlPort
        congestionGovernor.reset(newBase = bitrate.coerceAtLeast(450_000))
        if (model.codec != NinebotTransportCodec.JPEG_UDP) {
            activeBitrate = congestionGovernor.effectiveBitrate
        } else {
            activeBitrate = 0
            jpegPacketizer = NinebotJPEGPacketizer()
        }
        kcpTask?.cancel(false)
        kcpTask = null
        kcpSession = null
        kcpAcknowledged = false
        kcpFirstFrameEnqueuedAt = null
        kcpLastProbeWindowAt = Double.NEGATIVE_INFINITY
        encoder?.release()
        encoder = null

        try {
            val opened = openSocketsOnWorker(
                targetIP = targetIP,
                localIP = localIP,
                preferP2pInterface = preferP2pInterface,
                preferredInterfaceName = preferredInterfaceName,
                videoPort = videoPort,
                controlPort = controlPort
            )
            videoSocket = opened.videoSocket
            controlSocket = opened.controlSocket

            val now = uptimeSec()
            startedAtSec = now
            fiveInchGraceUntil = now + FIVE_INCH_STARTUP_GRACE_SEC
            // Match CarWithin: 4.3-inch JPEG heartbeat starts counter at 0
            heartbeatCounter = if (model.codec == NinebotTransportCodec.JPEG_UDP) 0xFFFF_FFFFL else 0L
            heartbeatSentAt.clear()
            heartbeatPacer.reset()
            lastHeartbeatReply = null
            lastAcceptedJpegHeartbeatSentAt = Double.NEGATIVE_INFINITY
            smoothedRttMs = 0.0
            windowPeakRttMs = 0.0
            lastKeyframeTime = Double.NEGATIVE_INFINITY
            framesSinceLastKeyframe = 0
            pendingLossRecoveryIDR = false
            lastJpegSendTime = Double.NEGATIVE_INFINITY
            lastJpegBackoffUntil = Double.NEGATIVE_INFINITY
            lastJpegTimestampMs = 0L
            lastEncoderErrorTime = Double.NEGATIVE_INFINITY
            lastEncoderErrorLogTime = Double.NEGATIVE_INFINITY
            consecutiveEncoderErrors = 0
            encoderProducedFrame = false
            failedEncoderCandidateKeys.clear()
            candidateCrashCounts.clear()
            encoderStallTracker.reset()
            encoderCreatedAtUptime = Double.NEGATIVE_INFINITY
            lastMtkBitrateRebuildUptime = Double.NEGATIVE_INFINITY
            consecutiveMtkOvershootSeconds = 0
            mtkVbrScaleStep = 0
            droppedStaleFrames = 0
            skippedCongestionFrames = 0
            dashboardLossReports = 0
            statsWindowStart = now
            lastSummaryLogTime = now
            lastTransientErrorLogTime = Double.NEGATIVE_INFINITY
            lastNonTransientErrorLogTime = Double.NEGATIVE_INFINITY
            lastLossLogTime = Double.NEGATIVE_INFINITY
            lastUnknownControlLogTime = Double.NEGATIVE_INFINITY
            lastUnsupportedLogTime = Double.NEGATIVE_INFINITY
            unknownControlLogCount = 0
            unsupportedDashboardDetected = false
            unsupportedDashboardMessage = null
            suggestedDashboardModel = null
            consecutiveLinkErrors = 0
            // Allow immediate first self-heal if UDP hits a transient route error right on startup
            lastSocketRecoveryTime = now - 5.5
            socketRecoveryCount = 0
            awaitingP2pLink = false
            lastP2pWaitProbeTime = Double.NEGATIVE_INFINITY
            lastP2pMissingNotifyTime = Double.NEGATIVE_INFINITY
            consecutiveNoReplyRecoveries = 0
            lastSubnetMismatchLogTime = Double.NEGATIVE_INFINITY
            loggedFirstFrame = false
            loggedNoReplyHint = false
            loggedFiveInchPowerPause = false
            windowFrames = 0
            windowBytes = 0

            synchronized(lock) {
                active = true
                currentStats = NinebotStreamStats(
                    isRunning = true,
                    isConnected = false,
                    statusText = if (opened.portConflict) "投屏通道被占用 · 正在等待仪表回应…" else "等待${model.shortActionTitle}回应…",
                    dashboardModel = model,
                    suggestedDashboardModel = null,
                    activeBitrateKbps = activeBitrate / 1000,
                    portConflictDetected = opened.portConflict,
                    portConflictMessage = opened.conflictMessage,
                    unsupportedDashboardDetected = false,
                    unsupportedDashboardMessage = null,
                    socketRecoveryCount = 0,
                    targetIP = targetIP,
                    localIP = opened.resolvedLocalIp ?: "auto"
                )
            }
            syncVideoDemandOnWorker(now)

            startSocketReadersOnWorker(opened.videoSocket, opened.controlSocket)

            rescheduleHeartbeatTaskOnWorker(initialDelayMs = 0L)

            val allIfaces = AndroidNetworkAddress.allInterfaceIPv4()
            val allIPs = allIfaces.joinToString(", ") { "${it.name}=${it.ip}" }
            val linkTag = if (preferP2pInterface) "Wi-Fi Direct" else "Wi-Fi AP"
            val pinTag = if (opened.pinnedNetwork) "已绑定系统Network" else "直绑本地IP"
            val codecTag = when (model.codec) {
                NinebotTransportCodec.H264_UDP -> "H.264 Baseline · ${activeBitrate / 1000} kbps"
                NinebotTransportCodec.JPEG_UDP -> "JPEG q${congestionGovernor.effectiveJpegQuality} · 最高 $targetFps FPS"
                NinebotTransportCodec.H264_KCP -> "H.264 Baseline 3.1 / KCP · ${activeBitrate / 1000} kbps"
                NinebotTransportCodec.H264_ZEEHO_TCP -> "H.264 Baseline / PXC TCP · ${activeBitrate / 1000} kbps"
                NinebotTransportCodec.H264_TUPOOZ_TCP -> "H.264 Baseline / Tupooz TCP · ${activeBitrate / 1000} kbps"
            }
            emitLog(
                "${model.displayName}推流已启动 [$linkTag/${preferredInterfaceName ?: "auto"}·$pinTag]：本地 ${opened.resolvedLocalIp ?: "auto"}:${opened.videoSocket.boundPort}/${opened.controlSocket.boundPort}" +
                    " -> 仪表 $targetIP (UDP $videoPort/$controlPort, ${model.width}×${model.height} @ $targetFps FPS, $codecTag; 全部网卡: ${allIPs.ifEmpty { "无" }})"
            )
            AndroidNetworkAddress.detectSameSubnetConflict(allIfaces, targetIP, preferP2pInterface)?.let {
                emitLog("⚠️ $it")
            }
            if (opened.conflictMessage != null) emitLog("⚠️ ${opened.conflictMessage}")
            publishStats()
        } catch (t: Throwable) {
            val errMsg = t.message ?: t.javaClass.simpleName
            if (!synchronized(lock) { startGeneration == expectedGen }) return
            emitLog("启动九号推流失败：$errMsg")
            synchronized(lock) {
                active = false
                currentStats = currentStats.copy(
                    isRunning = false,
                    isConnected = false,
                    statusText = "推流失败：$errMsg"
                )
            }
            publishStats()
            stopOnWorker(publishFinalStats = true)
            mainHandler.post { onFatalStartFailure?.invoke(callbackGen, errMsg) }
        }
    }

    private fun rescheduleHeartbeatTaskOnWorker(initialDelayMs: Long) {
        heartbeatTask?.cancel(false)
        heartbeatTask = null
        if (!synchronized(lock) { active }) return
        val delayMs = max(0L, initialDelayMs)
        heartbeatTask = scheduler.scheduleAtFixedRate({
            worker.execute { sendHeartbeatAndRefreshOnWorker(uptimeSec()) }
        }, delayMs, 1000L, TimeUnit.MILLISECONDS)
    }

    private fun enterAwaitingP2pLinkOnWorker(reason: String, now: Double) {
        if (!synchronized(lock) { active }) return
        val alreadyWaiting = awaitingP2pLink && videoSocket == null && controlSocket == null
        awaitingP2pLink = true
        lastP2pWaitProbeTime = now
        consecutiveLinkErrors = 0
        lastHeartbeatReply = null
        lastAcceptedJpegHeartbeatSentAt = Double.NEGATIVE_INFINITY
        heartbeatSentAt.clear()
        heartbeatPacer.reset()
        kcpTask?.cancel(false)
        kcpTask = null
        kcpSession = null
        kcpAcknowledged = false
        kcpFirstFrameEnqueuedAt = null
        kcpLastProbeWindowAt = Double.NEGATIVE_INFINITY
        // Close sockets WITHOUT sending BYE so the dashboard stays in projection mode
        controlSocket?.close()
        videoSocket?.close()
        controlSocket = null
        videoSocket = null
        encoder?.release()
        encoder = null
        encoderProducedFrame = false
        encoderStallTracker.reset()
        synchronized(lock) {
            currentStats = currentStats.copy(
                isConnected = false,
                currentFps = 0.0,
                currentKbps = 0.0,
                portConflictDetected = false,
                portConflictMessage = null,
                localIP = "等待直连",
                statusText = "仪表直连已断开 · 等待重新连接…"
            )
        }
        syncVideoDemandOnWorker(now)
        if (!alreadyWaiting) {
            emitLog("⏸️ $reason，且内核无可用 P2P 网卡，已暂停编码推流并等待重连（不再回退绑定普通 Wi-Fi）")
            publishStats()
        }
    }

    private fun notifyP2pLinkMissingOnWorker(now: Double) {
        if ((now - lastP2pMissingNotifyTime) < 4.0) return
        lastP2pMissingNotifyTime = now
        mainHandler.post { onP2pLinkMissing?.invoke() }
    }

    private fun handleP2pKernelMissingOnWorker(reason: String, now: Double): Boolean {
        if (!activePreferP2p || explicitLocalIP != null) return false
        val candidateLocal = AndroidNetworkAddress.resolveLocalIPv4(
            targetIp = activeTargetIP,
            preferP2p = true,
            preferredInterfaceName = activePreferredInterfaceName
        )
        if (candidateLocal != null) return false
        enterAwaitingP2pLinkOnWorker(reason = reason, now = now)
        notifyP2pLinkMissingOnWorker(now)
        return true
    }

    private fun attemptSocketRecoveryOnWorker(
        reason: String,
        now: Double,
        force: Boolean = false,
        bypassDebounce: Boolean = false
    ) {
        if (!synchronized(lock) { active }) return
        if (!force && unsupportedDashboardDetected) return
        val inStartupHandshake = (lastHeartbeatReply == null && (now - startedAtSec) < 15.0)
        val cooldown = recoveryCooldownSec(inStartupHandshake, consecutiveNoReplyRecoveries)
        if (force) {
            if (!bypassDebounce && (now - lastSocketRecoveryTime) < 1.5) return
        } else {
            if ((now - lastSocketRecoveryTime) < cooldown) return
        }

        if (handleP2pKernelMissingOnWorker(reason = reason, now = now)) {
            return
        }

        lastSocketRecoveryTime = now
        consecutiveLinkErrors = 0
        if (force) {
            consecutiveNoReplyRecoveries = 0
        } else {
            consecutiveNoReplyRecoveries += 1
        }
        emitLog("🔄 触发 UDP 链路自愈重连（$reason），不发送 BYE，直接重建 5012/5013 Socket…")

        kcpTask?.cancel(false)
        kcpTask = null
        kcpSession = null
        kcpAcknowledged = false

        // Close old sockets WITHOUT sending BYE so the dashboard stays in projection mode
        controlSocket?.close()
        videoSocket?.close()
        controlSocket = null
        videoSocket = null

        val wasAwaitingLink = awaitingP2pLink
        try {
            val opened = openSocketsOnWorker(
                targetIP = activeTargetIP,
                localIP = explicitLocalIP,
                preferP2pInterface = activePreferP2p,
                preferredInterfaceName = activePreferredInterfaceName,
                videoPort = activeVideoPort,
                controlPort = activeControlPort
            )
            videoSocket = opened.videoSocket
            controlSocket = opened.controlSocket
            awaitingP2pLink = false
            socketRecoveryCount += 1
            lastKeyframeTime = Double.NEGATIVE_INFINITY
            framesSinceLastKeyframe = 0
            heartbeatSentAt.clear()
            heartbeatPacer.clearInFlightHistory()
            if (wasAwaitingLink || force) {
                fiveInchGraceUntil = max(fiveInchGraceUntil, now + 4.0)
            }

            synchronized(lock) {
                currentStats = currentStats.copy(
                    portConflictDetected = opened.portConflict,
                    portConflictMessage = opened.conflictMessage,
                    localIP = opened.resolvedLocalIp ?: "auto",
                    socketRecoveryCount = socketRecoveryCount,
                    statusText = if (opened.portConflict) {
                        "投屏通道被占用 · 正在等待仪表回应…"
                    } else {
                        "正在重新连接仪表…"
                    }
                )
            }

            startSocketReadersOnWorker(opened.videoSocket, opened.controlSocket)

            // Respect 5013 heartbeat spacing & reschedule the 1s timer so recovery never double-sends inside 1 second
            if (heartbeatPacer.canSendImmediateRecovery(now)) {
                heartbeatCounter = (heartbeatCounter + 1L) and 0xFFFF_FFFFL
                heartbeatSentAt[heartbeatCounter] = now
                val hb = if (activeModel.codec == NinebotTransportCodec.JPEG_UDP) {
                    NinebotJPEGPacketizer.makeHeartbeat(heartbeatCounter)
                } else {
                    NinebotPacketizer.makeHeartbeat(heartbeatCounter)
                }
                if (runCatching { opened.controlSocket.send(hb) }.isSuccess) {
                    heartbeatPacer.recordSent(now, heartbeatCounter)
                }
                rescheduleHeartbeatTaskOnWorker(initialDelayMs = 1000L)
            } else {
                val nextDelayMs = (max(0.2, heartbeatPacer.remainingDelayUntilNextSend(now) + 0.15) * 1000.0).toLong()
                rescheduleHeartbeatTaskOnWorker(initialDelayMs = nextDelayMs)
            }

            val portNote = if (opened.portConflict) {
                "仍处于随机端口 ${opened.videoSocket.boundPort}/${opened.controlSocket.boundPort}（九号出行可能尚未划掉）"
            } else {
                "已成功独占 5012/5013 端口"
            }
            val subnetNote = if (!activePreferP2p &&
                opened.resolvedLocalIp != null &&
                !AndroidNetworkAddress.isSameSubnet24(opened.resolvedLocalIp, activeTargetIP)
            ) {
                "（⚠️ 与目标 $activeTargetIP 非同网段）"
            } else {
                ""
            }
            emitLog("✅ UDP Socket 自愈完成（第 $socketRecoveryCount 次）：本地 ${opened.resolvedLocalIp ?: "auto"}，$portNote$subnetNote")
            syncVideoDemandOnWorker(now)
            publishStats()
        } catch (t: Throwable) {
            emitLog("⚠️ UDP Socket 自愈重连失败（${cooldown.toInt()} 秒后将重试）：${t.message ?: t.javaClass.simpleName}")
            syncVideoDemandOnWorker(now)
        }
    }

    private fun stopOnWorker(publishFinalStats: Boolean = true) {
        heartbeatTask?.cancel(false)
        heartbeatTask = null
        heartbeatPacer.reset()
        kcpTask?.cancel(false)
        kcpTask = null
        kcpSession = null
        kcpAcknowledged = false

        val finalSnap = synchronized(lock) { currentStats }
        val stopNow = uptimeSec()
        controlSocket?.let { cSock ->
            if (activeModel.codec == NinebotTransportCodec.JPEG_UDP) {
                if (shouldSendFourThreeBye(lastHeartbeatReply, stopNow)) {
                    val bye = jpegPacketizer.makeBye(lastJpegTimestampMs, System.currentTimeMillis())
                    runCatching { cSock.send(bye) }
                    emitLog("已发送 4.3 寸停止信号 (72B RTCP SR+BYE)，本次累计发送 ${finalSnap.framesSent} 帧 / ${finalSnap.packetsSent} 包 (${finalSnap.bytesSent / 1024} KB)")
                } else {
                    emitLog("已停止 4.3 寸推流（未收到有效仪表心跳或已超时，未发送 BYE），本次累计发送 ${finalSnap.framesSent} 帧 / ${finalSnap.packetsSent} 包 (${finalSnap.bytesSent / 1024} KB)")
                }
            } else {
                runCatching { cSock.send(NinebotPacketizer.BYE_PACKET) }
                emitLog(
                    "已发送停止信号 (BYE 80 cb 00 00)，本次累计发送 ${finalSnap.framesSent} 帧 / ${finalSnap.packetsSent} 包" +
                        " (${finalSnap.bytesSent / 1024} KB)，拥塞跳过 ${finalSnap.skippedCongestionFrames} 帧，仪表丢包报告 ${finalSnap.dashboardLossReports} 次"
                )
            }
        }
        lastHeartbeatReply = null
        lastAcceptedJpegHeartbeatSentAt = Double.NEGATIVE_INFINITY
        heartbeatSentAt.clear()
        controlSocket?.close()
        videoSocket?.close()
        controlSocket = null
        videoSocket = null
        encoder?.release()
        encoder = null
        encoderProducedFrame = false
        encoderStallTracker.reset()
        unsupportedDashboardDetected = false
        unsupportedDashboardMessage = null
        suggestedDashboardModel = null
        consecutiveLinkErrors = 0
        awaitingP2pLink = false
        consecutiveNoReplyRecoveries = 0

        val demandCleared = synchronized(lock) {
            active = false
            hasPendingFrame = false
            isProcessingFrame = false
            val prevDemand = acceptsFrames
            acceptsFrames = false
            if (!usingZeeho) {
                currentStats = currentStats.copy(
                    isRunning = false,
                    isConnected = false,
                    currentFps = 0.0,
                    currentKbps = 0.0,
                    currentRttMs = 0.0,
                    congestionLevel = 0,
                    portConflictDetected = false,
                    portConflictMessage = null,
                    unsupportedDashboardDetected = false,
                    unsupportedDashboardMessage = null,
                    suggestedDashboardModel = null,
                    socketRecoveryCount = 0,
                    statusText = if (currentStats.statusText.startsWith("推流失败")) currentStats.statusText else "已停止"
                )
            }
            prevDemand && !usingZeeho
        }
        if (demandCleared) notifyVideoDemand(false)
        if (publishFinalStats && !usingZeeho) {
            publishStats()
        }
    }

    private fun sendHeartbeatAndRefreshOnWorker(now: Double) {
        if (!synchronized(lock) { active }) return
        if (awaitingP2pLink) {
            if (now - lastP2pWaitProbeTime >= 2.0) {
                lastP2pWaitProbeTime = now
                val candidateLocal = explicitLocalIP ?: AndroidNetworkAddress.resolveLocalIPv4(
                    targetIp = activeTargetIP,
                    preferP2p = true,
                    preferredInterfaceName = activePreferredInterfaceName
                )
                if (candidateLocal != null) {
                    emitLog("检测到可用 P2P/同网段网卡 ($candidateLocal)，立即恢复 UDP 投屏通道…")
                    attemptSocketRecoveryOnWorker(
                        reason = "检测到 P2P 网卡恢复 ($candidateLocal)",
                        now = now,
                        force = true,
                        bypassDebounce = true
                    )
                }
            }
            return
        }
        val cSock = controlSocket
        if (cSock == null) {
            attemptSocketRecoveryOnWorker(reason = "控制 Socket 为空", now = now)
            syncVideoDemandOnWorker(now)
            return
        }

        if (heartbeatPacer.consumePeriodicTick(now)) {
            heartbeatCounter = (heartbeatCounter + 1L) and 0xFFFF_FFFFL
            heartbeatSentAt[heartbeatCounter] = now
            while (heartbeatSentAt.size > 16) {
                val firstKey = heartbeatSentAt.keys.firstOrNull() ?: break
                heartbeatSentAt.remove(firstKey)
            }

            try {
                val hbPacket = if (activeModel.codec == NinebotTransportCodec.JPEG_UDP) {
                    NinebotJPEGPacketizer.makeHeartbeat(heartbeatCounter)
                } else {
                    NinebotPacketizer.makeHeartbeat(heartbeatCounter)
                }
                cSock.send(hbPacket)
                heartbeatPacer.recordSent(now, heartbeatCounter)
                consecutiveLinkErrors = 0
                val isFirst = (activeModel.codec == NinebotTransportCodec.JPEG_UDP && heartbeatCounter == 0L) ||
                    (activeModel.codec != NinebotTransportCodec.JPEG_UDP && heartbeatCounter == 1L)
                if (isFirst) {
                    emitLog("已发送首个 UDP 5013 心跳包（${activeModel.shortBadge}，${hbPacket.size}B，counter=$heartbeatCounter）")
                }
            } catch (t: Throwable) {
                if (NinebotUdpSocket.isLinkBrokenError(t)) {
                    consecutiveLinkErrors += 1
                    if (now - lastTransientErrorLogTime >= 5.0) {
                        lastTransientErrorLogTime = now
                        emitLog("心跳链路受阻（${t.message}），准备自愈重连")
                    }
                    if (handleP2pKernelMissingOnWorker(reason = "心跳发送遇网卡中断", now = now)) {
                        return
                    }
                    if (consecutiveLinkErrors >= 3) {
                        attemptSocketRecoveryOnWorker(
                            reason = "心跳连续 $consecutiveLinkErrors 次网卡/路由异常",
                            now = now
                        )
                    }
                } else if (NinebotUdpSocket.isTransientError(t)) {
                    if (now - lastTransientErrorLogTime >= 5.0) {
                        lastTransientErrorLogTime = now
                        emitLog("心跳暂时不可达（可能仪表未开投屏）：${t.message}")
                    }
                } else {
                    if (now - lastNonTransientErrorLogTime >= 5.0) {
                        lastNonTransientErrorLogTime = now
                        emitLog("心跳发送异常：${t.message}")
                    }
                }
            }
        }
        refreshConnectionStateOnWorker(now)
        evaluateProactiveRecoveryOnWorker(now)
    }

    private fun handleKcpVideoPacketOnWorker(packet: ByteArray, now: Double) {
        val kcp = kcpSession ?: return
        if (packet.size > NinebotKCP.MTU) return
        val acked = kcp.input(packet, now)
        kcp.consumePendingResync()?.let { (fromSn, toUna) ->
            lastKeyframeTime = Double.NEGATIVE_INFINITY
            framesSinceLastKeyframe = 0
            pendingLossRecoveryIDR = false
            if (now - kcpRapidResyncWindowStart > 3.0) {
                kcpRapidResyncWindowStart = now
                kcpRapidResyncCount = 1
            } else {
                kcpRapidResyncCount += 1
            }
            if (kcpRapidResyncCount <= 3) {
                emitLog("⚠️ 检测到 7 寸 KCP 对端序号领先（本地 sn=$fromSn < 仪表 rcv_nxt=$toUna，rmtWnd=${kcp.lastPeerWnd}），已自动对齐至 $toUna 并重发关键帧")
            }
            if (kcpRapidResyncCount >= 3 && (now - lastKcpConcurrentWarnTime) >= 10.0) {
                lastKcpConcurrentWarnTime = now
                emitLog("⚠️ 7 寸 KCP 对端序号持续自行增长（3 秒内对齐 $kcpRapidResyncCount 次），疑似另一路推流共用 conv=${kcp.conversation}（如「九号出行」仍在后台投屏），两路并发会破坏 KCP 视频流；请彻底划掉九号出行后台或改用 BLE 开屏")
            }
        }
        if (acked && !kcpAcknowledged) {
            kcpAcknowledged = true
            emitLog("九号 7 寸仪表已确认收到 KCP 视频数据 (conv=${kcp.conversation}, cmd=${kcp.lastPeerCmd}, sn=${kcp.lastPeerSn}, una=${kcp.lastPeerUna}, rmtWnd=${kcp.lastPeerWnd})")
            refreshConnectionStateOnWorker(now)
        }
    }

    private fun ensureKcpSessionOnWorker(conversation: Long, now: Double) {
        if (kcpSession?.conversation == conversation) return
        kcpTask?.cancel(false)
        kcpTask = null
        kcpAcknowledged = false
        kcpSessionStartedAt = now
        kcpFirstFrameEnqueuedAt = null
        kcpLastProbeWindowAt = Double.NEGATIVE_INFINITY
        kcpRapidResyncWindowStart = Double.NEGATIVE_INFINITY
        kcpRapidResyncCount = 0
        lastKcpConcurrentWarnTime = Double.NEGATIVE_INFINITY
        synchronized(lock) { hasPendingFrame = false }
        lastKeyframeTime = Double.NEGATIVE_INFINITY
        framesSinceLastKeyframe = 0
        pendingLossRecoveryIDR = true

        val session = NinebotKCP(conversation) { datagram ->
            val vSock = videoSocket ?: return@NinebotKCP
            if (!synchronized(lock) { active }) return@NinebotKCP
            try {
                vSock.send(datagram)
                consecutiveLinkErrors = 0
            } catch (t: Throwable) {
                if (NinebotUdpSocket.isLinkBrokenError(t)) {
                    consecutiveLinkErrors += 1
                    val errNow = uptimeSec()
                    if (handleP2pKernelMissingOnWorker("7 寸 KCP 检测到 P2P 网卡中断", errNow)) {
                        return@NinebotKCP
                    }
                    if (consecutiveLinkErrors >= 3) {
                        attemptSocketRecoveryOnWorker("7 寸 KCP 连续网卡/路由异常", errNow)
                    }
                }
            }
        }
        session.update(now)
        kcpSession = session

        kcpTask = scheduler.scheduleAtFixedRate({
            worker.execute {
                if (!synchronized(lock) { active }) return@execute
                val cur = kcpSession ?: return@execute
                val ts = uptimeSec()
                if (cur.update(ts)) {
                    emitLog("⚠️ 九号 7 寸 KCP 8 秒内未收到数据确认，正在重置 KCP 会话等待重连…")
                    kcpTask?.cancel(false)
                    kcpTask = null
                    kcpSession = null
                    kcpAcknowledged = false
                    kcpFirstFrameEnqueuedAt = null
                    kcpLastProbeWindowAt = Double.NEGATIVE_INFINITY
                    lastKeyframeTime = Double.NEGATIVE_INFINITY
                    refreshConnectionStateOnWorker(ts)
                }
            }
        }, 10L, 10L, TimeUnit.MILLISECONDS)
        emitLog("九号 7 寸已协商 KCP 会话号：$conversation（MTU 1400 / nodelay / wnd 256）")
        syncVideoDemandOnWorker(now)
    }

    private fun evaluateProactiveRecoveryOnWorker(now: Double) {
        if (unsupportedDashboardDetected || awaitingP2pLink) return
        val lastReply = lastHeartbeatReply
        val disconnectedLong = (lastReply != null && (now - lastReply) >= 8.0) ||
            (lastReply == null && (now - startedAtSec) >= 8.0)
        if (!disconnectedLong) return

        val (curLocal, hasConflict) = synchronized(lock) {
            currentStats.localIP to currentStats.portConflictDetected
        }
        val latestLocal = explicitLocalIP ?: AndroidNetworkAddress.resolveLocalIPv4(
            targetIp = activeTargetIP,
            preferP2p = activePreferP2p,
            preferredInterfaceName = activePreferredInterfaceName
        )

        // When kernel reports no P2P or same-subnet interface in P2P mode, enter standby instead of binding wlan0/cellular
        if (activePreferP2p && explicitLocalIP == null && latestLocal == null) {
            enterAwaitingP2pLinkOnWorker(reason = "仪表直连已断开", now = now)
            notifyP2pLinkMissingOnWorker(now)
            return
        }

        // Bypass stepped backoff immediately if the device switched Wi-Fi/P2P IP while disconnected
        if (latestLocal != null && latestLocal != curLocal && (now - lastSocketRecoveryTime) >= 2.0) {
            consecutiveNoReplyRecoveries = 0
            attemptSocketRecoveryOnWorker(
                reason = "检测到本机网卡 IP 变化 ($curLocal -> $latestLocal)",
                now = now,
                force = true,
                bypassDebounce = false
            )
            return
        }

        if (!activePreferP2p &&
            latestLocal != null &&
            !AndroidNetworkAddress.isSameSubnet24(latestLocal, activeTargetIP) &&
            (now - lastSubnetMismatchLogTime) >= 30.0
        ) {
            lastSubnetMismatchLogTime = now
            emitLog("⚠️ 当前 Wi-Fi IP ($latestLocal) 与目标仪表 ($activeTargetIP) 不在同一网段，请确认手机 Wi-Fi 已连接至仪表热点")
        }

        val inStartupHandshake = (lastReply == null && (now - startedAtSec) < 15.0)
        val cooldown = recoveryCooldownSec(inStartupHandshake, consecutiveNoReplyRecoveries)
        if ((now - lastSocketRecoveryTime) < cooldown) return

        if (lastReply != null && (now - lastReply) >= 8.0) {
            attemptSocketRecoveryOnWorker(reason = "心跳失联已满 ${(now - lastReply).toInt()}s", now = now)
            return
        }
        if (lastReply == null && (now - startedAtSec) >= 8.0 && hasConflict) {
            attemptSocketRecoveryOnWorker(reason = "端口冲突且 8s 无回应，重试抢回 5012/5013", now = now)
        }
    }

    private fun acceptHeartbeatReplyOnWorker(echoed: Long, byteCount: Int, now: Double, note: String = ""): Boolean {
        val delta = (heartbeatCounter - echoed) and 0xFFFF_FFFFL
        if (delta >= 16L && echoed != 0L) return false
        val isFourThreeJpeg = activeModel.codec == NinebotTransportCodec.JPEG_UDP
        val matchedSentAt = heartbeatSentAt.remove(echoed)
        if (isFourThreeJpeg && !isValidFourThreeHeartbeatReply(matchedSentAt, lastAcceptedJpegHeartbeatSentAt, now)) {
            return false
        }
        consecutiveLinkErrors = 0
        consecutiveNoReplyRecoveries = 0
        awaitingP2pLink = false
        lastP2pMissingNotifyTime = Double.NEGATIVE_INFINITY
        if (unsupportedDashboardDetected) {
            unsupportedDashboardDetected = false
            unsupportedDashboardMessage = null
            suggestedDashboardModel = null
            synchronized(lock) {
                currentStats = currentStats.copy(
                    unsupportedDashboardDetected = false,
                    unsupportedDashboardMessage = null,
                    suggestedDashboardModel = null
                )
            }
        }
        val prevReply = lastHeartbeatReply
        val replyValidWindowSec = if (!isFourThreeJpeg && heartbeatPacer.isDraining) {
            FIVE_INCH_VIDEO_SILENCE_PAUSE_SEC
        } else {
            JPEG_REPLY_TIMEOUT_SEC
        }
        val wasConnected = prevReply != null && (now - prevReply) < replyValidWindowSec
        if (isFourThreeJpeg && matchedSentAt != null) {
            lastAcceptedJpegHeartbeatSentAt = matchedSentAt
            lastHeartbeatReply = matchedSentAt
        } else {
            lastHeartbeatReply = now
        }
        var measuredRttMs: Double? = null
        var replyDecision: NinebotHeartbeatPacer.ReplyDecision? = null
        matchedSentAt?.let { sentAt ->
            val rawRttMs = max(0.0, (now - sentAt) * 1000.0)
            val decision = heartbeatPacer.recordReply(
                echoed = echoed,
                currentCounter = heartbeatCounter,
                rttMs = rawRttMs,
                now = now
            )
            val effectiveRttMs = decision.effectiveRttMs
            measuredRttMs = effectiveRttMs
            replyDecision = decision
            if (decision.newlyPinnedPipelineLag) {
                smoothedRttMs = effectiveRttMs
                windowPeakRttMs = effectiveRttMs
                emitLog(
                    String.format(
                        Locale.US,
                        "ℹ️ 检测到仪表 5013 固定队列偏移（常驻 %d 包，实测无线 RTT %.1fms），已切换稳态保活",
                        decision.pinnedPipelineLag,
                        effectiveRttMs
                    )
                )
            } else if (decision.snapSmoothedRtt) {
                smoothedRttMs = effectiveRttMs
                windowPeakRttMs = effectiveRttMs
                emitLog(String.format(Locale.US, "✅ 仪表 5013 心跳队列已排空，RTT 恢复至 %.1fms", effectiveRttMs))
            } else {
                smoothedRttMs = if (smoothedRttMs == 0.0) effectiveRttMs else (smoothedRttMs * 0.65 + effectiveRttMs * 0.35)
                windowPeakRttMs = max(windowPeakRttMs, effectiveRttMs)
            }
            if (decision.startedDrainSkipTicks > 0) {
                emitLog("⚠️ 检测到仪表 5013 心跳队列积压（落后 ${decision.lagPackets} 包，RTT ${rawRttMs.toInt()}ms），暂停发心跳 ${decision.startedDrainSkipTicks} 秒以排空车机缓冲")
            }
            synchronized(lock) { currentStats = currentStats.copy(currentRttMs = smoothedRttMs) }
        }
        if (!wasConnected) {
            val rttNote = measuredRttMs?.let { String.format(Locale.US, "，RTT %.1fms", it) } ?: ""
            if (isFourThreeJpeg) {
                lastJpegSendTime = Double.NEGATIVE_INFINITY
                emitLog("收到${activeModel.shortActionTitle}心跳回应 (counter=$echoed, ${byteCount}B$rttNote$note)，开始发送 JPEG 画面")
            } else {
                emitLog("收到${activeModel.shortActionTitle}心跳回应 (counter=$echoed, ${byteCount}B$rttNote$note)，立即发送关键帧")
                lastKeyframeTime = Double.NEGATIVE_INFINITY
            }
        }
        if (replyDecision?.feedCongestionGovernor != false) {
            measuredRttMs?.let { rtt ->
                congestionGovernor.recordRtt(rtt, now)?.let { applyCongestionAdjustmentOnWorker(it) }
            }
        }
        return true
    }

    private fun reportModelMismatchOnWorker(detected: NinebotDashboardModel, byteCount: Int, now: Double) {
        val hint = "检测到${detected.shortActionTitle}，当前选择为「${activeModel.shortBadge}」，请切换为「${detected.displayName}」"
        unsupportedDashboardDetected = true
        unsupportedDashboardMessage = hint
        suggestedDashboardModel = detected
        lastHeartbeatReply = null
        consecutiveLinkErrors = 0
        synchronized(lock) {
            currentStats = currentStats.copy(
                isConnected = false,
                unsupportedDashboardDetected = true,
                unsupportedDashboardMessage = hint,
                suggestedDashboardModel = detected,
                statusText = hint
            )
        }
        if (now - lastUnsupportedLogTime >= 10.0) {
            lastUnsupportedLogTime = now
            emitLog("⚠️ $hint")
        }
        syncVideoDemandOnWorker(now)
        publishStats()
    }

    private fun handleControlPacketOnWorker(packet: ByteArray, now: Double) {
        when (val msg = NinebotPacketizer.parseControlMessage(packet)) {
            is NinebotPacketizer.ControlMessage.HeartbeatReply -> {
                if (activeModel == NinebotDashboardModel.SEVEN_INCH) {
                    reportModelMismatchOnWorker(NinebotDashboardModel.FIVE_INCH, msg.byteCount, now)
                } else {
                    acceptHeartbeatReplyOnWorker(msg.counter, msg.byteCount, now)
                }
            }

            is NinebotPacketizer.ControlMessage.SevenInchHeartbeatReply -> {
                if (activeModel == NinebotDashboardModel.SEVEN_INCH) {
                    val modeField: Long = if (packet.size >= 20) {
                        (packet[16].toLong() and 0xFFL) or
                            ((packet[17].toLong() and 0xFFL) shl 8) or
                            ((packet[18].toLong() and 0xFFL) shl 16) or
                            ((packet[19].toLong() and 0xFFL) shl 24)
                    } else 0L
                    val prevReply = lastHeartbeatReply
                    val sevenReplyWindowSec = if (heartbeatPacer.isDraining) FIVE_INCH_VIDEO_SILENCE_PAUSE_SEC else 4.0
                    val wasConnected = prevReply != null && (now - prevReply) < sevenReplyWindowSec
                    val hexNote = if (!wasConnected) {
                        val hex = packet.take(24).joinToString(" ") { String.format(Locale.US, "%02x", it.toInt() and 0xFF) }
                        ", mode=$modeField, hex=$hex"
                    } else ""
                    val accepted = acceptHeartbeatReplyOnWorker(msg.counter, msg.byteCount, now, note = ", conv=${msg.conversation}$hexNote")
                    if (accepted) {
                        if (!wasConnected && modeField != 2L) {
                            emitLog("⚠️ 7 寸 24B 心跳 mode=$modeField（正常投屏态通常为 2）；若屏幕未切换，请先开本 App 投屏再开「九号出行」投屏导航并保持后台，或启用 BLE 开屏")
                        }
                        ensureKcpSessionOnWorker(msg.conversation, now)
                    }
                } else {
                    reportModelMismatchOnWorker(NinebotDashboardModel.SEVEN_INCH, msg.byteCount, now)
                }
            }

            is NinebotPacketizer.ControlMessage.FourThreeHeartbeatReply -> {
                if (activeModel == NinebotDashboardModel.FOUR_THREE_INCH) {
                    acceptHeartbeatReplyOnWorker(msg.counter, msg.byteCount, now)
                } else {
                    reportModelMismatchOnWorker(NinebotDashboardModel.FOUR_THREE_INCH, msg.byteCount, now)
                }
            }

            is NinebotPacketizer.ControlMessage.AppLossReport -> {
                dashboardLossReports += 1
                pendingLossRecoveryIDR = true
                val reportText = "仪表丢包报告 #${msg.value}"
                synchronized(lock) {
                    currentStats = currentStats.copy(
                        dashboardLossReports = dashboardLossReports,
                        lastControlReport = reportText
                    )
                }
                if (now - lastLossLogTime >= 5.0) {
                    lastLossLogTime = now
                    emitLog("收到仪表 5013 丢包报告 (value=${msg.value}，累计 $dashboardLossReports 次)")
                }
                congestionGovernor.recordLossReport(now, reportText)?.let { applyCongestionAdjustmentOnWorker(it) }
            }

            is NinebotPacketizer.ControlMessage.AppRequestFps -> {
                val reportText = "仪表请求帧率 ${msg.fps} FPS"
                synchronized(lock) { currentStats = currentStats.copy(lastControlReport = reportText) }
                emitLog("收到仪表 5013 请求帧率：${msg.fps} FPS（当前推流设定 $targetFps FPS）")
            }

            is NinebotPacketizer.ControlMessage.AppRequestBitrate -> {
                val reportText = "仪表请求码率 ${msg.bps / 1000L} kbps"
                synchronized(lock) { currentStats = currentStats.copy(lastControlReport = reportText) }
                emitLog("收到仪表 5013 请求码率：${msg.bps / 1000L} kbps")
                congestionGovernor.applyDashboardBitrateRequest(msg.bps.toInt(), now)
                    ?.let { applyCongestionAdjustmentOnWorker(it) }
            }

            is NinebotPacketizer.ControlMessage.AppModeChange -> {
                emitLog("收到仪表 5013 模式通知：mode=${msg.mode}")
            }

            is NinebotPacketizer.ControlMessage.ReceiverReport -> {
                val pct = (msg.fractionLost.toDouble() * 100.0 / 256.0).roundToInt()
                if (now - lastLossLogTime >= 5.0) {
                    lastLossLogTime = now
                    emitLog("收到仪表 RTCP RR：丢包率 $pct%，累计丢包 ${msg.cumulativeLost}")
                }
                if (msg.fractionLost >= 13) {
                    dashboardLossReports += 1
                    pendingLossRecoveryIDR = true
                    synchronized(lock) {
                        currentStats = currentStats.copy(
                            dashboardLossReports = dashboardLossReports,
                            lastControlReport = "RTCP 丢包率 $pct%"
                        )
                    }
                    congestionGovernor.recordLossReport(now, "RTCP 丢包 $pct%")
                        ?.let { applyCongestionAdjustmentOnWorker(it) }
                }
            }

            is NinebotPacketizer.ControlMessage.Unknown -> {
                unknownControlLogCount += 1
                if (unknownControlLogCount <= 5 || (now - lastUnknownControlLogTime) >= 15.0) {
                    lastUnknownControlLogTime = now
                    emitLog("收到未知 5013 报文 (${msg.length}B): ${msg.hexPreview}")
                }
            }
        }
    }

    private fun applyCongestionAdjustmentOnWorker(adj: NinebotCongestionGovernor.Adjustment) {
        val drainNote = if (adj.drainingQueue) "，开启隔帧排空仪表缓冲" else ""
        if (activeModel.codec == NinebotTransportCodec.JPEG_UDP) {
            synchronized(lock) {
                currentStats = currentStats.copy(congestionLevel = adj.level)
            }
            emitLog("自适应流控调整：档位 ${adj.level} -> JPEG q${congestionGovernor.effectiveJpegQuality}$drainNote（${adj.reason}）")
            publishStats()
            return
        }
        val prevBitrate = activeBitrate
        activeBitrate = adj.targetBitrate
        val currentEncoder = encoder
        consecutiveMtkOvershootSeconds = 0
        // Update bitrate dynamically in-place without tearing down MediaCodec on transient RTT shifts:
        // destroying a warmed-up MediaTek VBR encoder stalls 100-500ms and resets its VBR sliding window
        // back to cold-start low QP (~1.8 Mbps bursts). Session-learned mtkVbrScaleStep stays sticky.
        currentEncoder?.updateBitrate(adj.targetBitrate, mtkVbrScaleStep)
        if (adj.targetBitrate > prevBitrate) {
            lastKeyframeTime = Double.NEGATIVE_INFINITY
            framesSinceLastKeyframe = 0
            pendingLossRecoveryIDR = false
        }
        synchronized(lock) {
            currentStats = currentStats.copy(
                congestionLevel = adj.level,
                activeBitrateKbps = adj.targetBitrate / 1000
            )
        }
        emitLog("自适应流控调整：档位 ${adj.level} -> ${adj.targetBitrate / 1000} kbps$drainNote（${adj.reason}）")
        publishStats()
    }

    private fun shouldForceKeyframeOnWorker(now: Double): Boolean {
        if (!lastKeyframeTime.isFinite()) return true
        val elapsed = now - lastKeyframeTime
        if (activeModel.codec == NinebotTransportCodec.H264_KCP) {
            // Fast 0.5s IDR during initial 3s handshake or loss recovery; steady-state 1.0s (>=2 P-frames)
            // keeps 1024x600 KCP recovery snappy without saturating 2.4 GHz link with back-to-back IDRs.
            if (!kcpAcknowledged || (now - kcpSessionStartedAt) < 3.0 || pendingLossRecoveryIDR) {
                return elapsed >= 0.5
            }
            return elapsed >= 1.0 && framesSinceLastKeyframe >= 2
        }
        if (pendingLossRecoveryIDR && elapsed >= 0.8) return true
        return elapsed >= 1.5 && framesSinceLastKeyframe >= 3
    }

    private fun refreshConnectionStateOnWorker(now: Double) {
        if (awaitingP2pLink) return
        val lastReply = lastHeartbeatReply
        val replyValidWindowSec = if (activeModel.codec != NinebotTransportCodec.JPEG_UDP && heartbeatPacer.isDraining) {
            FIVE_INCH_VIDEO_SILENCE_PAUSE_SEC
        } else {
            4.0
        }
        val connected = !unsupportedDashboardDetected && lastReply != null && (now - lastReply) < replyValidWindowSec
        val disconnectedOver8s = (lastReply != null && (now - lastReply) >= 8.0) ||
            (lastReply == null && (now - startedAtSec) >= 8.0)
        var shouldPublish = false
        var heartbeatJustLost = false

        synchronized(lock) {
            if (currentStats.isConnected && !connected) heartbeatJustLost = true
            val manualCrossSubnet = !activePreferP2p &&
                disconnectedOver8s &&
                currentStats.localIP.isNotBlank() &&
                currentStats.localIP != "auto" &&
                !AndroidNetworkAddress.isSameSubnet24(currentStats.localIP, activeTargetIP)
            val newStatus = when {
                unsupportedDashboardDetected -> unsupportedDashboardMessage ?: "仪表尺寸不匹配"
                connected && currentStats.portConflictDetected -> "投屏通道被占用 · 可能黑屏或卡顿（请关闭九号出行）"
                connected && activeModel.codec == NinebotTransportCodec.H264_KCP && !kcpAcknowledged ->
                    if (currentStats.framesSent > 0) "7 寸已回应 · 正在同步画面…" else "7 寸已回应 · 准备画面…"
                connected && activeModel.codec == NinebotTransportCodec.JPEG_UDP ->
                    if (currentStats.framesSent > 0) "4.3 寸已回应 · 已发送画面（需仪表在投屏页）" else "4.3 寸已回应 · 准备画面"
                connected -> if (currentStats.framesSent > 0) "${activeModel.shortBadge}仪表已回应 · 正在推流" else "${activeModel.shortBadge}仪表已回应 · 准备画面"
                now - startedAtSec > 4.0 -> if (currentStats.portConflictDetected) {
                    "投屏通道被占用 · 请划掉九号出行后点击重连"
                } else if (manualCrossSubnet) {
                    "未连接仪表热点 · 请检查手机 Wi-Fi"
                } else {
                    "未收到仪表回应，正在自动重连并检查连接"
                }
                else -> if (currentStats.portConflictDetected) {
                    "投屏通道被占用 · 正在等待仪表回应…"
                } else {
                    "等待九号仪表回应…"
                }
            }
            if (currentStats.isConnected != connected || currentStats.statusText != newStatus) {
                currentStats = currentStats.copy(isConnected = connected, statusText = newStatus)
                shouldPublish = true
            }
        }
        if (heartbeatJustLost && !unsupportedDashboardDetected) {
            if (activeModel.codec == NinebotTransportCodec.JPEG_UDP) {
                emitLog("超过 4 秒未收到 4.3 寸仪表心跳回应，已暂停发送 JPEG 画面（8 秒无回应将自动重建 UDP Socket 重连…）")
            } else {
                emitLog("超过 4 秒未收到仪表心跳回应，8 秒无回应将自动重建 UDP Socket 重连…")
            }
        } else if (!connected && !unsupportedDashboardDetected && !loggedNoReplyHint && now - startedAtSec > 5.0) {
            loggedNoReplyHint = true
            val s = stats
            emitLog("5 秒仍未收到仪表回应：请确认已连上九号仪表（Wi-Fi Direct 或仪表热点）、仪表处于投屏等待页，目标 IP=${s.targetIP}（本机=${s.localIP}）")
        }
        syncVideoDemandOnWorker(now)
        if (shouldPublish) publishStats()
    }

    private fun syncVideoDemandOnWorker(now: Double) {
        val isActive = synchronized(lock) { active && !usingZeeho }
        val isFourThree = activeModel.codec == NinebotTransportCodec.JPEG_UDP
        val isConnectedNow = when {
            isFourThree -> canSendFourThreeJpegFrame(lastHeartbeatReply, now, unsupportedDashboardDetected)
            activeModel.codec == NinebotTransportCodec.H264_UDP -> {
                val lastReply = lastHeartbeatReply
                !unsupportedDashboardDetected && lastReply != null && (now - lastReply) < FIVE_INCH_VIDEO_SILENCE_PAUSE_SEC
            }
            else -> {
                val lastReply = lastHeartbeatReply
                !unsupportedDashboardDetected && lastReply != null && (now - lastReply) < 4.0
            }
        }
        val hasConflict = synchronized(lock) { currentStats.portConflictDetected }
        val isPowerSaving = powerSavingEnabled
        var kcpElapsedForGate = 0.0
        if (activeModel.codec == NinebotTransportCodec.H264_KCP && kcpSession != null && !kcpAcknowledged) {
            val firstAt = kcpFirstFrameEnqueuedAt
            if (firstAt != null) {
                val windowStart = max(firstAt, kcpLastProbeWindowAt)
                if ((now - windowStart) >= 6.0) {
                    // Re-open a brief IDR probe window every 6s so an unacked KCP session
                    // with an empty send queue never stalls permanently in black screen.
                    kcpLastProbeWindowAt = now
                    lastKeyframeTime = Double.NEGATIVE_INFINITY
                    framesSinceLastKeyframe = 0
                    pendingLossRecoveryIDR = true
                    kcpElapsedForGate = 0.0
                } else {
                    kcpElapsedForGate = max(0.0, now - windowStart)
                }
            } else {
                // Keep demand open until at least one IDR frame is actually enqueued into KCP.
                kcpElapsedForGate = 0.0
            }
        }
        val next = shouldAcceptVideoFrame(
            active = isActive,
            codec = activeModel.codec,
            awaitingLink = awaitingP2pLink,
            unsupportedDashboardDetected = unsupportedDashboardDetected,
            isConnected = isConnectedNow,
            portConflictDetected = hasConflict,
            powerSavingEnabled = isPowerSaving,
            elapsedSinceStartSec = now - startedAtSec,
            hasKcpSession = kcpSession != null,
            hasVideoSocket = videoSocket != null,
            inFiveInchGraceWindow = now < fiveInchGraceUntil,
            kcpAcknowledged = kcpAcknowledged,
            kcpElapsedSec = kcpElapsedForGate
        )
        val prev = synchronized(lock) {
            val old = acceptsFrames
            acceptsFrames = next
            if (!next) {
                hasPendingFrame = false
            }
            old
        }
        if (prev == next) return
        if (!next) {
            encoder?.release()
            encoder = null
            encoderProducedFrame = false
            encoderStallTracker.reset()
            lastKeyframeTime = Double.NEGATIVE_INFINITY
            framesSinceLastKeyframe = 0
            if (isActive && activeModel.codec == NinebotTransportCodec.H264_UDP && isPowerSaving && !awaitingP2pLink && !unsupportedDashboardDetected && !loggedFiveInchPowerPause) {
                loggedFiveInchPowerPause = true
                emitLog("⚡ 省电模式：未收到仪表 5013 心跳回应，已暂停视频渲染与 H.264 编码（继续 1Hz 心跳探活，收到回包立即恢复）")
            }
        } else {
            lastKeyframeTime = Double.NEGATIVE_INFINITY
            framesSinceLastKeyframe = 0
            if (loggedFiveInchPowerPause) {
                loggedFiveInchPowerPause = false
                emitLog("⚡ 省电模式：仪表已就绪，已恢复视频渲染与 H.264 推流")
            }
        }
        notifyVideoDemand(next)
    }

    private fun processFrameOnWorker(bitmap: Bitmap) {
        if (awaitingP2pLink || unsupportedDashboardDetected) return
        val vSock = videoSocket ?: return
        if (!synchronized(lock) { active && acceptsFrames }) return
        val now = uptimeSec()

        // 1. 4.3-inch JPEG/RTP path (480x272, <=10 FPS, 1400B chunks, SSRC)
        if (activeModel.codec == NinebotTransportCodec.JPEG_UDP) {
            processJpegFrameOnWorker(bitmap, vSock, now)
            return
        }

        // 2. 7-inch KCP gate: wait for negotiated conv & backpressure headroom
        if (activeModel.codec == NinebotTransportCodec.H264_KCP) {
            val kcp = kcpSession
            if (kcp == null || !kcp.canAcceptFrame) return
        }

        val forceIDR = shouldForceKeyframeOnWorker(now)
        if (congestionGovernor.shouldSkipFrameForDrain(isKeyframe = forceIDR)) {
            skippedCongestionFrames += 1
            synchronized(lock) {
                currentStats = currentStats.copy(skippedCongestionFrames = skippedCongestionFrames)
            }
            return
        }

        val encodedFrames = encodeFrames(bitmap, now, forceIDR)
        if (encodedFrames.isEmpty()) return
        val maxRtpPayload = if (activeModel.codec == NinebotTransportCodec.H264_KCP) {
            NinebotPacketizer.KCP_MAX_PAYLOAD_SIZE
        } else {
            NinebotPacketizer.MAX_PAYLOAD_SIZE
        }
        val fallbackTsMs = max(0.0, (now - startedAtSec) * 1000.0).toLong()

        for (encoded in encodedFrames) {
            val frameNow = uptimeSec()
            val tsMs = if (encoded.ptsUs > 0L) (encoded.ptsUs / 1_000L) else fallbackTsMs
            val packets = packetizer.makeVideoPackets(
                annexB = encoded.annexB,
                timestampMs = tsMs,
                isKeyframe = encoded.isKeyframe,
                repeatKeyframe = false,
                maxPayloadSize = maxRtpPayload
            )

            var frameBytes = 0L
            if (activeModel.codec == NinebotTransportCodec.H264_KCP) {
                val kcp = kcpSession ?: return
                if (!kcp.enqueueFrame(packets)) {
                    skippedCongestionFrames += 1
                    lastKeyframeTime = Double.NEGATIVE_INFINITY
                    synchronized(lock) {
                        currentStats = currentStats.copy(skippedCongestionFrames = skippedCongestionFrames)
                    }
                    return
                }
                if (kcpFirstFrameEnqueuedAt == null) {
                    kcpFirstFrameEnqueuedAt = frameNow
                    kcpLastProbeWindowAt = frameNow
                }
                kcp.flush(frameNow)
                for (pkt in packets) frameBytes += pkt.size
                if (encoded.isKeyframe) {
                    lastKeyframeTime = frameNow
                    framesSinceLastKeyframe = 0
                    pendingLossRecoveryIDR = false
                } else {
                    framesSinceLastKeyframe += 1
                }
                if (!loggedFirstFrame) {
                    loggedFirstFrame = true
                    val hasSps = AnnexBHelper.containsNalType(7, encoded.annexB)
                    val hasPps = AnnexBHelper.containsNalType(8, encoded.annexB)
                    emitLog("首帧 7 寸 H.264/KCP 已入队：${activeModel.width}×${activeModel.height}，${encoded.annexB.size} 字节，${packets.size} 个 RTP 包，SPS=$hasSps，PPS=$hasPps")
                }
                recordSentFrameMetricsOnWorker(packets.size, frameBytes, frameNow)
                continue
            }

            try {
                for (index in packets.indices) {
                    if (!synchronized(lock) { active }) return
                    val pkt = packets[index]
                    vSock.send(pkt)
                    frameBytes += pkt.size
                    // Smoothly pace large keyframes & full-screen color transitions (>12 packets) so weak
                    // 5-inch embedded 2.4 GHz Wi-Fi RX FIFOs don't drop a slice packet during motor/regen bursts.
                    if (packets.size > 12 && index >= 4 && index + 1 < packets.size) {
                        LockSupport.parkNanos(320_000L)
                    } else if (packets.size > 4 && index + 1 < packets.size && (index + 1) % 2 == 0) {
                        LockSupport.parkNanos(450_000L)
                    }
                }
                consecutiveLinkErrors = 0
                if (encoded.isKeyframe) {
                    lastKeyframeTime = frameNow
                    framesSinceLastKeyframe = 0
                    pendingLossRecoveryIDR = false
                } else {
                    framesSinceLastKeyframe += 1
                }
                if (!loggedFirstFrame) {
                    loggedFirstFrame = true
                    val hasSps = AnnexBHelper.containsNalType(7, encoded.annexB)
                    val hasPps = AnnexBHelper.containsNalType(8, encoded.annexB)
                    emitLog("首帧 H.264 已发出：${activeModel.width}×${activeModel.height}，${encoded.annexB.size} 字节，${packets.size} 个 UDP 包，关键帧=${encoded.isKeyframe}，SPS=$hasSps，PPS=$hasPps")
                }
                recordSentFrameMetricsOnWorker(packets.size, frameBytes, frameNow)
            } catch (t: Throwable) {
                if (NinebotUdpSocket.isLinkBrokenError(t)) {
                    consecutiveLinkErrors += 1
                    if (frameNow - lastTransientErrorLogTime >= 5.0) {
                        lastTransientErrorLogTime = frameNow
                        emitLog("视频 UDP 网卡/路由中断：${t.message}")
                    }
                    if (handleP2pKernelMissingOnWorker(reason = "视频通道检测到 P2P 网卡中断", now = frameNow)) {
                        return
                    }
                    if (consecutiveLinkErrors >= 3) {
                        attemptSocketRecoveryOnWorker(
                            reason = "视频通道连续 $consecutiveLinkErrors 次网卡/路由异常",
                            now = frameNow
                        )
                    }
                } else if (NinebotUdpSocket.isTransientError(t)) {
                    if (frameNow - lastTransientErrorLogTime >= 5.0) {
                        lastTransientErrorLogTime = frameNow
                        emitLog("视频 UDP 暂时发送受阻（等待下一关键帧自动恢复）：${t.message}")
                    }
                } else {
                    if (frameNow - lastNonTransientErrorLogTime >= 5.0) {
                        lastNonTransientErrorLogTime = frameNow
                        emitLog("视频发送失败：${t.message}")
                    }
                }
                return
            }
        }
    }

    private fun processJpegFrameOnWorker(bitmap: Bitmap, vSock: NinebotUdpSocket, now: Double) {
        // 4.3-inch JPEG dashboards (e.g. 2026 MZ130 / N385) require a live 5013 heartbeat reply
        // before accepting UDP 5012 JPEG frames and must pause immediately on >=4s heartbeat loss.
        if (!canSendFourThreeJpegFrame(lastHeartbeatReply, now, unsupportedDashboardDetected)) {
            return
        }
        if (now < lastJpegBackoffUntil) return
        val capFps = max(1, min(targetFps, activeModel.maxFps))
        val minInterval = 1.0 / capFps.toDouble()
        if ((now - lastJpegSendTime) < (minInterval * 0.92)) return
        if (congestionGovernor.shouldSkipFrameForDrain(isKeyframe = false)) {
            lastJpegSendTime = now
            skippedCongestionFrames += 1
            synchronized(lock) {
                currentStats = currentStats.copy(skippedCongestionFrames = skippedCongestionFrames)
            }
            return
        }

        val tw = activeModel.width
        val th = activeModel.height
        val dst = jpegScaledBitmap?.takeIf { it.width == tw && it.height == th }
            ?: Bitmap.createBitmap(tw, th, Bitmap.Config.ARGB_8888).also {
                jpegScaledBitmap = it
                jpegScaledCanvas = Canvas(it)
            }
        val canvas = jpegScaledCanvas ?: return
        canvas.drawColor(Color.BLACK)
        val fit = NinebotDashboardModel.aspectFitRect(bitmap.width, bitmap.height, tw, th)
        jpegSrcRect.set(0, 0, bitmap.width, bitmap.height)
        jpegDstRectF.set(fit.x, fit.y, fit.x + fit.width, fit.y + fit.height)
        canvas.drawBitmap(bitmap, jpegSrcRect, jpegDstRectF, jpegScalePaint)

        val jpegQuality = congestionGovernor.effectiveJpegQuality
        jpegOutStream.reset()
        if (!dst.compress(Bitmap.CompressFormat.JPEG, jpegQuality, jpegOutStream)) return
        val jpegBytes = jpegOutStream.toByteArray()
        val tsMs = System.currentTimeMillis() and 0xFFFF_FFFFL
        val packets = runCatching { jpegPacketizer.makeVideoPackets(jpegBytes, tsMs) }.getOrNull() ?: return

        var frameBytes = 0L
        try {
            for (index in packets.indices) {
                if (!synchronized(lock) { active }) return
                val pkt = packets[index]
                vSock.send(pkt)
                frameBytes += pkt.size
                // Pace multi-packet JPEG frames (~10-16 packets) gently so weak 4.3-inch embedded Wi-Fi
                // FIFOs and phone send buffers don't overflow with ENOBUFS.
                if (packets.size > 4 && index + 1 < packets.size && (index + 1) % 2 == 0) {
                    LockSupport.parkNanos(350_000L)
                }
            }
            consecutiveLinkErrors = 0
            lastJpegSendTime = now
            lastJpegTimestampMs = tsMs
            if (!loggedFirstFrame) {
                loggedFirstFrame = true
                emitLog(
                    String.format(
                        Locale.US,
                        "首帧 4.3 寸 JPEG 已发出：%d×%d，q%d，%d 字节，%d 个 UDP 包 (SSRC=0x%08X)",
                        tw, th, jpegQuality, jpegBytes.size, packets.size, jpegPacketizer.ssrc
                    )
                )
            }
            recordSentFrameMetricsOnWorker(packets.size, frameBytes, now)
        } catch (t: Throwable) {
            if (NinebotUdpSocket.isLinkBrokenError(t)) {
                consecutiveLinkErrors += 1
                if (now - lastTransientErrorLogTime >= 5.0) {
                    lastTransientErrorLogTime = now
                    emitLog("4.3 寸 JPEG UDP 网卡/路由中断：${t.message}")
                }
                if (handleP2pKernelMissingOnWorker("4.3 寸通道检测到 P2P 网卡中断", now)) {
                    return
                }
                if (consecutiveLinkErrors >= 3) {
                    attemptSocketRecoveryOnWorker(
                        reason = "4.3 寸视频通道连续 $consecutiveLinkErrors 次网卡/路由异常",
                        now = now
                    )
                }
            } else if (NinebotUdpSocket.isTransientError(t)) {
                lastJpegBackoffUntil = now + 0.25
                congestionGovernor.recordLossReport(now, "发送缓冲拥塞")
                    ?.let { applyCongestionAdjustmentOnWorker(it) }
                if (now - lastTransientErrorLogTime >= 5.0) {
                    lastTransientErrorLogTime = now
                    emitLog("4.3 寸 JPEG UDP 暂时发送受阻：${t.message}")
                }
            } else {
                if (now - lastNonTransientErrorLogTime >= 5.0) {
                    lastNonTransientErrorLogTime = now
                    emitLog("4.3 寸 JPEG 发送失败：${t.message}")
                }
            }
        }
    }

    private fun recordSentFrameMetricsOnWorker(packetCount: Int, frameBytes: Long, now: Double) {
        windowFrames += 1
        windowBytes += frameBytes
        val elapsed = now - statsWindowStart
        val shouldRefreshMetrics = elapsed >= 1.0
        var summaryLine: String? = null
        var measuredKbps: Double? = null

        synchronized(lock) {
            var updated = currentStats.copy(
                framesSent = currentStats.framesSent + 1,
                packetsSent = currentStats.packetsSent + packetCount,
                bytesSent = currentStats.bytesSent + frameBytes,
                droppedStaleFrames = droppedStaleFrames,
                skippedCongestionFrames = skippedCongestionFrames,
                dashboardLossReports = dashboardLossReports,
                congestionLevel = congestionGovernor.level,
                activeBitrateKbps = activeBitrate / 1000
            )
            if (shouldRefreshMetrics) {
                val fpsNow = windowFrames.toDouble() / elapsed
                val kbpsNow = (windowBytes.toDouble() * 8.0 / 1000.0) / elapsed
                measuredKbps = kbpsNow
                updated = updated.copy(
                    currentFps = fpsNow,
                    currentKbps = kbpsNow,
                    currentRttMs = smoothedRttMs
                )
                statsWindowStart = now
                windowFrames = 0
                windowBytes = 0
                if (now - lastSummaryLogTime >= 30.0) {
                    lastSummaryLogTime = now
                    val peakRtt = windowPeakRttMs
                    windowPeakRttMs = smoothedRttMs
                    val portNote = if (updated.portConflictDetected) "端口冲突" else "端口正常"
                    summaryLine = String.format(
                        Locale.US,
                        "推流统计[%s]：%.1f FPS | %.0f kbps (上限%dk) | RTT %.1fms(峰值%.0fms) | 流控L%d | 丢旧帧 %d / 排空跳过 %d / 仪表丢包 %d | %s | 累计 %d 帧 / %d 包 | 心跳%s",
                        activeModel.shortBadge,
                        updated.currentFps,
                        updated.currentKbps,
                        updated.activeBitrateKbps,
                        updated.currentRttMs,
                        peakRtt,
                        updated.congestionLevel,
                        updated.droppedStaleFrames,
                        updated.skippedCongestionFrames,
                        updated.dashboardLossReports,
                        portNote,
                        updated.framesSent,
                        updated.packetsSent,
                        if (updated.isConnected) "正常" else "未回应"
                    )
                }
            }
            currentStats = updated
        }
        val kbpsSample = measuredKbps
        if (kbpsSample != null && activeModel.codec != NinebotTransportCodec.JPEG_UDP) {
            val enc = encoder
            val maxMtkScaleStep = H264CodecSelectionPolicy.MTK_VBR_SCALE_STEPS.lastIndex
            if (enc != null &&
                enc.isMediaTekHardware &&
                !enc.isCbrMode &&
                mtkVbrScaleStep < maxMtkScaleStep &&
                (now - encoderCreatedAtUptime) >= 25.0
            ) {
                // Allow 25s VBR rate-control warm-up before evaluating steady-state overshoot;
                // once stepped down, mtkVbrScaleStep stays sticky for the rest of the session.
                val capKbps = activeBitrate / 1000.0
                if (kbpsSample > capKbps * 1.35) {
                    consecutiveMtkOvershootSeconds += 1
                    if (consecutiveMtkOvershootSeconds >= 5 && (now - lastMtkBitrateRebuildUptime) >= 30.0) {
                        mtkVbrScaleStep += 1
                        lastMtkBitrateRebuildUptime = now
                        consecutiveMtkOvershootSeconds = 0
                        val scaledBps = H264CodecSelectionPolicy.effectiveConfiguredBitrate(
                            targetBitrateBps = activeBitrate,
                            isMediaTekHardware = true,
                            isCbrMode = false,
                            mtkVbrScaleStep = mtkVbrScaleStep
                        )
                        enc.release()
                        encoder = null
                        encoderProducedFrame = false
                        encoderStallTracker.reset()
                        lastKeyframeTime = Double.NEGATIVE_INFINITY
                        framesSinceLastKeyframe = 0
                        pendingLossRecoveryIDR = false
                        emitLog(
                            String.format(
                                Locale.US,
                                "天玑硬编实测码率 %.0f kbps 超出流控上限 %d kbps，已下调编码目标至 %d kbps 重建落稳（第 %d/%d 阶收敛）",
                                kbpsSample,
                                activeBitrate / 1000,
                                scaledBps / 1000,
                                mtkVbrScaleStep,
                                maxMtkScaleStep
                            )
                        )
                    }
                } else {
                    consecutiveMtkOvershootSeconds = 0
                }
            } else {
                consecutiveMtkOvershootSeconds = 0
            }
        }
        summaryLine?.let { emitLog(it) }
        if (shouldRefreshMetrics) publishStats()
    }

    private fun encodeFrames(bitmap: Bitmap, now: Double, forceIDR: Boolean): List<EncodedH264Frame> {
        var activeCodecLabel: String? = encoder?.activeCodecDescription
        var activeCandidateKey: String? = encoder?.activeCandidateKey
        return try {
            if (encoder == null) {
                if (consecutiveEncoderErrors > 1 && now - lastEncoderErrorTime < 0.5) {
                    return emptyList()
                }
                val newEnc = AndroidH264Encoder(
                    width = activeModel.width,
                    height = activeModel.height,
                    fps = targetFps,
                    bitrate = activeBitrate.coerceAtLeast(450_000),
                    mtkVbrScaleStep = mtkVbrScaleStep,
                    excludedCandidateKeys = failedEncoderCandidateKeys,
                    onDiagnostic = { diag -> emitLog(diag) }
                )
                encoder = newEnc
                encoderCreatedAtUptime = now
                encoderProducedFrame = false
                encoderStallTracker.reset()
                activeCodecLabel = newEnc.activeCodecDescription
                activeCandidateKey = newEnc.activeCandidateKey
                emitLog("H.264 编码器已就绪：${newEnc.activeCodecDescription}")
                lastKeyframeTime = Double.NEGATIVE_INFINITY
                framesSinceLastKeyframe = 0
                pendingLossRecoveryIDR = false
            }
            val enc = encoder ?: return emptyList()
            val needKeyframe = forceIDR || !lastKeyframeTime.isFinite()
            val ptsUs = (max(0.0, now - startedAtSec) * 1_000_000.0).toLong()
            val callStartSec = uptimeSec()
            val frames = enc.encodeFrames(bitmap, ptsUs, needKeyframe)
            val callEndSec = uptimeSec()
            if (frames.isNotEmpty()) {
                encoderProducedFrame = true
                consecutiveEncoderErrors = 0
                encoderStallTracker.recordOutputProduced()
                return frames
            }
            val stall = encoderStallTracker.recordEmptySubmit(callStartSec, callEndSec)
            if (stall.isStalled) {
                val stalledKey = enc.activeCandidateKey
                val stalledLabel = enc.activeCodecDescription
                enc.release()
                encoder = null
                encoderProducedFrame = false
                encoderStallTracker.reset()
                lastKeyframeTime = Double.NEGATIVE_INFINITY
                framesSinceLastKeyframe = 0
                pendingLossRecoveryIDR = false
                val excluded = H264CodecSelectionPolicy.shouldExcludeCandidateAfterError(
                    candidateKey = stalledKey,
                    failedBeforeFirstFrame = true,
                    candidateCrashCount = 2
                )
                if (excluded) {
                    failedEncoderCandidateKeys.add(stalledKey)
                    consecutiveEncoderErrors = 1
                } else {
                    failedEncoderCandidateKeys.clear()
                    candidateCrashCounts.clear()
                    consecutiveEncoderErrors += 1
                }
                lastEncoderErrorTime = callEndSec
                emitLog(
                    String.format(
                        Locale.US,
                        "⚠️ H.264 编码器 [%s] 连续 %d 帧无输出（耗时 %.1fs），%s",
                        stalledLabel,
                        stall.consecutiveEmptySubmits,
                        stall.spanSec,
                        if (excluded) "已自动排除并切换下一编码方案" else "正在重建编码器恢复"
                    )
                )
            }
            emptyList()
        } catch (t: Throwable) {
            val failedBeforeFirstFrame = (encoder != null && !encoderProducedFrame)
            encoder?.release()
            encoder = null
            encoderProducedFrame = false
            encoderStallTracker.reset()
            val crashCount = if (activeCandidateKey != null) {
                val nextCount = (candidateCrashCounts[activeCandidateKey] ?: 0) + 1
                candidateCrashCounts[activeCandidateKey] = nextCount
                nextCount
            } else {
                0
            }
            if (H264CodecSelectionPolicy.shouldExcludeCandidateAfterError(
                    candidateKey = activeCandidateKey,
                    failedBeforeFirstFrame = failedBeforeFirstFrame,
                    candidateCrashCount = crashCount
                )
            ) {
                failedEncoderCandidateKeys.add(activeCandidateKey!!)
                // Immediately try the next codec/input-mode candidate on the next frame
                consecutiveEncoderErrors = 1
            } else {
                if ((activeCandidateKey == null ||
                        activeCandidateKey == "${H264CodecSelectionPolicy.DEFAULT_FALLBACK_CODEC}|${H264CodecSelectionPolicy.InputMode.SURFACE.name}") &&
                    failedEncoderCandidateKeys.isNotEmpty()
                ) {
                    // All candidates failed; clear exclusions so periodic retries can re-probe
                    failedEncoderCandidateKeys.clear()
                    candidateCrashCounts.clear()
                }
                consecutiveEncoderErrors += 1
            }
            lastEncoderErrorTime = now
            if (now - lastEncoderErrorLogTime >= 3.0) {
                lastEncoderErrorLogTime = now
                val detail = t.message?.takeIf { it.isNotBlank() }?.let { "${t.javaClass.simpleName}: $it" }
                    ?: t.javaClass.simpleName
                val codecNote = activeCodecLabel?.let { " [$it]" } ?: ""
                emitLog("H.264 编码恢复$codecNote：$detail")
            }
            emptyList()
        }
    }

    private fun uptimeSec(): Double = SystemClock.elapsedRealtimeNanos() / 1_000_000_000.0

    private fun publishStats() {
        val snap = stats
        mainHandler.post { onStats?.invoke(snap) }
    }

    private fun emitLog(msg: String) {
        mainHandler.post { onLog?.invoke(msg) }
    }

    private fun notifyVideoDemand(accepts: Boolean) {
        mainHandler.post { onVideoDemandChanged?.invoke(accepts) }
    }
}
