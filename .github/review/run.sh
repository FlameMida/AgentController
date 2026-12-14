#!/usr/bin/env bash
# 仅从固定版本取得运行时和权重，PR 内容不会用作命令、参数或路径。
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
model="$RUNNER_TEMP/qwen/weights.gguf"
digest=509287f78cb4d4cf6b3843734733b914b2c158e43e22a7f4bf5e963800894d3c
revision=13fb94bfda8c8cf22497dc57b78f391a9acb426a
mkdir -p "$RUNNER_TEMP/qwen" "$RUNNER_TEMP/llama"
cd "$RUNNER_TEMP"
fetch() {
    curl --proto '=https' --proto-redir '=https' --fail --silent --show-error --location \
        --retry 3 --retry-delay 3 --max-time 480 --output "$2" "$1"
}
fetch 'https://github.com/ggml-org/llama.cpp/releases/download/b13171/llama-b13171-bin-ubuntu-x64.tar.gz' llama.tgz
echo '9dfd06783e12d2d03db426fa77497f380acea847b8b3ce1c24b9d6b11b401e9b  llama.tgz' | sha256sum -c -
tar -xzf llama.tgz -C llama --strip-components=1
if [[ ! -f "$model" ]]; then
    fetch "https://huggingface.co/Qwen/Qwen2.5-Coder-7B-Instruct-GGUF/resolve/$revision/qwen2.5-coder-7b-instruct-q4_k_m.gguf?download=true" "$model.part"
    mv "$model.part" "$model"
fi
printf '%s  %s\n' "$digest" "$model" | sha256sum -c -
# 不输出服务器日志，避免把补丁和模型的原始内容写到 Actions 日志。
LD_LIBRARY_PATH="$RUNNER_TEMP/llama" llama/llama-server --model "$model" --alias reviewer \
    --ctx-size 8192 --threads 4 --parallel 1 --no-warmup --no-webui --host 127.0.0.1 --port 18942 \
    > "$RUNNER_TEMP/llama.log" 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
python3 -I "$here/review.py" infer
