// How the app decides, as pure functions: labels, palette search, grid keys and pointer speed. Ported from the Swift
// sources named below and covered by tests/mauslos.test.ts, so that the demos behave like the real thing.

/** AccessibilityScanner+Traversal.swift, generateHints: one length for all labels, home row, depth first. */
export function makeLabels(count: number, letters = 'asdfghjkl'): string[] {
  const n = letters.length;
  const length = count > n * n ? 3 : count > n ? 2 : 1;
  const out: string[] = [];
  const walk = (prefix: string): void => {
    if (out.length >= count) return;
    if (prefix.length === length) out.push(prefix);
    else for (const c of letters) walk(prefix + c);
  };
  walk('');
  return out;
}

/** Typing narrows the labels; a letter that fits none starts over. */
export function typeLabel(labels: readonly string[], typed: string, letter: string): { typed: string; hit: string | null } {
  const next = typed + letter;
  if (!labels.some((l) => l.startsWith(next))) return { typed: '', hit: null };
  return labels.includes(next) ? { typed: '', hit: next } : { typed: next, hit: null };
}

export interface Item {
  title: string;
  source: 'menu' | 'hint';
  /** Menu path, or nothing for a control on screen. */
  path?: string;
  shortcut?: string;
  /** The label of a control on screen. */
  hint?: string;
}
export interface Match {
  item: Item;
  score: number;
  /** Which letters of the title matched. */
  at: number[];
}

/** ActionSearchWorker.swift, fuzzyScore */
export function fuzzyScore(query: string, target: string): { score: number; at: number[] } | null {
  const at: number[] = [];
  let score = 0;
  for (let i = 0; i < target.length && at.length < query.length; i++) {
    if (query[at.length] !== target[i]) continue;
    if (at.length && at[at.length - 1] === i - 1) score += 15;
    if (i === 0) score += 20;
    else if (' -_'.includes(target[i - 1] as string)) score += 10;
    score += 5;
    at.push(i);
  }
  if (at.length < query.length) return null;
  if (at.length > 1) score -= (at[at.length - 1] as number) - (at[0] as number) - (at.length - 1);
  return { score: score + Math.max(0, 30 - target.length), at };
}

/** ActionSearchWorker.swift, rankedCandidate: best of title and half of the menu path; ties keep their order. */
export function searchItems(items: readonly Item[], raw: string): Match[] {
  const query = raw.toLowerCase();
  if (!query) {
    return [...items.filter((i) => i.source === 'menu'), ...items.filter((i) => i.source === 'hint')].map((item) => ({ item, score: 0, at: [] }));
  }
  const found: Match[] = [];
  for (const item of items) {
    const title = fuzzyScore(query, item.title.toLowerCase());
    const path = item.path ? fuzzyScore(query, item.path.toLowerCase()) : null;
    const half = path ? Math.trunc(path.score / 2) : 0;
    if (title && title.score >= half) found.push({ item, score: title.score, at: title.at });
    else if (path && half > 0) found.push({ item, score: half, at: [] });
  }
  return found.sort((a, b) => b.score - a.score);
}

/** Grid Mode: ten columns on the home row, thirty rows on the letter block. Physical keys, like the app. */
const LETTER_ROWS = [
  'KeyQ KeyW KeyE KeyR KeyT KeyY KeyU KeyI KeyO KeyP',
  'KeyA KeyS KeyD KeyF KeyG KeyH KeyJ KeyK KeyL Semicolon',
  'KeyZ KeyX KeyC KeyV KeyB KeyN KeyM Comma Period Slash',
].map((r) => r.split(' '));
export const COLUMN_KEYS = LETTER_ROWS[1] as string[];
export const ROW_KEYS = LETTER_ROWS.flat();
/** What is printed on those keys (US and German layout). */
export const KEY_LABELS = { en: 'QWERTYUIOPASDFGHJKL;ZXCVBNM,./', de: 'QWERTZUIOPASDFGHJKLÖYXCVBNM,.-' };

/** PointerMotionModel.swift: distance in points after holding a key for t seconds. */
export function pointerDistance(t: number, precise = false): number {
  if (precise) return 125 * t;
  if (t <= 0.12) return 500 * t;
  const u = t - 0.12;
  return 60 + 5000 * u - 4500 * 0.4 * (1 - Math.exp(-u / 0.4));
}
export const pointerSpeed = (t: number, precise = false): number =>
  precise ? 125 : t <= 0.12 ? 500 : 5000 - 4500 * Math.exp(-(t - 0.12) / 0.4);
