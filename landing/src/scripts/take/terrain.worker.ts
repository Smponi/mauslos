// The map as a landscape of stacked paper, computed off the main thread: one height field, cut into LEVELS sheets
// (marching triangles), plus the trail, the trees and the hut. Ported from the launch film's terrain.
import { clamp, lerp, rng, smooth, type Vec2 } from './math.ts';
import { HUT, LAKE, LEVELS, SUMMIT } from './place.ts';
import { buildSolids } from './solids.ts';

const DOMAIN = [-1300, -2300, 3300, 1500] as const;

const random = rng(7);
const PERM = Array.from({ length: 512 }, () => Math.floor(random() * 4096));
const GRAD = Array.from({ length: 4096 }, (): Vec2 => {
  const a = random() * 6.2832;
  return [Math.cos(a), Math.sin(a)];
});
const noise = (x: number, y: number): number => {
  const x0 = Math.floor(x);
  const y0 = Math.floor(y);
  const fx = x - x0;
  const fy = y - y0;
  const q = (a: number): number => a * a * a * (a * (a * 6 - 15) + 10);
  const d = (i: number, j: number): number => {
    const g = GRAD[((PERM[(x0 + i) & 255] as number) + (PERM[((y0 + j) & 255) + 256] as number)) & 4095] as Vec2;
    return g[0] * (fx - i) + g[1] * (fy - j);
  };
  return lerp(lerp(d(0, 0), d(1, 0), q(fx)), lerp(d(0, 1), d(1, 1), q(fx)), q(fy)) * 1.5;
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
  for (const [a, b, r, k] of RANGES) h += k * peak(x, y, a, b, r, 1.25);
  const ridge = 1 - Math.abs(noise(wx / 210 + 3, wy / 210 + 11));
  h += ((ridge - 0.72) * 0.2 * smooth(h * 2.2) + noise(u / 90, v / 90) * 0.03) * (1 - near);
  h *= lerp(1, 0.3, smooth((v - 560) / 330)); // the valley to the south
  const lake = Math.hypot((u - LAKE[0]) / 1.55, v - LAKE[1]) + noise(u / 90, v / 90 + 3) * 34;
  h = lerp(0.004, h + 0.035, smooth((lake - 66) / 120));
  return Math.min(0.992, clamp(h * 0.845));
};
const level = (h: number): number => Math.min(LEVELS - 1, Math.floor(h * LEVELS));

