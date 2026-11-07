# Known issues and roadmap

> read_when: planning work, triaging a bug report, deciding whether something is "by design" or "known broken".

Verified against `f284bae` (2026-11-01). Each line names the cause in code and the work package that owns the fix.
Package details (German, with acceptance criteria): [docs/release-1.0/](../release-1.0/README.md). Evidence lines are
the review's (`7c4466e`) unless stated; symbols are given so they survive refactors.

## P0 — blocks 1.0

| Issue | Cause | Package |
|---|---|---|
| Accessibility grant stops working after every update | ad-hoc signature → designated requirement = cdhash (`scripts/release/package-release.sh`, `codesign --sign -`) | [01](../release-1.0/01-distribution-signing-updates.md) |
| No notarization, no Hardened Runtime in the artifact, Gatekeeper "Open Anyway" required | no Developer ID; re-sign without `--options runtime` | 01 |
| No update channel; every build reports `1.0 (1)` | Sparkle not integrated; `MARKETING_VERSION`/`CURRENT_PROJECT_VERSION` fixed, nothing injected from the tag | 01 |
| Bundle id `com.phil.mouseless`, product `mouseless.app` not final | changing later resets TCC and all defaults | 01 |

Fixed by Paket [06](../release-1.0/06-event-tap-threading.md) ([ADR 0011](../decisions/0011-event-tap-thread.md)):
keyboard decision on its own tap thread (p99 0.009 ms with main blocked, was ≈ 95 ms); mouse in a listen-only tap;
coalesced preparation invalidation; timeout vs. user-input disable told apart. Remaining: manual checklist in Paket 06.

Fixed by Paket [11](../release-1.0/11-ci-and-docs.md) CI part ([ADR 0010](../decisions/0010-ci-gate-and-test-hermeticity.md)):
CI is a gate (`bin/gate`, pinned tools, no `continue-on-error`), Release build + weekly TSan/ASan, deterministic tests
(inert test host, private defaults suite, no desktop state in gate tests). Remaining: verify red/green on the real
runner (testing guide § CI acceptance), set branch protection, pinned Xcode must exist on the `xcode-27` runner image.

Fixed by Paket 04 (merged in `f284bae`): debug overlay default off + migration, F/G/S default bindings, relaunch-free
permission flow, setup guide with practice step, placeholder app icon, feedback HUD for empty/failed hint scans,
menu-bar status as symbol + text, no `fatalError` in product code, string catalog (en/de) for setup/menu/HUD.
Still open from 04: final icon design; manual verification of real TCC grant → start ≤ 2 s; cheat-sheet on long
modifier hold.

Fixed by Paket [05](../release-1.0/05-cursor-motion-engine.md) (same branch, [ADR 0009](../decisions/0009-pointer-geometry-and-motion.md)):
time-based pointer model with acceleration ramp and ⇧ precision, normalized diagonals, display-link clock (idle = no
wakeups), `mouseMoved` instead of warp, one click engine with explicit click state and a shared 20-ms hover lead,
scroll on the same clock, settings snapshot per hold. Remaining: the manual checklist in Paket 05 (hover in Safari,
Finder tooltip, 120-Hz feel).

Fixed by Paket [03](../release-1.0/03-multi-monitor-coordinates.md) (branch `claude/pointer-multimonitor-motion-59cc72`):
typed coordinate spaces (`GlobalPoint`/`AppKitPoint`), clamping and edge transitions in global space
(`DisplayGeometry`), Grid on the display under the cursor with local cells, per-display Hint/Scroll overlay windows,
mode cancellation on display changes. Remaining: the manual multi-display checklist in Paket 03.

Fixed by Paket [02](../release-1.0/02-activation-defaults-input-conflicts.md) (branch
`claude/activation-input-conflicts-be8145`, [ADR 0008](../decisions/0008-activation-model.md)): exact, side-aware
activation (default right ⌥) — `⌥E`/`⌥L`/`⌥5`/`⌥Space`, dead keys, `⌘⌥I`, `⌃⌥←` pass; tap-to-hint; key-up pairing;
several keys per action with conflict confirmation and reset; layout-aware labels with live layout switching;
settings migration v2 with a one-time notice. Remaining: live verification checklist in Paket 02; right-⌥ characters
of *bound* keys are taken by design (left ⌥ types them).

## P1

