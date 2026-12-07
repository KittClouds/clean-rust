# Phoenix shortrun probe: graph metrics (decoded)

Scope: the graph-side companion to `PHOENIX-SHORTRUN-COMPONENT-REPORT.md`. Same source (`docs/shortrun.md`), same R05 pipeline, same three isolated runs (run-002, run-003, run-004). Timings come from `run-results.json`. Node and edge composition comes from decoding the published `.phxgg2` / `.pgg2` generations with `scratchpad/pgg2_dump.py`, and from reading `compile_v2.rs` in `phoenix-library-shell-integrated-20261203` (R05 commit `5d16cb29b64428ed6534463deeace2426c3bb335`).

This is a descriptive engineering report. It makes no precision, recall or correctness claim, because no adjudicated labels exist for this document.

## 1. Speed

Source: 159,398 bytes, 2,093 lines (receipt), 26,182 whitespace-delimited words.

Per-run values in microseconds, from `run-results.json`:

| Stage | run-002 | run-003 | run-004 | Median of 3 |
|---|---:|---:|---:|---:|
| Structural chunker | 84,983 | 94,175 | 94,656 | 94.2 ms |
| Dynamic NER | 2,738,431 | 2,827,167 | 2,571,272 | 2,738.4 ms |
| NLI adjudication | 2,073,200 | 1,096,538 | 1,015,801 | 1,096.5 ms |
| Scene compiler | 10,019 | 7,904 | 7,807 | 7.9 ms |
| Publisher | 90,028 | 82,711 | 78,033 | 82.7 ms |
| Full kernel pipeline | 5,192,489 | 4,333,441 | 3,983,337 | 4,333.4 ms |
| Model/bridge warm-up (outside pipeline) | 8,067,162 | 5,220,094 | 5,065,829 | 5,220.1 ms |

Shares of the median pipeline (4,333 ms): Dynamic NER about 63%, NLI about 25%, publisher about 2%, chunker about 2%, compiler under 0.5%.

Residual time per run, computed as pipeline wall minus the five named stages: 196 ms (run-002), 225 ms (run-003), 216 ms (run-004). About 90 ms of this sits outside the analysis call (pipeline wall minus analysis total minus compiler and publisher). The remaining 105 to 134 ms sits inside the analysis call but is not attributed to any named stage in the receipt. Alex and candidate assembly are the likely contributors, but the receipt does not itemise them.

Throughput at the median pipeline time (4.333 s):

- Source ingest: about 36.8 KB/s, about 6,040 words/s, about 545 sentences/s.
- Dynamic NER: 394 chunks in 2.738 s, about 144 chunks/s, about 58 KB/s.
- Compiler: 12,352 graph items (5,497 nodes plus 6,855 edges) in 7.9 ms, about 1.6 million items/s.

Dynamic NER inference:

- 20 inference windows per run. Per-window inference: median 115.7 ms, p95 268.0 ms, range 77.7 to 314.3 ms.
- The 20 windows sum to roughly 2.3 s at the median, about 85% of the 2.74 s NER stage. This is approximate, because the sum of medians is not the median of sums.
- Serialized window size: 134 to 494 bytes.

Alex (lexicon matcher, measured separately):

- Lexicon build: median 0.59 ms, p95 0.66 ms (100 surfaces).
- Scan and native filter: median 1.64 ms, p95 1.92 ms.
- Under 0.1% of the pipeline.

NLI:

- Candidate limit 65,536. Candidates used: 59. Adjudications: 59. Promotions: 0.
- NLI time varied widely across runs (1.02 to 2.07 s) and accounts for most of the end-to-end spread. The receipt reports zero NLI model load time in each already-warmed run.

Not measured: process-tree peak memory, physical disk I/O, and foreground app rendering.

## 2. What the system parses

### 2.1 Structural layer (chunker)

| Item | Count | Notes |
|---|---:|---|
| Document | 1 | |
| Chapters | 10 | |
| Paragraphs | 1,014 | |
| Sentences | 2,361 | |
| Chunks | 394 | Sentence-aligned. 117 to 512 bytes (p50 466, p95 502). 2 to 15 sentences per chunk (p50 7). 17 to 96 tokens (p50 79). |
| Sentence memberships with overlap | 2,833 | 20,598 source bytes counted more than once. 112 source bytes uncovered. |
| Spans | 1,024 | Present in the structural page and validated. Not emitted as scene nodes or edges (see section 3). |
| Structural edges | 3,779 | Relation kinds not decoded in this pass. |

