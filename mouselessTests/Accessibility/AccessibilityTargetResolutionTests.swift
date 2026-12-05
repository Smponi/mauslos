import CoreGraphics
@testable import mouseless
import XCTest

// MARK: - AccessibilityTargetResolutionTests

final class AccessibilityTargetResolutionTests: XCTestCase {
    // MARK: - Internal

    @MainActor
    func testTargetIsResolvedAndValidatedJustBeforeOperation() async throws {
        let frame = CGRect(x: 20, y: 20, width: 80, height: 30)
        let button = FixtureAXNode(
            id: 1,
            snapshot: AXNodeSnapshot(
                role: "AXButton",
                frame: frame,
                actions: ["AXPress"],
                accessibilityIdentifier: "stable-button"
            )
        )
        let root = FixtureAXNode(
            id: 0,
            snapshot: AXNodeSnapshot(role: "AXApplication", children: [button])
        )
        let scanner = AccessibilityScanner(
            transport: FixtureAXTransport(root: root, hitNode: button),
            clock: ContinuousScanClock()
        )
        let snapshot = try await scanner.scan(makeHintRequest(generation: 22))
        let target = try XCTUnwrap(snapshot.targets.first)

        let validation = await scanner.perform(TargetOperationRequest(
            target: target,
            operation: .validate,
            deadline: nil
        ))
        let press = await scanner.perform(TargetOperationRequest(
            target: target,
            operation: .press,
            deadline: nil
        ))

        XCTAssertEqual(validation, .valid(frame: frame))
        XCTAssertEqual(press, .performed)
    }

    @MainActor
    func testIdentifierlessTargetDoesNotPerformOnSameRoleReplacementAfterScroll() async throws {
        let frame = CGRect(x: 20, y: 20, width: 80, height: 30)
        let originalButton = FixtureAXNode(
            id: 1,
            snapshot: AXNodeSnapshot(
                role: "AXButton",
                frame: frame,
                actions: ["AXPress"],
                label: "Original action"
            )
        )
        let replacementButton = FixtureAXNode(
            id: 2,
            snapshot: AXNodeSnapshot(
                role: "AXButton",
                frame: frame,
                actions: ["AXPress"],
                label: "Replacement action"
            )
        )
        let root = FixtureAXNode(
            id: 0,
            snapshot: AXNodeSnapshot(role: "AXApplication", children: [originalButton])
        )
        let scanScanner = AccessibilityScanner(
            transport: FixtureAXTransport(root: root, hitNode: originalButton),
            clock: ContinuousScanClock()
        )
        let snapshot = try await scanScanner.scan(makeHintRequest(generation: 24))
        let target = try XCTUnwrap(snapshot.targets.first)
        let actionScanner = AccessibilityScanner(
            transport: FixtureAXTransport(root: root, hitNode: replacementButton),
            clock: ContinuousScanClock()
        )

        for operation in [TargetOperation.validate, .press, .showMenu] {
            let result = await actionScanner.perform(TargetOperationRequest(
                target: target,
                operation: operation,
                deadline: nil
            ))

            XCTAssertEqual(result, .staleTarget)
        }
    }

    @MainActor
    func testIdentifierlessTargetWithSameSemanticIdentitySupportsEveryOperation() async throws {
        let frame = CGRect(x: 20, y: 20, width: 80, height: 30)
        let button = FixtureAXNode(
            id: 1,
            snapshot: AXNodeSnapshot(
                role: "AXButton",
                subrole: "AXCloseButton",
                frame: frame,
                actions: ["AXPress", "AXShowMenu"],
                label: "Close"
            )
        )
        let root = FixtureAXNode(
            id: 0,
            snapshot: AXNodeSnapshot(role: "AXApplication", children: [button])
        )
        let scanner = AccessibilityScanner(
            transport: FixtureAXTransport(root: root, hitNode: button),
            clock: ContinuousScanClock()
        )
        let snapshot = try await scanner.scan(makeHintRequest(generation: 25))
        let target = try XCTUnwrap(snapshot.targets.first)

        let validation = await scanner.perform(TargetOperationRequest(
            target: target,
            operation: .validate,
            deadline: nil
        ))
        let press = await scanner.perform(TargetOperationRequest(
            target: target,
            operation: .press,
            deadline: nil
        ))
        let showMenu = await scanner.perform(TargetOperationRequest(
            target: target,
            operation: .showMenu,
            deadline: nil
        ))

        XCTAssertEqual(validation, .valid(frame: frame))
        XCTAssertEqual(press, .performed)
        XCTAssertEqual(showMenu, .performed)
    }

    @MainActor
    func testUnregisteredTargetWithoutStableLabelFailsClosed() async throws {
        let frame = CGRect(x: 20, y: 20, width: 80, height: 30)
        let button = FixtureAXNode(
            id: 1,
            snapshot: AXNodeSnapshot(
                role: "AXButton",
                frame: frame,
                actions: ["AXPress"]
            )
        )
        let root = FixtureAXNode(
            id: 0,
            snapshot: AXNodeSnapshot(role: "AXApplication", children: [button])
        )
        let scanner = AccessibilityScanner(
            transport: FixtureAXTransport(root: root, hitNode: button),
            clock: ContinuousScanClock()
        )
        let snapshot = try await scanner.scan(makeHintRequest(generation: 26))
        let target = try XCTUnwrap(snapshot.targets.first)
        let unregisteredScanner = AccessibilityScanner(
            transport: FixtureAXTransport(root: root, hitNode: button),
            clock: ContinuousScanClock()
        )

        let result = await unregisteredScanner.perform(TargetOperationRequest(
            target: target,
            operation: .press,
            deadline: nil
        ))

        XCTAssertEqual(result, .staleTarget)
    }

    // MARK: - Private

    private func makeHintRequest(generation: UInt64) -> ScanRequest {
        ScanRequest(
            pid: 42,
            bundleIdentifier: "test.fixture",
            desktop: DesktopSnapshot(accessibilityFrames: [CGRect(x: 0, y: 0, width: 1000, height: 800)]),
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
