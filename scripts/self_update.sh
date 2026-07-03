#!/usr/bin/env bash
# self_update.sh — fast-forward-only update of this skill from its own git repo, then
# re-run scripts/install_skill.py so every agent's copy on this machine picks it up too.
#
# Usage:
#   self_update.sh    (no args; run from the skill's own git checkout — the dir containing .git)
#
# Behavior:
#   - Requires .git to exist DIRECTLY in this skill's own directory — not merely somewhere up
#     the tree via normal git discovery (this skill can be nested inside another repo, e.g.
#     ~/.claude itself, so ancestor-based detection would wrongly treat that outer repo as this
#     skill's own source). If missing, prints a clear message and exits non-zero rather than
#     erroring confusingly or acting on the wrong repo.
#   - If .git exists: `git fetch origin` then a fast-forward-only pull (never force, never
#     rebase, never merge-commit). If the fast-forward isn't possible (local changes, diverged
#     history), prints a clear message and exits non-zero rather than doing anything destructive.
#   - After a successful pull (or if already up to date — also success), re-runs
#     scripts/install_skill.py with no arguments so Codex/Gemini plain-file-copy installs pick up
#     the update too (those are copies, not git checkouts; install_skill.py excludes .git).
#
# Exit 0 only if fetch+pull+reinstall all succeed, or if there was nothing new to pull.
# Exit non-zero on any real failure, with a clear message.

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

# Require .git to live DIRECTLY in the skill dir — not merely "somewhere up the tree", which
# git rev-parse --is-inside-work-tree would also report true for (e.g. ~/.claude itself being a
# git repo would otherwise make every skill under it look version-controlled).
if [ ! -e "$SKILL_DIR/.git" ]; then
  echo "self_update: not a git repo yet, nothing to update from ($SKILL_DIR has no .git) — skipping" >&2
  exit 1
fi

if ! git -C "$SKILL_DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "self_update: not a git repo yet, nothing to update from ($SKILL_DIR has no .git) — skipping" >&2
  exit 1
fi

echo "self_update: fetching origin in $SKILL_DIR ..."
if ! git -C "$SKILL_DIR" fetch origin 2>&1; then
  echo "self_update: 'git fetch origin' failed — check network/remote config" >&2
  exit 1
fi

BEFORE_SHA="$(git -C "$SKILL_DIR" rev-parse HEAD 2>/dev/null || echo "")"

if ! git -C "$SKILL_DIR" pull --ff-only origin 2>&1; then
  echo "self_update: fast-forward pull failed — local changes or diverged history." >&2
  echo "             Resolve manually (stash/rebase/reset) before retrying; self_update never" >&2
  echo "             forces, rebases, or creates a merge commit." >&2
  exit 1
fi

AFTER_SHA="$(git -C "$SKILL_DIR" rev-parse HEAD 2>/dev/null || echo "")"

if [ "$BEFORE_SHA" = "$AFTER_SHA" ]; then
  echo "self_update: already up to date (HEAD=$AFTER_SHA) — nothing new to install"
else
  echo "self_update: fast-forwarded $BEFORE_SHA -> $AFTER_SHA"
fi

echo "self_update: re-running install_skill.py to sync all agent copies ..."
if ! python3 "$SCRIPT_DIR/install_skill.py"; then
  echo "self_update: install_skill.py reported an error — update pulled but reinstall failed" >&2
  exit 1
fi

echo "self_update: done"
exit 0
