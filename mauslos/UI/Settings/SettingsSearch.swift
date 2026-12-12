import Foundation

// MARK: - SettingID

/// Every searchable setting. The title is also the row label on its page, so search results and rows can never
/// disagree; keywords add synonyms people actually type ("cursor", "Maus", "Electron").
enum SettingID: String, CaseIterable, Hashable {
    // General
    case enabled
    case launchAtLogin
    case automaticUpdates
    case checkForUpdates
    case setupGuide
    // Activation
    case activationKeys
    case activationSide
    case tapToShowHints
    case tapLength
    case matchPolicy
    // Keys
    case keyMovement
    case keyClicks
    case keyModes
    case keyScrolling
    case keyDrag
    // Clicks
    case clickMappings
    // Pointer
    case pointerSpeed
    case pointerAcceleration
    // Hints
    case hintMode
    case hintCharacters
    case hintSize
    // Grid
    case gridMode
    case gridRightClick
    // Action palette
    case actionMode
    case actionHintLabels
    case actionMenuBar
    case actionSystemMenu
    // Scrolling
    case scrollMode
    case scrollSpeed
    case scrollAcceleration
    case scrollMaxSpeed
    case animations
    // Advanced
    case electron
    case heuristics
    case scanDepth
    case debugOverlay
    case logging
    // VIM
    case vimMode

    // MARK: - Internal

    var section: SettingsSection {
        switch self {
        case .enabled,
             .launchAtLogin,
             .automaticUpdates,
             .checkForUpdates,
             .setupGuide: .general
        case .activationKeys,
             .activationSide,
             .tapToShowHints,
             .tapLength,
             .matchPolicy: .activation
        case .keyMovement,
             .keyClicks,
             .keyModes,
             .keyScrolling,
             .keyDrag: .keyboard
        case .clickMappings: .clicks
        case .pointerSpeed,
             .pointerAcceleration: .pointer
        case .hintMode,
             .hintCharacters,
             .hintSize: .hints
        case .gridMode,
             .gridRightClick: .grid
        case .actionMode,
             .actionHintLabels,
             .actionMenuBar,
             .actionSystemMenu: .actions
        case .scrollMode,
             .scrollSpeed,
             .scrollAcceleration,
             .scrollMaxSpeed,
             .animations: .scrolling
        case .electron,
             .heuristics,
             .scanDepth,
             .debugOverlay,
             .logging: .advanced
        case .vimMode: .vim
        }
    }

    var title: String {
        switch self {
        case .enabled: String(localized: "Use Mauslos")
        case .launchAtLogin: String(localized: "Open at Login")
        case .automaticUpdates: String(localized: "Check for Updates Automatically")
        case .checkForUpdates: String(localized: "Mauslos Version")
        case .animations: String(localized: "Animate Highlight")
        case .setupGuide: String(localized: "Setup Guide")
        case .activationKeys: String(localized: "Activation Keys")
        case .activationSide: String(localized: "Which Side")
        case .tapToShowHints: String(localized: "Tap to Show Hints")
        case .tapLength: String(localized: "Tap Length")
        case .matchPolicy: String(localized: "Activate Even With Other Modifiers")
        case .keyMovement: String(localized: "Move")
        case .keyClicks: String(localized: "Click")
        case .keyModes: String(localized: "Open Modes")
        case .keyScrolling: String(localized: "Scroll")
        case .keyDrag: String(localized: "Drag and Drop")
        case .clickMappings: String(localized: "Custom Clicks")
        case .pointerSpeed: String(localized: "Pointer Speed")
        case .pointerAcceleration: String(localized: "Acceleration")
        case .hintMode: String(localized: "Hint Mode")
        case .hintCharacters: String(localized: "Hint Characters")
        case .hintSize: String(localized: "Label Size")
        case .gridMode: String(localized: "Grid Mode")
        case .gridRightClick: String(localized: "Right-Click Modifier")
        case .actionMode: String(localized: "Action Palette")
        case .actionHintLabels: String(localized: "Show Labels on Screen")
        case .actionMenuBar: String(localized: "Include Menu Bar Commands")
        case .actionSystemMenu: String(localized: "Include Apple Menu")
        case .scrollMode: String(localized: "Scroll Mode")
        case .scrollSpeed: String(localized: "Scroll Speed")
        case .scrollAcceleration: String(localized: "Speed Up While Held")
        case .scrollMaxSpeed: String(localized: "Top Speed")
        case .electron: String(localized: "Electron App Support")
        case .heuristics: String(localized: "Find Hidden Buttons")
        case .scanDepth: String(localized: "Scan Depth")
        case .debugOverlay: String(localized: "Debug Overlay")
        case .logging: String(localized: "Debug Logging")
        case .vimMode: String(localized: "VIM Mode")
        }
    }

