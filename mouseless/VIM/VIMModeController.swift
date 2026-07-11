import AppKit
import CoreGraphics
import Foundation

// MARK: - VIMModeController

/// Controls VIM mode state machine, leader key handling, and auto-insert detection
final class VIMModeController: VIMModeControlling {
    // MARK: - Lifecycle

    // MARK: - Init

    init(
        settings: SettingsProviding,
        access: (any AccessibilityAccessing)? = nil,
        observer: (any AccessibilityChangeObserving)? = nil,
        workspace: (any WorkspaceApplicationProviding)? = nil
    ) {
        self.settings = settings
        self.access = access ?? AccessibilityRuntime.shared.access
        self.observer = observer ?? AccessibilityRuntime.shared.observer
        self.workspace = workspace ?? AccessibilityRuntime.shared.workspace
    }

    deinit {
        deactivate()
    }

    // MARK: - Internal

    private(set) var state: VIMState = .insert
    weak var delegate: VIMModeDelegate?

    var isActive: Bool {
        state.isNormalOrPending
    }

    func activate() {
        setupWorkspaceObserver()
        setupSleepWakeObserver()
        startSecureFocusMonitoring(pid: workspace.frontmostApplication()?.pid)
    }

    func deactivate() {
        leaderTimer?.invalidate()
        leaderTimer = nil
        secureFocusTask?.cancel()
        secureFocusTask = nil
        focusRefreshTask?.cancel()
        focusRefreshTask = nil
        focusObservationTask?.cancel()
        focusObservationGeneration &+= 1
        let stopGeneration = focusObservationGeneration
        focusObservationTask = Task { [observer, focusObservationToken] in
            await observer.stop(token: focusObservationToken, generation: stopGeneration)
        }
        isSecureFieldFocused = true
        lastSecureFocusUpdate = nil

        if let observer = workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            workspaceObserver = nil
        }

        if let observer = sleepWakeObserver {
            NotificationCenter.default.removeObserver(observer)
            sleepWakeObserver = nil
        }
    }

    // MARK: - State Changes

    func enterNormal() {
        guard state != .normal else {
            return
        }
        cancelLeaderSequence()
        state = .normal
        delegate?.vimModeDidChangeState(.normal)
    }

    func enterInsert() {
        guard state != .insert else {
            return
        }
        cancelLeaderSequence()
        state = .insert
        delegate?.vimModeDidChangeState(.insert)
    }

    // MARK: - Event Handling

    func handleKeyEvent(keyCode: UInt16, flags: CGEventFlags, isKeyDown: Bool) -> VIMEventResult {
        // Only handle key down events for state changes
        guard isKeyDown else {
            return handleKeyUp(keyCode: keyCode)
        }

        // System shortcuts always pass through (Cmd+anything)
        if flags.contains(.maskCommand) {
            return .passThrough
        }

        switch state {
        case .insert:
            return handleInsertMode(keyCode: keyCode, flags: flags)

        case .normal:
            return handleNormalMode(keyCode: keyCode, flags: flags)

        case let .pending(sequence):
            return handlePendingMode(keyCode: keyCode, sequence: sequence)
        }
    }

    // MARK: - Auto-Insert Detection

    func shouldAutoInsert(bundleID: String) -> Bool {
        let autoInsertApps = settings.vimModeConfig.autoInsertBundleIDs
        return autoInsertApps.contains(bundleID) ||
            autoInsertApps.contains { bundleID.hasPrefix($0.replacingOccurrences(of: "*", with: "")) }
    }

    func appDidActivate(bundleID: String) {
        guard isActive else {
            return
        }

        if shouldAutoInsert(bundleID: bundleID) {
            enterInsert()
        }
    }

    func checkSecureFieldFocus() -> Bool {
        guard let lastSecureFocusUpdate,
              lastSecureFocusUpdate.duration(to: ContinuousClock().now) < .seconds(1)
        else {
            return true
        }
        return isSecureFieldFocused
    }

    // MARK: - Private

    private let settings: SettingsProviding
    private let access: any AccessibilityAccessing
    private let observer: any AccessibilityChangeObserving
    private let workspace: any WorkspaceApplicationProviding
    private let focusObservationToken = UUID()
    private var leaderTimer: Timer?
    private var workspaceObserver: NSObjectProtocol?
    private var sleepWakeObserver: NSObjectProtocol?
    private var secureFocusTask: Task<Void, Never>?
    private var focusRefreshTask: Task<Void, Never>?
    private var focusObservationTask: Task<Void, Never>?
    private var focusObservationGeneration: UInt64 = 0
    private var isSecureFieldFocused = true
    private var lastSecureFocusUpdate: ContinuousClock.Instant?

    // MARK: - Key Codes

    private let escKeyCode: UInt16 = 0x35
}

// MARK: - Secure Focus Monitoring

