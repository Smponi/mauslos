# Testing guide

> read_when: writing or running tests, adding a fake, running measurements or real-app harnesses.

## Run

```bash
# Everything (what the local gate means)
xcodebuild test -scheme mouseless -destination 'platform=macOS'

# One class / one method
xcodebuild test -scheme mouseless -destination 'platform=macOS' \
  -only-testing:mouselessTests/EventTapManagerTests
xcodebuild test -scheme mouseless -destination 'platform=macOS' \
  -only-testing:mouselessTests/EventTapManagerTests/testMouseInputInvalidatesHintsWithoutConsumingTheEvent

# Without a signing identity (what CI does)
xcodebuild test -scheme mouseless -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO
```

List methods with `grep -n "func test" mouselessTests/<File>.swift`.

After Paket 05: 54 Swift files, 360 test methods, of which 13 are opt-in and skip by default.

### Things to know before you run

- **App-hosted tests.** `mouselessTests` runs inside `mouseless.app` (`TEST_HOST`). The scheme disables parallel
  testing on purpose: Action-panel tests take real keyboard focus and concurrent hosts cancel each other.
- **Shared defaults domain.** The host uses `UserDefaults.standard` of `com.phil.mouseless` — the same domain as an
  installed copy. Runs can set `settingsMigrationVersion`, `showDebugOverlay`, `onboardingCompleted`, and migration v2
  rewrites `activationModifierFlags`/`activationModifierSide` (plain ⌥ → right ⌥) and sets `activationChangeNotice`.
  Reset with `defaults delete com.phil.mouseless <key>`.
- **Locale.** The host runs in the system language; assert localized strings via `String(localized:)`, not English
  literals.
- **Action-panel focus tests** (`ActionOverlayWindowTests`, `ActionStreamingTests`: 4 methods) need the test host to
  become key; when another app holds focus (e.g. a remote/agent session) they fail on `master` too.
- **No global side effects.** Tests never post real mouse/keyboard events or move the cursor; they use recording
  fakes. Keep it that way — a test that posts events will click into your editor.
- **Default isolation differs.** App code is MainActor by default; the test target is not. Mark test classes or methods
  `@MainActor` when they touch app types (most do).
- **No timing thresholds in CI.** Tests may measure, but never assert wall-clock budgets in the default run.

## Layout

| Area | Test files |
|---|---|
| Accessibility scanner | `AccessibilityScannerTests`, `AccessibilityScannerConcurrencyTests`, `AccessibilityAttributePlanTests`, `AccessibilityAttributeSelectionTests`, `AccessibilityVisibleTraversalTests`, `AccessibilityTargetResolutionTests`, `AccessibilityStreamingTests`, `LatestScanCoordinatorTests` |
| Event tap & routing | `EventTapManagerTests`, `EventTapActivationRoutingTests`, `EventTapAccessibilityIsolationTests`, `ActivationModifierSetTests`, `ActivationGestureDetectorTests`, `InteractionSessionTests` |
| Key bindings & layouts | `KeyBindingEditingTests` (uses installed `com.apple.keylayout.German`/`US` via `KeyboardLayout.installed(id:)`) |
| Runtime & permissions | `MouselessRuntimeTests`, `PermissionFlowTests`, `SettingsMigrationTests`, `MenuBarStatusTests`, `OnboardingModelTests` |
| Hint | `HintMatcherTests`, `HintModeFreshnessTests`, `HintOverlayDrawingTests`, `HintPreparationTests`, `HintPreparationLifecycleTests`, `PreparedHintFreshnessTests`, `TargetSelectionRegressionTests` |
| Action | `ActionSearchPipelineTests`, `ActionStreamingTests`, `ActionModeTaskDrainTests`, `ActionOverlayWindowTests` |
| Grid / Scroll | `GridModeControllerTests`, `GridModeMultiDisplayTests`, `GridLayoutCacheTests`, `ScrollModeTargetValidationTests` |
| Displays / coordinates | `DisplayGeometryTests` (`DisplayArrangement` fixtures: beside, above, below, diagonal, negative origin, mixed scale) |
| Mouse / clicks | `MouseControllerTests` (recorded event sequences: click state per click type, moves, scroll), `ClickConfigTests`, `ClickIntegrationTests` |
| Motion | `PointerMotionModelTests` (curve, 60/120 Hz/dropped frames, precision, scroll remainder), `MotionEngineTests` (keys → frame clock → output, idle = no clock, display retarget, hover-then-click) |
| VIM | `SecureFocusMonitorTests`, `VIMProductPolicyTests` |
| Dead code (to delete with it, Paket 10) | `KeyBindingsTests`, `ActionTests` |
| Opt-in | `AccessibilityRealWorkloadHarnessTests`, `PerformanceAuditTests` (+ `PerformanceAuditTests+Motion`: real display link fps/distance/idle, per-display hint overlay), `OnboardingSnapshotTests`, `SettingsSnapshotTests` (+ measurement methods inside `HintPreparation*Tests`, `AccessibilityVisibleTraversalTests`) |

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
| `TEST_RUNNER_MOUSELESS_SNAPSHOT_DIR=<dir>` | `MOUSELESS_SNAPSHOT_DIR` | `OnboardingSnapshotTests` renders every setup step, `SettingsSnapshotTests` activation settings, key bindings and menu bar to PNG |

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
real apps, Gatekeeper on a downloaded build. The release checklist in [RELEASING.md](../RELEASING.md) lists them.
