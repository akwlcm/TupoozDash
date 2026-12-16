// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

public enum HotThemePackageError: LocalizedError, Equatable, Sendable {
    case missingSwiftSource
    case missingThemeMetadata(String)
    case invalidManifest(String)
    case invalidThemeId(String)
    case reservedThemeId(String)
    case sourceTooLarge(actual: Int, limit: Int)
    case invalidUTF8Source(String)
    case missingReferencedAsset(String)
    case invalidImageAsset(path: String, reason: String)
    case imageMemoryBudgetExceeded(actualBytes: Int, limitBytes: Int)
    case forbiddenFontFile(String)
    case monorepoRequiresSelection([String])

    public var errorDescription: String? {
        switch self {
        case .missingSwiftSource:
            return "主题包内未找到有效的 .swift 主题源码文件"
        case .missingThemeMetadata(let detail):
            return "主题缺少 theme.json 或 // @ninebot-theme 元数据头：\(detail)"
        case .invalidManifest(let detail):
            return "theme.json 清单格式错误：\(detail)"
        case .invalidThemeId(let id):
            return "非法主题 id（\(id)）：仅支持 2-32 位小写字母、数字和下划线且以字母开头"
        case .reservedThemeId(let id):
            return "主题 id（\(id)）与内置官方/社区主题保留 ID 冲突，请更换 ID"
        case .sourceTooLarge(let actual, let limit):
            return "主题源码文件过大（\(actual / 1024) KB，上限 \(limit / 1024) KB）"
        case .invalidUTF8Source(let file):
            return "主题源码文件非有效 UTF-8 编码：\(file)"
        case .missingReferencedAsset(let path):
            return "theme.json 声明的资源文件不存在：\(path)"
        case .invalidImageAsset(let path, let reason):
            return "贴图资源校验失败（\(path)）：\(reason)"
        case .imageMemoryBudgetExceeded(let actual, let limit):
            return "主题贴图总解码内存超出预算（\(actual / (1024 * 1024)) MB，上限 \(limit / (1024 * 1024)) MB）"
        case .forbiddenFontFile(let path):
            return "出于安全限制，主题包禁止携带外部字体文件：\(path)"
        case .monorepoRequiresSelection(let subpaths):
            return "该仓库包含多个主题（\(subpaths.joined(separator: ", "))），请选择要导入的子主题"
        }
    }
}

/// Validated, self-contained hot theme payload ready for FluxVM compilation & atomic installation.
public struct ParsedHotThemePackage: Equatable, Sendable {
    public let manifest: HotThemeManifest
    public let swiftSource: String
    public let previewData: Data?
    /// Normalized asset basename (without extension) -> (relativePath, rawBytes)
    public let assets: [String: (relativePath: String, data: Data)]
    public let totalPackageBytes: Int

    public static func == (lhs: ParsedHotThemePackage, rhs: ParsedHotThemePackage) -> Bool {
        lhs.manifest == rhs.manifest
            && lhs.swiftSource == rhs.swiftSource
            && lhs.previewData == rhs.previewData
            && lhs.totalPackageBytes == rhs.totalPackageBytes
            && lhs.assets.count == rhs.assets.count
    }
}

/// Pure-Swift image header dimension inspector (PNG / JPEG / WebP) avoiding full bitmap decode during validation.
public enum ImageHeaderInspector {
    public struct ImageDimensions: Equatable, Sendable {
        public let width: Int
        public let height: Int
        public let format: String
    }

    public static func inspect(_ data: Data) -> ImageDimensions? {
        let bytes = [UInt8](data)
        if let png = inspectPNG(bytes) { return png }
        if let webp = inspectWebP(bytes) { return webp }
        if let jpeg = inspectJPEG(bytes) { return jpeg }
        return nil
    }

