// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.stream

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.ByteBuffer

class AndroidH264CodecPolicyTest {

    @Test
    fun huaweiHardwareRejecting848x480PrioritizesSoftwareCodecFirst() {
        val codecs = listOf(
            H264CodecSelectionPolicy.CodecDescriptor(
                name = "OMX.hisi.video.encoder.avc",
                isSoftware = false,
                supportsTargetSize = false, // e.g., 32px/64px width alignment rejects 848x480
                supportsSurface = true,
                supportedYuvFormats = listOf(H264CodecSelectionPolicy.COLOR_FORMAT_YUV420_SEMIPLANAR),
                supportsVbr = true,
                supportsBaselineL31 = true,
                supportsLowLatency = false
            ),
            H264CodecSelectionPolicy.CodecDescriptor(
                name = "OMX.google.h264.encoder",
                isSoftware = true,
                supportsTargetSize = true,
                supportsSurface = true,
                supportedYuvFormats = listOf(H264CodecSelectionPolicy.COLOR_FORMAT_YUV420_FLEXIBLE),
                supportsVbr = false,
                supportsBaselineL31 = true,
                supportsLowLatency = false
            ),
            H264CodecSelectionPolicy.CodecDescriptor(
                name = "c2.android.avc.encoder",
                isSoftware = true,
                supportsTargetSize = true,
                supportsSurface = true,
                supportedYuvFormats = listOf(
                    H264CodecSelectionPolicy.COLOR_FORMAT_YUV420_FLEXIBLE,
                    H264CodecSelectionPolicy.COLOR_FORMAT_YUV420_SEMIPLANAR
                ),
                supportsVbr = false,
                supportsBaselineL31 = true,
                supportsLowLatency = false
            )
        )

        val plan = H264CodecSelectionPolicy.buildAttemptPlan(codecs)
        assertTrue(plan.isNotEmpty())
        // First choice must be c2.android.avc.encoder (supports 848x480), NOT the unsupported HW codec
        assertEquals("c2.android.avc.encoder", plan[0].codecName)
        assertEquals(H264CodecSelectionPolicy.InputMode.SURFACE, plan[0].inputMode)
        assertEquals(H264CodecSelectionPolicy.FormatTier.BASELINE_COMPAT, plan[0].formatTier)
        assertFalse(plan[0].enableLowLatency)
        assertFalse(plan[0].enableMaxBFramesZero)
        assertFalse(plan[0].enableVbr)

        // Minimal core tier immediately follows for c2.android.avc.encoder with zero optional keys
        assertEquals("c2.android.avc.encoder", plan[1].codecName)
        assertEquals(H264CodecSelectionPolicy.FormatTier.MINIMAL_CORE, plan[1].formatTier)
        assertFalse(plan[1].enableProfileBaselineL31)
        assertFalse(plan[1].enableLowLatency)
        assertFalse(plan[1].enableMaxBFramesZero)
        assertFalse(plan[1].enableVbr)

        // YUV fallback must also be present for c2.android.avc.encoder
        assertTrue(plan.any {
            it.codecName == "c2.android.avc.encoder" &&
                it.inputMode == H264CodecSelectionPolicy.InputMode.YUV_BYTE_BUFFER &&
                it.formatTier == H264CodecSelectionPolicy.FormatTier.MINIMAL_CORE
        })
    }

