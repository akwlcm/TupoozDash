// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// User-starred dashboard themes.
///
/// Persisted as a comma-separated list of theme raw values (e.g. `"cyber,apex"`) so the
/// format is identical on iOS (`UserDefaults`) and Android (`SharedPreferences`).
/// Legacy aliases (`bmw`) resolve through `DashboardTheme.fromSaved`; unknown ids
/// (e.g. a theme removed in a later release) are silently dropped.
public enum ThemeFavorites {
    public static let storageKey = "nd_theme_favorites"

    /// Parses the persisted value into a set of themes.
    public static func decode(_ raw: String?) -> Set<DashboardTheme> {
        guard let raw, !raw.isEmpty else { return [] }
        var result = Set<DashboardTheme>()
        for part in raw.split(separator: ",") {
            if let theme = DashboardTheme.fromSaved(String(part)) {
                result.insert(theme)
            }
        }
        return result
    }

    /// Serialises favourites in catalogue order so the stored value is deterministic.
    public static func encode(_ favorites: Set<DashboardTheme>) -> String {
        ordered(favorites).map(\.rawValue).joined(separator: ",")
    }

    /// Returns a copy with `theme` added (if absent) or removed (if present).
    public static func toggling(_ theme: DashboardTheme, in favorites: Set<DashboardTheme>) -> Set<DashboardTheme> {
        var next = favorites
        if next.contains(theme) {
            next.remove(theme)
        } else {
            next.insert(theme)
        }
        return next
    }

    /// Favourites in catalogue order.
    public static func ordered(_ favorites: Set<DashboardTheme>) -> [DashboardTheme] {
        DashboardTheme.allCases.filter { favorites.contains($0) }
    }

    /// Full catalogue with favourites pinned to the front; both groups keep catalogue order.
    public static func pinnedFirst(_ favorites: Set<DashboardTheme>) -> [DashboardTheme] {
        let all = DashboardTheme.allCases
        return all.filter { favorites.contains($0) } + all.filter { !favorites.contains($0) }
    }

    // MARK: - Unified String-ID Helpers (Built-in + Hot-Loaded Themes)

    /// Decodes persisted favorites into canonical string IDs (normalizing legacy aliases like `bmw`
    /// and preserving `hot.*` theme install IDs).
    public static func decodeIds(_ raw: String?) -> Set<String> {
        guard let raw, !raw.isEmpty else { return [] }
        var result = Set<String>()
        for part in raw.split(separator: ",") {
            let trimmed = String(part).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if let builtin = DashboardTheme.fromSaved(trimmed) {
                result.insert(builtin.rawValue)
            } else if trimmed.hasPrefix(ThemeSelection.hotPrefix) {
                result.insert(trimmed)
            }
        }
        return result
    }

    /// Serializes string-ID favorites deterministically following `orderedCatalogIds`,
    /// preserving any offline/unloaded `hot.*` IDs alphabetically at the tail.
    public static func encodeIds(_ favorites: Set<String>, orderedCatalogIds: [String]) -> String {
        var orderedList: [String] = []
        var seen = Set<String>()
        for id in orderedCatalogIds where favorites.contains(id) {
            if seen.insert(id).inserted { orderedList.append(id) }
        }
        for id in favorites.sorted() where !seen.contains(id) && id.hasPrefix(ThemeSelection.hotPrefix) {
            orderedList.append(id)
        }
        return orderedList.joined(separator: ",")
    }

    public static func togglingId(_ id: String, in favorites: Set<String>) -> Set<String> {
        var next = favorites
        if next.contains(id) {
            next.remove(id)
        } else {
            next.insert(id)
        }
        return next
    }
}
