# incremental-fst · Production guide (qualification candidate)

Campaign: `LEXICON-CHRYSALIS-FIRST-FLIGHT-V01` · Work package: FFQ-06 · Date: 2026-12-06
Status: guide for the qualified configuration. It is not a release decision, and some of what it says depends on owner decisions listed in `FFQ-06-OPERATING-CONTRACT-V01.md`.
Code: `rust/incremental-fst` at commit `9be14d2a`. Consumer example: `experiments/chrysalis-first-flight-v01/consumer-smoke`.

## 1. What the crate is

`incremental-fst` holds a set or map of byte-string keys. It has two parts:

- a persisted `fst` (immutable, compact, fast to query), and
- a sorted in-memory mutation buffer in front of it.

Inserts and removes land in the buffer. Reads consult the buffer and fall back to the persisted FST. When the buffer passes a threshold, the two are merged into a fresh FST. Every read reflects the logical state at that moment.

## 2. The qualified configuration

Use default features. Under default features `serde` is on and `mmap` is off. Do not enable `mmap` or `pulse` in production (see §8).

```toml
[dependencies]
# The crate is not published (publish = false). Depend on it by path or from your own registry.
incremental-fst = { path = "<path-to>/rust/incremental-fst" }   # default features = the qualified build
```

## 3. Basic use

```rust
use incremental_fst::{FstChangeType, IncrementalFstSet};

let set = IncrementalFstSet::new(None)?;
let result = set.insert(b"alpha")?;
if result.change_type == FstChangeType::BuffersModified {
    // the logical state changed; persist the checkpoint (§4) when you need durability
}
assert!(set.contains(b"alpha")?);
```

Every mutating call returns `FstMutationResult`. `change_type` is one of:

- `BuffersModified`: the buffer changed; the persisted FST did not.
- `FstRebuilt`: the buffer was folded into a new persisted FST.
- `NoChange`: the container already held the requested state. Nothing was written.

## 4. Persistence (the qualified route)

The crate performs no file I/O. Your code stores three things together:

1. the persisted FST bytes, from `checkpoint.base_bytes()`;
2. a digest of those bytes, computed by you;
3. the mutation buffer, serialised with `serde_json` from `checkpoint.buffer()`.

```rust
use incremental_fst::{CompactArenaSet, FstConfigOptions, IncrementalFstSet};

// Save.
let checkpoint = set.checkpoint();
let base = checkpoint.base_bytes().to_vec();
let digest = my_digest(&base);                       // your digest policy
let buffer_json = serde_json::to_string(checkpoint.buffer())?;
// store (base, digest, buffer_json) atomically in your own store

// Restore.
assert_eq!(my_digest(&base), digest);               // reject the image on mismatch
let buffer: CompactArenaSet = serde_json::from_str(&buffer_json)?;
let restored = IncrementalFstSet::from_data(
    Some(base),
    Some(FstConfigOptions::new().with_initial_buffer(buffer)),
)?;
```

Three rules apply:

- **Always verify the digest before restore.** The crate's `from_data` accepts some damaged FST bodies. Such a body can panic when read. A digest is the only check that catches that before it happens (decision R-F14, §8).
- **Feed the crate only bytes it produced.** The qualified route is base bytes from `checkpoint.base_bytes()` plus a buffer from its serde form. Importing an FST file made elsewhere is not qualified.
- **Serialised buffers are validated on decode.** A truncated or inconsistent buffer is rejected during `serde_json` decoding. The error text names the crate's validation failure (`MalformedBuffer`), which reaches you wrapped in `serde_json::Error`.

## 5. Bulk ingestion

`bulk_insert` applies keys without folding the buffer into the FST. Call `finish_bulk_operations_and_rebuild_if_needed` after each bulk call:

```rust
set.bulk_insert(keys.iter().map(|k| k.as_slice()))?;
set.finish_bulk_operations_and_rebuild_if_needed()?;
```

Without `finish`, the buffer keeps growing until `finish` is called or a single mutation runs the rebuild check. Measured at base 200,000, a 4,096-key bulk call with no `finish` had a median of 66 ms, which misses the pre-registered target of 50 ms. With `finish` after each call, the median was 7.4 ms. The envelope rule is an owner decision (`FFQ-06-OPERATING-CONTRACT-V01.md`, decision 1).

Per call, keep bulk batches at 4,096 keys or fewer.

## 6. Concurrency

