# Hotspot 05 — Watcher channel and old pending work

## Evidence

`LiveLibraryConfig` defaults to an in-memory Tokio channel capacity of 65,536 `RawEvent` objects, each containing an owned `PathBuf`, plus a durable queue cap of 50,000 pending paths. Channel overflow already requests a full reconciliation, so the high in-memory ceiling may not be required for correctness. Current health reports 340 pending paths, an oldest pending age of 186,726,869 ms, and `hybrid_dirty=false`. This is a queue-health signal; durable SQLite rows are not the same as resident path buffers and should not be treated as the source of the 868 MiB baseline.

Relevant code: `program-infrastructure/kammi-link-v01/crates/kammi-live-library/src/lib.rs:58-93, 237-280`; `watcher.rs:18-25, 90-110`; live `/health` captured 2026-12-02.

## Current shape

```rust
pub struct RawEvent {
    pub path: PathBuf,
    pub target: EventTarget,
    pub kind: &'static str,
    pub at_ms: i64,
}

let (tx, rx) = mpsc::channel::<RawEvent>(cfg.event_channel_capacity.max(64));
```

## Lower-memory direction

Use measured event-rate and ingest-lag percentiles to set the channel size, and let the existing overflow-to-reconcile path cover bursts. Coalesce duplicate normalized paths before sending when safe. Keep durable pending work and expose queue age, retries, parked count and last progress time; investigate why the oldest item is over two days old before changing retry or retention behavior.

```rust
let event_capacity = 2_048; // example only; choose from measured burst/lag data
let (tx, rx) = mpsc::channel::<RawEvent>(event_capacity);
// On overflow, retain the current behavior: mark reconcile requested.
```

Do not reduce the persistent queue cap or discard pending records as a memory fix. First establish whether its old age is from a parked path, retry scheduling, or stale status reporting.
