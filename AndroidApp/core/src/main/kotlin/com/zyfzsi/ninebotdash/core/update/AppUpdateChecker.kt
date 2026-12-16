// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.update

import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLDecoder
import java.nio.charset.StandardCharsets

/**
 * Parsed semantic version (e.g. `v1.3.5`, `v1.6.7.1`, `1.3.1-beta.5`) with SemVer 2.0 + 4-part ordering.
 */
data class AppSemanticVersion(
    val major: Int,
    val minor: Int,
    val patch: Int,
    val revision: Int = 0,
    val prereleaseIdentifiers: List<String> = emptyList()
) : Comparable<AppSemanticVersion> {

    val isPrerelease: Boolean get() = prereleaseIdentifiers.isNotEmpty()
    val coreString: String
        get() = if (revision > 0) "$major.$minor.$patch.$revision" else "$major.$minor.$patch"
    val normalizedTag: String
        get() = if (prereleaseIdentifiers.isEmpty()) {
            "v$coreString"
        } else {
            "v$coreString-${prereleaseIdentifiers.joinToString(".")}"
        }

    override fun compareTo(other: AppSemanticVersion): Int {
        if (major != other.major) return major.compareTo(other.major)
        if (minor != other.minor) return minor.compareTo(other.minor)
        if (patch != other.patch) return patch.compareTo(other.patch)
        if (revision != other.revision) return revision.compareTo(other.revision)

        if (prereleaseIdentifiers.isEmpty() && other.prereleaseIdentifiers.isEmpty()) return 0
        // Stable version is always greater than prerelease of the same core version.
        if (prereleaseIdentifiers.isEmpty()) return 1
        if (other.prereleaseIdentifiers.isEmpty()) return -1

        val count = minOf(prereleaseIdentifiers.size, other.prereleaseIdentifiers.size)
        for (idx in 0 until count) {
            val a = prereleaseIdentifiers[idx]
            val b = other.prereleaseIdentifiers[idx]
            if (a == b) continue
            val aNum = a.toIntOrNull()
            val bNum = b.toIntOrNull()
            return when {
                aNum != null && bNum != null -> aNum.compareTo(bNum)
                aNum != null -> -1
                bNum != null -> 1
                else -> a.compareTo(b, ignoreCase = true)
            }
        }
        return prereleaseIdentifiers.size.compareTo(other.prereleaseIdentifiers.size)
    }

    companion object {
        /**
         * Parses strings like `"v1.3.5"`, `"1.3.5"`, `"1.3"`, `"v1.3.1-beta.5"`, `"1.3.5+14"`.
         * Requires at least `major.minor` numeric parts so HTTP codes like `"404"` are rejected.
         */
        fun parse(raw: String): AppSemanticVersion? {
            var s = raw.trim()
            if (s.startsWith("v") || s.startsWith("V")) {
                s = s.substring(1)
            }
            val plusIdx = s.indexOf('+')
            if (plusIdx >= 0) {
                s = s.substring(0, plusIdx)
            }
            if (s.isEmpty()) return null

            val dashIdx = s.indexOf('-')
            val corePart: String
            val prereleasePart: String?
            if (dashIdx >= 0) {
                corePart = s.substring(0, dashIdx)
                prereleasePart = s.substring(dashIdx + 1).takeIf { it.isNotEmpty() }
            } else {
                corePart = s
                prereleasePart = null
            }

            val numTokens = corePart.split('.')
            if (numTokens.size < 2 || numTokens.size > 4) return null
            val nums = ArrayList<Int>(numTokens.size)
            for (token in numTokens) {
                if (token.isEmpty() || !token.all { it in '0'..'9' }) return null
                val parsed = token.toIntOrNull() ?: return null
                nums.add(parsed)
            }

            val preIds = ArrayList<String>()
            if (prereleasePart != null) {
                val parts = prereleasePart.split('.')
                if (parts.isEmpty()) return null
                for (p in parts) {
                    if (p.isEmpty() || !p.all { it in 'a'..'z' || it in 'A'..'Z' || it in '0'..'9' || it == '-' }) {
                        return null
                    }
                    preIds.add(p)
                }
            }

            return AppSemanticVersion(
                major = nums[0],
                minor = nums[1],
                patch = if (nums.size >= 3) nums[2] else 0,
                revision = if (nums.size >= 4) nums[3] else 0,
                prereleaseIdentifiers = preIds
            )
        }
    }
}