- Several writers are safe. Each write takes the container's write lock, so writers are serialised. **Operating recommendation: one active writer** for throughput. The crate does not enforce it.
- Up to **four readers** at a time are qualified. Readers, searches and checkpoints take a read lock.
- A **stream** takes a copy of the mutation buffer and holds no lock after it is created. It does not block writers.
- **`search` holds the read lock for its full run.** At 200,000 keys, a full-range search blocked writers for about 250 ms. Selective searches finished in under 0.5 ms. Avoid full-range searches while writers are active.
- Heavy read contention slows writers. With four readers spinning in a tight loop, a writer kept about 6% of its solo rate in release. That is a worst case, not a model of real load.

## 7. Errors and operator diagnostics

### Errors

`IncrementalFstError` is `#[non_exhaustive]`. Match it with a wildcard arm.

| Variant | Meaning | Action |
|---|---|---|
| `InvalidConfig(reason)` | A threshold is NaN, infinite or negative, or the add count is zero | fix the configuration; it is never retried |
| `MalformedBuffer(reason)` | A serialised buffer failed validation | reject the stored image |
| `WrongBufferKind` | A set constructor received a map buffer, or the reverse | programming error |
| `ArenaLimitExceeded { requested, limit }` | The arena would exceed the `u32` offset limit | the envelope keeps you far below it; treat as capacity exhaustion |
| `Fst(_)`, `Io(_)` | Failure from the `fst` crate or I/O | investigate; a mutation that returns an error has made no change |

A mutating call that returns an error has made **no change**. This covers a failed rebuild too. A **panic** inside a mutation is outside that guarantee. A panic can only be caused by a damaged base, which the digest rule in §4 is meant to exclude.

### Diagnostics

`get_metrics()` returns cumulative counters for the life of the container. The fields are:

| Field | Meaning | Suggested use |
|---|---|---|
| `failed_rebuilds` | Rebuilds that failed and rolled back | alert above zero |
| `num_rebuilds` | Rebuilds completed | rate of rebuilds |
| `rebuild_duration_micros_sum` / `num_rebuilds` | average rebuild time | watch against the 2.0 s pause target |
| `logical_mutations` | buffer entries written by committed mutations | throughput |
| `noop_mutations` | mutations that wrote nothing | high ratio means callers repeat work |
| `cancelled_entries` | buffer entries removed because the base matched again | expected under churn |
| `base_lookups` | probes of the persisted FST while planning | cost indicator |
| `compactions` | arena compactions that reclaimed dead bytes | expected under churn |
| `add_buffer_items_at_rebuild_sum`, `del_buffer_items_at_rebuild_sum`, `persisted_keys_at_rebuild_sum` | buffer and base sizes at each rebuild | average these by `num_rebuilds` |

The suggested alert thresholds are proposals. They are not qualified.

`buffers_snapshot()` reports the buffer's raw and live entry counts and its arena size. Use it to watch the tombstone residue. Under the retained policy, tombstones stay below 3/7 of the live count (`FFQ-04-PERFORMANCE-V01.md` §5).

Process working set, page-file use and host load are not reported by the crate. Measure them outside it.

## 8. What is not qualified

- **`mmap` constructors** (`from_persisted_mmap`). They are `unsafe`, they are opt-in (D-04), and they are outside the qualified configuration. The qualified build contains no unsafe code.
- **The `pulse` feature.** It is an experiment-only probe and is hidden from the documentation. Do not use it in production.
- **External FST files** (R-F14). The crate can open FST bytes made elsewhere. Those bytes are not qualified, and a damaged body can panic on read.
- **Damaged bases** (R-PANIC). A panic during a rebuild can leave a buffer change in place. Excluded by the digest rule.
- **Durable storage and interruption.** The crate writes nothing. Durability and crash recovery belong to your store (R-DUR).
- **Keys above 256 bytes.** The envelope is 256. The crate was tested up to 65,536 bytes (FFQ-02), but the admission rule for longer keys belongs to you (D-08).
- **Platforms other than Windows x86-64, and Rust toolchains other than 1.96.0.** The declared `rust-version = "1.85"` has not been verified.

## 9. Known costs to plan for

- A rebuild pause at base 200,000 measured 0.80 to 1.27 s. Pulse observed 0.3 to 1.1 s on the same base. Plan for pauses of about 1.3 s.
- Under the retained policy, a removal-heavy workload leaves up to about 3/7 of the live count in pending tombstones before a rebuild. At 200,000 keys that is about 85,714 entries, roughly 2.7 MB of buffer.
- A stream holds about 32 bytes per buffered entry, so two retained streams at the worst residue hold roughly 6 MB.
