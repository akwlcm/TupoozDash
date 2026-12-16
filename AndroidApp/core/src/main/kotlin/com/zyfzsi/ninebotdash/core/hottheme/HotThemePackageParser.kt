// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.hottheme

import java.nio.charset.CharacterCodingException
import java.nio.charset.CodingErrorAction

class HotThemePackageException(
    message: String,
    val monorepoSubpaths: List<String>? = null
) : Exception(message)

data class ParsedHotThemeAsset(
    val relativePath: String,
    val data: ByteArray
)

data class ParsedHotThemePackage(
    val manifest: HotThemeManifest,
    val swiftSource: String,
    val previewData: ByteArray?,
    val assets: Map<String, ParsedHotThemeAsset>,
    val totalPackageBytes: Int
)

data class ImageDimensions(
    val width: Int,
    val height: Int,
    val format: String
)

/** Pure-JVM PNG / JPEG / WebP header dimension reader (no Android BitmapFactory dependency). */
object ImageHeaderInspector {
    fun inspect(data: ByteArray): ImageDimensions? =
        inspectPng(data) ?: inspectWebp(data) ?: inspectJpeg(data)

    private fun inspectPng(b: ByteArray): ImageDimensions? {
        if (b.size < 24) return null
        val sig = byteArrayOf(0x89.toByte(), 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A)
        for (i in sig.indices) if (b[i] != sig[i]) return null
        if (b[12] != 0x49.toByte() || b[13] != 0x48.toByte() || b[14] != 0x44.toByte() || b[15] != 0x52.toByte()) {
            return null
        }
        val w = ((b[16].toInt() and 0xFF) shl 24) or ((b[17].toInt() and 0xFF) shl 16) or
            ((b[18].toInt() and 0xFF) shl 8) or (b[19].toInt() and 0xFF)
        val h = ((b[20].toInt() and 0xFF) shl 24) or ((b[21].toInt() and 0xFF) shl 16) or
            ((b[22].toInt() and 0xFF) shl 8) or (b[23].toInt() and 0xFF)
        return if (w > 0 && h > 0) ImageDimensions(w, h, "png") else null
    }

    private fun inspectWebp(b: ByteArray): ImageDimensions? {
        if (b.size < 30) return null
        if (b[0] != 0x52.toByte() || b[1] != 0x49.toByte() || b[2] != 0x46.toByte() || b[3] != 0x46.toByte()) return null
        if (b[8] != 0x57.toByte() || b[9] != 0x45.toByte() || b[10] != 0x42.toByte() || b[11] != 0x50.toByte()) return null
        val chunk = String(b, 12, 4, Charsets.US_ASCII)
        if (chunk == "VP8X") {
            val w = 1 + ((b[24].toInt() and 0xFF) or ((b[25].toInt() and 0xFF) shl 8) or ((b[26].toInt() and 0xFF) shl 16))
            val h = 1 + ((b[27].toInt() and 0xFF) or ((b[28].toInt() and 0xFF) shl 8) or ((b[29].toInt() and 0xFF) shl 16))
            return if (w > 0 && h > 0) ImageDimensions(w, h, "webp") else null
        }
        if (chunk == "VP8L" && b[20] == 0x2F.toByte()) {
            val bits = (b[21].toLong() and 0xFF) or ((b[22].toLong() and 0xFF) shl 8) or
                ((b[23].toLong() and 0xFF) shl 16) or ((b[24].toLong() and 0xFF) shl 24)
            val w = (bits and 0x3FFF).toInt() + 1
            val h = ((bits ushr 14) and 0x3FFF).toInt() + 1
            return if (w > 0 && h > 0) ImageDimensions(w, h, "webp") else null
        }
        if (chunk == "VP8 " && b[23] == 0x9D.toByte() && b[24] == 0x01.toByte() && b[25] == 0x2A.toByte()) {
            val w = ((b[26].toInt() and 0xFF) or ((b[27].toInt() and 0xFF) shl 8)) and 0x3FFF
            val h = ((b[28].toInt() and 0xFF) or ((b[29].toInt() and 0xFF) shl 8)) and 0x3FFF
            return if (w > 0 && h > 0) ImageDimensions(w, h, "webp") else null
        }
        return null
    }

