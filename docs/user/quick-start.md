# Quick start

## 1. Install

1. Put `mouseless.app` in **/Applications** (or `~/Applications`) before you open it. Opening it straight from
   Downloads runs a temporary, randomized copy (*App Translocation*) and the permission you grant will not stick.
2. Open it. Because current builds are not notarized, macOS refuses the first launch. Go to **System Settings →
   Privacy & Security**, scroll to the message about Mouseless, click **Open Anyway** and confirm.
3. Mouseless has no Dock icon. Look for the cursor symbol in the menu bar.

## 2. Setup guide

The guide opens automatically on first launch (and whenever Accessibility access is missing). Reopen it any time:
menu bar icon → **Setup Guide…**.

1. **Welcome.**
2. **Accessibility.** Click the button to open System Settings, switch Mouseless on (or drag the tile from the guide
   into the list). Keep the guide open: it checks every second and continues by itself — no restart. If it keeps
   waiting although the switch is on, see [Troubleshooting](troubleshooting.md#permission-is-on-but-nothing-works).
3. **Activation keys.** The guide pre-selects **Control + Option** (or Control + Shift when VoiceOver is running).
   *Option alone* is offered but types characters on many layouts (`€`, `@`, accents), so it will fight with typing.
4. **Practice.** Hold the activation keys, press `F`, release, then type the letters shown on the **Click Me**
   button. A real hint click completes the step (a mouse click does not count). You can skip it.
5. **Done.** A cheat sheet of your bindings and an optional *Launch at Login* switch.

## 3. Your first minute

| Do this | What happens |
|---|---|
| Hold `⌃⌥`, press `F`, release | Letters appear on every clickable control of the front app |
| Type the letters of a control | Mouseless checks the control is still there, moves the pointer, clicks |
| Hold `⌃⌥`, hold `I` / `U` / `Y` / `O` | Pointer moves up / down / left / right |
| Hold `⌃⌥`, press `Space` | Left click at the pointer (`Q` also clicks, `E` right-clicks) |
| Hold `⌃⌥`, press `A` | Search box with every control and menu command; type, then `Return` |
| Hold `⌃⌥`, press `G` | Screen grid: one key picks a column, one key picks a cell |
| `Esc` | Leaves any mode |

Next: [all modes in detail](modes.md).

## Pausing and quitting

Menu bar icon → toggle to pause or resume; **Quit** ends the app. While paused, no keys are intercepted.
