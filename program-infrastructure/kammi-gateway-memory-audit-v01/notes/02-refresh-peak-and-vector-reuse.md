# Hotspot 02 — Refresh snapshot cloning and vector reuse pool

## Evidence

`refresh_live_generation` builds `raw_snap`, calls `apply_b3_revision_repair`, then fingerprints the repaired `snap` and continues through vector reuse and generation construction. `apply_b3_revision_repair` begins with `let mut snap = b2_snapshot.clone()`, cloning document, section, span, and string payloads. The refresh then loads vectors from CURRENT, PREVIOUS, and configured bootstrap generations. `ReusePool` stores `HashMap<String, Vec<f32>>` and copies each vector with `v.to_vec()`.

Relevant code: `program-infrastructure/kammi-hybrid-runtime/src/live_refresh.rs:287-289, 318-348`; `b3_intelligence.rs:254-255`; `embed_lifecycle.rs:57-104`.

## Current shape

```rust
let (raw_snap, excl) = build_snapshot_from_sqlite(...)?;
let (snap, _rev_audit) = apply_b3_revision_repair(&raw_snap, &BTreeMap::new());
// raw_snap and snap coexist through fingerprinting, reuse lookup and generation build.
```

```rust
pub struct ReusePool {
    pub vectors_by_reuse_key: HashMap<String, Vec<f32>>,
}

// For each compatible row:
self.vectors_by_reuse_key.entry(reuse_key).or_insert_with(|| vector.to_vec());
```

## Safe first reduction

The repair function returns a fully owned snapshot. Once it returns, `raw_snap` is no longer needed. Explicitly dropping it shortens the duplicate-snapshot lifetime without changing the repaired output:

```rust
let (raw_snap, exclusions) = build_snapshot_from_sqlite(...)?;
let (snapshot, repair_audit) =
    apply_b3_revision_repair(&raw_snap, &BTreeMap::new());
drop(raw_snap); // release the original snapshot before reuse loading/building
```

Verify that the resulting fingerprint and generation bytes match the current implementation before keeping this change.

## Bounded reuse direction

Use CURRENT as the first cache source and consult PREVIOUS/bootstrap only for missing keys, instead of retaining all source vectors simultaneously. If that behavior is too costly, replace one-allocation-per-vector storage with a contiguous float slab and key-to-row offsets:

```rust
struct VectorSlab {
    values: Vec<f32>,          // row-major, dims values per row
    row_by_key: HashMap<Key, u32>,
    dims: u16,
}

fn row<'a>(slab: &'a VectorSlab, row: u32) -> &'a [f32] {
    let start = row as usize * slab.dims as usize;
    &slab.values[start..start + slab.dims as usize]
}
```

The key must still bind exact model/config/span bytes. Record reused rows, bytes retained, peak refresh memory, and embeddings avoided; no speed or memory win is claimed until measured.
