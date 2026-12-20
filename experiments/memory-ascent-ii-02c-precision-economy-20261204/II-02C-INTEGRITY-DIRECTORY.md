# II-02C · Integrity Directory Feasibility

## Mechanism

The experiment leaves the existing `PHXEM001` exact page intact and stores a separate `II02CID1/v1` per-vector SHA-256 directory in the same authoritative SQLite database. The 80-byte fixed header binds the exact representation, format and generation context; identity strings are length-delimited; each numerical row has a 32-byte digest. The implementation constructs the directory only from a fully validated exact representation.

At query time, it validates the directory and expected binding, resolves requested rows, reads bounded ranges inside a short SQLite snapshot, verifies each row digest, then passes the verified candidate slab to the existing exact f32 reranker. The bounded API caps each batch at 256 ranges. The measurement used 64 unique candidate rows per query and 512 batches across 256 query cases.

The ordinary complete-payload verification path remains available and unchanged. Selective verification does not claim that unrequested rows are intact.

## Results

| Measurement | Result |
|---|---:|
| Directory bytes per 4,096-row generation | 131,242 B |
| Directory resident bytes | 131,338 B |
| Directory / 12,582,912 B numeric slab | 1.04% |
| Exact bytes hashed by full-verification route | 3,321,987,072 B |
| Numeric bytes hashed by selective route | 50,331,648 B |
| Logical hash-work reduction | 66.0× (98.5% less) |
| Candidate bytes returned per query | 196,608 B |
| Range batches / ranges | 512 / 32,768 |
| Full vs selective median-of-case-median rerank | 23,874 / 15,122 µs |
| Latency ratio | 1.58× faster selective median |
| Controls | 7/7 PASS |

Full and selective routes returned byte-identical exact reranking results for every query where complete exact top-10 coverage existed. All parity cases are in the receipt; exact top-10 parity is 26/32, 32/32, 30/32, 32/32, 31/32, 32/32, 26/32, and 32/32 across the eight geometry/precision cases. These counts reflect candidate coverage; the directory does not increase it.

The hash-work reduction did not produce a proportional latency reduction: directory validation, SQLite range operations, digest work, and exact reranking still cost time. Directory build/publication p50 was 216 ms and p95 254 ms across four generations; directory activation p50 was 498 µs and p95 535 µs. Those costs need amortization across queries.

## Controls

1. Requested-row corruption rejected by its row digest.
2. Corruption in an untouched row remained outside selective-read detection, while whole-payload verification detected it.
3. Wrong exact revision or generation binding rejected.
4. Swapped row digest rejected.
5. Tampered directory rejected by its full digest.
6. Superseded generation rejected for current access and readable only through explicit historical mode.
7. Backup/restore preserved directory correspondence and exact reranking.

## Contract and limitations

- The exact representation identity and digest bind the directory; row offset and length follow the pinned PHXEM001 layout. A request cannot use a directory for another revision or generation.
- Only acquired ranges are verified. An untouched corrupted range may remain undetected until accessed or until a whole-payload audit runs.
- Directory validation reads and hashes the complete approximately 128 KiB directory at activation. Its table remains resident for the generation lifetime.
- Currentness is a separate check from integrity and is evaluated against the declared generation/population; historical access is explicit.
- The SQLite byte totals are logical payload accounting, not physical disk-I/O measurements.
- Candidate patterns are replays of opened II-02A development queries, not independent workload evidence.

**Disposition:** retain this as an optional selective-refinement mechanism for workloads where reduced repeated exact-page hashing matters. It does not displace the simple P1 owned path or full-payload audit by default. C0 is a useful bounded result and was not treated as a prerequisite for the remaining work.

Raw evidence: `runs/ii-02c-dev-v04/II-02C-INTEGRITY-RECEIPT.json`.
