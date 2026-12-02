# GENESIS-GEN · GEN-02b Bounded Matched End-to-End Latency Metrology Report

**Disposition:** `GEN_02B_MATCHED_E2E_METROLOGY_COMPLETE_READY_FOR_REVIEW`  
**Bound Protocol:** [GEN_02B_METROLOGY_PROTOCOL_LOCK_V01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-02/GEN_02B_METROLOGY_PROTOCOL_LOCK_V01.json)  
**Canonical QPS Substrate (Unmodified):** `4daf48d04c9930255f2df05139f97343cc0c0f04`  
**Preservation Guarantee:** Original Phase 2 terminals, `837` transition ledger rows, resource measurements, and policy outcomes preserved bit-for-bit; `diagnostic_ge_v02` excluded from replay; `prospective_consumed: false`; no promotion.  
**Machine-Readable Telemetry & Receipt:**
- Matched Metrology JSON: [gen02b_matched_e2e_metrology_v01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-02/results/gen02b_matched_e2e_metrology_v01.json) (`52,082` B)
- Execution Receipt JSON: [gen02b_execution_receipt_v01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-02/results/gen02b_execution_receipt_v01.json)

---

## 1. Protocol Compliance & Invariant Verification
1. **Pre-Timing Lock:** `GEN-02B-METROLOGY-PROTOCOL-LOCK-V01` was bound before any new latency sweep executed (`S = 11` matched interleaved cyclic-rotated sweeps following `1` warmup sweep across all `21` targets $\times$ `272` authorized selection queries (`128` `ordinary_dev_v02` + `144` `transfer_dev_v02`, `20` `TX` sensitivity pairs enforced)).
2. **Zero Code / Parameter Alterations:** Exact `DenseIndex::search_into`, `extract_pool_evidence`, and `pack_for_cfg` (`pack_cost_normalized_density` / `pack_greedy`) semantics, parameters, and bracket boundaries were preserved identically across all arms (with fail-closed non-empty-slice assertions).
3. **Invariant Checks (`21/21` Configurations):**
   - `DenseIndex` vs `Gen02Index` menu parity: **`21/21` `true`**
   - Warm `DenseScratch` allocation growth: **`0` across all `21/21`**
   - Non-latency structural, semantic, integrity, and cumulative `IndexBytes` floors: **`21/21` `PASS`** (`A0` `G4` `slot_foil_rate = 0.2149`)

---

## 2. True Paired Per-Query End-to-End Latency & Variability Summary (`272q`, `11` Interleaved Sweeps)

*Atomic bracket = `search_into + extract_pool_evidence + pack_for_cfg` (`Instant::now` around full per-query operation).*

| Target Config | Role | `p50` (us) | Paired Median `Q_0.95` (us) | Sweep `p95` Mean ± Std (us) | Sweep `p95` IQR / `[Min..Max]` (us) | Marginal Sum `Q_0.95(S)+Q_0.95(P)` (us) | `Sum - Paired` (us) | `<= 88.8 us` |
|---|---|---:|---:|---:|---|---:|---:|---|
| **`A0_ANCHOR`** | Anchor | `14.30` | **`53.90`** | `50.55 ± 6.06` | `8.10` / `[40.80..58.00]` | `42.40 + 2.90 = 45.30` | `-8.60` | **`PASS`** |
| **`POOLED_PRIMARY_PARENT`** | Frozen R4 Parent | `29.70` | **`97.60`** | `99.71 ± 4.49` | `6.50` / `[91.90..106.40]` | `77.70 + 15.70 = 93.40` | `-4.20` | `FAIL` |
| `POOLED_PRIMARY_M05.2_w6_b0p85` | R4 `M05.2` | `33.90` | `118.60` | `114.14 ± 7.62` | `5.90` / `[103.00..124.50]` | `93.00 + 15.70 = 108.70` | `-9.90` | `FAIL` |
| `POOLED_PRIMARY_M05.2_w8_b1p00` (fastest grid) | R4 `M05.2` | `37.00` | `105.00` | `112.30 ± 8.92` | `14.10` / `[99.60..124.50]` | `89.00 + 15.70 = 104.70` | `-0.30` | `FAIL` |
| **`GEN_PRIMARY_PARENT`** | Frozen R4 Parent | `32.40` | **`96.40`** | `97.66 ± 5.55` | `7.70` / `[89.50..104.20]` | `76.90 + 15.70 = 92.60` | `-3.80` | `FAIL` |
| `GEN_PRIMARY_M05.2_w6_b0p85` | R4 `M05.2` | `39.40` | `119.00` | `112.64 ± 7.67` | `9.20` / `[100.10..121.00]` | `95.40 + 15.70 = 111.10` | `-7.90` | `FAIL` |
| `GEN_PRIMARY_M05.2_w8_b1p00` (fastest grid) | R4 `M05.2` | `35.40` | `117.50` | `113.57 ± 6.92` | `10.70` / `[104.20..124.80]` | `92.40 + 15.60 = 108.00` | `-9.50` | `FAIL` |
| **`POOLED_META_PARENT`** | Frozen `+META` Parent | `29.50` | **`95.50`** | `87.94 ± 7.00` | `5.00` / `[81.00..101.40]` | `65.60 + 15.50 = 81.10` | `-14.40` | `FAIL` |
| `POOLED_META_M05.2` (4-grid range) | R4 `+META` `M05.2` | `32.40..33.70` | `107.90..116.60` | `105.13..108.15` | `[92.30..122.80]` | `105.20..111.50` | `-11.00..+2.20` | `FAIL` |
| **`GEN_META_PARENT`** | Frozen `+META` Parent | `30.20` | **`93.40`** | `90.43 ± 8.58` | `18.50` / `[82.00..102.40]` | `75.00 + 15.60 = 90.60` | `-2.80` | `FAIL` |
| `GEN_META_M05.2` (4-grid range) | R4 `+META` `M05.2` | `29.90..35.90` | `117.40..119.50` | `105.77..108.51` | `[90.00..122.90]` | `104.50..111.50` | `-12.90..-7.60` | `FAIL` |

