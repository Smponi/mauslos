# Permissions Reference

**Read when:** debugging startup permission issues, updating onboarding, or changing the event tap startup flow.

---

## Required Permissions

### Accessibility

- **TCC category:** `Privacy_Accessibility`
- **Why:** Mouseless needs it for `AXUIElement` scanning and for the keyboard interception workflow
- **Check used today:** `AXIsProcessTrusted()`
- **Settings URL:** `x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility`

### Input Monitoring

- **TCC category:** `Privacy_InputMonitoring`
- **Why:** `CGEvent.tapCreate` for the session event tap can fail without it even if Accessibility is already granted
- **Current behavior:** not preflighted; only surfaced when tap creation fails despite Accessibility trust (setup guide
  stage `eventTapUnavailable`)
- **Info.plist key:** `NSInputMonitoringUsageDescription`
- **Settings URL:** `x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_InputMonitoring`

---

## Not Required

- Screen Recording: not used
- Camera / Microphone: not used
- App Sandbox: must remain off, otherwise cross-process `AXUIElement` IPC fails with `AXErrorCannotComplete -25211`

---

## Startup Flow

`PermissionFlow` (`mouseless/App/PermissionFlow.swift`) is the single state machine for "is Mouseless allowed to run".
It is pure logic with injected `isTrusted`, `isRuntimeRunning` and `startRuntime` closures (tested in
`PermissionFlowTests`). Stages:

| Stage | Meaning | UI |
|---|---|---|
| `needsAccessibility` | `AXIsProcessTrusted()` is false | numbered steps, Open System Settings, drag tile, waiting spinner |
| `starting` | trusted; event tap being created (or one failure, often a TCC race right after granting) | spinner |
| `ready` | runtime running | check mark, Continue enabled, VoiceOver announcement |
| `eventTapUnavailable` | trusted, but tap creation failed twice in a row | Input Monitoring + `tccutil reset Accessibility <bundle id>` help; keeps retrying |

```
App launches
    │
    ├── trusted?  ── yes ──► PermissionFlow.refresh() → runtime.start()
    │                           ├── started → running (setup guide only if never completed / forced)
    │                           └── tap failed → setup guide opens on the Accessibility step
    │
    └── no ──► setup guide (Welcome → Accessibility → Activation Keys → Practice → Done)
                 while visible: refresh() every 1 s
                 trust appears → runtime starts within ≤ 1 s poll + start time, no relaunch
```

- Polling runs **only while the setup window is visible** and stops once `ready`.
- `com.apple.AXEnabledChanged` also triggers `refresh()` on grant (unless the user paused Mouseless from the menu).
- There is no relaunch path anymore (the old `/bin/sh sleep 0.5; open` workaround is gone).
- `AccessibilityManager.openAccessibilitySettings()` calls `AXIsProcessTrustedWithOptions(prompt: true)` first so the
  app appears in the list, then opens the pane.

## Code identity, TCC and distribution

TCC remembers a grant for a **code identity** (bundle id `com.phil.mouseless` + the signature's designated
requirement), not for a path.

- **Ad-hoc signed builds** (every release today, [ADR 0004](../decisions/0004-ad-hoc-signing.md)) have a designated
  requirement equal to their cdhash. Each new build is a new identity. After an update the Accessibility switch can
  still show "on" while `AXIsProcessTrusted()` returns false or the tap fails. Fix: remove the entry (−) and add it again,
  or `tccutil reset Accessibility com.phil.mouseless`. Input Monitoring is the TCC service `ListenEvent`
  (`tccutil reset ListenEvent com.phil.mouseless`).
- **Local Xcode builds** are signed per `Configs/Signing.xcconfig`: ad hoc by default (every rebuild is a new identity,
  re-grant after rebuilding), or with your Apple Development team via a git-ignored `Configs/Local.xcconfig`
  (identity survives rebuilds). Switching between Xcode builds, CI artifacts and `/Applications` copies creates separate entries. Remove stale
  ones when debugging permission issues.
- **App Translocation:** a quarantined app launched from Downloads or a disk image runs from a random
  `/AppTranslocation/` path. `AccessibilityManager.isRunningFromAppTranslocation` detects it; the setup guide asks the
  user to move the app to `/Applications` (also checked: `isRunningFromApplications`).
- **Gatekeeper:** builds are not notarized. On current macOS the only way to open them is System Settings → Privacy &
  Security → *Open Anyway* (the Finder right-click bypass was removed in macOS 15).
- **Usage strings** (`mouseless/Resources/Info.plist`): `NSAccessibilityUsageDescription`, `NSInputMonitoringUsageDescription`;
  `LSUIElement = true` (no Dock icon).
- **Test host:** unit tests run inside a separately built `mouseless.app`; it needs its own grant for the opt-in
  real-app harness (see [testing.md](../engineering/testing.md)).

## Runtime Behavior

### Accessibility Revoked While Running

`DistributedNotificationCenter` posts `com.apple.AXEnabledChanged`. On revocation `AppDelegate`:

- stops the runtime (`accessibilityPermissionRevoked`: cancels the active mode, releases any drag, disables the tap);
- opens the setup guide on the Accessibility step (non-modal, no alert);
- resumes automatically when trust returns — no relaunch.

### Sleep and termination

- `NSWorkspace.willSleepNotification` cancels the active interaction and releases any drag before sleep.
- `applicationWillTerminate` performs the same release through runtime stop before process exit.
- Event-tap timeout/user disable and Mach-port invalidation also release an active drag before re-enable or shutdown.

See [Interaction session lifecycle](interaction-lifecycle.md) for the complete cleanup matrix.

### Secure Input

When macOS enables Secure Input, the event tap stops receiving usable keyboard input.

Current behavior:

- This is treated as a system limitation, not an app error
- `EventTapManager.handleEvent` re-enables the tap on `tapDisabledByUserInput` and `tapDisabledByTimeout`
- Password fields and similar secure contexts still remain a practical no-input zone

---

## Code References

- Startup decision: [mouseless/App/AppDelegate.swift](../../mouseless/App/AppDelegate.swift)
- Permission state machine: [mouseless/App/PermissionFlow.swift](../../mouseless/App/PermissionFlow.swift)
- Permission helpers: [mouseless/App/AccessibilityManager.swift](../../mouseless/App/AccessibilityManager.swift)
- Setup guide UI: [mouseless/UI/Onboarding/](../../mouseless/UI/Onboarding/)
- Event tap startup: [mouseless/Engine/EventTapManager.swift](../../mouseless/Engine/EventTapManager.swift)

---

## Troubleshooting

**Setup guide appears immediately**
→ Accessibility is not trusted yet, the guide was never completed, or it was forced via
`-MouselessForceOnboarding YES`.

**Accessibility is granted, but Mouseless still cannot start**
→ The guide switches to Input Monitoring help after two failed tap attempts. If the entry is stale (app moved or
re-signed), remove it with − or run `tccutil reset Accessibility com.phil.mouseless`, then grant again.

**Nothing happens when pressing the hint key on "Click Me" during practice**
→ The activation keys must be held while pressing the hint key. Zero hints or an unresponsive app show a short HUD.

**`AXUIElement` calls return `AXErrorCannotComplete -25211`**
→ App Sandbox is enabled somewhere in the target configuration. It must be off.

**Keyboard control stops in password fields**
→ Secure Input. Expected macOS behavior.
