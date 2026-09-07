import ApplicationServices
import Dispatch
import Foundation

// MARK: - AccessibilityChangeObserving

nonisolated protocol AccessibilityChangeObserving: Sendable {
    func watch(
        token: UUID,
        pid: pid_t,
        generation: UInt64,
        kind: AccessibilityObservationKind,
        onChange: @escaping @Sendable (AccessibilityChange) -> Void
    )
        async -> AccessibilityObservationStatus

    func stop(token: UUID, generation: UInt64) async
}

// MARK: - AccessibilityObservationStatus

nonisolated enum AccessibilityObservationStatus: Equatable, Sendable {
    case active
    case unavailable
    case superseded
}

// MARK: - AccessibilityObservationKind

nonisolated enum AccessibilityObservationKind {
    case structural
    case focus
    case hintPreparation
}

// MARK: - AccessibilityObservationContext

nonisolated private final class AccessibilityObservationContext: Sendable {
    // MARK: - Lifecycle

    init(onChange: @escaping @Sendable (AccessibilityChange) -> Void) {
        self.onChange = onChange
    }

    // MARK: - Internal

    let onChange: @Sendable (AccessibilityChange) -> Void
}

nonisolated private func accessibilityObserverCallback(
    _: AXObserver,
    _: AXUIElement,
    notification: CFString,
    context: UnsafeMutableRawPointer?
) {
    guard let context else {
        return
    }
    Unmanaged<AccessibilityObservationContext>
        .fromOpaque(context)
        .takeUnretainedValue()
        .onChange(AccessibilityChange(notification: notification))
}

// MARK: - SystemAccessibilityObserver

/// AXObserver setup/teardown shares the exact serial executor used by scans.
/// Live observer and application handles remain actor-confined.
actor SystemAccessibilityObserver: AccessibilityChangeObserving {
    // MARK: - Lifecycle

    init(executor: DispatchSerialQueue) {
        self.executor = executor
    }

    // MARK: - Internal

    nonisolated var unownedExecutor: UnownedSerialExecutor {
        executor.asUnownedSerialExecutor()
    }

    func watch(
        token: UUID,
        pid: pid_t,
        generation: UInt64,
        kind: AccessibilityObservationKind,
        onChange: @escaping @Sendable (AccessibilityChange) -> Void
    )
        -> AccessibilityObservationStatus {
        guard generation >= latestGenerations[token, default: 0] else {
            return .superseded
        }
        latestGenerations[token] = generation
        stopCurrentObservation(token: token)

        var observerValue: AXObserver?
        guard AXObserverCreate(pid, accessibilityObserverCallback, &observerValue) == .success,
              let observerValue
        else {
            return .unavailable
        }

        let context = Unmanaged.passRetained(AccessibilityObservationContext(onChange: onChange))
        let application = AXUIElementCreateApplication(pid)
        let contextPointer = context.toOpaque()
        var registrationCount = 0
        for notification in notifications(for: kind)
            where AXObserverAddNotification(observerValue, application, notification, contextPointer) == .success {
            registrationCount += 1
        }
        guard registrationCount > 0 else {
            context.release()
            return .unavailable
        }

        let source = AXObserverGetRunLoopSource(observerValue)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        CFRunLoopWakeUp(CFRunLoopGetMain())
        observations[token] = Observation(observer: observerValue, source: source, context: context)
        return .active
    }

    func stop(token: UUID, generation: UInt64) {
        guard generation >= latestGenerations[token, default: 0] else {
            return
        }
        latestGenerations[token] = generation
        stopCurrentObservation(token: token)
    }

    // MARK: - Private

    private struct Observation {
        let observer: AXObserver
        let source: CFRunLoopSource
        let context: Unmanaged<AccessibilityObservationContext>
    }

    nonisolated private let executor: DispatchSerialQueue
    private var latestGenerations: [UUID: UInt64] = [:]
    private var observations: [UUID: Observation] = [:]

    private func notifications(for kind: AccessibilityObservationKind) -> [CFString] {
        switch kind {
        case .structural:
            [
                kAXUIElementDestroyedNotification as CFString,
                kAXWindowMovedNotification as CFString,
                kAXWindowResizedNotification as CFString,
                kAXMenuOpenedNotification as CFString,
                kAXMenuClosedNotification as CFString,
                kAXFocusedUIElementChangedNotification as CFString,
            ]
        case .focus:
            [kAXFocusedUIElementChangedNotification as CFString]
        case .hintPreparation:
            [
                kAXFocusedWindowChangedNotification as CFString, kAXMainWindowChangedNotification as CFString,
                kAXWindowCreatedNotification as CFString, kAXUIElementDestroyedNotification as CFString,
                kAXWindowMovedNotification as CFString, kAXWindowResizedNotification as CFString,
                kAXLayoutChangedNotification as CFString, kAXValueChangedNotification as CFString,
                kAXSelectedChildrenChangedNotification as CFString, kAXFocusedUIElementChangedNotification as CFString,
                kAXMenuOpenedNotification as CFString, kAXMenuClosedNotification as CFString,
            ]
        }
    }

    private func stopCurrentObservation(token: UUID) {
        guard let observation = observations.removeValue(forKey: token) else {
            return
        }
        _ = observation.observer
        CFRunLoopRemoveSource(CFRunLoopGetMain(), observation.source, .defaultMode)
        CFRunLoopWakeUp(CFRunLoopGetMain())
        observation.context.release()
    }
}