    private fun inspectJpeg(b: ByteArray): ImageDimensions? {
        if (b.size < 4 || b[0] != 0xFF.toByte() || b[1] != 0xD8.toByte()) return null
        var idx = 2
        while (idx + 4 < b.size) {
            if (b[idx] != 0xFF.toByte()) {
                idx++
                continue
            }
            while (idx < b.size && b[idx] == 0xFF.toByte()) idx++
            if (idx >= b.size) break
            val marker = b[idx++].toInt() and 0xFF
            if (marker == 0xD9 || marker == 0xDA) break
            if (marker == 0x01 || marker in 0xD0..0xD7) continue
            if (idx + 2 > b.size) break
            val segLen = ((b[idx].toInt() and 0xFF) shl 8) or (b[idx + 1].toInt() and 0xFF)
            if (segLen < 2 || idx + segLen > b.size) break
            val isSof = marker in 0xC0..0xC3 || marker in 0xC5..0xC7 || marker in 0xC9..0xCB || marker in 0xCD..0xCF
            if (isSof && segLen >= 7) {
                val h = ((b[idx + 3].toInt() and 0xFF) shl 8) or (b[idx + 4].toInt() and 0xFF)
                val w = ((b[idx + 5].toInt() and 0xFF) shl 8) or (b[idx + 6].toInt() and 0xFF)
                return if (w > 0 && h > 0) ImageDimensions(w, h, "jpeg") else null
            }
            idx += segLen
        }
        return null
    }
}

object HotThemePackageParser {
    fun parseMonorepoIndex(files: Map<String, ByteArray>): List<String>? {
        val data = files["ninebot-themes.json"] ?: return null
        val obj = runCatching { MiniJson.parseObject(String(data, Charsets.UTF_8)) }.getOrNull() ?: return null
        val list = obj["themes"] as? List<*> ?: return null
        val cleaned = list.mapNotNull { raw ->
            val s = (raw as? String)?.trim('/', ' ', '\t', '\r', '\n') ?: return@mapNotNull null
            if (s.isEmpty() || s.contains("..")) null else s
        }
        return cleaned.ifEmpty { null }
    }

    fun sliceSubpath(subpath: String, files: Map<String, ByteArray>): Map<String, ByteArray> {
        val cleanSub = subpath.trim('/', ' ', '\t', '\r', '\n')
        if (cleanSub.isEmpty()) return files
        val prefix = "$cleanSub/"
        val sliced = LinkedHashMap<String, ByteArray>()
        for ((path, data) in files) {
            if (path.startsWith(prefix)) {
                val rel = path.removePrefix(prefix)
                if (rel.isNotEmpty()) sliced[rel] = data
            }
        }
        return sliced
    }

