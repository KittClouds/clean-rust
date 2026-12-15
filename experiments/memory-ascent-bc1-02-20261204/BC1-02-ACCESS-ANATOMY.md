# BC1-02 · Access Anatomy

## Source-level inspection

The copied successor source was inspected before adding coordinate APIs. The BC1-01 parent is separately hash-pinned and remains unchanged.

| Path | Full payload materialized in Rust? | Full payload hashed? | Application copy behavior | SQL/read operations |
|---|---:|---:|---|---|
| `Database::get_revision` | Yes, as one `Vec<u8>`. | No on the parent API; the BC1-02 caller may hash after return. | Full SQLite BLOB returned as an owned vector. | One join/select. |
| `read_payload_range` | No full Rust-side BLOB. | No. | Returns only the requested `substr` result. | One metadata lookup plus one range select: two SQL statements. |
| `read_text_range` | No full Rust-side BLOB. | No. | Returns requested text only, after UTF-8 checks. | Metadata plus requested range path. |
| `integrity_check` | Streams database rows through validation. | Yes, every payload. | Not a range hot path. | Full integrity scan. |

The range path's bounds and source identity are checked, but it does not rehash the complete payload on each read. The copied source confirms a SQL `substr(bytes, start, length)` operation. The economics run measures observed latency; its timing alone is not used to infer SQLite's internal memory behavior.

## BC1-02 access paths

### A · Existing range reference

The unchanged `read_payload_range` is measured on the same deterministic ranges used by the other paths. It returns exact bounded bytes and does not hash the full source per request. Its two-statement count is derived from the inspected method call graph, not SQLite trace instrumentation.

### B · Verified owned snapshot

`OwnedPayloadSnapshot::open` calls `get_revision`, materializes the whole payload, checks its SHA-256 digest once, then owns the bytes. Later range calls avoid database queries and copy only returned range bytes. This shifts cost to snapshot creation and retains the complete payload in process memory. Subsequent database-file changes are not detected by each snapshot read; the snapshot is an immutable copy validated at open.

### C · Verified incremental-BLOB batch

`read_verified_blob_ranges` opens one deferred read transaction, obtains payload metadata, hashes the complete BLOB using a fixed 64 KiB stack buffer, checks requested range bounds and UTF-8 boundaries as needed, then reads up to 256 ranges through SQLite incremental BLOB access. Each batch rehashes the full payload. SQL statement count is one metadata SELECT per batch; BLOB open/read calls are SQLite API operations rather than SQL statements.

The verified BLOB method detects stored-byte corruption at each batch's snapshot. It is not a free speed substitute for an operation that does not perform that check.

## Bounded economics method

The release harness used one fixed 64-range schedule, repeated three times per path and payload size (192 logical range requests per path and size). The schedule included a 16-byte read, zero-length read, 4 KiB read, and deterministic short ranges; no path received more than 256 range requests. The verified-BLOB path grouped each 64-range sweep into one call.

Synthetic source payload sizes were 4 KiB, 1 MiB and 16 MiB. Each database also held one 256-entry generation, passport, packed values, population membership and typed dependencies. Construction, publication, first access, repeated access, coordinate resolution, reopen, generation revalidation, backup, and backup restoration were timed separately.

The harness hard-assigned its process to a Windows Job Object with a 2 GiB job/process memory ceiling. The observed total peak working set was 89.48 MiB. This was a synthetic local workload on one Windows x86-64 machine (AMD Ryzen 7 5800X3D; Rust 1.96.0); it is descriptive, not a general latency guarantee.

## Owner index mapping reconnaissance

No owner index-mapping implementation was identifiable in the bounded BC1-01 source and parent references inspected for this task. A broader repository search was not performed. The Coordinate Foundry result therefore uses an ordinary synthetic ordinal mapping and makes no claim about a future GENESIS, TurboQuant, or owner index format.
