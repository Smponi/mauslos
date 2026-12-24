// From a height field to few, compact triangles. A sheet of paper is flat, so all it needs is its outline: the line
// where the field crosses the sheet's height, thinned to the points that matter, and filled. That happens block by
// block: triangles stay small, and a sheet that is covered in a whole block is not drawn there at all.

/** A closed line, x, y, x, y, … in cells of the field, and which of its points lie on the rim of the block. */
export interface Ring {
  at: number[];
  rim: boolean[];
}

/**
 * Lines around everything ≥ k inside the block of cells from (x0, y0) to (x1, y1), closed along its rim. Marching
 * triangles; the field is w points wide. What is higher lies on one and the same side of every line.
 */
export function outlines(field: Float32Array, w: number, x0: number, y0: number, x1: number, y1: number, k: number): Ring[] {
  // the block with a margin of one point that is lower than any sheet
  const W = x1 - x0 + 3;
  const H = y1 - y0 + 3;
  const f = (q: number): number => {
    const i = (q % W) - 1;
    const j = Math.floor(q / W) - 1;
    return i < 0 || j < 0 || i > x1 - x0 || j > y1 - y0 ? -1 : (field[(y0 + j) * w + x0 + i] as number);
  };
  const high = new Uint8Array(W * H);
  for (let j = 0; j <= y1 - y0; j++) for (let i = 0; i <= x1 - x0; i++) if ((field[(y0 + j) * w + x0 + i] as number) >= k) high[(j + 1) * W + i + 1] = 1;
  // a line crosses edges of the triangles; edge = point · 3 + direction (0 right, 1 down, 2 both)
  const next = new Map<number, number>();
  const triangle = (a: number, b: number, c: number, ab: number, bc: number, ca: number): void => {
    const [i, j, l] = [high[a] as number, high[b] as number, high[c] as number];
    if (i === j && j === l) return;
    next.set(i > j ? ab : j > l ? bc : ca, i < j ? ab : j < l ? bc : ca);
  };
  for (let y = 0; y + 1 < H; y++) {
    for (let x = 0; x + 1 < W; x++) {
      const q = y * W + x;
      triangle(q, q + 1, q + W + 1, q * 3, (q + 1) * 3 + 1, q * 3 + 2);
      triangle(q, q + W + 1, q + W, q * 3 + 2, (q + W) * 3, q * 3 + 1);
    }
  }
  const reach = [1, W, W + 1];
  const rings: Ring[] = [];
  for (const [start] of next) {
    if (!next.has(start)) continue;
    const ring: Ring = { at: [], rim: [] };
    for (let e: number | undefined = start; e !== undefined; ) {
      const a = Math.floor(e / 3);
      const b = a + (reach[e % 3] as number);
      const [fa, fb] = [f(a), f(b)];
      const rim = fa < 0 || fb < 0;
      const t = rim ? (fa < 0 ? 1 : 0) : (k - fa) / (fb - fa);
      ring.at.push(x0 - 1 + (a % W) + (e % 3 === 1 ? 0 : t), y0 - 1 + Math.floor(a / W) + (e % 3 === 0 ? 0 : t));
      ring.rim.push(rim);
      const to: number | undefined = next.get(e);
      next.delete(e);
      e = to;
    }
    rings.push(ring);
  }
  return rings;
}

/**
 * Drops the points of a ring that lie closer than `by` to the line without them (Douglas–Peucker). Where the line meets
 * the rim it stays put, so that the next block goes on from the same point.
 */
export function thin({ at, rim }: Ring, by: number): Ring {
  const n = rim.length;
  const X = (i: number): number => at[(i % n) * 2] as number;
  const Y = (i: number): number => at[(i % n) * 2 + 1] as number;
  const keep = new Uint8Array(n);
  const fixed: number[] = [];
  for (let i = 0; i < n; i++) if (rim[i] !== rim[(i + 1) % n] || rim[i] !== rim[(i + n - 1) % n]) fixed.push(i);
  if (!fixed.length) {
    let far = 0;
    for (let i = 1, most = 0; i < n; i++) {
      const d = (X(i) - X(0)) ** 2 + (Y(i) - Y(0)) ** 2;
      if (d > most) [most, far] = [d, i];
    }
    fixed.push(0, far);
  }
  const todo: number[] = [];
  fixed.forEach((a, i) => {
    keep[a] = 1;
    todo.push(a, i + 1 < fixed.length ? (fixed[i + 1] as number) : (fixed[0] as number) + n);
  });
  while (todo.length) {
    const b = todo.pop() as number;
    const a = todo.pop() as number;
    const dx = X(b) - X(a);
    const dy = Y(b) - Y(a);
    const l = Math.hypot(dx, dy);
    let spot = -1;
    for (let i = a + 1, most = rim[(a + 1) % n] ? 1e-6 : by; i < b; i++) {
      const d = l ? Math.abs((X(i) - X(a)) * dy - (Y(i) - Y(a)) * dx) / l : Math.hypot(X(i) - X(a), Y(i) - Y(a));
      if (d > most) [most, spot] = [d, i];
    }
    if (spot < 0) continue;
    keep[spot % n] = 1;
    todo.push(a, spot, spot, b);
  }
  return { at: at.filter((_, i) => keep[i >> 1]), rim: rim.filter((_, i) => keep[i]) };
}

