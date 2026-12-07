# DV-00A.3b-R · Computational Anatomy (`K3` vs `K4`), 11-Component State & `A5` Opportunity V2 (Stage R7)

**Primary Receipts:** `STAGE-R7-K3-K4-ANATOMY.json`, `FULL-PATH-RESOURCE-FRONTIER.json`, `RAW-BENCHMARK-RECEIPTS.json`, `STAGE-R7-A5-OPPORTUNITY-V2.json`, `ACQUISITION-RESOURCE-FRONTIER.json`

## 1. Stage R7.1 · `K3` vs `K4` Regression Diagnosis (`STAGE-R7-K3-K4-ANATOMY.json`)

- **Profiling Scope:** Wall-clock sub-stage decomposition on identical candidate streams (`hardware_pmu_counters_available: False` — hardware counters unavailable on this host, reported transparently rather than inferred).
- **Measured Root Cause (Zero Numerical Drift: `max_abs_logit_diff = 0.0`):**
  1. **Incomplete Compilation:** BOTH `K3` and `K4` execute the exact same `HashMap<u64, u32>` SipHash lookup per emitted feature (`13.0 ms` pure SipHash overhead on `W1_shortrun`, `57.8 ms` on `W10`!).
  2. **5× Slice Bounds Checks + Duplicate Buffer in `K4`:** On every HashMap hit, `K3` indexes `self.weights[fid]` (`Vec<[f32; 5]>`: `1` bounds check + statically checked 5-element array), whereas `K4` computes `off = fid * 5` and performs `5` separate bounds checks (`flat[off]..flat[off+4]`) on a duplicate `Vec<f32>` buffer.

| Workload | Cands | Emit Only (ms) | Emit + SipHash (ms) | `K3` (`Vec<[f32;5]>`) | `K4` (`Vec<f32>`) | `K4` vs `K3` | Parity Diff |
|---|---:|---:|---:|---:|---:|---:|---:|
| `W1_shortrun` | 13,872 | 4.07 | 17.07 | **33.15** | 35.43 | **`+6.9%`** | `0.0e+00` |
| `W10_nested_overlap_stress` | 51,231 | 10.62 | 68.46 | **139.85** | 157.65 | **`+12.7%`** | `0.0e+00` |
| `NL_CROSSNER_TECH` | 4,266 | 1.61 | 9.99 | **19.60** | 22.86 | **`+16.6%`** | `0.0e+00` |
| `NL_HIGH_DENSITY` | 6,792 | 3.55 | 20.69 | **41.15** | 45.60 | **`+10.8%`** | `0.0e+00` |
| `NL_WNUT_UGC_LOWER` | 5,807 | 1.79 | 9.76 | **18.65** | 22.65 | **`+21.4%`** | `0.0e+00` |

## 2. Stage R7.3 · Complete 11-Component Execution vs Development-Only State Accounting

| Component | Bytes | Exact KiB / MiB | Lifecycle Role |
|---|---:|---:|---|
| Shared feature inventory (`15,343` keys) | 184,116 B | 179.80 KiB | Execution capsule |
| Admission coefficients (`w_e`, `f32`) | 61,380 B | 59.94 KiB | Execution capsule |
| Conditional type coefficients (`W_t`, `f32`) | 245,520 B | 239.77 KiB | Execution capsule |
| Ontology support coefficients (`u`, `f32`, shared map!) | 61,380 B | 59.94 KiB | Execution capsule |
| Candidate generation state (`P6` BF5 + A1 + vocab) | 174,464 B | 170.38 KiB | Frozen perception |
| Boundary policy (`BC3`) + Calibration | 192 B | 0.19 KiB | Execution capsule |
| Serialized generation total | **553,100 B** | **540.14 KiB** | On-disk capsule |
| Activation scratch buffer | 65,536 B | 64.00 KiB | Transient runtime |
| **Active Execution State Total** | **793,100 B** | **774.51 KiB** | **Runtime footprint** |
| Training-only development cache (off runtime path) | 61,682,688 B | 58.83 MiB | Development only |

## 3. Stage R7.2 / R7.4 · Exact 6-Channel (`q+r+u`) `3×5×30` Full-Path Benchmarks

