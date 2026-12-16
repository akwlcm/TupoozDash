#!/usr/bin/env python3
# Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
# SPDX-License-Identifier: GPL-3.0-only
# Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

"""NinebotDash hot-loadable theme package CLI (`init`, `validate`, `pack`).

Pure Python 3 standard library implementation matching the iOS/Android runtime quotas:
  - Archive <= 12 MiB, extracted <= 25 MiB, file count <= 64
  - Swift source <= 1.5 MiB (valid UTF-8)
  - Single image <= 2 MiB, dimensions <= 2048x2048, total decoded RGBA <= 24 MiB
  - Blocks symlinks, Zip-Slip path traversal, forbidden font files, and reserved built-in IDs
"""

from __future__ import annotations

import argparse
import json
import os
import re
import struct
import sys
import zipfile
from pathlib import Path
from typing import Dict, List, Optional, Tuple

MAX_ZIP_BYTES = 12 * 1024 * 1024
MAX_EXTRACTED_BYTES = 25 * 1024 * 1024
MAX_FILE_COUNT = 64
MAX_SWIFT_SOURCE_BYTES = 1_572_864
MAX_SINGLE_IMAGE_BYTES = 2 * 1024 * 1024
MAX_IMAGE_DIMENSION = 2048
MAX_TOTAL_RGBA_BYTES = 24 * 1024 * 1024

ALLOWED_IMAGE_EXTS = {"png", "jpg", "jpeg", "webp"}
FORBIDDEN_FONT_EXTS = {"ttf", "otf", "ttc", "woff", "woff2"}

# All 30 built-in official + community IDs + legacy alias `bmw`
RESERVED_BUILTIN_IDS = {
    "cyber", "track", "daylight", "motosport", "bmw", "hyper", "firefly",
    "blade", "kinetik", "cockpit", "navhud", "warp", "apex", "aurorachord",
    "puremap", "gearshift", "freedom", "windline", "orbitalpost", "moon",
    "lightdots", "pocketarcade", "coinop", "chromaflux", "studio4580012345",
    "asuka", "hajimiao", "bigfish", "claudenoble", "papaya720", "outproud",
}

ID_PATTERN = re.compile(r"^[a-z][a-z0-9_]{1,31}$")


def inspect_image_header(data: bytes) -> Optional[Tuple[int, int, str]]:
    n = len(data)
    # PNG
    if n >= 24 and data[:8] == b"\x89PNG\r\n\x1a\n" and data[12:16] == b"IHDR":
        w, h = struct.unpack(">II", data[16:24])
        return (w, h, "png") if w > 0 and h > 0 else None
    # WebP
    if n >= 30 and data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        chunk = data[12:16]
        if chunk == b"VP8X":
            w = 1 + (data[24] | (data[25] << 8) | (data[26] << 16))
            h = 1 + (data[27] | (data[28] << 8) | (data[29] << 16))
            return (w, h, "webp") if w > 0 and h > 0 else None
        if chunk == b"VP8L" and data[20] == 0x2F:
            bits = struct.unpack("<I", data[21:25])[0]
            w = (bits & 0x3FFF) + 1
            h = ((bits >> 14) & 0x3FFF) + 1
            return (w, h, "webp")
        if chunk == b"VP8 " and data[23:26] == b"\x9d\x01\x2a":
            w = struct.unpack("<H", data[26:28])[0] & 0x3FFF
            h = struct.unpack("<H", data[28:30])[0] & 0x3FFF
            return (w, h, "webp") if w > 0 and h > 0 else None
    # JPEG
    if n >= 4 and data[0] == 0xFF and data[1] == 0xD8:
        idx = 2
        while idx + 4 < n:
            if data[idx] != 0xFF:
                idx += 1
                continue
            while idx < n and data[idx] == 0xFF:
                idx += 1
            if idx >= n:
                break
            marker = data[idx]
            idx += 1
            if marker in (0xD9, 0xDA):
                break
            if marker == 0x01 or 0xD0 <= marker <= 0xD7:
                continue
            if idx + 2 > n:
                break
            seg_len = (data[idx] << 8) | data[idx + 1]
            if seg_len < 2 or idx + seg_len > n:
                break
            if marker in (0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF) and seg_len >= 7:
                h, w = struct.unpack(">HH", data[idx + 3 : idx + 7])
                return (w, h, "jpeg") if w > 0 and h > 0 else None
            idx += seg_len
    return None


