# BC1-02 · Scientific Closeout

**Directive:** `MEMORY-ASCENT-BC1-02-V01`  
**Result:** `BC1_02_COORDINATE_FOUNDRY_ESTABLISHED__READY_FOR_NATIVE_GATEWAY_REVIEW`  
**Scope:** BC1-02 only. BC1-03 was not begun.

## Finding

The five-table BC1-01 SQLite substrate can represent the tested correspondence responsibilities without a second catalog or schema extension. An immutable passport and packed computational payload can be published as resource revisions, linked to an exact population revision and input revisions, and resolved through generation-bound ordinals.

Changing ordinal order across generations did not change source resource or revision identity. An independent fixture oracle recovered the expected exact source bytes, revision, typed occurrence, interval, and integer value under both arrangements. Two occurrences with different types and identities correctly shared one text range. Two resource IDs with identical content remained distinct. A batch resolved within one pinned read transaction and returned in request order.

## Atomicity and validity

Publication checks the expected generation and representation heads plus the population and source current-head read set inside the same immediate transaction that publishes revisions, relationships and the receipt. Source revision changes, population additions and withdrawals during candidate construction were refused without partial state. Two competing publications against one expected generation had exactly one winner. Replaying a committed identity returned the original receipt; conflicting reuse was rejected.

Before-commit process interruption rolled back the generation and allowed one retry. After-commit interruption left one complete generation; retry returned the original receipt. A supported SQLite backup restored and resolved the generation without in-memory state. Historical generations remain explicitly readable as stale; current-only reads reject them. Corrupt passport and value payloads resolve as `INVALID`; missing generation resolves as `UNAVAILABLE`.

## Access economics

The final release run is recorded in `results/BC1-02-ECONOMICS.json`. Each of three synthetic databases used 256 mapping entries and the same 192-request schedule per path. On the 16 MiB payload, ordinary SQLite range calls measured 15.20 ms median / 18.03 ms p95 and 2.97 s across 192 requests. A once-verified owned snapshot took 32.11 ms to open/hash and 32.14 ms total including all scheduled range reads, retaining 16 MiB and avoiding per-range SQL. Incremental BLOB batches, which rehashed all 16 MiB for each of three 64-range batches, measured 32.40 ms median / 32.48 ms p95 per batch and 89.80 ms total. These paths have distinct integrity contracts; timings are one-run descriptive observations, not promotion criteria.

The 4 KiB and 1 MiB results, publication, reopen, revalidation, backup, restore and footprint measurements are in the JSON report. The diagnostic process was hard-limited by a Windows Job Object to 2 GiB; its observed peak working set was 93,827,072 bytes (89.48 MiB). No physical I/O or allocation-count claim is made.

## Verification and scope

The BC1-01 manifest digest matched the supplied pin and all 28 declared files matched their hashes and lengths. The inherited eight integration tests remain present and passed. The complete successor suite passed 16 integration tests: 8 inherited and 8 new. Formatting and warning-free scoped Clippy passed. The database schema remains the parent's five application tables.

No owner index-mapping implementation was identified in bounded local parent/source references; this closeout makes no claim about future external index formats. No legacy data, real retrieval index, production installation, MCP interface, or external service was used. The research result is representation addressing and atomic validity over synthetic resources, not retrieval quality or semantic interpretation.

## Disposition

Coordinate Foundry is established for the bounded tested responsibilities and is ready for a separate native gateway review. This closeout does not authorize BC1-03, production ingestion, external MCP transport, GENESIS/TurboQuant integration, or an optimization campaign. Stop here.
