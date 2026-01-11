import Foundation
import CoreGraphics

// MARK: - VIM State

/// The current VIM mode state
enum VIMState: Equatable {
    case insert                         // Default - keys pass through to apps
    case normal                         // Movement active, keys consumed
    case pending(LeaderSequence)        // Awaiting leader key completion

    var isNormalOrPending: Bool {
        switch self {
        case .normal, .pending: return true
        case .insert: return false
        }
    }
}

// MARK: - Leader Key

/// Tracks an in-progress leader key sequence
struct LeaderSequence: Equatable {
    let startTime: Date
    var keys: [UInt16]

    init(startTime: Date = Date(), keys: [UInt16] = []) {
        self.startTime = startTime
        self.keys = keys
    }

    func isTimedOut(timeout: TimeInterval) -> Bool {
        Date().timeIntervalSince(startTime) > timeout
    }
}

/// A leader key action trigger (e.g., [h] for hint mode)
struct LeaderAction: Codable, Hashable {
    let keys: [UInt16]

    init(keys: [UInt16]) {
        self.keys = keys
    }

    /// Matches if this action's keys are a prefix of the given sequence
    func isPrefixOf(_ sequence: [UInt16]) -> Bool {
        guard sequence.count >= keys.count else { return false }
        return Array(sequence.prefix(keys.count)) == keys
    }

    /// Exact match check
    func matches(_ sequence: [UInt16]) -> Bool {
        keys == sequence
    }
}

/// Actions that can be triggered via leader sequences
enum VIMAction: String, Codable, CaseIterable {
    case hintMode
    case gridMode
    case actionMode
    case hintModeDrag    // Start Hint Mode in drag mode (mouseDown at cursor)
    case gridModeDrag    // Start Grid Mode in drag mode (mouseDown at cursor)
    case click
    case rightClick
    case doubleClick
    case scrollUp
    case scrollDown
    case scrollLeft
    case scrollRight
    case dragToggle
    case enterInsert
}

// MARK: - Exit Target

/// Where to return after hint/grid mode completes
enum VIMExitTarget: String, Codable, CaseIterable, Identifiable {
    case normal   // Stay in Normal mode (keep control)
    case insert   // Return to Insert mode (start typing)

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .normal: return "Normal Mode"
        case .insert: return "Insert Mode"
        }
    }
}

// MARK: - Indicator Position

/// Position for the VIM mode indicator pill
enum VIMIndicatorPosition: String, Codable, CaseIterable, Identifiable {
    case topLeft
    case topCenter
    case topRight
    case bottomLeft
    case bottomCenter
    case bottomRight

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .topLeft: return "Top Left"
        case .topCenter: return "Top Center"
        case .topRight: return "Top Right"
        case .bottomLeft: return "Bottom Left"
        case .bottomCenter: return "Bottom Center"
        case .bottomRight: return "Bottom Right"
        }
    }
}

/// Which monitor to show the indicator on
enum VIMIndicatorMonitor: String, Codable, CaseIterable, Identifiable {
    case primary    // Always primary monitor
    case cursor     // Monitor where cursor is
    case focused    // Monitor with focused window

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .primary: return "Primary Monitor"
        case .cursor: return "Follow Cursor"
        case .focused: return "Focused Window"
        }
    }
}

// MARK: - Movement Config

/// VIM movement key configuration
struct VIMMovementConfig: Codable, Equatable {
    var up: UInt16      // Default: K (0x28)
    var down: UInt16    // Default: J (0x26)
    var left: UInt16    // Default: H (0x04)
    var right: UInt16   // Default: L (0x25)

    static let `default` = VIMMovementConfig(
        up: 0x28,    // K
        down: 0x26,  // J
        left: 0x04,  // H
        right: 0x25  // L
    )

    func direction(for keyCode: UInt16) -> CGVector? {
        switch keyCode {
        case up: return CGVector(dx: 0, dy: -1)
        case down: return CGVector(dx: 0, dy: 1)
        case left: return CGVector(dx: -1, dy: 0)
        case right: return CGVector(dx: 1, dy: 0)
        default: return nil
        }
    }

    func isMovementKey(_ keyCode: UInt16) -> Bool {
        keyCode == up || keyCode == down || keyCode == left || keyCode == right
    }
}

// MARK: - VIM Mode Config

/// Complete VIM mode configuration (stored as JSON)
struct VIMModeConfig: Codable, Equatable {
    var enabled: Bool = false
    var enterNormalModifier: Int = 524288  // Option key raw value
    var exitModeTarget: VIMExitTarget = .normal
    var leaderKey: UInt16 = 0x31  // Space
    var leaderTimeout: TimeInterval = 1.0
    var leaderSequences: [LeaderAction: VIMAction] = Self.defaultLeaderSequences
    var movementKeys: VIMMovementConfig = .default
    var autoInsertBundleIDs: Set<String> = Self.defaultAutoInsertApps
    var indicatorEnabled: Bool = true
    var indicatorPosition: VIMIndicatorPosition = .topRight
    var indicatorMonitor: VIMIndicatorMonitor = .primary

    static let defaultLeaderSequences: [LeaderAction: VIMAction] = [
        LeaderAction(keys: [0x04]): .hintMode,   // Leader+h
        LeaderAction(keys: [0x05]): .gridMode,   // Leader+g
        LeaderAction(keys: [0x00]): .actionMode, // Leader+a
    ]

    static let defaultAutoInsertApps: Set<String> = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "com.microsoft.VSCode",
        "com.microsoft.VSCodeInsiders",
        "io.neovim.nvim",
        "org.vim.MacVim",
    ]

    static let `default` = VIMModeConfig()
}

// MARK: - Event Result

/// Result of VIM mode event handling
enum VIMEventResult {
    case consumed              // Event handled, don't pass to system
    case passThrough           // Let event through to app
    case enterHint             // Trigger hint mode
    case enterGrid             // Trigger grid mode
    case enterAction           // Trigger action mode
    case enterHintDrag         // Trigger hint mode in drag mode
    case enterGridDrag         // Trigger grid mode in drag mode
    case movement(CGVector)    // Apply movement vector (continuous)
    case scroll(CGVector)      // Apply scroll vector (continuous)
    case action(VIMAction)     // Execute VIM action (one-shot)
}