    @Test
    fun runtimeExcludedHardwareSurfaceFallsBackToSoftwareSurfaceAndYuv() {
        val codecs = listOf(
            H264CodecSelectionPolicy.CodecDescriptor(
                name = "OMX.hisi.video.encoder.avc",
                isSoftware = false,
                supportsTargetSize = true,
                supportsSurface = true,
                supportedYuvFormats = listOf(H264CodecSelectionPolicy.COLOR_FORMAT_YUV420_SEMIPLANAR),
                supportsVbr = true,
                supportsBaselineL31 = true,
                supportsLowLatency = true
            ),
            H264CodecSelectionPolicy.CodecDescriptor(
                name = "c2.android.avc.encoder",
                isSoftware = true,
                supportsTargetSize = true,
                supportsSurface = true,
                supportedYuvFormats = listOf(H264CodecSelectionPolicy.COLOR_FORMAT_YUV420_FLEXIBLE),
                supportsVbr = false,
                supportsBaselineL31 = true,
                supportsLowLatency = false
            )
        )

        // Initially HW Surface is first (VBR_FULL -> BASELINE_COMPAT -> MINIMAL_CORE)
        val initial = H264CodecSelectionPolicy.buildAttemptPlan(codecs)
        assertEquals("OMX.hisi.video.encoder.avc", initial[0].codecName)
        assertEquals(H264CodecSelectionPolicy.FormatTier.VBR_FULL, initial[0].formatTier)
        assertEquals(H264CodecSelectionPolicy.FormatTier.BASELINE_COMPAT, initial[1].formatTier)
        assertFalse(initial[1].enableLowLatency)
        assertFalse(initial[1].enableMaxBFramesZero)
        assertEquals(H264CodecSelectionPolicy.FormatTier.MINIMAL_CORE, initial[2].formatTier)
        assertFalse(initial[2].enableProfileBaselineL31)

        // After HW Surface fails at runtime (e.g., lockCanvas/GraphicBuffer IllegalArgumentException),
        // excluding "OMX.hisi.video.encoder.avc|SURFACE" immediately promotes c2.android.avc.encoder|SURFACE
        val afterHwSurfaceFail = H264CodecSelectionPolicy.buildAttemptPlan(
            codecs,
            excludedCandidateKeys = setOf("OMX.hisi.video.encoder.avc|SURFACE")
        )
        assertFalse(afterHwSurfaceFail.any { it.candidateKey == "OMX.hisi.video.encoder.avc|SURFACE" })
        assertEquals("c2.android.avc.encoder", afterHwSurfaceFail[0].codecName)
        assertEquals(H264CodecSelectionPolicy.InputMode.SURFACE, afterHwSurfaceFail[0].inputMode)

        // If ALL Surface candidates fail, promotes YUV ByteBuffer (HW YUV then SW YUV)
        val afterAllSurfaceFail = H264CodecSelectionPolicy.buildAttemptPlan(
            codecs,
            excludedCandidateKeys = setOf(
                "OMX.hisi.video.encoder.avc|SURFACE",
                "c2.android.avc.encoder|SURFACE"
            )
        )
        assertEquals("OMX.hisi.video.encoder.avc", afterAllSurfaceFail[0].codecName)
        assertEquals(H264CodecSelectionPolicy.InputMode.YUV_BYTE_BUFFER, afterAllSurfaceFail[0].inputMode)
        assertTrue(afterAllSurfaceFail.any {
            it.codecName == "c2.android.avc.encoder" &&
                it.inputMode == H264CodecSelectionPolicy.InputMode.YUV_BYTE_BUFFER
        })
    }

    @Test
    fun emptyCodecListYieldsDefaultSurfaceMinimalFallback() {
        val plan = H264CodecSelectionPolicy.buildAttemptPlan(emptyList())
        assertEquals(1, plan.size)
        assertEquals(H264CodecSelectionPolicy.DEFAULT_FALLBACK_CODEC, plan[0].codecName)
        assertEquals(H264CodecSelectionPolicy.FormatTier.MINIMAL_CORE, plan[0].formatTier)
        assertFalse(plan[0].enableProfileBaselineL31)
        assertFalse(plan[0].enableLowLatency)
        assertFalse(plan[0].enableMaxBFramesZero)
    }

