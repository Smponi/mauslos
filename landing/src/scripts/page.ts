// Mauslos's modes for this page itself: labels on every link, Scroll Mode, and the palette over links and sections.
import { type Item, makeLabels, searchItems, typeLabel } from './mauslos.ts';
import { paletteRow } from './palette.ts';

const TARGETS = 'a[href], button:not(:disabled), summary, [tabindex="0"]';
const nameOf = (el: Element): string => (el.getAttribute('aria-label') ?? el.textContent ?? '').trim().replace(/\s+/g, ' ').slice(0, 70);
const onScreen = (el: HTMLElement): boolean => {
  if (el.closest('[aria-hidden="true"], [inert], dialog:not([open])') || !el.checkVisibility({ visibilityProperty: true, opacityProperty: true })) return false;
  const r = el.getBoundingClientRect();
  return r.width > 2 && r.height > 2 && r.bottom > 4 && r.top < innerHeight - 4 && r.right > 0 && r.left < innerWidth;
};
const activate = (el: HTMLElement): void => {
  el.focus({ preventScroll: true });
  if (el.tabIndex === 0 && el.getAttribute('role') === 'application') return;
  el.click();
};

export interface PageModes {
  readonly open: boolean;
  hints: () => void;
  scroll: () => void;
  palette: () => void;
  key: (e: KeyboardEvent) => boolean;
  close: () => void;
}

export interface PageText {
  scrollBar: string;
  palette: string;
  empty: string;
  section: string;
}

