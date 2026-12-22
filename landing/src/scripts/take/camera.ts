// One camera for everything on the stage: the interface (HTML, placed with matrix3d), the thread (canvas) and the
// landscape (WebGL) are all projected with it, so they stay glued together while it moves.
//
// The scene: the display lies in the plane z = 0, 1512 × 982 points, u to the right, v down, z towards the reader.
import { type Vec2, type Vec3 } from './math.ts';

export const DISPLAY = { w: 1512, h: 982 };

export interface Camera {
  /** Point it looks at. */
  u: number;
  v: number;
  z: number;
  /** Width of the scene that is visible at that point. */
  w: number;
  /** Where it stands against the normal, in degrees; negative pitch = towards the reader. */
  yaw: number;
  pitch: number;
  /** Shifts the picture down, in viewport heights. */
  sy: number;
  /** Lens radius / distance: how shallow the focus is. */
  ap: number;
}

export interface Basis {
  E: Vec3;
  F: Vec3;
  R: Vec3;
  U: Vec3;
  dist: number;
  fpx: number;
  oy: number;
  ap: number;
  W: number;
  H: number;
}

const FOV = 26;
const rad = Math.PI / 180;
export const dot = (a: Vec3, b: Vec3): number => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
export const cross = (a: Vec3, b: Vec3): Vec3 => [
  a[1] * b[2] - a[2] * b[1],
  a[2] * b[0] - a[0] * b[2],
  a[0] * b[1] - a[1] * b[0],
];
export const norm = (a: Vec3): Vec3 => {
  const l = Math.hypot(...a) || 1;
  return [a[0] / l, a[1] / l, a[2] / l];
};

export function basis(c: Camera, W: number, H: number): Basis {
  const dist = c.w / (2 * Math.tan((FOV * rad) / 2));
  const cy = Math.cos(c.yaw * rad);
  const sy = Math.sin(c.yaw * rad);
  const cp = Math.cos(c.pitch * rad);
  const sp = Math.sin(c.pitch * rad);
  const dir: Vec3 = [-sy * sp, cy * sp, cp];
  const E: Vec3 = [c.u + dir[0] * dist, -c.v + dir[1] * dist, c.z + dir[2] * dist];
  const F: Vec3 = [-dir[0], -dir[1], -dir[2]];
  const R = norm(cross(F, [-sy * cp, cy * cp, -sp]));
  return { E, F, R, U: cross(R, F), dist, fpx: W / 2 / Math.tan((FOV * rad) / 2), oy: -c.sy * H, ap: c.ap * dist, W, H };
}

/** Scene point → viewport pixels. */
export function project(b: Basis, u: number, v: number, z = 0): Vec2 {
  const d: Vec3 = [u - b.E[0], -v - b.E[1], z - b.E[2]];
  const k = b.fpx / dot(d, b.F);
  return [b.W / 2 + dot(d, b.R) * k, b.H / 2 - b.oy - dot(d, b.U) * k];
}

/** Viewport pixels → the point at height z of the scene. */
export function unproject(b: Basis, x: number, y: number, z = 0): Vec2 {
  const a = (x - b.W / 2) / b.fpx;
  const c = -(y - b.H / 2 + b.oy) / b.fpx;
  const d = [0, 1, 2].map((i) => (b.F[i] as number) + (b.R[i] as number) * a + (b.U[i] as number) * c) as Vec3;
  const t = (z - b.E[2]) / d[2];
  return [b.E[0] + d[0] * t, -(b.E[1] + d[1] * t)];
}

/** CSS transform that lays a 1512 × 982 element (origin 0 0) into the scene at height z. */
export function planeMatrix(b: Basis, z = 0): string {
  const cx = b.W / 2;
  const cy = b.H / 2 - b.oy;
  const e: Vec3 = [b.E[0], b.E[1], b.E[2] - z];
  // rows of screen x·w, y·w and w as linear forms in (u, v, 1)
  const form = (V: Vec3): Vec3 => [V[0], -V[1], -dot(V, e)];
  const w = form(b.F);
  const r = form(b.R);
  const u = form(b.U);
  const n = 1 / b.dist;
  const col = (i: 0 | 1 | 2): string =>
    [(cx * w[i] + b.fpx * r[i]) * n, (cy * w[i] - b.fpx * u[i]) * n, 0, w[i] * n].map((x) => x.toFixed(8)).join();
  return `matrix3d(${col(0)},${col(1)},0,0,1,0,${col(2)})`;
}

/** Clip-space matrix for WebGL, seen from the point (lx, ly) on the lens, shifted by (jx, jy) pixels. */
export function viewProjection(b: Basis, jx = 0, jy = 0, lx = 0, ly = 0): Float32Array {
  const near = b.dist * 0.05;
  const far = b.dist * 30;
  const A = (far + near) / (far - near);
  const B = (-2 * far * near) / (far - near);
  const kx = (2 * b.fpx) / b.W;
  const ky = (2 * b.fpx) / b.H;
  const eF = -dot(b.F, b.E);
  const row = (V: Vec3, k: number, l: number, o: number): number[] => {
    const zc = (k * l) / b.dist + o;
    return [V[0] * k + b.F[0] * zc, V[1] * k + b.F[1] * zc, V[2] * k + b.F[2] * zc, (-dot(V, b.E) - l) * k + eF * zc];
  };
  const rows = [
    row(b.R, kx, lx, (2 * jx) / b.W),
    row(b.U, ky, ly, (2 * (b.oy + jy)) / b.H),
    [b.F[0] * A, b.F[1] * A, b.F[2] * A, eF * A + B],
    [...b.F, eF],
  ];
  const m = new Float32Array(16);
  rows.forEach((r, i) => r.forEach((x, k) => (m[k * 4 + i] = x)));
  return m;
}
