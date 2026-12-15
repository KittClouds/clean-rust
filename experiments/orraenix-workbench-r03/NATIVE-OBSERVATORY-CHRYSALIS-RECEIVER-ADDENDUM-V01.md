# ORRÆNIX Native Observatory · Chrysalis receiver addendum v01

Status: receiver specification only. No R02 code, tool catalog, live workspace, or prior receipt was changed.

## Why this addendum exists

The existing ORRÆNIX Workbench R02 is a scoped adapter over native ORRÆA operations. Its current tool list does not expose the Chrysalis lexical index or First Breath vector lifecycle. The adapter deliberately excludes unrestricted `capability_invoke`; keep that restriction.

Chrysalis is already consumed by the Pharos lexical/approximate-match path. It is not currently a direct dependency of ORRÆA Recall's normal lexical path. Do not create a second dictionary or send FST bytes to the agent.

## Preserve the qualified Chrysalis envelope

Source: `incremental-fst` 0.1.0 release manifest and production contract, scoped to Windows x86-64 / Rust 1.96.0 / default `serde` feature.

- Up to 200,000 logical keys and 256 bytes per key. Larger populations are outside the accepted envelope.
- One serialized mutation owner; up to four concurrent readers.
- Bulk batches up to 4,096 keys require `finish_bulk_operations_and_rebuild_if_needed`.
- At 200,000 keys, measured full-range search held the read lock about 210 ms; measured prefix search took 0.21–0.39 ms for 302 hits.
- Measured non-rebuild mutation p99 was 24.8 µs; a rebuild-triggering mutation reached 1,077 ms; bulk finish reached 1,336 ms.
- The 30-minute run had zero errors, live-state ratio 1.000 and throughput ratio 0.966. Peak measured heap was 55.7 MiB inside a 2 GiB ceiling. These are single-host measurements, not universal guarantees.
- `mmap`, `pulse`, external FST import, cold-start/pagefile costs and platforms other than the qualified Windows host are outside the contract.
- Consumer persistence must atomically pair base bytes with the buffer from the same checkpoint and verify the expected digest before restore. The crate itself writes no durable artifact.

The separate Dragonfly approximate-search adapter narrows query shape to at most 32 Unicode scalars and edit radius 0–2. Its 20,000,000-transition and 10,000-result envelope values are proposed limits, not measured guarantees. A query reports Complete or Incomplete and may identify its snapshot generation/revision. The transition budget does not bound mutation-buffer scanning, and the result cap is applied after matches are materialized. Do not present that cap as a peak-memory guarantee.

## Tool boundary

Add only explicit, whitelisted operations backed by the existing native adapter. Do not re-enable generic function invocation.

1. Add a read-only lexical candidate operation through a persistent native service/snapshot. Do not reconstruct or reopen a 200k-entry index for every tool call.
2. Keep existing archive search semantics and ranking unchanged. Treat Chrysalis as a candidate-lookup lane, not a replacement for BM25F, GENESIS scoring, or canonical identity.
3. Request fields must pin lexicon generation/revision and choose exact, bounded-prefix, or bounded-approximate mode. Approximate mode also pins scalar length, radius, transition budget and result limit.
4. Return the snapshot identity, ordered candidate keys/values, distances where applicable, work used, and explicit Complete/Incomplete reason. Never promote a matched key or numeric value into an entity identity.
5. Resolve candidate values through the owning source registry. Apply namespace, source revision and permission checks before returning any source bytes. Default tool output is metadata and source handles.
6. Keep the tool response within the existing R02 frame budget (262,144 bytes). A serialized-response cap does not bound native temporary match allocation; expose approximate matching only after its materialization peak is bounded or explicitly measured.
7. Use immutable coherent snapshots for agent reads. Mutations remain a separate authorized owner operation; no agent-side raw FST download, arbitrary writes, or checkpoint restore.

## Required regression comparisons before activation

- Preserve the current R02 tool roster and behavior; record the current 36-operation surface independently.
- Exercise exact lookup, bounded prefix lookup, misses, Unicode keys, 32/33-scalar boundary, 256/257-byte key boundary, radius 0/2/3, complete and incomplete work, result truncation, snapshot consistency during mutation, and concurrent readers.
- Compare native results against the direct Chrysalis API for the same pinned snapshot. Include lock hold and allocations for the Dragonfly mutation-buffer scan.
- Measure warm service reuse separately from cold open/checkpoint restore. Do not claim that the standalone 200k result is an integrated Workbench benchmark.
- Keep First Breath's `vector_*` lifecycle a separate capability bridge. Do not make archive search implicitly activate vectors, run graph traversal, or build embeddings.

## Inheritance references

- Chrysalis production contract: `C:\code land\clean-rust\experiments\chrysalis-first-flight-v01\CHRYSALIS-PRODUCTION-CONTRACT.md`
- Chrysalis release manifest: `C:\code land\clean-rust\experiments\chrysalis-first-flight-v01\FIRST-FLIGHT-RELEASE-MANIFEST.json`
- Workbench R02 adapter: `workbench.py` dynamically filters native `tools/list` and currently excludes `capability_invoke`.
- Pharos consumer: `experiments\pharos-ph06-reborn-lighthouse-v01\workspace\crates\dragonfly-lev-chrysalis`.

This addendum does not qualify semantic entity resolution, production authority, the R02 integration, or memory/performance at the full Chrysalis envelope.

## Implementation follow-up

The opt-in exact lookup is now implemented as `orraenix_lexical_lookup` with a retained native worker, a host-pinned export and per-result access checks. The local R02 release probe verified the tool with 200,000 populated synthetic keys. It also compared the ordinary archive-search response with the lexical tool enabled and disabled. See `C:\code land\clean-rust\experiments\native-observatory-integration-limits-v01\INTEGRATION-USAGE-V01.md` and `WORKBENCH-ARCHIVE-PARITY-RECEIPT-A001.json` in that directory.

