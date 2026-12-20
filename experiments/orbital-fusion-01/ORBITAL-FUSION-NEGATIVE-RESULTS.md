# ORBITAL · Fusion I Negative Results & Boundary Archive

**Campaign:** `orbital-fusion-01`  
**Rule:** Preserves every inherited refutation (`GF-I/II`) alongside all negative findings, broken assumptions, and selector gaps uncovered in Fusion I.

---

## 1. Stream I · Metric `W` Does Not Rescue Unweighted Source Retention, and Raw Shortlist Drops Tail Recall

- **No rescue without `two_band` + `f_r`:** Applying `W = (C_T + eta I)^{-1}` alone (`arm05`, `0.000`) or `f_r + W` at `(1.0, 1.0)` (`arm07`, `0.000` on unseen entities) fails completely due to `root_concept` stasis (`100%` `stayed_root`). Removing $W$ only shifts `fresh_holdout` slightly (`0.375` without $W$ vs `0.350` with $W$ on Gemma) while adding `+1.25 pp` on `eval_campaign` (`0.600 vs 0.588`).
- **Sidecar-only TQ4 reranking hits a TQ4 shortlist ceiling at `0.833–0.917` R@1 / `0.921–0.925` R@10 vs `s_W`:** Because `4-bit` TQ4 quantization introduces `r_d ≈ 0.10` score noise in candidate `hit.score`, dividing `hit.score / n_y` without reading exact FP32 vectors leaves an **`~8%` Top-10 oracle gap** even at `L = 120`. Reaching `0.992–1.000` R@10 requires reranking top-`20..40` hits in FP32 (`~330–364 µs` at `rank=32`).

## 2. Stream II · Empty Intervals Govern Natural Prose (`100%`) and Unseen Jina (`88%`)

- **Zero Feasible Ratio on `eval_natural` (`0.000` across both models):** Across natural `clean-rust` excerpts, NO positive weighting $\kappa \in (0, \infty)$ makes the target role outrank both `root_concept` and competing entities in 16D shift-plus-rotation (`wrong_entity` + `source_retention` block every item).
- **Jina Entanglement Quantified:** `80.0%` (`eval_entity`), `91.2%` (`eval_campaign`), and **`88.1%` (`fresh_holdout`)** of Jina queries have mathematically **empty** $\kappa$-intervals even before selecting a policy (`wrong_role` + `wrong_entity` invert both interval endpoints), bounding `fresh_holdout` adaptive policies to `0.106` (`wrong_entity = 0.425`).

## 3. Stream III · Zero-Bias Anchored Projective Acquisition Cannot Exit `root_concept`

- Across ALL multi-role splits (`eval_entity`, `eval_template`, `fresh_holdout`), phase-invariant `anchored_projective` ($c + \sqrt{a^2+b^2}$) scored **`0.000` `Hit@1_any_role`** (`stayed_root = 1.000`), even on `eval_template` where `matched_real_local_shift_rot_mean` hit **`1.000`** (`ex_root`)!
- **Why:** Unrotated entity paraphrases share $\theta \approx 0$ alignment in the subspace, so phase invariance strictly reinforces competing `root_concept` paraphrases instead of crossing the additive bias step $\bar b_r$ required to enter the relational role cluster.
- Dropping $c$ (`active_subspace_only_projective`, $\sqrt{a^2+b^2}$) destroys identity unconditionally (**`93.8%–100%` `wrong_entity`**).

## 4. Stream IV · Cold F32 3D Polytope Scans & Approximate TQ4 Certification Remain Non-Viable

- **`anchored_3d_polytope_m8_l40_cold_f32` (`30.34 / 31.18 ms`) is `2.6x–2.8x` slower than `exhaustive_3proj_anchored_f32` (`10.89 / 11.82 ms`)**, with only `25–37.5%` deterministic certificate rate at `L=40`.
- `ColdQuantizedTq4Empirical` **cannot** issue deterministic certificates without per-vector residual bounds, and `IndexedExactCandidateSlot` remains unmounted (`UnsupportedProvider`).

## 5. Stream V · Raw Participation Misses OOD Abstention & Equal RRF Hurts Asymmetric Splits

- **OOD Participation Blind Spot:** Random unit vectors share $k/D = 16/768 \approx 2.08\%$+ expected subspace overlap, causing `participation < 0.025–0.030` to catch only **`0/8` (Gemma) and `1/8` (Jina)** of `fresh_unrelated` probes.
- **Unconditional Cross-Producer RRF Degradation:** When Jina collapses (`0.025–0.081` unseen entities), `rrf_equal_1_1` degrades Gemma `eval_entity` (`0.388 -> 0.175`), `eval_campaign` (`0.600 -> 0.150`), and `fresh_holdout` (`0.350 -> 0.269`).

## 6. Preserved Inherited Refutations (`GF-I / GF-II`)

1. Arbitrary global Hopf ($J_0$) universal retrieval improvement — preserved refuted.
2. Unindexed cold FP32 2D polygon scans (`23.62 / 23.00 ms` vs `7.33 / 7.45 ms`) — preserved refuted.
3. Deterministic 4-bit TQ4 residual certification (`39–49%` refinements, `8.80 / 7.26 ms`) — preserved refuted.
4. Bargmann triangulation for general NLI claim swaps (`0.188–0.500`) — preserved refuted.
5. GEVD $C_E$ suppression (`0.863 -> 0.287`) — preserved refuted.
6. Spherical log curvature weighting ($\theta / \sin\theta$) vs Euclidean feedback — preserved refuted.
