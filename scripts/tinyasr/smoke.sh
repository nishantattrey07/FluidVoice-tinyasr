#!/bin/bash
set -euo pipefail
case "${1:-}" in
    en) model=en-ru-uk.tzf ;;
    hi) model=hi-mr-ur.tzf ;;
    *) echo "Usage: $0 en|hi recording.m4a" >&2; exit 2 ;;
esac
[[ $# == 2 && -r "$2" ]] || { echo "Provide a readable recording" >&2; exit 2; }
for tool in git cargo swiftc ffmpeg gzip; do
    command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 1; }
done
root=$(cd "$(dirname "$0")/../.." && pwd)
revision=c2e03f26442ab2e4b9e14c3919a85eede2f86d84
cache="$HOME/Library/Caches/FluidVoice-TinyASR/$revision"
mkdir -p "$cache"
src="$cache/source"
if [[ ! -d "$src/.git" ]]; then git init -q "$src"; fi
if ! git -C "$src" cat-file -e "$revision^{commit}" 2>/dev/null; then
    git -C "$src" fetch --depth=1 https://github.com/dkaraush/tinyasr.git "$revision"
fi
git -C "$src" checkout -q --detach "$revision"
cargo build --manifest-path "$src/Cargo.toml" --target-dir "$cache/target" --release --features c-api
for asset in "$model" silero_vad.onnx; do
    gzip -dc "$src/models/$asset.gz" > "$cache/$asset.tmp"
    mv "$cache/$asset.tmp" "$cache/$asset"
done
mkdir -p "$cache/include"
cp "$src/include/"*.h "$cache/include/"
echo 'module CTinyASR { header "tinyasr.h" export * }' > "$cache/include/module.modulemap"
swiftc -parse-as-library -O -D TINYASR_SMOKE -I "$cache/include" \
    "$root/Sources/Fluid/Services/TinyASRProvider.swift" "$root/scripts/tinyasr/Smoke.swift" \
    "$cache/target/release/libtinyasr.a" -o "$cache/smoke"
ffmpeg -nostdin -v error -i "$2" -ac 1 -ar 16000 -f f32le - | "$cache/smoke" "$cache" "$1"