    private static func inspectPNG(_ b: [UInt8]) -> ImageDimensions? {
        guard b.count >= 24 else { return nil }
        let sig: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        for i in 0..<8 where b[i] != sig[i] { return nil }
        guard b[12] == 0x49 && b[13] == 0x48 && b[14] == 0x44 && b[15] == 0x52 else { return nil }
        let w = (Int(b[16]) << 24) | (Int(b[17]) << 16) | (Int(b[18]) << 8) | Int(b[19])
        let h = (Int(b[20]) << 24) | (Int(b[21]) << 16) | (Int(b[22]) << 8) | Int(b[23])
        guard w > 0, h > 0 else { return nil }
        return ImageDimensions(width: w, height: h, format: "png")
    }

    private static func inspectWebP(_ b: [UInt8]) -> ImageDimensions? {
        guard b.count >= 30 else { return nil }
        guard b[0] == 0x52 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x46,
              b[8] == 0x57 && b[9] == 0x45 && b[10] == 0x42 && b[11] == 0x50 else { return nil }
        let chunk = String(bytes: b[12..<16], encoding: .ascii)
        if chunk == "VP8X", b.count >= 30 {
            let w = 1 + (Int(b[24]) | (Int(b[25]) << 8) | (Int(b[26]) << 16))
            let h = 1 + (Int(b[27]) | (Int(b[28]) << 8) | (Int(b[29]) << 16))
            return w > 0 && h > 0 ? ImageDimensions(width: w, height: h, format: "webp") : nil
        }
        if chunk == "VP8L", b.count >= 25, b[20] == 0x2F {
            let bits = UInt32(b[21]) | (UInt32(b[22]) << 8) | (UInt32(b[23]) << 16) | (UInt32(b[24]) << 24)
            let w = Int(bits & 0x3FFF) + 1
            let h = Int((bits >> 14) & 0x3FFF) + 1
            return w > 0 && h > 0 ? ImageDimensions(width: w, height: h, format: "webp") : nil
        }
        if chunk == "VP8 ", b.count >= 30, b[23] == 0x9D && b[24] == 0x01 && b[25] == 0x2A {
            let w = (Int(b[26]) | (Int(b[27]) << 8)) & 0x3FFF
            let h = (Int(b[28]) | (Int(b[29]) << 8)) & 0x3FFF
            return w > 0 && h > 0 ? ImageDimensions(width: w, height: h, format: "webp") : nil
        }
        return nil
    }

    private static func inspectJPEG(_ b: [UInt8]) -> ImageDimensions? {
        guard b.count >= 4, b[0] == 0xFF && b[1] == 0xD8 else { return nil }
        var idx = 2
        while idx + 4 < b.count {
            if b[idx] != 0xFF {
                idx += 1
                continue
            }
            while idx < b.count && b[idx] == 0xFF { idx += 1 }
            guard idx < b.count else { break }
            let marker = b[idx]
            idx += 1
            if marker == 0xD9 || marker == 0xDA { break }
            if marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7) { continue }
            guard idx + 2 <= b.count else { break }
            let segLen = (Int(b[idx]) << 8) | Int(b[idx + 1])
            guard segLen >= 2, idx + segLen <= b.count else { break }
            let isSOF = (marker >= 0xC0 && marker <= 0xC3)
                || (marker >= 0xC5 && marker <= 0xC7)
                || (marker >= 0xC9 && marker <= 0xCB)
                || (marker >= 0xCD && marker <= 0xCF)
            if isSOF && segLen >= 7 {
                let h = (Int(b[idx + 3]) << 8) | Int(b[idx + 4])
                let w = (Int(b[idx + 5]) << 8) | Int(b[idx + 6])
                if w > 0 && h > 0 {
                    return ImageDimensions(width: w, height: h, format: "jpeg")
                }
                return nil
            }
            idx += segLen
        }
        return nil
    }
}

/// Parses & validates a hot theme package from an in-memory file map (`relativePath -> Data`).
/// Supports both formal `theme.json` manifests and zero-config single-file `// @ninebot-theme` sources.
public enum HotThemePackageParser {
    /// Extracts multi-theme subpath list if `ninebot-themes.json` is present at root.
    public static func parseMonorepoIndex(from files: [String: Data]) -> [String]? {
        guard let data = files["ninebot-themes.json"],
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = obj["themes"] as? [String] else {
            return nil
        }
        let cleaned = list.compactMap { raw -> String? in
            let t = raw.trimmingCharacters(in: CharacterSet(charactersIn: "/ \t\r\n"))
            return t.isEmpty || t.contains("..") ? nil : t
        }
        return cleaned.isEmpty ? nil : cleaned
    }

