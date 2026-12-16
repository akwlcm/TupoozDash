// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.hottheme

import java.io.ByteArrayOutputStream
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.nio.charset.StandardCharsets
import java.security.MessageDigest

enum class GitAccelerationMode(val rawValue: String, val displayName: String, val subtitle: String) {
    SMART_AUTO("smart_auto", "智能加速（国内推荐）", "优先国内镜像与 jsDelivr / gh-proxy 节点池，自动熔断测速"),
    CUSTOM_PROXY("custom_proxy", "自定义代理优先", "优先走你填写的代理前缀，失败后自动回落内置节点"),
    DIRECT_ONLY("direct_only", "直连 GitHub", "仅直连 GitHub 官方域名（适合海外或已开代理环境）");

    companion object {
        fun fromRaw(raw: String?): GitAccelerationMode =
            entries.firstOrNull { it.rawValue == raw } ?: SMART_AUTO
    }
}

data class GitAccelerationConfig(
    val mode: GitAccelerationMode = GitAccelerationMode.SMART_AUTO,
    val customProxyUrl: String = "",
    val registryRepo: String = DEFAULT_REGISTRY_REPO,
    val registryBranch: String = DEFAULT_REGISTRY_BRANCH
) {
    val normalizedCustomProxy: String?
        get() {
            val trimmed = customProxyUrl.trim()
            if (trimmed.isEmpty()) return null
            val lower = trimmed.lowercase()
            return if (lower.startsWith("https://") || lower.startsWith("http://127.0.0.1") || lower.startsWith("http://localhost")) {
                trimmed
            } else {
                null
            }
        }

    fun toJsonMap(): Map<String, Any?> = linkedMapOf(
        "mode" to mode.rawValue,
        "customProxyURL" to customProxyUrl,
        "registryRepo" to registryRepo,
        "registryBranch" to registryBranch
    )

    companion object {
        const val DEFAULT_REGISTRY_REPO = "zyfzsi/NinebotDash-Themes"
        const val DEFAULT_REGISTRY_BRANCH = "registry-dist"
        const val FALLBACK_REGISTRY_BRANCH = "main"

        fun fromJsonMap(map: Map<String, Any?>?): GitAccelerationConfig {
            if (map == null) return GitAccelerationConfig()
            return GitAccelerationConfig(
                mode = GitAccelerationMode.fromRaw(map["mode"] as? String),
                customProxyUrl = (map["customProxyURL"] as? String)
                    ?: (map["customProxyUrl"] as? String)
                    ?: "",
                registryRepo = (map["registryRepo"] as? String)?.takeIf { it.isNotBlank() } ?: DEFAULT_REGISTRY_REPO,
                registryBranch = (map["registryBranch"] as? String)?.takeIf { it.isNotBlank() } ?: DEFAULT_REGISTRY_BRANCH
            )
        }
    }
}

enum class GitExpectedPayload {
    JSON, SWIFT_SOURCE, IMAGE, ZIP, ANY;

    fun validate(data: ByteArray): Boolean {
        if (data.isEmpty()) return false
        if (this == ANY) return true

        val headLen = minOf(data.size, 256)
        val headString = String(data, 0, headLen, StandardCharsets.UTF_8).trim().lowercase()
        val looksLikeHtml = headString.startsWith("<!doctype html")
            || headString.startsWith("<html")
            || headString.startsWith("<head")
            || headString.startsWith("<body")

        return when (this) {
            ANY -> true
            JSON -> !looksLikeHtml && (headString.startsWith("{") || headString.startsWith("["))
            SWIFT_SOURCE -> !looksLikeHtml
            IMAGE -> !looksLikeHtml && ImageHeaderInspector.inspect(data) != null
            ZIP -> data.size >= 4
                && data[0] == 0x50.toByte()
                && data[1] == 0x4B.toByte()
                && ((data[2] == 0x03.toByte() && data[3] == 0x04.toByte())
                || (data[2] == 0x05.toByte() && data[3] == 0x06.toByte()))
        }
    }
}

