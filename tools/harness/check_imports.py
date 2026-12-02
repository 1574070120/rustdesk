#!/usr/bin/env python3
"""Flag new violations of AGENTS.md "Imports: one `use` per crate".

For each changed .rs file, counts plain (non-`pub`, non-`#[cfg]`-gated) `use`
statements per crate at each indentation level, and reports a crate only when the
working-tree file has more such statements than the base version. Pre-existing
duplicates are left alone, per "Do not refactor unrelated code".

Usage: check_imports.py [--base REF] FILE ...
"""
import argparse
import collections
import re
import subprocess
import sys

USE = re.compile(r"^(\s*)use\s+(::)?([A-Za-z_]\w*)\b")
# Each fn / mod / impl body is its own import scope.
ITEM = re.compile(r"^\s*(pub(\([^)]*\))?\s+)?((async|const|unsafe|extern\s+\"[^\"]*\")\s+)*(fn|mod|impl|trait)\b")


def duplicates(text):
    counts = collections.Counter()
    prev = ""
    scope = 0
    for line in text.splitlines():
        if ITEM.match(line):
            scope += 1
        m = USE.match(line)
        if m and not prev.lstrip().startswith("#["):
            indent = len(m.group(1))
            counts[(indent, scope if indent else 0, m.group(3))] += 1
        if line.strip():
            prev = line
    return counts


def base_text(base, path):
    r = subprocess.run(["git", "show", f"{base}:{path}"], capture_output=True, text=True)
    return r.stdout if r.returncode == 0 else ""


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--base", default="HEAD")
    ap.add_argument("files", nargs="*")
    args = ap.parse_args()

    problems = []
    for path in args.files:
        if not path.endswith(".rs"):
            continue
        try:
            with open(path, encoding="utf-8") as f:
                now = duplicates(f.read())
        except OSError:
            continue
        before = duplicates(base_text(args.base, path))
        # Scope numbers shift when items are inserted, so compare the number of extra
        # statements per crate rather than per scope.
        extra_now = collections.Counter()
        extra_before = collections.Counter()
        for (_, _, crate), n in now.items():
            extra_now[crate] += n - 1
        for (_, _, crate), n in before.items():
            extra_before[crate] += n - 1
        for crate in sorted(extra_now):
            if extra_now[crate] > extra_before[crate]:
                problems.append(
                    f"{path}: new separate `use {crate}::...` statement in a scope that already "
                    f"imports from {crate}; merge them into one braced block"
                )
    for p in problems:
        print(p)
    if problems:
        print(f"check_imports: {len(problems)} problem(s)", file=sys.stderr)
        return 1
    print(f"check_imports: OK ({len(args.files)} file(s))")
    return 0


if __name__ == "__main__":
    sys.exit(main())