/** 12 bytes a vertex: i16 x, y (half points) · u8 sheet · i8 slope or wall normal · u8 wall · u8 openness · u8 edge */
function buildSheets(step: number): { data: ArrayBuffer; count: number } {
  const [u0, v0, u1, v1] = DOMAIN;
  const W = Math.round((u1 - u0) / step);
  const H = Math.round((v1 - v0) / step);
  const w = W + 1;
  const h = new Float32Array(w * (H + 1));
  for (let j = 0; j <= H; j++) for (let i = 0; i <= W; i++) h[j * w + i] = height(u0 + i * step, v0 + j * step) * LEVELS;
  const at = (i: number, j: number): number => h[clamp(j, 0, H) * w + clamp(i, 0, W)] as number;

  // No slivers: islands and holes of a few cells are cut away, on every sheet.
  const small = Math.round(900 / (step * step));
  const seen = new Int32Array(h.length);
  const stack = new Int32Array(h.length);
  let mark = 0;
  for (let k = 1; k < LEVELS; k++) {
    for (const up of [true, false]) {
      mark++;
      const inside = (q: number): boolean => (up ? (h[q] as number) >= k : (h[q] as number) < k);
      for (let s = 0; s < h.length; s++) {
        if (seen[s] === mark || Math.abs((h[s] as number) - k) > 1 || !inside(s)) continue;
        let n = 0;
        let top = 0;
        const cells: number[] = [];
        stack[top++] = s;
        seen[s] = mark;
        while (top) {
          const q = stack[--top] as number;
          if (n++ < small) cells.push(q);
          const x = q % w;
          for (const o of [x > 0 ? q - 1 : -1, x < W ? q + 1 : -1, q - w, q + w]) {
            if (o < 0 || o >= h.length || seen[o] === mark || !inside(o)) continue;
            seen[o] = mark;
            stack[top++] = o;
          }
        }
        if (n < small) for (const q of cells) h[q] = up ? k - 0.02 : k + 0.02;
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

  const slope = (x: number, y: number): Vec2 => {
    const i = clamp(Math.round(x), 0, W);
    const j = clamp(Math.round(y), 0, H);
    return [(at(i + 1, j) - at(i - 1, j)) * (3 / step), (at(i, j + 1) - at(i, j - 1)) * (3 / step)];
  };

  let bytes = new ArrayBuffer(12 * 1.2e6);
  let i16 = new Int16Array(bytes);
  let i8 = new Int8Array(bytes);
  let u8 = new Uint8Array(bytes);
  let n = 0;
  type P = readonly [x: number, y: number, h: number, open: number];
  const put = (p: P, k: number, nx: number, ny: number, wall: number, edge: number): void => {
    if ((n + 1) * 12 > bytes.byteLength) {
      const more = new ArrayBuffer(bytes.byteLength * 1.5);
      new Uint8Array(more).set(u8);
      bytes = more;
      i16 = new Int16Array(bytes);
      i8 = new Int8Array(bytes);
      u8 = new Uint8Array(bytes);
    }
    i16[n * 6] = (u0 + p[0] * step) * 2;
    i16[n * 6 + 1] = -(v0 + p[1] * step) * 2;
    const b = n * 12;
    u8[b + 4] = k;
    i8[b + 5] = clamp(nx, -1, 1) * 127;
    i8[b + 6] = clamp(-ny, -1, 1) * 127;
    u8[b + 7] = wall;
    u8[b + 8] = p[3] * 255;
    u8[b + 9] = clamp(edge) * 255;
    n++;
  };
  const mid = (p: P, q: P, k: number): P => {
    const s = (k - p[2]) / (q[2] - p[2]);
    return [lerp(p[0], q[0], s), lerp(p[1], q[1], s), k, lerp(p[3], q[3], s)];
  };
  const triangle = (T: readonly [P, P, P]): void => {
    const lo = Math.floor(Math.min(T[0][2], T[1][2], T[2][2]));
    const hi = Math.floor(Math.max(T[0][2], T[1][2], T[2][2]));
    for (let k = lo; k <= hi; k++) {
      const poly: P[] = [];
      const cut: P[] = [];
      for (let i = 0; i < 3; i++) {
        const p = T[i] as P;
        const q = T[(i + 1) % 3] as P;
        if (p[2] >= k) poly.push(p);
        if (p[2] >= k !== q[2] >= k) {
          const m = mid(p, q, k);
          poly.push(m);
          cut.push(m);
        }
      }
      for (let i = 1; i + 1 < poly.length; i++) {
        for (const p of [poly[0], poly[i], poly[i + 1]] as P[]) {
          const g = slope(p[0], p[1]);
          const l = Math.hypot(...g);
          const m = Math.min(0.6, l * 0.55) / (l || 1);
          put(p, k, -g[0] * m, -g[1] * m, 0, p[2] - k);
        }
      }
      const [p, q] = cut;
      if (p && q && k > 0) {
        const wall = (m: P, z: number): void => {
          const g = slope(m[0], m[1]);
          const l = -(Math.hypot(...g) || 1);
          put(m, z, g[0] / l, g[1] / l, 1, k - z);
        };
        wall(p, k);
        wall(q, k);
        wall(p, k - 1);
        wall(p, k - 1);
        wall(q, k);
        wall(q, k - 1);
      }
    }
  };
  for (let j = 0; j < H; j++) {
    for (let i = 0; i < W; i++) {
      const p = (a: number, b: number): P => [i + a, j + b, at(i + a, j + b), open[(j + b) * w + i + a] as number];
      triangle([p(0, 0), p(1, 0), p(1, 1)]);
      triangle([p(0, 0), p(1, 1), p(0, 1)]);
    }
  }
  return { data: bytes.slice(0, n * 12), count: n };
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
  count: number;
  solids: Float32Array;
  /** Sheet number on a 12-point grid over the display, for flags planted anywhere. */
  levels: Uint8Array;
}

self.onmessage = (e: MessageEvent<number>): void => {
  const sheets = buildSheets(e.data);
  const trail = buildTrail();
  const levels = new Uint8Array(127 * 83);
  for (let j = 0; j < 83; j++) for (let i = 0; i < 127; i++) levels[j * 127 + i] = level(height(i * 12, j * 12));
  const solids = buildSolids({ trail, trees: buildTrees(trail), hut: level(height(...HUT)) });
  const out: Landscape = { ...sheets, solids, levels };
  self.postMessage(out, { transfer: [sheets.data, solids.buffer] });
};
