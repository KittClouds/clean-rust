# DV-00A.3b-L · Physical Economics, 11-Component State & A5 Opportunity Atlas (Stages L10–L11)

**Campaign:** `discovery-virus-dv-00a-03b-linguistic-acquisition-v01`  
**Primary Receipts:** `FULL-PATH-RESOURCE-FRONTIER.json`, `RAW-BENCHMARK-RECEIPTS.json`, `artifacts/receipts/STAGE-L11-A5-OPPORTUNITY.json`

## 1. Stage L10 · 11-Component Functional State Breakdown (`RV-G10 PASS`)

| Component | Retained Bytes | Share |
|---|---:|---:|
| `vocab_bytes` | 35,200 B | 2.33% |
| `feature_inventory_bytes` | 251,376 B | 16.67% |
| `entity_head_bytes` | 167,592 B | 11.12% |
| `type_head_bytes` | 670,368 B | 44.47% |
| `ontology_head_bytes` | 177,632 B | 11.78% |
| `bc3_state_bytes` | 0 B | 0.00% |
| `pattern_inventory_bytes` | 8,192 B | 0.54% |
| `boundary_field_bytes` | 131,072 B | 8.69% |
| `calibration_bytes` | 128 B | 0.01% |
| `activation_bytes` | 65,536 B | 4.35% |
| `provenance_bytes` | 512 B | 0.03% |
| **Total Functional State** | **1,507,608 B (1.44 MiB)** | **100.00%** |

## 2. Full-Path Isolated Process Benchmarks (`3 fresh processes × 5 warmups × 30 reps = 90 obs/case`)

- **Host Isolation Status:** `PROVISIONAL_PARTIAL_ISOLATION` (`median_host_cpu_pct = 28.12%`; per-process samples: `[24.22, 28.12, 32.03]` — exceeds strict `<= 15%` quiet-host ceiling, so timings are strictly labelled provisional).
- **Adversarial & Bound Verification:** `0 / 60` workload-arm cells hit the execution time bound (`W7_ORIG_RUNON_25K` completed in `16.45–18.55 ms` p50 with `0` candidates).

