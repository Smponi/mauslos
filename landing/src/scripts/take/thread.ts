// The thread behind the pointer. Every trip lays more of it on the display: first a scripted few, then the visitor's
// own. One key pulls it tight (position-based dynamics), it hums like a string, and it is gone.
import { type Basis, project, unproject } from './camera.ts';
import { clamp, lerp, rng, smoother, type Vec2 } from './math.ts';

const STEP = 8; // points between two beads
const LIMIT = 2600; // the oldest beads go when it gets longer
/** Where the thread leaves the arrow, in points of the display. */
export const TAIL: Vec2 = [19.4, 42.3];

/** Buttons in the letter the pointer visits first, then anywhere far away. */
const STOPS: Vec2[] = [
  [1700, 1180], [1144, 555], [946, 112], [470, 284], [834, 110], [207, 570], [1290, 112], [1014, 887], [180, 228],
  [1102, 112], [500, 660], [834, 112], [186, 702], [1034, 112], [500, 380],
];

interface Trip {
  from: number;
  to: number;
  c: [Vec2, Vec2, Vec2, Vec2];
}

function planTrips(): Trip[] {
  const random = rng(41);
  const stops = [...STOPS];
  while (stops.length < 30) {
    const last = stops[stops.length - 1] as Vec2;
    let best: [number, Vec2] = [0, [700, 480]];
    for (let k = 0; k < 6; k++) {
      const p: Vec2 = [110 + random() * 1290, 90 + random() * 800];
      const d = Math.hypot(p[0] - last[0], p[1] - last[1]) * (0.6 + 0.4 * random());
      if (d > best[0]) best = [d, p];
    }
    stops.push(best[1]);
  }
  stops.push([1010, 470]);
  const trips: Trip[] = [];
  let t = 0.15;
  for (let i = 0; i + 1 < stops.length; i++) {
    const a = stops[i] as Vec2;
    const b = stops[i + 1] as Vec2;
    const d = Math.hypot(b[0] - a[0], b[1] - a[1]);
    const n: Vec2 = [-(b[1] - a[1]) / d, (b[0] - a[0]) / d];
    const side = i % 2 ? 1 : -1;
    const wild = clamp((i - 6) / 16);
    const k1 = d * (0.12 + 0.16 * random() + wild * 0.7 * random()) * side;
    const k2 = d * (0.04 + 0.12 * random() + wild * (random() - 0.4)) * side;
    const at = (k: number, off: number): Vec2 => [lerp(a[0], b[0], k) + n[0] * off, Math.max(-10, lerp(a[1], b[1], k) + n[1] * off)];
    const time = Math.max(0.055, 0.5 * 0.88 ** i);
    trips.push({ from: t, to: t + time, c: [a, at(0.3, k1), at(0.78, k2), b] });
    t += time;
  }
  return trips;
}

export class Thread {
  private x: number[] = [];
  private y: number[] = [];
  private trips = planTrips();
  private clock = 0;
  private head: Vec2 = STOPS[0] as Vec2;
  private hand: Vec2 | null = null;
  private pulled = -1;
  private sim: { x: Float64Array; y: Float64Array; px: Float64Array; py: Float64Array; from: [Vec2, Vec2]; total: number; time: number } | null = null;
  private end = (this.trips[this.trips.length - 1] as Trip).to;
  /** Something changed since the last drawing. */
  dirty = true;
  /** Beads that have been dropped at the old end; pieces are counted from the very first bead, so they never shift. */
  private dropped = 0;
  /** Beads that changed or went since the last drawing: x, y, …; null = everything. */
  private touched: number[] | null = null;
  private seen: Basis | null = null;

