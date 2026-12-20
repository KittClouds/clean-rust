# CA-4 Phase P5 · Independently Retained Teaching Artifact Contract (`G6`)

- **Episodes (`sigma=0.01, kappa=30`):** `60` | **IPC Isolated Subprocess Parity (`source teacher unavailable`):** `6/6`

## 1. Artifact Schema (`ca04_teaching_artifact_v1`)

- `response_signature` (`4x4` `G_hat`), `permitted_action_domain`, `context_compatibility`, `calibration_provenance`, `uncertainty`, `teaching_policy_state`, `validation_rules`, `invalidation_rules`, `resource_metadata`, `sha256` integrity digest.

## 2. All 8+ Mandatory Runtime Controls (`Source Teacher Destroyed`)

| Control | Admitted | Deferred/Rejected | Mean Target MSE |
|---|---:|---:|---:|
| `C0_reuse_fresh_runtime_source_off` | 60/60 | 0/60 | 1.3389 |
| `C1a_unfamiliar_blind_transfer` | 60/60 | 0/60 | 2.5587 |
| `C1b_unfamiliar_probe_verified_defer` | 23/60 | 37/60 | 2.4254 |
| `C2_no_artifact_cold` | 0/60 | 60/60 | 2.5467 |
| `C3_sham_artifact` | 60/60 | 0/60 | 2.3764 |
| `C4_stale_artifact_rejected` | 0/60 | 60/60 | 2.5467 |
| `C5_corrupted_artifact_rejected` | 0/60 | 60/60 | 2.5467 |
| `C6_unsupported_recipient_rejected` | 0/60 | 60/60 | N/A (deferred) |
| `C7_unsupported_action_domain_deferred` | 0/60 | 60/60 | N/A (deferred) |

- **Calibrated Recipient Reuse (`C0`) vs Cold (`C2`):** `+1.2078` (`47.43%` reduction, CI95 `[0.8856964722508178, 1.5747548930073128]`)
- **Calibrated Recipient Reuse (`C0`) vs Unfamiliar Transfer (`C1a`):** `+1.2198` (`47.67%` advantage — transfer to unfamiliar recipient requires probe validation + recalibration!)
