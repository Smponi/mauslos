# 0004 · Ad-hoc signing instead of Developer ID (for now)

Status: Accepted, temporary — replace before 1.0 ([roadmap § Distribution](../roadmap.md#distribution-and-updates)) · Date: 2026-05-17 (`b88d639`)

## Context

There is no paid Apple Developer Program membership, so no Developer ID certificate and no notarization. The project
still wants downloadable builds from GitHub Releases and a Homebrew cask.

## Decision

`scripts/release/package-release.sh` builds Release with `CODE_SIGNING_ALLOWED=NO`, then signs ad hoc:
`codesign --force --deep --sign - mouseless.app` (opt out with `ADHOC_SIGN=0`), zips with `ditto`, writes a SHA-256.
`release.yml` runs this on `v*` tags after lint/format/build/test.

## Consequences

- **TCC breaks on every update.** An ad-hoc signature's designated requirement is its cdhash; every build is a new
  identity. The Accessibility switch can still look "on" but no longer applies. Users must remove and re-add the app
  (or `tccutil reset Accessibility com.phil.mouseless`). Documented in [troubleshooting](../user/troubleshooting.md).
- **Gatekeeper friction.** Not notarized → blocked on first launch; on current macOS the only path is System Settings
  → Privacy & Security → *Open Anyway*.
- **Hardened Runtime is not in the shipped binary**: re-signing without `--options runtime` drops it, even though the
  project sets `ENABLE_HARDENED_RUNTIME = YES`.
- No stable identity also blocks a meaningful update channel (Sparkle is *not* integrated; the release workflow only
  emits a signature text if a key and `sign_update` happen to exist).
- Version is fixed at `1.0 (1)`; the scripts inject nothing from the tag.
- Cheapest improvement short of Developer ID: a long-lived self-signed certificate gives a stable designated
  requirement (TCC survives updates) but keeps Gatekeeper friction.

## References

- [RELEASING.md](../engineering/releasing.md) · `scripts/release/package-release.sh` · `.github/workflows/release.yml`
