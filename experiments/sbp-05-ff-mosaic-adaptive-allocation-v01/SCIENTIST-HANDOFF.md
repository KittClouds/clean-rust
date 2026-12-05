# Scientist Handoff (`SBP-05` — All 30 Section 18 Questions)

### 1. Did Stage 0 resolve all 10 FIREFLY VI addendum items cleanly?
Yes: all 10 points verified directly from `SBP-04` disk JSON/source into [HISTORICAL-SCIENTIFIC-ADDENDUM.md](file:///C:/code%20land/clean-rust/experiments/sbp-05-ff-mosaic-adaptive-allocation-v01/HISTORICAL-SCIENTIFIC-ADDENDUM.md) (`parent_artifacts_untouched=True`).

### 2. Did order reversal hold on actual policy engines?
Yes (`max_abs_diff = 0.0 <= 1e-12` across Stage 0, A, B, C, and D harnesses).

### 3. Did runtime `.nbytes` checks match declared tables?
Yes (`all_modes_matched = True` across `CFG_0..7` and Stage D `AN3/AN4` arrays in `INSTRUMENT-ISOLATION-RECEIPTS.json`).

### 4. Were all 10 forbidden oracle fields blocked (`AttributeError`)?
Yes (`all_blocked = True`, `10/10` probes raised `AttributeError` on `PublicQueryEvent`).

### 5. Why did `GroupOR clustered_runs` peak nonmonotonically at `p=0.50` in `SBP-04`?
Confirmed in `sbp-04/stage_b_authority.py`: `c_prob = min(0.95, p*2.5)` caps at `0.95`, leaving `47.37%` untouched clusters containing almost all valid items (`0.4737/0.50 = 0.9474`).

### 6. Why did `W3_high_collision` `8,192 B` `A1` stall at `0.8446` while `A7` reached `1.0`?
In `sbp-04/stage_a_content.py`, `A1_sparse_LRU` merge-overwrites colliding keys with `cos >= 0.72`, corrupting `0.88`-correlated pairs; `A7` writes distinct slot IDs directly.

### 7. Did `DEV_CAL_FAM` vs `EVAL_PRIMARY_FAM` stay strictly disjoint?
Yes: `DEV` `[1601..1603]` uses Rademacher keys solely to fit base quantiles; `EVAL` `[1701..2105]` uses Haar QR + Zipf + bursts.

### 8. Does `A04` calibrated candidate-set rescue `A00` point-ID alias failures?
Yes: deterministic cross-group alias fixture caught cleanly (`write_cand = [0, 4]`), eliminating `A00` point-ID leaks.

### 9. What happens under `A05` heuristic shrinking when `GroupOR` saturates?
Soundness breaks (`stale_return_rate > 0`, `CE6`), proving saturation cannot be safely fought by ad-hoc threshold tightening.

### 10. Does cumulative miss risk follow the union bound `sum alpha_t`?
Yes (`union_bound_satisfied = True` across all `92` Stage A cells).

### 11. How does feedback delay/unavailability affect `A04`?
Under `complete`/`delayed` (10-tick lag), conservative down-calibration preserves safety; under `unavailable`, `A04` cleanly freezes `DEV` quantiles.

### 12. What limits `GroupOR` lifetime in long sequences?
Monotone saturation (`t100_sat = 0.5257` -> `t500_sat = 0.6536` at `T=500`), shrinking valid availability unless partitioned or retired.

### 13. Does `D_old <= D_new` hold exhaustively for `N=8` transitions?
Yes (`256/256` states across all `9` conservative operators; unsound optimistic/truncation variants `op1b`/`op6b` cleanly fail).

### 14. Can expanding memory (`group -> exact`) recover lost distinctions?
No (`CE11`): `2^m - 1 = 15` nonempty subsets collapse into 1 marked bit (`m=4`), forcing conservative block across all `m` items.

### 15. How did Stage B resolve `SBP-04` `Abl_4/5/6` aggregate zeros?
Expanded to 9 lifecycle stress scenarios (`S1..S9`): every ablation `Abl_1..Abl_7` + joint ablations now trigger distinct nonzero hazard rates (`True`).

### 16. How does quality-checked `M4q` (`448 B`) compare to `M4` (`400 B`), `M3` (`616 B`), and `M6` (`652 B`)?
`M4` suffers `0.0444` corruption; adding the `48 B` quality gate (`M4q`) zeros all hazards (`0.0000`) cleanly below `M3`/`M6` byte size.

### 17. What happens on interrupted migration + concurrent supersession rollback?
Un-fenced rollback (`Abl_3`) resurrects stale entries (`rollback_ok < 1.0`); fenced rollback retains `D_old union W_during` (`1.0`).

### 18. How are ABA / slot-reuse hazards prevented?
Monotonic epoch metadata blocks stale `(id, epoch_old)` references (`Abl_7` isolates exact failure on `S8`).

### 19. Were Stage A & B gates enforced BEFORE Stage C?
Yes (`stage_a=True`, `stage_b=True`).

### 20. How is `CFG_7_DENSE_DUAL_GROUP_OR` constrained under `1x` vs `2x` peak budgets?
Strictly excluded at `1x peak <= 4,096 B` (`6,800 B` peak requirement), admissible only at `2x peak >= 8,192 B` (`0` cap breaches).

### 21. Are controller state and ghost IDs (`ARC`) charged honestly inside `B`?
Yes: `C03` charges `256 B` ghost IDs, `C08` charges `192 B`, reducing content capacity symmetrically inside `B`.

### 22. Does `C08` meet the `>= 10%` prospective `L_T` win on long-dwell nonstationary workloads?
Conditionally yes: clears **`+27.74%` (`>= 10%`)** on `W05_abrupt_zipf_to_scan` (`T=1,000, H=500`), while achieving `+3.77%` (`regret = +0.09` vs `C09`) on `W06_recurring_H200` where causal detection lag + warmup compress the net gain margin.

### 23. Does `C08` avoid thrashing when `H < H* = C/g` (`W07`, `H=10`)?
Yes: `C05 Naive` thrashes (`199.0` switches, `L_T=937.08`), while `C08` cools down (`10.1` switches, `L_T=220.73`).

### 24. What is the stationary regression bound for `C08`?
`max_stationary_cov_diff = 0.0077` (`<= 0.02` noninferiority satisfied), though controller byte overhead produces slight positive `L_T` tax vs oracle best fixed.

### 25. How does `C08` handle mid-episode capacity shrinks (`4,096 -> 2,048`)?
`W12_dynamic_shrink` triggers immediate pre-step emergency downgrade (`CFG_1`/`CFG_0`) with `0` persistent/peak cap breaches.

### 26. Is the `M4R` weighted SVD closed-form solution verified?
Yes (`float64_verified = True`): `1.58331059` vs unweighted `2.52263805`, unbeaten across all 25 local perturbations.

### 27. When does `AN4` direct protected snapshot beat `AN3` task-weighted low-rank SVD?
At matched `2,048 B` for small `k=2` (`D2`): `AN4` (`320 B`) achieves `0.0000` drift & `0.6250` aux acc vs `AN3` (`1,088 B`, `0.0000`, `0.3750`).

### 28. What negative failure appears under unseen novel directions & stale anchors?
`AN3` sacrifices orthogonal `K_novel` fidelity (`CE20`) and requires explicit revocation metadata (`CE13`).

### 29. Were any sealed, confirmatory, holdout, or CUDA resources touched?
No (`CUDA_VISIBLE_DEVICES='-1'`, CPU `<= 2` threads, `0` sealed accesses, `0` `__pycache__`).

### 30. What is the overall disposition and qualification status?
`INDEPENDENT_EXPLORATORY_RESEARCH`, **`Qualification: HOLD`**.

