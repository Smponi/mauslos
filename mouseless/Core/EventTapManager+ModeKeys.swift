import Cocoa
import CoreGraphics

// MARK: - EventTapManager + ModeKeys

/// Keys a special mode consumed, handed to its controller on main. The router already consumed them and handled
/// the exit keys (Esc; Scroll: Space/Enter); everything here is effect, never a decision.
extension EventTapManager {
    // MARK: - Internal

    func handleModeKey(_ keyMode: InputMode, _ input: KeyInput) {
        switch keyMode {
        case .hint:
            handleHintKey(input)
        case .grid:
            handleGridKey(input)
        case .scroll:
            handleScrollKey(input)
        case .inactive,
             .command,
             .action:
            break
        }
    }

    // MARK: - Private

    private static let escape: UInt16 = 0x35
    private static let backspace: UInt16 = 0x33

    private func handleHintKey(_ input: KeyInput) {
        guard input.kind == .keyDown else {
            return
        }
        if input.keyCode == Self.backspace {
            if !hintController.handleBackspace() {
                repickDragSource()
            }
        } else if let char = input.character, settings.hintCharacters.lowercased().contains(char) {
            _ = hintController.handleChar(char)
        }
    }

    private func handleGridKey(_ input: KeyInput) {
        if input.kind == .flagsChanged {
            gridController.handleFlagsChanged(input.flags)
            return
        }
        if gridController.allowsMovement,
           let action = settings.action(for: input.keyCode),
           let vector = movementVector(for: action) {
            updateVector(&movementVectors, keyCode: input.keyCode, vector: vector, isKeyDown: input.kind == .keyDown)
            return
        }
        guard input.kind == .keyDown else {
            return
        }
        if input.keyCode == Self.escape {
            exitGridMode(reason: .cancellation)
        } else if input.keyCode == Self.backspace {
            if !gridController.handleBackspace() {
                repickDragSource()
            }
        } else {
            _ = gridController.handleKeyCode(input.keyCode, modifiers: input.flags)
        }
    }

    private func handleScrollKey(_ input: KeyInput) {
        if input.kind == .keyUp {
            guard scrollVectors.removeValue(forKey: input.keyCode) != nil else {
                return
            }
            if scrollVectors.isEmpty {
                stopMotion()
            }
            return
        }
        guard input.kind == .keyDown else {
            return
        }
        _ = handleScrollTargetKey(keyCode: input.keyCode, flags: input.flags) ||
            handleScrollSelectionKey(input)
    }

    private func handleScrollTargetKey(keyCode: UInt16, flags: CGEventFlags) -> Bool {
        guard let targetPoint = scrollController.scrollTargetPoint else {
            return false
        }
        if handleScrollJumpKey(keyCode: keyCode, flags: flags, targetPoint: targetPoint) {
            return true
        }
        if let vector = scrollVectorForScrollMode(keyCode: keyCode) {
            scrollVectors[keyCode] = vector
            startMotionIfNeeded()
            return true
        }
        if let action = settings.action(for: keyCode), let vector = scrollVector(for: action) {
            scrollVectors[keyCode] = vector
            startMotionIfNeeded()
            return true
        }
        return false
    }

    private func handleScrollJumpKey(keyCode: UInt16, flags: CGEventFlags, targetPoint: GlobalPoint) -> Bool {
        let hasShift = flags.contains(.maskShift)
        if keyCode == 0x05, hasShift {
            pendingG = false
            mouseController.scrollBurstAt(dy: -50_000, location: targetPoint)
            return true
        }
        if keyCode == 0x05 {
            let now = CACurrentMediaTime()
            if pendingG && (now - pendingGTime) < 0.5 {
                pendingG = false
                mouseController.scrollBurstAt(dy: 50_000, location: targetPoint)
            } else {
                pendingG = true
                pendingGTime = now
            }
            return true
        }
        pendingG = false
        if keyCode == 0x02 {
            mouseController.scrollBurstAt(dy: -500, location: targetPoint)
            return true
        }
        if keyCode == 0x20 {
            mouseController.scrollBurstAt(dy: 500, location: targetPoint)
            return true
        }
        return false
    }

    private func handleScrollSelectionKey(_ input: KeyInput) -> Bool {
        if input.keyCode == Self.backspace {
            return scrollController.handleBackspace()
        }
        guard let char = input.character, settings.hintCharacters.lowercased().contains(char) else {
            return false
        }
        return scrollController.handleChar(char)
    }

    private func scrollVectorForScrollMode(keyCode: UInt16) -> CGVector? {
        switch keyCode {
        case 0x26:
            CGVector(dx: 0, dy: -1)
        case 0x28:
            CGVector(dx: 0, dy: 1)
        case 0x04:
            CGVector(dx: 1, dy: 0)
        case 0x25:
            CGVector(dx: -1, dy: 0)
        default:
            nil
        }
    }
}
