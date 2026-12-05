# Kammi V3 Library Design and Phoenix Read Path

## Component map

```mermaid
flowchart LR
  P[Phoenix Native Library panel] -->|read-only MCP client\n127.0.0.1:4196| KL[Kammi Link live gateway]
  KL -->|Library tools / graph reads| K3[kammid / Kammi V3\n127.0.0.1:4193]
  KL --> IDX[live_library.sqlite\nFTS5 + freshness queue]
  KL --> HYB[optional hybrid generation store]
  R[separate V3 Reader Gateway\n127.0.0.1:4194] -->|research namespace read allowlist| K3
  W[Local Worker CLI] -->|research read/write only| K3
  K3 --> DB[MenteDB storage + graph\nexclusive data-directory lock]
```

The Phoenix pane’s “KAMMI LAB LIBRARY (READ-ONLY)” is a client surface. It is not a database embedded in Phoenix and does not directly mount V3 files.

## Kammi V3 graph server

The deployed server is `kammid` on loopback port 4193. Its V2 custody-store source describes a single-owner graph process over separate MenteDB storage and graph directories, protected by an exclusive data-directory lock. On open, it rebuilds the in-memory key index from storage and reconciles orphan graph nodes. The graph store carries typed namespaces, records and edges; role/namespace checks guard operations, while custody/authority transitions use stricter signing and grant controls (`program-infrastructure/kammi-v3-custody-v02/crates/kammid/src/main.rs`; `kammi-v3-graph/src/lib.rs:169-280`).

V3 research registrations use `research:` keys and typed lineage such as `produced`, `derived_from`, `part_of`, `contradicts` and `supersedes`. Artifact records can be content-addressed by SHA-256 while storing metadata only. A graph edge or artifact hash is provenance/lineage; it is not automatically a scientific verification or custody authority grant.

The Library doctor answered `status=ready`, with `research:read` and `research:write`, `proposed_research_only`, and an inferred-name attribution basis. Its point-in-time graph census was 2,973 total nodes, 2,969 active nodes, 3,089 edges, revision 3,624 and 157 pain signals at 2026-12-03 16:42 UTC. This was the least-privileged local doctor/read path; no credential bytes were inspected.

## Kammi Link 4196: the Phoenix panel’s route

The app’s default MCP endpoint is 4196. The process currently listening there was `kammi-link-gateway-live-*`; the app’s code calls it using the `phoenix_native` client identity and a locally stored bearer token (path only in source, value not opened). The staged R03 MCP client caps results at 24 KiB, has a bounded timeout, rejects cleartext remote HTTP, computes result digests, and restricts autonomous calls to named read-only tools (`crates/phoenix-mcp-client/src/lib.rs:19-28, 60-115, 154-223`). A later checkout adds a 256 KiB cap only for research-graph fetches; that change is not in the selected executable.

The Library panel’s graph query is a composition, not a dump of V3’s entire graph:

1. `library_search` with `source=v3` requests a bounded V3 research-record list.
2. `library_find_pain_signals` requests a separately bounded pain list.
3. The UI calls `library_trace_lineage` for at most six selected V3 nodes.
4. Phoenix constructs a local visual snapshot and explicitly rejects `custody:` records (`apps/phoenix-shell-proof/src/shell/kammi/provider/lab.rs:208-287`; `research_graph.rs:68-78, 141-239`).

The UI’s node colors use authority-status strings as display cues. They do not validate authority. The graph panel is a visualization of filtered query results; it is not an authority oracle.

Kammi Link also maintains its own live artifact catalog/search index in `live_library.sqlite` (SQLite WAL + FTS5) and can serve an optional hybrid retrieval projection. The live-index README describes a two-second debounce, bounded reconcile and V3 revision polling. This catalog improves findability and refresh; it does not replace V3’s namespace/role checks or establish that a discovered artifact supports a claim (`program-infrastructure/kammi-live-library-v01/README.md`).

## Separate 4194 Reader Gateway

A `kammi-v3-reader-gateway` process was independently observed listening on 4194. Its package is a read-only MCP adapter that forces graph queries to the `research` namespace, projects limited metadata, and exposes a fixed tool allowlist. It is separate from the Phoenix app’s configured endpoint 4196. Optional artifact bytes require a separate V1 reader identity and explicit vault list; this is not how the app’s default Library panel route is configured (`program-infrastructure/kammi-v3-reader-gateway/README.md`).

## Worker route and version status

The local `kammi.exe library doctor` route is currently available to this session. It returned authenticated Worker role and `research:read`/`research:write` scopes with proposed-research-only authority. This is the narrow registration route used for the architecture packet. It is not a Custody credential and cannot write `custody:` or `phoenix:` records.

The `kammi-v3-custody-v03` package README describes the full V03 daemon as a successor candidate that is **not deployed**; V02 remains the live `kammid` daemon. That statement is compatible with the local V03-named CLI/managed Worker route being available: one is a candidate server build, the other is the local agent write client. Do not describe this audit’s artifact registration as a V03 server cutover.

## Architecture implications

- Keep V3’s canonical research graph distinct from Kammi Link’s derived search index and Phoenix’s own scene graph.
- Preserve exact source/artifact hashes and typed lineage, while stating whether records are proposed, verified, or custody-authorized.
- Do not use a UI color, graph adjacency, recency or successful artifact read as evidence of scientific truth.
- Phoenix’s currently configured 4196 client is read-only. Worker registration for this audit uses a separate explicit local route with research-only scope.
- The registration stores metadata only. These architecture documents are proposed research artifacts, not an authority promotion.
