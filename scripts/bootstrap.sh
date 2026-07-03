#!/usr/bin/env bash
# bootstrap.sh — scaffold .maestro/project.yaml + .maestro/coverage-map.yaml into a target app.
#
# Usage:
#   bootstrap.sh <target-app-dir> [--scope <subpath-within-target-app-dir>] [--force]
#
# Whole-project mode (default, no --scope):
#   If <target-app-dir>/lib/features/ exists (Flutter convention), generates one
#   coverage-map.yaml entry per subdirectory found there, each mapped to a feature:<dirname>
#   tag guess. Otherwise writes a single TODO placeholder entry rather than guessing paths.
#
# Scoped mode (--scope <subpath>):
#   Generates coverage-map.yaml entries covering ONLY files under <subpath> (relative to
#   <target-app-dir>) — for a large project where a team wants Maestro scaffolding for just
#   their own module. If <subpath> itself contains a features/ dir, applies the same
#   per-subdirectory tag-guessing logic scoped to that path; otherwise writes one entry for
#   <subpath>/**.
#
# Does NOT write flow .yaml files, a README, or a credentials doc — those are separate concerns
# (see the "author" verb and reference/config-schema.md's test_credentials_doc field).
#
# Exit 0 on success. Non-zero if <target-app-dir> doesn't exist, if --scope's subpath doesn't
# exist under it, or if project.yaml/coverage-map.yaml already exist and --force wasn't given.

set -u

usage() {
  echo "Usage: bootstrap.sh <target-app-dir> [--scope <subpath-within-target-app-dir>] [--force]" >&2
}

TARGET_APP_DIR=""
SCOPE=""
FORCE=0

while [ $# -gt 0 ]; do
  case "$1" in
    --scope)
      SCOPE="${2:-}"
      if [ -z "$SCOPE" ]; then
        echo "bootstrap: --scope requires a value" >&2
        exit 1
      fi
      shift 2
      ;;
    --force)
      FORCE=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      if [ -n "$TARGET_APP_DIR" ]; then
        echo "bootstrap: unexpected extra argument: $1" >&2
        usage
        exit 1
      fi
      TARGET_APP_DIR="$1"
      shift
      ;;
  esac
done

if [ -z "$TARGET_APP_DIR" ]; then
  usage
  exit 1
fi

if [ ! -d "$TARGET_APP_DIR" ]; then
  echo "bootstrap: target app directory does not exist: $TARGET_APP_DIR" >&2
  exit 1
fi

if [ -n "$SCOPE" ] && [ ! -d "$TARGET_APP_DIR/$SCOPE" ]; then
  echo "bootstrap: --scope path does not exist: $TARGET_APP_DIR/$SCOPE" >&2
  exit 1
fi

MAESTRO_DIR="$TARGET_APP_DIR/.maestro"
PROJECT_YAML="$MAESTRO_DIR/project.yaml"
COVERAGE_MAP_YAML="$MAESTRO_DIR/coverage-map.yaml"

if [ "$FORCE" -eq 0 ] && { [ -f "$PROJECT_YAML" ] || [ -f "$COVERAGE_MAP_YAML" ]; }; then
  echo "bootstrap: $MAESTRO_DIR already has Maestro config — use --force to overwrite:" >&2
  [ -f "$PROJECT_YAML" ] && echo "  exists: $PROJECT_YAML" >&2
  [ -f "$COVERAGE_MAP_YAML" ] && echo "  exists: $COVERAGE_MAP_YAML" >&2
  exit 1
fi

mkdir -p "$MAESTRO_DIR"

# --- project.yaml: fixed skeleton, TODO placeholders for anything app-specific -----------------
# Field names/order match reference/config-schema.md exactly — do not rename or restructure.
cat > "$PROJECT_YAML" <<'EOF'
# .maestro/project.yaml — see the maestro-mobile-testing skill's reference/config-schema.md
# for the full field contract. Fill in every TODO below before running scripts/run-targeted.sh.
app_id: TODO-com.example.app             # TODO: real platform application id
framework: TODO-flutter                  # TODO: flutter | native-ios | native-android | react-native
platforms: [TODO-ios, TODO-android]      # TODO: subset of [ios, android] this app actually targets
state_seeding: TODO-none                 # TODO: build-time-flag | deep-link | debug-menu | none
build:
  ios: "TODO: shell command to build a debug/test binary for iOS simulator"
  android: "TODO: shell command to build a debug/test binary for Android"
install:
  ios: "TODO: shell command to install the built binary onto a simulator, may reference {udid}"
  android: "TODO: shell command to install the built binary onto an emulator/device, may reference {serial}"
