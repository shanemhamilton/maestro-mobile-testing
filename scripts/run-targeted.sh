#!/usr/bin/env bash
# run-targeted.sh — resolve and print the Maestro test command for a targeted or full run.
#
# Dependency note: this script shells out to `python3` (standard library only, no PyYAML) to
# parse `.maestro/project.yaml` and `.maestro/coverage-map.yaml`. The parser below is a minimal,
# indentation-based reader sufficient for the fixed schema in reference/config-schema.md — it is
# NOT a general YAML parser. If the project.yaml/coverage-map.yaml grow beyond that schema,
# switch to `python3 -c "import yaml"` (PyYAML) instead.
#
# Usage:
#   run-targeted.sh [--full] [--platform ios|android] [--base-ref <ref>] [--udid <udid>] <maestro-flows-dir>
#
# Behavior:
#   - Reads .maestro/project.yaml (relative to the flows dir's repo, or cwd) for `platforms:`
#     and `coverage_map:`.
#   - No --platform => resolves to every platform in project.yaml's platforms: list (default-to-all).
#   - --platform ios|android => narrows to just that one platform.
#   - Default (targeted) mode: diffs changed files (against --base-ref, or working tree if none
#     given), resolves each to tags via the coverage map, unions tags, and PRINTS the
#     `maestro test --include-tags=<tags> <flow-file> <flow-file> ...` command it would run (does
#     not invoke maestro itself — this script only constructs the command line, so it stays
#     testable without a real device). The flows dir is always expanded to its concrete flow
#     files (excluding project.yaml/coverage-map.yaml), never passed to `maestro test` as a bare
#     directory — see the "Resolve concrete flow files" section below and reference/gotchas.md #9
#     for why passing the directory crashes Maestro's own config auto-discovery.
#   - Fail-safe: if any changed file matches no coverage-map glob, prints which file(s) forced a
#     full-suite fallback and behaves as if --full were passed.
#   - --full: skips the diff/tag-resolution step and prints the full-suite command directly.
#   - --udid <udid>: optional. When given, this script acquires the UDID lock (see
#     udid-lock.sh / reference/gotchas.md #6) before printing the final command and releases it
#     on exit (trap-based, including on error). Without --udid, no lock is taken and no device
#     is assumed — the script is a pure command-line constructor, safe to run with no device
#     attached at all.
#
# Exit codes: 0 on successful command construction, non-zero on config errors (e.g. missing
# project.yaml) or on a failed lock acquisition (another session holds the device).

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./udid-lock.sh
source "$SCRIPT_DIR/udid-lock.sh"

usage() {
  echo "Usage: run-targeted.sh [--full] [--platform ios|android] [--base-ref <ref>] [--udid <udid>] <maestro-flows-dir>" >&2
}

FULL_MODE=0
PLATFORM_ARG=""
BASE_REF=""
UDID_ARG=""
FLOWS_DIR=""

while [ $# -gt 0 ]; do
  case "$1" in
    --full)
      FULL_MODE=1
      shift
      ;;
    --platform)
      PLATFORM_ARG="${2:-}"
      if [ -z "$PLATFORM_ARG" ]; then
        echo "run-targeted: --platform requires a value (ios|android)" >&2
        exit 2
      fi
      shift 2
      ;;
    --base-ref)
      BASE_REF="${2:-}"
      if [ -z "$BASE_REF" ]; then
        echo "run-targeted: --base-ref requires a value" >&2
        exit 2
      fi
      shift 2
      ;;
    --udid)
      UDID_ARG="${2:-}"
      if [ -z "$UDID_ARG" ]; then
        echo "run-targeted: --udid requires a value" >&2
        exit 2
      fi
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      if [ -z "$FLOWS_DIR" ]; then
        FLOWS_DIR="$1"
        shift
      else
        echo "run-targeted: unexpected extra argument: $1" >&2
        usage
        exit 2
      fi
      ;;
  esac
done

if [ -z "$FLOWS_DIR" ]; then
  echo "run-targeted: missing required <maestro-flows-dir>" >&2
  usage
  exit 2
fi

if [ -n "$PLATFORM_ARG" ] && [ "$PLATFORM_ARG" != "ios" ] && [ "$PLATFORM_ARG" != "android" ]; then
  echo "run-targeted: --platform must be 'ios' or 'android', got '$PLATFORM_ARG'" >&2
  exit 2
