import { useState, useEffect } from 'react';
import { motion, AnimatePresence } from 'framer-motion';
import { generateHintLabels } from '../../lib/hints';

export interface HintLabel {
  id: string;
  label: string;
  element: HTMLElement;
  rect: { x: number; y: number };
}

interface HintModeOverlayProps {
  containerRef: React.RefObject<HTMLElement | null>;
  typedChars: string;
  onHintClick?: (id: string) => void;
  onExactMatch?: (hint: HintLabel) => void;
}

export default function HintModeOverlay({ containerRef, typedChars, onHintClick, onExactMatch }: HintModeOverlayProps) {
  const [hints, setHints] = useState<HintLabel[]>([]);

  // Scan for hint targets when mounted
  useEffect(() => {
    if (!containerRef.current) return;

    const container = containerRef.current;
    const containerRect = container.getBoundingClientRect();

    // Find all elements with data-hint-target
    const targets = container.querySelectorAll<HTMLElement>('[data-hint-target]');
    const labels = generateHintLabels(targets.length);

    const newHints: HintLabel[] = Array.from(targets).map((element, index) => {
      const rect = element.getBoundingClientRect();
      // Calculate position relative to container as percentage
      const x = ((rect.left + rect.width / 2 - containerRect.left) / containerRect.width) * 100;
      const y = ((rect.top + rect.height / 2 - containerRect.top) / containerRect.height) * 100;

      return {
        id: element.dataset.hintTarget || `hint-${index}`,
        label: labels[index],
        element,
        rect: { x, y },
      };
    });

    setHints(newHints);
  }, [containerRef]);

  // Check for exact match when typedChars changes
  useEffect(() => {
    if (typedChars.length === 0) return;

    const exactMatch = hints.find(
      (h) => h.label.toUpperCase() === typedChars.toUpperCase()
    );

    if (exactMatch && onExactMatch) {
      onExactMatch(exactMatch);
    }
  }, [typedChars, hints, onExactMatch]);

  // Filter hints based on typed characters
  const matchingHints = hints.filter((hint) =>
    hint.label.toLowerCase().startsWith(typedChars.toLowerCase())
  );

  return (
    <div className="hint-overlay">
      <AnimatePresence>
        {matchingHints.map((hint, index) => {
          const isExactMatch = hint.label.toLowerCase() === typedChars.toLowerCase();
          const matchedPart = typedChars.toUpperCase();
          const remainingPart = hint.label.slice(typedChars.length).toUpperCase();

          return (
            <motion.button
              key={hint.id}
              className={`hint-label ${isExactMatch ? 'exact-match' : ''}`}
              initial={{ scale: 0.8, opacity: 0 }}
              animate={{ scale: 1, opacity: 1 }}
              exit={{ scale: 0.8, opacity: 0 }}
              transition={{ duration: 0.15, delay: index * 0.01 }}
              onClick={() => onHintClick?.(hint.id)}
              style={{
                left: `${hint.rect.x}%`,
                top: `${hint.rect.y}%`,
              }}
            >
              {typedChars.length > 0 && (
                <span className="matched">{matchedPart}</span>
              )}
              <span className="remaining">{typedChars.length > 0 ? remainingPart : hint.label}</span>
            </motion.button>
          );
        })}
      </AnimatePresence>

      {/* Input indicator */}
      {typedChars.length > 0 && (
        <motion.div
          className="input-indicator"
          initial={{ y: 10, opacity: 0 }}
          animate={{ y: 0, opacity: 1 }}
        >
          <span className="input-label">Typed:</span>
          <span className="input-value">{typedChars.toUpperCase()}</span>
        </motion.div>
      )}

      <style>{`
        .hint-overlay {
          position: absolute;
          inset: 0;
          pointer-events: none;
          z-index: 100;
        }

        .hint-label {
          position: absolute;
          transform: translate(-50%, -50%);
          display: inline-flex;
          align-items: center;
          padding: 0.125rem 0.375rem;
          background: var(--color-orange);
          border: none;
          border-radius: 3px;
          font-family: var(--font-mono);
          font-size: 0.6875rem;
          font-weight: 700;
          color: white;
          text-transform: uppercase;
          box-shadow: 0 2px 8px rgba(0, 0, 0, 0.4);
          cursor: pointer;
          pointer-events: auto;
          transition: transform 0.1s ease, background 0.1s ease;
        }

        .hint-label:hover {
          transform: translate(-50%, -50%) scale(1.1);
        }

        .hint-label.exact-match {
          background: var(--color-cyan);
          animation: hint-pulse 0.3s ease;
        }

        .hint-label .matched {
          color: rgba(255, 255, 255, 0.5);
        }

        .hint-label .remaining {
          color: white;
        }

        .input-indicator {
          position: absolute;
          bottom: 1rem;
          left: 50%;
          transform: translateX(-50%);
          display: flex;
          align-items: center;
          gap: 0.5rem;
          padding: 0.5rem 1rem;
          background: rgba(0, 0, 0, 0.8);
          backdrop-filter: blur(8px);
          border-radius: 8px;
          border: 1px solid rgba(255, 255, 255, 0.1);
        }

        .input-label {
          font-size: 0.75rem;
          color: rgba(255, 255, 255, 0.6);
        }

        .input-value {
          font-family: var(--font-mono);
          font-size: 0.875rem;
          font-weight: 600;
          color: var(--color-cyan);
        }

        @keyframes hint-pulse {
          0% { transform: translate(-50%, -50%) scale(1); }
          50% { transform: translate(-50%, -50%) scale(1.2); }
          100% { transform: translate(-50%, -50%) scale(1); }
        }
      `}</style>
    </div>
  );
}
