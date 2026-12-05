import CoreGraphics

// MARK: - MouseClick

/// One click gesture: button × click count × modifiers. The only click description in the app; every mode builds one.
struct MouseClick: Equatable {
    // MARK: - Lifecycle

    /// `firstClickState` > 1 posts only the later pairs of a multi-click: the follow-up click of a click echo, whose
    /// earlier clicks were already posted (see `ClickEcho`).
    init(button: MouseButton = .left, count: Int = 1, modifiers: CGEventFlags = [], firstClickState: Int = 1) {
        self.button = button
        self.count = min(max(count, 1), 3)
        self.modifiers = modifiers
        self.firstClickState = min(max(firstClickState, 1), self.count)
    }

    init(_ config: ClickActionConfig) {
        self.init(button: config.mouseButton, count: config.clickType.rawValue, modifiers: config.modifierFlags)
    }

    // MARK: - Internal

    static let left = MouseClick()
    static let right = MouseClick(button: .right)
    static let double = MouseClick(count: 2)

    let button: MouseButton
    /// 1…3: single, double, triple.
    let count: Int
    let modifiers: CGEventFlags
    let firstClickState: Int

    /// The next click of a multi-click: same button and flags, one click state higher. Nil after a triple click.
    var echoed: MouseClick? {
        guard count < 3 else {
            return nil
        }
        return MouseClick(button: button, count: count + 1, modifiers: modifiers, firstClickState: count + 1)
    }

    /// Down/up pairs with `mouseEventClickState` 1…count, as a real double/triple click reports them. Pairs are never
    /// split by a delay: a down always has its up in the same batch, so no cancellation path can leave a button stuck.
    func events(at location: GlobalPoint) -> [SyntheticMouseEvent] {
        let types = button.eventTypes
        return (firstClickState...count).flatMap { clickState in
            [types.down, types.up].map { type in
                SyntheticMouseEvent(
                    type: type,
                    location: location,
                    button: button.cgButton,
                    buttonNumber: button.buttonNumber,
                    clickState: Int64(clickState),
                    flags: modifiers
                )
            }
        }
    }
}

// MARK: - ClickPolicy

/// Timing around synthesized clicks, shared by Hint, Grid, Action and the command layer.
nonisolated struct ClickPolicy: Equatable, Sendable {
    static let standard = ClickPolicy(hoverLead: .milliseconds(20))
    static let immediate = ClickPolicy(hoverLead: .zero)

    /// Between the `mouseMoved` that brings the pointer onto a new target and the button press. Web apps and AppKit
    /// tracking areas update hover state from that move (`mouseenter`, `:hover`, tracking-area enter) on their next
    /// run-loop turn; a click in the same instant can reach a handler that is not attached yet. 20 ms is one 60-Hz
    /// frame
    /// plus margin — imperceptible next to the scan and validation before it. Hover-*intent* menus with deliberate
    /// delays (≥ 100 ms) are not targeted. Clicks at the current position (command layer) have no lead.
    var hoverLead: Duration
}

// MARK: - SyntheticMouseEvent

/// Value form of one posted mouse event — what tests assert on.
nonisolated struct SyntheticMouseEvent: Equatable, Sendable {
    let type: CGEventType
    let location: GlobalPoint
    var button: CGMouseButton = .left
    /// Explicit `mouseEventButtonNumber` for buttons 4/5 (`otherMouse…` events default to 2, the middle button).
    var buttonNumber: Int64?
    var clickState: Int64 = 0
    var flags: CGEventFlags = []
    /// `mouseEventDeltaX/Y` of a move: games and some 3D views read deltas instead of locations.
    var delta: CGVector = .zero
}

// MARK: - SyntheticScrollEvent

nonisolated struct SyntheticScrollEvent: Equatable, Sendable {
    /// Pixel deltas; same signs as the old per-tick events (convention: docs/architecture/scroll-mode.md).
    let dx: Int32
    let dy: Int32
    /// nil: wherever the pointer is.
    let location: GlobalPoint?
}

