import AppKit
import SwiftUI

// MARK: - MenuBarMenuController

/// Owns the status item's menu (ADR 0012). A real `NSMenu` (`NSStatusItem.menu`), so macOS treats Mauslos like
/// every other menu bar extra: the menu bar stays visible while the menu is open — also with "Automatically hide and
/// show the menu bar" — the status item is highlighted, keyboard navigation, type-select and VoiceOver come from
/// AppKit, and opening it neither activates Mauslos nor takes focus from the frontmost app.
/// - Items are built in `menuNeedsUpdate` from `MenuBarMenuEntry` values and rebuilt when the status changes while
///   open (only if the entries differ). After close they are released, so a closed menu observes nothing.
/// - Commands that open a window (Settings, setup guide) activate Mauslos themselves.
final class MenuBarMenuController: NSObject, NSMenuDelegate {
    // MARK: - Lifecycle

    init(model: MauslosStatusModel, actions: MenuBarActions, settings: UserSettings = .shared) {
        self.model = model
        self.actions = actions
        self.settings = settings
        super.init()
        menu.autoenablesItems = false
        menu.delegate = self
    }

    // MARK: - Internal

    let menu = NSMenu()

    private(set) var isOpen = false

    /// The entries the menu currently shows; empty while closed and released.
    private(set) var entries: [MenuBarMenuEntry] = []

    func menuNeedsUpdate(_: NSMenu) {
        openInterval = UIInstrumentation.begin(.menu)
        rebuildIfNeeded()
    }

    func menuWillOpen(_: NSMenu) {
        isOpen = true
        observeStatus()
        if let openInterval {
            UIInstrumentation.end(openInterval)
            self.openInterval = nil
        }
    }

    func menuDidClose(_: NSMenu) {
        isOpen = false
        // AppKit sends the chosen item's action after `menuDidClose`; release the items once that has run.
        DispatchQueue.main.async { [weak self] in
            self?.releaseItemsIfClosed()
        }
    }

    /// Builds the items for the current state; skipped when nothing changed.
    func rebuildIfNeeded() {
        let next = MenuBarMenuEntry.entries(
            status: model.status,
            notice: settings.pendingActivationChangeNotice,
            activation: settings.activationModifiers,
            updates: model.updater.map { .available(isEnabled: $0.canCheckForUpdates) } ?? .unavailable
        )
        guard next != entries || menu.items.isEmpty else {
            return
        }
        entries = next
        menu.items = next.map(makeItem)
    }

    func perform(_ command: MenuBarCommand) {
        switch command {
        case .toggle:
            model.setEnabled(!model.status.isSwitchOn)
        case .grantAccess:
            actions.grantAccess()
        case .retryPause:
            model.onToggle()
        case .acknowledgeNotice:
            settings.dismissActivationChangeNotice()
        case .changeActivation:
            settings.dismissActivationChangeNotice()
            actions.openSettings()
        case .openSettings:
            actions.openSettings()
        case .showSetup:
            actions.showSetup()
        case .checkForUpdates:
            model.updater?.checkForUpdates()
        case .quit:
            actions.quit()
        }
    }

    // MARK: - Private

    private let model: MauslosStatusModel
    private let actions: MenuBarActions
    private let settings: UserSettings
    private var openInterval: UIInstrumentation.Interval?

    @objc
    private func performMenuItem(_ sender: NSMenuItem) {
        if let command = MenuBarCommand(rawValue: sender.tag) {
            perform(command)
        }
    }

    private func makeItem(for entry: MenuBarMenuEntry) -> NSMenuItem {
        switch entry {
        case .header:
            viewItem(MenuBarHeaderView(model: model))
        case let .command(title, command, keyEquivalent, isEnabled):
            commandItem(title: title, command: command, keyEquivalent: keyEquivalent, isEnabled: isEnabled)
        case let .note(note):
            viewItem(MenuBarNoteView(note: note))
        case .shortcuts:
            viewItem(MenuBarShortcutsView())
        case let .placeholder(text):
            viewItem(MenuBarPlaceholderView(text: text))
        case .separator:
            .separator()
        }
    }

    private func commandItem(
        title: String,
        command: MenuBarCommand,
        keyEquivalent: String,
        isEnabled: Bool
    )
        -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(performMenuItem(_:)), keyEquivalent: keyEquivalent)
        item.target = self
        item.tag = command.rawValue
        item.isEnabled = isEnabled
        return item
    }

    /// Display-only SwiftUI row: disabled, so keyboard navigation skips it; sized once to its content.
    private func viewItem(_ content: some View) -> NSMenuItem {
        let hosting = NSHostingView(rootView: content)
        hosting.frame.size = hosting.fittingSize
        let item = NSMenuItem()
        item.view = hosting
        item.isEnabled = false
        return item
    }

    /// Re-arms itself while the menu is open; a status change (a pause finishing, access granted) updates the items.
    private func observeStatus() {
        guard isOpen else {
            return
        }
        _ = withObservationTracking {
            model.status
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, isOpen else {
                    return
                }
                rebuildIfNeeded()
                observeStatus()
            }
        }
    }

    private func releaseItemsIfClosed() {
        guard !isOpen else {
            return
        }
        menu.removeAllItems()
        entries = []
    }
}
