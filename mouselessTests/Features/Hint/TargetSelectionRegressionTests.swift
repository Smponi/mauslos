import CoreGraphics
@testable import mouseless
import XCTest

// MARK: - TargetSelectionRegressionTests

final class TargetSelectionRegressionTests: XCTestCase {
    // MARK: - Internal

    @MainActor
    func testUnlabelledCloseButtonCanBeClickedThroughHintAndAction() async {
        for label: String? in [nil, ""] {
            let fixture = makeFixture(label: label)
            let scanner = AccessibilityScanner(
                transport: MutableAXTransport(fixture: fixture),
                clock: ContinuousScanClock()
            )
            let workspace = SelectionWorkspace()
            let hint = HintModeController(settings: MockSettings(), access: scanner, workspace: workspace)
            let selection = SelectionDelegate()
            hint.delegate = selection
            hint.activate()
            await hint.drain()
            XCTAssertTrue(hint.handleChar("a"))
            await hint.drain()
            XCTAssertEqual(selection.points, [GlobalPoint(x: 36, y: 36)])
            hint.stopPreparation()

            let mouse = MockMouseController()
            let action = ActionModeController(
                settings: MockSettings(),
                access: scanner,
                workspace: workspace,
                mouse: mouse,
                desktop: .fixture
            )
            action.activate()
            await action.drain()
            XCTAssertEqual(action.filteredItems.count, 1)
            action.executeSelected()
            await action.drain()
            XCTAssertEqual(mouse.moveToCalledWith, [GlobalPoint(x: 36, y: 36)])
            XCTAssertEqual(mouse.clickCallCount, 1)
            action.shutdown()
        }
    }

    @MainActor
    func testUnlabelledButtonAcceptsChildHitButRejectsMovedOrDisabledTarget() async throws {
        let fixture = makeFixture(label: nil)
        let scanner = AccessibilityScanner(
            transport: MutableAXTransport(fixture: fixture),
            clock: ContinuousScanClock()
        )
        let request = ScanRequestFactory.make(
            application: RunningApplicationSnapshot(pid: 42, bundleIdentifier: "test.selection"),
            scope: .hints, settings: MockSettings(), generation: 1
        )
        let snapshot = try await scanner.scan(request)
        let target = try XCTUnwrap(snapshot.targets.first)
        fixture.mutate { state in
            state.hitOverride = 2
            state.parents[2] = 1
        }
        let valid = await scanner.perform(TargetOperationRequest(target: target, operation: .validate, deadline: nil))
        XCTAssertEqual(valid, try .valid(frame: XCTUnwrap(target.frame)))
        for change in 0...1 {
            fixture.mutate { state in
                state.snapshots[1] = AXNodeSnapshot(
                    role: "AXButton", frame: CGRect(x: change == 0 ? 200 : 20, y: 20, width: 32, height: 32),
                    isEnabled: change == 0
                )
            }
            let stale = await scanner.perform(TargetOperationRequest(
                target: target,
                operation: .validate,
                deadline: nil
            ))
            XCTAssertEqual(stale, .staleTarget)
        }
    }

    @MainActor
    func testUnlabelledReplacementDoesNotInheritOriginalTarget() async throws {
        let fixture = makeFixture(label: nil)
        let scanner = AccessibilityScanner(
            transport: MutableAXTransport(fixture: fixture),
            clock: ContinuousScanClock()
        )
        let request = ScanRequestFactory.make(
            application: RunningApplicationSnapshot(pid: 42, bundleIdentifier: "test.selection"),
            scope: .hints, settings: MockSettings(), generation: 1
        )
        let snapshot = try await scanner.scan(request)
        let target = try XCTUnwrap(snapshot.targets.first)
        fixture.mutate { state in
            state.snapshots[2] = state.snapshots[1]
            state.hitOverride = 2
        }
        let result = await scanner.perform(TargetOperationRequest(target: target, operation: .validate, deadline: nil))
        XCTAssertEqual(result, .staleTarget)
    }

    // MARK: - Private

    private func makeFixture(label: String?) -> MutableAXFixture {
        MutableAXFixture([
            0: AXNodeSnapshot(role: "AXWindow", children: [1]),
            1: AXNodeSnapshot(role: "AXButton", frame: CGRect(x: 20, y: 20, width: 32, height: 32), label: label),
        ])
    }
}

// MARK: - SelectionWorkspace

@MainActor
private struct SelectionWorkspace: HermeticWorkspace {
    func frontmostApplication() -> RunningApplicationSnapshot? {
        RunningApplicationSnapshot(pid: 42, bundleIdentifier: "test.selection")
    }
}

// MARK: - SelectionDelegate

@MainActor
private final class SelectionDelegate: HintModeDelegate {
    var points: [GlobalPoint] = []

    func hintModeDidMoveCursor(to _: GlobalPoint) {}
    func hintModeDidSelectElement(at point: GlobalPoint) {
        points.append(point)
    }

    func hintModeDidCancel() {}
}
