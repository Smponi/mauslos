import Cocoa
import CoreGraphics

// MARK: - ScreenGeometry

enum ScreenGeometry {
    // MARK: - Internal

    static func screenFrames() -> [CGRect] {
        NSScreen.screens.map(\.frame)
    }

    static func primaryScreen() -> NSScreen? {
        NSScreen.screens.first ?? NSScreen.main
    }

    static func activeScreen(cursorLocation: CGPoint = NSEvent.mouseLocation) -> NSScreen? {
        screen(containing: cursorLocation) ?? NSScreen.main ?? NSScreen.screens.first
    }

    static func screen(containing point: CGPoint) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(point) }
    }

    static func screen(intersecting rect: CGRect) -> NSScreen? {
        let bestMatch = NSScreen.screens
            .map { screen in
                (screen, screen.frame.intersection(rect).area)
            }
            .max { lhs, rhs in lhs.1 < rhs.1 }
        return bestMatch?.0
    }

    static func desktopFrame() -> CGRect {
        desktopFrame(for: screenFrames())
    }

    /// Accessibility and CGEvent APIs report global positions from the top-left of the primary display.
    /// AppKit's `NSScreen.frame` uses a bottom-left origin, so vertical display arrangements need conversion.
    static func accessibilityScreenFrames() -> [CGRect] {
        let frames = screenFrames()
        guard let primaryFrame = primaryScreen()?.frame ?? frames.first else {
            return []
        }

        return accessibilityScreenFrames(for: frames, primaryFrame: primaryFrame)
    }

    static func accessibilityScreenFrames(for screenFrames: [CGRect], primaryFrame: CGRect) -> [CGRect] {
        screenFrames.map { accessibilityFrame(for: $0, primaryFrame: primaryFrame) }
    }

    static func accessibilityDesktopFrame() -> CGRect {
        desktopFrame(for: accessibilityScreenFrames())
    }

    static func accessibilityDesktopFrame(for screenFrames: [CGRect], primaryFrame: CGRect) -> CGRect {
        desktopFrame(for: accessibilityScreenFrames(for: screenFrames, primaryFrame: primaryFrame))
    }

    static func accessibilityFrame(for screenFrame: CGRect, primaryFrame: CGRect) -> CGRect {
        CGRect(
            x: screenFrame.minX,
            y: primaryFrame.maxY - screenFrame.maxY,
            width: screenFrame.width,
            height: screenFrame.height
        )
    }

    static func desktopFrame(for screenFrames: [CGRect]) -> CGRect {
        guard let first = screenFrames.first else {
            return .zero
        }

        return screenFrames.dropFirst().reduce(first) { partialResult, frame in
            partialResult.union(frame)
        }
    }

    static func intersectsAnyScreen(_ rect: CGRect) -> Bool {
        intersectsAnyScreen(rect, screenFrames: screenFrames())
    }

    static func intersectsAnyScreen(_ rect: CGRect, screenFrames: [CGRect]) -> Bool {
        rect.width > 2 && rect.height > 2 && screenFrames.contains { $0.intersects(rect) }
    }

    static func intersectsAnyAccessibilityScreen(_ rect: CGRect) -> Bool {
        intersectsAnyScreen(rect, screenFrames: accessibilityScreenFrames())
    }

    static func clampToClosestScreen(_ point: CGPoint) -> CGPoint {
        clamp(point, to: screenFrames())
    }

    static func clamp(_ point: CGPoint, to screenFrames: [CGRect]) -> CGPoint {
        guard !screenFrames.isEmpty else {
            return point
        }

        if let containingFrame = screenFrames.first(where: { $0.contains(point) }) {
            return clamp(point, to: containingFrame)
        }

        return screenFrames
            .map { clamp(point, to: $0) }
            .min { distanceSquared(from: point, to: $0) < distanceSquared(from: point, to: $1) }
            ?? point
    }

    static func localPoint(_ point: CGPoint, in containerFrame: CGRect) -> CGPoint {
        CGPoint(x: point.x - containerFrame.minX, y: point.y - containerFrame.minY)
    }

    static func localRect(_ rect: CGRect, in containerFrame: CGRect) -> CGRect {
        CGRect(
            origin: localPoint(rect.origin, in: containerFrame),
            size: rect.size
        )
    }

    // MARK: - Private

    private static func clamp(_ point: CGPoint, to frame: CGRect) -> CGPoint {
        CGPoint(
            x: max(frame.minX, min(point.x, frame.maxX - 1)),
            y: max(frame.minY, min(point.y, frame.maxY - 1))
        )
    }

    private static func distanceSquared(from source: CGPoint, to target: CGPoint) -> CGFloat {
        let dx = source.x - target.x
        let dy = source.y - target.y
        return dx * dx + dy * dy
    }
}

extension CGRect {
    fileprivate var area: CGFloat {
        guard !isNull, !isEmpty else {
            return 0
        }

        return width * height
    }
}
