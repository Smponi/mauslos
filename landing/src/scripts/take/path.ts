// The camera's one move, by position in the take (see script.ts), after the launch film.
import { basis, type Camera, project } from './camera.ts';
import { clamp, lerp, progress, smoother, track } from './math.ts';

const K = {
  u: track([[0, 756], [0.6, 768], [1.1, 850], [1.7, 905], [2.12, 960], [2.3, 975], [2.62, 756], [3.25, 756], [3.44, 860], [3.6, 975], [3.8, 983], [4.02, 800], [4.2, 756], [4.62, 756], [5.05, 930], [5.6, 985], [6.4, 1000]]),
  v: track([[0, 500], [0.6, 492], [1.1, 480], [1.7, 505], [2.12, 535], [2.3, 545], [2.62, 480], [3.25, 476], [3.44, 380], [3.6, 290], [3.8, 285], [4.02, 390], [4.2, 412], [4.62, 420], [5.05, 380], [5.6, 300], [6.4, 280]]),
  z: track([[2.3, 0], [2.62, 40], [4.62, 40], [5.05, 170], [5.6, 330], [6.4, 345]]),
  w: track([[0, 2240], [0.6, 2120], [1.1, 1640], [1.7, 1420], [2.12, 960], [2.3, 900], [2.62, 2090], [3.25, 2020], [3.44, 1150], [3.6, 760], [3.8, 760], [4.02, 1320], [4.2, 1300], [4.62, 1240], [5.05, 1700], [5.55, 2500], [6.4, 2360]]),
  yaw: track([[0, 13], [0.6, 11], [1.1, 5], [1.7, -1], [2.12, -6], [2.3, -8], [2.62, -3], [3.25, 3], [3.6, 9], [3.8, 9], [4.1, 2], [4.62, -3], [5.05, -34], [5.65, -8], [6.4, 3]]),
  pitch: track([[0, -36], [0.6, -33], [1.1, -28], [1.7, -30], [2.12, -35], [2.3, -36], [2.62, -22], [3.25, -20], [3.6, -37], [3.8, -38], [4.1, -18], [4.62, -24], [5.05, -64], [5.6, -78], [6.4, -79.5]]),
  /** From chapter 5 on; before that the picture is seated below the words (see seat). */
  sy: track([[4.9, 0.16], [5.6, 0.225]]),
  ap: track([[2.3, 0.02], [2.62, 0.006], [3.6, 0.012], [4.1, 0.007], [4.62, 0.007], [5.05, 0.012], [5.6, 0.008], [6.4, 0.007]]),
};

/** s: position in the take; closing: 0 … 1 while the last section comes into view; aspect: width / height. */
export function cameraAt(s: number, closing: number, aspect: number): Camera {
  const c: Camera = { u: K.u(s), v: K.v(s), z: K.z(s), w: K.w(s), yaw: K.yaw(s), pitch: K.pitch(s), sy: K.sy(s), ap: K.ap(s) };
  if (closing > 0) {
    c.yaw = lerp(16, 2, closing);
    c.w = lerp(2750, 2360, closing);
    c.pitch = lerp(-77, -79.5, closing);
  }
  // A narrow window stands closer: it sees less of the display, but what it sees stays legible.
  const narrow = clamp((1.45 - aspect) / 0.95);
  if (narrow > 0) {
    c.w *= lerp(1, 0.5 + 0.12 * progress(s, 2.4, 2.7) * (1 - progress(s, 3.3, 3.5)) + 0.04 * progress(s, 4, 4.2), narrow);
  }
  return c;
}

// Which part of the display has to be seen, from v = top to v = bottom.
const TOP = track([[0, 0], [0.8, -30], [1.3, -30], [1.75, 60], [2.12, 400], [2.3, 400], [2.62, -20], [3.25, -20], [3.5, 190], [3.85, 190], [4.05, 165]]);
const BOTTOM = track([[0, 982], [0.8, 700], [1.7, 640], [2.12, 640], [2.3, 640], [2.62, 1000], [3.25, 1000], [3.5, 400], [3.85, 400], [4.05, 615]]);

/** Shifts the picture so that this part sits in the space between the words and the keys, whatever the window. */
export function seat(c: Camera, s: number, W: number, H: number, words: readonly number[], below: number): void {
  if (s > 4.95) return;
  const w = (k: number): number => words[k] ?? 0;
  const from = track([[0, w(0)], [0.7, w(1)], [1.9, w(1)], [2.06, w(2)], [2.9, w(2)], [3.03, w(3)], [3.9, w(3)], [4.03, w(4)]])(s);
  const b = basis({ ...c, sy: 0 }, W, H);
  const top = project(b, c.u, TOP(s))[1];
  const bottom = project(b, c.u, BOTTOM(s))[1];
  const room = H - below - from - (bottom - top);
  const seated = (from - top + Math.max(0, room * 0.45)) / H;
  c.sy = lerp(seated, c.sy, smoother(progress(s, 4.6, 4.95)));
}

/** Position → how far the map has risen, and how far the trail has climbed. */
export const riseAt = (s: number): number => progress(s, 4.66, 5.45);
export const trailAt = (s: number): number => smoother(progress(s, 4.92, 5.55));
