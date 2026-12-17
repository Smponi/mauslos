# Troubleshooting

Start with the menu bar icon: it shows whether Mauslos is **active**, **paused** or **needs permission**
(a triangle). Its menu says the same in words.

## Permission is on but nothing works

Most common cause: the Accessibility entry belongs to a *different build* of the app, for example one you built from
source or a preview from before 1.0. macOS treats it as another app: the switch still shows "on" but does not apply.
Updates of the released app keep the grant.

1. Quit Mauslos.
2. System Settings → Privacy & Security → **Accessibility**: select Mauslos, click **−**.
3. Make sure the app is in `/Applications` (not Downloads, not a mounted disk image).
4. Open Mauslos; the setup guide asks again; switch it on.

Shortcut for step 2 (Terminal):

```bash
tccutil reset Accessibility com.smponi.mauslos
```

If the guide shows **"Accessibility is on, but macOS still blocks keyboard input"**: the keyboard tap was refused
twice although access is granted. Use its buttons to open **Input Monitoring** and enable Mauslos there too, or run
the copied `tccutil` command and grant again. Mauslos keeps retrying in the background and starts as soon as macOS
allows it.

## The setup guide keeps waiting

- Leave the guide window open — it only checks for the permission while visible (once per second).
- Opened from Downloads? The guide warns *"Move Mauslos to Applications first"*. Move it, reopen, grant again.
- You paused Mauslos from the menu? Then a re-grant does not auto-start it; choose **Resume** in the menu.

## Holding the keys types characters / steals shortcuts

Mauslos reacts only when exactly the activation keys are held. With the default **right ⌥**:

- `€`, `@`, `[`, accents: type them with the **left** ⌥. Right ⌥ + a *bound* letter (`E`, `U`, `I`, `Space` …) acts
  instead — by design.
- `⌘⌥I`, `⌘⌥V`, `⌃⌥←` (Rectangle, Magnet) always reach their app, because ⌘ or ⌃ is held too.
- Using **Control + Option**? Window managers (Rectangle, Magnet) and VoiceOver share it; their `⌃⌥` + bound letter
  goes to Mauslos. Switch to right ⌥ or **Control + Shift** in Settings → Activation.
- Turned on *Activate even when other modifiers are held*? Then `⌘⌥I` and friends are captured again — turn it off.
- Settings → Keys marks a binding with ⚠︎ when, with an either-side activation, it would type a character or dead
  key in your layout or is a common shortcut.

## Tapping ⌥ does not show hints

- Use the **right** ⌥ (the left one never counts with the default). The setup guide's key check shows which key it
  sees.
- Tap quickly (under ~0.2 s, adjustable in Settings → Activation → *Tap Length*) and press nothing else.
- A password field or Terminal with *Secure Keyboard Entry* blocks taps (see below).
- Keyboard without a right ⌥, or a remapping tool that sends modifiers without left/right information: choose
  *Either side* or another combination.

## After an update: "Activation keys changed"

This version switched to exact matching. If you used plain ⌥ before, it is now the right ⌥ only; any other
combination you chose is kept. A one-time notice appears at launch and in the menu bar. To get the old behavior back:
Settings → Activation → *Which Side*: *Either Side*, and/or *Activate Even With Other Modifiers*.

## Nothing happens in a password field or Terminal

That is **Secure Input**, a macOS protection: while a password field (or Terminal's *Secure Keyboard Entry*, some
password managers) has focus, no app can see keystrokes — Mauslos included. Move focus elsewhere or use the mouse
for that field.

To find which app holds Secure Input:

```bash
ioreg -l -w 0 | grep -i SecureInput
```

The `kCGSSessionSecureInputPID` value is the process ID; look it up in Activity Monitor.

## Hint Mode shows no labels, or too few

- A short notice "no clickable elements" means the app exposed nothing usable. Use **Grid Mode** (hold right `⌥`, press `G`) there.
- **Electron / Chromium apps** (VS Code, Slack, Discord, Obsidian, Chrome): keep *Settings → Advanced → Electron
  App Support* on. The first scan wakes the app's accessibility tree; try again after a second.
  *Find Hidden Buttons* (experimental, same page) finds more targets in poorly labelled apps, with possible false positives.
- Very deep UIs: raise *Scan Depth* (Settings → Advanced).
- Dock, menu bar extras, Notification Center and the desktop are not scanned — Grid Mode works there.

## An Electron/Chromium app got slower or window snapping behaves oddly

With Electron support on, Mauslos switches the app's accessibility mode on (`AXManualAccessibility` and
`AXEnhancedUserInterface`) and never switches it off. Some Chromium apps use more CPU in that mode, and window managers
can animate differently. Quit and reopen that app to reset it; turn off Electron App Support if it keeps bothering
you.

## Multiple displays

Hints, Grid and pointer movement work on every display in any arrangement (beside, above, below, different sizes).
The pointer crosses to another display where the two touch in *System Settings → Displays → Arrange*; along an edge
that borders nothing it stops, like a mouse. Plugging or unplugging a display, changing resolution or closing the lid
ends an open Hint/Grid/Action/Scroll mode — just open it again. If a click still lands beside its target, check the
arrangement in System Settings matches how the displays physically stand.

## Letters I type right after activating Hint Mode get lost

Known issue: keys typed before the labels appear are swallowed. Wait for the labels (usually instant; slow apps such
as Xcode can take a moment).

## Typing lags in every app

Mauslos decides every key press on its own thread, which never waits for the rest of the app, so it should not slow
typing. Exception: with the experimental VIM Mode on, keys go through the main thread, and typing waits while it is
busy. Pause Mauslos from the menu to confirm; if the lag disappears, please report the app and what you were doing
(debug logging helps, see below).

## A mouse button seems stuck

Mauslos releases its own drags on pause, sleep, permission loss and quit. Press `Esc` in the active mode or pause
and resume from the menu. A physical click also releases the button.

## Collecting logs

Settings → Advanced → **Debug Logging**, pick a level, reproduce, then open Console.app and filter for
`com.smponi.mauslos`. Logs never contain UI text, typed keys or coordinates. *Show Debug Overlay* displays on screen
whether Mauslos is active, the last action, its key code and the pointer position.

## Starting over

```bash
defaults delete com.smponi.mauslos
tccutil reset Accessibility com.smponi.mauslos
```

This removes all settings (key bindings included) and the permission. The setup guide runs again on next launch.
