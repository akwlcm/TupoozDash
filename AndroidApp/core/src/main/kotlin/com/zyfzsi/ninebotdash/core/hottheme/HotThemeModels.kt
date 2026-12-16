// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.hottheme

import com.zyfzsi.ninebotdash.core.telemetry.DashboardBrand
import com.zyfzsi.ninebotdash.core.telemetry.DashboardScreenSize
import com.zyfzsi.ninebotdash.core.telemetry.DashboardTheme
import com.zyfzsi.ninebotdash.core.telemetry.ThemeCapabilities
import com.zyfzsi.ninebotdash.core.telemetry.ThemeCompatibility
import com.zyfzsi.ninebotdash.core.telemetry.ThemeStyleTag
import com.zyfzsi.ninebotdash.core.telemetry.ThemeTier

/** Identifies either a statically compiled built-in [DashboardTheme] or a dynamically loaded hot theme. */
sealed class ThemeSelection {
    abstract val storageKey: String

    data class Builtin(val theme: DashboardTheme) : ThemeSelection() {
        override val storageKey: String get() = theme.rawValue
    }

    data class Hot(val installId: String) : ThemeSelection() {
        override val storageKey: String get() = installId
    }

    val builtinThemeOrNull: DashboardTheme?
        get() = (this as? Builtin)?.theme

    val hotInstallIdOrNull: String?
        get() = (this as? Hot)?.installId

    val isHotLoaded: Boolean
        get() = this is Hot

    companion object {
        const val HOT_PREFIX = "hot."

        fun fromSaved(
            raw: String?,
            isInstalledHotTheme: (String) -> Boolean = { false }
        ): ThemeSelection {
            val trimmed = raw?.trim().orEmpty()
            if (trimmed.isEmpty()) return Builtin(DashboardTheme.CYBER_SPORT)
            DashboardTheme.fromRaw(trimmed)?.let { return Builtin(it) }
            if (trimmed.startsWith(HOT_PREFIX) && isInstalledHotTheme(trimmed)) {
                return Hot(trimmed)
            }
            return Builtin(DashboardTheme.CYBER_SPORT)
        }
    }
}

enum class HotThemeSourceKind(val rawValue: String, val displayName: String) {
    REGISTRY("registry", "主题市场"),
    GIT("git", "Git 仓库"),
    ZIP("zip", "ZIP 离线包"),
    DIRECTORY("directory", "本地目录");

    companion object {
        fun fromRaw(raw: String?): HotThemeSourceKind =
            entries.firstOrNull { it.rawValue == raw } ?: ZIP
    }
}

data class HotThemeCapabilityFlags(
    val reactive: Boolean = true,
    val navigation: Boolean = true,
    val mapBackdrop: Boolean = true,
    val continuousDynamic: Boolean = false,
    val fullScreenMap: Boolean = false,
    val requiresNinebotBLE: Boolean = false,
    val usesGear: Boolean = false,
    val nitroOpaqueTakeover: Boolean = false,
    val customWallpaper: Boolean = false
) {
    fun toJsonMap(): Map<String, Any?> = linkedMapOf(
        "reactive" to reactive,
        "navigation" to navigation,
        "mapBackdrop" to mapBackdrop,
        "continuousDynamic" to continuousDynamic,
        "fullScreenMap" to fullScreenMap,
        "requiresNinebotBLE" to requiresNinebotBLE,
        "usesGear" to usesGear,
        "nitroOpaqueTakeover" to nitroOpaqueTakeover,
        "customWallpaper" to customWallpaper
    )

    companion object {
        fun fromJsonMap(map: Map<String, Any?>?): HotThemeCapabilityFlags {
            if (map == null) return HotThemeCapabilityFlags()
            return HotThemeCapabilityFlags(
                reactive = (map["reactive"] as? Boolean) ?: true,
                navigation = (map["navigation"] as? Boolean) ?: true,
                mapBackdrop = (map["mapBackdrop"] as? Boolean) ?: true,
                continuousDynamic = (map["continuousDynamic"] as? Boolean) ?: false,
                fullScreenMap = (map["fullScreenMap"] as? Boolean) ?: false,
                requiresNinebotBLE = (map["requiresNinebotBLE"] as? Boolean) ?: false,
                usesGear = (map["usesGear"] as? Boolean) ?: false,
                nitroOpaqueTakeover = (map["nitroOpaqueTakeover"] as? Boolean) ?: false,
                customWallpaper = (map["customWallpaper"] as? Boolean) ?: false
            )
        }
    }
}

