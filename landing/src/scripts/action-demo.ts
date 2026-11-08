// Action Palette demo: fuzzy search over a mock app's controls and menu commands (ARIA combobox + listbox).
import { announcer, fill } from './demo-util';

interface Item {
  el: HTMLElement;
  title: string;
  text: string;
}

/** Subsequence fuzzy score: consecutive and word-start hits score higher; -1 = no match. */
function score(query: string, text: string): number {
  if (!query) return 0;
  const q = query.toLowerCase();
  const s = text.toLowerCase();
  const direct = s.indexOf(q);
  if (direct >= 0) return 1000 - direct;
  let pos = -1;
  let total = 0;
  let run = 0;
  for (const ch of q) {
    if (ch === ' ') continue;
    const next = s.indexOf(ch, pos + 1);
    if (next < 0) return -1;
    run = next === pos + 1 ? run + 1 : 0;
    const wordStart = next === 0 || s[next - 1] === ' ';
    total += 1 + run * 3 + (wordStart ? 5 : 0);
    pos = next;
  }
  return total;
}

/** Wrap the matched characters of the title in <mark>, built with DOM nodes (no HTML parsing). */
function highlight(el: HTMLElement, title: string, query: string): void {
  const target = el.querySelector<HTMLElement>('.title');
  if (!target) return;
  const q = query.toLowerCase().replace(/\s+/g, '');
  if (!q) {
    target.textContent = title;
    return;
  }
  const lower = title.toLowerCase();
  const hits = new Set<number>();
  const direct = lower.indexOf(q);
  if (direct >= 0) for (let i = 0; i < q.length; i++) hits.add(direct + i);
  else {
    let pos = -1;
    for (const ch of q) {
      pos = lower.indexOf(ch, pos + 1);
      if (pos < 0) break;
      hits.add(pos);
    }
  }
  const nodes: Node[] = [];
  [...title].forEach((ch, i) => {
    if (hits.has(i)) {
      const m = document.createElement('mark');
      m.textContent = ch;
      nodes.push(m);
    } else nodes.push(document.createTextNode(ch));
  });
  target.replaceChildren(...nodes);
}

export function initActionDemo(): void {
  for (const stage of document.querySelectorAll<HTMLElement>('[data-action-demo]')) setup(stage);
}

function setup(stage: HTMLElement): void {
  const input = stage.querySelector<HTMLInputElement>('input');
  const list = stage.querySelector<HTMLElement>('[role="listbox"]');
  const empty = stage.querySelector<HTMLElement>('.empty');
  const toast = stage.querySelector<HTMLElement>('.toast');
  if (!input || !list) return;
  const say = announcer(stage.parentElement);
  const items: Item[] = [...list.querySelectorAll<HTMLElement>('[role="option"]')].map((el) => ({
    el,
    title: el.querySelector('.title')?.textContent ?? '',
    text: el.dataset.text ?? '',
  }));
  let visible: Item[] = items;
  let index = 0;
  let toastTimer = 0;

  const select = (i: number): void => {
    index = Math.max(0, Math.min(i, visible.length - 1));
    for (const it of items) it.el.setAttribute('aria-selected', 'false');
    const cur = visible[index];
    if (!cur) {
      input.removeAttribute('aria-activedescendant');
      return;
    }
    cur.el.setAttribute('aria-selected', 'true');
    input.setAttribute('aria-activedescendant', cur.el.id);
    // Keep the selection visible inside the list without scrolling the page.
    const top = cur.el.offsetTop - list.offsetTop;
    if (top < list.scrollTop) list.scrollTop = top;
    else if (top + cur.el.offsetHeight > list.scrollTop + list.clientHeight)
      list.scrollTop = top + cur.el.offsetHeight - list.clientHeight;
  };

  const filter = (): void => {
    const q = input.value.trim();
    const ranked = items
      .map((it) => ({ it, s: score(q, `${it.title} ${it.text}`) }))
      .filter((r) => r.s >= 0)
      .sort((a, b) => b.s - a.s);
    visible = ranked.map((r) => r.it);
    for (const it of items) it.el.hidden = !visible.includes(it);
    for (const it of visible) list.append(it.el); // reorder by rank
    for (const it of items) highlight(it.el, it.title, q);
    if (empty) empty.hidden = visible.length > 0;
    select(0);
    say(fill(stage.dataset.msgCount, String(visible.length)));
  };

  const perform = (it: Item | undefined): void => {
    if (!it) return;
    const msg = fill(stage.dataset.msgDone, it.title);
    if (toast) {
      toast.textContent = msg;
      toast.classList.add('show');
      window.clearTimeout(toastTimer);
      toastTimer = window.setTimeout(() => toast.classList.remove('show'), 1600);
    }
    say(msg);
  };

  let debounce = 0;
  input.addEventListener('input', () => {
    window.clearTimeout(debounce);
    debounce = window.setTimeout(filter, 60);
  });
  input.addEventListener('keydown', (e) => {
    if (e.key === 'ArrowDown') {
      e.preventDefault();
      select(index + 1);
    } else if (e.key === 'ArrowUp') {
      e.preventDefault();
      select(index - 1);
    } else if (e.key === 'Enter') {
      e.preventDefault();
      perform(visible[index]);
    } else if (e.key === 'Escape' && input.value) {
      e.preventDefault();
      input.value = '';
      filter();
    }
  });
  list.addEventListener('click', (e) => {
    const li = (e.target as HTMLElement).closest<HTMLElement>('[role="option"]');
    const i = visible.findIndex((it) => it.el === li);
    if (i >= 0) {
      select(i);
      perform(visible[i]);
    }
  });
}
