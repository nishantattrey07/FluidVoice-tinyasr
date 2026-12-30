# TinyASR integration status

The signed Xcode Debug build now succeeds on Apple Silicon. Setup is complete. Live microphone capture and insertion still need verification.

## 30 December 2026

- Installed the Xcode Metal toolchain. Package resolution succeeded with normal Xcode settings.
- Used the local Apple Development team. Enabled dead code stripping for TinyASR builds to resolve the duplicate Rust personality symbol.
- Confirmed the native load symbol in the debug library. The project signing step repairs the embedded CTranscribe framework.
- Added the TinyASR module and library paths to the integration test target. Both native language checks passed.
- In the earlier SwiftPM app, activated English, Hindi and English again. The app saved tinyasr-en.
- Setup initially requested both permissions. Check their current status if recording or insertion fails.
- After setup, use a blank TextEdit document. Check the shortcut, recording indicator, final text and history. Check that cancellation inserts nothing.


## Build record

The unmodified baseline at 5db606c6 had a conditional provider and a separate decoder test.
The app had no C module, selection route, installer or file deletion for TinyASR.
Both baseline and integrated Xcode builds stopped at Swift package resolution.
The error was `sandbox-exec: sandbox_apply: Operation not permitted`. The local package checkout was empty.
Shell Git could not resolve github.com. The GitHub connector supplied the pinned source and model archives.
Each downloaded archive matched its upstream Git blob ID. Cargo built the arm64 release library offline.
The local model directories contain both verified packs. No models are tracked.

On this Mac the local cache can be used without another Rust build.
Run these commands from the repository root in a normal Terminal with working package access.
Use the [clean build instructions](README.md) if DerivedData has changed.

```sh
TINYASR_TEST_CACHE="$PWD/DerivedData/native" bash scripts/tinyasr/check.sh
FLUIDVOICE_TINYASR_ROOT="$PWD/DerivedData/native" bash build.sh public
```

The following notes describe the earlier isolated checks.
The project file passed plutil. Changed Swift sources passed parsing. The provider compiled with the
real TranscriptionProvider protocol and MainActor default isolation. The isolated harness used two
placeholder types for unrelated dictionary metadata. It loaded the installed English, Hindi and English
packs in order and called transcribeFinal successfully. This did not exercise the app's UI.

## Native tests and measurements

The release decoder ran on arm64 macOS 27.3. The harness used one decoder thread and beam 4.
Each row used a new process. CPU is process CPU time divided by elapsed decode time.
RTF is decode time divided by audio duration. RSS is resident memory in MiB.
Preload RSS was 3.6–3.7 MiB. Load time includes file verification.

| Audio | Runs | Load s | Decode s | RTF | CPU | Loaded RSS | Peak RSS | RSS after unload |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| English 1.158 s | 10 | 0.147 | 0.042–0.052 | 0.0364–0.0448 | 97.6–100% | 61.0 | 67.2 | 67.2 |
| English 11 s | 3 | 0.130 | 0.236–0.246 | 0.0214–0.0224 | 99.9% | 60.9 | 92.8 | 92.8 |
| Hindi 44.795 s | 3 | 0.143 | 1.024–1.079 | 0.0228–0.0241 | 98.6–99.7% | 70.0 | 181.3 | 157.3 |

Short English RSS increased from 66.9 to 67.2 MiB across ten calls.
Releasing file buffers during hashing reduced loaded RSS from 99.9 to 61.0 MiB in that test.
RSS did not immediately return to the initial value after unload. Long-run retention remains unqualified.
App startup, idle and active memory, total CPU and shortcut-to-insertion latency remain unmeasured.

- The [English speech](https://github.com/ggml-org/whisper.cpp/blob/master/samples/jfk.wav) matched the spoken words.
  The short repository fixture produced “Hello, fluid boys.” It missed the product name.
- The [Hindi speech](https://github.com/rhasspy/piper-samples/blob/master/samples/hi/hi_IN/pratham/medium/speaker_0.mp3)
  produced Devanagari with errors against the [reference](https://github.com/rhasspy/piper-samples/blob/master/samples/hi/hi_IN/pratham/medium/sample.txt).
  For example, the result contained डीला for नीला. Repeated outputs were stable.
- Two seconds of silence and three seconds of low white noise produced no text.
- Both packs passed staged installation with simulated transfer, offline reload, missing files, invalid gzip,
  damaged models, same-size corruption, cancellation before load and during long-input recognition,
  repeated decoding after cancellation and repeated deletion. No live download or progress UI test ran.
- The public build excludes private Fluid Intelligence. The private build script was absent.

## Manual acceptance checklist

- [ ] Build, verify signing and launch. Record startup time and idle memory.
- [ ] Grant Microphone and Accessibility access to the built app. Confirm the configured shortcut.
- [ ] Select each TinyASR language. Restart the app and verify the selection.
- [ ] Delete one pack. Confirm the other still works. Test download progress, cancellation and retry.
- [ ] Disconnect networking. Dictate into TextEdit with push-to-talk and toggle mode.
- [ ] Check the overlay, final insertion, clipboard restoration, history, dictionary, replacements and per-app settings.
- [ ] Cancel and restart quickly. Check for stale text. Test room noise and a multi-minute recording.
- [ ] Measure active and peak memory, CPU, insertion latency and memory after repeated switches.
- [ ] Switch to an existing engine and back. Run the app regression suite.
- [ ] Test Fluid Intelligence cleanup separately if the private build becomes available.

## Hosted verification

The Xcode test host stalled during dynamic loading in Documents. After build-for-testing, I applied the project signing step and copied the test products to a temporary folder. I ran test-without-building with the generated xctestrun file.

All four selected tests passed with no skips. DictationE2ETests/testTinyASREnglishThroughASRService took 0.356 seconds. It used the installed English model, the app speech service and dictation_fixture.wav. It checked for "hello" and "fluid". It did not check the product name. The other tests covered shortcut routing, key labels and accessibility preparation. None used the microphone or inserted text into another app.

## Installed app

The signed public build passed. The copied app stalled in the dynamic loader even in the user Applications folder. Removing the absolute PackageFrameworks paths and signing again resolved startup. The build script now applies this correction to signed TinyASR builds. The signing step passed strict verification on a separate build product.

The installed copy at `~/Applications/FluidVoice Debug.app` passed strict signature verification and was running at inspection.
The user reached the optional cleanup step. Selecting “I’ll set it up later” opened the dashboard.
Speech & AI showed TinyASR English on device. The saved settings confirmed completed onboarding and skipped AI setup.

The user reported a blank recording overlay in Basic mode. TinyASR currently supplies final text only.
Check layout separately from recognition. Discuss cleanup options before redesigning the overlay.
The public build lacks the private Fluid Intelligence provider. The underlying base model remains unidentified.
The next acceptance check is a real shortcut recording in TextEdit, followed by insertion, history, clipboard restoration and cancellation.
