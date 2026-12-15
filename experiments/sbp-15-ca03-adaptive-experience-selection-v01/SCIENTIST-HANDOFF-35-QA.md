# Scientist 1 Handoff: 35 CA-3 Quantitative & Mechanistic Answers

1. **Gate P Status:** Cleared by `sbp-15-ca02-audit-admission-v01-a002` (`17/17` checks PASS, `4,320/4,320` chains reconciled, `F6-G` max diff `0.0e+00`, verified via live Library readback).
2. **A1 Transported GL(3,2) Pool:** `28` records (`4` copies x `7` nonzero dirs); random blind `3.7011764705882353` vs rank selection `3.0` (`-18.94%`).
3. **A1 Full-Rank CDF (`t=3..8`):** `{'3': 0.5470085470085471, '4': 0.8314529914529916, '5': 0.9435897435897437, '6': 0.9828316610925307, '7': 0.9953177257525084, '8': 0.9988851727982163}`.
4. **A2 Cost Matroid (`3,276` triples):** Exhaustive min cost `3` == deterministic matroid greedy cost `3` (0 mismatch).
5. **A3 Exact 8-World Scout:** Direct scout EIG `0.0` bits; probe EIG jumps `0.25 -> 1.0` bit; myopic `0.50` ident / `0.75` acc vs scout+probe `1.00` (exact POMDP matches).
6. **A4 Rank-3 Rescue:** `120/120` independent direction rescues rank `3->4` vs `0/120` redundant; `M0` singular (`True`) distinct from `M1` partial scope.
7. **Phase B Exact DP Blind Single-Task (`d=2,3,4,8`):** `{'2': 2.0, '3': 3.2, '4': 4.512820512820513, '8': 9.401773798451554}`.
8. **Phase B `d=8, p=1, H=10` Reuse Saving:** Blind `94.01774` vs cached `81.34` empirical (`81.40177` analytical, `-13.42%`).
9. **Phase B `p=0.5` Drift:** Cached basis detects rank deficiency via paid queries, recovers `100%` competence, and updates `ExperienceBasis` online.
10. **Phase B `p=0.0` Negative Drift:** No reuse savings when permutation redraws every task; fallback avoids competence collapse.
11. **Phase B Sham & Stale Controls:** `sham_basis` pays higher fallback despite identical bytes; `stale_no_update` repeats old misses across drift.
12. **Phase B Full-Map Paid Calibration:** `2^d-1` (`7` at `d=3`, `15` at `d=4`, `255` at `d=8`) separate calibration sweep vs minimal `d`-address cache.
13. **Phase B Public-x & Known-Linear Controls (`d=4, p=1`):** Both tie cached basis at `40.0` queries with zero cache (`ExperienceBasis` advantage requires hidden unknown mapping).
14. **Stage C `C1` Witness:** `e1` EIG `1.151293` (`gain=0.081`) vs `e2` EIG `0.346574` (`gain=50.0`), `~617x` alignment difference.
15. **Stage C `C6` 2D Optimizer:** Optimal subset `['e2', 'e2']` (`risk=33.4233`); step-1 ratio greedy picks `e2`.
16. **Stage C `960` Paired Continuous Worlds:** Learned-goal reduces goal squared error under anisotropic `W=H_J^T H_J` calibration (`8` calibration queries tracked separately); uniform noise/cost shows smaller relative spread.
17. **Stage C Preplanned Same-Info Equivalence:** Confirmed exact `learned_goal == preplanned_goal` in fixed-covariance linear Gaussian OED (zero outcome-feedback advantage here).
18. **Stage D `D1` Scalar Witness:** Best fixed `[1,0,1]` = `1.88237129608` vs known-mode `1.52030898634` (`-19.24%`); paid scout budget-1 loss `2.601517`.
19. **Stage D DEV Calibration (`[13111,13222,13333]`):** `D5_state_reserve` selected `inf`, `D6_direct_reanchor_reset` selected `inf`.
20. **Stage D `D5` vs Fixed Balanced (`720` IPC Chains):** Honest comparison across `B in (4, 6, 12)` (state-reserve vs fixed early/late/frontload/random; no artificial superiority claimed).
21. **Stage D `D6` Direct Re-Anchor Reset:** Triggers canonical `d` direct audits when `cond(H_prev)` exceeds DEV threshold and `b >= d`, saving bridge bytes vs full reset.
22. **Stage E Rank-Invariance Proof:** Invertible `W` preserves `GF(2)` rank, so `E2_no_inverse_encoded_rank_only` gets `100%` rank-`d` `Z2` yet only `53.6%` hyperplane escape.
23. **Stage E Canonical Inverse Necessity (`d=3,4`):** `E0_full_reciprocal` decodes `X2 = W_hat^-1 Z2`, giving `100.0%` (`d=3`) and `100.0%` (`d=4`) exact `W'` recovery with `100.0%` escape across all `15` hyperplanes & B donor OFF.
24. **Stage E Sham GL & Stale Selector Controls:** `E3_sham_GL` drops escape to `51.9%`, `E4_stale_pi0` drops to `53.6%`.
25. **Stage E Withheld Controls (`E5..E7`):** Withheld `A2`, `B1`, or `B3` each break end-to-end recovery cleanly (`E7`: `0.0%` `W'` recovery from rank `d-1`).
26. **Stage E Strong Alternatives (`E8..E11`):** `E8_raw_encoded_forwarding_B` and `E9_forward_W_S_matching` and `E10_centralized_same_info` tie `E0` (`100%`) at explicit retention/transfer costs; distributed canonical `ExperienceBasis` permits donor-OFF standalone selection.
27. **Stage E Bidirectional & Retention Checks:** Both `A->B` and `B->A` directional hops succeed (`B` retains `W` `100.0%` & `W'`; `A` retains canonical selector state).
28. **Stage F Preservation & Donor-Off Forks:** `20/20` donor-off escape, `20/20` exact map preservation.
29. **Stage F Cost Separation:** Target labels, calibration labels (`A0`, `A2`, `J`), inter-learner `ExperienceBasis`/inverse wire bytes, compute time, and physical memory reported strictly on separate axes (no invented scalar weights).
30. **Amortization Break-Even Formula:** `H` tasks break even iff `(H-1) * p * (E_blind(d) - d) > calibration + validation + transfer overhead`.
31. **Conservative Certificate Negative Result:** Inherited `Stage P-a002` proves `F5` (`eps<=0.10`) remains economically unfavorable (`33.3%` vs `F6-U` `66.7%`) despite spotless audit admission.
32. **Governance & Isolation:** Fresh CA-3 seeds `{'F1': 127101, 'F2': 128202, 'F3': 129303, 'F4': 130404, 'F5': 131505}` disjoint from `Stage P-a002` (`137101..141505`) and `Stage P-a001` (`117101..121505`); freeze drift `0`.
33. **Counterexample Coverage:** All `22` counterexamples verified in [COUNTEREXAMPLE-AUDIT-REPORT.md](file:///c:/code%20land/clean-rust/experiments/sbp-15-ca03-adaptive-experience-selection-v01/COUNTEREXAMPLE-AUDIT-REPORT.md).
34. **Resource Envelope:** CA-3 EVAL completed in `333.60s`, tree peak `74.586 MiB <= 2048 MiB`, Win32 priority `0x4000`, `pycache=0`.
35. **Qualification & Classification:** `Qualification: HOLD`, `Review: ai_only`, `authority_status: proposed` (exploratory continuity research; zero authority promotion).
