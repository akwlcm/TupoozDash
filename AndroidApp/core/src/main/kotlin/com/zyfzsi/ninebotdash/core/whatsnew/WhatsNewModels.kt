// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.whatsnew

import com.zyfzsi.ninebotdash.core.telemetry.DashboardTheme

/** Visual icon category for a release feature bullet on the in-app What's New dialog. */
enum class WhatsNewFeatureIcon(val rawValue: String) {
    BOLT("bolt"),
    PALETTE("palette"),
    BATTERY("battery"),
    SUN("sun"),
    NAVIGATION("navigation"),
    BLUETOOTH("bluetooth"),
    CLOUD("cloud"),
    SPARKLES("sparkles")
}

/** A single community work highlighted on the What's New dialog (optionally linked to a selectable theme). */
data class WhatsNewWorkItem(
    val title: String,
    val summary: String,
    val themeId: String? = null
) {
    val theme: DashboardTheme?
        get() = DashboardTheme.fromRaw(themeId)
}

/** Community contributor attribution and highlighted works shown first on the What's New dialog. */
data class WhatsNewAuthorWork(
    val author: String,
    val authorUrl: String? = null,
    val thanks: String,
    val works: List<WhatsNewWorkItem>
) {
    val sanitizedAuthorUrl: String?
        get() = WhatsNewPolicy.sanitizedAuthorUrl(authorUrl)
}

/** A short feature highlight bullet displayed after community author acknowledgements. */
data class WhatsNewFeatureItem(
    val icon: WhatsNewFeatureIcon,
    val title: String,
    val summary: String
)

/** Structured content for the per-release in-app What's New dialog. */
data class WhatsNewRelease(
    val version: String,
    val releaseKey: String,
    val title: String,
    val subtitle: String,
    val authorWorks: List<WhatsNewAuthorWork>,
    val features: List<WhatsNewFeatureItem>,
    val bugfixSummary: String
) {
    val versionBadge: String
        get() {
            val trimmed = version.trim()
            return if (trimmed.startsWith("v", ignoreCase = true)) trimmed else "v$trimmed"
        }
}

/** Pure presentation & sanitization policy mirrored 1:1 with Swift `WhatsNewPolicy`. */
object WhatsNewPolicy {
    const val SEEN_RELEASE_KEY_STORAGE_KEY = "nd_whats_new_seen_release_key"

    private const val GITHUB_URL_PREFIX = "https://github.com/"
    private val GITHUB_OWNER_REGEX = Regex("^[A-Za-z0-9-]+$")
    private val GITHUB_REPO_REGEX = Regex("^[A-Za-z0-9._-]+$")

    /**
     * Returns `true` when an existing user (who has already completed the first-run welcome guide)
     * launches a release whose [currentKey] has not yet been acknowledged.
     */
    fun shouldPresentOnLaunch(
        hasSeenWelcome: Boolean,
        lastSeenKey: String?,
        currentKey: String
    ): Boolean {
        if (!hasSeenWelcome) return false
        val normalizedCurrent = currentKey.trim()
        if (normalizedCurrent.isEmpty()) return false
        val normalizedLast = lastSeenKey?.trim().orEmpty()
        return normalizedLast != normalizedCurrent
    }

    /**
     * On a fresh install, dismissing the first-run welcome guide marks the current release
     * as seen (only if no prior seen key exists) so new users are not immediately shown a second popup.
     */
    fun shouldRecordSeenOnWelcomeDismiss(
        existingSeenKey: String?,
        currentKey: String
    ): Boolean {
        val normalizedCurrent = currentKey.trim()
        if (normalizedCurrent.isEmpty()) return false
        return existingSeenKey?.trim().isNullOrEmpty()
    }

    /** Allows strictly GitHub profile or repository URLs (`https://github.com/<user>[/<repo>]`). */
    fun sanitizedAuthorUrl(raw: String?): String? {
        val trimmed = raw?.trim() ?: return null
        if (!trimmed.startsWith(GITHUB_URL_PREFIX)) return null
        val remainder = trimmed.removePrefix(GITHUB_URL_PREFIX)
        if (remainder.isEmpty()) return null
        val parts = remainder.split('/')
        if (parts.size != 1 && parts.size != 2) return null
        val owner = parts[0]
        if (!GITHUB_OWNER_REGEX.matches(owner)) return null
        if (parts.size == 2) {
            val repo = parts[1]
            if (repo == "." || repo == ".." || !GITHUB_REPO_REGEX.matches(repo)) return null
        }
        return trimmed
    }
}
