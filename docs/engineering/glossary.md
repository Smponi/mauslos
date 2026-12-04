# Glossary

> read_when: a term in code or docs is unclear.

| Term | Meaning | Code |
|---|---|---|
| **Activation modifiers** | 1–3 of ⌥ ⌘ ⌃ ⇧ plus a side (either/left/right; default right ⌥). Entry rule exact by default (`superset` = expert policy); in-layer rule tolerates ⇧. [ADR 0008](../decisions/0008-activation-model.md) | `ActivationModifierSet`, `ActivationMatchPolicy`, `UserSettings.activationModifiers` |
| **Click echo** | After a Grid left click, `Space` within the system double-click interval clicks again at the same spot (click state 2, then 3); anything else ends it. | `InputRouter.clickEcho`, `EventTapManager+ClickEcho`, `ClickEchoFeedback` |
| **Command mode / command layer** | `AppMode.command`: opened by the entry rule, kept by the in-layer rule; bound key-downs trigger `MouseAction`s and are paired with their key-ups. | `EventTapManager.updateCommandLayer`, `consumedKeyDowns` |
| **Activation tap** | Activation keys pressed and released alone within `activationTapThreshold` → hints on/off. | `ActivationGestureDetector` |
| **Special mode** | Hint, Grid, Action or Scroll — owns key routing until it exits. | `EventTapManager.isSpecialMode` |
| **Routing decision** | `continueRouting` / `consume` / `passThrough` returned by each routing stage. | `EventTapManager.EventRoutingDecision` |
| **Hint** | Short label (1–3 chars from `hintCharacters`) on a target; typing it selects the target. | `HintableElement.hint`, `HintMatcher` |
| **Target** | A UI element Mouseless can act on, as a **value**: PID, role, optional identifier/label, frame, hint, kind. | `TargetSnapshot` |
| **Snapshot** | Result of one scan: targets + metrics + `isComplete`. Sendable values only, never live AX handles. | `ScanSnapshot` |
| **Scan request** | Immutable description of one scan: PID, bundle id, desktop frames, scope, limits, generation, deadline. | `ScanRequest`, `ScanRequestFactory` |
| **Scope** | What a scan looks for: `.hints`, `.actions(includeMenuBar:includeSystemMenu:)`, `.scrollAreas`. | `AccessibilityScanScope` |
| **Attribute plan** | The exact AX attribute list for one operation's batch read. | `AXAttributePlan` |
| **Transport** | Protocol behind which every AX call sits; system vs. fixture implementation. | `AccessibilityTransport`, `SystemAccessibilityTransport` |
| **AX executor** | The serial dispatch queue `com.phil.mouseless.accessibility` that backs the scanner and observer actors. | `AccessibilityRuntime` |
| **Generation** | Monotonic counter; a result may commit only if its generation is still current. | `LatestScanCoordinator`, `MouselessRuntime`, `PermissionFlow` (poll) |
| **Latest wins** | Starting a new scan cancels the previous one and revokes its commit right. | `LatestScanCoordinator` |
| **Validation** | Just-in-time re-resolution of a target before an effect; returns the fresh frame or `.staleTarget`. | `TargetOperation.validate`, `AccessibilityScanner+TargetResolution` |
| **Stale target** | Target that moved, vanished, changed identity or was replaced since the snapshot. | `TargetOperationResult.staleTarget` |
| **Registered target** | Exact AX node the scanner keeps (≤ 4 sessions) so validation can compare identity, not just metadata. | `AccessibilityScanner.registeredTargets` |
| **Preparation** | Idle pre-scan of the frontmost app so Hint activation can refresh known candidates instead of discovering. | `HintPreparationController` |
| **Prepared scan / ticket** | Opaque, value-only handle to one preparation (≤ 30 s eligibility). Never authorizes a click. | `PreparedHintScan` |
| **Epoch** | Lock-protected counter that observer callbacks advance to revoke preparation/interaction commit rights synchronously. | `HintPreparationEpoch` |
| **Invalidation** | Event that makes a preparation obsolete (AX notification, app switch, mouse/scroll, passed key-down, display change, sleep). Coalesced per burst (`PreparationActivity`). | `HintPreparationController.invalidate` |
| **Streaming** | Action Mode receiving cumulative snapshots while the scan runs. | `AccessibilityScanStream`, `scanUpdates` |
| **Interaction session** | The one active synthesized drag (down → dragged* → up). | `InteractionSession` |
| **Drag pick** | Hint/Grid (Drag): first selection = source, second = target; nothing pressed while picking. | `DragPick`, `EventTapManager+Drag.swift` |
| **Drag gesture** | Hardware-like drag played on its own display clock: hover, press, lift, eased path, dwell, release. | `DragGesturePlayer`, `DragGesturePolicy` |
| **Cleanup** | Idempotent release of an active drag (exactly one mouse-up) on any terminal path. | `InteractionSession.cleanup(reason:)` |
| **Runtime** | Everything that exists only while Mouseless is enabled: tap, modes, timers, observers, presentation. | `MouselessRuntime` |
| **Quiesce** | Synchronous stop phase: disable tap, cancel producers, deactivate modes, release drag, hide UI. | `MouselessRuntime.stop`, `EventTapManager.quiesce` |
| **Drain** | Async stop phase: await every task captured during quiesce (incl. AX observer teardown). | `drain()` on runtime/controllers |
| **Presentation** | Runtime-owned UI that is not a mode: debug overlay, VIM indicator. | `MouselessRuntimePresentation` |
| **Permission stage** | `needsAccessibility` / `starting` / `ready` / `eventTapUnavailable`. | `PermissionFlow`, `PermissionStage` |
| **Secure Input** | macOS state in which no event tap receives keystrokes (password fields, `EnableSecureEventInput`). | — |
| **Secure focus** | VIM-only cached answer to "is the focused element a secure text field?" — unknown counts as secure. | `SecureFocusMonitor`, `SecureFocusStateStore` |
| **Click config** | Per-mode key → (button, single/double/triple, modifiers) mapping that overrides the plain click. | `ModeClickConfig`, `ClickActionConfig` |
| **Desktop union** | Bounding rect of all displays (AppKit or AX variant). | `ScreenGeometry.desktopFrame`, `accessibilityDesktopFrame` |
| **Translocation** | Gatekeeper running a quarantined app from a random read-only path; breaks persistent TCC grants. | `AccessibilityManager.isRunningFromAppTranslocation` |
| **TCC** | Transparency, Consent and Control — macOS privacy permission database (Accessibility, Input Monitoring). | `tccutil` |
| **Paket NN** | Work package of the 1.0 plan. | `docs/release-1.0/NN-*.md` |
| **COR-01 etc.** | Finding IDs from audits (COR = correctness, MOV = movement, UI, WIN, HYG, ARC …). | `docs/reviews/` |
