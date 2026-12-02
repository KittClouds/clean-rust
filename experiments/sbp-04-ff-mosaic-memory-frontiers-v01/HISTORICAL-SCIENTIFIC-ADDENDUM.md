# Historical Scientific Addendum (`FIREFLY V · SBP-03 Reconciliation`)

Prepared cleanly per Stage 0.3 and `note_0809159051ac4f8f` without re-running `SBP-03`:

## 1. Stage A Harm vs Valid-Omission & Conditional-Risk Denominator Reconciliation
In `SBP-03` `stage_a_validity.py`, `_score_episode` recorded `harm = 1.0` whenever final slot accuracy failed (`!= 1.0`), conflating **wrongful committed overwrites** with **omissions of valid operations** (`valid_omission`). Reconciled denominators on `noisy_id` (`12` regimes x `120` paired episodes = `1,440` trials; `120` independent clusters):

| Mechanism | `commit_cov` | Combined Failure (`harm` in V) | Wrongful Committed Action | Valid-Update Omission | Conditional Risk (`wrong_commit / commits`) | Preserved Gate Note |
|---|---:|---:|---:|---:|---|---|
| `V00_no_revision` | `0.0000` | `0.7500` | **`0.0000`** | `0.7500` | `None` (undefined at `0` commits!) | Total inaction omission != committed harm |
| `V01_arrival_overwrite` | `0.9167` | `0.7500` | `0.6667` (`8/12`) | `0.0833` | `8/11 = 0.727273` | — |
| `V02_packet_freshness` | `0.9167` | `0.4167` | `0.3333` (`4/12`) | `0.0833` (`1/12` `07_conflicting`) | `4/11 = 0.363636` | Baseline illegally over-committed invalid ops |
| `V04_field_conditioned` | `0.7500` | `0.1667` | `0.0833` (`1/12` `07_conflicting`) | `0.0833` (`1/12` `03_hist_id`) | `1/9 = 0.111111` | — |
| `V05_field_bounded_anchor` | `0.8333` | `0.1667` | `0.1667` (`2/12`: `04`, `07`) | `0.0000` | `2/10 = 0.200000` | Anchor hurt `04_id_reassignment` (`1.0`) |
| `V06_explicit_version_auth` | `0.8333` | `0.0000` | **`0.0000`** | **`0.0000`** | `0/10 = 0.000000` | **Original raw gate preserved as `False` (`0.8333 < 0.9167 - 0.02`); valid-opp coverage = `1.0000`** |

We **do not** retroactively alter `SBP-03`'s `H02` raw commit-coverage gate failure (`False`); going forward in `SBP-04`, co-primary metrics separate `wrong_commit` from `valid_omission` and `valid_opportunity_coverage`.

## 2. `SBP-03` Development-Exposure Chronology (`V06`, `C5`, `C9`) & Family Independence
- During `SBP-03` development (`DEVELOPMENT-REPORT.md`), three refinements occurred *after* initial exploratory runs on `FROZEN_SEEDS` (`[611..1055]`):
  1. `V06` clean-ID anchor invalidation check + `V07` conflict payload clearing,
  2. `C5_unified_calibrated` feature upgrade (`linear -> bilinear` conjunction terms) alongside `C9` removal of leaky `sp["reg"] == 1` branch,
  3. `S5 - S1` net byte delta prose fix (`+252 B`).
- **SBP-04 Discipline Remediation:** Seed disjointness alone is insufficient for true OOD robustness; `SBP-04` separates `DEV_TUNE_FAM` (Rademacher sub-Gaussian `K=14` distractors, seeds `[1001..1003]`) structurally from frozen `EVAL_PRIMARY_FAM` (Haar QR subspaces, Zipf skewed frequencies, correlated noise bursts, seeds `[1101..1505]`).

## 3. Preserved Parent Anchors (`7` files across `SBP-00..SBP-03`): Verified untouched (`0` modifications).
