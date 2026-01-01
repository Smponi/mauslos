//
//  GridOverlayWindow.swift
//  mouseless
//
//  Overlay window for Grid Mode display
//

import Cocoa
import SwiftUI

class GridOverlayWindow: NSWindow {

    init() {
        super.init(
            contentRect: NSScreen.main?.frame ?? .zero,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )

        self.level = NSWindow.Level(Int(CGWindowLevelForKey(.statusWindow)))
        self.isOpaque = false
        self.backgroundColor = .clear
        self.ignoresMouseEvents = true
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.canHide = false
    }

    func showGrid(
        config: GridConfiguration,
        state: GridModeState,
        selectedColumn: Int?,
        selectedRow: Int?
    ) {
        guard let screen = NSScreen.main else { return }
        setFrame(screen.frame, display: true)

        contentView = NSHostingView(
            rootView: GridOverlayView(
                config: config,
                state: state,
                selectedColumn: selectedColumn,
                selectedRow: selectedRow
            )
        )
        orderFrontRegardless()
    }

    func dismiss() {
        orderOut(nil)
    }
}
