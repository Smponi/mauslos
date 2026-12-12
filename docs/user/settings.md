# Settings and the menu bar

> read_when: changing anything in the Settings window or the menu bar menu — keep this page true.

## The menu bar

Click the Mauslos icon in the menu bar. The icon itself shows the state: a pointer with motion lines while active, a
crossed-out pointer while paused, a warning triangle when access is missing or a pause failed.

Click the icon for its menu. From top to bottom:

- **Mauslos**, with its state in words: Active, Paused, Starting…, Needs Accessibility Access or Couldn’t Pause.
- **Pause Mauslos** or **Resume Mauslos**. When something needs you, a short explanation and the fix take this
  place:
  - missing access: *Grant Access…*
  - a pause that could not release a held mouse button: *Try Again*
- **The one-time note** that the activation keys changed, with *Got It* and *Change…*.
- **Shortcuts**: the keys you bound, as key caps in your keyboard layout (QWERTZ shows `Z` where QWERTY shows `Y`).
- *Settings…* (⌘,), *Setup Guide…*, *Quit Mauslos* (⌘Q).

It is a normal macOS menu:
- ↑/↓ and Return choose an item, Esc closes the menu.
- The app you are using keeps focus.
- If the menu bar hides automatically, it stays visible while the menu is open.

## The Settings window

*Settings…* in the menu bar menu, or ⌘, while the menu is open or Mauslos is in front. The window can be resized and remembers its size,
position and the last page. Type in the search field at the top of the sidebar to find any setting (English words
like "cursor" or "Electron" work in every language); choosing a result opens its page and highlights it.

| Page | What you change there |
|---|---|
| General | Mauslos on/off with its state, your shortcuts at a glance, Open at Login, updates (automatic check, *Check Now…*, your version), the setup guide |
| Activation | The activation keys, which side counts (either / left only / right only), tap to show hints and how short a tap is, and the expert switch *Activate Even With Other Modifiers* |
| Keys | Every key binding: move, click, open modes, scroll, drag and drop. A key belongs to one action; an action can have several keys. ⚠︎ marks keys that would type a character with your activation |
| Clicks | Extra click mappings per mode: other mouse buttons, double/triple clicks, clicks with ⌘ ⇧ ⌥ ⌃ |
| Pointer | Speed (with a preview of how far the pointer travels in ¼, ½ and 1 second) and acceleration |
| Hints | Hint Mode on/off, label size (live preview with real badges), the keys labels are made of |
| Grid | Grid Mode on/off, how it works, the modifier that turns a grid click into a right-click (default `⌃`) |
| Action Palette | On/off, labels on screen, menu bar commands, Apple menu |
| Scrolling | Scroll Mode on/off, scroll-key speed, speed-up while held and its top speed, the highlight animation |
| Advanced | Electron app support, *Find Hidden Buttons* (experimental), scan depth, debug overlay, debug logging |
| VIM Mode | Experimental. Read the warning, then opt in; everything else stays off until you do |

Every page except General and VIM has *Restore Defaults…* at the bottom. It resets only that page; Open at Login, VIM
and the setup state are never touched.

The scroll keys keep the swapped labels described in [Modes](modes.md#command-layer--hold-the-activation-key) until the sign convention is fixed.
