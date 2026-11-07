//
//  EventTapHost.swift
//  mouseless
//
//  Installs and removes the tap pair: the keyboard filter and the listen-only mouse tap.
//

import CoreGraphics

// MARK: - EventTapHost

/// MainActor owner of one tap pair. `start` creates both taps disabled, hooks them into their run loop and
/// enables them last (Invariant 7: `running` only after the tap is enabled). `stop` never waits: it disables and
/// invalidates the ports; `waitUntilStopped` is the drain.
final class EventTapHost {
    // MARK: - Lifecycle

    init(context: EventTapContext) {
        self.context = context
    }

    // MARK: - Internal

    let context: EventTapContext

    var hosting: EventTapHosting {
        context.hosting
    }

    var isInstalled: Bool {
        ports != nil
    }

    func start() -> Bool {
        guard ports == nil else {
            return true
        }
        let factory = context.factory
        let refcon = Unmanaged.passUnretained(context).toOpaque()
        guard let keyboard = factory.makeKeyboardTap(callback: EventTapContext.keyboardCallback, refcon: refcon)
            .map(TapPort.init)
        else {
            return false
        }
        guard let mouse = factory.makeMouseTap(callback: EventTapContext.mouseCallback, refcon: refcon)
            .map(TapPort.init)
        else {
            CFMachPortInvalidate(keyboard.port)
            return false
        }
        // Taps are created enabled; nobody services them until their source runs.
        factory.setEnabled(keyboard, false)
        factory.setEnabled(mouse, false)
        for tap in [keyboard, mouse] {
            CFMachPortSetInvalidationCallBack(tap.port) { _, info in
                guard let info else {
                    return
                }
                Unmanaged<EventTapContext>.fromOpaque(info).takeUnretainedValue().relay.receiveInvalidation()
            }
        }
        context.attach(keyboard: keyboard, mouse: mouse)
        let sources = [keyboard, mouse].compactMap { CFMachPortCreateRunLoopSource(kCFAllocatorDefault, $0.port, 0) }
        guard sources.count == 2, install(sources) else {
            teardown(keyboard: keyboard, mouse: mouse)
            return false
        }
        self.sources = sources
        ports = (keyboard, mouse)
        factory.setEnabled(keyboard, true)
        factory.setEnabled(mouse, true)
        return true
    }

    /// Disables and invalidates both taps (no callback can start afterwards) and lets the run loop wind down.
    func stop() {
        guard let ports else {
            return
        }
        self.ports = nil
        teardown(keyboard: ports.keyboard, mouse: ports.mouse)
        for source in sources {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        sources = []
    }

    func waitUntilStopped() async {}

    // MARK: - Private

    private var ports: (keyboard: TapPort, mouse: TapPort)?
    private var sources: [CFRunLoopSource] = []

    private func install(_ sources: [CFRunLoopSource]) -> Bool {
        for source in sources {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
        return true
    }

    private func teardown(keyboard: TapPort, mouse: TapPort) {
        for tap in [keyboard, mouse] {
            CFMachPortSetInvalidationCallBack(tap.port, nil)
            context.factory.setEnabled(tap, false)
            CFMachPortInvalidate(tap.port)
        }
        context.detach()
    }
}
