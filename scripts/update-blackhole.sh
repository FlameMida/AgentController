#!/bin/bash
# update-blackhole.sh — 检测 ExistentialAudio/BlackHole 上游新 Release，可选下载验签并更新随仓锁定的 .pkg 与清单。
#
# 用法：
#   scripts/update-blackhole.sh --check   # 只读检查：0=已是最新，10=上游有新版，1=失败
#   scripts/update-blackhole.sh --apply   # 上游有新版时下载并校验 Apple Developer ID 签名后原地更新清单与 .pkg

set -euo pipefail
cd "$(dirname "$0")/.."

MODE="${1:---check}"
if [ "$MODE" != "--check" ] && [ "$MODE" != "--apply" ]; then
    echo "[ERROR] 用法: $0 [--check|--apply]" >&2
    exit 2
fi

MANIFEST="Resources/AudioDrivers/blackhole.json"
[ -f "$MANIFEST" ] || { echo "[ERROR] 找不到 $MANIFEST" >&2; exit 1; }

META="$(python3 - "$MANIFEST" <<'PY'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
print(d["version"])
print(d["upstreamRepo"])
print(d["pkgFilename"])
print(d["expectedSignerPrefix"])
PY
)"
CURRENT_VER="$(printf '%s\n' "$META" | sed -n '1p')"
UPSTREAM_REPO="$(printf '%s\n' "$META" | sed -n '2p')"
PKG_NAME="$(printf '%s\n' "$META" | sed -n '3p')"
EXPECTED_SIGNER="$(printf '%s\n' "$META" | sed -n '4p')"

API_URL="https://api.github.com/repos/${UPSTREAM_REPO}/releases/latest"
AUTH_HEADER=()
if [ -n "${GITHUB_TOKEN:-}" ]; then
    AUTH_HEADER=(-H "Authorization: Bearer ${GITHUB_TOKEN}")
fi

RELEASE_JSON="$(curl -fsSL -H "Accept: application/vnd.github+json" ${AUTH_HEADER[@]+"${AUTH_HEADER[@]}"} "$API_URL")"
LATEST_VER="$(python3 - "$RELEASE_JSON" <<'PY'
import json, re, sys
data = json.loads(sys.argv[1])
tag = str(data.get("tag_name", "")).strip()
if tag.startswith(("v", "V")):
    tag = tag[1:]
if not re.fullmatch(r"\d+\.\d+(?:\.\d+)?", tag):
    print(f"INVALID_TAG:{tag}", file=sys.stderr)
    sys.exit(1)
print(tag)
PY
)"

CMP="$(python3 - "$CURRENT_VER" "$LATEST_VER" <<'PY'
import sys
def parse(v):
    parts = []
    for seg in v.lstrip("vV").split("."):
        num = ""
        for ch in seg:
            if ch.isdigit():
                num += ch
            else:
                break
        parts.append(int(num or "0"))
    while len(parts) < 3:
        parts.append(0)
    return tuple(parts[:3])
cur, lat = parse(sys.argv[1]), parse(sys.argv[2])
print("newer" if lat > cur else "uptodate")
PY
)"

echo "当前随仓锁定 BlackHole 2ch: v${CURRENT_VER}；上游最新 Release: v${LATEST_VER}"

if [ "$CMP" != "newer" ]; then
    echo "[OK] 随仓 BlackHole 2ch 已为最新上游版本"
    exit 0
fi

if [ "$MODE" = "--check" ]; then
    echo "[UPDATE] 检测到上游新版 BlackHole 2ch v${LATEST_VER}（高于当前 v${CURRENT_VER}）"
    exit 10
fi

DL_URL="https://existential.audio/downloads/BlackHole2ch-${LATEST_VER}.pkg"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT
TMP_PKG="$TMP_DIR/$PKG_NAME"

echo "-- 下载官方原签包: $DL_URL"
curl -fsSL "$DL_URL" -o "$TMP_PKG"

echo "-- 校验 Apple Developer ID Installer 签名与公证"
SIG_OUT="$(pkgutil --check-signature "$TMP_PKG" 2>&1)"
printf '%s\n' "$SIG_OUT"
printf '%s\n' "$SIG_OUT" | grep -q "Status: signed by a developer certificate issued by Apple for distribution"
printf '%s\n' "$SIG_OUT" | grep -q "Notarization: trusted by the Apple notary service"
printf '%s\n' "$SIG_OUT" | grep -qF "$EXPECTED_SIGNER"

NEW_SHA="$(shasum -a 256 "$TMP_PKG" | awk '{print $1}')"
echo "-- 验签通过，SHA-256: $NEW_SHA"

mv "$TMP_PKG" "Resources/AudioDrivers/$PKG_NAME"
python3 - "$MANIFEST" "$LATEST_VER" "$NEW_SHA" "$DL_URL" <<'PY'
import json, sys
path, ver, sha, url = sys.argv[1:5]
data = json.load(open(path, encoding="utf-8"))
data["version"] = ver
data["sha256"] = sha
data["downloadURL"] = url
with open(path, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2, ensure_ascii=False)
    f.write("\n")
PY

bash scripts/check-audio-assets.sh Resources
echo "[OK] 已更新随仓 BlackHole 2ch 至 v${LATEST_VER}（待发版评审合并）"
