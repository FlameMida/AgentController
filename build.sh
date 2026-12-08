#!/bin/zsh
# swiftc 直编绕开本机无完整 Xcode / SwiftPM manifest 链接问题；同时嵌入 Info-cli.plist。
set -e
cd "$(dirname "$0")"
mkdir -p .build
# -sectcreate 嵌入 Info.plist：CLI 二进制没有 bundle，蓝牙权限描述必须嵌进 __TEXT 段，否则 TCC 直接杀进程
swiftc ${RELEASE:+-O} -o .build/AgentController \
  -target arm64-apple-macosx14.0 \
  -framework ScreenCaptureKit \
  -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker Resources/Info-cli.plist \
  Sources/AgentController/App/*.swift \
  Sources/AgentController/Bluetooth/*.swift \
  Sources/AgentController/Audio/*.swift \
  Sources/AgentController/Actions/*.swift \
  Sources/AgentController/HID/*.swift \
  Sources/AgentController/Mapping/*.swift \
  Sources/AgentController/Integrations/*.swift \
  Sources/AgentController/UI/*.swift
codesign -s - --force .build/AgentController 2>/dev/null || true
echo "built .build/AgentController"
