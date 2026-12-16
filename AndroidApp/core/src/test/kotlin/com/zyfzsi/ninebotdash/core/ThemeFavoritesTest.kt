// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core

import com.zyfzsi.ninebotdash.core.telemetry.DashboardTheme
import com.zyfzsi.ninebotdash.core.telemetry.ThemeFavorites
import org.junit.Assert.assertEquals
import org.junit.Test

class ThemeFavoritesTest {
    @Test
    fun decodeHandlesEmptyAliasesUnknownAndDuplicates() {
        assertEquals(emptySet<DashboardTheme>(), ThemeFavorites.decode(null))
        assertEquals(emptySet<DashboardTheme>(), ThemeFavorites.decode(""))
        assertEquals(
            setOf(DashboardTheme.APEX_DIAL, DashboardTheme.MOTO_SPORT, DashboardTheme.CYBER_SPORT),
            ThemeFavorites.decode(" APEX ,bmw,,removed_theme,apex,cyber")
        )
    }

    @Test
    fun encodeIsCatalogueOrderedAndRoundTrips() {
        val favs = setOf(DashboardTheme.APEX_DIAL, DashboardTheme.CYBER_SPORT, DashboardTheme.MOTO_SPORT)
        val encoded = ThemeFavorites.encode(favs)
        assertEquals("cyber,motosport,apex", encoded)
        assertEquals(favs, ThemeFavorites.decode(encoded))
        assertEquals("", ThemeFavorites.encode(emptySet()))
    }

    @Test
    fun toggling() {
        var favs = emptySet<DashboardTheme>()
        favs = ThemeFavorites.toggling(DashboardTheme.NAV_HUD, favs)
        assertEquals(setOf(DashboardTheme.NAV_HUD), favs)
        favs = ThemeFavorites.toggling(DashboardTheme.TRACK_PRO, favs)
        assertEquals(setOf(DashboardTheme.NAV_HUD, DashboardTheme.TRACK_PRO), favs)
        favs = ThemeFavorites.toggling(DashboardTheme.NAV_HUD, favs)
        assertEquals(setOf(DashboardTheme.TRACK_PRO), favs)
    }

    @Test
    fun pinnedFirstKeepsCatalogueOrderWithinGroups() {
        val all = DashboardTheme.entries
        val last = all.last()
        val second = all[1]
        val pinned = ThemeFavorites.pinnedFirst(setOf(last, second))
        assertEquals(all.size, pinned.size)
        assertEquals(all.toSet(), pinned.toSet())
        assertEquals(listOf(second, last), pinned.take(2))
        assertEquals(all.filter { it != last && it != second }, pinned.drop(2))
        assertEquals(all.toList(), ThemeFavorites.pinnedFirst(emptySet()))
        assertEquals(listOf(second, last), ThemeFavorites.ordered(setOf(last, second)))
    }
}
