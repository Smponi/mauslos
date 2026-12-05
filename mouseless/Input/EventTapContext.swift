//
//  EventTapContext.swift
//  mouseless
//
//  What the two C tap callbacks reach through `refcon`: the router, the way back to main, the tap ports.
//

import CoreGraphics
import Dispatch
import Synchronization

// MARK: - EventTapHosting

nonisolated enum EventTapHosting: Equatable, Sendable {
    /// Own thread with its own run loop (default): decisions never wait for main (ADR 0011).
    case dedicatedThread
    /// Main run loop: only while experimental VIM is opted in — its state machine is MainActor and decides
    /// synchronously inside the routing pipeline (ADR 0005, ADR 0011).
    case mainRunLoop
}

// MARK: - TapPort

/// One tap's Mach port. `@unchecked Sendable`: a `CFMachPort` is a CF object whose retain/release,
/// `CGEventTapEnable` and `CFMachPortInvalidate` are thread-safe; the box is immutable after creation and the port
/// is only ever enabled, disabled or invalidated through it.
nonisolated final class TapPort: @unchecked Sendable {
    // MARK: - Lifecycle

    init(_ port: CFMachPort) {
        self.port = port
    }

    // MARK: - Internal

    let port: CFMachPort
}

// MARK: - EventTapFactory

/// Creates and switches the two taps. Production: Quartz Event Services. Lifecycle tests: plain Mach ports, so the
/// thread, run loop and teardown are real while no global event is ever seen (ADR 0010).
nonisolated protocol EventTapFactory: Sendable {
    /// Active filter for key down/up and flags changed.
    func makeKeyboardTap(callback: CGEventTapCallBack, refcon: UnsafeMutableRawPointer) -> CFMachPort?
    /// Listen-only: mouse buttons, drags, scroll. Never in the input path.
    func makeMouseTap(callback: CGEventTapCallBack, refcon: UnsafeMutableRawPointer) -> CFMachPort?
    func setEnabled(_ port: TapPort, _ enabled: Bool)
}

// MARK: - SystemEventTapFactory

nonisolated struct SystemEventTapFactory: EventTapFactory {
    static let keyboardMask: CGEventMask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue) |
        (1 << CGEventType.flagsChanged.rawValue)
    static let mouseMask: CGEventMask = (1 << CGEventType.scrollWheel.rawValue) |
        (1 << CGEventType.leftMouseDown.rawValue) | (1 << CGEventType.leftMouseUp.rawValue) |
        (1 << CGEventType.leftMouseDragged.rawValue) | (1 << CGEventType.rightMouseDown.rawValue) |
        (1 << CGEventType.otherMouseDown.rawValue)

    func makeKeyboardTap(callback: CGEventTapCallBack, refcon: UnsafeMutableRawPointer) -> CFMachPort? {
        CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: Self.keyboardMask, callback: callback, userInfo: refcon
        )
    }

    func makeMouseTap(callback: CGEventTapCallBack, refcon: UnsafeMutableRawPointer) -> CFMachPort? {
        CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
            eventsOfInterest: Self.mouseMask, callback: callback, userInfo: refcon
        )
    }

    func setEnabled(_ port: TapPort, _ enabled: Bool) {
        CGEvent.tapEnable(tap: port.port, enable: enabled)
    }
}

// MARK: - EventTapContext

/// One per installed tap pair. Retained by its `EventTapHost` (and by the tap thread while it runs), so `refcon`
/// stays valid for every callback that can still arrive.
nonisolated final class EventTapContext: Sendable {
    // MARK: - Lifecycle

    init(router: InputRoutingCore, relay: EventTapMainRelay, factory: any EventTapFactory, hosting: EventTapHosting) {
        self.router = router
        self.relay = relay
        self.factory = factory
        self.hosting = hosting
    }

    // MARK: - Internal

    static let keyboardCallback: CGEventTapCallBack = { _, type, event, refcon in
        guard let refcon else {
            return Unmanaged.passUnretained(event)
        }
        return Unmanaged<EventTapContext>.fromOpaque(refcon).takeUnretainedValue().handleKeyboard(type, event)
    }

    static let mouseCallback: CGEventTapCallBack = { _, type, event, refcon in
        if let refcon {
            Unmanaged<EventTapContext>.fromOpaque(refcon).takeUnretainedValue().handleMouse(type, event)
        }
        return Unmanaged.passUnretained(event)
    }

    let router: InputRoutingCore
    let relay: EventTapMainRelay
    let factory: any EventTapFactory
    let hosting: EventTapHosting

    func attach(keyboard: TapPort, mouse: TapPort) {
        ports.withLock { $0 = (keyboard, mouse) }
    }

    func detach() {
        ports.withLock { $0 = (nil, nil) }
    }

    /// Re-enables the keyboard tap after macOS disabled it (also the main path's entry).
    func reenableKeyboardTap() {
        if let keyboard = ports.withLock({ $0.keyboard }) {
            factory.setEnabled(keyboard, true)
        }
    }

    // MARK: - Private

    private let ports = Mutex<(keyboard: TapPort?, mouse: TapPort?)>((nil, nil))

    /// Keyboard: the only callback whose answer matters. On the tap thread it is the router's decision alone —
    /// one short lock, no main hop. On the main run loop (VIM) it is the full main pipeline.
    private func handleKeyboard(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if let reason = TapDisableReason(type) {
            reenableKeyboardTap()
            InputPipelineInstrumentation.tapDisabled(reason)
            router.tapWasDisabled(reason)
            return Unmanaged.passUnretained(event)
        }
        switch hosting {
        case .mainRunLoop:
            // Installed on the main run loop, so this callback runs on the main thread.
            return MainActor.assumeIsolated {
                relay.manager?.handleEvent(type: type, event: event) ?? Unmanaged.passUnretained(event)
            }
        case .dedicatedThread:
            let startedAt = DispatchTime.now().uptimeNanoseconds
            let interval = InputPipelineInstrumentation.callbackBegan()
            let decision = KeyInput(type: type, event: event).map(router.route) ?? .passThrough
            InputPipelineInstrumentation.callbackEnded(interval, startedAt: startedAt, consumed: decision == .consume)
            return decision == .consume ? nil : Unmanaged.passUnretained(event)
        }
    }

    /// Mouse: observation only. Gesture cancellation and coalesced preparation revocation, then return.
    private func handleMouse(_ type: CGEventType, _ event: CGEvent) {
        if let reason = TapDisableReason(type) {
            if let mouse = ports.withLock({ $0.mouse }) {
                factory.setEnabled(mouse, true)
            }
            InputPipelineInstrumentation.tapDisabled(reason)
            return
        }
        router.noteMouse(MouseInput(type: type, event: event))
    }
}
