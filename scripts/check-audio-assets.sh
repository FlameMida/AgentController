#!/bin/bash
# check-audio-assets.sh — 校验 Resources 目录下 BlackHole 2ch 内置 .pkg（SHA-256 + 官方 Developer ID 签名）
# 与语音工具官方品牌 PNG 完整且无旁车污染。
# 用法：scripts/check-audio-assets.sh <resources_dir>

set -euo pipefail

if [ "$#" -ne 1 ]; then
    echo "[ERROR] 用法: $0 <resources_dir>" >&2
    exit 2
fi

RES_DIR="$1"
FAIL=0

MANIFEST="$RES_DIR/AudioDrivers/blackhole.json"
if [ ! -s "$MANIFEST" ]; then
    echo "FAIL  缺少或空文件 BlackHole 锁定清单: $MANIFEST" >&2
    exit 1
fi

PARSED="$(python3 - "$MANIFEST" <<'PY'
import json, sys
p = sys.argv[1]
try:
    data = json.load(open(p, encoding="utf-8"))
except Exception as e:
    print(f"ERROR:{e}", file=sys.stderr)
    sys.exit(1)
req = ["version", "pkgFilename", "sha256", "deviceUID", "expectedDeveloperTeamID", "expectedSignerPrefix"]
missing = [k for k in req if not isinstance(data.get(k), str) or not data.get(k).strip()]
if missing:
    print(f"MISSING:{','.join(missing)}", file=sys.stderr)
    sys.exit(1)
for k in req:
    print(data[k])
PY
)" || {
    echo "FAIL  BlackHole 清单 JSON 校验失败: $MANIFEST" >&2
    exit 1
}

PINNED_TEAM_ID="Q5C99V536K"
PINNED_SIGNER="Developer ID Installer: Existential Audio Inc. (Q5C99V536K)"

BH_VERSION="$(printf '%s\n' "$PARSED" | sed -n '1p')"
BH_PKG_NAME="$(printf '%s\n' "$PARSED" | sed -n '2p')"
BH_SHA256="$(printf '%s\n' "$PARSED" | sed -n '3p')"
BH_UID="$(printf '%s\n' "$PARSED" | sed -n '4p')"
BH_TEAM_ID="$(printf '%s\n' "$PARSED" | sed -n '5p')"
BH_SIGNER="$(printf '%s\n' "$PARSED" | sed -n '6p')"

if [ "$BH_TEAM_ID" != "$PINNED_TEAM_ID" ] || [ "$BH_SIGNER" != "$PINNED_SIGNER" ]; then
    echo "FAIL  BlackHole 清单开发者 Team ID 或签名主体偏离锚定值 ($PINNED_TEAM_ID)" >&2
    FAIL=1
fi
case "$BH_PKG_NAME" in
    */*|*\\*|*..*|"")
        echo "FAIL  BlackHole 清单 pkgFilename 含非法路径字符: $BH_PKG_NAME" >&2
        FAIL=1
        ;;
esac
if ! printf '%s\n' "$BH_SHA256" | grep -Eq '^[0-9a-fA-F]{64}$'; then
    echo "FAIL  BlackHole 清单 SHA-256 格式无效: $BH_SHA256" >&2
    FAIL=1
fi

PKG_PATH="$RES_DIR/AudioDrivers/$BH_PKG_NAME"
if [ -L "$PKG_PATH" ]; then
    echo "FAIL  拒绝符号链接 BlackHole 安装包: $PKG_PATH" >&2
    FAIL=1
elif [ ! -f "$PKG_PATH" ] || [ ! -s "$PKG_PATH" ]; then
    echo "FAIL  缺少或空文件 BlackHole 安装包: $PKG_PATH" >&2
    FAIL=1
else
    ACTUAL_SHA="$(shasum -a 256 "$PKG_PATH" | awk '{print $1}')"
    if [ "$ACTUAL_SHA" != "$BH_SHA256" ]; then
        echo "FAIL  BlackHole 安装包 SHA-256 不匹配（期望 $BH_SHA256，实得 $ACTUAL_SHA）" >&2
        FAIL=1
    fi

    if ! SIG_OUT="$(pkgutil --check-signature "$PKG_PATH" 2>&1)"; then
        echo "FAIL  pkgutil --check-signature 校验失败: $PKG_PATH" >&2
        FAIL=1
    else
        if ! printf '%s\n' "$SIG_OUT" | grep -Eq '^[[:space:]]*Status: signed by a developer certificate issued by Apple for distribution[[:space:]]*$'; then
            echo "FAIL  BlackHole 安装包未通过 Apple 分发签名校验: $PKG_PATH" >&2
            FAIL=1
        fi
        if ! printf '%s\n' "$SIG_OUT" | grep -Eq '^[[:space:]]*Notarization: trusted by the Apple notary service[[:space:]]*$'; then
            echo "FAIL  BlackHole 安装包未通过 Apple 公证服务校验: $PKG_PATH" >&2
            FAIL=1
        fi
        if ! printf '%s\n' "$SIG_OUT" | grep -Eq '^[[:space:]]*1\. Developer ID Installer: Existential Audio Inc\. \(Q5C99V536K\)[[:space:]]*$'; then
            echo "FAIL  BlackHole 安装包叶证书签名者不匹配（期望 1. $PINNED_SIGNER）" >&2
            FAIL=1
        fi
    fi
fi

for logo in chatterfly.png doubao.png bageshuo.png; do
    LOGO_PATH="$RES_DIR/BrandLogos/$logo"
    if [ ! -s "$LOGO_PATH" ]; then
        echo "FAIL  缺少或空文件语音品牌图标: $LOGO_PATH" >&2
        FAIL=1
    elif ! file "$LOGO_PATH" | grep -q "PNG image data"; then
        echo "FAIL  语音品牌图标非 PNG 格式: $LOGO_PATH" >&2
        FAIL=1
    fi
done

JUNK="$(find "$RES_DIR/AudioDrivers" "$RES_DIR/BrandLogos" \( -name '.DS_Store' -o -name '._*' \) 2>/dev/null || true)"
if [ -n "$JUNK" ]; then
    echo "FAIL  音频/品牌资源目录发现旁车污染文件: $JUNK" >&2
    FAIL=1
fi

if [ "$FAIL" -eq 0 ]; then
    echo "PASS  BlackHole 2ch v${BH_VERSION} (${BH_UID}, Team ${BH_TEAM_ID}) 原签校验与 3 项语音品牌图标完整"
fi
exit "$FAIL"
