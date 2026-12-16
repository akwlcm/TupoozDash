// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

public struct RegistryFetchResult: Equatable, Sendable {
    public let index: ThemeRegistryIndex
    public let fromCache: Bool
    public let usedNodeName: String
    public let fetchedAtEpochSec: Double

    public init(index: ThemeRegistryIndex, fromCache: Bool, usedNodeName: String, fetchedAtEpochSec: Double) {
        self.index = index
        self.fromCache = fromCache
        self.usedNodeName = usedNodeName
        self.fetchedAtEpochSec = fetchedAtEpochSec
    }
}

/// Raw theme files downloaded from the official registry, a Git repository, or a remote ZIP URL.
public struct DownloadedHotThemeFiles: Equatable, Sendable {
    public let files: [String: Data]
    public let sourceKind: HotThemeSourceKind
    public let sourceURL: String
    public let ownerSlug: String
    public let subpath: String
    public let originSubpath: String
    public let sourceRef: String?
    public let commitSha: String?
    public let overrideInstallId: String?
    public let usedNodeName: String

    public init(
        files: [String: Data],
        sourceKind: HotThemeSourceKind,
        sourceURL: String,
        ownerSlug: String,
        subpath: String = "",
        originSubpath: String? = nil,
        sourceRef: String? = nil,
        commitSha: String? = nil,
        overrideInstallId: String? = nil,
        usedNodeName: String = ""
    ) {
        self.files = files
        self.sourceKind = sourceKind
        self.sourceURL = sourceURL
        self.ownerSlug = ownerSlug
        self.subpath = subpath
        self.originSubpath = originSubpath ?? subpath
        self.sourceRef = sourceRef
        self.commitSha = commitSha
        self.overrideInstallId = overrideInstallId
        self.usedNodeName = usedNodeName
    }
}

public enum GitImportResult: Equatable, Sendable {
    case package(DownloadedHotThemeFiles)
    case monorepoSelection(source: ParsedGitSource, ref: String, subpaths: [String])
}

public enum ThemeRegistryError: LocalizedError, Equatable, Sendable {
    case invalidRegistryJSON(String)
    case missingThemeFiles(String)
    case invalidManifestURL(String)

    public var errorDescription: String? {
        switch self {
        case .invalidRegistryJSON(let detail):
            return "官方主题索引格式无效：\(detail)"
        case .missingThemeFiles(let detail):
            return "未能在目标仓库中找到可用的主题文件：\(detail)"
        case .invalidManifestURL(let url):
            return "无法从清单地址推导资源基础路径：\(url)"
        }
    }
}

/// High-level client for fetching `zyfzsi/NinebotDash-Themes` index, preview thumbnails,
/// SHA-256 verified registry downloads, and direct Git / ZIP URL imports.
public final class ThemeRegistryClient: @unchecked Sendable {
    public let accelerator: GitAccelerator
    private let cacheDirectory: URL?

