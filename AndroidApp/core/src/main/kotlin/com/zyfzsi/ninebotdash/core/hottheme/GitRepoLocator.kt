// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.hottheme

import java.net.URI
import java.net.URLDecoder
import java.net.URLEncoder
import java.nio.charset.StandardCharsets

enum class GitHostPlatform(val rawValue: String, val displayName: String) {
    GITHUB("github", "GitHub"),
    GITEE("gitee", "Gitee"),
    GITCODE("gitcode", "GitCode"),
    ATOMGIT("atomgit", "AtomGit"),
    DIRECT_ARCHIVE("direct_archive", "ZIP 链接"),
    DIRECT_MANIFEST("direct_manifest", "清单链接");

    val isDomesticDirect: Boolean
        get() = this == GITEE || this == GITCODE || this == ATOMGIT
}

class GitRepoLocatorException(message: String) : IllegalArgumentException(message)

data class ParsedGitSource(
    val platform: GitHostPlatform,
    val owner: String,
    val repo: String,
    val ref: String? = null,
    val subpath: String = "",
    val originalUrl: String,
    val canonicalRepoUrl: String
) {
    val ownerSlug: String
        get() = HotThemeNaming.sanitizeOwnerSlug(owner.ifEmpty { null })

    val candidateRefs: List<String>
        get() = if (!ref.isNullOrEmpty()) listOf(ref) else listOf("main", "master")

    fun withSubpath(newSubpath: String): ParsedGitSource {
        val norm = GitRepoLocator.normalizeSubpath(newSubpath)
        return copy(subpath = norm)
    }
}

