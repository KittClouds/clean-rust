# CA-4 Phase P7.1 · Continuity Obligations & Protected Acquisition (`G8`)

- **Gate G8:** `PASS` | **4D Multi-Constraint Trials:** `18`

## 1. Exact Workbench Witness (`P_A`, protected `w_1 = 0`, new `(e_2, 1)`)

- Unrestricted `w`: `[1.0, 1.0]`
- Protected (`P_perp = diag(0, 0.75)`) `w`: `[0.0, 1.0]`
- Contradictory `(e_1, 1)` (`auth_revision=False`): deferred=`True`, `w`=`[0.0, 1.0]`
- Contradictory `(e_1, 1)` (`auth_revision=True`): updated=`True`, `w`=`[1.0, 1.25]`

## 2. All 6 Protected Continuity & Artifact-Preservation Sub-Cases (`4D`)

| Sub-Case | Pass Count |
|---|---:|
| `feasible_new_acquisition` | 18/18 |
| `restricted_adaptive_subspace_C_Pperp_zero` | 18/18 |
| `zero_available_update_direction_deferred` | 18/18 |
| `genuine_contradiction_deferred` | 18/18 |
| `multiple_protected_obligations_preserved` | 18/18 |
| `withheld_auth_preserves_and_authorized_revises` | 18/18 |
| `prior_teaching_artifact_preserved_during_target_fit` | 18/18 |
