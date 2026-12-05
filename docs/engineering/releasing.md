# Releasing Mouseless

> read_when: cutting a release, changing packaging/signing, the release workflow, Homebrew, or release notes.

**Reality check (2026-11-01):** releases are ad-hoc signed, not notarized, have no auto-update and always report
version `1.0 (1)`. That is a deliberate interim state ([ADR 0004](../decisions/0004-ad-hoc-signing.md)); the path to a
proper 1.0 is [roadmap § Distribution](../roadmap.md#distribution-and-updates). The tag `v1.0.0` exists (`cfce568`, May
2026) but is far behind `master`; tag `0.9.x` / `1.0.0-rc.N` until the roadmap's "1.0 — must ship" items land.

## Pre-release checklist

- [ ] Release-relevant work merged to `master`.
- [ ] `bin/gate` green locally and the `CI` workflow green on the release commit (lint, format, docs, scripts,
      workflows, Debug tests, Release build — [AGENTS.md § CI reality](../../AGENTS.md#ci-reality)).
- [ ] Recent `Sanitizers` run (TSan/ASan) green, or start one via *Run workflow*.
- [ ] Docs updated for every behavior change.
- [ ] Release notes exist: `landing/src/data/releases/vX.Y.Z.md` (the workflow fails without it).

## Version

`MARKETING_VERSION = 1.0` and `CURRENT_PROJECT_VERSION = 1` are fixed in `mouseless.xcodeproj/project.pbxproj`; the
release scripts do **not** inject the tag. Either bump both in the project before tagging, or accept that the artifact
says `1.0 (1)`. Automatic injection from the tag is on the [roadmap](../roadmap.md#distribution-and-updates).

```bash
grep -n "MARKETING_VERSION\|CURRENT_PROJECT_VERSION" mouseless.xcodeproj/project.pbxproj
```

## Release notes

Source of truth: `landing/src/data/releases/vX.Y.Z.md` (frontmatter: `version`, `date`, `title`, `type`, `summary`,
`highlights`; body: Added / Improved / Fixed, then Distribution). `scripts/release/extract-release-notes.sh vX.Y.Z`
turns it into GitHub release notes, and the landing site renders the same file at `/changelog/vX.Y.Z/`
(format: [`landing/README.md`](../../landing/README.md) § Editing content).

## Automated GitHub release

Pushing a `v*` tag runs `.github/workflows/release.yml` on the `xcode-27` runner image:

```bash
git tag -a vX.Y.Z -m "Release vX.Y.Z"
git push origin vX.Y.Z
```

1. Pinned Xcode (`bin/select-xcode`), pinned tools (`bin/install-tools`), then `bin/gate` — the same gate as CI.
2. Extract release notes.
3. `scripts/release/package-release.sh vX.Y.Z`: Release build with `CODE_SIGNING_ALLOWED=NO`, then
   `codesign --force --deep --sign -` (ad hoc), `ditto` zip `Mouseless-X.Y.Z.zip` + `.sha256`.
4. `scripts/release/homebrew-cask.sh` generates a cask stanza and appends it to the notes.
5. *Optional, inert today:* if the secret `SPARKLE_PRIVATE_KEY_BASE64` is set **and** Sparkle's `sign_update` is on the
   runner, an EdDSA signature is appended to the notes as text. There is no Sparkle framework in the app and no
   appcast, so nothing consumes it.
6. Publish the GitHub release with the zip and checksum.

Manual packaging uses the same script:

```bash
scripts/release/package-release.sh vX.Y.Z                       # build + ad-hoc sign + zip
APP_PATH=/path/to/mouseless.app scripts/release/package-release.sh vX.Y.Z   # package an existing build
ADHOC_SIGN=0 scripts/release/package-release.sh vX.Y.Z           # skip signing entirely
```

## What users experience with this artifact

- **Gatekeeper:** first launch is blocked. Since macOS 15 the Finder "right-click → Open" bypass is gone; users must
  go to System Settings → Privacy & Security → **Open Anyway**. Put this in the release notes.
- **Translocation:** launched from Downloads, the app runs from a random path; the setup guide warns. Tell users to
  move it to `/Applications` first.
- **TCC after updates:** every build has a new ad-hoc identity (designated requirement = cdhash). After updating,
  Accessibility looks enabled but does not apply; users must remove and re-add Mouseless or run
  `tccutil reset Accessibility com.phil.mouseless`. Put this in every release note until Developer ID signing lands.
- **Hardened Runtime** is not present in the shipped binary (ad-hoc re-sign without `--options runtime`).

## Homebrew

```bash
scripts/release/homebrew-cask.sh X.Y.Z build/release/Mouseless-X.Y.Z.zip \
  https://github.com/<owner>/mouseless/releases/download/vX.Y.Z/Mouseless-X.Y.Z.zip
```

Writes a cask file (4th argument, default `build/release/mouseless.rb`, `app "mouseless.app"`; override with
`APP_BUNDLE_NAME`) and prints the zip's `sha256`. A personal tap works;
`homebrew/cask` effectively requires a notarized artifact.

## Future: Developer ID, notarization, Sparkle

Needs Apple Developer Program membership. Outline: sign with Developer ID + Hardened Runtime + timestamp (no
`--deep`), `notarytool` + `stapler`, verify with `spctl -a -vv` and `codesign --verify --strict`, inject version from
the tag, integrate Sparkle 2 (SPM, `SUFeedURL`, `SUPublicEDKey`, appcast via `generate_appcast`), decide bundle id and
product name **before** the first Sparkle build. Sparkle keys: `SPARKLE_PRIVATE_KEY_FILE` (see `~/.profile`); key
backup location is noted in `CLAUDE.md`.

## Post-release smoke test (manual, on a clean user account)

- [ ] Download via Safari (quarantine), move to `/Applications`, *Open Anyway* works.
- [ ] Setup guide: grant Accessibility → Mouseless starts within ~2 s, no relaunch.
- [ ] Hint, Grid, Action, Scroll activate with default bindings; practice step completes.
- [ ] Typing `€`/`@`/accents with the left ⌥ is unaffected under the default right-⌥ activation; tapping right ⌥
  shows hints.
- [ ] Hint and Grid drags complete and cancel in a native and an Electron app without a stuck button.
- [ ] An active drag releases on pause, sleep/wake, Accessibility revoke and quit.
- [ ] Fresh profile: VIM is off and its toggle shows the experimental warning; opt in, check Insert/Normal, opt out.
- [ ] Update from the previous release: note whether the Accessibility grant had to be re-added (expected today).
