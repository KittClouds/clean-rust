# XV PARENT RECONCILIATION (`Stage R0 · FIREFLY XV-R`)

- **Parent Run Key:** `research:run:sbp-13-memory-of-learning-v01:firefly15-20261203t0658z:a001` (`Qualification: HOLD` preserved unchanged).
- **Gate R-F Disposition Across Seams:**
  - `R0.1` B2/B3 original failure (`NaN` Age 0): **Confirmed Defect** (`DEV standard_normal` vs `EVAL F4/F5 sample_real_inputs` + unclipped single-sample `SGD lr=0.10` overflow; IEEE-754 `inf - inf` corrupted anchor).
  - `R0.2` Source freeze (`drift_files=2`): **Confirmed Defect (`Gate H=False` preserved) / Pre-repair blobs Unresolved** (original pre-repair bytes unavailable in git).
  - `R0.3.1` E5 `98.33%` vs `stats_plus_receipts 0%`: **Reconciled** (unreported `B` deferred coverage `cB=0.0` vs displayed `A` retraction coverage `1.0`).
  - `R0.3.2` B1 replay `128 B` peak: **Confirmed Defect** (`_charge_state` omitted replay appends).
  - `R0.3.3` D2 FIFO `1.00` vs `0.00`: **Reconciled** (pre-gen2 vs post-gen2 FIFO roll-off).
  - `R0.3.4` D3 `ce15_divergence_demonstrated=False` with `max=0.013001`: **Confirmed Defect** (mean threshold `>0.01` vs prose).
  - `R0.3.5` Manifest `53` vs `51`: **Reconciled** (`51` other deliverables + `.jsonl.gz` + `REPRODUCTION-RECEIPTS.json`).
- **Independence Guarantee:** None of these XV reporting/allocation issues contaminate the fresh `XV-R` float64 neural instrument (`sbp13r_common.py`).
