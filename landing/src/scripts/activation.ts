// The right Option key, as in the app: a short tap on its own shows labels; held down, letters act instead of typing.
// Nothing else on the page listens to the keyboard, so typing, shortcuts and screen readers are left alone.

export interface Front {
  /** Tapped alone. */
  tap: () => void;
  /** A key pressed while it is held; true if it meant something. */
  hold: (code: string, e: KeyboardEvent) => boolean;
  /** Any other key; true if it was used (only while something is open). */
  key: (e: KeyboardEvent) => boolean;
  /** Held or let go. */
  held?: (down: boolean) => void;
}

// The app counts 0.2 s as a tap. A web page only hears of the key later, so it is more generous.
const TAP = 380;

export function listen(front: Front): void {
  let since = -1;
  let clean = false;
  const consumed = new Set<string>();
  const typing = (e: Event): boolean => e.target instanceof Element && e.target.closest('input, textarea, [contenteditable]') !== null;

  document.addEventListener('keydown', (e) => {
    if (e.code === 'AltRight') {
      if (!e.repeat && !typing(e)) {
        since = e.timeStamp;
        clean = !(e.metaKey || e.shiftKey);
        front.held?.(true);
      }
      return;
    }
    if (typing(e)) return;
    let used = false;
    if (since >= 0 && !e.metaKey) {
      if (e.code !== 'ShiftLeft' && e.code !== 'ShiftRight') clean = false;
      used = front.hold(e.code, e);
    } else if (!e.metaKey && !e.ctrlKey && !e.altKey) {
      used = front.key(e);
    }
    if (used) {
      e.preventDefault();
      e.stopPropagation();
      consumed.add(e.code);
    }
  }, { capture: true });

  const release = (): void => {
    since = -1;
    front.held?.(false);
  };
  document.addEventListener('keyup', (e) => {
    if (consumed.delete(e.code)) e.preventDefault();
    if (e.code !== 'AltRight' || since < 0) return;
    const tapped = clean && e.timeStamp - since < TAP;
    release();
    if (tapped) front.tap();
  }, { capture: true });
  document.addEventListener('pointerdown', () => (clean = false));
  addEventListener('blur', release);
}
