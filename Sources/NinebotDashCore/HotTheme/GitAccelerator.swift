// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import CryptoKit
import Foundation

/// User-selectable domestic Git acceleration strategy.
public enum GitAccelerationMode: String, Codable, CaseIterable, Equatable, Sendable {
    case smartAuto = "smart_auto"
    case customProxy = "custom_proxy"
    case directOnly = "direct_only"

    public var displayName: String {
        switch self {
        case .smartAuto: return "智能加速（国内推荐）"
        case .customProxy: return "自定义代理优先"
        case .directOnly: return "直连 GitHub"
        }
    }

    public var subtitle: String {
        switch self {
        case .smartAuto: return "优先国内镜像与 jsDelivr / gh-proxy 节点池，自动熔断测速"
        case .customProxy: return "优先走你填写的代理前缀，失败后自动回落内置节点"
        case .directOnly: return "仅直连 GitHub 官方域名（适合海外或已开代理环境）"
        }
    }
}

/// Persisted Git acceleration & registry configuration.
public struct GitAccelerationConfig: Codable, Equatable, Sendable {
    public static let defaultRegistryRepo = "zyfzsi/NinebotDash-Themes"
    public static let defaultRegistryBranch = "registry-dist"
    public static let fallbackRegistryBranch = "main"

    public var mode: GitAccelerationMode
    public var customProxyURL: String
    public var registryRepo: String
    public var registryBranch: String

    public init(
        mode: GitAccelerationMode = .smartAuto,
        customProxyURL: String = "",
        registryRepo: String = GitAccelerationConfig.defaultRegistryRepo,
        registryBranch: String = GitAccelerationConfig.defaultRegistryBranch
    ) {
        self.mode = mode
        self.customProxyURL = customProxyURL
        self.registryRepo = registryRepo
        self.registryBranch = registryBranch
    }

    public var normalizedCustomProxy: String? {
        let trimmed = customProxyURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard trimmed.lowercased().hasPrefix("https://") || trimmed.lowercased().hasPrefix("http://127.0.0.1") || trimmed.lowercased().hasPrefix("http://localhost") else {
            return nil
        }
        return trimmed
    }
}

/// Expected payload format used to reject HTML captive portals / CDN error pages masquerading as HTTP 200.
public enum GitExpectedPayload: Equatable, Sendable {
    case json
    case swiftSource
    case image
    case zip
    case any

    public func validate(_ data: Data) -> Bool {
        guard !data.isEmpty else { return false }
        if self == .any { return true }

        let headBytes = data.prefix(256)
        let headString = String(decoding: headBytes, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        let looksLikeHTML = headString.hasPrefix("<!doctype html")
            || headString.hasPrefix("<html")
            || headString.hasPrefix("<head")
            || headString.hasPrefix("<body")

        switch self {
        case .any:
            return true
        case .json:
            if looksLikeHTML { return false }
            return headString.hasPrefix("{") || headString.hasPrefix("[")
        case .swiftSource:
            if looksLikeHTML { return false }
            return String(data: data, encoding: .utf8) != nil
        case .image:
            if looksLikeHTML { return false }
            return ImageHeaderInspector.inspect(data) != nil
        case .zip:
            if data.count < 4 { return false }
            let b0 = data[data.startIndex]
            let b1 = data[data.index(data.startIndex, offsetBy: 1)]
            let b2 = data[data.index(data.startIndex, offsetBy: 2)]
            let b3 = data[data.index(data.startIndex, offsetBy: 3)]
            return b0 == 0x50 && b1 == 0x4B && ((b2 == 0x03 && b3 == 0x04) || (b2 == 0x05 && b3 == 0x06))
        }
    }
}

public struct GitAccelerationCandidate: Equatable, Sendable {
    public let nodeId: String
    public let displayName: String
    public let priorityTier: Int
    public let url: URL

    public init(nodeId: String, displayName: String, priorityTier: Int, url: URL) {
        self.nodeId = nodeId
        self.displayName = displayName
        self.priorityTier = priorityTier
        self.url = url
    }
}

public struct GitFetchResult: Equatable, Sendable {
    public let data: Data
    public let usedURL: URL
    public let nodeId: String
    public let displayName: String
    public let latencyMs: Double
}

public struct AccelerationNodeProbeResult: Equatable, Sendable, Identifiable {
    public var id: String { nodeId }
    public let nodeId: String
    public let displayName: String
    public let reachable: Bool
    public let latencyMs: Double?
    public let detail: String

