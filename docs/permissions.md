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
- **Current behavior:** Mouseless does not preflight this separately on launch; missing Input Monitoring is usually discovered only when event tap creation fails
- **Info.plist key:** `NSInputMonitoringUsageDescription`
- **Settings URL:** `x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_InputMonitoring`

---

## Not Required

- Screen Recording: not used
- Camera / Microphone: not used
- App Sandbox: must remain off, otherwise cross-process `AXUIElement` IPC fails with `AXErrorCannotComplete -25211`

---

## Current Startup Flow

This section documents the code as it exists today.

```
App launches
    │
    ▼
AXIsProcessTrusted()?
    │
    ├── No
    │     │
    │     ├── AppDelegate shows onboarding window
    │     ├── Onboarding offers:
    │     │     - Open System Settings (Accessibility)
    │     │     - Check Again
    │     └── After Accessibility is granted:
    │           "Restart & Get Started" relaunches the app
    │
    └── Yes
          │
          ▼
      AppDelegate.startEventTap()
          │
          ▼
      CGEvent.tapCreate(...)
          │
          ├── success → Mouseless starts normally
          └── nil     → permission alert with:
                        - Open Accessibility Settings
                        - Open Input Monitoring
```

---

## Important Reality Notes

- `AccessibilityManager.requestAccess()` exists, but the current app flow does not call it during startup
- The current onboarding flow is Accessibility-first; it does not proactively walk the user through Input Monitoring
- Input Monitoring problems are surfaced later through the startup failure alert in `AppDelegate.showPermissionAlert()`
- The onboarding relaunch uses a shell `sleep 0.5; open "$0"` workaround so macOS actually starts a new instance after termination

---

## Runtime Behavior

### Accessibility Revoked While Running

`DistributedNotificationCenter` posts `com.apple.AXEnabledChanged`.

Current behavior in `AppDelegate.setupAccessibilityObserver()`:

- If trust is revoked, Mouseless cancels the active mode, releases any active drag, and stops the event tap
- The app shows an alert and offers to open Accessibility Settings
- Re-granting permission still requires a relaunch for a clean restart path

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

- Startup decision: [mouseless/AppDelegate.swift](../mouseless/AppDelegate.swift)
- Permission helpers: [mouseless/Core/AccessibilityManager.swift](../mouseless/Core/AccessibilityManager.swift)
- Onboarding UI: [mouseless/UI/OnboardingWindow.swift](../mouseless/UI/OnboardingWindow.swift)
- Event tap startup: [mouseless/Core/EventTapManager.swift](../mouseless/Core/EventTapManager.swift)

---

## Troubleshooting

**Onboarding appears immediately**
→ Accessibility is not trusted yet, or the app was relaunched before the setting fully applied.

**Accessibility is granted, but Mouseless still cannot start**
→ Check Input Monitoring next. Current code surfaces this through the startup alert after `CGEvent.tapCreate` fails.

**`AXUIElement` calls return `AXErrorCannotComplete -25211`**
→ App Sandbox is enabled somewhere in the target configuration. It must be off.

**Keyboard control stops in password fields**
→ Secure Input. Expected macOS behavior.
