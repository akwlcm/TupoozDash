// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Accelerate
import AVFoundation
import CoreMedia
import CoreVideo
import Foundation
import VideoToolbox

public struct EncodedH264Frame {
    public let annexB: Data
    public let isKeyframe: Bool
    public let pts: CMTime
}

public enum NinebotEncoderError: LocalizedError {
    case createFailed(OSStatus)
    case propertyFailed(String, OSStatus)
    case prepareFailed(OSStatus)
    case encodeFailed(OSStatus)
    case outputFailed(OSStatus)
    case copyFailed(OSStatus)
    case missingBuffer
    case missingParameterSets
    case frameDropped
    case invalidated

    public var errorDescription: String? {
        switch self {
        case .createFailed(let s): return "无法创建 H.264 编码器 (\(s))"
        case .propertyFailed(let k, let s): return "编码参数 \(k) 设置失败 (\(s))"
        case .prepareFailed(let s): return "编码器初始化失败 (\(s))"
        case .encodeFailed(let s): return "提交编码帧失败 (\(s))"
        case .outputFailed(let s): return "H.264 压缩输出错误 (\(s))"
        case .copyFailed(let s): return "读取编码块失败 (\(s))"
        case .missingBuffer: return "编码回调未返回有效数据"
        case .missingParameterSets: return "关键帧缺少 SPS/PPS"
        case .frameDropped: return "编码器主动丢帧"
        case .invalidated: return "编码器已关闭"
        }
    }
}

private final class EncoderCallbackBox {
    var onOutput: ((Result<EncodedH264Frame, Error>) -> Void)?
}

private let vtCompressionCallback: VTCompressionOutputCallback = { refcon, _, status, infoFlags, sampleBuffer in
    guard let refcon else { return }
    let box = Unmanaged<EncoderCallbackBox>.fromOpaque(refcon).takeUnretainedValue()

    guard status == noErr else {
        box.onOutput?(.failure(NinebotEncoderError.outputFailed(status)))
        return
    }
    if infoFlags.contains(.frameDropped) || sampleBuffer == nil {
        box.onOutput?(.failure(NinebotEncoderError.frameDropped))
        return
    }
    guard let sampleBuffer, CMSampleBufferDataIsReady(sampleBuffer) else {
        box.onOutput?(.failure(NinebotEncoderError.missingBuffer))
        return
    }

    do {
        var notSync = false
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[CFString: Any]],
           let first = attachments.first {
            notSync = (first[kCMSampleAttachmentKey_NotSync] as? Bool) ?? false
        }
        let isKeyframe = !notSync

        guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else {
            throw NinebotEncoderError.missingBuffer
        }
        let length = CMBlockBufferGetDataLength(blockBuffer)
        var avcc = Data(count: length)
        let copyStatus = avcc.withUnsafeMutableBytes { raw -> OSStatus in
            guard let base = raw.baseAddress else { return kCMBlockBufferBadCustomBlockSourceErr }
            return CMBlockBufferCopyDataBytes(blockBuffer, atOffset: 0, dataLength: length, destination: base)
        }
        guard copyStatus == kCMBlockBufferNoErr else {
            throw NinebotEncoderError.copyFailed(copyStatus)
        }

        var annexB = try AnnexBConverter.avccToAnnexB(avcc)

        if isKeyframe, let format = CMSampleBufferGetFormatDescription(sampleBuffer) {
            var spsPps = Data()
            var paramCount = 0
            var nalHeaderLen: Int32 = 0
            for idx in 0..<2 {
                var ptr: UnsafePointer<UInt8>?
                var size = 0
                let st = CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
                    format,
                    parameterSetIndex: idx,
                    parameterSetPointerOut: &ptr,
                    parameterSetSizeOut: &size,
                    parameterSetCountOut: &paramCount,
                    nalUnitHeaderLengthOut: &nalHeaderLen
                )
                if st == noErr, let ptr, size > 0 {
                    spsPps.append(contentsOf: [0x00, 0x00, 0x00, 0x01])
                    spsPps.append(ptr, count: size)
                }
            }
            if !AnnexBConverter.containsNALType(7, in: annexB) || !AnnexBConverter.containsNALType(8, in: annexB) {
                annexB = spsPps + annexB
            }
        }

        if isKeyframe {
            guard AnnexBConverter.containsNALType(7, in: annexB),
                  AnnexBConverter.containsNALType(8, in: annexB) else {
                throw NinebotEncoderError.missingParameterSets
            }
        }

        let frame = EncodedH264Frame(
            annexB: annexB,
            isKeyframe: isKeyframe,
            pts: CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        )
        box.onOutput?(.success(frame))
    } catch {
        box.onOutput?(.failure(error))
    }
}

