# GATE-00-COMPARISON-REPORT · `fpi-00-frozen-plastic-interface-v03`

- **Campaign:** `fpi-00-frozen-plastic-interface-v03` | **Gate Executed:** `Gate 00 (Resource Lifecycle & Numerical Preservation)`
- **Disposition:** **`PASS_ENGINEERING_PREREQUISITE_ONLY`** | **Qualification:** **`HOLD`**
- **Scope Notice:** Evaluates strictly the `v02` exposed cache (`sha256: bca26c6a...42c`) with unchanged mathematics (`R05` NOT needed/invoked). Preserves `v02`'s unresolved `roleswap_binding = 0.5000` confirmation outcome on retired `DEV_SENSOR_TEST`. Zero LFM3 loading, zero GPU usage, zero `0A.2R` semantic execution, zero `0A.3`/`QUAL`/`EVAL`.

---

## 1. Original (`v02`) vs Clean-Host Replay (`v02`) vs Lifecycle-Refactored (`v03` Gate 00)

| Measurement | `v02` Original (`task-1846`) | `v02` CPU Replay (`task-1899`) | `v03` Gate 00 (`task-1989`) | `v03` vs `v02` Replay Delta |
|---|---:|---:|---:|---|
| **Process-Tree Baseline RSS** | `477.82 MiB` | `476.20 MiB` | `477.35 MiB` | Identical baseline |
| **Simultaneous Total Peak RSS** | `3,151.01 MiB` | `3,185.13 MiB` | **`1,571.70 MiB`** | **`-1,613.43 MiB` (`-50.7%`)** |
| **Incremental Peak RSS (`<= 2,048`)** | `2,673.19 MiB` *(Fail)* | `2,708.93 MiB` *(Fail)* | **`1,094.35 MiB`** (**PASS**) | **`-1,614.58 MiB` (`-59.6%`)** |
| **Simultaneous Peak Private / Worker Pagefile** | *Not split* | `3,088.11` / `3,779.56 MiB` | **`2,479.66 MiB` tree private** | Confirmation peak `1,410.68 MiB` (`-2,368.9 MiB` vs `v02`) |
| **Host RAM Min Available (`>= 2,048`)** | `4,467.65 MiB` *(end)* | `12,130.73 MiB` | `4,279.50 MiB` *(min)* | Strictly compliant throughout |
| **Wall-Clock Time (`<= 1,800 s`)** | `1,667.129 s` | `1,200.980 s` | `1,413.488 s` | Within `1,800 s` (`+212.5 s` from isolated worker startup across 18 processes) |
| **Cumulative CPU Time (`<= 7,200 s`)** | `2,511.891 s` | `2,333.344 s` | `2,503.327 s` | Within `7,200 s` cap (`-8.56 s` vs original) |
| **`R05` Upstream Dedup Invoked** | *N/A* | *N/A* | **`False` (`Not Needed`)** | `R01`+`R02` alone cut `inc_rss` to `53.4%` of limit |

---

## 2. Numerical Preservation (`R03` `<= 1e-12`), RNG Continuity & Selection Parity

- **Bounded Pilot Raw Probability & Logit Parity (`GATE-00-PILOT-RECEIPTS.json`):** Elementwise raw probabilities and logits on `Sensor_M_final`, `Sensor_L14Q_L15Q`, `Control_MM_final` + checkpointed `DEV_SENSOR_TEST` confirmation fixtures matched direct untouched `v02` inline evaluation to **`0.00e+00`** (`max_prob_diff = 0.0`, `max_logit_diff = 0.0`, simultaneous pilot tree inc peak RSS = `1,088.31 MiB`).
- **Full 16-Surface Gate 00 Parity (`GATE-00-NUMERICAL-PARITY-RECEIPTS.json`):**
  - `NC_07` max metric diff: **`0.0`**
  - `NC_06` max metric diff (`16` surfaces, Linear & MLP): **`0.0`**
  - `DEV_TUNE` max metric & CI diff (`16 × 12`): **`0.0`**
  - `DEV_SENSOR_TEST` max confirmation metric diff: **`0.0`**
  - `DEV_SENSOR_TEST` raw probability & logit fixture parity: **`0.0`**
  - `SENSOR-TRAINING-AND-SELECTION-LEDGER.jsonl` (`61,098 B`): **Bit-exact SHA-256 match (`0392d75eaae2f642...`)**
  - Selected surface & disposition: **`Sensor_L14Q_L15Q`** (`selected_sensor_match = true`), `confirm_gates_ok = false` (`RoleSwap = 0.5000` preserved).
- **Random-State & Checkpoint Continuity:** Chained RNG state hashes (`rng_in_sha256` → `rng_out_sha256`) verified continuously across all `18` sequential isolated workers (`nc07` + `16` surfaces + `confirm_Sensor_L14Q_L15Q`). Non-selected candidate checkpoints (`9` directories) deleted cleanly after `DEV_TUNE` selection; only `Sensor_L14Q_L15Q` serialized checkpoints were loaded during `R02` confirmation (`11.485 s` wall, `978.62 MiB` worker peak RSS, `491.28 MiB` worker inc peak RSS).