data class AppReleaseInfo(
    val version: AppSemanticVersion,
    val tagName: String,
    val title: String,
    val releaseUrl: String,
    val sourceName: String
)

data class AppUpdateCheckResult(
    val currentVersion: String,
    val latestRelease: AppReleaseInfo?,
    val isUpdateAvailable: Boolean,
    val errorSummary: String? = null
)

/**
 * Checks the latest published NinebotDash release on GitHub (`zyfzsi/NinebotDash`)
 * using a mainland-China-friendly CDN/proxy fallback chain before direct GitHub endpoints.
 * Never downloads binaries automatically — only resolves metadata and a pinned GitHub Releases URL.
 */
object AppUpdateChecker {
    const val PUBLIC_REPO_SLUG = "zyfzsi/NinebotDash"
    const val OFFICIAL_RELEASES_PREFIX = "https://github.com/zyfzsi/NinebotDash/releases"
    const val DEFAULT_RELEASES_PAGE_URL = "https://github.com/zyfzsi/NinebotDash/releases/latest"

    enum class SourceKind {
        JSDELIVR,
        GITHUB_ATOM,
        SHIELDS_JSON,
        GITHUB_RELEASE_JSON
    }

    data class Endpoint(
        val name: String,
        val url: String,
        val kind: SourceKind
    )

    val defaultEndpoints: List<Endpoint> = listOf(
        Endpoint(
            name = "jsDelivr",
            url = "https://data.jsdelivr.com/v1/packages/gh/$PUBLIC_REPO_SLUG",
            kind = SourceKind.JSDELIVR
        ),
        Endpoint(
            name = "gh-proxy.com",
            url = "https://gh-proxy.com/https://github.com/$PUBLIC_REPO_SLUG/releases.atom",
            kind = SourceKind.GITHUB_ATOM
        ),
        Endpoint(
            name = "gh-proxy.org",
            url = "https://gh-proxy.org/https://github.com/$PUBLIC_REPO_SLUG/releases.atom",
            kind = SourceKind.GITHUB_ATOM
        ),
        Endpoint(
            name = "Shields.io",
            url = "https://img.shields.io/github/v/release/$PUBLIC_REPO_SLUG.json",
            kind = SourceKind.SHIELDS_JSON
        ),
        Endpoint(
            name = "GitHub API",
            url = "https://api.github.com/repos/$PUBLIC_REPO_SLUG/releases/latest",
            kind = SourceKind.GITHUB_RELEASE_JSON
        ),
        Endpoint(
            name = "GitHub Atom",
            url = "https://github.com/$PUBLIC_REPO_SLUG/releases.atom",
            kind = SourceKind.GITHUB_ATOM
        )
    )

    private val jsDelivrVersionRegex = Regex("\"version\"\\s*:\\s*\"([^\"]+)\"")
    private val atomLinkRegex = Regex("href=\"(https://github\\.com/zyfzsi/NinebotDash/releases/tag/[^\"]+)\"")
    private val atomIdTagRegex = Regex("<id>[^<]*/([^/<]+)</id>")
    private val atomTitleRegex = Regex("<title[^>]*>([^<]+)</title>")
    private val jsonStringFieldCache = HashMap<String, Regex>()

