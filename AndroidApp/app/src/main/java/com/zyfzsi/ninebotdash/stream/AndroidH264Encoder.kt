// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.stream

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaFormat
import android.os.Build
import android.os.Bundle
import android.view.Surface
import com.zyfzsi.ninebotdash.core.stream.AnnexBHelper
import com.zyfzsi.ninebotdash.core.stream.NinebotDashboardModel
import java.io.ByteArrayOutputStream

data class EncodedH264Frame(
    val annexB: ByteArray,
    val isKeyframe: Boolean,
    val ptsUs: Long
)

/**
 * Multi-tier H.264 encoder targeting Ninebot 5-inch (`848x480`) and 7-inch (`1024x600`) TFT dashboards.
 *
 * Compatibility safeguards for Huawei HarmonyOS / HiSilicon / Qualcomm / MediaTek devices:
 * - Enumerates `MediaCodecList(REGULAR_CODECS)` and checks `VideoCapabilities.isSizeSupported(w, h)` so
 *   hardware codecs enforcing 32/64px width alignment (`848 % 32 == 16`) cleanly fall through.
 * - Separates rich optional keys (`KEY_BITRATE_MODE`, `KEY_LOW_LATENCY`, `KEY_MAX_B_FRAMES`) strictly into
 *   capability-gated `VBR_FULL` tier; `BASELINE_COMPAT` and `MINIMAL_CORE` NEVER pass Android 10+/11+
 *   extension keys (and `KEY_PREPEND_HEADER_TO_SYNC_FRAMES` is never required because [AnnexBHelper] always
 *   prepends SPS/PPS in software before every IDR).
 * - Automatically falls back from Hardware Surface -> Software Surface (`c2.android.avc.encoder` /
 *   `OMX.google.h264.encoder`) -> Hardware/Software YUV420 ByteBuffer (zero Surface/Gralloc dependency).
 */
