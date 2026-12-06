# CHRYSALIS-MUTATION-OUTCOME-CONTRACT-V01

Findings addressed: **F9** (mutation applied before a fallible rebuild; an error left it in place),
**F8** (metrics sums recorded before the rebuild, so a failure skewed averages), **F4**/**F5** (redundant
operations reported and buffered). Directive sections: CH-04, CH-05, §12.

## Outcome table

| Call returns | Buffer | Base (persisted FST) | Meaning |
|---|---|---|---|
| `Ok(NoChange)` | unchanged | unchanged | logical state already matched the request; nothing written |
| `Ok(BuffersModified)` | changed | unchanged | pending change recorded; no rebuild ran (or a rebuild was deferred) |
| `Ok(FstRebuilt)` | cleared | replaced | the pending change is folded into a new base |
| `Err(…)` | exactly as before the call | exactly as before | nothing happened; the caller may retry |

`Err` covers two cases: `ArenaLimitExceeded` (raised before any change) and a failed rebuild (the
buffer change is undone before returning).

> **Note (2026-12-05, RL-24).** In the table above, "exactly as before" means the logical state and the arena length. Allocated capacity is not restored by undo. After a failed call, `size_in_bytes()` can be larger than before the call, because `Vec` truncation does not release capacity. See `N9-ARENA-FIX-PASS-V01.md`, clarification.

## Single mutation

1. Plan the change against the logical state (`plan_insert`, `plan_remove`). A no-op stops here.
2. Apply the target to the buffer; record the entry's previous span record.
3. Check the rebuild threshold. If a rebuild runs and fails, undo step 2 and return the error.
4. On success, commit: update counters and the revision, then reclaim arena bytes if they dominate.

Undo restores a span record and gives back any arena bytes the apply appended. It never allocates, so it cannot fail. A rebuild that fails leaves the
rebuild marked overdue, so the next mutation retries it.

## Bulk insert

`bulk_insert` plans and applies each key without rebuilding. If any key fails within the call, the
earlier keys of that call are undone in reverse order, along with their arena bytes, so the call is all-or-nothing. A call that
returns `Ok` is committed: its keys are visible at once, as in V01.

`finish_bulk_operations_and_rebuild_if_needed` then rebuilds if anything is pending, as in V01. If
that rebuild fails, the call returns `Err`, changes nothing in the buffer or base, and counts the
failed rebuild in the metrics. Keys committed by earlier `bulk_insert` calls are not undone. The
rebuild stays due, so the next `finish` or mutation retries it.

The guarantee is per call. A bulk sequence (one or more `bulk_insert` calls followed by `finish`)
has no all-or-nothing guarantee across calls. This is unchanged from V01. It is pinned by
`failed_finish_keeps_committed_bulk_keys_and_retries` (set) and
`failed_map_finish_keeps_committed_bulk_entries_and_retries` (map).

## Metrics (F8)

- Rebuild sums (`persisted_keys_at_rebuild_sum`, `add_buffer_items_at_rebuild_sum`, …) are recorded
  only when a rebuild completes. `num_rebuilds` and the sums therefore stay consistent.
- `failed_rebuilds` counts rebuilds that failed.
- New counters: `logical_mutations`, `noop_mutations`, `cancelled_entries`, `base_lookups`, `compactions`.
- `logical_mutations + noop_mutations` equals the number of single mutations (checked in
  `metrics_account_for_every_mutation`).

## Evidence

| Test | Outcome shown |
|---|---|
| `failed_rebuild_rolls_back_an_insert` | `Err`; key not visible; buffer size unchanged; retry succeeds with `FstRebuilt` |
| `failed_rebuild_restores_a_cancelled_tombstone` | a cancelling insert that fails leaves the tombstone in place |
| `failed_rebuild_restores_a_map_value` | a failed update leaves the previous value |
| `failed_remove_rolls_back_to_the_live_entry` | a failed remove leaves the key live |
| `deferred_rebuild_is_not_an_error` | a deferred rebuild reports `BuffersModified`, not an error |
| `arena_failure_tests` (18) | Refusal at a configured small arena limit changes nothing, for insert and remove, set and map; an override is admitted at the limit; a bulk call refused after earlier keys were applied is undone, arena included, and the retry succeeds; a failed rebuild after an insert, remove, override, cancellation or resurrection leaves the logical state, base, pending entries and arena length as they were |

The arena limit is exercised at configured small limits. The 4 GiB boundary is not run.


## Behaviour changes to note

Redundant calls now report `NoChange` (see the shell contract, section 4). Callers that persist when
they see a change will persist less often, which is correct because nothing changed.
