// The take as data: what the stage shows at every point of the scroll, and what each key does to it. Scrolling plays the
// script; the visitor's keys go through the same rules as the app and may leave the script at any time.
import { COLUMN_KEYS, type Item, ROW_KEYS, searchItems, typeLabel } from '../mauslos.ts';
import { DISPLAY } from './camera.ts';
import type { Vec2 } from './math.ts';
import { GOAL, OPEN, SUMMIT } from './place.ts';

export interface Shot {
  thread: boolean;
  hints: boolean;
  typed: string;
  map: boolean;
  /** 0 closed, 1 columns, 2 rows, 3 cell */
  grid: 0 | 1 | 2 | 3;
  col: number;
  row: number;
  flag: Vec2 | null;
  query: string | null;
  selected: number;
  /** The route has started: from here on the mountains rise. */
  go: boolean;
  /** Where the arrow stands. */
  aim: Vec2 | null;
}

export const START: Shot = {
  thread: true, hints: false, typed: '', map: false, grid: 0, col: 0, row: 0, flag: null, query: null, selected: 0, go: false, aim: null,
};

/** Chapters: 0 hero, 1 labels, 2 typed, 3 grid, 4 action, 5 rise. Position 2.4 = 40 % through chapter 2. */
export interface Beat {
  at: number;
  name: string;
  shot: Shot;
}

export function writeScript(query: string): Beat[] {
  const beats: Beat[] = [{ at: -1, name: 'start', shot: START }];
  const add = (at: number, name: string, change: Partial<Shot>): void => {
    beats.push({ at, name, shot: { ...(beats[beats.length - 1] as Beat).shot, ...change } });
  };
  add(0.74, 'tap', { thread: false, hints: true });
  add(2.12, 'h1', { typed: 's' });
  add(2.3, 'h2', { typed: '', hints: false, map: true, aim: OPEN });
  add(3.04, 'grid', { grid: 1, aim: null });
  add(3.3, 'col', { grid: 2, col: GOAL.col });
  add(3.46, 'row', { grid: 3, row: GOAL.row, aim: SUMMIT });
  add(3.66, 'space', { grid: 0, flag: SUMMIT });
  add(4.04, 'action', { query: '', aim: null });
  [...query].forEach((_, i) => add(4.2 + (i * 0.26) / query.length, `q${i}`, { query: query.slice(0, i + 1) }));
  add(4.62, 'enter', { query: null, go: true });
  return beats;
}

export const beatAt = (beats: readonly Beat[], s: number): number => {
  let i = beats.length - 1;
  while (i > 0 && (beats[i] as Beat).at > s) i--;
  return i;
};

export interface World {
  labels: { label: string; name: string; at: Vec2 }[];
  items: Item[];
  /** The command that starts the route. */
  go: string;
}
export type Input = { tap: true } | { hold: string } | { key: string };
export type Said =
  | { what: 'labels' | 'column' | 'cell' | 'aim' | 'flag' | 'search' | 'closed' }
  | { what: 'clicked' | 'done'; name: string };
export interface Result {
  shot: Shot;
  said?: Said;
}

const letterOf = (code: string): string => (code.startsWith('Key') ? code.slice(3).toLowerCase() : '');
const quiet = { hints: false, typed: '', grid: 0, query: null, selected: 0 } as const;
const cell = (s: Shot): Vec2 => [((s.col + 0.5) * DISPLAY.w) / 10, ((s.row + 0.5) * DISPLAY.h) / 30];