| Workload | Bytes | Arm | Cands | Outputs | p50 (ms) | p95 (ms) | Allocs | Peak WS (MiB) |
|---|---:|---|---:|---:|---:|---:|---:|---:|
| `NL_CROSSNER_TECH` | 21,823 | `P0_A3_FROZEN` | 513 | 12 | 3.98 | 4.84 | 3,146 | 236.5 |
| `NL_CROSSNER_TECH` | 21,823 | `WINNING_NAT_K3_STREAMED_BC0` | 4,273 | 1,442 | 32.23 | 37.86 | 5,194 | 236.5 |
| `NL_CROSSNER_TECH` | 21,823 | `WINNING_NAT_K4_COMPILED_BC0` | 4,273 | 1,442 | 35.30 | 40.46 | 5,194 | 236.5 |
| `NL_CROSSNER_TECH` | 21,823 | `WINNING_NAT_K4_COMPILED_BC3` | 4,273 | 774 | 36.33 | 41.62 | 5,203 | 236.5 |
| `NL_ENTITY_FREE` | 32,746 | `P0_A3_FROZEN` | 656 | 0 | 4.63 | 5.65 | 4,283 | 236.5 |
| `NL_ENTITY_FREE` | 32,746 | `WINNING_NAT_K3_STREAMED_BC0` | 3,091 | 236 | 19.71 | 27.92 | 8,143 | 236.5 |
| `NL_ENTITY_FREE` | 32,746 | `WINNING_NAT_K4_COMPILED_BC0` | 3,091 | 236 | 20.63 | 23.61 | 8,143 | 236.5 |
| `NL_ENTITY_FREE` | 32,746 | `WINNING_NAT_K4_COMPILED_BC3` | 3,091 | 174 | 20.10 | 23.50 | 8,150 | 236.5 |
| `NL_GUM_NEWS` | 10,921 | `P0_A3_FROZEN` | 244 | 3 | 1.76 | 2.58 | 1,562 | 236.5 |
| `NL_GUM_NEWS` | 10,921 | `WINNING_NAT_K3_STREAMED_BC0` | 1,508 | 383 | 10.07 | 11.63 | 2,825 | 236.5 |
| `NL_GUM_NEWS` | 10,921 | `WINNING_NAT_K4_COMPILED_BC0` | 1,508 | 383 | 9.91 | 12.76 | 2,825 | 236.5 |
| `NL_GUM_NEWS` | 10,921 | `WINNING_NAT_K4_COMPILED_BC3` | 1,508 | 253 | 10.89 | 13.33 | 2,832 | 236.5 |
| `NL_HIGH_DENSITY` | 32,586 | `P0_A3_FROZEN` | 723 | 23 | 5.52 | 7.27 | 4,840 | 236.5 |
| `NL_HIGH_DENSITY` | 32,586 | `WINNING_NAT_K3_STREAMED_BC0` | 6,802 | 2,779 | 51.52 | 61.39 | 7,831 | 236.5 |
| `NL_HIGH_DENSITY` | 32,586 | `WINNING_NAT_K4_COMPILED_BC0` | 6,802 | 2,779 | 57.59 | 68.77 | 7,831 | 236.5 |
| `NL_HIGH_DENSITY` | 32,586 | `WINNING_NAT_K4_COMPILED_BC3` | 6,802 | 1,377 | 59.99 | 66.71 | 7,841 | 236.5 |
| `NL_LITBANK_NESTED` | 28,887 | `P0_A3_FROZEN` | 592 | 0 | 4.21 | 5.94 | 2,741 | 236.5 |
| `NL_LITBANK_NESTED` | 28,887 | `WINNING_NAT_K3_STREAMED_BC0` | 2,591 | 204 | 20.42 | 25.41 | 6,916 | 236.5 |
| `NL_LITBANK_NESTED` | 28,887 | `WINNING_NAT_K4_COMPILED_BC0` | 2,591 | 204 | 21.97 | 26.21 | 6,916 | 236.5 |
| `NL_LITBANK_NESTED` | 28,887 | `WINNING_NAT_K4_COMPILED_BC3` | 2,591 | 176 | 23.37 | 27.56 | 6,923 | 236.5 |
| `NL_WNUT_UGC_LOWER` | 32,730 | `P0_A3_FROZEN` | 505 | 2 | 3.13 | 4.49 | 4,186 | 236.5 |
| `NL_WNUT_UGC_LOWER` | 32,730 | `WINNING_NAT_K3_STREAMED_BC0` | 5,813 | 633 | 28.95 | 34.84 | 8,409 | 236.5 |
| `NL_WNUT_UGC_LOWER` | 32,730 | `WINNING_NAT_K4_COMPILED_BC0` | 5,813 | 633 | 32.73 | 38.62 | 8,409 | 236.5 |
| `NL_WNUT_UGC_LOWER` | 32,730 | `WINNING_NAT_K4_COMPILED_BC3` | 5,813 | 429 | 32.58 | 40.80 | 8,417 | 236.5 |
| `W0_mechanical_offsets` | 94 | `P0_A3_FROZEN` | 4 | 1 | 0.01 | 0.01 | 34 | 236.5 |
| `W0_mechanical_offsets` | 94 | `WINNING_NAT_K3_STREAMED_BC0` | 26 | 2 | 0.06 | 0.10 | 68 | 236.5 |
| `W0_mechanical_offsets` | 94 | `WINNING_NAT_K4_COMPILED_BC0` | 26 | 2 | 0.05 | 0.11 | 68 | 236.5 |
| `W0_mechanical_offsets` | 94 | `WINNING_NAT_K4_COMPILED_BC3` | 26 | 2 | 0.05 | 0.10 | 69 | 236.5 |
| `W10_nested_overlap_stress` | 159,398 | `P0_A3_FROZEN` | 0 | 0 | 4.61 | 5.32 | 44 | 236.5 |
| `W10_nested_overlap_stress` | 159,398 | `WINNING_NAT_K3_STREAMED_BC0` | 51,231 | 8,534 | 218.62 | 236.37 | 9,589 | 236.5 |
| `W10_nested_overlap_stress` | 159,398 | `WINNING_NAT_K4_COMPILED_BC0` | 51,231 | 8,534 | 239.01 | 256.53 | 9,589 | 236.5 |
| `W10_nested_overlap_stress` | 159,398 | `WINNING_NAT_K4_COMPILED_BC3` | 51,231 | 4,265 | 241.10 | 262.31 | 9,601 | 236.5 |
| `W1_shortrun` | 159,398 | `P0_A3_FROZEN` | 3,745 | 45 | 17.92 | 22.35 | 9,635 | 236.5 |
| `W1_shortrun` | 159,398 | `WINNING_NAT_K3_STREAMED_BC0` | 13,962 | 1,002 | 66.07 | 74.91 | 29,512 | 236.5 |
| `W1_shortrun` | 159,398 | `WINNING_NAT_K4_COMPILED_BC0` | 13,962 | 1,002 | 70.45 | 79.39 | 29,512 | 236.5 |
| `W1_shortrun` | 159,398 | `WINNING_NAT_K4_COMPILED_BC3` | 13,962 | 945 | 72.03 | 78.93 | 29,521 | 236.5 |
| `W2_diverse_1x` | 159,398 | `P0_A3_FROZEN` | 8,653 | 798 | 27.03 | 32.98 | 46 | 236.5 |
| `W2_diverse_1x` | 159,398 | `WINNING_NAT_K3_STREAMED_BC0` | 14,531 | 581 | 64.46 | 72.35 | 15,259 | 236.5 |
| `W2_diverse_1x` | 159,398 | `WINNING_NAT_K4_COMPILED_BC0` | 14,531 | 581 | 67.41 | 75.19 | 15,259 | 236.5 |
| `W2_diverse_1x` | 159,398 | `WINNING_NAT_K4_COMPILED_BC3` | 14,531 | 570 | 65.53 | 74.04 | 15,268 | 236.5 |
| `W7_ORIG_RUNON_25K` | 159,398 | `P0_A3_FROZEN` | 0 | 0 | 5.04 | 6.03 | 38 | 236.5 |
| `W7_ORIG_RUNON_25K` | 159,398 | `WINNING_NAT_K3_STREAMED_BC0` | 0 | 0 | 18.55 | 20.82 | 25,754 | 236.5 |
| `W7_ORIG_RUNON_25K` | 159,398 | `WINNING_NAT_K4_COMPILED_BC0` | 0 | 0 | 16.79 | 18.89 | 25,754 | 236.5 |
| `W7_ORIG_RUNON_25K` | 159,398 | `WINNING_NAT_K4_COMPILED_BC3` | 0 | 0 | 16.45 | 19.24 | 25,754 | 236.5 |
| `W9_entity_free_background` | 159,398 | `P0_A3_FROZEN` | 12,624 | 0 | 37.17 | 40.86 | 49 | 236.5 |
| `W9_entity_free_background` | 159,398 | `WINNING_NAT_K3_STREAMED_BC0` | 14,203 | 0 | 64.95 | 74.27 | 17,975 | 236.5 |
| `W9_entity_free_background` | 159,398 | `WINNING_NAT_K4_COMPILED_BC0` | 14,203 | 0 | 69.67 | 76.66 | 17,975 | 236.5 |
| `W9_entity_free_background` | 159,398 | `WINNING_NAT_K4_COMPILED_BC3` | 14,203 | 0 | 69.01 | 76.23 | 17,975 | 236.5 |

