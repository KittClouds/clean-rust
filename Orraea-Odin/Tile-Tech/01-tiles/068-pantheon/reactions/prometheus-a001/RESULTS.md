# PANTHEON-PROMETHEUS-a001 · Layer I Results (600 s Reactor)

- **Authority / Qualification / Review:** `proposed` · **`HOLD`** · `ai_only_self_audit`
- **Binary:** `C:\orraea-odin-target\pantheon\runs\prometheus-a001\prometheus_a001.exe`
- **Hygiene:** `float=0`, `do=0`, zero hardware division in computational kernels
- **AxonEvent64:** `64 B (align 64)` · **Fault injection (FNV-1a byte flip):** `detected = true`

## 1. Five-Phase Monotonic Runtime (`RUNTIME-ACCOUNTING.json`)

| Phase | Elapsed (`ms`) | Trials | Cumulative Trials |
|---|---:|---:|---:|
| I · Calibration | `60,000` | `12,401,664` | `12,401,664` |
| II · Exploration | `180,002` | `37,264,384` | `49,666,048` |
| III · Mutation & Topology | `180,002` | `43,432,960` | `93,099,008` |
| IV · Stress & Ablation | `120,003` | `34,865,152` | `127,964,160` |
| V · Frozen Holdout | `60,001` | `15,318,016` | **`143,282,176`** |
| **TOTAL** | **`600,008` (`10m 0.008s`)** | **`143,282,176`** | **`36,680,237,056` ticks** |

- **Total `AXON` 64 B messages:** **`17,527,103,759`** (`52.2%` suppressed vs `36.68B` ticks)
- **Total `DENDRITE` Belnap receptions:** **`63,248,939,520`**

## 2. Reaction Family Population (`REACTION-POPULATION.csv`)

| Family | Trials | Correct Ticks | Avg Correct / 256 |
|---|---:|---:|---:|
| `P01_SELECTIVE` | `18,069,512` | `3,009,441,090` | **`166`** |
| `P02_EVENT_DRIVEN` | `18,069,512` | `3,011,446,251` | **`166`** |
| `P03_PARALLEL_OBS` | `18,069,504` | `3,009,668,169` | **`166`** |
| `P04_RECURRENT` | `18,069,504` | `3,011,488,814` | **`166`** |
| `P05_ADAPTIVE_REC` | `18,069,496` | `3,009,399,786` | **`166`** |
| `P06_NEMESIS_SEARCH` | `18,069,496` | `2,477,530,516` | `137` |

## 3. Topology & Ablation Frontiers (`FUNCTIONAL-FRONTIERS.csv`)

- **All 5 topologies** (`DIRECT_CALL`, `SERIAL`, `PARALLEL_CONV`, `BROADCAST`, `RECIPROCAL_FB`): `21.68M` trials each, **`161 / 256`**.
- **All 5 ablations** (`FULL_CIRCUIT`, `NO_AXON`, `NO_DENDRITE`, `DIRECT_CALL`, `NO_FEEDBACK`): `6.97M` trials each, **`169 / 256`**.
- **Honest interpretation:** See [EMERGENCE-REPORT.md](EMERGENCE-REPORT.md) and [INSPECTION-AND-CLEANUP.md](INSPECTION-AND-CLEANUP.md).
