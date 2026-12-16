// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.hottheme

import com.zyfzsi.ninebotdash.core.update.AppSemanticVersion
import java.io.File
import java.io.IOException
import java.net.URL
import java.nio.charset.StandardCharsets

data class RegistryFetchResult(
    val index: ThemeRegistryIndex,
    val fromCache: Boolean,
    val usedNodeName: String,
    val fetchedAtEpochSec: Double
)

data class DownloadedHotThemeFiles(
    val files: Map<String, ByteArray>,
    val sourceKind: HotThemeSourceKind,
    val sourceUrl: String,
    val ownerSlug: String,
    val subpath: String = "",
    val originSubpath: String = subpath,
    val sourceRef: String? = null,
    val commitSha: String? = null,
    val overrideInstallId: String? = null,
    val usedNodeName: String = ""
)

sealed class GitImportResult {
    data class Package(val downloaded: DownloadedHotThemeFiles) : GitImportResult()
    data class MonorepoSelection(
        val source: ParsedGitSource,
        val ref: String,
        val subpaths: List<String>
    ) : GitImportResult()
}

class ThemeRegistryException(message: String) : IOException(message)

/**
 * High-level client for fetching `zyfzsi/NinebotDash-Themes` index, preview thumbnails,
 * SHA-256 verified registry downloads, and direct Git / ZIP URL imports.
 */
