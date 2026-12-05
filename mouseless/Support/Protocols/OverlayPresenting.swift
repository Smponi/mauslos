//
//  OverlayPresenting.swift
//  mouseless
//
//  How a keyboard-focused overlay panel is put on screen.
//

import AppKit

// MARK: - OverlayPresenting

/// Puts a panel on screen that should receive keyboard input. Production asks the window server for key status.
/// Key status depends on the whole desktop (a locked screen, a headless runner, another app's window), so hermetic
/// tests substitute a presenter that only orders the panel in (ADR 0010).
protocol OverlayPresenting {
    func presentAsKey(_ window: NSWindow)
}

// MARK: - SystemOverlayPresenter

struct SystemOverlayPresenter: OverlayPresenting {
    func presentAsKey(_ window: NSWindow) {
        window.makeKeyAndOrderFront(nil)
    }
}