  /** Still laying the scripted trips, following the hand, or being pulled. */
  get busy(): boolean {
    return !this.gone && (this.clock < this.end || this.pulled >= 0 || this.moving);
  }
  get laid(): boolean {
    return this.clock >= this.end && this.pulled < 0;
  }
  get gone(): boolean {
    return this.pulled > 0.92;
  }
  private get moving(): boolean {
    return this.hand !== null && Math.hypot(this.hand[0] - this.head[0], this.hand[1] - this.head[1]) > 0.5;
  }
  /** Tip of the arrow, on the display; null once it is gone. */
  get tip(): Vec2 | null {
    if (this.gone) return null;
    if (!this.sim) return this.head;
    const n = this.sim.x.length - 1;
    return [(this.sim.x[n] as number) + this.exit - TAIL[0], (this.sim.y[n] as number) - this.exit * 0.2 - TAIL[1]];
  }
  private get exit(): number {
    const e = Math.max(0, this.pulled - 0.5);
    return e * e * 90000;
  }

  /** Everything laid at once (reduced motion, or coming back up). */
  settle(): void {
    this.reset();
    this.step(this.end + 0.01);
    this.dirty = true;
  }
  reset(): void {
    this.x = [];
    this.y = [];
    this.clock = 0;
    this.pulled = -1;
    this.sim = null;
    this.hand = null;
    this.head = STOPS[0] as Vec2;
    this.dropped = 0;
    this.touched = null;
    this.dirty = true;
  }
  /** The visitor's own pointer, once the scripted trips are over. */
  follow(p: Vec2): void {
    if (this.laid) this.hand = p;
  }
  pull(): void {
    if (this.pulled >= 0) return;
    if (this.clock < this.end) this.clock = this.end;
    this.pulled = 0;
    const n = Math.min(900, this.x.length);
    if (n < 3) {
      this.pulled = 1;
      return;
    }
    const pick = (a: number[]): Float64Array => Float64Array.from({ length: n }, (_, i) => a[Math.round((i / (n - 1)) * (a.length - 1))] as number);
    const x = pick(this.x);
    const y = pick(this.y);
    let total = 0;
    for (let i = 1; i < n; i++) total += Math.hypot((x[i] as number) - (x[i - 1] as number), (y[i] as number) - (y[i - 1] as number));
    this.sim = { x, y, px: x.slice(), py: y.slice(), from: [[x[0] as number, y[0] as number], [x[n - 1] as number, y[n - 1] as number]], total, time: 0 };
  }

  private lay(p: Vec2): void {
    const tx = p[0] + TAIL[0];
    const ty = p[1] + TAIL[1];
    const n = this.x.length;
    const lx = n ? (this.x[n - 1] as number) : tx - STEP;
    const ly = n ? (this.y[n - 1] as number) : ty;
    const d = Math.hypot(tx - lx, ty - ly);
    const steps = Math.floor(d / STEP);
    for (let i = 1; i <= steps; i++) {
      this.x.push(lerp(lx, tx, (i * STEP) / d));
      this.y.push(lerp(ly, ty, (i * STEP) / d));
    }
    if (steps) {
      // round the corners of what has just been laid: a thread is never as sharp as a hand
      const from = Math.max(1, this.x.length - 14);
      const touch = (a: number, b: number): void => {
        for (let i = a; i < b; i++) this.touched?.push(this.x[i] as number, this.y[i] as number);
      };
      touch(Math.max(0, from - 1), this.x.length);
      for (let k = 0; k < 3; k++) {
        for (let i = from; i < this.x.length - 1; i++) {
          for (const a of [this.x, this.y]) a[i] = (a[i] as number) + ((a[i - 1] as number) + (a[i + 1] as number) - 2 * (a[i] as number)) * 0.25;
        }
      }
      touch(from, this.x.length);
      const extra = this.x.length - LIMIT;
      if (extra > 0) {
        touch(0, extra + 2);
        this.dropped += extra;
        this.x.splice(0, extra);
        this.y.splice(0, extra);
      }
    }
    this.head = p;
    this.dirty = true;
  }

