#!/usr/bin/env python3
"""Claude Code hook enforcing the AGENTS.md rules a single edit can break.

pre  (PreToolUse, Edit|MultiEdit|Write):
  * src/lang/it.rs     deny any new or changed non-empty translation;
  * src/lang/template.rs deny removing or changing an existing key;
  * libs/hbb_common/*  ask, since it is a submodule shared with the server.
post (PostToolUse, Edit|MultiEdit|Write):
  * src/lang/*.rs      run check_lang.py on the file and feed problems back.
"""
import json
import os
import re
import subprocess
import sys

ENTRY = re.compile(r'\(\s*"((?:[^"\\]|\\.)*)"\s*,\s*"((?:[^"\\]|\\.)*)"\s*\)')


def entries(text):
    return ENTRY.findall(text or "")


def edits(tool_input, path):
    """Yield (old_text, new_text) pairs describing the change."""
    if "content" in tool_input:
        try:
            with open(path, encoding="utf-8") as f:
                old = f.read()
        except OSError:
            old = ""
        yield old, tool_input.get("content", "")
    elif "edits" in tool_input:
        for e in tool_input.get("edits") or []:
            yield e.get("old_string", ""), e.get("new_string", "")
    else:
        yield tool_input.get("old_string", ""), tool_input.get("new_string", "")


def pre(data, rel, path):
    ti = data.get("tool_input") or {}
    if rel == "src/lang/it.rs":
        for old, new in edits(ti, path):
            before = dict(entries(old))
            for k, v in entries(new):
                if v and before.get(k) != v:
                    return "deny", (
                        f"src/lang/it.rs is maintained by its translator (AGENTS.md). "
                        f"Key {k!r} would get a non-empty value; append new keys as (\"key\", \"\") only."
                    )
    if rel == "src/lang/template.rs":
        for old, new in edits(ti, path):
            after = set(entries(new))
            for e in entries(old):
                if e not in after:
                    return "deny", (
                        f"src/lang/template.rs: existing entry {e[0]!r} would be removed or changed. "
                        f"Only append new keys (AGENTS.md: Localization)."
                    )
    if rel.startswith("libs/hbb_common/"):
        return "ask", (
            "libs/hbb_common is a submodule shared with rustdesk-server; changing it costs a round-trip. "
            "Client-only code belongs in libs/base (AGENTS.md)."
        )
    return None, None


def post(root, rel):
    if not (rel.startswith("src/lang/") and rel.endswith(".rs")):
        return None
    r = subprocess.run(
        [sys.executable, os.path.join(root, "tools", "harness", "check_lang.py"), rel],
        cwd=root, capture_output=True, text=True,
    )
    if r.returncode != 0:
        return (r.stdout + r.stderr).strip()
    return None


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else "pre"
    try:
        data = json.load(sys.stdin)
    except ValueError:
        return 0
    root = os.environ.get("CLAUDE_PROJECT_DIR") or data.get("cwd") or os.getcwd()
    path = (data.get("tool_input") or {}).get("file_path") or ""
    if not path:
        return 0
    path = os.path.abspath(os.path.join(root, path))
    rel = os.path.relpath(path, root).replace(os.sep, "/")
    if rel.startswith(".."):
        return 0

    if mode == "pre":
        decision, reason = pre(data, rel, path)
        if decision:
            print(json.dumps({"hookSpecificOutput": {
                "hookEventName": "PreToolUse",
                "permissionDecision": decision,
                "permissionDecisionReason": reason,
            }}))
    else:
        problems = post(root, rel)
        if problems:
            print(json.dumps({"decision": "block", "reason": f"check_lang found problems:\n{problems}"}))
    return 0


if __name__ == "__main__":
    sys.exit(main())
