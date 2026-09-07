import Cocoa
import CoreGraphics

// MARK: - ActionModeControlling

protocol ActionModeControlling: AnyObject {
    var delegate: ActionModeDelegate? { get set }
    var isActive: Bool { get }

    func activate()
    func deactivate()
    func shutdown()
    func drain() async

    /// Handle raw key events (Escape, Enter, arrows)
    /// Returns true if event was consumed
    func handleKeyCode(_ keyCode: UInt16, flags: CGEventFlags) -> Bool

    /// Append characters to the search query
    func appendToQuery(_ chars: String)

    /// Remove last character from query
    func handleBackspace()

    /// Clear entire query (Cmd+A behavior)
    func clearQuery()
}

extension ActionModeControlling {
    func shutdown() {
        deactivate()
    }

    func drain() async {}
}

// MARK: - ActionModeDelegate

protocol ActionModeDelegate: AnyObject {
    func actionModeDidExecute(action: ActionItem)
    func actionModeDidCancel()
}

// MARK: - ActionModeController

@Observable
final class ActionModeController: ActionModeControlling {
    // MARK: - Lifecycle

    init(
        settings: SettingsProviding = UserSettings.shared,
        access: (any AccessibilityAccessing)? = nil,
        workspace: (any WorkspaceApplicationProviding)? = nil,
        searchCoordinator: LatestActionSearchCoordinator? = nil,
        queryDebounce: @escaping QueryDebounce = {},
        mouse: (any MouseControlling)? = nil
    ) {
        self.settings = settings
        self.access = access ?? AccessibilityRuntime.shared.access
        self.workspace = workspace ?? AccessibilityRuntime.shared.workspace
        self.searchCoordinator = searchCoordinator ?? LatestActionSearchCoordinator()
        self.queryDebounce = queryDebounce
        self.mouse = mouse ?? MouseController.shared
    }

    // MARK: - Internal

    typealias QueryDebounce = @Sendable () async throws -> Void

    weak var delegate: ActionModeDelegate?
    private(set) var isActive = false

    // State
    var query = ""
    var items: [ActionItem] = []
    var filteredItems: [FuzzyMatch] = []
    var selectedIndex = 0
    var isLoading = true
    var scanMessage: String?

    func activate() {
        guard !isActive else {
            return
        }
        isActive = true
        isLoading = true
        scanMessage = nil
        committedQuery = nil
        query = ""
        selectedIndex = 0
        hasNavigatedResults = false
        items = []
        filteredItems = []
        hintElements = []

        // Show action overlay immediately with loading state
        overlayWindow = ActionOverlayWindow(controller: self)
        overlayWindow?.show()

        // Observe app switch to auto-cancel
        setupAppSwitchObserver()

        guard let application = workspace.frontmostApplication() else {
            isLoading = false
            return
        }
        let includeSystem = settings.actionModeIncludeSystemMenu
        let includeMenuBar = settings.actionModeIncludeMenuBar
        let makeRequest: LatestScanCoordinator.MakeRequest = { generation in
            ScanRequestFactory.make(
                application: application,
                scope: .actions(includeMenuBar: includeMenuBar, includeSystemMenu: includeSystem),
                settings: self.settings,
                generation: generation
            )
        }
        scanCoordinator.startUpdates(
            pid: application.pid,
            makeRequest: makeRequest,
            updates: access.scanUpdates,
            commit: { [weak self] snapshot in self?.commit(snapshot) },
            failure: { [weak self] in
                self?.isLoading = false
                self?.scanMessage = "Scan stopped. Available actions remain searchable."
            }
        )
    }

    func deactivate() {
        cancelDebounceTask()
        guard isActive else {
            return
        }
        isActive = false
        scanCoordinator.cancel()
        searchCoordinator.cancel()

        removeAppSwitchObserver()

        // Dismiss both overlays
        overlayWindow?.dismiss()
        overlayWindow = nil
        hintOverlayWindow?.dismiss()
        hintOverlayWindow = nil

        items = []
        filteredItems = []
        hintElements = []
        hintLowerCodes = []
        lastHintQuery = nil
        lastSelectedHintCode = nil
    }

    func drain() async {
        await scanCoordinator.drain()
        if let debounceTask {
            await debounceTask.value
        }
        while !drainingTasks.isEmpty {
            let pending = drainingTasks
            drainingTasks = []
            for task in pending {
                await task.value
            }
        }
        await searchCoordinator.drain()
        while !effectTasks.isEmpty {
            let effects = Array(effectTasks.values)
            for task in effects {
                await task.value
            }
        }
    }

    func shutdown() {
        cancelDebounceTask()
        effectTasks.values.forEach { $0.cancel() }
        deactivate()
    }

