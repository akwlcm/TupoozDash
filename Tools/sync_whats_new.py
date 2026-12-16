#!/usr/bin/env python3
# Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
# SPDX-License-Identifier: GPL-3.0-only
# Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).
"""
Single-source What's New generator & release guard for NinebotDash.

Reads `WHATS_NEW.json` at the repository root and emits deterministic 1:1 Swift & Kotlin catalogs:
  1) Sources/NinebotDashCore/GeneratedWhatsNew.swift
  2) AndroidApp/core/src/main/kotlin/com/zyfzsi/ninebotdash/core/whatsnew/GeneratedWhatsNew.kt

Usage:
    python3 Tools/sync_whats_new.py           # Generate Swift & Kotlin What's New catalogs
    python3 Tools/sync_whats_new.py --check   # Verify generated files & enforce version parity across iOS/Android
"""
from __future__ import annotations

import argparse
import json
import os
import plistlib
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WHATS_NEW_JSON = ROOT / "WHATS_NEW.json"
SWIFT_OUT = ROOT / "Sources" / "NinebotDashCore" / "GeneratedWhatsNew.swift"
KOTLIN_OUT = (
    ROOT
    / "AndroidApp"
    / "core"
    / "src"
    / "main"
    / "kotlin"
    / "com"
    / "zyfzsi"
    / "ninebotdash"
    / "core"
    / "whatsnew"
    / "GeneratedWhatsNew.kt"
)
SWIFT_THEME_REGISTRY = ROOT / "Sources" / "NinebotDashCore" / "GeneratedThemeRegistry.swift"
IOS_INFO_PLIST = ROOT / "iOSApp" / "Info.plist"
XCODEPROJ_GEN = ROOT / "Tools" / "generate_xcodeproj.py"
ANDROID_APP_GRADLE = ROOT / "AndroidApp" / "app" / "build.gradle.kts"

GITHUB_URL_RE = re.compile(r"^https://github\.com/[A-Za-z0-9-]+(?:/[A-Za-z0-9._-]+)?$")

ICON_MAP = {
    "bolt": ("bolt", "BOLT"),
    "palette": ("palette", "PALETTE"),
    "battery": ("battery", "BATTERY"),
    "sun": ("sun", "SUN"),
    "navigation": ("navigation", "NAVIGATION"),
    "bluetooth": ("bluetooth", "BLUETOOTH"),
    "cloud": ("cloud", "CLOUD"),
    "sparkles": ("sparkles", "SPARKLES"),
}


def load_registered_theme_ids() -> set[str]:
    if not SWIFT_THEME_REGISTRY.is_file():
        return set()
    text = SWIFT_THEME_REGISTRY.read_text(encoding="utf-8")
    return set(re.findall(r'case\s+[A-Za-z0-9_]+\s*=\s*"([a-z0-9_]+)"', text))


def escape_swift(text: str) -> str:
    return (
        text.replace("\\", "\\\\")
        .replace('"', '\\"')
        .replace("\n", "\\n")
        .replace("\r", "\\r")
        .replace("\t", "\\t")
    )


def escape_kotlin(text: str) -> str:
    return (
        text.replace("\\", "\\\\")
        .replace('"', '\\"')
        .replace("$", "\\$")
        .replace("\n", "\\n")
        .replace("\r", "\\r")
        .replace("\t", "\\t")
    )


def require_non_empty_str(obj: dict, key: str, ctx: str) -> str:
    val = obj.get(key)
    if not isinstance(val, str) or not val.strip():
        raise ValueError(f"{ctx}.{key} must be a non-empty string")
    return val.strip()


