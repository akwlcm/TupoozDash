// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).
// Voice architecture ported from Mostiiima/NinebotDash-VoiceiOS (GPL-3.0).

#if canImport(XCTest)
import XCTest
@testable import NinebotDashCore

/// Unit tests for the pure navigation voice decision layer.
final class VoiceAnnouncementPlannerTests: XCTestCase {

    private func hud(
        status: NavigationStatus = .navigating,
        maneuver: NavigationManeuver = .left,
        meters: Double = 200,
        road: String = "望京街",
        demo: Bool = false
    ) -> NavigationHUDState {
        NavigationHUDState(
            status: status,
            maneuver: maneuver,
            nextTurnDistanceMeters: meters,
            nextRoadName: road,
            isDemoRoute: demo
        )
    }

    func testAnnouncesAtEachDistanceBandOnce() {
        var planner = VoiceAnnouncementPlanner()
        let now = 100.0
        // 500 m band.
        let a = planner.plan(hud: hud(meters: 450), now: now)
        XCTAssertEqual(a?.tier, .fiveHundred)
        // Same band again must not repeat.
        XCTAssertNil(planner.plan(hud: hud(meters: 440), now: now + 12))
        // 200 m band (after standard 10s min gap).
        let b = planner.plan(hud: hud(meters: 200), now: now + 15)
        XCTAssertEqual(b?.tier, .twoHundred)
        // 50 m band (after standard 10s min gap).
        let c = planner.plan(hud: hud(meters: 50), now: now + 30)
        XCTAssertEqual(c?.tier, .fifty)
        // GPS jitter back to 180 m must not replay the already-passed 200 m band.
        XCTAssertNil(planner.plan(hud: hud(meters: 180), now: now + 45))
        // Beyond 500 m is not announced.
        var fresh = VoiceAnnouncementPlanner()
        XCTAssertNil(fresh.plan(hud: hud(meters: 800), now: now))
        // Jumping directly to 40 m consumes farther bands so jitter back to 180 m does not replay.
        XCTAssertEqual(fresh.plan(hud: hud(meters: 40), now: now)?.tier, .fifty)
        XCTAssertNil(fresh.plan(hud: hud(meters: 180), now: now + 20))
    }

    func testDemoRouteIsNeverAnnounced() {
        var planner = VoiceAnnouncementPlanner()
        XCTAssertNil(planner.plan(hud: hud(meters: 200, demo: true), now: 0))
    }

    func testReroutingAnnouncesOnceThenStaysQuiet() {
        var planner = VoiceAnnouncementPlanner()
        let first = planner.plan(hud: hud(status: .rerouting), now: 0)
        XCTAssertEqual(first?.text, VoiceAnnouncementPlanner.rerouting().text)
        // Still off-route -> quiet.
        XCTAssertNil(planner.plan(hud: hud(status: .rerouting), now: 1))
        // A successful reroute resets the epoch; the next navigating sample can announce again.
        planner.beginRoute()
        XCTAssertNotNil(planner.plan(hud: hud(meters: 200), now: 2))
    }

    func testArrivalAnnouncedOnce() {
        var planner = VoiceAnnouncementPlanner()
        let a = planner.plan(hud: hud(maneuver: .arrive, meters: 0), now: 0)
        XCTAssertNotNil(a)
        XCTAssertNil(planner.plan(hud: hud(maneuver: .arrive, meters: 0), now: 1))
    }

    func testQuietDensitySkipsFiveHundredCue() {
        var planner = VoiceAnnouncementPlanner(density: .quiet)
        XCTAssertNil(planner.plan(hud: hud(meters: 450), now: 0), "quiet should skip the 500 m cue")
        XCTAssertNotNil(planner.plan(hud: hud(meters: 200), now: 1), "quiet still announces closer bands")
    }

    func testStandardDensityIncludesAllBands() {
        var planner = VoiceAnnouncementPlanner(density: .standard)
        XCTAssertNotNil(planner.plan(hud: hud(meters: 450), now: 0))
    }

    func testMinGapSuppressesBackToBackCues() {
        var planner = VoiceAnnouncementPlanner(density: .detailed)
        XCTAssertNotNil(planner.plan(hud: hud(meters: 450), now: 0))
        // A different band but within the minimum gap is suppressed.
        XCTAssertNil(planner.plan(hud: hud(meters: 200), now: 1))
        // After the gap it is announced.
        XCTAssertNotNil(planner.plan(hud: hud(meters: 200), now: 6))
    }

    func testSampleLineIsWellFormed() {
        XCTAssertFalse(VoiceAnnouncementPlanner.sample().text.isEmpty)
        XCTAssertFalse(VoiceAnnouncementPlanner.arrived().text.isEmpty)
        XCTAssertFalse(VoiceAnnouncementPlanner.planningSucceeded(destination: "公司", totalMeters: 12000).text.isEmpty)
    }
}
#endif
