# BC1-02 · Coordinate Contract

**Directive:** `MEMORY-ASCENT-BC1-02-V01`  
**Workspace:** `experiments/memory-ascent-bc1-02-20261204`  
**Disposition:** `BC1_02_COORDINATE_FOUNDRY_ESTABLISHED__READY_FOR_NATIVE_GATEWAY_REVIEW`  
**Scope:** BC1-02 only. BC1-03 was not started.

## Purpose

BC1-01 resources and revisions remain the durable identity system. BC1-02 adds a versioned representation passport that maps generation-local ordinals to exact source revision identities and half-open source byte intervals. A computational ordinal has no meaning without its generation reference.

The same source bytes may belong to separate resource identities. Reordering a representation changes its ordinal mapping only; it does not rename or merge source resources. Distinct typed occurrences may point to the same source revision and identical byte range.

This contract establishes identity correspondence and integrity. It does not establish semantic correctness, entailment, truth, access permission, or authority.

## Coordinate identities

The Rust API gives distinct roles to:

| Identity | Contract |
|---|---|
| `RevisionRef` | Stable resource ID plus exact immutable revision ID. |
| `PayloadIdentity` | SHA-256 content identity; not an authorization token. |
| `ByteInterval` | Checked half-open `[start,end)` byte range, with UTF-8 boundary checks for text. |
| `OccurrenceIdentity` | Typed occurrence identity within the passport. |
| `Coordinate` | `RevisionRef` of one generation plus `GenerationOrdinal`. |
| `GenerationOrdinal` | `u32` local index; resolvable only with its generation. |

The API rejects duplicate occurrence identities and invalid ranges. Packed values reject repeated ordinals. Batch resolution is capped at 256 requested coordinates and 16 MiB of aggregate returned source bytes.

## Representation passport

Each generation consists of two immutable resource revisions published together:

1. A JSON passport resource containing generation identity, producer/configuration identity, exact population revision and members, source current-head pins, representation resource/revision and digest, ordered occurrence mappings, supported operations, and validity conditions.
2. A packed computational payload resource containing one signed `i64` value per `u32` generation-local ordinal.

The generation passport and computational values are linked to the population and exact input revisions by the existing version-bound `depends_on` relation. The current population membership is itself an immutable revision. This provides an explicit membership revision without adding tables.

No schema extension was needed: the implementation retains BC1-01's five application tables (`payload`, `resource`, `revision`, `relation`, `commit_log`) and existing indexes.

## Publication and read set

Candidate construction and source validation occur before the write transaction. Publication uses BC1-01's immediate SQLite transaction and validates, within it:

- expected current generation head;
- expected current representation head;
- exact population revision head;
- current source head for every resource in the population;
- resource mutation ownership and revision preconditions;
- payload, revision, typed relation, commit receipt, and idempotency identity.

The read-set expectations are included in the idempotency request digest. A stale input fails before any associated generation, representation, relation, or commit receipt is published. A successful publication's linearization point is the SQLite transaction commit. Construction is outside the short write transaction.

## Validity and historical reads

`CURRENT` means the passport, population, representation, exact input revisions and integrity digests validate, and all declared current heads still match in one deferred SQLite read snapshot.

`STALE` means the stored generation is structurally valid but one or more tracked heads changed. Explicit `AllowHistorical` mode can still resolve its original pinned revisions. `RequireCurrent` refuses it.

`UNAVAILABLE` identifies a missing generation or required persisted input. `INVALID` identifies corruption, digest mismatch, unsupported format, malformed/truncated content, bad correspondence, or incomplete version-bound relationships. These states are not collapsed into a successful empty result.

The currentness observation linearizes at the first read in the deferred SQLite transaction snapshot. It does not claim freshness outside the exact population and heads it checks.

## Persistence and access boundary

The existing range method remains available. A verified owned snapshot hashes a complete immutable payload once when opened, then serves ranges from owned memory. A separate incremental-BLOB batch method hashes the complete stored BLOB for every batch, then reads bounded ranges in the same read snapshot. These access paths have different integrity timing and are reported separately.

No automatic indexing, retrieval, semantic inference, embeddings, FTS, vector store, background worker, external MCP, legacy ingestion, or production connection was added. Synthetic fixtures remain local to this workspace.
