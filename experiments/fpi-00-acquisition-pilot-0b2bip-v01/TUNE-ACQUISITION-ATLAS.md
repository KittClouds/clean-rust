# FPI-00 Stage 0B.2B-I-P — TUNE Acquisition Atlas (`DEV_TUNE_0B2B`)

Comprehensive frozen evaluation across best-`TUNE` checkpoints of all four principal pilot arms (`240` episodes, `3,840` queries, `27` disjoint rules).

## 1. Training vs Generalization Trajectory Summary (`8` Epochs)

| Arm (`Arch x Seed`) | Best Ep | TRAIN Ep1 Acc / Loss | TRAIN Ep8 Acc / Loss | Best TUNE Acc / CLL | Ep8 TUNE Acc / CLL | Rank-5 Best TUNE Acc / CLL |
|---|---:|---:|---:|---:|---:|---:|
| `P0_MatchedFixedP_W64` `s20261204` | `2` | `0.33119 / 1.10131` | `0.36690 / 1.09377` | `0.32891 / 1.10046` | `0.32370 / 1.10412` | `0.33659 / 1.10049` |
| `P1_PlasticCTM_FastP_T4_W64` `s20261204` | `1` | `0.33652 / 1.10095` | `0.39630 / 1.07774` | `0.31745 / 1.10558` | `0.31719 / 1.14018` | `0.31510 / 1.10803` |
| `P0_MatchedFixedP_W64` `s20261205` | `1` | `0.33588 / 1.10180` | `0.36765 / 1.09304` | `0.32891 / 1.10168` | `0.33203 / 1.10448` | `0.32422 / 1.10280` |
| `P1_PlasticCTM_FastP_T4_W64` `s20261205` | `1` | `0.33437 / 1.10176` | `0.38872 / 1.08471` | `0.32292 / 1.10172` | `0.29948 / 1.14303` | `0.30729 / 1.10266` |

## 2. Frozen Support Ablation Suite (`A0` Native vs `A1` No-Support vs `A2` Label-Withheld vs `A3` Alternate Rule)

| Arm | `A0` Seq Acc / CLL | `A0` Indep-Fork Acc / CLL | `A1` No-Supp Rank-5 Acc / CLL | `A2` Withheld Rank-5 Acc / CLL | `A3` Disagree Follow-Alt / Follow-Orig (`n=650`) |
|---|---|---|---|---|---|
| `P0 s20261204` | `0.32891 / 1.10046` | `0.32812 / 1.10083` | `0.32878 / 1.10011` | `0.32682 / 1.10018` | `0.31231 / 0.33385` |
| `P1 s20261204` | `0.31745 / 1.10558` | `0.31380 / 1.10515` | `0.31706 / 1.10158` | `0.31510 / 1.10186` | `0.32769 / 0.33077` |
| `P0 s20261205` | `0.32891 / 1.10168` | `0.32422 / 1.10186` | `0.32096 / 1.10209` | `0.32096 / 1.10191` | `0.34154 / 0.32154` |
| `P1 s20261205` | `0.32292 / 1.10172` | `0.32474 / 1.10205` | `0.32031 / 1.10265` | `0.32422 / 1.10235` | `0.32462 / 0.33692` |

## 3. Matched Rule-Clustered Contrasts & Pre-Registered Pilot Screens (`n_rules = 27`)

- **Seed `20261204` (`P1` vs `P0`):**
  - `ALL` CLL (`P1 - P0`): `+0.00512` (`95% CI: [+0.000556, +0.010381]`, higher NLL = worse for `P1`), Acc diff `-0.011458` (`[-0.035682, +0.010042]`).
  - `Rank-5` CLL (`P1 - P0`): `+0.007545` (`[+0.001005, +0.014217]`), Acc diff `-0.021484` (`[-0.060378, +0.012929]`).
  - `P1 A0 - A2` Rank-5 Acc gain: `0.00000`, CLL gain `-0.00617`; `passes_acq_screen = false`, `passes_incremental_over_p0_all = false`.
- **Seed `20261205` (`P1` vs `P0`):**
  - `ALL` CLL (`P1 - P0`): `+0.000041` (`[-0.000845, +0.000989]`), Acc diff `-0.00599` (`[-0.020966, +0.007319]`).
  - `Rank-5` CLL (`P1 - P0`): `-0.000144` (`[-0.001510, +0.001144]`).
  - `P1 A0 - A2` Rank-5 Acc gain: `-0.01693`, CLL gain `-0.00031`; `passes_acq_screen = false`, `passes_incremental_over_p0_all = false`.

## 4. Scientific Finding

Neither `P0` nor `P1` acquired out-of-distribution `GF(3)^4 -> GF(3)` rule execution from support experience within the locked 8-epoch (`240`-step) budget. `P1` fit `DEV_TRAIN_0B2B` slightly more aggressively than `P0` (`0.3963` vs `0.3669`), but that optimization translated monotonically into `DEV_TUNE_0B2B` NLL overfitting (`1.1056 -> 1.1402` and `1.1017 -> 1.1430`) rather than transferable Bayesian acquisition.
