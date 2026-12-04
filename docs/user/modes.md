# Modes

Mouseless has one "always available" layer and four modes. Keys below are default bindings at US-layout positions;
Mouseless binds *physical keys*, so on QWERTZ the key labelled `Z` sits where `Y` is listed here. The menu bar menu
and the setup guide's last page show labels for your layout.

## Command layer — hold the activation key

While you hold the activation key (default: the **right** `⌥`) on its own, bound keys act instead of typing. Release
it and the keyboard is normal again. **Tap** it alone (shorter than ~0.2 s, nothing else pressed) to show hints; tap
again to hide them.

- Only the configured keys on their own open the layer: the left ⌥ types `€` `@` and accents, `⌘⌥I` / `⌃⌥←` reach
  their apps. Adding ⌘ or ⌃ while holding ends the layer (motion stops); adding ⇧ keeps it.
- A key the layer used never "leaks": releasing ⌥ before the letter does not type the letter afterwards.
- Settings → Activation: keys, side (either/left/right), tap on/off and tap length, and an expert switch
  *Activate Even With Other Modifiers* (the old behavior).

| Key | Action |
|---|---|
| `H` `J` `K` `L` (hold) | move pointer left / down / up / right (vim keys); several at once = diagonal |
| `Space` or `Q` | left click |
| `E` | right click |
| `B`, `V` (hold) | scroll actions (`scrollUp` / `scrollDown` internally — see note) |
| `F` | Hint Mode |
| `G` | Grid Mode |
| `A` | Action Mode |
| `S` | Scroll Mode |

Not bound by default, available in **Settings → Keys**: double click, toggle drag, Hint Mode (drag), Grid Mode
(drag), scroll left/right. **Settings → Clicks** maps keys to other buttons (middle, 4, 5), double/triple clicks and
modifier clicks.

*Toggle drag* holds the mouse button down where the pointer is: carry the item with the movement keys, press toggle
drag again to drop. A ring marks where you picked it up. Use it for drop zones that only appear once you start
dragging; otherwise *Hint Mode (Drag)* / *Grid Mode (Drag)* below are faster.

- The pointer starts slowly for precise placement and speeds up the longer you hold a movement key — a short tap
  nudges it, a long hold crosses a large display in about a second. It glides in step with your display (60 or
  120 Hz), and hover effects and tooltips react as with a mouse.
- **Precision:** while moving, add `⇧` (after the activation keys) for slow, fine movement — about one point per
  frame. Release `⇧` to speed up again.
- Settings → Pointer: speed (Slow…Fast) and Acceleration (off = constant speed).
- Hint, Grid and Action move the pointer onto the target first and click a moment (20 ms) later, so menus and
  buttons that react to hovering are ready.
- *Reduce Motion* does not change pointer movement: it is your input, not an animation.
- Keys that are not bound still pass through while the activation keys are held, so other apps' shortcuts with
  unbound keys keep working.
- *Scroll direction note:* the action called "Scroll Up" moves content the same way as Scroll Mode's `j` ("down").
  Settings → Keys lists the scroll keys under swapped labels to compensate. Try both keys and use what feels right; a fix
  is planned.

## Hint Mode — click anything by its label

Tap right `⌥` (or hold it and press `F`). Every clickable control of the frontmost app gets a 1–3 letter label from the home row
(`a s d f g h j k l`, configurable).

- Type a label → Mouseless re-checks that exact control is still there, moves the pointer to its center and clicks.
  If it moved, disappeared or was replaced, nothing is clicked and the mode closes.
- Typing a prefix narrows the labels to those that still match. `⌫` removes the last letter. A wrong letter resets the input.
- `Esc` cancels. Switching apps cancels.
- No clickable elements → a short notice suggests Grid Mode instead.
- **Drag and drop:** bind *Hint Mode (Drag)*. Type the label of what to move — a ring marks it — then the label of
  where it goes. Mouseless drags it there like a hand on the mouse (press, lift, glide, drop). `⌫` picks another
  item, `Esc` cancels without moving anything. Nothing is pressed until you pick the target.
- Type only after the labels appear: letters typed earlier are swallowed (known issue).
- Only the frontmost app is scanned: Dock, menu bar extras and Notification Center need Grid Mode.

