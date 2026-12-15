# ORBITAL II · Aperture Atlas (`Stream A`)

**Scope:** Exact Polygon Aperture (`T15`), Adaptive Greedy Corner-Cutting Controller (`T16`), Hostile Populations, Native `.b4.phxq1` TQ4 Residual Census, Principal-Subspace Splits, and Release Economics (`5,040 x 768D` `h0_scale`).  
**Sources:** [`orbital_aperture_polygon_study.py`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/python/orbital_aperture_polygon_study.py), [`orbital_greedy_aperture.py`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/python/orbital_greedy_aperture.py), [`tq_census.rs`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/crates/orbital-harness-v2/src/tq_census.rs), [`t15_polygon_aperture_results.json`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/artifacts/t15_polygon_aperture_results.json), [`t16_greedy_aperture_results.json`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/artifacts/t16_greedy_aperture_results.json), and [`stream_a_tq_aperture_benchmarks.json`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/artifacts/stream_a_tq_aperture_benchmarks.json).

---

## 1. T15 · Exact Polygon vs Conservative Scalar Bound (`seed=20261215`, `256 x 5,040`)

Replacing the scalar max-half-gap bound with exact unit-disk polygon intersection $P \cap D_1$ eliminates zero-recall false positives (`false_cert_count = 0` across all 2,304 checks) and dramatically tightens asymmetric cone bounds:

| Distribution | Policy | Recall@10 | Scalar Cert | Polygon Cert | Mean Union | Slack Ratio (Scalar/Poly) |
|---|---|---:|---:|---:|---:|---:|
| `uniform_phase` | `uniform8_L20` | `0.9617` | `0.000` | `0.000` | `159.9` | `1.21x` (`0.0222 -> 0.0184`) |
| `uniform_phase` | `uniform16_L10` | `1.0000` | `0.996` | **`1.000`** | `135.2` | `1.44x` (`0.0121 -> 0.0084`) |
| `positive_cosine_cone` | `uniform8_L20` | `0.7242` | `0.000` | `0.000` | `121.9` | `2.89x` (`0.0585 -> 0.0202`) |
| `positive_cosine_cone` | `front8_nonuniform` | **`1.0000`** | `0.000` | **`1.000`** | `114.6` | **`32.54x`** (`0.1221 -> 0.0038`) |
| `concentrated_phase` | `front8_nonuniform` | `0.9918` | `0.000` | `0.023` | `103.6` | `3.95x` (`0.1038 -> 0.0263`) |

*(Note: original `/mnt/data/` sandbox files from chat pre-study notes `note_daec0bc136c54ae7`/`note_080d40a77f1f40a2` were reconstructed faithfully in Python with exact seed `20261215`, `256 x 5,040` checks, and verified unit-disk boundary/degenerate half-plane handling.)*

## 2. T16 · Adaptive Corner-Cutting Controller & Hostile Stress Populations

Starting from 4 cardinal directions (`L=10`) and iteratively shooting $\theta^* = \arg(v^*)$ or deepening near-duplicate directions (`< 3°`):

| Workload (`n=256`, `budget=160` unless noted) | Policy | Recall@10 (Idx / Tie) | Cert Rate | Unique Refined | Reqs | Reissued Entries | Escaped |
|---|---|---:|---:|---:|---:|---:|---:|
| `uniform_phase` | `corner_first` / `face_aware` | `1.0000 / 1.0000` | `1.0000` | `119.1` | `13.09` | `130.9` | `0%` |
| `concentrated_phase` | `corner_first` / `face_aware` | `1.0000 / 1.0000` | `1.0000` | `67.0` | `7.52` | `75.2` | `0%` |
| `positive_cosine_cone` | `corner_first` / `face_aware` | `1.0000 / 1.0000` | `1.0000` | `70.6` | `8.00` | `80.0` | `0%` |
| `bimodal_phase` | `corner_first` | `1.0000 / 1.0000` | `1.0000` | `81.8` | `9.58` | `95.8` | `0%` |
| `dense_near_ties` | `corner_first` | `1.0000 / 1.0000` | `0.9883` | `112.6` | `15.99` | `159.9` | `0%` |
| `boundary_exact_ties` | `corner_first` | `1.0000 / 1.0000` | `1.0000` | `143.9` | `16.00` | `160.0` | `0%` |
| `quantized_score_noise` | `corner_first` | `1.0000 / 1.0000` | `0.9922` | `123.1` | `13.73` | `137.3` | `0%` |
| `narrow_annulus_072_073` (`b=160`) | `corner_first` | `0.3207 / 0.3207` | **`0.0000`** | `160.0` | `16.00` | `160.0` | `0%` |
| `narrow_annulus_072_073` (`b=320`) | `corner_first` | `0.6391 / 0.6391` | **`0.0000`** | `320.0` | `32.00` | `320.0` | `0%` |
| `narrow_annulus_072_073` (`esc=12`) | `corner_first` | **`1.0000 / 1.0000`** | **`1.0000`** | `5040.0` | `12.00` | `120.0` | **`100%`** |

