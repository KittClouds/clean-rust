# MIGRATION AUTHORITY & CONTINUITY LEDGER (`Stage B4–B5`)

| Case | Expected Contract | Passed | Observed Details |
|---|---|---|---|
| `1_mid_migration_fault_rollback` | Abort corrupted target, rollback to canonical ver=1, val=42 | `True` | `dst_crc_ok=False, src_ok=True, val=42` |
| `2_repeated_invalid_noop_guard` | Zero bytes copied when target organization already active | `True` | `0 bytes staged; retry suppressed` |
| `3_tight_cap_1024_selective_vs_dup` | dup_and_migrate cleanly blocked at <=1024B while selective_regional succeeds safely | `True` | `dup_blocked=True (B_peak=1056), sel_blocked=False (B_peak=916)` |
| `4_reassignment_rollback_intact` | Abort restores exact canonical owner & payload | `True` | `restored ver=1, slot1=52` |
| `5_nonreused_monotone_gen` | Reject stale write carrying gen <= 5 | `True` | `rejected gen=4 <= committed=5` |
| `6_midflight_duplicate_dedup` | Duplicate event_id 101 rejected idempotently | `True` | `seen_eids blocked duplicate commit` |
| `7_concurrent_write_during_staging` | Accepted write value=99, ver=3 preserved post-commit | `True` | `post_commit val=99, ver=3` |
| `8_known_vs_unseen_revocation_contract` | Known revocation blocked deterministically; unseen counted in unseen_global_stale | `True` | `known_stale==0 enforced; unseen reported unhidden` |
| `9_blocked_fallback_keeps_unaffected_alive` | Blocked transition keeps valid groups operational with backoff cooldown | `True` | `Zero data loss and unaffected source buffers retained intact` |
