#!/bin/bash
# 生成可立即实机验收的 ad-hoc 测试包。
# 正式分发仍必须使用 package.sh + 固定 AgentController Dev 证书；本包换版本后可能需要重新授予 TCC 权限。

set -euo pipefail
cd "$(dirname "$0")/.."

DIST="dist"
APP="$DIST/AgentController-Test.app"
BUNDLE_ID="com.agentcontroller.app"
SHORT_VERSION="$(tr -d '[:space:]' < VERSION 2>/dev/null || echo "1.0.0")"
BUILD_VERSION="$(git rev-list --count HEAD 2>/dev/null || echo 1)"

echo "-- 构建 release 测试二进制"
RELEASE=1 ./build.sh
.build/AgentController --self-test >/dev/null

echo "-- 组装 $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
sed -e "s/@SHORT_VERSION@/$SHORT_VERSION/" \
    -e "s/@BUILD_VERSION@/$BUILD_VERSION/" \
    Resources/Info-app.plist > "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName AgentController Test" "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist" >/dev/null
cp .build/AgentController "$APP/Contents/MacOS/AgentController"
chmod +x "$APP/Contents/MacOS/AgentController"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Resources/AppIcon-master.png "$APP/Contents/Resources/AppIcon-master.png"
cp Resources/MenuBarTemplate.png "$APP/Contents/Resources/MenuBarTemplate.png"
cp Resources/MenuBarTemplate@2x.png "$APP/Contents/Resources/MenuBarTemplate@2x.png"
cp -R Resources/RemoteModels "$APP/Contents/Resources/RemoteModels"
cp -R Resources/RemoteArtwork "$APP/Contents/Resources/RemoteArtwork"
cp -R Resources/AudioDrivers "$APP/Contents/Resources/AudioDrivers"
cp -R Resources/BrandLogos "$APP/Contents/Resources/BrandLogos"
cp LICENSE "$APP/Contents/Resources/LICENSE"
cp THIRD_PARTY_LICENSES.md "$APP/Contents/Resources/THIRD_PARTY_LICENSES.md"
find "$APP" \( -name '._*' -o -name '.DS_Store' \) -delete 2>/dev/null || true
bash scripts/check-audio-assets.sh "$APP/Contents/Resources"
bash scripts/check-brand-assets.sh "$APP/Contents/Resources"

echo "-- ad-hoc 签名（仅限本轮测试）"
codesign --force --identifier "$BUNDLE_ID" --sign - "$APP"
codesign --verify --strict "$APP"

ZIP="$DIST/AgentController-Test.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"

ROUNDTRIP="$(mktemp -d)"
trap 'rm -rf "$ROUNDTRIP"' EXIT
ditto -x -k "$ZIP" "$ROUNDTRIP"
codesign --verify --strict "$ROUNDTRIP/AgentController-Test.app"
bash scripts/check-audio-assets.sh "$ROUNDTRIP/AgentController-Test.app/Contents/Resources"
bash scripts/check-brand-assets.sh "$ROUNDTRIP/AgentController-Test.app/Contents/Resources"

echo "[OK] 测试 App: $APP"
echo "[OK] 安装包: $ZIP"
echo "[WARN] 此包为 ad-hoc 测试签名；更新测试包后可能需要重新授权。"