    @Test
    fun argbToYuv420ProducesAccurateStudioRangeNv12AndI420WithStrides() {
        val w = 4
        val h = 2
        // Top-left 2x2 pure white, top-right 2x2 pure black
        val white = 0xFFFFFFFF.toInt()
        val black = 0xFF000000.toInt()
        val argb = intArrayOf(
            white, white, black, black,
            white, white, black, black
        )

        // 1. Flat NV12
        val nv12 = ByteBuffer.allocate(w * h * 3 / 2)
        val nv12Bytes = ArgbToYuv420Converter.writeNv12(argb, w, h, nv12)
        assertEquals(12, nv12Bytes)
        assertEquals(235, nv12.get(0).toInt() and 0xFF) // white Y
        assertEquals(16, nv12.get(2).toInt() and 0xFF)  // black Y
        assertEquals(128, nv12.get(8).toInt() and 0xFF) // white U
        assertEquals(128, nv12.get(9).toInt() and 0xFF) // white V
        assertEquals(128, nv12.get(10).toInt() and 0xFF) // black U
        assertEquals(128, nv12.get(11).toInt() and 0xFF) // black V

        // 2. Flat I420 with pure red (255, 0, 0) -> Y≈82, U≈90, V≈240
        val red = 0xFFFF0000.toInt()
        val redArgb = IntArray(w * h) { red }
        val i420 = ByteBuffer.allocate(w * h * 3 / 2)
        val i420Bytes = ArgbToYuv420Converter.writeI420(redArgb, w, h, i420)
        assertEquals(12, i420Bytes)
        val redY = i420.get(0).toInt() and 0xFF
        val redU = i420.get(8).toInt() and 0xFF
        val redV = i420.get(10).toInt() and 0xFF
        assertTrue("Expected red Y in 78..85, got $redY", redY in 78..85)
        assertTrue("Expected red U in 86..94, got $redU", redU in 86..94)
        assertTrue("Expected red V in 236..240, got $redV", redV in 236..240)

        // 3. Padded plane strides (simulating Android Image with rowStride > width)
        val yBuf = ByteBuffer.allocate(16) // rowStride = 8, height = 2
        val uBuf = ByteBuffer.allocate(8)  // rowStride = 8, pixelStride = 2
        val vBuf = ByteBuffer.allocate(8)
        ArgbToYuv420Converter.writeToPlanes(
            argb = argb,
            width = w,
            height = h,
            yBuf = yBuf,
            yRowStride = 8,
            yPixelStride = 1,
            uBuf = uBuf,
            uRowStride = 8,
            uPixelStride = 2,
            vBuf = vBuf,
            vRowStride = 8,
            vPixelStride = 2
        )
        assertEquals(235, yBuf.get(0).toInt() and 0xFF)
        assertEquals(16, yBuf.get(2).toInt() and 0xFF)
        assertEquals(235, yBuf.get(8).toInt() and 0xFF) // second row at stride=8
        assertEquals(16, yBuf.get(10).toInt() and 0xFF)
        assertEquals(128, uBuf.get(0).toInt() and 0xFF)
        assertEquals(128, uBuf.get(2).toInt() and 0xFF)
    }

