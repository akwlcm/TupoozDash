// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.hottheme

import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.util.zip.CRC32
import java.util.zip.ZipEntry
import java.util.zip.ZipInputStream
import java.util.zip.ZipOutputStream

class SafeZipException(message: String) : Exception(message)

/**
 * Pure-JVM ZIP archive extractor enforcing Zip-Slip, symlink, forbidden font,
 * file-count, and Zip-Bomb size limits, plus automatic single-root folder stripping.
 */
object SafeZipExtractor {
    fun isLikelyZipHeader(data: ByteArray): Boolean {
        if (data.size < 4) return false
        return data[0] == 0x50.toByte() && data[1] == 0x4B.toByte() &&
            (data[2] == 0x03.toByte() || data[2] == 0x05.toByte()) &&
            (data[3] == 0x04.toByte() || data[3] == 0x06.toByte())
    }

    fun extractFiles(
        zipData: ByteArray,
        maxArchiveBytes: Int = HotThemeQuota.MAX_ZIP_BYTES,
        maxTotalExtractedBytes: Int = HotThemeQuota.MAX_EXTRACTED_BYTES,
        maxFileCount: Int = HotThemeQuota.MAX_FILE_COUNT
    ): Map<String, ByteArray> {
        if (zipData.size > maxArchiveBytes) {
            throw SafeZipException("主题压缩包过大（${zipData.size / 1024} KB，上限 ${maxArchiveBytes / (1024 * 1024)} MB）")
        }
        if (zipData.size < 22 || !isLikelyZipHeader(zipData)) {
            throw SafeZipException("无效的 ZIP 主题压缩包头")
        }
        rejectSymlinksInCentralDirectory(zipData)

        val entries = ArrayList<Pair<String, ByteArray>>()
        var totalExtracted = 0
        val buf = ByteArray(16_384)

        ZipInputStream(ByteArrayInputStream(zipData)).use { zis ->
            while (true) {
                val entry = zis.nextEntry ?: break
                val rawName = entry.name
                if (rawName.startsWith("__MACOSX/") || rawName.endsWith("/.DS_Store") || rawName == ".DS_Store") {
                    zis.closeEntry()
                    continue
                }

                val isDir = entry.isDirectory || rawName.endsWith("/")
                val normalized = sanitizeRelativePath(rawName, allowDirectoryTrailingSlash = isDir)
                if (isDir || normalized.isEmpty()) {
                    zis.closeEntry()
                    continue
                }

                val ext = normalized.substringAfterLast('.', "").lowercase()
                if (ext in HotThemeQuota.FORBIDDEN_FONT_EXTENSIONS) {
                    throw SafeZipException("出于安全限制，主题包禁止包含外部字体文件：$normalized")
                }
                if (entries.size >= maxFileCount) {
                    throw SafeZipException("压缩包内文件数量超过上限（最多 $maxFileCount 个文件）")
                }

                val baos = ByteArrayOutputStream()
                val crc = CRC32()
                while (true) {
                    val read = zis.read(buf)
                    if (read <= 0) break
                    totalExtracted += read
                    if (totalExtracted > maxTotalExtractedBytes) {
                        throw SafeZipException("解压后总大小超出安全上限（${maxTotalExtractedBytes / (1024 * 1024)} MB）")
                    }
                    baos.write(buf, 0, read)
                    crc.update(buf, 0, read)
                }
                zis.closeEntry()

                if (entry.crc >= 0 && crc.value != entry.crc) {
                    throw SafeZipException("压缩包文件 CRC-32 校验失败：$normalized")
                }
                entries.add(normalized to baos.toByteArray())
            }
        }

        if (entries.isEmpty()) {
            throw SafeZipException("压缩包为空或未包含有效文件")
        }
        return stripCommonSingleRootFolder(entries)
    }

    fun createZipData(files: Map<String, ByteArray>): ByteArray {
        val baos = ByteArrayOutputStream()
        ZipOutputStream(baos).use { zos ->
            for (path in files.keys.sorted()) {
                val data = files[path] ?: continue
                val clean = sanitizeRelativePath(path, allowDirectoryTrailingSlash = false)
                if (clean.isEmpty()) continue
                val entry = ZipEntry(clean)
                zos.putNextEntry(entry)
                zos.write(data)
                zos.closeEntry()
            }
        }
        return baos.toByteArray()
    }

