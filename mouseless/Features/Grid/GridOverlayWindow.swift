//
//  GridOverlayWindow.swift
//  mouseless
//
//  The Grid overlay on one display: a drawing view for the grid, an aim mark that follows nudging, and the intent
//  strip under the chosen cell. AppKit + CoreText only; no SwiftUI diffing on the key path.
//

import Cocoa
import QuartzCore

// MARK: - GridOverlayWindow

@MainActor
final class GridOverlayWindow: NSWindow {
    // MARK: - Lifecycle

    convenience init() {
        self.init(layoutCache: .shared)
    }

    init(layoutCache: GridLayoutCache) {
        self.layoutCache = layoutCache
        // The frame is set per activation to the display under the cursor (`show`).
        super.init(
            contentRect: .zero,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )

        level = NSWindow.Level(Int(CGWindowLevelForKey(.statusWindow)))
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        canHide = false
        contentView = container
        container.addSubview(grid)
        container.addSubview(strip)
        strip.isHidden = true
        grid.autoresizingMask = [.width, .height]
        aim.isHidden = true
    }

    // MARK: - Internal

    func show(_ model: GridOverlayModel, config: GridConfiguration) {
        guard let layoutKey = GridLayoutCacheKey(
            screenSize: config.size,
            columns: config.columns,
            rows: config.rows
        )
        else {
            logWarn(.gridMode, "Grid configuration is outside the supported layout domain")
            return
        }
        let layout = layoutCache.layout(for: layoutKey)
        let wasVisible = isVisible
        if frame != config.windowFrame.cgRect {
            setFrame(config.windowFrame.cgRect, display: false)
        }
        grid.frame = container.bounds
        installAimIfNeeded()
        grid.update(
            state: model.state,
            layout: layout,
            labels: GridLabels(columns: layoutCache.columnLabels, rows: layoutCache.cellLabels)
        )
        updateAim(model.aim)
        updateStrip(model.intent, state: model.state, layout: layout)

        guard !wasVisible else {
            return
        }
        alphaValue = reduceMotion ? 1 : 0
        orderFrontRegardless()
        if !reduceMotion {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.1
                animator().alphaValue = 1
            }
        }
    }

    /// Per display frame while nudging: one layer position, no redraw.
    func moveAim(to point: CGPoint) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        aim.position = point
        aim.isHidden = false
        CATransaction.commit()
    }

    func dismiss() {
        strip.isHidden = true
        aim.isHidden = true
        orderOut(nil)
    }

    // MARK: - Private

    private let layoutCache: GridLayoutCache
    private let container = FlippedView()
    private let grid = GridOverlayDrawingView()
    private let strip = GridIntentStripView()
    private let aim = GridOverlayWindow.makeAim()

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// Orange ring with a dark rim: the point Space clicks.
    private static func makeAim() -> CAShapeLayer {
        let layer = CAShapeLayer()
        let ring = CGRect(x: -4.5, y: -4.5, width: 9, height: 9)
        layer.path = CGPath(ellipseIn: ring, transform: nil)
        layer.fillColor = nil
        layer.strokeColor = GridPalette.accent.cgColor
        layer.lineWidth = 1.5
        let rim = CAShapeLayer()
        rim.path = CGPath(ellipseIn: ring.insetBy(dx: -1.25, dy: -1.25), transform: nil)
        rim.fillColor = nil
        rim.strokeColor = GridPalette.scrim(0.5).cgColor
        rim.lineWidth = 1
        layer.addSublayer(rim)
        layer.zPosition = 10
        return layer
    }

    private func installAimIfNeeded() {
        guard aim.superlayer == nil, let host = container.layer else {
            return
        }
        for layer in [aim] + (aim.sublayers ?? []) {
            layer.contentsScale = backingScaleFactor
        }
        host.addSublayer(aim)
    }

    private func updateAim(_ point: CGPoint?) {
        guard let point else {
            aim.isHidden = true
            return
        }
        moveAim(to: point)
    }

    /// Under the cell, centered on it and kept on the display; above it when the cell is at the bottom edge.
    private func updateStrip(_ intent: GridIntentStrip?, state: GridModeState, layout: CachedGridLayout) {
        guard let intent, case let .cellSelected(column, row) = state,
              let cell = layout.cell(column: column, row: row)?.frame
        else {
            strip.isHidden = true
            return
        }
        let wasHidden = strip.isHidden
        strip.update(intent)
        let margin = GridIntentStripView.margin
        let size = strip.stripSize
        let bounds = container.bounds
        let x = min(max(8, cell.midX - size.width / 2), bounds.width - size.width - 8)
        let below = cell.maxY + 10
        let y = below + size.height + 8 <= bounds.height ? below : cell.minY - 10 - size.height
        strip.setFrameOrigin(NSPoint(x: x.rounded() - margin, y: y.rounded() - margin))
        strip.isHidden = false
        guard wasHidden, !reduceMotion, let layer = strip.layer else {
            return
        }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = 0.12
        layer.add(fade, forKey: "reveal")
    }
}

// MARK: - FlippedView

/// Top-left container: the overlay's children use the display's local (global-oriented) coordinates directly.
private final class FlippedView: NSView {
    // MARK: - Lifecycle

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    // MARK: - Internal

    override var isFlipped: Bool {
        true
    }
}