    @Test
    fun mediaTekHardwareEncoderPrefersCbrLowLatencyWhileNonMediaTekStaysVbr() {
        val mtkCodec = H264CodecSelectionPolicy.CodecDescriptor(
            name = "c2.mtk.avc.encoder",
            isSoftware = false,
            supportsTargetSize = true,
            supportsSurface = true,
            supportedYuvFormats = listOf(H264CodecSelectionPolicy.COLOR_FORMAT_YUV420_SEMIPLANAR),
            supportsVbr = true,
            supportsCbr = true,
            supportsBaselineL31 = true,
            supportsLowLatency = true
        )
        val mtkPlan = H264CodecSelectionPolicy.buildAttemptPlan(listOf(mtkCodec))
        assertEquals("c2.mtk.avc.encoder", mtkPlan[0].codecName)
        assertEquals(H264CodecSelectionPolicy.FormatTier.CBR_LOW_LATENCY, mtkPlan[0].formatTier)
        assertTrue(mtkPlan[0].enableCbr)
        assertFalse(mtkPlan[0].enableVbr)
        assertTrue(mtkPlan[0].isMediaTekHardware)
        // VBR_FULL remains immediately available as a fallback if MediaTek CBR fails configure
        assertEquals(H264CodecSelectionPolicy.FormatTier.VBR_FULL, mtkPlan[1].formatTier)
        assertTrue(mtkPlan[1].enableVbr)
        assertFalse(mtkPlan[1].enableCbr)

        // Legacy OMX MediaTek without CBR falls back cleanly to VBR_FULL
        val mtkNoCbr = mtkCodec.copy(name = "OMX.MTK.VIDEO.ENCODER.AVC", supportsCbr = false)
        val mtkNoCbrPlan = H264CodecSelectionPolicy.buildAttemptPlan(listOf(mtkNoCbr))
        assertEquals(H264CodecSelectionPolicy.FormatTier.VBR_FULL, mtkNoCbrPlan[0].formatTier)
        assertTrue(mtkNoCbrPlan[0].isMediaTekHardware)
        assertFalse(mtkNoCbrPlan.any { it.enableCbr })

        // Non-MediaTek Qualcomm hardware encoder stays 100% unchanged on VBR_FULL (never uses CBR_LOW_LATENCY)
        val qtiCodec = mtkCodec.copy(name = "c2.qti.avc.encoder", supportsCbr = true)
        val qtiPlan = H264CodecSelectionPolicy.buildAttemptPlan(listOf(qtiCodec))
        assertEquals("c2.qti.avc.encoder", qtiPlan[0].codecName)
        assertEquals(H264CodecSelectionPolicy.FormatTier.VBR_FULL, qtiPlan[0].formatTier)
        assertTrue(qtiPlan[0].enableVbr)
        assertFalse(qtiPlan[0].enableCbr)
        assertFalse(qtiPlan[0].isMediaTekHardware)
        assertFalse(qtiPlan.any { it.formatTier == H264CodecSelectionPolicy.FormatTier.CBR_LOW_LATENCY })
    }

    @Test
    fun recommendedAvcLevelScalesUpForHighResZeeho60Fps() {
        assertEquals(
            H264CodecSelectionPolicy.AvcLevelTier.LEVEL_3_1,
            H264CodecSelectionPolicy.recommendedAvcLevel(848, 480, 30)
        )
        assertEquals(
            H264CodecSelectionPolicy.AvcLevelTier.LEVEL_3_1,
            H264CodecSelectionPolicy.recommendedAvcLevel(1024, 600, 25)
        )
        assertEquals(
            H264CodecSelectionPolicy.AvcLevelTier.LEVEL_4_0,
            H264CodecSelectionPolicy.recommendedAvcLevel(1024, 480, 60)
        )
        assertEquals(
            H264CodecSelectionPolicy.AvcLevelTier.LEVEL_4_0,
            H264CodecSelectionPolicy.recommendedAvcLevel(1600, 770, 30)
        )
        // 1600x770 @ 60 FPS = 4900 * 60 = 294,000 MB/s (> Level 4.0 245,760 MB/s ceiling)
        assertEquals(
            H264CodecSelectionPolicy.AvcLevelTier.LEVEL_4_2,
            H264CodecSelectionPolicy.recommendedAvcLevel(1600, 770, 60)
        )
        // 2048x968 @ 60 FPS = 7808 * 60 = 468,480 MB/s (fits Level 4.2 522,240 MB/s)
        assertEquals(
            H264CodecSelectionPolicy.AvcLevelTier.LEVEL_4_2,
            H264CodecSelectionPolicy.recommendedAvcLevel(2048, 968, 60)
        )
    }

