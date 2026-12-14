#!/bin/bash
# check-readme-assets.sh — 校验四语言 V1 README（README.md / README.en.md / README.ja.md / README.ko.md）
# 完整性、顶部四语互链、全部相对图片与本地文档路径有效、10 张新版 brand-e（小遥）语言 SVG + 硬件图 + 真实 V1 截图齐全、
# 旧版方案 B 品牌素材已彻底清理、零 Emoji 与零旧上游 godarrenw/mi_remote_control 死链。
# 用法：scripts/check-readme-assets.sh [repo_root]

set -euo pipefail

REPO_ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"

python3 - "$REPO_ROOT" <<'PY'
import pathlib
import re
import sys

root = pathlib.Path(sys.argv[1]).resolve()
errors: list[str] = []

READMES = [
    ("README.md", "zh-CN"),
    ("README.en.md", "en"),
    ("README.ja.md", "ja"),
    ("README.ko.md", "ko"),
]

REQUIRED_SVGS = [
    "hero.svg",
    "section-01.svg",
    "section-02.svg",
    "section-03.svg",
    "section-04.svg",
    "section-05.svg",
    "section-06.svg",
    "install-path.svg",
    "ble-channels.svg",
    "scene-voice-map.svg",
]

REQUIRED_SCREENSHOTS = [
    "mapping-wide-dark.png",
    "mapping-narrow-dark.png",
    "fullscreen-3d-dark.png",
    "profiles-modal-dark.png",
    "voice-studio-dark.png",
    "general-permissions-dark.png",
    "menubar-obsidian-dark.png",
    "overlay-window-picker-dark.png",
    "overlay-control-island-dark.png",
    "overlay-system-menu-hold-dark.png",
    "overlay-app-wheel-dark.png",
]

# 拦截彩色 Emoji、国旗区域指示符、键帽组合符、时钟/媒体符号与变体选择符；放行合法键帽符号（⌘⌥⌃⇧↩⎋⌫⇥↑↓←→·）
EMOJI_RE = re.compile(
    "["
    "\U0001F1E6-\U0001F1FF"
    "\U0001F300-\U0001FAFF"
    "\U0000231A-\U0000231B"
    "\U000023E9-\U000023FA"
    "\U00002600-\U000027BF"
    "\U0000FE0F"
    "\U0000200D"
    "\U000020E3"
    "]"
)

IMG_SRC_RE = re.compile(r"""<img\b[^>]*\bsrc=['"]([^'"]+)['"]""", re.IGNORECASE)
MD_LINK_RE = re.compile(r'!?\[[^\]]*\]\(([^)\s]+)(?:\s+"[^"]*")?\)')

# 1. 核验真实 V1 截图目录与全部 PNG 文件格式合法、非符号链接、无旁车垃圾
shot_dir = root / "assets" / "readme" / "screenshots"
if shot_dir.is_symlink() or not shot_dir.is_dir():
    errors.append(f"缺少真实 V1 截图目录: {shot_dir}")
else:
    for png_name in REQUIRED_SCREENSHOTS:
        p = shot_dir / png_name
        if p.is_symlink():
            errors.append(f"拒绝符号链接截图: {p}")
        elif not p.is_file() or p.stat().st_size <= 2000:
            errors.append(f"缺失或过小的 V1 截图: {p}")
        else:
            header = p.read_bytes()[:8]
            if header != b"\x89PNG\r\n\x1a\n":
                errors.append(f"截图文件非合法 PNG 头: {p}")
    for junk in shot_dir.rglob("*"):
        if junk.name == ".DS_Store" or junk.name.startswith("._"):
            errors.append(f"截图目录发现旁车污染文件: {junk}")

# 1b. 确认旧版方案 B 品牌素材已从 assets/readme 删除，且 assets/brand-e 无旁车垃圾
LEGACY_BRAND_PATHS = [
    root / "assets" / "readme" / "zh-CN",
    root / "assets" / "readme" / "en",
    root / "assets" / "readme" / "ja",
    root / "assets" / "readme" / "ko",
    root / "assets" / "readme" / "source",
    root / "assets" / "readme" / "hardware-lineup.png",
]
for legacy in LEGACY_BRAND_PATHS:
    if legacy.exists():
        errors.append(f"检测到残留的旧版品牌素材路径: {legacy.relative_to(root)}")