data class GitAccelerationCandidate(
    val nodeId: String,
    val displayName: String,
    val priorityTier: Int,
    val url: String
)

data class GitFetchResult(
    val data: ByteArray,
    val usedUrl: String,
    val nodeId: String,
    val displayName: String,
    val latencyMs: Double
) {
    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is GitFetchResult) return false
        return data.contentEquals(other.data) && usedUrl == other.usedUrl && nodeId == other.nodeId
    }

    override fun hashCode(): Int = usedUrl.hashCode() * 31 + data.contentHashCode()
}

data class AccelerationNodeProbeResult(
    val nodeId: String,
    val displayName: String,
    val reachable: Boolean,
    val latencyMs: Double?,
    val detail: String
)

class GitAcceleratorException(message: String) : IOException(message)

/** Thread-safe EWMA latency and 10-minute cooldown tracker for Git acceleration nodes. */
class MirrorHealthTracker(
    private val cooldownSeconds: Double = 600.0,
    private val nowProvider: () -> Double = { System.currentTimeMillis() / 1000.0 }
) {
    data class NodeStats(
        var ewmaLatencyMs: Double,
        var consecutiveFailures: Int,
        var cooldownUntilEpochSec: Double
    )

    private val lock = Any()
    private val stats = HashMap<String, NodeStats>()

    fun recordSuccess(nodeId: String, latencyMs: Double) {
        synchronized(lock) {
            val clamped = maxOf(1.0, latencyMs)
            val existing = stats[nodeId]
            if (existing != null) {
                existing.ewmaLatencyMs = existing.ewmaLatencyMs * 0.7 + clamped * 0.3
                existing.consecutiveFailures = 0
                existing.cooldownUntilEpochSec = 0.0
            } else {
                stats[nodeId] = NodeStats(clamped, 0, 0.0)
            }
        }
    }

    fun recordFailure(nodeId: String) {
        val now = nowProvider()
        synchronized(lock) {
            val existing = stats.getOrPut(nodeId) { NodeStats(5000.0, 0, 0.0) }
            existing.consecutiveFailures += 1
            existing.cooldownUntilEpochSec = now + cooldownSeconds
        }
    }

    fun isInCooldown(nodeId: String): Boolean {
        val now = nowProvider()
        return synchronized(lock) {
            val s = stats[nodeId] ?: return@synchronized false
            s.cooldownUntilEpochSec > now
        }
    }

    fun statsFor(nodeId: String): NodeStats? = synchronized(lock) { stats[nodeId]?.copy() }

    fun reset() {
        synchronized(lock) { stats.clear() }
    }

    fun order(candidates: List<GitAccelerationCandidate>): List<GitAccelerationCandidate> {
        val now = nowProvider()
        val snap = synchronized(lock) { stats.mapValues { it.value.copy() } }
        return candidates.withIndex().sortedWith { a, b ->
            val lStat = snap[a.value.nodeId]
            val rStat = snap[b.value.nodeId]
            val lCool = (lStat?.cooldownUntilEpochSec ?: 0.0) > now
            val rCool = (rStat?.cooldownUntilEpochSec ?: 0.0) > now
            if (lCool != rCool) return@sortedWith if (!lCool) -1 else 1
            if (a.value.priorityTier != b.value.priorityTier) {
                return@sortedWith a.value.priorityTier.compareTo(b.value.priorityTier)
            }
            val lLat = lStat?.ewmaLatencyMs
            val rLat = rStat?.ewmaLatencyMs
            if (lLat != null && rLat != null && kotlin.math.abs(lLat - rLat) > 1.0) {
                return@sortedWith lLat.compareTo(rLat)
            }
            a.index.compareTo(b.index)
        }.map { it.value }
    }
}

fun interface GitHttpTransport {
    fun fetch(url: String, timeoutMs: Int, maxBytes: Int): Pair<Int, ByteArray>
}

