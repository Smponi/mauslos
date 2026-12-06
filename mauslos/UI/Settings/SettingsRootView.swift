import SwiftUI

// MARK: - SettingsNavigation

/// Selected page, search text and the search target. Lives as long as the window.
@Observable
final class SettingsNavigation {
    // MARK: - Lifecycle

    init(section: SettingsSection) {
        self.section = section
    }

    // MARK: - Internal

    var searchText = ""
    let focus = SettingsFocus()

    var section: SettingsSection {
        didSet {
            if section != oldValue {
                UIInstrumentation.sectionShown(section)
            }
        }
    }

    var searchResults: [SettingID] {
        SettingsSearch.results(for: searchText)
    }

    var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespaces).isEmpty
    }

    func select(_ section: SettingsSection) {
        self.section = section
    }

    func open(_ setting: SettingID) {
        section = setting.section
        focus.reveal(setting)
    }
}

// MARK: - SettingsWindowContent

/// The window's root: root view plus the per-window environment (store, search focus).
struct SettingsWindowContent: View {
    let navigation: SettingsNavigation
    let store: SettingsStore
    let statusModel: MauslosStatusModel?

    var body: some View {
        SettingsRootView(navigation: navigation, statusModel: statusModel)
            .environment(store)
            .environment(navigation.focus)
    }
}

// MARK: - SettingsRootView

/// System Settings layout: searchable sidebar of pages, one page at a time in the detail column. Only the visible
/// page exists, so a page switch builds one small form and nothing else re-renders.
struct SettingsRootView: View {
    // MARK: - Internal

    @Bindable var navigation: SettingsNavigation

    let statusModel: MauslosStatusModel?

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SettingsSidebar(navigation: navigation)
                .toolbar(removing: .sidebarToggle)
                .toolbar {
                    ToolbarItem {
                        SidebarToggleButton(visibility: $columnVisibility)
                    }
                    ToolbarSpacer(.flexible)
                }
                .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 280)
        } detail: {
            // One page at a time, built on demand and released on switch. Build cost is the page's AppKit controls
            // (switch ≈ 2 ms, slider ≈ 4 ms, pop-up ≈ 8 ms); see docs/engineering/settings-performance.md.
            SettingsDetail(section: navigation.section, statusModel: statusModel)
                .id(navigation.section)
                .navigationTitle(navigation.section.title)
        }
        .searchable(
            text: $navigation.searchText,
            placement: .sidebar,
            prompt: Text("Search Settings")
        )
        .frame(
            minWidth: SettingsWindowState.minimumContentSize.width,
            minHeight: SettingsWindowState.minimumContentSize.height
        )
    }

    // MARK: - Private

    @State private var columnVisibility = NavigationSplitViewVisibility.all
}

// MARK: - SidebarToggleButton

/// Replaces the split view's own toggle, which jumps between the sidebar's trailing edge and the window controls as
/// the sidebar opens and closes. This one stays next to the window controls in both states: an automatic item in the
/// sidebar's toolbar section, followed by a flexible space (`.navigation` would put it after the sidebar instead).
private struct SidebarToggleButton: View {
    @Binding var visibility: NavigationSplitViewVisibility

    var body: some View {
        Button {
            withAnimation {
                visibility = visibility == .detailOnly ? .all : .detailOnly
            }
        } label: {
            Label("Toggle Sidebar", systemImage: "sidebar.leading")
        }
        .help(Text("Toggle Sidebar"))
        .keyboardShortcut("s", modifiers: [.command, .control])
    }
}

// MARK: - SettingsSidebar

/// Pages grouped like System Settings; while searching, the matching settings instead.
struct SettingsSidebar: View {
    let navigation: SettingsNavigation

    var body: some View {
        if navigation.isSearching {
            SettingsSearchResults(navigation: navigation)
        } else {
            List(selection: Binding(
                get: { Optional(navigation.section) },
                set: {
                    if let section = $0 {
                        navigation.select(section)
                    }
                }
            )) {
                ForEach(SettingsSection.Group.allCases, id: \.self) { group in
                    Section {
                        ForEach(group.sections) { section in
                            SidebarRow(section: section)
                                .tag(section)
                        }
                    } header: {
                        if let title = group.title {
                            Text(title)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
        }
    }
}

// MARK: - SidebarRow

private struct SidebarRow: View {
    let section: SettingsSection

    var body: some View {
        Label {
            HStack(spacing: 6) {
                Text(section.title)
                if section.isExperimental {
                    Image(systemName: "flask")
                        .foregroundStyle(.secondary)
                        .imageScale(.small)
                        .accessibilityLabel(Text("Experimental"))
                }
            }
        } icon: {
            SettingsSectionIcon(section: section)
        }
    }
}

// MARK: - SettingsSearchResults

/// Sidebar while searching: matching settings grouped by page. Return or click opens the page at that setting.
private struct SettingsSearchResults: View {
    // MARK: - Internal

    let navigation: SettingsNavigation

    var body: some View {
        let results = navigation.searchResults
        if results.isEmpty {
            ContentUnavailableView.search(text: navigation.searchText)
        } else {
            List(selection: Binding(
                get: { selected },
                set: { setting in
                    selected = setting
                    if let setting {
                        navigation.open(setting)
                    }
                }
            )) {
                ForEach(SettingsSearch.sections(for: results)) { section in
                    Section(section.title) {
                        ForEach(results.filter { $0.section == section }, id: \.self) { setting in
                            Label {
                                Text(setting.title)
                            } icon: {
                                SettingsSectionIcon(section: section, size: 18)
                            }
                            .tag(setting)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .accessibilityLabel(Text("\(results.count) results"))
        }
    }

    // MARK: - Private

    @State private var selected: SettingID?
}

// MARK: - SettingsDetail

struct SettingsDetail: View {
    let section: SettingsSection
    let statusModel: MauslosStatusModel?

    var body: some View {
        switch section {
        case .general: GeneralSettingsPage(statusModel: statusModel)
        case .activation: ActivationSettingsPage()
        case .keyboard: KeyboardSettingsPage()
        case .clicks: ClickSettingsPage()
        case .pointer: PointerSettingsPage()
        case .hints: HintSettingsPage()
        case .grid: GridSettingsPage()
        case .actions: ActionSettingsPage()
        case .scrolling: ScrollSettingsPage()
        case .advanced: AdvancedSettingsPage()
        case .vim: VIMSettingsPage()
        }
    }
}
