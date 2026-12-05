# 0001 · App Sandbox off

Status: Accepted · Date: 2025-12 (project start)

## Context

Mouseless must read the UI of whatever app is frontmost (`AXUIElementCreateApplication(pid)`, attribute reads,
actions, hit-tests) and install a session-wide event tap. Inside the App Sandbox, cross-process Accessibility calls
fail with `AXErrorCannotComplete (-25211)`; there is no entitlement that grants general AX access to other apps.

## Decision

Build without the sandbox: `ENABLE_APP_SANDBOX = NO` in both app configurations; no entitlements file.
Hardened Runtime stays enabled in the project (`ENABLE_HARDENED_RUNTIME = YES`).

## Consequences

- No Mac App Store distribution, ever, for this architecture. Distribution is direct download (+ Homebrew cask).
- Trust has to come from code signing and notarization instead ([0004](0004-ad-hoc-signing.md)).
- The app can technically reach the file system and network; the privacy promise ([user/privacy.md](../user/privacy.md))
  rests on the code containing no such paths — keep it that way and keep logging content-free.
- Symptom checklist: any `-25211` from AX calls means a sandboxed configuration slipped in (test host, new target,
  helper).

## References

- [permissions.md](../architecture/permissions.md) · `mouseless.xcodeproj/project.pbxproj` (`ENABLE_APP_SANDBOX`)
- Apple: [AXUIElement](https://developer.apple.com/documentation/applicationservices/axuielement)