    @Test
    fun mediaTekVbrEffectiveBitrateStepsDownBoundedWhileCbrAndQualcommStayUnscaled() {
        // Step 0 starts with 0.78x VBR headroom (~702 kbps at 900k L0, ~575 kbps at 738k L1)
        assertEquals(
            702_000,
            H264CodecSelectionPolicy.effectiveConfiguredBitrate(
                targetBitrateBps = 900_000,
                isMediaTekHardware = true,
                isCbrMode = false,
                mtkVbrScaleStep = 0
            )
        )
        // Step 1 scales down to 0.58x (~428 kbps at 738k L1) so MediaTek VBR raises QP cleanly
        assertEquals(
            428_040,
            H264CodecSelectionPolicy.effectiveConfiguredBitrate(
                targetBitrateBps = 738_000,
                isMediaTekHardware = true,
                isCbrMode = false,
                mtkVbrScaleStep = 1
            )
        )
        // Step 2 scales down to 0.44x (~324 kbps at 738k), and out-of-range steps clamp cleanly (>=320 kbps floor)
        assertEquals(
            324_720,
            H264CodecSelectionPolicy.effectiveConfiguredBitrate(
                targetBitrateBps = 738_000,
                isMediaTekHardware = true,
                isCbrMode = false,
                mtkVbrScaleStep = 2
            )
        )
        assertEquals(
            320_000,
            H264CodecSelectionPolicy.effectiveConfiguredBitrate(
                targetBitrateBps = 450_000,
                isMediaTekHardware = true,
                isCbrMode = false,
                mtkVbrScaleStep = 99
            )
        )
        // CBR MediaTek and non-MediaTek encoders never apply VBR compensation scaling
        assertEquals(
            738_000,
            H264CodecSelectionPolicy.effectiveConfiguredBitrate(
                targetBitrateBps = 738_000,
                isMediaTekHardware = true,
                isCbrMode = true,
                mtkVbrScaleStep = 2
            )
        )
        assertEquals(
            738_000,
            H264CodecSelectionPolicy.effectiveConfiguredBitrate(
                targetBitrateBps = 738_000,
                isMediaTekHardware = false,
                isCbrMode = false,
                mtkVbrScaleStep = 2
            )
        )
    }

