#!/usr/bin/env bash
# gate-check.sh — advisory release-readiness report comparing a recorded full-suite run's
# commit SHA against the current HEAD.
#
# Usage:
#   gate-check.sh <path-to-last-full-run.json>
#
# Ledger file shape (JSON):
#   { "commit_sha": "...", "platform": "...", "timestamp": "...", "result": "...",
#     "flow_count": N, "blocked_flows": [...] }
#
# Prints exactly one of:
#   GREEN (verified <sha>, <timestamp>)
#   STALE (ledger is N commits behind HEAD)
#   MISSING (no full-suite run recorded)
#
# This script is advisory only and ALWAYS exits 0 in every case — it must never block a
# pipeline by itself. Callers that want a hard gate should parse the printed status string.

LEDGER_PATH="${1:-}"

if [ -z "$LEDGER_PATH" ]; then
  echo "MISSING (no full-suite run recorded)"
  echo "gate-check: usage: gate-check.sh <path-to-last-full-run.json>" >&2
  exit 0
fi

if [ ! -f "$LEDGER_PATH" ]; then
  echo "MISSING (no full-suite run recorded)"
  exit 0
fi

CURRENT_HEAD="$(git rev-parse HEAD 2>/dev/null)"
if [ -z "$CURRENT_HEAD" ]; then
  echo "MISSING (no full-suite run recorded)"
  echo "gate-check: could not resolve current HEAD — not a git repo?" >&2
  exit 0
fi

LEDGER_SHA="$(python3 - "$LEDGER_PATH" <<'PYEOF'
import json
import sys

path = sys.argv[1]
try:
    with open(path) as f:
        data = json.load(f)
    print(data.get("commit_sha", "") or "")
except Exception:
    print("")
PYEOF
)"

LEDGER_TIMESTAMP="$(python3 - "$LEDGER_PATH" <<'PYEOF'
import json
import sys

path = sys.argv[1]
try:
    with open(path) as f:
        data = json.load(f)
    print(data.get("timestamp", "") or "")
except Exception:
    print("")
PYEOF
)"

if [ -z "$LEDGER_SHA" ]; then
  echo "MISSING (no full-suite run recorded)"
  echo "gate-check: ledger file exists but has no readable commit_sha" >&2
  exit 0
fi

if [ "$LEDGER_SHA" = "$CURRENT_HEAD" ]; then
  echo "GREEN (verified $LEDGER_SHA, $LEDGER_TIMESTAMP)"
  exit 0
fi

COMMITS_BEHIND="$(git rev-list --count "${LEDGER_SHA}..${CURRENT_HEAD}" 2>/dev/null)"

if [ -z "$COMMITS_BEHIND" ]; then
  # Ledger sha isn't a known ancestor commit in this repo (unknown/rewritten history) —
  # still advisory-only, still exit 0.
  echo "STALE (ledger is unknown commits behind HEAD — $LEDGER_SHA not found in history)"
  exit 0
fi

echo "STALE (ledger is $COMMITS_BEHIND commits behind HEAD)"
exit 0
