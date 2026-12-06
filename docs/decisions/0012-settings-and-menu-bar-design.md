# 0012 · Settings window and menu bar popover: task-based pages, observable facade, build on open

Status: Accepted; menu bar part superseded by [0013](0013-menu-bar-native-menu.md) · Date: 2026-11-07

## Context

Both surfaces had grown by accretion (activation, pointer speed, key recorder, change notice) and were reported as
hard to read and buggy. Causes, verified on `789b65e`:

- **Popover clipped.** `NSPopover.contentSize` was fixed at 280×200 while `MenuBarView` needs 300×273 (measured:
  `NSHostingController.sizingOptions = .standardBounds`, no `.preferredContentSize`, so the popover never learned the
  content size). The view was 300 pt wide in a 280 pt popover; the bottom rows were cut.
- **Rebuilt on every state change.** `runtime.onStateChange` and every open called `updatePopoverContent`, which set a
  *new* `NSHostingController` — flicker, lost focus/hover, and work even while the popover was closed.
- **Alive while closed.** The last hosting controller stayed as `contentViewController`; its `@ObservedObject`s
  (`UserSettings`, `KeyboardLayoutMonitor`) kept re-rendering an invisible view on every settings change.
- **Stale status.** The status was a value captured at build time; permission changes (`PermissionFlow.stage`) updated
  neither popover nor, reliably, the status item.
- **Small type, color as signal.** Key hints in `.caption2`, the setup link in `.caption`.
- **Settings:** a `TabView` of six module-named tabs in a fixed 600×550 window; most strings English only; 15+ rows
  each holding `@ObservedObject UserSettings`, so one slider tick re-evaluated the whole tab (28 ms update + layout);
  opening took 304 ms; the hint-key picker called `TISCopyCurrentKeyboardLayoutInputSource` + `UCKeyTranslate` 26 times
  per render.

## Decision

### Menu bar: `NSPopover`, built on open, updated in place

> Superseded by [0013](0013-menu-bar-native-menu.md): with an auto-hiding menu bar a popover leaves the bar free to
> hide; the status item now shows a native `NSMenu`. Kept for history.

- **`NSPopover` + `MenuBarPopoverController`**, not `MenuBarExtra(.window)` and not `NSMenu`:
  - `MenuBarExtra` has no API to open/close from code (setup guide, "Settings…" must dismiss it), would move the status
    item into the SwiftUI scene graph next to the inert test host, and gives less control over accessibility labels.
  - `NSMenu` with SwiftUI item views looks most like the Wi-Fi menu, but custom views take no part in menu keyboard
    navigation (switch and card buttons unreachable), resize poorly while open and update awkwardly during menu
    tracking.
- The hosting controller is created when the popover opens and released in `popoverDidClose`. Within one opening it is
  never replaced: `MauslosStatusModel` (`@Observable`; runtime state + `PermissionFlow`, itself observable) updates it.
  `sizingOptions = .preferredContentSize` makes the popover follow the content; height changes animate.
- Layout like a Control Center module: app + status (symbol **and** words) + switch; cards for what needs attention
  (missing permission with "Grant Access…", failed pause with "Try Again", the activation-change notice); the bound
  shortcuts as layout-aware key caps; menu-style rows "Settings… ⌘,", "Setup Guide…", "Quit Mauslos ⌘Q".
  Body text `.callout`/`.body`, no `.caption2` for core information.
- Keyboard: opening activates Mauslos so the popover is key (↑/↓ move a menu-style highlight, Return/Space act;
  ⌘, and ⌘Q come from the app menu, `MauslosApp.commands`). Closing re-activates the app that was frontmost, unless a
  Mauslos window was opened from the popover.
- The status item follows `MauslosStatusModel.status` through a self-re-arming `withObservationTracking` — no polling.

### Settings: sidebar pages by task, one page alive at a time

Information architecture (what people come to change, not which module implements it):

| Group | Pages |
|---|---|
| — | General (on/off + status, shortcut overview, open at login, setup guide) · Activation · Keys · Clicks · Pointer |
| Modes | Hints · Grid · Action Palette · Scrolling (each with its master switch in the page header) |
| More | Advanced (app compatibility, diagnostics) · VIM Mode (experimental) |

- Every key binding lives on **Keys** (scroll keys moved there from the old Scroll tab; labels keep the
  compensation). Mode switches moved from General onto their pages (System Settings idiom: the page's switch in its
  header). Electron support, heuristics and scan depth moved to Advanced → App Compatibility.
