# ORBITAL · Fused Relational Query (`Stream I`)

**Modules:** [`warped_query.rs`](file:///C:/code%20land/clean-rust/experiments/orbital-fusion-01/crates/orbital-fusion/src/warped_query.rs), [`export_fusion_models.py`](file:///C:/code%20land/clean-rust/experiments/orbital-fusion-01/python/export_fusion_models.py), [`bench_stream1.rs`](file:///C:/code%20land/clean-rust/experiments/orbital-fusion-01/crates/orbital-fusion-harness/src/bench_stream1.rs)  
**Receipt:** [`stream1_warped_query_results.json`](file:///C:/code%20land/clean-rust/experiments/orbital-fusion-01/artifacts/stream1_warped_query_results.json)

---

## 1. Query-Side Factorization & Spectral Woodbury Metric (`W = (C_T + eta I)^{-1}`)

Using GF-II `train_dev` (`10` entities $\times$ `10` templates $\times$ `5` relations), within-entity template contrast covariance $C_T$ has exact nonzero rank **`450 < 768`** (`eff_rank = 47.53` Gemma, `65.84` Jina; $\eta = 0.05$). Consequently, `WoodburyMetricW` applies $W x = \eta^{-1} x - \sum_{k=0}^{r-1} \frac{\sigma_k}{\eta(\sigma_k+\eta)} (u_k^\top x) u_k$ with zero heap allocations inside `FusionWorkspace::prepare_into`:

| Prep Tier | Rank $r$ | Gemma Cold / Warm (µs) | Gemma $q_{\text{unit}}$ Rel Err | Jina Cold / Warm (µs) | Jina $q_{\text{unit}}$ Rel Err |
|---|---:|---:|---:|---:|---:|
| `dense_768x768` | `768` | `558.3 / 545.1` (`p95=641.2`) | `0.00e+00` | `567.9 / 546.4` (`p95=645.3`) | `0.00e+00` |
| `woodbury_full_exact` | `450` | `462.5 / 401.7` (`p95=494.8`) | `0.00e+00` | `697.6 / 400.7` (`p95=496.3`) | `0.00e+00` |
| `woodbury_rank64` | `64` | `71.6 / 72.7` (`p95=82.2`) | `1.28e-03` | `73.6 / 70.0` (`p95=74.1`) | `9.67e-04` |
| **`woodbury_rank32`** | **`32`** | **`52.4 / 48.8`** (`p95=74.8`) | `4.58e-03` | **`45.2 / 44.2`** (`p95=49.0`) | `2.71e-03` |
| `woodbury_rank16` | `16` | `31.7 / 33.4` (`p95=35.8`) | `1.03e-02` | `31.7 / 31.0` (`p95=32.7`) | `5.61e-03` |
| `no_w_transform_plus_twoband` | `0` | `21.0 / 19.7` (`p95=21.2`) | `3.79e-02` | `18.0 / 18.1` (`p95=17.9`) | `2.04e-02` |

`woodbury_rank32` reduces query-side transformation + $L_\lambda$ + $W$ + normalization latency **11.2x–12.4x** vs dense `768x768` while preserving `81.9%` (Gemma) / `73.9%` (Jina) of $C_T$ variance.

---

## 2. Candidate Norm Sidecar (`n_y = sqrt(y^T W y)`) & Unmodified TQ4 Sub-Millisecond Economics

On `h0_scale` (`5,040 x 768D`, existing unmodified `.b4.phxq1`), storing $n_y$:
- **`FP32` sidecar:** `20,160 B` (`4 B/item`), build time `1,551 / 1,590 ms`.
- **`FP16` (IEEE binary16) sidecar:** **`10,080 B`** (`2 B/item`), **`fp16_max_rel_err_vs_fp32 = 8.83e-04` (Gemma) / `8.82e-04` (Jina)** (`p95 = 8.40e-04 / 8.33e-04`), `rank32` max norm error vs exact `2.49e-03 / 1.23e-03`.

Complete end-to-end latency on `5,040 x 768D` `h0_scale` (all preparation + unmodified TQ4 search + rerank inside the timer):

| Policy | Woodbury | Depth $L$ | Gemma R@1 / R@10 vs Oracle | Gemma Cold / Warm (`p95`) µs | Jina R@1 / R@10 vs Oracle | Jina Cold / Warm (`p95`) µs |
|---|---|---:|---:|---:|---:|---:|
| `exhaustive_w_cosine_oracle` | `full_exact` | `5,040` | `1.000 / 1.000` | `4,275 / 4,163 (4,407)` | `1.000 / 1.000` | `4,124 / 4,088 (4,177)` |
| `ordinary_tq4_top20` | `none` | `20` | `0.208 / 0.188` | `1,142 / 288.5 (408.4)` | `0.167 / 0.113` | `364.2 / 274.5 (395.7)` |
| `fused_q_star_tq4_raw_num` | `rank32` | `20` | `0.792 / 0.904` | `338.6 / 322.2 (427.9)` | `0.917 / 0.917` | `343.7 / 305.5 (412.8)` |
| **`fused_q_star_tq4_sidecar_fp16`** | **`rank32`** | **`40`** | `0.833 / 0.921` | `551.4 / 323.7 (398.3)` | `0.917 / 0.925` | `339.3 / 316.4 (418.1)` |
| **`fused_q_star_tq4_exact_fp32_rerank`** | **`rank32`** | **`20`** | **`1.000 / 0.992`** | `450.2 / 329.6 (406.9)` | **`0.958 / 0.996`** | `320.3 / 338.4 (453.3)` |
| `fused_q_star_tq4_exact_fp32_rerank` | `rank32` | `40` | **`1.000 / 0.992`** | `381.6 / 363.7 (457.9)` | `0.958 / 0.996` | `363.3 / 339.8 (411.1)` |
| `fused_q_star_tq4_exact_fp32_rerank` | `full_exact` | `40` | **`1.000 / 1.000`** | `699.9 / 698.8 (794.8)` | **`1.000 / 1.000`** | `870.2 / 686.0 (751.5)` |

- **Sub-Millisecond Hypothesis Confirmed:** `woodbury_rank32` + unmodified `.b4.phxq1` `L=20..40` + FP16 sidecar runs in **`322–328 µs` (Gemma) / `306–316 µs` (Jina)** with ZERO exact corpus reads, and exact FP32 top-`20..40` rerank runs in **`330–364 µs`** at `0.992–0.996` R@10 oracle agreement (**`11.5x–12.6x` faster than exhaustive $s_W$**).

---

## 3. All 10 Independent Stream I Task Arms (`1,520`-Vector Merged Pool, Source Kept in Pool)

Using `raw` unmodified `.b4.phxq1` (`merged_eval_{model}.b4.phxq1`, `two_band = (2.0, 0.5)`, `Hit@1_entity_role` with `root_concept` retained):

| Arm (`gemma300_q4`) | `eval_entity` (`stayed_root / wrE`) | `eval_campaign` | `eval_template` | `eval_natural` | `fresh_holdout` | Mean Latency |
|---|---|---:|---:|---:|---:|---:|
| `arm01_ordinary_cosine_exhaustive` | `0.000 (1.00 / 0.00)` | `0.000` | `0.000` | `0.000` | `0.000 (1.00 / 0.00)` | `1,112 µs` |
| `arm02_ordinary_tq4_top20` | `0.000 (1.00 / 0.00)` | `0.000` | `0.000` | `0.000` | `0.000 (1.00 / 0.00)` | `161 µs` |
| `arm03_local_transform_only` | `0.000 (1.00 / 0.00)` | `0.000` | `0.810` | `0.000` | `0.000 (1.00 / 0.00)` | `1,113 µs` |
| `arm04_two_band_only` | `0.000 (1.00 / 0.00)` | `0.000` | `0.000` (`r=0.80`) | `0.000` | `0.000 (1.00 / 0.00)` | `1,112 µs` |
| `arm05_metric_w_only_oracle` | `0.000 (1.00 / 0.00)` | `0.000` | `0.000` | `0.000` | `0.000 (1.00 / 0.00)` | `1,504 µs` |
| `arm06_transform_plus_two_band` | `0.388 (0.39 / 0.15)` | `0.588` | `0.945` | `0.000` | **`0.375`** `(0.46 / 0.16)` | `1,117 µs` |
| `arm07_transform_plus_w` | `0.000 (1.00 / 0.00)` | `0.000` | `0.785` | `0.000` | `0.000 (1.00 / 0.00)` | `1,529 µs` |
| `arm08_complete_fusion_tq4_raw_num_top20` | `0.388 (0.36 / 0.14)` | **`0.600`** | `0.940` | `0.000` | `0.344 (0.53 / 0.13)` | `543 µs` |
| `arm09a_complete_fusion_tq4_sidecar_fp16_l40` | `0.388 (0.39 / 0.14)` | **`0.600`** | `0.940` | `0.000` | `0.338 (0.53 / 0.13)` | `555 µs` |
| `arm09c_complete_fusion_tq4_exact_rerank_l40` | **`0.388 (0.39 / 0.15)`** | **`0.600`** | **`0.945`** | `0.000` | **`0.350`** `(0.51 / 0.14)` | **`612 µs`** |
| `arm10_exhaustive_weighted_cosine_oracle` | `0.388 (0.39 / 0.15)` | `0.600` | `0.945` | `0.000` | `0.350 (0.51 / 0.14)` | `1,560 µs` |

- **Exact Attribution:** `transform + two_band` drives practically the entire accuracy rescue over `root_concept`; `W` adds `+1.25 pp` on `eval_campaign` (`0.588 -> 0.600`) while slightly trailing unweighted on `fresh_holdout` (`0.350 vs 0.375`). On `jina_v5_nano_q4f16`, `arm09a..10` reach `0.895–0.900` on `eval_template` (`0.081–0.094` `fresh_holdout`, `0.025` `eval_entity`, `0.062` `eval_campaign`).