test_credentials_doc: TODO-docs/testing/maestro-seeded-users.md  # TODO: never inline secrets/PII here
coverage_map: .maestro/coverage-map.yaml
EOF

# --- coverage-map.yaml: whole-project vs scoped, with Flutter lib/features/ auto-detection -----
write_placeholder_entry() {
  local scope_note="$1"
  cat >> "$COVERAGE_MAP_YAML" <<EOF
# TODO: no lib/features/ directory found${scope_note} — this skill's coverage-map convention
# assumes source is organized under lib/features/<name>/, each mapped to a feature:<name> tag.
# Add one glob-to-tags entry per module/feature you want targeted-run coverage for, e.g.:
# lib/some_module/**: [feature:some_module]
TODO-glob-pattern/**: [TODO-feature:name]
EOF
}

{
  echo "# .maestro/coverage-map.yaml — maps source globs to Maestro tags."
  echo "# See the maestro-mobile-testing skill's reference/config-schema.md for the full contract."
} > "$COVERAGE_MAP_YAML"

if [ -n "$SCOPE" ]; then
  # A scope may point AT a features/ dir directly (e.g. --scope lib/features or
  # --scope some/module/features), or CONTAIN one at the usual lib/features/ convention
  # (e.g. --scope some/module). Try both before falling back to a single placeholder entry.
  if [ "$(basename "$SCOPE")" = "features" ] && [ -d "$TARGET_APP_DIR/$SCOPE" ]; then
    FEATURES_DIR="$TARGET_APP_DIR/$SCOPE"
    FEATURES_REL="$SCOPE"
  elif [ -d "$TARGET_APP_DIR/$SCOPE/lib/features" ]; then
    FEATURES_DIR="$TARGET_APP_DIR/$SCOPE/lib/features"
    FEATURES_REL="$SCOPE/lib/features"
  else
    FEATURES_DIR=""
    FEATURES_REL=""
  fi

  if [ -n "$FEATURES_DIR" ]; then
    echo "# Scoped to: $SCOPE (per-feature entries under $FEATURES_REL/)" >> "$COVERAGE_MAP_YAML"
    FOUND_ANY=0
    for feature_dir in "$FEATURES_DIR"/*/; do
      [ -d "$feature_dir" ] || continue
      feature_name="$(basename "$feature_dir")"
      echo "$FEATURES_REL/${feature_name}/**: [feature:${feature_name}]" >> "$COVERAGE_MAP_YAML"
      FOUND_ANY=1
    done
    if [ "$FOUND_ANY" -eq 0 ]; then
      echo "# TODO: $FEATURES_DIR exists but has no subdirectories yet." >> "$COVERAGE_MAP_YAML"
      echo "$SCOPE/**: [TODO-feature:name]" >> "$COVERAGE_MAP_YAML"
    fi
  else
    echo "# Scoped to: $SCOPE (no lib/features/ found under this scope)" >> "$COVERAGE_MAP_YAML"
    echo "# TODO: replace with real feature globs once this module adopts a lib/features/ layout." >> "$COVERAGE_MAP_YAML"
    echo "$SCOPE/**: [TODO-feature:name]" >> "$COVERAGE_MAP_YAML"
  fi
else
  FEATURES_DIR="$TARGET_APP_DIR/lib/features"
  if [ -d "$FEATURES_DIR" ]; then
    FOUND_ANY=0
    for feature_dir in "$FEATURES_DIR"/*/; do
      [ -d "$feature_dir" ] || continue
      feature_name="$(basename "$feature_dir")"
      echo "lib/features/${feature_name}/**: [feature:${feature_name}]" >> "$COVERAGE_MAP_YAML"
      FOUND_ANY=1
    done
    if [ "$FOUND_ANY" -eq 0 ]; then
      echo "# TODO: lib/features/ exists but has no subdirectories yet." >> "$COVERAGE_MAP_YAML"
      echo "lib/**: [TODO-feature:name]" >> "$COVERAGE_MAP_YAML"
    fi
  else
    write_placeholder_entry ""
  fi
fi

echo "bootstrap: wrote $PROJECT_YAML"
echo "bootstrap: wrote $COVERAGE_MAP_YAML"
echo "bootstrap: now fill in every TODO in project.yaml (app_id, framework, platforms, build/install commands),"
echo "           review coverage-map.yaml's generated entries, then see reference/authoring-checklist.md"
echo "           before writing your first flow with scripts/author-scaffold.sh."
exit 0