/** One key against the current picture; null when the key is none of Mauslos's business. */
export function press(s: Shot, input: Input, w: World): Result | null {
  if ('tap' in input) {
    if (s.hints) return { shot: { ...s, ...quiet }, said: { what: 'closed' } };
    return { shot: { ...s, ...quiet, thread: false, hints: true, aim: null }, said: { what: 'labels' } };
  }
  if ('hold' in input) {
    if (input.hold === 'KeyF') return press({ ...s, hints: false }, { tap: true }, w);
    if (input.hold === 'KeyG') return { shot: { ...s, ...quiet, thread: false, grid: 1, aim: null }, said: { what: 'column' } };
    if (input.hold === 'KeyA' && s.map) return { shot: { ...s, ...quiet, thread: false, query: '', aim: null }, said: { what: 'search' } };
    return null;
  }
  const { key } = input;
  const open = s.hints || s.grid > 0 || s.query !== null;
  if (!open) return null;
  if (key === 'Escape') return { shot: { ...s, ...quiet, aim: null }, said: { what: 'closed' } };

  if (s.hints) {
    if (key === 'Backspace') return { shot: { ...s, typed: s.typed.slice(0, -1) } };
    const letter = letterOf(key);
    if (!letter) return null;
    const { typed, hit } = typeLabel(w.labels.map((l) => l.label), s.typed, letter);
    const target = w.labels.find((l) => l.label === hit);
    if (!target) return { shot: { ...s, typed } };
    const map = target.at[0] === OPEN[0] && target.at[1] === OPEN[1];
    return { shot: { ...s, ...quiet, map: s.map || map, aim: target.at }, said: { what: 'clicked', name: target.name } };
  }

  if (s.query !== null) {
    const found = searchItems(w.items, s.query);
    if (key === 'Backspace') return { shot: { ...s, query: s.query.slice(0, -1), selected: 0 } };
    if (key === 'ArrowDown' || key === 'ArrowUp') {
      const n = Math.max(1, Math.min(7, found.length));
      return { shot: { ...s, selected: (s.selected + (key === 'ArrowDown' ? 1 : n - 1)) % n } };
    }
    if (key === 'Enter') {
      const pick = found[s.selected];
      if (!pick) return { shot: s };
      return { shot: { ...s, ...quiet, go: s.go || pick.item.title === w.go }, said: { what: 'done', name: pick.item.title } };
    }
    const letter = letterOf(key) || (key === 'Space' && s.query ? ' ' : '');
    return letter ? { shot: { ...s, query: s.query + letter, selected: 0 } } : null;
  }

  if (key === 'Backspace') {
    const back = Math.max(1, s.grid - 1) as Shot['grid'];
    return { shot: { ...s, grid: back, aim: null }, said: { what: back === 1 ? 'column' : 'cell' } };
  }
  if (s.grid === 1) {
    const col = COLUMN_KEYS.indexOf(key);
    return col < 0 ? null : { shot: { ...s, grid: 2, col }, said: { what: 'cell' } };
  }
  const n = ROW_KEYS.indexOf(key);
  if (s.grid === 2) {
    if (n < 0) return null;
    const next: Shot = { ...s, grid: 3, row: n };
    return { shot: { ...next, aim: cell(next) }, said: { what: 'aim' } };
  }
  // On a cell: H J K L nudge, space and return click, the other row keys click inside the cell.
  const aim = s.aim ?? cell(s);
  const nudge = ({ KeyH: [-5, 0], KeyJ: [0, 5], KeyK: [0, -5], KeyL: [5, 0] } as Record<string, Vec2>)[key];
  if (nudge) return { shot: { ...s, aim: [aim[0] + nudge[0], aim[1] + nudge[1]] } };
  if (n < 0 && key !== 'Space' && key !== 'Enter') return null;
  const at: Vec2 = n < 0 ? aim : [(s.col + ((n % 10) + 0.5) / 10) * (DISPLAY.w / 10), (s.row + (Math.floor(n / 10) + 0.5) / 3) * (DISPLAY.h / 30)];
  return { shot: { ...s, ...quiet, aim: at, flag: s.map ? at : s.flag }, said: s.map ? { what: 'flag' } : { what: 'clicked', name: '' } };
}

/** The next beat that shows exactly this picture, so that keys carry the visitor along the film. */
export function findBeat(beats: readonly Beat[], from: number, shot: Shot): number {
  const same = (a: Shot, b: Shot): boolean =>
    (Object.keys(START) as (keyof Shot)[]).every((k) => {
      if ((k === 'col' && a.grid < 2) || (k === 'row' && a.grid < 3)) return true;
      return JSON.stringify(a[k]) === JSON.stringify(b[k]);
    });
  return beats.findIndex((b, i) => i > from && same(b.shot, shot));
}
