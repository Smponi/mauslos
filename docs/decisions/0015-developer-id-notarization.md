# 0015 · Developer ID signing and notarization

Status: Accepted · Date: 2026-12-17 · Supersedes [0004](0004-ad-hoc-signing.md)

## Context

Ad-hoc builds ([0004](0004-ad-hoc-signing.md)) had no stable identity: every update lost the Accessibility grant, and
Gatekeeper blocked the first launch. Both hit a permission app at its weakest point. An Apple Developer Program
membership now exists, so 1.0.0 can be the first public release and the first one with a lasting identity.

## Decision

- **Developer ID Application, team `B8Q6RF7J4S`.** The designated requirement becomes bundle id + team, which every
  later build satisfies, so the Accessibility grant survives updates. `scripts/release/sign-release.sh` pins the team
  and refuses any other.
- **Signed inside out, never `--deep`:** Sparkle's XPC services, `Autoupdate`, `Updater.app`, `Sparkle.framework`, then
  the app; each with Hardened Runtime and a secure timestamp. Afterwards every Mach-O in the bundle is checked for team,
  runtime flag and timestamp.
- **Notarized and stapled before anything else happens to the zip.** Checksum, cask, appcast signature and attestation
  are computed from the final, stapled archive.
- **Secrets only in the approved job.** `build` compiles and packages an unsigned app without secrets; `publish` (GitHub
  environment `release`) holds the certificate, the notary API key and the Sparkle key. The certificate lives in a
  throwaway keychain for the duration of one script.
- **Universal binary.** Packaging uses the generic macOS destination and checks for both slices; the concrete one built
  Apple silicon only, although macOS 26 also runs on some Intel Macs.
- **Release candidates** (`vX.Y.Z-rc.N`) take the same path and are published as pre-releases.
- **Homebrew through an own tap** (`smponi/tap`). `homebrew/cask` applies notability criteria a new project does not meet.

## Consequences

- No **Open Anyway**, no re-granting after updates. The team must not change: that would be a new identity for every
  installed copy.
- The certificate's legal name is visible in every copy (`codesign -dvv`). That is how an individual membership works.
- A release depends on Apple's notary service. If it is down or rejects the app, nothing has been published yet and the
  job can be re-run.
- The certificate expires on 2028-01-15. Timestamped releases stay valid; new ones need a renewed certificate.
- Local builds are unaffected: ad hoc by default, or a personal team in `Configs/Local.xcconfig`.

## References

- [Releasing guide](../engineering/releasing.md), `scripts/release/sign-release.sh`, `.github/workflows/release.yml`
- [Sparkle: code signing](https://sparkle-project.org/documentation/sandboxing/#code-signing)
