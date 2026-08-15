//
//  GridOverlayWindow.swift
//  mouseless
//
//  Optimized overlay window for Grid Mode display.
//  Uses @Observable for efficient updates without view recreation.
//

import Cocoa
import SwiftUI

@MainActor
final class GridOverlayWindow: NSWindow {
    // MARK: - Lifecycle

    convenience init() {
        self.init(layoutCache: .shared)
    }

    init(layoutCache: GridLayoutCache) {
        self.layoutCache = layoutCache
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
        config: GridConfiguration,
        state: GridModeState,
        selectedColumn: Int?,
        selectedRow: Int?
    ) {
        let screenFrame = config.screenFrame
        let screenSize = screenFrame.size
        guard let layoutKey = GridLayoutCacheKey(
            screenSize: screenSize,
            columns: config.columns,
            rows: config.rows
        )
        else {
            logWarn(.gridMode, "Grid configuration is outside the supported layout domain")
            return
        }

        // Only recreate layout if any geometry input changed.
        if currentLayoutKey != layoutKey {
            currentLayoutKey = layoutKey
            currentLayout = layoutCache.layout(for: layoutKey)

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

        setFrame(screenFrame, display: false)
        orderFrontRegardless()
    }

    func dismiss() {
        stateObject.isVisible = false
        orderOut(nil)
    }

    // MARK: - Private

    private let layoutCache: GridLayoutCache
    private var hostingView: NSHostingView<GridOverlayView>?
    private let stateObject = GridOverlayState()
    private var currentLayout: CachedGridLayout?
    private var currentLayoutKey: GridLayoutCacheKey?
}