brand_dir = root / "assets" / "brand-e"
if brand_dir.is_symlink() or not brand_dir.is_dir():
    errors.append(f"缺少新版品牌素材目录: {brand_dir}")
else:
    for junk in brand_dir.rglob("*"):
        if junk.name == ".DS_Store" or junk.name.startswith("._"):
            errors.append(f"品牌素材目录发现旁车污染文件: {junk}")

# 2. 核验四份 README 存在、顶部四语互链、全量链接有效、素材齐全、零 Emoji、零旧上游死链
for filename, lang in READMES:
    path = root / filename
    if not path.is_file():
        errors.append(f"缺少多语言 README 文件: {filename}")
        continue

    text = path.read_text(encoding="utf-8")
    lines = text.splitlines()
    top_block = "\n".join(lines[:35])

    # 顶部四语互链检查（其他三语必须以链接形式出现在前 35 行内）
    for other_file, _ in READMES:
        if other_file == filename:
            continue
        if other_file not in top_block:
            errors.append(f"{filename}: 前 35 行缺少指向 {other_file} 的四语切换链接")

    # 零旧上游死链检查
    if "godarrenw/mi_remote_control" in text:
        errors.append(f"{filename}: 残留旧上游死链 godarrenw/mi_remote_control")

    # 零 Emoji 检查
    for lineno, line in enumerate(lines, start=1):
        m = EMOJI_RE.search(line)
        if m:
            ch = m.group(0)
            errors.append(f"{filename}:{lineno}: 检测到禁止的 Emoji 字符 U+{ord(ch):04X} ({ch!r})")

    # 必含 10 张语言专属 SVG（新版 brand-e）
    for svg in REQUIRED_SVGS:
        expected = f"./assets/brand-e/readme/{lang}/{svg}"
        if expected not in text:
            errors.append(f"{filename}: 未嵌入对应语言资产 {expected}")

    # 必含共用硬件陈列图（新版 brand-e）
    if "./assets/brand-e/readme/hardware-lineup.png" not in text:
        errors.append(f"{filename}: 未嵌入共用硬件陈列图 ./assets/brand-e/readme/hardware-lineup.png")

    # 必含全部精选真实 V1 截图
    for png_name in REQUIRED_SCREENSHOTS:
        expected = f"./assets/readme/screenshots/{png_name}"
        if expected not in text:
            errors.append(f"{filename}: 未嵌入精选 V1 实拍截图 {expected}")

    # 检查全部相对路径（<img src="..."> 与 Markdown 链接）指向的本地文件 100% 存在
    refs = set(IMG_SRC_RE.findall(text)) | set(MD_LINK_RE.findall(text))
    for ref in sorted(refs):
        if ref.startswith(("http://", "https://", "mailto:", "#")):
            continue
        rel_path = ref.split("#", 1)[0].split("?", 1)[0]
        if not rel_path:
            continue
        target = (path.parent / rel_path).resolve()
        if not target.is_relative_to(root):
            errors.append(f"{filename}: 相对路径逃逸仓库根目录 -> {ref}")
        elif not target.exists():
            errors.append(f"{filename}: 相对路径目标不存在 -> {ref}")

# 3. 同步扫描四语言 40 张 SVG 确保零 Emoji
for _, lang in READMES:
    for svg in REQUIRED_SVGS:
        svg_path = root / "assets" / "brand-e" / "readme" / lang / svg
        if svg_path.is_file():
            svg_text = svg_path.read_text(encoding="utf-8")
            m = EMOJI_RE.search(svg_text)
            if m:
                ch = m.group(0)
                errors.append(f"assets/brand-e/readme/{lang}/{svg}: 检测到禁止的 Emoji 字符 U+{ord(ch):04X}")

if errors:
    for err in errors:
        print(f"FAIL  {err}", file=sys.stderr)
    sys.exit(1)

print(
    f"PASS  四语言 README（{len(READMES)} 份）+ {len(REQUIRED_SVGS) * len(READMES)} 张 brand-e SVG "
    f"+ hardware-lineup.png + {len(REQUIRED_SCREENSHOTS)} 张真实 V1 PNG 全量链接、互链与零 Emoji 校验通过"
)
PY
