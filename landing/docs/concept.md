# Landing concept

> read_when: changing the landing page's structure, copy, palette, type or motion.

## Positioning

**The mouse is optional.** Mouseless is the free, native way to click, scroll and point on a Mac with the keyboard.
Three promises carry the page, each one checkable:

| Promise | Proof the page offers |
|---|---|
| Free, for everyone | No price, no account, no tiers. Written for developers, writers, laptop-only people and people with RSI or limited fine motor control. |
| Collects nothing | The app has no networking code (`AGENTS.md`, `docs/user/privacy.md`); settings are the only thing it stores. The site itself: no cookies, no analytics, no third-party requests, fonts self-hosted. |
| Native and fast | Swift/AppKit, menu-bar only. Key decisions run on their own thread: p99 0.0091 ms in the opt-in audit (`docs/engineering/input-pipeline.md`); pointer motion on the display clock, 120 fps on ProMotion (`docs/engineering/pointer-motion.md`). |

Honesty rules: pre-1.0, ad-hoc signed, macOS 26+. Say it once, kindly, where it matters (install, FAQ) — never hide it.

## Dramaturgy (one scroll story)

1. **Hero — "The mouse is optional."** Big type, one CTA. A stylised Mac window whose controls receive hint badges in
   a staggered cascade (motion moment 1). Prompt: *Tap the right ⌥ — right now.* The page itself answers: every
   link and button gets a label; typing it activates it. A button does the same for touch / no right ⌥.
2. **One key, two gestures.** A keyboard drawing with the right ⌥ lit: *tap* = hints, *hold* + key = command layer.
   The drawing reacts to your real keys (visual only, nothing intercepted).
3. **Four modes, playable.** Hint · Grid · Action · Scroll — each a chapter with its keys and a focusable stage that
   takes keys only while it has focus (Grid picks cells, Action searches a mock menu, Scroll scrolls with j/k).
4. **The pointer, by keys.** A stage driven by the real speed curve (`v = 500 pt/s` → ramp, ⇧ precision). Figures
   from the measurement tables only.
5. **Where you stop reaching.** Six concrete scenes (train/sofa, Xcode, browser, two displays, writing, sore wrists).
6. **Principles.** Free. Private. Native. Huge words revealed by scroll (motion moment 2), short proof under each.
7. **Install in a minute.** Three steps incl. the "Open Anyway" Gatekeeper step and the re-grant-after-update note,
   the real menu-bar popover as screenshot (en/de, light/dark).
8. **FAQ** (native `<details>`), footer with changelog, privacy, imprint, optional source link.

## Visual direction

- **Vocabulary from the product**: hint badges (system orange, bold mono caps), keycaps, the Grid's rainbow column
  hues, the graphite app icon. Section headings carry hint badges — the page is labelled like a screen in Hint Mode.
- **Palette** (`src/styles/tokens.css`): *graphite night* in dark mode, *warm paper* in light mode, one loud accent:
  hint orange. Cyan = selected, green = target, as in `HintBadgeDrawing.swift`. Badge text is near-black on orange
  (the app's white-on-orange fails WCAG AA on the web).
- **Depth**: a faint keyboard-pitch dot grid plus a warm radial glow behind the hero; glassy panels only where the app
  uses glass.
- **Type**: *Atkinson Hyperlegible Next* (display + text, variable 200–800) and *Atkinson Hyperlegible Mono*
  (keycaps, hints, numbers). Designed by the Braille Institute for low-vision readers; distinct letterforms
  (I/l/1, O/0) make hint labels unambiguous. A typeface built for access, for an app built for access. OFL, self-hosted,
  Latin subset (incl. German), preloaded.
- **Motion**: exactly two authored moments (hero hint cascade, principles scroll reveal); everything else is the
  visitor's own keystrokes. `prefers-reduced-motion` removes both; content never depends on them.

## Interaction rules

- Nothing is intercepted globally. The page listens for a *solo tap* of the right ⌥ (keydown + keyup of `AltRight`
  with nothing else in between, < 400 ms) — a gesture no browser or screen reader uses. Only after that, until `Esc`,
  a label is typed or 8 s idle pass, letter keys select hints.
- Demos take keys only while their stage has focus, never `Tab`; each announces results through a polite live region.
- Without JS: every demo renders a meaningful static state; all content and links work.
