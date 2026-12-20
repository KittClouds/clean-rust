# Kammi V3 Library: Database Internals and Architecture Guide

**Version:** V01  
**Scope:** Source-grounded design guide for Kammi V3, its MenteDB persistence, graph index, authority boundary, and the Phoenix/Kammi Link read path.  
**Evidence date:** Repository source and local listener check on 2026-12-10; deployment-version statements are explicitly date-bounded.  
**Status:** Architecture documentation; no database contents, credentials, or protected records were read.

## 1. Executive view

Kammi V3 is a Rust graph service built on two MenteDB subsystems. Its canonical node records live in the MenteDB record store. Directed relationships live in the MenteDB graph store. The service reconstructs a third, in-memory index that maps namespaced Kammi keys to MenteDB identifiers and node records.

This is **not one SQLite database**. The Phoenix Library panel is a client. Kammi Link has a separate SQLite/FTS5 catalog for search and refresh work. Phoenix also has its own workspace/session database. These stores have different owners and responsibilities.

```mermaid
flowchart LR
    UI[Phoenix Native Library panel] -->|read-only MCP| KL[Kammi Link gateway :4196]
    KL -->|bounded Library calls| K3[kammid :4193]
    RG[Research reader gateway :4194] -->|research read allowlist| K3
    K3 --> MEM[storage/\nrecords.db + records.wal + records_map.bin]
    K3 --> GR[graph/\ngraph.json + edges.jsonl]
    K3 --> RAM[In-memory key and ID maps]
    K3 -. hardened custody build .-> CW[custody/\ntransaction and authority journals]
    KL --> IDX[live_library.sqlite\nSQLite WAL + FTS5]
    UI --> WS[Phoenix workspace database\nchat/session/tool state]
```

The diagram is a responsibility map, not a claim that all paths participate in one transaction. In particular, MenteDB record writes, graph-edge writes, Kammi Link indexing, and hardened custody journals are distinct persistence paths.

## 2. What “the Library” names

| Component | Owns | Does not own |
|---|---|---|
| Kammi V3 / `kammid` | Canonical namespaced nodes, graph relationships, authority fields, and graph queries | Phoenix’s local workspace database or the Link search index |
| MenteDB storage | Durable MenteDB records used for Kammi nodes | A SQL schema, FTS index, or vector index |
| MenteDB graph | Directed relationships and traversal structures | Artifact bytes or the authority decision by itself |
| Kammi Link `live_library.sqlite` | A derived searchable artifact catalog, FTS5 index, and freshness/reconcile queue | Canonical V3 authority or graph truth |
| Phoenix workspace database | Phoenix-owned workspace, conversation/session, tool and local application state | Kammi V3’s canonical record store |
| Phoenix graph panel | A bounded visual projection of query results | A full graph dump or authority oracle |

The Phoenix panel in the supplied screenshot is therefore a read surface. It does not mean that MenteDB is embedded inside the Phoenix process.

## 3. Source and version boundary

The reference workspace is `program-infrastructure/kammi-v3/`. Its lockfile pins `mentedb-core`, `mentedb-storage`, and `mentedb-graph` to **0.48.1**. The crate lockfile checksums are recorded in that workspace’s `Cargo.lock`. The baseline package is a Rust 2021 workspace with `rust-version = 1.89`.

The hardened successor source is in `program-infrastructure/kammi-v3-custody-v02/`. It adds custody-specific journaling and signing controls around selected operations. Treat those additions as a successor layer, not as features of every V3 deployment.

An earlier read-only deployment audit identified the V02 source as the live daemon on 2026-12-03. On 2026-12-10, loopback listeners were present on ports 4193, 4194, and 4196, but the process-path query for the 4193 listener returned blank. So this guide documents the inspected source designs; it does **not** claim the present 4193 binary has been matched to a specific source revision.

## 4. Kammi V3’s persistent layout

