import CoreGraphics
import Foundation

// MARK: - Scan Request

nonisolated enum AccessibilityScanScope: Sendable, Equatable {
    case hints
    case actions(includeMenuBar: Bool, includeSystemMenu: Bool)
    case scrollAreas
}

nonisolated struct AccessibilityScanConfiguration: Sendable, Equatable {
    let scope: AccessibilityScanScope
    let maxDepth: Int
    let hintCharacters: String
    let electronAccessibilityEnabled: Bool
    let experimentalHeuristicsEnabled: Bool
}

nonisolated struct DesktopSnapshot: Sendable, Equatable {
    let accessibilityFrames: [CGRect]
    let accessibilityDesktopFrame: CGRect

    init(accessibilityFrames: [CGRect]) {
        self.accessibilityFrames = accessibilityFrames
        accessibilityDesktopFrame = accessibilityFrames.dropFirst().reduce(accessibilityFrames.first ?? .zero) {
            $0.union($1)
        }
    }
}

nonisolated struct ScanRequest: Sendable {
    let pid: pid_t
    let bundleIdentifier: String?
    let desktop: DesktopSnapshot
    let configuration: AccessibilityScanConfiguration
    let generation: UInt64
    let deadline: ContinuousClock.Instant?
}

// MARK: - Value-only Results

nonisolated enum AccessibilityTargetKind: Sendable, Equatable {
    case clickable
    case menuItem
    case scrollArea
}

nonisolated struct TargetIdentity: Sendable, Equatable {
    let pid: pid_t
    let role: String
    let subrole: String
    let accessibilityIdentifier: String?
    let expectedFrame: CGRect?
    let menuPath: [String]
}

nonisolated struct TargetSnapshot: Identifiable, Sendable, Equatable {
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

nonisolated struct ScanMetrics: Sendable, Equatable {
    let totalDurationNanoseconds: UInt64
    let firstUsefulResultNanoseconds: UInt64?
    let visitedNodes: Int
    let axCalls: Int
    let axBatchCalls: Int
    let resultCount: Int
    let mainThreadAXCalls: Int
}

nonisolated struct ScanSnapshot: Sendable, Equatable {
    let pid: pid_t
    let generation: UInt64
    let targets: [TargetSnapshot]
    let metrics: ScanMetrics
}

// MARK: - Just-in-time Target Operations

nonisolated enum TargetOperation: Sendable, Equatable {
    case press
    case showMenu
    case validate
}

nonisolated struct TargetOperationRequest: Sendable {
    let target: TargetSnapshot
    let operation: TargetOperation
    let deadline: ContinuousClock.Instant?
}

nonisolated enum TargetOperationResult: Sendable, Equatable {
    case performed
    case valid(frame: CGRect)
    case staleTarget
    case unsupported
}

nonisolated enum AccessibilityScanError: Error, Sendable, Equatable {
    case cancelled
    case deadlineExceeded
    case targetApplicationUnavailable
}

nonisolated protocol AccessibilityScanning: Sendable {
    func scan(_ request: ScanRequest) async throws -> ScanSnapshot
}

nonisolated protocol AccessibilityTargetPerforming: Sendable {
    func perform(_ request: TargetOperationRequest) async -> TargetOperationResult
}

nonisolated protocol AccessibilityAccessing: AccessibilityScanning, AccessibilityTargetPerforming {}

