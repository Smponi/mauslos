// The script of the stage: it has to be playable with real keys, in both languages.
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { dict, langs } from '../src/i18n/index.ts';
import { searchItemsFor } from '../src/lib/items.ts';
import { makeLabels } from '../src/scripts/mauslos.ts';
import { DISPLAY, basis, planeMatrix, project, unproject, viewProjection } from '../src/scripts/take/camera.ts';
import { cameraAt } from '../src/scripts/take/path.ts';
import { OPEN, SUMMIT } from '../src/scripts/take/place.ts';
import { beatAt, findBeat, type Input, press, type Shot, writeScript, type World } from '../src/scripts/take/script.ts';

const world = (lang: 'en' | 'de'): World => ({
  labels: makeLabels(38).map((label) => ({ label, name: label, at: label === 'sg' ? OPEN : [1, 1] })),
  ...searchItemsFor(lang),
});
const letter = (c: string): Input => ({ key: `Key${c.toUpperCase()}` });

for (const lang of langs) {
  test(`${lang}: every key of the script leads to its next beat`, () => {
    const query = dict(lang).action.query;
    const beats = writeScript(query);
    const keys: Input[] = [
      { tap: true }, letter('s'), letter('g'), { hold: 'KeyG' }, letter('j'), letter('o'), { key: 'Space' }, { hold: 'KeyA' },
      ...[...query].map(letter), { key: 'Enter' },
    ];
    assert.equal(keys.length, beats.length - 1);
    let shot = beats[0]?.shot as Shot;
    keys.forEach((k, i) => {
      const r = press(shot, k, world(lang));
      if (!r) throw new Error(`beat ${beats[i + 1]?.name} refuses its key`);
      shot = r.shot;
      assert.equal(findBeat(beats, i, shot), i + 1, `beat ${beats[i + 1]?.name}`);
    });
    assert.ok(shot.go);
    assert.deepEqual(shot.flag, SUMMIT);
  });
}

test('keys mean nothing while no mode is open', () => {
  const beats = writeScript('start');
  assert.equal(press((beats[0] as (typeof beats)[0]).shot, letter('s'), world('en')), null);
  assert.equal(press((beats[0] as (typeof beats)[0]).shot, { key: 'Space' }, world('en')), null);
});

test('the grid clicks inside a cell, nudges, steps back', () => {
  const beats = writeScript('start');
  const cell = (beats.find((b) => b.name === 'row') as (typeof beats)[0]).shot;
  assert.deepEqual(press(cell, letter('q'), world('en'))?.shot.flag, [(6 + 0.05) * (DISPLAY.w / 10), (8 + 1 / 6) * (DISPLAY.h / 30)]);
  assert.equal(press(cell, letter('l'), world('en'))?.shot.aim?.[0], SUMMIT[0] + 5);
  assert.equal(press(cell, { key: 'Backspace' }, world('en'))?.shot.grid, 2);
  assert.equal(press(cell, { key: 'Escape' }, world('en'))?.shot.grid, 0);
});

test('beats are in order', () => {
  const beats = writeScript('los');
  for (let i = 1; i < beats.length; i++) assert.ok((beats[i]?.at ?? 0) > (beats[i - 1]?.at ?? 0));
  assert.equal(beatAt(beats, -0.5), 0);
  assert.equal(beatAt(beats, 9), beats.length - 1);
});

test('HTML, canvas and WebGL see the same point through the camera', () => {
  for (const s of [0, 1.3, 2.2, 3.6, 5]) {
    const b = basis(cameraAt(s, 0, 1.6), 1440, 900);
    const [x, y] = project(b, 700, 300, 5);
    const back = unproject(b, x, y, 5);
    assert.ok(Math.hypot(back[0] - 700, back[1] - 300) < 1e-6);
    const m = planeMatrix(b, 5).match(/-?[\d.]+/g)?.slice(1).map(Number) as number[]; // skip the 3 of matrix3d
    const at = (r: number): number => (m[r] ?? 0) * 700 + (m[4 + r] ?? 0) * 300 + (m[12 + r] ?? 0);
    assert.ok(Math.abs(at(0) / at(3) - x) < 0.05 && Math.abs(at(1) / at(3) - y) < 0.05);
    const v = viewProjection(b);
    const clip = (r: number): number => (v[r] ?? 0) * 700 + (v[4 + r] ?? 0) * -300 + (v[8 + r] ?? 0) * 5 + (v[12 + r] ?? 0);
    assert.ok(Math.abs((clip(0) / clip(3) / 2 + 0.5) * 1440 - x) < 0.05);
    assert.ok(Math.abs((0.5 - clip(1) / clip(3) / 2) * 900 - y) < 0.05);
  }
});
