#!/usr/bin/env python3
# Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
# SPDX-License-Identifier: GPL-3.0-only
# Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

"""Aggregates `repos/*.json` submissions into `dist/index.v1.json` + `dist/previews/*`.

For each submitted repository entry:
  1. Shallow-clones the submitted Git repo at `ref` (or reads a `--local-repo` path for dry-runs).
  2. Pins the exact 40-char `commitSha`.
  3. Validates manifest/header, reserved built-in IDs, file count, image dimensions & RGBA budget.
  4. Computes per-file `sha256` & byte size for client-side tamper-proof verification across CDN/proxies.
  5. Copies optional preview image to `dist/previews/<installId>.<ext>` and emits `dist/index.v1.json`.
"""

from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple
from urllib.parse import urlparse

MAX_EXTRACTED_BYTES = 25 * 1024 * 1024
MAX_FILE_COUNT = 64
MAX_SWIFT_BYTES = 1_572_864
MAX_IMAGE_BYTES = 2 * 1024 * 1024
MAX_IMAGE_DIM = 2048
MAX_RGBA_BYTES = 24 * 1024 * 1024
ALLOWED_IMAGE_EXTS = {"png", "jpg", "jpeg", "webp"}
FORBIDDEN_FONT_EXTS = {"ttf", "otf", "ttc", "woff", "woff2"}
ALLOWED_HOSTS = {"github.com", "gitee.com", "gitcode.com", "atomgit.com"}

RESERVED_IDS = {
    "cyber", "track", "daylight", "motosport", "bmw", "hyper", "firefly",
    "blade", "kinetik", "cockpit", "navhud", "warp", "apex", "aurorachord",
    "puremap", "gearshift", "freedom", "windline", "orbitalpost", "moon",
    "lightdots", "pocketarcade", "coinop", "chromaflux", "studio4580012345",
    "asuka", "hajimiao", "bigfish", "claudenoble", "papaya720", "outproud",
}
ID_RE = re.compile(r"^[a-z][a-z0-9_]{1,31}$")


def sanitize_owner_slug(raw: str) -> str:
    cleaned = "".join(ch for ch in raw.lower() if ch in "abcdefghijklmnopqrstuvwxyz0123456789_-")[:24].strip("-_")
    return cleaned or "community"


def parse_repo_owner(repo_url: str) -> str:
    parsed = urlparse(repo_url)
    if parsed.scheme != "https" or parsed.hostname not in ALLOWED_HOSTS:
        raise ValueError(f"Unsupported repo URL (must be HTTPS on GitHub/Gitee/GitCode/AtomGit): {repo_url}")
    parts = [p for p in parsed.path.split("/") if p]
    if len(parts) < 2:
        raise ValueError(f"Invalid repo URL path: {repo_url}")
    return sanitize_owner_slug(parts[0])


def inspect_image_dims(data: bytes) -> Optional[Tuple[int, int]]:
    n = len(data)
    if n >= 24 and data[:8] == b"\x89PNG\r\n\x1a\n" and data[12:16] == b"IHDR":
        w, h = struct.unpack(">II", data[16:24])
        return (w, h) if w > 0 and h > 0 else None
    if n >= 30 and data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        chunk = data[12:16]
        if chunk == b"VP8X":
            return (1 + (data[24] | (data[25] << 8) | (data[26] << 16)), 1 + (data[27] | (data[28] << 8) | (data[29] << 16)))
        if chunk == b"VP8L" and data[20] == 0x2F:
            bits = struct.unpack("<I", data[21:25])[0]
            return ((bits & 0x3FFF) + 1, ((bits >> 14) & 0x3FFF) + 1)
        if chunk == b"VP8 " and data[23:26] == b"\x9d\x01\x2a":
            return (struct.unpack("<H", data[26:28])[0] & 0x3FFF, struct.unpack("<H", data[28:30])[0] & 0x3FFF)
    if n >= 4 and data[0] == 0xFF and data[1] == 0xD8:
        i = 2
        while i + 4 < n:
            if data[i] != 0xFF:
                i += 1
                continue
            while i < n and data[i] == 0xFF:
                i += 1
            if i >= n:
                break
            m = data[i]
            i += 1
            if m in (0xD9, 0xDA):
                break
            if m == 0x01 or 0xD0 <= m <= 0xD7:
                continue
            if i + 2 > n:
                break
            seg = (data[i] << 8) | data[i + 1]
            if seg < 2 or i + seg > n:
                break
            if m in (0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF) and seg >= 7:
                h, w = struct.unpack(">HH", data[i + 3 : i + 7])
                return (w, h)
            i += seg
    return None


