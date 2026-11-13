import CoreGraphics
import Foundation

// MARK: - AccessibilityScanScope

nonisolated enum AccessibilityScanScope: Equatable {
    case hints
    case actions(includeMenuBar: Bool, includeSystemMenu: Bool)
    case scrollAreas
}

// MARK: - AccessibilityScanConfiguration

nonisolated struct AccessibilityScanConfiguration: Equatable {
    let scope: AccessibilityScanScope
    let maxDepth: Int
    let maxResults: Int
    let hintCharacters: String
    let electronAccessibilityEnabled: Bool
    let experimentalHeuristicsEnabled: Bool
    /// Enables the Chromium fast paths below an `AXWebArea`: no action lookup where Chromium never reports a
    /// matching action, no descent into subtrees Chromium reports as clipped away.
    var isChromiumBased = false
}

// MARK: - DesktopSnapshot

nonisolated struct DesktopSnapshot: Equatable {
    // MARK: - Lifecycle

    init(accessibilityFrames: [CGRect]) {
        self.accessibilityFrames = accessibilityFrames
        accessibilityDesktopFrame = accessibilityFrames.dropFirst().reduce(accessibilityFrames.first ?? .zero) {
            $0.union($1)
        }
    }

    // MARK: - Internal

    let accessibilityFrames: [CGRect]
    let accessibilityDesktopFrame: CGRect
}

// MARK: - ScanRequest

nonisolated struct ScanRequest {
    let pid: pid_t
    let bundleIdentifier: String?
    let desktop: DesktopSnapshot
    let configuration: AccessibilityScanConfiguration
    let generation: UInt64
    let deadline: ContinuousClock.Instant?
}

// MARK: - AccessibilityTargetKind

nonisolated enum AccessibilityTargetKind: Equatable, Sendable {
    case clickable
    case menuItem
    case scrollArea
}

// MARK: - TargetIdentity

nonisolated struct TargetIdentity: Equatable, Sendable {
    let pid: pid_t
    let role: String
    let subrole: String
    let accessibilityIdentifier: String?
    let expectedFrame: CGRect?
    let menuPath: [String]
}

// MARK: - TargetSnapshot

nonisolated struct TargetSnapshot: Identifiable, Equatable, Sendable {
    let id: UUID
    let identity: TargetIdentity
    let kind: AccessibilityTargetKind
    let frame: CGRect?
    var hint: String
    let label: String?
    let role: String
    let breadcrumb: [String]
    let shortcut: String?
    let isTextElement: Bool
}

// MARK: - ScanMetrics

nonisolated struct ScanMetrics: Equatable {
    let totalDurationNanoseconds: UInt64
    let firstUsefulResultNanoseconds: UInt64?
    let visitedNodes: Int
    let axCalls: Int
    let axBatchCalls: Int
    let axRequestedAttributes: Int
    let resultCount: Int
    let mainThreadAXCalls: Int
}

// MARK: - ScanSnapshot

nonisolated struct ScanSnapshot: Equatable {
    let pid: pid_t
    let generation: UInt64
    let targets: [TargetSnapshot]
    let metrics: ScanMetrics
    var isComplete = true
}

// MARK: - TargetOperation

nonisolated enum TargetOperation: Equatable {
    case press
    case showMenu
    case validate
}

// MARK: - TargetOperationRequest

nonisolated struct TargetOperationRequest {
    let target: TargetSnapshot
    let operation: TargetOperation
    let deadline: ContinuousClock.Instant?
}

// MARK: - TargetOperationResult

nonisolated enum TargetOperationResult: Equatable {
    case performed
    case valid(frame: CGRect)
    case staleTarget
    case unsupported
}

// MARK: - AccessibilityScanError

nonisolated enum AccessibilityScanError: Error, Equatable {
    case cancelled
    case deadlineExceeded
    case targetApplicationUnavailable
}

// MARK: - AccessibilityScanning

nonisolated protocol AccessibilityScanning: Sendable {
    func scan(_ request: ScanRequest) async throws -> ScanSnapshot
}

// MARK: - AccessibilityTargetPerforming

nonisolated protocol AccessibilityTargetPerforming: Sendable {
    func perform(_ request: TargetOperationRequest) async -> TargetOperationResult
}

// MARK: - AccessibilityFocusReading

nonisolated protocol AccessibilityFocusReading: Sendable {
    func focusedRole(for pid: pid_t) async -> String?
}

// MARK: - AccessibilityAccessing

nonisolated protocol AccessibilityAccessing: AccessibilityScanning, AccessibilityTargetPerforming,
    AccessibilityFocusReading, AccessibilityHintPreparing, AccessibilityScanStreaming {}
