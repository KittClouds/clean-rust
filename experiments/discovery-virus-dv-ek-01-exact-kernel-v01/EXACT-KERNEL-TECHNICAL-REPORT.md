# DV-EK-01 Exact Kernel Technical Report (`EK0–EK6`)

- **Campaign:** `discovery-virus-dv-ek-01-exact-kernel-v01`
- **Authorization:** `OWNER_GO__EXACT_RECOGNITION_KERNEL__SEMANTIC_PRESERVATION`
- **Qualification:** `HOLD`
- **Host Isolation Status:** `PROVISIONAL_PARTIAL_ISOLATION` (median host CPU `37.81%`)
- **Semantic Parity:** `PASS` (`0` decision/occurrence/boundary/nested/type/OOO/ordering mismatches; max logit diff `0.000e0`)

## 1. Independent Effect Separation (`W1_shortrun`, 90 obs/cell)

| Effect | Comparison | Full-Path `p50` (ms) | Kernel-Only `p50` (ms) | Kernel Speedup | Full-Path Speedup |
| --- | --- | ---: | ---: | ---: | ---: |
| **Frozen Baseline** | `A0_PARENT_K3_BC0` | 81.312 | 42.818 | 1.00× | 1.00× |
| **EK1 Lookup only (`EK-K2`)** | `A3_EK1_OPENADDR_FULL_BC0` | 51.985 | 15.219 | 2.81× | 1.56× |
| **EK1 Lookup only (`EK-K3`)** | `A4_EK1_DENSE_FULL_BC0` | 61.449 | 23.190 | 1.85× | 1.32× |
| **EK2 Deferral only** (SipHash) | `A5_EK2_SIPHASH_DEF_FR2_BC0` | 77.890 | 40.413 | 1.06× | 1.04× |
| **Winner (`EK-K2 + DEF + FR3`)** | `A9_EK_FINAL_OPENADDR_DEF_FR3_BC0` | 47.682 | 9.270 | **4.62×** | **1.71×** |
| **Combined (`EK-K3 + DEF + FR3`)** | `A10_EK_FINAL_DENSE_DEF_FR3_BC0` | 46.484 | 9.844 | 4.35× | 1.75× |
| **Frozen Baseline (`BC3`)** | `A1_PARENT_K3_BC3` | 75.385 | 37.207 | 1.00× | 1.00× |
| **Combined (`BC3`)** | `A11_EK_FINAL_DENSE_DEF_FR3_BC3` | 48.856 | 10.747 | 3.46× | 1.54× |
| **Post-BC3 Defer (`BC3`)** | `A12_EK_POSTBC3_DENSE_FR3_BC3` | 46.746 | 10.764 | 3.46× | 1.61× |

## 2. Across All 6 Workloads (`A0_PARENT_K3_BC0` vs `A9_EK_FINAL_OPENADDR_DEF_FR3_BC0`)

| Workload | Baseline Kernel `p50` (ms) | Final Kernel `p50` (ms) | Kernel Speedup | Baseline Full `p50` (ms) | Final Full `p50` (ms) | Best Full Speedup |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `W1_shortrun` | 42.818 | 9.270 | **4.62×** | 81.312 | 47.682 | **1.71×** |
| `NL_HIGH_DENSITY` | 54.687 | 8.580 | **6.37×** | 63.600 | 17.541 | **3.63×** |
| `NL_CROSSNER_TECH` | 29.958 | 4.734 | **6.33×** | 36.202 | 10.640 | **3.40×** |
| `NL_WNUT_UGC_LOWER` | 26.826 | 4.504 | **5.96×** | 36.137 | 14.082 | **2.57×** |
| `W7_ORIG_RUNON_25K` | 0.001 | 0.425 | **0.00×** | 29.063 | 28.605 | **1.02×** |
| `W7B_ENTITY_RUNON_25K` | 249.764 | 45.629 | **5.47×** | 279.459 | 79.356 | **3.52×** |

## 3. Empirical Scientific Findings (Unsuccessful Controls Preserved)

1. **`EK-K2` verified Mix64 open-addressed flat probing beats `EK-K3` hybrid branching:** `EK-K2` delivers `2.60×–2.85×` pure lookup speedup with `max_probe_len = 9` and `0` collisions/merges, outperforming `EK-K3` (`1.81×–1.92×`, whose branch check + `20.2%` unary dense slice overhead slows the `79.8%` pair fallback). `EK-K1` sorted binary search regressed (`0.93×–0.96×`) due to random cache misses.
2. **`FR3` shared doc unary cache crushes context re-hashing, while `FR1` doc-retained `Vec`s regress:** Pre-extracting per-candidate `Vec<(u32, f32)>` (`FR1`) added `23,738` allocations (`13.07 MB` on `W1`) and slowed execution to `0.75×`, whereas `FR3` (`14` allocs) preserves exact floating-point addition order while cutting `W1`/`NL_*`/`W7B` kernel time `4.5×–6.7×`.
3. **Why `W7_ORIG_RUNON_25K` vs `W7B_ENTITY_RUNON_25K` matters:** `W7_ORIG_RUNON_25K` produces `0` `P6` candidates, whereas `W7B_ENTITY_RUNON_25K` yields `52,782` candidates (`8,444` admitted), proving `EK-K2 + DEF + FR3` achieves `~6×` kernel speedup even under dense entity-bearing run-on text.
4. **Amdahl & Diagnostic contracts:** Full-path speedups are bounded by `P6` proposal + tokenization (`SUBSTAGE-AND-MEMORY-FRONTIER.json`). `DiagnosticAll6Ch` preserves full 6-channel evaluation with `0` diffs.
