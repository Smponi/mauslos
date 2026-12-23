// Both languages have the same shape, the same kinds of values, and the same markup.
import assert from 'node:assert/strict';
import { test } from 'node:test';
import de from '../src/i18n/de.ts';
import en from '../src/i18n/en.ts';

const shape = (x: unknown, at: string, out: Map<string, string>): Map<string, string> => {
  if (typeof x === 'string') out.set(at, `text${x.includes('*') ? ' in two halves' : ''}${x === '' ? ' (empty)' : ''}`);
  else if (typeof x === 'function') out.set(at, 'function');
  else for (const [k, v] of Object.entries(x as object)) shape(v, `${at}.${k}`, out);
  return out;
};

test('en and de match key by key', () => {
  const a = shape(en, '', new Map());
  const b = shape(de, '', new Map());
  a.delete('.changelog.notesLang'); // only the German pages need to say that the notes are in English
  b.delete('.changelog.notesLang');
  assert.deepEqual([...b.keys()].sort(), [...a.keys()].sort());
  for (const [k, v] of a) assert.equal(b.get(k), v, k);
});

test('inline HTML is balanced and nothing but <kbd>', () => {
  for (const [lang, d] of [['en', en], ['de', de]] as const) {
    const text = JSON.stringify(d);
    assert.equal(text.match(/<kbd>/g)?.length, text.match(/<\/kbd>/g)?.length, lang);
    assert.equal(text.replace(/<\/?kbd>/g, '').match(/<[a-z/]/), null, lang);
  }
});
