# Information Access Matrix (`SBP-03`)

| Field / Oracle Signal | Ordinary Arm | Provenance-Aware Arm (Public) | Stronger Diagnostic (`V07`/Oracle) | Evaluator Post-Hoc |
|---|---|---|---|---|
| `obs_id_sig`, `obs_role_sig`, `rel_feat`, `payload_val`, `op_type`, `arrival_time` | Yes | Yes | Yes | Yes |
| `reported_event_time`, `valid_interval`, `source_id`, `public_parent_refs`, `version_ref` | Yes (when public) | Yes (when public) | Yes | Yes |
| Missing/partial/forged untrusted flags | Explicit `missing_fields` only | Explicit `missing_fields` only | Sees clean oracle truth | Yes |
| `true_target_idx`, `K_clean`, `true_field_validity`, `true_dep_cluster`, `future_obs`, `oracle_eta` | **FORBIDDEN (`AttributeError` / TypeError)** | **FORBIDDEN** | Yes (segregated) | Yes |

Regression gate enforced in `Stage 0.2`: deliberate access attempts from `OrdinaryObservationView` to any hidden attribute raise `AttributeError` and fail if exposed.
