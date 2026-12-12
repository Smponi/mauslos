# Releasing Mauslos

> read_when: cutting a release, changing packaging/signing, the release workflow, Homebrew, or release notes.

**State (2026-12-06):** releases are ad-hoc signed and not notarized ([ADR 0004](../decisions/0004-ad-hoc-signing.md)),
carry the version from the tag and update through Sparkle ([ADR 0014](../decisions/0014-sparkle-updates.md)).
Developer ID + notarization is the open part of [roadmap § Distribution](../roadmap.md#distribution-and-updates).

## Pre-release checklist

- [ ] Release-relevant work merged to `master`.
- [ ] `bin/gate` green locally and the `CI` workflow green on the release commit (lint, format, docs, scripts,
      workflows, Debug tests, Release build — [AGENTS.md § CI reality](../../AGENTS.md#ci-reality)).
- [ ] Recent `Sanitizers` run (TSan/ASan) green, or start one via *Run workflow*.
- [ ] Docs updated for every behavior change.
- [ ] Release notes exist: `landing/src/data/releases/vX.Y.Z.md` (the workflow fails without it).

## Version

The tag is the version: `scripts/release/package-release.sh vX.Y.Z` builds with `MARKETING_VERSION=X.Y.Z` and
`CURRENT_PROJECT_VERSION=$(git rev-list --count HEAD)` (override with `BUILD_NUMBER`), then checks the built
`CFBundleShortVersionString`. The build number must only grow (Sparkle compares it), so never tag an older commit after
a newer one. The project itself stays at `1.0 (1)` for local builds. The release workflow checks out full history
(`fetch-depth: 0`) for the count.

## Sparkle keys (once per maintainer)

The EdDSA key pair signs every update ([ADR 0014](../decisions/0014-sparkle-updates.md)). Lose the private key and
installed copies can never verify another update.

```bash
bin/install-tools sparkle                       # pinned sign_update + generate_keys → .tools/bin
.tools/bin/generate_keys                        # creates the pair in the login keychain, prints the public key
.tools/bin/generate_keys -x sparkle_private_key # export the private key (keep offline backup, then delete the file)
base64 -i sparkle_private_key | pbcopy          # → GitHub secret SPARKLE_PRIVATE_KEY_BASE64
```

Put the printed public key into `SPARKLE_PUBLIC_ED_KEY` in `Configs/Updates.xcconfig` and commit it (public by
design). Packaging refuses a build without it (`REQUIRE_UPDATE_KEY=0` only for local test packages), and
`scripts/release/sparkle-appcast.sh` refuses a signing key that does not match it.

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

Job `build` (read-only token, no secrets):

1. Pinned Xcode (`bin/select-xcode`), pinned tools (`bin/install-tools`), then `bin/gate` — the same gate as CI.
2. Extract release notes.
3. `scripts/release/package-release.sh vX.Y.Z`: Release build with `CODE_SIGNING_ALLOWED=NO`, then
   `codesign --force --deep --sign -` (ad hoc), `ditto` zip `Mauslos-X.Y.Z.zip` + `.sha256`.
4. `scripts/release/homebrew-cask.sh` generates a cask stanza; everything goes to the next job as a run artifact.

Job `publish` (environment `release`: waits for your approval in the Actions tab):

5. Verifies the zip's checksum and fails if a release for the tag already exists (releases are immutable).
6. `bin/install-tools sparkle`, then `scripts/release/sparkle-appcast.sh`: checks the app's `SUPublicEDKey` against
   the environment secret `SPARKLE_PRIVATE_KEY_BASE64` (missing secret = failed release), signs the zip, writes
   `appcast.xml`.
7. `actions/attest-build-provenance` attests zip and appcast (public repositories only).
8. Creates the GitHub release once with zip, checksum, cask and `appcast.xml`. Installed copies read
   `releases/latest/download/appcast.xml`: publish as a normal release; a pre-release or draft is invisible to them.

A failed `publish` can be re-run (*Re-run failed jobs*) as long as no release exists. A broken tag is not moved or
reused: fix on `master` and tag the next patch version.

## Release security

Sparkle trusts only archives signed with the EdDSA key whose public half ships in the app, so a swapped download or
appcast is rejected. The remaining risk is someone who can run a workflow with the private key. Repository settings
(owner, once; the agent sessions here cannot set them):

- [ ] **Environment `release`** (Settings → Environments): required reviewer = maintainer; deployment branches and
      tags = *Selected*, tag rule `v*`. Store `SPARKLE_PRIVATE_KEY_BASE64` **only** as an environment secret here and
      delete any repository-level copy.
- [ ] **Tag ruleset** for `v*` (Settings → Rules): restrict creation to the maintainer, block update and deletion.
- [ ] **Branch ruleset** for `master`: require the `CI` checks, block force pushes; workflow changes then pass CI and
      review like code.
- [ ] **Immutable releases** (Settings → General → Releases): assets and tag of a published release cannot change.
- [ ] Account: 2FA with a passkey or security key; Actions → General: *Require approval for all outside
      collaborators*, default `GITHUB_TOKEN` read-only.

In the workflows: every action is pinned to a commit SHA (Dependabot updates SHA and version comment together),
checkouts keep no credentials, and only `publish` gets `contents: write`. Verify a download:

```bash
gh attestation verify Mauslos-X.Y.Z.zip --repo <owner>/<repo>
```

Strongest option, not used: sign locally (key never in GitHub) and upload `appcast.xml` by hand. With the protected
environment the key is reachable only from an approved run of a protected tag.

Manual packaging uses the same script:

```bash
scripts/release/package-release.sh vX.Y.Z                       # build + ad-hoc sign + zip
APP_PATH=/path/to/Mauslos.app scripts/release/package-release.sh vX.Y.Z   # package an existing build
ADHOC_SIGN=0 scripts/release/package-release.sh vX.Y.Z           # skip signing entirely
```

## What users experience with this artifact

- **Gatekeeper:** first launch is blocked. Since macOS 15 the Finder "right-click → Open" bypass is gone; users must
  go to System Settings → Privacy & Security → **Open Anyway**. Put this in the release notes.
- **Translocation:** launched from Downloads, the app runs from a random path; the setup guide warns. Tell users to
  move it to `/Applications` first.
- **TCC after updates:** every build has a new ad-hoc identity (designated requirement = cdhash). After updating,
  Accessibility looks enabled but does not apply; users must remove and re-add Mauslos or run
  `tccutil reset Accessibility com.smponi.mauslos`. Put this in every release note until Developer ID signing lands.
- **Hardened Runtime** is not present in the shipped binary (ad-hoc re-sign without `--options runtime`).

## Homebrew

```bash
scripts/release/homebrew-cask.sh X.Y.Z build/release/Mauslos-X.Y.Z.zip \
  https://github.com/<owner>/mauslos/releases/download/vX.Y.Z/Mauslos-X.Y.Z.zip
```

Writes a cask file (4th argument, default `build/release/mauslos.rb`, `app "Mauslos.app"`; override with
`APP_BUNDLE_NAME`) and prints the zip's `sha256`. A personal tap works;
`homebrew/cask` effectively requires a notarized artifact.

## Future: Developer ID, notarization

Needs Apple Developer Program membership. Outline: sign with Developer ID + Hardened Runtime + timestamp, per
component instead of `--deep` (Sparkle's `Autoupdate`, `Updater.app`, then the framework, then the app), `notarytool` +
`stapler`, verify with `spctl -a -vv` and `codesign --verify --strict`. Bundle id and product name are final
(`com.smponi.mauslos`, `Mauslos.app`).

## Post-release smoke test (manual, on a clean user account)

- [ ] Download via Safari (quarantine), move to `/Applications`, *Open Anyway* works.
- [ ] Setup guide: grant Accessibility → Mauslos starts within ~2 s, no relaunch.
- [ ] Hint, Grid, Action, Scroll activate with default bindings; practice step completes.
- [ ] Typing `€`/`@`/accents with the left ⌥ is unaffected under the default right-⌥ activation; tapping right ⌥
  shows hints.
- [ ] Hint and Grid drags complete and cancel in a native and an Electron app without a stuck button.
- [ ] An active drag releases on pause, sleep/wake, Accessibility revoke and quit.
- [ ] Fresh profile: VIM is off and its toggle shows the experimental warning; opt in, check Insert/Normal, opt out.
- [ ] `https://github.com/Smponi/mauslos/releases/latest/download/appcast.xml` serves the new version.
- [ ] Update from the previous release via *Check for Updates…*: installs, relaunches; note whether the Accessibility
  grant had to be re-added (expected until Developer ID).
