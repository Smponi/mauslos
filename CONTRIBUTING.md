# Contributing to Mauslos

Thanks for wanting to help. Mauslos sits in the input path of the whole Mac, so the bar is "never surprise the
user": no lost keys, no stuck mouse button, no UI text in logs. This page gets you from clone to merged pull request.

## Ways to help

- **Report a bug.** Use the bug template; include the macOS version, the release or commit you run, the app you
  were using and the keyboard layout. A dump of the app's accessibility tree often explains a missing hint
  (`swift tools/ax-dumper.swift`, see [debugging](docs/engineering/debugging.md)); it prints that app's labels, so
  review it before posting. Check [known issues](docs/engineering/known-issues.md) first.
- **Verify on real hardware.** Tests are hermetic by design, so multiple displays, ProMotion, non-US layouts and
  real apps need people. The [manual checklist](docs/roadmap.md#manual-verification-on-real-hardware) says what to try.
- **Write code or docs.** Pick an item from the [roadmap](docs/roadmap.md) or an issue labelled `good first issue`.

For anything bigger than a small fix, open or comment on an issue first, so we agree on the approach before you spend
an evening on it.

## Set up

Requirements: macOS 26+, Xcode 27 (exact CI version in [`tools/versions.env`](tools/versions.env)).

```bash
git clone https://github.com/Smponi/mauslos.git && cd mauslos
bin/install-tools               # pinned SwiftLint, SwiftFormat, shellcheck, actionlint → .tools/bin (checksummed)
open mauslos.xcodeproj        # Run (⌘R)
```

**Signing and the Accessibility grant.** Xcode builds are signed "to run locally" by default
([`Configs/Signing.xcconfig`](Configs/Signing.xcconfig)), which macOS treats as a new app after each rebuild, so it
asks for Accessibility again. To keep the grant across rebuilds, sign with your own Apple Development team:

```bash
cp Configs/Local.xcconfig.example Configs/Local.xcconfig   # git-ignored; set DEVELOPMENT_TEAM
```

If the grant gets stuck anyway: `tccutil reset Accessibility com.smponi.mauslos`, then grant again.

## Find your way

1. [ARCHITECTURE.md](ARCHITECTURE.md): the three system seams (event tap, Accessibility, synthesized mouse events),
   threading, and the invariants you must not break. Read §1–3 before touching input or accessibility code.
2. Project layout: [ARCHITECTURE.md § Project layout](ARCHITECTURE.md#15-project-layout). `mauslosTests/` mirrors
   `mauslos/`.
3. [docs/README.md](docs/README.md): every subsystem doc with a "read when" hint, plus the
   [decision records](docs/decisions/README.md) that explain why things are the way they are.
4. [AGENTS.md](AGENTS.md): the dense one-page version (module map, invariants, pitfalls). Written for coding agents,
   handy for humans.

## The gate

```bash
bin/gate                        # everything CI runs: lint, format, docs, shell, actions, tests, Release build
bin/gate lint format            # single steps
swiftformat .                   # fix formatting
xcodebuild test -scheme mauslos -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO \
  -only-testing:mauslosTests/InputRouterTests          # one test class
```

A pull request is ready when `bin/gate` is green locally. CI runs exactly the same command. The test host is inert
(no event tap, no menu bar item, private settings), so tests run while your own Mauslos keeps running.

## Rules that keep Mauslos safe

The full list with reasons is in [ARCHITECTURE.md § Invariants](ARCHITECTURE.md#14-invariants-checklist). The ones
reviews check first:

- **No Accessibility calls from the event-tap callbacks or the main actor.** All `AXUIElement` work goes through
  `AccessibilityScanner`. Live AX handles never leave it; everything else holds value snapshots.
- **Never click from a snapshot.** Re-resolve the target first and use the frame it returns.
- **Never block the tap thread or the main thread.** The keyboard decision is made from router state alone.
- **Every consumed key-down has its key-up consumed too**, so no stray letter reaches the app.
- **Coordinates are typed:** `GlobalPoint` (top-left) vs `AppKitPoint` (bottom-left); only `DisplayGeometry` converts.
- **Never log UI content.** No labels, typed text, menu paths or coordinates. Counts and durations only.

## Code style

- SwiftLint (strict) and SwiftFormat enforce most of it; the gate fails on any finding.
- The app target defaults to `@MainActor` (Swift 5 language mode with approachable concurrency): off-main code says
  `nonisolated` or is an actor.
- Files under 500 lines, functions under 60, no force unwraps, no `print` (use `logInfo` / `logDebug` …), no
  hard-coded colors, settings only through `UserDefaults.mauslos`.
- No new third-party dependencies without an issue discussing it first (today: only Sparkle, [ADR 0014](docs/decisions/0014-sparkle-updates.md)).
- Comments explain *why*, in English.

## Tests

- A bug fix comes with a regression test when it can.
- Tests are hermetic: no real focus, displays, app switches, general pasteboard or timing budgets. Inject fakes
  (`mauslosTests/TestSupport/`). Rules and the flake procedure: [testing guide](docs/engineering/testing.md).
- Tests never post global events or move the real cursor.

## Docs

Behavior or API change → update the doc that owns it in the same pull request (user-visible behavior lives in
[`docs/user/`](docs/user/README.md)). `bin/gate docs` checks every link, anchor and file path in the docs. A
significant design choice gets a short decision record in [`docs/decisions/`](docs/decisions/README.md).

## Commits and pull requests

- [Conventional Commits](https://www.conventionalcommits.org): `feat`, `fix`, `refactor`, `perf`, `test`, `docs`,
  `build`, `ci`, `chore`, `style`, with an optional scope (`fix(hint): …`).
- Small, focused commits; one topic per pull request.
- Fill in the pull request template, including how you verified the change by hand if it touches input, pointer or
  overlays.

## License

Mauslos is licensed under the [GNU General Public License, version 3 only](LICENSE) (`GPL-3.0-only`). By
contributing, you agree that your contribution is licensed under the same terms.
