# Permissions Reference

**Read when:** debugging a tap that fails to start, understanding TCC requirements, or adding permission-related UI.

---

## Required Permissions

### Accessibility

- **TCC category:** `Privacy_Accessibility`
- **Why:** Both `CGEventTap` (keyboard) and `AXUIElement` (UI scanning) require this.
- **Check:** `AXIsProcessTrusted()` — returns `true` when granted.
- **Prompt:** Call `AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt: true])` to surface the system dialog.
- **Settings URL:** `x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility`

### Input Monitoring

- **TCC category:** `Privacy_InputMonitoring`
- **Why:** On macOS 10.15+, `CGEventTap` at `.cgSessionEventTap` is gated by a *separate* Input Monitoring TCC check, independent of Accessibility. Without it, `CGEvent.tapCreate` returns `nil` even when Accessibility is granted.
- **Info.plist key:** `NSInputMonitoringUsageDescription` — required for the system to prompt the user.
- **Settings URL:** `x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_InputMonitoring`

---

## Not Required

| Permission | Status | Reason |
|------------|--------|--------|
| Screen Recording | Not required | Mouseless uses AX metadata (roles, positions, titles), not pixel data. |
| App Sandbox | Must be OFF | Sandbox blocks cross-process `AXUIElement` IPC with `AXErrorCannotComplete -25211`. |
| Camera / Microphone | Not required | Not used. |

---

## Permission Flow

```
App launches
    │
    ▼
AXIsProcessTrusted()?
    │
    ├── No → requestAccess() + showOnboarding()
    │             │
    │             ▼
    │         User grants Accessibility in System Settings
    │             │
    │             ▼
    │         "Restart & Get Started" → NSWorkspace.open(bundleURL) + terminate
    │             │
    │             ▼
    │         App relaunches → AXIsProcessTrusted() = true → startEventTap()
    │
    └── Yes → startEventTap()
                  │
                  ▼
              CGEvent.tapCreate(...)
                  │
                  ├── nil → logError + showPermissionAlert (Accessibility + Input Monitoring buttons)
                  │
                  └── ok → tap running ✓
```

---

## Runtime: `AXEnabledChanged`

`DistributedNotificationCenter` posts `com.apple.AXEnabledChanged` when the user toggles Accessibility in System Settings while the app is running.

`AppDelegate.setupAccessibilityObserver()` subscribes:
- Trust revoked → `eventTapManager.stop()` + alert to re-grant + open Settings.
- Trust re-granted → user must relaunch (CGEventTap cannot be re-created in the same process after revocation without restart).

---

## Troubleshooting

**`CGEvent.tapCreate` returns nil despite Accessibility being granted**
→ Check Input Monitoring in System Settings → Privacy & Security → Input Monitoring. Add Mouseless if missing.

**`AXUIElement` calls return `AXErrorCannotComplete -25211`**
→ App Sandbox is enabled. It must be OFF in the target's entitlements.

**Tap goes silent intermittently**
→ macOS disables the tap when Secure Input is active (password fields). This is expected. The tap re-enables itself on `tapDisabledByUserInput` / `tapDisabledByTimeout` events (handled in `EventTapManager.handleEvent`).

**Onboarding shows but user already granted Accessibility**
→ Input Monitoring may not be granted. Tap will fail silently in `startEventTap()` after onboarding completes — the `showPermissionAlert` will surface the Input Monitoring button.
