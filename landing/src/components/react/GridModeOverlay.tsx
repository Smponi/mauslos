import { motion, AnimatePresence } from 'framer-motion';
import { columnColors, columnColorsGlass } from '../../lib/colors';
import { COLUMN_KEYS, GRID_COLUMNS, GRID_ROWS, CELL_KEYS } from '../../lib/constants';

export type GridState =
  | { mode: 'selectingColumn' }
  | { mode: 'selectingCell'; column: number }
  | { mode: 'cellSelected'; column: number; row: number };

interface GridModeOverlayProps {
  state: GridState;
  onCellClick?: (column: number, row: number) => void;
}

export default function GridModeOverlay({ state, onCellClick }: GridModeOverlayProps) {
  const cellsPerColumn = GRID_ROWS;

  return (
    <div className="grid-overlay">
      <AnimatePresence>
        {/* Column overlays */}
        {Array.from({ length: GRID_COLUMNS }).map((_, colIndex) => {
          const isSelected = state.mode !== 'selectingColumn' && state.column === colIndex;
          const columnKey = COLUMN_KEYS[colIndex];

          return (
            <motion.div
              key={`col-${colIndex}`}
              className={`grid-column ${isSelected ? 'selected' : ''}`}
              initial={{ opacity: 0 }}
              animate={{ opacity: 1 }}
              exit={{ opacity: 0 }}
              transition={{ duration: 0.15 }}
              style={{
                '--column-color': columnColors[colIndex],
                '--column-color-glass': columnColorsGlass[colIndex],
                left: `${(colIndex / GRID_COLUMNS) * 100}%`,
                width: `${100 / GRID_COLUMNS}%`,
              } as React.CSSProperties}
            >
              {/* Column label (only show in selectingColumn mode) */}
              {state.mode === 'selectingColumn' && (
                <motion.div
                  className="column-label"
                  initial={{ scale: 0.8, opacity: 0 }}
                  animate={{ scale: 1, opacity: 1 }}
                  transition={{ delay: colIndex * 0.02 }}
                >
                  {columnKey}
                </motion.div>
              )}

              {/* Cells within column (show when column selected) */}
              {isSelected && (
                <div className="cells-container">
                  {Array.from({ length: cellsPerColumn }).map((_, rowIndex) => {
                    const cellKey = CELL_KEYS[rowIndex];
                    const isCellSelected = state.mode === 'cellSelected' && state.row === rowIndex;

                    return (
                      <motion.button
                        key={`cell-${colIndex}-${rowIndex}`}
                        className={`grid-cell ${isCellSelected ? 'selected' : ''}`}
                        initial={{ scale: 0.9, opacity: 0 }}
                        animate={{ scale: 1, opacity: 1 }}
                        transition={{ delay: rowIndex * 0.02 }}
                        onClick={() => onCellClick?.(colIndex, rowIndex)}
                        style={{
                          height: `${100 / cellsPerColumn}%`,
                        }}
                      >
                        <span className="cell-label">{cellKey}</span>
                      </motion.button>
                    );
                  })}
                </div>
              )}
            </motion.div>
          );
        })}

        {/* Cursor indicator when cell selected */}
        {state.mode === 'cellSelected' && (
          <motion.div
            className="cursor-indicator"
            initial={{ scale: 0, opacity: 0 }}
            animate={{ scale: 1, opacity: 1 }}
            style={{
              left: `${((state.column + 0.5) / GRID_COLUMNS) * 100}%`,
              top: `${((state.row + 0.5) / GRID_ROWS) * 100}%`,
            }}
          >
            <div className="cursor-ring" />
            <div className="cursor-dot" />
          </motion.div>
        )}
      </AnimatePresence>

      <style>{`
        .grid-overlay {
          position: absolute;
          inset: 0;
          pointer-events: none;
          z-index: 100;
        }

        .grid-column {
          position: absolute;
          top: 0;
          bottom: 0;
          display: flex;
          flex-direction: column;
          align-items: center;
          justify-content: center;
          border-left: 1px solid var(--column-color-glass);
          border-right: 1px solid var(--column-color-glass);
          background: var(--column-color-glass);
          transition: background 0.2s ease;
        }

        .grid-column.selected {
          background: linear-gradient(
            180deg,
            color-mix(in srgb, var(--column-color) 25%, transparent) 0%,
            color-mix(in srgb, var(--column-color) 15%, transparent) 100%
          );
          border-color: color-mix(in srgb, var(--column-color) 40%, transparent);
        }

        .column-label {
          padding: 0.5rem 0.75rem;
          background: rgba(0, 0, 0, 0.6);
          backdrop-filter: blur(8px);
          border-radius: 6px;
          font-family: var(--font-mono);
          font-size: 1.25rem;
          font-weight: 600;
          color: var(--column-color);
          text-shadow: 0 0 10px var(--column-color);
        }

        .cells-container {
          position: absolute;
          inset: 0;
          display: flex;
          flex-direction: column;
          pointer-events: auto;
        }

        .grid-cell {
          flex: 1;
          display: flex;
          align-items: center;
          justify-content: center;
          background: transparent;
          border: none;
          border-bottom: 1px solid rgba(255, 255, 255, 0.1);
          cursor: pointer;
          transition: background 0.1s ease;
        }

        .grid-cell:hover {
          background: rgba(255, 255, 255, 0.1);
        }

        .grid-cell.selected {
          background: rgba(0, 255, 255, 0.2);
        }

        .cell-label {
          padding: 0.25rem 0.5rem;
          background: rgba(0, 0, 0, 0.5);
          backdrop-filter: blur(4px);
          border-radius: 4px;
          font-family: var(--font-mono);
          font-size: 0.75rem;
          font-weight: 600;
          color: white;
        }

        .cursor-indicator {
          position: absolute;
          transform: translate(-50%, -50%);
          pointer-events: none;
        }

        .cursor-ring {
          width: 32px;
          height: 32px;
          border: 2px solid var(--color-cyan);
          border-radius: 50%;
          animation: pulse 1s ease-in-out infinite;
        }

        .cursor-dot {
          position: absolute;
          top: 50%;
          left: 50%;
          transform: translate(-50%, -50%);
          width: 8px;
          height: 8px;
          background: var(--color-cyan);
          border-radius: 50%;
        }

        @keyframes pulse {
          0%, 100% { transform: scale(1); opacity: 1; }
          50% { transform: scale(1.2); opacity: 0.7; }
        }
      `}</style>
    </div>
  );
}
