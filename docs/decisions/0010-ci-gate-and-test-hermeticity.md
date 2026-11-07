# 0010 · CI gate and test hermeticity: one gate command, inert test host, no desktop in tests

Status: Accepted · Date: 2026-11-07

> read_when: changing CI workflows, `bin/gate`, tool versions, the test host, `UserDefaults` access, or writing a test
> that touches windows, focus, displays, app activation, the pasteboard or waits for asynchronous work.

## Context

Review 2026-10-31 (Paket 11, P0-8): `ci.yml` ran SwiftLint, SwiftFormat and the tests with `continue-on-error: true`,
so only the build could turn CI red; the reports printed placeholders and a stale `$?`. Tools came from unpinned
`brew install`, Xcode was "the newest in /Applications". About 11 000 changed lines landed without a working gate.

Making the tests a hard gate required them to be deterministic first. Measured on `a37a68a` (2026-11-07, Xcode 27.2):

| Test | Observation | Cause |
|---|---|---|
| `ActionOverlayWindowTests.testSearchOverlayTakesKeyboardFocusWithoutActivatingApplication`, `testNativeUndoRedoUpdatesQuery`; `ActionStreamingTests.testNativeNavigationAndEscape`, `testNativeReturnAndShiftReturnExecuteSelectedTarget` | pass unlocked, fail 6/6 runs with the screen locked — together, same lines | the panel never becomes key: `isKeyWindow` false, `NSApp.keyWindow` nil (the only handle the tests had on the panel), AppKit sends no text-change after undo in a non-key window |
| same four, with another Mouseless showing its setup window | reported failing together (not reproduced here: the screen locked during these runs) | consistent with code: the old test host ran the full `AppDelegate`; its own setup window called `NSApp.activate()` (the host is never trusted) — focus went to whichever app activated last |
| `ActionStreamingTests.testRenderedRowClickKeepsItsTargetAfterStreamingReordersResults` (2 s, once) | passes alone | modes cancel on `NSWorkspace.didActivateApplicationNotification` from *any* app; a switch mid-test leaves `waitUntil` waiting 2 s for a commit an inactive controller drops. Injecting such notifications made `ActionModeTaskDrainTests` hang forever (no test timeout) |

Further leaks: the host's `UserSettings` ran `SettingsMigration` on `UserDefaults.standard` of `com.phil.mouseless`,
shared with an installed copy; the clipboard test wrote the user's general pasteboard; waits used 1–2 s budgets.

## Decision

1. **One gate command.** `bin/gate` runs tools-check, SwiftLint `--strict`, SwiftFormat `--lint`, `bin/check-doc-refs`,
   shellcheck, actionlint, Debug build + all tests, Release build. CI jobs call `bin/gate <steps>`; nothing in a
   workflow re-implements a check. Every step runs, any failure exits 1.
2. **Pinned tools, one source.** `tools/versions.env` holds the Xcode, SwiftLint, SwiftFormat, shellcheck and actionlint
   versions plus release-asset SHA-256s. `bin/install-tools` installs them into `.tools/bin`; `bin/gate` refuses other
   SwiftLint/SwiftFormat versions (different version = different findings), warns locally about another Xcode and
   fails in CI. `bin/select-xcode` selects exactly the pinned Xcode or fails.
3. **CI shape** (`.github/workflows/ci.yml`): docs/shell/actions on Linux and lint/format on macOS in parallel, then one
   macOS job for build + test + Release build (one compile for both). `contents: read`, timeouts, per-ref concurrency
   (superseded PR runs cancelled, master runs kept), xcresult + logs uploaded on failure, real counts in the summary.
   No DerivedData cache: a clean build is about 20 s locally, a cache restore of that size is not cheaper and risks
   stale incremental state. TSan/ASan run weekly and on demand (`sanitizers.yml`), not per push (macOS minutes
   cost 10× in private repositories). `release.yml` runs the same `bin/gate` before packaging.
4. **Inert test host.** `@main MouselessMain` decides once via `LaunchContext` (`XCTestBundlePath` present → hosted
   tests): the app gets `MouselessApp` + `AppDelegate`; a test host gets `TestHostApp` — no menu bar item, runtime,
   event tap, setup window or permission prompt. No scattered "is running tests" checks.
5. **Private defaults.** Every setting goes through `UserDefaults.mouseless`: `.standard` in the app, a per-DerivedData
   suite (`com.phil.mouseless.testhost.<hash>`, emptied at launch) in the test host. SwiftLint `mouseless_defaults_store`
   rejects the standard store and `@AppStorage` without `store:` in app code. `TestHostIsolationTests` prove it from
   inside, `bin/gate test` fingerprints `~/Library/Preferences/com.phil.mouseless.plist` around the run.
6. **No desktop in gate tests.** State that belongs to the whole machine reaches modes only through injected seams:
   app activation (`WorkspaceApplicationProviding.observeApplicationActivation`, used by Action, Hint, Scroll), key
   focus (`OverlayPresenting`), screen/display geometry (`ActionModeDesktop`), the field editor (pasteboard). Tests use
   `HermeticWorkspace`, `ManualActivationWorkspace`, `OrderFrontOnlyPresenter`, `ActionModeDesktop.fixture`.
   Production defaults are the previous behaviour.
7. **Real focus is opt-in.** `ActionPanelFocusIntegrationTests` (`TEST_RUNNER_MOUSELESS_INTEGRATION_FOCUS=1`) keeps the
   key-window, undo-notification, other-key-window and general-pasteboard checks; each has a hermetic counterpart in
   the gate. No retries, no `XCTSkip` in gate tests.
8. **Waits are hang guards.** `waitUntil` returns when the condition holds and fails only after 30 s; xcodebuild runs
   with per-test time allowances (60 s default, 120 s max) so a hang is a named failure, not a job timeout.

## Consequences

- A red check is a real lint/format/doc/script/build/test failure or a pinned tool missing on the runner (deterministic,
  visible on the first run). A green check means all of them ran clean.
- Bumping a tool is an explicit change to `tools/versions.env` plus whatever the new version reports.
- The gate cannot see focus, real AX, TCC or multi-display behaviour; those stay in opt-in suites and the manual
  checklists ([testing guide](../engineering/testing.md), [RELEASING.md](../RELEASING.md)).
- VIM still observes `NSWorkspace` directly (experimental, default off, no affected tests); move it onto the seam when
  VIM tests need app switches.

## References

- [Paket 11](../release-1.0/11-ci-and-docs.md), [testing guide](../engineering/testing.md) (hermeticity rules, flake
  investigation, required checks).
- `bin/gate`, `tools/versions.env`, `mouseless/App/LaunchContext.swift`, `mouselessTests/TestSupport/HermeticDesktop.swift`.