object GitRepoLocator {
    fun parse(rawInput: String): ParsedGitSource {
        val trimmed = rawInput.trim()
        if (trimmed.isEmpty()) {
            throw GitRepoLocatorException("请输入 Git 仓库地址、owner/repo 或主题压缩包 HTTPS 链接")
        }

        // 1. Shorthand: `github:owner/repo[@ref][#subpath]` or `owner/repo[@ref][#subpath]`
        if (!trimmed.contains("://")) {
            val lower = trimmed.lowercase()
            return when {
                lower.startsWith("github:") ->
                    parseShorthand(trimmed.substring("github:".length), "github.com", trimmed)
                lower.startsWith("gitee:") ->
                    parseShorthand(trimmed.substring("gitee:".length), "gitee.com", trimmed)
                lower.startsWith("gitcode:") ->
                    parseShorthand(trimmed.substring("gitcode:".length), "gitcode.com", trimmed)
                lower.startsWith("atomgit:") ->
                    parseShorthand(trimmed.substring("atomgit:".length), "atomgit.com", trimmed)
                lower.startsWith("github.com/")
                    || lower.startsWith("gitee.com/")
                    || lower.startsWith("gitcode.com/")
                    || lower.startsWith("atomgit.com/") ->
                    parse("https://$trimmed")
                else ->
                    parseShorthand(trimmed, "github.com", trimmed)
            }
        }

        val uri = try {
            URI(trimmed)
        } catch (_: Exception) {
            throw GitRepoLocatorException("无法解析仓库地址：$trimmed")
        }

        val scheme = uri.scheme?.lowercase().orEmpty()
        val host = uri.host?.lowercase().orEmpty()
        if (scheme.isEmpty() || host.isEmpty()) {
            throw GitRepoLocatorException("无法解析仓库地址：$trimmed")
        }

        val isLocalTestHost = host == "127.0.0.1" || host == "localhost"
        if (scheme != "https" && !(scheme == "http" && isLocalTestHost)) {
            throw GitRepoLocatorException("仅支持 HTTPS 安全链接（收到协议：$scheme）")
        }

        val path = uri.path.orEmpty()
        val lowerPath = path.lowercase()

        // 2. Direct archive URL (.zip / .ndtheme)
        if (lowerPath.endsWith(".zip") || lowerPath.endsWith(".ndtheme")) {
            val sub = extractQueryOrFragmentSubpath(uri)
            return ParsedGitSource(
                platform = GitHostPlatform.DIRECT_ARCHIVE,
                owner = "",
                repo = "",
                ref = null,
                subpath = sub,
                originalUrl = trimmed,
                canonicalRepoUrl = trimmed
            )
        }

        // 3. raw.githubusercontent.com/<owner>/<repo>/<ref>/<path>/theme.json
        if (host == "raw.githubusercontent.com") {
            val segs = path.split('/').filter { it.isNotEmpty() }
            if (segs.size < 3) throw GitRepoLocatorException("无法解析 GitHub Raw 地址：$trimmed")
            val owner = segs[0]
            val repo = stripGitSuffix(segs[1])
            val ref = segs[2]
            val tail = dropTrailingManifestOrSwift(segs.drop(3))
            val subpath = normalizeSubpath(tail.joinToString("/"))
            return ParsedGitSource(
                platform = GitHostPlatform.GITHUB,
                owner = owner,
                repo = repo,
                ref = ref,
                subpath = subpath,
                originalUrl = trimmed,
                canonicalRepoUrl = "https://github.com/$owner/$repo"
            )
        }

        // 4. jsDelivr URL: https://cdn.jsdelivr.net/gh/<owner>/<repo>[@<ref>]/<path>
        if (host.endsWith(".jsdelivr.net")) {
            val segs = path.split('/').filter { it.isNotEmpty() }
            if (segs.size >= 3 && segs[0] == "gh") {
                val owner = segs[1]
                val repoAndRef = segs[2]
                val atIdx = repoAndRef.indexOf('@')
                val rawRepo = if (atIdx >= 0) repoAndRef.substring(0, atIdx) else repoAndRef
                val ref = if (atIdx >= 0) repoAndRef.substring(atIdx + 1).ifEmpty { null } else null
                val repo = stripGitSuffix(rawRepo)
                val tail = dropTrailingManifestOrSwift(segs.drop(3))
                val subpath = normalizeSubpath(tail.joinToString("/"))
                return ParsedGitSource(
                    platform = GitHostPlatform.GITHUB,
                    owner = owner,
                    repo = repo,
                    ref = ref,
                    subpath = subpath,
                    originalUrl = trimmed,
                    canonicalRepoUrl = "https://github.com/$owner/$repo"
                )
            }
        }

        // 5. Direct theme.json URL on arbitrary HTTPS host
        if (lowerPath.endsWith("/theme.json") || lowerPath == "theme.json") {
            return ParsedGitSource(
                platform = GitHostPlatform.DIRECT_MANIFEST,
                owner = "",
                repo = "",
                ref = null,
                subpath = "",
                originalUrl = trimmed,
                canonicalRepoUrl = trimmed
            )
        }

        // 6. Standard Git hosting platforms
        val (platform, canonicalHost) = when (host) {
            "github.com", "www.github.com" -> GitHostPlatform.GITHUB to "github.com"
            "gitee.com", "www.gitee.com" -> GitHostPlatform.GITEE to "gitee.com"
            "gitcode.com", "www.gitcode.com", "gitcode.net" -> GitHostPlatform.GITCODE to "gitcode.com"
            "atomgit.com", "www.atomgit.com" -> GitHostPlatform.ATOMGIT to "atomgit.com"
            else -> throw GitRepoLocatorException("暂不支持的 Git 托管站点：$host（支持 GitHub / Gitee / GitCode / AtomGit 或直链 .zip/.ndtheme）")
        }

        val segs = path.split('/').filter { it.isNotEmpty() }
        if (segs.size < 2) {
            throw GitRepoLocatorException("无法解析仓库地址，请确认格式如 https://github.com/owner/repo：$trimmed")
        }
        val owner = segs[0]
        val repo = stripGitSuffix(segs[1])
        if (!isSafeRepoSegment(owner) || !isSafeRepoSegment(repo)) {
            throw GitRepoLocatorException("无法解析仓库地址：$trimmed")
        }

        var ref: String? = null
        var subpathSegs: List<String> = emptyList()
        val extra = segs.drop(2)
        if (extra.size >= 2 && (extra[0] == "tree" || extra[0] == "blob")) {
            ref = extra[1]
            val tail = extra.drop(2)
            subpathSegs = if (extra[0] == "blob") dropTrailingManifestOrSwift(tail) else tail
        } else if (extra.size >= 3 && extra[0] == "-" && (extra[1] == "tree" || extra[1] == "blob")) {
            ref = extra[2]
            val tail = extra.drop(3)
            subpathSegs = if (extra[1] == "blob") dropTrailingManifestOrSwift(tail) else tail
        } else if (extra.size >= 3 && extra[0] == "releases" && extra[1] == "tag") {
            ref = extra[2]
        }

        var subpath = normalizeSubpath(subpathSegs.joinToString("/"))
        val extraSub = extractQueryOrFragmentSubpath(uri)
        if (extraSub.isNotEmpty()) {
            subpath = extraSub
        }

        return ParsedGitSource(
            platform = platform,
            owner = owner,
            repo = repo,
            ref = ref,
            subpath = subpath,
            originalUrl = trimmed,
            canonicalRepoUrl = "https://$canonicalHost/$owner/$repo"
        )
    }

