import { useState, useEffect, useCallback } from 'react';
import { motion, AnimatePresence } from 'framer-motion';
import { generateHintLabels } from '../../lib/hints';

interface HintElement {
  element: HTMLElement;
  label: string;
  rect: DOMRect;
}

export default function PageHintMode() {
  const [isActive, setIsActive] = useState(false);
  const [hints, setHints] = useState<HintElement[]>([]);
  const [typedChars, setTypedChars] = useState('');
  const [clickFeedback, setClickFeedback] = useState<{ x: number; y: number } | null>(null);

  // Scan for clickable elements
  const scanElements = useCallback(() => {
    const selectors = 'a[href], button, [role="button"], input[type="submit"], [onclick], [data-hint-target]';
    const elements = Array.from(document.querySelectorAll<HTMLElement>(selectors));

    // Filter visible elements only
    const visibleElements = elements.filter((el) => {
      const rect = el.getBoundingClientRect();
      const style = window.getComputedStyle(el);
      return (
        rect.width > 0 &&
        rect.height > 0 &&
        style.visibility !== 'hidden' &&
        style.display !== 'none' &&
        style.opacity !== '0' &&
        rect.top < window.innerHeight &&
        rect.bottom > 0 &&
        rect.left < window.innerWidth &&
        rect.right > 0
      );
    });

    const labels = generateHintLabels(visibleElements.length);

    return visibleElements.map((element, index) => ({
      element,
      label: labels[index],
      rect: element.getBoundingClientRect(),
    }));
  }, []);

  // Toggle hint mode with 'F' key
  useEffect(() => {
    const handleKeyDown = (e: KeyboardEvent) => {
      // Don't activate in inputs
      const target = e.target as HTMLElement;
      if (target.tagName === 'INPUT' || target.tagName === 'TEXTAREA' || target.isContentEditable) {
        return;
      }

      // Don't activate if sandbox is focused
      const sandbox = document.querySelector('.sandbox-container');
      if (sandbox?.contains(target) || sandbox === target) {
        return;
      }

      const key = e.key.toUpperCase();

      // Toggle with F key
      if (key === 'F' && !isActive) {
        e.preventDefault();
        setHints(scanElements());
        setIsActive(true);
        setTypedChars('');
        return;
      }

      // Cancel with Escape
      if (key === 'ESCAPE' && isActive) {
        e.preventDefault();
        setIsActive(false);
        setTypedChars('');
        return;
      }

      // Type to filter
      if (isActive) {
        if (e.key === 'Backspace') {
          e.preventDefault();
          setTypedChars((prev) => prev.slice(0, -1));
          return;
        }

        if (/^[a-zA-Z]$/.test(e.key)) {
          e.preventDefault();
          const newTyped = typedChars + key;
          setTypedChars(newTyped);

          // Check for exact match
          const matchingHint = hints.find(
            (h) => h.label.toUpperCase() === newTyped.toUpperCase()
          );

          if (matchingHint) {
            // Show click feedback
            const rect = matchingHint.rect;
            const x = rect.left + rect.width / 2;
            const y = rect.top + rect.height / 2;
            setClickFeedback({ x, y });

            // Execute the click
            setTimeout(() => {
              matchingHint.element.click();
              setIsActive(false);
              setTypedChars('');
              setClickFeedback(null);
            }, 150);
          }
        }
      }
    };

    window.addEventListener('keydown', handleKeyDown);
    return () => window.removeEventListener('keydown', handleKeyDown);
  }, [isActive, hints, typedChars, scanElements]);

  // Update hint positions on scroll/resize
  useEffect(() => {
    if (!isActive) return;

    const updatePositions = () => {
      setHints(scanElements());
    };

    window.addEventListener('scroll', updatePositions);
    window.addEventListener('resize', updatePositions);

    return () => {
      window.removeEventListener('scroll', updatePositions);
      window.removeEventListener('resize', updatePositions);
    };
  }, [isActive, scanElements]);

  // Filter hints based on typed characters
  const matchingHints = hints.filter((hint) =>
    hint.label.toLowerCase().startsWith(typedChars.toLowerCase())
  );

  if (!isActive) return null;

  return (
    <div className="page-hint-overlay">
      <AnimatePresence>
        {matchingHints.map((hint) => {
          const isExactMatch = hint.label.toLowerCase() === typedChars.toLowerCase();
          const matchedPart = typedChars.toUpperCase();
          const remainingPart = hint.label.slice(typedChars.length).toUpperCase();

          return (
            <motion.button
              key={hint.label}
              className={`page-hint-label ${isExactMatch ? 'exact-match' : ''}`}
              initial={{ scale: 0.8, opacity: 0 }}
              animate={{ scale: 1, opacity: 1 }}
              exit={{ scale: 0.8, opacity: 0 }}
              transition={{ duration: 0.1 }}
              onClick={() => {
                hint.element.click();
                setIsActive(false);
                setTypedChars('');
              }}
              style={{
                left: hint.rect.left + hint.rect.width / 2,
                top: hint.rect.top + hint.rect.height / 2,
              }}
            >
              {typedChars.length > 0 && (
                <span className="matched">{matchedPart}</span>
              )}
              <span className="remaining">
                {typedChars.length > 0 ? remainingPart : hint.label}
              </span>
            </motion.button>
          );
        })}
      </AnimatePresence>

      {/* Input indicator */}
      <motion.div
        className="page-hint-status"
        initial={{ y: 20, opacity: 0 }}
        animate={{ y: 0, opacity: 1 }}
      >
        <div className="status-content">
          <span className="status-label">Hint Mode</span>
          {typedChars && (
            <span className="status-typed">{typedChars.toUpperCase()}</span>
          )}
          <span className="status-hint">
            Type label to click • <kbd>Esc</kbd> to cancel
          </span>
        </div>
      </motion.div>

      {/* Click feedback */}
      {clickFeedback && (
        <motion.div
          className="page-click-feedback"
          initial={{ scale: 0, opacity: 1 }}
          animate={{ scale: 2, opacity: 0 }}
          transition={{ duration: 0.3 }}
          style={{
            left: clickFeedback.x,
            top: clickFeedback.y,
          }}
        />
      )}

      <style>{`
        .page-hint-overlay {
          position: fixed;
          inset: 0;
          z-index: 10000;
          pointer-events: none;
        }

        .page-hint-label {
          position: fixed;
          transform: translate(-50%, -50%);
          display: inline-flex;
          align-items: center;
          padding: 0.25rem 0.5rem;
          background: var(--color-orange);
          border: none;
          border-radius: 4px;
          font-family: var(--font-mono);
          font-size: 0.75rem;
          font-weight: 700;
          color: white;
          text-transform: uppercase;
          box-shadow: 0 2px 8px rgba(0, 0, 0, 0.4), 0 0 0 2px rgba(255, 140, 0, 0.3);
          cursor: pointer;
          pointer-events: auto;
          transition: transform 0.1s ease, background 0.1s ease;
        }

        .page-hint-label:hover {
          transform: translate(-50%, -50%) scale(1.1);
        }

        .page-hint-label.exact-match {
          background: var(--color-cyan);
          box-shadow: 0 2px 8px rgba(0, 0, 0, 0.4), 0 0 0 2px rgba(0, 255, 255, 0.3);
        }

        .page-hint-label .matched {
          color: rgba(255, 255, 255, 0.4);
        }

        .page-hint-label .remaining {
          color: white;
        }

        .page-hint-status {
          position: fixed;
          bottom: 2rem;
          left: 50%;
          transform: translateX(-50%);
          pointer-events: none;
        }

        .status-content {
          display: flex;
          align-items: center;
          gap: 1rem;
          padding: 0.75rem 1.25rem;
          background: rgba(20, 20, 26, 0.95);
          backdrop-filter: blur(12px);
          border-radius: 12px;
          border: 1px solid rgba(255, 255, 255, 0.1);
          box-shadow: 0 8px 32px rgba(0, 0, 0, 0.4);
        }

        .status-label {
          font-weight: 600;
          color: var(--color-orange);
        }

        .status-typed {
          padding: 0.25rem 0.5rem;
          background: rgba(255, 140, 0, 0.2);
          border-radius: 4px;
          font-family: var(--font-mono);
          font-weight: 600;
          color: var(--color-orange);
        }

        .status-hint {
          font-size: 0.8125rem;
          color: rgba(255, 255, 255, 0.5);
        }

        .status-hint kbd {
          padding: 0.125rem 0.375rem;
          background: rgba(255, 255, 255, 0.1);
          border-radius: 3px;
          font-family: var(--font-mono);
          font-size: 0.6875rem;
        }

        .page-click-feedback {
          position: fixed;
          transform: translate(-50%, -50%);
          width: 24px;
          height: 24px;
          border: 2px solid var(--color-cyan);
          border-radius: 50%;
          pointer-events: none;
        }
      `}</style>
    </div>
  );
}
