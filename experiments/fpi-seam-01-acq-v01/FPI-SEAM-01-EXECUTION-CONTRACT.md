# FPI-SEAM-01 · Execution Contract

- **Run ID:** `FPI-SEAM-01-ACQ-V01`
- **Authorization:** `BOUNDED_SEPARATED_STATE_ACQUISITION_PILOT_ONLY` (Owner GO granted; `Qualification: HOLD`)
- **Upstream Design Authority:** `FPI-SEAM-00-DESIGN-V01` (`ARCHITECTURE_DESIGN_ONLY`)

## 1. Hard Boundaries & Resource Envelope
- **Neural Fit Cap:** Maximum `10` new bounded neural fits (`F16`, `F0`, `J16`, `J0`, `Matched_M11` x seeds `20261204`, `20261205`). Exactly `10` executed (`0` unapproved sweeps, `0` auto-retries).
- **Cumulative CPU Ceiling:** `1,800.0` CPU seconds across **all attempts combined** (both succeeded and failed attempts billed into `cumulative_all_attempts_ledger.jsonl`, `RESOURCE-LEDGER.json`, and `RESOURCE-LEDGER.jsonl`).
- **Execution Substrate:** CPU-only (`CUDA_VISIBLE_DEVICES=-1`), aggregate threads `<= 2` (`OMP/OPENBLAS/MKL/BLIS/VECLIB/NUMEXPR=2` exported BEFORE `numpy`/`torch` imports, verified via Win32 C-DLL pool getters), `BelowNormal` priority, `2,048 MiB` available RAM floor, `2,048 MiB` incremental RSS cap, `0.25 s` periodic + boundary watchdog.
- **Confirmatory Firewall:** `54` `DEV_CONFIRM` rules remain **completely unmaterialized and untouched** (`load_permitted_rule_splits()` exposes only `135 DEV_TRAIN`, `27 DEV_TUNE`, `27 DEV_PREFLIGHT`, and `confirm_rules_unmaterialized_count: 54`).

## 2. Architectural Seam Contract (`(e, d)` Separation)
- **Public Query Purity:** `Q(e, x)` reads ONLY execution state `e` and query operand `x`. Zero access to developmental state `d`, feedback labels `y`, sequence history `M`, or host recurrence `h`.
- **Lawful Public Event ABI & External Validator:** `ExperienceEvent(operand_x, feedback_y, authority, context_id, event_seq_id)` validated deterministically outside `U_theta` (`REPLAY_IDEMPOTENT_SKIP`, `AUTHORITY_DENIED:WITHHELD`, `AUTHORITY_DENIED:UNTRUSTED`, `MARKED_CONTRADICTORY_DEFER`, `PUBLIC_CONTRADICTION_DETECTED`). Rejected/withheld events yield bitwise `0.0` state mutation.
- **Matched Training Budget & Supervision:** `300` AdamW updates (`lr=3e-3, weight_decay=1e-4, grad_clip=2.0, batch_size=36`) on `135 DEV_TRAIN` rules using strictly **exact uniform GF(3) public-support posterior cross-entropy** at support boundaries `(2, 4, 6, 8)` (zero hidden coefficient labels `Omega_tgt` in outer loss).
- **Independent Bounds:** Radial L2 ball clamping on `e` (`C_e = 12 * sqrt(dim(e))`) and `d` (`C_d = 4.0`), per-step `tanh` bounds (`step_scale_e = 6.0`, `step_scale_d = 2.0`), zero global tensor clipping or weight-decay coupling.
