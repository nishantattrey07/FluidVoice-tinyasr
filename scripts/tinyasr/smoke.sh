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
cache="${TINYASR_TEST_CACHE:-$root/DerivedData/TinyASR/$revision}"
if [[ -z ${TINYASR_TEST_CACHE:-} ]]; then bash "$root/scripts/tinyasr/build.sh" engine; fi
for asset in "$model" silero_vad.onnx; do
    if [[ ! -s "$cache/$asset" ]]; then
        if [[ -s "$cache/$asset.gz" ]]; then
            gzip -dc "$cache/$asset.gz" > "$cache/$asset.tmp"
        else
            git -C "$cache/source" show "$revision:models/$asset.gz" | gzip -dc > "$cache/$asset.tmp"
        fi
        mv "$cache/$asset.tmp" "$cache/$asset"
    fi
done
swiftc -parse-as-library -O -D TINYASR_SMOKE -I "$cache/include" \
    "$root/Sources/Fluid/Services/TinyASRProvider.swift" "$root/scripts/tinyasr/Smoke.swift" \
    -L "$cache/target/release" -o "$cache/smoke"
ffmpeg -nostdin -v error -i "$2" -ac 1 -ar 16000 -f f32le - | "$cache/smoke" "$cache" "$1"