  step(dt: number): void {
    if (this.pulled >= 0) {
      if (this.gone) return;
      this.pulled += dt;
      this.simulate(Math.min(dt, 1 / 40));
      this.dirty = true;
      return;
    }
    if (this.clock < this.end) {
      const target = this.clock + dt;
      while (this.clock < target) {
        this.clock = Math.min(target, this.clock + 1 / 480);
        const trip = this.trips.find((q) => this.clock < q.to) ?? (this.trips[this.trips.length - 1] as Trip);
        const long = trip.to - trip.from;
        const wait = long > 0.25 ? 0.14 : 0;
        const u = smoother(((this.clock - trip.from) / long - wait) / (1 - wait));
        const v = 1 - u;
        const c = trip.c;
        const f = (k: 0 | 1): number => v * v * v * c[0][k] + 3 * v * v * u * c[1][k] + 3 * v * u * u * c[2][k] + u * u * u * c[3][k];
        this.lay([f(0), f(1)]);
      }
      return;
    }
    if (this.hand && this.moving) {
      const far = Math.hypot(this.hand[0] - this.head[0], this.hand[1] - this.head[1]) > 260;
      const k = 1 - Math.exp(-dt * (far ? 14 : 45));
      this.lay([lerp(this.head[0], this.hand[0], k), lerp(this.head[1], this.hand[1], k)]);
    }
  }

  private simulate(dt: number): void {
    const s = this.sim;
    if (!s) return;
    const { x, y, px, py } = s;
    const n = x.length;
    const A: Vec2 = [-1500, 1010];
    const E: Vec2 = [3000, 80];
    const SUB = 5;
    for (let q = 0; q < SUB; q++) {
      s.time += dt / SUB;
      const k = smoother(s.time / 0.26);
      const tight = 1 - (1 - smoother(s.time / 0.38)) ** 1.35;
      const rest = lerp(s.total, Math.hypot(E[0] - A[0], E[1] - A[1]) * 0.95, tight) / (n - 1);
      const damp = 0.976;
      for (let i = 0; i < n; i++) {
        const vx = ((x[i] as number) - (px[i] as number)) * damp;
        const vy = ((y[i] as number) - (py[i] as number)) * damp;
        px[i] = x[i] as number;
        py[i] = y[i] as number;
        x[i] = (x[i] as number) + vx;
        y[i] = (y[i] as number) + vy;
      }
      const pin = (): void => {
        x[0] = lerp(s.from[0][0], A[0], k);
        y[0] = lerp(s.from[0][1], A[1], k);
        x[n - 1] = lerp(s.from[1][0], E[0], k);
        y[n - 1] = lerp(s.from[1][1], E[1], k);
      };
      const link = (a: number, share: number): void => {
        const dx = (x[a + 1] as number) - (x[a] as number);
        const dy = (y[a + 1] as number) - (y[a] as number);
        const d = Math.sqrt(dx * dx + dy * dy) + 1e-9;
        if (d <= rest) return;
        const g = (d - rest) / d;
        x[a] = (x[a] as number) + dx * g * share;
        y[a] = (y[a] as number) + dy * g * share;
        x[a + 1] = (x[a + 1] as number) - dx * g * (1 - share);
        y[a + 1] = (y[a + 1] as number) - dy * g * (1 - share);
      };
      pin();
      for (let it = 0; it < 12; it++) {
        for (let i = 0; i < n - 1; i++) link(i, 0.25);
        for (let i = n - 2; i >= 0; i--) link(i, 0.75);
        pin();
      }
    }
  }

