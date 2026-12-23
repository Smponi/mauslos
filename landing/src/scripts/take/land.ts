// WebGL2 renderer of the paper landscape. While the view moves, a frame is one rendering with one sample a pixel. As soon
// as it rests, a few renderings are averaged, each with its own point on the sun and on the lens: soft shadows, clean edges
// and depth of field settle in at once, and then nothing is drawn at all. Multisampling is left out on purpose: it cost
// more than everything else in the frame (docs/performance.md).
import { type Basis, type Camera, basis, cross, norm, project, viewProjection } from './camera.ts';
import { HEIGHT, LEVELS, OPEN, ORANGE, SUMMIT, WINDOW } from './place.ts';
import * as S from './land.shaders.ts';
import { clamp, lerp, progress, smooth, smoother, type Vec2, type Vec3 } from './math.ts';
import type { Landscape } from './terrain.worker.ts';

export interface LandView {
  cam: Camera;
  /** 0 … 1: the map grows out of its button (may overshoot a little). */
  open: number;
  /** 0 = printed on the screen, 1 = mountains. */
  rise: number;
  /** How far the trail has climbed, 0 … 1. */
  trail: number;
  flag: Vec2;
  /** 0 … 1: the flag stands (may overshoot). */
  pin: number;
  /** Paper beyond the window, in points (scripts/stills.mjs). */
  bleed?: number;
}

/** Renderings to a resting picture: of the mountains, of the flat map. */
const PASSES = [24, 12] as const;
/** … or as many as fit into this time (ms) on a slow machine. */
const PATIENCE = 1800;
/** Pixels a point, each way, while the view moves; at rest it is what the screen has. In motion the difference does not
 * show, and three quarters of the pixels each way are little more than half the work (docs/performance.md). */
const MOVING = 1.5;
const CENTRE: Vec2 = [WINDOW.x + WINDOW.w / 2, WINDOW.y + WINDOW.h / 2];
const mix3 = (a: Vec3, b: Vec3, k: number): Vec3 => [lerp(a[0], b[0], k), lerp(a[1], b[1], k), lerp(a[2], b[2], k)];
const frac = (x: number): number => x - Math.floor(x);

/** Colour of every sheet while the map is flat, in linear light: the same steps as in LAND_V. */
const RAMP = Array.from({ length: LEVELS }, (_, k): Vec3 => {
  const h = k / LEVELS;
  const step = (a: number, b: number): number => smooth((h - a) / (b - a));
  const c = ([
    [0.02, 0.22, [0.45, 0.58, 0.33]], [0.22, 0.42, [0.8, 0.7, 0.5]], [0.42, 0.62, [0.9, 0.83, 0.72]], [0.62, 0.8, [0.96, 0.955, 0.94]],
  ] as [number, number, Vec3][]).reduce((a, [from, to, b]) => mix3(a, b, step(from, to)), [0.24, 0.38, 0.23] as Vec3);
  const dark = 1 - 0.05 * (k % 2) - 0.2 * step(0.4, 0.75);
  return k ? [c[0] * dark, c[1] * dark, c[2] * dark] : [0.27, 0.49, 0.6];
}).flat();

/** Where the map lies while it opens; the HTML on top of it uses the same numbers. */
export const placeMap = (open: number): { x: number; y: number; z: number; s: number } => ({
  x: lerp(OPEN[0], CENTRE[0], open),
  y: lerp(OPEN[1], CENTRE[1], open),
  z: 4 + 60 * Math.sin(Math.PI * clamp(open)) * (1 - clamp(open) * 0.6),
  s: lerp(0.1, 1, open),
});

