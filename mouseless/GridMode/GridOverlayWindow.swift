//
//  GridOverlayWindow.swift
//  mouseless
//
//  Optimized overlay window for Grid Mode display.
//  Uses @Observable for efficient updates without view recreation.
//

import Cocoa
import SwiftUI

class GridOverlayWindow: NSWindow {
    // MARK: - Lifecycle

    init() {
        super.init(
            contentRect: NSScreen.main?.frame ?? .zero,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )

        level = NSWindow.Level(Int(CGWindowLevelForKey(.statusWindow)))
        isOpaque = false
        backgroundColor = .clear
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        canHide = false
    }

    // MARK: - Internal

    func showGrid(
        config _: GridConfiguration,
        state: GridModeState,
        selectedColumn: Int?,
        selectedRow: Int?
    ) {
        guard let screen = NSScreen.main else {
            return
        }
        let screenSize = screen.frame.size

        // Only recreate layout if screen size changed
        if currentScreenSize != screenSize {
            currentScreenSize = screenSize
            currentLayout = GridLayoutCache.shared.layout(for: screenSize)

            // Recreate hosting view with new layout
            if let layout = currentLayout {
                let view = GridOverlayView(stateObject: stateObject, layout: layout)
                hostingView = NSHostingView(rootView: view)
                contentView = hostingView
            }
        }

        // Update state (triggers SwiftUI update via @Observable)
        stateObject.state = state
        stateObject.selectedColumn = selectedColumn
        stateObject.selectedRow = selectedRow
        stateObject.isVisible = true

        setFrame(screen.frame, display: false)
        orderFrontRegardless()
    }

    func dismiss() {
        stateObject.isVisible = false
        orderOut(nil)
    }

    // MARK: - Private

    private var hostingView: NSHostingView<GridOverlayView>?
    private let stateObject = GridOverlayState()
    private var currentLayout: CachedGridLayout?
    private var currentScreenSize: CGSize?
}
