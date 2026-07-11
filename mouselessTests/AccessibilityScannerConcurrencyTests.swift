import CoreGraphics
@testable import mouseless
import XCTest

// MARK: - AccessibilityScannerConcurrencyTests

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
                        y: index == 55 ? 40 : 2000 + CGFloat(index * 40),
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

    @MainActor
    func testRequestPIDStampsSnapshotAndEveryTargetIdentity() async throws {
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

        let snapshot = try await scanner.scan(makeHintRequest(pid: 4242, generation: 17))

        XCTAssertEqual(snapshot.pid, 4242)
        XCTAssertEqual(snapshot.generation, 17)
        XCTAssertEqual(snapshot.targets.map(\.identity.pid), [4242])
    }

    @MainActor
    func testScanSnapshotIsSendableValueDataWithoutLiveAXReferences() async throws {
        let root = FixtureAXNode(id: 0, snapshot: AXNodeSnapshot(role: "AXApplication"))
        let scanner = AccessibilityScanner(
            transport: FixtureAXTransport(root: root),
            clock: ContinuousScanClock()
        )

        let snapshot = try await scanner.scan(makeHintRequest(pid: 42, generation: 18))

        assertSendable(ScanSnapshot.self)
        XCTAssertFalse(reflectedTypeNames(in: snapshot).contains { name in
            name.contains("AXUIElement") || name.contains("AXElementRef") || name.contains("Unmanaged")
        })
    }

    @MainActor
    func testHintGenerationAndDedupeUseProductionPostProcessing() async throws {
        let duplicateWithoutLabel = FixtureAXNode(
            id: 1,
            snapshot: AXNodeSnapshot(
                role: "AXButton",
                frame: CGRect(x: 20, y: 20, width: 100, height: 30),
                actions: ["AXPress"]
            )
        )
        let preferredDuplicate = FixtureAXNode(
            id: 2,
            snapshot: AXNodeSnapshot(
                role: "AXButton",
                frame: CGRect(x: 24, y: 24, width: 80, height: 24),
                actions: ["AXPress"],
                label: "preferred"
            )
        )
        let distinct = (0..<4).map { index in
            FixtureAXNode(
                id: index + 3,
                snapshot: AXNodeSnapshot(
                    role: "AXButton",
                    frame: CGRect(x: CGFloat(200 + index * 120), y: 100, width: 80, height: 30),
                    actions: ["AXPress"],
                    label: "button-\(index)"
                )
            )
        }
        let root = FixtureAXNode(
            id: 0,
            snapshot: AXNodeSnapshot(
                role: "AXApplication",
                children: [duplicateWithoutLabel, preferredDuplicate] + distinct
            )
        )
        let scanner = AccessibilityScanner(
            transport: FixtureAXTransport(root: root),
            clock: ContinuousScanClock()
        )

        let snapshot = try await scanner.scan(makeHintRequest(
            pid: 42,
            generation: 19,
            hintCharacters: "as"
        ))

        XCTAssertEqual(snapshot.targets.count, 5)
        XCTAssertTrue(snapshot.targets.contains { $0.label == "preferred" })
        XCTAssertFalse(snapshot.targets.contains { $0.label == nil })
        XCTAssertEqual(Set(snapshot.targets.map(\.hint)).count, 5)
        XCTAssertTrue(snapshot.targets.allSatisfy { $0.hint.count == 3 })
    }

    @MainActor
    func testMultiMonitorAccessibilityCoordinatesRemainUnchanged() async throws {
        let left = FixtureAXNode(
            id: 1,
            snapshot: AXNodeSnapshot(
                role: "AXButton",
                frame: CGRect(x: -900, y: 40, width: 80, height: 30),
                actions: ["AXPress"],
                label: "left"
            )
        )
        let right = FixtureAXNode(
            id: 2,
            snapshot: AXNodeSnapshot(
                role: "AXButton",
                frame: CGRect(x: 100, y: 40, width: 80, height: 30),
                actions: ["AXPress"],
                label: "right"
            )
        )
        let outside = FixtureAXNode(
            id: 3,
            snapshot: AXNodeSnapshot(
                role: "AXButton",
                frame: CGRect(x: 2000, y: 40, width: 80, height: 30),
                actions: ["AXPress"],
                label: "outside"
            )
        )
        let root = FixtureAXNode(
            id: 0,
            snapshot: AXNodeSnapshot(role: "AXApplication", children: [left, right, outside])
        )
        let scanner = AccessibilityScanner(
            transport: FixtureAXTransport(root: root),
            clock: ContinuousScanClock()
        )

        let snapshot = try await scanner.scan(makeHintRequest(
            pid: 42,
            generation: 20,
            desktopFrames: [
                CGRect(x: -1000, y: 0, width: 1000, height: 800),
                CGRect(x: 0, y: 0, width: 1000, height: 800),
            ]
        ))

        XCTAssertEqual(Set(snapshot.targets.compactMap(\.label)), ["left", "right"])
        XCTAssertEqual(Set(snapshot.targets.compactMap(\.frame?.origin.x)), [-900, 100])
    }
}

