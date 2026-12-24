// The map as a landscape of stacked paper, computed off the main thread: one height field, cut into LEVELS sheets
// (marching triangles), plus the trail, the trees and the hut. Ported from the launch film's terrain.
import { clamp, lerp, rng, smooth, type Vec2 } from './math.ts';
import { fill, outlines, thin } from './outline.ts';
import { HUT, LAKE, LEVELS, SUMMIT, WINDOW } from './place.ts';
import { buildSolids } from './solids.ts';

const DOMAIN = [-1300, -2300, 3300, 1500] as const;

const random = rng(7);
const PERM = Array.from({ length: 512 }, () => Math.floor(random() * 4096));
const GX = new Float64Array(4096);
const GY = new Float64Array(4096);
for (let i = 0; i < 4096; i++) {
  const a = random() * 6.2832;
  GX[i] = Math.cos(a);
  GY[i] = Math.sin(a);
}
const noise = (x: number, y: number): number => {
  const x0 = Math.floor(x);
  const y0 = Math.floor(y);
  const fx = x - x0;
  const fy = y - y0;
  const [a, b] = [PERM[x0 & 255] as number, PERM[(x0 + 1) & 255] as number];
  const [c, d] = [PERM[(y0 & 255) + 256] as number, PERM[((y0 + 1) & 255) + 256] as number];
  const g = (i: number, dx: number, dy: number): number => (GX[i & 4095] as number) * dx + (GY[i & 4095] as number) * dy;
  const qx = fx * fx * fx * (fx * (fx * 6 - 15) + 10);
  const qy = fy * fy * fy * (fy * (fy * 6 - 15) + 10);
  return lerp(lerp(g(a + c, fx, fy), g(b + c, fx - 1, fy), qx), lerp(g(a + d, fx, fy - 1), g(b + d, fx - 1, fy - 1), qx), qy) * 1.5;
};
const peak = (x: number, y: number, u: number, v: number, r: number, p: number): number =>
  1 / (1 + (((x - u) ** 2 + (y - v) ** 2) / (r * r)) ** p);

// The ranges behind and beside the summit: u, v, radius, height.
const RANGES = [
  [250, -380, 300, 0.36], [1000, -600, 330, 0.34], [1750, -250, 330, 0.4], [-450, -700, 420, 0.46],
  [620, -1250, 460, 0.42], [1650, -1300, 480, 0.5], [2500, -900, 480, 0.5], [-900, -1700, 520, 0.56],
  [2900, -1900, 520, 0.56], [300, -2000, 500, 0.5], [1300, -2150, 520, 0.46], [2150, 380, 280, 0.3],
  [-420, 330, 330, 0.3],
] as const;

const height = (u: number, v: number): number => {
  const wx = u + noise(u / 330, v / 330) * 85 + noise(u / 120 + 9, v / 120) * 20;
  const wy = v + noise(u / 330 + 40, v / 330 + 7) * 85 + noise(u / 120, v / 120 + 5) * 20;
  const s = Math.hypot(u - SUMMIT[0], v - SUMMIT[1]);
  const near = smooth(1 - s / 110); // the summit stays exactly where the flag goes
  const x = lerp(wx, u, near);
  const y = lerp(wy, v, near);
  const th = Math.atan2(v - SUMMIT[1], u - SUMMIT[0]);
  const arm = 1 + 0.3 * Math.cos(3 * th - 5.75 + s / 300) + 0.13 * Math.cos(5 * th + 2 - s / 140); // three ridges
  const sr = Math.hypot(x - SUMMIT[0], y - SUMMIT[1]) / lerp(1, arm, smooth(s / 120));
  let h = 0.5 / (1 + (sr / 235) ** 2.3) + 0.6 * Math.exp(-(sr ** 0.95) / 92);
  h += 0.3 * peak(x, y, 1300, 400, 150, 1.2) + 0.27 * peak(x, y, 640, 230, 170, 1.2);
  h += 0.12 * peak(x, y, 1060, 560, 130, 1.2);
  for (const [a, b, r, k] of RANGES) {
    const d = ((x - a) * (x - a) + (y - b) * (y - b)) / (r * r);
    h += k / (1 + d * Math.sqrt(Math.sqrt(d))); // d ** 1.25
  }
  const ridge = 1 - Math.abs(noise(wx / 210 + 3, wy / 210 + 11));
  h += ((ridge - 0.72) * 0.2 * smooth(h * 2.2) + noise(u / 90, v / 90) * 0.03) * (1 - near);
  h *= lerp(1, 0.3, smooth((v - 560) / 330)); // the valley to the south
  const lake = Math.hypot((u - LAKE[0]) / 1.55, v - LAKE[1]) + noise(u / 90, v / 90 + 3) * 34;
  h = lerp(0.004, h + 0.035, smooth((lake - 66) / 120));
  return Math.min(0.992, clamp(h * 0.845));
};
const level = (h: number): number => Math.min(LEVELS - 1, Math.floor(h * LEVELS));

