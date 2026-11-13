import CoreGraphics
@testable import mouseless
import XCTest

/// Chromium fast paths: below an `AXWebArea` of a Chromium-based app the scanner skips action lookups that
/// cannot match and does not descend into clipped-away subtrees. Everything else keeps the generic rules.
final class ChromiumFastPathTests: XCTestCase {
    // MARK: - Internal

    @MainActor
    func testWebStaticTextCostsNoActionLookupInChromium() async throws {
        let texts = (1...40).map { staticText(id: $0) }
        let root = webArea(children: texts)

        let generic = try await scan(root, chromium: false)
        let chromium = try await scan(root, chromium: true)

        XCTAssertTrue(generic.targets.isEmpty)
        XCTAssertTrue(chromium.targets.isEmpty)
        XCTAssertEqual(generic.metrics.axBatchCalls, chromium.metrics.axBatchCalls)
        XCTAssertEqual(generic.metrics.axCalls - chromium.metrics.axCalls, 40)
    }

    @MainActor
    func testPressableWebGroupStaysATargetInChromium() async throws {
        let group = FixtureAXNode(id: 1, snapshot: AXNodeSnapshot(
            role: "AXGroup", frame: CGRect(x: 20, y: 20, width: 120, height: 24),
            children: [staticText(id: 2)], actions: ["AXPress"], label: "Open file"
        ))
        let snapshot = try await scan(webArea(children: [group]), chromium: true)
        XCTAssertEqual(snapshot.targets.map(\.label), ["Open file"])
    }

    @MainActor
    func testPressableStaticTextStaysATargetOutsideChromium() async throws {
        let text = FixtureAXNode(id: 1, snapshot: AXNodeSnapshot(
            role: "AXStaticText", frame: CGRect(x: 20, y: 20, width: 120, height: 24),
            actions: ["AXPress"], label: "Open file"
        ))
        let generic = try await scan(webArea(children: [text]), chromium: false)
        XCTAssertEqual(generic.targets.map(\.label), ["Open file"])
    }

    @MainActor
    func testStaticTextOutsideWebContentKeepsItsActionLookupInChromiumApps() async throws {
        let text = FixtureAXNode(id: 1, snapshot: AXNodeSnapshot(
            role: "AXStaticText", frame: CGRect(x: 20, y: 20, width: 120, height: 24),
            actions: ["AXPress"], label: "Native label"
        ))
        let root = FixtureAXNode(id: 0, snapshot: AXNodeSnapshot(role: "AXGroup", children: [text]))
        let snapshot = try await scan(root, chromium: true)
        XCTAssertEqual(snapshot.targets.map(\.label), ["Native label"])
    }

    @MainActor
    func testClippedAwayWebSubtreeIsNotTraversedInChromium() async throws {
        let rows = (101...300).map { button(id: $0) }
        let scrolledOut = FixtureAXNode(id: 1000, snapshot: AXNodeSnapshot(
            role: "AXGroup", frame: CGRect(x: 20, y: 600, width: 300, height: 1), children: rows
        ))
        let visible = button(id: 5)
        let root = webArea(children: [scrolledOut, visible])

        let chromium = try await scan(root, chromium: true)
        XCTAssertEqual(chromium.targets.count, 1)
        XCTAssertEqual(chromium.metrics.axBatchCalls, 3)

        let generic = try await scan(root, chromium: false)
        XCTAssertEqual(generic.metrics.axBatchCalls, 203)
    }

    @MainActor
    func testZeroSizeWebWrapperStillReachesItsPositionedChildren() async throws {
        let wrapper = FixtureAXNode(id: 1, snapshot: AXNodeSnapshot(
            role: "AXGroup", frame: CGRect(x: 20, y: 20, width: 300, height: 0), children: [button(id: 2)]
        ))
        let snapshot = try await scan(webArea(children: [wrapper]), chromium: true)
        XCTAssertEqual(snapshot.targets.map(\.label), ["Open"])
    }