class GitAccelerator(
    initialConfig: GitAccelerationConfig = GitAccelerationConfig(),
    val healthTracker: MirrorHealthTracker = MirrorHealthTracker(),
    private val transport: GitHttpTransport = defaultTransport
) {
    private val configLock = Any()
    private var _config: GitAccelerationConfig = initialConfig

    var config: GitAccelerationConfig
        get() = synchronized(configLock) { _config }
        set(value) = synchronized(configLock) { _config = value }

    fun buildRawFileCandidates(
        source: ParsedGitSource,
        ref: String,
        filePath: String,
        mirrors: List<ParsedGitSource> = emptyList(),
        preferFreshBranchRead: Boolean = false
    ): List<GitAccelerationCandidate> {
        val cfg = config
        val list = ArrayList<GitAccelerationCandidate>()
        val seen = HashSet<String>()

        fun append(nodeId: String, displayName: String, tier: Int, url: String?) {
            if (url != null && seen.add(url)) {
                list.add(GitAccelerationCandidate(nodeId, displayName, tier, url))
            }
        }

        if (source.platform.isDomesticDirect) {
            append(
                "domestic_${source.platform.rawValue}",
                "${source.platform.displayName} 直连",
                0,
                GitRepoLocator.rawFileUrl(source.platform, source.owner, source.repo, ref, filePath)
            )
            return list
        }

        if (cfg.mode != GitAccelerationMode.DIRECT_ONLY) {
            for (mirror in mirrors) {
                if (!mirror.platform.isDomesticDirect) continue
                append(
                    "mirror_${mirror.platform.rawValue}_${mirror.owner}",
                    "${mirror.platform.displayName} 镜像",
                    0,
                    GitRepoLocator.rawFileUrl(mirror.platform, mirror.owner, mirror.repo, mirror.ref ?: ref, filePath)
                )
            }
        }

        if (source.platform != GitHostPlatform.GITHUB) return list
        val githubRaw = GitRepoLocator.rawFileUrl(GitHostPlatform.GITHUB, source.owner, source.repo, ref, filePath)

        if (cfg.mode == GitAccelerationMode.DIRECT_ONLY) {
            append("github_direct", "GitHub 直连", 0, githubRaw)
            return list
        }

        val useFreshBranchOrder = preferFreshBranchRead && !isImmutableCommitSha(ref)

        val customProxy = cfg.normalizedCustomProxy
        if (customProxy != null && githubRaw != null) {
            val tier = if (cfg.mode == GitAccelerationMode.CUSTOM_PROXY || useFreshBranchOrder) 1 else 2
            append("custom_proxy", "自定义代理", tier, applyProxy(customProxy, githubRaw))
        }

        if (useFreshBranchOrder) {
            if (githubRaw != null) {
                for (node in GH_PROXY_NODES) {
                    append(node.id, node.name, 2, applyProxy(node.value, githubRaw))
                }
            }
            append("github_direct", "GitHub 直连", 3, githubRaw)
            for (node in JSDELIVR_DOMAINS) {
                append(
                    node.id,
                    node.name,
                    4,
                    GitRepoLocator.jsDelivrFileUrl(node.value, source.owner, source.repo, ref, filePath)
                )
            }
        } else {
            val cdnTier = if (cfg.mode == GitAccelerationMode.CUSTOM_PROXY) 2 else 1
            for (node in JSDELIVR_DOMAINS) {
                append(
                    node.id,
                    node.name,
                    cdnTier,
                    GitRepoLocator.jsDelivrFileUrl(node.value, source.owner, source.repo, ref, filePath)
                )
            }

            if (githubRaw != null) {
                for (node in GH_PROXY_NODES) {
                    append(node.id, node.name, 3, applyProxy(node.value, githubRaw))
                }
            }

            append("github_direct", "GitHub 直连", 4, githubRaw)
        }
        return list
    }

    fun buildArchiveCandidates(
        source: ParsedGitSource,
        ref: String,
        mirrors: List<ParsedGitSource> = emptyList()
    ): List<GitAccelerationCandidate> {
        val cfg = config
        val list = ArrayList<GitAccelerationCandidate>()
        val seen = HashSet<String>()

        fun append(nodeId: String, displayName: String, tier: Int, url: String?) {
            if (url != null && seen.add(url)) {
                list.add(GitAccelerationCandidate(nodeId, displayName, tier, url))
            }
        }

        if (source.platform == GitHostPlatform.DIRECT_ARCHIVE) {
            append("direct_archive", "ZIP 直链", 0, source.originalUrl)
            return list
        }

        if (source.platform.isDomesticDirect) {
            append(
                "domestic_archive_${source.platform.rawValue}",
                "${source.platform.displayName} 归档直连",
                0,
                GitRepoLocator.archiveZipUrl(source.platform, source.owner, source.repo, ref)
            )
            return list
        }

        if (cfg.mode != GitAccelerationMode.DIRECT_ONLY) {
            for (mirror in mirrors) {
                if (!mirror.platform.isDomesticDirect) continue
                append(
                    "mirror_archive_${mirror.platform.rawValue}",
                    "${mirror.platform.displayName} 镜像归档",
                    0,
                    GitRepoLocator.archiveZipUrl(mirror.platform, mirror.owner, mirror.repo, mirror.ref ?: ref)
                )
            }
        }

        if (source.platform != GitHostPlatform.GITHUB) return list
        val githubArchive = GitRepoLocator.archiveZipUrl(GitHostPlatform.GITHUB, source.owner, source.repo, ref)

        if (cfg.mode == GitAccelerationMode.DIRECT_ONLY) {
            append("github_direct", "GitHub 直连", 0, githubArchive)
            return list
        }

        val customProxy = cfg.normalizedCustomProxy
        if (customProxy != null && githubArchive != null) {
            append("custom_proxy", "自定义代理", 1, applyProxy(customProxy, githubArchive))
        }

        if (githubArchive != null) {
            for (node in GH_PROXY_NODES) {
                append(node.id, node.name, 2, applyProxy(node.value, githubArchive))
            }
        }

        append("github_direct", "GitHub 直连", 3, githubArchive)
        return list
    }

    fun fetchWithFailover(
        candidates: List<GitAccelerationCandidate>,
        expected: GitExpectedPayload,
        expectedSha256: String? = null,
        timeoutMs: Int = PAYLOAD_TIMEOUT_MS,
        maxBytes: Int = HotThemeQuota.MAX_ZIP_BYTES
    ): GitFetchResult {
        val ordered = healthTracker.order(candidates)
        if (ordered.isEmpty()) throw GitAcceleratorException("未生成有效的下载地址")

        val normalizedExpected = expectedSha256?.trim()?.lowercase()?.takeIf { it.isNotEmpty() }
        val errors = ArrayList<String>()

        for (candidate in ordered) {
            val startNs = System.nanoTime()
            try {
                val (status, data) = transport.fetch(candidate.url, timeoutMs, maxBytes)
                val elapsedMs = (System.nanoTime() - startNs) / 1_000_000.0

                if (status !in 200..299) {
                    healthTracker.recordFailure(candidate.nodeId)
                    errors.add("${candidate.displayName}(HTTP $status)")
                    continue
                }
                if (data.size > maxBytes) {
                    healthTracker.recordFailure(candidate.nodeId)
                    errors.add("${candidate.displayName}(超出大小上限)")
                    continue
                }
                if (!expected.validate(data)) {
                    healthTracker.recordFailure(candidate.nodeId)
                    errors.add("${candidate.displayName}(内容校验失败/疑似劫持页)")
                    continue
                }
                if (normalizedExpected != null) {
                    val actual = sha256Hex(data)
                    if (actual != normalizedExpected) {
                        healthTracker.recordFailure(candidate.nodeId)
                        errors.add("${candidate.displayName}(SHA-256不匹配)")
                        continue
                    }
                }

                healthTracker.recordSuccess(candidate.nodeId, elapsedMs)
                return GitFetchResult(data, candidate.url, candidate.nodeId, candidate.displayName, elapsedMs)
            } catch (e: Exception) {
                healthTracker.recordFailure(candidate.nodeId)
                errors.add("${candidate.displayName}(${e.message ?: e.javaClass.simpleName})")
            }
        }

        throw GitAcceleratorException("所有加速节点均拉取失败：${errors.take(4).joinToString("; ")}")
    }

    @Suppress("UNCHECKED_CAST")
    fun fetchJsDelivrFlatTree(owner: String, repo: String, ref: String): List<String>? {
        if (config.mode == GitAccelerationMode.DIRECT_ONLY) return null
        val url = GitRepoLocator.jsDelivrFlatTreeUrl(owner, repo, ref)
        return try {
            val (status, data) = transport.fetch(url, METADATA_TIMEOUT_MS, 2 * 1024 * 1024)
            if (status !in 200..299 || !GitExpectedPayload.JSON.validate(data)) return null
            val root = MiniJson.parseObject(String(data, StandardCharsets.UTF_8))
            val files = root["files"] as? List<*> ?: return null
            val paths = ArrayList<String>()
            for (item in files) {
                val map = item as? Map<String, Any?> ?: continue
                val name = (map["name"] as? String)?.trim('/') ?: continue
                if (name.isNotEmpty()) paths.add(name)
            }
            paths.ifEmpty { null }
        } catch (_: Exception) {
            null
        }
    }

    fun probeAccelerationNodes(): List<AccelerationNodeProbeResult> {
        val cfg = config
        val source = try {
            GitRepoLocator.parse(cfg.registryRepo)
        } catch (_: Exception) {
            ParsedGitSource(
                platform = GitHostPlatform.GITHUB,
                owner = "zyfzsi",
                repo = "NinebotDash-Themes",
                ref = cfg.registryBranch,
                subpath = "",
                originalUrl = cfg.registryRepo,
                canonicalRepoUrl = "https://github.com/zyfzsi/NinebotDash-Themes"
            )
        }
        val probeRef = source.ref ?: cfg.registryBranch
        val probePath = "dist/index.v1.json"
        val rawTarget = GitRepoLocator.rawFileUrl(GitHostPlatform.GITHUB, source.owner, source.repo, probeRef, probePath)

        val targets = ArrayList<Triple<String, String, String>>()
        val custom = cfg.normalizedCustomProxy
        if (custom != null && rawTarget != null) {
            targets.add(Triple("custom_proxy", "自定义代理", applyProxy(custom, rawTarget)))
        }
        for (node in JSDELIVR_DOMAINS) {
            targets.add(Triple(node.id, node.name, GitRepoLocator.jsDelivrFileUrl(node.value, source.owner, source.repo, probeRef, probePath)))
        }
        if (rawTarget != null) {
            for (node in GH_PROXY_NODES) {
                targets.add(Triple(node.id, node.name, applyProxy(node.value, rawTarget)))
            }
            targets.add(Triple("github_direct", "GitHub 直连", rawTarget))
        }

        val results = ArrayList<AccelerationNodeProbeResult>()
        for ((id, name, url) in targets) {
            val startNs = System.nanoTime()
            try {
                val (status, _) = transport.fetch(url, METADATA_TIMEOUT_MS, 512 * 1024)
                val ms = (System.nanoTime() - startNs) / 1_000_000.0
                if (status in 200..299) {
                    healthTracker.recordSuccess(id, ms)
                    results.add(AccelerationNodeProbeResult(id, name, true, ms, "${ms.toInt()} ms"))
                } else if (status == 404) {
                    healthTracker.recordSuccess(id, ms)
                    results.add(AccelerationNodeProbeResult(id, name, true, ms, "${ms.toInt()} ms（节点可达）"))
                } else {
                    healthTracker.recordFailure(id)
                    results.add(AccelerationNodeProbeResult(id, name, false, null, "HTTP $status"))
                }
            } catch (_: Exception) {
                healthTracker.recordFailure(id)
                results.add(AccelerationNodeProbeResult(id, name, false, null, "超时/不可达"))
            }
        }
        return results
    }

    data class BuiltinNode(val id: String, val name: String, val value: String)

    companion object {
        const val METADATA_TIMEOUT_MS = 3500
        const val PAYLOAD_TIMEOUT_MS = 8000

        val JSDELIVR_DOMAINS = listOf(
            BuiltinNode("jsdelivr_cdn", "jsDelivr CDN", "cdn.jsdelivr.net"),
            BuiltinNode("jsdelivr_fastly", "jsDelivr Fastly", "fastly.jsdelivr.net"),
            BuiltinNode("jsdelivr_cf", "jsDelivr CF", "testingcf.jsdelivr.net")
        )

        val GH_PROXY_NODES = listOf(
            BuiltinNode("gh_proxy_com", "gh-proxy.com", "https://gh-proxy.com/"),
            BuiltinNode("ghfast_top", "ghfast.top", "https://ghfast.top/"),
            BuiltinNode("gh_proxy_org", "gh-proxy.org", "https://gh-proxy.org/")
        )

        fun isImmutableCommitSha(ref: String): Boolean {
            val t = ref.trim()
            if (t.length != 40) return false
            for (ch in t) {
                val hex = (ch in '0'..'9') || (ch in 'a'..'f') || (ch in 'A'..'F')
                if (!hex) return false
            }
            return true
        }

        fun applyProxy(template: String, targetUrl: String): String {
            val trimmed = template.trim()
            return when {
                trimmed.contains("{url}") -> trimmed.replace("{url}", targetUrl)
                trimmed.endsWith("/") -> "$trimmed$targetUrl"
                else -> "$trimmed/$targetUrl"
            }
        }

        fun sha256Hex(data: ByteArray): String {
            val digest = MessageDigest.getInstance("SHA-256").digest(data)
            val sb = StringBuilder(digest.size * 2)
            for (b in digest) {
                sb.append(String.format("%02x", b.toInt() and 0xFF))
            }
            return sb.toString()
        }

        val defaultTransport = GitHttpTransport { urlString, timeoutMs, maxBytes ->
            var currentUrl = urlString
            var redirects = 0
            while (true) {
                val conn = (URL(currentUrl).openConnection() as HttpURLConnection).apply {
                    connectTimeout = timeoutMs
                    readTimeout = timeoutMs
                    instanceFollowRedirects = false
                    requestMethod = "GET"
                    setRequestProperty("User-Agent", "NinebotDash/HotTheme")
                    setRequestProperty("Accept", "*/*")
                }
                try {
                    val code = conn.responseCode
                    if (code in 301..308 && redirects < 5) {
                        val location = conn.getHeaderField("Location")
                        if (!location.isNullOrBlank()) {
                            currentUrl = URL(URL(currentUrl), location).toString()
                            redirects++
                            continue
                        }
                    }
                    val stream = if (code in 200..299) conn.inputStream else conn.errorStream
                    if (stream == null) return@GitHttpTransport code to ByteArray(0)
                    val out = ByteArrayOutputStream()
                    val buf = ByteArray(16 * 1024)
                    var total = 0
                    while (true) {
                        val n = stream.read(buf)
                        if (n <= 0) break
                        total += n
                        if (total > maxBytes + 1) {
                            throw GitAcceleratorException("下载文件超出大小上限")
                        }
                        out.write(buf, 0, n)
                    }
                    return@GitHttpTransport code to out.toByteArray()
                } finally {
                    conn.disconnect()
                }
            }
            @Suppress("UNREACHABLE_CODE")
            500 to ByteArray(0)
        }
    }
}
