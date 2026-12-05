# INDEPENDENT SCIENTIST HANDOFF (`FIREFLY XV · SBP-13`)

- **Qualification:** `HOLD` (`Independent exploratory research`)
- **Source Freeze Verified:** `False` (`drift_files=2`)

## Stratified Summary Taxonomy

- **Exact Mathematical Findings:** Stage A0–A7 (tolerance <= `1e-10`), `Gate_A=True`, Stage D1/D2/D4 exact reference checks (`max fp64 disc=1.01e-14`).
- **Independently Verified Results:** Primary Gate B=`True`, Gate C1=`False`, Gate C2=`False`, Gate C3=`True`, Gate D=`True`, Gate E=`True`, Gate G=`True`.
- **Scoped Empirical Observations:** Valid across the 5 deterministic structural families (`F1..F5`, `df=4`, `t_two=2.776445`, `120` paired episodes/cell) under declared ABI and `4,096 B / 8,192 B primary & 2,048 B / 4,096 B stress` envelopes.
- **Privileged Diagnostics:** `optimal_hindsight_diag` (Stage D1), `joint_full_history_diag` (Stage E), `full_reset_diag` (Stage B3), `foresight` reachability (Stage A3) are strictly marked diagnostic and never selected operationally.
- **Unresolved Hypotheses:** Unknown rotated dense forgetting (`C3_rotated_correlated_shift`) and cross-host transfer (explicitly prohibited in XV).
- **Engineering Qualification:** **Gate E = PASS (`1.0000`)**; **Gate F = FAIL (`diff=+0.0000` vs `ctx_packed_ridge_fp32`)** — negative engineering superiority on E2 fixed 4 KiB budget, positive structural separation on `E3` (`1.0000` vs `0.0000`) and `E5` (`1.0000` vs `0.0000`).

## Explicit Answers to Section 13 Questions (1–30)

