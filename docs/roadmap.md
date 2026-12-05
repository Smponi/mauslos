# Roadmap

> read_when: picking up work, judging how important a fix is, or asking "is this planned?".

Mouseless is pre-1.0. This page names what stands between today and a 1.0 people can install without workarounds,
and what comes after. Each item lists the cause in code, so it can be picked up without archaeology. Bugs and
limitations with their causes live in [known issues](engineering/known-issues.md); this page is the plan.

Want to help? Comment on (or open) an issue for the item before starting, see [CONTRIBUTING](../CONTRIBUTING.md).

## Already done

The core is in place and covered by the gate (`bin/gate`):

- **Input:** keyboard decisions on a dedicated event-tap thread, independent of the main thread
  ([ADR 0011](decisions/0011-event-tap-thread.md)); exact, side-aware activation that leaves `€`, `@`, dead keys and
  `⌘⌥` shortcuts alone ([ADR 0008](decisions/0008-activation-model.md)).
- **Pointer:** time-based motion on the display clock with acceleration and ⇧ precision, one click engine, hardware-like
  drags ([ADR 0009](decisions/0009-pointer-geometry-and-motion.md)).
- **Multi-monitor:** typed coordinate spaces, per-display overlays, Grid on the display under the cursor.
- **First run:** relaunch-free permission flow, setup guide with a practice step, status as symbol + text, English and
  German strings for setup, menu bar and HUD.
- **Engineering:** CI is a real gate with pinned tools, hermetic tests and weekly sanitizer runs
  ([ADR 0010](decisions/0010-ci-gate-and-test-hermeticity.md)).

## 1.0 — must ship

### Distribution and updates

The most important trust anchor of a permission app is a stable code identity. Today every build is ad-hoc signed
([ADR 0004](decisions/0004-ad-hoc-signing.md)), so:

- the Accessibility grant silently stops working after every update (designated requirement = cdhash);
- Gatekeeper requires **Open Anyway** in System Settings; Hardened Runtime is lost when
  `scripts/release/package-release.sh` re-signs;
- there is no update channel, and every build reports `1.0 (1)` because nothing injects the version from the tag.

Plan: Developer ID signing with Hardened Runtime and timestamp (no `--deep`), notarization and stapling in
`.github/workflows/release.yml`, version and build number from the tag, Sparkle with EdDSA-signed appcast. Decide the
final bundle id and product name (`Mouseless.app`) **before** the first notarized build: changing either later resets
the Accessibility grant and all settings.

Done when a `0.9.x → 1.0.0` update keeps the grant, `spctl -a -vv` reports a notarized Developer ID, and Sparkle
installs an update that starts with a running tap. [RELEASING.md](engineering/releasing.md) describes the current manual flow.

### Manual verification on real hardware

Tests are hermetic by design, so a few things can only be checked by hand. Before 1.0, run and record:

- **Activation:** left ⌥ + `E` / `L` / `5` / `Space` types `€ @ [` and a non-breaking space on a German layout;
  `⌘⌥I` opens Safari/Chrome DevTools with either ⌥; Rectangle's `⌃⌥` shortcuts keep working; tapping right ⌥ in a
  password field shows no hints.
- **Multi-monitor:** external display beside (bottom-aligned, taller) and above the laptop; pointer crosses every edge;
  Grid and Hint clicks land on both displays; mixed Retina/non-Retina badges stay sharp; unplugging during Hint ends
  the mode cleanly; clamshell with Grid active does not hang.
- **Motion:** link hover in Safari and Finder tooltips react to keyboard motion; 60 Hz and 120 Hz feel the same; ⇧
  reaches a 1-pt target; a drag across displays moves a window.
- **Lifecycle:** typing stays instant while Settings, the setup guide and the Action palette are open; sleep/wake;
  revoking and re-granting Accessibility; toggling VIM while running.
- **Permissions:** granting Accessibility starts Mouseless within 2 s without a relaunch.

## 1.0 — should ship

### Hint feedback and type-ahead

- **Type-ahead is lost:** keys typed before the hint scan commits are consumed and dropped (`routeHintMode` consumes;
  `HintModeController.handleChar` returns `false` while `matcher == nil`). Plan: buffer characters until the commit,
  replay in order, drop on cancel.
- **No loading state:** slow apps show nothing until the snapshot arrives. Plan: a typed scan result
  (`success / empty / timeout / cancelled / failure`) carried into the mode state, an indicator after ~120 ms, and a
  terminal state that is always reached.
- **Electron side effects:** `AXEnhancedUserInterface` is set for every app on its first scan and never reset
  (`SystemAccessibilityTransport.enableBrowserAccessibility`). Plan: set it only where `AXManualAccessibility` is not
  supported, reset it afterwards, measure target-app CPU before/after ([electron-accessibility.md](architecture/electron-accessibility.md)).

### Scroll direction semantics

The sign convention contradicts itself: Scroll Mode `k` posts positive deltas ("up"), the `.scrollUp` action posts
`dy −1`, and Settings → Keys swaps the labels to hide it ([scroll-mode.md](architecture/scroll-mode.md#sign-convention-inconsistent)).
Plan: one semantic direction in the model (what the user sees move), exactly one place that turns it into CG wheel
deltas, labels equal actions, and a settings migration that keeps the perceived behavior of existing key maps.
Half-page/top/bottom jumps should use the viewport height (or AX page actions) instead of pixel constants.

### Accessibility of Mouseless itself

Mouseless serves people with RSI, tremor or limited fine motor control; accessibility is the product, not a bonus.

- **Hold-only command layer:** no latch/toggle mode, no story for Sticky Keys users (tap only opens hints).
- **System preferences ignored by overlays:** Reduce Motion, Reduce Transparency, Increase Contrast, Differentiate
  Without Color. Plan: one observable `AccessibilityPreferences` that every overlay reads.
- **VoiceOver:** announce mode changes, result counts and errors (`NSAccessibility` announcement requests).
- **Coexistence** with Voice Control, Full Keyboard Access and Mouse Keys: test and document.

## After 1.0

### Code hygiene and Swift 6

- Swift 6 language mode: complete concurrency checking as warnings, fix per module, then `SWIFT_VERSION = 6`.
- One `KeyCode` enum instead of magic key codes (`0x35`, `0x33`, `0x31`, `0x24` …) across routing, Grid, Hint, Scroll.
- Settings model: an `@Observable` store over a typed persistence layer with one change stream, replacing
  `ObservableObject` + `@AppStorage` + JSON blobs + notifications ([ADR 0007](decisions/0007-settings-persistence.md));
  remove `UserSettings.shared` / `MouseController.shared` reads that bypass DI.
- A pure VIM core, so VIM no longer needs the main-hosted tap and stops coupling typing latency to the main thread.
- Deduplicate the VIM exit block in `EventTapManager+Modes`; remove the unreachable `DispatchQueue.main.sync` branch in
  `HintModeController.deactivate`.

### Features

- Hint scopes beyond the frontmost app: menu-bar extras, Dock, Notification Center.
- VIM mode out of preview ([vim-mode.md](architecture/vim-mode.md)); duplicated effects via delegate + returned result block it.
- Final app icon ([app-icon.md](architecture/app-icon.md)).

## Not planned

- **Mac App Store:** it requires the App Sandbox, which rules out reading other apps' UI
  ([ADR 0001](decisions/0001-app-sandbox-off.md)).
- **Bypassing Secure Input:** password fields and some terminals block keyboard interception on purpose.
