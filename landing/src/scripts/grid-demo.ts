// Grid Mode demo: column key → cell key → Space clicks the cell centre; a second row key clicks a sub-position
// (the cell split 10 × 3 like the keyboard rows), as GridModeController does. Keys only while the stage has focus.
import { announcer, fill, hasCommandModifier } from './demo-util';

type State = 'col' | 'cell' | 'sub';

export function initGridDemo(): void {
  for (const stage of document.querySelectorAll<HTMLElement>('[data-grid-demo]')) setup(stage);
}

function setup(stage: HTMLElement): void {
  const rows = (stage.dataset.rows ?? '').split(' ');
  const rowLabels = (stage.dataset.rowLabels ?? '').split(' ');
  const cols = [...stage.querySelectorAll<HTMLElement>('[data-col]')];
  const status = stage.querySelector<HTMLElement>('.status');
  const ripple = stage.querySelector<HTMLElement>('.ripple');
  const say = announcer(stage.parentElement);
  const d = stage.dataset;

  let state: State = 'col';
  let col = -1;
  let row = -1;

  const setStatus = (msg: string): void => {
    if (status) status.textContent = msg;
  };

  const point = (x: number, y: number): void => {
    stage.style.setProperty('--px', `${x * 100}%`);
    stage.style.setProperty('--py', `${y * 100}%`);
  };

  const reset = (announce = false): void => {
    state = 'col';
    col = -1;
    row = -1;
    stage.dataset.state = state;
    for (const c of cols) {
      c.classList.remove('on');
      c.querySelector('.cells')?.replaceChildren();
    }
    setStatus('');
    if (announce) say(d.msgReset ?? '');
  };

  const pickColumn = (i: number): void => {
    col = i;
    state = 'cell';
    stage.dataset.state = state;
    const c = cols[i];
    if (!c) return;
    c.classList.add('on');
    const cells = c.querySelector('.cells');
    cells?.replaceChildren(
      ...rowLabels.map((l) => {
        const s = document.createElement('span');
        s.textContent = l;
        return s;
      }),
    );
    const name = c.querySelector('.col-key')?.textContent ?? '';
    setStatus(fill(d.msgCol, name));
    say(fill(d.msgCol, name));
  };

  const pickCell = (r: number): void => {
    row = r;
    state = 'sub';
    stage.dataset.state = state;
    const cells = [...(cols[col]?.querySelectorAll('.cells span') ?? [])];
    cells.forEach((s, k) => s.classList.toggle('on', k === r));
    point((col + 0.5) / 10, (r + 0.5) / 30);
    const name = `${cols[col]?.querySelector('.col-key')?.textContent ?? ''}${rowLabels[r] ?? ''}`;
    setStatus(fill(d.msgCell, name));
    say(fill(d.msgCell, name));
  };

  const click = (): void => {
    ripple?.classList.remove('go');
    void ripple?.offsetWidth;
    ripple?.classList.add('go');
    setStatus(d.msgClick ?? '');
    say(d.msgClick ?? '');
    window.setTimeout(() => reset(), 900);
  };

  stage.addEventListener('keydown', (e) => {
    if (hasCommandModifier(e) || e.key === 'Tab') return;
    if (e.key === 'Escape') {
      if (state === 'col') return; // let Esc leave the demo context naturally
      e.preventDefault();
      reset(true);
      return;
    }
    if (e.key === 'Backspace') {
      e.preventDefault();
      if (state === 'sub') {
        const c = col;
        reset();
        pickColumn(c);
      } else reset(true);
      return;
    }
    if ((e.key === ' ' || e.key === 'Enter') && state === 'sub') {
      e.preventDefault();
      click();
      return;
    }
    const colIndex = cols.findIndex((c) => c.dataset.col === e.code);
    const rowIndex = rows.indexOf(e.code);
    if (state === 'col' && colIndex >= 0) {
      e.preventDefault();
      pickColumn(colIndex);
    } else if (state === 'cell' && rowIndex >= 0) {
      e.preventDefault();
      pickCell(rowIndex);
    } else if (state === 'sub' && rowIndex >= 0) {
      e.preventDefault();
      // Sub-position: key column → x, keyboard row → y inside the cell.
      const sx = (rowIndex % 10) + 0.5;
      const sy = Math.floor(rowIndex / 10) + 0.5;
      point((col + sx / 10) / 10, (row + sy / 3) / 30);
      click();
    }
  });

  stage.addEventListener('blur', () => reset());
  reset();
}
