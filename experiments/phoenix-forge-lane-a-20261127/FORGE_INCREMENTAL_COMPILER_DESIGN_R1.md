# Phoenix Forge · Incremental compiler design R1

Status: design only. No code changed, no Enoch text read, no runs made.
Scope: NEXT_RESEARCH_PASS_R2 work package C (dependency-aware incremental
compilation). It also covers how Forge enters the Phoenix app as a shadow
backend. Enoch-only and transient-data rules still apply.

Goal: when a writer edits one passage, Phoenix recomputes only the entities,
meaning frames, evidence anchors, relations and graph nodes that depend on it.
The result must be byte-identical to a clean full rebuild.

## 1. What exists today (read from source and receipts)

### 1.1 The app's producer (`rust-native/phoenix/crates/phoenix-analysis-bridge`)

- **Process model.** The producer is a resident process that loads its models
  once and serves requests (`READY`, then `ANALYZE request output structural
  coordinator`, answered by `DONE` or `ERROR`). This protocol is the seam the
  app already supports: `--producer` launches it.
- **Requests.** Each request (`PhoenixAnalysisRequestV1`) carries the whole
  document text, up to 1 MiB, with a blake3 `content_hash`.
- **Responses.** Each reply is a whole-document artifact set: the analysis
  (NER, entities and NLI), the structural substrate, and the producer
  coordinator.
- **Stages per request**, every one over the whole document:
  1. `build_structural_substrate(text)`, which produces sentences and base chunks.
  2. Tokenization.
  3. Dynamic NER:
     - a known-surface lane;
     - a native deterministic discovery lane;
     - a router that plans model windows;
     - a model lane (GLiNER 2.5);
     - adjudication.
  4. Entity aggregation.
  5. NLI candidates, then NLI adjudication.
- **Model budget.** The router (`phoenix-dynamic-ner/src/router.rs`) picks at
  most 20 model windows per document. Each window is 3 sentences (the seed
  sentence ±1). Seeds are ranked by document-wide priority, which includes
  `has_repeated_unknown_surface` computed across the whole text. On a long
  manuscript the model sees a small, globally chosen sample. Everything else
  comes from deterministic lanes.
- **Identity:**
  - Entity `stable_id` = blake3(`document/v1`, **document content hash**,
    `kind:surface-or-known-id`).
  - Published `mention_id` = the workspace's positional local id + 1.
  - `sentence_index` and `chunk_index` are absolute ordinals.

### 1.2 Forge (this directory)

- **NER coverage.** Every content region (26 for Enoch: preamble plus 25
  chapters) is cut into fixed 384-word windows with 64-word overlap, 236
  windows in all. Seven labels, threshold 0.5, FP32, pinned on CPU. A
  2 × 4 worker pool is the qualified shape.
- **NER cache** (`f01-gpu/src/main.rs`, `infer_with_cache`):
  - Storage is one dense `Vec<Option<CachedChapter>>` indexed by **region slot**.
  - The hit test is region content SHA-256 plus a dependency SHA-256 covering
    model, runtime, provider, threads, labels, window shape and threshold bits.
  - The payload holds region-local character and word offsets, a label index,
    a query id, a logit and a score. Surfaces and absolute offsets are not
    stored.
  - Coordinates are rebased on read using `region.start` and `region.word_base`.
  - Qualified results:
    - an unchanged refresh avoids 236/236 windows;
    - a one-region insertion recomputes 2/236 windows (0.81 s against 103 s for
      a clean rebuild);
    - a one-region deletion recomputes 3/236 (1.27 s against 99.8 s);
    - a threshold change correctly invalidates everything.
- **Downstream chain** (`bench-enoch-integration-f04-f06.rs`). Everything runs
  over the whole document and is not cached:

  | Stage | Measured r4 (µs) | Scope today |
  |---|---:|---|
  | Parse and structure | 455 | whole doc |
  | NER (cold) | 97,997,383 | per region, cacheable |
  | ALEX lexicon build | 7,536 | seeded from NER on the first 80% of regions |
  | ALEX scan (surface hits and known hits) | 57,565 | whole doc |
  | Structural substrate (2,566 sentences, 821 base chunks) | 178,517 | whole doc |
  | Dynamic chunking (lens: 4,822 frames) | 180,247 | whole doc |
  | Graph compile (median of 5) | 90,072 | whole doc |
  | End to end | 103,318,639 | |

  With the NER cache warm, a full downstream recompute costs about 0.51 s. A
  cached one-chapter edit therefore takes about 1.3 s end to end, even before
  any downstream stage is made incremental.

## 2. Problems that block a reactive compiler

