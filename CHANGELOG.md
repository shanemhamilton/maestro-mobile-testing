# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.1.0] - 2026-07-03

### Added

- Five-verb skill covering the Maestro mobile-testing lifecycle: **setup**
  (`scripts/setup.sh` — detects Maestro CLI, iOS simulator tooling, and Android
  tooling on the local machine and records it outside the skill tree),
  **bootstrap** (`scripts/bootstrap.sh` — scaffolds `.maestro/project.yaml` and
  `.maestro/coverage-map.yaml` into a target app, with whole-project or
  `--scope`-limited Flutter `lib/features/` auto-detection), **author**
  (`scripts/author-scaffold.sh` — generates a syntactically valid flow
  skeleton with a `tags:` placeholder and an `extendedWaitUntil` stub),
  **run** (`scripts/run-targeted.sh` — resolves changed files to Maestro tags
  via the coverage map and prints a targeted or full-suite `maestro test`
  command), and **gate-check** (`scripts/gate-check.sh` — advisory
  release-readiness report comparing a recorded full-suite run against
  current `HEAD`).
- Multi-agent install via `scripts/install_skill.py`, with per-agent install
  locations centralized in `scripts/agent_adapters.py` covering Codex,
  Claude Code, and Gemini CLI (Cursor has no global skills directory and is
  skipped). Supports `--dry-run`, `--agents`, `--link` (symlink dev mode), and
  `--home` (test override).
- Self-update via `scripts/self_update.sh` — fast-forward-only `git pull` from
  the skill's own checkout, followed by an automatic `install_skill.py`
  re-run so every agent's copy on the machine picks up the update.
- UDID lock mechanism (`scripts/udid-lock.sh`) — an atomic, `mkdir`-based
  per-device lock so two sessions never drive the same simulator/emulator's
  accessibility tree at once; `run-targeted.sh` acquires it automatically
  when `--udid` is passed and releases it on any exit path.
- Advisory gate-check ledger contract: `gate-check.sh` reads a recorded
  full-suite run's `commit_sha` and reports `GREEN`, `STALE (N commits
  behind)`, or `MISSING` — always exits 0, never blocks a pipeline by itself.
- Fail-safe targeted-run resolution: any changed file that matches zero
  `coverage-map.yaml` glob entries forces a full-suite fallback (never a
  silent no-op), and the reserved `route-audit` sentinel tag forces the same
  full-suite fallback for files whose blast radius isn't a clean union of
  feature tags (e.g. a central router).
- Reference documentation: `reference/gotchas.md` (nine generic Maestro/
  mobile-UI-testing failure modes — selector fragility, `hideKeyboard`
  unreliability on Flutter, heavy-render widget wait strategy, cold-start
  flakiness, platform identifier mapping, single-driver-per-device
  contention, platform divergence as signal, un-stubbed live network
  dependencies, directory-mode config auto-discovery picking the wrong
  file), `reference/config-schema.md` (the fixed `project.yaml` /
  `coverage-map.yaml` contract and the targeted-run resolution algorithm),
  and `reference/authoring-checklist.md` (a pre-commit checklist for new
  flows, cross-referenced to the gotchas catalog).
