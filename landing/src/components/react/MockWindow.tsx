import type { ReactNode } from 'react';

interface MockWindowProps {
  title: string;
  children: ReactNode;
}

export default function MockWindow({ title, children }: MockWindowProps) {
  return (
    <div className="mock-window">
      <div className="window-titlebar">
        <div className="window-buttons">
          <span className="window-button close" />
          <span className="window-button minimize" />
          <span className="window-button maximize" />
        </div>
        <span className="window-title">{title}</span>
        <div className="window-buttons-spacer" />
      </div>
      <div className="window-content">
        {children}
      </div>

      <style>{`
        .mock-window {
          background: rgba(30, 30, 36, 0.95);
          border-radius: 10px;
          border: 1px solid rgba(255, 255, 255, 0.1);
          box-shadow: 0 20px 60px rgba(0, 0, 0, 0.5);
          overflow: hidden;
          display: flex;
          flex-direction: column;
        }

        .window-titlebar {
          display: flex;
          align-items: center;
          justify-content: space-between;
          padding: 0.75rem 1rem;
          background: rgba(40, 40, 48, 0.9);
          border-bottom: 1px solid rgba(255, 255, 255, 0.05);
        }

        .window-buttons {
          display: flex;
          gap: 8px;
        }

        .window-buttons-spacer {
          width: 52px;
        }

        .window-button {
          width: 12px;
          height: 12px;
          border-radius: 50%;
        }

        .window-button.close {
          background: #ff5f57;
        }

        .window-button.minimize {
          background: #febc2e;
        }

        .window-button.maximize {
          background: #28c840;
        }

        .window-title {
          font-size: 0.8125rem;
          color: rgba(255, 255, 255, 0.7);
          font-weight: 500;
        }

        .window-content {
          flex: 1;
          padding: 1rem;
          min-height: 200px;
        }
      `}</style>
    </div>
  );
}
