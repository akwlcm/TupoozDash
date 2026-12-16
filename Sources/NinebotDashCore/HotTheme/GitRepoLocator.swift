// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Supported Git hosting platforms and direct package URL kinds for hot theme imports.
public enum GitHostPlatform: String, Codable, Equatable, Sendable {
    case github = "github"
    case gitee = "gitee"
    case gitcode = "gitcode"
    case atomgit = "atomgit"
    case directArchive = "direct_archive"
    case directManifest = "direct_manifest"

    public var isDomesticDirect: Bool {
        switch self {
        case .gitee, .gitcode, .atomgit: return true
        default: return false
        }
    }

    public var displayName: String {
        switch self {
        case .github: return "GitHub"
        case .gitee: return "Gitee"
        case .gitcode: return "GitCode"
        case .atomgit: return "AtomGit"
        case .directArchive: return "ZIP 链接"
        case .directManifest: return "清单链接"
        }
    }
}

public enum GitRepoLocatorError: LocalizedError, Equatable, Sendable {
    case emptyInput
    case unsupportedScheme(String)
    case unsupportedHost(String)
    case invalidRepositoryPath(String)
    case invalidSubpath(String)

    public var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "请输入 Git 仓库地址、owner/repo 或主题压缩包 HTTPS 链接"
        case .unsupportedScheme(let scheme):
            return "仅支持 HTTPS 安全链接（收到协议：\(scheme)）"
        case .unsupportedHost(let host):
            return "暂不支持的 Git 托管站点：\(host)（支持 GitHub / Gitee / GitCode / AtomGit 或直链 .zip/.ndtheme）"
        case .invalidRepositoryPath(let raw):
            return "无法解析仓库地址，请确认格式如 https://github.com/owner/repo：\(raw)"
        case .invalidSubpath(let subpath):
            return "非法子目录路径（禁止路径穿越）：\(subpath)"
        }
    }
}

/// Normalized target parsed from a user-supplied Git URL, shorthand, or direct `.zip`/`theme.json` URL.
public struct ParsedGitSource: Equatable, Hashable, Sendable {
    public let platform: GitHostPlatform
    public let owner: String
    public let repo: String
    public let ref: String?
    public let subpath: String
    public let originalURL: String
    public let canonicalRepoURL: String

    public init(
        platform: GitHostPlatform,
        owner: String,
        repo: String,
        ref: String? = nil,
        subpath: String = "",
        originalURL: String,
        canonicalRepoURL: String
    ) {
        self.platform = platform
        self.owner = owner
        self.repo = repo
        self.ref = ref
        self.subpath = subpath
        self.originalURL = originalURL
        self.canonicalRepoURL = canonicalRepoURL
    }

    public var ownerSlug: String {
        HotThemeNaming.sanitizeOwnerSlug(owner.isEmpty ? nil : owner)
    }

    public var candidateRefs: [String] {
        if let ref, !ref.isEmpty {
            return [ref]
        }
        return ["main", "master"]
    }

    public func withSubpath(_ newSubpath: String) throws -> ParsedGitSource {
        let normalized = try GitRepoLocator.normalizeSubpath(newSubpath)
        return ParsedGitSource(
            platform: platform,
            owner: owner,
            repo: repo,
            ref: ref,
            subpath: normalized,
            originalURL: originalURL,
            canonicalRepoURL: canonicalRepoURL
        )
    }
}

/// Parses GitHub / Gitee / GitCode / AtomGit repository URLs, shorthands, and direct ZIP/manifest URLs,
/// and constructs raw file, CDN, and archive download URLs.
public enum GitRepoLocator {
    public static func parse(_ rawInput: String) throws -> ParsedGitSource {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw GitRepoLocatorError.emptyInput
        }

        // 1. Shorthand: `github:owner/repo[@ref][#subpath]` or `owner/repo[@ref][#subpath]`
        if !trimmed.contains("://") {
            let strippedPrefix: String
            let defaultHost: String
            if trimmed.lowercased().hasPrefix("github:") {
                strippedPrefix = String(trimmed.dropFirst("github:".count))
                defaultHost = "github.com"
            } else if trimmed.lowercased().hasPrefix("gitee:") {
                strippedPrefix = String(trimmed.dropFirst("gitee:".count))
                defaultHost = "gitee.com"
            } else if trimmed.lowercased().hasPrefix("gitcode:") {
                strippedPrefix = String(trimmed.dropFirst("gitcode:".count))
                defaultHost = "gitcode.com"
            } else if trimmed.lowercased().hasPrefix("atomgit:") {
                strippedPrefix = String(trimmed.dropFirst("atomgit:".count))
                defaultHost = "atomgit.com"
            } else if trimmed.hasPrefix("github.com/")
                || trimmed.hasPrefix("gitee.com/")
                || trimmed.hasPrefix("gitcode.com/")
                || trimmed.hasPrefix("atomgit.com/")
            {
                return try parse("https://\(trimmed)")
            } else {
                strippedPrefix = trimmed
                defaultHost = "github.com"
            }
            return try parseShorthand(strippedPrefix, host: defaultHost, original: trimmed)
        }

