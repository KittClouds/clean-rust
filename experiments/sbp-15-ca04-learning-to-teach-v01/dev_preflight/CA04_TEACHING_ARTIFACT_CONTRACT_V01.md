# CA-4 Phase P5 · Independently Retained Teaching Artifact Contract (`G6`)

- **Episodes (`sigma=0.01, kappa=30`):** `18` | **IPC Isolated Subprocess Parity (`source teacher unavailable`):** `2/2`

## 1. Artifact Schema (`ca04_teaching_artifact_v1`)

- `response_signature` (`4x4` `G_hat`), `permitted_action_domain`, `context_compatibility`, `calibration_provenance`, `uncertainty`, `teaching_policy_state`, `validation_rules`, `invalidation_rules`, `resource_metadata`, `sha256` integrity digest.

## 2. All 8+ Mandatory Runtime Controls (`Source Teacher Destroyed`)

| Control | Admitted | Deferred/Rejected | Mean Target MSE |
|---|---:|---:|---:|
| `C0_reuse_fresh_runtime_source_off` | 18/18 | 0/18 | 1.2093 |
| `C1a_unfamiliar_blind_transfer` | 18/18 | 0/18 | 2.7928 |
| `C1b_unfamiliar_probe_verified_defer` | 7/18 | 11/18 | 2.2373 |
| `C2_no_artifact_cold` | 0/18 | 18/18 | 2.8185 |
| `C3_sham_artifact` | 18/18 | 0/18 | 2.4712 |
| `C4_stale_artifact_rejected` | 0/18 | 18/18 | 2.8185 |
| `C5_corrupted_artifact_rejected` | 0/18 | 18/18 | 2.8185 |
| `C6_unsupported_recipient_rejected` | 0/18 | 18/18 | N/A (deferred) |
| `C7_unsupported_action_domain_deferred` | 0/18 | 18/18 | N/A (deferred) |

- **Calibrated Recipient Reuse (`C0`) vs Cold (`C2`):** `+1.6092` (`57.09%` reduction, CI95 `[1.040505267109704, 2.2071967215448347]`)
- **Calibrated Recipient Reuse (`C0`) vs Unfamiliar Transfer (`C1a`):** `+1.5835` (`56.70%` advantage — transfer to unfamiliar recipient requires probe validation + recalibration!)
