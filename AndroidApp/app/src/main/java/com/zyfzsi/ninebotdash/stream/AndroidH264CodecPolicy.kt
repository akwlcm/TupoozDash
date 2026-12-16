// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.stream

import java.nio.ByteBuffer
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Pure-Kotlin codec selection & ARGB->YUV420 conversion utilities decoupled from Android's `MediaCodec`
 * framework so all vendor fallback decisions (Huawei HarmonyOS / HiSilicon / Qualcomm / software AVC)
 * are deterministically verifiable in JVM unit tests.
 */
object H264CodecSelectionPolicy {
    // Mirror exact MediaCodecInfo.CodecCapabilities constants so JVM tests need no Android runtime stubs.
    const val COLOR_FORMAT_SURFACE = 0x7F000789
    const val COLOR_FORMAT_YUV420_FLEXIBLE = 0x7F420888
    const val COLOR_FORMAT_YUV420_SEMIPLANAR = 21 // NV12
    const val COLOR_FORMAT_YUV420_PLANAR = 19 // I420
    const val DEFAULT_FALLBACK_CODEC = "<default-avc>"
    const val MIN_STANDARD_CONFIGURED_BPS = 450_000
    const val MIN_MTK_VBR_CONFIGURED_BPS = 320_000
    val MTK_VBR_SCALE_STEPS = doubleArrayOf(0.78, 0.58, 0.44)

    data class DrainedFrameDecision<T>(
        val selectedFrame: T?,
        val awaitingRecoveryIdr: Boolean
    )

    data class DrainedFramesDecision<T>(
        val selectedFrames: List<T>,
        val awaitingRecoveryIdr: Boolean
    )

    data class StallCheckResult(
        val isStalled: Boolean,
        val consecutiveEmptySubmits: Int,
        val spanSec: Double,
        val cumulativeBlockedSec: Double
    )

    /**
     * Detects encoders that silently stop emitting H.264 output frames without throwing an exception
     * (e.g. vendor BufferQueue / Codec2 wedges after the initial 3-4 frames, Issues #106 / #109).
     *
     * Trips when either:
     * - Rapid-empty path: `>= fastEmptyMinSubmits` consecutive empty submits spanning `>= fastEmptyMinSpanSec`
     * - Blocking-empty path: `>= slowEmptyMinSubmits` consecutive empty submits spending `>= slowEmptyMinBlockedSec`
     *   actively blocked inside `encodeFrames()`
     *
     * Idle pauses longer than [maxContiguousGapSec] between submits reset the streak so parked/idle
     * transitions never trigger false positives.
     */
    class EncoderStallTracker(
        private val fastEmptyMinSubmits: Int = 5,
        private val fastEmptyMinSpanSec: Double = 1.5,
        private val slowEmptyMinSubmits: Int = 2,
        private val slowEmptyMinBlockedSec: Double = 1.2,
        private val maxContiguousGapSec: Double = 4.0
    ) {
        private var consecutiveEmptySubmits: Int = 0
        private var streakStartSec: Double = Double.NaN
        private var lastSubmitEndSec: Double = Double.NaN
        private var cumulativeBlockedSec: Double = 0.0

        fun reset() {
            consecutiveEmptySubmits = 0
            streakStartSec = Double.NaN
            lastSubmitEndSec = Double.NaN
            cumulativeBlockedSec = 0.0
        }

        fun recordOutputProduced() {
            reset()
        }

        fun recordEmptySubmit(callStartSec: Double, callEndSec: Double): StallCheckResult {
            val safeEnd = if (callEndSec >= callStartSec) callEndSec else callStartSec
            if (consecutiveEmptySubmits > 0 &&
                lastSubmitEndSec.isFinite() &&
                (callStartSec - lastSubmitEndSec) > maxContiguousGapSec
            ) {
                reset()
            }
            if (consecutiveEmptySubmits == 0) {
                streakStartSec = callStartSec
            }
            consecutiveEmptySubmits += 1
            cumulativeBlockedSec += max(0.0, safeEnd - callStartSec)
            lastSubmitEndSec = safeEnd
            val spanSec = max(0.0, safeEnd - streakStartSec)
            val stalled = (consecutiveEmptySubmits >= fastEmptyMinSubmits && spanSec >= fastEmptyMinSpanSec) ||
                (consecutiveEmptySubmits >= slowEmptyMinSubmits && cumulativeBlockedSec >= slowEmptyMinBlockedSec)
            return StallCheckResult(
                isStalled = stalled,
                consecutiveEmptySubmits = consecutiveEmptySubmits,
                spanSec = spanSec,
                cumulativeBlockedSec = cumulativeBlockedSec
            )
        }
    }

