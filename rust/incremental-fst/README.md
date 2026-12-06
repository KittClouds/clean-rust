# incremental-fst

An in-house, updatable finite state set and map for Rust.

`fst::Set` and `fst::Map` are compact and fast to query, but immutable once built. This
crate keeps one of those as its **persisted** component and puts a sorted in-memory
**mutation buffer** in front of it:

- `IncrementalFstSet` stores byte-string keys.
- `IncrementalFstMap` stores a `u64` value on every key.

Inserts and removes land in the buffer. Reads consult the buffer and fall back to the
persisted FST, so a query always reflects the current logical state. When the buffer
crosses a configured threshold, both are merged into a fresh FST and the buffer is
cleared.

This is an independent implementation written for this repository, not a re-export or a
copy of the third-party `fst_incremental` crate. The only required dependency is the
mature [`fst`](https://crates.io/crates/fst) crate, which supplies the immutable FST
format and its builder/reader.

## Why the buffer design

Rewriting an FST for every insert is O(n). The buffer turns a run of mutations into one
merge at the next rebuild:

| Operation | Cost |
| --- | --- |
| `insert` / `remove` | binary search in the buffer, O(log n) plus a vector insert |
| `contains` / `get` | buffer lookup first, FST lookup if unmentioned, O(log n) |
| `stream` | merge of the persisted FST and the buffer, O(n) |
| `force_rebuild` / threshold rebuild | merge and rebuild, O(n) |

Deletes are stored as **tombstones** rather than erasing keys. That is what lets a
removal shadow a key that only exists in the persisted FST. Tombstones have their own
rebuild threshold because they only cost space until the next merge.

Each container has one lock. Reads, search and checkpoints take it shared; mutations take it
exclusive. A stream copies the persisted handle and the buffer when it is created and then
holds no lock, so a live stream never blocks a writer. A full-range `search` holds the shared
lock for its whole run, so it can block writers for that time (about 250 ms at 200,000 keys
in the qualification runs).

## API

```rust,ignore
use incremental_fst::{FstChangeType, FstConfigOptions, IncrementalFstSet};

let set = IncrementalFstSet::new(Some(
    FstConfigOptions::new()
        .with_rebuild_adds_count(1_000)
        .with_rebuild_dels_ratio(0.3),
))?;

set.insert(b"apple".to_vec())?;
set.insert(b"apricot".to_vec())?;
assert!(set.contains(b"apple")?);

set.remove(b"apple")?;
assert!(!set.contains(b"apple")?);

assert_eq!(set.force_rebuild()?.change_type, FstChangeType::FstRebuilt);
```

Every mutation reports what it did:

- `FstChangeType::BuffersModified` — only the in-memory buffer moved; the persisted FST
  bytes are unchanged, so a caller can skip rewriting them.
- `FstChangeType::FstRebuilt` — the FST was rebuilt and the buffer is now empty.
- `FstChangeType::NoChange` — the container already agreed with the request.

`bulk_insert` applies a batch without rebuilding and takes effect in full or not at all.
Call `finish_bulk_operations_and_rebuild_if_needed` after each batch, so the buffer is
consolidated before the next one. Batches of up to 4,096 keys are the qualified size.

Constructors:

- `IncrementalFstSet::new`, `IncrementalFstMap::new`
- `from_data(Option<Vec<u8>>, options)` — in-memory FST bytes, `None` for empty
- `unsafe fn from_persisted_mmap(path, options)` — memory-map an FST file (opt-in `mmap` feature)
- `FstConfigOptions::with_initial_buffer(CompactArenaSet)` — restore a set's pending buffer
- `FstConfigOptions::with_initial_map_buffer(CompactArenaMap)` — restore a map's

Reads and iteration:

- set: `contains`, `len`, `is_empty`, `stream`, `search(automaton)`
- map: `get`, `contains_key`, `len`, `is_empty`, `stream`, `search(automaton)`
- streams implement `Iterator` (`Vec<u8>` for sets, `(Vec<u8>, u64)` for maps)

## Persistence

The crate does no file I/O on its own behalf. A container's state is two pieces, and a
checkpoint captures both together under one lock:

1. the persisted FST bytes, `checkpoint.base_bytes()`;
2. the pending mutation buffer, `checkpoint.buffer()`, which serialises with the `serde`
   feature.

To save, store the base bytes, a digest of them, and the buffer, together and atomically in
your own store:

```rust,ignore
let checkpoint = set.checkpoint();
let base = checkpoint.base_bytes().to_vec();
let digest = my_digest(&base);                        // your digest policy
let buffer_json = serde_json::to_string(checkpoint.buffer())?;
```

To restore, verify the digest before any byte is used, then rebuild the container:

```rust,ignore
assert_eq!(my_digest(&base), digest);                 // reject the image on mismatch
let buffer: CompactArenaSet = serde_json::from_str(&buffer_json)?;
let set = IncrementalFstSet::from_data(
    Some(base),
    Some(FstConfigOptions::new().with_initial_buffer(buffer)),
)?;
```

Use only bytes this crate produced under the digest rule. `from_data` checks only the FST
header, so a damaged body can panic when it is read. `persisted_fst_as_bytes()` is a
diagnostic accessor and is not a persistence path. The operating contract is in
`experiments/chrysalis-first-flight-v01/CHRYSALIS-PRODUCTION-CONTRACT.md` (created at release).

## Tests and demo

```text
cargo test --all-features
cargo run --release --example demo --features mmap   # the demo needs the opt-in `mmap` feature
```

The E2E suite (`tests/e2e.rs`) covers:

- insert/update/remove semantics and change reporting
- automatic rebuilds by live-entry count and by tombstone ratio
- tombstones shadowing persisted keys, resolved by a later rebuild
- merged streaming order and tombstone filtering
- automaton search over persisted and buffered keys
- persistence round-trips with a non-empty buffer, including serde snapshots
- mmap reloads
- randomized differential tests of set and map against `BTreeSet`/`BTreeMap`, with
  periodic streams and a final full-rebuild equivalence check
- `fst::Set`/`fst::Map` reading the persisted bytes directly
- empty keys, invalid bytes, and wrong-buffer-kind errors

The demo builds 50k set keys and 20k map keys incrementally, removes a third of the set,
folds the buffers in, writes and mmap-reloads the FST, and checks every stage against the
models.

## Implementation notes

- `CompactArenaSet` / `CompactArenaMap` store keys once in a contiguous byte arena with
  sorted spans into it. A live-entry counter keeps `len` O(1) instead of scanning spans.
- The merge cursor reads the persisted FST a page at a time. Streams hold the lock guard
  and the cursor separately, which avoids a self-referential struct (and any dependency
  such as `ouroboros`).
- Rebuilds merge into an in-memory `Vec<u8>` and then parse it as an FST, so no temp file
  or `tempfile` dependency is needed.
- Automata are applied to buffered keys with a small transition walk (`start`,
  `can_match`, `accept`, `accept_eof`), because the `fst` crate only applies automata
  while streaming an existing FST.

Feature flags:

- `serde` (default) — derive `Serialize`/`Deserialize` for the arena types and snapshots.
- `mmap` (opt-in) — `from_persisted_mmap` through `memmap2`. Its constructors are `unsafe`:
  the caller must guarantee the mapped file is not modified while the container lives. This
  feature is outside the qualified configuration; without it the crate contains no unsafe code.
- `pulse` (opt-in, experiment-only) — hidden probes for the Pulse campaign. Not for production.

The qualified configuration is the default feature set. The qualification evidence and the
operating limits are in the release documents in `experiments/chrysalis-first-flight-v01/`.
