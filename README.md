# maestro-mobile-testing

An app-agnostic toolkit for authoring, running, and gating [Maestro](https://maestro.mobile.dev/)
UI tests on a mobile app — Flutter, native iOS/Android, or React Native.

## The problem this solves

Any organization running Maestro across more than one app tends to independently rediscover the
same handful of device-testing gotchas: selectors that work in the widget tree but not the
accessibility tree Maestro actually drives, cold-start flakiness that only shows up as the first
flow after a fresh launch, and two test runs quietly corrupting each other by fighting over the
same simulator. Two teams solving this in isolation end up writing two versions of the same
fixes. This skill packages the fixes once — a fixed `.maestro/` config contract, a fail-safe
targeted-run resolver, a device lock, and a written gotcha catalog — so a new app adopting Maestro
starts from the accumulated failure modes instead of relediscovering them one flaky CI run at a
time.

## Install

Dry-run first to see what would happen without writing anything:

```bash
python3 scripts/install_skill.py --dry-run
```

Then install for real:

```bash
python3 scripts/install_skill.py
```

This copies the skill into the skills directory of every supported coding agent detected on the
machine (an agent is "detected" if its home directory exists). Supported agents, per
`scripts/agent_adapters.py`:

| Agent | Home dir | Skills dir |
|---|---|---|
| Codex CLI | `~/.codex` | `~/.codex/skills` |
| Claude Code | `~/.claude` | `~/.claude/skills` |
| Gemini CLI | `~/.gemini` | `~/.gemini/skills` |

Cursor is not supported — it has no global skills directory (Cursor automations are project-local
`.cursor/rules` or cloud-hosted). Use `--agents claude,codex` to restrict the target set, `--link`
to symlink instead of copy (useful when developing the skill itself), and `--home <dir>` to
install against an alternate home directory (useful for testing).

## Quick start

Every command below was run against a throwaway fixture app during development of this README —
this is the real, observed sequence and output, not a description written from memory.

**1. One-time machine setup** — detects Maestro CLI, iOS simulator tooling, and Android tooling,
and writes the result to `~/.claude/maestro-mobile-testing/config.local.yaml` (outside this repo,
so it survives reinstalls):

```
$ bash scripts/setup.sh
maestro-mobile-testing setup
  config written -> /Users/you/.claude/maestro-mobile-testing/config.local.yaml

  [x] Maestro CLI found: /Users/you/.maestro/bin/maestro (2.6.0)
  [x] iOS simulator tooling available (xcrun simctl) — 77 device(s) listed
  [ ] adb NOT found on PATH
  [ ] emulator NOT found on PATH
```

**2. Bootstrap `.maestro/` into your app** — scaffolds `project.yaml` and `coverage-map.yaml`. Run
from wherever you keep this skill, pointing at your app's directory:

```
$ bash scripts/bootstrap.sh /path/to/your-app
bootstrap: wrote /path/to/your-app/.maestro/project.yaml
bootstrap: wrote /path/to/your-app/.maestro/coverage-map.yaml
bootstrap: now fill in every TODO in project.yaml (app_id, framework, platforms, build/install commands),
           review coverage-map.yaml's generated entries, then see reference/authoring-checklist.md
           before writing your first flow with scripts/author-scaffold.sh.
```

If the app has a Flutter `lib/features/` directory, `coverage-map.yaml` comes back with one real
entry per feature directory already filled in — for a fixture app with `lib/features/booking/`
and `lib/features/profile/`, it wrote:

```yaml
lib/features/booking/**: [feature:booking]
lib/features/profile/**: [feature:profile]
```

`project.yaml` comes back with `TODO-` placeholders for anything app-specific (app id, platform
list, build/install commands) — fill those in before the next step. Never fabricate values here;
a `TODO-` you haven't replaced is a stronger failure mode than a script erroring outright.

**3. Author your first flow:**

```
$ bash scripts/author-scaffold.sh /path/to/your-app/.maestro booking-happy-path com.example.yourapp
author-scaffold: wrote /path/to/your-app/.maestro/booking-happy-path.yaml
See ~/.claude/skills/maestro-mobile-testing/reference/authoring-checklist.md before writing assertions
```

Read `reference/authoring-checklist.md` (and the fuller `reference/gotchas.md` it's distilled
from) before filling in the generated skeleton's TODOs — selector choice and wait strategy are
where most flow flakiness originates.

**4. Run targeted, from your app's repo root, after making a change:**

```
$ bash scripts/run-targeted.sh .maestro
run-targeted: resolved platform(s): ios
run-targeted: resolved tags: feature:booking
maestro test --include-tags=feature:booking .maestro/booking_flow.yaml .maestro/home_flow.yaml
```

`run-targeted.sh` prints the `maestro test` command it resolved — it does not invoke `maestro`
itself, so it stays testable and safe to run with no device attached. Pipe its last line to a
shell if you want to execute it directly.

## The five verbs

| Verb | Script | What it does |
|---|---|---|
| setup | `scripts/setup.sh` | One-time-per-machine environment detection (Maestro CLI, iOS/Android tooling); always exits 0 with a plain-English summary. |
| bootstrap | `scripts/bootstrap.sh` | Scaffolds `.maestro/project.yaml` and `.maestro/coverage-map.yaml` into an app that has none, with optional `--scope` for a subpath and `--force` to overwrite. |
| author | `scripts/author-scaffold.sh` | Generates a syntactically valid new flow skeleton with a `tags:` placeholder and an `extendedWaitUntil` stub. |
| run | `scripts/run-targeted.sh` | Resolves and prints a targeted or full-suite `maestro test` command; fails safe to a full run on any uncovered changed file. |
| gate-check | `scripts/gate-check.sh` | Advisory-only report comparing a recorded full-suite run's commit against current `HEAD`: `GREEN`, `STALE (N commits behind)`, or `MISSING`. |

These descriptions match `SKILL.md`'s own per-verb sections — read that file for the full
behavioral detail (flags, fallback rules, exit codes) of each verb.

## Config contract

`.maestro/project.yaml` and `.maestro/coverage-map.yaml` are a fixed contract that the
targeted-run resolver, the gate-check ledger, and any CI wiring depend on. Field names are
canonical — don't rename or restructure them when adopting this into a repo. See
[`reference/config-schema.md`](reference/config-schema.md) for the full field-by-field contract
and the targeted-run resolution algorithm.

## Why this exists — design philosophy

- **The release gate is advisory, never blocking.** `gate-check.sh` always exits 0. It reports
  `GREEN` / `STALE` / `MISSING` so a human or CI step can decide what to do with that
  information — this skill does not get to unilaterally block a release lane.
- **A UDID lock prevents two sessions from corrupting each other's device run.** Only one
  UI-automation tool can drive a given simulator/emulator's accessibility tree at a time
  (`reference/gotchas.md` #6). When invoked with `--udid <udid>`, `run-targeted.sh` acquires an
  atomic, `mkdir`-based lock keyed by that UDID before dispatching to the device, and releases it
  on every exit path — normal, error, or signal. Without `--udid`, no device is assumed and no
  lock is taken — the script stays pure command-construction and testable with no simulator
  attached.
- **Fail-safe, not silent-skip, for the coverage map.** If a changed file matches zero
  `coverage-map.yaml` glob entries, the targeted run doesn't run a partial or empty suite — it
  falls back to the full suite and prints exactly which file(s) forced that fallback. An
  uncovered code area must always widen the run, never narrow it to zero.

## Contributing

There is no formal test suite. Before submitting a change to a script, manually exercise it
against a fixture app directory the way this skill itself was built and verified: create a throwaway
directory with a `lib/features/<name>/` layout, run `setup.sh`, `bootstrap.sh`, `author-scaffold.sh`,
and `run-targeted.sh` against it in sequence, and confirm the output matches what the script's own
usage comments and `SKILL.md` claim. For changes to `install_skill.py`, use `--home <fixture-dir>`
to install against a throwaway home directory instead of your real one.

## License

MIT — see [LICENSE](LICENSE).
