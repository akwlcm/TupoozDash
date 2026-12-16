#!/usr/bin/env python3
# Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
# SPDX-License-Identifier: GPL-3.0-only
# Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).
"""
Deterministic Swift -> Kotlin transpiler & Single-File Theme Auto-Registry for NinebotDash.

Reads all pure-DashCanvas theme files from:
    Sources/NinebotDashCore/Themes/*.swift   (excluding DashCanvas.swift)

Parses `// @ninebot-theme` headers and emits:
  1) Sources/NinebotDashCore/GeneratedThemeRegistry.swift
  2) AndroidApp/core/src/main/kotlin/com/zyfzsi/ninebotdash/core/telemetry/GeneratedThemeRegistry.kt
  3) AndroidApp/app/src/main/java/com/zyfzsi/ninebotdash/renderer/generated/GeneratedThemeDispatch.kt
  4) AndroidApp/app/src/main/java/com/zyfzsi/ninebotdash/renderer/generated/*.kt
  5) Refreshes NinebotDash.xcodeproj/project.pbxproj via Tools/generate_xcodeproj.py

Usage:
    python3 Tools/sync_themes.py           # Generate / sync all Swift & Android theme artifacts
    python3 Tools/sync_themes.py --check   # Exit non-zero if any generated file is out of date
"""
import argparse
import os
import re
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC_DIR = os.path.join(ROOT, "Sources", "NinebotDashCore", "Themes")
COMMUNITY_DIR = os.path.join(SRC_DIR, "Community")
SRC_RES_DIR = os.path.join(ROOT, "Sources", "NinebotDashCore", "Resources")
SWIFT_REGISTRY_PATH = os.path.join(ROOT, "Sources", "NinebotDashCore", "GeneratedThemeRegistry.swift")
KT_CORE_REGISTRY_PATH = os.path.join(
    ROOT, "AndroidApp", "core", "src", "main", "kotlin",
    "com", "zyfzsi", "ninebotdash", "core", "telemetry", "GeneratedThemeRegistry.kt"
)
DST_DIR = os.path.join(
    ROOT, "AndroidApp", "app", "src", "main", "java",
    "com", "zyfzsi", "ninebotdash", "renderer", "generated"
)
KT_DISPATCH_NAME = "GeneratedThemeDispatch.kt"
KT_DISPATCH_PATH = os.path.join(DST_DIR, KT_DISPATCH_NAME)
DST_ASSETS_DIR = os.path.join(
    ROOT, "AndroidApp", "app", "src", "main", "assets", "themes"
)
PACKAGE_NAME = "com.zyfzsi.ninebotdash.renderer.generated"

DEFAULT_LICENSE_HEADER = [
    "// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>",
    "// SPDX-License-Identifier: GPL-3.0-only",
    "// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).",
]


def extract_leading_license_header(lines: list[str]) -> tuple[list[str], list[str]]:
    """Extracts a leading // copyright/SPDX block so generated Kotlin keeps it at line 1 without duplicating it."""
    idx = 0
    block: list[str] = []
    while idx < len(lines) and lines[idx].startswith("//"):
        if lines[idx].strip() == "// @ninebot-theme":
            break
        block.append(lines[idx])
        idx += 1
    if block and any(("SPDX-License-Identifier:" in line or "Copyright" in line) for line in block):
        rest = lines[idx:]
        while rest and not rest[0].strip():
            rest = rest[1:]
        return block, rest
    return list(DEFAULT_LICENSE_HEADER), lines

ALLOWED_BRANDS = {
    "ninebot": ("ninebot", "NINEBOT"),
    "zeeho": ("zeeho", "ZEEHO"),
}
ALLOWED_SCREENS = {
    "4.3inch": ("fourThreeInch", "FOUR_THREE_INCH"),
    "5inch": ("fiveInch", "FIVE_INCH"),
    "6.2inch": ("sixTwoInch", "SIX_TWO_INCH"),
    "7inch": ("sevenInch", "SEVEN_INCH"),
}
ALLOWED_STYLE_TAGS = {
    "racing": ("racing", "RACING"),
    "mechanical": ("mechanical", "MECHANICAL"),
    "scifi": ("scifi", "SCIFI"),
    "minimal": ("minimal", "MINIMAL"),
    "pixel": ("pixel", "PIXEL"),
    "navigation": ("navigation", "NAVIGATION"),
    "nav": ("navigation", "NAVIGATION"),
}
CANONICAL_STYLE_TAGS = ["racing", "mechanical", "scifi", "minimal", "pixel", "navigation"]
BRAND_ORDER = ["ninebot", "zeeho"]
SCREEN_ORDER = ["4.3inch", "5inch", "6.2inch", "7inch"]
GITHUB_URL_RE = re.compile(r"^https://github\.com/[A-Za-z0-9-]+(?:/[A-Za-z0-9._-]+)?$")
THEME_ID_RE = re.compile(r"^[a-z][a-z0-9_]{1,23}$")
SWIFT_IDENT_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")

ENUM_CASE_MAP = {
    "DashFontWeight": {"medium": "MEDIUM", "semibold": "SEMIBOLD", "bold": "BOLD", "heavy": "HEAVY"},
    "DashFontDesign": {"standard": "STANDARD", "mecha": "MECHA", "serifOS": "SERIF_OS"},
    "DashTextAlign": {"left": "LEFT", "center": "CENTER", "right": "RIGHT"},
    "DashLineCap": {"butt": "BUTT", "round": "ROUND", "square": "SQUARE"},
    "DashLineJoin": {"miter": "MITER", "round": "ROUND", "bevel": "BEVEL"},
    "PowerLevel": {
        "unavailable": "UNAVAILABLE", "idle": "IDLE", "regen": "REGEN",
        "eco": "ECO", "sport": "SPORT", "boost": "BOOST", "max": "MAX",
    },
    "TelemetrySource": {
        "demo": "DEMO",
        "gpsIMU": "GPS_IMU",
        "vehicleBLE": "VEHICLE_BLE",
        "externalController": "EXTERNAL_CONTROLLER",
    },
    "VehicleGearSource": {
        "none": "NONE",
        "ninebotBLE": "NINEBOT_BLE",
        "externalController": "EXTERNAL_CONTROLLER",
        "demo": "DEMO",
    },
    "BatterySourceKind": {
        "none": "NONE",
        "demo": "DEMO",
        "vehicleBLE": "VEHICLE_BLE",
        "smartBMS": "SMART_BMS",
        "xiaohaBLE": "XIAOHA_BLE",
        "voltageEstimated": "VOLTAGE_ESTIMATED",
    },
    "NavigationStatus": {
        "idle": "IDLE",
        "planning": "PLANNING",
        "navigating": "NAVIGATING",
        "rerouting": "REROUTING",
        "arrived": "ARRIVED",
        "error": "ERROR",
    },
    "NavigationTravelMode": {
        "electrobike": "ELECTROBIKE",
        "motorcycle": "MOTORCYCLE",
        "bicycling": "BICYCLING",
    },
    "NavigationManeuver": {
        "straight": "STRAIGHT",
        "left": "LEFT",
        "right": "RIGHT",
        "slightLeft": "SLIGHT_LEFT",
        "slightRight": "SLIGHT_RIGHT",
        "sharpLeft": "SHARP_LEFT",
        "sharpRight": "SHARP_RIGHT",
        "uTurn": "U_TURN",
        "roundabout": "ROUNDABOUT",
        "arrive": "ARRIVE",
        "unknown": "UNKNOWN",
    },
    "KeepoutAnchor": {
        "none": "NONE",
        "topRight": "TOP_RIGHT",
        "topLeft": "TOP_LEFT",
        "bottomRight": "BOTTOM_RIGHT",
        "bottomLeft": "BOTTOM_LEFT",
    },
    "UpperLayoutPolicy": {
        "expandHeroWhenNoNav": "EXPAND_HERO_WHEN_NO_NAV",
        "swapUpperLeftWidget": "SWAP_UPPER_LEFT_WIDGET",
    },
    "NavFrameStyle": {
        "seamlessVignette": "SEAMLESS_VIGNETTE",
        "sportBezel": "SPORT_BEZEL",
    },
    "MetricKind": {
        "tripDistance": "TRIP_DISTANCE",
        "maxSpeed": "MAX_SPEED",
        "avgSpeed": "AVG_SPEED",
        "vehicleBattery": "VEHICLE_BATTERY",
        "batteryVoltage": "BATTERY_VOLTAGE",
        "vehicleRange": "VEHICLE_RANGE",
        "peakPower": "PEAK_POWER",
        "clock": "CLOCK",
        "sourceStatus": "SOURCE_STATUS",
        "compassHeading": "COMPASS_HEADING",
        "phoneBattery": "PHONE_BATTERY",
    },
}

TYPE_MAP = {
    "Bool": "Boolean",
    "Bool?": "Boolean?",
    "Double": "Double",
    "Double?": "Double?",
    "Int": "Int",
    "Int?": "Int?",
    "String": "String",
    "String?": "String?",
}


def camel_to_screaming_snake(name: str) -> str:
    s1 = re.sub(r"(.)([A-Z][a-z]+)", r"\1_\2", name)
    return re.sub(r"([a-z0-9])([A-Z])", r"\1_\2", s1).upper()


def parse_bool(raw: str, default: bool) -> bool:
    v = raw.strip().lower()
    if v in ("true", "yes", "1"):
        return True
    if v in ("false", "no", "0"):
        return False
    return default


def esc_str(s: str) -> str:
    return s.replace("\\", "\\\\").replace('"', '\\"')


def parse_brands(raw: str | None, is_community: bool, label: str) -> tuple[list[str], bool]:
    if raw is None or not raw.strip():
        if is_community:
            raise ValueError(
                f"{label}: community theme requires explicit `brands:` header "
                f"(e.g. `brands: all` or `brands: ninebot` or `brands: ninebot, zeeho`)"
            )
        return list(BRAND_ORDER), True
    tokens = [x.strip().lower() for x in raw.split(",") if x.strip()]
    if not tokens:
        raise ValueError(f"{label}: `brands:` must not be empty")
    if "all" in tokens:
        if len(tokens) > 1:
            raise ValueError(f"{label}: `brands: all` cannot be combined with explicit brand names ({raw!r})")
        return list(BRAND_ORDER), True
    invalid = [x for x in tokens if x not in ALLOWED_BRANDS]
    if invalid:
        raise ValueError(
            f"{label}: unsupported brand(s) {invalid!r}; allowed values: all, {', '.join(BRAND_ORDER)}"
        )
    ordered = [b for b in BRAND_ORDER if b in tokens]
    return ordered, False


