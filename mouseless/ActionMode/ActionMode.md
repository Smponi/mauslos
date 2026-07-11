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
  -> FuzzyMatcher + hint overlay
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

App switches deactivate the mode. `LatestScanCoordinator` prevents stale PID/generation results from replacing the
current item list.

## Menu traversal

Action scope can include the application menu bar and optionally the system menu. The common scanner:

- walks `AXMenuBar`, `AXMenuBarItem`, `AXMenu`, and `AXMenuItem` values;
- excludes disabled/separator entries;
- records a value breadcrumb and shortcut;
- resolves that breadcrumb again at action time.

There is no independent menu cache or Action-owned AX transport.

## Fuzzy matching

`FuzzyMatcher` searches title, description, and breadcrumb. It caches lowercase character arrays when items are
committed and returns matched character indices for linear highlighting.

Per-keystroke protections:

- 30 ms query debounce;
- 100-result render cap;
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
| `ActionScanner.swift` | pure `ScanSnapshot` mapper |
| `ActionItem.swift` | value models |
| `FuzzyMatcher.swift` | indexed matching |
| `ActionOverlayWindow.swift` / `ActionOverlayView.swift` | palette UI |
| `../Accessibility/AccessibilityScanner+Menu.swift` | confined menu traversal |