| # | Problem | Effect of a one-paragraph edit | Fix |
|---|---|---|---|
| P1 | App entity `stable_id` hashes the document content hash | Every entity id in the document changes | Hash a stable document identity (`source_document_id`, or a story namespace) instead of content |
| P2 | App `mention_id` is a positional workspace index | Every later mention is renumbered | Content-derived mention id (§4.3) |
| P3 | `sentence_index`, `chunk_index` and graph chunk ids (`base:{ordinal}`) are absolute ordinals | Everything after the edit shifts | Keep ordinals as a derived view; key identity on region and local anchors |
| P4 | Router picks ≤20 model windows by document-wide priority | An edit anywhere can move model windows anywhere | Full-coverage, region-local model NER (the Forge shape) is the incremental product; the 20-window budget is not |
| P5 | Forge cache is indexed by region slot | Inserting or removing a chapter shifts every later slot, so every later lookup misses | Content-addressed cache: key = H(region content, dependency), position-free |
| P6 | F04 ALEX lexicon is induced from the same run's NER | Any NER change in the training split changes the lexicon, which invalidates every ALEX hit | The lexicon is a versioned input (story bible or registry revision), hashed into dependent keys; the induced lexicon stays a benchmark device only |
| P7 | Same-surface mention graph and repeated-surface signals are cross-region | Unavoidably global | Make them a cheap reduce over per-region surface indexes (§3) |
| P8 | Window results come from batched runs; Forge saw CUDA output change with batch size | Reusing a result computed in a different batch composition could break clean-rebuild equality | Gate G-B: prove CPU batch invariance for the pinned model, or pin batch size 1 / a fixed composition per region |
| P9 | Structural substrate and lens chunking run over the whole text | Edit cost is about 0.36 s of whole-document recompute | Gate G-S: prove region-concatenation equivalence, then cache per region |

## 3. Stage graph and locality

A **region** is the unit of incremental work. For Enoch it is the existing
chapter body (plus the preamble). For a general manuscript it is a structural
unit:
1. A heading, chapter or scene break.
2. Failing that, a paragraph block whose boundaries are content-defined: cut at
   paragraph ends where a rolling hash of the last paragraph meets a target
   mask, with a minimum and maximum size. An insertion then realigns the cuts
   after a region or two instead of shifting every later region.

Each stage is classified as **map** (a pure function of one region plus
versioned inputs) or **reduce** (needs many regions, must be cheap, and is
recomputed from cached map outputs).

```
source revision
  └─ R0 region split (map over structure; reduce = ordered region list)
       ├─ M1 tokenization + sentences            map(region)
       ├─ M2 structural base chunks              map(region)          [G-S]
       ├─ M3 model NER (all windows)             map(region, dep_ner) [G-B]
       ├─ M4 ALEX scan vs lexicon L              map(region, H(L))
       ├─ M5 native/known lanes                  map(region, H(L))
       ├─ M6 mention binding (source-backed)     map(M1..M5 of region)
       ├─ M7 per-region surface index            map(M6)
       │
       ├─ R1 global surface table                reduce(M7 all)       cheap
       ├─ R2 same-surface mention graph          reduce(R1)           cheap
       ├─ M8 lens chunking / meaning frames      map(region, M2, M6, R2 slice) [G-S]
       ├─ M9 evidence anchors                    map(M8, M6)
       └─ R3 graph assembly                      reduce(M9 all, R2)   incremental merge
```

A reduce stage invalidates only when its inputs change. R1 and R2 are rebuilt
from per-region tables: each region adds or removes its own surface counts, so
an edit costs O(changed regions + affected surfaces). M8 reads only the slice
of R2 that touches its region's surfaces. That slice's hash is part of M8's
key, so a new cross-region alias invalidates only the regions that mention it.

## 4. Keys and identity

### 4.1 Stage keys

`key(stage, region) = H(stage_schema_id, stage_config_hash, upstream_keys…)`

- `region_content` = SHA-256 of the region bytes. Position is not included.
- `dep_ner` = the existing Forge dependency contract, unchanged.
- `H(L)` = lexicon or registry revision hash.
- `R2 slice` = sorted (surface, region-key) pairs for surfaces present in this
  region.
- **Absolute offsets, region ordinals and document content hash never enter a
  key.**

Every cache entry stores its key and its payload in region-local coordinates.
Changing a model, dictionary, config or graph rule changes the relevant config
hash, and that invalidates exactly the dependent stages: an NER threshold
change misses M3 and everything downstream, while a graph-rule change misses
R3 only.

### 4.2 Coordinates

- Payloads keep region-local byte and word offsets (the Forge `LocalMention`
  layout).
