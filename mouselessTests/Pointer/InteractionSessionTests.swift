import CoreGraphics
@testable import mouseless
import XCTest

// MARK: - InteractionSessionTests

@MainActor
final class InteractionSessionTests: XCTestCase {
    func testRepeatedBeginPostsOneDownAndPreservesOriginalSession() {
        let poster = RecordingDragEventPoster()
        let session = InteractionSession(eventPoster: poster)
        let originalPoint = GlobalPoint(x: 120, y: 240)
        let originalModifiers: CGEventFlags = [.maskCommand, .maskShift]

        session.beginDrag(at: originalPoint, modifiers: originalModifiers)
        session.beginDrag(at: GlobalPoint(x: 900, y: 700), modifiers: .maskAlternate)
        session.cleanup(reason: .ownerDeinitialized)

        XCTAssertEqual(poster.events, [
            DragMouseEvent(phase: .down, point: originalPoint, modifiers: originalModifiers),
            DragMouseEvent(phase: .up, point: originalPoint, modifiers: originalModifiers),
        ])
    }

    func testUpdateAndEndPreserveEventCoordinatesAndModifiers() {
        let poster = RecordingDragEventPoster()
        let session = InteractionSession(eventPoster: poster)
        let start = GlobalPoint(x: -80, y: 40)
        let target = GlobalPoint(x: 900, y: 920)
        let dragModifiers: CGEventFlags = [.maskCommand, .maskShift]
        let endModifiers: CGEventFlags = [.maskCommand]

        session.beginDrag(at: start, modifiers: dragModifiers)
        session.updateDrag(to: target)
        session.endDrag(at: target, modifiers: endModifiers)

        XCTAssertEqual(poster.events, [
            DragMouseEvent(phase: .down, point: start, modifiers: dragModifiers),
            DragMouseEvent(
                phase: .dragged,
                point: target,
                modifiers: dragModifiers,
                delta: CGVector(dx: 980, dy: 880)
            ),
            DragMouseEvent(phase: .up, point: target, modifiers: endModifiers),
        ])
        XCTAssertFalse(session.isDragging)
    }

    func testRepeatedEndAndCleanupAreHarmless() {
        let poster = RecordingDragEventPoster()
        let session = InteractionSession(eventPoster: poster)
        let point = GlobalPoint(x: 12, y: 34)

        XCTAssertFalse(session.endDrag(at: point, modifiers: []))
        session.beginDrag(at: point, modifiers: .maskControl)
        XCTAssertTrue(session.endDrag(at: point, modifiers: .maskControl))
        XCTAssertFalse(session.endDrag(at: point, modifiers: .maskControl))
        XCTAssertEqual(session.cleanup(reason: .appDisabled), .inactive)

        XCTAssertEqual(poster.events.map(\.phase), [.down, .up])
    }

    func testFailedCleanupRetainsDragUntilExactlyOneSuccessfulRelease() {
        let poster = RecordingDragEventPoster(results: [true, false, true])
        let session = InteractionSession(eventPoster: poster)
        let point = GlobalPoint(x: 50, y: 60)

        XCTAssertTrue(session.beginDrag(at: point, modifiers: .maskCommand))
        XCTAssertEqual(session.cleanup(reason: .appDisabled), .releaseFailed)
        XCTAssertTrue(session.isDragging)
        XCTAssertEqual(session.cleanup(reason: .appDisabled), .released)
        XCTAssertFalse(session.isDragging)
        XCTAssertEqual(session.cleanup(reason: .appDisabled), .inactive)

        XCTAssertEqual(poster.events.map(\.phase), [.down, .up])
        XCTAssertEqual(poster.attempts.map(\.phase), [.down, .up, .up])
    }
}

// MARK: - RecordingDragEventPoster

@MainActor
private final class RecordingDragEventPoster: DragEventPosting {
    // MARK: - Lifecycle

    init(results: [Bool] = []) {
        self.results = results
    }

    // MARK: - Internal

    private(set) var events: [DragMouseEvent] = []
    private(set) var attempts: [DragMouseEvent] = []

    func post(_ event: DragMouseEvent) -> Bool {
        attempts.append(event)
        let result = results.isEmpty ? true : results.removeFirst()
        if result {
            events.append(event)
        }
        return result
    }

    // MARK: - Private

    private var results: [Bool]
}
