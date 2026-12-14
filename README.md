<p align="center">
  <img src="docs/assets/readme/header.jpg" alt="Macro shot across a Mac display: orange Mauslos hint labels on every mailbox and message, sharp in the middle, melting into bokeh in front and behind" width="100%">
</p>

<h1 align="center">Mauslos</h1>

<p align="center">
  <b>The mouse is optional.</b><br>
  Click, drag and scroll on macOS without your hands leaving the keyboard.
</p>

<p align="center">
  <a href="https://github.com/Smponi/mauslos/releases"><img alt="Download" src="https://img.shields.io/github/v/release/Smponi/mauslos?style=flat-square&label=download&color=ff9500"></a>
  <a href="https://github.com/Smponi/mauslos/actions/workflows/ci.yml"><img alt="CI" src="https://img.shields.io/github/actions/workflow/status/Smponi/mauslos/ci.yml?branch=master&style=flat-square&label=CI"></a>
  <img alt="macOS 26+" src="https://img.shields.io/badge/macOS-26%2B-1d1d1f?style=flat-square&logo=apple">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-AppKit%20%2B%20SwiftUI-f05138?style=flat-square&logo=swift&logoColor=white">
  <a href="LICENSE"><img alt="License: GPL-3.0-only" src="https://img.shields.io/badge/license-GPL--3.0--only-3b82f6?style=flat-square"></a>
</p>

<p align="center">
  <a href="#install">Install</a> ·
  <a href="#five-ways-to-point">Modes</a> ·
  <a href="#using-it">Keys</a> ·
  <a href="docs/user/quick-start.md">Quick start</a> ·
  <a href="ARCHITECTURE.md">How it works</a>
</p>

---

<h3 align="center">Tap one key. Every button grows a label. Type two letters. Clicked.</h3>

Mauslos is a native menu bar app that turns the keyboard into a precise pointing device. Tap the right `⌥` and every
clickable control on screen gets a short label: type it, and Mauslos clicks. Hold the same key and your letter keys
move the pointer, click, scroll and open the other modes. Let go, and the keyboard types again.

It is built for people who live on the keyboard and for people whose hands hurt when they reach for the mouse.

## Five ways to point

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/assets/readme/hint-mode.jpg" alt="Hint Mode: orange two-letter labels on every button of a mail message">
      <p><b>Hint</b> &nbsp;·&nbsp; Labels every clickable control of the front app. Type a label to click it.</p>
    </td>
    <td width="50%" valign="top">
      <img src="docs/assets/readme/grid-mode.jpg" alt="Grid Mode: a keyed cell picked on a whiteboard, the pointer on it and a strip offering click, right-click and command-click">
      <p><b>Grid</b> &nbsp;·&nbsp; Two keystrokes jump the pointer anywhere: one picks a column, one a cell.</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/assets/readme/action-mode.jpg" alt="Action Mode: typing repl finds Reply and Reply All as menu commands and as on-screen buttons">
      <p><b>Action</b> &nbsp;·&nbsp; A search palette over every control and menu command you can see.</p>
    </td>
    <td width="50%" valign="top">
      <img src="docs/assets/readme/scroll-mode.jpg" alt="Scroll Mode: the sidebar, text and notes of a reader app each outlined with a one-letter label">
      <p><b>Scroll</b> &nbsp;·&nbsp; Pick a scroll area by label, then drive it with <code>j</code> <code>k</code> <code>d</code> <code>u</code>.</p>
    </td>
  </tr>
</table>

**Drag**, the fifth: pick a source, then a target, by label or grid cell, and Mauslos plays a real drag between them.

## Fast, private, small

