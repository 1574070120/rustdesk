---
name: i18n-keys
description: Add new UI text keys to RustDesk's src/lang/*.rs or fill missing translations, following the template.rs / en.rs / it.rs rules. Use whenever a change introduces a translate("...") string, or when asked to translate or fill empty language entries.
---

# Localization keys

Rules live in AGENTS.md "Localization"; this is the procedure.

## Adding a key (feature work)

1. Pick the key. Plain English text in sentence case (`Use ID whitelisting`) is its own display
   text and needs no `en.rs` entry. A `*_tip` / id-like key (`foo-tip`, `foo_tip`) needs an `en.rs`
   entry with the English text.
2. Append `("key", ""),` as the last entry of `src/lang/template.rs`. Never edit existing lines.
3. Append the key at the end of every other `src/lang/*.rs` file:
   - `it.rs`: always `("key", ""),` (its translator fills it).
   - `en.rs`: only if the display text differs from the key.
   - others: a translation if confident, else `""`.
   A script is fine for the mechanical append; keep each file's existing indentation.
4. Run `python3 tools/harness/check_lang.py` - it must report OK.

## Filling empty translations

- Source text: `en.rs` value if present and non-empty, else the key itself.
- Fill only `""` values; never change keys or existing non-empty values; never touch `it.rs`.
- Keep `{}` placeholders and escapes (`\n`, `\"`) exactly; do not translate RustDesk, TLS, UAC,
  Wayland, X11, TCP, UDP, 2FA, RDP, D3D, Socks5 etc.; copy `doc_*` URL values verbatim from `en.rs`.
- Run `python3 tools/harness/check_lang.py <file>` after each file (placeholder counts are checked).

The Claude Code hooks in `.claude/settings.json` block non-empty edits to `it.rs` and changes to
existing `template.rs` entries, and re-run `check_lang.py` after every lang-file edit.
