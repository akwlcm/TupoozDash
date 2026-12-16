// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Identifies either a statically compiled built-in `DashboardTheme` or a dynamically loaded hot theme.
public enum ThemeSelection: Equatable, Hashable, Sendable {
    case builtin(DashboardTheme)
    case hot(String)

    public static let hotPrefix = "hot."

    /// Canonical string persisted in `UserDefaults` / `SharedPreferences` (`nd_theme`).
    public var storageKey: String {
        switch self {
        case .builtin(let theme):
            return theme.rawValue
        case .hot(let installId):
            return installId
        }
    }

    public var builtinTheme: DashboardTheme? {
        if case .builtin(let theme) = self { return theme }
        return nil
    }

    public var hotInstallId: String? {
        if case .hot(let installId) = self { return installId }
        return nil
    }

    public var isHotLoaded: Bool {
        if case .hot = self { return true }
        return false
    }

    /// Resolves a persisted theme key while guaranteeing built-in theme IDs & legacy aliases
    /// can never be shadowed by hot-loaded themes.
    public static func fromSaved(
        _ raw: String?,
        isInstalledHotTheme: (String) -> Bool = { _ in false }
    ) -> ThemeSelection {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return .builtin(.cyberSport)
        }
        if let builtin = DashboardTheme.fromSaved(trimmed) {
            return .builtin(builtin)
        }
        if trimmed.hasPrefix(hotPrefix), isInstalledHotTheme(trimmed) {
            return .hot(trimmed)
        }
        return .builtin(.cyberSport)
    }
}

/// Origin channel of an installed hot-loaded theme.
public enum HotThemeSourceKind: String, Codable, Equatable, Sendable {
    case registry = "registry"
    case git = "git"
    case zip = "zip"
    case directory = "directory"

    public var displayName: String {
        switch self {
        case .registry: return "主题市场"
        case .git: return "Git 仓库"
        case .zip: return "ZIP 离线包"
        case .directory: return "本地目录"
        }
    }
}

/// Normalized manifest describing a hot-loadable theme package (`theme.json` Schema v1
/// or synthesized from a single-file `// @ninebot-theme` header).
public struct HotThemeManifest: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let id: String
    public let version: String
    public let minAppVersion: String?
    public let name: String
    public let shortTag: String
    public let subtitle: String
    public let description: String
    public let author: String
    public let authorUrl: String?
    public let license: String
    public let appearance: String
    public let brands: [String]
    public let screens: [String]
    public let tags: [String]
    public let entryFile: String
    public let entry: String
    public let nitroEntry: String?
    public let preview: String?
    public let assets: [String]
    public let capabilities: HotThemeCapabilityFlags
    public let mirrors: [String]

    public init(
        schemaVersion: Int = HotThemeManifest.currentSchemaVersion,
        id: String,
        version: String = "1.0.0",
        minAppVersion: String? = nil,
        name: String,
        shortTag: String,
        subtitle: String,
        description: String,
        author: String,
        authorUrl: String? = nil,
        license: String = "GPL-3.0-only",
        appearance: String = "dark",
        brands: [String] = ["all"],
        screens: [String] = ["all"],
        tags: [String] = [],
        entryFile: String,
        entry: String,
        nitroEntry: String? = nil,
        preview: String? = nil,
        assets: [String] = [],
        capabilities: HotThemeCapabilityFlags = HotThemeCapabilityFlags(),
        mirrors: [String] = []
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.version = version
        self.minAppVersion = minAppVersion
        self.name = name
        self.shortTag = shortTag
        self.subtitle = subtitle
        self.description = description
        self.author = author
        self.authorUrl = authorUrl
        self.license = license
        self.appearance = appearance
        self.brands = brands
        self.screens = screens
        self.tags = tags
        self.entryFile = entryFile
        self.entry = entry
        self.nitroEntry = nitroEntry
        self.preview = preview
        self.assets = assets
        self.capabilities = capabilities
        self.mirrors = mirrors
    }

    public var isLightAppearance: Bool {
        appearance.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "light"
    }

    public var resolvedStyleTags: [ThemeStyleTag] {
        var result: [ThemeStyleTag] = []
        for raw in tags {
            let key = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let normalized = key == "nav" ? "navigation" : key
            if let tag = ThemeStyleTag(rawValue: normalized), !result.contains(tag) {
                result.append(tag)
            }
            if result.count >= 3 { break }
        }
        return result
    }

    public var resolvedCompatibility: ThemeCompatibility {
        let lowerBrands = brands.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        let allBrands = lowerBrands.isEmpty || lowerBrands.contains("all")
        let resolvedBrands: [DashboardBrand]
        if allBrands {
            resolvedBrands = DashboardBrand.allCases
        } else {
            let parsed = lowerBrands.compactMap { DashboardBrand(rawValue: $0) }
            resolvedBrands = parsed.isEmpty ? DashboardBrand.allCases : parsed
        }

        let lowerScreens = screens.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        let allScreens = lowerScreens.isEmpty || lowerScreens.contains("all")
        let resolvedScreens: [DashboardScreenSize]
        if allScreens {
            resolvedScreens = DashboardScreenSize.allCases
        } else {
            let parsed = lowerScreens.compactMap { DashboardScreenSize(rawValue: $0) }
            resolvedScreens = parsed.isEmpty ? DashboardScreenSize.allCases : parsed
        }

        return ThemeCompatibility(
            brands: resolvedBrands,
            screens: resolvedScreens,
            supportsAllBrands: allBrands,
            supportsAllScreens: allScreens
        )
    }

    public var resolvedCapabilities: ThemeCapabilities {
        let hasNitro = (nitroEntry?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
        return ThemeCapabilities(
            isReactiveLayout: capabilities.reactive,
            supportsNavigation: capabilities.navigation,
            usesMapBackdrop: capabilities.mapBackdrop,
            isContinuousDynamic: capabilities.continuousDynamic,
            usesFullScreenMap: capabilities.fullScreenMap,
            requiresNinebotBLE: capabilities.requiresNinebotBLE,
            usesGear: capabilities.usesGear,
            hasCustomNitroEffect: hasNitro,
            nitroOpaqueTakeover: hasNitro && capabilities.nitroOpaqueTakeover,
            supportsCustomWallpaper: capabilities.customWallpaper
        )
    }
}

