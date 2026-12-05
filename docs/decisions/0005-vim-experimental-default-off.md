# 0005 · VIM mode experimental and default-off

Status: Accepted · Date: 2026-08-15 (`2ad3847`)

## Context

VIM mode (Insert/Normal/Pending, leader sequences) intercepts plain keys without a held modifier. That is powerful
and dangerous: misrouted keys type nothing or trigger clicks, secure fields must be detected without AX in the tap
path, and audit finding COR-01 showed some leader actions are applied twice (delegate call *and* returned effect).

## Decision

- V1 core = Hint, Grid, Action, Scroll, runtime. VIM is an experimental V2 preview.
- `VIMModeConfig.default.enabled = false`; missing/undecodable stored config falls back to the default; an explicit
  stored opt-in is preserved.
- Off means resource-free: `EventTapManager` creates the controller lazily via `makeVIMController` only while running
  and opted in; disable deactivates synchronously and drains the retired controller.
- Settings labels it "Enable Experimental VIM Mode" with a warning.
- COR-01 is a mandatory blocker before VIM can be declared production-ready.

## Consequences

- Fresh installs carry zero VIM risk or background work.
- Opted-in users may see duplicated actions. Don't build new features on VIM routing until it is redesigned.
- Secure-field detection is a lock-backed, fail-closed cache (`SecureFocusMonitor`) — unknown means Insert.

## References

- [vim-mode.md](../architecture/vim-mode.md), [secure-focus-monitoring.md](../architecture/secure-focus-monitoring.md)
- `Features/VIM/VIMModeController.swift`, `Features/VIM/VIMTypes.swift`, `mouselessTests/Features/VIM/VIMProductPolicyTests.swift`
