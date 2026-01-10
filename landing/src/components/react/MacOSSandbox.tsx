import { useState, useCallback, useEffect, useRef } from 'react';
import { motion, AnimatePresence } from 'framer-motion';
import MockDesktop from './MockDesktop';
import GridModeOverlay, { type GridState } from './GridModeOverlay';
import HintModeOverlay, { type HintLabel } from './HintModeOverlay';
import SandboxController, { type DemoMode } from './SandboxController';
import { COLUMN_KEYS, CELL_KEYS } from '../../lib/constants';
import { type DragState, INITIAL_DRAG_STATE } from '../../lib/types';

export default function MacOSSandbox() {
  const containerRef = useRef<HTMLDivElement>(null);
  const viewportRef = useRef<HTMLDivElement>(null);
  const cursorRef = useRef<HTMLDivElement>(null);
  const [mode, setMode] = useState<DemoMode>('off');
  const [isFocused, setIsFocused] = useState(false);
  const [gridState, setGridState] = useState<GridState>({ mode: 'selectingColumn' });
  const [typedChars, setTypedChars] = useState('');
  const [highlightedElement, setHighlightedElement] = useState<string | null>(null);
  const [clickFeedback, setClickFeedback] = useState<{ x: number; y: number } | null>(null);

  // Cursor position stored in ref for performance (avoid re-renders on every keypress)
  const cursorPosRef = useRef({ x: 50, y: 50 });
  const [showCursor, setShowCursor] = useState(false);

  // Drag & Drop state
  const [dragState, setDragState] = useState<DragState>(INITIAL_DRAG_STATE);
  const [dragGhostPos, setDragGhostPos] = useState({ x: 50, y: 50 });

  // Reset states when mode changes
  useEffect(() => {
    setGridState({ mode: 'selectingColumn' });
    setTypedChars('');
    setHighlightedElement(null);
  }, [mode]);

  // Update cursor DOM directly for smooth movement
  const updateCursorDOM = useCallback(() => {
    if (cursorRef.current) {
      cursorRef.current.style.left = `${cursorPosRef.current.x}%`;
      cursorRef.current.style.top = `${cursorPosRef.current.y}%`;
    }
  }, []);

  // Handle keyboard events
  const handleKeyDown = useCallback(
    (e: KeyboardEvent) => {
      if (!isFocused) return;

      const key = e.key.toUpperCase();

      // Mode switching (but NOT F when in grid mode!)
      if (key === 'G' && mode !== 'grid') {
        e.preventDefault();
        setMode('grid');
        setShowCursor(false);
        return;
      }
      // Block F key in grid mode - it's used for cell selection
      if (key === 'F' && mode !== 'hint' && mode !== 'grid') {
        e.preventDefault();
        setMode('hint');
        setShowCursor(false);
        return;
      }
      if (key === 'ESCAPE') {
        e.preventDefault();
        if (dragState.phase === 'dragging') {
          // Cancel drag
          setDragState(INITIAL_DRAG_STATE);
          return;
        }
        if (mode === 'grid' && gridState.mode !== 'selectingColumn') {
          setGridState({ mode: 'selectingColumn' });
        } else {
          setMode('off');
          setShowCursor(false);
        }
        return;
      }

      // Vim cursor navigation (when mode is 'off')
      if (mode === 'off') {
        const step = e.shiftKey ? 10 : 3;
        let moved = false;

        if (key === 'H') {
          e.preventDefault();
          cursorPosRef.current.x = Math.max(0, cursorPosRef.current.x - step);
          moved = true;
        } else if (key === 'J') {
          e.preventDefault();
          cursorPosRef.current.y = Math.min(100, cursorPosRef.current.y + step);
          moved = true;
        } else if (key === 'K') {
          e.preventDefault();
          cursorPosRef.current.y = Math.max(0, cursorPosRef.current.y - step);
          moved = true;
        } else if (key === 'L') {
          e.preventDefault();
          cursorPosRef.current.x = Math.min(100, cursorPosRef.current.x + step);
          moved = true;
        } else if (key === ' ' || key === 'SPACE') {
          e.preventDefault();
          handleVimClick(cursorPosRef.current.x, cursorPosRef.current.y);
        }

        if (moved) {
          setShowCursor(true);
          updateCursorDOM();
          // Update ghost position if dragging
          if (dragState.phase === 'dragging') {
            setDragGhostPos({ x: cursorPosRef.current.x, y: cursorPosRef.current.y });
          }
        }
      }

      // Grid Mode keyboard handling
      if (mode === 'grid') {
        e.preventDefault();

        if (gridState.mode === 'selectingColumn') {
          const colIndex = COLUMN_KEYS.indexOf(key as typeof COLUMN_KEYS[number]);
          if (colIndex !== -1) {
            setGridState({ mode: 'selectingCell', column: colIndex });
          }
        } else if (gridState.mode === 'selectingCell') {
          const rowIndex = CELL_KEYS.indexOf(key as typeof CELL_KEYS[number]);
          if (rowIndex !== -1 && rowIndex < 6) {
            setGridState({ mode: 'cellSelected', column: gridState.column, row: rowIndex });
            // Handle click or drag
            setTimeout(() => {
              handleGridClick(gridState.column, rowIndex);
            }, 300);
          }
          // Backspace to go back
          if (e.key === 'Backspace') {
            setGridState({ mode: 'selectingColumn' });
          }
        } else if (gridState.mode === 'cellSelected') {
          // Space to confirm click
          if (key === ' ' || key === 'SPACE') {
            handleGridClick(gridState.column, gridState.row);
          }
        }
      }

      // Hint Mode keyboard handling
      if (mode === 'hint') {
        if (e.key === 'Backspace') {
          e.preventDefault();
          setTypedChars((prev) => prev.slice(0, -1));
          return;
        }

        if (/^[a-zA-Z]$/.test(e.key)) {
          e.preventDefault();
          setTypedChars((prev) => prev + key);
        }
      }
    },
    [isFocused, mode, gridState, dragState, updateCursorDOM]
  );

  // Handle vim cursor click/drag
  const handleVimClick = (x: number, y: number) => {
    if (dragState.phase === 'dragging') {
      // Complete drag - drop at current position
      completeDrag(x, y);
    } else {
      // Check if clicking on a draggable item
      const clickedItem = findItemAtPosition(x, y);
      if (clickedItem) {
        // Start dragging
        setDragState({
          phase: 'dragging',
          itemId: clickedItem.id,
          itemName: clickedItem.name,
          startPos: { x, y },
        });
        setDragGhostPos({ x, y });
      } else {
        // Regular click
        showClickFeedback(x, y);
      }
    }
  };

  // Handle grid click (used for both click and drag)
  const handleGridClick = (column: number, row: number) => {
    const x = ((column + 0.5) / 10) * 100;
    const y = ((row + 0.5) / 6) * 100;

    if (dragState.phase === 'dragging') {
      completeDrag(x, y);
    } else {
      const clickedItem = findItemAtPosition(x, y);
      if (clickedItem) {
        setDragState({
          phase: 'dragging',
          itemId: clickedItem.id,
          itemName: clickedItem.name,
          startPos: { x, y },
        });
        setDragGhostPos({ x, y });
        // Stay in grid mode for second selection
        setGridState({ mode: 'selectingColumn' });
      } else {
        showClickFeedback(x, y);
        setTimeout(() => setMode('off'), 500);
      }
    }
  };

  // Find which item is at a given percentage position
  const findItemAtPosition = (xPct: number, yPct: number): { id: string; name: string } | null => {
    if (!viewportRef.current) return null;
    const container = viewportRef.current;
    const rect = container.getBoundingClientRect();
    const x = rect.left + (xPct / 100) * rect.width;
    const y = rect.top + (yPct / 100) * rect.height;

    // Check draggable elements
    const draggables = container.querySelectorAll('[data-draggable="true"]');
    for (const el of draggables) {
      const elRect = el.getBoundingClientRect();
      if (x >= elRect.left && x <= elRect.right && y >= elRect.top && y <= elRect.bottom) {
        return {
          id: (el as HTMLElement).dataset.hintTarget || 'unknown',
          name: (el as HTMLElement).dataset.dragName || 'Item',
        };
      }
    }
    return null;
  };

  // Complete a drag operation
  const completeDrag = (dropX: number, dropY: number) => {
    // Check if dropping on drop zone
    const isInDropZone = checkDropZone(dropX, dropY);

    setClickFeedback({ x: dropX, y: dropY });

    if (isInDropZone) {
      // Success animation will show
      setHighlightedElement('drop-zone');
    }

    setTimeout(() => {
      setDragState(INITIAL_DRAG_STATE);
      setHighlightedElement(null);
      setClickFeedback(null);
      if (mode !== 'off') {
        setMode('off');
      }
    }, 600);
  };

  // Check if position is in drop zone
  const checkDropZone = (xPct: number, yPct: number): boolean => {
    if (!viewportRef.current) return false;
    const container = viewportRef.current;
    const rect = container.getBoundingClientRect();
    const x = rect.left + (xPct / 100) * rect.width;
    const y = rect.top + (yPct / 100) * rect.height;

    const dropZone = container.querySelector('[data-drop-zone="true"]');
    if (!dropZone) return false;

    const dzRect = dropZone.getBoundingClientRect();
    return x >= dzRect.left && x <= dzRect.right && y >= dzRect.top && y <= dzRect.bottom;
  };

  // Show click feedback animation
  const showClickFeedback = (x: number, y: number) => {
    setClickFeedback({ x, y });
    setTimeout(() => setClickFeedback(null), 500);
  };

  // Handle element click from MockDesktop
  const handleElementClick = (id: string) => {
    setHighlightedElement(id);
    setTimeout(() => setHighlightedElement(null), 300);
  };

  // Handle hint click - find element and show feedback
  const handleHintClick = (id: string) => {
    if (!viewportRef.current) return;

    const element = viewportRef.current.querySelector(`[data-hint-target="${id}"]`) as HTMLElement;
    if (element) {
      triggerHintClick(id, element);
    }
  };

  // Handle exact match from typing
  const handleExactMatch = useCallback((hint: HintLabel) => {
    // Check if this is a draggable element and we should start/complete drag
    if (hint.element.dataset.draggable === 'true' && dragState.phase === 'idle') {
      // Start drag
      if (!viewportRef.current) return;
      const containerRect = viewportRef.current.getBoundingClientRect();
      const rect = hint.element.getBoundingClientRect();
      const x = ((rect.left + rect.width / 2 - containerRect.left) / containerRect.width) * 100;
      const y = ((rect.top + rect.height / 2 - containerRect.top) / containerRect.height) * 100;

      setDragState({
        phase: 'dragging',
        itemId: hint.id,
        itemName: hint.element.dataset.dragName || 'Item',
        startPos: { x, y },
      });
      setDragGhostPos({ x, y });
      setTypedChars('');
      // Stay in hint mode for drop target selection
    } else if (hint.element.dataset.dropZone === 'true' && dragState.phase === 'dragging') {
      // Complete drag to drop zone
      if (!viewportRef.current) return;
      const containerRect = viewportRef.current.getBoundingClientRect();
      const rect = hint.element.getBoundingClientRect();
      const x = ((rect.left + rect.width / 2 - containerRect.left) / containerRect.width) * 100;
      const y = ((rect.top + rect.height / 2 - containerRect.top) / containerRect.height) * 100;

      completeDrag(x, y);
      setTypedChars('');
    } else {
      // Regular click
      triggerHintClick(hint.id, hint.element);
    }
  }, [dragState]);

  // Trigger click feedback for a hint
  const triggerHintClick = (id: string, element: HTMLElement) => {
    if (!viewportRef.current) return;

    const containerRect = viewportRef.current.getBoundingClientRect();
    const rect = element.getBoundingClientRect();
    const x = ((rect.left + rect.width / 2 - containerRect.left) / containerRect.width) * 100;
    const y = ((rect.top + rect.height / 2 - containerRect.top) / containerRect.height) * 100;

    setHighlightedElement(id);
    showClickFeedback(x, y);
    setTimeout(() => {
      setMode('off');
      setHighlightedElement(null);
      setTypedChars('');
    }, 400);
  };

  // Attach keyboard listener
  useEffect(() => {
    window.addEventListener('keydown', handleKeyDown);
    return () => window.removeEventListener('keydown', handleKeyDown);
  }, [handleKeyDown]);

  return (
    <div
      ref={containerRef}
      className={`sandbox-container ${isFocused ? 'focused' : ''}`}
      tabIndex={0}
      onFocus={() => setIsFocused(true)}
      onBlur={() => setIsFocused(false)}
      role="application"
      aria-label="Interactive demonstration of Mouseless keyboard navigation"
    >
      <SandboxController mode={mode} onModeChange={setMode} isFocused={isFocused} />

      <div className="sandbox-viewport" ref={viewportRef}>
        <MockDesktop
          onElementClick={handleElementClick}
          highlightedElement={highlightedElement}
          dragState={dragState}
        />

        {/* Grid Mode Overlay */}
        {mode === 'grid' && (
          <GridModeOverlay
            state={gridState}
            onCellClick={(col, row) => {
              setGridState({ mode: 'cellSelected', column: col, row });
              setTimeout(() => handleGridClick(col, row), 300);
            }}
          />
        )}

        {/* Hint Mode Overlay */}
        {mode === 'hint' && (
          <HintModeOverlay
            containerRef={viewportRef}
            typedChars={typedChars}
            onHintClick={handleHintClick}
            onExactMatch={handleExactMatch}
          />
        )}

        {/* Vim cursor - uses ref for smooth updates */}
        {showCursor && mode === 'off' && (
          <div
            ref={cursorRef}
            className="vim-cursor"
            style={{
              left: `${cursorPosRef.current.x}%`,
              top: `${cursorPosRef.current.y}%`,
            }}
          />
        )}

        {/* Drag ghost */}
        <AnimatePresence>
          {dragState.phase === 'dragging' && (
            <motion.div
              className="drag-ghost"
              initial={{ scale: 0.8, opacity: 0 }}
              animate={{
                scale: 1,
                opacity: 1,
                left: `${dragGhostPos.x}%`,
                top: `${dragGhostPos.y}%`,
              }}
              exit={{ scale: 0.5, opacity: 0 }}
              transition={{ type: 'spring', stiffness: 300, damping: 25 }}
            >
              <div className="drag-ghost-icon">
                <svg viewBox="0 0 24 24" fill="currentColor">
                  <path d="M3 7v10a2 2 0 002 2h14a2 2 0 002-2V9a2 2 0 00-2-2h-6l-2-2H5a2 2 0 00-2 2z"/>
                </svg>
              </div>
              <span className="drag-ghost-name">{dragState.itemName}</span>
            </motion.div>
          )}
        </AnimatePresence>

        {/* Drag status indicator */}
        <AnimatePresence>
          {dragState.phase === 'dragging' && (
            <motion.div
              className="drag-status"
              initial={{ y: 20, opacity: 0 }}
              animate={{ y: 0, opacity: 1 }}
              exit={{ y: 20, opacity: 0 }}
            >
              <span className="drag-status-icon">✋</span>
              <span>Dragging "{dragState.itemName}"</span>
              <span className="drag-status-hint">Select drop target</span>
            </motion.div>
          )}
        </AnimatePresence>

        {/* Click feedback animation */}
        {clickFeedback && (
          <motion.div
            className="click-feedback"
            initial={{ scale: 0, opacity: 1 }}
            animate={{ scale: 2, opacity: 0 }}
            transition={{ duration: 0.4 }}
            style={{
              left: `${clickFeedback.x}%`,
              top: `${clickFeedback.y}%`,
            }}
          />
        )}
      </div>

      {/* Instructions overlay when not focused */}
      {!isFocused && (
        <div className="focus-overlay" onClick={() => containerRef.current?.focus()}>
          <div className="focus-prompt">
            <svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2">
              <rect x="2" y="4" width="20" height="16" rx="2"/>
              <path d="M6 8h.01M10 8h.01M14 8h.01M18 8h.01M8 12h8M6 16h.01M10 16h.01M14 16h.01M18 16h.01"/>
            </svg>
            <span>Click to activate keyboard controls</span>
          </div>
        </div>
      )}

      <style>{`
        .sandbox-container {
          position: relative;
          border-radius: 8px;
          border: 2px solid transparent;
          overflow: hidden;
          outline: none;
          transition: border-color 0.2s ease;
        }

        .sandbox-container:focus,
        .sandbox-container.focused {
          border-color: var(--color-cyan);
        }

        .sandbox-viewport {
          position: relative;
        }

        .focus-overlay {
          position: absolute;
          inset: 0;
          display: flex;
          align-items: center;
          justify-content: center;
          background: rgba(0, 0, 0, 0.5);
          backdrop-filter: blur(4px);
          cursor: pointer;
          z-index: 200;
        }

        .focus-prompt {
          display: flex;
          align-items: center;
          gap: 0.75rem;
          padding: 1rem 1.5rem;
          background: rgba(255, 255, 255, 0.1);
          border: 1px solid rgba(255, 255, 255, 0.2);
          border-radius: 12px;
          color: white;
          font-size: 0.9375rem;
        }

        .focus-prompt svg {
          opacity: 0.8;
        }

        .vim-cursor {
          position: absolute;
          transform: translate(-50%, -50%);
          width: 20px;
          height: 20px;
          pointer-events: none;
          z-index: 150;
          transition: left 0.05s linear, top 0.05s linear;
        }

        .vim-cursor::before {
          content: '';
          position: absolute;
          top: 0;
          left: 50%;
          transform: translateX(-50%);
          width: 0;
          height: 0;
          border-left: 8px solid transparent;
          border-right: 8px solid transparent;
          border-top: 12px solid var(--color-cyan);
          filter: drop-shadow(0 2px 4px rgba(0, 255, 255, 0.5));
        }

        .vim-cursor::after {
          content: '';
          position: absolute;
          top: 10px;
          left: 50%;
          transform: translateX(-50%);
          width: 4px;
          height: 10px;
          background: var(--color-cyan);
          border-radius: 0 0 2px 2px;
          filter: drop-shadow(0 2px 4px rgba(0, 255, 255, 0.5));
        }

        .click-feedback {
          position: absolute;
          transform: translate(-50%, -50%);
          width: 24px;
          height: 24px;
          border: 2px solid var(--color-cyan);
          border-radius: 50%;
          pointer-events: none;
          z-index: 150;
        }

        .drag-ghost {
          position: absolute;
          transform: translate(-50%, -50%);
          display: flex;
          flex-direction: column;
          align-items: center;
          gap: 0.25rem;
          padding: 0.5rem;
          background: rgba(0, 0, 0, 0.8);
          border: 2px solid var(--color-cyan);
          border-radius: 8px;
          pointer-events: none;
          z-index: 160;
          box-shadow: 0 8px 32px rgba(0, 255, 255, 0.3);
        }

        .drag-ghost-icon {
          width: 32px;
          height: 32px;
          color: #6eb5ff;
        }

        .drag-ghost-icon svg {
          width: 100%;
          height: 100%;
        }

        .drag-ghost-name {
          font-size: 0.625rem;
          color: white;
          white-space: nowrap;
        }

        .drag-status {
          position: absolute;
          bottom: 1rem;
          left: 50%;
          transform: translateX(-50%);
          display: flex;
          align-items: center;
          gap: 0.5rem;
          padding: 0.5rem 1rem;
          background: rgba(0, 0, 0, 0.9);
          border: 1px solid var(--color-cyan);
          border-radius: 8px;
          font-size: 0.75rem;
          color: white;
          z-index: 170;
        }

        .drag-status-icon {
          font-size: 1rem;
        }

        .drag-status-hint {
          color: rgba(255, 255, 255, 0.5);
          margin-left: 0.5rem;
        }
      `}</style>
    </div>
  );
}
