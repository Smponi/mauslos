//
//  GridOverlayModel.swift
//  mouseless
//
//  What the Grid overlay shows, as values. The controller builds it; the drawing view only renders it.
//

import CoreGraphics
import Foundation

// MARK: - GridOverlayModel

struct GridOverlayModel: Equatable {
    var state: GridModeState
    /// Where Space clicks (display-local, top-left); nil before a cell is chosen and while picking a drag.
    var aim: CGPoint?
    /// Shown after hesitation or when a meaningful modifier is held; nil otherwise.
    var intent: GridIntentStrip?
}

// MARK: - GridIntentStrip

/// The one hint Grid gives at its last step: what a commit does now, and which held key changes it. Fixed segments,
/// so holding a modifier only moves the highlight — nothing shifts under the eye.
nonisolated struct GridIntentStrip: Equatable, Sendable {
    // MARK: - Lifecycle

    init(rules: GridModifierRules, intent: GridClickIntent) {
        let plain = Segment(
            key: "␣",
            title: String(localized: "Click"),
            isActive: !intent.isRightClick && intent.passedModifiers.isEmpty
        )
        let rightClick = rules.rightClick.map { key in
            Segment(key: key.symbol, title: String(localized: "Right-click"), isActive: intent.isRightClick)
        }
        // `GridModifierRules.passable` is ⌘ only, hence one title.
        let passed = rules.passed.map { key in
            Segment(
                key: key.symbol,
                title: String(localized: "Command-click"),
                isActive: intent.passedModifiers.contains(key.flag)
            )
        }
        segments = [plain] + (rightClick.map { [$0] } ?? []) + passed
    }

    // MARK: - Internal

    struct Segment: Equatable, Hashable, Sendable {
        let key: String
        let title: String
        let isActive: Bool
    }

    let segments: [Segment]
}
