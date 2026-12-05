# REFINERY RF0102 · Negative results and limitations

## Negative or mixed economic findings

- Snapshot writing had a 9.43 ms median versus 7.176 ms median source build on the small fixture. A one-shot build-and-save path did not show a time advantage.
- The v1 reader maps for validation and then parses JSON into owned serving records. Zero-copy serving and lower resident memory were not established.
- Cold-storage activation, large-corpus behavior, concurrent reader lifetime, crash recovery and old/new publication overlap were not measured.

## Qualification boundaries

- Population was a local synthetic 150-document S01 fixture; no live or sealed corpus was accessed.
- Only Windows x86-64 execution was tested; cross-platform reopening remains unverified.
- W1-H / IDX-P1 compiled reopen passed its 7,120 golden checks. W1-E / IDX-P1 passed its inherited 7,120 source-rebuild regression suite, but W1-E compiled snapshots are unsupported.
- The Python decoder is an independent structural decoder for this format's logical records. It does not establish semantic truth or independently reproduce the original source tokenizer.
- The strict isolated release-package Clippy check failed on 30 existing core warnings; diagnostics were in inherited kernel/core code. No warning was reported in the new Refinery-specific source modules, and the frozen computation was not altered to silence inherited lint output.
- Rehashed structurally invalid positional state was rejected. Hashes in the artifact are not an authenticated signature; valid-looking tampering with recomputed hashes is not covered.
- Working set/private-byte samples are process observations, not allocator accounting or enforced aggregate containment. Allocator-live bytes and some platform counters were unavailable.
- No production source provider, authority service, external permission backend, publication protocol or Memory Ascent integration was exercised.
- Historical GE-03 V01 and GE-03C A004 reports differ (98 versus 95 tests). The current inventory comparison establishes A002 at 121 tests and RF0102 at 125, with four new Refinery tests and no removed A002 test identities. The reason for the older 98/95 difference could not be reconstructed and remains unresolved.

See `receipts/RF0102-TEST-INVENTORY-RECONCILIATION-V01.json` and its append-only erratum, `receipts/RF0102-KERNEL-DELTA-V01.json`, and the lifecycle receipts for detailed evidence.
