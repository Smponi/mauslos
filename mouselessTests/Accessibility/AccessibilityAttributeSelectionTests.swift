import CoreGraphics
@testable import mouseless
import XCTest

final class AccessibilityAttributeSelectionTests: XCTestCase {
    // MARK: - Internal

    @MainActor
    func testHintScanSelectsTheStandardHintPlanForEveryVisitedNode() async throws {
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
        let recorder = AXAttributePlanRecorder()
        let scanner = AccessibilityScanner(
            transport: FixtureAXTransport(root: root, planRecorder: recorder),
            clock: ContinuousScanClock()
        )
        let request = makeRequest(scope: .hints)

        let snapshot = try await scanner.scan(request)

        XCTAssertEqual(recorder.recordedPlans, [
            .scan(request.configuration),
            .scan(request.configuration),
        ])
        XCTAssertEqual(snapshot.metrics.axRequestedAttributes, 24)
        XCTAssertEqual(snapshot.metrics.axBatchCalls, 2)
        XCTAssertEqual(snapshot.metrics.mainThreadAXCalls, 0)
    }

    @MainActor
    func testActionScanSeparatesScreenAndMenuDiscoveryPlans() async throws {
        let button = clickableButton(id: 1)
        let menuItem = FixtureAXNode(
            id: 4,
            snapshot: AXNodeSnapshot(role: "AXMenuItem", label: "Open", shortcut: "⌘O")
        )
        let menu = FixtureAXNode(id: 3, snapshot: AXNodeSnapshot(role: "AXMenu", children: [menuItem]))
        let menuBarItem = FixtureAXNode(
            id: 2,
            snapshot: AXNodeSnapshot(role: "AXMenuBarItem", children: [menu], label: "File")
        )
        let menuBar = FixtureAXNode(
            id: 5,
            snapshot: AXNodeSnapshot(role: "AXMenuBar", children: [menuBarItem])
        )
        let root = FixtureAXNode(
            id: 0,
            snapshot: AXNodeSnapshot(role: "AXApplication", children: [button])
        )
        let recorder = AXAttributePlanRecorder()
        let scanner = AccessibilityScanner(
            transport: FixtureAXTransport(root: root, menuNode: menuBar, planRecorder: recorder),
            clock: ContinuousScanClock()
        )
        let request = makeRequest(scope: .actions(includeMenuBar: true, includeSystemMenu: true))

        let snapshot = try await scanner.scan(request)

        XCTAssertEqual(recorder.recordedPlans.filter { $0 == .scan(request.configuration) }.count, 2)
        XCTAssertEqual(recorder.recordedPlans.filter { $0 == .menuDiscovery }.count, 4)
        XCTAssertEqual(snapshot.metrics.axRequestedAttributes, 68)
        XCTAssertEqual(snapshot.metrics.axBatchCalls, 6)
        XCTAssertEqual(snapshot.metrics.mainThreadAXCalls, 0)
    }

    @MainActor
    func testSnapshotCacheSeparatesPlansForTheSameNode() async throws {
        let sharedRoot = FixtureAXNode(id: 0, snapshot: AXNodeSnapshot(role: "AXApplication"))
        let recorder = AXAttributePlanRecorder()
        let scanner = AccessibilityScanner(
            transport: FixtureAXTransport(root: sharedRoot, menuNode: sharedRoot, planRecorder: recorder),
            clock: ContinuousScanClock()
        )
        let request = makeRequest(scope: .actions(includeMenuBar: true, includeSystemMenu: true))

        let snapshot = try await scanner.scan(request)

        XCTAssertEqual(recorder.recordedPlans, [.scan(request.configuration), .menuDiscovery])
        XCTAssertEqual(snapshot.metrics.axRequestedAttributes, 23)
        XCTAssertEqual(snapshot.metrics.axBatchCalls, 2)
    }

    @MainActor
    func testScrollScanSelectsOnlyTheScrollPlan() async throws {
        let scrollArea = FixtureAXNode(
            id: 1,
            snapshot: AXNodeSnapshot(
                role: "AXScrollArea",
                frame: CGRect(x: 10, y: 10, width: 500, height: 400)
            )
        )
        let root = FixtureAXNode(
            id: 0,
            snapshot: AXNodeSnapshot(role: "AXApplication", children: [scrollArea])
        )
        let recorder = AXAttributePlanRecorder()
        let scanner = AccessibilityScanner(
            transport: FixtureAXTransport(root: root, planRecorder: recorder),
            clock: ContinuousScanClock()
        )
        let request = makeRequest(scope: .scrollAreas)

        let snapshot = try await scanner.scan(request)

        XCTAssertEqual(recorder.recordedPlans, [
            .scan(request.configuration),
            .scan(request.configuration),
        ])
        XCTAssertEqual(snapshot.metrics.axRequestedAttributes, 28)
        XCTAssertEqual(snapshot.metrics.axBatchCalls, 2)
        XCTAssertEqual(snapshot.metrics.mainThreadAXCalls, 0)
    }