class ThemeRegistryClient(
    val accelerator: GitAccelerator = GitAccelerator(),
    private val cacheDirectory: File? = null
) {
    init {
        cacheDirectory?.mkdirs()
    }

    fun loadCachedIndex(): ThemeRegistryIndex? {
        val file = indexCacheFile() ?: return null
        if (!file.exists()) return null
        return try {
            parseRegistryIndex(file.readBytes())
        } catch (_: Exception) {
            null
        }
    }

    fun fetchRegistryIndex(forceRefresh: Boolean = false): RegistryFetchResult {
        val cfg = accelerator.config
        val repoSource = try {
            GitRepoLocator.parse(cfg.registryRepo)
        } catch (_: Exception) {
            ParsedGitSource(
                platform = GitHostPlatform.GITHUB,
                owner = "zyfzsi",
                repo = "NinebotDash-Themes",
                ref = null,
                subpath = "",
                originalUrl = cfg.registryRepo,
                canonicalRepoUrl = "https://github.com/zyfzsi/NinebotDash-Themes"
            )
        }

        val branches = ArrayList<String>()
        val primary = cfg.registryBranch.trim()
        if (primary.isNotEmpty()) branches.add(primary)
        if (!branches.contains(GitAccelerationConfig.FALLBACK_REGISTRY_BRANCH)) {
            branches.add(GitAccelerationConfig.FALLBACK_REGISTRY_BRANCH)
        }

        var lastError: Exception? = null
        for (branch in branches) {
            val candidates = accelerator.buildRawFileCandidates(
                source = repoSource,
                ref = branch,
                filePath = "dist/index.v1.json",
                preferFreshBranchRead = true
            )
            try {
                val fetched = accelerator.fetchWithFailover(
                    candidates = candidates,
                    expected = GitExpectedPayload.JSON,
                    timeoutMs = GitAccelerator.METADATA_TIMEOUT_MS,
                    maxBytes = 4 * 1024 * 1024
                )
                val decoded = parseRegistryIndex(fetched.data)
                indexCacheFile()?.let { file ->
                    try {
                        file.parentFile?.mkdirs()
                        file.writeBytes(fetched.data)
                    } catch (_: Exception) {
                    }
                }
                return RegistryFetchResult(
                    index = decoded,
                    fromCache = false,
                    usedNodeName = fetched.displayName,
                    fetchedAtEpochSec = System.currentTimeMillis() / 1000.0
                )
            } catch (e: Exception) {
                lastError = e
            }
        }

        if (!forceRefresh) {
            loadCachedIndex()?.let { cached ->
                return RegistryFetchResult(
                    index = cached,
                    fromCache = true,
                    usedNodeName = "本地缓存",
                    fetchedAtEpochSec = System.currentTimeMillis() / 1000.0
                )
            }
        }
        throw lastError ?: ThemeRegistryException("无法连接主题索引仓库")
    }

    fun fetchPreviewImage(entry: ThemeRegistryEntry): ByteArray? {
        val previewPath = entry.previewPath?.trim().orEmpty()
        if (previewPath.isEmpty()) return null

        val shaPrefix = entry.commitSha.take(12)
        val cacheKey = "${entry.installId}_$shaPrefix.img"
        val previewCache = cacheDirectory?.let { File(File(it, "previews"), cacheKey) }
        if (previewCache != null && previewCache.exists()) {
            val bytes = try { previewCache.readBytes() } catch (_: Exception) { null }
            if (bytes != null && ImageHeaderInspector.inspect(bytes) != null) return bytes
        }

        val cfg = accelerator.config
        val repoSource = try {
            GitRepoLocator.parse(cfg.registryRepo)
        } catch (_: Exception) {
            ParsedGitSource(
                platform = GitHostPlatform.GITHUB,
                owner = "zyfzsi",
                repo = "NinebotDash-Themes",
                ref = null,
                subpath = "",
                originalUrl = cfg.registryRepo,
                canonicalRepoUrl = "https://github.com/zyfzsi/NinebotDash-Themes"
            )
        }
        val branches = listOf(cfg.registryBranch, GitAccelerationConfig.FALLBACK_REGISTRY_BRANCH).distinct()
        for (branch in branches) {
            val candidates = accelerator.buildRawFileCandidates(repoSource, branch, previewPath)
            try {
                val fetched = accelerator.fetchWithFailover(
                    candidates = candidates,
                    expected = GitExpectedPayload.IMAGE,
                    timeoutMs = GitAccelerator.PAYLOAD_TIMEOUT_MS,
                    maxBytes = HotThemeQuota.MAX_SINGLE_IMAGE_BYTES
                )
                previewCache?.let { file ->
                    try {
                        file.parentFile?.mkdirs()
                        file.writeBytes(fetched.data)
                    } catch (_: Exception) {
                    }
                }
                return fetched.data
            } catch (_: Exception) {
            }
        }
        return null
    }

    fun downloadTheme(entry: ThemeRegistryEntry): DownloadedHotThemeFiles {
        val source = GitRepoLocator.parse(entry.repo)
        val mirrorSources = entry.mirrors.mapNotNull { runCatching { GitRepoLocator.parse(it) }.getOrNull() }
        val pinnedRef = entry.commitSha.trim().ifEmpty { entry.ref }
        val cleanSubpath = runCatching { GitRepoLocator.normalizeSubpath(entry.subpath) }.getOrDefault("")

        if (entry.files.isNotEmpty()) {
            val downloaded = LinkedHashMap<String, ByteArray>()
            var lastNode = ""
            for (digest in entry.files) {
                val relPath = GitRepoLocator.normalizeSubpath(digest.path)
                if (relPath.isEmpty()) continue
                val repoFilePath = GitRepoLocator.joinRepoPath(cleanSubpath, relPath)
                val candidates = accelerator.buildRawFileCandidates(source, pinnedRef, repoFilePath, mirrorSources)
                val res = accelerator.fetchWithFailover(
                    candidates = candidates,
                    expected = expectedPayload(relPath),
                    expectedSha256 = digest.sha256,
                    timeoutMs = GitAccelerator.PAYLOAD_TIMEOUT_MS,
                    maxBytes = maxOf(HotThemeQuota.MAX_SINGLE_IMAGE_BYTES, HotThemeQuota.MAX_SWIFT_SOURCE_BYTES)
                )
                downloaded[relPath] = res.data
                lastNode = res.displayName
            }
            return DownloadedHotThemeFiles(
                files = downloaded,
                sourceKind = HotThemeSourceKind.REGISTRY,
                sourceUrl = source.canonicalRepoUrl,
                ownerSlug = source.ownerSlug,
                subpath = "",
                originSubpath = cleanSubpath,
                sourceRef = entry.ref,
                commitSha = entry.commitSha,
                overrideInstallId = entry.installId,
                usedNodeName = lastNode
            )
        }

        val archiveCandidates = accelerator.buildArchiveCandidates(source, pinnedRef, mirrorSources)
        val archive = accelerator.fetchWithFailover(
            candidates = archiveCandidates,
            expected = GitExpectedPayload.ZIP,
            timeoutMs = maxOf(GitAccelerator.PAYLOAD_TIMEOUT_MS, 12000),
            maxBytes = HotThemeQuota.MAX_ZIP_BYTES
        )
        val files = SafeZipExtractor.extractFiles(archive.data)
        return DownloadedHotThemeFiles(
            files = files,
            sourceKind = HotThemeSourceKind.REGISTRY,
            sourceUrl = source.canonicalRepoUrl,
            ownerSlug = source.ownerSlug,
            subpath = cleanSubpath,
            sourceRef = entry.ref,
            commitSha = entry.commitSha,
            overrideInstallId = entry.installId,
            usedNodeName = archive.displayName
        )
    }

    fun importFromUrl(urlString: String, selectedSubpath: String? = null): GitImportResult {
        var source = GitRepoLocator.parse(urlString)
        if (selectedSubpath != null) {
            source = source.withSubpath(selectedSubpath)
        }
        return when (source.platform) {
            GitHostPlatform.DIRECT_ARCHIVE -> importDirectArchive(source)
            GitHostPlatform.DIRECT_MANIFEST -> importDirectManifest(source)
            GitHostPlatform.GITHUB, GitHostPlatform.GITEE, GitHostPlatform.GITCODE, GitHostPlatform.ATOMGIT ->
                importGitRepository(source)
        }
    }

    private fun importDirectArchive(source: ParsedGitSource): GitImportResult {
        val candidates = accelerator.buildArchiveCandidates(source, "main")
        val res = accelerator.fetchWithFailover(
            candidates = candidates,
            expected = GitExpectedPayload.ZIP,
            timeoutMs = maxOf(GitAccelerator.PAYLOAD_TIMEOUT_MS, 12000),
            maxBytes = HotThemeQuota.MAX_ZIP_BYTES
        )
        val files = SafeZipExtractor.extractFiles(res.data)
        if (source.subpath.isEmpty()) {
            val mono = HotThemePackageParser.parseMonorepoIndex(files)
            if (mono != null && mono.size > 1) {
                return GitImportResult.MonorepoSelection(source, "zip", mono)
            }
        }
        return GitImportResult.Package(
            DownloadedHotThemeFiles(
                files = files,
                sourceKind = HotThemeSourceKind.ZIP,
                sourceUrl = source.originalUrl,
                ownerSlug = "local",
                subpath = source.subpath,
                usedNodeName = res.displayName
            )
        )
    }

    private fun importDirectManifest(source: ParsedGitSource): GitImportResult {
        val manifestUrl = URL(source.originalUrl)
        val manifestCand = GitAccelerationCandidate("direct_manifest", "清单直链", 0, source.originalUrl)
        val fetchedManifest = accelerator.fetchWithFailover(
            candidates = listOf(manifestCand),
            expected = GitExpectedPayload.JSON,
            timeoutMs = GitAccelerator.METADATA_TIMEOUT_MS,
            maxBytes = 256 * 1024
        )
        val refs = parseDeclaredPaths(fetchedManifest.data)
        val files = LinkedHashMap<String, ByteArray>()
        files["theme.json"] = fetchedManifest.data
        for (rel in refs) {
            val clean = GitRepoLocator.normalizeSubpath(rel)
            if (clean.isEmpty()) continue
            val resolvedUrl = URL(manifestUrl, clean).toString()
            val cand = GitAccelerationCandidate("direct_manifest", "清单直链", 0, resolvedUrl)
            val data = accelerator.fetchWithFailover(
                candidates = listOf(cand),
                expected = expectedPayload(clean),
                timeoutMs = GitAccelerator.PAYLOAD_TIMEOUT_MS,
                maxBytes = maxOf(HotThemeQuota.MAX_SINGLE_IMAGE_BYTES, HotThemeQuota.MAX_SWIFT_SOURCE_BYTES)
            )
            files[clean] = data.data
        }
        return GitImportResult.Package(
            DownloadedHotThemeFiles(
                files = files,
                sourceKind = HotThemeSourceKind.GIT,
                sourceUrl = source.originalUrl,
                ownerSlug = "local",
                usedNodeName = fetchedManifest.displayName
            )
        )
    }

    private fun importGitRepository(source: ParsedGitSource): GitImportResult {
        var lastError: Exception? = null

        // Step A: Sparse raw path
        for (ref in source.candidateRefs) {
            if (source.subpath.isEmpty()) {
                val monoCands = accelerator.buildRawFileCandidates(source, ref, "ninebot-themes.json")
                val monoRes = runCatching {
                    accelerator.fetchWithFailover(monoCands, GitExpectedPayload.JSON, timeoutMs = GitAccelerator.METADATA_TIMEOUT_MS, maxBytes = 128 * 1024)
                }.getOrNull()
                if (monoRes != null) {
                    val subpaths = HotThemePackageParser.parseMonorepoIndex(mapOf("ninebot-themes.json" to monoRes.data))
                    if (!subpaths.isNullOrEmpty()) {
                        if (subpaths.size > 1) {
                            return GitImportResult.MonorepoSelection(source, ref, subpaths)
                        } else {
                            val narrowed = source.withSubpath(subpaths.first())
                            trySparseThemeJsonDownload(narrowed, ref)?.let { return GitImportResult.Package(it) }
                        }
                    }
                }
            }

            try {
                trySparseThemeJsonDownload(source, ref)?.let { return GitImportResult.Package(it) }
            } catch (e: Exception) {
                lastError = e
            }

            if (source.platform == GitHostPlatform.GITHUB) {
                val treePaths = accelerator.fetchJsDelivrFlatTree(source.owner, source.repo, ref)
                if (treePaths != null) {
                    tryDownloadFromDiscoveredTree(source, ref, treePaths)?.let { return GitImportResult.Package(it) }
                }
            }
        }

        // Step B: Archive ZIP fallback
        for (ref in source.candidateRefs) {
            val archiveCands = accelerator.buildArchiveCandidates(source, ref)
            try {
                val archive = accelerator.fetchWithFailover(
                    candidates = archiveCands,
                    expected = GitExpectedPayload.ZIP,
                    timeoutMs = maxOf(GitAccelerator.PAYLOAD_TIMEOUT_MS, 12000),
                    maxBytes = HotThemeQuota.MAX_ZIP_BYTES
                )
                val files = SafeZipExtractor.extractFiles(archive.data)
                if (source.subpath.isEmpty()) {
                    val mono = HotThemePackageParser.parseMonorepoIndex(files)
                    if (mono != null && mono.size > 1) {
                        return GitImportResult.MonorepoSelection(source, ref, mono)
                    }
                }
                return GitImportResult.Package(
                    DownloadedHotThemeFiles(
                        files = files,
                        sourceKind = HotThemeSourceKind.GIT,
                        sourceUrl = source.canonicalRepoUrl,
                        ownerSlug = source.ownerSlug,
                        subpath = source.subpath,
                        sourceRef = ref,
                        usedNodeName = archive.displayName
                    )
                )
            } catch (e: Exception) {
                lastError = e
            }
        }

        throw lastError ?: ThemeRegistryException("未能在目标仓库中找到可用的主题文件：${source.originalUrl}")
    }

    private fun trySparseThemeJsonDownload(source: ParsedGitSource, ref: String): DownloadedHotThemeFiles? {
        val manifestPath = GitRepoLocator.joinRepoPath(source.subpath, "theme.json")
        val manifestCands = accelerator.buildRawFileCandidates(source, ref, manifestPath)
        val fetchedManifest = runCatching {
            accelerator.fetchWithFailover(
                candidates = manifestCands,
                expected = GitExpectedPayload.JSON,
                timeoutMs = GitAccelerator.METADATA_TIMEOUT_MS,
                maxBytes = 256 * 1024
            )
        }.getOrNull() ?: return null

        val declaredPaths = parseDeclaredPaths(fetchedManifest.data)
        val mirrors = parseMirrors(fetchedManifest.data)
        val files = LinkedHashMap<String, ByteArray>()
        files["theme.json"] = fetchedManifest.data
        var lastNode = fetchedManifest.displayName

        for (rel in declaredPaths) {
            val clean = GitRepoLocator.normalizeSubpath(rel)
            if (clean.isEmpty()) continue
            val repoPath = GitRepoLocator.joinRepoPath(source.subpath, clean)
            val cands = accelerator.buildRawFileCandidates(source, ref, repoPath, mirrors)
            val res = accelerator.fetchWithFailover(
                candidates = cands,
                expected = expectedPayload(clean),
                timeoutMs = GitAccelerator.PAYLOAD_TIMEOUT_MS,
                maxBytes = maxOf(HotThemeQuota.MAX_SINGLE_IMAGE_BYTES, HotThemeQuota.MAX_SWIFT_SOURCE_BYTES)
            )
            files[clean] = res.data
            lastNode = res.displayName
        }

        return DownloadedHotThemeFiles(
            files = files,
            sourceKind = HotThemeSourceKind.GIT,
            sourceUrl = source.canonicalRepoUrl,
            ownerSlug = source.ownerSlug,
            subpath = "",
            originSubpath = source.subpath,
            sourceRef = ref,
            usedNodeName = lastNode
        )
    }

    private fun tryDownloadFromDiscoveredTree(
        source: ParsedGitSource,
        ref: String,
        treePaths: List<String>
    ): DownloadedHotThemeFiles? {
        val prefix = if (source.subpath.isEmpty()) "" else "${source.subpath}/"
        val scoped = treePaths.mapNotNull { p ->
            when {
                prefix.isEmpty() -> p
                p.startsWith(prefix) -> p.substring(prefix.length)
                else -> null
            }
        }
        val swiftFiles = scoped.filter { it.lowercase().endsWith(".swift") }
        if (swiftFiles.isEmpty()) return null

        val toFetch = ArrayList<String>()
        swiftFiles.minByOrNull { it.count { ch -> ch == '/' } }?.let { toFetch.add(it) }
        for (path in scoped) {
            val lower = path.lowercase()
            val dot = lower.lastIndexOf('.')
            val ext = if (dot >= 0) lower.substring(dot + 1) else ""
            if (ext !in HotThemeQuota.ALLOWED_IMAGE_EXTENSIONS) continue
            if (lower.startsWith("assets/") || lower.startsWith("preview.")) {
                if (path !in toFetch && toFetch.size < HotThemeQuota.MAX_FILE_COUNT) {
                    toFetch.add(path)
                }
            }
        }

        val files = LinkedHashMap<String, ByteArray>()
        var lastNode = ""
        for (rel in toFetch) {
            val repoPath = GitRepoLocator.joinRepoPath(source.subpath, rel)
            val cands = accelerator.buildRawFileCandidates(source, ref, repoPath)
            val res = accelerator.fetchWithFailover(
                candidates = cands,
                expected = expectedPayload(rel),
                timeoutMs = GitAccelerator.PAYLOAD_TIMEOUT_MS,
                maxBytes = maxOf(HotThemeQuota.MAX_SINGLE_IMAGE_BYTES, HotThemeQuota.MAX_SWIFT_SOURCE_BYTES)
            )
            files[rel] = res.data
            lastNode = res.displayName
        }
        if (files.isEmpty()) return null
        return DownloadedHotThemeFiles(
            files = files,
            sourceKind = HotThemeSourceKind.GIT,
            sourceUrl = source.canonicalRepoUrl,
            ownerSlug = source.ownerSlug,
            subpath = "",
            originSubpath = source.subpath,
            sourceRef = ref,
            usedNodeName = lastNode
        )
    }

    fun checkInstalledThemeUpdates(
        installed: List<InstalledHotTheme>,
        forceRefresh: Boolean = true
    ): Map<String, ThemeRegistryEntry> {
        val onlineInstalled = installed.filter {
            it.sourceKind == HotThemeSourceKind.REGISTRY || it.sourceKind == HotThemeSourceKind.GIT
        }
        if (onlineInstalled.isEmpty()) return emptyMap()

        val updates = LinkedHashMap<String, ThemeRegistryEntry>()
        var registryKnownIds = emptySet<String>()
        try {
            val reg = fetchRegistryIndex(forceRefresh = forceRefresh)
            updates.putAll(availableUpdates(onlineInstalled, reg.index))
            registryKnownIds = reg.index.themes.map { it.installId }.toSet()
        } catch (_: Exception) {
        }

        for (item in onlineInstalled) {
            if (item.sourceKind == HotThemeSourceKind.GIT && item.installId !in registryKnownIds) {
                checkDirectGitThemeUpdate(item)?.let { updates[item.installId] = it }
            }
        }
        return updates
    }

    private fun checkDirectGitThemeUpdate(item: InstalledHotTheme): ThemeRegistryEntry? {
        val repoUrl = item.sourceUrl?.trim().orEmpty()
        if (repoUrl.isEmpty()) return null
        var source = runCatching { GitRepoLocator.parse(repoUrl) }.getOrNull() ?: return null
        when (source.platform) {
            GitHostPlatform.GITHUB, GitHostPlatform.GITEE, GitHostPlatform.GITCODE, GitHostPlatform.ATOMGIT -> Unit
            GitHostPlatform.DIRECT_ARCHIVE, GitHostPlatform.DIRECT_MANIFEST -> return null
        }

        val savedSub = item.sourceSubpath?.trim().orEmpty()
        if (savedSub.isNotEmpty()) {
            source = runCatching { source.withSubpath(savedSub) }.getOrDefault(source)
        }
        val ref = item.sourceRef?.trim()?.takeIf { it.isNotEmpty() } ?: source.ref ?: "main"
        val mirrors = item.manifest.mirrors.mapNotNull { runCatching { GitRepoLocator.parse(it) }.getOrNull() }
        val entryFile = item.manifest.entryFile
        if (entryFile.isEmpty()) return null

        val entryRepoPath = GitRepoLocator.joinRepoPath(source.subpath, entryFile)
        val swiftCands = accelerator.buildRawFileCandidates(
            source = source,
            ref = ref,
            filePath = entryRepoPath,
            mirrors = mirrors,
            preferFreshBranchRead = true
        )
        val swiftRes = runCatching {
            accelerator.fetchWithFailover(
                candidates = swiftCands,
                expected = GitExpectedPayload.SWIFT_SOURCE,
                timeoutMs = GitAccelerator.METADATA_TIMEOUT_MS,
                maxBytes = HotThemeQuota.MAX_SWIFT_SOURCE_BYTES
            )
        }.getOrNull() ?: return null

        val remoteSwiftSha = GitAccelerator.sha256Hex(swiftRes.data).lowercase()
        var remoteVersion = item.manifest.version

        val manifestRepoPath = GitRepoLocator.joinRepoPath(source.subpath, "theme.json")
        val manifestCands = accelerator.buildRawFileCandidates(
            source = source,
            ref = ref,
            filePath = manifestRepoPath,
            mirrors = mirrors,
            preferFreshBranchRead = true
        )
        val manifestRes = runCatching {
            accelerator.fetchWithFailover(
                candidates = manifestCands,
                expected = GitExpectedPayload.JSON,
                timeoutMs = GitAccelerator.METADATA_TIMEOUT_MS,
                maxBytes = 128 * 1024
            )
        }.getOrNull()
        if (manifestRes != null) {
            val v = runCatching {
                (MiniJson.parseObject(String(manifestRes.data, StandardCharsets.UTF_8))["version"] as? String)?.trim()
            }.getOrNull()
            if (!v.isNullOrEmpty()) remoteVersion = v
        } else {
            val swiftText = String(swiftRes.data, StandardCharsets.UTF_8)
            val v = HotThemePackageParser.parseNinebotThemeHeader(swiftText)?.get("version")?.trim()
            if (!v.isNullOrEmpty()) remoteVersion = v
        }

        val rVer = AppSemanticVersion.parse(remoteVersion)
        val lVer = AppSemanticVersion.parse(item.manifest.version)
        val isNewer = if (rVer != null && lVer != null) {
            when {
                rVer > lVer -> true
                rVer < lVer -> false
                else -> item.sourceSha256.isNotEmpty() && remoteSwiftSha != item.sourceSha256.lowercase()
            }
        } else {
            (remoteVersion != item.manifest.version) ||
                (item.sourceSha256.isNotEmpty() && remoteSwiftSha != item.sourceSha256.lowercase())
        }
        if (!isNewer) return null

        val m = item.manifest
        return ThemeRegistryEntry(
            installId = item.installId,
            id = m.id,
            name = m.name,
            shortTag = m.shortTag,
            subtitle = m.subtitle,
            description = m.description,
            author = m.author,
            authorUrl = m.authorUrl,
            license = m.license,
            version = remoteVersion,
            minAppVersion = m.minAppVersion,
            appearance = m.appearance,
            brands = m.brands,
            screens = m.screens,
            tags = m.tags,
            repo = source.canonicalRepoUrl,
            subpath = source.subpath,
            mirrors = m.mirrors,
            ref = ref,
            commitSha = "",
            entryFile = m.entryFile,
            entry = m.entry,
            nitroEntry = m.nitroEntry,
            previewPath = null,
            packageSizeBytes = swiftRes.data.size,
            capabilities = m.capabilities,
            files = emptyList()
        )
    }

    private fun indexCacheFile(): File? = cacheDirectory?.let { File(it, "registry_index_cache.json") }

    private fun parseDeclaredPaths(themeJsonBytes: ByteArray): List<String> {
        val obj = MiniJson.parseObject(String(themeJsonBytes, StandardCharsets.UTF_8))
        val paths = ArrayList<String>()
        (obj["entryFile"] as? String)?.trim()?.takeIf { it.isNotEmpty() }?.let { paths.add(it) }
        (obj["preview"] as? String)?.trim()?.takeIf { it.isNotEmpty() }?.let { paths.add(it) }
        val assets = obj["assets"] as? List<*>
        assets?.forEach { item ->
            val s = (item as? String)?.trim().orEmpty()
            if (s.isNotEmpty() && s !in paths) paths.add(s)
        }
        return paths
    }

    private fun parseMirrors(themeJsonBytes: ByteArray): List<ParsedGitSource> {
        return try {
            val obj = MiniJson.parseObject(String(themeJsonBytes, StandardCharsets.UTF_8))
            val list = obj["mirrors"] as? List<*> ?: return emptyList()
            list.mapNotNull { item -> (item as? String)?.let { runCatching { GitRepoLocator.parse(it) }.getOrNull() } }
        } catch (_: Exception) {
            emptyList()
        }
    }

    private fun expectedPayload(path: String): GitExpectedPayload {
        val lower = path.lowercase()
        if (lower.endsWith(".json")) return GitExpectedPayload.JSON
        if (lower.endsWith(".swift")) return GitExpectedPayload.SWIFT_SOURCE
        if (lower.endsWith(".zip") || lower.endsWith(".ndtheme")) return GitExpectedPayload.ZIP
        val dot = lower.lastIndexOf('.')
        val ext = if (dot >= 0) lower.substring(dot + 1) else ""
        if (ext in HotThemeQuota.ALLOWED_IMAGE_EXTENSIONS) return GitExpectedPayload.IMAGE
        return GitExpectedPayload.ANY
    }

    companion object {
        @Suppress("UNCHECKED_CAST")
        fun parseRegistryIndex(data: ByteArray): ThemeRegistryIndex {
            val root = MiniJson.parseObject(String(data, StandardCharsets.UTF_8))
            val schemaVersion = (root["schemaVersion"] as? Number)?.toInt() ?: 1
            val generatedAt = (root["generatedAt"] as? String).orEmpty()
            val registryRepo = (root["registryRepo"] as? String)?.takeIf { it.isNotBlank() }
                ?: GitAccelerationConfig.DEFAULT_REGISTRY_REPO
            val rawThemes = root["themes"] as? List<*> ?: emptyList<Any?>()
            val entries = rawThemes.mapNotNull { item ->
                val m = item as? Map<String, Any?> ?: return@mapNotNull null
                val installId = (m["installId"] as? String)?.trim().orEmpty()
                val id = (m["id"] as? String)?.trim().orEmpty()
                val repo = (m["repo"] as? String)?.trim().orEmpty()
                if (installId.isEmpty() || id.isEmpty() || repo.isEmpty()) return@mapNotNull null
                val filesList = (m["files"] as? List<*>)?.mapNotNull { f ->
                    val fm = f as? Map<String, Any?> ?: return@mapNotNull null
                    val fp = (fm["path"] as? String)?.trim().orEmpty()
                    val sha = (fm["sha256"] as? String)?.trim().orEmpty()
                    val size = (fm["size"] as? Number)?.toInt() ?: 0
                    if (fp.isEmpty() || sha.isEmpty()) null else ThemeRegistryFileDigest(fp, sha, size)
                }.orEmpty()
                ThemeRegistryEntry(
                    installId = installId,
                    id = id,
                    name = (m["name"] as? String) ?: id,
                    shortTag = (m["shortTag"] as? String) ?: id.take(8).uppercase(),
                    subtitle = (m["subtitle"] as? String).orEmpty(),
                    description = (m["description"] as? String).orEmpty(),
                    author = (m["author"] as? String) ?: "Community",
                    authorUrl = m["authorUrl"] as? String,
                    license = (m["license"] as? String) ?: "GPL-3.0-only",
                    version = (m["version"] as? String) ?: "1.0.0",
                    minAppVersion = m["minAppVersion"] as? String,
                    appearance = (m["appearance"] as? String) ?: "dark",
                    brands = stringList(m["brands"]).ifEmpty { listOf("all") },
                    screens = stringList(m["screens"]).ifEmpty { listOf("all") },
                    tags = stringList(m["tags"]),
                    repo = repo,
                    subpath = (m["subpath"] as? String).orEmpty(),
                    mirrors = stringList(m["mirrors"]),
                    ref = (m["ref"] as? String) ?: "main",
                    commitSha = (m["commitSha"] as? String).orEmpty(),
                    entryFile = (m["entryFile"] as? String).orEmpty(),
                    entry = (m["entry"] as? String).orEmpty(),
                    nitroEntry = m["nitroEntry"] as? String,
                    previewPath = m["previewPath"] as? String,
                    packageSizeBytes = (m["packageSizeBytes"] as? Number)?.toInt() ?: 0,
                    capabilities = HotThemeCapabilityFlags.fromJsonMap(m["capabilities"] as? Map<String, Any?>),
                    files = filesList
                )
            }
            return ThemeRegistryIndex(schemaVersion, generatedAt, registryRepo, entries)
        }

        private fun stringList(raw: Any?): List<String> =
            (raw as? List<*>)?.mapNotNull { it as? String }?.filter { it.isNotBlank() }.orEmpty()

        fun isAppVersionCompatible(minAppVersion: String?, currentAppVersion: String): Boolean {
            val minRaw = minAppVersion?.trim().orEmpty()
            if (minRaw.isEmpty()) return true
            val required = AppSemanticVersion.parse(minRaw) ?: return true
            val current = AppSemanticVersion.parse(currentAppVersion) ?: return true
            return current >= required
        }

        fun availableUpdates(
            installed: List<InstalledHotTheme>,
            index: ThemeRegistryIndex
        ): Map<String, ThemeRegistryEntry> {
            val byId = index.themes.associateBy { it.installId }
            val out = LinkedHashMap<String, ThemeRegistryEntry>()
            for (item in installed) {
                val remote = byId[item.installId] ?: continue
                if (isRemoteEntryNewer(remote, item)) {
                    out[item.installId] = remote
                }
            }
            return out
        }

        fun isRemoteEntryNewer(remote: ThemeRegistryEntry, installed: InstalledHotTheme): Boolean {
            val rVer = AppSemanticVersion.parse(remote.version)
            val lVer = AppSemanticVersion.parse(installed.manifest.version)
            if (rVer != null && lVer != null) {
                if (rVer > lVer) return true
                if (rVer < lVer) return false
            } else if (remote.version != installed.manifest.version) {
                return true
            }
            val localSha = installed.commitSha.orEmpty()
            if (localSha.isNotEmpty() && remote.commitSha.isNotEmpty() && localSha != remote.commitSha) {
                return true
            }
            if (localSha.isEmpty()) {
                val entryDigest = remote.files.firstOrNull { it.path == remote.entryFile }
                if (entryDigest != null &&
                    entryDigest.sha256.isNotEmpty() &&
                    installed.sourceSha256.isNotEmpty() &&
                    !entryDigest.sha256.equals(installed.sourceSha256, ignoreCase = true)
                ) {
                    return true
                }
            }
            return false
        }
    }
}
