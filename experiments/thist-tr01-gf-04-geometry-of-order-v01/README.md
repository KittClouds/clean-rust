# THIST TR01 Greenfield IV · R03 · The Geometry of Order

Isolated research campaign. Proposed evidence, qualification HOLD, AI-only review. Not production code.

Start with `deliverables/TR01-GF04-SCIENTIFIC-HANDOFF-V01.md`.

| folder | contents |
|---|---|
| `native/` | Rust crate: oracle, cone observers, placements, half-space regions, invalidation, repair, relation contracts; binaries in `src/bin/`; required controls in `tests/controls.rs`. Depends on the GF03 crate by path. |
| `scripts/` | high-precision references, reproduction, report generation, preservation, registration |
| `results/` | raw result files; `superseded/` keeps replaced ones |
| `manifests/` | evaluation lock, external data custody, preservation manifest |
| `receipts/` | resource, claim, isolation and registration receipts |
| `deliverables/`, `ledger/` | generated reports and the attempt ledger |

Reproduce (needs the GF02 heading-tree exports):

```powershell
python -I -B scripts/reproduce.py . D:/thist-tr01-gf-02-data <out-dir>
```
