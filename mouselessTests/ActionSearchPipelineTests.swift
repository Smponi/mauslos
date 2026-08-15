@testable import mouseless
import XCTest

// MARK: - ActionSearchPipelineTests

final class ActionSearchPipelineTests: XCTestCase {
    // MARK: - Internal

    func testSearchPreservesMatchingRankingAndStableTieBreaks() async {
        let worker = ActionSearchWorker()
        let items = [
            makeItem(identity: "title-first", title: "AB", description: nil, breadcrumb: []),
            makeItem(identity: "title-second", title: "AB", description: nil, breadcrumb: []),
            makeItem(identity: "description", title: "ZZ", description: "AB", breadcrumb: []),
            makeItem(identity: "breadcrumb", title: "ZZ", description: nil, breadcrumb: ["AB"]),
        ]

        await worker.replaceItems(items, dataGeneration: 1)
        let response = await worker.search(ActionSearchRequest(
            dataGeneration: 1,
            queryGeneration: 1,
            query: "ab"
        ))

        XCTAssertEqual(
            response?.matches.map(\.item.target.identity.accessibilityIdentifier),
            ["title-first", "title-second", "description", "breadcrumb"]
        )
        XCTAssertEqual(response?.matches.map(\.score), [73, 73, 73, 36])
        XCTAssertEqual(response?.matches[0].matchedIndices, [0, 1])
        XCTAssertEqual(response?.matches[1].matchedIndices, [0, 1])
        XCTAssertEqual(response?.matches[2].matchedDescriptionIndices, [0, 1])
        XCTAssertEqual(response?.matches[3].matchedIndices, [])
        XCTAssertEqual(response?.matches[3].matchedDescriptionIndices, [])
    }

    // MARK: - Private

    private func makeItem(
        identity: String,
        title: String,
        description: String?,
        breadcrumb: [String]
    )
        -> ActionItem {
        let target = TargetSnapshot(
            id: UUID(),
            identity: TargetIdentity(
                pid: 1,
                role: "AXButton",
                subrole: "",
                accessibilityIdentifier: identity,
                expectedFrame: .zero,
                menuPath: []
            ),
            kind: .clickable,
            frame: .zero,
            hint: "a",
            label: identity,
            role: "AXButton",
            breadcrumb: [],
            shortcut: nil,
            isTextElement: false
        )
        return ActionItem(
            target: target,
            title: title,
            description: description,
            breadcrumb: breadcrumb,
            source: .hint,
            frame: .zero,
            shortcut: nil,
            displayText: identity,
            isTextElement: false
        )
    }
}
