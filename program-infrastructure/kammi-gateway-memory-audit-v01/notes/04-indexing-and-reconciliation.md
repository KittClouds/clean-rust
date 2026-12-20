# Hotspot 04 — Library ingestion copies and reconciliation metadata

## Evidence

For changed files, `admit_lab_file` reads the whole file with `fs::read` (maximum 2 MiB, 256 KiB for CSV), scans the borrowed UTF-8 text for policy, then copies up to 64 KiB of prose or 16 KiB of JSON into an owned FTS string. A `walk_lab_root` batch holds up to 128 `IndexedEntry` values before flushing. Full reconciliation also materializes all existing artifact IDs in a `HashMap`, a `seen_ids` `HashSet`, and a changed-artifact vector. The changed vector is retained until the reconciliation returns.

Relevant code: `program-infrastructure/kammi-link-v01/crates/kammi-link-library/src/lib.rs:25-28, 464-500, 525-543, 1572-1615, 1706-1808, 1815-1875`.

## Current shape

```rust
let raw_bytes = fs::read(&canon_file)?;
let text = std::str::from_utf8(&raw_bytes)?;
check_content_secrets(text)?;
let fts_content = text[..fts_end].to_string();
batch.push(IndexedEntry { content: fts_content, .. });
if batch.len() >= 128 { flush_batch(...); }
```

```rust
let existing: HashMap<String, (i64, i64)> = self.load_existing_rows(None)?;
let mut seen_ids: HashSet<String> = HashSet::new();
let mut changes: Vec<ChangedArtifact> = Vec::new();
```

## Lower-memory direction

The read is bounded by the file cap, so do not replace it with mmap blindly. The larger improvement opportunity is reducing duplicated IDs/paths and not accumulating full change records for a reconciliation caller that only needs counts. Keep rich `ChangedArtifact` details for targeted event batches, but consider a count-only/full-reconcile mode or a SQLite temp table for seen IDs when catalogs grow:

```rust
enum ChangeOutput<'a> {
    Detailed(&'a mut Vec<ChangedArtifact>),
    CountsOnly,
}

// Full reconcile can update counters and stale rows without retaining every path string.
```

If indexing many large files at once becomes a measured peak, lower batch byte budget rather than just the entry count:

```rust
const MAX_BATCH_CONTENT_BYTES: usize = 4 * 1024 * 1024;
if batch.len() >= MAX_BATCH_ENTRIES || batch_bytes >= MAX_BATCH_CONTENT_BYTES {
    flush_batch(...);
}
```

The illustrative cap must be selected from observed workload and must preserve transaction semantics and retry behavior. Existing FTS text limits and admission rules should remain unchanged during a memory-only optimization.
