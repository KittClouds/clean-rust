# Stage 0 · Code seams behind QPS and WILD-02 memory peaks

**Status:** source inspection tied to the loader comparison; no implementation change.

The same scratch generation was opened in three concurrent and three sequential diagnostic runs. The bracketed pass measured a QPS interval high-water of 144,748,544 B (138.04 MiB), falling to 71,094,272 B (67.80 MiB) before WILD-02. The WILD-02 interval peaked at 216,543,232 B (206.51 MiB) and settled at 214,441,984 B (204.51 MiB). These are stage measurements, not exact per-field allocation counts.

## QPS feed and index overlap

In `generation.rs`, `open_generation` decodes the persisted feed and builds the runtime QPS index before the feed leaves scope:

```rust
let feed: PersistedQpsFeedV1 = read_versioned_bin(
    &gen_dir.join(QPS_FEED_BIN_FILE),
    MAGIC_QPS_FEED,
    BIN_FORMAT_VERSION,
)?;
let (idx, _) = build_qps_from_feed(&feed.docs)?;
```

`build_qps_from_feed` iterates the feed's owned `(u64, String, String)` rows and passes borrowed title/body slices into `QpsBuilder`. The built index must own whatever it retains, so the feed and index coexist during construction. The feed is dropped when the loader closure returns. This lifetime matches the observed QPS high-water followed by a much lower post-QPS checkpoint; exact bytes attributable to the feed versus the builder remain unmeasured.

## WILD-02 decode and runtime conversion

The shared binary reader maps the persisted file, validates its header and BLAKE3 digest, then bincode-decodes an owned value. The WILD-02 loader converts that persisted representation into runtime structures:

```rust
let payload: PersistedWild02V1 = read_versioned_bin(path, MAGIC_WILD02, BIN_FORMAT_VERSION)?;
let state = payload.into_runtime();
```

`into_runtime` rebuilds several `HashMap`s from persisted vectors, including graph nodes, adjacency, discourse, lower-text, and IDF tables. This gives a clear place to measure field-by-field transient and retained allocations. It does not prove that allocator fragmentation caused the observed Private Bytes gap; mapped pages, conversion allocations, allocator state, and uncounted structures still need separate attribution.

The source seam and measurements support this ordering for the next Stage 0 probe:

1. Split QPS feed mmap/decode, QPS index construction, and feed drop into separate allocator snapshots.
2. Split WILD-02 mmap/decode, `into_runtime`, and each runtime field's capacity estimate.
3. Preserve the current concurrent baseline and compare exact loaded counts plus the frozen retrieval query set before accepting any serving-path change.

Do not infer semantic or retrieval parity from a successful generation open. The mode comparison ran no retrieval queries. No candidate optimization is authorized or implemented by this note.

## Source pointers

- [generation.rs](../../kammi-hybrid-runtime/src/generation.rs): `build_qps_from_feed` and the feed/index loader sequence.
- [binary_persist.rs](../../kammi-hybrid-runtime/src/binary_persist.rs): mmap/hash/decode path and `PersistedWild02V1::into_runtime`.
- [OPEN-GENERATION-LOADER-COMPARISON-ADDENDUM-v01.md](OPEN-GENERATION-LOADER-COMPARISON-ADDENDUM-v01.md): measured comparison and limits.
- [OPEN-GENERATION-RETENTION-CLARIFICATION-v01.md](OPEN-GENERATION-RETENTION-CLARIFICATION-v01.md): local scratch retention boundary.