def parse_screens(raw: str | None, is_community: bool, label: str) -> tuple[list[str], bool]:
    if raw is None or not raw.strip():
        if is_community:
            raise ValueError(
                f"{label}: community theme requires explicit `screens:` header "
                f"(e.g. `screens: all` or `screens: 5inch` or `screens: 4.3inch, 5inch, 7inch`)"
            )
        return list(SCREEN_ORDER), True
    tokens = [x.strip().lower() for x in raw.split(",") if x.strip()]
    if not tokens:
        raise ValueError(f"{label}: `screens:` must not be empty")
    if "all" in tokens:
        if len(tokens) > 1:
            raise ValueError(f"{label}: `screens: all` cannot be combined with explicit screen names ({raw!r})")
        return list(SCREEN_ORDER), True
    invalid = [x for x in tokens if x not in ALLOWED_SCREENS]
    if invalid:
        raise ValueError(
            f"{label}: unsupported screen(s) {invalid!r}; allowed values: all, {', '.join(SCREEN_ORDER)}"
        )
    ordered = [s for s in SCREEN_ORDER if s in tokens]
    return ordered, False


def parse_style_tags(raw: str | None, label: str) -> list[str]:
    if raw is None or not raw.strip():
        return []
    tokens = [x.strip().lower() for x in raw.split(",") if x.strip()]
    invalid = [x for x in tokens if x not in ALLOWED_STYLE_TAGS]
    if invalid:
        raise ValueError(
            f"{label}: unsupported style tag(s) {invalid!r}; allowed values: {', '.join(CANONICAL_STYLE_TAGS)}"
        )
    deduped: list[str] = []
    for tok in tokens:
        canonical = ALLOWED_STYLE_TAGS[tok][0]
        if canonical not in deduped:
            deduped.append(canonical)
    if len(deduped) > 3:
        raise ValueError(f"{label}: `tags:` may declare at most 3 style tags (got {deduped!r})")
    return deduped


def validate_community_source(source: str, rel_path: str, meta: dict) -> None:
    code_lines = [ln.strip() for ln in source.splitlines() if ln.strip() and not ln.strip().startswith("//")]
    code_body = "\n".join(code_lines)

    for ln in code_lines:
        if ln.startswith("import ") and ln != "import Foundation":
            raise ValueError(
                f"{rel_path}: community theme may only `import Foundation` (found `{ln}`)"
            )

    for forbidden, reason in (
        ("drawSolidCard(", "Spec v3.2 frameless rule forbids web-style drawSolidCard"),
        ("drawGlassCard(", "Spec v3.2 frameless rule forbids web-style drawGlassCard"),
    ):
        if forbidden in code_body:
            raise ValueError(f"{rel_path}: forbidden call `{forbidden}` — {reason}")

    if "clipOutKeepouts(" not in code_body and "clipOutNinebotKeepouts(" not in code_body:
        raise ValueError(f"{rel_path}: community theme must call `canvas.clipOutKeepouts()` to protect native overlays")

    if meta["reactive"] and "beginReactiveThemeFrame(" not in code_body:
        raise ValueError(f"{rel_path}: reactive community theme must call `beginReactiveThemeFrame(...)`")


def has_valid_nitro_entry_signature(source: str, nitro_entry_fn: str) -> bool:
    """Checks for `public func <nitroEntry>(canvas: DashCanvas, ctx: NitroEffectContext)` (single or multi-line)."""
    pattern = (
        rf"\bpublic\s+func\s+{re.escape(nitro_entry_fn)}\s*\(\s*"
        r"canvas\s*:\s*DashCanvas\s*,\s*"
        r"ctx\s*:\s*NitroEffectContext\s*\)"
    )
    return bool(re.search(pattern, source, re.S))


def parse_theme_metadata(
    source: str,
    filename: str,
    is_community_dir: bool = False,
    allow_external_nitro_helper: bool = False,
) -> dict | None:
    rel_label = f"Community/{filename}" if is_community_dir else filename
    lines = source.splitlines()
    start_idx = -1
    for idx, line in enumerate(lines):
        if line.strip() == "// @ninebot-theme":
            start_idx = idx
            break
    if start_idx == -1:
        if is_community_dir:
            raise ValueError(f"{rel_label}: every Swift file under Themes/Community/ must declare `// @ninebot-theme`")
        return None

    kv: dict[str, str] = {}
    for line in lines[start_idx + 1 :]:
        s = line.strip()
        if not s.startswith("//"):
            break
        body = s[2:].strip()
        if not body or ":" not in body:
            continue
        k, v = body.split(":", 1)
        kv[k.strip()] = v.strip()

    stem = filename[:-6]
    base_stem = stem[:-5] if stem.endswith("Theme") and len(stem) > 5 else stem
    default_swift_case = base_stem[0].lower() + base_stem[1:]
    swift_case = kv.get("swiftCase") or default_swift_case
    kotlin_case = kv.get("kotlinCase") or camel_to_screaming_snake(swift_case)
    theme_id = kv.get("id", "").strip().lower()
    display_name = kv.get("name", "").strip()
    short_tag = kv.get("shortTag", "").strip()
    subtitle = kv.get("subtitle", "").strip()
    description = kv.get("description", "").strip()
    entry_fn = kv.get("entry") or f"draw{stem}"
    order = int(kv.get("order", "1000" if is_community_dir else "500"))
    aliases_raw = kv.get("legacyAliases", "")
    aliases = [a.strip().lower() for a in aliases_raw.split(",") if a.strip()]

    tier = kv.get("tier", "community" if is_community_dir else "official").strip().lower()
    if tier not in ("official", "community"):
        raise ValueError(f"{rel_label}: `tier:` must be `official` or `community` (got {tier!r})")
    if is_community_dir and tier != "community":
        raise ValueError(f"{rel_label}: files under Themes/Community/ must declare `tier: community`")
    if (not is_community_dir) and tier == "community":
        raise ValueError(f"{rel_label}: community themes must be placed under Sources/NinebotDashCore/Themes/Community/")

    if is_community_dir and order < 1000:
        raise ValueError(f"{rel_label}: community theme `order:` must be >= 1000 (got {order})")
    if (not is_community_dir) and order >= 1000:
        raise ValueError(f"{rel_label}: official theme `order:` must be < 1000 (got {order})")

    appearance = kv.get("appearance", "dark").strip().lower()
    if appearance not in ("dark", "light"):
        raise ValueError(f"{rel_label}: `appearance:` must be `dark` or `light` (got {appearance!r})")

    author = kv.get("author", "" if is_community_dir else "@Fancy").strip()
    author_url = kv.get("authorUrl", "" if is_community_dir else "https://github.com/zyfzsi").strip()
    if not author:
        raise ValueError(f"{rel_label}: `@ninebot-theme` requires non-empty `author:`")
    if len(author) > 24:
        raise ValueError(f"{rel_label}: `author:` must be <= 24 characters (got {len(author)})")
    if author_url and not GITHUB_URL_RE.match(author_url):
        raise ValueError(
            f"{rel_label}: `authorUrl:` must be a valid GitHub URL matching https://github.com/<user> (got {author_url!r})"
        )

    if not theme_id or not display_name or not short_tag or not subtitle:
        raise ValueError(
            f"{rel_label}: @ninebot-theme requires non-empty id, name, shortTag, and subtitle (got {kv})"
        )
    if not THEME_ID_RE.match(theme_id):
        raise ValueError(
            f"{rel_label}: `id:` must match ^[a-z][a-z0-9_]{{1,23}}$ (got {theme_id!r})"
        )
    if len(display_name) > 20:
        raise ValueError(f"{rel_label}: `name:` must be <= 20 characters (got {len(display_name)})")
    if len(short_tag) > 14:
        raise ValueError(f"{rel_label}: `shortTag:` must be <= 14 characters (got {len(short_tag)})")
    if len(subtitle) > 64:
        raise ValueError(f"{rel_label}: `subtitle:` must be <= 64 characters (got {len(subtitle)})")

    if not description:
        if is_community_dir:
            raise ValueError(f"{rel_label}: community theme requires non-empty `description:` for Theme Gallery")
        description = subtitle
    if is_community_dir and len(description) < 10:
        raise ValueError(f"{rel_label}: community theme `description:` should be at least 10 characters")
    if len(description) > 220:
        raise ValueError(f"{rel_label}: `description:` must be <= 220 characters (got {len(description)})")

    brands, supports_all_brands = parse_brands(kv.get("brands"), is_community_dir, rel_label)
    screens, supports_all_screens = parse_screens(kv.get("screens"), is_community_dir, rel_label)
    style_tags = parse_style_tags(kv.get("tags"), rel_label)

    reactive = parse_bool(kv.get("reactive", "true"), True)
    navigation = parse_bool(kv.get("navigation", "true"), True)
    map_backdrop = parse_bool(kv.get("mapBackdrop", "true"), True)
    full_screen_map = parse_bool(kv.get("fullScreenMap", "false"), False)
    continuous_dynamic = parse_bool(kv.get("continuousDynamic", "false"), False)
    requires_ninebot_ble = parse_bool(kv.get("requiresNinebotBLE", "false"), False)
    uses_gear = parse_bool(kv.get("usesGear", "false"), False)
    custom_wallpaper = parse_bool(kv.get("customWallpaper", "false"), False)
    nitro_entry_fn = kv.get("nitroEntry", "").strip()
    nitro_opaque_raw = kv.get("nitroOpaqueTakeover")

    if custom_wallpaper:
        if appearance == "light":
            raise ValueError(
                f"{rel_label}: `customWallpaper: true` is only allowed on dark themes (`appearance: dark`)"
            )
        if full_screen_map:
            raise ValueError(
                f"{rel_label}: `customWallpaper: true` cannot be combined with `fullScreenMap: true`"
            )
        if "drawThemeBackdrop(" not in source:
            raise ValueError(
                f"{rel_label}: theme declaring `customWallpaper: true` must call `drawThemeBackdrop(...)` to paint the backdrop and riding readability scrim"
            )

    if nitro_entry_fn:
        if not SWIFT_IDENT_RE.match(nitro_entry_fn):
            raise ValueError(
                f"{rel_label}: `nitroEntry:` must be a valid Swift/Kotlin identifier (got {nitro_entry_fn!r})"
            )
        if nitro_entry_fn == entry_fn:
            raise ValueError(
                f"{rel_label}: `nitroEntry:` ({nitro_entry_fn!r}) must be a dedicated Nitro function, not `entry:`"
            )
        if not allow_external_nitro_helper and not has_valid_nitro_entry_signature(source, nitro_entry_fn):
            raise ValueError(
                f"{rel_label}: Declared `nitroEntry: {nitro_entry_fn}` must define "
                f"`public func {nitro_entry_fn}(canvas: DashCanvas, ctx: NitroEffectContext)` in {rel_label}"
            )
    if nitro_opaque_raw is not None and not nitro_entry_fn:
        raise ValueError(
            f"{rel_label}: `nitroOpaqueTakeover:` may only be declared alongside `nitroEntry:` "
            f"(the default Nitro effect already manages its own opaque takeover)"
        )
    has_custom_nitro = bool(nitro_entry_fn)
    nitro_opaque_takeover = parse_bool(nitro_opaque_raw, False) if (has_custom_nitro and nitro_opaque_raw is not None) else False

    if requires_ninebot_ble and (supports_all_brands or brands != ["ninebot"]):
        raise ValueError(
            f"{rel_label}: `requiresNinebotBLE: true` themes must declare `brands: ninebot` only (got brands={brands!r}, supportsAllBrands={supports_all_brands})"
        )

    if (supports_all_brands or supports_all_screens or len(screens) > 1 or "zeeho" in brands) and not reactive:
        raise ValueError(
            f"{rel_label}: declaring multi-screen or cross-brand compatibility (`brands`/`screens`) requires `reactive: true`"
        )
    if is_community_dir and (not navigation or not map_backdrop):
        raise ValueError(
            f"{rel_label}: community theme must support pluggable navigation (`navigation: true` and `mapBackdrop: true`)"
        )

    if f"func {entry_fn}(" not in source:
        raise ValueError(f"{rel_label}: Declared entry function `{entry_fn}` not found in {rel_label}")

    meta = {
        "filename": filename,
        "relPath": rel_label,
        "id": theme_id,
        "swiftCase": swift_case,
        "kotlinCase": kotlin_case,
        "tier": tier,
        "order": order,
        "name": display_name,
        "shortTag": short_tag,
        "subtitle": subtitle,
        "description": description,
        "author": author,
        "authorUrl": author_url,
        "appearance": appearance,
        "brands": brands,
        "supportsAllBrands": supports_all_brands,
        "screens": screens,
        "supportsAllScreens": supports_all_screens,
        "styleTags": style_tags,
        "entry": entry_fn,
        "reactive": reactive,
        "navigation": navigation,
        "mapBackdrop": map_backdrop,
        "fullScreenMap": full_screen_map,
        "continuousDynamic": continuous_dynamic,
        "requiresNinebotBLE": requires_ninebot_ble,
        "usesGear": uses_gear,
        "supportsCustomWallpaper": custom_wallpaper,
        "nitroEntry": nitro_entry_fn or None,
        "hasCustomNitroEffect": has_custom_nitro,
        "nitroOpaqueTakeover": nitro_opaque_takeover,
        "legacyAliases": aliases,
    }
    if is_community_dir:
        validate_community_source(source, rel_label, meta)
    return meta


