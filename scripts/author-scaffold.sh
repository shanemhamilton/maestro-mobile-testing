#!/usr/bin/env bash
# author-scaffold.sh — generate a syntactically valid Maestro flow skeleton to start authoring from.
#
# Usage:
#   author-scaffold.sh <target-maestro-dir> <new-flow-name> <app-id>
#
# Writes <target-maestro-dir>/<new-flow-name>.yaml. Exit 0 on success; non-zero if the target
# dir doesn't exist or the flow name is empty.

set -u

TARGET_DIR="${1:-}"
FLOW_NAME="${2:-}"
APP_ID="${3:-}"

if [ -z "$TARGET_DIR" ] || [ -z "$FLOW_NAME" ] || [ -z "$APP_ID" ]; then
  echo "Usage: author-scaffold.sh <target-maestro-dir> <new-flow-name> <app-id>" >&2
  exit 1
fi

if [ ! -d "$TARGET_DIR" ]; then
  echo "author-scaffold: target directory does not exist: $TARGET_DIR" >&2
  exit 1
fi

if [ -z "${FLOW_NAME// /}" ]; then
  echo "author-scaffold: flow name must not be empty/blank" >&2
  exit 1
fi

case "$FLOW_NAME" in
  */* | *..*)
    echo "author-scaffold: flow name must not contain '/' or '..' — got: $FLOW_NAME" >&2
    exit 1
    ;;
esac

OUT_FILE="$TARGET_DIR/${FLOW_NAME}.yaml"

cat > "$OUT_FILE" <<EOF
appId: ${APP_ID}
tags:
  - # TODO: add feature:/route:/platform: tags — see reference/config-schema.md
---
- launchApp:
    clearState: false
- extendedWaitUntil:
    visible: "(?s).*TODO.*"
    timeout: 20000
# TODO: see the maestro-mobile-testing skill's reference/authoring-checklist.md before writing assertions
EOF

echo "author-scaffold: wrote $OUT_FILE"
echo "See ~/.claude/skills/maestro-mobile-testing/reference/authoring-checklist.md before writing assertions"
exit 0
