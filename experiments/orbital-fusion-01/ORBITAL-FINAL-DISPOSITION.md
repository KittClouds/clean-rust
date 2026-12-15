# ORBITAL · Final Scientific Disposition

**Campaign Closure:** `orbital-greenfield-01` -> `orbital-greenfield-02` -> `orbital-fusion-01`  
**Owner Notice:** This document classifies every mechanism produced by the Orbital program into its verified epistemic and engineering tier before handoff. Nothing is promoted automatically; `H1`, canonical crates, and ORRÆA remain untouched.

---

## 1. Mathematically Established
*(Analytical equations, conservation identities, and numerical implementations verified to machine or tight float tolerance across test harnesses.)*

1. **Spectral Woodbury Representation of Within-Entity Metric $W = (C_T + \eta I)^{-1}$:** Verified to `3.39e-16` / `2.48e-16` relative Frobenius error against dense $768\times 768$ inverse when retaining all `450` non-zero eigenmodes, and `2.77e-03 / 1.74e-03` at rank `32`.
2. **Pre-Query Fusion $q^* = W L_\lambda f_r(x)$ & Candidate Norm Factorization $n_y = \sqrt{y^\top W y}$:** Verified identical ranking to exhaustive $s_W(L_\lambda z, y)$ (`arm10` oracle); IEEE `FP16` sidecar preserves $n_y$ within `8.83e-04` max relative error.
3. **Linear Ratio Interval Solver ($\kappa(a_t - a_j) > b_j - b_t$):** Exact boundary classification (`source_retention`, `wrong_entity`, `wrong_role`, `other_template`) and monotonicity verified analytically and by unit test.
4. **Anchored Projective Identity $S_\lambda(q, y) = \lambda_\perp c + \lambda_\parallel \sqrt{a^2+b^2}$:** Skew orthogonal validation (`||J_sub + J_sub^T|| < 1e-15`, `||J_sub^2 + I|| < 1e-15`) and angular maximization parity (`2.18e-06`–`4.94e-06` against dense angular sweep) established.
5. **Conservative 2D Polygon (`P \cap D_1`) & 3D `(c, a, b)` Interval-Polygon Bounds:** Zero soundness violations observed across `2,304` synthetic T15 checks, adversarial T16 sweeps, `100` random 3D trials, and `48` live `h0_scale` queries (`PQ/F32` exact).

---

## 2. Empirically Supported *(Within Admitted DEV + Fresh Bounded Populations)*

1. **Shift-Plus-Rotation + Two-Band Scaling (`lambda_par=2.0..2.5, lambda_perp=0.4..0.5`) on Gemma:** Rescues unseen implicit template transfer (`eval_template` `same6_hit1` `0.021 -> 0.995`, `arm06/10` `0.945` full-pool), lifts unexcluded `full_hit1` from `0.000–0.025 -> 0.362–0.475` (`fresh_holdout`) and `0.625–0.813` (`eval_campaign`).
2. **Non-Oracle Participation-Conditioned & Relation-Specific $\kappa$ Policies on Gemma:** Fitting strictly on macro-DEV yields monotonic negative slope $\kappa(p) = -6.01 p + 5.16$, outperforming `fixed_dev` on `fresh_holdout` (`0.388` vs `0.362`), with `relation_specific_dev` reaching `0.475`.
3. **`ast_sibling + v3_kind` Discrete 1-Hop Graph Filtering (`GF-II Closing Audit`):** Cuts neighbor fan-out `3.8x–4.7x` while matching full `all_edges` `R@10 = 0.6250` on Jina and lifting Gemma MRR (`0.572 -> 0.6045`).
4. **Adaptive Gemma-Prior Cross-Producer RRF (`1.5 / 0.5`) on Strong Shared Regimes:** Raises `eval_template` Hit@1 (`0.945 -> 0.965`, `0.000` wrong-entity).

---

## 3. Engineering Survivors *(Latency, Footprint, & Cooperation Justified for Preservation)*

1. **Allocation-Free Query Warper (`WoodburyMetricW` `r=32..64` + `FusionWorkspace`):** `44–73 µs` warm (`11x–12x` faster than dense `768x768`), zero hot allocations.
2. **Sub-Millisecond Warped TQ4 Acquisition with Tiny `FP16` Sidecar (`2 B/item`):** **`314–364 µs`** end-to-end on `5,040 x 768D` (**`11x–13x` faster than exhaustive $s_W$ oracle**, `0.992–0.996` R@10 with `L=20..40` FP32 dot rerank, `0.833–0.925` with zero exact corpus reads). No TQ4 re-indexing required.
3. **Cold TQ4-Backed Greedy Polygon & Multi-Angle Anchored Shortlists:** `2.00 / 1.87 ms` (2D projective, `0.9875 / 0.9917` R@10) and `1.24–1.27 ms` (`M=4` anchored, `1.000` R@10 vs `10.89–11.82 ms` 3-proj FP32).

---

## 4. Scoped or Unresolved *(Do Not Claim Universal Capability)*

1. **Natural Prose (`eval_natural`, `0.000` Feasible Rate Unexcluded) & Joint Novelty (`eval_joint`, `0.369`):** Requires entity/event/context-aware mechanisms beyond a single 16D linear role field.
2. **Jina-v5-Nano Relational Entanglement (`88%` Empty $\kappa$-Intervals on Fresh Holdout, `0.106` Adaptive):** Producer geometry strongly limits post-hoc subspace transfer (`70%` entity-coupled variance).
3. **OOD Abstention Detector:** Raw 16D participation (`2–6%` overlap on random text) failed to gate `7–8/8` unrelated probes; requires top-candidate score/margin calibration in future systems.
4. **Indexed Exact Directional Provider:** Remains an explicit integration slot (`UnsupportedProvider` if invoked).

---

## 5. Archived *(Evaluated, Honestly Negative, Not Carried Forward)*

- Arbitrary global $J_0$ retrieval improvement;
- Zero-bias phase-invariant Anchored Projective retrieval as a multi-role discovery fix (`0.000` vs `1.000` shift-rot);
- Unindexed cold FP32 2D or 3D polygon scans (`23.6 / 30.3 ms`);
- Deterministic 4-bit TQ4 residual certification without narrower residuals (`39–49%` exact refinements);
- Bargmann triangulation for claim-conditioned NLI;
- Unqualified GEVD $C_E$ covariance suppression;
- Spherical logarithmic feedback curvature ($\theta / \sin\theta$).