def parse_and_validate(data: object, registered_themes: set[str]) -> dict:
    if not isinstance(data, dict):
        raise ValueError("WHATS_NEW.json root must be a JSON object")

    version = require_non_empty_str(data, "version", "root")
    if version.lower().startswith("v"):
        raise ValueError("root.version should omit the leading 'v' (e.g. '1.6.2', not 'v1.6.2')")
    raw_release_key = data.get("releaseKey")
    if raw_release_key is None:
        release_key = version
    elif isinstance(raw_release_key, str) and raw_release_key.strip():
        release_key = raw_release_key.strip()
    else:
        raise ValueError("root.releaseKey must be a non-empty string when provided")

    title = require_non_empty_str(data, "title", "root")
    subtitle = require_non_empty_str(data, "subtitle", "root")
    bugfix_summary = require_non_empty_str(data, "bugfixSummary", "root")

    raw_authors = data.get("authorWorks")
    if not isinstance(raw_authors, list):
        raise ValueError("root.authorWorks must be a list")

    author_works: list[dict] = []
    for idx, item in enumerate(raw_authors):
        ctx = f"authorWorks[{idx}]"
        if not isinstance(item, dict):
            raise ValueError(f"{ctx} must be an object")
        author = require_non_empty_str(item, "author", ctx)
        thanks = require_non_empty_str(item, "thanks", ctx)
        author_url = item.get("authorUrl")
        if author_url is not None:
            if not isinstance(author_url, str) or not GITHUB_URL_RE.match(author_url.strip()):
                raise ValueError(
                    f"{ctx}.authorUrl must match https://github.com/<user>[/<repo>], got: {author_url!r}"
                )
            author_url = author_url.strip()

        raw_works = item.get("works")
        if not isinstance(raw_works, list) or not raw_works:
            raise ValueError(f"{ctx}.works must be a non-empty list")
        works: list[dict] = []
        for w_idx, w in enumerate(raw_works):
            w_ctx = f"{ctx}.works[{w_idx}]"
            if not isinstance(w, dict):
                raise ValueError(f"{w_ctx} must be an object")
            w_title = require_non_empty_str(w, "title", w_ctx)
            w_summary = require_non_empty_str(w, "summary", w_ctx)
            theme_id = w.get("themeId")
            if theme_id is not None:
                if not isinstance(theme_id, str) or not theme_id.strip():
                    raise ValueError(f"{w_ctx}.themeId must be a non-empty string when provided")
                theme_id = theme_id.strip().lower()
                if registered_themes and theme_id not in registered_themes:
                    raise ValueError(
                        f"{w_ctx}.themeId '{theme_id}' is not registered in GeneratedThemeRegistry.swift"
                    )
            works.append({"title": w_title, "summary": w_summary, "themeId": theme_id})

        author_works.append(
            {
                "author": author,
                "authorUrl": author_url,
                "thanks": thanks,
                "works": works,
            }
        )

    raw_features = data.get("features")
    if not isinstance(raw_features, list) or not raw_features:
        raise ValueError("root.features must be a non-empty list")

    features: list[dict] = []
    for idx, item in enumerate(raw_features):
        ctx = f"features[{idx}]"
        if not isinstance(item, dict):
            raise ValueError(f"{ctx} must be an object")
        icon = require_non_empty_str(item, "icon", ctx).lower()
        if icon not in ICON_MAP:
            raise ValueError(
                f"{ctx}.icon '{icon}' is not allowed; choose from: {', '.join(sorted(ICON_MAP))}"
            )
        f_title = require_non_empty_str(item, "title", ctx)
        f_summary = require_non_empty_str(item, "summary", ctx)
        features.append({"icon": icon, "title": f_title, "summary": f_summary})

    return {
        "version": version,
        "releaseKey": release_key,
        "title": title,
        "subtitle": subtitle,
        "authorWorks": author_works,
        "features": features,
        "bugfixSummary": bugfix_summary,
    }


def read_app_versions() -> dict[str, str]:
    versions: dict[str, str] = {}
    if IOS_INFO_PLIST.is_file():
        with IOS_INFO_PLIST.open("rb") as f:
            plist = plistlib.load(f)
        short_ver = plist.get("CFBundleShortVersionString")
        if isinstance(short_ver, str) and short_ver.strip():
            versions["iOSApp/Info.plist"] = short_ver.strip()

    if ANDROID_APP_GRADLE.is_file():
        gradle_text = ANDROID_APP_GRADLE.read_text(encoding="utf-8")
        m = re.search(r'versionName\s*=\s*"([^"]+)"', gradle_text)
        if m:
            versions["AndroidApp/app/build.gradle.kts"] = m.group(1).strip()

    if XCODEPROJ_GEN.is_file():
        gen_text = XCODEPROJ_GEN.read_text(encoding="utf-8")
        matches = sorted(set(re.findall(r"MARKETING_VERSION\s*=\s*([0-9A-Za-z._-]+);", gen_text)))
        if len(matches) == 1:
            versions["Tools/generate_xcodeproj.py"] = matches[0]
        elif len(matches) > 1:
            versions["Tools/generate_xcodeproj.py"] = f"INCONSISTENT({', '.join(matches)})"

    return versions


