import Foundation

// MARK: - AXAttributePlan

/// Immutable attribute selection for one semantic AX snapshot operation.
/// Concrete names and profile composition stay behind the transport seam.
nonisolated struct AXAttributePlan: Hashable {
    // MARK: - Internal

    static let traversal = make(.traversal)
    static let menuDiscovery = make(.menu)
    static let focus = make(.focus)
    static let screenTargetResolution = make(.screenTargetResolution)
    static let menuTargetResolution = make(.menuTargetResolution)

    let attributes: [Attribute]

    var attributeNames: [String] {
        attributes.map(\.rawValue)
    }

    var requestedAttributeCount: Int {
        attributes.count
    }

    static func scan(_ configuration: AccessibilityScanConfiguration) -> AXAttributePlan {
        let scopeProfile: Profile =
            switch configuration.scope {
            case .hints:
                .hint
            case .actions:
                .action
            case .scrollAreas:
                .scroll
            }
        var profiles: Set = [.traversal, scopeProfile]
        if configuration.experimentalHeuristicsEnabled,
           configuration.scope != .scrollAreas {
            profiles.insert(.experimentalClickability)
        }
        return make(profiles)
    }

    // MARK: - Private

    private enum Profile: Hashable {
        case traversal
        case hint
        case action
        case menu
        case scroll
        case experimentalClickability
        case focus
        case screenTargetResolution
        case menuTargetResolution
    }

    private static func make(_ profiles: Profile...) -> AXAttributePlan {
        make(Set(profiles))
    }

    private static func make(_ profiles: Set<Profile>) -> AXAttributePlan {
        let requested = profiles.reduce(into: Set<Attribute>()) { result, profile in
            result.formUnion(attributes(for: profile))
        }
        return AXAttributePlan(attributes: Attribute.allCases.filter(requested.contains))
    }

    private static func attributes(for profile: Profile) -> Set<Attribute> {
        switch profile {
        case .traversal:
            [.role, .frame, .position, .size, .hidden, .children, .visibleChildren]
        case .hint,
             .action:
            [.subrole, .description, .title, .value, .identifier]
        case .menu:
            [
                .role, .subrole, .hidden, .children, .description, .title, .value, .identifier, .enabled,
                .menuItemCommandCharacter, .menuItemCommandModifiers,
            ]
        case .scroll:
            [
                .subrole, .description, .title, .value, .identifier, .verticalScrollBar,
                .horizontalScrollBar,
            ]
        case .experimentalClickability:
            [.focusable, .domClassList]
        case .focus:
            [.role]
        case .screenTargetResolution:
            [.role, .subrole, .frame, .position, .size, .hidden, .enabled, .description, .title, .value, .identifier]
        case .menuTargetResolution:
            [.role, .children, .description, .title, .value]
        }
    }
}

// MARK: AXAttributePlan.Attribute

extension AXAttributePlan {
    nonisolated enum Attribute: String, CaseIterable, Hashable {
        case role = "AXRole"
        case subrole = "AXSubrole"
        case frame = "AXFrame"
        case position = "AXPosition"
        case size = "AXSize"
        case hidden = "AXHidden"
        case children = "AXChildren"
        case visibleChildren = "AXVisibleChildren"
        case description = "AXDescription"
        case title = "AXTitle"
        case value = "AXValue"
        case identifier = "AXIdentifier"
        case enabled = "AXEnabled"
        case focusable = "AXFocusable"
        case domClassList = "AXDOMClassList"
        case verticalScrollBar = "AXVerticalScrollBar"
        case horizontalScrollBar = "AXHorizontalScrollBar"
        case menuItemCommandCharacter = "AXMenuItemCmdChar"
        case menuItemCommandModifiers = "AXMenuItemCmdModifiers"
    }
}