/** How far an outline may stray from the height field when it is thinned, in points; half of it on the map, which is seen
 * from close by. */
const STRAY = 0.5;
/** Cells to a block. */
const BLOCK = 16;

/**
 * The sheets. A vertex has 8 bytes: i16 x, y (quarter points) · i8 sheet · i8 normal x, y (walls only) · i8 openness, negative at the foot of a wall.
 * `relief` holds what varies on top of a sheet, for a texture: height in sheets, openness, slope x, y (sheets on 6 points; positive where it faces that way).
 */
function buildSheets(step: number): Pick<Landscape, 'data' | 'index' | 'relief' | 'size'> {
  const [u0, v0, u1, v1] = DOMAIN;
  const W = Math.round((u1 - u0) / step);
  const H = Math.round((v1 - v0) / step);
  const w = W + 1;
  const h = new Float32Array(w * (H + 1));
  for (let j = 0; j <= H; j++) for (let i = 0; i <= W; i++) h[j * w + i] = height(u0 + i * step, v0 + j * step) * LEVELS;
  const at = (i: number, j: number): number => h[clamp(j, 0, H) * w + clamp(i, 0, W)] as number;

  // No slivers: islands and holes of a few cells are cut away, on every sheet. Only the cells next to a sheet's height
  // can belong to one; a patch is large as soon as it has enough cells or touches a patch already known to be large.
  const small = Math.round(900 / (step * step));
  const seen = new Int32Array(h.length);
  const beside: number[][] = Array.from({ length: LEVELS + 1 }, () => []);
  h.forEach((x, q) => beside[Math.floor(x)]?.push(q));
  for (let k = 1, mark = 0; k < LEVELS; k++) {
    for (const up of [true, false]) {
      mark++;
      const inside = (q: number): boolean => (h[q] as number) >= k === up;
      for (const s of beside[up ? k : k - 1] as number[]) {
        if (seen[s] === mark || !inside(s)) continue;
        const cells = [s];
        seen[s] = mark;
        for (let i = 0; i < cells.length && cells.length < small; i++) {
          const q = cells[i] as number;
          const x = q % w;
          for (const o of [x > 0 ? q - 1 : -1, x < W ? q + 1 : -1, q - w, q + w]) {
            if (o < 0 || o >= h.length || !inside(o) || cells.includes(o)) continue;
            if (seen[o] === mark) cells.length = small;
            else cells.push(o);
            seen[o] = mark;
          }
        }
        if (cells.length >= small) continue;
        for (const q of cells) {
          h[q] = up ? k - 0.02 : k + 0.02;
          (beside[up ? k - 1 : k] as number[]).push(q);
        }
      }
    }
  }

  // How open the sky is above each point: the height field against two blurred copies of itself.
  const blur = (r: number): Float32Array => {
    let src = h;
    for (const [d, len, lines, stride] of [[1, w, H + 1, w], [w, H + 1, w, 1]] as const) {
      const out = new Float32Array(h.length);
      for (let l = 0; l < lines; l++) {
        const base = l * stride;
        const get = (i: number): number => src[base + clamp(i, 0, len - 1) * d] as number;
        let sum = 0;
        for (let i = -r; i <= r; i++) sum += get(i);
        for (let i = 0; i < len; i++) {
          out[base + i * d] = sum / (2 * r + 1);
          sum += get(i + r + 1) - get(i - r);
        }
      }
      src = out;
    }
    return src;
  };
  const b1 = blur(Math.round(42 / step));
  const b2 = blur(Math.round(150 / step));
  const open = h.map((x, i) => clamp(1 - 0.17 * Math.max(0, (b1[i] as number) - x) - 0.085 * Math.max(0, (b2[i] as number) - x), 0.25));

  const relief = new Float32Array(h.length * 4);
  for (let j = 0, q = 0; j <= H; j++) {
    for (let i = 0; i <= W; i++, q += 4) {
      const x = (at(i + 1, j) - at(i - 1, j)) * (3 / step);
      const y = (at(i, j + 1) - at(i, j - 1)) * (3 / step);
      relief[q] = h[q / 4] as number;
      relief[q + 1] = open[q / 4] as number;
      relief[q + 2] = -x;
      relief[q + 3] = y;
    }
  }

  const vertices: number[] = [];
  const index: number[] = [];
  const block = (i0: number, j0: number, stray: number): void => {
    const [i1, j1] = [Math.min(W, i0 + BLOCK), Math.min(H, j0 + BLOCK)];
    let lo = LEVELS;
    let hi = 0;
    for (let j = j0; j <= j1; j++) {
      for (let i = i0; i <= i1; i++) {
        const x = h[j * w + i] as number;
        if (x < lo) lo = x;
        if (x > hi) hi = x;
      }
    }
    // the highest sheet first: what it hides need not be painted
    for (let k = Math.floor(hi); k >= Math.floor(lo); k--) {
      const rings = outlines(h, w, i0, j0, i1, j1, k).map((r) => thin(r, stray / step)).filter((r) => r.rim.length > 2);
      const tops = rings.map((r) => r.at.map((x, i) => Math.round(x * step * 4) + (i % 2 ? v0 : u0) * 4));
      const base = vertices.length / 6;
      const vertex = (x: number, y: number, z: number, wall: number): void => {
        const q = (clamp(Math.round((y / 4 - v0) / step), 0, H) * w + clamp(Math.round((x / 4 - u0) / step), 0, W)) * 4;
        const [sx, sy] = [relief[q + 2] as number, relief[q + 3] as number];
        const l = Math.hypot(sx, sy) || 1;
        vertices.push(x, -y, z, wall && (sx / l) * 127, wall && (sy / l) * 127, (relief[q + 1] as number) * (wall === 2 ? -127 : 127));
      };
      for (const r of tops) for (let i = 0; i < r.length; i += 2) vertex(r[i] as number, r[i + 1] as number, k, 0);
      for (const i of fill(tops)) index.push(base + i);
      rings.forEach(({ rim }, n) => {
        const r = tops[n] as number[];
        const first = vertices.length / 6;
        // walls go down where the sheet ends, not where the block does
        const has = rim.map((x, i) => !x || !rim[(i + 1) % rim.length]);
        const at = rim.map(() => 0);
        rim.forEach((_, i) => {
          if (!has[i] && !has[(i + rim.length - 1) % rim.length]) return;
          at[i] = vertices.length / 6;
          for (const z of [k, k - 1]) vertex(r[i * 2] as number, r[i * 2 + 1] as number, z, z === k ? 1 : 2);
        });
        if (first === vertices.length / 6 || !k) return;
        has.forEach((yes, i) => {
          const [a, b] = [at[i] as number, at[(i + 1) % rim.length] as number];
          if (yes) index.push(a, b, a + 1, a + 1, b, b + 1);
        });
      });
    }
  };
  // the map's window is seen from close by
  const near = (i: number, j: number): boolean =>
    u0 + i * step < WINDOW.x + WINDOW.w && u0 + (i + BLOCK) * step > WINDOW.x && v0 + j * step < WINDOW.y + WINDOW.h && v0 + (j + BLOCK) * step > WINDOW.y;
  for (let j = 0; j < H; j += BLOCK) for (let i = 0; i < W; i += BLOCK) block(i, j, near(i, j) ? STRAY / 2 : STRAY);
  const n = vertices.length / 6;
  const data = new ArrayBuffer(n * 8);
  const i16 = new Int16Array(data);
  const i8 = new Int8Array(data);
  for (let i = 0; i < n; i++) {
    for (let k = 0; k < 2; k++) i16[i * 4 + k] = vertices[i * 6 + k] as number;
    for (let k = 2; k < 6; k++) i8[i * 8 + 2 + k] = vertices[i * 6 + k] as number;
  }
  return { data, index: Uint32Array.from(index), relief, size: [w, H + 1] };
}

