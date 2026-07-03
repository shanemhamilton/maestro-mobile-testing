# `.maestro/` Config Contract

This is a fixed contract other tooling depends on (targeted-run resolution, gate-check ledgers,
CI wiring). Field names below are canonical — do not rename or restructure them when adopting
this into a repo.

**Do not pass this directory to `maestro test` directly.** `project.yaml` and `coverage-map.yaml`
live alongside the flow files in `.maestro/`, and Maestro's own directory-mode workspace scan
auto-adopts the sole non-flow-shaped YAML file it finds there as its `MaestroConfig` — which
neither of these convention files match, causing an immediate `Config Field Required` crash.
Renaming the file does not avoid this (the auto-discovery keys off shape, not filename). See
`gotchas.md` #9 for the full failure mode and why `scripts/run-targeted.sh` always expands the
flows directory to an explicit flow-file list instead of passing the directory itself.

## `.maestro/project.yaml`

```yaml
# .maestro/project.yaml
app_id: <string>                # e.g. com.example.app
framework: flutter              # flutter | native-ios | native-android | react-native
platforms: [ios, android]       # subset of these two, order doesn't matter
state_seeding: build-time-flag  # build-time-flag | deep-link | debug-menu | none
build:
  ios: "<shell command to build a debug/test binary for iOS simulator>"
  android: "<shell command to build a debug/test binary for Android>"
install:
  ios: "<shell command to install the built binary onto a simulator, may reference {udid}>"
  android: "<shell command to install the built binary onto an emulator/device, may reference {serial}>"
test_credentials_doc: <relative path>   # e.g. docs/testing/maestro-seeded-users.md — never inline secrets/PII in project.yaml itself
coverage_map: .maestro/coverage-map.yaml
```

Field notes:

- `app_id` — the platform application identifier used by `maestro test`'s `appId:` and by
  install/launch commands.
- `framework` — informational; lets tooling pick framework-specific defaults (e.g. Flutter's
  `Semantics(identifier:)` mapping from `reference/gotchas.md` item 5) without hardcoding them
  into every flow.
- `platforms` — the full set this app is tested on. Drives the default-to-all behavior in
  `scripts/run-targeted.sh` when `--platform` is not given.
- `state_seeding` — how the app under test gets into a known state for testing (a debug build
  flag, a deep link the flow triggers, an in-app debug menu, or none). Informational for anyone
  authoring a new flow; not consumed by the scripts in this skill.
- `build` / `install` — the exact commands to produce and install a test binary per platform.
  `install` commands may reference `{udid}` (iOS) or `{serial}` (Android) as placeholders the
  caller substitutes at run time.
- `test_credentials_doc` — a pointer to wherever seeded test users / credentials are documented.
  Never inline secrets or PII directly in `project.yaml`.
- `coverage_map` — relative path to the coverage-map file (see below). Almost always
  `.maestro/coverage-map.yaml`, but kept as an explicit field rather than a hardcoded path.

## `.maestro/coverage-map.yaml`

```yaml
# .maestro/coverage-map.yaml — maps source globs to Maestro tags
<glob-pattern>: [<tag>, <tag>, ...]
# example:
# lib/features/booking/**: [feature:booking]
# lib/app/router.dart: [route-audit]   # a router change should re-trigger a full route-coverage pass
```

Each key is a glob matched against paths relative to the repo root; each value is the list of
Maestro tags (as used in a flow's `tags:` header) that a change to a matching file should
trigger. A file may match multiple globs — the resolved tag set for that file is the union of
every matching entry's tags. There is no ordering dependency between entries.

**`route-audit` is a reserved sentinel tag, not a real flow tag.** Mapping a glob to
`[route-audit]` tells `run-targeted.sh` to force a full-suite run whenever that file changes —
it does not filter to flows literally tagged `route-audit` (no flow should ever carry that tag;
doing so would silently narrow to zero flows instead of running everything). Use it for files
whose blast radius isn't cleanly expressed as a union of existing feature tags, like a central
router.

## Targeted-run algorithm

`scripts/run-targeted.sh` implements this resolution:

1. Diff changed files against a base ref (`git diff --name-only <base-ref>...HEAD`), or against
   the working tree if no base ref is given.
2. For each changed file, test it against every glob key in `coverage-map.yaml`. Collect the
   tags of every glob that matches.
3. Union the tag sets across all changed files into one flat set.
4. Invoke `maestro test --include-tags=<union-of-tags> <flow-file> <flow-file> ...` (scoped to
   whichever platform(s) are resolved — see `platforms:` above). The flows dir is always expanded
   to its concrete flow files first, excluding `project.yaml`/`coverage-map.yaml` by name — never
   passed to `maestro test` as a bare directory. See "Do not pass this directory" above and
   `gotchas.md` #9.

**Fail-safe requirement:** if any changed file matches zero glob entries in the coverage map,
the script does not run a partial or empty suite — it falls back to running the FULL suite
(`maestro test <flows-dir>`, no `--include-tags`) and prints exactly which changed file(s) forced
that fallback. Silently running nothing for an uncovered code area is the one behavior this
contract explicitly forbids; an uncovered file must always widen the run, never narrow it to
zero.
