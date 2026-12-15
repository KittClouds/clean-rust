# STAGE-0A3-PROPOSED-READINESS-PACKAGE · `fpi-00-frozen-plastic-interface-v02`

> **STATUS:** `DESIGN_ONLY — STAGE 0A.3 EXECUTION NOT AUTHORIZED (AWAITING SEPARATE OWNER:GO)`  
> **Qualification Status:** **`HOLD`** | **Stage 0A.2 Finding Preserved:** `Sensor_L14Q_L15Q` confirmed `7/8` axes (`observed_value = 0.9306`, `same_address_key = 0.7817`) with cross-template `roleswap_binding = 0.5000` (`ROLE_BINDING_UNRESOLVED`) and `LIMITED_DEVELOPMENTAL_DISPOSITION` (`2` seeds/split).

---

## 1. Proposed Stage 0A.3 Objective (`Baseline Frontier Without Adaptive Mechanisms`)

Establish the Stage `0A.3` non-plastic / deterministic / fixed-window / ordinary-recurrent baseline frontier strictly inside reconciled `E0_PRIMARY` vs `E1_TYPED` vs `E2_RAW` boundaries before any Stage `0B` CTM, CMM, or Plastic CTM development:

1. **Zero Unauthorized Plasticity / Adaptation:** Strictly NO CTM, CMM, Plastic CTM, slow-fast hybrid adaptation, Claudia transplantation, FIREFLY integration, `LFM3` weight updates, or `QUAL`/`EVAL` access.
2. **Candidate Comparators (`0A.3` Scope):**
   - **Typed Deterministic Oracles (`E2_RAW_TYPED_PUBLIC`):** `LAST_OBSERVATION`, `COUNTER_MAJORITY`, `LATEST_AUTHORITATIVE_FEEDBACK` (source-time `target_index`), and **Exact Causal Public-History Bayesian Solver** (distinguished clearly from any clock-aware `E2_CLOCK_AWARE_LEGACY` comparator).
   - **Addressed `E1` Linear/Recurrent Baselines:** Consuming reconciled `E0` `h_t` (`Sensor_L14Q_L15Q` + optional `Sensor_M_final` sensitivity sensitivity check) + explicit `key_id` addressing (`R0` world reset).
   - **Strict `E0_PRIMARY` (`h_t` Only, Runner Routing Only) Non-Plastic Baselines (`A0` / `A0b`):**
     - `A0_STATELESS_LINEAR`: linear/MLP direct readout on `h_t` (reproduces `~0.336` frozen baseline floor).
     - `A0b_FIXED_WINDOW_BUFFER(k in {1, 4, 8})`: sliding FIFO over recent `(h, fb)` up to explicit `B_C` payload (`DELAYED8` `8 * 4096 * 4 = 131,072 B` trace buffer accounted explicitly!).
     - **Ordinary Recurrent / GRU (`B_C`-bounded hidden state):** reset `R0` between episodes, trained on `DEV_TRAIN` with `DEV_TUNE` early stopping.
3. **Evaluation Partitioning (`DEV_SENSOR_TEST` Stays Retired):**
   - Because `DEV_SENSOR_TEST` was retired after single `0A.2` confirmation, `0A.3` tunes strictly on `DEV_TRAIN` / `DEV_TUNE` and evaluates once on **`DEV_BASELINE_TEST`** (which was NOT touched in `0A.2` extraction — though its aggregate Stage `0A.1` `E2` scalar accuracy `0.819406` was previously logged in `0A.1`; any additional untouched fresh seed extension before test requires explicit Owner approval).
4. **`NC_08` Harness Readiness Only:** Lock `A3(eta_p = 0) == A1` config/init identity schema checks (`0A.3` harness parity check only; actual `0B` plasticity runs stay locked).

---

## 2. Addressing Stage `0A.2` Lessons Before `0A.3` Extraction

1. **Streaming Float32 Incremental Cache & Peak CPU RSS `< 2,048 MiB` Fix:** Enforce per-world or single-batch float32 normalization/fitting (never materializing simultaneous `(3072, 4096)` float64 SVD copies in RAM) so Stage `0A.3` stays strictly under `2,048 MiB` incremental host RSS.
2. **Mitigating `Template 3` Syntactic Role-Swap Sensitivity (`0.500` in `0A.2`):** Because Stage `0A.2` revealed that `L14Q_L15Q` passes `observed_value`/`same_address_key` cleanly (`0.931`/`0.782`) while failing zero-shot slash-record role swaps on Template 3, Stage `0A.3` request includes an explicit choice for Owner approval:
   - **Option A (Recommended):** Proceed with `Sensor_L14Q_L15Q` (`4096`-dim) as fixed Stage `0A.3` E0 sensor (recording `0.500` Template-3 role-swap fragility + running `Sensor_M_final` side-by-side on `DEV_TUNE` only if `key_id`-free value fidelity differs), extracting compact `DEV_BASELINE_TEST` `G4` once authorized (`3,072` rows ≈ `~120` unique forward passes on RTX 3080, `< 20 s` GPU time).
   - **Option B (Optional `v03` Sensor Revision First):** Before `0A.3`, run a small pooled `DEV_TRAIN` observation-span + query-span extractor (`[L15_obs_span ; L15_query_span]`) across synthetic multi-syntax prompts to resolve Template-3 role-binding prior to baseline comparison.

---

## 3. Proposed Stage `0A.3` Resource Ceiling (Pending `OWNER:GO`)

- **GPU Extraction (`DEV_BASELINE_TEST` compact `G4` + `G0`, ONLY if Option A approved):** `<= 500` unique `batch_size=1` forward passes (`~60 s` wall, `~3.3 GiB` VRAM, `HF_HUB_OFFLINE=1`).
- **CPU Baseline Training & Eval:** `<= 2` CPU threads, `BELOW_NORMAL_PRIORITY_CLASS (0x4000)`, strict `< 2,048 MiB` incremental peak RSS, `<= 7,200 CPU s`, `<= 1,800 s` wall per phase, exact accounting of `B_C`, `B_M`, `B_phi` (zero free cache memory across episodes).
