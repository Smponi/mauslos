import MockWindow from './MockWindow';
import { type DragState } from '../../lib/types';

type IconType = 'folder' | 'file' | 'app' | 'image';

interface DesktopIcon {
  id: string;
  name: string;
  icon: IconType;
  draggable?: boolean;
}

const DESKTOP_ICONS: DesktopIcon[] = [
  { id: 'documents', name: 'Documents', icon: 'folder', draggable: true },
  { id: 'downloads', name: 'Downloads', icon: 'folder', draggable: true },
  { id: 'notes', name: 'Notes.txt', icon: 'file', draggable: true },
  { id: 'settings', name: 'Settings', icon: 'app' },
  { id: 'photo', name: 'Photo.jpg', icon: 'image', draggable: true },
  { id: 'projects', name: 'Projects', icon: 'folder', draggable: true },
];

const DOCK_APPS = [
  { id: 'finder', name: 'Finder' },
  { id: 'safari', name: 'Safari' },
  { id: 'terminal', name: 'Terminal' },
  { id: 'code', name: 'Code' },
  { id: 'trash', name: 'Trash', isDropZone: true },
];

// Icon SVG paths by type - avoids repeated conditionals in render
const ICON_PATHS: Record<IconType, React.ReactNode> = {
  folder: <path d="M3 7v10a2 2 0 002 2h14a2 2 0 002-2V9a2 2 0 00-2-2h-6l-2-2H5a2 2 0 00-2 2z" />,
  file: <path d="M14 2H6a2 2 0 00-2 2v16a2 2 0 002 2h12a2 2 0 002-2V8l-6-6z" />,
  app: <rect x="3" y="3" width="18" height="18" rx="4" />,
  image: (
    <>
      <rect x="3" y="3" width="18" height="18" rx="2" />
      <circle cx="8.5" cy="8.5" r="1.5" fill="#1e1e24" />
      <path d="M21 15l-5-5L5 21" stroke="#1e1e24" strokeWidth="2" />
    </>
  ),
};

function IconGraphic({ type }: { type: IconType }): JSX.Element {
  return (
    <div className="icon-graphic" data-type={type}>
      <svg viewBox="0 0 24 24" fill="currentColor">
        {ICON_PATHS[type]}
      </svg>
    </div>
  );
}

const TRASH_ICON_PATH = "M19 7l-.867 12.142A2 2 0 0116.138 21H7.862a2 2 0 01-1.995-1.858L5 7m5 4v6m4-6v6m1-10V4a1 1 0 00-1-1h-4a1 1 0 00-1 1v3M4 7h16";

function TrashIcon(): JSX.Element {
  return (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.5">
      <path d={TRASH_ICON_PATH} strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  );
}

interface MockDesktopProps {
  onElementClick?: (id: string) => void;
  highlightedElement?: string | null;
  dragState?: DragState;
}

