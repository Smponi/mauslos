// WebGL2 renderer of the paper landscape. While the view moves, a frame is one rendering. As soon as it rests, the
// following frames are averaged, each with its own point on the sun and on the lens: soft shadows, clean edges and
// depth of field settle in within half a second, and then nothing is drawn at all.
import { type Basis, type Camera, basis, cross, norm, viewProjection } from './camera.ts';
import { OPEN, HEIGHT, HUT, LEVELS, SUMMIT, WINDOW } from './place.ts';
import * as S from './land.shaders.ts';
import { clamp, lerp, smooth, smoother, type Vec2, type Vec3 } from './math.ts';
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

const PASSES = 48;
/** … or as many as fit into this time (ms) on a slow machine. */
const PATIENCE = 1800;
const ORANGE: Vec3 = [1, 0.235, 0.01];
const CENTRE: Vec2 = [WINDOW.x + WINDOW.w / 2, WINDOW.y + WINDOW.h / 2];
const mix3 = (a: Vec3, b: Vec3, k: number): Vec3 => [lerp(a[0], b[0], k), lerp(a[1], b[1], k), lerp(a[2], b[2], k)];
const frac = (x: number): number => x - Math.floor(x);

/** Where the map lies while it opens; the HTML on top of it uses the same numbers. */
export const placeMap = (open: number): { x: number; y: number; z: number; s: number } => ({
  x: lerp(OPEN[0], CENTRE[0], open),
  y: lerp(OPEN[1], CENTRE[1], open),
  z: 4 + 60 * Math.sin(Math.PI * clamp(open)) * (1 - clamp(open) * 0.6),
  s: lerp(0.1, 1, open),
});

/** Triangles of trail, trees and hut: base (u, −v, sheet) · offset · normal · colour · kind (≥ 0 trail, −1 tree, −2 hut) */
function buildSolids(l: Landscape): Float32Array {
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
  resize: (w: number, h: number) => void;
  clear: () => void;
}

