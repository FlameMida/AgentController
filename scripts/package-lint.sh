#!/bin/bash
# package-lint.sh — 验证 scripts/package.sh 的产物 AgentController.app 是否合格。
#
# 检查项：
#   1. codesign --verify --strict 通过
#   2. Designated Requirement 锚定 certificate leaf（非 cdhash）且叶证书匹配固定证书
#   3. plutil -lint Info.plist 通过 + Bundle ID / ShortVersion / Name 全部匹配
#   4. 主可执行文件存在且为 Mach-O 可执行
#   5. zip 往返（ditto 解压）后签名与身份一致
#   5b. DMG 打包挂载校验（SKIP_DMG=1 可跳过）
#   6. DR 一致性：重编译+重签名后 DR 逐字一致（SKIP_DR_CONSISTENCY=1 可跳过）

set -euo pipefail
cd "$(dirname "$0")/.."

if [ "$#" -gt 0 ]; then
    echo "[ERROR] package-lint.sh 不接受参数（检查对象固定为 dist/AgentController.app）" >&2
    exit 2
fi
APP="dist/AgentController.app"
CERT_CN="AgentController Dev"
EXPECTED_BID="com.agentcontroller.app"
EXPECTED_NAME="AgentController"
EXPECTED_VERSION="$(tr -d '[:space:]' < VERSION 2>/dev/null || echo "1.0.0")"
SIGN_KEYCHAIN="${AGENTCONTROLLER_SIGNING_KEYCHAIN:-${MIREMOTE_SIGNING_KEYCHAIN:-}}"

FAIL=0
note() { echo "  $1"; }
pass() { echo "PASS  $1"; }
fail() { echo "FAIL  $1" >&2; FAIL=1; }

[ -d "$APP" ] || { echo "[ERROR] 找不到 ${APP}，先跑 scripts/package.sh" >&2; exit 1; }

# 1. 签名验证
if codesign --verify --strict --verbose=2 "$APP" 2>/dev/null; then
    pass "codesign --verify --strict"
else
    fail "codesign --verify --strict"
fi

# 2. DR 锚定证书 + 叶证书匹配固定开发证书
DR1="$(codesign -d -r- "$APP" 2>&1 | grep '^designated' || true)"
CDHASH1="$(codesign -d --verbose=4 "$APP" 2>&1 | sed -n 's/^CDHash=//p' | head -1)"
if echo "$DR1" | grep -q 'certificate leaf'; then
    pass "DR 锚定 certificate leaf"
    note "$DR1"
else
    fail "DR 未锚定 certificate leaf（当前: ${DR1:-<空>}）"
fi
if echo "$DR1" | grep -q 'cdhash'; then
    fail "DR 含 cdhash——重编译必掉 TCC 授权"
fi
CERT_TMP="$(mktemp -d)"
if codesign -d "--extract-certificates=$CERT_TMP/app-cert" "$APP" >/dev/null 2>&1 && [ -f "$CERT_TMP/app-cert0" ]; then
    APP_CERT_SHA="$(shasum -a 256 "$CERT_TMP/app-cert0" | awk '{print $1}')"
    if security find-certificate -c "$CERT_CN" -p ${SIGN_KEYCHAIN:+"$SIGN_KEYCHAIN"} 2>/dev/null \
        | openssl x509 -outform DER > "$CERT_TMP/keychain-cert.der" 2>/dev/null; then
        KC_CERT_SHA="$(shasum -a 256 "$CERT_TMP/keychain-cert.der" | awk '{print $1}')"
        if [ -n "$APP_CERT_SHA" ] && [ "$APP_CERT_SHA" = "$KC_CERT_SHA" ]; then
            pass "叶证书匹配固定证书 ${CERT_CN}"
        else
            fail "叶证书与钥匙串固定证书 ${CERT_CN} 不一致"
        fi
    else
        fail "钥匙串中找不到固定证书 ${CERT_CN}"
    fi
else
    fail "无法提取 app 叶证书"
fi
rm -rf "$CERT_TMP"

# 3. Info.plist
PLIST="$APP/Contents/Info.plist"
if plutil -lint "$PLIST" >/dev/null 2>&1; then
    pass "plutil -lint Info.plist"
else
    fail "plutil -lint Info.plist"
fi
for KEY in CFBundleIdentifier CFBundleShortVersionString CFBundleName NSBluetoothAlwaysUsageDescription LSMinimumSystemVersion CFBundleVersion; do
    if /usr/libexec/PlistBuddy -c "Print :$KEY" "$PLIST" >/dev/null 2>&1; then
        pass "Info.plist 含 $KEY ($(/usr/libexec/PlistBuddy -c "Print :$KEY" "$PLIST"))"
    else
        fail "Info.plist 缺 $KEY"
    fi
done
BID="$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$PLIST" 2>/dev/null || true)"
[ "$BID" = "$EXPECTED_BID" ] && pass "bundle id 固定 ${EXPECTED_BID}" || fail "bundle id 漂移: $BID"
VER="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$PLIST" 2>/dev/null || true)"
[ "$VER" = "$EXPECTED_VERSION" ] && pass "CFBundleShortVersionString == ${EXPECTED_VERSION}" || fail "版本号漂移: $VER (预期 ${EXPECTED_VERSION})"
BNAME="$(/usr/libexec/PlistBuddy -c "Print :CFBundleName" "$PLIST" 2>/dev/null || true)"
[ "$BNAME" = "$EXPECTED_NAME" ] && pass "CFBundleName == ${EXPECTED_NAME}" || fail "CFBundleName 漂移: $BNAME"

