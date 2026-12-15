# DV-00A.2 First-Contact & Computational Economics (`FIRST-CONTACT-ECONOMICS`)

**Campaign:** `discovery-virus-dv-00a-02-contextual-field-v01`  
**Receipts:** [`bench-summary.json`](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-02-contextual-field-v01/artifacts/receipts/bench-summary.json), [`RESOURCE-FRONTIER.json`](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-02-contextual-field-v01/RESOURCE-FRONTIER.json)  
**Measurement Boundary:** End-to-end single-threaded CPU execution from raw UTF-8 `&[u8]`/`&str` in memory through preprocessing, candidate generation, `C0..C4` feature evaluation, discrimination, and materialized `Vec<MaterializedProvisional>` output. Zero cached document-derived features between repetitions. `3` fresh processes × `5` warm-ups × `30` measured repetitions (`90` observations/case).

---

## 1. End-to-End Full-Path Latency vs. `50 ms` Design Target

Continuous host CPU telemetry across all `45` child windows recorded **min `10.77%` / median `20.49%` / mean `21.44%` / max `36.36%`** due to active host desktop processes (`PROVISIONAL_PARTIAL_ISOLATION`).

| Arm | Workload | Bytes | Cands / Outputs | `p50` (ms) | `p95` (ms) | `p99` (ms) | `max` (ms) | Peak WS (MB) | `50 ms` p50 Target |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|
| `A0` | `shortrun` | 159,398 | 1,364 / 1,364 | 2.45 | 2.94 | 3.16 | 3.90 | 14.89 | PASS (`20.4×`) |
| `A1` | `shortrun` | 159,398 | 2,622 / 2,622 | 5.38 | 6.13 | 6.53 | 6.62 | 16.51 | PASS (`9.3×`) |
| `A1_COMBINED` | `shortrun` | 159,398 | 2,622 / 3,909 | 6.90 | 9.08 | 10.01 | 10.16 | 16.78 | PASS (`7.2×`) |
| `A2_GLOBAL` | `shortrun` | 159,398 | 2,621 / 2,621 | 11.56 | 12.84 | 14.14 | 14.88 | 16.57 | PASS (`4.3×`) |
| `A3_PERCEPTRON` | `shortrun` | 159,398 | 2,621 / 2,621 | 11.61 | 12.69 | 14.42 | 15.02 | 16.65 | PASS (`4.3×`) |
| **`A3_LOGISTIC`** | **`shortrun`** | 159,398 | 2,621 / 2,621 | **11.52** | **13.01** | 13.75 | 14.78 | 16.68 | **PASS (`4.3×`)** |
| `A4_BOUNDED` | `shortrun` | 159,398 | 2,621 / 2,621 | 12.52 | 14.61 | 16.02 | 17.10 | 16.54 | PASS (`4.0×`) |
| `A1_COMBINED` | `panel_diverse_1x` | 159,398 | 13,937 / 8,659 | 5.44 | 6.00 | 6.52 | 6.63 | 16.54 | PASS (`9.2×`) |
| `A2_GLOBAL` | `panel_diverse_1x` | 159,398 | 8,689 / 8,689 | 20.88 | 23.18 | 23.51 | 24.02 | 16.43 | PASS (`2.4×`) |
| `A3_PERCEPTRON` | `panel_diverse_1x` | 159,398 | 8,689 / 8,689 | 21.01 | 22.98 | 26.99 | 27.32 | 16.42 | PASS (`2.4×`) |
| **`A3_LOGISTIC`** | **`panel_diverse_1x`** | 159,398 | 8,689 / 8,689 | **21.09** | **24.22** | 26.67 | 29.11 | 16.42 | **PASS (`2.4×`)** |
| `A4_BOUNDED` | `panel_diverse_1x` | 159,398 | 8,689 / 8,689 | 28.13 | 30.98 | 31.66 | 31.66 | 16.42 | PASS (`1.8×`) |
| `A3_LOGISTIC` | `panel_trigger_flood_1x` | 159,398 | 15,939 / 15,939 | 28.68 | 34.18 | 39.29 | 40.92 | 17.03 | PASS (`1.7×`) |
| `A3_LOGISTIC` | `panel_repeated_bucket_1x` | 159,398 | 26,376 / 26,376 | 45.54 | 49.60 | 58.62 | 59.95 | 18.23 | PASS (narrow margin) |
| `A3_LOGISTIC` | `panel_diverse_2x` | 318,796 | 15,854 / 15,854 | 43.56 | 47.74 | 49.22 | 50.60 | 18.69 | 2× linear scaling |

