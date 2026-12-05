# VIM Mode

**Read when:** modifying VIM product policy/defaults, preference migration, runtime ownership, secure-focus
interception, leader sequences, key routing, Settings warning, or indicator UI.

Key files: `Features/VIM/VIMModeController.swift`, `Features/VIM/SecureFocusMonitor.swift`, `Features/VIM/VIMTypes.swift`,
`Features/VIM/VIMIndicatorWindow.swift`.

## Product status and release policy

VIM is an **experimental V2 preview**, not a production-ready V1 feature. It is disabled for a fresh installation.
Settings names the toggle **Enable Experimental VIM Mode** and warns that the feature can cause unexpected behavior,
including duplicated actions; a production-ready redesign is planned for V2.

The V1 core is Hint, Grid, Action, Scroll, and the stable runtime. Duplicate leader actions remain a known VIM risk: some leader actions
can travel through both the delegate and returned-effect paths. This task does not repair that behavior. The explicit,
default-off preview may ship alongside V1, but that is a mandatory blocker before VIM itself can be declared
production-ready in V2.

### Default and migration

- No stored `vimModeConfigData`, or an undecodable value: load `VIMModeConfig.default`, where `enabled == false`.
- Existing decodable configuration with `enabled == true`: preserve that explicit opt-in; never silently reset it.
- User disables the preview: persist `false`, synchronously quiesce VIM resources, then drain cancelled focus work.
- User opts in again: create exactly one fresh VIM controller/resource set.

### Runtime invariants

1. Construction is side-effect free; a disabled preference does not create a VIM controller.
2. Disabled means no secure-focus observer/read/retry/watchdog work, workspace observer, wake observer, or leader timer.
3. A running input session plus explicit opt-in owns exactly one VIM resource set.
4. Repeated settings refresh is idempotent. Disable deactivates once and drains the retired controller before the
   settings-change operation completes.
5. Runtime stop remains the terminal owner and drains both the current and any retired VIM controller.

---

## State Machine

```
Insert (default)
    │
    ├── ⌥Esc (modifier configurable) ──→ Normal   (passes through if focus is secure/unknown)
    │                                     │
    │                                     ├── ESC ──→ Insert
    │                                     ├── h/j/k/l ──→ cursor movement (continuous via tick())
    │                                     ├── Space (leader key) ──→ Pending(sequence)
    │                                     │       │
    │                                     │       ├── h ──→ Hint Mode
    │                                     │       ├── g ──→ Grid Mode
    │                                     │       ├── a ──→ Action Mode
    │                                     │       ├── timeout (1.0s) ──→ Normal
    │                                     │       └── ESC ──→ Normal
    │                                     └── Cmd+anything ──→ pass through
    │
    └── Secure field detected ──→ stay Insert
```

States are defined in `VIMState`:
- `.insert` — keys pass through to the focused app unchanged.
- `.normal` — keys consumed; movement/actions active.
- `.pending(LeaderSequence)` — awaiting completion of a leader key sequence.

---

## `VIMEventResult` — What Each Case Means

Returned from `VIMModeController.handleKeyEvent(keyCode:flags:isKeyDown:)` and processed by `EventTapManager`:

| Case | EventTapManager action |
|------|----------------------|
| `.consumed` | Return `nil` — event dropped. |
| `.passThrough` | Fall through to classic mode handling. |
| `.enterHint` | Call `enterHintMode(inDragMode: false)`. |
| `.enterGrid` | Call `enterGridMode(inDragMode: false)`. |
| `.enterAction` | Call `enterActionMode()`. |
| `.enterHintDrag` | Call `enterHintMode(inDragMode: true)`. |
| `.enterGridDrag` | Call `enterGridMode(inDragMode: true)`. |
| `.enterScroll` | Call `enterScrollMode()`. |
| `.movement(CGVector)` | Accumulate into `movementVectors[keyCode]`; start tick timer. |
| `.scroll(CGVector)` | Accumulate into `scrollVectors[keyCode]`; start tick timer. |
| `.action(VIMAction)` | Call `handleVIMAction(_:)` — one-shot click/scroll/drag/mode. |

---

## Leader Keys & Sequences

Default leader key: **Space** (keycode `0x31`), timeout **1.0 s**.

Default sequences (configurable in Settings → VIM tab):

| Keys | Action |
|------|--------|
| Space + `h` | Hint Mode |
| Space + `g` | Grid Mode |
| Space + `a` | Action Mode |

`LeaderAction.isPrefixOf(_:)` lets sequences be any length. The `gg` scroll-to-top in Scroll Mode is handled separately in `EventTapManager` (not via leader), using a 0.5 s timeout tracked with `pendingG`.

`VIMHandleResult` for pending: if no matching action found and sequence times out → back to `.normal`.

---

## Integration with EventTapManager

VIM is checked *before* classic mode handling in `handleEvent`:

1. Lazy creation: only a running input session with explicit opt-in creates and activates `VIMModeController`.
2. Skip VIM: if current mode is `.hint`, `.grid`, `.action`, or `.scroll` — those handlers take over.
3. Secure focus: `vimController.checkSecureFieldFocus()` forces `.insert` whenever focus is secure, unknown, expired,
   failed, registering, recovering, stopped, cancelled, or stale.
4. VIM Insert mode falls through to classic mode handling (modifier-triggered commands still work).
5. VIM Normal/Pending blocks all events except what VIM explicitly handles.

`SecureFocusMonitor` owns observation and recovery. It registers the current PID before the initial role read, updates
from focus notifications, rejects stale PID/generation results, and performs no periodic reads in stable Insert. A
30-second trust deadline while Normal/Pending detects lost notifications; expiry blocks first, then rebuilds the
observer. If Option+Esc arrives before a trustworthy non-secure result exists, the shortcut passes through unchanged.
Detailed invariants and counters: [Secure focus monitoring](secure-focus-monitoring.md).

---

## Auto-Insert Apps

Certain apps (terminals, editors) should always receive keystrokes in Insert mode. Configured via `VIMModeConfig.autoInsertBundleIDs`.

Default apps: Terminal, iTerm2, VS Code, VS Code Insiders, Neovim, MacVim.

`shouldAutoInsert(bundleID:)` also matches prefix patterns (e.g. `"com.microsoft.*"`).

---

## Indicator Window

`VIMIndicatorWindow` shows a pill with the current state (INSERT / NORMAL / PENDING).

- Position: `VIMIndicatorPosition` — top/bottom × left/center/right.
- Monitor: `VIMIndicatorMonitor` — primary, cursor, or focused window.
- Owned by runtime presentation and refreshed only while `MouselessRuntime` is running.
- State updates via `NotificationCenter.vimModeStateChanged` notification.
