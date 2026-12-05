# FPI-00 Stage 0B.2B-I-G — Compositional Predecessor Reconciliation (`Gate 00`)

Audited directly from `experiments/fpi-00-compositional-pilot-0b2bicm-v01/RESOURCE-LEDGER.jsonl` and `MILESTONE-CHECKPOINT-INTEGRITY.json` with zero historical reruns.

## 1. Resolution of Predecessor `739.55 MiB` Host-RAM Excursion

- **Authorized Floor vs Actual Recording:** Authorized minimum available host RAM in Stage `0B.2B-I-CM` was `2,048.0 MiB`. At phase **`Fit_R_M01_s20261204_300upd_Gates09_13`** (`cum_cpu_s = 711.1564`, `wall_s = 37.1453`, `inc_rss_mib = 143.63 MiB`), recorded `avail_ram_mib` dropped transiently to **`739.55 MiB`**.
- **Continuation & Monitoring Gap:** Computation **continued** through fits `11..16` because `run_0b2bicm_pilot.py` logged `avail_ram_mib` only once at the end of each `~35s` fit without a hard-stop floor assertion (unlike CPU `cum_cpu_outer < 2800.0`). On the immediate next fit (`Fit_R_M10_s20261204`), host available RAM recovered to `3,086.99 MiB` and remained in `[3,086.99, 5,386.62] MiB` through completion.
- **Compliance Disposition:** No Owner-approved waiver existed for the `2,048 MiB` floor breach, so Stage `0B.2B-I-CM` resource compliance is classified explicitly as **`NONCOMPLIANT_TRANSIENT_HOST_RAM_FLOOR`** (separate from its valid `CPU` `1,065.91 / 2,800.0 s` and low `inc_rss` `155.32 MiB` receipts).

## 2. Failed-Attempt Billing & `task-3847` Authorization Audit

- Preserved all `65.0 CPU-s` billed for failed dev attempts (`task-3824`: `3.0 CPU-s`, `task-3847`: `62.0 CPU-s`).
- `task-3847` ran `K_M00_s20261204` (`300` authorized `DEV_TRAIN` updates, zero `DEV_CONFIRM` touched) and failed on `s_end.grad = None` during post-fit Gate 13 gradient inspection; the fresh clean rerun preserved identical exposure schedules and `DEV_CONFIRM` non-disclosure.

## 3. Prospective Hard-Stop Guard & Frozen Checkpoint Verification

- Installed `coord_bridge_adapter.check_resource_guard` prior to all model execution: asserts `avail_ram_mib >= 2048.0`, `inc_rss_mib <= 2048.0`, and `cum_cpu_s <= 600.0` before and after EVERY frozen specimen evaluation, raising un-retried `ResourceFloorAbort` while saving partial receipts.
- Verified SHA-256 bit-for-bit across all **`64 / 64`** Stage `0B.2B-I-CM` milestone checkpoints and all **`16 / 16`** final `u300` checkpoints ([FROZEN-CHECKPOINT-INTEGRITY.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-coordinate-bridge-0b2big-v01/FROZEN-CHECKPOINT-INTEGRITY.json)).