    /// Slices a file map down to a subpath inside a monorepo.
    public static func sliceSubpath(_ subpath: String, in files: [String: Data]) -> [String: Data] {
        let cleanSub = subpath.trimmingCharacters(in: CharacterSet(charactersIn: "/ \t\r\n"))
        guard !cleanSub.isEmpty else { return files }
        let prefix = cleanSub + "/"
        var sliced: [String: Data] = [:]
        for (path, data) in files where path.hasPrefix(prefix) {
            let rel = String(path.dropFirst(prefix.count))
            if !rel.isEmpty {
                sliced[rel] = data
            }
        }
        return sliced
    }

    public static func parse(
        files rawFiles: [String: Data],
        subpath: String? = nil,
        allowReservedIdsForTesting: Bool = false
    ) throws -> ParsedHotThemePackage {
        let files: [String: Data]
        if let subpath, !subpath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            files = sliceSubpath(subpath, in: rawFiles)
        } else {
            files = rawFiles
        }

        // Check for monorepo root without theme.json and without top-level .swift.
        if files["theme.json"] == nil, let subpaths = parseMonorepoIndex(from: files), !subpaths.isEmpty {
            let hasRootSwift = files.keys.contains { !$0.contains("/") && $0.hasSuffix(".swift") }
            if !hasRootSwift {
                throw HotThemePackageError.monorepoRequiresSelection(subpaths)
            }
        }

        for path in files.keys {
            let ext = (path as NSString).pathExtension.lowercased()
            if HotThemeQuota.forbiddenFontExtensions.contains(ext) {
                throw HotThemePackageError.forbiddenFontFile(path)
            }
        }

        let manifest: HotThemeManifest
        let swiftRelPath: String
        let swiftData: Data

        if let manifestData = files["theme.json"] {
            manifest = try parseThemeJSON(manifestData, files: files)
            swiftRelPath = manifest.entryFile
            guard let srcData = files[swiftRelPath] else {
                throw HotThemePackageError.invalidManifest("找不到 entryFile 指定的源码文件：\(swiftRelPath)")
            }
            swiftData = srcData
        } else {
            // Zero-config fallback: find .swift file with `// @ninebot-theme` header.
            guard let discovered = discoverSingleFileSwiftTheme(in: files) else {
                throw HotThemePackageError.missingSwiftSource
            }
            manifest = discovered.manifest
            swiftRelPath = discovered.path
            swiftData = discovered.data
        }

        guard HotThemeNaming.isValidShortThemeId(manifest.id) else {
            throw HotThemePackageError.invalidThemeId(manifest.id)
        }
        if !allowReservedIdsForTesting && HotThemeNaming.isReservedBuiltinId(manifest.id) {
            throw HotThemePackageError.reservedThemeId(manifest.id)
        }

        guard swiftData.count <= HotThemeQuota.maxSwiftSourceBytes else {
            throw HotThemePackageError.sourceTooLarge(actual: swiftData.count, limit: HotThemeQuota.maxSwiftSourceBytes)
        }
        guard let swiftSource = String(data: swiftData, encoding: .utf8), !swiftSource.isEmpty else {
            throw HotThemePackageError.invalidUTF8Source(swiftRelPath)
        }

        // Preview image validation (optional).
        var previewData: Data? = nil
        var previewPathSet = Set<String>()
        if let p = manifest.preview, !p.isEmpty {
            previewPathSet.insert(p)
            if let data = files[p] {
                try validateSingleImage(path: p, data: data)
                previewData = data
            }
        } else {
            for candidate in ["preview.jpg", "preview.jpeg", "preview.png", "preview.webp"] {
                if let data = files[candidate] {
                    try validateSingleImage(path: candidate, data: data)
                    previewData = data
                    previewPathSet.insert(candidate)
                    break
                }
            }
        }