- **Host Isolation:** `PROVISIONAL_PARTIAL_ISOLATION` (`median_host_cpu_pct = 55.47%`; samples `[30.47, 55.47, 77.73]`) — timings strictly provisional.
- **Latency Gate (`AG-G13 FAIL` on `p50`, PASS on original `p95`):** `W1_shortrun` 6-channel `K3` measured **`p50 = 71.65 ms`** (exceeds `<= 50 ms`) and **`p95 = 85.40 ms`** (**PASSES** original owner `<= 100 ms`; exceeds stricter `<= 55 ms`), with `0` bound stops across all `48` cells.

| Workload | Bytes | Arm | Cands | Outs | p50 (ms) | p95 (ms) | p99 (ms) | Max (ms) |
|---|---:|---|---:|---:|---:|---:|---:|---:|
| `NL_CROSSNER_TECH` | 21,823 | `GEOM_6CH_K3_STREAMED_BC0` | 4,266 | 519 | 28.01 | 36.15 | 36.50 | 38.37 |
| `NL_CROSSNER_TECH` | 21,823 | `GEOM_6CH_K3_STREAMED_BC3` | 4,266 | 374 | 26.72 | 33.83 | 35.12 | 35.31 |
| `NL_CROSSNER_TECH` | 21,823 | `GEOM_6CH_K4_COMPILED_BC0` | 4,266 | 519 | 32.74 | 40.38 | 41.40 | 42.91 |
| `NL_CROSSNER_TECH` | 21,823 | `P0_A3_FROZEN` | 513 | 12 | 4.26 | 5.73 | 5.87 | 6.46 |
| `NL_ENTITY_FREE` | 32,746 | `GEOM_6CH_K3_STREAMED_BC0` | 3,085 | 117 | 16.43 | 21.22 | 22.17 | 22.58 |
| `NL_ENTITY_FREE` | 32,746 | `GEOM_6CH_K3_STREAMED_BC3` | 3,085 | 98 | 16.57 | 21.13 | 22.73 | 23.42 |
| `NL_ENTITY_FREE` | 32,746 | `GEOM_6CH_K4_COMPILED_BC0` | 3,085 | 117 | 16.60 | 20.89 | 22.52 | 24.37 |
| `NL_ENTITY_FREE` | 32,746 | `P0_A3_FROZEN` | 654 | 0 | 5.31 | 6.54 | 6.93 | 7.52 |
| `NL_GUM_NEWS` | 10,921 | `GEOM_6CH_K3_STREAMED_BC0` | 1,508 | 203 | 9.62 | 12.23 | 12.81 | 12.92 |
| `NL_GUM_NEWS` | 10,921 | `GEOM_6CH_K3_STREAMED_BC3` | 1,508 | 149 | 10.59 | 15.97 | 26.29 | 29.91 |
| `NL_GUM_NEWS` | 10,921 | `GEOM_6CH_K4_COMPILED_BC0` | 1,508 | 203 | 9.83 | 12.92 | 13.38 | 13.77 |
| `NL_GUM_NEWS` | 10,921 | `P0_A3_FROZEN` | 244 | 3 | 1.96 | 2.64 | 2.69 | 2.78 |
| `NL_HIGH_DENSITY` | 32,586 | `GEOM_6CH_K3_STREAMED_BC0` | 6,792 | 883 | 50.12 | 59.40 | 91.17 | 122.64 |
| `NL_HIGH_DENSITY` | 32,586 | `GEOM_6CH_K3_STREAMED_BC3` | 6,792 | 670 | 50.27 | 59.05 | 61.86 | 63.87 |
| `NL_HIGH_DENSITY` | 32,586 | `GEOM_6CH_K4_COMPILED_BC0` | 6,792 | 883 | 54.26 | 63.64 | 65.37 | 66.64 |
| `NL_HIGH_DENSITY` | 32,586 | `P0_A3_FROZEN` | 719 | 23 | 6.83 | 8.41 | 8.66 | 9.18 |
| `NL_LITBANK_NESTED` | 28,887 | `GEOM_6CH_K3_STREAMED_BC0` | 2,587 | 133 | 19.93 | 25.25 | 26.02 | 27.60 |
| `NL_LITBANK_NESTED` | 28,887 | `GEOM_6CH_K3_STREAMED_BC3` | 2,587 | 132 | 19.93 | 26.34 | 29.54 | 30.95 |
| `NL_LITBANK_NESTED` | 28,887 | `GEOM_6CH_K4_COMPILED_BC0` | 2,587 | 133 | 20.77 | 26.12 | 26.77 | 28.24 |
| `NL_LITBANK_NESTED` | 28,887 | `P0_A3_FROZEN` | 591 | 0 | 5.49 | 6.93 | 7.41 | 7.58 |
| `NL_WNUT_UGC_LOWER` | 32,730 | `GEOM_6CH_K3_STREAMED_BC0` | 5,807 | 376 | 26.10 | 31.14 | 33.84 | 35.17 |
| `NL_WNUT_UGC_LOWER` | 32,730 | `GEOM_6CH_K3_STREAMED_BC3` | 5,807 | 323 | 26.03 | 32.59 | 33.71 | 35.85 |
| `NL_WNUT_UGC_LOWER` | 32,730 | `GEOM_6CH_K4_COMPILED_BC0` | 5,807 | 376 | 26.32 | 34.16 | 35.52 | 37.06 |
| `NL_WNUT_UGC_LOWER` | 32,730 | `P0_A3_FROZEN` | 505 | 2 | 5.07 | 6.69 | 7.78 | 8.22 |
| `W0_mechanical_offsets` | 94 | `GEOM_6CH_K3_STREAMED_BC0` | 26 | 3 | 0.05 | 0.09 | 0.14 | 0.19 |
| `W0_mechanical_offsets` | 94 | `GEOM_6CH_K3_STREAMED_BC3` | 26 | 2 | 0.06 | 0.09 | 0.10 | 0.12 |
| `W0_mechanical_offsets` | 94 | `GEOM_6CH_K4_COMPILED_BC0` | 26 | 3 | 0.09 | 0.11 | 0.18 | 0.24 |
| `W0_mechanical_offsets` | 94 | `P0_A3_FROZEN` | 4 | 1 | 0.02 | 0.02 | 0.02 | 0.02 |
| `W10_nested_overlap_stress` | 159,398 | `GEOM_6CH_K3_STREAMED_BC0` | 51,231 | 1,424 | 179.48 | 215.60 | 246.66 | 343.31 |
| `W10_nested_overlap_stress` | 159,398 | `GEOM_6CH_K3_STREAMED_BC3` | 51,231 | 1,424 | 164.36 | 205.99 | 224.10 | 250.73 |
| `W10_nested_overlap_stress` | 159,398 | `GEOM_6CH_K4_COMPILED_BC0` | 51,231 | 1,424 | 193.30 | 223.47 | 238.19 | 243.94 |
| `W10_nested_overlap_stress` | 159,398 | `P0_A3_FROZEN` | 0 | 0 | 8.02 | 14.32 | 21.61 | 25.19 |
| `W1_shortrun` | 159,398 | `GEOM_6CH_K3_STREAMED_BC0` | 13,872 | 1,407 | 71.65 | 85.40 | 96.80 | 105.42 |
| `W1_shortrun` | 159,398 | `GEOM_6CH_K3_STREAMED_BC3` | 13,872 | 1,220 | 73.06 | 79.83 | 83.00 | 85.50 |
| `W1_shortrun` | 159,398 | `GEOM_6CH_K4_COMPILED_BC0` | 13,872 | 1,407 | 73.83 | 85.19 | 92.36 | 119.31 |
| `W1_shortrun` | 159,398 | `P0_A3_FROZEN` | 2,579 | 6 | 22.01 | 28.61 | 34.63 | 37.69 |
| `W2_diverse_1x` | 159,398 | `GEOM_6CH_K3_STREAMED_BC0` | 14,517 | 45 | 66.36 | 76.04 | 76.62 | 77.44 |
| `W2_diverse_1x` | 159,398 | `GEOM_6CH_K3_STREAMED_BC3` | 14,517 | 45 | 62.32 | 69.80 | 75.26 | 76.22 |
| `W2_diverse_1x` | 159,398 | `GEOM_6CH_K4_COMPILED_BC0` | 14,517 | 45 | 69.46 | 79.62 | 121.22 | 179.95 |
| `W2_diverse_1x` | 159,398 | `P0_A3_FROZEN` | 8,683 | 799 | 31.83 | 36.87 | 37.48 | 39.15 |
| `W7_ORIG_RUNON_25K` | 159,398 | `GEOM_6CH_K3_STREAMED_BC0` | 0 | 0 | 24.22 | 26.76 | 31.87 | 31.87 |
| `W7_ORIG_RUNON_25K` | 159,398 | `GEOM_6CH_K3_STREAMED_BC3` | 0 | 0 | 23.54 | 43.28 | 63.25 | 63.25 |
| `W7_ORIG_RUNON_25K` | 159,398 | `GEOM_6CH_K4_COMPILED_BC0` | 0 | 0 | 23.41 | 27.89 | 30.46 | 30.46 |
| `W7_ORIG_RUNON_25K` | 159,398 | `P0_A3_FROZEN` | 0 | 0 | 8.86 | 9.98 | 11.71 | 11.71 |
| `W9_entity_free_background` | 159,398 | `GEOM_6CH_K3_STREAMED_BC0` | 14,203 | 0 | 58.55 | 70.22 | 132.17 | 176.87 |
| `W9_entity_free_background` | 159,398 | `GEOM_6CH_K3_STREAMED_BC3` | 14,203 | 0 | 58.67 | 73.50 | 82.81 | 97.53 |
| `W9_entity_free_background` | 159,398 | `GEOM_6CH_K4_COMPILED_BC0` | 14,203 | 0 | 64.01 | 73.23 | 79.08 | 81.18 |
| `W9_entity_free_background` | 159,398 | `P0_A3_FROZEN` | 12,624 | 0 | 37.39 | 43.39 | 45.15 | 45.33 |

