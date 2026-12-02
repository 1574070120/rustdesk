---
name: add-ffi-function
description: Expose new Rust functionality to the Flutter UI (src/flutter_ffi.rs + Dart bridge + Web bridge) or to Android Kotlin over JNI, without running flutter_rust_bridge_codegen. Use when Dart code needs a new bind.xxx call or Kotlin needs a new native method.
---

# Adding an FFI function

## Flutter (all native platforms)

1. Add a `pub fn` in `src/flutter_ffi.rs`, next to related functions and named like them
   (`main_*` for global, `session_*` taking `session_id: SessionID` for per-session). Keep the
   body a thin call into the feature module. Return `SyncReturn<T>` only for cheap, non-blocking
   reads (pattern: `main_get_app_name_sync`).
2. Do **not** run `flutter_rust_bridge_codegen` (pinned version, CI regenerates;
   `.github/workflows/bridge.yml`). For local testing you may hand-edit the gitignored
   `flutter/lib/generated_bridge.dart`, `src/bridge_generated.rs`, `src/bridge_generated.io.rs`;
   those edits are not committed.
3. Add the Web counterpart by hand in `flutter/lib/web/bridge.dart` (committed). Rust does not run
   on Web; the method either calls the JS client via `js.context.callMethod(...)` (pattern:
   `mainGetAppNameSync` -> `getByName`), is a no-op, or throws `UnimplementedError` (pattern:
   `mainUriPrefixSync`). Dart name is the camelCase of the Rust name, with named params and
   `dynamic hint`.
4. Call it from Dart through `bind.xxx(...)`. Do not add `if (isWeb)` branches in shared Dart
   files; platform divergence belongs in the bridge.

## Android JNI

- Declare `external fun` in `ffi.FFI` (`flutter/android/app/src/main/kotlin/ffi.kt`) and export
  from Rust as `Java_ffi_FFI_<name>` (see the existing ones in `src/flutter_ffi.rs`). Never export
  `Java_com_carriez_flutter_1hbb_*`: custom clients rename that package and the app crashes.
- From Rust reach app classes only via objects Kotlin passed in (`call_method` on a `GlobalRef`),
  never `find_class("com/carriez/...")`; mark every Kotlin method Rust calls `@Keep`.

## Check

`tools/harness/verify.sh` warns when a new `pub fn` lands in `flutter_ffi.rs` without a
`bridge.dart` change and fails on `Java_com_carriez` exports or `find_class("com/carriez`.
