// Everything that stands on the paper: the trail, the trees, the hut. Built in the worker, next to the terrain.
import { norm } from './camera.ts';
import { clamp, type Vec3 } from './math.ts';
import { HUT, ORANGE } from './place.ts';

/** Triangles of trail, trees and hut: base (u, −v, sheet) · offset · normal · colour · kind (≥ 0 trail, −1 tree, −2 hut) */
export function buildSolids(l: { trail: [number, number, number][]; trees: number[][]; hut: number }): Float32Array<ArrayBuffer> {
  const out: number[] = [];
  const put = (b: Vec3, p: Vec3, n: Vec3, c: Vec3, t: number): void => void out.push(...b, ...p, ...n, ...c, t);
  // trail: a tube
  const N = l.trail.length;
  const SIDES = 7;
  const R = 3.4;
  const pt = (i: number): [number, number, number] => l.trail[clamp(i, 0, N - 1)] as [number, number, number];
  const ring = (i: number, a: number): [Vec3, Vec3, Vec3] => {
    const p = pt(i);
    const d = norm([pt(i + 1)[0] - pt(i - 1)[0], pt(i - 1)[1] - pt(i + 1)[1], 0]);
    const n: Vec3 = [-d[1] * Math.cos(a), d[0] * Math.cos(a), Math.sin(a)];
    return [[p[0], -p[1], p[2]], [n[0] * R, n[1] * R, n[2] * R + R], n];
  };
  for (let i = 0; i + 1 < N; i++) {
    for (let s = 0; s < SIDES; s++) {
      const a = (s / SIDES) * 6.2832;
      const b = ((s + 1) / SIDES) * 6.2832;
      for (const [j, g] of [[i, a], [i, b], [i + 1, b], [i, a], [i + 1, b], [i + 1, a]] as const) {
        put(...ring(j, g), ORANGE, j / (N - 1));
      }
    }
  }
  for (const [u, v, k, size, r] of l.trees as [number, number, number, number, number][]) {
    const base: Vec3 = [u, -v, k];
    for (const [rad, z0, z1, c] of [[4.6, 0, 14, [0.17, 0.27, 0.13]], [3.7, 7, 19, [0.21, 0.32, 0.16]]] as const) {
      const slant = rad / Math.hypot(rad, z1 - z0);
      const tint: Vec3 = [c[0] * (0.8 + 0.5 * r), c[1] * (0.9 + 0.25 * r), c[2] * 0.9];
      for (let i = 0; i < 7; i++) {
        for (const [q, tip] of [[i, 0], [i + 1, 0], [i + 0.5, 1]] as const) {
          const a = r * 6.28 + (q / 7) * 6.2832;
          const w = tip ? 0 : rad * size * 1.25;
          const z = (tip ? z1 : z0) * size * 1.25;
          put(base, [Math.cos(a) * w, Math.sin(a) * w, z], [Math.cos(a), Math.sin(a), slant], tint, -1);
        }
      }
    }
  }
  const box = (x: number, y: number, z0: number, z1: number, c: Vec3): void => {
    const f: [Vec3, Vec3, Vec3][] = [
      [[x, 0, 0], [0, y, 0], [0, 0, 1]], [[-x, 0, 0], [0, y, 0], [0, 0, 1]],
      [[0, y, 0], [x, 0, 0], [0, 0, 1]], [[0, -y, 0], [x, 0, 0], [0, 0, 1]],
    ];
    const face = (a: Vec3, b: Vec3, d: Vec3, e: Vec3, n: Vec3): void => {
      for (const p of [a, b, d, a, d, e]) put([HUT[0], -HUT[1], l.hut], p, n, c, -2);
    };
    for (const [n, s] of f) {
      const q = (k: number, z: number): Vec3 => [n[0] + s[0] * k, n[1] + s[1] * k, z];
      face(q(-1, z0), q(1, z0), q(1, z1), q(-1, z1), norm(n));
    }
    face([-x, -y, z1], [x, -y, z1], [x, y, z1], [-x, y, z1], [0, 0, 1]);
  };
  box(9, 7, 0, 10, [0.86, 0.78, 0.65]);
  box(11, 8.6, 10, 13.4, [0.46, 0.09, 0.025]);
  return new Float32Array(out);
}