fi

PROJECT_YAML=".maestro/project.yaml"
if [ ! -f "$PROJECT_YAML" ]; then
  echo "run-targeted: config error — $PROJECT_YAML not found (run from the target repo root, or bootstrap it first)" >&2
  exit 1
fi

# --- Resolve concrete flow files (never pass the bare flows dir to `maestro test`) -------------
# Maestro's own directory-mode workspace scan auto-adopts the sole non-flow-shaped YAML file it
# finds in that directory as its `MaestroConfig` — regardless of filename, and even when --config
# is passed explicitly. Our project.yaml/coverage-map.yaml convention files sit in this same
# directory and don't match Maestro's config schema, so `maestro test <flows-dir>` crashes with
# "Config Field Required" before running anything. See reference/gotchas.md #9. Passing the
# expanded flow-file list instead sidesteps the auto-discovery entirely and is behaviorally
# identical for flow selection and --include-tags filtering.
FLOW_FILES=()
while IFS= read -r -d '' f; do
  FLOW_FILES+=("$f")
done < <(find "$FLOWS_DIR" -type f \( -name '*.yaml' -o -name '*.yml' \) \
  ! -name 'project.yaml' ! -name 'coverage-map.yaml' -print0 | sort -z)

if [ "${#FLOW_FILES[@]}" -eq 0 ]; then
  echo "run-targeted: config error — no flow files found under $FLOWS_DIR (excluding project.yaml/coverage-map.yaml)" >&2
  exit 1
fi

FLOW_FILES_STR="$(printf '%q ' "${FLOW_FILES[@]}")"
FLOW_FILES_STR="${FLOW_FILES_STR% }"

# --- Minimal project.yaml reader (python3, stdlib only) -------------------------------------
# Extracts `platforms:` (a flow-style or block-style list) and `coverage_map:` (a scalar path).
PLATFORMS_CSV="$(python3 - "$PROJECT_YAML" <<'PYEOF'
import re, sys

path = sys.argv[1]
with open(path) as f:
    text = f.read()

platforms = []
m = re.search(r'^platforms:\s*\[([^\]]*)\]', text, re.MULTILINE)
if m:
    platforms = [p.strip() for p in m.group(1).split(',') if p.strip()]
else:
    m = re.search(r'^platforms:\s*\n((?:\s*-\s*\S+\s*\n?)+)', text, re.MULTILINE)
    if m:
        platforms = re.findall(r'-\s*(\S+)', m.group(1))

print(','.join(platforms))
PYEOF
)"

if [ -z "$PLATFORMS_CSV" ]; then
  echo "run-targeted: config error — could not resolve 'platforms:' from $PROJECT_YAML" >&2
  exit 1
fi

COVERAGE_MAP_PATH="$(python3 - "$PROJECT_YAML" <<'PYEOF'
import re, sys

path = sys.argv[1]
with open(path) as f:
    text = f.read()

m = re.search(r'^coverage_map:\s*(\S+)', text, re.MULTILINE)
print(m.group(1) if m else '')
PYEOF
)"

if [ -z "$COVERAGE_MAP_PATH" ]; then
  echo "run-targeted: config error — could not resolve 'coverage_map:' from $PROJECT_YAML" >&2
  exit 1
fi

# --- Resolve platform set ---------------------------------------------------------------------
if [ -n "$PLATFORM_ARG" ]; then
  RESOLVED_PLATFORMS="$PLATFORM_ARG"
else
  RESOLVED_PLATFORMS="$PLATFORMS_CSV"
fi

echo "run-targeted: resolved platform(s): $RESOLVED_PLATFORMS"

# --- Device-bound lock (only when a UDID is actually given) ------------------------------------
# No --udid => pure command-line construction, no device assumed, no lock taken (keeps this
# script testable without a real simulator/emulator attached). --udid => acquire the lock before
# printing the command that would be dispatched to that device; maestro_lock_acquire installs an
# EXIT/INT/TERM trap that releases it automatically, including on error.
if [ -n "$UDID_ARG" ]; then
  if ! maestro_lock_acquire "$UDID_ARG"; then
    exit 1
  fi
  echo "run-targeted: acquired device lock for UDID $UDID_ARG"
fi