    fun parse(
        rawFiles: Map<String, ByteArray>,
        subpath: String? = null,
        allowReservedIdsForTesting: Boolean = false
    ): ParsedHotThemePackage {
        val files = if (!subpath.isNullOrBlank()) sliceSubpath(subpath, rawFiles) else rawFiles

        if (!files.containsKey("theme.json")) {
            val subpaths = parseMonorepoIndex(files)
            val hasRootSwift = files.keys.any { !it.contains('/') && it.endsWith(".swift") }
            if (!subpaths.isNullOrEmpty() && !hasRootSwift) {
                throw HotThemePackageException(
                    "该仓库包含多个主题（${subpaths.joinToString(", ")}），请选择要导入的子主题",
                    monorepoSubpaths = subpaths
                )
            }
        }

        for (path in files.keys) {
            val ext = path.substringAfterLast('.', "").lowercase()
            if (ext in HotThemeQuota.FORBIDDEN_FONT_EXTENSIONS) {
                throw HotThemePackageException("出于安全限制，主题包禁止携带外部字体文件：$path")
            }
        }

        val manifest: HotThemeManifest
        val swiftRelPath: String
        val swiftData: ByteArray

        val manifestData = files["theme.json"]
        if (manifestData != null) {
            manifest = parseThemeJson(manifestData)
            swiftRelPath = manifest.entryFile
            swiftData = files[swiftRelPath]
                ?: throw HotThemePackageException("找不到 entryFile 指定的源码文件：$swiftRelPath")
        } else {
            val discovered = discoverSingleFileSwiftTheme(files)
                ?: throw HotThemePackageException("主题包内未找到有效的 .swift 主题源码文件或 // @ninebot-theme 元数据头")
            manifest = discovered.first
            swiftRelPath = discovered.second
            swiftData = discovered.third
        }

        if (!HotThemeNaming.isValidShortThemeId(manifest.id)) {
            throw HotThemePackageException("非法主题 id（${manifest.id}）：仅支持 2-32 位小写字母、数字和下划线且以字母开头")
        }
        if (!allowReservedIdsForTesting && HotThemeNaming.isReservedBuiltinId(manifest.id)) {
            throw HotThemePackageException("主题 id（${manifest.id}）与内置官方/社区主题保留 ID 冲突，请更换 ID")
        }
        if (swiftData.size > HotThemeQuota.MAX_SWIFT_SOURCE_BYTES) {
            throw HotThemePackageException(
                "主题源码文件过大（${swiftData.size / 1024} KB，上限 ${HotThemeQuota.MAX_SWIFT_SOURCE_BYTES / 1024} KB）"
            )
        }

        val swiftSource = decodeStrictUtf8(swiftData)
            ?: throw HotThemePackageException("主题源码文件非有效 UTF-8 编码：$swiftRelPath")
        if (swiftSource.isEmpty()) {
            throw HotThemePackageException("主题源码文件为空：$swiftRelPath")
        }

        var previewData: ByteArray? = null
        val previewPaths = HashSet<String>()
        if (!manifest.preview.isNullOrEmpty()) {
            previewPaths.add(manifest.preview)
            files[manifest.preview]?.let { data ->
                validateSingleImage(manifest.preview, data)
                previewData = data
            }
        } else {
            for (cand in listOf("preview.jpg", "preview.jpeg", "preview.png", "preview.webp")) {
                val data = files[cand]
                if (data != null) {
                    validateSingleImage(cand, data)
                    previewData = data
                    previewPaths.add(cand)
                    break
                }
            }
        }

        val assetPaths: List<String> = if (manifest.assets.isNotEmpty()) {
            for (ap in manifest.assets) {
                if (!files.containsKey(ap)) {
                    throw HotThemePackageException("theme.json 声明的资源文件不存在：$ap")
                }
            }
            manifest.assets
        } else {
            files.keys.sorted().filter { path ->
                path !in previewPaths && path.substringAfterLast('.', "").lowercase() in HotThemeQuota.ALLOWED_IMAGE_EXTENSIONS
            }
        }

        val validatedAssets = LinkedHashMap<String, ParsedHotThemeAsset>()
        var totalDecodedRgba = 0L
        for (relPath in assetPaths) {
            val imgData = files[relPath] ?: continue
            val dims = validateSingleImage(relPath, imgData)
            totalDecodedRgba += dims.width.toLong() * dims.height.toLong() * 4L
            if (totalDecodedRgba > HotThemeQuota.MAX_TOTAL_DECODED_RGBA_BYTES) {
                throw HotThemePackageException(
                    "主题贴图总解码内存超出预算（${totalDecodedRgba / (1024 * 1024)} MB，上限 ${HotThemeQuota.MAX_TOTAL_DECODED_RGBA_BYTES / (1024 * 1024)} MB）"
                )
            }
            val fileName = relPath.substringAfterLast('/')
            val spriteKey = fileName.substringBeforeLast('.')
            if (spriteKey.isNotEmpty() && !validatedAssets.containsKey(spriteKey)) {
                validatedAssets[spriteKey] = ParsedHotThemeAsset(relPath, imgData)
            }
        }

        var totalBytes = swiftData.size + (previewData?.size ?: 0) + (manifestData?.size ?: 0)
        for (a in validatedAssets.values) totalBytes += a.data.size

        return ParsedHotThemePackage(
            manifest = manifest,
            swiftSource = swiftSource,
            previewData = previewData,
            assets = validatedAssets,
            totalPackageBytes = totalBytes
        )
    }

    fun validateSingleImage(path: String, data: ByteArray): ImageDimensions {
        if (data.size > HotThemeQuota.MAX_SINGLE_IMAGE_BYTES) {
            throw HotThemePackageException("贴图资源过大（$path：${data.size / 1024} KB，上限 ${HotThemeQuota.MAX_SINGLE_IMAGE_BYTES / 1024} KB）")
        }
        val dims = ImageHeaderInspector.inspect(data)
            ?: throw HotThemePackageException("贴图资源校验失败（$path）：非有效 PNG/JPEG/WebP 图片文件头")
        if (dims.width > HotThemeQuota.MAX_IMAGE_DIMENSION || dims.height > HotThemeQuota.MAX_IMAGE_DIMENSION) {
            throw HotThemePackageException(
                "贴图资源校验失败（$path）：尺寸 ${dims.width}×${dims.height} 超出上限 ${HotThemeQuota.MAX_IMAGE_DIMENSION}×${HotThemeQuota.MAX_IMAGE_DIMENSION}"
            )
        }
        return dims
    }

