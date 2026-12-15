# Kammi Gateway Memory Audit V01

**Date:** 2026-12-02  
**Scope:** read-only architecture and source audit of the running Kammi Link gateway and its optional live Library/hybrid runtime.  
**Disposition:** diagnostic only; no service, configuration, database, or production data changed.

## Executive finding

The gateway process is using substantially more memory than the earlier candidate qualification recorded. A fresh process sample showed a working set of **909,369,344 bytes (867.5 MiB)** and private bytes of **1,255,596,032 bytes (1,197.5 MiB)**. The attached Task Manager image showed 760 MB at an earlier sampling point. The live `/health` response says the hybrid runtime is enabled and loaded, with **10,605 indexed files / 648,596,568 bytes** and live hybrid generation `live-20261202T061335361Z`.

The strongest source-level explanation is the loaded hybrid engine: it keeps an owned corpus snapshot, separately built lexical/graph representations, parsed revision metadata, duplicated path/ID sets, and a resident ONNX embedder in one long-lived process. Generation refresh and reload can temporarily overlap old and new generations, and refresh also clones the entire snapshot plus materializes reusable vectors into a `HashMap<String, Vec<f32>>`.

This is an architecture audit, not a component-level memory profile. The exact live executable path and command line were unavailable from the current Windows process-inspection API. The code findings below match the checked-out source; the current server reports that hybrid is active, but I cannot prove the running binary hash equals this checkout. No memory leak is established.

## Current observations

| Evidence | Observation | Interpretation |
|---|---:|---|
| Windows process sample | 867.5 MiB working set; 1,197.5 MiB private bytes | One point-in-time sample; not a peak profile |
| Live `/health` | `hybrid_runtime_exp_enabled=true`, `hybrid_runtime_exp_loaded=true` | The optional hybrid runtime is resident/active |
| Live `/health` | 10,605 indexed files; 648,596,568 indexed bytes | Larger source population than the earlier qualification |
| Live `/health` | queue pending 340; oldest pending age 186,726,869 ms; hybrid dirty=false | Operational queue-age anomaly to investigate separately; queue rows are durable SQLite state, not proof of equivalent RAM use |
| Earlier candidate report | 319 MB idle working set with embedder resident; 384 MB sampled peak / 454 MB self-reported peak | Historical baseline, not directly comparable: earlier indexed 8,801 files / 361 MB and may differ in exact executable, model and runtime configuration |
| Earlier real-root scale run | 25 MB idle working set without hybrid runtime; 8,801 files / 361 MB | Demonstrates lexical-only host cost was small in that earlier setup, not a promise for today's process |

The indexed source grew about **20% by file count** and **80% by bytes** versus that earlier report. This contributes to hybrid representation size, but does not by itself explain the full working-set difference. The existing evidence does not isolate the contribution of the embedder, snapshot, QPS, WILD-02, maps, SQLite or OS file cache.

## Ranked findings

1. **P0 for memory attribution — the loaded hybrid generation is much richer than its on-disk representation.** `LoadedGeneration` owns a full `AuthorizedCorpusSnapshot` plus QPS, WILD-02 text/discourse/graph structures and quantized retrieval indexes. The snapshot is deserialized into owned Rust values; it is not served as a zero-copy mapped view. The engine additionally builds C2 revision metadata and new sets containing copied document paths and artifact IDs. The embedder stays resident while the engine is loaded.
2. **P1 — refresh peak duplicates corpus-sized data.** `apply_b3_revision_repair` clones the full snapshot. `live_refresh` retains `raw_snap` and `snap` through fingerprinting, reuse lookup and generation writing. The reuse pool copies each selected span vector into a separately allocated `Vec<f32>`, with an owned string key, across CURRENT, PREVIOUS and bootstrap generations.
3. **P1 — generation open can spike memory.** Every generation file is integrity-hashed using `fs::read`; binary readers mmap then deserialize into owned values. QPS, WILD-02 and embedding indexes are loaded concurrently. During hot reload, the old serving engine remains available while the new engine is built and opened, so the process can briefly carry two generations plus loader buffers.
4. **P2 — indexing copies changed files and retains change metadata.** A changed file is read wholly into `Vec<u8>`, converted to `&str`, and copied into an FTS `String` (up to 64 KiB prose / 16 KiB JSON). Up to 128 entries are batched. Full reconciliation holds an all-catalog `existing` map and `seen_ids` set; a large change wave also accumulates a `changes` vector until the pass completes.
5. **P2 — watcher buffering has a high configured ceiling.** The live watcher channel has capacity 65,536 `RawEvent` values, each including an owned `PathBuf`; a separate durable queue permits 50,000 pending paths. The latter is disk-backed, but an event storm can still put many allocated paths in the in-memory channel. Current health shows 340 durable pending rows and a two-day-old oldest item while `hybrid_dirty=false`; inspect queue state and scheduling before increasing capacity.
6. **P3 / conditional — query and verification paths make bounded copies.** Hybrid output clones selected hit strings into response structs. `shadow_verify=true` runs an additional exact retrieval and allocates candidate sets. These are request-time costs, bounded by query limit and only material for the shadow path; they are unlikely to explain the idle baseline.

