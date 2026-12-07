# DV-00A.2R — R4 Computational Reconciliation Report

**Campaign:** `discovery-virus-dv-00a-02r-anatomy-of-admission-v01`  
**Receipt:** `artifacts/receipts/R4-COMPUTATIONAL-RECONCILIATION.json` (raw child timings: `artifacts/receipts/raw/r4-bench-raw.json`)  
**Frozen Binary (`SOURCE-FREEZE.json`):** `rustc 1.96.0 (ac68faa20 2026-05-25)`, `executable_sha256: f5a415654e5e9d8010eb860ab0984fc3591c02dbd536c2590a9c0e68b29b3e90`  
**Isolation Classification:** **`PROVISIONAL_PARTIAL_ISOLATION`** (`36` `GetSystemTimes` contention windows: min `12.92%`, median `23.78%`, mean `24.79%`, max `52.57%` background CPU utilization)

## 1. Protocol & Determinism

All timing cases ran single-threaded (`3` warmup + `5` batches × `30` iterations per case where child-isolated) on exact-byte `159,398 B` workloads:
- `shortrun` (`source_shortrun_sha256`: `46e0435a6946baa60b00ba15ea30d222e78c04078cab02095477695bdb3fa7e3`)
- `panel_diverse_1x` (`159,398 B` synthetic evaluation slice)

Every tested pipeline produced **`100%` deterministic outputs** across all repeated runs. Because system background CPU stayed between `12.92%` and `52.57%` across all `36` telemetry windows, latency readings are reported as **`PROVISIONAL_PARTIAL_ISOLATION`** rather than bare-metal clean.

## 2. `3×5×30` Latency Breakdown (`159,398 B` Workloads)

| Pipeline Variant | `shortrun` p50 (ms) | `shortrun` p95 (ms) | `panel_diverse_1x` p50 (ms) | `panel_diverse_1x` p95 (ms) | Reconciliation / Output Notes |
|---|---:|---:|---:|---:|---|
| `A1_COMBINED_R05` | `7.35` | `8.67` | `5.80` | `6.77` | `3,909` total candidates, `1,364` R05 lexical matches on `shortrun` |
| `A3_LOGISTIC_C2_PAIRS` | `7.60` | `10.16` | `9.67` | `11.18` | `995`-dim minimal token-pair subset |
| `A3_LOGISTIC_C2` | `7.74` | `10.07` | `9.81` | `11.61` | Complete `C2` (`1,048`-dim) |
| `A3_LOGISTIC_C1_C2` | `8.08` | `10.48` | `11.14` | `13.61` | `C1 + C2` (`1,556`-dim) |
| `A3_LOGISTIC_FULL` | `12.47` | `14.42` | `21.60` | `25.14` | Full `C0–C4` (`3,393`-dim) |
| **`A3_LOGISTIC_COMBINED_R05`** | **`28.10`** | **`36.99`** | `19.84` | `23.35` | `shortrun` max `39.67 ms` (`<= 50 ms`); preserves all `3,909` outputs & `1,364` R05 lexical items |

### Combined-Path Findings

1. On `shortrun` (`159,398 B`), full end-to-end `A3_LOGISTIC_COMBINED_R05` (preserving all `1,364` R05 lexical entries alongside contextual scoring of `A1` candidates) runs at **`28.10 ms` p50 / `36.99 ms` p95** (observed max `39.67 ms`, within `50 ms`) under `PROVISIONAL_PARTIAL_ISOLATION`.
2. Stripping full `C0–C4` down to `C2` or `C2_PAIRS` reduces contextual scorer overhead markedly (`12.47 ms` -> `7.60–7.74 ms` p50 on `shortrun`; `21.60 ms` -> `9.67–9.81 ms` p50 on `panel_diverse_1x`), though `R2` and `R5` show that `C2`-only loses out-of-distribution generalization (`UC1`/`UC2`/`FRESH-EVAL-R5`).

## 3. Same-Document Three-Regime Vocabulary Isolation

To isolate allocation and hashing/interning costs caused solely by unknown vocabulary without changing input bytes, identical documents were benchmarked under three symbol-table initializations (`familiar`, `acquisition_only`, `empty`):

### `shortrun_md` (`26,179` tokens)

| Regime | Base Vocab | OOV Occurrences | Distinct OOV | Allocations | Total Allocated Bytes | Median Time (ms) |
|---|---:|---:|---:|---:|---:|---:|
| `familiar` | `4,862` | `0` | `0` | `14` | `1,456,618` | `4.46` |
| `acquisition_only` | `1,100` | `19,887` | `4,716` | `9,470` | `2,455,260` | `7.10` |
| `empty` | `0` | `26,179` | `4,862` | `9,762` | `2,456,936` | `6.80` |

### `panel_diverse_1x` (`20,587` tokens)

| Regime | Base Vocab | OOV Info | Allocations | Total Allocated Bytes | Median Time (ms) |
|---|---:|---|---:|---:|---:|
| `familiar` | `766` | `0` OOV | `14` | `1,494,358` | `3.66` |
| `acquisition_only` | — | `1` OOV | `18` | `1,494,608` | `3.66` |
| `empty` | `0` | `766` distinct OOV | `1,564` | `1,621,526` | `3.81` |

**Cost Attribution:** Unknown surfaces account directly for the jump from `14` allocations (`1.46 MB`, `4.46 ms`) to `9,470–9,762` allocations (`2.46 MB`, `6.80–7.10 ms`) on `shortrun_md`. Once OOV surface growth approaches zero (`acquisition_only` on `panel_diverse_1x` with `1` OOV), runtime (`3.66 ms`) and allocations (`18`) stay virtually flat relative to `familiar` (`14`).
