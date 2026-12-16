// Copyright (c) 2026 Mostiiima / NYK555 (ported for NinebotDash)
// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).
// Voice architecture ported from Mostiiima/NinebotDash-VoiceiOS (GPL-3.0).

package com.zyfzsi.ninebotdash.core

import com.zyfzsi.ninebotdash.core.navigation.NavigationHUDState
import com.zyfzsi.ninebotdash.core.navigation.NavigationManeuver
import com.zyfzsi.ninebotdash.core.navigation.NavigationStatus
import com.zyfzsi.ninebotdash.core.navigation.VoiceAnnounceDensity
import com.zyfzsi.ninebotdash.core.navigation.VoiceAnnounceTier
import com.zyfzsi.ninebotdash.core.navigation.VoiceAnnouncementPlanner
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class VoiceAnnouncementPlannerTest {

    private fun hud(
        status: NavigationStatus = NavigationStatus.NAVIGATING,
        maneuver: NavigationManeuver = NavigationManeuver.LEFT,
        meters: Double = 200.0,
        road: String = "望京街",
        demo: Boolean = false
    ): NavigationHUDState = NavigationHUDState(
        status = status,
        maneuver = maneuver,
        nextTurnDistanceMeters = meters,
        nextRoadName = road,
        isDemoRoute = demo
    )

    @Test
    fun testTierSelectionCoversAllBands() {
        assertNull(VoiceAnnounceTier.forMeters(800.0))
        assertNull(VoiceAnnounceTier.forMeters(-1.0))
        assertNull(VoiceAnnounceTier.forMeters(Double.NaN))
        assertEquals(VoiceAnnounceTier.FIVE_HUNDRED, VoiceAnnounceTier.forMeters(500.0))
        assertEquals(VoiceAnnounceTier.FIVE_HUNDRED, VoiceAnnounceTier.forMeters(450.0))
        assertEquals(VoiceAnnounceTier.TWO_HUNDRED, VoiceAnnounceTier.forMeters(200.0))
        assertEquals(VoiceAnnounceTier.TWO_HUNDRED, VoiceAnnounceTier.forMeters(120.0))
        assertEquals(VoiceAnnounceTier.FIFTY, VoiceAnnounceTier.forMeters(50.0))
        assertEquals(VoiceAnnounceTier.FIFTY, VoiceAnnounceTier.forMeters(15.0))
    }

    @Test
    fun testAnnouncesAtEachDistanceBandOnce() {
        val planner = VoiceAnnouncementPlanner()
        val now = 100.0
        val a = planner.plan(hud(meters = 450.0), now)
        assertEquals(VoiceAnnounceTier.FIVE_HUNDRED, a?.tier)
        // Same band again must not repeat.
        assertNull(planner.plan(hud(meters = 440.0), now + 12.0))
        // 200 m band after min gap.
        val b = planner.plan(hud(meters = 200.0), now + 15.0)
        assertEquals(VoiceAnnounceTier.TWO_HUNDRED, b?.tier)
        assertTrue(b?.text?.contains("，进入望京街") == true)
        // 50 m band after min gap.
        val c = planner.plan(hud(meters = 50.0), now + 30.0)
        assertEquals(VoiceAnnounceTier.FIFTY, c?.tier)
        // GPS jitter back to 180 m must not replay already-passed band.
        assertNull(planner.plan(hud(meters = 180.0), now + 45.0))

        // Jumping directly to 40 m consumes farther bands so jitter back does not replay.
        val fresh = VoiceAnnouncementPlanner()
        assertNull(fresh.plan(hud(meters = 800.0), now))
        assertEquals(VoiceAnnounceTier.FIFTY, fresh.plan(hud(meters = 40.0), now)?.tier)
        assertNull(fresh.plan(hud(meters = 180.0), now + 20.0))
    }

    @Test
    fun testDemoRouteIsNeverAnnounced() {
        val planner = VoiceAnnouncementPlanner()
        assertNull(planner.plan(hud(meters = 200.0, demo = true), 0.0))
    }

    @Test
    fun testReroutingAnnouncesOnceThenStaysQuiet() {
        val planner = VoiceAnnouncementPlanner()
        val first = planner.plan(hud(status = NavigationStatus.REROUTING), 0.0)
        assertEquals(VoiceAnnouncementPlanner.reroutingText(), first?.text)
        assertNull(planner.plan(hud(status = NavigationStatus.REROUTING), 1.0))
        planner.beginRoute()
        assertNotNull(planner.plan(hud(meters = 200.0), 2.0))
    }

    @Test
    fun testArrivalAnnouncedOnce() {
        val planner = VoiceAnnouncementPlanner()
        assertNotNull(planner.plan(hud(maneuver = NavigationManeuver.ARRIVE, meters = 0.0), 0.0))
        assertNull(planner.plan(hud(maneuver = NavigationManeuver.ARRIVE, meters = 0.0), 1.0))
    }

    @Test
    fun testQuietDensitySkipsFiveHundredCue() {
        val planner = VoiceAnnouncementPlanner(VoiceAnnounceDensity.QUIET)
        assertNull(planner.plan(hud(meters = 450.0), 0.0))
        assertEquals(VoiceAnnounceTier.TWO_HUNDRED, planner.plan(hud(meters = 200.0), 1.0)?.tier)
    }

    @Test
    fun testMinGapSuppressesBackToBackCuesWithoutSwallowingTier() {
        val planner = VoiceAnnouncementPlanner(VoiceAnnounceDensity.DETAILED)
        assertEquals(VoiceAnnounceTier.FIVE_HUNDRED, planner.plan(hud(meters = 450.0), 0.0)?.tier)
        assertNull(planner.plan(hud(meters = 200.0), 1.0))
        assertEquals(VoiceAnnounceTier.TWO_HUNDRED, planner.plan(hud(meters = 200.0), 6.0)?.tier)
    }

    @Test
    fun testSampleAndEventWordingMatchesIOS() {
        assertEquals("前方 200 米左转，进入望京街", VoiceAnnouncementPlanner.sample().text)
        assertEquals("已到达目的地，导航结束", VoiceAnnouncementPlanner.arrived().text)
        assertEquals(
            "已为您规划到公司的路线，全程12.0 公里",
            VoiceAnnouncementPlanner.planningSucceeded("公司", 12_000.0).text
        )
        assertFalse(VoiceAnnounceDensity.QUIET.displayName.isBlank())
    }
}
