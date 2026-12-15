# BC1-01 · Identity and Persistence

**Directive:** `MEMORY-ASCENT-BC1-01-V01`  
**Status:** Executing bounded owner-dispatched development work  
**Workspace:** `experiments/memory-ascent-bc1-01-20261204`  
**Parent selection evidence:** SUBSTRATE-00 raw report SHA-256 `47d3eaff6127292595b5122bb7fbe9bff3a2b061167ef8e15c470c06908c19a6`  
**Substrate:** one authoritative SQLite database per runtime instance.

## Purpose

Build the smallest standalone native Rust persistence core that keeps exact bytes, stable resource identities, immutable revisions, typed revision-to-revision relations, and coherent, replayable state changes. This is a new workspace and implementation. It does not use the Library, Phoenix, MenteDB, Khive, or GraphQLite at runtime and does not ingest legacy artifacts.

The selection investigation is closed: SQLite is the substrate for BC1-01. This work does not reopen the database comparison.

## Persistent model

Five logical tables represent the initial responsibilities:

| Table | Responsibility |
|---|---|
| `payload` | Immutable byte sequence, byte length, digest algorithm, digest, physical deduplication. |
| `resource` | Stable logical identity and current revision pointer. |
| `revision` | Immutable resource version, payload, format/schema IDs, creation commit. |
| `relation` | Typed directed relation between explicit resource/revision endpoints and creation commit. |
| `commit_log` | Unique idempotency identity, bound request digest, durable commit identity/time. |

Only indexes required for digest identity, resource/revision ownership, relation endpoint lookup, and idempotency are permitted. A schema change must state the requirement it serves. No FTS, vector index, graph engine, semantic inference, universal EAV schema, or background service is part of this package.

## Invariants

1. Payloads are arbitrary bytes, including empty, NUL-containing, invalid UTF-8, and 1 MiB data. SHA-256 identity is scoped to this one database and is not an authorization token. A digest match is checked against byte length and bytes before reuse; a mismatch is an integrity error.
2. Equal payload bytes can share storage, but never merge resource or revision identity.
3. Committed revisions, payloads, relations, and commit records are immutable. A resource head changes only through a transaction with an explicit expected revision (or an explicit create expectation).
4. Resource/revision ownership and relation endpoint ownership are checked by composite foreign keys. Dangling references fail the entire operation.
5. An idempotency key binds to a canonical request digest. Exact replay returns the original commit receipt; conflicting content under that key is rejected.
6. Payload/revision/relation/head/receipt publication is one SQLite transaction. Stale or invalid operations leave committed state unchanged.
7. Each opened connection applies foreign-key enforcement, WAL mode for the file database, FULL synchronous durability, and bounded busy handling. Actual effective settings are reported.
8. `integrity_check`, `foreign_key_check`, stored byte lengths and payload hashes are independently inspectable.

## Operation surface

Typed Rust methods cover resource/current-head lookup, exact revision reads, bounded byte ranges, UTF-8-boundary-checked text ranges, sorted typed forward/reverse relation lookup, atomic `ChangeSet` application/replay, integrity inspection, and SQLite online backup. Range reads cannot exceed payload bounds. Text range reads require a UTF-8-declared revision and valid codepoint boundaries.

No arbitrary-SQL application interface is provided. External MCP transport is deferred to BC1-03.

## Durability and boundaries

The database is authoritative. WAL is part of SQLite's journal mode, not a second authority. A backup is produced with SQLite's supported backup API, then restored into an isolated destination and checked. File copying while the source is active is not accepted as the backup mechanism.

Development fixtures may use temporary databases and disposable child processes. No test database is connected to any existing application. No GENESIS, TurboQuant, retrieval index, memory-mapping serving layer, model, legacy corpus, production migration, or external service is introduced. SIMD, arenas, or parallelism are deferred because this package has no measured CPU-bound kernel that would give them a computational responsibility.

## Gate order and disposition

B0 workspace/source/build integrity → B1 byte and identity preservation → B2 transaction/revision integrity → B3 bounded concurrent publication and pinned reads → B4 interruption/replay/backup recovery → B5 descriptive economics → B6 fmt, tests, scoped Clippy and closeout. Every gate will be `PASS`, `FAIL`, or `UNAVAILABLE`; unavailable evidence is not reported as a pass. BC1-02 will not start automatically.

## Measurement contract

The synthetic corpus targets SUBSTRATE-00's scale: 64 revision families and about 257 ordinary revisions, plus explicit byte-edge fixtures and one 1 MiB payload. Report initial and repeated ingestion, exact ID/revision lookup, range access, forward/reverse relations, atomic publication, open/reopen, backup/restore, main database and WAL bytes, and process peak memory only where a reliable OS measurement is available. Record population, timing boundaries, SQLite settings, compiler, dependency pins, and actual resource observations. These are descriptive engineering references, not acceptance thresholds or a scaling campaign.
