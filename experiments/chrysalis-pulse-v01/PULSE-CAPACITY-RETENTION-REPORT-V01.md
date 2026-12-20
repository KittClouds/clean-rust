# PULSE-CAPACITY-RETENTION-REPORT-V01

Campaign: `LEXICON-CHRYSALIS-PULSE-V01` · Work package: PU-04 · Date: 2026-12-06
Question (RL-24): after the buffer's contents are folded into the base or removed, how much allocated capacity does the arena keep, relative to the live bytes it holds?

Status: ai-only, exploratory evidence. Not human-adjudicated. Retention is measured at checkpoints and at end of run. Peak capacity is not sampled continuously.

Definition used: **retention ratio** = `arena_data_capacity ÷ arena_len` (bytes), and the same for span vectors (`arena_span_capacity ÷ arena_span_count`). `arena_len` is the live arena byte length. A ratio of 1 means no slack. A zero length with nonzero capacity is reported separately.

## 1. Mechanism (from the code, `rust/incremental-fst`)

- A rebuild folds the buffer into the base and then calls `buffer.clear()` (`core.rs`, in `rebuild`, around line 828).
- `CompactArenaSet::clear` (`set/arena.rs` 142–144) calls `Vec::clear` on the data and span vectors. `Vec::clear` sets the length to zero and keeps the allocation. `CompactArenaMap::clear` (`map/arena.rs` 158–160) does the same.
- The only place the arena allocation is replaced is compaction (`set/arena.rs` 298–305; `map/arena.rs` 315–322). That replaces the data with a `Vec` allocated to the live length. Compaction runs only when the arena is at least `min_bytes` long and dead bytes exceed half of it.
- Consequence: after a rebuild the arena length drops to zero but the capacity stays at the high-water mark of the buffer epoch that preceded it. The capacity is released only when a later compaction fires. A compaction cannot fire on a zero-length arena (below the 4096-byte floor).

## 2. End-of-run retention, P1 screening (dels 0.30), mean over seeds 1–3 and both bases

| Workload | Data capacity | Live length | Ratio | Span capacity | Span count | Span ratio |
|---|---|---|---|---|---|---|
| W0 growth | 46,080 | 0 | n/a (zero length) | 4,096 | 0 | n/a |
| W1 redundancy | 150,826 | 118,518 | 1.27 | 10,240 | 6,221 | 1.65 |
| W2 transience | 226,572 | 144,864 | 1.56 | 16,384 | 11,050 | 1.48 |
| W3 revision | 83,285 | 0 | n/a (zero length) | 8,192 | 0 | n/a |
| W4 retrieval | 86,699 | 45,234 | 1.92 | 8,192 | 3,771 | 2.17 |
| W5 phase shift | 1,070,421 | 600,341 | 1.78 | 81,920 | 50,000 | 1.64 |

- W0 and W3 finish with zero live arena bytes and still hold capacity: about 46 KB and 83 KB on average, at most 59 KB and 115 KB.
- Retention in the other workloads is between 1.3 and 1.9 times live length at end of run.

## 3. Mid-run retention, P0 inherited baseline (lifecycle checkpoints every 10,000 operations)

Each cell has up to 60 checkpoints per workload. Values are maxima over checkpoints, so the ratio pairs the largest capacity with the largest length, which may come from different checkpoints.

| Workload | Max live length | Max data capacity | Ratio | Max span count | Max span capacity |
|---|---|---|---|---|---|
| W0 growth | 0 | 237,568 | n/a (zero length) | 0 | 16,384 |
| W1 redundancy | 194,735 | 245,760 | 1.26 | 10,086 | 16,384 |
| W2 transience | 369,908 | 656,376 | 1.77 | 19,868 | 32,768 |
| W3 revision | 120,409 | 458,752 | 3.81 | 10,000 | 32,768 |
| W4 retrieval | 235,783 | 409,600 | 1.74 | 19,592 | 32,768 |
| W5 phase shift | 961,598 | 1,900,544 | 1.98 | 80,000 | 131,072 |

- W0's checkpoints all fall on rebuild boundaries, where the arena length is zero. Its data capacity of 237,568 bytes is the allocation left by the buffer epoch before each rebuild.
- W3 retains 3.8 times its live length at the worst checkpoint.

## 4. Deletion-ratio sensitivity, end of run (P1, 36 cells each)

| Arm (dels_ratio) | Mean data capacity | Mean live length | Ratio | Max data capacity | Max live length |
|---|---|---|---|---|---|
| 0.15 | 181,296 | 52,990 | 3.42 | 950,272 | 194,735 |
| 0.30 (screening) | 277,314 | 151,493 | 1.83 | 1,900,544 | 961,598 |
| 0.45 | 455,718 | 76,463 | 5.96 | 3,801,088 | 240,496 |

- At 0.45 the largest data capacity in the campaign, 3.8 MB, is held against a largest live length of 240 KB. That is a ratio of about 16.
- The ratio is highest at 0.45. A plausible reason, not tested here, is that tombstones stay in the buffer longer, so each epoch's allocation grows larger before the rebuild empties it.
- Span vectors show the same pattern: 0.45 retains 6.3 times its span count at end of run.

## 5. Resource context

- The largest process peak working set across all receipts is 166.6 MB (`PULSE-RESOURCE-BOUNDARY-RECEIPTS-V01.json`). That is well under the 2 GiB stop condition.
- The verify pass holds a `BTreeSet` oracle as well as the container, so the process peak is not the arena's share. The arena retention figures above are the instrument's own counts, not process memory.
- No run approached the stop condition, and no run allocated at the 4 GiB scale the directive excluded.

## 6. What this does and does not show

- It shows that capacity held after a rebuild is not released, and that the deletes ratio is the largest factor in how much is held at end of run.
- It does not show a memory limit. The campaign has no mechanism to return capacity early, and no shrink policy was evaluated, because one is not in scope.
- It does not extrapolate to larger bases. At base 200,000 the largest retained capacity is under 4 MB.

## 7. Limits

- Checkpoints are every 10,000 operations in the P0 lifecycle file only. P1 and the sweep arms have end-of-run values.
- Maxima over checkpoints can pair capacity and length from different times.
- Process-level memory was sampled once per process (peak working set), not per operation.
- Shrinking behaviour of the standard library allocator is assumed from `Vec::clear` semantics and is not measured separately.
