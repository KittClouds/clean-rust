# Attempt ledger

Everything that failed or was replaced. Entries are appended, not rewritten.

| id | what happened | kind | consequence |
|----|---------------|------|-------------|
| F-01 | Sequence loop in `e_validity` held a probe that built a fresh engine and then "checked" it. It could not fail. | harness defect, seen before first use of its output | Replaced by a stored-bound check on the live engine after each real repair. |
| F-02 | Heterogeneous-route counterexample entered one-way segment lengths although p = q makes the excursion out and back. | fixture error | Lengths doubled and rerun. The verdict (longer route wins) did not change. |
| F-03 | The negative control "immunity validates the cache" returned 0 wrong rankings on six random workloads and on the first adversarial design. Only the three-step adversary exposed it (126 wrong). | weak adversary | Random edit streams are not evidence that a validity rule is sound. The unsound control is now required to fail. |
| F-04 | TQ4 harness passed subject ids starting at 0; the codec refused them (`NonCanonicalIds`). | harness error | Ids start at 1. |
| F-05 | **Engine defect.** `Witness::update` and `LowerBound::update` tested immunity only for the latest edit. A reader that had skipped a non-immune observation could accept a stale ranking. `e_validity` called `update` after every edit and could not see it. Found by `tests/controls.rs` (seed 0xC0DE0010, step 1) with lagging cursors. | real soundness bug | Engines now decide immunity over every journal entry since the ranking was last shown current. Validity numbers for every-step readers are unchanged. |
| F-06 | Real-tree run reported 120 to 960 wrong rankings. 444 of 5040 spans sit at Poincare radius 0 and are stored as zero vectors, so their angle was NaN. | harness error and missing input guard | Such spans are refused and counted. `top_k` now refuses a NaN distance. Failed output kept: `results/attempts/r05e-real-a001-zero-anchors.json`. |
| F-07 | Lifecycle run a001 built caches by scanning every pair (30 to 50 s at n=100k, 1000 wells) and had no immunity-only control, which overstated what caching pairs buys. | weak baseline | Superseded. Kept as `results/attempts/r05d-a001-scan-build.json`. |
