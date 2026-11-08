// Pointer demo driven by the app's speed curve (docs/engineering/pointer-motion.md, PointerMotionProfile):
// v = 500 pt/s for t ≤ 0.12 s, then v = 5000 − 4500·e^(−(t − 0.12)/0.4); ⇧ = constant 125 pt/s.
// Displacement per frame = D(t + dt) − D(t) with the closed-form integral, so it is frame-rate independent.
import { announcer, hasCommandModifier } from './demo-util';

const SCREEN_PT = 1512; // stage width in points (MacBook display)
const PRECISION = 125;

export const distance = (t: number): number => {
  if (t <= 0.12) return 500 * t;
  const u = t - 0.12;
  return 60 + 5000 * u - 4500 * 0.4 * (1 - Math.exp(-u / 0.4));
};

export const speed = (t: number): number => (t <= 0.12 ? 500 : 5000 - 4500 * Math.exp(-(t - 0.12) / 0.4));

const DIRS: Record<string, [number, number]> = {
  KeyY: [-1, 0],
  KeyO: [1, 0],
  KeyI: [0, -1],
  KeyU: [0, 1],
  ArrowLeft: [-1, 0],
  ArrowRight: [1, 0],
  ArrowUp: [0, -1],
  ArrowDown: [0, 1],
};

export function initPointerDemo(): void {
  for (const stage of document.querySelectorAll<HTMLElement>('[data-pointer-demo]')) setup(stage);
}

function curvePath(): string {
  // 0…1.5 s on x (150 units), speed 0…5000 on y (60 units).
  const pts: string[] = [];
  for (let i = 0; i <= 150; i += 3) pts.push(`${i},${(60 - (speed(i / 100) / 5000) * 58).toFixed(2)}`);
  return `M${pts.join(' L')}`;
}

function setup(stage: HTMLElement): void {
  const ptr = stage.querySelector<SVGElement>('.ptr');
  const speedEl = stage.querySelector<HTMLElement>('[data-speed]');
  const heldEl = stage.querySelector<HTMLElement>('[data-held]');
  const dot = stage.querySelector<SVGCircleElement>('[data-dot]');
  const targets = [...stage.querySelectorAll<HTMLElement>('.tgt')];
  const say = announcer(stage.parentElement);
  stage.querySelector('[data-curve]')?.setAttribute('d', curvePath());
  if (!ptr) return;

  const held = new Set<string>();
  let x = 0.5;
  let y = 0.35; // fractions of the stage
  let start = 0; // when the current hold (or ⇧ release) began
  let last = 0;
  let precise = false;
  let raf = 0;

  const place = (): void => {
    stage.style.setProperty('--x', `${x * 100}cqi`);
    stage.style.setProperty('--y', `${y * (stage.clientHeight / stage.clientWidth) * 100}cqi`);
  };

  const hud = (v: number, t: number): void => {
    if (speedEl) speedEl.textContent = String(Math.round(v));
    if (heldEl) heldEl.textContent = t.toFixed(2);
    if (dot) {
      dot.setAttribute('cx', String(Math.min(150, t * 100)));
      dot.setAttribute('cy', String(60 - (v / 5000) * 58));
    }
  };

  const vector = (): [number, number] => {
    let dx = 0;
    let dy = 0;
    for (const k of held) {
      const d = DIRS[k];
      if (d) {
        dx += d[0];
        dy += d[1];
      }
    }
    const len = Math.hypot(dx, dy);
    return len ? [dx / len, dy / len] : [0, 0];
  };

  const frame = (now: number): void => {
    const [dx, dy] = vector();
    if (!dx && !dy) {
      raf = 0;
      hud(0, 0);
      return;
    }
    const dt = Math.min((now - last) / 1000, 0.05);
    const t0 = (last - start) / 1000;
    const t1 = (now - start) / 1000;
    last = now;
    const step = precise ? PRECISION * dt : distance(t1) - distance(Math.max(0, t0));
    const ptPerFrac = SCREEN_PT; // 1.0 of width = 1512 pt
    const aspect = stage.clientWidth / stage.clientHeight;
    x = Math.min(1, Math.max(0, x + (dx * step) / ptPerFrac));
    y = Math.min(1, Math.max(0, y + (dy * step * aspect) / ptPerFrac));
    place();
    hud(precise ? PRECISION : speed(t1), t1);
    raf = requestAnimationFrame(frame);
  };

  const restart = (): void => {
    start = performance.now();
    last = start;
  };

  stage.addEventListener('keydown', (e) => {
    if (hasCommandModifier(e)) return;
    if (e.key === 'Shift') {
      precise = true;
      stage.classList.add('precise');
      return;
    }
    if (e.key === ' ' || e.key === 'Enter') {
      e.preventDefault();
      if (e.repeat) return;
      const r = stage.getBoundingClientRect();
      for (const tg of targets) {
        const tr = tg.getBoundingClientRect();
        const px = r.left + x * r.width;
        const py = r.top + y * r.height;
        const hit = Math.hypot(px - (tr.left + tr.width / 2), py - (tr.top + tr.height / 2)) < tr.width / 2 + 4;
        if (hit) tg.classList.toggle('hit');
      }
      say(stage.dataset.msgClick ?? '');
      return;
    }
    if (!DIRS[e.code]) return;
    e.preventDefault();
    if (held.has(e.code)) return;
    if (held.size === 0) restart();
    held.add(e.code);
    if (!raf) raf = requestAnimationFrame((t) => {
      last = t;
      start = t;
      frame(t);
    });
  });

  stage.addEventListener('keyup', (e) => {
    if (e.key === 'Shift') {
      precise = false;
      stage.classList.remove('precise');
      restart(); // releasing ⇧ restarts the ramp at 500 pt/s, like the app
      return;
    }
    held.delete(e.code);
  });

  stage.addEventListener('blur', () => {
    held.clear();
    precise = false;
    stage.classList.remove('precise');
  });

  new ResizeObserver(place).observe(stage);
  place();
}
