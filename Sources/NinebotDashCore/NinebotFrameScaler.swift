// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Pure-CPU CoreGraphics + ImageIO frame scaler and JPEG encoder used when casting the
/// `848x480` master render to non-5-inch dashboards (`480x272` JPEG for 4.3-inch, `1024x600`
/// H.264 for 7-inch). Avoids GPU/Metal so iOS background/lock-screen streaming never fails.
public final class NinebotFrameScaler {
    private let colorSpace = CGColorSpaceCreateDeviceRGB()
    private var poolSize: (width: Int, height: Int) = (0, 0)
    private var pixelBufferPool: CVPixelBufferPool?

    private var jpegCanvasSize: (width: Int, height: Int) = (0, 0)
    private var jpegCanvasContext: CGContext?

    public init() {}

    /// Scales `source` into a centered AspectFit `32BGRA` `CVPixelBuffer` of `targetWidth x targetHeight`.
    /// When dimensions already match (5-inch `848x480`), returns `source` zero-copy.
    public func scalePixelBuffer(
        _ source: CVPixelBuffer,
        toWidth targetWidth: Int,
        height targetHeight: Int
    ) -> CVPixelBuffer? {
        let srcW = CVPixelBufferGetWidth(source)
        let srcH = CVPixelBufferGetHeight(source)
        if srcW == targetWidth && srcH == targetHeight {
            return source
        }
        guard let srcImage = makeCGImage(from: source),
              let dst = leasePixelBuffer(width: targetWidth, height: targetHeight) else {
            return nil
        }

        CVPixelBufferLockBaseAddress(dst, [])
        defer { CVPixelBufferUnlockBaseAddress(dst, []) }
        guard let base = CVPixelBufferGetBaseAddress(dst) else { return nil }
        let bpr = CVPixelBufferGetBytesPerRow(dst)
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let ctx = CGContext(
            data: base,
            width: targetWidth,
            height: targetHeight,
            bitsPerComponent: 8,
            bytesPerRow: bpr,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return nil }

        ctx.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight))
        ctx.interpolationQuality = .medium
        let fit = NinebotDashboardModel.aspectFitRect(
            sourceWidth: srcW,
            sourceHeight: srcH,
            targetWidth: targetWidth,
            targetHeight: targetHeight
        )
        ctx.draw(srcImage, in: CGRect(x: fit.x, y: fit.y, width: fit.width, height: fit.height))
        return dst
    }

    /// Scales `source` into a centered AspectFit `targetWidth x targetHeight` bitmap and encodes JPEG (`FF D8..FF D9`).
    public func encodeScaledJPEG(
        from source: CVPixelBuffer,
        width targetWidth: Int,
        height targetHeight: Int,
        quality: CGFloat = 0.80
    ) -> Data? {
        guard let srcImage = makeCGImage(from: source),
              let ctx = ensureJPEGContext(width: targetWidth, height: targetHeight) else {
            return nil
        }

        let srcW = CVPixelBufferGetWidth(source)
        let srcH = CVPixelBufferGetHeight(source)
        ctx.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight))
        ctx.interpolationQuality = .medium
        let fit = NinebotDashboardModel.aspectFitRect(
            sourceWidth: srcW,
            sourceHeight: srcH,
            targetWidth: targetWidth,
            targetHeight: targetHeight
        )
        ctx.draw(srcImage, in: CGRect(x: fit.x, y: fit.y, width: fit.width, height: fit.height))

        guard let scaledImage = ctx.makeImage() else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            data,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: min(max(quality, 0.3), 1.0)
        ]
        CGImageDestinationAddImage(dest, scaledImage, opts as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    // MARK: - Helpers

    private func makeCGImage(from pixelBuffer: CVPixelBuffer) -> CGImage? {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else { return nil }
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bpr = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let ctx = CGContext(
            data: base,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bpr,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return nil }
        return ctx.makeImage()
    }

    private func ensureJPEGContext(width: Int, height: Int) -> CGContext? {
        if jpegCanvasSize == (width, height), let existing = jpegCanvasContext {
            return existing
        }
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        )
        jpegCanvasSize = (width, height)
        jpegCanvasContext = ctx
        return ctx
    }

    private func leasePixelBuffer(width: Int, height: Int) -> CVPixelBuffer? {
        if poolSize != (width, height) || pixelBufferPool == nil {
            let poolAttrs: [CFString: Any] = [kCVPixelBufferPoolMinimumBufferCountKey: 3]
            let bufAttrs: [CFString: Any] = [
                kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey: width,
                kCVPixelBufferHeightKey: height,
                kCVPixelBufferCGImageCompatibilityKey: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey: true,
                kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary
            ]
            var pool: CVPixelBufferPool?
            CVPixelBufferPoolCreate(kCFAllocatorDefault, poolAttrs as CFDictionary, bufAttrs as CFDictionary, &pool)
            pixelBufferPool = pool
            poolSize = (width, height)
        }

        var buffer: CVPixelBuffer?
        if let pool = pixelBufferPool,
           CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &buffer) == kCVReturnSuccess {
            return buffer
        }
        let attrs: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary
        ]
        CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            attrs as CFDictionary,
            &buffer
        )
        return buffer
    }
}
