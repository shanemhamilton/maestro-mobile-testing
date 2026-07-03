#!/usr/bin/env bash
# udid-lock.sh — portable per-UDID lock primitive for device-bound Maestro runs.
#
# Only one UI-automation tool can drive a given simulator/emulator's accessibility tree at a
# time (see reference/gotchas.md #6). This file provides an atomic lock/unlock pair keyed by
# UDID so two concurrent runs against the same device fail fast instead of corrupting each
# other's session.
#
# Intended to be `source`d by run-targeted.sh (or any other script) rather than executed
# directly. Uses `mkdir` as the atomic primitive — mkdir is atomic on every POSIX filesystem
# and does not require `flock`, which is not universally available on macOS.
#
# Usage (after sourcing):
#   maestro_lock_acquire "<udid>"     # exits non-zero with a clear message if already held
#   maestro_lock_release "<udid>"     # idempotent; safe to call even if lock was never acquired
#
# Lock directory: ~/.claude/maestro-mobile-testing/locks/<udid>.lock (a directory, not a file —
# mkdir fails atomically if it already exists, which is what makes this safe under a race).

MAESTRO_LOCK_ROOT="${MAESTRO_LOCK_ROOT:-$HOME/.claude/maestro-mobile-testing/locks}"

maestro_lock_acquire() {
  local udid="$1"
  if [ -z "$udid" ]; then
    echo "udid-lock: no UDID given to maestro_lock_acquire" >&2
    return 1
  fi

  mkdir -p "$MAESTRO_LOCK_ROOT" 2>/dev/null

  local lock_dir="$MAESTRO_LOCK_ROOT/${udid}.lock"

  if ! mkdir "$lock_dir" 2>/dev/null; then
    local holder_pid=""
    if [ -f "$lock_dir/pid" ]; then
      holder_pid="$(cat "$lock_dir/pid" 2>/dev/null)"
    fi
    echo "udid-lock: FAILED to acquire lock for device $udid — another session appears to hold it" >&2
    if [ -n "$holder_pid" ]; then
      echo "udid-lock: lock held by pid $holder_pid (check for a concurrent Maestro session before retrying)" >&2
    else
      echo "udid-lock: lock directory exists at $lock_dir with no recorded pid — check for a concurrent or stale session" >&2
    fi
    return 1
  fi

  echo "$$" > "$lock_dir/pid" 2>/dev/null

  # Release on any exit path (normal, error, signal) so a crashed script never leaves a
  # dangling lock for the next invocation.
  # shellcheck disable=SC2064
  trap "maestro_lock_release '$udid'" EXIT INT TERM

  return 0
}

maestro_lock_release() {
  local udid="$1"
  if [ -z "$udid" ]; then
    return 0
  fi
  local lock_dir="$MAESTRO_LOCK_ROOT/${udid}.lock"
  rm -rf "$lock_dir" 2>/dev/null
  return 0
}
