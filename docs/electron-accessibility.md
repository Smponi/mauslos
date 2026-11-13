# Electron Accessibility

> read_when: debugging missing Electron targets, changing browser accessibility activation, web traversal depth, or
> experimental click/scroll heuristics

Electron/Chromium applications expose deeper and less consistent macOS Accessibility trees than many native apps.
They still use the same PID-bound scanner, executor, request model, and value result as every other target.

## Browser Accessibility activation

When Electron support is enabled, `SystemAccessibilityTransport` sets:

- `AXManualAccessibility = true`;
- `AXEnhancedUserInterface = true`.

The operation runs on the confined Accessibility executor and is attempted once per captured PID plus bundle
identifier. The scanner does not re-read the frontmost app and does not keep the resulting application element.

These attributes ask compatible browser runtimes to expose richer Accessibility state. Unsupported apps can ignore
them.

**Risk (Paket 07):** the setting defaults to **on**, both attributes are set for *every* frontmost app on its first
scan (not only Chromium), and they are never reset — not on mode exit, not on disable, not on quit.
`AXEnhancedUserInterface` is what VoiceOver sets; Chromium-based apps can use noticeably more CPU in that mode, and
window managers (Rectangle and similar) and window animations can behave differently. `AXManualAccessibility` alone is
the Electron-documented switch. Planned: set `AXEnhancedUserInterface` only where `AXManualAccessibility` is
unsupported, reset afterwards, and measure target-app CPU before/after. `HintMode/KnownElectronApps.swift` exists but
is not referenced anywhere.

## Deep wrapper trees

Chromium content commonly contains many `AXGroup` and `AXGenericElement` wrappers around an `AXWebArea`.
The common traversal:

1. walks native chrome with normal configured depth;
2. resets effective depth when entering `AXWebArea`;
3. does not charge web-only wrapper groups against content depth;
4. continues to count native structural groups normally;
5. prefers non-empty `AXVisibleChildren` and preserves frameless descendants.

This policy is inside `AccessibilityScanner+Traversal.swift` and applies consistently to Hint, Action, and Scroll
scopes.

## Chromium fast paths

`ChromiumRuntime` marks an app as Chromium-based when its `Contents/Frameworks` holds the Electron, CEF or a
Chrome-family browser framework (one cached directory listing per bundle on the MainActor, no AX call). The flag
travels as `RunningApplicationSnapshot.isChromiumBased` → `AccessibilityScanConfiguration.isChromiumBased`. Below an
`AXWebArea` of such an app the scanner skips work Chromium cannot answer usefully:

1. **No action lookup for `AXStaticText`** (Hint/Action). Chromium reports `AXPress` only on the element that owns
   the click handler or has a clickable role; descendants get the "click ancestor" verb and no action, and a text node
   is always a descendant. This removes the second IPC call for every visible text node.
2. **No action lookup in Scroll scope.** Chromium's AX action list is press, increment, decrement and show-menu; the
   page-scroll actions the scanner looks for never appear. Scroll roles, scrollbars and the size heuristic still apply.
3. **No descent into clipped-away subtrees.** Chromium reports clipped bounds: a node scrolled fully out of a clipping
   ancestor keeps exactly one point in the clipped dimension. A node with `0 < width ≤ 1` or `0 < height ≤ 1` is
   neither a target nor traversed. A size of exactly zero never prunes — it is a wrapper without its own box whose
   positioned children can be visible.

The web area itself, native chrome around it, and every non-Chromium app (Safari/WebKit included) keep the generic
rules. Basis: Chromium source (`ax_platform_node_cocoa.mm` action list, `AXNodeData::IsClickable`,
`AXTree::RelativeToTreeBoundsInternal`), read 2026-11-13; fixture coverage in `ChromiumFastPathTests`.
**Not yet measured on a real app** — no latency or call-count claim until the harness below has run against named
Electron app versions. Known limit of rule 3: a real one-point-thin web container with visible overflowing children
would lose them.

## Incomplete semantics

Some web applications expose visual controls as `AXStaticText`, `AXImage`, or generic groups without press actions.
When “Experimental Heuristics” is enabled, the scanner may accept:

- button-sized focusable groups/images;
- DOM classes containing known interactive patterns.

The setting is opt-in because false positives are possible. Labels are selected from batch snapshot values, but raw
labels, DOM classes, coordinates, and identifiers are never logged.

Scroll scope additionally recognizes large groups/generic elements with many children and falls back to the
`AXWebArea` when no specific scroll target exists.

## Measurement

Do not use a compatibility or latency claim without a named app version and representative state. Run:

```bash
TEST_RUNNER_MOUSELESS_AX_PERF_PID=<electron-pid> xcodebuild test -scheme mouseless -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO \
  -only-testing:mouselessTests/AccessibilityRealWorkloadHarnessTests/testExplicitPIDRealWorkload
```

Then record Points of Interest and Time Profiler as described in
[Accessibility scanning](accessibility-scanning.md). The provisional Electron target is p95 <400 ms; it is not yet a
measured success claim.

For manual tree diagnosis, `tools/ax-dumper.swift` can inspect an explicitly focused app. Its output can contain
sensitive UI text; keep it local, do not attach it to public logs, and remove it after diagnosis.

## Troubleshooting

| Symptom | Check |
|---------|-------|
| Zero targets | Accessibility permission, setting enabled, activation attempt, target PID |
| Only native title-bar controls | Whether an `AXWebArea` exists and browser state has warmed |
| Many missing clicks | Press actions, focusable state, and opt-in heuristic metrics |
| Wrong/deep targets | visible-child order, web-wrapper depth, result cap |
| Stale action after navigation | generation discard and just-in-time target resolution |

## References

- [Electron Accessibility](https://www.electronjs.org/docs/latest/tutorial/accessibility)
- [Chromium Accessibility](https://www.chromium.org/developers/design-documents/accessibility/)
- [Mouseless Accessibility scanning](accessibility-scanning.md)
