# AGENTS.md

Canonical guide for coding agents (Codex, Claude Code, …) in this repo; `CLAUDE.md` only imports it. Humans: the same
facts in prose are in [CONTRIBUTING.md](CONTRIBUTING.md) and [ARCHITECTURE.md](ARCHITECTURE.md).
Style: telegraph. Every claim here is checked against code; if you find drift, fix this file in the same change.

## What this is

**Mauslos** — native macOS menu-bar app (`LSUIElement`), keyboard replaces mouse. Modes: **Hint** (labels on
clickable AX elements), **Grid** (2-key screen grid), **Action** (searchable palette of on-screen controls + menu
items), **Scroll** (pick scroll area, drive it with keys), plus experimental **VIM** (default off). AppKit + SwiftUI,
macOS 26+ (Liquid Glass). Status: pre-1.0; open work in the [roadmap](docs/roadmap.md).

Three system seams: `CGEventTap` (global keyboard in), `CGEvent` posting (mouse out), `AXUIElement` IPC (read
other apps' UI). Everything else is UI and state.

## Build / test / lint — the gate

```bash
bin/gate                     # THE gate = exactly what CI runs: tools lint format docs shell actions test release
bin/gate lint format         # single steps (also: docs shell actions test release tsan asan)
bin/install-tools            # pinned SwiftLint/SwiftFormat/shellcheck/actionlint → .tools/bin (checksummed, no global install)
xcodebuild test -scheme mauslos -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO \
  -only-testing:mauslosTests/SomeTestClass/testMethod      # single test
swiftformat .                # fix formatting
```

- Before handoff/push: `bin/gate` green. Nothing else counts as green ([ADR 0010](docs/decisions/0010-ci-gate-and-test-hermeticity.md)).
- Tool versions: `tools/versions.env` (one source). Gate fails on other SwiftLint/SwiftFormat versions → `bin/install-tools`.
- Test host is inert (`LaunchContext` → `TestHostApp`: no AppDelegate/runtime/tap/menu bar/setup window) and uses a
  private defaults suite (`UserDefaults.mauslos`); an installed Mauslos may run meanwhile.
- Gate tests are hermetic: no real focus, displays, app switches, general pasteboard, timing budgets — rules + flake
  procedure in the [testing guide](docs/engineering/testing.md). Real-focus checks: opt-in
  `ActionPanelFocusIntegrationTests`. Other opt-in measurement/snapshot/real-app tests: env vars, same guide.
- Tests run serially (scheme `parallelizable = NO`).
- Xcode project uses file-system-synchronized groups: new files under `mauslos/` or `mauslosTests/` join the
  target automatically; no `project.pbxproj` edit.

### CI reality

- `.github/workflows/ci.yml` is a real gate: Linux job `bin/gate docs shell actions` and macOS job
  `bin/gate tools lint format` in parallel, then macOS `bin/gate tools test release` (Debug tests + Release build).
  No `continue-on-error`; job summary shows real test counts/failures; xcresult + logs uploaded on failure.
- `sanitizers.yml`: `bin/gate tsan` / `asan` weekly + `workflow_dispatch`. `release.yml` (tag `v*` only): job `build` (`bin/gate`, unsigned package, no secrets) → job `publish` in environment `release` (approval; Developer ID, notarization, Sparkle key, attestation, immutable release) → job `homebrew` (tap). `-rc.N` tags → pre-release. Actions pinned by SHA.
- Runner image `xcode-27` (macOS 27, Apple Silicon; label follows the Xcode major, not macOS), Xcode pinned (`bin/select-xcode`, fails if missing), `CODE_SIGNING_ALLOWED=NO`.
- CI results: `gh run list/view` when `gh` is logged in. Don't claim CI state you have not seen; run `bin/gate`
  locally. Branch protection (required checks) is set by the owner: testing guide § CI.

## Toolchain facts (pbxproj)

- `SWIFT_VERSION = 5.0` — **Swift 5 language mode, not Swift 6.**
- App target: `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, `SWIFT_APPROACHABLE_CONCURRENCY = YES` → every
  unannotated type/function in `mauslos/` is MainActor-isolated. Off-main code must say `nonisolated` or be an
  actor. Test target has no default isolation.
- `MACOSX_DEPLOYMENT_TARGET = 26.0`, `ENABLE_APP_SANDBOX = NO`, `ENABLE_HARDENED_RUNTIME = YES` (releases:
  set again by `scripts/release/sign-release.sh`, [ADR 0015](docs/decisions/0015-developer-id-notarization.md)).
- Signing: no team in the project; `Configs/Signing.xcconfig` (project-level base config) signs ad hoc, an optional
  git-ignored `Configs/Local.xcconfig` sets a personal team. Gate/CI build with `CODE_SIGNING_ALLOWED=NO`. Releases: Developer ID
  team `B8Q6RF7J4S` + notarization, only in the release workflow; never change the team (every user's TCC grant).
- Bundle id `com.smponi.mauslos`, product `Mauslos.app` (`PRODUCT_NAME = Mauslos`, module stays `mauslos` →
  `@testable import mauslos`). Project says `1.0 (1)`; releases inject tag + commit count
  (`scripts/release/package-release.sh`).
- `Resources/Localizable.xcstrings` (en + de) covers setup guide, menu bar, HUD, Settings; VIM picker names and the
  Action palette's own strings are English only.
- One third-party dependency: **Sparkle 2** (SPM, exact pin; `Package.resolved` tracked; tools pinned in
  `tools/versions.env`), [ADR 0014](docs/decisions/0014-sparkle-updates.md). No SwiftData, no own networking code;
  Sparkle's update check is the only network traffic. Feed + public key: `Configs/Updates.xcconfig` → Info.plist.

## Event flow (one key press)

```
Tap thread com.smponi.mauslos.event-tap (own CFRunLoop, .userInteractive)            ADR 0011, docs/engineering/input-pipeline.md
  keyboard CGEventTap (.cgSessionEventTap, .headInsertEventTap, .defaultTap; keys + flags only)
  → EventTapContext → KeyInput (from CGEvent fields) → InputRoutingCore (Mutex<InputRouter>)   Input/
     0. tapDisabledByTimeout/UserInput → re-enable; timeout also ends the interaction; pass
     1. key-up / auto-repeat of a key-down the command layer consumed → consume
     1b. click echo armed (after a Grid click): Space inside the double-click interval → consume + `.clickEcho`;
         any other key-down → `.clickEchoEnded`, continue
     2. flagsChanged completing an activation tap → hints on (pass) / off (consume)
     3. [VIM — only when opted in; then the taps run on the MAIN run loop instead, handleEvent]
     4. special mode: hint | grid | scroll consume keys (Esc etc. switch the router at once); action → pass
     5. command layer: entry rule opens, in-layer rule keeps (ADR 0008) → bound key-down → pair + consume
     6. final decision pass + key-down → PreparationActivity.record (same lock); burst opener → .invalidatePreparation
  → decision returned; effects (StampedEffect) appended to InputEffectQueue → one main hop per burst
  mouse CGEventTap (.listenOnly: scroll, buttons, drags) → noteMouse: cancel armed tap gesture (user events,
     timestamp-ordered); first event of a burst (shared with keys) → .invalidatePreparation (PreparationActivity);
     mode entry ends the burst in the router; events older than the entry never revoke it
Main: EventTapManager.drainInputEffects → apply FIFO (modes, controller keys, clicks, motion); main-initiated
  mode changes → withModeTransaction → router.adopt (generation check)
  → MouseController / InteractionSession post CGEvents (.cghidEventTap, tagged MauslosEventMarker)
```

Details + diagrams: [ARCHITECTURE.md](ARCHITECTURE.md).

## Module map

Paths relative to `mauslos/`; `mauslosTests/` mirrors the tree. ★ = read first. Layering and folder rationale:
[ARCHITECTURE.md § Project layout](ARCHITECTURE.md#15-project-layout).

| Area | File | Role |
|---|---|---|
| App | `App/MauslosApp.swift` | `@main MauslosMain`: `MauslosApp` (+ `AppDelegate`) or inert `TestHostApp` |
| | `App/LaunchContext.swift` | app vs test host (decided once); `UserDefaults.mauslos` = the only settings store |
| | ★ `App/AppDelegate.swift` | menu bar, permission observer, sleep observer, setup guide, owns `MauslosRuntime` |
| | ★ `App/MauslosRuntime.swift` | runtime state machine: transactional start, quiesce, drain, failed state |
| | `App/MauslosRuntimePresentation.swift` | debug overlay + VIM indicator while running |
| | `App/PermissionFlow.swift` | relaunch-free permission state machine (`PermissionStage`) |
| | `App/Notifications.swift` | `Notification.Name`s: settings changes, VIM state, `hintTargetSelected` |
| | `App/SettingsWindowManager.swift`, `App/LaunchAtLoginManager.swift` | settings window (built on open, frame + last page in `.mauslos`); `SMAppService` login item |
| | `App/SparkleAppUpdater.swift` | Sparkle wrapper (`AppUpdating`); only when the build has feed + key, never in test host |
| | `App/AccessibilityManager.swift` | `AXIsProcessTrusted`, prompts, Settings deep links, translocation check |
| Input | ★ `Input/InputRouter.swift`, `InputRoutingTypes.swift` | **pure** consume/pass state machine (mode, generation, pairing, tap gesture) on a `RoutingSnapshot`; effects as values |
| | ★ `Input/InputRoutingCore.swift` | `Mutex` boundary + `InputEffectQueue` (FIFO to main, one hop per burst) |
| | `Input/EventTapContext.swift`, `EventTapHost.swift`, `EventTapThread.swift` | C callbacks, tap pair (keyboard filter + mouse listen-only), `EventTapFactory` seam, tap thread |
| | `Input/InputPipelineInstrumentation.swift` | signposts: tap-callback interval, effect latency, slow-callback warning |
| | ★ `Input/ActivationModifiers.swift` | `ActivationModifierSet` (keys + `ModifierSide`), `ActivationMatchPolicy`, entry/in-layer rules |
| | `Input/ActivationGestureDetector.swift` | pure tap-vs-hold state machine; `KeyCodeSet` (allocation-free key pairing) |
| Engine | ★ `Engine/EventTapManager.swift` (+`Effects`, `+ModeKeys`, `+Hosting`, `+Routing`, `+Activation`, `+Modes`, `+Actions`, `+Delegates`) | main side: tap lifecycle, effect application, router sync, main-hosted path (VIM), mode entry/exit, delegate glue |
| | ★ `Engine/EventTapManager+Motion.swift` | display-clock motion loop: key vectors → models → pointer/scroll; precision ⇧; hover-then-click |
| | `Engine/EventTapManager+Displays.swift` | display-change observer: cancels an active mode on plug/unplug/resolution |
| Pointer | `Pointer/InteractionSession.swift` | **sole** owner of synthesized drag state (`SystemDragEventPoster`: click state 1 + deltas like hardware) |
| | `Pointer/MouseController.swift` | posts `mouseMoved`, clicks, scroll via `MouseEventPosting`; tracks last posted position |
| | `Pointer/PointerMotionModel.swift` | pure pt/s ramp + scroll px/s model (closed-form integral, frame-rate independent); `PointerSpeed` |
| | `Pointer/MouseEvents.swift` | `MouseClick` (the one click engine), `ClickPolicy`, synthetic event values, `SystemMouseEventPoster` |
| | `Pointer/FrameDriver.swift` | `FrameDriving`; `DisplayLinkFrameDriver` (`NSScreen.displayLink`, runs only while keys are held) |
| | `Pointer/MouseAction.swift` | `MouseAction`, `ModifierKey`, `MouseButton`, `ClickActionConfig`, `ModeClickConfig` |
| Geometry | ★ `Geometry/GlobalGeometry.swift` | `GlobalPoint`/`GlobalRect` (CG/AX, top-left) vs `AppKitPoint`/`AppKitRect` — the space is the type |
| | ★ `Geometry/DisplayGeometry.swift` | pure display snapshot: the **only** global↔AppKit conversion, clamp, edge-aware `step`, per-display rects |
| | `Geometry/ScreenGeometry.swift` | live `NSScreen` access: cached `current` snapshot (rebuilt on display change), display under cursor |
| Keyboard | `Keyboard/KeyMapEditor.swift`, `Keyboard/KeyBindingAdvisor.swift` | pure key-map edits (multi-key, conflicts, reset); binding warnings |
| | `Keyboard/KeyboardLayout.swift`, `Keyboard/KeyCodeHelper.swift` | injectable layout (UCKeyTranslate ± modifiers), live layout monitor, key labels |
| | `Keyboard/SystemKeyboardLayout.swift` | Grid's physical key rows + characters |
| Settings | ★ `Settings/UserSettings.swift` | `ObservableObject` settings singleton (`@AppStorage` + JSON blobs) |
| | `Settings/SettingsMigration.swift` | versioned one-time defaults migration (v1–v4; v4: Y U I O movement → H J K L), runs inside `UserSettings.init` — never log there |
| Accessibility | ★ `Accessibility/AccessibilityScanner.swift` (+`Traversal`, `+Menu`, `+TargetResolution`, `+Preparation`) | `actor` on custom serial executor; all AX IPC |
| | `Accessibility/AccessibilityTransport.swift` | transport protocol (test seam) |
| | `Accessibility/SystemAccessibilityTransport.swift` | real AX calls, batch reads, 0.1 s timeout per handle, Electron flags |
| | `Accessibility/OwnProcessAXRouting.swift` | own-PID AX calls → main (AppKit answers them in-process on the calling thread) |
| | `Accessibility/AXAttributePlan.swift` | per-operation attribute sets |
| | `Accessibility/AccessibilityScanModels.swift` | `ScanRequest`, `ScanSnapshot`, `TargetSnapshot`, `TargetOperation*` (values) |
| | `Accessibility/LatestScanCoordinator.swift` | MainActor latest-wins commit guard (PID + generation + cancel) |
| | `Accessibility/AccessibilityRuntime.swift` | shared scanner/observer/workspace; `ScanRequestFactory` (limits, 2 s deadline) |
| | `Accessibility/SystemAccessibilityObserver.swift`, `AccessibilityChange.swift` | AX notifications → value change signal |
| | `Accessibility/ChromiumRuntime.swift` | Chromium/Electron detection from the app bundle → scanner fast paths in web content |
| | `Accessibility/AccessibilityScanStream.swift`, `PreparedHintScan.swift` | streaming snapshots; prepared-hint ticket |
| | `Accessibility/AccessibilityScanInstrumentation.swift` | signposts + count-only logs |
| Features/Hint | ★ `Features/Hint/HintModeDelegate.swift` | `HintModeController` + `HintModeDelegate` |
| | `Features/Hint/HintPreparationController.swift`, `HintPreparationMonitor.swift` | idle pre-scan, coalesced 250 ms quiet period (`PreparationActivity`: tap input + AX content), epochs; monitor = app/wake/Space/screen only (keys come via the tap) |
| | `Features/Hint/HintPreparationChangeInbox.swift` | AX notification coalescing: content one hop per burst, context one hop per main turn (never swallowed) |
| | `Features/Hint/HintOverlayWindow.swift`, `HintOverlayDrawingView.swift`, `HintBadgeDrawing.swift` | AppKit/CoreText overlay (shared with Action) |
| | `Features/Hint/HintMatcher.swift`, `HintableElement.swift`, `HintLabel.swift` | prefix matching; UI value projection; SwiftUI label (Scroll + settings preview) |
| | `Features/Hint/HintActivationInstrumentation.swift` | activation signposts |
| Features/Grid | `Features/Grid/GridModeController.swift`, `GridTypes.swift` | column → cell → sub-cell state machine, geometry; `GridClickIntent`/`GridModifierRules`/`GridCommit`; 450 ms hesitation → intent strip |
| | `Features/Grid/GridOverlayWindow.swift`, `GridOverlayDrawingView.swift`, `GridKeycapDrawing.swift`, `GridIntentStripView.swift`, `GridOverlayModel.swift`, `GridLayoutCache.swift` | AppKit/CoreText overlay: progressive steps (column keycaps → lane → cell + dots), aim ring layer, intent strip; one accent (`systemOrange`); MainActor layout cache |
| | `Features/Grid/ClickEchoFeedback.swift`, `Engine/EventTapManager+ClickEcho.swift` | Grid commit click + click echo: cell folds into a ring, "␣ Double-click" countdown (`ClickEchoPresenting`) |
| Features/Action | `Features/Action/ActionModeController.swift` | palette lifecycle, streaming commit, execution |
| | `Features/Action/LatestActionSearchCoordinator.swift`, `ActionSearchWorker.swift`, `ActionSearchRanking.swift` | off-main fuzzy search |
| | `Features/Action/ActionOverlayWindow.swift`, `ActionOverlayView.swift`, `ActionSearchField.swift` | nonactivating `NSPanel`, native `NSTextField` |
| | `Features/Action/ActionScanner.swift`, `ActionItem.swift` | pure snapshot → item mapper; values. Contract: [docs/architecture/action-mode.md](docs/architecture/action-mode.md) |
| Features/Scroll | `Features/Scroll/ScrollModeController.swift`, `ScrollHighlightOverlay.swift` | area scan → validate → scroll; highlight |
| Features/Drag | `Engine/EventTapManager+Drag.swift`, `Features/Drag/DragGesture.swift` | keyboard drag: pick source → pick target (`DragPick`), pure `DragGesturePlayer` (hover, press, lift, eased path, dwell, release) on its own display clock; Toggle Drag; aborts return to the source |
| | `Features/Drag/DragFeedback.swift` | drag guidance: HUD line per step + pulsing ring on the picked source (`DragFeedbackPresenting`) |
| Features/VIM | `Features/VIM/VIMModeController.swift`, `VIMTypes.swift`, `VIMModeControlling.swift` | experimental state machine, config types |
| | `Features/VIM/SecureFocusMonitor.swift`, `SecureFocusStateStore.swift`, `SecureFocusObservationCallback.swift` | fail-closed secure-field detection |
| | `Features/VIM/VIMIndicatorWindow.swift`, `VIMIndicatorView.swift` | mode pill |
| UI | `UI/Onboarding/*` | setup guide: Welcome → Accessibility → Activation Keys → Practice → Done |
| | ★ `UI/MenuBar/MenuBarMenuController.swift`, `MenuBarMenuContent.swift`, `MenuBarMenuViews.swift` | status item `NSMenu`: entries as values → native items act, SwiftUI rows only display; built on open, updated while open, released on close (ADR 0013) |
| | `UI/MenuBar/MauslosStatusModel.swift`, `MenuBarStatus.swift`, `ActivationChangeNotice+Copy.swift` | `@Observable` status (runtime + `PermissionFlow`) for status item, menu, Settings; status = symbol + text; v2 notice copy + launch HUD |
| | `UI/Overlays/FeedbackHUD.swift` | non-modal HUD for 0 hints / scan failure (VoiceOver announcement) |
| | ★ `UI/Settings/SettingsStore.swift` | `@Observable` read/write facade over `UserSettings`; views observe only what they read; restore defaults |
| | `UI/Settings/SettingsRootView.swift`, `SettingsSection.swift`, `SettingsSearch.swift`, `SettingsComponents.swift` | sidebar (`NavigationSplitView`), page model, search over `SettingID`, page header/anchors |
| | `UI/Settings/Pages/*.swift`, `HintKeyboardPickerView.swift` | one file per page (General … VIM); previews reuse `HintBadgeDrawing`, `PointerMotionProfile` |
| | `UI/Keys/KeyRecorder.swift`, `KeyCaptureField.swift`, `ActivationShortcutRecorder.swift` | key-binding rows (conflict + reset dialogs); VIM leader capture; activation recorder |
| | `UI/UIInstrumentation.swift` | signposts `Popover Open` / `Settings Open` / `Settings Section` |
| | `UI/Overlays/StatusOverlay.swift` | debug overlay (default off) |
| Support | `Support/Logger.swift` | opt-in OSLog wrapper, `logDebug/Info/Warn/Error` |
| | `Support/Protocols/*.swift` | DI: `MouseControlling`, `SettingsProviding`, `HintModeControlling`, `OverlayPresenting` … |

Tests: `mauslosTests/` (75 Swift files, 525 test methods); fakes in `mauslosTests/TestSupport/MockDependencies.swift`,
hermetic desktop fakes in `TestSupport/HermeticDesktop.swift`,
AX fixtures in `mauslosTests/TestSupport/AccessibilityScannerTestFixtures.swift` + `TestSupport/MutableAXFixture.swift`.
Tools: `tools/ax-dumper.swift` (dump focused app's AX tree), `tools/versions.env` (gate tool pins),
`bin/gate`, `bin/install-tools`, `bin/select-xcode`, `bin/xcresult-summary`, `bin/check-doc-refs`,
`scripts/generate-placeholder-icon.swift`, `scripts/release/*.sh`.

## Hard invariants (never X without Y)

1. **Never call AX from the event-tap callbacks or MainActor.** All `AXUIElement*` calls go through
   `AccessibilityScanner` on its serial executor. The tap callbacks touch only the router, `CGEvent` fields and
   lock-protected values (`EventTapAccessibilityIsolationTests`). Exception, and mandatory: calls on Mauslos's **own**
   PID are in-process AppKit work, not IPC → the transport runs them on main (`OwnProcessAXRouting`); off main they
   abort in AppKit (rc.1 setup-guide crash).
2. **Never let a live `AXUIElement`/`Unmanaged`/observer leave the scanner.** Modes, caches, overlays hold
   `TargetSnapshot` values. No new `@unchecked Sendable` around CF/AX handles.
3. **Never click/press from a snapshot.** Re-resolve first: `TargetOperationRequest(.validate|.press|.showMenu)` with
   deadline (Hint/Action/Scroll: 1 s). Use the returned frame, not the cached one.
4. **Never commit scan results without the coordinator guard** (`LatestScanCoordinator`: PID + generation +
   cancellation). Latest request wins; stale results are dropped, not merged.
5. **Never post mouse down/up for drags outside `InteractionSession`.** Every terminal path (disable, sleep, revoke,
   tap failure, quit, deinit) converges on `InteractionSession.cleanup` → exactly one `leftMouseUp`.
6. **Never make the tap path wait for main, and never block main.** The keyboard decision runs on the tap thread
   from router state alone (ADR 0011); no `DispatchQueue.main.sync`, no `assumeIsolated` off main. Main stalls still
   delay Mauslos's own effects (overlays, pointer) and, with VIM opted in, every key (VIM keeps the main-hosted tap).
7. **Never report `running` before the tap is enabled**, and never `disabled` before drain completed
   (`MauslosRuntime`).
8. **Never pass a raw `CGPoint`/`CGRect` across the AX/CG ↔ AppKit boundary.** Global (CG/AX, top-left, y down) values
   are `GlobalPoint`/`GlobalRect`, AppKit (bottom-left, y up) values `AppKitPoint`/`AppKitRect`; raw values enter only via
   `init(global:)`/`init(appKit:)`, and converting exists only in `DisplayGeometry`. Pointer APIs (`MouseControlling`,
   `InteractionSession`, mode delegates) take `GlobalPoint` only. Never `NSScreen.main` as "current display". See
   [coordinate guide](docs/engineering/coordinate-systems.md).
9. **Never log UI content.** No labels, typed text, menu paths, identifiers or coordinates. Counts/durations only.
10. **VIM stays default-off and resource-free when off.** No controller, observer, timer when the preference is off.
11. **Never consume a key-down without pairing its key-up.** The command layer records it in `consumedKeyDowns`;
    key-up and auto-repeats are consumed whatever the modifiers/mode do next (`EventTapActivationRoutingTests`).
12. **Activation: entry rule ≠ in-layer rule, no timers.** `allowsEntry` (exact by default, side-aware) opens the
    layer; `allowsStaying` (⇧ tolerated) keeps it. Tap detection is `ActivationGestureDetector` with an injected
    clock — never a timer in the tap callback. [ADR 0008](docs/decisions/0008-activation-model.md).
13. **Motion is time-based on the display clock.** Displacement comes from `PointerMotionModel`/`ScrollMotionModel` with
    the frame interval — never pixels per tick, never a `DispatchSourceTimer`. The clock runs only while a motion key
    is held. Pointer moves post events (`mouseMoved`/`leftMouseDragged`), not warps. ADR 0009. Pick-drag gestures
    (`DragGesturePlayer`) follow the same rule on their own clock, running only while one plays.
14. **The router reads only its snapshot.** `InputRouter` never reads `UserSettings`/AppKit/controllers; settings
    arrive as `RoutingSnapshot` (start, `settingsDidChange`, defaults-change refresh). State the next decision needs
    changes in the router at once; main-initiated mode changes go through `withModeTransaction` → `adopt`
    (`InputPipelineRaceTests`). [ADR 0011](docs/decisions/0011-event-tap-thread.md).

## Pitfalls (known, real)

- **Right ⌥ takes the right-⌥ characters of bound keys.** Default activation is right ⌥ (exact): left ⌥ types
  €/@/dead keys, but right-⌥ + a bound letter acts. One-sided matching needs device flag bits — synthesized events
  without them never match `left`/`right`. Tap-to-hint ignores taps while Secure Event Input is on. ADR 0008.
- **Overlays are per display.** Hint/Action-hint/Scroll overlays are one window per display (`DisplayOverlayPool`);
  a display change cancels the active mode. Don't reintroduce a desktop-union window. [multi-monitor.md](docs/architecture/multi-monitor.md).
- **Scroll sign:** Scroll Mode `k`/`u`/`gg` post positive deltas ("up"); action `.scrollUp` posts `dy −1`.
  Settings → Keys (`KeyboardSettingsPage`) therefore shows `.scrollDown` under the label "Scroll Up". Default `B` =
  `.scrollUp`. Fix planned: [roadmap § Scroll](docs/roadmap.md#scroll-direction-semantics).
- **Grid commit modifiers ride on top of the Space click config:** `GridClickIntent.click(base:)` turns
  `modeClickConfig.gridMode[0x31]` into a right-click (`gridRightClickModifier`, default ⌃) and passes ⌘. ⇧ and the
  activation keys never count (⇧ = nudge precision). Space/Return click at the pointer, not the cell center.
- **Click echo:** after a Grid left click the router consumes `Space` for one double-click interval (next click
  state 2, then 3). Any other key-down or user mouse input ends it and passes; flagsChanged/key-ups keep it.
- **Hot paths read `UserSettings.shared` directly** (`Logger`, presentation) despite DI. Motion takes a settings
  snapshot per hold; never read settings per frame.
- **Clicks after Hint/Grid/Action arrive 20 ms after the move** (`ClickPolicy.hoverLead`, `scheduleDelayedEffect`).
  Tests that expect the click synchronously inject `.immediate` or await the pending effect.
- **Settings changes have three channels:** `@AppStorage` writes, `@Published` JSON-backed values, and
  `NotificationCenter` (`vimSettingsChanged`, `debugOverlaySettingChanged`). Only those two notifications reach the
  runtime; other settings are read live on next use.
- **Electron:** with "Electron App Support" on (default), scanner sets `AXManualAccessibility` **and**
  `AXEnhancedUserInterface` once per PID, never resets. Can slow Chromium / confuse window managers.
- **Type-ahead lost:** keys typed before the hint scan commits are consumed and dropped.
- **Local ad-hoc builds:** every rebuild = new code identity → Accessibility grant silently stops working; remove +
  re-add the app in System Settings, or set a team in `Configs/Local.xcconfig`. Releases (Developer ID) keep it.

## Where docs live

Index with status: [docs/README.md](docs/README.md). Start here by task:

| Read when … | Doc |
|---|---|
| any non-trivial change | [ARCHITECTURE.md](ARCHITECTURE.md) |
| AX traversal, scan perf, target validation | [docs/architecture/accessibility-scanning.md](docs/architecture/accessibility-scanning.md) |
| Hint activation, preparation, Action streaming | [docs/architecture/hint-preparation-and-action-streaming.md](docs/architecture/hint-preparation-and-action-streaming.md) |
| enable/disable, sleep, termination, teardown | [docs/architecture/runtime-lifecycle.md](docs/architecture/runtime-lifecycle.md) |
| drags | [docs/architecture/interaction-lifecycle.md](docs/architecture/interaction-lifecycle.md) |
| permissions, setup guide, TCC | [docs/architecture/permissions.md](docs/architecture/permissions.md) |
| screens, overlays, clamping | [docs/engineering/coordinate-systems.md](docs/engineering/coordinate-systems.md) |
| writing/running tests | [docs/engineering/testing.md](docs/engineering/testing.md) |
| Settings window, menu bar menu | [ADR 0012](docs/decisions/0012-settings-and-menu-bar-design.md), [ADR 0013](docs/decisions/0013-menu-bar-native-menu.md), [settings-performance.md](docs/engineering/settings-performance.md) |
| logs, signposts, Instruments | [docs/engineering/debugging.md](docs/engineering/debugging.md) |
| unknown term | [docs/engineering/glossary.md](docs/engineering/glossary.md) |
| "why is it built like this?" | [docs/decisions/](docs/decisions/README.md) |
| what is broken / planned | [docs/engineering/known-issues.md](docs/engineering/known-issues.md), [docs/roadmap.md](docs/roadmap.md) |
| releasing | [docs/engineering/releasing.md](docs/engineering/releasing.md) |
| the website (`landing/`) | [landing/README.md](landing/README.md) |
| user-facing behavior | [docs/user/](docs/user/README.md) |

## Repo work rules

- Conventional Commits (`feat|fix|refactor|build|ci|chore|docs|style|perf|test`); small commits.
- Bug fix → regression test when it fits. DI fakes over real system calls; tests never post global events.
- Files < 500 LOC (lint warns at 500, errors at 1000); function body < 60 lines; cyclomatic complexity < 15.
- No `print()` (custom lint rule) → `logInfo`/`logDebug`/`logWarn`/`logError`. Logging is opt-in at runtime.
- No `UserDefaults.standard` / `@AppStorage` without `store: .mauslos` in app code (lint error, ADR 0010).
- No hardcoded colors (custom rule: `NSColor(red:`, `.init(red:` …) → semantic/asset colors.
- No force unwraps (`force_unwrapping`). 4-space indent, 120 cols, sorted imports, no explicit `self`
  (SwiftFormat). SwiftLint: ~70 opt-in rules, strict.
- Liquid Glass APIs (`.glassEffect()`, `GlassEffectContainer`) are fine: deployment target is 26.0.
- Behavior/API change → update the matching doc in the same change; run `bin/check-doc-refs`. Topic docs carry a
  `read_when` line — add one to new cross-cutting docs and list them in `docs/README.md`.
- Work queue: [roadmap](docs/roadmap.md) + GitHub issues. Keep a change to one topic; don't refactor unrelated code.
- `landing/` is the product website (Astro 7, own toolchain, not part of `bin/gate`): read
  [`landing/README.md`](landing/README.md) first; `cd landing && pnpm check` before committing site changes
  (CI: `.github/workflows/landing.yml`). Copy must stay true to `docs/user/*`; no personal data.