// MARK: - MouselessEventMarker

/// Tags every event Mouseless posts (`eventSourceUserData`), so its own taps can tell output from user input: a
/// synthesized click or drag frame must never cancel the activation tap gesture (ADR 0011). The value is arbitrary
/// but fixed ("MLS" + 1); other apps' taps ignore the field.
nonisolated enum MouselessEventMarker {
    static let value: Int64 = 0x4D_4C_53_01

    static func mark(_ event: CGEvent) {
        event.setIntegerValueField(.eventSourceUserData, value: value)
    }

    static func isMarked(_ event: CGEvent) -> Bool {
        event.getIntegerValueField(.eventSourceUserData) == value
    }
}

// MARK: - MouseEventPosting

/// Seam between `MouseController` and Quartz Event Services; tests record instead of posting.
protocol MouseEventPosting: AnyObject {
    func post(_ events: [SyntheticMouseEvent])
    func post(_ scroll: SyntheticScrollEvent)
    /// The system cursor location (global).
    func cursorLocation() -> GlobalPoint
}

// MARK: - SystemMouseEventPoster

/// Posts at the HID level, as a real device would: events pass other apps' event taps and move the cursor.
final class SystemMouseEventPoster: MouseEventPosting {
    // MARK: - Internal

    func post(_ events: [SyntheticMouseEvent]) {
        for event in events {
            guard let cgEvent = makeEvent(event) else {
                // Without an event (no source in a broken session) at least keep the pointer where it should be.
                // A warp generates no hover and briefly suppresses local hardware events, so it is fallback only.
                if event.type == .mouseMoved {
                    CGWarpMouseCursorPosition(event.location.cgPoint)
                } else {
                    logError(.mouse, "Failed to create synthesized mouse event")
                }
                continue
            }
            MouselessEventMarker.mark(cgEvent)
            cgEvent.post(tap: .cghidEventTap)
        }
    }

    func post(_ scroll: SyntheticScrollEvent) {
        let event = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .pixel,
            wheelCount: 2,
            wheel1: scroll.dy,
            wheel2: scroll.dx,
            wheel3: 0
        )
        guard let event else {
            return
        }
        if let location = scroll.location {
            event.location = location.cgPoint
        }
        MouselessEventMarker.mark(event)
        event.post(tap: .cghidEventTap)
    }

    func cursorLocation() -> GlobalPoint {
        GlobalPoint(global: CGEvent(source: nil)?.location ?? .zero)
    }

    // MARK: - Private

    /// Reused: one event source per posted event would be an allocation per frame for nothing.
    private lazy var source = CGEventSource(stateID: .hidSystemState)

    private func makeEvent(_ event: SyntheticMouseEvent) -> CGEvent? {
        guard let source,
              let cgEvent = CGEvent(
                  mouseEventSource: source,
                  mouseType: event.type,
                  mouseCursorPosition: event.location.cgPoint,
                  mouseButton: event.button
              )
        else {
            return nil
        }
        // Explicit, so a held activation key (⌥) or precision ⇧ never leaks into the target app's hover or click.
        cgEvent.flags = event.flags
        if let buttonNumber = event.buttonNumber {
            cgEvent.setIntegerValueField(.mouseEventButtonNumber, value: buttonNumber)
        }
        if event.clickState > 0 {
            cgEvent.setIntegerValueField(.mouseEventClickState, value: event.clickState)
        }
        if event.delta != .zero {
            cgEvent.setIntegerValueField(.mouseEventDeltaX, value: Int64(event.delta.dx.rounded()))
            cgEvent.setIntegerValueField(.mouseEventDeltaY, value: Int64(event.delta.dy.rounded()))
        }
        return cgEvent
    }
}

extension MouseButton {
    /// `otherMouse…` events need the button number for 4/5; nil keeps CoreGraphics' default for the others.
    fileprivate var buttonNumber: Int64? {
        switch self {
        case .button4: 3
        case .button5: 4
        case .left,
             .right,
             .middle: nil
        }
    }
}
