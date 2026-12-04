import Combine
import Foundation
import Observation

// MARK: - LaunchAtLoginControlling

protocol LaunchAtLoginControlling {
    var isEnabled: Bool { get }
    func setEnabled(_ enabled: Bool)
}

// MARK: - SystemLaunchAtLogin

struct SystemLaunchAtLogin: LaunchAtLoginControlling {
    var isEnabled: Bool {
        LaunchAtLoginManager.isEnabled
    }

    func setEnabled(_ enabled: Bool) {
        LaunchAtLoginManager.setEnabled(enabled)
    }
}

// MARK: - SettingsStore

/// Read/write facade over `UserSettings` for the Settings window (ADR 0012). Persistence stays in `UserSettings`
/// (ADR 0007); this class only mirrors values into `@Observable` properties so a view re-renders when *its* values
/// change — dragging the hint-size slider no longer invalidates every row that observes `UserSettings`.
///
/// Writes go straight through to `UserSettings`. Changes made elsewhere (setup guide, menu bar) arrive through
/// `objectWillChange` and are re-read once per run-loop turn; only values that differ are assigned.
/// Lives as long as the Settings window; nothing is retained after it closes.
@Observable
final class SettingsStore {
    // MARK: - Lifecycle

    init(
        settings: UserSettings = .shared,
        launchAtLogin: any LaunchAtLoginControlling = SystemLaunchAtLogin()
    ) {
        self.settings = settings
        launchAtLoginService = launchAtLogin
        launchAtLoginEnabled = launchAtLogin.isEnabled
        load()
        changeSubscription = settings.objectWillChange.sink { [weak self] _ in
            MainActor.assumeIsolated {
                self?.scheduleReload()
            }
        }
    }

    // MARK: - Internal

    /// Read-only mirror; edit through the key-binding methods so conflicts and defaults stay in `KeyMapEditor`.
    private(set) var keyMapping: [UInt16: MouseAction] = [:]

    /// Clicks
    private(set) var modeClickConfig: ModeClickConfig = .default

    /// VIM (experimental; its editors keep their own `UserSettings` bindings)
    private(set) var vimModeEnabled = false

    /// General
    var launchAtLoginEnabled: Bool {
        didSet {
            guard !isLoading, launchAtLoginEnabled != oldValue else {
                return
            }
            launchAtLoginService.setEnabled(launchAtLoginEnabled)
            isLoading = true
            launchAtLoginEnabled = launchAtLoginService.isEnabled
            isLoading = false
        }
    }

    var animationsEnabled = true {
        didSet { write { $0.animationsEnabled = animationsEnabled } }
    }

    /// Activation
    var activationModifiers: ActivationModifierSet = .default {
        didSet {
            write { $0.updateActivationModifiers(activationModifiers) }
            reload(\.activationModifiers, settings.activationModifiers) // sanitized form
        }
    }

    var activationMatchPolicy: ActivationMatchPolicy = .exact {
        didSet { write { $0.activationMatchPolicy = activationMatchPolicy } }
    }

    var tapToShowHints = true {
        didSet { write { $0.tapToShowHints = tapToShowHints } }
    }

    var activationTapThreshold = 0.2 {
        didSet { write { $0.activationTapThreshold = activationTapThreshold } }
    }

    /// Pointer & scrolling
    var pointerSpeed = PointerSpeed.defaultValue {
        didSet { write { $0.pointerSpeed = pointerSpeed } }
    }

    var pointerAcceleration = true {
        didSet { write { $0.pointerAcceleration = pointerAcceleration } }
    }

    var scrollSpeed = 5.0 {
        didSet { write { $0.scrollSpeed = scrollSpeed } }
    }

    var scrollAcceleration = true {
        didSet { write { $0.scrollAcceleration = scrollAcceleration } }
    }

    var scrollAccelerationMax = 3.0 {
        didSet { write { $0.scrollAccelerationMax = scrollAccelerationMax } }
    }

