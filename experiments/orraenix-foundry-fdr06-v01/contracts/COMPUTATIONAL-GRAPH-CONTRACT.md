# ORRÆNIX · THE FOUNDRY — FDR-06 Computational Graph Contract

**Campaign:** `orraenix-foundry-fdr06-v01`  
**Contract Status:** Proposed engineering specification (`authority: proposed`, `Qualification: HOLD`)  
**Workspace:** `C:\code land\clean-rust\experiments\orraenix-foundry-fdr06-v01`  
**Predecessors:** FDR-02 (`orraenix-foundry-fdr02-v01`), FDR-03 (`orraenix-foundry-fdr03-v01`), Frozen Pharos Reality (`pharos-reality` in `C:\mafp`)

---

## 1. Architectural Separation (Shared Infrastructure vs Graph Vocabulary)

FDR-06 adopts **Strategy 3 (Domain-Separated Computational Projection)**:
1. Frozen `pharos-reality` (`C:\mafp`) and its document semantics (`NodeKind::Document`, `EdgeKind::Manifests`, etc.) remain completely untouched (`blake3 = "=1.8.9"` preserved across both worlds without cross-contamination).
2. `foundry-resolution` and `foundry-graph` implement a dedicated **Computational Projection** reusing Pharos's architectural invariants:
   - Deterministic bidirectional CSR adjacency + scratch-reused BFS (`GraphScratch`),
   - Hard bounded traversals (`max_hops` clamped to `[1, 16]`, `max_visited` clamped to `[8, 4096]`),
   - Explicit completeness dispositions (`Complete | CompleteEmpty | BudgetTruncated`),
   - Cryptographic generation seals (`blake3` over environment digest, sorted nodes, and CSR forward edges) & `EnvironmentSnapshot` / `ComputeEnvironmentKey` discipline,
   - Witness-grounded evidence resolution (`EdgeWitness` -> exact FDR-02 byte span readback),
   - Fail-closed live ACL revalidation via FDR-02 `CatalogStore::read_span`.

---

## 2. Explicit Resolution of Architectural Gaps 1–4

| Gap | Defect Identified Before FDR-06 | Implemented FDR-06 Solution | Crate / Module |
|---|---|---|---|
| **Gap 1 · Edge Witness Binding** | Pharos edges alone did not separate repeated calls to the same callee inside one function body. | Every `CodeEdge` carries `witness_id: u32` indexing `EdgeWitness { witness_id, worktree_id, file_path, content_blake3, start_byte, end_byte, reference_ord, reason }` + 16B binary `EdgeWitnessBin`. Both calls in `f() { foo(); foo(); }` stay distinct edges with unique witnesses and byte spans. | `foundry-graph/src/adjacency.rs` |
| **Gap 2 · Two-Level Identity** | External stable IDs (`String` hashes) are expensive in BFS hot loops; dense `u32` IDs are unstable across generations. | External `StableSymbolId` (`sym:<20-hex-blake3>`) is derived deterministically from `(worktree_id, env_digest, module_path, qualified_name, kind, signature)`. Internally, each sealed generation assigns dense contiguous `0..N` `u32` CSR indices and exposes `by_stable` / `by_qualified` lookup maps. | `foundry-resolution/src/environment.rs`, `foundry-graph/src/adjacency.rs` |
| **Gap 3 · Computational Environment Key** | Identical bytes (`#[cfg(feature = "cuda")]`, OS target, Rust edition, feature flags) produce different compiled semantics across builds. | `ComputeEnvironmentKey { target_triple, target_os, target_arch, features, rust_edition, python_version }` hashes into `env_digest`, embedded in `StableSymbolId`, sealed in `GraphPackHeader.env_digest`, and enforced by `ComputationalGraph::compare_with` (rejecting mismatched environments). | `foundry-resolution/src/environment.rs`, `foundry-graph/src/projection.rs` |
| **Gap 4 · Packed Mmap Sidecar (`FDR06GRP`)** | Storing millions of code call edges inside ORRÆA SQLite `memory_relation`/`dependency_edge` tables would bloat governed memory stores. | High-volume adjacency lives in an immutable 16-byte-aligned memory-mapped binary pack (`FDR06GRP`, 200B `GraphPackHeader`, `12`B `CodeEdge`, `40`B `CompactNodeBin`, `16`B `EdgeWitnessBin`). Governed ORRÆA storage holds only generation metadata and watermark pointers. | `foundry-graph/src/adjacency.rs` |

