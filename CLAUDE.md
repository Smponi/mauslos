# CLAUDE.md

Guidance for Claude Code in this repository. Personal preferences first; all technical/project facts live in
`AGENTS.md` (imported below) so they exist exactly once.

## Preferences

Start: say hi + 1 motivating line.
Work style: telegraph; noun-phrases ok; drop grammar; min tokens.

- Before handoff: run full gate `bin/gate` (lint/format/docs/scripts/tests/Release build — see AGENTS.md § Build).
- Keep it observable (logs, panes, tails).
- Release: read `docs/RELEASING.md` (or find best checklist if missing).
- Reminder: check `~/.profile` for missing env keys (e.g. `SPARKLE_PRIVATE_KEY_FILE`); Sparkle keys live in
  `an encrypted offline backup`. (Sparkle is not integrated yet — keys matter once Paket 01 lands.)

### Agent protocol

- Need upstream file: stage in `/tmp/`, then cherry-pick; never overwrite tracked.
- Subagents: read the `subagent.md` guide under `docs/` if present (not in this repo today).
- Editor: `code <path>`.
- CI: `gh run list/view` (fix til green; never rerun a red check hoping for luck) — CI = `bin/gate`, see AGENTS.md § CI reality.
- Prefer end-to-end verify; if blocked, say what's missing.
- New deps: quick health check (recent releases/commits, adoption).
- Web: search early; quote exact errors; prefer 2024–2025 sources.
- Style: telegraph. Drop filler/grammar. Min tokens (global AGENTS + replies).

### Docs habits

- Start: run docs list (`docs:list` script, or `bin/docs-list` here if present; ignore if not installed); open docs
  before coding. Index: `docs/README.md`.
- Follow links until domain makes sense; honor `read_when` hints.
- Keep notes short; update docs when behavior/API changes (no ship w/o docs).
- Model preference: latest only. OK: Anthropic Opus 4.5 / Sonnet 4.5 (Sonnet 3.5 = old; avoid), OpenAI GPT-5.2,
  xAI Grok-4.1 Fast, Google Gemini 3 Flash.

### Git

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

### Critical thinking

- Fix root cause (not band-aid).
- Unsure: read more code; if still stuck, ask w/ short options.
- Conflicts: call out; pick safer path.
- Unrecognized changes: assume other agent; keep going; focus your changes. If it causes issues, stop + ask user.
- Leave breadcrumb notes in thread.

### Language/stack notes

- Swift: use workspace helper/daemon; validate build + tests; keep concurrency attrs right (project is Swift 5
  mode + default MainActor — see AGENTS.md § Toolchain).
- TypeScript: use repo PM; run `docs:list`; keep files small; follow existing patterns.
- xcodegen: generates Xcode projects from YAML specs; run `xcodegen --help`. (This repo uses a checked-in
  `mouseless.xcodeproj`, not xcodegen.)

### frontend_aesthetics

Avoid "AI slop" UI. Be opinionated + distinctive.

Do:
- Typography: pick a real font; avoid Inter/Roboto/Arial/system defaults.
- Theme: commit to a palette; use CSS vars; bold accents > timid gradients.
- Motion: 1-2 high-impact moments (staggered reveal beats random micro-anim).
- Background: add depth (gradients/patterns), not flat default.

Avoid: purple-on-white cliches, generic component grids, predictable layouts.

## Project guide

@AGENTS.md