    /// Modes
    var hintModeEnabled = true {
        didSet { write { $0.hintModeEnabled = hintModeEnabled } }
    }

    var gridModeEnabled = true {
        didSet { write { $0.gridModeEnabled = gridModeEnabled } }
    }

    var actionModeEnabled = true {
        didSet { write { $0.actionModeEnabled = actionModeEnabled } }
    }

    var scrollModeEnabled = true {
        didSet { write { $0.scrollModeEnabled = scrollModeEnabled } }
    }

    /// Hints
    var hintCharacters = "asdfghjkl" {
        didSet { write { $0.hintCharacters = hintCharacters } }
    }

    var hintLabelScale = 0.85 {
        didSet { write { $0.hintLabelScale = hintLabelScale } }
    }

    /// Grid
    var gridRightClickModifier: ModifierKey = .control {
        didSet { write { $0.gridRightClickModifierRaw = gridRightClickModifier.rawValue } }
    }

    /// Action palette
    var actionModeShowHintLabels = true {
        didSet { write { $0.actionModeShowHintLabels = actionModeShowHintLabels } }
    }

    var actionModeIncludeMenuBar = true {
        didSet { write { $0.actionModeIncludeMenuBar = actionModeIncludeMenuBar } }
    }

    var actionModeIncludeSystemMenu = false {
        didSet { write { $0.actionModeIncludeSystemMenu = actionModeIncludeSystemMenu } }
    }

    /// Advanced
    var electronAccessibilityEnabled = true {
        didSet { write { $0.electronAccessibilityEnabled = electronAccessibilityEnabled } }
    }

    var experimentalHeuristicsEnabled = false {
        didSet { write { $0.experimentalHeuristicsEnabled = experimentalHeuristicsEnabled } }
    }

    var hintScanningDepth = 30 {
        didSet { write { $0.hintScanningDepth = hintScanningDepth } }
    }

    var showDebugOverlay = false {
        didSet {
            write { $0.showDebugOverlay = showDebugOverlay }
            if !isLoading, showDebugOverlay != oldValue {
                SettingsNotification.postDebugOverlayChanged()
            }
        }
    }

    var loggingEnabled = false {
        didSet { write { $0.loggingEnabled = loggingEnabled } }
    }

    var loggingLevel = LogLevel.info.rawValue {
        didSet { write { $0.loggingLevel = loggingLevel } }
    }

    var hasCustomKeyMapping: Bool {
        keyMapping != UserSettings.defaultKeyMapping
    }

    // MARK: Key bindings

    func keys(for action: MouseAction) -> [UInt16] {
        KeyMapEditor.keys(for: action, in: keyMapping)
    }

    func conflict(assigning keyCode: UInt16, to action: MouseAction) -> MouseAction? {
        KeyMapEditor.conflict(assigning: keyCode, to: action, in: keyMapping)
    }

    func isDefault(_ action: MouseAction) -> Bool {
        KeyMapEditor.isDefault(action, in: keyMapping, defaults: UserSettings.defaultKeyMapping)
    }

    func resetConflicts(for action: MouseAction) -> [UInt16: MouseAction] {
        KeyMapEditor.resetConflicts(for: action, in: keyMapping, defaults: UserSettings.defaultKeyMapping)
    }

    func assignKey(_ keyCode: UInt16, to action: MouseAction) {
        settings.assignKey(keyCode, to: action)
        reload(\.keyMapping, settings.keyMapping)
    }

    func removeKey(_ keyCode: UInt16) {
        settings.removeKey(keyCode)
        reload(\.keyMapping, settings.keyMapping)
    }

    func resetKeybindings(for action: MouseAction) {
        settings.resetKeybindings(for: action)
        reload(\.keyMapping, settings.keyMapping)
    }

    // MARK: Click mappings