    @Test
    fun selectOutputFrameDrainsBacklogsWithoutBreakingPFrameReferenceChain() {
        data class StubFrame(val id: String, val key: Boolean)

        // 1. Normal fast path (0 pre-drained, 1 post-drained P-frame)
        val fast = H264CodecSelectionPolicy.selectOutputFrame(
            preDrained = emptyList(),
            postDrained = listOf(StubFrame("P1", false)),
            wasAwaitingRecoveryIdr = false,
            isKeyframe = { it.key }
        )
        assertEquals("P1", fast.selectedFrame?.id)
        assertFalse(fast.awaitingRecoveryIdr)

        // 2. Steady 1-frame async pipeline (1 pre-drained P-frame, 0 post-drained)
        val asyncPipe = H264CodecSelectionPolicy.selectOutputFrame(
            preDrained = listOf(StubFrame("P2", false)),
            postDrained = emptyList(),
            wasAwaitingRecoveryIdr = false,
            isKeyframe = { it.key }
        )
        assertEquals("P2", asyncPipe.selectedFrame?.id)
        assertFalse(asyncPipe.awaitingRecoveryIdr)

        // 3. Multi-P backlog ([P3, P4] with no IDR yet): emits contiguous P3 now and demands recovery IDR next
        val multiP = H264CodecSelectionPolicy.selectOutputFrame(
            preDrained = listOf(StubFrame("P3", false), StubFrame("P4", false)),
            postDrained = emptyList(),
            wasAwaitingRecoveryIdr = false,
            isKeyframe = { it.key }
        )
        assertEquals("P3", multiP.selectedFrame?.id)
        assertTrue(multiP.awaitingRecoveryIdr)

        // 4. While awaiting recovery IDR, stale P-frames are suppressed so decoder never sees broken references
        val staleP = H264CodecSelectionPolicy.selectOutputFrame(
            preDrained = listOf(StubFrame("P5", false)),
            postDrained = emptyList(),
            wasAwaitingRecoveryIdr = true,
            isKeyframe = { it.key }
        )
        assertEquals(null, staleP.selectedFrame)
        assertTrue(staleP.awaitingRecoveryIdr)

        // 5. Recovery IDR arrives in postDrained after pre-draining stale P-frames: snaps straight to live IDR
        val snappedIdr = H264CodecSelectionPolicy.selectOutputFrame(
            preDrained = listOf(StubFrame("P6", false)),
            postDrained = listOf(StubFrame("IDR7", true)),
            wasAwaitingRecoveryIdr = true,
            isKeyframe = { it.key }
        )
        assertEquals("IDR7", snappedIdr.selectedFrame?.id)
        assertFalse(snappedIdr.awaitingRecoveryIdr)

        // 6. If a trailing P-frame after an IDR had to be discarded ([IDR8, P9]), single-frame selector marks awaiting IDR
        val trailingPDiscarded = H264CodecSelectionPolicy.selectOutputFrame(
            preDrained = listOf(StubFrame("IDR8", true), StubFrame("P9", false)),
            postDrained = emptyList(),
            wasAwaitingRecoveryIdr = false,
            isKeyframe = { it.key }
        )
        assertEquals("IDR8", trailingPDiscarded.selectedFrame?.id)
        assertTrue(trailingPDiscarded.awaitingRecoveryIdr)

        // 7. Push-mode selectOutputFrames emits 1-frame catch-up ([P10] + [P11]) contiguously without dropping P11!
        val catchUpPair = H264CodecSelectionPolicy.selectOutputFrames(
            preDrained = listOf(StubFrame("P10", false)),
            postDrained = listOf(StubFrame("P11", false)),
            wasAwaitingRecoveryIdr = false,
            isKeyframe = { it.key }
        )
        assertEquals(listOf("P10", "P11"), catchUpPair.selectedFrames.map { it.id })
        assertFalse(catchUpPair.awaitingRecoveryIdr)

        // 8. Push-mode >=3-frame stall ([P12, P13, P14]) emits P12 and arms recovery IDR
        val deepStall = H264CodecSelectionPolicy.selectOutputFrames(
            preDrained = listOf(StubFrame("P12", false), StubFrame("P13", false)),
            postDrained = listOf(StubFrame("P14", false)),
            wasAwaitingRecoveryIdr = false,
            isKeyframe = { it.key }
        )
        assertEquals(listOf("P12"), deepStall.selectedFrames.map { it.id })
        assertTrue(deepStall.awaitingRecoveryIdr)
    }

    @Test
    fun encoderStallTrackerDetectsFastEmptyAndSlowBlockingStallsWithoutFalsePositives() {
        val tracker = H264CodecSelectionPolicy.EncoderStallTracker()

        // 1. Startup 1-frame empty warmup (65ms) followed by real output must never trip
        assertFalse(tracker.recordEmptySubmit(10.000, 10.065).isStalled)
        tracker.recordOutputProduced()

        // 2. Brief 2-frame empty hiccup (90ms total) must not trip
        assertFalse(tracker.recordEmptySubmit(11.000, 11.045).isStalled)
        assertFalse(tracker.recordEmptySubmit(11.066, 11.111).isStalled)
        tracker.recordOutputProduced()

        // 3. Long idle pause (>4s) resets streak so isolated empty frames across parked gaps never trip
        assertFalse(tracker.recordEmptySubmit(20.000, 20.045).isStalled)
        val afterIdleGap = tracker.recordEmptySubmit(30.000, 30.045)
        assertFalse(afterIdleGap.isStalled)
        assertEquals(1, afterIdleGap.consecutiveEmptySubmits)
        tracker.recordOutputProduced()

        // 4. Rapid-empty stall (~45ms calls every 67ms returning 0 frames): trips once >=5 submits & >=1.5s span
        var rapidStalledAt = -1
        var t = 40.0
        for (i in 1..30) {
            val res = tracker.recordEmptySubmit(t, t + 0.045)
            if (res.isStalled) {
                rapidStalledAt = i
                assertTrue(res.consecutiveEmptySubmits >= 5)
                assertTrue(res.spanSec >= 1.5)
                break
            }
            t += 0.067
        }
        assertTrue("Expected rapid-empty stall within 30 frames, got $rapidStalledAt", rapidStalledAt in 5..25)
        tracker.recordOutputProduced()

        // 5. Slow-blocking BufferQueue stall (Issues #106/#109: ~0.9s/call returning 0 frames): trips on 2nd call
        val slow1 = tracker.recordEmptySubmit(100.0, 100.9)
        assertFalse(slow1.isStalled)
        val slow2 = tracker.recordEmptySubmit(100.9, 101.8)
        assertTrue(slow2.isStalled)
        assertEquals(2, slow2.consecutiveEmptySubmits)
        assertTrue(slow2.cumulativeBlockedSec >= 1.2)
    }

