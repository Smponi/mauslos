import CoreGraphics
@testable import mouseless
import XCTest

// MARK: - InteractionSessionTests

@MainActor
final class InteractionSessionTests: XCTestCase {
    func testRepeatedBeginPostsOneDownAndPreservesOriginalSession() {
        let poster = RecordingDragEventPoster()
        let session = InteractionSession(eventPoster: poster)
        let originalPoint = CGPoint(x: 120, y: 240)
        let originalModifiers: CGEventFlags = [.maskCommand, .maskShift]

        session.beginDrag(at: originalPoint, modifiers: originalModifiers)
        session.beginDrag(at: CGPoint(x: 900, y: 700), modifiers: .maskAlternate)
        session.cleanup(reason: .ownerDeinitialized)

        XCTAssertEqual(poster.events, [
            DragMouseEvent(phase: .down, point: originalPoint, modifiers: originalModifiers),
            DragMouseEvent(phase: .up, point: originalPoint, modifiers: originalModifiers),
        ])
    }

    func testUpdateAndEndPreserveEventCoordinatesAndModifiers() {
        let poster = RecordingDragEventPoster()
        let session = InteractionSession(eventPoster: poster)
        let start = CGPoint(x: -80, y: 40)
        let target = CGPoint(x: 900, y: 920)
        let dragModifiers: CGEventFlags = [.maskCommand, .maskShift]
        let endModifiers: CGEventFlags = [.maskCommand]

        session.beginDrag(at: start, modifiers: dragModifiers)
        session.updateDrag(to: target)
        session.endDrag(at: target, modifiers: endModifiers)

        XCTAssertEqual(poster.events, [
            DragMouseEvent(phase: .down, point: start, modifiers: dragModifiers),
            DragMouseEvent(phase: .dragged, point: target, modifiers: dragModifiers),
            DragMouseEvent(phase: .up, point: target, modifiers: endModifiers),
        ])
        XCTAssertFalse(session.isDragging)
    }

    func testRepeatedEndAndCleanupAreHarmless() {
        let poster = RecordingDragEventPoster()
        let session = InteractionSession(eventPoster: poster)
        let point = CGPoint(x: 12, y: 34)

        XCTAssertFalse(session.endDrag(at: point, modifiers: []))
        session.beginDrag(at: point, modifiers: .maskControl)
        XCTAssertTrue(session.endDrag(at: point, modifiers: .maskControl))
        XCTAssertFalse(session.endDrag(at: point, modifiers: .maskControl))
        XCTAssertFalse(session.cleanup(reason: .appDisabled))

        XCTAssertEqual(poster.events.map(\.phase), [.down, .up])
    }
}

// MARK: - RecordingDragEventPoster

@MainActor
private final class RecordingDragEventPoster: DragEventPosting {
    private(set) var events: [DragMouseEvent] = []

    func post(_ event: DragMouseEvent) -> Bool {
        events.append(event)
        return true
    }
}