    fun sanitizeRelativePath(rawPath: String, allowDirectoryTrailingSlash: Boolean): String {
        if (rawPath.contains('\u0000') || rawPath.contains('\\') || rawPath.startsWith('/')) {
            throw SafeZipException("拦截到不安全的压缩包路径：$rawPath")
        }
        val trimmed = if (allowDirectoryTrailingSlash && rawPath.endsWith("/")) {
            rawPath.dropLast(1)
        } else {
            rawPath
        }
        val segments = trimmed.split('/')
        val clean = ArrayList<String>(segments.size)
        for (seg in segments) {
            if (seg.isEmpty() || seg == ".") continue
            if (seg == ".." || seg.contains(':')) {
                throw SafeZipException("拦截到不安全的压缩包路径：$rawPath")
            }
            clean.add(seg)
        }
        return clean.joinToString("/")
    }

    private fun stripCommonSingleRootFolder(entries: List<Pair<String, ByteArray>>): Map<String, ByteArray> {
        val firstSegments = HashSet<String>()
        var allHaveSubpath = true
        for ((path, _) in entries) {
            val slash = path.indexOf('/')
            if (slash > 0) {
                firstSegments.add(path.substring(0, slash))
            } else {
                allHaveSubpath = false
                break
            }
        }
        val prefix = if (allHaveSubpath && firstSegments.size == 1) "${firstSegments.first()}/" else null
        val result = LinkedHashMap<String, ByteArray>(entries.size)
        for ((path, data) in entries) {
            val key = if (prefix != null && path.startsWith(prefix)) path.removePrefix(prefix) else path
            if (key.isNotEmpty()) result[key] = data
        }
        return result
    }

    private fun rejectSymlinksInCentralDirectory(bytes: ByteArray) {
        val minStart = maxOf(0, bytes.size - 65557)
        var eocd = -1
        for (i in (bytes.size - 22) downTo minStart) {
            if (readU32(bytes, i) == 0x06054B50L) {
                val commentLen = readU16(bytes, i + 20)
                if (i + 22 + commentLen == bytes.size) {
                    eocd = i
                    break
                }
            }
        }
        if (eocd < 0) return
        val entryCount = readU16(bytes, eocd + 10)
        val cdSize = readU32(bytes, eocd + 12).toInt()
        val cdOffset = readU32(bytes, eocd + 16).toInt()
        if (cdOffset < 0 || cdSize < 0 || cdOffset + cdSize > bytes.size) return

        var cursor = cdOffset
        repeat(entryCount) {
            if (cursor + 46 > cdOffset + cdSize || readU32(bytes, cursor) != 0x02014B50L) return
            val versionMadeBy = readU16(bytes, cursor + 4)
            val nameLen = readU16(bytes, cursor + 28)
            val extraLen = readU16(bytes, cursor + 30)
            val commentLen = readU16(bytes, cursor + 32)
            val externalAttr = readU32(bytes, cursor + 38)
            val nameStart = cursor + 46
            val nameEnd = minOf(bytes.size, nameStart + nameLen)
            val hostOs = versionMadeBy ushr 8
            if (hostOs == 3 || hostOs == 19) {
                val unixMode = (externalAttr ushr 16) and 0xF000L
                if (unixMode == 0xA000L) {
                    val rawName = String(bytes, nameStart, nameEnd - nameStart, Charsets.UTF_8)
                    throw SafeZipException("出于安全限制，主题包禁止包含符号链接：$rawName")
                }
            }
            cursor = nameStart + nameLen + extraLen + commentLen
        }
    }

    private fun readU16(b: ByteArray, o: Int): Int =
        (b[o].toInt() and 0xFF) or ((b[o + 1].toInt() and 0xFF) shl 8)

    private fun readU32(b: ByteArray, o: Int): Long =
        (b[o].toLong() and 0xFFL) or
            ((b[o + 1].toLong() and 0xFFL) shl 8) or
            ((b[o + 2].toLong() and 0xFFL) shl 16) or
            ((b[o + 3].toLong() and 0xFFL) shl 24)
}
