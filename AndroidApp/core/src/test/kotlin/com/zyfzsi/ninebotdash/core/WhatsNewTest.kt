// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core

import com.zyfzsi.ninebotdash.core.whatsnew.WhatsNewCatalog
import com.zyfzsi.ninebotdash.core.whatsnew.WhatsNewPolicy
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class WhatsNewTest {
    @Test
    fun shouldPresentOnLaunchCoversFreshUpgradeAndRepeatLaunches() {
        assertFalse(
            WhatsNewPolicy.shouldPresentOnLaunch(
                hasSeenWelcome = false,
                lastSeenKey = null,
                currentKey = "1.6.2"
            )
        )
        assertTrue(
            WhatsNewPolicy.shouldPresentOnLaunch(
                hasSeenWelcome = true,
                lastSeenKey = null,
                currentKey = "1.6.2"
            )
        )
        assertTrue(
            WhatsNewPolicy.shouldPresentOnLaunch(
                hasSeenWelcome = true,
                lastSeenKey = "1.6.2",
                currentKey = "1.6.3"
            )
        )
        assertFalse(
            WhatsNewPolicy.shouldPresentOnLaunch(
                hasSeenWelcome = true,
                lastSeenKey = "1.6.2",
                currentKey = "1.6.2"
            )
        )
        assertFalse(
            WhatsNewPolicy.shouldPresentOnLaunch(
                hasSeenWelcome = true,
                lastSeenKey = " 1.6.2 ",
                currentKey = "1.6.2"
            )
        )
        assertFalse(
            WhatsNewPolicy.shouldPresentOnLaunch(
                hasSeenWelcome = true,
                lastSeenKey = null,
                currentKey = "   "
            )
        )
    }

    @Test
    fun shouldRecordSeenOnWelcomeDismissOnlyWhenEmpty() {
        assertTrue(WhatsNewPolicy.shouldRecordSeenOnWelcomeDismiss(existingSeenKey = null, currentKey = "1.6.2"))
        assertTrue(WhatsNewPolicy.shouldRecordSeenOnWelcomeDismiss(existingSeenKey = "  ", currentKey = "1.6.2"))
        assertFalse(WhatsNewPolicy.shouldRecordSeenOnWelcomeDismiss(existingSeenKey = "1.6.1", currentKey = "1.6.2"))
        assertFalse(WhatsNewPolicy.shouldRecordSeenOnWelcomeDismiss(existingSeenKey = null, currentKey = ""))
    }

    @Test
    fun sanitizedAuthorUrlAllowsOnlyGitHubProfilesAndRepos() {
        assertEquals(
            "https://github.com/cixiangtao",
            WhatsNewPolicy.sanitizedAuthorUrl("https://github.com/cixiangtao")
        )
        assertEquals(
            "https://github.com/zyfzsi/NinebotDash",
            WhatsNewPolicy.sanitizedAuthorUrl("  https://github.com/zyfzsi/NinebotDash  ")
        )
        assertNull(WhatsNewPolicy.sanitizedAuthorUrl(null))
        assertNull(WhatsNewPolicy.sanitizedAuthorUrl("http://github.com/cixiangtao"))
        assertNull(WhatsNewPolicy.sanitizedAuthorUrl("https://evil.example/cixiangtao"))
        assertNull(WhatsNewPolicy.sanitizedAuthorUrl("https://github.com/cixiangtao/repo/extra"))
        assertNull(WhatsNewPolicy.sanitizedAuthorUrl("https://github.com/cixiangtao/.."))
        assertNull(WhatsNewPolicy.sanitizedAuthorUrl("https://github.com/"))
    }

    @Test
    fun currentCatalogIsWellFormedAndLinksValidThemes() {
        val current = WhatsNewCatalog.current
        assertTrue(current.version.isNotBlank())
        assertTrue(current.releaseKey.isNotBlank())
        assertTrue(current.versionBadge.startsWith("v"))
        assertTrue(current.title.isNotEmpty())
        assertTrue(current.subtitle.isNotEmpty())
        assertTrue(current.features.isNotEmpty())
        assertTrue(current.bugfixSummary.isNotEmpty())

        for (authorWork in current.authorWorks) {
            assertTrue(authorWork.author.isNotEmpty())
            assertTrue(authorWork.thanks.isNotEmpty())
            assertTrue(authorWork.works.isNotEmpty())
            if (authorWork.authorUrl != null) {
                assertEquals(authorWork.authorUrl, authorWork.sanitizedAuthorUrl)
            }
            for (work in authorWork.works) {
                assertTrue(work.title.isNotEmpty())
                assertTrue(work.summary.isNotEmpty())
                if (work.themeId != null) {
                    assertNotNull("Referenced themeId ${work.themeId} must resolve to DashboardTheme", work.theme)
                }
            }
        }
    }
}
