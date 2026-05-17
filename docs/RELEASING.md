# Releasing Mouseless

Read when: cutting a release, changing signing/notarization, updating Sparkle, Homebrew, or landing-page changelog behavior.

## Pre-Release Checklist

- [ ] All PRs for the release merged to `master`
- [ ] `swiftlint lint --strict` — zero warnings
- [ ] `swiftformat . --lint` — no formatting diffs
- [ ] `xcodebuild build -scheme mouseless -destination 'platform=macOS'` — clean build
- [ ] `xcodebuild test -scheme mouseless -destination 'platform=macOS'` — all tests pass
- [ ] Docs updated: any changed behavior/API has corresponding doc update
- [ ] `ARCHITECTURE.md` module map still accurate
- [ ] Changelog entry exists: `landing/src/content/releases/vX.Y.Z.md`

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

1. Add `landing/src/content/releases/vX.Y.Z.md`.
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

The workflow:

1. Runs SwiftLint, SwiftFormat, build, and tests.
2. Extracts notes from `landing/src/content/releases/vX.Y.Z.md`.
3. Archives the app with `xcodebuild archive`.
4. Notarizes and staples when Apple notarization secrets are present.
5. Publishes `Mouseless-X.Y.Z.zip` and `.sha256`.
6. Generates a Homebrew Cask file and appends it to the GitHub Release notes.
7. Adds Sparkle update signature output when Sparkle key + `sign_update` are available.

Manual packaging uses the same script:

```bash
scripts/release/package-release.sh v1.2.3
```

Required GitHub secrets for signed/notarized releases:

- `APPLE_CERTIFICATE_P12_BASE64`
- `APPLE_CERTIFICATE_PASSWORD`
- `KEYCHAIN_PASSWORD`
- `APPLE_ID`
- `APPLE_TEAM_ID`
- `APPLE_APP_SPECIFIC_PASSWORD`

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

**Manual steps:**

1. Archive the app in Xcode (Product → Archive).
2. Export a notarized `.dmg` or `.zip`.
3. Sign the update with `sign_update`:
   ```bash
   # From Sparkle distribution tools
   sign_update /path/to/Mouseless.dmg --ed-key-file "$SPARKLE_PRIVATE_KEY_FILE"
   ```
4. Update `appcast.xml` with the new version entry (signature, URL, version, min OS).
5. Upload the artifact and updated appcast to the distribution server/CDN.

Prefer the automated workflow when possible. It attaches Sparkle signature output to the GitHub Release notes when CI can access both the key and `sign_update`.

## Post-Release Smoke Test

- [ ] Download the released artifact on a clean machine (or VM).
- [ ] Grant Accessibility + Input Monitoring permissions.
- [ ] Verify hint mode, grid mode, action mode, scroll mode all activate.
- [ ] Verify VIM mode state transitions.
- [ ] Verify Sparkle update check finds the new version from the previous release.
