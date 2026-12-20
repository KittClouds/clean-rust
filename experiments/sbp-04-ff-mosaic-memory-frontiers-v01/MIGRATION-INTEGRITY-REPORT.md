# Migration Precondition Ablations & Integrity (`C6`)

| Ablation Arm | Stale Return | Lossy Corrupt | Wrong ID Bind | Rollback Safe |
|---|---:|---:|---:|---:|
| Abl_1_no_identity_precond | 0.0000 | 0.0000 | 0.1333 | 1.0000 |
| Abl_2_no_version_precond | 0.2000 | 0.0000 | 0.0000 | 0.8667 |
| Abl_3_no_quality_check | 0.0000 | 0.0667 | 0.0000 | 1.0000 |
| Abl_4_no_invalidation_fence | 0.0000 | 0.0000 | 0.0000 | 1.0000 |
| Abl_5_no_source_retirement | 0.0000 | 0.0000 | 0.0000 | 1.0000 |
| Abl_6_no_prot_readout_check | 0.0000 | 0.0000 | 0.0000 | 1.0000 |

- Removing identity precondition (`Abl_1`) jumps wrong-ID bind on reassignment & alias scenarios (`0.1333` overall).
- Removing version precondition (`Abl_2`) fails delayed packet + failed-precondition + TOCTOU races (`0.2000` stale overall).
- Removing quality check (`Abl_3`) allows lossy backing flush corruption (`0.0667` overall / `1.0000` on `11_lossy_backing_flush`).
