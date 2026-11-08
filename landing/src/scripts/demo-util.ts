/** Polite live-region announcement for a demo. */
export function announcer(root: Element | null): (msg: string) => void {
  const live = root?.querySelector<HTMLElement>('[data-live]');
  return (msg) => {
    if (!live) return;
    live.textContent = '';
    window.setTimeout(() => (live.textContent = msg), 30);
  };
}

/** Fill "{x}" in a message template stored in a data attribute. */
export const fill = (template: string | undefined, value: string): string => (template ?? '').replace('{x}', value);

/** True when a key event carries a modifier we must leave to the browser / assistive tech. */
export const hasCommandModifier = (e: KeyboardEvent): boolean => e.metaKey || e.ctrlKey || e.altKey;
