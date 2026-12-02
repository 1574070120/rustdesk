#!/usr/bin/env python3
"""Check src/lang/*.rs against the rules in AGENTS.md "Localization".

Errors (exit 1):
  * a key appears twice in one file;
  * a language file's key set differs from template.rs (en.rs may hold a subset);
  * a non-empty translation has a different number of `{}` placeholders than its
    English source (en.rs value if non-empty, else the key itself).

Usage: check_lang.py [--lang-dir DIR] [FILE ...]
With FILE arguments only those files are reported; template.rs is always the reference.
"""
import argparse
import os
import re
import sys

ENTRY = re.compile(r'\(\s*"((?:[^"\\]|\\.)*)"\s*,\s*"((?:[^"\\]|\\.)*)"\s*\)')
SKIP = {"template.rs", "en.rs"}


def parse(path):
    with open(path, encoding="utf-8") as f:
        text = f.read()
    start = text.find("[")
    entries = ENTRY.findall(text, start if start >= 0 else 0)
    return entries


def main():
    root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    ap = argparse.ArgumentParser()
    ap.add_argument("--lang-dir", default=os.path.join(root, "src", "lang"))
    ap.add_argument("files", nargs="*")
    args = ap.parse_args()

    lang_dir = args.lang_dir
    template = parse(os.path.join(lang_dir, "template.rs"))
    template_keys = [k for k, _ in template]
    template_set = set(template_keys)
    en = dict(parse(os.path.join(lang_dir, "en.rs")))

    if args.files:
        names = sorted({os.path.basename(f) for f in args.files if f.endswith(".rs")})
    else:
        names = sorted(n for n in os.listdir(lang_dir) if n.endswith(".rs"))

    errors = []
    for name in names:
        path = os.path.join(lang_dir, name)
        if not os.path.isfile(path):
            continue
        entries = parse(path)
        seen = set()
        for k, _ in entries:
            if k in seen:
                errors.append(f"{name}: duplicate key {k!r}")
            seen.add(k)
        # en.rs may carry extra keys read only from Rust (e.g. doc_* URLs).
        if name in SKIP:
            continue
        for k in [k for k in template_keys if k not in seen]:
            errors.append(f"{name}: missing key {k!r} (append it with \"\")")
        for k in sorted(seen - template_set):
            errors.append(f"{name}: key {k!r} is not in template.rs")
        for k, v in entries:
            if not v or k not in template_set:
                continue
            source = en.get(k) or k
            if source.count("{}") != v.count("{}"):
                errors.append(
                    f"{name}: {k!r} has {v.count('{}')} '{{}}' placeholder(s), source has {source.count('{}')}"
                )

    for e in errors:
        print(e)
    if errors:
        print(f"check_lang: {len(errors)} problem(s)", file=sys.stderr)
        return 1
    print(f"check_lang: OK ({len(names)} file(s), {len(template_keys)} template keys)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
