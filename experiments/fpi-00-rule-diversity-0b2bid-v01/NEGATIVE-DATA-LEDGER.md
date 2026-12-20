# FPI-00 Stage 0B.2B-I-D — Negative Data, Failures & Resource Ledger

## 1. Scientific Negative Findings (`FPI-00-0B2BI-DIVERSITY-V01` -> **`Decision E`**)

1. **Null Novel-Operation Acquisition Across All `6` Matched Schedules:** Neither progressive curriculum (`D0`), exposure-matched shuffled batches (`D1`), nor direct uniform `S135` (`D2`) acquired held-out `GF(3)^4 -> GF(3)` rule inference:
   - `E1` unseen `TRAIN` rules (`D0 u120..u480`): `0.32631–0.34761` acc (vs support-free `0.36031` prior).
   - `E2` `TUNE_orig` rank-5 (`u600`): `0.31576–0.33268` acc (all `6` fits fail `>= 0.45` screen and lose `-0.007 to -0.014` vs `A2` withheld except `D2 s20261205` `+0.007`).
   - `E2` `TUNE_fullrank` (`u600`): `0.30613–0.34144` acc (`1.100–1.137` NLL vs exact Bayes `1.00000 / 0.00000`); disagreeing swap responses stayed random (`0.315–0.340` experienced vs `0.315–0.347` alt).
2. **`P` Helps Only High-Frequency Seen Anchors (`S2`), Slightly Hurting OOD `TUNE` Calibration:** While `CI-B` collapses `L4` (`99.5% -> 8.7%` `D0 s20261204`, `97.9% -> 35.0%` `s20261205`), on `TUNE_orig` `A0` incurs `+0.028 to +0.093 nat` *higher* NLL than `CI-B` on `5/6` fits.
3. **Rule-Exposure Frequency Drives `L4`, Not Ordering:** `D0` and `D1` share identical `21,600`-episode rule counts (`max_freq = 3,223–3,255` on `{r81, r83}`), and both retain `L4 = 97.9–99.7%` at `u600` (`eff_rank_2 = 2.11–2.42`, numerical `rank = 8`), whereas `D2` (`max_freq = 188–196`) scores `0.351–0.595` on `L4`. High matrix rank in `P` alone did NOT unlock OOD generalization.
4. **`Q1_M_readonly` Negative Audit (`Gate 01`):** Disabling query `M` writes without resetting `h` fails to rescue `P0` (`0.6693 -> 0.6293` `s20261204`; `0.5625 -> 0.5781` `s20261205`), whereas `Q2_h_reset` alone restores `0.9271 / 0.6832`.

## 2. Complete Resource Billing ([RESOURCE-LEDGER.jsonl](file:///C:/code%20land/clean-rust/experiments/fpi-00-rule-diversity-0b2bid-v01/RESOURCE-LEDGER.jsonl))

- **Billed Killed Run (`task-3582`):** `320.0 CPU-s` (`306.02s` measured on PID `47748` before kill due to unpooled `86,400` per-episode `generate_support_points_exact_rank` calls; remediated with 4,000-template geometry pooling so clean Gate 00–04 ran in `43.938s`).
- **Measured Clean Execution (`1,607.485 CPU-s`):** Gate 00–04 (`43.938s`) + `D0_s20261204` (`271.578s`) + `D1_s20261204` (`261.0s`) + `D2_s20261204` (`260.25s`) + `D0_s20261205` (`262.781s`) + `D1_s20261205` (`257.953s`) + `D2_s20261205` (`248.016s`) + supervisor/bootstrap overhead (`~2.0s`).
- **Grand Total:** **`1,927.485 / 2,400.0 CPU-s`** (`472.515s` unused), max inc RSS `133.31 MiB`, min avail RAM `5,150.09 MiB`.
