import ApplicationServices
import Cocoa

// MARK: - ConcurrentAccessibilityScanner + Tree

extension ConcurrentAccessibilityScanner {
    struct RecursionContext {
        let depth: Int
        let maxDepth: Int
        let skipWebAreas: Bool
        let isWebContent: Bool
        let screenFrame: CGRect
        let visibleRect: CGRect
        let clipRect: CGRect?
        let frame: CGRect
    }

    func scanTree(root: AXUIElement, bundleID: String? = nil, screenFrame: CGRect) async -> [HintableElement] {
        var results: [HintableElement] = []
        let maxDepth = settings.hintScanningDepth

        // Optimization: Find AXWebArea elements and scan them with reset depth
        // This skips Electron/Chromium wrapper layers (~10 levels) and starts fresh at web content
        // Fast path for known Electron apps: search only 5 levels first
        let isKnownElectron = KnownElectronApps.isKnown(bundleID)
        let initialSearchDepth = isKnownElectron ? 5 : 15
        var webAreas = findWebAreas(in: root, maxSearchDepth: initialSearchDepth)

        // Fallback for known Electron apps if fast path didn't find WebArea
        if webAreas.isEmpty && isKnownElectron {
            webAreas = findWebAreas(in: root, maxSearchDepth: 15)
        }

        if !webAreas.isEmpty {
            // Scan web areas with reset depth (they contain the actual clickable content)
            for webArea in webAreas {
                scanRecursively(
                    element: webArea,
                    into: &results,
                    depth: 0,
                    maxDepth: maxDepth,
                    isWebContent: true,
                    screenFrame: screenFrame
                )
            }
            // Also scan non-web parts of the window (toolbars, etc.) but shallow
            scanRecursively(
                element: root,
                into: &results,
                depth: 0,
                maxDepth: min(maxDepth, 10),
                skipWebAreas: true,
                screenFrame: screenFrame
            )
        } else {
            // Normal app - scan from root (no container-depth-skip)
            scanRecursively(element: root, into: &results, depth: 0, maxDepth: maxDepth, screenFrame: screenFrame)
        }

        return results
    }

    /// Fast search for AXWebArea elements (Electron/Chromium web content containers)
    func findWebAreas(in element: AXUIElement, maxSearchDepth: Int, currentDepth: Int = 0) -> [AXUIElement] {
        guard currentDepth < maxSearchDepth else {
            return []
        }

        var roleRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRole, &roleRef)
        let role = roleRef as? String ?? ""

        // Found a web area - return it (don't recurse into it here)
        if role == "AXWebArea" {
            return [element]
        }

