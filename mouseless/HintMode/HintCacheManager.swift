//
//  HintCacheManager.swift
//  mouseless
//
//  Pre-scans clickable elements when app becomes active for instant hint mode
//

import Cocoa

// MARK: - HintCacheManager

@MainActor
final class HintCacheManager {
    // MARK: - Singleton

    static let shared = HintCacheManager()

    // MARK: - Internal

    /// Get cached elements if valid, nil otherwise
    func getCachedElements() -> [HintableElement]? {
        guard let cache = cachedResult,
              cache.bundleID == currentAppBundleID(),
              Date().timeIntervalSince(cache.timestamp) < cacheValiditySeconds else {
            return nil
        }
        logDebug(.hintMode, "Cache hit: \(cache.elements.count) elements")
        return cache.elements
    }

    /// Start watching for app activations
    func startWatching() {
        guard !isWatching else { return }
        isWatching = true

        // Watch for app activation
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(appDidActivate),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )

        // Initial scan for current app
        triggerBackgroundScan()

        logInfo(.hintMode, "HintCacheManager started watching")
    }

    func stopWatching() {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        isWatching = false
        cachedResult = nil
    }

    /// Force invalidate cache (e.g., after user interaction)
    func invalidateCache() {
        cachedResult = nil
    }

    // MARK: - Private

    private struct CachedScanResult {
        let elements: [HintableElement]
        let bundleID: String
        let timestamp: Date
    }

    private var cachedResult: CachedScanResult?
    private var isWatching = false
    private var isScanning = false
    private let scanner = ConcurrentAccessibilityScanner()
    private let cacheValiditySeconds: TimeInterval = 3.0 // Cache valid for 3 seconds

    private init() {}

    @objc private func appDidActivate(_ notification: Notification) {
        // Small delay to let app UI settle
        Task {
            try? await Task.sleep(nanoseconds: 100_000_000) // 100ms
            await triggerBackgroundScan()
        }
    }

    private func triggerBackgroundScan() {
        guard !isScanning else { return }

        let bundleID = currentAppBundleID()
        logDebug(.hintMode, "Pre-scanning for \(bundleID)")

        isScanning = true

        Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }

            let elements = await self.scanner.scanClickableElements()

            await MainActor.run {
                self.cachedResult = CachedScanResult(
                    elements: elements,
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
