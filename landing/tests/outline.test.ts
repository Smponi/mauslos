// The paper sheets: outlines of a height field, thinned and filled, block by block, without gaps or overlaps.
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { fill, outlines, thin } from '../src/scripts/take/outline.ts';

const W = 65;
const field = new Float32Array(W * W).map((_, q) => {
  const [x, y] = [q % W, Math.floor(q / W)];
  return 4 + 2.4 * Math.sin(x / 7 + 2 * Math.sin(y / 11)) + 2.3 * Math.cos(y / 6 + x / 31);
});
const area = (r: number[]): number => {
  let s = 0;
  for (let i = 0, j = r.length - 2; i < r.length; j = i, i += 2) s += (r[j] ?? 0) * (r[i + 1] ?? 0) - (r[i] ?? 0) * (r[j + 1] ?? 0);
  return s / 2;
};

test('triangles cover exactly what the outlines enclose', () => {
  for (let k = 1; k < 9; k++) {
    const rings = outlines(field, W, 0, 0, W - 1, W - 1, k).map((r) => thin(r, 0.03).at);
    const points = rings.flat();
    let sum = 0;
    const index = fill(rings);
    for (let i = 0; i < index.length; i += 3) {
      const a = area([0, 1, 2].flatMap((c) => [points[(index[i + c] ?? 0) * 2] ?? 0, points[(index[i + c] ?? 0) * 2 + 1] ?? 0]));
      assert.ok(a >= 0, 'no triangle lies the wrong way round');
      sum += a;
    }
    const want = rings.reduce((s, r) => s + area(r), 0);
    assert.ok(Math.abs(sum - want) < 1e-6 * Math.max(1, want), `sheet ${k}: ${sum} instead of ${want}`);
  }
});

test('neighbouring blocks share the points where a line crosses their border', () => {
  const onBorder = (x0: number, x1: number): string[] =>
    outlines(field, W, x0, 0, x1, 32, 4)
      .map((r) => thin(r, 0.03))
      .flatMap(({ at }) => at.flatMap((x, i) => (i % 2 === 0 && x === 32 ? [String(at[i + 1])] : [])))
      .sort();
  assert.ok(onBorder(0, 32).length > 1);
  assert.deepEqual(onBorder(0, 32), onBorder(32, 64));
});
