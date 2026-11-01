import AppKit
@testable import mouseless
import XCTest

@MainActor
final class HintOverlayDrawingTests: XCTestCase {
    // MARK: - Internal

    func testIdenticalPresentationDoesNotScheduleAnotherDraw() {
        let view = makeView()
        let elements = [hint("aa", x: 30)]
        view.update(elements: elements, presentation: presentation(), containerFrame: view.bounds)
        view.displayIfNeeded()
        XCTAssertFalse(view.needsDisplay)

        view.update(elements: elements, presentation: presentation(), containerFrame: view.bounds)

        XCTAssertFalse(view.needsDisplay)
        view.update(elements: elements, presentation: presentation(selected: "aa"), containerFrame: view.bounds)
        XCTAssertTrue(view.needsDisplay || (view.layer?.needsDisplay() ?? false))
    }

    func testClearErasesPixelsAndInvalidatesOldBadges() throws {
        let view = makeView()
        view.update(elements: [hint("aa", x: 30)], presentation: presentation(), containerFrame: view.bounds)
        XCTAssertTrue(try hasPixels(snapshot(view), in: CGRect(x: 30, y: 30, width: 40, height: 40)))
        view.needsDisplay = false

        view.clear()

        XCTAssertTrue(view.needsDisplay)
        XCTAssertFalse(try hasPixels(snapshot(view), in: view.bounds))
    }

    func testPrefixFilteringAndNegativeDesktopOrigin() throws {
        let view = makeView()
        let container = CGRect(x: -1000, y: -200, width: 300, height: 160)
        let elements = [hint("aa", x: -970, y: -170), hint("bb", x: -820, y: -170)]
        view.update(elements: elements, presentation: presentation(typed: "a"), containerFrame: container)
        let bitmap = try snapshot(view)

        XCTAssertTrue(hasPixels(bitmap, in: CGRect(x: 20, y: 20, width: 60, height: 60)))
        XCTAssertFalse(hasPixels(bitmap, in: CGRect(x: 160, y: 20, width: 100, height: 60)))
    }

    func testTextSelectionHighlightsTargetExtent() throws {
        let view = makeView()
        let element = hint("aa", x: 30, text: true)
        view.update(
            elements: [element],
            presentation: presentation(selected: "aa", text: true),
            containerFrame: view.bounds
        )
        let bitmap = try snapshot(view)

        XCTAssertTrue(hasPixels(bitmap, in: CGRect(x: 105, y: 35, width: 10, height: 15)))
        view.update(elements: [element], presentation: presentation(), containerFrame: view.bounds)
        XCTAssertFalse(try hasPixels(snapshot(view), in: CGRect(x: 105, y: 35, width: 10, height: 15)))
    }

    func testReorderingOverlappingBadgesInvalidatesPaintOrder() {
        let view = makeView()
        let elements = [hint("aa", x: 30), hint("bb", x: 30)]
        view.update(elements: elements, presentation: presentation(selected: "aa"), containerFrame: view.bounds)
        view.needsDisplay = false

        view.update(
            elements: elements.reversed(),
            presentation: presentation(selected: "aa"),
            containerFrame: view.bounds
        )

        XCTAssertTrue(view.needsDisplay)
    }

    func testMovedAndRemovedTargetsScheduleRedraw() {
        let view = makeView()
        let original = hint("aa", x: 30)
        view.update(elements: [original], presentation: presentation(), containerFrame: view.bounds)
        view.needsDisplay = false
        let moved = HintableElement(
            id: original.id,
            frame: CGRect(x: 180, y: 30, width: 80, height: 30),
            hint: "aa",
            description: nil,
            displayText: nil,
            isTextElement: false,
            role: "AXButton"
        )
        view.update(elements: [moved], presentation: presentation(), containerFrame: view.bounds)
        XCTAssertTrue(view.needsDisplay)
        view.needsDisplay = false

        view.update(elements: [], presentation: presentation(), containerFrame: view.bounds)

        XCTAssertTrue(view.needsDisplay)
    }