  /** Draws into a context whose unit is a CSS pixel. */
  draw(g: CanvasRenderingContext2D, b: Basis): void {
    const s = this.sim;
    const touched = s || b !== this.seen ? null : this.touched;
    this.dirty = false;
    this.seen = b;
    this.touched = [];
    const n = s ? s.x.length : this.x.length;
    if (n < 2) return g.clearRect(0, 0, b.W, b.H);
    const scale = b.fpx / b.dist;
    const width = Math.max(1.7, 6 * scale);
    const time = s?.time ?? 0;
    const tight = smoother((time - 0.27) / 0.14);
    const hum = time > 0.36 ? 26 * Math.exp(-(time - 0.36) * 9) * Math.sin((time - 0.36) * 2 * Math.PI * 17) : 0;
    const exit = this.exit;
    const P = new Float32Array(n * 2);
    for (let i = 0; i < n; i++) {
      let u = (s ? s.x[i] : this.x[i]) as number;
      let v = (s ? s.y[i] : this.y[i]) as number;
      if (s) {
        const k = i / (n - 1);
        u = lerp(u, lerp(-1500, 3000, k), tight) + exit;
        v = lerp(v, lerp(1010, 80, k), tight) - exit * 0.2 + hum * tight * Math.sin(Math.PI * k) ** 2;
      }
      const p = project(b, u, v, 5);
      P[i * 2] = p[0];
      P[i * 2 + 1] = p[1];
    }
    g.lineCap = 'round';
    g.lineJoin = 'round';
    // only where something has changed; beyond it the last drawing still stands
    const pad = width * 2.2 + 8 * scale;
    let [x0, y0, x1, y1] = touched ? [b.W, b.H, 0, 0] : [0, 0, b.W, b.H];
    for (let i = 0; touched && i < touched.length; i += 2) {
      const p = project(b, touched[i] as number, touched[i + 1] as number, 5);
      [x0, y0, x1, y1] = [Math.min(x0, p[0] - pad), Math.min(y0, p[1] - pad), Math.max(x1, p[0] + pad), Math.max(y1, p[1] + pad)];
    }
    if (x1 <= x0 || y1 <= y0) return;
    [x0, y0, x1, y1] = [Math.floor(x0), Math.floor(y0), Math.ceil(x1), Math.ceil(y1)];
    g.save();
    g.beginPath();
    g.rect(x0, y0, x1 - x0, y1 - y0);
    g.clip();
    g.clearRect(x0, y0, x1 - x0, y1 - y0);
    const lift = (s ? lerp(4, 16, smoother(time / 0.2)) : 4) * scale;
    const stroke = (from: number, to: number, dx: number, dy: number, w: number, color: string): void => {
      g.beginPath();
      g.moveTo((P[from * 2] as number) + dx, (P[from * 2 + 1] as number) + dy);
      for (let i = from + 1; i <= to; i++) g.lineTo((P[i * 2] as number) + dx, (P[i * 2 + 1] as number) + dy);
      g.lineWidth = w;
      g.strokeStyle = color;
      g.stroke();
    };
    // piece by piece, so that later trips throw their shadow on earlier ones
    const PIECE = 22;
    for (let from = 0, to = 0; from < n - 1; from = to) {
      to = s ? n - 1 : Math.min(n - 1, from + PIECE - ((from + this.dropped) % PIECE));
      const back = Math.max(0, from - 1);
      let [l, t, r, d] = [Infinity, Infinity, -Infinity, -Infinity];
      for (let i = back; touched && i <= to; i++) {
        const [px, py] = [P[i * 2] as number, P[i * 2 + 1] as number];
        [l, t, r, d] = [Math.min(l, px), Math.min(t, py), Math.max(r, px), Math.max(d, py)];
      }
      if (touched && (r < x0 - pad || l > x1 + pad || d < y0 - pad || t > y1 + pad)) continue;
      stroke(back, to, lift * 0.75, lift * 1.15, width * 2.1, 'rgb(58 42 20 / 0.07)');
      stroke(back, to, lift * 0.6, lift * 0.9, width * 1.25, 'rgb(48 34 16 / 0.13)');
      stroke(back, to, 0, 0, width, '#1c1b1a');
      stroke(back, to, -width * 0.14, -width * 0.2, width * 0.24, 'rgb(255 250 240 / 0.26)');
    }
    g.restore();
  }
}

/** Pointer position in the viewport → point on the display. */
export const toDisplay = (b: Basis, x: number, y: number): Vec2 => unproject(b, x, y, 5);
