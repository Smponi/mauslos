# Troubleshooting

Start with the menu bar icon: it shows whether Mouseless is **active**, **paused** or **needs permission**
(a triangle). The popover says the same in words.

## Permission is on but nothing works

Most common cause: the Accessibility entry belongs to an *older copy* of the app. Current builds are signed ad hoc,
so macOS treats every new build — every update — as a different app. The switch still shows "on" but no longer
applies.

1. Quit Mouseless.
2. System Settings → Privacy & Security → **Accessibility**: select Mouseless, click **−**.
3. Make sure the app is in `/Applications` (not Downloads, not a mounted disk image).
4. Open Mouseless; the setup guide asks again; switch it on.

Shortcut for step 2 (Terminal):

```bash
tccutil reset Accessibility com.phil.mouseless
```

If the guide shows **"Accessibility is on, but macOS still blocks keyboard input"**: the keyboard tap was refused
twice although access is granted. Use its buttons to open **Input Monitoring** and enable Mouseless there too, or run
the copied `tccutil` command and grant again. Mouseless keeps retrying in the background and starts as soon as macOS
allows it.

## The setup guide keeps waiting

- Leave the guide window open — it only checks for the permission while visible (once per second).
- Opened from Downloads? The guide warns *"Move Mouseless to Applications first"*. Move it, reopen, grant again.
- You paused Mouseless from the menu? Then a re-grant does not auto-start it; choose **Resume** in the menu.

## Holding the keys types characters / steals shortcuts

Activation is matched as "these modifiers are held" — extra modifiers do not stop it. With **Option** alone, `⌥E`,
`⌥L`, accent keys and app shortcuts like `⌘⌥I` are captured whenever their letter is bound. Switch to **Control +
Option** in Settings → General → Activation (or rerun the setup guide). With VoiceOver, use **Control + Shift**:
VoiceOver owns Control + Option.

## Nothing happens in a password field or Terminal

That is **Secure Input**, a macOS protection: while a password field (or Terminal's *Secure Keyboard Entry*, some
password managers) has focus, no app can see keystrokes — Mouseless included. Move focus elsewhere or use the mouse
for that field.

To find which app holds Secure Input:

```bash
ioreg -l -w 0 | grep -i SecureInput
```

The `kCGSSessionSecureInputPID` value is the process ID; look it up in Activity Monitor.

## Hint Mode shows no labels, or too few

- A short notice "no clickable elements" means the app exposed nothing usable. Use **Grid Mode** (`⌃⌥ G`) there.
- **Electron / Chromium apps** (VS Code, Slack, Discord, Obsidian, Chrome): keep *Settings → General → Enable
  Electron App Support* on. The first scan wakes the app's accessibility tree; try again after a second.
  *Experimental Heuristics* finds more targets in poorly labelled apps, with possible false positives.
- Very deep UIs: raise *Scan Depth* (Settings → General → Hint Mode).
- Dock, menu bar extras, Notification Center and the desktop are not scanned — Grid Mode works there.

## An Electron/Chromium app got slower or window snapping behaves oddly

With Electron support on, Mouseless switches the app's accessibility mode on (`AXManualAccessibility` and
`AXEnhancedUserInterface`) and never switches it off. Some Chromium apps use more CPU in that mode, and window managers
can animate differently. Quit and reopen that app to reset it; turn off Electron App Support if it keeps bothering
you.

## The pointer lands in the wrong place on a second display

Known limitation with displays arranged above/below the main display, or with a different height: clamping and
Grid targets mix two coordinate systems. Hint and Action clicks on the main display are not affected. A fix is
planned before 1.0.

## Letters I type right after activating Hint Mode get lost

Known issue: keys typed before the labels appear are swallowed. Wait for the labels (usually instant; slow apps such
as Xcode can take a moment).

## Typing lags in every app

Mouseless sees every key press on its main thread. If it is busy, all typing waits. Pause Mouseless from the menu to
confirm; if the lag disappears, please report the app and what you were doing (debug logging helps, see below).

## A mouse button seems stuck

Mouseless releases its own drags on pause, sleep, permission loss and quit. Press `Esc` in the active mode or pause
and resume from the menu. A physical click also releases the button.

## Collecting logs

Settings → General → Developer → **Enable Debug Logging**, pick a level, reproduce, then open Console.app and filter for
`com.phil.mouseless`. Logs never contain UI text, typed keys or coordinates. *Show Debug Overlay* displays on screen
whether Mouseless is active, the last action, its key code and the pointer position.

## Starting over

```bash
defaults delete com.phil.mouseless
tccutil reset Accessibility com.phil.mouseless
```

This removes all settings (key bindings included) and the permission. The setup guide runs again on next launch.