    /**
     * Decides whether a failing codec candidate should be added to the session exclusion list:
     * - Always exclude if it failed before emitting a single valid frame, OR
     * - Exclude if the same candidate has crashed repeatedly (`crashCount >= 2`) even after initially
     *   emitting a few frames, so a codec that wedges mid-stream falls back instead of looping forever.
     */
    fun shouldExcludeCandidateAfterError(
        candidateKey: String?,
        failedBeforeFirstFrame: Boolean,
        candidateCrashCount: Int
    ): Boolean {
        if (candidateKey.isNullOrBlank()) return false
        if (candidateKey == "$DEFAULT_FALLBACK_CODEC|${InputMode.SURFACE.name}") return false
        return failedBeforeFirstFrame || candidateCrashCount >= 2
    }

    /**
     * Computes the actual `KEY_BIT_RATE` passed to `MediaCodec` when MediaTek VBR hardware encoders
     * are active (`isMediaTekHardware && !isCbrMode`).
     *
     * MediaTek `c2.mtk.avc.encoder` in VBR mode treats `KEY_BIT_RATE` as a baseline target and bursts
     * 1.6x–2.0x higher on full-screen color transitions (`Warp` / `Nitro` / regen). Starting at `0.78x`
     * with bounded session-sticky steps (`0.78 -> 0.58 -> 0.44`, `>=320 kbps` floor) keeps steady VBR
     * output right inside the 2.4 GHz link budget while leaving CBR and non-MediaTek codecs 100% unscaled.
     */
    fun effectiveConfiguredBitrate(
        targetBitrateBps: Int,
        isMediaTekHardware: Boolean,
        isCbrMode: Boolean,
        mtkVbrScaleStep: Int
    ): Int {
        if (!isMediaTekHardware || isCbrMode) {
            return targetBitrateBps.coerceAtLeast(MIN_STANDARD_CONFIGURED_BPS)
        }
        val clampedStep = mtkVbrScaleStep.coerceIn(0, MTK_VBR_SCALE_STEPS.lastIndex)
        val scaled = (targetBitrateBps.toDouble() * MTK_VBR_SCALE_STEPS[clampedStep]).roundToInt()
        return scaled.coerceAtLeast(MIN_MTK_VBR_CONFIGURED_BPS)
    }

