# Releasing Mouseless

Read when: cutting a release, changing unsigned packaging, updating Sparkle, Homebrew, or landing-page changelog behavior.

## Pre-Release Checklist

- [ ] All PRs for the release merged to `master`
- [ ] `swiftlint lint --strict` — zero warnings
- [ ] `swiftformat . --lint` — no formatting diffs
- [ ] `xcodebuild build -scheme mouseless -destination 'platform=macOS'` — clean build
- [ ] `xcodebuild test -scheme mouseless -destination 'platform=macOS'` — all tests pass
- [ ] Docs updated: any changed behavior/API has corresponding doc update
- [ ] `ARCHITECTURE.md` module map still accurate
- [ ] Changelog entry exists: `landing/src/data/releases/vX.Y.Z.md`

## Version Bump

Version is set in the Xcode project. Update `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `project.pbxproj`, or via Xcode target settings:

```bash
# Check current version
grep MARKETING_VERSION mouseless.xcodeproj/project.pbxproj

# Or edit in Xcode: Target → General → Identity → Version / Build
```

Use [Semantic Versioning](https://semver.org/): `MAJOR.MINOR.PATCH`.

## Changelog

The landing-page changelog is the release-note source of truth.

1. Add `landing/src/data/releases/vX.Y.Z.md`.
2. Keep frontmatter complete: `version`, `date`, `title`, `type`, `summary`, `highlights`.
3. Put user-facing notes first (`Added`, `Improved`, `Fixed`).
4. Put packaging details last (`Distribution`) when relevant.

The release workflow uses the same Markdown file for GitHub Release notes:

```bash
scripts/release/extract-release-notes.sh v1.2.3
```

## Automated GitHub Release

Pushing a tag starts `.github/workflows/release.yml`:

```bash
git tag -a v1.2.3 -m "Release v1.2.3"
git push origin v1.2.3
```

The default workflow does not require an Apple Developer account.

The workflow:

1. Runs SwiftLint, SwiftFormat, build, and tests.
2. Extracts notes from `landing/src/data/releases/vX.Y.Z.md`.
3. Builds a Release app with `CODE_SIGNING_ALLOWED=NO`.
4. Applies an ad-hoc local code signature with `codesign --sign -`.
5. Publishes `Mouseless-X.Y.Z.zip` and `.sha256`.
6. Generates a Homebrew Cask file and appends it to the GitHub Release notes.
7. Adds Sparkle update signature output when Sparkle key + `sign_update` are available.

Manual packaging uses the same script:

```bash
scripts/release/package-release.sh v1.2.3
```

This creates an ad-hoc signed, non-notarized artifact. No Apple ID, Apple Developer Program, certificate, or app-specific password is required.

Users may need to open the app once via Finder → right-click → Open. That is expected for non-notarized macOS apps.

To package an already-built app:

```bash
APP_PATH="/path/to/mouseless.app" scripts/release/package-release.sh v1.2.3
```

To skip even ad-hoc signing:

```bash
ADHOC_SIGN=0 scripts/release/package-release.sh v1.2.3
```

## Optional Developer ID Release

Developer ID signing and notarization are intentionally out of the default path. Add them later only if the project needs a smoother first-launch experience for non-technical users.

That upgrade requires:

- Apple Developer Program membership
- Developer ID Application certificate
- Notarization credentials or App Store Connect API key
- Stapling after notarization

Optional Sparkle secret:

- `SPARKLE_PRIVATE_KEY_BASE64` — base64-encoded Ed25519 private key

## Homebrew

Mouseless ships as a Homebrew Cask. The workflow generates `mouseless.rb` from the release artifact:

```bash
scripts/release/homebrew-cask.sh \
  1.2.3 \
  build/release/Mouseless-1.2.3.zip \
  https://github.com/philipp/mouseless/releases/download/v1.2.3/Mouseless-1.2.3.zip
```

Output includes:

- `sha256` for the zip artifact
- a complete Cask stanza
- `app "mouseless.app"` by default

Override the app bundle name if the product name changes:

```bash
APP_BUNDLE_NAME="Mouseless.app" scripts/release/homebrew-cask.sh ...
```

## Sparkle Appcast

Mouseless uses [Sparkle](https://sparkle-project.org/) for auto-updates.

**Key required:**
- `SPARKLE_PRIVATE_KEY_FILE` — path to the Ed25519 private key.
- Key location: `an encrypted offline backup`
- Check `~/.profile` for the env var.

Sparkle does not require an Apple Developer account. It signs updates with its own Ed25519 key so the app can verify that future downloads are legitimate Mouseless updates.

For non-notarized builds, Sparkle can still protect update integrity. It does not remove the first-launch Gatekeeper friction.

**Manual steps for Sparkle metadata:**

1. Build the release zip.
2. Sign the update with `sign_update`:
   ```bash
   # From Sparkle distribution tools
   sign_update /path/to/Mouseless.zip --ed-key-file "$SPARKLE_PRIVATE_KEY_FILE"
   ```
3. Update `appcast.xml` with the new version entry (signature, URL, version, min OS).
4. Upload the artifact and updated appcast to the distribution server/CDN.

Prefer the automated workflow when possible. It attaches Sparkle signature output to the GitHub Release notes when CI can access both the key and `sign_update`.

## Post-Release Smoke Test

- [ ] Download the released artifact on a clean machine (or VM).
- [ ] Grant Accessibility + Input Monitoring permissions.
- [ ] Verify hint mode, grid mode, action mode, scroll mode all activate.
- [ ] On a clean profile, verify experimental VIM defaults off and its warning/toggle clearly state V2 risk.
- [ ] Opt in manually, verify VIM state transitions, then disable and confirm focus/workspace resources quiesce.
- [ ] Verify Hint and Grid drag complete/cancel in native and Electron apps without a stuck mouse button.
- [ ] Verify an active drag releases on disable, sleep/wake, Accessibility revoke, and quit.
- [ ] Verify Sparkle update check finds the new version from the previous release.
