// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Parsed semantic version (e.g. `v1.3.5`, `v1.6.7.1`, `1.3.1-beta.5`) with SemVer 2.0 + 4-part ordering.
public struct AppSemanticVersion: Equatable, Comparable, Hashable, Sendable {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let revision: Int
    public let prereleaseIdentifiers: [String]

    public var isPrerelease: Bool {
        !prereleaseIdentifiers.isEmpty
    }

    public var coreString: String {
        revision > 0 ? "\(major).\(minor).\(patch).\(revision)" : "\(major).\(minor).\(patch)"
    }

    public var normalizedTag: String {
        if prereleaseIdentifiers.isEmpty {
            return "v\(coreString)"
        }
        return "v\(coreString)-\(prereleaseIdentifiers.joined(separator: "."))"
    }

    public init(major: Int, minor: Int, patch: Int, revision: Int = 0, prereleaseIdentifiers: [String] = []) {
        self.major = max(0, major)
        self.minor = max(0, minor)
        self.patch = max(0, patch)
        self.revision = max(0, revision)
        self.prereleaseIdentifiers = prereleaseIdentifiers
    }

    /// Parses strings like `"v1.3.5"`, `"1.6.7.1"`, `"1.3"`, `"v1.3.1-beta.5"`, `"1.3.5+14"`.
    /// Requires at least `major.minor` numeric parts so HTTP codes like `"404"` are rejected.
    public static func parse(_ raw: String) -> AppSemanticVersion? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("v") || s.hasPrefix("V") {
            s.removeFirst()
        }
        if let plusIdx = s.firstIndex(of: "+") {
            s = String(s[..<plusIdx])
        }
        guard !s.isEmpty else { return nil }

        let corePart: String
        let prereleasePart: String?
        if let dashIdx = s.firstIndex(of: "-") {
            corePart = String(s[..<dashIdx])
            let tail = String(s[s.index(after: dashIdx)...])
            prereleasePart = tail.isEmpty ? nil : tail
        } else {
            corePart = s
            prereleasePart = nil
        }

        let numTokens = corePart.split(separator: ".", omittingEmptySubsequences: false)
        guard numTokens.count >= 2, numTokens.count <= 4 else { return nil }
        var nums: [Int] = []
        nums.reserveCapacity(numTokens.count)
        for token in numTokens {
            guard !token.isEmpty, token.allSatisfy({ $0.isASCII && $0.isNumber }), let val = Int(token) else {
                return nil
            }
            nums.append(val)
        }

        var preIDs: [String] = []
        if let pre = prereleasePart {
            let parts = pre.split(separator: ".", omittingEmptySubsequences: false)
            guard !parts.isEmpty else { return nil }
            for p in parts {
                guard !p.isEmpty, p.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else {
                    return nil
                }
                preIDs.append(String(p))
            }
        }

        return AppSemanticVersion(
            major: nums[0],
            minor: nums[1],
            patch: nums.count >= 3 ? nums[2] : 0,
            revision: nums.count >= 4 ? nums[3] : 0,
            prereleaseIdentifiers: preIDs
        )
    }

    public static func < (lhs: AppSemanticVersion, rhs: AppSemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }
        if lhs.revision != rhs.revision { return lhs.revision < rhs.revision }

        if lhs.prereleaseIdentifiers.isEmpty && rhs.prereleaseIdentifiers.isEmpty {
            return false
        }
        // Stable version is always greater than prerelease of same core version.
        if lhs.prereleaseIdentifiers.isEmpty { return false }
        if rhs.prereleaseIdentifiers.isEmpty { return true }

        let count = min(lhs.prereleaseIdentifiers.count, rhs.prereleaseIdentifiers.count)
        for idx in 0..<count {
            let a = lhs.prereleaseIdentifiers[idx]
            let b = rhs.prereleaseIdentifiers[idx]
            if a == b { continue }
            let aNum = Int(a)
            let bNum = Int(b)
            switch (aNum, bNum) {
            case let (x?, y?):
                if x != y { return x < y }
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            case (nil, nil):
                let cmp = a.localizedCaseInsensitiveCompare(b)
                if cmp != .orderedSame { return cmp == .orderedAscending }
            }
        }
        return lhs.prereleaseIdentifiers.count < rhs.prereleaseIdentifiers.count
    }
}

