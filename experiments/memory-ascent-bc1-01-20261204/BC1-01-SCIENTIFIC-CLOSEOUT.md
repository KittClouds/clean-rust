# BC1-01 · Scientific Closeout

**Directive:** `MEMORY-ASCENT-BC1-01-V01`  
**Outcome:** `BC1_01_BEDROCK_ESTABLISHED__READY_FOR_COORDINATE_FOUNDRY_REVIEW`  
**Scope:** BC1-01 only. No BC1-02 work was begun.

## Result

The minimum persistence core in this work package is sufficient for the tested responsibilities: exact binary payload identity, independent resource/revision identities, immutable revision history, typed version-bound relations, expected-head state transitions, idempotent atomic publication, bounded reads, concurrent writer conflict handling, process-interruption recovery, integrity inspection, and supported backup/restore.

The implementation uses five application tables and three explicit indexes in one SQLite database. Equal payloads can be physically deduplicated by SHA-256 within that database, while separate resource and revision identities remain distinct. Digest equality is checked against actual bytes. Foreign keys bind revision ownership and both relationship endpoints. A publication uses one immediate SQLite transaction for the commit receipt, payload/revision rows, relations, and current-head moves.

## Integrity evidence

The deterministic synthetic fixture exercised 64 revision families, 69 resources, 261 history revisions before a final cutover, 262 revisions at close, 255 pre-cutover relations, and 256 final relations. It included empty, all-byte-values, NUL-containing, invalid UTF-8, multibyte UTF-8 with CRLF, duplicate-content distinct-resource, and 1 MiB payload cases.

All 8 integration tests passed. In particular, both racing writers used the same expected revision and exactly one committed; the other received a typed stale-head conflict. A pinned reader observed a coherent snapshot. A child process aborted before commit and left no partial state. A child process aborted after commit but before acknowledging; replay returned the original committed receipt without duplication. The supported SQLite backup restored with matching counts, relationships, revisions, payload digests/bytes, and receipts.

These are process-crash and synthetic-fixture results. They do not establish power-loss behavior or real-workspace reliability.

## Descriptive economics

Canonical run: [BC1-01-ECONOMICS.json](BC1-01-ECONOMICS.json), SHA-256 `7c1e0255b9823bbf8068950839bc309b538aaae1ff9bcaadc861feba8b141cdd`.

The fixture began with 64 history families and 69 resources, committed 261 history revisions and 255 relations over five history transactions, then performed a final one-revision/one-relation cutover. It handled 1,063,337 input payload bytes before that cutover. Final counts were 69 resources, 262 revisions, 261 distinct payload rows, 256 relations, and 6 commit receipts.

On this one Windows x86-64 run, configured with WAL, foreign keys, FULL synchronous mode, and a 2,000 ms busy timeout:

- Resource lookup: p50/p95 6.7/7.0 µs; exact revision lookup: 16.0/31.9 µs.
- Reading 4 KiB from a 1 MiB payload: 266.3/461.7 µs p50/p95.
- Forward/reverse relationship lookup: 15.9/14.4 µs p50.
- Atomic publication: 1.3446 ms; idempotent replay: 0.0991 ms.
- Online backup: 11.7961 ms; restore open plus integrity check: 7.7408 ms.
- Database plus WAL before checkpoint: 1,932,288 bytes; database after checkpoint: 1,347,584 bytes.
- Process peak working set: 12,161,024 bytes, including the runner and runtime.

This is a descriptive measurement of one generated fixture, not a benchmark campaign. No performance threshold was part of BC1-01.

## Functional-model interpretation

The retained-state core directly serves durable **Recover** and **Revise** responsibilities, and supports bounded direct identity/revision lookup. It does not implement semantic **Retrieve**, application **Execute**, memory **Compose**, or adaptive **Develop** behavior. No representation or index is retained without a tested responsibility. The next functional capabilities require a separate contract and authorization.

## Boundaries and disposition

The database schema, direct Rust API, binary/text range behavior, atomic publication, recovery, and economics baseline are ready for independent Coordinate Foundry review. External MCP transport, model/embedding state, FTS, vector search, persistent retrieval indexes, legacy ingestion, and production integration remain outside this work package. Parent SUBSTRATE-00 and other research/production trees were not changed.

**Stop point:** BC1-01 complete. BC1-02 has not begun.
