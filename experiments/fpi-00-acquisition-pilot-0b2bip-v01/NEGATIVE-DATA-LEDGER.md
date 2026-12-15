# FPI-00 Stage 0B.2B-I-P — Negative Data, Failures & Custody Ledger

Complete, honest log of all negative scientific results, training/evaluation failures, billed development reruns, and historical custody reconciliation.

## 1. Scientific Negative Findings (`FPI-00-0B2BI-PILOT-V01`)

1. **Out-of-Distribution Rule Acquisition Null Result:** Under `8` epochs (`240` optimizer steps) on `DEV_TRAIN_0B2B` (`1,080` eps / `135` rules), neither `P0_MatchedFixedP_W64` nor `P1_PlasticCTM_FastP_T4_W64` acquired out-of-distribution `GF(3)^4 -> GF(3)` rule inference on `DEV_TUNE_0B2B` (`240` eps / `27` disjoint rules). Both seeds stayed near uniform chance (`0.317–0.329` overall, `0.307–0.337` rank-5).
2. **`P1` Train-Rule Overfitting & Degradation:** While `P1` lowered `DEV_TRAIN` NLL faster than `P0` (`1.0777` vs `1.0938` `s20261204`; `1.0847` vs `1.0930` `s20261205`), `P1`'s `DEV_TUNE` NLL degraded monotonically after epoch `1` (`1.1056 -> 1.1402` and `1.1017 -> 1.1430`).
3. **Zero Support-Conditioned Disambiguation (`A0 vs A1/A2/A3` & Twins):** Withholding labels (`A2`) or removing support (`A1`) did not hurt `P1`; on `s20261204` (`P1`), native `A0` was `0.00472 nat` worse on overall CLL than `A2` label-withheld (`[+0.000406, +0.009685]`). On `A3_alt_op` disagreeing queries (`n=650`), `P1` followed alternate labels at random (`0.3277` and `0.3246`).
4. **Non-Utility of Acquired `P` on `TUNE` (`CI-A vs CI-B/C`):** Although `P` causally altered output distributions (`q0` TV `0.0059–0.0150`), post-support zeroing `P` (`CI-B`) improved `s20261204` `TUNE` NLL (`1.10558 -> 1.10123`) and differed by only `+0.000737 nat` on `s20261205` (with lower accuracy `0.32292` vs `0.32500`).
5. **Pre-Pilot Reference Negative Control (`6_NegativeCtrl_RealLinearLMS`):** Confirmed real linear regression degrades calibration (`1.17628` `TUNE` NLL vs `1.09861` uniform), validating non-linear modular complexity of `E2-OP`.

## 2. Operational & Engineering Defects Billed in `PILOT-RESOURCE-LEDGER.jsonl`

| Event / Task | Root Cause | Billed CPU-s | Remediation |
|---|---|---:|---|
| `task-3296` | Missing `import math` in `run_0b2bip_gate00_04.py` | `20.0` | Added `import math` cleanly (`task-3306` exited `0`) |
| `task-3301` | `float64` central-FD batch meta tensors promoted model inputs from `float32` (`grad_norm=0` check / dtype mismatch) | `20.0` | Preserved integer `meta` dtypes (`Addr_idx`, `Ctx_idx`) while promoting float tensors to `float64` |
| `task-3321` Gate 06 crash | Gate 05 (`4` fits x `8` epochs = `512.123 CPU-s` verified in `PILOT-TRAINING-TRAJECTORIES.jsonl`) completed, then Gate 06 `A3_alt_op` raised `KeyError: 'supp_xy'` because `alt_eps` used `'supp_orig'/'q_orig'`; subsequent retry also hit `KeyError: 'req_rank'` on `res_a_eps` | `20.0` | Fixed `ep.get(...)` schema fallbacks in `e2op_pilot_models.py` & `run_0b2bip_pilot.py`; added `--eval-only-existing-fits` so completed Gate 05 fits were NOT re-trained; verified in `task-3366` (`exit 0`, total cumulative `645.717 / 2400.0 CPU-s`) |

## 3. Stage `0B.2B-I` Duplicate Custody Run Resolution

Searched live Kammi V3 during Stage `0B.2B-I-P` Gate 00 and confirmed duplicate V3 run keys `research:run:fpi-00-acquisition-witness-0b2bi-v01:fpi-00-0b2b-i-instrument-v01:20261203t051920z:a001` and `...:20261203t051947z:a001` correspond to a **single physical Stage `0B.2B-I` execution (`9.9063 CPU-s`)** whose first V3 client invocation parsed `'run_key'` instead of `res['run']['key']` after server persistence, prompting an automatic retry 27s later. Preserved immutable under V3 append-only custody rules.