extension AccessibilityScannerConcurrencyTests {
    @MainActor
    func testCancellationStopsTraversalAtNextAXBoundary() async {
        let child = FixtureAXNode(
            id: 1,
            snapshot: AXNodeSnapshot(
                role: "AXButton",
                frame: CGRect(x: 20, y: 20, width: 80, height: 30),
                actions: ["AXPress"]
            )
        )
        let root = FixtureAXNode(
            id: 0,
            snapshot: AXNodeSnapshot(role: "AXApplication", children: [child])
        )
        let gate = BlockingAXGate()
        let scanner = AccessibilityScanner(
            transport: FixtureAXTransport(
                root: root,
                blockedNodeID: 0,
                blockingGate: gate
            ),
            clock: ContinuousScanClock()
        )
        let request = makeHintRequest(pid: 42, generation: 21)

        let task = Task.detached {
            try await scanner.scan(request)
        }
        await gate.waitUntilStarted()
        task.cancel()
        gate.unblock()

        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch {
            XCTAssertEqual(error as? AccessibilityScanError, .cancelled)
        }
    }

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
        let snapshot = try await scanner.scan(makeHintRequest(pid: 42, generation: 22))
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
    func testActionAndHintTargetsShareOneValueSnapshot() async throws {
        let button = FixtureAXNode(
            id: 1,
            snapshot: AXNodeSnapshot(
                role: "AXButton",
                frame: CGRect(x: 20, y: 20, width: 80, height: 30),
                actions: ["AXPress"],
                label: "Save"
            )
        )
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
        let scanner = AccessibilityScanner(
            transport: FixtureAXTransport(root: root, menuNode: menuBar),
            clock: ContinuousScanClock()
        )

        let snapshot = try await scanner.scan(makeHintRequest(
            pid: 42,
            generation: 23,
            scope: .actions(includeMenuBar: true, includeSystemMenu: true)
        ))
        let result = ActionScanner.map(snapshot)

        XCTAssertEqual(snapshot.targets.filter { $0.kind == .clickable }.count, 1)
        XCTAssertEqual(snapshot.targets.filter { $0.kind == .menuItem }.count, 1)
        XCTAssertEqual(result.hintElements.count, 1)
        XCTAssertEqual(result.items.map(\.source), [.menu, .hint])
        XCTAssertTrue(result.items.allSatisfy { $0.target.identity.pid == 42 })
    }

    @MainActor
    func testScrollScopeUsesSameScannerAndValueIdentity() async throws {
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
        let scanner = AccessibilityScanner(
            transport: FixtureAXTransport(root: root),
            clock: ContinuousScanClock()
        )

        let snapshot = try await scanner.scan(makeHintRequest(
            pid: 42,
            generation: 24,
            scope: .scrollAreas
        ))

        XCTAssertEqual(snapshot.targets.count, 1)
        XCTAssertEqual(snapshot.targets.first?.kind, .scrollArea)
        XCTAssertEqual(snapshot.targets.first?.identity.pid, 42)
    }

    // MARK: - Private

    private func makeHintRequest(
        pid: pid_t,
        generation: UInt64,
        desktopFrames: [CGRect] = [CGRect(x: 0, y: 0, width: 1000, height: 800)],
        hintCharacters: String = "asdf",
        scope: AccessibilityScanScope = .hints
    )
        -> ScanRequest {
        ScanRequest(
            pid: pid,
            bundleIdentifier: "test.fixture",
            desktop: DesktopSnapshot(accessibilityFrames: desktopFrames),
            configuration: AccessibilityScanConfiguration(
                scope: scope,
                maxDepth: 10,
                maxResults: 300,
                hintCharacters: hintCharacters,
                electronAccessibilityEnabled: false,
                experimentalHeuristicsEnabled: false
            ),
            generation: generation,
            deadline: nil
        )
    }

    private func assertSendable(_: (some Sendable).Type) {}

    private func reflectedTypeNames(in value: Any) -> [String] {
        let mirror = Mirror(reflecting: value)
        return [String(reflecting: type(of: value))] + mirror.children.flatMap { child in
            reflectedTypeNames(in: child.value)
        }
    }
}
