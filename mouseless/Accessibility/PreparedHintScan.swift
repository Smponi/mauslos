import Foundation

// MARK: - PreparedHintScan

/// Value-only preparation ticket. Geometry in the preview is never executable without refresh.
nonisolated struct PreparedHintScan: Sendable {
    let token: UUID
    let preview: ScanSnapshot
}

// MARK: - AccessibilityHintPreparing

nonisolated protocol AccessibilityHintPreparing: Sendable {
    func prepareHints(_ request: ScanRequest) async throws -> PreparedHintScan?
    func refreshHints(_ request: ScanRequest, preparation: UUID) async throws -> ScanSnapshot?
    func discardPreparedHints(_ preparation: UUID) async
    func releaseHintResources() async
}

extension AccessibilityHintPreparing {
    func prepareHints(_: ScanRequest) async throws -> PreparedHintScan? {
        nil
    }

    func refreshHints(_: ScanRequest, preparation _: UUID) async throws -> ScanSnapshot? {
        nil
    }

    func discardPreparedHints(_: UUID) async {}
    func releaseHintResources() async {}
}