## 4. Stage R7.5 · `A5` Opportunity V2 (Exact-Equivalent vs Approximate Separation)

| Workload | `P6` Cands | Admitted | Rejected % | 5-Ch Score (ms) | Admitted-Only `U4` (ms) | `BC3` (ms) | Scoring Share |
|---|---:|---:|---:|---:|---:|---:|---:|
| `W1_shortrun` | 13,872 | 1,172 | **91.55%** | 28.65 | 2.49 | 0.04 | 46.1% |
| `NL_CROSSNER_TECH` | 4,266 | 399 | **90.65%** | 20.28 | 2.20 | 0.02 | 70.5% |
| `NL_ENTITY_FREE` | 3,085 | 100 | **96.76%** | 9.93 | 0.29 | 0.01 | 50.0% |
| `NL_GUM_NEWS` | 1,508 | 154 | **89.79%** | 6.29 | 0.73 | 0.01 | 66.5% |
| `NL_HIGH_DENSITY` | 6,792 | 706 | **89.61%** | 32.85 | 3.20 | 0.02 | 76.7% |
| `NL_LITBANK_NESTED` | 2,587 | 135 | **94.78%** | 11.97 | 0.61 | 0.01 | 63.9% |
| `NL_WNUT_UGC_LOWER` | 5,807 | 321 | **94.47%** | 15.84 | 0.82 | 0.01 | 66.9% |

- **Exact-Equivalent Simplifications (Zero Semantic Drift — Highest Immediate Priority):** (1) Replace `HashMap<u64, u32>` SipHash lookup with a compact open-addressed / sorted flat index (`13+ ms` saved on Shortrun alone); (2) Defer `4`-channel `W_t` accumulation until AFTER scalar `w_e` passes `q >= tau`, skipping `89.6%–96.8%` of type-channel multiplies with **0.0 semantic change** (exactly as admitted-only `U4` already proved at `2.49 ms`!).
- **Approximate Early Rejection (`A5` Cascade):** NOT implemented or authorized here; high final rejection (`91.55%`) motivates future research only after exact kernel cleanup.