def parse_ninebot_header(swift_text: str) -> Optional[Dict[str, str]]:
    in_block = False
    kv: Dict[str, str] = {}
    for raw in swift_text.splitlines():
        s = raw.strip()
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
    return kv or None


def read_package_files(target: Path) -> Dict[str, bytes]:
    if target.is_file():
        size = target.stat().st_size
        if size > MAX_ZIP_BYTES:
            raise ValueError(f"压缩包体积超限：{size / 1024:.1f} KB > {MAX_ZIP_BYTES // (1024 * 1024)} MB")
        raw_entries: List[Tuple[str, bytes]] = []
        total_extracted = 0
        with zipfile.ZipFile(target, "r") as zf:
            for info in zf.infolist():
                name = info.filename
                if name.startswith("__MACOSX/") or name.endswith("/.DS_Store") or name == ".DS_Store":
                    continue
                unix_mode = (info.external_attr >> 16) & 0xF000
                if unix_mode == 0xA000:
                    raise ValueError(f"安全拦截：禁止包含符号链接：{name}")
                if name.endswith("/"):
                    continue
                if "\\" in name or name.startswith("/") or ".." in Path(name).parts:
                    raise ValueError(f"安全拦截：不安全路径：{name}")
                data = zf.read(info)
                total_extracted += len(data)
                if total_extracted > MAX_EXTRACTED_BYTES:
                    raise ValueError(f"解压后总大小超限（> {MAX_EXTRACTED_BYTES // (1024 * 1024)} MB）")
                raw_entries.append((name, data))
        if not raw_entries:
            raise ValueError("压缩包为空")
        # Strip single common wrapper directory
        first_segs = {p.split("/", 1)[0] for p, _ in raw_entries if "/" in p}
        all_nested = all("/" in p for p, _ in raw_entries)
        prefix = f"{next(iter(first_segs))}/" if all_nested and len(first_segs) == 1 else ""
        return {
            (p[len(prefix) :] if prefix and p.startswith(prefix) else p): d
            for p, d in raw_entries
        }

    if not target.is_dir():
        raise ValueError(f"目标路径不存在：{target}")

    files: Dict[str, bytes] = {}
    total = 0
    for root, dirs, filenames in os.walk(target):
        dirs[:] = [d for d in sorted(dirs) if d not in (".git", "__MACOSX", ".build", "node_modules")]
        for fn in sorted(filenames):
            if fn == ".DS_Store" or fn.endswith(".ndtheme"):
                continue
            full = Path(root) / fn
            if full.is_symlink():
                raise ValueError(f"安全拦截：禁止包含符号链接：{full}")
            rel = full.relative_to(target).as_posix()
            data = full.read_bytes()
            total += len(data)
            if total > MAX_EXTRACTED_BYTES:
                raise ValueError(f"主题目录总大小超限（> {MAX_EXTRACTED_BYTES // (1024 * 1024)} MB）")
            files[rel] = data
    return files