### 2.2 Entity and mention layer

| Item | Count | Notes |
|---|---:|---|
| Registry entities | 86 | R05 registry, revision 2. |
| Alex lexicon surfaces | 100 | |
| Alex raw hits | 1,364 | Per scan. |
| Alex explicit capitalised label or alias hits | 1,293 | |
| Alex unique resolved mentions | 1,158 | 55 distinct registry entities hit. |
| Alex ambiguous hits | 136 | |
| Dynamic NER entities | 86 | |
| Dynamic NER mentions | 1,115 | |
| Scene-authority verified mentions | 1,115 | Equals the Evidence page count in the generation. |
| Dynamic NER routes / packets / chunk hints | 20 / 3,132 / 2,921 | Stage counters. |
| Dynamic NER native discovery count | 3,097 | |
| Dynamic NER known-surface count | 0 | |
| Dynamic NER graph-edge counter | 4,856 | Stage-internal counter. This is not the scene edge count. |

The Alex direct-scan count (1,158 unique) and the scene-verified count (1,115) differ by 43. The receipt attributes this to downstream overlap and evidence rules, not to error.

### 2.3 Semantic layer (decoded from `-semantic-v3.pgg2`)

| Candidate or fact kind | Count |
|---|---:|
| Events | 232 |
| Episodes | 41 |
| Episode memberships | 87 |
| Typed relationship candidates | 73 |
| Identity candidates | 1 |
| Temporal candidates | 76 |
| Causal candidates | 7 |
| Memory-state candidates | 41 |
| Contextual evidence (co-occurrence) | 45 |
| Candidate evidence bindings | 1,006 |
| Canonical entity bindings | 86 |

Candidate total (every record that becomes an edge or a midpoint): 603.

### 2.4 Generation sizes

| Generation | File bytes | Strings | Pages present |
|---|---:|---:|---|
| Structural `.phxgg2` | 472,064 | 636 | 12 |
| Entity `-entity-v2.pgg2` | 597,760 | 1,755 | 18 |
| Semantic `-semantic-v3.pgg2` | 713,536 | 30,634 | 26 |

All three share the `PHXGG002` header (256 bytes) and a 28-entry page directory (128 bytes per entry).

## 3. How the graph is constructed

Source: `crates/phoenix-scene-compiler/src/compile_v2.rs`, `compile_graph_generation_v2` (line 221). Steps in order:

1. **Capacity reservation.** Node capacity is exact (5,497). Edge capacity is 7,249, which is 394 above what is emitted (see 3.3).
2. **Structural nodes** (`add_structural_nodes`, `push_structure`). Document, then 10 chapters, 1,014 paragraphs, 2,361 sentences, and 394 chunks. Each node gets a parent: chunks use their episode membership parent if one exists, otherwise the document. Spans are not nodes.
3. **Entity nodes** (`add_entity_nodes`). 86 entity nodes, each with an entity-family mask and a registry mapping.
4. **Evidence nodes** (`add_evidence_nodes`). 1,115 nodes, one per Evidence record. Speaker-role evidence is labelled `Speech`, and all others `Evidence`. Each also gets a product reference with source offset and length.
5. **Episode nodes** (41) and **event nodes** (232). Each carries its review-status mask.
6. **Source edges** (`add_source_edges`). All 3,779 structural edges, one-to-one, with width clamped to at least 0.3.
7. **Evidence projection** (`add_evidence_projection_edges`). Two edges per Evidence record: chunk to evidence (width 0.32) and evidence to entity (width 0.34). Total 2 × 1,115 = 2,230.
8. **Candidate edges** (`add_candidate_edges`):
   - Event candidates: one edge from the first bound evidence to the event (232 edges).
   - Episode candidates: one edge from the document to each episode (41 edges).
   - Episode memberships: one edge from episode to member (87 edges).
   - Midpoint candidates: 243 nodes, one per candidate, with two edges, source to midpoint and midpoint to target (486 edges). Breakdown: typed relationships 73, identity 1, temporal 76, causal 7, memory-state 41, contextual co-occurrence 45.
