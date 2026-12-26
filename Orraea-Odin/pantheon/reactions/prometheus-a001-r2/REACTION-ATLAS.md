# REACTION-ATLAS · PANTHEON-PROMETHEUS-a001-R2

**Campaign:** `prometheus-a001-r2` (`a002`) · **Qualification:** `HOLD` · **Authority:** `proposed`

---

## Five Experimental Reactions (`R01`–`R05`)

| Reaction | Participating Organs | Dev Histories (`a002`) | Dev Mean Accuracy | Mean Wire B/hist | QST Skip Rate | Retained Champion (`Holdout %`) |
|---|---|---:|---:|---:|---:|---|
| **`R01 · Living Wire`** | QST-V3 → AXON → DENDRITE | `1,403,889` | `89.99%` | `5,682.2 B` | `63.07%` | Spec 1 (`K=256`, `XBar`, `C0`): **`92.70%`** (`H07=63.00%`, `H09=82.50%`) |
| **`R02 · Dual Observation`** | QST-V3 + WALSHVEIL → AXON → DENDRITE | `1,934,258` | `92.66%` | `9,808.6 B` | `84.66%` | Spec 2 (`K=256`, `XBar`, `C0`): **`95.11%`** (`H07=85.97%`, `H09=97.84%`) |
| **`R03 · Competitive Memory`** | QST-V3 (`K=16/64/256`) + WALSHVEIL → AXON → DENDRITE (4 slots + `da_slots_dup`) | `2,402,756` | `92.22%` | `8,075.2 B` | `67.62%` | Spec 3 (`K=64`, `SPSC`, `C0`): **`95.18%`** (`H15=95.51%`) |
| **`R04 · Lineage & Contradiction`** | All 4 + `axt_lin_*`, `da_lin_*`, `axt_win_*`, `da_win_*`, retraction & expiration | `2,332,930` | `93.04%` | `14,750.7 B` | `86.86%` | Spec 0 / Spec 4 (`K=256`, `XBar`, `C0`): **`95.39%` / `95.32%`** |
| **`R05 · Adaptive Living Wire`** | All 4 + state-driven `GRAFT/DETACH/QUIESCE/WAKE/FENCE` | `1,486,457` | `91.53%` | `7,600.1 B` | `71.90%` | Spec 5 (`K=256`, `XBar`, `C0`, `Adaptive`): **`93.85%`** (`H08=96.53%`, `-5.84%` wire) |

## Communication Policy Atlas (`C0` vs `C1` vs `C2`, Dev Phases I–III)

| Policy | Dev Histories | Dev Accuracy | Mean Wire B/hist | Wire Savings vs `C0` | Scientific Assessment |
|---|---:|---:|---:|---:|---|
| **`C0 · Continuous`** | `5,079,467` | **`93.51%`** | `15,341.8 B` | baseline | Highest accuracy; immune to single-edge loss under wire corruption (`H12`). |
| **`C1 · Sample-and-Hold`** | `2,570,765` | **`92.19%`** | **`3,065.5 B`** | **`-80.02%`** | Best accuracy/bandwidth Pareto knee when paired with periodic heartbeat (`hb=8..32`); vulnerable to transition-edge corruption if `hb=0`. |
| **`C2 · Event-Only`** | `1,910,058` | `88.12%` | `3,273.9 B` | `-78.66%` | Strictly dominated by `C1`: skipping dendritic reception updates on silent ticks costs `-4.07%` accuracy for zero wire savings over `C1`. |

## QST-V3 Scale Atlas (`K=16` vs `K=64` vs `K=256`)
- `K=16`: `3,396,742` histories · `92.47%` acc · **85.94% transform skip rate**
- `K=64`: `2,046,630` histories · `91.74%` acc · **81.46% transform skip rate**
- `K=256`: `4,116,918` histories · `91.92%` acc · **64.54% transform skip rate** (wins top generalist holdout `95.39%` due to stronger SNR under `H04/H05/H06` heavy bit-flip noise).
- Specialist control `QST_OneHot_Control` loses to `Full_Dendrite_AXON` (`Specimen 0`) by **`-3.85%`** overall (`13,007 W / 3,166 T / 1,752 L`) and **`-27.33%`** on `H07`.
