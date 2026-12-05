import AppKit

// MARK: - DisplayOverlayPool

/// One overlay window per display instead of one window over the desktop union: no huge transparent areas on L-shaped
/// arrangements, no window larger than the maximum texture size, and each window gets its own display's backing scale
/// and color space. Windows are reused by display id; a changed arrangement (`ScreenGeometry.current` is rebuilt
/// after `didChangeScreenParametersNotification`) is reconciled on the next show.
@MainActor
final class DisplayOverlayPool<Window: NSWindow> {
    // MARK: - Lifecycle

    init(makeWindow: @escaping (DisplayGeometry.Display) -> Window) {
        self.makeWindow = makeWindow
    }

    // MARK: - Internal

    typealias Entry = (display: DisplayGeometry.Display, window: Window)

    private(set) var entries: [Entry] = []

    var windows: [Window] {
        entries.map(\.window)
    }

    /// Windows for every display of `geometry`, each covering its display's AppKit frame. Windows of displays that
    /// disappeared are passed to `retire` (close them there).
    func reconcile(with geometry: DisplayGeometry, retire: (Window) -> Void) -> [Entry] {
        guard entries.map(\.display) != geometry.displays else {
            return entries
        }
        var reusable = Dictionary(uniqueKeysWithValues: entries.map { ($0.display.id, $0.window) })
        entries = geometry.displays.map { display in
            let window = reusable.removeValue(forKey: display.id) ?? makeWindow(display)
            if window.frame != display.appKitFrame.cgRect {
                window.setFrame(display.appKitFrame.cgRect, display: false)
            }
            return (display, window)
        }
        reusable.values.forEach(retire)
        return entries
    }

    func removeAll(retire: (Window) -> Void) {
        entries.forEach { retire($0.window) }
        entries = []
    }

    // MARK: - Private

    private let makeWindow: (DisplayGeometry.Display) -> Window
}
