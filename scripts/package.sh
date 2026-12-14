#!/bin/bash
# package.sh — 组装并签名 AgentController.app，产出可分发 zip。
#
# 产物：dist/AgentController.app + dist/AgentController-<version>.zip
#
# 签名策略：
#   - 必须用固定自签证书 "AgentController Dev" 签名（DR 锚定 certificate leaf，TCC 授权跨重编译存活）。
#   - 证书不存在则硬失败退出，绝不静默回退 ad-hoc（ad-hoc DR 锚 cdhash，每次重编译掉权限）。

set -euo pipefail
cd "$(dirname "$0")/.."

CERT_CN="AgentController Dev"
BUNDLE_ID="com.agentcontroller.app"   # 固定不变——DR 的一半，改了就掉 TCC 授权
DIST="dist"
APP="$DIST/AgentController.app"

UNSIGNED=0
[ "${1:-}" = "--unsigned" ] && UNSIGNED=1

SIGN_KEYCHAIN="${AGENTCONTROLLER_SIGNING_KEYCHAIN:-${MIREMOTE_SIGNING_KEYCHAIN:-}}"
identity_available() {
    if security find-identity -v -p codesigning ${SIGN_KEYCHAIN:+"$SIGN_KEYCHAIN"} 2>/dev/null | grep -q "$CERT_CN"; then
        return 0
    fi
    [ -n "$SIGN_KEYCHAIN" ] && security find-identity -p codesigning "$SIGN_KEYCHAIN" 2>/dev/null | grep -q "$CERT_CN"
}

# ---- 0. 证书检查：缺证书硬失败，绝不静默 ad-hoc 回退 ----
if [ "$UNSIGNED" = "0" ] && ! identity_available; then
    echo "[ERROR] 找不到可用的代码签名证书 \"$CERT_CN\"。" >&2
    echo "" >&2
    echo "   AgentController 必须用固定证书签名，否则 TCC 权限（辅助功能/输入监控）" >&2
    echo "   每次重编译都会失效。禁止回退 ad-hoc 签名。" >&2
    echo "" >&2
    echo "   请先执行一次性初始化：" >&2
    echo "     ./scripts/setup-signing.sh" >&2
    echo "   并按提示完成\"始终信任\"与 partition list 两个手动步骤。" >&2
    exit 1
fi

# ---- 1. 构建 release 二进制 ----
echo "-- 构建 release 二进制"
RELEASE=1 ./build.sh

# ---- 2. 版本号：唯一版本号文件 VERSION（默认 1.0.0） ----
SHORT_VERSION="$(tr -d '[:space:]' < VERSION 2>/dev/null || echo "1.0.0")"
BUILD_VERSION="$(git rev-list --count HEAD 2>/dev/null || echo "1")"
echo "-- 版本: $SHORT_VERSION (build $BUILD_VERSION)"

# ---- 3. 组装 .app ----
echo "-- 组装 $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

sed -e "s/@SHORT_VERSION@/$SHORT_VERSION/" \
    -e "s/@BUILD_VERSION@/$BUILD_VERSION/" \
    Resources/Info-app.plist > "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist" >/dev/null

cp .build/AgentController "$APP/Contents/MacOS/AgentController"
chmod +x "$APP/Contents/MacOS/AgentController"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Resources/AppIcon-master.png "$APP/Contents/Resources/AppIcon-master.png"
cp Resources/MenuBarTemplate.png "$APP/Contents/Resources/MenuBarTemplate.png"
cp Resources/MenuBarTemplate@2x.png "$APP/Contents/Resources/MenuBarTemplate@2x.png"

if [ -f "Resources/default-config.json" ]; then
    cp Resources/default-config.json "$APP/Contents/Resources/"
fi

# 3D .usdz 模型、Manifest 与 2D 明暗立绘/热区（共 25 项运行时资产）
cp -R Resources/RemoteModels "$APP/Contents/Resources/RemoteModels"
cp -R Resources/RemoteArtwork "$APP/Contents/Resources/RemoteArtwork"

# 内置官方原签 BlackHole 2ch 安装包与语音工具品牌图标
cp -R Resources/AudioDrivers "$APP/Contents/Resources/AudioDrivers"
cp -R Resources/BrandLogos "$APP/Contents/Resources/BrandLogos"

# 开源协议与上游归属声明（随分发包附带，满足 GPL-3.0 与上游 MIT 保留条款）
cp LICENSE "$APP/Contents/Resources/LICENSE"
cp THIRD_PARTY_LICENSES.md "$APP/Contents/Resources/THIRD_PARTY_LICENSES.md"

# ---- 3.5 清理 AppleDouble 与 Finder 旁车文件并校验内置音频/品牌资产门禁 ----
find "$APP" \( -name '._*' -o -name '.DS_Store' \) -delete 2>/dev/null || true
bash scripts/check-audio-assets.sh "$APP/Contents/Resources"
bash scripts/check-brand-assets.sh "$APP/Contents/Resources"

# ---- 4. 签名（从内到外） ----
if [ "$UNSIGNED" = "1" ]; then
    echo "[WARN] --unsigned：ad-hoc 签名（CI/预览通道，TCC 授权不跨版本存活）"
    codesign --force --identifier "$BUNDLE_ID" --sign - "$APP"
else
    echo "-- 签名（证书: ${CERT_CN}, identifier: ${BUNDLE_ID}）"
    codesign --force \
        --identifier "$BUNDLE_ID" \
        --sign "$CERT_CN" \
        ${SIGN_KEYCHAIN:+--keychain "$SIGN_KEYCHAIN"} \
        "$APP"

    DR="$(codesign -d -r- "$APP" 2>&1 | grep '^designated' || true)"
    if ! echo "$DR" | grep -q 'certificate leaf'; then
        echo "[ERROR] 签名后的 Designated Requirement 未锚定 certificate leaf：" >&2
        echo "   $DR" >&2
        echo "   TCC 授权将无法跨重编译存活。检查证书是否已设\"始终信任\"。" >&2
        exit 1
    fi
    echo "   DR: $DR"
fi
codesign --verify --strict "$APP"

# ---- 5. 打 zip（ditto 保留签名/扩展属性） ----
SUFFIX=""; [ "$UNSIGNED" = "1" ] && SUFFIX="-unsigned"
ZIP="$DIST/AgentController-$SHORT_VERSION$SUFFIX.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
echo "[OK] 完成: $APP"
echo "[OK] 分发包: $ZIP"