def validate_package(target: Path, subpath: str = "") -> Dict[str, object]:
    files = read_package_files(target)
    clean_sub = subpath.strip("/")
    if clean_sub:
        prefix = f"{clean_sub}/"
        files = {k[len(prefix) :]: v for k, v in files.items() if k.startswith(prefix)}

    if len(files) > MAX_FILE_COUNT:
        raise ValueError(f"文件数量超限：{len(files)} > {MAX_FILE_COUNT}")

    for path in files:
        ext = Path(path).suffix.lstrip(".").lower()
        if ext in FORBIDDEN_FONT_EXTS:
            raise ValueError(f"安全拦截：禁止携带外部字体文件：{path}")

    manifest: Dict[str, object]
    if "theme.json" in files:
        manifest = json.loads(files["theme.json"].decode("utf-8"))
        if manifest.get("schemaVersion", 1) != 1:
            raise ValueError(f"不支持的 schemaVersion：{manifest.get('schemaVersion')}")
        theme_id = str(manifest.get("id", "")).strip().lower()
        entry_file = str(manifest.get("entryFile", "")).strip()
        entry_fn = str(manifest.get("entry", "")).strip()
    else:
        swift_files = sorted(k for k in files if k.endswith(".swift"))
        if not swift_files:
            raise ValueError("未找到 theme.json 或包含 // @ninebot-theme 的 .swift 主题源码")
        entry_file = ""
        manifest = {}
        theme_id = ""
        entry_fn = ""
        for sf in swift_files:
            text = files[sf].decode("utf-8")
            kv = parse_ninebot_header(text)
            if kv and kv.get("id") and kv.get("entry"):
                entry_file = sf
                theme_id = kv["id"].lower()
                entry_fn = kv["entry"]
                manifest = {
                    "schemaVersion": 1,
                    "id": theme_id,
                    "version": kv.get("version", "1.0.0"),
                    "name": kv.get("name", theme_id),
                    "entryFile": entry_file,
                    "entry": entry_fn,
                }
                break
        if not entry_file:
            raise ValueError("未找到含有效 // @ninebot-theme 元数据头的 .swift 源码")

    if not ID_PATTERN.match(theme_id):
        raise ValueError(f"非法主题 id（{theme_id}）：须为 2-32 位小写字母/数字/下划线且以字母开头")
    if theme_id in RESERVED_BUILTIN_IDS:
        raise ValueError(f"主题 id（{theme_id}）与内置主题保留 ID 冲突")
    if entry_file not in files:
        raise ValueError(f"找不到 entryFile 指定的源码文件：{entry_file}")

    swift_bytes = files[entry_file]
    if len(swift_bytes) > MAX_SWIFT_SOURCE_BYTES:
        raise ValueError(f"主题源码过大：{len(swift_bytes) // 1024} KB > {MAX_SWIFT_SOURCE_BYTES // 1024} KB")
    swift_text = swift_bytes.decode("utf-8")
    if f"func {entry_fn}(" not in swift_text:
        raise ValueError(f"源码 {entry_file} 中未找到入口函数 `func {entry_fn}(...`")

    nitro_entry = manifest.get("nitroEntry")
    if isinstance(nitro_entry, str) and nitro_entry.strip():
        if f"func {nitro_entry.strip()}(" not in swift_text:
            raise ValueError(f"源码 {entry_file} 中未找到氮气入口函数 `func {nitro_entry.strip()}(...`")

    # Validate images & RGBA decoded memory budget
    total_rgba = 0
    image_count = 0
    declared_assets = manifest.get("assets")
    if isinstance(declared_assets, list):
        for ap in declared_assets:
            if str(ap) not in files:
                raise ValueError(f"theme.json 声明的贴图文件缺失：{ap}")

    for path, data in sorted(files.items()):
        ext = Path(path).suffix.lstrip(".").lower()
        if ext not in ALLOWED_IMAGE_EXTS:
            continue
        if len(data) > MAX_SINGLE_IMAGE_BYTES:
            raise ValueError(f"单图体积超限：{path} ({len(data) // 1024} KB > 2048 KB)")
        dims = inspect_image_header(data)
        if not dims:
            raise ValueError(f"无法识别图片文件头（仅支持 PNG/JPEG/WebP）：{path}")
        w, h, _ = dims
        if w > MAX_IMAGE_DIMENSION or h > MAX_IMAGE_DIMENSION:
            raise ValueError(f"图片尺寸超限：{path} ({w}x{h} > {MAX_IMAGE_DIMENSION}x{MAX_IMAGE_DIMENSION})")
        if not Path(path).name.startswith("preview."):
            total_rgba += w * h * 4
            image_count += 1
            if total_rgba > MAX_TOTAL_RGBA_BYTES:
                raise ValueError(f"主题贴图总解码内存超出 24 MB 上限（当前 {total_rgba / (1024 * 1024):.1f} MB）")

    return {
        "id": theme_id,
        "name": manifest.get("name", theme_id),
        "version": manifest.get("version", "1.0.0"),
        "entryFile": entry_file,
        "entry": entry_fn,
        "fileCount": len(files),
        "imageCount": image_count,
        "totalBytes": sum(len(v) for v in files.values()),
        "totalRgbaMB": round(total_rgba / (1024 * 1024), 2),
    }