def render_swift_theme_registry(themes: list[dict]) -> str:
    lines: list[str] = [
        *DEFAULT_LICENSE_HEADER,
        "// AUTO-GENERATED by Tools/sync_themes.py from `// @ninebot-theme` headers in Sources/NinebotDashCore/Themes/**/*.swift",
        "// DO NOT EDIT DIRECTLY — add or edit a single `*Theme.swift` file and run `python3 Tools/sync_themes.py`.",
        "",
        "import Foundation",
        "",
        "/// Available visual styles rendered to TFT dashboard screens (auto-registered from single-file themes).",
        "public enum DashboardTheme: String, CaseIterable, Codable, Sendable, Identifiable {",
    ]
    for t in themes:
        lines.append(f'    case {t["swiftCase"]} = "{esc_str(t["id"])}"')

    lines.extend([
        "",
        "    public var id: String { rawValue }",
        "",
        "    public static var officialThemes: [DashboardTheme] {",
        "        allCases.filter { $0.tier == .official }",
        "    }",
        "",
        "    public static var communityThemes: [DashboardTheme] {",
        "        allCases.filter { $0.tier == .community }",
        "    }",
        "",
        "    /// Distribution source tier (official built-in vs community contribution).",
        "    public var tier: ThemeTier {",
        "        switch self {",
    ])
    for t in themes:
        lines.append(f'        case .{t["swiftCase"]}: return .{t["tier"]}')
    lines.extend([
        "        }",
        "    }",
        "",
        "    public var isCommunity: Bool {",
        "        tier == .community",
        "    }",
        "",
        "    /// Whether this theme renders a bright daytime canvas instead of a pure-black keepout backdrop.",
        "    public var isLightAppearance: Bool {",
        "        switch self {",
    ])
    for t in themes:
        l_str = "true" if t["appearance"] == "light" else "false"
        lines.append(f'        case .{t["swiftCase"]}: return {l_str}')
    lines.extend([
        "        }",
        "    }",
        "",
        "    /// Unified capability contract for host scheduling, native multi-screen layout, and dynamic widget mounting.",
        "    public var capabilities: ThemeCapabilities {",
        "        switch self {",
    ])
    for t in themes:
        r_str = "true" if t["reactive"] else "false"
        n_str = "true" if t["navigation"] else "false"
        m_str = "true" if t["mapBackdrop"] else "false"
        c_str = "true" if t["continuousDynamic"] else "false"
        fs_str = "true" if t["fullScreenMap"] else "false"
        rnb_str = "true" if t["requiresNinebotBLE"] else "false"
        ug_str = "true" if t["usesGear"] else "false"
        cn_str = "true" if t["hasCustomNitroEffect"] else "false"
        not_str = "true" if t["nitroOpaqueTakeover"] else "false"
        cw_str = "true" if t["supportsCustomWallpaper"] else "false"
        lines.append(
            f'        case .{t["swiftCase"]}: return ThemeCapabilities(isReactiveLayout: {r_str}, supportsNavigation: {n_str}, usesMapBackdrop: {m_str}, isContinuousDynamic: {c_str}, usesFullScreenMap: {fs_str}, requiresNinebotBLE: {rnb_str}, usesGear: {ug_str}, hasCustomNitroEffect: {cn_str}, nitroOpaqueTakeover: {not_str}, supportsCustomWallpaper: {cw_str})'
        )
    lines.extend([
        "        }",
        "    }",
        "",
        "    /// Explicit vehicle brand and screen-size compatibility declaration.",
        "    public var compatibility: ThemeCompatibility {",
        "        switch self {",
    ])
    for t in themes:
        sw_brands = ", ".join(f".{ALLOWED_BRANDS[b][0]}" for b in t["brands"])
        sw_screens = ", ".join(f".{ALLOWED_SCREENS[s][0]}" for s in t["screens"])
        ab = "true" if t["supportsAllBrands"] else "false"
        asc = "true" if t["supportsAllScreens"] else "false"
        lines.append(
            f'        case .{t["swiftCase"]}: return ThemeCompatibility(brands: [{sw_brands}], screens: [{sw_screens}], supportsAllBrands: {ab}, supportsAllScreens: {asc})'
        )
    lines.extend([
        "        }",
        "    }",
        "",
        "    /// Visual style and primary purpose tags used for gallery filtering.",
        "    public var styleTags: [ThemeStyleTag] {",
        "        switch self {",
    ])
    for t in themes:
        sw_tags = ", ".join(f".{ALLOWED_STYLE_TAGS[tag][0]}" for tag in t["styleTags"])
        lines.append(f'        case .{t["swiftCase"]}: return [{sw_tags}]')
    lines.extend([
        "        }",
        "    }",
        "",
        "    /// Primary style label displayed on compact gallery cards (falls back to `shortTag` if untagged).",
        "    public var primaryStyleLabel: String {",
        "        styleTags.first?.displayName ?? shortTag",
        "    }",
        "",
        "    public var isContinuousDynamic: Bool {",
        "        capabilities.isContinuousDynamic",
        "    }",
        "",
        "    public static func fromSaved(_ raw: String?) -> DashboardTheme? {",
        "        guard let key = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !key.isEmpty else {",
        "            return nil",
        "        }",
    ])
    for t in themes:
        for alias in t["legacyAliases"]:
            lines.append(f'        if key == "{esc_str(alias)}" {{ return .{t["swiftCase"]} }}')
    lines.extend([
        "        return DashboardTheme(rawValue: key)",
        "    }",
        "",
        "    public var displayName: String {",
        "        switch self {",
    ])
    for t in themes:
        lines.append(f'        case .{t["swiftCase"]}: return "{esc_str(t["name"])}"')
    lines.extend([
        "        }",
        "    }",
        "",
        "    public var shortTag: String {",
        "        switch self {",
    ])
    for t in themes:
        lines.append(f'        case .{t["swiftCase"]}: return "{esc_str(t["shortTag"])}"')
    lines.extend([
        "        }",
        "    }",
        "",
        "    public var subtitle: String {",
        "        switch self {",
    ])
    for t in themes:
        lines.append(f'        case .{t["swiftCase"]}: return "{esc_str(t["subtitle"])}"')
    lines.extend([
        "        }",
        "    }",
        "",
        "    /// Rich multi-sentence description presented in the Theme Gallery.",
        "    public var themeDescription: String {",
        "        switch self {",
    ])
    for t in themes:
        lines.append(f'        case .{t["swiftCase"]}: return "{esc_str(t["description"])}"')
    lines.extend([
        "        }",
        "    }",
        "",
        "    /// Author display attribution.",
        "    public var author: String {",
        "        switch self {",
    ])
    for t in themes:
        lines.append(f'        case .{t["swiftCase"]}: return "{esc_str(t["author"])}"')
    lines.extend([
        "        }",
        "    }",
        "",
        "    /// Optional allowlisted GitHub profile URL for the author.",
        "    public var authorURL: String? {",
        "        switch self {",
    ])
    for t in themes:
        if t["authorUrl"]:
            lines.append(f'        case .{t["swiftCase"]}: return "{esc_str(t["authorUrl"])}"')
        else:
            lines.append(f'        case .{t["swiftCase"]}: return nil')
    lines.extend([
        "        }",
        "    }",
        "}",
        "",
        "/// Auto-generated theme draw dispatcher invoked by `DashboardRenderer`.",
        "public func dispatchRegisteredTheme(",
        "    theme: DashboardTheme,",
        "    canvas: DashCanvas,",
        "    powerFX: PowerFXState,",
        "    reactiveFX: ReactiveThemeState,",
        "    snapshot: TelemetrySnapshot",
        ") {",
        "    switch theme {",
    ])
    for t in themes:
        lines.append(
            f'    case .{t["swiftCase"]}: {t["entry"]}(canvas: canvas, powerFX: powerFX, reactiveFX: reactiveFX, s: snapshot)'
        )
    lines.extend([
        "    }",
        "}",
        "",
        "/// Returns true when the active theme's Nitro effect renders a 100% opaque full-screen backdrop",
        "/// at this frame phase, allowing host renderers to skip drawing the underlying theme and weather banner.",
        "public func shouldSkipBaseThemeForNitro(",
        "    theme: DashboardTheme,",
        "    nitroFX: NitroOverlayFXState",
        ") -> Bool {",
        "    if !theme.capabilities.hasCustomNitroEffect {",
        "        return defaultNitroEffectIsFullyOpaque(nitroFX)",
        "    }",
        "    return theme.capabilities.nitroOpaqueTakeover && defaultNitroEffectIsFullyOpaque(nitroFX)",
        "}",
        "",
        "/// Auto-generated Nitro effect dispatcher invoked by `DashboardRenderer`.",
        "/// Themes declaring `// nitroEntry: <func>` render their own Nitro effect; others use `drawDefaultNitroEffect`.",
        "public func dispatchRegisteredNitroEffect(",
        "    theme: DashboardTheme,",
        "    canvas: DashCanvas,",
        "    nitroFX: NitroOverlayFXState,",
        "    powerFX: PowerFXState,",
        "    reactiveFX: ReactiveThemeState,",
        "    snapshot: TelemetrySnapshot",
        ") {",
        "    guard isNitroOverlayFXVisible(nitroFX) else { return }",
        "    let ctx = makeNitroEffectContext(",
        "        canvas: canvas,",
        "        nitroFX: nitroFX,",
        "        powerFX: powerFX,",
        "        reactiveFX: reactiveFX,",
        "        s: snapshot,",
        "        isLightTheme: theme.isLightAppearance",
        "    )",
        "    switch theme {",
    ])
    for t in themes:
        nitro_fn = t["nitroEntry"] or "drawDefaultNitroEffect"
        lines.append(f'    case .{t["swiftCase"]}: {nitro_fn}(canvas: canvas, ctx: ctx)')
    lines.extend([
        "    }",
        "}",
        "",
    ])
    return "\n".join(lines)


