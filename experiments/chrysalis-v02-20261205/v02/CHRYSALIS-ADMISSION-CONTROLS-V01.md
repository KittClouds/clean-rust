# CHRYSALIS-ADMISSION-CONTROLS-V01

Findings addressed: **F2** (restored arena admitted unvalidated), **F15** (serialised fields reach
the engine through `Deserialize`), **F3** (unchecked `u32` addressing). Directive sections: CH-02, §10.

## Principle

No serialised buffer reaches the engine without passing `check_arena` (plus the map tombstone rule).
Deserialisation is routed through `serde(try_from = …)`, so the raw form is never used directly.
In safe Rust, a live `CompactArenaSet` or `CompactArenaMap` is valid by construction: every public
method maintains the invariants. A `MalformedBuffer` error can therefore only arise on the serde path.

## Admitted only if all hold

| # | Check | Rejection message |
|---|---|---|
| 1 | arena length ≤ `u32::MAX` | `arena is longer than u32 addressing allows` |
| 2 | every span lies inside the arena (`start + len ≤ data.len()`, checked addition) | `span points outside the arena` |
| 3 | keys strictly increasing in span order (no duplicates) | `spans are not strictly sorted by key` |
| 4 | no two non-empty spans overlap in the arena | `spans overlap in the arena` |
| 5 | live count equals the number of non-tombstone spans | `live count disagrees with the spans` |
| 6 (map) | tombstones carry value `0` (canonical form) | `tombstone carries a non-zero value` |

Empty keys (`len == 0`) are admitted. They are legitimate FST keys.

## Not checked

- Buffer minimality on restore. A redundant but valid buffer is admitted and stays correct; it is only
  larger than necessary. The engine's own mutations keep buffers minimal.
- The persisted FST bytes (residual R1 in the shell contract).

## Evidence

| Test | Control |
|---|---|
| `nc2_restore_rejects_an_out_of_range_span` | check 2 (V01 NC2 scenario, now rejected) |
| `restore_rejects_unsorted_keys` | check 3 |
| `restore_rejects_overlapping_spans` | check 4 (keys sorted, bytes overlap) |
| `restore_rejects_a_wrong_live_count` | check 5 |
| `restore_rejects_a_map_tombstone_carrying_a_value` | check 6 |
| `restore_accepts_a_valid_snapshot_and_round_trips_it` | valid input still admitted |

Serde-dependent tests are gated on `feature = "serde"`; the no-default-features run excludes them by design.

## Arena addressing (F3)

- `append_key` checks `start + key.len() ≤ ARENA_LIMIT` before extending. On failure it returns
  `ArenaLimitExceeded` and nothing has changed.
- Span lengths are `u32`. Because `start + len ≤ u32::MAX` is enforced at append, every span fits.
- Compaction is skipped if the referenced total would exceed the limit.
- Not exercised by a test at 4 GiB (residual R3).
