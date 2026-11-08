// Scroll Mode demo: j/k (held = repeat), d/u half page, gg top, G bottom — only while the area has focus.
import { hasCommandModifier } from './demo-util';

const STEP = 64;

export function initScrollDemo(): void {
  for (const pane of document.querySelectorAll<HTMLElement>('[data-scroll-demo]')) {
    let lastG = 0;
    pane.addEventListener('keydown', (e) => {
      if (hasCommandModifier(e)) return;
      const half = pane.clientHeight / 2;
      const by = (top: number, smooth = !e.repeat): void => pane.scrollBy({ top, behavior: smooth ? 'smooth' : 'instant' });
      switch (e.key) {
        case 'j':
          by(STEP);
          break;
        case 'k':
          by(-STEP);
          break;
        case 'd':
          by(half, true);
          break;
        case 'u':
          by(-half, true);
          break;
        case 'G':
          pane.scrollTo({ top: pane.scrollHeight, behavior: 'smooth' });
          break;
        case 'g': {
          const now = e.timeStamp;
          if (now - lastG < 500) pane.scrollTo({ top: 0, behavior: 'smooth' });
          lastG = now;
          break;
        }
        default:
          return;
      }
      e.preventDefault();
    });
  }
}
