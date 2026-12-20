# `III-DYN` Predecessor Reconciliation (`Gate 00`)

Completed before any Stage `III-C` principal computation (receipt archived in [gate00_reconcile.json](file:///D:/codex-runs/fpi-00-adaptive-continuity-0b2biiic-v01/gate00_reconcile.json)).

## 1. Failed-Invocation Accounting in `III-DYN` Transcript

- `III-DYN` five-phase `RESOURCE-LEDGER.jsonl` recorded `130.2343 / 600.0` CPU-seconds across the 5 succeeded phase executions because each script initialized `prior_cpu` from the prior succeeded receipt rather than logging failed runs.
- Transcript inspection (steps `4788–4901`) identified `4` failed `III-DYN` script invocations: step `4813` (`run_dyn_gates01_05_anatomy_calib.py` `KeyError` on load, `6 s` wall), step `4828` (`run_dyn_gates06_07_qualify.py` `AttributeError` at probe `0`, `6 s` wall), step `4853` (`task-4851` `run_dyn_gate16_verifier.py` `ValueError` during defect `#7` after `4` parity checks, `18 s` wall, `~10-12 CPU-s`), and step `4901` (`register_iii_dyn.py` JSON schema error, `3 s` wall, `< 0.3 CPU-s`), plus `5` brief 1-line pickle read-only inspections. Even with those included (`~145 / 600 CPU-s`), `III-DYN` remained far below `600 s`.
- **Structural Remediation Enforced in `III-C`:** `C3Watchdog` automatically appends **every** invocation (`succeeded`, `failed`, or `aborted`) to [RESOURCE-LEDGER.jsonl](file:///c:/code%20land/clean-rust/experiments/fpi-00-adaptive-continuity-0b2biiic-v01/RESOURCE-LEDGER.jsonl) and logs live Win32 `scipy_openblas_get_num_threads64_ = 2`, `omp_get_max_threads = 2`, `torch_num_threads = 2`, `torch_num_interop_threads = 1`.

## 2. Clarification of `34.2%` vs `28.29%` Core-Action Improvement in `III-DYN`

Both numbers originate directly from `gates06_07_qualify.json`:
- **`+28.29%` (`04->05`) and `+25.73%` (`05->04`)** are `bank_core_rel_reduction_vs_D02` (averaged across the full `115`-operand `ALIGN_CHECK` bank — reported in `CORE-ACTION-CALIBRATION-ATLAS.md` & `DISPOSITION.json`).
- **`+34.19%` (`0.3419`, `~34.2%`, `04->05`) and `+24.43%` (`05->04`)** are `pair_core_rel_reduction_vs_D02` (computed on each Check episode's matched own step-0 operand).

## 3. Lifecycle Status Reconciliation of `III-DYN` Run Node

Under Kammi custody rules, Worker registrations write `authority_status = "proposed"` (evidence authority tier — never self-promoted to `"verified"`/`"governing"`) alongside `metadata.status = "succeeded"` (execution completion status). No historical records were mutated.
