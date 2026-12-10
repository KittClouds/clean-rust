# ORBITAL · Final Acquisition Economics (`Stream V`)

**Modules:** [`bench_stream5.rs`](file:///C:/code%20land/clean-rust/experiments/orbital-fusion-01/crates/orbital-fusion-harness/src/bench_stream5.rs), [`cooperation.rs`](file:///C:/code%20land/clean-rust/experiments/orbital-fusion-01/crates/orbital-fusion/src/cooperation.rs)  
**Receipt:** [`stream5_cooperation_results.json`](file:///C:/code%20land/clean-rust/experiments/orbital-fusion-01/artifacts/stream5_cooperation_results.json)

---

## 1. Multi-Scale Latency, Cold/Warm Separation & Storage Overhead

All end-to-end times include full query preparation (`f_r + L + WoodburyMetricW(r=32) + L2_norm`), unmodified `.b4.phxq1` scan (`L=40`), and `FP16` candidate norm sidecar rerank (zero allocations via `FusionWorkspace`, `ZERO` exact corpus vector reads for `warped_tq4_sidecar`):

| Scale (`N`) | Model | TQ4 Index | FP16 Sidecar | `ordinary_tq4` Warm (µs) | `warped_tq4` Cold (µs) | **`warped_tq4` Warm (`p95`) µs** | `anchored_m4_tq4` Warm (µs) | Exhaustive $s_W$ Warm (µs) |
|---:|---|---:|---:|---:|---:|---:|---:|---:|
| `507` (`h0`) | `gemma300_q4` | `203 KB` | `1,014 B` | `112.5` | `164.4` | **`159.3 (198.1)`** | `518.8` | `413.1` |
| `507` (`h0`) | `jina_v5_nano` | `203 KB` | `1,014 B` | `132.0` | `217.6` | **`174.3 (205.1)`** | `609.5` | `439.7` |
| `1,520` (`merged`) | `gemma300_q4` | `602 KB` | `3,040 B` | `184.5` | `200.8` | **`231.3 (303.7)`** | `909.8` | `1,268.9` |
| `1,520` (`merged`) | `jina_v5_nano` | `602 KB` | `3,040 B` | `225.2` | `296.5` | **`306.6 (335.5)`** | `1,059.7` | `1,219.4` |
| **`5,040`** (`h0_scale`) | `gemma300_q4` | `1.99 MB` | `10,080 B` | `283.8` | `306.6` | **`314.0 (380.5)`** | `1,166.8` | `3,835.4` |
| **`5,040`** (`h0_scale`) | `jina_v5_nano` | `1.99 MB` | `10,080 B` | `318.0` | `379.4` | **`394.2 (563.0)`** | `1,408.0` | `4,234.8` |

- At `N = 5,040`, **`warped_tq4_sidecar` (`rank=32`) matches the sub-millisecond `300–500 µs` target (`314–394 µs` warm mean)** — **10.7x–12.2x faster** than exhaustive $s_W$ while adding only `2 B/item` (`10.1 KB`) sidecar memory and `+30–76 µs` total overhead over raw `ordinary_tq4`.

---

## 2. Analytical Operation Counts vs Measured Native Times

| Operation | Analytical Cost (`D=768, k=16, r_W=32`) | Measured Warm (`µs`, Gemma) |
|---|---|---:|
| Dense `768x768` `W` + `f_r` + `L` | `~604,000` MACs (`1` heap alloc avoid in ws) | `545.1 µs` |
| `WoodburyMetricW(r=32)` + `f_r` + `L` | `~74,000` MACs (`0` heap allocs in `FusionWorkspace`) | **`48.8 µs`** |
| Unmodified TQ4 scan (`N=5,040`, `L=40`) | `1.96 MB` sequential LUT scan | `~260–284 µs` |
| FP16 Sidecar rerank (`L=40`) | `40` scalar multiplies (`80 B` sidecar reads) | `< 5 µs` |
| Audited GF-II Cold F32 Greedy Polygon (`6.4` scans) | `96.25 MB` cold F32 reads | `23,621 µs` |
| Audited GF-II Cold TQ4 Greedy Polygon (`6.6` scans) | `12.87 MB` TQ4 reads + `140 KB` F32 rerank | `2,005 µs` |

---

## 3. Policy Selector Audit & Bounded Cross-Producer RRF Diagnostic

1. **`PolicySelector` Participation Threshold Audit:** On domain queries (`eval_entity`, `eval_template`, `fresh_holdout`), `select_acquisition_policy` routed `100%` to `WarpedRelationalTq4WithNormSidecar`. On the `8` out-of-domain **`fresh_unrelated` probes**, raw participation fell below `0.025–0.030` on **`0/8` Gemma** and **`1/8` Jina** because random unit vectors project `16/768 ≈ 2.08%`+ energy into any 16D plane. **Lesson:** Participation alone is NOT an OOD abstention detector; safe abstention requires candidate score concentration / margin diagnostics.
2. **Cross-Producer Gemma + Jina RRF (`k_rrf = 60`):**
   - When BOTH producers are competent (`eval_template`: Gemma `0.945`, Jina `0.895`), **`rrf_gemma_prior_15_05` improves Hit@1 to `0.965` (`+2.0 pp`) and `rrf_equal_1_1` reaches `0.960` (`wrong_entity = 0.000`)**.
   - On unseen-entity splits where Jina collapses (`0.025–0.081`), unconditional RRF pulls Gemma sharply down (`eval_entity`: `0.388 -> 0.175` equal / `0.250` prior; `eval_campaign`: `0.600 -> 0.150 / 0.312`; `fresh_holdout`: `0.350 -> 0.269 / 0.331`).
