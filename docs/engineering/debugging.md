# Debugging and observability

> read_when: diagnosing a bug in a running build, profiling, adding logs or signposts, inspecting another app's AX tree.

## Logging

`Support/Logger.swift` wraps `os_log`. Subsystem = bundle id (`com.phil.mouseless`), categories from `LogCategory`:
`EventTap`, `HintMode`, `GridMode`, `Mouse`, `Accessibility`, `Settings`, `ScrollMode`.

- **Opt-in at runtime.** Nothing is emitted unless `loggingEnabled` is true; `loggingLevel` filters
  (0 debug, 1 info, 2 warn, 3 error). UI: Settings → General → Developer.
- Enable without the UI:

  ```bash
  defaults write com.phil.mouseless loggingEnabled -bool true
  defaults write com.phil.mouseless loggingLevel -int 0
  log stream --predicate 'subsystem == "com.phil.mouseless"' --level debug
  ```

- Messages are logged as `%{public}`. That is why the content rule matters: **counts, durations, states — never UI
  labels, typed characters, menu paths, identifiers or coordinates.**
- Use `logDebug/logInfo/logWarn/logError(.category, "…")`; `print` is banned by lint.

Separate, always-on, count-only loggers (not gated by the setting): `os.Logger` categories `AccessibilityScan`
(scan metrics, cancellation, stale discard) and `HintActivation`.

## Signposts (Instruments → Points of Interest)

| Name | Emitted by | Meaning |
|---|---|---|
| `Accessibility Scan` (interval) | `AccessibilityScanInstrumentation` | one scan, with count fields |
| `First Useful Result` (event) | same | first eligible target found |
| `Cancellation Requested`, `Scan Cancelled`, `Stale Result Discarded` | same | latest-wins at work |
| `Hint Activation Requested`, `Hint Overlay Submitted` | `HintActivationInstrumentation` | activation → overlay ordered front (prepared flag) |
| `Action Search` (interval) | `ActionSearchInstrumentation` | one fuzzy query on the search worker |
| `Tap Callback` (interval, category `InputPipeline`) | `InputPipelineInstrumentation` | keyboard event arrives on the tap thread → decision returned (`consumed=`); goal p99 < 1 ms |
| `Effects Applied` (event) | same | main applied a batch of router effects; `count`, `latency_us` since the oldest was queued |
| `Stale Effect Dropped`, `Mode Adoption Rejected` (events) | same | the main/router races of [input-pipeline.md](input-pipeline.md) resolved as designed |
| `Tap Disabled` (event) | same | macOS disabled a tap (`reason=timeout\|userInput`); it was re-enabled |

Callbacks slower than 5 ms also log `Slow event-tap callback duration_us=…` (category `InputPipeline`, always on, numbers
only). Typing-latency recipe with Instruments: [input-pipeline.md § Real measurement](input-pipeline.md#real-measurement-with-instruments-needs-you-at-the-keyboard).

Measure a release-like build. Protocol for latency work (cold/warm, ≥ 20 samples, native/Electron/Xcode, check that no
AX frames appear on the main thread): [accessibility-scanning.md § Instruments protocol](../architecture/accessibility-scanning.md#instruments-protocol).
CLI profiling with `xctrace` works too; record the app process, not the test host, unless you run the harness.

## Debug overlay

Settings → General → Developer → *Show Debug Overlay* (default off since migration v1). Shows ACTIVE/INACTIVE, last
action, its key code and cursor position (`UI/Overlays/StatusOverlay.swift`). It is runtime presentation: visible only while the
runtime is running.

## Inspecting another app's AX tree

```bash
# Focus the target app first (the script dumps the frontmost app)
swift tools/ax-dumper.swift 50
```

The output contains real UI text from that app — keep it local, don't paste it into public issues, delete it after
use. Mouseless itself never logs that content.

## Typical investigations

| Symptom | Look at |
|---|---|
| Keys do nothing | menu bar status; `EventTap` logs ("CGEvent tap creation failed…"); setup guide stage; [permissions.md](../architecture/permissions.md) |
| System-wide typing lag | `Tap Callback` signpost durations and `Slow event-tap callback` warnings; is VIM opted in (main-hosted tap)? Time Profiler on the `com.phil.mouseless.event-tap` thread ([ADR 0011](../decisions/0011-event-tap-thread.md)) |
| Mouseless reacts late (overlay, pointer) but typing is fine | `Effects Applied` `latency_us` = main is busy; Time Profiler on the main thread |
| Hint shows nothing in an app | `AccessibilityScan` metrics (visited nodes, results); `tools/ax-dumper.swift`; Electron toggle; scan depth |
| Click went to the wrong place | multi-display arrangement ([coordinate-systems.md](coordinate-systems.md)); was the target validated (`HintMode` "Hint target selected")? |
| Mode closes immediately | stale validation (`.staleTarget` → cancel), app switch observer, zero results |
| Stuck mouse button | `Mouse` log "Releasing active drag during lifecycle cleanup: <reason>" ([interaction-lifecycle.md](../architecture/interaction-lifecycle.md)) |
| Permission flapping | `Accessibility` log "Permission stage: … → …" (`PermissionFlow`) |

## Resetting state

```bash
defaults delete com.phil.mouseless                     # all settings
defaults delete com.phil.mouseless onboardingCompleted # rerun setup guide
tccutil reset Accessibility com.phil.mouseless         # permission
open mouseless.app --args -MouselessForceOnboarding YES -MouselessOnboardingStep practice
```

If an old sandbox container `~/Library/Containers/com.phil.mouseless` exists (template era), `defaults` reads and
writes *that* instead of the app's real `~/Library/Preferences/com.phil.mouseless.plist`; check with
`plutil -p ~/Library/Preferences/com.phil.mouseless.plist` and remove the stale container first. Test runs never touch
either (private suite, [ADR 0010](../decisions/0010-ci-gate-and-test-hermeticity.md)).

Onboarding steps for `-MouselessOnboardingStep`: `welcome`, `permission`, `shortcut`, `practice`, `done`.
