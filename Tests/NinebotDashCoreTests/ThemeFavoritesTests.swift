// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

#if canImport(XCTest)
import XCTest
@testable import NinebotDashCore

final class ThemeFavoritesTests: XCTestCase {
    func testDecodeHandlesEmptyAliasesUnknownAndDuplicates() {
        XCTAssertEqual(ThemeFavorites.decode(nil), [])
        XCTAssertEqual(ThemeFavorites.decode(""), [])
        XCTAssertEqual(
            ThemeFavorites.decode(" APEX ,bmw,,removed_theme,apex,cyber"),
            [.apexDial, .motoSport, .cyberSport]
        )
    }

    func testEncodeIsCatalogueOrderedAndRoundTrips() {
        let favs: Set<DashboardTheme> = [.apexDial, .cyberSport, .motoSport]
        let encoded = ThemeFavorites.encode(favs)
        XCTAssertEqual(encoded, "cyber,motosport,apex")
        XCTAssertEqual(ThemeFavorites.decode(encoded), favs)
        XCTAssertEqual(ThemeFavorites.encode([]), "")
    }

    func testToggling() {
        var favs: Set<DashboardTheme> = []
        favs = ThemeFavorites.toggling(.navHud, in: favs)
        XCTAssertEqual(favs, [.navHud])
        favs = ThemeFavorites.toggling(.trackPro, in: favs)
        XCTAssertEqual(favs, [.navHud, .trackPro])
        favs = ThemeFavorites.toggling(.navHud, in: favs)
        XCTAssertEqual(favs, [.trackPro])
    }

    func testPinnedFirstKeepsCatalogueOrderWithinGroups() {
        let all = DashboardTheme.allCases
        let last = all[all.count - 1]
        let second = all[1]
        let pinned = ThemeFavorites.pinnedFirst([last, second])
        XCTAssertEqual(pinned.count, all.count)
        XCTAssertEqual(Set(pinned), Set(all))
        XCTAssertEqual(Array(pinned.prefix(2)), [second, last])
        XCTAssertEqual(Array(pinned.dropFirst(2)), all.filter { $0 != last && $0 != second })
        XCTAssertEqual(ThemeFavorites.pinnedFirst([]), all)
        XCTAssertEqual(ThemeFavorites.ordered([last, second]), [second, last])
    }
}
#endif
