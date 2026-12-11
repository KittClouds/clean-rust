# PULSE-CONSOLIDATION-ANATOMY-V01

Campaign: `LEXICON-CHRYSALIS-PULSE-V01` · Work package: PU-00 · Date: 2026-12-05
Scope: source audit of `rust/incremental-fst` at `f0009cca` (set and map), with the `pulse` instrument on top.
Status: source-derived. Cost statements below are *structural* claims about what the code does. Measured costs belong to PU-01 onward.

## 1. Objects

| Object | Representation | Source |
|---|---|---|
| Persisted base | immutable `fst` 0.4 byte image, wrapped as `Fst<FstBytes>`. Key count from `persisted.len()`. | `core.rs` (`persisted_from_vec`, `empty_persisted`) |
| Mutation buffer (set) | `CompactArenaSet`: sorted span vector plus an arena `data: Vec<u8>`. Each span holds `start: u32`, `len: u32`, `tombstone: bool`. Counters `live` and `referenced`. | `set/arena.rs` |
| Mutation buffer (map) | `CompactArenaMap`, the same structure with a value per span. | `map/arena.rs` |
| Logical state | base ⊕ buffer. A buffered live span adds a key. A buffered tombstone hides a base key. | `core.rs` `plan_insert`, `plan_remove` |

Buffer entries encode only the difference from the base. An insert of a key the base already holds at the same value cancels any pending tombstone (`Plan::Apply(None)`). A remove of a key that is buffered live and absent from the base cancels the buffered span.

## 2. Structural cost of each operation

These are the costs the code implies. The `pulse` harness will count them.

**Read path.** `contains` checks the buffer first (binary search over sorted spans, O(log B) comparisons). It falls through to the base only when the buffer has no entry for the key. Base probes are counted in `metrics.counters.base_lookups`.

**Single mutation (`insert`, `remove` → `Core::mutate`).**
1. `plan_insert` / `plan_remove`: buffer status lookup, plus one base probe when the buffer has no entry for the key. O(log B) + O(|key|) for the base probe.
2. `buffer.apply`: appends the key bytes to the arena (amortised O(|key|)). Inserts the span into the sorted vector, which is an O(B) memmove of span records. This is the largest per-operation term that grows with buffer size.
3. `rebuild_if_due(false)`: O(1) decision (threshold comparisons on counters). A rebuild, if one runs, is charged to this operation.
4. `note_committed`: O(1) counters.
5. `compact_buffer`: O(1) predicate. Compaction, when due, is O(referenced bytes): it copies every live or tombstone span into a fresh arena.

**Bulk insert (`bulk_insert`).** The same plan and apply per key, with an undo log so a failed call rolls back. Never rebuilds on its own. Compaction is checked once at the end. The per-key span memmove is the same as the single path. Setup through `bulk_insert` is therefore O(N·B) in span moves, which is O(N²) when the base is built into the buffer. **Campaign rule:** build base sets with `from_data(Some(fst_bytes))`, with bytes produced by `fst::SetBuilder`. Never build the base through the buffer.

**Rebuild (`rebuild` in `core.rs`).** Streams a `MergeCursor` over the persisted FST and the buffer, writes every surviving key through `fst::Builder`, then replaces the base and clears the buffer.
- Cost: O(N + B) in keys merged, plus FST construction. Each rebuild touches every base key, so rebuild work per rebuild is proportional to base size regardless of how many mutations triggered it.
- `persisted_from_vec` checks only the FST header (residual F14: the body is not validated).
- `buffer.clear()` resets lengths but keeps allocated capacity (RL-24). Capacity is not returned after a large buffer drains.
- Rebuild is the only place the base changes. A failed rebuild leaves the base and buffer untouched (see the trigger document for the fail-closed rule).

**Forced rebuild (`force_rebuild`).** Same cost as a triggered rebuild. Honours the minimum-interval gate, which is wall-clock and excluded from the campaign's deterministic traces.

## 3. Lifetime accounting

For a key `k`, its lifetime cost has three parts.

