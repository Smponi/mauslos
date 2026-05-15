//
//  UIChangeWatcher.swift
//  mouseless
//
//  Watches for UI changes via AXObserver to trigger smart cache invalidation
//

import ApplicationServices
import Cocoa

// MARK: - C Callback

// C callback for AXObserver - must be at file scope with nonisolated attribute
// swiftlint:disable:next modifier_order
private nonisolated func axObserverCallback(
    _: AXObserver,
    _: AXUIElement,
    _: CFString,
    refcon: UnsafeMutableRawPointer?
) {
    guard let refcon else {
        return
    }
    let watcher = Unmanaged<UIChangeWatcher>.fromOpaque(refcon).takeUnretainedValue()

    // Dispatch to main actor since callback comes from arbitrary thread
    Task { @MainActor in
        watcher.handleUIChange()
    }
}

// MARK: - UIChangeWatcher

@MainActor
final class UIChangeWatcher {
    // MARK: - Internal

    typealias ChangeCallback = @MainActor () -> Void

    func watch(pid: pid_t, onChange: @escaping ChangeCallback) {
        stopWatching()

        currentPID = pid
        self.onChange = onChange

        // Create observer - use file-scope callback
        var observerRef: AXObserver?
        let result = AXObserverCreate(pid, axObserverCallback, &observerRef)

        guard result == .success, let observer = observerRef else {
            logDebug(.hintMode, "UIChangeWatcher: Failed to create observer for pid \(pid)")
            return
        }

        self.observer = observer
        let appElement = AXUIElementCreateApplication(pid)

        // Structural-only notifications — value/selection changes (cursor blink, typing)
        // are irrelevant for hint cache and cause constant invalidation in editors
        let notifications: [CFString] = [
            kAXUIElementDestroyedNotification as CFString,
            kAXWindowMovedNotification as CFString,
            kAXWindowResizedNotification as CFString,
            kAXMenuOpenedNotification as CFString,
            kAXMenuClosedNotification as CFString,
            kAXFocusedUIElementChangedNotification as CFString,
        ]

        // Store self pointer for C callback
        let refcon = Unmanaged.passUnretained(self).toOpaque()

        for notification in notifications {
            AXObserverAddNotification(observer, appElement, notification, refcon)
        }

        // Add observer to run loop
        CFRunLoopAddSource(
            CFRunLoopGetMain(),
            AXObserverGetRunLoopSource(observer),
            .defaultMode
        )

        logDebug(.hintMode, "UIChangeWatcher: Started watching pid \(pid)")
    }

    func stopWatching() {
        guard let observer else {
            return
        }

        // Remove from run loop
        CFRunLoopRemoveSource(
            CFRunLoopGetMain(),
            AXObserverGetRunLoopSource(observer),
            .defaultMode
        )

        self.observer = nil
        currentPID = nil
        onChange = nil

        // Cancel pending debounce
        debounceTask?.cancel()
        debounceTask = nil

        logDebug(.hintMode, "UIChangeWatcher: Stopped watching")
    }

    // MARK: - Fileprivate

    fileprivate func handleUIChange() {
        // Debounce: cancel pending and schedule new
        debounceTask?.cancel()

        debounceTask = Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds: debounceInterval)
                onChange?()
                logDebug(.hintMode, "UIChangeWatcher: UI change detected, cache invalidated")
            } catch {
                // Task cancelled, ignore
            }
        }
    }

    // MARK: - Private

    private var observer: AXObserver?
    private var currentPID: pid_t?
    private var onChange: ChangeCallback?
    private var debounceTask: Task<Void, Never>?

    /// Debounce interval — 500ms prevents thrashing from rapid focus changes
    /// (tab switching, dialog open/close, etc.)
    private let debounceInterval: UInt64 = 500_000_000 // 500ms in nanoseconds
}
