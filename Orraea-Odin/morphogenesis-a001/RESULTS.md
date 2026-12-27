# MORPH-00A · Basecamp I — The Multicellular Observatory (`morphogenesis-a001`)

**Campaign:** `morphogenesis` · **Instrument:** `MORPH-00A` · **Tile:** `#113`  
**Research Lead:** Luz · **Operator:** Antigravity  
**Authority:** `proposed` · **Scientific Qualification:** `HOLD` · **Review:** `ai_only_self_audit`  
**Stop Boundary:** Basecamp I only (zero recursive multicellularity, zero executive integration, zero Lacey cell integration, zero production promotion).

---

## 1. Verification & Integrity Summary

| Check | Result |
|---|---|
| Static arithmetic scan (`src/*.odin`) | **`STATIC_SCAN floats=0 do=0 div=0 mod=0`** |
| Odin unit tests (`tests/morph_test.odin`, bounds + tracking ON) | **`4/4` PASS** (`58.0ms`, `0` leaks) |
| Seed cohorts | `dev` (`16` seeds, `0x1001_0000`), `val` (`16` seeds, `0x2002_0000`), **`sealed` (`32` seeds, `0x5EA1_0000`)** |
| Prediction Lock | [`PREDICTION-LOCK.json`](PREDICTION-LOCK.json) locked before sealed execution |
| Dual-run sealed determinism (`sealed` vs `sealed_r2`) | **`DUAL_RUN_EXACT_MATCH: True`** |
| Exact energy conservation (`morph_conservation_error`) | **`0` across all cohorts, arms, and scales `N=4..1024`** (`0` neg clamps) |
| Planted-fault checks (`PF1..PF5`) | **`5/5` PASS** |
| Live unmodified `GMN-A001` donor | **PASS** (`lerr=0`, `clamps=0`, `cap_drifts=0`, `b1_pre_scars=0`, `697→357→697`, `b2_bypass_ok=true`, `b3_2d/3d_ok=true`, `16/16` CRC refused, `0` noise false births) |
| Live unmodified `CAP Ex-Nihilo` donor | **PASS** (`cryst_ok=true`, `active_atoms=1`, `omega_drifts=0`) |
| Independent Python 3 oracle (`ORACLE-VERIFY.json`) | **`6/8` predictions PASS** (`MP-06, MP-07` honest FAILs preserved) · `pf=True`, `cons=True`, `donors=True` |
| Live Observatory | [`observatory/morph_observatory.html`](observatory/morph_observatory.html) + real [`observatory/observatory_trace.json`](observatory/observatory_trace.json) |

---

## 2. Prediction Scorecard (`MP-01..MP-08`, Sealed `32` Seeds)

| ID | Prediction | Measured Outcome | Verdict |
|---|---|---|---|
| `MP-01` | Useful repeated interactions yield more persistent `K_t` than unproductive | `P4 k_useful=128.00` vs `k_spurious=2.00` (`+126.00`); sham `P5=+0.87` | **PASS** |
| `MP-02` | Distinct developmental histories yield distinct stable anatomies | Native Q7 `max_hyst_gap=110`; continuous ODE roots `[0.02191, 0.25115, 0.72694]` | **PASS** |
| `MP-03` | Adaptive material alone (`P2`) fails reliable community boundary discovery | `P4 F1=75.00%` vs `P2 F1=0.00%` (`+75.00 pp`) | **PASS** |
| `MP-04` | Intermediate community sizes beat fragmentation (`n=1`) and consolidation (`n=64`) | `4/4` regimes favor intermediate `n`; `A=256,B=1 → n*=16`, blind `P4=16` | **PASS** |
| `MP-05` | Preserved developmental structure accelerates recovery after `X_t` replacement | `T1=92.29%` (`32.28t`) vs `T6=63.32%` (`96.00t`) (`+28.97 pp`, `3.0×` faster) | **PASS** |
| `MP-06` | Excessively rapid anatomical adaptation interferes with constituent acquisition | `fast_k_lr=63.57%` vs `med_k_lr=63.56%` (`+0.01 pp`) | **FAIL** |
| `MP-07` | Specialization improves collective economics AND increases interdependence | `spec P4=14.80 > P0=12.35`, `J P4=5,906 < P0=6,272`, **partner-removal drop `0.00 pp` vs `0.00 pp`** | **FAIL** |
| `MP-08` | Individuality cannot be established by synchronization / predictive info alone | `EXTERNALLY_SYNC_CLK MI=0.984 → NO_IDENTIFIABLE_INDIVIDUAL`; `P4 c_in=11.12, c_out=0.00 → CANDIDATE_INDIVIDUAL` | **PASS** |