The baseline `kammid` defaults to data root `D:\kammi-v3-data`; the root can be changed through its CLI or environment configuration. The graph wrapper opens two sibling directories:

```text
<data-root>/
├── storage/
│   ├── LOCK
│   ├── records.db
│   ├── records.wal
│   └── records_map.bin
└── graph/
    ├── graph.json
    └── edges.jsonl
```

The files are not interchangeable backups:

* `records.db` contains the packed record extents.
* `records.wal` contains redo operations for record mutations.
* `records_map.bin` is the checkpointed locator-to-extent snapshot.
* `graph.json` is a serialized graph snapshot.
* `edges.jsonl` is the graph mutation log since the last snapshot.
* `LOCK` prevents a second process from opening the same storage directory as an independent writer.

The V02 custody successor adds a `custody/` directory with JSONL journals such as `tx_wal.jsonl`, `consumed_nonces.jsonl`, `consumed_panels.jsonl`, `authorized_panels.jsonl`, `finalized_panels.jsonl`, and `promotion_requests.jsonl`. This is an additional custody lifecycle store, not a replacement for the node store or graph store.

## 5. MenteDB record-store internals

### 5.1 File and record layout

MenteDB 0.48.1’s record file is organized in **512-byte blocks**. Block zero is a file header; blocks after it are contiguous extents. Each extent starts with a 48-byte header containing a magic marker, extent kind, payload length, block count, stable locator, MenteDB memory ID, and CRC fields. A live extent holds one record, padded to whole blocks. A free extent can be reused.

The address exposed to the service is a stable `PageId` locator. It is not a physical byte offset. If a record grows and moves, MenteDB can change the extent while preserving the locator.

The serialized MenteDB record payload is a compact envelope: a format byte, an embedding count, little-endian `f32` embedding values, and serialized JSON for the remaining `MemoryNode`. Kammi V3 constructs these records with an **empty embedding vector**. Its node content is JSON text, so the normal Kammi record path stores node metadata without loading an embedding model or retaining a vector representation.

```rust
let mut mem = MemoryNode::new(
    self.agent_id,
    map_node_kind_to_memory_type(node.kind),
    serde_json::to_string(&node)?,
    Vec::new(), // Kammi node records do not activate an embedding model
);
mem.tags = input.tags;
let page_id = self.storage.store_memory(&mem)?;
```

### 5.2 Locator map, write-ahead log, and recovery

`records_map.bin` snapshots the mapping from stable locators to extents. It is checkpoint-anchored to a token in the WAL. On open, MenteDB loads a usable map snapshot and replays later WAL entries; if the snapshot is missing, corrupt, unanchored, or inconsistent with the record file, it can rebuild the map by scanning the extent chain.

The record WAL is append-only. Each entry carries an LSN, operation type, locator, LZ4-compressed operation bytes, and CRC32. The store logs and syncs mutations before applying their record-file writes and updating the in-memory locator table. This is the record subsystem’s recovery mechanism; it is separate from the graph edge log.

The engine keeps a byte-bounded decoded-record cache. Writes within a process are serialized by the storage state lock; reads can proceed concurrently. Opening a storage directory holds its exclusive `LOCK` for the engine lifetime. These are MenteDB implementation properties, not SQLite transactions.

### 5.3 Deletion and retention nuance

The MenteDB API distinguishes returning an extent to free space from erasing it. Ordinary deletion can leave old bytes in a free extent until reuse. Scrub/erase paths overwrite extents and may also require a scrubbed checkpoint to remove earlier copies from the WAL. Therefore “deleted from the current locator map” does not necessarily mean “all historical bytes were physically erased.”

## 6. MenteDB graph-store internals

### 6.1 In-memory structure

The graph package maintains a compact bidirectional graph:

* `MemoryId → u32` and `u32 → MemoryId` mappings.
* CSR arrays for outgoing edges: row offsets, neighbor indices, and edge metadata.
* CSC arrays for incoming edges.
* A delta-edge list for recent additions and removal markers for pending compaction.

