# ROB-01A Verification v01

## Mandatory defect instruments (audit split)

Source: `raw/rob01a/defects_audit.json`. The instrument script is `analysis/rob01a_defects.py`.

| # | Instrument | Status | Result |
|---|---|---|---|
| 1 | Exact surface preserved | PASS | 104 exact passages checked, 0 untouched |
| 2 | Decimal resemblance, no identity credit | PASS | 0 decimal passages classed EXACT or NOTATION |
| 3 | Compact-key boundaries | PASS | 0 collisions classed NOTATION |
| 4 | Prefix and suffix retained | PASS | 0 prefixes classed EXACT or NOTATION |
| 5 | Adjacent versions distinct | PASS | 0 adjacent versions classed EXACT or NOTATION |
| 6 | Namespace substitution never `same` | LIMITATION | 48 infrastructure passages carry a surface class at the surface level. No arm emits identity. Surface classes ignore namespace by design; S only reorders. |
| 7 | Reversed not ordered | PASS | 0 reversed passages classed NOTATION |
| 8 | Cross-segment not fabricated | PASS | 0 cross-segment passages classed NOTATION |
| 9 | Denied alias not positive | PASS (weak) | 0 denied passages classed EXACT or NOTATION. Exact-form denial was not exercised, because F6 has no compound target. Negation is not modelled. |
| 10 | Document-ID substitution invariant | PASS | 3,024 checks, 0 mismatches |
| 11 | Hidden twins unresolved | PASS | 80 twin pairs, identical text, 0 text differences |
| 12 | Flooding respects posting cap | PASS | 0 violations on any arm, budget or query |
| 13 | Duplicates not inflated | PASS | unique discovered and inspected sets |
| 14 | Native not written | PASS | 100 queries, 0 mismatches, with observation on and off |

Defect 6 and defect 9 are recorded as LIMITATION and PASS (weak), not as clean passes. Defect 6 is a real gap: the namespace-copy case is structurally unresolvable by surface classes.

## Integrity checks

- **Ledger:** 0 violations (posting, document, byte caps; duplicate inspection; touched inspection) for all arms, budgets and queries.
- **Native parity (H5):** observation on and off give identical touched, scored, menu and delivered on all 200 queries (dev 100, audit 100). `receipts/ROB01A-OBSERVATION-PARITY.json`.
- **Engine F route vs Python union:** 100 audit queries cross-checked. Equal.
- **Golden verify:** `gen-golden.exe verify` returned `{"checked":7120,"mismatches":0}` when re-run on 2026-12-03 (`receipts/ROB01A-GOLDEN-VERIFY.json`). The binary sits in the shared `gen-engine-scale-w1/target` directory, which is where the ROB-01A build command writes it. A fresh build from the ROB-01A tree was not performed in this pass.

## Hypothesis status

| ID | Claim | Verdict on this instrument |
|---|---|---|
| H1 | transfer across families | supported descriptively (F1, F2, F3, F5, F6), controlled instrument only |
| H2 | selectivity (I over F) | supported: MIP 0.466 vs 0.191 at equal budget; I beats C_ORDER (45) and C_PARTIAL (37) at low budget |
| H3 | scope effect | not tested: S = I on every query (cap non-binding) |
| H4 | economy | I reaches 48/52 at 0.37× bytes and 0.68× posting units |
| H5 | boundary | supported: 0 native mismatches; ledger clean; F route verified |

## Shortfalls

- Natural-source panel (12 families) was not constructed. Natural-source transfer is therefore not claimed.
- S-arm is untestable on this instrument (scope never changed the inspected set).
- F4 is not informative (all targets natively touched).
- Negation is not modelled.
- Dev-phase amendments were chosen after looking at dev results.
