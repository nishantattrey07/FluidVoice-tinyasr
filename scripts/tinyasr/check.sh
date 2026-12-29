#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
revision=c2e03f26442ab2e4b9e14c3919a85eede2f86d84
cache="${TINYASR_TEST_CACHE:-$PWD/DerivedData/TinyASR/$revision}"
if [[ -z ${TINYASR_TEST_CACHE:-} ]]; then bash scripts/tinyasr/build.sh engine; fi
for asset in en-ru-uk.tzf hi-mr-ur.tzf silero_vad.onnx; do
    if [[ ! -s "$cache/$asset.gz" ]]; then
        git -C "$cache/source" show "$revision:models/$asset.gz" > "$cache/$asset.gz.tmp"
        mv "$cache/$asset.gz.tmp" "$cache/$asset.gz"
    fi
done
ffmpeg -nostdin -v error -y -i Tests/FluidDictationIntegrationTests/Resources/dictation_fixture.wav \
    -ac 1 -ar 16000 -f f32le "$cache/speech.raw"
swiftc -parse-as-library -O -D TINYASR_SMOKE -I "$cache/include" \
    Sources/Fluid/Services/TinyASRProvider.swift scripts/tinyasr/Checks.swift \
    -L "$cache/target/release" -o "$cache/check"
"$cache/check" "$cache"
