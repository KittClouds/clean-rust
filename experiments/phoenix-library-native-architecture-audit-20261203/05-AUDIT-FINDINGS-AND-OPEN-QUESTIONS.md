# Audit Findings, Limits, and Handoff Actions

## Findings that are directly supported

1. **Correct app identified.** Two Phoenix shell processes were running. This audit used the Library-integrated R03 executable in the screenshot, not the separate source-authority R2 shell. The R03 staged hash matches its `release-stage.json` hash. Its declared source commit is `d15fecef...`; the clean checkout is now `5d16cb...` and has eight later file changes, including the Library provider. The graph/compiler and producer sources audited here are unchanged from the staged commit. The later checkout includes a 256 KiB graph-fetch response limit; the running R03 build still uses the 24 KiB client default.
2. **Graph compiler is downstream projection.** It reads verified packed graph pages and a review catalog, then emits scene nodes/edges and a receipt. V3 adds a visual contract wrapper around V2; the compiler does not run GLiNER or infer the document’s semantics.
3. **Analysis is an external supervised process.** The active app hands an exact document-bound request to the bridge. The bridge source tree is clean at the reviewed commit, and the deployed bridge file hash matches the recorded producer identity in the existing source-authority note. No fresh model inference was run.
4. **Alex and Dynamic NER are separate roles.** Alex recognizes existing registry surfaces and preserves ambiguity; configured NER runs with no Alex lexicon/surface hits. The app later uses Alex for registry name recovery and speaker attribution.
5. **There are two chunk units.** Stored structural chunks are sentence-aligned byte-range windows with nominal 500/100 source-byte target/overlap. GLiNER’s inference windows are chapter-bounded 384-word windows with 64-word overlap. They must not be counted as one object.
6. **Phoenix, Kammi Link and Kammi V3 have separate stores.** The Phoenix conversation SQLite, scene graph artifacts, Kammi Link Library search index, optional hybrid generation, and V3 graph data have distinct owners and roles.
7. **The screenshot graph is a filtered sample.** The UI code requests bounded V3 records and pain signals, traces a few nodes, filters custody namespace entries and builds a fresh local visual snapshot. The screenshot’s 28 nodes/1 edge are not a V3 full-store census. The live doctor’s 2,973 nodes/3,089 edges at 2026-12-03 16:42 UTC are not the count of visible Phoenix scene nodes.

## Risks and places to sharpen the architecture

### 1. Make graph scope explicit in the Library panel

A compact “filtered research preview” label and visible query limits/lineage depth would help prevent users from reading its node/edge count as the full Library topology. The panel’s full-store count can come from the doctor/graph stats route; its visible query sample should retain its own count label.

### 2. Keep staged and checkout behavior distinct

The staged executable predates a later Library-provider change that gives graph fetches a 256 KiB response budget instead of the 24 KiB default. The current screenshot shows a successful 28-node local projection, but it does not establish behavior for larger responses. When staging a later build, verify the graph request and parse path against its actual response size; do not describe the checkout change as already present in R03.

### 3. Keep the two chunking units explicit

Receipts and UI labels should call out structural `source_bytes` versus model `words`. The structural `ChunkerConfig` names `chunk_size` and `overlap` generically even though the implementation accumulates sentence byte spans. Add the units to metrics or typed config names when this area is next changed; do not silently change the existing cut behavior as part of documentation.

### 4. Preserve model and registry provenance separately

NER mention recall, registry-name binding, canonical entity resolution, and review acceptance are different stages. Surface metrics should not collapse them into one “entity accuracy” number. Keep ambiguous Alex matches visible as ambiguity, and distinguish a model mention candidate from a registered canonical identity.

### 5. Treat integrity as distinct from interpretation

The exact source hash and graph page hashes show that bytes match their declared bindings. They do not prove that a mention, edge, or claim interpretation is semantically right. Accepted/verified/governing status still needs the relevant authority contract and review evidence.

## What the engineer can use now

- The stage map and repository files in `01-GRAPH-COMPILER-AND-PIPELINE.md` give concrete handoff entry points: `scene_rebuild.rs`, `analysis.rs`, `scene_authority_v2.rs`, the V2 graph-generation crate, `phoenix-scene-compiler`, and scene publisher.
- Use `02-ALEX-DYNAMIC-NER-AND-CHUNKING.md` to keep deterministic name binding and learned extraction separate, and to ensure latency/coverage reports identify their actual stage.
- Use `03-BACKENDS-DATABASES-AND-STORAGE.md` and `04-KAMMI-V3-LIBRARY-DESIGN.md` when touching persistence or the Library panel. Keep the workspace SQLite out of V3, and keep the app’s 4196 read route separate from the local Worker registration route.
- Before changing the R03 runtime, compare against the staged release hash and package source commit. Do not infer release provenance from the later checkout HEAD alone.

## What I did not establish

- No test, benchmark, rebuild, live graph mutation, or model inference was run.
- No semantic accuracy or independent model qualification is claimed.
- The external model bridge was not rebuilt from source in this audit; file hash and source commit were verified independently, not by reproducible-build comparison.
- The V3 graph store was not opened directly and no graph contents were dumped. Counts came from the read-only local Library doctor response.
- The 4194 gateway is live, but is not the endpoint selected by Phoenix’s default client. Its presence does not imply the Phoenix panel uses it.
- The app’s SQLite contents, Library credentials, source documents and model weights were not inspected.
- Registration of this handoff is metadata-only, proposed research evidence; it is not independent verification, architecture approval, custody action or production change.

## Disposition

**Audit complete for source/runtime architecture handoff.** Keep both Phoenix apps and all backend processes untouched. Use the artifacts in this packet as a source map and ownership guide; any implementation change, performance claim, or authority change needs its own scoped work and evidence.