    /**
     * Pins any parsed download URL strictly to our official GitHub Releases namespace
     * so third-party mirror proxies can never redirect the user to untrusted domains.
     */
    fun sanitizedReleaseUrl(candidate: String?): String {
        val raw = candidate?.trim().orEmpty()
        if (raw.isEmpty() || !raw.startsWith(OFFICIAL_RELEASES_PREFIX)) {
            return DEFAULT_RELEASES_PAGE_URL
        }
        if (raw.any { it.isWhitespace() || it == '"' || it == '\'' || it == '<' || it == '>' }) {
            return DEFAULT_RELEASES_PAGE_URL
        }
        return runCatching {
            URL(raw)
            raw
        }.getOrDefault(DEFAULT_RELEASES_PAGE_URL)
    }

    fun isNewer(remote: AppSemanticVersion, currentRaw: String): Boolean {
        val current = AppSemanticVersion.parse(currentRaw) ?: return false
        return remote > current
    }

    fun parseResponse(
        bodyText: String,
        kind: SourceKind,
        allowPrerelease: Boolean,
        sourceName: String
    ): AppReleaseInfo? = when (kind) {
        SourceKind.JSDELIVR -> parseJsDelivrVersions(bodyText, allowPrerelease, sourceName)
        SourceKind.GITHUB_ATOM -> parseGitHubReleasesAtom(bodyText, allowPrerelease, sourceName)
        SourceKind.SHIELDS_JSON -> parseShieldsReleaseJson(bodyText, allowPrerelease, sourceName)
        SourceKind.GITHUB_RELEASE_JSON -> parseGitHubLatestReleaseJson(bodyText, allowPrerelease, sourceName)
    }

    fun parseJsDelivrVersions(
        jsonText: String,
        allowPrerelease: Boolean,
        sourceName: String = "jsDelivr"
    ): AppReleaseInfo? {
        if (!jsonText.contains("\"versions\"")) return null
        var bestStable: AppSemanticVersion? = null
        var bestAny: AppSemanticVersion? = null

        for (match in jsDelivrVersionRegex.findAll(jsonText)) {
            val rawVer = unescapeJsonString(match.groupValues[1])
            val semver = AppSemanticVersion.parse(rawVer) ?: continue
            if (bestAny == null || semver > bestAny) {
                bestAny = semver
            }
            if (!semver.isPrerelease && (bestStable == null || semver > bestStable)) {
                bestStable = semver
            }
        }

        val chosen = if (allowPrerelease) bestAny else (bestStable ?: bestAny)
        chosen ?: return null
        val tag = chosen.normalizedTag
        return AppReleaseInfo(
            version = chosen,
            tagName = tag,
            title = "NinebotDash $tag",
            releaseUrl = DEFAULT_RELEASES_PAGE_URL,
            sourceName = sourceName
        )
    }

    fun parseShieldsReleaseJson(
        jsonText: String,
        allowPrerelease: Boolean,
        sourceName: String = "Shields.io"
    ): AppReleaseInfo? {
        val rawTag = extractJsonStringField(jsonText, "value")
            ?: extractJsonStringField(jsonText, "message")
            ?: return null
        val trimmed = rawTag.trim()
        val semver = AppSemanticVersion.parse(trimmed) ?: return null
        if (semver.isPrerelease && !allowPrerelease) return null
        val tag = if (trimmed.startsWith("v") || trimmed.startsWith("V")) trimmed else semver.normalizedTag
        return AppReleaseInfo(
            version = semver,
            tagName = tag,
            title = "NinebotDash $tag",
            releaseUrl = DEFAULT_RELEASES_PAGE_URL,
            sourceName = sourceName
        )
    }

    fun parseGitHubLatestReleaseJson(
        jsonText: String,
        allowPrerelease: Boolean,
        sourceName: String = "GitHub API"
    ): AppReleaseInfo? {
        if (extractJsonBooleanField(jsonText, "draft") == true) return null
        if (extractJsonBooleanField(jsonText, "prerelease") == true && !allowPrerelease) return null
        val rawTag = extractJsonStringField(jsonText, "tag_name")?.trim() ?: return null
        val semver = AppSemanticVersion.parse(rawTag) ?: return null
        if (semver.isPrerelease && !allowPrerelease) return null
        val name = extractJsonStringField(jsonText, "name")?.trim().orEmpty()
        val htmlUrl = extractJsonStringField(jsonText, "html_url")
        return AppReleaseInfo(
            version = semver,
            tagName = rawTag,
            title = name.ifEmpty { "NinebotDash $rawTag" },
            releaseUrl = sanitizedReleaseUrl(htmlUrl),
            sourceName = sourceName
        )
    }

