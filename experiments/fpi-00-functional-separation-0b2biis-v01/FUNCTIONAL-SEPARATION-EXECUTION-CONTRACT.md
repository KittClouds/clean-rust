# FPI-00 Stage 0B.2B-II-S — Functional Separation Execution Contract (`FPI-00-0B2BII-SEPARATION-V01`)

- **Campaign:** `fpi-00-functional-separation-0b2biis-v01`
- **Run ID:** `FPI-00-0B2BII-SEPARATION-V01`
- **Science Lead:** Scientist 1 | **Operator:** Antigravity
- **Authorization Executed:** `BOUNDED_FROZEN_FUNCTIONAL_SEPARATION_DIAGNOSTIC_ONLY`
- **Qualification:** **`HOLD`** (Stage III Transplantation & `54`-rule `DEV_CONFIRM` remain sealed and unmaterialized)

## 1. Frozen Specimen, Population & Runtime ABI Locks

- **Principal Checkpoints (`0` new fits, `0` weight edits):** `K_M11_s20261204_u300` (`b51d7ff4...`) and `K_M11_s20261205_u300` (`87a5c6da...`), plus integrity check of all `16/16` historical `u300` checkpoints ([FROZEN-CHECKPOINT-INTEGRITY.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-functional-separation-0b2biis-v01/FROZEN-CHECKPOINT-INTEGRITY.json)).
- **Locked Populations (no new generation, no `DEV_CONFIRM`):**
  1. `Population K` (`TUNE_K`): `108` episodes (`1,728` queries) across `27` balanced rules (`4` eps/rule).
  2. `Population G` (`Cohort_G1_79`): `79` admitted `G1_lex_canonical` `TUNE_R` episodes (`1,264` queries = `61` `DEV_TRAIN` + `18` `DEV_TUNE`).
  3. `Population G-Novel` (`stratum_TUNE_18`): `18` strict unseen `TUNE -> DEV_TUNE` episodes (`288` queries across `14` unique original rules / `13` transformed `G1` rules).
- **Contracted Mutable State Resets & Interface Integrity:**
  - `h_0 = zeros(N, 64)`, `M_payload_0 = zeros(N, 8, 8)`, **`M_meta_0 = full((N, 8, 4), -1.0)`**, `P_blocks_0 = zeros(N, 2, 16, 16)` (`ctx1` inactive block verified bitwise `0.0`).
  - `omega_probs` cache explicitly invalidated before every factorial or separation evaluation; `C_omega(h_arm, P_ctx0_arm)` always recomputed anew.
  - Independent query forks; zero query feedback, zero query-time `P` mutation or decay.

## 2. Resource Guard & Watchdog Contract

- CPU-only (`CUDA_VISIBLE_DEVICES=-1`), max `2` threads, `BelowNormal` priority (`0x4000`), cap `300.0` cumulative CPU-s (no inherited predecessor budget), `avail_ram_mib >= 2048.0`, `inc_rss_mib <= 2048.0`, wall cap `1,800.0 s`/phase.
- `PeriodicResourceWatchdog` polls every `0.25 s` during active phases + synchronous phase boundaries (`23` total samples collected across `Gates 00–11`, conservatively billing `2.0 CPU-s` for initial setup import/key fixes).
