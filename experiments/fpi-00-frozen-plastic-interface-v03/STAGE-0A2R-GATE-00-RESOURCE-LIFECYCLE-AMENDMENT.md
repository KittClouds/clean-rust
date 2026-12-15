# FPI-00 · Stage `0A.2R v03` · Gate 00 · Resource Lifecycle Amendment (`DESIGN_ONLY`)

> **Campaign Identity (Prospective Candidate):** `fpi-00-frozen-plastic-interface-v03`  
> **Target Stage / Gate:** `Stage 0A.2R v03 — Gate 00` (Engineering Resource & Numerical Parity Prerequisite before any `0A.2R` Sensor Refinement)  
> **Authorization Posture:** **`DESIGN_ONLY — EXECUTION NOT AUTHORIZED`** (Zero execution, zero model contact, zero Stage `0A.3`, `Qualification = HOLD`)  
> **Preserved Ancestors (100% Unmodified):** `fpi-00-frozen-plastic-interface-v01`, `fpi-00-frozen-plastic-interface-v02` (including original `task-1846` & clean-host CPU replay `task-1899` receipts and unmodified [fpi_v02_sensor_eval.py](file:///C:/code%20land/clean-rust/experiments/fpi-00-frozen-plastic-interface-v02/scripts/fpi_v02_sensor_eval.py)).

---

## 1. Empirical Rationale (`v02` Clean-Host CPU Replay Evidence)

From [CPU-REPLAY-VERIFICATION-REPORT.md](file:///C:/code%20land/clean-rust/experiments/fpi-00-frozen-plastic-interface-v02/CPU-REPLAY-VERIFICATION-REPORT.md):
- Closing Chrome increased available host RAM to `14,915.65 MiB` (`13,582.62 MiB` end) and reduced replay wall time by `28%` (`1,200.980 s` vs `1,667.129 s`, `2,333.344 CPU s`), reproducing all `NC_07`, `NC_06`, `DEV_TUNE`, and `DEV_SENSOR_TEST` metrics with **`0.0` max diff**.
- Despite clean host memory, incremental peak RSS still reached **`2,708.93 MiB`** (`3,185.13 MiB` peak RSS, `3,779.56 MiB` peak pagefile; original `2,673.19 MiB` / `3,151.01 MiB`) due to **two internal object/buffer lifecycle defects**:
  1. **Monotonic retained-probe growth (`+55–65 MiB` per `4096`-dim surface):** All `6` single-width `2048`-dim surfaces peaked at `1,281.84 MiB` inc RSS, but retaining all `16 × 12 = 192` `lin_probe` and `mlp_probe` objects in `tune_scores` drove live RSS up past `2,048 MiB` at `END_Control_L14F_L14F` (`2,071.74 MiB` inc peak RSS, `2,905.30 MiB` private).
  2. **Final `6.1 s` concurrent matrix spike (`+484 MiB`):** Holding `7` concurrent `(N, 4096)` arrays (`X_tr_w`, `X_te_w`, `Xa_te`, `Xb_te`, `Xp_te_w`, `Xq_tr_w`, `Xq_te_w`) simultaneously during `DEV_SENSOR_TEST` confirmation spiked peak RSS from `2,701.10 → 3,185.13 MiB` before unwinding to `850.42 MiB` inc RSS on return.

Therefore, **Stage `0A.2R v03 — Gate 00`** mandates rules **`R01`–`R05`** below prior to any new `0A.2R` sensor work.

---

## 2. Incorporated Lifecycle Requirements (`R01` – `R05`)

### `R01` — Observer Lifecycle & Process Isolation
1. **Single-Surface Processing Unit:** Evaluate each candidate surface and matched-width control one at a time in strict isolation.
2. **Retain Metrics Only by Default:** Persist scalar metrics, paired cluster CIs, selection summaries, and ledger JSONL rows immediately per surface; release or write-to-disk any non-selected trained probe objects (`lin_probe` weights/moments, `mlp_probe` PyTorch modules) plus all transient `(3072, D)` / `(1200, D)` `float64`/`float32` arrays and SVD workspaces before advancing to the next surface (`gc.collect()` + memory check).
3. **Retain Selected Checkpoints Cleanly:** Save only the winning candidate probe checkpoints needed for untouched single confirmation to an explicit stage scratch checkpoint file (or keep strictly 1 surface checkpoint resident) so non-selected surfaces retain zero live heap footprint.
4. **Subprocess Isolation Fallback (`R01.4`):** Where CPython/PyTorch/MKL allocator arenas retain fragmented private pages despite `del` + `gc.collect()` (as evidenced by non-shrinking `PrivateUsage`), execute each surface (or batch of `k` surfaces) in a fresh child worker subprocess (`BELOW_NORMAL_PRIORITY_CLASS = 0x4000`, `OMP_NUM_THREADS=2`, `MKL_NUM_THREADS=2`, `CUDA_VISIBLE_DEVICES="-1"`), guaranteeing exact OS-level reclamation of private & SVD allocations at surface boundaries.

### `R02` — Confirmation Lifecycle
1. **Load Only the Selected Surface:** Once selected on `DEV_TUNE`, load strictly the single selected surface's serialized observer checkpoint(s) (or re-materialize one task at a time) for once-only untouched evaluation.
2. **Serialize Confirmation Tasks:** Execute `NC_06` query-only, single-event acquisition (`observed_presence`, `observed_value`, `observed_value_or_noobs`, `relation_role`, `marker_presence`, `latent_truth`, slot ceilings), pairwise referential correspondence (`same_context`, `same_entity`, `same_address_key`), `RoleSwap_G4`, and `G0` historical checks **strictly sequentially**, freeing `X_tr`/`X_te` or `Xa`/`Xb`/`Xp` matrices at the end of each individual task.
3. **Prohibit Concurrent Multi-Task Arrays:** Never hold training, testing, pairwise, and query-only feature matrices simultaneously in live scope (eliminating the `+484 MiB` `DEV_SENSOR_TEST` confirmation spike observed in `v02`).

### `R03` — Numerical Preservation & Parity Gate (`Gate 00` Pass Criterion)
Before modifying any mathematical formulation or advancing to `0A.2R` candidate training, the refactored lifecycle harness (`R01` + `R02`) MUST first preserve verbatim:
- Feature dtype (`float32` immutable cache upcast to `float64` for linear probe normalization/Newton-CG and `float32` for MLP),
- Solver implementation (exact `float64` SVD-reduced damped Newton-CG + `128`-unit `AdamW` ReLU MLP),
- `DEV_TRAIN`-only normalization (`mean`, `std = max(std, 1e-5)`),
- Weighted cross-entropy objective + `L2` regularization denominator,
- Exact sample & pair ordering,
- Regularization grid (`C in {0.1, 1.0, 10.0}`, `C/2` for duplicate width),
- Deterministic PRNG seeds (`20261202`, pair seeds `7000..7002`),
- Strict tie-aware evaluation (`sorted_p[-1] - sorted_p[-2] < 1e-9 -> -1`) and `DEV_TUNE` selection criteria.

**Gate `00` Acceptance Against Preserved `v02` Exposed Reference (`stage0a2_eval_summary.json`):**
- Max probability / BA / log-loss drift across `NC_07`, `NC_06`, `DEV_TUNE`, and `DEV_SENSOR_TEST` reference confirmation: **`<= 1e-12`** (bit-identical JSONL & deterministic winner `Sensor_L14Q_L15Q` matching `v02` `task-1846` & replay `task-1899` cleanly).

### `R04` — Resource Enforcement & Process-Tree Monitoring
1. **Process-Tree Accounting:** Instrument total **process tree** (parent orchestrator + any `R01.4` isolated surface worker subprocesses) via Windows Job Object / `CreateToolhelp32Snapshot` aggregation:
   - Total & incremental RSS (`WorkingSetSize`, `PeakWorkingSetSize`),
   - Total private committed memory (`PrivateUsage` / `PeakPagefileUsage`),
   - Solver workspace dimensions (`max_rows × max_cols`, dtype),
   - Live host available physical RAM and system commit.
2. **Hard Enforcement of the `2,048 MiB` Boundary:** Enforce `process_tree_incremental_rss_mib <= 2,048.0 MiB` (alongside `host_avail_ram >= 2,048 MiB`, `threads <= 2`, `0x4000`, `<= 7,200 CPU s`, `<= 1,800 s` wall per phase).
3. **Pause-and-Preserve Protocol:** If ANY active process-tree boundary is exceeded during `Gate 00` or subsequent execution, pause immediately cleanly, flush all completed surface ledgers & memory telemetry snapshots to disk, record a structured `RESOURCE_BOUNDARY_PAUSE` receipt, and stop for Owner review.

### `R05` — Optional Mathematical Optimization (Strictly Separate Intervention)
1. **Trigger Condition:** Only invoke `R05` if `R01` + `R02` lifecycle isolation alone fails to keep process-tree incremental RSS comfortably below `2,048 MiB` (or if larger `v03` multi-template/cluster sample counts push full `(N, D)` array construction toward the limit).
2. **Mechanism:** Replace upstream `build_surface_matrix(npz, parts, full_idxs)` row expansion with **multiplicity-weighted unique-row assembly** (`Xu` indexed cleanly over `unique_cache_idx` + sample multiplicities `(u_idx, label, count)`) *before* materializing `X_tr`/`X_tu` in memory, avoiding even transient `(N_events, 4096)` `float64` matrix copies. *(Note: `v02` already deduplicated inside `_dedup_weighted`, **after** building expanded `X_tr`; `R05` shifts dedup upstream cleanly while auditing weighted mean/std parity explicitly!)*
3. **Strict Control Separation:** Must be evaluated in an explicit A/B parity run (`R05-off` vs `R05-on`) proving exact mathematical objective equivalence (mean/std computed identically using weights `mu`, exact same `n_samples` regularization denominator) and `<= 1e-12` metric/probability parity before adoption.

---

## 3. Gate `00` Execution Readiness Checklist (Unexecuted — Awaiting Explicit `OWNER:GO`)

| Gate Step | Required Input | Pass Condition | Status |
|---|---|---|---|
| `G00-1` Lifecycle Refactor Test | Immutable `v02` float32 cache + `R01`–`R04` harness | Reproduces preserved `v02` `stage0a2_eval_summary.json` (`0.0` / `<= 1e-12` drift) | `DESIGN_ONLY` |
| `G00-2` Process-Tree Memory Audit | Live Windows process-tree sampler | Process-tree `inc_peak_rss_mib <= 2,048.0 MiB` & host `avail >= 2,048 MiB` | `DESIGN_ONLY` |
| `G00-3` Optional `R05` Audit | Only if triggered by `G00-2` or scale budget | Explicit `R05` parity `<= 1e-12` & weighted-objective verification | `DESIGN_ONLY` |
| `G00-Exit` Gate Clearance | All `G00-1..3` receipts registered `proposed` | Unlocks bounded `Stage 0A.2R v03` sensor refinement ONLY upon separate `OWNER:GO` | `HOLD` |
