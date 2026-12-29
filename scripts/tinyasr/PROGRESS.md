# TinyASR integration

The baseline at 5db606c6 has a conditional provider and a separate decoder test.
The app has no C module, selection route, installer or file deletion for TinyASR.
The existing test checks for text only. It downloads the full repository.

Xcode 27.2 stopped before compilation during package resolution (sandbox_apply).
The shell cannot resolve github.com. The GitHub connector supplied the pinned Rust
source and header. Cargo built the release archive offline with two jobs.
Swift linked the original arm64 decoder. The connector could not transfer the two
large language packs. No speech or app test has passed yet.
