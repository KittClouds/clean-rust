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

| Policy (`gemma300_q4` / `jina_v5_nano_q4f16`) | Rec@10 (Proj) | Cert Rate | Exact Refinements (% corpus) | Mean Latency (µs) | p95 (µs) | Bytes Read / Q (Quant + Exact) |
|---|---:|---:|---:|---:|---:|---:|
| `exhaustive_fp32_cosine` | `0.975 / 0.996` | `1.000` | `5,040 (100%)` | `3,739 / 3,690` | `3,999 / 3,737` | `0 + 15.48 MB` |
| `exhaustive_fp32_projective` | `1.000 / 1.000` | `1.000` | `5,040 (100%)` | `7,587 / 7,143` | `8,270 / 7,187` | `0 + 15.48 MB` |
| `polygon_fixed_m8_l20` (`F32`) | `1.000 / 1.000` | `1.000 / 1.000` | `110.0 / 108.3 (2.2%)` | `1,869 / 1,610` | `2,299 / 1,782` | `0 + 338 / 333 KB` |
| `polygon_greedy_f32_esc12` | **`1.000 / 1.000`** | **`1.000 / 1.000`** | **`44.0 / 44.3 (0.87%)`** | **`1,339 / 1,455`** | **`1,641 / 1,846`** | `0 + 135 / 136 KB` |
| `tq4_m8_empirical_shortlist` | `1.000 / 1.000` | `0.000` | `110.2 / 109.0 (2.2%)` | `2,685 / 2,330` | `3,121 / 2,588` | `15.64 MB + 338 KB` |
| `tq4_two_proj_residual_certified` | `1.000 / 1.000` | `1.000` | **`2,454 / 1,973 (48.7% / 39.1%)`** | **`8,903 / 7,649`** | `12,045 / 10,948` | `3.91 MB + 7.54 / 6.06 MB` |
| `tq4_int8_fp32_cascade` | `1.000 / 1.000` | `1.000` | `14.4 / 12.8 (0.29%)` | `10,821 / 9,191` | `12,568 / 9,574` | `3.91 MB + 3.91 MB` |
| `tq4_ordinary_cosine_top20` | `0.975 / 0.996` | `0.000` | `20.0 (0.40%)` | **`331 / 286`** | `434 / 379` | `1.96 MB + 61 KB` |
| `tq4_ordinary_cosine_certified` | `0.975 / 0.996` | `1.000` | `1,570 / 1,449 (31.2% / 28.8%)` | `4,081 / 3,848` | `5,300 / 4,904` | `1.96 MB + 4.82 / 4.45 MB` |

**Takeaway:** Empirical TQ4 shortlists (`tq4_ordinary_cosine_top20` at ~`0.3 ms`; `tq4_m8` at ~`2.3–2.7 ms` with `1.000` projective Top-10 match) remain the throughput champions, whereas **deterministic residual certification on 4-bit TQ4 destroys its speedup (`48.7%` / `31.2%` exact refinement)** due to `r_d ≈ 0.10`. By contrast, exact Polygon Intersection over F32/greedy cutting certifies **`100%`** with only **`44`** refined vectors (`0.87%` of corpus).
