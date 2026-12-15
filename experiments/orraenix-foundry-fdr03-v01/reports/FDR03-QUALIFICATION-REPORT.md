# ORRÆNIX Foundry FDR-03 · Structural Intelligence Qualification Report

**Campaign:** `orraenix-foundry-fdr03-v01`
**Authority Status:** `proposed`
**Qualification:** `HOLD` (exploratory engineering; non-promoted)
**Review Discipline:** `exploratory_ai_only`
**Workspace:** `C:\code land\clean-rust\experiments\orraenix-foundry-fdr03-v01`
**Frozen Predecessor:** `C:\code land\clean-rust\experiments\orraenix-foundry-fdr02-v01` (unmodified)
**Target Dir (NVMe):** `C:\foundry-fdr03-target`

---

## 1. Executive Summary

FDR-03 constructs Foundry's native Tree-sitter structural extraction and compact storage layer directly atop frozen FDR-02 content identity (`foundry-syntax` + `foundry-structure` + `foundry-lab3`):

1. **Dependencies Verified Offline:** Pinned `tree-sitter = "=0.25.10"`, `tree-sitter-rust = "0.24"`, `tree-sitter-python = "0.25"`, plus `cargo metadata --no-deps --offline --format-version 1` workspace discovery (and `syn = "2"` + Python 3.13 stdlib `ast` in test cross-validation). Zero neural models or GPU dependencies.
2. **Full Syntax Coverage & Honest Resolution Boundaries:**
   - **Rust (`rust.rs`):** Functions/methods (async, unsafe, const, extern, pub, receivers, return types), structs & fields, enums & variants, traits, trait impls, associated types, modules, `use` imports/aliases, consts & statics, generic parameters, attributes & `#[cfg(...)]`, macro definitions & invocations, `///`/`/**` doc comments, call expressions, `unsafe` blocks, and `#[test]`/`#[cfg(test)]` declarations.
   - **Python (`python.rs`):** Functions & `async def`, classes & methods, inheritance declarations, `import`/`from ... import` aliases, decorators, parameter/return type annotations & defaults, module/class/function docstrings, nested definitions, call expressions, module-level constants/variables, and `test_*`/`Test*`/pytest declarations.
   - **Resolution Discipline:** Emits strictly `SyntaxObserved`, `StructurallyResolved`, `Candidate`, and `Unresolved` (`0` false `CompilerResolved` claims).
3. **Compact Packed `mmap` Catalog:**
   - Binary `SymbolRecord` (`28 B`), `ReferenceRecord` (`28 B`), `DocSpanRecord` (`16 B`), `RelationCandidateRecord` (`20 B`), `ChunkRecord` (`32 B`), plus contiguous UTF-8 `StringInterner` and sorted line offsets (`1M` `SymbolRecord`s = `26.70 MiB`).
   - Transient syntax trees drop immediately after extraction; only actively edited files remain in a bounded `SyntaxTreeCache`.
4. **Full First-Party Corpus Benchmark (`63` roots / `83,091` files):**
   - `55,332` Rust (`8,621` unique, `156.02 MB`) + `27,759` Python (`17,678` unique, `237.62 MB`) = **`83,091` physical files (`26,299` unique = `393.64 MB`, `68.35%` duplicate parse elimination)**, plus **13 Cargo workspaces / 370 packages**.
   - Extracted **`977,700` symbols**, **`4,051,099` references**, **`4,511,954` relation candidates**, **`83,568` doc spans**, **`467,530` AST structural chunks**, and **`1,028,151` interned strings** into a single `391,549,664`-byte (`373.41 MiB`) packed mmap sidecar.
   - Parallel parse time: **`20.82 s`** (`18.03 MB/s`; run 1 observed `18.09 s` / `20.75 MB/s`); incremental 1-file refresh **`4.152 ms` p95** (`1.601 ms` p50); cached mmap lookup **`0.0004 ms` (`0.4 µs`) p95**; clean idle mmap reader memory **`10.57 MiB` WS / `4.91 MiB` Private**; `0` invalid spans, `0` incremental/full disagreements, `0` false compiler claims.

---

## 2. Campaign Gate Disposition Matrix (`Camp 03-00` .. `03-09`)