    fun parseNinebotThemeHeader(swiftSource: String): Map<String, String>? {
        var inBlock = false
        val kv = LinkedHashMap<String, String>()
        for (raw in swiftSource.lineSequence()) {
            val s = raw.trim()
            if (!inBlock) {
                if (s == "// @ninebot-theme") inBlock = true
                continue
            }
            if (!s.startsWith("//")) break
            val body = s.removePrefix("//").trim()
            if (body.isEmpty()) break
            val colon = body.indexOf(':')
            if (colon <= 0) break
            val key = body.substring(0, colon).trim()
            val value = body.substring(colon + 1).trim()
            if (key.isNotEmpty()) kv[key] = value
        }
        return kv.ifEmpty { null }
    }

    @Suppress("UNCHECKED_CAST")
    fun parseThemeJson(data: ByteArray): HotThemeManifest {
        val text = decodeStrictUtf8(data) ?: throw HotThemePackageException("theme.json 编码无效")
        val root = runCatching { MiniJson.parseObject(text) }.getOrElse {
            throw HotThemePackageException("theme.json JSON 语法错误：${it.message}")
        }
        val schema = (root["schemaVersion"] as? Number)?.toInt() ?: 1
        if (schema != 1) {
            throw HotThemePackageException("不支持的 theme.json schemaVersion=$schema")
        }

        fun reqStr(key: String): String {
            val v = (root[key] as? String)?.trim().orEmpty()
            if (v.isEmpty()) throw HotThemePackageException("theme.json 缺少必填字段 $key")
            return v
        }

        val id = reqStr("id").lowercase()
        val entryFile = SafeZipExtractor.sanitizeRelativePath(reqStr("entryFile"), allowDirectoryTrailingSlash = false)
        val entry = reqStr("entry")
        val name = ((root["name"] as? String)?.trim()?.ifEmpty { null } ?: id).take(24)
        val shortTag = ((root["shortTag"] as? String)?.trim()?.ifEmpty { null } ?: name).take(16)
        val subtitle = ((root["subtitle"] as? String)?.trim()?.ifEmpty { null } ?: name).take(72)
        val description = ((root["description"] as? String)?.trim()?.ifEmpty { null } ?: subtitle).take(260)
        val author = ((root["author"] as? String)?.trim()?.ifEmpty { null } ?: "社区作者").take(32)
        val authorUrl = sanitizedAuthorUrl(root["authorUrl"] as? String)
        val version = (root["version"] as? String)?.trim()?.ifEmpty { null } ?: "1.0.0"
        val minAppVersion = (root["minAppVersion"] as? String)?.trim()?.ifEmpty { null }
        val license = (root["license"] as? String)?.trim()?.ifEmpty { null } ?: "GPL-3.0-only"
        val appearance = if ((root["appearance"] as? String)?.trim().equals("light", ignoreCase = true)) "light" else "dark"

        val brands = parseStringArray(root["brands"]) ?: listOf("all")
        val screens = parseStringArray(root["screens"]) ?: listOf("all")
        val tags = parseStringArray(root["tags"]) ?: emptyList()
        val assets = (parseStringArray(root["assets"]) ?: emptyList()).map {
            SafeZipExtractor.sanitizeRelativePath(it, allowDirectoryTrailingSlash = false)
        }
        val mirrors = (parseStringArray(root["mirrors"]) ?: emptyList()).filter { it.startsWith("https://") }
        val nitroEntry = (root["nitroEntry"] as? String)?.trim()?.ifEmpty { null }
        val preview = (root["preview"] as? String)?.trim()?.ifEmpty { null }?.let {
            SafeZipExtractor.sanitizeRelativePath(it, allowDirectoryTrailingSlash = false)
        }
        val caps = HotThemeCapabilityFlags.fromJsonMap(root["capabilities"] as? Map<String, Any?>)

        return HotThemeManifest(
            schemaVersion = schema,
            id = id,
            version = version,
            minAppVersion = minAppVersion,
            name = name,
            shortTag = shortTag,
            subtitle = subtitle,
            description = description,
            author = author,
            authorUrl = authorUrl,
            license = license,
            appearance = appearance,
            brands = brands,
            screens = screens,
            tags = tags,
            entryFile = entryFile,
            entry = entry,
            nitroEntry = nitroEntry,
            preview = preview,
            assets = assets,
            capabilities = caps,
            mirrors = mirrors
        )
    }

