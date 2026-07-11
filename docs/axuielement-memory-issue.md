# AXUIElement ownership

> read_when: changing Accessibility handle lifetime, Sendability, target snapshots, cache entries, or target actions

**Status:** resolved structurally by executor confinement and a value-only concurrency seam.

## Previous failure mode

Hint and Action values retained live `AXUIElement` references through a reference-count wrapper marked
`@unchecked Sendable`. Copies could outlive the target app, cross actor/queue boundaries, and turn cached presentation
state into a live cross-process capability. The wrapper addressed retain/release mechanics but did not establish safe
concurrency ownership or stale-target semantics.

## Current ownership model

```text
SystemAccessibilityTransport
  -> SystemAXNode (retained Unmanaged<AXUIElement>, deliberately non-Sendable)
  -> AccessibilityScanner actor on dedicated serial executor
  -> TargetSnapshot / ScanSnapshot values
  -> MainActor mode and cache
```

`SystemAXNode` is the only retained scan-node wrapper. It is actor-confined and never appears in an async protocol,
request, snapshot, mode model, cache, or callback. `AXElementRef` and the old live-element properties were removed.
No new `@unchecked Sendable` escape hatch is used.

`SystemAccessibilityObserver` similarly confines its live observer, run-loop source, application element, and
`Unmanaged` callback context to the same serial executor. The callback ignores the supplied element and emits only a
Sendable change signal.

## Value seam

`TargetSnapshot` records only:

- PID;
- role/subrole;
- optional stable Accessibility identifier;
- expected frame;
- menu breadcrumb for menu targets;
- presentation values such as hint, label, shortcut, and target kind.

`ScanSnapshot` is compile-time asserted Sendable in tests and recursively inspected to guard against accidental
`AXUIElement`, `AXElementRef`, or `Unmanaged` storage.

## Action-time resolution

A snapshot is not authority to act. Before a click, drag, menu action, or scroll-target commit:

1. create a fresh application AX element for the recorded PID;
2. resolve by hit-test plus bounded parent walk, or by menu breadcrumb;
3. validate role, identifier when present, and expected geometry;
4. perform the action or return the newly validated frame;
5. fail as stale on mismatch.

This handles both ownership and wrong-app/stale-layout risk. The value cache can remain lightweight without keeping
foreign-process objects alive.

## Verification

Relevant tests:

- `testScanSnapshotIsSendableValueDataWithoutLiveAXReferences`;
- `testTargetIsResolvedAndValidatedJustBeforeOperation`;
- `testRequestPIDStampsSnapshotAndEveryTargetIdentity`;
- latest-generation and cancellation commit tests;
- HintableElement value-copy tests.

## Remaining limitations

- A synchronous AX call already in flight cannot be cancelled by the system API.
- Controls without stable identifiers can be ambiguous; geometry/role validation intentionally fails closed when
  resolution does not match.
- Swift 6 complete checking for the whole project remains separate debt, but the scanner boundary itself does not
  rely on unchecked live-handle transfer.