/** The flag: a pole and a sheet of paper with a slight wave, always turned to the reader. */
function buildFlag(at: Vec3, big: number, pin: number, yaw: number, pitch: number): Float32Array {
  const out: number[] = [];
  const put = (p: Vec3, n: Vec3, c: Vec3): void => void out.push(...at, ...p, ...n, ...c, 0);
  const cy = Math.cos((yaw * Math.PI) / 180);
  const sy = Math.sin((yaw * Math.PI) / 180);
  const cp = Math.cos((-pitch * Math.PI) / 180);
  const sp = Math.sin((-pitch * Math.PI) / 180);
  const turn = ([x, y, z]: Vec3): Vec3 => {
    const v = y * cp - z * sp;
    return [x * cy - v * sy, x * sy + v * cy, y * sp + z * cp];
  };
  const H = 44 * big * pin;
  const r = 0.95 * big;
  for (let i = 0; i < 6; i++) {
    const [a, b] = [(i / 6) * 6.2832, ((i + 1) / 6) * 6.2832];
    const q = (g: number, z: number): [Vec3, Vec3] => [[Math.cos(g) * r, Math.sin(g) * r, z], [Math.cos(g), Math.sin(g), 0]];
    for (const [g, z] of [[a, 0], [b, 0], [b, H], [a, 0], [b, H], [a, H]] as const) put(...q(g, z), [0.85, 0.82, 0.76]);
  }
  const W = 27 * big * clamp(pin);
  const T = 16.5 * big * clamp(pin);
  const COLS = 9;
  const cloth = (i: number, y: number): [Vec3, Vec3] => {
    const k = i / COLS;
    const wave = Math.sin(k * 5.2 + 0.4) * 1.5 * big * k;
    const p = turn([k * W, y, wave]);
    return [[p[0], p[1], p[2] + H - T / 2 - big], turn(norm([-Math.cos(k * 5.2 + 0.4) * 0.3 * k, 0, 1]))];
  };
  for (let i = 0; i < COLS; i++) {
    for (const [j, y] of [[i, -1], [i + 1, -1], [i + 1, 1], [i, -1], [i + 1, 1], [i, 1]] as const) put(...cloth(j, (y * T) / 2), ORANGE);
  }
  return new Float32Array(out);
}

type Uniform = number | readonly number[] | Float32Array;
interface Program {
  p: WebGLProgram;
  u: Record<string, WebGLActiveInfo & { at: WebGLUniformLocation | null }>;
}

export interface Land {
  /** Draws the view; returns true while the picture is still settling. */
  render: (view: LandView) => boolean;
  readonly empty: boolean;
  resize: (w: number, h: number) => void;
  /** Nothing to see: the picture and everything held for it goes. */
  clear: () => void;
}

