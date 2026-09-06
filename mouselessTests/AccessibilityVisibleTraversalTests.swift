import ApplicationServices
import CoreGraphics
@testable import mouseless
import XCTest

final class AccessibilityVisibleTraversalTests: XCTestCase {
    // MARK: - Internal

    @MainActor
    func testEmptyVisibleChildrenDoNotFallBackToHiddenDescendants() async throws {
        let child = button(id: 1)
        let root = FixtureAXNode(id: 0, snapshot: AXNodeSnapshot(
            role: "AXGroup", children: [child], visibleChildren: []
        ))
        let snapshot = try await scan(root)
        XCTAssertTrue(snapshot.targets.isEmpty)
        XCTAssertEqual(snapshot.metrics.axBatchCalls, 1)
    }

    @MainActor
    func testEmptyVisibleChildrenBoundAllScreenScopes() async throws {
        let children = (1...5000).map { button(id: $0) }
        let root = FixtureAXNode(id: 0, snapshot: AXNodeSnapshot(
            role: "AXApplication", children: children, visibleChildren: []
        ))
        for scope: AccessibilityScanScope in [
            .hints,
            .actions(includeMenuBar: false, includeSystemMenu: false),
            .scrollAreas,
        ] {
            let scanner = AccessibilityScanner(transport: FixtureAXTransport(root: root), clock: ContinuousScanClock())
            let snapshot = try await scanner.scan(request(scope: scope))
            XCTAssertTrue(snapshot.targets.isEmpty)
            XCTAssertEqual(snapshot.metrics.visitedNodes, 1)
            XCTAssertEqual(snapshot.metrics.axBatchCalls, 1)
            XCTAssertEqual(snapshot.metrics.axCalls, 3)
        }
    }

    @MainActor
    func testOffscreenContainerStillFindsVisibleOverflowChild() async throws {
        for useVisibleChildren in [false, true] {
            let child = button(id: 1)
            let root = FixtureAXNode(id: 0, snapshot: AXNodeSnapshot(
                role: "AXGroup", frame: CGRect(x: 2000, y: 2000, width: 80, height: 30),
                children: [child], visibleChildren: useVisibleChildren ? [child] : nil
            ))
            let snapshot = try await scan(root)
            XCTAssertEqual(snapshot.targets.map(\.label), ["Open"])
            XCTAssertEqual(snapshot.metrics.axBatchCalls, 2)
        }
    }

    @MainActor
    func testScrollHeuristicUsesFullChildCountWithoutTraversingInvisibleChildren() async throws {
        let root = FixtureAXNode(id: 0, snapshot: AXNodeSnapshot(
            role: "AXGroup", frame: CGRect(x: 20, y: 20, width: 400, height: 400),
            visibleChildren: [], totalChildCount: 15
        ))
        let scanner = AccessibilityScanner(transport: FixtureAXTransport(root: root), clock: ContinuousScanClock())
        let snapshot = try await scanner.scan(request(scope: .scrollAreas))
        XCTAssertEqual(snapshot.targets.map(\.kind), [.scrollArea])
        XCTAssertEqual(snapshot.metrics.axBatchCalls, 1)
    }

    @MainActor
    func testClosedMenusRemainDiscoverableAfterEmptyScreenTraversal() async throws {
        let root = FixtureAXNode(id: 0, snapshot: AXNodeSnapshot(role: "AXApplication", visibleChildren: []))
        let command = FixtureAXNode(id: 2, snapshot: AXNodeSnapshot(role: "AXMenuItem", label: "Open"))
        let menu = FixtureAXNode(id: 1, snapshot: AXNodeSnapshot(
            role: "AXMenuBar", children: [command], visibleChildren: []
        ))
        let scanner = AccessibilityScanner(
            transport: FixtureAXTransport(root: root, menuNode: menu), clock: ContinuousScanClock()
        )
        let snapshot = try await scanner.scan(request(scope: .actions(includeMenuBar: true, includeSystemMenu: true)))
        XCTAssertEqual(snapshot.targets.map(\.label), ["Open"])
        XCTAssertEqual(snapshot.targets.map(\.kind), [.menuItem])
    }

    func testDecoderRetainsOnlyVisibleHandlesAndPreservesFullChildCount() {
        let element = AXUIElementCreateApplication(ProcessInfo.processInfo.processIdentifier)
        for visible in [[] as [AXUIElement], [element]] {
            let snapshot = SystemAccessibilityTransport().decodeSnapshot([
                .role: "AXGroup", .children: Array(repeating: element, count: 5000), .visibleChildren: visible,
            ])
            XCTAssertEqual(snapshot.visibleChildren?.count, visible.count)
            XCTAssertTrue(snapshot.children.isEmpty)
            XCTAssertEqual(snapshot.totalChildCount, 5000)
        }
    }

    func testDecoderFallsBackForMissingNullErrorAndMalformedVisibleChildren() throws {
        let element = AXUIElementCreateApplication(ProcessInfo.processInfo.processIdentifier)
        var error = AXError.attributeUnsupported
        let unsupported = try XCTUnwrap(AXValueCreate(.axError, &error))
        for unavailable: Any in [NSNull(), unsupported, "invalid"] {
            let snapshot = SystemAccessibilityTransport().decodeSnapshot([
                .role: "AXGroup", .children: [element], .visibleChildren: unavailable,
            ])
            XCTAssertNil(snapshot.visibleChildren)
            XCTAssertEqual(snapshot.children.count, 1)
            XCTAssertEqual(snapshot.totalChildCount, 1)
        }
        let snapshot = SystemAccessibilityTransport().decodeSnapshot([.role: "AXMenu", .children: [element]])
        XCTAssertNil(snapshot.visibleChildren)
        XCTAssertEqual(snapshot.children.count, 1)
    }