    /**
     * Selects up to 2 contiguous decodable frames from [preDrained] + [postDrained]:
     * - Normal path (1 frame) or 1-frame catch-up (`[P_{k-1}, P_k]` when not awaiting IDR): emits all
     *   contiguously with zero dropped frames and zero unnecessary IDR requests.
     * - Multi-frame stall (`>=3` frames or [wasAwaitingRecoveryIdr]): snaps to the latest IDR (plus at
     *   most 1 trailing contiguous P-frame), strictly preserving H.264 reference integrity.
     */
    fun <T> selectOutputFrames(
        preDrained: List<T>,
        postDrained: List<T>,
        wasAwaitingRecoveryIdr: Boolean,
        isKeyframe: (T) -> Boolean
    ): DrainedFramesDecision<T> {
        val all = when {
            preDrained.isEmpty() -> postDrained
            postDrained.isEmpty() -> preDrained
            else -> preDrained + postDrained
        }
        if (all.isEmpty()) {
            return DrainedFramesDecision(selectedFrames = emptyList(), awaitingRecoveryIdr = wasAwaitingRecoveryIdr)
        }
        if (all.size == 1) {
            val only = all[0]
            return when {
                isKeyframe(only) -> DrainedFramesDecision(selectedFrames = listOf(only), awaitingRecoveryIdr = false)
                wasAwaitingRecoveryIdr -> DrainedFramesDecision(selectedFrames = emptyList(), awaitingRecoveryIdr = true)
                else -> DrainedFramesDecision(selectedFrames = listOf(only), awaitingRecoveryIdr = false)
            }
        }
        if (all.size == 2 && !wasAwaitingRecoveryIdr) {
            return DrainedFramesDecision(selectedFrames = all, awaitingRecoveryIdr = false)
        }
        val latestIdrIdx = all.indexOfLast { isKeyframe(it) }
        if (latestIdrIdx >= 0) {
            val trailingCount = all.lastIndex - latestIdrIdx
            return when {
                trailingCount == 0 -> DrainedFramesDecision(
                    selectedFrames = listOf(all[latestIdrIdx]),
                    awaitingRecoveryIdr = false
                )
                trailingCount == 1 -> DrainedFramesDecision(
                    selectedFrames = listOf(all[latestIdrIdx], all.last()),
                    awaitingRecoveryIdr = false
                )
                else -> DrainedFramesDecision(
                    selectedFrames = listOf(all[latestIdrIdx]),
                    awaitingRecoveryIdr = true
                )
            }
        }
        return if (!wasAwaitingRecoveryIdr) {
            DrainedFramesDecision(selectedFrames = listOf(all[0]), awaitingRecoveryIdr = true)
        } else {
            DrainedFramesDecision(selectedFrames = emptyList(), awaitingRecoveryIdr = true)
        }
    }

    /**
     * Single-frame selector used by pull-mode callers (`ZeehoStreamer`), preserving H.264 P-frame
     * reference integrity whenever multiple stale frames had to be collapsed.
     */
    fun <T> selectOutputFrame(
        preDrained: List<T>,
        postDrained: List<T>,
        wasAwaitingRecoveryIdr: Boolean,
        isKeyframe: (T) -> Boolean
    ): DrainedFrameDecision<T> {
        val all = when {
            preDrained.isEmpty() -> postDrained
            postDrained.isEmpty() -> preDrained
            else -> preDrained + postDrained
        }
        if (all.isEmpty()) {
            return DrainedFrameDecision(selectedFrame = null, awaitingRecoveryIdr = wasAwaitingRecoveryIdr)
        }
        if (all.size == 1) {
            val only = all[0]
            return when {
                isKeyframe(only) -> DrainedFrameDecision(selectedFrame = only, awaitingRecoveryIdr = false)
                wasAwaitingRecoveryIdr -> DrainedFrameDecision(selectedFrame = null, awaitingRecoveryIdr = true)
                else -> DrainedFrameDecision(selectedFrame = only, awaitingRecoveryIdr = false)
            }
        }
        val latestIdrIdx = all.indexOfLast { isKeyframe(it) }
        if (latestIdrIdx >= 0) {
            val discardedTrailingPFrames = latestIdrIdx < all.lastIndex
            return DrainedFrameDecision(
                selectedFrame = all[latestIdrIdx],
                awaitingRecoveryIdr = discardedTrailingPFrames
            )
        }
        return if (!wasAwaitingRecoveryIdr) {
            DrainedFrameDecision(selectedFrame = all[0], awaitingRecoveryIdr = true)
        } else {
            DrainedFrameDecision(selectedFrame = null, awaitingRecoveryIdr = true)
        }
    }

    enum class InputMode(val tag: String) {
        SURFACE("surface"),
        YUV_BYTE_BUFFER("yuv")
    }

    enum class FormatTier(val tag: String) {
        CBR_LOW_LATENCY("cbr-ll"),
        VBR_FULL("vbr-full"),
        BASELINE_COMPAT("baseline-compat"),
        MINIMAL_CORE("minimal-core")
    }

