# 0008 · Activation model: right ⌥, exact match, tap for hints

Status: Accepted · Date: 2026-11-01

> read_when: changing activation keys, command-layer routing, tap-to-hint, or the activation defaults/migration.

## Context

Until settings v2 the command layer was open whenever `(flags & mask) == mask` held (superset match) and the code
default was plain ⌥. On every layout that broke typing and shortcuts the moment a key was bound:

- DE: `⌥E` €, `⌥L` @, `⌥5` [, `⌥Space` non-breaking space, `⌥Q` «; US: dead keys `⌥E` ´, `⌥U` ¨, `⌥I` ˆ.
- `⌘⌥I` (browser DevTools), `⌘⌥V` (Finder move), `⌘⌥Space` (Finder search), `⌘⌥B`, `⌘⌥F`, `⌘⌥S`.

The setup guide (Paket 04) worked around it by recommending `⌃⌥`, which is the default base of Rectangle and Magnet
(`⌃⌥←→↑↓`, `⌃⌥Return`, `⌃⌥C D E F G T U I J K`, `⌃⌥=`/`-`; their documented defaults, not
re-checked live) and VoiceOver's modifier. Hint Mode also needed a bound key
(`F`) and a two-step chord.

## Decision

1. **Two rules, modeled separately** (`ActivationModifierSet`, `Input/ActivationModifiers.swift`):
   - *Entry rule* (`allowsEntry`): with `ActivationMatchPolicy.exact` (default) exactly the configured ⇧⌃⌥⌘ must be
     held — nothing more. Caps Lock, Fn, numeric pad, help and non-coalesced bits are ignored (arrow keys carry Fn +
     numeric pad). `.superset` keeps the old behavior as an expert option (Settings → General → Activation).
   - *In-layer rule* (`allowsStaying`): once open, the layer survives an added ⇧ (reserved as precision modifier for
     [Paket 05](../release-1.0/05-cursor-motion-engine.md)); an added ⌘, ⌃, foreign ⌥ or the other side of a
     configured key closes it, stopping motion.
2. **Sides.** `ModifierSide` (`either`/`left`/`right`) is checked against the device-dependent bits from
   `IOKit/hidsystem/IOLLEvent.h` (verified in the macOS 26 SDK): `NX_DEVICELCTLKEYMASK 0x1`, `LSHIFT 0x2`,
   `RSHIFT 0x4`, `LCMD 0x8`, `RCMD 0x10`, `LALT 0x20`, `RALT 0x40`, `RCTL 0x2000`. A one-sided requirement fails
   closed when an event carries no device bit (synthesized by other tools) or both sides are down.
3. **Default: right ⌥.** On macOS both ⌥ keys type the same characters, so the left ⌥ keeps €, @, accents and every
   ⌥ shortcut; the right ⌥ sits under the right thumb and no common tool uses it alone. Hint Mode no longer needs a
   chord: **tap** the activation keys alone (`ActivationGestureDetector`, default 220 ms, Settings 120–500 ms) to show
   hints, tap again to hide them; **hold** for the command layer.
4. **Tap recognition is a pure value state machine** fed by the router with classified flag changes and a timestamp
   from an injected clock (`CACurrentMediaTime`; CGEvent timestamps are 0 for synthesized events and not reliably
   nanoseconds). No timers, no work beyond a few bit operations. It is cancelled by any key-down (incl. auto-repeat),
   mouse button/scroll, a foreign modifier, tap re-enable; Secure Event Input (`IsSecureEventInputEnabled`) vetoes the
   tap because password fields hide key-downs from the tap. Tap detection always uses the exact rule.
5. **Key-down/key-up pairing.** Every key-down the layer consumes is remembered (`KeyCodeSet`, allocation-free); its
   key-up and later auto-repeats are consumed even after the modifier was released or the mode changed. A fresh
   key-down of a remembered key (key-up lost while the tap was disabled) heals the set. Key-ups of presses the app saw
   pass.
6. **Migration v2** (`SettingsMigration`): stored plain ⌥ cannot be told apart from the old default —
   `loadActivationModifiers` wrote it on first launch, and `onboardingCompleted` is also set for old installs by v1 —
   so it becomes right ⌥ (same key family; left ⌥ users get typing back). Any other stored choice is kept with
   `side = either`. Exact matching applies to everyone. Legacy `selectedModifier` is folded in. Users who finished
   setup get a one-time launch HUD and a dismissible menu bar card (`activationChangeNotice`).

## Conflict review of the presets

| Preset | Typing (DE/US) | ⌘⌥ app shortcuts | Rectangle / Magnet | Raycast / Alfred | VoiceOver | Zoom (`⌥⌘8`, `⌥⌘=`) |
|---|---|---|---|---|---|---|
| **Right ⌥** (default) | left ⌥ unaffected; right-⌥ characters of *bound* keys are taken | pass (⌘ added) | pass (⌃ added) | `⌥Space` via **left** ⌥ passes; via right ⌥ it clicks | pass (⌃ added) | pass |
| ⌃⇧ | unaffected | pass | pass | pass | pass | pass |
| ⌃⌥ | unaffected | pass | **bound letters taken** (`⌃⌥F/G/E/U/I/…`) | pass | **conflicts** (hidden as preset while VoiceOver runs) | pass |
| Either ⌥ | **bound letters taken** (€ @ dead keys) | pass | pass | `⌥Space` clicks | pass | pass |

macOS system shortcuts with ⌘, ⌃ or Fn (Spotlight `⌘Space`, Mission Control `⌃↑`, window tiling `Fn⌃`) always carry
a modifier that is not part of right ⌥, so they pass. Settings warns per binding when the activation is either-sided
and the combination types a character or dead key in the active layout (UCKeyTranslate with modifier state) or is a
common app/system/window-manager shortcut (`KeyBindingAdvisor`, a hint table — not a registry).

## Consequences

- Command layer is now a state with explicit entry/exit (`updateCommandLayer`, `leaveCommandLayer`); releasing it
  stops motion immediately instead of letting held keys keep moving.
- Touch typists who type `⌥`-characters of *bound* keys with the right ⌥ must switch to the left ⌥ (or pick another
  preset). Keyboards without a right ⌥ (some compact/external layouts): the setup guide says so and offers ⌃⇧; the
  live key check shows "That's the left one" when the wrong side is pressed.
- One-sided matching needs device bits. Remapping tools that synthesize modifier events without them (rare) only
  work with `either`. Karabiner-Elements posts through a virtual HID keyboard and should report them — not
  live-verified.
- Routing stays synchronous on the main run loop ([0002](0002-session-event-tap-on-main.md)); the detector and the
  matchers are value types that move to a tap thread unchanged in [Paket 06](../release-1.0/06-event-tap-threading.md).
- Tap is not a toggle/latch for users who cannot hold keys; that remains [Paket 09](../release-1.0/09-accessibility.md).

## References

- `Input/ActivationModifiers.swift`, `Input/ActivationGestureDetector.swift`, `Engine/EventTapManager+Activation.swift`
- `Settings/SettingsMigration.swift` (v2), `Keyboard/KeyboardLayout.swift`, `Keyboard/KeyBindingAdvisor.swift`
- Tests: `ActivationModifierSetTests`, `ActivationGestureDetectorTests`, `EventTapActivationRoutingTests`,
  `KeyBindingEditingTests`, `SettingsMigrationTests`
- [Paket 02](../release-1.0/02-activation-defaults-input-conflicts.md)
