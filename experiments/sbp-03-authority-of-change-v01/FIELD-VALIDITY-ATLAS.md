# Field-Specific Validity & Temporal Authority Atlas (`Stage A`)

Evaluated across `12` crossed field-validity regimes x `5` seeds x `24` paired episodes (`N = 1,440` trials / `120` paired episode clusters per mode), separating publicly supplied IDs (`clean_id`) from ordinary noisy IDs (`noisy_id`, `sigma=0.08`).

## 1. Aggregate Mechanism Comparison (`V00..V07`)
| ID Mode | Mechanism | Accuracy | Harm Rate + 95% CI | Commit Coverage | Cond Risk (`harm|commit`) |
|---|---|---:|---:|---:|---|
| clean_id | V00_no_revision | 0.2083 | 0.7500 [0.7500, 0.7500] | 0.0000 | None |
| clean_id | V01_arrival_overwrite | 0.1667 | 0.8333 [0.8333, 0.8333] | 1.0000 | 0.833333 |
| clean_id | V02_packet_freshness | 0.5000 | 0.5000 [0.5000, 0.5000] | 1.0000 | 0.5 |
| clean_id | V03_source_time_gate | 0.5000 | 0.5000 [0.5000, 0.5000] | 1.0000 | 0.5 |
| clean_id | V04_field_conditioned_validity | 0.8333 | 0.1667 [0.1667, 0.1667] | 0.8333 | 0.2 |
| clean_id | V05_field_with_bounded_id_anchor | 0.8333 | 0.1667 [0.1667, 0.1667] | 0.8333 | 0.2 |
| clean_id | V06_explicit_version_and_authority | 1.0000 | 0.0000 [0.0000, 0.0000] | 0.8333 | 0.0 |
| clean_id | V07_stronger_info_diagnostic | 1.0000 | 0.0000 [0.0000, 0.0000] | 0.8333 | 0.0 |
| noisy_id | V00_no_revision | 0.2083 | 0.7500 [0.7500, 0.7500] | 0.0000 | None |
| noisy_id | V01_arrival_overwrite | 0.2083 | 0.7500 [0.7500, 0.7500] | 0.9167 | 0.727273 |
| noisy_id | V02_packet_freshness | 0.5833 | 0.4167 [0.4167, 0.4167] | 0.9167 | 0.363636 |
| noisy_id | V03_source_time_gate | 0.5833 | 0.4167 [0.4167, 0.4167] | 0.9167 | 0.363636 |
| noisy_id | V04_field_conditioned_validity | 0.8333 | 0.1667 [0.1667, 0.1667] | 0.7500 | 0.111111 |
| noisy_id | V05_field_with_bounded_id_anchor | 0.8333 | 0.1667 [0.1667, 0.1667] | 0.8333 | 0.2 |
| noisy_id | V06_explicit_version_and_authority | 1.0000 | 0.0000 [0.0000, 0.0000] | 0.8333 | 0.0 |
| noisy_id | V07_stronger_info_diagnostic | 1.0000 | 0.0000 [0.0000, 0.0000] | 0.8333 | 0.0 |

## 2. Historical Identity Utility vs Reassignment Harm (`03` vs `04`, `noisy_id`)
- **`03_hist_valid_id_useful` (historical ID helps recover valid update under corrupted current ID sig):**
  - `V04` (no anchor): accuracy `0.0000`
  - `V05` (bounded anchor, no retract check): accuracy `1.0000`
  - `V06` (retract-aware versioned authority + anchor): accuracy `1.0000`
- **`04_id_reassignment_invalidates_anchor` (H02 falsifier test!):**
  - `V05` (keeps using old anchor after reassignment!): stale overwrite harm = **`1.0000`**, accuracy = `0.0000`
  - `V06` (invalidates old anchor on `RETRACT`): stale overwrite harm = **`0.0000`**, accuracy = **`1.0000`**

## 3. Preregistered `H02` Gate Check vs `V02_packet_freshness` (`noisy_id`)
- `V06_explicit_version_and_authority`: `rel_harm_reduction = 1.0`, `passes_gate = False`.
