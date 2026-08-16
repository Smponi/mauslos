# Action Mode

> read_when: changing Action Mode scanning, target execution, fuzzy search, or overlay behavior

Action Mode is a Spotlight-style command palette for visible controls and menu items.

## Flow

```text
activate
  -> show loading overlay
  -> capture frontmost application once
  -> LatestScanCoordinator
  -> shared AccessibilityScanner with .actions scope
     -> clickable screen targets
     -> optional menu hierarchy
  -> ScanSnapshot values
  -> ActionScanner.map
  -> LatestActionSearchCoordinator
     -> ActionSearchWorker
  -> MainActor result commit + hint overlay
  -> user selects
  -> just-in-time PID/identity resolution
  -> AXPress or AXShowMenu
```

`ActionScanner` is a pure mapper, not an AX actor. It converts the common value snapshot into `ActionItem` values
and Hint overlay projections. Synchronous AX transport, traversal, metrics, and live handles remain in the
`Accessibility` module.

## Ownership

`ActionItem` contains:

- a value `TargetSnapshot`;
- title, description, breadcrumb, source, frame, shortcut, and text-role metadata.

It never stores `AXUIElement`. Enter and Shift+Enter call `AccessibilityAccessing.perform` with `.press` or
`.showMenu`. The scanner recreates the target application element for the snapshot PID, resolves and validates the
target, then performs the action on its serial executor.

App switches deactivate the mode. Every activation starts a fresh scan; Action Mode has no result cache.
`LatestScanCoordinator` prevents stale PID/generation results from replacing the current item list.

## Menu traversal

Action scope can include the application menu bar and optionally the system menu. The common scanner:

- walks `AXMenuBar`, `AXMenuBarItem`, `AXMenu`, and `AXMenuItem` values;
- excludes disabled/separator entries;
- records a value breadcrumb and shortcut;
- resolves that breadcrumb again at action time.

There is no independent menu cache or Action-owned AX transport.

## Fuzzy matching

`LatestActionSearchCoordinator` owns data/query generations, cancellation, and the only UI commit gate. It snapshots
`ActionItem` values on the MainActor, then sends them to one injected `ActionSearchWorker`. The worker owns an immutable,
pre-normalized index on a custom serial executor and searches title, description, and breadcrumb away from the
MainActor. New query identity is staged before the debounce, so an older result cannot commit in that window.

Ranking preserves the prior score and field preference, uses source order as a stable tie-break, retains only the best
100 matches in a bounded heap, and materializes highlight indices only for retained rows. Empty queries preserve the
existing menu-first stable order.

Per-keystroke protections:

- 30 ms query debounce;
- cancellation checkpoints and latest-query-wins commit validation;
- 100-result top-k/render cap instead of sorting every match;
- one persistent observable hint overlay instead of remounting `NSHostingView`;
- cached lowercase hint codes;
- linear attributed-string highlighting.

See [Action Mode performance](../../docs/action-mode-performance.md).

## Keyboard

| Key | Action |
|-----|--------|
| Up / Down / Tab | navigate results |
| Enter | perform selected target |
| Shift+Enter | show selected target's context menu |
| Escape | cancel |
| Cmd+A | clear query |
| Cmd+V | paste |
| Cmd+Backspace | clear query |

## Relevant files

| File | Responsibility |
|------|----------------|
| `ActionModeController.swift` | MainActor lifecycle, query, selection |
| `LatestActionSearchCoordinator.swift` | generations, cancellation, latest-only UI commit |
| `ActionSearchWorker.swift` | confined index preparation and matching |
| `ActionSearchRanking.swift` | pure scoring, bounded top-k, stable ordering |
| `ActionSearchInstrumentation.swift` | count-only query signposts and metrics |
| `ActionScanner.swift` | pure `ScanSnapshot` mapper |
| `ActionItem.swift` | value models |
| `ActionOverlayWindow.swift` / `ActionOverlayView.swift` | palette UI |
| `../Accessibility/AccessibilityScanner+Menu.swift` | confined menu traversal |
