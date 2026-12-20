# Changelog

Notable changes to Mauslos. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versions
follow [Semantic Versioning](https://semver.org). User-facing release notes per version live in
`landing/src/data/releases/` ([releasing guide](docs/engineering/releasing.md#release-notes)).

## [Unreleased]

## [1.0.0] - 2026-12-20

### Added

- **Exact, side-aware activation:** the right ⌥ on its own opens the command layer; the left ⌥ keeps typing `€`, `@`
  and accents, and `⌘⌥` / `⌃⌥` shortcuts reach their apps. Tap the key alone to toggle hints.
- **Setup guide** without relaunch: Accessibility, activation key with a live check, a practice step, launch at login.
- **Drag:** pick a source and a target by hint or grid cell; Mauslos plays a hardware-like drag. Toggle drag for
  drop zones that only appear while dragging.
- **Grid Mode** rebuilt as a native overlay with progressive steps, an intent strip after a short hesitation, and
  `Space` click echo for double and triple clicks.
- **Settings window** with sidebar and search, and a native menu bar menu that lists the current bindings.
- **Updates through Sparkle:** a daily check (you are asked first), *Check for Updates…* in the menu bar menu and
  Settings → General; updates are EdDSA-signed and come from GitHub Releases.
- Several keys per action, with conflict confirmation and per-action reset; key labels follow the keyboard layout
  live.
- Feedback HUD (announced to VoiceOver) when a hint scan finds nothing or fails.
- German localization for the setup guide, menu bar, HUD and Settings.
- App icon.
- **Signed and notarized** with a Developer ID: no Gatekeeper workaround, and the Accessibility grant survives updates.
- Homebrew: `brew install --cask smponi/tap/mauslos`. Universal app for Apple silicon and Intel.

### Changed

- **Pointer movement moved to the vim keys `H` `J` `K` `L`** (from `Y` `U` `I` `O`); existing default bindings migrate
  automatically.
- Pointer motion is time-based on the display clock: slow start for precision, acceleration on hold, `⇧` for fine
  control, the same speed at 60 and 120 Hz; the pointer posts real mouse-move events, so hover effects react.
- Keyboard decisions run on a dedicated event-tap thread and never wait for the main thread; mouse events go through
  a separate listen-only tap.
- Faster Action Mode: search runs off the main thread, latest query wins.
- Faster hints in Electron and Chromium apps.
- The app is called `Mauslos.app` with bundle id `com.smponi.mauslos`; the version comes from the release tag.
  Settings and the Accessibility grant of preview builds (`com.phil.mauslos`) are not carried over.
- Debug overlay is off by default; `F`, `G`, `S` open Hint, Grid and Scroll Mode by default.
- VIM mode is an explicit, off-by-default experimental preview.

### Fixed

- Multi-monitor: typed coordinates, per-display overlays and Grid on the display under the cursor fix clicks and
  movement on displays above or beside the main one.
- Hints no longer target stale elements; every click re-validates its target first.
- A key used by the command layer no longer leaks its key-up or auto-repeat to the app.
- Drags post click state and deltas like a hardware drag; every exit path releases the mouse button exactly once.
- Action Mode uses native text editing (copy, paste, undo, word deletion).

### Project

- Open-sourced under the GPL-3.0-only, with contributing guide and code of conduct.
- Source tree organized by layer and feature; CI runs the same `bin/gate` as local development.

[Unreleased]: https://github.com/Smponi/mauslos/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/Smponi/mauslos/releases/tag/v1.0.0
