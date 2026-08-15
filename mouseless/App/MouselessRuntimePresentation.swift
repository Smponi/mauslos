import Cocoa

/// Presentation root owned by MouselessRuntime. Windows remain reusable across enable cycles,
/// avoiding duplicate notification observers while keeping disabled UI fully hidden.
@MainActor
final class MouselessRuntimePresentation: RuntimePresenting {
    // MARK: - Internal

    func show() {
        isRunning = true
        refresh()
    }

    func hide() {
        isRunning = false
        statusOverlay.hide()
        vimIndicator?.hide()
    }

    func refresh() {
        guard isRunning else {
            return
        }
        if UserSettings.shared.showDebugOverlay {
            statusOverlay.setActive(true)
        } else {
            statusOverlay.hide()
        }

        let config = UserSettings.shared.vimModeConfig
        if UserSettings.shared.vimModeEnabled, config.indicatorEnabled {
            if vimIndicator == nil {
                vimIndicator = VIMIndicatorWindow()
            }
            vimIndicator?.show()
        } else {
            vimIndicator?.hide()
            vimIndicator = nil
        }
    }

    func logAction(_ action: String, keyCode: UInt16) {
        guard isRunning, UserSettings.shared.showDebugOverlay else {
            return
        }
        statusOverlay.logAction(action, keyCode: keyCode)
    }

    // MARK: - Private

    private let statusOverlay = StatusOverlay()
    private var vimIndicator: VIMIndicatorWindow?
    private var isRunning = false
}
