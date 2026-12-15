# Phoenix Native Backends, Databases, and Storage Boundaries

## A. The Library-integrated app selected for this review

The screenshot maps to PID 19408, executable `C:\phoenix-bin\phoenix-library-shell-integrated-20261203-r03\phoenix-shell.exe`, workspace `C:\phoenix-data\phoenix-library-shell-integrated-20261203-r03\workspace-v1.json`. A second, distinct Phoenix shell was running from `C:\phoenix-bin\phoenix-source-authority-r2-20261119\phoenix-shell.exe`; it is outside this audit. The selected process is the library-integrated R03 build.

The selected workspace contains these independently named durable areas: `documents-v1`, `document-revisions-v1`, `analysis-authority-v1`, `graph-authority-v2`, `scene-publications-v1`, `atlas-run-authority-v1`, `memory-authority-v3`, `memory-runtime-v1`, and reader/TTS storage. These paths separate mutable user workspace data from version-bound analysis, graph authority, rendered scenes, run receipts, and memory output.

## B. Phoenix workspace and document persistence

- `workspace-v1.json` is the local workspace manifest/configuration surface.
- Native document content is leased by stable entry identity and revision; analysis and graph outputs bind to those document coordinates and exact content hashes.
- The `documents-v1` and `document-revisions-v1` areas hold native document/revision artifacts rather than putting the full semantic scene in the chat database.
- `entity-registry-v1.json` is a separate versioned entity registry; analysis requests bind the registry revision that was read and the next revision targeted by NER publication.
- Generation outputs are content/cohort/authority-bound. The `.pgg2` graph generations are distinct from `.psa` scene archives and `.pspi` renderer product indexes.

The release and runtime directories were inspected by names/metadata only. I did not read user document text or workspace message contents.

## C. Phoenix Native’s local SQLite Kammi store

The workspace sibling `workspace-v1.kammi-v2.sqlite` is the Phoenix app’s local Kammi conversation/session store, not Kammi V3’s Library graph. The implementation enables SQLite WAL, foreign keys, a 5-second busy timeout, and FTS5 search. Its schema includes `settings_kv`, `vault_policies`, `threads`, `messages`, `messages_fts`, `mcp_tool_receipts`, `typed_proposals`, `memory_facts`, and `memory_edges` (`crates/phoenix-kammi-store/src/lib.rs:950-1045`).

`mcp_tool_receipts` persists tool name, argument JSON and its digest, result digest, allow/error state and latency; it does not have a result-content column. Conversation messages are persisted separately in `messages`. The UI store opens this database beside the workspace manifest, and uses WAL-backed snapshots for thread state (`apps/phoenix-shell-proof/src/shell/kammi/store.rs:26-52, 110-130`).

## D. Kammi Link and Library search backend

The staged app’s MCP client defaults to `http://127.0.0.1:4196/mcp/v1`, server ID `kammi-link-local`, a local token file path, 10-second timeout and 24 KiB maximum result (`crates/phoenix-mcp-client/src/lib.rs:19-28, 60-92`). It rejects cleartext non-loopback HTTP, uses bearer authentication, and applies a client-side allowlist for autonomous model tool calls (`lib.rs:94-115, 178-223`). The credential value/path was not opened or copied. A later, clean source checkout adds an action-specific 256 KiB limit for the structured research-graph fetch only; the selected staged R03 executable predates that change. Treat the larger limit as an available source change, not live runtime behavior.

The app’s Library UI calls `library_search`, `library_find_pain_signals`, `library_trace_lineage`, and `library_read_artifact` through that client (`apps/phoenix-shell-proof/src/shell/kammi/provider/lab.rs:10-80, 190-290`). The graph view fetches a bounded list of V3 research results and pain signals and traces lineage for at most the first six selected V3 nodes. It then builds its own client-side `graph_model::GraphSnapshot`, filters out `custody:` keys, and lays those records out for display (`research_graph.rs:68-78, 141-239`). This is why the screenshot’s 28 nodes / one edge is a view sample, not the underlying graph’s full census.

The live Kammi Link Library maintains its own `live_library.sqlite` WAL/FTS5 lexical catalog and freshness/queue state. It incrementally indexes allowed files and watches V3 registration revisions; optional hybrid search is served from a separate generation store. These are discovery/indexing layers. Indexing makes evidence findable; it does not grant research authority (`program-infrastructure/kammi-live-library-v01/README.md`).

At inspection, loopback listeners were present: 4193 `kammid`, 4194 `kammi-v3-reader-gateway`, and 4196 the live Kammi Link gateway. The selected Phoenix client points to 4196. The 4194 reader gateway is a separate route and is not the app’s configured endpoint.

## E. Kammi V3 graph store

The live V3 `kammid` owns the V3 data directory and its graph/storage lock. Its graph-store source opens separate storage and graph areas and reconciles graph/index state on restart. The local Library doctor returned `D:\kammi-v3-data`, revision 3,624, 2,973 nodes (2,969 active), 3,089 edges and 157 pain signals at 2026-12-03 16:42 UTC. Those are a point-in-time store census, not the filtered Phoenix panel sample.

The Library’s graph records, authority namespaces, edges and content-addressed artifact metadata belong to V3. The Phoenix workspace SQLite and graph files do not become V3 records merely because they are shown in a Phoenix UI.

## Ownership map

| Store | Owner | What it contains | Is it the Library graph? |
|---|---|---|---|
| `workspace-v1.json` + document/revision folders | Phoenix workspace | Notes, revisions, workspace config | No |
| `.pgg2`, `.psa`, `.pspi` | Phoenix producers/publisher | Typed graph authority, scene archive, renderer index | No |
| `workspace-v1.kammi-v2.sqlite` | Phoenix Native Kammi UI | Chats, settings, local tool receipts, proposals, memory rows | No |
| `live_library.sqlite` | Kammi Link Library index | Allowed artifact search/freshness/queue and FTS index | No; discovery side index |
| V3 `storage` + `graph` under data root | `kammid` / Kammi V3 | Namespace graph, records, edges and authority metadata | Yes |
| Hybrid generation store | Kammi Link hybrid runtime | Versioned retrieval projection | No; derived search index |

No database rows or Library source payloads were modified or dumped for this audit.
