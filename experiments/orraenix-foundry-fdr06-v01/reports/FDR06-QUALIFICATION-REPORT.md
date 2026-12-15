# ORRÆNIX · THE FOUNDRY — FDR-06 Qualification Report

**Campaign:** `orraenix-foundry-fdr06-v01`  
**Disposition:** `COMPLETE_SCOPED__QUALIFICATION_HOLD`  
**Authority:** `proposed`  
**Qualification:** `HOLD`  
**Review:** `exploratory_ai_only`  
**Workspace:** `C:\code land\clean-rust\experiments\orraenix-foundry-fdr06-v01`  
**Release Binary:** `C:\foundry-fdr06-target\release\foundry-lab6.exe`  
**Benchmark Artifact:** [fdr06-graph-benchmark.json](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr06-v01/results/fdr06-graph-benchmark.json)  
**Contract:** [COMPUTATIONAL-GRAPH-CONTRACT.md](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr06-v01/contracts/COMPUTATIONAL-GRAPH-CONTRACT.md)

---

## 1. Executive Summary

FDR-06 constructed a standalone native Rust **Computational Graph Projection** (`foundry-resolution`, `foundry-graph`, `foundry-lab6`) inheriting source custody & ACLs from frozen **FDR-02** and structural extraction from frozen **FDR-03**, while preserving frozen `pharos-reality` (`C:\mafp`) unmodified.

Across the **65-root estate** (`26,317` unique Rust and Python source files from `fdr00-census.json` plus Foundry modules):
- **Graph scale:** `519,803` nodes and `10,217,371` witness-bound edges packed into a sealed `417.24 MiB` (`437,502,688` bytes) memory-mapped `FDR06GRP` sidecar (`mmap_seal_verified: true`).
- **Certainty distribution:** `1,940,257` `StructurallyResolved` (`19.0%`), `201,559` `SyntaxObserved` (`2.0%`), `7,421,377` `Candidate` (`72.6%`), `654,178` `Unresolved` (`6.4%`), and `24,417` cross-language edges (`Launches` / `CliDispatch` / `AccessesStore`).
- **Exact cross-language trace verified:** Real files from `C:\code land\clean-rust\program-infrastructure\orraenix-library-v01` (`drain.py`, `src/main.rs`, `src/outbox.rs`) pass both the conservative unverified block (no path across unverified `.exe` without provenance) AND the verified provenance trace `drain.py::tick` -> `orraenix-workspace.exe` -> `main.rs::run` -> `Session::drain` -> SQLite `jobs` (`100%` witness evidence resolved from FDR-02).
- **Performance gates:** Every query/incremental/idle-memory target passed (`adj_p95 = 0.0001 ms`, `2-hop p95 = 0.955 ms`, `4-hop p95 = 0.670 ms`, single-file reactive update `p95 = 99.16 ms` with `0` incremental/full disagreements, and clean mmap `probe-idle` memory of `1.46 MiB` private / `6.32 MiB` working set).
- **Honest negative/cost finding preserved:** Cold in-memory batch construction over all `26,317` files / `10.22M` edges reached a peak `active_working_set_mib` of `5,134.95 MiB` (`46.86 s` extract + `32.32 s` resolve + `5.49 s` pack), identifying streaming shard-to-pack construction as the primary scaling improvement if the corpus grows 5–10x.

---

## 2. Qualification Test & Gate Matrix (`Camp 06-00` .. `06-12`)

### Automated Test Suite (`cargo test --workspace --offline`)
- **Result:** **2 / 2 integration suites passed (`0 failed`, `0` compiler warnings)** in debug and clean release builds (`foundry-lab6`).
- `real_cross_language_orraenix_library_drain_and_provenance_boundary` — PASS:
  - Ingested real `orraenix-library-v01/{drain.py, src/main.rs, src/outbox.rs}` into FDR-02 `CatalogStore`.
  - Verified Python `tick -> jobs` SQLite `AccessesStore` edge works locally, whereas `tick -> Session::drain` refuses to cross `orraenix-workspace.exe` under `include_candidates: false` when `BuildProvenanceMap` is empty.
  - Supplied `orraenix-workspace.exe -> orraenix-library-v01` provenance and verified complete conservative path `tick -> orraenix-workspace.exe -> run -> Session::drain`, plus FDR-02 witness readback on SQLite `jobs` (`select 1 from jobs` / `CREATE TABLE IF NOT EXISTS jobs`).