# --- Full mode: skip diff/tag resolution entirely ----------------------------------------------
if [ "$FULL_MODE" -eq 1 ]; then
  echo "run-targeted: --full requested, skipping diff/tag resolution"
  echo "maestro test $FLOW_FILES_STR"
  exit 0
fi

if [ ! -f "$COVERAGE_MAP_PATH" ]; then
  echo "run-targeted: config error — coverage map $COVERAGE_MAP_PATH not found" >&2
  exit 1
fi

# --- Determine changed files -------------------------------------------------------------------
if [ -n "$BASE_REF" ]; then
  CHANGED_FILES="$(git diff --name-only "${BASE_REF}...HEAD" 2>/dev/null)"
else
  CHANGED_FILES="$(git diff --name-only 2>/dev/null)"
fi

if [ -z "$CHANGED_FILES" ]; then
  echo "run-targeted: no changed files detected — nothing to target; falling back to full suite as a safe default"
  echo "maestro test $FLOW_FILES_STR"
  exit 0
fi

# --- Resolve changed files to tags via the coverage map (python3, fnmatch-based glob) ----------
RESOLUTION="$(python3 - "$COVERAGE_MAP_PATH" <<'PYEOF' "$CHANGED_FILES"
import re
import sys
import fnmatch

coverage_map_path = sys.argv[1]
changed_files_blob = sys.argv[2]
changed_files = [f for f in changed_files_blob.splitlines() if f.strip()]

with open(coverage_map_path) as f:
    text = f.read()

# Parse top-level "glob: [tag, tag]" entries. Strip full-line comments; keep it simple and
# aligned to the fixed schema in reference/config-schema.md.
entries = []
for line in text.splitlines():
    stripped = line.strip()
    if not stripped or stripped.startswith('#'):
        continue
    m = re.match(r'^([^:#]+):\s*\[([^\]]*)\]', stripped)
    if not m:
        continue
    glob = m.group(1).strip()
    tags = [t.strip() for t in m.group(2).split(',') if t.strip()]
    entries.append((glob, tags))

matched_tags = set()
uncovered_files = []

for cf in changed_files:
    file_matched = False
    for glob, tags in entries:
        if fnmatch.fnmatch(cf, glob):
            matched_tags.update(tags)
            file_matched = True
    if not file_matched:
        uncovered_files.append(cf)

print("TAGS:" + ",".join(sorted(matched_tags)))
print("UNCOVERED_BEGIN")
for f in uncovered_files:
    print(f)
print("UNCOVERED_END")
PYEOF
)"

RESOLVED_TAGS="$(echo "$RESOLUTION" | grep '^TAGS:' | cut -d: -f2-)"
# Newline-delimited (not comma-joined) so file paths that legally contain a comma survive intact.
UNCOVERED_FILES="$(echo "$RESOLUTION" | sed -n '/^UNCOVERED_BEGIN$/,/^UNCOVERED_END$/p' | sed '1d;$d')"

if [ -n "$UNCOVERED_FILES" ]; then
  echo "run-targeted: FAIL-SAFE — the following changed file(s) matched no coverage-map glob, forcing a full-suite run instead of a partial/empty one:"
  echo "$UNCOVERED_FILES" | sed 's/^/  - /'
  echo "maestro test $FLOW_FILES_STR"
  exit 0
fi

if [ -z "$RESOLVED_TAGS" ]; then
  echo "run-targeted: changed files matched coverage-map globs but resolved to zero tags — falling back to full suite as a safe default"
  echo "maestro test $FLOW_FILES_STR"
  exit 0
fi

# route-audit is a sentinel, not a real Maestro tag any flow is expected to carry (see
# reference/config-schema.md). A coverage-map entry mapping to it (e.g. a router file) means
# "re-run everything," not "run only flows tagged route-audit" — which would otherwise silently
# select zero flows and defeat the whole fail-safe design.
case ",$RESOLVED_TAGS," in
  *,route-audit,*)
    echo "run-targeted: route-audit sentinel resolved — forcing full-suite run instead of a tag filter"
    echo "maestro test $FLOW_FILES_STR"
    exit 0
    ;;
esac

echo "run-targeted: resolved tags: $RESOLVED_TAGS"
echo "maestro test --include-tags=$RESOLVED_TAGS $FLOW_FILES_STR"
exit 0