    /// Space-separated synonyms, localized. English terms that also appear in German UIs stay in both.
    var keywords: String {
        switch self {
        case .enabled: String(localized: "search.enabled", defaultValue: "on off pause resume enable disable status")
        case .launchAtLogin: String(localized: "search.launchAtLogin", defaultValue: "startup login autostart boot")
        case .automaticUpdates: String(localized: "search.automaticUpdates", defaultValue: "update upgrade sparkle new")
        case .checkForUpdates: String(localized: "search.checkForUpdates", defaultValue: "update version release about")
        case .animations: String(localized: "search.animations", defaultValue: "motion fade animation effects")
        case .setupGuide: String(localized: "search.setupGuide", defaultValue: "onboarding tutorial permission help")
        case .activationKeys: String(
                localized: "search.activationKeys",
                defaultValue: "modifier option control command shortcut hotkey trigger"
            )
        case .activationSide: String(localized: "search.activationSide", defaultValue: "left right option alt")
        case .tapToShowHints: String(localized: "search.tapToShowHints", defaultValue: "tap press hints quick")
        case .tapLength: String(localized: "search.tapLength", defaultValue: "duration timing milliseconds")
        case .matchPolicy: String(localized: "search.matchPolicy", defaultValue: "shift modifiers exact superset")
        case .keyMovement: String(
                localized: "search.keyMovement",
                defaultValue: "up down left right arrows bindings keymap cursor"
            )
        case .keyClicks: String(localized: "search.keyClicks", defaultValue: "left click right click double click")
        case .keyModes: String(localized: "search.keyModes", defaultValue: "hint grid action scroll bindings")
        case .keyScrolling: String(localized: "search.keyScrolling", defaultValue: "scroll up down left right")
        case .keyDrag: String(localized: "search.keyDrag", defaultValue: "drag drop hold mouse button")
        case .clickMappings: String(
                localized: "search.clickMappings",
                defaultValue: "middle button command click triple modifier"
            )
        case .pointerSpeed: String(localized: "search.pointerSpeed", defaultValue: "cursor mouse fast slow velocity")
        case .pointerAcceleration: String(localized: "search.pointerAcceleration", defaultValue: "ramp precision")
        case .hintMode: String(localized: "search.hintMode", defaultValue: "labels badges letters click")
        case .hintCharacters: String(localized: "search.hintCharacters", defaultValue: "letters alphabet home row")
        case .hintSize: String(localized: "search.hintSize", defaultValue: "scale bigger smaller font badge")
        case .gridMode: String(localized: "search.gridMode", defaultValue: "columns cells jump screen")
        case .gridRightClick: String(localized: "search.gridRightClick", defaultValue: "shift secondary context")
        case .actionMode: String(localized: "search.actionMode", defaultValue: "command palette search menu")
        case .actionHintLabels: String(localized: "search.actionHintLabels", defaultValue: "badges overlay")
        case .actionMenuBar: String(localized: "search.actionMenuBar", defaultValue: "menus commands")
        case .actionSystemMenu: String(localized: "search.actionSystemMenu", defaultValue: "apple menu about")
        case .scrollMode: String(localized: "search.scrollMode", defaultValue: "scroll area target")
        case .scrollSpeed: String(localized: "search.scrollSpeed", defaultValue: "fast slow wheel")
        case .scrollAcceleration: String(localized: "search.scrollAcceleration", defaultValue: "ramp hold")
        case .scrollMaxSpeed: String(localized: "search.scrollMaxSpeed", defaultValue: "maximum multiplier")
        case .electron: String(
                localized: "search.electron",
                defaultValue: "chromium vs code slack discord compatibility"
            )
        case .heuristics: String(localized: "search.heuristics", defaultValue: "experimental obsidian detection")
        case .scanDepth: String(localized: "search.scanDepth", defaultValue: "performance nested deep cpu")
        case .debugOverlay: String(localized: "search.debugOverlay", defaultValue: "developer diagnostics")
        case .logging: String(localized: "search.logging", defaultValue: "console logs developer level")
        case .vimMode: String(localized: "search.vimMode", defaultValue: "vi modal normal insert leader experimental")
        }
    }
}

// MARK: - SettingsSearch

/// Search over every setting, like System Settings: pure, synchronous, ~40 entries, well under a millisecond.
enum SettingsSearch {
    /// Settings matching every word of `query` in title, keywords or page title, in sidebar order (`SettingID` is
    /// declared in that order).
    static func results(for query: String) -> [SettingID] {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else {
            return []
        }
        return SettingID.allCases
            .filter { setting in
                let haystack = "\(setting.title) \(setting.keywords) \(setting.section.title)"
                return words.allSatisfy { haystack.localizedStandardContains($0) }
            }
    }

    /// Pages that contain at least one result, in sidebar order.
    static func sections(for results: [SettingID]) -> [SettingsSection] {
        SettingsSection.allCases.filter { section in results.contains { $0.section == section } }
    }
}