- `gap1_witness_uniqueness_gap3_env_isolation_acl_cycles_and_reactive_parity` — PASS:
  - **Gap 1:** Verified 2 repeated `foo()` calls inside `caller()` yield 2 distinct `EdgeWitness` IDs with disjoint byte spans `[start..end]`, each resolving exact source text via FDR-02.
  - **Gap 2/3:** Verified identical source bytes across `default` (`[]`) vs `["cuda"]` feature flags yield distinct `StableSymbolId`s and cause `compare_with` to return `incompatible_env: true`.
  - **14 Ops & Cycles:** Exercised `implementations` (`Widget for Foo`), `common_dependencies`, and `detect_cycles` (Tarjan SCC finding mutual recursion `cycle_a <-> cycle_b`).
  - **Live ACL:** Revoked `Restricted` worktree access via `catalog.set_access_scope(...)`; verified non-owner `agent:test` cannot traverse or read witnesses (`unauthorized_omitted > 0`, `AccessDenied` on witness resolution) while owner still traverses cleanly.
  - **Reactive & Watermark Parity:** Executed `FileDeleted` + comment-only edit (`WhitespaceOrDocOnly`) + body edit; verified FDR-02 watermark progression (`foundry-fdr06-graph`) and `reactive.active_graph.seal == cold.seal`.

### Measured Performance & Scale Results vs Targets

| Gate / Metric | Target | Observed (`65` roots / `26,317` files) | Status |
|---|---:|---:|---|
| Direct adjacency latency (p95) | `<= 1.0 ms` | `0.0001 ms` (`p50 = 0.0000 ms`) | PASS |
| 2-hop bounded traversal (p95) | `<= 10.0 ms` | `0.9551 ms` (`p50 = 0.0770 ms`) | PASS |
| 4-hop `bounded_paths` (p95) | `<= 50.0 ms` | `0.6695 ms` (`p50 = 0.5292 ms`) | PASS |
| Incremental single-file update (200-file sub-workspace p95) | `<= 250.0 ms` | `99.1562 ms` (`p50 = 86.8346 ms`) | PASS |
| Incremental vs full cold rebuild parity | `0` disagreements | `0` disagreements | PASS |
| Clean mmap reader idle private memory (`probe-idle`) | `<= 50.0 MiB` | `1.46 MiB` private (`6.32 MiB` working set) | PASS |
| Seal & mmap integrity | `true` | `mmap_seal_verified = true` | PASS |
| Cross-language `orraenix-library-v01` path (65-root estate) | `true` | `cross_language_orraenix_path_ok = true` | PASS |
| Witness grounding coverage | `100%` | `10,217,371 / 10,217,371` edges | PASS |

---

## 3. Defects Caught & Repaired During Engineering (Honest Ledger)

1. **`drain.py` argument indirection & subcommand quoting bug:** `drain.py::tick(worker, profile)` invokes `subprocess.run([worker, 'drain', profile], ...)` using lowercase parameter `worker` referencing module constant `WORKER`. Initially `python.rs` failed case-sensitive constant lookup AND its unquoted list scanner picked `'worker'` as the subcommand instead of quoted `'drain'`. Fixed both cleanly (quoted-only subcommand parsing + constant case/identifier resolution).
2. **File-order sensitivity across parallel `par_iter()` extraction (`inc_disagreements: 1`):** Initial benchmark run showed 1 seal disagreement when unsorted `units` from parallel directory walking were compared against `BTreeMap`-ordered `ReactiveGraphEngine`. Fixed inside `resolve_workspace_graph` via canonical `(worktree_id, file_path, content_blake3)` ordering and per-root `WorktreeId` tagging in `foundry-lab6`, reducing disagreements to `0` and shrinking duplicate collisions.
3. **Cross-worktree candidate explosion (`14.05M` -> `10.22M` edges):** Before intra-package narrowing, every helper function call fanned out to 6 candidates across 65 historical snapshots/roots (`86%` candidates), obscuring true same-crate calls (`Session::open(&path)?.drain()`). Adding `(worktree_id, crate_prefix)` progressive narrowing in `resolve_workspace_graph` nearly doubled exact `StructurallyResolved` edges (`1.05M -> 1.94M`) and restored clean conservative cross-language traversal across the entire 65-root corpus.

---

## 4. Handoff & Open Technical Debt for FDR-07 / FDR-08

- **Cold Batch Memory Peak (`5,134.95 MiB` working set):** Building all `10.22M` edge structs + witness `String`s in RAM at once before emitting `FDR06GRP` requires ~`5.1 GiB` RAM during initial estate ingestion (whereas querying via `MappedGraphPack` takes `1.46 MiB` private). **Recommendation for FDR-07/08:** stream per-shard `ResolvedWorkspaceGraph` witness strings directly to disk before final CSR compaction, and pass `&ComputationalGraph` / `MappedGraphPack` slices directly to the Context Weaver (`FDR-07`).
- **Workspace Test & Release Coverage:** All FDR-06 crates sit cleanly isolated from `C:\mafp` and untouched by Kammi V3 legacy writers; promotion beyond `Qualification: HOLD` requires owner sign-off after FDR-07 end-to-end retrieval + graph weaving qualification.
