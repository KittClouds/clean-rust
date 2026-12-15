# ORRÆNIX · The Foundry — FDR-00 Census & FDR-01 Native Interface Audit

**Campaign:** `orraenix-foundry-fdr00-fdr01`  
**Stage:** `FDR-00` (read-only PC-wide repository, worktree, dirty-tree & language census) + `FDR-01` (ORRÆA / Pharos / Workbench native interface audit & reuse qualification)  
**Authority:** Proposed exploratory audit (`execution_authorized: false`; zero modifications to live databases, repositories, or Workbench binaries)  
**Date:** 2026-12-14

---

## Executive Summary

1. **First-party codebases are compact once deduplicated and separated from third-party benchmark corpora and JSON dumps.**
   - Across `C:\` and `D:\`, we discovered **131 Git checkouts**, cleanly separable into **32 first-party checkouts** (`29` unique common Git directories, `21` linked worktrees) plus **29 first-party standalone project roots**, vs. **99 third-party/benchmark checkouts** (`80` unique repos across `pc2*`, `pc91*`, `pc116*`, `pc144*`, `pc160*`, `e012-*`, `llama.cpp`).
   - Across the first-party estate, **187,531** eligible files (`6,424.2 MB` raw, `84.24M` LOC) collapse via SHA-256 content addressing to **72,428 unique files (`2,916.3 MB`)** (**2.59×** dedup overall; **5.79×** on Rust where `49,790` files shrink to **`8,593` unique files / `148.4 MB`**).
   - **JSON skew dominates storage:** JSON accounts for **`71.7%` of raw bytes (`4,608.8 MB`)** and **`73.7%` of unique bytes (`2,149.1 MB`)**. Excluding JSON leaves **`38,476` unique P0–P2 code/doc files (`512.40 MiB` / `537,294,898` bytes)** (`~358,196` 1.5-KiB chunks). At 256-d TQ4 (`132 B/vec`), that entire multi-year first-party code estate fits in **`45.09 MiB`** (or **`55.74 MiB`** if including P3 text/MQL/HTML), well below the **100 MiB** idle memory budget.
2. **Uncommitted & linked worktree capture is mandatory.**
   - At least **13** first-party checkouts had uncommitted modifications or untracked files (plus **3** giant `clean-rust` checkouts whose `git status --porcelain=v1` timed out at `4 s`), including active development in `C:\Users\shuga\.codex\worktrees\phoenix-r08\orraenix-r01` (`40` modified, `13` untracked) and `C:\code land\orraea-grand-foundation-v01` (`29` modified, `13` untracked).
3. **ORRÆA already supplies ~75% of the storage, recall, vector cache, graph relation, and fusion machinery — with 5 specific interface contracts that must be extended rather than blindly reused.**

---

## Part I · FDR-00 Read-Only Corpus Census

Raw structured artifact: [`fdr00-census.json`](fdr00-census.json) (elapsed `482.3 s`).

### 1. Repository & Worktree Topology (`C:\` + `D:\`)

| Metric | Measured count | Notes |
|---|---:|---|
| Total discovered Git checkouts | 131 | `C:\`, `D:\`, `C:\Users\shuga\.codex\worktrees` |
| First-party Git checkouts | 32 | `29` unique common Git repos; `21` linked worktrees |
| First-party standalone project roots | 29 | Non-Git dirs (`D:\cmm-01-*`, `D:\Kinetic-Kammi`, `D:\1-coding`, `D:\genesis-*`, `D:\orraenix-*`, etc.) |
| Benchmark / third-party checkouts (excluded from first-party scan) | 99 | `80` unique repos (`pc2`, `pc2-postseal`, `pc91`, `pc116`, `pc144`, `pc160`, `e012-*`, `llama.cpp`) |
| Confirmed dirty first-party checkouts | 13 | Plus 3 `clean-rust` trees that hit the `4 s` `git status` timeout |
| Observed uncommitted changes (excl. timed-out & staged export) | 925 modified / 243 untracked | Excluding `D:\kammi-v3-export-r02` (`76,030` staged) and timed-out `clean-rust` worktrees |

Key active dirty first-party trees observed:
- `C:\Users\shuga\.codex\worktrees\phoenix-r08\orraenix-r01` (`codex/phoenix-r08-hall-editor-20261211`): `40` modified, `13` untracked
- `C:\code land\orraea-grand-foundation-v01` (`codex/orraea-grand-foundation-v01`): `29` modified, `13` untracked
- `C:\code land\orraenix-r01` (`codex/orraenix-r01`): `13` modified, `5` untracked
- `C:\code land\northstar-singular-authority` (`codex/northstar-singular-authority-v1`): `18` modified, `134` untracked
- `C:\code land\clean-rust-publish-2026-12-11` (`codex/2026-12-11-fst-ner-phoenix-r06`): `64` untracked
- `C:\code land\phoenix-freeze-2026-09-27` (`freeze/phoenix-2026-09-27`): `412` modified
- `C:\phoenix-recovery\phase0-lexi-closeout` (`codex/phase0-lexi-closeout`): `404` modified

> **Finding (FDR-00-G1):** Large `clean-rust` checkouts (`C:\code land\clean-rust`, `C:\Users\shuga\.codex\worktrees\phoenix-r08\clean-rust`, `C:\code land\clean-rust-remediation-r1`) exceeded `4 s` on unindexed `git status --porcelain=v1`. Event-driven maintenance (FDR-09) must use Windows filesystem change journals / `fswatch` plus explicit `--ignored=no` or per-crate change detection rather than synchronous full-repo `git status` polling.

### 2. First-Party Source Language & Deduplication Breakdown

Eligible text/source files (`<= 2 MiB` per file) across all `32` first-party Git checkouts + `29` standalone roots:

| Tier | Language | Raw files | Unique SHA-256 | Dedup ratio | Raw MB | Unique MB | LOC (raw) |
|---|---|---:|---:|---:|---:|---:|---:|
| P1 | JSON | 67,923 | 30,663 | 2.22× | 4,608.8 | 2,149.1 | 47,994,142 |
| P0 | Rust | 49,790 | 8,593 | **5.79×** | 666.4 | **148.4** | 19,246,621 |
| P0 | Python | 24,515 | 15,731 | 1.56× | 269.7 | 187.9 | 6,106,488 |
| P0 | Markdown | 20,540 | 7,695 | 2.67× | 205.3 | 66.6 | 3,285,812 |
| P3 | Text | 3,793 | 1,606 | 2.36× | 92.3 | 52.8 | 2,108,545 |
| P3 | MQL4/5 | 2,218 | 1,468 | 1.51× | 70.0 | 42.7 | 1,531,924 |
| P1 | PowerShell | 4,989 | 930 | **5.36×** | 53.6 | 10.3 | 796,334 |
| P1 | TypeScript | 4,711 | 1,716 | 2.75× | 47.6 | 19.3 | 1,229,575 |
| P2 | C++ | 574 | 555 | 1.03× | 43.0 | 42.8 | 902,087 |
| P3 | HTML | 300 | 149 | 2.01× | 25.8 | 24.7 | 217,136 |
| P1 | JavaScript | 365 | 271 | 1.35× | 17.4 | 17.0 | 70,632 |
| P2 | C | 128 | 113 | 1.13× | 8.7 | 8.7 | 207,830 |
| P2 | C/C++ Header | 726 | 688 | 1.06× | 7.2 | 7.0 | 191,944 |
| P0 | TOML | 5,636 | 1,396 | **4.04×** | 4.3 | 1.0 | 173,197 |
| P2 | CUDA | 279 | 279 | 1.00× | 2.0 | 2.0 | 45,863 |
| P2 | WGSL | 230 | 90 | 2.56× | 1.4 | 0.5 | 40,921 |
| P3 | CSS | 220 | 68 | 3.24× | 1.3 | 0.6 | 55,761 |
| P3 | C# | 44 | 14 | 3.14× | 0.6 | 0.1 | 12,402 |
| P1 | YAML | 206 | 152 | 1.36× | 0.6 | 0.5 | 10,618 |
| P2 | Bash | 288 | 266 | 1.08× | 0.3 | 0.2 | 7,808 |
| P3 | Java / Go / SQL / Batch | 57 | 36 | 1.58× | 0.2 | 0.1 | 8,951 |
| **All** | **Total** | **187,531** | **72,428** | **2.59×** | **6,424.2** | **2,916.3** | **84,244,891** |

### 3. Excluded Artifacts & Default-Deny Guardrails (Never Ingested)

- **Excluded binaries/weights/media (`61.70 GB`):** `10,935` files (`61,697,640,791` bytes) skipped in scanned trees before reading (`*.onnx`, `*.gguf`, `*.exe`, `*.dll`, `*.sqlite`, audio/images, etc.), alongside `*-target*`, `target/`, `node_modules/`, `hf-cache*`, `phoenix-models/`.
- **Oversized generated/data text (`> 2 MiB`, `11.78 GB`):** `941` files (`11,779,183,973` bytes) excluded cleanly.
- **Sensitive secrets skipped:** `34` files matched sensitive rules (`.env`, `.token`, `.pem`, `.key`, `.dpapi`, `local-owner.json`, etc.) and were never opened.

### 4. Embedding & Memory Sizing Model

- **P0+P1+P2 Code/Docs (excluding JSON):** `38,476` unique files (`512.40 MiB`, `32.32M` LOC) -> `~358,196` chunks (at ~1.5 KiB/chunk):
  - **TQ4 @ 256-d** (`132 B/vec`): **`45.09 MiB`** (leaves `>54 MiB` headroom inside the `100 MiB` idle budget).
  - **TQ4 @ 768-d** (`388 B/vec`): **`132.54 MiB`** (exceeds `100 MiB` if all domains stay resident globally).
- **All non-JSON text (`41,816` unique files, `633.4 MiB`, `~442,795` chunks):**
  - **TQ4 @ 256-d:** **`55.74 MiB`**
  - **TQ4 @ 768-d:** **`163.85 MiB`**
  - **Exact `f32` @ 768-d:** **`1,297.25 MiB`** (must stay disk-backed / shortlist rerank only).
- **Cold vector build estimate via The Plug (`~100k tok/s`):** ~`22–28 min` for full non-JSON deduplicated backfill, or ~`15 min` for P0+P1+P2 code alone; incremental updates only embed changed chunks via `vector_cache_key`.

---

## Part II · FDR-01 Native Interface Audit & Reuse Qualification

Structured audit ledger: [`fdr01-interface-audit.json`](fdr01-interface-audit.json).

| Proposed Foundry Layer | Audited Native Crate / Component | Reuse Disposition | Concrete Seam / Constraint Discovered in Source |
|---|---|---|---|
| **5th Domain & Metadata Store** | `orraea-foundation` ([records.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-foundation/src/records.rs), [extension_schema.sql](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-foundation/src/extension_schema.sql)) | `REUSE_WITH_EXTENSION` | `SCHEMA_VERSION = 5` SQLite enforces `domain_kind IN ('scientific_library','scientist_notebook','foxglove','agent_memory','generic')`. Foundry can prototype immediately using `domain_kind = 'generic'` (`domain_id = 'foundry'`), or add `DomainKind::Foundry` in `SCHEMA_VERSION = 6`. `source_binding` (`utf8_bytes`) and `memory_relation` (`1..128` chars) already cover byte spans and typed code edges (`calls`, `defines`, `implements`, `qualified_by`, `used_in_release`). |
| **Exact Symbol Lookup (Chrysalis)** | `incremental-fst` ([lib.rs](file:///C:/code%20land/clean-rust/rust/incremental-fst/src/lib.rs)) & `orraea-recall::chrysalis` ([chrysalis.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-recall/src/chrysalis.rs)) | `ADAPT_OR_SHARD` | `ExactLexicon` enforces `MAX_KEYS = 200_000`, `MAX_KEY_BYTES = 256`, and strictly unique sorted keys. Multi-repo symbol FQNs exceed `200K` keys and share non-unique identifiers across files/versions, so Foundry must shard FSTs (per repo/generation) and store posting-list offsets rather than 1:1 `u64` scalar values. |
| **Lexical Retrieval (GENESIS)** | `orraea-recall::lexical_index` ([lexical_index.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-recall/src/lexical_index.rs), [planner.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-recall/src/planner.rs)) | `EXTEND_TOKENIZER` | `ORRXLEX3` (`tokenizer_version = "bm25f-compound-v2"`) splits `-` and `_` (so `snake_case` works) **but does not split `camelCase`/`PascalCase`** (`CamelCase` indexes only as `camelcase`). Also `MAX_CACHED_GENERATIONS = 6` and a `50_000`-doc query limit will need scaling or per-repo sharding for `38K–72K` unique files. Add opt-in `"bm25f-code-v1"` for Foundry without disturbing prose domains. |
| **Semantic Retrieval (First Breath + Plug)** | `orraea-recall::{backend, index, plug}` ([index.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-recall/src/index.rs), [plug.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-recall/src/plug.rs)) | `REUSE_WITH_CODE_EVAL` | Content-addressed `vector_cache_key` (`Sha256(space_id \0 config_sha \0 dim \0 text)`) and `quantize_tq4` + `score_tq4_dot` are production-ready. Default `phoenix-embed/jina-embeddings-v5-text-nano-retrieval` supports `[768, 512, 256]`, and FDR-00 shows `256-d` TQ4 (`45–56 MiB`) fits the `100 MiB` budget cleanly, whereas `768-d` TQ4 (`133–164 MiB`) would exceed it if globally resident. Run FDR-05 retrieval eval on code queries before choosing dimension. |
| **Code Parsing & Call Graph** | `pharos-reality` ([lib.rs](file:///C:/mafp/experiments/memory-ascent-ii-06-the-joining-v01/organ/crates/pharos-reality/src/lib.rs)) + `memory_relation` | `NEW_PARSER` + `REUSE_GRAPH` | `pharos-reality` is document geometry (chapters, paragraphs, sentences, `<= 65_536 B` partitions) and cannot parse Rust/Python ASTs or resolve trait impls/calls. Build a **new structural parser** (`tree-sitter` for fast multi-language AST/spans + `cargo metadata`/`rust-analyzer` optional enrichment), storing typed trust tiers (`compiler_resolved`, `syntax_inferred`, `agent_proposed`) into ORRÆA `memory_relation` / `dependency_edge` + packed sidecar adjacency arrays. |
| **Context Assembly (Weaver)** | `orraea-recall::{confluence, weaver, execute_recall}` ([confluence.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-recall/src/confluence.rs), [weaver.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-recall/src/weaver.rs)) | `REUSE_DIRECT_ADD_PROFILE` | Deterministic RRF (`CorrespKey = (domain, local_id, revision_id, span)` never wrongly collapses equal-content distinct files!) + lazy ACL/currentness revalidation work directly. Add `OutputProfile::FoundryEvidence` to emit signatures, spans, and graph edges within `2–8 KiB` budgets. |
| **Workbench Exposure & Security** | `orraenix-workbench-r02` ([main.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraenix-workbench-r02/src/main.rs), [workbench.py](file:///D:/orraenix-workbench-r02/workbench.py), [serve-workbench-tunnel.py](file:///D:/orraenix-workbench-r02/serve-workbench-tunnel.py)) | `REUSE_VIA_PINNED_RELEASE` | Currently advertises `["library", "notebook", "foxglove", "agent"]`, restricts `website-agent.json` writes to `{"notebook"}`, caps `MAX_FRAME = 262_144`, and **the live tunnel enforces SHA-256 hashes on all runtime files plus `len(adapter.tools) == 44`**. Foundry exposure must wait for an owner-signed Workbench rollout in FDR-10 with explicit read-only / scoped Foundry principal grants. |

---

## Immediate Recommendations Entering FDR-02

1. **Separate Corpus Admission Policies:** Exclude third-party benchmark corpora (`C:\pc2*`, `C:\pc91*`, `C:\pc116*`, `C:\pc144*`, `C:\pc160*`, `e012-*`, `llama.cpp`) from default Foundry workspaces; index them only into an optional read-only `benchmark_corpora` namespace if needed.
2. **Exclude JSON Bodies from Vector Embeddings by Default:** Indexing `67,923` JSON files (`2.15 GB` unique) into neural embeddings would quadruple compute and blow past the `100 MiB` RAM envelope for little code-intelligence value. Store JSON manifests/receipts under metadata + lexical/Library linkage instead.
3. **Shard Chrysalis FST + Extend BM25F for Code:** Do not push raw `200K+` global keys into a single `ExactLexicon`; shard `IncrementalFstMap` per repository or generation and add `bm25f-code-v1` camelCase splitting.
4. **Target TQ4 256-d Resident + 768-d / `f32` Cold-Rerank Architecture:** Benchmark `256-d` vs `768-d` in FDR-05 (`45.09 MiB` vs `132.54 MiB` on P0–P2 code) before finalizing the vector space.
