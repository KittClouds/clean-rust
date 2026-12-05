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

Reads take a shared lock; mutations take an exclusive lock. A stream holds the shared lock
for its lifetime, so writers wait until it is dropped.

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

Constructors:

- `IncrementalFstSet::new`, `IncrementalFstMap::new`
- `from_data(Option<Vec<u8>>, options)` — in-memory FST bytes, `None` for empty
- `from_persisted_mmap(path, options)` — memory-map an FST file (`mmap` feature)
- `FstConfigOptions::with_initial_buffer(CompactArenaSet)` — restore a set's pending buffer
- `FstConfigOptions::with_initial_map_buffer(CompactArenaMap)` — restore a map's

Reads and iteration:

- set: `contains`, `len`, `is_empty`, `stream`, `search(automaton)`
- map: `get`, `contains_key`, `len`, `is_empty`, `stream`, `search(automaton)`
- streams implement `Iterator` (`Vec<u8>` for sets, `(Vec<u8>, u64)` for maps)

## Persistence

The crate does no file I/O on its own behalf. A container's full state is two pieces:

1. the persisted FST bytes, `persisted_fst_as_bytes()`;
2. the pending mutations, `buffers_snapshot()`.

To save:

```rust,ignore
let fst_bytes = set.persisted_fst_as_bytes();
let pending = set.buffers_snapshot(); // Serialize with the `serde` feature
```

To restore:

```rust,ignore
let set = IncrementalFstSet::from_data(
    Some(fst_bytes),
    Some(FstConfigOptions::new().with_initial_buffer(pending.into_buffer())),
)?;
```

The persisted bytes are ordinary FST bytes: `fst::Set::new` / `fst::Map::new` can read
them directly, which is also what the end-to-end tests assert.

## Tests and demo

```text
cargo test --all-features
cargo run --release --example demo   # requires the default `mmap` feature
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
- `mmap` (default) — `from_persisted_mmap` through `memmap2`.