| Issue | Cause | Package |
|---|---|---|
| With VIM opted in, typing latency is still coupled to the main thread | VIM keeps the main-hosted tap ([ADR 0011](../decisions/0011-event-tap-thread.md) § 11) | [10](../release-1.0/10-codebase-hygiene-swift6.md) (pure VIM core) |
| Keys typed before the hint scan commits are lost | `routeHintMode` consumes; `handleChar` returns false while `matcher == nil` | [07](../release-1.0/07-hint-feedback-typeahead.md) |
| No loading state; stale validation closes Hint silently | `HintModeController` (empty/failure have HUD since 04) | 07 |
| `AXEnhancedUserInterface` set on every Electron-enabled app, never reset | `SystemAccessibilityTransport.enableBrowserAccessibility` | 07 |
| No scan of Dock, menu-bar extras, Notification Center | scans the frontmost app only | 07 (V1.1) |
| Scroll sign convention contradicts itself; Settings swaps labels | `scrollVector(for:)` vs `scrollVectorForScrollMode`; `KeyboardSettingsPage` | [08](../release-1.0/08-scroll-semantics-settings.md) |
| Scroll bursts are pixel magic numbers (±500, ±50,000) | `handleScrollJumpKey` | 08 |
| Command layer must be held (no latch/toggle); no Sticky Keys story (tap only opens hints) | `EventTapManager.updateCommandLayer` follows held flags | [09](../release-1.0/09-accessibility.md) |
| Reduce Motion / Transparency, Increase Contrast, Differentiate Without Color ignored in overlays | no `accessibilityDisplayShould…` reads | 09 |
| Settings page switch takes 40–120 ms on first build (target < 16 ms) | AppKit-backed controls cost 2–8 ms each to build; options in [settings-performance.md](settings-performance.md) | open decision (ADR 0012) |
| "Overlay Animations" only ever affected the Scroll Mode highlight; now named for that on Settings → Scrolling | `ScrollModeController` is the only reader of `animationsEnabled` | 09 (Reduce Motion for all overlays) |
| VIM picker names and the Action Palette's own strings are English only | `VIMTypes.displayName`, `ActionOverlayView` not in the String Catalog | 10 |

## P2 — hygiene (Paket [10](../release-1.0/10-codebase-hygiene-swift6.md), after 02–08)

- Dead code: `Core/KeyBindings.swift` (+ `KeyBindingsTests`, `ActionTests`), `HintMode/KnownElectronApps.swift`
  (no references), `ContentView.swift` + `Item.swift` (SwiftData template, still linked),
  `HintModeController.handleKey`, tracked `default.profraw`. (`UserSettings.keyCodeToString` removed in Paket 02.)
- Magic key codes (`0x35`, `0x33`, `0x31`, `0x24`, `0x05` …) across routing, Grid, Hint, Scroll.
- VIM exit block copied four times in `EventTapManager+Modes`.
- `UserSettings`: `ObservableObject` + `@AppStorage` + JSON + notifications ([ADR 0007](../decisions/0007-settings-persistence.md));
  `UserSettings.shared` / `MouseController.shared` used despite DI.
- Swift 5 language mode; per the earlier audits, Swift 6 complete checking fails in `Core/AccessibilityManager.swift`
  and some test conformances (not re-run for these docs).
- German comments/strings in code (`MouseController`, `UserSettings`).
- `EventTapMainRelay` is `@unchecked Sendable` with a `@MainActor weak var` (pattern kept from the invalidation relay).
- `EventTapManager` mode functions are main-side glue around a router that decides first; the four VIM exit blocks and
  the `EventTapMasks` mouse branch in the main path (tests, VIM hosting) are candidates for cleanup.
- `DispatchQueue.main.sync` branch in `HintModeController.deactivate` (unreachable, deadlock pattern).

## Found while writing these docs (2026-11-01, code-read, not live-verified)

- **Grid right-click modifier is dead with default settings.** `gridModeDidSelectPosition` / `gridModeDidClick`
  prefer `modeClickConfig.gridMode[0x31]`, which `ModeClickConfig.default` sets, so `GridClickAction.rightClick`
  (⇧ by default) never reaches the fallback.
- **Grid cell-selected state:** movement-bound keys (`Y U I O`) nudge the pointer instead of selecting their
  sub-positions, and `Space`/`Return` then click the cell center, discarding the nudge.
- **AX observer delivery in `.defaultMode` only.** `SystemAccessibilityObserver` adds its run-loop source to the main
  run loop in `.defaultMode`; notifications are delayed while Mouseless's own UI runs a tracking loop.
- **Scroll Mode with zero areas ends silently** (no FeedbackHUD, unlike Hint).
- **Logging inside `SettingsMigration` crashed launch** (recursive `dispatch_once`: `Logger` reads
  `UserSettings.shared` during its own init) whenever v1 added bindings. Fixed in Paket 02 — migrations never log.
- **Paket-02 docs claim `⌥L` was hijacked** — `L` is unbound by default, so only bound keys (`E`, `U`, `I`, `Space`,
  `Q`, `A`, `F`, `G`, `S`, `B`, `V`, `Y`, `O`) were affected under the old ⌥ default.
- **Xcode resources:** `README.md`, `ARCHITECTURE.md`, `IMPLEMENTATION.md` are copied into the app bundle
  (`project.pbxproj` Resources phase). Pointless in the product; also why `IMPLEMENTATION.md` cannot simply be deleted.
- **Historical docs** under `docs/release-1.0/` link the pre-move location of `OnboardingWindow.swift`
  directly under `mouseless/UI/` (now in `UI/Onboarding/`).

## VIM (V2)

Experimental, default off ([ADR 0005](../decisions/0005-vim-experimental-default-off.md)). COR-01 — duplicate
effects via delegate + returned result — is the release blocker for VIM itself.

## Not planned

- Mac App Store (needs sandbox → AX impossible, [ADR 0001](../decisions/0001-app-sandbox-off.md)).
- Bypassing Secure Input.