### Discovery Ladder Classification (Independent Levels)
- **Level I · Association:** `TRUE`
- **Level II · Collective Competence:** `TRUE` (`P4=82.72%` > `P0=75.00%`, `P5=73.62%`)
- **Level III · Developmental Autonomy:** `TRUE` (`D_exec=0.0`, `reunion=87.77%`, `MP-05` PASS)
- **Level IV · Acquired Interdependence:** **`FALSE`** (honest — `MP-07` failed partner-removal drop!)
- **Level V · Candidate Individuality:** `TRUE` (`MP-08` PASS, `P4` separated from independent, external-sync, and colony controls!)

---

## 3. Core Crucible Results (Sealed `32` Seeds)

### `M00` · Constituent Competence (`N=8`, zero hidden roles)
- `roles_nonzero = 0`, identical initial `skill = [24,24,24,24]`, isolated `acc = 68.75%`, `exec_e = 2,432`, `exec_comm_b = 0`.
- **Actual memory footprint:** `264 B / cell`, `19 B / edge` (within cell struct), `48 B / comm_bank`, total `2,112 B` at `N=8`.

### `M01` · Birth of Association (`P0..P6`, `N=16`, `160` ticks)

| Population | Acc | `K_useful` | `K_spurious` | `K_interrupt` | `K_reversed` | Boundary F1 | `exec_e` | `dev_e` | `D_exec` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `P0_INDEPENDENT` | 75.00% | 2.00 | 2.00 | 2.00 | 2.00 | 0.00% | 5,888 | 0 | 0.0 |
| `P1_FIXED_ANATOMY` | 73.72% | 24.00 | 24.00 | 24.00 | 24.00 | 0.00% | 5,905 | 0 | 0.0 |
| `P2_LIVING_MATERIAL` | 75.17% | 128.00 | 2.00 | 128.00 | 2.00 | 0.00% | 5,838 | 12,800 | 0.0 |
| `P3_ADAPTIVE_COMM` | 73.73% | 24.00 | 24.00 | 24.00 | 24.00 | 75.00% | 5,905 | 15 | 0.0 |
| **`P4_MORPHOGENESIS`** | **82.72%** | **128.00** | **2.00** | **128.00** | **2.00** | **75.00%** | **5,653** | 15,280 | **0.0** |
| `P5_SHAM_DEV` | 73.62% | 35.53 | 34.66 | 37.19 | 39.44 | 70.59% | 5,907 | 3,525 | 0.0 |
| `P6_PRIVILEGED_REF*` | 74.93% | 112.00 | 2.00 | 112.00 | 112.00 | 80.00% | 5,813 | 0 | 0.0 |

*\*`P6` is a privileged diagnostic reference only (ineligible). Notice rigid `P6` remains stuck at `K_reversed=112.00` when useful links turn harmful, whereas autonomous `P4` drops cleanly to `2.00`.*

### `M03` · Natural Size of a Community (`J(n) = A/n + B·n`, blind autonomous discovery)

| `A` | `B` | Exact `n*` | `J(1)` | Best mid `n` | `J(mid)` | `J(64)` | Blind `P4` discovered | `P4 J` |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 64 | 4 | 4 | 68 | 4 | 32 | 257 | **4** | 32 |
| 256 | 1 | 16 | 257 | 16 | 32 | 68 | **16** | 32 |
| 512 | 2 | 16 | 514 | 16 | 64 | 136 | **16** | 64 |
| 1024 | 1 | 32 | 1025 | 32 | 64 | 80 | **32** | 64 |

### `M05` · Collective Theseus Experiment (`T0..T7`, `P4`, `N=16`)

