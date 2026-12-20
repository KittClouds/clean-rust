# AUTHORITY-CONTAINMENT-AND-ROLLBACK · FIREFLY XII (`SBP-10 Stage A3 & A4`)

## 1. Authority Containment Across `16` Obsolete Set Patterns (`A3`)

- `conservative_containment` (`D_old subseteq D_new`, `S subseteq D_new`): **`16/16` sound** (`containment=16/16`).
- `optimistic_expand_drop`: **`4/16` sound** (`12` stale pattern failures when expanding without evidence).

## 2. Transactional Migration & Intervening-Revoke Rollback (`A4`)

- `safe_tx` (`Prepare -> Copy -> Validate -> Commit -> Retire`, `22` states, `16` classes): `stale_commit_reachable=False`, `rollback_resurrection=False`, `migration_live=True`.
- `bad_rollback` (negative control erasing `MID_REVOKE` on abort): `rollback_resurrection=True`, `stale_commit_reachable=True`.