public struct HotThemeCapabilityFlags: Codable, Equatable, Sendable {
    public let reactive: Bool
    public let navigation: Bool
    public let mapBackdrop: Bool
    public let continuousDynamic: Bool
    public let fullScreenMap: Bool
    public let requiresNinebotBLE: Bool
    public let usesGear: Bool
    public let nitroOpaqueTakeover: Bool
    public let customWallpaper: Bool

    public init(
        reactive: Bool = true,
        navigation: Bool = true,
        mapBackdrop: Bool = true,
        continuousDynamic: Bool = false,
        fullScreenMap: Bool = false,
        requiresNinebotBLE: Bool = false,
        usesGear: Bool = false,
        nitroOpaqueTakeover: Bool = false,
        customWallpaper: Bool = false
    ) {
        self.reactive = reactive
        self.navigation = navigation
        self.mapBackdrop = mapBackdrop
        self.continuousDynamic = continuousDynamic
        self.fullScreenMap = fullScreenMap
        self.requiresNinebotBLE = requiresNinebotBLE
        self.usesGear = usesGear
        self.nitroOpaqueTakeover = nitroOpaqueTakeover
        self.customWallpaper = customWallpaper
    }
}

/// Installed hot theme record persisted by `HotThemeStore`.
public struct InstalledHotTheme: Codable, Equatable, Sendable, Identifiable {
    public let installId: String
    public let manifest: HotThemeManifest
    public let sourceKind: HotThemeSourceKind
    public let sourceURL: String?
    public let sourceSubpath: String?
    public let sourceRef: String?
    public let commitSha: String?
    public let sourceSha256: String
    public let installedAtEpochSec: Double
    public let packageByteSize: Int

    public var id: String { installId }

    public init(
        installId: String,
        manifest: HotThemeManifest,
        sourceKind: HotThemeSourceKind,
        sourceURL: String? = nil,
        sourceSubpath: String? = nil,
        sourceRef: String? = nil,
        commitSha: String? = nil,
        sourceSha256: String,
        installedAtEpochSec: Double,
        packageByteSize: Int
    ) {
        self.installId = installId
        self.manifest = manifest
        self.sourceKind = sourceKind
        self.sourceURL = sourceURL
        self.sourceSubpath = sourceSubpath
        self.sourceRef = sourceRef
        self.commitSha = commitSha
        self.sourceSha256 = sourceSha256
        self.installedAtEpochSec = installedAtEpochSec
        self.packageByteSize = packageByteSize
    }
}

/// Unified theme descriptor bridging statically compiled `DashboardTheme` cases and installed hot themes.
public struct AnyThemeDescriptor: Equatable, Sendable, Identifiable {
    public let selection: ThemeSelection
    public let id: String
    public let shortId: String
    public let displayName: String
    public let shortTag: String
    public let subtitle: String
    public let galleryDescription: String
    public let author: String
    public let authorURL: String?
    public let tier: ThemeTier
    public let isHotLoaded: Bool
    public let isLightAppearance: Bool
    public let styleTags: [ThemeStyleTag]
    public let compatibility: ThemeCompatibility
    public let capabilities: ThemeCapabilities
    public let version: String?
    public let sourceKind: HotThemeSourceKind?
    public let sourceRepoURL: String?
    public let hasUpdate: Bool
    public let availableUpdateVersion: String?

