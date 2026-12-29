# TinyASR for FluidVoice

Use an Apple Silicon Mac, macOS 15 or later, Xcode 26.2 or later and a current stable Rust toolchain.
The local checks used Xcode 27.2 and Cargo 1.98.1. Use an Apple Development identity for the signed build.
The tests also require FFmpeg. The first build needs access to GitHub and the app's Swift packages.

## Build

Run these commands from the repository root on `feature/tinyasr`.

```sh
bash scripts/tinyasr/build.sh
open 'DerivedData/Build/Products/Debug/FluidVoice Debug.app'
```

The first command selects the public signed build. It checks for the decoder symbol in the product.
Use `bash scripts/tinyasr/build.sh unsigned` to diagnose compilation without a signing identity.
Use `bash scripts/tinyasr/build.sh engine` for only the library.
The ordinary build without the TinyASR settings hides these models.

The build checks out the source and headers of [TinyASR](https://github.com/dkaraush/tinyasr/tree/c2e03f26442ab2e4b9e14c3919a85eede2f86d84)
in a sparse Git checkout. Cargo builds the static C API offline. Cargo and Xcode each use at most two build jobs.
The generated module map links the library. The normal FluidVoice build handles framework layout and signing.
TinyASR and the models use the [Apache 2.0 license](https://github.com/dkaraush/tinyasr/blob/c2e03f26442ab2e4b9e14c3919a85eede2f86d84/LICENSE).
Include the applicable license and notices before redistribution.

## Use

Open the speech model picker. Select TinyASR and choose English or Hindi.
Download the model if necessary. Use the configured dictation shortcut in an editable field.
Text should appear after you stop. Use local settings and disable cloud processing for offline tests.

The model ID stores the language choice in the existing preference.
The installer downloads one language file and a private copy of the voice detector.
It checks gzip data, verifies SHA-256 of both expanded files and opens the model before it publishes the directory.
The picker checks file sizes. The loader checks the hashes again on cold load.
If the hash check fails, delete that model in the picker and download it again.
Files reside in `~/Library/Application Support/FluidVoice/TinyASR/{en,hi}`.

ASRService keeps one active TinyASR provider. A Swift actor serializes access to the native model.
Each final decode pushes mono 16 kHz Float32 samples in one-second blocks and copies the returned JSON.
Cancellation takes effect between native calls. A running native call can delay cancellation.
The provider frees each file decoder on exit. A provider reset releases the model. Explicit deletion also removes the language directory.
Final text returns through the existing dictation pipeline. No server runs.

The [C API](https://github.com/dkaraush/tinyasr/blob/c2e03f26442ab2e4b9e14c3919a85eede2f86d84/include/tinyasr.h)
has a separate streaming session API. Live previews remain off. A future implementation must reconcile partial and committed text and reset sessions on cancellation.
The [upstream demo](https://github.com/dkaraush/tinyasr/blob/c2e03f26442ab2e4b9e14c3919a85eede2f86d84/web/index.html)
describes inline English for Hindi code `hi`. Each session selects one language. Hinglish accuracy is untested.

## Verify

```sh
bash scripts/tinyasr/check.sh
TINYASR_REPEATS=10 bash scripts/tinyasr/smoke.sh en Tests/FluidDictationIntegrationTests/Resources/dictation_fixture.wav
bash scripts/tinyasr/smoke.sh hi /path/to/hindi.wav
```

The checks use both real packs and simulate the HTTP transfer with local files.
The smoke test prints the transcript. Compare the words with the source.
The test reads the complete clip into memory. Use short clips on an 8 GB Mac.
See [progress and measurements](PROGRESS.md) for the test results and acceptance checklist.
