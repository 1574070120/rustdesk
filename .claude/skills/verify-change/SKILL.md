---
name: verify-change
description: Verify a RustDesk change before calling it done - runs the diff-aware harness (lang/import rules, cargo check/test for touched crates, flutter analyze/test), reports the regression surface, and says what CI covers that this machine cannot. Use after editing code, before committing, or when asked "does this pass / is this ready".
---

# Verify a change

1. Run the harness from the repo root:

   ```bash
   tools/harness/verify.sh
   ```

   It diffs against the merge-base with `origin/master` (override with `--base REF`) and only runs
   what the changed files need. Add `--full` for CI-like tests (`cargo test` per touched crate,
   whole `flutter test`), `--no-build` for static checks only.

2. Fix every `FAIL`. Read every `WARN` and either fix it or be ready to justify it in the PR
   (an `unwrap()` on lock poisoning is fine; one on a parsed peer message is not).

3. If a tool was missing, say so explicitly. Common gaps on a dev machine:
   - `libs/hbb_common` not checked out -> `git submodule update --init --recursive`.
   - `cargo` missing -> Rust is only checked statically; CI (`.github/workflows/ci.yml`) builds
     `x86_64-unknown-linux-gnu` and runs `cargo test --workspace`, plus `--features drm,drm-wake`,
     `-p scrap --features drm`, `-p clipboard --features unix-file-copy-paste`.
   - `flutter/lib/generated_bridge.dart` missing -> Dart tests cannot run locally. Never run
     `flutter_rust_bridge_codegen`; CI generates the bridge (`.github/workflows/bridge.yml`).

4. Feature-gated code: a test behind a feature no CI job enables needs its own `cargo test` line in
   `.github/workflows/ci.yml` (AGENTS.md "Tests"). Platform-gated code (Windows/macOS/Android) cannot
   be compiled here; say which platforms were not built.

5. Report the regression surface the script printed: each modified existing file, which runtime
   path changed and why it is unavoidable. Revert anything that is cleanup, renaming or formatting.

Passing this is necessary, not sufficient: the PR template requires an end-to-end test on real
devices, which only the human can do. Never claim a fix works based on these checks alone.