    public init(
        accelerator: GitAccelerator = GitAccelerator(),
        cacheDirectory: URL? = ThemeRegistryClient.defaultCacheDirectory()
    ) {
        self.accelerator = accelerator
        self.cacheDirectory = cacheDirectory
        if let dir = cacheDirectory {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    public static func defaultCacheDirectory() -> URL {
        let fm = FileManager.default
        let caches = (try? fm.url(
            for: .cachesDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )) ?? fm.temporaryDirectory
        return caches
            .appendingPathComponent("NinebotDash", isDirectory: true)
            .appendingPathComponent("theme_registry_cache", isDirectory: true)
    }

    // MARK: - Official Registry Index & Previews

    public func loadCachedIndex() -> ThemeRegistryIndex? {
        guard let url = indexCacheURL(),
              let data = try? Data(contentsOf: url)
        else { return nil }
        return try? JSONDecoder().decode(ThemeRegistryIndex.self, from: data)
    }

    public func fetchRegistryIndex(forceRefresh: Bool = false) async throws -> RegistryFetchResult {
        let cfg = accelerator.config
        let repoSource = (try? GitRepoLocator.parse(cfg.registryRepo))
            ?? ParsedGitSource(
                platform: .github,
                owner: "zyfzsi",
                repo: "NinebotDash-Themes",
                ref: nil,
                subpath: "",
                originalURL: cfg.registryRepo,
                canonicalRepoURL: "https://github.com/zyfzsi/NinebotDash-Themes"
            )

        var branches: [String] = []
        let primary = cfg.registryBranch.trimmingCharacters(in: .whitespacesAndNewlines)
        if !primary.isEmpty { branches.append(primary) }
        if !branches.contains(GitAccelerationConfig.fallbackRegistryBranch) {
            branches.append(GitAccelerationConfig.fallbackRegistryBranch)
        }

        var lastError: Error? = nil
        for branch in branches {
            let candidates = accelerator.buildRawFileCandidates(
                source: repoSource,
                ref: branch,
                filePath: "dist/index.v1.json",
                preferFreshBranchRead: true
            )
            do {
                let fetched = try await accelerator.fetchWithFailover(
                    candidates: candidates,
                    expected: .json,
                    timeout: GitAccelerator.metadataTimeoutSeconds,
                    maxBytes: 4 * 1024 * 1024
                )
                let decoded = try JSONDecoder().decode(ThemeRegistryIndex.self, from: fetched.data)
                if let cacheURL = indexCacheURL() {
                    try? fetched.data.write(to: cacheURL, options: .atomic)
                }
                return RegistryFetchResult(
                    index: decoded,
                    fromCache: false,
                    usedNodeName: fetched.displayName,
                    fetchedAtEpochSec: Date().timeIntervalSince1970
                )
            } catch {
                lastError = error
            }
        }

        if !forceRefresh, let cached = loadCachedIndex() {
            return RegistryFetchResult(
                index: cached,
                fromCache: true,
                usedNodeName: "本地缓存",
                fetchedAtEpochSec: Date().timeIntervalSince1970
            )
        }
        throw lastError ?? ThemeRegistryError.invalidRegistryJSON("无法连接主题索引仓库")
    }

    /// Downloads (and disk-caches) a registry theme's compressed preview thumbnail.
    public func fetchPreviewImage(for entry: ThemeRegistryEntry) async -> Data? {
        guard let previewPath = entry.previewPath?.trimmingCharacters(in: .whitespacesAndNewlines),
              !previewPath.isEmpty
        else { return nil }

        let cacheKey = "\(entry.installId)_\(entry.commitSha.prefix(12)).img"
        if let dir = cacheDirectory {
            let fileURL = dir.appendingPathComponent("previews", isDirectory: true).appendingPathComponent(cacheKey)
            if let data = try? Data(contentsOf: fileURL), ImageHeaderInspector.inspect(data) != nil {
                return data
            }
        }

        let cfg = accelerator.config
        let repoSource = (try? GitRepoLocator.parse(cfg.registryRepo))
            ?? ParsedGitSource(
                platform: .github,
                owner: "zyfzsi",
                repo: "NinebotDash-Themes",
                ref: nil,
                subpath: "",
                originalURL: cfg.registryRepo,
                canonicalRepoURL: "https://github.com/zyfzsi/NinebotDash-Themes"
            )

        var branches = [cfg.registryBranch]
        if !branches.contains(GitAccelerationConfig.fallbackRegistryBranch) {
            branches.append(GitAccelerationConfig.fallbackRegistryBranch)
        }
        for branch in branches {
            let candidates = accelerator.buildRawFileCandidates(
                source: repoSource,
                ref: branch,
                filePath: previewPath
            )
            if let result = try? await accelerator.fetchWithFailover(
                candidates: candidates,
                expected: .image,
                timeout: GitAccelerator.payloadTimeoutSeconds,
                maxBytes: HotThemeQuota.maxSingleImageBytes
            ) {
                if let dir = cacheDirectory {
                    let previewDir = dir.appendingPathComponent("previews", isDirectory: true)
                    try? FileManager.default.createDirectory(at: previewDir, withIntermediateDirectories: true)
                    try? result.data.write(to: previewDir.appendingPathComponent(cacheKey), options: .atomic)
                }
                return result.data
            }
        }
        return nil
    }

    // MARK: - Verified Registry Theme Download

    public func downloadTheme(from entry: ThemeRegistryEntry) async throws -> DownloadedHotThemeFiles {
        let source = try GitRepoLocator.parse(entry.repo)
        let mirrorSources = entry.mirrors.compactMap { try? GitRepoLocator.parse($0) }
        let pinnedRef = entry.commitSha.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? entry.ref
            : entry.commitSha
        let cleanSubpath = (try? GitRepoLocator.normalizeSubpath(entry.subpath)) ?? ""

        if !entry.files.isEmpty {
            var downloaded: [String: Data] = [:]
            var lastNode = ""
            for digest in entry.files {
                let relPath = try GitRepoLocator.normalizeSubpath(digest.path)
                guard !relPath.isEmpty else { continue }
                let repoFilePath = GitRepoLocator.joinRepoPath(subpath: cleanSubpath, relativeFile: relPath)
                let candidates = accelerator.buildRawFileCandidates(
                    source: source,
                    ref: pinnedRef,
                    filePath: repoFilePath,
                    mirrors: mirrorSources
                )
                let expected = expectedPayload(forPath: relPath)
                let result = try await accelerator.fetchWithFailover(
                    candidates: candidates,
                    expected: expected,
                    expectedSha256: digest.sha256,
                    timeout: GitAccelerator.payloadTimeoutSeconds,
                    maxBytes: max(HotThemeQuota.maxSingleImageBytes, HotThemeQuota.maxSwiftSourceBytes)
                )
                downloaded[relPath] = result.data
                lastNode = result.displayName
            }
            return DownloadedHotThemeFiles(
                files: downloaded,
                sourceKind: .registry,
                sourceURL: source.canonicalRepoURL,
                ownerSlug: source.ownerSlug,
                subpath: "",
                originSubpath: cleanSubpath,
                sourceRef: entry.ref,
                commitSha: entry.commitSha,
                overrideInstallId: entry.installId,
                usedNodeName: lastNode
            )
        }

        // Fallback to archive ZIP if `files` manifest list is empty
        let archiveCandidates = accelerator.buildArchiveCandidates(
            source: source,
            ref: pinnedRef,
            mirrors: mirrorSources
        )
        let archive = try await accelerator.fetchWithFailover(
            candidates: archiveCandidates,
            expected: .zip,
            timeout: max(GitAccelerator.payloadTimeoutSeconds, 12.0),
            maxBytes: HotThemeQuota.maxZipBytes
        )
        let files = try SafeZipExtractor.extractFiles(from: archive.data)
        return DownloadedHotThemeFiles(
            files: files,
            sourceKind: .registry,
            sourceURL: source.canonicalRepoURL,
            ownerSlug: source.ownerSlug,
            subpath: cleanSubpath,
            sourceRef: entry.ref,
            commitSha: entry.commitSha,
            overrideInstallId: entry.installId,
            usedNodeName: archive.displayName
        )
    }

    // MARK: - Direct Git / ZIP / Manifest URL Import

    public func importFromURL(
        _ urlString: String,
        selectedSubpath: String? = nil
    ) async throws -> GitImportResult {
        var source = try GitRepoLocator.parse(urlString)
        if let selectedSubpath {
            source = try source.withSubpath(selectedSubpath)
        }

        switch source.platform {
        case .directArchive:
            return try await importDirectArchive(source)
        case .directManifest:
            return try await importDirectManifest(source)
        case .github, .gitee, .gitcode, .atomgit:
            return try await importGitRepository(source)
        }
    }

    private func importDirectArchive(_ source: ParsedGitSource) async throws -> GitImportResult {
        let candidates = accelerator.buildArchiveCandidates(source: source, ref: "main")
        let result = try await accelerator.fetchWithFailover(
            candidates: candidates,
            expected: .zip,
            timeout: max(GitAccelerator.payloadTimeoutSeconds, 12.0),
            maxBytes: HotThemeQuota.maxZipBytes
        )
        let files = try SafeZipExtractor.extractFiles(from: result.data)
        if source.subpath.isEmpty,
           let mono = HotThemePackageParser.parseMonorepoIndex(from: files),
           mono.count > 1
        {
            return .monorepoSelection(source: source, ref: "zip", subpaths: mono)
        }
        return .package(DownloadedHotThemeFiles(
            files: files,
            sourceKind: .zip,
            sourceURL: source.originalURL,
            ownerSlug: "local",
            subpath: source.subpath,
            sourceRef: nil,
            commitSha: nil,
            overrideInstallId: nil,
            usedNodeName: result.displayName
        ))
    }

    private func importDirectManifest(_ source: ParsedGitSource) async throws -> GitImportResult {
        guard let manifestURL = URL(string: source.originalURL) else {
            throw ThemeRegistryError.invalidManifestURL(source.originalURL)
        }
        let baseURL = manifestURL.deletingLastPathComponent()
        let manifestCandidate = GitAccelerationCandidate(
            nodeId: "direct_manifest",
            displayName: "清单直链",
            priorityTier: 0,
            url: manifestURL
        )
        let fetchedManifest = try await accelerator.fetchWithFailover(
            candidates: [manifestCandidate],
            expected: .json,
            timeout: GitAccelerator.metadataTimeoutSeconds,
            maxBytes: 256 * 1024
        )
        let refs = try parseDeclaredPaths(fromThemeJsonData: fetchedManifest.data)
        var files: [String: Data] = ["theme.json": fetchedManifest.data]
        for rel in refs {
            let clean = try GitRepoLocator.normalizeSubpath(rel)
            guard !clean.isEmpty else { continue }
            let fileURL = baseURL.appendingPathComponent(clean)
            let cand = GitAccelerationCandidate(nodeId: "direct_manifest", displayName: "清单直链", priorityTier: 0, url: fileURL)
            let data = try await accelerator.fetchWithFailover(
                candidates: [cand],
                expected: expectedPayload(forPath: clean),
                timeout: GitAccelerator.payloadTimeoutSeconds,
                maxBytes: max(HotThemeQuota.maxSingleImageBytes, HotThemeQuota.maxSwiftSourceBytes)
            )
            files[clean] = data.data
        }
        return .package(DownloadedHotThemeFiles(
            files: files,
            sourceKind: .git,
            sourceURL: source.originalURL,
            ownerSlug: "local",
            subpath: "",
            usedNodeName: fetchedManifest.displayName
        ))
    }

    private func importGitRepository(_ source: ParsedGitSource) async throws -> GitImportResult {
        var lastError: Error? = nil

        // Step A: Fast sparse raw download (avoids downloading large repo archives)
        for ref in source.candidateRefs {
            // A1. Check root `ninebot-themes.json` if subpath not yet selected
            if source.subpath.isEmpty {
                let monoCands = accelerator.buildRawFileCandidates(
                    source: source,
                    ref: ref,
                    filePath: "ninebot-themes.json"
                )
                if let monoRes = try? await accelerator.fetchWithFailover(
                    candidates: monoCands,
                    expected: .json,
                    timeout: GitAccelerator.metadataTimeoutSeconds,
                    maxBytes: 128 * 1024
                ),
                   let subpaths = HotThemePackageParser.parseMonorepoIndex(from: ["ninebot-themes.json": monoRes.data]),
                   !subpaths.isEmpty
                {
                    if subpaths.count > 1 {
                        return .monorepoSelection(source: source, ref: ref, subpaths: subpaths)
                    } else if let only = subpaths.first {
                        let narrowed = try source.withSubpath(only)
                        if let pkg = try await trySparseThemeJsonDownload(source: narrowed, ref: ref) {
                            return .package(pkg)
                        }
                    }
                }
            }

            // A2. Try `theme.json` at subpath
            do {
                if let pkg = try await trySparseThemeJsonDownload(source: source, ref: ref) {
                    return .package(pkg)
                }
            } catch {
                lastError = error
            }

            // A3. Zero-config GitHub repo: try jsDelivr flat file-tree discovery
            if source.platform == .github,
               let treePaths = await accelerator.fetchJsDelivrFlatTree(owner: source.owner, repo: source.repo, ref: ref)
            {
                if let pkg = try await tryDownloadFromDiscoveredTree(
                    source: source,
                    ref: ref,
                    treePaths: treePaths
                ) {
                    return .package(pkg)
                }
            }
        }

        // Step B: Universal Archive ZIP fallback (supports zero-config Gitee/GitCode/AtomGit/GitHub repos)
        for ref in source.candidateRefs {
            let archiveCandidates = accelerator.buildArchiveCandidates(source: source, ref: ref)
            do {
                let archive = try await accelerator.fetchWithFailover(
                    candidates: archiveCandidates,
                    expected: .zip,
                    timeout: max(GitAccelerator.payloadTimeoutSeconds, 12.0),
                    maxBytes: HotThemeQuota.maxZipBytes
                )
                let files = try SafeZipExtractor.extractFiles(from: archive.data)
                if source.subpath.isEmpty,
                   let mono = HotThemePackageParser.parseMonorepoIndex(from: files),
                   mono.count > 1
                {
                    return .monorepoSelection(source: source, ref: ref, subpaths: mono)
                }
                return .package(DownloadedHotThemeFiles(
                    files: files,
                    sourceKind: .git,
                    sourceURL: source.canonicalRepoURL,
                    ownerSlug: source.ownerSlug,
                    subpath: source.subpath,
                    sourceRef: ref,
                    commitSha: nil,
                    overrideInstallId: nil,
                    usedNodeName: archive.displayName
                ))
            } catch {
                lastError = error
            }
        }

        throw lastError ?? ThemeRegistryError.missingThemeFiles(source.originalURL)
    }

    private func trySparseThemeJsonDownload(
        source: ParsedGitSource,
        ref: String
    ) async throws -> DownloadedHotThemeFiles? {
        let manifestRepoPath = GitRepoLocator.joinRepoPath(subpath: source.subpath, relativeFile: "theme.json")
        let manifestCands = accelerator.buildRawFileCandidates(
            source: source,
            ref: ref,
            filePath: manifestRepoPath
        )
        guard let fetchedManifest = try? await accelerator.fetchWithFailover(
            candidates: manifestCands,
            expected: .json,
            timeout: GitAccelerator.metadataTimeoutSeconds,
            maxBytes: 256 * 1024
        ) else {
            return nil
        }

        let declaredPaths = try parseDeclaredPaths(fromThemeJsonData: fetchedManifest.data)
        let declaredMirrors = parseMirrors(fromThemeJsonData: fetchedManifest.data)
        var files: [String: Data] = ["theme.json": fetchedManifest.data]
        var lastNode = fetchedManifest.displayName

        for rel in declaredPaths {
            let cleanRel = try GitRepoLocator.normalizeSubpath(rel)
            guard !cleanRel.isEmpty else { continue }
            let repoPath = GitRepoLocator.joinRepoPath(subpath: source.subpath, relativeFile: cleanRel)
            let cands = accelerator.buildRawFileCandidates(
                source: source,
                ref: ref,
                filePath: repoPath,
                mirrors: declaredMirrors
            )
            let res = try await accelerator.fetchWithFailover(
                candidates: cands,
                expected: expectedPayload(forPath: cleanRel),
                timeout: GitAccelerator.payloadTimeoutSeconds,
                maxBytes: max(HotThemeQuota.maxSingleImageBytes, HotThemeQuota.maxSwiftSourceBytes)
            )
            files[cleanRel] = res.data
            lastNode = res.displayName
        }

        return DownloadedHotThemeFiles(
            files: files,
            sourceKind: .git,
            sourceURL: source.canonicalRepoURL,
            ownerSlug: source.ownerSlug,
            subpath: "",
            originSubpath: source.subpath,
            sourceRef: ref,
            commitSha: nil,
            overrideInstallId: nil,
            usedNodeName: lastNode
        )
    }

    private func tryDownloadFromDiscoveredTree(
        source: ParsedGitSource,
        ref: String,
        treePaths: [String]
    ) async throws -> DownloadedHotThemeFiles? {
        let prefix = source.subpath.isEmpty ? "" : "\(source.subpath)/"
        var scoped: [String] = []
        for p in treePaths {
            if prefix.isEmpty {
                scoped.append(p)
            } else if p.hasPrefix(prefix) {
                scoped.append(String(p.dropFirst(prefix.count)))
            }
        }
        guard !scoped.isEmpty else { return nil }

        let swiftCandidates = scoped.filter { $0.lowercased().hasSuffix(".swift") }
        guard !swiftCandidates.isEmpty else { return nil }

        // Select root-most swift file + optional preview + assets images
        var toFetch: [String] = []
        if let preferred = swiftCandidates.sorted(by: { $0.split(separator: "/").count < $1.split(separator: "/").count }).first {
            toFetch.append(preferred)
        }
        for path in scoped {
            let lower = path.lowercased()
            let ext = URL(fileURLWithPath: lower).pathExtension
            guard HotThemeQuota.allowedImageExtensions.contains(ext) else { continue }
            if lower.hasPrefix("assets/") || lower.hasPrefix("preview.") {
                if !toFetch.contains(path) && toFetch.count < HotThemeQuota.maxFileCount {
                    toFetch.append(path)
                }
            }
        }

        var files: [String: Data] = [:]
        var lastNode = ""
        for rel in toFetch {
            let repoPath = GitRepoLocator.joinRepoPath(subpath: source.subpath, relativeFile: rel)
            let cands = accelerator.buildRawFileCandidates(source: source, ref: ref, filePath: repoPath)
            let res = try await accelerator.fetchWithFailover(
                candidates: cands,
                expected: expectedPayload(forPath: rel),
                timeout: GitAccelerator.payloadTimeoutSeconds,
                maxBytes: max(HotThemeQuota.maxSingleImageBytes, HotThemeQuota.maxSwiftSourceBytes)
            )
            files[rel] = res.data
            lastNode = res.displayName
        }

        guard !files.isEmpty else { return nil }
        return DownloadedHotThemeFiles(
            files: files,
            sourceKind: .git,
            sourceURL: source.canonicalRepoURL,
            ownerSlug: source.ownerSlug,
            subpath: "",
            originSubpath: source.subpath,
            sourceRef: ref,
            commitSha: nil,
            overrideInstallId: nil,
            usedNodeName: lastNode
        )
    }

    // MARK: - Version & Update Checking

    public static func isAppVersionCompatible(minAppVersion: String?, currentAppVersion: String) -> Bool {
        guard let minRaw = minAppVersion?.trimmingCharacters(in: .whitespacesAndNewlines),
              !minRaw.isEmpty,
              let required = AppSemanticVersion.parse(minRaw),
              let current = AppSemanticVersion.parse(currentAppVersion)
        else {
            return true
        }
        return current >= required
    }

    public static func availableUpdates(
        installed: [InstalledHotTheme],
        index: ThemeRegistryIndex
    ) -> [String: ThemeRegistryEntry] {
        var entryById: [String: ThemeRegistryEntry] = [:]
        for entry in index.themes {
            entryById[entry.installId] = entry
        }
        var updates: [String: ThemeRegistryEntry] = [:]
        for item in installed {
            guard let remote = entryById[item.installId] else { continue }
            if isRemoteEntryNewer(remote: remote, installed: item) {
                updates[item.installId] = remote
            }
        }
        return updates
    }

    public static func isRemoteEntryNewer(remote: ThemeRegistryEntry, installed: InstalledHotTheme) -> Bool {
        if let rVer = AppSemanticVersion.parse(remote.version),
           let lVer = AppSemanticVersion.parse(installed.manifest.version)
        {
            if rVer > lVer { return true }
            if rVer < lVer { return false }
        } else if remote.version != installed.manifest.version {
            return true
        }
        if let localSha = installed.commitSha, !localSha.isEmpty,
           !remote.commitSha.isEmpty, localSha != remote.commitSha
        {
            return true
        }
        if (installed.commitSha ?? "").isEmpty,
           let entryDigest = remote.files.first(where: { $0.path == remote.entryFile }),
           !entryDigest.sha256.isEmpty,
           !installed.sourceSha256.isEmpty,
           entryDigest.sha256.lowercased() != installed.sourceSha256.lowercased()
        {
            return true
        }
        return false
    }

    /// Unified startup update check across both Official Registry themes (1 batch index fetch)
    /// and standalone Direct-Git themes not listed in the official index.
    public func checkInstalledThemeUpdates(
        installed: [InstalledHotTheme],
        forceRefresh: Bool = true
    ) async -> [String: ThemeRegistryEntry] {
        let onlineInstalled = installed.filter { $0.sourceKind == .registry || $0.sourceKind == .git }
        guard !onlineInstalled.isEmpty else { return [:] }

        var updates: [String: ThemeRegistryEntry] = [:]
        var registryKnownIds = Set<String>()
        if let reg = try? await fetchRegistryIndex(forceRefresh: forceRefresh) {
            updates = Self.availableUpdates(installed: onlineInstalled, index: reg.index)
            registryKnownIds = Set(reg.index.themes.map(\.installId))
        }

        for item in onlineInstalled where item.sourceKind == .git && !registryKnownIds.contains(item.installId) {
            if let directUpdate = await checkDirectGitThemeUpdate(for: item) {
                updates[item.installId] = directUpdate
            }
        }
        return updates
    }

    private func checkDirectGitThemeUpdate(for item: InstalledHotTheme) async -> ThemeRegistryEntry? {
        guard let repoURL = item.sourceURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !repoURL.isEmpty,
              var source = try? GitRepoLocator.parse(repoURL)
        else { return nil }

        switch source.platform {
        case .github, .gitee, .gitcode, .atomgit:
            break
        case .directArchive, .directManifest:
            return nil
        }

        if let sub = item.sourceSubpath?.trimmingCharacters(in: .whitespacesAndNewlines), !sub.isEmpty {
            if let withSub = try? source.withSubpath(sub) {
                source = withSub
            }
        }
        let ref: String
        if let savedRef = item.sourceRef?.trimmingCharacters(in: .whitespacesAndNewlines), !savedRef.isEmpty {
            ref = savedRef
        } else {
            ref = source.ref ?? "main"
        }

        let mirrors = item.manifest.mirrors.compactMap { try? GitRepoLocator.parse($0) }
        let entryFile = item.manifest.entryFile
        guard !entryFile.isEmpty else { return nil }
        let entryRepoPath = GitRepoLocator.joinRepoPath(subpath: source.subpath, relativeFile: entryFile)
        let swiftCands = accelerator.buildRawFileCandidates(
            source: source,
            ref: ref,
            filePath: entryRepoPath,
            mirrors: mirrors,
            preferFreshBranchRead: true
        )
        guard let swiftRes = try? await accelerator.fetchWithFailover(
            candidates: swiftCands,
            expected: .swiftSource,
            timeout: GitAccelerator.metadataTimeoutSeconds,
            maxBytes: HotThemeQuota.maxSwiftSourceBytes
        ) else {
            return nil
        }

        let remoteSwiftSha = GitAccelerator.sha256Hex(swiftRes.data).lowercased()
        var remoteVersion = item.manifest.version

        let manifestRepoPath = GitRepoLocator.joinRepoPath(subpath: source.subpath, relativeFile: "theme.json")
        let manifestCands = accelerator.buildRawFileCandidates(
            source: source,
            ref: ref,
            filePath: manifestRepoPath,
            mirrors: mirrors,
            preferFreshBranchRead: true
        )
        if let manifestRes = try? await accelerator.fetchWithFailover(
            candidates: manifestCands,
            expected: .json,
            timeout: GitAccelerator.metadataTimeoutSeconds,
            maxBytes: 128 * 1024
        ),
           let obj = try? JSONSerialization.jsonObject(with: manifestRes.data) as? [String: Any],
           let v = (obj["version"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !v.isEmpty
        {
            remoteVersion = v
        } else if let swiftText = String(data: swiftRes.data, encoding: .utf8),
                  let kv = HotThemePackageParser.parseNinebotThemeHeader(from: swiftText),
                  let v = kv["version"]?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !v.isEmpty
        {
            remoteVersion = v
        }

        let isNewer: Bool
        if let rVer = AppSemanticVersion.parse(remoteVersion),
           let lVer = AppSemanticVersion.parse(item.manifest.version)
        {
            if rVer > lVer {
                isNewer = true
            } else if rVer < lVer {
                isNewer = false
            } else {
                isNewer = !item.sourceSha256.isEmpty && remoteSwiftSha != item.sourceSha256.lowercased()
            }
        } else {
            isNewer = (remoteVersion != item.manifest.version)
                || (!item.sourceSha256.isEmpty && remoteSwiftSha != item.sourceSha256.lowercased())
        }
        guard isNewer else { return nil }

        let m = item.manifest
        return ThemeRegistryEntry(
            installId: item.installId,
            id: m.id,
            name: m.name,
            shortTag: m.shortTag,
            subtitle: m.subtitle,
            description: m.description,
            author: m.author,
            authorUrl: m.authorUrl,
            license: m.license,
            version: remoteVersion,
            minAppVersion: m.minAppVersion,
            appearance: m.appearance,
            brands: m.brands,
            screens: m.screens,
            tags: m.tags,
            repo: source.canonicalRepoURL,
            subpath: source.subpath,
            mirrors: m.mirrors,
            ref: ref,
            commitSha: "",
            entryFile: m.entryFile,
            entry: m.entry,
            nitroEntry: m.nitroEntry,
            previewPath: nil,
            packageSizeBytes: swiftRes.data.count,
            capabilities: m.capabilities,
            files: []
        )
    }

    // MARK: - Private Helpers

    private func indexCacheURL() -> URL? {
        cacheDirectory?.appendingPathComponent("registry_index_cache.json")
    }

    private func parseDeclaredPaths(fromThemeJsonData data: Data) throws -> [String] {
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw HotThemePackageError.invalidManifest("theme.json 顶层必须为 JSON 对象")
        }
        var paths: [String] = []
        if let entryFile = (obj["entryFile"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !entryFile.isEmpty
        {
            paths.append(entryFile)
        }
        if let preview = (obj["preview"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !preview.isEmpty
        {
            paths.append(preview)
        }
        if let assets = obj["assets"] as? [String] {
            for asset in assets {
                let clean = asset.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty && !paths.contains(clean) {
                    paths.append(clean)
                }
            }
        }
        return paths
    }

    private func parseMirrors(fromThemeJsonData data: Data) -> [ParsedGitSource] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let mirrors = obj["mirrors"] as? [String]
        else { return [] }
        return mirrors.compactMap { try? GitRepoLocator.parse($0) }
    }

    private func expectedPayload(forPath path: String) -> GitExpectedPayload {
        let lower = path.lowercased()
        if lower.hasSuffix(".json") { return .json }
        if lower.hasSuffix(".swift") { return .swiftSource }
        if lower.hasSuffix(".zip") || lower.hasSuffix(".ndtheme") { return .zip }
        let ext = URL(fileURLWithPath: lower).pathExtension
        if HotThemeQuota.allowedImageExtensions.contains(ext) { return .image }
        return .any
    }
}