    @MainActor
    func testThinNativeContainerIsStillTraversedInChromiumApps() async throws {
        let root = FixtureAXNode(id: 0, snapshot: AXNodeSnapshot(
            role: "AXGroup", frame: CGRect(x: 20, y: 20, width: 300, height: 1), children: [button(id: 1)]
        ))
        let snapshot = try await scan(root, chromium: true)
        XCTAssertEqual(snapshot.targets.map(\.label), ["Open"])
    }

    @MainActor
    func testScrollScopeMakesNoActionLookupsInChromiumWebContent() async throws {
        let groups = (1...30).map { index in
            FixtureAXNode(id: index, snapshot: AXNodeSnapshot(
                role: "AXGroup", frame: CGRect(x: 20, y: 20 + index, width: 100, height: 100)
            ))
        }
        let root = webArea(children: groups)

        let generic = try await scan(root, chromium: false, scope: .scrollAreas)
        let chromium = try await scan(root, chromium: true, scope: .scrollAreas)

        XCTAssertEqual(generic.targets.map(\.kind), chromium.targets.map(\.kind))
        XCTAssertEqual(generic.metrics.axCalls - chromium.metrics.axCalls, 30)
    }

    func testRuntimeDetectionFromFrameworkNames() {
        XCTAssertTrue(ChromiumRuntime.isChromiumBased(frameworkNames: [
            "Mantle.framework", "Electron Framework.framework", "Squirrel.framework",
        ]))
        XCTAssertTrue(ChromiumRuntime.isChromiumBased(frameworkNames: ["Chromium Embedded Framework.framework"]))
        XCTAssertTrue(ChromiumRuntime.isChromiumBased(frameworkNames: ["Google Chrome Framework.framework"]))
        XCTAssertFalse(ChromiumRuntime.isChromiumBased(frameworkNames: ["Sparkle.framework", "WebKit.framework"]))
        XCTAssertFalse(ChromiumRuntime.isChromiumBased(frameworkNames: []))
    }

    func testRuntimeDetectionOfMissingBundleIsFalse() {
        let missing = URL(fileURLWithPath: "/nonexistent/\(UUID().uuidString).app")
        XCTAssertFalse(ChromiumRuntime.isChromiumBased(bundleURL: missing))
    }

    // MARK: - Private

    private func webArea(children: [FixtureAXNode]) -> FixtureAXNode {
        FixtureAXNode(id: 0, snapshot: AXNodeSnapshot(
            role: "AXWebArea", frame: CGRect(x: 0, y: 0, width: 800, height: 600), children: children
        ))
    }

    private func staticText(id: Int) -> FixtureAXNode {
        FixtureAXNode(id: id, snapshot: AXNodeSnapshot(
            role: "AXStaticText", frame: CGRect(x: 20, y: 20 + id, width: 120, height: 18), label: "Text"
        ))
    }

    private func button(id: Int) -> FixtureAXNode {
        FixtureAXNode(id: id, snapshot: AXNodeSnapshot(
            role: "AXButton", frame: CGRect(x: 20 + (id % 20) * 30, y: 20 + (id / 20) * 30, width: 20, height: 20),
            label: "Open"
        ))
    }

    @MainActor
    private func scan(
        _ root: FixtureAXNode,
        chromium: Bool,
        scope: AccessibilityScanScope = .hints
    )
        async throws -> ScanSnapshot {
        let scanner = AccessibilityScanner(transport: FixtureAXTransport(root: root), clock: ContinuousScanClock())
        return try await scanner.scan(ScanRequest(
            pid: 42,
            bundleIdentifier: "test.chromium",
            desktop: DesktopSnapshot(accessibilityFrames: [CGRect(x: 0, y: 0, width: 1440, height: 900)]),
            configuration: AccessibilityScanConfiguration(
                scope: scope,
                maxDepth: 30,
                maxResults: 300,
                hintCharacters: "asdfghjkl",
                electronAccessibilityEnabled: false,
                experimentalHeuristicsEnabled: false,
                isChromiumBased: chromium
            ),
            generation: 1,
            deadline: nil
        ))
    }
}