    enum class AvcLevelTier {
        LEVEL_3_1,
        LEVEL_4_0,
        LEVEL_4_2,
        LEVEL_5_0
    }

    /**
     * Selects the minimum H.264/AVC level satisfying macroblocks-per-frame and macroblocks-per-second
     * ceilings (ITU-T H.264 Table A-1) so high-resolution ZEEHO panels (e.g. AE3 `1600x770 @ 60 FPS` =
     * `294,000 MB/s` > Level 4.0 `245,760 MB/s`) don't fail hardware MediaCodec `configure()`.
     */
    fun recommendedAvcLevel(width: Int, height: Int, fps: Int): AvcLevelTier {
        val mbW = (width.coerceAtLeast(16) + 15) / 16
        val mbH = (height.coerceAtLeast(16) + 15) / 16
        val mbPerFrame = mbW.toLong() * mbH.toLong()
        val mbPerSec = mbPerFrame * fps.coerceAtLeast(1).toLong()
        return when {
            mbPerFrame <= 3_600L && mbPerSec <= 108_000L -> AvcLevelTier.LEVEL_3_1
            mbPerFrame <= 8_192L && mbPerSec <= 245_760L -> AvcLevelTier.LEVEL_4_0
            mbPerFrame <= 8_704L && mbPerSec <= 522_240L -> AvcLevelTier.LEVEL_4_2
            else -> AvcLevelTier.LEVEL_5_0
        }
    }

    data class CodecDescriptor(
        val name: String,
        val isSoftware: Boolean,
        val isAlias: Boolean = false,
        val supportsTargetSize: Boolean,
        val supportsSurface: Boolean,
        val supportedYuvFormats: List<Int>,
        val supportsVbr: Boolean,
        val supportsBaselineL31: Boolean,
        val supportsLowLatency: Boolean,
        val supportsCbr: Boolean = false
    )

    data class AttemptPlan(
        val codecName: String,
        val isSoftware: Boolean,
        val inputMode: InputMode,
        val formatTier: FormatTier,
        val colorFormat: Int,
        val enableVbr: Boolean,
        val enableProfileBaselineL31: Boolean,
        val enableLowLatency: Boolean,
        val enableMaxBFramesZero: Boolean,
        val enableCbr: Boolean = false
    ) {
        val candidateKey: String
            get() = "$codecName|${inputMode.name}"

        val shortTag: String
            get() = "${if (isSoftware) "sw" else "hw"}-${inputMode.tag}-${formatTier.tag}"

        val isMediaTekHardware: Boolean
            get() = !isSoftware && isMediaTekCodecName(codecName)
    }

    fun isKnownSoftwareCodecName(name: String): Boolean {
        val lower = name.lowercase()
        return lower.startsWith("omx.google.") ||
            lower.startsWith("c2.android.") ||
            lower.contains(".sw.") ||
            lower.contains("software")
    }

    /**
     * Identifies MediaTek / Dimensity hardware AVC encoders (`c2.mtk.*`, `omx.mtk.*`), which in VBR mode
     * frequently overshoot target bitrates and ignore dynamic `PARAMETER_KEY_VIDEO_BITRATE` reductions.
     */
    fun isMediaTekCodecName(name: String): Boolean {
        val lower = name.lowercase()
        return lower.startsWith("c2.mtk.") || lower.startsWith("omx.mtk.")
    }

    fun orderedSupportedYuvFormats(colorFormats: IntArray): List<Int> {
        val set = colorFormats.toHashSet()
        val preferred = listOf(
            COLOR_FORMAT_YUV420_FLEXIBLE,
            COLOR_FORMAT_YUV420_SEMIPLANAR,
            COLOR_FORMAT_YUV420_PLANAR
        )
        return preferred.filter { it in set }
    }

