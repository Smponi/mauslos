# Releasing Mouseless

## Pre-Release Checklist

- [ ] All PRs for the release merged to `master`
- [ ] `swiftlint lint --strict` — zero warnings
- [ ] `swiftformat . --lint` — no formatting diffs
- [ ] `xcodebuild build -scheme mouseless -destination 'platform=macOS'` — clean build
- [ ] `xcodebuild test -scheme mouseless -destination 'platform=macOS'` — all tests pass
- [ ] Docs updated: any changed behavior/API has corresponding doc update
- [ ] `ARCHITECTURE.md` module map still accurate

## Version Bump

Version is set in the Xcode project. Update `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `project.pbxproj`, or via Xcode target settings:

```bash
# Check current version
grep MARKETING_VERSION mouseless.xcodeproj/project.pbxproj

# Or edit in Xcode: Target → General → Identity → Version / Build
```

Use [Semantic Versioning](https://semver.org/): `MAJOR.MINOR.PATCH`.

## Sparkle Appcast

Mouseless uses [Sparkle](https://sparkle-project.org/) for auto-updates.

**Key required:**
- `SPARKLE_PRIVATE_KEY_FILE` — path to the Ed25519 private key.
- Key location: `an encrypted offline backup`
- Check `~/.profile` for the env var.

**Steps:**

1. Archive the app in Xcode (Product → Archive).
2. Export a notarized `.dmg` or `.zip`.
3. Sign the update with `sign_update`:
   ```bash
   # From Sparkle distribution tools
   sign_update /path/to/Mouseless.dmg --ed-key-file "$SPARKLE_PRIVATE_KEY_FILE"
   ```
4. Update `appcast.xml` with the new version entry (signature, URL, version, min OS).
5. Upload the artifact and updated appcast to the distribution server/CDN.

## GitHub Release

```bash
# Tag the release
git tag -a v1.x.x -m "Release v1.x.x"
git push origin v1.x.x

# Create release via gh
gh release create v1.x.x \
  --title "Mouseless v1.x.x" \
  --notes "$(cat CHANGELOG.md | head -50)" \
  Mouseless.dmg
```

## Post-Release Smoke Test

- [ ] Download the released artifact on a clean machine (or VM).
- [ ] Grant Accessibility + Input Monitoring permissions.
- [ ] Verify hint mode, grid mode, action mode, scroll mode all activate.
- [ ] Verify VIM mode state transitions.
- [ ] Verify Sparkle update check finds the new version from the previous release.
