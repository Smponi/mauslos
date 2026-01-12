import Cocoa
import SwiftUI

// MARK: - VIMIndicatorStateObject

/// Observable state object for VIM indicator - enables efficient SwiftUI updates
@Observable
final class VIMIndicatorStateObject {
    var mode: VIMState = .insert
    var leaderKeys: [UInt16] = []
    var isVisible = true
}

// MARK: - VIMIndicatorWindow

/// Floating window for VIM mode indicator pill
final class VIMIndicatorWindow {
    // MARK: - Lifecycle

    init() {
        setupObservers()
    }

    deinit {
        if let observer = stateObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = leaderObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    // MARK: - Internal

    func show() {
        if window == nil {
            createWindow()
        }
        stateObject.isVisible = true
        window?.orderFrontRegardless()
    }

    func hide() {
        stateObject.isVisible = false
        window?.orderOut(nil)
    }

    func updateMode(_ mode: VIMState) {
        stateObject.mode = mode
        if case let .pending(seq) = mode {
            stateObject.leaderKeys = seq.keys
        } else {
            stateObject.leaderKeys = []
        }
        // No need to call updateWindow() - @Observable triggers SwiftUI update automatically
    }

    func updatePosition(_ position: VIMIndicatorPosition, monitor: VIMIndicatorMonitor) {
        guard let window else {
            return
        }

        let screen = targetScreen(for: monitor)
        let frame = calculateFrame(position: position, screen: screen)
        // Defer to avoid layout recursion
        DispatchQueue.main.async {
            window.setFrame(frame, display: false, animate: true)
        }
    }

    // MARK: - Private

    private var window: NSWindow?
    private var hostingView: NSHostingView<VIMIndicatorView>?
    private let stateObject = VIMIndicatorStateObject()
    private var stateObserver: NSObjectProtocol?
    private var leaderObserver: NSObjectProtocol?

    private func setupObservers() {
        stateObserver = NotificationCenter.default.addObserver(
            forName: .vimModeStateChanged,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            if let state = notification.userInfo?["state"] as? VIMState {
                self?.updateMode(state)
            }
        }

        leaderObserver = NotificationCenter.default.addObserver(
            forName: .vimLeaderSequenceUpdated,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            if let keys = notification.userInfo?["keys"] as? [UInt16] {
                self?.stateObject.leaderKeys = keys
                // @Observable triggers SwiftUI update automatically
            }
        }
    }

    private func createWindow() {
        let config = UserSettings.shared.vimModeConfig
        let screen = targetScreen(for: config.indicatorMonitor)
        let frame = calculateFrame(position: config.indicatorPosition, screen: screen)

        let window = NSWindow(
            contentRect: frame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )

        window.level = .floating
        window.isOpaque = false
        window.backgroundColor = .clear
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.hasShadow = true

        // Create hosting view once - SwiftUI updates via @Observable
        let view = VIMIndicatorView(stateObject: stateObject)
        hostingView = NSHostingView(rootView: view)
        window.contentView = hostingView

        self.window = window
    }

    private func targetScreen(for monitor: VIMIndicatorMonitor) -> NSScreen {
        switch monitor {
        case .primary:
            return NSScreen.main ?? NSScreen.screens.first ?? NSScreen()

        case .cursor:
            let mouseLocation = NSEvent.mouseLocation
            return NSScreen.screens.first { $0.frame.contains(mouseLocation) }
                ?? NSScreen.main ?? NSScreen()

        case .focused:
            if let keyWindow = NSApplication.shared.keyWindow {
                return NSScreen.screens.first { $0.frame.intersects(keyWindow.frame) }
                    ?? NSScreen.main ?? NSScreen()
            }
            return NSScreen.main ?? NSScreen()
        }
    }

    private func calculateFrame(position: VIMIndicatorPosition, screen: NSScreen) -> NSRect {
        let pillSize = CGSize(width: 120, height: 32)
        let margin: CGFloat = 20

        let x: CGFloat
        let y: CGFloat

        switch position {
        case .topLeft:
            x = screen.frame.minX + margin
            y = screen.frame.maxY - pillSize.height - margin - 25 // Below menu bar

        case .topCenter:
            x = screen.frame.midX - pillSize.width / 2
            y = screen.frame.maxY - pillSize.height - margin - 25

        case .topRight:
            x = screen.frame.maxX - pillSize.width - margin
            y = screen.frame.maxY - pillSize.height - margin - 25

        case .bottomLeft:
            x = screen.frame.minX + margin
            y = screen.frame.minY + margin

        case .bottomCenter:
            x = screen.frame.midX - pillSize.width / 2
            y = screen.frame.minY + margin

        case .bottomRight:
            x = screen.frame.maxX - pillSize.width - margin
            y = screen.frame.minY + margin
        }

        return NSRect(origin: CGPoint(x: x, y: y), size: pillSize)
    }
}