    @MainActor
    func testVisibleTraversalMeasurements() async throws {
        guard ProcessInfo.processInfo.environment["MOUSELESS_PERFORMANCE_AUDIT"] == "1" else {
            throw XCTSkip("Opt-in synthetic scanner and AX batch decoding measurements")
        }
        let children = (1...5000).map { index in
            FixtureAXNode(id: index, snapshot: AXNodeSnapshot(
                role: "AXGroup", frame: CGRect(x: 10, y: 5000 + index, width: 50, height: 30)
            ))
        }
        for scenario in ["empty", "subset", "unavailable"] {
            let rootSnapshot: AXNodeSnapshot<FixtureAXNode> =
                if scenario == "unavailable" {
                    AXNodeSnapshot(role: "AXApplication", children: children)
                } else {
                    AXNodeSnapshot(
                        role: "AXApplication", children: children,
                        visibleChildren: scenario == "empty" ? [] : [children[4999]]
                    )
                }
            let root = FixtureAXNode(id: 0, snapshot: rootSnapshot)
            let scanner = AccessibilityScanner(
                transport: FixtureAXTransport(root: root), clock: ContinuousScanClock()
            )
            var samples: [Double] = []
            for sample in 0...30 {
                let snapshot = try await scanner.scan(request())
                if sample > 0 {
                    samples.append(Double(snapshot.metrics.totalDurationNanoseconds) / 1_000_000)
                }
                if sample == 30 {
                    record("\(scenario) nodes=\(snapshot.metrics.visitedNodes) " +
                        "calls=\(snapshot.metrics.axCalls) batches=\(snapshot.metrics.axBatchCalls) " +
                        "attributes=\(snapshot.metrics.axRequestedAttributes) results=\(snapshot.targets.count)")
                }
            }
            report("scan_\(scenario)", samples: samples)
        }
        measureDecoding()
    }

    // MARK: - Private

    private func measureDecoding() {
        // Local handle creation only. No IPC, Accessibility permission or foreign app reads.
        let element = AXUIElementCreateApplication(ProcessInfo.processInfo.processIdentifier)
        let children = Array(repeating: element, count: 5000)
        let transport = SystemAccessibilityTransport()
        for scenario in ["empty", "subset", "unavailable"] {
            var values: [AXAttributePlan.Attribute: Any] = [.role: "AXGroup", .children: children]
            if scenario != "unavailable" {
                values[.visibleChildren] = scenario == "empty" ? [] as [AXUIElement] : [element]
            }
            var samples: [Double] = []
            for sample in 0...30 {
                let start = ContinuousClock().now
                let retainedCount = autoreleasepool {
                    let snapshot = transport.decodeSnapshot(values)
                    return snapshot.children.count
                }
                let duration = start.duration(to: ContinuousClock().now).components
                if sample > 0 {
                    samples.append(Double(duration.seconds) * 1000 + Double(duration.attoseconds) / 1e15)
                }
                if sample == 30 {
                    record("decode_\(scenario) fallback_handles=\(retainedCount)")
                }
            }
            report("decode_\(scenario)", samples: samples)
        }
    }

    @MainActor
    private func scan(_ root: FixtureAXNode) async throws -> ScanSnapshot {
        let scanner = AccessibilityScanner(transport: FixtureAXTransport(root: root), clock: ContinuousScanClock())
        return try await scanner.scan(request())
    }

    private func button(id: Int) -> FixtureAXNode {
        FixtureAXNode(id: id, snapshot: AXNodeSnapshot(
            role: "AXButton", frame: CGRect(x: 20, y: 20, width: 80, height: 30), label: "Open"
        ))
    }

    private func request(scope: AccessibilityScanScope = .hints) -> ScanRequest {
        ScanRequest(
            pid: 42, bundleIdentifier: "test.fixture",
            desktop: DesktopSnapshot(accessibilityFrames: [CGRect(x: 0, y: 0, width: 1000, height: 800)]),
            configuration: AccessibilityScanConfiguration(
                scope: scope, maxDepth: 30, maxResults: 300, hintCharacters: "asdfghjkl",
                electronAccessibilityEnabled: false, experimentalHeuristicsEnabled: false
            ), generation: 1, deadline: nil
        )
    }

    private func report(_ name: String, samples: [Double]) {
        let sorted = samples.sorted()
        let median = sorted[sorted.count / 2]
        let p95 = sorted[Int(ceil(Double(sorted.count) * 0.95)) - 1]
        record("\(name) n=\(samples.count) p50_ms=\(median) p95_ms=\(p95) raw_ms=\(samples)")
    }

    private func record(_ text: String) {
        let attachment = XCTAttachment(string: text)
        attachment.name = "AX visible traversal"
        attachment.lifetime = .keepAlways
        add(attachment)
        logInfo(.accessibility, "AX-VISIBLE-AUDIT \(text)")
    }
}
