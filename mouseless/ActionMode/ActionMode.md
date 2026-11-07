# Action Mode

> read_when: changing Action Mode scanning, target execution, fuzzy search, or overlay behavior

Action Mode is a Spotlight-style command palette for visible controls and menu items.

## Flow

```text
activate
  -> capture frontmost application once
  -> show loading overlay with native text focus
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
  -> screen target: .validate, then synthesized left/right click at the fresh frame center
  -> menu target: AXPress or AXShowMenu
```

`ActionScanner` is a pure mapper, not an AX actor. It converts the common value snapshot into `ActionItem` values
and Hint overlay projections. Synchronous AX transport, traversal, metrics, and live handles remain in the
`Accessibility` module.

## Ownership

`ActionItem` contains:

- a value `TargetSnapshot`;
- title, description, breadcrumb, source, frame, shortcut, and text-role metadata.

It never stores `AXUIElement`. Enter and Shift+Enter call `AccessibilityAccessing.perform` (1-s deadline). Screen
(hint-source) items use `.validate` and then a synthesized left click (Enter) or right click (Shift+Enter) at the
returned frame center — the same path as Hint Mode, which also opens outline rows where `AXPress` would only select.
Menu items use `.press` / `.showMenu`. The scanner resolves and validates the target on its serial executor; a
stale or unsupported result performs nothing.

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
MainActor. New query identity is staged before the (injectable, zero-delay in production) debounce hook, so an older result
cannot commit in that window.

Ranking preserves the prior score and field preference, uses source order as a stable tie-break, retains only the best
100 matches in a bounded heap, and materializes highlight indices only for retained rows. Empty queries preserve the
existing menu-first stable order.

Per-keystroke protections:

- coalesced query work without a fixed delay;
- cancellation checkpoints and latest-query-wins commit validation;
- 100-result top-k/render cap instead of sorting every match;
- one persistent observable hint overlay instead of remounting `NSHostingView`;
- cached lowercase hint codes;
- linear attributed-string highlighting.

Search pipeline contract: [action-search-pipeline.md](../../docs/action-search-pipeline.md).

## Keyboard

| Key | Action |
|-----|--------|
| Up / Down / Tab / Shift+Tab | navigate results |
| Enter | perform selected target |
| Shift+Enter | show selected target's context menu |
| Escape | cancel |
| Cmd+A | select all query text |
| Cmd+C / Cmd+X / Cmd+V | native copy / cut / paste |
| Cmd+Z / Shift+Cmd+Z | native undo / redo |
| Left / Right, Option, Shift | native cursor and selection movement |
| Backspace / Option+Backspace / Cmd+Backspace | native character / word / line deletion |

## Native text input

`ActionSearchField` embeds an editable AppKit `NSTextField`. Its shared `NSTextView` field editor owns text selection,
mouse caret placement, clipboard operations, undo, keyboard layouts, dead keys, and input-method composition. SwiftUI
updates never assign text into an active editor, preserving marked text and selection while results stream in.
Committed editing notifications feed the existing latest-query search pipeline.

The nonactivating `NSPanel` can become key, but never main. It captures keyboard focus without activating Mouseless;
the original target application remains active. Action-mode event-tap routing passes keyboard events through to AppKit.
The panel supplies standard Edit-menu actions to its field editor because the accessory app has no visible Edit menu
while the target app is active. These commands use AppKit editing operations; there is no custom query manipulation.

The text delegate handles only palette commands (Return, Shift+Return, navigation, Escape), after input-method handling.
Marked text retains priority for candidate navigation and confirmation. Losing key focus or switching apps cancels the
palette. Closing it releases keyboard focus before validated target execution.

Regression coverage: native Cmd+A and replacement, Unicode editing, undo/redo routing, clipboard commands (private
pasteboard), selection and marked-text preservation, Return/Shift+Return execution, navigation/cancellation, losing key
focus and app switches cancelling, and event-tap passthrough. Gate tests never take real focus: the controller gets an
`ActionModeDesktop` (screen frame, displays, `OverlayPresenting`) and app switches through its workspace; tests use
`ActionModeDesktop.fixture`. Real key focus, AppKit's undo notifications and the general pasteboard are checked by the
opt-in `ActionPanelFocusIntegrationTests` ([testing guide](../../docs/engineering/testing.md)).

AppKit contracts: [nonactivating panels](https://developer.apple.com/documentation/appkit/nswindow/stylemask-swift.struct/nonactivatingpanel)
and [text command delegation](https://developer.apple.com/documentation/appkit/nscontroltexteditingdelegate/control(_:textview:docommandby:)).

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
| `ActionOverlayWindow.swift` / `ActionOverlayView.swift` | palette UI and keyboard focus |
| `ActionSearchField.swift` | native editing and palette command delegation |
| `../Accessibility/AccessibilityScanner+Menu.swift` | confined menu traversal |