        // Asset validation & RGBA decoded footprint check.
        var assetPaths: [String]
        if !manifest.assets.isEmpty {
            assetPaths = manifest.assets
            for ap in assetPaths where files[ap] == nil {
                throw HotThemePackageError.missingReferencedAsset(ap)
            }
        } else {
            assetPaths = files.keys.sorted().filter { path in
                guard !previewPathSet.contains(path) else { return false }
                let ext = (path as NSString).pathExtension.lowercased()
                return HotThemeQuota.allowedImageExtensions.contains(ext)
            }
        }

        var validatedAssets: [String: (relativePath: String, data: Data)] = [:]
        var totalDecodedRGBA = 0
        for relPath in assetPaths {
            guard let imgData = files[relPath] else { continue }
            let dims = try validateSingleImage(path: relPath, data: imgData)
            totalDecodedRGBA += dims.width * dims.height * 4
            if totalDecodedRGBA > HotThemeQuota.maxTotalDecodedImageRGBABytes {
                throw HotThemePackageError.imageMemoryBudgetExceeded(
                    actualBytes: totalDecodedRGBA,
                    limitBytes: HotThemeQuota.maxTotalDecodedImageRGBABytes
                )
            }
            let spriteKey = ((relPath as NSString).lastPathComponent as NSString).deletingPathExtension
            if !spriteKey.isEmpty && validatedAssets[spriteKey] == nil {
                validatedAssets[spriteKey] = (relPath, imgData)
            }
        }

        var totalBytes = swiftData.count + (previewData?.count ?? 0)
        for item in validatedAssets.values {
            totalBytes += item.data.count
        }
        if let mData = files["theme.json"] {
            totalBytes += mData.count
        }