def render_kotlin_core_registry(themes: list[dict]) -> str:
    lines: list[str] = [
        *DEFAULT_LICENSE_HEADER,
        "// AUTO-GENERATED by Tools/sync_themes.py from `// @ninebot-theme` headers in Sources/NinebotDashCore/Themes/**/*.swift",
        "// DO NOT EDIT DIRECTLY — add or edit a single `*Theme.swift` file and run `python3 Tools/sync_themes.py`.",
        "",
        "package com.zyfzsi.ninebotdash.core.telemetry",
        "",
        "import java.util.Locale",
        "",
        "/** Available visual styles rendered to TFT dashboard screens (auto-registered from single-file themes). */",
        "enum class DashboardTheme(",
        "    val rawValue: String,",
        "    val displayName: String,",
        "    val subtitle: String,",
        "    val shortTag: String,",
        "    val themeDescription: String,",
        "    val tier: ThemeTier,",
        "    val author: String,",
        "    val authorUrl: String?,",
        "    val isLightAppearance: Boolean",
        ") {",
    ]
    for idx, t in enumerate(themes):
        sep = ";" if idx == len(themes) - 1 else ","
        tier_kt = "ThemeTier.COMMUNITY" if t["tier"] == "community" else "ThemeTier.OFFICIAL"
        url_kt = f'"{esc_str(t["authorUrl"])}"' if t["authorUrl"] else "null"
        light_kt = "true" if t["appearance"] == "light" else "false"
        lines.append(
            f'    {t["kotlinCase"]}("{esc_str(t["id"])}", "{esc_str(t["name"])}", "{esc_str(t["subtitle"])}", "{esc_str(t["shortTag"])}", "{esc_str(t["description"])}", {tier_kt}, "{esc_str(t["author"])}", {url_kt}, {light_kt}){sep}'
        )

    lines.extend([
        "",
        "    val isCommunity: Boolean",
        "        get() = tier == ThemeTier.COMMUNITY",
        "",
        "    val capabilities: ThemeCapabilities",
        "        get() = when (this) {",
    ])
    for t in themes:
        r_str = "true" if t["reactive"] else "false"
        n_str = "true" if t["navigation"] else "false"
        m_str = "true" if t["mapBackdrop"] else "false"
        c_str = "true" if t["continuousDynamic"] else "false"
        fs_str = "true" if t["fullScreenMap"] else "false"
        rnb_str = "true" if t["requiresNinebotBLE"] else "false"
        ug_str = "true" if t["usesGear"] else "false"
        cn_str = "true" if t["hasCustomNitroEffect"] else "false"
        not_str = "true" if t["nitroOpaqueTakeover"] else "false"
        cw_str = "true" if t["supportsCustomWallpaper"] else "false"
        lines.append(
            f'            {t["kotlinCase"]} -> ThemeCapabilities(isReactiveLayout = {r_str}, supportsNavigation = {n_str}, usesMapBackdrop = {m_str}, isContinuousDynamic = {c_str}, usesFullScreenMap = {fs_str}, requiresNinebotBLE = {rnb_str}, usesGear = {ug_str}, hasCustomNitroEffect = {cn_str}, nitroOpaqueTakeover = {not_str}, supportsCustomWallpaper = {cw_str})'
        )
    lines.extend([
        "        }",
        "",
        "    val compatibility: ThemeCompatibility",
        "        get() = when (this) {",
    ])
    for t in themes:
        kt_brands = ", ".join(f"DashboardBrand.{ALLOWED_BRANDS[b][1]}" for b in t["brands"])
        kt_screens = ", ".join(f"DashboardScreenSize.{ALLOWED_SCREENS[s][1]}" for s in t["screens"])
        ab = "true" if t["supportsAllBrands"] else "false"
        asc = "true" if t["supportsAllScreens"] else "false"
        lines.append(
            f'            {t["kotlinCase"]} -> ThemeCompatibility(brands = listOf({kt_brands}), screens = listOf({kt_screens}), supportsAllBrands = {ab}, supportsAllScreens = {asc})'
        )
    lines.extend([
        "        }",
        "",
        "    val styleTags: List<ThemeStyleTag>",
        "        get() = when (this) {",
    ])
    for t in themes:
        if t["styleTags"]:
            kt_tags = ", ".join(f"ThemeStyleTag.{ALLOWED_STYLE_TAGS[tag][1]}" for tag in t["styleTags"])
            lines.append(f'            {t["kotlinCase"]} -> listOf({kt_tags})')
        else:
            lines.append(f'            {t["kotlinCase"]} -> emptyList()')
    lines.extend([
        "        }",
        "",
        "    val primaryStyleLabel: String",
        "        get() = styleTags.firstOrNull()?.displayName ?: shortTag",
        "",
        "    val isContinuousDynamic: Boolean",
        "        get() = capabilities.isContinuousDynamic",
        "",
        "    companion object {",
        "        val officialThemes: List<DashboardTheme>",
        "            get() = entries.filter { it.tier == ThemeTier.OFFICIAL }",
        "",
        "        val communityThemes: List<DashboardTheme>",
        "            get() = entries.filter { it.tier == ThemeTier.COMMUNITY }",
        "",
        "        fun fromRaw(raw: String?): DashboardTheme? {",
        "            val key = raw?.trim()?.lowercase(Locale.US) ?: return null",
    ])
    for t in themes:
        for alias in t["legacyAliases"]:
            lines.append(f'            if (key == "{esc_str(alias)}") return {t["kotlinCase"]}')
    lines.extend([
        "            return entries.firstOrNull { it.rawValue == key }",
        "        }",
        "    }",
        "}",
        "",
    ])
    return "\n".join(lines)


def render_kotlin_theme_dispatch(themes: list[dict]) -> str:
    lines: list[str] = [
        *DEFAULT_LICENSE_HEADER,
        "// AUTO-GENERATED by Tools/sync_themes.py from `// @ninebot-theme` headers in Sources/NinebotDashCore/Themes/*.swift",
        "// DO NOT EDIT DIRECTLY — add or edit a single `*Theme.swift` file and run `python3 Tools/sync_themes.py`.",
        "",
        f"package {PACKAGE_NAME}",
        "",
        "import com.zyfzsi.ninebotdash.core.telemetry.DashboardTheme",
        "import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySnapshot",
        "import com.zyfzsi.ninebotdash.renderer.DashCanvas",
        "",
        "fun dispatchGeneratedTheme(",
        "    theme: DashboardTheme,",
        "    canvas: DashCanvas,",
        "    powerFX: PowerFXState,",
        "    reactiveFX: ReactiveThemeState,",
        "    s: TelemetrySnapshot",
        ") {",
        "    when (theme) {",
    ]
    for t in themes:
        lines.append(
            f'        DashboardTheme.{t["kotlinCase"]} -> {t["entry"]}(canvas = canvas, powerFX = powerFX, reactiveFX = reactiveFX, s = s)'
        )
    lines.extend([
        "    }",
        "}",
        "",
        "fun shouldSkipBaseThemeForNitro(",
        "    theme: DashboardTheme,",
        "    nitroFX: NitroOverlayFXState",
        "): Boolean {",
        "    if (!theme.capabilities.hasCustomNitroEffect) {",
        "        return defaultNitroEffectIsFullyOpaque(nitroFX)",
        "    }",
        "    return theme.capabilities.nitroOpaqueTakeover && defaultNitroEffectIsFullyOpaque(nitroFX)",
        "}",
        "",
        "fun dispatchGeneratedNitroEffect(",
        "    theme: DashboardTheme,",
        "    canvas: DashCanvas,",
        "    nitroFX: NitroOverlayFXState,",
        "    powerFX: PowerFXState,",
        "    reactiveFX: ReactiveThemeState,",
        "    s: TelemetrySnapshot",
        ") {",
        "    if (!isNitroOverlayFXVisible(nitroFX)) return",
        "    val ctx = makeNitroEffectContext(",
        "        canvas = canvas,",
        "        nitroFX = nitroFX,",
        "        powerFX = powerFX,",
        "        reactiveFX = reactiveFX,",
        "        s = s,",
        "        isLightTheme = theme.isLightAppearance",
        "    )",
        "    when (theme) {",
    ])
    for t in themes:
        nitro_fn = t["nitroEntry"] or "drawDefaultNitroEffect"
        lines.append(f'        DashboardTheme.{t["kotlinCase"]} -> {nitro_fn}(canvas = canvas, ctx = ctx)')
    lines.extend([
        "    }",
        "}",
        "",
    ])
    return "\n".join(lines)


