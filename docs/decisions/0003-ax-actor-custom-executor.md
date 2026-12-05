# 0003 · Accessibility in one actor on a custom serial executor

Status: Accepted · Date: 2026-07-11 (`5e85548`; replaced the earlier `ConcurrentAccessibilityScanner` / `HintCacheManager` design)

## Context

AX calls are synchronous cross-process IPC; the target often services them on its own main thread and can hang.
The earlier design ran "background" scans via `Task`/`Task.detached`, but because the project uses
`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, the implicitly isolated scanner hopped back to the main actor — blocking
the UI and the event tap. Live `AXUIElement` references were cached in an `@unchecked Sendable` wrapper and later used
to click, so a stale or replaced element could be acted on. See the archived
an earlier investigation of `AXUIElement` lifetimes.

## Decision

- `AccessibilityScanner` is an `actor` whose `unownedExecutor` is a dedicated `DispatchSerialQueue`
  (`com.phil.mouseless.accessibility`, `.userInitiated`). `SystemAccessibilityObserver` shares the same queue.
  One queue, one owner for every live handle.
- All AX goes through the `AccessibilityTransport` protocol; `SystemAccessibilityTransport` is the only production
  implementation. Tests inject in-memory fixtures.
- Each `SystemAXNode` sets `AXUIElementSetMessagingTimeout(element, 0.1)` — per handle, because children do not
  inherit the application element's timeout.
- Reads are batched per node (`AXUIElementCopyMultipleAttributeValues`) with an operation-specific `AXAttributePlan`.
- Results crossing the boundary are `Sendable` values (`ScanSnapshot`, `TargetSnapshot`); effects re-resolve the
  target just in time (`TargetOperationRequest`), commits pass `LatestScanCoordinator` (PID + generation + cancel).
- Serial, not parallel: more concurrent AX requests to one target mostly queue behind its main thread and complicate
  ownership. Parallelism only with traces that show independent target capacity.

## Consequences

- Main thread and cooperative pool never block on AX. Deterministic tests without foreign processes.
- One slow target serializes all AX work (Hint, Action, Scroll, focus, observers) — back-pressure is shared by design.
- An in-flight AX call cannot be cancelled; cancellation acts at the next checkpoint and always prevents stale commits.
- The 0.1 s timeout trades completeness on very slow apps for responsiveness; it is per call, not per scan (scans have a
  2 s deadline from `ScanRequestFactory`).

## References

- [accessibility-scanning.md](../architecture/accessibility-scanning.md), [accessibility-attribute-profiles.md](../architecture/accessibility-attribute-profiles.md)
- `Accessibility/AccessibilityScanner.swift`, `Accessibility/SystemAccessibilityTransport.swift`, `Accessibility/AccessibilityRuntime.swift`
- Apple: [SerialExecutor](https://developer.apple.com/documentation/swift/serialexecutor)
