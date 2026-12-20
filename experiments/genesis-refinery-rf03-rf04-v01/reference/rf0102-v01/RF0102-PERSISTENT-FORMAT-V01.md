# REFINERY RF0102 · Compiled format v1

## Framing

The file begins with a 156-byte little-endian header, followed by a JSON metadata section and a JSON query-state section.

| Offset | Width | Field |
|---:|---:|---|
| 0 | 8 | Magic `GNRF0001` |
| 8 | 4 | Format version `1` |
| 12 | 8 | Metadata byte length |
| 20 | 8 | Query-state byte length |
| 28 | 32 | Metadata SHA-256 |
| 60 | 32 | Metadata BLAKE3 |
| 92 | 32 | Query-state SHA-256 |
| 124 | 32 | Query-state BLAKE3 |
| 156 | variable | Metadata bytes, then query-state bytes |

The format caps metadata at 256 MiB and query state at 64 GiB. Length arithmetic uses checked addition/conversion; the declared sections must exactly consume the file. Files are created with `create_new` and synced before success is reported. Existing paths are not overwritten.

## Metadata and state

Metadata schema is `genesis.compiled-generation/v1`. It records generation ID, closed configuration ID, configuration fingerprint, multi-field setting and sorted host source identities. Each identity includes namespace/resource ID, document/revision IDs, full-source BLAKE3 and UTF-8 byte length.

Query-state schema is `genesis.idx-p1-query-state/v1`. It stores logical typed fields rather than Rust object layout. Dictionary keys are sorted. Floating-point posting impacts are stored as integer bit representations. IDX-P1 positional span streams are retained in their existing encoded form alongside offsets and directory entries.

The independent Python decoder parsed the five source-bound golden artifacts. It checked their dimensions and rejected rehashed structurally invalid positional state. Receipt: `receipts/RF0102-INDEPENDENT-DECODER-SOURCE-BOUND-V01.json`.

## Open behavior

Open maps the file read-only, validates magic, version, bounded lengths, section digests, metadata schema, expected generation/configuration, configuration fingerprint, source tables, document IDs, byte lengths and positional structure. It then deserializes the state into owned runtime maps and vectors. The source-to-index builder call counter remained zero during open in the host and repeated lifecycle evidence.

This is not a direct memory-mapped query representation. The mapping is used for validation and parsing; decoded serving data is owned. It avoids re-reading or re-tokenizing source documents and avoids re-running the source builder, but it still pays JSON parsing, allocation and state reconstruction costs.

## Integrity boundary

Section hashes detect ordinary byte damage. The expected generation SHA-256 currently identifies the serialized metadata manifest; the section digests are stored in the same file. This is corruption detection, not a signature or authenticated publisher identity. A party able to rewrite state and recompute its header hashes is outside the demonstrated threat model. The tested rehashed mutation was structurally invalid and correctly rejected. A future format may bind a trusted whole-artifact digest or authenticated root if the host's threat model requires it.

## Compatibility

Unknown magic, versions, schemas, configurations, incompatible generation pins, invalid offsets/counts, duplicate or unordered dictionary keys, overflow and truncated/extra data are rejected. Format evolution requires a new explicit version; v1 does not promise compatibility with W1-E, IDX-P0/P2 or later configuration semantics.
