#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
[[ $(uname -m) == arm64 ]] || { echo 'Use an Apple Silicon Mac.' >&2; exit 1; }
revision=c2e03f26442ab2e4b9e14c3919a85eede2f86d84
cache="$PWD/DerivedData/TinyASR/$revision"
src="$cache/source"
mkdir -p "$cache/include"
if [[ ! -d "$src/.git" ]]; then
    git clone --no-checkout --filter=blob:none https://github.com/dkaraush/tinyasr.git "$src"
fi
git -C "$src" sparse-checkout set src include
git -C "$src" checkout --detach "$revision"
export MACOSX_DEPLOYMENT_TARGET=15.0
cargo build --jobs 2 --offline --release --features c-api --manifest-path "$src/Cargo.toml" --target-dir "$cache/target"
cp "$src/include/tinyasr.h" "$cache/include/"
echo 'module CTinyASR { header "tinyasr.h" link "tinyasr" export * }' > "$cache/include/module.modulemap"
[[ ${1:-} != engine ]] || exit 0
export FLUIDVOICE_TINYASR_ROOT="$cache"
bash build.sh "${1:-public}"
app="${FLUIDVOICE_DERIVED_DATA_PATH:-$PWD/DerivedData}/Build/Products/Debug/FluidVoice Debug.app"
binary="$app/Contents/MacOS/FluidVoice Debug"
if [[ -f "$binary.debug.dylib" ]]; then binary="$binary.debug.dylib"; fi
nm "$binary" | grep '_tinyasr_load_file$' >/dev/null
echo "$app"
