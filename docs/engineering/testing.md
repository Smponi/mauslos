# Testing guide

> read_when: running the gate, changing CI, writing or running tests, adding a fake, chasing a flaky test, running
> measurements or real-app harnesses.

## The gate

```bash
bin/gate                 # everything CI checks, in CI order (~1 min warm)
bin/gate lint format     # single steps: tools lint format docs shell actions test release tsan asan
bin/install-tools        # pinned SwiftLint/SwiftFormat/shellcheck/actionlint into .tools/bin (checksummed)
```

`bin/gate` is the definition of green ([ADR 0010](../decisions/0010-ci-gate-and-test-hermeticity.md)): CI jobs run
`bin/gate <steps>` and nothing else. Versions: `tools/versions.env` (one source; SwiftLint/SwiftFormat must match
exactly, Xcode is a warning locally and an error in CI). Output lands in `build/gate/` (`Test.xcresult`, `*.log`);
`bin/xcresult-summary build/gate/Test.xcresult` prints counts, failures and skips. The test step also fails when the
run changed `~/Library/Preferences/com.phil.mouseless.plist` (inconclusive, warning only, while an installed
Mouseless runs). Hung tests fail after 60 s (`-test-timeouts-enabled`).

## Run single tests

```bash
xcodebuild test -scheme mouseless -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO \
  -only-testing:mouselessTests/EventTapManagerTests
xcodebuild test -scheme mouseless -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO \
  -only-testing:mouselessTests/EventTapManagerTests/testMouseInputInvalidatesHintsOncePerBurstWithoutConsumingTheEvent
```

List methods with `grep -n "func test" mouselessTests/<File>.swift`.

Now: 72 Swift files, 503 test methods; 25 of them are opt-in and skip by default (gate run, 2026-11-14).

### Things to know before you run

- **Inert test host.** `mouselessTests` runs inside `mouseless.app` (`TEST_HOST`), but `LaunchContext` starts
  `TestHostApp` instead of `MouselessApp`: no `AppDelegate`, menu bar item, runtime, event tap, setup window or
  permission prompt. An installed Mouseless can keep running.
- **Private defaults suite.** In the host `UserDefaults.mouseless` is `com.phil.mouseless.testhost.<hash of the
  DerivedData path>`, emptied at every launch; the real domain is never read or written (`TestHostIsolationTests`).
  Note: `defaults read com.phil.mouseless` prefers the stale sandbox container
  `~/Library/Containers/com.phil.mouseless` if it exists; read `~/Library/Preferences/com.phil.mouseless.plist` with
  `plutil -p` instead.
- **Serial.** The scheme keeps `parallelizable = NO`; parallel hosts would share the suite of one DerivedData.
- **Locale.** The host runs in the system language; assert localized strings via `String(localized:)`, not English
  literals.
- **No global side effects.** Tests never post real mouse/keyboard events, move the cursor or write the general
  pasteboard; they use recording fakes. A test that posts events will click into your editor.
- **Default isolation differs.** App code is MainActor by default; the test target is not. Mark test classes or methods
  `@MainActor` when they touch app types (most do).
- **No timing thresholds in CI.** Tests may measure, but never assert wall-clock budgets in the default run.

## Hermeticity rules (gate tests)

A gate test's result may depend only on its own code and fixtures — never on the desktop it runs on (locked screen,
headless runner, another app's window, display arrangement, what the user does meanwhile, CPU load).

| Machine state | In a gate test use | Never |
|---|---|---|
| app switches | `HermeticWorkspace` (no switches) or `ManualActivationWorkspace.activateAnotherApplication()` | a controller observing `NSWorkspace` directly |
| keyboard focus | `OrderFrontOnlyPresenter`; reach panels through the controller (`overlayWindow`) | `makeKeyAndOrderFront`, `NSApp.keyWindow`, `isKeyWindow` |
| displays | `ActionModeDesktop.fixture`, `DisplayGeometry(appKitFrames:)` | `NSScreen.screens`, `ScreenGeometry.current` |
| pasteboard | a private `NSPasteboard(name:)` (see `ActionOverlayWindowTests`) | `NSPasteboard.general` |
| settings | `MockSettings`, an isolated `UserDefaults(suiteName:)` | `UserDefaults.standard` (lint error in app code) |
| asynchronous work | `await controller.drain()`, fakes that signal, `waitUntil { … }` (30 s hang guard) | `Task.sleep` budgets, short time-outs |
| event taps | `EventTapManager(…, tapFactory: FakeEventTapFactory())` (plain Mach ports; call the C callbacks directly) | `SystemEventTapFactory`, `manager.start()` with the default factory |
| router vs. late main | `InputRouter` directly; `ManualEffectScheduler` (main runs when the test says) | real `DispatchQueue.main` timing |
| preparation quiet period | `HintPreparationController(…, activity:, sleep:)` with a virtual clock | real 250-ms sleeps |

