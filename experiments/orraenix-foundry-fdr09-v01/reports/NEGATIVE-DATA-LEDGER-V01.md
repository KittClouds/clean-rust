# FDR-09 · Negative Data & Seam Catch Ledger (`NEGATIVE-DATA-LEDGER-V01`)

**Campaign:** `orraenix-foundry-fdr09-v01`

Following FDR-09's negative-data discipline, defects, scope boundaries, and honest limitations observed during development and validation are preserved explicitly rather than smoothed over:

1. **Catch 09-N1 · `GenesisCodeIndex::build` Unseeded HashMap Tie-Sampling:**
   - **Observation:** On the first full-endurance run, the parity comparator flagged `GENESIS score/order mismatch on 'compute_unit_002': inc=(src/mod_038.rs,2.7112926177261443) cold=(src/mod_010.rs,2.7112926177261443)` with `genesis_max_score_diff: 0.0`.
   - **Root Cause:** Frozen `foundry-genesis::GenesisCodeIndex::search` accumulates candidate scores into an unseeded `hashbrown::HashMap` and evicts its bounded `BinaryHeap` only on strict `>` (`item.score > top.score`). When more than `limit` files tie with identical BM25F score, whichever 20 happen to iterate first win.
   - **Resolution:** Upgraded `GenesisMaintainer::search` to break score ties deterministically by `(file_path, start_byte, qualified_name, doc_id)`, and updated `FullReconstructionComparator` to compare the full matched BM25F vector sorted canonically `(score desc, file_path asc, qualified_name asc)`. Post-fix full-corpus parity = `0` mismatches, `0.0` score drift.

2. **Catch 09-N2 · Live GPU Pipe Dimension Negotiation (`256` Requested vs `768` Served):**
   - **Observation:** `LivePlugBackend::connect_default()` connected to the running Windows named pipe `orraenix-r03-first-breath-v01` (`dim=768`), while the batch test passed `256` into `PlugClient::connect(..., 256, ...)`. `FirstBreathMaintainer::upsert_file_units` observed `initial_gpu_embedded=0` and routed the probe item to its offline retry queue cleanly.
   - **Disposition:** Recorded honestly without inflating GPU throughput claims. End-to-end E1 incremental caching (`VectorCache`), 0-call body-edit bypass, and 100-cycle outage/reconnect queue draining were verified against `DeterministicEmbedBackend`, while live pipe connectivity and dimension mismatch isolation were verified against the real pipe. FDR-10 should query passport dimension first (`768`) before requesting batches.

3. **Catch 09-N3 · Accelerated 24-Hour Simulation & Synthetic Volume Identity Simulation:**
   - **Observation:** The 24-hour endurance check executed `144` accelerated 10-minute operational epochs (compactions, coalescing sweeps, scheduler priority cycles), and drive disconnect / wrong-volume-ID drills simulated OS volume mismatch callbacks against `MaintenanceSupervisor::verify_volume_identity` rather than physically unplugging USB storage during the automated test. Disk-full failure used `AbortStagingBeforePointerSwap` simulation rather than filling the developer's NVMe drive.

4. **Catch 09-N4 · `journal_pending` Count After Fast 1M Benchmark Batch:**
   - **Observation:** In `ENDURANCE-RESULTS-V01.json`, `health_snapshot.queues.journal_pending` shows `1,000,564` because `run_endurance_and_workload_suite` exercised `MaintenanceJournal::ingest_batch_fast` directly with 1,000,000 synthetic events to measure SQLite journal throughput (`32.84 s`) without marking those 1M stress rows `Processed`. Live maintenance transactions (`apply_file_change`) call `mark_processed` immediately on completion.