    func clickConfigs(for mode: UserSettings.ClickConfigMode) -> [UInt16: ClickActionConfig] {
        switch mode {
        case .normal: modeClickConfig.normalMode
        case .grid: modeClickConfig.gridMode
        case .hint: modeClickConfig.hintMode
        }
    }

    func updateClickConfig(mode: UserSettings.ClickConfigMode, keyCode: UInt16, config: ClickActionConfig) {
        settings.updateClickConfig(mode: mode, keyCode: keyCode, config: config)
        reload(\.modeClickConfig, settings.modeClickConfig)
    }

    func removeClickConfig(mode: UserSettings.ClickConfigMode, keyCode: UInt16) {
        settings.removeClickConfig(mode: mode, keyCode: keyCode)
        reload(\.modeClickConfig, settings.modeClickConfig)
    }

    // MARK: VIM

    func setVIMEnabled(_ enabled: Bool) {
        settings.updateVIMEnabled(enabled)
        SettingsNotification.postVIMSettingsChanged()
        reload(\.vimModeEnabled, settings.vimModeEnabled)
    }

    // MARK: Defaults

    /// Whether "Restore Defaults" has anything to do. Scalar sections always offer it: migrations write some keys,
    /// so "key present" does not mean "changed".
    func canRestoreDefaults(_ section: SettingsSection) -> Bool {
        switch section {
        case .keyboard: hasCustomKeyMapping
        case .clicks: !Self.clickConfigsMatch(modeClickConfig, .default)
        case .vim,
             .general: false
        default: true
        }
    }

    /// Restores a section's values to their fresh-install defaults (`UserSettings.Default`, `defaultKeyMapping`,
    /// `ModeClickConfig.default`). Launch at login, VIM and the setup state are never touched.
    func restoreDefaults(_ section: SettingsSection) {
        typealias Default = UserSettings.Default
        switch section {
        case .general,
             .vim:
            break
        case .activation:
            activationModifiers = .default
            activationMatchPolicy = Default.activationMatchPolicy
            tapToShowHints = Default.tapToShowHints
            activationTapThreshold = Default.activationTapThreshold
        case .keyboard:
            settings.resetAllKeybindings()
            reload(\.keyMapping, settings.keyMapping)
        case .clicks:
            settings.modeClickConfig = .default
            settings.saveModeClickConfig()
            reload(\.modeClickConfig, settings.modeClickConfig)
        case .pointer:
            pointerSpeed = Default.pointerSpeed
            pointerAcceleration = Default.pointerAcceleration
        case .hints:
            hintModeEnabled = Default.modeEnabled
            hintCharacters = Default.hintCharacters
            hintLabelScale = Default.hintLabelScale
        case .grid:
            gridModeEnabled = Default.modeEnabled
            gridRightClickModifier = Default.gridRightClickModifier
        case .actions:
            actionModeEnabled = Default.modeEnabled
            actionModeShowHintLabels = Default.actionModeShowHintLabels
            actionModeIncludeMenuBar = Default.actionModeIncludeMenuBar
            actionModeIncludeSystemMenu = Default.actionModeIncludeSystemMenu
        case .scrolling:
            scrollModeEnabled = Default.modeEnabled
            scrollSpeed = Default.scrollSpeed
            scrollAcceleration = Default.scrollAcceleration
            scrollAccelerationMax = Default.scrollAccelerationMax
            animationsEnabled = Default.animationsEnabled
        case .advanced:
            electronAccessibilityEnabled = Default.electronAccessibilityEnabled
            experimentalHeuristicsEnabled = Default.experimentalHeuristicsEnabled
            hintScanningDepth = Default.hintScanningDepth
            showDebugOverlay = Default.showDebugOverlay
            loggingEnabled = Default.loggingEnabled
            loggingLevel = Default.loggingLevel
        }
    }

