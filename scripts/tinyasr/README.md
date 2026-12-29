# TinyASR development check

This first milestone isolates the native decoder. It does not register a model in FluidVoice or change the default engine. The Swift provider is gated on the CTinyASR module. The standalone check builds the decoder only, without app types.

On Apple Silicon with Xcode 26 or newer selected, Rust 1.85+ and ffmpeg installed, run from the repository root with a short spoken recording.

```sh
bash scripts/tinyasr/smoke.sh en /path/to/english.m4a
bash scripts/tinyasr/smoke.sh hi /path/to/hindi.m4a
```

The first run fetches pinned TinyASR source and models into ~/Library/Caches/FluidVoice-TinyASR. The checkout includes other language packs. Audio stays local. The test holds the clip in memory, checks silence, then prints the transcript. Compare the output against what you said. A nonempty result alone does not establish accuracy.

Next, link the C module to the app, register both model choices and their install state, and test final dictation with cleanup off and on. Check cancellation and model switching before enabling live previews.