    public init(nodeId: String, displayName: String, reachable: Bool, latencyMs: Double?, detail: String) {
        self.nodeId = nodeId
        self.displayName = displayName
        self.reachable = reachable
        self.latencyMs = latencyMs
        self.detail = detail
    }
}

public enum GitAcceleratorError: LocalizedError, Equatable, Sendable {
    case noCandidates
    case allCandidatesFailed(String)
    case payloadTooLarge(actual: Int, limit: Int)
    case hashMismatch(expected: String, actual: String)

    public var errorDescription: String? {
        switch self {
        case .noCandidates:
            return "未生成有效的下载地址"
        case .allCandidatesFailed(let summary):
            return "所有加速节点均拉取失败：\(summary)"
        case .payloadTooLarge(let actual, let limit):
            return "下载文件超出大小上限（\(actual / 1024) KB > \(limit / 1024) KB）"
        case .hashMismatch(let expected, let actual):
            return "文件 SHA-256 校验失败（期望 \(expected.prefix(12))…，实际 \(actual.prefix(12))…）"
        }
    }
}

/// Thread-safe health, EWMA latency, and 10-minute cooldown tracker for Git acceleration nodes.
public final class MirrorHealthTracker: @unchecked Sendable {
    public struct NodeStats: Equatable, Sendable {
        public var ewmaLatencyMs: Double
        public var consecutiveFailures: Int
        public var cooldownUntilEpochSec: Double
    }

    private let lock = NSLock()
    private var stats: [String: NodeStats] = [:]
    private let cooldownSeconds: Double
    private let nowProvider: @Sendable () -> Double

    public init(
        cooldownSeconds: Double = 600.0,
        nowProvider: @escaping @Sendable () -> Double = { Date().timeIntervalSince1970 }
    ) {
        self.cooldownSeconds = cooldownSeconds
        self.nowProvider = nowProvider
    }

    public func recordSuccess(nodeId: String, latencyMs: Double) {
        lock.withLock {
            let clamped = max(1.0, latencyMs)
            if var existing = stats[nodeId] {
                existing.ewmaLatencyMs = existing.ewmaLatencyMs * 0.7 + clamped * 0.3
                existing.consecutiveFailures = 0
                existing.cooldownUntilEpochSec = 0
                stats[nodeId] = existing
            } else {
                stats[nodeId] = NodeStats(
                    ewmaLatencyMs: clamped,
                    consecutiveFailures: 0,
                    cooldownUntilEpochSec: 0
                )
            }
        }
    }

    public func recordFailure(nodeId: String) {
        let now = nowProvider()
        lock.withLock {
            var existing = stats[nodeId] ?? NodeStats(
                ewmaLatencyMs: 5000.0,
                consecutiveFailures: 0,
                cooldownUntilEpochSec: 0
            )
            existing.consecutiveFailures += 1
            existing.cooldownUntilEpochSec = now + cooldownSeconds
            stats[nodeId] = existing
        }
    }

    public func isInCooldown(nodeId: String) -> Bool {
        let now = nowProvider()
        return lock.withLock {
            guard let s = stats[nodeId] else { return false }
            return s.cooldownUntilEpochSec > now
        }
    }

    public func stats(for nodeId: String) -> NodeStats? {
        lock.withLock { stats[nodeId] }
    }

    public func reset() {
        lock.withLock { stats.removeAll() }
    }

    /// Orders candidates by health (non-cooled-down first), then priority tier, then EWMA latency.
    public func order(_ candidates: [GitAccelerationCandidate]) -> [GitAccelerationCandidate] {
        let now = nowProvider()
        let snapshot = lock.withLock { stats }
        return candidates.enumerated().sorted { lhs, rhs in
            let lStat = snapshot[lhs.element.nodeId]
            let rStat = snapshot[rhs.element.nodeId]
            let lCool = (lStat?.cooldownUntilEpochSec ?? 0) > now
            let rCool = (rStat?.cooldownUntilEpochSec ?? 0) > now
            if lCool != rCool { return !lCool }
            if lhs.element.priorityTier != rhs.element.priorityTier {
                return lhs.element.priorityTier < rhs.element.priorityTier
            }
            if let lLat = lStat?.ewmaLatencyMs, let rLat = rStat?.ewmaLatencyMs, abs(lLat - rLat) > 1.0 {
                return lLat < rLat
            }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }
}

/// Pluggable async HTTP transport returning `(data, httpStatusCode)` for deterministic unit testing.
public typealias GitDataTransport = @Sendable (URL, TimeInterval) async throws -> (Data, Int)

/// Mainland-China friendly Git raw/CDN/archive downloader with multi-source failover,
/// HTML hijack filtering, EWMA latency sorting, and optional SHA-256 verification.
public final class GitAccelerator: @unchecked Sendable {
    public static let jsDelivrDomains: [(id: String, name: String, domain: String)] = [
        ("jsdelivr_cdn", "jsDelivr CDN", "cdn.jsdelivr.net"),
        ("jsdelivr_fastly", "jsDelivr Fastly", "fastly.jsdelivr.net"),
        ("jsdelivr_cf", "jsDelivr CF", "testingcf.jsdelivr.net"),
    ]

