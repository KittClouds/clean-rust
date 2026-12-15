# FPI-00 Stage 0B.2B-III-T0 — Separation Predecessor & Failed-Command Reconciliation (`Gate 00`)

Reconciles Stage `0B.2B-II-S` (`FPI-00-0B2BII-SEPARATION-V01`) without rerunning predecessor scripts ([COMPATIBLE-HOST-AND-FRAME-RECEIPTS.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-transplantation-0b2biii-v01/COMPATIBLE-HOST-AND-FRAME-RECEIPTS.json)).

## 1. Frozen Checkpoints & Implementation Code Identities

Both principal `K_M11` checkpoints match exact historical `file_sha256` and `model_state_sha256` (`b51d7ff4d48a1c9696fa6e787f4fd1bf95c329c16e4d9d49f04e794cd1487808` and `87a5c6da46a698374d56f22c65948672c6dd859ba014e2ab2643cf1e2ebb003c`). Governing code SHA-256 digests (`fpi_0b1_models.py`, `comp_pilot_models.py`, `coord_bridge_adapter.py`, `tp_watchdog.py`) are locked in [COMPATIBLE-HOST-AND-FRAME-RECEIPTS.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-transplantation-0b2biii-v01/COMPATIBLE-HOST-AND-FRAME-RECEIPTS.json).

## 2. Transcript Failed-Invocation Audit (`0B.2B-II-S`)

The `0B.2B-II-S` negative-data ledger summarized `"3 rapid fail-fast import/key setup runs"`, whereas direct audit of `transcript.jsonl` (without rerunning `0B.2B-II-S`) establishes:
- **`6` failed setup invocations of `run_0b2biis_gate00_02.py`** (`32 s` total wall time):
  1. Line `4088` (`6s` wall): `ModuleNotFoundError: No module named 'fpi_0b2a_models'`
  2. Line `4092` (`5s` wall): `KeyError: 'confirm_rules'`
  3. Line `4098` (`5s` wall): `KeyError: 'train_rules'`
  4. Line `4111` (`5s` wall): `KeyError: 'DEV_CONFIRM_0B2B'`
  5. Line `4117` (`5s` wall): `FileNotFoundError: COMPOSITIONAL-MATCHED-RESULTS.json`
  6. Line `4127` (`6s` wall): `KeyError: 'K_M11_s20261204'`
- Plus **`1` post-run `python -c` print helper `SyntaxError`** (line `4144`, `4s` wall).
- **Measured vs Estimated Separation:** Clean measured execution CPU in `0B.2B-II-S` remains **`17.2188 CPU-s`** (`0.7969 + 16.4219`); failed pre-execution setup cost was recorded as an **estimate of `2.0 CPU-s`** (`~2.0–3.6 CPU-s` actual Torch startup across `6` fail-fast exits). Stage `0B.2B-III-T0` logs every command invocation accurately (`0` failed main script runs, `1` pre-check `TypeError` billed cleanly inside `0.5 s` pre-check allowance; total **`10.25 / 300.0 CPU-s`**).
