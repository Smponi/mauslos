# Landing concept: The Trip, playable

> read_when: changing the landing page's structure, copy, palette, type or motion.

## Idea

Every mouse click is a trip. The launch film shows it: the pointer drags a black thread behind it, a day of clicking is
a tangle, one key pulls it tight. The page lets the visitor do it. Their own mouse lays the thread, their own right
Option key ends it, and the same keys as in the app carry them on.

**One stage carries the whole page.** A sticky scene with one camera shows the display, the map and the landscape. The
chapters pass over it as words. After the climb a sheet with the details slides over the landscape; at the end it lifts
off again, and the mountain is still there.

**Scrolling and typing are the same film.** `script.ts` lists the beats. Scroll position picks the beat; a real key goes
through the app's rules (`press`) and, if it matches a coming beat, the page glides there. Any other key works too: a
different label, another cell, another search. Scrolling on brings the script back.

## Dramaturgy

| Chapter | Words | On the stage | Keys |
|---|---|---|---|
| Hero | Every click is a trip. | The thread piles up over a letter, then follows the visitor's mouse | ⌥ |
| 1 | Tap one key. Every button gets a label. | The thread is pulled tight, hums, is gone; labels | ⌥ |
| 2 | Type it. Clicked. | The map grows out of its button | S G |
| 3 | No button? Any point, two keys. | Grid, column, cell, a flag on the summit | ⌥ G, J, O, space |
| 4 | Every menu, a few letters away. | The Action palette | ⌥ A, `start` / `los`, ↩ |
| 5 | Save your trips for this. | The map rises as stacked paper, the trail climbs | |
| Sheet | details | page modes, steering, all keys, where it helps, promises, install, questions | ⌥, ⌥ S, ⌥ A, H J K L |
| Closing | The mouse is optional. | The same summit | |

## True to the app

Labels, their order and length, the wrong-letter rule, palette ranking, the 10 × 30 grid with its keys and dimming, and
the pointer's speed curve are ports of the Swift code (`src/scripts/mauslos.ts`, tested). Letters, Trails and everyone in
them are invented. Tap time is the one difference: the app counts 0.2 s, the page 0.38 s, because a browser hears of
keys later.

Honesty: known limitations stand in the questions; no numbers without a source in the docs.

## Look

- **Light, not theme.** One daylight scene, so there is no dark mode. Desk `#e4ddce` → sky `#dfe9ec` → sheet `#fcfbf8`.
- **Orange means Mauslos**: labels, flags, trail, a pressed key, the second half of a title. `--orange` is never text;
  text uses `--accent` (large, ≥ 3:1) and `--accent-ink` (small, ≥ 4.5:1).
- **One lamp.** Everything on the stage throws its shadow to the lower right; keys and buttons are small, white, with a
  thin edge. No big key caps.
- **Type**: Atkinson Hyperlegible Next for everything, Mono for labels and commands. Drawn for readers with low
  vision, with clearly different I l 1 and O 0, which is what labels need. OFL, self-hosted.
- The invented apps use the visitor's system font, as Mac apps do.

## Motion

- The camera is scrubbed by the scroll and follows it softly; everything else (labels, grid, map, flag) runs on its own
  springs. Words come into focus one after the other and leave together, as in the film.
- One camera (`camera.ts`) projects HTML (`matrix3d`), the thread (canvas) and the paper (WebGL), so they stay glued
  together. Before the climb `seat` places the picture between the words and the keys for any window.
- The landscape is averaged over up to 24 renderings once it rests: soft shadows, clean edges and depth of field, the
  way the film was rendered. Then nothing is drawn.
- `prefers-reduced-motion`: the camera cuts between resting places, the thread lies still and disappears, the mountains
  stand. Same content, same keys.

## Interaction rules

- Only the right ⌥ starts anything: a tap shows labels; held, bound letters act. The stage has the keys while it is what
  one sees; below it the page itself is the app in front.
- Every key of the film is also a button, so it works by touch, with Tab and with a screen reader. The stage is hidden
  from assistive technology; the words tell the same story, and live regions report what a key did.
- Without JavaScript: chapters as plain sections with one still picture. Without WebGL2: stills instead of the landscape.