9. **Review counters.** Accepted candidates increment one counter; proposed-only candidates increment an overlay counter. The log reports the overlay counter as 603, which equals the total candidate record count. So every candidate in run-002 was proposed overlay, and none was accepted. The receipt reports 0 promotions, which agrees.

### 3.1 Node reconciliation

| Kind | Count |
|---|---:|
| Document | 1 |
| Chapter | 10 |
| Paragraph | 1,014 |
| Sentence | 2,361 |
| Chunk | 394 |
| Entity | 86 |
| Evidence | 1,115 |
| Event | 232 |
| Episode | 41 |
| Midpoint: typed relationship | 73 |
| Midpoint: identity | 1 |
| Midpoint: temporal | 76 |
| Midpoint: causal | 7 |
| Midpoint: memory state | 41 |
| Midpoint: contextual | 45 |
| **Total** | **5,497** |

This matches the published `scene_nodes = 5497` exactly. Not nodes: 1,024 spans, 636 strings, 86 canonical bindings, 1,006 candidate evidence bindings, 87 episode memberships (these become edges).

### 3.2 Edge reconciliation

| Source | Count |
|---|---:|
| Structural edges | 3,779 |
| Evidence projection (chunk to evidence, evidence to entity) | 2,230 |
| Direct candidate edges (events 232, episodes 41, memberships 87) | 360 |
| Midpoint edges (243 midpoints × 2) | 486 |
| **Total** | **6,855** |

This matches the published `scene_edges = 6855` exactly.

### 3.3 Capacity note

The edge capacity formula is: structural edges (3,779) + chunks (394) + 2 × evidence (2,230) + candidate edge count (603) + midpoint count (243) = 7,249.

Emitted edges are 6,855, so the reservation is 394 above emission. The 394 comes from the chunk term, which reserves edges that this path never emits. The midpoint term counts the 243 midpoints a second time, and that overlap is balanced by the candidate count, so the net effect is only the chunk term. This is a harmless pre-allocation surplus, not a data error. It is worth correcting for tidiness.

## 4. Results to hold alongside the screenshot

- Entity count: the app screenshot shows **86 found**, which matches the 86 registry entities the probe resolved. This supports the claim that the app runs the same entity pipeline.
- Word count: the app shows **26,202 words**. The probe measured **26,182** whitespace-delimited words, which matches the receipt. Other counting rules give 26,860 (alphanumeric-with-apostrophe tokens) and 27,051 (`\w+` tokens). The 20-word gap to the app is not explained by any rule tested. The app's counting rule is unknown.
- The screenshot is titled "Quicksave Chapter Test". The probe used `docs/shortrun.md`. The entity count and word count are consistent with the same document, but that identity is not confirmed by a hash.

## 5. Limits

- No adjudicated mention labels. Throughput and output counts only.
- Three timing runs. Useful as engineering observations, not as a qualification benchmark.
- The foreground Phoenix window was not driven. The measured path is the isolated PhoenixKernel pipeline from the same R05 commit.
- Process-tree peak memory and physical disk I/O were not measured.
- Relation kinds of the 3,779 structural edges were not decoded.
- The receipt says 2,093 lines. Counting newline characters gives 2,092. The difference is probably a final line without a trailing newline.
- Entity-stage generation carries 2 candidate evidence bindings, and the semantic generation carries 1,006. The semantic figure is the one used here.

## 6. Evidence

- `run-results.json`: per-run timings, counters and limits.
- `receipts/run-002.log`: NER stage metrics and scene counters (`scene_nodes=5497`, `scene_edges=6855`, `scene_compile_candidate_overlay_edges=603`).
- `receipts/run-002-structure.log`: structural page counts.
- Decoded generation counts: `scratchpad/pgg2_dump.py` run against `C:/phoenix-data/phoenix-shortrun-component-probe-20261205/run-002/graph-authority-v2/`.
- Compiler: `C:/code land/phoenix-library-shell-integrated-20261203/crates/phoenix-scene-compiler/src/compile_v2.rs`, lines 221 (entry), 255 to 285 (capacity), 391 to 527 (structural and entity nodes), 527 to 744 (evidence and event nodes, source and projection edges), 744 to 1,030 (candidate edges), 1,100 to 1,150 (midpoint nodes and edges), 1,153 to 1,189 (direct candidate edges).