## Grid Mode — any point on the screen

Hold right `⌥`, press `G`. The display under the pointer is split into 10 columns × 30 rows.

1. **Column:** `A S D F G H J K L ;` (left → right). Each column shows its key in three bands; the middle band's are
   the large ones.
2. **Row in that column:** 30 keys, top → bottom: `Q W E R T Y U I O P`, then `A S D F G H J K L ;`, then
   `Z X C V B N M , . /`. The rest of the screen dims; the pointer jumps to the cell's center.
3. **Click:** `Space` or `Return` clicks where the pointer is — the cell center, or wherever you nudged it. Or press
   one of the 30 row keys again to click at that sub-position inside the cell (the cell is split 10 × 3 like the
   keyboard; the dots show where).

After step 2, keys bound to pointer movement (`H J K L` by default) nudge the pointer instead of picking a
sub-position; a small orange ring shows where `Space` clicks.

**Modifiers at the click.** Hold `⌃` (Settings → Grid) while you press `Space`, `Return` or a position key to
right-click; hold `⌘` for a ⌘-click (e.g. open a link in a new tab). Pause on a cell for half a second — or hold one
of these keys — and a strip under the cell shows the options, the active one highlighted. Your activation keys and
`⇧` (precision nudging) never change the click.

**Double- and triple-click.** After a Grid click, a ring stays at the spot for the system double-click interval with
"␣ Double-click". Press `Space` inside it to click again there (a real double click, then triple). Any other key or
mouse input ends it at once and reaches your app as usual.

`⌫` steps back (cell → column), `Esc` cancels. *Grid Mode (Drag)* drags between any two points: pick the source cell
(and sub-position), then the target cell — the same gesture as Hint drag, so it works where Hint finds no labels
(desktop icons, canvas, Dock).

Grid knows nothing about apps — it works everywhere, including the Dock and the menu bar, on whichever display the
pointer is on. To grid another display, move the pointer there first.

## Action Mode — search what you can click

Hold right `⌥`, press `A`. A search panel opens immediately; results stream in while the front app is scanned.

- Results are the app's visible controls (shown with their hint label) and, by default, its menu-bar commands with
  their shortcuts. *Include System Menu Items* (Apple menu) is off by default.
- Type to fuzzy-search titles, descriptions and menu paths. `↑` `↓` / `Tab` `⇧Tab` move the selection.
- `Return` performs it: on-screen controls get a real click at their current position, menu commands are invoked
  through Accessibility. `⇧Return` right-clicks a control or opens its context menu.
- `Esc`, clicking elsewhere or switching apps closes the panel.
- Full text editing works in the field (`⌘A`, copy/paste, undo, dead keys, input methods); the app you are working in
  stays active.

## Scroll Mode — pick an area, then scroll it

Hold right `⌥`, press `S`. Mouseless finds scrollable areas (lists, tables, text views, web content).

- One area → selected automatically. Several → each gets a label; type it.
- Then, without holding anything:

| Key | Scroll |
|---|---|
| `j` / `k` (hold) | down / up |
| `h` / `l` (hold) | left / right |
| `d` / `u` | half page down / up (jump) |
| `G` (Shift+g) | to bottom |
| `g g` (within 0.5 s) | to top |
| your bound scroll keys | continuous |
| `Esc`, `Space`, `Return` | leave Scroll Mode |

Scrolling speeds up the longer you hold (Settings → Scrolling). The selected area is re-checked every two seconds; if it
disappears or you switch apps, the mode ends. Finding no area ends the mode silently.

## VIM Mode — experimental, off by default

Settings → VIM Mode → *Enable Experimental VIM Mode*. Not ready for daily use: it can trigger actions twice.

- Starts in **Insert**: keys type normally.
- `⌥Esc` (modifier configurable) → **Normal**: `h j k l` move the pointer; `Space` is the leader key —
  `Space h` Hint, `Space g` Grid, `Space a` Action (1 s timeout). `Esc` → Insert.
- Mouseless stays in Insert while a password field (or an unknown focus state) is focused, and for listed apps such as
  Terminal, iTerm2 and VS Code.
- A small on-screen pill shows the current state.
