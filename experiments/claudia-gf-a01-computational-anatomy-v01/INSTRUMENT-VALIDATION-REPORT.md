# INSTRUMENT-VALIDATION-REPORT · `CLAUDIA-GF-A01`

**Stage:** Expedition 00 (`Lab Setup, Custody Verification, Checkpoint Genealogy, and Validation Gates`)  
**Gate Disposition:** `PASS` (`overall_gate_00: "PASS"`)  
**Source Receipt:** [STAGE-00-DISPOSITION.json](file:///C:/code%20land/clean-rust/experiments/claudia-gf-a01-computational-anatomy-v01/STAGE-00-DISPOSITION.json)

---

## 1. Environment & Resource Enforcement (`src/common/resource_guard.py`)

Verified across all Gate 00 executions in [RESOURCE-LEDGER.jsonl](file:///C:/code%20land/clean-rust/experiments/claudia-gf-a01-computational-anatomy-v01/RESOURCE-LEDGER.jsonl):

- **CPU-Only Execution:** `CUDA_VISIBLE_DEVICES="-1"`, `cuda_initialized: false` verified on every run.
- **Bounded Threading:** `OMP_NUM_THREADS=2`, `MKL_NUM_THREADS=2`, `threads: 2` (`torch.set_num_threads(2)`, `torch.set_num_interop_threads(1)`).
- **OS Priority Verification:** Windows `BELOW_NORMAL_PRIORITY_CLASS` (`0x4000`) verified (`priority_verified: true`).
- **Peak Memory & Telemetry:** Gate 00 main reproduction run (`exp00_all`) finished cleanly in `wall_s: 312.919`, `cpu_s: 534.562`, `start_rss_mib: 495.109`, `peak_rss_mib: 1780.676`, `incremental_peak_rss_mib: 1285.567` (`<= 2048 MiB` ceiling), `host_free_end_mib: 5218.67`. Controls run (`exp00_controls`) finished in `wall_s: 5.031`, `incremental_peak_rss_mib: 986.34`, `host_free_end_mib: 5204.8`.
- **Bytecode Suppression:** Executed with `python -B` (zero `__pycache__` artifacts).

## 2. Custody & Mirror Integrity Verification

- Verified `C:\kammi-preservation\20261201-claudia-gf-v01-preservation-v01\PRESERVATION-MANIFEST.json` matches `D:\kammi-preservation\20261201-claudia-gf-v01-preservation-v01\PRESERVATION-MANIFEST.json` (`19149b0eac3d94ac76b6cdc89f85924e012baceee917b948298a327879372114`).
- `368/368` C: mirror files verified by SHA-256 (`0` missing, `0` mismatch), `PRESERVATION-RECEIPT.json` identical across all copies, historical `SEALED.json` `336/336` verified intact.
- Parent artifacts (`claudia-gf-v01`, `D:\codex-runs\claudia-gf-v01`, `Claudia/`, `ff-s15-bank-04`, `ff-s15-bank-05`) left unmodified.

## 3. 129-Checkpoint Genealogy ([CHECKPOINT-GENEALOGY.json](file:///C:/code%20land/clean-rust/experiments/claudia-gf-a01-computational-anatomy-v01/CHECKPOINT-GENEALOGY.json))

- **Total Discovered Checkpoints:** `129`
  - `primary_full`: `41`
  - `growth_curve_checkpoint`: `44` (`n512` / `n2048` independent training runs)
  - `subset_gate_sub128`: `37`
  - `historical_readonly`: `5`
  - `subcheck_pre_run`: `2`
- **Explicit Preservation Caveat:** `optimizer_state_retained: false`, `raw_predictions_retained: false`, `activation_traces_retained: false`, and `is_continuous_temporal_snapshot: false` (sample-size growth checkpoints are independent runs rather than optimizer snapshots along a single trajectory).

## 4. Exact CPU Reproduction & Pilot Timing ([REPRODUCTION-RECEIPTS.json](file:///C:/code%20land/clean-rust/experiments/claudia-gf-a01-computational-anatomy-v01/REPRODUCTION-RECEIPTS.json))

All `14` representative checkpoints loaded with `weights_only=True` (`raw_state_dict` for `gf_curriculum`, `bank_ckpt_dict` for `BANK`) matched prior CUDA evaluation receipts with **`max_metric_diff_vs_cuda = 0.0`** (`exact`):

- **`gf_curriculum` (`8` models across `DEV_IN`, `DEV_EXTRAP_DEPTH`, `DEV_EXTRAP_SIZE`):** `typed_mlp`, `ruler_baseline`, `tp_v2`, `tp_v3`, `rgcn_v2`, `rgcn_v3`, `e1_tp_to_rgcn`, `e4_coupled_recurrent` (`0.0` max diff).
- **`BANK-v4` & `BANK-v5` (`6` models):** `v4:rgcn_v3`, `v4:e1_tp_to_rgcn`, `v4:e4_coupled_recurrent`, `v5:rgcn_v3`, `v5:e1_tp_to_rgcn`, `v5:e4_coupled_recurrent` (`0.0` max diff).
- **2-Thread CPU Pilot Latency:** `gf:tp_v3` `4.441 ms/root`, `gf:rgcn_v3` `5.658 ms/root`, `gf:e1_tp_to_rgcn` `7.313 ms/root`, `gf:e4_coupled_recurrent` `9.981 ms/root`, `v4:e1_tp_to_rgcn` `2.286 ms/root`.

## 5. Mandatory FIREFLY-IV Scorer & Instrumentation Controls ([SCORER-NEGATIVE-CONTROLS.json](file:///C:/code%20land/clean-rust/experiments/claudia-gf-a01-computational-anatomy-v01/SCORER-NEGATIVE-CONTROLS.json))

All `8` controls passed (`all_passed: true`), surfacing two mandatory instrumentation findings before Expedition 01+:

| Control | Outcome | Verified Measurement / Structural Finding |
|---|---|---|
| `NC_A01` | `PASS` | `shared_param_ptrs: 0`, `shared_ws_ptr: false`, `arm2_unaffected_after_arm1_inplace_zero: true` |
| `NC_A02` | `PASS` | Execution order invariance `e1_order_max_diff: 0.0`, `e4_order_max_diff: 0.0` |
| `NC_A03` | `PASS` | Hook parity `0.0` across `c_readout`, `q_readout`, `rgcn_layer`, `tp_core.reach_edge_net`; **structural bypass found:** `E1_TPToRGCN` invokes `tp_core.prepare_world`/`compose_rounds` directly instead of `tp_core.forward()` |
| `NC_A04` | `PASS` (`CAVEAT`) | Zero-filled tensors trigger deterministic `argmax == 0` ties granting `0.3125` `gf_fq`, `0.1689` `gf_clause`, `0.5625` `bank_mode`, `0.5391` `bank_cleg`, `0.2778` `bank_act_in_opt`; A01 scorers must explicitly flag/exclude ties |
| `NC_A05` | `PASS` | `gf_target_mutation_max_diff: 0.0`; `BANK` diagnostic inputs blocked under ordinary mode |
| `NC_A06` | `PASS` | Candidate reordering leaves world state invariant (`0.0`), `fq_acc` invariant (`0.0`), candidate rep equivariant (`0.0`) |
| `NC_A07` | `PASS` | `state_dict` SHA-256 and `world_state` SHA-256 unchanged across sequential queries |
| `NC_A08` | `PASS` | Injected `64.0 MiB` tracked at `+63.69 MiB` RSS / `+71.78 MiB` Private; `e1_param_bytes: 4317388`, `e1_ws_bytes_16roots: 1547776` |
