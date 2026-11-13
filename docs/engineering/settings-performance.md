# Settings and menu bar performance

> read_when: changing the Settings window, the menu bar menu, `SettingsStore`, or measuring UI build times

Design and reasons: [ADR 0012](../decisions/0012-settings-and-menu-bar-design.md).

## Method

`SettingsUIPerformanceTests` (opt-in), Release build, offscreen borderless window, median of 10–30 samples:

```bash
TEST_RUNNER_MOUSELESS_PERFORMANCE_AUDIT=1 TEST_RUNNER_MOUSELESS_UI_PERF_OUT=/tmp/ui-perf.txt \
  xcodebuild test -scheme mouseless -configuration Release -enableCodeCoverage NO -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO ENABLE_TESTABILITY=YES -only-testing:mouselessTests/SettingsUIPerformanceTests
```

- *build + layout*: create the hosting view, `layoutSubtreeIfNeeded` — SwiftUI graph + AppKit layout.
- *first frame*: plus one full CPU render (`cacheDisplay`). The CPU render overstates what the window server does on
  the GPU; treat it as an upper bound.
- In the app: signposts `Menu Open` (items built → `menuWillOpen`) / `Settings Open` (open → `viewDidAppear`) and
  `Settings Section` events,
  subsystem `com.phil.mouseless`, category `UI` (Instruments → os_signpost). With debug logging on, the same
  durations are logged.

The "before" column is `789b65e` measured with the same harness (old API swapped in). Machine: the owner's Apple
Silicon Mac, 2026-11-07; runs vary by about ±20 %.

## Results

| Measurement | Before | After | Target |
|---|---|---|---|
| Popover build + layout | 6.6 ms (clipped 300×273 view) | 11–13 ms | — |
| Popover first frame (incl. CPU render) | 8.6 ms | 26–29 ms | < 50 ms ✔ |
| Settings build + layout | 240 ms | 66–81 ms | — |
| Settings first frame | 304 ms | 97–114 ms | < 150 ms ✔ |
| One setting changed (slider), update + layout | 28 ms (whole tab) | 12–13 ms | — |
| Section switch, update + layout | n/a (TabView) | 48–120 ms, median 52–66 | < 16 ms ✘ |

The popover rows above are history: since [ADR 0013](../decisions/0013-menu-bar-native-menu.md) the menu bar shows a
native `NSMenu`, measured by `SettingsUIPerformanceTests.testMenuBuild` (`menu_build`: entries → items + SwiftUI rows
sized to fit). The popover had got slower because it drew more (status card, key caps with shadows), but it stayed
well under 50 ms. The old number belongs to a view that was cut off.

Per-control build cost (probe, Release): text 0.2 ms, plain button 0.5 ms, bordered button 0.9 ms, switch 2.3 ms,
slider 3.8 ms, pop-up picker 7.7 ms. A page's build time is roughly the sum of its controls; Keys (19 recorders) and
VIM (sliders, pickers, lists) are the slowest. Recorder buttons are drawn in SwiftUI (`KeyRecorderButtonStyle`) for
that reason.

## Section switch: open decision

16 ms per first visit is not reachable with native AppKit-backed controls. Options:

1. **Accept** (current): pages build on demand in 40–120 ms, everything is released on switch. Simple, native.
2. **Pre-build in idle time** after the window opens, one page per run-loop turn: later switches cost only a visibility
   change, but the first second after opening has 40–120-ms main-thread slices (hitches if the user scrolls), and all
   pages stay in memory while the window is open. A first try with an LRU cache of visited pages in a `ZStack` made
   cold switches *slower* (hidden pages were laid out and re-rendered too); a real solution needs hidden pages taken
   out of layout.
3. **Custom-drawn controls**: fast, but loses the native look, keyboard behavior and VoiceOver semantics of switches,
   sliders and menus.

## Rules that keep it fast

- Views read `SettingsStore` (`@Environment`), not `UserSettings`; read only what you display.
- Nothing for Settings or the menu bar menu exists while they are closed: no observers, no timers. The pointer preview's
  `TimelineView` runs only during its one-second replay.
- Key labels come from `KeyboardLayout.label(for:)`, cached per layout snapshot.
- Search is a filter over a static list; no indexing, no async.