*(Full per-variant numbers for all 16 `M05.2` grid configurations are recorded in [gen02b_matched_e2e_metrology_v01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-02/results/gen02b_matched_e2e_metrology_v01.json).)*

---

## 3. Round 4 Replay Decisions (`GEN-02-DISCOVERY-POLICY-LOCK-V02` & `88.8 us` Ceiling)

| Trajectory | `delta_J(M05.2)` vs `0.005` | Best `M05.2` Paired `p95` (us) | Eligible under `88.8 us`? | Replayed R4 Decision | Original Phase 2 R4 | Changed? |
|---|---|---:|---|---|---|---|
| **`OPT-DEV-POOLED`** | `-0.000331` (`FAIL`) | `105.00` | `NO` (`> 88.80 us`) | **`RETAIN_PARENT`** | `RETAIN_PARENT` | **`false`** |
| **`OPT-GEN`** | **`+0.007805` (`PASS`)** | `117.50` | `NO` (`> 88.80 us`) | **`RETAIN_PARENT`** | `RETAIN_PARENT` | **`false`** |
| **`OPT-DEV-POOLED+META`** | `-0.000331` (`FAIL`) | `107.90` | `NO` (`> 88.80 us`) | **`RETAIN_PARENT`** | `RETAIN_PARENT` | **`false`** |
| **`OPT-GEN+META`** | **`+0.009812` (`PASS`)** | `117.40` | `NO` (`> 88.80 us`) | **`RETAIN_PARENT`** | `RETAIN_PARENT` | **`false`** |

---

## 4. Scientific Conclusions from `GEN-02b`
1. **`M05.2` Genuinely Violates the Locked `88.8 us` Ceiling:** Every single `M05.2` Round-4 proposal (`16/16` grid configurations across both brackets) fails `<= 88.8 us` cleanly (`105.00..119.50 us` paired median `p95`; minimum single sweep `p95` across all `11` sweeps = `90.00..104.20 us`). No Phase 2 Round 4 decision changes (`0/4`), preserving the **null terminal separation** between `OPT-GEN` and `OPT-DEV-POOLED` alongside `OPT-GEN`'s verified Round-4 selection-preference gap (`+0.007805` Primary / `+0.009812` `+META` vs `-0.000331` POOLED).
2. **Empirical Confirmation That Marginal Sum Does Not Upper-Bound Joint `Q_0.95`:** On `19/21` configurations measured atomically, $Q_{.95}(L_{\text{search}} + L_{\text{pack}}) > Q_{.95}(L_{\text{search}}) + Q_{.95}(L_{\text{pack}})$ (e.g., `POOLED_META_PARENT`: summed marginals `81.10 us` vs true paired `95.50 us`, `-14.40 us` underestimate) because pool-evidence extraction and density packing positively co-vary on dense candidate pools.
3. **Diagnostic Attribution of Atomic E2E Cost (`M01.3` Pool Materialization):** When `extract_pool_evidence` (`Vec<f32>` `HashMap` materialization for `pack_cost_normalized_density`) is included atomically inside the single end-to-end bracket alongside `search_into + pack_for_cfg`, even the 3-operator frozen parents clock `93.40..97.60 us` (`> 88.80 us`, compared to `53.90 us` for `A0_ANCHOR`), whereas Phase 2 had timed `extract_pool_evidence` outside both marginals (`82.50..87.90 us`). Zero-allocation integration of `M01.3` packing directly over `DenseScratch` (eliminating intermediate `HashMap` materialization symmetrically across all arms) is therefore identified cleanly for future engineering study, without altering frozen Phase 2 outcomes.
