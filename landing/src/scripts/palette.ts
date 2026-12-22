// The rows of the Action palette, as ActionRowView draws them. Used on the stage and for searching this page.
import type { Match } from './mauslos.ts';

const el = (tag: string, cls: string, text = ''): HTMLElement => {
  const e = document.createElement(tag);
  e.className = cls;
  e.textContent = text;
  return e;
};

export function paletteRow({ item, at }: Match, selected: boolean): HTMLElement {
  const row = el('div', selected ? 'p-row is-selected' : 'p-row');
  const icon = item.source === 'hint' ? el('span', 'p-code', item.hint?.toUpperCase()) : el('span', 'p-menu');
  const title = el('span', 'p-title');
  const hits = new Set(at);
  for (const [i, c] of [...item.title].entries()) title.append(hits.has(i) ? el('b', '', c) : c);
  const main = el('span', 'p-main');
  main.append(title);
  if (item.path) main.append(el('span', 'p-path', item.path));
  row.append(icon, main);
  if (item.shortcut) row.append(el('span', 'p-short', item.shortcut));
  row.append(el('span', `p-badge is-${item.source}`, item.source.toUpperCase()));
  return row;
}
