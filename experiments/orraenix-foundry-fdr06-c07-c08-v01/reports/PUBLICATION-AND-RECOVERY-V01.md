# ORRÆNIX · THE FOUNDRY — Atomic Publication & Crash Recovery (`PUBLICATION-AND-RECOVERY-V01`)

**Commission:** `orraenix-foundry-fdr06-c07-c08-v01`  
**Receipts:** [EVENT-CONTINUATION-V01.json](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr06-c07-c08-v01/receipts/EVENT-CONTINUATION-V01.json), [INTERRUPTION-RECOVERY-V01.json](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr06-c07-c08-v01/receipts/INTERRUPTION-RECOVERY-V01.json)  
**Implementation:** [publisher.rs](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr06-c07-c08-v01/crates/foundry-reactive-pub/src/publisher.rs)

---

## 1. Publication Pipeline & Fault-Tolerance Guarantees (08-A, 08-E)

`DurableGraphPublisher::consume_and_publish` follows the strict commit ordering:
1. Acquire `active_generation` from FDR-02 `CatalogStore`.
2. Paginate all pending events via `poll_events_v2(after_event_seq, pinned_until_generation, include_global_permission_events: true)` using `processed_event_seqs` deduplication.
3. Detect history truncation (`cursor_missing || min_next_seq > after_event_seq + 1`) and reconcile cleanly from live catalog state when detected.
4. Recompute affected partitions (`PartitionedReactiveWorkspace`) and seal candidate `GovernedGraph`.
5. Write staged `FDR06GRP` mmap pack (`gen_<N>.staged.bin`) + BLAKE3 checksum + `PUBLISHING_INTENT.json`.
6. Atomically rename pack -> `gen_<N>.bin` and atomically swap `ACTIVE_POINTER.json.tmp -> ACTIVE_POINTER.json`.
7. Advance FDR-02 consumer watermark (`foundry-fdr06-graph`) ONLY after pointer commit; clean up staging WAL.

---

## 2. Interruption, Recovery, and Event Pagination Measurements

- **100 interrupted publications (`INTERRUPTION-RECOVERY-V01.json`):**
  - `50` `InterruptDuringStaging`: `ACTIVE_POINTER.json` preserved the previous committed generation (`50/50`), and `recover_after_restart` cleaned uncommitted `.staged.bin` & WAL cleanly.
  - `50` `CrashAfterPublishBeforeWatermark`: `recover_after_restart` verified pack BLAKE3 checksum against `ACTIVE_POINTER.json` and completed the lagging FDR-02 watermark advance (`50/50`).
  - **Recovery latency:** **`8.25 ms` p50 / `12.36 ms` p95**.
  - **Integrity & history gates:** `corrupt_partition_rejected: true`, `missing_history_reconciled: true`.
- **Oversized & mixed event continuation (`EVENT-CONTINUATION-V01.json`):**
  - Oversized single generation (`1,201` events, `limit = 64`): legacy `changes_since` truncated at `64`, whereas `poll_events_v2` recovered all **`1,201 / 1,201` (`lost_acknowledged_events: 0`)**.
  - Mixed incremental stream (`10,398` events across `SourceAdded`/`ContentChanged`/`SourceDeleted`/`AccessRevoked`): **`10,398 / 10,398`** consumed cleanly, including **`110`** in-generation null-worktree revocations, **`0`** duplicate replay extra events.
- **Reader pin isolation (`c078_qualification.rs`):** Retaining generation 1 allows historical witness reads only while authorized; once revoked in generation 2, pinned reads on generation 1 immediately return `Denied`/`Revoked`.
