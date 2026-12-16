// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Visual icon category for a release feature bullet on the in-app What's New sheet.
public enum WhatsNewFeatureIcon: String, CaseIterable, Equatable, Hashable, Sendable {
    case bolt
    case palette
    case battery
    case sun
    case navigation
    case bluetooth
    case cloud
    case sparkles
}

/// A single community work highlighted on the What's New sheet (optionally linked to a selectable theme).
public struct WhatsNewWorkItem: Equatable, Hashable, Sendable, Identifiable {
    public let title: String
    public let summary: String
    public let themeID: String?

    public var id: String {
        themeID ?? title
    }

    public var theme: DashboardTheme? {
        DashboardTheme.fromSaved(themeID)
    }

    public init(title: String, summary: String, themeID: String? = nil) {
        self.title = title
        self.summary = summary
        self.themeID = themeID
    }
}

/// Community contributor attribution and highlighted works shown first on the What's New sheet.
public struct WhatsNewAuthorWork: Equatable, Hashable, Sendable, Identifiable {
    public let author: String
    public let authorURL: String?
    public let thanks: String
    public let works: [WhatsNewWorkItem]

    public var id: String { author }

    public var sanitizedAuthorURL: String? {
        WhatsNewPolicy.sanitizedAuthorURL(authorURL)
    }

    public init(author: String, authorURL: String? = nil, thanks: String, works: [WhatsNewWorkItem]) {
        self.author = author
        self.authorURL = authorURL
        self.thanks = thanks
        self.works = works
    }
}

/// A short feature highlight bullet displayed after community author acknowledgements.
public struct WhatsNewFeatureItem: Equatable, Hashable, Sendable, Identifiable {
    public let icon: WhatsNewFeatureIcon
    public let title: String
    public let summary: String

    public var id: String { title }

    public init(icon: WhatsNewFeatureIcon, title: String, summary: String) {
        self.icon = icon
        self.title = title
        self.summary = summary
    }
}

/// Structured content for the per-release in-app What's New sheet.
public struct WhatsNewRelease: Equatable, Sendable {
    public let version: String
    public let releaseKey: String
    public let title: String
    public let subtitle: String
    public let authorWorks: [WhatsNewAuthorWork]
    public let features: [WhatsNewFeatureItem]
    public let bugfixSummary: String

    public var versionBadge: String {
        let trimmed = version.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            return trimmed
        }
        return "v\(trimmed)"
    }

    public init(
        version: String,
        releaseKey: String,
        title: String,
        subtitle: String,
        authorWorks: [WhatsNewAuthorWork],
        features: [WhatsNewFeatureItem],
        bugfixSummary: String
    ) {
        self.version = version
        self.releaseKey = releaseKey
        self.title = title
        self.subtitle = subtitle
        self.authorWorks = authorWorks
        self.features = features
        self.bugfixSummary = bugfixSummary
    }
}

/// Pure presentation & sanitization policy shared across iOS/macOS and mirrored on Android.
public enum WhatsNewPolicy {
    public static let seenReleaseKeyStorageKey = "nd_whats_new_seen_release_key"

    private static let githubURLPrefix = "https://github.com/"

    /// Returns `true` when an existing user (who has already completed the first-run welcome guide)
    /// launches a release whose `currentKey` has not yet been acknowledged.
    public static func shouldPresentOnLaunch(
        hasSeenWelcome: Bool,
        lastSeenKey: String?,
        currentKey: String
    ) -> Bool {
        guard hasSeenWelcome else { return false }
        let normalizedCurrent = currentKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedCurrent.isEmpty else { return false }
        let normalizedLast = lastSeenKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return normalizedLast != normalizedCurrent
    }

    /// On a fresh install, dismissing the first-run welcome guide should mark the current release
    /// as seen (only if no prior seen key exists) so new users are not immediately hit with a second popup.
    public static func shouldRecordSeenOnWelcomeDismiss(
        existingSeenKey: String?,
        currentKey: String
    ) -> Bool {
        let normalizedCurrent = currentKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedCurrent.isEmpty else { return false }
        let normalizedExisting = existingSeenKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return normalizedExisting.isEmpty
    }

    /// Allows strictly GitHub profile or repository URLs (`https://github.com/<user>[/<repo>]`).
    public static func sanitizedAuthorURL(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              trimmed.hasPrefix(githubURLPrefix) else {
            return nil
        }
        let remainder = String(trimmed.dropFirst(githubURLPrefix.count))
        guard !remainder.isEmpty else { return nil }
        let parts = remainder.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 1 || parts.count == 2 else { return nil }

        let owner = parts[0]
        guard !owner.isEmpty,
              owner.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else {
            return nil
        }
        if parts.count == 2 {
            let repo = parts[1]
            guard !repo.isEmpty,
                  repo != ".", repo != "..",
                  repo.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "_" || $0 == "-") }) else {
                return nil
            }
        }
        guard URL(string: trimmed) != nil else { return nil }
        return trimmed
    }
}