    func testDismissKeepsPassiveDrawingViewAndClearsContent() throws {
        let window = HintOverlayWindow()
        let view = try XCTUnwrap(window.contentView as? HintOverlayDrawingView)
        view.update(elements: [hint("aa", x: 30)], presentation: presentation(), containerFrame: view.bounds)

        window.dismiss()

        XCTAssertTrue(window.contentView === view)
        XCTAssertTrue(window.ignoresMouseEvents)
        XCTAssertFalse(window.canBecomeKey)
        XCTAssertFalse(window.isVisible)
    }

    func testOverlayUsesOneWindowPerDisplayAndShowsOnlyDisplaysWithTargets() {
        let arrangement = DisplayArrangement.all[3] // external display above the primary
        let overlay = HintOverlay { arrangement.geometry }
        defer { overlay.dismiss() }
        let onExternal = hint("aa", x: 200, y: -700)

        overlay.showHints([onExternal])

        XCTAssertEqual(overlay.windows.map(\.frame), [DisplayArrangement.primary, arrangement.externalAppKit])
        XCTAssertFalse(overlay.windows[0].isVisible, "No targets on the primary display: nothing composited")
        XCTAssertTrue(overlay.windows[1].isVisible)
        XCTAssertTrue(overlay.windows.allSatisfy(\.ignoresMouseEvents))
    }

    func testOverlayReusesWindowsAndRebuildsWhenTheArrangementChanges() {
        var geometry = DisplayArrangement.all[0].geometry
        let overlay = HintOverlay { geometry }
        defer { overlay.dismiss() }
        overlay.showHints([hint("aa", x: 30)], present: false)
        let primaryWindow = overlay.windows[0]

        overlay.showHints([hint("aa", x: 40)], present: false)
        XCTAssertTrue(overlay.windows[0] === primaryWindow)

        geometry = DisplayGeometry(appKitFrames: [DisplayArrangement.primary]) // external unplugged
        overlay.showHints([hint("aa", x: 40)], present: false)
        XCTAssertEqual(overlay.windows.count, 1)
        XCTAssertTrue(overlay.windows[0] === primaryWindow)
    }

    // MARK: - Private

    private func makeView() -> HintOverlayDrawingView {
        let view = HintOverlayDrawingView()
        view.frame = CGRect(x: 0, y: 0, width: 300, height: 160)
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.contentView = view
        window.orderFrontRegardless()
        addTeardownBlock { @MainActor in
            window.orderOut(nil)
            window.close()
        }
        return view
    }

    private func hint(_ code: String, x: Int, y: Int = 30, text: Bool = false) -> HintableElement {
        HintableElement(
            frame: CGRect(x: x, y: y, width: 80, height: 30),
            hint: code,
            description: nil,
            displayText: nil,
            isTextElement: text,
            role: "AXButton"
        )
    }

    private func presentation(
        typed: String = "",
        selected: String? = nil,
        text: Bool = false
    )
        -> HintOverlayPresentation {
        HintOverlayPresentation(
            typed: typed,
            isContextMenu: false,
            selectedHint: selected,
            targetHint: nil,
            isDragging: false,
            selectedIsTextElement: text,
            hintLabelScale: 1
        )
    }

    private func snapshot(_ view: NSView) throws -> NSBitmapImageRep {
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return bitmap
    }

    private func hasPixels(_ bitmap: NSBitmapImageRep, in rect: CGRect) -> Bool {
        // Test snapshots use the backing scale chosen by AppKit, not necessarily one pixel per point.
        let scale = CGFloat(bitmap.pixelsWide) / 300
        for y in Int(rect.minY * scale)..<Int(rect.maxY * scale) {
            for x in Int(rect.minX * scale)..<Int(rect.maxX * scale)
                where (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.01 {
                return true
            }
        }
        return false
    }
}
