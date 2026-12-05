# FPI-00 Stage 0B.2B-I-P — Acquisition Pilot Execution Contract

- **Campaign:** `fpi-00-acquisition-pilot-0b2bip-v01`
- **Proposed run:** `FPI-00-0B2BI-PILOT-V01`
- **Authorization:** `BOUNDED_ACQUISITION_TRAIN_TUNE_ONLY`
- **Qualification:** `HOLD`
- **Science Lead:** Scientist 1 | **Operator:** Antigravity

## 1. Mission & Scope

Determine whether fresh `W64` `P1_PlasticCTM_FastP_T4_W64` (relative to matched `P0_MatchedFixedP_W64`) can be trained on the `E2-OP` (`GF(3)^4 -> GF(3)` ternary affine) acquisition interface across `DEV_TRAIN_0B2B` (`1,080` episodes, `135` rules) and `DEV_TUNE_0B2B` (`240` episodes, `27` rules) to:
1. Acquire out-of-distribution operational functionality from support experience (`A0 vs A1/A2`),
2. Respect public identifiability vs structural ambiguity (`rank < 5` twin invariance and common-query rank progression),
3. Causally utilize acquired fast weights `P` at query time (`CI-A vs CI-B vs CI-C`), and
4. Outperform matched non-plastic fixed-`P` control `P0`.

## 2. Hard Non-Execution & Safety Boundaries

1. **No `DEV_CONFIRM_0B2B` materialization or execution:** Confirmed `confirmation_materialized = false`; `54` sealed rule identities remain strictly unmaterialized ([PILOT-POPULATION-LOCK.json](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquisition-pilot-0b2bip-v01/PILOT-POPULATION-LOCK.json)).
2. **CPU-only discipline:** `CUDA_VISIBLE_DEVICES="-1"`, `torch.set_num_threads(2)`, `BelowNormal` process priority (`0x4000`), `<= 2,400.0 CPU-s` cumulative cap across ALL development failures, Gate 00–04, principal fits, and Gate 06–10 evaluation; `<= 2,048 MiB` incremental RSS; `>= 2,048 MiB` available host RAM; `<= 1,800 s` wall per phase.
3. **Strict parent custody & asset preservation:** Zero modifications to Stage `0B.1`, `0B.2A`, `0B.2B-I`, `BANK-08`, or parent checkpoints. No transplant / donor-exchange trials.
4. **Verbatim parent update-law preservation:** Inherited exact constants from `fpi_0b1_models.py`: `ETA_0_DEFAULT = 0.35`, `Z_MIN_RAW = 0.25`, `Z_SKIP_TOL = 1e-4`, `LAMBDA_P = 0.02`, `E_MAX = 4.0`, `P_MAX = 4.0`, `EPS = 1e-4` ([PARENT-UPDATE-LAW-INHERITANCE-RECEIPTS.json](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquisition-pilot-0b2bip-v01/PARENT-UPDATE-LAW-INHERITANCE-RECEIPTS.json)).
5. **Post-TUNE checkpoint immutability:** `ckpt_best_tune.pt` verified read-only (`eval()`, `requires_grad_(False)`) before and after Gates 06–10 ([PILOT-CHECKPOINT-INTEGRITY-RECEIPTS.json](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquisition-pilot-0b2bip-v01/PILOT-CHECKPOINT-INTEGRITY-RECEIPTS.json)).

## 3. Common Training Protocol (Locked at Benchmark Gate 03/04)

- **Architectures:** `P0_MatchedFixedP_W64` (`43,899` fixed + `64 h + 96 M = 44,059`) vs `P1_PlasticCTM_FastP_T4_W64` (`43,457` fixed + `64 h + 96 M + 512 P = 44,129`).
- **Seeds:** `20261204`, `20261205`.
- **Locked horizon:** `8` common epochs (`240` optimizer steps per arm; batch size `36` bucketed by `k_supp`; AdamW `lr = 3e-3`), selected from Gate 03 benchmark (`seed=99999`: `P0_1ep = 11.141s`, `P1_1ep = 12.984s`, projected total `569.5 CPU-s`).
- **Realized cumulative billing:** `645.717 / 2,400.0 CPU-s` (`1,754.283 CPU-s` unused margin), min host RAM available `4,138.08 MiB`, max inc RSS `123.78 MiB` ([PILOT-RESOURCE-LEDGER.jsonl](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquisition-pilot-0b2bip-v01/PILOT-RESOURCE-LEDGER.jsonl)).
