# Releasing Mauslos

> read_when: cutting a release, changing packaging/signing, the release workflow, Homebrew, or release notes.

**State (2026-12-17):** pushing a `v*` tag builds, signs (Developer ID), notarizes and publishes an immutable GitHub
release after one approval ([ADR 0015](../decisions/0015-developer-id-notarization.md)), updates installed copies
through Sparkle ([ADR 0014](../decisions/0014-sparkle-updates.md)) and updates the Homebrew tap.

## Pre-release checklist

- [ ] Release-relevant work merged to `master`.
- [ ] `bin/gate` green locally and the `CI` workflow green on the release commit (lint, format, docs, scripts,
      workflows, Debug tests, Release build — [AGENTS.md § CI reality](../../AGENTS.md#ci-reality)).
- [ ] Recent `Sanitizers` run (TSan/ASan) green, or start one via *Run workflow*.
- [ ] Docs updated for every behavior change.
- [ ] Release notes exist: `landing/src/data/releases/vX.Y.Z.md` (the workflow fails without it); the date there and in
      `CHANGELOG.md` is the release day.
- [ ] First release, or packaging/signing changed: rehearse with a [release candidate](#release-candidate) first.

## Version

The tag is the version: `scripts/release/package-release.sh vX.Y.Z` builds with `MARKETING_VERSION=X.Y.Z` and
`CURRENT_PROJECT_VERSION=$(git rev-list --count HEAD)` (override with `BUILD_NUMBER`), then checks the built
`CFBundleShortVersionString`. The build number must only grow (Sparkle compares it), so never tag an older commit after
a newer one, and never the same commit twice. The project itself stays at `1.0 (1)` for local builds. The release workflow checks out full history
(`fetch-depth: 0`) for the count.

## Secrets

| Environment | Secret | What it is |
|---|---|---|
| `release` | `DEVELOPER_ID_P12_BASE64`, `DEVELOPER_ID_P12_PASSWORD` | Developer ID Application certificate + private key (team `B8Q6RF7J4S`) |
| `release` | `NOTARY_KEY_P8_BASE64`, `NOTARY_KEY_ID`, `NOTARY_ISSUER_ID` | App Store Connect team API key, role Developer |
| `release` | `SPARKLE_PRIVATE_KEY_BASE64` | EdDSA key that signs updates |
| `homebrew` | `HOMEBREW_TAP_DEPLOY_KEY` | SSH deploy key with write access to `Smponi/homebrew-tap` only |

Files go up as `base64 -i <file> | gh secret set <NAME> --env <environment>`, values with `gh secret set <NAME> --env
<environment>` and its prompt. Keep an encrypted backup of the certificate and the Sparkle key.

- **Certificate** (expires 2028-01-15): renew as Developer ID Application for the *same team*, export certificate and
  key as `.p12`, replace both secrets. Another team would cost every user the Accessibility grant.
- **Notary key:** App Store Connect → Users and Access → Integrations → Team Keys. Lost or leaked: revoke it, create a
  new one; nothing shipped depends on it.

### Sparkle keys

The EdDSA key pair signs every update ([ADR 0014](../decisions/0014-sparkle-updates.md)). Lose the private key and
installed copies can no longer verify updates the normal way.

```bash
bin/install-tools sparkle                       # pinned sign_update + generate_keys → .tools/bin
.tools/bin/generate_keys                        # creates the pair in the login keychain, prints the public key
.tools/bin/generate_keys -x sparkle_private_key # export the private key (keep offline backup, then delete the file)
base64 -i sparkle_private_key | pbcopy          # → GitHub secret SPARKLE_PRIVATE_KEY_BASE64
```

Put the printed public key into `SPARKLE_RELEASE_PUBLIC_ED_KEY` in `Configs/Updates.xcconfig` and commit it (public by
design). Packaging refuses a build without it (`REQUIRE_UPDATE_KEY=0` only for local test packages), and
`scripts/release/sparkle-appcast.sh` refuses a signing key that does not match it.

## Release notes

Source of truth: `landing/src/data/releases/vX.Y.Z.md` (frontmatter: `version`, `date`, `title`, `type`, `summary`,
`highlights`; body: Added / Improved / Fixed, then Distribution). `scripts/release/extract-release-notes.sh vX.Y.Z`
turns it into GitHub release notes, and the landing site renders the same file at `/changelog/vX.Y.Z/`
(format: [`landing/README.md`](../../landing/README.md) § Editing content). The workflow appends the Homebrew command and
how to verify the download; keep the GitHub account name out of the file, the site's privacy check rejects it.

## Automated GitHub release

Pushing a `v*` tag runs `.github/workflows/release.yml` on the `xcode-27` runner image:

```bash
git tag -a vX.Y.Z -m "Release vX.Y.Z"
git push origin vX.Y.Z
```

Job `build` (read-only token, no secrets):

1. Pinned Xcode (`bin/select-xcode`), pinned tools (`bin/install-tools`), then `bin/gate` — the same gate as CI.
2. Extract release notes.
3. `scripts/release/package-release.sh vX.Y.Z`: universal Release build with `CODE_SIGNING_ALLOWED=NO`, zipped as
   `Mauslos-X.Y.Z-unsigned.zip` and handed to the next job as a run artifact.

Job `publish` (environment `release`: waits for your approval in the Actions tab):

4. Verifies the checksum and fails if a release for the tag already exists (releases are immutable).
5. `scripts/release/sign-release.sh`: imports the certificate into a throwaway keychain, signs inside out with Hardened
   Runtime and timestamp, checks every binary, notarizes, staples, writes `Mauslos-X.Y.Z.zip` + `.sha256`.
6. `scripts/release/homebrew-cask.sh` writes the cask for exactly this zip.
7. `bin/install-tools sparkle`, then `scripts/release/sparkle-appcast.sh`: checks the app's `SUPublicEDKey` against
   the signing key, signs the zip, writes `appcast.xml`.
8. `actions/attest-build-provenance` attests zip and appcast (public repositories only).
9. Creates the GitHub release once with zip, checksum, cask and `appcast.xml`. Installed copies read
   `releases/latest/download/appcast.xml`; a pre-release is invisible to them.

Job `homebrew` (environment `homebrew`): commits the released cask to the tap. Without its deploy key it only warns.
Skipped for release candidates.

A failed `publish` can be re-run (*Re-run failed jobs*) as long as no release exists; `homebrew` can always be re-run. A broken tag is not moved or
reused: fix on `master` and tag the next patch version.

### Release candidate

`vX.Y.Z-rc.1` runs the whole path and publishes a pre-release, with the notes of `vX.Y.Z` unless it has its own file.
Installed, it is also the test for updates: it must update itself to `vX.Y.Z` and keep the Accessibility grant. The
final tag needs at least one commit more than the candidate, otherwise Sparkle sees the same build number.

## Release security

Sparkle trusts only archives signed with the EdDSA key whose public half ships in the app, so a swapped download or
appcast is rejected. The remaining risk is someone who can run a workflow with the private key. Repository settings
(owner, once; the agent sessions here cannot set them):

- [ ] **Environment `release`** (Settings → Environments): required reviewer = maintainer; deployment branches and
      tags = *Selected*, tag rule `v*`; leave *Prevent self-review* off with a single maintainer. Store the signing
      secrets **only** as environment secrets here, never at repository level.
- [ ] **Environment `homebrew`**: tag rule `v*`, no reviewer, only `HOMEBREW_TAP_DEPLOY_KEY`.
- [ ] **Tag ruleset** for `v*` (Settings → Rules): restrict creation to the maintainer, block update and deletion.
- [ ] **Branch ruleset** for `master`: require the `CI` checks, block force pushes; workflow changes then pass CI and
      review like code.
- [ ] **Immutable releases** (Settings → General → Releases): assets and tag of a published release cannot change.
- [ ] **Private vulnerability reporting** (Settings → Security): the README links to it.
- [ ] Account: 2FA with a passkey or security key; Actions → General: *Require approval for all outside
      collaborators*, default `GITHUB_TOKEN` read-only.

In the workflows: every action is pinned to a commit SHA (Dependabot updates SHA and version comment together),
checkouts keep no credentials, and only `publish` gets `contents: write`. Verify a download:

```bash
gh attestation verify Mauslos-X.Y.Z.zip --repo <owner>/<repo>
```

Strongest option, not used: sign locally (key never in GitHub) and upload `appcast.xml` by hand. With the protected
environment the key is reachable only from an approved run of a protected tag.

## Trying it locally

```bash
scripts/release/package-release.sh v0.0.1       # unsigned universal build
SIGN_IDENTITY=- NOTARIZE=0 scripts/release/sign-release.sh \
  build/release/Mauslos-0.0.1-unsigned.zip build/release/Mauslos-0.0.1.zip   # signing order and checks, no keys
```

With the certificate in your login keychain and `xcrun notarytool store-credentials mauslos-notary` done once,
`NOTARY_PROFILE=mauslos-notary scripts/release/sign-release.sh …` runs the real thing.

## Homebrew

Users install with `brew install --cask smponi/tap/mauslos`; the full name makes Homebrew trust just this cask. The tap
is the public repository `Smponi/homebrew-tap` with `Casks/mauslos.rb`, written by the release. Set up once:

1. Create the public repository `homebrew-tap` with an initial commit.
2. `ssh-keygen -t ed25519 -N '' -C mauslos-release -f tap_key`, add `tap_key.pub` there as a deploy key *with write
   access*.
3. `gh secret set HOMEBREW_TAP_DEPLOY_KEY --env homebrew < tap_key` in this repository, then delete both files.

`auto_updates true` leaves updating to Sparkle. The official `homebrew/cask` applies notability criteria
([Acceptable Casks](https://docs.brew.sh/Acceptable-Casks)); the cask can move there once the project meets them.

## Post-release smoke test (manual, on a clean user account)

- [ ] Download via Safari (quarantine), move to `/Applications`: opens with only the "downloaded from the internet"
  question; `spctl -a -t exec -vv /Applications/Mauslos.app` says `source=Notarized Developer ID`.
- [ ] `gh release verify vX.Y.Z` and `gh attestation verify` pass.
- [ ] `brew install --cask smponi/tap/mauslos` on a Mac without Mauslos.
- [ ] Setup guide: grant Accessibility → Mauslos starts within ~2 s, no relaunch.
- [ ] Hint, Grid, Action, Scroll activate with default bindings; practice step completes.
- [ ] Typing `€`/`@`/accents with the left ⌥ is unaffected under the default right-⌥ activation; tapping right ⌥
  shows hints.
- [ ] Hint and Grid drags complete and cancel in a native and an Electron app without a stuck button.
- [ ] An active drag releases on pause, sleep/wake, Accessibility revoke and quit.
- [ ] Fresh profile: VIM is off and its toggle shows the experimental warning; opt in, check Insert/Normal, opt out.
- [ ] `https://github.com/Smponi/mauslos/releases/latest/download/appcast.xml` serves the new version.
- [ ] Update from the previous release via *Check for Updates…*: installs, relaunches, keeps the Accessibility
  grant.
