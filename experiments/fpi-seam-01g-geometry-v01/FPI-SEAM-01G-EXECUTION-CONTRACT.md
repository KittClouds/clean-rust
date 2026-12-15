# FPI-SEAM-01G · Execution Contract

- **Run ID:** `FPI-SEAM-01G-GEOMETRY-V01`
- **Authorization:** `BOUNDED_FROZEN_PUBLIC_GEOMETRY_ACQUISITION_ONLY` (Owner GO granted; `Qualification: HOLD`)
- **Upstream Directives:** `FPI-SEAM-01R-ACQ-V01`, `0B.2B-I-G` (`art_7f0f4d528384c918`), `0B.2B-I-CO` (`art_e12a567f6ccb1ba3`), Scientist 1 Review (`note_bba83014f40940db`)

## 1. Hard Execution & Custody Locks
- **New Neural Fits:** Strictly `0` (`0` training updates, `0` checkpoint mutations, `0` new parameters).
- **Cumulative CPU Ceiling:** `600.0` CPU seconds across all attempts combined (both succeeded and failed attempts billed into `cumulative_all_attempts_ledger.jsonl`, `RESOURCE-LEDGER.json`, and `RESOURCE-LEDGER.jsonl`).
- **Frozen Specimens:** `F-KP_s20261204_u600`, `F-KP_s20261205_u600`, `F-P_s20261204_u600`, `F-P_s20261205_u600`, plus optional historical references `Hist_K_M11_s20261204/05_u300`.
- **Execution Substrate:** CPU-only (`CUDA_VISIBLE_DEVICES=-1`), `<= 2` aggregate threads verified via Win32 DLL getters, `BelowNormal` priority, `2,048 MiB` host RAM floor and incremental RSS cap, `0.25 s` periodic watchdog.
- **Confirmatory & Scope Boundary:** `54 DEV_CONFIRM` identities unmaterialized and untouched; zero hidden coefficient lookup or operation-solver inside geometry adapters; no cross-host transplantation or `SEAM-02` fitting.

## 2. Geometry Policies & Advancement Criteria
- **10 Principal Roster Arms (`G00–G09`):** `G00` raw/orig, `G01` raw/basis-first, `G02` lex/orig, `G03` lex/basis-first, `G04` arrival/orig, `G05` arrival/basis-first, `G06` fixed scramble/orig, `G07_p0..p3` fixed axis-permuted lex/basis-first, `G08` lex/shuffled-order, `G09` canonical event reference.
- **Strong Geometry Rescue Screen (`F-KP` `G03`, both seeds independently):** Query acc `>= 0.90`, CLL `<= 0.15 nats`, `>= +5 pp` & `>= 0.02 nats` over `G00`/empty/withheld/frozen, and within `<= 5 pp` / `+0.10 nats` of matched `Canon_Basis_108` reference.
