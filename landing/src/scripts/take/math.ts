// Small numeric helpers shared by the thread, the camera and the landscape.
export type Vec2 = [number, number];
export type Vec3 = [number, number, number];

export const clamp = (x: number, a = 0, b = 1): number => (x < a ? a : x > b ? b : x);
export const lerp = (a: number, b: number, k: number): number => a + (b - a) * k;
export const progress = (t: number, a: number, b: number): number => clamp((t - a) / (b - a));
export const smooth = (x: number): number => {
  const c = clamp(x);
  return c * c * (3 - 2 * c);
};
export const smoother = (x: number): number => {
  const c = clamp(x);
  return c * c * c * (c * (c * 6 - 15) + 10);
};

/** A damped spring from 0 to 1, evaluated at time t (seconds). */
export const spring = (t: number, response: number, damping = 0.7): number => {
  if (t <= 0) return 0;
  const w = (2 * Math.PI) / response;
  const d = w * Math.sqrt(1 - damping * damping);
  return 1 - Math.exp(-damping * w * t) * (Math.cos(d * t) + ((damping * w) / d) * Math.sin(d * t));
};

/** Seeded random numbers (mulberry32): the same tangle and the same mountains on every visit. */
export const rng = (seed: number) => (): number => {
  seed = (seed + 0x6d2b79f5) | 0;
  let t = Math.imul(seed ^ (seed >>> 15), 1 | seed);
  t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
  return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
};

/** Keyframes [[t, v], …] joined without corners and without overshoot (monotone cubic). */
export const track = (keys: readonly (readonly [number, number])[]) => {
  const x = keys.map((k) => k[0]);
  const y = keys.map((k) => k[1]);
  const n = x.length;
  const X = (i: number): number => x[i] as number;
  const Y = (i: number): number => y[i] as number;
  const slope = (i: number): number => (Y(i + 1) - Y(i)) / (X(i + 1) - X(i));
  const m = x.map((_, i) => {
    if (i === 0 || i === n - 1 || slope(i - 1) * slope(i) <= 0) return 0;
    const a = X(i) - X(i - 1);
    const b = X(i + 1) - X(i);
    return (3 * (a + b)) / ((2 * b + a) / slope(i - 1) + (b + 2 * a) / slope(i));
  });
  return (t: number): number => {
    if (t <= X(0)) return Y(0);
    if (t >= X(n - 1)) return Y(n - 1);
    let i = 0;
    while (t > X(i + 1)) i++;
    const h = X(i + 1) - X(i);
    const u = (t - X(i)) / h;
    const v = 1 - u;
    return (
      Y(i) * (1 + 2 * u) * v * v +
      h * (m[i] as number) * u * v * v +
      Y(i + 1) * u * u * (3 - 2 * u) -
      h * (m[i + 1] as number) * u * u * v
    );
  };
};