CSR supports forward neighbor walks; CSC supports reverse lookup. Compaction merges deltas into the contiguous arrays. The graph package provides traversal, shortest paths, contradiction discovery, cycle checks, and related graph operations.

### 6.2 Graph files and write path

`graph.json` serializes the graph snapshot. It is written through a temporary file, synced, and renamed into place. `edges.jsonl` stores graph mutations after that snapshot. Each edge log line is JSON; appending an entry calls `sync_data`. Opening the graph loads the snapshot, replays the log, then keeps the log open for further writes. Saving a snapshot truncates the log after the snapshot has been written.

Kammi’s `checkpoint()` calls the storage checkpoint, compacts the graph, then saves the graph snapshot. That sequence is useful for normal close/checkpoint behavior, but it is not a single atomic transaction spanning both directories.

### 6.3 Edge-type adaptation

Kammi’s edge vocabulary is richer than MenteDB’s base edge enum. The wrapper maps some Kammi kinds onto shared MenteDB kinds and preserves the Kammi kind in the edge label. For example, `Produced`, `BlockedBy`, and `PainFor` map to `Caused`; `RelatesTo` and `Mentions` map to `Related`; `VerifiedBy` maps to `Supports`. A label begins with the serialized Kammi kind and may append the rationale after `|`.

This permits a shared graph kernel without losing the application-level label during ordinary graph serialization. It also means consumers should interpret the Kammi label and namespace contract, not infer the original application meaning from the low-level MenteDB enum alone.

## 7. Identity model: several IDs, several jobs

| Identifier | Meaning | Stability / use |
|---|---|---|
| Canonical key, e.g. `research:run:...` | Human/application-facing identity with namespace prefix | Stable logical address used by Library APIs |
| `MemoryId` | MenteDB record identity | Internal durable record identity; graph endpoint |
| `PageId` | MenteDB locator to a record extent | Stable storage locator, not a file offset |
| `graph_id` | Kammi visual identifier stored in `KammiNode` | Used by Phoenix graph projection; not the canonical key |
| `u32` graph index | Position in the current CSR/CSC representation | Internal graph coordinate; do not expose as persistent identity |

Namespaces are `research`, `agent`, `phoenix`, and `custody`. `canonical_node_key` validates IDs and adds or checks the namespace prefix. Node kinds include `Experiment`, `Artifact`, `Receipt`, `PainSignal`, `Note`, `Grant`, and related research entities.

The durable `KammiNode` contains the canonical key, visual graph ID, namespace and kind, title and summary, tags, a `content_sha256`, optional `evidence_sha256`, authority status, source URI, metadata JSON, active/supersession fields, and timestamps.

The `content_sha256` in the baseline wrapper is computed from a formatted subset (key, title, summary, evidence hash, and metadata JSON). It is not a digest of every serialized node field. `evidence_sha256` is a separately validated 64-hex digest binding supplied evidence. Neither field alone establishes that a claim is true or that the caller may access the referenced source.

## 8. Namespace, role, and authority design

The baseline model has four principal roles:

* **Reader:** query-only.
* **Worker:** may create proposed research and agent records, links, and pain signals.
* **Reviewer:** may write review-oriented receipt/note records within its allowed namespaces.
* **Custody:** may write the custody namespace and perform authority promotion.

The Phoenix namespace is a read-only workspace projection for ordinary roles. Custody has broader access. Ordinary upserts default to `proposed`; only custody may elevate records to `verified` or `governing`, and elevated records require a valid evidence hash. A `VerifiedBy` relationship targets an active Receipt or Grant with a bound evidence hash. Contradiction and supersession edges do not themselves promote authority.

The daemon source sets the default role to Worker and enables required authentication when tokens are configured or `--require-auth` is supplied. Thus the baseline source can run in a no-token, no-required-auth configuration where requests receive the default Worker role. Whether this applies to a deployed daemon depends on its actual launch configuration; loopback binding alone is not an authorization decision.

