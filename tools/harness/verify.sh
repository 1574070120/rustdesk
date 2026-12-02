#!/usr/bin/env bash
# Diff-aware local verification for RustDesk. Runs only the checks the changed
# files call for, and prints the regression surface AGENTS.md asks every change to report.
#
# Usage: tools/harness/verify.sh [--full] [--base REF] [--no-build]
#   --full      run tests the way CI does (cargo test per touched crate, flutter test)
#               instead of the quick default (cargo check, touched Dart tests only)
#   --base REF  diff base (default: merge-base with origin/master, else master)
#   --no-build  static checks only; skip cargo and flutter
# Exit status is non-zero if any check fails. Warnings never fail the run.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT" || exit 2
HARNESS="$ROOT/tools/harness"

FULL=0
BUILD=1
BASE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --full) FULL=1 ;;
    --no-build) BUILD=0 ;;
    --base) BASE="$2"; shift ;;
    -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done

if [ -z "$BASE" ]; then
  BASE="$(git merge-base HEAD origin/master 2>/dev/null || git merge-base HEAD master 2>/dev/null || echo HEAD)"
fi

FAIL=0
WARN=0
section() { printf '\n== %s\n' "$1"; }
fail() { echo "FAIL: $*"; FAIL=1; }
warn() { echo "WARN: $*"; WARN=$((WARN + 1)); }

CHANGED="$( { git diff --name-only "$BASE" --; git ls-files --others --exclude-standard; } | sort -u)"
if [ -z "$CHANGED" ]; then
  echo "No changes against $BASE."
  exit 0
fi
has() { echo "$CHANGED" | grep -Eq "$1"; }
pick() { echo "$CHANGED" | grep -E "$1" | while read -r f; do [ -f "$f" ] && echo "$f"; done; }

section "Regression surface (base $(git rev-parse --short "$BASE"))"
MODIFIED="$(git diff --name-only --diff-filter=MDR "$BASE" --)"
ADDED="$( { git diff --name-only --diff-filter=A "$BASE" --; git ls-files --others --exclude-standard; } | sort -u)"
echo "Existing files modified/removed (each must be strictly necessary):"
if [ -n "$MODIFIED" ]; then
  git diff --stat=120 "$BASE" -- $MODIFIED | sed 's/^/  /'
else
  echo "  (none)"
fi
echo "New files:"
echo "${ADDED:-  (none)}" | sed 's/^\([^ ]\)/  \1/'

is_test() { echo "$1" | grep -Eq '(^flutter/test/|/tests/|_test\.(rs|dart)$|\.test\.ts$)'; }
TEST_LINES=0
CODE_LINES=0
while read -r add _del path; do
  [ -z "$path" ] || [ "$add" = "-" ] && continue
  if is_test "$path"; then TEST_LINES=$((TEST_LINES + add)); else CODE_LINES=$((CODE_LINES + add)); fi
done < <(git diff --numstat "$BASE" --)
echo "Added lines: code $CODE_LINES, tests $TEST_LINES (tracked files only)"
if [ "$CODE_LINES" -gt 0 ] && [ "$TEST_LINES" -gt $((CODE_LINES * 2)) ]; then
  warn "test diff is more than twice the fix; cut it back to tests that pin the reported behavior"
fi

section "Project rules"
ADDED_RS="$(git diff -U0 "$BASE" -- '*.rs' | grep -E '^\+[^+]' || true)"
if echo "$ADDED_RS" | grep -Eq '\.(unwrap|expect)\('; then
  warn "added unwrap()/expect(); allowed only in tests or for lock poisoning:"
  echo "$ADDED_RS" | grep -E '\.(unwrap|expect)\(' | grep -Ev '\.lock\(\)\.unwrap\(\)' | head -10 | sed 's/^/    /'
fi
if echo "$ADDED_RS" | grep -Eq 'Runtime::new|\.block_on\(|std::thread::sleep'; then
  warn "added runtime creation / block_on / thread::sleep; check the Tokio rules in AGENTS.md:"
  echo "$ADDED_RS" | grep -E 'Runtime::new|\.block_on\(|std::thread::sleep' | head -10 | sed 's/^/    /'
fi
if echo "$ADDED_RS" | grep -q 'Java_com_carriez'; then
  fail "new JNI export named Java_com_carriez_*; export it as Java_ffi_FFI_* (AGENTS.md: Android JNI)"
fi
if echo "$ADDED_RS" | grep -q 'find_class("com/carriez'; then
  fail "Rust looks up an app class by name; reach it through an object Kotlin passed in"
fi
if has '^src/flutter_ffi\.rs$' && ! has '^flutter/lib/web/bridge\.dart$'; then
  if git diff -U0 "$BASE" -- src/flutter_ffi.rs | grep -Eq '^\+\s*pub fn '; then
    warn "new pub fn in src/flutter_ffi.rs but flutter/lib/web/bridge.dart is unchanged; add the Web counterpart by hand"
  fi