    // MARK: - Query Handling

    func updateQuery(_ newQuery: String) {
        query = newQuery
        hasNavigatedResults = false
        committedQuery = nil
        filteredItems = []
        selectedIndex = 0
        updateHintHighlight()

        // Coalesce pending work; the production default adds no fixed delay.
        cancelDebounceTask()
        searchCoordinator.stageQuery(newQuery) { [weak self] response in
            self?.commitSearch(response)
        }
        debounceTask = Task { @MainActor [queryDebounce, searchCoordinator] in
            do {
                try await queryDebounce()
            } catch {
                return
            }
            guard !Task.isCancelled else {
                return
            }
            searchCoordinator.startPendingQuery()
        }
    }

    func appendToQuery(_ chars: String) {
        query += chars
        updateQuery(query)
    }

    func handleBackspace() {
        guard !query.isEmpty else {
            return
        }
        query.removeLast()
        updateQuery(query)
    }

    func clearQuery() {
        query = ""
        updateQuery("")
    }

    // MARK: - Selection

    func selectNext() {
        guard !filteredItems.isEmpty else {
            return
        }
        selectedIndex = (selectedIndex + 1) % filteredItems.count
        hasNavigatedResults = true
        updateHintHighlight()
    }

    func selectPrevious() {
        guard !filteredItems.isEmpty else {
            return
        }
        selectedIndex = (selectedIndex - 1 + filteredItems.count) % filteredItems.count
        hasNavigatedResults = true
        updateHintHighlight()
    }

    func selectionAction(for item: ActionItem) -> () -> Void {
        let renderedQuery = query
        return { [weak self] in
            guard let self, query == renderedQuery,
                  let index = filteredItems.firstIndex(where: { $0.item == item })
            else {
                return
            }
            selectedIndex = index
            executeSelected()
        }
    }

    func executeSelected() {
        executeSelection(contextMenu: false)
    }

    func executeSelectedContextMenu() {
        executeSelection(contextMenu: true)
    }

    // MARK: - Key Handling

    func handleKeyCode(_ keyCode: UInt16, flags: CGEventFlags) -> Bool {
        let hasShift = flags.contains(.maskShift)

        switch keyCode {
        case escKeyCode:
            deactivate()
            delegate?.actionModeDidCancel()
            return true

        case returnKeyCode:
            if hasShift {
                executeSelectedContextMenu() // Shift+Enter = right-click
            } else {
                executeSelected()
            }
            return true

        case upArrowKeyCode:
            selectPrevious()
            return true

        case downArrowKeyCode,
             tabKeyCode:
            selectNext()
            return true

        default:
            return false // Let TextField handle it
        }
    }

    // MARK: - Private

    private var committedQuery: String?
    private var hasNavigatedResults = false
    private let mouse: any MouseControlling

    private var overlayWindow: ActionOverlayWindow?
    private var hintOverlayWindow: HintOverlayWindow? // Shows hints on screen
    private let access: any AccessibilityAccessing
    private let workspace: any WorkspaceApplicationProviding
    private let settings: SettingsProviding
    private let scanCoordinator = LatestScanCoordinator()
    private let searchCoordinator: LatestActionSearchCoordinator
    private let queryDebounce: QueryDebounce
    private var debounceTask: Task<Void, Never>?
    private var effectTasks: [UUID: Task<Void, Never>] = [:]
    private var drainingTasks: [Task<Void, Never>] = []
    private var appSwitchObserver: NSObjectProtocol?
    private var hintElements: [HintableElement] = []
    /// Pre-computed lowercased hint codes — avoids per-frame lowercased() calls
    private var hintLowerCodes: [String] = []

    // Cache for hint highlight updates (avoid redundant SwiftUI rebuilds)
    private var lastHintQuery: String?
    private var lastSelectedHintCode: String?

    // Key codes
    private let escKeyCode: UInt16 = 0x35
    private let returnKeyCode: UInt16 = 0x24
    private let upArrowKeyCode: UInt16 = 0x7E
    private let downArrowKeyCode: UInt16 = 0x7D
    private let tabKeyCode: UInt16 = 0x30

    private func executeSelection(contextMenu: Bool) {
        guard isActive, committedQuery == query,
              filteredItems.indices.contains(selectedIndex),
              items.contains(where: { $0 == filteredItems[selectedIndex].item })
        else {
            return
        }
        let item = filteredItems[selectedIndex].item
        deactivate()
        startEffect { [access, mouse, workspace] in
            let operation: TargetOperation = item.source == .hint ? .validate : (contextMenu ? .showMenu : .press)
            let result = await access.perform(TargetOperationRequest(
                target: item.target, operation: operation,
                deadline: ContinuousClock().now.advanced(by: .seconds(1))
            ))
            guard !Task.isCancelled, workspace.frontmostApplication()?.pid == item.target.identity.pid else {
                return
            }
            if item.source == .hint, case let .valid(frame) = result {
                mouse.moveTo(CGPoint(x: frame.midX, y: frame.midY))
                if contextMenu {
                    mouse.rightClick(modifiers: [])
                } else {
                    mouse.click(modifiers: [])
                }
            }
        }
        delegate?.actionModeDidExecute(action: item)
    }

