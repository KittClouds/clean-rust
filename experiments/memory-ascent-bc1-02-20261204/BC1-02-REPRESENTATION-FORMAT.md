# BC1-02 · Representation Format

## Version 1 passport

The passport uses UTF-8 JSON produced by the fixed Rust struct serialization order. Validation parses it, reserializes it, and requires byte equality. Population member revisions are sorted by `(resource_id, revision_id)` before serialization. Source-head pins are built in resource-ID order. Passport entry order is meaningful: entry index is the generation-local ordinal and is not sorted independently.

The passport records:

- format version `u16 = 1`;
- exact generation resource/revision;
- producer ID and 32-byte SHA-256 configuration identity;
- exact population revision and population payload digest;
- sorted exact input member revision identities;
- sorted source current-head pins at construction;
- exact representation payload resource/revision and digest;
- ordered occurrence identity, occurrence type, source revision, interval and source digest;
- supported operation names and explicit validity conditions.

JSON integer values are decimal; byte intervals are unsigned 64-bit offsets with half-open semantics. The implementation caps passports at 4 MiB and mapped occurrences at 4,096. Text ranges are checked against decoded UTF-8 character boundaries. Binary source ranges allow arbitrary bytes.

## Packed computational values

The representation payload is:

| Byte offset | Width | Encoding | Meaning |
|---:|---:|---|---|
| 0 | 4 | ASCII | Magic `MCV1` |
| 4 | 2 | unsigned little-endian | Format version `1` |
| 6 | 4 | unsigned little-endian | Number of entries |
| 10 | 12 × count | repeated records | `u32` ordinal LE, then signed `i64` value LE |

Records are strictly increasing by ordinal. The decoder checks magic, version, count/length arithmetic, exact payload length, strict ordinal order, and the maximum entry count before use. Trailing or truncated bytes are rejected.

## Integrity and binding

The BC1-01 payload SHA-256 digest is checked against the actual payload bytes during candidate preparation and generation inspection. The passport stores digests of the population and representation payloads and source payload digests per occurrence. Exact revisions are linked to the generation using existing `depends_on` relations.

Identical bytes may share a physical payload row under BC1-01's deduplication contract, but resource IDs, revision IDs, occurrence IDs and generation ordinals remain logically distinct. A digest proves byte identity only; it does not grant permission or prove that an interpretation is meaningful.

## Resource and transaction layout

The passport and packed values are ordinary immutable BC1-01 revisions in separate resources. Population membership is another immutable resource revision. No new table, secondary catalog, SQLite page offset, or external index was introduced. A single commit publishes the passport, values, typed dependencies, head transitions and idempotency receipt.