    fun parseGitHubReleasesAtom(
        xmlText: String,
        allowPrerelease: Boolean,
        sourceName: String = "GitHub Atom"
    ): AppReleaseInfo? {
        if (!xmlText.contains("<entry>")) return null
        val blocks = xmlText.split("<entry>").drop(1)

        var bestStable: AppReleaseInfo? = null
        var bestAny: AppReleaseInfo? = null

        for (rawBlock in blocks) {
            val endIdx = rawBlock.indexOf("</entry>")
            val block = if (endIdx >= 0) rawBlock.substring(0, endIdx) else rawBlock

            val linkUrl = atomLinkRegex.find(block)?.groupValues?.getOrNull(1)
            var rawTag: String? = null
            if (linkUrl != null) {
                val marker = "/releases/tag/"
                val idx = linkUrl.indexOf(marker)
                if (idx >= 0) {
                    val encoded = linkUrl.substring(idx + marker.length)
                    rawTag = runCatching { URLDecoder.decode(encoded, "UTF-8") }.getOrDefault(encoded)
                }
            }
            if (rawTag == null) {
                val idTag = atomIdTagRegex.find(block)?.groupValues?.getOrNull(1)
                if (idTag != null) {
                    rawTag = runCatching { URLDecoder.decode(idTag, "UTF-8") }.getOrDefault(idTag)
                }
            }

            val tag = rawTag?.trim() ?: continue
            val semver = AppSemanticVersion.parse(tag) ?: continue
            val rawTitle = atomTitleRegex.find(block)?.groupValues?.getOrNull(1)
            val title = unescapeXml(rawTitle ?: "NinebotDash $tag").trim().ifEmpty { "NinebotDash $tag" }
            val info = AppReleaseInfo(
                version = semver,
                tagName = tag,
                title = title,
                releaseUrl = sanitizedReleaseUrl(linkUrl),
                sourceName = sourceName
            )

            if (bestAny == null || info.version > bestAny.version) {
                bestAny = info
            }
            if (!semver.isPrerelease && (bestStable == null || info.version > bestStable.version)) {
                bestStable = info
            }
        }

        return if (allowPrerelease) bestAny else (bestStable ?: bestAny)
    }