/// Hardware H.264 Baseline encoder configured for Ninebot and ZEEHO TFT decoders.
public final class NinebotH264Encoder {
    private var session: VTCompressionSession?
    private let callbackBox = EncoderCallbackBox()
    private let width: Int
    private let height: Int
    private let fps: Int
    private let fullRangeYUV: Bool
    private var nv12Pool: CVPixelBufferPool?
    private var vImageConversionInfo: vImage_ARGBToYpCbCr?

    public init(
        width: Int = 848,
        height: Int = 480,
        fps: Int = 30,
        bitrate: Int = 1_500_000,
        profileLevel: CFString = kVTProfileLevel_H264_Baseline_AutoLevel,
        fullRangeYUV: Bool = false,
        prioritizeSpeed: Bool = false,
        keyframeIntervalSec: Double? = nil,
        onOutput: @escaping (Result<EncodedH264Frame, Error>) -> Void
    ) throws {
        self.width = width
        self.height = height
        self.fps = fps
        self.fullRangeYUV = fullRangeYUV
        self.callbackBox.onOutput = onOutput

        // For ZEEHO PXC decoders that treat untagged YUV420 as Full Range (0..255), feed pre-converted
        // full-range NV12 inside a `420v` pixel buffer so VideoToolbox emits Baseline refs=1 with zero VUI
        // while preserving true black RGB(0,0,0) -> Y=0 instead of TV-range Y=16 gray.
        let sessionPixelFormat: OSType = fullRangeYUV
            ? kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
            : kCVPixelFormatType_32BGRA
        if fullRangeYUV {
            var pixelRange = vImage_YpCbCrPixelRange(
                Yp_bias: 0,
                CbCr_bias: 128,
                YpRangeMax: 255,
                CbCrRangeMax: 255,
                YpMax: 255,
                YpMin: 0,
                CbCrMax: 255,
                CbCrMin: 0
            )
            var info = vImage_ARGBToYpCbCr()
            if let matrix = kvImage_ARGBToYpCbCrMatrix_ITU_R_601_4,
               vImageConvert_ARGBToYpCbCr_GenerateConversion(
                   matrix,
                   &pixelRange,
                   &info,
                   kvImageARGB8888,
                   kvImage420Yp8_CbCr8,
                   vImage_Flags(kvImageNoFlags)
               ) == kvImageNoError {
                self.vImageConversionInfo = info
                let poolAttrs: [CFString: Any] = [kCVPixelBufferPoolMinimumBufferCountKey: 3]
                let bufAttrs: [CFString: Any] = [
                    kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                    kCVPixelBufferWidthKey: width,
                    kCVPixelBufferHeightKey: height,
                    kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary
                ]
                var pool: CVPixelBufferPool?
                if CVPixelBufferPoolCreate(kCFAllocatorDefault, poolAttrs as CFDictionary, bufAttrs as CFDictionary, &pool) == kCVReturnSuccess {
                    self.nv12Pool = pool
                }
            }
        }

        let imageAttrs: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: sessionPixelFormat,
            kCVPixelBufferWidthKey: width,
            kCVPixelBufferHeightKey: height,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary
        ]