def cmd_init(args: argparse.Namespace) -> int:
    theme_id = args.id.strip().lower()
    if not ID_PATTERN.match(theme_id):
        print(f"[ERROR] 非法 id: {theme_id}（需匹配 ^[a-z][a-z0-9_]{{1,31}}$）", file=sys.stderr)
        return 1
    if theme_id in RESERVED_BUILTIN_IDS:
        print(f"[ERROR] id '{theme_id}' 为内置保留 ID，请更换", file=sys.stderr)
        return 1

    out_dir = Path(args.directory).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    pascal = "".join(part.capitalize() for part in theme_id.split("_"))
    entry_file = f"{pascal}Theme.swift"
    entry_fn = f"draw{pascal}Theme"

    license_str = (args.license or "").strip() or "UNLICENSED"
    manifest = {
        "schemaVersion": 1,
        "id": theme_id,
        "version": "1.0.0",
        "minAppVersion": "1.6.8",
        "name": args.name,
        "shortTag": theme_id[:8].upper(),
        "subtitle": f"{args.name} · 自定义热加载仪表",
        "description": f"由 {args.author} 创作的 NinebotDash 响应式矢量热加载主题。",
        "author": args.author,
        "authorUrl": args.author_url or f"https://github.com/{args.author}",
        "license": license_str,
        "appearance": "dark",
        "brands": ["all"],
        "screens": ["all"],
        "tags": ["scifi"],
        "entryFile": entry_file,
        "entry": entry_fn,
        "assets": [],
        "capabilities": {
            "reactive": True,
            "navigation": True,
            "mapBackdrop": True,
            "continuousDynamic": False,
            "fullScreenMap": False,
            "requiresNinebotBLE": False,
            "usesGear": False,
            "nitroOpaqueTakeover": False,
            "customWallpaper": False,
        },
        "mirrors": [],
    }
    (out_dir / "theme.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    spdx_line = "" if license_str.upper() == "UNLICENSED" else f"// SPDX-License-Identifier: {license_str}\n"
    swift_code = f"""// Copyright (c) 2026 {args.author}
{spdx_line}
// @ninebot-theme
// id: {theme_id}
// name: {args.name}
// shortTag: {theme_id[:8].upper()}
// subtitle: {args.name} · 自定义热加载仪表
// author: {args.author}
// entry: {entry_fn}
// reactive: true
// navigation: true
// mapBackdrop: true

private let {theme_id}Palette = DashThemePalette(
    isDark: true,
    bgPrimary: rgba(8.0, 12.0, 20.0),
    surfaceFill: rgba(16.0, 22.0, 36.0),
    surfaceStroke: rgba(0.0, 224.0, 255.0, 0.35),
    trackFill: rgba(38.0, 48.0, 69.0),
    textPrimary: rgba(245.0, 250.0, 255.0),
    textSecondary: rgba(180.0, 210.0, 235.0),
    textMuted: rgba(120.0, 145.0, 175.0),
    accentPrimary: rgba(0.0, 224.0, 255.0),
    accentSecondary: rgba(255.0, 82.0, 130.0),
    accentWarn: rgba(255.0, 187.0, 64.0),
    accentDanger: rgba(255.0, 75.0, 70.0),
    accentRegen: rgba(129.0, 239.0, 181.0)
)

func {entry_fn}(
    canvas: DashCanvas,
    powerFX: PowerFXState,
    reactiveFX: ReactiveThemeState,
    snapshot: TelemetrySnapshot
) {{
    let ctx = beginReactiveThemeFrame(
        themeKey: "{theme_id}",
        canvas: canvas,
        state: reactiveFX,
        powerFX: powerFX,
        s: snapshot
    )
    let stage = resolveResponsiveStage(ctx: ctx, policy: UpperLayoutPolicy.expandHeroWhenNoNav)
    canvas.fillRect(
        rect: DashRect(x: 0.0, y: 0.0, width: ctx.screen.width, height: ctx.screen.height),
        color: {theme_id}Palette.bgPrimary
    )

    let speedFrac = dClamp(snapshot.speedKmh / dMax(40.0, snapshot.maxScaleKmh), 0.0, 1.0)
    let accent = mixColor({theme_id}Palette.accentPrimary, {theme_id}Palette.accentSecondary, speedFrac)

    let g = stage.upperHeroSlot.rect
    let cx = g.midX
    let cy = g.midY
    let radius = dMin(g.width, g.height) * 0.42
    canvas.drawArc(cx: cx, cy: cy, radius: radius, startDeg: 140.0, endDeg: 400.0, color: rgba(255.0, 255.0, 255.0, 0.12), lineWidth: mLine(ctx.metrics, 14.0), cap: DashLineCap.round)
    canvas.drawArc(cx: cx, cy: cy, radius: radius, startDeg: 140.0, endDeg: 140.0 + 260.0 * speedFrac, color: accent, lineWidth: mLine(ctx.metrics, 14.0), cap: DashLineCap.round)

    canvas.drawText(
        text: dashboardSpeedText(snapshot),
        x: cx,
        y: cy + 16.0,
        size: dMax(44.0, radius * 0.72),
        weight: DashFontWeight.heavy,
        color: {theme_id}Palette.textPrimary,
        align: DashTextAlign.center
    )
    canvas.drawText(
        text: "KM/H",
        x: cx,
        y: cy + radius * 0.56,
        size: mSp(ctx.metrics, 14.0),
        weight: DashFontWeight.bold,
        color: accent,
        align: DashTextAlign.center
    )

    drawNavViewportWidget(
        canvas: canvas,
        slot: stage.navSlot,
        slideOffsetX: stage.navSlideOffsetX,
        ctx: ctx,
        pal: {theme_id}Palette,
        frameStyle: NavFrameStyle.sportBezel
    )
}}
"""
    (out_dir / entry_file).write_text(swift_code, encoding="utf-8")
    print(f"[OK] 已初始化主题脚手架：{out_dir}")
    print(f"     预览热重载：swift run NinebotDashPreview --hot-theme \"{out_dir}\" --port 9888")
    print(f"     校验打包：  python3 Tools/theme_pkg.py pack \"{out_dir}\"")
    return 0


def cmd_validate(args: argparse.Namespace) -> int:
    try:
        summary = validate_package(Path(args.target), subpath=args.subpath or "")
    except Exception as exc:
        print(f"[FAIL] {exc}", file=sys.stderr)
        return 1
    print(
        f"[OK] 主题校验通过：{summary['name']} (id={summary['id']} v{summary['version']}) | "
        f"入口={summary['entryFile']}::{summary['entry']} | "
        f"{summary['fileCount']} 文件 ({summary['totalBytes'] / 1024:.1f} KB) | "
        f"贴图 {summary['imageCount']} 张 (解码 {summary['totalRgbaMB']} MB)"
    )
    return 0


def cmd_pack(args: argparse.Namespace) -> int:
    src_dir = Path(args.directory).resolve()
    if not src_dir.is_dir():
        print(f"[ERROR] 打包目标必须是目录：{src_dir}", file=sys.stderr)
        return 1
    try:
        summary = validate_package(src_dir)
        files = read_package_files(src_dir)
    except Exception as exc:
        print(f"[FAIL] 打包前校验未通过：{exc}", file=sys.stderr)
        return 1

    out_path = Path(args.output) if args.output else src_dir.parent / f"{summary['id']}-v{summary['version']}.ndtheme"
    out_path.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(out_path, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
        for rel in sorted(files.keys()):
            zf.writestr(rel, files[rel])

    size = out_path.stat().st_size
    if size > MAX_ZIP_BYTES:
        out_path.unlink(missing_ok=True)
        print(f"[FAIL] 生成的压缩包超出 12 MB 上限（{size / (1024 * 1024):.2f} MB）", file=sys.stderr)
        return 1
    print(f"[OK] 已打包：{out_path} ({size / 1024:.1f} KB, {len(files)} 文件)")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="NinebotDash 热加载主题打包与校验工具")
    sub = parser.add_subparsers(dest="command", required=True)

    p_init = sub.add_parser("init", help="创建标准热加载主题仓库脚手架")
    p_init.add_argument("directory", help="输出目录")
    p_init.add_argument("--id", required=True, help="主题短 ID（如 neon_pulse）")
    p_init.add_argument("--name", required=True, help="主题展示名称")
    p_init.add_argument("--author", required=True, help="作者署名")
    p_init.add_argument("--author-url", default="", help="作者 GitHub/Gitee 主页链接")
    p_init.add_argument("--license", default="UNLICENSED", help="协议标识（默认 UNLICENSED，也可填 MIT / GPL-3.0-only 等）")
    p_init.set_defaults(func=cmd_init)

    p_val = sub.add_parser("validate", help="校验主题目录或 .zip/.ndtheme 压缩包")
    p_val.add_argument("target", help="主题目录或 .zip/.ndtheme 文件路径")
    p_val.add_argument("--subpath", default="", help="可选：多主题合集仓库内的子目录")
    p_val.set_defaults(func=cmd_validate)

    p_pack = sub.add_parser("pack", help="校验并打包为 .ndtheme 离线压缩包")
    p_pack.add_argument("directory", help="主题根目录")
    p_pack.add_argument("-o", "--output", default="", help="输出 .ndtheme/.zip 路径")
    p_pack.set_defaults(func=cmd_pack)

    args = parser.parse_args()
    return args.func(args)


if __name__ == "__main__":
    raise SystemExit(main())
