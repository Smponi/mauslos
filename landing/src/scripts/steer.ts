// The pointer field: the app's own speed curve on a map as wide as a MacBook display, a trail, and flags.
import { pointerDistance, pointerSpeed } from './mauslos.ts';

const WIDTH = 1512;
const VECTORS: Record<string, [number, number]> = {
  KeyH: [-1, 0], ArrowLeft: [-1, 0], KeyL: [1, 0], ArrowRight: [1, 0], KeyK: [0, -1], ArrowUp: [0, -1], KeyJ: [0, 1], ArrowDown: [0, 1],
};

export interface Steer {
  /** A key went down; true if the field used it. */
  down: (code: string, shift: boolean, repeat: boolean) => boolean;
  inView: () => boolean;
  release: () => void;
}

export function createSteer(): Steer | null {
  const field = document.getElementById('field');
  const pad = document.getElementById('pad');
  const canvas = field?.querySelector('canvas');
  const g = canvas?.getContext('2d');
  const arrow = field?.querySelector<SVGElement>('.arrow');
  const speed = field?.querySelector('output b');
  const flags = field?.querySelector<HTMLElement>('.flags');
  const live = document.getElementById('field-live');
  if (!field || !pad || !canvas || !g || !arrow || !speed || !flags || !live) return null;

  // positions in points of the pretended display
  let x = 0.27 * WIDTH;
  let y = 330;
  let height = 700;
  let k = 1;
  let right = WIDTH;
  let bottom = 700;
  const trail: [number, number][] = [[x, y]];
  const held = new Set<string>();
  let precise = false;
  let since = 0;
  let travelled = 0;
  let raf = 0;
  let count = 0;

  const draw = (): void => {
    arrow.style.transform = `translate(${x * k}px,${y * k}px)`;
    g.clearRect(0, 0, field.clientWidth / k, height);
    for (const [dx, dy, w, color] of [[3, 6, 5, 'rgb(50 40 10 / 0.22)'], [0, 0, 4, '#ff8519'], [-0.6, -1, 1, 'rgb(255 230 200 / 0.6)']] as const) {
      g.beginPath();
      trail.forEach(([px, py], i) => (i ? g.lineTo(px + dx, py + dy) : g.moveTo(px + dx, py + dy)));
      g.lineWidth = w;
      g.lineCap = g.lineJoin = 'round';
      g.strokeStyle = color;
      g.stroke();
    }
  };
  const place = (f: HTMLElement): void => {
    f.style.left = `${Number(f.dataset.x) * k}px`;
    f.style.top = `${Number(f.dataset.y) * k}px`;
  };
  const fit = (): void => {
    const dpr = Math.min(devicePixelRatio || 1, 2);
    k = field.clientWidth / WIDTH;
    // a small field shows a closer cut of the same display
    if (k < 0.45) k = 0.45;
    height = field.clientHeight / k;
    canvas.width = field.clientWidth * dpr;
    canvas.height = field.clientHeight * dpr;
    g.setTransform(dpr * k, 0, 0, dpr * k, 0, 0);
    // room for the arrow and for a flag at the far edges
    right = (field.clientWidth - 30) / k;
    bottom = (field.clientHeight - 26) / k;
    x = Math.min(x, right);
    y = Math.min(y, bottom);
    (flags.childNodes as NodeListOf<HTMLElement>).forEach(place);
    draw();
  };
  // the field takes shape shortly before it comes into view
  new IntersectionObserver((seen, o) => {
    if (!seen.some((e) => e.isIntersecting)) return;
    o.disconnect();
    new ResizeObserver(fit).observe(field);
  }, { rootMargin: '100%' }).observe(field);

  const format = new Intl.NumberFormat(document.documentElement.lang);
  const frame = (now: number): void => {
    let vx = 0;
    let vy = 0;
    for (const code of held) {
      const v = VECTORS[code];
      if (v) [vx, vy] = [vx + v[0], vy + v[1]];
    }
    const l = Math.hypot(vx, vy);
    if (!l) {
      raf = 0;
      speed.textContent = '0';
      return;
    }
    const t = (now - since) / 1000;
    const total = pointerDistance(t, precise);
    const step = Math.min(total - travelled, 260) / l;
    travelled = total;
    x = Math.max(2, Math.min(right, x + vx * step));
    y = Math.max(40 / k, Math.min(bottom, y + vy * step));
    const [px, py] = trail[trail.length - 1] as [number, number];
    if (Math.hypot(x - px, y - py) > 2) trail.push([x, y]);
    if (trail.length > 1500) trail.shift();
    speed.textContent = format.format(Math.round(pointerSpeed(t, precise) / 10) * 10);
    draw();
    raf = requestAnimationFrame(frame);
  };
  const restart = (): void => {
    since = performance.now();
    travelled = 0;
  };
  const plant = (): void => {
    count++;
    const f = document.createElementNS('http://www.w3.org/2000/svg', 'svg') as unknown as HTMLElement;
    f.setAttribute('width', '30');
    f.setAttribute('height', '40');
    f.style.margin = '-38px 0 0 -1px';
    f.innerHTML = '<path d="M6 40l16-7" stroke="#2b230a" stroke-opacity=".28" stroke-width="2.5" stroke-linecap="round"/><path d="M1 1v38" stroke="#f4f0e6" stroke-width="2.4" stroke-linecap="round"/><path d="M2 1.5c8-2.5 14 3 25 0v14.5c-11 3-17-2.5-25 0z" fill="#ff8519"/>';
    f.dataset.x = String(x);
    f.dataset.y = String(y);
    place(f);
    flags.append(f);
    if (flags.childElementCount > 24) flags.firstElementChild?.remove();
    live.textContent = ((count === 1 ? field.dataset.one : field.dataset.many) ?? '').replace('{x}', String(count));
  };
  const lamp = (code: string, on: boolean): void => void pad.querySelector(`[data-code="${code}"]`)?.classList.toggle('is-down', on);

  const steer: Steer = {
    inView: () => {
      const r = field.getBoundingClientRect();
      return r.top < innerHeight * 0.75 && r.bottom > innerHeight * 0.3;
    },
    down(code, shift, repeat) {
      if (code === 'Space') {
        if (!repeat) plant();
        lamp(code, true);
        return true;
      }
      if (!VECTORS[code]) return false;
      lamp(code, true);
      if (repeat) return true;
      if (shift !== precise || !held.size) restart();
      precise = shift;
      held.add(code);
      if (!raf) raf = requestAnimationFrame(frame);
      return true;
    },
    release() {
      held.clear();
      precise = false;
      for (const c of pad.querySelectorAll('.is-down')) c.classList.remove('is-down');
    },
  };

  field.addEventListener('keydown', (e) => {
    if (e.metaKey || e.ctrlKey || e.altKey) return;
    if (e.key === 'Shift') setPrecise(true);
    if (steer.down(e.code, e.shiftKey, e.repeat)) e.preventDefault();
  });
  const setPrecise = (on: boolean): void => {
    lamp('ShiftLeft', on);
    if (on === precise) return;
    precise = on;
    restart();
  };
  document.addEventListener('keydown', (e) => e.key === 'Shift' && held.size && setPrecise(true));
  document.addEventListener('keyup', (e) => {
    held.delete(e.code);
    lamp(e.code, false);
    if (e.key === 'Shift') setPrecise(false);
  });
  field.addEventListener('blur', steer.release);
  for (const c of pad.querySelectorAll<HTMLButtonElement>('[data-code]')) {
    const code = c.dataset.code as string;
    c.disabled = false;
    c.addEventListener('pointerdown', (e) => {
      e.preventDefault();
      c.setPointerCapture(e.pointerId);
      code === 'ShiftLeft' ? setPrecise(true) : steer.down(code, precise, false);
    });
    for (const type of ['pointerup', 'pointercancel'] as const) {
      c.addEventListener(type, () => {
        held.delete(code);
        lamp(code, false);
        if (code === 'ShiftLeft') setPrecise(false);
      });
    }
    // Reached with Tab, a press is a short tap of that key.
    c.addEventListener('keydown', (e) => {
      if (e.key !== 'Enter' && e.key !== ' ') return;
      e.preventDefault();
      steer.down(code, false, e.repeat);
    });
    c.addEventListener('keyup', () => {
      held.delete(code);
      lamp(code, false);
    });
    c.addEventListener('contextmenu', (e) => e.preventDefault());
  }
  return steer;
}
