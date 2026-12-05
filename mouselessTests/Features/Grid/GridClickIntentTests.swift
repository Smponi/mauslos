import CoreGraphics
@testable import mouseless
import XCTest

// MARK: - GridClickIntentTests

@MainActor
final class GridClickIntentTests: XCTestCase {
    func testControlRightClicksAndCommandIsPassed() {
        let rules = GridModifierRules(rightClick: .control, activation: .default)

        XCTAssertEqual(GridClickIntent(flags: .maskControl, rules: rules), GridClickIntent(isRightClick: true))
        XCTAssertEqual(
            GridClickIntent(flags: .maskCommand, rules: rules),
            GridClickIntent(passedModifiers: .maskCommand)
        )
        XCTAssertEqual(
            GridClickIntent(flags: [.maskShift, .maskAlternate], rules: rules),
            .plain,
            "⇧ is the nudge precision key, ⌥ the layer"
        )
    }

    func testActivationModifiersNeverMeanAnything() {
        let activation = ActivationModifierSet(keys: [.control, .option])
        let rules = GridModifierRules(rightClick: .control, activation: activation)

        XCTAssertNil(rules.rightClick, "a held layer would right-click every commit")
        XCTAssertEqual(GridClickIntent(flags: .maskControl, rules: rules), .plain)
    }

    func testCommandAsRightClickModifierIsNotAlsoPassed() {
        let rules = GridModifierRules(rightClick: .command, activation: .default)

        XCTAssertTrue(rules.passed.isEmpty)
        XCTAssertEqual(GridClickIntent(flags: .maskCommand, rules: rules), GridClickIntent(isRightClick: true))
    }

    func testRightClickReplacesTheBaseButtonAndCount() {
        let intent = GridClickIntent(isRightClick: true, passedModifiers: .maskCommand)

        XCTAssertEqual(
            intent.click(base: .double),
            MouseClick(button: .right, count: 1, modifiers: .maskCommand)
        )
    }

    func testStripShowsEveryOptionAndHighlightsTheHeldOne() {
        let rules = GridModifierRules(rightClick: .control, activation: .default)
        let strip = GridIntentStrip(rules: rules, intent: GridClickIntent(isRightClick: true))

        XCTAssertEqual(strip.segments.map(\.key), ["␣", "⌃", "⌘"])
        XCTAssertEqual(strip.segments.map(\.isActive), [false, true, false])
    }

    func testEchoedClickPostsOnlyTheNextClickState() throws {
        let second = try XCTUnwrap(MouseClick.left.echoed)
        let events = second.events(at: GlobalPoint(x: 1, y: 2))

        XCTAssertEqual(events.map(\.clickState), [2, 2])
        XCTAssertEqual(second.echoed?.events(at: GlobalPoint(x: 1, y: 2)).map(\.clickState), [3, 3])
        XCTAssertNil(MouseClick(count: 3).echoed)
    }
}