- **Latency Gate Verdict (`RV-G11 FAIL`):** `W1_shortrun` `K3` measured **`p50 = 66.07 ms`, `p95 = 74.91 ms`** (exceeding `<= 45 ms / <= 55 ms`), vs frozen `P0_A3_FROZEN` at `17.92 ms / 22.35 ms`. Natural panels scale cleanly with candidate density (`10.07 ms` on `10.9 KiB` `NL_GUM_NEWS` up to `51.52 ms` on `32.6 KiB` `NL_HIGH_DENSITY` with `6,802` candidates).

## 3. Stage L11 · Quantified `A5` Early-Rejection Opportunity Atlas (Measurement Only — No `A5` Implemented)

| Workload | Bytes | `P6` Cands | Admitted | Rejected % | Tokenize (ms) | `P6` Propose (ms) | `P6` Share | `K3` Score (ms) | Scoring Share |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `W1_shortrun` | 159,398 | 13,872 | 891 | **93.58%** | 7.38 | 27.92 | 32.6% | **49.91** | **58.2%** |
| `NL_CROSSNER_TECH` | 21,823 | 4,266 | 1,392 | **67.37%** | 1.22 | 5.38 | 14.8% | **29.67** | **81.4%** |
| `NL_ENTITY_FREE` | 32,746 | 3,085 | 218 | **92.93%** | 1.96 | 7.78 | 32.7% | **13.92** | **58.6%** |
| `NL_GUM_NEWS` | 10,921 | 1,508 | 363 | **75.93%** | 0.47 | 2.68 | 21.9% | **9.03** | **73.8%** |
| `NL_HIGH_DENSITY` | 32,586 | 6,792 | 2,641 | **61.12%** | 1.70 | 8.22 | 14.4% | **46.90** | **82.2%** |
| `NL_LITBANK_NESTED` | 28,887 | 2,587 | 181 | **93.00%** | 1.46 | 6.88 | 26.6% | **17.39** | **67.3%** |
| `NL_WNUT_UGC_LOWER` | 32,730 | 5,807 | 573 | **90.13%** | 1.78 | 7.59 | 20.6% | **27.35** | **74.1%** |

**Stage L11 Engineering Conclusion:** Candidate scoring accounts for **`58.2%` to `82.2%`** of full-path latency across all 7 workloads (`49.91 ms` on `W1_shortrun`, `46.90 ms` on `NL_HIGH_DENSITY`, `29.67 ms` on `NL_CROSSNER_TECH`), while **`61.1%` to `93.6%`** of `P6` candidates are ultimately rejected (`93.58%` on `W1_shortrun`, `92.93%` on `NL_ENTITY_FREE`, `93.00%` on `NL_LITBANK_NESTED`, `90.13%` on `NL_WNUT_UGC_LOWER`). Because `K3`/`K4` currently performs `HashMap<u64, u32>` SipHash lookups for ~60 sparse features per candidate across `20,948` features, a two-stage bounded `A5` cascade (cheap fast-reject filter + dense/perfect-hash table) directly targets the dominant `58%–82%` latency bottleneck.
