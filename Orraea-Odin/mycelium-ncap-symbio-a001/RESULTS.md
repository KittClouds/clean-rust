# MYCELIUM-NCAP-SYMBIO-A001 · Results Receipt
## 18-Config Structural Sweep: `N-CAP` × Placement (`HUB_CENTER`, `IN_FRONT`, `ON_TOP`, `NESTED`, `PERPENDICULAR`) × `PHYSIS` Mycelium × Sparse Wires × `SYMBIOGENESIS`

**Campaign:** `physis-mycelium-v01`  
**Attempt:** `mycelium-ncap-symbio-a001` (strictly standalone under `Orraea-Odin/mycelium-ncap-symbio-a001/`; all prior and frozen tiles untouched)  
**Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`  
**Scale:** `18` structural configs × `8` habitats × `2` noise levels × `128` seeds = **`36,864` episodes (`9.44M` ticks across 2 determinism passes)**  
**Static Hygiene (`src/*.odin`):** `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`  
**Verification:** `elapsed=9,442.67 ms`, `neg_clamps=0`, `det_ok=true`, `origin_root=0x1909bfeecf5b836e`, `H5=11.7%–12.3%`, `MNS1_ORACLE_OK=True`

---

## 1. Complete 18-Config Structural Matrix

| Config | `N_CAP` | Placement | Wires | Symbio | **All-14** | Clean-7 | Noisy-20 | `H3` | `H6` | `H7n` | `H5` |
| --- | ---: | --- | ---: | :---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `C00_CTRL_OUROBOROS_15W` | 0 | Dense Baseline | `15` | OFF | **89.68%** | 92.10% | 87.25% | 93.6% | 90.8% | 89.4% | 12.0% |
| `C01_CTRL_MYC_ONLY_1W` | 0 | Mycelium Only | `1` | OFF | 86.37% | 88.03% | 84.71% | 93.0% | 80.4% | 87.9% | 11.9% |
| **`C09_ON_TOP_2CAP_1W`** | **2** | **On Top (Dorsal)** | **`1`** | OFF | **88.30%** | **90.63%** | **85.96%** | 93.3% | **91.1%** | **90.2%** | 12.1% |
| **`C08_ON_TOP_1CAP_1W`** | **1** | **On Top (Dorsal)** | **`1`** | OFF | **88.28%** | **90.70%** | 85.87% | 93.2% | **91.2%** | 89.6% | 12.0% |
| **`C15_ON_TOP_2CAP_1W_SYMBIO`** | **2** | **On Top + Symbio** | **`1`** | **ON** | **88.27%** | 90.60% | 85.93% | 93.3% | **91.1%** | **90.2%** | 12.2% |
| **`C07_IN_FRONT_2CAP_1W`** | **2** | **In Front (Dual)** | **`1`** | OFF | **87.52%** | 89.18% | 85.86% | 92.5% | 89.9% | 87.8% | 11.7% |
| `C06_IN_FRONT_1CAP_1W` | 1 | In Front (Single) | `1` | OFF | 86.28% | 87.94% | 84.61% | 92.8% | 80.3% | 87.8% | 11.8% |
| `C10_NESTED_IN_TILES_1W` | 7 | Nested Inside Tiles | `1` | OFF | 86.16% | 87.97% | 84.36% | 93.0% | 79.1% | 87.6% | 11.9% |
| **`C11_PERP_1CAP_1W`** | **1** | **Perpendicular** | **`1`** | OFF | 85.43% | 88.77% | 82.09% | 91.0% | **92.3%** | 78.9% | 12.1% |
| `C05_HUB_1CAP_2W` | 1 | Center Hub (2W) | `2` | OFF | 85.00% | 86.60% | 83.41% | 93.0% | 72.5% | 88.5% | 11.9% |
| `C16_NESTED_1W_SYMBIO` | 7 | Nested + Symbio | `1` | ON | 84.76% | 86.54% | 82.98% | 92.9% | 73.0% | 87.5% | 12.0% |
| `C02_HUB_1CAP_1W` | 1 | Center Hub (Diagram) | `1` | OFF | 84.23% | 85.79% | 82.66% | 93.0% | 68.7% | 88.6% | 11.8% |
| `C14_HUB_1CAP_1W_SYMBIO` | 1 | Center Hub + Symbio | `1` | ON | 83.88% | 85.40% | 82.36% | 93.0% | 67.3% | 88.6% | 11.8% |
| `C13_PERP_3CAP_2W` | 3 | Perpendicular Triad | `2` | OFF | 83.60% | 87.77% | 79.43% | 92.5% | **92.1%** | 86.0% | 12.3% |
| `C04_HUB_3CAP_1W` | 3 | Triad Center Hubs | `1` | OFF | 83.35% | 84.81% | 81.89% | 93.0% | 63.8% | 89.1% | 11.8% |
| `C12_PERP_2CAP_1W` | 2 | Perpendicular Dual | `1` | OFF | 83.31% | 87.24% | 79.39% | 92.4% | **92.3%** | 85.7% | 12.2% |
| `C17_PERP_2CAP_2W_SYMBIO` | 2 | Perp Dual + Symbio | `2` | ON | 83.26% | 87.15% | 79.37% | 92.4% | **92.3%** | 85.9% | 12.2% |
| `C03_HUB_2CAP_1W` | 2 | Twin Center Hubs | `1` | OFF | 82.90% | 84.32% | 81.48% | 93.0% | 59.6% | 89.0% | 11.8% |

---

## 2. Structural Placement Ranking & Key Findings

1. **Overall Winner — `CAP ON TOP` (`C09_ON_TOP_2CAP_1W` = `88.30%`, `C08` = `88.28%`):** With **only `1` sparse wire (`93.3%` fewer than `OUROBOROS_Y`)**, stacking `1–2` CAPs **on top** of the mycelium-nested organs jumped **`+1.93 pp`** over mycelium-only (`86.37%`), came within **`1.38 pp`** of 15-wire `OUROBOROS_Y` (`89.68%`), and **beat 15-wire `OUROBOROS_Y` on both `H6` (`91.1%` vs `90.8%`) and `H7n` (`90.2%` vs `89.4%`)**!
2. **Runner-Up — `2-CAP IN FRONT` (`C07` = `87.52%`, `+1.15 pp`):** Dual upstream CAPs (lag-0 + CS-lag) lifted `H6` by `+9.6 pp` (`80.3% → 89.9%`).
3. **Specialist Champion — `PERPENDICULAR CAP` (`C11/C12/C17`: `H6 = 92.3%`!):** Running CAP orthogonally across the lag axis beat 15-wire `OUROBOROS_Y` on `H6` by **`+1.5 pp`** (`92.3%` vs `90.8%`) and mycelium-only by **`+11.9 pp`**, though unconditional noisy-lag injection cost `-3.9 pp` on Noisy-20 (`82.09%` vs `85.96%`).
4. **Honest Negative Result on `HUB_CENTER`, `NESTED`, and `SYMBIOGENESIS`:** Placing `N` CAPs in the mycelium center (`82.90%–85.00%`) amplified stale lag-0 waves (`H6` dropped to `59.6%–72.5%`); nesting micro-CAPs inside tiles (`86.16%`) added rollback inertia; and quorum-amplifying `SYMBIOGENESIS` was neutral on `ON_TOP` (`88.27%`) while amplifying stale votes on `HUB_CENTER`/`NESTED`.

## 3. Artifact Integrity (Client-Computed SHA-256)

| Artifact | Bytes | Client-Computed SHA-256 |
| --- | ---: | --- |
| `Orraea-Odin/mycelium-ncap-symbio-a001/src/mns1_sweep.odin` | `29,221` | `eef28e1665ce93c828a4768afdfff377bbb85865f996154c5a5d17230ce025d2` |
| `Orraea-Odin/mycelium-ncap-symbio-a001/cli/main.odin` | `2,808` | `b5abaf5bb66167473a01c2f48a7a2eda23f2d89bc14511f1ddd001c653ca632a` |
| `Orraea-Odin/mycelium-ncap-symbio-a001/oracles/verify_mns1.py` | `1,094` | `bdb0b2d348db5d06e6cf25c5dcb1d5a5b693bdd24381b8f52c68ea19cf848973` |
| `Orraea-Odin/mycelium-ncap-symbio-a001/build_and_run.ps1` | `1,484` | `2f27dfccc30265899c709a6adba2b5e34c2554389cbf1e352b680c7e81eab3e4` |
| `C:/orraea-odin-target/mycelium-ncap-symbio-a001/mns1_results.json` | `3,699` | `5fc9e1c6779373e94747995c9d9be80fc4626ad23ed00c374d226e7ff8381eed` |