class AndroidH264Encoder(
    val width: Int = 848,
    val height: Int = 480,
    fps: Int = 15,
    bitrate: Int = 700_000,
    private val fullRangeColor: Boolean = false,
    private val iFrameIntervalSec: Int = 2,
    private val mtkVbrScaleStep: Int = 0,
    excludedCandidateKeys: Set<String> = emptySet(),
    onDiagnostic: ((String) -> Unit)? = null
) {
    private val codec: MediaCodec
    private val inputSurface: Surface?
    private val eglSurfaceRenderer: EglBitmapSurfaceRenderer?
    private val activePlan: H264CodecSelectionPolicy.AttemptPlan
    private val bufferInfo = MediaCodec.BufferInfo()
    private val scalePaint = Paint(Paint.FILTER_BITMAP_FLAG)
    private val srcRect = Rect()
    private val dstRectF = RectF()

    private var yuvScaledBitmap: Bitmap? = null
    private var yuvScaledCanvas: Canvas? = null
    private var argbPixels: IntArray? = null

    private var cachedSpsPps: ByteArray? = null
    private var awaitingDroppedChainIdr = false
    private var released = false

    val activeCodecName: String
    val activeCandidateKey: String
    val activeCodecDescription: String
    val isMediaTekHardware: Boolean
    val isCbrMode: Boolean

    init {
        val descriptors = discoverAvcEncoders(width, height)
        val plans = H264CodecSelectionPolicy.buildAttemptPlan(descriptors, excludedCandidateKeys)
        val failures = ArrayList<String>(6)

        var chosenCodec: MediaCodec? = null
        var chosenSurface: Surface? = null
        var chosenEgl: EglBitmapSurfaceRenderer? = null
        var chosenPlan: H264CodecSelectionPolicy.AttemptPlan? = null
        var chosenActualName = ""

        for (plan in plans) {
            var c: MediaCodec? = null
            var surface: Surface? = null
            var egl: EglBitmapSurfaceRenderer? = null
            var started = false
            var stage = "create"
            try {
                c = if (plan.codecName == H264CodecSelectionPolicy.DEFAULT_FALLBACK_CODEC) {
                    MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
                } else {
                    MediaCodec.createByCodecName(plan.codecName)
                }
                val format = buildFormat(width, height, fps, bitrate, plan)
                stage = "configure"
                c.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
                if (plan.inputMode == H264CodecSelectionPolicy.InputMode.SURFACE) {
                    stage = "createInputSurface"
                    surface = c.createInputSurface()
                }
                stage = "start"
                c.start()
                started = true

                val actualName = runCatching { c.name }.getOrDefault(plan.codecName)
                val actualIsSoftware = plan.isSoftware || H264CodecSelectionPolicy.isKnownSoftwareCodecName(actualName)
                if (plan.inputMode == H264CodecSelectionPolicy.InputMode.SURFACE && !actualIsSoftware) {
                    stage = "createEglRenderer"
                    egl = EglBitmapSurfaceRenderer(surface!!, width, height)
                }

                chosenCodec = c
                chosenSurface = surface
                chosenEgl = egl
                chosenPlan = plan
                chosenActualName = actualName
                break
            } catch (t: Throwable) {
                runCatching { egl?.release() }
                if (started) {
                    runCatching { c?.stop() }
                }
                runCatching { c?.release() }
                runCatching { surface?.release() }
                val detail = t.message?.take(64)?.let { "${t.javaClass.simpleName}: $it" } ?: t.javaClass.simpleName
                if (failures.size < 6) {
                    failures.add("${plan.codecName}[${plan.shortTag}]@$stage($detail)")
                }
            }
        }

        if (chosenCodec == null || chosenPlan == null) {
            val summary = if (failures.isEmpty()) "无可用 AVC 编码器" else failures.joinToString("; ")
            throw IllegalStateException("H.264 编码器初始化全部失败：$summary")
        }

        codec = chosenCodec
        inputSurface = chosenSurface
        eglSurfaceRenderer = chosenEgl
        activePlan = chosenPlan
        activeCodecName = chosenActualName
        activeCandidateKey = chosenPlan.candidateKey
        val surfaceFeederTag = when {
            chosenPlan.inputMode != H264CodecSelectionPolicy.InputMode.SURFACE -> ""
            chosenEgl != null -> " · egl"
            else -> " · canvas"
        }
        activeCodecDescription = "$chosenActualName [${chosenPlan.shortTag}$surfaceFeederTag · ${width}x${height}]"
        isMediaTekHardware = !chosenPlan.isSoftware && H264CodecSelectionPolicy.isMediaTekCodecName(chosenActualName)
        isCbrMode = chosenPlan.enableCbr

        if (failures.isNotEmpty()) {
            onDiagnostic?.invoke("已跳过不兼容 H.264 编码方案（${failures.take(3).joinToString(" -> ")}），切换为 $activeCodecDescription")
        }
    }

    private fun discoverAvcEncoders(w: Int, h: Int): List<H264CodecSelectionPolicy.CodecDescriptor> {
        val list = ArrayList<H264CodecSelectionPolicy.CodecDescriptor>(8)
        val infos = runCatching {
            MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos
        }.getOrDefault(emptyArray())

        for (info in infos) {
            if (!info.isEncoder) continue
            val supportsAvc = info.supportedTypes.any { it.equals(MediaFormat.MIMETYPE_VIDEO_AVC, ignoreCase = true) }
            if (!supportsAvc) continue

            val caps = runCatching { info.getCapabilitiesForType(MediaFormat.MIMETYPE_VIDEO_AVC) }.getOrNull() ?: continue
            val colorFormats = caps.colorFormats ?: IntArray(0)
            val supportsSurface = colorFormats.contains(MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
            val yuvFormats = H264CodecSelectionPolicy.orderedSupportedYuvFormats(colorFormats)
            if (!supportsSurface && yuvFormats.isEmpty()) continue

            val isSoftware = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                info.isSoftwareOnly
            } else {
                H264CodecSelectionPolicy.isKnownSoftwareCodecName(info.name)
            }
            val isAlias = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) info.isAlias else false
            val supportsTargetSize = runCatching {
                caps.videoCapabilities?.isSizeSupported(w, h) ?: true
            }.getOrDefault(true)
            val supportsVbr = runCatching {
                caps.encoderCapabilities?.isBitrateModeSupported(MediaCodecInfo.EncoderCapabilities.BITRATE_MODE_VBR) ?: false
            }.getOrDefault(false)
            val supportsCbr = runCatching {
                caps.encoderCapabilities?.isBitrateModeSupported(MediaCodecInfo.EncoderCapabilities.BITRATE_MODE_CBR) ?: false
            }.getOrDefault(false)
            val supportsBaselineL31 = runCatching {
                caps.profileLevels?.any {
                    it.profile == MediaCodecInfo.CodecProfileLevel.AVCProfileBaseline &&
                        it.level >= MediaCodecInfo.CodecProfileLevel.AVCLevel31
                } ?: false
            }.getOrDefault(false)
            val supportsLowLatency = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                runCatching { caps.isFeatureSupported(MediaCodecInfo.CodecCapabilities.FEATURE_LowLatency) }.getOrDefault(false)
            } else {
                false
            }

            list.add(
                H264CodecSelectionPolicy.CodecDescriptor(
                    name = info.name,
                    isSoftware = isSoftware,
                    isAlias = isAlias,
                    supportsTargetSize = supportsTargetSize,
                    supportsSurface = supportsSurface,
                    supportedYuvFormats = yuvFormats,
                    supportsVbr = supportsVbr,
                    supportsBaselineL31 = supportsBaselineL31,
                    supportsLowLatency = supportsLowLatency,
                    supportsCbr = supportsCbr
                )
            )
        }
        return list
    }

    private fun buildFormat(
        w: Int,
        h: Int,
        fps: Int,
        bitrate: Int,
        plan: H264CodecSelectionPolicy.AttemptPlan
    ): MediaFormat {
        return MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, w, h).apply {
            val configuredBitrate = H264CodecSelectionPolicy.effectiveConfiguredBitrate(
                targetBitrateBps = bitrate,
                isMediaTekHardware = !plan.isSoftware && H264CodecSelectionPolicy.isMediaTekCodecName(plan.codecName),
                isCbrMode = plan.enableCbr,
                mtkVbrScaleStep = mtkVbrScaleStep
            )
            setInteger(MediaFormat.KEY_COLOR_FORMAT, plan.colorFormat)
            setInteger(MediaFormat.KEY_BIT_RATE, configuredBitrate)
            setInteger(MediaFormat.KEY_FRAME_RATE, fps)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, iFrameIntervalSec.coerceIn(1, 5))
            if (fullRangeColor && Build.VERSION.SDK_INT >= Build.VERSION_CODES.N &&
                (plan.enableProfileBaselineL31 || plan.enableVbr || plan.enableCbr)
            ) {
                setInteger(MediaFormat.KEY_COLOR_RANGE, MediaFormat.COLOR_RANGE_FULL)
            }
            if (plan.enableProfileBaselineL31) {
                setInteger(MediaFormat.KEY_PROFILE, MediaCodecInfo.CodecProfileLevel.AVCProfileBaseline)
                val avcLevel = when (H264CodecSelectionPolicy.recommendedAvcLevel(w, h, fps)) {
                    H264CodecSelectionPolicy.AvcLevelTier.LEVEL_3_1 -> MediaCodecInfo.CodecProfileLevel.AVCLevel31
                    H264CodecSelectionPolicy.AvcLevelTier.LEVEL_4_0 -> MediaCodecInfo.CodecProfileLevel.AVCLevel4
                    H264CodecSelectionPolicy.AvcLevelTier.LEVEL_4_2 -> MediaCodecInfo.CodecProfileLevel.AVCLevel42
                    H264CodecSelectionPolicy.AvcLevelTier.LEVEL_5_0 -> MediaCodecInfo.CodecProfileLevel.AVCLevel5
                }
                setInteger(MediaFormat.KEY_LEVEL, avcLevel)
            }
            if (plan.enableCbr) {
                setInteger(MediaFormat.KEY_BITRATE_MODE, MediaCodecInfo.EncoderCapabilities.BITRATE_MODE_CBR)
            } else if (plan.enableVbr) {
                setInteger(MediaFormat.KEY_BITRATE_MODE, MediaCodecInfo.EncoderCapabilities.BITRATE_MODE_VBR)
            }
            if (plan.enableMaxBFramesZero && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                setInteger(MediaFormat.KEY_MAX_B_FRAMES, 0)
            }
            if (plan.enableLowLatency && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                setInteger(MediaFormat.KEY_LOW_LATENCY, 1)
            }
        }
    }

    fun updateBitrate(newBitrateBps: Int, mtkScaleStepOverride: Int = mtkVbrScaleStep): Boolean {
        if (released) return false
        return runCatching {
            val configuredBitrate = H264CodecSelectionPolicy.effectiveConfiguredBitrate(
                targetBitrateBps = newBitrateBps,
                isMediaTekHardware = isMediaTekHardware,
                isCbrMode = isCbrMode,
                mtkVbrScaleStep = mtkScaleStepOverride
            )
            val params = Bundle().apply {
                putInt(MediaCodec.PARAMETER_KEY_VIDEO_BITRATE, configuredBitrate)
            }
            codec.setParameters(params)
            true
        }.getOrDefault(false)
    }

    /**
     * Push-mode encoder entry (`NinebotStreamer` 5-inch UDP / 7-inch KCP): drains ready output buffers
     * BEFORE touching `inputSurface` so transient background stalls can never deadlock `lockCanvas`,
     * and returns up to 2 contiguous frames on a 1-frame catch-up without dropping a valid P-frame.
     */
    fun encodeFrames(bitmap: Bitmap, ptsUs: Long, forceKeyframe: Boolean): List<EncodedH264Frame> {
        if (released) return emptyList()

        val preDrained = drainAvailableFrames(waitFirstFrameBudgetNs = 0L, fallbackPtsUs = ptsUs)
        val hasMultiFrameBacklog = preDrained.size >= 2 && !preDrained.last().isKeyframe
        val requestSyncBeforeSubmit = forceKeyframe || awaitingDroppedChainIdr || hasMultiFrameBacklog

        if (requestSyncBeforeSubmit) {
            requestSyncFrameNow()
        }

        if (activePlan.inputMode == H264CodecSelectionPolicy.InputMode.SURFACE) {
            submitBitmapToSurface(bitmap)
        } else {
            submitBitmapToYuvInputBuffer(bitmap, ptsUs)
        }

        val waitBudgetNs = when {
            preDrained.size == 1 && !requestSyncBeforeSubmit && !awaitingDroppedChainIdr -> 15_000_000L
            cachedSpsPps == null -> 65_000_000L
            else -> 45_000_000L
        }
        val postDrained = drainAvailableFrames(waitFirstFrameBudgetNs = waitBudgetNs, fallbackPtsUs = ptsUs)
        val decision = H264CodecSelectionPolicy.selectOutputFrames(
            preDrained = preDrained,
            postDrained = postDrained,
            wasAwaitingRecoveryIdr = awaitingDroppedChainIdr,
            isKeyframe = { it.isKeyframe }
        )
        awaitingDroppedChainIdr = decision.awaitingRecoveryIdr
        return decision.selectedFrames
    }

    /**
     * Single-frame pull-mode entry (`ZeehoStreamer` & self-test): if [preDrained] already holds 1 valid
     * contiguous frame, leaves the newly submitted frame in `MediaCodec` for the next pull instead of
     * discarding a contiguous P-frame.
     */
    fun encodeBitmap(bitmap: Bitmap, ptsUs: Long, forceKeyframe: Boolean): EncodedH264Frame? {
        if (released) return null

        val preDrained = drainAvailableFrames(waitFirstFrameBudgetNs = 0L, fallbackPtsUs = ptsUs)
        val hasMultiFrameBacklog = preDrained.size >= 2 && !preDrained.last().isKeyframe
        val requestSyncBeforeSubmit = forceKeyframe || awaitingDroppedChainIdr || hasMultiFrameBacklog

        if (requestSyncBeforeSubmit) {
            requestSyncFrameNow()
        }

        if (activePlan.inputMode == H264CodecSelectionPolicy.InputMode.SURFACE) {
            submitBitmapToSurface(bitmap)
        } else {
            submitBitmapToYuvInputBuffer(bitmap, ptsUs)
        }

        if (preDrained.size == 1 && !requestSyncBeforeSubmit && !awaitingDroppedChainIdr) {
            return preDrained[0]
        }

        val waitBudgetNs = if (cachedSpsPps == null) 65_000_000L else 45_000_000L
        val postDrained = drainAvailableFrames(waitFirstFrameBudgetNs = waitBudgetNs, fallbackPtsUs = ptsUs)
        val decision = H264CodecSelectionPolicy.selectOutputFrame(
            preDrained = preDrained,
            postDrained = postDrained,
            wasAwaitingRecoveryIdr = awaitingDroppedChainIdr,
            isKeyframe = { it.isKeyframe }
        )
        awaitingDroppedChainIdr = decision.awaitingRecoveryIdr
        return decision.selectedFrame
    }

    private fun requestSyncFrameNow() {
        runCatching {
            val params = Bundle().apply {
                putInt(MediaCodec.PARAMETER_KEY_REQUEST_SYNC_FRAME, 0)
            }
            codec.setParameters(params)
        }
    }

    private fun submitBitmapToSurface(bitmap: Bitmap) {
        val egl = eglSurfaceRenderer
        if (egl != null) {
            // Hardware MediaCodec input Surface: feed via pure EGL14 + GLES20 (NATIVE_WINDOW_API_EGL)
            // with EGL_RECORDABLE_ANDROID + monotonic eglPresentationTimeANDROID. Avoids both HWUI's
            // Surface::enableFrameTimestamps() SIGABRT on Xiaomi Android 14 (#84/#95) AND Qualcomm
            // c2.qti BufferQueue stalls caused by CPU lockCanvas(null) on Android 16 (#106/#109).
            egl.render(bitmap)
            return
        }
        // Software codec Surface (e.g. c2.android.avc.encoder): CPU software Canvas has zero GPU/EGL
        // dependency and serves as an isolated fallback if hardware EGL fails on an exotic ROM.
        val surface = inputSurface ?: throw IllegalStateException("MediaCodec input surface missing")
        val canvas = surface.lockCanvas(null)
        try {
            drawFittedBitmap(canvas, bitmap)
        } finally {
            surface.unlockCanvasAndPost(canvas)
        }
    }

    private fun submitBitmapToYuvInputBuffer(bitmap: Bitmap, ptsUs: Long): Boolean {
        val inputIndex = codec.dequeueInputBuffer(15_000L)
        if (inputIndex < 0) return false

        val src = if (bitmap.width == width && bitmap.height == height && bitmap.config == Bitmap.Config.ARGB_8888) {
            bitmap
        } else {
            val bmp = yuvScaledBitmap ?: Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888).also {
                yuvScaledBitmap = it
                yuvScaledCanvas = Canvas(it)
            }
            val cv = yuvScaledCanvas!!
            drawFittedBitmap(cv, bitmap)
            bmp
        }

        val pixels = argbPixels ?: IntArray(width * height).also { argbPixels = it }
        src.getPixels(pixels, 0, width, 0, 0, width, height)

        val image = runCatching { codec.getInputImage(inputIndex) }.getOrNull()
        if (image != null && image.planes.size >= 3) {
            try {
                val p0 = image.planes[0]
                val p1 = image.planes[1]
                val p2 = image.planes[2]
                ArgbToYuv420Converter.writeToPlanes(
                    argb = pixels,
                    width = width,
                    height = height,
                    yBuf = p0.buffer,
                    yRowStride = p0.rowStride,
                    yPixelStride = p0.pixelStride,
                    uBuf = p1.buffer,
                    uRowStride = p1.rowStride,
                    uPixelStride = p1.pixelStride,
                    vBuf = p2.buffer,
                    vRowStride = p2.rowStride,
                    vPixelStride = p2.pixelStride
                )
            } finally {
                image.close()
            }
            val queueSize = runCatching { codec.getInputBuffer(inputIndex)?.capacity() }.getOrNull()
                ?.takeIf { it > 0 } ?: (width * height * 3 / 2)
            codec.queueInputBuffer(inputIndex, 0, queueSize, ptsUs, 0)
            return true
        }

        val buf = codec.getInputBuffer(inputIndex)
        if (buf == null) {
            codec.queueInputBuffer(inputIndex, 0, 0, ptsUs, 0)
            return false
        }
        val written = when (activePlan.colorFormat) {
            H264CodecSelectionPolicy.COLOR_FORMAT_YUV420_PLANAR -> ArgbToYuv420Converter.writeI420(pixels, width, height, buf)
            else -> ArgbToYuv420Converter.writeNv12(pixels, width, height, buf)
        }
        codec.queueInputBuffer(inputIndex, 0, written, ptsUs, 0)
        return written > 0
    }

    private fun drawFittedBitmap(canvas: Canvas, bitmap: Bitmap) {
        if (bitmap.width == width && bitmap.height == height) {
            canvas.drawBitmap(bitmap, 0f, 0f, null)
        } else {
            canvas.drawColor(Color.BLACK)
            val fit = NinebotDashboardModel.aspectFitRect(bitmap.width, bitmap.height, width, height)
            srcRect.set(0, 0, bitmap.width, bitmap.height)
            dstRectF.set(fit.x, fit.y, fit.x + fit.width, fit.y + fit.height)
            canvas.drawBitmap(bitmap, srcRect, dstRectF, scalePaint)
        }
    }

    private fun drainAvailableFrames(waitFirstFrameBudgetNs: Long, fallbackPtsUs: Long): List<EncodedH264Frame> {
        val completed = ArrayList<EncodedH264Frame>(2)
        val frameAccumulator = ByteArrayOutputStream(32_768)
        var hasPendingSlice = false
        var pendingIsKey = false
        var pendingPtsUs = fallbackPtsUs
        val hasWaitBudget = waitFirstFrameBudgetNs > 0L
        val deadlineNs = if (hasWaitBudget) System.nanoTime() + waitFirstFrameBudgetNs else 0L
        var emptyIterations = 0

        fun flushPendingFrame() {
            if (!hasPendingSlice) return
            val annexB = AnnexBHelper.ensureKeyframeConfig(
                frameAnnexB = frameAccumulator.toByteArray(),
                isKeyframe = pendingIsKey,
                cachedSpsPps = cachedSpsPps
            )
            completed.add(EncodedH264Frame(annexB = annexB, isKeyframe = pendingIsKey, ptsUs = pendingPtsUs))
            frameAccumulator.reset()
            hasPendingSlice = false
            pendingIsKey = false
        }

        while (true) {
            val haveAnyVideo = hasPendingSlice || completed.isNotEmpty()
            val canWaitMore = !haveAnyVideo && hasWaitBudget && System.nanoTime() < deadlineNs
            val timeoutUs = if (canWaitMore) 5_000L else 0L
            val index = codec.dequeueOutputBuffer(bufferInfo, timeoutUs)
            when {
                index == MediaCodec.INFO_TRY_AGAIN_LATER -> {
                    if (!canWaitMore) break
                }
                index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                    extractCsdFromFormat(codec.outputFormat)
                    emptyIterations += 1
                    if (emptyIterations > 16 && !canWaitMore) break
                }
                index >= 0 -> {
                    try {
                        val buf = codec.getOutputBuffer(index)
                        val size = bufferInfo.size
                        val flags = bufferInfo.flags
                        if (buf != null && size > 0) {
                            emptyIterations = 0
                            buf.position(bufferInfo.offset)
                            buf.limit(bufferInfo.offset + size)
                            val chunk = ByteArray(size)
                            buf.get(chunk)

                            if ((flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0) {
                                cacheConfigNals(chunk)
                            } else {
                                // Some encoders inline SPS/PPS inside keyframe buffers — harvest them too
                                if (AnnexBHelper.containsNalType(7, chunk) || AnnexBHelper.containsNalType(8, chunk)) {
                                    cacheConfigNals(chunk)
                                }
                                val slicePts = if (bufferInfo.presentationTimeUs > 0) {
                                    bufferInfo.presentationTimeUs
                                } else {
                                    fallbackPtsUs
                                }
                                val sliceIsKey = (flags and MediaCodec.BUFFER_FLAG_KEY_FRAME) != 0 ||
                                    AnnexBHelper.containsNalType(5, chunk)
                                val isPartialFrame = (flags and MediaCodec.BUFFER_FLAG_PARTIAL_FRAME) != 0

                                if (hasPendingSlice && bufferInfo.presentationTimeUs > 0 && slicePts != pendingPtsUs) {
                                    flushPendingFrame()
                                }
                                if (!hasPendingSlice) {
                                    pendingPtsUs = slicePts
                                    hasPendingSlice = true
                                }
                                frameAccumulator.write(chunk)
                                if (sliceIsKey) {
                                    pendingIsKey = true
                                }
                                if (!isPartialFrame) {
                                    flushPendingFrame()
                                }
                            }
                        } else {
                            emptyIterations += 1
                        }
                    } finally {
                        codec.releaseOutputBuffer(index, false)
                    }
                    if (emptyIterations > 32 && !canWaitMore) break
                }
                else -> {
                    if (!canWaitMore) break
                }
            }
        }

        flushPendingFrame()
        return completed
    }

    private fun extractCsdFromFormat(format: MediaFormat) {
        val out = ByteArrayOutputStream(128)
        format.getByteBuffer("csd-0")?.let { bb ->
            val dup = bb.duplicate()
            val bytes = ByteArray(dup.remaining())
            dup.get(bytes)
            out.write(bytes)
        }
        format.getByteBuffer("csd-1")?.let { bb ->
            val dup = bb.duplicate()
            val bytes = ByteArray(dup.remaining())
            dup.get(bytes)
            out.write(bytes)
        }
        val combined = out.toByteArray()
        if (combined.isNotEmpty()) {
            cacheConfigNals(combined)
        }
    }

    private fun cacheConfigNals(annexB: ByteArray) {
        // Strictly extract ONLY NAL type 7 (SPS) and type 8 (PPS), never caching inline IDR slice bytes
        val merged = AnnexBHelper.mergeSpsPps(cachedSpsPps, annexB)
        if (merged != null) {
            cachedSpsPps = merged
        }
    }

    fun release() {
        if (released) return
        released = true
        runCatching { eglSurfaceRenderer?.release() }
        runCatching { codec.stop() }
        runCatching { codec.release() }
        runCatching { inputSurface?.release() }
        runCatching { yuvScaledBitmap?.recycle() }
        yuvScaledBitmap = null
        yuvScaledCanvas = null
        argbPixels = null
    }
}
