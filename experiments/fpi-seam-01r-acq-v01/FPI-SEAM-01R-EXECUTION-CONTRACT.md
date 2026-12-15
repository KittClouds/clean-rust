# FPI-SEAM-01R · Execution Contract

- **Run ID:** `FPI-SEAM-01R-ACQ-V01`
- **Authorization:** `BOUNDED_PUBLIC_EVIDENCE_ACQUISITION_RESCUE_ONLY` (Owner GO granted; `Qualification: HOLD`)
- **Upstream Directives:** `FPI-SEAM-00-DESIGN-V01`, `FPI-SEAM-01-ACQ-V01`, Scientist 1 Review (`note_6069d4974e6b4cb5`)

## 1. Boundary & Resource Contract
- **New Neural Fits:** Strictly `16 / 16` authorized fits (`8` arm families x `2` seeds: `20261204`, `20261205`) fixed at `600` AdamW updates (`milestones: 0, 60, 120, 300, 600`), zero auto-retries, zero sweeps beyond `16`.
- **Cumulative CPU Ceiling:** `1,800.0` CPU seconds across all attempts (both succeeded and failed attempts billed into `cumulative_all_attempts_ledger.jsonl`, `RESOURCE-LEDGER.json`, and `RESOURCE-LEDGER.jsonl`).
- **Execution Substrate:** CPU-only (`CUDA_VISIBLE_DEVICES=-1`), aggregate threads `<= 2` pre-exported before `numpy`/`torch` imports and audited via Win32 C-DLL pool getters, `BelowNormal` priority, `2,048 MiB` available RAM floor, `2,048 MiB` incremental RSS cap, `0.25 s` periodic + boundary watchdog.
- **Confirmatory & Architectural Locks:** `54` `DEV_CONFIRM` rules remain **unmaterialized and untouched**; `F16` (`48,459` params, `e=10, d=16`, `C_e=37.9473, C_d=4.0`) and `J16` (`48,150` params, `e=242, d=16`, `C_e=186.6762, C_d=4.0`) are preserved unchanged with exact `SEAM-01` `init_state_sha256`.

## 2. Outer Learning Objectives (Strictly Derived From Lawful Public Observations)
- **`S` (Sparse Query):** Mean exact uniform public-support posterior CE over boundaries `{2, 4, 6, 8}`.
- **`D` (Dense Query):** Mean exact uniform public-support posterior CE over all boundaries `{1..8}` (mean-normalized to preserve `[0, ln 3]` scale).
- **`P` (Dense Query + `0.2` Public-State CE):** `L_D + 0.2 * L_public_state` where `L_public_state` is mean categorical CE against exact 5-coefficient public marginals `p_{t,i}*(a)` for `F16` and exact 243-rule public posterior `p_t*(h)` for `J16`. Zero hidden `Omega_tgt` prior/teacher leakage to `U_theta` runtime inputs.
