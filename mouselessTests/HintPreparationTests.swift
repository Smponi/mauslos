import CoreGraphics
@testable import mouseless
import XCTest

final class HintPreparationTests: XCTestCase {
    // MARK: - Internal

    @MainActor
    func testSameLabelReplacementCannotInheritRegisteredTarget() async throws {
        let original = button(1)
        let replacement = FixtureAXNode(id: 2, snapshot: original.snapshot)
        let scanner = AccessibilityScanner(
            transport: FixtureAXTransport(root: original, hitNode: replacement), clock: ContinuousScanClock()
        )
        let snapshot = try await scanner.scan(request())
        let target = try XCTUnwrap(snapshot.targets.first)
        for operation in [TargetOperation.validate, .press, .showMenu] {
            let result = await scanner.perform(TargetOperationRequest(
                target: target,
                operation: operation,
                deadline: nil
            ))
            XCTAssertEqual(result, .staleTarget)
        }
    }

    @MainActor
    func testPreparedActivationAvoidsRediscoveringContainers() async throws {
        let child = button(1)
        let root = FixtureAXNode(id: 0, snapshot: AXNodeSnapshot(role: "AXWindow", children: [child]))
        let scanner = AccessibilityScanner(
            transport: FixtureAXTransport(root: root, hitNode: child), clock: ContinuousScanClock()
        )
        let ticket = try await scanner.prepareHints(request())
        let prepared = try XCTUnwrap(ticket)
        let result = try await scanner.refreshHints(request(), preparation: prepared.token)
        let snapshot = try XCTUnwrap(result)
        XCTAssertEqual(snapshot.targets.count, 1)
        XCTAssertEqual(snapshot.metrics.visitedNodes, 1)
    }

    @MainActor
    func testActivationMeasurements() async throws {
        guard ProcessInfo.processInfo.environment["MOUSELESS_PERFORMANCE_AUDIT"] == "1" else {
            throw XCTSkip("Opt-in preparation measurement; no real AX IPC")
        }
        let children = (1...5000).map { index in
            index <= 100 ? button(index) : FixtureAXNode(id: index, snapshot: AXNodeSnapshot(role: "AXGroup"))
        }
        let root = FixtureAXNode(id: 0, snapshot: AXNodeSnapshot(role: "AXWindow", children: children))
        let scanner = AccessibilityScanner(transport: FixtureAXTransport(root: root), clock: ContinuousScanClock())
        var cold: [Double] = []
        var warm: [Double] = []
        for sample in 0...30 {
            let full = try await scanner.scan(request())
            let prepared = try await scanner.prepareHints(request())
            let start = ContinuousClock().now
            let result: ScanSnapshot =
                if let prepared, let refreshed = try await scanner.refreshHints(
                    request(),
                    preparation: prepared.token
                ) {
                    refreshed
                } else {
                    try await scanner.scan(request())
                }
            let duration = start.duration(to: ContinuousClock().now).components
            XCTAssertEqual(result.targets.count, 100)
            if sample > 0 {
                cold.append(Double(full.metrics.totalDurationNanoseconds) / 1_000_000)
                warm.append(Double(duration.seconds) * 1000 + Double(duration.attoseconds) / 1e15)
            }
            if sample == 30 {
                record("activation batches=\(result.metrics.axBatchCalls) calls=\(result.metrics.axCalls) " +
                    "attributes=\(result.metrics.axRequestedAttributes) results=\(result.targets.count)")
            }
        }
        record("cold_ms=\(cold)")
        record("activation_ms=\(warm)")
    }

    // MARK: - Private

    private func button(_ id: Int) -> FixtureAXNode {
        FixtureAXNode(id: id, snapshot: AXNodeSnapshot(
            role: "AXButton", frame: CGRect(x: id % 20 * 45, y: id / 20 * 50, width: 30, height: 30),
            label: "Button \(id)"
        ))
    }

    private func request() -> ScanRequest {
        ScanRequest(
            pid: 42, bundleIdentifier: "test.fixture",
            desktop: DesktopSnapshot(accessibilityFrames: [CGRect(x: 0, y: 0, width: 1000, height: 800)]),
            configuration: AccessibilityScanConfiguration(
                scope: .hints, maxDepth: 30, maxResults: 300, hintCharacters: "asdfghjkl",
                electronAccessibilityEnabled: false, experimentalHeuristicsEnabled: false
            ), generation: 1, deadline: nil
        )
    }

    private func record(_ text: String) {
        let attachment = XCTAttachment(string: text)
        attachment.name = "Hint preparation"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