data class HotThemeManifest(
    val schemaVersion: Int = CURRENT_SCHEMA_VERSION,
    val id: String,
    val version: String = "1.0.0",
    val minAppVersion: String? = null,
    val name: String,
    val shortTag: String,
    val subtitle: String,
    val description: String,
    val author: String,
    val authorUrl: String? = null,
    val license: String = "GPL-3.0-only",
    val appearance: String = "dark",
    val brands: List<String> = listOf("all"),
    val screens: List<String> = listOf("all"),
    val tags: List<String> = emptyList(),
    val entryFile: String,
    val entry: String,
    val nitroEntry: String? = null,
    val preview: String? = null,
    val assets: List<String> = emptyList(),
    val capabilities: HotThemeCapabilityFlags = HotThemeCapabilityFlags(),
    val mirrors: List<String> = emptyList()
) {
    val isLightAppearance: Boolean
        get() = appearance.trim().equals("light", ignoreCase = true)

    val resolvedStyleTags: List<ThemeStyleTag>
        get() {
            val out = ArrayList<ThemeStyleTag>()
            for (raw in tags) {
                val norm = raw.trim().lowercase().let { if (it == "nav") "navigation" else it }
                val tag = ThemeStyleTag.entries.firstOrNull { it.rawValue == norm }
                if (tag != null && !out.contains(tag)) {
                    out.add(tag)
                }
                if (out.size >= 3) break
            }
            return out
        }

    val resolvedCompatibility: ThemeCompatibility
        get() {
            val lowerBrands = brands.map { it.trim().lowercase() }
            val allBrands = lowerBrands.isEmpty() || lowerBrands.contains("all")
            val resolvedBrands = if (allBrands) {
                DashboardBrand.entries
            } else {
                lowerBrands.mapNotNull { r -> DashboardBrand.entries.firstOrNull { it.rawValue == r } }
                    .ifEmpty { DashboardBrand.entries }
            }

            val lowerScreens = screens.map { it.trim().lowercase() }
            val allScreens = lowerScreens.isEmpty() || lowerScreens.contains("all")
            val resolvedScreens = if (allScreens) {
                DashboardScreenSize.entries
            } else {
                lowerScreens.mapNotNull { r -> DashboardScreenSize.entries.firstOrNull { it.rawValue == r } }
                    .ifEmpty { DashboardScreenSize.entries }
            }

            return ThemeCompatibility(
                brands = resolvedBrands,
                screens = resolvedScreens,
                supportsAllBrands = allBrands,
                supportsAllScreens = allScreens
            )
        }

    val resolvedCapabilities: ThemeCapabilities
        get() {
            val hasNitro = !nitroEntry.isNullOrBlank()
            return ThemeCapabilities(
                isReactiveLayout = capabilities.reactive,
                supportsNavigation = capabilities.navigation,
                usesMapBackdrop = capabilities.mapBackdrop,
                isContinuousDynamic = capabilities.continuousDynamic,
                usesFullScreenMap = capabilities.fullScreenMap,
                requiresNinebotBLE = capabilities.requiresNinebotBLE,
                usesGear = capabilities.usesGear,
                hasCustomNitroEffect = hasNitro,
                nitroOpaqueTakeover = hasNitro && capabilities.nitroOpaqueTakeover,
                supportsCustomWallpaper = capabilities.customWallpaper
            )
        }

    fun toJsonMap(): Map<String, Any?> = linkedMapOf(
        "schemaVersion" to schemaVersion,
        "id" to id,
        "version" to version,
        "minAppVersion" to minAppVersion,
        "name" to name,
        "shortTag" to shortTag,
        "subtitle" to subtitle,
        "description" to description,
        "author" to author,
        "authorUrl" to authorUrl,
        "license" to license,
        "appearance" to appearance,
        "brands" to brands,
        "screens" to screens,
        "tags" to tags,
        "entryFile" to entryFile,
        "entry" to entry,
        "nitroEntry" to nitroEntry,
        "preview" to preview,
        "assets" to assets,
        "capabilities" to capabilities.toJsonMap(),
        "mirrors" to mirrors
    )

    companion object {
        const val CURRENT_SCHEMA_VERSION = 1
    }
}

