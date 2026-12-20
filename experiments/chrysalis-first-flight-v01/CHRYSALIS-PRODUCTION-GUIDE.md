# incremental-fst · Production guide (CHRYSALIS first flight, v0.1.0)

Campaign: `LEXICON-CHRYSALIS-FIRST-FLIGHT-V01` · Work package: FFQ-07 · Date: 2026-12-06
Read with `CHRYSALIS-PRODUCTION-CONTRACT.md`, which sets the limits. This guide shows how to use the crate inside them.

## 1. What the crate is

`incremental-fst` is an updatable finite-state set and map. It keeps a compact, immutable `fst` for the persisted keys and a sorted in-memory mutation buffer in front of it. Reads see the logical state at all times. When the buffer crosses a threshold, it is merged into a new `fst` and cleared.

- `IncrementalFstSet` stores byte-string keys.
- `IncrementalFstMap` stores a `u64` value on each key.

The crate performs no file I/O. Saving and restoring state is the consumer's job (§6).

## 2. Getting it

The crate is unpublished. Consume it as a local path dependency, from the release commit or from the unpacked `.crate` in `experiments/chrysalis-first-flight-v01/release/`:

```toml
[dependencies]
incremental-fst = { path = "../incremental-fst" }
```

Toolchain: Rust 1.96.0, the version pinned in `rust-toolchain.toml`. Platform: Windows x86-64, the only tested platform.

Feature flags:

- `serde` (default): derives for the buffer types, so the buffer can be saved.
- `mmap` (opt-in, outside the contract): memory-mapped base files through `unsafe` constructors. Do not enable it for production.
- `pulse` (experiment-only): probes for the Pulse campaign. Do not enable it for production.

## 3. Configuration

```rust,ignore
use incremental_fst::{FstConfigOptions, IncrementalFstSet};

let set = IncrementalFstSet::new(Some(
    FstConfigOptions::new()
        .with_rebuild_adds_count(10_000)   // the qualified addition threshold
        .with_rebuild_dels_ratio(0.3),     // the qualified deletion ratio
))?;
```

Use these values unless you have measured a reason not to. Invalid values are rejected with `InvalidConfig`. Do not set a minimum rebuild interval: it is outside the qualified configuration.

## 4. Mutations and reads

```rust,ignore
set.insert(b"apple".to_vec())?;           // FstMutationResult { change_type, .. }
assert!(set.contains(b"apple")?);
set.remove(b"apple")?;
let len = set.len()?;                      // logical length, O(1)
```

Each mutation reports a `change_type`:

- `BuffersModified`: only the buffer moved. The persisted bytes did not change.
- `FstRebuilt`: the `fst` was rebuilt and the buffer is empty.
- `NoChange`: the logical state already agreed with the request. Nothing was written.

A failed mutation returns an error and makes no change. Mutations take `&self`. Several threads may call them, but they are serialised. One writer is the recommended pattern (decision D-2).

### Bulk ingestion

Use `bulk_insert` for batches of up to 4,096 keys. Call `finish_bulk_operations_and_rebuild_if_needed` after each batch, so the buffer is consolidated before the next one:

```rust,ignore
for batch in batches {               // each batch at most 4,096 keys
    set.bulk_insert(batch.iter().cloned())?;
    set.finish_bulk_operations_and_rebuild_if_needed()?;   // may rebuild: up to ~1.3 s
}
```

The finish call is where a rebuild happens. Its measured maximum was 1,336 ms at base 200,000. Leaving it out is measured and passes T-BULK, but then the buffer keeps growing until the next finish call (decision D-1).

## 5. Search, enumeration and cardinality

```rust,ignore
use incremental_fst::fst::automaton::{Automaton, Str};   // the trait brings `starts_with`

let hits: Vec<Vec<u8>> = set.search(Str::new("ap").starts_with())?;   // prefix search
let all: Vec<Vec<u8>> = set.stream()?.collect();                       // sorted enumeration
```

Operating notes:

- A full-range `search` holds the shared lock for its whole run. At 200,000 keys that is about 210 ms, during which writers wait (decision D-3). Avoid full-range searches while writers are busy.
- A stream holds no lock. It keeps about 32 bytes per buffered entry, so drop streams you no longer need.
- Maps: `map.get(key)`, `map.contains_key(key)`, `map.stream()` and `map.search(automaton)` behave the same way, with values.

The qualified automata are prefix, match-all, match-none, and unanchored substring (the test suites). Other automata are not in the qualified set.

## 6. Persistence and restore

The crate does not save anything. Store three things together and atomically in your own store: the base bytes, a digest of them, and the buffer.

```rust,ignore
let checkpoint = set.checkpoint();
let base = checkpoint.base_bytes().to_vec();
let digest = my_digest(&base);                    // your digest policy (e.g. a strong hash)
let buffer_json = serde_json::to_string(checkpoint.buffer())?;
// write base, digest, buffer_json atomically to your store
```

To restore, verify the digest before any byte is used, then rebuild the container:

```rust,ignore
assert_eq!(my_digest(&base), stored_digest);     // reject the image on mismatch
let buffer: CompactArenaSet = serde_json::from_str(&buffer_json)?;
let set = IncrementalFstSet::from_data(
    Some(base),
    Some(FstConfigOptions::new().with_initial_buffer(buffer)),
)?;
```

For a map, use `IncrementalFstMap::from_data` with `with_initial_map_buffer`.

Rules:

- Use only bytes this crate produced, under the digest rule. `from_data` checks only the FST header. A damaged body can panic when it is read.
- `persisted_fst_as_bytes()` is a diagnostic accessor, not a persistence path.
- Checkpoints are point-in-time and coherent under concurrent writes. Use `from_checkpoint` to restore one in-process.

## 7. Errors and panics

- Every error means the mutation made no change. Check the error, then retry or report it.
- A panic is outside that guarantee. It is only possible with a damaged base, which the digest rule excludes.
- `ArenaLimitExceeded` means the arena would pass its representable size. It is not reached inside the envelope.

## 8. Testing the integration

From the crate directory, the qualified commands are:

```text
cargo test --locked                       # default features
cargo test --locked --no-default-features
cargo clippy --locked --all-targets
```

The consumer smoke crate in `experiments/chrysalis-first-flight-v01/consumer-smoke` shows a minimal consumer using only the public API. Run it with `cargo test --locked` in that folder.

## 9. Known limits

See `CHRYSALIS-PRODUCTION-CONTRACT.md` §8 and `FIRST-FLIGHT-RESIDUAL-LEDGER.md`. Short list: Windows x86-64 and Rust 1.96.0 only; no `mmap` or `pulse` in production; no external FST import; no durability inside the crate; one writer recommended.