Zero monotonic bound violations (`0`) and zero false certificates (`0`) occurred across all runs. On every distribution tested, `face_aware` produced identical aggregates to `corner_first`.

## 3. Native TQ4 Residual Census (`.b4.phxq1`, Real `h0_scale`, `5,040 x 768D`)

Inspected directly against [`phoenix-turboquant`](file:///C:/code%20land/clean-rust/rust-native/phoenix-spikes/phoenix-turboquant) (`bits=4` Lloyd-Max after 2-round SplitMix/Hadamard orthogonal mixing; note `phoenix-turboquant` implements only `bits=2,4` so our `INT8` comparison uses a labeled greenfield scalar tier):

| Measurement | `gemma300_q4` | `jina_v5_nano_q4f16` |
|---|---:|---:|
| TQ4 `.b4.phxq1` archive size | `1,996,352 B` | `1,996,352 B` |
| TQ4 L2 reconstruction residual `r_d = ||d - d_hat||_2` (`p50` / `p95` / `max`) | `0.0965` / `0.1066` / `0.1249` | `0.0968` / `0.1073` / `0.1351` |
| TQ4 ADC LUT error `|q_rot . d_hat - adc|` (`p50` / `p95` / `max`) | `0.00106` / `0.00309` / `0.00741` | `0.00107` / `0.00320` / `0.00848` |
| Deterministic analytical LUT bound holds (`100%` of 120,960 pairs) | `true` | `true` |
| Greenfield INT8 L2 residual (`p50` / `p95` / `max`) | `0.0108` / `0.0127` / `0.0185` | `0.0093` / `0.0118` / `0.0152` |
| Top-32 PCA subspace variance captured | `66.25%` | `59.55%` |
| Query capture in top-32 PCA (`q` vs `J_0 q`) | **`39.81%` vs `5.55%`** | **`40.07%` vs `4.49%`** |
| Principal-split bound `p95` vs unpartitioned `p95` | `0.0743` vs `0.1066` | `0.0778` vs `0.1073` |

Notice the crucial finding predicted in Stream A's numerical warning: while `J_0 q` leaks ~`95%` outside corpus PCA `P`, the split still cuts `p95` bound ~`28–30%`. More decisively, actual TQ4 L2 residuals sit right near `~0.10`, making unpartitioned deterministic certification severely heavy.

## 4. Release Rust Acquisition Economics (`h0_scale`, 24 Answerable Queries, `Top-10`)

An accounting audit separated **precomputed-overlap solver runs** (`*_precomputed_ab_solver_only`, where 2D `ab = (q . d, Jq . d)` pairs are already materialized in RAM) from **true cold directional scans** (where directional vectors `qdir = cos(th) q + sin(th) Jq` must scan `5,040 x 768D` corpus representations cold inside the timer):

| Policy (`gemma300_q4` / `jina_v5_nano_q4f16`) | Rec@10 (Proj) | Cert Rate | Exact Refinements (% corpus) | Mean Latency (µs) | p95 (µs) | Bytes Read / Q (Quant + Exact) |
|---|---:|---:|---:|---:|---:|---:|
| `exhaustive_fp32_cosine` | `0.975 / 0.996` | `1.000` | `5,040 (100%)` | `3,754 / 3,778` | `4,065 / 3,838` | `0 + 15.48 MB` |
| `exhaustive_fp32_projective` | `1.000 / 1.000` | `1.000` | `5,040 (100%)` | **`7,326 / 7,448`** | `7,822 / 7,953` | `0 + 15.48 MB` |
| `polygon_fixed_m8_l20_precomputed_ab_solver_only` | `1.000 / 1.000` | `1.000 / 1.000` | `110.0 / 108.3 (2.2%)` | `2,015 / 1,733` | `2,362 / 1,925` | `0 + 82 / 82 KB` *(2D only)* |
| `polygon_greedy_f32_esc12_precomputed_ab_solver_only` | `1.000 / 1.000` | `1.000 / 1.000` | `44.0 / 44.3 (0.87%)` | `1,515 / 1,587` | `1,822 / 1,970` | `0 + 505 / 498 KB` *(2D only)* |
| `polygon_fixed_m8_l20_cold_f32_scans` (`8` cold scans) | `1.000 / 1.000` | `1.000 / 1.000` | `110.0 / 108.3 (2.2%)` | **`31,223 / 30,392`** | `32,548 / 31,415` | `0 + 124.20 / 124.20 MB` |
| `polygon_greedy_f32_cold_scans` (`6.38 / 6.42` scans) | `1.000 / 1.000` | `1.000 / 1.000` | `42.8 / 43.6 (0.85%)` | **`23,621 / 23,001`** | `26,594 / 26,347` | `0 + 96.25 / 94.97 MB` |
| **`polygon_greedy_tq4_cold_empirical`** (`6.58 / 6.46` TQ4 scans) | **`0.9875 / 0.9917`** | `0.000` *(emp.)* | **`45.5 / 43.8 (0.90% / 0.87%)`** | **`2,005 / 1,874`** | `2,623 / 2,402` | **`12.87 / 12.63 MB + 140 / 135 KB`** |
| `tq4_m8_empirical_shortlist` (`8` TQ4 scans) | `1.000 / 1.000` | `0.000` | `110.2 / 109.0 (2.2%)` | `2,473 / 2,355` | `2,831 / 2,606` | `15.64 MB + 338 / 335 KB` |
| `tq4_two_proj_residual_certified` | `1.000 / 1.000` | `1.000` | **`2,454 / 1,973 (48.7% / 39.1%)`** | **`8,799 / 7,259`** | `11,525 / 9,701` | `3.91 MB + 7.54 / 6.06 MB` |
| `tq4_int8_fp32_cascade` | `1.000 / 1.000` | `1.000` | `14.4 / 12.8 (0.29%)` | `11,000 / 10,494` | `13,357 / 13,191` | `3.91 MB + 3.91 / 3.89 MB` |
| `tq4_ordinary_cosine_top20` | `0.975 / 0.996` | `0.000` | `20.0 (0.40%)` | **`357 / 332`** | `581 / 472` | `1.96 MB + 61 KB` |
| `tq4_ordinary_cosine_certified` | `0.975 / 0.996` | `1.000` | `1,570 / 1,208 (31.2% / 24.0%)` | `4,010 / 3,636` | `5,210 / 5,472` | `1.96 MB + 4.82 / 3.71 MB` |

**Audited Takeaway:**
1. **Do NOT mistake solver-only polygon timings (`1.52–1.59 ms`) for a cold F32 speedup:** Because `*_cold_f32_scans` must scan `5,040 x 768D` FP32 vectors per direction, unindexed cold F32 polygon acquisition takes **`23.62 / 23.00 ms` (`3.1x–3.2x` slower than `exhaustive_fp32_projective` at `7.33 / 7.45 ms`)**, and if 2D `(a_i, b_i)` are already computed, direct `a_i.hypot(b_i)` takes microseconds.
2. **Greedy Polygon only wins cold when backed by an indexed sub-linear or quantized scanner (`polygon_greedy_tq4_cold_empirical`):** Scanning TQ4 via `VerifiedQuantizedIndex::search_into` cuts greedy cold latency to **`2.00 ms` (Gemma) / `1.87 ms` (Jina)** (`3.65x–3.98x` faster than exhaustive FP32), trimming refinements from `110.2 -> 45.5` (`~59%` reduction) and total bytes from `15.98 MB -> 13.01 MB` vs `tq4_m8_empirical_shortlist`, at `0.9875 / 0.9917` empirical Recall@10.
3. **Deterministic certification on 4-bit TQ4 still fails economically (`48.7%` / `39.1%` exact refinements, `8.80 / 7.26 ms`)** due to `r_d ≈ 0.10`.
