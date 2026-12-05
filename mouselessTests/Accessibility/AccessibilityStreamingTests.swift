import CoreGraphics
@testable import mouseless
import Synchronization
import XCTest

final class AccessibilityStreamingTests: XCTestCase {
    @MainActor
    func testRealTraversalPublishesBeforeCompletionWithStableTargetAndHintIdentity() async throws {
        let children = (1...70).map { index in
            FixtureAXNode(id: index, snapshot: AXNodeSnapshot(
                role: "AXButton", frame: CGRect(x: index % 10 * 50, y: index / 10 * 50, width: 30, height: 30),
                label: "Button \(index)"
            ))
        }
        let root = FixtureAXNode(id: 0, snapshot: AXNodeSnapshot(role: "AXWindow", children: children))
        let scanner = AccessibilityScanner(transport: FixtureAXTransport(root: root), clock: ContinuousScanClock())
        let snapshots = Mutex<[ScanSnapshot]>([])
        let final = try await scanner.runScan(ScanRequest(
            pid: 42, bundleIdentifier: "test.stream",
            desktop: DesktopSnapshot(accessibilityFrames: [CGRect(x: 0, y: 0, width: 1000, height: 800)]),
            configuration: AccessibilityScanConfiguration(
                scope: .actions(includeMenuBar: false, includeSystemMenu: false),
                maxDepth: 30,
                maxResults: 300,
                hintCharacters: "asdfghjkl",
                electronAccessibilityEnabled: false,
                experimentalHeuristicsEnabled: false
            ),
            generation: 1, deadline: nil
        )) { snapshot in snapshots.withLock { $0.append(snapshot) } }
        let partials = snapshots.withLock { $0 }
        XCTAssertGreaterThanOrEqual(partials.count, 3)
        XCTAssertEqual(partials.first?.metrics.visitedNodes, 2)
        XCTAssertEqual(partials.first?.targets.count, 1)
        XCTAssertTrue(final.isComplete)
        XCTAssertEqual(final.targets.count, 70)
        for partial in partials {
            XCTAssertFalse(partial.isComplete)
            XCTAssertLessThan(partial.metrics.visitedNodes, final.metrics.visitedNodes)
            for target in partial.targets {
                XCTAssertEqual(final.targets.first { $0.id == target.id }, target)
            }
        }
        let target = try XCTUnwrap(partials.first?.targets.first)
        let validation = await scanner.perform(TargetOperationRequest(
            target: target,
            operation: .validate,
            deadline: nil
        ))
        XCTAssertEqual(validation, try .valid(frame: XCTUnwrap(target.frame)))
    }
}
