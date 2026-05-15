//
//  HintCacheManager.swift
//  mouseless
//
//  Pre-scans clickable elements when app becomes active for instant hint mode
//  Uses AXObserver for smart cache invalidation on UI changes
//

import Cocoa

// MARK: - HintCacheManager

@MainActor
final class HintCacheManager {
    // MARK: - Lifecycle

    private init() {}

    // MARK: - Internal

    // MARK: - Singleton

    static let shared = HintCacheManager()

    /// Get cached elements if valid, otherwise an empty result.
    func getCachedElements() -> [HintableElement] {
        guard let cache = cachedResult,
              cache.bundleID == currentAppBundleID(),
              Date().timeIntervalSince(cache.timestamp) < cacheValiditySeconds
        else {
            return []
        }
        logDebug(.hintMode, "Cache hit: \(cache.elements.count) elements")
        return cache.elements
    }

    /// Get lightweight cached entries (for memory-efficient storage)
    /// Use this when you only need frame/hint/description for display
    func getCachedEntries() -> [CachedHintEntry] {
        guard let cache = cachedResult,
              cache.bundleID == currentAppBundleID(),
              Date().timeIntervalSince(cache.timestamp) < cacheValiditySeconds
        else {
            return []
        }
        return cache.entries
    }

    /// Start watching for app activations
    func startWatching() {
        guard !isWatching else {
            return
        }
        isWatching = true

        // Watch for app activation
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(appDidActivate),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )

        // Start watching current app for UI changes (if enabled)
        if UserSettings.shared.uiChangeWatcherEnabled,
           let currentApp = NSWorkspace.shared.frontmostApplication {
            uiWatcher.watch(pid: currentApp.processIdentifier) { [weak self] in
                self?.handleUIChange()
            }
        }

        // Initial scan for current app
        triggerBackgroundScan()

        logInfo(.hintMode, "HintCacheManager started watching")
    }

    func stopWatching() {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        uiWatcher.stopWatching()
        isWatching = false
        cachedResult = nil
    }

    /// Force invalidate cache (e.g., after user interaction)
    func invalidateCache() {
        cachedResult = nil
        logDebug(.hintMode, "Cache invalidated")
    }

    // MARK: - Private

    private struct CachedScanResult {
        let elements: [HintableElement]
        let entries: [CachedHintEntry] // Lightweight version for memory efficiency
        let bundleID: String
        let timestamp: Date
    }

    private var cachedResult: CachedScanResult?
    private var isWatching = false
    private var isScanning = false
    private let scanner = ConcurrentAccessibilityScanner()
    private let uiWatcher = UIChangeWatcher()

    /// Cache valid for 30 seconds (UIChangeWatcher handles invalidation on UI changes)
    /// Falls back to TTL if AXObserver fails to attach
    private let cacheValiditySeconds: TimeInterval = 30.0

    @objc
    private func appDidActivate(_ notification: Notification) {
        guard let app = (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication) else {
            return
        }

        // Start watching this app for UI changes (if enabled)
        if UserSettings.shared.uiChangeWatcherEnabled {
            uiWatcher.watch(pid: app.processIdentifier) { [weak self] in
                self?.handleUIChange()
            }
        }

        // Small delay to let app UI settle
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 100_000_000) // 100ms
            triggerBackgroundScan()
        }
    }

    private func handleUIChange() {
        // Invalidate cache and trigger rescan
        invalidateCache()
        triggerBackgroundScan()
    }

    private func triggerBackgroundScan() {
        guard !isScanning else {
            return
        }

        let bundleID = currentAppBundleID()
        logDebug(.hintMode, "Pre-scanning for \(bundleID)")

        isScanning = true

        Task.detached(priority: .utility) { [weak self] in
            guard let self else {
                return
            }

            let elements = await scanner.scanClickableElements()

            await MainActor.run {
                // Create lightweight cache entries (drops AXUIElement refs for memory)
                let entries = elements.map { $0.toCachedEntry() }

                self.cachedResult = CachedScanResult(
                    elements: elements,
                    entries: entries,
                    bundleID: bundleID,
                    timestamp: Date()
                )
                self.isScanning = false
                logDebug(.hintMode, "Pre-scan complete: \(elements.count) elements for \(bundleID)")
            }
        }
    }

    private func currentAppBundleID() -> String {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "unknown"
    }
}