data class InstalledHotTheme(
    val installId: String,
    val manifest: HotThemeManifest,
    val sourceKind: HotThemeSourceKind,
    val sourceUrl: String? = null,
    val sourceSubpath: String? = null,
    val sourceRef: String? = null,
    val commitSha: String? = null,
    val sourceSha256: String,
    val installedAtEpochSec: Double,
    val packageByteSize: Int
) {
    fun toJsonMap(): Map<String, Any?> = linkedMapOf(
        "installId" to installId,
        "manifest" to manifest.toJsonMap(),
        "sourceKind" to sourceKind.rawValue,
        "sourceUrl" to sourceUrl,
        "sourceSubpath" to sourceSubpath,
        "sourceRef" to sourceRef,
        "commitSha" to commitSha,
        "sourceSha256" to sourceSha256,
        "installedAtEpochSec" to installedAtEpochSec,
        "packageByteSize" to packageByteSize
    )
}

data class AnyThemeDescriptor(
    val selection: ThemeSelection,
    val id: String,
    val shortId: String,
    val displayName: String,
    val shortTag: String,
    val subtitle: String,
    val galleryDescription: String,
    val author: String,
    val authorUrl: String?,
    val tier: ThemeTier,
    val isHotLoaded: Boolean,
    val isLightAppearance: Boolean,
    val styleTags: List<ThemeStyleTag>,
    val compatibility: ThemeCompatibility,
    val capabilities: ThemeCapabilities,
    val version: String? = null,
    val sourceKind: HotThemeSourceKind? = null,
    val sourceRepoUrl: String? = null,
    val hasUpdate: Boolean = false,
    val availableUpdateVersion: String? = null
) {
    val primaryStyleTag: ThemeStyleTag? get() = styleTags.firstOrNull()

    companion object {
        fun fromBuiltin(theme: DashboardTheme): AnyThemeDescriptor = AnyThemeDescriptor(
            selection = ThemeSelection.Builtin(theme),
            id = theme.rawValue,
            shortId = theme.rawValue,
            displayName = theme.displayName,
            shortTag = theme.shortTag,
            subtitle = theme.subtitle,
            galleryDescription = theme.themeDescription,
            author = theme.author,
            authorUrl = theme.authorUrl,
            tier = theme.tier,
            isHotLoaded = false,
            isLightAppearance = theme.isLightAppearance,
            styleTags = theme.styleTags,
            compatibility = theme.compatibility,
            capabilities = theme.capabilities
        )

        fun fromHot(
            installed: InstalledHotTheme,
            hasUpdate: Boolean = false,
            availableUpdateVersion: String? = null
        ): AnyThemeDescriptor {
            val m = installed.manifest
            return AnyThemeDescriptor(
                selection = ThemeSelection.Hot(installed.installId),
                id = installed.installId,
                shortId = m.id,
                displayName = m.name,
                shortTag = m.shortTag,
                subtitle = m.subtitle,
                galleryDescription = m.description,
                author = m.author,
                authorUrl = m.authorUrl,
                tier = ThemeTier.COMMUNITY,
                isHotLoaded = true,
                isLightAppearance = m.isLightAppearance,
                styleTags = m.resolvedStyleTags,
                compatibility = m.resolvedCompatibility,
                capabilities = m.resolvedCapabilities,
                version = m.version,
                sourceKind = installed.sourceKind,
                sourceRepoUrl = installed.sourceUrl,
                hasUpdate = hasUpdate,
                availableUpdateVersion = availableUpdateVersion
            )
        }
    }
}

data class ThemeRegistryFileDigest(
    val path: String,
    val sha256: String,
    val size: Int
)