        guard let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              let host = components.host?.lowercased()
        else {
            throw GitRepoLocatorError.invalidRepositoryPath(trimmed)
        }

        let isLocalTestHost = (host == "127.0.0.1" || host == "localhost")
        guard scheme == "https" || (scheme == "http" && isLocalTestHost) else {
            throw GitRepoLocatorError.unsupportedScheme(scheme)
        }

        let path = components.path
        let lowerPath = path.lowercased()

        // 2. Direct archive URL (.zip / .ndtheme)
        if lowerPath.hasSuffix(".zip") || lowerPath.hasSuffix(".ndtheme") {
            let inferredSubpath = try extractFragmentOrQuerySubpath(components)
            return ParsedGitSource(
                platform: .directArchive,
                owner: "",
                repo: "",
                ref: nil,
                subpath: inferredSubpath,
                originalURL: trimmed,
                canonicalRepoURL: trimmed
            )
        }

        // 3. raw.githubusercontent.com/<owner>/<repo>/<ref>/<path>/theme.json
        if host == "raw.githubusercontent.com" {
            let segs = path.split(separator: "/").map(String.init)
            guard segs.count >= 3 else {
                throw GitRepoLocatorError.invalidRepositoryPath(trimmed)
            }
            let owner = segs[0]
            let repo = stripGitSuffix(segs[1])
            let ref = segs[2]
            let tail = segs.dropFirst(3)
            let subpathSegs = dropTrailingManifestOrSwift(Array(tail))
            let subpath = try normalizeSubpath(subpathSegs.joined(separator: "/"))
            return ParsedGitSource(
                platform: .github,
                owner: owner,
                repo: repo,
                ref: ref,
                subpath: subpath,
                originalURL: trimmed,
                canonicalRepoURL: "https://github.com/\(owner)/\(repo)"
            )
        }

        // 4. jsDelivr URL: https://cdn.jsdelivr.net/gh/<owner>/<repo>[@<ref>]/<path>
        if host.hasSuffix(".jsdelivr.net") {
            let segs = path.split(separator: "/").map(String.init)
            if segs.count >= 3 && segs[0] == "gh" {
                let owner = segs[1]
                let repoAndRef = segs[2]
                let repo: String
                let ref: String?
                if let atIdx = repoAndRef.firstIndex(of: "@") {
                    repo = String(repoAndRef[..<atIdx])
                    let r = String(repoAndRef[repoAndRef.index(after: atIdx)...])
                    ref = r.isEmpty ? nil : r
                } else {
                    repo = repoAndRef
                    ref = nil
                }
                let subpathSegs = dropTrailingManifestOrSwift(Array(segs.dropFirst(3)))
                let subpath = try normalizeSubpath(subpathSegs.joined(separator: "/"))
                return ParsedGitSource(
                    platform: .github,
                    owner: owner,
                    repo: stripGitSuffix(repo),
                    ref: ref,
                    subpath: subpath,
                    originalURL: trimmed,
                    canonicalRepoURL: "https://github.com/\(owner)/\(stripGitSuffix(repo))"
                )
            }
        }

        // 5. Direct theme.json URL on arbitrary HTTPS host
        if lowerPath.hasSuffix("/theme.json") || lowerPath == "theme.json" {
            return ParsedGitSource(
                platform: .directManifest,
                owner: "",
                repo: "",
                ref: nil,
                subpath: "",
                originalURL: trimmed,
                canonicalRepoURL: trimmed
            )
        }

        // 6. Standard Git hosting platforms
        let platform: GitHostPlatform
        let canonicalHost: String
        switch host {
        case "github.com", "www.github.com":
            platform = .github
            canonicalHost = "github.com"
        case "gitee.com", "www.gitee.com":
            platform = .gitee
            canonicalHost = "gitee.com"
        case "gitcode.com", "www.gitcode.com", "gitcode.net":
            platform = .gitcode
            canonicalHost = "gitcode.com"
        case "atomgit.com", "www.atomgit.com":
            platform = .atomgit
            canonicalHost = "atomgit.com"
        default:
            throw GitRepoLocatorError.unsupportedHost(host)
        }