Fakes live in `mouselessTests/TestSupport/HermeticDesktop.swift` and `TestSupport/MockDependencies.swift`.
Behaviour that only the real window server shows goes into an opt-in integration suite, and the logic around it keeps
a hermetic test in the gate. No `XCTSkip` and no retries in gate tests.

## Investigating a flake

1. Record the environment: `CGSessionCopyCurrentDictionary()["CGSSessionScreenIsLocked"]`, frontmost app
   (`lsappinfo front`), other Mouseless processes (`pgrep -x mouseless`), load (`uptime`).
2. Build once, run many times without rebuilding:
   `xcodebuild build-for-testing … -derivedDataPath /tmp/dd`, then `xcodebuild test-without-building …
   -derivedDataPath /tmp/dd -resultBundlePath run-N.xcresult` in a loop; compare with `bin/xcresult-summary`.
3. Vary one factor per series: locked vs unlocked screen, installed app running, another app frontmost, CPU load
   (`for i in $(seq 16); do yes > /dev/null & done`, `pkill -x yes` afterwards).
4. Inject the suspected event deterministically instead of waiting for it — e.g. a temporary test class posting
   `NSWorkspace.didActivateApplicationNotification` from a background thread during the whole run found the
   app-switch dependency in minutes. Run with `-test-timeouts-enabled YES` so hangs show up as failures.
5. Fix the dependency (seam + fake), add a regression test that reproduces the trigger, and record cause and evidence
   in the commit message.

## CI

| Workflow | Job (check name) | Runs | Command |
|---|---|---|---|
| `CI` | `Docs, scripts, workflows` | push/PR, Linux | `bin/gate docs shell actions` |
| `CI` | `SwiftLint, SwiftFormat` | push/PR, macOS | `bin/gate tools lint format` |
| `CI` | `Build, test, Release build` | after both, macOS | `bin/gate tools test release` |
| `Sanitizers` | `tsan`, `asan` | Mondays 03:17 UTC + manual | `bin/gate tsan` / `asan` |
| `Release` | `Build and publish release` | tag `v*` | `bin/gate`, then package |

**Branch protection (owner, GitHub → Settings → Branches → `master`):** require a pull request, require status checks
`Docs, scripts, workflows`, `SwiftLint, SwiftFormat`, `Build, test, Release build`, "require branches to be up to
date". Sanitizers stay advisory (weekly, not per PR).

**Acceptance on a real runner (once, after the first push):** on a throwaway branch with a PR, commit (a) a
`print("x")` inside a function body in `mouseless/` → `SwiftLint, SwiftFormat` must turn red with an inline annotation;
(b) a test with `XCTFail("probe")` → `Build, test, Release build` red, the job summary lists the test, the
`gate-results-*` artifact contains `Test.xcresult`. Revert both → all green. Then delete the branch.

**Runner peculiarities (`xcode-27` image, macOS 27, Apple Silicon):** since Xcode 27, GitHub keys macOS images by
Xcode major (`runs-on: xcode-27`); `macos-26` only carries Xcode 26.x. When `XCODE_VERSION` moves to a new major, move
`runs-on` in all three workflows with it. The pinned Xcode must be installed on the image — `bin/select-xcode` fails
with the installed list otherwise (update `XCODE_VERSION`). Runners have a logged-in GUI session but no real user focus;
gate tests do not need either. `ActionPanelFocusIntegrationTests` stays off in CI. No DerivedData cache: clean builds
are cheap and a cache would cost as much as it saves. One push ≈ two macOS jobs (free on standard runners for public
repositories; in a private one macOS minutes count 10×).

## Layout

Folders mirror `mouseless/` (`Input/`, `Engine/`, `Pointer/`, `Features/Hint/` …); `Performance/` holds the opt-in
audits (exempt from the hermetic-display lint rule), `TestSupport/` the fakes and AX fixtures.

