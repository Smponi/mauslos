import CoreGraphics
import Foundation

// MARK: - VIMState

/// The current VIM mode state
enum VIMState: Equatable {
    case insert // Default - keys pass through to apps
    case normal // Movement active, keys consumed
    case pending(LeaderSequence) // Awaiting leader key completion

    // MARK: - Internal

    var isNormalOrPending: Bool {
        switch self {
        case .normal,
             .pending: true
        case .insert: false
        }
    }
}

// MARK: - LeaderSequence

/// Tracks an in-progress leader key sequence
struct LeaderSequence: Equatable {
    // MARK: - Lifecycle

    init(startTime: Date = Date(), keys: [UInt16] = []) {
        self.startTime = startTime
        self.keys = keys
    }

    // MARK: - Internal

    let startTime: Date
    var keys: [UInt16]

    func isTimedOut(timeout: TimeInterval) -> Bool {
        Date().timeIntervalSince(startTime) > timeout
    }
}

// MARK: - LeaderAction

/// A leader key action trigger (e.g., [h] for hint mode)
struct LeaderAction: Codable, Hashable {
    let keys: [UInt16]

    /// Matches if this action's keys are a prefix of the given sequence
    func isPrefixOf(_ sequence: [UInt16]) -> Bool {
        guard sequence.count >= keys.count else {
            return false
        }
        return Array(sequence.prefix(keys.count)) == keys
    }

    /// Exact match check
    func matches(_ sequence: [UInt16]) -> Bool {
        keys == sequence
    }
}

// MARK: - VIMAction

/// Actions that can be triggered via leader sequences
enum VIMAction: String, Codable, CaseIterable {
    case hintMode
    case gridMode
    case actionMode
    case hintModeDrag // Start Hint Mode in drag mode (mouseDown at cursor)
    case gridModeDrag // Start Grid Mode in drag mode (mouseDown at cursor)
    case click
    case rightClick
    case doubleClick
    case scrollUp
    case scrollDown
    case scrollLeft
    case scrollRight
    case dragToggle
    case scrollMode
    case enterInsert
}

// MARK: - VIMExitTarget

/// Where to return after hint/grid mode completes
enum VIMExitTarget: String, Codable, CaseIterable, Identifiable {
    case normal // Stay in Normal mode (keep control)
    case insert // Return to Insert mode (start typing)

    // MARK: - Internal

    var id: String {
        rawValue
    }

    var displayName: String {
        switch self {
        case .normal: "Normal Mode"
        case .insert: "Insert Mode"
        }
    }
}

// MARK: - VIMIndicatorPosition

/// Position for the VIM mode indicator pill
enum VIMIndicatorPosition: String, Codable, CaseIterable, Identifiable {
    case topLeft
    case topCenter
    case topRight
    case bottomLeft
    case bottomCenter
    case bottomRight

    // MARK: - Internal

    var id: String {
        rawValue
    }

    var displayName: String {
        switch self {
        case .topLeft: "Top Left"
        case .topCenter: "Top Center"
        case .topRight: "Top Right"
        case .bottomLeft: "Bottom Left"
        case .bottomCenter: "Bottom Center"
        case .bottomRight: "Bottom Right"
        }
    }
}

// MARK: - VIMIndicatorMonitor

/// Which monitor to show the indicator on
enum VIMIndicatorMonitor: String, Codable, CaseIterable, Identifiable {
    case primary // Always primary monitor
    case cursor // Monitor where cursor is
    case focused // Monitor with focused window

    // MARK: - Internal

    var id: String {
        rawValue
    }

    var displayName: String {
        switch self {
        case .primary: "Primary Monitor"
        case .cursor: "Follow Cursor"
        case .focused: "Focused Window"
        }
    }
}

// MARK: - VIMMovementConfig

/// VIM movement key configuration
struct VIMMovementConfig: Codable, Equatable {
    static let `default` = VIMMovementConfig(
        up: 0x28, // K
        down: 0x26, // J
        left: 0x04, // H
        right: 0x25 // L
    )

    var up: UInt16 // Default: K (0x28)
    var down: UInt16 // Default: J (0x26)
    var left: UInt16 // Default: H (0x04)
    var right: UInt16 // Default: L (0x25)

    func direction(for keyCode: UInt16) -> CGVector? {
        switch keyCode {
        case up: CGVector(dx: 0, dy: -1)
        case down: CGVector(dx: 0, dy: 1)
        case left: CGVector(dx: -1, dy: 0)
        case right: CGVector(dx: 1, dy: 0)
        default: nil
        }
    }

    func isMovementKey(_ keyCode: UInt16) -> Bool {
        keyCode == up || keyCode == down || keyCode == left || keyCode == right
    }
}

// MARK: - VIMModeConfig

/// Complete VIM mode configuration (stored as JSON)
struct VIMModeConfig: Codable, Equatable {
    static let defaultLeaderSequences: [LeaderAction: VIMAction] = [
        LeaderAction(keys: [0x04]): .hintMode, // Leader+h
        LeaderAction(keys: [0x05]): .gridMode, // Leader+g
        LeaderAction(keys: [0x00]): .actionMode, // Leader+a
    ]

    static let defaultAutoInsertApps: Set = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "com.microsoft.VSCode",
        "com.microsoft.VSCodeInsiders",
        "io.neovim.nvim",
        "org.vim.MacVim",
    ]

    static let `default` = VIMModeConfig()

    var enabled = false
    var enterNormalModifier = 524_288 // Option key raw value
    var exitModeTarget: VIMExitTarget = .normal
    var leaderKey: UInt16 = 0x31 // Space
    var leaderTimeout: TimeInterval = 1.0
    var leaderSequences: [LeaderAction: VIMAction] = Self.defaultLeaderSequences
    var movementKeys: VIMMovementConfig = .default
    var autoInsertBundleIDs: Set<String> = Self.defaultAutoInsertApps
    var indicatorEnabled = true
    var indicatorPosition: VIMIndicatorPosition = .topRight
    var indicatorMonitor: VIMIndicatorMonitor = .primary
}

// MARK: - VIMEventResult

/// Result of VIM mode event handling
enum VIMEventResult {
    case consumed // Event handled, don't pass to system
    case passThrough // Let event through to app
    case enterHint // Trigger hint mode
    case enterGrid // Trigger grid mode
    case enterAction // Trigger action mode
    case enterHintDrag // Trigger hint mode in drag mode
    case enterGridDrag // Trigger grid mode in drag mode
    case enterScroll // Trigger scroll mode
    case movement(CGVector) // Apply movement vector (continuous)
    case scroll(CGVector) // Apply scroll vector (continuous)
    case action(VIMAction) // Execute VIM action (one-shot)
}
