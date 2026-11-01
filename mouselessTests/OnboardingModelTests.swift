@testable import mouseless
import XCTest

@MainActor
final class OnboardingModelTests: XCTestCase {
    func testPermissionStepRequiresRunningRuntime() {
        let model = OnboardingModel(step: .permission)

        XCTAssertFalse(model.canContinue(permissionStage: .needsAccessibility))
        XCTAssertFalse(model.canContinue(permissionStage: .eventTapUnavailable))
        XCTAssertTrue(model.canContinue(permissionStage: .ready))
    }

    func testPracticeRequiresRealHintSuccess() {
        let model = OnboardingModel(step: .practice)
        XCTAssertFalse(model.canContinue(permissionStage: .ready))

        model.practiceOutcome = .mouseClick
        XCTAssertFalse(model.canContinue(permissionStage: .ready))

        model.practiceOutcome = .success
        XCTAssertTrue(model.canContinue(permissionStage: .ready))
    }

    func testNavigationStaysInBounds() {
        let model = OnboardingModel(step: .welcome)
        model.goBack()
        XCTAssertEqual(model.step, .welcome)

        for _ in 0..<10 {
            model.goForward()
        }
        XCTAssertEqual(model.step, .done)
    }

    func testPracticeEvaluatorDistinguishesHintFromMouse() {
        var evaluator = PracticeEvaluator()
        let now = Date()

        XCTAssertEqual(evaluator.evaluate(isTarget: true, at: now), .mouseClick)

        evaluator.recordHintSelection(at: now)
        XCTAssertEqual(evaluator.evaluate(isTarget: false, at: now.addingTimeInterval(0.2)), .wrongTarget)

        evaluator.recordHintSelection(at: now)
        XCTAssertEqual(evaluator.evaluate(isTarget: true, at: now.addingTimeInterval(0.2)), .success)

        evaluator.recordHintSelection(at: now)
        XCTAssertEqual(evaluator.evaluate(isTarget: true, at: now.addingTimeInterval(5)), .mouseClick)
    }

    func testRightOptionIsRecommendedAndVoiceOverHidesItsOwnKeys() {
        for voiceOver in [false, true] {
            let recommended = ShortcutChoice.recommended(voiceOverEnabled: voiceOver)
            XCTAssertEqual(recommended, .rightOption)
            XCTAssertEqual(recommended.modifiers, .default)
            XCTAssertEqual(ShortcutChoice.choices(voiceOverEnabled: voiceOver).first, recommended)
        }
        XCTAssertFalse(ShortcutChoice.choices(voiceOverEnabled: true).contains(.controlOption))
        XCTAssertTrue(ShortcutChoice.choices(voiceOverEnabled: false).contains(.controlOption))
        XCTAssertEqual(ShortcutChoice.matching(.default), .rightOption)
        XCTAssertEqual(ShortcutChoice.matching(.legacyDefault), .eitherOption)
        XCTAssertEqual(ShortcutChoice.matching(ActivationModifierSet(keys: [.command, .option])), .custom)
    }

    func testActivationKeyProbe() {
        let rightOption = ActivationModifierSet.default
        XCTAssertEqual(ActivationKeyProbe.evaluate(rawFlags: 0x8_00_40, activation: rightOption), .recognized)
        XCTAssertEqual(ActivationKeyProbe.evaluate(rawFlags: 0x8_00_20, activation: rightOption), .otherSide)
        XCTAssertEqual(ActivationKeyProbe.evaluate(rawFlags: 0x18_00_48, activation: rightOption), .otherModifiers)
        XCTAssertNil(ActivationKeyProbe.evaluate(rawFlags: 0x1_00_00, activation: rightOption), "Caps Lock only")
        XCTAssertEqual(
            ActivationKeyProbe.evaluate(rawFlags: 0x8_00_20, activation: .legacyDefault),
            .recognized
        )
    }

    func testLaunchOptionsForceStep() throws {
        let suite = "OnboardingModelTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: "MouselessForceOnboarding")
        defaults.set("Practice", forKey: "MouselessOnboardingStep")

        let options = OnboardingLaunchOptions(defaults: defaults)

        XCTAssertTrue(options.forceOnboarding)
        XCTAssertEqual(options.initialStep, .practice)
    }
}