    public static let ghProxyNodes: [(id: String, name: String, prefix: String)] = [
        ("gh_proxy_com", "gh-proxy.com", "https://gh-proxy.com/"),
        ("ghfast_top", "ghfast.top", "https://ghfast.top/"),
        ("gh_proxy_org", "gh-proxy.org", "https://gh-proxy.org/"),
    ]

    public static let metadataTimeoutSeconds: TimeInterval = 3.5
    public static let payloadTimeoutSeconds: TimeInterval = 8.0

    private let lock = NSLock()
    private var _config: GitAccelerationConfig
    public let healthTracker: MirrorHealthTracker
    private let transport: GitDataTransport

    public var config: GitAccelerationConfig {
        get { lock.withLock { _config } }
        set { lock.withLock { _config = newValue } }
    }

    public init(
        config: GitAccelerationConfig = GitAccelerationConfig(),
        healthTracker: MirrorHealthTracker = MirrorHealthTracker(),
        transport: GitDataTransport? = nil
    ) {
        self._config = config
        self.healthTracker = healthTracker
        self.transport = transport ?? GitAccelerator.defaultTransport
    }

    public static let defaultTransport: GitDataTransport = { url, timeout in
        let sessionConfig = URLSessionConfiguration.ephemeral
        sessionConfig.timeoutIntervalForRequest = timeout
        sessionConfig.timeoutIntervalForResource = max(timeout * 2.0, timeout + 4.0)
        sessionConfig.requestCachePolicy = .reloadIgnoringLocalCacheData
        sessionConfig.httpAdditionalHeaders = [
            "User-Agent": "NinebotDash/HotTheme",
            "Accept": "*/*",
        ]
        let session = URLSession(configuration: sessionConfig)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.setValue("NinebotDash/HotTheme", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        return (data, status)
    }

    /// Rewrites a target URL through a user-configured or built-in proxy prefix/template.
    public static func applyProxy(template: String, targetURL: URL) -> URL? {
        let trimmed = template.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let target = targetURL.absoluteString
        let combined: String
        if trimmed.contains("{url}") {
            combined = trimmed.replacingOccurrences(of: "{url}", with: target)
        } else if trimmed.hasSuffix("/") {
            combined = trimmed + target
        } else {
            combined = trimmed + "/" + target
        }
        return URL(string: combined)
    }

    public static func isImmutableCommitSha(_ ref: String) -> Bool {
        let trimmed = ref.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count == 40 else { return false }
        for b in trimmed.utf8 {
            let isHex = (b >= 48 && b <= 57) || (b >= 65 && b <= 70) || (b >= 97 && b <= 102)
            if !isHex { return false }
        }
        return true
    }

    public func buildRawFileCandidates(
        source: ParsedGitSource,
        ref: String,
        filePath: String,
        mirrors: [ParsedGitSource] = [],
        preferFreshBranchRead: Bool = false
    ) -> [GitAccelerationCandidate] {
        let cfg = config
        var list: [GitAccelerationCandidate] = []
        var seenURLs = Set<String>()

        func append(_ nodeId: String, _ displayName: String, tier: Int, url: URL?) {
            guard let url else { return }
            if seenURLs.insert(url.absoluteString).inserted {
                list.append(GitAccelerationCandidate(
                    nodeId: nodeId,
                    displayName: displayName,
                    priorityTier: tier,
                    url: url
                ))
            }
        }

        // 1. Domestic source directly
        if source.platform.isDomesticDirect {
            append(
                "domestic_\(source.platform.rawValue)",
                "\(source.platform.displayName) 直连",
                tier: 0,
                url: GitRepoLocator.rawFileURL(
                    platform: source.platform,
                    owner: source.owner,
                    repo: source.repo,
                    ref: ref,
                    filePath: filePath
                )
            )
            return list
        }

        // 2. Domestic mirrors first (except in strict directOnly mode)
        if cfg.mode != .directOnly {
            for mirror in mirrors where mirror.platform.isDomesticDirect {
                let mirrorRef = mirror.ref ?? ref
                let mirrorPath = mirror.subpath.isEmpty ? filePath : filePath
                append(
                    "mirror_\(mirror.platform.rawValue)_\(mirror.owner)",
                    "\(mirror.platform.displayName) 镜像",
                    tier: 0,
                    url: GitRepoLocator.rawFileURL(
                        platform: mirror.platform,
                        owner: mirror.owner,
                        repo: mirror.repo,
                        ref: mirrorRef,
                        filePath: mirrorPath
                    )
                )
            }
        }

        guard source.platform == .github else { return list }
        let githubRaw = GitRepoLocator.rawFileURL(
            platform: .github,
            owner: source.owner,
            repo: source.repo,
            ref: ref,
            filePath: filePath
        )

        if cfg.mode == .directOnly {
            append("github_direct", "GitHub 直连", tier: 0, url: githubRaw)
            return list
        }

        let useFreshBranchOrder = preferFreshBranchRead && !Self.isImmutableCommitSha(ref)

        // 3. Custom proxy
        if let customProxy = cfg.normalizedCustomProxy, let raw = githubRaw {
            let customTier = (cfg.mode == .customProxy || useFreshBranchOrder) ? 1 : 2
            append(
                "custom_proxy",
                "自定义代理",
                tier: customTier,
                url: Self.applyProxy(template: customProxy, targetURL: raw)
            )
        }

        if useFreshBranchOrder {
            // Mutable branch read (e.g. `registry-dist` index or `@main` update check):
            // prefer gh-proxy & GitHub raw before jsDelivr `@branch` (which caches up to 12h),
            // while keeping jsDelivr as a domestic fallback if proxies/direct fail.
            if let raw = githubRaw {
                for node in Self.ghProxyNodes {
                    append(
                        node.id,
                        node.name,
                        tier: 2,
                        url: Self.applyProxy(template: node.prefix, targetURL: raw)
                    )
                }
            }
            append("github_direct", "GitHub 直连", tier: 3, url: githubRaw)
            for node in Self.jsDelivrDomains {
                append(
                    node.id,
                    node.name,
                    tier: 4,
                    url: GitRepoLocator.jsDelivrFileURL(
                        domain: node.domain,
                        owner: source.owner,
                        repo: source.repo,
                        ref: ref,
                        filePath: filePath
                    )
                )
            }
        } else {
            // 4. jsDelivr multi-domain pool
            let cdnTier = (cfg.mode == .customProxy) ? 2 : 1
            for node in Self.jsDelivrDomains {
                append(
                    node.id,
                    node.name,
                    tier: cdnTier,
                    url: GitRepoLocator.jsDelivrFileURL(
                        domain: node.domain,
                        owner: source.owner,
                        repo: source.repo,
                        ref: ref,
                        filePath: filePath
                    )
                )
            }

            // 5. Built-in gh-proxy pool
            if let raw = githubRaw {
                for node in Self.ghProxyNodes {
                    append(
                        node.id,
                        node.name,
                        tier: 3,
                        url: Self.applyProxy(template: node.prefix, targetURL: raw)
                    )
                }
            }

            // 6. Direct GitHub fallback
            append("github_direct", "GitHub 直连", tier: 4, url: githubRaw)
        }
        return list
    }

    public func buildArchiveCandidates(
        source: ParsedGitSource,
        ref: String,
        mirrors: [ParsedGitSource] = []
    ) -> [GitAccelerationCandidate] {
        let cfg = config
        var list: [GitAccelerationCandidate] = []
        var seenURLs = Set<String>()

        func append(_ nodeId: String, _ displayName: String, tier: Int, url: URL?) {
            guard let url else { return }
            if seenURLs.insert(url.absoluteString).inserted {
                list.append(GitAccelerationCandidate(
                    nodeId: nodeId,
                    displayName: displayName,
                    priorityTier: tier,
                    url: url
                ))
            }
        }

        if source.platform == .directArchive {
            append("direct_archive", "ZIP 直链", tier: 0, url: URL(string: source.originalURL))
            return list
        }

        if source.platform.isDomesticDirect {
            append(
                "domestic_archive_\(source.platform.rawValue)",
                "\(source.platform.displayName) 归档直连",
                tier: 0,
                url: GitRepoLocator.archiveZipURL(platform: source.platform, owner: source.owner, repo: source.repo, ref: ref)
            )
            return list
        }

        if cfg.mode != .directOnly {
            for mirror in mirrors where mirror.platform.isDomesticDirect {
                append(
                    "mirror_archive_\(mirror.platform.rawValue)",
                    "\(mirror.platform.displayName) 镜像归档",
                    tier: 0,
                    url: GitRepoLocator.archiveZipURL(
                        platform: mirror.platform,
                        owner: mirror.owner,
                        repo: mirror.repo,
                        ref: mirror.ref ?? ref
                    )
                )
            }
        }

        guard source.platform == .github else { return list }
        let githubArchive = GitRepoLocator.archiveZipURL(platform: .github, owner: source.owner, repo: source.repo, ref: ref)

        if cfg.mode == .directOnly {
            append("github_direct", "GitHub 直连", tier: 0, url: githubArchive)
            return list
        }

        if let customProxy = cfg.normalizedCustomProxy, let raw = githubArchive {
            append("custom_proxy", "自定义代理", tier: 1, url: Self.applyProxy(template: customProxy, targetURL: raw))
        }

        if let raw = githubArchive {
            for node in Self.ghProxyNodes {
                append(node.id, node.name, tier: 2, url: Self.applyProxy(template: node.prefix, targetURL: raw))
            }
        }

        append("github_direct", "GitHub 直连", tier: 3, url: githubArchive)
        return list
    }

    public func fetchWithFailover(
        candidates: [GitAccelerationCandidate],
        expected: GitExpectedPayload,
        expectedSha256: String? = nil,
        timeout: TimeInterval = GitAccelerator.payloadTimeoutSeconds,
        maxBytes: Int = HotThemeQuota.maxZipBytes
    ) async throws -> GitFetchResult {
        let ordered = healthTracker.order(candidates)
        guard !ordered.isEmpty else {
            throw GitAcceleratorError.noCandidates
        }

        let normalizedExpectedHash = expectedSha256?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var errors: [String] = []

        for candidate in ordered {
            let start = Date()
            do {
                let (data, status) = try await transport(candidate.url, timeout)
                let elapsedMs = Date().timeIntervalSince(start) * 1000.0

                guard (200..<300).contains(status) else {
                    healthTracker.recordFailure(nodeId: candidate.nodeId)
                    errors.append("\(candidate.displayName)(HTTP \(status))")
                    continue
                }
                if data.count > maxBytes {
                    healthTracker.recordFailure(nodeId: candidate.nodeId)
                    errors.append("\(candidate.displayName)(超出大小上限)")
                    continue
                }
                guard expected.validate(data) else {
                    healthTracker.recordFailure(nodeId: candidate.nodeId)
                    errors.append("\(candidate.displayName)(内容校验失败/疑似劫持页)")
                    continue
                }
                if let expectedHash = normalizedExpectedHash, !expectedHash.isEmpty {
                    let actualHash = Self.sha256Hex(data)
                    guard actualHash == expectedHash else {
                        healthTracker.recordFailure(nodeId: candidate.nodeId)
                        errors.append("\(candidate.displayName)(SHA-256不匹配)")
                        continue
                    }
                }

                healthTracker.recordSuccess(nodeId: candidate.nodeId, latencyMs: elapsedMs)
                return GitFetchResult(
                    data: data,
                    usedURL: candidate.url,
                    nodeId: candidate.nodeId,
                    displayName: candidate.displayName,
                    latencyMs: elapsedMs
                )
            } catch {
                healthTracker.recordFailure(nodeId: candidate.nodeId)
                errors.append("\(candidate.displayName)(\(error.localizedDescription))")
            }
        }

        throw GitAcceleratorError.allCandidatesFailed(errors.prefix(4).joined(separator: "; "))
    }

    /// Queries `data.jsdelivr.com` flat file-tree API to discover files in a zero-config GitHub repo
    /// without needing to download the entire repository ZIP.
    public func fetchJsDelivrFlatTree(owner: String, repo: String, ref: String) async -> [String]? {
        guard config.mode != .directOnly else { return nil }
        guard let url = GitRepoLocator.jsDelivrFlatTreeURL(owner: owner, repo: repo, ref: ref) else {
            return nil
        }
        do {
            let (data, status) = try await transport(url, Self.metadataTimeoutSeconds)
            guard (200..<300).contains(status), GitExpectedPayload.json.validate(data) else {
                return nil
            }
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let files = root["files"] as? [[String: Any]]
            else {
                return nil
            }
            var paths: [String] = []
            for item in files {
                if let name = item["name"] as? String {
                    let clean = name.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                    if !clean.isEmpty {
                        paths.append(clean)
                    }
                }
            }
            return paths.isEmpty ? nil : paths
        } catch {
            return nil
        }
    }

    /// Probes all built-in acceleration nodes (plus user custom proxy if configured) for UI diagnostics.
    public func probeAccelerationNodes() async -> [AccelerationNodeProbeResult] {
        let cfg = config
        let probeSource = (try? GitRepoLocator.parse(cfg.registryRepo))
            ?? ParsedGitSource(
                platform: .github,
                owner: "zyfzsi",
                repo: "NinebotDash-Themes",
                ref: cfg.registryBranch,
                subpath: "",
                originalURL: cfg.registryRepo,
                canonicalRepoURL: "https://github.com/zyfzsi/NinebotDash-Themes"
            )
        let probePath = "dist/index.v1.json"
        let probeRef = probeSource.ref ?? cfg.registryBranch
        let rawTarget = GitRepoLocator.rawFileURL(
            platform: .github,
            owner: probeSource.owner,
            repo: probeSource.repo,
            ref: probeRef,
            filePath: probePath
        )

        var probeTargets: [(id: String, name: String, url: URL)] = []
        if let custom = cfg.normalizedCustomProxy, let rawTarget, let url = Self.applyProxy(template: custom, targetURL: rawTarget) {
            probeTargets.append(("custom_proxy", "自定义代理", url))
        }
        for node in Self.jsDelivrDomains {
            if let url = GitRepoLocator.jsDelivrFileURL(domain: node.domain, owner: probeSource.owner, repo: probeSource.repo, ref: probeRef, filePath: probePath) {
                probeTargets.append((node.id, node.name, url))
            }
        }
        if let rawTarget {
            for node in Self.ghProxyNodes {
                if let url = Self.applyProxy(template: node.prefix, targetURL: rawTarget) {
                    probeTargets.append((node.id, node.name, url))
                }
            }
            probeTargets.append(("github_direct", "GitHub 直连", rawTarget))
        }

        var results: [AccelerationNodeProbeResult] = []
        for target in probeTargets {
            let start = Date()
            do {
                let (_, status) = try await transport(target.url, Self.metadataTimeoutSeconds)
                let ms = Date().timeIntervalSince(start) * 1000.0
                // Both 200 (index live) and 404 (repo unreachable/empty yet, host reachable!) show TCP+TLS reachability;
                // distinguish 200 vs 404 clearly in detail.
                if (200..<300).contains(status) {
                    healthTracker.recordSuccess(nodeId: target.id, latencyMs: ms)
                    results.append(AccelerationNodeProbeResult(
                        nodeId: target.id,
                        displayName: target.name,
                        reachable: true,
                        latencyMs: ms,
                        detail: "\(Int(ms.rounded())) ms"
                    ))
                } else if status == 404 {
                    healthTracker.recordSuccess(nodeId: target.id, latencyMs: ms)
                    results.append(AccelerationNodeProbeResult(
                        nodeId: target.id,
                        displayName: target.name,
                        reachable: true,
                        latencyMs: ms,
                        detail: "\(Int(ms.rounded())) ms（节点可达）"
                    ))
                } else {
                    healthTracker.recordFailure(nodeId: target.id)
                    results.append(AccelerationNodeProbeResult(
                        nodeId: target.id,
                        displayName: target.name,
                        reachable: false,
                        latencyMs: nil,
                        detail: "HTTP \(status)"
                    ))
                }
            } catch {
                healthTracker.recordFailure(nodeId: target.id)
                results.append(AccelerationNodeProbeResult(
                    nodeId: target.id,
                    displayName: target.name,
                    reachable: false,
                    latencyMs: nil,
                    detail: "超时/不可达"
                ))
            }
        }
        return results
    }

    public static func sha256Hex(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
