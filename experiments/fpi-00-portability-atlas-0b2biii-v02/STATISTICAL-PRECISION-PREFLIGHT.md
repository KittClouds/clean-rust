# Statistical Precision Preflight

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`

## 1. Achieved Sample Sizes vs Adequacy Targets

| Metric | Target | Achieved | Status |
| :--- | :--- | :--- | :--- |
| `Pop_C_K` episodes | `216` | `216` (`27` rules, `3,456` queries) | PASS |
| `Pop_C_G_Novel` episodes | `>= 54` | `89` (`1,424` queries; no synthetic regeneration needed) | PASS |
| `Pop_C_G_Novel` unique `orig` rules | `>= 20` | `26` | PASS |
| `Pop_C_G_Novel` unique `trans` rules | `>= 15` | `26` | PASS |
| `Pop_A_ALIGN_FIT` | Non-overlapping `TRAIN` | `629` (`108` rules) | PASS |
| `Pop_A_ALIGN_CHECK` | Held-out disjoint `TRAIN` | `120` (`27` rules) | PASS |

## 2. Inference Precision & Design-Effect Contract

- **Dependence-Aware Resampling (`4,000` bootstrap reps):** All intervals resample at the coarse conservative `rule_idx` cluster level (`27` clusters on `Pop_C_K`, `26` clusters on `Pop_C_G_Novel`), wider than episode-level i.i.d. intervals.
- **Observed Cluster-Level Half-Widths (95% CI):**
  - `G05 - G01` accuracy (`Pop_C_K`): `+/- 0.050` (`04->05`: `[+0.0315, +0.1311]`), `+/- 0.066` (`05->04`: `[+0.0596, +0.1921]`).
  - `G05 - G01` accuracy (`Pop_C_G_Novel`): `+/- 0.073` (`04->05`: `[+0.0272, +0.1739]`), `+/- 0.069` (`05->04`: `[+0.0251, +0.1636]`).
  - `G09 - G14_Donor` accuracy (`Pop_C_G_Novel`): `[0.0, 0.0]` (`04->05`, zero discrepancy on 100% coverage) and `[-0.0238, 0.0]` (`05->04`, `97.75%` coverage).
- **Precision Sufficiency:** Because observed Screen S2/S4 deficits on `G05` (`13–19 pp` accuracy deficit, `49%–52%` action RMS error) and observed gains on `G09` (`+15–28 pp` over controls, `0.0–0.008 TV` vs donor) far exceed cluster CI half-widths, all primary directional and Screen S1–S4 decisions are robustly powered.
