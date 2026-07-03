# Maestro / Mobile UI-Testing Gotchas

A generic catalog of failure modes seen when driving Maestro against mobile apps (Flutter,
native iOS/Android, React Native). None of this is app-specific — treat every example as
illustrative, not prescriptive. (One example below references a fictional "Dasshh" app purely
to illustrate a pattern; the pattern generalizes to any app.)

## 1. Selector fragility

Prefer `Semantics(identifier:)` (Flutter) or the equivalent native accessibility identifier over
a bare `ValueKey`. A `ValueKey` alone is a Flutter widget-tree key — it is NOT exposed to the
platform accessibility tree, so Maestro (which drives the accessibility tree, not the widget
tree) cannot select on it. If a widget only has a `ValueKey` and no `Semantics(identifier:)`,
Maestro must fall back to text or index-based selection, which is far more fragile.

When Flutter merges Semantics nodes (a common outcome of `MergeSemantics` or default merging
behavior in rows/cards), the visible text often ends up concatenated across children into one
accessibility node. A substring text selector (`"Confirm"`) can then match unpredictably if the
merged string contains other numbers or labels nearby. Prefer a full-match regex selector that
anchors the entire node, e.g. `(?s)Confirm Booking.*` rather than a bare substring — the `(?s)`
flag lets `.` match newlines, which merged multi-line Semantics text commonly contains.

## 2. `hideKeyboard` is unreliable on Flutter

The Maestro `hideKeyboard` command targets native text-input dismissal behavior and does not
reliably dismiss the Flutter-rendered software keyboard, especially on iOS. The more reliable
pattern is to tap a non-interactive, off-keyboard element (e.g. a screen title or empty padding
area) to force focus away from the text field, which triggers the keyboard to dismiss as a side
effect. Do not rely on `hideKeyboard` as the only dismissal step in a flow that types into a
field and then needs the keyboard gone to reach an element it was covering.

## 3. Heavy-render widgets delay accessibility-tree readiness

Widgets with expensive initial paint — maps, large image carousels, WebViews, chart libraries —
often become visually present before their content is registered in the accessibility tree that
Maestro queries. A fixed `wait: 2000` command is a coin flip: too short on a slow CI runner, too
long everywhere else, and it hides the actual variance instead of tolerating it. Use
`extendedWaitUntil` with a generous timeout (e.g. 15000–30000 ms) targeting a real signal (an
element, not a timer) so the flow proceeds as soon as the tree is actually ready, and only times
out if something is genuinely broken.

## 4. Cold-start flakiness

A flow that launches the app fresh (`clearState: true`, or the very first flow in a device
session) routinely needs longer timeouts than a flow starting from a warm process — cold start
pays for Dart/JIT or native framework initialization, first-frame render, and (for
network-backed apps) an initial auth/session round-trip. The failure signature to watch for: a
flow that intermittently fails ONLY when it's the first flow to run on a freshly booted
simulator/emulator, but passes reliably when re-run against an already-warm app. Symptoms:
`extendedWaitUntil` timeouts on the very first assertion, or a launch step that "succeeds" but
the following tap lands before the first frame is interactive.

Mitigations:
- Bump post-launch timeouts substantially for cold-start flows specifically (do not just raise
  every timeout in the suite uniformly — that hides real regressions elsewhere).
- Adopt a documented retry-once convention: if a flow fails on cold start, retry it exactly once
  before marking it a failure, and log that a retry occurred (a flow that needs 2+ retries to
  pass is not stable — investigate rather than raising the retry count further).

## 5. Platform identifier mapping

`Semantics(identifier:)` in Flutter compiles down to different native attributes per platform:
on Android it becomes the `resource-id` in the native view hierarchy; on iOS it becomes the
`accessibilityIdentifier`. Both are what Maestro's `id:` selector matches against. This means the
same Flutter source produces a working selector on both platforms without extra platform-specific
code — but when debugging a selector that works on one platform and not the other, check the
compiled accessibility tree per-platform (e.g. via the platform's own accessibility inspector)
rather than assuming the Flutter-side identifier is wrong.

## 6. Only one UI-automation driver per device at a time

A given simulator or emulator's accessibility tree can only be driven by one automation tool at
a time. Maestro and XCUITest-based tools (Xcode's own UI testing, Appium's XCUITest driver, etc.)
contend for the same underlying accessibility service on iOS; running both against the same
booted simulator concurrently produces flaky or outright failing interactions on whichever tool
didn't get the lock. This is the reason a UDID-scoped lock (see `config-schema.md`) matters even
in a single-machine CI setup — a leftover process from a previous run can silently corrupt a new
one.

## 7. Platform divergence is signal, not noise

When the same flow, written identically for both platforms, passes on one and fails on the
other, the default assumption should be an app bug, not a test bug. Genuine platform-specific
behavior differences (permission dialogs, keyboard behavior, back-gesture handling, safe-area
insets) are common causes of real divergence, but they are exactly the kind of defect a
cross-platform UI test suite exists to catch. Treat "only fails on Android" (or iOS) as a lead to
investigate the app's platform-specific code path before treating the test as flaky and
loosening its assertion.

## 8. Un-stubbed live network dependencies

A flow that exercises a real, live third-party network call (maps/places/directions APIs, live
payment processor calls, live geocoding) without a test/mock auth mode is flaky by construction —
its outcome depends on external service availability, rate limits, and non-deterministic response
data that the app under test does not control. If a flow must touch such a call because there is
no mock mode available, scope its assertions down explicitly: assert only on structural
UI-visible outcomes (a marker appeared, a results list is non-empty) rather than exact returned
values, and leave an explicit comment in the flow noting which assertion was intentionally
loosened and why — do not silently assert on live network state and call the flow "done."

## 9. Directory-mode config auto-discovery picks the wrong file

Maestro's own workspace scan, when pointed at a directory rather than an explicit flow file list,
auto-adopts the sole non-flow-shaped YAML file it finds in that directory as its `MaestroConfig`
— regardless of filename, and even when `--config` is passed explicitly. A `.maestro/` directory
following this skill's convention always has `project.yaml`/`coverage-map.yaml` sitting alongside
the flow files, and neither matches Maestro's own config schema, so `maestro test <flows-dir>`
crashes with "Config Field Required" before running anything. Confirmed empirically: `maestro test
.maestro/some_flow.yaml` (an explicit flow file) runs fine; `maestro test .maestro` (the bare
directory) crashes as soon as `project.yaml` is present in it.

Two tempting non-fixes, both confirmed **not** to work:
- Passing Maestro's own `--config <file>` flag does not suppress the auto-discovery — the
  directory scan for a lone non-flow YAML runs independently of `--config` and still finds and
  crashes on `project.yaml`.
- Renaming `project.yaml` to dodge the collision does not help either — the auto-discovery keys
  off *shape* (any YAML that isn't flow-shaped: no `appId:` + `---`-delimited command list), not
  the filename. A renamed convention file collides identically.

Never pass the bare flows directory to `maestro test`; expand it to the concrete list of flow
files first (recursively, excluding `project.yaml`/`coverage-map.yaml` by name), which is
behaviorally identical for flow selection and `--include-tags` filtering and sidesteps the
auto-discovery entirely. `scripts/run-targeted.sh` does this; any new tooling built on this skill
that shells out to `maestro test` must do the same.
