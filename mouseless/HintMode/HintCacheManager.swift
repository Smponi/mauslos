import Cocoa

// MARK: - WorkspaceActivationObserving

@MainActor
protocol WorkspaceActivationObserving: AnyObject {
    func start(onActivation: @escaping @MainActor (RunningApplicationSnapshot) -> Void)
    func stop()
}

// MARK: - SystemWorkspaceActivationObserver

@MainActor
final class SystemWorkspaceActivationObserver: WorkspaceActivationObserving {
    // MARK: - Internal

    func start(onActivation: @escaping @MainActor (RunningApplicationSnapshot) -> Void) {
        stop()
        token = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { notification in
            guard let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                as? NSRunningApplication
            else {
                return
            }
            let snapshot = RunningApplicationSnapshot(
                pid: application.processIdentifier,
                bundleIdentifier: application.bundleIdentifier
            )
            MainActor.assumeIsolated {
                onActivation(snapshot)
            }
        }
    }

    func stop() {
        if let token {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
            self.token = nil
        }
    }

    // MARK: - Private

    private var token: NSObjectProtocol?
}

// MARK: - HintCacheManager

/// PID-bound value cache. A generation guard owns scan lifecycle; a late result
/// can never replace the cache for a newer frontmost application.
@MainActor
final class HintCacheManager {
    // MARK: - Lifecycle

    init(
        access: (any AccessibilityAccessing)? = nil,
        workspace: (any WorkspaceApplicationProviding)? = nil,
        activationObserver: (any WorkspaceActivationObserving)? = nil,
        uiWatcher: UIChangeWatcher? = nil
    ) {
        self.access = access ?? AccessibilityRuntime.shared.access
        self.workspace = workspace ?? AccessibilityRuntime.shared.workspace
        self.activationObserver = activationObserver ?? SystemWorkspaceActivationObserver()
        self.uiWatcher = uiWatcher ?? UIChangeWatcher()
    }

    // MARK: - Internal

    static let shared = HintCacheManager()

    private(set) var isWatching = false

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
        activationObserver.start { [weak self] application in
            self?.appDidActivate(application)
        }

        if let application = workspace.frontmostApplication() {
            currentApplication = application
            startUIWatching(application)
            triggerBackgroundScan(application: application)
        }
        logInfo(.hintMode, "HintCacheManager started watching")
    }

    func stopWatching() {
        guard isWatching else {
            return
        }
        isWatching = false
        activationObserver.stop()
        activationTask?.cancel()
        retainActivationForDrain(activationTask)
        activationTask = nil
        uiWatcher.stopWatching()
        scanCoordinator.cancel()
        currentApplication = nil
        cachedResult = nil
    }

    func drain() async {
        retainActivationForDrain(activationTask)
        activationTask = nil
        let activationTasks = drainingActivationTasks
        drainingActivationTasks = []
        for task in activationTasks {
            await task.value
        }
        await scanCoordinator.drain()
        await uiWatcher.drain()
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
    private let activationObserver: any WorkspaceActivationObserving
    private let scanCoordinator = LatestScanCoordinator()
    private let uiWatcher: UIChangeWatcher
    private let cacheValiditySeconds: TimeInterval = 30
    private var cachedResult: CachedScanResult?
    private var currentApplication: RunningApplicationSnapshot?
    private var activationTask: Task<Void, Never>?
    private var drainingActivationTasks: [Task<Void, Never>] = []

    private func appDidActivate(_ snapshot: RunningApplicationSnapshot) {
        guard isWatching else {
            return
        }
        currentApplication = snapshot
        cachedResult = nil
        startUIWatching(snapshot)

        activationTask?.cancel()
        retainActivationForDrain(activationTask)
        activationTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled, self?.isWatching == true, self?.currentApplication?.pid == snapshot.pid else {
                return
            }
            self?.triggerBackgroundScan(application: snapshot)
            self?.activationTask = nil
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

    private func retainActivationForDrain(_ task: Task<Void, Never>?) {
        if let task {
            drainingActivationTasks.append(task)
        }
    }

    private func handleUIChange() {
        guard isWatching else {
            return
        }
        invalidateCache()
        if let currentApplication {
            triggerBackgroundScan(application: currentApplication)
        }
    }

    private func triggerBackgroundScan(application: RunningApplicationSnapshot) {
        guard isWatching else {
            return
        }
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
            guard let self, isWatching, currentApplication?.pid == snapshot.pid else {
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

// MARK: RuntimeCacheControlling

extension HintCacheManager: RuntimeCacheControlling {
    func start() async throws {
        startWatching()
    }

    func quiesce() {
        stopWatching()
    }
}
