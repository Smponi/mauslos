// The stage. Scroll position → script → picture. Keys may take over; what they do is drawn the same way.
import { searchItems } from '../mauslos.ts';
import { paletteRow } from '../palette.ts';
import { type Basis, type Camera, basis, planeMatrix, project } from './camera.ts';
import { type Land, createLand, placeMap } from './land.ts';
import { clamp, progress, smooth, type Vec2 } from './math.ts';
import { cameraAt, riseAt, seat, trailAt } from './path.ts';
import { SUMMIT, WINDOW } from './place.ts';
import { type Beat, beatAt, findBeat, type Input, press, type Said, type Shot, START, type World, writeScript } from './script.ts';
import type { Landscape } from './terrain.worker.ts';
import { Thread, toDisplay } from './thread.ts';

const byId = <T extends Element = HTMLElement>(id: string): T => document.getElementById(id) as unknown as T;

/** A number on a spring. */
class Spring {
  v = 0;
  constructor(public x: number, private stiffness: number, private damping: number) {}
  step(to: number, dt: number): boolean {
    for (let n = Math.ceil(dt * 240), h = dt / n; n > 0; n--) {
      this.v += (this.stiffness * (to - this.x) - this.damping * this.v) * h;
      this.x += this.v * h;
    }
    if (Math.abs(to - this.x) < 5e-4 && Math.abs(this.v) < 5e-3) {
      this.x = to;
      this.v = 0;
      return false;
    }
    return true;
  }
}
const springOf = (response: number, damping: number, x = 0): Spring => {
  const w = (2 * Math.PI) / response;
  return new Spring(x, w * w, 2 * damping * w);
};

export interface Take {
  /** The stage is what the visitor looks at (so keys belong to it). */
  inFront: () => boolean;
  input: (i: Input) => boolean;
}

export interface TakeText {
  query: string;
  items: World['items'];
  go: string;
  say: (s: Said, labels: number) => string;
}

