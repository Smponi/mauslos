# Mouseless for macOS

Mouseless is a native macOS menu bar app that lets you click, drag and scroll with the keyboard. Hold an activation
key, then label every clickable control (**Hint**), jump through a screen grid (**Grid**), search everything you can
click or every menu command (**Action**), or pick a scroll area and drive it (**Scroll**).

**Status: pre-1.0, active development.** Builds are not notarized, there is no auto-update, and some known issues
(listed below) affect daily use. The 1.0 plan lives in [`docs/release-1.0/`](docs/release-1.0/README.md).

## Requirements

- macOS 26 (Tahoe) or later — the UI uses Liquid Glass APIs.
- Accessibility permission (required). Input Monitoring only if macOS refuses the keyboard tap anyway.
- Must run outside the App Sandbox (it is not an App Store app).

## Install

There is no signed release yet. Either build from source (below) or use an ad-hoc signed zip from GitHub Releases.

1. Move `mouseless.app` to `/Applications` **before** first launch. Launching from Downloads or a mounted image runs
   it from a randomized *App Translocation* path, and the Accessibility grant will not stick. The setup guide warns
   when that happens.
2. First launch of a downloaded build: macOS blocks it (not notarized). Open **System Settings → Privacy & Security**,
   scroll down, click **Open Anyway** next to the Mouseless message, confirm. (The old "right-click → Open" bypass
   no longer works on current macOS.)
3. The setup guide opens: Welcome → Accessibility → Activation Keys → Practice → Done. Grant Accessibility in the
   System Settings pane it opens; Mouseless notices within about a second and starts — no relaunch.

**After every update** (each new build has a new ad-hoc code identity): if keys stop working although the
Accessibility switch is still on, remove Mouseless from the Accessibility list with **−** and add it again, or run
`tccutil reset Accessibility com.phil.mouseless`. Details: [Troubleshooting](docs/user/troubleshooting.md).

## Using it

The activation key is the **right Option key** (`⌥` right of the space bar):

- **Tap** it alone — hints appear on every clickable control. Type a hint to click; tap again to hide them.
- **Hold** it and press a bound key — move, click, scroll, open a mode.

Only the right ⌥ on its own counts: the left ⌥ keeps typing `€`, `@` and accents, and shortcuts with more modifiers
(`⌘⌥I`, `⌃⌥←`) reach your apps. No right ⌥ on your keyboard? Pick Control + Shift in the setup guide or in
Settings → General → Activation.

Default bindings (physical key positions; labels follow your keyboard layout):

| Key (US position) | Action |
|---|---|
| `F` | Hint Mode |
| `G` | Grid Mode |
| `A` | Action Mode |
| `S` | Scroll Mode |
| `Y` `U` `I` `O` | Move cursor left / down / up / right |
| `Space`, `Q` | Left click |
| `E` | Right click |
| `B`, `V` | Scroll actions bound to `scrollUp` / `scrollDown` — direction naming is inconsistent today, see Known issues |

Everything is rebindable in **Settings → Controls** — several keys per action, with a confirmation before a key moves
from one action to another and a reset per action or for all; drag variants of Hint/Grid and double-click are
available but unbound by default. The menu bar popover shows the active bindings and reopens the setup guide.

Mode-by-mode guide with examples: [docs/user/modes.md](docs/user/modes.md). Quick start:
[docs/user/quick-start.md](docs/user/quick-start.md).

## Privacy

Mouseless reads other apps' UI structure (roles, frames, labels) through the macOS Accessibility API only when you
activate a mode — plus an idle pre-scan of the frontmost app to make Hint Mode fast. Nothing is stored on disk except
your settings, and the app contains no networking code. Logging is off by default and never records UI text.
Full statement: [docs/user/privacy.md](docs/user/privacy.md).

## Known issues

- **Multiple displays:** cursor clamping and Grid targeting mix two coordinate systems; on a display above/below the
  main one, or with a different height, the cursor can land in the wrong place.
- **Right ⌥ + a bound letter acts instead of typing** that letter's ⌥-character — type those with the left ⌥.
- **Scroll direction naming** for the `B`/`V` actions and the Settings labels disagree.
- **Accessibility grant breaks after each update** (ad-hoc signing). Notarized Developer ID builds are planned.
- **Secure Input** (password fields, some terminals) blocks all keyboard interception — a macOS rule.
- **Electron/Chromium apps** expose incomplete trees; Mouseless enables their accessibility mode, which can cost
  CPU in those apps.
- **Keys typed before hints appear** are dropped.
- **VIM mode** is an experimental preview, off by default, and can trigger duplicated actions.

Full list with causes and plans: [docs/engineering/known-issues.md](docs/engineering/known-issues.md).

## Build from source

```bash
xcodebuild build -scheme mouseless -destination 'platform=macOS'
xcodebuild test -scheme mouseless -destination 'platform=macOS'
swiftlint lint --strict
swiftformat . --lint
bin/check-doc-refs
```

Requires Xcode 26. No third-party dependencies.

## Documentation

- [User guide](docs/user/README.md) — quick start, modes, troubleshooting, privacy
- [Architecture](ARCHITECTURE.md) — how it works and why
- [Documentation index](docs/README.md) — every engineering doc with status and when to read it
- [Agent guide](AGENTS.md) — build facts, module map, invariants (also for humans)
- [Releasing](docs/RELEASING.md)