    private func startEffect(_ operation: @escaping @MainActor () async -> Void) {
        let taskID = UUID()
        let task = Task { [weak self] in
            await operation()
            self?.effectTasks[taskID] = nil
        }
        effectTasks[taskID] = task
    }
}

// MARK: - ActionModeController + Search Presentation

extension ActionModeController {
    func commit(_ snapshot: ScanSnapshot) {
        guard isActive else {
            return
        }
        isLoading = !snapshot.isComplete
        let result = ActionScanner.map(snapshot)
        let selectedID = filteredItems.indices.contains(selectedIndex) ? filteredItems[selectedIndex].id : nil
        items = result.items
        let currentIDs = Set(items.map(\.id))
        filteredItems.removeAll { !currentIDs.contains($0.id) }
        selectedIndex = filteredItems.firstIndex { $0.id == selectedID } ?? 0
        hintElements = result.hintElements
        hintLowerCodes = result.hintElements.map { $0.hint.lowercased() }
        searchCoordinator.replaceItems(result.items, query: query) { [weak self] response in
            self?.commitSearch(response)
        }

        if settings.actionModeShowHintLabels {
            if hintOverlayWindow == nil, !hintElements.isEmpty {
                hintOverlayWindow = HintOverlayWindow()
            }
            lastHintQuery = nil
            lastSelectedHintCode = nil
            updateHintHighlight()
        }
    }

    private func commitSearch(_ response: ActionSearchResponse) {
        guard isActive else {
            return
        }
        guard response.request.query == query else {
            return
        }
        let selectedID = filteredItems.indices.contains(selectedIndex) ? filteredItems[selectedIndex].id : nil
        filteredItems = response.matches
        selectedIndex = filteredItems.firstIndex { $0.id == selectedID } ?? 0
        committedQuery = response.request.query
        updateHintHighlight()
    }

    /// Update hint overlay to highlight currently selected hint
    /// When query is active, only show hints that match filtered items
    /// Uses caching to avoid redundant SwiftUI view rebuilds
    private func updateHintHighlight() {
        guard settings.actionModeShowHintLabels else {
            return
        }

        // Determine selected hint code early for cache check
        var selectedHintCode: String?
        var selectedIsText = false
        if !query.isEmpty || hasNavigatedResults, selectedIndex < filteredItems.count {
            let selected = filteredItems[selectedIndex].item
            if selected.source == .hint {
                selectedHintCode = selected.title.lowercased()
                selectedIsText = selected.isTextElement
            }
        }

        // Skip update if nothing changed (major perf win on arrow keys)
        if lastHintQuery == query && lastSelectedHintCode == selectedHintCode {
            return
        }
        lastHintQuery = query
        lastSelectedHintCode = selectedHintCode

        // Determine which hints to show
        let hintsToShow: [HintableElement]
        if query.isEmpty {
            // No filter - show all hints
            hintsToShow = hintElements
        } else {
            // Filter: only show hints for items in filteredItems
            let matchingHintCodes = Set(
                filteredItems
                    .filter { $0.item.source == .hint }
                    .map { $0.item.title.lowercased() }
            )
            // Use the side-by-side precomputed lowercase hint-code cache.
            hintsToShow = zip(hintElements, hintLowerCodes).compactMap { element, lowerCode in
                matchingHintCodes.contains(lowerCode) ? element : nil
            }
        }

        hintOverlayWindow?.showHints(
            hintsToShow,
            typed: "",
            selectedHint: selectedHintCode,
            selectedIsTextElement: selectedIsText,
            hintLabelScale: CGFloat(settings.hintLabelScale)
        )
    }

    // MARK: - App Switch Observer

    private func setupAppSwitchObserver() {
        appSwitchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            // Auto-cancel when user switches apps
            self?.deactivate()
            self?.delegate?.actionModeDidCancel()
        }
    }

    private func removeAppSwitchObserver() {
        if let observer = appSwitchObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            appSwitchObserver = nil
        }
    }
}

// MARK: - ActionModeController + Lifecycle Tasks

extension ActionModeController {
    private func cancelDebounceTask() {
        debounceTask?.cancel()
        if let debounceTask {
            drainingTasks.append(debounceTask)
        }
        debounceTask = nil
    }
}