1. **Identical current functions, different future learning behavior?** Yes (`Exact`). Stage A0/A1 proves identical linear/nonlinear output maps (`S1` vs `S2`, `grad_b=0.0` vs `-1.0`; curvature `H0` vs `G+alpha I`) diverge under subsequent optimization. (`Stage B2` neural probe was halted on a DEV/EVAL input mismatch `NaN` defect; see `STAGE-B2-SEMANTIC-DEFECT-NOTE.md`).
2. **Additional distinctions for sequential adaptive potential?** Continuation-horizon quotients (`A2`: `(1,0)` and `(2,0)` agree at H=0, split at H=1), online vs foresight viability (`A0`: `5/6` vs `6/6`), local gradient slope/curvature (`A1`), and per-ID revocation state (`D2`).
3. **When does successful acquisition consume future learning options?** When absorbing/irreversible updates deplete structural reserve (`A3` greedy vs bipartite reserve) or fill fixed persistent caps (`E8`: 5 packed slots use `3,700/4,096 B`, leaving `396.0 B` < `708 B`).
4. **When can lawful reorganization recover options?** When obsolete roles can be retired (`E8`: retiring E unlocks `mse_F=0.00000`), retain-only cold slots compact safely (`E3` pass=`1.0000`), or dead hidden units renew along causal masks preserving old maps (`B3`).
5. **Which opportunities require privileged foresight?** Predicting unknown future-request arrivals (`A3` bipartite `M=2` online/foresight gap) and globally optimal subset eviction in D1 (`optimal_hindsight_diag`) before later inputs arrive.
6. **Which can be preserved by a nonanticipating policy?** Local code distance `d_min` via `dmin_greedy` (Stage D1), typed compaction of explicitly non-continuation cold contexts (`E3`), selective receipt tracking only for declared revocable contexts (`E5`), and orthogonal dead-unit renewal (`B3`).
7. **Did learning age impair actual new-task acquisition?** Inconclusive in `Stage B2` (`Gate C1=False`): ReLU `Age 0` exploded to `nan` due to a DEV `standard_normal` vs EVAL `sample_real_inputs` mismatch, `Age 500` ended at `0.50990`, and `tanh` showed zero impairment (`0.2480 -> 0.2418`).
8. **Did current functionality survive while future learnability declined?** Yes cleanly in Stage B1/C2/C4 (`exact` prior survival alongside curvature shrinkage in Stage C4 `0.2537` vs `0.0816`); in Stage B2 neural probes it remained inconclusive (`Gate C1=False`, `dead=0.1%`, `STAGE-B2-SEMANTIC-DEFECT-NOTE.md`).
9. **Which measured proxies predicted the decline?** Curvature shrinkage / forgetting (`Stage A4/C2/C3`), gradient slope norm (`A1`), and code distance `d_min` (`D1` under 1-error & `k=10..12`); ReLU dead fraction stayed `0.1%` in Stage B2.
10. **Which proxies failed?** Zero-horizon functional output equivalence (`H=0`), raw parameter norm/anchor drift alone, and naive matrix rank in GF(2) (`D1`: `rank_greedy` keeps rank 4.00 while dropping `d_min` below `dmin_greedy`).
11. **Did optimizer-state reset restore learning capacity?** No (`B3`: ReLU `opt_reset` `0.50990` == `native` `0.50990`, and note `opt_reset` does not differ under `SGD`).
12. **Did selective renewal outperform matched random renewal?** Marginally numerically (`0.50631` vs `random` `0.50981`, `old_drift=0.00036` vs `0.00176`), without clearing `Gate C2=False`; causal geometry restoration cleanly passed in linear `Stage C4` (`0.2537 -> 0.0816`).
13. **Which interventions preserved existing functionality?** Zero-drift `NOOP` receipts (`E1/E2`), exact `(G,b,c)` sufficient-stat storage (`E2/B1`), lawful receipt-backed retraction (`E5`), and dead-mask causal selective renewal (`B3`, `Gate C2=False`).
14. **Which restoration mechanisms required destructive forgetting?** Unselective random unit renewal (raises `old_drift`) and `full_reset_diag` (destroys old tasks entirely).
15. **Which previous functions remained directly expressible?** Active contexts inside `ctx_packed_ridge_fp32`, `continuity_capsule`, and `snapshot_w_store` (`E2` old MSE `0.00000`, `B1` recurrence MSE `0.00000`).
16. **Which required lawful retrieval or restoration?** Retired/compacted or evicted contexts needing historical lookup or post-retraction matrix re-solve (`D2`, `E4`, `E5`).
17. **Which required additional target-bearing experience?** `shared_nlms` and `ctx_map_nlms_bank` after interference (`B1`: native `1.0868`, recovering only via `relearn_A`).
18. **What information was necessary for continued structured learning?** Positive-definite second-order curvature + residual accumulator `(G, b, c)` (or exact raw replay up to `d` rank), plus unblocked live hidden pathways in nonlinear learners.
19. **What information was necessary for lawful retraction?** Immutable per-event contribution receipts `(id, x, y, a)` + versioned tombstones/generation watermarks under fixed-weight objectives (`D2`, `E5`), or surviving raw records under adaptive IRLS objectives (`D3`).
20. **Which consolidated representations destroyed revisability?** Map-only `w` (`ctx_map_nlms_bank`) and receipt-free aggregate `(G,b,c)` (`gbc_only` / `ctx_packed_ridge_fp32`), yielding `0.00` retraction coverage (`D2/E5`) when individual provenance is dropped.
21. **Did evidence geometry improve robustness under bounded retention?** Partially (`Scoped + Exact`). `dmin_greedy` outperformed `rank_greedy` & `fifo` on 1-error recovery at `k=8` (`1.0000` vs `0.9560`) and noisy held-out accuracy at `k=10..12` (`p=0.10, 0.25`), while `rank_greedy`/`fifo` scored higher at `k=6, p=0.25` (`0.5824` vs `0.5694`).
22. **When was uniform forgetting harmful?** Whenever updates excited only a proper subspace (`Stage C1/C3`): uniform `lambda < 1` needlessly contracted orthogonal unexcited directions toward zero prior.
23. **When did retained confidence obstruct legitimate adaptation?** When an authorized shift (`C3_authorized_shift`, `A2` high `k=100`) met stiff stale curvature (`lam=1.00`) without an explicit block/supersession reset.
24. **Which ordinary mechanisms provided the strongest continuity?** `ctx_packed_ridge_fp32` on fixed-capacity `E2` (`joint_success=1.0000`, `persist=3700 B`, Gate F=`False`).
25. **Did Continuity Vault preserve old functions while acquiring new ones?** Yes on `E2` (`Gate E=True`: old mean MSE `0.00000`, new E MSE `0.00000`, U drift `0.00e+00`).
26. **Which future learning opportunities survived consolidation?** Contexts fitting exact `fp32` stats in `4 KiB` (`E2`, `E4` generation switch, `E5` selective revocable context, `E8` reused post-retire slot).
27. **Which were lost because of resource constraints?** `E7` (`2 KiB / 4 KiB` stress cap: joint `0.0000`), `E8` uncompacted 6th live context (`cov=0.00`), and uniform all-context receipts (`stats_plus_receipts` overflows E2 `4 KiB`).
28. **Which losses were mathematically inevitable under the contract?** `E6` hidden-twin `0.5000` ambiguity, `2 KiB` (`E7`) capacity exclusion of 5 active `fp32` 16x16 upper-tri stats (`3,700 B > 2,048 B`), and `A3` nonanticipating vs foresight gap.
29. **Which losses reflected an incomplete learning mechanism?** Naive rank-only greedy retention losing `d_min` (`D1`), optimizer-reset failure on dead ReLU (`B3`), receipt-free ridge failing retraction (`E5`), and `ctx_packed_ridge_fp32` lacking retain-only compaction on `E3` (`0.00` vs `1.00`).
30. **What should the next expedition investigate?** Value/cost-aware compaction under explicit resource pricing, subspace basis discovery for rotated correlated shifts, and compressed verifiable retraction sketches (`XVI-RESEARCH-QUESTIONS.md`).
