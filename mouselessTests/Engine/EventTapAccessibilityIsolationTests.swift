@testable import mouseless
import XCTest

// MARK: - EventTapAccessibilityIsolationTests

final class EventTapAccessibilityIsolationTests: XCTestCase {
    @MainActor
    func testSecureFieldCheckOnEventPathReadsOnlyCachedState() async {
        let access = FocusAccessFixture()
        let controller = VIMModeController(settings: UserSettings.shared, access: access)

        for _ in 0..<1000 {
            XCTAssertTrue(controller.checkSecureFieldFocus())
        }

        let readCount = await access.focusReadCount()
        XCTAssertEqual(readCount, 0)
    }

    @MainActor
    func testUnknownFocusDoesNotConsumeEnterNormalShortcut() async {
        let access = FocusAccessFixture()
        let controller = VIMModeController(settings: UserSettings.shared, access: access)

        let result = controller.handleKeyEvent(
            keyCode: 0x35,
            flags: .maskAlternate,
            isKeyDown: true
        )

        guard case .passThrough = result else {
            return XCTFail("Unknown focus must pass the activation shortcut through")
        }
        XCTAssertEqual(controller.state, .insert)
        let readCount = await access.focusReadCount()
        XCTAssertEqual(readCount, 0)
    }
}

// MARK: - FocusAccessFixture

private actor FocusAccessFixture: AccessibilityAccessing {
    // MARK: - Internal

    func scan(_ request: ScanRequest) -> ScanSnapshot {
        ScanSnapshot(
            pid: request.pid,
            generation: request.generation,
            targets: [],
            metrics: ScanMetrics(
                totalDurationNanoseconds: 0,
                firstUsefulResultNanoseconds: nil,
                visitedNodes: 0,
                axCalls: 0,
                axBatchCalls: 0,
                axRequestedAttributes: 0,
                resultCount: 0,
                mainThreadAXCalls: 0
            )
        )
    }

    func perform(_: TargetOperationRequest) -> TargetOperationResult {
        .unsupported
    }

    func focusedRole(for _: pid_t) -> String? {
        reads += 1
        return nil
    }

    func focusReadCount() -> Int {
        reads
    }

    // MARK: - Private

    private var reads = 0
}
