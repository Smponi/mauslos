# 0011 · Event tap on its own thread, pure router, effects to main

Status: Proposed (Paket 06 in progress) · Date: 2026-11

Supersedes [ADR 0002](0002-session-event-tap-on-main.md) once accepted. Full text follows with the tap-thread step.

## Decision so far

- The consume/pass decision is `InputRouter`, a pure value state machine behind a `Mutex` (`InputRoutingCore`).
- Effects go to the MainActor through a FIFO (`InputEffectQueue`), stamped with the router's mode generation.
- Hint-preparation invalidation is coalesced: one quiet timer, mouse bursts recorded in `PreparationActivity`.