    fun checkLatestRelease(
        currentVersion: String,
        endpoints: List<Endpoint> = defaultEndpoints,
        timeoutPerSourceMs: Int = 5500
    ): AppUpdateCheckResult {
        val currentSemver = AppSemanticVersion.parse(currentVersion)
        val allowPrerelease = currentSemver?.isPrerelease == true
        val failures = ArrayList<String>()

        for (endpoint in endpoints) {
            var conn: HttpURLConnection? = null
            try {
                conn = (URL(endpoint.url).openConnection() as HttpURLConnection).apply {
                    requestMethod = "GET"
                    instanceFollowRedirects = true
                    connectTimeout = timeoutPerSourceMs
                    readTimeout = timeoutPerSourceMs
                    useCaches = false
                    setRequestProperty("User-Agent", "NinebotDash/$currentVersion")
                    setRequestProperty("Cache-Control", "no-cache")
                    setRequestProperty(
                        "Accept",
                        if (endpoint.kind == SourceKind.GITHUB_RELEASE_JSON) {
                            "application/vnd.github+json"
                        } else {
                            "application/json, application/atom+xml, text/xml;q=0.9, */*;q=0.5"
                        }
                    )
                }
                val code = conn.responseCode
                if (code !in 200..299) {
                    failures.add("${endpoint.name}: HTTP $code")
                    continue
                }
                val bodyBytes = readLimitedBytes(conn.inputStream, maxBytes = 512 * 1024)
                if (bodyBytes == null || bodyBytes.isEmpty()) {
                    failures.add("${endpoint.name}: 响应大小异常")
                    continue
                }
                val bodyText = String(bodyBytes, StandardCharsets.UTF_8)
                val release = parseResponse(
                    bodyText = bodyText,
                    kind = endpoint.kind,
                    allowPrerelease = allowPrerelease,
                    sourceName = endpoint.name
                )
                if (release != null) {
                    val hasUpdate = currentSemver != null && release.version > currentSemver
                    return AppUpdateCheckResult(
                        currentVersion = currentVersion,
                        latestRelease = release,
                        isUpdateAvailable = hasUpdate,
                        errorSummary = null
                    )
                } else {
                    failures.add("${endpoint.name}: 解析失败")
                }
            } catch (t: Throwable) {
                val msg = t.message?.take(60) ?: t.javaClass.simpleName
                failures.add("${endpoint.name}: $msg")
            } finally {
                runCatching { conn?.disconnect() }
            }
        }

        val summary = if (failures.isEmpty()) "未配置检测源" else failures.take(3).joinToString("；")
        return AppUpdateCheckResult(
            currentVersion = currentVersion,
            latestRelease = null,
            isUpdateAvailable = false,
            errorSummary = summary
        )
    }

    private fun readLimitedBytes(stream: java.io.InputStream, maxBytes: Int): ByteArray? {
        stream.use { input ->
            val out = ByteArrayOutputStream()
            val buf = ByteArray(4096)
            var total = 0
            while (true) {
                val n = input.read(buf)
                if (n <= 0) break
                total += n
                if (total > maxBytes) return null
                out.write(buf, 0, n)
            }
            return out.toByteArray()
        }
    }

    private fun extractJsonStringField(json: String, field: String): String? {
        val regex = synchronized(jsonStringFieldCache) {
            jsonStringFieldCache.getOrPut(field) {
                Regex("\"${Regex.escape(field)}\"\\s*:\\s*\"((?:\\\\.|[^\"\\\\])*)\"")
            }
        }
        val raw = regex.find(json)?.groupValues?.getOrNull(1) ?: return null
        return unescapeJsonString(raw)
    }

    private fun extractJsonBooleanField(json: String, field: String): Boolean? {
        val regex = Regex("\"${Regex.escape(field)}\"\\s*:\\s*(true|false)")
        return when (regex.find(json)?.groupValues?.getOrNull(1)) {
            "true" -> true
            "false" -> false
            else -> null
        }
    }

    private fun unescapeJsonString(raw: String): String {
        if (!raw.contains('\\')) return raw
        val sb = StringBuilder(raw.length)
        var i = 0
        while (i < raw.length) {
            val ch = raw[i]
            if (ch == '\\' && i + 1 < raw.length) {
                when (val next = raw[i + 1]) {
                    '"' -> sb.append('"')
                    '\\' -> sb.append('\\')
                    '/' -> sb.append('/')
                    'n' -> sb.append('\n')
                    'r' -> sb.append('\r')
                    't' -> sb.append('\t')
                    'u' -> {
                        if (i + 5 < raw.length) {
                            val hex = raw.substring(i + 2, i + 6).toIntOrNull(16)
                            if (hex != null) {
                                sb.append(hex.toChar())
                                i += 6
                                continue
                            }
                        }
                        sb.append("\\u")
                    }
                    else -> sb.append(next)
                }
                i += 2
            } else {
                sb.append(ch)
                i += 1
            }
        }
        return sb.toString()
    }

    private fun unescapeXml(text: String): String =
        text
            .replace("&amp;", "&")
            .replace("&lt;", "<")
            .replace("&gt;", ">")
            .replace("&quot;", "\"")
            .replace("&#39;", "'")
}