        return ParsedHotThemePackage(
            manifest: manifest,
            swiftSource: swiftSource,
            previewData: previewData,
            assets: validatedAssets,
            totalPackageBytes: totalBytes
        )
    }

    @discardableResult
    public static func validateSingleImage(path: String, data: Data) throws -> ImageHeaderInspector.ImageDimensions {
        guard data.count <= HotThemeQuota.maxSingleImageBytes else {
            throw HotThemePackageError.invalidImageAsset(
                path: path,
                reason: "单图体积超限（\(data.count / 1024) KB，上限 \(HotThemeQuota.maxSingleImageBytes / 1024) KB）"
            )
        }
        guard let dims = ImageHeaderInspector.inspect(data) else {
            throw HotThemePackageError.invalidImageAsset(path: path, reason: "非有效 PNG/JPEG/WebP 图片文件头")
        }
        guard dims.width <= HotThemeQuota.maxImageDimension && dims.height <= HotThemeQuota.maxImageDimension else {
            throw HotThemePackageError.invalidImageAsset(
                path: path,
                reason: "图片尺寸 \(dims.width)×\(dims.height) 超出上限 \(HotThemeQuota.maxImageDimension)×\(HotThemeQuota.maxImageDimension)"
            )
        }
        return dims
    }

    /// Parses `// @ninebot-theme` header key-value metadata directly from a Swift theme source file.
    public static func parseNinebotThemeHeader(from swiftSource: String) -> [String: String]? {
        let lines = swiftSource.components(separatedBy: .newlines)
        var inBlock = false
        var kv: [String: String] = [:]
        for raw in lines {
            let s = raw.trimmingCharacters(in: .whitespaces)
            if !inBlock {
                if s == "// @ninebot-theme" {
                    inBlock = true
                }
                continue
            }
            if !s.hasPrefix("//") { break }
            let body = String(s.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            if body.isEmpty { break }
            guard let colon = body.firstIndex(of: ":") else { break }
            let key = String(body[..<colon]).trimmingCharacters(in: .whitespaces)
            let val = String(body[body.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if !key.isEmpty {
                kv[key] = val
            }
        }
        return kv.isEmpty ? nil : kv
    }

    private static func parseThemeJSON(_ data: Data, files: [String: Data]) throws -> HotThemeManifest {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw HotThemePackageError.invalidManifest("JSON 语法解析失败")
        }
        let schema = (root["schemaVersion"] as? Int) ?? 1
        guard schema == 1 else {
            throw HotThemePackageError.invalidManifest("不支持的 schemaVersion=\(schema)")
        }

        func reqStr(_ key: String) throws -> String {
            guard let v = (root[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty else {
                throw HotThemePackageError.invalidManifest("缺少必填字段 \(key)")
            }
            return v
        }

        let id = try reqStr("id").lowercased()
        let entryFile = try reqStr("entryFile")
        let entry = try reqStr("entry")
        let name = String(((root["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? id).prefix(24))
        let shortTag = String(((root["shortTag"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? name).prefix(16))
        let subtitle = String(((root["subtitle"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? name).prefix(72))
        let desc = String(((root["description"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? subtitle).prefix(260))
        let author = String(((root["author"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "社区作者").prefix(32))
        let authorUrl = sanitizedAuthorURL(root["authorUrl"] as? String)
        let version = ((root["version"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? "1.0.0"
        let minAppVersion = (root["minAppVersion"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let license = ((root["license"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? "GPL-3.0-only"
        let appearance = ((root["appearance"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) == "light" ? "light" : "dark"

        let brands = parseStringArray(root["brands"]) ?? ["all"]
        let screens = parseStringArray(root["screens"]) ?? ["all"]
        let tags = parseStringArray(root["tags"]) ?? []
        let assets = (parseStringArray(root["assets"]) ?? []).compactMap { try? SafeZipExtractor.sanitizeRelativePath($0, allowDirectoryTrailingSlash: false) }
        let mirrors = (parseStringArray(root["mirrors"]) ?? []).filter { $0.hasPrefix("https://") }
        let nitroEntry = (root["nitroEntry"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        let preview = (root["preview"] as? String).flatMap { try? SafeZipExtractor.sanitizeRelativePath($0, allowDirectoryTrailingSlash: false) }?.nilIfEmpty

        let capObj = root["capabilities"] as? [String: Any] ?? [:]
        let caps = HotThemeCapabilityFlags(
            reactive: (capObj["reactive"] as? Bool) ?? true,
            navigation: (capObj["navigation"] as? Bool) ?? true,
            mapBackdrop: (capObj["mapBackdrop"] as? Bool) ?? true,
            continuousDynamic: (capObj["continuousDynamic"] as? Bool) ?? false,
            fullScreenMap: (capObj["fullScreenMap"] as? Bool) ?? false,
            requiresNinebotBLE: (capObj["requiresNinebotBLE"] as? Bool) ?? false,
            usesGear: (capObj["usesGear"] as? Bool) ?? false,
            nitroOpaqueTakeover: (capObj["nitroOpaqueTakeover"] as? Bool) ?? false,
            customWallpaper: (capObj["customWallpaper"] as? Bool) ?? false
        )

        let cleanEntryFile = try SafeZipExtractor.sanitizeRelativePath(entryFile, allowDirectoryTrailingSlash: false)
        return HotThemeManifest(
            schemaVersion: schema,
            id: id,
            version: version,
            minAppVersion: minAppVersion?.nilIfEmpty,
            name: name,
            shortTag: shortTag,
            subtitle: subtitle,
            description: desc,
            author: author,
            authorUrl: authorUrl,
            license: license,
            appearance: appearance,
            brands: brands,
            screens: screens,
            tags: tags,
            entryFile: cleanEntryFile,
            entry: entry,
            nitroEntry: nitroEntry,
            preview: preview,
            assets: assets,
            capabilities: caps,
            mirrors: mirrors
        )
    }

    private static func discoverSingleFileSwiftTheme(
        in files: [String: Data]
    ) -> (manifest: HotThemeManifest, path: String, data: Data)? {
        let swiftPaths = files.keys.filter { $0.hasSuffix(".swift") }.sorted { a, b in
            let aDepth = a.filter { $0 == "/" }.count
            let bDepth = b.filter { $0 == "/" }.count
            return aDepth != bDepth ? aDepth < bDepth : a < b
        }

        for path in swiftPaths {
            guard let data = files[path], let text = String(data: data, encoding: .utf8) else { continue }
            guard let kv = parseNinebotThemeHeader(from: text) else { continue }
            guard let id = kv["id"]?.lowercased(), let entry = kv["entry"] else { continue }

            func parseBoolFlag(_ key: String, default def: Bool) -> Bool {
                guard let raw = kv[key]?.lowercased() else { return def }
                if raw == "true" || raw == "yes" || raw == "1" { return true }
                if raw == "false" || raw == "no" || raw == "0" { return false }
                return def
            }

            func splitCSV(_ key: String, default def: [String]) -> [String] {
                guard let raw = kv[key], !raw.isEmpty else { return def }
                let items = raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
                return items.isEmpty ? def : items
            }

            let name = String((kv["name"] ?? id).prefix(24))
            let shortTag = String((kv["shortTag"] ?? name).prefix(16))
            let subtitle = String((kv["subtitle"] ?? name).prefix(72))
            let desc = String((kv["description"] ?? subtitle).prefix(260))
            let author = String((kv["author"] ?? "社区作者").prefix(32))
            let appearance = (kv["appearance"]?.lowercased() == "light") ? "light" : "dark"

            let previewPath = ["preview.jpg", "preview.jpeg", "preview.png", "preview.webp"].first { files[$0] != nil }
            let assetPaths = files.keys.sorted().filter { candidate in
                guard candidate != previewPath else { return false }
                let ext = (candidate as NSString).pathExtension.lowercased()
                return HotThemeQuota.allowedImageExtensions.contains(ext)
            }

            let manifest = HotThemeManifest(
                schemaVersion: 1,
                id: id,
                version: kv["version"]?.nilIfEmpty ?? "1.0.0",
                minAppVersion: kv["minAppVersion"]?.nilIfEmpty,
                name: name,
                shortTag: shortTag,
                subtitle: subtitle,
                description: desc,
                author: author,
                authorUrl: sanitizedAuthorURL(kv["authorUrl"]),
                license: kv["license"]?.nilIfEmpty ?? "GPL-3.0-only",
                appearance: appearance,
                brands: splitCSV("brands", default: ["all"]),
                screens: splitCSV("screens", default: ["all"]),
                tags: splitCSV("tags", default: []),
                entryFile: path,
                entry: entry,
                nitroEntry: kv["nitroEntry"]?.nilIfEmpty,
                preview: previewPath,
                assets: assetPaths,
                capabilities: HotThemeCapabilityFlags(
                    reactive: parseBoolFlag("reactive", default: true),
                    navigation: parseBoolFlag("navigation", default: true),
                    mapBackdrop: parseBoolFlag("mapBackdrop", default: true),
                    continuousDynamic: parseBoolFlag("continuousDynamic", default: false),
                    fullScreenMap: parseBoolFlag("fullScreenMap", default: false),
                    requiresNinebotBLE: parseBoolFlag("requiresNinebotBLE", default: false),
                    usesGear: parseBoolFlag("usesGear", default: false),
                    nitroOpaqueTakeover: parseBoolFlag("nitroOpaqueTakeover", default: false),
                    customWallpaper: parseBoolFlag("customWallpaper", default: false)
                ),
                mirrors: []
            )
            return (manifest, path, data)
        }
        return nil
    }

    private static func parseStringArray(_ raw: Any?) -> [String]? {
        if let arr = raw as? [String] {
            return arr.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        if let str = raw as? String {
            return str.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        return nil
    }

    private static func sanitizedAuthorURL(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        let allowedPrefixes = [
            "https://github.com/",
            "https://gitee.com/",
            "https://gitcode.com/",
            "https://atomgit.com/"
        ]
        guard allowedPrefixes.contains(where: { trimmed.hasPrefix($0) }), URL(string: trimmed) != nil else {
            return nil
        }
        return trimmed
    }
}

private extension String {
    var nilIfEmpty: String? {
        let t = trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}