---

## 2. Feature Extraction Layout Economics (`panel_diverse_1x`, `8,689` cands, `67.44` mean features/cand)

| Execution Layout | Latency (ms) | Heap Allocations | Allocated Bytes | Tradeoff |
|---|---:|---:|---:|---|
| `materialized_arena` | 19.31 | 8,689 | 13,346,304 | Allocates owned `Vec<(u64,f32)>` per candidate (`1.54 KB/cand`) |
| `reusable_scratch` | 18.27 | **1** | **1,536** | Eliminates `8,688` allocations (`8,689×` fewer bytes) while keeping sorted slice for non-linear `A4_BOUNDED` |
| **`streamed_linear`** | **12.40** | **0** | **0** | **`1.56×` faster** than materialized arena; accumulates `W · φ(x) + b` directly in registers (`A2_LINEAR`, `A3`) |

---

## 3. Familiar vs. First-Contact Vocabulary Economics (`Vocab::fork()`)

| Workload (`159,398 B`) | Total Tokens | Base Vocab Hits | First-Contact OOV Occurrences | Distinct OOV Interned | Tokenize Allocs | Tokenize Bytes | Tokenize `ms` |
|---|---:|---:|---:|---:|---:|---:|---:|
| `familiar_panel_1x` | 20,587 | 20,586 | 1 | 1 | **18** | 1,494,608 | **2.54** |
| `first_contact_shortrun` | 26,179 | 6,292 | 19,887 | 4,716 | **9,470** | 2,455,260 | **4.93** |

- First-contact vocabulary costs **`526×` more allocations** (`9,470` vs. `18`) and **`1.94×` tokenization time** (`4.93 ms` vs. `2.54 ms`) purely from scan-local OOV string interning (`2` heap allocs per distinct new string: `extra_strings` + `extra_map`). Downstream feature hashing remains `0`-leakage by collapsing all `norm_id >= base_vocab_len` cleanly onto `OOV_SENTINEL`.

---

## 4. Cold Build, Compilation & Training Costs (`S8` → `S128`)

| Budget | Train Examples | Patterns / Bytes | Feature Dim | Retained State | Proposer (`ms`) | Examples (`ms`) | Train `A2/A3/A4` (`ms`) | Calibrate (`ms`) | Total Cold (`ms`) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `S8` | 191 | 77 / 14,927 B | 1,611 | 199,764 B | 13.38 | 0.67 | 18.77 | 11.81 | **44.62** |
| `S32` | 752 | 109 / 19,326 B | 3,393 | 420,732 B | 14.91 | 2.23 | 106.16 | 11.16 | **134.46** |
| `S128` | 3,016 | 110 / 19,470 B | 6,517 | 808,108 B | 14.71 | 8.99 | 713.78 | 11.42 | **748.90** |

---

## 5. Stage Decomposition (`shortrun` vs. `panel_diverse_1x`, `A3_LOGISTIC` Streamed)

- `shortrun` (`2,622` cands): canonicalize/tokenize `4.69 ms` + candidate propose `0.22 ms` + context/score/materialize `4.64 ms` (`sum = 9.55 ms` micro-stage median vs `11.52 ms` isolated full child `p50`).
- `panel_diverse_1x` (`13,937` raw cands): canonicalize/tokenize `2.39 ms` + candidate propose `0.94 ms` + context/score/materialize `20.03 ms` (`sum = 23.36 ms`; context extraction scales linearly with candidate density, explaining why `26,376`-candidate `panel_repeated_bucket_1x` reaches `45.54 ms` `p50`).
