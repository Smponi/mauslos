# ActionMode

Spotlight/Raycast-style command palette for keyboard-driven UI interaction.

## Overview

ActionMode scans **all** actionable elements concurrently:
- Visible UI hints (buttons, links, controls)
- Complete menu bar hierarchy

```
┌─────────────────────────────────────────────────────────────────┐
│                        ActionMode Flow                          │
└─────────────────────────────────────────────────────────────────┘

  ┌──────────────┐          ┌──────────────────┐
  │ Leader + a   │          │ Mod + Key        │
  │ (VIM mode)   │          │ (standalone)     │
  └──────┬───────┘          └────────┬─────────┘
         │                           │
         └───────────┬───────────────┘
                     ▼
           ┌─────────────────┐
           │    Activate     │
           │  ActionMode     │
           └────────┬────────┘
                    │
    ┌───────────────┼───────────────┐
    ▼               ▼               ▼
┌────────┐    ┌──────────┐    ┌──────────┐
│ Show   │    │  Scan    │    │  Scan    │
│ Overlay│    │  Hints   │    │  Menus   │
│ (load) │    │ (async)  │    │ (async)  │
└────────┘    └────┬─────┘    └────┬─────┘
                   │               │
                   └───────┬───────┘
                           ▼
                  ┌────────────────┐
                  │ FuzzyMatcher   │
                  │ (index items)  │
                  └───────┬────────┘
                          ▼
              ┌───────────────────────┐
              │   User Types Query    │◄──────┐
              └───────────┬───────────┘       │
                          ▼                   │
              ┌───────────────────────┐       │
              │  Filter + Rank        │       │
              │  (debounced 30ms)     │       │
              └───────────┬───────────┘       │
                          ▼                   │
              ┌───────────────────────┐       │
              │  Update Results List  │───────┘
              └───────────┬───────────┘
                          │
            ┌─────────────┼─────────────┐
            ▼             ▼             ▼
       ┌─────────┐  ┌──────────┐  ┌──────────┐
       │ ↑/↓/Tab │  │  Enter   │  │  Escape  │
       │ Navigate│  │ Execute  │  │  Cancel  │
       └─────────┘  └────┬─────┘  └──────────┘
                         ▼
                ┌────────────────┐
                │ AXPress action │
                │ on element     │
                └────────────────┘
```

## Architecture

```
┌─────────────────────────────────────────────────────────────┐
│                    ActionModeController                      │
│  (@Observable - drives SwiftUI binding)                     │
├─────────────────────────────────────────────────────────────┤
│  State:                                                     │
│  - query: String           - isLoading: Bool                │
│  - items: [ActionItem]     - selectedIndex: Int             │
│  - filteredItems: [FuzzyMatch]                              │
├─────────────────────────────────────────────────────────────┤
│  Owns:                                                      │
│  ┌─────────────────┐  ┌──────────────┐  ┌────────────────┐ │
│  │  ActionScanner  │  │ FuzzyMatcher │  │ OverlayWindows │ │
│  │  (actor)        │  │              │  │                │ │
│  └────────┬────────┘  └──────────────┘  └────────────────┘ │
│           │                                                 │
│  ┌────────┴─────────────────────────────────────┐          │
│  │ ConcurrentAccessibilityScanner (hint scan)   │          │
│  └──────────────────────────────────────────────┘          │
└─────────────────────────────────────────────────────────────┘
```

## File Structure

```
ActionMode/
├── ActionMode.md              # This documentation
├── ActionItem.swift           # Data models (ActionItem, FuzzyMatch)
├── ActionScanner.swift        # Concurrent AX scanner (actor)
├── FuzzyMatcher.swift         # fzf-style fuzzy search
├── ActionModeController.swift # State machine + lifecycle
├── ActionOverlayWindow.swift  # NSWindow host (can become key)
└── ActionOverlayView.swift    # SwiftUI overlay UI
```

## Data Models

### ActionItem
```swift
struct ActionItem {
    let element: AXUIElement    // Target for AXPress
    let title: String           // Display name (hint code or menu title)
    let description: String?    // What it does
    let breadcrumb: [String]    // Menu path: ["Edit", "Find"]
    let source: ActionSource    // .hint or .menu
    let frame: CGRect?          // Screen position (hints only)
    let shortcut: String?       // Keyboard shortcut (menus only)
}
```

### FuzzyMatch
```swift
struct FuzzyMatch {
    let item: ActionItem
    let score: Int
    let matchedIndices: [Int]            // For title highlight
    let matchedDescriptionIndices: [Int] // For description highlight
}
```

## Scanning

**Menu Bar Scanning:**
- Recursive traversal: `AXMenuBar` → `AXMenuBarItem` → `AXMenu` → `AXMenuItem`
- Extracts: title, description, keyboard shortcut, breadcrumb path
- Filters: disabled items, separators
- Caches per app bundle ID (5s TTL, max 10 entries)

**Hint Scanning:**
- Reuses `ConcurrentAccessibilityScanner` from HintMode
- Scans visible clickable elements on screen
- Returns frame positions for overlay display

## Fuzzy Matching (fzf-style)

Scoring algorithm:
- +20 prefix match (start of string)
- +15 consecutive character match
- +10 word boundary match (after space/dash/underscore)
- +5 base per matched character
- -1 gap penalty between matches
- +bonus shorter targets (prefer exact matches)

Searches: title → description → breadcrumb (picks best score)

## Keyboard Shortcuts

| Key | Action |
|-----|--------|
| `↑` / `↓` | Navigate results |
| `Tab` | Next result |
| `Enter` | Execute selected (click) |
| `Shift+Enter` | Right-click (context menu) |
| `Escape` | Cancel |
| `Cmd+A` | Clear query |
| `Cmd+V` | Paste |
| `Cmd+Backspace` | Clear query |

## Settings

| Setting | Description |
|---------|-------------|
| `actionModeShowHintLabels` | Show hint labels on screen during ActionMode |
| `actionModeIncludeMenuBar` | Include menu bar items in results |
| `actionModeIncludeSystemMenu` | Include Apple menu items (requires menuBar enabled) |
| `hintLabelScale` | Scale factor for hint labels (0.6–1.2, default 0.85). Live preview in Settings. |

## Performance

> Full details: `docs/action-mode-performance.md`

**Runtime safeguards:**
- Overlay shows immediately (loading state)
- Scanning runs async (non-blocking)
- Menu cache reduces repeated scans (5s TTL)
- Query filtering debounced (30ms)
- Results capped at 100 items
- Cache eviction prevents memory growth (max 10 apps)

**Per-keystroke optimizations:**
- `HintOverlayWindow` uses `@Observable` state — single NSHostingView, no view tree rebuild
- `FuzzyMatcher` uses `[Character]` arrays with O(1) indexing (not String.distance O(n))
- `FuzzyMatcher` pre-computes lowercased title/desc/breadcrumb at `setItems()` time
- `ActionOverlayView` highlights via single linear walk O(n), not O(n×k) offsetBy
- `ActionModeController` caches lowercased hint codes as parallel array

## Integration with EventTapManager

ActionMode receives keyboard events through `EventTapManager`:
1. Special keys (Esc, Enter, arrows) → `handleKeyCode()`
2. Character keys → `appendToQuery()`
3. Modifier combos (Cmd+A, etc.) → custom handlers

VIM mode bypassed when ActionMode active to allow text input.