        var created: VTCompressionSession?
        let status = VTCompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            width: Int32(width),
            height: Int32(height),
            codecType: kCMVideoCodecType_H264,
            encoderSpecification: nil,
            imageBufferAttributes: imageAttrs as CFDictionary,
            compressedDataAllocator: nil,
            outputCallback: vtCompressionCallback,
            refcon: Unmanaged.passUnretained(callbackBox).toOpaque(),
            compressionSessionOut: &created
        )
        guard status == noErr, let created else {
            throw NinebotEncoderError.createFailed(status)
        }
        self.session = created

        do {
            try setProp(kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)
            try setProp(kVTCompressionPropertyKey_AllowFrameReordering, value: kCFBooleanFalse)
            try setProp(kVTCompressionPropertyKey_ProfileLevel, value: profileLevel)
            try setProp(kVTCompressionPropertyKey_AverageBitRate, value: bitrate as CFNumber)
            try setProp(kVTCompressionPropertyKey_ExpectedFrameRate, value: fps as CFNumber)
            let isSevenInchProfile = (profileLevel == kVTProfileLevel_H264_Baseline_3_1)
            let resolvedKeySec = keyframeIntervalSec ?? (isSevenInchProfile ? 1.0 : 2.0)
            let resolvedKeyFrames = max(10, Int((Double(fps) * resolvedKeySec).rounded()))
            try setProp(
                kVTCompressionPropertyKey_MaxKeyFrameInterval,
                value: resolvedKeyFrames as CFNumber
            )
            try setProp(
                kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration,
                value: resolvedKeySec as CFNumber
            )
            // Keep 1.5x peak headroom so even heavy Live2D IDRs stay comfortably inside our 48 KB UDP
            // send buffer and embedded Wi-Fi RX FIFOs without building up 1-3s decode lag.
            let peakBytesPerSec = max(1, (bitrate * 3) / 2 / 8)
            try setProp(kVTCompressionPropertyKey_DataRateLimits, value: [peakBytesPerSec, 1] as CFArray)
            try? setProp(kVTCompressionPropertyKey_MaxFrameDelayCount, value: 0 as CFNumber)
            try? setProp(
                kVTCompressionPropertyKey_PrioritizeEncodingSpeedOverQuality,
                value: (prioritizeSpeed ? kCFBooleanTrue : kCFBooleanFalse)!
            )

            let prep = VTCompressionSessionPrepareToEncodeFrames(created)
            guard prep == noErr else { throw NinebotEncoderError.prepareFailed(prep) }
        } catch {
            invalidate()
            throw error
        }
    }

    deinit {
        invalidate()
    }

    /// Updates target bitrate and matched 1.5x peak limit live without recreating the compression session.
    @discardableResult
    public func updateBitrate(_ newBitrate: Int) -> Bool {
        guard let session else { return false }
        let clamped = max(450_000, min(24_000_000, newBitrate))
        let avgSt = VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AverageBitRate, value: clamped as CFNumber)
        let peakBytesPerSec = max(1, (clamped * 3) / 2 / 8)
        _ = VTSessionSetProperty(session, key: kVTCompressionPropertyKey_DataRateLimits, value: [peakBytesPerSec, 1] as CFArray)
        return avgSt == noErr
    }

    public func encode(
        _ pixelBuffer: CVPixelBuffer,
        pts: CMTime,
        forceKeyframe: Bool,
        frameDurationSec: Double? = nil
    ) throws {
        guard let session else { throw NinebotEncoderError.invalidated }
        let encodeBuffer: CVPixelBuffer
        if fullRangeYUV,
           CVPixelBufferGetPixelFormatType(pixelBuffer) == kCVPixelFormatType_32BGRA,
           let converted = convertBGRAToFullRangeNV12(pixelBuffer) {
            encodeBuffer = converted
        } else {
            encodeBuffer = pixelBuffer
        }
        var flags = VTEncodeInfoFlags()
        let props: CFDictionary? = forceKeyframe
            ? [kVTEncodeFrameOptionKey_ForceKeyFrame: true] as CFDictionary
            : nil
        let nominalDuration = 1.0 / Double(max(1, fps))
        let resolvedDurationSec = min(max(frameDurationSec ?? nominalDuration, nominalDuration), 0.55)
        let frameDuration = CMTime(seconds: resolvedDurationSec, preferredTimescale: 1_000_000)
        let st = VTCompressionSessionEncodeFrame(
            session,
            imageBuffer: encodeBuffer,
            presentationTimeStamp: pts,
            duration: frameDuration,
            frameProperties: props,
            sourceFrameRefcon: nil,
            infoFlagsOut: &flags
        )
        guard st == noErr else { throw NinebotEncoderError.encodeFailed(st) }
    }

    private func convertBGRAToFullRangeNV12(_ src: CVPixelBuffer) -> CVPixelBuffer? {
        guard var info = vImageConversionInfo else { return nil }
        let srcW = CVPixelBufferGetWidth(src)
        let srcH = CVPixelBufferGetHeight(src)
        guard srcW == width, srcH == height, srcW > 0, srcH > 0, srcW.isMultiple(of: 2), srcH.isMultiple(of: 2) else {
            return nil
        }

        var dstOpt: CVPixelBuffer?
        if let pool = nv12Pool {
            CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &dstOpt)
        }
        if dstOpt == nil {
            let attrs: [CFString: Any] = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary]
            CVPixelBufferCreate(
                kCFAllocatorDefault,
                srcW,
                srcH,
                kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                attrs as CFDictionary,
                &dstOpt
            )
        }
        guard let dst = dstOpt else { return nil }

        CVPixelBufferLockBaseAddress(src, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(src, .readOnly) }
        CVPixelBufferLockBaseAddress(dst, [])
        defer { CVPixelBufferUnlockBaseAddress(dst, []) }

        guard let srcBase = CVPixelBufferGetBaseAddress(src),
              let yBase = CVPixelBufferGetBaseAddressOfPlane(dst, 0),
              let cbcrBase = CVPixelBufferGetBaseAddressOfPlane(dst, 1) else {
            return nil
        }

        var srcBuf = vImage_Buffer(
            data: srcBase,
            height: vImagePixelCount(srcH),
            width: vImagePixelCount(srcW),
            rowBytes: CVPixelBufferGetBytesPerRow(src)
        )
        var yBuf = vImage_Buffer(
            data: yBase,
            height: vImagePixelCount(srcH),
            width: vImagePixelCount(srcW),
            rowBytes: CVPixelBufferGetBytesPerRowOfPlane(dst, 0)
        )
        var cbcrBuf = vImage_Buffer(
            data: cbcrBase,
            height: vImagePixelCount(srcH / 2),
            width: vImagePixelCount(srcW / 2),
            rowBytes: CVPixelBufferGetBytesPerRowOfPlane(dst, 1)
        )
        // 32BGRA memory layout [B, G, R, A] -> ARGB permute map [3, 2, 1, 0]
        var permute: [UInt8] = [3, 2, 1, 0]
        let err = vImageConvert_ARGB8888To420Yp8_CbCr8(
            &srcBuf,
            &yBuf,
            &cbcrBuf,
            &info,
            &permute,
            vImage_Flags(kvImageNoFlags)
        )
        return err == kvImageNoError ? dst : nil
    }

    public func flush() {
        guard let session else { return }
        VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
    }

    public func invalidate() {
        guard let session else { return }
        VTCompressionSessionInvalidate(session)
        self.session = nil
        callbackBox.onOutput = nil
    }

    private func setProp(_ key: CFString, value: CFTypeRef) throws {
        guard let session else { throw NinebotEncoderError.invalidated }
        let st = VTSessionSetProperty(session, key: key, value: value)
        guard st == noErr else { throw NinebotEncoderError.propertyFailed(key as String, st) }
    }
}
