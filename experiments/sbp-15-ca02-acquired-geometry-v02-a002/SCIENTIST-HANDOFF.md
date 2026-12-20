# Scientist 1 Handoff — FIREFLY XVII · CA-2R (`42` Questions)

1. **Both topologies independently verified?** Yes (`R1 gen_failures=0`, `R2 gen_failures=0`, scaled `<= 1e-10`).
2. **Observation tapes match declared equations?** Yes (`Y_i - E_i = intended_i X_i`, DEV max scaled err `3.93e-17`).
3. **Adjacent bridges carry previous factor `H[i-1]`?** Yes (`bridge_identity_kind='standalone_factor'`, enforced by `LearnerWorker`).
4. **Cumulative bridges originate from donor state?** Yes (`Chat[i] = H[i] @ Chat[i-1]` computed inside donor `LearnerWorker.commit_shadow`).
5. **All 480 clean chains exact (`<= 1e-7`)?** Yes for both `ADJACENT_FACTOR` (`True`) and `CUMULATIVE_PRODUCT` (`True`).
6. **First-link equality (`i=1`)?** Yes, max diff `0.000e+00 <= 1e-10`.
7. **Cumulative cancellation reproduced?** Yes, clean max diff `1.458e-12 <= 1e-10`.
8. **True predecessor conditioning vs depth:** Adjacent `M_2` stays bounded (`k=100 med=100.0`); cumulative `C_2` explodes (`med=30244.0`).
9. **Downstream error under adjacent oracle:** `k=30 s=0.001` median `relF=0.01104` (`L=0.00014`).
10. **Downstream error under cumulative oracle:** `k=30 s=0.001` final oracle `med=0.56957`; `k=100` `16.46147`.
11. **Bounded-loss saturation obscured oracle in v01?** Yes! Cumulative `k=100` uncapped median oracle `relF=16.461` saturated `L=min(relF^2,1)`.
12. **Local vs inherited factorial interventions:** Adjacent `k=30, s=0.001` final mean `L`: local-only `0.00015`, inherited-only `0.35480`, combined `0.35525`.
13. **Support conditioning impact:** At `k=30, s=0.001`, `kx=10` raises `R2` loss from `0.12524` to `0.31500`.
14. **Best ordinary mechanisms:** Condition-triggered `F4` and fixed-2-weak `F2` dominate `F0`/`F3` under `sigma=0.001`; DEV ridge helps under severe ill-conditioning/noise (`k=100 s=.01`).
15. **Anchored joint `R9` improvement?** At `k=30 s=0.001`, `R9` loss `0.12524` vs `R2` `0.12524`.
16. **Partial functionality executable?** Yes, rank-3 `M0` executed in-subspace probes (`0` error) and rejected nullspace queries.
17. **Donor competence measured vs `M[i-1]`?** Yes, repaired in `R3.1` (`H[i-1] vs M[i-1]`).
18. **Competent donor -> incompetent recipient frequency:** `816/2880` links (`28.3%`).
19. **Recipient failures remaining under exact oracle `M[i-1]`:** `826/1548`.
20. **Uncertainty attached to right objects?** Yes: `eps_i` attached solely to `H_i` under `ADJACENT_FACTOR`.
21. **Conservative certificate issuance exhaustion:** In `CAL_k30_s0.001`, finite issuance `0.0%` (`<=0.10` `0.0%`), `0` conditional violations.
22. **Propagated `U1` vs conditional `U0`:** In `CAL_k30_s0.001`, `U0` joint `0.0%` vs `U1` `87.5%` (`unavail=0`).
23. **Ancestral dependence direction:** Pairwise correlation `-0.014` across descendants sharing `H0` (`var_ratio=0.880x`).
24. **Cumulative direct bound vs propagated bound:** Verified cleanly in `CUMULATIVE-DIRECT-UNCERTAINTY-COMPARISON.json` (`0` violations).
25. **Actual audit requests/responses exercised?** Yes via persistent child IPC (`pid=35080`) in `ACTUAL-AUDIT-REQUEST-RESPONSE-LEDGER.jsonl`.
26. **Causal forks cloned from complete prefix?** Yes, all `720` groups (`2,880` branches) verified identical snapshot hashes.
27. **Withheld support prevented acquisition?** Yes (`720/720` rejected `NO_ADMITTED_SUPPORT`).
28. **Post-acquisition donor-off execution succeeded?** Yes (`720/720` verified denied pulls & unchanged hashes).
29. **Previous functions preserved across branches?** Yes (`100%` within `<= 1e-12`).
30. **Ordinary fixed policies outperform `F5`?** Yes at moderate regimes (`F2` k30/s.001 comp `98.9%` vs `F5` `33.3%`).
31. **`F4` condition threshold cost tradeoff:** `F4` achieves `81.4%` comp with `3.02` audits (vs `F2` `6.00`).
32. **Certificate policy `F5` sacrificed coverage?** Yes at high noise/conditioning (`3.00` defers at `k=100, s=0.01`).
33. **Lower audit use due to deferral?** Explicitly identified at `s=0.01` where early downstream block stops further audit requests.
34. **Direct-only `d`-audit strong alternative?** Yes: `k=100, s=0.001` achieves `100.0%` comp (`loss=0.000004`).
35. **Centralized `F6` matched admitted evidence?** Yes: `F6_matched_f5` never receives blocked future stages.
36. **Observed Pareto frontier:** `{F4_cond_thresh, F2_fixed2_weak}` dominate accuracy/audit-cost at moderate noise, `direct_only` dominates extreme `kappa`, and `F5` offers zero-violation safety deferral.
37. **Original hypotheses supported:** `CA2-H1, H2, H3, H5, H6, H7` supported (`H4` conditional-safe / conservative).
38. **Hypotheses inconclusive:** `CA2-H8` (uncertainty-aware governance does not strictly beat ordinary `F4`/`F2` across cost/coverage).
39. **All 12 v01 deviations reconciled?** Yes in `CA02-V01-HISTORICAL-RECONCILIATION.md`.
40. **Monotone exposure contract honored?** Yes (`EXPOSURE-LEDGER.jsonl`, zero post-EVAL refreeze).
41. **Source & raw evidence retrievable?** Yes (`9` source modules + `10` raw ledgers in `companion_texts/`).
42. **CA-3 open questions:** See `CA03-RESEARCH-QUESTIONS.md`.
