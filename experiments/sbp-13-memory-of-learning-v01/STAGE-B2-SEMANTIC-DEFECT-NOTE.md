# STAGE B2 SEMANTIC DEFECT & POST-FREEZE DISCLOSURE (`Section 12`)

- **Campaign:** `sbp-13-memory-of-learning-v01` (`FIREFLY XV · SBP-13`)
- **Qualification:** `HOLD`
- **Action Taken:** Preserved original `RESULTS.json`, `ADAPTIVE-POTENTIAL-PROBE-ATLAS.md`, `CAUSAL-PLASTICITY-RESTORATION-ATLAS.md`, `LEARNING-AGE-ACQUISITION-CURVES.json`, and `FROZEN-EXPERIMENTAL-DESIGN.json` verbatim without silent post-EVAL mutation or same-seed rerun.

## 1. Stage B2 / B3 Scientific Semantic Defect (`DEV` vs `EVAL` Input Distribution Mismatch)

1. **Root Cause (`src/stage_b_survival_and_age.py`):**
   - In `calibrate_stage_b_dev` (lines `511, 522`), neural `B2` probe support `Zp` and aging inputs `Za` were sampled from `rng_d.standard_normal` (isotropic Gaussian, per protocol *"neural targets and queries independent Gaussian"*).
   - In `run_stage_b_eval` (lines `634, 712`), `Zp` and `Z_last_age` were instead routed through `sample_real_inputs(..., ensure_full_rank=False)`.
   - Because `F4` (`sqrt(d/blocksize)` scaling) and `F5` (signed Hadamard orthogonal variance concentration) produce high per-step input norms compared to DEV `N(0, I)`, DEV selected unclipped single-sample `SGD (lr=0.10, wd=0.0001)` (`dev_mse_age0_100=0.466736`), which overflowed to `1.956e2 -> 2.98e38 (F4) -> NaN (F5)` at **Age 0** and `4.169e8` at **Age 10** in EVAL (`LEARNING-AGE-ACQUISITION-CURVES.json`), rendering `Gate C1` (`False`, `NaN`) and `Gate C2` (`False`) invalid for a scientific plasticity claim and additionally preventing significant ReLU unit death (`dead_unit_frac=0.1%` at Age 500 under zero-mean balanced `tanh` teacher).
2. **Disposition Per Section 12:**
   - Halted `Stage B2/B3` interpretation, preserved original outputs, recorded this defect in `STAGE-B2-SEMANTIC-DEFECT-NOTE.md` and Kammi V3 `graph_record_pain`, and withheld any amended Stage B2/B3 rerun on `[37101..41505]` pending an owner-amended execution contract with fresh independent EVAL seeds.

## 2. Documented Non-Computational Post-Freeze Key/String Repairs (`drift_files = 2`)

Original `FROZEN-EXPERIMENTAL-DESIGN.json` SHA-256 hashes remain preserved untouched:
1. `src/stage_e_continuity_vault.py` line `820`: fixed dictionary key typo `family_one_sided_upper_deg` -> `family_one_sided_upper` (`KeyError` before `RESULTS.json` write).
2. `src/build_sbp13_deliverables.py` lines `151-153, 199, 252`: removed erroneous `/6.0` division on already-formatted strings (`"5/6"`, `"6/6"` in `A0_reserve`).
- All math, model, data-generation, calibration, `Stage 0`, `Stage A`, `Stage C`, `Stage D`, and core `Stage E` vault files remained at zero post-freeze drift.
