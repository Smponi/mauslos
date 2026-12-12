# Privacy

> read_when (engineers): adding AX attributes, logging, persistence, networking, or anything that reads other apps.

Short version: Mauslos reads the structure of the app in front of you so it can label and click things. It keeps
that in memory only, stores nothing but your settings, talks to no server except an update check you can turn off,
and never logs what is on screen or what you type.

## What Mauslos reads, and when

Through the macOS Accessibility API, from the **frontmost app only**:

| Data | Used for |
|---|---|
| Element role/subrole, position and size, visibility, enabled state | deciding what is clickable or scrollable, where to draw labels |
| Description, title or value (first non-empty) | Action Mode search text, Hint matching against the same control later |
| Accessibility identifier | recognising the same control again before clicking |
| Menu bar titles and keyboard shortcuts (Action Mode, if *Include Menu Bar Items* is on) | Action Mode results |
| Focusable state, web DOM class names (only with *Experimental Heuristics*) | detecting poorly labelled web controls |
| Role of the focused element (only with VIM Mode on) | staying in Insert mode in password fields |

When:

- When you activate Hint, Action or Scroll Mode.
- **In the background while Mauslos is active**: about a quarter of a second after you switch apps, a window or its content changes
  (typing usually changes content), or you click or scroll, Mauslos pre-scans the frontmost app so Hint Mode opens instantly. The result stays in memory and
  is discarded on the next change or after 30 seconds.
- Right before a click, to confirm the control is still there.

Note that "value" can be the *current text of a text field*. It is held in memory as a search label and never written
anywhere.

Keyboard: the event tap sees every key press while Mauslos is running (that is how activation works). Key presses are
evaluated and either passed on or consumed immediately; they are not recorded.

Grid Mode reads nothing from other apps — only screen sizes.

## What Mauslos stores

Only its own settings, in `~/Library/Preferences/com.smponi.mauslos.plist` (key bindings, activation keys, speeds,
toggles, setup-guide state). No scan results, history, analytics or crash reports are written. The setup guide's
practice step is checked locally and not recorded.

## What leaves your Mac

Nothing about you or what is on your screen. The only network request is the **update check** (Sparkle, the one
third-party library): if you allow it, once a day, or when you choose *Check for Updates…*, Mauslos downloads the file
`appcast.xml` from the latest release on GitHub. GitHub sees your IP address and the app and Sparkle version in the
request; no system profile, settings or usage data is sent. Turn it off in Settings → General → Updates. Builds
without an update key (for example your own builds from source) never check.

Otherwise Mauslos only opens System Settings deep links and Finder. (Downloading the app and macOS's own
Gatekeeper/notarization checks are outside the app.)

## Logs

- **Debug logging is off by default.** When you enable it (Settings → Advanced → Diagnostics), messages go to the macOS
  unified log (Console.app) on your Mac. They contain mode changes, counts and durations — never UI text, typed
  characters, menu paths, identifiers or coordinates.
- Independent of that switch, Mauslos emits performance markers (signposts) and count-only scan metrics to the unified
  log (scan duration, nodes visited, number of results) for Instruments. They contain no content either.
- The optional *Debug Overlay* shows the pointer position and last action on your own screen only.

## Permissions it asks for

- **Accessibility** — required for the keyboard tap and for reading other apps' UI.
- **Input Monitoring** — only if macOS refuses the keyboard tap without it.
- Nothing else: no Screen Recording, camera, microphone, contacts or files permissions.

## Effects on other apps

Mauslos asks Electron/Chromium apps to turn on their accessibility mode (when *Electron App Support* is on, the
default). That changes nothing about your data, but it can make those apps use more CPU until they are restarted.
