# Architecture decision records

> read_when: you want to know *why* something is built the way it is, before changing it.

Short records: context, decision, consequences. Reconstructed on 2026-11-01 from code (`f284bae`), commit history and
the earlier audits; dates are when the decision became visible in code, not meeting minutes. Add a new record instead
of rewriting an accepted one; mark the old one *Superseded by NNNN*. Commit hashes in these records and in
measurement notes refer to the private pre-publication history; the public history starts at 1.0.0.

| # | Decision | Status |
|---|---|---|
| [0001](0001-app-sandbox-off.md) | App Sandbox off | Accepted |
| [0002](0002-session-event-tap-on-main.md) | Active session-level event tap on the main run loop | Superseded by 0011 |
| [0003](0003-ax-actor-custom-executor.md) | Accessibility in one actor on a custom serial executor, 0.1 s per-handle timeout | Accepted |
| [0004](0004-ad-hoc-signing.md) | Ad-hoc signing instead of Developer ID (for now) | Superseded by 0015 |
| [0005](0005-vim-experimental-default-off.md) | VIM mode experimental and default-off | Accepted |
| [0006](0006-appkit-hint-overlay.md) | AppKit/CoreText drawing for the hint overlay, SwiftUI elsewhere | Accepted |
| [0007](0007-settings-persistence.md) | Settings in `UserDefaults` via `@AppStorage` + JSON blobs | Accepted, to be replaced |
| [0008](0008-activation-model.md) | Activation: right ⌥, exact entry rule, tap for hints, key-up pairing | Accepted |
| [0009](0009-pointer-geometry-and-motion.md) | Pointer: typed coordinate spaces, display-link motion model, real events, one click engine | Accepted |
| [0010](0010-ci-gate-and-test-hermeticity.md) | CI gate = `bin/gate`, pinned tools, inert test host, no desktop state in gate tests | Accepted |
| [0011](0011-event-tap-thread.md) | Event taps on their own thread; pure router behind a Mutex; effects FIFO to main; mouse listen-only | Accepted |
| [0012](0012-settings-and-menu-bar-design.md) | Settings: task-based sidebar pages + search over an `@Observable` facade; menu bar popover built on open, updated in place | Accepted; menu bar part superseded by 0013 |
| [0013](0013-menu-bar-native-menu.md) | Menu bar: native `NSMenu` (bar stays visible, native items act, SwiftUI only displays) | Accepted |
| [0014](0014-sparkle-updates.md) | Updates: Sparkle 2, EdDSA-signed appcast as GitHub release asset, version from the tag | Accepted |
| [0015](0015-developer-id-notarization.md) | Releases: Developer ID, notarized, universal; own Homebrew tap | Accepted |

Template:

```markdown
# NNNN · Title
Status: Proposed | Accepted | Superseded by NNNN · Date: YYYY-MM-DD
## Context
## Decision
## Consequences
## References
```
