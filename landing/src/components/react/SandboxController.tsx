import { motion } from 'framer-motion';

export type DemoMode = 'off' | 'grid' | 'hint';

interface SandboxControllerProps {
  mode: DemoMode;
  onModeChange: (mode: DemoMode) => void;
  isFocused: boolean;
}

const modes: { id: DemoMode; label: string; key: string }[] = [
  { id: 'off', label: 'Off', key: 'Esc' },
  { id: 'grid', label: 'Grid Mode', key: 'G' },
  { id: 'hint', label: 'Hint Mode', key: 'F' },
];

export default function SandboxController({ mode, onModeChange, isFocused }: SandboxControllerProps) {
  return (
    <div className="controller">
      <div className="controller-tabs">
        {modes.map((m) => (
          <button
            key={m.id}
            className={`controller-tab ${mode === m.id ? 'active' : ''}`}
            onClick={() => onModeChange(m.id)}
          >
            <span className="tab-label">{m.label}</span>
            <kbd className="tab-key">{m.key}</kbd>
            {mode === m.id && (
              <motion.div
                className="tab-indicator"
                layoutId="tab-indicator"
                transition={{ type: 'spring', stiffness: 500, damping: 30 }}
              />
            )}
          </button>
        ))}
      </div>

      <div className={`focus-indicator ${isFocused ? 'focused' : ''}`}>
        {isFocused ? (
          <>
            <span className="focus-dot" />
            <span>Keyboard active</span>
          </>
        ) : (
          <span>Click to enable keyboard</span>
        )}
      </div>

      <style>{`
        .controller {
          display: flex;
          align-items: center;
          justify-content: space-between;
          padding: 0.75rem 1rem;
          background: rgba(20, 20, 26, 0.9);
          backdrop-filter: blur(12px);
          border-bottom: 1px solid rgba(255, 255, 255, 0.1);
          border-radius: 8px 8px 0 0;
        }

        .controller-tabs {
          display: flex;
          gap: 0.25rem;
          padding: 0.25rem;
          background: rgba(255, 255, 255, 0.05);
          border-radius: 8px;
        }

        .controller-tab {
          position: relative;
          display: flex;
          align-items: center;
          gap: 0.5rem;
          padding: 0.5rem 0.75rem;
          background: transparent;
          border: none;
          border-radius: 6px;
          color: rgba(255, 255, 255, 0.6);
          font-size: 0.8125rem;
          font-weight: 500;
          cursor: pointer;
          transition: color 0.15s ease;
        }

        .controller-tab:hover {
          color: rgba(255, 255, 255, 0.9);
        }

        .controller-tab.active {
          color: white;
        }

        .tab-indicator {
          position: absolute;
          inset: 0;
          background: rgba(255, 255, 255, 0.1);
          border-radius: 6px;
          z-index: -1;
        }

        .tab-key {
          padding: 0.125rem 0.375rem;
          background: rgba(0, 0, 0, 0.3);
          border: 1px solid rgba(255, 255, 255, 0.1);
          border-radius: 4px;
          font-family: var(--font-mono);
          font-size: 0.625rem;
          font-weight: 600;
          color: rgba(255, 255, 255, 0.5);
        }

        .controller-tab.active .tab-key {
          color: var(--color-cyan);
          border-color: rgba(0, 255, 255, 0.3);
        }

        .focus-indicator {
          display: flex;
          align-items: center;
          gap: 0.5rem;
          font-size: 0.75rem;
          color: rgba(255, 255, 255, 0.4);
        }

        .focus-indicator.focused {
          color: var(--color-cyan);
        }

        .focus-dot {
          width: 6px;
          height: 6px;
          background: var(--color-cyan);
          border-radius: 50%;
          animation: pulse-dot 1.5s ease-in-out infinite;
        }

        @keyframes pulse-dot {
          0%, 100% { opacity: 1; }
          50% { opacity: 0.5; }
        }
      `}</style>
    </div>
  );
}
