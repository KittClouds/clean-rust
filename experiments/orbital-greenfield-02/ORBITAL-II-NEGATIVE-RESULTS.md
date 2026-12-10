# ORBITAL II · Negative Results, Refutations, and Confounds

**Campaign:** `orbital-greenfield-02`  
**Rule:** Every null result, broken assumption, negative slope, and evaluation trap observed across Streams A–D is recorded directly from tool outputs without retrospective tuning.

---

## 1. Stream A · Quantized Residual Certification Negates TQ4 Speedup on H0-SCALE

- **Measured root cause ([`stream_a_tq_aperture_benchmarks.json`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/artifacts/stream_a_tq_aperture_benchmarks.json)):** Real `.b4.phxq1` vectors on `5,040 x 768D` `h0_scale` have L2 reconstruction residual `r_d = ||d - d_hat||_2` at `p50 = 0.0965` / `p95 = 0.1066` (Gemma) and `0.0968` / `0.1073` (Jina), plus ADC LUT rounding slack (`max = 0.0074 / 0.0085`).
- **Economic collapse under deterministic bounds:**
  - `tq4_two_proj_residual_certified` had to exact-refine **`48.7%` (`2,454 / 5,040`)** on Gemma (**`8.90 ms`** vs `7.59 ms` exhaustive FP32!) and **`39.1%` (`1,973 / 5,040`)** on Jina (**`7.65 ms`** vs `7.14 ms`!).
  - Even single-projection `tq4_ordinary_cosine_certified` had to exact-refine **`31.2%` (`1,570`)** on Gemma (`4.08 ms` vs `3.74 ms` exhaustive FP32 cosine) — **12.3x slower** than empirical `tq4_ordinary_cosine_top20` (`0.331 ms`).
  - Adding an unpacked software scalar INT8 cascade (`tq4_int8_fp32_cascade`) cut exact FP32 refinements to `14.4` (`0.29%`), but Stage-2 INT8 scan overhead still totaled `10.82 ms` (Gemma) / `9.19 ms` (Jina). Note `phoenix-turboquant` implements only 2-bit and 4-bit (`TwoBit`, `FourBit`), not native TQ8.
- **Narrow annulus (`0.72–0.73`) stress wall:** Without an economic escape hatch (`esc=12`), Greedy Polygon reached `0%` cert across both budget `160` (`0.3207` recall) and budget `320` (`0.6391` recall).
- **Principal-subspace leakage of `J_0`:** While top-32 PCA captured `~40%` of `q`'s energy, arbitrary `J_0 q` retained only **`5.55%`** (Gemma) and **`4.49%`** (Jina), sending ~95% of `Jq` norm into the orthogonal complement.

## 2. Stream B · Triangulation Fails General Claim-Conditioned NLI & Centering Hurts Gemma

- **Centering asymmetry ([`stream_b_polarity_autopsy.json`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/artifacts/stream_b_polarity_autopsy.json)):** While train-only centering rescues Jina `sup vs ref` from `8.3%` -> `87.5–91.7%`, applying the **exact same centering to Gemma** drops Gemma held-out accuracy from **`95.8%` -> `66.7%`** (and `train_whitened_reg05` drops Gemma to **`29.2%`**!).
- **Claim-conditioned NLI failure ([`stream_b_triadic_and_claim_polarity.json`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/artifacts/stream_b_triadic_and_claim_polarity.json)):** On independent negated/conditional/mixed/competing claims with claim-swap pairs, **every triadic skew variant (`arbitrary_j0`, `pairwise_local_j_pw`, `direct_local_bargmann_j_loc`, `free_skew_triad_k`, and all 3-ref nonlinear ensembles) scored `0.188–0.500`** (chance or below) on both Gemma and Jina — far behind plain **`scalar_cosine_subspace` (`0.938` witness pair, `0.875` claim swap on Gemma)**. Bargmann complex area does NOT solve semantic claim negation.

## 3. Stream C · Source-Retention Trap, Entity-Coupled Dominance, GEVD Suppression & Joint Generalization Ceiling

- **Unexcluded Source Trap on Novel Entities (`full_hit1 = 0.000`):** In our 1,320-item factual factorial corpus (`eval_entity`, `eval_campaign`, `eval_joint`, `eval_final_reserved`, `eval_natural`), ALL local subspace operators (`rank=16`) scored **`0.000` `full_hit1`** whenever input `root_concept(E)` stayed in the candidate pool! Why: `root_concept` has only `~6–10%` active participation inside `V_16`, leaving `cos(pred, root_concept) ≈ 0.72–0.78 > cos(pred, target) ≈ 0.60–0.65`. Excluding `root_concept` (`ex_root`) reveals the true learned ordering (`0.863` / `0.900` Gemma `eval_entity`, `0.825` `eval_campaign`).
- **`global_procrustes` Wrong-Entity Destruction:** Even when `global_procrustes` looks strong on `nonroot5` (`0.975` Gemma `eval_entity`), it sends **`50.0%` (`eval_entity`), `61.3%` (`eval_campaign`), and `72.5%` (`eval_joint`)** of full-pool queries to **wrong entities**, crushing `eval_joint ex_root` to `0.050`.
- **GEVD ($C_T + \gamma C_E$) Backfires on Entity Generalization:** Suppressing $C_E$ (`nr_*`) drops Gemma `eval_entity ex_root` from **`0.812 -> 0.225`** (`ord_pure_hopf` -> `nr_pure_hopf`) and `0.863 -> 0.287` (`ord_shift_rot` -> `nr_shift_rot`), and on `eval_campaign` `0.825 -> 0.263`.
- **Jina-v5-Nano Structural Ceiling:** Even after `T=10` multi-template diversification and shift+rotation, Jina reaches at best `0.275` (`eval_entity`), `0.287` (`eval_campaign`), `0.100` (`eval_joint`), `0.225` (`eval_final_reserved`), and `0.200–0.250` (`eval_natural`), confirming much stronger entity-role entanglement (`70.05%` entity-coupled variance).
- **Joint Novelty & Natural Prose Ceilings (`eval_joint`, `eval_natural`):** On unseen entity + unseen proposition + unseen implicit template (`eval_joint`), peak full-pool (`ex_root`) accuracy is `0.200` (`mean_offset` / `nr_local_shift` Gemma) and `0.113` (Jina); on natural `clean-rust` excerpts (`eval_natural`, linear role probe `0.500` / `0.292`), `ord_shift_rot_global` reaches `0.500` (Gemma) and `0.250` (`nr_shift_rot_global`, Jina) — far below single-factor held-out splits.

## 4. Stream D · Spherical Logarithmic Feedback Fails to Beat Angle-Matched Euclidean Feedback

- Across both `h0` and `h0_scale` and both Gemma and Jina, replacing $v_E = P_q \sum w_j a_j$ with $v_S = \sum w_j \log_q(a_j)$ ($\theta / \sin\theta$ curvature weighting) at matched angular step `alpha in {0.12, 0.20, 0.30}` produced **zero Recall@10 gain** (`0.5833 -> 0.5833` / `0.5694 -> 0.5694` Gemma; `0.5625 -> 0.5625` / `0.5486 -> 0.5486` Jina on `h0_scale`) and slightly lowered MRR/nDCG (`0.5723 -> 0.5480` Gemma `a=0.12`). On `ast_parent` (`4,200` edges, centered coherence `+0.169` vs `ast_sibling` `+0.378`), distant AST parent neighbors inject structural topic noise.
