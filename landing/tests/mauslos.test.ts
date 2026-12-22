// What the demos claim to be: the app's own rules. Expected values come from docs/user/modes.md,
// docs/engineering/pointer-motion.md and the app's Swift sources. Runs with plain `node --test`.
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { fuzzyScore, makeLabels, pointerDistance, pointerSpeed, searchItems, typeLabel } from '../src/scripts/mauslos.ts';

test('labels: one length for all, home row, depth first', () => {
  assert.deepEqual(makeLabels(3), ['a', 's', 'd']);
  assert.equal(makeLabels(9).at(-1), 'l');
  assert.deepEqual(makeLabels(11).slice(0, 10), ['aa', 'as', 'ad', 'af', 'ag', 'ah', 'aj', 'ak', 'al', 'sa']);
  assert.equal(makeLabels(82)[0], 'aaa');
  assert.equal(new Set(makeLabels(200)).size, 200);
});

test('typing narrows, completes, and starts over on a wrong letter', () => {
  const labels = makeLabels(38);
  assert.deepEqual(typeLabel(labels, '', 's'), { typed: 's', hit: null });
  assert.deepEqual(typeLabel(labels, 's', 'g'), { typed: '', hit: 'sg' });
  assert.deepEqual(typeLabel(labels, 's', 'x'), { typed: '', hit: null });
});

test('palette: the app’s score', () => {
  // 20 start + 5·5 letters + 4·15 in a row + (30 − 11) for a short title
  assert.equal(fuzzyScore('start', 'start route')?.score, 124);
  assert.equal(fuzzyScore('xyz', 'start route'), null);
  const items = [
    { title: 'Getting Started', source: 'menu', path: 'Help' },
    { title: 'Start Route', source: 'menu', path: 'Route' },
    { title: 'Share', source: 'hint', hint: 'af' },
  ] as const;
  assert.deepEqual(searchItems(items, 'start').map((m) => m.item.title), ['Start Route', 'Getting Started']);
  assert.equal(searchItems(items, 'route')[0]?.item.title, 'Start Route');
  assert.equal(searchItems(items, '').length, 3);
});

test('pointer: the measured curve (pointer-motion.md)', () => {
  for (const [t, speed, distance] of [[0.05, 500, 25], [0.12, 500, 60], [0.25, 1749, 211], [0.5, 3260, 856], [1, 4501, 2859], [1.5, 4857, 5217]] as const) {
    assert.equal(Math.round(pointerSpeed(t)), speed);
    assert.equal(Math.round(pointerDistance(t)), distance);
  }
  assert.ok(pointerDistance(0.675) < 1512 && pointerDistance(0.685) > 1512, 'a MacBook display in 0.68 s');
  assert.ok(Math.abs(pointerDistance(1 / 120, true) - 1.04) < 0.01, 'about 1 pt per frame with shift');
});