/** From the hut by the lake to the summit, in long bends: [u, v, sheet] … */
function buildTrail(): [number, number, number][] {
  const K: Vec2[] = [
    HUT, [850, 706], [820, 660], [872, 622], [950, 626], [1012, 590], [985, 540], [905, 524], [862, 484], [905, 446],
    [985, 448], [1040, 412], [1022, 368], [960, 352], [930, 318], [958, 288], SUMMIT,
  ];
  const pick = (i: number): Vec2 => K[clamp(i, 0, K.length - 1)] as Vec2;
  const line: Vec2[] = [];
  for (let i = 0; i + 1 < K.length; i++) {
    const [a, b, c, d] = [pick(i - 1), pick(i), pick(i + 1), pick(i + 2)];
    for (let j = 0; j < 20; j++) {
      const t = j / 20;
      const f = (k: 0 | 1): number =>
        0.5 * (2 * b[k] + (c[k] - a[k]) * t + (2 * a[k] - 5 * b[k] + 4 * c[k] - d[k]) * t * t + (3 * b[k] - a[k] - 3 * c[k] + d[k]) * t ** 3);
      line.push([f(0), f(1)]);
    }
  }
  line.push(SUMMIT);
  const z = line.map(([u, v]) =>
    Math.max(...[[0, 0], [5, 0], [-5, 0], [0, 5], [0, -5]].map(([a, b]) => level(height(u + (a as number), v + (b as number))))),
  );
  const Z = (i: number): number => z[clamp(i, 0, z.length - 1)] as number;
  for (let i = 1; i < z.length; i++) z[i] = Math.max(Z(i), Z(i - 1) - 0.6);
  for (let i = z.length - 2; i >= 0; i--) z[i] = Math.max(Z(i), Z(i + 1) - 0.4);
  return line.map((p, i) => {
    let a = 0;
    let s = 0;
    for (let k = -4; k <= 4; k++) {
      const g = Math.exp((-k * k) / 7);
      a += Z(i + k) * g;
      s += g;
    }
    return [p[0], p[1], Math.max(a / s + 0.12, Z(i) - 0.45)];
  });
}

