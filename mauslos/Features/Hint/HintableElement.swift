import CoreGraphics
import Foundation

/// UI projection of a value-only accessibility target. Live AX handles never cross
/// from AccessibilityScanner's executor into mode or overlay state.
nonisolated struct HintableElement: Identifiable, Equatable {
    // MARK: - Lifecycle

    init?(target: TargetSnapshot) {
        guard target.frame != nil else {
            return nil
        }
        self.target = target
    }

    init(
        id: UUID = UUID(),
        pid: pid_t = 0,
        kind: AccessibilityTargetKind = .clickable,
        frame: CGRect,
        hint: String,
        description: String?,
        displayText _: String?,
        isTextElement: Bool,
        role: String
    ) {
        target = TargetSnapshot(
            id: id,
            identity: TargetIdentity(
                pid: pid,
                role: role,
                subrole: "",
                accessibilityIdentifier: nil,
                expectedFrame: frame,
                menuPath: []
            ),
            kind: kind,
            frame: frame,
            hint: hint,
            label: description,
            role: role,
            breadcrumb: [],
            shortcut: nil,
            isTextElement: isTextElement
        )
    }

    // MARK: - Internal

    private(set) var target: TargetSnapshot

    var id: UUID {
        target.id
    }

    var frame: CGRect {
        target.frame ?? .zero
    }

    var hint: String {
        get { target.hint }
        set { target.hint = newValue }
    }

    var description: String? {
        target.label
    }

    var displayText: String? {
        target.label
    }

    var isTextElement: Bool {
        target.isTextElement
    }

    var role: String {
        target.role
    }

    var centerPoint: CGPoint {
        CGPoint(x: frame.midX, y: frame.midY)
    }
}