- The assembler holds a prefix table per revision, mapping
  region → (byte_base, word_base, sentence_base, chunk_base). Absolute
  coordinates and published ordinals are computed once, at assembly. This is
  the rebasing Forge already qualified, generalised to sentence and chunk
  ordinals.

### 4.3 Stable ids

- **Mention:** `H("mention/v1", region_content, local_start, local_end,
  label)`. If the region text is unchanged, its mention ids are unchanged,
  whatever moved around it.
  - Duplicate content regions (identical text in two places) are
    disambiguated by occurrence rank among equal-content regions.
  - Unlike any ordinal, this rank is stable unless a duplicate is itself
    inserted.
- **Entity (candidate tier):** `H("entity/v1", document_identity,
  kind:surface-or-known-id)`. This is the P1 fix: an entity keeps its id
  across edits as long as its surface or registry id survives.
- **Chunk, frame and anchor:** `H(kind, region-key, local range, rule-version)`.
- **Published `u64` ids** truncate these hashes, as the app already does for
  entities. A collision check runs at assembly and fails closed.

### 4.4 Ordering

The assembled output is sorted by (region order, local start, local end,
label), the same comparator Forge uses today. This makes the clean rebuild and
the incremental rebuild produce identical byte streams.

## 5. Qualification gates (each must pass before the next is built on)

| Gate | Claim | Test |
|---|---|---|
| G-K | Content-addressed cache equals the slot cache | Re-run the qualified insertion and deletion cases with the new keying; add **chapter insertion** and **chapter deletion** (new and removed regions); all equal a clean rebuild; windows recomputed = changed regions only |
| G-B | CPU window results are batch-invariant (P8) | Same windows at batch 1/2/4/8 on pinned CPU; identical spans, labels and score bits. Otherwise pin the batch shape into `dep_ner` |
| G-S | Structural substrate and lens chunking are region-separable (P9) | Concatenating per-region outputs (rebased) equals the whole-document output on Enoch, including at region edges. If not, record the boundary effect and add a one-region halo to the key |
| G-I | Stable ids (§4.3) | Edit scenarios: ids of untouched regions unchanged; no collisions; ids equal between incremental and clean runs |
| G-D | Downstream incremental equals clean rebuild | Scenarios below; compare ids, ordering, provenance and invariant counts (atoms, bundles, anchors, projections, zero invariant failures) |
| G-W | Work avoided is reported per stage | Per stage: units recomputed or avoided, µs, peak RAM |

**Scenarios (Enoch, transient):**
1. Unchanged refresh.
2. One-chapter insertion.
3. One-chapter deletion.
4. One edit within a chapter.
5. An edit that adds a new cross-region surface.
6. An edit that removes the last occurrence of a surface.
7. A threshold change.
8. A lexicon revision.
9. A graph-rule change.
10. A model-manifest change.

## 6. App integration (shadow)

1. **Build `forge-producer`.** It speaks the existing bridge protocol
   (`READY` / `ANALYZE` / `DONE`) and keeps the cache resident across requests
   for the same `source_document_id`. Output is the same three artifacts,
   produced by the full-coverage pipeline with §4 identities.
2. **Run it in shadow.** The app keeps the current bridge authoritative. A
   second resident producer receives the same requests, and a diff receipt
   reports agreement by category:
   - mentions;
   - entities;
   - chunks;
   - NLI candidates;
   - work avoided and latency.

   No Forge output is published to the app's graph or the Library.
3. **Expect differences.** Full-coverage NER finds more than the 20-window
   path, so the diff is a characterisation, not a pass or fail. Semantic
   quality is judged by package A (human adjudication), not by agreement.
4. **Switch over** later, as a separate decision, once G-D holds on Enoch and
   package A has qualified the providers. The old bridge stays available for
   rollback.

## 7. Build order

1. G-B and G-K: re-key the Forge NER cache by content (smallest change; reuses
   qualified code).
2. G-S: region-separability probe for substrate and lens.
3. M6/M7/R1/R2 with §4.3 ids, then G-I.
4. M8/M9/R3 incremental merge, then G-D and G-W across all scenarios.
5. `forge-producer` and the shadow diff in the sandbox app.

## 8. Decisions for the owner

- **D1.** Adopt full-coverage, region-local model NER as the incremental
  product. A cold build is about 100 s for Enoch; edits cost about 1 s. The
  alternative is the 20-window global budget, which is sub-second cold but
  structurally non-local.
- **D2.** Fix P1 in the app bridge (entity id from document identity, not
  content). This changes every published candidate entity id once; existing
  artifacts would need re-analysis. The bridge lives in
  `rust-native/phoenix`, so this change needs sign-off from that crate's owner.