/** [u, v, sheet, size, tint] … */
function buildTrees(trail: [number, number, number][]): number[][] {
  const r = rng(99);
  const out: number[][] = [];
  for (let k = 0; k < 20000 && out.length < 1300; k++) {
    const u = lerp(-300, 2200, r());
    const v = lerp(-300, 1300, r());
    const h = height(u, v);
    const f = (h * LEVELS) % 1;
    if (h < 0.045 || h > 0.36 || noise(u / 150 + 5, v / 150) + (0.22 - h) * 1.4 < 0.12 || f < 0.12 || f > 0.88) continue;
    if (trail.some((p) => Math.hypot(p[0] - u, p[1] - v) < 17) || Math.hypot(u - HUT[0], v - HUT[1]) < 34) continue;
    if (out.some((o) => Math.abs((o[0] as number) - u) < 9 && Math.abs((o[1] as number) - v) < 9)) continue;
    out.push([u, v, level(h), 0.75 + 0.6 * r(), r()]);
  }
  return out;
}

export interface Landscape {
  data: ArrayBuffer;
  index: Uint32Array<ArrayBuffer>;
  relief: Float32Array<ArrayBuffer>;
  /** Of the relief, in samples. */
  size: Vec2;
  /** Point (u, v) → place in the texture: subtract the first two, multiply by the others. Samples lie amid the texels. */
  frame: [u: number, v: number, w: number, h: number];
  solids: Float32Array<ArrayBuffer>;
  /** Sheet number on a 12-point grid over the display, for flags planted anywhere. */
  levels: Uint8Array;
}

/** Asked with the distance between two samples of the height field, in points. */
self.onmessage = (e: MessageEvent<number>): void => {
  const step = e.data;
  const sheets = buildSheets(step);
  const trail = buildTrail();
  const levels = new Uint8Array(127 * 83);
  for (let j = 0; j < 83; j++) for (let i = 0; i < 127; i++) levels[j * 127 + i] = level(height(i * 12, j * 12));
  const solids = buildSolids({ trail, trees: buildTrees(trail), hut: level(height(...HUT)) });
  const [w, h] = sheets.size;
  const out: Landscape = { ...sheets, frame: [DOMAIN[0] - step / 2, DOMAIN[1] - step / 2, 1 / (w * step), 1 / (h * step)], solids, levels };
  self.postMessage(out, { transfer: [sheets.data, sheets.index.buffer, sheets.relief.buffer, solids.buffer] });
};
