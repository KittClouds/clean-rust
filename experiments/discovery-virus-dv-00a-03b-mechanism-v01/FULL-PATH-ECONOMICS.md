# Full-Path Computational Economics Report (`Stage M10 · W0..W10 · GA-G9 FAIL`)

**Receipts:** [RESOURCE-FRONTIER.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/RESOURCE-FRONTIER.json) · [RAW-BENCHMARK-RECEIPTS.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/RAW-BENCHMARK-RECEIPTS.json)  
**Gate Verdict:** **`GA-G9 = FAIL`** (`GA-H11 = NOT_SUPPORTED`) · **Isolation:** `PROVISIONAL_PARTIAL_ISOLATION` (`3` CPU windows: `min 43.95%`, `med 47.61%`, `max 53.51%`)

## 1. End-to-End `W1_shortrun` Timing Frontier (`159,398 B`, `90` Obs/Case)

| Execution Arm | Cands | Outputs | p50 (ms) | p95 (ms) | Allocs | Alloc Bytes | Peak WS (MB) | `50/100 ms` Status |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| `P0_A3_FROZEN` | `3,787` | `1,384` | `18.650` | `21.616` | `9,650` | `3,063,410` | `29.79` | PASS (parent floor) |
| `P6_B02_M0_FROZEN` | `14,172` | `1,647` | `50.364` | `72.422` | `29,552` | `8,617,042` | `29.79` | Margin (`+0.36 ms`) |
| `P6_B02_M2_STREAMED_K3` | `14,172` | `1,414` | `53.709` | `71.643` | `29,550` | `8,594,198` | `29.79` | p50 `> 50 ms` (`GA-G9 FAIL`) |
| `P6_B02_M2_COMPILED_K4` | `14,172` | `1,414` | `61.789` | `79.620` | `29,562` | `8,598,230` | `29.79` | p50 `> 50 ms` (`GA-G9 FAIL`) |
| `P6_B02_M2_BC3_FULL_K4` | `14,172` | `1,414` | **`69.900`** | **`79.608`** | `29,564` | `8,598,842` | `29.79` | **FAIL p50** (PASS p95 `<= 100`) |

## 2. Adversarial & Stress Workloads (`W0..W10` + Preserved `W7_ORIG_RUNON_25K`)

| Workload | Bytes | Cands (`P6`) | `M0_FROZEN` p50 | `STREAMED_K3` p50 | `BC3_FULL_K4` p50 | `stopped_by_bound` |
|---|---:|---:|---:|---:|---:|---|
| `W0_mechanical_offsets` | `142` | `28` | `0.033` | `0.045` | `0.045` | `false` |
| `W2_diverse_1x` | `159,398` | `14,580` | `45.806` | `58.194` | `50.382` | `false` |
| `W3_diverse_2x` | `318,796` | `27,979` | `87.543` | `105.992` | `110.036` | `false` |
| `W4_diverse_4x` | `637,592` | `58,317` | `194.187` | `225.654` | `237.028` | `false` |
| `W5_trigger_flood` | `159,398` | `19,925` | `58.145` | `75.385` | `78.434` | `false` |
| `W6_repeated_bucket` | `159,398` | `30,964` | `88.701` | `98.516` | `105.687` | `false` |
| **`W7_ORIG_RUNON_25K`** | `159,398` | `29,701` | `60.586` | `60.544` | `60.990` | **`true` (all 5 arms)** |
| `W7_long_sent_delimiter` | `159,398` | `22,842` | `180.514` | `193.571` | `216.005` | `false` |
| `W8_high_oov_first_contact` | `159,398` | `25,577` | `71.439` | `85.493` | `97.005` | `false` |
| `W9_entity_free_background` | `159,398` | `26,805` | `89.242` | `118.133` | `122.425` | `false` |
| `W10_nested_overlap_stress` | `159,398` | `44,447` | `150.242` | `182.804` | `219.743` | `false` |

**Diagnosis:** While kernel scoring itself (`K3 = 5.66 ms` on BF5) is allocation-free and fast, combined `P6_B02` extraction (`14,172` Shortrun candidates, `29,550` allocs / `8.59 MB`) plus generalized `Lane 6` + `BC3` scoring exceeds `50 ms` p50 under `47.61%` background CPU (`69.90 ms`). Stress bottlenecks are candidate density (`44,447` overlaps in `W10` -> `219.74 ms`) and `22,842`-cand long-sentence extraction (`W7_long_sent_delimiter` -> `216.00 ms`), motivating **A5 selective execution / cheap candidate triage** next.