data class ThemeRegistryEntry(
    val installId: String,
    val id: String,
    val name: String,
    val shortTag: String,
    val subtitle: String,
    val description: String,
    val author: String,
    val authorUrl: String?,
    val license: String,
    val version: String,
    val minAppVersion: String?,
    val appearance: String,
    val brands: List<String>,
    val screens: List<String>,
    val tags: List<String>,
    val repo: String,
    val subpath: String,
    val mirrors: List<String>,
    val ref: String,
    val commitSha: String,
    val entryFile: String,
    val entry: String,
    val nitroEntry: String?,
    val previewPath: String?,
    val packageSizeBytes: Int,
    val capabilities: HotThemeCapabilityFlags,
    val files: List<ThemeRegistryFileDigest>
) {
    val resolvedStyleTags: List<ThemeStyleTag>
        get() = tags.mapNotNull { raw ->
            val norm = raw.trim().lowercase().let { if (it == "nav") "navigation" else it }
            ThemeStyleTag.entries.firstOrNull { it.rawValue == norm }
        }.distinct().take(3)

    val resolvedCompatibility: ThemeCompatibility
        get() {
            val lowerBrands = brands.map { it.trim().lowercase() }
            val allBrands = lowerBrands.isEmpty() || lowerBrands.contains("all")
            val resolvedBrands = if (allBrands) DashboardBrand.entries
            else lowerBrands.mapNotNull { r -> DashboardBrand.entries.firstOrNull { it.rawValue == r } }.ifEmpty { DashboardBrand.entries }
            val lowerScreens = screens.map { it.trim().lowercase() }
            val allScreens = lowerScreens.isEmpty() || lowerScreens.contains("all")
            val resolvedScreens = if (allScreens) DashboardScreenSize.entries
            else lowerScreens.mapNotNull { r -> DashboardScreenSize.entries.firstOrNull { it.rawValue == r } }.ifEmpty { DashboardScreenSize.entries }
            return ThemeCompatibility(resolvedBrands, resolvedScreens, allBrands, allScreens)
        }
}

data class ThemeRegistryIndex(
    val schemaVersion: Int = 1,
    val generatedAt: String = "",
    val registryRepo: String = "zyfzsi/NinebotDash-Themes",
    val themes: List<ThemeRegistryEntry> = emptyList()
)

object HotThemeQuota {
    const val MAX_ZIP_BYTES: Int = 12 * 1024 * 1024
    const val MAX_EXTRACTED_BYTES: Int = 25 * 1024 * 1024
    const val MAX_FILE_COUNT: Int = 64
    const val MAX_SWIFT_SOURCE_BYTES: Int = 1_572_864
    const val MAX_SINGLE_IMAGE_BYTES: Int = 2 * 1024 * 1024
    const val MAX_IMAGE_DIMENSION: Int = 2048
    const val MAX_TOTAL_DECODED_RGBA_BYTES: Int = 24 * 1024 * 1024

    val ALLOWED_IMAGE_EXTENSIONS: Set<String> = setOf("png", "jpg", "jpeg", "webp")
    val FORBIDDEN_FONT_EXTENSIONS: Set<String> = setOf("ttf", "otf", "ttc", "woff", "woff2")
}

object HotThemeNaming {
    private val reservedBuiltinIds: Set<String> = buildSet {
        DashboardTheme.entries.forEach { add(it.rawValue.lowercase()) }
        add("bmw")
    }

    fun isValidShortThemeId(id: String): Boolean {
        if (id.length !in 2..32) return false
        if (id[0] !in 'a'..'z') return false
        return id.all { it in 'a'..'z' || it in '0'..'9' || it == '_' }
    }

    fun isReservedBuiltinId(id: String): Boolean =
        reservedBuiltinIds.contains(id.trim().lowercase())

    fun sanitizeOwnerSlug(raw: String?): String {
        if (raw == null) return "local"
        val sb = StringBuilder()
        for (ch in raw.lowercase()) {
            if (ch in 'a'..'z' || ch in '0'..'9' || ch == '_' || ch == '-') {
                sb.append(ch)
            }
            if (sb.length >= 24) break
        }
        val trimmed = sb.toString().trim('-', '_')
        return trimmed.ifEmpty { "local" }
    }

    fun makeInstallId(ownerSlug: String?, shortId: String): String {
        val owner = sanitizeOwnerSlug(ownerSlug)
        val cleanId = shortId.trim().lowercase()
        return "${ThemeSelection.HOT_PREFIX}$owner.$cleanId"
    }
}
