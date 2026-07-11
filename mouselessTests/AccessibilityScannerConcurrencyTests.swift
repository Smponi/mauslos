import CoreGraphics
@testable import mouseless
import XCTest

final class AccessibilityScannerConcurrencyTests: XCTestCase {
    @MainActor
    func testScanConfinesAXWorkToBackgroundExecutor() async throws {
        let button = FixtureAXNode(
            id: 1,
            snapshot: AXNodeSnapshot(
                role: "AXButton",
                frame: CGRect(x: 20, y: 20, width: 80, height: 30),
                actions: ["AXPress"]
            )
        )
        let root = FixtureAXNode(
            id: 0,
            snapshot: AXNodeSnapshot(role: "AXApplication", children: [button])
        )
        let scanner = AccessibilityScanner(
            transport: FixtureAXTransport(root: root),
            clock: ContinuousScanClock()
        )

        let snapshot = try await scanner.scan(makeHintRequest(pid: 42, generation: 1))

        XCTAssertGreaterThan(snapshot.metrics.axCalls, 0)
        XCTAssertEqual(snapshot.metrics.mainThreadAXCalls, 0)
        XCTAssertEqual(snapshot.targets.count, 1)
    }

    private func makeHintRequest(pid: pid_t, generation: UInt64) -> ScanRequest {
        ScanRequest(
            pid: pid,
            bundleIdentifier: "test.fixture",
            desktop: DesktopSnapshot(accessibilityFrames: [CGRect(x: 0, y: 0, width: 1_000, height: 800)]),
            configuration: AccessibilityScanConfiguration(
                scope: .hints,
                maxDepth: 10,
                hintCharacters: "asdf",
                electronAccessibilityEnabled: false,
                experimentalHeuristicsEnabled: false
            ),
            generation: generation,
            deadline: nil
        )
    }
}

private final class FixtureAXNode: Hashable {
    let id: Int
    let snapshot: AXNodeSnapshot<FixtureAXNode>

    init(id: Int, snapshot: AXNodeSnapshot<FixtureAXNode>) {
        self.id = id
        self.snapshot = snapshot
    }

    static func == (lhs: FixtureAXNode, rhs: FixtureAXNode) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

private struct FixtureAXTransport: AccessibilityTransport {
    let root: FixtureAXNode

    func application(pid _: pid_t) -> FixtureAXNode {
        root
    }

    func enableBrowserAccessibility(for _: FixtureAXNode) {}

    func windows(of _: FixtureAXNode) -> [FixtureAXNode] {
        []
    }

    func snapshot(of node: FixtureAXNode) -> AXNodeSnapshot<FixtureAXNode>? {
        node.snapshot
    }

    func menuBar(of _: FixtureAXNode) -> FixtureAXNode? {
        nil
    }

    func element(at _: CGPoint, in _: FixtureAXNode) -> FixtureAXNode? {
        nil
    }

    func parent(of _: FixtureAXNode) -> FixtureAXNode? {
        nil
    }

    func perform(_: TargetOperation, on _: FixtureAXNode) -> Bool {
        false
    }
}
