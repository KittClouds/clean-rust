# AE-01 Exact Identifiability Atlas

Generated automatically by `ae01_cli generate-all` using exact version-space & program-enumeration ground-truthing.

## 1. Open Split Identifiability Breakdown

| Split | Total | L0 | L1 | L2 | Identifiable | Underidentified | Conflicting | Ambiguous Ref | Partial Obs | Delayed |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| AE-TRAIN | 4000 | 400 | 600 | 3000 | 3415 | 565 | 20 | 175 | 429 | 598 |
| AE-DEV | 800 | 100 | 200 | 500 | 692 | 103 | 5 | 29 | 84 | 124 |
| AE-SELECT | 800 | 100 | 200 | 500 | 695 | 100 | 5 | 34 | 84 | 125 |
| AE-STRESS | 600 | 0 | 100 | 500 | 600 | 0 | 0 | 0 | 0 | 297 |

## 2. Structural Isolation & `AE-CONFIRM` Custody Summary (Unscored)

- **Custody File:** `D:\Kinetic-Kammi\Research-Banks\AE-01\populations\confirm_custody\ae_confirm.jsonl` (`3805261 bytes`, SHA-256 `8df5dc8bdc28f6c74e8c1904d4ace5401251fc57b01768e423a8731ac1a39e70`)
- **Total Independent Groups:** 1200 (`L0`: 150, `L1`: 250, `L2`: 800)
- **Cross-Split Overlap (`AE-TRAIN` vs `AE-CONFIRM`):** vocab_overlap = `0`, individual_verb_overlap = `0`, skeleton_overlap = `0`

### `AE-CONFIRM` Stratum Counts

| Held-Out Stratum | Episodes |
|---|---:|
| `heldout_compositions` | 300 |
| `heldout_mappings` | 240 |
| `heldout_partial_obs` | 210 |
| `heldout_role_competition` | 210 |
| `heldout_templates` | 240 |

## 3. Open Split Checksums

- **AE-TRAIN**: `D:\Kinetic-Kammi\Research-Banks\AE-01\populations\ae_train.jsonl` (`12336500 bytes`, SHA-256 `7af5c01e0da153ae05508f36d81dcb0f39168bf7ca0e16e73b78625adee22d4d`)
- **AE-DEV**: `D:\Kinetic-Kammi\Research-Banks\AE-01\populations\ae_dev.jsonl` (`2441717 bytes`, SHA-256 `f9b660cfd00112a480906374ef2bc8dc14b751ce139329bc255db2fdb1769428`)
- **AE-SELECT**: `D:\Kinetic-Kammi\Research-Banks\AE-01\populations\ae_select.jsonl` (`2487552 bytes`, SHA-256 `60c3216fa06d606b6aa422a34b69533f3373f6c52596dfc7eb21466eb1a45183`)
- **AE-STRESS**: `D:\Kinetic-Kammi\Research-Banks\AE-01\populations\ae_stress.jsonl` (`2812317 bytes`, SHA-256 `bd9038623ba561b3c205ada6259e3c13c1257edab3375f6bdc2662538d026bac`)
