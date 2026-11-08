// Visual echo only: keys light up on the keyboard drawing and the right-⌥ keycap. Nothing is prevented or consumed.

export function initKeyboardEcho(): void {
  const boards = [...document.querySelectorAll<HTMLElement>('[data-kbd]')];
  const down = new Set<string>();

  const paint = (): void => {
    for (const el of document.querySelectorAll<HTMLElement>('[data-key]')) {
      el.classList.toggle('is-down', down.has(el.dataset.key ?? ''));
    }
    const layer = down.has('AltRight');
    for (const b of boards) b.classList.toggle('layer', layer);
  };

  document.addEventListener('keydown', (e) => {
    if (down.has(e.code)) return;
    down.add(e.code);
    paint();
  });
  document.addEventListener('keyup', (e) => {
    down.delete(e.code);
    // macOS swallows key-ups of letters while ⌘ is held; clear everything when ⌘ goes up.
    if (e.key === 'Meta') down.clear();
    paint();
  });
  window.addEventListener('blur', () => {
    down.clear();
    paint();
  });
}