    @Test
    fun shouldExcludeCandidateAfterErrorExcludesMidStreamStallsAndPromotesNextFallback() {
        val qtiSurfaceKey = "c2.qti.avc.encoder|SURFACE"
        val defaultKey = "${H264CodecSelectionPolicy.DEFAULT_FALLBACK_CODEC}|SURFACE"

        // First-frame failure always excludes immediately
        assertTrue(
            H264CodecSelectionPolicy.shouldExcludeCandidateAfterError(
                candidateKey = qtiSurfaceKey,
                failedBeforeFirstFrame = true,
                candidateCrashCount = 1
            )
        )
        // Single transient mid-stream error retries once before blacklisting
        assertFalse(
            H264CodecSelectionPolicy.shouldExcludeCandidateAfterError(
                candidateKey = qtiSurfaceKey,
                failedBeforeFirstFrame = false,
                candidateCrashCount = 1
            )
        )
        // Repeated mid-stream crash (e.g. emits 3 frames then dies) blacklists the candidate
        assertTrue(
            H264CodecSelectionPolicy.shouldExcludeCandidateAfterError(
                candidateKey = qtiSurfaceKey,
                failedBeforeFirstFrame = false,
                candidateCrashCount = 2
            )
        )
        // Null/blank/synthetic default fallback are never permanently blacklisted
        assertFalse(H264CodecSelectionPolicy.shouldExcludeCandidateAfterError(null, true, 5))
        assertFalse(H264CodecSelectionPolicy.shouldExcludeCandidateAfterError("", true, 5))
        assertFalse(H264CodecSelectionPolicy.shouldExcludeCandidateAfterError(defaultKey, true, 5))

        // Excluding stalled c2.qti.avc.encoder|SURFACE promotes SW Surface then HW YUV
        val qtiCodecs = listOf(
            H264CodecSelectionPolicy.CodecDescriptor(
                name = "c2.qti.avc.encoder",
                isSoftware = false,
                supportsTargetSize = true,
                supportsSurface = true,
                supportedYuvFormats = listOf(H264CodecSelectionPolicy.COLOR_FORMAT_YUV420_FLEXIBLE),
                supportsVbr = true,
                supportsBaselineL31 = true,
                supportsLowLatency = true
            ),
            H264CodecSelectionPolicy.CodecDescriptor(
                name = "c2.android.avc.encoder",
                isSoftware = true,
                supportsTargetSize = true,
                supportsSurface = true,
                supportedYuvFormats = listOf(H264CodecSelectionPolicy.COLOR_FORMAT_YUV420_FLEXIBLE),
                supportsVbr = false,
                supportsBaselineL31 = true,
                supportsLowLatency = false
            )
        )
        val afterStall = H264CodecSelectionPolicy.buildAttemptPlan(
            qtiCodecs,
            excludedCandidateKeys = setOf(qtiSurfaceKey)
        )
        assertEquals("c2.android.avc.encoder", afterStall[0].codecName)
        assertEquals(H264CodecSelectionPolicy.InputMode.SURFACE, afterStall[0].inputMode)
        assertTrue(afterStall.any {
            it.codecName == "c2.qti.avc.encoder" &&
                it.inputMode == H264CodecSelectionPolicy.InputMode.YUV_BYTE_BUFFER
        })
    }
}
