#!/bin/bash
# check-remote-assets.sh — 校验 Resources 目录下 25 项 3D/2D 遥控器运行时资产完整且无旁车污染。
# 用法：scripts/check-remote-assets.sh <resources_dir>

set -euo pipefail

if [ "$#" -ne 1 ]; then
    echo "[ERROR] 用法: $0 <resources_dir>" >&2
    exit 2
fi

RES_DIR="$1"
FAIL=0

check_file() {
    local rel="$1"
    if [ ! -s "$RES_DIR/$rel" ]; then
        echo "FAIL  缺少或空文件运行时遥控器资产: $RES_DIR/$rel" >&2
        FAIL=1
    fi
}

for f in rc003.usdz rc001.usdz g9n9n.usdz gy3le.usdz models-manifest.json; do
    check_file "RemoteModels/$f"
done

for dir in rc003-xiaomi-2-pro rc001-xiaomi-2 g9n9n-chromecast gy3le-google-streamer; do
    for f in light@2x.png light@3x.png dark@2x.png dark@3x.png hotspots.json; do
        check_file "RemoteArtwork/$dir/$f"
    done
done

JUNK="$(find "$RES_DIR/RemoteModels" "$RES_DIR/RemoteArtwork" \( -name '.DS_Store' -o -name '._*' -o -name '*.blend' -o -name '*.blend[0-9]*' -o -name '*.glb' -o -name '*.jpg' -o -name '*.jpeg' -o -name 'photos' \) 2>/dev/null || true)"
if [ -n "$JUNK" ]; then
    echo "FAIL  发现旁车污染文件: $JUNK" >&2
    FAIL=1
fi

if [ "$FAIL" -eq 0 ]; then
    echo "PASS  遥控器 3D/2D 运行时资产完整（5 模型 + 20 立绘/热区 = 25 项，零污染）"
fi
exit "$FAIL"
