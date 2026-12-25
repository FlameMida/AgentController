#!/bin/bash
# check-brand-assets.sh — 校验 Resources/BrandLogos 目录下全部 19 项官方品牌 PNG
#（7 AI Agent + 4 音乐播放器 + Chrome/飞书/cmux/Ghostty/iTerm2 + 3 语音工具）完整、格式合法且无旁车污染。
# 用法：scripts/check-brand-assets.sh <resources_dir>

set -euo pipefail

if [ "$#" -ne 1 ]; then
    echo "[ERROR] 用法: $0 <resources_dir>" >&2
    exit 2
fi

RES_DIR="$1"
BRAND_DIR="$RES_DIR/BrandLogos"
FAIL=0

if [ -L "$BRAND_DIR" ]; then
    echo "FAIL  拒绝符号链接品牌资源目录: $BRAND_DIR" >&2
    exit 1
fi
if [ ! -d "$BRAND_DIR" ]; then
    echo "FAIL  缺少品牌资源目录: $BRAND_DIR" >&2
    exit 1
fi

EXPECTED_LOGOS=(
    claude_code.png
    claude_desktop.png
    codex_cli.png
    chatgpt_app.png
    agy.png
    agy_cli.png
    pi_agent.png
    spotify.png
    yt_music.png
    qq_music.png
    netease_music.png
    chrome.png
    feishu.png
    cmux.png
    ghostty.png
    iterm2.png
    chatterfly.png
    doubao.png
    bageshuo.png
)

for logo in "${EXPECTED_LOGOS[@]}"; do
    LOGO_PATH="$BRAND_DIR/$logo"
    if [ -L "$LOGO_PATH" ]; then
        echo "FAIL  拒绝符号链接品牌图标: $LOGO_PATH" >&2
        FAIL=1
    elif [ ! -f "$LOGO_PATH" ] || [ ! -s "$LOGO_PATH" ]; then
        echo "FAIL  缺少或空文件官方品牌图标: $LOGO_PATH" >&2
        FAIL=1
    elif ! file -b -- "$LOGO_PATH" | grep -q "^PNG image data"; then
        echo "FAIL  官方品牌图标非 PNG 格式: $LOGO_PATH" >&2
        FAIL=1
    fi
done

JUNK="$(find "$BRAND_DIR/" \( -name '.DS_Store' -o -name '._*' \))"
if [ -n "$JUNK" ]; then
    echo "FAIL  品牌资源目录发现旁车污染文件: $JUNK" >&2
    FAIL=1
fi

# 校验 AgentController 自身品牌图标（AppIcon.icns / AppIcon-master.png / MenuBarTemplate 1x&2x）
for app_asset in AppIcon.icns AppIcon-master.png MenuBarTemplate.png MenuBarTemplate@2x.png; do
    ASSET_PATH="$RES_DIR/$app_asset"
    if [ -L "$ASSET_PATH" ]; then
        echo "FAIL  拒绝符号链接应用品牌图标: $ASSET_PATH" >&2
        FAIL=1
    elif [ ! -f "$ASSET_PATH" ] || [ ! -s "$ASSET_PATH" ]; then
        echo "FAIL  缺少或空文件应用品牌图标: $ASSET_PATH" >&2
        FAIL=1
    elif [[ "$app_asset" == *.png ]] && ! file -b -- "$ASSET_PATH" | grep -q "^PNG image data"; then
        echo "FAIL  应用品牌图标非 PNG 格式: $ASSET_PATH" >&2
        FAIL=1
    elif [[ "$app_asset" == *.icns ]] && ! file -b -- "$ASSET_PATH" | grep -q "Mac OS X icon"; then
        echo "FAIL  应用图标非有效 ICNS 格式: $ASSET_PATH" >&2
        FAIL=1
    fi
done

if [ "$FAIL" -eq 0 ]; then
    echo "PASS  全部 ${#EXPECTED_LOGOS[@]} 项场景品牌 PNG 与 4 项小遥应用/菜单栏图标完整且格式校验通过"
fi
exit "$FAIL"