const area = (r: number[]): number => {
  let s = 0;
  for (let i = 0, j = r.length - 2; i < r.length; j = i, i += 2) s += (r[j] as number) * (r[i + 1] as number) - (r[i] as number) * (r[j + 1] as number);
  return s;
};
const inside = (r: number[], x: number, y: number): boolean => {
  let c = false;
  for (let i = 0, j = r.length - 2; i < r.length; j = i, i += 2) {
    const yi = r[i + 1] as number;
    const yj = r[j + 1] as number;
    if (yi > y !== yj > y && x < (((r[j] as number) - (r[i] as number)) * (y - yi)) / (yj - yi) + (r[i] as number)) c = !c;
  }
  return c;
};

/**
 * Fills lines (islands turn one way, holes the other) with triangles between their own points, so that nothing can gape
 * where two pieces meet. Returns point numbers, counted through all lines. A hole is tied to its island by the shortest
 * free bridge; then ears are cut off, the most compact one first.
 */
export function fill(rings: number[][]): number[] {
  const out: number[] = [];
  const x: number[] = [];
  const y: number[] = [];
  for (const r of rings) for (let i = 0; i < r.length; i += 2) x.push(r[i] as number), y.push(r[i + 1] as number);
  const turn = (a: number, b: number, c: number): number =>
    ((x[b] as number) - (x[a] as number)) * ((y[c] as number) - (y[a] as number)) - ((y[b] as number) - (y[a] as number)) * ((x[c] as number) - (x[a] as number));
  const long = (a: number, b: number): number => ((x[a] as number) - (x[b] as number)) ** 2 + ((y[a] as number) - (y[b] as number)) ** 2;
  let count = 0;
  const all = rings.map((r) => ({ r, area: area(r), points: Array.from({ length: r.length / 2 }, () => count++) }));
  const islands = all.filter((o) => o.area > 0).sort((a, b) => a.area - b.area);
  const holes = islands.map(() => [] as number[][]);
  for (const o of all) if (o.area < 0) holes[islands.findIndex((i) => i.area > -o.area && inside(i.r, o.r[0] as number, o.r[1] as number))]?.push(o.points);
  const crosses = (a: number, b: number, c: number, d: number): boolean =>
    turn(a, b, c) > 0 !== turn(a, b, d) > 0 && turn(c, d, a) > 0 !== turn(c, d, b) > 0;

  islands.forEach((island, n) => {
    let line = island.points;
    const left = holes[n] as number[][];
    while (left.length) {
      const pairs: [number, number, number, number][] = [];
      left.forEach((hole, h) => hole.forEach((p, i) => line.forEach((q, j) => pairs.push([long(p, q), h, i, j]))));
      const lines = [line, ...left];
      const free = ([, h, i, j]: (typeof pairs)[number]): boolean => {
        const [p, q] = [(left[h] as number[])[i] as number, line[j] as number];
        return !lines.some((l) => l.some((a, e) => {
          const b = l[(e + 1) % l.length] as number;
          return a !== p && a !== q && b !== p && b !== q && crosses(p, q, a, b);
        }));
      };
      const [, h, i, j] = pairs.sort((a, b) => a[0] - b[0]).find(free) ?? (pairs[0] as [number, number, number, number]);
      const [hole] = left.splice(h, 1) as [number[]];
      line = [...line.slice(0, j + 1), ...hole.slice(i), ...hole.slice(0, i + 1), ...line.slice(j)];
    }
    while (line.length > 3) {
      const N = line.length;
      let best = -1;
      let least = Infinity;
      for (let i = 0; i < N; i++) {
        const [a, b, c] = [line[(i + N - 1) % N] as number, line[i] as number, line[(i + 1) % N] as number];
        const t = turn(a, b, c);
        const cost = t === 0 ? -1 : long(a, c);
        if (t < 0 || cost >= least) continue;
        // no other corner may lie in the ear
        if (t > 0 && line.some((p) => p !== a && p !== b && p !== c && turn(a, b, p) >= 0 && turn(b, c, p) >= 0 && turn(c, a, p) >= 0 && long(p, a) && long(p, b) && long(p, c))) continue;
        [least, best] = [cost, i];
      }
      if (best < 0) best = 0; // a knot, left by rounding
      if (least >= 0) out.push(line[(best + N - 1) % N] as number, line[best] as number, line[(best + 1) % N] as number);
      line.splice(best, 1);
    }
    if (line.length === 3) out.push(...line);
  });
  return out;
}
