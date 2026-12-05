# Known issues

> read_when: triaging a bug report, deciding whether something is "by design" or "known broken", planning work.

Each entry names the cause in code (symbols, not line numbers, so they survive refactors). What is planned and in
which order: [roadmap](../roadmap.md). Found something not listed here? Open an issue.

## Affects daily use

| Issue | Cause | Plan |
|---|---|---|
| Accessibility grant stops working after every update | ad-hoc signature → designated requirement = cdhash (`scripts/release/package-release.sh`, `codesign --sign -`, [ADR 0004](../decisions/0004-ad-hoc-signing.md)) | [Distribution](../roadmap.md#distribution-and-updates) |
| Gatekeeper requires **Open Anyway**; no Hardened Runtime in the artifact | no Developer ID, no notarization; re-sign without `--options runtime` | [Distribution](../roadmap.md#distribution-and-updates) |
| No update channel; every build reports `1.0 (1)` | Sparkle not integrated; `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` fixed, nothing injected from the tag | [Distribution](../roadmap.md#distribution-and-updates) |
| Keys typed before the hint scan commits are lost | `routeHintMode` consumes; `HintModeController.handleChar` returns `false` while `matcher == nil` | [Hint feedback](../roadmap.md#hint-feedback-and-type-ahead) |
| No loading state; a stale validation closes Hint silently | `HintModeController` (empty and failed scans do show the HUD) | [Hint feedback](../roadmap.md#hint-feedback-and-type-ahead) |
| `AXEnhancedUserInterface` set on every app with Electron support on, never reset; can cost CPU in Chromium apps and confuse window managers | `SystemAccessibilityTransport.enableBrowserAccessibility` | [Hint feedback](../roadmap.md#hint-feedback-and-type-ahead) |
| Scroll direction naming: the `.scrollUp` action scrolls down; Settings → Keys swaps the labels to compensate | `scrollVector(for:)` vs `scrollVectorForScrollMode`; `KeyboardSettingsPage` | [Scroll semantics](../roadmap.md#scroll-direction-semantics) |
| Scroll jumps are pixel constants (±500, ±50,000) | `handleScrollJumpKey` | [Scroll semantics](../roadmap.md#scroll-direction-semantics) |
| Command layer must be held (no latch/toggle) | `EventTapManager.updateCommandLayer` follows held flags | [Accessibility](../roadmap.md#accessibility-of-mouseless-itself) |
| Overlays ignore Reduce Motion / Transparency, Increase Contrast, Differentiate Without Color | no `accessibilityDisplayShould…` reads; "Overlay Animations" only affects the Scroll Mode highlight | [Accessibility](../roadmap.md#accessibility-of-mouseless-itself) |
| Right ⌥ + a bound letter acts instead of typing that letter's ⌥-character | by design of exact, side-aware activation ([ADR 0008](../decisions/0008-activation-model.md)); type those with the left ⌥ | by design |
| Grid, cell selected: movement keys (`H J K L`) nudge the pointer instead of selecting sub-positions | `Space` / `Return` click at the nudged pointer since the Grid overlay rework | open |
| Scroll Mode with zero areas ends silently | no `FeedbackHUD` call, unlike Hint | open |

## Performance and internals

| Issue | Cause | Plan |
|---|---|---|
| With VIM opted in, typing latency is still coupled to the main thread | VIM keeps the main-hosted tap ([ADR 0011](../decisions/0011-event-tap-thread.md)) | [Hygiene](../roadmap.md#code-hygiene-and-swift-6) (pure VIM core) |
| Settings page switch takes 40–120 ms on first build (target < 16 ms) | AppKit-backed controls cost 2–8 ms each to build; options in [settings-performance.md](settings-performance.md) | open decision ([ADR 0012](../decisions/0012-settings-and-menu-bar-design.md)) |
| AX notifications are delayed while Mouseless's own UI runs a tracking loop | `SystemAccessibilityObserver` adds its run-loop source in `.defaultMode` only | open |
| VIM picker names and the Action palette's own strings are English only | `VIMTypes.displayName`, `ActionOverlayView` not in the String Catalog | open |
| Magic key codes (`0x35`, `0x33`, `0x31`, `0x24` …) across routing, Grid, Hint, Scroll | no shared `KeyCode` type | [Hygiene](../roadmap.md#code-hygiene-and-swift-6) |
| Settings spread over `@AppStorage`, JSON blobs and notifications; `UserSettings.shared` / `MouseController.shared` read despite DI | [ADR 0007](../decisions/0007-settings-persistence.md) | [Hygiene](../roadmap.md#code-hygiene-and-swift-6) |
| Swift 5 language mode; Swift 6 complete checking fails in `App/AccessibilityManager.swift` and some test conformances | migration not done | [Hygiene](../roadmap.md#code-hygiene-and-swift-6) |
| `EventTapMainRelay` is `@unchecked Sendable` with a `@MainActor weak var` | pattern kept from the invalidation relay | [Hygiene](../roadmap.md#code-hygiene-and-swift-6) |
| VIM exit block copied four times in `EventTapManager+Modes`; unreachable `DispatchQueue.main.sync` branch in `HintModeController.deactivate` | main-side glue predates the router | [Hygiene](../roadmap.md#code-hygiene-and-swift-6) |

## VIM (experimental)

Default off ([ADR 0005](../decisions/0005-vim-experimental-default-off.md)). Some leader actions run through both the
delegate and the returned effect, so they can fire twice; that blocks VIM leaving preview.

## Platform limits

- **Secure Input** (password fields, some terminals) blocks all keyboard interception. Mouseless cannot and must not
  bypass it; tap-to-hint ignores taps while it is on.
- **Electron/Chromium apps** expose incomplete trees until their accessibility mode is switched on
  ([electron-accessibility.md](../architecture/electron-accessibility.md)).
- **Mac App Store:** impossible, the sandbox rules out the Accessibility API ([ADR 0001](../decisions/0001-app-sandbox-off.md)).
