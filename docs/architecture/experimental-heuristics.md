# Experimental click heuristics

> read_when: changing detection for poorly exposed Electron/Chromium controls, DOM-class patterns, or spatial
> deduplication

Some applications expose interactive visuals without standard AX roles or actions. The “Experimental Heuristics”
setting broadens click-target detection. It is opt-in because semantic false positives are possible.

## Detection

Standard detection always runs first:

- known clickable role; or
- action intersecting the scanner's clickable action set.

With heuristics enabled, `AccessibilityScanner+Traversal.swift` additionally accepts:

1. a 16–400 point wide, 16–60 point high focusable `AXGroup` or `AXImage`; or
2. a node whose batch-provided DOM class contains an interactive pattern such as `button`, `click`, `link`, `tab`,
   `toggle`, or `menu-item`.

Geometry, focusability, DOM classes, and label candidates come from the same internal batch snapshot. The heuristic
does not make additional frontmost-app calls and does not leak live AX handles.

## Labels and deduplication

The transport selects the first non-empty value from description, title, and value. Text roles can expose value text
as presentation metadata, but scanner instrumentation never logs it.

Post-processing:

- prefers labelled targets when two candidates overlap;
- spatially deduplicates centers within a 15-point Manhattan distance;
- orders by visible area;
- assigns stable-length hints from the configured alphabet.

These are behavior policies, not evidence that the underlying node is truly clickable. The action path still
re-resolves and validates PID, identity, and frame immediately before use.

## Freshness

Action Mode scans fresh on every activation. Hint Mode may start from an idle preparation, but every retained
candidate is re-read and hit-tested before labels appear ([preparation](hint-preparation-and-action-streaming.md)), so
experimental candidates are never presented from an unrefreshed snapshot. Action-time resolution still validates current semantic identity and frame before use.

## Evaluation

For each pattern change:

1. add a transport-fixture regression for the exact AX shape;
2. compare result count and false positives with heuristics off/on;
3. inspect real-app first-useful and total scan metrics;
4. verify action-time resolution fails closed after navigation/layout changes;
5. avoid logging raw labels, DOM classes, identifiers, or coordinates.

Do not add per-mode copies or parallel subtree scanners. Shared scanner tests must keep Hint, Action, and Scroll
behavior coherent.

## Relevant files

| File | Responsibility |
|------|----------------|
| `Accessibility/AccessibilityScanner+Traversal.swift` | standard and heuristic candidacy, dedupe |
| `Accessibility/SystemAccessibilityTransport.swift` | batch value extraction |
| `Accessibility/AccessibilityScanModels.swift` | immutable configuration and target values |
| `Settings/UserSettings.swift` | persisted opt-in setting |
