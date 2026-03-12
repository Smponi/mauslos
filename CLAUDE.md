# CLAUDE.md

This file provides guidance to Claude Code when working with this repository.

Start: say hi + 1 motivating line.
Work style: telegraph; noun-phrases ok; drop grammar; min tokens.

## What This Is

**Mouseless** — native macOS keyboard-driven input tool. Replaces mouse with hint labels, grid overlay, action palette, scroll targeting, and VIM-style navigation. Built with AppKit + SwiftUI; requires macOS 26+ (Liquid Glass APIs).

## Build / Test / Lint

```bash
# Build
xcodebuild build -scheme mouseless -destination 'platform=macOS'

# Test
xcodebuild test -scheme mouseless -destination 'platform=macOS'

# Lint (strict — CI will fail on warnings)
swiftlint lint --strict

# Format check (dry run)
swiftformat . --lint

# Format fix
swiftformat .

# Single test
xcodebuild test -scheme mouseless -only-testing:mouselessTests/SomeTestClass/testMethod
```

CI gate order: lint → format → build → test. Runner: `macos-26`.

- Before handoff: run full gate (lint/typecheck/tests/docs).
- Keep it observable (logs, panes, tails).
- Release: read `docs/RELEASING.md` (or find best checklist if missing).
- Reminder: check `~/.profile` for missing env keys (e.g. `SPARKLE_PRIVATE_KEY_FILE`); Sparkle keys live in `an encrypted offline backup`.

## Architecture

### Event Flow

```
Keyboard Input
  → CGEventTap (EventTapManager)
    → VIM Controller (if enabled: normal/insert/pending state machine)
      → Mode Dispatch → HintMode / GridMode / ActionMode / ScrollMode
        → MouseController (synthesizes CGEvents: click/move/scroll)
          → System
```

### Module Map

| Module | Key Files | Role |
|--------|-----------|------|
| **Core** | `Core/EventTapManager.swift` | Global keyboard intercept; mode dispatch; delegates for all modes |
| | `Core/MouseController.swift` | CGEvent synthesis (click, move, scroll, drag) |
| | `Core/MouseAction.swift` | Actions, keybindings, `UserSettings` (`@Observable`) |
| | `Core/Logger.swift` | OSLog wrapper — categories: `eventTap`, `hintMode`, `gridMode`, `mouse`, `accessibility`, `settings`, `scrollMode` |
| | `Core/Protocols/` | DI protocols: `MouseControlling`, `SettingsProviding`, `*ModeControlling` |
| **HintMode** | `HintMode/ConcurrentAccessibilityScanner.swift` | Batch AXUIElement scanning; viewport clipping; max 300 elements |
| | `HintMode/HintModeDelegate.swift` | Mode controller + delegate |
| | `HintMode/HintOverlayWindow.swift` | Renders hint labels |
| | `HintMode/HintCacheManager.swift` | Pre-scans on app switch; invalidates on UI change |
| **GridMode** | `GridMode/GridModeController.swift` | Two-key grid navigation (col A-; → row Q-/) |
| | `GridMode/GridOverlayView.swift` | Liquid Glass cells with rainbow tints |
| **ActionMode** | `ActionMode/ActionModeController.swift` | Command palette (menu bar + AX actions) |
| | `ActionMode/ActionScanner.swift` | Scans menu bar items + accessibility actions |
| **ScrollMode** | `ScrollMode/ScrollModeController.swift` | Scroll area detection + event routing |
| | `ScrollMode/ScrollAreaScanner.swift` | Multi-layer detection (Electron/web apps) |
| | `ScrollMode/ScrollHighlightOverlay.swift` | Scroll area selection highlight UI |
| **VIM** | `VIM/VIMModeController.swift` | Normal/Insert state machine + leader keys |
| | `VIM/VIMTypes.swift` | `VIMState`, `VIMAction`, `LeaderAction`, `VIMModeConfig` types |
| | `VIM/VIMIndicatorWindow.swift` | On-screen mode indicator |
| **UI** | `UI/SettingsView.swift` | SwiftUI settings (tabs: General/Controls/Grid/VIM) |
| **App** | `App/LaunchAtLoginManager.swift` | Launch-at-login via `SMAppService` |
| | `App/Notifications.swift` | Notification name constants for settings changes |
| | `App/SettingsWindowManager.swift` | Settings window lifecycle (open/focus) |
| **Shared** | `Shared/AXElementRef.swift` | CF reference-counting wrapper for `AXUIElement` — prevents double-free when structs are copied |
| **Debug** | `Debug/AccessibilityTreeDumper.swift` | Dumps full AX tree of frontmost app; useful when debugging scanner issues |

### Patterns

- **DI**: All modes use protocol-based injection for testability.
- **Delegates**: Modes call back to `EventTapManager` via delegate protocols (e.g. `hintModeDidSelectElement(at:)`).
- **State**: `AppMode` enum — `inactive`, `command`, `hint`, `grid`, `action`, `scroll`.
- **VIM states**: Insert (default) → ESC → Normal → `f/g/c/s` → Hint/Grid/Action/Scroll.

## Key Files

Quick orientation for new agents:

- `mouselessApp.swift` — `@main` SwiftUI entry point
- `AppDelegate.swift` — lifecycle, menu bar, event tap startup
- `Core/EventTapManager.swift` — the central hub; read this first
- `Core/MouseAction.swift` — all actions + `UserSettings`
- `Core/Protocols/` — DI protocol definitions
- `.swiftlint.yml` — lint rules (100+ opt-in; strict mode)
- `.swiftformat` — format config (4-space, 120 char, sorted imports)
- `.github/workflows/ci.yml` — CI pipeline

## Agent Protocol

- Need upstream file: stage in `/tmp/`, then cherry-pick; never overwrite tracked.
- Bugs: add regression test when it fits.
- Keep files <~500 LOC; split/refactor as needed.
- Commits: Conventional Commits (`feat|fix|refactor|build|ci|chore|docs|style|perf|test`).
- Subagents: read `docs/subagent.md`.
- Editor: `code <path>`.
- CI: `gh run list/view` (rerun/fix til green).
- Prefer end-to-end verify; if blocked, say what's missing.
- New deps: quick health check (recent releases/commits, adoption).
- Web: search early; quote exact errors; prefer 2024–2025 sources;
- Style: telegraph. Drop filler/grammar. Min tokens (global AGENTS + replies).

## Docs

- Start: run docs list (`docs:list` script, or `bin/docs-list` here if present; ignore if not installed); open docs before coding.
- Follow links until domain makes sense; honor `Read when` hints.
- Keep notes short; update docs when behavior/API changes (no ship w/o docs).
- Add `read_when` hints on cross-cutting docs.
- Model preference: latest only. OK: Anthropic Opus 4.5 / Sonnet 4.5 (Sonnet 3.5 = old; avoid), OpenAI GPT-5.2, xAI Grok-4.1 Fast, Google Gemini 3 Flash.

## Git

- Safe by default: `git status/diff/log`. Push only when user asks.
- `git checkout` ok for PR review / explicit request.
- Branch changes require user consent.
- Commit helper on PATH: `committer` (bash). Prefer it; if repo has `./scripts/committer`, use that.
- Don't delete/rename unexpected stuff; stop + ask.
- Avoid manual `git stash`; if Git auto-stashes during pull/rebase, that's fine (hint, not hard guardrail).
- If user types a command ("pull and push"), that's consent for that command.
- No amend unless asked.
- Big review: `git --no-pager diff --color=never`.
- Multi-agent: check `git status/diff` before edits; ship small commits.

## Swift Conventions

- **Indent**: 4 spaces (no tabs).
- **Line width**: 120 chars max.
- **No `print()`**: custom lint rule warns; use `logInfo`/`logDebug`/`logWarn`/`logError` from `Core/Logger.swift`.
- **No hardcoded colors**: custom lint rule; use semantic colors.
- **OSLog categories**: `eventTap`, `hintMode`, `gridMode`, `mouse`, `accessibility`, `settings`, `scrollMode`. Debug logging opt-in via Settings.
- **Force unwrap**: forbidden (SwiftLint enforces `force_unwrapping`).
- **Imports**: alpha-sorted (SwiftFormat auto-sorts).
- **Self**: omit (`self` removal enabled).
- **Concurrency**: Swift 6 strict concurrency; keep `@Sendable` / actor isolation correct.
- **Metrics**: file <500 LOC (warn 500, error 1000); function body <60 lines; cyclomatic complexity <15.
- **Liquid Glass**: macOS 26+ only — `GlassEffectContainer`, `.glassEffect()`.

## Permissions

- **App Sandbox**: OFF — required for AXUIElement cross-process IPC (otherwise `AXErrorCannotComplete -25211`).
- **Accessibility**: must be granted in System Settings; checked on launch via `AccessibilityManager.checkAccess()`.
- **Secure Input**: system limitation — event tap cannot intercept when secure input is active (e.g. password fields).
- **LSUIElement**: `true` — menu bar app, no Dock icon.

## Language/Stack Notes

- Swift: use workspace helper/daemon; validate `swift build` + tests; keep concurrency attrs right.
- TypeScript: use repo PM; run `docs:list`; keep files small; follow existing patterns.

## Landing Site

Separate site in `landing/`. Astro 5 + React 19 + Tailwind 4 + Framer Motion.

```bash
cd landing
pnpm install
pnpm dev        # dev server
pnpm build      # static build → dist/
pnpm preview    # preview built site
```

## Critical Thinking

- Fix root cause (not band-aid).
- Unsure: read more code; if still stuck, ask w/ short options.
- Conflicts: call out; pick safer path.
- Unrecognized changes: assume other agent; keep going; focus your changes. If it causes issues, stop + ask user.
- Leave breadcrumb notes in thread.

### xcodegen

- Generates Xcode projects from YAML specs; run `xcodegen --help`.

### frontend_aesthetics

Avoid "AI slop" UI. Be opinionated + distinctive.

Do:
- Typography: pick a real font; avoid Inter/Roboto/Arial/system defaults.
- Theme: commit to a palette; use CSS vars; bold accents > timid gradients.
- Motion: 1-2 high-impact moments (staggered reveal beats random micro-anim).
- Background: add depth (gradients/patterns), not flat default.

Avoid: purple-on-white cliches, generic component grids, predictable layouts.