1. **Buffer residence.** O(B) span movement per mutation while `k` sits in the buffer, plus its arena bytes until compaction.
2. **Rebuild survival.** Every rebuild that happens while `k` is in the base charges O(N) merge work. A key that stays in the base across `r` rebuilds pays `r` shares of that work.
3. **Cancellation.** A key inserted and removed before the next rebuild never reaches the base. It pays only buffer residence and leaves dead arena bytes behind. Those dead bytes are reclaimed only by compaction.

The policy controls how often rebuilds happen. Under a pure insertion stream, rebuild count is roughly `inserts / adds_threshold`, and each rebuild costs O(N + B). Raising the threshold trades fewer, larger merges for a larger buffer (more span movement and more arena bytes). This is the trade-off the campaign measures.

**Cancellation horizon** (the question the directive asks about). A transient key whose lifetime is shorter than the time until the next rebuild is never merged. A key whose lifetime is longer is merged at least once. Consolidation timing therefore changes total lifetime computation only through the transient keys that a rebuild would otherwise have carried. PU-03 measures this directly.

## 4. Deletions and tombstones

A remove of a key the base holds adds a tombstone (`Some(None)` in the buffer). Tombstones are not freed by anything except a rebuild. Two consequences follow.
- The deletes trigger counts tombstones against base size (see the trigger document).
- Tombstoned keys still occupy arena bytes, because the arena holds the key text for the tombstone span. Compaction counts them as referenced, not dead.

Removing a key that was never in the base, while it is buffered live, cancels the span. Its bytes become dead.

## 5. Dead bytes and compaction

- **Dead bytes** are arena bytes that no span names. They arise only when a span is removed by cancellation. Undo of a failed call truncates the arena tail (`release_tail`), so an undone append leaves no dead bytes.
- **Compaction** (`compact_if_sparse`) rebuilds the arena from the spans in order. It does not change the logical set. Its cost is O(referenced bytes).
- **Predicate:** `len ≥ min_bytes` and `dead × dead_den > len × dead_num`. Production values are `min_bytes = 4096`, `dead_num = 1`, `dead_den = 2`, so dead bytes must be strictly more than half of an arena of at least 4 KiB.
- **Compaction runs only** from `mutate` and `bulk_insert` after a commit. A failed call does not compact.

## 6. Failure semantics that affect the campaign

- **Fail-closed rebuild.** After one failed rebuild, the `rebuild_overdue` flag stays set. Every later mutation that reaches `rebuild_if_due` attempts the rebuild again, and each attempt that fails returns an error and undoes that mutation. Reads are unaffected. The state recovers only when a rebuild succeeds (for example through `finish_bulk_operations_and_rebuild_if_needed` or `force_rebuild`).
- **Undo.** Single mutations undo their own apply on rebuild failure. Bulk calls undo in reverse order. Both leave the buffer and base as they were before the call.

## 7. What this audit does not establish

- It does not measure anything. Costs above are structural. PU-01 and later work measure them with deterministic work proxies and separate wall-clock passes.
- It does not validate arbitrary external FSTs (F14 residual, out of scope under the directive).
- It does not give a bound on the RL-24 capacity retention beyond the structural statement above. PU-04 measures it.

## 8. Source references

`rust/incremental-fst/src/core.rs`: `COMPACT_MIN_BYTES` (line 48), `CompactionRule` (53–72), `RebuildPolicy::adds_threshold` (192–201), `plan_insert` (601–620), `plan_remove` (623–641), `mutate` (644–670), `bulk_insert` (676–712), `compact_buffer` (716–727), `rebuild_if_due` (747–811), `rebuild` (813–833).
`rust/incremental-fst/src/set/arena.rs`: `release_tail` (266–274), `account_add` / `account_remove` (276–288), `compact_if_sparse` (290–307).
Line numbers refer to the working tree at PU-00 and will move if the instrument edits shift them. Blob ids are in `PULSE-PROTECTED-SOURCE-RECEIPT-V01.json`.