    fun normalizeSubpath(raw: String): String {
        val cleaned = raw.trim().replace('\\', '/').trim('/')
        if (cleaned.isEmpty() || cleaned == ".") return ""
        val out = ArrayList<String>()
        for (part in cleaned.split('/')) {
            if (part.isEmpty() || part == ".") continue
            if (part == ".." || part.contains(':')) {
                throw GitRepoLocatorException("非法子目录路径（禁止路径穿越）：$raw")
            }
            out.add(part)
        }
        return out.joinToString("/")
    }

    fun joinRepoPath(subpath: String, relativeFile: String): String {
        val sub = subpath.trim('/')
        val file = relativeFile.trim('/')
        if (sub.isEmpty()) return file
        if (file.isEmpty()) return sub
        return "$sub/$file"
    }

    fun rawFileUrl(
        platform: GitHostPlatform,
        owner: String,
        repo: String,
        ref: String,
        filePath: String
    ): String? {
        val encRef = encodePath(ref)
        val encPath = encodePath(filePath)
        return when (platform) {
            GitHostPlatform.GITHUB -> "https://raw.githubusercontent.com/$owner/$repo/$encRef/$encPath"
            GitHostPlatform.GITEE -> "https://gitee.com/$owner/$repo/raw/$encRef/$encPath"
            GitHostPlatform.GITCODE -> "https://raw.gitcode.com/$owner/$repo/raw/$encRef/$encPath"
            GitHostPlatform.ATOMGIT -> "https://atomgit.com/$owner/$repo/raw/$encRef/$encPath"
            GitHostPlatform.DIRECT_ARCHIVE, GitHostPlatform.DIRECT_MANIFEST -> null
        }
    }

    fun jsDelivrFileUrl(
        domain: String,
        owner: String,
        repo: String,
        ref: String,
        filePath: String
    ): String {
        val encRef = encodePath(ref)
        val encPath = encodePath(filePath)
        return "https://$domain/gh/$owner/$repo@$encRef/$encPath"
    }

    fun jsDelivrFlatTreeUrl(owner: String, repo: String, ref: String): String {
        val encRef = encodePath(ref)
        return "https://data.jsdelivr.com/v1/package/gh/$owner/$repo@$encRef/flat"
    }

    fun archiveZipUrl(
        platform: GitHostPlatform,
        owner: String,
        repo: String,
        ref: String
    ): String? {
        val encRef = encodePath(ref)
        return when (platform) {
            GitHostPlatform.GITHUB -> "https://github.com/$owner/$repo/archive/$encRef.zip"
            GitHostPlatform.GITEE -> "https://gitee.com/$owner/$repo/repository/archive/$encRef.zip"
            GitHostPlatform.GITCODE -> "https://gitcode.com/$owner/$repo/repository/archive/$encRef.zip"
            GitHostPlatform.ATOMGIT -> "https://atomgit.com/$owner/$repo/-/archive/$encRef/$repo-$encRef.zip"
            GitHostPlatform.DIRECT_ARCHIVE, GitHostPlatform.DIRECT_MANIFEST -> null
        }
    }

