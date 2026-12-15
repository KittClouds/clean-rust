# ENG-IDX-01 · Standalone Persistent Revision-Aware Documentary Section-Index Design

Machine-readable contract: [section_index_contract_v1.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/section-index-design/section_index_contract_v1.json)

**Governance Boundary:** Separate supporting engineering study (`ENG-IDX-01`). **Zero modifications** to frozen `phoenix-native/`, `neon-standalone/`, `osg-03-g9/`, or `D:\wtns008`. Zero live `Phoenix` or `Kammi` runtime integration. `BANK-06` synthetic science does **NOT** depend on `ENG-IDX-01` completion.

---

## 1. Primitive Reuse Audit (Read-Only Verified Against Repository Source)

| Existing Primitive | Verified Source Location | Exact Capability & Verified Gap for Documentary Section Indexing |
|---|---|---|
| **`phoenix-document-producer`** | [build.rs](file:///c:/code%20land/clean-rust/phoenix-native/crates/phoenix-document-producer/src/build.rs), [publish.rs](file:///c:/code%20land/clean-rust/phoenix-native/crates/phoenix-document-producer/src/publish.rs) | Consumes `PhoenixStructuralSubstrateV1` bound via exact `BLAKE3(text)` (`content_hash: [u8; 32]`) + `source_len == text.len()`, producing `ChapterRecord`, `ParagraphRecord`, `SentenceRecord`, `ChunkRecord`, `SpanRecord`, `StructuralEdgeRecord`, `PublicationReceiptRecord` (`document_revision`, `registry_revision`, `producer_generation`). Provides atomic snapshot writing (`publish.rs`). **Gap:** Coupled to `PhoenixGraphGenerationV2`; standalone index needs decoupled library-only manifest export. |
| **`phoenix-lexical-qps`** | [index.rs](file:///c:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/index.rs), [builder.rs](file:///c:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/builder.rs), [types.rs](file:///c:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/types.rs) | Multi-field BM25F + proximity/order/phrase/segment coherence (`RankEvidenceV3`), protected `v3_exact_identifier_fields: u64` bitmask (preserving exact code/op identifiers without stemming/blur), SIMD/sparse top-k selection, tombstoning (`QpsBuilder::remove`). **Verified Critical Gap (`builder.rs:76-78`):** Deliberately discards raw source bytes & byte-offset spans (`StoredField` holds `(terms, segments)` only) -> **MUST pair each indexed `DocumentId` (= 1 document section) with a sidecar `SectionSpanTable` mapping `DocumentId -> (source_sha256, revision_id, byte_start, byte_end, span_blake3, heading_path, channel_flags)`**. |
| **`neon_lexical_substrate`** | [types.rs](file:///c:/code%20land/clean-rust/experiments/neon-standalone/crates/neon_lexical_substrate/src/types.rs) | Fast cue tokenizer on short documents (~366 tok). Useful ONLY as a lightweight baseline or secondary relational cue feature baseline; lacks arbitrary-byte span offsets and long-doc bounds. |

---

## 2. Explicit Section-Index Operation Contract (`ENG-IDX-01`)

### 2.1 Immutable Snapshot & Revision Invalidation
- **Identity Key:** Every document snapshot is content-addressed by `(source_id, revision_id, content_sha256, content_blake3, byte_len)`.
- **O(1) Lookup vs. Rebuild Cost Separation:** Looking up or switching snapshot pointer by `(source_id, content_sha256)` is $O(1)$, **whereas incremental/full posting rebuild, old-snapshot GC/retention, and structural extraction carry explicit measured CPU & byte costs** that MUST be logged separately in every benchmark (`C_build` and `C_maint` in Equation §3).
- **Stale-Hit Rejection:** Every query result echoes `index_snapshot_digest` + `(byte_start, byte_end, span_blake3)`. Consumers **MUST verify** `bytes[byte_start:byte_end]` against `span_blake3` and reject stale revision mismatches (`StaleRevisionError` or `SpanChecksumMismatch`), enforcing **strict UTF-8 boundary decoding** (`std::str::from_utf8` / `.decode("utf-8", errors="strict")`).

### 2.2 Three Mandatory Retrieval Channels (Preventing `BBT-G9-01` & `BBT-G9-02`)

```text
  Section Record = {
      doc_id, source_sha256, revision_id,
      heading_path: Vec<String>,
      byte_start: u64, byte_end: u64, span_blake3: [u8; 32],
      body_bytes_len: u64, is_table: bool, is_fence: bool, is_tail_section: bool
  }
```

1. **`Channel 1 — Positive Evidence Postings`:** `phoenix-lexical-qps` multi-field BM25F (`heading_path` field, `body_text` field, `exact_identifiers` field protected via `v3_exact_identifier_fields`).
2. **`Channel 2 — Structural & Opposition Cue Channel`:** Dedicated deterministic index over **ALL** structural headings, section ordinals, tables, footnotes, and lifecycle/opposition markers (`## Next`, `## Caveats`, `## Rejection`, `VERDICT:`, `discontinued`, `superseded`, `blocked`, `FAIL`, `abandoned`). Guarantees tail contradictions (`g9_04`, `g9_05`) and status blocks remain addressable even when Channel 1 top-k fills with early leading sections.
3. **`Channel 3 — Semantic Relationship & Operation Binding Channel`:** Indexes normalized canonical operation names, file/harness aliases, Baseline/Goal/Log tags, and structural parent/sibling links (enabling cross-document alias discrimination required for `g9_07`/`g9_08`).

### 2.3 Explicit Coverage Receipt (No Defeater-Exhaustion Claim)
Every query returns a **`SectionIndexCoverageReceipt`**:
- `total_sections_in_doc`, `sections_returned`, `bytes_materialized`, `unscanned_sections_count`, `tail_sections_checked`, `tables_checked`, `uninformative_heading_count`.
- **Hard Epistemic Boundary:** **An index hit establishes byte retrieval only — NEVER semantic interpretation, defeater exhaustion, or justified closure.** Contradictions hidden in uninformative paragraphs, tables, or paraphrased prose outside indexed headings remain possible (`unscanned_sections_count > 0` or semantic-gap flag).

---

## 3. Standalone Benchmarking, Amortization & `menu_v07` Profiling Protocol

**Amortization Equation (Measured Separately Across $Q = 1, 2, 4, 8, 16, 32$ and Revision Churn $R$):**
$$C_{\text{direct}}(Q) = Q \cdot C_{\text{scan}} \quad\text{vs.}\quad C_{\text{indexed}}(Q, R) = C_{\text{build}} + Q \cdot C_{\text{lookup+materialize}} + R \cdot C_{\text{maint}}$$

Benchmarks MUST report each component uncollapsed:
1. Build throughput (wall-clock ms, peak RSS MiB, disk index bytes per input MiB).
2. Query latency (`p50`, `p99`) & exact byte-span materialization latency.
3. One-shot ($Q=1$) vs repeated ($Q \ge 2$) amortization crossover point $Q^*$.
4. Differential comparison across: **(i) Direct linear scan**, **(ii) Per-query transient index**, and **(iii) Persistent content-addressed mmap/disk snapshot index**.

### Mandatory `menu_v07` Complexity Profiling Plan (`ENG-IDX-PROF-01`, Unexecuted)
Source inspection of `D:\wtns008\v01-freeze\source.zip:menu_v07.py` shows:
- `generate_windows` iterates up to `max_span_blocks = 10` per block calling `incumbent_mod.blocks()` / `bounded_blocks()`;
- `select_v07` evaluates greedy marginals calling `_compute_dedup_token_charge(candidate_rows, sources, True)` inside the selection loop.
Before attributing `g9_32` (`64,393 ms` / `204.59 MiB`) strictly to an $O(N^2)$ bound, `ENG-IDX-PROF-01` specifies profiling `incumbent_mod.blocks()` vs `generate_windows` vs `select_v07` across synthetic/dev document byte sizes `{2 KB, 16 KB, 64 KB, 160 KB, 320 KB}` under fixed budgets.

### Required Edge-Case & Integrity Stress Matrix
- Mid-codepoint invalid/splitting UTF-8 slice boundaries (must fail closed under strict decode);
- Multi-byte Unicode punctuation/emojis/CJK inside headings and span offsets;
- Markdown GFM tables, deeply nested `H1..H6` headings, unclosed/oversize code fences (`>100k`-token log regime matching `LOG_search.md`, hard memory cap `<= 32 MiB`);
- Revision overwrite race check (concurrent atomic temp-write + rename, stale snapshot query rejection).
