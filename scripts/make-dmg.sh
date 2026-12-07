#!/bin/bash
# make-dmg.sh — 把 dist/AgentController.app 组装成可分发的 DMG。
#
# 产物：dist/AgentController-<version>.dmg
# 卷内容：AgentController.app + 指向 /Applications 的软链 + README.txt（纯文本安装说明）
# 卷名：AgentController

set -euo pipefail
cd "$(dirname "$0")/.."

DIST="dist"
APP="$DIST/AgentController.app"
VOL_NAME="AgentController"
CERT_CN="AgentController Dev"
BUNDLE_ID="com.agentcontroller.app"
SIGN_KEYCHAIN="${AGENTCONTROLLER_SIGNING_KEYCHAIN:-${MIREMOTE_SIGNING_KEYCHAIN:-}}"

ALLOW_UNSIGNED=0
[ "${1:-}" = "--unsigned" ] && ALLOW_UNSIGNED=1

[ -d "$APP" ] || { echo "[ERROR] 找不到 ${APP}，先跑 scripts/package.sh" >&2; exit 1; }

check_dr() {
    local dr
    local bid
    local cert_tmp
    local app_cert_sha
    local keychain_cert_sha
    dr="$(codesign -d -r- "$1" 2>&1 | grep '^designated' || true)"
    if ! echo "$dr" | grep -q 'certificate leaf'; then
        echo "[ERROR] $1 的 DR 未锚定 certificate leaf（当前: ${dr:-<空>}）。" >&2
        echo "   疑似 ad-hoc/未签名 app——正式 DMG 拒绝打包；开发预览请用 --unsigned。" >&2
        return 1
    fi
    if echo "$dr" | grep -q 'cdhash'; then
        echo "[ERROR] $1 的 DR 含 cdhash——重编译必掉 TCC 授权，正式 DMG 拒绝打包。" >&2
        return 1
    fi
    bid="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$1/Contents/Info.plist" 2>/dev/null || true)"
    if [ "$bid" != "$BUNDLE_ID" ]; then
        echo "[ERROR] bundle id 漂移（当前: ${bid:-<空>}，预期: ${BUNDLE_ID}）。" >&2
        return 1
    fi
    cert_tmp="$(mktemp -d)"
    if ! codesign -d "--extract-certificates=$cert_tmp/app-cert" "$1" >/dev/null 2>&1 \
        || [ ! -f "$cert_tmp/app-cert0" ]; then
        echo "[ERROR] 无法提取 app 叶证书。" >&2
        rm -rf "$cert_tmp"
        return 1
    fi
    app_cert_sha="$(shasum -a 256 "$cert_tmp/app-cert0" | awk '{print $1}')"
    if ! security find-certificate -c "$CERT_CN" -p ${SIGN_KEYCHAIN:+"$SIGN_KEYCHAIN"} 2>/dev/null \
        | openssl x509 -outform DER > "$cert_tmp/keychain-cert.der" 2>/dev/null; then
        echo "[ERROR] 钥匙串中找不到固定 ${CERT_CN} 证书。" >&2
        rm -rf "$cert_tmp"
        return 1
    fi
    keychain_cert_sha="$(shasum -a 256 "$cert_tmp/keychain-cert.der" | awk '{print $1}')"
    rm -rf "$cert_tmp"
    if [ -z "$app_cert_sha" ] || [ "$app_cert_sha" != "$keychain_cert_sha" ]; then
        echo "[ERROR] app 并非由钥匙串中的固定 ${CERT_CN} 证书签名。" >&2
        return 1
    fi
    return 0
}

if [ "$ALLOW_UNSIGNED" = "0" ]; then
    if ! codesign --verify --strict "$APP" 2>/dev/null; then
        echo "[ERROR] $APP 签名无效。正式 DMG 必须打包已签名的 app。" >&2
        echo "   先跑 scripts/package.sh 生成签名 app；开发预览可用 --unsigned 显式降级。" >&2
        exit 1
    fi
    check_dr "$APP" || exit 1
else
    echo "[WARN] --unsigned：跳过签名校验，产物仅供开发预览，切勿分发。"
fi

SHORT_VERSION="$(tr -d '[:space:]' < VERSION 2>/dev/null || echo "1.0.0")"
SUFFIX=""
[ "$ALLOW_UNSIGNED" = "1" ] && SUFFIX="-unsigned"
DMG="$DIST/AgentController-$SHORT_VERSION$SUFFIX.dmg"

echo "-- 版本: $SHORT_VERSION"
echo "-- 目标: $DMG"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

cp -R "$APP" "$STAGE/AgentController.app"
ln -s /Applications "$STAGE/Applications"

cat > "$STAGE/README.txt" <<'TXT'
AgentController 安装说明
========================

1. 把 AgentController.app 拖到本窗口里的「Applications」文件夹。

2. 首次打开：在「应用程序」里右键（或按住 Control 点击）AgentController.app
   -> 打开 -> 再点「打开」。如果仍被拦，去「系统设置 -> 隐私与安全性」底部点「仍要打开」。

3. 按应用向导授予「蓝牙」「输入监控」「辅助功能」三项权限。

项目主页：https://github.com/FlameMida/AgentController
TXT

rm -f "$DMG"
hdiutil create \
    -volname "$VOL_NAME" \
    -srcfolder "$STAGE" \
    -fs HFS+ \
    -format UDZO \
    -ov \
    "$DMG" >/dev/null

echo "[OK] 完成: $DMG"