    private fun parseShorthand(text: String, host: String, original: String): ParsedGitSource {
        var rest = text
        var fragmentSub = ""
        val hashIdx = rest.indexOf('#')
        if (hashIdx >= 0) {
            val frag = rest.substring(hashIdx + 1)
            rest = rest.substring(0, hashIdx)
            fragmentSub = if (frag.lowercase().startsWith("subpath=")) {
                frag.substring("subpath=".length)
            } else {
                frag
            }
        }
        var ref: String? = null
        val atIdx = rest.indexOf('@')
        if (atIdx >= 0) {
            ref = rest.substring(atIdx + 1).ifEmpty { null }
            rest = rest.substring(0, atIdx)
        }
        val segs = rest.split('/').filter { it.isNotEmpty() }
        if (segs.size < 2) throw GitRepoLocatorException("无法解析仓库简写：$original")
        val owner = segs[0]
        val repo = stripGitSuffix(segs[1])
        if (!isSafeRepoSegment(owner) || !isSafeRepoSegment(repo)) {
            throw GitRepoLocatorException("无法解析仓库简写：$original")
        }
        val extraSub = if (segs.size > 2) segs.drop(2).joinToString("/") else ""
        val subpath = normalizeSubpath(fragmentSub.ifEmpty { extraSub })
        val platform = when (host) {
            "gitee.com" -> GitHostPlatform.GITEE
            "gitcode.com" -> GitHostPlatform.GITCODE
            "atomgit.com" -> GitHostPlatform.ATOMGIT
            else -> GitHostPlatform.GITHUB
        }
        return ParsedGitSource(
            platform = platform,
            owner = owner,
            repo = repo,
            ref = ref,
            subpath = subpath,
            originalUrl = original,
            canonicalRepoUrl = "https://$host/$owner/$repo"
        )
    }

    private fun extractQueryOrFragmentSubpath(uri: URI): String {
        val rawQuery = uri.rawQuery.orEmpty()
        if (rawQuery.isNotEmpty()) {
            for (pair in rawQuery.split('&')) {
                val eq = pair.indexOf('=')
                if (eq > 0) {
                    val k = pair.substring(0, eq).lowercase()
                    if (k == "subpath") {
                        val v = URLDecoder.decode(pair.substring(eq + 1), StandardCharsets.UTF_8.name())
                        if (v.isNotEmpty()) return normalizeSubpath(v)
                    }
                }
            }
        }
        val frag = uri.fragment.orEmpty()
        if (frag.lowercase().startsWith("subpath=")) {
            val v = frag.substring("subpath=".length)
            if (v.isNotEmpty()) return normalizeSubpath(v)
        }
        return ""
    }

    private fun dropTrailingManifestOrSwift(segs: List<String>): List<String> {
        val last = segs.lastOrNull()?.lowercase() ?: return segs
        return if (last == "theme.json" || last.endsWith(".swift") || last == "ninebot-themes.json") {
            segs.dropLast(1)
        } else {
            segs
        }
    }

    private fun stripGitSuffix(repo: String): String =
        if (repo.lowercase().endsWith(".git")) repo.dropLast(4) else repo

    private fun isSafeRepoSegment(value: String): Boolean {
        if (value.isEmpty() || value == "." || value == "..") return false
        return value.all { ch ->
            ch in '0'..'9' || ch in 'A'..'Z' || ch in 'a'..'z' || ch == '-' || ch == '_' || ch == '.'
        }
    }

    private fun encodePath(path: String): String {
        val trimmed = path.trim('/')
        if (trimmed.isEmpty()) return ""
        return trimmed.split('/').joinToString("/") { seg ->
            URLEncoder.encode(seg, StandardCharsets.UTF_8.name()).replace("+", "%20")
        }
    }
}
