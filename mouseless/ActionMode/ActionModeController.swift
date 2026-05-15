import Cocoa
import CoreGraphics

// MARK: - ActionModeControlling

protocol ActionModeControlling: AnyObject {
    var delegate: ActionModeDelegate? { get set }
    var isActive: Bool { get }

    func activate()
    func deactivate()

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

// MARK: - ActionModeDelegate

protocol ActionModeDelegate: AnyObject {
    func actionModeDidExecute(action: ActionItem)
    func actionModeDidCancel()
}

// MARK: - ActionModeController

@Observable
final class ActionModeController: ActionModeControlling {
    // MARK: - Lifecycle

    init(settings: SettingsProviding = UserSettings.shared) {
        self.settings = settings
        scanner = ActionScanner(hintScanner: ConcurrentAccessibilityScanner(settings: settings))
    }

    // MARK: - Internal

    weak var delegate: ActionModeDelegate?
    private(set) var isActive = false

    // State
    var query = ""
    var items: [ActionItem] = []
    var filteredItems: [FuzzyMatch] = []
    var selectedIndex = 0
    var isLoading = true

    func activate() {
        guard !isActive else {
            return
        }
        isActive = true
        isLoading = true
        query = ""
        selectedIndex = 0
        items = []
        filteredItems = []
        hintElements = []

        // Show action overlay immediately with loading state
        overlayWindow = ActionOverlayWindow(controller: self)
        overlayWindow?.show()

        // Observe app switch to auto-cancel
        setupAppSwitchObserver()

        // Scan in background
        Task {
            let includeSystem = settings.actionModeIncludeSystemMenu
            let includeMenuBar = settings.actionModeIncludeMenuBar
            let result = await scanner.scanAllActions(
                includeSystemMenu: includeSystem,
                includeMenuBar: includeMenuBar
            )

            await MainActor.run {
                self.items = result.items
                self.hintElements = result.hintElements
                self.hintLowerCodes = result.hintElements.map { $0.hint.lowercased() }
                self.matcher.setItems(result.items)
                self.filteredItems = self.matcher.match(query: "")
                self.isLoading = false

                // Show hint overlay on screen if enabled
                if self.settings.actionModeShowHintLabels && !self.hintElements.isEmpty {
                    self.hintOverlayWindow = HintOverlayWindow()
                    self.hintOverlayWindow?.showHints(
                        self.hintElements,
                        hintLabelScale: CGFloat(self.settings.hintLabelScale)
                    )
                    self.updateHintHighlight()
                }
            }
        }
    }

    func deactivate() {
        guard isActive else {
            return
        }
        isActive = false
        debounceTask?.cancel()
        debounceTask = nil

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

    // MARK: - Query Handling

    func updateQuery(_ newQuery: String) {
        query = newQuery

        // Debounce for performance
        debounceTask?.cancel()
        debounceTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(30))
            guard !Task.isCancelled else {
                return
            }
            self.filteredItems = self.matcher.match(query: newQuery)
            self.selectedIndex = 0
            self.updateHintHighlight()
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
        updateHintHighlight()
    }

    func selectPrevious() {
        guard !filteredItems.isEmpty else {
            return
        }
        selectedIndex = (selectedIndex - 1 + filteredItems.count) % filteredItems.count
        updateHintHighlight()
    }

    func executeSelected() {
        guard selectedIndex < filteredItems.count else {
            return
        }
        let match = filteredItems[selectedIndex]
        let item = match.item

        deactivate()

        // Execute after overlay dismissed (slight delay for UI cleanup)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            item.execute()
        }

        delegate?.actionModeDidExecute(action: item)
    }

    /// Execute right-click (context menu) on selected item
    func executeSelectedContextMenu() {
        guard selectedIndex < filteredItems.count else {
            return
        }
        let match = filteredItems[selectedIndex]
        let item = match.item

        deactivate()

        // Show context menu after overlay dismissed
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            item.showContextMenu()
        }

        delegate?.actionModeDidExecute(action: item)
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

    private var overlayWindow: ActionOverlayWindow?
    private var hintOverlayWindow: HintOverlayWindow? // Shows hints on screen
    private let scanner: ActionScanner
    private let settings: SettingsProviding
    private let matcher = FuzzyMatcher()
    private var debounceTask: Task<Void, Never>?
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
        if selectedIndex < filteredItems.count {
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
            // Use pre-computed lowercased hint codes (parallel array)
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