    private fun discoverSingleFileSwiftTheme(
        files: Map<String, ByteArray>
    ): Triple<HotThemeManifest, String, ByteArray>? {
        val swiftPaths = files.keys.filter { it.endsWith(".swift") }
            .sortedWith(compareBy<String>({ it.count { c -> c == '/' } }, { it }))

        for (path in swiftPaths) {
            val data = files[path] ?: continue
            val text = decodeStrictUtf8(data) ?: continue
            val kv = parseNinebotThemeHeader(text) ?: continue
            val id = kv["id"]?.lowercase() ?: continue
            val entry = kv["entry"] ?: continue

            fun boolFlag(key: String, def: Boolean): Boolean = when (kv[key]?.lowercase()) {
                "true", "yes", "1" -> true
                "false", "no", "0" -> false
                else -> def
            }

            fun splitCsv(key: String, def: List<String>): List<String> =
                kv[key]?.split(',')?.map { it.trim().lowercase() }?.filter { it.isNotEmpty() }?.ifEmpty { null } ?: def

            val name = (kv["name"] ?: id).take(24)
            val shortTag = (kv["shortTag"] ?: name).take(16)
            val subtitle = (kv["subtitle"] ?: name).take(72)
            val desc = (kv["description"] ?: subtitle).take(260)
            val author = (kv["author"] ?: "社区作者").take(32)
            val appearance = if (kv["appearance"].equals("light", ignoreCase = true)) "light" else "dark"

            val previewPath = listOf("preview.jpg", "preview.jpeg", "preview.png", "preview.webp")
                .firstOrNull { files.containsKey(it) }
            val assetPaths = files.keys.sorted().filter { cand ->
                cand != previewPath && cand.substringAfterLast('.', "").lowercase() in HotThemeQuota.ALLOWED_IMAGE_EXTENSIONS
            }

            val manifest = HotThemeManifest(
                schemaVersion = 1,
                id = id,
                version = kv["version"]?.ifEmpty { null } ?: "1.0.0",
                minAppVersion = kv["minAppVersion"]?.ifEmpty { null },
                name = name,
                shortTag = shortTag,
                subtitle = subtitle,
                description = desc,
                author = author,
                authorUrl = sanitizedAuthorUrl(kv["authorUrl"]),
                license = kv["license"]?.ifEmpty { null } ?: "GPL-3.0-only",
                appearance = appearance,
                brands = splitCsv("brands", listOf("all")),
                screens = splitCsv("screens", listOf("all")),
                tags = splitCsv("tags", emptyList()),
                entryFile = path,
                entry = entry,
                nitroEntry = kv["nitroEntry"]?.ifEmpty { null },
                preview = previewPath,
                assets = assetPaths,
                capabilities = HotThemeCapabilityFlags(
                    reactive = boolFlag("reactive", true),
                    navigation = boolFlag("navigation", true),
                    mapBackdrop = boolFlag("mapBackdrop", true),
                    continuousDynamic = boolFlag("continuousDynamic", false),
                    fullScreenMap = boolFlag("fullScreenMap", false),
                    requiresNinebotBLE = boolFlag("requiresNinebotBLE", false),
                    usesGear = boolFlag("usesGear", false),
                    nitroOpaqueTakeover = boolFlag("nitroOpaqueTakeover", false),
                    customWallpaper = boolFlag("customWallpaper", false)
                ),
                mirrors = emptyList()
            )
            return Triple(manifest, path, data)
        }
        return null
    }

    private fun parseStringArray(raw: Any?): List<String>? = when (raw) {
        is List<*> -> raw.mapNotNull { (it as? String)?.trim()?.ifEmpty { null } }
        is String -> raw.split(',').map { it.trim() }.filter { it.isNotEmpty() }
        else -> null
    }

    private fun sanitizedAuthorUrl(raw: String?): String? {
        val t = raw?.trim().orEmpty()
        if (t.isEmpty()) return null
        val allowed = listOf(
            "https://github.com/",
            "https://gitee.com/",
            "https://gitcode.com/",
            "https://atomgit.com/"
        )
        return if (allowed.any { t.startsWith(it) }) t else null
    }

    private fun decodeStrictUtf8(bytes: ByteArray): String? = try {
        val decoder = Charsets.UTF_8.newDecoder()
            .onMalformedInput(CodingErrorAction.REPORT)
            .onUnmappableCharacter(CodingErrorAction.REPORT)
        decoder.decode(java.nio.ByteBuffer.wrap(bytes)).toString()
    } catch (_: CharacterCodingException) {
        null
    }
}
