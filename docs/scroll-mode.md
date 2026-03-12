# Scroll Mode

**Read when:** modifying scroll area detection, adding scroll commands, debugging Electron/web scroll issues, or working on the highlight overlay.

Key files: `ScrollMode/ScrollModeController.swift` (263 LOC), `ScrollMode/ScrollAreaScanner.swift` (442 LOC), `ScrollMode/ScrollHighlightOverlay.swift`.

---

## State Machine

```
inactive
    │
    activate() ──→ selecting
                        │
                        ├── scan complete → show ScrollHighlightOverlay with hint labels
                        ├── hint char typed → handleChar() → match? → scrolling(point, ...)
                        ├── backspace → handleBackspace() → remove last char
                        └── ESC / Space / Enter → deactivate → inactive
                              │
                              ▼
                           scrolling(point, overlayWindow, scanner)
                              │
                              ├── j/k/h/l → continuous scroll via tick() (scrollVectors)
                              ├── d/u → half-page burst (scrollBurstAt)
                              ├── G (shift) → scroll to bottom (burst dy: -50000)
                              ├── gg (two g within 0.5s) → scroll to top (burst dy: +50000)
                              └── ESC / Space / Enter → deactivate → inactive
```

`scrollTargetPoint` (non-nil in `.scrolling`) is what `EventTapManager.tick()` reads to target scroll events at the correct location.

---

## Multi-Layer Scroll Area Detection

`ScrollAreaScanner.scanScrollAreas()` tries three detection strategies in order:

### 1. Native Scroll Views
Walks the AX tree looking for elements with role `AXScrollArea` or `AXWebArea`. These are reliable for native AppKit/UIKit apps.

### 2. Electron / WebView
Electron apps host a `WKWebView` or `NSView` subclass that doesn't expose `AXScrollArea`. The scanner looks for `AXGroup` / `AXStaticText` containers with a large bounding box as a proxy.

See `docs/electron-accessibility.md` for background.

### 3. Heuristic Fallback
If neither strategy finds scroll areas, the scanner falls back to heuristic detection: large views with non-trivial content height, ranked by visible area.

See `docs/experimental-heuristics.md` for the ranking algorithm.

### Ranking
Detected areas are ranked by visible area size. The top candidates are assigned hint labels and shown in `ScrollHighlightOverlay`.

---

## Scroll Commands (in `.scrolling` state)

| Key | Action |
|-----|--------|
| `j` (0x26) | Scroll down (continuous) |
| `k` (0x28) | Scroll up (continuous) |
| `h` (0x04) | Scroll left (continuous) |
| `l` (0x25) | Scroll right (continuous) |
| `d` (0x02) | Half-page down burst |
| `u` (0x20) | Half-page up burst |
| `G` (shift+g, 0x05) | Scroll to bottom |
| `gg` (g twice within 0.5 s) | Scroll to top |
| ESC / Space / Enter | Exit scroll mode |

Configured scroll keys (via `UserSettings`) are also accepted.

**Note on scroll direction:** macOS natural scrolling — negative `wheelDeltaY` = content scrolls up (viewport moves down to reveal later content). Signs are inverted vs intuition; see `EventTapManager` scroll handling.

---

## Known Limitations

- **Secure Input:** CGEventTap is disabled when a password field is focused. Scroll mode can't be triggered.
- **Nested scroll areas:** Only top-ranked areas are shown as hints. Nested scrollers (e.g. a sidebar inside a main scroll view) may not all be surfaced.
- **Electron apps:** Heuristic detection may miss some scrollable areas or include non-scrollable ones. See `docs/electron-accessibility.md`.
- **App switch during scroll mode:** `setupAppSwitchObserver()` in `ScrollModeController` exits scroll mode when the frontmost app changes, since the scanned areas no longer apply.