    /**
     * Builds an ordered list of MediaCodec configuration attempts:
     * 1. Hardware encoders supporting the target size + Surface input (VBR_FULL -> BASELINE_COMPAT -> MINIMAL_CORE)
     * 2. Software encoders (`c2.android.avc.encoder`, `OMX.google.h264.encoder`) supporting target size + Surface
     * 3. Hardware encoders supporting target size + YUV420 ByteBuffer (zero Surface/Gralloc dependency)
     * 4. Software encoders supporting target size + YUV420 ByteBuffer (universal fallback)
     * 5. Codecs whose VideoCapabilities reported unsupported size (last-resort minimal attempt)
     * 6. Synthetic `<default-avc>` fallback if the device codec list was empty or fully excluded.
     */
    fun buildAttemptPlan(
        codecs: List<CodecDescriptor>,
        excludedCandidateKeys: Set<String> = emptySet()
    ): List<AttemptPlan> {
        val nonAliases = codecs.filterNot { it.isAlias }
        val pool = if (nonAliases.isNotEmpty()) nonAliases else codecs

        val hwSupported = pool.filter { !it.isSoftware && it.supportsTargetSize }
        val swSupported = pool.filter { it.isSoftware && it.supportsTargetSize }
            .sortedBy { swPriority(it.name) }
        val swUnsupported = pool.filter { it.isSoftware && !it.supportsTargetSize }
            .sortedBy { swPriority(it.name) }
        val hwUnsupported = pool.filter { !it.isSoftware && !it.supportsTargetSize }

        val plans = ArrayList<AttemptPlan>(16)

        fun appendSurfacePlans(codec: CodecDescriptor, includeRichTiers: Boolean) {
            if (!codec.supportsSurface) return
            val key = "${codec.name}|${InputMode.SURFACE.name}"
            if (key in excludedCandidateKeys) return

            if (includeRichTiers && !codec.isSoftware && isMediaTekCodecName(codec.name) && codec.supportsCbr) {
                plans.add(
                    AttemptPlan(
                        codecName = codec.name,
                        isSoftware = false,
                        inputMode = InputMode.SURFACE,
                        formatTier = FormatTier.CBR_LOW_LATENCY,
                        colorFormat = COLOR_FORMAT_SURFACE,
                        enableVbr = false,
                        enableProfileBaselineL31 = codec.supportsBaselineL31,
                        enableLowLatency = codec.supportsLowLatency,
                        enableMaxBFramesZero = true,
                        enableCbr = true
                    )
                )
            }
            if (includeRichTiers && !codec.isSoftware && (codec.supportsVbr || codec.supportsLowLatency)) {
                plans.add(
                    AttemptPlan(
                        codecName = codec.name,
                        isSoftware = false,
                        inputMode = InputMode.SURFACE,
                        formatTier = FormatTier.VBR_FULL,
                        colorFormat = COLOR_FORMAT_SURFACE,
                        enableVbr = codec.supportsVbr,
                        enableProfileBaselineL31 = codec.supportsBaselineL31,
                        enableLowLatency = codec.supportsLowLatency,
                        enableMaxBFramesZero = true
                    )
                )
            }
            if (includeRichTiers && codec.supportsBaselineL31) {
                plans.add(
                    AttemptPlan(
                        codecName = codec.name,
                        isSoftware = codec.isSoftware,
                        inputMode = InputMode.SURFACE,
                        formatTier = FormatTier.BASELINE_COMPAT,
                        colorFormat = COLOR_FORMAT_SURFACE,
                        enableVbr = false,
                        enableProfileBaselineL31 = true,
                        enableLowLatency = false,
                        enableMaxBFramesZero = false
                    )
                )
            }
            plans.add(
                AttemptPlan(
                    codecName = codec.name,
                    isSoftware = codec.isSoftware,
                    inputMode = InputMode.SURFACE,
                    formatTier = FormatTier.MINIMAL_CORE,
                    colorFormat = COLOR_FORMAT_SURFACE,
                    enableVbr = false,
                    enableProfileBaselineL31 = false,
                    enableLowLatency = false,
                    enableMaxBFramesZero = false
                )
            )
        }

        fun appendYuvPlans(codec: CodecDescriptor, includeBaselineTier: Boolean) {
            if (codec.supportedYuvFormats.isEmpty()) return
            val key = "${codec.name}|${InputMode.YUV_BYTE_BUFFER.name}"
            if (key in excludedCandidateKeys) return

            for ((idx, fmt) in codec.supportedYuvFormats.withIndex()) {
                if (idx == 0 && includeBaselineTier && codec.supportsBaselineL31) {
                    plans.add(
                        AttemptPlan(
                            codecName = codec.name,
                            isSoftware = codec.isSoftware,
                            inputMode = InputMode.YUV_BYTE_BUFFER,
                            formatTier = FormatTier.BASELINE_COMPAT,
                            colorFormat = fmt,
                            enableVbr = false,
                            enableProfileBaselineL31 = true,
                            enableLowLatency = false,
                            enableMaxBFramesZero = false
                        )
                    )
                }
                plans.add(
                    AttemptPlan(
                        codecName = codec.name,
                        isSoftware = codec.isSoftware,
                        inputMode = InputMode.YUV_BYTE_BUFFER,
                        formatTier = FormatTier.MINIMAL_CORE,
                        colorFormat = fmt,
                        enableVbr = false,
                        enableProfileBaselineL31 = false,
                        enableLowLatency = false,
                        enableMaxBFramesZero = false
                    )
                )
            }
        }

        for (c in hwSupported) appendSurfacePlans(c, includeRichTiers = true)
        for (c in swSupported) appendSurfacePlans(c, includeRichTiers = true)
        for (c in hwSupported) appendYuvPlans(c, includeBaselineTier = true)
        for (c in swSupported) appendYuvPlans(c, includeBaselineTier = true)

        // Last-resort attempts for codecs whose VideoCapabilities rejected target dimensions
        for (c in swUnsupported) {
            appendSurfacePlans(c, includeRichTiers = false)
            appendYuvPlans(c, includeBaselineTier = false)
        }
        for (c in hwUnsupported) {
            appendSurfacePlans(c, includeRichTiers = false)
            appendYuvPlans(c, includeBaselineTier = false)
        }

        if (plans.isEmpty()) {
            plans.add(
                AttemptPlan(
                    codecName = DEFAULT_FALLBACK_CODEC,
                    isSoftware = false,
                    inputMode = InputMode.SURFACE,
                    formatTier = FormatTier.MINIMAL_CORE,
                    colorFormat = COLOR_FORMAT_SURFACE,
                    enableVbr = false,
                    enableProfileBaselineL31 = false,
                    enableLowLatency = false,
                    enableMaxBFramesZero = false
                )
            )
        }
        return plans
    }