def parse_header_kv(swift_text: str) -> Dict[str, str]:
    in_block = False
    kv: Dict[str, str] = {}
    for line in swift_text.splitlines():
        s = line.strip()
        if not in_block:
            if s == "// @ninebot-theme":
                in_block = True
            continue
        if not s.startswith("//"):
            break
        body = s[2:].strip()
        if not body or ":" not in body:
            break
        k, v = body.split(":", 1)
        if k.strip():
            kv[k.strip()] = v.strip()
    return kv


def clone_repo(repo_url: str, ref: str, dst: Path) -> str:
    subprocess.run(
        ["git", "clone", "--depth", "1", "--branch", ref, repo_url, str(dst)],
        check=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    sha = subprocess.check_output(["git", "-C", str(dst), "rev-parse", "HEAD"], text=True).strip()
    return sha


def collect_theme_entry(
    repo_url: str,
    ref: str,
    subpath: str,
    mirrors: List[str],
    repo_dir: Path,
    commit_sha: str,
    dist_dir: Path,
) -> Dict[str, Any]:
    owner = parse_repo_owner(repo_url)
    clean_sub = subpath.strip("/").replace("\\", "/")
    if ".." in Path(clean_sub).parts:
        raise ValueError(f"Unsafe subpath: {subpath}")

    theme_root = repo_dir / clean_sub if clean_sub else repo_dir
    if not theme_root.is_dir():
        raise ValueError(f"Theme directory not found in repo: {clean_sub or '/'}")

    all_files: Dict[str, bytes] = {}
    for root, dirs, fns in os.walk(theme_root):
        dirs[:] = [d for d in sorted(dirs) if d not in (".git", "__MACOSX")]
        for fn in sorted(fns):
            if fn == ".DS_Store":
                continue
            p = Path(root) / fn
            if p.is_symlink():
                raise ValueError(f"Symlink forbidden: {p}")
            rel = p.relative_to(theme_root).as_posix()
            ext = p.suffix.lstrip(".").lower()
            if ext in FORBIDDEN_FONT_EXTS:
                raise ValueError(f"Font file forbidden: {rel}")
            all_files[rel] = p.read_bytes()

    if len(all_files) > MAX_FILE_COUNT:
        raise ValueError(f"Too many files ({len(all_files)} > {MAX_FILE_COUNT})")
    if sum(len(v) for v in all_files.values()) > MAX_EXTRACTED_BYTES:
        raise ValueError("Total extracted size exceeds 25 MiB")

    if "theme.json" in all_files:
        m = json.loads(all_files["theme.json"].decode("utf-8"))
        theme_id = str(m["id"]).strip().lower()
        entry_file = str(m["entryFile"]).strip()
        entry_fn = str(m["entry"]).strip()
        selected_rel_paths = ["theme.json", entry_file]
        for ap in m.get("assets", []) or []:
            if ap not in selected_rel_paths:
                selected_rel_paths.append(ap)
        preview_rel = m.get("preview")
        if preview_rel and preview_rel in all_files and preview_rel not in selected_rel_paths:
            selected_rel_paths.append(preview_rel)
    else:
        swift_candidates = sorted(k for k in all_files if k.endswith(".swift"))
        if not swift_candidates:
            raise ValueError("Missing theme.json and .swift source")
        entry_file = swift_candidates[0]
        kv = parse_header_kv(all_files[entry_file].decode("utf-8"))
        theme_id = kv.get("id", "").lower()
        entry_fn = kv.get("entry", "")

        def _kv_bool(key: str, default: bool) -> bool:
            raw = kv.get(key)
            if raw is None:
                return default
            return raw.strip().lower() in ("true", "1", "yes")

        m = {
            "id": theme_id,
            "name": kv.get("name", theme_id),
            "shortTag": kv.get("shortTag", theme_id[:8].upper()),
            "subtitle": kv.get("subtitle", ""),
            "description": kv.get("description", kv.get("subtitle", "")),
            "author": kv.get("author", owner),
            "authorUrl": kv.get("authorUrl"),
            "version": kv.get("version", "1.0.0"),
            "license": (kv.get("license") or "").strip() or "UNLICENSED",
            "appearance": kv.get("appearance", "dark"),
            "nitroEntry": kv.get("nitroEntry"),
            "brands": ["all"],
            "screens": ["all"],
            "tags": [t.strip() for t in kv.get("tags", "").split(",") if t.strip()],
            "capabilities": {
                "reactive": _kv_bool("reactive", True),
                "navigation": _kv_bool("navigation", True),
                "mapBackdrop": _kv_bool("mapBackdrop", True),
                "continuousDynamic": _kv_bool("continuousDynamic", False),
                "fullScreenMap": _kv_bool("fullScreenMap", False),
                "requiresNinebotBLE": _kv_bool("requiresNinebotBLE", False),
                "usesGear": _kv_bool("usesGear", False),
                "nitroOpaqueTakeover": _kv_bool("nitroOpaqueTakeover", False),
                "customWallpaper": _kv_bool("customWallpaper", False),
            },
        }
        selected_rel_paths = [entry_file] + [
            k for k in sorted(all_files)
            if k.startswith("assets/") and Path(k).suffix.lstrip(".").lower() in ALLOWED_IMAGE_EXTS
        ]
        preview_rel = next((p for p in ("preview.jpg", "preview.jpeg", "preview.png", "preview.webp") if p in all_files), None)
        if preview_rel and preview_rel not in selected_rel_paths:
            selected_rel_paths.append(preview_rel)

    if not ID_RE.match(theme_id) or theme_id in RESERVED_IDS:
        raise ValueError(f"Invalid or reserved theme id: {theme_id}")
    if entry_file not in all_files:
        raise ValueError(f"Missing entryFile: {entry_file}")
    if len(all_files[entry_file]) > MAX_SWIFT_BYTES:
        raise ValueError(f"Swift source exceeds 1.5 MiB: {entry_file}")

    install_id = f"hot.{owner}.{theme_id}"
    total_rgba = 0
    file_digests: List[Dict[str, Any]] = []
    pkg_bytes = 0
    for rel in selected_rel_paths:
        if rel not in all_files:
            raise ValueError(f"Referenced file missing: {rel}")
        data = all_files[rel]
        ext = Path(rel).suffix.lstrip(".").lower()
        if ext in ALLOWED_IMAGE_EXTS:
            if len(data) > MAX_IMAGE_BYTES:
                raise ValueError(f"Image too large: {rel}")
            dims = inspect_image_dims(data)
            if not dims or dims[0] > MAX_IMAGE_DIM or dims[1] > MAX_IMAGE_DIM:
                raise ValueError(f"Invalid image dimensions: {rel} -> {dims}")
            total_rgba += dims[0] * dims[1] * 4
            if total_rgba > MAX_RGBA_BYTES:
                raise ValueError("Total decoded image RGBA budget exceeds 24 MiB")
        pkg_bytes += len(data)
        file_digests.append({
            "path": rel,
            "sha256": hashlib.sha256(data).hexdigest(),
            "size": len(data),
        })

    preview_dist_rel: Optional[str] = None
    if preview_rel and preview_rel in all_files:
        p_data = all_files[preview_rel]
        dims = inspect_image_dims(p_data)
        if dims and dims[0] <= MAX_IMAGE_DIM and dims[1] <= MAX_IMAGE_DIM and len(p_data) <= MAX_IMAGE_BYTES:
            p_ext = Path(preview_rel).suffix.lower() or ".jpg"
            preview_dir = dist_dir / "previews"
            preview_dir.mkdir(parents=True, exist_ok=True)
            out_preview = preview_dir / f"{install_id}{p_ext}"
            out_preview.write_bytes(p_data)
            preview_dist_rel = f"dist/previews/{install_id}{p_ext}"

    merged_mirrors: List[str] = []
    for raw_m in list(mirrors) + list(m.get("mirrors", []) or []):
        if isinstance(raw_m, str) and raw_m.startswith("https://") and raw_m not in merged_mirrors:
            merged_mirrors.append(raw_m)

    caps_raw = m.get("capabilities") or {}
    capabilities = {
        "reactive": bool(caps_raw.get("reactive", True)),
        "navigation": bool(caps_raw.get("navigation", True)),
        "mapBackdrop": bool(caps_raw.get("mapBackdrop", True)),
        "continuousDynamic": bool(caps_raw.get("continuousDynamic", False)),
        "fullScreenMap": bool(caps_raw.get("fullScreenMap", False)),
        "requiresNinebotBLE": bool(caps_raw.get("requiresNinebotBLE", False)),
        "usesGear": bool(caps_raw.get("usesGear", False)),
        "nitroOpaqueTakeover": bool(caps_raw.get("nitroOpaqueTakeover", False)),
        "customWallpaper": bool(caps_raw.get("customWallpaper", False)),
    }

    return {
        "installId": install_id,
        "id": theme_id,
        "name": str(m.get("name", theme_id))[:24],
        "shortTag": str(m.get("shortTag", theme_id[:8].upper()))[:16],
        "subtitle": str(m.get("subtitle", ""))[:72],
        "description": str(m.get("description", m.get("subtitle", "")))[:260],
        "author": str(m.get("author", owner))[:32],
        "authorUrl": m.get("authorUrl"),
        "license": str(m.get("license") or "").strip() or "UNLICENSED",
        "version": str(m.get("version", "1.0.0")),
        "minAppVersion": m.get("minAppVersion"),
        "appearance": "light" if str(m.get("appearance", "dark")).lower() == "light" else "dark",
        "brands": list(m.get("brands", ["all"]) or ["all"]),
        "screens": list(m.get("screens", ["all"]) or ["all"]),
        "tags": list(m.get("tags", []) or [])[:3],
        "repo": repo_url,
        "subpath": clean_sub,
        "mirrors": merged_mirrors,
        "ref": ref,
        "commitSha": commit_sha,
        "entryFile": entry_file,
        "entry": entry_fn,
        "nitroEntry": m.get("nitroEntry"),
        "previewPath": preview_dist_rel,
        "packageSizeBytes": pkg_bytes,
        "capabilities": capabilities,
        "files": file_digests,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Build NinebotDash-Themes dist/index.v1.json")
    parser.add_argument("--repos-dir", default="repos", help="Directory containing *.json submission files")
    parser.add_argument("--dist-dir", default="dist", help="Output dist directory")
    parser.add_argument("--registry-repo", default="zyfzsi/NinebotDash-Themes")
    parser.add_argument("--check-only", action="store_true", help="Validate submissions without overwriting dist")
    args = parser.parse_args()

    repos_dir = Path(args.repos_dir)
    dist_dir = Path(args.dist_dir)
    submission_files = sorted(p for p in repos_dir.glob("*.json") if p.is_file())

    entries: List[Dict[str, Any]] = []
    seen_ids = set()

    with tempfile.TemporaryDirectory(prefix="nd_registry_") as tmp_str:
        tmp_root = Path(tmp_str)
        out_dist = tmp_root / "dist" if args.check_only else dist_dir
        out_dist.mkdir(parents=True, exist_ok=True)

        for sub_file in submission_files:
            spec = json.loads(sub_file.read_text(encoding="utf-8"))
            repo_url = str(spec["repo"]).strip()
            ref = str(spec.get("ref", "main")).strip() or "main"
            subpath = str(spec.get("subpath", "")).strip()
            mirrors = list(spec.get("mirrors", []) or [])

            clone_dst = tmp_root / sub_file.stem
            sha = clone_repo(repo_url, ref, clone_dst)
            entry = collect_theme_entry(repo_url, ref, subpath, mirrors, clone_dst, sha, out_dist)
            if entry["installId"] in seen_ids:
                raise ValueError(f"Duplicate installId across submissions: {entry['installId']}")
            seen_ids.add(entry["installId"])
            entries.append(entry)
            print(f"[OK] Verified {entry['installId']} v{entry['version']} @ {sha[:10]}")

        entries.sort(key=lambda e: e["installId"])
        index_doc = {
            "schemaVersion": 1,
            "generatedAt": dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "registryRepo": args.registry_repo,
            "themes": entries,
        }
        (out_dist / "index.v1.json").write_text(
            json.dumps(index_doc, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
        print(f"[DONE] Aggregated {len(entries)} themes into {out_dist / 'index.v1.json'}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