        let segs = path.split(separator: "/").map(String.init)
        guard segs.count >= 2 else {
            throw GitRepoLocatorError.invalidRepositoryPath(trimmed)
        }
        let owner = segs[0]
        let repo = stripGitSuffix(segs[1])
        guard isSafeRepoSegment(owner), isSafeRepoSegment(repo) else {
            throw GitRepoLocatorError.invalidRepositoryPath(trimmed)
        }

        var ref: String? = nil
        var subpathSegs: [String] = []
        let extra = Array(segs.dropFirst(2))
        if extra.count >= 2 && (extra[0] == "tree" || extra[0] == "blob") {
            ref = extra[1]
            let tail = Array(extra.dropFirst(2))
            subpathSegs = extra[0] == "blob" ? dropTrailingManifestOrSwift(tail) : tail
        } else if extra.count >= 3 && extra[0] == "-" && (extra[1] == "tree" || extra[1] == "blob") {
            // AtomGit / GitLab-style `/-/tree/<ref>/<subpath>`
            ref = extra[2]
            let tail = Array(extra.dropFirst(3))
            subpathSegs = extra[1] == "blob" ? dropTrailingManifestOrSwift(tail) : tail
        } else if extra.count >= 3 && extra[0] == "releases" && extra[1] == "tag" {
            ref = extra[2]
        }

        var subpath = try normalizeSubpath(subpathSegs.joined(separator: "/"))
        let fragmentSubpath = try extractFragmentOrQuerySubpath(components)
        if !fragmentSubpath.isEmpty {
            subpath = fragmentSubpath
        }