def map_type(t: str) -> str:
    t = t.strip()
    if t.startswith("[") and t.endswith("]?"):
        return f"List<{map_type(t[1:-2])}>?"
    if t.startswith("[") and t.endswith("]"):
        return f"List<{map_type(t[1:-1])}>"
    return TYPE_MAP.get(t, t)


def split_top_level(s: str, sep: str = ",") -> list[str]:
    parts: list[str] = []
    buf: list[str] = []
    depth_p = depth_b = depth_c = 0
    in_str = False
    i = 0
    while i < len(s):
        ch = s[i]
        if in_str:
            buf.append(ch)
            if ch == "\\" and i + 1 < len(s):
                i += 1
                buf.append(s[i])
            elif ch == '"':
                in_str = False
        else:
            if ch == '"':
                in_str = True
                buf.append(ch)
            elif ch == "(":
                depth_p += 1
                buf.append(ch)
            elif ch == ")":
                depth_p -= 1
                buf.append(ch)
            elif ch == "[":
                depth_b += 1
                buf.append(ch)
            elif ch == "]":
                depth_b -= 1
                buf.append(ch)
            elif ch == "{":
                depth_c += 1
                buf.append(ch)
            elif ch == "}":
                depth_c -= 1
                buf.append(ch)
            elif ch == sep and depth_p == 0 and depth_b == 0 and depth_c == 0:
                parts.append("".join(buf))
                buf = []
            else:
                buf.append(ch)
        i += 1
    tail = "".join(buf)
    if tail or parts:
        parts.append(tail)
    return parts


def find_matching_paren(s: str, open_idx: int) -> int:
    depth = 0
    in_str = False
    i = open_idx
    while i < len(s):
        ch = s[i]
        if in_str:
            if ch == "\\" and i + 1 < len(s):
                i += 1
            elif ch == '"':
                in_str = False
        else:
            if ch == '"':
                in_str = True
            elif ch == "(":
                depth += 1
            elif ch == ")":
                depth -= 1
                if depth == 0:
                    return i
        i += 1
    return -1


def convert_string_interpolations(expr: str) -> str:
    r"""Converts Swift `"foo \(bar) baz"` into Kotlin `"foo ${bar} baz"` cleanly."""
    out: list[str] = []
    i = 0
    in_str = False
    while i < len(expr):
        ch = expr[i]
        if not in_str:
            if ch == '"':
                in_str = True
            out.append(ch)
            i += 1
            continue
        if ch == "\\" and i + 1 < len(expr) and expr[i + 1] == "(":
            end = find_matching_paren(expr, i + 1)
            if end != -1:
                inner = convert_expr(expr[i + 2 : end])
                out.append("${" + inner + "}")
                i = end + 1
                continue
        if ch == "\\" and i + 1 < len(expr):
            out.append(ch)
            out.append(expr[i + 1])
            i += 2
            continue
        if ch == '"':
            in_str = False
        out.append(ch)
        i += 1
    return "".join(out)


def convert_ternaries(expr: str) -> str:
    """Converts Swift ternary `cond ? a : b` (at any nesting level) to Kotlin `if (cond) a else b`."""
    depth_p = depth_b = depth_c = 0
    in_str = False
    q_idx = -1
    i = 0
    while i < len(expr):
        ch = expr[i]
        if in_str:
            if ch == "\\" and i + 1 < len(expr):
                i += 1
            elif ch == '"':
                in_str = False
        else:
            if ch == '"':
                in_str = True
            elif ch == "(":
                depth_p += 1
            elif ch == ")":
                depth_p -= 1
            elif ch == "[":
                depth_b += 1
            elif ch == "]":
                depth_b -= 1
            elif ch == "{":
                depth_c += 1
            elif ch == "}":
                depth_c -= 1
            elif ch == "?" and depth_p == 0 and depth_b == 0 and depth_c == 0:
                prev_ch = expr[i - 1] if i > 0 else " "
                next_ch = expr[i + 1] if i + 1 < len(expr) else " "
                if prev_ch.isspace() and next_ch.isspace():
                    q_idx = i
                    break
        i += 1

    if q_idx == -1:
        return transform_inside_delimiters(expr, convert_ternaries)

    depth_p = depth_b = depth_c = 0
    nested_q = 0
    in_str = False
    c_idx = -1
    i = q_idx + 1
    while i < len(expr):
        ch = expr[i]
        if in_str:
            if ch == "\\" and i + 1 < len(expr):
                i += 1
            elif ch == '"':
                in_str = False
        else:
            if ch == '"':
                in_str = True
            elif ch == "(":
                depth_p += 1
            elif ch == ")":
                depth_p -= 1
            elif ch == "[":
                depth_b += 1
            elif ch == "]":
                depth_b -= 1
            elif ch == "{":
                depth_c += 1
            elif ch == "}":
                depth_c -= 1
            elif depth_p == 0 and depth_b == 0 and depth_c == 0:
                prev_ch = expr[i - 1] if i > 0 else " "
                next_ch = expr[i + 1] if i + 1 < len(expr) else " "
                if ch == "?" and prev_ch.isspace() and next_ch.isspace():
                    nested_q += 1
                elif ch == ":" and prev_ch.isspace() and next_ch.isspace():
                    if nested_q == 0:
                        c_idx = i
                        break
                    nested_q -= 1
        i += 1

    if c_idx == -1:
        return expr

    cond = convert_ternaries(expr[:q_idx].strip())
    then_branch = convert_ternaries(expr[q_idx + 1 : c_idx].strip())
    else_branch = convert_ternaries(expr[c_idx + 1 :].strip())
    return f"if ({cond}) {then_branch} else {else_branch}"


def transform_inside_delimiters(s: str, fn) -> str:
    out: list[str] = []
    i = 0
    in_str = False
    while i < len(s):
        ch = s[i]
        if in_str:
            out.append(ch)
            if ch == "\\" and i + 1 < len(s):
                i += 1
                out.append(s[i])
            elif ch == '"':
                in_str = False
            i += 1
            continue
        if ch == '"':
            in_str = True
            out.append(ch)
            i += 1
        elif ch == "(":
            end = find_matching_paren(s, i)
            if end != -1:
                inner = s[i + 1 : end]
                parts = split_top_level(inner, ",")
                new_parts = []
                for p in parts:
                    m = re.match(r"^(\s*[A-Za-z_][A-Za-z0-9_]*\s*(?::|=(?!=))\s*)(.*)$", p, re.S)
                    if m and not p.strip().startswith("if "):
                        new_parts.append(m.group(1) + fn(m.group(2)))
                    else:
                        new_parts.append(fn(p))
                out.append("(" + ",".join(new_parts) + ")")
                i = end + 1
            else:
                out.append(ch)
                i += 1
        else:
            out.append(ch)
            i += 1
    return "".join(out)


def convert_call_named_args_and_lists(expr: str) -> str:
    """Converts Swift `foo(a: x, b: y)` -> `foo(a = x, b = y)` and `[a, b]` -> `listOf(a, b)`."""
    out: list[str] = []
    i = 0
    in_str = False
    while i < len(expr):
        ch = expr[i]
        if in_str:
            out.append(ch)
            if ch == "\\" and i + 1 < len(expr):
                i += 1
                out.append(expr[i])
            elif ch == '"':
                in_str = False
            i += 1
            continue

        if ch == '"':
            in_str = True
            out.append(ch)
            i += 1
            continue

        if ch == "[":
            immediate_prev = "".join(out)[-1] if out else ""
            depth = 0
            k = i
            s_in = False
            while k < len(expr):
                c2 = expr[k]
                if s_in:
                    if c2 == "\\" and k + 1 < len(expr):
                        k += 1
                    elif c2 == '"':
                        s_in = False
                else:
                    if c2 == '"':
                        s_in = True
                    elif c2 == "[":
                        depth += 1
                    elif c2 == "]":
                        depth -= 1
                        if depth == 0:
                            break
                k += 1
            if k < len(expr) and depth == 0:
                inner = expr[i + 1 : k]
                is_index = immediate_prev.isalnum() or immediate_prev in (")", "]", "_")
                if is_index:
                    out.append("[" + convert_call_named_args_and_lists(inner) + "]")
                else:
                    stripped = inner.strip()
                    if stripped == "":
                        out.append("mutableListOf()")
                    else:
                        items = [convert_call_named_args_and_lists(x.strip()) for x in split_top_level(inner, ",")]
                        out.append("listOf(" + ", ".join(items) + ")")
                i = k + 1
                continue

        if ch == "(":
            end = find_matching_paren(expr, i)
            if end != -1:
                prev_non_ws = ""
                j = len(out) - 1
                while j >= 0 and out[j].isspace():
                    j -= 1
                if j >= 0:
                    prev_non_ws = out[j][-1]
                preceding = "".join(out).rstrip()
                is_ctrl = bool(re.search(r"\b(if|while|when)\s*$", preceding))
                is_call = (not is_ctrl) and (prev_non_ws.isalnum() or prev_non_ws in ("_", ")"))
                inner = expr[i + 1 : end]
                if is_call:
                    parts = split_top_level(inner, ",")
                    new_parts = []
                    for p in parts:
                        m = re.match(r"^(\s*)([A-Za-z_][A-Za-z0-9_]*)\s*:\s*(.*)$", p, re.S)
                        if m:
                            ws, label, val = m.group(1), m.group(2), m.group(3)
                            new_parts.append(f"{ws}{label} = {convert_call_named_args_and_lists(val)}")
                        else:
                            new_parts.append(convert_call_named_args_and_lists(p))
                    out.append("(" + ",".join(new_parts) + ")")
                else:
                    out.append("(" + convert_call_named_args_and_lists(inner) + ")")
                i = end + 1
                continue

        out.append(ch)
        i += 1
    return "".join(out)


