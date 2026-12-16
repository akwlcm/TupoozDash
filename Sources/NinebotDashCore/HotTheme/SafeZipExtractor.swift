// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Compression
import Foundation

public enum SafeZipError: LocalizedError, Equatable, Sendable {
    case archiveTooLarge(actual: Int, limit: Int)
    case invalidArchive(String)
    case unsupportedCompressionMethod(UInt16)
    case unsafePath(String)
    case symlinkRejected(String)
    case forbiddenFileType(String)
    case tooManyFiles(limit: Int)
    case extractedSizeLimitExceeded(limit: Int)
    case crcMismatch(path: String)
    case decompressionFailed(path: String)

    public var errorDescription: String? {
        switch self {
        case .archiveTooLarge(let actual, let limit):
            return "主题压缩包过大（\(actual / 1024) KB，上限 \(limit / (1024 * 1024)) MB）"
        case .invalidArchive(let reason):
            return "无效的 ZIP 主题压缩包：\(reason)"
        case .unsupportedCompressionMethod(let method):
            return "不支持的 ZIP 压缩算法（method=\(method)），请使用标准 Deflate 或 Store 打包"
        case .unsafePath(let path):
            return "拦截到不安全的压缩包路径：\(path)"
        case .symlinkRejected(let path):
            return "出于安全限制，主题包禁止包含符号链接：\(path)"
        case .forbiddenFileType(let path):
            return "出于安全限制，主题包禁止包含外部字体文件：\(path)"
        case .tooManyFiles(let limit):
            return "压缩包内文件数量超过上限（最多 \(limit) 个文件）"
        case .extractedSizeLimitExceeded(let limit):
            return "解压后总大小超出安全上限（\(limit / (1024 * 1024)) MB）"
        case .crcMismatch(let path):
            return "压缩包文件 CRC-32 校验失败：\(path)"
        case .decompressionFailed(let path):
            return "压缩包文件解压失败：\(path)"
        }
    }
}

/// Pure-Swift, zero-dependency ZIP archive reader built on Apple's `Compression` (`COMPRESSION_ZLIB`).
/// Supports Store (method 0) and Deflate (method 8), Central Directory parsing, CRC-32 checks,
/// Zip-Slip / symlink / font-file blocking, streaming Zip-Bomb limits, and single-root folder stripping.
public enum SafeZipExtractor {
    private static let eocdSig: UInt32 = 0x06054b50
    private static let cdSig: UInt32 = 0x02014b50
    private static let lfhSig: UInt32 = 0x04034b50

    private static let crc32Table: [UInt32] = {
        (0..<256).map { i -> UInt32 in
            var c = UInt32(i)
            for _ in 0..<8 {
                c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
            }
            return c
        }
    }()