The V02 custody successor adds owner-signed promotion and scoring controls, replay prevention, artifact-path race checks, and an append-only transaction intent/commit journal for selected custody operations. Those controls are version-specific. They should not be inferred from a baseline V3 endpoint unless its executable and configuration are pinned.

## 9. KammiGraphStore: how the layers are joined

On startup, `KammiGraphStore::open` opens the record and graph directories. It walks the MenteDB record map, loads each record, parses the `MemoryNode.content` JSON as a `KammiNode`, and rebuilds two in-memory maps:

```text
canonical key → (MemoryId, PageId, KammiNode)
MemoryId      → canonical key
```

It also ensures the graph has the stored node IDs, tracks the next visual ID, and removes graph nodes that have no corresponding node record. The in-memory key index is rebuilt; it is not a third durable database.

For a new node, the wrapper serializes the `KammiNode` into the MenteDB record, writes that record, adds its `MemoryId` to the graph, then updates the in-memory maps. Updating an existing node rewrites the MenteDB record at its stable `PageId` locator and refreshes the index entry.

`search_nodes` is a filtered scan over the in-memory node map. It checks active status, namespace, kind, tags, and substring matches in key/title/summary, then sorts by update time. The V3 base package does not wire in FTS5 or a vector index. Graph traversal is provided by the CSR/CSC graph; lexical Library retrieval is handled by a separate component.

## 10. Relationship and supersession path

`link_nodes_as` resolves both canonical keys to MenteDB IDs, checks namespace and role rules, maps the edge kind, creates a `MemoryEdge`, and calls `GraphManager::add_relationship`. It returns a `KammiEdge` response object. In the inspected baseline, the persisted relationship is in the MenteDB graph snapshot/log; the wrapper does not separately write a serialized `KammiEdge` node into the record store.

There is a source-level documentation mismatch: the `KammiEdge` type comment says the edge record is persisted in MenteDB storage and mirrored in CSR/CSC, while the inspected `link_nodes_as` path writes the MenteDB graph edge and returns the `KammiEdge`; it does not call `StorageEngine::store_memory` for that edge. The actual edge label keeps the Kammi kind and rationale in the graph edge.

Supersession updates also have multiple steps: the wrapper records a `Supersedes` graph relationship, then updates the old node’s `active` and `superseded_by` fields in the record store. This is not one cross-store SQLite transaction, nor one MenteDB transaction across record and graph files.

## 11. Crash consistency and design caveats

The code has valuable local recovery mechanisms, but their scopes should remain explicit:

1. **Record store:** WAL-backed redo plus a checkpointed locator map.
2. **Graph store:** append-only edge log plus an atomic graph snapshot.
3. **Kammi wrapper:** rebuilds node maps at startup and reconciles graph node membership against the record store.
4. **V02 custody layer:** separate intent/commit journaling and replay-prevention logs for selected authority-sensitive operations.

These mechanisms do not automatically amount to a universal transaction over record data, edges, Phoenix projections, Link indexing, and custody state. In particular, the baseline graph manager mutates its in-memory graph and then attempts to append the graph log; its `log_record` helper logs append errors instead of returning them through `add_relationship`. That is a durability-reporting seam worth reviewing before relying on a successful API response as proof that an edge reached stable storage.

The startup reconciliation visible in the baseline removes graph nodes absent from storage. It does not by itself prove every multi-step semantic mutation was committed as a unit. The README wording that all interrupted mutations recover to a “100% consistent” state is broader than the specific reconciliation steps inspected here.

For a complete backup, preserve the relevant record store, graph snapshot/log, and—when using the hardened custody successor—the custody journals as a coherent set. A copy of `storage/` alone cannot preserve graph relationships or custody replay state. No claim of a coordinated live backup is made by this guide.

## 12. Phoenix and Kammi Link read path