# 4. 主可执行
BIN="$APP/Contents/MacOS/AgentController"
if [ -x "$BIN" ] && file "$BIN" | grep -q 'Mach-O'; then
    pass "主可执行存在且为 Mach-O 可执行"
else
    fail "主可执行缺失/不可执行"
fi

# 4b. 3D/2D 遥控器运行时资产（25 项完整性 + 零旁车污染）
if bash scripts/check-remote-assets.sh "$APP/Contents/Resources"; then
    :
else
    fail "遥控器 3D/2D 运行时资产不完整或含旁车污染"
fi

# 4c. 内置 BlackHole 2ch 原签安装包（SHA-256 + Apple Developer ID）与语音品牌图标
if bash scripts/check-audio-assets.sh "$APP/Contents/Resources"; then
    :
else
    fail "BlackHole 2ch 内置安装包或语音品牌图标校验失败"
fi

# 4d. 19 项官方品牌图标（7 AI Agent + 4 音乐播放器 + 日常效率/终端 + 3 语音工具）
if bash scripts/check-brand-assets.sh "$APP/Contents/Resources"; then
    :
else
    fail "19 项官方品牌图标校验失败或含旁车污染"
fi

# 5. zip 往返后签名/身份仍有效
ZIP="dist/AgentController-${EXPECTED_VERSION}.zip"
if [ -f "$ZIP" ]; then
    RT="$(mktemp -d)"
    ditto -x -k "$ZIP" "$RT"
    RT_APP="$RT/AgentController.app"
    RT_DR="$(codesign -d -r- "$RT_APP" 2>&1 | grep '^designated' || true)"
    RT_CDHASH="$(codesign -d --verbose=4 "$RT_APP" 2>&1 | sed -n 's/^CDHash=//p' | head -1)"
    RT_BID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$RT_APP/Contents/Info.plist" 2>/dev/null || true)"
    if codesign --verify --strict "$RT_APP" 2>/dev/null \
        && [ -n "$CDHASH1" ] && [ "$RT_CDHASH" = "$CDHASH1" ] \
        && [ "$RT_DR" = "$DR1" ] && [ "$RT_BID" = "$BID" ]; then
        pass "zip 往返后签名有效 ($ZIP)"
    else
        fail "zip 往返后签名/CDHash/DR/bundle id 与当前 app 不一致 ($ZIP)"
    fi
    rm -rf "$RT"
else
    fail "找不到当前版本正式 ZIP: $ZIP"
fi

# 5b. DMG 打包验证
if [ "${SKIP_DMG:-0}" = "1" ]; then
    note "跳过 DMG 验证 (SKIP_DMG=1)"
else
    echo "-- DMG：make-dmg.sh + 挂载校验 ..."
    if ./scripts/make-dmg.sh >/dev/null 2>&1; then
        pass "make-dmg.sh 生成 DMG"
    else
        fail "make-dmg.sh 失败（正式流程需已签名 app）"
    fi
    DMG="dist/AgentController-${EXPECTED_VERSION}.dmg"
    if [ ! -f "$DMG" ]; then
        fail "找不到 ${DMG}"
    else
        note "$DMG"
        if hdiutil verify "$DMG" >/dev/null 2>&1; then
            pass "hdiutil verify 校验和有效"
        else
            fail "hdiutil verify 校验和无效"
        fi
        INFO="$(hdiutil attach "$DMG" -nobrowse -readonly 2>/dev/null || true)"
        MNT="$(echo "$INFO" | grep -o '/Volumes/.*' | head -1)"
        if [ -n "$MNT" ] && [ -d "$MNT" ]; then
            pass "DMG 可挂载 ($MNT)"
            [ -d "$MNT/AgentController.app" ] && pass "卷内含 AgentController.app" || fail "卷内缺 AgentController.app"
            [ "$(readlink "$MNT/Applications" 2>/dev/null)" = "/Applications" ] \
                && pass "卷内含 /Applications 软链" || fail "卷内缺 /Applications 软链"
            [ -f "$MNT/README.txt" ] && pass "卷内含 README.txt" || fail "卷内缺 README.txt"
            if codesign --verify --strict "$MNT/AgentController.app" 2>/dev/null; then
                pass "卷内 app 签名有效"
            else
                fail "卷内 app 签名无效"
            fi
            hdiutil detach "$MNT" >/dev/null 2>&1 || hdiutil detach "$MNT" -force >/dev/null 2>&1 || true
        else
            fail "DMG 挂载失败"
        fi
    fi
fi

# 6. DR 一致性
if [ "${SKIP_DR_CONSISTENCY:-0}" = "1" ]; then
    note "跳过 DR 一致性检查 (SKIP_DR_CONSISTENCY=1)"
else
    echo "-- DR 一致性：二次构建对比 codesign -d -r- ..."
    ./scripts/package.sh >/dev/null
    DR2="$(codesign -d -r- "$APP" 2>&1 | grep '^designated' || true)"
    if [ -n "$DR1" ] && [ "$DR1" = "$DR2" ]; then
        pass "两次构建 DR 逐字一致（TCC 授权可跨重编译存活）"
    else
        fail "两次构建 DR 不一致："
        note "第一次: $DR1"
        note "第二次: $DR2"
    fi
fi

if [ "$FAIL" = "0" ]; then
    echo "[OK] package-lint 全部通过"
else
    echo "[ERROR] package-lint 存在失败项" >&2
fi
exit "$FAIL"
