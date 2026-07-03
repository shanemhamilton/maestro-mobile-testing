# New-Flow Authoring Checklist

Run through this before committing a new Maestro flow. Each item links back to the fuller
explanation in `reference/gotchas.md`.

## 1. Selector fragility (gotchas.md #1)

- [ ] Every tapped/asserted element has a `Semantics(identifier:)` (Flutter) or native
      accessibility identifier in the app source — not just a `ValueKey`. A `ValueKey` is
      invisible to Maestro's accessibility-tree-based selection.
- [ ] Any text selector on a node that could have merged Semantics content uses a full-match
      regex (`(?s)Label.*`), not a bare substring, to avoid matching unpredictably against
      concatenated sibling text.

## 2. Cold-start / timeout handling (gotchas.md #3, #4)

- [ ] Waits for anything render-heavy (maps, WebViews, image-heavy lists) use
      `extendedWaitUntil` targeting a real element, not a fixed `wait`.
- [ ] If this flow can run as the first flow after a fresh app launch, its post-launch timeout
      is bumped well above the warm-start baseline.
- [ ] A retry-once convention is documented/applied for this flow if it is known to be
      cold-start-sensitive — retry exactly once, log that a retry happened, and treat a flow
      that needs more than one retry as broken rather than raising the retry count further.

Example:

```yaml
- launchApp:
    clearState: true
- extendedWaitUntil:
    visible:
      id: "home-screen-ready"
    timeout: 25000   # generous: this flow is the cold-start entry point for the suite
```

## 3. Un-stubbed network scoping (gotchas.md #8)

- [ ] If this flow touches a live/un-mocked network dependency (maps/places/directions, a live
      payment call, live geocoding), its assertions are scoped down to structural outcomes
      (e.g. "a result appeared") rather than exact values the live service returned.
- [ ] A comment in the flow file states which assertion was loosened and why, so a future reader
      doesn't tighten it back up and reintroduce flakiness.

```yaml
# NOTE: results count/content depend on a live places API call with no mock mode available.
# Asserting only that at least one result rendered — do not assert exact place names/order.
- assertVisible:
    id: "search-results-list"
```

## 4. Tags header

- [ ] The flow has a `tags:` header appropriate to what it exercises — at minimum a
      `feature:<name>` tag, plus `route:<name>` if it covers a specific route/screen and
      `platform:<ios|android>` if the flow is platform-specific rather than shared. See
      `reference/config-schema.md` for how tags map back to source globs in
      `coverage-map.yaml` — an untagged or mis-tagged flow will not be picked up by targeted
      runs for the code it actually covers.