def replace_identifiers_outside_strings(expr: str) -> str:
    """Applies safe token-level Swift -> Kotlin mappings outside string literals."""
    parts = re.split(r'("(?:\\.|[^"\\])*")', expr)
    for idx in range(0, len(parts), 2):
        seg = parts[idx]
        seg = seg.replace("??", "?:")
        seg = re.sub(r"\bnil\b", "null", seg)
        for enum_name, cases in ENUM_CASE_MAP.items():
            for sw_case, kt_case in cases.items():
                seg = re.sub(rf"\b{enum_name}\.{sw_case}\b", f"{enum_name}.{kt_case}", seg)
        seg = re.sub(r"\b(text|parts\.value|speedText|bat\.percentText|pctStr|pctText)\.count\b", r"\1.length", seg)
        seg = re.sub(r"\.count\b", ".size", seg)
        seg = re.sub(r"\.isEmpty\b", ".isEmpty()", seg)
        seg = re.sub(r"\.append\(", ".add(", seg)
        parts[idx] = seg
    return "".join(parts)


def convert_expr(expr: str) -> str:
    s = expr.strip()
    if not s:
        return s
    s = convert_string_interpolations(s)
    s = convert_ternaries(s)
    s = convert_call_named_args_and_lists(s)
    s = replace_identifiers_outside_strings(s)
    return s


def convert_params(param_str: str) -> str:
    if not param_str.strip():
        return ""
    out: list[str] = []
    for raw in split_top_level(param_str, ","):
        p = raw.strip()
        if not p:
            continue
        m = re.match(r"^(?:_\s+|[A-Za-z_][A-Za-z0-9_]*\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*:\s*([^=]+?)(?:\s*=\s*(.+))?$", p)
        if not m:
            raise ValueError(f"Unsupported Swift parameter syntax: {p!r}")
        name = m.group(1)
        kt_type = map_type(m.group(2))
        default_val = m.group(3)
        if default_val is not None:
            out.append(f"{name}: {kt_type} = {convert_expr(default_val)}")
        else:
            out.append(f"{name}: {kt_type}")
    return ", ".join(out)


def join_multiline_statements(lines: list[str]) -> list[tuple[str, str]]:
    """Joins balanced multi-line Swift statements/declarations while preserving leading indentation."""
    merged: list[tuple[str, str]] = []
    i = 0
    while i < len(lines):
        raw = lines[i]
        stripped = raw.strip()
        if not stripped or stripped.startswith("//"):
            merged.append((raw[: len(raw) - len(raw.lstrip())], stripped))
            i += 1
            continue

        indent = raw[: len(raw) - len(raw.lstrip())]
        parts = [stripped]
        dp = db = 0
        in_s = False
        in_escape = False
        in_comment = False

        def scan_chunk(chunk: str) -> None:
            nonlocal dp, db, in_s, in_escape, in_comment
            if in_comment:
                return
            k = 0
            n = len(chunk)
            while k < n:
                c = chunk[k]
                if in_s:
                    if in_escape:
                        in_escape = False
                    elif c == "\\":
                        in_escape = True
                    elif c == '"':
                        in_s = False
                else:
                    if c == '"':
                        in_s = True
                    elif c == "/" and k + 1 < n and chunk[k + 1] == "/":
                        in_comment = True
                        return
                    elif c == "(":
                        dp += 1
                    elif c == ")":
                        dp -= 1
                    elif c == "[":
                        db += 1
                    elif c == "]":
                        db -= 1
                k += 1

        scan_chunk(stripped)
        tail = stripped

        def needs_more() -> bool:
            if dp > 0 or db > 0:
                return True
            return tail.endswith((" ?", " :", "&&", "||", "+", "-", "*", "/"))

        while True:
            if needs_more() and i + 1 < len(lines):
                i += 1
                nxt = lines[i].strip()
                if nxt.startswith("//"):
                    continue
                parts.append(nxt)
                scan_chunk(" " + nxt)
                if nxt:
                    tail = " " + nxt
                continue
            if i + 1 < len(lines):
                nxt = lines[i + 1].strip()
                if nxt.startswith(("? ", ": ", "&& ", "|| ")):
                    i += 1
                    parts.append(nxt)
                    scan_chunk(" " + nxt)
                    if nxt:
                        tail = " " + nxt
                    continue
            break
        merged.append((indent, " ".join(parts)))
        i += 1
    return merged


