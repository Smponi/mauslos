import Cocoa

/// PID-bound value cache. A generation guard owns scan lifecycle; a late result
/// can never replace the cache for a newer frontmost application.
@MainActor
final class HintCacheManager {
    // MARK: - Lifecycle

    private init(
        access: (any AccessibilityAccessing)? = nil,
        workspace: (any WorkspaceApplicationProviding)? = nil
    ) {
        self.access = access ?? AccessibilityRuntime.shared.access
        self.workspace = workspace ?? AccessibilityRuntime.shared.workspace
    }

    // MARK: - Internal

    static let shared = HintCacheManager()

    func getCachedElements(for pid: pid_t) -> [HintableElement] {
        guard let cache = cachedResult,
              cache.pid == pid,
              Date().timeIntervalSince(cache.timestamp) < cacheValiditySeconds
        else {
            return []
        }
        logDebug(.hintMode, "Cache hit: \(cache.elements.count) elements")
        return cache.elements
    }

    func refresh(application: RunningApplicationSnapshot) {
        triggerBackgroundScan(application: application)
    }

    func startWatching() {
        guard !isWatching else {
            return
        }
        isWatching = true
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(appDidActivate),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )

        if let application = workspace.frontmostApplication() {
            currentApplication = application
            startUIWatching(application)
            triggerBackgroundScan(application: application)
        }
        logInfo(.hintMode, "HintCacheManager started watching")
    }

    func stopWatching() {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        uiWatcher.stopWatching()
        scanCoordinator.cancel()
        isWatching = false
        currentApplication = nil
        cachedResult = nil
    }

    func invalidateCache() {
        cachedResult = nil
        logDebug(.hintMode, "Cache invalidated")
    }

    // MARK: - Private

    private struct CachedScanResult {
        let elements: [HintableElement]
        let pid: pid_t
        let timestamp: Date
    }

    private let access: any AccessibilityAccessing
    private let workspace: any WorkspaceApplicationProviding
    private let scanCoordinator = LatestScanCoordinator()
    private let uiWatcher = UIChangeWatcher()
    private let cacheValiditySeconds: TimeInterval = 30
    private var cachedResult: CachedScanResult?
    private var currentApplication: RunningApplicationSnapshot?
    private var isWatching = false

    @objc
    private func appDidActivate(_ notification: Notification) {
        guard let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        else {
            return
        }
        let snapshot = RunningApplicationSnapshot(
            pid: application.processIdentifier,
            bundleIdentifier: application.bundleIdentifier
        )
        currentApplication = snapshot
        cachedResult = nil
        startUIWatching(snapshot)

        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled, self?.currentApplication?.pid == snapshot.pid else {
                return
            }
            self?.triggerBackgroundScan(application: snapshot)
        }
    }

    private func startUIWatching(_ application: RunningApplicationSnapshot) {
        guard UserSettings.shared.uiChangeWatcherEnabled else {
            uiWatcher.stopWatching()
            return
        }
        uiWatcher.watch(pid: application.pid) { [weak self] in
            self?.handleUIChange()
        }
    }

    private func handleUIChange() {
        invalidateCache()
        if let currentApplication {
            triggerBackgroundScan(application: currentApplication)
        }
    }

    private func triggerBackgroundScan(application: RunningApplicationSnapshot) {
        let makeRequest: LatestScanCoordinator.MakeRequest = { generation in
            ScanRequestFactory.make(
                application: application,
                scope: .hints,
                settings: UserSettings.shared,
                generation: generation
            )
        }
        scanCoordinator.start(
            pid: application.pid,
            makeRequest: makeRequest,
            scan: access.scan
        ) { [weak self] snapshot in
            guard let self, currentApplication?.pid == snapshot.pid else {
                return
            }
            let elements = snapshot.targets.compactMap(HintableElement.init(target:))
            cachedResult = CachedScanResult(
                elements: elements,
                pid: snapshot.pid,
                timestamp: Date()
            )
            logDebug(.hintMode, "Pre-scan complete: \(elements.count) elements")
        }
    }
}