- The old "Animations" toggle only ever animated the Scroll Mode highlight (`ScrollModeController`); it now lives on
  Scrolling as "Animate Highlight" instead of promising more than it does.
- No separate "Accessibility" page: Mauslos has no settings that only matter for assistive use; size, timing and
  activation live where people look for them, and the system's Reduce Motion is honored (pointer preview).
- `NavigationSplitView` in an AppKit `NSWindow` (`sceneBridgingOptions = [.toolbars, .title]`), resizable, minimum
  640×440, default 780×580. Frame (`frameDescriptor`) and last page are stored in `UserDefaults.mauslos`
  (`SettingsWindowState`) — not via `setFrameAutosaveName`, which writes the standard store.
- Own sidebar toggle (⌃⌘S) instead of the split view's: the system one jumps from the sidebar's trailing edge to the
  window controls when the sidebar closes. Ours sits next to the window controls in both states (`SidebarToggleButton`).
- **Search** in the sidebar over `SettingID` (≈ 40 settings; title = row label, localized keywords; every word must
  match). A result opens its page, scrolls to the row and highlights it for 1.6 s. Pure and synchronous: < 0.1 ms.
- Every page: header (System Settings tile, title, one sentence), grouped `Form`, native controls with a subtitle that
  explains the setting in plain words, "Restore Defaults…" for that page only (confirmation).
- Previews that explain, not decorate: real hint badges (`HintBadgeDrawing`, the overlay's renderer) at the chosen size
  and characters; grid columns with the overlay tints; pointer distance after ¼/½/1 s from `PointerMotionProfile`
  with an on-demand replay (none under Reduce Motion); activation key caps.
- Liquid Glass only where the system provides it (sidebar, popover background). No custom glass over content.

### Data: `SettingsStore`, an `@Observable` facade

- Persistence stays in `UserSettings` (ADR 0007; replacement on the [roadmap](../roadmap.md#code-hygiene-and-swift-6)). `SettingsStore` mirrors values into `@Observable`
  properties and writes through in `didSet`. A view re-renders only for the values it reads; a slider on one page no
  longer invalidates every row (`SettingsModelTests.testStoreObservesOnlyWhatAViewReads`).
- Changes from elsewhere (setup guide, popover) arrive via `UserSettings.objectWillChange`, coalesced to one re-read per
  run-loop turn; only changed values are assigned.
- Defaults are written once, in `UserSettings.Default`; the `@AppStorage` declarations and "Restore Defaults" both use
  it. (Removing the key does not work: `@AppStorage` outside a view does not notice.)
- The store, the navigation model and the whole hierarchy exist only while the window is open.

## Consequences

- Popover: correct size in every state, updated in place, nothing alive when closed
  (`MenuBarPopoverIntegrationTests`, opt-in). Settings first frame 304 → ~100 ms; a setting change 28 → ~12 ms update +
  layout. Numbers and method: [settings-performance.md](../engineering/settings-performance.md).
- **Not met: section switch < 16 ms.** A page build is dominated by AppKit-backed controls (switch ≈ 2.3 ms, slider
  ≈ 3.8 ms, pop-up ≈ 7.7 ms); pages take 40–120 ms to build. A cache of visited pages (ZStack) made switching slower in
  the measurement (hidden pages re-laid out). Options are listed in the performance doc; until decided, pages are built
  on demand.
- Offscreen snapshots (`cacheDisplay`) cannot draw the split view's glass sidebar; `SettingsSnapshotTests` draws sidebar
  and page flat side by side.
- VIM editors keep their `@ObservedObject UserSettings` (they exist only on that page); VIM picker names
  (`VIMTypes.displayName`) stay English.

## Rejected

- `MenuBarExtra(.window)`, `NSMenu` with SwiftUI views (above).
- Rebuilding the persistence model now (roadmap: hygiene).
- Keeping the hosting controller alive between openings: costs memory and observation while closed for a 10-ms build.
- Custom-drawn switches/sliders to reach 16-ms page builds: loses native look, keyboard and VoiceOver behavior.

## References

- `UI/MenuBar/*`, `UI/Settings/*`, `UI/UIInstrumentation.swift`, `App/SettingsWindowManager.swift`
- Tests: `SettingsModelTests`, `MenuBarStatusTests`, `SettingsSnapshotTests` (opt-in), `SettingsUIPerformanceTests`
  (opt-in), `MenuBarPopoverIntegrationTests` (opt-in)
- [Roadmap § Accessibility](../roadmap.md#accessibility-of-mauslos-itself), [ADR 0007](0007-settings-persistence.md)