        return ParsedGitSource(
            platform: platform,
            owner: owner,
            repo: repo,
            ref: ref,
            subpath: subpath,
            originalURL: trimmed,
            canonicalRepoURL: "https://\(canonicalHost)/\(owner)/\(repo)"
        )
    }

    /// Normalizes a relative repository subpath and rejects path traversal.
    public static func normalizeSubpath(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\", with: "/")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !trimmed.isEmpty, trimmed != "." else { return "" }
        let parts = trimmed.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        var out: [String] = []
        for part in parts {
            if part == "." { continue }
            if part == ".." || part.contains(":") {
                throw GitRepoLocatorError.invalidSubpath(raw)
            }
            out.append(part)
        }
        return out.joined(separator: "/")
    }

    public static func joinRepoPath(subpath: String, relativeFile: String) -> String {
        let cleanSub = subpath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let cleanFile = relativeFile.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if cleanSub.isEmpty { return cleanFile }
        if cleanFile.isEmpty { return cleanSub }
        return "\(cleanSub)/\(cleanFile)"
    }

    public static func rawFileURL(
        platform: GitHostPlatform,
        owner: String,
        repo: String,
        ref: String,
        filePath: String
    ) -> URL? {
        let encodedPath = encodeURLPath(filePath)
        let encodedRef = encodeURLPath(ref)
        let rawString: String
        switch platform {
        case .github:
            rawString = "https://raw.githubusercontent.com/\(owner)/\(repo)/\(encodedRef)/\(encodedPath)"
        case .gitee:
            rawString = "https://gitee.com/\(owner)/\(repo)/raw/\(encodedRef)/\(encodedPath)"
        case .gitcode:
            rawString = "https://raw.gitcode.com/\(owner)/\(repo)/raw/\(encodedRef)/\(encodedPath)"
        case .atomgit:
            rawString = "https://atomgit.com/\(owner)/\(repo)/raw/\(encodedRef)/\(encodedPath)"
        case .directArchive, .directManifest:
            return nil
        }
        return URL(string: rawString)
    }

    public static func jsDelivrFileURL(
        domain: String,
        owner: String,
        repo: String,
        ref: String,
        filePath: String
    ) -> URL? {
        let encodedPath = encodeURLPath(filePath)
        let encodedRef = encodeURLPath(ref)
        return URL(string: "https://\(domain)/gh/\(owner)/\(repo)@\(encodedRef)/\(encodedPath)")
    }

    public static func jsDelivrFlatTreeURL(owner: String, repo: String, ref: String) -> URL? {
        let encodedRef = encodeURLPath(ref)
        return URL(string: "https://data.jsdelivr.com/v1/package/gh/\(owner)/\(repo)@\(encodedRef)/flat")
    }

    public static func archiveZipURL(
        platform: GitHostPlatform,
        owner: String,
        repo: String,
        ref: String
    ) -> URL? {
        let encodedRef = encodeURLPath(ref)
        let rawString: String
        switch platform {
        case .github:
            // `/archive/<ref>.zip` works for branches, tags, and 40-char commit SHAs.
            rawString = "https://github.com/\(owner)/\(repo)/archive/\(encodedRef).zip"
        case .gitee:
            rawString = "https://gitee.com/\(owner)/\(repo)/repository/archive/\(encodedRef).zip"
        case .gitcode:
            rawString = "https://gitcode.com/\(owner)/\(repo)/repository/archive/\(encodedRef).zip"
        case .atomgit:
            rawString = "https://atomgit.com/\(owner)/\(repo)/-/archive/\(encodedRef)/\(repo)-\(encodedRef).zip"
        case .directArchive, .directManifest:
            return nil
        }
        return URL(string: rawString)
    }

    // MARK: - Helpers

    private static func parseShorthand(_ text: String, host: String, original: String) throws -> ParsedGitSource {
        var rest = text
        var fragmentSubpath = ""
        if let hashIdx = rest.firstIndex(of: "#") {
            let frag = String(rest[rest.index(after: hashIdx)...])
            rest = String(rest[..<hashIdx])
            if frag.lowercased().hasPrefix("subpath=") {
                fragmentSubpath = String(frag.dropFirst("subpath=".count))
            } else {
                fragmentSubpath = frag
            }
        }
        var ref: String? = nil
        if let atIdx = rest.firstIndex(of: "@") {
            let r = String(rest[rest.index(after: atIdx)...])
            rest = String(rest[..<atIdx])
            if !r.isEmpty { ref = r }
        }
        let segs = rest.split(separator: "/").map(String.init)
        guard segs.count >= 2 else {
            throw GitRepoLocatorError.invalidRepositoryPath(original)
        }
        let owner = segs[0]
        let repo = stripGitSuffix(segs[1])
        guard isSafeRepoSegment(owner), isSafeRepoSegment(repo) else {
            throw GitRepoLocatorError.invalidRepositoryPath(original)
        }
        let extraSub = segs.count > 2 ? segs.dropFirst(2).joined(separator: "/") : ""
        let subpath = try normalizeSubpath(fragmentSubpath.isEmpty ? extraSub : fragmentSubpath)
        let platform: GitHostPlatform
        switch host {
        case "gitee.com": platform = .gitee
        case "gitcode.com": platform = .gitcode
        case "atomgit.com": platform = .atomgit
        default: platform = .github
        }
        return ParsedGitSource(
            platform: platform,
            owner: owner,
            repo: repo,
            ref: ref,
            subpath: subpath,
            originalURL: original,
            canonicalRepoURL: "https://\(host)/\(owner)/\(repo)"
        )
    }

    private static func extractFragmentOrQuerySubpath(_ components: URLComponents) throws -> String {
        if let items = components.queryItems,
           let value = items.first(where: { $0.name.lowercased() == "subpath" })?.value,
           !value.isEmpty
        {
            return try normalizeSubpath(value)
        }
        if let frag = components.fragment, !frag.isEmpty {
            if frag.lowercased().hasPrefix("subpath=") {
                let value = String(frag.dropFirst("subpath=".count))
                return try normalizeSubpath(value)
            }
        }
        return ""
    }

    private static func dropTrailingManifestOrSwift(_ segs: [String]) -> [String] {
        guard let last = segs.last?.lowercased() else { return segs }
        if last == "theme.json" || last.hasSuffix(".swift") || last == "ninebot-themes.json" {
            return Array(segs.dropLast())
        }
        return segs
    }

    private static func stripGitSuffix(_ repo: String) -> String {
        if repo.lowercased().hasSuffix(".git") {
            return String(repo.dropLast(4))
        }
        return repo
    }

    private static func isSafeRepoSegment(_ value: String) -> Bool {
        guard !value.isEmpty, value != ".", value != ".." else { return false }
        for scalar in value.unicodeScalars {
            let v = scalar.value
            let ok = (v >= 48 && v <= 57) // 0-9
                || (v >= 65 && v <= 90) // A-Z
                || (v >= 97 && v <= 122) // a-z
                || v == 45 || v == 95 || v == 46 // - _ .
            if !ok { return false }
        }
        return true
    }

    private static func encodeURLPath(_ path: String) -> String {
        let trimmed = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "?#")
        return trimmed.addingPercentEncoding(withAllowedCharacters: allowed) ?? trimmed
    }
}
