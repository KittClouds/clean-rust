# Pre-Commit Proposal Invalidation & TOCTOU Report (`C5`)

| Scenario | Blind Exec Stale Harm | Atomic Precondition Catch Rate | Guarded Mutation Rate |
|---|---:|---:|---:|
| T1_superseding_obs_version_bump | 1.0000 | 1.0000 | 0.0000 |
| T2_retraction_before_commit | 1.0000 | 1.0000 | 0.0000 |
| T3_identity_reassignment | 1.0000 | 1.0000 | 0.0000 |
| T4_conflicting_valid_rival | 1.0000 | 1.0000 | 0.0000 |
| T5_feasibility_degraded | 1.0000 | 1.0000 | 0.0000 |
