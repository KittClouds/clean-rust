# BC1-03 Native Gateway Contract — v04 closeout

**Directive:** MEMORY-ASCENT-BC1-03-V01  
**Status:** completed bounded qualification; ready for Camp II review  
**Candidate:** `BC1-03-RELEASE-QUALIFICATION-v04`  
**Workspace:** `C:\code land\clean-rust\experiments\memory-ascent-bc1-03-20261204`

## Boundary

A native Rust process exposes the BC1-01/02 persistence and correspondence operations over local synchronous MCP stdio. It uses one authoritative SQLite database and one active application operation. It does not host inference, model assets, a retrieval engine, HTTP, a background worker, persistent payload snapshots, or an application request queue. The default launch policy is read-only.

## Native and wire contract

The same typed dispatch serves Rust callers and the MCP adapter. The eight tools are `resource_get`, `revision_get`, `payload_read`, `relation_trace`, `generation_inspect`, `coordinate_resolve`, `changeset_apply`, and `system_status`. Metadata lookup does not materialize the full payload. Payload access requires an explicit mode and bounded ranges; verification modes remain distinct.

MCP uses newline-delimited UTF-8 JSON-RPC on stdin/stdout, stderr for diagnostics, pinned to protocol 2025-11-25. The implemented surface is initialize, initialized notification, ping, tools/list and tools/call. IDs and large unsigned values have explicit representations. Standard optional `clientInfo.description` and `_meta` are accepted where exercised. This is a scoped stdio compatibility check, not universal MCP certification.

## Authorization

Mutation is available only when the process is explicitly launched with writer policy and a configured scope ID plus resource prefix. Each request also binds the operation class, idempotency key, canonical request digest, explicit expected current heads, and all relation endpoints to that scope. Exact retries return the stored receipt; conflicting reuse is refused. Read-only requests cannot escalate authority by naming a principal or resource. The trust boundary is the local launcher and operating-system/database permissions; hostile local principals and multi-user isolation were not tested.

## Frozen admission envelope

- Frame and complete response: 1 MiB each; JSON depth 64; request ID 128 bytes.
- Raw bytes per payload-bearing operation: 128 KiB; at most 64 ranges/coordinates.
- Relationship rows: 128.
- Aggregate decoded mutation payload: 256 KiB; 64 mutation items.
- One active operation; zero application queue; zero persistent payload snapshots.
- Tested generation envelope: 256 occurrences, 16 MiB aggregate source payload, 16 MiB individual source.

The SQLite connection is WAL, FULL synchronous, foreign keys on, one connection, 2,000-page negative cache setting, mmap disabled. The Job Object commit ceiling is 256 MiB and was assigned before the child resumed.

## Scientific boundary

This establishes a lightweight local access gateway over synthetic BC1 fixtures. It does not establish production security, external network compatibility, power-loss qualification, model integration, application readiness for untrusted concurrent users, or Camp II integration. See the verification receipt, operation schemas, authorization receipt, and economics files for measured details.