public struct AppReleaseInfo: Equatable, Sendable {
    public let version: AppSemanticVersion
    public let tagName: String
    public let title: String
    public let releaseURL: String
    public let sourceName: String

    public init(
        version: AppSemanticVersion,
        tagName: String,
        title: String,
        releaseURL: String,
        sourceName: String
    ) {
        self.version = version
        self.tagName = tagName
        self.title = title
        self.releaseURL = releaseURL
        self.sourceName = sourceName
    }
}

public struct AppUpdateCheckResult: Equatable, Sendable {
    public let currentVersion: String
    public let latestRelease: AppReleaseInfo?
    public let isUpdateAvailable: Bool
    public let errorSummary: String?

    public init(
        currentVersion: String,
        latestRelease: AppReleaseInfo?,
        isUpdateAvailable: Bool,
        errorSummary: String? = nil
    ) {
        self.currentVersion = currentVersion
        self.latestRelease = latestRelease
        self.isUpdateAvailable = isUpdateAvailable
        self.errorSummary = errorSummary
    }
}

/// Checks the latest published NinebotDash release on GitHub (`zyfzsi/NinebotDash`)
/// using a mainland-China-friendly CDN/proxy fallback chain before direct GitHub endpoints.
/// Never downloads binaries automatically — only resolves metadata and a pinned GitHub Releases URL.
public enum AppUpdateChecker {
    public static let publicRepoSlug = "zyfzsi/NinebotDash"
    public static let officialReleasesPrefix = "https://github.com/zyfzsi/NinebotDash/releases"
    public static let defaultReleasesPageURL = "https://github.com/zyfzsi/NinebotDash/releases/latest"

    public enum SourceKind: Sendable {
        case jsDelivr
        case githubAtom
        case shieldsJSON
        case githubReleaseJSON
    }

    public struct Endpoint: Sendable {
        public let name: String
        public let url: String
        public let kind: SourceKind

        public init(name: String, url: String, kind: SourceKind) {
            self.name = name
            self.url = url
            self.kind = kind
        }
    }

    /// Ordered for reliable mainland China access without GitHub API IP rate limits,
    /// gracefully falling back to official GitHub endpoints.
    public static let defaultEndpoints: [Endpoint] = [
        Endpoint(
            name: "jsDelivr",
            url: "https://data.jsdelivr.com/v1/packages/gh/\(publicRepoSlug)",
            kind: .jsDelivr
        ),
        Endpoint(
            name: "gh-proxy.com",
            url: "https://gh-proxy.com/https://github.com/\(publicRepoSlug)/releases.atom",
            kind: .githubAtom
        ),
        Endpoint(
            name: "gh-proxy.org",
            url: "https://gh-proxy.org/https://github.com/\(publicRepoSlug)/releases.atom",
            kind: .githubAtom
        ),
        Endpoint(
            name: "Shields.io",
            url: "https://img.shields.io/github/v/release/\(publicRepoSlug).json",
            kind: .shieldsJSON
        ),
        Endpoint(
            name: "GitHub API",
            url: "https://api.github.com/repos/\(publicRepoSlug)/releases/latest",
            kind: .githubReleaseJSON
        ),
        Endpoint(
            name: "GitHub Atom",
            url: "https://github.com/\(publicRepoSlug)/releases.atom",
            kind: .githubAtom
        )
    ]

    /// Pins any parsed download URL strictly to our official GitHub Releases namespace
    /// so third-party mirror proxies can never redirect the user to untrusted domains.
    public static func sanitizedReleaseURL(_ candidate: String?) -> String {
        guard let raw = candidate?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              raw.hasPrefix(officialReleasesPrefix),
              !raw.contains(where: { $0.isWhitespace || $0 == "\"" || $0 == "'" || $0 == "<" || $0 == ">" }),
              URL(string: raw) != nil else {
            return defaultReleasesPageURL
        }
        return raw
    }

    public static func isNewer(remote: AppSemanticVersion, thanCurrent currentRaw: String) -> Bool {
        guard let current = AppSemanticVersion.parse(currentRaw) else {
            return false
        }
        return remote > current
    }

