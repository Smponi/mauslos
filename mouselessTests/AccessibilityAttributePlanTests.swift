import CoreGraphics
@testable import mouseless
import XCTest

final class AccessibilityAttributePlanTests: XCTestCase {
    // MARK: - Internal

    func testStandardHintScanRequestsOnlyTraversalAndHintAttributes() {
        let plan = AXAttributePlan.scan(configuration(
            scope: .hints,
            experimentalHeuristicsEnabled: false
        ))

        XCTAssertEqual(plan.attributeNames, [
            "AXRole",
            "AXSubrole",
            "AXFrame",
            "AXPosition",
            "AXSize",
            "AXHidden",
            "AXChildren",
            "AXVisibleChildren",
            "AXDescription",
            "AXTitle",
            "AXValue",
            "AXIdentifier",
        ])
        XCTAssertEqual(plan.requestedAttributeCount, 12)
    }

    func testScanScopePlansMatchTheDocumentedAttributeMatrix() {
        let traversal = [
            "AXRole", "AXFrame", "AXPosition", "AXSize", "AXHidden", "AXChildren", "AXVisibleChildren",
        ]
        let targetPresentation = [
            "AXSubrole", "AXDescription", "AXTitle", "AXValue", "AXIdentifier",
        ]
        let experimental = ["AXFocusable", "AXDOMClassList"]
        let scroll = ["AXVerticalScrollBar", "AXHorizontalScrollBar"]

        XCTAssertEqual(AXAttributePlan.traversal.attributeNames, traversal)
        XCTAssertEqual(
            AXAttributePlan.scan(configuration(
                scope: .hints,
                experimentalHeuristicsEnabled: true
            )).attributeNames,
            ordered(traversal + targetPresentation + experimental)
        )
        XCTAssertEqual(
            AXAttributePlan.scan(configuration(
                scope: .actions(includeMenuBar: true, includeSystemMenu: true),
                experimentalHeuristicsEnabled: false
            )).attributeNames,
            ordered(traversal + targetPresentation)
        )
        XCTAssertEqual(
            AXAttributePlan.scan(configuration(
                scope: .actions(includeMenuBar: false, includeSystemMenu: false),
                experimentalHeuristicsEnabled: true
            )).attributeNames,
            ordered(traversal + targetPresentation + experimental)
        )
        XCTAssertEqual(
            AXAttributePlan.scan(configuration(
                scope: .scrollAreas,
                experimentalHeuristicsEnabled: true
            )).attributeNames,
            ordered(traversal + targetPresentation + scroll)
        )
    }

    func testOperationPlansMatchTheDocumentedAttributeMatrix() {
        XCTAssertEqual(AXAttributePlan.menuDiscovery.attributeNames, [
            "AXRole", "AXSubrole", "AXHidden", "AXChildren", "AXDescription", "AXTitle", "AXValue", "AXIdentifier",
            "AXEnabled", "AXMenuItemCmdChar", "AXMenuItemCmdModifiers",
        ])
        XCTAssertEqual(AXAttributePlan.focus.attributeNames, ["AXRole"])
        XCTAssertEqual(AXAttributePlan.screenTargetResolution.attributeNames, [
            "AXRole", "AXSubrole", "AXFrame", "AXPosition", "AXSize", "AXHidden", "AXDescription", "AXTitle", "AXValue",
            "AXIdentifier", "AXEnabled",
        ])
        XCTAssertEqual(AXAttributePlan.menuTargetResolution.attributeNames, [
            "AXRole", "AXChildren", "AXDescription", "AXTitle", "AXValue",
        ])
    }

    // MARK: - Private

    private func configuration(
        scope: AccessibilityScanScope,
        experimentalHeuristicsEnabled: Bool
    )
        -> AccessibilityScanConfiguration {
        AccessibilityScanConfiguration(
            scope: scope,
            maxDepth: 10,
            maxResults: 300,
            hintCharacters: "asdf",
            electronAccessibilityEnabled: false,
            experimentalHeuristicsEnabled: experimentalHeuristicsEnabled
        )
    }

    private func ordered(_ names: [String]) -> [String] {
        let canonicalOrder = AXAttributePlan.Attribute.allCases.map(\.rawValue)
        return canonicalOrder.filter(Set(names).contains)
    }
}
