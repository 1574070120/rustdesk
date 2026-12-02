#!/usr/bin/env bash
# Claude Code SessionStart hook: tell the agent what this checkout can and cannot verify.
ROOT="${CLAUDE_PROJECT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"
cd "$ROOT" 2>/dev/null || exit 0

echo "RustDesk harness status:"
echo "- branch: $(git branch --show-current 2>/dev/null || echo '?'), $(git status --porcelain 2>/dev/null | wc -l | tr -d ' ') uncommitted path(s)"
if [ -f libs/hbb_common/Cargo.toml ]; then
  echo "- libs/hbb_common: checked out"
else
  echo "- libs/hbb_common: NOT checked out; Rust cannot build until 'git submodule update --init --recursive'"
fi
if command -v cargo >/dev/null 2>&1; then
  echo "- cargo: $(cargo --version 2>/dev/null)"
else
  echo "- cargo: not installed; Rust changes can only be checked statically here"
fi
if command -v flutter >/dev/null 2>&1; then
  echo "- flutter: $(flutter --version 2>/dev/null | head -1)"
else
  echo "- flutter: not installed"
fi
if [ ! -f flutter/lib/generated_bridge.dart ]; then
  echo "- flutter/lib/generated_bridge.dart: missing (CI generates it; never run flutter_rust_bridge_codegen), so Dart tests cannot run locally"
fi
echo "- verify a change with: tools/harness/verify.sh  (add --full for CI-like tests)"
exit 0