| Camp | Deliverable | Status | Evidence |
|---|---|---|---|
| `03-00` | Dependency selection, grammar compatibility & FDR-02 inspection | **PASS** | `Cargo.toml`, `tree-sitter =0.25.10`, frozen FDR-02 `SourceCatalog` integration |
| `03-01` | Shared Tree-sitter runtime & thread-local `ParserPool` + bounded `SyntaxTreeCache` | **PASS** | `foundry-syntax/src/parser.rs`, `clear_thread_parsers()` |
| `03-02` | Rust structural extraction (all 16 checked constructs + Cargo metadata) | **PASS** | `rust.rs`, `workspace.rs`, `rust_coverage_macros_unsafe_cfg_and_syn_parity` |
| `03-03` | Python structural extraction (all 12 checked constructs) | **PASS** | `python.rs`, `python_coverage_decorators_unicode_and_stdlib_ast_parity` |
| `03-04` | Compact `#[repr(C)]` storage & UTF-8 string interning (`28 B` symbol) | **PASS** | `symbols.rs`, `references.rs`, `storage.rs`, compile-time size assertions |
| `03-05` | AST structural chunking for First Breath + exact span reconstruction | **PASS** | `chunks.rs`, `e2e_fdr02_dedup_reuse_version_invalidation_chunks_and_mmap_readback` |
| `03-06` | Content reuse, parser-version invalidation & incremental `tree.edit` parsing | **PASS** | `incremental.rs`, `malformed_syntax_recovery_and_incremental_tree_parity` (`0` diffs) |
| `03-07` | Malformed source, Unicode/CRLF, ambiguity controls | **PASS** | Validated on synthetic fixtures AND `17` real malformed files in corpus (`0` panics / `0` bad spans) |
| `03-08` | Full admitted Rust & Python corpus measurements (`63` roots / `83,091` files) | **PASS** | `results/corpus-benchmark.json` |
| `03-09` | Qualification, freeze & downstream handoffs (`FDR-04`–`07`) | **PASS** | Contract, `FREEZE-MANIFEST.json`, this report, Workbench R02 registration |

---

## 3. Performance Target Comparison (`results/corpus-benchmark.json`)

| Metric | Owner Target | Measured (`task-13013`) | Status & Notes |
|---|---:|---:|---|
| Complete unique Rust/Python corpus parse | `<= 60 s` | **20.82 s** (`34.15 s` w/ pack commit) | **PASS** (`26,299` unique files / `393.64 MB`; earlier warm run `18.09 s`) |
| Parallel parsing throughput | `>= 10 MB/s` | **18.03 MB/s** (`20.75 MB/s` run 1) | **PASS** (1.8×–2.1× target across 26,299 unique files) |
| Ordinary single-file refresh p95 | `<= 25 ms` | **4.152 ms** (`p50: 1.601 ms`) | **PASS** (6.0× faster via `SyntaxTreeCache` + `upsert_delta`) |
| Cached structural lookup p95 | `<= 2 ms` | **0.0004 ms** (`0.4 µs`) | **PASS** (binary search directly on 16-byte aligned `Mmap`) |
| Idle parser / mmap reader memory | `<= 32 MiB` | **10.57 MiB** WS / **4.91 MiB** Priv (`probe-idle`) | **PASS (daemon/reader)**; note monolithic batch-ingest process retained `136.94 MiB` post-free heap arena |
| Compatible duplicate parse reuse | `100%` | **100%** (`26,299 / 26,299` on pass 2; `68.35%` estate dedup) | **PASS** (`83,091 -> 26,299` unique) |
| Incremental / full extraction disagreements | `0` | **0** | **PASS** (across edit probes + unit parity tests) |
| Invalid source spans | `0` | **0** | **PASS** (UTF-8 boundary & span order checked on all 977,700 symbols / 4.05M refs / 467K chunks) |
| False compiler-resolution claims | `0` | **0** | **PASS** |

---

## 4. Independent Reference & Qualification Suite (`5 / 5` Tests Passing, `0` Warnings)

Run via `cargo test --workspace --offline`:

1. `rust_coverage_macros_unsafe_cfg_and_syn_parity`: Validates all 16 Rust constructs + exact equivalence of extracted functions/methods/structs/enums/traits/mods/consts/statics against an independent `syn::parse_file` AST visitor (`syn 2.0.119`).
2. `python_coverage_decorators_unicode_and_stdlib_ast_parity`: Validates all 12 Python constructs + exact equivalence of extracted functions/async functions/classes/methods against Python 3.13's standard library `ast.parse` subprocess oracle.
3. `malformed_syntax_recovery_and_incremental_tree_parity`: Verifies CRLF + multi-byte UTF-8 (`Æ`), incomplete/malformed Rust extraction without panics or invalid spans, and bit-for-bit equality between `SyntaxTreeCache` incremental `tree.edit` extraction and fresh full parse.
4. `cargo_workspace_metadata_discovers_fdr03_crates`: Verifies live `cargo metadata --no-deps --offline --format-version 1` discovery (`370` packages / `13` workspaces across admitted estate).
5. `e2e_fdr02_dedup_reuse_version_invalidation_chunks_and_mmap_readback`: End-to-end integration against frozen FDR-02 `ContentStore` + `CatalogStore` proving cross-worktree duplicate reuse (`100%`), byte-exact span retrieval through `SourceCatalog::read_span`, AST structural chunking headers, `ParserConfig` version invalidation (`v1 -> v2`), single-thread vs 8-way determinism, and Python malformed recovery.

---

## 5. Negative & Empirical Failure Ledger (Preserved)

1. **Monolithic Batch Ingest Peak Memory (`2,770 MiB` Peak / `136.94 MiB` Post-Free Arena):** Building one single 26,299-file `parsed_batch` vector of heap-allocated `ExtractedFile` structs prior to pack serialization peaked at `2.77 GiB` working set (leaving `136.94 MiB` retained in allocator arenas until process exit), whereas a clean daemon opening the entire `391.55 MB` packed mmap store uses **`10.57 MiB` WS / `4.91 MiB` Private**. **Mitigation for daemon ingestion:** Commit `StructurePackBuilder` shards in streaming batches (e.g., `2,000` unique files per shard) so peak ingest RAM stays small.
2. **Broken Argument-List Error Boundary (`pub fn broken(x: { ... } pub fn intact_after()`):** When an unclosed delimiter (`(` or `{`) swallows subsequent top-level declarations inside Tree-sitter's error-recovery node as argument tokens rather than sibling `function_item` nodes, symbols after the unclosed opener can remain folded into the error span until a closing delimiter or sync token resets the grammar. Observed cleanly and preserved (`has_syntax_errors = true`).
3. **Host-Specific `ChunkRecord` Compact Size (`32` bytes vs `28 B` `SymbolRecord`):** Exact struct sizes compiled and verified (`SymbolRecord` = `28 B`, `ReferenceRecord` = `28 B`, `DocSpanRecord` = `16 B`, `RelationCandidateRecord` = `20 B`, `ChunkRecord` = `32 B`); effective storage including `1.03M` interned UTF-8 strings, `4.05M` refs, `4.51M` relations, and `467K` chunks is `391.55 MB` (`400.5 B/symbol` total across all 5 tables).

---

## 6. Downstream Handoffs

- **FDR-04 (Chrysalis & GENESIS):** Consume interned symbol strings (`interner` table = `1,028,151` unique strings / `94.40 MB`) and `SymbolRecord`s to construct sharded `IncrementalFstMap` symbol lexicons and camelCase/snake_case BM25F code tokenization without retaining source ASTs.
- **FDR-05 (First Breath):** Consume `ChunkRecord`s (`467,530` AST-bounded units across `26,299` unique files) together with their `context_header_id` prefixes (`file | lang | container | kind | sym | sig`) using FDR-02 `read_span` on `[start_byte..end_byte]`.
- **FDR-06 (Pharos Reality):** Consume `RelationCandidateRecord` (`4,511,954` edges) while strictly enforcing `ResolutionLevel` trust tiers so `Candidate` / `SyntaxObserved` calls are never confused with `CompilerResolved` certainty.
- **FDR-07 (Context Weaver):** Combine `DocSpanRecord` + `signature_end` + enclosing `SymbolRecord` bounds to render crisp skeleton/context slices inside strict token budgets.