    public static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        data.withUnsafeBytes { raw in
            let ptr = raw.bindMemory(to: UInt8.self)
            for byte in ptr {
                let idx = Int((crc ^ UInt32(byte)) & 0xFF)
                crc = crc32Table[idx] ^ (crc >> 8)
            }
        }
        return crc ^ 0xFFFFFFFF
    }

    public static func isLikelyZipHeader(_ data: Data) -> Bool {
        guard data.count >= 4 else { return false }
        let b0 = data[data.startIndex]
        let b1 = data[data.startIndex + 1]
        let b2 = data[data.startIndex + 2]
        let b3 = data[data.startIndex + 3]
        return b0 == 0x50 && b1 == 0x4B && (b2 == 0x03 || b2 == 0x05) && (b3 == 0x04 || b3 == 0x06)
    }

    /// Extracts all valid regular files from `zipData` into a normalized relative-path -> Data map.
    /// Automatically strips a common single top-level wrapper folder (such as GitHub `<repo>-<ref>/`).
    public static func extractFiles(
        from zipData: Data,
        maxArchiveBytes: Int = HotThemeQuota.maxZipBytes,
        maxTotalExtractedBytes: Int = HotThemeQuota.maxExtractedBytes,
        maxFileCount: Int = HotThemeQuota.maxFileCount
    ) throws -> [String: Data] {
        guard zipData.count <= maxArchiveBytes else {
            throw SafeZipError.archiveTooLarge(actual: zipData.count, limit: maxArchiveBytes)
        }
        guard zipData.count >= 22 else {
            throw SafeZipError.invalidArchive("文件长度不足")
        }

        let bytes = [UInt8](zipData)
        guard let eocdOffset = findEOCD(bytes: bytes) else {
            throw SafeZipError.invalidArchive("未找到 ZIP 结束目录记录")
        }

        let entryCount = Int(readU16(bytes, eocdOffset + 10))
        let cdSize = Int(readU32(bytes, eocdOffset + 12))
        let cdOffset = Int(readU32(bytes, eocdOffset + 16))

        guard cdOffset >= 0, cdSize >= 0, cdOffset + cdSize <= bytes.count else {
            throw SafeZipError.invalidArchive("中央目录越界")
        }

        var rawEntries: [(path: String, data: Data)] = []
        rawEntries.reserveCapacity(min(entryCount, maxFileCount))

        var cursor = cdOffset
        var totalExtracted = 0

        for _ in 0..<entryCount {
            guard cursor + 46 <= cdOffset + cdSize else {
                throw SafeZipError.invalidArchive("中央目录项截断")
            }
            guard readU32(bytes, cursor) == cdSig else {
                throw SafeZipError.invalidArchive("中央目录签名异常")
            }

            let versionMadeBy = readU16(bytes, cursor + 4)
            let method = readU16(bytes, cursor + 10)
            let expectedCrc = readU32(bytes, cursor + 16)
            let compressedSize = Int(readU32(bytes, cursor + 20))
            let uncompressedSize = Int(readU32(bytes, cursor + 24))
            let nameLen = Int(readU16(bytes, cursor + 28))
            let extraLen = Int(readU16(bytes, cursor + 30))
            let commentLen = Int(readU16(bytes, cursor + 32))
            let externalAttr = readU32(bytes, cursor + 38)
            let localHeaderOffset = Int(readU32(bytes, cursor + 42))

            let nameStart = cursor + 46
            let nameEnd = nameStart + nameLen
            guard nameEnd + extraLen + commentLen <= bytes.count else {
                throw SafeZipError.invalidArchive("文件名越界")
            }
            cursor = nameEnd + extraLen + commentLen

            guard let rawName = String(bytes: bytes[nameStart..<nameEnd], encoding: .utf8) else {
                throw SafeZipError.invalidArchive("非 UTF-8 文件名")
            }

            // Ignore macOS AppleDouble / Finder metadata entries.
            if rawName.hasPrefix("__MACOSX/") || rawName.hasSuffix("/.DS_Store") || rawName == ".DS_Store" {
                continue
            }

            // Detect Unix symlinks via external file attributes (S_IFLNK = 0o120000).
            let hostOS = versionMadeBy >> 8
            if hostOS == 3 || hostOS == 19 {
                let unixMode = (externalAttr >> 16) & 0xF000
                if unixMode == 0xA000 {
                    throw SafeZipError.symlinkRejected(rawName)
                }
            }

            let isDirectory = rawName.hasSuffix("/")
            let normalized = try sanitizeRelativePath(rawName, allowDirectoryTrailingSlash: isDirectory)
            if isDirectory || normalized.isEmpty {
                continue
            }

            let ext = (normalized as NSString).pathExtension.lowercased()
            if HotThemeQuota.forbiddenFontExtensions.contains(ext) {
                throw SafeZipError.forbiddenFileType(normalized)
            }

            if rawEntries.count >= maxFileCount {
                throw SafeZipError.tooManyFiles(limit: maxFileCount)
            }
            if uncompressedSize < 0 || totalExtracted + uncompressedSize > maxTotalExtractedBytes {
                throw SafeZipError.extractedSizeLimitExceeded(limit: maxTotalExtractedBytes)
            }

            guard localHeaderOffset >= 0, localHeaderOffset + 30 <= bytes.count else {
                throw SafeZipError.invalidArchive("本地文件头越界")
            }
            guard readU32(bytes, localHeaderOffset) == lfhSig else {
                throw SafeZipError.invalidArchive("本地文件头签名异常")
            }

            let localNameLen = Int(readU16(bytes, localHeaderOffset + 26))
            let localExtraLen = Int(readU16(bytes, localHeaderOffset + 28))
            let dataStart = localHeaderOffset + 30 + localNameLen + localExtraLen
            let dataEnd = dataStart + compressedSize
            guard dataStart >= localHeaderOffset + 30, compressedSize >= 0, dataEnd <= bytes.count else {
                throw SafeZipError.invalidArchive("压缩数据区越界")
            }

            let payload: Data
            let remainingBudget = maxTotalExtractedBytes - totalExtracted
            switch method {
            case 0:
                guard compressedSize <= remainingBudget else {
                    throw SafeZipError.extractedSizeLimitExceeded(limit: maxTotalExtractedBytes)
                }
                payload = Data(bytes[dataStart..<dataEnd])
            case 8:
                payload = try inflateRawDeflate(
                    bytes: bytes,
                    start: dataStart,
                    length: compressedSize,
                    maxOutputBytes: remainingBudget,
                    path: normalized
                )
            default:
                throw SafeZipError.unsupportedCompressionMethod(method)
            }

            totalExtracted += payload.count
            guard totalExtracted <= maxTotalExtractedBytes else {
                throw SafeZipError.extractedSizeLimitExceeded(limit: maxTotalExtractedBytes)
            }

            if crc32(payload) != expectedCrc {
                throw SafeZipError.crcMismatch(path: normalized)
            }

            rawEntries.append((normalized, payload))
        }

        return stripCommonSingleRootFolder(rawEntries)
    }

    /// Creates a valid Store (method=0) or Deflate (method=8) ZIP archive in memory (used by tests & export).
    public static func createZipData(
        files: [String: Data],
        compress: Bool = true
    ) throws -> Data {
        var out = Data()
        var centralDirectory = Data()
        let sortedPaths = files.keys.sorted()

        for path in sortedPaths {
            guard let rawData = files[path] else { continue }
            let clean = try sanitizeRelativePath(path, allowDirectoryTrailingSlash: false)
            guard !clean.isEmpty, let nameBytes = clean.data(using: .utf8) else { continue }
            let crc = crc32(rawData)

            var method: UInt16 = 0
            var body = rawData
            if compress, rawData.count > 32, let deflated = deflateRaw(rawData), deflated.count < rawData.count {
                method = 8
                body = deflated
            }

            let localOffset = UInt32(out.count)
            // Local file header
            appendU32(&out, lfhSig)
            appendU16(&out, 20)
            appendU16(&out, 0x0800) // UTF-8
            appendU16(&out, method)
            appendU16(&out, 0)
            appendU16(&out, 0)
            appendU32(&out, crc)
            appendU32(&out, UInt32(body.count))
            appendU32(&out, UInt32(rawData.count))
            appendU16(&out, UInt16(nameBytes.count))
            appendU16(&out, 0)
            out.append(nameBytes)
            out.append(body)

            // Central directory header
            appendU32(&centralDirectory, cdSig)
            appendU16(&centralDirectory, 0x0314) // Unix + 2.0
            appendU16(&centralDirectory, 20)
            appendU16(&centralDirectory, 0x0800)
            appendU16(&centralDirectory, method)
            appendU16(&centralDirectory, 0)
            appendU16(&centralDirectory, 0)
            appendU32(&centralDirectory, crc)
            appendU32(&centralDirectory, UInt32(body.count))
            appendU32(&centralDirectory, UInt32(rawData.count))
            appendU16(&centralDirectory, UInt16(nameBytes.count))
            appendU16(&centralDirectory, 0)
            appendU16(&centralDirectory, 0)
            appendU16(&centralDirectory, 0)
            appendU16(&centralDirectory, 0)
            appendU32(&centralDirectory, 0x81A40000) // regular file 0644
            appendU32(&centralDirectory, localOffset)
            centralDirectory.append(nameBytes)
        }

        let cdOffset = UInt32(out.count)
        let cdSize = UInt32(centralDirectory.count)
        out.append(centralDirectory)

        // End of central directory
        appendU32(&out, eocdSig)
        appendU16(&out, 0)
        appendU16(&out, 0)
        appendU16(&out, UInt16(sortedPaths.count))
        appendU16(&out, UInt16(sortedPaths.count))
        appendU32(&out, cdSize)
        appendU32(&out, cdOffset)
        appendU16(&out, 0)
        return out
    }

    public static func sanitizeRelativePath(
        _ rawPath: String,
        allowDirectoryTrailingSlash: Bool
    ) throws -> String {
        if rawPath.contains("\0") || rawPath.contains("\\") {
            throw SafeZipError.unsafePath(rawPath)
        }
        var p = rawPath
        if p.hasPrefix("/") {
            throw SafeZipError.unsafePath(rawPath)
        }
        if allowDirectoryTrailingSlash && p.hasSuffix("/") {
            p.removeLast()
        }
        let segments = p.split(separator: "/", omittingEmptySubsequences: false)
        var clean: [String] = []
        for seg in segments {
            let s = String(seg)
            if s.isEmpty || s == "." { continue }
            if s == ".." || s.contains(":") {
                throw SafeZipError.unsafePath(rawPath)
            }
            clean.append(s)
        }
        return clean.joined(separator: "/")
    }

    private static func stripCommonSingleRootFolder(_ entries: [(path: String, data: Data)]) -> [String: Data] {
        guard !entries.isEmpty else { return [:] }
        var firstSegments = Set<String>()
        var allHaveSubpath = true
        for (path, _) in entries {
            if let slash = path.firstIndex(of: "/") {
                firstSegments.insert(String(path[..<slash]))
            } else {
                allHaveSubpath = false
                break
            }
        }
        let prefixToStrip: String?
        if allHaveSubpath && firstSegments.count == 1, let only = firstSegments.first {
            prefixToStrip = only + "/"
        } else {
            prefixToStrip = nil
        }

        var map: [String: Data] = [:]
        map.reserveCapacity(entries.count)
        for (path, data) in entries {
            if let prefix = prefixToStrip, path.hasPrefix(prefix) {
                let stripped = String(path.dropFirst(prefix.count))
                if !stripped.isEmpty {
                    map[stripped] = data
                }
            } else {
                map[path] = data
            }
        }
        return map
    }

    private static func findEOCD(bytes: [UInt8]) -> Int? {
        let minStart = max(0, bytes.count - 65557)
        var idx = bytes.count - 22
        while idx >= minStart {
            if readU32(bytes, idx) == eocdSig {
                let commentLen = Int(readU16(bytes, idx + 20))
                if idx + 22 + commentLen == bytes.count {
                    return idx
                }
            }
            idx -= 1
        }
        return nil
    }

    private static func inflateRawDeflate(
        bytes: [UInt8],
        start: Int,
        length: Int,
        maxOutputBytes: Int,
        path: String
    ) throws -> Data {
        if length == 0 { return Data() }
        var stream = compression_stream(
            dst_ptr: UnsafeMutablePointer<UInt8>(bitPattern: 1)!,
            dst_size: 0,
            src_ptr: UnsafePointer<UInt8>(bitPattern: 1)!,
            src_size: 0,
            state: nil
        )
        let initStatus = compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB)
        guard initStatus == COMPRESSION_STATUS_OK else {
            throw SafeZipError.decompressionFailed(path: path)
        }
        defer { compression_stream_destroy(&stream) }

        let chunkSize = 65_536
        var outChunk = [UInt8](repeating: 0, count: chunkSize)
        var result = Data()

        try bytes.withUnsafeBufferPointer { srcBuf in
            guard let base = srcBuf.baseAddress else {
                throw SafeZipError.decompressionFailed(path: path)
            }
            stream.src_ptr = base.advanced(by: start)
            stream.src_size = length

            while true {
                let status: compression_status = outChunk.withUnsafeMutableBufferPointer { dstBuf in
                    stream.dst_ptr = dstBuf.baseAddress!
                    stream.dst_size = chunkSize
                    return compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                }
                let produced = chunkSize - stream.dst_size
                if produced > 0 {
                    if result.count + produced > maxOutputBytes {
                        throw SafeZipError.extractedSizeLimitExceeded(limit: HotThemeQuota.maxExtractedBytes)
                    }
                    result.append(contentsOf: outChunk[0..<produced])
                }
                switch status {
                case COMPRESSION_STATUS_OK:
                    if produced == 0 && stream.src_size == 0 {
                        return
                    }
                case COMPRESSION_STATUS_END:
                    return
                default:
                    throw SafeZipError.decompressionFailed(path: path)
                }
            }
        }
        return result
    }

    private static func deflateRaw(_ data: Data) -> Data? {
        let srcCount = data.count
        let dstCap = max(64, srcCount + 64)
        var dst = [UInt8](repeating: 0, count: dstCap)
        let written: Int = data.withUnsafeBytes { rawSrc in
            guard let srcPtr = rawSrc.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return dst.withUnsafeMutableBufferPointer { dstBuf in
                compression_encode_buffer(
                    dstBuf.baseAddress!,
                    dstCap,
                    srcPtr,
                    srcCount,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
        }
        guard written > 0 else { return nil }
        return Data(dst[0..<written])
    }

    private static func readU16(_ b: [UInt8], _ o: Int) -> UInt16 {
        UInt16(b[o]) | (UInt16(b[o + 1]) << 8)
    }

    private static func readU32(_ b: [UInt8], _ o: Int) -> UInt32 {
        UInt32(b[o])
            | (UInt32(b[o + 1]) << 8)
            | (UInt32(b[o + 2]) << 16)
            | (UInt32(b[o + 3]) << 24)
    }

    private static func appendU16(_ d: inout Data, _ v: UInt16) {
        d.append(UInt8(v & 0xFF))
        d.append(UInt8((v >> 8) & 0xFF))
    }

    private static func appendU32(_ d: inout Data, _ v: UInt32) {
        d.append(UInt8(v & 0xFF))
        d.append(UInt8((v >> 8) & 0xFF))
        d.append(UInt8((v >> 16) & 0xFF))
        d.append(UInt8((v >> 24) & 0xFF))
    }
}