export function createTake(text: TakeText): Take {
  const root = byId('take');
  const stage = byId('stage');
  const planes = [...stage.querySelectorAll<HTMLElement>('.plane')].map((el) => ({ el, z: Number(el.dataset.z) }));
  const trails = byId('trails');
  const grid = byId('grid');
  const palette = byId('palette');
  const arrow = byId('arrow');
  const landCanvas = byId<HTMLCanvasElement>('land');
  const threadCanvas = byId<HTMLCanvasElement>('thread');
  const ink = threadCanvas.getContext('2d') as CanvasRenderingContext2D;
  const live = byId('take-live');
  const chapters = [...root.querySelectorAll<HTMLElement>('.ch')];
  const closing = byId('closing');
  const sheet = byId('sheet');
  const labels = [...stage.querySelectorAll<HTMLElement>('[data-label]')];
  const caps = [...root.querySelectorAll<HTMLButtonElement>('[data-code]')];
  const calm = matchMedia('(prefers-reduced-motion: reduce)');
  const touch = matchMedia('(pointer: coarse)').matches;

  const beats = writeScript(text.query);
  const world: World = {
    labels: labels.map((l) => {
      const [x = 0, y = 0] = (l.dataset.at ?? '').split(',').map(Number);
      return { label: l.dataset.label ?? '', name: l.dataset.name ?? '', at: [x, y] };
    }),
    items: text.items,
    go: text.go,
  };

  // ── Where we are ──
  let W = 0;
  let H = 0;
  let tops: number[] = [];
  let closingTop = 0;
  /** Where the words of each chapter end, measured from the top of the window. */
  let words: number[] = [];
  let sheetTop = 0;
  const measure = (): void => {
    W = stage.clientWidth;
    H = stage.clientHeight;
    const base = root.getBoundingClientRect().top + scrollY;
    tops = [...chapters.map((c) => c.offsetTop + base), sheet.offsetTop + base];
    sheetTop = sheet.offsetTop + base;
    closingTop = closing.offsetTop + base;
    words = chapters.map((c, k) => (c.firstElementChild as HTMLElement).offsetHeight + (k ? 34 : 24 + W * 0.045));
    unroll(!thread.gone);
    land?.resize(W, H);
    cameraKey = '';
    thread.dirty = true;
    wake();
  };
  /** The thread's canvas holds pixels only as long as there is a thread. */
  const unroll = (on: boolean): void => {
    const dpr = on ? Math.min(devicePixelRatio || 1, 2) : 0;
    threadCanvas.width = W * dpr;
    threadCanvas.height = H * dpr;
    ink.setTransform(dpr, 0, 0, dpr, 0, 0);
  };
  const positionOf = (y: number): number => {
    let i = tops.length - 2;
    while (i > 0 && (tops[i] as number) > y) i--;
    const a = tops[i] as number;
    return i + clamp((y - a) / ((tops[i + 1] as number) - a), 0, i === tops.length - 2 ? 1.6 : 1);
  };
  const scrollFor = (s: number): number => {
    const i = Math.min(tops.length - 2, Math.floor(s));
    const a = tops[i] as number;
    return a + (s - i) * ((tops[i + 1] as number) - a);
  };
  let s = 0;
  let closeness = 0;
  let covered = false;
  const read = (): void => {
    s = positionOf(scrollY);
    closeness = clamp(1 - (closingTop - scrollY) / H);
    covered = scrollY >= sheetTop && scrollY + H <= closingTop;
  };

  // ── Gliding to a beat; any hand on the wheel ends it ──
  let glide: { from: number; to: number; t0: number; ms: number } | null = null;
  const glideTo = (y: number, ms: number): void => {
    if (calm.matches) scrollTo(0, y);
    else {
      glide = { from: scrollY, to: y, t0: performance.now(), ms };
      wake();
    }
  };
  for (const type of ['wheel', 'touchstart', 'pointerdown'] as const) addEventListener(type, () => (glide = null), { passive: true });

  // ── The picture ──
  let beat = 0;
  let own: { shot: Shot; until: number } | null = null; // the visitor's version, valid while the beat stays
  let shown: Shot = START;
  const thread = new Thread();
  const open = springOf(0.62, 0.84);
  const pin = springOf(0.42, 0.55);
  const show = springOf(0.24, 0.78);
  let clickAt = -1e9;
  let flagAt: Vec2 = SUMMIT;
  let stand: Vec2 = SUMMIT; // where the arrow is, or was last

  const paint = (next: Shot): void => {
    const was = shown;
    shown = next;
    if (was.thread !== next.thread) {
      if (next.thread) calm.matches || s > 0.3 ? thread.settle() : thread.reset();
      else if (calm.matches) thread.pull(), thread.step(2);
      else thread.pull();
    }
    stage.classList.toggle('hints', next.hints);
    for (const l of labels) {
      const label = l.dataset.label as string;
      l.classList.toggle('off', !label.startsWith(next.typed));
      [...l.children].forEach((c, i) => c.classList.toggle('typed', i < next.typed.length));
    }
    stage.classList.toggle('has-flag', next.flag !== null);
    if (next.flag) {
      flagAt = next.flag;
      stage.classList.toggle('on-top', Math.hypot(flagAt[0] - SUMMIT[0], flagAt[1] - SUMMIT[1]) < 60);
    }
    grid.dataset.step = String(next.grid);
    if (next.grid > 1) grid.style.setProperty('--col', String(next.col));
    if (next.grid > 2) grid.style.setProperty('--row', String(next.row));
    palette.classList.toggle('is-open', next.query !== null);
    palette.classList.toggle('is-done', next.go && next.query === null);
    if (next.query !== null && (next.query !== was.query || next.selected !== was.selected)) {
      byId('query').textContent = next.query;
      byId('matches').replaceChildren(...searchItems(world.items, next.query).slice(0, 7).map((m, i) => paletteRow(m, i === next.selected)));
    }
    if (next.aim) {
      if (!was.aim) show.x = calm.matches ? 1 : 0.2;
      if (next.flag !== was.flag || next.map !== was.map || (was.hints && !next.hints)) clickAt = performance.now();
    }
    for (const c of caps) {
      const i = beats.findIndex((b) => b.name === c.dataset.beat);
      c.classList.toggle('is-down', own ? isDone(i) : i >= 0 && i <= beat);
    }
    wake();
  };
  /** Off the script a key counts as pressed when the picture has got at least as far. */
  const isDone = (i: number): boolean => i >= 0 && i <= Math.max(beat, own ? findBeat(beats, -1, own.shot) : 0);

  // ── Landscape: computed in a worker, once the page has settled ──
  let land: Land | null = null;
  let stills = false;
  const useStills = (): void => {
    stills = true;
    for (const img of stage.querySelectorAll<HTMLImageElement>('img[data-src]')) img.src = img.dataset.src as string;
    stage.classList.add('stills');
    wake();
  };
  // Uploading it and compiling the shaders takes a moment, so that waits until the thread lies still.
  let landscape: Landscape | null = null;
  const settleLand = (l: Landscape): void => {
    landscape = null;
    try {
      land = createLand(landCanvas, l, touch);
    } catch {
      land = null;
    }
    if (!land) return useStills();
    landCanvas.addEventListener('webglcontextlost', () => {
      land = null;
      useStills();
    });
    land.resize(W, H);
    // once behind the curtain, so that the first real picture costs no more than any other
    setTimeout(() => {
      if (!land || shown.map) return;
      land.render({ cam, open: 1, rise: 0.6, trail: 0.5, flag: SUMMIT, pin: 1 });
      land.clear();
    }, 60);
  };
  const loadLand = (): void => {
    try {
      const worker = new Worker(new URL('./terrain.worker.ts', import.meta.url), { type: 'module' });
      worker.onerror = useStills;
      worker.onmessage = (e: MessageEvent<Landscape>) => {
        worker.terminate();
        landscape = e.data;
        wake();
      };
      worker.postMessage(touch ? 16 : 11);
    } catch {
      useStills();
    }
  };

  // ── One frame ──
  let raf = 0;
  let last = 0;
  let eye = 0; // the camera follows the scroll position softly
  let near = 0;
  let cam: Camera = cameraAt(0, 0, 1.6);
  let view: Basis | null = null;
  let cameraKey = '';
  const wake = (): void => {
    if (!raf && !document.hidden) raf = requestAnimationFrame(frame);
  };
  const frame = (now: number): void => {
    raf = 0;
    const dt = clamp((now - last) / 1000, 0.001, 0.05);
    last = now;
    let busy = false;
    if (glide) {
      const k = progress(now, glide.t0, glide.t0 + glide.ms);
      scrollTo({ top: glide.from + (glide.to - glide.from) * smooth(k), behavior: 'instant' });
      if (k >= 1) glide = null;
      busy = true;
    }
    read();
    const i = beatAt(beats, s);
    if (i !== beat) {
      beat = i;
      if (own && i >= own.until) own = null;
      if (!own) paint((beats[i] as Beat).shot);
    }
    chapters.forEach((c, k) => {
      // words appear when they have reached their place, and go before they would be pushed on
      const [from, to] = [k === 0 ? -1 : k - 0.012, k === 5 ? 5.97 : k === 0 ? 0.988 : k + 0.94];
      const on = s >= from && s < to;
      if (on && k > 0 && !c.classList.contains('on')) stage.style.setProperty('--say', `${(c.firstElementChild as HTMLElement).offsetHeight}px`);
      c.classList.toggle('on', on);
    });
    stage.classList.toggle('open-air', s > 4.9 || closeness > 0);

    const follow = calm.matches ? 1 : 1 - Math.exp(-dt * 9);
    const goal = calm.matches ? rest(s) : s;
    eye += (goal - eye) * follow;
    near += (closeness - near) * follow;
    if (Math.abs(goal - eye) > 2e-4 || Math.abs(closeness - near) > 2e-4) busy = true;
    else [eye, near] = [goal, closeness];

    const rise = near > 0 ? 1 : riseAt(eye);
    cam = cameraAt(Math.min(eye, 6.4), near, W / H);
    if (near === 0) seat(cam, eye, W, H, words, touch ? 196 : 96);
    if (near > 0) Object.assign(cam, { u: 1000, v: 280, z: 345, sy: 0.225, ap: 0.007 });
    const key = [...Object.values(cam), W, H].map((x: number) => x.toFixed(4)).join();
    const moved = key !== cameraKey;
    if (moved) {
      cameraKey = key;
      view = basis(cam, W, H);
    }
    const b = view as Basis;
    if (open.step(shown.map ? 1 : 0, calm.matches ? 9 : dt)) busy = true;
    const map = placeMap(open.x);
    const onDisplay = rise < 0.5;
    if (onDisplay && (moved || busy)) {
      for (const p of planes) p.el.style.transform = planeMatrix(b, p.z);
      const cx = WINDOW.x + WINDOW.w / 2;
      const cy = WINDOW.y + WINDOW.h / 2;
      trails.style.transform = `translate(${map.x - cx}px,${map.y - cy}px) scale(${map.s})`;
    }
    stage.classList.toggle('risen', !onDisplay);
    stage.classList.toggle('map', open.x > 0.004);
    trails.style.opacity = String(smooth(progress(open.x, 0.02, 0.2)) * (1 - smooth(progress(rise, 0.02, 0.2))));

    if (thread.busy) {
      thread.step(dt);
      busy = true;
    } else if (landscape) settleLand(landscape);
    if (thread.gone) {
      if (threadCanvas.width) unroll(false);
    } else if (thread.dirty || moved) {
      if (!threadCanvas.width) unroll(true);
      thread.draw(ink, b);
    }

    // the arrow: at the end of the thread, or where a key has put it
    const tip = thread.tip;
    if (show.step(tip || (shown.aim && rise < 0.1) ? 1 : 0, dt)) busy = true;
    const since = now - clickAt;
    const down = since < 40 ? since / 40 : 1 - smooth((since - 40) / 160);
    if (since < 220) busy = true;
    stand = tip ?? shown.aim ?? stand;
    const at = project(b, ...stand, tip || !shown.map ? 5 : 30);
    const size = clamp((b.fpx / b.dist) * (tip ? 2.3 : 1.9), 0.8, 2) * show.x * (1 - 0.14 * Math.max(0, down, pressed ? 1 : 0));
    arrow.style.transform = `translate(${at[0].toFixed(2)}px,${at[1].toFixed(2)}px) scale(${size.toFixed(4)})`;
    arrow.style.opacity = String(clamp(show.x * 4));

    if (pin.step(shown.flag ? 1 : 0, calm.matches ? 9 : dt)) busy = true;
    if (stills) stage.style.setProperty('--rise', String(smooth(progress(rise, 0.1, 0.6))));
    else if (land && (!covered || nearby())) {
      if (open.x > 0.004) {
        const trail = near > 0 ? 1 : trailAt(eye);
        if (land.render({ cam, open: open.x, rise, trail, flag: rise > 0 && !own ? SUMMIT : flagAt, pin: pin.x })) busy = true;
      } else land.clear();
    } else if (land && scrollY > sheetTop + H * 0.5 && scrollY + H * 1.5 < closingTop) land.clear();
    if (busy && !(covered && eye === goal)) wake();
  };
  /** Far below the sheet the landscape is given up; it has to be back before the edge of the sheet comes into view. */
  const nearby = (): boolean => land?.empty === true && (scrollY < sheetTop + H * 0.4 || scrollY + H * 1.4 > closingTop);
  /** Reduced motion: the camera cuts from one resting place to the next. */
  const rest = (x: number): number => (x < 0.74 ? 0 : x < 2.12 ? 1.4 : x < 2.3 ? 2.2 : x < 3.3 ? 3 : x < 4.04 ? 3.7 : x < 4.62 ? 4.3 : 6);

  // ── Keys ──
  const say = (r: Said | undefined): void => {
    if (r) live.textContent = text.say(r, labels.length);
  };
  const inFront = (): boolean => scrollY < sheetTop - H * 0.5;
  const input = (i: Input): boolean => {
    const r = press(shown, i, world);
    if (!r) return false;
    say(r.said);
    const next = findBeat(beats, beat, r.shot);
    own = { shot: r.shot, until: next > 0 ? next : beat + 1 };
    paint(r.shot);
    if (next > 0) {
      const b = beats[next] as Beat;
      const after = beats[next + 1];
      // stop where there is time to look, short of the next beat
      const stop = b.name === 'tap' ? 1.32 : b.name === 'h2' ? 2.72 : b.name === 'enter' ? 5.66 : Math.min(b.at + 0.12, after ? (b.at + after.at) / 2 : 9);
      glideTo(scrollFor(stop), b.name === 'enter' ? 7000 : b.name === 'tap' ? 1500 : b.name === 'h2' ? 1100 : 500);
    }
    return true;
  };
  for (const c of caps) {
    c.disabled = false;
    c.addEventListener('click', () => {
      const [kind, code = ''] = (c.dataset.code as string).split(':');
      const i = beats.findIndex((b) => b.name === c.dataset.beat);
      // a key of an earlier or later beat: go there first, then press
      if (i > 0 && beat !== i - 1) {
        own = null;
        beat = i - 1;
        paint((beats[i - 1] as Beat).shot);
      }
      input(kind === 'tap' ? { tap: true } : kind === 'hold' ? { hold: code } : { key: code });
    });
  }

  // ── The visitor's own pointer lays the thread, too ──
  let pressed = false;
  const hero = chapters[0] as HTMLElement;
  if (!touch && !calm.matches) {
    const copy = hero.querySelector('.hero-copy') as HTMLElement;
    const over = (e: PointerEvent): boolean => {
      const onText = e.target instanceof Element && e.target.closest('a, button, p, .keys') !== null;
      return e.pointerType === 'mouse' && thread.laid && !onText && e.clientY > copy.getBoundingClientRect().bottom + 12;
    };
    addEventListener('pointermove', (e) => {
      const mine = inFront() && over(e);
      root.classList.toggle('my-pointer', mine);
      if (!mine || !view) return;
      thread.follow(toDisplay(view, e.clientX, e.clientY));
      wake();
    }, { passive: true });
    hero.addEventListener('pointerdown', (e) => {
      pressed = over(e);
      wake();
    });
    addEventListener('pointerup', () => {
      pressed = false;
      wake();
    });
  }

  // ── Go ──
  addEventListener('scroll', wake, { passive: true });
  document.addEventListener('visibilitychange', wake);
  new ResizeObserver(measure).observe(root);
  addEventListener('resize', measure);
  measure();
  read();
  eye = calm.matches ? rest(s) : s;
  near = closeness;
  beat = beatAt(beats, s);
  if (s > 0.74) {
    thread.pull();
    thread.step(2);
    shown = { ...START, thread: false };
    open.x = (beats[beat] as Beat).shot.map ? 1 : 0;
    pin.x = (beats[beat] as Beat).shot.flag ? 1 : 0;
  } else if (calm.matches || s > 0.3) thread.settle();
  paint((beats[beat] as Beat).shot);
  stage.classList.add('ready');
  if ('requestIdleCallback' in window) requestIdleCallback(loadLand, { timeout: 1200 });
  else setTimeout(loadLand, 400);

  return { inFront, input };
}
