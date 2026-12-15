# FPI-00 Stage 0B.2B-I-L — Predecessor Custody & Implementation Audit

## 1. Predecessor Verification (`Gate 00`: `PASS_NO_MATERIAL_IMPLEMENTATION_DEFECT`)

- **Checkpoints ([PREDECESSOR-INTEGRITY-RECEIPTS.json](file:///C:/code%20land/clean-rust/experiments/fpi-00-failure-localization-0b2bil-v01/PREDECESSOR-INTEGRITY-RECEIPTS.json)):** All `8` frozen predecessor `.pt` files (`ckpt_best_tune.pt` and `ckpt_ep8.pt` for `P0` and `P1`, seeds `20261204` and `20261205`) matched `PILOT-CHECKPOINT-INTEGRITY-RECEIPTS.json` bit-for-bit (`all_8_checkpoints_verified_immutable = true`).
- **Inherited Update Constants:** All `7` constants in `PlasticCTMFastPW64` exact: `ETA_0_DEFAULT=0.35`, `LAMBDA_P=0.02`, `Z_MIN_RAW=0.25`, `Z_SKIP_TOL=1e-4`, `EPS=1e-4`, `E_MAX=4.0`, `P_MAX=4.0`.
- **Protected Population Boundary:** `confirmation_materialized = false`.

## 2. Twelve-Point Training & Evaluation Code Audit

Audited `e2op_pilot_models.py`, `e2op_pilot_env.py`, `run_0b2bip_gate00_04.py`, `run_0b2bip_pilot.py`, `fpi_0b1_models.py`, and `fpi_0b1_full_models.py`:

| Audit Responsibility | Verdict | Observed Code Mechanism |
|---|---|---|
| 1. Episode reset | **PASS** | `forward_e2op_batch` initializes zero `h`, `M_payload`, `M_meta=-1`, `P_blocks`; `E2OPSerialArm.reset()` mirrors bit-for-bit. |
| 2. Padding & masks | **PASS** | `make_epoch_batches` buckets strictly by homogeneous `k_supp` (`4,8,16,24,32`); zero padding steps; `FB_mask=True` only on `t < k_supp`. |
| 3. Phase transitions | **PASS** | Disjoint loops `Phase A` (support) -> boundary snapshot -> `Phase B` (query); phase bits `[12:14]` one-hot `[1,0]` vs `[0,1]`. |
| 4. Loss normalization | **PASS** | `CrossEntropyLoss()` uniformly averages over `N * k_qry` (`k_qry = 16` fixed across all episodes). |
| 5. Label & prob assoc | **PASS** | `p_src` softmax captured BEFORE support feedback; `Y_qry` aligned `[N, k_qry]`. |
| 6. Support grad flow | **PASS** | End-to-end differentiable through `h`, `M`, and `P` unless `detach_P_grad=True`; FD `rel_err <= 5.21e-6`. |
| 7. Batch composition | **PASS** | `1,080` `TRAIN` eps -> `30` exact homogeneous batches/epoch (`size=36`), identical shuffle permutation for `P0` & `P1`. |
| 8. Optimizer updates | **PASS** | `8` epochs × `30` batches = `240` `AdamW(lr=3e-3, wd=1e-4, clip=2.0)` steps verified. |
| 9. Query FB exclusion | **PASS** | `Phase B` never accesses `FB_mask`, `FB_vec`, `FB_y`, `m_write_fb`, or `gru_fb`. |
| 10. Query `P` freeze | **PASS** | `apply_P_delta_update` omitted in `Phase B`; `torch.equal(P_blocks, P_supp_end)` and `blk1 == 0.0` asserted. |
| 11. Checkpoint select | **PASS** | Saves `ckpt_best_tune.pt` strictly on min `DEV_TUNE` `clipped_logloss` with slow weights frozen and hash-checked. |
| 12. `M` writes & collisions | **PASS (Note)** | Exact Stage `0B.1` inheritance: `_step_infer` blends `0.5 * M_old + 0.5 * tanh(obs_v)` before `read_M` on every support & query step, overwriting half of the target slot's support payload at sequential query read time. |

## 3. Predecessor Resource Ledger Reconciliation (`645.717 CPU-s`)

- **Measured Execution (`585.6696 CPU-s`):** Gate 00–04 (`41.7656s`) + `4` principal fits (`104.905 + 148.015 + 106.141 + 153.062 = 512.123s`) + Gate 06–10 (`31.781s`).
- **Estimated Conservative Failure Allocations (`60.0 CPU-s`):** `task-3296` (`20.0s`), `task-3301` (`20.0s`), `task-3321` Gate 06 aborted retry (`20.0s`).
- **Wrapper/Rounding Delta:** `+0.0474s` (`total = 645.717 CPU-s`). Zero silent omissions.