| Area | Test files |
|---|---|
| Accessibility scanner | `AccessibilityScannerTests`, `AccessibilityScannerConcurrencyTests`, `AccessibilityAttributePlanTests`, `AccessibilityAttributeSelectionTests`, `AccessibilityVisibleTraversalTests`, `AccessibilityTargetResolutionTests`, `AccessibilityStreamingTests`, `LatestScanCoordinatorTests` |
| Event tap & routing | `InputRouterTests` (pure), `InputPipelineRaceTests` (late main), `KeyboardPreparationInvalidationTests`, `EventTapHostTests`, `EventTapThreadTests` (lifecycle, never waits for main), `EventTapManagerTests`, `EventTapActivationRoutingTests`, `EventTapAccessibilityIsolationTests`, `ActivationModifierSetTests`, `ActivationGestureDetectorTests`, `InteractionSessionTests` |
| Key bindings & layouts | `KeyBindingEditingTests` (uses installed `com.apple.keylayout.German`/`US` via `KeyboardLayout.installed(id:)`) |
| Runtime & permissions | `MouselessRuntimeTests`, `PermissionFlowTests`, `SettingsMigrationTests`, `MenuBarStatusTests`, `OnboardingModelTests` |
| Settings & menu bar | `SettingsModelTests` (search, page model, window state, `SettingsStore` write-through / fine-grained observation / restore defaults, `MouselessStatusModel`); fixtures in `TestSupport/SettingsUIFixtures.swift` (`FakeLaunchAtLogin`, offscreen renderer) |
| Hint | `HintMatcherTests`, `HintModeFreshnessTests`, `HintOverlayDrawingTests`, `HintPreparationTests`, `HintPreparationLifecycleTests`, `HintPreparationCoalescingTests` (AX floods, virtual sleep), `PreparedHintFreshnessTests`, `TargetSelectionRegressionTests` |
| Action | `ActionSearchPipelineTests`, `ActionStreamingTests`, `ActionModeTaskDrainTests`, `ActionOverlayWindowTests` |
| Test host | `TestHostIsolationTests` (launch context, no app machinery, private defaults suite) |
| Grid / Scroll | `GridModeControllerTests`, `GridModeMultiDisplayTests`, `GridLayoutCacheTests`, `ScrollModeTargetValidationTests` |
| Displays / coordinates | `DisplayGeometryTests` (`DisplayArrangement` fixtures: beside, above, below, diagonal, negative origin, mixed scale) |
| Mouse / clicks | `MouseControllerTests` (recorded event sequences: click state per click type, moves, scroll), `ClickConfigTests`, `ClickIntegrationTests` |
| Motion | `PointerMotionModelTests` (curve, 60/120 Hz/dropped frames, precision, scroll remainder), `MotionEngineTests` (keys → frame clock → output, idle = no clock, display retarget, hover-then-click) |
| VIM | `SecureFocusMonitorTests`, `VIMProductPolicyTests` |
| Opt-in | `ActionPanelFocusIntegrationTests` (real focus), `AccessibilityRealWorkloadHarnessTests`, `PerformanceAuditTests` (+ `PerformanceAuditTests+Motion`: real display link fps/distance/idle, per-display hint overlay), `OnboardingSnapshotTests`, `SettingsSnapshotTests`, `SettingsUIPerformanceTests`, `MenuBarPopoverIntegrationTests` (+ measurement methods inside `HintPreparation*Tests`, `AccessibilityVisibleTraversalTests`) |

## Seams and fakes

| You test… | Inject | Where |
|---|---|---|
| routing / mode glue | `MockMouseController`, `MockSettings`, `MockHintController`, `MockGridController`, `MockVIMModeController` (`TestSupport/MockDependencies.swift`); recording `DragEventPosting` (in `EventTapManagerTests`, `InteractionSessionTests`) | → `EventTapManager.init(mouseController:settings:…)` |
| motion / clicks | `ManualFrameDriver` (fire frames at chosen timestamps), fixture `displayGeometry`, `ClickPolicy.immediate` | → `EventTapManager.init(…frameDriver:clickPolicy:displayGeometry:)` |
| event posting | `RecordingMouseEventPoster` (in `MouseControllerTests`), injected clock | → `MouseController.init(poster:geometry:clock:)` |
| displays | `DisplayArrangement` / `DisplayGeometry(appKitFrames:)` (in `DisplayGeometryTests`) | → `GridModeController(displayUnderCursor:)`, `HintOverlay(geometry:)` |
| scanner logic | `FixtureAXTransport` / `FixtureAXNode` (in-memory AX tree), controllable clock | `AccessibilityScannerTestFixtures.swift` |
| changing trees (preparation, staleness) | `MutableAXFixture` | `TestSupport/MutableAXFixture.swift` |
| mode controllers end-to-end | a real `AccessibilityScanner` over fixtures + fake `WorkspaceApplicationProviding` + fake `AccessibilityChangeObserving` | see `HintPreparationLifecycleTests`, `TargetSelectionRegressionTests` |
| runtime lifecycle | fake `MouselessInputControlling` + `RuntimePresenting` | `MouselessRuntimeTests` |
| permission flow | closures for `isTrusted`, `isRuntimeRunning`, `startRuntime` | `PermissionFlowTests` |
| settings migration | an isolated `UserDefaults(suiteName:)` | `SettingsMigrationTests` |
| app switches, focus, displays (Action/Hint/Scroll) | `HermeticWorkspace`, `ManualActivationWorkspace`, `OrderFrontOnlyPresenter`, `ActionModeDesktop.fixture` | `TestSupport/HermeticDesktop.swift`, `ActionOverlayWindowTests` |
| Grid overlay layout | an isolated `GridLayoutCache` | `GridLayoutCacheTests` |