def transpile_swift_theme(source: str, filename: str) -> str:
    raw_lines = source.splitlines()
    license_header, body_lines = extract_leading_license_header(raw_lines)
    stmts = join_multiline_statements(body_lines)

    needs_nav_imports = any(
        token in source
        for token in (
            "NavigationHUDState",
            "NavigationManeuver",
            "NavigationMapPoint",
            "NavigationStatus",
            "NavigationTravelMode",
        )
    )
    out: list[str] = [
        *license_header,
        f"// AUTO-GENERATED by Tools/sync_themes.py from Sources/NinebotDashCore/Themes/{filename}",
        "// DO NOT EDIT DIRECTLY — edit the Swift source and run `python3 Tools/sync_themes.py`.",
        "",
        f"package {PACKAGE_NAME}",
        "",
        "import com.zyfzsi.ninebotdash.core.battery.BatterySourceKind",
    ]
    if needs_nav_imports:
        out.extend([
            "import com.zyfzsi.ninebotdash.core.navigation.NavigationHUDState",
            "import com.zyfzsi.ninebotdash.core.navigation.NavigationManeuver",
            "import com.zyfzsi.ninebotdash.core.navigation.NavigationMapPoint",
            "import com.zyfzsi.ninebotdash.core.navigation.NavigationStatus",
            "import com.zyfzsi.ninebotdash.core.navigation.NavigationTravelMode",
        ])
    out.extend([
        "import com.zyfzsi.ninebotdash.core.telemetry.DashboardTheme",
        "import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySnapshot",
        "import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySource",
        "import com.zyfzsi.ninebotdash.core.telemetry.TirePressureReading",
        "import com.zyfzsi.ninebotdash.core.telemetry.VehicleGearReading",
        "import com.zyfzsi.ninebotdash.core.telemetry.VehicleGearSource",
        "import com.zyfzsi.ninebotdash.core.telemetry.WallpaperPresentation",
        "import com.zyfzsi.ninebotdash.renderer.*",
        "",
    ])

    block_stack: list[str] = []
    if_let_counter = 0
    kotlin_reserved = {"val", "var", "fun", "object", "when", "in", "is", "as"}
    i = 0
    while i < len(stmts):
        indent, stmt = stmts[i]

        if not stmt:
            out.append("")
            i += 1
            continue

        if stmt == "import Foundation":
            i += 1
            continue

        if stmt.startswith("//"):
            out.append(f"{indent}{stmt}")
            i += 1
            continue

        m_struct = re.match(r"^(public|private|internal)?\s*struct\s+([A-Za-z_][A-Za-z0-9_]*)(?:\s*:[^{]+)?\s*\{$", stmt)
        if m_struct:
            vis = m_struct.group(1) or ""
            name = m_struct.group(2)
            kt_vis = "private " if vis == "private" else ""
            fields: list[str] = []
            computed: list[tuple[str, str]] = []
            i += 1
            while i < len(stmts):
                f_ind, f_stmt = stmts[i]
                if f_stmt == "}":
                    break
                if not f_stmt or f_stmt.startswith("//"):
                    i += 1
                    continue
                m_prop = re.match(r"^(?:public\s+)?(let|var)\s+([A-Za-z_][A-Za-z0-9_]*)\s*:\s*([^={]+?)(?:\s*=\s*(.+))?$", f_stmt)
                m_comp = re.match(r"^(?:public\s+)?var\s+([A-Za-z_][A-Za-z0-9_]*)\s*:\s*([^{]+?)\s*\{\s*(.+?)\s*\}$", f_stmt)
                if m_comp:
                    computed.append((f"val {m_comp.group(1)}: {map_type(m_comp.group(2))} get() = {convert_expr(m_comp.group(3))}", f_ind))
                elif m_prop:
                    kw = "val" if m_prop.group(1) == "let" else "var"
                    pname = m_prop.group(2)
                    ptype = map_type(m_prop.group(3))
                    pval = m_prop.group(4)
                    if pval is not None:
                        fields.append(f"    {kw} {pname}: {ptype} = {convert_expr(pval)}")
                    else:
                        fields.append(f"    {kw} {pname}: {ptype}")
                else:
                    raise ValueError(f"{filename}: Unsupported struct member: {f_stmt!r}")
                i += 1
            if computed:
                out.append(f"{indent}{kt_vis}data class {name}(")
                out.append(",\n".join(fields))
                out.append(f"{indent}) {{")
                for c_line, _ in computed:
                    out.append(f"{indent}    {c_line}")
                out.append(f"{indent}}}")
            else:
                out.append(f"{indent}{kt_vis}data class {name}(")
                out.append(",\n".join(fields))
                out.append(f"{indent})")
            i += 1
            continue

        m_class = re.match(r"^(public|private|internal)?\s*(?:final\s+)?class\s+([A-Za-z_][A-Za-z0-9_]*)\s*\{$", stmt)
        if m_class:
            vis = m_class.group(1) or ""
            name = m_class.group(2)
            kt_vis = "private " if vis == "private" else ""
            out.append(f"{indent}{kt_vis}class {name} {{")
            block_stack.append("class")
            i += 1
            continue

        if re.match(r"^(?:public\s+)?init\(\)\s*\{\s*\}$", stmt) and block_stack and block_stack[-1] == "class":
            i += 1
            continue

        m_enum = re.match(r"^(public|private|internal)?\s*enum\s+([A-Za-z_][A-Za-z0-9_]*)(?:\s*:[^{]+)?\s*\{$", stmt)
        if m_enum:
            vis = m_enum.group(1) or ""
            name = m_enum.group(2)
            kt_vis = "private " if vis == "private" else ""
            cases: list[str] = []
            body_lines: list[tuple[str, str]] = []
            i += 1
            depth = 1
            while i < len(stmts) and depth > 0:
                e_ind, e_stmt = stmts[i]
                if e_stmt == "}" and depth == 1:
                    break
                if depth == 1 and re.match(r"^case\s+([A-Za-z_][A-Za-z0-9_]*)$", e_stmt):
                    c_name = e_stmt.split()[1]
                    cases.append(ENUM_CASE_MAP.get(name, {}).get(c_name, c_name.upper()))
                else:
                    body_lines.append((e_ind, e_stmt))
                    depth += e_stmt.count("{") - e_stmt.count("}")
                i += 1
            out.append(f"{indent}{kt_vis}enum class {name} {{")
            if body_lines:
                out.append(f"{indent}    " + ", ".join(cases) + ";")
                j = 0
                while j < len(body_lines):
                    b_ind, b_stmt = body_lines[j]
                    m_var = re.match(r"^(?:public\s+)?var\s+([A-Za-z_][A-Za-z0-9_]*)\s*:\s*([^{]+?)\s*\{$", b_stmt)
                    if m_var:
                        out.append(f"{b_ind}val {m_var.group(1)}: {map_type(m_var.group(2))}")
                        out.append(f"{b_ind}    get() = when (this) {{")
                        j += 1
                        while j < len(body_lines):
                            s_ind, s_stmt = body_lines[j]
                            if s_stmt == "}":
                                if j + 1 < len(body_lines) and body_lines[j + 1][1] == "}":
                                    j += 1
                                break
                            m_case = re.match(r"^case\s+(.+?):\s*return\s+(.+)$", s_stmt)
                            if m_case:
                                lhs = replace_identifiers_outside_strings(m_case.group(1).strip())
                                rhs = convert_expr(m_case.group(2))
                                out.append(f"{b_ind}        {lhs} -> {rhs}")
                            j += 1
                        out.append(f"{b_ind}    }}")
                    j += 1
            else:
                out.append(f"{indent}    " + ", ".join(cases))
            out.append(f"{indent}}}")
            i += 1
            continue

        m_func = re.match(
            r"^(public|private|internal)?\s*func\s+([A-Za-z_][A-Za-z0-9_]*)\s*\((.*)\)\s*(?:->\s*([^{]+?))?\s*\{$",
            stmt,
        )
        if m_func:
            vis = m_func.group(1) or ""
            fname = m_func.group(2)
            params = convert_params(m_func.group(3))
            ret = m_func.group(4)
            kt_vis = "private " if vis == "private" else ""
            ret_sig = f": {map_type(ret)}" if ret else ""
            out.append(f"{indent}{kt_vis}fun {fname}({params}){ret_sig} {{")
            block_stack.append("other")
            i += 1
            continue

        m_sw = re.match(r"^switch\s+(.+?)\s*\{$", stmt)
        if m_sw:
            out.append(f"{indent}when ({convert_expr(m_sw.group(1))}) {{")
            block_stack.append("switch")
            i += 1
            continue

        if block_stack and block_stack[-1] == "switch":
            m_case = re.match(r"^case\s+(.+?):\s*(.+)$", stmt)
            if m_case:
                lhs = convert_expr(m_case.group(1))
                rhs = convert_expr(m_case.group(2))
                out.append(f"{indent}{lhs} -> {rhs}")
                i += 1
                continue
            m_def = re.match(r"^default:\s*(.+)$", stmt)
            if m_def:
                out.append(f"{indent}else -> {convert_expr(m_def.group(1))}")
                i += 1
                continue

        m_gl = re.match(r"^guard\s+let\s+([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.+?)\s+else\s*\{\s*(.+?)\s*\}$", stmt)
        if m_gl:
            out.append(f"{indent}val {m_gl.group(1)} = {convert_expr(m_gl.group(2))} ?: {convert_expr(m_gl.group(3))}")
            i += 1
            continue

        m_gl_m = re.match(r"^guard\s+let\s+([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.+?)\s+else\s*\{$", stmt)
        if m_gl_m:
            vname = m_gl_m.group(1)
            vexpr = convert_expr(m_gl_m.group(2))
            body_stmts: list[str] = []
            i += 1
            while i < len(stmts) and stmts[i][1] != "}":
                body_stmts.append(convert_expr(stmts[i][1]))
                i += 1
            if len(body_stmts) == 1:
                out.append(f"{indent}val {vname} = {vexpr} ?: {body_stmts[0]}")
            else:
                out.append(f"{indent}val {vname} = {vexpr} ?: run {{ " + "; ".join(body_stmts) + " }")
            i += 1
            continue

        m_g = re.match(r"^guard\s+(.+?)\s+else\s*\{\s*(.+?)\s*\}$", stmt)
        if m_g:
            out.append(f"{indent}if (!({convert_expr(m_g.group(1))})) {{ {convert_expr(m_g.group(2))} }}")
            i += 1
            continue

        m_ifl = re.match(r"^if\s+let\s+([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.+?)\s*\{$", stmt)
        if m_ifl:
            if_let_counter += 1
            tmp = f"_opt{if_let_counter}"
            vname = m_ifl.group(1)
            vexpr = convert_expr(m_ifl.group(2))
            out.append(f"{indent}val {tmp} = {vexpr}")
            out.append(f"{indent}if ({tmp} != null) {{")
            out.append(f"{indent}    val {vname} = {tmp}")
            block_stack.append("other")
            i += 1
            continue

        m_elif = re.match(r"^\}\s*else\s+if\s+(.+?)\s*\{$", stmt)
        if m_elif:
            out.append(f"{indent}}} else if ({convert_expr(m_elif.group(1))}) {{")
            i += 1
            continue

        if re.match(r"^\}\s*else\s*\{$", stmt):
            out.append(f"{indent}}} else {{")
            i += 1
            continue

        m_if = re.match(r"^if\s+(.+?)\s*\{$", stmt)
        if m_if:
            out.append(f"{indent}if ({convert_expr(m_if.group(1))}) {{")
            block_stack.append("other")
            i += 1
            continue

        m_wh = re.match(r"^while\s+(.+?)\s*\{$", stmt)
        if m_wh:
            out.append(f"{indent}while ({convert_expr(m_wh.group(1))}) {{")
            block_stack.append("other")
            i += 1
            continue

        m_for_u = re.match(r"^for\s+([A-Za-z_][A-Za-z0-9_]*)\s+in\s+(.+?)\.\.<(.+?)\s*\{$", stmt)
        if m_for_u:
            out.append(f"{indent}for ({m_for_u.group(1)} in {convert_expr(m_for_u.group(2))} until {convert_expr(m_for_u.group(3))}) {{")
            block_stack.append("other")
            i += 1
            continue

        m_for_i = re.match(r"^for\s+([A-Za-z_][A-Za-z0-9_]*)\s+in\s+(.+?)\.\.\.(.+?)\s*\{$", stmt)
        if m_for_i:
            out.append(f"{indent}for ({m_for_i.group(1)} in {convert_expr(m_for_i.group(2))}..{convert_expr(m_for_i.group(3))}) {{")
            block_stack.append("other")
            i += 1
            continue

        m_for_in = re.match(r"^for\s+([A-Za-z_][A-Za-z0-9_]*)\s+in\s+(.+?)\s*\{$", stmt)
        if m_for_in:
            vname = m_for_in.group(1)
            if vname in kotlin_reserved:
                raise ValueError(f"{filename}: Avoid Kotlin keyword {vname!r} as loop variable")
            out.append(f"{indent}for ({vname} in {convert_expr(m_for_in.group(2))}) {{")
            block_stack.append("other")
            i += 1
            continue

        if stmt == "}":
            if block_stack:
                block_stack.pop()
            out.append(f"{indent}}}")
            i += 1
            continue

        m_decl = re.match(
            r"^(?:(public|private)\s+)?(let|var)\s+([A-Za-z_][A-Za-z0-9_]*)(?:\s*:\s*([^=]+?))?(?:\s*=\s*(.+))?$",
            stmt,
        )
        if m_decl:
            vis = m_decl.group(1) or ""
            kw = "val" if m_decl.group(2) == "let" else "var"
            vname = m_decl.group(3)
            if vname == "_" and m_decl.group(5) is not None:
                out.append(f"{indent}{convert_expr(m_decl.group(5))}")
                i += 1
                continue
            if vname in kotlin_reserved:
                raise ValueError(f"{filename}: Avoid Kotlin keyword {vname!r} as variable name")
            vtype = m_decl.group(4)
            vinit = m_decl.group(5)
            kt_vis = "private " if vis == "private" else ""
            if vtype is not None:
                kt_t = map_type(vtype)
                if vinit is not None and vinit.strip() == "[]" and kt_t.startswith("List<") and kt_t.endswith(">"):
                    elem_t = kt_t[5:-1]
                    out.append(f"{indent}{kt_vis}val {vname} = mutableListOf<{elem_t}>()")
                elif vinit is not None:
                    out.append(f"{indent}{kt_vis}{kw} {vname}: {kt_t} = {convert_expr(vinit)}")
                else:
                    out.append(f"{indent}{kt_vis}{kw} {vname}: {kt_t}")
            else:
                out.append(f"{indent}{kt_vis}{kw} {vname} = {convert_expr(vinit or '')}")
            i += 1
            continue

        m_assign = re.match(r"^([A-Za-z_][A-Za-z0-9_.\[\]]*)\s*(\+=|-=|\*=|/=|=(?!=))\s*(.+)$", stmt)
        if m_assign:
            out.append(f"{indent}{m_assign.group(1)} {m_assign.group(2)} {convert_expr(m_assign.group(3))}")
            i += 1
            continue

        if stmt.startswith("return "):
            out.append(f"{indent}return {convert_expr(stmt[7:])}")
        elif stmt == "return":
            out.append(f"{indent}return")
        else:
            out.append(f"{indent}{convert_expr(stmt)}")
        i += 1

    return "\n".join(out) + "\n"