def render_swift(spec: dict) -> str:
    lines = [
        "// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>",
        "// SPDX-License-Identifier: GPL-3.0-only",
        "// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).",
        "// AUTO-GENERATED by Tools/sync_whats_new.py from WHATS_NEW.json",
        "// DO NOT EDIT DIRECTLY — edit WHATS_NEW.json and run `python3 Tools/sync_whats_new.py`.",
        "",
        "import Foundation",
        "",
        "public enum WhatsNewCatalog {",
        "    public static let current = WhatsNewRelease(",
        f'        version: "{escape_swift(spec["version"])}",',
        f'        releaseKey: "{escape_swift(spec["releaseKey"])}",',
        f'        title: "{escape_swift(spec["title"])}",',
        f'        subtitle: "{escape_swift(spec["subtitle"])}",',
    ]

    if not spec["authorWorks"]:
        lines.append("        authorWorks: [],")
    else:
        lines.append("        authorWorks: [")
        for idx, aw in enumerate(spec["authorWorks"]):
            comma = "," if idx < len(spec["authorWorks"]) - 1 else ""
            url_expr = f'"{escape_swift(aw["authorUrl"])}"' if aw["authorUrl"] is not None else "nil"
            lines.append("            WhatsNewAuthorWork(")
            lines.append(f'                author: "{escape_swift(aw["author"])}",')
            lines.append(f"                authorURL: {url_expr},")
            lines.append(f'                thanks: "{escape_swift(aw["thanks"])}",')
            lines.append("                works: [")
            for w_idx, w in enumerate(aw["works"]):
                w_comma = "," if w_idx < len(aw["works"]) - 1 else ""
                theme_expr = f'"{escape_swift(w["themeId"])}"' if w["themeId"] is not None else "nil"
                lines.append(
                    f'                    WhatsNewWorkItem(title: "{escape_swift(w["title"])}", '
                    f'summary: "{escape_swift(w["summary"])}", themeID: {theme_expr}){w_comma}'
                )
            lines.append("                ]")
            lines.append(f"            ){comma}")
        lines.append("        ],")

    lines.append("        features: [")
    for idx, feat in enumerate(spec["features"]):
        comma = "," if idx < len(spec["features"]) - 1 else ""
        swift_icon = ICON_MAP[feat["icon"]][0]
        lines.append(
            f'            WhatsNewFeatureItem(icon: .{swift_icon}, '
            f'title: "{escape_swift(feat["title"])}", '
            f'summary: "{escape_swift(feat["summary"])}"){comma}'
        )
    lines.append("        ],")
    lines.append(f'        bugfixSummary: "{escape_swift(spec["bugfixSummary"])}"')
    lines.append("    )")
    lines.append("}")
    lines.append("")
    return "\n".join(lines)