Prefer the protocol seam over touching `UserSettings.shared`. Where production code reads the singleton directly
(`Logger`, runtime presentation), the test inevitably reads real defaults — note that in the test.

Regression rule: every bug fix gets a test that fails before the fix (see `TargetSelectionRegressionTests` for the
pattern: reproduce through the real controller + scanner path with fixtures).

## Opt-in tests

`xcodebuild` forwards environment variables to the test process only with the `TEST_RUNNER_` prefix (the prefix is
stripped). The tests read the names on the right.

| Set (when invoking xcodebuild) | Test reads | Enables |
|---|---|---|
| `TEST_RUNNER_MOUSELESS_PERFORMANCE_AUDIT=1` | `MOUSELESS_PERFORMANCE_AUDIT` | measurements in `PerformanceAuditTests`, `HintPreparationTests`, `HintPreparationLifecycleTests`, `AccessibilityVisibleTraversalTests` |
| `TEST_RUNNER_MOUSELESS_AUDIT_ASSERT_CONTRACTS=1` | `MOUSELESS_AUDIT_ASSERT_CONTRACTS` | extra contract assertions in `PerformanceAuditTests` |
| `TEST_RUNNER_MOUSELESS_AUDIT_IMAGE_DIR=<dir>` | `MOUSELESS_AUDIT_IMAGE_DIR` | write badge PNGs |
| `TEST_RUNNER_MOUSELESS_AUDIT_TRACE_READY_PATH=<file>` | `MOUSELESS_AUDIT_TRACE_READY_PATH` | `testVisibleHintTrace` handshake for Instruments |
| `TEST_RUNNER_MOUSELESS_AX_PERF_PID=<pid>` | `MOUSELESS_AX_PERF_PID` | `AccessibilityRealWorkloadHarnessTests` against a real app (test host needs Accessibility) |
| `TEST_RUNNER_MOUSELESS_AX_PERF_SCOPE=hints\|actions\|actions-no-menu\|scroll` | `MOUSELESS_AX_PERF_SCOPE` | harness scope (default `hints`) |
| `TEST_RUNNER_MOUSELESS_INTEGRATION_FOCUS=1` | `MOUSELESS_INTEGRATION_FOCUS` | `ActionPanelFocusIntegrationTests`: real key focus, undo notifications, another key window cancelling, general pasteboard — needs an unlocked desktop |
| `TEST_RUNNER_MOUSELESS_SNAPSHOT_DIR=<dir>` | `MOUSELESS_SNAPSHOT_DIR` | `OnboardingSnapshotTests` renders every setup step; `SettingsSnapshotTests` the menu bar menu's rows per state (± notice) and every Settings page (sidebar drawn flat) into `<dir>/<language>/`, light + dark. Pick the language with `xcodebuild -testLanguage de` |
| `TEST_RUNNER_MOUSELESS_PERFORMANCE_AUDIT=1` + `TEST_RUNNER_MOUSELESS_UI_PERF_OUT=<file>` | `MOUSELESS_UI_PERF_OUT` | `SettingsUIPerformanceTests` also writes its summary lines to `<file>` ([settings-performance.md](settings-performance.md)) |
| `TEST_RUNNER_MOUSELESS_UI_INTEGRATION=1` | `MOUSELESS_UI_INTEGRATION` | `MenuBarPopoverIntegrationTests`: shows a real `NSPopover` from an offscreen anchor (no activation) |

Measurements belong in a Release build without coverage and without parallelism:

```bash
TEST_RUNNER_MOUSELESS_PERFORMANCE_AUDIT=1 xcodebuild test -scheme mouseless -configuration Release \
  -enableCodeCoverage NO -parallel-testing-enabled NO -destination 'platform=macOS' \
  -only-testing:mouselessTests/HintPreparationTests \
  CODE_SIGNING_ALLOWED=NO ENABLE_TESTABILITY=YES
```

Real-app harness (grant Accessibility to the test host first; it skips otherwise):

```bash
TEST_RUNNER_MOUSELESS_AX_PERF_PID=$(pgrep -x Finder) xcodebuild test -scheme mouseless \
  -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO \
  -only-testing:mouselessTests/AccessibilityRealWorkloadHarnessTests/testExplicitPIDRealWorkload
```

Results are attached to the `.xcresult` (`xcrun xcresulttool export attachments`). Older docs show these commands
without the `TEST_RUNNER_` prefix; with plain `MOUSELESS_…` variables the tests skip.

## What tests cannot cover (do it by hand)

Real TCC grant/revoke, Secure Input, multi-display arrangements, Electron apps, drags in real apps, sleep/wake, VIM in
real apps, Gatekeeper on a downloaded build. The release checklist in [RELEASING.md](releasing.md) lists them.
