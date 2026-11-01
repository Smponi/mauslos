# Reviews and audits

> read_when: you need the evidence behind a finding ID (COR-01, MOV-03, UI-02 …), or the history of a decision.

Reviews are snapshots: their line numbers and file names refer to the reviewed commit. They are not updated; banners
point to the current truth. Language: German or English as written.

| Date | Document | Reviewed commit | Scope | Status |
|---|---|---|---|---|
| 2026-10-31 | [Senior Apple review](2026-10-31-senior-apple-review.html) | `7c4466e` | whole product: ratings, 8 P0 blockers, P1/P2, path to 1.0 | **current assessment**; Paket 04 merged since (`f284bae`) → [release-1.0/](../release-1.0/README.md) |
| 2026-09-05 | [Performance audit](2026-09-05-performance-audit.md) + [metrics](2026-09-05-performance-metrics.json) | `e792318` | AX scanning, Hint/Action latency, target identity, 120 Hz | historical; addenda 09-06/07 |
| 2026-09-06 | [Hint rendering metrics](2026-09-06-hint-rendering-metrics.json), [AX visible traversal metrics](2026-09-06-ax-visible-traversal-metrics.json), [Hint preparation metrics](2026-09-06-hint-preparation-metrics.json) | see JSON metadata | raw samples behind [hint-rendering.md](../hint-rendering.md), [ax-visible-traversal.md](../ax-visible-traversal.md), [hint-preparation-and-action-streaming.md](../hint-preparation-and-action-streaming.md) | data (immutable) |
| 2026-08-15 | [Performance, efficiency & native UI audit](2026-08-15-performance-efficiency-ui-audit.md) ([HTML](2026-08-15-performance-efficiency-ui-audit.html)) | not pinned | native app V1 core; finding IDs UI-*, MOV-*, WIN-*, HYG-*, ARC-*, CPU-*, CON-* | historical; open items re-checked in the 10-31 review |
| 2026-07-11 | [Apple staff engineering review](2026-07-11-apple-staff-engineering-review.md) ([HTML](2026-07-11-apple-staff-engineering-review.html)) | `cfce5680` | routing, AX, drags, overlays, settings, CI, governance | historical; pre-scanner-rewrite file names |

Where findings went: [engineering/known-issues.md](../engineering/known-issues.md) (current list) and
[release-1.0/](../release-1.0/README.md) (work packages).
