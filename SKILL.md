---
name: maestro-mobile-testing
description: Use when authoring, running, or gating Maestro UI tests on a mobile app (Flutter, native iOS/Android, or React Native) — bootstrapping Maestro into a new app that has none, writing a new flow, running the full suite or a targeted subset for a change, or checking release-readiness before a ship. Applies to any mobile app, not a specific product.
---

# Maestro Mobile Testing

App-agnostic toolkit for Maestro mobile UI testing. Covers five verbs: **setup**, **bootstrap**,
**author**, **run**, **gate-check**.

Run `scripts/install_skill.py` to install this skill into every coding agent on this machine
(Codex, Claude Code, Gemini CLI); see `--dry-run` first. From the skill's own git checkout,
`scripts/self_update.sh` fast-forward-pulls the latest version and reruns `install_skill.py` to
resync every agent's copy — refuses (non-zero) with no `.git`, or a non-fast-forward pull.

## Setup

`scripts/setup.sh` runs once per machine to detect the local Maestro/iOS/Android environment and
record it in `~/.claude/maestro-mobile-testing/config.local.yaml` — outside this skill's tree, so
it survives reinstalls. Re-run any time the environment changes; always exits 0 with a
plain-English summary.

## Bootstrap

`scripts/bootstrap.sh <target-app-dir> [--scope <subpath>] [--force]` scaffolds `.maestro/` into
an app that has none: a `project.yaml` skeleton (TODO placeholders, never fabricated values) and
a `coverage-map.yaml` linking source globs to tags. See `reference/config-schema.md` for the
exact schema — a fixed contract other tooling depends on; do not invent field names.

Default (whole-project) mode auto-generates one coverage-map entry per `lib/features/`
subdirectory, else a TODO placeholder. `--scope <subpath>` covers only that subpath instead — for
scaffolding one team's module in a large app — applying the same detection under
`<subpath>/lib/features/`. Refuses to overwrite existing config unless `--force` is given.

## Author

Writing a new flow starts from `scripts/author-scaffold.sh <target-maestro-dir> <new-flow-name>
<app-id>`, which generates a syntactically valid flow skeleton with a `tags:` placeholder and an
`extendedWaitUntil` stub. Before filling in assertions, read `reference/authoring-checklist.md`
and `reference/gotchas.md` for the full failure-mode catalog it's distilled from.

## Run

`scripts/run-targeted.sh [--full] [--platform ios|android] [--base-ref <ref>]
<maestro-flows-dir>` resolves what to run:

- No `--platform` runs every platform listed in `project.yaml`; `--platform ios` narrows to one.
- Default (targeted) mode diffs changed files against `--base-ref` (or the working tree), maps
  each to tags via `coverage-map.yaml`, unions them, and prints the resulting
  `maestro test --include-tags=...` command.
- A changed file with no coverage-map match forces a full-suite fallback, never a silent no-op —
  the script prints which file(s) triggered it.
- `--full` skips diffing and prints the full-suite command directly.

Device-bound runs acquire a UDID lock (`scripts/run-targeted.sh`'s lock section) so two sessions
never drive the same simulator/emulator at once.

## Gate-check

`scripts/gate-check.sh <path-to-last-full-run.json>` compares a recorded full-suite run's commit
SHA against `git rev-parse HEAD`, reporting `GREEN`, `STALE (N commits behind)`, or `MISSING`.
Advisory only — always exits 0.

## Reference material

- `reference/gotchas.md` — selector fragility, keyboard dismissal, wait strategy, cold-start
  flakiness, platform mapping, tool contention, un-stubbed network scoping.
- `reference/config-schema.md` — the `project.yaml` / `coverage-map.yaml` contract and the
  targeted-run resolution algorithm.
- `reference/authoring-checklist.md` — checklist to run before committing a new flow.