---

## 3. Compact On-Disk Binary Layout (`FDR06GRP` v1)

Compile-time assertions verify exact C-ABI sizes (`foundry-graph/src/adjacency.rs`):
- `GraphPackHeader`: `200` bytes (`magic = "FDR06GRP"`, `format_version = 1`, `generation_id`, `seal [u8; 32]`, `env_digest [u8; 32]`, counts + 16-byte-aligned section offsets).
- `CodeEdge`: `12` bytes (`target: u32`, `witness_id: u32`, `kind: u16`, `resolution: u8` (`EdgeCertainty`), `flags: u8`).
- `EdgeWitnessBin`: `16` bytes (`worktree_id_str: u32`, `file_path_str: u32`, `start_byte: u32`, `end_byte: u32`).
- `CompactNodeBin`: `40` bytes (`stable_id_str`, `name_str`, `qualified_name_str`, `file_path_str`, `worktree_id_str`, `repo_name_str`, `signature_str`, `start_byte`, `end_byte`, `kind`, `flags`).
- Reverse CSR adjacency: `incoming_offsets: Vec<u32>`, `incoming_edge_ids: Vec<u32>`, `edge_sources: Vec<u32>`.

---

## 4. Progressive Resolution Pipeline & Certainty Honesty

`resolve_workspace_graph` enforces a strict partial order in `EdgeCertainty`:
1. `StructurallyResolved` (`kind: Calls / References / Contains / Implements / Imports`): AST containment, inferred receiver type + method match, MRO superclass match, exact qualified path or `use`/`import` alias, intra-file scope, intra-package narrowed unique match, or CLI subcommand dispatch backed by verified `BuildProvenanceMap`.
2. `SyntaxObserved` (`Launches`, `AccessesStore`, `ExternalDep`): Direct AST observations (`subprocess.run`, SQLite `CREATE TABLE`/`SELECT ... FROM`, external crate import) whose source range is known cleanly.
3. `Candidate` (`MayCall`): Ambiguous trait dispatch or multi-target candidates (`<= 6`) — OR unverified executable-to-CLI dispatch lacking `BuildProvenanceMap`. **Conservative traversals (`include_candidates = false`) NEVER promote or traverse `Candidate` edges.**
4. `Unresolved` (`UnresolvedRef`): Explicit preservation of missing targets without fabrication.

---

## 5. Supported 14 Computational Graph Operations (`foundry-graph/src/projection.rs`)

All queries enforce fail-closed live ACL revalidation (`CatalogStore::read_span`) per node, explicit generation identity, and bounded budgets:
1. `definition(name_or_qualified, actor, catalog)`
2. `implementations(trait_or_type, actor, catalog)`
3. `callers(target, ...)` (via `traverse(..., incoming: true, &[Calls])`)
4. `callees(source, ...)` (via `traverse(..., incoming: false, &[Calls])`)
5. `references(target, ...)`
6. `dependencies(source, ...)`
7. `dependents(target, ...)`
8. `impact(target, max_hops, ...)` (reverse bounded blast-radius walk)
9. `subgraph(seed, max_hops, ...)`
10. `bounded_paths(from, to, max_hops, max_visited, edge_kinds, include_candidates, actor, catalog, scratch)`
11. `common_dependencies(node_a, node_b, max_hops, ...)`
12. `detect_cycles(kind_filter, actor, catalog)` (iterative Tarjan SCC over ACL-permitted subgraph)
13. `resolve_witness_evidence(witness_id, actor, catalog)` (loads exact byte slice `[start_byte..end_byte]` from FDR-02 `CatalogStore`)
14. `compare_with(other_graph)` (blocks incompatible `env_digest`, reports added/removed/changed `StableSymbolId`s)

---

## 6. Reactive Watermark Synchronization (`foundry-graph/src/reactive.rs`)

- Consumer ID: `FDR06_CONSUMER_ID = "foundry-fdr06-graph"`.
- Change classification (`ChangeImpactClass`): `WhitespaceOrDocOnly`, `BodyChanged`, `SignatureOrImportChanged`, `FileDeleted`, `EnvironmentChanged`.
- Canonical sorting by `(worktree_id, file_path, content_blake3)` ensures reactive incremental updates match cold full-corpus rebuilds byte-for-byte on `ComputationalGraph.seal` (`incremental_full_disagreements = 0`).