fi
if has '^libs/hbb_common$'; then
  OLD="$(git ls-tree "$BASE" libs/hbb_common | awk '{print $3}')"
  NEW="$(git -C libs/hbb_common rev-parse HEAD 2>/dev/null || echo '?')"
  warn "hbb_common submodule moved $OLD..$NEW; inspect that range for unrelated commits"
fi
if has '^libs/hbb_common/'; then
  warn "files inside the hbb_common submodule changed; client-only code belongs in libs/base"
fi
if has '^src/lang/it\.rs$' && git diff -U0 "$BASE" -- src/lang/it.rs | grep -E '^\+\s*\(' | grep -Ev ',\s*""\)' >/dev/null; then
  fail "src/lang/it.rs gained a non-empty translation; it.rs is maintained by its translator, add keys with \"\" only"
fi
if git diff -U0 "$BASE" -- src/lang/template.rs | grep -Eq '^-\s*\('; then
  fail "src/lang/template.rs lost or changed existing keys; only append new keys"
fi

section "Static checks"
if has '^src/lang/'; then
  python3 "$HARNESS/check_lang.py" || fail "check_lang"
fi
RS_FILES="$(pick '\.rs$')"
if [ -n "$RS_FILES" ]; then
  # shellcheck disable=SC2086
  python3 "$HARNESS/check_imports.py" --base "$BASE" $RS_FILES || fail "check_imports"
fi

crate_of() {
  case "$1" in
    libs/*/*)
      local dir
      dir="$(echo "$1" | cut -d/ -f1-2)"
      [ "$dir" = "libs/virtual_display" ] && echo "$1" | grep -q '^libs/virtual_display/dylib/' && dir="libs/virtual_display/dylib"
      [ -f "$dir/Cargo.toml" ] && grep -m1 '^name' "$dir/Cargo.toml" | sed -E 's/.*"(.*)".*/\1/'
      ;;
    src/*|build.rs|Cargo.toml|Cargo.lock) echo rustdesk ;;
  esac
}

if [ "$BUILD" = 1 ] && has '(\.rs$|Cargo\.(toml|lock)$|^libs/hbb_common$)'; then
  section "Rust"
  if ! command -v cargo >/dev/null 2>&1; then
    warn "cargo not found; Rust build/tests skipped (CI will run them)"
  elif [ ! -f libs/hbb_common/Cargo.toml ]; then
    fail "libs/hbb_common is not checked out; run: git submodule update --init --recursive"
  else
    CRATES="$(echo "$CHANGED" | while read -r f; do crate_of "$f"; done | sort -u | grep -v '^libxdo-sys$')"
    for c in $CRATES; do
      if [ "$FULL" = 1 ]; then
        if [ "$c" = rustdesk ]; then
          echo "+ cargo test --locked --lib"; cargo test --locked --lib || fail "cargo test rustdesk"
        else
          echo "+ cargo test --locked -p $c"; cargo test --locked -p "$c" || fail "cargo test -p $c"
        fi
      else
        echo "+ cargo check --locked -p $c --all-targets"; cargo check --locked -p "$c" --all-targets || fail "cargo check -p $c"
      fi
    done
  fi
fi

if [ "$BUILD" = 1 ] && has '^flutter/.*\.dart$'; then
  section "Flutter"
  if ! command -v flutter >/dev/null 2>&1; then
    warn "flutter not found; Dart tests skipped"
  elif [ ! -f flutter/lib/generated_bridge.dart ]; then
    warn "flutter/lib/generated_bridge.dart is missing (generated by CI codegen; do not run flutter_rust_bridge_codegen); Dart analyze/tests skipped"
  else
    DART_FILES="$(pick '^flutter/.*\.dart$' | sed 's|^flutter/||')"
    if [ -n "$DART_FILES" ]; then
      # shellcheck disable=SC2086
      (cd flutter && echo "+ flutter analyze <changed files>" && flutter analyze --no-fatal-infos $DART_FILES) || fail "flutter analyze"
    fi
    if [ "$FULL" = 1 ]; then
      (cd flutter && echo "+ flutter test" && flutter test) || fail "flutter test"
    else
      TESTS="$(echo "$DART_FILES" | grep '^test/.*_test\.dart$' || true)"
      if [ -n "$TESTS" ]; then
        # shellcheck disable=SC2086
        (cd flutter && echo "+ flutter test <changed tests>" && flutter test $TESTS) || fail "flutter test"
      fi
    fi
  fi
fi

section "Result"
if [ "$FAIL" = 1 ]; then
  echo "FAILED ($WARN warning(s))"
  exit 1
fi
echo "OK ($WARN warning(s))"
echo "Reminder: CI and these checks do not replace the end-to-end test on real devices the PR template requires."
