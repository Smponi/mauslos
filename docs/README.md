# Documentation

> read_when: you don't know which doc to open. Every Markdown file in the repo (outside `landing/`) is listed here.

All docs are English and describe the code as it is; `bin/check-doc-refs` (part of `bin/gate`) fails on any broken
link, anchor or file path. Each topic doc starts with a `read_when` line.

| Folder | For |
|---|---|
| [`user/`](user/README.md) | people using Mauslos: quick start, modes, settings, troubleshooting, privacy |
| [`architecture/`](#architecture--subsystem-contracts) | how each subsystem works and what it guarantees |
| [`engineering/`](#engineering--working-on-mauslos) | working on the code: tests, debugging, releasing, known issues |
| [`decisions/`](decisions/README.md) | architecture decision records: why things are the way they are |
| [`roadmap.md`](roadmap.md) | what is planned for 1.0 and after |

## Start here

| Doc | What |
|---|---|
| [../README.md](../README.md) | product, install, defaults, known limitations |
| [../CONTRIBUTING.md](../CONTRIBUTING.md) | set up, the gate, rules, pull requests |
| [../ARCHITECTURE.md](../ARCHITECTURE.md) | how it works and why: diagrams, threading, routing, AX, lifecycle, invariants, project layout |
| [../AGENTS.md](../AGENTS.md) | build/test facts, module map, invariants, pitfalls on one page (for coding agents; useful for humans) |
| [../CLAUDE.md](../CLAUDE.md) | Claude Code entry point; imports AGENTS.md |
| [../CHANGELOG.md](../CHANGELOG.md) | notable changes per version |
| [../CODE_OF_CONDUCT.md](../CODE_OF_CONDUCT.md) | community rules |
| [roadmap.md](roadmap.md) | 1.0 must-ship and should-ship items, after 1.0, not planned |

## User guide — `docs/user/`

[Index](user/README.md): [quick start](user/quick-start.md) · [modes](user/modes.md) · [settings](user/settings.md) ·
[troubleshooting](user/troubleshooting.md) · [privacy](user/privacy.md).

## Architecture — subsystem contracts

| Doc | Read when |
|---|---|
| [accessibility-scanning.md](architecture/accessibility-scanning.md) | AX traversal, cancellation, target resolution, scan metrics, Instruments protocol |
| [accessibility-attribute-profiles.md](architecture/accessibility-attribute-profiles.md) | changing which AX attributes an operation reads |
| [ax-visible-traversal.md](architecture/ax-visible-traversal.md) | `AXVisibleChildren` handling, with measurements |
| [electron-accessibility.md](architecture/electron-accessibility.md) | Electron/Chromium targets, `AXManualAccessibility` / `AXEnhancedUserInterface` |
| [hint-preparation-and-action-streaming.md](architecture/hint-preparation-and-action-streaming.md) | Hint activation, idle preparation, target authority, Action streaming |
| [hint-rendering.md](architecture/hint-rendering.md) | Hint/Action overlay drawing, with measurements |
| [action-mode.md](architecture/action-mode.md) | Action Mode flow, keyboard, native text input |
| [action-search-pipeline.md](architecture/action-search-pipeline.md) | Action fuzzy search, ranking, query generations |
| [grid-layout-cache.md](architecture/grid-layout-cache.md) | Grid geometry cache |
| [scroll-mode.md](architecture/scroll-mode.md) | Scroll Mode detection, validation, keys, sign convention |
| [vim-mode.md](architecture/vim-mode.md) | VIM policy, state machine, leader keys (feature experimental) |
| [secure-focus-monitoring.md](architecture/secure-focus-monitoring.md) | VIM secure-field detection |
| [experimental-heuristics.md](architecture/experimental-heuristics.md) | opt-in click heuristics for poorly labelled web UIs |
| [multi-monitor.md](architecture/multi-monitor.md) | overlays and displays (summary; details in coordinate-systems.md) |
| [interaction-lifecycle.md](architecture/interaction-lifecycle.md) | drag state, cleanup matrix |
| [runtime-lifecycle.md](architecture/runtime-lifecycle.md) | enable/disable, quiesce/drain, VIM opt-in reconciliation |
| [permissions.md](architecture/permissions.md) | TCC, setup guide stages, Secure Input, developer troubleshooting |
| [app-icon.md](architecture/app-icon.md) | placeholder app icon, menu bar symbols |
| [scanning-future-strategy.md](architecture/scanning-future-strategy.md) | options for AX scanning beyond today (plan) |

## Engineering — working on Mauslos

| Doc | Read when |
|---|---|
| [testing.md](engineering/testing.md) | writing/running tests, the gate, CI, hermeticity, flakes, opt-in suites |
| [debugging.md](engineering/debugging.md) | logs, signposts, debug overlay, AX dumper, resetting state |
| [input-pipeline.md](engineering/input-pipeline.md) | tap thread, router, effects, races, typing-latency measurement |
| [coordinate-systems.md](engineering/coordinate-systems.md) | anything mixing AX/CG and AppKit geometry, multi-display |
| [pointer-motion.md](engineering/pointer-motion.md) | pointer speed/acceleration, motion clock, scroll ticks, click timing, measurements |
| [settings-performance.md](engineering/settings-performance.md) | Settings window / menu bar menu build times, `SettingsStore`, measurement |
| [releasing.md](engineering/releasing.md) | cutting a release, packaging, what is and isn't automated |
| [known-issues.md](engineering/known-issues.md) | triage: open issues with their cause in code |
| [glossary.md](engineering/glossary.md) | a term is unclear |

## Decisions — `docs/decisions/`

[Index](decisions/README.md): 0001 sandbox off · 0002 event tap on main (superseded by 0011) · 0003 AX actor + custom
executor · 0004 ad-hoc signing (superseded by 0015) · 0005 VIM default-off · 0006 AppKit hint overlay · 0007 settings persistence ·
0008 activation model · 0009 pointer geometry and motion · 0010 CI gate and test hermeticity · 0011 event-tap thread ·
0012 settings and menu bar design · 0013 native menu bar menu ·
0014 Sparkle updates · 0015 Developer ID and notarization.

## Maintaining docs

- Behavior or API change → update the doc that owns it in the same commit; a new cross-cutting doc gets a
  `read_when` line and a row here.
- Run `bin/check-doc-refs`: it checks relative links, anchors, repo paths and Swift file names in every doc.
- Prefer symbol names over line numbers; lines rot.
- Decision records are history: don't rewrite an accepted ADR, supersede it with a new one.
