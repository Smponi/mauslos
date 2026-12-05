# Security policy

Mouseless holds the Accessibility permission and sits in the keyboard path of the whole session, so security reports
get priority over everything else.

## Reporting a vulnerability

Please **do not open a public issue.** Report privately through GitHub:
[Security → Report a vulnerability](https://github.com/Smponi/mouseless/security/advisories/new).

Include what you found, how to reproduce it, the release or commit you tested and the macOS version. You will get an
acknowledgement within a week; fixes for confirmed issues ship as soon as they are ready, and you are credited in the
release notes unless you prefer otherwise.

## Supported versions

Mouseless is pre-1.0. Only the latest release and `master` receive fixes.

## In scope

- Keystrokes, UI text or other apps' content leaking: into logs, files, the pasteboard or other processes.
- Synthesized input reaching a target the user did not choose (wrong window, wrong app, Secure Input fields).
- Ways for another process to drive Mouseless or abuse its Accessibility grant.
- A stuck modifier or mouse button that the user cannot recover from.

## Out of scope

- The permissions Mouseless needs by design (Accessibility, optionally Input Monitoring) and running outside the App
  Sandbox ([ADR 0001](docs/decisions/0001-app-sandbox-off.md)).
- Ad-hoc signed preview builds not being notarized ([ADR 0004](docs/decisions/0004-ad-hoc-signing.md)); planned in the
  [roadmap](docs/roadmap.md#distribution-and-updates).

What Mouseless reads and stores: [Privacy](docs/user/privacy.md).
