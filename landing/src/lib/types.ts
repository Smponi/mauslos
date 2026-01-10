// Shared types for the sandbox demo

export interface DragState {
  phase: 'idle' | 'dragging';
  itemId: string | null;
  itemName: string | null;
  startPos: { x: number; y: number } | null;
}

export const INITIAL_DRAG_STATE: DragState = {
  phase: 'idle',
  itemId: null,
  itemName: null,
  startPos: null,
};