    private fun swPriority(name: String): Int {
        val lower = name.lowercase()
        return when {
            lower == "c2.android.avc.encoder" -> 0
            lower.startsWith("c2.android.") -> 1
            lower == "omx.google.h264.encoder" -> 2
            lower.startsWith("omx.google.") -> 3
            else -> 4
        }
    }
}

/**
 * Studio-range BT.601 ARGB_8888 -> YUV420 converter supporting arbitrary Image plane strides
 * (`pixelStride=1` planar I420, `pixelStride=2` semi-planar NV12/NV21) as well as flat ByteBuffers.
 */
object ArgbToYuv420Converter {

    fun writeToPlanes(
        argb: IntArray,
        width: Int,
        height: Int,
        yBuf: ByteBuffer,
        yRowStride: Int,
        yPixelStride: Int,
        uBuf: ByteBuffer,
        uRowStride: Int,
        uPixelStride: Int,
        vBuf: ByteBuffer,
        vRowStride: Int,
        vPixelStride: Int
    ) {
        val yLimit = yBuf.limit()
        val uLimit = uBuf.limit()
        val vLimit = vBuf.limit()

        for (j in 0 until height) {
            val rowOffset = j * width
            val yRowOffset = j * yRowStride
            for (i in 0 until width) {
                val px = argb[rowOffset + i]
                val r = (px ushr 16) and 0xFF
                val g = (px ushr 8) and 0xFF
                val b = px and 0xFF
                val y = (((66 * r + 129 * g + 25 * b + 128) shr 8) + 16).coerceIn(16, 235)
                val yIdx = yRowOffset + i * yPixelStride
                if (yIdx in 0 until yLimit) {
                    yBuf.put(yIdx, y.toByte())
                }
            }
        }

        val halfW = width / 2
        val halfH = height / 2
        for (cj in 0 until halfH) {
            val row0 = (cj * 2) * width
            val row1 = (cj * 2 + 1) * width
            val uRowOffset = cj * uRowStride
            val vRowOffset = cj * vRowStride
            for (ci in 0 until halfW) {
                val col0 = ci * 2
                val p00 = argb[row0 + col0]
                val p01 = argb[row0 + col0 + 1]
                val p10 = argb[row1 + col0]
                val p11 = argb[row1 + col0 + 1]
                val r = (((p00 ushr 16) and 0xFF) + ((p01 ushr 16) and 0xFF) +
                    ((p10 ushr 16) and 0xFF) + ((p11 ushr 16) and 0xFF) + 2) ushr 2
                val g = (((p00 ushr 8) and 0xFF) + ((p01 ushr 8) and 0xFF) +
                    ((p10 ushr 8) and 0xFF) + ((p11 ushr 8) and 0xFF) + 2) ushr 2
                val b = ((p00 and 0xFF) + (p01 and 0xFF) + (p10 and 0xFF) + (p11 and 0xFF) + 2) ushr 2

                val u = (((-38 * r - 74 * g + 112 * b + 128) shr 8) + 128).coerceIn(16, 240)
                val v = (((112 * r - 94 * g - 18 * b + 128) shr 8) + 128).coerceIn(16, 240)

                val uIdx = uRowOffset + ci * uPixelStride
                if (uIdx in 0 until uLimit) {
                    uBuf.put(uIdx, u.toByte())
                }
                val vIdx = vRowOffset + ci * vPixelStride
                if (vIdx in 0 until vLimit) {
                    vBuf.put(vIdx, v.toByte())
                }
            }
        }
    }

