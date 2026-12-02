---
name: prepare-pr
description: Prepare a RustDesk change for a pull request - minimization pass over the diff, regression-surface report, and a PR body that follows .github/pull_request_template.md (which the PR evidence check enforces). Use before committing a finished change or when asked to write/open a PR.
---

# Preparing a PR

1. **Minimize the diff** (AGENTS.md "Mandatory regression-surface check"). Run
   `git diff $(git merge-base HEAD origin/master)` and for every hunk in an existing file ask: is
   it strictly needed? Revert formatting, renames, drive-by fixes, comments that restate code, and
   refactors done only to share code with the new path. With the feature off, the old code must run.
2. **Verify**: follow the `verify-change` skill (`tools/harness/verify.sh`, `--full` if the tools
   exist). Tests: one to three that fail on master and pass with the fix; test diff at most twice the fix.
3. **Write the PR body** from `.github/pull_request_template.md`, keeping every heading and bold
   label (the `pr-evidence-check` workflow parses them). Fill in what you know:
   - Type, linked issue (`Fixes #...`) or the maintainer-approval discussion for features.
   - What and why: problem, root cause, the fix, briefly.
   - Regression surface: the existing files/paths `verify.sh` listed, why each is unavoidable,
     backward compatibility with older peers/servers, other platforms.
   - Known limits: corner cases deliberately left (AGENTS.md "Corner cases raised in review").
   Leave **End-to-end test on real devices**, **Screenshots / video** and **AI cross-review** for
   the human, marked clearly as TODO. Never invent test results, devices, or review output, and
   never tick a checklist box on the human's behalf.
4. Commit/push/open the PR only when the user asks. Branch off `master` first if on it.