        // Recurse into children
        var childrenRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXChildren, &childrenRef)
        guard let children = childrenRef as? [AXUIElement] else {
            return []
        }

        var webAreas: [AXUIElement] = []
        for child in children {
            webAreas.append(contentsOf: findWebAreas(
                in: child,
                maxSearchDepth: maxSearchDepth,
                currentDepth: currentDepth + 1
            ))
        }
        return webAreas
    }

    /// Core recursive scanner — uses AXUIElementCopyMultipleAttributeValues to batch
    /// 6 attributes into 1 Mach IPC roundtrip instead of 6+ sequential calls.
    /// Each AXUIElementCopyAttributeValue is ~0.3-1ms IPC. For 1000 nodes × 6 calls = ~3-6s.
    /// Batched: 1000 nodes × 1 call = ~0.3-1s.
    ///
    /// `clipRect` narrows as we recurse into scroll containers. Children outside the
    /// current clip rect are skipped entirely — this avoids fetching attributes for
    /// hundreds of off-viewport rows in Xcode's file navigator, outline views, etc.
    func scanRecursively(
        element: AXUIElement,
        into results: inout [HintableElement],
        depth: Int,
        maxDepth: Int,
        skipWebAreas: Bool = false,
        isWebContent: Bool = false,
        screenFrame: CGRect,
        clipRect: CGRect? = nil
    ) {
        guard results.count < maxElements else {
            return
        }
        guard depth < maxDepth else {
            return
        }

        let visibleRect = clipRect ?? screenFrame

        guard let values = fetchElementSnapshot(element) else {
            return
        }

        guard let role = values[0] as? String else {
            return
        }
        guard shouldScan(role: role, skipWebAreas: skipWebAreas),
              values[4] as? Bool != true,
              let frame = extractFrame(position: values[2], size: values[3]),
              frame.width > 2,
              frame.height > 2,
              frame.intersects(visibleRect)
        else {
            return
        }

        let subrole = values[1] as? String ?? ""
        appendHintableElementIfNeeded(element: element, role: role, subrole: subrole, frame: frame, into: &results)
        recurseChildrenIfNeeded(
            values[5] as? [AXUIElement] ?? [],
            role: role,
            into: &results,
            context: RecursionContext(
                depth: depth,
                maxDepth: maxDepth,
                skipWebAreas: skipWebAreas,
                isWebContent: isWebContent,
                screenFrame: screenFrame,
                visibleRect: visibleRect,
                clipRect: clipRect,
                frame: frame
            )
        )
    }

    func fetchElementSnapshot(_ element: AXUIElement) -> NSArray? {
        var rawValues: CFArray?
        AXUIElementCopyMultipleAttributeValues(
            element,
            [
                kAXRoleAttribute,
                kAXSubroleAttribute,
                kAXPositionAttribute,
                kAXSizeAttribute,
                "AXHidden",
                kAXChildrenAttribute,
            ] as CFArray,
            AXCopyMultipleAttributeOptions(rawValue: 0),
            &rawValues
        )
        guard let rawValues, (rawValues as NSArray).count == 6 else {
            return nil
        }
        return rawValues as NSArray
    }

    func shouldScan(role: String, skipWebAreas: Bool) -> Bool {
        !ignoreRoles.contains(role) && !(skipWebAreas && role == "AXWebArea")
    }

    func extractFrame(position: Any, size: Any) -> CGRect? {
        let posObj = position as AnyObject
        let sizeObj = size as AnyObject

        guard CFGetTypeID(posObj) == AXValueGetTypeID(),
              CFGetTypeID(sizeObj) == AXValueGetTypeID()
        else {
            return nil
        }

        var posVal = CGPoint.zero
        var sizeVal = CGSize.zero
        // swiftlint:disable:next force_cast
        AXValueGetValue(posObj as! AXValue, .cgPoint, &posVal)
        // swiftlint:disable:next force_cast
        AXValueGetValue(sizeObj as! AXValue, .cgSize, &sizeVal)
        return CGRect(origin: posVal, size: sizeVal)
    }

    func appendHintableElementIfNeeded(
        element: AXUIElement,
        role: String,
        subrole: String,
        frame: CGRect,
        into results: inout [HintableElement]
    ) {
        let isClickable = isElementClickable(element: element, role: role, subrole: subrole) ||
            isElementClickableByHeuristics(element: element, role: role, frame: frame)

        guard isClickable, role != "AXWindow", role != "AXScrollArea" else {
            return
        }

        let description = getEnhancedDescription(element: element, role: role)
        let isText = textRoles.contains(role) || (description?.count ?? 0) >= 2

        results.append(HintableElement(
            elementRef: AXElementRef(element),
            frame: frame,
            hint: "",
            description: description,
            displayText: description,
            isTextElement: isText,
            role: role
        ))
    }

    func recurseChildrenIfNeeded(
        _ children: [AXUIElement],
        role: String,
        into results: inout [HintableElement],
        context: RecursionContext
    ) {
        guard !stopRecursionRoles.contains(role), !children.isEmpty else {
            return
        }
        let isContainerRole = context.isWebContent && (role == "AXGroup" || role == "AXGenericElement")
        let nextDepth = isContainerRole ? context.depth : context.depth + 1
        let childClipRect: CGRect? =
            if scrollContainerRoles.contains(role) {
                context.visibleRect.intersection(context.frame)
            } else {
                context.clipRect
            }

        let limit = min(children.count, maxChildrenPerNode)
        for i in 0..<limit {
            guard results.count < maxElements else {
                break
            }
            scanRecursively(
                element: children[i],
                into: &results,
                depth: nextDepth,
                maxDepth: context.maxDepth,
                skipWebAreas: context.skipWebAreas,
                isWebContent: context.isWebContent,
                screenFrame: context.screenFrame,
                clipRect: childClipRect
            )
        }
    }
}
