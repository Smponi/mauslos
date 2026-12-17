# Quick start

## 1. Install

With Homebrew:

```bash
brew install --cask smponi/tap/mauslos
```

Or by hand:

1. Download `Mauslos-X.Y.Z.zip` from the [latest release](https://github.com/Smponi/mauslos/releases/latest) and
   unzip it.
2. Put `Mauslos.app` in **/Applications** (or `~/Applications`) before you open it. Opening it straight from
   Downloads can run a temporary, randomized copy (*App Translocation*) and the permission you grant will not stick.

Then open Mauslos. It is signed and notarized, so macOS only asks whether you want to open an app from the internet.
Mauslos has no Dock icon: look for the cursor symbol in the menu bar.

## 2. Setup guide

The guide opens automatically on first launch (and whenever Accessibility access is missing). Reopen it any time:
menu bar icon → **Setup Guide…**.

1. **Welcome.**
2. **Accessibility.** Click the button to open System Settings, switch Mauslos on (or drag the tile from the guide
   into the list). Keep the guide open: it checks every second and continues by itself — no restart. If it keeps
   waiting although the switch is on, see [Troubleshooting](troubleshooting.md#permission-is-on-but-nothing-works).
3. **Activation key.** The guide recommends the **right Option key** and shows a live check: press it and its key
   cap lights up; press the left one and the guide tells you. The left ⌥ keeps typing `€`, `@` and accents.
   No right ⌥? Choose **Control + Shift**. (With VoiceOver on, Control + Option is not offered — it is VoiceOver's.)
4. **Practice.** Tap the right ⌥, then type the letters shown on the **Click Me** button. A real hint click completes
   the step (a mouse click does not count). You can skip it.
5. **Done.** A cheat sheet of your bindings and an optional *Launch at Login* switch.

## 3. Your first minute

| Do this | What happens |
|---|---|
| Tap right `⌥` | Letters appear on every clickable control of the front app (tap again to hide) |
| Type the letters of a control | Mauslos checks the control is still there, moves the pointer, clicks |
| Hold right `⌥`, hold `H` / `J` / `K` / `L` | Pointer moves left / down / up / right (vim keys) |
| Hold right `⌥`, press `Space` | Left click at the pointer (`Q` also clicks, `E` right-clicks) |
| Hold right `⌥`, press `A` | Search box with every control and menu command; type, then `Return` |
| Hold right `⌥`, press `G` | Screen grid: one key picks a column, one key picks a cell |
| Hold right `⌥`, press `F` | Hints, the same as tapping |
| `Esc` | Leaves any mode |

Keys are physical positions (US names); on QWERTZ the menu bar and Settings show your labels (`Z` where US has `Y`).

Next: [all modes in detail](modes.md).

## 4. Update and uninstall

Mauslos updates itself: on the second launch it asks whether to check once a day, and *Check for Updates…* in the menu
bar menu checks right away. The Accessibility grant stays. That also holds for Homebrew installs, so `brew upgrade`
skips Mauslos unless you add `--greedy`.

To remove it, quit Mauslos and delete it from `/Applications`, or:

```bash
brew uninstall --cask mauslos          # add --zap to delete the settings too
```

Then remove Mauslos from System Settings → Privacy & Security → Accessibility.

## Pausing and quitting

Menu bar icon → toggle to pause or resume; **Quit** ends the app. While paused, no keys are intercepted.