def sync_or_check_file(path: str, content: str, check: bool, drifted: list[str]) -> bool:
    existing = ""
    if os.path.exists(path):
        with open(path, "r", encoding="utf-8") as f:
            existing = f.read()
    if existing == content:
        return False
    rel = os.path.relpath(path, ROOT)
    if check:
        drifted.append(rel)
    else:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            f.write(content)
        print(f"[sync_themes] generated {rel}")
    return True


def main() -> int:
    parser = argparse.ArgumentParser(description="Sync NinebotDash Swift themes -> Registry & Android Kotlin")
    parser.add_argument("--check", action="store_true", help="Verify generated Swift/Kotlin files match Swift sources")
    parser.add_argument("--list-themes", action="store_true", help="Print discovered theme metadata as TSV (id, tier, relPath, author, brands, screens)")
    args = parser.parse_args()

    # Collect Swift sources from root Themes/ (official + shared helpers) and Themes/Community/
    # Each entry: (basename, full_path, rel_path_under_themes, is_community_dir)
    source_entries: list[tuple[str, str, str, bool]] = []
    seen_basenames: dict[str, str] = {}

    for f in sorted(os.listdir(SRC_DIR)):
        full = os.path.join(SRC_DIR, f)
        if os.path.isfile(full) and f.endswith(".swift") and f != "DashCanvas.swift":
            source_entries.append((f, full, f, False))
            seen_basenames[f] = f

    if os.path.isdir(COMMUNITY_DIR):
        for f in sorted(os.listdir(COMMUNITY_DIR)):
            full = os.path.join(COMMUNITY_DIR, f)
            if os.path.isfile(full) and f.endswith(".swift"):
                if f in seen_basenames:
                    raise ValueError(
                        f"Filename collision between Themes/{seen_basenames[f]} and Themes/Community/{f}"
                    )
                rel = f"Community/{f}"
                source_entries.append((f, full, rel, True))
                seen_basenames[f] = rel

    if not source_entries:
        print(f"No theme Swift files found in {SRC_DIR}", file=sys.stderr)
        return 1

    # 1. Discover & validate `@ninebot-theme` metadata headers
    themes: list[dict] = []
    sources_by_rel: dict[str, str] = {}
    seen_ids: set[str] = set()
    seen_swift: set[str] = set()
    seen_kt: set[str] = set()

    for basename, full_path, rel_path, is_comm in source_entries:
        with open(full_path, "r", encoding="utf-8") as f:
            src_text = f.read()
        sources_by_rel[rel_path] = src_text
        meta = parse_theme_metadata(
            src_text,
            basename,
            is_community_dir=is_comm,
            allow_external_nitro_helper=(not is_comm),
        )
        if meta is not None:
            if meta["id"] in seen_ids:
                raise ValueError(f"Duplicate @ninebot-theme id {meta['id']!r} in {rel_path}")
            if meta["swiftCase"] in seen_swift:
                raise ValueError(f"Duplicate @ninebot-theme swiftCase {meta['swiftCase']!r} in {rel_path}")
            if meta["kotlinCase"] in seen_kt:
                raise ValueError(f"Duplicate @ninebot-theme kotlinCase {meta['kotlinCase']!r} in {rel_path}")
            seen_ids.add(meta["id"])
            seen_swift.add(meta["swiftCase"])
            seen_kt.add(meta["kotlinCase"])
            themes.append(meta)

    official_shared_sources = "\n".join(
        sources_by_rel[rel] for _, _, rel, is_comm in source_entries if not is_comm
    )
    for meta in themes:
        nitro_fn = meta["nitroEntry"]
        if nitro_fn and meta["tier"] == "official":
            if not has_valid_nitro_entry_signature(official_shared_sources, nitro_fn):
                raise ValueError(
                    f"{meta['relPath']}: Declared `nitroEntry: {nitro_fn}` must define "
                    f"`public func {nitro_fn}(canvas: DashCanvas, ctx: NitroEffectContext)`"
                )

    if not themes:
        print("No `// @ninebot-theme` declarations found in Sources/NinebotDashCore/Themes/**/*.swift", file=sys.stderr)
        return 1

    themes.sort(key=lambda t: (0 if t["tier"] == "official" else 1, t["order"], t["id"]))

    if args.list_themes:
        for t in themes:
            brands_str = "all" if t["supportsAllBrands"] else ",".join(t["brands"])
            screens_str = "all" if t["supportsAllScreens"] else ",".join(t["screens"])
            print(f"{t['id']}\t{t['tier']}\t{t['relPath']}\t{t['author']}\t{brands_str}\t{screens_str}")
        return 0

    ENUM_CASE_MAP["DashboardTheme"] = {t["swiftCase"]: t["kotlinCase"] for t in themes}

    os.makedirs(DST_DIR, exist_ok=True)
    drifted: list[str] = []

    # 2. Emit Swift & Kotlin Theme Registries + Android Theme Dispatcher
    sync_or_check_file(SWIFT_REGISTRY_PATH, render_swift_theme_registry(themes), args.check, drifted)
    sync_or_check_file(KT_CORE_REGISTRY_PATH, render_kotlin_core_registry(themes), args.check, drifted)
    sync_or_check_file(KT_DISPATCH_PATH, render_kotlin_theme_dispatch(themes), args.check, drifted)

    # 3. Transpile all Swift theme & widget files -> Android Kotlin
    expected_kts = {basename[:-6] + ".kt" for basename, _, _, _ in source_entries}
    expected_kts.add(KT_DISPATCH_NAME)

    for basename, _, rel_path, _ in source_entries:
        kt_name = basename[:-6] + ".kt"
        dst_path = os.path.join(DST_DIR, kt_name)
        kt_text = transpile_swift_theme(sources_by_rel[rel_path], rel_path)
        sync_or_check_file(dst_path, kt_text, args.check, drifted)

    for existing_kt in sorted(os.listdir(DST_DIR)):
        if existing_kt.endswith(".kt") and existing_kt not in expected_kts:
            stale_path = os.path.join(DST_DIR, existing_kt)
            if args.check:
                drifted.append(f"stale:{existing_kt}")
            else:
                os.remove(stale_path)
                print(f"[sync_themes] removed stale {os.path.relpath(stale_path, ROOT)}")

    # 4. Sync optional theme image resources if present (and prune stale Android theme assets)
    synced_assets = 0
    expected_assets: set[str] = set()
    if os.path.isdir(SRC_RES_DIR):
        for dirpath, _, filenames in os.walk(SRC_RES_DIR):
            rel_sub = os.path.relpath(dirpath, SRC_RES_DIR)
            sub_lower = "" if rel_sub == "." else rel_sub.lower()
            for fname in sorted(filenames):
                if not fname.lower().endswith((".png", ".jpg", ".jpeg", ".webp", ".ttf", ".otf")):
                    continue
                src_asset = os.path.join(dirpath, fname)
                dst_dir = os.path.join(DST_ASSETS_DIR, sub_lower) if sub_lower else DST_ASSETS_DIR
                dst_asset = os.path.join(dst_dir, fname)
                expected_assets.add(os.path.normpath(dst_asset))
                synced_assets += 1
                if args.check:
                    if not os.path.exists(dst_asset):
                        drifted.append(os.path.relpath(dst_asset, ROOT))
                    else:
                        with open(src_asset, "rb") as f1, open(dst_asset, "rb") as f2:
                            if f1.read() != f2.read():
                                drifted.append(os.path.relpath(dst_asset, ROOT))
                else:
                    os.makedirs(dst_dir, exist_ok=True)
                    shutil.copy2(src_asset, dst_asset)
                    print(f"[sync_themes] asset {os.path.relpath(src_asset, ROOT)} -> {os.path.relpath(dst_asset, ROOT)}")

    if os.path.isdir(DST_ASSETS_DIR):
        for dirpath, _, filenames in os.walk(DST_ASSETS_DIR, topdown=False):
            for fname in sorted(filenames):
                if not fname.lower().endswith((".png", ".jpg", ".jpeg", ".webp", ".ttf", ".otf")):
                    continue
                full_dst = os.path.normpath(os.path.join(dirpath, fname))
                if full_dst not in expected_assets:
                    rel_stale = os.path.relpath(full_dst, ROOT)
                    if args.check:
                        drifted.append(f"stale:{rel_stale}")
                    else:
                        os.remove(full_dst)
                        print(f"[sync_themes] removed stale asset {rel_stale}")
            if os.path.normpath(dirpath) != os.path.normpath(DST_ASSETS_DIR) and not os.listdir(dirpath):
                if not args.check:
                    os.rmdir(dirpath)

    # 5. Keep Xcode project sources synchronized when generating
    xcodeproj_script = os.path.join(ROOT, "Tools", "generate_xcodeproj.py")
    pbxproj_path = os.path.join(ROOT, "NinebotDash.xcodeproj", "project.pbxproj")
    if not args.check and os.path.exists(xcodeproj_script):
        old_pbx = ""
        if os.path.exists(pbxproj_path):
            with open(pbxproj_path, "r", encoding="utf-8") as f:
                old_pbx = f.read()
        subprocess.run([sys.executable, xcodeproj_script], check=True, stdout=subprocess.DEVNULL)
        with open(pbxproj_path, "r", encoding="utf-8") as f:
            new_pbx = f.read()
        if old_pbx != new_pbx:
            print("[sync_themes] updated NinebotDash.xcodeproj/project.pbxproj")

    official_count = sum(1 for t in themes if t["tier"] == "official")
    community_count = sum(1 for t in themes if t["tier"] == "community")
    if args.check:
        if drifted:
            print(f"Theme drift detected in: {', '.join(drifted)}. Run `python3 Tools/sync_themes.py`.", file=sys.stderr)
            return 1
        print(
            f"[sync_themes] OK: {len(themes)} registered themes ({official_count} official, {community_count} community), "
            f"{len(source_entries)} Android theme files, and {synced_assets} theme assets are in sync."
        )
    else:
        print(
            f"[sync_themes] Synced {len(themes)} registered themes "
            f"({official_count} official, {community_count} community): {', '.join(t['id'] for t in themes)}"
        )
    return 0


if __name__ == "__main__":
    sys.exit(main())
