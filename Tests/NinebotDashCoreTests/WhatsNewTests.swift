// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

#if canImport(XCTest)
import XCTest
@testable import NinebotDashCore

final class WhatsNewTests: XCTestCase {
    func testShouldPresentOnLaunchCoversFreshUpgradeAndRepeatLaunches() {
        // Fresh install shows welcome notice first, never overlaps with What's New.
        XCTAssertFalse(
            WhatsNewPolicy.shouldPresentOnLaunch(
                hasSeenWelcome: false,
                lastSeenKey: nil,
                currentKey: "1.6.2"
            )
        )

        // Existing user upgrading from a pre-WhatsNew build sees it once.
        XCTAssertTrue(
            WhatsNewPolicy.shouldPresentOnLaunch(
                hasSeenWelcome: true,
                lastSeenKey: nil,
                currentKey: "1.6.2"
            )
        )

        // Existing user upgrading from an older release sees the new release notes.
        XCTAssertTrue(
            WhatsNewPolicy.shouldPresentOnLaunch(
                hasSeenWelcome: true,
                lastSeenKey: "1.6.2",
                currentKey: "1.6.3"
            )
        )

        // Repeat launch on the same release does not re-open.
        XCTAssertFalse(
            WhatsNewPolicy.shouldPresentOnLaunch(
                hasSeenWelcome: true,
                lastSeenKey: "1.6.2",
                currentKey: "1.6.2"
            )
        )
        XCTAssertFalse(
            WhatsNewPolicy.shouldPresentOnLaunch(
                hasSeenWelcome: true,
                lastSeenKey: " 1.6.2 ",
                currentKey: "1.6.2"
            )
        )

        // Blank current key never triggers.
        XCTAssertFalse(
            WhatsNewPolicy.shouldPresentOnLaunch(
                hasSeenWelcome: true,
                lastSeenKey: nil,
                currentKey: "   "
            )
        )
    }

    func testShouldRecordSeenOnWelcomeDismissOnlyWhenEmpty() {
        XCTAssertTrue(WhatsNewPolicy.shouldRecordSeenOnWelcomeDismiss(existingSeenKey: nil, currentKey: "1.6.2"))
        XCTAssertTrue(WhatsNewPolicy.shouldRecordSeenOnWelcomeDismiss(existingSeenKey: "  ", currentKey: "1.6.2"))
        XCTAssertFalse(WhatsNewPolicy.shouldRecordSeenOnWelcomeDismiss(existingSeenKey: "1.6.1", currentKey: "1.6.2"))
        XCTAssertFalse(WhatsNewPolicy.shouldRecordSeenOnWelcomeDismiss(existingSeenKey: nil, currentKey: ""))
    }

    func testSanitizedAuthorURLAllowsOnlyGitHubProfilesAndRepos() {
        XCTAssertEqual(
            WhatsNewPolicy.sanitizedAuthorURL("https://github.com/cixiangtao"),
            "https://github.com/cixiangtao"
        )
        XCTAssertEqual(
            WhatsNewPolicy.sanitizedAuthorURL("  https://github.com/zyfzsi/NinebotDash  "),
            "https://github.com/zyfzsi/NinebotDash"
        )
        XCTAssertNil(WhatsNewPolicy.sanitizedAuthorURL(nil))
        XCTAssertNil(WhatsNewPolicy.sanitizedAuthorURL("http://github.com/cixiangtao"))
        XCTAssertNil(WhatsNewPolicy.sanitizedAuthorURL("https://evil.example/cixiangtao"))
        XCTAssertNil(WhatsNewPolicy.sanitizedAuthorURL("https://github.com/cixiangtao/repo/extra"))
        XCTAssertNil(WhatsNewPolicy.sanitizedAuthorURL("https://github.com/cixiangtao/.."))
        XCTAssertNil(WhatsNewPolicy.sanitizedAuthorURL("https://github.com/"))
    }

    func testCurrentCatalogIsWellFormedAndLinksValidThemes() {
        let current = WhatsNewCatalog.current
        XCTAssertFalse(current.version.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        XCTAssertFalse(current.releaseKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        XCTAssertTrue(current.versionBadge.hasPrefix("v"))
        XCTAssertFalse(current.title.isEmpty)
        XCTAssertFalse(current.subtitle.isEmpty)
        XCTAssertFalse(current.features.isEmpty)
        XCTAssertFalse(current.bugfixSummary.isEmpty)

        for authorWork in current.authorWorks {
            XCTAssertFalse(authorWork.author.isEmpty)
            XCTAssertFalse(authorWork.thanks.isEmpty)
            XCTAssertFalse(authorWork.works.isEmpty)
            if let rawURL = authorWork.authorURL {
                XCTAssertEqual(authorWork.sanitizedAuthorURL, rawURL)
            }
            for work in authorWork.works {
                XCTAssertFalse(work.title.isEmpty)
                XCTAssertFalse(work.summary.isEmpty)
                if work.themeID != nil {
                    XCTAssertNotNil(work.theme, "Referenced themeID \(work.themeID!) must resolve to a DashboardTheme")
                }
            }
        }
    }
}
#endif