## Recommended order

1. **Measure before changing semantics:** capture private bytes, working set, commit, GPU memory, and per-component load timings with hybrid disabled/cold, after first hybrid query, after idle, during reload, and after reload. Use the same process build and corpus for every comparison. A small allocation/RSS profiler or ETW trace should identify whether ONNX, owned generation data, mapped indexes, or SQLite dominates.
2. **Take the safe peak reduction first:** after `apply_b3_revision_repair`, explicitly drop `raw_snap`; prove output fingerprints and clean rebuild remain unchanged. This removes an avoidable duplicate snapshot during the rest of refresh.
3. **Remove duplicate serving indexes:** derive document membership checks from one compact generation-owned index rather than copying every path and artifact ID into additional `HashSet<String>` values. Review `C2MetadataCache` for compact integer/date representations and avoid per-span repeated owned revision strings.
4. **Bound refresh reuse memory:** prefer CURRENT vectors first and fetch older generations on cache misses; store vectors in a contiguous slab with row offsets rather than one heap allocation per `Vec<f32>`. Keep the exact model/config/span identity check. Retain current reuse behavior as a correctness control until measured.
5. **Reduce load spikes:** hash files incrementally through a fixed-size buffer; consider a validated borrowed/mmap index representation for immutable generation artifacts, or deserialize only the channels requested. Limit concurrent channel opens when memory is constrained. Keep integrity checks and atomic generation swaps.
6. **Right-size event queues from telemetry:** coalesce/deduplicate paths before queueing, lower the in-memory channel cap to a measured value, and let overflow request reconciliation as it already does. Investigate the stale pending queue separately; do not drop durable work just to reduce memory.
7. **Keep the hybrid path opt-in until the memory budget is known.** The current health response says it is enabled and loaded. Disabling it is an operational choice, not a code fix; this audit did not change that setting.

## What is not concluded

- No claim that the gateway is leaking memory.
- No claim that `memmap2` is absent: binary reads do use mmap, but immediately deserialize into owned types and drop the map, so the persistent runtime is not zero-copy.
- No claim that async/task count, SQLite cache, ONNX arenas or GPU allocations explain a particular number of bytes; they need component-level measurements.
- No production tuning has been applied. Every optimization recommendation needs before/after correctness, RSS/private-byte, latency and resource measurements.

## Source map

- `program-infrastructure/kammi-link-v01/crates/kammi-link-mcp/src/bin/kammi_link_gateway.rs` — runtime defaults and live Library wiring.
- `program-infrastructure/kammi-hybrid-runtime/src/generation.rs` — `LoadedGeneration`, integrity verification and generation opening.
- `program-infrastructure/kammi-hybrid-runtime/src/binary_persist.rs` — mmap plus owned deserialization.
- `program-infrastructure/kammi-hybrid-runtime/src/service.rs` — loaded engine, embedder lifetime, C2 cache, path/ID sets and response copies.
- `program-infrastructure/kammi-hybrid-runtime/src/live_refresh.rs` — snapshot and reuse-pool refresh path.
- `program-infrastructure/kammi-hybrid-runtime/src/corpus.rs` and `b3_intelligence.rs` — whole-file corpus construction and snapshot cloning.
- `program-infrastructure/kammi-hybrid-runtime/src/embed_lifecycle.rs` — per-vector reuse allocations.
- `program-infrastructure/kammi-link-v01/crates/kammi-live-library/src/lib.rs` and `watcher.rs` — queue capacities and filesystem event buffering.
- `program-infrastructure/kammi-link-v01/crates/kammi-link-library/src/lib.rs` — file indexing, reconciliation maps and FTS batches.
- `program-infrastructure/kammi-live-library-v01/EVIDENCE-REPORT.md` — historical candidate qualification and resource measurements.
