# BC1-02 · Failure Ledger

## Preserved negative and limitation findings

1. **Owner index mapping unavailable in bounded reconnaissance.** No applicable owner index-mapping implementation was identifiable in the BC1-01 source and parent references inspected. No broad repository search was initiated. The synthetic contract does not stand in for a real GENESIS or TurboQuant format.
2. **Ordinary range reads do not perform a full payload digest.** They retain BC1-01 behavior: bounds/length checks and bounded result extraction, without hashing the whole payload on every read. Callers needing a digest-at-read contract must select the owned snapshot or verified BLOB path, paying their different memory/CPU costs.
3. **Verified BLOB batches rehash the full payload each time.** This preserves a stronger per-batch storage-integrity check, but costs work proportional to source payload size. It is not promoted as a universal faster path.
4. **Snapshot reads do not detect later database-file changes.** The complete payload is checked at snapshot open and then served from an immutable owned copy. It is not a live view of subsequent storage changes.
5. **Economics are one-run synthetic measurements.** Quantiles describe individual operations in one fixed schedule, not independent repeated runs or a broad performance claim. Physical disk I/O and allocator counts were not measured.
6. **Process interruption is not power-loss qualification.** Before/after-commit child-process aborts, reopen, and SQLite backup restoration passed. Sudden power loss, device failure, network filesystems, authorization, and hostile multi-tenant access were not tested.

## Corrected development attempts

- The first correspondence run had two test-fixture errors: the test assumed a fixed array order after legal ordinal reordering, and its corruption injection changed the BLOB length despite a schema length check. The oracle now joins by occurrence identity and corruption preserves byte length while invalidating the digest. The corrected tests pass; no implementation defect was inferred from those harness failures.
- The first scoped Clippy run flagged `ByteInterval::len` without `is_empty`. The API now exposes `is_empty`; the clean `-D warnings` rerun passes.
- One initial compiler warning identified an unnecessary mutable BLOB binding. It was removed; the current check is warning-free.

## Final unresolved items

No mandatory BC1-02 integrity or correspondence control remained failed or unavailable. Optional measurement gaps are allocations, CPU-time accounting, physical I/O, and repeated-run latency distributions; they are disclosed and do not support performance claims. No broader optimization or integration work was authorized.