| | |
|---|---|
| ⚡ **0.009 ms** | per key decision at p99 — on its own thread, so typing never waits for the UI (was 95.3 ms on main, [benchmark](docs/engineering/input-pipeline.md)) |
| 🖥️ **Display clock** | the pointer moves in step with your screen, up to 120 fps, and the clock sleeps unless a key is held |
| 🔒 **No telemetry** | nothing about you leaves your Mac; the only request is an update check you can turn off |
| 📦 **One dependency** | [Sparkle](https://sparkle-project.org) for updates; everything else is AppKit, SwiftUI and the Accessibility API |
| 🆓 **Free software** | GPL-3.0-only, every line on GitHub |

> [!TIP]
> **Why "Mauslos"?** It is German for *mouseless*: *Maus* is the mouse, *los* means free of it (say *mouse-lohs*).
> The name tells you where the app was made and what it believes: everyday work does not need a mouse. Your hands
> already rest on the keyboard; every trip to the mouse to press a button, scroll a page or drag a file is a detour.
> Mauslos takes the detour out.

> [!NOTE]
> **Builds are not notarized yet.** Updates arrive through Sparkle, but each one needs the Accessibility grant again;
> see [known limitations](#known-limitations) and the [roadmap](docs/roadmap.md).

## Requirements

- macOS 26 (Tahoe) or later.
- Accessibility permission. Input Monitoring only if macOS refuses the keyboard tap anyway.
- Runs outside the App Sandbox, so it is not (and cannot be) on the Mac App Store.

## Install

There is no notarized release yet. Build from source ([below](#build-from-source)) or download an ad-hoc signed zip
from [GitHub Releases](https://github.com/Smponi/mauslos/releases), then:

1. Move `Mauslos.app` to `/Applications` **before** the first launch. Launched from Downloads, macOS runs a
   randomized copy (*App Translocation*) and the Accessibility grant will not stick.
2. macOS blocks the first launch (not notarized): **System Settings → Privacy & Security**, scroll down,
   **Open Anyway**, confirm.
3. The setup guide opens. Grant Accessibility in the pane it opens; Mauslos notices within a second and starts,
   no relaunch needed.

> [!IMPORTANT]
> **After every update** each ad-hoc build is a new code identity to macOS. If keys stop working although the
> Accessibility switch is still on, remove Mauslos from the list with **−** and add it again, or run
> `tccutil reset Accessibility com.smponi.mauslos`. Details: [Troubleshooting](docs/user/troubleshooting.md).

## Using it

The activation key is the **right Option key** (`⌥` right of the space bar):

- **Tap** it alone: hints appear on every clickable control. Type a hint to click; tap again to hide them.
- **Hold** it and press a bound key: move, click, scroll, open a mode.

Only the right ⌥ on its own counts. The left ⌥ keeps typing `€`, `@` and accents, and shortcuts with more modifiers
(`⌘⌥I`, `⌃⌥←`) still reach your apps. No right ⌥ on your keyboard? Pick Control + Shift in the setup guide or in
Settings → Activation.

Default bindings while holding the activation key (physical key positions; labels follow your keyboard layout):

| Key | Action |
|---|---|
| `H` `J` `K` `L` | Move the pointer left / down / up / right (hold; add `⇧` for precision) |
| `Space`, `Q` | Left click |
| `E` | Right click |
| `F` | Hint Mode (same as tapping) |
| `G` | Grid Mode |
| `A` | Action Mode |
| `S` | Scroll Mode |
| `B`, `V` | Scroll (hold) |
| `Esc` | Leave any mode |

Everything is rebindable in **Settings → Keys**, several keys per action, with a confirmation before a key moves from
one action to another. Double click, toggle drag and the drag variants of Hint and Grid are available but unbound by
default. The menu bar menu always shows the current bindings.

Guides: [Quick start](docs/user/quick-start.md) · [Modes, key by key](docs/user/modes.md) ·
[Settings](docs/user/settings.md) · [Troubleshooting](docs/user/troubleshooting.md)

## Privacy

Mauslos reads other apps' UI structure (roles, frames, labels) through the macOS Accessibility API when you
activate a mode, plus an idle pre-scan of the front app so hints appear instantly. Nothing is stored except your
settings, and nothing about you leaves your Mac: the only request is an update check against GitHub, which you can
turn off. Logging is off by default and never
records UI text, typed keys or coordinates. Full statement: [Privacy](docs/user/privacy.md).

## Known limitations

- **Accessibility grant breaks after each update** (ad-hoc signing). Developer ID builds are the top
  [roadmap](docs/roadmap.md#distribution-and-updates) item.
- **Right ⌥ + a bound letter acts instead of typing** that letter's ⌥-character. Type those with the left ⌥.
- **Scroll direction naming** of the `B` / `V` actions and the Settings labels disagree; a fix is planned.
- **Keys typed before hints appear** are dropped.
- **Secure Input** (password fields, some terminals) blocks keyboard interception. That is a macOS rule.
- **Electron/Chromium apps** expose incomplete UI trees until Mauslos switches on their accessibility mode, which
  can cost CPU in those apps.
- **VIM mode** is an experimental preview, off by default.

Full list with causes: [known issues](docs/engineering/known-issues.md).

## Build from source

You need macOS 26+ and Xcode 27 (CI pins the exact version in [`tools/versions.env`](tools/versions.env)).

```bash
git clone https://github.com/Smponi/mauslos.git
cd mauslos
open mauslos.xcodeproj        # then Run (⌘R)
```

Xcode builds are signed "to run locally" out of the box, so macOS asks for Accessibility again after each rebuild.
To keep the grant across rebuilds, sign with your own team:
`cp Configs/Local.xcconfig.example Configs/Local.xcconfig` and set `DEVELOPMENT_TEAM`.

Before you open a pull request, run the gate, the same command CI runs:

```bash
bin/install-tools               # pinned SwiftLint, SwiftFormat, shellcheck, actionlint → .tools/bin
bin/gate                        # lint, format, docs, scripts, workflows, tests, Release build
```

## Contributing

Contributions are welcome: bug reports with the app and macOS version, verification on hardware the tests can't
cover (multiple displays, ProMotion, non-US layouts), and code. Start with [CONTRIBUTING.md](CONTRIBUTING.md).

Where to read next:

- [ARCHITECTURE.md](ARCHITECTURE.md): how it works and why, with diagrams
- [docs/](docs/README.md): every engineering doc, the [decision records](docs/decisions/README.md) and the
  [roadmap](docs/roadmap.md)
- [AGENTS.md](AGENTS.md): build facts, module map and invariants in one page (written for coding agents, useful for
  humans)

Please follow the [Code of Conduct](CODE_OF_CONDUCT.md). Found a security problem? Report it privately via
[Security → Report a vulnerability](https://github.com/Smponi/mauslos/security/advisories/new), not as an issue.

## License

Mauslos is free software under the [GNU General Public License, version 3 only](LICENSE)
(SPDX: `GPL-3.0-only`). You may use, study, share and modify it; if you distribute a modified version, it must stay
under the same license.

---

<p align="center"><sub>Made in Germany for hands that would rather stay on the keyboard.</sub></p>
