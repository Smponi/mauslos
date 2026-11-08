// Hint Mode for this page. A solo tap of the right Option key (or a [data-hints-toggle] button) labels every
// visible link and button; typing a label activates it. Nothing is intercepted until hints are showing, and then
// only unmodified letters, Backspace and Escape.

const ALPHABET = 'asdfghjkl';
const TAP_MS = 400;
const TARGETS = 'a[href], button:not([disabled]), summary, input:not([type="hidden"]):not([disabled]), [data-hint-target]';

interface Hint {
  label: string;
  el: HTMLElement;
  badge: HTMLElement;
}

function makeLabels(count: number): string[] {
  const letters = [...ALPHABET];
  if (count <= letters.length) return letters.slice(0, count);
  const out: string[] = [];
  const width = count <= letters.length ** 2 ? 2 : 3;
  const walk = (prefix: string): void => {
    if (out.length >= count) return;
    if (prefix.length === width) {
      out.push(prefix);
      return;
    }
    for (const l of letters) walk(prefix + l);
  };
  walk('');
  return out;
}

function visibleTargets(): HTMLElement[] {
  const vw = window.innerWidth;
  const vh = window.innerHeight;
  return [...document.querySelectorAll<HTMLElement>(TARGETS)].filter((el) => {
    if (el.closest('[aria-hidden="true"], [inert], .hint-layer')) return false;
    if (typeof el.checkVisibility === 'function' && !el.checkVisibility({ visibilityProperty: true })) return false;
    const r = el.getBoundingClientRect();
    return r.width > 2 && r.height > 2 && r.bottom > 0 && r.right > 0 && r.top < vh && r.left < vw;
  });
}

export function initPageHints(): void {
  const layer = document.getElementById('hint-layer');
  const live = document.getElementById('hint-live');
  if (!layer || !live) return;

  let hints: Hint[] = [];
  let typed = '';
  let active = false;

  const say = (msg: string): void => {
    live.textContent = '';
    window.setTimeout(() => (live.textContent = msg), 30);
  };

  const fmt = (key: string, value: string | number): string =>
    (live.dataset[key] ?? '').replace('{x}', String(value));

  const toggles = (): NodeListOf<HTMLElement> => document.querySelectorAll<HTMLElement>('[data-hints-toggle]');

  const render = (): void => {
    for (const h of hints) {
      const match = h.label.startsWith(typed);
      h.badge.hidden = !match;
      h.badge.dataset.state = typed && match ? 'select' : '';
      const done = document.createElement('span');
      done.className = 'typed';
      done.textContent = typed;
      h.badge.replaceChildren(done, h.label.slice(typed.length));
    }
  };

  const hide = (announce = true): void => {
    if (!active) return;
    active = false;
    hints = [];
    typed = '';
    layer.replaceChildren();
    document.documentElement.classList.remove('hints-on');
    toggles().forEach((b) => b.setAttribute('aria-pressed', 'false'));
    if (announce) say(fmt('off', ''));
  };

  const show = (): void => {
    const els = visibleTargets();
    const labels = makeLabels(els.length);
    const sx = window.scrollX;
    const sy = window.scrollY;
    const frag = document.createDocumentFragment();
    hints = els.map((el, i) => {
      const r = el.getBoundingClientRect();
      const badge = document.createElement('span');
      badge.className = 'badge';
      badge.style.left = `${r.left + sx + r.width / 2}px`;
      badge.style.top = `${r.top + sy + r.height / 2}px`;
      badge.style.setProperty('--i', String(i));
      frag.append(badge);
      return { label: labels[i] ?? '', el, badge };
    });
    layer.replaceChildren(frag);
    typed = '';
    render();
    active = true;
    document.documentElement.classList.add('hints-on');
    toggles().forEach((b) => b.setAttribute('aria-pressed', 'true'));
    say(fmt('on', hints.length));
  };

  const activate = (h: Hint): void => {
    const name = (h.el.getAttribute('aria-label') ?? h.el.textContent ?? '').trim().replace(/\s+/g, ' ').slice(0, 60);
    hide(false);
    h.el.focus({ preventScroll: true });
    if (!h.el.matches('input')) h.el.click();
    say(fmt('pick', name));
  };

  const toggle = (): void => (active ? hide() : show());

  // --- typing while hints show ---
  document.addEventListener(
    'keydown',
    (e) => {
      if (!active || e.metaKey || e.ctrlKey || e.altKey) return;
      if (e.key === 'Escape') {
        e.preventDefault();
        hide();
        return;
      }
      if (e.key === 'Backspace') {
        e.preventDefault();
        typed = typed.slice(0, -1);
        render();
        return;
      }
      const k = e.key.toLowerCase();
      if (k.length !== 1 || !ALPHABET.includes(k)) return;
      e.preventDefault();
      e.stopPropagation();
      const next = typed + k;
      const matches = hints.filter((h) => h.label.startsWith(next));
      typed = matches.length ? next : ''; // a wrong letter resets the input, like the app
      const exact = matches.length === 1 && matches[0]?.label === next ? matches[0] : undefined;
      if (exact) activate(exact);
      else render();
    },
    { capture: true },
  );

  // --- solo tap of the right Option key ---
  let downAt = -1;
  let clean = false;
  document.addEventListener('keydown', (e) => {
    if (e.code === 'AltRight' && !e.repeat) {
      downAt = e.timeStamp;
      clean = !(e.metaKey || e.ctrlKey || e.shiftKey);
    } else if (downAt >= 0) {
      clean = false;
    }
  });
  document.addEventListener('keyup', (e) => {
    if (e.code !== 'AltRight') return;
    const tapped = clean && downAt >= 0 && e.timeStamp - downAt < TAP_MS;
    downAt = -1;
    if (!tapped) return;
    const t = e.target instanceof Element ? e.target : null;
    if (t?.closest('input, textarea, [contenteditable="true"]') && !active) return;
    toggle();
  });
  document.addEventListener('pointerdown', (e) => {
    clean = false;
    if (active && !(e.target instanceof Element && e.target.closest("[data-hints-toggle]"))) hide();
  });
  window.addEventListener('resize', () => hide(false));

  for (const b of toggles()) b.addEventListener('click', toggle);
}
