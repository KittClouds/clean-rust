# Frozen Source Amendment Diff Record

## Amendment 1 (`src/stage_c_uncertainty.py`)
- Pre-amendment SHA256 (`frozen_source_blobs/pre_amend_stage_c_uncertainty.py`): `463927881641bb34ad9a250e8c1a91c0222b7cb7c7fa8cda5dab8f4b10305a0b`
- Amended SHA256 (`src/stage_c_uncertainty.py`): `a75b5fd64ce6f7b92173ff247b961aff93747e6f1286f45833b7db2fadb917ef`
- Defect fixed: Added missing `i=0` append to `u1_q95`/`u1_marginal_intervals` and explicit `u1_alive` mask for non-NaN SVD across stages. Zero threshold, tuning, or seed changes.

## Amendment 2 (`src/ca02_closeout.py`)
- Defect fixed: Replaced invalid f-string walrus expression `tot_valid :=` on line 379 with `pooled_c['unconditional_valid_count']` before re-running `--phase all` cleanly (`freeze_drift_files: []`).