| Arm | `X_t` / `A_t` / `C_t` | Imm (8t) | Rec (96t) | Adapt (48t) | Rec Ticks | Reacq `E` |
|---|---|---:|---:|---:|---:|---:|
| `T0_ALL_KEPT` | Keep / Keep / Keep | 100.00% | 100.00% | 100.00% | 1.00 | 13,792 |
| `T7_SHAM_TOUCH` | Sham copy + bill | 100.00% | 100.00% | 100.00% | 1.00 | 13,792 |
| `T2_SCRAMBLE_A` | Keep / Scramble / Keep | 99.68% | 99.97% | 100.00% | 1.00 | 13,838 |
| `T3_RESET_C` | Keep / Keep / Reset | 98.92% | 99.88% | 100.00% | 1.00 | 13,519 |
| **`T1_RESET_X`** | Reset / Keep / Keep | 0.34% | **92.29%** | 100.00% | **32.28** | 13,941 |
| **`T5_RESET_X_SCR_A`** | Reset / Scramble / Keep | 0.00% | **85.45%** | 99.98% | 68.06 | 14,162 |
| `T4_RESET_XC` | Reset / Keep / Reset | 0.00% | 65.43% | 99.32% | 96.00 | 14,287 |
| `T6_ALL_WIPED` | Reset / Scramble / Reset | 0.00% | 63.32% | 99.17% | 96.00 | 14,415 |

*Strict empirical decomposition of collective identity: `C_t` alone accounts for **`+22.13 pp`** (`T5 85.45%` vs `T6 63.32%`); preserved `A_t + K_t` adds **`+6.84 pp`** and halves recovery time (`T1 32.28t` vs `T5 68.06t`).*

### `M06` · Homeostasis Without a Throne (`N=16`, `P4`)
- `pre = 65.85%` → `famine = 75.55%` → `link_cut = 80.98%` → `partition = 84.44%` → `reunion = 87.77%`
- **`exec_intervene = 0`**, `local_events = 3,584`, **`D_exec = 0.000000`**.

### `M07` · Discovery of Individuality (Real Predictive Info + Real Causal Perturbation)

| Case | Raw MI Proxy | `causal_in` | `causal_out` | Classification |
|---|---:|---:|---:|---|
| `INDEPENDENT_P0` | 0.015 | 0.00 | 0.00 | `INDEPENDENT_UNITS` |
| `EXTERNALLY_SYNC_CLK` | **0.984** | **0.00** | 0.00 | **`NO_IDENTIFIABLE_INDIVIDUAL`** |
| `COOPERATIVE_COLONY_P1` | 0.984 | 0.00 | 0.58 | `NO_IDENTIFIABLE_INDIVIDUAL` |
| **`INTERDEPENDENT_P4`** | **0.984** | **11.12** | **0.00** | **`CANDIDATE_INDIVIDUAL`** |

### Scaling Sweep (`N = 4..1,024`, exact `cons_err = 0` everywhere)

| `N` | Ticks | Acc | Communities | Total Bytes | Ops | `cons_err` |
|---:|---:|---:|---:|---:|---:|---:|
| 4 | 48 | 41.66% | 1 | 1,152 | 3,190 | 0 |
| 8 | 48 | 46.61% | 2 | 2,400 | 9,015 | 0 |
| 16 | 48 | 44.01% | 10 | 4,896 | 18,019 | 0 |
| 32 | 48 | 45.37% | 26 | 9,888 | 36,075 | 0 |
| 64 | 48 | 44.95% | 58 | 19,872 | 72,119 | 0 |
| 128 | 48 | 37.15% | 122 | 36,864 | 142,177 | 0 |
| 256 | 48 | 33.32% | 250 | 70,656 | 282,339 | 0 |
| 1,024 | 16 | 1.17%* | 1,022 | 273,408 | 410,627 | 0 |

*\*See `NEGATIVE-RESULTS.md` for honest `MORPH_MAX_COMM = 64` bank-aliasing & 16-tick cold-start analysis at `N >= 128`.*

---

## 4. Inheritance Table (Actual Source Audited & Preserved)

- **Live unmodified imports:** `gmn-a001/src`, `cap-hildi-ex-nihilo-a001/src` (both verified live inside `morph_donors.odin`!).
- **Audited & cited (zero unneeded imports):** `mycelium-signal-a001` (stealth/cladding laws), `cytocap-a001` (honest total-comm billing), `dmo-00a` (present vs developmental competence shadow `dormant_skill`), `theseus-a003` (distributed repair/replacement arms), `homeo_law` (hysteresis & conservation), `credit_law` (local surplus attribution), `glasswing-phoenix-a001` (continual multi-shift reference).
- **Lacey's cell:** Strictly outside this commission; surrogate constituent contract (`Surrogate_Cell`) requires zero access to Lacey's implementation.