export default function MockDesktop({ onElementClick, highlightedElement, dragState }: MockDesktopProps) {
  const handleClick = (id: string) => {
    onElementClick?.(id);
  };

  const isDragging = dragState?.phase === 'dragging';

  return (
    <div className="mock-desktop">
      {/* Desktop background pattern */}
      <div className="desktop-bg" />

      {/* Finder Window */}
      <div className="finder-wrapper">
        <MockWindow title="Finder">
          <div className="finder-grid">
            {DESKTOP_ICONS.map((icon) => {
              const isBeingDragged = isDragging && dragState?.itemId === icon.id;
              return (
                <button
                  key={icon.id}
                  className={`finder-icon ${highlightedElement === icon.id ? 'highlighted' : ''} ${isBeingDragged ? 'being-dragged' : ''}`}
                  onClick={() => handleClick(icon.id)}
                  data-hint-target={icon.id}
                  data-draggable={icon.draggable ? 'true' : undefined}
                  data-drag-name={icon.name}
                >
                  <IconGraphic type={icon.icon} />
                  <span className="icon-name">{icon.name}</span>
                </button>
              );
            })}
          </div>
        </MockWindow>
      </div>

      {/* Drop Zone indicator */}
      <div
        className={`drop-zone ${isDragging ? 'active' : ''} ${highlightedElement === 'drop-zone' ? 'highlighted' : ''}`}
        data-hint-target="drop-zone"
        data-drop-zone="true"
      >
        <div className="drop-zone-inner">
          <TrashIcon />
          <span>Drop here</span>
        </div>
      </div>

      {/* Dock */}
      <div className="dock">
        <div className="dock-container">
          {DOCK_APPS.map((app) => (
            <button
              key={app.id}
              className={`dock-icon ${highlightedElement === `dock-${app.id}` ? 'highlighted' : ''} ${app.isDropZone && isDragging ? 'drop-target' : ''}`}
              onClick={() => handleClick(`dock-${app.id}`)}
              data-hint-target={`dock-${app.id}`}
              data-drop-zone={app.isDropZone ? 'true' : undefined}
              title={app.name}
            >
              <div className={`dock-icon-inner ${app.isDropZone ? 'trash-icon' : ''}`}>
                {app.isDropZone && <TrashIcon />}
              </div>
            </button>
          ))}
        </div>
      </div>

      <style>{`
        .mock-desktop {
          position: relative;
          width: 100%;
          aspect-ratio: 16 / 10;
          background: linear-gradient(135deg, #1a1a2e 0%, #16213e 50%, #0f0f23 100%);
          border-radius: 8px;
          overflow: hidden;
        }

        .desktop-bg {
          position: absolute;
          inset: 0;
          background-image:
            radial-gradient(circle at 20% 80%, rgba(0, 255, 255, 0.05) 0%, transparent 40%),
            radial-gradient(circle at 80% 20%, rgba(255, 140, 0, 0.05) 0%, transparent 40%);
        }

        .finder-wrapper {
          position: absolute;
          top: 2rem;
          left: 50%;
          transform: translateX(-50%);
          width: min(90%, 400px);
        }

        .finder-grid {
          display: grid;
          grid-template-columns: repeat(3, 1fr);
          gap: 1rem;
        }

        .finder-icon {
          display: flex;
          flex-direction: column;
          align-items: center;
          gap: 0.375rem;
          padding: 0.75rem 0.5rem;
          background: transparent;
          border: 2px solid transparent;
          border-radius: 8px;
          cursor: pointer;
          transition: all 0.15s ease;
        }

        .finder-icon:hover {
          background: rgba(255, 255, 255, 0.05);
        }

        .finder-icon.highlighted {
          background: rgba(0, 255, 255, 0.15);
          border-color: rgba(0, 255, 255, 0.5);
        }

        .finder-icon.being-dragged {
          opacity: 0.4;
          transform: scale(0.95);
        }

        .icon-graphic {
          width: 40px;
          height: 40px;
          color: #6eb5ff;
        }

        .icon-graphic[data-type="folder"] {
          color: #6eb5ff;
        }

        .icon-graphic[data-type="file"] {
          color: #a0a0a0;
        }

        .icon-graphic[data-type="app"] {
          color: #9b7dff;
        }

        .icon-graphic[data-type="image"] {
          color: #7dffb3;
        }

        .icon-graphic svg {
          width: 100%;
          height: 100%;
        }

        .icon-name {
          font-size: 0.6875rem;
          color: rgba(255, 255, 255, 0.9);
          text-align: center;
          max-width: 80px;
          overflow: hidden;
          text-overflow: ellipsis;
          white-space: nowrap;
        }

        /* Drop Zone */
        .drop-zone {
          position: absolute;
          top: 2rem;
          right: 1rem;
          width: 80px;
          height: 80px;
          border: 2px dashed rgba(255, 255, 255, 0.2);
          border-radius: 12px;
          display: flex;
          align-items: center;
          justify-content: center;
          opacity: 0.5;
          transition: all 0.2s ease;
        }

        .drop-zone.active {
          border-color: var(--color-cyan);
          opacity: 1;
          animation: drop-zone-pulse 1.5s ease infinite;
        }

        .drop-zone.highlighted {
          background: rgba(0, 255, 255, 0.2);
          border-color: var(--color-cyan);
          border-style: solid;
        }

        .drop-zone-inner {
          display: flex;
          flex-direction: column;
          align-items: center;
          gap: 0.25rem;
          color: rgba(255, 255, 255, 0.6);
        }

        .drop-zone.active .drop-zone-inner {
          color: var(--color-cyan);
        }

        .drop-zone-inner svg {
          width: 28px;
          height: 28px;
        }

        .drop-zone-inner span {
          font-size: 0.625rem;
          text-transform: uppercase;
          letter-spacing: 0.05em;
        }

        @keyframes drop-zone-pulse {
          0%, 100% { box-shadow: 0 0 0 0 rgba(0, 255, 255, 0.4); }
          50% { box-shadow: 0 0 0 8px rgba(0, 255, 255, 0); }
        }

        .dock {
          position: absolute;
          bottom: 0.75rem;
          left: 50%;
          transform: translateX(-50%);
        }

        .dock-container {
          display: flex;
          gap: 0.5rem;
          padding: 0.5rem 0.75rem;
          background: rgba(255, 255, 255, 0.1);
          backdrop-filter: blur(20px);
          border-radius: 12px;
          border: 1px solid rgba(255, 255, 255, 0.1);
        }

        .dock-icon {
          width: 36px;
          height: 36px;
          padding: 0;
          background: transparent;
          border: 2px solid transparent;
          border-radius: 8px;
          cursor: pointer;
          transition: all 0.15s ease;
        }

        .dock-icon:hover {
          transform: translateY(-4px);
        }

        .dock-icon.highlighted {
          border-color: rgba(0, 255, 255, 0.5);
        }

        .dock-icon.drop-target {
          border-color: var(--color-cyan);
          animation: dock-drop-pulse 1s ease infinite;
        }

        @keyframes dock-drop-pulse {
          0%, 100% { transform: translateY(0) scale(1); }
          50% { transform: translateY(-4px) scale(1.1); }
        }

        .dock-icon-inner {
          width: 100%;
          height: 100%;
          background: linear-gradient(135deg, #4a9eff 0%, #7c3aed 100%);
          border-radius: 6px;
          display: flex;
          align-items: center;
          justify-content: center;
        }

        .dock-icon-inner.trash-icon {
          background: linear-gradient(135deg, #64748b 0%, #475569 100%);
        }

        .dock-icon-inner.trash-icon svg {
          width: 20px;
          height: 20px;
          color: white;
        }

        .dock-icon:nth-child(1) .dock-icon-inner:not(.trash-icon) {
          background: linear-gradient(135deg, #4a9eff 0%, #2563eb 100%);
        }

        .dock-icon:nth-child(2) .dock-icon-inner:not(.trash-icon) {
          background: linear-gradient(135deg, #38bdf8 0%, #0ea5e9 100%);
        }

        .dock-icon:nth-child(3) .dock-icon-inner:not(.trash-icon) {
          background: linear-gradient(135deg, #1e1e1e 0%, #3b3b3b 100%);
        }

        .dock-icon:nth-child(4) .dock-icon-inner:not(.trash-icon) {
          background: linear-gradient(135deg, #0078d4 0%, #005a9e 100%);
        }
      `}</style>
    </div>
  );
}
