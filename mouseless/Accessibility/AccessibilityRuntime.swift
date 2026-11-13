import AppKit
import Dispatch
import Foundation

// MARK: - RunningApplicationSnapshot

nonisolated struct RunningApplicationSnapshot: Equatable {
    let pid: pid_t
    let bundleIdentifier: String?
    /// Web content rendered by Chromium (Electron, CEF, Chrome-family browsers); see `ChromiumRuntime`.
    var isChromiumBased = false
}

// MARK: - WorkspaceApplicationProviding

@MainActor
protocol WorkspaceApplicationProviding {
    func frontmostApplication() -> RunningApplicationSnapshot?
    /// Calls `handler` on the main actor whenever an application becomes active, until the observation is cancelled.
    /// Modes cancel themselves on app switches; fakes decide when (or whether) that happens, so another app's
    /// activation on a developer's desktop or a runner can never end a mode inside a test (ADR 0010).
    func observeApplicationActivation(_ handler: @escaping @MainActor () -> Void) -> WorkspaceObservation
}

// MARK: - WorkspaceObservation

/// Ends a workspace observation on `cancel()` or release.
nonisolated final class WorkspaceObservation {
    // MARK: - Lifecycle

    init(onCancel: @escaping () -> Void = {}) {
        self.onCancel = onCancel
    }

    deinit {
        cancel()
    }

    // MARK: - Internal

    func cancel() {
        onCancel?()
        onCancel = nil
    }

    // MARK: - Private

    private var onCancel: (() -> Void)?
}

// MARK: - SystemWorkspaceApplicationProvider

@MainActor
struct SystemWorkspaceApplicationProvider: WorkspaceApplicationProviding {
    func frontmostApplication() -> RunningApplicationSnapshot? {
        guard let application = NSWorkspace.shared.frontmostApplication else {
            return nil
        }
        return RunningApplicationSnapshot(
            pid: application.processIdentifier,
            bundleIdentifier: application.bundleIdentifier,
            isChromiumBased: ChromiumRuntimeCache.shared.isChromiumBased(bundleURL: application.bundleURL)
        )
    }

    func observeApplicationActivation(_ handler: @escaping @MainActor () -> Void) -> WorkspaceObservation {
        let center = NSWorkspace.shared.notificationCenter
        let token = center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated { handler() }
        }
        return WorkspaceObservation { center.removeObserver(token) }
    }
}

// MARK: - AccessibilityRuntime

@MainActor
final class AccessibilityRuntime {
    // MARK: - Lifecycle

    convenience init() {
        let executor = DispatchSerialQueue(
            label: "com.phil.mouseless.accessibility",
            qos: .userInitiated
        )
        self.init(
            access: AccessibilityScanner(
                transport: SystemAccessibilityTransport(),
                clock: ContinuousScanClock(),
                executor: executor
            ),
            observer: SystemAccessibilityObserver(executor: executor),
            workspace: SystemWorkspaceApplicationProvider()
        )
    }

    init(
        access: any AccessibilityAccessing,
        observer: any AccessibilityChangeObserving,
        workspace: any WorkspaceApplicationProviding
    ) {
        self.access = access
        self.observer = observer
        self.workspace = workspace
    }

    // MARK: - Internal

    static let shared = AccessibilityRuntime()

    let access: any AccessibilityAccessing
    let observer: any AccessibilityChangeObserving
    let workspace: any WorkspaceApplicationProviding
}

// MARK: - ScanRequestFactory

@MainActor
enum ScanRequestFactory {
    static func make(
        application: RunningApplicationSnapshot,
        scope: AccessibilityScanScope,
        settings: SettingsProviding,
        generation: UInt64,
        timeout: Duration = .seconds(2)
    )
        -> ScanRequest {
        let limits: (depth: Int, results: Int) =
            switch scope {
            case .scrollAreas:
                (25, 50)
            case .hints,
                 .actions:
                (settings.hintScanningDepth, 300)
            }
        return ScanRequest(
            pid: application.pid,
            bundleIdentifier: application.bundleIdentifier,
            desktop: DesktopSnapshot(accessibilityFrames: ScreenGeometry.accessibilityScreenFrames()),
            configuration: AccessibilityScanConfiguration(
                scope: scope,
                maxDepth: limits.depth,
                maxResults: limits.results,
                hintCharacters: settings.hintCharacters,
                electronAccessibilityEnabled: settings.electronAccessibilityEnabled,
                experimentalHeuristicsEnabled: settings.experimentalHeuristicsEnabled,
                isChromiumBased: application.isChromiumBased
            ),
            generation: generation,
            deadline: ContinuousClock().now.advanced(by: timeout)
        )
    }
}
