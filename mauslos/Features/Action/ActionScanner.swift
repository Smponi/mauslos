import CoreGraphics
import Foundation

/// Pure value mapper. AX traversal belongs exclusively to AccessibilityScanner.
nonisolated enum ActionScanner {
    // MARK: - Internal

    struct ScanResult {
        let items: [ActionItem]
        let hintElements: [HintableElement]
    }

    static func map(_ snapshot: ScanSnapshot) -> ScanResult {
        let hintTargets = snapshot.targets.filter { $0.kind == .clickable }
        let hintElements = hintTargets.compactMap(HintableElement.init(target:))
        let menuItems = snapshot.targets.filter { $0.kind == .menuItem }.compactMap(makeMenuItem)
        let hintItems = hintTargets.compactMap(makeHintItem)

        return ScanResult(
            items: deduplicate(menuItems + hintItems),
            hintElements: hintElements
        )
    }

    // MARK: - Private

    private struct DedupeKey: Hashable {
        let text: String
        let source: ActionSource
    }

    private static func makeMenuItem(_ target: TargetSnapshot) -> ActionItem? {
        guard let title = target.label, !title.isEmpty else {
            return nil
        }
        return ActionItem(
            target: target,
            title: title,
            description: target.label,
            breadcrumb: target.breadcrumb,
            source: .menu,
            frame: nil,
            shortcut: target.shortcut,
            displayText: title,
            isTextElement: true
        )
    }

    private static func makeHintItem(_ target: TargetSnapshot) -> ActionItem? {
        guard !target.hint.isEmpty else {
            return nil
        }
        return ActionItem(
            target: target,
            title: target.hint.uppercased(),
            description: target.label,
            breadcrumb: [],
            source: .hint,
            frame: target.frame,
            shortcut: nil,
            displayText: target.label,
            isTextElement: target.isTextElement
        )
    }

    private static func deduplicate(_ items: [ActionItem]) -> [ActionItem] {
        let proximityThreshold: CGFloat = 100
        var groups: [DedupeKey: [ActionItem]] = [:]
        var result: [ActionItem] = []

        for item in items {
            let key = DedupeKey(
                text: (item.displayText ?? item.title).lowercased(),
                source: item.source
            )
            let duplicate = groups[key, default: []].contains { other in
                guard let itemFrame = item.frame, let otherFrame = other.frame else {
                    return item.source == .menu
                }
                return abs(itemFrame.midX - otherFrame.midX) < proximityThreshold &&
                    abs(itemFrame.midY - otherFrame.midY) < proximityThreshold
            }
            if !duplicate {
                groups[key, default: []].append(item)
                result.append(item)
            }
        }
        return result
    }
}