    /** Writes contiguous NV12 (`Y` plane followed by interleaved `UV` plane) and returns total bytes written. */
    fun writeNv12(argb: IntArray, width: Int, height: Int, dst: ByteBuffer): Int {
        val ySize = width * height
        val total = ySize + ySize / 2
        if (dst.capacity() < total) return 0
        dst.clear()
        val uvSlice = dst.duplicate().apply {
            position(ySize)
            limit(total)
        }.slice()
        val vSlice = uvSlice.duplicate().apply {
            position(1)
            limit(uvSlice.capacity())
        }.slice()
        writeToPlanes(
            argb = argb,
            width = width,
            height = height,
            yBuf = dst,
            yRowStride = width,
            yPixelStride = 1,
            uBuf = uvSlice,
            uRowStride = width,
            uPixelStride = 2,
            vBuf = vSlice,
            vRowStride = width,
            vPixelStride = 2
        )
        dst.position(0)
        dst.limit(total)
        return total
    }

    /** Writes contiguous I420 (`Y`, then `U`, then `V`) and returns total bytes written. */
    fun writeI420(argb: IntArray, width: Int, height: Int, dst: ByteBuffer): Int {
        val ySize = width * height
        val uvSize = ySize / 4
        val total = ySize + uvSize * 2
        if (dst.capacity() < total) return 0
        dst.clear()
        val uSlice = dst.duplicate().apply {
            position(ySize)
            limit(ySize + uvSize)
        }.slice()
        val vSlice = dst.duplicate().apply {
            position(ySize + uvSize)
            limit(total)
        }.slice()
        writeToPlanes(
            argb = argb,
            width = width,
            height = height,
            yBuf = dst,
            yRowStride = width,
            yPixelStride = 1,
            uBuf = uSlice,
            uRowStride = width / 2,
            uPixelStride = 1,
            vBuf = vSlice,
            vRowStride = width / 2,
            vPixelStride = 1
        )
        dst.position(0)
        dst.limit(total)
        return total
    }
}