    public init(builtin theme: DashboardTheme) {
        self.selection = .builtin(theme)
        self.id = theme.rawValue
        self.shortId = theme.rawValue
        self.displayName = theme.displayName
        self.shortTag = theme.shortTag
        self.subtitle = theme.subtitle
        self.galleryDescription = theme.themeDescription
        self.author = theme.author
        self.authorURL = theme.authorURL
        self.tier = theme.tier
        self.isHotLoaded = false
        self.isLightAppearance = theme.isLightAppearance
        self.styleTags = theme.styleTags
        self.compatibility = theme.compatibility
        self.capabilities = theme.capabilities
        self.version = nil
        self.sourceKind = nil
        self.sourceRepoURL = nil
        self.hasUpdate = false
        self.availableUpdateVersion = nil
    }

    public init(
        hot installed: InstalledHotTheme,
        hasUpdate: Bool = false,
        availableUpdateVersion: String? = nil
    ) {
        let m = installed.manifest
        self.selection = .hot(installed.installId)
        self.id = installed.installId
        self.shortId = m.id
        self.displayName = m.name
        self.shortTag = m.shortTag
        self.subtitle = m.subtitle
        self.galleryDescription = m.description
        self.author = m.author
        self.authorURL = m.authorUrl
        self.tier = .community
        self.isHotLoaded = true
        self.isLightAppearance = m.isLightAppearance
        self.styleTags = m.resolvedStyleTags
        self.compatibility = m.resolvedCompatibility
        self.capabilities = m.resolvedCapabilities
        self.version = m.version
        self.sourceKind = installed.sourceKind
        self.sourceRepoURL = installed.sourceURL
        self.hasUpdate = hasUpdate
        self.availableUpdateVersion = availableUpdateVersion
    }

    public var primaryStyleTag: ThemeStyleTag? {
        styleTags.first
    }
}

/// Verified per-file digest entry published inside `dist/index.v1.json`.
public struct ThemeRegistryFileDigest: Codable, Equatable, Sendable {
    public let path: String
    public let sha256: String
    public let size: Int

    public init(path: String, sha256: String, size: Int) {
        self.path = path
        self.sha256 = sha256
        self.size = size
    }
}

/// Single theme catalog entry aggregated in `NinebotDash-Themes`'s `dist/index.v1.json`.
public struct ThemeRegistryEntry: Codable, Equatable, Sendable, Identifiable {
    public let installId: String
    public let id: String
    public let name: String
    public let shortTag: String
    public let subtitle: String
    public let description: String
    public let author: String
    public let authorUrl: String?
    public let license: String
    public let version: String
    public let minAppVersion: String?
    public let appearance: String
    public let brands: [String]
    public let screens: [String]
    public let tags: [String]
    public let repo: String
    public let subpath: String
    public let mirrors: [String]
    public let ref: String
    public let commitSha: String
    public let entryFile: String
    public let entry: String
    public let nitroEntry: String?
    public let previewPath: String?
    public let packageSizeBytes: Int
    public let capabilities: HotThemeCapabilityFlags
    public let files: [ThemeRegistryFileDigest]

    public init(
        installId: String,
        id: String,
        name: String,
        shortTag: String,
        subtitle: String,
        description: String,
        author: String,
        authorUrl: String? = nil,
        license: String = "GPL-3.0-only",
        version: String = "1.0.0",
        minAppVersion: String? = nil,
        appearance: String = "dark",
        brands: [String] = ["all"],
        screens: [String] = ["all"],
        tags: [String] = [],
        repo: String,
        subpath: String = "",
        mirrors: [String] = [],
        ref: String = "main",
        commitSha: String = "",
        entryFile: String,
        entry: String,
        nitroEntry: String? = nil,
        previewPath: String? = nil,
        packageSizeBytes: Int = 0,
        capabilities: HotThemeCapabilityFlags = HotThemeCapabilityFlags(),
        files: [ThemeRegistryFileDigest] = []
    ) {
        self.installId = installId
        self.id = id
        self.name = name
        self.shortTag = shortTag
        self.subtitle = subtitle
        self.description = description
        self.author = author
        self.authorUrl = authorUrl
        self.license = license
        self.version = version
        self.minAppVersion = minAppVersion
        self.appearance = appearance
        self.brands = brands
        self.screens = screens
        self.tags = tags
        self.repo = repo
        self.subpath = subpath
        self.mirrors = mirrors
        self.ref = ref
        self.commitSha = commitSha
        self.entryFile = entryFile
        self.entry = entry
        self.nitroEntry = nitroEntry
        self.previewPath = previewPath
        self.packageSizeBytes = packageSizeBytes
        self.capabilities = capabilities
        self.files = files
    }

