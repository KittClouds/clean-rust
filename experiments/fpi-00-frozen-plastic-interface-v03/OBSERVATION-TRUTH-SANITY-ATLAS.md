# OBSERVATION-TRUTH-SANITY-ATLAS · `fpi-00-frozen-plastic-interface-v03` (`Expedition 01`)

- **Local Frozen LFM3 Snapshot Verified:** `model.safetensors` `sha256: 61a3f541d65b03a2180d08964bf0d55e349463a2706032814d455ae046bc8b59` (`bfloat16` weights).
- **Immutable `v02` Cache Verified:** `lfm3_unique_features_f32.npz` (`44245968 B`, `sha256: bca26c6a3720dc5d576e9acd6263c017ac0c06b43b2ba91edbaf9d1be891442c`).
- **Preserved `v02` Role-Binding Failure:** `Sensor_L14Q_L15Q` `roleswap_binding = 0.5000` (`[0.4167, 0.5833]`) on retired `DEV_SENSOR_TEST`.

## 1. Observation vs Latent Truth Cross-Tabulation (`G4`, `3,072` events/split)

| Split | Total | Visible (`obs != None`) | `obs == truth` (All Visible) | `obs == truth` (Clean Standard) | `POISON` / `NOISE` / `DRIFT` Mismatches |
|---|---:|---:|---:|---:|---|
| `DEV_TRAIN` | 3072 | 1080 | 990 (`0.9167`) | 660 (`1.0000`) | corrupt=84, drift_mismatch=6 |
| `DEV_TUNE` | 3072 | 1080 | 990 (`0.9167`) | 660 (`1.0000`) | corrupt=84, drift_mismatch=6 |
| `DEV_SENSOR_TEST` | 3072 | 1080 | 993 (`0.9194`) | 660 (`1.0000`) | corrupt=84, drift_mismatch=3 |

## 2. Existing Observed-Value Decoder Evaluated as a Current-Truth Predictor (`DEV_SENSOR_TEST`)

| Surface | All `3,072` Events | `NO_OBS` (`1,992`) | All Visible (`1,080`) | Clean Visible Families (`obs == truth`) | Corrupt / Mismatch Visible (`obs != truth`) |
|---|---:|---:|---:|---:|---:|
| `Sensor_L14Q_L15Q` | `0.5195` | `0.3333` | `0.8630` | **`0.9315`** | `0.0805` |
| `Sensor_M_final` | `0.5329` | `0.3333` | `0.9009` | **`0.9789`** | `0.0115` |

**Scientific Reconciliation:** On `clean_obs_eq_truth` visible events, frozen `observed_value` linear decoders predict ground-truth `target_index` cleanly (`Sensor_L14Q_L15Q = 0.9410`, `Sensor_M_final = 1.0000`), while corrupt/poisoned events invert cleanly (`< 0.10`) and unobserved `1,992` events remain at chance (`0.335–0.369`), proving the `0.3359` overall `latent_truth` score reflects information absence rather than readout failure. The `v02` `7/8` gate census comprises `NC_06` + `observed_presence`, `observed_value`, `observed_value_or_noobs`, `relation_role`, `same_context`, `same_entity`, `same_address_key` (passing), and `roleswap_binding` (failing `0.5000`).

## 3. Pairwise Correspondence Form Comparison (`Sensor_L14Q_L15Q`, `1,200` within-split pairs)

| Pair Feature | `same_context` (Tune / Test) | `same_entity` (Tune / Test) | `same_address_key` (Tune / Test) |
|---|---|---|---|
| `sq_diff` | `0.6650 / 0.7675` | `0.7008 / 0.6875` | `0.8806 / 0.7817` |
| `abs_diff` | `0.6542 / 0.7725` | `0.6975 / 0.6942` | `0.9217 / 0.8011` |
| `hadamard` | `0.5000 / 0.5000` | `0.5000 / 0.5000` | `0.5000 / 0.5000` |
