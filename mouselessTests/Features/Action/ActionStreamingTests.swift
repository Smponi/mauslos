import AppKit
@testable import mouseless
import XCTest

// MARK: - ActionStreamingTests

final class ActionStreamingTests: XCTestCase {
    // MARK: - Internal

    @MainActor
    func testNativeReturnAndShiftReturnExecuteSelectedTarget() async throws {
        for (keyCode, contextMenu) in [(UInt16(36), false), (36, true), (76, false), (76, true)] {
            let access = StreamingActionAccess()
            let mouse = MockMouseController()
            let controller = ActionModeController(
                access: access,
                workspace: StreamingWorkspace(),
                mouse: mouse,
                desktop: .fixture
            )
            controller.activate()
            defer { controller.shutdown() }
            await access.emit([actionTarget("File.swift")], complete: true)
            await controller.drain()
            let window = try XCTUnwrap(controller.overlayWindow)
            let characters = keyCode == 76 ? "\u{3}" : "\r"
            let event = try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: contextMenu ? .shift : [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: characters,
                charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode
            ))
            NSApp.postEvent(event, atStart: true)
            let nextEvent = try XCTUnwrap(NSApp.nextEvent(
                matching: .keyDown, until: Date(), inMode: .default, dequeue: true
            ))
            XCTAssertEqual(NSApp.currentEvent?.modifierFlags.contains(.shift), contextMenu)
            window.sendEvent(nextEvent)
            await controller.drain()
            XCTAssertFalse(controller.isActive)
            XCTAssertEqual(mouse.clickCallCount, contextMenu ? 0 : 1)
            XCTAssertEqual(mouse.rightClickCallCount, contextMenu ? 1 : 0)
        }
    }

    @MainActor
    func testNativeNavigationAndEscape() async throws {
        let access = StreamingActionAccess()
        let controller = ActionModeController(access: access, workspace: StreamingWorkspace(), desktop: .fixture)
        controller.activate()
        defer { controller.shutdown() }
        await access.emit([actionTarget("First"), actionTarget("Second")], complete: true)
        await controller.drain()
        let window = try XCTUnwrap(controller.overlayWindow)
        let editor = try XCTUnwrap(window.firstResponder as? NSTextView)
        editor.doCommand(by: #selector(NSResponder.moveDown(_:)))
        XCTAssertEqual(controller.selectedIndex, 1)
        editor.doCommand(by: #selector(NSResponder.insertTab(_:)))
        XCTAssertEqual(controller.selectedIndex, 0)
        editor.doCommand(by: #selector(NSResponder.insertBacktab(_:)))
        XCTAssertEqual(controller.selectedIndex, 1)
        editor.doCommand(by: #selector(NSResponder.moveUp(_:)))
        XCTAssertEqual(controller.selectedIndex, 0)
        editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        XCTAssertFalse(controller.isActive)
        XCTAssertFalse(window.isVisible)
    }

    @MainActor
    func testOpeningAndStreamingDoNotHighlightUntilUserSearchesOrNavigates() async throws {
        let previousWindows = Set(NSApplication.shared.windows.map(\.windowNumber))
        let access = StreamingActionAccess()
        let desktop = ActionModeDesktop.fixture
        let controller = ActionModeController(
            settings: MockSettings(),
            access: access,
            workspace: StreamingWorkspace(),
            desktop: desktop
        )
        controller.activate()
        defer { controller.shutdown() }
        let target = actionTarget("Editor", text: true)
        await access.emit([target], complete: false)
        try await waitUntil { controller.filteredItems.count == 1 }
        let frame = try XCTUnwrap(target.frame)
        // The controller lays its overlays out on the fixture desktop, so look the display up there too — the real
        // screens would only match while the main display happens to be fixture-sized.
        let display = try XCTUnwrap(desktop.displays().nearestDisplay(to: GlobalRect(global: frame).center))
        // One overlay window per display: sample the one covering the target.
        let window = try XCTUnwrap(NSApplication.shared.windows.first {
            $0 is HintOverlayWindow && !previousWindows.contains($0.windowNumber)
                && $0.frame == display.appKitFrame.cgRect
        })
        let view = try XCTUnwrap(window.contentView)
        let localFrame = display.frame.localRect(of: GlobalRect(global: frame))
        let sample = CGRect(x: localFrame.maxX - 8, y: localFrame.midY, width: 2, height: 2)
        func hasHighlight() throws -> Bool {
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: sample))
            view.cacheDisplay(in: sample, to: bitmap)
            return (bitmap.colorAt(x: 0, y: 0)?.alphaComponent ?? 0) > 0.01
        }
        XCTAssertFalse(try hasHighlight(), "Opening must not highlight the first streamed target")
        await access.emit([target], complete: true)
        await controller.drain()
        XCTAssertFalse(try hasHighlight(), "Completing discovery must not highlight a target")
        controller.updateQuery("Editor")
        await controller.drain()
        XCTAssertTrue(try hasHighlight(), "Search matches should still be highlighted")
        controller.updateQuery("")
        await controller.drain()
        XCTAssertFalse(try hasHighlight())
        controller.selectNext()
        XCTAssertTrue(try hasHighlight(), "Explicit keyboard navigation should highlight the selection")
    }

    @MainActor
    func testEarlyQueryFindsPartialResultsAndKeepsSelectionAcrossBatches() async throws {
        let access = StreamingActionAccess()
        let search = LatestActionSearchCoordinator()
        let controller = ActionModeController(
            access: access,
            workspace: StreamingWorkspace(),
            searchCoordinator: search,
            desktop: .fixture
        )
        controller.activate()
        controller.updateQuery("file")
        let first = actionTarget("File.swift", hint: "aaa")
        let second = actionTarget("FileTests.swift", hint: "aas")
        await access.emit([first], complete: false)
        try await waitUntil { controller.filteredItems.count == 1 }
        XCTAssertTrue(controller.isLoading)
        XCTAssertEqual(controller.query, "file")
        XCTAssertEqual(controller.filteredItems.first?.item.target.id, first.id)
        await access.emit([second, first], complete: false)
        try await waitUntil { controller.items.count == 2 }
        await search.drain()
        XCTAssertEqual(controller.filteredItems[controller.selectedIndex].item.target.id, first.id)
        await access.emit([second, first], complete: true)
        await controller.drain()
        XCTAssertFalse(controller.isLoading)
        controller.shutdown()
    }

    @MainActor
    func testPartialUIResultUsesValidatedMouseClickBeforeScanCompletes() async throws {
        for contextMenu in [false, true] {
            let access = StreamingActionAccess()
            let mouse = MockMouseController()
            let controller = ActionModeController(
                access: access,
                workspace: StreamingWorkspace(),
                mouse: mouse,
                desktop: .fixture
            )
            controller.activate()
            await access.emit([actionTarget("File.swift")], complete: false)
            try await waitUntil { controller.filteredItems.count == 1 }
            XCTAssertTrue(controller.isLoading)
            if contextMenu {
                controller.executeSelectedContextMenu()
            } else {
                controller.executeSelected()
            }
            // Hover first, click after the policy's hover lead.
            try await waitUntil { mouse.clicks.count == 1 }
            XCTAssertEqual(mouse.moveToCalledWith, [GlobalPoint(x: 60, y: 35)])
            XCTAssertEqual(mouse.clickCallCount, contextMenu ? 0 : 1)
            XCTAssertEqual(mouse.rightClickCallCount, contextMenu ? 1 : 0)
            let operations = await access.operations
            XCTAssertEqual(operations, [.validate])
            await access.finish()
            await controller.drain()
        }
    }

    @MainActor
    func testEnterCannotExecutePreviousQueryOrRemovedTarget() async throws {
        let access = StreamingActionAccess()
        let search = LatestActionSearchCoordinator()
        let controller = ActionModeController(
            access: access,
            workspace: StreamingWorkspace(),
            searchCoordinator: search,
            desktop: .fixture
        )
        controller.activate()
        await access.emit([actionTarget("File.swift")], complete: false)
        try await waitUntil { controller.filteredItems.count == 1 }
        controller.updateQuery("missing")
        controller.executeSelected()
        XCTAssertTrue(controller.isActive)
        await search.drain()
        controller.updateQuery("")
        try await waitUntil { controller.filteredItems.count == 1 }
        await access.emit([], complete: false)
        try await waitUntil { controller.items.isEmpty }
        controller.executeSelected()
        XCTAssertTrue(controller.isActive)
        let operations = await access.operations
        XCTAssertTrue(operations.isEmpty)
        controller.shutdown()
        await access.finish()
        await controller.drain()
    }

    @MainActor
    func testStaleValidationNeverClicksAndMenuStillUsesAXPress() async {
        for menu in [false, true] {
            let access = StreamingActionAccess(result: .staleTarget)
            let mouse = MockMouseController()
            let controller = ActionModeController(
                access: access,
                workspace: StreamingWorkspace(),
                mouse: mouse,
                desktop: .fixture
            )
            controller.activate()
            await access.emit([actionTarget("Open", menu: menu)], complete: true)
            await controller.drain()
            controller.executeSelected()
            await controller.drain()
            let operations = await access.operations
            XCTAssertEqual(operations, [menu ? .press : .validate])
            XCTAssertEqual(mouse.clickCallCount, 0)
            XCTAssertEqual(mouse.moveToCallCount, 0)
        }
    }

    @MainActor
    func testRenderedRowClickKeepsItsTargetAfterStreamingReordersResults() async throws {
        let access = StreamingActionAccess()
        let controller = ActionModeController(
            access: access,
            workspace: StreamingWorkspace(),
            mouse: MockMouseController(),
            desktop: .fixture
        )
        controller.activate()
        let file = actionTarget("File.swift")
        await access.emit([file], complete: false)
        try await waitUntil { controller.filteredItems.count == 1 }
        let displayedRow = try XCTUnwrap(controller.filteredItems.first)
        let click = controller.selectionAction(for: displayedRow.item)
        await access.emit([actionTarget("Open", menu: true), file], complete: true)
        await controller.drain()
        XCTAssertEqual(controller.filteredItems.first?.item.source, .menu)
        click()
        await controller.drain()
        let targets = await access.executedTargetIDs
        XCTAssertEqual(targets, [file.id])
    }

    @MainActor
    func testRenderedRowClickCannotExecuteReplacementAtSameIndex() async throws {
        let access = StreamingActionAccess()
        let controller = ActionModeController(
            access: access,
            workspace: StreamingWorkspace(),
            mouse: MockMouseController(),
            desktop: .fixture
        )
        controller.activate()
        await access.emit([actionTarget("File.swift")], complete: false)
        try await waitUntil { controller.filteredItems.count == 1 }
        let displayedRow = try XCTUnwrap(controller.filteredItems.first)
        let click = controller.selectionAction(for: displayedRow.item)
        await access.emit([actionTarget("Other.swift")], complete: true)
        await controller.drain()
        click()
        await controller.drain()
        let operations = await access.operations
        XCTAssertTrue(operations.isEmpty)
        XCTAssertTrue(controller.isActive)
        controller.shutdown()
    }

    @MainActor
    func testRenderedRowClickCannotOutliveItsSearchQuery() async throws {
        let access = StreamingActionAccess()
        let controller = ActionModeController(
            access: access,
            workspace: StreamingWorkspace(),
            mouse: MockMouseController(),
            desktop: .fixture
        )
        controller.activate()
        await access.emit([actionTarget("File.swift")], complete: true)
        await controller.drain()
        let displayedRow = try XCTUnwrap(controller.filteredItems.first)
        let click = controller.selectionAction(for: displayedRow.item)
        controller.updateQuery("file")
        await controller.drain()
        XCTAssertEqual(controller.filteredItems.first?.id, displayedRow.id)
        click()
        await controller.drain()
        let operations = await access.operations
        XCTAssertTrue(operations.isEmpty)
        XCTAssertTrue(controller.isActive)
        controller.shutdown()
    }

    // MARK: - Private

    private func actionTarget(
        _ label: String, hint: String = "aaa", menu: Bool = false, text: Bool = false
    )
        -> TargetSnapshot {
        let frame = CGRect(x: 20, y: 20, width: 80, height: 30)
        return TargetSnapshot(
            id: UUID(), identity: TargetIdentity(
                pid: 42,
                role: menu ? "AXMenuItem" : "AXOutlineRow",
                subrole: "",
                accessibilityIdentifier: label,
                expectedFrame: menu ? nil : frame,
                menuPath: menu ? [label] : []
            ),
            kind: menu ? .menuItem : .clickable, frame: menu ? nil : frame, hint: menu ? "" : hint,
            label: label, role: menu ? "AXMenuItem" : "AXOutlineRow", breadcrumb: [], shortcut: nil,
            isTextElement: text
        )
    }
}

// MARK: - StreamingWorkspace

@MainActor
private struct StreamingWorkspace: HermeticWorkspace {
    func frontmostApplication() -> RunningApplicationSnapshot? {
        RunningApplicationSnapshot(pid: 42, bundleIdentifier: "test.streaming")
    }
}

// MARK: - StreamingActionAccess

private actor StreamingActionAccess: AccessibilityAccessing {
    // MARK: - Lifecycle

    init(result: TargetOperationResult = .valid(frame: CGRect(x: 20, y: 20, width: 80, height: 30))) {
        self.result = result
    }

    // MARK: - Internal

    var operations: [TargetOperation] = []
    var executedTargetIDs: [UUID] = []

    nonisolated func scanUpdates(_ request: ScanRequest) -> AccessibilityScanStream {
        AccessibilityScanStream { publish in await self.run(request, publish: publish) }
    }

    func scan(_: ScanRequest) throws -> ScanSnapshot {
        throw AccessibilityScanError.cancelled
    }

    func focusedRole(for _: pid_t) -> String? {
        nil
    }

    func perform(_ request: TargetOperationRequest) -> TargetOperationResult {
        operations.append(request.operation)
        executedTargetIDs.append(request.target.id)
        return result
    }

    func emit(_ targets: [TargetSnapshot], complete: Bool) async {
        if request == nil {
            await withCheckedContinuation { ready.append($0) }
        }
        guard let request else {
            return
        }
        publish?(ScanSnapshot(
            pid: request.pid,
            generation: request.generation,
            targets: targets,
            metrics: ScanMetrics(
                totalDurationNanoseconds: 0,
                firstUsefulResultNanoseconds: 0,
                visitedNodes: targets.count,
                axCalls: 0,
                axBatchCalls: 0,
                axRequestedAttributes: 0,
                resultCount: targets.count,
                mainThreadAXCalls: 0
            ),
            isComplete: complete
        ))
        if complete {
            finish()
        }
    }

    func finish() {
        pending?.resume()
        pending = nil
    }

    // MARK: - Private

    private let result: TargetOperationResult
    private var request: ScanRequest?
    private var publish: (@Sendable (ScanSnapshot) -> Void)?
    private var pending: CheckedContinuation<Void, Never>?
    private var ready: [CheckedContinuation<Void, Never>] = []

    private func run(_ request: ScanRequest, publish: @escaping @Sendable (ScanSnapshot) -> Void) async {
        self.request = request
        self.publish = publish
        await withCheckedContinuation { continuation in
            pending = continuation
            ready.forEach { $0.resume() }
            ready = []
        }
    }
}