export function createLand(canvas: HTMLCanvasElement, l: Landscape, light: boolean): Land | null {
  const gl = canvas.getContext('webgl2', { antialias: false, depth: false, alpha: true, premultipliedAlpha: true });
  if (!gl || !(gl.getExtension('EXT_color_buffer_float') || gl.getExtension('EXT_color_buffer_half_float'))) return null;

  // all of them are handed over before the first is asked for, so that the browser can compile them side by side
  const compile = (vs: string, fs: string): WebGLProgram => {
    const p = gl.createProgram();
    for (const [type, src] of [[gl.VERTEX_SHADER, vs], [gl.FRAGMENT_SHADER, fs]] as const) {
      const s = gl.createShader(type) as WebGLShader;
      gl.shaderSource(s, src);
      gl.compileShader(s);
      gl.attachShader(p, s);
    }
    gl.linkProgram(p);
    return p;
  };
  const program = (p: WebGLProgram): Program => {
    if (!gl.getProgramParameter(p, gl.LINK_STATUS)) {
      throw new Error((gl.getAttachedShaders(p) ?? []).map((s) => gl.getShaderInfoLog(s)).join('\n') || 'link');
    }
    const u: Program['u'] = {};
    for (let i = 0; i < gl.getProgramParameter(p, gl.ACTIVE_UNIFORMS); i++) {
      const a = gl.getActiveUniform(p, i) as WebGLActiveInfo;
      u[a.name.replace('[0]', '')] = { name: a.name, size: a.size, type: a.type, at: gl.getUniformLocation(p, a.name) };
    }
    return { p, u };
  };
  const use = (P: Program, values: Record<string, Uniform>): void => {
    gl.useProgram(P.p);
    for (const k in values) {
      const u = P.u[k];
      const v = values[k] as Uniform;
      if (!u) continue;
      if (typeof v === 'number') u.type === gl.FLOAT ? gl.uniform1f(u.at, v) : gl.uniform1i(u.at, v);
      else if (v.length === 16) gl.uniformMatrix4fv(u.at, false, v);
      else if (v.length === 2) gl.uniform2fv(u.at, v);
      else if (v.length % 3 === 0) gl.uniform3fv(u.at, v);
      else gl.uniform4fv(u.at, v);
    }
  };
  const sources = {
    map: [S.MAP_V, S.MAP_F],
    land: [S.LAND_V, S.LAND_F],
    landCut: [S.LAND_V, S.LAND_CUT_F],
    landDepth: [S.LAND_DV, S.LAND_D],
    cutDepth: [S.LAND_DV, S.CUT_D],
    solid: [S.SOLID_V, S.SOLID_F],
    solidDepth: [S.SOLID_V, S.SOLID_D],
    sky: [S.FULL_V, S.SKY_F],
    smooth: [S.FULL_V, S.SMOOTH_F],
    add: [S.FULL_V, S.ADD_F],
    grade: [S.FULL_V, S.GRADE_F],
  } as const;
  const linked = Object.entries(sources).map(([k, [vs, fs]]) => [k, compile(vs, fs)] as const);
  const P = Object.fromEntries(linked.map(([k, p]) => [k, program(p)])) as Record<keyof typeof sources, Program>;

  // ── Meshes ──
  const buffer = (data: AllowSharedBufferSource, usage: number): WebGLBuffer => {
    const b = gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER, b);
    gl.bufferData(gl.ARRAY_BUFFER, data, usage);
    return b;
  };
  const landVao = gl.createVertexArray();
  gl.bindVertexArray(landVao);
  buffer(l.data, gl.STATIC_DRAW);
  ([[2, gl.SHORT, false, 0], [1, gl.BYTE, false, 4], [3, gl.BYTE, true, 5]] as const).forEach(([size, type, normalized, offset], i) => {
    gl.enableVertexAttribArray(i);
    gl.vertexAttribPointer(i, size, type, normalized, 8, offset);
  });
  gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, gl.createBuffer());
  gl.bufferData(gl.ELEMENT_ARRAY_BUFFER, l.index, gl.STATIC_DRAW);
  const solidLayout = (): void => {
    [0, 3, 6, 9, 12].forEach((offset, i) => {
      gl.enableVertexAttribArray(i);
      gl.vertexAttribPointer(i, i === 4 ? 1 : 3, gl.FLOAT, false, 52, offset * 4);
    });
  };
  const solidVao = gl.createVertexArray();
  gl.bindVertexArray(solidVao);
  buffer(l.solids, gl.STATIC_DRAW);
  solidLayout();
  const flagVao = gl.createVertexArray();
  gl.bindVertexArray(flagVao);
  const flagBuffer = buffer(new Float32Array(13 * 200), gl.DYNAMIC_DRAW);
  solidLayout();
  const none = gl.createVertexArray();

  // ── Targets ──
  const texture = (format: number, w: number, h: number, filter: number): WebGLTexture => {
    const t = gl.createTexture();
    gl.bindTexture(gl.TEXTURE_2D, t);
    gl.texStorage2D(gl.TEXTURE_2D, 1, format, w, h);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, filter);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, filter);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
    return t;
  };
  // what varies on top of a sheet
  const relief = texture(gl.RGBA16F, ...l.size, gl.LINEAR);
  gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, ...l.size, gl.RGBA, gl.FLOAT, l.relief);
  let W = 0;
  let H = 0;
  let full: Vec2 = [0, 0];
  let pw = 1;
  let ph = 1;
  /** The canvas itself holds fewer pixels while the view moves. Resizing clears it, so a drawing has to follow at once. */
  const size = (share: number): void => {
    const [w, h] = [Math.round(full[0] * share) || 1, Math.round(full[1] * share) || 1];
    if (w === pw && h === ph) return;
    pw = canvas.width = w;
    ph = canvas.height = h;
  };
  interface Target {
    to: WebGLFramebuffer;
    picture: WebGLTexture;
    w: number;
    h: number;
    free: () => void;
  }
  /** A picture to draw into. */
  const target = (w: number, h: number, format: number, filter: number, deep = true): Target => {
    const picture = texture(format, w, h, filter);
    const to = gl.createFramebuffer();
    gl.bindFramebuffer(gl.FRAMEBUFFER, to);
    gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, picture, 0);
    const depth = deep ? gl.createRenderbuffer() : null;
    if (depth) {
      gl.bindRenderbuffer(gl.RENDERBUFFER, depth);
      gl.renderbufferStorage(gl.RENDERBUFFER, gl.DEPTH_COMPONENT24, w, h);
      gl.framebufferRenderbuffer(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.RENDERBUFFER, depth);
    }
    return {
      to, picture, w, h,
      free: () => {
        gl.deleteFramebuffer(to);
        gl.deleteTexture(picture);
        gl.deleteRenderbuffer(depth);
      },
    };
  };
  /** Depth seen from the sun: of the mountains, and of the flag alone while the map is flat. */
  const suns = { land: null as Target | null, flag: null as Target | null };
  const sunSize = 1536;
  let lastShadows = '';
  // `moving` for the view in motion, `one` and `sum` while it settles. None of it is held once the picture rests.
  let moving: Target | null = null;
  let one: Target | null = null;
  let sum: Target | null = null;
  const free = (): void => {
    for (const t of [one, sum, moving, suns.land, suns.flag]) t?.free();
    one = sum = moving = suns.land = suns.flag = null;
    lastShadows = '';
  };

  // ── One rendering ──
  let scale = 1; // share of the full resolution, each way, while moving
  let slow = 0;
  let last = 0;
  let count = 0;
  let moves = false; // the last rendering was one of a moving view
  let perFrame = 2;
  let key = '';
  let rested = 0;
  let flagCount = 0;
  let flagKey = '';

  const draw = (p: Program, u: Record<string, Uniform>, vao: WebGLVertexArrayObject, n: number, indexed = false): void => {
    use(p, u);
    gl.bindVertexArray(vao);
    indexed ? gl.drawElements(gl.TRIANGLES, n, gl.UNSIGNED_INT, 0) : gl.drawArrays(gl.TRIANGLES, 0, n);
  };
  /** Part of the canvas that is drawn (x, y from below, w, h); null: all of it. */
  let box: number[] | null = null;
  const aim = (to: Target | null, cut: boolean): void => {
    const [w, h] = to ? [to.w, to.h] : [pw, ph];
    gl.bindFramebuffer(gl.FRAMEBUFFER, to && to.to);
    gl.viewport(0, 0, w, h);
    if (!cut || !box) return gl.disable(gl.SCISSOR_TEST);
    const [x = 0, y = 0, bw = 0, bh = 0] = box.map((n) => (n * w) / pw);
    gl.enable(gl.SCISSOR_TEST);
    gl.scissor(Math.floor(x), Math.floor(y), Math.ceil(bw) + 1, Math.ceil(bh) + 1);
  };
  const into = (to: Target | null, clear: number, deep: boolean, cut = true): void => {
    aim(to, cut);
    gl.disable(gl.BLEND);
    deep ? gl.enable(gl.DEPTH_TEST) : gl.disable(gl.DEPTH_TEST);
    gl.clearColor(clear, clear, clear, clear);
    gl.clear(gl.COLOR_BUFFER_BIT | (deep ? gl.DEPTH_BUFFER_BIT : 0));
  };
  /** Rendering number i of a view; without a target it goes straight to the canvas. */
  const pass = (v: LandView, b: Basis, i: number, t: Target | null): void => {
    const place = placeMap(v.open);
    const rise = smoother(v.rise);
    const sun = smoother(v.rise * 0.94);
    const s = place.s;
    const step = lerp((HEIGHT / LEVELS) * 0.026, HEIGHT / LEVELS, rise);
    const grow = v.rise > 0 ? 40 * v.rise + 7000 * clamp(v.rise * 1.9) ** 3 : (v.bleed ?? 0);
    const flat = v.rise === 0;
    const flagUp = v.pin > 0.02;
    // light: a studio by day, then a low sun over the paper
    const turn = v.rise * 0.1;
    const dx = lerp(-0.62, -0.86, sun);
    const dy = lerp(0.66, -0.42, sun);
    const dir = norm([dx * Math.cos(turn) - dy * Math.sin(turn), dx * Math.sin(turn) + dy * Math.cos(turn), lerp(1.25, 0.52, sun)]);
    const q = (a: number, o: number): number => frac(o + i * a);
    const a1 = norm(cross([0, 0, 1], dir));
    const a2 = cross(dir, a1);
    const kr = i ? Math.sqrt(q(0.6710436067, 0.37)) * lerp(0.1, 0.05, sun) : 0;
    const ka = 6.2832 * q(0.8191725134, 0);
    const L = norm([0, 1, 2].map((k) => (dir[k] as number) + (a1[k] as number) * Math.cos(ka) * kr + (a2[k] as number) * Math.sin(ka) * kr) as Vec3);
    // What the sun sees. Once the mountains stand it no longer follows the camera, so that a shadow drawn once can stay.
    const flagAt: Vec3 = [v.flag[0] - CENTRE[0] + place.x, CENTRE[1] - v.flag[1] - place.y, place.z];
    const radius = flat ? 110 : lerp(clamp(v.cam.w * lerp(0.82, 0.74, rise), 380, 2000), 1850, progress(v.rise, 0.9, 1));
    const centre: Vec3 = flat ? flagAt : [lerp(v.cam.u, 1000, progress(v.rise, 0.9, 1)), -lerp(v.cam.v, 285, progress(v.rise, 0.9, 1)) - lerp(0, 160, rise), lerp(20, 170, rise)];
    const s1 = norm(cross([0, 0, 1], L));
    const s2 = cross(L, s1);
    const sunMatrix = new Float32Array(16);
    [s1.map((x) => x / radius), s2.map((x) => x / radius), L.map((x) => -x / 3400)].forEach((r, k) => {
      for (let c = 0; c < 3; c++) sunMatrix[c * 4 + k] = r[c] as number;
      sunMatrix[12 + k] = -((r[0] as number) * centre[0] + (r[1] as number) * centre[1] + (r[2] as number) * centre[2]);
    });
    sunMatrix[15] = 1;
    // tent-filtered pixel offsets and a point on the lens
    const tent = (x: number): number => (x < 0.5 ? Math.sqrt(2 * x) - 1 : 1 - Math.sqrt(2 - 2 * x)) * 0.7;
    const px = b.W / (t ? t.w : pw);
    const jx = i ? tent(q(0.7548776662, 0.5)) * px : 0;
    const jy = i ? tent(q(0.569840291, 0.5)) * px : 0;
    // points on the lens: a sunflower, in an order that covers it evenly from the start
    const N = PASSES[flat ? 1 : 0];
    const seed = (i * 7) % N;
    const la = 2.39996 * seed;
    const lr = Math.sqrt((seed + 0.5 * Number(i > 0)) / N) * b.ap;
    const vp = viewProjection(b, jx, jy, Math.cos(la) * lr, Math.sin(la) * lr);

    const geometry = {
      uGroup: [place.x, -place.y, place.z + 0.5, s], uPivot: [CENTRE[0], -CENTRE[1]], uFrame: l.frame, uStep: step, uRise: rise, uTop: [SUMMIT[0], -SUMMIT[1]],
      uTrail: v.trail > 0 ? v.trail : -0.001,
      uClip: [place.x, -place.y, (WINDOW.w / 2) * s + grow, (WINDOW.h / 2) * s + grow], uClipR: WINDOW.r * s,
    };
    /** The window has opened so far that nothing of the land lies outside it. */
    const whole = grow > 3400;
    const things = (p: Program, u: Record<string, Uniform>): void => {
      if (!flat) draw(p, u, solidVao, l.solids.length / 13);
      if (flagUp) draw(p, { ...u, uTrail: 2 }, flagVao, flagCount);
    };
    gl.depthFunc(gl.LEQUAL);
    const sunSees = (suns[flat ? 'flag' : 'land'] ??= target(flat ? 512 : sunSize, flat ? 512 : sunSize, gl.RGBA8, gl.NEAREST));
    const cast = { ...geometry, uVP: sunMatrix };
    const shadows = JSON.stringify([flat, geometry, sunMatrix.join(), flagUp && flagKey]);
    if (shadows !== lastShadows && !(flat && !flagUp)) {
      lastShadows = shadows;
      into(sunSees, 1, true, false);
      if (!flat) draw(whole ? P.landDepth : P.cutDepth, cast, landVao, l.index.length, true);
      things(P.solidDepth, cast);
      gl.invalidateFramebuffer(gl.FRAMEBUFFER, [gl.DEPTH_ATTACHMENT]);
    }

    into(t, 0, !flat);
    gl.activeTexture(gl.TEXTURE1);
    gl.bindTexture(gl.TEXTURE_2D, relief);
    gl.activeTexture(gl.TEXTURE0);
    gl.bindTexture(gl.TEXTURE_2D, sunSees.picture);
    const lights = {
      uMap: 0, uRelief: 1, uSeed: t ? (i % 16) * 5.588238 : -1, uSun: sunMatrix, uL: L, uEye: b.E, uTexel: (2 * radius) / sunSees.w,
      uJit: i ? [q(0.3247, 0.1) - 0.5, q(0.7321, 0.6) - 0.5] : [0, 0],
      uKey: mix3([1.02 * 0.79, 0.985 * 0.79, 0.93 * 0.79], [1.48, 1.22, 0.9], sun),
      uSky: mix3([0.355, 0.37, 0.395], [0.36, 0.42, 0.54], sun), uBounce: mix3([0.62, 0.59, 0.54], [0.5, 0.44, 0.36], sun),
      uHorizon: mix3([0.86, 0.8, 0.7], [1, 0.87, 0.72], sun), uZenith: mix3([0.9, 0.88, 0.84], [0.56, 0.74, 0.86], sun),
      uSkyR: [lerp(-0.02, -0.1, rise), lerp(0.3, 0.06, rise)], uAir: [lerp(0, 0.00046, rise), v.cam.w * lerp(3, 2.12, rise)],
      uFlat: 1 - rise,
    };
    const seen = { ...geometry, ...lights, uVP: vp };
    if (flat) {
      const [x, y] = [WINDOW.x - (v.bleed ?? 0), WINDOW.y - (v.bleed ?? 0)];
      const across = Math.ceil((WINDOW.w + 2 * (v.bleed ?? 0)) / 22);
      const down = Math.ceil((WINDOW.h + 2 * (v.bleed ?? 0)) / 22);
      draw(P.map, { ...seen, uRamp: RAMP, uGrid: [x, y, 22, 22], uAcross: across, uFlag: [flagAt[0], flagAt[1], 90, Number(flagUp)] }, none, across * down * 6);
    } else {
      draw(whole ? P.land : P.landCut, seen, landVao, l.index.length, true);
    }
    things(P.solid, seen);
    const skyAlpha = smooth((v.rise - 0.3) / 0.2);
    if (skyAlpha > 0) {
      // last: only where nothing stands
      const w = t ? t.w : pw;
      draw(P.sky, { ...lights, uCX: b.R, uCY: b.U, uCZ: b.F, uView: [w, t ? t.h : ph, b.W / w / b.fpx, b.oy / b.fpx], uAlpha: skyAlpha }, none, 3);
    }
    if (!flat) gl.invalidateFramebuffer(gl.FRAMEBUFFER, [gl.DEPTH_ATTACHMENT]);
  };
  /** From here on only the surroundings of the flag are drawn. */
  const cutOut = (b: Basis, v: LandView): void => {
    const dpr = pw / b.W;
    const { x, y, z } = placeMap(v.open);
    const [u, w] = [v.flag[0] - CENTRE[0] + x, v.flag[1] - CENTRE[1] + y];
    const corners = [-12, 40].flatMap((du) => [-20, 40].flatMap((dv) => [0, 80].map((dz) => project(b, u + du, w + dv, z + dz))));
    const [xs, ys] = [corners.map((c) => c[0] * dpr), corners.map((c) => ph - c[1] * dpr)];
    const [left, low] = [Math.floor(Math.min(...xs)), Math.floor(Math.min(...ys))];
    box = [left, low, Math.max(0, Math.ceil(Math.max(...xs)) - left), Math.max(0, Math.ceil(Math.max(...ys)) - low)];
  };
  /** One picture over all of another, or over the canvas. */
  const lay = (p: Program, from: Target, to: Target | null, add: boolean, u: Record<string, Uniform>): void => {
    gl.disable(gl.DEPTH_TEST);
    add ? gl.enable(gl.BLEND) : gl.disable(gl.BLEND);
    gl.blendFunc(gl.ONE, gl.ONE);
    aim(to, true);
    gl.activeTexture(gl.TEXTURE0);
    gl.bindTexture(gl.TEXTURE_2D, from.picture);
    draw(p, { uA: 0, ...u }, none, 3);
  };

  return {
    get empty() {
      return key === 'clear';
    },
    resize(w, h) {
      const dpr = Math.min(window.devicePixelRatio || 1, light ? 1.75 : 2);
      if (w === W && h === H && Math.round(w * dpr) === full[0]) return;
      W = w;
      H = h;
      full = [Math.round(w * dpr), Math.round(h * dpr)];
      key = 'clear';
      scale = Math.min(1, MOVING / dpr);
      free();
      size(0);
    },
    clear() {
      if (key === 'clear') return;
      key = 'clear';
      free();
      size(0);
    },
    render(v) {
      if (!full[0]) return false;
      const now = performance.now();
      const dt = now - last;
      last = now;
      const next = JSON.stringify(v, (_, x: unknown) => (typeof x === 'number' ? Math.round(x * 2e4) / 2e4 : x));
      const moved = next !== key;
      if (moved) {
        // a machine that cannot keep up while moving draws fewer pixels; the resting picture is always full size
        if (moves && dt < 100) slow = slow * 0.85 + (dt > 21 ? 0.15 : dt < 14 ? -0.02 : 0);
        if (slow > 0.6 && scale > 0.45) {
          scale *= 0.8;
          slow = 0;
          moving?.free();
          moving = null;
        }
        key = next;
        rested = now;
        const rise = smoother(v.rise);
        const k = l.levels[Math.round(clamp(v.flag[1] / 12, 0, 82)) * 127 + Math.round(clamp(v.flag[0] / 12, 0, 126))] as number;
        flagCount = 0;
        const flag = v.pin > 0.02 && buildFlag([v.flag[0], -v.flag[1], k], lerp(1, 1.75, rise), v.pin, v.cam.yaw, v.cam.pitch);
        if (flag) {
          flagCount = flag.length / 13;
          flagKey = flag.join();
          gl.bindBuffer(gl.ARRAY_BUFFER, flagBuffer);
          gl.bufferSubData(gl.ARRAY_BUFFER, 0, flag);
        }
      } else if ((!moves && count >= PASSES[v.rise > 0 ? 0 : 1]) || (!moves && now - rested > PATIENCE)) {
        free();
        return false;
      } else if (!moves) {
        perFrame = clamp(perFrame + (dt < 19 ? 1 : dt > 27 ? -1 : 0), 1, 6);
      }
      const b = basis(v.cam, W, H);
      if (moved) {
        const flat = v.rise === 0;
        size(scale);
        if (flat) pass(v, b, 0, null);
        // The flat map smooths its own edges, the flag on it does not: around it, a second look.
        if (!flat || v.pin > 0.02) {
          moving ??= target(pw, ph, gl.RGBA8, gl.LINEAR);
          if (flat) cutOut(b, v);
          pass(v, b, 0, moving);
          lay(P.smooth, moving, null, false, { uS: [1 / pw, 1 / ph, 1 / moving.w, 1 / moving.h] });
          box = null;
        }
        moves = true;
        return true;
      }
      if (moves) {
        count = 0;
        moves = false;
        moving?.free();
        moving = null;
      }
      size(1);
      one ??= target(pw, ph, gl.RGBA8, gl.NEAREST);
      sum ??= target(pw, ph, gl.RGBA16F, gl.NEAREST, false);
      for (let n = perFrame; n > 0 && count < PASSES[v.rise > 0 ? 0 : 1]; n--) {
        pass(v, b, count, one);
        lay(P.add, one, sum, count++ > 0, {});
      }
      lay(P.grade, sum, null, false, { uS: [1 / pw, 1 / ph, 1 / count, 0] });
      return true;
    },
  };
}