    public var stableKey: String { installId }

    public var resolvedStyleTags: [ThemeStyleTag] {
        var result: [ThemeStyleTag] = []
        for raw in tags {
            let key = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let normalized = key == "nav" ? "navigation" : key
            if let tag = ThemeStyleTag(rawValue: normalized), !result.contains(tag) {
                result.append(tag)
            }
            if result.count >= 3 { break }
        }
        return result
    }

    public var resolvedCompatibility: ThemeCompatibility {
        let lowerBrands = brands.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        let allBrands = lowerBrands.isEmpty || lowerBrands.contains("all")
        let resolvedBrands = allBrands ? DashboardBrand.allCases : lowerBrands.compactMap { DashboardBrand(rawValue: $0) }
        let lowerScreens = screens.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        let allScreens = lowerScreens.isEmpty || lowerScreens.contains("all")
        let resolvedScreens = allScreens ? DashboardScreenSize.allCases : lowerScreens.compactMap { DashboardScreenSize(rawValue: $0) }
        return ThemeCompatibility(
            brands: resolvedBrands.isEmpty ? DashboardBrand.allCases : resolvedBrands,
            screens: resolvedScreens.isEmpty ? DashboardScreenSize.allCases : resolvedScreens,
            supportsAllBrands: allBrands,
            supportsAllScreens: allScreens
        )
    }
}

/// Top-level JSON document served by `zyfzsi/NinebotDash-Themes` (`dist/index.v1.json`).
public struct ThemeRegistryIndex: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let generatedAt: String
    public let registryRepo: String
    public let themes: [ThemeRegistryEntry]

    public init(
        schemaVersion: Int = 1,
        generatedAt: String = "",
        registryRepo: String = "zyfzsi/NinebotDash-Themes",
        themes: [ThemeRegistryEntry] = []
    ) {
        self.schemaVersion = schemaVersion
        self.generatedAt = generatedAt
        self.registryRepo = registryRepo
        self.themes = themes
    }
}

/// Hard resource & security limits shared across ZIP extraction, Git downloads, and local directory imports.
public enum HotThemeQuota {
    public static let maxZipBytes: Int = 12 * 1024 * 1024
    public static let maxExtractedBytes: Int = 25 * 1024 * 1024
    public static let maxFileCount: Int = 64
    public static let maxSwiftSourceBytes: Int = 1_572_864
    public static let maxSingleImageBytes: Int = 2 * 1024 * 1024
    public static let maxImageDimension: Int = 2048
    public static let maxTotalDecodedImageRGBABytes: Int = 24 * 1024 * 1024

    public static let allowedImageExtensions: Set<String> = ["png", "jpg", "jpeg", "webp"]
    public static let forbiddenFontExtensions: Set<String> = ["ttf", "otf", "ttc", "woff", "woff2"]
}

/// Canonical install ID generator protecting built-in IDs and isolating multi-author namespaces.
public enum HotThemeNaming {
    private static let reservedBuiltinIds: Set<String> = {
        var set = Set(DashboardTheme.allCases.map { $0.rawValue.lowercased() })
        set.insert("bmw")
        return set
    }()

    public static func isValidShortThemeId(_ id: String) -> Bool {
        guard id.count >= 2 && id.count <= 32 else { return false }
        let scalars = Array(id.unicodeScalars)
        guard let first = scalars.first, first.value >= 97 && first.value <= 122 else { return false }
        for s in scalars {
            let v = s.value
            let ok = (v >= 97 && v <= 122) || (v >= 48 && v <= 57) || v == 95
            if !ok { return false }
        }
        return true
    }

    public static func isReservedBuiltinId(_ id: String) -> Bool {
        reservedBuiltinIds.contains(id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    public static func sanitizeOwnerSlug(_ raw: String?) -> String {
        guard let raw else { return "local" }
        var out = ""
        for ch in raw.lowercased() {
            if (ch >= "a" && ch <= "z") || (ch >= "0" && ch <= "9") || ch == "_" || ch == "-" {
                out.append(ch)
            }
            if out.count >= 24 { break }
        }
        let trimmed = out.trimmingCharacters(in: CharacterSet(charactersIn: "-_"))
        return trimmed.isEmpty ? "local" : trimmed
    }

    public static func makeInstallId(ownerSlug: String?, shortId: String) -> String {
        let owner = sanitizeOwnerSlug(ownerSlug)
        let cleanId = shortId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return "\(ThemeSelection.hotPrefix)\(owner).\(cleanId)"
    }
}