In the inspected app configuration, Phoenix’s Library panel calls Kammi Link on loopback port **4196**. Kammi Link calls the V3 server on **4193** and maintains a separate SQLite database named `live_library.sqlite` with WAL and FTS5 for lexical artifact search, freshness tracking, and reconciliation. A separate V3 Reader Gateway on **4194** provides a research-namespace read path. These are three service routes; only 4193 is the canonical MenteDB graph service.

The panel builds a bounded view from search results, pain-signal queries, and a small number of lineage traces. Phoenix then creates a local graph snapshot for display. Node colors or status labels are display cues, not independent verification. A 28-node UI graph is a filtered result, not a census of the V3 graph.

Kammi Link’s SQLite index is derived and refreshable. It improves discovery but does not replace V3’s role/namespace checks or become a source of authority. Phoenix’s own workspace database is separately owned local application state.

## 13. What the design is good at—and what it does not claim

**Established by the inspected design:** compact record extents; stable record locators; WAL recovery; a bidirectional CSR/CSC graph with a mutation log; explicit namespaced keys; role checks; evidence-hash binding; proposed/verified/governing state separation; and a bounded read-only Phoenix projection path.

**Not established by this source review:** a single ACID transaction across node and edge stores; full semantic verification from a hash; FTS/vector retrieval inside canonical V3; an exact current deployment binary identity for the 4193 process; or a synchronized backup procedure spanning all V3 and custody files.

## 14. Source map for engineers

| Responsibility | Source |
|---|---|
| V3 dependency pins and build identity | `program-infrastructure/kammi-v3/Cargo.toml`, `Cargo.lock` |
| Daemon defaults, bind and auth wiring | `program-infrastructure/kammi-v3/crates/kammid/src/main.rs` |
| Kammi node, edge, role and authority types | `program-infrastructure/kammi-v3/crates/kammi-v3-core/src/lib.rs` |
| Storage/graph composition, indexing, writes and queries | `program-infrastructure/kammi-v3/crates/kammi-v3-graph/src/lib.rs` |
| MenteDB 0.48.1 record format and WAL | Rust crates.io sources for `mentedb-storage` |
| MenteDB 0.48.1 CSR/CSC, snapshot and edge log | Rust crates.io sources for `mentedb-graph` |
| V02 custody journal and signed controls | `program-infrastructure/kammi-v3-custody-v02/crates/kammi-v3-graph/src/custody.rs` and `src/lib.rs` |
| Phoenix app Library route and filtered graph projection | `experiments/phoenix-library-native-architecture-audit-20261203/04-KAMMI-V3-LIBRARY-DESIGN.md` |
| Kammi Link SQLite/FTS5 index design | `program-infrastructure/kammi-live-library-v01/README.md` |

The third-party MenteDB source inspected was version 0.48.1 in the local Cargo registry. Its exact integrity identity is the checksum in the V3 `Cargo.lock`; do not treat a similarly named crate release or a later version as source-identical.

## 15. Practical reading order

1. Read `kammid/src/main.rs` to see the daemon boundary, loopback binding, role-token setup, and data-root selection.
2. Read `kammi-v3-core/src/lib.rs` for the data model, namespaces, authority states, and role capability rules.
3. Read `kammi-v3-graph/src/lib.rs` for how Kammi nodes and edges are mapped onto MenteDB.
4. Read the pinned `mentedb-storage` record, WAL, map, and engine modules for the physical record store.
5. Read the pinned `mentedb-graph` CSR, manager, and traversal modules for graph persistence and computation.
6. Read the Kammi Link and Phoenix bridge sources separately; they are clients/projections, not the canonical V3 database.

**Design summary:** Kammi V3 uses MenteDB as a lightweight, local record-plus-graph substrate; namespaced Kammi records and authority rules are the application layer. Phoenix and Kammi Link add read and discovery surfaces around it, each with separate state. Keeping those ownership and transaction boundaries visible is the key to understanding the system.
