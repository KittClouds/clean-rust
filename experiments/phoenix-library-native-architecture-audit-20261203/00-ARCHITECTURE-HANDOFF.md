# Phoenix Native Library-Integrated App — Architecture Handoff Audit

**Date:** 2026-12-03  
**Scope:** Read-only source/runtime audit of the Library-integrated Phoenix Native desktop app shown by the owner.  
**Review status:** Source-backed engineering handoff; no source code, workspace data, graph data, credentials, or running services were changed.

## Executive summary

The screenshot corresponds to the running `phoenix-library-shell-integrated-20261203-r03` app, PID 19408, using workspace `C:\phoenix-data\phoenix-library-shell-integrated-20261203-r03\workspace-v1.json`. Its staged executable SHA-256 is `55652898c9e33ac8365bfbe8976ac5d87a739e2ee6dc1fd54c537261567f6a70`. The release-stage receipt binds it to Phoenix source commit `d15fecef36341866f75f70b76340ec0c68391741`. The clean source checkout is now at `5d16cb29b64428ed6534463deeace2426c3bb335`. Eight files differ from the staged source: three shell/Library-provider files and five Reader files. The graph compiler, producer, app-core analysis, and storage modules audited here are unchanged between the staged commit and checkout; the Library provider is not. In particular, the later checkout adds a 256 KiB graph-fetch response limit, while the selected staged executable retains the MCP client's 24 KiB default. Do not attribute that later fix to the running app. The configured analysis bridge is a separate executable with SHA-256 `FCEB6D60528403E05CD3A0F9EC7E3EF65CD6138AC0A7772CE803F011A091C154`; its source checkout is clean at `b50d3c78e145d6e8b6cd1c4e848ea4f3bd3c4d8a`.

This is two related but separate graph experiences:

- **Phoenix document graph:** the app’s source-bound scene pipeline; the live runtime log reports generation 4, 6,375 nodes, 8,554 edges, 86 entities, and a full scene. The compiler produces a renderable scene from a verified packed graph generation.
- **Kammi Library research graph:** a read-only, question/search-backed sample assembled by the Library panel. The supplied screenshot shows 12 V3 research records plus 16 pain signals (28 displayed nodes) and one displayed relationship edge. This is a bounded UI projection, not the whole Library graph.

The local V3 Library doctor reported 2,973 total nodes (2,969 active), 3,089 edges, revision 3,624, and 157 pain signals at 2026-12-03 16:42 UTC. These live counts can change; do not compare the whole-store census directly with the 28-node panel sample.

## Main architecture finding

The graph compiler is a projection boundary, not the component that discovers all semantics. The production path is: exact workspace document lease → external analysis worker (structural segmentation, dynamic NER, NLI candidate adjudication) → validated analysis/structural contracts → native structural, entity, and story/semantic graph generations → read-only mmap verification → scene compiler plus review catalog → scene archive and product index → renderer/GPU residency. `compile_graph_generation_v3` wraps the established V2 projection with a typed visual contract and receipt; it does not create a second graph model or re-chunk the source.

Alex is `phoenix-alex`, a deterministic lexicon over names already in the registry. It performs exact normalized surface matching and can return ambiguity; it is not the GLiNER model and does not invent new canonical identities. In the configured dynamic-NER route, the worker passes no Alex lexicon or precomputed surface hits into the model engine. Alex is used later by the app’s native authority stage to recover known registry-name mentions and quote-speaker evidence.

## Storage and authority boundary

The app uses several stores with different jobs: workspace/document files and revisions; immutable packed `.pgg2` graph generations; `.psa` scene archives and `.pspi` product indexes; a workspace-local SQLite/WAL Kammi conversation/tool-receipt store; the Kammi Link local Library/search index; and the separate Kammi V3 graph store. The Phoenix SQLite file is not the Library graph database. The V3 research graph returned to the app is read-only. Artifact registrations made for this handoff are metadata-only proposed research evidence and do not certify or promote this architecture.

## Documents in this packet

- `01-GRAPH-COMPILER-AND-PIPELINE.md` — component roles, data path, validation and scene publication.
- `02-ALEX-DYNAMIC-NER-AND-CHUNKING.md` — Alex, Dynamic NER, model windowing, and the separate structural chunker.
- `03-BACKENDS-DATABASES-AND-STORAGE.md` — live backend routes, workspace stores, graph files, SQLite and ownership.
- `04-KAMMI-V3-LIBRARY-DESIGN.md` — the Library graph, Kammi Link, read-only routes, local worker write boundary and version status.
- `05-AUDIT-FINDINGS-AND-OPEN-QUESTIONS.md` — verified observations, bounded risks and handoff actions.
- `RUNTIME-READONLY-EVIDENCE.json` — selected process, release, graph and Library runtime facts.
- `ARCHITECTURE-SOURCE-MANIFEST.json` — source identities, file hashes, and line anchors.

## Audit method and limits

I matched the screenshot to the running process and release-stage identity; inspected source contracts and selected implementation paths; checked listening loopback ports and Library doctor metadata; verified the staged shell and bridge executable hashes; confirmed the clean app and bridge source checkouts; and recorded per-file hashes/status for the selected infrastructure sources. I did not inspect message contents in the live SQLite database, read any token or credential, open the V3 data directory, run a graph rebuild, run tests or benchmarks, or compare the other Phoenix app’s behavior. The screenshot is treated as user-supplied evidence of that panel state. Historical qualification receipts explain design lineage; they are not a fresh qualification of this runtime.
