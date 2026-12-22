// What the Action palette on the stage can find: every menu command of the invented app "Trails" and its controls.
import { dict, type Lang } from '../i18n/index.ts';
import { type Item, makeLabels } from '../scripts/mauslos.ts';

export function searchItemsFor(lang: Lang): { items: Item[]; go: string } {
  const t = dict(lang).trails;
  const hints = makeLabels(t.controls.length + 6);
  return {
    go: t.go,
    items: [
      ...t.commands.flatMap(([menu, list]) =>
        list.map(([title, shortcut]): Item => ({ title, source: 'menu', path: menu, ...(shortcut && { shortcut }) })),
      ),
      ...t.controls.map((title, i): Item => ({ title, source: 'hint', hint: hints[i] ?? '' })),
    ],
  };
}
