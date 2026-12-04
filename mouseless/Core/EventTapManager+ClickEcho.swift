import Cocoa
import CoreGraphics

// MARK: - PendingClickEcho

/// The click Space posts while the router's click echo is armed, and where.
struct PendingClickEcho: Equatable {
    let click: MouseClick
    let location: GlobalPoint
}

// MARK: - EventTapManager + ClickEcho

/// Grid's last step on main: the commit click, then the click echo — Space within the system double-click interval
/// posts the next click of the same multi-click (click state 2, then 3), as a second mouse press would. The router
/// decides (it consumes that Space only, and any other key ends the echo); main posts and shows the countdown.
extension EventTapManager {
    /// Space/Return click where the pointer is (the cell center, or wherever nudging moved it); a position key clicks
    /// its sub-position. The intent (right-click, passed ⌘) comes from the modifiers held at the key-down.
    func commitGridClick(_ commit: GridCommit) {
        let base = settings.modeClickConfig.gridMode[Self.space].map { MouseClick($0) } ?? .left
        let click = commit.intent.click(base: base)
        let target: GlobalPoint =
            switch commit.target {
            case .pointer: mouseController.currentPosition
            case let .position(point): point
            }
        exitGridMode()
        let location = displayGeometry().clamp(target)
        performClick(click, at: location)
        offerClickEcho(after: click, at: location, from: commit.cell)
    }

    /// Router effect: Space inside the echo window.
    func applyClickEcho() {
        guard let echo = pendingClickEcho else {
            return
        }
        mouseController.click(echo.click, at: echo.location)
        pendingClickEcho = echo.click.echoed.map { PendingClickEcho(click: $0, location: echo.location) }
        clickEchoFeedback?.advance(next: pendingClickEcho?.click.count, interval: clickEchoInterval())
    }

    /// Router effect (another key, user mouse input) or teardown: the echo is over.
    func endClickEcho() {
        pendingClickEcho = nil
        clickEchoFeedback?.dismiss()
    }

    // MARK: - Private

    private static let space: UInt16 = 0x31

    /// Only left clicks echo: a right double-click means nothing, and a triple click is the last.
    private func offerClickEcho(after click: MouseClick, at location: GlobalPoint, from cell: GlobalRect) {
        let next = click.button == .left ? click.echoed : nil
        let interval = clickEchoInterval()
        pendingClickEcho = next.map { PendingClickEcho(click: $0, location: location) }
        if next != nil {
            router.armClickEcho(interval: interval, remaining: 3 - click.count)
        }
        clickEchoFeedback?.present(from: cell, to: location, next: next?.count, interval: interval)
    }
}
