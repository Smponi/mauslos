import CoreGraphics
@testable import mouseless
import XCTest

final class PreparedHintFreshnessTests: XCTestCase {
    // MARK: - Internal

    @MainActor
    func testRefreshReadsNewGeometryAndRegistersNewTarget() async throws {
        let fixture = makeFixture()
        let scanner = AccessibilityScanner(
            transport: MutableAXTransport(fixture: fixture),
            clock: ContinuousScanClock()
        )
        let preparation = try await scanner.prepareHints(request())
        let ticket = try XCTUnwrap(preparation)
        fixture.mutate { $0.snapshots[1] = button(x: 200) }
        let update = try await scanner.refreshHints(request(), preparation: ticket.token)
        let target = try XCTUnwrap(update?.targets.first)
        XCTAssertEqual(target.frame?.minX, 200)
        XCTAssertNotEqual(target.id, ticket.preview.targets.first?.id)
        let result = await scanner.perform(TargetOperationRequest(target: target, operation: .validate, deadline: nil))
        XCTAssertEqual(result, .valid(frame: CGRect(x: 200, y: 20, width: 80, height: 30)))
        let old = try XCTUnwrap(ticket.preview.targets.first)
        let stale = await scanner.perform(TargetOperationRequest(target: old, operation: .press, deadline: nil))
        XCTAssertEqual(stale, .staleTarget)
    }

    @MainActor
    func testReplacementHiddenAndChangedSemanticTargetsRejectPreparation() async throws {
        for change in 0...3 {
            let fixture = makeFixture()
            let scanner = AccessibilityScanner(
                transport: MutableAXTransport(fixture: fixture),
                clock: ContinuousScanClock()
            )
            let preparation = try await scanner.prepareHints(request())
            let ticket = try XCTUnwrap(preparation)
            fixture.mutate { state in
                switch change {
                case 0: state.snapshots[1] = nil
                case 1: state.snapshots[1] = button(hidden: true)
                case 2: state.snapshots[1] = button(label: "Other file")
                default:
                    state.snapshots[2] = button()
                    state.hitOverride = 2
                }
            }
            let update = try await scanner.refreshHints(request(), preparation: ticket.token)
            XCTAssertNil(update)
            XCTAssertTrue(fixture.read(\.performed).isEmpty)
        }
    }

    @MainActor
    func testWindowPIDSettingsAndDesktopChangesRejectPreparation() async throws {
        let fixture = makeFixture()
        let scanner = AccessibilityScanner(
            transport: MutableAXTransport(fixture: fixture),
            clock: ContinuousScanClock()
        )
        let preparation = try await scanner.prepareHints(request())
        let ticket = try XCTUnwrap(preparation)
        for changed in [request(pid: 99), request(characters: "qwer"), request(width: 500)] {
            let update = try await scanner.refreshHints(changed, preparation: ticket.token)
            XCTAssertNil(update)
        }
        fixture.mutate { $0.focusedWindow = 2 }
        let changedWindow = try await scanner.refreshHints(request(), preparation: ticket.token)
        XCTAssertNil(changedWindow)
        fixture.mutate { $0.focusedWindow = 0
            $0.windows = [0, 2]
        }
        let changedWindows = try await scanner.refreshHints(request(), preparation: ticket.token)
        XCTAssertNil(changedWindows)
    }

    @MainActor
    func testDiscardAndShutdownReleasePreparationsAndActionAuthority() async throws {
        let scanner = AccessibilityScanner(
            transport: MutableAXTransport(fixture: makeFixture()),
            clock: ContinuousScanClock()
        )
        let preparation = try await scanner.prepareHints(request())
        let ticket = try XCTUnwrap(preparation)
        await scanner.discardPreparedHints(ticket.token)
        let update = try await scanner.refreshHints(request(), preparation: ticket.token)
        XCTAssertNil(update)
        await scanner.releaseHintResources()
        let target = try XCTUnwrap(ticket.preview.targets.first)
        let result = await scanner.perform(TargetOperationRequest(target: target, operation: .press, deadline: nil))
        XCTAssertEqual(result, .staleTarget)
    }

    // MARK: - Private

    private func makeFixture() -> MutableAXFixture {
        MutableAXFixture([0: AXNodeSnapshot(role: "AXWindow", children: [1]), 1: button()])
    }

    private func button(x: CGFloat = 20, hidden: Bool = false, label: String = "File.swift") -> AXNodeSnapshot<Int> {
        AXNodeSnapshot(
            role: "AXOutlineRow",
            frame: CGRect(x: x, y: 20, width: 80, height: 30),
            isHidden: hidden,
            label: label
        )
    }

    private func request(pid: pid_t = 42, characters: String = "asdf", width: CGFloat = 1000) -> ScanRequest {
        ScanRequest(
            pid: pid, bundleIdentifier: "test.fixture",
            desktop: DesktopSnapshot(accessibilityFrames: [CGRect(x: 0, y: 0, width: width, height: 800)]),
            configuration: AccessibilityScanConfiguration(
                scope: .hints,
                maxDepth: 30,
                maxResults: 300,
                hintCharacters: characters,
                electronAccessibilityEnabled: false,
                experimentalHeuristicsEnabled: false
            ),
            generation: 1, deadline: nil
        )
    }
}
