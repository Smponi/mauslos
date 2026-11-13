# 0013 · Menu bar: a native `NSMenu`, not a popover

Status: Accepted · Date: 2026-11-13 · Supersedes the menu bar part of [0012](0012-settings-and-menu-bar-design.md)

## Context

With "Automatically hide and show the menu bar" (`_HIHideMenuBar = 1`), clicking the status item opened the
`NSPopover`, and moving the pointer away hid the menu bar. The popover stayed open under an empty strip. Other
menu bar extras (CleanShot X, Rectangle, Raycast) keep the bar visible while their menu is open, because the system
knows a menu is being tracked. A popover is just a window to the system.

Measured on macOS 26 (probe app, 2026-11-13):

- Hidden bar: the status bar window is parked above the screen (`frame.minY == screen.maxY`, `screen == nil`, not
  visible per `occlusionState`).
- No public API keeps the bar shown for a window. `NSApp.presentationOptions` carries `.autoHideMenuBar` from the user
  setting, and the setter ignores its removal. `NSMenu.setMenuBarVisible(true)` and `NSStatusBarButton.highlight(true)`
  have no effect. The same holds for `MenuBarExtra(.window)` ([Apple forums 761204](https://developer.apple.com/forums/thread/761204)).
- The bar also hides when the pointer moves *into* the popover, so closing the popover when the bar hides makes it
  unusable. We tried that first, and it was the wrong fix.

## Decision

- The status item gets a real `NSMenu` (`NSStatusItem.menu`), owned by `MenuBarMenuController`. AppKit and the system
  then provide what every other menu bar extra has:
  - The bar stays visible while the menu is open.
  - The status item stays highlighted.
  - Arrow keys, type-select, Return and Esc navigate the menu, and VoiceOver reads it.
  - ⌘, and ⌘Q are shown and work while the menu is open.
  - Opening the menu does not activate Mouseless or take focus from the frontmost app.
- **Everything that acts is a native `NSMenuItem`.** This answers 0012's objection to `NSMenu` (custom views take no part
  in keyboard navigation): no control lives in a custom view. The items are pause/resume (named after the state;
  disabled while a transition runs), Grant Access…, Try Again, Got It and Change… for the activation notice,
  Settings… ⌘,, Setup Guide…, and Quit Mouseless ⌘Q.
- **SwiftUI only draws display-only rows**, as disabled view items that keyboard navigation skips:
  - the header: app icon, name, status as symbol and words;
  - notes that explain the next command (missing access, failed pause, activation change), with no repeat of the
    header;
  - the shortcut key caps (`ShortcutOverview`, shared with Settings → General);
  - the placeholder shown while access is missing.

  All rows are 300 pt wide and wrap their text, so the menu keeps one width.
- Content is a value (`MenuBarMenuEntry.entries(status:notice:activation:)`), unit-tested without AppKit. Items are
  built in `menuNeedsUpdate`. While the menu is open, a status change rebuilds them, but only if the entries differ:
  a self-re-arming `withObservationTracking` that runs only while the menu is open. After `menuDidClose` the items
  are released one main-queue turn later (AppKit sends the chosen action after `menuDidClose`). A closed menu holds
  nothing and observes nothing.
- Windows opened from the menu (Settings, the setup guide) activate Mouseless themselves (`NSApp.activate()`). Without
  activation on open, the old "hand focus back on close" logic is gone.
- Signpost `Menu Open`: items built (`menuNeedsUpdate`) → `menuWillOpen`.

## Consequences

- With an auto-hiding menu bar, the bar stays while the menu is open. The real-HID check is manual, because synthetic
  events do not reveal the bar.
- The look is a macOS menu, not a Control Center module: no switch and no cards. The state is still symbol plus words.
- No live resize animation. The menu changes size only when its entries change, which is rare while it is open.
- Tests: `MenuBarMenuContentTests` (entries per state), `MenuBarMenuControllerTests` (native items, commands, update
  while open, release after close; hermetic, the menu is never shown). `SettingsSnapshotTests.testRenderMenuBarMenu`
  draws the rows, with native items as text.

## Rejected

- Keeping the popover and closing it when its status item leaves the screen: the bar hides as soon as the pointer
  enters the popover.
- Private SkyLight calls to pin the bar: fragile, not shippable.
- `NSMenu` with the whole SwiftUI popover as one view item: same keyboard problem 0012 named, and SwiftUI controls in
  menu tracking are unreliable.
- `MenuBarExtra(.menu)`: no API to open or close it from code, and it would put the status item in the SwiftUI scene
  graph (0012).

## References

- `UI/MenuBar/MenuBarMenuController.swift`, `MenuBarMenuContent.swift`, `MenuBarMenuViews.swift`, `AppDelegate.setupMenuBar`
- Tests: `MenuBarMenuContentTests`, `MenuBarMenuControllerTests`, `MenuBarStatusTests`
