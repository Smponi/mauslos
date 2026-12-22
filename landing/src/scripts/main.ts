// Wires the page: the right Option key goes to whatever the visitor is looking at, the stage or the page itself.
import { listen } from './activation.ts';
import { createPageModes, type PageText } from './page.ts';
import { front, sentence } from './front.ts';
import { createSteer } from './steer.ts';

const status = document.getElementById('say') as HTMLElement;
const page = createPageModes(JSON.parse(document.body.dataset.page ?? '{}') as PageText, (what, x) => (status.textContent = sentence(what, x)));
const steer = createSteer();
const board = document.getElementById('board');

/** The stage has the keys while it is what one sees, unless the page itself is in a mode. */
const onStage = (): boolean => !page.open && front.take?.inFront() === true;

listen({
  tap: () => void (onStage() ? front.take?.input({ tap: true }) : page.hints()),
  hold(code, e) {
    if (onStage() && front.take?.input({ hold: code })) return true;
    if (!e.repeat) {
      if (code === 'KeyF') page.hints();
      if (code === 'KeyS') page.scroll();
      if (code === 'KeyA') page.palette();
    }
    if (steer?.inView() && steer.down(code, e.shiftKey, e.repeat)) return true;
    // while the key is held, bound letters never type
    return /^(Key[HJKLQEBVFGAS]|Space)$/.test(code);
  },
  key: (e) => (page.open ? page.key(e) : onStage() ? (front.take?.input({ key: e.code }) ?? false) : false),
  held(down) {
    board?.classList.toggle('is-held', down);
    if (!down) steer?.release();
  },
});

for (const b of document.querySelectorAll<HTMLButtonElement>('[data-page-mode]')) {
  b.disabled = false;
  b.addEventListener('click', () => page[b.dataset.pageMode as 'hints' | 'scroll' | 'palette']());
}

const copy = document.getElementById('copy');
if (copy && navigator.clipboard) {
  copy.hidden = false;
  const label = copy.textContent;
  copy.addEventListener('click', async () => {
    await navigator.clipboard.writeText(copy.previousElementSibling?.textContent ?? '');
    copy.textContent = copy.dataset.done ?? '';
    setTimeout(() => (copy.textContent = label), 1800);
  });
}

const film = document.getElementById('film') as HTMLDialogElement | null;
document.getElementById('film-open')?.addEventListener('click', (e) => {
  if (!film) return;
  e.preventDefault();
  film.showModal();
  void film.querySelector('video')?.play();
});
film?.addEventListener('close', () => film.querySelector('video')?.pause());
film?.addEventListener('click', (e) => e.target === film && film.close());