export function createLand(canvas: HTMLCanvasElement, l: Landscape, light: boolean): Land | null {
  const gl = canvas.getContext('webgl2', { antialias: false, alpha: true, premultipliedAlpha: true, powerPreference: 'high-performance' });
  if (!gl || !(gl.getExtension('EXT_color_buffer_float') || gl.getExtension('EXT_color_buffer_half_float'))) return null;

  const program = (vs: string, fs: string): Program => {
    const p = gl.createProgram();
    for (const [type, src] of [[gl.VERTEX_SHADER, vs], [gl.FRAGMENT_SHADER, fs]] as const) {
      const s = gl.createShader(type) as WebGLShader;
      gl.shaderSource(s, src);
      gl.compileShader(s);
      gl.attachShader(p, s);
    }
    gl.linkProgram(p);
    if (!gl.getProgramParameter(p, gl.LINK_STATUS)) {
      throw new Error((gl.getAttachedShaders(p) ?? []).map((s) => gl.getShaderInfoLog(s)).join('\n') || 'link');
    }
    const u: Program['u'] = {};
    for (let i = 0; i < gl.getProgramParameter(p, gl.ACTIVE_UNIFORMS); i++) {
      const a = gl.getActiveUniform(p, i) as WebGLActiveInfo;
      u[a.name] = { name: a.name, size: a.size, type: a.type, at: gl.getUniformLocation(p, a.name) };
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
      else if (v.length === 3) gl.uniform3fv(u.at, v);
      else gl.uniform4fv(u.at, v);
    }
  };
  const P = {
    land: program(S.LAND_V, S.LAND_F),
    landDepth: program(S.LAND_V, S.LAND_D),
    solid: program(S.SOLID_V, S.SOLID_F),
    solidDepth: program(S.SOLID_V, S.SOLID_D),
    sky: program(S.FULL_V, S.SKY_F),
    add: program(S.FULL_V, S.ADD_F),
    grade: program(S.FULL_V, S.GRADE_F),
  };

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
  ([[2, gl.SHORT, false, 0], [1, gl.UNSIGNED_BYTE, false, 4], [2, gl.BYTE, true, 5], [1, gl.UNSIGNED_BYTE, true, 7], [2, gl.UNSIGNED_BYTE, true, 8]] as const).forEach(
    ([size, type, normalized, offset], i) => {
      gl.enableVertexAttribArray(i);
      gl.vertexAttribPointer(i, size, type, normalized, 12, offset);
    },
  );
  const solidLayout = (): void => {
    [0, 3, 6, 9, 12].forEach((offset, i) => {
      gl.enableVertexAttribArray(i);
      gl.vertexAttribPointer(i, i === 4 ? 1 : 3, gl.FLOAT, false, 52, offset * 4);
    });
  };
  const solids = buildSolids(l);
  const solidVao = gl.createVertexArray();
  gl.bindVertexArray(solidVao);
  buffer(solids, gl.STATIC_DRAW);
  solidLayout();
  const flagVao = gl.createVertexArray();
  gl.bindVertexArray(flagVao);
  const flagBuffer = buffer(new Float32Array(13 * 200), gl.DYNAMIC_DRAW);
  solidLayout();
  const none = gl.createVertexArray();

  // ── Targets ──
  const mapSize = light ? 1536 : 2560;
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
  const sunMap = texture(gl.RGBA8, mapSize, mapSize, gl.NEAREST);
  const sunBuffer = gl.createFramebuffer();
  gl.bindFramebuffer(gl.FRAMEBUFFER, sunBuffer);
  gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, sunMap, 0);
  gl.bindRenderbuffer(gl.RENDERBUFFER, gl.createRenderbuffer());
  gl.renderbufferStorage(gl.RENDERBUFFER, gl.DEPTH_COMPONENT24, mapSize, mapSize);
  gl.framebufferRenderbuffer(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.RENDERBUFFER, gl.getParameter(gl.RENDERBUFFER_BINDING) as WebGLRenderbuffer);

  let W = 0;
  let H = 0;
  let pw = 0;
  let ph = 0;
  let targets: { ms: WebGLFramebuffer; one: WebGLFramebuffer; sum: WebGLFramebuffer; oneTex: WebGLTexture; sumTex: WebGLTexture; free: () => void } | null = null;
  const allocate = (): void => {
    targets?.free();
    const samples = Math.min(4, gl.getParameter(gl.MAX_SAMPLES) as number);
    const frame = (attach: () => void): WebGLFramebuffer => {
      const f = gl.createFramebuffer();
      gl.bindFramebuffer(gl.FRAMEBUFFER, f);
      attach();
      return f;
    };
    const buffers: WebGLRenderbuffer[] = [];
    const ms = frame(() => {
      for (const [format, slot] of [[gl.RGBA16F, gl.COLOR_ATTACHMENT0], [gl.DEPTH_COMPONENT24, gl.DEPTH_ATTACHMENT]] as const) {
        const r = gl.createRenderbuffer();
        buffers.push(r);
        gl.bindRenderbuffer(gl.RENDERBUFFER, r);
        gl.renderbufferStorageMultisample(gl.RENDERBUFFER, samples, format, pw, ph);
        gl.framebufferRenderbuffer(gl.FRAMEBUFFER, slot, gl.RENDERBUFFER, r);
      }
    });
    const oneTex = texture(gl.RGBA16F, pw, ph, gl.LINEAR);
    const sumTex = texture(gl.RGBA16F, pw, ph, gl.LINEAR);
    const bind = (t: WebGLTexture) => () => gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, t, 0);
    const one = frame(bind(oneTex));
    const sum = frame(bind(sumTex));
    targets = {
      ms, one, sum, oneTex, sumTex,
      free: () => {
        for (const f of [ms, one, sum]) gl.deleteFramebuffer(f);
        for (const r of buffers) gl.deleteRenderbuffer(r);
        for (const t of [oneTex, sumTex]) gl.deleteTexture(t);
      },
    };
  };

  // ── One rendering ──
  let scale = 1; // share of the full resolution while moving; adapts to the machine
  let last = 0;
  let slow = 0;
  let count = 0;
  let perFrame = 2;
  let key = '';
  let rested = 0;

  const pass = (v: LandView, b: Basis, i: number, w: number, h: number): void => {
    const t = targets as NonNullable<typeof targets>;
    const place = placeMap(v.open);
    const rise = smoother(v.rise);
    const sun = smoother(v.rise * 0.94);
    const s = place.s;
    const step = lerp((HEIGHT / LEVELS) * 0.026, HEIGHT / LEVELS, rise);
    const group = [place.x, -place.y, place.z + 0.5, s] as const;
    const grow = v.rise > 0 ? 40 * v.rise + 7000 * clamp(v.rise * 1.9) ** 3 : (v.bleed ?? 0);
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
    const radius = clamp(v.cam.w * lerp(0.82, 0.74, rise), 380, 2000);
    const centre: Vec3 = [v.cam.u, -v.cam.v - lerp(0, 160, rise), lerp(20, 170, rise)];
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
    const px = b.W / w;
    const jx = i ? tent(q(0.7548776662, 0.5)) * px : 0;
    const jy = i ? tent(q(0.569840291, 0.5)) * px : 0;
    const la = 6.2832 * q(0.6180339887, 0.5);
    const lr = i ? Math.sqrt(q(0.4656712318, 0.21)) * b.ap : 0;
    const vp = viewProjection(b, jx, jy, Math.cos(la) * lr, Math.sin(la) * lr);

    const geometry = {
      uGroup: group, uPivot: [CENTRE[0], -CENTRE[1]], uStep: step, uRise: rise, uTop: [SUMMIT[0], -SUMMIT[1]],
      uTrail: v.trail > 0 ? v.trail : -0.001,
      uClip: [place.x, -place.y, (WINDOW.w / 2) * s + grow, (WINDOW.h / 2) * s + grow], uClipR: WINDOW.r * s,
    };
    const flagUp = v.pin > 0.02;
    const draw = (depth: boolean, u: Record<string, Uniform>): void => {
      use(depth ? P.landDepth : P.land, u);
      gl.bindVertexArray(landVao);
      gl.drawArrays(gl.TRIANGLES, 0, l.count);
      const solid = depth ? P.solidDepth : P.solid;
      use(solid, u);
      if (rise > 0.02) {
        gl.bindVertexArray(solidVao);
        gl.drawArrays(gl.TRIANGLES, 0, solids.length / 13);
      }
      if (flagUp) {
        use(solid, { uTrail: 2 });
        gl.bindVertexArray(flagVao);
        gl.drawArrays(gl.TRIANGLES, 0, flagCount);
      }
    };
    gl.enable(gl.DEPTH_TEST);
    gl.disable(gl.BLEND);
    gl.depthFunc(gl.LEQUAL);
    gl.bindFramebuffer(gl.FRAMEBUFFER, sunBuffer);
    gl.viewport(0, 0, mapSize, mapSize);
    gl.clearColor(1, 1, 1, 1);
    gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
    draw(true, { ...geometry, uVP: sunMatrix });

    gl.bindFramebuffer(gl.FRAMEBUFFER, t.ms);
    gl.viewport(0, 0, w, h);
    gl.clearColor(0, 0, 0, 0);
    gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
    gl.activeTexture(gl.TEXTURE0);
    gl.bindTexture(gl.TEXTURE_2D, sunMap);
    const day = mix3([1.02 * 0.79, 0.985 * 0.79, 0.93 * 0.79], [1.48, 1.22, 0.9], sun);
    const lights = {
      uMap: 0, uSun: sunMatrix, uL: L, uEye: b.E, uKey: day, uTexel: (2 * radius) / mapSize,
      uJit: i ? [q(0.3247, 0.1) - 0.5, q(0.7321, 0.6) - 0.5] : [0, 0],
      uSky: mix3([0.355, 0.37, 0.395], [0.36, 0.42, 0.54], sun), uBounce: mix3([0.62, 0.59, 0.54], [0.5, 0.44, 0.36], sun),
      uHorizon: mix3([0.86, 0.8, 0.7], [1, 0.87, 0.72], sun), uZenith: mix3([0.9, 0.88, 0.84], [0.56, 0.74, 0.86], sun),
      uSkyR: [lerp(-0.02, -0.1, rise), lerp(0.3, 0.06, rise)], uAir: [lerp(0, 0.00046, rise), v.cam.w * lerp(3, 2.12, rise)],
      uFlat: 1 - rise,
    };
    const skyAlpha = smooth((v.rise - 0.3) / 0.2);
    if (skyAlpha > 0) {
      gl.disable(gl.DEPTH_TEST);
      use(P.sky, { ...lights, uCX: b.R, uCY: b.U, uCZ: b.F, uView: [w, h, b.W / w / b.fpx, b.oy / b.fpx], uAlpha: skyAlpha });
      gl.bindVertexArray(none);
      gl.drawArrays(gl.TRIANGLES, 0, 3);
      gl.enable(gl.DEPTH_TEST);
    }
    draw(false, { ...geometry, ...lights, uVP: vp });

    gl.bindFramebuffer(gl.READ_FRAMEBUFFER, t.ms);
    gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER, i ? t.one : t.sum);
    gl.blitFramebuffer(0, 0, w, h, 0, 0, w, h, gl.COLOR_BUFFER_BIT, gl.NEAREST);
    if (i) {
      gl.disable(gl.DEPTH_TEST);
      gl.enable(gl.BLEND);
      gl.blendFunc(gl.ONE, gl.ONE);
      gl.bindFramebuffer(gl.FRAMEBUFFER, t.sum);
      gl.bindTexture(gl.TEXTURE_2D, t.oneTex);
      use(P.add, { uA: 0 });
      gl.bindVertexArray(none);
      gl.drawArrays(gl.TRIANGLES, 0, 3);
    }
  };
  let flagCount = 0;

  const show = (n: number, w: number, h: number): void => {
    gl.bindFramebuffer(gl.FRAMEBUFFER, null);
    gl.viewport(0, 0, pw, ph);
    gl.disable(gl.DEPTH_TEST);
    gl.disable(gl.BLEND);
    gl.activeTexture(gl.TEXTURE0);
    gl.bindTexture(gl.TEXTURE_2D, (targets as NonNullable<typeof targets>).sumTex);
    use(P.grade, { uA: 0, uS: [w / pw / pw, h / ph / ph, 1 / n, 0] });
    gl.bindVertexArray(none);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
  };

  return {
    resize(w, h) {
      const dpr = Math.min(window.devicePixelRatio || 1, light ? 1.75 : 2);
      if (w === W && h === H && Math.round(w * dpr) === pw) return;
      W = w;
      H = h;
      pw = canvas.width = Math.round(w * dpr);
      ph = canvas.height = Math.round(h * dpr);
      key = '';
      allocate();
    },
    clear() {
      if (key === 'clear' || !targets) return;
      key = 'clear';
      gl.bindFramebuffer(gl.FRAMEBUFFER, null);
      gl.clearColor(0, 0, 0, 0);
      gl.clear(gl.COLOR_BUFFER_BIT);
    },
    render(v) {
      if (!targets) return false;
      const now = performance.now();
      const dt = now - last;
      last = now;
      const next = JSON.stringify(v, (_, x: unknown) => (typeof x === 'number' ? Math.round(x * 2e4) / 2e4 : x));
      const moved = next !== key;
      if (moved) {
        // a machine that cannot keep up while moving draws fewer pixels; the resting picture is always full size
        if (count === 1 && dt < 100) slow = slow * 0.85 + (dt > 21 ? 0.15 : dt < 14 ? -0.02 : 0);
        if (slow > 0.6 && scale > 0.6) {
          scale *= 0.8;
          slow = 0;
        }
        key = next;
        count = 0;
        rested = now;
        const rise = smoother(v.rise);
        const k = l.levels[Math.round(clamp(v.flag[1] / 12, 0, 82)) * 127 + Math.round(clamp(v.flag[0] / 12, 0, 126))] as number;
        const flag = buildFlag([v.flag[0], -v.flag[1], k], lerp(1, 1.75, rise), v.pin, v.cam.yaw, v.cam.pitch);
        flagCount = flag.length / 13;
        gl.bindBuffer(gl.ARRAY_BUFFER, flagBuffer);
        gl.bufferSubData(gl.ARRAY_BUFFER, 0, flag);
      } else if (count >= PASSES || (count > 1 && now - rested > PATIENCE)) {
        return false;
      } else if (count > 2) {
        perFrame = clamp(perFrame + (dt < 19 ? 1 : dt > 27 ? -1 : 0), 1, 6);
      }
      const b = basis(v.cam, W, H);
      const still = !moved;
      const k = still ? 1 : scale;
      const w = Math.round(pw * k);
      const h = Math.round(ph * k);
      if (still && count === 1 && scale < 1) count = 0; // start over at full size
      for (let n = still ? perFrame : 1; n > 0; n--) pass(v, b, count++, w, h);
      show(count, w, h);
      return true;
    },
  };
}