    /// Re-reads every value now. Normally driven by `UserSettings.objectWillChange`.
    func load() {
        isLoading = true
        defer { isLoading = false }
        reload(\.animationsEnabled, settings.animationsEnabled)
        reload(\.activationModifiers, settings.activationModifiers)
        reload(\.activationMatchPolicy, settings.activationMatchPolicy)
        reload(\.tapToShowHints, settings.tapToShowHints)
        reload(\.activationTapThreshold, settings.activationTapThreshold)
        reload(\.keyMapping, settings.keyMapping)
        reload(\.pointerSpeed, settings.pointerSpeed)
        reload(\.pointerAcceleration, settings.pointerAcceleration)
        reload(\.scrollSpeed, settings.scrollSpeed)
        reload(\.scrollAcceleration, settings.scrollAcceleration)
        reload(\.scrollAccelerationMax, settings.scrollAccelerationMax)
        reload(\.hintModeEnabled, settings.hintModeEnabled)
        reload(\.gridModeEnabled, settings.gridModeEnabled)
        reload(\.actionModeEnabled, settings.actionModeEnabled)
        reload(\.scrollModeEnabled, settings.scrollModeEnabled)
        reload(\.hintCharacters, settings.hintCharacters)
        reload(\.hintLabelScale, settings.hintLabelScale)
        reload(\.gridRightClickModifier, settings.gridRightClickModifier)
        reload(\.actionModeShowHintLabels, settings.actionModeShowHintLabels)
        reload(\.actionModeIncludeMenuBar, settings.actionModeIncludeMenuBar)
        reload(\.actionModeIncludeSystemMenu, settings.actionModeIncludeSystemMenu)
        reload(\.modeClickConfig, settings.modeClickConfig)
        reload(\.electronAccessibilityEnabled, settings.electronAccessibilityEnabled)
        reload(\.experimentalHeuristicsEnabled, settings.experimentalHeuristicsEnabled)
        reload(\.hintScanningDepth, settings.hintScanningDepth)
        reload(\.showDebugOverlay, settings.showDebugOverlay)
        reload(\.loggingEnabled, settings.loggingEnabled)
        reload(\.loggingLevel, settings.loggingLevel)
        reload(\.vimModeEnabled, settings.vimModeEnabled)
    }

    // MARK: - Private

    @ObservationIgnored private let settings: UserSettings

    @ObservationIgnored private let launchAtLoginService: any LaunchAtLoginControlling
    @ObservationIgnored private var changeSubscription: AnyCancellable?
    @ObservationIgnored private var isLoading = false
    @ObservationIgnored private var reloadScheduled = false

    /// `ModeClickConfig.default` mints new ids on every call; compare what the mappings do, not their ids.
    private static func clickConfigsMatch(_ lhs: ModeClickConfig, _ rhs: ModeClickConfig) -> Bool {
        func signature(_ map: [UInt16: ClickActionConfig]) -> [UInt16: [UInt64]] {
            map.mapValues { [UInt64($0.mouseButton.rawValue), UInt64($0.clickType.rawValue), $0.intentionalModifiers] }
        }
        return signature(lhs.normalMode) == signature(rhs.normalMode)
            && signature(lhs.gridMode) == signature(rhs.gridMode)
            && signature(lhs.hintMode) == signature(rhs.hintMode)
            && lhs.dragModeModifiers == rhs.dragModeModifiers
    }

    private func write(_ apply: (UserSettings) -> Void) {
        guard !isLoading else {
            return
        }
        apply(settings)
    }

    /// Assigns only real changes, so observers of unchanged values are not invalidated.
    private func reload<Value: Equatable>(_ keyPath: ReferenceWritableKeyPath<SettingsStore, Value>, _ value: Value) {
        guard self[keyPath: keyPath] != value else {
            return
        }
        let wasLoading = isLoading
        isLoading = true
        self[keyPath: keyPath] = value
        isLoading = wasLoading
    }

    private func scheduleReload() {
        guard !reloadScheduled else {
            return
        }
        reloadScheduled = true
        DispatchQueue.main.async { [weak self] in
            self?.reloadScheduled = false
            self?.load()
        }
    }
}
