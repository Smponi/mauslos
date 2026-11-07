# Documentation index

> read_when: you don't know which doc to open. Every Markdown file in the repo (outside `landing/`) is listed here.

**Status:** **current** = maintained, must match code (checked by `bin/check-doc-refs` for paths) ·
**plan** = describes intended work · **historical** = snapshot of a past state, not maintained.
Language: evergreen docs are English; reviews and the 1.0 work packages are German by design.

## Start here

| Doc | What | Status |
|---|---|---|
| [../README.md](../README.md) | product, install reality, defaults, known issues | current |
| [../ARCHITECTURE.md](../ARCHITECTURE.md) | how it works and why: diagrams, threading, routing, AX, lifecycle, invariants | current |
| [../AGENTS.md](../AGENTS.md) | build/test facts, module map, invariants, pitfalls (agents and humans) | current |
| [../CLAUDE.md](../CLAUDE.md) | owner's working preferences + imports AGENTS.md | current |
| [user/](user/README.md) | user guide: quick start, modes, troubleshooting, privacy | current |

## Engineering guides — `docs/engineering/`

| Doc | Read when | Status |
|---|---|---|
| [testing.md](engineering/testing.md) | writing/running tests, the gate, CI, hermeticity, flakes, opt-in suites | current |
| [debugging.md](engineering/debugging.md) | logs, signposts, debug overlay, AX dumper, resetting state | current |
| [coordinate-systems.md](engineering/coordinate-systems.md) | anything mixing AX/CG and AppKit geometry, multi-display | current |
| [pointer-motion.md](engineering/pointer-motion.md) | keyboard pointer speed/acceleration, motion clock, scroll ticks, click timing, measurements | current |
| [input-pipeline.md](engineering/input-pipeline.md) | tap thread, router, effects, races, typing-latency measurement | current |
| [settings-performance.md](engineering/settings-performance.md) | Settings window / menu bar popover build times, `SettingsStore`, measurement | current |
| [glossary.md](engineering/glossary.md) | a term is unclear | current |
| [known-issues.md](engineering/known-issues.md) | triage, planning; maps issues → packages | current |

## Decisions — `docs/decisions/`

[Index](decisions/README.md): 0001 sandbox off · 0002 event tap on main (superseded) · 0003 AX actor + custom executor ·
0004 ad-hoc signing · 0005 VIM default-off · 0006 AppKit hint overlay · 0007 settings persistence ·
0008 activation model · 0009 pointer geometry and motion · 0010 CI gate and test hermeticity · 0011 event-tap thread. Status: current.

## Subsystem contracts

| Doc | Read when | Status |
|---|---|---|
| [accessibility-scanning.md](accessibility-scanning.md) | AX traversal, cancellation, target resolution, scan metrics, Instruments protocol | current |
| [accessibility-attribute-profiles.md](accessibility-attribute-profiles.md) | changing which AX attributes an operation reads | current |
| [ax-visible-traversal.md](ax-visible-traversal.md) | `AXVisibleChildren` handling; includes 2026-09-06 measurements | current |
| [hint-preparation-and-action-streaming.md](hint-preparation-and-action-streaming.md) | Hint activation, idle preparation, target authority, Action streaming | current |
| [hint-rendering.md](hint-rendering.md) | Hint/Action overlay drawing; measurements | current |
| [../mouseless/ActionMode/ActionMode.md](../mouseless/ActionMode/ActionMode.md) | Action Mode flow, keyboard, native text input | current |
| [action-search-pipeline.md](action-search-pipeline.md) | Action fuzzy search, ranking, query generations | current |
| [scroll-mode.md](scroll-mode.md) | Scroll Mode detection, validation, keys, sign convention | current |
| [grid-layout-cache.md](grid-layout-cache.md) | Grid geometry cache | current |
| [multi-monitor.md](multi-monitor.md) | overlays and displays (summary; details in coordinate-systems.md) | current |
| [runtime-lifecycle.md](runtime-lifecycle.md) | enable/disable, quiesce/drain, VIM opt-in reconciliation | current |
| [interaction-lifecycle.md](interaction-lifecycle.md) | drag state, cleanup matrix | current |
| [permissions.md](permissions.md) | TCC, setup guide stages, Secure Input, troubleshooting for devs | current |
| [electron-accessibility.md](electron-accessibility.md) | Electron/Chromium targets, `AXManualAccessibility`/`AXEnhancedUserInterface` | current |
| [experimental-heuristics.md](experimental-heuristics.md) | opt-in click heuristics for poorly labelled web UIs | current |
| [secure-focus-monitoring.md](secure-focus-monitoring.md) | VIM secure-field detection | current |
| [vim-mode.md](vim-mode.md) | VIM policy, state machine, leader keys | current (feature experimental) |
| [app-icon.md](app-icon.md) | placeholder app icon, menu bar symbols | current |
| [RELEASING.md](RELEASING.md) | cutting a release, packaging, what is and isn't automated | current |

## Plans

| Doc | What | Status |
|---|---|---|
| [release-1.0/](release-1.0/README.md) | 1.0 work packages 01–11 with acceptance criteria (German) | plan; 04 merged |
| [scanning-future-strategy.md](scanning-future-strategy.md) | option ladder for AX scanning beyond today | plan |

## Reviews — `docs/reviews/`

[Index with dates, commits and status](reviews/README.md). The 2026-10-31 senior review is the current assessment;
older audits are historical.

## Archive — `docs/archive/` (historical)

| Doc | Superseded by |
|---|---|
| [IMPLEMENTATION.de.md](archive/IMPLEMENTATION.de.md) | ARCHITECTURE.md (root `IMPLEMENTATION.md` is a stub kept for the Xcode project) |
| [OPTIMIZATION_PLAN.md](archive/OPTIMIZATION_PLAN.md) | accessibility-scanning.md, known-issues.md |
| [action-mode-performance.md](archive/action-mode-performance.md) | hint-preparation-and-action-streaming.md, action-search-pipeline.md |
| [axuielement-memory-issue.md](archive/axuielement-memory-issue.md) | ADR 0003 |

## Maintaining docs

- Behavior or API change → update the doc that owns it in the same commit; new cross-cutting doc → `read_when` line
  + row here.
- Run `bin/check-doc-refs` (part of `bin/gate`). It checks relative links, anchors, repo paths and Swift file names in all
  current docs; `--all` includes historical folders.
- Prefer symbol names over line numbers (lines rot). Line numbers only as evidence in reviews/packages.
- Don't edit historical docs except for a banner pointing to the current truth.