extension VIMModeController {
    private func startSecureFocusMonitoring(pid: pid_t?) {
        secureFocusTask?.cancel()
        focusRefreshTask?.cancel()
        focusObservationTask?.cancel()
        focusObservationGeneration &+= 1
        let expectedGeneration = focusObservationGeneration
        isSecureFieldFocused = true
        lastSecureFocusUpdate = nil

        guard let pid else {
            return
        }
        focusObservationTask = Task { [weak self, observer, focusObservationToken] in
            await observer.watch(
                token: focusObservationToken,
                pid: pid,
                generation: expectedGeneration,
                kind: .focus
            ) { [weak self] in
                Task { @MainActor [weak self] in
                    self?.refreshSecureFocus(generation: expectedGeneration)
                }
            }
        }
        secureFocusTask = Task { [weak self, access] in
            while !Task.isCancelled {
                let role = await access.focusedRole()
                guard !Task.isCancelled,
                      let self,
                      focusObservationGeneration == expectedGeneration
                else {
                    return
                }
                updateSecureFocus(role: role)
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    private func refreshSecureFocus(generation: UInt64) {
        guard generation == focusObservationGeneration else {
            return
        }
        focusRefreshTask?.cancel()
        focusRefreshTask = Task { [weak self, access] in
            let role = await access.focusedRole()
            guard !Task.isCancelled,
                  let self,
                  focusObservationGeneration == generation
            else {
                return
            }
            updateSecureFocus(role: role)
        }
    }

    private func updateSecureFocus(role: String?) {
        isSecureFieldFocused = role == nil || role == "AXSecureTextField"
        lastSecureFocusUpdate = ContinuousClock().now
    }
}

// MARK: - Key Handling

extension VIMModeController {
    // MARK: Insert Mode

    private func handleInsertMode(keyCode: UInt16, flags: CGEventFlags) -> VIMEventResult {
        let config = settings.vimModeConfig

        // Check for enter-normal shortcut (modifier + Esc)
        let targetModifier = ModifierKey(rawValue: config.enterNormalModifier)?.flag ?? .maskAlternate
        if keyCode == escKeyCode && flags.contains(targetModifier) {
            enterNormal()
            return .consumed
        }

        // Everything else passes through in Insert mode
        return .passThrough
    }

    // MARK: - Normal Mode

    private func handleNormalMode(keyCode: UInt16, flags: CGEventFlags) -> VIMEventResult {
        let config = settings.vimModeConfig

        // Escape without modifier -> back to Insert
        if keyCode == escKeyCode && !flags.contains(.maskAlternate) &&
            !flags.contains(.maskCommand) && !flags.contains(.maskControl) {
            enterInsert()
            return .consumed
        }

        // Movement keys (h/j/k/l)
        if let direction = config.movementKeys.direction(for: keyCode) {
            delegate?.vimModeDidRequestMovement(direction)
            return .movement(direction)
        }

        // Leader key
        if keyCode == config.leaderKey {
            startLeaderSequence()
            return .consumed
        }

        // Check classic key mappings for scroll/click actions
        if let action = settings.action(for: keyCode) {
            switch action {
            case .scrollUp:
                return .scroll(CGVector(dx: 0, dy: -1))
            case .scrollDown:
                return .scroll(CGVector(dx: 0, dy: 1))
            case .scrollLeft:
                return .scroll(CGVector(dx: -1, dy: 0))
            case .scrollRight:
                return .scroll(CGVector(dx: 1, dy: 0))
            case .click:
                return .action(.click)
            case .rightClick:
                return .action(.rightClick)
            case .doubleClick:
                return .action(.doubleClick)
            case .dragToggle:
                return .action(.dragToggle)
            case .hintMode:
                // Don't call delegate - return value handles it
                return .enterHint
            case .gridMode:
                // Don't call delegate - return value handles it
                return .enterGrid
            case .hintModeDrag:
                return .enterHintDrag
            case .gridModeDrag:
                return .enterGridDrag
            case .actionMode:
                // Don't call delegate - return value handles it
                return .enterAction
            case .scrollMode:
                return .enterScroll
            case .moveUp,
                 .moveDown,
                 .moveLeft,
                 .moveRight:
                // These are handled by VIM movement keys above
                break
            }
        }

        // Function keys pass through
        if isFunctionKey(keyCode) {
            return .passThrough
        }

        // Consume other keys in Normal mode (don't type accidentally)
        return .consumed
    }

    // MARK: - Pending Mode (Leader Sequence)

    private func handlePendingMode(keyCode: UInt16, sequence: LeaderSequence) -> VIMEventResult {
        let config = settings.vimModeConfig

        // Check timeout
        if sequence.isTimedOut(timeout: config.leaderTimeout) {
            cancelLeaderSequence()
            return handleNormalMode(keyCode: keyCode, flags: [])
        }

        // Escape cancels
        if keyCode == escKeyCode {
            cancelLeaderSequence()
            return .consumed
        }

        // Add key to sequence
        var newSequence = sequence
        newSequence.keys.append(keyCode)

        // Check for complete match
        for (action, vimAction) in config.leaderSequences where action.matches(newSequence.keys) {
            cancelLeaderSequence()
            return executeAction(vimAction)
        }

        // Check for partial match (prefix)
        let hasPartialMatch = config.leaderSequences.keys.contains { action in
            action.isPrefixOf(newSequence.keys) && !action.matches(newSequence.keys)
        }

        if hasPartialMatch {
            state = .pending(newSequence)
            delegate?.vimModeDidUpdateLeaderSequence(newSequence.keys)
            restartLeaderTimer()
            return .consumed
        }

        // No match - cancel and return to Normal
        cancelLeaderSequence()
        return .consumed
    }

    private func handleKeyUp(keyCode: UInt16) -> VIMEventResult {
        // In Insert mode, all key ups pass through
        // In Normal/Pending mode, we must consume key ups to prevent beep sound
        switch state {
        case .insert:
            return .passThrough
        case .normal,
             .pending:
            // Check if it's a movement key - those need special handling
            let config = settings.vimModeConfig
            if config.movementKeys.isMovementKey(keyCode) {
                // Return movement with zero vector to signal key up
                return .movement(.zero)
            }
            // Check if it's a scroll key - return zero scroll to stop
            if let action = settings.action(for: keyCode) {
                switch action {
                case .scrollUp,
                     .scrollDown,
                     .scrollLeft,
                     .scrollRight:
                    return .scroll(.zero)
                default:
                    break
                }
            }
            // All other key ups in Normal mode should be consumed
            return .consumed
        }
    }

    // MARK: - Leader Sequence

    private func startLeaderSequence() {
        let newSequence = LeaderSequence()
        state = .pending(newSequence)
        delegate?.vimModeDidChangeState(state)
        delegate?.vimModeDidUpdateLeaderSequence([])
        startLeaderTimer()
    }

    private func cancelLeaderSequence() {
        leaderTimer?.invalidate()
        leaderTimer = nil

        if case .pending = state {
            state = .normal
            delegate?.vimModeDidChangeState(.normal)
        }
    }

    private func startLeaderTimer() {
        let timeout = settings.vimModeConfig.leaderTimeout
        leaderTimer?.invalidate()
        leaderTimer = Timer.scheduledTimer(withTimeInterval: timeout, repeats: false) { [weak self] _ in
            self?.leaderSequenceTimedOut()
        }
        leaderTimer?.tolerance = timeout * 0.1 // 10% tolerance for energy efficiency
    }

    private func restartLeaderTimer() {
        startLeaderTimer()
    }

    private func leaderSequenceTimedOut() {
        cancelLeaderSequence()
    }

    // MARK: - Action Execution

    private func executeAction(_ action: VIMAction) -> VIMEventResult {
        switch action {
        case .hintMode:
            // Don't call delegate - return value handles it
            return .enterHint

        case .gridMode:
            // Don't call delegate - return value handles it
            return .enterGrid

        case .hintModeDrag:
            return .enterHintDrag

        case .gridModeDrag:
            return .enterGridDrag

        case .actionMode:
            // Don't call delegate - return value handles it
            return .enterAction

        case .scrollMode:
            return .enterScroll

        case .enterInsert:
            enterInsert()
            return .consumed

        case .click,
             .rightClick,
             .doubleClick,
             .scrollUp,
             .scrollDown,
             .scrollLeft,
             .scrollRight,
             .dragToggle:
            delegate?.vimModeDidRequestAction(action)
            return .action(action)
        }
    }
}

// MARK: - Lifecycle Observers

extension VIMModeController {
    private func setupWorkspaceObserver() {
        guard workspaceObserver == nil else {
            return
        }

        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self,
                  let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            else {
                return
            }
            startSecureFocusMonitoring(pid: app.processIdentifier)
            if let bundleID = app.bundleIdentifier {
                appDidActivate(bundleID: bundleID)
            }
        }
    }

    private func setupSleepWakeObserver() {
        guard sleepWakeObserver == nil else {
            return
        }

        sleepWakeObserver = NotificationCenter.default.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.enterInsert()
        }
    }

    // MARK: - Helpers

    private func isFunctionKey(_ keyCode: UInt16) -> Bool {
        // F1-F12: 0x7A-0x7F, 0x60-0x65, 0x67, 0x6D, 0x6F
        (0x7A...0x7F).contains(keyCode) ||
            (0x60...0x65).contains(keyCode) ||
            keyCode == 0x67 || keyCode == 0x6D || keyCode == 0x6F
    }
}
