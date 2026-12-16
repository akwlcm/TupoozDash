// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.telemetry

/**
 * User-starred dashboard themes.
 *
 * Persisted as a comma-separated list of theme raw values (e.g. `"cyber,apex"`) so the format
 * is identical on Android (`SharedPreferences`) and iOS (`UserDefaults`). Legacy aliases
 * (`bmw`) resolve through [DashboardTheme.fromRaw]; unknown ids are silently dropped.
 */
object ThemeFavorites {
    const val STORAGE_KEY = "nd_theme_favorites"

    /** Parses the persisted value into a set of themes. */
    fun decode(raw: String?): Set<DashboardTheme> {
        if (raw.isNullOrEmpty()) return emptySet()
        return raw.split(',').mapNotNull { DashboardTheme.fromRaw(it) }.toSet()
    }

    /** Serialises favourites in catalogue order so the stored value is deterministic. */
    fun encode(favorites: Set<DashboardTheme>): String =
        ordered(favorites).joinToString(",") { it.rawValue }

    /** Returns a copy with [theme] added (if absent) or removed (if present). */
    fun toggling(theme: DashboardTheme, favorites: Set<DashboardTheme>): Set<DashboardTheme> =
        if (theme in favorites) favorites - theme else favorites + theme

    /** Favourites in catalogue order. */
    fun ordered(favorites: Set<DashboardTheme>): List<DashboardTheme> =
        DashboardTheme.entries.filter { it in favorites }

    /** Full catalogue with favourites pinned to the front; both groups keep catalogue order. */
    fun pinnedFirst(favorites: Set<DashboardTheme>): List<DashboardTheme> {
        val (fav, rest) = DashboardTheme.entries.partition { it in favorites }
        return fav + rest
    }

    /** Decodes persisted favorites into canonical string IDs (built-in rawValues + `hot.*` installIds). */
    fun decodeIds(raw: String?): Set<String> {
        if (raw.isNullOrEmpty()) return emptySet()
        val result = LinkedHashSet<String>()
        for (part in raw.split(',')) {
            val trimmed = part.trim()
            if (trimmed.isEmpty()) continue
            val builtin = DashboardTheme.fromRaw(trimmed)
            if (builtin != null) {
                result.add(builtin.rawValue)
            } else if (trimmed.startsWith("hot.")) {
                result.add(trimmed)
            }
        }
        return result
    }

    fun encodeIds(favorites: Set<String>, orderedCatalogIds: List<String>): String {
        val out = ArrayList<String>()
        val seen = HashSet<String>()
        for (id in orderedCatalogIds) {
            if (id in favorites && seen.add(id)) out.add(id)
        }
        for (id in favorites.sorted()) {
            if (id !in seen && id.startsWith("hot.")) out.add(id)
        }
        return out.joinToString(",")
    }

    fun togglingId(id: String, favorites: Set<String>): Set<String> =
        if (id in favorites) favorites - id else favorites + id
}
