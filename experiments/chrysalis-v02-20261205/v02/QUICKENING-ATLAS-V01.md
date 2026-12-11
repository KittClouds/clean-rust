# QUICKENING-ATLAS-V01

Directive: V02-B Quickening. Operation inventory from `CH-00` section 2, re-measured after the change.
Complexity: `B` buffered entries, `N` persisted keys, `k` key length, `L` lookups.

## 1. Before and after, per operation

| Operation | V01 work | V02 work | Change |
|---|---|---|---|
| insert, key already live | binary search; no-op | plan: buffer probe; no FST probe | unchanged cost, no-op reported correctly |
| insert, key in base | buffered a redundant live entry | plan: one FST probe; cancels or writes nothing | writes avoided |
| remove, key absent everywhere | buffered a tombstone (unbounded growth) | plan: one FST probe; writes nothing | residue eliminated (F5) |
| remove, key in base | tombstone | tombstone (same) | unchanged |
| remove, key pending only | tombstone over a live span | span removed (cancel) | residue eliminated (F6) |
| `contains` / `get` | buffer search, then FST `get` | same | unchanged |
| `len` / `is_empty` | O(N + B) stream, one allocation per key | O(B log N), no allocation | F11 |
| `stream` | O(N + B) under a read lock held for life | O(B) buffer copy at creation, then O(N + B); no lock | F10 |
| rebuild | merge into a new FST | same merge; rolls back on failure | F8, F9 |
| arena compaction | none; dead bytes accumulate | when dead bytes ≥ half of a ≥ 4 KiB arena | bounded churn |

The base-relative rule is the source of the quickening. A buffer that stores only the true difference
is smaller, so every later operation touches fewer entries, and a rebuild has less to merge.

## 2. Measured (release, matched traces, 7 interleaved runs per scenario)

Source: `receipts/bench-v01-matched-trace-7run.log`, `receipts/bench-v02-matched-trace-7run.log`.
Machine noise is visible: ranges overlap in some scenarios. Medians are the figure to read.

| Scenario | V01 median ms (min–max) | V02 median ms (min–max) | Ratio (V01 / V02) |
|---|---|---|---|
| mixed: 200k ops, 40% insert / 40% remove / 20% contains | 275.99 (264.7–306.5) | 241.45 (221.3–248.3) | 1.14× |
| redundant: 200k ops, half re-insert present, half remove absent | 313.60 (233.6–468.0) | 59.28 (54.2–80.3) | 5.3× |
| churn: 200k insert-then-remove of fresh keys | 127.75 (120.5–245.0) | 69.55 (58.2–78.6) | 1.8× |
| lookup: 2M `contains` on a 200k base | 862.02 (645.6–1038.6) | 859.55 (635.4–972.2) | parity |
| len: 200 calls on a 100k base after 500 random inserts (about 315 pending entries; the original text said "500 pending", corrected per finding N4) | 4704.55 (4505.9–5138.2) | 10.77 (7.8–11.9) | ~437× |

Buffer state at the end of run 0:

| Scenario | V01 buffer entries / bytes | V02 buffer entries / bytes |
|---|---|---|
| mixed | 13,258 / 424,256 | 3,327 / 108,744 |
| redundant | 5,868 / 187,776 | 0 / 0 |
| churn | 200,000 / 6,400,000 | 0 / 1,600 |

Result agreement: final lengths match in every scenario. Checksums (membership hits, lookup hits and
`len` totals) match in mixed, lookup and len. The traces are the same and the answers are the same.

## 3. Reading the numbers honestly

- The large gains are where V01 did redundant work: `len` (a design change, O(N) to O(B)), churn
  (residue), and redundant operations.
- Mixed workloads improve only modestly. Each mutation now makes one base probe, which costs about what
  the smaller buffer saves. The buffer memory saving (3.4× as the ratio of seven-run medians; run 0 alone gives 3.9×) is larger than the time saving.
  Correction N3 (2026-12-05): the earlier text said "about 4×", which is the run 0 figure alone. The summary statistic is the ratio of the seven-run medians, 424,256 / 123,952 = 3.42. Paired per-run ratios are less stable: they range from 0.08× to 4.2×, with a median of 3.31×. `buffer_bytes` is read after the timed loop, so it depends on when the last rebuild ran.
- Lookup is unchanged, as expected: the read path is the same code.
- Single-run figures in an earlier pass disagreed with these. A machine-load effect explains the
  spread, so only the 7-run medians are reported here.

## 4. Not done (V02-B items deferred)

- Compact span layout (CH-07): spans are still 12 B and 24 B.
- Automaton prefix narrowing (CH-10).
- Streams without per-key allocation (R5).