def render_kotlin(spec: dict) -> str:
    lines = [
        "// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>",
        "// SPDX-License-Identifier: GPL-3.0-only",
        "// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).",
        "// AUTO-GENERATED by Tools/sync_whats_new.py from WHATS_NEW.json",
        "// DO NOT EDIT DIRECTLY — edit WHATS_NEW.json and run `python3 Tools/sync_whats_new.py`.",
        "",
        "package com.zyfzsi.ninebotdash.core.whatsnew",
        "",
        "object WhatsNewCatalog {",
        "    val current: WhatsNewRelease = WhatsNewRelease(",
        f'        version = "{escape_kotlin(spec["version"])}",',
        f'        releaseKey = "{escape_kotlin(spec["releaseKey"])}",',
        f'        title = "{escape_kotlin(spec["title"])}",',
        f'        subtitle = "{escape_kotlin(spec["subtitle"])}",',
    ]

    if not spec["authorWorks"]:
        lines.append("        authorWorks = emptyList(),")
    else:
        lines.append("        authorWorks = listOf(")
        for idx, aw in enumerate(spec["authorWorks"]):
            comma = "," if idx < len(spec["authorWorks"]) - 1 else ""
            url_expr = f'"{escape_kotlin(aw["authorUrl"])}"' if aw["authorUrl"] is not None else "null"
            lines.append("            WhatsNewAuthorWork(")
            lines.append(f'                author = "{escape_kotlin(aw["author"])}",')
            lines.append(f"                authorUrl = {url_expr},")
            lines.append(f'                thanks = "{escape_kotlin(aw["thanks"])}",')
            lines.append("                works = listOf(")
            for w_idx, w in enumerate(aw["works"]):
                w_comma = "," if w_idx < len(aw["works"]) - 1 else ""
                theme_expr = f'"{escape_kotlin(w["themeId"])}"' if w["themeId"] is not None else "null"
                lines.append(
                    f'                    WhatsNewWorkItem(title = "{escape_kotlin(w["title"])}", '
                    f'summary = "{escape_kotlin(w["summary"])}", themeId = {theme_expr}){w_comma}'
                )
            lines.append("                )")
            lines.append(f"            ){comma}")
        lines.append("        ),")

    lines.append("        features = listOf(")
    for idx, feat in enumerate(spec["features"]):
        comma = "," if idx < len(spec["features"]) - 1 else ""
        kt_icon = ICON_MAP[feat["icon"]][1]
        lines.append(
            f'            WhatsNewFeatureItem(icon = WhatsNewFeatureIcon.{kt_icon}, '
            f'title = "{escape_kotlin(feat["title"])}", '
            f'summary = "{escape_kotlin(feat["summary"])}"){comma}'
        )
    lines.append("        ),")
    lines.append(f'        bugfixSummary = "{escape_kotlin(spec["bugfixSummary"])}"')
    lines.append("    )")
    lines.append("}")
    lines.append("")
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser(description="Sync WHATS_NEW.json into Swift and Kotlin catalogs.")
    parser.add_argument(
        "--check",
        action="store_true",
        help="Verify generated files are up-to-date and WHATS_NEW.json version matches iOS/Android release metadata.",
    )
    args = parser.parse_args()

    if not WHATS_NEW_JSON.is_file():
        print(f"ERROR: Missing {WHATS_NEW_JSON}", file=sys.stderr)
        return 1

    try:
        raw_data = json.loads(WHATS_NEW_JSON.read_text(encoding="utf-8"))
        registered_themes = load_registered_theme_ids()
        spec = parse_and_validate(raw_data, registered_themes)
    except Exception as exc:
        print(f"ERROR: Invalid WHATS_NEW.json: {exc}", file=sys.stderr)
        return 1

    expected_swift = render_swift(spec)
    expected_kotlin = render_kotlin(spec)
    app_versions = read_app_versions()
    mismatched = {k: v for k, v in app_versions.items() if v != spec["version"]}

    if args.check:
        errors: list[str] = []
        if mismatched:
            detail = ", ".join(f"{k}={v}" for k, v in sorted(mismatched.items()))
            errors.append(
                f"WHATS_NEW.json version ({spec['version']}) does not match app version ({detail}). "
                "Update WHATS_NEW.json and run `python3 Tools/sync_whats_new.py` before pushing a release."
            )
        for path, expected in ((SWIFT_OUT, expected_swift), (KOTLIN_OUT, expected_kotlin)):
            if not path.is_file() or path.read_text(encoding="utf-8") != expected:
                rel = os.path.relpath(path, ROOT)
                errors.append(f"{rel} is out of date; run `python3 Tools/sync_whats_new.py`.")
        if errors:
            for err in errors:
                print(f"ERROR: {err}", file=sys.stderr)
            return 1
        print(
            f"What's New sync check OK: v{spec['version']} (key={spec['releaseKey']}), "
            f"{len(spec['authorWorks'])} author group(s), {len(spec['features'])} feature(s)."
        )
        return 0

    SWIFT_OUT.parent.mkdir(parents=True, exist_ok=True)
    KOTLIN_OUT.parent.mkdir(parents=True, exist_ok=True)
    if not SWIFT_OUT.is_file() or SWIFT_OUT.read_text(encoding="utf-8") != expected_swift:
        SWIFT_OUT.write_text(expected_swift, encoding="utf-8")
    if not KOTLIN_OUT.is_file() or KOTLIN_OUT.read_text(encoding="utf-8") != expected_kotlin:
        KOTLIN_OUT.write_text(expected_kotlin, encoding="utf-8")

    if mismatched:
        detail = ", ".join(f"{k}={v}" for k, v in sorted(mismatched.items()))
        print(
            f"WARNING: WHATS_NEW.json version ({spec['version']}) differs from app version ({detail}).",
            file=sys.stderr,
        )

    print(
        f"Synced What's New v{spec['version']} (key={spec['releaseKey']}) -> "
        f"{os.path.relpath(SWIFT_OUT, ROOT)} & {os.path.relpath(KOTLIN_OUT, ROOT)}"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
