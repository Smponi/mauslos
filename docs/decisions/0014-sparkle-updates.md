# 0014 · Updates via Sparkle from GitHub Releases

Status: Accepted · Date: 2026-12-06 · Amends [0004](0004-ad-hoc-signing.md) (update channel) · Signing parts superseded by [0015](0015-developer-id-notarization.md)

## Context

Mauslos had no update channel: users had to notice a new GitHub release, download it and replace the app by hand,
and every build reported `1.0 (1)`. A menu bar app that people forget is running needs updates that find them. Until
1.0 the project also promised "no networking code, no third-party dependencies".

## Decision

- **Sparkle 2** (Swift package, exact version pinned in `mauslos.xcodeproj`, same version as the release tools in
  `tools/versions.env`) is the one third-party dependency. No own networking code: Sparkle does the check, download,
  verification and install.
- **Feed:** the `appcast.xml` asset of the latest GitHub release
  (`https://github.com/Smponi/mauslos/releases/latest/download/appcast.xml`, `Configs/Updates.xcconfig` →
  `SUFeedURL`). No web server, no landing-site dependency. One item per appcast is enough: Sparkle only needs the
  newest version. Pre-releases are not "latest", so they never reach installed copies.
- **Trust:** every archive is EdDSA-signed (`sign_update`); the app ships the public key (`SPARKLE_PUBLIC_ED_KEY` →
  `SUPublicEDKey`). The private key lives in the maintainer's keychain, its offline backup and the GitHub secret
  `SPARKLE_PRIVATE_KEY_BASE64`, never in the repo. The release fails without the secret, and
  `scripts/release/sparkle-appcast.sh` refuses to publish when the app's public key does not belong to the signing
  key (an update no installed copy would accept).
- **Key exposure:** the secret lives only in the GitHub environment `release` (required reviewer, `v*` tags only);
  the gate and packaging run in a separate job without secrets; actions are pinned to commit SHAs; releases are
  immutable and carry a build-provenance attestation ([releasing § Release security](../engineering/releasing.md#release-security)).
- **Versions:** `CFBundleShortVersionString` = tag, `CFBundleVersion` = commit count of the tag
  (`scripts/release/package-release.sh`), so it only grows; Sparkle compares the build number.
- **Builds without a key do not update:** `SparkleAppUpdater` is created only by `AppDelegate` (never in the inert
  test host) and only when `SUFeedURL` and `SUPublicEDKey` are set. Local builds and forks with an empty key contact
  no server; the menu item and the Settings section are hidden.
- **User control:** Sparkle asks on the second launch whether to check automatically (daily); Settings → General
  shows the switch and "Check Now…"; the menu bar menu offers "Check for Updates…". System profiling stays off.

## Consequences

- The privacy statement changes from "no networking code" to "one update check against GitHub, if allowed": the
  request carries the app and Sparkle version (User-Agent) and the IP address; nothing else.
- Until Developer ID signing lands ([0004](0004-ad-hoc-signing.md)) an installed update is a new ad-hoc identity, so
  the Accessibility grant still has to be re-added after each update. Sparkle makes the update easy, not seamless.
- The ad-hoc `codesign --deep` re-sign also re-signs the embedded `Sparkle.framework`; with Developer ID this must
  become per-component signing without `--deep`.
- Losing the private key means installed copies can never verify another update: keep the backup.
- CI resolves the Swift package from GitHub; `Package.resolved` is tracked.

## References

- [Sparkle documentation](https://sparkle-project.org/documentation/), EdDSA keys and `sign_update`
- [Releasing guide](../engineering/releasing.md), `scripts/release/sparkle-appcast.sh`, `App/SparkleAppUpdater.swift`
