# ENG-IDX-01 (v1.1): Standalone Persistent Revision-Aware Documentary Section-Index Engineering Design

Machine-readable v1.1 contract: [section_index_contract_v1.1.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/section-index-design/section_index_contract_v1.1.json)

**Strict Separation Disposition (`UNEXECUTED_DESIGN`, Zero Mutation):**
1. **`ENG_IDX_01_INDEPENDENT_ENGINEERING_TRACK`:** Governed independently of `BANK-06` (`BANK-06` synthetic research worlds use controlled acquisition and NEVER depend on `ENG-IDX-01` completion).
2. **Zero Complexity Extrapolation Before Profiling:** Previous qualitative suggestions that `menu_v07` scales $O(N^2)$ are **explicitly withdrawn as unverified hypotheses** pending actual execution of profiling protocol `ENG-IDX-PROF-01`.
3. **Zero Live Integration & Zero Frozen Mutations:** Zero edits to `phoenix-native/`, `experiments/neon-standalone/`, `osg-03-g9/`, or `D:\wtns008`; zero runtime integration into `Phoenix` or `Kammi`.

---

## 1. Architecture, Reuse Boundaries & `SectionSpanTable` Invariant

| Subsystem | Reuse Boundary (`UNEXECUTED_DESIGN`) | Verified Contract Requirement |
|---|---|---|
| **Structural Extraction (`phoenix-document-producer` pattern)** | Decoupled library-only sectionizer (or isolated wrapper over `PhoenixStructuralSubstrateV1` invariants without importing `PhoenixGraphGenerationV2` runtime storage). | Produces canonical section tree (`H1..H6`, paragraph, GFM table, fenced code block, footnote) with content hash `BLAKE3(raw_bytes)`, byte length, and exact revision ordinal. |
| **Multi-Field Lexical Core (`phoenix-lexical-qps`)** | Reuses BM25F multi-field postings + `v3_exact_identifier_fields` protection (`64`-bit mask protecting exact code/harness IDs). **Verified gap:** `QpsIndex` intentionally drops raw bytes & spans (`builder.rs:76-78`). | Assigns one `QpsDocumentId` per documentary **section** and binds every `DocumentId` bijectively to **`SectionSpanTable`**: `(doc_id -> source_id, source_sha256, revision_id, [byte_start, byte_end), span_blake3, heading_path, channel_flags)`. |
| **Strict UTF-8 Provenance Checker** | Mandatory runtime/consumer verifier on EVERY materialized span. | Enforces `0 <= byte_start <= byte_end <= len(raw_bytes)`, verifies `BLAKE3(raw[bs:be]) == span_blake3`, and rejects malformed split UTF-8 codepoints via **`std::str::from_utf8` / `.decode("utf-8", errors="strict")`** (fixing `run_frozen_frizz_and_g9.py`'s lenient `errors="replace"` fallback). |
| **Snapshot Publishing & Stale Rejection** | Immutable content-addressed directory `(source_id, revision_id, content_sha256)` written to temporary file + atomic POSIX/Win rename. | Queries pin `snapshot_digest`; any post-mutation query against superseded revision fails closed (`StaleRevisionError`), separating O(1) pointer switching from actual rebuild/compaction costs. |

---

## 2. Three Retrieval Channels & Mandatory Coverage Receipts

1. **`Channel 1 — Positive Evidence (`phoenix-lexical-qps` BM25F)`:** Answers query terms against `heading_path` + `body_text` + protected `exact_identifiers`.
2. **`Channel 2 — Structural & Opposition Cue Manifest`:** Deterministic zero-truncation index over ALL structural headings (`H1..H6`), table headers, tail sections, and lifecycle/negation cues (`## Next`, `## Caveats`, `## Rejection`, `VERDICT:`, `discontinued`, `superseded`, `blocked`, `FAIL`, `abandoned`). Guarantees late tail sections remain directly inspectable regardless of Channel 1 top-k saturation (`BBT-G9-01`).
3. **`Channel 3 — Semantic Alias & Cross-Doc Link Channel`:** Maps file basenames, operation identifiers, baseline names, and `(Goal, Log)` harness bindings across paired documents (`BBT-G9-02`).

Every query returns an explicit **`SectionIndexCoverageReceipt`**:
- `total_sections_in_doc`, `sections_returned`, `bytes_materialized`, `unscanned_sections_count`, `tail_sections_checked`, `tables_checked`, `uninformative_heading_count`.
- **Hard Epistemic Ceiling:** Index retrieval satisfies bounded evidence lookup **ONLY** — never semantic truth, defeater exhaustion, or justified closure.

---

## 3. Standalone Qualification, Amortization & `menu_v07` Profiling Suite (Unreleased, Unexecuted)

1. **Disaggregated Cost & Memory Telemetry Across $Q \in \{1, 2, 4, 8, 16, 32\}$ and Revision Churn $R \in \{0, 1, 4, 16\}$:**
   Measure independently: `C_build` (index build ms, peak RSS MiB, disk bytes), `C_lookup` (posting scan + `SectionSpanTable` resolve ms), `C_materialize` (strict UTF-8 read + BLAKE3 check ms), `C_maint` (snapshot rebuild & obsolete GC cost per revision), comparing:
   **(i) Direct linear scan**, **(ii) Transient per-query index**, and **(iii) Persistent content-addressed index**, identifying empirical crossover $Q^*$.
2. **`menu_v07` Empirical Complexity Profiling (`ENG-IDX-PROF-01` — DESIGN ONLY, NOT RUN):**
   Profile `incumbent_mod.blocks()` vs `generate_windows()` vs `select_v07()` across byte sizes `{2 KB, 16 KB, 64 KB, 160 KB, 320 KB}` and fit empirical exponent $\alpha$ in $T(N) \propto N^\alpha$ before assigning any asymptotic complexity label.
3. **Adversarial Edge-Case Harness:** Mid-codepoint UTF-8 slice boundaries (fail closed), 4-byte emoji/CJK headings, huge GFM tables, deeply nested `H1..H6`, oversize unclosed fences, `100k+`-token logs (`<= 32 MiB` bounded indexing memory), and concurrent stale-snapshot rejection.
