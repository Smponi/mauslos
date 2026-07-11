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

    @MainActor
    func testVisibleChildAfterIndexFiftyIsScannedFirst() async throws {
        let children = (0..<60).map { index in
            FixtureAXNode(
                id: index + 1,
                snapshot: AXNodeSnapshot(
                    role: "AXButton",
                    frame: CGRect(
                        x: 20,
                        y: index == 55 ? 40 : 2_000 + CGFloat(index * 40),
                        width: 80,
                        height: 30
                    ),
                    actions: ["AXPress"],
                    label: index == 55 ? "visible-late-child" : nil
                )
            )
        }
        let root = FixtureAXNode(
            id: 0,
            snapshot: AXNodeSnapshot(
                role: "AXList",
                frame: CGRect(x: 0, y: 0, width: 400, height: 500),
                children: children,
                visibleChildren: [children[55]]
            )
        )
        let scanner = AccessibilityScanner(
            transport: FixtureAXTransport(root: root),
            clock: ContinuousScanClock()
        )

        let snapshot = try await scanner.scan(makeHintRequest(pid: 42, generation: 2))

        XCTAssertEqual(snapshot.targets.map(\.label), ["visible-late-child"])
        XCTAssertEqual(snapshot.metrics.visitedNodes, 2)
    }

    @MainActor
    func testFramelessContainerDoesNotPruneValidDescendant() async throws {
        let button = FixtureAXNode(
            id: 2,
            snapshot: AXNodeSnapshot(
                role: "AXButton",
                frame: CGRect(x: 300, y: 200, width: 120, height: 36),
                actions: ["AXPress"],
                label: "nested-button"
            )
        )
        let framelessGroup = FixtureAXNode(
            id: 1,
            snapshot: AXNodeSnapshot(role: "AXGroup", frame: nil, children: [button])
        )
        let root = FixtureAXNode(
            id: 0,
            snapshot: AXNodeSnapshot(role: "AXApplication", frame: nil, children: [framelessGroup])
        )
        let scanner = AccessibilityScanner(
            transport: FixtureAXTransport(root: root),
            clock: ContinuousScanClock()
        )

        let snapshot = try await scanner.scan(makeHintRequest(pid: 42, generation: 3))

        XCTAssertEqual(snapshot.targets.map(\.label), ["nested-button"])
        XCTAssertEqual(snapshot.metrics.visitedNodes, 3)
    }

    private func makeHintRequest(pid: pid_t, generation: UInt64) -> ScanRequest {
        ScanRequest(
            pid: pid,
            bundleIdentifier: "test.fixture",
            desktop: DesktopSnapshot(accessibilityFrames: [CGRect(x: 0, y: 0, width: 1_000, height: 800)]),
            configuration: AccessibilityScanConfiguration(
                scope: .hints,
                maxDepth: 10,
                maxResults: 300,
                hintCharacters: "asdf",
                electronAccessibilityEnabled: false,
                experimentalHeuristicsEnabled: false
            ),
            generation: generation,
            deadline: nil
        )
    }
}

private final class FixtureAXNode: Hashable, Sendable {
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

    func systemWide() -> FixtureAXNode {
        root
    }

    func focusedElement(of _: FixtureAXNode) -> FixtureAXNode? {
        nil
    }

    func enableBrowserAccessibility(for _: FixtureAXNode) -> Int {
        0
    }

    func windows(of _: FixtureAXNode) -> [FixtureAXNode] {
        []
    }

    func snapshot(of node: FixtureAXNode) -> AXNodeSnapshot<FixtureAXNode>? {
        node.snapshot
    }

    func actions(of node: FixtureAXNode) -> Set<String> {
        node.snapshot.actions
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