    public static func parseResponse(
        data: Data,
        kind: SourceKind,
        allowPrerelease: Bool,
        sourceName: String
    ) -> AppReleaseInfo? {
        switch kind {
        case .jsDelivr:
            return parseJsDelivrVersions(data: data, allowPrerelease: allowPrerelease, sourceName: sourceName)
        case .githubAtom:
            guard let text = String(data: data, encoding: .utf8) else { return nil }
            return parseGitHubReleasesAtom(xmlText: text, allowPrerelease: allowPrerelease, sourceName: sourceName)
        case .shieldsJSON:
            return parseShieldsReleaseJSON(data: data, allowPrerelease: allowPrerelease, sourceName: sourceName)
        case .githubReleaseJSON:
            return parseGitHubLatestReleaseJSON(data: data, allowPrerelease: allowPrerelease, sourceName: sourceName)
        }
    }

    public static func parseJsDelivrVersions(
        data: Data,
        allowPrerelease: Bool,
        sourceName: String = "jsDelivr"
    ) -> AppReleaseInfo? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let versionItems = root["versions"] as? [[String: Any]] else {
            return nil
        }

        var bestStable: AppSemanticVersion?
        var bestAny: AppSemanticVersion?

        for item in versionItems {
            guard let rawVer = item["version"] as? String,
                  let semver = AppSemanticVersion.parse(rawVer) else { continue }
            if bestAny == nil || semver > bestAny! {
                bestAny = semver
            }
            if !semver.isPrerelease && (bestStable == nil || semver > bestStable!) {
                bestStable = semver
            }
        }