    @MainActor
    func testFocusedRoleSelectsOnlyTheFocusPlan() async {
        let focused = FixtureAXNode(id: 1, snapshot: AXNodeSnapshot(role: "AXTextField"))
        let root = FixtureAXNode(id: 0, snapshot: AXNodeSnapshot(role: "AXApplication"))
        let recorder = AXAttributePlanRecorder()
        let scanner = AccessibilityScanner(
            transport: FixtureAXTransport(root: root, focusedNode: focused, planRecorder: recorder),
            clock: ContinuousScanClock()
        )

        let role = await scanner.focusedRole(for: 42)

        XCTAssertEqual(role, "AXTextField")
        XCTAssertEqual(recorder.recordedPlans, [.focus])
        XCTAssertEqual(recorder.mainThreadAXCalls, 0)
    }

    @MainActor
    func testScreenTargetResolutionSelectsOnlyItsResolutionPlan() async throws {
        let button = clickableButton(id: 1)
        let root = FixtureAXNode(
            id: 0,
            snapshot: AXNodeSnapshot(role: "AXApplication", children: [button])
        )
        let recorder = AXAttributePlanRecorder()
        let scanner = AccessibilityScanner(
            transport: FixtureAXTransport(root: root, hitNode: button, planRecorder: recorder),
            clock: ContinuousScanClock()
        )
        let snapshot = try await scanner.scan(makeRequest(scope: .hints))
        let target = try XCTUnwrap(snapshot.targets.first)
        recorder.reset()

        let result = await scanner.perform(TargetOperationRequest(
            target: target,
            operation: .validate,
            deadline: nil
        ))

        XCTAssertEqual(result, .valid(frame: button.snapshot.frame ?? .zero))
        XCTAssertEqual(recorder.recordedPlans, [.screenTargetResolution])
        XCTAssertEqual(recorder.mainThreadAXCalls, 0)
    }

    @MainActor
    func testMenuTargetResolutionSelectsOnlyItsResolutionPlan() async throws {
        let menuItem = FixtureAXNode(id: 3, snapshot: AXNodeSnapshot(role: "AXMenuItem", label: "Open"))
        let menu = FixtureAXNode(id: 2, snapshot: AXNodeSnapshot(role: "AXMenu", children: [menuItem]))
        let menuBarItem = FixtureAXNode(
            id: 1,
            snapshot: AXNodeSnapshot(role: "AXMenuBarItem", children: [menu], label: "File")
        )
        let menuBar = FixtureAXNode(
            id: 4,
            snapshot: AXNodeSnapshot(role: "AXMenuBar", children: [menuBarItem])
        )
        let root = FixtureAXNode(id: 0, snapshot: AXNodeSnapshot(role: "AXApplication"))
        let recorder = AXAttributePlanRecorder()
        let scanner = AccessibilityScanner(
            transport: FixtureAXTransport(root: root, menuNode: menuBar, planRecorder: recorder),
            clock: ContinuousScanClock()
        )
        let snapshot = try await scanner.scan(makeRequest(
            scope: .actions(includeMenuBar: true, includeSystemMenu: true)
        ))
        let target = try XCTUnwrap(snapshot.targets.first { $0.kind == .menuItem })
        recorder.reset()

        let result = await scanner.perform(TargetOperationRequest(
            target: target,
            operation: .press,
            deadline: nil
        ))

        XCTAssertEqual(result, .performed)
        XCTAssertEqual(recorder.recordedPlans, Array(repeating: .menuTargetResolution, count: 4))
        XCTAssertEqual(recorder.mainThreadAXCalls, 0)
    }

    // MARK: - Private

    private func clickableButton(id: Int) -> FixtureAXNode {
        FixtureAXNode(
            id: id,
            snapshot: AXNodeSnapshot(
                role: "AXButton",
                frame: CGRect(x: 20, y: 20, width: 80, height: 30),
                actions: ["AXPress"],
                accessibilityIdentifier: "fixture-button"
            )
        )
    }

    private func makeRequest(
        scope: AccessibilityScanScope,
        experimentalHeuristicsEnabled: Bool = false
    )
        -> ScanRequest {
        ScanRequest(
            pid: 42,
            bundleIdentifier: "test.fixture",
            desktop: DesktopSnapshot(accessibilityFrames: [CGRect(x: 0, y: 0, width: 1000, height: 800)]),
            configuration: AccessibilityScanConfiguration(
                scope: scope,
                maxDepth: 10,
                maxResults: 300,
                hintCharacters: "asdf",
                electronAccessibilityEnabled: false,
                experimentalHeuristicsEnabled: experimentalHeuristicsEnabled
            ),
            generation: 1,
            deadline: nil
        )
    }
}
