# ORBITAL · Anchored Projective Atlas (`Streams III & IV`)

**Modules:** [`anchored_projective.rs`](file:///C:/code%20land/clean-rust/experiments/orbital-fusion-01/crates/orbital-fusion/src/anchored_projective.rs), [`final_aperture.rs`](file:///C:/code%20land/clean-rust/experiments/orbital-fusion-01/crates/orbital-fusion/src/final_aperture.rs), [`bench_stream3_4.rs`](file:///C:/code%20land/clean-rust/experiments/orbital-fusion-01/crates/orbital-fusion-harness/src/bench_stream3_4.rs)  
**Receipt:** [`stream3_4_anchored_aperture_results.json`](file:///C:/code%20land/clean-rust/experiments/orbital-fusion-01/artifacts/stream3_4_anchored_aperture_results.json)

---

## 1. Exact Analytical & Numerical Verification (`Stream III`)

For $q = q_\perp + q_\parallel$ and skew-orthogonal $J_V$ ($J_V^\top = -J_V, J_V^2 = -P_V$):
$$c = q_\perp^\top y, \quad a = q_\parallel^\top y, \quad b = (J_V q_\parallel)^\top y \implies S_\lambda(q, y) = \lambda_\perp c + \lambda_\parallel \sqrt{a^2 + b^2}.$$
- **Structural Exactness:** `jv_learned.validate()` error (`||J_sub + J_sub^T||, ||J_sub^2 + I||`) measures **`6.66e-16` (Gemma) / `4.63e-16` (Jina)**.
- **Angular Parity:** Closed-form `S(q, y)` matches 360-step explicit $\max_\theta q(\theta)^\top y$ to **`2.18e-06` (Gemma)** and **`4.94e-06` (Jina)** (`fusion_identities` checks `3600` angles `< 1e-4`), with invariant query norms $\|q_\parallel\|_2 = 0.250$, $\|q_\perp\|_2 = 0.968$ (Gemma) and $0.330, 0.942$ (Jina).

---

## 2. Multi-Role & Role-Specific Control Experiments (`1,520`-Vector Merged Pool)

Does preserving $q_\perp$ while rotating over $J_V$ discover connected roles of an entity without phase selection? Measuring **`Recall@5` across all 5 non-root roles** and **`Hit@1_any_role` (`ex_root` and `full_pool`)** on Gemma:

| Mechanism (`gemma300_q4`) | `eval_entity` (`R@5 / H1ex / wrE`) | `eval_template` (`R@5 / H1ex / H1full`) | `fresh_holdout` (`R@5 / H1ex / wrE`) |
|---|---:|---:|---:|
| `ordinary_cosine` | `0.000 / 0.000 / 0.000` | `0.000 / 0.000 / 0.000` | `0.125 / 0.000 / 0.000` |
| `global_canonical_projective_j0` | `0.000 / 0.000 / 0.000` | `0.000 / 0.000 / 0.000` | `0.125 / 0.000 / 0.000` |
| `active_subspace_only_projective` ($\sqrt{a^2+b^2}$) | `0.000 / 0.062 / 0.938` | `0.000 / 0.000 / 0.000` | `0.000 / 0.000 / 1.000` |
| `anchored_projective_learned_jv` ($c+\sqrt{a^2+b^2}$) | `0.000 / 0.000 / 0.000` | `0.000 / 0.000 / 0.000` | `0.119 / 0.000 / 0.000` |
| `anchored_projective_canon_jv` | `0.000 / 0.000 / 0.000` | `0.000 / 0.000 / 0.000` | `0.125 / 0.000 / 0.000` |
| `two_band_anchored_2_0_0_5` / `4_0_0_5` | `0.000 / 0.000 / 0.000` | `0.000 / 0.000 / 0.000` | `0.050–0.125 / 0.000 / 0.000–0.062` |
| `matched_real_local_rot_only` *(zero bias)* | `0.000 / 0.000 / 0.000` | `0.065 / 0.650 / 0.175` | `0.131 / 0.000 / 0.000` |
| **`matched_real_local_shift_rot_mean`** *(with $\bar b$)* | `0.000 / 0.000 / 0.000` | **`0.090 / 1.000 / 0.325`** | `0.150 / 0.000 / 0.000` |
| **`explicit_role_conditioned_mean_fr`** | `0.000 / 0.000 / 0.000` | **`0.090 / 1.000 / 0.325`** | `0.150 / 0.000 / 0.000` |
| `explicit_role_conditioned_sup_oracle` | `0.013 / 0.000 / 0.000` | `0.045 / 1.000 / 0.950` (`sup=0.025`) | `0.131 / 0.000 / 0.000` |

**Crucial Scientific Result:**
- Active-subspace-only projective ($\sqrt{a^2+b^2}$, dropping $c$) destroys entity identity (`93.8%–100%` `wrong_entity` on `eval_entity` & `fresh_holdout`).
- Anchored Projective preserves $q_\perp$ cleanly (`0%` `wrong_entity` at default weights), **yet fails to exit the source hemisphere (`H1_ex = 0.000` even on `eval_template`)**! Why: every entity has multiple `root_concept(E, tpl')` paraphrases in the pool whose active components sit near $\theta = 0$, whereas target role clusters (`impl..corr`) lie along an additive constant shift $\bar b_r$. Once $\bar b_r$ is included (`matched_real_local_shift_rot_mean`), `eval_template` jumps from `0.000 -> 1.000` `H1_ex` (and `0.650` even with real local rotation `rot_only`). Learned factual relations do **not** lie on a zero-bias complex phase orbit.

---

## 3. Native Acquisition & 3D `(c, a, b)` Polytope Economics (`H0-SCALE`, `5,040 x 768D`, `Streams III & IV`)

| Policy (`gemma300_q4` / `jina_v5_nano_q4f16`) | Provider / Mode | R@10 vs 3-Proj Exact | Cert | Viol | Mean Slack | Scans | Unique Refined | Warm (`p95`) µs |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| `exhaustive_3proj_anchored_f32` | `ColdExhaustiveF32 / Exact` | `1.000 / 1.000` | `1.000` | `0` | `0.000` | `3.0` | `5,040` | `10,892 / 11,822` (`11,066 / 12,832`) |
| **`tq4_anchored_static_m4_l20`** | **`ColdQuantizedTq4Empirical / FastEmpirical`** | **`1.000 / 1.000`** | `0.000` | `0` | `—` | **`4.0`** | **`32.5 / 34.7`** | **`1,265 / 1,240`** (`1,616 / 1,541`) |
| `tq4_anchored_static_m8_l20` | `ColdQuantizedTq4Empirical / FastEmpirical` | `1.000 / 1.000` | `0.000` | `0` | `—` | `8.0` | `35.2 / 37.7` | `2,524 / 2,803` (`2,868 / 3,372`) |
| `anchored_3d_polytope_m8_l40` *(precomp `cab`)* | `PrecomputedOverlaps / Certified` | `1.000 / 1.000` | `0.250 / 0.375` | **`0`** | `0.058` | `8.0` | `70.4 / 76.8` | `1,941 / 2,279` (`2,217 / 3,227`) |
| `anchored_3d_polytope_m8_l40_cold_f32` | `ColdExhaustiveF32 / Certified` | `1.000 / 1.000` | `0.250 / 0.375` | **`0`** | `0.058` | `8.0` | `70.4 / 76.8` | **`30,336 / 31,177`** (`30,676 / 33,182`) |

- Cold TQ4 4-angle anchored acquisition hits **`1.000` exact 3-projection Top-10 match in `1.24–1.27 ms`** (**`8.6x–9.5x` faster** than exhaustive 3-proj FP32 `10.89–11.82 ms`).
- The 3D `(c, a, b)` interval-polygon polytope solver is **provably sound (`0` violations across `100` random unit tests + all `48` `h0_scale` queries)**, while preserving explicit separation between precomputed `(c,a,b)` (`1.94–2.28 ms`), cold F32 scans (`30.34–31.18 ms`, uncompetitive), and unmounted `IndexedExactCandidateSlot` (`Err(UnsupportedProvider)`).