export function createPageModes(t: PageText, say: (what: string, x?: string | number) => void): PageModes {
  // ── Labels ──
  let layer: HTMLElement | null = null;
  let labels: { label: string; el: HTMLElement; badge: HTMLElement }[] = [];
  let typed = '';
  const render = (): void => {
    for (const { label, badge } of labels) {
      badge.hidden = !label.startsWith(typed);
      const done = document.createElement('i');
      done.textContent = typed;
      badge.replaceChildren(done, label.slice(typed.length));
    }
  };
  const hideHints = (): void => {
    layer?.remove();
    layer = null;
    labels = [];
    typed = '';
  };
  const hints = (): void => {
    if (layer) {
      hideHints();
      say('closed');
      return;
    }
    close();
    const found = [...document.querySelectorAll<HTMLElement>(TARGETS)].filter(onScreen);
    const names = makeLabels(found.length);
    layer = document.createElement('div');
    layer.className = 'hint-layer';
    layer.setAttribute('aria-hidden', 'true');
    labels = found.map((el, i) => {
      const r = el.getBoundingClientRect();
      const badge = document.createElement('b');
      badge.style.cssText = `left:${Math.max(4, r.left + scrollX - 6)}px;top:${Math.max(4, r.top + scrollY - 7)}px;--i:${i}`;
      layer?.append(badge);
      return { label: names[i] as string, el, badge };
    });
    render();
    document.body.append(layer);
    say('labels', labels.length);
  };

  // ── Scroll Mode ──
  let frame: HTMLElement | null = null;
  let down = 0;
  let since = 0;
  let raf = 0;
  let lastG = 0;
  const glide = (now: number): void => {
    if (!frame || !down) {
      raf = 0;
      return;
    }
    // the app's curve: an even start, faster after 0.3 s
    const held = (now - since) / 1000;
    const speed = 900 * (1 + 2 * (1 - Math.exp(-1.5 * Math.max(0, held - 0.3))));
    scrollBy({ top: down * speed * Math.min(0.05, (now - before) / 1000), behavior: 'instant' });
    before = now;
    raf = requestAnimationFrame(glide);
  };
  let before = 0;
  const stopScroll = (): void => {
    frame?.remove();
    frame = null;
    down = 0;
  };
  document.addEventListener('keyup', (e) => {
    if ((e.code === 'KeyJ' && down > 0) || (e.code === 'KeyK' && down < 0)) down = 0;
  });
  const scroll = (): void => {
    close();
    frame = document.createElement('div');
    frame.className = 'scroll-frame';
    const p = document.createElement('p');
    p.textContent = t.scrollBar;
    frame.append(p);
    document.body.append(frame);
    say('scrolling');
  };
  const scrollKey = (e: KeyboardEvent): boolean => {
    const go = (top: number): void => scrollTo({ top });
    switch (e.code) {
      case 'KeyJ':
      case 'KeyK':
        if (!e.repeat) {
          down = e.code === 'KeyJ' ? 1 : -1;
          since = before = performance.now();
          if (!raf) raf = requestAnimationFrame(glide);
        }
        return true;
      case 'KeyD':
      case 'KeyU':
        go(scrollY + (e.code === 'KeyD' ? 0.5 : -0.5) * innerHeight);
        return true;
      case 'KeyG':
        if (e.shiftKey) go(document.documentElement.scrollHeight);
        else if (e.timeStamp - lastG < 500) go(0);
        lastG = e.timeStamp;
        return true;
      case 'Escape':
      case 'Space':
      case 'Enter':
        stopScroll();
        say('closed');
        return true;
      default:
        return false;
    }
  };

  // ── Palette ──
  let dialog: HTMLDialogElement | null = null;
  const palette = (): void => {
    close();
    const visible = [...document.querySelectorAll<HTMLElement>(TARGETS)].filter(onScreen);
    const codes = makeLabels(visible.length);
    const actions = new Map<Item, HTMLElement>();
    for (const h of document.querySelectorAll<HTMLElement>('main :is(h1, h2):not(.visually-hidden)')) {
      actions.set({ title: nameOf(h), source: 'menu', path: t.section }, h);
    }
    visible.forEach((el, i) => nameOf(el) && actions.set({ title: nameOf(el), source: 'hint', hint: codes[i] as string }, el));
    const items = [...actions.keys()];

    const d = document.createElement('dialog');
    d.className = 'page-palette';
    d.setAttribute('aria-label', t.palette);
    const input = document.createElement('input');
    Object.assign(input, { type: 'text', placeholder: t.palette, autocomplete: 'off', spellcheck: false });
    for (const [k, v] of [['role', 'combobox'], ['aria-expanded', 'true'], ['aria-controls', 'page-matches'], ['aria-label', t.palette], ['aria-autocomplete', 'list']] as const) input.setAttribute(k, v);
    const list = document.createElement('div');
    list.className = 'p-list';
    list.id = 'page-matches';
    list.setAttribute('role', 'listbox');
    d.append(input, list);
    let at = 0;
    let found = searchItems(items, '');
    const paint = (): void => {
      list.replaceChildren(
        ...found.map((m, i) => {
          const row = paletteRow(m, i === at);
          row.id = `match-${i}`;
          row.setAttribute('role', 'option');
          row.setAttribute('aria-selected', String(i === at));
          row.addEventListener('click', () => perform(m.item));
          return row;
        }),
      );
      if (!found.length) {
        const p = document.createElement('p');
        p.textContent = t.empty;
        list.append(p);
      }
      input.setAttribute('aria-activedescendant', found.length ? `match-${at}` : '');
      list.children[at]?.scrollIntoView({ block: 'nearest' });
    };
    const perform = (item: Item): void => {
      const el = actions.get(item) as HTMLElement;
      d.close();
      if (item.source === 'hint') activate(el);
      else {
        // chapters of the film have their title at the top; elsewhere leave some air
        const section = el.closest<HTMLElement>('section') ?? el;
        scrollTo({ top: section.getBoundingClientRect().top + scrollY + (section.classList.contains('ch') ? 0.12 * section.offsetHeight : 0) });
      }
      say('done', item.title);
    };
    input.addEventListener('input', () => {
      found = searchItems(items, input.value.trim());
      at = 0;
      paint();
    });
    input.addEventListener('keydown', (e) => {
      if (e.isComposing) return;
      const step = e.key === 'ArrowDown' || (e.key === 'Tab' && !e.shiftKey) ? 1 : e.key === 'ArrowUp' || e.key === 'Tab' ? -1 : 0;
      if (step && found.length) at = (at + step + found.length) % found.length;
      if (e.key === 'Enter' && found[at]) perform((found[at] as (typeof found)[number]).item);
      if (step || e.key === 'Enter') e.preventDefault();
      if (step) paint();
    });
    d.addEventListener('click', (e) => e.target === d && d.close());
    d.addEventListener('close', () => {
      d.remove();
      dialog = null;
    });
    document.body.append(d);
    dialog = d;
    d.showModal();
    paint();
  };

  const close = (): void => {
    hideHints();
    stopScroll();
    dialog?.close();
  };
  document.addEventListener('pointerdown', (e) => {
    if (layer && !(e.target instanceof Element && e.target.closest('[data-page-mode]'))) hideHints();
    if (frame) stopScroll();
  });
  addEventListener('resize', hideHints);

  return {
    get open() {
      return layer !== null || frame !== null || dialog !== null;
    },
    hints, scroll, palette, close,
    key(e) {
      if (frame) return scrollKey(e);
      if (!layer) return false;
      if (e.key === 'Escape') {
        hideHints();
        say('closed');
        return true;
      }
      if (e.key === 'Backspace') {
        typed = typed.slice(0, -1);
        render();
        return true;
      }
      const letter = e.code.startsWith('Key') ? e.code.slice(3).toLowerCase() : '';
      if (!letter) return false;
      const r = typeLabel(labels.map((l) => l.label), typed, letter);
      typed = r.typed;
      const hit = labels.find((l) => l.label === r.hit);
      if (hit) {
        hideHints();
        say('clicked', nameOf(hit.el));
        activate(hit.el);
      } else render();
      return true;
    },
  };
}