        guard let chosen = allowPrerelease ? bestAny : (bestStable ?? bestAny) else {
            return nil
        }
        let tag = chosen.normalizedTag
        return AppReleaseInfo(
            version: chosen,
            tagName: tag,
            title: "NinebotDash \(tag)",
            releaseURL: defaultReleasesPageURL,
            sourceName: sourceName
        )
    }

    public static func parseShieldsReleaseJSON(
        data: Data,
        allowPrerelease: Bool,
        sourceName: String = "Shields.io"
    ) -> AppReleaseInfo? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let rawTag = (root["value"] as? String) ?? (root["message"] as? String)
        guard let tagText = rawTag?.trimmingCharacters(in: .whitespacesAndNewlines),
              let semver = AppSemanticVersion.parse(tagText) else {
            return nil
        }
        if semver.isPrerelease && !allowPrerelease {
            return nil
        }
        let normalizedTag = tagText.hasPrefix("v") || tagText.hasPrefix("V") ? tagText : semver.normalizedTag
        return AppReleaseInfo(
            version: semver,
            tagName: normalizedTag,
            title: "NinebotDash \(normalizedTag)",
            releaseURL: defaultReleasesPageURL,
            sourceName: sourceName
        )
    }

    public static func parseGitHubLatestReleaseJSON(
        data: Data,
        allowPrerelease: Bool,
        sourceName: String = "GitHub API"
    ) -> AppReleaseInfo? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        if (root["draft"] as? Bool) == true {
            return nil
        }
        if (root["prerelease"] as? Bool) == true && !allowPrerelease {
            return nil
        }
        guard let rawTag = root["tag_name"] as? String,
              let semver = AppSemanticVersion.parse(rawTag) else {
            return nil
        }
        if semver.isPrerelease && !allowPrerelease {
            return nil
        }
        let title = (root["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveTitle = (title?.isEmpty == false) ? title! : "NinebotDash \(rawTag)"
        let url = sanitizedReleaseURL(root["html_url"] as? String)
        return AppReleaseInfo(
            version: semver,
            tagName: rawTag.trimmingCharacters(in: .whitespacesAndNewlines),
            title: effectiveTitle,
            releaseURL: url,
            sourceName: sourceName
        )
    }

    public static func parseGitHubReleasesAtom(
        xmlText: String,
        allowPrerelease: Bool,
        sourceName: String = "GitHub Atom"
    ) -> AppReleaseInfo? {
        guard xmlText.contains("<entry>") else { return nil }
        let entryBlocks = xmlText.components(separatedBy: "<entry>").dropFirst()

        var bestStable: AppReleaseInfo?
        var bestAny: AppReleaseInfo?

        for rawBlock in entryBlocks {
            let block: String
            if let endRange = rawBlock.range(of: "</entry>") {
                block = String(rawBlock[..<endRange.lowerBound])
            } else {
                block = rawBlock
            }

            let linkURL = extractFirstRegexCapture(
                pattern: #"href="(https://github\.com/zyfzsi/NinebotDash/releases/tag/[^"]+)""#,
                in: block
            )
            var rawTag: String?
            if let linkURL,
               let tagRange = linkURL.range(of: "/releases/tag/") {
                let encoded = String(linkURL[tagRange.upperBound...])
                rawTag = encoded.removingPercentEncoding ?? encoded
            }
            if rawTag == nil,
               let idTag = extractFirstRegexCapture(pattern: #"<id>[^<]*/([^/<]+)</id>"#, in: block) {
                rawTag = idTag.removingPercentEncoding ?? idTag
            }

            guard let tag = rawTag?.trimmingCharacters(in: .whitespacesAndNewlines),
                  let semver = AppSemanticVersion.parse(tag) else {
                continue
            }

            let rawTitle = extractFirstRegexCapture(pattern: #"<title[^>]*>([^<]+)</title>"#, in: block)
            let title = unescapeXML(rawTitle ?? "NinebotDash \(tag)").trimmingCharacters(in: .whitespacesAndNewlines)
            let info = AppReleaseInfo(
                version: semver,
                tagName: tag,
                title: title.isEmpty ? "NinebotDash \(tag)" : title,
                releaseURL: sanitizedReleaseURL(linkURL),
                sourceName: sourceName
            )

            if bestAny == nil || info.version > bestAny!.version {
                bestAny = info
            }
            if !semver.isPrerelease && (bestStable == nil || info.version > bestStable!.version) {
                bestStable = info
            }
        }

        return allowPrerelease ? bestAny : (bestStable ?? bestAny)
    }

    public static func checkLatestRelease(
        currentVersion: String,
        endpoints: [Endpoint] = defaultEndpoints,
        timeoutPerSourceSec: TimeInterval = 5.5
    ) async -> AppUpdateCheckResult {
        let currentSemver = AppSemanticVersion.parse(currentVersion)
        let allowPrerelease = currentSemver?.isPrerelease ?? false

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeoutPerSourceSec
        config.timeoutIntervalForResource = timeoutPerSourceSec + 1.5
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.waitsForConnectivity = false
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }

        var failures: [String] = []

        for endpoint in endpoints {
            guard let url = URL(string: endpoint.url) else { continue }
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeoutPerSourceSec)
            req.httpMethod = "GET"
            req.setValue("NinebotDash/\(currentVersion)", forHTTPHeaderField: "User-Agent")
            if endpoint.kind == .githubReleaseJSON {
                req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            } else {
                req.setValue("application/json, application/atom+xml, text/xml;q=0.9, */*;q=0.5", forHTTPHeaderField: "Accept")
            }

            do {
                let (data, response) = try await session.data(for: req)
                guard let http = response as? HTTPURLResponse else {
                    failures.append("\(endpoint.name): 非 HTTP 响应")
                    continue
                }
                guard (200...299).contains(http.statusCode) else {
                    failures.append("\(endpoint.name): HTTP \(http.statusCode)")
                    continue
                }
                guard !data.isEmpty, data.count <= 512 * 1024 else {
                    failures.append("\(endpoint.name): 响应大小异常")
                    continue
                }
                if let release = parseResponse(
                    data: data,
                    kind: endpoint.kind,
                    allowPrerelease: allowPrerelease,
                    sourceName: endpoint.name
                ) {
                    let hasUpdate = currentSemver.map { release.version > $0 } ?? false
                    return AppUpdateCheckResult(
                        currentVersion: currentVersion,
                        latestRelease: release,
                        isUpdateAvailable: hasUpdate,
                        errorSummary: nil
                    )
                } else {
                    failures.append("\(endpoint.name): 解析失败")
                }
            } catch {
                failures.append("\(endpoint.name): \(error.localizedDescription)")
            }
        }

        let summary = failures.isEmpty ? "未配置检测源" : failures.prefix(3).joined(separator: "；")
        return AppUpdateCheckResult(
            currentVersion: currentVersion,
            latestRelease: nil,
            isUpdateAvailable: false,
            errorSummary: summary
        )
    }

    private static func extractFirstRegexCapture(pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: nsRange),
              match.numberOfRanges >= 2,
              let captureRange = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[captureRange])
    }

    private static func unescapeXML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
    }
}
