# Scroll Mode

> read_when: modifying scroll-area detection, selection validation, scroll commands, Electron/web behavior, or the
> highlight overlay

Key files:

- `Accessibility/AccessibilityScanner+Traversal.swift` — common scoped detection;
- `Features/Scroll/ScrollModeController.swift` — state and target lifecycle;
- `Features/Scroll/ScrollHighlightOverlay.swift` — selected-area highlight.

## State machine

```text
idle
  -> activate
selecting
  -> common .scrollAreas ScanRequest
  -> zero results: cancel
  -> one result: validating
  -> multiple results: hints, then validating
validating
  -> just-in-time PID + identity resolution
  -> stale/unsupported: cancel
  -> current frame: scrolling
scrolling
  -> event-tap scroll commands target validated midpoint
  -> revalidate every 2 seconds
  -> stale/app switch/exit: idle
```

`scrollTargetPoint` is nil in idle, selecting, and validating states. It becomes visible to
`EventTapManager.motionFrame(_:)` (display-clock scroll frames, ADR 0009) only after the common Accessibility runtime returns a freshly validated target frame.

## Detection

Scroll is a scope of the shared Accessibility scanner, not a separate AX implementation. A node is a scroll
candidate when it has:

- role `AXScrollArea`, `AXList`, `AXOutline`, `AXTable`, or `AXTextArea`;
- a vertical or horizontal scrollbar attribute;
- a page-scroll action; or
- for Electron/web fallback, a large group/generic element with at least 15 children.

Candidates must have a positioned frame of at least 50 × 50 points intersecting the captured desktop. If an
`AXWebArea` contains no more-specific candidate, the WebArea itself is used as fallback. Results are spatially
deduplicated, bounded to 50, ordered by visible area, and assigned the configured hint alphabet.

Traversal uses non-empty `AXVisibleChildren` before the full child list and does not truncate at child 50. Frameless
containers remain traversable.

## Selection ownership

The scan result contains a `TargetSnapshot` value, not a live AX handle. Selection:

1. dismisses hint UI and enters validating state;
2. requests `.validate` through `AccessibilityAccessing`;
3. recreates an application element for the recorded PID;
4. hit-tests and validates role, identifier when present, and expected frame;
5. publishes the validated midpoint and highlight only on success.

Deactivation cancels both scan and selection tasks. App switches exit Scroll Mode. A two-second timer repeats the
same live validation while scrolling and updates the target point if layout moves.

## Commands while scrolling

| Key | Action |
|-----|--------|
| `j` | continuous down |
| `k` | continuous up |
| `h` | continuous left |
| `l` | continuous right |
| `d` | half-page down burst |
| `u` | half-page up burst |
| `G` | bottom burst |
| `gg` within 0.5 s | top burst |
| Escape / Space / Enter | exit |

Configured scroll keys are also accepted (bound `scrollUp`/`scrollDown`/`scrollLeft`/`scrollRight` actions).
Keys are handled in `EventTapManager.handleScrollTargetKey` / `handleScrollJumpKey` / `scrollVectorForScrollMode`.

### Sign convention (inconsistent — Paket 08)

Wheel deltas go out as pixel-unit `CGEvent` scroll events at the validated midpoint.

| Input | `dy` / `dx` posted | Called |
|---|---|---|
| `k`, `u` burst (+500), `gg` (+50,000) | positive `dy` | "up" |
| `j`, `d` burst (−500), `G` (−50,000) | negative `dy` | "down" |
| `h` | `dx` +1 | "left" |
| `l` | `dx` −1 | "right" |
| action `.scrollUp` (default key `B`) | `dy` −1 | named "Scroll Up", same sign as `j` |
| action `.scrollDown` (default key `V`) | `dy` +1 | named "Scroll Down", same sign as `k` |

Settings → Keys (`KeyboardSettingsPage`) therefore lists `.scrollDown` under the label "Scroll Up" and vice versa, so the Settings label
matches the Scroll-Mode meaning while `MouseAction.label`, the menu bar and the README name the enum. Whether "up"
moves content up with natural scrolling on *and* off has not been verified live. The fix (one semantic direction
type, one translation point, keymap migration) is
[release-1.0/08](release-1.0/08-scroll-semantics-settings.md).

## Verification

`ScrollModeTargetValidationTests` deterministically proves that a single detected area does not publish a scroll
point before live validation and that stale resolution fails closed. Common scanner tests cover Scroll scope,
PID-bound value identity, visible descendants, and frameless traversal.

## Limitations

- Zero detected areas end the mode without user feedback (Hint shows a HUD; Scroll does not).
- Bursts are fixed pixel amounts, not page-relative.
- Secure Input can disable the global event tap.
- Electron heuristics can miss or over-identify poorly exposed containers.
- Multiple overlapping/nested areas are deduplicated and may not all receive hints.
- A synchronous validation call already in flight is not preemptible; cancellation still prevents its state commit.
